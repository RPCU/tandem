#pragma once

// Bosses' rules (docs/architecture/bosses.md): what a boss is to us, which
// of its status effects carry its phases to its proxies, when its owner says
// them, when a proxy wears them and how its weak spots follow, the game's
// boss bar on our HUD, whom it fought. The scripts (scripts/tandem/Bosses.reds)
// read the game into these values and act on the answers, through
// `TandemBossRules` (plugin/src/boss_natives.cpp, BossNatives.reds).
// Times are the script's seconds (Float), healths fractions or percents as
// each function says; floats are `float`, as the script's.

#include <cstdint>
#include <map>
#include <span>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::bosses {
// What a boss is to us: its NPC type first (a Chimera or a Cerberus is a
// boss by rarity too), then its rarity.
enum class Kind : std::uint8_t {
  None = 0,
  Boss = 1,     // NPCRarity Boss
  Chimera = 2,  // gamedataNPCType.Chimera (Phantom Liberty)
  Cerberus = 3, // gamedataNPCType.Cerberus (Phantom Liberty)
  MaxTac = 4,   // NPCRarity MaxTac: the bar only
};

Kind KindOf(bool chimera, bool cerberus, bool boss, bool maxtac);
// "", "boss", "chimera", "cerberus", "maxtac".
std::string_view Name(Kind kind);

// A status effect on a boss, as its record says.
struct Effect {
  bool beingHacked{};    // AIQuickHackStatusEffect.BeingHacked(WithTraceableHack)
  bool quickhack{};      // tagged Quickhack
  bool daemon{};         // a breach's daemon (TandemBreach.IsDaemonEffect)
  bool interrupts{};     // stops an upload (TandemHacks.Interrupts)
  std::string_view type; // its gamedataStatusEffectType's name ("Misc" when none)
};

// Mirrored on its proxies: what its scripts read for its phases. Not what
// other messages carry (quickhacks, daemons, what stops an upload: NpcStatus;
// uploads: NpcHackState), not a damage tick's (its hits travel), not a death
// (NpcGone).
bool Mirrors(const Effect &effect);

// Two lists hold the same values (each of `a` in `b`, the same length).
bool SameSet(std::span<const std::uint64_t> a, std::span<const std::uint64_t> b);
bool SameInts(std::span<const std::int32_t> a, std::span<const std::int32_t> b);

// The owner says its boss's state on change, and again this often (the
// endpoint drops a repeat).
inline constexpr float kSayEvery = 2.0f;

struct Say {
  bool say{};
  bool changed{};
};

// Owner, each tick: its mirrored effects and weak spots' health now, and
// what it said last, when.
Say SayState(std::span<const std::uint64_t> effects, std::span<const std::uint64_t> sentEffects,
             std::span<const std::int32_t> spots, std::span<const std::int32_t> sentSpots,
             float now, float sentAt);

// A proxy wears its owner's word once its health is the one the word was
// said at (within kWearHealth, fractions), or kWearWait on: its own health
// listener crosses the phase first, as on the owner. wordHealth < 0: none
// said (a new body of a boss heard before).
inline constexpr float kWearHealth = 0.015f;
inline constexpr float kWearWait = 0.5f;
bool WearReady(float wordHealth, float health, float now, float pendingSince);

// A proxy's weak spot against its owner's (`said`: its health there, -1
// not said; `here`: its health on the proxy).
enum class Spot : std::uint8_t {
  Keep = 0,
  Break = 1, // broken on the owner's: broken here the game's own way
  Lower = 2, // higher here: set to the owner's
};
Spot SpotFor(std::int32_t said, float here, bool dead);

// The game's boss bar on our HUD: a boss in combat near our V (within
// kBarRange), hostile to a V of the session (ours or a partner's puppet:
// the party's fight), whoever it fights, unless it hides its bar
// (Chimera.HideBossHealthBar).
inline constexpr float kBarRange = 100.0f;
bool BarWanted(bool fighting, float distance, bool hostile, bool hidden);

// What we queue on our V for a boss's bar this sample: the game's own
// BossCombatNotifier (`said`: we asked its bar and have not ended it since).
// A boss no longer alive here (dead, or gone from our lists: handed over,
// out of range, despawned) ends the bar we asked, as vanilla ends it on a
// boss's death (NPCPuppet.OnIncapacitated and OnDetach queue the notifier
// with combatEnded on the local player, final.reds (2.50):109730, :106898;
// BossHealthBarGameController.ReevaluateBossArray then drops a boss no longer
// active): on every game, the owner's and each proxy's; also a bar we did not
// ask but our HUD holds for it (`held`: vanilla's own, our V's damage on it
// asks it, OnDamageDealt; one asked under an earlier body of it): the proxy's
// bar stayed up after its death, boss-oda and boss-smasher-tower
// 2026-12-01. Alive, it follows BarWanted.
enum class Bar : std::uint8_t {
  Keep = 0,
  Ask = 1, // BossCombatNotifier: its bar on our HUD
  End = 2, // the same with combatEnded: its bar goes
};
Bar BarFor(bool said, bool held, bool alive, bool fighting, float distance, bool hostile,
           bool hidden);

// Our V was hurt (health percents, `last` < 0: none yet).
bool Hurt(float last, float now);
// The fighting boss nearest our V, closer than kNearFight: its index in the
// lists (-1: none).
inline constexpr float kNearFight = 60.0f;
std::int32_t NearestFighting(const std::vector<bool> &fighting, std::span<const float> distances);

// Whom it fought most: seconds of its top threat per player (0: nobody).
std::uint32_t MainTarget(std::span<const std::uint32_t> players, std::span<const float> seconds);

// The V whose fire broke a weak spot is given the fight within kSpotCredit
// of its share (SasquatchComponent starts combat with the local V).
inline constexpr float kSpotCredit = 10.0f;
bool SpotCredit(std::uint32_t by, float now, float at);

// A paired animation with a V's puppet: both in a workspot within this.
inline constexpr float kPairedWithin = 3.0f;

// Its phase as the bosses' components mark it: the highest of its effects'
// (ids: records::PhaseOf, AdamSmasher.Phase2...; 0: none).
std::int32_t PhaseOf(std::span<const std::uint64_t> effects);

// Smasher's teleport lands in "the player's" view: within this of a remote
// V's puppet's forward (SmasherFindTeleportPositionAroundTarget).
inline constexpr float kSmasherView = 30.0f;
bool InSmasherView(float angleDegrees);
// Cerberus enters combat on a detection past this (CerberusDetectionCombat).
bool CerberusDetects(float detection);
// Cerberus sees a cloaked V detected at all (CerberusDetectionOpticalCamo).
bool CloakedSeen(bool cloaked, float detection);

// An AI event a boss's behaviour sent, as one of its components heard it
// (hashes: the entity, the component's class, the event's name). Each event
// reaches every component, so Cerberus's CerberusComponent and
// ScannerControlComponent both hear it; and the behaviour repeats some
// (Cerberus's eye flares and scan stop every ~130 ms, research §13.218).
struct AiHeard {
  std::uint64_t entity{};
  std::uint64_t component{};
  std::uint64_t name{};
};
// Whether `heard` is an event of its own among those heard since the last
// tick (`before`, in order): a component's n-th hearing of a name is the
// n-th event of that name, new when no component had heard it n times. So
// every repeat counts, and another component's copy does not.
bool NewAiEvent(std::span<const AiHeard> before, const AiHeard &heard);
// A pulse: an AI event its behaviour sends again and again while a state
// holds (Cerberus's `eye_flare_red`, `stop_eye_flare_yellow` and
// `CerberusStopScan` every ~130 ms while it does not scan: research
// combat.md §13.218), where a state's event is sent once, as it changes
// (Oda's `BladesOn`, Kurt's `KnifeOn`, a scanner's `ScanLong`: each starts
// something its component keeps until another event or its death undoes
// it, final.reds (2.51):289625-292543). The owner calls an event a pulse
// when the same NPC's behaviour sent it within kPulseWithinUs before; a
// proxy that comes late does not play a pulse (its next one comes by
// itself, and a flare played late is a flare that never was), only a
// state (PlaysAiEvent). Kept per NPC and event, the stale ones dropped past
// kMaxPulses.
inline constexpr std::uint64_t kPulseWithinUs = 1'000'000;
inline constexpr std::size_t kMaxPulses = 256;
class PulseBook {
public:
  // An event heard now (each once, NewAiEvent): whether it is a pulse.
  bool Heard(std::uint64_t entity, std::uint64_t name, std::uint64_t nowUs);
  std::size_t Size() const { return m_last.size(); }

private:
  std::map<std::pair<std::uint64_t, std::uint64_t>, std::uint64_t> m_last;
};
// A proxy plays its owner's new AI event: each new count while it follows
// the NPC; on its first word (a proxy that comes late), the last event only
// when it is no pulse.
bool PlaysAiEvent(bool firstWord, bool pulse);
} // namespace tandem::bosses
