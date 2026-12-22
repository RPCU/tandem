// A teleport of ours held until its ground is there (tandem/landing.hpp).

#include "tandem/landing.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using landing::Act;

namespace {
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
  // Held no more: a drop now is V's own (off the cabin, down the stairs).
  CHECK(guard.Step({-1425.f, 1966.f, 20.f}, nullptr, true, now += 0.03f) == Act::None);
  CHECK(guard.Active()); // the long fall's guard still runs
}

TEST_CASE("a hold that never finds its ground ends lost; a loading screen does not count") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 50.f};
  float now = 0.f;
  guard.Start(spot, true, nullptr, now);
  // A minute without a tick (a loading screen): one tick's worth.
  now += 60.f;
  CHECK(guard.Step({0.f, 0.f, 40.f}, nullptr, true, now) == Act::Hold);
  CHECK(Run(guard, {0.f, 0.f, 40.f}, now, 14.f) == Act::Hold);
  CHECK(Run(guard, {0.f, 0.f, 40.f}, now, 1.5f) == Act::Lost);
  CHECK_FALSE(guard.Active());
}

TEST_CASE("a spot in the air is not held: only a long fall is put back, five times") {
  landing::Guard guard;
  const proto::Vec3 spot{0.f, 0.f, 300.f};
  float now = 0.f;
  guard.Start(spot, false, nullptr, now); // a test's teleport up
  CHECK(guard.Step({0.f, 0.f, 290.f}, nullptr, true, now += 0.1f) == Act::None);
  for (int n = 0; n < landing::kFallBacks; ++n)
    CHECK(guard.Step({0.f, 0.f, 250.f}, nullptr, true, now += 0.1f) == Act::Back);
  CHECK(guard.Step({0.f, 0.f, 250.f}, nullptr, true, now += 0.1f) == Act::Lost);
  // Gone its own way (more than 10 m off): nothing.
  landing::Guard away;
  away.Start(spot, true, nullptr, now);
  CHECK(away.Step({20.f, 0.f, 200.f}, nullptr, true, now += 0.1f) == Act::None);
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
