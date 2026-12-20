#include "sha256.hpp"

#include <algorithm>
#include <bit>

namespace tandem::net {
namespace {
// FIPS 180-4, 4.2.2: the first 32 bits of the fractional parts of the cube
// roots of the first 64 primes.
constexpr std::uint32_t kRound[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};

void Compress(std::uint32_t (&h)[8], const std::uint8_t *block) {
  std::uint32_t w[64];
  for (int i = 0; i < 16; ++i)
    w[i] = (std::uint32_t{block[4 * i]} << 24) | (std::uint32_t{block[4 * i + 1]} << 16) |
           (std::uint32_t{block[4 * i + 2]} << 8) | block[4 * i + 3];
  for (int i = 16; i < 64; ++i) {
    const auto s0 = std::rotr(w[i - 15], 7) ^ std::rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
    const auto s1 = std::rotr(w[i - 2], 17) ^ std::rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
    w[i] = w[i - 16] + s0 + w[i - 7] + s1;
  }
  auto a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], k = h[7];
  for (int i = 0; i < 64; ++i) {
    const auto t1 = k + (std::rotr(e, 6) ^ std::rotr(e, 11) ^ std::rotr(e, 25)) +
                    ((e & f) ^ (~e & g)) + kRound[i] + w[i];
    const auto t2 =
        (std::rotr(a, 2) ^ std::rotr(a, 13) ^ std::rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
    k = g;
    g = f;
    f = e;
    e = d + t1;
    d = c;
    c = b;
    b = a;
    a = t1 + t2;
  }
  h[0] += a;
  h[1] += b;
  h[2] += c;
  h[3] += d;
  h[4] += e;
  h[5] += f;
  h[6] += g;
  h[7] += k;
}
} // namespace

Sha256Digest Sha256(std::span<const std::uint8_t> message) {
  // FIPS 180-4, 5.3.3: the initial hash value.
  std::uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
  std::size_t at = 0;
  for (; message.size() - at >= 64; at += 64)
    Compress(h, message.data() + at);
  // The tail, a 1 bit, zeros, the length in bits: one or two blocks.
  std::uint8_t tail[128] = {};
  const auto rest = message.size() - at;
  for (std::size_t i = 0; i < rest; ++i)
    tail[i] = message[at + i];
  tail[rest] = 0x80;
  const std::size_t blocks = rest < 56 ? 1 : 2;
  const std::uint64_t bits = std::uint64_t{message.size()} * 8;
  for (int i = 0; i < 8; ++i)
    tail[blocks * 64 - 1 - i] = static_cast<std::uint8_t>(bits >> (8 * i));
  for (std::size_t i = 0; i < blocks; ++i)
    Compress(h, tail + 64 * i);
  Sha256Digest digest{};
  for (int i = 0; i < 8; ++i)
    for (int j = 0; j < 4; ++j)
      digest[4 * i + j] = static_cast<std::uint8_t>(h[i] >> (24 - 8 * j));
  return digest;
}

int LeadingZeroBits(const Sha256Digest &digest) {
  int zeros = 0;
  for (const auto byte : digest) {
    if (byte != 0)
      return zeros + std::countl_zero(byte);
    zeros += 8;
  }
  return zeros;
}
Sha256Digest HmacSha256(std::span<const std::uint8_t> key, std::span<const std::uint8_t> message) {
  // RFC 2104: a key longer than the block is hashed first, then padded.
  std::uint8_t block[64] = {};
  if (key.size() > sizeof block) {
    const auto hashed = Sha256(key);
    std::copy(hashed.begin(), hashed.end(), block);
  } else {
    std::copy(key.begin(), key.end(), block);
  }
  std::vector<std::uint8_t> inner(sizeof block + message.size());
  for (std::size_t i = 0; i < sizeof block; ++i)
    inner[i] = block[i] ^ 0x36;
  std::copy(message.begin(), message.end(), inner.begin() + sizeof block);
  const auto innerDigest = Sha256(inner);
  std::uint8_t outer[sizeof block + 32];
  for (std::size_t i = 0; i < sizeof block; ++i)
    outer[i] = block[i] ^ 0x5c;
  std::copy(innerDigest.begin(), innerDigest.end(), outer + sizeof block);
  return Sha256(outer);
}

std::vector<std::uint8_t> HkdfSha256(std::span<const std::uint8_t> salt,
                                     std::span<const std::uint8_t> ikm,
                                     std::span<const std::uint8_t> info, std::size_t length) {
  length = std::min<std::size_t>(length, 255 * 32);
  // RFC 5869, 2.2: no salt is a salt of 32 zeros.
  const std::uint8_t zeros[32] = {};
  const auto prk = HmacSha256(salt.empty() ? std::span<const std::uint8_t>(zeros) : salt, ikm);
  std::vector<std::uint8_t> out;
  out.reserve(length);
  std::vector<std::uint8_t> block;
  for (std::uint8_t counter = 1; out.size() < length; ++counter) {
    // T(n) = HMAC(PRK, T(n-1) | info | n)
    block.insert(block.end(), info.begin(), info.end());
    block.push_back(counter);
    const auto t = HmacSha256(prk, block);
    const auto take = std::min<std::size_t>(t.size(), length - out.size());
    out.insert(out.end(), t.begin(), t.begin() + static_cast<std::ptrdiff_t>(take));
    block.assign(t.begin(), t.end());
  }
  return out;
}
} // namespace tandem::net
