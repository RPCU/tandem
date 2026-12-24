#pragma once

// Enemy scaling (docs/architecture/npcs.md, "Enemy scaling"): a hostile NPC
// is tougher for each extra player near it, so a fight with two, three or
// four Vs is not a quarter as long. The NPC's owner (the host, or the game
// that runs it under regions) counts the players near it (Counter) and puts
// one Multiplier stat modifier per stat on it (For): health, poise, the hit
// reaction thresholds, armour. The damage it deals is a rule of its own, the
// same whatever their number ("Enemy damage", below). Every proxy of it carries the same modifiers
// (proto::NpcScale says the count), so a guest's hit is computed against the same armour.
//
// Plain arithmetic and a small state machine, kept here so the plugin and
// the mock player agree and the rules are tested on Linux.

#include "tandem/protocol.hpp"

#include <cstddef>
#include <cstdint>
#include <map>
#include <span>
#include <string>

namespace tandem::scaling {
// ---- the defaults (tandem.ini enemy_scaling, enemy_scaling_health) ----

// Health ×(1 + 0.6·(n−1)): 1.6 for 2 players, 2.2 for 3, 2.8 for 4. Less
// than ×n: the players' damage does not simply add up (they share targets,
// one revives the other, the NPCs split their fire), and the fight should
// stay as short as alone, not get n times longer.
inline constexpr float kHealthPerPlayer = 0.6f;
// The highest enemy_scaling_health tandem.ini may set (proto::kMaxEnemyHealth).
inline constexpr float kMaxHealthPerPlayer = 2.5f;
// Poise (the guard a melee build breaks) and the hit reaction thresholds
// (how much one hit must take to stagger or knock it down) ×(1 + 0.25·(n−1)):
// 1.25, 1.5, 1.75. Each V's hits still stagger, a little less often.
inline constexpr float kPoisePerPlayer = 0.25f;
// Armour +10 % per extra player, at most +20 %: armour divides every hit's
// damage on top of the health, so it compounds; capped low.
inline constexpr float kArmorPerPlayer = 0.10f;
inline constexpr float kArmorCap = 1.2f;
// A session's size: a count above it is taken as it.
inline constexpr std::uint8_t kMaxPlayers = 4;

// ---- who counts (Counter) ----

// A V counts for an NPC from within kNearIn of it, and stops beyond
// kNearOut: 100 m is past the range most fights are fought at (shotguns,
// SMGs, rifles), well inside the 150 m at which players are linked (so a
// counted V always sees the NPC), and 130 m still inside it. A V fighting
// it (in combat with it, its target, or who hit it) counts from anywhere,
// and for kEngagedHold after that ends: a sniper beyond 130 m counts while
// it shoots.
inline constexpr float kNearIn = 100.f;
inline constexpr float kNearOut = 130.f;
inline constexpr double kEngagedHold = 5.0; // seconds

// The host's rule, as proto::Rules carries it.
struct Rule {
  bool on{};
  float health{kHealthPerPlayer}; // per extra player
};
Rule RuleOf(const proto::Rules &rules);
// `rules` with the scaling rule set (the health per extra player clamped to
// 0..kMaxHealthPerPlayer, carried in whole percent).
proto::Rules WithRule(proto::Rules rules, bool on, float health);

// What an NPC carries for `players` (counted 1..kMaxPlayers; 0 is 1).
// Every one is 1 with the rule off, or alone.
struct Multipliers {
  float health{1.f};
  float poise{1.f}; // the Poise stat and the hit reaction thresholds
  float armor{1.f};
  bool None() const { return health == 1.f && poise == 1.f && armor == 1.f; }
  friend bool operator==(const Multipliers &, const Multipliers &) = default;
};
Multipliers For(std::uint8_t players, const Rule &rule);

// ---- as the settings page shows them (Settings.reds) ----

// "x1.6": a multiplier in whole percent, to a hundredth, no trailing zero
// but one decimal ("x1.0", "x1.65").
std::string Times(int percent);
// The health of an enemy with `players` near it, as For scales it, in
// percent (as the wire carries it): 100 with the rule off, or alone.
int HealthPercent(const Rule &rule, int players);
// A multiplier's row, in percent for two players: from kLowStep (enemy
// damage) or x1.0 to its top.
struct Steps {
  int low{100}, top{100};
};
inline constexpr Steps kHealthSteps{100, 250};
inline constexpr Steps kDetectionSteps{100, 100 + proto::kMaxDetection};
inline constexpr Steps kDamageSteps{proto::kMinEnemyDamage, proto::kMaxEnemyDamage};
// `now` one step up or down, a tenth at a time; a value between two steps
// goes to the next one. Past the top: the lowest again (`round`, a click),
// else it stays (one written by hand above it too).
int StepOf(int now, const Steps &steps, bool up, bool round);

// A stat pool (health, poise) at `value` of `oldMax` once its maximum is
// `newMax`: the same share, so a count that changes mid-fight neither heals
// nor hurts. (The plugin keeps it by reading and setting the pool in percent.)
float KeepFraction(float value, float oldMax, float newMax);

// The multiplier for the hit reaction thresholds (StaggerDamageThreshold,
// KnockdownDamageThreshold): the game reads them as a percentage of the
// NPC's total health as its HitReactionComponent last read it
// (`componentHealth`), which may or may not include our health modifier;
// the threshold in points should be the unscaled health's (`baseHealth`)
// times `poise`.
float ThresholdFactor(float poise, float baseHealth, float componentHealth);

// One player as the NPC's owner sees it this round.
struct Seen {
  proto::PlayerId player{};
  float distance{-1.f}; // to the NPC, m (< 0: not placed here: no puppet, no view)
  bool engaged{};       // in combat with it, its target, or hit it a moment ago
};

// Whether a player counts this round: it counted last round (`was`), until
// when its engagement holds it (`heldUntil`).
bool Counts(bool was, const Seen &seen, double heldUntil, double now);

// The count of every NPC its game owns, with hysteresis. A player left out
// of `players` (gone from the session, vanished) stops counting at once; an
// NPC forgotten (dead, gone, handed over) keeps nothing.
class Counter {
public:
  // This round's count for `npc` (1..kMaxPlayers: its owner's V is one,
  // wherever it stands).
  std::uint8_t Count(proto::NpcId npc, std::span<const Seen> players, double now);
  // The last count (1: never counted).
  std::uint8_t CountOf(proto::NpcId npc) const;
  void Forget(proto::NpcId npc);
  void Clear() { m_npcs.clear(); }
  std::size_t Size() const { return m_npcs.size(); }

private:
  struct Npc {
    std::map<proto::PlayerId, double> counted; // who counts, held until when
    std::uint8_t count{1};
  };
  std::map<proto::NpcId, Npc> m_npcs;
};

// ---- stealth scaling (docs/architecture/stealth.md, "Stealth scaling") ----

// The NPCs notice the Vs faster for each extra player in the session:
// ×(1 + d·(n−1)), with d = 0.2 1.2 for two, 1.4 for three, 1.6 for four. The
// host's rule (tandem.ini stealth_scaling, stealth_scaling_detection;
// proto::kRuleStealthScaling, Rules.detection); every game
// puts it on the Vs its own NPCs see (its V and the puppets): the detection
// multiplier of their visible object, which the game's Visibility stat sets
// (PlayerPuppet.UpdateVisibilityModifier), times this.
inline constexpr float kDetectionPerPlayer = 0.2f;
inline constexpr float kMaxDetectionPerPlayer = proto::kMaxDetection / 100.f;
// Our V without a visible object to carry ours this many checks in a row
// (four a second): degradation "stealth scaling".
inline constexpr int kDetectionMisses = 4;

bool StealthOn(const proto::Rules &rules);
// `perPlayer` clamped to 0..kMaxDetectionPerPlayer, in whole percent.
proto::Rules WithStealthRule(proto::Rules rules, bool on, float perPlayer = kDetectionPerPlayer);
float DetectionOf(const proto::Rules &rules); // per extra player
// The detection multiplier for a session of `players` (1..kMaxPlayers;
// 0 or fewer is 1): 1 off, or alone.
float DetectionFor(int players, bool on, float perPlayer = kDetectionPerPlayer);
// What a V's visible object should carry: its Visibility (the game's own
// multiplier; < 0: the game sets none, nor do we: -1) times `detection`.
float SeenMultiplier(float visibility, float detection);
// The multiplier given (`current`) is `wanted` (to a thousandth); nothing
// wanted (< 0) is taken. The engine cannot be asked: 2.50's
// VisibleObjectComponent.GetDetectionMultiplier writes one byte (multiplier
// != 0), not the float (research engine/stealth.md §13.255).
bool SeenTaken(float current, float wanted);

// One check of our V's visible object (four a second). The game's own value
// is the base: its Visibility stat, which vanilla queues again on each
// change (PlayerPuppet.UpdateVisibilityModifier; optical camo lowers the
// stat, 0 stays 0). Ours is that base times `detection`, queued again at
// every check, so a value vanilla queued holds a quarter of a second at
// most; at x1, once ours was given, the base again, then nothing more.
struct OurSeen {
  // Queue this multiplier (< 0: nothing).
  float send = -1.f;
  // Ours is on it after this check.
  bool scaled = false;
  // It cannot carry ours: no visible object while the multiplier is not 1.
  bool miss = false;
};
// visibility: the stat now; scaled: ours was on it; hasObject: our V has
// its visible object component.
OurSeen CheckOurSeen(float visibility, float detection, bool scaled, bool hasObject);

// ---- enemy damage (docs/architecture/combat.md, "Enemy damage") ----

// With two players or more, an enemy's hit on a V is multiplied by the
// host's rule (tandem.ini enemy_damage, Rules.enemyDamage), the same for each
// V and whatever their number: x1.0 (the default) is a solo game. The game
// of the V that is hit does it, once, in its own damage pipeline
// (scripts/tandem/EnemyDamage.reds): the game that computed the attacker's
// side sends its hit as it is. Alone, or out of a session: 1.
inline constexpr float kMinDamage = proto::kMinEnemyDamage / 100.f;
inline constexpr float kMaxDamage = proto::kMaxEnemyDamage / 100.f;
float EnemyDamageFor(const proto::Rules &rules, int players);
// `rules` with it, clamped to kMinDamage..kMaxDamage, in whole percent (not
// a number: x1.0).
proto::Rules WithEnemyDamage(proto::Rules rules, float times);

// Who dealt a hit on our V, as its game sees it.
enum class Attacker : std::int32_t {
  None = 0,    // nobody: a fall, fire on the ground, a barrel, a car's knock
  V = 1,       // ours, or a partner (friendly fire)
  Npc = 2,     // with a body here or not (a hit forwarded by its owner)
  Device = 3,  // a turret, a mine
  Vehicle = 4, // its driver's attitude counts
};
// Whether the hit is an enemy's, which the rule multiplies: an NPC, a device
// or a vehicle (its driver) `hostile` to the V it lands on; never within a
// scripted scene (`scripted`: its damage is the story's).
bool IsEnemyHit(Attacker by, bool hostile, bool scripted);
// What such a hit of `damage` is multiplied by. The game holds a hit with a
// `weapon` at the difficulty's one-shot share of the V's health (`oneShot`,
// in points) by itself; one without (a grenade) it does not: what `times`
// adds to it stops there, and never takes from the hit. So a blast a V in
// full health survives at x1.0 is survived at any setting.
float EnemyHitTimes(float times, float damage, bool weapon, float oneShot);

// The rules in a line, for the log: "friendly fire off, enemy scaling on,
// health +60 % per extra player, level gap 8, stealth scaling on (detection
// +20 % per extra player), enemy damage x1.0".
std::string RulesText(const proto::Rules &rules);
} // namespace tandem::scaling
