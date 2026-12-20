// The socket shim under ENet (seal_shim.hpp): two ENet hosts on 127.0.0.1,
// sealed or not, over IPv4 and IPv6 loopback.

#include "enet_util.hpp"
#include "seal_shim.hpp"

#include <doctest/doctest.h>

#include <chrono>
#include <cstring>
#include <functional>
#include <string>
#include <thread>

using namespace tandem;
using namespace tandem::net;

namespace {
struct Enet {
  Enet() { REQUIRE(AcquireEnet()); }
  ~Enet() { ReleaseEnet(); }
};

ENetHost *Loopback(std::size_t peers, ENetAddress &bound) {
  bound = {};
  bound.host = ENET_HOST_TO_NET_32(0x7F000001);
  auto *host = enet_host_create(&bound, peers, 2, 0, 0);
  REQUIRE(host);
  REQUIRE(enet_socket_get_address(host->socket, &bound) == 0);
  bound.host = ENET_HOST_TO_NET_32(0x7F000001);
  return host;
}

// What one side heard: connected, the payloads received.
struct Heard {
  ENetPeer *peer{};
  bool connected{};
  bool disconnected{};
  std::vector<std::string> received;
};

void Service(ENetHost *host, Heard &heard) {
  ENetEvent event;
  while (enet_host_service(host, &event, 0) > 0) {
    if (event.type == ENET_EVENT_TYPE_CONNECT) {
      heard.connected = true;
      heard.peer = event.peer;
    } else if (event.type == ENET_EVENT_TYPE_DISCONNECT) {
      heard.disconnected = true;
    } else if (event.type == ENET_EVENT_TYPE_RECEIVE) {
      heard.received.emplace_back(reinterpret_cast<const char *>(event.packet->data),
                                  event.packet->dataLength);
      enet_packet_destroy(event.packet);
    }
  }
}

// Pumps everything until `done` or `ms` passed.
bool Run(const std::vector<SealShim *> &shims,
         const std::vector<std::pair<ENetHost *, Heard *>> &hosts,
         const std::function<bool()> &done, int ms = 3000) {
  const auto until = std::chrono::steady_clock::now() + std::chrono::milliseconds{ms};
  while (std::chrono::steady_clock::now() < until) {
    for (auto *shim : shims)
      shim->Pump();
    for (const auto &[host, heard] : hosts)
      Service(host, *heard);
    for (auto *shim : shims)
      shim->Pump();
    if (done())
      return true;
    std::this_thread::sleep_for(std::chrono::milliseconds{2});
  }
  return false;
}

void Send(ENetPeer *peer, const std::string &text) {
  enet_peer_send(peer, 0, enet_packet_create(text.data(), text.size(), ENET_PACKET_FLAG_RELIABLE));
}

WireAddress Local(std::uint16_t port, bool v6 = false) {
  const auto address = Resolve(v6 ? "::1" : "127.0.0.1", port);
  REQUIRE(address);
  return *address;
}

SealOptions HostOptions(std::uint8_t seed) {
  Key32 random{};
  random.fill(seed);
  return {.own = KeyPairOf(random)};
}

// A sealed session's two ends, through both shims.
struct Pair {
  Enet enet;
  ENetAddress hostEnet{}, guestEnet{};
  ENetHost *host{};
  ENetHost *guest{};
  std::unique_ptr<SealShim> hostShim, guestShim;
  Heard atHost, atGuest;

  Pair(const SealOptions &hostSide, SealOptions guestSide, bool v6 = false) {
    host = Loopback(4, hostEnet);
    guest = Loopback(1, guestEnet);
    std::string error;
    hostShim = SealShim::Host(0, hostEnet, hostSide, error);
    REQUIRE(hostShim);
    if (v6 && !hostShim->DualStack())
      return;
    guestShim = SealShim::Guest(Local(hostShim->Port(), v6), guestEnet, false, guestSide, error);
    REQUIRE(guestShim);
    const auto target = guestShim->Target();
    REQUIRE(enet_host_connect(guest, &target, 2, 0));
  }
  ~Pair() {
    guestShim.reset();
    hostShim.reset();
    enet_host_destroy(guest);
    enet_host_destroy(host);
  }
  bool Connected() {
    return Run({hostShim.get(), guestShim.get()}, {{host, &atHost}, {guest, &atGuest}},
               [&] { return atHost.connected && atGuest.connected; });
  }
  bool Exchange() {
    Send(atGuest.peer, "hello from the guest");
    Send(atHost.peer, "hello from the host");
    return Run({hostShim.get(), guestShim.get()}, {{host, &atHost}, {guest, &atGuest}},
               [&] { return !atHost.received.empty() && !atGuest.received.empty(); });
  }
};
} // namespace

TEST_CASE("seal shim: a sealed session over IPv4 loopback") {
  const auto hostSide = HostOptions(1);
  Pair pair(hostSide, {});
  REQUIRE(pair.Connected());
  REQUIRE(pair.Exchange());
  CHECK(pair.atHost.received.front() == "hello from the guest");
  CHECK(pair.atGuest.received.front() == "hello from the host");
  CHECK(pair.guestShim->State() == SealState::Sealed);
  CHECK(pair.guestShim->HostStatic() == hostSide.own.pub);
  CHECK(pair.hostShim->StateOf(pair.atHost.peer->address) == SealState::Sealed);
  const auto remote = pair.hostShim->RemoteOf(pair.atHost.peer->address);
  REQUIRE(remote);
  CHECK(TextOf(*remote).starts_with("127.0.0.1:"));
}

TEST_CASE("seal shim: a sealed session over IPv6 loopback") {
  Pair pair(HostOptions(1), {}, true);
  if (!pair.guestShim) {
    MESSAGE("no IPv6 on this system: skipped");
    return;
  }
  REQUIRE(pair.Connected());
  REQUIRE(pair.Exchange());
  CHECK(pair.guestShim->State() == SealState::Sealed);
  const auto remote = pair.hostShim->RemoteOf(pair.atHost.peer->address);
  REQUIRE(remote);
  CHECK(TextOf(*remote).starts_with("[::1]:"));
  CHECK_FALSE(Ipv4Of(*remote));
}

TEST_CASE("seal shim: the pinned key passes, another is refused") {
  const auto hostSide = HostOptions(1);
  {
    Pair pair(hostSide, {.pinned = hostSide.own.pub});
    REQUIRE(pair.Connected());
    CHECK(pair.guestShim->State() == SealState::Sealed);
  }
  {
    const auto other = HostOptions(2);
    Pair pair(hostSide, {.pinned = other.own.pub});
    CHECK_FALSE(Run(
        {pair.hostShim.get(), pair.guestShim.get()},
        {{pair.host, &pair.atHost}, {pair.guest, &pair.atGuest}},
        [&] { return pair.atGuest.connected; }, 1500));
    CHECK(pair.guestShim->State() == SealState::Refused);
    CHECK(pair.guestShim->HostStatic() == hostSide.own.pub);
    CHECK_FALSE(pair.atHost.connected);
  }
}

TEST_CASE("seal shim: a host that does not seal is joined unsealed, unless pinned") {
  Enet enet;
  // The host: ENet on its own socket, no shim (an older build).
  ENetAddress any{};
  any.host = ENET_HOST_ANY;
  auto *host = enet_host_create(&any, 4, 2, 0, 0);
  REQUIRE(host);
  ENetAddress bound{};
  REQUIRE(enet_socket_get_address(host->socket, &bound) == 0);
  ENetAddress guestEnet{};
  auto *guest = Loopback(1, guestEnet);
  std::string error;
  auto shim = SealShim::Guest(Local(bound.port), guestEnet, false, {.handshakeMs = 300}, error);
  REQUIRE(shim);
  const auto target = shim->Target();
  REQUIRE(enet_host_connect(guest, &target, 2, 0));
  Heard atHost, atGuest;
  REQUIRE(Run({shim.get()}, {{host, &atHost}, {guest, &atGuest}},
              [&] { return atHost.connected && atGuest.connected; }));
  CHECK(shim->State() == SealState::Plain);
  Send(atGuest.peer, "plain");
  REQUIRE(Run({shim.get()}, {{host, &atHost}, {guest, &atGuest}},
              [&] { return !atHost.received.empty(); }));
  CHECK(atHost.received.front() == "plain");

  // Pinned: a host known to seal never goes unsealed.
  ENetAddress guest2Enet{};
  auto *guest2 = Loopback(1, guest2Enet);
  Key32 pin{};
  pin.fill(9);
  auto pinned = SealShim::Guest(Local(bound.port), guest2Enet, false,
                                {.pinned = pin, .handshakeMs = 300}, error);
  REQUIRE(pinned);
  const auto target2 = pinned->Target();
  REQUIRE(enet_host_connect(guest2, &target2, 2, 0));
  Heard atHost2, atGuest2;
  CHECK_FALSE(Run(
      {pinned.get()}, {{host, &atHost2}, {guest2, &atGuest2}}, [&] { return atGuest2.connected; },
      1200));
  CHECK(pinned->State() == SealState::Handshaking);
  pinned.reset();
  shim.reset();
  enet_host_destroy(guest2);
  enet_host_destroy(guest);
  enet_host_destroy(host);
}

TEST_CASE("seal shim: a guest that does not seal, taken or refused by the host's choice") {
  for (const bool allow : {true, false}) {
    CAPTURE(allow);
    Enet enet;
    ENetAddress hostEnet{};
    auto *host = Loopback(4, hostEnet);
    auto options = HostOptions(1);
    options.allowPlain = allow;
    std::string error;
    auto shim = SealShim::Host(0, hostEnet, options, error);
    REQUIRE(shim);
    // The guest: ENet straight to the shim's port, no shim of its own.
    auto *guest = enet_host_create(nullptr, 1, 2, 0, 0);
    REQUIRE(guest);
    ENetAddress target{};
    target.host = ENET_HOST_TO_NET_32(0x7F000001);
    target.port = shim->Port();
    REQUIRE(enet_host_connect(guest, &target, 2, 0));
    Heard atHost, atGuest;
    const bool connected = Run(
        {shim.get()}, {{host, &atHost}, {guest, &atGuest}},
        [&] { return atHost.connected && atGuest.connected; }, allow ? 3000 : 1200);
    CHECK(connected == allow);
    if (connected)
      CHECK(shim->StateOf(atHost.peer->address) == SealState::Plain);
    shim.reset();
    enet_host_destroy(guest);
    enet_host_destroy(host);
  }
}

TEST_CASE("seal shim: sealing off carries ENet as it is, IPv6 still") {
  SealOptions off{.seal = false};
  Pair pair(off, off);
  REQUIRE(pair.Connected());
  REQUIRE(pair.Exchange());
  CHECK(pair.guestShim->State() == SealState::Plain);
  CHECK(pair.hostShim->StateOf(pair.atHost.peer->address) == SealState::Plain);
}

TEST_CASE("seal shim: addresses") {
  const auto v4 = Resolve("127.0.0.1", 27450);
  REQUIRE(v4);
  CHECK(TextOf(*v4) == "127.0.0.1:27450");
  const auto enet = Ipv4Of(*v4);
  REQUIRE(enet);
  CHECK(enet->port == 27450);
  CHECK(WireOf(*enet) == *v4);
  if (const auto v6 = Resolve("2001:db8::7", 27450)) {
    CHECK(TextOf(*v6) == "[2001:db8::7]:27450");
    CHECK_FALSE(Ipv4Of(*v6));
  }
  CHECK_FALSE(Resolve("no-such-host.invalid", 1));
}
