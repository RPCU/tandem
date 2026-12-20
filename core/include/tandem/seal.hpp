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
#include <vector>

namespace tandem::net {
using Key32 = std::array<std::uint8_t, 32>;

struct KeyPair {
  Key32 secret{};
  Key32 pub{};
};

// A key pair from 32 random bytes (X25519 clamps them).
KeyPair KeyPairOf(const Key32 &random);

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
} // namespace tandem::net
