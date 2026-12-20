// Sessions through the socket shim (seal_shim.hpp): sealed over loopback,
// a pinned key that does not match, a game that does not seal.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"

#include <doctest/doctest.h>

#include <functional>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 4s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline)
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  return finished;
}

bool Joined(Endpoint &host, Endpoint &guest) {
  return Pump({&host, &guest}, [&](std::size_t, const auto &) { return guest.IsJoined(); });
}

net::SealOptions HostSeal(std::uint8_t seed) {
  net::Key32 random{};
  random.fill(seed);
  return {.own = net::KeyPairOf(random)};
}
} // namespace

TEST_CASE("sealed session: both ends sealed, the host's key learnt, states carried") {
  const auto port = NextPort();
  std::string error;
  const auto seal = HostSeal(7);
  auto host = Endpoint::Host({"host"}, port, error, {}, std::nullopt, seal);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join(
      {"guest"}, JoinTarget{.address = "127.0.0.1", .port = port, .seal = net::SealOptions{}},
      error);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Joined(*host, *guest));
  const auto atGuest = guest->SealOf(1);
  REQUIRE(atGuest);
  CHECK(atGuest->state == net::SealState::Sealed);
  CHECK(atGuest->hostStatic == seal.own.pub);
  CHECK(atGuest->address == "127.0.0.1:" + std::to_string(port));
  const auto atHost = host->SealOf(2);
  REQUIRE(atHost);
  CHECK(atHost->state == net::SealState::Sealed);

  guest->SendLocalState(proto::PlayerState{.position = {1.f, 2.f, 3.f}});
  std::optional<proto::PlayerState> heard;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *remote = std::get_if<events::RemoteState>(&event); remote && i == 0)
        heard = remote->state;
    return heard.has_value();
  }));
  CHECK(heard->position == proto::Vec3{1.f, 2.f, 3.f});
}

TEST_CASE("sealed session: a host whose key is not the pinned one ends the join in words") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, {}, std::nullopt, HostSeal(7));
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"},
                              JoinTarget{.address = "127.0.0.1",
                                         .port = port,
                                         .seal = net::SealOptions{.pinned = HostSeal(8).own.pub}},
                              error, Timing{.timeout = 1500ms});
  REQUIRE_MESSAGE(guest, error);
  std::optional<std::string> reason;
  Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *ended = std::get_if<events::Ended>(&event); ended && i == 1)
        reason = ended->reason;
    return reason.has_value();
  });
  REQUIRE(reason);
  CHECK(reason->find(net::kSealKeyChanged) != std::string::npos);
  CHECK(host->Players().size() == 1);
}

TEST_CASE("sealed session: a game that does not seal joins and hosts unsealed") {
  // A sealing guest, a host without the shim (an older build).
  {
    const auto port = NextPort();
    std::string error;
    auto host = Endpoint::Host({"host"}, port, error);
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({"guest"},
                                JoinTarget{.address = "127.0.0.1",
                                           .port = port,
                                           .seal = net::SealOptions{.handshakeMs = 300}},
                                error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(Joined(*host, *guest));
    const auto atGuest = guest->SealOf(1);
    REQUIRE(atGuest);
    CHECK(atGuest->state == net::SealState::Plain);
    CHECK_FALSE(host->SealOf(2));
  }
  // A guest without the shim, a sealing host.
  {
    const auto port = NextPort();
    std::string error;
    auto host = Endpoint::Host({"host"}, port, error, {}, std::nullopt, HostSeal(7));
    REQUIRE_MESSAGE(host, error);
    auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
    REQUIRE_MESSAGE(guest, error);
    REQUIRE(Joined(*host, *guest));
    const auto atHost = host->SealOf(2);
    REQUIRE(atHost);
    CHECK(atHost->state == net::SealState::Plain);
  }
}

TEST_CASE("sealed session: a host by its IPv6 address") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, {}, std::nullopt, HostSeal(7));
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join(
      {"guest"}, JoinTarget{.address = "::1", .port = port, .seal = net::SealOptions{}}, error,
      Timing{.timeout = 1500ms});
  if (!guest) {
    MESSAGE("no IPv6 loopback here: " << error);
    return;
  }
  if (!Joined(*host, *guest)) {
    MESSAGE("no IPv6 loopback here (no answer)");
    return;
  }
  const auto atHost = host->SealOf(2);
  REQUIRE(atHost);
  CHECK(atHost->state == net::SealState::Sealed);
  CHECK(atHost->address.starts_with("[::1]:"));
}
