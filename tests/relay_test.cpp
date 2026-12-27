// Sessions through tandem-relay. The "relay" suite needs a real relay
// process: tests/relay_loopback.sh starts one on 127.0.0.1 and runs it with
// TANDEM_RELAY set (without it those cases are skipped). The rest needs none.

#include "ports.hpp"
#include "sha256.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/files.hpp"
#include "tandem/hide_codes.hpp"
#include "tandem/session_note.hpp"
#include "tandem/sim/virtual_clock.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <format>
#include <functional>
#include <thread>

#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};
// The relay link's waits, shortened as kFast shortens the session's (the
// game's: net::RelayTimes{}): what the cases below wait out is the same
// sequence of events, sooner.
constexpr net::RelayTimes kFastRelay{.chooseMs = 300,
                                     .probeMs = 300,
                                     .idleProbeMs = 1000,
                                     .lostAfterProbeMs = 500,
                                     .holdMs = 8000,
                                     .punchMs = 1000,
                                     .directSilentMs = 500};

// Runs every endpoint until `done` holds or `limit` passes (stretched on a
// busy machine, test::Patience: a wait for a state).
bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 3s, bool stretch = true) {
  const auto deadline =
      std::chrono::steady_clock::now() + (stretch ? test::Patience(limit) : limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline) {
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  }
  return finished;
}

std::optional<std::string> EndOf(Endpoint &endpoint, std::chrono::milliseconds limit) {
  std::optional<std::string> reason;
  Pump(
      {&endpoint},
      [&](std::size_t, const auto &events) {
        for (const auto &event : events)
          if (const auto *ended = std::get_if<events::Ended>(&event))
            reason = ended->reason;
        return reason.has_value();
      },
      limit);
  return reason;
}

// The relay from TANDEM_RELAY, or nothing (the suite is skipped).
std::optional<net::RelayOptions> TestRelay() {
  const char *text = std::getenv("TANDEM_RELAY");
  net::RelayOptions relay;
  if (!text || !net::ParseRelayAddress(text, relay.address, relay.port))
    return std::nullopt;
  return relay;
}

#define NEEDS_RELAY(relay)                                                                         \
  const auto relay = TestRelay();                                                                  \
  if (!relay) {                                                                                    \
    MESSAGE("TANDEM_RELAY unset: skipped (tests/relay_loopback.sh runs it)");                      \
    return;                                                                                        \
  }

// A fleet of two relays and its entrance (tests/relay_loopback.sh):
// TANDEM_RELAY_FLEET="ip:port,ip:port", TANDEM_RELAY_FRONT="ip:port".
struct Fleet {
  net::RelayOptions replicas[2];
  net::RelayOptions front;
};

std::optional<Fleet> TestFleet() {
  const char *fleet = std::getenv("TANDEM_RELAY_FLEET");
  const char *front = std::getenv("TANDEM_RELAY_FRONT");
  if (!fleet || !front)
    return std::nullopt;
  const std::string_view text(fleet);
  const auto comma = text.find(',');
  Fleet out;
  if (comma == std::string_view::npos ||
      !net::ParseRelayAddress(text.substr(0, comma), out.replicas[0].address,
                              out.replicas[0].port) ||
      !net::ParseRelayAddress(text.substr(comma + 1), out.replicas[1].address,
                              out.replicas[1].port) ||
      !net::ParseRelayAddress(front, out.front.address, out.front.port))
    return std::nullopt;
  return out;
}

std::string AddressOf(const net::RelayOptions &relay) {
  return relay.address + ":" + std::to_string(relay.port);
}

// A relay process of our own (TANDEM_RELAY_BIN), to stop and start again.
class RelayProcess {
public:
  RelayProcess(std::string binary, std::uint16_t port)
      : m_binary(std::move(binary)), m_port(port) {}
  ~RelayProcess() { Kill(); }

  bool Start() {
    const auto udp = "127.0.0.1:" + std::to_string(m_port);
    // Every flag its environment could set (TANDEM_RELAY_FRONT is the
    // fleet's, tests/relay_loopback.sh), given here.
    std::vector<std::string> args{
        m_binary,  "serve", "--allow-any-host", "--udp", udp,         "--http", "127.0.0.1:0",
        "--peers", udp,     "--shard",          "0",     "--readers", "2",      "--front="};
    std::vector<char *> argv;
    for (auto &arg : args)
      argv.push_back(arg.data());
    argv.push_back(nullptr);
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0);
    const bool ok =
        posix_spawn(&m_pid, m_binary.c_str(), &actions, nullptr, argv.data(), environ) == 0;
    posix_spawn_file_actions_destroy(&actions);
    return ok;
  }
  // A crash: no drain, every session forgotten.
  void Kill() {
    if (m_pid <= 0)
      return;
    ::kill(m_pid, SIGKILL);
    waitpid(m_pid, nullptr, 0);
    m_pid = 0;
  }
  net::RelayOptions Options() const { return {.address = "127.0.0.1", .port = m_port}; }

private:
  std::string m_binary;
  std::uint16_t m_port;
  pid_t m_pid{};
};

// A relay of the test's making, no process (wire.go's framing): it answers
// each host registration (RegisterHost: the first, its refreshes and
// probes) with Registered, or with the error `refuse` while the secret is
// `refused` (a relay holding that session for another address).
class FakeRelay {
public:
  using Secret = std::array<std::uint8_t, 16>;
  explicit FakeRelay(std::uint16_t port) : m_port(port) {
    m_fd = ::socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in at{};
    at.sin_family = AF_INET;
    at.sin_port = htons(port);
    at.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    m_bound = m_fd >= 0 && ::bind(m_fd, reinterpret_cast<const sockaddr *>(&at), sizeof at) == 0 &&
              ::fcntl(m_fd, F_SETFL, O_NONBLOCK) == 0;
  }
  ~FakeRelay() {
    if (m_fd >= 0)
      ::close(m_fd);
  }
  FakeRelay(const FakeRelay &) = delete;
  FakeRelay &operator=(const FakeRelay &) = delete;
  bool Bound() const { return m_bound; }
  net::RelayOptions Options() const { return {.address = "127.0.0.1", .port = m_port}; }

  std::uint8_t refuse{};
  Secret refused{};
  std::vector<Secret> secrets; // each one registered with, in order
  // JoinHost (26): the secrets said with an ID, from where the last came, and
  // the port of the relay it is sent on to (0: no answer).
  std::vector<Secret> asked;
  sockaddr_in asker{};
  std::uint16_t sendOn{};

  // Redirect (11) `to`, to 127.0.0.1:`port`.
  void Redirect(const sockaddr_in &to, std::uint16_t port) {
    const std::uint8_t answer[]{'T',
                                'N',
                                'R',
                                '1',
                                11,
                                4,
                                127,
                                0,
                                0,
                                1,
                                static_cast<std::uint8_t>(port >> 8),
                                static_cast<std::uint8_t>(port)};
    ::sendto(m_fd, answer, sizeof answer, 0, reinterpret_cast<const sockaddr *>(&to), sizeof to);
  }

  void Serve() {
    std::uint8_t buffer[1600];
    for (;;) {
      sockaddr_in from{};
      socklen_t fromSize = sizeof from;
      const auto n = ::recvfrom(m_fd, buffer, sizeof buffer, 0, reinterpret_cast<sockaddr *>(&from),
                                &fromSize);
      if (n <= 0)
        return;
      if (n == 64 && std::memcmp(buffer, "TNR1", 4) == 0 && buffer[4] == 26) {
        std::memcpy(asked.emplace_back().data(), buffer + 5 + 16, 16);
        asker = from;
        if (sendOn != 0)
          Redirect(from, sendOn);
        continue;
      }
      // RegisterHost (1): magic, type, the secret, the token.
      if (n < 5 + 16 || std::memcmp(buffer, "TNR1", 4) != 0 || buffer[4] != 1)
        continue;
      Secret secret{};
      std::memcpy(secret.data(), buffer + 5, secret.size());
      if (secrets.empty() || secrets.back() != secret)
        secrets.push_back(secret);
      std::vector<std::uint8_t> answer{'T', 'N', 'R', '1'};
      if (refuse != 0 && secret == refused)
        answer.insert(answer.end(), {6, refuse}); // Error
      else
        answer.insert(answer.end(), {3, 0, 0}); // Registered, channel 0
      ::sendto(m_fd, answer.data(), answer.size(), 0, reinterpret_cast<const sockaddr *>(&from),
               fromSize);
    }
  }

private:
  std::uint16_t m_port;
  int m_fd{-1};
  bool m_bound{};
};

// A home router on 127.0.0.1 between one game and the relay: the relay sees
// its outer socket, another one after Move() (a new public address: Wi-Fi to
// cable, a router that started again).
class Router {
public:
  Router(std::uint16_t port, const net::RelayOptions &relay) : m_port(port) {
    m_relay.sin_family = AF_INET;
    m_relay.sin_port = htons(relay.port);
    m_relay.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    m_inner = Open(port);
    m_outer = Open(0);
  }
  ~Router() {
    ::close(m_inner);
    ::close(m_outer);
  }
  Router(const Router &) = delete;
  Router &operator=(const Router &) = delete;
  bool Bound() const { return m_inner >= 0 && m_outer >= 0; }
  net::RelayOptions Options() const { return {.address = "127.0.0.1", .port = m_port}; }

  void Move() {
    const int next = Open(0); // (before the old one's end: not its port again)
    ::close(m_outer);
    m_outer = next;
  }
  void Serve() {
    std::uint8_t buffer[1600];
    socklen_t size = sizeof m_game;
    for (ssize_t n; (n = ::recvfrom(m_inner, buffer, sizeof buffer, 0,
                                    reinterpret_cast<sockaddr *>(&m_game), &size)) > 0;)
      ::sendto(m_outer, buffer, static_cast<std::size_t>(n), 0,
               reinterpret_cast<const sockaddr *>(&m_relay), sizeof m_relay);
    for (ssize_t n; (n = ::recv(m_outer, buffer, sizeof buffer, 0)) > 0;)
      ::sendto(m_inner, buffer, static_cast<std::size_t>(n), 0,
               reinterpret_cast<const sockaddr *>(&m_game), sizeof m_game);
  }

private:
  static int Open(std::uint16_t port) {
    const int fd = ::socket(AF_INET, SOCK_DGRAM, 0);
    sockaddr_in at{};
    at.sin_family = AF_INET;
    at.sin_port = htons(port);
    at.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (fd >= 0 && ::bind(fd, reinterpret_cast<const sockaddr *>(&at), sizeof at) == 0 &&
        ::fcntl(fd, F_SETFL, O_NONBLOCK) == 0)
      return fd;
    if (fd >= 0)
      ::close(fd);
    return -1;
  }
  std::uint16_t m_port;
  int m_inner{-1}, m_outer{-1};
  sockaddr_in m_relay{}, m_game{};
};

// The host's join code, once the relay gave it.
std::string CodeOf(Endpoint &host, std::chrono::milliseconds limit = 3s) {
  std::string code;
  Pump(
      {&host},
      [&](std::size_t, const auto &) {
        if (const auto relay = host.Relay())
          code = relay->code;
        return !code.empty();
      },
      limit);
  return code;
}

// Runs the endpoints until every guest is in the session.
bool AllJoined(std::vector<Endpoint *> endpoints, std::chrono::milliseconds limit = 4s) {
  return Pump(
      endpoints,
      [&](std::size_t, const auto &) {
        return std::ranges::all_of(endpoints, [](Endpoint *e) { return e->IsJoined(); });
      },
      limit);
}
} // namespace

TEST_CASE("a log line keeps two characters of a join code") {
  CHECK(net::HideJoinCodes("join code K7Q-2M9 (relay 192.0.2.1:27460, replica 1)") ==
        "join code K7\u2026 (relay 192.0.2.1:27460, replica 1)");
  CHECK(net::HideJoinCodes("K7Q-2M9") == "K7\u2026");
  CHECK(net::HideJoinCodes("\"k7q-2m9\", K7Q-2M9.") == "\"k7\u2026\", K7\u2026.");
  CHECK(net::HideJoinCodes("code ABC-DEF: none") == "code AB\u2026: none");
  for (const std::string line :
       {"2026-12-24 01:02:03", "the all-day non-own mid-way", "a1b2-c3d-4e5", "co-op", "-", "ABC-",
        "K7Q-2M", "xK7Q-2M9", "K7Q-2M9_1", "f8ec0ee5-1b2c-4d3e-8f90-123456789abc", ""})
    CHECK(net::HideJoinCodes(line) == line);
}

TEST_CASE("join codes are read the way players type them") {
  CHECK(net::NormalizeJoinCode("k7q-2m9") == "K7Q2M9");
  CHECK(net::NormalizeJoinCode(" O1L I00 ") == "011100");
  CHECK_FALSE(net::NormalizeJoinCode("K7Q2M"));
  CHECK_FALSE(net::NormalizeJoinCode("K7Q2M9X"));
  CHECK_FALSE(net::NormalizeJoinCode("K7Q2MU")); // no U in Crockford's base32
  CHECK_FALSE(net::NormalizeJoinCode(""));
  CHECK(net::DisplayJoinCode("K7Q2M9") == "K7Q-2M9");
  // One a friend sent, copied: the clipboard holds a code and nothing else.
  CHECK(net::CopiedJoinCode("K7Q-2M9") == "K7Q-2M9");
  CHECK(net::CopiedJoinCode(" k7q-2m9\r\n") == "K7Q-2M9");
  CHECK(net::CopiedJoinCode("O7Q-2ML") == "07Q-2M1");
  for (const auto *other :
       {"", " ", "come: K7Q-2M9", "K7Q-2M9 !", "NOTHERE", "K7Q2M9", "555-010-7788", "AK7Q-2M9",
        "K7Q-2M94", "K7Q 2M9", "K7-Q2M9", "K7Q-2U9", "-------"})
    CHECK_MESSAGE(net::CopiedJoinCode(other) == "", other);
}

TEST_CASE("SHA-256, and what an open relay's proof of work costs here") {
  const auto hex = [](const net::Sha256Digest &digest) {
    std::string out;
    for (const auto byte : digest)
      out += std::format("{:02x}", byte);
    return out;
  };
  const auto of = [&](std::string_view text) {
    return hex(
        net::Sha256(std::span(reinterpret_cast<const std::uint8_t *>(text.data()), text.size())));
  };
  // FIPS 180-2's examples: one block, two blocks (the padding spills over).
  CHECK(of("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
  CHECK(of("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  CHECK(of("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") ==
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
  CHECK(net::LeadingZeroBits(net::Sha256Digest{0, 0, 0x1F}) == 19);

  // The relay's default difficulty (17 bits, relay.DefaultConfig), solved as
  // RelayLink does: the mean of a few, for the record.
  const sim::RealTime real; // what this machine takes
  const auto start = std::chrono::steady_clock::now();
  constexpr int kProofs = 4;
  for (int proof = 0; proof < kProofs; ++proof) {
    std::uint8_t message[40] = {static_cast<std::uint8_t>(proof)};
    for (std::uint64_t nonce = 0;; ++nonce) {
      for (int j = 0; j < 8; ++j)
        message[32 + j] = static_cast<std::uint8_t>(nonce >> (56 - 8 * j));
      if (net::LeadingZeroBits(net::Sha256(message)) >= 17)
        break;
    }
  }
  const auto took =
      std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start);
  MESSAGE("17-bit proof of work: " << took.count() / kProofs << " ms on average");
}

TEST_CASE("relay addresses and host tokens") {
  std::string name;
  std::uint16_t port{};
  CHECK(net::ParseRelayAddress("relay.example.org", name, port));
  CHECK(name == "relay.example.org");
  CHECK(port == net::kDefaultRelayPort);
  CHECK(net::ParseRelayAddress("10.0.0.1:4000", name, port));
  CHECK(name == "10.0.0.1");
  CHECK(port == 4000);
  CHECK_FALSE(net::ParseRelayAddress(":4000", name, port));
  CHECK_FALSE(net::ParseRelayAddress("x:0", name, port));
  CHECK_FALSE(net::ParseRelayAddress("x:port", name, port));

  const auto token =
      net::ParseRelayToken("00112233445566778899aabbccddeeff00112233445566778899AABBCCDDEEFF");
  REQUIRE(token);
  CHECK((*token)[1] == 0x11);
  CHECK((*token)[31] == 0xFF);
  CHECK_FALSE(net::ParseRelayToken("0011"));
  CHECK_FALSE(
      net::ParseRelayToken("zz112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"));
}

TEST_CASE("joining again: where the session was, then elsewhere, in turn") {
  net::RelayOptions configured{.address = "relay.example", .port = 1000, .code = "K7Q2M9"};
  configured.more = {"other.example:2000"};
  const net::HostId host{7};
  const net::RelaySecret secret{3};
  net::Rejoin rejoin;
  // Never in the session: as configured.
  CHECK(rejoin.Next(configured, host).code == "K7Q2M9");
  CHECK_FALSE(rejoin.Ended(net::kRelayNoSession));

  rejoin.Joined(secret, "192.0.2.1:3000");
  const auto asks = [&](const std::string &address, bool byId) {
    const auto next = rejoin.Next(configured, host);
    CHECK(next.address == address);
    CHECK(next.more.empty());
    CHECK(next.code.empty());
    CHECK(next.secret.has_value() == !byId);
    CHECK(next.hostId.has_value() == byId);
    // By its ID, it still says which session it was in.
    CHECK(next.was == (byId ? std::optional(secret) : std::nullopt));
  };
  // Unanswered for another reason (the host not there yet): stays there.
  for (int i = 0; i < 5; ++i) {
    asks("192.0.2.1", false);
    CHECK_FALSE(rejoin.Ended("lost the relay"));
  }
  // The relay has the session, the host does not answer in it: every other
  // try asks for its new one by its ID, and "not online" is not the end.
  {
    auto moved = rejoin;
    for (int i = 0; i < 4; ++i) {
      const auto next = moved.Next(configured, host);
      CHECK(next.hostId.has_value() == (i % 2 == 1));
      // (By its ID: the relay that held the session, then the configured.)
      CHECK(next.address == (i == 3 ? "relay.example" : "192.0.2.1"));
      CHECK(next.was.has_value() == (i % 2 == 1));
      CHECK_FALSE(moved.Ended(i % 2 == 1 ? "the host is not online" : "could not reach the host"));
    }
    // Gone without a word: by its ID first (the ten seconds of a try in the
    // old session saved).
    auto lost = rejoin;
    CHECK_FALSE(lost.Ended("the host is gone"));
    CHECK(lost.Next(configured, host).hostId.has_value());
    // (With no ID known, where it was.)
    CHECK(moved.Next(configured, std::nullopt).address == "192.0.2.1");
    moved.Next(configured, std::nullopt);
    CHECK(moved.Ended(net::kRelayNoSession));
  }
  for (int i = 0; i < net::Rejoin::kSilentTries; ++i) {
    asks("192.0.2.1", false);
    CHECK_FALSE(rejoin.Ended(net::kRelaySilent));
  }
  for (const auto *relay : {"relay.example", "other.example", "relay.example"}) {
    asks(relay, false);
    CHECK_FALSE(rejoin.Ended(net::kRelayNoSession)); // it does not hold it: another may
    asks(relay, true);
    CHECK_FALSE(rejoin.Ended(net::kRelayNoSession));
    asks("192.0.2.1", false);
    CHECK_FALSE(rejoin.Ended(net::kRelaySilent));
  }
  // The one that held it is back and has it no more: dead.
  asks("other.example", false);
  CHECK_FALSE(rejoin.Ended(net::kRelaySilent));
  asks("other.example", true);
  CHECK_FALSE(rejoin.Ended(net::kRelaySilent));
  asks("192.0.2.1", false);
  CHECK(rejoin.Ended(net::kRelayNoSession));
  CHECK_FALSE(rejoin.Known());
  // In the session again: at its new place.
  rejoin.Joined(secret, "192.0.2.2:3000");
  asks("192.0.2.2", false);
}

TEST_CASE("a host's session is noted while it lasts, for a game that crashes") {
  const auto path = std::filesystem::temp_directory_path() /
                    ("tandem-session-" + std::to_string(::getpid()) + ".key");
  const net::RelaySecret first{1, 2}, second{3};
  const auto now = std::filesystem::file_time_type::clock::now;
  net::SessionNote note(path);
  CHECK_FALSE(note.Left());
  CHECK(note.Keep(first, 1'000));
  // The game crashed: the next one finds it, for a while.
  CHECK(net::SessionNote(path).Left() == first);
  CHECK_FALSE(net::SessionNote(path).Left(now() + net::SessionNote::kGoodFor + 1min));
  // Its address changed: another session at once.
  CHECK(note.Keep(second, 2'000));
  CHECK(net::SessionNote(path).Left() == second);
  // Written again now and then only.
  std::filesystem::remove(path);
  CHECK(note.Keep(second, 3'000));
  CHECK_FALSE(note.Left());
  CHECK(note.Keep(second, 3'000 + net::SessionNote::kEveryUs));
  CHECK(note.Left() == second);
  // Ended with a word: no guest of it is let in the next.
  note.Over();
  CHECK_FALSE(net::SessionNote(path).Left());
  // Not a secret, or nowhere to note it.
  CHECK(files::WriteWhole(path, "hello\n"));
  CHECK_FALSE(note.Left());
  note.Over();
  CHECK(net::SessionNote().Keep(first, 1));
  CHECK_FALSE(net::SessionNote().Left());
  CHECK_FALSE(net::SessionNote(path / "no" / "way").Keep(first, 1));
}

TEST_CASE("a relay that does not answer leaves direct guests be") {
  const auto port = NextPort();
  const auto deadRelay = NextPort(); // nobody listens there
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast,
                             net::RelayOptions{.address = "127.0.0.1", .port = deadRelay});
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(AllJoined({host.get(), guest.get()}));
  CHECK_FALSE(guest->ThroughRelay());

  std::optional<net::RelayStatus> relay;
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
    relay = host->Relay();
    return relay && relay->state == net::RelayStatus::State::Failed;
  });
  REQUIRE(relay);
  CHECK(relay->state == net::RelayStatus::State::Failed);
  CHECK(relay->error == "the relay did not answer");
  CHECK(relay->code.empty());
  CHECK(host->Players().size() == 2);
}

TEST_CASE("a host whose relay's name was not found hosts on, the relay failed in words") {
  // The plugin looks the relay's name up off its net thread: one not found
  // never stopped the host (a LAN with no name servers, tandem.ini's
  // default relay; 2026-12-14).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast,
                             net::RelayOptions{.address = "relay.example.invalid",
                                               .failed = "unknown relay relay.example.invalid"});
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kFast);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(AllJoined({host.get(), guest.get()}));
  const auto relay = host->Relay();
  REQUIRE(relay);
  CHECK(relay->state == net::RelayStatus::State::Failed);
  CHECK(relay->error == "unknown relay relay.example.invalid");
  CHECK(relay->code.empty());
}

TEST_CASE("a guest whose relay does not answer is told so") {
  std::string error;
  auto guest = Endpoint::Join({"guest"},
                              JoinTarget{.relay = net::RelayOptions{.address = "127.0.0.1",
                                                                    .port = NextPort(),
                                                                    .code = "K7Q-2M9"}},
                              error, kFast);
  REQUIRE_MESSAGE(guest, error);
  const auto reason = EndOf(*guest, 3s);
  REQUIRE(reason);
  CHECK(*reason == "the relay did not answer");

  // Not a code: refused before anything is sent.
  CHECK_FALSE(Endpoint::Join(
      {"guest"},
      JoinTarget{.relay =
                     net::RelayOptions{.address = "127.0.0.1", .port = NextPort(), .code = "nope"}},
      error, kFast));
  CHECK(error == "not a join code: nope");
}

TEST_CASE("a registered host whose relay refuses it leaves Ready: registered anew") {
  // Our public address changed mid-session (a NAT that mapped us anew): the
  // relay keeps the session for the old address, and answers our probes
  // with ErrSessionTaken (5). Not a relay that hears us (2026-12-15: it was
  // Ready for the 2 min the old session took to idle out).
  const auto port = NextPort(); // before the relay's: its port + 1 is checked
  FakeRelay relay(NextPort());
  REQUIRE(relay.Bound());
  auto options = relay.Options();
  options.times = kFastRelay;
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast, options);
  REQUIRE_MESSAGE(host, error);
  const auto state = [&] {
    const auto status = host->Relay();
    return status ? status->state : net::RelayStatus::State::Failed;
  };
  const auto until = [&](const std::function<bool()> &done, std::chrono::milliseconds limit) {
    return Pump(
        {host.get()},
        [&](std::size_t, const auto &) {
          relay.Serve();
          return done();
        },
        limit);
  };
  REQUIRE(until([&] { return state() == net::RelayStatus::State::Ready; }, 3s));
  REQUIRE(relay.secrets.size() == 1);
  relay.refused = relay.secrets[0];
  relay.refuse = 5;
  // Its next probe (idleProbeMs: no relayed guest) is refused: out of Ready,
  // in words.
  std::string said;
  REQUIRE(until(
      [&] {
        const auto status = host->Relay();
        if (status && status->state != net::RelayStatus::State::Ready)
          said = status->error;
        return !said.empty();
      },
      4s));
  CHECK(said.find("address changed") != std::string::npos);
  // Registered again at once under another secret (a session of its own),
  // which the relay takes.
  REQUIRE(until([&] { return state() == net::RelayStatus::State::Ready; }, 3s));
  REQUIRE(relay.secrets.size() == 2);
  CHECK(relay.secrets[1] != relay.secrets[0]);
  CHECK(host->Relay()->error.empty());
}

TEST_CASE("a guest's secret goes on where its relay sends it, twice at most, not where a stranger "
          "does") {
  std::vector<std::unique_ptr<FakeRelay>> relays; // the configured one, three more, a stranger
  for (int i = 0; i < 5; ++i) {
    relays.push_back(std::make_unique<FakeRelay>(NextPort()));
    REQUIRE(relays.back()->Bound());
  }
  auto &configured = *relays[0], &stranger = *relays[4];
  auto options = configured.Options();
  options.hostId = net::HostId{7};
  options.was = net::RelaySecret{3, 1, 4};
  std::string error, ended;
  auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = options}, error);
  REQUIRE_MESSAGE(guest, error);
  const auto until = [&](const std::function<bool()> &done, std::chrono::milliseconds limit) {
    return Pump(
        {guest.get()},
        [&](std::size_t, const std::vector<SessionEvent> &events) {
          for (const auto &event : events)
            if (const auto *e = std::get_if<events::Ended>(&event))
              ended = e->reason;
          for (auto &relay : relays)
            relay->Serve();
          return done();
        },
        limit);
  };
  REQUIRE(until([&] { return !configured.asked.empty(); }, 3s));
  CHECK(configured.asked[0] == *options.was);
  // A stranger that knows where the guest listens: not followed.
  stranger.Redirect(configured.asker, stranger.Options().port);
  CHECK_FALSE(until([&] { return !stranger.asked.empty(); }, 700ms));
  // Its relay sends it on, to one that does, to one that does.
  for (std::size_t i = 0; i < 3; ++i)
    relays[i]->sendOn = relays[i + 1]->Options().port;
  CHECK(until([&] { return !ended.empty(); }, 5s));
  CHECK(ended.find("sent us on twice") != std::string::npos);
  REQUIRE_FALSE(relays[1]->asked.empty());
  REQUIRE_FALSE(relays[2]->asked.empty());
  CHECK(relays[2]->asked[0] == *options.was);
  CHECK(relays[3]->asked.empty());
  CHECK(stranger.asked.empty());
}

TEST_SUITE("relay") {
  TEST_CASE("a guest joins by code through the relay; both see each other's V") {
    NEEDS_RELAY(relay);
    std::string error;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, relay);
    REQUIRE_MESSAGE(host, error);
    const auto code = CodeOf(*host);
    REQUIRE(code.size() == net::kJoinCodeSize);
    CHECK(host->Relay()->codeSecondsLeft > 0);

    // Asked first, as the co-op menu does before a save loads: this one is
    // a session's, one nobody has is not, a relay that is not there says
    // nothing. Asking joins nothing.
    const auto at = relay->address + ":" + std::to_string(relay->port);
    CHECK(net::CheckCode({at}, net::DisplayJoinCode(code), 3000) == net::CodeState::Found);
    CHECK(net::CheckCode({at}, "ZZZ-ZZ0", 3000) == net::CodeState::None);
    CHECK(net::CheckCode({at}, "not one", 3000) == net::CodeState::None);
    CHECK(net::CheckCode({}, code, 3000) == net::CodeState::Unknown);
    std::string why;
    CHECK(net::CheckCode({"127.0.0.1:9"}, code, 300, &why) == net::CodeState::Unknown);
    CHECK(why == "no answer");
    CHECK(net::CheckCode({"127.0.0.1:9", at}, code, 3000) == net::CodeState::Found);
    CHECK(host->Players().size() == 1);

    // As a player would type it: lower case, with the dash.
    auto typed = net::DisplayJoinCode(code);
    std::ranges::transform(typed, typed.begin(), [](char c) { return std::tolower(c); });
    auto byCode = *relay;
    byCode.code = typed;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    CHECK(guest->ThroughRelay());
    CHECK(guest->RelaySessionSecret());
    CHECK(host->Players().size() == 2);

    guest->SendLocalState(proto::PlayerState{.position = {1.f, 2.f, 3.f}});
    host->SendLocalState(proto::PlayerState{.position = {7.f, 8.f, 9.f}});
    std::optional<proto::PlayerState> atHost, atGuest;
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
      for (const auto &event : events)
        if (const auto *remote = std::get_if<events::RemoteState>(&event))
          (i == 0 ? atHost : atGuest) = remote->state;
      return atHost && atGuest;
    }));
    CHECK(atHost->player == 2);
    CHECK(atHost->position == proto::Vec3{1.f, 2.f, 3.f});
    CHECK(atGuest->position == proto::Vec3{7.f, 8.f, 9.f});

    // The session's end reaches a relayed guest too.
    host->Leave("closing");
    const auto reason = EndOf(*guest, 3s);
    REQUIRE(reason);
    CHECK(*reason == "closing");
  }

  TEST_CASE("a wrong join code ends the join with the relay's reason") {
    NEEDS_RELAY(relay);
    std::string error;
    auto wrong = *relay;
    wrong.code = "ZZZ-ZZZ";
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = wrong}, error, kFast);
    REQUIRE_MESSAGE(guest, error);
    const auto reason = EndOf(*guest, 3s);
    REQUIRE(reason);
    CHECK(*reason == "no session has this join code (wrong, or expired)");
  }

  TEST_CASE("wrong codes keep the relay busy: a right one still leads to its session") {
    const char *pressed = std::getenv("TANDEM_RELAY_PRESSED");
    net::RelayOptions relay;
    if (!pressed || !net::ParseRelayAddress(pressed, relay.address, relay.port)) {
      MESSAGE("TANDEM_RELAY_PRESSED unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    std::string error;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, relay);
    REQUIRE_MESSAGE(host, error);
    const auto code = CodeOf(*host);
    REQUIRE(code.size() == net::kJoinCodeSize);

    // The minute's one free wrong code; from then on the relay wants a proof
    // of work with each: the co-op menu's question brings it, and the join.
    CHECK(net::CheckCode({pressed}, "ZZZ-ZZ0", 3000) == net::CodeState::None);
    CHECK(net::CheckCode({pressed}, code, 10000) == net::CodeState::Found);
    auto byCode = relay;
    byCode.code = code;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    CHECK(guest->ThroughRelay());
  }

  TEST_CASE("a guest that cannot reach the host directly goes through the relay") {
    NEEDS_RELAY(relay);
    std::string error;
    auto host = Endpoint::Host({"host"}, NextPort(), error, kFast, relay);
    REQUIRE_MESSAGE(host, error);
    auto byCode = *relay;
    byCode.code = CodeOf(*host);
    REQUIRE_FALSE(byCode.code.empty());

    // The address answers nothing, as a host behind NAT would.
    const auto start = std::chrono::steady_clock::now();
    auto guest = Endpoint::Join(
        {"guest"}, JoinTarget{.address = "127.0.0.1", .port = NextPort(), .relay = byCode}, error,
        kFast);
    REQUIRE_MESSAGE(guest, error);
    bool ended = false;
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
      if (i == 1)
        for (const auto &event : events)
          ended |= std::holds_alternative<events::Ended>(event);
      return guest->IsJoined() || ended;
    }));
    CHECK_FALSE(ended);
    CHECK(guest->ThroughRelay());
    const auto took = std::chrono::duration<double>(std::chrono::steady_clock::now() - start);
    MESSAGE("in the session through the relay after " << took.count() << " s");
    CHECK(took < test::Patience(2s));
  }

  TEST_CASE("direct and relayed guests share a session; the secret joins again") {
    NEEDS_RELAY(relay);
    std::string error;
    const auto port = NextPort();
    auto host = Endpoint::Host({"host"}, port, error, {}, relay);
    REQUIRE_MESSAGE(host, error);
    auto byCode = *relay;
    byCode.code = CodeOf(*host);

    auto direct = Endpoint::Join({"direct"}, "127.0.0.1", port, error);
    REQUIRE_MESSAGE(direct, error);
    auto relayed = Endpoint::Join({"relayed"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(relayed, error);
    REQUIRE(AllJoined({host.get(), direct.get(), relayed.get()}));
    REQUIRE(Pump({host.get(), direct.get(), relayed.get()}, [&](std::size_t, const auto &) {
      return direct->Players().size() == 3 && relayed->Players().size() == 3;
    }));
    CHECK_FALSE(direct->ThroughRelay());
    CHECK(relayed->ThroughRelay());

    // A relayed guest's states reach the direct one through the host.
    relayed->SendLocalState(proto::PlayerState{.position = {4.f, 5.f, 6.f}});
    std::optional<proto::PlayerState> seen;
    REQUIRE(Pump({host.get(), direct.get(), relayed.get()}, [&](std::size_t i, const auto &events) {
      for (const auto &event : events)
        if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 1)
          seen = remote->state;
      return seen.has_value();
    }));
    CHECK(seen->player == relayed->You());

    // Back with the session's secret alone (the code may have expired).
    const auto secret = relayed->RelaySessionSecret();
    REQUIRE(secret);
    relayed->Leave();
    relayed.reset();
    auto bySecret = *relay;
    bySecret.secret = secret;
    auto again = Endpoint::Join({"again"}, JoinTarget{.relay = bySecret}, error);
    REQUIRE_MESSAGE(again, error);
    REQUIRE(AllJoined({host.get(), direct.get(), again.get()}));
    CHECK(again->ThroughRelay());
  }

  TEST_CASE("a recent host by its ID: online, joined with no code; invite only: not by it") {
    NEEDS_RELAY(relay);
    std::string error;
    net::HostKey key{0x42, 0x17};
    key[2] = static_cast<std::uint8_t>(NextPort()); // a key of this run's
    const auto id = net::HostIdOf(key);
    CHECK(net::ParseHostId(net::HostIdText(id)) == id);
    auto bound = *relay;
    bound.hostKey = key;
    bound.hostOpen = true;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, bound);
    REQUIRE_MESSAGE(host, error);
    host->SetHostCard({.id = id});
    REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) {
      const auto status = host->Relay();
      return status && status->hostBound == net::HostPresence::Joinable;
    }));
    // The Join list's question: this host joinable, an ID nobody has offline.
    const auto states = net::QueryHosts(relay->address, relay->port, {id, net::HostId{1}}, 3000);
    REQUIRE(states.size() == 2);
    CHECK(states[0] == net::HostPresence::Joinable);
    CHECK(states[1] == net::HostPresence::Offline);
    // One click: by the ID, no code; the welcome tells the guest the ID.
    auto byId = *relay;
    byId.hostId = id;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byId}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    REQUIRE(Pump({host.get(), guest.get()},
                 [&](std::size_t, const auto &) { return guest->HostCardHeard().has_value(); }));
    CHECK(guest->HostCardHeard()->id == id);
    host->Leave("closing");
    CHECK(EndOf(*guest, 3s));

    // Invite only: online, and a join by the ID is refused in words.
    net::HostKey other = key;
    other[3] = 1;
    auto invite = *relay;
    invite.hostKey = other;
    invite.hostOpen = false;
    auto closed = Endpoint::Host({"host"}, NextPort(), error, {}, invite);
    REQUIRE_MESSAGE(closed, error);
    REQUIRE(Pump({closed.get()}, [&](std::size_t, const auto &) {
      const auto status = closed->Relay();
      return status && status->hostBound == net::HostPresence::Online;
    }));
    CHECK(net::QueryHosts(relay->address, relay->port, {net::HostIdOf(other)}, 3000)[0] ==
          net::HostPresence::Online);
    auto refused = *relay;
    refused.hostId = net::HostIdOf(other);
    auto stranger = Endpoint::Join({"guest"}, JoinTarget{.relay = refused}, error, kFast);
    REQUIRE_MESSAGE(stranger, error);
    const auto reason = EndOf(*stranger, 3s);
    REQUIRE(reason);
    CHECK(*reason == "the host is not open to a join by its ID (invite only, or full)");
  }

  TEST_CASE("a fleet of relays: a host ID lives on its owner, its session where it is") {
    const auto fleet = TestFleet();
    if (!fleet) {
      MESSAGE("TANDEM_RELAY_FLEET unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    std::string error;
    // Keys whose IDs each replica owns: one of them is not the session's.
    for (std::uint8_t k = 0; k < 4; ++k) {
      auto bound = fleet->front;
      bound.hostKey = net::HostKey{0x51, k, static_cast<std::uint8_t>(NextPort())};
      bound.hostOpen = true;
      auto host = Endpoint::Host({"host"}, NextPort(), error, {}, bound);
      REQUIRE_MESSAGE(host, error);
      REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) {
        const auto status = host->Relay();
        return status && status->hostBound == net::HostPresence::Joinable;
      }));
      const auto id = net::HostIdOf(*bound.hostKey);
      CHECK(net::QueryHosts(fleet->front.address, fleet->front.port, {id}, 3000)[0] ==
            net::HostPresence::Joinable);
      auto byId = fleet->front;
      byId.hostId = id;
      auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byId}, error);
      REQUIRE_MESSAGE(guest, error);
      REQUIRE(AllJoined({host.get(), guest.get()}));
      CHECK(guest->Relay()->at == host->Relay()->at);
    }
  }

  TEST_CASE("a fleet of relays: the entrance and a replica send players on to the owner") {
    const auto fleet = TestFleet();
    if (!fleet) {
      MESSAGE("TANDEM_RELAY_FLEET unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    std::string error;
    // A host at the entrance is sent to a replica, which owns its session.
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, fleet->front);
    REQUIRE_MESSAGE(host, error);
    const auto code = CodeOf(*host);
    REQUIRE(code.size() == net::kJoinCodeSize);
    const auto owner = host->Relay()->at;
    const int ownerIndex = owner == AddressOf(fleet->replicas[0]) ? 0 : 1;
    REQUIRE(owner == AddressOf(fleet->replicas[ownerIndex]));

    // A guest asking the other replica is sent to the owner, once.
    auto byCode = fleet->replicas[1 - ownerIndex];
    byCode.code = code;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    CHECK(guest->Relay()->at == owner);

    // And one at the entrance too.
    auto atFront = fleet->front;
    atFront.code = code;
    auto third = Endpoint::Join({"third"}, JoinTarget{.relay = atFront}, error);
    REQUIRE_MESSAGE(third, error);
    REQUIRE(AllJoined({host.get(), guest.get(), third.get()}));
    CHECK(third->Relay()->at == owner);
  }

  TEST_CASE("a relay that restarts within the hold: the session goes on, the code too") {
    const char *binary = std::getenv("TANDEM_RELAY_BIN");
    if (!binary) {
      MESSAGE("TANDEM_RELAY_BIN unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    RelayProcess relay(binary, NextPort());
    REQUIRE(relay.Start());
    std::this_thread::sleep_for(300ms);
    std::string error;
    // All through the relay (a direct path would carry them over the gap).
    // The session's timeout 1 s (kFast), the link's hold 8 s (kFastRelay):
    // the game's are 5 s and 20 s.
    auto options = relay.Options();
    options.direct = false;
    options.times = kFastRelay;
    auto host = Endpoint::Host({"host"}, NextPort(), error, kFast, options);
    REQUIRE_MESSAGE(host, error);
    auto byCode = options;
    byCode.code = CodeOf(*host, 10s);
    REQUIRE_FALSE(byCode.code.empty());
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error, kFast);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    const auto you = guest->You();

    // Down for longer than the session's timeout (2.5 times it), as a pod
    // being replaced: nobody leaves. A fixed window, never stretched (the
    // hold must outlast it).
    relay.Kill();
    bool ended = false, left = false;
    const auto watch = [&](std::size_t i, const std::vector<SessionEvent> &events) {
      for (const auto &event : events) {
        ended |= std::holds_alternative<events::Ended>(event);
        left |= i == 0 && std::holds_alternative<events::PlayerLeft>(event);
      }
      return ended || left;
    };
    Pump({host.get(), guest.get()}, watch, 2500ms, false);
    REQUIRE_FALSE(ended);
    REQUIRE_FALSE(left);
    CHECK(host->Relay()->state == net::RelayStatus::State::Connecting);

    REQUIRE(relay.Start());
    // The host's code is back on the relay, and play goes on.
    std::optional<proto::PlayerState> seen;
    REQUIRE(Pump(
        {host.get(), guest.get()},
        [&](std::size_t i, const auto &events) {
          watch(i, events);
          guest->SendLocalState(proto::PlayerState{.position = {3.f, 2.f, 1.f}});
          for (const auto &event : events)
            if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 0)
              seen = remote->state;
          return seen.has_value() || ended || left;
        },
        10s));
    CHECK_FALSE(ended);
    CHECK_FALSE(left);
    REQUIRE(seen);
    CHECK(seen->player == you);
    CHECK(guest->You() == you);
    CHECK(host->Relay()->state == net::RelayStatus::State::Ready);

    // The code players were given still leads into the session.
    auto late = byCode;
    auto third = Endpoint::Join({"late"}, JoinTarget{.relay = late}, error, kFast);
    REQUIRE_MESSAGE(third, error);
    REQUIRE(AllJoined({host.get(), guest.get(), third.get()}));
    CHECK(host->Relay()->code == byCode.code);
  }

  TEST_CASE("a guest whose public address changes stays in the session") {
    NEEDS_RELAY(relay);
    // The game's own timing: heard again within its 5 s.
    std::string error;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, relay);
    REQUIRE_MESSAGE(host, error);
    Router router(NextPort(), *relay);
    REQUIRE(router.Bound());
    auto byCode = router.Options();
    byCode.code = CodeOf(*host);
    REQUIRE_FALSE(byCode.code.empty());
    byCode.direct = false; // (through the router alone)
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);

    std::vector<std::string> ends; // the guest's session, or its place at the host
    float heard = 0.f;             // the last x the host had of the guest's V
    float said = 0.f;
    const auto play = [&](const std::function<bool()> &done, std::chrono::milliseconds limit) {
      return Pump(
          {host.get(), guest.get()},
          [&](std::size_t i, const std::vector<SessionEvent> &events) {
            router.Serve();
            if (i == 1 && guest->IsJoined())
              guest->SendLocalState(proto::PlayerState{.position = {said += 1.f, 0.f, 0.f}});
            for (const auto &event : events) {
              if (const auto *e = std::get_if<events::Ended>(&event))
                ends.push_back("ended: " + e->reason);
              else if (std::holds_alternative<events::PlayerLeft>(event) ||
                       std::holds_alternative<events::PlayerAway>(event))
                ends.push_back("not in the session");
              else if (const auto *remote = std::get_if<events::RemoteState>(&event);
                       remote && i == 0)
                heard = remote->state.position.x;
            }
            return done();
          },
          limit);
    };
    REQUIRE(play([&] { return heard > 0.f; }, 5s));
    const auto you = guest->You();
    for (int move = 0; move < 2; ++move) {
      router.Move();
      const auto from = said;
      CHECK(play([&] { return heard > from; }, 4s));
      // Past the time a lost one is dropped.
      play([&] { return !ends.empty(); }, 7s);
      CHECK(ends.empty());
      CHECK(guest->You() == you);
      CHECK(host->Players().size() == 2);
    }
  }

  TEST_CASE("an invite-only host whose game crashed and starts again: its guest is back") {
    const char *binary = std::getenv("TANDEM_RELAY_BIN");
    if (!binary) {
      MESSAGE("TANDEM_RELAY_BIN unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    RelayProcess process(binary, NextPort());
    REQUIRE(process.Start());
    std::this_thread::sleep_for(300ms);
    std::string error;
    auto hosting = process.Options();
    hosting.hostKey = net::HostKey{0x53, static_cast<std::uint8_t>(NextPort()), 9};
    hosting.direct = false;
    const auto bound = [&](Endpoint &host) {
      return Pump(
          {&host},
          [&](std::size_t, const auto &) {
            const auto status = host.Relay();
            return status && !status->code.empty() &&
                   status->hostBound == net::HostPresence::Online;
          },
          5s);
    };
    auto first = Endpoint::Host({"host"}, NextPort(), error, {}, hosting);
    REQUIRE_MESSAGE(first, error);
    REQUIRE(bound(*first));
    const auto was = first->RelaySessionSecret();
    REQUIRE(was);
    first.reset();
    const auto asks = [&](net::RelayOptions by) {
      by.hostId = net::HostIdOf(*hosting.hostKey);
      by.direct = false;
      return by;
    };
    // The next game says which session it goes on from, or nothing.
    for (const bool said : {true, false}) {
      CAPTURE(said);
      auto next = hosting;
      if (said)
        next.was = was;
      auto host = Endpoint::Host({"host"}, NextPort(), error, {}, next);
      REQUIRE_MESSAGE(host, error);
      REQUIRE(bound(*host));
      auto by = asks(process.Options());
      by.was = was;
      auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = by}, error);
      REQUIRE_MESSAGE(guest, error);
      std::string ended;
      Pump(
          {host.get(), guest.get()},
          [&](std::size_t i, const std::vector<SessionEvent> &events) {
            for (const auto &event : events)
              if (const auto *e = std::get_if<events::Ended>(&event); e && i == 1)
                ended = e->reason;
            return guest->IsJoined() || !ended.empty();
          },
          10s);
      CHECK(guest->IsJoined() == said);
      CHECK((ended.find(net::kRelayHostNotOpen) != std::string::npos) == !said);
    }
  }

  TEST_CASE("a host whose public address changes: its guest is back by the host's ID") {
    // Open to a join by its ID, or invite only (the guest's secret says it was
    // in the session); the line up all along, or down longer than the host
    // waits for its relay (a router that starts again).
    bool open = true, cut = false;
    SUBCASE("open") {}
    SUBCASE("invite only") { open = false; }
    SUBCASE("invite only, after a cut") {
      open = false;
      cut = true;
    }
    // (Not the fleet's: another replica would hand out the router's address.)
    const char *binary = std::getenv("TANDEM_RELAY_BIN");
    if (!binary) {
      MESSAGE("TANDEM_RELAY_BIN unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    RelayProcess process(binary, NextPort());
    REQUIRE(process.Start());
    std::this_thread::sleep_for(300ms);
    const auto relay = process.Options();
    std::string error;
    Router router(NextPort(), relay);
    REQUIRE(router.Bound());
    auto hosting = router.Options();
    hosting.hostKey = net::HostKey{0x52, static_cast<std::uint8_t>(NextPort()), 9};
    hosting.hostOpen = open;
    hosting.direct = false;
    if (cut)
      hosting.times.holdMs = 1'000;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, hosting);
    REQUIRE_MESSAGE(host, error);
    std::unique_ptr<Endpoint> guest;
    std::string ended;
    bool down = false;
    const auto play = [&](const std::function<bool()> &done, std::chrono::milliseconds limit) {
      std::vector<Endpoint *> games{host.get()};
      if (guest)
        games.push_back(guest.get());
      return Pump(
          games,
          [&](std::size_t i, const std::vector<SessionEvent> &events) {
            if (!down)
              router.Serve();
            for (const auto &event : events)
              if (const auto *e = std::get_if<events::Ended>(&event); e && i == 1)
                ended = e->reason;
            return done();
          },
          limit);
    };
    std::string code;
    REQUIRE(play(
        [&] {
          const auto status = host->Relay();
          code = status ? status->code : "";
          return !code.empty() && status->hostBound == (open ? net::HostPresence::Joinable
                                                             : net::HostPresence::Online);
        },
        5s));
    auto configured = relay;
    configured.code = code;
    configured.direct = false;
    guest = Endpoint::Join({"guest"}, JoinTarget{.relay = configured}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(play([&] { return guest->IsJoined(); }, 5s));
    net::Rejoin rejoin;
    REQUIRE(guest->RelaySessionSecret());
    rejoin.Joined(*guest->RelaySessionSecret(), guest->Relay()->at);

    if (cut) {
      down = true;
      play([] { return false; }, 9s);
      down = false;
    }
    router.Move();
    const auto moved = std::chrono::steady_clock::now();
    if (ended.empty())
      REQUIRE(play([&] { return !ended.empty(); }, 12s));
    CHECK(ended == "the host is gone");
    // Its tries as the plugin's net thread makes them, a second apart.
    const auto id = net::HostIdOf(*hosting.hostKey);
    bool back = false;
    for (int i = 0; i < 6 && !back; ++i) {
      CHECK_FALSE(rejoin.Ended(ended));
      ended.clear();
      play([] { return false; }, 1s);
      guest = Endpoint::Join({"guest"}, JoinTarget{.relay = rejoin.Next(configured, id)}, error);
      REQUIRE_MESSAGE(guest, error);
      play([&] { return guest->IsJoined() || !ended.empty(); }, 15s);
      back = guest->IsJoined();
    }
    CHECK(back);
    // Who was never in the session is refused by an invite-only host's ID.
    if (!open) {
      auto stranger = relay;
      stranger.hostId = id;
      stranger.was = net::RelaySecret{9};
      ended.clear();
      guest = Endpoint::Join({"stranger"}, JoinTarget{.relay = stranger}, error);
      REQUIRE_MESSAGE(guest, error);
      play([&] { return guest->IsJoined() || !ended.empty(); }, 15s);
      CHECK(ended.find(net::kRelayHostNotOpen) != std::string::npos);
    }
    const std::chrono::duration<double> took = std::chrono::steady_clock::now() - moved;
    MESSAGE("back in the session ", took.count(), " s after the host moved");
    CHECK(took.count() < 30.); // well within the guest's wait (ComeBack: 120 s)
  }

  TEST_CASE("the replica that held the session stays down: a guest finds the host on another") {
    const char *binary = std::getenv("TANDEM_RELAY_BIN");
    if (!binary) {
      MESSAGE("TANDEM_RELAY_BIN unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    RelayProcess first(binary, NextPort()), second(binary, NextPort());
    REQUIRE(first.Start());
    std::this_thread::sleep_for(300ms);
    std::string error;
    auto configured = first.Options();
    configured.more = {AddressOf(second.Options())};
    configured.direct = false;
    configured.times = kFastRelay;
    configured.times.holdMs = 1000;
    auto host = Endpoint::Host({"host"}, NextPort(), error, kFast, configured);
    REQUIRE_MESSAGE(host, error);
    auto byCode = configured;
    byCode.code = CodeOf(*host, 10s);
    REQUIRE_FALSE(byCode.code.empty());
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error, kFast);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    net::Rejoin rejoin;
    REQUIRE(guest->RelaySessionSecret());
    rejoin.Joined(*guest->RelaySessionSecret(), guest->Relay()->at);
    CHECK(guest->Relay()->at == AddressOf(first.Options()));

    // The first goes for good; the other is up. The host moves there with
    // the same session once its hold is over.
    first.Kill();
    REQUIRE(second.Start());
    std::string ended;
    REQUIRE(Pump(
        {host.get(), guest.get()},
        [&](std::size_t i, const std::vector<SessionEvent> &events) {
          for (const auto &event : events)
            if (const auto *e = std::get_if<events::Ended>(&event); e && i == 1)
              ended = e->reason;
          return !ended.empty();
        },
        10s));
    CHECK_FALSE(rejoin.Ended(ended));
    REQUIRE(Pump(
        {host.get()},
        [&](std::size_t, const auto &) {
          return host->Relay()->state == net::RelayStatus::State::Ready &&
                 host->Relay()->at == AddressOf(second.Options());
        },
        10s));

    // The guest's tries, as the plugin's net thread makes them.
    bool back = false;
    for (int i = 0; i < 9 && !back; ++i) {
      guest = Endpoint::Join({"guest"}, JoinTarget{.relay = rejoin.Next(byCode, std::nullopt)},
                             error, kFast);
      REQUIRE_MESSAGE(guest, error);
      ended.clear();
      Pump(
          {host.get(), guest.get()},
          [&](std::size_t at, const std::vector<SessionEvent> &events) {
            for (const auto &event : events)
              if (const auto *e = std::get_if<events::Ended>(&event); e && at == 1)
                ended = e->reason;
            back = guest->IsJoined();
            return back || !ended.empty();
          },
          5s);
      if (!back)
        CHECK_FALSE(rejoin.Ended(ended));
    }
    CHECK(back);
    CHECK(guest->Relay()->at == AddressOf(second.Options()));
  }

  TEST_CASE("through the relay, host and guest find a direct path, and fall back to the relay") {
    NEEDS_RELAY(relay);
    std::string error;
    auto quick = *relay;
    quick.times = {.punchMs = kFastRelay.punchMs, .directSilentMs = kFastRelay.directSilentMs};
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, quick);
    REQUIRE_MESSAGE(host, error);
    auto byCode = quick;
    byCode.code = CodeOf(*host);
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));

    // Introduced by the relay, they punch through (on 127.0.0.1, at once).
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
      return guest->Relay()->direct == 1 && host->Relay()->direct == 1;
    }));

    bool ended = false, left = false;
    // States flow (direct), and keep flowing once the path is gone.
    const auto flows = [&](std::chrono::milliseconds limit) {
      std::optional<proto::PlayerState> seen;
      Pump(
          {host.get(), guest.get()},
          [&](std::size_t i, const std::vector<SessionEvent> &events) {
            guest->SendLocalState(proto::PlayerState{.position = {1.f, 1.f, 1.f}});
            for (const auto &event : events) {
              ended |= std::holds_alternative<events::Ended>(event);
              left |= std::holds_alternative<events::PlayerLeft>(event);
              if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 0)
                seen = remote->state;
            }
            return seen.has_value();
          },
          limit);
      return seen.has_value();
    };
    CHECK(flows(2s));

    // The host turns direct paths off (the settings page): its side stops at
    // once, the guest's goes silent and falls back to the relay, and the
    // session never notices.
    host->SetDirect(false);
    CHECK(host->Relay()->direct == 0);
    REQUIRE(
        Pump({host.get(), guest.get()}, [&](std::size_t, const std::vector<SessionEvent> &events) {
          for (const auto &event : events)
            ended |= std::holds_alternative<events::Ended>(event);
          return guest->Relay()->direct == 0 || ended;
        }));
    CHECK(flows(3s));
    CHECK_FALSE(ended);
    CHECK_FALSE(left);
    CHECK(guest->IsJoined());
  }

  TEST_CASE("a host that does not punch back: the guest stays on the relay, nothing lost") {
    NEEDS_RELAY(relay);
    std::string error;
    auto noDirect = *relay;
    noDirect.direct = false; // as a port that drops every punch
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, noDirect);
    REQUIRE_MESSAGE(host, error);
    auto byCode = *relay;
    byCode.times = {.punchMs = kFastRelay.punchMs, .directSilentMs = kFastRelay.directSilentMs};
    byCode.code = CodeOf(*host);
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));

    // The guest punches for its punch time (1 s here, the game's 3 s),
    // unanswered; the session goes on meanwhile. A fixed window, past it.
    std::optional<proto::PlayerState> seen;
    bool ended = false;
    Pump(
        {host.get(), guest.get()},
        [&](std::size_t i, const std::vector<SessionEvent> &events) {
          guest->SendLocalState(proto::PlayerState{.position = {2.f, 2.f, 2.f}});
          for (const auto &event : events) {
            ended |= std::holds_alternative<events::Ended>(event);
            if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 0)
              seen = remote->state;
          }
          return false;
        },
        1500ms, false);
    CHECK_FALSE(ended);
    REQUIRE(seen);
    CHECK(guest->Relay()->direct == 0);
    CHECK(host->Relay()->direct == 0);
    CHECK(guest->ThroughRelay());
  }

  TEST_CASE("the connection check: what two relay ports saw of us") {
    NEEDS_RELAY(relay);
    std::string error;
    // TANDEM_RELAY's next port is the fleet's other replica: two relay
    // ports answer, and on 127.0.0.1 nothing maps ports.
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, relay);
    REQUIRE_MESSAGE(host, error);
    REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) {
      return host->Relay()->nat != net::NatMapping::Unknown;
    }));
    const auto status = *host->Relay();
    CHECK(status.nat == net::NatMapping::Stable);
    CHECK(net::DirectOutlook(status) == "direct");
    CHECK(status.portKept);
    CHECK(status.publicAddress.starts_with("127.0.0.1:"));
  }

  TEST_CASE("several relays: a host takes the one that answers, a guest asks each in turn") {
    const auto fleet = TestFleet();
    const char *binary = std::getenv("TANDEM_RELAY_BIN");
    if (!fleet || !binary) {
      MESSAGE("TANDEM_RELAY_FLEET or TANDEM_RELAY_BIN unset: skipped");
      return;
    }
    std::string error;
    // The first relay listed answers nothing: the host registers on the next.
    auto options = net::RelayOptions{.address = "127.0.0.1", .port = NextPort()};
    options.more = {AddressOf(fleet->replicas[1])};
    options.times.chooseMs = kFastRelay.chooseMs;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, options);
    REQUIRE_MESSAGE(host, error);
    const auto code = CodeOf(*host, 5s);
    REQUIRE(code.size() == net::kJoinCodeSize);
    CHECK(host->Relay()->at == AddressOf(fleet->replicas[1]));

    // A relay of another network (it does not know the code), then the fleet.
    RelayProcess other(binary, NextPort());
    REQUIRE(other.Start());
    std::this_thread::sleep_for(300ms);
    auto byCode = other.Options();
    byCode.code = code;
    byCode.more = {AddressOf(fleet->replicas[0])};
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}, 8s));
    CHECK(guest->Relay()->at == AddressOf(fleet->replicas[1]));
  }

  TEST_CASE("a kept code: the same next session, another on asking") {
    NEEDS_RELAY(relay);
    std::string error;
    auto keep = *relay;
    keep.keepCode = true;
    keep.codeSalt = 41;
    // A kept code is a token's (TANDEM_RELAY_TOKEN: one of the relay's).
    if (const char *token = std::getenv("TANDEM_RELAY_TOKEN"))
      if (const auto parsed = net::ParseRelayToken(token))
        keep.token = *parsed;
    std::string kept;
    {
      auto host = Endpoint::Host({"host"}, NextPort(), error, {}, keep);
      REQUIRE_MESSAGE(host, error);
      kept = CodeOf(*host);
      REQUIRE(kept.size() == net::kJoinCodeSize);
      CHECK(host->Relay()->codeKept);
      CHECK(host->Relay()->codeSecondsLeft == 0);
    }
    // The host comes back (its old session still on the relay): its code too.
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, keep);
    REQUIRE_MESSAGE(host, error);
    CHECK(CodeOf(*host) == kept);
    auto byCode = *relay;
    byCode.code = kept;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));

    // New code: the next salt, at once, the session untouched.
    host->NewRelayCode();
    std::string next;
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
      next = host->Relay()->code;
      return !next.empty() && next != kept;
    }));
    CHECK(host->Relay()->codeKept);
    CHECK(host->Relay()->codeSalt == 42);
    CHECK(guest->IsJoined());
  }

  TEST_CASE("a kept code with no token: an open host keeps it by its host key") {
    NEEDS_RELAY(relay);
    std::string error;
    auto keep = *relay;
    keep.token = {}; // open: a proof of work
    keep.keepCode = true;
    keep.codeSalt = 7;
    net::HostKey key{0x4B, 0x45};
    key[2] = static_cast<std::uint8_t>(NextPort()); // a key of this run's
    keep.hostKey = key;
    std::string kept;
    {
      auto host = Endpoint::Host({"host"}, NextPort(), error, {}, keep);
      REQUIRE_MESSAGE(host, error);
      kept = CodeOf(*host);
      REQUIRE(kept.size() == net::kJoinCodeSize);
      CHECK(host->Relay()->codeKept);
    }
    // Its next session: the same code.
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, keep);
    REQUIRE_MESSAGE(host, error);
    CHECK(CodeOf(*host) == kept);
    CHECK(host->Relay()->codeKept);
    // Another key: another code.
    auto other = keep;
    other.hostKey = net::HostKey{0x4B, 0x46, key[2]};
    auto stranger = Endpoint::Host({"stranger"}, NextPort(), error, {}, other);
    REQUIRE_MESSAGE(stranger, error);
    CHECK(CodeOf(*stranger) != kept);
  }

  TEST_CASE("the lobby list: a public session is listed, joined by its code; a private one never") {
    NEEDS_RELAY(relay);
    std::string error;
    const auto name = std::format("Ayla{}", NextPort()); // a name of this run's
    const net::RelayListing listing{.expansion = true,
                                    .players = 1,
                                    .max = 4,
                                    .protocol = proto::kProtocolVersion,
                                    .game = {2, 51},
                                    .release = {0, 4, 0},
                                    .name = name};
    auto open = *relay;
    open.listing = listing;
    auto host = Endpoint::Host({"host"}, NextPort(), error, {}, open);
    REQUIRE_MESSAGE(host, error);
    auto quiet = Endpoint::Host({"quiet"}, NextPort(), error, {}, *relay); // private
    REQUIRE_MESSAGE(quiet, error);
    const auto code = CodeOf(*host);
    const auto quietCode = CodeOf(*quiet);
    REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) {
      return host->Relay()->listed == net::ListedState::Listed;
    }));
    CHECK(quiet->Relay()->listed == net::ListedState::Off);
    const auto relayName = relay->address + ":" + std::to_string(relay->port);
    const auto find = [&](const std::string &wanted) -> std::optional<net::ListedSession> {
      std::string why;
      for (const auto &entry : net::ListSessions({relayName}, 3000, &why))
        if (entry.code == wanted)
          return entry;
      return std::nullopt;
    };
    const auto entry = find(code);
    REQUIRE(entry);
    CHECK(entry->listing == listing);
    CHECK(entry->region == relay->address); // no --region-name: the relay's name
    CHECK_FALSE(find(quietCode));

    // Joined by the listed code, the usual way; the host says its players.
    auto byCode = *relay;
    byCode.code = entry->code;
    auto guest = Endpoint::Join({"guest"}, JoinTarget{.relay = byCode}, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(AllJoined({host.get(), guest.get()}));
    auto two = listing;
    two.players = static_cast<std::uint8_t>(host->Players().size());
    CHECK(two.players == 2);
    host->SetRelayListing(two);
    auto askedAt = std::chrono::steady_clock::now() - 1s;
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
      if (std::chrono::steady_clock::now() - askedAt < 200ms)
        return false; // a walk every 200 ms, not every poll
      askedAt = std::chrono::steady_clock::now();
      const auto seen = find(code);
      return seen && seen->listing.players == 2;
    }));
    // Taken off: gone from the list at once.
    host->SetRelayListing(std::nullopt);
    REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
      return host->Relay()->listed == net::ListedState::Off;
    }));
    CHECK_FALSE(find(code));
  }

  TEST_CASE("a fleet of relays: the lobby list walks every replica from the entrance") {
    const auto fleet = TestFleet();
    if (!fleet) {
      MESSAGE("TANDEM_RELAY_FLEET unset: skipped (tests/relay_loopback.sh runs it)");
      return;
    }
    std::string error;
    // Hosts on each replica, public; the walk from the entrance sees them all.
    std::vector<std::unique_ptr<Endpoint>> hosts;
    std::vector<std::string> codes;
    for (int i = 0; i < 4; ++i) {
      auto open = fleet->replicas[i % 2];
      open.listing = net::RelayListing{.expansion = true,
                                       .players = 1,
                                       .max = 4,
                                       .protocol = proto::kProtocolVersion,
                                       .game = {2, 51},
                                       .release = {0, 4, 0},
                                       .name = std::format("Host{}", i)};
      auto host = Endpoint::Host({"host"}, NextPort(), error, {}, open);
      REQUIRE_MESSAGE(host, error);
      codes.push_back(CodeOf(*host));
      REQUIRE(Pump({host.get()}, [&](std::size_t, const auto &) {
        return host->Relay()->listed == net::ListedState::Listed;
      }));
      hosts.push_back(std::move(host));
    }
    const auto front = fleet->front.address + ":" + std::to_string(fleet->front.port);
    std::string why;
    const auto listed = net::ListSessions({front}, 4000, &why);
    INFO(why);
    for (const auto &code : codes)
      CHECK(std::ranges::any_of(listed, [&](const auto &e) { return e.code == code; }));
    // Asked twice (the entrance and a replica of one fleet): each once.
    const auto replica = fleet->replicas[0].address + ":" + std::to_string(fleet->replicas[0].port);
    const auto twice = net::ListSessions({front, replica}, 4000, &why);
    for (const auto &code : codes)
      CHECK(std::ranges::count_if(twice, [&](const auto &e) { return e.code == code; }) == 1);
  }
}

TEST_CASE("an open host's keep secret is the relay's (relay.KeepSecret)") {
  // The Go relay's own value for this key and salt (kept_test.go's helper).
  const net::HostKey key{1, 2, 3};
  const net::KeepSecret want{0x42, 0x21, 0xd9, 0x5a, 0x60, 0xd4, 0x52,
                             0x56, 0xfe, 0xd1, 0xb8, 0x96, 0xbc, 0x8c};
  CHECK(net::KeepSecretOf(key, 7) == want);
  // A guest's seat token, of the same key: its own label, never 0.
  CHECK(net::SeatTokenOf(key) == net::SeatTokenOf(key));
  CHECK(net::SeatTokenOf(key) != 0);
  auto otherKey = key;
  otherKey[15] ^= 1;
  CHECK(net::SeatTokenOf(otherKey) != net::SeatTokenOf(key));
  CHECK(net::KeepSecretOf(key, 8) != want); // another salt, another secret
}
