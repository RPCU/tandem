#pragma once

// SHA-256 (FIPS 180-4), for the relay's proof of work (relay.cpp): one
// message at a time, no allocation. HMAC and HKDF over it, for the datagram
// seal's keys (tandem/seal.hpp).

#include <array>
#include <cstddef>
#include <cstdint>
#include <span>
#include <vector>

namespace tandem::net {
using Sha256Digest = std::array<std::uint8_t, 32>;

Sha256Digest Sha256(std::span<const std::uint8_t> message);

// The digest's leading zero bits.
int LeadingZeroBits(const Sha256Digest &digest);

// HMAC-SHA-256 (RFC 2104).
Sha256Digest HmacSha256(std::span<const std::uint8_t> key, std::span<const std::uint8_t> message);

// HKDF-SHA-256 (RFC 5869): `length` bytes (at most 255 * 32; fewer are
// clamped) from the input key material, a salt and a context.
std::vector<std::uint8_t> HkdfSha256(std::span<const std::uint8_t> salt,
                                     std::span<const std::uint8_t> ikm,
                                     std::span<const std::uint8_t> info, std::size_t length);
} // namespace tandem::net
