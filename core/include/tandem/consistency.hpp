#pragma once

// Keeping every game's copy of the shared state the same (docs/architecture/consistency.md,
// "Consistency"): the digests the host sends and the guests check, the
// guest's decision to ask for a domain again, notices that never spam,
// time-sensitive events that go stale, and the faults tests inject.
//
// Platform-independent: the endpoint uses it on both sides, the plugin and
// the mock player on top of it.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::consistency {
// FNV-1a over explicit field values (never a struct's bytes: padding).
class Hasher {
public:
  Hasher &Add(std::uint64_t value);
  Hasher &Add(float value);
  Hasher &Add(std::string_view text);
  std::uint32_t Value() const { return m_hash; }

private:
  void Byte(std::uint8_t byte);
  std::uint32_t m_hash{2166136261u};
};

// Diagnostics (tandem-peer trace-digests): while a Trail lives, each value
// any Hasher on this thread adds is written down, in order, so two digests
// that differ show where.
class Trail {
public:
  Trail();
  ~Trail();
  Trail(const Trail &) = delete;
  Trail &operator=(const Trail &) = delete;
  std::vector<std::string> Take() { return std::move(m_values); }

private:
  friend class Hasher;
  std::vector<std::string> m_values;
  Trail *m_outer{};
};

// Each domain's hash, the same on the host (its record) and on a guest (what
// it received). Positions are left out: they are state, newest wins.
std::uint32_t WorldDigest(const std::optional<proto::World> &world,
                          const std::optional<proto::Difficulty> &difficulty = std::nullopt,
                          const std::optional<proto::Rules> &rules = std::nullopt);
// `holds`: who holds which NPC (grapples, carried bodies). `owners`: who runs
// each NPC, where it is not the game that announced it (regions.hpp). With
// `only`, the NPCs it accepts (id, owner) and no others: a guest is sent, and
// hashes, the NPCs of the owners it is linked with. `scales`: how many
// players each NPC is scaled for (NpcScale: the armour a proxy computes a
// hit against); one never said counts as alone. `bosses`: each boss's
// scripted state (BossState: its effects and weak spots; its health is
// NpcHealth's to say). `attitudes`: each NPC's attitude to each V
// (NpcAttitude), as its owner said it. `rarities`: each NPC's rarity and the
// defences it scales (NpcRarity), the same.
using NpcFilter = std::function<bool(proto::NpcId, proto::PlayerId)>;
std::uint32_t NpcDigest(const std::map<proto::NpcId, proto::NpcSpawn> &npcs,
                        const std::map<proto::NpcId, proto::NpcHealth> &health,
                        const std::map<proto::NpcId, proto::NpcHold> &holds = {},
                        const std::map<proto::NpcId, proto::PlayerId> &owners = {},
                        const NpcFilter &only = {}, std::uint16_t *count = nullptr,
                        const std::map<proto::NpcId, proto::NpcScale> *scales = nullptr,
                        const std::map<proto::NpcId, proto::BossState> *bosses = nullptr,
                        const std::map<proto::NpcId, proto::NpcAttitude> *attitudes = nullptr,
                        const std::map<proto::NpcId, proto::NpcRarity> *rarities = nullptr);
// The shared world vehicles and how each stands (part of the NPC domain: a
// difference is resynced with it).
// `owners` and `only` as for NpcDigest (the owner of a vehicle with none
// listed is its id's, proto::TrafficOwner); `count`, how many were hashed.
using TrafficFilter = std::function<bool(proto::TrafficId, proto::PlayerId)>;
std::uint32_t TrafficDigest(const std::map<proto::TrafficId, proto::TrafficSpawn> &traffic,
                            const std::map<proto::TrafficId, proto::TrafficStatus> &status,
                            const std::map<proto::TrafficId, proto::PlayerId> &owners = {},
                            const TrafficFilter &only = {}, std::uint16_t *count = nullptr);

// The players as `self` sees them: everyone's look, held items, seat, radio,
// stealth, pause menu and time ability but its own (a game is never sent
// its own back), and the whole roster.
struct PlayersView {
  const std::map<proto::PlayerId, proto::PlayerInfo> &roster;
  const std::map<proto::PlayerId, proto::Appearance> &appearances;
  const std::map<proto::PlayerId, proto::Held> &held;
  const std::map<proto::PlayerId, proto::Seat> &seats;
  const std::map<proto::PlayerId, proto::VehicleRadio> &radios;
  const std::map<proto::PlayerId, proto::Stealth> &stealth;
  const std::set<proto::PlayerId> &paused;
  const std::map<proto::PlayerId, proto::TimeEffect> &time;
  // Who is down or out (a V that is up counts like one never heard of).
  const std::map<proto::PlayerId, proto::Vitals> &lives;
  // Who is in another world (a V in the city counts like one never heard of).
  const std::map<proto::PlayerId, proto::Elsewhere> &elsewhere;
  // Who is wanted (a V with no heat counts like one never heard of).
  const std::map<proto::PlayerId, proto::Heat> &heat;
  // Who is busy (a V doing nothing counts like one never heard of).
  const std::map<proto::PlayerId, proto::Activity> &activities;
  // Comms (docs/architecture/comms.md): each player's link consent and
  // waypoint (none given: not hashed).
  const std::map<proto::PlayerId, proto::Link> *links = nullptr;
  const std::map<proto::PlayerId, proto::Waypoint> *waypoints = nullptr;
  // Who is linked with whom (Regions.pairs: regions.md): the same for every
  // player. A lost Regions is otherwise never sent again until links change,
  // and an owner that believes it is linked with nobody sends no NPC states.
  const std::vector<proto::PlayerId> *regionPairs = nullptr;
};
std::uint32_t PlayersDigest(const PlayersView &players, proto::PlayerId self);

// The domains (kDomain* bits) where two digests differ.
std::uint8_t Differences(const proto::Digest &a, const proto::Digest &b);

// Guest: when to ask the host for a domain again. A domain must differ in
// two digests in a row (the first may have raced a large transfer on the
// bulk channel, e.g. the journal snapshot at join), and is asked for at most
// once per cooldown.
class Checker {
public:
  explicit Checker(std::uint64_t cooldownUs = 5'000'000) : m_cooldownUs(cooldownUs) {}
  // The host's digest and ours at the same point of the stream: the domains
  // to ask for now (0: none).
  std::uint8_t Compare(const proto::Digest &host, const proto::Digest &ours, std::uint64_t nowUs);
  std::uint32_t Mismatches() const { return m_mismatches; }
  std::uint32_t Requests() const { return m_requests; }

private:
  std::uint64_t m_cooldownUs;
  std::uint8_t m_last{};
  std::array<std::uint64_t, 4> m_askedUs{};
  std::uint32_t m_mismatches{}, m_requests{};
};

// Something worth telling the player (a resync, a lost host), at most once
// per `gapUs` for each key: subtle, never spam.
class NoticeGate {
public:
  bool Allow(std::string_view key, std::uint64_t nowUs, std::uint64_t gapUs);

private:
  std::map<std::string, std::uint64_t, std::less<>> m_lastUs;
};

// A time-sensitive event (a hit on our V, a shot to draw), kept with when it
// was made (DealtHereUs), or arrived when it does not say: after a loading screen or a stall it is
// worth nothing, and applying a pile of them at once would be wrong (every queued hit at once).
template <class T> struct Timed {
  T value;
  std::uint64_t atUs{};
};
// Keeps the events younger than `maxAgeUs` at `nowUs`, in order; returns how
// many went.
template <class T>
std::size_t DropStale(std::vector<Timed<T>> &items, std::uint64_t nowUs, std::uint64_t maxAgeUs) {
  const auto before = items.size();
  std::erase_if(items, [&](const Timed<T> &item) {
    return nowUs > item.atUs && nowUs - item.atUs > maxAgeUs;
  });
  return before - items.size();
}

// The host time a one-shot with an age limit was made at (its timeUs), or
// none for any other message. The endpoint stamps one that says none as it
// first sends it (StampDealt); a relay passes it as it is.
const std::uint64_t *DealtAt(const proto::Message &message);
void StampDealt(proto::Message &message, std::uint64_t hostNowUs);
// ...on our own clock (what DropStale and the queues count in): a hit a cut
// link held for 5 s is 5 s old as it arrives. One made ahead of our idea of
// the host's clock, or with no time, is made now. Never 0, which the queues
// read as no time: one older than this machine's clock stays the oldest.
constexpr std::uint64_t DealtHereUs(std::uint64_t timeUs, std::uint64_t hostNowUs,
                                    std::uint64_t nowUs) {
  if (timeUs == 0 || timeUs >= hostNowUs)
    return nowUs;
  const auto age = hostNowUs - timeUs;
  return age < nowUs ? nowUs - age : 1;
}
// A hit on a V older than this is not applied.
inline constexpr std::uint64_t kPlayerHitMaxAgeUs = 1'500'000;

// A queue the game thread drains (net thread -> scripts): may an event go
// in at `depth`? Its cap (`cap`) bounds a queue nobody takes; under it,
// always. Past it, up to kHeldFactor times the cap, while the game still
// takes them: its last script tick within kTakingUs (a burst, as a
// partner's first tick after its loading screen with a region linked:
// pair-listen-far 2026-12-21 lost 30 that way), or held but not stalled
// (a loading screen, a pause menu: the engine's frames run, however long
// it lasts). Never past that (memory), nor for a game that stopped taking
// them: a lost event then is a real loss (`events dropped`).
inline constexpr std::size_t kHeldFactor = 16;
inline constexpr std::uint64_t kTakingUs = 2'000'000;
bool Admit(std::size_t depth, std::size_t cap, std::uint64_t sinceTickUs, bool held);

// A one-shot event: applying it twice would count twice (a hit, an effect,
// a reward, a shot). ENet delivers a reliable message exactly once per
// connection and a new connection starts with empty outboxes, so these are
// never replayed; state messages are, by resyncs, and must be idempotent.
bool IsOneShot(const proto::Message &message);

// A new session (a guest joining again, docs/architecture/session.md): the
// seat and the ride of our V that the plugin says again to it carry over
// only when they name no other player. A seat in a copy of another
// player's car, or a ride that player's car carries, names them by the old
// session's number, which the next session may give to someone else.
bool CarriesOver(const proto::Seat &seat);
bool CarriesOver(const proto::Transit &transit);

// Faults injected on sends (tests, tandem-peer --drop/--dup), to show that
// the session converges anyway. `drop`: a message is not sent at all, even a
// reliable one (as if a bug lost it: only a digest and a resync can bring it
// back). `dup`: a state message is sent twice (a one-shot never is, see
// IsOneShot). The handshake (Hello, Welcome, Refused, Bye) is never touched.
struct Faults {
  double drop{};
  double dup{};
  std::uint32_t seed{1};
};

class FaultyLink {
public:
  enum class Action { Send, Drop, Twice };
  void Set(const Faults &faults);
  bool Active() const { return m_faults.drop > 0 || m_faults.dup > 0; }
  Action Decide(const proto::Message &message);
  std::uint64_t Dropped() const { return m_dropped; }
  std::uint64_t Duplicated() const { return m_duplicated; }

private:
  Faults m_faults;
  std::mt19937 m_random{1};
  std::uint64_t m_dropped{}, m_duplicated{};
};
} // namespace tandem::consistency
