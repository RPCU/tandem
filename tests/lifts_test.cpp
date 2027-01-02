#include "tandem/lifts.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>

using namespace tandem;
using lifts::Cabin;
using lifts::Movement;
using lifts::Rider;

namespace {
constexpr float kDt = 1.f / 60.f;

// A ride of 20 m up, eased at both ends, that began at `t0`.
float Height(float t, float t0) {
  const float u = std::clamp((t - t0) / 5.f, 0.f, 1.f);
  return 20.f * u * u * (3.f - 2.f * u);
}
Cabin CabinAt(float t, float t0, float from = 0.f) {
  const bool rides = t >= t0 && t < t0 + 5.f;
  return {{0.f, 0.f, from + Height(t, t0)}, rides ? Movement::Up : Movement::Stopped};
}
} // namespace

TEST_CASE("lifts: an NPC that rides stands on our cabin's floor all the way, without a jolt") {
  // Its stream is 0.2 s behind our cabin; its feet 0.05 m over the floor.
  Rider rider;
  float last = 0.f, worst = 0.f, jolt = 0.f;
  for (float t = 0.f; t < 8.f; t += kDt) {
    const auto cabin = CabinAt(t, 1.f);
    const float told = 0.05f + Height(t, 1.2f);
    const float drawn = told + rider.Step(cabin, {.at = {0.5f, 0.5f, told}}, kDt);
    if (t > 1.9f)
      worst = std::max(worst, std::abs(drawn - cabin.at.z - 0.05f));
    if (t > 0.f)
      jolt = std::max(jolt, std::abs(drawn - last));
    last = drawn;
    if (t > 2.f && t < 5.5f)
      CHECK(rider.Rides());
  }
  CHECK(worst < 0.11f);
  CHECK(jolt < 0.2f); // 6 m/s at its fastest is 0.1 m a frame
  CHECK(rider.Idle());
}

TEST_CASE("lifts: one whose game's cabin left first rides too") {
  Rider rider;
  float worst = 0.f;
  for (float t = 0.f; t < 9.f; t += kDt) {
    const auto cabin = CabinAt(t, 1.3f);
    const float told = Height(t, 1.f);
    const float drawn = told + rider.Step(cabin, {.at = {0.f, 0.f, told}}, kDt);
    if (t > 2.2f)
      worst = std::max(worst, std::abs(drawn - cabin.at.z));
  }
  CHECK(worst < 0.11f);
  CHECK(rider.Idle());
}

TEST_CASE("lifts: one standing on the landing as the cabin leaves stays there") {
  Rider rider;
  for (float t = 0.f; t < 8.f; t += kDt)
    CHECK(rider.Step(CabinAt(t, 1.f), {.at = {3.5f, 0.f, 0.f}}, kDt) == 0.f);
}

TEST_CASE("lifts: one on another floor is not fetched by a passing cabin") {
  Rider rider;
  for (float t = 0.f; t < 8.f; t += kDt)
    CHECK(rider.Step(CabinAt(t, 1.f), {.at = {1.f, 0.f, 10.f}}, kDt) == 0.f);
}

TEST_CASE("lifts: a V in a moving lift by its own game's word rides at once; its jump is its own") {
  Rider rider;
  Cabin cabin{{0.f, 0.f, 4.f}, Movement::Up};
  for (int i = 0; i < 30; ++i)
    rider.Step(cabin, {.at = {0.f, 0.f, 3.5f}, .inLift = true}, kDt);
  CHECK(rider.Rides());
  CHECK(rider.Step(cabin, {.at = {0.f, 0.f, 3.5f}, .inLift = true}, kDt) == doctest::Approx(0.5f));
  CHECK(rider.Step(cabin, {.at = {0.f, 0.f, 4.3f}, .inLift = true, .air = true}, kDt) ==
        doctest::Approx(0.5f));
}

TEST_CASE("lifts: held on its way by a quest, the rider is held with our cabin") {
  Rider rider;
  Cabin cabin{{0.f, 0.f, 0.f}, Movement::Stopped};
  rider.Step(cabin, {.at = {}}, kDt);
  rider.Step(cabin, {.at = {}}, kDt);
  cabin = {{0.f, 0.f, 5.f}, Movement::Up};
  for (int i = 0; i < 30; ++i)
    rider.Step(cabin, {.at = {0.f, 0.f, 4.f}}, kDt);
  cabin.movement = Movement::Paused;
  for (int i = 0; i < 600; ++i)
    CHECK(rider.Step(cabin, {.at = {0.f, 0.f, 5.4f}}, kDt) == doctest::Approx(-0.4f));
  CHECK(rider.Rides());
}

TEST_CASE("lifts: a rider that steps out, or whose cabin is floors away, is its stream's again") {
  const auto riding = [] {
    Rider rider;
    for (int i = 0; i < 30; ++i)
      rider.Step({{0.f, 0.f, 1.f}, Movement::Up}, {.at = {0.f, 0.f, 0.5f}, .inLift = true}, kDt);
    return rider;
  };
  auto out = riding();
  for (int i = 0; i < 30; ++i)
    out.Step({{0.f, 0.f, 1.f}, Movement::Up}, {.at = {7.f, 0.f, 0.5f}}, kDt);
  CHECK(out.Idle());
  auto far = riding();
  for (int i = 0; i < 30; ++i)
    far.Step({{0.f, 0.f, 1.f}, Movement::Up}, {.at = {0.f, 0.f, 12.f}}, kDt);
  CHECK(far.Idle());
  // Its game's lift stands at another floor than ours: where its stream says.
  auto stands = riding();
  for (int i = 0; i < 120; ++i)
    stands.Step({{0.f, 0.f, 1.f}, Movement::Stopped}, {.at = {0.f, 0.f, 5.f}}, kDt);
  CHECK(stands.Idle());
}

TEST_CASE("lifts: who is inside, who is on the landing") {
  const Cabin cabin{{10.f, 10.f, 5.f}, Movement::Stopped};
  CHECK(lifts::Inside(cabin, {11.f, 11.f, 5.1f}));
  CHECK_FALSE(lifts::Inside(cabin, {11.f, 11.f, 9.f}));
  CHECK_FALSE(lifts::Inside(cabin, {14.f, 10.f, 5.f}));
  CHECK(lifts::Beside(cabin, {14.f, 10.f, 5.f}));
  CHECK_FALSE(lifts::Beside(cabin, {14.f, 10.f, 9.f}));
  CHECK_FALSE(lifts::Beside(cabin, {11.f, 11.f, 5.f}));
  CHECK_FALSE(lifts::Beside(cabin, {20.f, 10.f, 5.f}));
}

TEST_CASE("lifts: the doors wait a moment for one beside, longer for one that comes") {
  CHECK(lifts::Waits(0.f, 1.f));
  CHECK_FALSE(lifts::Waits(0.f, 2.f));
  CHECK(lifts::Waits(1.5f, 5.f));
  CHECK_FALSE(lifts::Waits(1.5f, 6.f));
}

TEST_CASE("lifts: a floor changed with no ride is a jump") {
  CHECK(lifts::Jumped(0, 0, 1));
  CHECK_FALSE(lifts::Jumped(2, 0, 1)); // it rides there
  CHECK_FALSE(lifts::Jumped(0, 1, 1));
  CHECK_FALSE(lifts::Jumped(0, -1, 1)); // never looked at
  CHECK(lifts::OnItsWay(3));
  CHECK_FALSE(lifts::OnItsWay(1));
}
