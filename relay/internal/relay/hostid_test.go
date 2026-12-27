package relay

import (
	"bytes"
	"crypto/rand"
	"net/netip"
	"testing"
	"time"
)

var hostKey = [HostIDSize]byte{0x5e, 0xc2, 0xe7}

// A host registered with secret on s, its ID bound (open or not).
func boundHost(t *testing.T, s *Server, open bool, now time.Time) [HostIDSize]byte {
	t.Helper()
	mustHandle(t, s, hostA, RegisterHost(secret, token), now)
	flags := byte(0)
	if open {
		flags = FlagHostOpen
	}
	r := mustHandle(t, s, hostA, BindHostID(secret, hostKey, flags, netip.AddrPort{}), now)
	if !r.HasHostBound {
		t.Fatalf("bind: %+v", r)
	}
	return HostIDOf(hostKey)
}

func TestARecentHostJoinsByItsID(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, true, now)
	if r := mustHandle(t, s, guestA, QueryHost(id), now); !r.HasHostState || r.HostState != HostJoinable {
		t.Fatalf("query: %+v", r)
	}
	r := mustHandle(t, s, guestA, JoinHost(id), now)
	if !r.HasSecret || r.Secret != secret || r.At.IsValid() {
		t.Fatalf("join: %+v", r)
	}
	if r := mustHandle(t, s, guestA, RegisterGuest(r.Secret), now); !r.Registered {
		t.Fatalf("register: %+v", r)
	}
	// The binding lives while its host says it again; then it is offline.
	later := now.Add(s.cfg.HostIDTTL + time.Second)
	s.handle(hostA, Keepalive(), later)
	s.sweep(later)
	if r := mustHandle(t, s, guestB, QueryHost(id), later); r.HostState != HostOffline {
		t.Fatalf("stale: %+v", r)
	}
	// Its session gone, it is offline at once.
	mustHandle(t, s, hostA, BindHostID(secret, hostKey, FlagHostOpen, netip.AddrPort{}), later)
	s.forgetForTest(hostA)
	if r := mustHandle(t, s, guestB, QueryHost(id), later); r.HostState != HostOffline {
		t.Fatalf("session gone: %+v", r)
	}
}

func TestAHostNotOpenToItsIDIsNotJoinableByIt(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	// Invite only (or closed): online, but its ID gives no secret.
	id := boundHost(t, s, false, now)
	if r := mustHandle(t, s, guestA, QueryHost(id), now); r.HostState != HostOnline {
		t.Fatalf("query: %+v", r)
	}
	if r := mustHandle(t, s, guestA, JoinHost(id), now); r.HasSecret || !r.HasHostState || r.HostState != HostOnline {
		t.Fatalf("join: %+v", r)
	}
	// Full: online, not joinable.
	mustHandle(t, s, hostA, BindHostID(secret, hostKey, FlagHostOpen, netip.AddrPort{}), now)
	for i := range s.cfg.MaxGuests {
		g := netip.AddrPortFrom(netip.AddrFrom4([4]byte{203, 0, 113, byte(100 + i)}), 6000)
		mustHandle(t, s, g, RegisterGuest(secret), now)
	}
	if r := mustHandle(t, s, guestA, JoinHost(id), now); r.HasSecret || r.HostState != HostOnline {
		t.Fatalf("full: %+v", r)
	}
}

func TestOnlyTheKeyBindsAHostID(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, true, now)
	// A guest knows the ID, not the key: the ID used as a key binds another
	// ID, never this one, and only for a session of its own.
	if r := mustHandle(t, s, guestA, BindHostID(secret, id, FlagHostOpen, netip.AddrPort{}), now); r.Error != ErrNoSession {
		t.Fatalf("a guest's bind: %+v", r)
	}
	if HostIDOf(id) == id {
		t.Fatal("an ID is its own key")
	}
	// Another address with the host's secret and key: not the session's host.
	if r := mustHandle(t, s, nobody, BindHostID(secret, hostKey, FlagHostOpen, netip.AddrPort{}), now); r.Error != ErrNoSession {
		t.Fatalf("a stranger's bind: %+v", r)
	}
	if r := mustHandle(t, s, guestB, JoinHost(id), now); r.Secret != secret {
		t.Fatalf("still the host's: %+v", r)
	}
}

func TestHostIDsCannotBeGuessedOrListed(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	boundHost(t, s, true, now)
	// A random ID reads as an offline host: nothing tells it from a host
	// that is away; one source gets a burst, is told once, then nothing.
	for i := range s.cfg.HostLookupBurst {
		var guess [HostIDSize]byte
		_, _ = rand.Read(guess[:])
		r := mustHandle(t, s, nobody, JoinHost(guess), now)
		if r.HasSecret || !r.HasHostState || r.HostState != HostOffline {
			t.Fatalf("guess %d: %+v", i, r)
		}
	}
	if r := mustHandle(t, s, nobody, QueryHost(HostIDOf(hostKey)), now); r.Error != ErrSlowDown {
		t.Fatalf("over the burst: %+v", r)
	}
	if _, ok := s.handle(nobody, QueryHost(HostIDOf(hostKey)), now); ok {
		t.Fatal("answered again while over the limit")
	}
	if r := mustHandle(t, s, nobody, QueryHost(HostIDOf(hostKey)), now.Add(s.cfg.HostLookupInterval)); r.HostState != HostJoinable {
		t.Fatalf("after the refill: %+v", r)
	}
	// Bindings are capped per source: a flood of keys binds no more.
	for i := range s.cfg.MaxHostIDsPerSource + 2 {
		key := [HostIDSize]byte{byte(i), 7}
		sec := [SecretSize]byte{byte(i), 7}
		at := netip.MustParseAddrPort("192.0.2.20:27460") // a session elsewhere: the key alone
		r := mustHandle(t, s, guestB, BindHostID(sec, key, FlagHostOpen, at), now)
		if (i < s.cfg.MaxHostIDsPerSource) != r.HasHostBound {
			t.Fatalf("bind %d: %+v", i, r)
		}
	}
}

func TestHostLookupsAreApartFromCodeLookups(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, true, now)
	code := codeOf(t, s, now)
	// Every host lookup spent: a code lookup is still answered; every code
	// lookup spent (and failures), a host lookup still is.
	for range s.cfg.HostLookupBurst {
		mustHandle(t, s, guestA, QueryHost(id), now)
	}
	if r := mustHandle(t, s, guestA, ResolveCode(code), now); !r.HasSecret {
		t.Fatalf("code after host lookups: %+v", r)
	}
	for range s.cfg.CodeLookupBurst {
		mustHandle(t, s, guestB, ResolveCode(otherThan(code)), now)
	}
	if r := mustHandle(t, s, guestB, QueryHost(id), now); r.HostState != HostJoinable {
		t.Fatalf("host after code lookups: %+v", r)
	}
	if s.failures != s.cfg.CodeLookupBurst {
		t.Fatalf("host lookups counted as code failures: %d", s.failures)
	}
}

func TestHostIDRepliesAreSmall(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, true, now)
	v6 := netip.MustParseAddrPort("[2001:db8::20]:27460")
	for _, c := range []struct {
		from netip.AddrPort
		req  []byte
	}{
		{hostA, BindHostID(secret, hostKey, FlagHostOpen, netip.AddrPort{})},
		{hostA, BindHostIDAfter(secret, hostKey, 0, netip.AddrPort{}, [SecretSize]byte{8})},
		{guestA, JoinHostAgain(HostIDOf(hostKey), [SecretSize]byte{8})},
		{nobody, BindHostID(secret, [HostIDSize]byte{1}, FlagHostOpen, v6)},
		{nobody, QueryHost(id)},
		{guestA, JoinHost(id)},
		{guestB, JoinHost([HostIDSize]byte{3})},
	} {
		out, ok := s.handle(c.from, c.req, now)
		if ok && len(out.data) > len(c.req) {
			t.Fatalf("answer of %d bytes to a %d-byte request", len(out.data), len(c.req))
		}
	}
	// A session elsewhere: its replica's address comes with the secret.
	mustHandle(t, s, nobody, BindHostID([SecretSize]byte{4}, [HostIDSize]byte{1}, FlagHostOpen, v6), now)
	if r := mustHandle(t, s, guestA, JoinHost(HostIDOf([HostIDSize]byte{1})), now); r.At != v6 || r.Secret != ([SecretSize]byte{4}) {
		t.Fatalf("elsewhere: %+v", r)
	}
}

func TestAHostIDLivesOnItsOwner(t *testing.T) {
	now := time.Now()
	// An ID each replica of three owns: the others and the entrance send it there.
	for shard := range 3 {
		var key [HostIDSize]byte
		for i := 0; ; i++ {
			key = [HostIDSize]byte{byte(i), byte(i >> 8), 0x77}
			if r := replica(t, 3, 0); func() int { _, sh := r.hostOwner(HostIDOf(key)); return sh }() == shard {
				break
			}
		}
		id := HostIDOf(key)
		for other := range 3 {
			s := replica(t, 3, other)
			r := mustHandle(t, s, guestA, QueryHost(id), now)
			if other == shard {
				if !r.HasHostState || r.HostState != HostOffline {
					t.Fatalf("owner %d: %+v", shard, r)
				}
				continue
			}
			if r.Redirect != fleet[shard] {
				t.Fatalf("replica %d for owner %d: %+v", other, shard, r)
			}
			out, ok := s.handleFront(guestA, JoinHost(id), now)
			if f := mustReply(t, out, ok); f.Redirect != fleet[shard] {
				t.Fatalf("entrance for owner %d: %+v", shard, f)
			}
		}
	}
}

// An invite-only host whose address changed has a new session. A guest of the
// one before finds it by the host's ID with that session's secret; nobody else
// does, and is told what it was told before.
func TestAGuestFindsItsInviteOnlyHostThatMoved(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, false, now)
	moved, again := netip.MustParseAddrPort("198.51.100.77:5000"), netip.MustParseAddrPort("198.51.100.78:5000")
	second, third := [SecretSize]byte{2, 2}, [SecretSize]byte{3, 3}
	bind := func(from netip.AddrPort, sec, was [SecretSize]byte, at time.Time) {
		t.Helper()
		mustHandle(t, s, from, RegisterHost(sec, token), at)
		if r := mustHandle(t, s, from, BindHostIDAfter(sec, hostKey, 0, netip.AddrPort{}, was), at); r.HostState != HostOnline {
			t.Fatalf("bind: %+v", r)
		}
	}
	ask := func(sec [SecretSize]byte, at time.Time) Reply {
		t.Helper()
		return mustHandle(t, s, guestA, JoinHostAgain(id, sec), at)
	}
	refused := func(what string, r Reply) {
		t.Helper()
		if r.HasSecret || r.HostState != HostOnline {
			t.Fatalf("%s: %+v", what, r)
		}
	}
	// Still in its session: found there (its relay may have changed).
	if r := ask(secret, now); r.Secret != secret {
		t.Fatalf("the same session: %+v", r)
	}
	now = now.Add(5 * time.Second)
	bind(moved, second, secret, now)
	if r := ask(secret, now); !r.HasSecret || r.Secret != second {
		t.Fatalf("a guest of the session before: %+v", r)
	}
	// The plain form follows it (for a relay that knows no other): it stands.
	mustHandle(t, s, moved, BindHostID(second, hostKey, 0, netip.AddrPort{}), now)
	if r := ask(secret, now); r.Secret != second {
		t.Fatalf("after the plain form: %+v", r)
	}
	refused("a stranger", mustHandle(t, s, nobody, JoinHost(id), now))
	refused("a wrong secret", ask([SecretSize]byte{9, 9, 8}, now))
	refused("no secret", ask([SecretSize]byte{}, now))
	// A wrong one costs a lookup as any, and is told the same bytes: nothing
	// says that the host moved, nor that it knows of a session before.
	plain, _ := s.handle(guestB, JoinHost(id), now)
	tokens := s.hostLookups[sourceOf(guestB)].tokens
	wrong, _ := s.handle(guestB, JoinHostAgain(id, [SecretSize]byte{7}), now)
	if !bytes.Equal(plain.data, wrong.data) || s.hostLookups[sourceOf(guestB)].tokens != tokens-1 {
		t.Fatalf("a wrong secret: %x, none: %x", wrong.data, plain.data)
	}
	// Who knows the ID, or the session's secret, cannot say it goes on in one
	// of theirs: that takes the host's key.
	thief := [SecretSize]byte{6, 6}
	mustHandle(t, s, nobody, RegisterHost(thief, token), now)
	mustHandle(t, s, nobody, BindHostIDAfter(thief, id, 0, netip.AddrPort{}, second), now)
	if r := ask(secret, now); r.Secret != second {
		t.Fatalf("taken by who has no key: %+v", r)
	}
	// Moved once more while the guest was away: found all the same.
	now = now.Add(20 * time.Second)
	bind(again, third, second, now)
	if r := ask(secret, now); r.Secret != third {
		t.Fatalf("moved twice: %+v", r)
	}
	// Not for ever.
	later := now.Add(hostWasFor)
	bind(again, third, second, later)
	refused("too late", ask(second, later))
}

// The line was down for longer than a binding lives (a router that starts
// again), or the relay started again: the host's word is enough.
func TestAHostThatMovedAfterALongCutKeepsItsGuests(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, false, now)
	now = now.Add(100 * time.Second)
	s.sweep(now)
	if len(s.hosts) != 0 {
		t.Fatal("the binding is still there")
	}
	moved, second := netip.MustParseAddrPort("198.51.100.77:5000"), [SecretSize]byte{2, 2}
	mustHandle(t, s, moved, RegisterHost(second, token), now)
	mustHandle(t, s, moved, BindHostIDAfter(second, hostKey, 0, netip.AddrPort{}, secret), now)
	if r := mustHandle(t, s, guestA, JoinHostAgain(id, secret), now); r.Secret != second {
		t.Fatalf("after a long cut: %+v", r)
	}
}

// A host that begins another invite-only session says nothing of the one
// before: its guests are not let in.
func TestANewInviteOnlySessionForgetsTheOneBefore(t *testing.T) {
	now := time.Now()
	s := newServer(t)
	id := boundHost(t, s, false, now)
	second := [SecretSize]byte{2, 2}
	from := netip.MustParseAddrPort("198.51.100.77:5000")
	mustHandle(t, s, from, RegisterHost(second, token), now)
	mustHandle(t, s, from, BindHostID(second, hostKey, 0, netip.AddrPort{}), now)
	if r := mustHandle(t, s, guestA, JoinHostAgain(id, secret), now); r.HasSecret || r.HostState != HostOnline {
		t.Fatalf("a guest of the evening before: %+v", r)
	}
	// Its session gone, the host is offline to its guest too.
	s.forgetForTest(from)
	if r := mustHandle(t, s, guestA, JoinHostAgain(id, second), now); r.HasSecret || r.HostState != HostOffline {
		t.Fatalf("offline: %+v", r)
	}
}
