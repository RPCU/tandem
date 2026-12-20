#pragma once

// The datagram seal (session.md, "Encryption and IPv6"): the keys an X25519
// exchange gives each way, and each datagram sealed with XChaCha20-Poly1305
// (Monocypher's crypto_aead_lock), its counter as the nonce, a 64-datagram
// replay window on the receiving side. The socket shim that seals ENet's
// datagrams and the handshake that carries the public keys are built on it.

#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::net {
using Key32 = std::array<std::uint8_t, 32>;

struct KeyPair {
  Key32 secret{};
  Key32 pub{};
};

// A key pair from 32 random bytes (X25519 clamps them).
KeyPair KeyPairOf(const Key32 &random);

// A key as 64 lower-case hex digits (seal.key, recent.txt's pins), and
// back (none: not 64 hex digits, any case).
std::string SealKeyText(const Key32 &key);
std::optional<Key32> ParseSealKey(std::string_view text);

// 32 bytes from the system's generator (std::random_device: getrandom or
// /dev/urandom on Linux, rand_s on Windows).
Key32 RandomKey();

struct SealKeys {
  Key32 send{};
  Key32 receive{};
};

// Both directions' keys from our pair and the other end's public key:
// HKDF-SHA-256 of the X25519 secret, salted "tandem seal 1", over the
// initiator's then the responder's public key; the first 32 bytes seal what
// the initiator sends. None for a public key that gives the all-zero secret
// (a low-order point: an attacker's, never an honest peer's).
std::optional<SealKeys> SealKeysOf(const KeyPair &own, const Key32 &theirs, bool initiator);

// A sealed datagram: the counter (8 bytes, little endian), the cipher text
// (as long as the plain text), the tag (16).
inline constexpr std::size_t kSealCounterSize = 8;
inline constexpr std::size_t kSealTagSize = 16;
inline constexpr std::size_t kSealOverhead = kSealCounterSize + kSealTagSize;
inline constexpr std::uint64_t kSealWindow = 64;

class Sealer {
public:
  explicit Sealer(const Key32 &key);
  ~Sealer();
  Sealer(const Sealer &) = delete;
  Sealer &operator=(const Sealer &) = delete;

  // The sealed datagram; empty once 2^64 - 1 datagrams were sealed with
  // this key (a nonce is never used twice).
  std::vector<std::uint8_t> Seal(std::span<const std::uint8_t> plain);
  std::uint64_t Sealed() const { return m_next; }

private:
  Key32 m_key{};
  std::uint64_t m_next{0};
};

class Opener {
public:
  explicit Opener(const Key32 &key);
  ~Opener();
  Opener(const Opener &) = delete;
  Opener &operator=(const Opener &) = delete;

  // The plain text, or none: shorter than the overhead, forged or changed
  // (the tag does not match), a repeat, or older than the window.
  std::optional<std::vector<std::uint8_t>> Open(std::span<const std::uint8_t> datagram);

private:
  Key32 m_key{};
  bool m_any{false};
  std::uint64_t m_highest{0};
  // Bit i: counter m_highest - i was opened.
  std::uint64_t m_window{0};
};

// The handshake: two datagrams before the first sealed one. The guest knows
// the host's static public key (pinned per host, or learnt now on first
// use); the host proves it holds the secret half, and every key depends on
// it, so a man in the middle without it reads and forges nothing.
//
//   hello: "tsl" 1 | the guest's ephemeral key                 (36 bytes)
//   reply: "tsl" 2 | the host's ephemeral key | its static key | proof
//                                                               (84 bytes)
//
// Keys: HKDF-SHA-256 of X25519(guest ephemeral, host ephemeral) and
// X25519(guest ephemeral, host static), salted "tandem seal 1", over both
// ephemeral keys and the static one: 96 bytes, guest to host, host to guest,
// the proof's key (the proof: HMAC-SHA-256 of the reply's first 68 bytes,
// cut to 16). The guest is not authenticated here: the host admits it by
// its Hello, as before. A host answers a repeated hello (a guest's resend,
// the same ephemeral key) with the reply it gave, never with a new one.
inline constexpr std::size_t kSealHelloSize = 36;
inline constexpr std::size_t kSealReplySize = 84;

std::array<std::uint8_t, kSealHelloSize> SealHello(const KeyPair &guestEphemeral);

struct SealAnswer {
  std::array<std::uint8_t, kSealReplySize> reply{};
  SealKeys keys; // the host's: send is host to guest
};

// The host's answer to a hello, or none for a datagram that is not one or a
// low-order key.
std::optional<SealAnswer> AnswerSealHello(const KeyPair &hostStatic, const KeyPair &hostEphemeral,
                                          std::span<const std::uint8_t> hello);

struct SealAccepted {
  SealKeys keys; // the guest's: send is guest to host
  Key32 hostStatic{};
};

// The guest's reading of the reply to its hello, or none: not a reply, a
// failed proof (not this hello's, or forged), or a static key other than
// the pinned one (`pinned` none: first use, the caller keeps
// `hostStatic`).
std::optional<SealAccepted> ReadSealReply(const KeyPair &guestEphemeral,
                                          std::span<const std::uint8_t> reply,
                                          const std::optional<Key32> &pinned);

// A session's sealing (tandem/session.hpp; the socket shim, session.md).
struct SealOptions {
  // Off: no handshake, datagrams as they are (the shim still gives IPv6).
  bool seal{true};
  // Host: its static key pair (tandem.ini's seal key).
  KeyPair own{};
  // Guest: the host's static key known from before (pinned); none: learnt
  // now (trust on first use).
  std::optional<Key32> pinned;
  // A game that does not seal: a guest that hears no handshake from its
  // host after `handshakeMs` goes on unsealed (never with a pinned key: a
  // host known to seal does not stop); a host takes an unsealed guest.
  bool allowPlain{true};
  std::uint32_t handshakeMs{1000};
};

enum class SealState {
  Handshaking, // guest: the hello sent, no reply yet
  Sealed,
  Plain,   // the other side does not seal (allowed)
  Refused, // guest: the host's static key is not the pinned one
};
} // namespace tandem::net
