#pragma once

// The socket shim under ENet (session.md, "Encryption and IPv6"): ENet binds
// 127.0.0.1 and the shim owns the socket on the network, dual-stack (IPv6
// with IPv4-mapped addresses), so ENet, IPv4 only, reaches IPv6 players. Each
// remote address is a socket of the shim's on 127.0.0.1 that ENet sees as the
// peer. On the wire, a datagram is a handshake's (tandem/seal.hpp: "tsl"...),
// a sealed one (kSealedTag, then the seal) or, from and to a game that does
// not seal (an older build, or `seal = off`), ENet's own as it is.
// Single-threaded, non-blocking: the session pumps it around each ENet
// service, as it does RelayLink.

#include "tandem/seal.hpp"

#include <enet/enet.h>

#include <array>
#include <cstdint>
#include <deque>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace tandem::net {
// A sealed datagram's first byte. ENet's own first byte is its peer ID's
// high bits with its flags (a peer ID under 256 here: 0x0?, 0x1?.. 0xF?
// with a low nibble 0 or 0xF), and a handshake's is 't': none is 0x03.
inline constexpr std::uint8_t kSealedTag = 0x03;
// What a sealed datagram adds to ENet's: the tag and the seal's overhead.
inline constexpr std::size_t kShimOverhead = 1 + kSealOverhead;

// An address on the network, IPv4 or IPv6 (a sockaddr's bytes).
struct WireAddress {
  std::array<std::uint8_t, 28> bytes{}; // sockaddr_in or sockaddr_in6
  std::uint32_t size{};
  bool operator==(const WireAddress &) const = default;
  bool operator<(const WireAddress &other) const { return bytes < other.bytes; }
};

// "203.0.113.4:27450", "[2001:db8::1]:27450" (an IPv4-mapped one as IPv4).
std::string TextOf(const WireAddress &address);
// The address as ENet's (IPv4, or IPv4-mapped IPv6); none for IPv6.
std::optional<ENetAddress> Ipv4Of(const WireAddress &address);
WireAddress WireOf(const ENetAddress &address);
// A host name or an address (IPv4 first, then IPv6) on `port`.
std::optional<WireAddress> Resolve(const std::string &name, std::uint16_t port);

class SealShim {
public:
  // Host: the network socket on `port` (all interfaces; IPv6 too when the
  // system has it), datagrams for ENet sent to `enet` (its 127.0.0.1
  // address). Null (and `error`) when the port cannot be bound.
  static std::unique_ptr<SealShim> Host(std::uint16_t port, ENetAddress enet,
                                        const SealOptions &options, std::string &error);
  // Guest: ENet (bound to `enet` on 127.0.0.1) connects to Target(). The
  // network socket is on all interfaces, or on 127.0.0.1 (`loopback`: the
  // relay's proxy is there; SetRemote once it is known).
  static std::unique_ptr<SealShim> Guest(std::optional<WireAddress> remote, ENetAddress enet,
                                         bool loopback, const SealOptions &options,
                                         std::string &error);
  ~SealShim();
  SealShim(const SealShim &) = delete;
  SealShim &operator=(const SealShim &) = delete;

  // Moves what is waiting both ways, says the hello again while it waits.
  void Pump();
  // The shim's sockets, for a select beside ENet's.
  std::vector<ENetSocket> Sockets() const;

  // Guest: where ENet connects (127.0.0.1), and the remote (set later for
  // a relay's proxy).
  ENetAddress Target() const { return m_target; }
  void SetRemote(const WireAddress &remote);
  SealState State() const { return m_state; }
  // Guest: the host's static key, once its reply proved it.
  std::optional<Key32> HostStatic() const { return m_hostStatic; }
  // Host: the remote ENet's peer at `inner` (one of the shim's 127.0.0.1
  // sockets) stands for, and whether it seals.
  std::optional<WireAddress> RemoteOf(const ENetAddress &inner) const;
  std::optional<SealState> StateOf(const ENetAddress &inner) const;
  // The network socket's port and address (guest on loopback: what the
  // relay's proxy hears from).
  std::uint16_t Port() const { return m_port; }
  ENetAddress OuterAddress() const;
  // IPv6 as well as IPv4 (a dual-stack socket).
  bool DualStack() const { return m_dualStack; }
  // The bytes the shim put on the wire beyond ENet's datagrams (each
  // seal's overhead, the handshakes), sent and received, since the last
  // call: the session's traffic counts them.
  std::pair<std::uint64_t, std::uint64_t> TakeExtraBytes() {
    return {std::exchange(m_extraOut, 0), std::exchange(m_extraIn, 0)};
  }

  static constexpr std::size_t kMaxRemotes = 32;
  static constexpr enet_uint32 kForgetMs = 60'000;
  static constexpr std::size_t kMaxPending = 32;
  static constexpr enet_uint32 kHelloEveryMs = 250;

private:
  struct Remote {
    WireAddress address;
    ENetSocket inner{ENET_SOCKET_NULL};
    std::uint16_t innerPort{};
    SealState state{SealState::Plain};
    std::unique_ptr<Sealer> sealer;
    std::unique_ptr<Opener> opener;
    // Host: the hello answered and its reply, said again to a resend.
    std::array<std::uint8_t, kSealHelloSize> hello{};
    std::array<std::uint8_t, kSealReplySize> reply{};
    enet_uint32 heardMs{};
  };

  SealShim(const SealOptions &options) : m_options(options) {}
  void FromNetwork(const WireAddress &from, const std::uint8_t *data, std::size_t size,
                   enet_uint32 now);
  void HostDatagram(const WireAddress &from, const std::uint8_t *data, std::size_t size,
                    enet_uint32 now);
  void GuestDatagram(const std::uint8_t *data, std::size_t size, enet_uint32 now);
  Remote *NewRemote(const WireAddress &address, enet_uint32 now);
  void ToNetwork(const Remote &remote, const std::uint8_t *data, std::size_t size);
  void SendWire(const WireAddress &to, const std::uint8_t *data, std::size_t size);
  void GuestTimers(enet_uint32 now);
  void Sealed(Remote &remote, const SealKeys &keys);

  SealOptions m_options;
  bool m_host{};
  ENetSocket m_outer{ENET_SOCKET_NULL};
  bool m_dualStack{};
  std::uint16_t m_port{};
  ENetAddress m_enet{};
  // Host: every remote heard from. Guest: one, the host.
  std::vector<std::unique_ptr<Remote>> m_remotes;
  // Guest.
  ENetAddress m_target{};
  bool m_haveRemote{};
  SealState m_state{SealState::Handshaking};
  KeyPair m_ephemeral{};
  std::optional<Key32> m_hostStatic;
  enet_uint32 m_startMs{}, m_helloMs{};
  std::deque<std::vector<std::uint8_t>> m_pending;
  std::uint64_t m_extraOut{}, m_extraIn{};
};
} // namespace tandem::net
