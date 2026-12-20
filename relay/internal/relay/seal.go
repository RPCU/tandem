package relay

import (
	"crypto/ecdh"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/binary"
	"errors"
	"sync"
	"time"
)

// Sealed registrations (Config.SealKey): a request that carries a secret
// worth stealing (a host token, a kept code's secret, a host key) travels
// sealed to the relay's static X25519 key, which the players' tandem.ini
// names (`relay_key`), so a listener on the path learns none of it.
//
//	Sealed (29): ephemeral key (32) | stamp (4) and the request (64), XOR'd
//	             with the keystream | MAC (16)
//
// shared = X25519(ephemeral, relay key); keys = HKDF-SHA-256(salt "tandem
// relay seal 1", shared, info ephemeral | relay key) -> 32 bytes of
// keystream key, 32 of MAC key; keystream: HMAC-SHA-256(keystream key,
// counter (4, from 0)) blocks; MAC: HMAC-SHA-256(MAC key, header |
// ephemeral | ciphertext), its first 16 bytes. Encrypt-then-MAC, from Go's
// standard library alone (core/src/relay.cpp has its twin).
//
// The request inside is one of the four host registrations or HostID, as
// sent in the clear, and is handled as if it had come in the clear from the
// same address. A fresh ephemeral key per datagram: a resend is another
// datagram. A sealed datagram is taken once (its MAC remembered until its
// stamp is stale) and only within ChallengeTTL of our clock; a stale stamp
// is answered SealClock, our time, which the client sends with from then
// on (no clock to set on the player's machine). A relay with no key answers
// ErrNoSeal. The unsealing (an X25519 each) is capped in all, SealRate a
// second.
//
//	SealClock (30): stamp (4)                       relay -> client
const (
	typeSealed    msgType = 29
	typeSealClock msgType = 30

	// SealKeySize is an X25519 key's size, private or public.
	SealKeySize = 32
	sealMACSize = 16
	sealedPlain = 4 + registerSize
	sealedSize  = headerSize + SealKeySize + sealedPlain + sealMACSize
)

// ErrNoSeal: a sealed request to a relay that has no seal key.
const ErrNoSeal ErrorCode = 10

var sealSalt = []byte("tandem relay seal 1")

var errSeal = errors.New("not a seal key")

// sealable: what may travel sealed.
func sealable(kind msgType) bool {
	switch kind {
	case typeRegisterHost, typeRegisterHostKeep, typeRegisterHostOpen, typeRegisterHostOpenKeep, typeHostID:
		return true
	}
	return false
}

// hkdfSha256 (RFC 5869), n <= 255*32.
func hkdfSha256(ikm, salt, info []byte, n int) []byte {
	extract := hmac.New(sha256.New, salt)
	extract.Write(ikm)
	prk := extract.Sum(nil)
	var out, block []byte
	for i := byte(1); len(out) < n; i++ {
		m := hmac.New(sha256.New, prk)
		m.Write(block)
		m.Write(info)
		m.Write([]byte{i})
		block = m.Sum(nil)
		out = append(out, block...)
	}
	return out[:n]
}

// sealKeys: the keystream's key and the MAC's.
func sealKeys(shared, ephemeral, relay []byte) (stream, mac []byte) {
	okm := hkdfSha256(shared, sealSalt, append(append([]byte{}, ephemeral...), relay...), 64)
	return okm[:32], okm[32:]
}

// xorKeystream XORs b with HMAC-SHA-256(key, counter) blocks.
func xorKeystream(key, b []byte) {
	var counter [4]byte
	for at, n := 0, uint32(0); at < len(b); n++ {
		binary.BigEndian.PutUint32(counter[:], n)
		m := hmac.New(sha256.New, key)
		m.Write(counter[:])
		for _, x := range m.Sum(nil) {
			if at == len(b) {
				break
			}
			b[at] ^= x
			at++
		}
	}
}

func sealMAC(key, sealed []byte) []byte {
	m := hmac.New(sha256.New, key)
	m.Write(sealed)
	return m.Sum(nil)[:sealMACSize]
}

// NewSealKey draws a relay's seal key: its private half (tandem-relay
// serve --seal-key) and its public half (tandem.ini's relay_key).
func NewSealKey() (private, public [SealKeySize]byte) {
	k, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		panic(err)
	}
	copy(private[:], k.Bytes())
	copy(public[:], k.PublicKey().Bytes())
	return private, public
}

// SealPublic is a private seal key's public half.
func SealPublic(private [SealKeySize]byte) ([SealKeySize]byte, error) {
	var public [SealKeySize]byte
	k, err := ecdh.X25519().NewPrivateKey(private[:])
	if err != nil {
		return public, errSeal
	}
	copy(public[:], k.PublicKey().Bytes())
	return public, nil
}

// SealRequest seals a 64-byte request to a relay's public key at stamp
// (clients; tests).
func SealRequest(relay [SealKeySize]byte, request []byte, stamp uint32) ([]byte, error) {
	eph, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	return sealWith(eph, relay, request, stamp)
}

// sealWith seals with this ephemeral key (SealRequest; the known answer
// core's twin checks).
func sealWith(eph *ecdh.PrivateKey, relay [SealKeySize]byte, request []byte, stamp uint32) ([]byte, error) {
	if len(request) != registerSize {
		return nil, errMalformed
	}
	pub, err := ecdh.X25519().NewPublicKey(relay[:])
	if err != nil {
		return nil, errSeal
	}
	shared, err := eph.ECDH(pub)
	if err != nil {
		return nil, errSeal
	}
	stream, macKey := sealKeys(shared, eph.PublicKey().Bytes(), relay[:])
	b := header(typeSealed, sealedSize)
	b = append(b, eph.PublicKey().Bytes()...)
	plain := len(b)
	b = binary.BigEndian.AppendUint32(b, stamp)
	b = append(b, request...)
	xorKeystream(stream, b[plain:])
	return append(b, sealMAC(macKey, b)...), nil
}

// sealer is the relay's side: its key, the unsealings' cap.
type sealer struct {
	key    *ecdh.PrivateKey
	public []byte
	mu     sync.Mutex
	bucket bucket
}

func newSealer(private *[SealKeySize]byte) (*sealer, error) {
	if private == nil {
		return nil, nil
	}
	k, err := ecdh.X25519().NewPrivateKey(private[:])
	if err != nil {
		return nil, errSeal
	}
	return &sealer{key: k, public: k.PublicKey().Bytes()}, nil
}

// open checks a Sealed datagram and returns its stamp, its request and its
// MAC (ok false: not ours, or forged).
func (z *sealer) open(b []byte) (stamp uint32, request []byte, mac [sealMACSize]byte, ok bool) {
	if len(b) != sealedSize {
		return 0, nil, mac, false
	}
	ephemeral := b[headerSize : headerSize+SealKeySize]
	pub, err := ecdh.X25519().NewPublicKey(ephemeral)
	if err != nil {
		return 0, nil, mac, false
	}
	shared, err := z.key.ECDH(pub)
	if err != nil {
		return 0, nil, mac, false
	}
	stream, macKey := sealKeys(shared, ephemeral, z.public)
	body := b[:sealedSize-sealMACSize]
	if subtle.ConstantTimeCompare(sealMAC(macKey, body), b[sealedSize-sealMACSize:]) != 1 {
		return 0, nil, mac, false
	}
	plain := append([]byte{}, body[headerSize+SealKeySize:]...)
	xorKeystream(stream, plain)
	copy(mac[:], b[sealedSize-sealMACSize:])
	return binary.BigEndian.Uint32(plain), plain[4:], mac, true
}

// unseal turns a Sealed datagram into the request inside it, or answers it:
// SealClock for a stale stamp, ErrNoSeal with no key. Under no lock.
func (s *Server) unseal(out []byte, b []byte, now time.Time) (request []byte, reply []byte, ok bool) {
	if s.seal == nil {
		s.Metrics.refused(refusedNoSeal)
		return nil, appendError(out, ErrNoSeal), false
	}
	s.seal.mu.Lock()
	allowed := s.seal.bucket.take(1, s.mono(now), int64(s.cfg.SealRate), int64(s.cfg.SealRate))
	s.seal.mu.Unlock()
	if !allowed {
		s.Metrics.dropped(dropRate)
		return nil, nil, false
	}
	stamp, request, mac, sealedOK := s.seal.open(b)
	if !sealedOK {
		s.Metrics.dropped(dropSeal)
		return nil, nil, false
	}
	at := time.Unix(int64(stamp), 0)
	if age := now.Sub(at); age > s.cfg.ChallengeTTL || age < -s.cfg.ChallengeTTL {
		s.Metrics.refused(refusedSealClock)
		return nil, binary.BigEndian.AppendUint32(appendHeader(out, typeSealClock), uint32(now.Unix())), false
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	// The sealed MACs share the challenges' table, by their stamp: forgotten
	// once a copy would be stale anyway.
	var key [ChallengeMACSize]byte
	copy(key[:], mac[:])
	if _, used := s.usedChallenges[key]; used || len(s.usedChallenges) >= 1<<16 {
		s.Metrics.replayed()
		return nil, nil, false
	}
	s.usedChallenges[key] = at
	s.Metrics.sealedRequest()
	return request, nil, true
}
