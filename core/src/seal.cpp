#include "tandem/seal.hpp"

#include "sha256.hpp"

#include <monocypher.h>

#include <algorithm>
#include <random>
#include <string_view>

namespace tandem::net {
namespace {
using Nonce = std::array<std::uint8_t, 24>;

Nonce NonceOf(std::uint64_t counter) {
  Nonce nonce{};
  for (std::size_t i = 0; i < kSealCounterSize; ++i)
    nonce[i] = static_cast<std::uint8_t>(counter >> (8 * i));
  return nonce;
}

std::uint64_t CounterOf(std::span<const std::uint8_t> datagram) {
  std::uint64_t counter = 0;
  for (std::size_t i = 0; i < kSealCounterSize; ++i)
    counter |= std::uint64_t{datagram[i]} << (8 * i);
  return counter;
}
} // namespace

KeyPair KeyPairOf(const Key32 &random) {
  KeyPair pair{.secret = random};
  crypto_x25519_public_key(pair.pub.data(), pair.secret.data());
  return pair;
}

Key32 RandomKey() {
  std::random_device random;
  Key32 key{};
  for (std::size_t i = 0; i < key.size(); i += 4) {
    const auto word = random();
    for (std::size_t j = 0; j < 4; ++j)
      key[i + j] = static_cast<std::uint8_t>(word >> (8 * j));
  }
  return key;
}

std::optional<SealKeys> SealKeysOf(const KeyPair &own, const Key32 &theirs, bool initiator) {
  Key32 shared{};
  crypto_x25519(shared.data(), own.secret.data(), theirs.data());
  const Key32 zero{};
  if (crypto_verify32(shared.data(), zero.data()) == 0)
    return std::nullopt;
  constexpr std::string_view kSalt = "tandem seal 1";
  std::array<std::uint8_t, 64> info{};
  const auto &first = initiator ? own.pub : theirs;
  const auto &second = initiator ? theirs : own.pub;
  std::copy(first.begin(), first.end(), info.begin());
  std::copy(second.begin(), second.end(), info.begin() + 32);
  auto okm =
      HkdfSha256(std::span(reinterpret_cast<const std::uint8_t *>(kSalt.data()), kSalt.size()),
                 shared, info, 64);
  crypto_wipe(shared.data(), shared.size());
  SealKeys keys;
  auto &toResponder = initiator ? keys.send : keys.receive;
  auto &toInitiator = initiator ? keys.receive : keys.send;
  std::copy(okm.begin(), okm.begin() + 32, toResponder.begin());
  std::copy(okm.begin() + 32, okm.end(), toInitiator.begin());
  crypto_wipe(okm.data(), okm.size());
  return keys;
}

Sealer::Sealer(const Key32 &key) : m_key(key) {}

Sealer::~Sealer() { crypto_wipe(m_key.data(), m_key.size()); }

std::vector<std::uint8_t> Sealer::Seal(std::span<const std::uint8_t> plain) {
  if (m_next == UINT64_MAX)
    return {};
  const auto counter = m_next++;
  std::vector<std::uint8_t> out(kSealOverhead + plain.size());
  const auto nonce = NonceOf(counter);
  std::copy(nonce.begin(), nonce.begin() + kSealCounterSize, out.begin());
  auto *cipher = out.data() + kSealCounterSize;
  auto *tag = cipher + plain.size();
  crypto_aead_lock(cipher, tag, m_key.data(), nonce.data(), nullptr, 0, plain.data(), plain.size());
  return out;
}

Opener::Opener(const Key32 &key) : m_key(key) {}

Opener::~Opener() { crypto_wipe(m_key.data(), m_key.size()); }

std::optional<std::vector<std::uint8_t>> Opener::Open(std::span<const std::uint8_t> datagram) {
  if (datagram.size() < kSealOverhead)
    return std::nullopt;
  const auto counter = CounterOf(datagram);
  // A repeat or one too old is refused before any work.
  if (m_any && counter <= m_highest) {
    const auto behind = m_highest - counter;
    if (behind >= kSealWindow || (m_window >> behind & 1) != 0)
      return std::nullopt;
  }
  const auto size = datagram.size() - kSealOverhead;
  const auto *cipher = datagram.data() + kSealCounterSize;
  const auto *tag = cipher + size;
  std::vector<std::uint8_t> plain(size);
  const auto nonce = NonceOf(counter);
  if (crypto_aead_unlock(plain.data(), tag, m_key.data(), nonce.data(), nullptr, 0, cipher, size) !=
      0)
    return std::nullopt;
  // Only a datagram that opened moves the window.
  if (!m_any) {
    m_any = true;
    m_highest = counter;
    m_window = 1;
  } else if (counter > m_highest) {
    const auto ahead = counter - m_highest;
    m_window = ahead >= kSealWindow ? 1 : (m_window << ahead) | 1;
    m_highest = counter;
  } else {
    m_window |= std::uint64_t{1} << (m_highest - counter);
  }
  return plain;
}
} // namespace tandem::net
