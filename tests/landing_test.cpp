// A teleport of ours held until its ground is there (tandem/landing.hpp).

#include "tandem/landing.hpp"

#include <doctest/doctest.h>

#include <algorithm>

using namespace tandem;
using landing::Act;

namespace {
std::uint16_t Flags(movement::Detailed detailed, bool elevator = false) {
  return movement::Pack({.known = true, .detailed = detailed, .elevator = elevator});
}
const std::uint16_t kStanding = Flags(movement::Detailed::Stand);
const std::uint16_t kFalling = Flags(movement::Detailed::Fall);
const std::uint16_t kInLift = Flags(movement::Detailed::Stand, true);

// Our V from `from` going `metresPerSecond` (negative: down) for
// `seconds`, 30 ticks a second, its flags `flags`; the first act that was
// not None (None: none was).
Act Ride(landing::Guard &guard, proto::Vec3 from, float metresPerSecond, float &now, float seconds,
         std::uint16_t flags, const proto::Vec3 *partner = nullptr,
         float partnerMetresPerSecond = 0.f) {
  proto::Vec3 mate = partner ? *partner : proto::Vec3{};
  for (int tick = 0; tick < static_cast<int>(seconds * 30.f + 0.5f); ++tick) {
    now += 1.f / 30.f;
    from.z += metresPerSecond / 30.f;
    mate.z += partnerMetresPerSecond / 30.f;
    if (const auto act = guard.Step(from, partner ? &mate : nullptr, true, now, flags);
        act != Act::None)
      return act;
  }
  return Act::None;
}

// 30 ticks a second for `seconds`, our V at `at` each time; the last act
// that was not None (None: none was).
Act Run(landing::Guard &guard, const proto::Vec3 &at, float &now, float seconds,
        const proto::Vec3 *partner = nullptr, bool stands = true) {
  Act last = Act::None;
  for (int tick = 0; tick < static_cast<int>(seconds * 30.f + 0.5f); ++tick) {
    now += 1.f / 30.f;
    if (const auto act = guard.Step(at, partner, stands, now); act != Act::None)
      last = act;
  }
  return last;
}
} // namespace

TEST_CASE("a partner on the ground, carried or down stands on something; in the air, not") {
  using movement::Placement;
  CHECK(landing::StandsOn(Placement::Ground));
  CHECK(landing::StandsOn(Placement::Platform));
  CHECK(landing::StandsOn(Placement::Down));
  CHECK_FALSE(landing::StandsOn(Placement::Air));
  CHECK_FALSE(landing::StandsOn(Placement::Climb));
  CHECK_FALSE(landing::StandsOn(Placement::Ladder));
  CHECK_FALSE(landing::StandsOn(Placement::Swim));
}

// pair-devices-lift-paused, 2026-12-22: sent beside a partner in a lift's
// cabin 26.7 m up, our own cabin elsewhere: a fall of 44 m, under the long
// fall's 45.
TEST_CASE("sent into a lift's shaft, our V is held at the spot until its cabin is there") {
  landing::Guard guard;
  const proto::Vec3 spot{-1425.f, 1966.f, 26.7f};
  float now = 100.f;
  guard.Start(spot, true, nullptr, now);
  // A step down, or standing: nothing.
  CHECK(guard.Step({-1425.f, 1966.f, 25.f}, nullptr, true, now += 0.03f) == Act::None);
  // 3 m under it, falling: put back at once, again and again.
  CHECK(guard.Step({-1425.f, 1966.f, 23.5f}, nullptr, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Target() == spot);
  CHECK(guard.Step({-1425.f, 1966.f, 23.f}, nullptr, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Holds() == 2);
  // The cabin came: standing at the spot's height for a second.
  CHECK(Run(guard, {-1425.f, 1966.f, 26.6f}, now, 0.9f) == Act::None);
  CHECK(Run(guard, {-1425.f, 1966.f, 26.6f}, now, 0.2f) == Act::Stood);
  // Over: a drop now is V's own (off the cabin, down the stairs).
  CHECK_FALSE(guard.Active());
  CHECK(guard.Step({-1425.f, 1966.f, 20.f}, nullptr, true, now += 0.03f) == Act::None);
}

TEST_CASE("a hold that never finds its ground ends lost after 60 s; a loading screen does not "
          "count") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now);
  // A minute without a tick (a loading screen): one tick's worth.
  now += 60.f;
  CHECK(guard.Step({0.f, 0.f, 40.f}, nullptr, true, now, 0, landing::kNoGround) == Act::Hold);
  CHECK(Run(guard, {0.f, 0.f, 40.f}, now, 59.f) == Act::Hold);
  CHECK(guard.Active());
  CHECK(Run(guard, {0.f, 0.f, 40.f}, now, 1.5f) == Act::Lost);
  CHECK_FALSE(guard.Active());
}

// optics 42 2026-12-23: the teleport command's 40 m hop along a road to a
// spot under its surface, held 60 s with nothing traced under it.
TEST_CASE("no ground in 60 s: back where our V stood before the teleport, guarded there") {
  landing::Guard guard;
  const proto::Vec3 from{-1082.18f, 2031.48f, 13.17f}, spot{-1042.18f, 2031.48f, 13.18f};
  float now = 0.f;
  // Standing on the road before the teleport: that place is known ground.
  CHECK(landing::StoodOnGround(kStanding));
  CHECK_FALSE(landing::StoodOnGround(kFalling));
  CHECK_FALSE(landing::StoodOnGround(kInLift));
  CHECK_FALSE(landing::StoodOnGround(0));
  guard.Start(spot, false, nullptr, now, &from);
  const proto::Vec3 under{spot.x, spot.y, spot.z - 3.f};
  CHECK(guard.Step(under, nullptr, true, now += 0.5f, kFalling, landing::kNoGround) == Act::Hold);
  CHECK(Run(guard, under, now, 59.f) == Act::Hold);
  CHECK(guard.ReturnedTo() == landing::Returned::None);
  CHECK(Run(guard, under, now, 1.f) == Act::Return);
  CHECK(guard.Active());
  CHECK(guard.ReturnedTo() == landing::Returned::From);
  CHECK(guard.Target().x == from.x);
  CHECK(guard.Target().z == from.z);
  // The return lands a few ticks later: nothing judged before.
  CHECK(Run(guard, under, now, 0.5f) == Act::None);
  // There, its floor traced: over.
  CHECK(guard.WantsGround());
  CHECK(guard.Step(from, nullptr, true, now += 1.f / 30.f, kStanding, 0.f) == Act::Stood);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("no ground in 60 s and no place of its own: beside the partner where it is now") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now); // a join's arrival: no place before
  proto::Vec3 partner{300.f, 0.f, 20.f};
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 60.5f, &partner) == Act::Return);
  CHECK(guard.ReturnedTo() == landing::Returned::Partner);
  CHECK(guard.Target().x == partner.x);
  CHECK(guard.Target().z == partner.z);
  // The partner walks on: the spot goes with it.
  partner.x += 5.f;
  CHECK(Run(guard, {300.f, 0.f, 15.f}, now, 3.5f, &partner) == Act::Hold);
  CHECK(guard.Target().x == partner.x);
  // Its ground never there either: lost, the partner's place tried once.
  CHECK(Run(guard, {305.f, 0.f, 15.f}, now, 60.f, &partner) == Act::Lost);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("no ground where it stood before either: the partner's place, then lost") {
  landing::Guard guard;
  const proto::Vec3 from{100.f, 0.f, 10.f}, spot{0.f, 0.f, 50.f}, partner{-200.f, 0.f, 5.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now, &from);
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 60.5f, &partner) == Act::Return);
  CHECK(guard.ReturnedTo() == landing::Returned::From);
  CHECK(Run(guard, {100.f, 0.f, 5.f}, now, 60.5f, &partner) == Act::Return);
  CHECK(guard.ReturnedTo() == landing::Returned::Partner);
  CHECK(Run(guard, {-200.f, 0.f, 0.f}, now, 60.5f, &partner) == Act::Lost);
}

// optics 42 2026-12-23: the 60 s ran out on the tick after a hold, the
// guard let go, and V fell 110 m to the game's rescue, no landing lost said.
TEST_CASE("just put back when the 60 s run out: its next fall goes to known ground") {
  landing::Guard guard;
  const proto::Vec3 from{100.f, 0.f, 10.f}, spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now, &from);
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 59.5f) == Act::Hold);
  // Back at the spot's height but not standing (2 m under it) past 60 s.
  CHECK(Run(guard, {0.f, 0.f, 48.f}, now, 1.5f) == Act::None);
  CHECK(guard.Active());
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 0.1f) == Act::Return);
  CHECK(guard.ReturnedTo() == landing::Returned::From);
  // Neither falling nor standing for kSpareSeconds past the 60: over.
  guard.Start(spot, true, nullptr, now, &from);
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 59.5f) == Act::Hold);
  CHECK(Run(guard, {0.f, 0.f, 48.f}, now, 6.f) == Act::None);
  CHECK_FALSE(guard.Active());
}

// call-191217 2026-12-23, the teleport command at 1080p with the crowd at
// High: put back once into ground that had not streamed in, fallen again,
// lost; the game's rescue took the V 250 m away.
TEST_CASE("a spot in the air with no ground traced under it yet is held until it comes") {
  landing::Guard guard;
  const proto::Vec3 spot{-1112.2f, 2031.5f, 13.2f};
  float now = 0.f;
  guard.Start(spot, false, nullptr, now); // the teleport command
  CHECK(guard.WantsGround());
  // 20 s of nothing under it: put back every time it drops 2.5 m.
  int holds = 0;
  for (int tick = 0; tick < 600; ++tick) {
    const float z = spot.z - static_cast<float>(tick % 10) * 0.4f;
    const auto act = guard.Step({spot.x, spot.y, z}, nullptr, true, now += 1.f / 30.f, kFalling,
                                landing::kNoGround);
    CHECK(act != Act::Lost);
    holds += act == Act::Hold ? 1 : 0;
  }
  CHECK(holds > 10);
  CHECK(guard.Holds() == holds);
  // The ground streams in 1.1 m under it: over, its own landing.
  CHECK(guard.Step({spot.x, spot.y, spot.z - 0.4f}, nullptr, true, now += 1.f / 30.f, kFalling,
                   1.1f) == Act::Stood);
  CHECK_FALSE(guard.Active());
  CHECK_FALSE(guard.WantsGround());
}

TEST_CASE("a spot in the air over found ground is not held: its fall is its own") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 300.f};
  float now = 0.f;
  guard.Start(spot, false, nullptr, now); // a test's teleport up
  CHECK(guard.Step({0.f, 0.f, 299.f}, nullptr, true, now += 0.1f, kFalling, 280.f) == Act::None);
  CHECK_FALSE(guard.Active());
  CHECK(Ride(guard, {0.f, 0.f, 299.f}, -20.f, now, 10.f, kFalling) == Act::None);
  // Gone its own way (more than 10 m off) once seen at the spot: over.
  landing::Guard away;
  away.Start(spot, true, nullptr, now);
  CHECK(away.Step({0.f, 0.f, 300.f}, nullptr, true, now += 0.1f) == Act::None);
  CHECK(away.Step({20.f, 0.f, 200.f}, nullptr, true, now += 0.1f) == Act::None);
  CHECK_FALSE(away.Active());
}

TEST_CASE("over water, or swimming, our V is never held") {
  float now = 0.f;
  const proto::Vec3 spot{0.f, 0.f, 8.f};
  // The bed 30 m down, water on the way: its fall into the water is its own.
  landing::Guard water;
  water.Start(spot, true, nullptr, now);
  CHECK(water.Step(spot, nullptr, true, now += 0.03f, kFalling, 30.f, true) == Act::None);
  CHECK_FALSE(water.Active());
  // Not traced yet, but swimming: over.
  landing::Guard swim;
  swim.Start(spot, true, nullptr, now);
  const auto swimming = movement::Pack({.known = true, .swim = movement::Swim::Surface});
  CHECK(swim.Step({0.f, 0.f, 4.f}, nullptr, true, now += 0.03f, swimming) == Act::None);
  CHECK_FALSE(swim.Active());
}

TEST_CASE("a V that jumps off right after a good landing falls its own fall") {
  landing::Guard guard;
  const proto::Vec3 roof{0.f, 0.f, 60.f};
  float now = 0.f;
  guard.Start(roof, true, nullptr, now);
  // The floor traced under the spot at once: over before it lands.
  CHECK(guard.Step(roof, nullptr, true, now += 0.03f, kStanding, 0.f) == Act::None);
  CHECK_FALSE(guard.Active());
  // Off the edge: 55 m down, never put back.
  CHECK(Ride(guard, roof, -15.f, now, 4.f, kFalling) == Act::None);
  // A roof the trace does not see (a vehicle's, a mesh floor): landed at the
  // spot's height for a moment, then off the edge.
  landing::Guard car;
  car.Start(roof, true, nullptr, now);
  CHECK(car.Step(roof, nullptr, true, now += 0.03f, kStanding, 40.f) == Act::None);
  CHECK(Ride(car, roof, 0.f, now, 0.3f, kStanding) == Act::None);
  CHECK_FALSE(car.Active());
  CHECK(Ride(car, roof, -15.f, now, 4.f, kFalling) == Act::None);
}

TEST_CASE("from far off, the teleport lands a few ticks later: held once there") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now);
  // Read where it was, 300 m off, for 5 ticks: nothing judged.
  for (int tick = 0; tick < 5; ++tick)
    CHECK(guard.Step({300.f, 0.f, 20.f}, nullptr, true, now += 1.f / 30.f, kStanding,
                     landing::kNoGround) == Act::None);
  CHECK(guard.Active());
  // There, falling through the world not streamed in: held.
  CHECK(guard.Step({0.f, 0.f, 47.f}, nullptr, true, now += 1.f / 30.f, kFalling,
                   landing::kNoGround) == Act::Hold);
  // Never seen there in 3 s (the teleport did not land): over.
  landing::Guard never;
  never.Start(spot, true, nullptr, now);
  CHECK(Run(never, {300.f, 0.f, 20.f}, now, 3.2f) == Act::None);
  CHECK_FALSE(never.Active());
}

TEST_CASE("found once it fell through: put back on it once, over once seen there") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, false, nullptr, now);
  CHECK(guard.Step({0.f, 0.f, 49.f}, nullptr, true, now += 0.03f, kFalling, landing::kNoGround) ==
        Act::None);
  // The ground came while it fell 30 m under it.
  CHECK(guard.Step({0.f, 0.f, 20.f}, nullptr, true, now += 0.03f, kFalling, 1.f) == Act::Back);
  CHECK_FALSE(guard.WantsGround());
  // Read down there for a few ticks, then at the spot: over.
  CHECK(guard.Step({0.f, 0.f, 19.f}, nullptr, true, now += 0.03f, kFalling) == Act::None);
  CHECK(guard.Step({0.f, 0.f, 50.f}, nullptr, true, now += 0.03f, kStanding) == Act::Stood);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("beside a partner on a lift or a platform, the spot moves with it") {
  landing::Guard guard;
  const proto::Vec3 partner{10.f, 0.f, 20.f}, spot{10.f, -2.f, 20.f};
  float now = 0.f;
  guard.Start(spot, true, &partner, now);
  // Its cabin went up 6 m while ours was not there: our V back beside it.
  const proto::Vec3 up{10.f, 0.f, 26.f};
  CHECK(guard.Step({10.f, -2.f, 17.f}, &up, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Target() == proto::Vec3{10.f, -2.f, 26.f});
  // It jumps (in the air): our V is not held under it.
  CHECK(guard.Step({10.f, -2.f, 22.f}, &up, false, now += 0.03f) == Act::None);
  // Standing beside it, at its height: over.
  CHECK(Run(guard, {10.f, -2.f, 26.f}, now, 1.2f, &up, true) == Act::Stood);
}

// Every spot above is on an axis through the world's origin; no lift of the
// city is.
TEST_CASE("the spot and the feet move with the partner in every direction, wherever it is") {
  const proto::Vec3 partner{-1'500.f, 1'200.f, 30.f}, spot{-1'501.5f, 1'198.5f, 30.f};
  landing::Guard guard;
  float now = 100.f;
  guard.Start(spot, true, &partner, now);
  CHECK_FALSE(guard.AtFeet());
  const proto::Vec3 on{-1'497.f, 1'195.f, 34.f};
  const proto::Vec3 behind{-1'498.5f, 1'193.5f, 34.f}; // the same place beside it
  const auto under = [](proto::Vec3 at) { return proto::Vec3{at.x, at.y, at.z - 3.f}; };
  CHECK(guard.Step(under(behind), &on, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Target() == behind);
  CHECK(guard.Step(under(behind), &on, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Step(under(behind), &on, true, now += 0.03f) == Act::Feet);
  CHECK(guard.Target() == on);
  // At its feet already when sent there; beside it along one axis, not.
  landing::Guard feet, east, north;
  feet.Start(partner, true, &partner, now);
  CHECK(feet.AtFeet());
  east.Start({partner.x + 2.f, partner.y, partner.z}, true, &partner, now);
  CHECK_FALSE(east.AtFeet());
  north.Start({partner.x, partner.y + 2.f, partner.z}, true, &partner, now);
  CHECK_FALSE(north.AtFeet());
}

TEST_CASE(
    "put back on found ground and falling far past it again: lost, once it had time to land") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 100.f;
  guard.Start(spot, true, nullptr, now);
  CHECK(guard.Step({0.f, 0.f, 45.f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::Back);
  // Read where it fell to until the put-back lands: not lost yet.
  const proto::Vec3 far{0.f, 0.f, 50.f - landing::kFallMetres - 1.f};
  const float from = now;
  while (now + 0.03f < from + landing::kLandSeconds - 0.02f)
    CHECK(guard.Step(far, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::None);
  CHECK(guard.Active());
  now += 0.03f;
  guard.Step(far, nullptr, true, now, kFalling, 0.f);
  const auto last = guard.Step(far, nullptr, true, now += 0.03f, kFalling, 0.f);
  CHECK((last == Act::Lost || !guard.Active()));
  CHECK_FALSE(guard.Active());
}

// 2 m behind a partner is often off a ledge, a balcony, a bridge or outside
// a small lift cabin; its own place stands on something.
TEST_CASE("put back twice behind a partner with nothing under it, our V goes to its feet") {
  landing::Guard guard;
  const proto::Vec3 partner{10.f, 0.f, 26.f}, spot{10.f, -2.f, 26.f};
  float now = 0.f;
  guard.Start(spot, true, &partner, now);
  CHECK_FALSE(guard.AtFeet());
  CHECK(guard.Step({10.f, -2.f, 23.f}, &partner, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Step({10.f, -2.f, 23.f}, &partner, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Step({10.f, -2.f, 23.f}, &partner, true, now += 0.03f) == Act::Feet);
  CHECK(guard.AtFeet());
  CHECK(guard.Target() == partner);
  // It walks on in its cabin: the feet go with it.
  const proto::Vec3 on{11.f, 0.f, 26.f};
  CHECK(guard.Step({10.f, 0.f, 23.f}, &on, true, now += 0.03f) == Act::Hold);
  CHECK(guard.Target() == on);
  // Standing there: over.
  CHECK(Run(guard, {11.f, 0.f, 26.f}, now, 1.2f, &on, true) == Act::Stood);
}

TEST_CASE("the feet's hold ends lost as any, 60 s after the teleport") {
  landing::Guard guard;
  const proto::Vec3 partner{0.f, 0.f, 50.f}, spot{0.f, -2.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, &partner, now);
  CHECK(Run(guard, {0.f, -2.f, 45.f}, now, 0.07f, &partner) == Act::Hold);
  // 10 s neither dropped nor standing (1.5 m under it: a slope).
  CHECK(Run(guard, {0.f, -2.f, 48.5f}, now, 10.f, &partner) == Act::None);
  CHECK(guard.Step({0.f, -2.f, 45.f}, &partner, true, now += 0.03f) == Act::Feet);
  // 59 s since the teleport: held still.
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 48.5f, &partner) == Act::Hold);
  CHECK(Run(guard, {0.f, 0.f, 45.f}, now, 1.5f, &partner) == Act::Lost);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("sent to the feet at once, or with no partner, the spot never moves to feet") {
  const proto::Vec3 partner{0.f, 0.f, 50.f};
  float now = 0.f;
  landing::Guard feet;
  feet.Start(partner, true, &partner, now);
  CHECK(feet.AtFeet());
  CHECK(Run(feet, {0.f, 0.f, 45.f}, now, 5.f, &partner) == Act::Hold);
  landing::Guard alone;
  alone.Start({0.f, -2.f, 50.f}, true, nullptr, now);
  CHECK(Run(alone, {0.f, -2.f, 45.f}, now, 5.f) == Act::Hold);
  CHECK(alone.Target() == proto::Vec3{0.f, -2.f, 50.f});
}

TEST_CASE("before the teleport: nothing traced behind a standing partner near us, its feet") {
  CHECK(landing::ToFeet(10.f, false, true));
  CHECK(landing::ToFeet(landing::kTraceMetres, false, true));
  // Ground behind it, or the partner in the air: the spot behind.
  CHECK_FALSE(landing::ToFeet(10.f, true, true));
  CHECK_FALSE(landing::ToFeet(10.f, false, false));
  // Far off, the trace proves nothing: the spot behind, the hold decides.
  CHECK_FALSE(landing::ToFeet(landing::kTraceMetres + 1.f, false, true));
}

// pair-devices-lift, 2026-12-22: a test's teleport into a lift's cabin at
// the top of its shaft (27.3), our V stood there, then the cabin rode 45 m
// down with it 20 s after the teleport: read as a fall, put back up five
// times into the empty shaft, our V dead.
TEST_CASE("a ride down after our V stood at the spot is never a fall") {
  landing::Guard guard;
  const proto::Vec3 top{-1425.9f, 1966.2f, 27.3f};
  float now = 0.f;
  guard.Start(top, true, nullptr, now);
  // Standing in the cabin for a second: the guard is over.
  CHECK(Ride(guard, top, 0.f, now, 1.2f, kStanding) == Act::None);
  CHECK_FALSE(guard.Active());
  // 5 s later, 45 m down at 2.6 m/s, on the platform or standing in it.
  CHECK(Ride(guard, top, 0.f, now, 5.f, kStanding) == Act::None);
  CHECK(Ride(guard, top, -2.6f, now, 17.5f, kInLift) == Act::None);
}

TEST_CASE("a ride down from the first second is never a fall, nor held") {
  const proto::Vec3 top{0.f, 0.f, 27.3f};
  for (const auto flags : {kInLift, kStanding}) {
    landing::Guard guard;
    float now = 0.f;
    guard.Start(top, true, nullptr, now);
    // The cabin leaves as our V lands in it: 45 m down at 2.6 m/s, carried
    // (the state machine's moving lift) or standing in it.
    CHECK(Ride(guard, top, -2.6f, now, 18.f, flags) == Act::None);
    // At the bottom, standing still: over.
    CHECK(Ride(guard, {0.f, 0.f, top.z - 46.8f}, 0.f, now, 1.2f, kStanding) == Act::None);
    CHECK_FALSE(guard.Active());
  }
}

TEST_CASE("our V standing on ground under the spot is never lifted back to it") {
  landing::Guard guard;
  float now = 0.f;
  guard.Start({0.f, 0.f, 10.f}, true, nullptr, now);
  // Down the stairs at once, 3 m under the spot, standing: not held, and
  // the guard is over once it stood.
  CHECK(Ride(guard, {0.f, 0.f, 7.f}, 0.f, now, 1.2f, kStanding) == Act::None);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("a real fall through a floor not streamed in yet is held as before") {
  for (const auto flags : {kFalling, kStanding}) {
    landing::Guard guard;
    float now = 0.f;
    const proto::Vec3 spot{0.f, 0.f, 50.f};
    guard.Start(spot, true, nullptr, now);
    // Falling (in the air, or still "standing" by its state machine but
    // dropping faster than a lift): put back at 2.5 m.
    proto::Vec3 at = spot;
    float speed = 0.f;
    Act act = Act::None;
    for (int tick = 0; tick < 60 && act == Act::None; ++tick) {
      speed += 9.8f / 30.f;
      at.z -= speed / 30.f;
      act = guard.Step(at, nullptr, true, now += 1.f / 30.f, flags);
    }
    CHECK(act == Act::Hold);
    CHECK(guard.Target() == spot);
    CHECK(spot.z - at.z > landing::kDropMetres);
  }
}

TEST_CASE("a cabin that leaves as our V lands beside a partner in it: the spot rides with it") {
  landing::Guard guard;
  const proto::Vec3 partner{10.f, 0.f, 27.f}, spot{10.f, -1.f, 27.f};
  float now = 0.f;
  guard.Start(spot, true, &partner, now);
  // Our copy of the cabin is not there yet: our V falls in the shaft while
  // the partner's cabin goes down at 2.6 m/s. Held beside the partner,
  // where its cabin is now.
  CHECK(Ride(guard, spot, -8.f, now, 0.5f, kFalling, &partner, -2.6f) == Act::Hold);
  CHECK(guard.Target().z < spot.z);
  CHECK(guard.Target().z > spot.z - 2.f);
  // In our cabin beside the partner, both carried down, at its height for
  // a second: over, never put back.
  const proto::Vec3 riding = guard.Target(), with{10.f, 0.f, riding.z};
  CHECK(Ride(guard, riding, -2.6f, now, 10.f, kInLift, &with, -2.6f) == Act::Stood);
  CHECK_FALSE(guard.Active());
  CHECK(guard.Holds() == 1);
}

namespace {
// One teleport onto a spot whose floor (at the spot's level) streams in
// `arrival` ticks after it, at `fps`: our V falls (9.81 m/s²) and is put
// back by the guard, each put-back landing a few ticks later (read where it
// was until then); a floor that comes lands a V above it, and lifts one
// under it by up to `lift` metres (the engine's push out of an overlap).
// Whether our V ended under the floor, falling, with the guard over and no
// landing lost said: nobody watching it.
bool LostUnderFloor(int fps, int arrival, float lift) {
  landing::Guard guard;
  const float dt = 1.f / static_cast<float>(fps);
  const int lag = std::max(1, fps / 15);
  float now = 100.f, z = 0.f, vz = 0.f;
  int putBackAt = -1;
  bool standing = false, saidLost = false;
  guard.Start({0.f, 0.f, 0.f}, true, nullptr, now);
  for (int tick = 0; tick < arrival + 10 * fps; ++tick) {
    now += dt;
    const bool floor = tick >= arrival;
    if (tick == arrival && z < 0.f && z >= -lift) {
      z = vz = 0.f;
      standing = true;
    }
    if (putBackAt >= 0 && tick >= putBackAt) {
      z = vz = 0.f;
      putBackAt = -1;
      standing = floor;
    }
    if (!standing) {
      const float was = z;
      vz -= 9.81f * dt;
      z += vz * dt;
      if (floor && was >= 0.f && z < 0.f) {
        z = vz = 0.f;
        standing = true;
      }
    }
    const float below = !guard.WantsGround() ? landing::kNotTraced
                        : floor              ? 0.f
                                             : landing::kNoGround;
    const auto act =
        guard.Step({0.f, 0.f, z}, nullptr, true, now, standing ? kStanding : kFalling, below);
    if ((act == Act::Hold || act == Act::Back) && putBackAt < 0)
      putBackAt = tick + lag;
    saidLost = saidLost || act == Act::Lost;
  }
  return !standing && z < -1.f && !saidLost;
}
} // namespace

// The C++ review of 2026-12-23: the floor found while our V had fallen 0.1
// to 2.5 m under the spot ended the guard (`drop > kDropMetres` alone put
// back), and our V fell on under the floor, nobody watching: at 30 fps, 14
// to 155 of 201 arrival moments, by how far the engine lifts a V that
// overlaps a floor. Under the ground found, falling: put back.
TEST_CASE("a floor that streams in at any moment of a fall and put-back loses no V") {
  for (const int fps : {20, 30, 60, 120}) {
    for (const float lift : {0.f, 0.02f, 0.05f, 0.5f, 1.f}) {
      int lost = 0;
      for (int arrival = 0; arrival <= 200; ++arrival)
        lost += LostUnderFloor(fps, arrival, lift) ? 1 : 0;
      INFO("fps ", fps, ", lift ", lift);
      CHECK(lost == 0);
    }
  }
}

// CI 2026-12-24: a floor found with our V falling less than kUnderMetres
// under it ended the guard as if landed; one the engine does not lift fell
// on through it, nobody watching (15 to 44 of 201 at 20 to 120 fps).
TEST_CASE("found with our V falling just under the floor: traced again, then put back") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now);
  CHECK(guard.Step({0.f, 0.f, 49.97f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::None);
  CHECK(guard.Active());
  CHECK(guard.WantsGround());
  CHECK(guard.Step({0.f, 0.f, 49.94f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::None);
  CHECK(guard.Step({0.f, 0.f, 49.89f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::Back);
  CHECK(guard.Backs() == 1);
  // Caught by the floor instead: standing on it, over.
  landing::Guard caught;
  caught.Start(spot, true, nullptr, now);
  CHECK(caught.Step({0.f, 0.f, 49.97f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::None);
  CHECK(caught.Step({0.f, 0.f, 49.97f}, nullptr, true, now += 0.03f, kStanding, 0.f) == Act::None);
  CHECK_FALSE(caught.Active());
  // Held in the air just under ground found 2 m down, for ever: the wait
  // still ends it, no put-back.
  landing::Guard hover;
  hover.Start(spot, true, nullptr, now);
  int ticks = 0;
  while (hover.Active() && ticks < 10000) {
    CHECK(hover.Step({0.f, 0.f, 47.95f}, nullptr, true, now += 0.1f, kFalling, 2.f) == Act::None);
    ++ticks;
  }
  CHECK_FALSE(hover.Active());
  CHECK(ticks <= static_cast<int>((landing::kWaitSeconds + landing::kSpareSeconds) / 0.1f) + 2);
}

TEST_CASE(
    "found under the spot's floor while falling in the last 2.5 m: put back, over once above it") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now);
  CHECK(guard.Step({0.f, 0.f, 49.5f}, nullptr, true, now += 0.03f, kFalling, landing::kNoGround) ==
        Act::None);
  // The floor came at the spot's level, our V 1.5 m under it.
  CHECK(guard.Step({0.f, 0.f, 48.5f}, nullptr, true, now += 0.03f, kFalling, 0.f) == Act::Back);
  // Still read under it (the put-back lands later): not over.
  CHECK(guard.Step({0.f, 0.f, 48.f}, nullptr, true, now += 0.03f, kFalling) == Act::None);
  CHECK(guard.Active());
  // On it: over.
  CHECK(guard.Step(spot, nullptr, true, now += 0.03f, kStanding) == Act::Stood);
  CHECK_FALSE(guard.Active());
  // A floor found 2 m under the spot, our V 1.5 m under the spot: above it,
  // its own fall to it, never put back.
  landing::Guard above;
  above.Start(spot, true, nullptr, now);
  CHECK(above.Step({0.f, 0.f, 48.5f}, nullptr, true, now += 0.03f, kFalling, 2.f) == Act::None);
  CHECK_FALSE(above.Active());
}

TEST_CASE("a V falling as its line is lost is set on the ground under it") {
  using movement::Detailed;
  const auto flags = [](Detailed how, movement::Swim swim = movement::Swim::None) {
    return movement::Pack({.known = true, .detailed = how, .swim = swim});
  };
  CHECK(landing::SetDown(flags(Detailed::Fall), false, 40.f));
  CHECK(landing::SetDown(flags(Detailed::Jump), false, landing::kSetDownFrom));
  CHECK_FALSE(landing::SetDown(flags(Detailed::Fall), false, 1.5f));  // lands by itself
  CHECK_FALSE(landing::SetDown(flags(Detailed::Fall), false, -1.f));  // nothing traced
  CHECK_FALSE(landing::SetDown(flags(Detailed::Fall), true, 40.f));   // in its car, a jump
  CHECK_FALSE(landing::SetDown(flags(Detailed::Stand), false, 40.f)); // on what no trace sees
  CHECK_FALSE(landing::SetDown(flags(Detailed::Ladder), false, 40.f));
  CHECK_FALSE(landing::SetDown(0, false, 40.f));
}
