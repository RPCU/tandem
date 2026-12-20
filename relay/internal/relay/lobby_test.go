package relay

import (
	"fmt"
	"io"
	"log/slog"
	"net/netip"
	"strings"
	"testing"
	"time"
)

var publicListing = Listing{
	Public: true, Expansion: true, Players: 2, Max: 4, Protocol: 53,
	Game: [2]byte{2, 51}, Release: [3]byte{0, 4, 0}, Name: "Ayla",
}

// hostWithCode is a host at `from` with session `sec`, registered on s with
// a live join code.
func hostWithCode(t *testing.T, s *Server, from netip.AddrPort, sec [SecretSize]byte, now time.Time) string {
	t.Helper()
	if r := mustHandle(t, s, from, RegisterHost(sec, token), now); !r.Registered {
		t.Fatalf("host: %+v", r)
	}
	r := mustHandle(t, s, from, RequestCode(sec, false), now)
	if len(r.Code) != CodeSize {
		t.Fatalf("code: %+v", r)
	}
	return r.Code
}

func announce(t *testing.T, s *Server, from netip.AddrPort, sec [SecretSize]byte, l Listing, now time.Time) byte {
	t.Helper()
	r := mustHandle(t, s, from, Announce(sec, l), now)
	if !r.HasListed {
		t.Fatalf("announce: %+v", r)
	}
	return r.ListedState
}

func page(t *testing.T, s *Server, from netip.AddrPort, req []byte, now time.Time) SessionPage {
	t.Helper()
	out, ok := s.handle(from, req, now)
	r := mustReply(t, out, ok)
	if !r.HasPage {
		t.Fatalf("list: %+v", r)
	}
	if len(out.data) > len(req) {
		t.Fatalf("a page of %d bytes for a %d-byte request", len(out.data), len(req))
	}
	return r.Page
}

func TestAPublicSessionIsListedAndJoinedByItsCode(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	code := hostWithCode(t, s, hostA, secret, now)
	if got := announce(t, s, hostA, secret, publicListing, now); got != ListedShown {
		t.Fatalf("listed: %d", got)
	}
	p := page(t, s, nobody, ListSessions(0, 0, "", 512), now)
	if len(p.Sessions) != 1 || !p.Done() || p.More() {
		t.Fatalf("page: %+v", p)
	}
	want := ListedSession{Code: code, Listing: publicListing}
	if p.Sessions[0] != want {
		t.Fatalf("entry %+v, want %+v", p.Sessions[0], want)
	}
	// Joining is the join code's usual way.
	r := mustHandle(t, s, guestA, ResolveCode(p.Sessions[0].Code), now)
	if !r.HasSecret || r.Secret != secret {
		t.Fatalf("resolve: %+v", r)
	}
	if r := mustHandle(t, s, guestA, RegisterGuest(r.Secret), now); !r.Registered {
		t.Fatalf("register: %+v", r)
	}
	// The host says it again with its new count: the entry follows.
	more := publicListing
	more.Players = 3
	announce(t, s, hostA, secret, more, now)
	if p := page(t, s, guestB, ListSessions(0, 0, "", 64), now); p.Sessions[0].Players != 3 {
		t.Fatalf("updated: %+v", p)
	}
}

func TestOnlyPublicSessionsAreListed(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	code := hostWithCode(t, s, hostA, secret, now)
	empty := func(when time.Time, why string) {
		t.Helper()
		if p := page(t, s, nobody, ListSessions(0, 0, "", 512), when); len(p.Sessions) != 0 || !p.Done() {
			t.Fatalf("%s: %+v", why, p)
		}
		s.listLookups = map[netip.Prefix]*lookupBucket{}
	}
	// Private by default: a session with a code is not listed.
	empty(now, "private")
	// A host saying private, or taking its listing off.
	private := publicListing
	private.Public = false
	if got := announce(t, s, hostA, secret, private, now); got != ListedNot {
		t.Fatalf("private: %d", got)
	}
	empty(now, "said private")
	announce(t, s, hostA, secret, publicListing, now)
	announce(t, s, hostA, secret, private, now)
	empty(now, "taken off")
	// A listing not said again goes stale.
	announce(t, s, hostA, secret, publicListing, now)
	later := now.Add(s.cfg.ListingTTL + time.Second)
	s.handle(hostA, Keepalive(), later)
	empty(later, "stale")
	// No live code, no entry: there is nothing to join by.
	announce(t, s, hostA, secret, publicListing, later)
	s.mu.Lock()
	s.sessions[secret].codeExpires = later
	s.mu.Unlock()
	empty(later, "no live code")
	// Its session gone, its listing with it.
	_ = code
	s.forgetForTest(hostA)
	empty(later, "session gone")
}

func TestOnlyTheHostListsItsSession(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	hostWithCode(t, s, hostA, secret, now)
	mustHandle(t, s, guestA, RegisterGuest(secret), now)
	for _, c := range []struct {
		from netip.AddrPort
		sec  [SecretSize]byte
	}{
		{guestA, secret},                // its guest
		{nobody, secret},                // a stranger with the secret
		{hostA, [SecretSize]byte{1, 2}}, // the host's address, another secret
	} {
		if out, ok := s.handle(c.from, Announce(c.sec, publicListing), now); ok {
			t.Fatalf("answered %v: %x", c.from, out.data)
		}
	}
	if p := page(t, s, nobody, ListSessions(0, 0, "", 512), now); len(p.Sessions) != 0 {
		t.Fatalf("listed by another: %+v", p)
	}
}

func TestListedNamesArePrintable(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	hostWithCode(t, s, hostA, secret, now)
	for _, name := range []string{"", "a\nb", "\x7f", "\xff\xfe", "tab\there"} {
		l := publicListing
		l.Name = name
		if got := announce(t, s, hostA, secret, l, now); got != ListedRefused {
			t.Fatalf("%q: %d", name, got)
		}
	}
	// Cut to MaxListedName by the builder; a character cut in two is not
	// UTF-8 any more (the game cuts at a character first).
	l := publicListing
	l.Name = strings.Repeat("é", MaxListedName)
	if got := announce(t, s, hostA, secret, l, now); got != ListedShown {
		t.Fatalf("long name: %d", got)
	}
	l.Name = "a" + strings.Repeat("é", MaxListedName)
	if got := announce(t, s, hostA, secret, l, now); got != ListedRefused {
		t.Fatalf("a character cut in two: %d", got)
	}
}

// Every page fits in its request, whatever its size, and the walk sees each
// listed session once.
func TestListRepliesAreNeverLarger(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	s.cfg.RegionName = strings.Repeat("R", MaxRegionLabel)
	const hosts = 40
	codes := map[string]bool{}
	for i := range hosts {
		from := netip.AddrPortFrom(netip.AddrFrom4([4]byte{198, 51, 100, byte(10 + i)}), 5000)
		sec := [SecretSize]byte{byte(i), 0x11}
		codes[hostWithCode(t, s, from, sec, now)] = true
		l := publicListing
		l.Name = strings.Repeat(string(rune('a'+i%26)), MaxListedName) // the longest
		if out, ok := s.handle(from, Announce(sec, l), now); !ok || len(out.data) > registerSize {
			t.Fatalf("announce answered %d bytes", len(out.data))
		}
	}
	for _, size := range []int{MinListRequest, 100, 512, MaxListRequest} {
		s.listLookups = map[netip.Prefix]*lookupBucket{}
		s.lists = 0
		seen := map[string]bool{}
		after := ""
		for pages := 0; ; pages++ {
			if pages > hosts {
				t.Fatalf("size %d: no end", size)
			}
			// A source of its own per page: the bucket is not what this tests.
			from := netip.AddrPortFrom(netip.AddrFrom4([4]byte{192, 0, 2, byte(pages)}), 7000)
			p := page(t, s, from, ListSessions(0, 0, after, size), now)
			if len(p.Sessions) == 0 {
				t.Fatalf("size %d: an empty page before the end", size)
			}
			if p.Label != s.cfg.RegionName {
				t.Fatalf("label %q", p.Label)
			}
			for _, e := range p.Sessions {
				if seen[e.Code] || !codes[e.Code] {
					t.Fatalf("size %d: %s twice or unknown", size, e.Code)
				}
				seen[e.Code] = true
				after = e.Code
			}
			if p.Done() {
				break
			}
			if !p.More() {
				t.Fatalf("size %d: neither more nor done: %+v", size, p)
			}
		}
		if len(seen) != hosts {
			t.Fatalf("size %d: %d of %d seen", size, len(seen), hosts)
		}
	}
	// Too small or too large a request is no request.
	for _, n := range []int{MinListRequest - 1, MaxListRequest + 1} {
		req := ListSessions(0, 0, "", MinListRequest)
		req = append(req[:headerSize+8], make([]byte, n-headerSize-8)...)
		if _, ok := s.handle(guestA, req, now); ok {
			t.Fatalf("a %d-byte request answered", n)
		}
	}
}

func TestListsHaveTheirOwnBucket(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	code := hostWithCode(t, s, hostA, secret, now)
	announce(t, s, hostA, secret, publicListing, now)
	for i := range s.cfg.ListBurst {
		if p := page(t, s, nobody, ListSessions(0, 0, "", 128), now); len(p.Sessions) != 1 {
			t.Fatalf("page %d: %+v", i, p)
		}
	}
	if r := mustHandle(t, s, nobody, ListSessions(0, 0, "", 128), now); r.Error != ErrSlowDown {
		t.Fatalf("over the burst: %+v", r)
	}
	if _, ok := s.handle(nobody, ListSessions(0, 0, "", 128), now); ok {
		t.Fatal("answered again while over the limit")
	}
	page(t, s, nobody, ListSessions(0, 0, "", 128), now.Add(s.cfg.ListInterval))
	// Over its list requests, a source still looks codes up; over its code
	// lookups, it still lists; lists count no code failure.
	if r := mustHandle(t, s, nobody, ResolveCode(code), now); !r.HasSecret {
		t.Fatalf("code after lists: %+v", r)
	}
	for range s.cfg.CodeLookupBurst {
		mustHandle(t, s, guestB, ResolveCode(otherThan(code)), now)
	}
	if p := page(t, s, guestB, ListSessions(0, 0, "", 128), now); len(p.Sessions) != 1 {
		t.Fatalf("list after code lookups: %+v", p)
	}
	if s.failures != s.cfg.CodeLookupBurst {
		t.Fatalf("lists counted as code failures: %d", s.failures)
	}
}

func TestListsFromEveryoneAreCapped(t *testing.T) {
	now := time.Now()
	s := replica(t, 2, 0)
	// The world's budget split between the replicas.
	if want := (s.cfg.MaxListsPerMinute + 1) / 2; s.listCap != want {
		t.Fatalf("share %d, want %d", s.listCap, want)
	}
	source := func(i int) netip.AddrPort {
		return netip.AddrPortFrom(netip.AddrFrom4([4]byte{10, byte(i >> 16), byte(i >> 8), byte(i)}), 5000)
	}
	for i := range s.listCap {
		page(t, s, source(i), ListSessions(0, 0, "", 64), now)
	}
	if r := mustHandle(t, s, source(1<<20), ListSessions(0, 0, "", 64), now); r.Error != ErrSlowDown {
		t.Fatalf("past the cap: %+v", r)
	}
	page(t, s, source(1<<21), ListSessions(0, 0, "", 64), now.Add(time.Minute))
}

// A world of two regions of two replicas: the walk from either entrance
// sees every listed session, each once, following the cursor and its
// redirects.
func TestTheListWalksEveryReplicaOfEveryRegion(t *testing.T) {
	now := time.Now()
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	world := [][]netip.AddrPort{
		{netip.MustParseAddrPort("192.0.2.10:27460"), netip.MustParseAddrPort("192.0.2.11:27460")},
		{netip.MustParseAddrPort("203.0.113.20:27460"), netip.MustParseAddrPort("203.0.113.21:27460")},
	}
	direct := map[netip.AddrPort]*Server{}
	front := map[netip.AddrPort]*Server{}
	codes := map[string]bool{}
	for region, peers := range world {
		for shard := range peers {
			cfg := DefaultConfig()
			cfg.HostTokens = [][TokenSize]byte{token}
			cfg.Peers, cfg.Shard = peers, shard
			cfg.Regions, cfg.Region = entrances, region
			cfg.RegionName = fmt.Sprintf("R%d", region)
			if err := cfg.Validate(); err != nil {
				t.Fatal(err)
			}
			s := NewServer(cfg, logger)
			direct[peers[shard]] = s
			if shard == 0 {
				front[entrances[region]] = s
			}
			// Two public sessions and a private one on each.
			for i := range 3 {
				from := netip.AddrPortFrom(netip.AddrFrom4([4]byte{198, 51, 100, byte(region*16 + shard*4 + i)}), 5000)
				sec := [SecretSize]byte{byte(region), byte(shard), byte(i)}
				code := hostWithCode(t, s, from, sec, now)
				if i < 2 {
					announce(t, s, from, sec, publicListing, now)
					codes[code] = true
				}
			}
		}
	}
	for start := range entrances {
		seen := map[string]bool{}
		to, onFront := entrances[start], true
		var cursor struct {
			region, shard byte
			after         string
		}
		for steps := 0; steps < 32; steps++ {
			req := ListSessions(cursor.region, cursor.shard, cursor.after, 64) // a page of one
			var out outgoing
			var ok bool
			if onFront {
				out, ok = front[to].handleFront(netip.MustParseAddrPort("192.0.2.99:7000"), req, now)
			} else {
				out, ok = direct[to].handle(netip.MustParseAddrPort("192.0.2.99:7000"), req, now)
			}
			r := mustReply(t, out, ok)
			if len(out.data) > len(req) {
				t.Fatalf("%d bytes for %d", len(out.data), len(req))
			}
			if r.Redirect.IsValid() {
				to = r.Redirect
				_, onFront = front[to]
				if _, isDirect := direct[to]; isDirect {
					onFront = false
				}
				continue
			}
			if !r.HasPage {
				t.Fatalf("step %d: %+v", steps, r)
			}
			p := r.Page
			if p.Label != fmt.Sprintf("R%d", p.Region) {
				t.Fatalf("label %q of region %d", p.Label, p.Region)
			}
			for _, e := range p.Sessions {
				if seen[e.Code] || !codes[e.Code] {
					t.Fatalf("%s twice or not public", e.Code)
				}
				seen[e.Code] = true
				cursor.after = e.Code
			}
			if p.Done() {
				break
			}
			if !p.More() {
				cursor.region, cursor.shard, cursor.after = p.NextRegion, p.NextShard, ""
			}
		}
		if len(seen) != len(codes) {
			t.Fatalf("from entrance %d: %d of %d seen", start, len(seen), len(codes))
		}
		for _, s := range direct {
			s.listLookups = map[netip.Prefix]*lookupBucket{}
		}
	}
	// A cursor naming no replica is dropped.
	if _, ok := direct[world[0][0]].handle(nobody, ListSessions(0, 7, "", 64), now); ok {
		t.Fatal("a cursor past the replicas answered")
	}
	if _, ok := direct[world[0][0]].handle(nobody, ListSessions(9, 0, "", 64), now); ok {
		t.Fatal("a cursor past the regions answered")
	}
}

func TestProxiedListsCountTheirRealSourceAndPayload(t *testing.T) {
	now := time.Now()
	s := proxied(t)
	player := netip.MustParseAddrPort("203.0.113.50:6000")
	req := ListSessions(0, 0, "", 64)
	for i := range s.cfg.ListBurst {
		withHeader := append(proxyHeader(player), req...)
		out, ok := s.handle(agentGuest, withHeader, now)
		r := mustReply(t, out, ok)
		if !r.HasPage || len(out.data) > len(req) {
			t.Fatalf("page %d: %d bytes, %+v", i, len(out.data), r)
		}
	}
	withHeader := append(proxyHeader(player), req...)
	if r := mustHandle(t, s, agentGuest, withHeader, now); r.Error != ErrSlowDown {
		t.Fatalf("the player over its burst: %+v", r)
	}
	other := append(proxyHeader(netip.MustParseAddrPort("198.51.100.60:6000")), req...)
	if r := mustHandle(t, s, agentOther, other, now); !r.HasPage {
		t.Fatalf("another player behind the same proxy: %+v", r)
	}
}
