// Package relay forwards a co-op session's UDP datagrams between its host and
// its guests when they cannot reach each other directly (NAT, CGNAT).
//
// The relay never reads the game's traffic: it forwards opaque ENet datagrams
// by channel. A session is a 16-byte secret the host picks and shares with its
// guests in the invite; the relay keeps no state beyond a few minutes of
// silence.
//
// Wire format (all integers big-endian), every datagram:
//
//	magic "TNR1" (4) | type (1) | body
//
//	RegisterHost  (1)  secret (16) | host token (32) | zero padding to 64 bytes
//	RegisterGuest (2)  secret (16) | guest key (16) | zero padding to 64 bytes
//	Registered    (3)  channel (2)                 relay -> client
//	Data          (4)  channel (2) | payload
//	Keepalive     (5)  -                           client -> relay
//	Error         (6)  code (1)                    relay -> client
//	RequestCode   (7)  secret (16) | renew (1) | zero padding to 64 bytes
//	Code          (8)  code (6) | seconds left (2)  relay -> host
//	ResolveCode   (9)  code (6) | zero padding to 64 bytes
//	Secret        (10) secret (16)                 relay -> guest
//	Redirect      (11) family (1) | address (4 or 16) | port (2)  relay -> client
//	RejoinGuest   (12) secret (16) | channel (2) | guest key (16) | zero padding to 64 bytes
//	ReclaimCode   (13) secret (16) | code (6) | seconds left (2) | zero padding to 64 bytes
//	Addresses     (14) flags (1) | count (1) | count x (IPv4 (4) | port (2)) | zero padding to 64 bytes
//	Introduce     (15) channel (2) | nonce (4) | flags (1) | public IPv4 (4) | port (2) | LAN IPv4 (4) | port (2)  relay -> client
//	Punch         (16) nonce (4) | channel (2) | ack (1)  client <-> client, never to the relay
//	Probe         (17) nonce (4) | zero padding to 64 bytes
//	Observed      (18) nonce (4) | family (1) | address (4 or 16) | port (2)  relay -> client
//	RegisterHostKeep (19) secret (16) | host token (32) | salt (4) | zero padding to 64 bytes
//	Challenge     (20) stamp (4) | bits (1) | mac (16)  relay -> host
//	RegisterHostOpen (21) secret (16) | stamp (4) | bits (1) | mac (16) | nonce (8) | zero padding to 64 bytes
//	HostID        (22) secret (16) | host key (16) | flags (1) | at: family (1) | address (16) | port (2) | zero padding to 64 bytes [| was: secret (16)]
//	HostBound     (23) state (1)                   relay -> host
//	QueryHost     (24) host ID (16) | zero padding to 64 bytes
//	HostState     (25) state (1)                   relay -> guest
//	JoinHost      (26) host ID (16) | secret (16) | zero padding to 64 bytes
//	HostSession   (27) secret (16) | family (1) | address (0, 4 or 16) | port (0 or 2)  relay -> guest
//	RegisterHostOpenKeep (28) RegisterHostOpen's fields | keep secret (14)
//	Announce      (29) secret (16) | flags (1) | players (1) | max (1) | protocol (2) | game (2) | release (3) | name length (1) | name | zero padding to 64 bytes
//	Listed        (30) state (1)                   relay -> host
//	ListSessions  (31) region (1) | shard (1) | after code (6) | zero padding to 64..1200 bytes
//	SessionList   (32) region (1) | shard (1) | next region (1) | next shard (1) | label length (1) | label | count (1) |
//	                   count x (code (6) | flags (1) | players (1) | max (1) | protocol (2) | game (2) | release (3) | name length (1) | name)  relay -> anyone
//	ResolveCodeProved (33) code (6) | stamp (4) | bits (1) | mac (16) | nonce (8) | zero padding to 64 bytes
//
// The guest key is the guest's own, made anew by each game that joins and told
// to nobody else: every guest has the session's secret, and with it alone could
// ask for the channel of another who fell silent (registerGuest). Zeros: a
// guest from before it, whose place anyone may ask for as before. A relay from
// before it takes it for padding.
//
// The lobby list (lobby.go): a registered host whose player chose "public"
// lists its session (Announce, every refresh; flags 0 takes it off), shown
// while it has a live join code. Anyone asks for a page (ListSessions, the
// request padded to the page it may hold: no reply is larger), walking
// every replica of every region with the cursor each page names; an entry
// is the session's join code and what the co-op menu shows, no address.
//
// Host IDs (hostid.go): a host game keeps a permanent random host key; its
// host ID is HostIDOf(key), which the host's game gives its guests. A
// registered host binds its ID to its session (HostID: its secret, its key,
// whether a guest may join by the ID, and the replica holding the session,
// family 0 for the one asked); a guest asks whether the host is there
// (QueryHost -> HostState: offline, online but not open to a join by ID,
// joinable) and joins by it (JoinHost -> HostSession: the session's secret
// and where it is, or HostState when it may not). The binding lives on the
// ID's owner replica (hostOwner), HostIDTTL after its host's last HostID.
// A guest of a session adds its secret to JoinHost (zeros: none; a relay from
// before takes it for padding): it is let in, open or not, to that session and
// to the one its host says goes on from it (HostID's was: its address changed).
// Guessing an ID is a 2^128 search, an unknown ID reads as offline, and the
// lookups are limited per source apart from the code lookups.
//
// Open relays (Config.Open, the default): a host with no token is answered
// a Challenge (26 bytes for its 64): a stamp (seconds), a difficulty and a
// MAC of both and the host's address under a key drawn at start, so the
// relay keeps nothing. The host finds a nonce such that SHA-256(mac |
// secret | nonce) starts with `bits` zero bits and registers with
// RegisterHostOpen; the relay checks the MAC, the stamp's age and the hash,
// and takes each challenge once. Its session is capped (bandwidth per
// guest link, sessions per source and in all); a host token bypasses all
// of it.
//
// Kept codes: RegisterHostKeep registers like RegisterHost and gives the
// session its host token's kept code (keptCode: derived from the token and
// the salt, so the same every session until the host asks for another by
// changing the salt). It lives while its host is registered (Code's
// seconds left 0xFFFF) and dies with the session. Every kept code of a
// token belongs to one replica (keepOwner): the others redirect there.
// Sent again with another salt by the registered host, it changes the code
// at once. An open host (no token) asks for one with RegisterHostOpenKeep:
// RegisterHostOpen's proof and a keep secret (KeepSecret: 14 bytes of
// SHA-256 of a label, its host key and its salt) standing for the token;
// its kept code is the secret's (keptCode of the secret, zero-padded, salt
// 0), under the open caps, on the secret's replica. Another salt is another
// secret: sent again by the registered host, it changes the code at once.
//
// Probe is answered to anyone, on every port (at most 28 bytes for 64): a
// client measures its round trip to each relay it may host on, and learns
// its public address and port as each relay port sees them (the connection
// check: one mapping for every destination, or one per destination).
//
// Regions (Config.Regions): independent fleets, sharing nothing but each
// other's entrance addresses. A code names its region too (shardOf); a
// lookup in the wrong region is redirected to the right region's entrance,
// which redirects to the owner: two redirects at most.
//
// Direct paths (hole punching): a registered client tells the relay its LAN
// addresses (Addresses: up to 3, private or loopback only) and its NAT's
// flags (FlagMapping*). A guest's Addresses is answered with two
// Introductions, one to it and one to its host, each naming the other's
// public address as the relay sees it, its first LAN address and a nonce
// drawn for the pair: 24 bytes each, 48 in all for a 64-byte request, sent
// only to members of the guest's own session, at most once per
// IntroduceInterval. The two then send each other Punch datagrams from the
// socket they use for the relay; once one is answered (ack 1), they send
// Data to each other directly, falling back to the relay when it goes
// silent.
//
// Data: the host addresses a guest by its channel; a guest's channel field is
// ignored and the relay stamps the guest's channel before handing it to the
// host. Registration requests are padded so no answer is ever larger than the
// request that caused it (no amplification), and they are the only requests
// an unregistered address gets an answer to.
//
// Join codes: a registered host asks for a short code naming its session
// (RequestCode, from the host's own address, with its secret; renew 1 asks
// for a new one). A guest trades the code for the session's secret
// (ResolveCode -> Secret), then registers with the secret as usual, and
// joins again with it later, after the code expired. While too many codes
// are wrong, a ResolveCode is answered with a Challenge, as a host with no
// token gets, and the guest asks again with its proof (ResolveCodeProved). A code is 6 characters
// of Crockford's base32 (ASCII, upper case; see NormalizeCode), lives
// CodeTTL, and dies with its session.
//
// Replicas (see Config.Peers): each relay of a fleet owns its sessions, and a
// code names its owner (shardOf). A request for another replica's session,
// or a new session on a replica that is draining, is answered with a
// Redirect to the replica that takes it; a client follows two at most (one
// within a fleet, one more across regions).
// RejoinGuest is RegisterGuest asking for the channel the guest had, and
// ReclaimCode a registered host asking for the code it had, both after the
// relay restarted and forgot them (granted when free).
package relay

import (
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"net/netip"
	"strings"
)

const (
	magic      = "TNR1"
	headerSize = 5

	SecretSize   = 16
	TokenSize    = 32
	registerSize = 64
	// HostID with the session before at its end.
	hostIDWasSize = registerSize + SecretSize

	// Larger than any ENet datagram (ENet's default MTU is 1392).
	MaxPayload = 1400
)

type msgType byte

const (
	typeRegisterHost     msgType = 1
	typeRegisterGuest    msgType = 2
	typeRegistered       msgType = 3
	typeData             msgType = 4
	typeKeepalive        msgType = 5
	typeError            msgType = 6
	typeRequestCode      msgType = 7
	typeCode             msgType = 8
	typeResolveCode      msgType = 9
	typeSecret           msgType = 10
	typeRedirect         msgType = 11
	typeRejoinGuest      msgType = 12
	typeReclaimCode      msgType = 13
	typeAddresses        msgType = 14
	typeIntroduce        msgType = 15
	typePunch            msgType = 16
	typeProbe            msgType = 17
	typeObserved         msgType = 18
	typeRegisterHostKeep msgType = 19
	typeChallenge        msgType = 20
	typeRegisterHostOpen msgType = 21
	typeHostID           msgType = 22
	typeHostBound        msgType = 23
	typeQueryHost        msgType = 24
	typeHostState        msgType = 25
	typeJoinHost         msgType = 26
	typeHostSession      msgType = 27
	// An open host's registration asking for its kept code (KeepSecretSize
	// bytes derived from its host key and salt in place of a token).
	typeRegisterHostOpenKeep msgType = 28
	// A guest's code lookup with its proof of work (29 to 32: lobby.go).
	typeResolveCodeProved msgType = 33
)

// GuestKeySize: a guest's own key (RegisterGuest, RejoinGuest).
const GuestKeySize = 16

// KeepSecretSize: an open host's kept-code secret (RegisterHostOpenKeep),
// what fits after RegisterHostOpen's fields in 64 bytes.
const KeepSecretSize = 14

// HostIDSize is a host key's and a host ID's size, in bytes.
const HostIDSize = 16

// HostID's flags: a guest may join the session by the host ID (a host whose
// campaign is invite only says 0).
const FlagHostOpen byte = 1

// A host as HostState says it (and HostBound to the host).
const (
	HostOffline byte = 0
	// There, but not open to a join by its ID (invite only, or full).
	HostOnline   byte = 1
	HostJoinable byte = 2
)

// ChallengeMACSize is a Challenge's MAC, in bytes.
const ChallengeMACSize = 16

// KeptCodeLeft is a kept code's seconds left in a Code: it lives while its
// host is registered.
const KeptCodeLeft = 0xFFFF

// Addresses' flags: what the client learnt of its NAT (the connection
// check): how its public port is chosen.
const (
	FlagMappingUnknown byte = 0
	// The same public port whichever relay port it sends to: punching works.
	FlagMappingStable byte = 1
	// Another public port per destination (a symmetric NAT): punching
	// cannot work from both sides at once.
	FlagMappingVaries byte = 2
	flagMappingMask   byte = 3
)

// MaxLAN is the LAN addresses an Addresses message carries.
const MaxLAN = 3

// ErrorCode tells a client why it was refused.
type ErrorCode byte

const (
	ErrBadToken       ErrorCode = 1
	ErrNoSession      ErrorCode = 2
	ErrSessionFull    ErrorCode = 3
	ErrTooManySession ErrorCode = 4
	ErrSessionTaken   ErrorCode = 5
	// The join code is wrong or expired.
	ErrNoCode ErrorCode = 6
	// Too many code lookups from this address, or from everyone: wait.
	ErrSlowDown ErrorCode = 7
	// The relay is shutting down and has no other replica to send a new
	// session to: try again in a moment.
	ErrDraining ErrorCode = 8
	// An open relay: this address (an IPv4 address, an IPv6 /64) hosts as
	// many sessions as it may.
	ErrSourceBusy ErrorCode = 9
)

// CodeSize is a join code's length, in characters of codeAlphabet.
const CodeSize = 6

// Crockford's base32: no I, L, O or U, so a code read aloud or copied by
// hand is not mistaken. 32 symbols: a random byte's low 5 bits pick one
// without bias.
const codeAlphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

// NormalizeCode turns what a player typed into a code: case, dashes and
// spaces do not matter, O reads as 0, I and L as 1. ok is false when it is
// not a code.
func NormalizeCode(text string) (code string, ok bool) {
	out := make([]byte, 0, CodeSize)
	for i := 0; i < len(text); i++ {
		c := text[i]
		switch {
		case c == '-' || c == ' ':
			continue
		case c >= 'a' && c <= 'z':
			c -= 'a' - 'A'
		}
		switch c {
		case 'O':
			c = '0'
		case 'I', 'L':
			c = '1'
		}
		if !strings.ContainsRune(codeAlphabet, rune(c)) || len(out) == CodeSize {
			return "", false
		}
		out = append(out, c)
	}
	if len(out) != CodeSize {
		return "", false
	}
	return string(out), true
}

var errMalformed = errors.New("malformed datagram")

type datagram struct {
	kind    msgType
	secret  [SecretSize]byte
	token   [TokenSize]byte
	channel uint16
	payload []byte
	renew   bool
	code    [CodeSize]byte
	// ReclaimCode: the code's seconds left.
	left uint16
	// RegisterGuest, RejoinGuest: the guest's own key.
	guestKey [GuestKeySize]byte
	// Addresses.
	flags byte
	lan   [MaxLAN]netip.AddrPort
	// Probe.
	nonce uint32
	// RegisterHostKeep.
	salt uint32
	// RegisterHostOpen: the challenge answered, and the nonce found.
	stamp    uint32
	bits     byte
	mac      [ChallengeMACSize]byte
	powNonce uint64
	// HostID: the host key, its flags and where its session is (invalid:
	// on the relay asked); QueryHost, JoinHost: the host ID.
	hostKey [HostIDSize]byte
	was     [SecretSize]byte // HostID: the session this one goes on from
	hostID  [HostIDSize]byte
	at      netip.AddrPort
	// Announce: the listing; ListSessions: where the page starts.
	listing Listing
	cursor  listCursor
}

func parse(b []byte) (datagram, error) {
	var d datagram
	if len(b) < headerSize || string(b[:4]) != magic {
		return d, errMalformed
	}
	d.kind = msgType(b[4])
	body := b[headerSize:]
	switch d.kind {
	case typeRegisterHostOpen, typeRegisterHostOpenKeep:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		at := body[SecretSize:]
		d.stamp, d.bits = binary.BigEndian.Uint32(at), at[4]
		copy(d.mac[:], at[5:5+ChallengeMACSize])
		d.powNonce = binary.BigEndian.Uint64(at[5+ChallengeMACSize:])
		if d.kind == typeRegisterHostOpenKeep {
			// The keep secret stands for a token (the rest of it zeros).
			copy(d.token[:KeepSecretSize], at[5+ChallengeMACSize+8:])
		}
	case typeRegisterHost, typeRegisterHostKeep:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		copy(d.token[:], body[SecretSize:SecretSize+TokenSize])
		d.salt = binary.BigEndian.Uint32(body[SecretSize+TokenSize:])
	case typeRegisterGuest:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		copy(d.guestKey[:], body[SecretSize:])
	case typeData:
		if len(body) < 2 || len(body)-2 > MaxPayload {
			return d, errMalformed
		}
		d.channel = binary.BigEndian.Uint16(body)
		d.payload = body[2:]
	case typeKeepalive:
	case typeRequestCode:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		d.renew = body[SecretSize] == 1
	case typeResolveCode:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.code[:], body[:CodeSize])
	case typeResolveCodeProved:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.code[:], body[:CodeSize])
		copy(d.secret[:], body[:CodeSize]) // what the proof is for (CodeProofKey)
		at := body[CodeSize:]
		d.stamp, d.bits = binary.BigEndian.Uint32(at), at[4]
		copy(d.mac[:], at[5:5+ChallengeMACSize])
		d.powNonce = binary.BigEndian.Uint64(at[5+ChallengeMACSize:])
	case typeRejoinGuest:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		d.channel = binary.BigEndian.Uint16(body[SecretSize:])
		copy(d.guestKey[:], body[SecretSize+2:])
	case typeReclaimCode:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.secret[:], body[:SecretSize])
		copy(d.code[:], body[SecretSize:SecretSize+CodeSize])
		d.left = binary.BigEndian.Uint16(body[SecretSize+CodeSize:])
	case typeAddresses:
		if len(b) != registerSize || body[1] > MaxLAN {
			return d, errMalformed
		}
		d.flags = body[0]
		for i := range int(body[1]) {
			at := body[2+6*i:]
			a := netip.AddrPortFrom(netip.AddrFrom4([4]byte(at[:4])), binary.BigEndian.Uint16(at[4:]))
			// Only addresses on the client's own network: a client cannot have
			// the other side send punches at a stranger.
			if a.Port() != 0 && (a.Addr().IsPrivate() || a.Addr().IsLoopback()) {
				d.lan[i] = a
			}
		}
	case typeProbe:
		if len(b) != registerSize {
			return d, errMalformed
		}
		d.nonce = binary.BigEndian.Uint32(body)
	case typeHostID:
		// (The longer one ends with the secret of the session before.)
		if len(b) != registerSize && len(b) != hostIDWasSize {
			return d, errMalformed
		}
		if len(b) == hostIDWasSize {
			copy(d.was[:], b[registerSize:])
		}
		copy(d.secret[:], body[:SecretSize])
		at := body[SecretSize:]
		copy(d.hostKey[:], at[:HostIDSize])
		d.flags = at[HostIDSize]
		addr, port := at[HostIDSize+2:HostIDSize+18], binary.BigEndian.Uint16(at[HostIDSize+18:])
		switch at[HostIDSize+1] {
		case 0:
		case 4:
			d.at = netip.AddrPortFrom(netip.AddrFrom4([4]byte(addr[:4])), port)
		case 6:
			d.at = netip.AddrPortFrom(netip.AddrFrom16([16]byte(addr)), port)
		default:
			return d, errMalformed
		}
	case typeQueryHost, typeJoinHost:
		if len(b) != registerSize {
			return d, errMalformed
		}
		copy(d.hostID[:], body[:HostIDSize])
		if d.kind == typeJoinHost {
			copy(d.secret[:], body[HostIDSize:])
		}
	case typeAnnounce, typeListSessions:
		return parseLobby(d, b)
	default:
		return d, errMalformed
	}
	return d, nil
}

func header(kind msgType, extra int) []byte {
	b := make([]byte, headerSize, headerSize+extra)
	copy(b, magic)
	b[4] = byte(kind)
	return b
}

// RegisterHost builds a host's registration.
func RegisterHost(secret [SecretSize]byte, token [TokenSize]byte) []byte {
	b := header(typeRegisterHost, registerSize)
	b = append(b, secret[:]...)
	b = append(b, token[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RegisterHostOpen builds a host's registration with no token: the
// challenge it was given and the nonce that solves it (SolveChallenge).
func RegisterHostOpen(secret [SecretSize]byte, c Reply, nonce uint64) []byte {
	b := header(typeRegisterHostOpen, registerSize)
	b = append(b, secret[:]...)
	b = append(binary.BigEndian.AppendUint32(b, c.Stamp), c.Bits)
	b = append(b, c.MAC[:]...)
	b = binary.BigEndian.AppendUint64(b, nonce)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RegisterHostOpenKeep builds an open host's registration asking for its
// kept code: RegisterHostOpen's, then its keep secret (KeepSecret).
func RegisterHostOpenKeep(secret [SecretSize]byte, c Reply, nonce uint64,
	keep [KeepSecretSize]byte,
) []byte {
	b := RegisterHostOpen(secret, c, nonce)
	b[4] = byte(typeRegisterHostOpenKeep)
	copy(b[headerSize+SecretSize+5+ChallengeMACSize+8:], keep[:])
	return b
}

// CodeProofKey stands for the session's secret in a code lookup's proof of
// work: the code as it is sent, then zeros. A proof is good for one code.
func CodeProofKey(code string) (key [SecretSize]byte) {
	copy(key[:], ResolveCode(code)[headerSize:headerSize+CodeSize])
	return key
}

// ResolveCodeProved builds a guest's ResolveCode with the challenge it was
// given and the nonce that solves it (SolveChallenge, for CodeProofKey).
func ResolveCodeProved(code string, c Reply, nonce uint64) []byte {
	b := ResolveCode(code)[:headerSize+CodeSize]
	b[4] = byte(typeResolveCodeProved)
	b = append(binary.BigEndian.AppendUint32(b, c.Stamp), c.Bits)
	b = append(b, c.MAC[:]...)
	b = binary.BigEndian.AppendUint64(b, nonce)
	return append(b, make([]byte, registerSize-len(b))...)
}

// KeepSecret is an open host's kept-code secret for its host key and salt:
// only the key's holder has it; another salt, another secret.
func KeepSecret(key [HostIDSize]byte, salt uint32) (keep [KeepSecretSize]byte) {
	h := sha256.Sum256(binary.BigEndian.AppendUint32(
		append([]byte("tandem-kept-code\x00"), key[:]...), salt))
	copy(keep[:], h[:KeepSecretSize])
	return keep
}

// SolveChallenge finds the nonce a challenge asks for, for this secret
// (clients; tests).
func SolveChallenge(secret [SecretSize]byte, c Reply) uint64 {
	for nonce := uint64(0); ; nonce++ {
		if powHolds(c.MAC, secret, nonce, c.Bits) {
			return nonce
		}
	}
}

// RegisterHostKeep builds a host's registration asking for its kept code.
func RegisterHostKeep(secret [SecretSize]byte, token [TokenSize]byte, salt uint32) []byte {
	b := header(typeRegisterHostKeep, registerSize)
	b = append(b, secret[:]...)
	b = append(b, token[:]...)
	b = binary.BigEndian.AppendUint32(b, salt)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RegisterGuest builds a guest's registration.
func RegisterGuest(secret [SecretSize]byte) []byte {
	b := header(typeRegisterGuest, registerSize)
	b = append(b, secret[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RegisterGuestAs is RegisterGuest from a guest with a key of its own.
func RegisterGuestAs(secret [SecretSize]byte, key [GuestKeySize]byte) []byte {
	b := RegisterGuest(secret)
	copy(b[headerSize+SecretSize:], key[:])
	return b
}

// Data wraps a payload for a channel.
func Data(channel uint16, payload []byte) []byte {
	b := header(typeData, 2+len(payload))
	b = binary.BigEndian.AppendUint16(b, channel)
	return append(b, payload...)
}

// Keepalive keeps a registration alive while nothing else is sent.
func Keepalive() []byte { return header(typeKeepalive, 0) }

// RequestCode builds a host's request for its session's join code; renew
// asks for a new one instead of the current one.
func RequestCode(secret [SecretSize]byte, renew bool) []byte {
	b := header(typeRequestCode, registerSize)
	b = append(b, secret[:]...)
	if renew {
		b = append(b, 1)
	}
	return append(b, make([]byte, registerSize-len(b))...)
}

// ResolveCode builds a guest's request for the session a code names: the
// code normalized (NormalizeCode; the relay applies it again), or as typed
// when it is not a code, cut or zero-padded to CodeSize.
func ResolveCode(code string) []byte {
	if normal, ok := NormalizeCode(code); ok {
		code = normal
	}
	b := header(typeResolveCode, registerSize)
	var raw [CodeSize]byte
	copy(raw[:], code)
	b = append(b, raw[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RejoinGuest builds a guest's registration asking for the channel it had.
func RejoinGuest(secret [SecretSize]byte, channel uint16) []byte {
	b := header(typeRejoinGuest, registerSize)
	b = append(b, secret[:]...)
	b = binary.BigEndian.AppendUint16(b, channel)
	return append(b, make([]byte, registerSize-len(b))...)
}

// RejoinGuestAs is RejoinGuest from a guest with a key of its own.
func RejoinGuestAs(secret [SecretSize]byte, channel uint16, key [GuestKeySize]byte) []byte {
	b := RejoinGuest(secret, channel)
	copy(b[headerSize+SecretSize+2:], key[:])
	return b
}

// ReclaimCode builds a registered host's request for the code it had, with
// its seconds left.
func ReclaimCode(secret [SecretSize]byte, code string, left uint16) []byte {
	b := header(typeReclaimCode, registerSize)
	b = append(b, secret[:]...)
	var raw [CodeSize]byte
	copy(raw[:], code)
	b = append(b, raw[:]...)
	b = binary.BigEndian.AppendUint16(b, left)
	return append(b, make([]byte, registerSize-len(b))...)
}

// Addresses builds a registered client's LAN addresses (IPv4, MaxLAN at
// most) and NAT flags.
func Addresses(flags byte, lan []netip.AddrPort) []byte {
	b := header(typeAddresses, registerSize)
	lan = lan[:min(len(lan), MaxLAN)]
	b = append(b, flags, byte(len(lan)))
	for _, a := range lan {
		raw := a.Addr().Unmap().As4()
		b = binary.BigEndian.AppendUint16(append(b, raw[:]...), a.Port())
	}
	return append(b, make([]byte, registerSize-len(b))...)
}

// Probe builds a client's probe: answered with what the relay sees of it.
func Probe(nonce uint32) []byte {
	b := binary.BigEndian.AppendUint32(header(typeProbe, registerSize), nonce)
	return append(b, make([]byte, registerSize-len(b))...)
}

// At most 28 bytes (an IPv6 address).
func appendObserved(b []byte, nonce uint32, seen netip.AddrPort) []byte {
	b = binary.BigEndian.AppendUint32(appendHeader(b, typeObserved), nonce)
	if a := seen.Addr().Unmap(); a.Is4() {
		raw := a.As4()
		b = append(append(b, 4), raw[:]...)
	} else {
		raw := a.As16()
		b = append(append(b, 6), raw[:]...)
	}
	return binary.BigEndian.AppendUint16(b, seen.Port())
}

// Punch builds a punch datagram (client to client).
func Punch(nonce uint32, channel uint16, ack bool) []byte {
	b := binary.BigEndian.AppendUint32(header(typePunch, 7), nonce)
	b = binary.BigEndian.AppendUint16(b, channel)
	if ack {
		return append(b, 1)
	}
	return append(b, 0)
}

// BindHostID builds a registered host's binding of its host ID: its key, its
// flags (FlagHostOpen) and the replica holding its session (invalid: the one
// it sends this to).
func BindHostID(secret [SecretSize]byte, key [HostIDSize]byte, flags byte, at netip.AddrPort) []byte {
	b := header(typeHostID, registerSize)
	b = append(b, secret[:]...)
	b = append(append(b, key[:]...), flags)
	var raw [16]byte
	switch a := at.Addr().Unmap(); {
	case !at.IsValid():
		b = append(b, 0)
	case a.Is4():
		v4 := a.As4()
		copy(raw[:], v4[:])
		b = append(b, 4)
	default:
		raw = a.As16()
		b = append(b, 6)
	}
	b = binary.BigEndian.AppendUint16(append(b, raw[:]...), at.Port())
	return append(b, make([]byte, registerSize-len(b))...)
}

// BindHostIDAfter is BindHostID for a session that goes on from another of the
// host's (its address changed, its game crashed): that one's secret.
func BindHostIDAfter(secret [SecretSize]byte, key [HostIDSize]byte, flags byte, at netip.AddrPort, was [SecretSize]byte) []byte {
	return append(BindHostID(secret, key, flags, at), was[:]...)
}

// QueryHost builds a guest's question: is the host of this ID there?
func QueryHost(id [HostIDSize]byte) []byte {
	b := append(header(typeQueryHost, registerSize), id[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

// JoinHost builds a guest's request for the session of this host ID.
func JoinHost(id [HostIDSize]byte) []byte {
	b := append(header(typeJoinHost, registerSize), id[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

// JoinHostAgain is JoinHost from a guest that was in the host's session: its
// secret says so (hostid.go, sessionOfGuest).
func JoinHostAgain(id [HostIDSize]byte, secret [SecretSize]byte) []byte {
	b := append(append(header(typeJoinHost, registerSize), id[:]...), secret[:]...)
	return append(b, make([]byte, registerSize-len(b))...)
}

func appendHostState(b []byte, kind msgType, state byte) []byte {
	return append(appendHeader(b, kind), state)
}

// At most 40 bytes (an IPv6 address): smaller than the JoinHost it answers.
func appendHostSession(b []byte, secret [SecretSize]byte, at netip.AddrPort) []byte {
	b = append(appendHeader(b, typeHostSession), secret[:]...)
	if !at.IsValid() {
		return append(b, 0)
	}
	if a := at.Addr().Unmap(); a.Is4() {
		raw := a.As4()
		b = append(append(b, 4), raw[:]...)
	} else {
		raw := a.As16()
		b = append(append(b, 6), raw[:]...)
	}
	return binary.BigEndian.AppendUint16(b, at.Port())
}

// The relay's answers are appended to a buffer it reuses: no allocation.

// introduceSize: what one Introduce takes (two answer one Addresses).
const introduceSize = headerSize + 2 + 4 + 1 + 6 + 6

func appendIntroduce(b []byte, channel uint16, nonce uint32, flags byte, public, lan netip.AddrPort) []byte {
	b = binary.BigEndian.AppendUint16(appendHeader(b, typeIntroduce), channel)
	b = append(binary.BigEndian.AppendUint32(b, nonce), flags)
	for _, a := range []netip.AddrPort{public, lan} {
		var raw [4]byte
		if a.Addr().Unmap().Is4() {
			raw = a.Addr().Unmap().As4()
		}
		b = binary.BigEndian.AppendUint16(append(b, raw[:]...), a.Port())
	}
	return b
}

func appendHeader(b []byte, kind msgType) []byte {
	return append(append(b, magic...), byte(kind))
}

func appendCode(b []byte, code string, left uint16) []byte {
	b = append(appendHeader(b, typeCode), code...)
	return binary.BigEndian.AppendUint16(b, left)
}

func appendSecret(b []byte, secret [SecretSize]byte) []byte {
	return append(appendHeader(b, typeSecret), secret[:]...)
}

func appendRegistered(b []byte, channel uint16) []byte {
	return binary.BigEndian.AppendUint16(appendHeader(b, typeRegistered), channel)
}

func appendError(b []byte, code ErrorCode) []byte {
	return append(appendHeader(b, typeError), byte(code))
}

// At most 24 bytes (an IPv6 address): smaller than any request it answers.
func appendRedirect(b []byte, to netip.AddrPort) []byte {
	b = appendHeader(b, typeRedirect)
	if a := to.Addr().Unmap(); a.Is4() {
		raw := a.As4()
		b = append(append(b, 4), raw[:]...)
	} else {
		raw := a.As16()
		b = append(append(b, 6), raw[:]...)
	}
	return binary.BigEndian.AppendUint16(b, to.Port())
}

// Reply is what a client reads back from the relay.
type Reply struct {
	Registered bool
	Error      ErrorCode
	Channel    uint16
	Payload    []byte
	// Code: the host's join code and its seconds left.
	Code     string
	CodeLeft uint16
	// Secret: the session a code names.
	Secret    [SecretSize]byte
	HasSecret bool
	// Redirect: where to ask instead.
	Redirect netip.AddrPort
	// Introduce: the other side of a direct path (Channel: the guest's).
	Introduced bool
	Nonce      uint32
	PeerFlags  byte
	Peer       netip.AddrPort
	PeerLAN    netip.AddrPort
	// Observed: the client's address as the relay saw it (Nonce: the probe's).
	Observed netip.AddrPort
	// Challenge: what an open relay asks a host with no token to solve.
	Challenged bool
	Stamp      uint32
	Bits       byte
	MAC        [ChallengeMACSize]byte
	// HostBound (HasHostBound) and HostState (HasHostState): a host's state
	// (HostOffline, HostOnline, HostJoinable). HostSession: Secret and
	// HasSecret, and At, where the session is (invalid: the relay asked).
	HasHostBound bool
	HasHostState bool
	HostState    byte
	At           netip.AddrPort
	// Listed (HasListed): the host's listing, ListedNot, ListedShown or
	// ListedRefused. SessionList (HasPage): a page of the lobby list.
	HasListed   bool
	ListedState byte
	HasPage     bool
	Page        SessionPage
}

// ParseReply decodes a relay -> client datagram.
func ParseReply(b []byte) (Reply, error) {
	if len(b) < headerSize || string(b[:4]) != magic {
		return Reply{}, errMalformed
	}
	body := b[headerSize:]
	switch msgType(b[4]) {
	case typeRegistered:
		if len(body) != 2 {
			return Reply{}, errMalformed
		}
		return Reply{Registered: true, Channel: binary.BigEndian.Uint16(body)}, nil
	case typeError:
		if len(body) != 1 {
			return Reply{}, errMalformed
		}
		return Reply{Error: ErrorCode(body[0])}, nil
	case typeData:
		if len(body) < 2 {
			return Reply{}, errMalformed
		}
		return Reply{Channel: binary.BigEndian.Uint16(body), Payload: body[2:]}, nil
	case typeCode:
		if len(body) != CodeSize+2 {
			return Reply{}, errMalformed
		}
		return Reply{Code: string(body[:CodeSize]), CodeLeft: binary.BigEndian.Uint16(body[CodeSize:])}, nil
	case typeSecret:
		if len(body) != SecretSize {
			return Reply{}, errMalformed
		}
		return Reply{Secret: [SecretSize]byte(body), HasSecret: true}, nil
	case typeRedirect:
		var addr netip.Addr
		switch {
		case len(body) == 1+4+2 && body[0] == 4:
			addr = netip.AddrFrom4([4]byte(body[1:5]))
		case len(body) == 1+16+2 && body[0] == 6:
			addr = netip.AddrFrom16([16]byte(body[1:17]))
		default:
			return Reply{}, errMalformed
		}
		return Reply{Redirect: netip.AddrPortFrom(addr, binary.BigEndian.Uint16(body[len(body)-2:]))}, nil
	case typeChallenge:
		if len(body) != 4+1+ChallengeMACSize {
			return Reply{}, errMalformed
		}
		return Reply{
			Challenged: true, Stamp: binary.BigEndian.Uint32(body), Bits: body[4],
			MAC: [ChallengeMACSize]byte(body[5:]),
		}, nil
	case typeObserved:
		var addr netip.Addr
		switch {
		case len(body) == 4+1+4+2 && body[4] == 4:
			addr = netip.AddrFrom4([4]byte(body[5:9]))
		case len(body) == 4+1+16+2 && body[4] == 6:
			addr = netip.AddrFrom16([16]byte(body[5:21]))
		default:
			return Reply{}, errMalformed
		}
		return Reply{
			Nonce:    binary.BigEndian.Uint32(body),
			Observed: netip.AddrPortFrom(addr, binary.BigEndian.Uint16(body[len(body)-2:])),
		}, nil
	case typeHostBound, typeHostState:
		if len(body) != 1 || body[0] > HostJoinable {
			return Reply{}, errMalformed
		}
		kind := msgType(b[4])
		return Reply{HasHostBound: kind == typeHostBound, HasHostState: kind == typeHostState, HostState: body[0]}, nil
	case typeHostSession:
		if len(body) < SecretSize+1 {
			return Reply{}, errMalformed
		}
		r := Reply{Secret: [SecretSize]byte(body[:SecretSize]), HasSecret: true}
		at := body[SecretSize:]
		switch {
		case len(at) == 1 && at[0] == 0:
		case len(at) == 1+4+2 && at[0] == 4:
			r.At = netip.AddrPortFrom(netip.AddrFrom4([4]byte(at[1:5])), binary.BigEndian.Uint16(at[5:]))
		case len(at) == 1+16+2 && at[0] == 6:
			r.At = netip.AddrPortFrom(netip.AddrFrom16([16]byte(at[1:17])), binary.BigEndian.Uint16(at[17:]))
		default:
			return Reply{}, errMalformed
		}
		return r, nil
	case typeIntroduce:
		if len(b) != introduceSize {
			return Reply{}, errMalformed
		}
		at := func(p []byte) netip.AddrPort {
			return netip.AddrPortFrom(netip.AddrFrom4([4]byte(p[:4])), binary.BigEndian.Uint16(p[4:]))
		}
		return Reply{
			Introduced: true, Channel: binary.BigEndian.Uint16(body), Nonce: binary.BigEndian.Uint32(body[2:]),
			PeerFlags: body[6], Peer: at(body[7:]), PeerLAN: at(body[13:]),
		}, nil
	case typeListed, typeSessionList:
		return parseLobbyReply(b)
	}
	return Reply{}, errMalformed
}
