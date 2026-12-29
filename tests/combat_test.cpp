// How the host applies a guest's hit on its NPC (core/include/tandem/combat.hpp).

#include "tandem/combat.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <limits>

using namespace tandem;
using combat::StrikeLoss;

TEST_CASE("a strike takes its damage, never more than the NPC has") {
  CHECK(StrikeLoss({.damage = 30.f}, 100.f, 100.f, false) == 30.f);
  CHECK(StrikeLoss({.damage = 300.f}, 100.f, 100.f, false) == 100.f);
  CHECK(StrikeLoss({.damage = -5.f}, 100.f, 100.f, false) == 0.f);
  CHECK(StrikeLoss({.damage = 30.f}, 0.f, 100.f, false) == 0.f); // already dead
}

TEST_CASE("a strike kills outright as vanilla's hit reaction would: not an immortal NPC, not for a "
          "non-lethal strike, not one to defeat first") {
  using combat::StrikeKills;
  // All it had, lethal: a kill. Less: none.
  CHECK(StrikeKills({}, 80.f, 80.f, false, false));
  CHECK(StrikeKills({}, 79.9995f, 80.f, false, false));
  CHECK_FALSE(StrikeKills({}, 30.f, 80.f, false, false));
  CHECK_FALSE(StrikeKills({}, 0.f, 0.f, false, false)); // took nothing
  // A finisher (the Kill flag), whatever it measured.
  CHECK(StrikeKills({.flags = proto::kStrikeInstantKill}, 0.f, 80.f, false, false));
  // Non-lethal: the defeat mechanic knocks it out.
  CHECK_FALSE(StrikeKills({.flags = proto::kStrikeNonlethal}, 80.f, 80.f, false, false));
  CHECK_FALSE(StrikeKills({.flags = proto::kStrikeNonlethal | proto::kStrikeInstantKill}, 80.f,
                          80.f, false, false));
  // A quest's immortal NPC.
  CHECK_FALSE(StrikeKills({}, 80.f, 80.f, true, false));
  CHECK_FALSE(StrikeKills({.flags = proto::kStrikeInstantKill}, 0.f, 80.f, true, false));
  // A boss not defeated yet, a fist fight's opponent: laid down alive by
  // its own health limit, never killed by the strike itself.
  CHECK_FALSE(StrikeKills({}, 80.f, 80.f, false, true));
  CHECK_FALSE(StrikeKills({.flags = proto::kStrikeInstantKill}, 0.f, 80.f, false, true));
}

TEST_CASE("an instant kill takes everything") {
  CHECK(StrikeLoss({.damage = 0.f, .flags = proto::kStrikeInstantKill}, 80.f, 100.f, false) ==
        80.f);
}

TEST_CASE("a hit capped to leave 1 HP leaves 1 HP of the host's health") {
  // The proxy had 40 HP, the host's NPC 55 (healed meanwhile): still 1 HP left.
  CHECK(StrikeLoss({.damage = 39.f, .flags = proto::kStrikeLeaveOneHp}, 55.f, 100.f, false) ==
        54.f);
  // The proxy had more than the host: no kill either.
  CHECK(StrikeLoss({.damage = 69.f, .flags = proto::kStrikeLeaveOneHp}, 20.f, 100.f, false) ==
        19.f);
  CHECK(StrikeLoss({.damage = 9.f, .flags = proto::kStrikeLeaveOneHp}, 1.f, 100.f, false) == 0.f);
}

TEST_CASE("the attack's minimum health and immortality hold") {
  // 25 % minimum of 200: 50 HP stay.
  CHECK(StrikeLoss({.damage = 500.f, .minHealth = 25.f}, 120.f, 200.f, false) == 70.f);
  CHECK(StrikeLoss({.damage = 10.f, .minHealth = 25.f}, 120.f, 200.f, false) == 10.f);
  CHECK(StrikeLoss({.damage = 10.f, .minHealth = 25.f}, 40.f, 200.f, false) == 0.f);
  // An immortal NPC keeps 1 %.
  CHECK(StrikeLoss({.damage = 500.f}, 120.f, 200.f, true) == doctest::Approx(118.f));
  // An instant kill is the game's own (RequestSettingStatPoolMinValue on the
  // host, where god mode stops it): the loss is everything.
  CHECK(StrikeLoss({.flags = proto::kStrikeInstantKill}, 50.f, 200.f, true) == 50.f);
}

TEST_CASE("a non-lethal hit takes its damage: the host's defeat mechanic knocks out") {
  CHECK(StrikeLoss({.damage = 300.f, .flags = proto::kStrikeNonlethal}, 100.f, 100.f, false) ==
        100.f);
}

TEST_CASE("an older NpcHit becomes a strike with the same meaning") {
  const auto strike =
      combat::FromHit({.player = 2,
                       .npc = 7,
                       .damage = 35.f,
                       .flags = proto::kHitWeakSpot | proto::kHitMelee | proto::kHitLethal,
                       .position = {1, 2, 3}});
  CHECK(strike.player == 2);
  CHECK(strike.npc == 7);
  CHECK(strike.damage == 35.f);
  CHECK(strike.flags == (proto::kStrikeWeakSpot | proto::kStrikeMelee | proto::kStrikeInstantKill));
  CHECK(strike.attackType == 7);
  CHECK(strike.zone == proto::kNoZone);
  CHECK(strike.position == proto::Vec3{1, 2, 3});
}

TEST_CASE("an older NpcHit's flags, each alone") {
  const auto of = [](std::uint8_t flags) { return combat::FromHit({.npc = 7, .flags = flags}); };
  CHECK(of(0).flags == 0);
  CHECK(of(0).attackType == 10);
  CHECK(of(proto::kHitWeakSpot).flags == proto::kStrikeWeakSpot);
  CHECK(of(proto::kHitCritical).flags == proto::kStrikeCritical);
  CHECK(of(proto::kHitMelee).flags == proto::kStrikeMelee);
  CHECK(of(proto::kHitLethal).flags == proto::kStrikeInstantKill);
}

TEST_CASE("an NPC's melee hit on a guest waits until its proxy is drawn landing it") {
  // Proxy drawn 120 ms behind the host, the hit 40 ms on the way: 80 ms more.
  CHECK(combat::MeleeHoldUs(120'000, 40'000) == 80'000);
  // A slow link: it arrived after the proxy showed it already, at once.
  CHECK(combat::MeleeHoldUs(100'000, 150'000) == 0);
  CHECK(combat::MeleeHoldUs(100'000, 100'000) == 0);
  // A huge delay never holds a hit for long.
  CHECK(combat::MeleeHoldUs(2'000'000, 10'000) == combat::kMaxMeleeHoldUs);
}

TEST_CASE("friendly fire is the session's rule, on until the host says otherwise") {
  CHECK(combat::FriendlyFire(proto::kRulesUnsaid));
  CHECK_FALSE(combat::FriendlyFire({}));
  CHECK(combat::FriendlyFire({.flags = proto::kRuleFriendlyFire}));
  // Nothing else is played by before the host's word.
  CHECK(proto::kRulesUnsaid == proto::Rules{.flags = proto::kRuleFriendlyFire});
}

TEST_CASE("a partner's shot: its pellets are one shot, told by the weapon and the moment") {
  combat::PartnerShots shots;
  // Five pellets of one pull, two of them on another V.
  CHECK_FALSE(shots.SameAsLast(2, 77, 10.5f));
  CHECK(shots.SameAsLast(2, 77, 10.5f));
  CHECK_FALSE(shots.SameAsLast(3, 77, 10.5f));
  CHECK(shots.SameAsLast(2, 77, 10.5f));
  CHECK(shots.SameAsLast(3, 77, 10.5f));
  // A fast gun's next bullet, 50 ms later: a hit of its own.
  CHECK_FALSE(shots.SameAsLast(2, 77, 10.55f));
  // Another weapon at that moment, one unknown, a moment unknown: each its own.
  CHECK_FALSE(shots.SameAsLast(2, 78, 10.55f));
  CHECK_FALSE(shots.SameAsLast(2, 0, 11.f));
  CHECK_FALSE(shots.SameAsLast(2, 0, 11.f));
  CHECK_FALSE(shots.SameAsLast(2, 78, 0.f));
  CHECK_FALSE(shots.SameAsLast(2, 78, 0.f));
}

TEST_CASE("a partner's shot takes one hit's share of V's health, whatever its pellets") {
  combat::PartnerShots shots;
  // Two attackers' shots, their hits arriving mixed.
  const auto a = shots.Arrived(1, false);
  const auto b = shots.Arrived(4, false);
  CHECK(a != 0);
  CHECK(a != b);
  CHECK(shots.Arrived(1, true) == a);
  CHECK(shots.Arrived(4, true) == b);
  // "The same shot" of one never heard: a new one.
  CHECK(shots.Arrived(9, true) != 0);
  // 1000 of health at 60 %: 250 a pellet, 600 for them all.
  CHECK(shots.Lands(a, 250.f, 600.f, false) == 250.f);
  CHECK(shots.Lands(b, 250.f, 600.f, false) == 250.f);
  CHECK(shots.Lands(a, 250.f, 600.f, false) == 250.f);
  CHECK(shots.Lands(a, 250.f, 600.f, false) == doctest::Approx(100.f));
  CHECK(shots.Lands(a, 250.f, 600.f, false) == 0.f);
  CHECK(shots.Lands(shots.Arrived(1, false), 5000.f, 600.f, false) == 600.f);
  // An explosion the game sets the damage of: whole, and once a shot.
  const auto blast = shots.Arrived(1, false);
  CHECK(shots.Lands(blast, 700.f, 600.f, true) == 700.f);
  CHECK(shots.Lands(blast, 700.f, 600.f, true) == 0.f);
  // A burn's tick is no shot; no share known (0): the damage as it is.
  CHECK(shots.Lands(0, 900.f, 600.f, false) == 600.f);
  CHECK(shots.Lands(0, 900.f, 600.f, false) == 600.f);
  CHECK(shots.Lands(a, 900.f, 0.f, false) == 900.f);
}

TEST_CASE("a partner's attack and all it leaves burning take one hit's share together") {
  using Leaves = combat::PartnerShots::Leaves;
  combat::PartnerShots shots;
  // The fire blast of 2026-12-27: 10 % of a V's 250, then 18 ticks of 10.5.
  float now = 100.f;
  const auto blast = shots.Arrived(1, false);
  float taken = shots.Lands(blast, 25.f, 150.f, false);
  shots.Left(blast, 1, Leaves::Burn, taken, now);
  for (int i = 0; i < 18; ++i)
    taken += shots.Ticks(1, Leaves::Burn, 10.5f, 150.f, now += 0.5f);
  CHECK(taken == doctest::Approx(150.f));
  CHECK(shots.Ticks(1, Leaves::Burn, 10.5f, 150.f, now) == 0.f);
  // Another partner's fire on the same V has a share of its own.
  const auto other = shots.Arrived(4, false);
  shots.Left(other, 4, Leaves::Burn, shots.Lands(other, 100.f, 150.f, false), now);
  CHECK(shots.Ticks(4, Leaves::Burn, 40.f, 150.f, now) == 40.f);
  CHECK(shots.Ticks(4, Leaves::Burn, 40.f, 150.f, now) == doctest::Approx(10.f));
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now) == 0.f);
  // Shots that leave nothing do not give the fire a new share, however many
  // (the shots' own counts are the last 32's); poison is another attack's.
  for (int i = 0; i < 40; ++i)
    shots.Lands(shots.Arrived(1, false), 5.f, 150.f, false);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now) == 0.f);
  const auto knife = shots.Arrived(1, false);
  shots.Left(knife, 1, Leaves::Poison, shots.Lands(knife, 20.f, 150.f, false), now);
  CHECK(shots.Ticks(1, Leaves::Poison, 10.f, 150.f, now) == 10.f);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now) == 0.f);
  // A second fire blast: a new share.
  const auto again = shots.Arrived(1, false);
  shots.Left(again, 1, Leaves::Burn, shots.Lands(again, 25.f, 150.f, false), now);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now) == 10.f);
}

TEST_CASE("a burn's share ends with it: a later one that names no attack hurts") {
  using Leaves = combat::PartnerShots::Leaves;
  combat::PartnerShots shots;
  const auto burnt = [&](float now) {
    const auto blast = shots.Arrived(1, false);
    shots.Left(blast, 1, Leaves::Burn, shots.Lands(blast, 150.f, 150.f, false), now);
    CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now + 0.5f) == 0.f);
  };
  // Its share used up, 10 s of quiet: each tick alone, held to one hit's.
  burnt(100.f);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, 110.5f) == 10.f);
  CHECK(shots.Ticks(1, Leaves::Burn, 200.f, 150.f, 111.f) == 150.f);
  // The slowest effect's gap is no quiet, and a tick that takes nothing keeps
  // its fire's share as one that hurts does.
  burnt(200.f);
  for (float now = 203.f; now < 230.f; now += 2.5f)
    CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, now) == 0.f);
  // One that starts while a known one runs counts to that one: a tick does not
  // say whose it is.
  burnt(300.f);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, 300.6f) == 0.f);
  // Down, or up again: over. So is one of another world's time.
  burnt(400.f);
  shots.Forget();
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, 401.f) == 10.f);
  burnt(500.f);
  CHECK(shots.Ticks(1, Leaves::Burn, 10.f, 150.f, 3.f) == 10.f);
}

TEST_CASE("a burn left by a shotgun's pellets counts them all; one left by nobody, each tick") {
  using Leaves = combat::PartnerShots::Leaves;
  combat::PartnerShots shots;
  // Two pellets that left nothing, then two that burn.
  const auto shell = shots.Arrived(2, false);
  shots.Lands(shell, 40.f, 150.f, false);
  shots.Lands(shots.Arrived(2, true), 40.f, 150.f, false);
  shots.Left(shell, 2, Leaves::Burn, shots.Lands(shell, 40.f, 150.f, false), 1.f);
  shots.Left(shell, 2, Leaves::Burn, shots.Lands(shell, 40.f, 150.f, false), 1.f);
  CHECK(shots.Ticks(2, Leaves::Burn, 10.f, 150.f, 1.5f) == 0.f);
  // An explosion the game sets the damage of landed whole, over the share: its
  // fire takes no more.
  const auto grenade = shots.Arrived(2, false);
  shots.Left(grenade, 2, Leaves::Burn, shots.Lands(grenade, 200.f, 150.f, true), 2.f);
  CHECK(shots.Ticks(2, Leaves::Burn, 10.f, 150.f, 2.5f) == 0.f);
  // No attack known to have left it, or no share known.
  CHECK(shots.Ticks(3, Leaves::Burn, 200.f, 150.f, 2.5f) == 150.f);
  CHECK(shots.Ticks(3, Leaves::Burn, 200.f, 150.f, 3.f) == 150.f);
  CHECK(shots.Ticks(2, Leaves::Burn, 10.f, 0.f, 3.f) == 10.f);
  // The next session starts anew.
  shots.Clear();
  CHECK(shots.Ticks(2, Leaves::Burn, 10.f, 150.f, 3.f) == 10.f);
}

TEST_CASE("a copy of a thrown object is put on the real one's path only when it strayed") {
  using combat::FollowPath;
  using combat::PathFix;
  const proto::ThrowPath flying{.position = {10.f, 20.f, 3.f}, .velocity = {0.f, 8.f, 2.f}};
  // The same arc, a frame or two apart: left alone.
  CHECK(FollowPath({10.f, 19.4f, 2.9f}, flying) == PathFix::None);
  CHECK(FollowPath({10.f, 20.f, 3.f}, flying) == PathFix::None);
  // It bounced off something the thrower's game does not have: back on
  // the real one's path, flying on.
  CHECK(FollowPath({13.f, 18.f, 0.2f}, flying) == PathFix::Relaunch);
  // The real one lies still: a copy beside it is left, one that rolled
  // elsewhere is laid where it lies.
  const proto::ThrowPath still{.position = {10.f, 20.f, 0.1f}};
  CHECK(FollowPath({10.2f, 20.1f, 0.1f}, still) == PathFix::None);
  CHECK(FollowPath({11.f, 20.f, 0.1f}, still) == PathFix::Place);
  // Nothing sane to follow.
  const float nan = std::numeric_limits<float>::quiet_NaN();
  CHECK(FollowPath({nan, 0.f, 0.f}, flying) == PathFix::None);
  CHECK(FollowPath({0.f, 0.f, 0.f}, {.position = {0.f, 0.f, 0.f}, .velocity = {nan, 0.f, 0.f}}) ==
        PathFix::None);
}

TEST_CASE("a copy of another V's thrown blade goes at its owner's word alone") {
  using combat::BladeGoes;
  // Ours or an NPC's: vanilla's pickup, recovery and lifetime take it.
  CHECK(BladeGoes(false, false));
  CHECK(BladeGoes(false, true));
  // A copy: nothing of ours takes it (no pickup here, the puppet's weapon
  // recovering, an earlier throw's listener) until its owner picks the
  // real one up.
  CHECK_FALSE(BladeGoes(true, false));
  CHECK(BladeGoes(true, true));
}

TEST_CASE("a forwarded hit's allowance: the police's and the record's multipliers, never under 1") {
  CHECK(combat::Allowance(0.5f, 0.2f) == 1.f);
  CHECK(combat::Allowance(1.5f, 1.f) == 1.5f);
  CHECK(combat::Allowance(1.5f, 2.f) == 3.f);
}

TEST_CASE("a forwarded hit takes at most what was sent, per type, 1 % and 1 point over") {
  using V = std::vector<float>;
  // Our armour lowered it: kept.
  CHECK(combat::CapForwarded(V{8.f, 0.f}, V{10.f, 0.f}, false, 1.f, 0.f) == V{8.f, 0.f});
  // A stand-in's multipliers raised it (392.96 of a 10-point push): capped.
  const auto capped = combat::CapForwarded(V{392.96f}, V{10.f}, false, 1.f, 0.f);
  REQUIRE(capped.size() == 1);
  CHECK(capped[0] == doctest::Approx(10.1f));
  // A small hit keeps its 1 point.
  CHECK(combat::CapForwarded(V{3.f}, V{0.5f}, false, 1.f, 0.f) == V{1.f});
  // A type the sender did not compute takes nothing.
  CHECK(combat::CapForwarded(V{5.f, 7.f}, V{5.f}, false, 1.f, 0.f) == V{5.f, 0.f});
  // The police's multiplier lets more through.
  CHECK(combat::CapForwarded(V{14.f}, V{10.f}, false, 1.5f, 0.f) == V{14.f});
}

TEST_CASE("a stand-in record's values are the sender's") {
  using V = std::vector<float>;
  CHECK(combat::CapForwarded(V{1.f, 0.f, 9.f}, V{20.f, 3.f}, true, 1.f, 0.f) == V{20.f, 3.f, 0.f});
}

TEST_CASE("a forwarded hit with no weapon is scaled down to the one-shot cap") {
  using V = std::vector<float>;
  const auto out = combat::CapForwarded(V{60.f, 40.f}, V{60.f, 40.f}, false, 1.f, 50.f);
  REQUIRE(out.size() == 2);
  CHECK(out[0] == doctest::Approx(30.f));
  CHECK(out[1] == doctest::Approx(20.f));
  // Under the cap: unchanged.
  CHECK(combat::CapForwarded(V{20.f}, V{20.f}, false, 1.f, 50.f) == V{20.f});
}

TEST_CASE("a forwarded hit our engine left no damage starts with the sender's") {
  using V = std::vector<float>;
  // npcs-blast-guest (b32): the mock's grenade, 30 physical, 0 at the
  // pipeline's first step: the sender's 30 again.
  CHECK(combat::StartForwarded(V{0.f, 0.f, 0.f, 0.f}, V{0.f, 0.f, 0.f, 30.f}) ==
        V{0.f, 0.f, 0.f, 30.f});
  // Some damage left: ours as it is (CapForwarded caps it later).
  CHECK(combat::StartForwarded(V{0.f, 12.f}, V{0.f, 30.f}) == V{0.f, 12.f});
  // The sender's had none either: nothing to restore.
  CHECK(combat::StartForwarded(V{0.f, 0.f}, V{0.f, 0.f}) == V{0.f, 0.f});
  CHECK(combat::StartForwarded(V{0.f}, V{}) == V{0.f});
  // Shorter on either side: the longer length, missing types 0.
  CHECK(combat::StartForwarded(V{0.f, 0.f, 0.f}, V{5.f}) == V{5.f, 0.f, 0.f});
  CHECK(combat::StartForwarded(V{}, V{0.f, 5.f}) == V{0.f, 5.f});
}

TEST_CASE(
    "another V's fire on a weak spot: the one at its index, else the first of its record whole") {
  CHECK(combat::PickSpot(1, {true, true}, {false, false}) == 1);
  // Its index is of another record: the first of this record still whole.
  CHECK(combat::PickSpot(0, {false, true, true}, {false, true, false}) == 2);
  // The one at its index is taken even dead (then dropped as dead).
  CHECK(combat::PickSpot(0, {true, true}, {true, false}) == 0);
  CHECK(combat::PickSpot(5, {true}, {true}) == -1);
  CHECK(combat::PickSpot(-1, {}, {}) == -1);
}

TEST_CASE("an NPC's shot: at the target it names, else at its combat target near the point") {
  using combat::ShotAim;
  // A named target wins, whatever the point.
  CHECK(combat::AimOf(true, true, true, 40.f) == ShotAim::Named);
  CHECK(combat::AimOf(true, false, false, -1.f) == ShotAim::Named);
  // A point at the combat target's feet, or led ahead of it: at it.
  CHECK(combat::AimOf(false, true, true, 0.f) == ShotAim::CombatTarget);
  CHECK(combat::AimOf(false, true, true, combat::kShotAtReach) == ShotAim::CombatTarget);
  // A point away from it (a burst at cover, the ground beside a missile
  // rain's grid): nobody.
  CHECK(combat::AimOf(false, true, true, combat::kShotAtReach + 0.01f) == ShotAim::Nobody);
  // No combat target, no point, or an unread distance: nobody.
  CHECK(combat::AimOf(false, false, true, 0.f) == ShotAim::Nobody);
  CHECK(combat::AimOf(false, true, false, 0.f) == ShotAim::Nobody);
  CHECK(combat::AimOf(false, true, true, -1.f) == ShotAim::Nobody);
}

TEST_CASE(
    "our last blow on a proxy: a kill, or a knock-out when non-lethal and it can be defeated") {
  using combat::OwnBlow;
  CHECK(combat::LastBlowOf(50.f, 40.f, false, true) == OwnBlow::Kill);
  CHECK(combat::LastBlowOf(39.995f, 40.f, false, false) == OwnBlow::Kill);
  // A bleed tick's last 9.8 points on a ganger (pair-arms, 2026-12-02).
  CHECK(combat::LastBlowOf(9.8f, 9.8f, true, true) == OwnBlow::KnockOut);
  // Non-lethal on one whose record disables the defeated state: it dies.
  CHECK(combat::LastBlowOf(9.8f, 9.8f, true, false) == OwnBlow::Kill);
  // Not the last of its health, or nothing dealt.
  CHECK(combat::LastBlowOf(30.f, 40.f, false, true) == OwnBlow::NotLast);
  CHECK(combat::LastBlowOf(0.f, 0.f, false, true) == OwnBlow::NotLast);
}

TEST_CASE(
    "a puppet is seen by our NPCs unless its V's camo blocks or it watches the host's moment") {
  CHECK(combat::PuppetSeen(0, false));
  // Crouched (bit 4) is still seen, and so is a plain camo (1), as V's own
  // visible object stays on under it; the blocking camo (3) not.
  CHECK(combat::PuppetSeen(4, false));
  CHECK(combat::PuppetSeen(1, false));
  CHECK(combat::PuppetSeen(5, false));
  CHECK_FALSE(combat::PuppetSeen(3, false));
  // A spectator is parked out of sight.
  CHECK_FALSE(combat::PuppetSeen(0, true));
}

TEST_CASE("our NPCs look at a puppet at its chest, crouched lower, never at its feet") {
  using combat::PuppetSightHeight;
  // Standing, as vanilla V's chest point (TweakDB's values).
  CHECK(PuppetSightHeight(0, 1.3f, 0.6f) == 1.3f);
  // Crouched (bit 4), with or without a camo.
  CHECK(PuppetSightHeight(4, 1.3f, 0.6f) == 0.6f);
  CHECK(PuppetSightHeight(5, 1.3f, 0.6f) == 0.6f);
  CHECK(PuppetSightHeight(1, 1.3f, 0.6f) == 1.3f);
  // What TweakDB gives is taken as it is.
  CHECK(PuppetSightHeight(0, 1.5f, 0.7f) == 1.5f);
  CHECK(PuppetSightHeight(4, 1.5f, 0.7f) == 0.7f);
  // None given (0 or less): vanilla's, never the feet (pair-blade-deflect
  // 2026-12-22: a point at the feet, the body a few mm under the floor,
  // was never seen).
  CHECK(PuppetSightHeight(0, 0.f, 0.f) == combat::kPuppetSightChest);
  CHECK(PuppetSightHeight(4, -1.f, 0.f) == combat::kPuppetSightCrouch);
  for (std::int32_t flags = 0; flags < 8; ++flags)
    CHECK(PuppetSightHeight(flags, 0.f, 0.f) >= 0.5f);
}

TEST_CASE("our NPC's senses trace a puppet as far from our V as it fights or is near one") {
  // Neither hostile to a puppet nor near one: the preset's own (no override).
  CHECK(combat::PuppetSightTick(true, false, 80.f, 9.8f) == 0.f);
  CHECK(combat::PuppetSightTick(true, false, 1e9f, 9.8f) == 0.f);
  // Dead: none.
  CHECK(combat::PuppetSightTick(false, true, 4.5f, 9.8f) == 0.f);
  // The knife ganger 9.8 m from the host's V, hostile to the puppet: past
  // our V by a step, rounded up to the step.
  CHECK(combat::PuppetSightTick(true, true, 4.5f, 9.8f) == 50.f);
  CHECK(combat::PuppetSightTick(true, true, 300.f, 0.f) == 25.f);
  CHECK(combat::PuppetSightTick(true, true, 4.5f, 25.f) == 50.f);
  CHECK(combat::PuppetSightTick(true, true, 4.5f, 25.1f) == 75.f);
  // Near a puppet (stealth: a guard watching the partner), not hostile.
  CHECK(combat::PuppetSightTick(true, false, 50.f, 120.f) == 150.f);
  // A distance it cannot read is no distance.
  CHECK(combat::PuppetSightTick(true, true, 4.5f, -1.f) == 25.f);
  CHECK(combat::PuppetSightTick(true, false, std::numeric_limits<float>::quiet_NaN(), 9.8f) == 0.f);
}

TEST_CASE("our NPC's sight of a puppet is kept between its rounds, counted afresh after a gap") {
  using combat::PuppetSeenSince;
  // First seen: from now. Not seen and never was: none.
  CHECK(PuppetSeenSince(true, -1.f, 0.f, 10.f, 1.f) == 10.f);
  CHECK(PuppetSeenSince(false, -1.f, 0.f, 10.f, 1.f) == -1.f);
  // Seen again a round later: kept.
  CHECK(PuppetSeenSince(true, 10.f, 10.f, 10.1f, 1.f) == 10.f);
  // Lost a moment (within the engine's cooldown): kept, on either side.
  CHECK(PuppetSeenSince(false, 10.f, 12.f, 12.8f, 1.f) == 10.f);
  CHECK(PuppetSeenSince(true, 10.f, 12.f, 12.8f, 1.f) == 10.f);
  // Lost longer than the cooldown: gone; seen then, afresh.
  CHECK(PuppetSeenSince(false, 10.f, 12.f, 13.5f, 1.f) == -1.f);
  CHECK(PuppetSeenSince(true, 10.f, 12.f, 13.5f, 1.f) == 13.5f);
  // A cooldown under the look gap (or none): the gap holds, a round left
  // out is no loss.
  CHECK(combat::PuppetLookGap(0.f) == combat::kPuppetLookGap);
  CHECK(combat::PuppetLookGap(3.f) == 3.f);
  CHECK(PuppetSeenSince(true, 10.f, 10.f, 10.4f, 0.f) == 10.f);
  CHECK(PuppetSeenSince(true, 10.f, 10.f, 10.6f, 0.f) == 10.6f);
  // A clock that went back (a load): afresh.
  CHECK(PuppetSeenSince(true, 10.f, 12.f, 5.f, 1.f) == 5.f);
}

TEST_CASE("a shot at a puppet reads the NPC's own sight where the engine has none") {
  using combat::PuppetLineOfSight;
  // npcs-shoot-puppet's npc 280: no entry (read false), seeing the puppet
  // for 2 s; minimum 1 s, rate 1: 1 s of line of sight, so it may land.
  CHECK(PuppetLineOfSight(false, 0.f, true, 10.f, 11.95f, 12.f, 1.f, 1.f, 1.f) == 1.f);
  // Just seen: under the minimum, nothing yet (as V's first moment).
  CHECK(PuppetLineOfSight(false, 0.f, true, 10.f, 10.f, 10.5f, 1.f, 1.f, 1.f) == 0.f);
  // Behind a wall now: nothing, whatever it saw before.
  CHECK(PuppetLineOfSight(false, 0.f, false, 10.f, 11.95f, 12.f, 1.f, 1.f, 1.f) == 0.f);
  // Its last look too old (it was not sampled): nothing.
  CHECK(PuppetLineOfSight(false, 0.f, true, 10.f, 11.f, 12.f, 0.f, 1.f, 1.f) == 0.f);
  // The engine's cover trace counts when larger, alone when it does not see.
  CHECK(PuppetLineOfSight(true, 3.f, true, 10.f, 11.95f, 12.f, 1.f, 1.f, 1.f) == 3.f);
  CHECK(PuppetLineOfSight(true, 3.f, false, -1.f, 0.f, 12.f, 1.f, 1.f, 1.f) == 3.f);
  CHECK(PuppetLineOfSight(true, 0.f, true, 10.f, 11.95f, 12.f, 1.f, 1.f, 1.f) == 1.f);
  // The rate and minimum as the engine reads them: a rate not above 0 is 1,
  // a minimum not above 0 starts at 0.
  CHECK(PuppetLineOfSight(false, 0.f, true, 10.f, 11.95f, 12.f, 1.f, 0.5f, 2.f) == 3.5f);
  CHECK(PuppetLineOfSight(false, 0.f, true, 10.f, 11.95f, 12.f, 1.f, 0.f, 0.f) == 2.f);
  // No sight sampled: nothing.
  CHECK(PuppetLineOfSight(false, 0.f, true, -1.f, 0.f, 12.f, 1.f, 1.f, 1.f) == 0.f);
}

TEST_CASE("a V's status effect is worn for real by its puppet only when it is a mark") {
  // BaseStatusEffect.NetwatcherGeneral: VFX effectors only (a boss's grab mark).
  CHECK(combat::WornForReal(true, 0, 0, 0, 0, false));
  // A record our game lacks.
  CHECK_FALSE(combat::WornForReal(false, 0, 0, 0, 0, false));
  // Burning's damage ticks, a heal's stat pool, a stat modifier, an item,
  // AI data: gameplay, shown as a look only.
  CHECK_FALSE(combat::WornForReal(true, 0, 0, 0, 1, false));
  CHECK_FALSE(combat::WornForReal(true, 0, 1, 0, 0, false));
  CHECK_FALSE(combat::WornForReal(true, 2, 0, 0, 0, false));
  CHECK_FALSE(combat::WornForReal(true, 0, 0, 1, 0, false));
  CHECK_FALSE(combat::WornForReal(true, 0, 0, 0, 0, true));
}

TEST_CASE("our V is in a proxy's paired grab by its workspot, the grab's own hit, or its effects") {
  CHECK(combat::InPairedGrab(true, false, false));
  // The grab attack itself (NPCGrabAttack), before any workspot: its effects
  // start the pair (boss-animals, 2026-12-05 16:31).
  CHECK(combat::InPairedGrab(false, true, false));
  // SasquatchGrabAttackEffect's continuous blows while our V wears it.
  CHECK(combat::InPairedGrab(false, false, true));
  CHECK_FALSE(combat::InPairedGrab(false, false, false));
}

TEST_CASE("the melee grabs that find a player alone land only on their target's game") {
  // Sasquatch's SpecialGrabAttackNetwatcher: a Player-only sweep that never
  // met the puppet on its owner (boss-sasquatch, 2026-12-06).
  CHECK(combat::OnlyTargetsGameLands("melee", "grab"));
  CHECK(combat::OnlyTargetsGameLands("melee", "cerberus_grab_01"));
  CHECK(combat::OnlyTargetsGameLands("melee", "cerberus_grab_back"));
  CHECK(combat::OnlyTargetsGameLands("melee", "kurt_takedown_01"));
  CHECK(combat::OnlyTargetsGameLands("melee", "kurt_takedown_02"));
  CHECK(combat::OnlyTargetsGameLands("melee", "kurt_takedown_far_02"));
  // A swing, an impact, a stomp: their sweeps find NPC bodies (AI) too.
  CHECK_FALSE(combat::OnlyTargetsGameLands("melee", "swing"));
  CHECK_FALSE(combat::OnlyTargetsGameLands("melee", "impact"));
  CHECK_FALSE(combat::OnlyTargetsGameLands("melee", "stomp"));
  // Another effect set's tag of the same name is not this one's.
  CHECK_FALSE(combat::OnlyTargetsGameLands("explosion", "grab"));
  CHECK_FALSE(combat::OnlyTargetsGameLands("", ""));
}

TEST_CASE("a proxy makes only the grabs its owner hands it") {
  // Its own tree's grab at our V: refused (boss-cerberus 2026-12-21 10:02,
  // the partner's proxy grabbed before its owner started any grab).
  CHECK(combat::RefusesProxyGrab(true, true, false));
  // The grab its owner decided or handed (Shots.reds Grab): made.
  CHECK_FALSE(combat::RefusesProxyGrab(true, true, true));
  // A proxy's other attacks run as before (their hits are dropped here).
  CHECK_FALSE(combat::RefusesProxyGrab(true, false, false));
  // An NPC we run grabs on its own: the owner's grab.
  CHECK_FALSE(combat::RefusesProxyGrab(false, true, false));
  CHECK_FALSE(combat::RefusesProxyGrab(false, false, false));
}

TEST_CASE("a boss's grab at a puppet is decided by its owner's sweep, once") {
  using combat::GrabStep;
  using combat::OwnersGrab;
  // The puppet carries V's capsule: held while the attack may still find it.
  CHECK(OwnersGrab(true, false, 0.f) == GrabStep::Hold);
  CHECK(OwnersGrab(true, false, combat::kOwnersGrabWindow - 0.01f) == GrabStep::Hold);
  // Its sweep found the puppet: handed to that V's game, which plays V's half.
  CHECK(OwnersGrab(true, true, 0.5f) == GrabStep::Send);
  CHECK(OwnersGrab(true, true, 10.f) == GrabStep::Send);
  // Missed on the owner's game: no grab on any game.
  CHECK(OwnersGrab(true, false, combat::kOwnersGrabWindow) == GrabStep::Drop);
  // Not the owner's to decide (no capsule, owner_grab = off, the capsule
  // never found): handed at once, as before.
  CHECK(OwnersGrab(false, false, 0.f) == GrabStep::Send);
  CHECK(OwnersGrab(false, false, 10.f) == GrabStep::Send);

  CHECK(combat::OwnerDecidesGrab(true, true, 0));
  CHECK(combat::OwnerDecidesGrab(true, true, combat::kGrabMissesToFallBack - 1));
  CHECK_FALSE(combat::OwnerDecidesGrab(true, true, combat::kGrabMissesToFallBack));
  CHECK_FALSE(combat::OwnerDecidesGrab(false, true, 0));
  CHECK_FALSE(combat::OwnerDecidesGrab(true, false, 0));
}

TEST_CASE("a boss's pair: its owner decides the blows, our V leaves it with the owner's") {
  using combat::PairHit;
  // The owner: the grab's own hit is queued (that V's game makes the grab),
  // a blow of our pair on the puppet is sent, any other hit is not the pair's.
  CHECK(combat::OwnersPairHit(true, false) == PairHit::Grab);
  CHECK(combat::OwnersPairHit(true, true) == PairHit::Grab);
  CHECK(combat::OwnersPairHit(false, true) == PairHit::Blow);
  CHECK(combat::OwnersPairHit(false, false) == PairHit::None);

  // The guest: a grab handed to us (its owner cannot pair the puppet) plays
  // all here, blows included; one its owner decided keeps only the grab.
  CHECK(combat::KeepsPairBlow(true, true, false, false));
  CHECK(combat::KeepsPairBlow(true, true, true, false));
  CHECK(combat::KeepsPairBlow(true, true, true, true));
  CHECK_FALSE(combat::KeepsPairBlow(true, true, false, true));
  CHECK_FALSE(combat::KeepsPairBlow(false, true, true, false));
  CHECK_FALSE(combat::KeepsPairBlow(true, false, false, false));

  // The owner's blows of a pair that holds our V: at most its health left.
  // Cerberus's last blow, 261538 physical points, on a V with 300 left.
  const auto kill = combat::PairBlow({261538.f, 0.f, 0.f, 0.f}, 300.f, true, true);
  REQUIRE(kill.size() == 4);
  CHECK(kill[0] == doctest::Approx(300.f));
  CHECK(kill[1] == 0.f);
  // Split across types, scaled together.
  const auto split = combat::PairBlow({600.f, 200.f}, 400.f, true, false);
  CHECK(split[0] == doctest::Approx(300.f));
  CHECK(split[1] == doctest::Approx(100.f));
  // Under what is left: as it came. Nothing left (Cerberus's Health x0):
  // nothing.
  CHECK(combat::PairBlow({26.18f}, 300.f, true, true)[0] == doctest::Approx(26.18f));
  CHECK(combat::PairBlow({26.18f}, 0.f, true, true)[0] == 0.f);
  // The owner's pair holds our puppet, not our V here: none lands.
  CHECK(combat::PairBlow({26.18f, 4.f}, 300.f, false, true) == std::vector<float>{0.f, 0.f});
  // No pair of that NPC: as it came, whatever its size.
  CHECK(combat::PairBlow({261538.f}, 300.f, false, false)[0] == 261538.f);

  // Out of the pair: no longer up, at once; past the owner's longest pair.
  CHECK(combat::LeavesPair(0.f, false, false, false));
  CHECK(combat::LeavesPair(0.f, false, true, true));
  CHECK(combat::LeavesPair(combat::kPairMax + 0.01f, true, false, false));
  CHECK_FALSE(combat::LeavesPair(combat::kPairMax, true, false, false));
  // Decided by its owner: with the owner's NPC out of its workspot, after the
  // grace (its word that it went in may come after our V's).
  CHECK(combat::LeavesPair(combat::kPairGrace + 0.01f, true, true, false));
  CHECK_FALSE(combat::LeavesPair(combat::kPairGrace, true, true, false));
  CHECK_FALSE(combat::LeavesPair(5.f, true, true, true));
  // A pair played here alone (handed): its own end, or the longest one.
  CHECK_FALSE(combat::LeavesPair(5.f, true, false, false));
}

TEST_CASE("the owner's half of a pair ends once that V's game is done with it") {
  using combat::PairEnd;
  // Held: the V in its half, up, within the longest pair.
  CHECK(combat::OwnersPairEnd(5.f, true, true, true, true) == PairEnd::Holds);
  // Its half may begin after ours (1.4 s, boss-cerberus 2026-12-21).
  CHECK(combat::OwnersPairEnd(combat::kPairJoin, true, true, false, false) == PairEnd::Holds);
  CHECK(combat::OwnersPairEnd(combat::kPairJoin + 0.01f, true, true, false, false) ==
        PairEnd::NeverJoined);
  // The pair's last blow put that V out: at once.
  CHECK(combat::OwnersPairEnd(4.8f, true, false, true, false) == PairEnd::VictimDown);
  CHECK(combat::OwnersPairEnd(0.f, true, false, false, false) == PairEnd::VictimDown);
  // Out of its half after it was in it, past the grace.
  CHECK(combat::OwnersPairEnd(combat::kPairGrace + 0.01f, true, true, true, false) ==
        PairEnd::VictimLeft);
  CHECK(combat::OwnersPairEnd(combat::kPairGrace, true, true, true, false) == PairEnd::Holds);
  // Past the longest pair.
  CHECK(combat::OwnersPairEnd(combat::kPairMax + 0.01f, true, true, true, true) ==
        PairEnd::TooLong);
  // Our NPC out by itself (after the grace: its word that it went in comes
  // a tick late): over, nothing to take it out of.
  CHECK(combat::OwnersPairEnd(combat::kPairGrace + 0.01f, false, false, true, true) ==
        PairEnd::NpcOut);
  CHECK(combat::OwnersPairEnd(0.5f, false, true, false, false) == PairEnd::Holds);
}

TEST_CASE("a proxy's own hit on our V is kept only during a paired grab") {
  // The boss's grab blows while our V is held in its workspot (boss-animals).
  CHECK(combat::KeepsProxyHit(true, true));
  // Any other proxy hit: the owner's game hits the puppet and sends it.
  CHECK_FALSE(combat::KeepsProxyHit(true, false));
  // On something else than our V (another proxy, a prop): never.
  CHECK_FALSE(combat::KeepsProxyHit(false, true));
  CHECK_FALSE(combat::KeepsProxyHit(false, false));
}

TEST_CASE("a proxy's own hit acts on nothing by itself, but for a paired grab's blow") {
  using combat::ProxyHitStage;
  using combat::RunsProxyHitStage;
  const ProxyHitStage all[] = {ProxyHitStage::Damage, ProxyHitStage::Reaction,
                               ProxyHitStage::Effects};
  // The boss's grab blows while our V is held: every stage, as vanilla's.
  for (auto stage : all) {
    CHECK(RunsProxyHitStage(stage, true, true, false));
    CHECK(RunsProxyHitStage(stage, true, true, true));
  }
  // A quick melee on our V (arms-guest, 2026-12-05): no damage, and no
  // status effect (its QuickMeleeStun), defended or not.
  for (bool defended : {false, true}) {
    CHECK_FALSE(RunsProxyHitStage(ProxyHitStage::Damage, true, false, defended));
    CHECK_FALSE(RunsProxyHitStage(ProxyHitStage::Effects, true, false, defended));
  }
  // Its reaction on our V: only the block or parry our V played.
  CHECK_FALSE(RunsProxyHitStage(ProxyHitStage::Reaction, true, false, false));
  CHECK(RunsProxyHitStage(ProxyHitStage::Reaction, true, false, true));
  // On another target (a proxy hit by a proxy): no damage, no effects, the
  // reaction a look.
  for (bool grabbed : {false, true}) {
    CHECK_FALSE(RunsProxyHitStage(ProxyHitStage::Damage, false, grabbed, false));
    CHECK_FALSE(RunsProxyHitStage(ProxyHitStage::Effects, false, grabbed, false));
    CHECK(RunsProxyHitStage(ProxyHitStage::Reaction, false, grabbed, false));
  }
}

TEST_CASE("an NPC's shot hurts the car it strikes once, on its driver's game") {
  using combat::CarShot;
  using combat::NpcShotOnCar;
  // Every session of three: who runs the NPC, whose car, at whose V. The
  // shot is left to the game of the V it is aimed at.
  for (std::uint32_t npcOwner = 1; npcOwner <= 3; ++npcOwner)
    for (std::uint32_t carOwner = 1; carOwner <= 3; ++carOwner)
      for (std::uint32_t target = 1; target <= 3; ++target) {
        CAPTURE(npcOwner);
        CAPTURE(carOwner);
        CAPTURE(target);
        int hits = 0;
        for (std::uint32_t you = 1; you <= 3; ++you) {
          // The shot strikes something on the games that fire it: the NPC's
          // own (always) and the target's.
          if (you != npcOwner && you != target)
            continue;
          const bool toUs = you == target && npcOwner != you;
          const bool away = you == npcOwner && target != you;
          const auto here = NpcShotOnCar(npcOwner, carOwner, you, toUs, away);
          // On the NPC's own game a shot at a car it runs is the engine's
          // own to deal, whatever it was fired for.
          const bool engine = you == npcOwner && carOwner == you;
          CHECK((here != CarShot::Deal || carOwner == you));
          CHECK((here != CarShot::Tell || carOwner != you));
          hits += engine || here != CarShot::None ? 1 : 0;
        }
        CHECK(hits == 1);
      }
  // A vehicle nobody shares, an NPC nobody runs, no session.
  CHECK(NpcShotOnCar(1, 0, 2, true, false) == CarShot::None);
  CHECK(NpcShotOnCar(0, 2, 2, true, false) == CarShot::None);
  CHECK(NpcShotOnCar(1, 1, 0, true, false) == CarShot::None);
  // A proxy's hit its owner never left to us.
  CHECK(NpcShotOnCar(1, 2, 2, false, false) == CarShot::None);
}

// docs/architecture/combat.md, "Hits between NPCs".
TEST_CASE("a hit on a proxy is reported by who struck: our V, our NPC, never a friend") {
  using combat::ProxyHitReport;
  using combat::ReportOf;
  using combat::Striker;
  CHECK(ReportOf(Striker::OurV, false, false, 10.f, false, false) == ProxyHitReport::OurV);
  CHECK(ReportOf(Striker::OurNpc, false, false, 10.f, false, false) == ProxyHitReport::OurNpc);
  // Nothing measured: nothing, but for an instant kill.
  CHECK(ReportOf(Striker::OurNpc, false, false, 0.f, false, false) == ProxyHitReport::None);
  CHECK(ReportOf(Striker::OurNpc, false, false, 0.f, true, false) == ProxyHitReport::OurNpc);
  CHECK(ReportOf(Striker::OurV, false, false, std::nanf(""), false, false) == ProxyHitReport::None);
  // A friend of our NPC (one attitude group): vanilla drops the hit, unless
  // its instigator may shoot through friends.
  CHECK(ReportOf(Striker::OurNpc, true, false, 10.f, false, false) == ProxyHitReport::None);
  CHECK(ReportOf(Striker::OurNpc, true, true, 10.f, false, false) == ProxyHitReport::OurNpc);
  // Another game's hit (a proxy's, a remote V's puppet's): theirs.
  CHECK(ReportOf(Striker::Other, false, false, 10.f, true, false) == ProxyHitReport::None);
  // A device's real hit here (a turret's shot), a vehicle of our world's
  // collision: theirs to report, never on a friend but a collision's
  // (FriendlyFire: through friends).
  CHECK(ReportOf(Striker::OurDevice, false, false, 4.f, false, false) == ProxyHitReport::OurDevice);
  CHECK(ReportOf(Striker::OurDevice, true, false, 4.f, false, false) == ProxyHitReport::None);
  CHECK(ReportOf(Striker::OurVehicle, true, true, 60.f, false, false) ==
        ProxyHitReport::OurVehicle);
  // One every game plays on its own copy (a barrel's blast, our V's too): none.
  CHECK(ReportOf(Striker::OurDevice, false, false, 40.f, false, true) == ProxyHitReport::None);
  CHECK(ReportOf(Striker::OurV, false, false, 40.f, false, true) == ProxyHitReport::None);
}

TEST_CASE("a status effect on a proxy goes to its owner by who put it") {
  using combat::ForwardsEffectOf;
  using combat::ProxyHitReport;
  using combat::Striker;
  CHECK(ForwardsEffectOf(Striker::OurV, false) == ProxyHitReport::OurV);
  CHECK(ForwardsEffectOf(Striker::OurNpc, false) == ProxyHitReport::OurNpc);
  CHECK(ForwardsEffectOf(Striker::OurDevice, false) == ProxyHitReport::OurDevice);
  CHECK(ForwardsEffectOf(Striker::OurDevice, true) == ProxyHitReport::None);
  CHECK(ForwardsEffectOf(Striker::OurVehicle, false) == ProxyHitReport::OurVehicle);
  CHECK(ForwardsEffectOf(Striker::Other, false) == ProxyHitReport::None);
}

TEST_CASE("an NPC's damage over time with no body of that NPC at the owner is not put on twice") {
  using combat::PutsStrikersEffect;
  constexpr std::uint16_t npc = proto::kStrikeByNpc;
  // From its body (a proxy): the owner's ticks deal nothing, the striker's
  // come as strikes.
  CHECK(PutsStrikersEffect(npc, true, true));
  // From nobody: its ticks would hurt the NPC here as well.
  CHECK_FALSE(PutsStrikersEffect(npc, false, true));
  // Its look and behaviour alone (no ticks): from nobody all the same.
  CHECK(PutsStrikersEffect(npc, false, false));
  // A device's or a vehicle's (driven or not): their copy's ticks are the
  // only ones, the striker's game reports none.
  CHECK(PutsStrikersEffect(proto::kStrikeByDevice, false, true));
  CHECK(PutsStrikersEffect(proto::kStrikeByVehicle, false, true));
  CHECK(PutsStrikersEffect(proto::kStrikeByVehicle | npc, false, true));
  // A V's (no bits) never comes here, and goes on as before.
  CHECK(PutsStrikersEffect(0, false, true));
}

TEST_CASE("a striker is named as it fits: a V, an NPC, a device, a vehicle and its driver") {
  using combat::StrikerFits;
  constexpr proto::NpcId npc = 9, ours = 0x0200'0001;
  CHECK(StrikerFits(0, 0, 0, npc));
  CHECK_FALSE(StrikerFits(0, ours, 0, npc));
  CHECK_FALSE(StrikerFits(0, 0, 5, npc));
  CHECK(StrikerFits(proto::kStrikeByNpc, ours, 0, npc));
  CHECK(StrikerFits(proto::kStrikeByNpc, 0, 0, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByNpc, npc, 0, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByNpc, ours, 5, npc));
  CHECK(StrikerFits(proto::kStrikeByDevice, 0, 0xABCD'0000'1234ULL, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByDevice | proto::kStrikeByNpc, ours, 5, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByDevice | proto::kStrikeByVehicle, 0, 5, npc));
  CHECK(StrikerFits(proto::kStrikeByVehicle, 0, 0x0200'0005, npc));
  CHECK(StrikerFits(proto::kStrikeByVehicle | proto::kStrikeByNpc, ours, 0x0200'0005, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByVehicle, ours, 0x0200'0005, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeByVehicle, 0, 0x1'0000'0000ULL, npc));
  CHECK_FALSE(StrikerFits(proto::kStrikeCritical, 0, 0, npc));
}

TEST_CASE("an NPC's automatic fire on another game's NPC goes merged, a few strikes a second") {
  const auto byNpc = [](float damage, std::uint16_t flags = 0, proto::NpcId target = 9) {
    return proto::NpcStrike{.npc = target,
                            .damage = damage,
                            .poise = 1.f,
                            .flags = static_cast<std::uint16_t>(proto::kStrikeByNpc | flags),
                            .attackType = 10,
                            .attacker = 4};
  };
  combat::NpcStrikeMerger merger;
  // The first goes at once; the burst after it waits for its window.
  auto now = merger.Offer(byNpc(5.f), 1'000'000);
  REQUIRE(now.size() == 1);
  CHECK(now[0].damage == 5.f);
  CHECK(merger.Offer(byNpc(6.f, proto::kStrikeCritical), 1'050'000).empty());
  CHECK(merger.Offer(byNpc(7.f), 1'100'000).empty());
  CHECK(merger.Held() == 1);
  CHECK(merger.Due(1'150'000).empty());
  auto due = merger.Due(1'200'000);
  REQUIRE(due.size() == 1);
  CHECK(due[0].damage == 13.f);
  CHECK(due[0].poise == 2.f);
  CHECK((due[0].flags & proto::kStrikeCritical) != 0);
  CHECK(due[0].attacker == 4);
  // Fire held on: one strike per window.
  CHECK(merger.Offer(byNpc(1.f), 1'250'000).empty());
  CHECK(merger.Due(1'399'999).empty());
  CHECK(merger.Due(1'400'000).size() == 1);
  // A hit as its window ends, before Due: one strike with what waited.
  CHECK(merger.Offer(byNpc(1.f), 1'450'000).empty());
  auto late = merger.Offer(byNpc(2.f), 1'600'000);
  REQUIRE(late.size() == 1);
  CHECK(late[0].damage == 3.f);
  CHECK(merger.Due(1'799'999).empty());
  // Quiet: the pair is forgotten, and the next hit goes at once.
  CHECK(merger.Due(2'000'000).empty());
  CHECK(merger.Offer(byNpc(2.f), 2'100'000).size() == 1);
  // A killing blow takes what waited with it, at once.
  CHECK(merger.Offer(byNpc(3.f), 2'150'000).empty());
  auto kill = merger.Offer(byNpc(4.f, proto::kStrikeKillingBlow), 2'160'000);
  REQUIRE(kill.size() == 1);
  CHECK(kill[0].damage == 7.f);
  CHECK((kill[0].flags & proto::kStrikeKillingBlow) != 0);
  CHECK(merger.Held() == 0);
  // A non-lethal hit and a lethal one stay apart.
  CHECK(merger.Offer(byNpc(3.f), 2'200'000).empty());
  auto apart = merger.Offer(byNpc(4.f, proto::kStrikeNonlethal), 2'210'000);
  REQUIRE(apart.size() == 1);
  CHECK(apart[0].damage == 3.f);
  CHECK((apart[0].flags & proto::kStrikeNonlethal) == 0);
  CHECK(merger.Held() == 1);
  // Another target is another pair; a V's strike is never held.
  CHECK(merger.Offer(byNpc(1.f, 0, 10), 2'220'000).size() == 1);
  CHECK(merger.Offer(proto::NpcStrike{.npc = 9, .damage = 3.f}, 2'230'000).size() == 1);
  // What waited goes with its own damage only, not that of the one before.
  auto alone = merger.Due(2'500'000);
  REQUIRE(alone.size() == 1);
  CHECK(alone[0].damage == 4.f);
  CHECK((alone[0].flags & proto::kStrikeNonlethal) != 0);
  // The same as the window ends (Due not asked since): both go, neither lost.
  combat::NpcStrikeMerger over;
  CHECK(over.Offer(byNpc(1.f), 0).size() == 1);
  CHECK(over.Offer(byNpc(3.f), 50'000).empty());
  const auto both = over.Offer(byNpc(4.f, proto::kStrikeNonlethal), 300'000);
  REQUIRE(both.size() == 2);
  CHECK(both[0].damage == 3.f);
  CHECK((both[0].flags & proto::kStrikeNonlethal) == 0);
  CHECK(both[1].damage == 4.f);
  CHECK((both[1].flags & proto::kStrikeNonlethal) != 0);
  // The lowest minimum health of the merged hits is kept, whichever came
  // first.
  auto floor = byNpc(1.f);
  floor.minHealth = 10.f;
  CHECK(combat::Merged(floor, byNpc(1.f)).minHealth == 0.f);
  CHECK(combat::Merged(byNpc(1.f), floor).minHealth == 0.f);
  // Beyond kNpcStrikePairs pairs held at once, each goes as it comes.
  combat::NpcStrikeMerger full;
  for (proto::NpcId target = 1; target <= combat::kNpcStrikePairs; ++target)
    CHECK(full.Offer(byNpc(1.f, 0, target), 0).size() == 1);
  CHECK(full.Offer(byNpc(1.f, 0, 1), 1).empty());
  CHECK(full.Offer(byNpc(1.f, 0, 999), 1).size() == 1);
  CHECK(full.Offer(byNpc(1.f, 0, 999), 2).size() == 1); // no window of its own
  // A turret's burst merges per device and target, apart from an NPC's.
  combat::NpcStrikeMerger turret;
  const proto::NpcStrike shot{
      .npc = 9, .damage = 4.f, .flags = proto::kStrikeByDevice, .source = 0xC0FFEE};
  CHECK(turret.Offer(shot, 0).size() == 1);
  CHECK(turret.Offer(shot, 50'000).empty());
  CHECK(turret.Offer(byNpc(1.f), 60'000).size() == 1);
  auto burst = turret.Due(200'000);
  REQUIRE(burst.size() == 1);
  CHECK(burst[0].source == 0xC0FFEE);
}

TEST_CASE("who struck a proxy, by what the hit says; the bits that name it") {
  using combat::HitFacts;
  using combat::ProxyHitReport;
  using combat::Striker;
  using combat::StrikerOf;
  CHECK(StrikerOf({}) == Striker::Other);
  CHECK(StrikerOf({.instigator = true, .byOurV = true}) == Striker::OurV);
  CHECK(StrikerOf({.instigator = true, .byOurNpc = true}) == Striker::OurNpc);
  CHECK(StrikerOf({.instigator = true, .byRemoteV = true}) == Striker::Other);
  // A vehicle's collision: our V at its wheel, else a vehicle of ours, else
  // a copy's (its owner's game's), even with our NPC at its wheel.
  CHECK(StrikerOf({.instigator = true, .byOurV = true, .vehicleCollision = true}) == Striker::OurV);
  CHECK(
      StrikerOf(
          {.instigator = true, .byOurNpc = true, .vehicleCollision = true, .vehicleOurs = true}) ==
      Striker::OurVehicle);
  CHECK(StrikerOf({.vehicleCollision = true, .vehicleOurs = true}) == Striker::OurVehicle);
  CHECK(StrikerOf({.instigator = true, .byOurNpc = true, .vehicleCollision = true}) ==
        Striker::Other);
  // A device's: our V's when it set it off, a remote V's theirs, else the
  // device's, whatever NPC it names.
  CHECK(StrikerOf({.instigator = true, .byOurV = true, .device = true}) == Striker::OurV);
  CHECK(StrikerOf({.instigator = true, .byRemoteV = true, .device = true}) == Striker::Other);
  CHECK(StrikerOf({.instigator = true, .device = true}) == Striker::OurDevice);
  CHECK(StrikerOf({.device = true}) == Striker::OurDevice);
  CHECK(combat::StrikerBy(ProxyHitReport::OurV, false) == 0);
  CHECK(combat::StrikerBy(ProxyHitReport::OurNpc, false) == proto::kStrikeByNpc);
  CHECK(combat::StrikerBy(ProxyHitReport::OurDevice, true) == proto::kStrikeByDevice);
  CHECK(combat::StrikerBy(ProxyHitReport::OurVehicle, false) == proto::kStrikeByVehicle);
  CHECK(combat::StrikerBy(ProxyHitReport::OurVehicle, true) ==
        (proto::kStrikeByVehicle | proto::kStrikeByNpc));
}

TEST_CASE("an enemy a partner brought down pays who took part, once") {
  using combat::Fallen;
  using combat::TookPart;
  using combat::TookPartIn;
  const Fallen near{.byPlayer = true, .metres = 20.f, .fighter = true};
  CHECK(TookPartIn(near) == TookPart::None); // standing by

  // A tenth of its health; a stray bullet in a big one is none, a boss's
  // twentieth is.
  auto hurt = near;
  hurt.share = 10.f;
  hurt.hurtAgo = 5.f;
  CHECK(TookPartIn(hurt) == TookPart::Damage);
  hurt.share = 9.9f;
  CHECK(TookPartIn(hurt) == TookPart::None);
  hurt.boss = true;
  CHECK(TookPartIn(hurt) == TookPart::Damage);
  hurt.share = 4.9f;
  CHECK(TookPartIn(hurt) == TookPart::None);
  hurt.share = 40.f;
  hurt.hurtAgo = 121.f; // another fight of it
  CHECK(TookPartIn(hurt) == TookPart::None);
  hurt.hurtAgo = -1.f;
  CHECK(TookPartIn(hurt) == TookPart::None);

  // The netrunner, the driver.
  auto hack = near;
  hack.effectAgo = 60.f;
  CHECK(TookPartIn(hack) == TookPart::Effect);
  hack.effectAgo = 61.f;
  CHECK(TookPartIn(hack) == TookPart::None);
  auto car = near;
  car.sameCar = true;
  CHECK(TookPartIn(car) == TookPart::Car);

  // The same fight: it fought our V too, which did its part in another enemy
  // close by.
  auto beside = near;
  beside.foughtAgo = 0.f;
  CHECK(TookPartIn(beside) == TookPart::None); // seen, idle
  beside.deedAgo = 20.f;
  beside.deedMetres = 30.f;
  CHECK(TookPartIn(beside) == TookPart::Beside);
  for (const auto change :
       {+[](Fallen &f) { f.metres = 51.f; }, +[](Fallen &f) { f.fighter = false; },
        +[](Fallen &f) { f.foughtAgo = 11.f; }, +[](Fallen &f) { f.foughtAgo = -1.f; },
        +[](Fallen &f) { f.deedAgo = 21.f; }, +[](Fallen &f) { f.deedMetres = 31.f; },
        +[](Fallen &f) { f.deedMetres = -1.f; }}) {
    auto no = beside;
    change(no);
    CHECK(TookPartIn(no) == TookPart::None);
  }
  // The one who revives, or lies there: the enemies let it go.
  auto help = near;
  help.foughtAgo = 120.f;
  help.helpAgo = 0.f;
  CHECK(TookPartIn(help) == TookPart::Beside);
  help.helpAgo = 11.f;
  CHECK(TookPartIn(help) == TookPart::None);
  help.helpAgo = 0.f;
  help.foughtAgo = -1.f; // no fight of ours
  CHECK(TookPartIn(help) == TookPart::None);

  // Two players at a camp of ten, one clears it, the other hurts something
  // now and then: nothing for an enemy that never fought it, whatever it does.
  auto camp = near;
  camp.metres = 45.f;
  for (float ago = 0.f; ago < 30.f; ago += 5.f) {
    camp.deedAgo = ago;
    camp.deedMetres = 45.f;
    camp.foughtAgo = -1.f;
    CHECK(TookPartIn(camp) == TookPart::None);
    camp.foughtAgo = 0.f; // seen, but its deed is elsewhere
    CHECK(TookPartIn(camp) == TookPart::None);
  }

  // Whatever the part: once, by a player's hand, in reach, in our world.
  hurt.hurtAgo = 0.f;
  for (const auto &part : {hurt, car}) {
    CHECK(TookPartIn(part) != TookPart::None);
    auto no = part;
    no.paid = true;
    CHECK(TookPartIn(no) == TookPart::None);
    no = part;
    no.byPlayer = false;
    CHECK(TookPartIn(no) == TookPart::None);
    no = part;
    no.elsewhere = true;
    CHECK(TookPartIn(no) == TookPart::None);
    for (const float metres : {100.5f, -1.f, std::nanf("")}) {
      no = part;
      no.metres = metres;
      CHECK(TookPartIn(no) == TookPart::None);
    }
  }
}

TEST_CASE("our V's combat: the engine's count, and what decides once it is lost") {
  using namespace combat;
  using enum combat::HuntWord;
  // The engine counts: never in, never out, whoever is seen and however long.
  for (const bool held : {false, true})
    for (const bool others : {false, true})
      for (const bool found : {false, true})
        for (const float quiet : {0.f, 2.f, 10.f, 60.f}) {
          const auto word =
              HuntWordOf({.held = held, .others = others, .found = found, .quietFor = quiet});
          CHECK(word != In);
          CHECK(word != Out);
          // Odd: in combat, and nobody known for ten seconds.
          CHECK((word == Odd) == (held && !others && !found && quiet >= kHuntQuiet));
        }
  // Lost: in and out by who is found, and by the others' word.
  Hunt lost{.countLost = true};
  lost.found = true;
  CHECK(HuntWordOf(lost) == In);
  lost.held = true;
  CHECK(HuntWordOf(lost) == Keep);
  lost.found = false;
  lost.quietFor = kHuntQuietLost - 0.5f;
  CHECK(HuntWordOf(lost) == Keep);
  lost.quietFor = kHuntQuietLost;
  CHECK(HuntWordOf(lost) == Out);
  // pair-arms, 2026-12-27: the host's NPC holds our V, nobody of ours does.
  lost.others = true;
  lost.quietFor = 60.f;
  CHECK(HuntWordOf(lost) == Keep);
  // No time read: nothing.
  lost.others = false;
  lost.quietFor = std::nanf("");
  CHECK(HuntWordOf(lost) == Keep);
  lost.countLost = false;
  CHECK(HuntWordOf(lost) == Keep);
}
