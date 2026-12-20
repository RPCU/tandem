package relay

// The lobby list (docs/architecture/relay.md, "The lobby list"): sessions
// whose host chose "public" are listed to anyone, a page at a time.
//
// Opt-in: a session is listed only while its registered host says so
// (Announce, from its address with its secret, every refresh), shown only
// while it has a live join code, and forgotten ListingTTL after the host's
// last Announce or with its session. Nothing else is ever listed: private
// sessions, their codes, host IDs and addresses stay where they were.
//
// An entry carries what the co-op menu shows and what joining needs: the
// session's join code (joined the usual way, ResolveCode), the host's name,
// players and the most it takes, the protocol version, the game's patch,
// tandem's release, whether Phantom Liberty is there; and the page, the
// relay's region label. No address, no secret.
//
// Amplification: ListSessions is answered from an unregistered address, so
// the request is padded (MinListRequest to MaxListRequest bytes, the
// client's choice) and the page fits in it: no reply is larger than the
// request that caused it. A cursor (region, replica, the last code seen)
// walks the whole world one page at a time: a page that ends its replica's
// listings names the next replica, or the next region's entrance, or the
// end. A cursor naming another replica or region is redirected there.
//
// Rate: list requests are limited per source on a bucket of their own
// (ListBurst, then one per ListInterval) and in all (MaxListsPerMinute for
// the whole world, each replica of each region its share), apart from the
// code lookups and their failure budget.

import (
	"bytes"
	"crypto/subtle"
	"encoding/binary"
	"net/netip"
	"slices"
	"time"
	"unicode/utf8"
)

const (
	// A registered host's listing (or its end): secret, flags, players,
	// max, protocol, game patch, release, name; padded to 64.
	typeAnnounce msgType = 29
	// The relay's answer to it: ListedNot, ListedShown or ListedRefused.
	typeListed msgType = 30
	// Anyone: a page of the listed sessions from a cursor, padded to the
	// page it asks for.
	typeListSessions msgType = 31
	// The page.
	typeSessionList msgType = 32
)

// Announce's flags.
const (
	// List the session (0: take it off the list).
	ListPublic byte = 1
	// The host's game has Phantom Liberty (an entry's flags carry it too).
	ListExpansion byte = 2
)

// Listed's states.
const (
	ListedNot byte = 0
	// In the list (shown while the session has a live join code).
	ListedShown byte = 1
	// Refused: a name that is empty, too long or not printable UTF-8.
	ListedRefused byte = 2
)

const (
	// A listed host's name, in bytes of UTF-8 (the game cuts it at a
	// character before sending).
	MaxListedName = 24
	// A relay's region label (--region-name), in bytes of printable ASCII.
	MaxRegionLabel = 12
	// A list request's size: at least 64 (every registration-type request
	// is), at most what one datagram should carry.
	MinListRequest = registerSize
	MaxListRequest = 1200
	// A cursor that ends the walk.
	ListEnd byte = 0xFF
)

// listEntryFixed is an entry without its name; listPageFixed a page without
// its label and entries. The smallest request holds the largest entry
// under the largest label: every page has room for one.
const (
	listEntryFixed = CodeSize + 1 + 1 + 1 + 2 + 2 + 3 + 1
	listPageFixed  = headerSize + 4 + 1 + 1
)

// Listing is what a public session's host says of it.
type Listing struct {
	Public    bool
	Expansion bool
	// Players in the session (with the host), and the most it takes.
	Players, Max byte
	Protocol     uint16
	// The game's patch, 2.51 as {2, 51}; tandem's release, 0.4.0 as {0, 4, 0}.
	Game    [2]byte
	Release [3]byte
	Name    string
}

// ListedSession is one entry of a page: the session's join code and its
// listing.
type ListedSession struct {
	Code string
	Listing
}

// SessionPage is a ListSessions answer: the replica that gave it (its
// region and shard, and its region's label), its entries, and where the
// walk goes next: the same replica again (more there, after the last
// entry's code), another, or ListEnd.
type SessionPage struct {
	Region, Shard         byte
	NextRegion, NextShard byte
	Label                 string
	Sessions              []ListedSession
}

// More is true when this replica has more after this page: ask it again
// with the last entry's code.
func (p SessionPage) More() bool { return p.NextRegion == p.Region && p.NextShard == p.Shard }

// Done is true when the walk is over.
func (p SessionPage) Done() bool { return p.NextRegion == ListEnd }

// listCursor is where a ListSessions starts: a replica and, on it, the
// codes after `after` (zeros: from the first).
type listCursor struct {
	region, shard byte
	after         [CodeSize]byte
}

type listing struct {
	Listing
	seen time.Time
}

func printableName(name string) bool {
	if name == "" || len(name) > MaxListedName || !utf8.ValidString(name) {
		return false
	}
	for _, r := range name {
		if r < 0x20 || r == 0x7F || (r >= 0x80 && r < 0xA0) {
			return false
		}
	}
	return true
}

func printableLabel(label string) bool {
	if len(label) > MaxRegionLabel {
		return false
	}
	for i := 0; i < len(label); i++ {
		if label[i] < 0x20 || label[i] > 0x7E {
			return false
		}
	}
	return true
}

func appendListingFields(b []byte, l Listing) []byte {
	b = append(b, l.Players, l.Max)
	b = binary.BigEndian.AppendUint16(b, l.Protocol)
	b = append(b, l.Game[:]...)
	b = append(b, l.Release[:]...)
	return append(append(b, byte(len(l.Name))), l.Name...)
}

// readListingFields reads what appendListingFields wrote (flags apart);
// rest is what follows the name.
func readListingFields(b []byte) (l Listing, rest []byte, ok bool) {
	if len(b) < listEntryFixed-CodeSize-1 {
		return l, nil, false
	}
	l.Players, l.Max = b[0], b[1]
	l.Protocol = binary.BigEndian.Uint16(b[2:])
	copy(l.Game[:], b[4:6])
	copy(l.Release[:], b[6:9])
	n := int(b[9])
	if n > MaxListedName || len(b) < 10+n {
		return l, nil, false
	}
	l.Name = string(b[10 : 10+n])
	return l, b[10+n:], true
}

// Announce builds a registered host's listing: Public set lists the session
// (again: every refresh), unset takes it off. A name longer than
// MaxListedName is cut (the game cuts it at a character first).
func Announce(secret [SecretSize]byte, l Listing) []byte {
	if len(l.Name) > MaxListedName {
		l.Name = l.Name[:MaxListedName]
	}
	b := append(header(typeAnnounce, registerSize), secret[:]...)
	var flags byte
	if l.Public {
		flags |= ListPublic
	}
	if l.Expansion {
		flags |= ListExpansion
	}
	b = appendListingFields(append(b, flags), l)
	return append(b, make([]byte, registerSize-len(b))...)
}

// ListSessions builds a request for a page: from replica (region, shard),
// the codes after `after` ("" from the first), padded to size bytes
// (MinListRequest to MaxListRequest): the page fits in it.
func ListSessions(region, shard byte, after string, size int) []byte {
	size = min(max(size, MinListRequest), MaxListRequest)
	b := append(header(typeListSessions, size), region, shard)
	var raw [CodeSize]byte
	copy(raw[:], after)
	b = append(b, raw[:]...)
	return append(b, make([]byte, size-len(b))...)
}

// parseLobby reads Announce and ListSessions into d.
func parseLobby(d datagram, b []byte) (datagram, error) {
	body := b[headerSize:]
	switch d.kind {
	case typeAnnounce:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		flags := body[SecretSize]
		l, _, ok := readListingFields(body[SecretSize+1:])
		if !ok {
			return d, errMalformed
		}
		l.Public, l.Expansion = flags&ListPublic != 0, flags&ListExpansion != 0
		d.listing = l
	case typeListSessions:
		if len(b) < MinListRequest || len(b) > MaxListRequest {
			return d, errMalformed
		}
		d.cursor.region, d.cursor.shard = body[0], body[1]
		copy(d.cursor.after[:], body[2:2+CodeSize])
	}
	return d, nil
}

func appendListed(b []byte, state byte) []byte {
	return append(appendHeader(b, typeListed), state)
}

// parseLobbyReply reads Listed and SessionList.
func parseLobbyReply(b []byte) (Reply, error) {
	body := b[headerSize:]
	switch msgType(b[4]) {
	case typeListed:
		if len(body) != 1 || body[0] > ListedRefused {
			return Reply{}, errMalformed
		}
		return Reply{HasListed: true, ListedState: body[0]}, nil
	case typeSessionList:
		if len(body) < 6 {
			return Reply{}, errMalformed
		}
		p := SessionPage{Region: body[0], Shard: body[1], NextRegion: body[2], NextShard: body[3]}
		n := int(body[4])
		if n > MaxRegionLabel || len(body) < 5+n+1 {
			return Reply{}, errMalformed
		}
		p.Label = string(body[5 : 5+n])
		count, rest := int(body[5+n]), body[6+n:]
		for range count {
			if len(rest) < CodeSize+1 {
				return Reply{}, errMalformed
			}
			e := ListedSession{Code: string(rest[:CodeSize])}
			flags := rest[CodeSize]
			l, after, ok := readListingFields(rest[CodeSize+1:])
			if !ok {
				return Reply{}, errMalformed
			}
			l.Public, l.Expansion = true, flags&ListExpansion != 0
			e.Listing, rest = l, after
			p.Sessions = append(p.Sessions, e)
		}
		if len(rest) != 0 {
			return Reply{}, errMalformed
		}
		return Reply{HasPage: true, Page: p}, nil
	}
	return Reply{}, errMalformed
}

// announce keeps or drops a session's listing: from its host only (its
// address and its secret), anyone else gets nothing. Its request is 64
// bytes, the answer 6. Under s.mu.
func (s *Server) announce(out []byte, from netip.AddrPort, d datagram, size int, now time.Time) ([]byte, bool) {
	c := s.clients.get(from)
	if c == nil || c != c.session.host || subtle.ConstantTimeCompare(c.session.secret[:], d.secret[:]) != 1 {
		s.Metrics.dropped(dropUnknown)
		return out, false
	}
	if s.overRate(c, size, s.mono(now)) {
		return out, false
	}
	c.lastSeen.Store(s.mono(now))
	sess := c.session
	switch {
	case !d.listing.Public:
		sess.listing = nil
		return appendListed(out, ListedNot), true
	case !printableName(d.listing.Name):
		sess.listing = nil
		return appendListed(out, ListedRefused), true
	}
	if sess.listing == nil {
		s.log.Info("session listed", "host", from)
	}
	sess.listing = &listing{Listing: d.listing, seen: now}
	return appendListed(out, ListedShown), true
}

// listShown: the session's listing, when it is shown now (said again within
// ListingTTL, and a live code to join it by). Under s.mu.
func (s *Server) listShown(sess *session, now time.Time) bool {
	return sess.listing != nil && now.Sub(sess.listing.seen) <= s.cfg.ListingTTL &&
		sess.code != "" && now.Before(sess.codeExpires)
}

// allowList spends one of the source's list requests and one of our share
// of the world's. answer: tell it it is over (once per refill per source;
// after that it is ignored).
func (s *Server) allowList(from netip.AddrPort, now time.Time) (allowed, answer bool) {
	key := sourceOf(from)
	b := s.listLookups[key]
	if b == nil {
		if len(s.listLookups) >= s.cfg.MaxLookupSources {
			return false, false
		}
		b = &lookupBucket{tokens: s.cfg.ListBurst, last: now}
		s.listLookups[key] = b
	}
	if n := int(now.Sub(b.last) / s.cfg.ListInterval); n > 0 {
		b.tokens = min(s.cfg.ListBurst, b.tokens+n)
		b.last = b.last.Add(time.Duration(n) * s.cfg.ListInterval)
		b.warned = false
	}
	if now.Sub(s.listWindow) >= time.Minute {
		s.listWindow, s.lists = now, 0
	}
	if b.tokens == 0 || s.lists >= s.listCap {
		answer = !b.warned
		b.warned = true
		return false, answer
	}
	b.tokens--
	s.lists++
	return true, true
}

// listElsewhere is where a cursor's request goes when it names another
// region or replica (ok false: us). bad: a cursor naming no replica there
// is (dropped).
func (s *Server) listElsewhere(c listCursor) (to netip.AddrPort, elsewhere, bad bool) {
	regions := max(len(s.cfg.Regions), 1)
	switch {
	case int(c.region) >= regions:
		return to, false, true
	case int(c.region) != s.cfg.Region:
		return s.cfg.Regions[c.region], true, false
	case int(c.shard) >= s.replicas():
		return to, false, true
	case int(c.shard) != s.cfg.Shard:
		return s.cfg.Peers[c.shard], true, false
	}
	return to, false, false
}

// nextReplica is where the walk goes once our listings are done: our
// region's next replica, the next region's first, or the end.
func (s *Server) nextReplica() (region, shard byte) {
	switch {
	case s.cfg.Shard+1 < s.replicas():
		return byte(s.cfg.Region), byte(s.cfg.Shard + 1)
	case s.cfg.Region+1 < len(s.cfg.Regions):
		return byte(s.cfg.Region + 1), 0
	}
	return ListEnd, ListEnd
}

// listSessions answers a page of our listings after the cursor's code, in
// code order, as many as fit in the request's own size (a reply is never
// larger than its request), or sends the request to the replica its cursor
// names. Under s.mu.
func (s *Server) listSessions(out []byte, from, who netip.AddrPort, d datagram, size int, now time.Time) ([]byte, bool) {
	source := who
	if !source.IsValid() {
		source = from
	}
	allowed, answer := s.allowList(source, now)
	if !allowed {
		s.Metrics.list(listLimited)
		if answer {
			return appendError(out, ErrSlowDown), true
		}
		return out, false
	}
	to, elsewhere, bad := s.listElsewhere(d.cursor)
	if bad {
		s.Metrics.dropped(dropMalformed)
		return out, false
	}
	if elsewhere {
		s.Metrics.list(listRedirected)
		return appendRedirect(out, to), true
	}
	shown := s.listScratch[:0]
	for _, sess := range s.sessions {
		if s.listShown(sess, now) && bytes.Compare([]byte(sess.code), d.cursor.after[:]) > 0 {
			shown = append(shown, sess)
		}
	}
	slices.SortFunc(shown, func(a, b *session) int { return bytes.Compare([]byte(a.code), []byte(b.code)) })
	s.listScratch = shown[:0]

	label := s.cfg.RegionName
	start := len(out)
	out = append(appendHeader(out, typeSessionList), byte(s.cfg.Region), byte(s.cfg.Shard), 0, 0)
	out = append(append(out, byte(len(label))), label...)
	countAt := len(out)
	out = append(out, 0)
	count := 0
	for _, sess := range shown {
		l := sess.listing.Listing
		if count == 255 || len(out)-start+listEntryFixed+len(l.Name) > size {
			break
		}
		flags := byte(0)
		if l.Expansion {
			flags = ListExpansion
		}
		out = appendListingFields(append(append(out, sess.code...), flags), l)
		count++
	}
	out[countAt] = byte(count)
	next := start + headerSize + 2
	if count < len(shown) {
		out[next], out[next+1] = byte(s.cfg.Region), byte(s.cfg.Shard)
	} else {
		out[next], out[next+1] = s.nextReplica()
	}
	s.Metrics.list(listPage)
	return out, true
}

// frontList: the entrance sends a list request to the replica its cursor
// names (spending the source's list request: a walk through the entrance
// is no cheaper).
func (s *Server) frontList(out []byte, from, who netip.AddrPort, d datagram, now time.Time) ([]byte, bool) {
	source := who
	if !source.IsValid() {
		source = from
	}
	allowed, answer := s.allowList(source, now)
	if !allowed {
		s.Metrics.list(listLimited)
		if answer {
			return appendError(out, ErrSlowDown), true
		}
		return out, false
	}
	to, elsewhere, bad := s.listElsewhere(d.cursor)
	switch {
	case bad:
		s.Metrics.dropped(dropMalformed)
		return out, false
	case !elsewhere:
		to = s.self()
	}
	if !to.IsValid() {
		return out, false
	}
	s.Metrics.list(listRedirected)
	return appendRedirect(out, to), true
}

// sweepLists forgets full list buckets and stale listings. Under s.mu.
func (s *Server) sweepLists(now time.Time) {
	full := time.Duration(s.cfg.ListBurst) * s.cfg.ListInterval
	for key, b := range s.listLookups {
		if now.Sub(b.last) >= full {
			delete(s.listLookups, key)
		}
	}
	for _, sess := range s.sessions {
		if sess.listing != nil && now.Sub(sess.listing.seen) > s.cfg.ListingTTL {
			sess.listing = nil
		}
	}
}

// listedCount: the sessions listed now (a gauge).
func (s *Server) listedCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	now, n := time.Now(), 0
	for _, sess := range s.sessions {
		if s.listShown(sess, now) {
			n++
		}
	}
	return n
}
