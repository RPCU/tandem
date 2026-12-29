#pragma once

// Reaching a session through tandem-relay (relay/, wire format in
// relay/internal/relay/wire.go) when NAT keeps the players apart. ENet never
// knows: the session runs a small UDP proxy on 127.0.0.1 that wraps what ENet
// sends for the relay and unwraps what the relay forwards (core/src/relay.cpp).
//
//   guest ENet -> 127.0.0.1:proxy -> relay -> host proxy, one socket per
//   relayed guest -> 127.0.0.1:port (host ENet, which also takes direct guests)
//
// Join codes: a host on a relay gets a short code naming its session (6
// characters of Crockford's base32, shown as "K7Q-2M9", valid 10 minutes,
// renewed when it expires); a guest trades it for the session's secret and
// joins with that, and joins again with the secret after the code expired.
//
// A relay may be one replica of a fleet (docs/relay.md): it then sends a
// client on to the replica holding its session or its code (one redirect at
// most). A relay that goes silent (restarted, or the path to it broke) is
// asked again every half second while the session holds its relayed players
// (RelayLink::kHoldMs): the host gets its session and code back, the guests
// their channels, and play goes on where it stopped.
//
// Direct paths (hole punching): once a guest is in through the relay, the
// relay tells it and its host each other's public address (as it sees
// them) and LAN address; both send punches from the socket they use for
// the relay, and once one is answered the proxy sends to the other side
// directly. ENet never knows: it still talks to the proxy on 127.0.0.1.
// The relay path stays registered, and takes the traffic back as soon as
// the direct one goes silent.

#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::net {
inline constexpr std::uint16_t kDefaultRelayPort = 27460;
inline constexpr std::size_t kJoinCodeSize = 6;
// A guest's link failed with these words: the relay has no session for its
// secret (ErrNoSession: the host left, or its game restarted with a new
// one). The plugin joins again by the host's ID or code, not by the secret.
inline constexpr std::string_view kRelayNoSession =
    "the session is not on the relay (the host left)";
// ...no relay answered it in time: the one that held the session may be gone
// for good, and the host on another (Rejoin).
inline constexpr std::string_view kRelaySilent = "the relay did not answer";
// ...and a join by a host ID refused: the host takes none (HostJoinable not
// set: invite only, or full).
inline constexpr std::string_view kRelayHostNotOpen =
    "the host is not open to a join by its ID (invite only, or full)";

using RelaySecret = std::array<std::uint8_t, 16>;
using RelayToken = std::array<std::uint8_t, 32>;
// Host IDs (relay/internal/relay/hostid.go): a host game's permanent random
// key, kept beside the plugin, and its ID (HostIdOf), which its guests are
// told: the relay finds the host's session by it (one-click rejoin, the
// online badge). Knowing the ID binds nothing: that takes the key.
using HostKey = std::array<std::uint8_t, 16>;
using HostId = std::array<std::uint8_t, 16>;
HostId HostIdOf(const HostKey &key);
// A guest's seat token (proto::Hello::seat), of the same key: the same after a
// crash, never 0, and neither the key nor the host ID is read from it.
std::uint64_t SeatTokenOf(const HostKey &key);
// An open host's kept-code secret (relay.KeepSecret): 14 bytes of SHA-256 of
// a label, its host key and its salt. With it, a host with no relay token
// keeps its join code across sessions (RegisterHostOpenKeep, relay.md "Kept
// codes"); only the key's holder has it.
using KeepSecret = std::array<std::uint8_t, 14>;
KeepSecret KeepSecretOf(const HostKey &key, std::uint32_t salt);
// "00ff…" (32 hex digits) and back.
std::string HostIdText(const HostId &id);
std::optional<HostId> ParseHostId(std::string_view hex);
// A host as the relay says it (relay.HostOffline, HostOnline, HostJoinable).
enum class HostPresence : std::uint8_t { Offline = 0, Online = 1, Joinable = 2, Unknown = 0xFF };
// Asks the relay at `address:port` about each host ID (QueryHost, following
// two redirects at most), waiting `timeoutMs` at most; Unknown for one it
// did not answer, and `why` (when given) says what stopped the lookup.
// Blocking: not for the net thread's loop.
std::vector<HostPresence> QueryHosts(const std::string &address, std::uint16_t port,
                                     const std::vector<HostId> &ids, std::uint32_t timeoutMs,
                                     std::string *why = nullptr);

// Whether a join code leads to a session, asked of each relay
// ("name[:port]") before anything loads for it: Found once one knows it,
// None when every one said it does not, Unknown when one did not answer or
// takes no more questions (`why` says it). It joins nothing; a code no relay
// knows counts as one of our source's failed lookups, as a join with it
// would. Blocking: not for the net thread's loop.
enum class CodeState : std::uint8_t { None = 0, Found = 1, Unknown = 2 };
CodeState CheckCode(const std::vector<std::string> &relays, std::string_view code,
                    std::uint32_t timeoutMs, std::string *why = nullptr);

// The lobby list (relay/internal/relay/lobby.go; docs/architecture/relay.md,
// "The lobby list"): what the host of a public session tells its relay
// (Announce, every refresh), and what the list shows of it. Nothing else
// is listed: a session is listed only when its player chose "public".
inline constexpr std::size_t kMaxListedName = 24; // bytes of UTF-8
struct RelayListing {
  bool expansion{}; // Phantom Liberty
  // Players in the session (the host with them), and the most it takes.
  std::uint8_t players{}, max{};
  std::uint16_t protocol{};
  std::array<std::uint8_t, 2> game{};    // the game's patch: 2.51 as {2, 51}
  std::array<std::uint8_t, 3> release{}; // tandem's: 0.4.0 as {0, 4, 0}
  std::string name;                      // the host's, kMaxListedName bytes at most
  bool operator==(const RelayListing &) const = default;
};
// One public session of the list: its join code (joined the usual way,
// JoinByCode), the relay's region label (its --region-name, else the
// relay's name as configured), and its listing.
struct ListedSession {
  std::string code;
  std::string region;
  RelayListing listing;
  bool operator==(const ListedSession &) const = default;
};
// Walks the lobby list of each relay ("name[:port]", the first and
// tandem.ini's others): every page of every replica and region it leads
// to (two redirects at most per page), `timeoutMs` in all; a session seen
// twice (two relays of one world) is kept once. `why` (when given) says
// what stopped a walk. Blocking: not for the net thread's loop.
std::vector<ListedSession> ListSessions(const std::vector<std::string> &relays,
                                        std::uint32_t timeoutMs, std::string *why = nullptr);
// The host's listing as its relay last answered it.
enum class ListedState : std::uint8_t {
  Off,     // private (not asked to list), or taken off
  Pending, // asked to list, not answered yet
  Listed,  // in the list (shown while the session has a join code)
  Refused, // the relay refused the listing (its name)
};

// A join code as a player typed it (any case, dashes and spaces, O for 0, I
// or L for 1) -> its 6 characters; nullopt when it is not a code. The relay
// applies the same rule (relay.NormalizeCode).
std::optional<std::string> NormalizeJoinCode(std::string_view text);
// "K7Q2M9" -> "K7Q-2M9", to show to players.
std::string DisplayJoinCode(std::string_view code);
// `text` when it is a join code and nothing else, written as one ("K7Q-2M9",
// its dash in place; spaces and line ends around it aside), as shown to
// players; "" for anything else. Stricter than NormalizeJoinCode, which
// takes any six-letter word: this one is read from a clipboard, and offered.
std::string CopiedJoinCode(std::string_view text);
// A host token as tandem-relay prints it: 64 hex digits.
std::optional<RelayToken> ParseRelayToken(std::string_view hex);
// "name[:port]" (default port kDefaultRelayPort); false when malformed.
bool ParseRelayAddress(std::string_view text, std::string &name, std::uint16_t &port);

// How long the session's side of the relay waits for things
// (docs/architecture/relay.md, "A relay that goes silent", "Direct
// paths"). The defaults are the game's; tests shorten them, as Timing does
// for the session.
struct RelayTimes {
  std::uint32_t chooseMs{1'000};         // a host with several relays: probed for this long
  std::uint32_t probeMs{1'000};          // registered and silent this long: asked again
  std::uint32_t idleProbeMs{5'000};      // the same, for a host with no relayed guest
  std::uint32_t lostAfterProbeMs{2'000}; // still silent this long after: lost (held)
  std::uint32_t holdMs{20'000};          // a lost relay waited for, its players held
  std::uint32_t punchMs{3'000};          // a direct path's punches, unanswered: given up
  std::uint32_t directSilentMs{1'500};   // a direct path silent this long: back on the relay
};

struct RelayOptions {
  std::string address;
  std::uint16_t port{kDefaultRelayPort};
  // More relays ("name[:port]", tandem.ini's `relay = a, b, c`): a host
  // registers on the one that answers its probe the soonest, a guest asks
  // each in turn for its code (the relays of one network send it on
  // themselves, across regions too).
  std::vector<std::string> more;
  // Host: one of the relay's host tokens (zeros for a relay open to any host).
  RelayToken token{};
  // Guest: the session's secret when known (joined before), else its code.
  // With both, a secret the relay no longer knows falls back to the code.
  std::optional<RelaySecret> secret;
  std::string code;
  // A direct path between host and guest, set up through the relay (hole
  // punching; tandem.ini's `direct = auto`): the relay path stays as the
  // fallback. False: always through the relay.
  bool direct{true};
  // Host: the code the relay derives from our token and `codeSalt` (the
  // same every session, while we are registered; tandem.ini's `code =
  // keep`), rather than a new one each session.
  bool keepCode{};
  std::uint32_t codeSalt{};
  // Host: our host key, its ID bound to the session (HostID, every refresh);
  // hostOpen: a guest may join by the ID (relay.FlagHostOpen). Guest: the
  // host's ID, joined by it (JoinHost) when there is no secret.
  std::optional<HostKey> hostKey;
  bool hostOpen{};
  std::optional<HostId> hostId;
  // Host: the secret of the session this one goes on from (its game crashed; a
  // changed address the link knows itself), told to our host ID's relay.
  // Guest: the one of the session it was in, said with hostId: a host not
  // open to its ID takes its own guests back by it. Never logged.
  std::optional<RelaySecret> was;
  // Host: a public session, listed in the lobby list (RelayLink::SetListing
  // changes it in a session); none: private.
  std::optional<RelayListing> listing;
  RelayTimes times;
  // Its name was looked up beforehand and not found (the plugin looks names
  // up off its net thread, tandem/lookup.hpp): the link fails at once with
  // these words, as on a lookup of its own ("unknown relay NAME"), and asks
  // nothing again. A host hosts on without it, its guests directly.
  std::string failed;
};

// A guest that was in the session joins it again by its secret, at the relay
// that held it (a secret does not say which of a fleet does). That relay may
// stay down: after its hold the host registers the same secret on another,
// which only its host ID or a word of that other relay's tells. So once it
// left kSilentTries tries in a row unanswered, the tries take turns: the
// secret asked of a configured relay (each in turn; the entrance of a fleet
// answers for one of its replicas that are up), the host by its ID, and the
// one that held it again. One question each, as any join. A relay that has the
// session still and a host that does not answer there (its game started again
// or its address changed: a new session, the old one kept for two minutes) is
// told by the host's ID too: every other try asks for it, the first
// after a loss too, at the relay that held the session, then at the configured
// ones in turn. The secret goes with the ID (RelayOptions::was), to those
// relays only, as in the tries by the secret.
class Rejoin {
public:
  static constexpr int kSilentTries = 2;
  // In the session: its secret, and where it is ("ip:port", "" not known).
  void Joined(const RelaySecret &secret, std::string at);
  bool Known() const { return m_secret.has_value(); }
  const std::optional<RelaySecret> &Secret() const { return m_secret; }
  // `configured` made this try's (unchanged when nothing is known).
  RelayOptions Next(RelayOptions configured, const std::optional<HostId> &host);
  // That try ended so. True: the session is dead, its secret forgotten (the
  // relay that held it answered that it has none; another's word is not).
  bool Ended(std::string_view why);

private:
  std::optional<RelaySecret> m_secret;
  std::string m_at;
  int m_absent{};     // tries in a row since the host did not answer
  int m_silent{};     // tries in a row since the relay went silent
  bool m_elsewhere{}; // the last try asked another than the one that held it
};

// What the relays saw of us (the connection check): how our NAT maps the
// socket we use for them.
enum class NatMapping : std::uint8_t {
  Unknown, // fewer than two relay ports answered
  Stable,  // the same public port for each: direct paths should work
  Varies,  // another port per destination (symmetric): relay only
};

struct RelayStatus {
  enum class State {
    Connecting, // registering (guest: resolving the code first; both: the
                // relay went silent and is asked again, `error` says so)
    Ready,      // registered: traffic flows
    Failed,     // `error` says why (a host keeps trying)
  };
  State state{State::Connecting};
  // Host: its session's join code ("" until the relay gave one).
  std::string code;
  std::uint32_t codeSecondsLeft{};
  std::string error;
  // The relay replica in use, "ip:port" (another than the one configured
  // after a redirect): a guest joins again there by the session's secret.
  std::string at;
  // Direct paths up (guest: 0 or 1, to the host; host: its guests'): their
  // traffic skips the relay.
  std::uint32_t direct{};
  // Host: `code` is our kept one (it lives while we are registered), and
  // the salt it came from (the "new code" action changes it: save it).
  bool codeKept{};
  std::uint32_t codeSalt{};
  // The connection check: our public address as the relay sees it ("ip:port"),
  // whether its port is our socket's own, and our NAT's mapping.
  std::string publicAddress;
  bool portKept{};
  NatMapping nat{NatMapping::Unknown};
  // Host: our host ID's binding, as the relay last answered it.
  HostPresence hostBound{HostPresence::Unknown};
  // Host: our session in the lobby list.
  ListedState listed{ListedState::Off};

  bool operator==(const RelayStatus &) const = default;
};

// What the connection check says of direct paths: "direct" (likely to
// work), "relay" (our NAT maps each destination apart: relay only), ""
// (not known yet).
std::string_view DirectOutlook(const RelayStatus &status);
} // namespace tandem::net
