package relay

import (
	"bytes"
	"crypto/ecdh"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"log/slog"
	"testing"
	"time"
)

// sealedServer: a relay that requires a token, with a seal key.
func sealedServer(t *testing.T) (*Server, [SealKeySize]byte) {
	t.Helper()
	private, public := NewSealKey()
	cfg := DefaultConfig()
	cfg.HostTokens = [][TokenSize]byte{token}
	cfg.Open = false
	cfg.SealKey = &private
	if err := cfg.Validate(); err != nil {
		t.Fatal(err)
	}
	return NewServer(cfg, slog.New(slog.NewTextHandler(io.Discard, nil))), public
}

func sealed(t *testing.T, relay [SealKeySize]byte, request []byte, at time.Time) []byte {
	t.Helper()
	b, err := SealRequest(relay, request, uint32(at.Unix()))
	if err != nil {
		t.Fatal(err)
	}
	if len(b) != sealedSize || bytes.Contains(b, request[headerSize:headerSize+SecretSize+TokenSize]) {
		t.Fatalf("sealed: %d bytes, %x", len(b), b)
	}
	return b
}

func TestSealedTokenRegisters(t *testing.T) {
	s, public := sealedServer(t)
	now := time.Now()
	req := sealed(t, public, RegisterHost(secret, token), now)
	if r := mustHandle(t, s, hostA, req, now); !r.Registered {
		t.Fatalf("sealed registration: %+v", r)
	}
	// Taken once: the same datagram again is a replay, answered nothing.
	s.forgetForTest(hostA)
	if out, ok := s.handle(hostA, req, now); ok {
		t.Fatalf("replay answered: %x", out.data)
	}
	// A fresh one is another datagram; a kept code's and a host ID's too.
	if r := mustHandle(t, s, hostA, sealed(t, public, RegisterHostKeep(secret, token, 3), now), now); !r.Registered {
		t.Fatalf("sealed keep: %+v", r)
	}
	key := [HostIDSize]byte{4, 4}
	if r := mustHandle(t, s, hostA, sealed(t, public, BindHostID(secret, key, FlagHostOpen, hostA), now), now); !r.HasHostBound {
		t.Fatalf("sealed host ID: %+v", r)
	}
	if s.Snapshot().Sealed != 3 {
		t.Fatalf("%d sealed", s.Snapshot().Sealed)
	}
}

func TestSealedRequestsAreChecked(t *testing.T) {
	s, public := sealedServer(t)
	now := time.Now()
	good := sealed(t, public, RegisterHost(secret, token), now)
	flipped := bytes.Clone(good)
	flipped[headerSize+SealKeySize+10] ^= 1
	_, other := NewSealKey()
	for name, b := range map[string][]byte{
		"flipped":     flipped,
		"short":       good[:len(good)-1],
		"another key": sealed(t, other, RegisterHost(secret, token), now),
		// Only requests carrying a secret travel sealed.
		"a guest": sealed(t, public, RegisterGuest(secret), now),
	} {
		if out, ok := s.handle(hostA, b, now); ok {
			t.Errorf("%s: answered %x", name, out.data)
		}
	}
	if n, _ := s.Counts(); n != 0 {
		t.Fatal("a session opened")
	}
}

func TestStaleSealIsAnsweredTheClock(t *testing.T) {
	s, public := sealedServer(t)
	now := time.Now()
	req := sealed(t, public, RegisterHost(secret, token), now.Add(-10*time.Minute))
	out, ok := s.handle(hostA, req, now)
	r := mustReply(t, out, ok)
	if !r.SealClock || r.Stamp != uint32(now.Unix()) || len(out.data) >= len(req) {
		t.Fatalf("stale: %+v (%d bytes)", r, len(out.data))
	}
	// Sent again on the relay's clock, it registers.
	if r := mustHandle(t, s, hostA, sealed(t, public, RegisterHost(secret, token), time.Unix(int64(r.Stamp), 0)), now); !r.Registered {
		t.Fatalf("on the relay's clock: %+v", r)
	}
	// A copy once its stamp is stale is refused for its stamp (its MAC
	// forgotten by then).
	later := now.Add(s.cfg.ChallengeTTL + 2*time.Minute)
	s.sweep(later)
	s.forgetForTest(hostA)
	if r := mustHandle(t, s, hostA, req, later); !r.SealClock {
		t.Fatalf("stale copy: %+v", r)
	}
}

func TestNoSealKeySaysSo(t *testing.T) {
	s := newServer(t)
	_, public := NewSealKey()
	req := sealed(t, public, RegisterHost(secret, token), time.Now())
	out, ok := s.handle(hostA, req, time.Now())
	if r := mustReply(t, out, ok); r.Error != ErrNoSeal || len(out.data) >= len(req) {
		t.Fatalf("no key: %+v", r)
	}
}

func TestSealedOnlyRefusesATokenInTheClear(t *testing.T) {
	s, public := sealedServer(t)
	s.cfg.SealedOnly = true
	now := time.Now()
	if r := mustHandle(t, s, hostA, RegisterHost(secret, token), now); r.Error != ErrBadToken {
		t.Fatalf("token in the clear: %+v", r)
	}
	if r := mustHandle(t, s, hostA, sealed(t, public, RegisterHost(secret, token), now), now); !r.Registered {
		t.Fatalf("sealed: %+v", r)
	}
}

func TestUnsealingIsCapped(t *testing.T) {
	s, public := sealedServer(t)
	s.cfg.SealRate = 2
	now := time.Now()
	answered := 0
	for range 5 {
		if _, ok := s.handle(hostA, sealed(t, public, RegisterHost(secret, token), now), now); ok {
			answered++
		}
	}
	if answered != 2 {
		t.Fatalf("%d of 5 unsealed at 2 a second", answered)
	}
}

// The known answer core/src/relay.cpp's twin checks (tests/relay_test.cpp,
// "relay: a sealed registration as the relay builds it").
func TestSealKnownAnswer(t *testing.T) {
	relayPrivate := sha256.Sum256([]byte("tandem relay seal test: relay"))
	ephPrivate := sha256.Sum256([]byte("tandem relay seal test: ephemeral"))
	relayPublic, err := SealPublic(relayPrivate)
	if err != nil {
		t.Fatal(err)
	}
	eph, err := ecdh.X25519().NewPrivateKey(ephPrivate[:])
	if err != nil {
		t.Fatal(err)
	}
	b, err := sealWith(eph, relayPublic, RegisterHost(secret, token), 1_800_000_000)
	if err != nil {
		t.Fatal(err)
	}
	digest := sha256.Sum256(b)
	t.Logf("relay public %x, sealed %x", relayPublic, b)
	const want = "5f300e3974963108491f62ce4fd372aaf1d950150351577fd35897a1b930118f"
	if got := hex.EncodeToString(digest[:]); got != want {
		t.Fatalf("sealed digest %s, want %s", got, want)
	}
	z, _ := newSealer(&relayPrivate)
	stamp, request, _, ok := z.open(b)
	if !ok || stamp != 1_800_000_000 || !bytes.Equal(request, RegisterHost(secret, token)) {
		t.Fatal("does not open")
	}
}
