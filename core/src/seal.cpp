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

std::string SealKeyText(const Key32 &key) {
  static constexpr char kHex[] = "0123456789abcdef";
  std::string out;
  out.reserve(64);
  for (const auto byte : key) {
    out.push_back(kHex[byte >> 4]);
    out.push_back(kHex[byte & 0xF]);
  }
  return out;
}

std::optional<Key32> ParseSealKey(std::string_view text) {
  if (text.size() != 64)
    return std::nullopt;
  const auto digit = [](char c) -> int {
    if (c >= '0' && c <= '9')
      return c - '0';
    if (c >= 'a' && c <= 'f')
      return c - 'a' + 10;
    if (c >= 'A' && c <= 'F')
      return c - 'A' + 10;
    return -1;
  };
  Key32 key{};
  for (std::size_t i = 0; i < key.size(); ++i) {
    const int high = digit(text[2 * i]), low = digit(text[2 * i + 1]);
    if (high < 0 || low < 0)
      return std::nullopt;
    key[i] = static_cast<std::uint8_t>(high << 4 | low);
  }
  return key;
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

namespace {
constexpr std::uint8_t kHello = 1;
constexpr std::uint8_t kReply = 2;
constexpr std::size_t kProofSize = 16;

bool Tagged(std::span<const std::uint8_t> datagram, std::size_t size, std::uint8_t type) {
  return datagram.size() == size && datagram[0] == 't' && datagram[1] == 's' &&
         datagram[2] == 'l' && datagram[3] == type;
}

Key32 KeyAt(std::span<const std::uint8_t> datagram, std::size_t at) {
  Key32 key{};
  std::copy_n(datagram.begin() + static_cast<std::ptrdiff_t>(at), key.size(), key.begin());
  return key;
}

struct Derived {
  Key32 toHost{};
  Key32 toGuest{};
  Key32 proof{};
};

// Both X25519 secrets (`first` with the host's ephemeral key, `second` with
// its static one) into the three keys; none if either is all zeros.
std::optional<Derived> Derive(Key32 first, Key32 second, const Key32 &guestEphemeral,
                              const Key32 &hostEphemeral, const Key32 &hostStatic) {
  const Key32 zero{};
  const bool low = crypto_verify32(first.data(), zero.data()) == 0 ||
                   crypto_verify32(second.data(), zero.data()) == 0;
  std::array<std::uint8_t, 64> ikm{};
  std::copy(first.begin(), first.end(), ikm.begin());
  std::copy(second.begin(), second.end(), ikm.begin() + 32);
  crypto_wipe(first.data(), first.size());
  crypto_wipe(second.data(), second.size());
  if (low) {
    crypto_wipe(ikm.data(), ikm.size());
    return std::nullopt;
  }
  constexpr std::string_view kSalt = "tandem seal 1";
  std::array<std::uint8_t, 96> info{};
  std::copy(guestEphemeral.begin(), guestEphemeral.end(), info.begin());
  std::copy(hostEphemeral.begin(), hostEphemeral.end(), info.begin() + 32);
  std::copy(hostStatic.begin(), hostStatic.end(), info.begin() + 64);
  auto okm = HkdfSha256(
      std::span(reinterpret_cast<const std::uint8_t *>(kSalt.data()), kSalt.size()), ikm, info, 96);
  crypto_wipe(ikm.data(), ikm.size());
  Derived out;
  std::copy_n(okm.begin(), 32, out.toHost.begin());
  std::copy_n(okm.begin() + 32, 32, out.toGuest.begin());
  std::copy_n(okm.begin() + 64, 32, out.proof.begin());
  crypto_wipe(okm.data(), okm.size());
  return out;
}

std::array<std::uint8_t, kProofSize> ProofOf(const Key32 &key,
                                             std::span<const std::uint8_t> signedPart) {
  const auto mac = HmacSha256(key, signedPart);
  std::array<std::uint8_t, kProofSize> proof{};
  std::copy_n(mac.begin(), kProofSize, proof.begin());
  return proof;
}
} // namespace

std::array<std::uint8_t, kSealHelloSize> SealHello(const KeyPair &guestEphemeral) {
  std::array<std::uint8_t, kSealHelloSize> hello{'t', 's', 'l', kHello};
  std::copy(guestEphemeral.pub.begin(), guestEphemeral.pub.end(), hello.begin() + 4);
  return hello;
}

std::optional<SealAnswer> AnswerSealHello(const KeyPair &hostStatic, const KeyPair &hostEphemeral,
                                          std::span<const std::uint8_t> hello) {
  if (!Tagged(hello, kSealHelloSize, kHello))
    return std::nullopt;
  const auto guest = KeyAt(hello, 4);
  Key32 first{}, second{};
  crypto_x25519(first.data(), hostEphemeral.secret.data(), guest.data());
  crypto_x25519(second.data(), hostStatic.secret.data(), guest.data());
  auto derived = Derive(first, second, guest, hostEphemeral.pub, hostStatic.pub);
  if (!derived)
    return std::nullopt;
  SealAnswer answer;
  auto &reply = answer.reply;
  reply[0] = 't';
  reply[1] = 's';
  reply[2] = 'l';
  reply[3] = kReply;
  std::copy(hostEphemeral.pub.begin(), hostEphemeral.pub.end(), reply.begin() + 4);
  std::copy(hostStatic.pub.begin(), hostStatic.pub.end(), reply.begin() + 36);
  const auto proof = ProofOf(derived->proof, std::span(reply).first(68));
  std::copy(proof.begin(), proof.end(), reply.begin() + 68);
  answer.keys = {.send = derived->toGuest, .receive = derived->toHost};
  crypto_wipe(&*derived, sizeof(Derived));
  return answer;
}

std::optional<SealAccepted> ReadSealReply(const KeyPair &guestEphemeral,
                                          std::span<const std::uint8_t> reply,
                                          const std::optional<Key32> &pinned) {
  if (!Tagged(reply, kSealReplySize, kReply))
    return std::nullopt;
  const auto hostEphemeral = KeyAt(reply, 4);
  const auto hostStatic = KeyAt(reply, 36);
  if (pinned && crypto_verify32(pinned->data(), hostStatic.data()) != 0)
    return std::nullopt;
  Key32 first{}, second{};
  crypto_x25519(first.data(), guestEphemeral.secret.data(), hostEphemeral.data());
  crypto_x25519(second.data(), guestEphemeral.secret.data(), hostStatic.data());
  auto derived = Derive(first, second, guestEphemeral.pub, hostEphemeral, hostStatic);
  if (!derived)
    return std::nullopt;
  const auto proof = ProofOf(derived->proof, reply.first(68));
  const bool proven = crypto_verify16(proof.data(), reply.data() + 68) == 0;
  SealAccepted accepted{.keys = {.send = derived->toHost, .receive = derived->toGuest},
                        .hostStatic = hostStatic};
  crypto_wipe(&*derived, sizeof(Derived));
  if (!proven)
    return std::nullopt;
  return accepted;
}
} // namespace tandem::net
