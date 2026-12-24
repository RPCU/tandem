// Enemy scaling (core/include/tandem/scaling.hpp): the multipliers for a
// count of players, the rule as Rules carries it, the share of health kept
// when the count changes, the hit reaction thresholds, and who counts.

#include "tandem/consistency.hpp"
#include "tandem/scaling.hpp"

#include <doctest/doctest.h>

#include <limits>
#include <vector>

using namespace tandem;
using namespace tandem::scaling;

namespace {
constexpr Rule kOn{.on = true};
} // namespace

TEST_CASE("enemy scaling: health, poise and armour for each count of players") {
  // Alone (or not counted yet): vanilla.
  CHECK(For(1, kOn).None());
  CHECK(For(0, kOn).None());
  // 2, 3, 4 players.
  CHECK(For(2, kOn).health == doctest::Approx(1.6f));
  CHECK(For(3, kOn).health == doctest::Approx(2.2f));
  CHECK(For(4, kOn).health == doctest::Approx(2.8f));
  CHECK(For(2, kOn).poise == doctest::Approx(1.25f));
  CHECK(For(3, kOn).poise == doctest::Approx(1.5f));
  CHECK(For(4, kOn).poise == doctest::Approx(1.75f));
  CHECK(For(2, kOn).armor == doctest::Approx(1.1f));
  CHECK(For(3, kOn).armor == doctest::Approx(1.2f));
  CHECK(For(4, kOn).armor == doctest::Approx(1.2f)); // capped
  // More than a session holds: as four.
  CHECK(For(8, kOn) == For(4, kOn));
  // The rule off: nothing, whoever is there.
  CHECK(For(4, Rule{}).None());
  // The host's own health per player (enemy_scaling_health); poise and
  // armour keep theirs.
  const Rule custom{.on = true, .health = 1.f};
  CHECK(For(3, custom).health == doctest::Approx(3.f));
  CHECK(For(3, custom).poise == doctest::Approx(1.5f));
  CHECK(For(2, Rule{.on = true, .health = 0.f}).health == 1.f);
  CHECK(For(2, Rule{.on = true, .health = 99.f}).health ==
        doctest::Approx(1.f + kMaxHealthPerPlayer));
}

TEST_CASE("enemy scaling: the rule as the session's Rules carry it") {
  // The default Rules carry the default health but no scaling.
  CHECK_FALSE(RuleOf(proto::Rules{}).on);
  CHECK(RuleOf(proto::Rules{}).health == doctest::Approx(kHealthPerPlayer));
  auto rules = WithRule(proto::Rules{.flags = proto::kRuleFriendlyFire}, true, 0.6f);
  CHECK(rules.flags == (proto::kRuleFriendlyFire | proto::kRuleEnemyScaling));
  CHECK(rules.enemyHealth == 60);
  CHECK(RuleOf(rules).on);
  CHECK(RuleOf(rules).health == doctest::Approx(0.6f));
  // Off keeps the other flags; whole percent, clamped.
  rules = WithRule(rules, false, 0.333f);
  CHECK(rules.flags == proto::kRuleFriendlyFire);
  CHECK(rules.enemyHealth == 33);
  CHECK(WithRule({}, true, 10.f).enemyHealth == proto::kMaxEnemyHealth);
  CHECK(WithRule({}, true, -1.f).enemyHealth == 0);
  // The world digest follows the health too.
  CHECK(consistency::WorldDigest(std::nullopt, std::nullopt, WithRule({}, true, 0.6f)) !=
        consistency::WorldDigest(std::nullopt, std::nullopt, WithRule({}, true, 0.7f)));
}

TEST_CASE("enemy scaling: the share of health is kept when the count changes") {
  // 300 HP NPC at half health; a second player arrives (×1.6).
  CHECK(KeepFraction(150.f, 300.f, 480.f) == doctest::Approx(240.f));
  // And leaves again: back to half of 300, no heal, no drop.
  CHECK(KeepFraction(240.f, 480.f, 300.f) == doctest::Approx(150.f));
  // Full stays full, a scratch stays a scratch.
  CHECK(KeepFraction(300.f, 300.f, 840.f) == doctest::Approx(840.f));
  CHECK(KeepFraction(3.f, 300.f, 840.f) == doctest::Approx(8.4f));
  // Dead stays dead; nothing known of the old maximum: full.
  CHECK(KeepFraction(0.f, 300.f, 480.f) == 0.f);
  CHECK(KeepFraction(10.f, 0.f, 480.f) == 480.f);
  CHECK(KeepFraction(10.f, 300.f, 0.f) == 0.f);
  // Never above the maximum.
  CHECK(KeepFraction(400.f, 300.f, 480.f) == doctest::Approx(480.f));
}

TEST_CASE("enemy scaling: the hit reaction thresholds are the poise multiplier, once") {
  // The hit reaction component read the health before our modifier (the
  // usual case: it reads it once, when the NPC is attached): ×poise.
  CHECK(ThresholdFactor(1.5f, 300.f, 300.f) == doctest::Approx(1.5f));
  // It read it with our health modifier on (×2.2): the percentage is cut so
  // the threshold in points is still the unscaled health's ×1.5.
  CHECK(ThresholdFactor(1.5f, 300.f, 660.f) == doctest::Approx(1.5f * 300.f / 660.f));
  // Nothing to compare with: ×poise.
  CHECK(ThresholdFactor(1.25f, 0.f, 300.f) == 1.25f);
  CHECK(ThresholdFactor(1.25f, 300.f, 0.f) == 1.25f);
  // Never absurd.
  CHECK(ThresholdFactor(1.5f, 1.f, 1000.f) == doctest::Approx(0.1f));
}

TEST_CASE("enemy scaling: who counts for an NPC, with hysteresis") {
  // Within 100 m: counts. Between 100 and 130: only if it counted already.
  CHECK(Counts(false, {.player = 2, .distance = 99.f}, 0.0, 10.0));
  CHECK_FALSE(Counts(false, {.player = 2, .distance = 110.f}, 0.0, 10.0));
  CHECK(Counts(true, {.player = 2, .distance = 110.f}, 0.0, 10.0));
  CHECK(Counts(true, {.player = 2, .distance = 130.f}, 0.0, 10.0));
  CHECK_FALSE(Counts(true, {.player = 2, .distance = 131.f}, 0.0, 10.0));
  // Fighting it: from anywhere, and for a moment after.
  CHECK(Counts(false, {.player = 2, .distance = 400.f, .engaged = true}, 0.0, 10.0));
  CHECK(Counts(true, {.player = 2, .distance = 400.f}, 12.0, 10.0));
  CHECK_FALSE(Counts(true, {.player = 2, .distance = 400.f}, 9.0, 10.0));
  // Not placed here (no puppet, no view): only by fighting it.
  CHECK_FALSE(Counts(false, {.player = 2}, 0.0, 10.0));
  CHECK(Counts(false, {.player = 2, .engaged = true}, 0.0, 10.0));
}

TEST_CASE("enemy scaling: the count of an NPC over a fight") {
  Counter counter;
  constexpr proto::NpcId npc = 7;
  // Alone: 1. Never counted: 1.
  CHECK(counter.CountOf(npc) == 1);
  std::vector<Seen> seen{{.player = 1, .distance = 20.f}, {.player = 2, .distance = 300.f}};
  CHECK(counter.Count(npc, seen, 0.0) == 1);
  // The second V walks up: 2 at once.
  seen[1].distance = 95.f;
  CHECK(counter.Count(npc, seen, 1.0) == 2);
  // It wanders at the edge (100..130 m): no flicker.
  for (const float d : {101.f, 99.f, 125.f, 105.f, 129.f}) {
    seen[1].distance = d;
    CHECK(counter.Count(npc, seen, 2.0) == 2);
  }
  // Out past 130 m: 1.
  seen[1].distance = 135.f;
  CHECK(counter.Count(npc, seen, 3.0) == 1);
  // Back at 120 m: not yet (it must come within 100 m again).
  seen[1].distance = 120.f;
  CHECK(counter.Count(npc, seen, 4.0) == 1);
  // A sniper 250 m off shoots it: counts, and 5 s after its last shot.
  seen[1] = {.player = 2, .distance = 250.f, .engaged = true};
  CHECK(counter.Count(npc, seen, 10.0) == 2);
  seen[1].engaged = false;
  CHECK(counter.Count(npc, seen, 12.0) == 2);
  CHECK(counter.Count(npc, seen, 14.9) == 2);
  CHECK(counter.Count(npc, seen, 15.1) == 1);
  // Four Vs, and the same player twice in a list counts once.
  seen = {{.player = 1, .distance = 5.f},
          {.player = 2, .distance = 5.f},
          {.player = 3, .distance = 5.f},
          {.player = 3, .distance = 5.f},
          {.player = 4, .distance = 5.f}};
  CHECK(counter.Count(npc, seen, 20.0) == 4);
  CHECK(counter.CountOf(npc) == 4);
  // A player that vanished is left out of the list: it stops counting at
  // once, whatever its hold.
  seen = {{.player = 1, .distance = 5.f},
          {.player = 2, .distance = 5.f, .engaged = true},
          {.player = 3, .distance = 5.f}};
  CHECK(counter.Count(npc, seen, 21.0) == 3);
  seen.pop_back();
  CHECK(counter.Count(npc, seen, 21.5) == 2);
  // The owner's V is never less than one, wherever it is.
  seen = {{.player = 1, .distance = 500.f}};
  CHECK(counter.Count(npc, seen, 40.0) == 1);
  // Each NPC on its own; a dead one keeps nothing.
  seen = {{.player = 1, .distance = 5.f}, {.player = 2, .distance = 5.f}};
  CHECK(counter.Count(8, seen, 41.0) == 2);
  CHECK(counter.Size() == 2);
  counter.Forget(8);
  CHECK(counter.CountOf(8) == 1);
  CHECK(counter.Size() == 1);
  // Forgotten mid-hold: a new NPC by that id starts afresh.
  seen = {{.player = 1, .distance = 5.f}, {.player = 2, .distance = 300.f, .engaged = true}};
  CHECK(counter.Count(9, seen, 50.0) == 2);
  counter.Forget(9);
  seen[1].engaged = false;
  CHECK(counter.Count(9, seen, 51.0) == 1);
}

TEST_CASE("enemy scaling: the NPC digest follows a scale, not an NPC alone") {
  std::map<proto::NpcId, proto::NpcSpawn> npcs{{1, {.npc = 1, .record = 5}}};
  const std::map<proto::NpcId, proto::NpcHealth> health{{1, {.npc = 1, .health = 0.5f}}};
  std::map<proto::NpcId, proto::NpcScale> scales;
  const auto none = consistency::NpcDigest(npcs, health, {}, {}, {}, nullptr, &scales);
  CHECK(none == consistency::NpcDigest(npcs, health));
  // Said alone: the same as never said.
  scales[1] = {.npc = 1, .players = 1};
  CHECK(consistency::NpcDigest(npcs, health, {}, {}, {}, nullptr, &scales) == none);
  scales[1].players = 3;
  const auto three = consistency::NpcDigest(npcs, health, {}, {}, {}, nullptr, &scales);
  CHECK(three != none);
  scales[1].players = 2;
  CHECK(consistency::NpcDigest(npcs, health, {}, {}, {}, nullptr, &scales) != three);
  // The scale of an NPC that is not shared is nobody's business.
  scales[2] = {.npc = 2, .players = 4};
  scales[1].players = 3;
  CHECK(consistency::NpcDigest(npcs, health, {}, {}, {}, nullptr, &scales) == three);
}

TEST_CASE("stealth scaling: detection 20 % faster for each extra player in the session") {
  CHECK(DetectionFor(1, true) == 1.f);
  CHECK(DetectionFor(0, true) == 1.f);
  CHECK(DetectionFor(-3, true) == 1.f);
  CHECK(DetectionFor(2, true) == doctest::Approx(1.2f));
  CHECK(DetectionFor(3, true) == doctest::Approx(1.4f));
  CHECK(DetectionFor(4, true) == doctest::Approx(1.6f));
  // More than a session holds: as four.
  CHECK(DetectionFor(9, true) == DetectionFor(4, true));
  // Off: vanilla, whoever is there.
  CHECK(DetectionFor(4, false) == 1.f);
}

TEST_CASE("stealth scaling: the rule as the session's Rules carry it") {
  // Nothing said: off (a guest before the host's word keeps vanilla).
  CHECK_FALSE(StealthOn(proto::Rules{}));
  auto rules = WithStealthRule(proto::Rules{.flags = proto::kRuleFriendlyFire}, true);
  CHECK(rules.flags == (proto::kRuleFriendlyFire | proto::kRuleStealthScaling));
  CHECK(StealthOn(rules));
  // Enemy scaling and stealth scaling are separate rules.
  CHECK_FALSE(RuleOf(rules).on);
  rules = WithRule(rules, true, 0.6f);
  CHECK(StealthOn(rules));
  rules = WithStealthRule(rules, false);
  CHECK(rules.flags == (proto::kRuleFriendlyFire | proto::kRuleEnemyScaling));
  // The world digest follows it.
  CHECK(consistency::WorldDigest(std::nullopt, std::nullopt, WithStealthRule({}, true)) !=
        consistency::WorldDigest(std::nullopt, std::nullopt, WithStealthRule({}, false)));
}

TEST_CASE("stealth scaling: what a V's visible object carries, and whether it took it") {
  // The game's Visibility times the session's multiplier.
  CHECK(SeenMultiplier(1.f, 1.2f) == doctest::Approx(1.2f));
  CHECK(SeenMultiplier(0.7f, 1.4f) == doctest::Approx(0.98f));
  CHECK(SeenMultiplier(1.f, 1.f) == 1.f);
  // A Visibility below 0: the game queues none, nor do we.
  CHECK(SeenMultiplier(-1.f, 1.2f) == -1.f);
  CHECK(SeenMultiplier(std::numeric_limits<float>::quiet_NaN(), 1.2f) == -1.f);
  CHECK(SeenTaken(1.2f, 1.2f));
  CHECK(SeenTaken(1.2004f, 1.2f));
  CHECK_FALSE(SeenTaken(1.f, 1.2f));
  CHECK_FALSE(SeenTaken(std::numeric_limits<float>::quiet_NaN(), 1.2f));
  // Nothing wanted: nothing to take.
  CHECK(SeenTaken(0.9f, -1.f));
}

TEST_CASE("stealth scaling: our V's visible object, the game's value as the base") {
  // Alone, or the rule off, never scaled: vanilla's alone, nothing queued.
  auto seen = CheckOurSeen(0.9f, 1.f, false, true);
  CHECK(seen.send < 0.f);
  CHECK_FALSE(seen.scaled);
  CHECK_FALSE(seen.miss);
  // Two players: the Visibility stat times x1.2, queued at every check
  // (vanilla's own value, queued on a change of the stat, is replaced).
  seen = CheckOurSeen(0.9f, 1.2f, false, true);
  CHECK(seen.send == doctest::Approx(1.08f));
  CHECK(seen.scaled);
  CHECK_FALSE(seen.miss);
  seen = CheckOurSeen(0.9f, 1.2f, true, true);
  CHECK(seen.send == doctest::Approx(1.08f));
  CHECK(seen.scaled);
  // Optical camo lowers the stat: its value is scaled, not overwritten.
  CHECK(CheckOurSeen(0.2f, 1.2f, true, true).send == doctest::Approx(0.24f));
  // A Visibility of 0 stays 0.
  seen = CheckOurSeen(0.f, 1.4f, true, true);
  CHECK(seen.send == 0.f);
  CHECK(seen.scaled);
  // Below 0 the game queues none, nor do we; not a miss.
  seen = CheckOurSeen(-1.f, 1.2f, true, true);
  CHECK(seen.send < 0.f);
  CHECK(seen.scaled);
  CHECK_FALSE(seen.miss);
  // Back to x1 after ours: the base once, then vanilla's alone.
  seen = CheckOurSeen(0.9f, 1.f, true, true);
  CHECK(seen.send == doctest::Approx(0.9f));
  CHECK_FALSE(seen.scaled);
  CHECK(CheckOurSeen(0.9f, 1.f, seen.scaled, true).send < 0.f);
  // No visible object: nothing carries ours, a miss while it should.
  seen = CheckOurSeen(0.9f, 1.2f, true, false);
  CHECK(seen.send < 0.f);
  CHECK_FALSE(seen.scaled);
  CHECK(seen.miss);
  CHECK_FALSE(CheckOurSeen(0.9f, 1.f, true, false).miss);
  CHECK_FALSE(CheckOurSeen(0.9f, std::numeric_limits<float>::quiet_NaN(), false, false).miss);
}

TEST_CASE("the settings page: a multiplier as it is written") {
  CHECK(scaling::Times(100) == "x1.0");
  CHECK(scaling::Times(160) == "x1.6");
  CHECK(scaling::Times(165) == "x1.65");
  CHECK(scaling::Times(105) == "x1.05");
  CHECK(scaling::Times(1000) == "x10.0");
}

TEST_CASE("the settings page: enemy health for two, three and four players") {
  const scaling::Rule rule{.on = true};
  CHECK(scaling::HealthPercent(rule, 1) == 100);
  CHECK(scaling::HealthPercent(rule, 2) == 160);
  CHECK(scaling::HealthPercent(rule, 3) == 220);
  CHECK(scaling::HealthPercent(rule, 4) == 280);
  CHECK(scaling::HealthPercent({.on = false}, 3) == 100);
  // Every value tandem.ini may hold shows to the percent the wire carries.
  for (int percent = 0; percent <= 250; ++percent)
    CHECK(scaling::HealthPercent({.on = true, .health = static_cast<float>(percent) / 100.f}, 2) ==
          100 + percent);
}

TEST_CASE("the settings page: a multiplier, a tenth at a time") {
  using scaling::StepOf;
  for (const auto &steps :
       {scaling::kHealthSteps, scaling::kDetectionSteps, scaling::kDamageSteps}) {
    // Up from the lowest to the top, every tenth once, then round to the
    // lowest; down the same way, stopping there.
    int now = steps.low;
    for (int percent = steps.low + 10; percent <= steps.top; percent += 10) {
      now = StepOf(now, steps, true, true);
      CHECK(now == percent);
    }
    CHECK(StepOf(now, steps, true, false) == steps.top);
    CHECK(StepOf(now, steps, true, true) == steps.low);
    for (int percent = steps.top - 10; percent >= steps.low; percent -= 10) {
      now = StepOf(now, steps, false, false);
      CHECK(now == percent);
    }
    CHECK(StepOf(now, steps, false, true) == steps.low);
  }
  // Between two steps: the next one, either way. Above the top, written by
  // hand: it stays, or comes down to a step.
  CHECK(StepOf(165, scaling::kHealthSteps, true, false) == 170);
  CHECK(StepOf(165, scaling::kHealthSteps, false, false) == 160);
  CHECK(StepOf(315, scaling::kHealthSteps, true, false) == 315);
  CHECK(StepOf(315, scaling::kHealthSteps, false, false) == 310);
  // Every value the wire carries is one of tandem.ini's.
  CHECK(scaling::kHealthSteps.top - 100 <= proto::kMaxEnemyHealth);
}

TEST_CASE("stealth scaling: how much faster, as the session's Rules carry it") {
  // What 0.4.0's page left: off is x1.0, on x1.2.
  CHECK(scaling::DetectionFor(2, true) == doctest::Approx(1.2f));
  CHECK(scaling::DetectionFor(2, false) == 1.f);
  const auto rules = scaling::WithStealthRule({}, true, 0.35f);
  CHECK(rules.detection == 35);
  CHECK(scaling::DetectionFor(2, scaling::StealthOn(rules), scaling::DetectionOf(rules)) ==
        doctest::Approx(1.35f));
  CHECK(scaling::DetectionFor(3, true, 0.35f) == doctest::Approx(1.7f));
  CHECK(scaling::WithStealthRule({}, true, 9.f).detection == proto::kMaxDetection);
  CHECK(scaling::WithStealthRule({}, true, -1.f).detection == 0);
  CHECK(proto::Rules{}.detection == 20);
  CHECK(consistency::WorldDigest(std::nullopt, std::nullopt, rules) !=
        consistency::WorldDigest(std::nullopt, std::nullopt, scaling::WithStealthRule({}, true)));
}

TEST_CASE("enemy damage: the rule, for two players or more") {
  using scaling::EnemyDamageFor;
  // Nothing said, or untouched: a solo game's.
  CHECK(proto::Rules{}.enemyDamage == 100);
  for (int players = 0; players <= 4; ++players)
    CHECK(EnemyDamageFor(proto::Rules{}, players) == 1.f);
  // The same for each V whatever their number; alone, none of it.
  const auto twice = scaling::WithEnemyDamage({}, 2.f);
  CHECK(EnemyDamageFor(twice, 0) == 1.f);
  CHECK(EnemyDamageFor(twice, 1) == 1.f);
  for (int players = 2; players <= 4; ++players)
    CHECK(EnemyDamageFor(twice, players) == 2.f);
  CHECK(EnemyDamageFor(scaling::WithEnemyDamage({}, 0.5f), 2) == 0.5f);
  // Clamped where it is made and where it is read.
  CHECK(scaling::WithEnemyDamage({}, 9.f).enemyDamage == proto::kMaxEnemyDamage);
  CHECK(scaling::WithEnemyDamage({}, 0.f).enemyDamage == proto::kMinEnemyDamage);
  CHECK(scaling::WithEnemyDamage({}, std::numeric_limits<float>::quiet_NaN()).enemyDamage == 100);
  CHECK(EnemyDamageFor({.enemyDamage = 60000}, 2) == 3.f);
  CHECK(EnemyDamageFor({.enemyDamage = 0}, 2) == 0.5f);
  CHECK(consistency::WorldDigest(std::nullopt, std::nullopt, twice) !=
        consistency::WorldDigest(std::nullopt, std::nullopt, proto::Rules{}));
}

TEST_CASE("enemy damage: whose hits it multiplies") {
  using scaling::Attacker;
  using scaling::IsEnemyHit;
  // An NPC's, an enemy turret's, an enemy's car's guns: hostile to the V hit.
  // A neutral or a friend is no enemy.
  for (const auto by : {Attacker::Npc, Attacker::Device, Attacker::Vehicle}) {
    CHECK(IsEnemyHit(by, true, false));
    CHECK_FALSE(IsEnemyHit(by, false, false));
    // A scripted scene's damage is the story's.
    CHECK_FALSE(IsEnemyHit(by, true, true));
  }
  // A fall, a barrel, our own blast, a partner's friendly fire: no enemy's,
  // whatever the attitude says.
  CHECK_FALSE(IsEnemyHit(Attacker::None, true, false));
  CHECK_FALSE(IsEnemyHit(Attacker::V, true, false));
}

TEST_CASE("enemy damage: a blast a V in full health survives at x1.0 never kills it") {
  using scaling::EnemyHitTimes;
  // A weapon's: the game's own protection holds it.
  CHECK(EnemyHitTimes(3.f, 400.f, true, 300.f) == 3.f);
  // A grenade's: multiplied up to the one-shot share.
  CHECK(EnemyHitTimes(3.f, 50.f, false, 300.f) == 3.f);
  CHECK(EnemyHitTimes(3.f, 200.f, false, 300.f) == doctest::Approx(1.5f));
  // Over the share already: as it was, never less.
  CHECK(EnemyHitTimes(3.f, 400.f, false, 300.f) == 1.f);
  CHECK(EnemyHitTimes(3.f, 400.f, false, 0.f) == 1.f);
  // A softer game: always the setting's.
  CHECK(EnemyHitTimes(0.5f, 400.f, false, 300.f) == 0.5f);
  CHECK(EnemyHitTimes(3.f, 0.f, false, 300.f) == 3.f);
  const float health = 500.f, share = 300.f;
  for (int percent = proto::kMinEnemyDamage; percent <= proto::kMaxEnemyDamage; percent += 10)
    for (float blast = 5.f; blast < health; blast += 5.f)
      CHECK(blast * EnemyHitTimes(static_cast<float>(percent) / 100.f, blast, false, share) <
            health);
}

TEST_CASE("the session's rules in a line") {
  CHECK(scaling::RulesText(proto::Rules{}) ==
        "friendly fire off, enemy scaling off, level gap 8, stealth scaling off, enemy damage "
        "x1.0");
  auto rules = scaling::WithRule({.flags = proto::kRuleFriendlyFire}, true, 0.6f);
  rules = scaling::WithEnemyDamage(scaling::WithStealthRule(rules, true), 1.5f);
  CHECK(scaling::RulesText(rules) ==
        "friendly fire on, enemy scaling on, health +60 % per extra player, level gap 8, stealth "
        "scaling on (detection +20 % per extra player), enemy damage x1.5");
}
