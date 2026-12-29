package relay

import (
	"net/netip"
	"testing"
	"time"
)

// A player whose game ended or who left stays registered until it idles out
// (IdleTimeout): it must not keep the living out meanwhile.

// Three players lose the host for a moment, load their own saves and join
// again, twice: each time from a new socket, the old one never heard again.
func TestGoneGuestsDoNotFillASession(t *testing.T) {
	s := newServer(t)
	now := time.Now()
	key := [HostIDSize]byte{1, 2, 3}
	mustHandle(t, s, hostA, RegisterHost(secret, token), now)
	mustHandle(t, s, hostA, BindHostID(secret, key, FlagHostOpen, netip.AddrPort{}), now)
	port := uint16(7000)
	for round := range 4 {
		for player := range 3 {
			port++
			from := netip.AddrPortFrom(netip.AddrFrom4([4]byte{203, 0, 113, byte(20 + player)}), port)
			if r := mustHandle(t, s, from, JoinHost(HostIDOf(key)), now); r.Secret != secret {
				t.Fatalf("round %d, player %d by the host's ID: %+v", round, player, r)
			}
			if r := mustHandle(t, s, from, RegisterGuest(secret), now); !r.Registered {
				t.Fatalf("round %d, player %d: %+v", round, player, r)
			}
		}
		now = now.Add(goneAfter + time.Second)
		mustHandle(t, s, hostA, RegisterHost(secret, token), now)
		mustHandle(t, s, hostA, BindHostID(secret, key, FlagHostOpen, netip.AddrPort{}), now)
	}
	if n := len(s.sessions[secret].guests); n > s.cfg.MaxGuests {
		t.Fatalf("%d guests in a session", n)
	}
}

// One still heard is never put out: the session is full.
func TestLivingGuestsKeepTheirPlaces(t *testing.T) {
	s := newServer(t)
	now := time.Now()
	mustHandle(t, s, hostA, RegisterHost(secret, token), now)
	guest := func(i int) netip.AddrPort {
		return netip.AddrPortFrom(netip.MustParseAddr("203.0.113.20"), uint16(7000+i))
	}
	for i := range s.cfg.MaxGuests {
		mustHandle(t, s, guest(i), RegisterGuest(secret), now)
	}
	now = now.Add(goneAfter - time.Second)
	for i := range s.cfg.MaxGuests {
		if i != 2 {
			s.handle(guest(i), Data(0, []byte("here")), now)
		}
	}
	if r := mustHandle(t, s, guestA, RegisterGuest(secret), now); r.Error != ErrSessionFull {
		t.Fatalf("one silent for less than goneAfter made room: %+v", r)
	}
	now = now.Add(2 * time.Second)
	if r := mustHandle(t, s, guestA, RegisterGuest(secret), now); !r.Registered {
		t.Fatalf("the silent one made no room: %+v", r)
	}
	if s.clients.get(guest(2)) != nil {
		t.Fatal("the silent one is still registered")
	}
	if r := mustHandle(t, s, guestB, RegisterGuest(secret), now); r.Error != ErrSessionFull {
		t.Fatalf("a living one was put out: %+v", r)
	}
}

// Every guest has the session's secret: only a guest's own key gets its channel
// from another address, or a player with the code took a partner's place as
// soon as that one was silent for a moment.
func TestAGuestsChannelIsAskedForWithItsOwnKey(t *testing.T) {
	s := newServer(t)
	now := time.Now()
	key, wrong := [GuestKeySize]byte{1, 2, 3}, [GuestKeySize]byte{1, 2, 4}
	mustHandle(t, s, hostA, RegisterHost(secret, token), now)
	ch := mustHandle(t, s, guestA, RegisterGuestAs(secret, key), now).Channel

	now = now.Add(2 * movedAfter) // silent, as one whose line hangs
	for name, req := range map[string][]byte{
		"another guest's key": RejoinGuestAs(secret, ch, wrong),
		"no key":              RejoinGuest(secret, ch),
	} {
		if r := mustHandle(t, s, nobody, req, now); !r.Registered || r.Channel == ch {
			t.Fatalf("%s: %+v", name, r)
		}
		s.forget(nobody)
	}
	out, ok := s.handle(guestA, Data(0, []byte("still here")), now)
	if r := mustReply(t, out, ok); out.to != hostA || r.Channel != ch {
		t.Fatalf("the silent one lost its place: %+v", r)
	}
	now = now.Add(2 * movedAfter)
	if r := mustHandle(t, s, guestB, RejoinGuestAs(secret, ch, key), now); r.Channel != ch {
		t.Fatalf("its own key, a new address: %+v", r)
	}
}

// A player's address changes mid-session (Wi-Fi to cable, a router that
// started again, a VPN): asked for from the new one, its channel is still
// its own, so the host's game hears the same player and nothing ends.
func TestAGuestKeepsItsChannelOverANewAddress(t *testing.T) {
	s := newServer(t)
	now := time.Now()
	mustHandle(t, s, hostA, RegisterHost(secret, token), now)
	ch := mustHandle(t, s, guestA, RegisterGuest(secret), now).Channel
	other := mustHandle(t, s, guestB, RegisterGuest(secret), now).Channel
	s.handle(guestA, Data(0, []byte("before")), now)

	moved := netip.MustParseAddrPort("192.0.2.40:6100")
	// Its game asks once it has heard nothing for a second: of a host that
	// only pings, half of that may have passed before the move. No answer
	// yet; it asks again.
	now = now.Add(movedAfter - 200*time.Millisecond)
	if out, ok := s.handle(moved, RejoinGuest(secret, ch), now); ok {
		t.Fatalf("answered %v while the old address may speak yet", out)
	}
	now = now.Add(500 * time.Millisecond)
	s.handle(guestB, Data(0, []byte("here")), now)
	if r := mustHandle(t, s, moved, RejoinGuest(secret, ch), now); r.Channel != ch {
		t.Fatalf("got channel %d, had %d", r.Channel, ch)
	}
	out, ok := s.handle(moved, Data(0, []byte("after")), now)
	if r := mustReply(t, out, ok); out.to != hostA || r.Channel != ch {
		t.Fatalf("to the host: %+v", r)
	}
	if out, ok = s.handle(hostA, Data(ch, []byte("back")), now); !ok || out.to != moved {
		t.Fatalf("from the host: to %v", out.to)
	}
	if _, ok = s.handle(guestA, Data(0, []byte("old")), now); ok {
		t.Fatal("the old address still speaks")
	}
	// One that speaks keeps its channel, whoever asks for it; so does one of
	// a session whose secret the asker does not have.
	for i := range 3 {
		s.handle(guestB, Data(0, []byte("here")), now)
		out, ok := s.handle(nobody, RejoinGuest(secret, other), now)
		if i < 2 && ok {
			t.Fatalf("asking %d: answered", i)
		} else if i == 2 {
			if r := mustReply(t, out, ok); !r.Registered || r.Channel == other {
				t.Fatalf("a living guest's channel asked for: %+v", r)
			}
		}
		now = now.Add(500 * time.Millisecond)
	}
	if r := mustHandle(t, s, nobody, RejoinGuest([SecretSize]byte{4}, ch), now); r.Error != ErrNoSession {
		t.Fatalf("another secret: %+v", r)
	}
}

// A host with no token that starts, stops and starts again (or crashes) is
// a new session each time: the third start in two minutes gets its place.
func TestAHostThatStartsAgainIsTaken(t *testing.T) {
	s := openServer(t)
	now := time.Now()
	ip := netip.MustParseAddr("198.51.100.30")
	for i := range 4 {
		from := netip.AddrPortFrom(ip, uint16(5000+i))
		if r := openHost(t, s, from, [SecretSize]byte{byte(i), 30}, now); !r.Registered {
			t.Fatalf("start %d: %+v", i, r)
		}
		now = now.Add(s.cfg.HostGone + time.Second)
	}
	if got := s.openCount(); got > s.cfg.MaxSessionsPerSource {
		t.Fatalf("%d sessions of one source", got)
	}
	// Two living ones are the most, still.
	for i := range s.cfg.MaxSessionsPerSource {
		openHost(t, s, netip.AddrPortFrom(ip, uint16(6000+i)), [SecretSize]byte{byte(i), 31}, now)
	}
	if r := openHost(t, s, netip.AddrPortFrom(ip, 6100), [SecretSize]byte{9, 31}, now); r.Error != ErrSourceBusy {
		t.Fatalf("a third living session: %+v", r)
	}
}
