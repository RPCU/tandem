#include "seal_shim.hpp"

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netdb.h>
#include <netinet/in.h>
#include <sys/socket.h>
#endif

#include <algorithm>
#include <cstring>

namespace tandem::net {
namespace {
constexpr std::size_t kMaxDatagram = 2048;

enet_uint32 Since(enet_uint32 now, enet_uint32 then) { return now - then; }

enet_uint32 Loopback() { return ENET_HOST_TO_NET_32(0x7F000001); }

bool Same(const ENetAddress &a, const ENetAddress &b) {
  return a.host == b.host && a.port == b.port;
}

ENetSocket OpenLoopback() {
  ENetSocket socket = enet_socket_create(ENET_SOCKET_TYPE_DATAGRAM);
  if (socket == ENET_SOCKET_NULL)
    return socket;
  ENetAddress local{};
  local.host = Loopback();
  if (enet_socket_set_option(socket, ENET_SOCKOPT_NONBLOCK, 1) < 0 ||
      enet_socket_bind(socket, &local) < 0) {
    enet_socket_destroy(socket);
    return ENET_SOCKET_NULL;
  }
  return socket;
}

std::uint16_t PortOfSocket(ENetSocket socket) {
  ENetAddress address{};
  return enet_socket_get_address(socket, &address) < 0 ? 0 : address.port;
}

void SendLocal(ENetSocket socket, const ENetAddress &to, const std::uint8_t *data,
               std::size_t size) {
  ENetBuffer buffer;
  buffer.data = const_cast<std::uint8_t *>(data);
  buffer.dataLength = size;
  enet_socket_send(socket, &to, &buffer, 1);
}

// One datagram from a 127.0.0.1 socket, 0 when none waits (errors skipped).
std::size_t ReceiveLocal(ENetSocket socket, ENetAddress &from, std::uint8_t *data,
                         std::size_t size) {
  for (int tries = 0; tries < 8; ++tries) {
    ENetBuffer buffer;
    buffer.data = data;
    buffer.dataLength = size;
    const int got = enet_socket_receive(socket, &from, &buffer, 1);
    if (got >= 0)
      return static_cast<std::size_t>(got);
  }
  return 0;
}

// The network socket: IPv6 accepting IPv4 too, else IPv4 alone; or IPv4 on
// 127.0.0.1. Port 0 picks a free one.
ENetSocket OpenOuter(std::uint16_t port, bool loopback, bool &dualStack) {
  dualStack = false;
  if (!loopback) {
    const auto v6 = ::socket(AF_INET6, SOCK_DGRAM, IPPROTO_UDP);
    if (static_cast<ENetSocket>(v6) != ENET_SOCKET_NULL) {
      const auto socket = static_cast<ENetSocket>(v6);
      int off = 0;
      sockaddr_in6 any{};
      any.sin6_family = AF_INET6; // (the address all zeros: any)
      any.sin6_port = htons(port);
      if (setsockopt(v6, IPPROTO_IPV6, IPV6_V6ONLY, reinterpret_cast<const char *>(&off),
                     sizeof off) == 0 &&
          ::bind(v6, reinterpret_cast<const sockaddr *>(&any), sizeof any) == 0 &&
          enet_socket_set_option(socket, ENET_SOCKOPT_NONBLOCK, 1) == 0) {
        enet_socket_set_option(socket, ENET_SOCKOPT_RCVBUF, 256 * 1024);
        enet_socket_set_option(socket, ENET_SOCKOPT_SNDBUF, 256 * 1024);
        dualStack = true;
        return socket;
      }
      enet_socket_destroy(socket);
    }
  }
  ENetSocket socket = enet_socket_create(ENET_SOCKET_TYPE_DATAGRAM);
  if (socket == ENET_SOCKET_NULL)
    return socket;
  ENetAddress local{};
  local.host = loopback ? Loopback() : ENET_HOST_ANY;
  local.port = port;
  if (enet_socket_set_option(socket, ENET_SOCKOPT_NONBLOCK, 1) < 0 ||
      enet_socket_bind(socket, &local) < 0) {
    enet_socket_destroy(socket);
    return ENET_SOCKET_NULL;
  }
  enet_socket_set_option(socket, ENET_SOCKOPT_RCVBUF, 256 * 1024);
  enet_socket_set_option(socket, ENET_SOCKOPT_SNDBUF, 256 * 1024);
  return socket;
}

// An IPv4 address as an IPv4-mapped IPv6 one (for a dual-stack socket).
WireAddress Mapped(const WireAddress &address) {
  sockaddr_in v4{};
  std::memcpy(&v4, address.bytes.data(), sizeof v4);
  sockaddr_in6 v6{};
  v6.sin6_family = AF_INET6;
  v6.sin6_port = v4.sin_port;
  auto *bytes = reinterpret_cast<std::uint8_t *>(&v6.sin6_addr);
  bytes[10] = bytes[11] = 0xFF;
  std::memcpy(bytes + 12, &v4.sin_addr, 4);
  WireAddress out;
  std::memcpy(out.bytes.data(), &v6, sizeof v6);
  out.size = sizeof v6;
  return out;
}

int FamilyOf(const WireAddress &address) {
  sockaddr_storage storage{};
  std::memcpy(&storage, address.bytes.data(), address.size);
  return storage.ss_family;
}

// The same address in one form: an IPv4-mapped IPv6 address as IPv4.
WireAddress Normal(const WireAddress &address) {
  if (FamilyOf(address) != AF_INET6)
    return address;
  if (const auto v4 = Ipv4Of(address))
    return WireOf(*v4);
  return address;
}
} // namespace

std::optional<ENetAddress> Ipv4Of(const WireAddress &address) {
  const auto family = FamilyOf(address);
  ENetAddress out{};
  if (family == AF_INET && address.size >= sizeof(sockaddr_in)) {
    sockaddr_in v4{};
    std::memcpy(&v4, address.bytes.data(), sizeof v4);
    out.host = v4.sin_addr.s_addr;
    out.port = ntohs(v4.sin_port);
    return out;
  }
  if (family == AF_INET6 && address.size >= sizeof(sockaddr_in6)) {
    sockaddr_in6 v6{};
    std::memcpy(&v6, address.bytes.data(), sizeof v6);
    const auto *bytes = reinterpret_cast<const std::uint8_t *>(&v6.sin6_addr);
    static constexpr std::uint8_t kPrefix[12] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF};
    if (std::memcmp(bytes, kPrefix, sizeof kPrefix) != 0)
      return std::nullopt;
    std::memcpy(&out.host, bytes + 12, 4);
    out.port = ntohs(v6.sin6_port);
    return out;
  }
  return std::nullopt;
}

WireAddress WireOf(const ENetAddress &address) {
  sockaddr_in v4{};
  v4.sin_family = AF_INET;
  v4.sin_port = htons(address.port);
  v4.sin_addr.s_addr = address.host;
  WireAddress out;
  std::memcpy(out.bytes.data(), &v4, sizeof v4);
  out.size = sizeof v4;
  return out;
}

std::string TextOf(const WireAddress &address) {
  if (const auto v4 = Ipv4Of(address)) {
    const auto ip = ENET_NET_TO_HOST_32(v4->host);
    return std::to_string(ip >> 24) + "." + std::to_string((ip >> 16) & 0xFF) + "." +
           std::to_string((ip >> 8) & 0xFF) + "." + std::to_string(ip & 0xFF) + ":" +
           std::to_string(v4->port);
  }
  sockaddr_in6 v6{};
  std::memcpy(&v6, address.bytes.data(), sizeof v6);
  char text[INET6_ADDRSTRLEN] = {};
  inet_ntop(AF_INET6, &v6.sin6_addr, text, sizeof text);
  return "[" + std::string(text) + "]:" + std::to_string(ntohs(v6.sin6_port));
}

std::optional<WireAddress> Resolve(const std::string &name, std::uint16_t port) {
  // IPv4 first (it works through every shim), then IPv6.
  for (const int family : {AF_INET, AF_INET6}) {
    addrinfo hints{};
    hints.ai_family = family;
    hints.ai_socktype = SOCK_DGRAM;
    addrinfo *found = nullptr;
    if (getaddrinfo(name.c_str(), nullptr, &hints, &found) != 0 || !found)
      continue;
    WireAddress out;
    if (found->ai_addrlen <= out.bytes.size()) {
      std::memcpy(out.bytes.data(), found->ai_addr, found->ai_addrlen);
      out.size = static_cast<std::uint32_t>(found->ai_addrlen);
      if (family == AF_INET) {
        sockaddr_in v4{};
        std::memcpy(&v4, out.bytes.data(), sizeof v4);
        v4.sin_port = htons(port);
        std::memcpy(out.bytes.data(), &v4, sizeof v4);
      } else {
        sockaddr_in6 v6{};
        std::memcpy(&v6, out.bytes.data(), sizeof v6);
        v6.sin6_port = htons(port);
        std::memcpy(out.bytes.data(), &v6, sizeof v6);
      }
      freeaddrinfo(found);
      return out;
    }
    freeaddrinfo(found);
  }
  return std::nullopt;
}

std::unique_ptr<SealShim> SealShim::Host(std::uint16_t port, ENetAddress enet,
                                         const SealOptions &options, std::string &error) {
  std::unique_ptr<SealShim> shim(new SealShim(options));
  shim->m_host = true;
  shim->m_enet = enet;
  shim->m_outer = OpenOuter(port, false, shim->m_dualStack);
  if (shim->m_outer == ENET_SOCKET_NULL) {
    error = "could not listen on UDP port " + std::to_string(port);
    return nullptr;
  }
  shim->m_port = shim->m_dualStack ? port : PortOfSocket(shim->m_outer);
  if (shim->m_port == 0) {
    // Port 0 on a dual-stack socket: read back what the system picked.
    sockaddr_in6 bound{};
    socklen_t size = sizeof bound;
    if (getsockname(shim->m_outer, reinterpret_cast<sockaddr *>(&bound), &size) == 0)
      shim->m_port = ntohs(bound.sin6_port);
  }
  return shim;
}

std::unique_ptr<SealShim> SealShim::Guest(std::optional<WireAddress> remote, ENetAddress enet,
                                          bool loopback, const SealOptions &options,
                                          std::string &error) {
  std::unique_ptr<SealShim> shim(new SealShim(options));
  shim->m_enet = enet;
  shim->m_outer = OpenOuter(0, loopback, shim->m_dualStack);
  if (shim->m_outer == ENET_SOCKET_NULL) {
    error = "could not create a UDP socket";
    return nullptr;
  }
  if (shim->m_dualStack) {
    sockaddr_in6 bound{};
    socklen_t size = sizeof bound;
    if (getsockname(shim->m_outer, reinterpret_cast<sockaddr *>(&bound), &size) == 0)
      shim->m_port = ntohs(bound.sin6_port);
  } else {
    shim->m_port = PortOfSocket(shim->m_outer);
  }
  auto host = std::make_unique<Remote>();
  host->inner = OpenLoopback();
  host->innerPort = PortOfSocket(host->inner);
  if (host->inner == ENET_SOCKET_NULL || host->innerPort == 0) {
    error = "could not create a UDP socket";
    return nullptr;
  }
  shim->m_target.host = Loopback();
  shim->m_target.port = host->innerPort;
  shim->m_remotes.push_back(std::move(host));
  shim->m_startMs = shim->m_helloMs = enet_time_get();
  shim->m_ephemeral = KeyPairOf(RandomKey());
  shim->m_state = options.seal ? SealState::Handshaking : SealState::Plain;
  if (remote)
    shim->SetRemote(*remote);
  return shim;
}

SealShim::~SealShim() {
  for (auto &remote : m_remotes)
    if (remote->inner != ENET_SOCKET_NULL)
      enet_socket_destroy(remote->inner);
  if (m_outer != ENET_SOCKET_NULL)
    enet_socket_destroy(m_outer);
}

void SealShim::SetRemote(const WireAddress &remote) {
  if (m_host || m_remotes.empty())
    return;
  m_remotes.front()->address = Normal(remote);
  m_haveRemote = true;
  m_startMs = enet_time_get();
  if (m_state == SealState::Handshaking) {
    const auto hello = SealHello(m_ephemeral);
    SendWire(m_remotes.front()->address, hello.data(), hello.size());
    m_extraOut += hello.size();
    m_helloMs = m_startMs;
  }
}

ENetAddress SealShim::OuterAddress() const {
  ENetAddress address{};
  address.host = Loopback();
  address.port = m_port;
  return address;
}

std::vector<ENetSocket> SealShim::Sockets() const {
  std::vector<ENetSocket> sockets{m_outer};
  for (const auto &remote : m_remotes)
    sockets.push_back(remote->inner);
  return sockets;
}

void SealShim::SendWire(const WireAddress &to, const std::uint8_t *data, std::size_t size) {
  WireAddress target = to;
  // A dual-stack socket speaks IPv4 through IPv4-mapped addresses.
  if (m_dualStack && FamilyOf(to) == AF_INET)
    target = Mapped(to);
  else if (!m_dualStack && FamilyOf(to) == AF_INET6)
    return; // (an IPv6 remote on an IPv4 socket: unreachable)
  sendto(m_outer, reinterpret_cast<const char *>(data), static_cast<int>(size), 0,
         reinterpret_cast<const sockaddr *>(target.bytes.data()),
         static_cast<socklen_t>(target.size));
}

void SealShim::ToNetwork(const Remote &remote, const std::uint8_t *data, std::size_t size) {
  if (remote.state == SealState::Plain) {
    SendWire(remote.address, data, size);
    return;
  }
  if (remote.state != SealState::Sealed || !remote.sealer)
    return;
  const auto sealed = remote.sealer->Seal(std::span(data, size));
  if (sealed.empty())
    return;
  std::uint8_t out[kMaxDatagram + kShimOverhead];
  if (sealed.size() + 1 > sizeof out)
    return;
  out[0] = kSealedTag;
  std::memcpy(out + 1, sealed.data(), sealed.size());
  SendWire(remote.address, out, sealed.size() + 1);
  m_extraOut += kShimOverhead;
}

void SealShim::Sealed(Remote &remote, const SealKeys &keys) {
  remote.state = SealState::Sealed;
  remote.sealer = std::make_unique<Sealer>(keys.send);
  remote.opener = std::make_unique<Opener>(keys.receive);
}

SealShim::Remote *SealShim::NewRemote(const WireAddress &address, enet_uint32 now) {
  // Forgotten: the silent ones; past the cap, the one silent the longest.
  std::erase_if(m_remotes, [&](const std::unique_ptr<Remote> &remote) {
    if (Since(now, remote->heardMs) < kForgetMs)
      return false;
    enet_socket_destroy(remote->inner);
    return true;
  });
  if (m_remotes.size() >= kMaxRemotes) {
    const auto oldest = std::ranges::max_element(
        m_remotes, {}, [&](const auto &remote) { return Since(now, remote->heardMs); });
    enet_socket_destroy((*oldest)->inner);
    m_remotes.erase(oldest);
  }
  auto remote = std::make_unique<Remote>();
  remote->address = address;
  remote->inner = OpenLoopback();
  remote->innerPort = PortOfSocket(remote->inner);
  remote->heardMs = now;
  if (remote->inner == ENET_SOCKET_NULL || remote->innerPort == 0) {
    if (remote->inner != ENET_SOCKET_NULL)
      enet_socket_destroy(remote->inner);
    return nullptr;
  }
  m_remotes.push_back(std::move(remote));
  return m_remotes.back().get();
}

void SealShim::HostDatagram(const WireAddress &from, const std::uint8_t *data, std::size_t size,
                            enet_uint32 now) {
  const auto found =
      std::ranges::find_if(m_remotes, [&](const auto &remote) { return remote->address == from; });
  Remote *remote = found == m_remotes.end() ? nullptr : found->get();
  if (size == kSealHelloSize && data[0] == 't') {
    if (!m_options.seal)
      return; // (sealing off: a hello is no ENet datagram either)
    if (remote && remote->state == SealState::Sealed &&
        std::equal(remote->hello.begin(), remote->hello.end(), data)) {
      SendWire(from, remote->reply.data(), remote->reply.size()); // a resend
      m_extraOut += kSealReplySize;
      m_extraIn += kSealHelloSize;
      return;
    }
    const auto answer =
        AnswerSealHello(m_options.own, KeyPairOf(RandomKey()), std::span(data, size));
    if (!answer)
      return;
    if (!remote && !(remote = NewRemote(from, now)))
      return;
    // A new hello from a known address: its game joined again, new keys.
    Sealed(*remote, answer->keys);
    std::copy_n(data, kSealHelloSize, remote->hello.begin());
    remote->reply = answer->reply;
    remote->heardMs = now;
    SendWire(from, remote->reply.data(), remote->reply.size());
    m_extraOut += kSealReplySize;
    m_extraIn += kSealHelloSize;
    return;
  }
  if (size > 0 && data[0] == kSealedTag) {
    if (!remote || remote->state != SealState::Sealed)
      return;
    const auto plain = remote->opener->Open(std::span(data + 1, size - 1));
    if (!plain)
      return;
    remote->heardMs = now;
    m_extraIn += kShimOverhead;
    SendLocal(remote->inner, m_enet, plain->data(), plain->size());
    return;
  }
  // ENet's own: a game that does not seal (never once sealed: no downgrade).
  if (remote && remote->state != SealState::Plain)
    return;
  if (!remote) {
    if (!m_options.allowPlain && m_options.seal)
      return;
    if (!(remote = NewRemote(from, now)))
      return;
    remote->state = SealState::Plain;
  }
  remote->heardMs = now;
  SendLocal(remote->inner, m_enet, data, size);
}

void SealShim::GuestDatagram(const std::uint8_t *data, std::size_t size, enet_uint32 now) {
  auto &host = *m_remotes.front();
  if (size == kSealReplySize && data[0] == 't') {
    if (m_state != SealState::Handshaking)
      return; // (a repeat of the reply: our resend crossed it)
    const auto accepted = ReadSealReply(m_ephemeral, std::span(data, size), std::nullopt);
    if (!accepted)
      return; // not our hello's, or forged: ignored
    host.heardMs = now;
    m_extraIn += kSealReplySize;
    if (m_options.pinned && accepted->hostStatic != *m_options.pinned) {
      m_state = SealState::Refused;
      m_hostStatic = accepted->hostStatic;
      m_pending.clear();
      return;
    }
    m_hostStatic = accepted->hostStatic;
    Sealed(host, accepted->keys);
    m_state = SealState::Sealed;
    for (const auto &datagram : m_pending)
      ToNetwork(host, datagram.data(), datagram.size());
    m_pending.clear();
    return;
  }
  if (size > 0 && data[0] == kSealedTag) {
    if (m_state != SealState::Sealed)
      return;
    const auto plain = host.opener->Open(std::span(data + 1, size - 1));
    if (!plain)
      return;
    host.heardMs = now;
    m_extraIn += kShimOverhead;
    SendLocal(host.inner, m_enet, plain->data(), plain->size());
    return;
  }
  // ENet's own: the host does not seal.
  if (m_state == SealState::Handshaking && m_options.allowPlain && !m_options.pinned) {
    m_state = SealState::Plain;
    host.state = SealState::Plain;
    for (const auto &datagram : m_pending)
      ToNetwork(host, datagram.data(), datagram.size());
    m_pending.clear();
  }
  if (m_state != SealState::Plain)
    return;
  host.heardMs = now;
  SendLocal(host.inner, m_enet, data, size);
}

void SealShim::FromNetwork(const WireAddress &from, const std::uint8_t *data, std::size_t size,
                           enet_uint32 now) {
  if (m_host) {
    HostDatagram(from, data, size, now);
    return;
  }
  if (m_haveRemote && from == m_remotes.front()->address)
    GuestDatagram(data, size, now);
}

void SealShim::GuestTimers(enet_uint32 now) {
  if (m_state != SealState::Handshaking || !m_haveRemote)
    return;
  auto &host = *m_remotes.front();
  if (m_options.allowPlain && !m_options.pinned && Since(now, m_startMs) >= m_options.handshakeMs) {
    // No answer to the hello: a game that does not seal, or seal = off.
    m_state = SealState::Plain;
    host.state = SealState::Plain;
    for (const auto &datagram : m_pending)
      ToNetwork(host, datagram.data(), datagram.size());
    m_pending.clear();
    return;
  }
  if (Since(now, m_helloMs) >= kHelloEveryMs) {
    m_helloMs = now;
    const auto hello = SealHello(m_ephemeral);
    SendWire(host.address, hello.data(), hello.size());
    m_extraOut += hello.size();
  }
}

void SealShim::Pump() {
  const auto now = enet_time_get();
  std::uint8_t buffer[kMaxDatagram + kShimOverhead];
  for (int i = 0; i < 256; ++i) {
    sockaddr_storage from{};
    socklen_t fromSize = sizeof from;
    const auto got = recvfrom(m_outer, reinterpret_cast<char *>(buffer), sizeof buffer, 0,
                              reinterpret_cast<sockaddr *>(&from), &fromSize);
    if (got < 0) {
#ifdef _WIN32
      const int code = WSAGetLastError();
      if (code == WSAEWOULDBLOCK)
        break;
      continue; // a port-unreachable report, a datagram cut: skipped
#else
      break;
#endif
    }
    if (static_cast<std::size_t>(fromSize) > sizeof(WireAddress::bytes))
      continue;
    WireAddress address;
    std::memcpy(address.bytes.data(), &from, fromSize);
    address.size = static_cast<std::uint32_t>(fromSize);
    FromNetwork(Normal(address), buffer, static_cast<std::size_t>(got), now);
  }
  for (auto &remote : m_remotes) {
    for (int i = 0; i < 256; ++i) {
      ENetAddress from{};
      const auto size = ReceiveLocal(remote->inner, from, buffer, kMaxDatagram);
      if (size == 0)
        break;
      if (!Same(from, m_enet))
        continue; // only our own ENet speaks through the shim
      if (!m_host && m_state == SealState::Handshaking) {
        if (m_pending.size() < kMaxPending)
          m_pending.emplace_back(buffer, buffer + size);
        continue;
      }
      if (!m_host && m_state == SealState::Refused)
        continue;
      ToNetwork(*remote, buffer, size);
    }
  }
  if (!m_host)
    GuestTimers(now);
}

std::optional<WireAddress> SealShim::RemoteOf(const ENetAddress &inner) const {
  if (inner.host != Loopback())
    return std::nullopt;
  for (const auto &remote : m_remotes)
    if (remote->innerPort == inner.port)
      return remote->address;
  return std::nullopt;
}

std::optional<SealState> SealShim::StateOf(const ENetAddress &inner) const {
  if (inner.host != Loopback())
    return std::nullopt;
  for (const auto &remote : m_remotes)
    if (remote->innerPort == inner.port)
      return m_host ? remote->state : m_state;
  return std::nullopt;
}
} // namespace tandem::net
