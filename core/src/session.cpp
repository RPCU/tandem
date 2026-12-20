#include "tandem/session.hpp"
#include "relay_link.hpp"
#include "resolve.hpp"
#include "seal_shim.hpp"

#include "enet_util.hpp"

#include <enet/enet.h>

#include <algorithm>
#include <atomic>
#include <deque>
#include <map>
#include <mutex>
#include <utility>

namespace tandem::net {
namespace {
std::mutex g_enetLock;
int g_enetUsers = 0;
} // namespace

bool AcquireEnet() {
  std::lock_guard _(g_enetLock);
  if (g_enetUsers == 0 && enet_initialize() != 0)
    return false;
  ++g_enetUsers;
  return true;
}

void ReleaseEnet() {
  std::lock_guard _(g_enetLock);
  if (--g_enetUsers == 0)
    enet_deinitialize();
}

namespace {
// Until ENet's socket or one of `more` has something, or `ms` passes.
void WaitOn(ENetSocket enet, const std::vector<ENetSocket> &more, enet_uint32 ms) {
  ENetSocketSet set;
  ENET_SOCKETSET_EMPTY(set);
  ENetSocket highest = enet;
  ENET_SOCKETSET_ADD(set, enet);
  for (const auto socket : more) {
    if (socket == ENET_SOCKET_NULL)
      continue;
    ENET_SOCKETSET_ADD(set, socket);
    if (socket > highest) // not std::max: windows.h has a max macro
      highest = socket;
  }
  enet_socketset_select(highest, &set, nullptr, ms);
}

// ENet's millisecond clock wraps; its differences do not.
enet_uint32 Since(enet_uint32 now, enet_uint32 then) { return now - then; }
bool Reached(enet_uint32 now, enet_uint32 when) {
  return static_cast<std::int32_t>(now - when) >= 0;
}
} // namespace

namespace {
thread_local ClockSource *t_clock = nullptr;
thread_local std::vector<std::uint64_t> *t_readings = nullptr;
std::uint64_t SteadyUs() {
  using namespace std::chrono;
  return duration_cast<microseconds>(steady_clock::now().time_since_epoch()).count();
}
} // namespace

std::uint64_t NowUs() {
  const auto now = t_clock ? t_clock->Now() : SteadyUs();
  if (t_readings)
    t_readings->push_back(now);
  return now;
}

std::uint64_t PeekNowUs() { return t_clock ? t_clock->Peek() : SteadyUs(); }

void SetThreadClock(ClockSource *source) { t_clock = source; }
void SetThreadReadings(std::vector<std::uint64_t> *sink) { t_readings = sink; }

// A session with no socket: what a trace's replay injects, and what was sent.
struct Session::OfflineWire {
  std::deque<Event> queued;
  std::map<PeerId, std::uint64_t> connected; // peer: when last heard
  std::vector<Sent> sent;

  std::vector<Event> Poll() {
    std::vector<Event> out;
    while (!queued.empty()) {
      auto event = std::move(queued.front());
      queued.pop_front();
      const auto now = PeekNowUs();
      if (event.kind == Event::Kind::Connected)
        connected[event.peer] = now;
      else if (event.kind == Event::Kind::Disconnected)
        connected.erase(event.peer);
      else if (const auto it = connected.find(event.peer); it != connected.end())
        it->second = now;
      out.push_back(std::move(event));
    }
    return out;
  }
  bool Send(PeerId peer, const proto::Message &message) {
    if (!connected.contains(peer))
      return false;
    sent.push_back({peer, message});
    return true;
  }
};

struct Session::Impl {
  std::unique_ptr<OfflineWire> offline;
  bool enet{true}; // holds a use of ENet (not Offline)
  ENetHost *host{};
  enet_uint32 timeoutMs{};
  // Guest: the host while the connection is being set up, since when, and
  // for how long at most.
  ENetPeer *connecting{};
  enet_uint32 connectStartMs{};
  enet_uint32 connectTimeoutMs{};
  // Through a relay: the proxy ENet talks to on 127.0.0.1.
  std::unique_ptr<RelayLink> relay;
  // Sealing and IPv6: ENet on 127.0.0.1, the shim on the network (and in
  // front of the relay's proxy).
  std::unique_ptr<SealShim> shim;
  // Our own stalls (a Poll() long after the last) make every peer look
  // silent: it is judged again only after a moment to hear from it.
  enet_uint32 lastPollMs{};
  std::optional<enet_uint32> judgeFromMs;
  // What went through (tandem/net_traffic.hpp); ENet's own counters are 32-bit
  // and moved in here as they grow.
  Traffic traffic;

  void CollectWire() {
    if (shim) {
      const auto [out, in] = shim->TakeExtraBytes();
      traffic.wire[kSent].bytes += out;
      traffic.wire[kReceived].bytes += in;
    }
    traffic.wire[kSent].bytes += std::exchange(host->totalSentData, 0);
    traffic.wire[kSent].messages += std::exchange(host->totalSentPackets, 0);
    traffic.wire[kReceived].bytes += std::exchange(host->totalReceivedData, 0);
    traffic.wire[kReceived].messages += std::exchange(host->totalReceivedPackets, 0);
  }
  // The relay link was holding its peers at the last Poll().
  bool relayHeld{};

  ~Impl() {
    relay.reset();
    shim.reset();
    if (host)
      enet_host_destroy(host);
    if (enet)
      ReleaseEnet();
  }

  PeerId IdOf(const ENetPeer *peer) const { return static_cast<PeerId>(peer - host->peers) + 1; }

  ENetPeer *PeerOf(PeerId id) const {
    if (id == 0 || id > host->peerCount)
      return nullptr;
    auto *peer = &host->peers[id - 1];
    return peer->state == ENET_PEER_STATE_CONNECTED ? peer : nullptr;
  }

  // ENet's own timeout only fires when a reliable resend is due, and resends
  // back off exponentially: a dead peer took 5 to 30 s to go. Poll() drops a
  // silent one at `timeoutMs`; ENet's stays as a backstop. A peer reached
  // through the relay outlives a relay that went silent and comes back
  // (RelayLink::HoldMs): its backstop is past the hold.
  void Watch(ENetPeer *peer) const {
    enet_peer_ping_interval(peer, std::max<enet_uint32>(timeoutMs / 10, 1));
    if (Relayed(peer)) {
      const auto backstop = relay->HoldMs() + 2 * timeoutMs;
      enet_peer_timeout(peer, 0, backstop, backstop);
    } else {
      enet_peer_timeout(peer, 0, timeoutMs, 2 * timeoutMs);
    }
  }

  // ENet doubles a reliable resend's wait at each try, without bound: after
  // an outage of half the timeout the next try came seconds after the link
  // was back, and a live peer was judged silent (reliability_test.cpp). The
  // wait is capped at a tenth of the timeout (100 to 500 ms). A join's
  // connect too: its tries came at 0, 0.5, 1.5 and 3.5 s, so a host that
  // began listening (or a lossy link that lost a try) after 3.5 s was never
  // tried again before the join gave up at 5 s. The host's answer to it as
  // well (ACKNOWLEDGING_CONNECT): the guest's own tries are ignored once the
  // host knows the connection (the same connect id), so two or three of the
  // host's answers lost (or the guest's acknowledgement of one) and the next
  // came past the join's 5 s: "could not reach the host" for a host that
  // was there (sim-fuzz seed 503240, a game of another release never told
  // its refusal; 2 joins in 247 over 60 ms, 6 % lost in bursts). And what a
  // closing connection still owes (DISCONNECT_LATER: a Refused, a Bye).
  void CapResends() const {
    const auto cap = std::clamp<enet_uint32>(timeoutMs / 10, 100, 500);
    for (std::size_t i = 0; i < host->peerCount; ++i) {
      auto *peer = &host->peers[i];
      const bool capped = peer->state == ENET_PEER_STATE_CONNECTED ||
                          peer->state == ENET_PEER_STATE_CONNECTING ||
                          peer->state == ENET_PEER_STATE_ACKNOWLEDGING_CONNECT ||
                          peer->state == ENET_PEER_STATE_DISCONNECT_LATER;
      if (!capped || enet_list_empty(&peer->sentReliableCommands))
        continue;
      for (auto it = enet_list_begin(&peer->sentReliableCommands);
           it != enet_list_end(&peer->sentReliableCommands); it = enet_list_next(it)) {
        auto *command = reinterpret_cast<ENetOutgoingCommand *>(it);
        command->roundTripTimeout = (std::min)(command->roundTripTimeout, cap);
      }
      const auto *first =
          reinterpret_cast<ENetOutgoingCommand *>(enet_list_begin(&peer->sentReliableCommands));
      const auto due = first->sentTime + first->roundTripTimeout;
      if (static_cast<std::int32_t>(peer->nextTimeout - due) > 0)
        peer->nextTimeout = due;
    }
  }
  // What a peer may make us hold (ENet's defaults: 32 MiB a packet being
  // put together and 32 MiB waiting, for anyone connected, before any
  // Hello): one message of ours at most, and a few of them waiting (a
  // join's snapshots come one after the other; past it ENet leaves the
  // packet unacknowledged and its sender sends it again).
  void Bound() const {
    host->maximumPacketSize = proto::kMaxPacketBytes;
    host->maximumWaitingData = 4 * proto::kMaxPacketBytes;
  }
  // Through the shim, ENet's peer is one of the shim's sockets: the relay
  // knows the address that socket stands for.
  bool Relayed(const ENetPeer *peer) const {
    if (!relay)
      return false;
    if (!shim)
      return relay->Carries(peer->address);
    const auto remote = shim->RemoteOf(peer->address);
    const auto v4 = remote ? Ipv4Of(*remote) : std::nullopt;
    return v4 && relay->Carries(*v4);
  }

  // ENet bound to 127.0.0.1 (a free port), behind the shim.
  bool BindLoopback(std::size_t peers, ENetAddress &local) {
    local = {};
    local.host = ENET_HOST_TO_NET_32(0x7F000001);
    host = enet_host_create(&local, peers, proto::kChannelCount, 0, 0);
    if (!host || enet_socket_get_address(host->socket, &local) < 0)
      return false;
    local.host = ENET_HOST_TO_NET_32(0x7F000001);
    Bound();
    return true;
  }

  static enet_uint32 QuietMs(const ENetPeer *peer) {
    // lastReceiveTime is when the peer last acknowledged something.
    return peer->lastReceiveTime == 0 ? 0 : Since(enet_time_get(), peer->lastReceiveTime);
  }

  void OnEvent(ENetEvent &event, std::vector<Event> &events) {
    switch (event.type) {
    case ENET_EVENT_TYPE_CONNECT:
      if (event.peer == connecting)
        connecting = nullptr;
      Watch(event.peer);
      events.push_back({Event::Kind::Connected, IdOf(event.peer), std::nullopt});
      break;
    case ENET_EVENT_TYPE_DISCONNECT:
      if (event.peer == connecting)
        connecting = nullptr;
      events.push_back({Event::Kind::Disconnected, IdOf(event.peer), std::nullopt});
      break;
    case ENET_EVENT_TYPE_RECEIVE: {
      const std::span bytes(reinterpret_cast<const std::byte *>(event.packet->data),
                            event.packet->dataLength);
      auto message = proto::Decode(bytes);
      const auto kind = message ? Event::Kind::Received : Event::Kind::Malformed;
      if (message)
        traffic.Count(message->index(), static_cast<proto::Channel>(event.channelID), kReceived,
                      bytes.size());
      events.push_back({kind, IdOf(event.peer), std::move(message)});
      if (kind == Event::Kind::Malformed)
        events.back().helloVersion = proto::PeekHelloVersion(bytes);
      enet_packet_destroy(event.packet);
      break;
    }
    default:
      break;
    }
  }

  static ENetPacket *PacketOf(const proto::Message &message) {
    const auto bytes = proto::Encode(message);
    if (bytes.empty())
      return nullptr;
    const auto flags = proto::IsReliable(message) ? ENET_PACKET_FLAG_RELIABLE : 0u;
    return enet_packet_create(bytes.data(), bytes.size(), flags);
  }

  bool SendPacket(ENetPeer *peer, const proto::Message &message, ENetPacket *packet) {
    const auto channel = proto::ChannelOf(message);
    if (enet_peer_send(peer, static_cast<enet_uint8>(channel), packet) != 0)
      return false;
    traffic.Count(message.index(), channel, kSent, packet->dataLength);
    return true;
  }
};

Session::Session(std::unique_ptr<Impl> impl, bool isHost)
    : m_impl(std::move(impl)), m_isHost(isHost) {}

Session::~Session() = default;

std::unique_ptr<Session> Session::Offline(bool host) {
  auto impl = std::make_unique<Impl>();
  impl->enet = false;
  impl->offline = std::make_unique<OfflineWire>();
  return std::unique_ptr<Session>(new Session(std::move(impl), host));
}

void Session::Inject(Event event) {
  if (m_impl->offline)
    m_impl->offline->queued.push_back(std::move(event));
}

std::vector<Session::Sent> Session::TakeSent() {
  if (!m_impl->offline)
    return {};
  return std::exchange(m_impl->offline->sent, {});
}

std::unique_ptr<Session> Session::Listen(std::uint16_t port, std::size_t maxConnections,
                                         std::string &error, std::chrono::milliseconds timeout,
                                         const RelayOptions *relay, const SealOptions *seal) {
  if (!AcquireEnet()) {
    error = "enet_initialize failed";
    return nullptr;
  }
  auto impl = std::make_unique<Impl>();
  impl->timeoutMs = static_cast<enet_uint32>(timeout.count());

  if (seal) {
    ENetAddress local{};
    if (!impl->BindLoopback(maxConnections, local)) {
      error = "could not create a UDP socket";
      return nullptr;
    }
    impl->shim = SealShim::Host(port, local, *seal, error);
    if (!impl->shim)
      return nullptr;
    // Relayed guests reach the shim from 127.0.0.1, as any other.
    if (relay)
      impl->relay = std::make_unique<RelayLink>(RelayLink::Role::Host, *relay, impl->shim->Port(),
                                                ENetAddress{}, impl->timeoutMs);
    return std::unique_ptr<Session>(new Session(std::move(impl), true));
  }
  ENetAddress address{};
  address.host = ENET_HOST_ANY;
  address.port = port;
  impl->host = enet_host_create(&address, maxConnections, proto::kChannelCount, 0, 0);
  if (!impl->host) {
    error = "could not listen on UDP port " + std::to_string(port);
    return nullptr;
  }
  impl->Bound();
  if (relay)
    impl->relay = std::make_unique<RelayLink>(RelayLink::Role::Host, *relay, port, ENetAddress{},
                                              impl->timeoutMs);
  return std::unique_ptr<Session>(new Session(std::move(impl), true));
}

bool Session::Probe(const std::string &host, std::uint16_t port,
                    std::chrono::milliseconds timeout) {
  std::string error;
  // A host that seals answers the hello; one that does not, ENet's connect
  // once the shim gave up waiting (a third of the time).
  SealOptions seal{.handshakeMs = static_cast<std::uint32_t>(timeout.count() / 3)};
  auto session = Connect(host, port, error, timeout, timeout, &seal);
  if (!session)
    return false;
  const auto until = std::chrono::steady_clock::now() + timeout;
  while (std::chrono::steady_clock::now() < until) {
    for (const auto &event : session->Poll(std::chrono::milliseconds{50})) {
      if (event.kind == Event::Kind::Connected) {
        session->Drop(event.peer);
        return true;
      }
      if (event.kind == Event::Kind::Disconnected)
        return false;
    }
  }
  return false;
}

std::unique_ptr<Session> Session::Connect(const std::string &hostName, std::uint16_t port,
                                          std::string &error, std::chrono::milliseconds timeout,
                                          std::chrono::milliseconds connectTimeout,
                                          const SealOptions *seal) {
  if (!AcquireEnet()) {
    error = "enet_initialize failed";
    return nullptr;
  }
  auto impl = std::make_unique<Impl>();
  impl->timeoutMs = static_cast<enet_uint32>(timeout.count());
  impl->connectTimeoutMs = connectTimeout.count() > 0
                               ? static_cast<enet_uint32>(connectTimeout.count())
                               : impl->timeoutMs;

  if (seal) {
    const auto remote = Resolve(hostName, port);
    if (!remote) {
      error = "unknown host " + hostName;
      return nullptr;
    }
    ENetAddress local{};
    if (!impl->BindLoopback(1, local)) {
      error = "could not create a UDP socket";
      return nullptr;
    }
    impl->shim = SealShim::Guest(*remote, local, false, *seal, error);
    if (!impl->shim)
      return nullptr;
    const auto target = impl->shim->Target();
    impl->connecting = enet_host_connect(impl->host, &target, proto::kChannelCount, proto::kMagic);
    if (!impl->connecting) {
      error = "enet_host_connect failed";
      return nullptr;
    }
    impl->Watch(impl->connecting);
    impl->connectStartMs = enet_time_get();
    return std::unique_ptr<Session>(new Session(std::move(impl), false));
  }

  impl->host = enet_host_create(nullptr, 1, proto::kChannelCount, 0, 0);
  if (!impl->host) {
    error = "could not create a UDP socket";
    return nullptr;
  }
  impl->Bound();

  ENetAddress address{};
  if (!ResolveIpv4(hostName, address)) {
    error = "unknown host " + hostName;
    return nullptr;
  }
  address.port = port;
  impl->connecting = enet_host_connect(impl->host, &address, proto::kChannelCount, proto::kMagic);
  if (!impl->connecting) {
    error = "enet_host_connect failed";
    return nullptr;
  }
  impl->Watch(impl->connecting);
  impl->connectStartMs = enet_time_get();
  return std::unique_ptr<Session>(new Session(std::move(impl), false));
}

std::unique_ptr<Session> Session::ConnectRelay(const RelayOptions &relay, std::string &error,
                                               std::chrono::milliseconds timeout,
                                               const SealOptions *seal) {
  if (!AcquireEnet()) {
    error = "enet_initialize failed";
    return nullptr;
  }
  auto impl = std::make_unique<Impl>();
  impl->timeoutMs = static_cast<enet_uint32>(timeout.count());

  // Bound now (not at the first send) so the proxy knows whom to listen to.
  ENetAddress local{};
  local.host = ENET_HOST_TO_NET_32(0x7F000001);
  impl->host = enet_host_create(&local, 1, proto::kChannelCount, 0, 0);
  if (!impl->host || enet_socket_get_address(impl->host->socket, &local) < 0) {
    error = "could not create a UDP socket";
    return nullptr;
  }
  impl->Bound();
  local.host = ENET_HOST_TO_NET_32(0x7F000001);
  // Sealed end to end: the shim (on 127.0.0.1) between ENet and the relay's
  // proxy, which hears from the shim's socket.
  if (seal) {
    impl->shim = SealShim::Guest(std::nullopt, local, true, *seal, error);
    if (!impl->shim)
      return nullptr;
  }
  impl->relay =
      std::make_unique<RelayLink>(RelayLink::Role::Guest, relay, 0,
                                  impl->shim ? impl->shim->OuterAddress() : local, impl->timeoutMs);
  if (const auto status = impl->relay->Status(); status.state == RelayStatus::State::Failed) {
    error = status.error;
    return nullptr;
  }
  if (impl->shim)
    impl->shim->SetRemote(WireOf(impl->relay->Target()));
  const auto target = impl->shim ? impl->shim->Target() : impl->relay->Target();
  impl->connecting = enet_host_connect(impl->host, &target, proto::kChannelCount, proto::kMagic);
  if (!impl->connecting) {
    error = "enet_host_connect failed";
    return nullptr;
  }
  impl->Watch(impl->connecting);
  impl->connectStartMs = enet_time_get();
  // The relay's answer, then the host's.
  impl->connectTimeoutMs = 2 * impl->timeoutMs;
  return std::unique_ptr<Session>(new Session(std::move(impl), false));
}

std::vector<Event> Session::Poll(std::chrono::milliseconds timeout) {
  if (m_impl->offline)
    return m_impl->offline->Poll();
  std::vector<Event> events;
  ENetEvent event;
  m_impl->CapResends();
  const auto service = [&](enet_uint32 wait) {
    while (enet_host_service(m_impl->host, &event, wait) > 0) {
      wait = 0;
      m_impl->OnEvent(event, events);
    }
  };
  const auto wait = static_cast<enet_uint32>(timeout.count());
  if (auto *shim = m_impl->shim.get()) {
    // The shim, the relay's proxy (if any) and ENet: each hop is a pump.
    auto *relay = m_impl->relay.get();
    const auto pump = [&] {
      shim->Pump();
      if (relay)
        relay->Pump();
      shim->Pump();
    };
    pump();
    service(0);
    pump();
    if (events.empty() && wait > 0) {
      auto sockets = shim->Sockets();
      if (relay)
        relay->Wait(m_impl->host->socket, wait, sockets);
      else
        WaitOn(m_impl->host->socket, sockets, wait);
      pump();
      service(0);
      pump();
    }
  } else if (auto *relay = m_impl->relay.get(); !relay) {
    service(wait);
  } else {
    // The proxy's sockets and ENet's, waited on together; each service is
    // followed by a pump that forwards what ENet just sent.
    relay->Pump();
    service(0);
    relay->Pump();
    if (events.empty() && wait > 0) {
      relay->Wait(m_impl->host->socket, wait);
      relay->Pump();
      service(0);
      relay->Pump();
    }
  }

  // Silent peers, and a host that never answered.
  auto *host = m_impl->host;
  const auto now = enet_time_get();
  // The relay went silent: its peers are held, not judged, while the link
  // asks it again. Once it answers, they get a moment to be heard (a ping
  // each, at once: ENet's own resends have backed off meanwhile).
  const bool held = m_impl->relay && m_impl->relay->Holding();
  if (m_impl->relayHeld && !held) {
    m_impl->judgeFromMs = now + m_impl->timeoutMs;
    for (std::size_t i = 0; i < host->peerCount; ++i)
      if (host->peers[i].state == ENET_PEER_STATE_CONNECTED && m_impl->Relayed(&host->peers[i]))
        enet_peer_ping(&host->peers[i]);
  }
  m_impl->relayHeld = held;
  if (m_impl->lastPollMs && Since(now, m_impl->lastPollMs) > m_impl->timeoutMs / 4)
    m_impl->judgeFromMs = now + m_impl->timeoutMs / 4;
  else if (m_impl->judgeFromMs && Reached(now, *m_impl->judgeFromMs))
    m_impl->judgeFromMs.reset();
  m_impl->lastPollMs = now;
  m_impl->CollectWire();
  for (std::size_t i = 0; i < host->peerCount && !m_impl->judgeFromMs; ++i) {
    auto *peer = &host->peers[i];
    const bool open = peer->state == ENET_PEER_STATE_CONNECTED ||
                      peer->state == ENET_PEER_STATE_DISCONNECT_LATER ||
                      peer->state == ENET_PEER_STATE_DISCONNECTING;
    if (held && m_impl->Relayed(peer))
      continue;
    if (open && Impl::QuietMs(peer) >= m_impl->timeoutMs) {
      events.push_back({Event::Kind::Disconnected, m_impl->IdOf(peer), std::nullopt});
      enet_peer_disconnect_now(peer, 0);
    }
  }
  if (auto *peer = m_impl->connecting) {
    std::string reason;
    if (m_impl->relay && m_impl->relay->Status().state == RelayStatus::State::Failed)
      reason = m_impl->relay->Status().error;
    if (m_impl->shim && m_impl->shim->State() == SealState::Refused)
      reason = std::string(kSealKeyChanged);
    if (!reason.empty() || Since(now, m_impl->connectStartMs) >= m_impl->connectTimeoutMs) {
      m_impl->connecting = nullptr;
      events.push_back(
          {Event::Kind::Disconnected, m_impl->IdOf(peer), std::nullopt, std::move(reason)});
      enet_peer_reset(peer);
    }
  }
  return events;
}

bool Session::Send(PeerId id, const proto::Message &message) {
  if (m_impl->offline)
    return m_impl->offline->Send(id, message);
  auto *peer = m_impl->PeerOf(id);
  auto *packet = peer ? Impl::PacketOf(message) : nullptr;
  if (!packet)
    return false;
  if (!m_impl->SendPacket(peer, message, packet)) {
    enet_packet_destroy(packet);
    return false;
  }
  return true;
}

bool Session::SendBytes(PeerId id, std::span<const std::byte> bytes) {
  if (m_impl->offline)
    return m_impl->offline->connected.contains(id);
  auto *peer = m_impl->PeerOf(id);
  auto *packet =
      peer ? enet_packet_create(bytes.data(), bytes.size(), ENET_PACKET_FLAG_RELIABLE) : nullptr;
  if (!packet)
    return false;
  if (enet_peer_send(peer, static_cast<enet_uint8>(proto::Channel::Event), packet) != 0) {
    enet_packet_destroy(packet);
    return false;
  }
  return true;
}

void Session::Broadcast(const proto::Message &message, PeerId except) {
  if (m_impl->offline) {
    for (const auto &[id, heard] : m_impl->offline->connected)
      if (id != except)
        m_impl->offline->Send(id, message);
    return;
  }
  // Encoded once: ENet counts the packet's users and frees it after the last.
  ENetPacket *packet = nullptr;
  bool sent = false;
  for (auto id : Peers()) {
    if (id == except)
      continue;
    if (!packet && !(packet = Impl::PacketOf(message)))
      return;
    sent |= m_impl->SendPacket(m_impl->PeerOf(id), message, packet);
  }
  if (packet && !sent)
    enet_packet_destroy(packet);
}

void Session::Disconnect(PeerId id) {
  // Later: a goodbye sent together with what came before it is reset away
  // on arrival, with the packets still queued (a Refused, a Bye).
  // Offline: closed at once; its Disconnected comes from the trace.
  if (m_impl->offline) {
    m_impl->offline->connected.erase(id);
    return;
  }
  if (auto *peer = m_impl->PeerOf(id))
    enet_peer_disconnect_later(peer, 0);
}

void Session::Drop(PeerId id) {
  if (m_impl->offline) {
    m_impl->offline->connected.erase(id);
    return;
  }
  if (auto *peer = m_impl->PeerOf(id))
    enet_peer_disconnect_now(peer, 0);
}

void Session::Flush() {
  if (m_impl->host)
    enet_host_flush(m_impl->host);
}

std::optional<Stats> Session::StatsOf(PeerId id) const {
  if (m_impl->offline) {
    const auto it = m_impl->offline->connected.find(id);
    if (it == m_impl->offline->connected.end())
      return std::nullopt;
    return Stats{.quietMs = static_cast<std::uint32_t>((PeekNowUs() - it->second) / 1000)};
  }
  auto *peer = m_impl->PeerOf(id);
  if (!peer)
    return std::nullopt;
  return Stats{
      .rttMs = peer->roundTripTime,
      .rttVarianceMs = peer->roundTripTimeVariance,
      .packetLoss =
          static_cast<float>(peer->packetLoss) / static_cast<float>(ENET_PEER_PACKET_LOSS_SCALE),
      .quietMs = Impl::QuietMs(peer),
  };
}

std::optional<PeerSeal> Session::SealOf(PeerId id) const {
  if (m_impl->offline || !m_impl->shim)
    return std::nullopt;
  auto *peer = m_impl->PeerOf(id);
  if (!peer)
    return std::nullopt;
  const auto state = m_impl->shim->StateOf(peer->address);
  const auto remote = m_impl->shim->RemoteOf(peer->address);
  if (!state || !remote)
    return std::nullopt;
  PeerSeal seal{.state = *state, .address = TextOf(*remote)};
  if (!m_isHost)
    seal.hostStatic = m_impl->shim->HostStatic();
  return seal;
}

Traffic Session::TrafficSoFar() const {
  if (m_impl->offline)
    return m_impl->traffic;
  m_impl->CollectWire();
  return m_impl->traffic;
}

std::optional<RelayStatus> Session::Relay() const {
  if (!m_impl->relay)
    return std::nullopt;
  return m_impl->relay->Status();
}

std::optional<RelaySecret> Session::RelaySessionSecret() const {
  return m_impl->relay ? m_impl->relay->Secret() : std::nullopt;
}

void Session::SetDirect(bool on) {
  if (m_impl->relay)
    m_impl->relay->SetDirect(on);
}

void Session::NewRelayCode() {
  if (m_impl->relay)
    m_impl->relay->NewCode();
}

std::uint16_t Session::LocalPort() const {
  if (m_impl->offline)
    return 0;
  if (m_impl->shim)
    return m_impl->shim->Port();
  ENetAddress address{};
  if (enet_socket_get_address(m_impl->host->socket, &address) != 0)
    return 0;
  return address.port;
}

std::vector<PeerId> Session::Peers() const {
  std::vector<PeerId> ids;
  if (m_impl->offline) {
    for (const auto &[id, heard] : m_impl->offline->connected)
      ids.push_back(id);
    return ids;
  }
  for (std::size_t i = 0; i < m_impl->host->peerCount; ++i) {
    if (m_impl->host->peers[i].state == ENET_PEER_STATE_CONNECTED)
      ids.push_back(static_cast<PeerId>(i) + 1);
  }
  return ids;
}
} // namespace tandem::net
