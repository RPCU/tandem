// The rules Traffic.reds asks (docs/architecture/traffic.md): what is shared
// and how far, a car stopping for a V on foot, the checks' timers, a proxy
// as its owner says it stands, hand-overs, a vehicle's flags.

#include "tandem/traffic.hpp"

#include <cmath>
#include <doctest/doctest.h>

#include <algorithm>
#include <string>
#include <vector>

using namespace tandem;
using traffic::Leftover;
using traffic::Respawned;
using traffic::Retire;
using traffic::Wreck;
using traffic::Yield;

TEST_CASE("traffic rules: shared within 120 m, kept to 150, a racer to 1500; the nearest first") {
  CHECK(traffic::ShareReach(false) == 120.0f);
  CHECK(traffic::KeepReach(false) == 150.0f);
  CHECK(traffic::ShareReach(true) == 1500.0f);
  CHECK(traffic::KeepReach(true) == 1500.0f);
  CHECK(traffic::KeepsShared(false, false, 150.0f, 150.0f));
  CHECK_FALSE(traffic::KeepsShared(false, false, 150.1f, 150.0f));
  CHECK_FALSE(traffic::KeepsShared(true, false, 1.0f, 150.0f));
  CHECK_FALSE(traffic::KeepsShared(false, true, 1.0f, 150.0f));
  // Our area, or a racer; never held back, away, or known already.
  CHECK(traffic::MayAnnounce(true, false, false, false, false));
  CHECK(traffic::MayAnnounce(false, true, false, false, false));
  CHECK_FALSE(traffic::MayAnnounce(false, false, false, false, false));
  CHECK_FALSE(traffic::MayAnnounce(true, false, true, false, false));
  CHECK_FALSE(traffic::MayAnnounce(true, false, false, true, false));
  CHECK_FALSE(traffic::MayAnnounce(true, false, false, false, true));
  // A police car with its crew aboard, anywhere; not one parked (nobody at
  // the wheel), a wreck, or another car.
  CHECK(traffic::UnitAboard(proto::kTrafficPolice));
  CHECK(traffic::UnitAboard(proto::kTrafficPolice | proto::kTrafficSiren | proto::kTrafficLights));
  CHECK_FALSE(traffic::UnitAboard(proto::kTrafficPolice | proto::kTrafficParked));
  CHECK_FALSE(traffic::UnitAboard(proto::kTrafficPolice | proto::kTrafficDestroyed));
  CHECK_FALSE(traffic::UnitAboard(0));
  // Announced whatever area we own: a racer of ours (any flags), or a police
  // car with its crew aboard; nothing else.
  CHECK(traffic::AnnouncedAnywhere(0, true));
  CHECK(traffic::AnnouncedAnywhere(proto::kTrafficParked, true));
  CHECK(traffic::AnnouncedAnywhere(proto::kTrafficPolice, false));
  CHECK_FALSE(traffic::AnnouncedAnywhere(proto::kTrafficPolice | proto::kTrafficParked, false));
  CHECK_FALSE(traffic::AnnouncedAnywhere(proto::kTrafficLights, false));
  CHECK_FALSE(traffic::UnitAboard(proto::kTrafficSiren));
  // Cars and bikes; any AV only for the share; never the NCART, a player's
  // car, a body we made, one taken.
  CHECK(traffic::Shareable(true, false, false, false, false, false, false));
  CHECK(traffic::Shareable(false, true, false, true, false, false, false));
  CHECK_FALSE(traffic::Shareable(false, true, false, false, false, false, false));
  CHECK_FALSE(traffic::Shareable(false, true, true, true, false, false, false));
  CHECK_FALSE(traffic::Shareable(false, false, false, true, false, false, false));
  CHECK_FALSE(traffic::Shareable(true, false, false, true, true, false, false));
  CHECK_FALSE(traffic::Shareable(true, false, false, true, false, true, false));
  CHECK_FALSE(traffic::Shareable(false, true, false, true, false, false, true));
  // The share full: the nearest left out waits; a racer never does.
  CHECK(traffic::Waits(false, false, 90.0f, 0.0f));
  CHECK(traffic::Waits(false, true, 30.0f, 40.0f));
  CHECK_FALSE(traffic::Waits(false, true, 40.0f, 40.0f));
  CHECK_FALSE(traffic::Waits(true, false, 1.0f, 0.0f));
  CHECK(traffic::Swaps(30.0f, 50.0f));
  CHECK_FALSE(traffic::Swaps(30.0f, 49.9f));
}

TEST_CASE(
    "traffic rules: a crowd car stops for a V on foot in its lane and drives on a second later") {
  CHECK(traffic::YieldLooks(1, 0, true));
  CHECK(traffic::YieldLooks(1, 16 | 32 | 128, true)); // a siren, lit, abandoned
  CHECK_FALSE(traffic::YieldLooks(0, 0, true));
  CHECK_FALSE(traffic::YieldLooks(1, 0, false));
  for (const int flag : {1, 2, 4, 64})
    CHECK_FALSE(traffic::YieldLooks(1, flag, true));
  CHECK(traffic::SpeedSample(1.0f, 0.5f));
  CHECK_FALSE(traffic::SpeedSample(0.0f, 0.5f));
  CHECK_FALSE(traffic::SpeedSample(1.0f, 0.05f));
  CHECK_FALSE(traffic::SpeedSample(1.0f, 1.0f));
  // 1.5 s of its speed ahead, 5 m at least, 25 at most, from its nose.
  CHECK(traffic::LaneReach(0.0f, 0.0f) == 7.5f);
  CHECK(traffic::LaneReach(10.0f, 0.0f) == 17.5f);
  CHECK(traffic::LaneReach(0.0f, 10.0f) == 17.5f);
  CHECK(traffic::LaneReach(1.0f, 100.0f) == 27.5f);
  const proto::Vec3 at{0.0f, 0.0f, 0.0f}, forward{0.0f, 1.0f, 0.0f}, right{1.0f, 0.0f, 0.0f};
  const std::vector<proto::Vec3> ahead{{0.5f, 10.0f, 0.0f}};
  CHECK(traffic::LaneBlocked(at, forward, right, 17.5f, ahead));
  CHECK_FALSE(traffic::LaneBlocked(at, forward, right, 9.0f, ahead));
  const std::vector<proto::Vec3> beside{{1.9f, 5.0f, 0.0f}}, behind{{0.0f, -2.0f, 0.0f}},
      above{{0.0f, 5.0f, 2.6f}}, none{};
  CHECK_FALSE(traffic::LaneBlocked(at, forward, right, 17.5f, beside));
  CHECK_FALSE(traffic::LaneBlocked(at, forward, right, 17.5f, behind));
  CHECK_FALSE(traffic::LaneBlocked(at, forward, right, 17.5f, above));
  CHECK_FALSE(traffic::LaneBlocked(at, forward, right, 17.5f, none));
  const std::vector<proto::Vec3> two{{5.0f, 5.0f, 0.0f}, {-1.0f, 3.0f, 1.0f}};
  CHECK(traffic::LaneBlocked(at, forward, right, 17.5f, two));
  // Handed over: 16777289 and 16777284 (pair-traffic-drivers, 2026-12-26), as
  // they stood when the first joined the lane 6.9 m on, in the second.
  const float yaw = 20.25f * 3.14159265f / 180.0f;
  const proto::Vec3 way{-std::sin(yaw), std::cos(yaw), 0.0f},
      side{std::cos(yaw), std::sin(yaw), 0.0f};
  const std::vector<proto::Vec3> queued{{-1058.55f, 1841.26f, 34.14f}};
  const proto::Vec3 stood{-1054.89f, 1834.39f, 32.72f};
  CHECK_FALSE(traffic::JoinsNow(0.0f, stood, way, side, queued));
  CHECK(traffic::JoinsNow(8.0f, stood, way, side, queued)); // on the move: at once
  CHECK(traffic::JoinsNow(0.0f, stood, way, side, none));
  const std::vector<proto::Vec3> far{{-1062.2f, 1854.6f, 34.0f}}; // 21 m ahead
  CHECK(traffic::JoinsNow(0.0f, stood, way, side, far));
  // 13 m ahead, behind the farthest one was ever put on by: it goes.
  const std::vector<proto::Vec3> next{{stood.x + 13.f * way.x, stood.y + 13.f * way.y, stood.z}};
  CHECK(traffic::JoinsNow(0.0f, stood, way, side, next));
  CHECK_FALSE(traffic::JoinOff(32));
  CHECK_FALSE(traffic::JoinOff(33));
  CHECK(traffic::JoinOff(4));
  CHECK(traffic::JoinOff(128 | 32));
  CHECK(traffic::YieldStep(true, false, 0.0f, 5.0f) == Yield::Blocked);
  CHECK(traffic::YieldStep(true, true, 4.0f, 5.0f) == Yield::Blocked);
  CHECK(traffic::YieldStep(false, false, 0.0f, 5.0f) == Yield::Keep);
  CHECK(traffic::YieldStep(false, true, 0.0f, 5.0f) == Yield::Clearing);
  CHECK(traffic::YieldStep(false, true, 4.0f, 5.0f) == Yield::Keep);
  CHECK(traffic::YieldStep(false, true, 4.0f, 5.1f) == Yield::DriveOn);
  // The same anywhere in the city, heading anywhere: a V 6 m ahead in the
  // lane stops the car, one in the next lane, behind it or on the bridge
  // above does not.
  const proto::Vec3 street{-1'240.f, 1'870.f, 34.f};
  for (float turn = 0.f; turn < 6.28f; turn += 0.7f) {
    CAPTURE(turn);
    const proto::Vec3 way{-std::sin(turn), std::cos(turn), 0.f};
    const proto::Vec3 across{std::cos(turn), std::sin(turn), 0.f};
    const auto blocked = [&](float along, float aside, float up) {
      const proto::Vec3 spot[]{{street.x + way.x * along + across.x * aside,
                                street.y + way.y * along + across.y * aside, street.z + up}};
      return traffic::LaneBlocked(street, way, across, 17.5f, spot);
    };
    CHECK(blocked(6.f, 0.5f, 0.f));
    CHECK(blocked(17.f, 0.f, 0.f));
    CHECK_FALSE(blocked(18.f, 0.f, 0.f));
    CHECK_FALSE(blocked(6.f, 4.f, 0.f));
    CHECK_FALSE(blocked(6.f, -4.f, 0.f));
    CHECK_FALSE(blocked(-6.f, 0.f, 0.f));
    CHECK_FALSE(blocked(6.f, 0.f, 6.f));
  }
}

TEST_CASE("traffic rules: the checks' timers: rebuilt 20 s, missing 2 s, a body asked again 3, 6, "
          "12... 60") {
  // A body newly ready is looked for in sight for a second, then no more.
  CHECK(traffic::SightPending(0.f));
  CHECK(traffic::SightPending(traffic::kSightWindow));
  CHECK_FALSE(traffic::SightPending(traffic::kSightWindow + 0.01f));
  CHECK_FALSE(traffic::SightPending(-1.f));
  CHECK(traffic::Rebuilt(10.0f, 29.9f));
  CHECK_FALSE(traffic::Rebuilt(10.0f, 30.0f));
  CHECK_FALSE(traffic::Rebuilt(0.0f, 1.0f));
  CHECK(traffic::MissingDue(1.0f, 3.1f));
  CHECK_FALSE(traffic::MissingDue(1.0f, 3.0f));
  CHECK(traffic::ProxyChecked(false, false, false, true));
  CHECK(traffic::ProxyChecked(false, false, true, false));
  CHECK_FALSE(traffic::ProxyChecked(false, false, true, true)); // our world's body still here
  CHECK_FALSE(traffic::ProxyChecked(true, false, false, false));
  CHECK_FALSE(traffic::ProxyChecked(false, true, false, false));
  CHECK(traffic::RespawnWait(0) == 3.0f);
  CHECK(traffic::RespawnWait(1) == 6.0f);
  CHECK(traffic::RespawnWait(4) == 48.0f);
  CHECK(traffic::RespawnWait(5) == 60.0f);
  CHECK(traffic::RespawnDue(true, 1.0f, 3.0f, 4.1f));
  CHECK_FALSE(traffic::RespawnDue(true, 1.0f, 3.0f, 4.0f));
  CHECK(traffic::RespawnDue(false, 1.0f, 3.0f, 1.3f)); // never asked for: a quarter second
  CHECK_FALSE(traffic::RespawnDue(false, 1.0f, 3.0f, 1.25f));
  CHECK(traffic::RespawnSaid(true, true, 1) == Respawned::First);
  CHECK(traffic::RespawnSaid(false, true, 1) == Respawned::Rebuilt);
  CHECK(traffic::RespawnSaid(false, true, 2) == Respawned::Fallback);
  CHECK(traffic::RespawnSaid(false, false, 1) == Respawned::Fallback);
  CHECK(traffic::Orphaned(false, false, false, 2, 3));
  CHECK_FALSE(traffic::Orphaned(true, false, false, 2, 3));
  CHECK_FALSE(traffic::Orphaned(false, true, false, 2, 3));
  CHECK_FALSE(traffic::Orphaned(false, false, true, 2, 3));
  CHECK_FALSE(traffic::Orphaned(false, false, false, 3, 3));
}

TEST_CASE("traffic rules: our vehicles' id counter goes on, never 0, past a save loaded") {
  CHECK(traffic::NextCounter(0) == 1);
  CHECK(traffic::NextCounter(1) == 2);
  CHECK(traffic::NextCounter(0xFFFFFE) == 0xFFFFFF);
  CHECK(traffic::NextCounter(0xFFFFFF) == 1);
  // Within the 24 bits an id keeps for its counter.
  CHECK(proto::TrafficOwner(proto::MakeTrafficId(3, traffic::NextCounter(0xFFFFFF))) == 3);
}

TEST_CASE("traffic rules: a proxy as its owner says: its look, its wreck, its health, its lamps") {
  CHECK(traffic::TakesLook(true, true, true, true));
  CHECK_FALSE(traffic::TakesLook(false, true, true, true));
  CHECK_FALSE(traffic::TakesLook(true, false, true, true)); // a body of our making has it
  CHECK_FALSE(traffic::TakesLook(true, true, false, true));
  CHECK_FALSE(traffic::TakesLook(true, true, true, false));
  CHECK(traffic::WreckStep(true, false, true) == Wreck::Put);
  CHECK(traffic::WreckStep(true, false, false) == Wreck::Blow);
  CHECK(traffic::WreckStep(true, true, false) == Wreck::Keep);
  CHECK(traffic::WreckStep(false, true, false) == Wreck::Health);
  CHECK(traffic::WreckLook(true, false));
  CHECK_FALSE(traffic::WreckLook(true, true));
  CHECK_FALSE(traffic::WreckLook(false, false));
  CHECK(traffic::ShownHealth(0.0f) == doctest::Approx(2.0f));
  CHECK(traffic::ShownHealth(0.5f) == 50.0f);
  CHECK(traffic::ShownHealth(3.0f) == 100.0f);
  CHECK(traffic::Lamps(32) == 2);
  CHECK(traffic::Lamps(16) == 1);
  CHECK(traffic::LampsSay(2, 1, false, false));
  CHECK_FALSE(traffic::LampsSay(2, 2, false, false));
  CHECK_FALSE(traffic::LampsSay(2, 1, true, false));
  CHECK_FALSE(traffic::LampsSay(2, 1, false, true));
  CHECK(traffic::LampsCheck(false, 1.0f, 3.0f, 0));
  CHECK_FALSE(traffic::LampsCheck(false, 1.0f, 2.9f, 0));
  CHECK(traffic::LampsCheck(false, 5.0f, 3.0f, 0)); // the clock went back
  CHECK_FALSE(traffic::LampsCheck(true, 1.0f, 3.0f, 0));
  CHECK_FALSE(traffic::LampsCheck(false, 1.0f, 3.0f, 4)); // a wreck
}

TEST_CASE("traffic rules: hand-overs, retiring a proxy, what a vehicle says, our hit's kind") {
  CHECK_FALSE(traffic::CarGiveRefused(true, false, false, false, false, false));
  CHECK(traffic::CarGiveRefused(false, false, false, false, false, false));
  CHECK(traffic::CarGiveRefused(true, true, false, false, false, false));
  CHECK(traffic::CarGiveRefused(true, false, true, false, false, false));
  CHECK(traffic::CarGiveRefused(true, false, false, true, false, false));
  CHECK(traffic::CarGiveRefused(true, false, false, false, true, false));
  CHECK(traffic::CarGiveRefused(true, false, false, false, false, true));
  // StaysInOurTraffic(crowd, managed, takerDrivesIt): our traffic's own car
  // stays ours; a body tandem spawned (a proxy become ours) or a car that is
  // not the crowd's goes; so does ours when the taker drives it remotely.
  CHECK(traffic::StaysInOurTraffic(true, false, false));
  CHECK_FALSE(traffic::StaysInOurTraffic(true, true, false));
  CHECK_FALSE(traffic::StaysInOurTraffic(false, false, false));
  CHECK_FALSE(traffic::StaysInOurTraffic(true, false, true));
  // LeftOnRebuild(reason): a load or a fast travel leaves our vehicles to
  // heirs; a join, a time skip or a frozen game keeps them ours.
  CHECK(traffic::LeftOnRebuild(proto::kEpochLoading));
  CHECK(traffic::LeftOnRebuild(proto::kEpochFastTravel));
  CHECK_FALSE(traffic::LeftOnRebuild(proto::kEpochJoin));
  CHECK_FALSE(traffic::LeftOnRebuild(proto::kEpochTimeSkip));
  CHECK_FALSE(traffic::LeftOnRebuild(proto::kEpochFrozen));
  CHECK_FALSE(traffic::LeftOnRebuild(proto::kEpochMoved));
  // ShownLongEnough(since, now): a taker shown a vehicle this long has its
  // body; sooner, or a clock that went back, it is not offered yet.
  CHECK(traffic::ShownLongEnough(1'000'000, 1'000'000 + traffic::kShownBeforeHandoverUs));
  CHECK_FALSE(traffic::ShownLongEnough(1'000'000, 1'000'000 + traffic::kShownBeforeHandoverUs - 1));
  CHECK_FALSE(traffic::ShownLongEnough(1'000'000, 0));
  // GoesBackToGiver(inherited, giverHere): a refused give goes back to its
  // giver; an inheritance or a way back refused, or a giver gone: it goes.
  CHECK(traffic::GoesBackToGiver(false, true));
  CHECK_FALSE(traffic::GoesBackToGiver(true, true));
  CHECK_FALSE(traffic::GoesBackToGiver(false, false));
  CHECK(traffic::DrivesOn(0, false));
  CHECK(traffic::DrivesOn(2 | 16, false));
  CHECK_FALSE(traffic::DrivesOn(1, false));
  CHECK_FALSE(traffic::DrivesOn(4, false));
  CHECK_FALSE(traffic::DrivesOn(0, true));
  // A car of the lanes far from its owner's camera, no driver in it.
  constexpr std::int32_t kLane = proto::kTrafficLane;
  CHECK(traffic::DrivesOn(kLane | 1 | 32, false));
  CHECK(traffic::DrivesOn(kLane, false));
  CHECK_FALSE(traffic::DrivesOn(kLane | 1, true));
  CHECK_FALSE(traffic::DrivesOn(kLane | 1 | proto::kTrafficDestroyed, false));
  CHECK_FALSE(traffic::DrivesOn(kLane | 1 | proto::kTrafficAbandoned, false));
  CHECK_FALSE(traffic::DrivesOn(kLane | 1 | proto::kTrafficPolice, false));
  // retire(own, defined, managed, seated, claimed, mounted)
  CHECK(traffic::RetireStep(true, true, true, false, false, false) == Retire::Leave);
  CHECK(traffic::RetireStep(false, false, true, false, false, false) == Retire::Leave);
  CHECK(traffic::RetireStep(false, true, false, false, false, false) == Retire::Leave);
  CHECK(traffic::RetireStep(false, true, true, true, false, false) == Retire::Reuse);
  CHECK(traffic::RetireStep(false, true, true, false, false, true) == Retire::Reuse);
  CHECK(traffic::RetireStep(false, true, true, false, true, false) == Retire::Leave);
  CHECK(traffic::RetireStep(false, true, true, false, false, false) == Retire::Delete);
  // leftover(gate, occupied, leaving, freeFor, held, inView, distance)
  CHECK(traffic::LeftoverStep(true, false, false, 5.f, false, false, 40.f) == Leftover::Remove);
  CHECK(traffic::LeftoverStep(true, false, false, 60.f, false, true, 120.f) == Leftover::Remove);
  CHECK(traffic::LeftoverStep(true, true, false, 60.f, false, false, 500.f) == Leftover::Occupied);
  CHECK(traffic::LeftoverStep(true, true, true, 60.f, true, true, 1.f) == Leftover::Occupied);
  CHECK(traffic::LeftoverStep(true, false, true, 60.f, false, false, 500.f) == Leftover::Leaving);
  CHECK(traffic::LeftoverStep(true, false, false, 4.9f, false, false, 500.f) ==
        Leftover::Unsettled);
  CHECK(traffic::LeftoverStep(true, false, false, std::nanf(""), false, false, 500.f) ==
        Leftover::Unsettled);
  CHECK(traffic::LeftoverStep(true, false, false, 60.f, true, false, 500.f) == Leftover::Held);
  CHECK(traffic::LeftoverStep(true, false, false, 60.f, false, false, 39.9f) == Leftover::Seen);
  CHECK(traffic::LeftoverStep(true, false, false, 60.f, false, true, 119.f) == Leftover::Seen);
  CHECK(traffic::LeftoverStep(true, false, false, 60.f, false, false, std::nanf("")) ==
        Leftover::Seen);
  CHECK(traffic::LeftoverStep(false, false, false, 60.f, false, false, 500.f) == Leftover::NoGate);
  CHECK(std::string(traffic::LeftoverWhy(Leftover::Remove)).empty());
  CHECK(std::string(traffic::LeftoverWhy(Leftover::Seen)) == "in our sight");
  CHECK(traffic::CarFlags(true, false, false, false, false, false, false, false) == 0);
  CHECK(traffic::CarFlags(false, false, false, false, false, false, false, false) == 1);
  CHECK(traffic::CarFlags(false, true, false, false, false, false, false, false) == 0);
  CHECK(traffic::CarFlags(true, false, true, true, true, true, true, true) ==
        2 + 4 + 16 + 32 + 64 + 128);
  // Lamps, horn and doors (traffic.md, "Lamps, horn and doors").
  CHECK(traffic::CarLamps(-1, false, -1.f, 0) == 0);
  CHECK(traffic::CarLamps(proto::kTrafficBrake | proto::kTrafficBlinkLeft | 0x40, false, -1.f, 0) ==
        (proto::kTrafficBrake | proto::kTrafficBlinkLeft));
  CHECK(traffic::CarLamps(-1, true, -1.f, 0) == proto::kTrafficHorn);
  CHECK(traffic::CarLamps(0, false, 0.5f, 0) == proto::kTrafficHorn);
  CHECK(traffic::CarLamps(0, false, traffic::kHornHeld, 0) == 0);
  CHECK(traffic::CarLamps(0, false, -1.f, 1 + 32) ==
        ((proto::kTrafficDoorOpen << 0) | (proto::kTrafficDoorOpen << 5)));
  CHECK(traffic::CarLamps(0, false, -1.f, 64) == 0); // no seventh door
  CHECK(traffic::LampTurn(0, proto::kTrafficBrake, proto::kTrafficBrake) == 1);
  CHECK(traffic::LampTurn(proto::kTrafficBrake, 0, proto::kTrafficBrake) == -1);
  CHECK(traffic::LampTurn(proto::kTrafficBrake, proto::kTrafficBrake | proto::kTrafficHorn,
                          proto::kTrafficBrake) == 0);
  CHECK(traffic::AttackFlags("Explosion") == 2);
  CHECK(traffic::AttackFlags("PressureWave") == 2);
  CHECK(traffic::AttackFlags("Melee") == 4);
  CHECK(traffic::AttackFlags("QuickMelee") == 4);
  CHECK(traffic::AttackFlags("StrongMelee") == 4);
  CHECK(traffic::AttackFlags("Ranged") == 0);
  CHECK(traffic::AttackFlags("") == 0);
}

TEST_CASE("traffic rules: a round's share: ours kept or dropped, new ones held, placed, swapped") {
  CHECK(traffic::Afoot(false, false));
  CHECK_FALSE(traffic::Afoot(true, false));
  CHECK_FALSE(traffic::Afoot(false, true));
  // The riders of ours near another V, never of a car another game runs.
  CHECK(traffic::WantsRiders(true, 0.f, 0.f));
  CHECK(traffic::WantsRiders(true, traffic::kRiderNear, -20.f)); // near: whatever it does
  CHECK_FALSE(traffic::WantsRiders(true, traffic::kRiderNear + 0.1f, 0.f));   // it stands
  CHECK_FALSE(traffic::WantsRiders(true, traffic::kRiderNear + 0.1f, -14.f)); // it goes
  CHECK_FALSE(traffic::WantsRiders(true, traffic::kRiderReach + 0.1f, 50.f));
  CHECK_FALSE(traffic::WantsRiders(false, 5.f, 14.f));
  // The crowd puts a car 81 m away: at 14 m/s its riders at once, at 6 only once
  // it is within 60 m; seen 3.3 s after they are asked for, before 30 m either way.
  CHECK(traffic::WantsRiders(true, 81.f, 14.f));
  CHECK_FALSE(traffic::WantsRiders(true, 81.f, 6.f));
  CHECK(traffic::WantsRiders(true, 60.f, 6.f));
  CHECK(81.f - 3.3f * 14.f > traffic::kRiderSeen);
  CHECK(60.f - 3.3f * 6.f > traffic::kRiderSeen);
  CHECK(traffic::kRiderReach < traffic::kRiderKeep);
  // A rider the population system holds: within a place's radius, an
  // attached one kRiderHoldMargin farther; the driver at 85.2 m of a sphere
  // of 85 m (pair-glass, 2026-12-07) stays once attached, and is not
  // attached there.
  CHECK(traffic::RiderReach(false, traffic::kRiderKeep) == traffic::kRiderKeep);
  CHECK(traffic::RiderReach(true, traffic::kRiderKeep) ==
        traffic::kRiderKeep + traffic::kRiderHoldMargin);
  CHECK(traffic::RiderReach(true, 85.f) > 85.2f);
  CHECK_FALSE(traffic::RiderReach(false, 85.f) > 85.2f);
  CHECK(traffic::kRiderHoldMargin > 0.f);
  // Asked twice a second, and a car just come within reach on its round.
  CHECK(traffic::AsksRiders(true, 10.f, 0.f, true, true));
  CHECK(traffic::AsksRiders(true, 10.f, 0.f, false, false));
  CHECK_FALSE(traffic::AsksRiders(true, 10.f, 0.f, false, true));
  CHECK_FALSE(traffic::AsksRiders(true, traffic::kRiderReach + 0.1f, 50.f, true, false));
  CHECK_FALSE(traffic::AsksRiders(false, 10.f, 0.f, true, false));
  // One of ours where another game runs our area, nobody at its wheel.
  CHECK(traffic::LeavesOneSided(true, false, false, false, false, 1));
  CHECK(traffic::LeavesOneSided(true, false, false, false, false, 1 | 4 | 32));
  CHECK_FALSE(traffic::LeavesOneSided(true, false, false, false, false, 0)); // it drives
  CHECK_FALSE(traffic::LeavesOneSided(false, false, false, false, false, 1));
  CHECK_FALSE(traffic::LeavesOneSided(true, true, false, false, false, 1));
  CHECK_FALSE(traffic::LeavesOneSided(true, false, true, false, false, 1));
  CHECK_FALSE(traffic::LeavesOneSided(true, false, false, true, false, 1));
  CHECK_FALSE(traffic::LeavesOneSided(true, false, false, false, true, 1));
  // Two games' cars of one record at one spot: ours leaves the share where
  // another game runs our area, its body the other's proxy body
  // (proof-dents 2026-12-21: Judy's van twice).
  CHECK(traffic::Paired(false, 0.f, false));
  CHECK(traffic::Paired(false, traffic::kPairMetres, false));
  CHECK_FALSE(traffic::Paired(false, traffic::kPairMetres + 0.1f, false)); // another car
  CHECK_FALSE(traffic::Paired(false, -1.f, false));                        // none there
  CHECK_FALSE(traffic::Paired(true, 0.f, false)); // our area: ours is the shared one
  CHECK_FALSE(traffic::Paired(false, 0.f, true)); // our V gets into its proxy: not yet
  // Two cars at a light, both announced by the host, one handed to us since
  // (pair-near-cars, 2026-12-27); each game's own of one spot.
  CHECK(traffic::OneAnnouncer(16777297, 16777306));
  CHECK_FALSE(traffic::OneAnnouncer(16777608, 67109536));
  // Our world's own keeps a body off within 5 m; a player's, every game's,
  // as another proxy does. A guest's bike and car parked 3.7 m from two of
  // the host's cars kept both without a body for two minutes
  // (pair-pillion-ride, 2026-12-26: these are their places).
  const proto::Vec3 bike{-849.04f, 1828.87f, 36.32f}, behindIt{-852.75f, 1828.f, 36.39f};
  const proto::Vec3 car{-875.53f, 1831.92f, 36.37f}, besideIt{-875.05f, 1828.27f, 36.33f};
  using traffic::OwnInTheWay;
  using traffic::Standing;
  CHECK(OwnInTheWay(Standing::World, bike, -95.f, behindIt, -95.f));
  CHECK(OwnInTheWay(Standing::World, car, 90.f, besideIt, -90.f));
  CHECK_FALSE(OwnInTheWay(Standing::World, bike, 0.f, car, 0.f));
  CHECK_FALSE(OwnInTheWay(Standing::Players, bike, -95.f, behindIt, -95.f));
  CHECK(OwnInTheWay(Standing::Players, bike, 0.f, {-850.5f, 1828.f, 36.4f}, 0.f));
  // One of ours the others do not have: only where the two would touch.
  CHECK_FALSE(OwnInTheWay(Standing::OursAlone, car, 90.f, besideIt, -90.f)); // side by side
  CHECK(OwnInTheWay(Standing::OursAlone, car, 0.f, besideIt, 0.f));        // nose to tail, touching
  CHECK(OwnInTheWay(Standing::OursAlone, {}, 0.f, {3.f, 0.f, 0.f}, 90.f)); // across its side
  CHECK_FALSE(OwnInTheWay(Standing::OursAlone, {}, 0.f, {3.8f, 0.f, 0.f}, 90.f));
  CHECK(OwnInTheWay(Standing::OursAlone, {}, 0.f, {1.f, 1.f, 0.f}, 30.f));
  // Each runs its own area: the higher id gives way, in one game only, once
  // Paired had its time.
  CHECK(traffic::YieldsSpot(0x2000001, 0x1000009, traffic::kSpotYields));
  CHECK_FALSE(traffic::YieldsSpot(0x1000009, 0x2000001, 60.f));
  CHECK_FALSE(traffic::YieldsSpot(0x2000001, 0x1000009, 1.9f));
  CHECK_FALSE(traffic::YieldsSpot(0x2000001, 0, 60.f)); // none there
  // The end state: one body, the owner's car, on each game. A bodiless
  // parked proxy takes our unshared copy of it as its body.
  CHECK(traffic::AdoptsOwn(0.f, false, true));
  CHECK(traffic::AdoptsOwn(traffic::kPairMetres, false, true));
  CHECK_FALSE(traffic::AdoptsOwn(traffic::kPairMetres + 0.1f, false, true)); // another car
  CHECK_FALSE(traffic::AdoptsOwn(-1.f, false, true));                        // none there
  CHECK_FALSE(traffic::AdoptsOwn(0.f, true, true));                          // our V gets into it
  CHECK_FALSE(traffic::AdoptsOwn(0.f, false, false)); // driving past one parked
  // Our own copy streamed in late: the spawned body's place, a partner's
  // whatever its state, one we run only whole; never one someone sat in.
  constexpr std::int32_t kParked = proto::kTrafficParked;
  CHECK(traffic::TakesOver(false, false, false, kParked, 0.4f, 0.3f));
  CHECK(traffic::TakesOver(true, false, false, kParked, 1.f, 0.3f));
  CHECK_FALSE(traffic::TakesOver(true, false, false, kParked, 0.9f, 0.3f));
  CHECK_FALSE(
      traffic::TakesOver(true, false, false, kParked | proto::kTrafficDestroyed, 1.f, 0.3f));
  CHECK_FALSE(traffic::TakesOver(false, false, true, kParked, 1.f, 0.3f));
  CHECK_FALSE(traffic::TakesOver(false, true, false, kParked, 1.f, 0.3f));
  CHECK_FALSE(traffic::TakesOver(false, false, false, 0, 1.f, 0.3f)); // it drives
  CHECK_FALSE(traffic::TakesOver(false, false, false, kParked, 1.f, 9.f));
  // Known by where it was parked as it was announced, once moved from there.
  const proto::Vec3 spot{-916.23f, 1847.08f, 36.19f};
  const auto id = traffic::SpotId(spot);
  CHECK(traffic::AtSpot(id, spot));
  CHECK(traffic::AtSpot(id, {spot.x + 2.f, spot.y, spot.z + 0.3f}));
  CHECK_FALSE(traffic::AtSpot(id, {spot.x + 3.f, spot.y, spot.z}));
  CHECK_FALSE(traffic::AtSpot(id, {spot.x, spot.y, spot.z + 6.f})); // the deck above
  CHECK_FALSE(traffic::AtSpot(0, {}));
  CHECK_FALSE(traffic::AtSpot(0xC4CEA62160E3371Aull, spot)); // a placed one's own id
  CHECK(traffic::SameSpot(id, traffic::SpotId({spot.x - 1.f, spot.y, spot.z})));
  CHECK_FALSE(traffic::SameSpot(id, traffic::SpotId({spot.x - 4.f, spot.y, spot.z})));
  CHECK_FALSE(traffic::SameSpot(0, 0));
  const proto::Vec3 far{7999.96f, -8000.04f, -200.f};
  CHECK(traffic::AtSpot(traffic::SpotId(far), far));
  // A car of ours our world streamed out: to the nearest partner beside it.
  CHECK(traffic::StreamedHeir(std::vector<float>{}) == -1);
  CHECK(traffic::StreamedHeir(std::vector<float>{-1.f}) == -1); // its V not here
  CHECK(traffic::StreamedHeir(std::vector<float>{traffic::kHeirMetres + 1.f}) == -1);
  CHECK(traffic::StreamedHeir(std::vector<float>{traffic::kHeirMetres}) == 0);
  CHECK(traffic::StreamedHeir(std::vector<float>{40.f, -1.f, 12.f, 30.f}) == 2);
  CHECK(traffic::OursStep(true, false, false, 50.0f, 150.0f) == traffic::Ours::Near);
  CHECK(traffic::OursStep(true, false, false, 50.1f, 150.0f) == traffic::Ours::Shared);
  CHECK(traffic::OursStep(true, false, false, 150.0f, 150.0f) == traffic::Ours::Shared);
  CHECK(traffic::OursStep(true, false, false, 150.1f, 150.0f) == traffic::Ours::Drop);
  CHECK(traffic::OursStep(false, false, false, 1.0f, 150.0f) == traffic::Ours::Drop);
  CHECK(traffic::OursStep(true, true, false, 1.0f, 150.0f) == traffic::Ours::Drop);
  CHECK(traffic::OursStep(true, false, true, 1.0f, 150.0f) == traffic::Ours::Drop);
  CHECK(traffic::HoldAsked(false, false, false));
  CHECK_FALSE(traffic::HoldAsked(true, false, false));
  CHECK_FALSE(traffic::HoldAsked(false, true, false));
  CHECK_FALSE(traffic::HoldAsked(false, false, true));
  CHECK(traffic::RacerOurs(false, false, true, false));
  CHECK(traffic::RacerOurs(false, false, false, true));
  CHECK_FALSE(traffic::RacerOurs(false, false, false, false));
  CHECK_FALSE(traffic::RacerOurs(true, false, true, true));
  CHECK_FALSE(traffic::RacerOurs(false, true, true, true));
  // In reach (120 m, a racer 1500); room left of 96; else the nearest waits.
  CHECK(traffic::PlaceStep(120.0f, false, 0, false, 0.0f) == traffic::Place::Announce);
  CHECK(traffic::PlaceStep(120.1f, false, 0, false, 0.0f) == traffic::Place::Out);
  CHECK(traffic::PlaceStep(1500.0f, true, 95, false, 0.0f) == traffic::Place::Announce);
  CHECK(traffic::PlaceStep(90.0f, false, 96, false, 0.0f) == traffic::Place::Wait);
  CHECK(traffic::PlaceStep(30.0f, false, 96, true, 40.0f) == traffic::Place::Wait);
  CHECK(traffic::PlaceStep(40.0f, false, 96, true, 40.0f) == traffic::Place::Out);
  CHECK(traffic::PlaceStep(10.0f, true, 96, false, 0.0f) == traffic::Place::Out);
  CHECK(traffic::Swappable(true, true));
  CHECK_FALSE(traffic::Swappable(true, false));
  CHECK_FALSE(traffic::Swappable(false, true));
  CHECK(traffic::Farther(false, 60.0f, 50.0f));
  CHECK_FALSE(traffic::Farther(false, 50.0f, 50.0f));
  CHECK_FALSE(traffic::Farther(true, 600.0f, 50.0f));
  CHECK(traffic::KeptShared(false, false));
  CHECK(traffic::KeptShared(true, true));
  CHECK_FALSE(traffic::KeptShared(true, false));
}

TEST_CASE("traffic rules: a proxy's body checked: there, spawning, gone, gone a while") {
  CHECK(traffic::GoneStep(true, true, 5.0f) == traffic::Gone::Present);
  CHECK(traffic::GoneStep(false, true, 5.0f) == traffic::Gone::Spawning);
  CHECK(traffic::GoneStep(false, false, 0.0f) == traffic::Gone::Since);
  CHECK(traffic::GoneStep(false, false, 5.0f) == traffic::Gone::Further);
  CHECK(traffic::StillMissing(true, false));
  CHECK_FALSE(traffic::StillMissing(true, true));
  CHECK_FALSE(traffic::StillMissing(false, false));
}

TEST_CASE("traffic rules: one of ours removed: asked, out of our crowd's density change, two a "
          "second, never with a player") {
  CHECK(traffic::RemoveAsked(true, false));
  CHECK_FALSE(traffic::RemoveAsked(false, false)); // overlap_despawn ask or off
  CHECK_FALSE(traffic::RemoveAsked(true, true));
  CHECK(traffic::RemoveTimed(1000.0f, 0.0f, 10.0f));
  CHECK_FALSE(traffic::RemoveTimed(4.9f, 0.0f, 10.0f));
  CHECK(traffic::RemoveTimed(5.0f, 9.5f, 10.0f));
  CHECK_FALSE(traffic::RemoveTimed(5.0f, 9.6f, 10.0f));
  CHECK(traffic::RemoveTimed(5.0f, 20.0f, 10.0f)); // a clock gone back: not held
  CHECK(traffic::SeatsPlayer(true, 0));
  CHECK(traffic::SeatsPlayer(false, 3));
  CHECK_FALSE(traffic::SeatsPlayer(false, 0));
  CHECK(traffic::SeatKept(true, 0, false));
  CHECK(traffic::SeatKept(false, 3, false));
  CHECK(traffic::SeatKept(false, 0, true)); // a quest's NPC aboard
  CHECK_FALSE(traffic::SeatKept(false, 0, false));
  // one-sided(placed, eligible, questMarked, questDriven, crowd, parked, police, crewed, wreck)
  CHECK(traffic::OneSidedOurs(false, true, false, false, true, false, false, false, false));
  CHECK(traffic::OneSidedOurs(false, true, false, false, false, true, false, false, false));
  CHECK(traffic::OneSidedOurs(false, true, false, false, false, false, false, false, true));
  CHECK(traffic::OneSidedOurs(false, true, false, false, false, false, true, false, false));
  // A police car with its crew is a unit on the move.
  CHECK_FALSE(traffic::OneSidedOurs(false, true, false, false, false, false, true, true, false));
  // Neither the crowd's nor the police's: a quest's or a scene's car, marked or not.
  CHECK_FALSE(traffic::OneSidedOurs(false, true, false, false, false, false, false, false, false));
  CHECK_FALSE(traffic::OneSidedOurs(false, true, true, false, true, true, false, false, true));
  CHECK_FALSE(traffic::OneSidedOurs(false, true, false, true, true, false, false, false, false));
  CHECK_FALSE(traffic::OneSidedOurs(true, true, false, false, false, true, false, false, false));
  CHECK_FALSE(traffic::OneSidedOurs(false, false, false, false, true, true, false, false, true));
}

TEST_CASE("police roadblocks: due as the game's own, from three stars, mounted, not blinking") {
  CHECK(traffic::RoadblockDue(3, true, 1, 0, 2, 10.f, 0.f));
  CHECK(traffic::RoadblockDue(5, true, 2, 1, 2, 10.f, 10.f));
  CHECK_FALSE(traffic::RoadblockDue(2, true, 1, 0, 2, 10.f, 0.f));  // two stars
  CHECK_FALSE(traffic::RoadblockDue(3, false, 1, 0, 2, 10.f, 0.f)); // on foot
  CHECK_FALSE(traffic::RoadblockDue(3, true, 3, 0, 2, 10.f, 0.f));  // blinking
  CHECK_FALSE(traffic::RoadblockDue(3, true, 1, 2, 2, 10.f, 0.f));  // the tickets out
  CHECK_FALSE(traffic::RoadblockDue(3, true, 1, 0, 2, 10.f, 12.f)); // the cooldown
  // A level with no tickets read still has one.
  CHECK(traffic::RoadblockDue(4, true, 1, 0, 0, 10.f, 0.f));
  CHECK_FALSE(traffic::RoadblockDue(4, true, 1, 1, 0, 10.f, 0.f));
}

TEST_CASE("police roadblocks: looked for ahead of the car, the place ahead nearest that point") {
  const proto::Vec3 at{100.f, 200.f, 30.f};
  const proto::Vec3 north{0.f, 2.f, 0.5f};
  const float ahead = traffic::RoadblockAhead(100.f, 200.f, 0);
  CHECK(ahead == doctest::Approx(150.f));
  const auto origin = traffic::RoadblockOrigin(at, north, ahead);
  CHECK(origin.x == doctest::Approx(100.f));
  CHECK(origin.y == doctest::Approx(350.f));
  CHECK(origin.z == doctest::Approx(30.f));
  // No range read: the defaults'; no way (a stopped car's zero): north.
  const auto unread =
      traffic::RoadblockOrigin(at, {0.f, 0.f, 0.f}, traffic::RoadblockAhead(0.f, 0.f, 0));
  CHECK(unread.y ==
        doctest::Approx(200.f + (traffic::kRoadblockNear + traffic::kRoadblockFar) / 2));
  CHECK(traffic::RoadblockOrigin(at, north, 0.f).y == doctest::Approx(unread.y));
  std::vector<proto::Vec3> points{
      {100.f, 150.f, 30.f}, // behind
      {300.f, 260.f, 30.f}, // off to the side (73 degrees)
      {100.f, 220.f, 30.f}, // ahead but too near (20 m < 75)
      {110.f, 300.f, 30.f}, // ahead, 50 m short of the origin
      {95.f, 340.f, 30.f},  // ahead, nearest the origin
  };
  CHECK(traffic::RoadblockPick(at, north, origin, points, ahead) == 4);
  points.pop_back();
  CHECK(traffic::RoadblockPick(at, north, origin, points, ahead) == 3);
  points.pop_back();
  CHECK(traffic::RoadblockPick(at, north, origin, points, ahead) == -1);
  CHECK(traffic::RoadblockPick(at, north, origin, {}, ahead) == -1);
}

TEST_CASE("police roadblocks: a try that found no place looks nearer, then gives up") {
  // A level's range of 200 to 400 m: 300 m ahead, then 150, then 75.
  CHECK(traffic::RoadblockAhead(200.f, 400.f, 0) == doctest::Approx(300.f));
  CHECK(traffic::RoadblockAhead(200.f, 400.f, 1) == doctest::Approx(150.f));
  CHECK(traffic::RoadblockAhead(200.f, 400.f, 2) == doctest::Approx(75.f));
  CHECK(traffic::RoadblockAhead(200.f, 400.f, traffic::kRoadblockTries) == 0.f);
  CHECK(traffic::RoadblockAhead(200.f, 400.f, -1) == 0.f);
  // Never nearer than the closest: the defaults' 120 m, then 60, then 40.
  CHECK(traffic::RoadblockAhead(0.f, 0.f, 1) == doctest::Approx(60.f));
  CHECK(traffic::RoadblockAhead(0.f, 0.f, 2) == doctest::Approx(traffic::kRoadblockClosest));
  // A nearer try picks a nearer place: 75 m ahead, one 40 m ahead counts.
  const proto::Vec3 at{0.f, 0.f, 0.f};
  const proto::Vec3 east{1.f, 0.f, 0.f};
  const float near = traffic::RoadblockAhead(200.f, 400.f, 2);
  const auto origin = traffic::RoadblockOrigin(at, east, near);
  CHECK(origin.x == doctest::Approx(75.f));
  const std::vector<proto::Vec3> points{{40.f, 3.f, 0.f}, {30.f, 0.f, 0.f}};
  CHECK(traffic::RoadblockPick(at, east, origin, points, near) == 0);
  CHECK(traffic::RoadblockPick(at, east, origin, points, 300.f) == -1);
  CHECK(traffic::kRoadblockRetry > 0.f);
  // A round that found nothing is asked again; the fallback after three.
  CHECK_FALSE(traffic::RoadblockFallback(0));
  CHECK_FALSE(traffic::RoadblockFallback(1));
  CHECK_FALSE(traffic::RoadblockFallback(traffic::kRoadblockRounds - 1));
  CHECK(traffic::RoadblockFallback(traffic::kRoadblockRounds));
  // Asked round the car, in a ring either side of the distance ahead.
  CHECK(traffic::RoadblockRingMin(75.f) == doctest::Approx(45.f));
  CHECK(traffic::RoadblockRingMax(75.f) == doctest::Approx(105.f));
  CHECK(traffic::RoadblockRingMin(20.f) == 0.f);
}

TEST_CASE("police roadblocks: a car driving circles has no way ahead, any place far enough") {
  // police-host-roadblock 2026-12-21: the mock's car on a 12 m circle round
  // the host's V at 8 m/s; the tries 0.27 s apart (300, 150, 75 m ahead),
  // two places found at 150 and 75 m, both off its forward every try.
  const proto::Vec3 at{12.f, 0.f, 0.f};
  const proto::Vec3 north{0.f, 1.f, 0.f}; // anticlockwise, at angle 0
  // 0.27 s later, 2.16 m on: turned 10.3 degrees.
  const float turned = 2.16f / 12.f;
  const proto::Vec3 later{-std::sin(turned), std::cos(turned), 0.f};
  const float turn = traffic::RoadblockTurn(north, later, 0.27f);
  CHECK(turn == doctest::Approx(38.2f).epsilon(0.01));
  CHECK(turn >= traffic::kRoadblockTurning);
  // A turn not seen within the window, or none: unknown, the cone holds.
  CHECK(traffic::RoadblockTurn(north, later, traffic::kRoadblockTurnWindow + 0.1f) == 0.f);
  CHECK(traffic::RoadblockTurn(north, later, 0.f) == 0.f);
  CHECK(traffic::RoadblockTurn(north, north, 0.27f) == doctest::Approx(0.f));
  // The places: one 130 m west, one 151 m south-east, beside and behind.
  const std::vector<proto::Vec3> points{{-118.f, 0.f, 0.f}, {125.f, -100.f, 0.f}};
  for (const float ahead : {150.f, 75.f}) {
    const auto origin = traffic::RoadblockOrigin(at, later, ahead);
    CHECK(traffic::RoadblockPick(at, later, origin, points, ahead) == -1);
    // Going round: the one nearest the distance ahead (151 m off, then 130).
    CHECK(traffic::RoadblockPick(at, later, origin, points, ahead, turn) ==
          (ahead > 100.f ? 1 : 0));
  }
  // Still never nearer than half the distance ahead.
  const std::vector<proto::Vec3> near{{40.f, 0.f, 0.f}};
  CHECK(traffic::RoadblockPick(at, later, traffic::RoadblockOrigin(at, later, 150.f), near, 150.f,
                               turn) == -1);
  // A car driving straight on (a slow turn) keeps the cone.
  CHECK(traffic::RoadblockPick(at, later, traffic::RoadblockOrigin(at, later, 150.f), points, 150.f,
                               5.f) == -1);
}

TEST_CASE("police roadblocks: the car across the road, taken away once the V is past it") {
  const auto across = traffic::RoadblockAcross({0.f, 5.f, 1.f});
  CHECK(across.x == doctest::Approx(1.f));
  CHECK(across.y == doctest::Approx(0.f));
  CHECK(across.z == doctest::Approx(0.f));
  CHECK(traffic::RoadblockLeft(201.f, 0.f));
  CHECK_FALSE(traffic::RoadblockLeft(150.f, 0.f));
  CHECK(traffic::RoadblockLeft(150.f, 120.f));
}

namespace {
// A car of ours as it is told, state by state (Traffic.reds Told).
struct Told {
  proto::Vec3 at, off, way;
  bool known = false, hopped = false;
  int hops = 0;
  float farthest = 0.f;
  // On to `y` in `dt`, its velocity read as `read`; where it is told.
  float To(float y, float dt, float read) {
    const auto g = traffic::GlideOff(off, at, {0, y, 0}, way, read, known && !hopped, dt);
    off = g.off;
    hops += g.hop;
    hopped = g.hop;
    if (!g.hop)
      way = {0, (y - at.y) / dt, 0};
    known = true;
    at.y = y;
    farthest = std::max(farthest, std::abs(off.y));
    return y + off.y;
  }
};
} // namespace

TEST_CASE("traffic: a car the engine puts on along its lane is told gliding there") {
  // Taken standing, 4.85 m on between two states (its velocity reads the jump:
  // 37 m/s here, 155 in the logs): told where it was, then 3 m/s on.
  for (const float read : {0.f, 155.f}) {
    Told car;
    car.known = true;
    CHECK(car.To(4.85f, 0.13f, read) == doctest::Approx(0.f));
    CHECK(car.hops == 1);
    float told = 0.f, at = 4.85f, speed = 0.f, fastest = 0.f;
    for (int i = 0; i < 60; ++i) { // it drives off meanwhile, 2 m/s²
      speed += 2.f * 0.033f;
      at += speed * 0.033f;
      const float now = car.To(at, 0.033f, speed);
      CHECK(now >= told);
      fastest = std::max(fastest, (now - told) / 0.033f - speed);
      told = now;
    }
    CHECK(car.hops == 1);
    CHECK(fastest < 3.1f);
    CHECK(told == doctest::Approx(at)); // there 1.6 s later
  }
  // At 12 m/s: its way in 0.13 s and the jump, its way kept; back along it too.
  Told car;
  car.To(1.56f, 0.13f, 12.f);
  CHECK(car.To(1.56f + 1.56f + 4.85f, 0.13f, 12.f) == doctest::Approx(3.12f));
  Told back;
  back.To(1.56f, 0.13f, 12.f);
  back.To(1.56f + 1.56f - 4.f, 0.13f, 12.f);
  CHECK(back.hops == 1);
}

TEST_CASE("traffic: a car that simply drives is no jump, whatever its velocity reads") {
  // 16777245, pushed and in the traffic's hands (traffic-rammed, 2026-12-27):
  // its velocity read 0 while it went 1.8 to 1.95 m a state; each was
  // taken for a jump, 18 in a row, and the partner told it ever farther behind.
  const float ways[] = {1.949f, 1.928f, 1.906f, 1.842f, 1.838f, 1.798f, 1.820f, 1.809f, 1.788f,
                        1.787f, 1.790f, 1.824f, 1.879f, 1.934f, 1.960f, 1.857f, 1.831f};
  for (const bool stood : {false, true}) { // seen driving before, or from its stand
    Told car;
    car.known = stood;
    float y = 0.f;
    for (const float way : ways)
      car.To(y += way, 0.14f, 0.f);
    CHECK(car.hops == (stood ? 1 : 0));
    CHECK(car.farthest < 2.f);
    CHECK(car.off.y == 0.f);
    // Put on by the engine at its end, 4.28 m in 0.23 s: a jump.
    car.To(y + 1.9f + 4.f, 0.14f, 0.f);
    CHECK(car.hops == (stood ? 2 : 1));
  }
  // Braking to a stop, a wall's stop, pulling away as it reads: none.
  Told stops;
  stops.To(2.f, 0.13f, 15.f);
  stops.To(2.f, 0.13f, 0.f);
  stops.To(2.f, 0.13f, 0.f);
  CHECK(stops.hops == 0);
  Told late; // two states a hitch apart, its velocity right
  late.known = true;
  late.To(2.6f, 0.13f, 20.f);
  CHECK(late.hops == 0);
  // A teleport, a second with no word: none, nothing kept of one before.
  Told far;
  far.known = true;
  far.To(40.f, 0.1f, 0.f);
  CHECK(far.hops == 0);
  Told quiet;
  quiet.known = true;
  quiet.To(5.f, 0.1f, 0.f);
  quiet.To(9.f, 1.f, 0.f);
  CHECK(quiet.off.y == 0.f);
  // Two jumps, one before the other is over: never told farther off than one.
  Told twice;
  twice.known = true;
  twice.To(6.f, 0.03f, 0.f);
  twice.To(6.f, 0.03f, 0.f);
  twice.To(12.f, 0.03f, 0.f);
  CHECK(twice.hops == 2);
  CHECK(twice.farthest <= traffic::kHopMost);
}

TEST_CASE("traffic: who sees a waiting car; one a partner's car pushed") {
  const proto::Vec3 eyes{0, 0, 0};
  CHECK(traffic::LooksAt(eyes, 0.f, {5, 30, 0}));       // before it
  CHECK_FALSE(traffic::LooksAt(eyes, 0.f, {30, 5, 0})); // beside its way
  CHECK_FALSE(traffic::LooksAt(eyes, 0.f, {0, -20, 0}));
  CHECK(traffic::LooksAt(eyes, 3.1415927f, {0, -20, 0})); // turned round
  CHECK(traffic::LooksAt(eyes, 0.f, {0, -10, 0}));        // by it
  CHECK_FALSE(traffic::LooksAt(eyes, 0.f, {0, 45, 0}));
  CHECK_FALSE(traffic::LooksAt(eyes, std::nanf(""), {0, 20, 0}));
  CHECK_FALSE(traffic::Shoved(1.9f));
  CHECK(traffic::Shoved(2.f));
  CHECK_FALSE(traffic::LaneAgain(2.f, 0.f));
  CHECK(traffic::LaneAgain(2.6f, 0.5f));
  CHECK_FALSE(traffic::LaneAgain(5.f, 4.f));
  CHECK(traffic::LaneAgain(8.f, 4.f));
}

TEST_CASE("traffic: one of ours nobody else has goes from our V's sight too, faded out") {
  using traffic::Fade;
  CHECK(traffic::FadeStep(3.9f, false, 10.f, -1.f) == Fade::Wait);
  CHECK(traffic::FadeStep(4.f, false, 10.f, -1.f) == Fade::Out);
  CHECK(traffic::FadeStep(96.f, false, 10.f, -1.f) == Fade::Out);
  CHECK(traffic::FadeStep(96.f, false, 3.f, -1.f) == Fade::Wait); // our V beside it
  CHECK(traffic::FadeStep(5.f, true, 10.f, -1.f) == Fade::Wait);
  CHECK(traffic::FadeStep(10.f, true, 10.f, -1.f) == Fade::Out);
  CHECK(traffic::FadeStep(5.f, false, 10.f, 0.5f) == Fade::Wait);
  CHECK(traffic::FadeStep(5.f, false, 1.f, 1.f) == Fade::Go);
}
