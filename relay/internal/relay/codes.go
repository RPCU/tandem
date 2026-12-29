package relay

import (
	"bytes"
	"net/netip"
	"time"
)

// Trading a join code for its session's secret, and what keeps codes from
// being guessed without letting wrong codes keep everybody out.
//
// What bounds a guesser is the wrong codes answered in a minute, whoever
// asks (MaxCodeFailuresPerMinute): past it even a right code is refused.
// One pot for everybody was emptied by a dozen addresses, each at the pace
// it is allowed. So the pot has two halves:
//
//   - anyone's: a ResolveCode is answered as it comes, while it lasts;
//   - then the proved lookups': a ResolveCode is answered with a Challenge
//     (stateless, open.go's), and its answer (ResolveCodeProved) says the
//     address is real (a datagram can name any) and cost its sender some
//     work. A source with CodeStrikes wrong codes in this half waits for the
//     other one, for CodeStrikesKept.
//
// Emptying the second half takes failCap/2/CodeStrikes new addresses a
// minute, all day long (by default 20: 28 800 a day). The guesses allowed
// are the same as with one pot.

// CodeStrikes is how many wrong codes a source may have in the proved
// lookups' half: a player who mistypes twice still gets in.
const CodeStrikes = 3

// CodeStrikesKept is how long they are remembered, from the first. The
// sources kept are bounded by the half itself: a wrong code each at most.
const CodeStrikesKept = 24 * time.Hour

type codeStrikes struct {
	n     int
	first time.Time
}

// networkOf is who a wrong code is remembered for: an IPv4 address, an IPv6
// /48 (one customer often holds a whole /56 or /48, thousands of /64).
func networkOf(addr netip.AddrPort) netip.Prefix {
	a := addr.Addr().Unmap()
	bits := 32
	if a.Is6() {
		bits = 48
	}
	p, _ := a.Prefix(bits)
	return p
}

type lookupVerdict int

const (
	lookupGo      lookupVerdict = iota
	lookupProve                 // answered with a challenge
	lookupWait                  // told to slow down (once per refill)
	lookupIgnored               // over its limit, and told so already
)

// allowLookup spends one of the source's lookups, unless it must prove
// itself first (nothing is spent, nothing kept) or wait.
func (s *Server) allowLookup(from netip.AddrPort, proved bool, now time.Time) lookupVerdict {
	if now.Sub(s.failWindow) >= time.Minute {
		s.failWindow, s.failures, s.provedFails = now, 0, 0
	}
	pressed := s.failures-s.provedFails >= s.openFails
	key := sourceOf(from)
	b := s.lookups[key]
	if !proved && (pressed || (b == nil && len(s.lookups) >= s.cfg.MaxLookupSources)) {
		return lookupProve
	}
	if b == nil {
		if len(s.lookups) >= s.cfg.MaxLookupSources {
			// It is really there: it takes the place of any other.
			for other := range s.lookups {
				delete(s.lookups, other)
				break
			}
		}
		b = &lookupBucket{tokens: s.cfg.CodeLookupBurst, last: now}
		s.lookups[key] = b
	}
	if n := int(now.Sub(b.last) / s.cfg.CodeLookupInterval); n > 0 {
		b.tokens = min(s.cfg.CodeLookupBurst, b.tokens+n)
		b.last = b.last.Add(time.Duration(n) * s.cfg.CodeLookupInterval)
		b.warned = false
	}
	known := s.strikes[networkOf(from)]
	if b.tokens == 0 || (pressed && (s.failures >= s.failCap || (known != nil && known.n >= CodeStrikes))) {
		if b.warned {
			return lookupIgnored
		}
		b.warned = true
		return lookupWait
	}
	b.tokens--
	return lookupGo
}

// wrongCode counts a code that named no session: from anyone's half while it
// lasts, else from the proved lookups', and against its source there.
func (s *Server) wrongCode(from netip.AddrPort, now time.Time) {
	pressed := s.failures-s.provedFails >= s.openFails
	s.failures++
	if !pressed {
		return
	}
	s.provedFails++
	key := networkOf(from)
	k := s.strikes[key]
	if k == nil || now.Sub(k.first) >= CodeStrikesKept {
		k = &codeStrikes{first: now}
		s.strikes[key] = k
	}
	k.n++
}

func (s *Server) sweepStrikes(now time.Time) {
	for key, k := range s.strikes {
		if now.Sub(k.first) >= CodeStrikesKept {
			delete(s.strikes, key)
		}
	}
}

// resolveCode trades a live join code for its session's secret, or sends
// the guest to the replica owning the code. Like the registrations it may
// answer an unregistered address: its request is padded to 64 bytes, every
// answer is at most 26. A redirect spends the source's lookup here (and the
// owner spends another): a flood across replicas is no cheaper than one at
// the owner. It is not a failure: the owner counts those, and the
// redirect says nothing about whether the code is live.
func (s *Server) resolveCode(out []byte, from, who netip.AddrPort, d datagram, front bool, now time.Time) ([]byte, bool) {
	// Limited by who asks: behind a proxy, its client (one we do not know
	// of yet shares the proxy's budget).
	source := who
	if !source.IsValid() {
		source = from
	}
	proved := d.kind == typeResolveCodeProved
	if proved && !s.challengeMet(from, d, now) {
		return s.appendChallenge(out, from, now), true
	}
	switch s.allowLookup(source, proved, now) {
	case lookupProve:
		s.Metrics.lookup(lookupChallenged)
		return s.appendChallenge(out, from, now), true
	case lookupWait:
		s.Metrics.lookup(lookupLimited)
		return appendError(out, ErrSlowDown), true
	case lookupIgnored:
		s.Metrics.lookup(lookupLimited)
		return out, false
	}
	var sess *session
	code, ok := NormalizeCode(string(bytes.TrimRight(d.code[:], "\x00")))
	if ok {
		// Another region's code: to its entrance (which sends it to the
		// owner); another replica's: to it.
		switch region, shard := s.ownerOf(code); {
		case region != s.cfg.Region:
			s.Metrics.lookup(lookupRedirected)
			return appendRedirect(out, s.cfg.Regions[region]), true
		case shard != s.cfg.Shard:
			s.Metrics.lookup(lookupRedirected)
			return appendRedirect(out, s.cfg.Peers[shard]), true
		}
		sess = s.codes[code]
	}
	if sess == nil || !now.Before(sess.codeExpires) {
		s.wrongCode(source, now)
		s.Metrics.lookup(lookupUnknown)
		return appendError(out, ErrNoCode), true
	}
	if front {
		// Ours: the guest registers here, so it asks here.
		s.Metrics.lookup(lookupRedirected)
		return appendRedirect(out, s.self()), true
	}
	s.Metrics.lookup(lookupFound)
	return appendSecret(out, sess.secret), true
}
