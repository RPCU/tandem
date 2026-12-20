#pragma once

// One end of a connection over ENet: a host listening for guests, or a guest
// connected to a host. Single-threaded: call Poll() regularly from one thread
// (the plugin runs it on its network thread, the mock player in its main loop).

#include "tandem/net_traffic.hpp"
#include "tandem/protocol.hpp"
#include "tandem/relay.hpp"
#include "tandem/seal.hpp"

#include <chrono>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::net {
// Microseconds on a steady clock: only differences and the synced host offset
// matter.
std::uint64_t NowUs();

// A replay's own clock (tandem/trace.hpp): NowUs() on this thread reads
// `source` (each reading the game's did, in order) until it is set back to
// nullptr. Other threads keep the real one.
class ClockSource {
public:
  virtual ~ClockSource() = default;
  virtual std::uint64_t Now() = 0;  // the next reading
  virtual std::uint64_t Peek() = 0; // the last, without taking one
};
void SetThreadClock(ClockSource *source);
// A recording's (tandem/trace.hpp): every NowUs() on this thread is also
// pushed into `sink` until it is set back to nullptr.
void SetThreadReadings(std::vector<std::uint64_t> *sink);
// The clock for those that watch (a referee, a recorder, an offline
// session): neither taken from a replay's readings nor recorded.
std::uint64_t PeekNowUs();

// Stable while the peer is connected; 1-based so 0 means "none".
using PeerId = std::uint32_t;

// A connection that acknowledges nothing for this long is dead: its process
// crashed or was killed, or its network is gone. ENet pings an idle peer every
// tenth of it, so a live one is heard from well within it, and a hiccup of a
// second or two passes.
inline constexpr std::chrono::milliseconds kDefaultTimeout{5'000};

struct Event {
  enum class Kind {
    Connected,
    Disconnected,
    Received,
    // A packet that does not decode: another protocol version or garbage.
    Malformed,
  };

  Kind kind{};
  PeerId peer{};
  std::optional<proto::Message> message;
  // Disconnected while connecting through the relay: why it failed.
  std::string reason;
  // Malformed: the packet is a tandem Hello of this protocol version (one
  // whose layout this build cannot decode).
  std::optional<std::uint16_t> helloVersion;
};

// A guest refused its host: the host's static key is not the one pinned for
// it (SealOptions::pinned): another game at that address, or one that made
// a new key (reinstalled); forgotten in the co-op menu.
inline constexpr std::string_view kSealKeyChanged =
    "the host's game has another key than the one this game knows for it";

// A peer's sealing (SealOf).
struct PeerSeal {
  SealState state{SealState::Plain};
  // Guest: the host's static key, once its reply proved it.
  std::optional<Key32> hostStatic;
  // Where it is on the network ("203.0.113.4:27450", "[2001:db8::1]:27450").
  std::string address;
};

struct Stats {
  std::uint32_t rttMs{};
  std::uint32_t rttVarianceMs{};
  float packetLoss{}; // 0..1
  // Since the peer last acknowledged anything (ENet pings an idle peer).
  std::uint32_t quietMs{};
};

class Session {
public:
  // `maxConnections` counts connections, welcomed or not: room for a
  // returning player or one to tell the session is full is the caller's.
  // `timeout`: see kDefaultTimeout (tests shorten it). With `relay`, the
  // session is also open through that relay (tandem/relay.hpp), for guests
  // that cannot reach `port`; a relay that fails leaves direct guests be.
  // With `seal`, through the socket shim (seal_shim.hpp): IPv6 as well as
  // IPv4, and each guest sealed (or unsealed, a game that does not seal).
  static std::unique_ptr<Session> Listen(std::uint16_t port, std::size_t maxConnections,
                                         std::string &error,
                                         std::chrono::milliseconds timeout = kDefaultTimeout,
                                         const RelayOptions *relay = nullptr,
                                         const SealOptions *seal = nullptr);
  // A host that does not answer within `connectTimeout` (0: `timeout`) is
  // reported Disconnected.
  // With `seal`: through the shim (the host may be an IPv6 address or name),
  // the handshake first; a host whose key is not the pinned one is reported
  // Disconnected with kSealKeyChanged.
  static std::unique_ptr<Session> Connect(const std::string &host, std::uint16_t port,
                                          std::string &error,
                                          std::chrono::milliseconds timeout = kDefaultTimeout,
                                          std::chrono::milliseconds connectTimeout = {},
                                          const SealOptions *seal = nullptr);
  // The host of a session on a relay, by its secret or join code. Reported
  // Disconnected, with a reason, when the relay refuses or does not answer;
  // the relay and then the host each get `timeout` to answer.
  // Whether a host at `host:port` answers an ENet connect within `timeout`
  // (the co-op menu's online state of a host joined by address; blocking,
  // off the game thread). Nothing is said: the host sees a connection that
  // closes before its Hello. Through the shim: a host that seals or not, on
  // IPv4 or IPv6.
  static bool Probe(const std::string &host, std::uint16_t port, std::chrono::milliseconds timeout);
  static std::unique_ptr<Session> ConnectRelay(const RelayOptions &relay, std::string &error,
                                               std::chrono::milliseconds timeout = kDefaultTimeout,
                                               const SealOptions *seal = nullptr);

  // No socket (a trace's replay, tandem/trace.hpp): Poll() hands out what
  // Inject() queued (a Connected peer is connected until its Disconnected
  // is handed out), what is sent is kept for TakeSent(). Stats are a quiet
  // link's (quietMs since the peer was last heard).
  static std::unique_ptr<Session> Offline(bool host);
  void Inject(Event event);
  struct Sent {
    PeerId peer{};
    proto::Message message;
  };
  std::vector<Sent> TakeSent();

  ~Session();
  Session(const Session &) = delete;
  Session &operator=(const Session &) = delete;

  // Services the connection, waiting up to `timeout` for the first event. A
  // peer silent for longer than the session's timeout is dropped and
  // reported Disconnected, like one ENet timed out.
  std::vector<Event> Poll(std::chrono::milliseconds timeout = std::chrono::milliseconds{0});

  bool Send(PeerId peer, const proto::Message &message);
  void Broadcast(const proto::Message &message, PeerId except = 0);
  // Bytes as they are, reliably, on the event channel: what a build with
  // another protocol would send (tests).
  bool SendBytes(PeerId peer, std::span<const std::byte> bytes);
  // A goodbye, once what was sent to the peer has arrived; it is reported
  // Disconnected when done.
  void Disconnect(PeerId peer);
  // At once, with no Disconnected event: for a connection replaced by another.
  void Drop(PeerId peer);
  void Flush();

  std::optional<Stats> StatsOf(PeerId peer) const;
  // Through the shim: the peer's sealing; none without the shim.
  std::optional<PeerSeal> SealOf(PeerId peer) const;
  // Everything sent and received since the session began (tandem/net_traffic.hpp).
  Traffic TrafficSoFar() const;
  std::vector<PeerId> Peers() const;
  bool IsHost() const { return m_isHost; }
  // The UDP port the socket is bound to (Listen on port 0 picks a free one).
  std::uint16_t LocalPort() const;

  // The relay link, if the session has one (host: its join code).
  std::optional<RelayStatus> Relay() const;
  // Guest through a relay: the session's secret, to join again without the
  // code once it expired.
  std::optional<RelaySecret> RelaySessionSecret() const;
  // Direct paths through the relay's introductions (hole punching) on or
  // off; off sends everything back through the relay at once.
  void SetDirect(bool on);
  // Host on a relay: another join code (a kept one: its next salt).
  void NewRelayCode();

private:
  struct Impl;
  struct OfflineWire;
  Session(std::unique_ptr<Impl> impl, bool isHost);

  std::unique_ptr<Impl> m_impl;
  bool m_isHost{};
};
} // namespace tandem::net
