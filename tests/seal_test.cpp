#include "sha256.hpp"

#include <tandem/seal.hpp>

#include <doctest/doctest.h>

#include <algorithm>
#include <string>
#include <string_view>

using namespace tandem;

namespace {
std::vector<std::uint8_t> Bytes(std::string_view hex) {
  std::vector<std::uint8_t> out;
  for (std::size_t i = 0; i + 1 < hex.size(); i += 2)
    out.push_back(static_cast<std::uint8_t>(std::stoi(std::string(hex.substr(i, 2)), nullptr, 16)));
  return out;
}

net::Key32 Key(std::string_view hex) {
  net::Key32 key{};
  const auto bytes = Bytes(hex);
  std::copy(bytes.begin(), bytes.end(), key.begin());
  return key;
}

std::vector<std::uint8_t> Text(std::string_view text) { return {text.begin(), text.end()}; }

net::Key32 Filled(std::uint8_t value) {
  net::Key32 key{};
  key.fill(value);
  return key;
}
} // namespace

TEST_CASE("seal: HMAC-SHA-256 and HKDF-SHA-256 give the RFCs' vectors") {
  // RFC 4231, test case 2.
  const auto mac = net::HmacSha256(Text("Jefe"), Text("what do ya want for nothing?"));
  CHECK(std::vector<std::uint8_t>(mac.begin(), mac.end()) ==
        Bytes("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"));
  // RFC 4231, test case 6: a key longer than the block.
  const std::vector<std::uint8_t> longKey(131, 0xaa);
  const auto longMac =
      net::HmacSha256(longKey, Text("Test Using Larger Than Block-Size Key - Hash Key First"));
  CHECK(std::vector<std::uint8_t>(longMac.begin(), longMac.end()) ==
        Bytes("60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"));
  // RFC 5869, test case 1.
  const std::vector<std::uint8_t> ikm(22, 0x0b);
  CHECK(net::HkdfSha256(Bytes("000102030405060708090a0b0c"), ikm, Bytes("f0f1f2f3f4f5f6f7f8f9"),
                        42) == Bytes("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4"
                                     "c5bf34007208d5b887185865"));
}

TEST_CASE("seal: X25519 gives RFC 7748's shared secret, and both ends the same keys") {
  // RFC 7748, 6.1.
  const auto alice =
      net::KeyPairOf(Key("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"));
  const auto bob =
      net::KeyPairOf(Key("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb"));
  CHECK(alice.pub == Key("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"));
  CHECK(bob.pub == Key("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"));
  const auto shared = Key("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
  // The keys are HKDF of that secret over both public keys, initiator first.
  std::vector<std::uint8_t> info(alice.pub.begin(), alice.pub.end());
  info.insert(info.end(), bob.pub.begin(), bob.pub.end());
  const auto okm = net::HkdfSha256(Text("tandem seal 1"), shared, info, 64);

  const auto a = net::SealKeysOf(alice, bob.pub, true);
  const auto b = net::SealKeysOf(bob, alice.pub, false);
  REQUIRE(a);
  REQUIRE(b);
  CHECK(std::vector<std::uint8_t>(a->send.begin(), a->send.end()) ==
        std::vector<std::uint8_t>(okm.begin(), okm.begin() + 32));
  CHECK(a->send == b->receive);
  CHECK(a->receive == b->send);
  CHECK(a->send != a->receive);
  // Both ends claiming to start give keys that do not match.
  const auto both = net::SealKeysOf(bob, alice.pub, true);
  REQUIRE(both);
  CHECK(both->send != a->receive);
}

TEST_CASE("seal: a low-order public key gives no keys") {
  const auto own = net::KeyPairOf(Filled(7));
  CHECK_FALSE(net::SealKeysOf(own, net::Key32{}, true));
  // 1: a point of order 1 on Curve25519.
  net::Key32 one{};
  one[0] = 1;
  CHECK_FALSE(net::SealKeysOf(own, one, false));
}

TEST_CASE("seal: a datagram opens once, in any order inside the window") {
  const auto key = Filled(0x42);
  net::Sealer sealer(key);
  net::Opener opener(key);
  const auto plain = Text("a PlayerState, more or less");
  const auto first = sealer.Seal(plain);
  CHECK(first.size() == plain.size() + net::kSealOverhead);
  CHECK(sealer.Sealed() == 1);
  // The cipher text is not the plain text.
  CHECK(std::search(first.begin(), first.end(), plain.begin(), plain.end()) == first.end());
  const auto opened = opener.Open(first);
  REQUIRE(opened);
  CHECK(*opened == plain);
  // The same datagram again: a repeat.
  CHECK_FALSE(opener.Open(first));

  // Late ones open once, inside the window.
  std::vector<std::vector<std::uint8_t>> sealed;
  for (int i = 0; i < 10; ++i)
    sealed.push_back(sealer.Seal(Text("datagram " + std::to_string(i))));
  CHECK(opener.Open(sealed[9]));
  CHECK(opener.Open(sealed[3]));
  CHECK_FALSE(opener.Open(sealed[3]));
  CHECK(opener.Open(sealed[0]));
  CHECK_FALSE(opener.Open(sealed[9]));
  // An empty plain text is a datagram too.
  const auto empty = sealer.Seal({});
  CHECK(empty.size() == net::kSealOverhead);
  const auto none = opener.Open(empty);
  REQUIRE(none);
  CHECK(none->empty());
}

TEST_CASE("seal: older than the window, changed, cut or another key's: refused") {
  const auto key = Filled(0x42);
  net::Sealer sealer(key);
  net::Opener opener(key);
  const auto old = sealer.Seal(Text("old"));
  for (std::uint64_t i = 0; i < net::kSealWindow; ++i)
    sealer.Seal(Text("skipped"));
  CHECK(opener.Open(sealer.Seal(Text("new"))));
  // 65 behind the newest: out of the window, even never seen.
  CHECK_FALSE(opener.Open(old));

  auto changed = sealer.Seal(Text("changed"));
  changed[net::kSealCounterSize] ^= 1;
  CHECK_FALSE(opener.Open(changed));
  auto tag = sealer.Seal(Text("tag"));
  tag.back() ^= 0x80;
  CHECK_FALSE(opener.Open(tag));
  // The counter is the nonce: moving it breaks the tag.
  auto moved = sealer.Seal(Text("moved"));
  moved[0] ^= 1;
  CHECK_FALSE(opener.Open(moved));
  const auto whole = sealer.Seal(Text("cut"));
  CHECK_FALSE(opener.Open(std::span(whole).first(net::kSealOverhead - 1)));
  CHECK_FALSE(opener.Open(std::span(whole).first(whole.size() - 1)));

  net::Opener stranger(Filled(0x43));
  CHECK_FALSE(stranger.Open(sealer.Seal(Text("not yours"))));
  // A refused datagram does not move the window: the real one still opens.
  const auto real = sealer.Seal(Text("real"));
  auto forged = real;
  forged.back() ^= 1;
  CHECK_FALSE(opener.Open(forged));
  CHECK(opener.Open(real));
}

TEST_CASE("seal: keys as text, and back") {
  const auto key = Key("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
  CHECK(net::SealKeyText(key) ==
        "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
  CHECK(net::ParseSealKey(net::SealKeyText(key)) == key);
  CHECK(net::ParseSealKey("77076D0A7318A57D3C16C17251B26645DF4C2F87EBC0992AB177FBA51DB92C2A") ==
        key);
  CHECK_FALSE(net::ParseSealKey("77076d0a"));
  CHECK_FALSE(net::ParseSealKey(std::string(63, 'a') + "g"));
}

TEST_CASE("seal: two random key pairs agree") {
  const auto a = net::KeyPairOf(net::RandomKey());
  const auto b = net::KeyPairOf(net::RandomKey());
  CHECK(a.secret != b.secret);
  const auto ka = net::SealKeysOf(a, b.pub, true);
  const auto kb = net::SealKeysOf(b, a.pub, false);
  REQUIRE(ka);
  REQUIRE(kb);
  net::Sealer sealer(ka->send);
  net::Opener opener(kb->receive);
  const auto plain = Text("hello");
  CHECK(opener.Open(sealer.Seal(plain)) == plain);
}

TEST_CASE("seal: the handshake gives both ends matching keys and the host's static key") {
  const auto host = net::KeyPairOf(Filled(1));
  const auto hostEphemeral = net::KeyPairOf(Filled(2));
  const auto guest = net::KeyPairOf(Filled(3));
  const auto hello = net::SealHello(guest);
  CHECK(hello.size() == net::kSealHelloSize);
  const auto answer = net::AnswerSealHello(host, hostEphemeral, hello);
  REQUIRE(answer);
  // First use: no pinned key, the host's is learnt.
  const auto first = net::ReadSealReply(guest, answer->reply, std::nullopt);
  REQUIRE(first);
  CHECK(first->hostStatic == host.pub);
  CHECK(first->keys.send == answer->keys.receive);
  CHECK(first->keys.receive == answer->keys.send);
  CHECK(first->keys.send != first->keys.receive);
  // Pinned: the same key passes.
  CHECK(net::ReadSealReply(guest, answer->reply, host.pub));
  // Sealed both ways.
  net::Sealer toHost(first->keys.send);
  net::Opener atHost(answer->keys.receive);
  CHECK(atHost.Open(toHost.Seal(Text("Hello"))) == Text("Hello"));
  net::Sealer toGuest(answer->keys.send);
  net::Opener atGuest(first->keys.receive);
  CHECK(atGuest.Open(toGuest.Seal(Text("Welcome"))) == Text("Welcome"));
}

TEST_CASE("seal: a host without the pinned key, a forged proof or another hello's reply fail") {
  const auto host = net::KeyPairOf(Filled(1));
  const auto guest = net::KeyPairOf(Filled(3));
  const auto answer = net::AnswerSealHello(host, net::KeyPairOf(Filled(2)), net::SealHello(guest));
  REQUIRE(answer);

  // A man in the middle answers with its own static key: refused when pinned.
  const auto stranger = net::KeyPairOf(Filled(9));
  const auto middle =
      net::AnswerSealHello(stranger, net::KeyPairOf(Filled(8)), net::SealHello(guest));
  REQUIRE(middle);
  CHECK_FALSE(net::ReadSealReply(guest, middle->reply, host.pub));
  // It claims the host's static key but lacks its secret: the proof fails.
  auto claimed = middle->reply;
  std::copy(host.pub.begin(), host.pub.end(), claimed.begin() + 36);
  CHECK_FALSE(net::ReadSealReply(guest, claimed, host.pub));
  CHECK_FALSE(net::ReadSealReply(guest, claimed, std::nullopt));
  // Any byte changed: refused.
  for (std::size_t at = 0; at < net::kSealReplySize; at += 7) {
    auto changed = answer->reply;
    changed[at] ^= 0x10;
    CHECK_FALSE(net::ReadSealReply(guest, changed, std::nullopt));
  }
  // The reply to another guest's hello.
  const auto other = net::KeyPairOf(Filled(4));
  CHECK_FALSE(net::ReadSealReply(other, answer->reply, host.pub));
  // Not a handshake datagram, or a low-order key in the hello.
  CHECK_FALSE(net::ReadSealReply(guest, std::span(answer->reply).first(80), std::nullopt));
  auto hello = net::SealHello(guest);
  hello[3] = 2;
  CHECK_FALSE(net::AnswerSealHello(host, net::KeyPairOf(Filled(2)), hello));
  std::array<std::uint8_t, net::kSealHelloSize> low{'t', 's', 'l', 1};
  CHECK_FALSE(net::AnswerSealHello(host, net::KeyPairOf(Filled(2)), low));
}

TEST_CASE("seal: a repeated hello answered with the stored reply keeps one set of keys") {
  const auto host = net::KeyPairOf(Filled(1));
  const auto guest = net::KeyPairOf(Filled(3));
  const auto hello = net::SealHello(guest);
  const auto once = net::AnswerSealHello(host, net::KeyPairOf(Filled(2)), hello);
  // A new ephemeral key for the resend would give other keys: why the host
  // answers a repeat with the reply it stored.
  const auto twice = net::AnswerSealHello(host, net::KeyPairOf(Filled(5)), hello);
  REQUIRE(once);
  REQUIRE(twice);
  CHECK(once->keys.send != twice->keys.send);
  const auto read = net::ReadSealReply(guest, once->reply, host.pub);
  REQUIRE(read);
  CHECK(read->keys.receive == once->keys.send);
}
