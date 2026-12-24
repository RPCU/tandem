// Riding on the back of a partner's bike (tandem/pillion.hpp).

#include "tandem/pillion.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <string>

using namespace tandem;
using pillion::Offer;

namespace {
// A partner sits on a bike that stands still, its back seat free.
pillion::Asked Waiting() {
  return {.inSession = true,
          .bike = true,
          .driverSeat = true,
          .partnerRides = true,
          .hasBack = true,
          .backFree = true,
          .speed = 0.f};
}
} // namespace

TEST_CASE("pillion: the seat behind a partner is offered on its bike") {
  CHECK(pillion::OfferFor(Waiting()) == Offer::Back);
}

TEST_CASE("pillion: everything else is the game's own answer") {
  for (auto field : {&pillion::Asked::inSession, &pillion::Asked::bike, &pillion::Asked::driverSeat,
                     &pillion::Asked::partnerRides}) {
    auto asked = Waiting();
    asked.*field = false;
    CHECK(pillion::OfferFor(asked) == Offer::Game);
    // whatever the back seat is
    asked.hasBack = asked.backFree = false;
    CHECK(pillion::OfferFor(asked) == Offer::Game);
  }
}

TEST_CASE("pillion: a partner is never thrown off its bike for want of a back seat") {
  auto full = Waiting(); // a third player is on it
  full.backFree = false;
  CHECK(pillion::OfferFor(full) == Offer::None);
  auto without = Waiting(); // built with the switch off, or a layout mismatch
  without.hasBack = false;
  CHECK(pillion::OfferFor(without) == Offer::None);
  auto rolling = Waiting();
  rolling.speed = pillion::kBoardSpeed;
  CHECK(pillion::OfferFor(rolling) == Offer::None);
  rolling.speed = std::numeric_limits<float>::quiet_NaN();
  CHECK(pillion::OfferFor(rolling) == Offer::None);
}

TEST_CASE("pillion: a passenger without its seat is never put at the handlebars") {
  CHECK_FALSE(pillion::MayTakeInstead(true, true, false));
  CHECK(pillion::MayTakeInstead(true, true, true));   // it is the rider
  CHECK(pillion::MayTakeInstead(true, false, false)); // the back seat itself
  CHECK(pillion::MayTakeInstead(false, true, false)); // a car, as before
}

TEST_CASE("pillion: every family of bikes has its seat behind the rider, none for a bike unknown") {
  for (auto family : {"sportbike1_vehicle", "sportbike2_vehicle", "sportbike3_vehicle"}) {
    const auto seat = pillion::SeatOffset(family);
    REQUIRE(seat);
    CHECK(seat->x == 0.f);
    CHECK(seat->y < -0.25f);
    CHECK(seat->y > -0.6f);
    CHECK(seat->z >= 0.f);
  }
  CHECK_FALSE(pillion::SeatOffset("sport1_vehicle"));
  CHECK_FALSE(pillion::SeatOffset(""));
}

TEST_CASE("pillion: the one behind falls with its rider") {
  using proto::ExitKind;
  for (const auto kind : {ExitKind::Thrown, ExitKind::Knocked, ExitKind::Exploded}) {
    CHECK(pillion::FallsWith(kind, 0.f));
    CHECK(pillion::FallsWith(kind, 30.f));
  }
  for (const auto kind : {ExitKind::Bail, ExitKind::Dead}) {
    CHECK_FALSE(pillion::FallsWith(kind, 0.f));
    CHECK_FALSE(pillion::FallsWith(kind, pillion::kFallSpeed - 0.1f));
    CHECK(pillion::FallsWith(kind, pillion::kFallSpeed));
  }
  CHECK_FALSE(pillion::FallsWith(ExitKind::Normal, 30.f));
}

TEST_CASE("pillion: thrown with the bike's speed, never faster than the cap, and up") {
  const auto slow = pillion::Throw({3.f, -4.f, 0.f});
  CHECK(slow.x == doctest::Approx(3.f));
  CHECK(slow.y == doctest::Approx(-4.f));
  CHECK(slow.z == doctest::Approx(pillion::kThrowUp));
  const auto fast = pillion::Throw({0.f, 60.f, 0.f});
  CHECK(fast.y == doctest::Approx(pillion::kThrowMost));
  const auto bad = pillion::Throw({std::numeric_limits<float>::infinity(), 0.f, 0.f});
  CHECK(bad.x == 0.f);
  CHECK(bad.z == pillion::kThrowUp);
}

// ---- the pose behind the rider ----

namespace {
std::size_t B(const std::string &name) {
  const int bone = pose::BoneIndex(name);
  REQUIRE(bone >= 0);
  return static_cast<std::size_t>(bone);
}
float Apart(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) +
                   (a.z - b.z) * (a.z - b.z));
}
proto::Quat AboutX(float angle) { return {std::sin(angle / 2), 0.f, 0.f, std::cos(angle / 2)}; }

// A plain body of our own, standing with its arms down: every bone's frame
// is the body's (X right, Y forward, Z up).
pillion::Body PlainBody() {
  pillion::Body body;
  body.hips = 1.f;
  auto &at = body.offset;
  at[B("Spine")] = {0.f, 0.f, 0.10f};
  at[B("Spine1")] = at[B("Spine2")] = at[B("Spine3")] = {0.f, 0.f, 0.12f};
  at[B("Neck")] = {0.f, 0.f, 0.18f};
  at[B("Neck1")] = at[B("Head")] = {0.f, 0.f, 0.06f};
  for (const float side : {-1.f, 1.f}) {
    const std::string n = side < 0.f ? "Left" : "Right";
    at[B(n + "Shoulder")] = {side * 0.05f, 0.f, 0.12f};
    at[B(n + "Arm")] = {side * 0.13f, 0.f, 0.f};
    at[B(n + "ForeArm")] = {0.f, 0.f, -0.29f};
    at[B(n + "Hand")] = {0.f, 0.f, -0.27f};
    at[B(n + "UpLeg")] = {side * 0.10f, 0.f, -0.05f};
    at[B(n + "Leg")] = {0.f, 0.f, -0.45f};
    at[B(n + "Foot")] = {0.f, 0.f, -0.44f};
    at[B(n + "Heel")] = {0.f, -0.02f, -0.06f};
    at[B(n + "ToeBase")] = {0.f, 0.15f, 0.f};
    float row = 0.03f;
    for (const auto *finger : {"Index", "Middle", "Ring", "Pinky"}) {
      at[B(n + "InHand" + finger)] = {0.f, row, -0.03f};
      at[B(n + "Hand" + finger + "1")] = {0.f, 0.f, -0.06f};
      at[B(n + "Hand" + finger + "2")] = {0.f, 0.f, -0.04f};
      at[B(n + "Hand" + finger + "3")] = {0.f, 0.f, -0.03f};
      row -= 0.02f;
    }
  }
  return body;
}

// As the rider's clip has it: thighs forward, shins back down, the trunk
// leaning, the arms out to handlebars.
pose::Pose Riding() {
  pose::Pose pose;
  pose.hips = {0.f, 0.f, 0.f};
  for (const std::string n : {"Left", "Right"}) {
    pose.local[B(n + "UpLeg")] = AboutX(1.2f);
    pose.local[B(n + "Leg")] = AboutX(-1.6f);
    pose.local[B(n + "Arm")] = AboutX(1.5f);
  }
  pose.local[B("Spine1")] = AboutX(-0.5f);
  return pose;
}
const proto::Vec3 kSeat{0.f, -0.40f, 0.08f};
} // namespace

TEST_CASE("pillion: behind a rider the hands go to its waist, not to the handlebars") {
  const auto body = PlainBody();
  auto pose = Riding();
  const auto before = pillion::Places(pose, body);
  pillion::SitBehind(pose, body, kSeat, 1.f);
  const auto at = pillion::Places(pose, body);
  const auto hips = at[pose::kHips];
  for (const float side : {-1.f, 1.f}) {
    const auto hand = at[B(side < 0.f ? "LeftHand" : "RightHand")];
    // the rider's hips are 0.40 m ahead and 0.08 m below ours
    CHECK(std::abs(hand.x - side * 0.17f) < 0.02f);
    CHECK(hand.y - hips.y > 0.30f);
    CHECK(hand.y - hips.y < 0.42f);
    CHECK(std::abs(hand.z - (hips.z - 0.08f + 0.12f + 0.04f)) < 0.02f);
    // the elbow outside the arm's line and below the shoulder, never crossed
    const auto elbow = at[B(side < 0.f ? "LeftForeArm" : "RightForeArm")];
    CHECK(elbow.x * side > 0.17f);
    CHECK(elbow.z < at[B(side < 0.f ? "LeftArm" : "RightArm")].z);
    // the fingers forward along the waist, bent toward the rider
    const auto knuckle = at[B(side < 0.f ? "LeftHandMiddle1" : "RightHandMiddle1")];
    const auto tip = at[B(side < 0.f ? "LeftHandMiddle3" : "RightHandMiddle3")];
    CHECK(knuckle.y > hand.y + 0.05f);
    CHECK((tip.x - knuckle.x) * side < 0.f);
  }
  // it sits where the clip has it
  CHECK(Apart(hips, before[pose::kHips]) < 1e-4f);
}

TEST_CASE("pillion: a rider hunched over its handlebars, the one behind upright, its look kept") {
  const auto body = PlainBody();
  auto pose = Riding();
  pose.local[B("Spine")] = AboutX(-0.5f); // hunched: its head well ahead of its hips
  const auto lookBefore = pose::ToModel(pose)[B("Head")];
  const auto was = pillion::Places(pose, body);
  pillion::SitBehind(pose, body, kSeat, 1.f);
  const auto at = pillion::Places(pose, body);
  const auto head = at[B("Head")], hips = at[pose::kHips];
  REQUIRE(was[B("Head")].y - hips.y > 0.35f);
  CHECK(std::atan2(head.y - hips.y, head.z - hips.z) < 0.42f); // 18 degrees, and the neck's share
  CHECK(head.y < was[B("Head")].y - 0.12f);                    // back from the rider
  CHECK(pose::Angle(pose::ToModel(pose)[B("Head")], lookBefore) < 0.01f);
  // one that sits upright already is left so
  auto sitting = Riding();
  sitting.local[B("Spine1")] = {};
  const auto still = pillion::Places(sitting, body);
  pillion::SitBehind(sitting, body, kSeat, 1.f);
  CHECK(Apart(pillion::Places(sitting, body)[B("Head")], still[B("Head")]) < 1e-3f);
}

TEST_CASE("pillion: the feet stay where the clip has them, the knees swing out") {
  const auto body = PlainBody();
  auto pose = Riding();
  const auto before = pillion::Places(pose, body);
  pillion::SitBehind(pose, body, kSeat, 1.f);
  const auto at = pillion::Places(pose, body);
  for (const float side : {-1.f, 1.f}) {
    const std::string n = side < 0.f ? "Left" : "Right";
    CHECK(Apart(at[B(n + "Foot")], before[B(n + "Foot")]) < 0.005f);
    CHECK(at[B(n + "Leg")].x * side > before[B(n + "Leg")].x * side + 0.05f);
  }
}

TEST_CASE("pillion: the rider puts a foot down, the one behind keeps both up") {
  const auto body = PlainBody();
  auto pose = Riding();
  pose.local[B("RightUpLeg")] = AboutX(0.3f); // its right foot on the road
  pose.local[B("RightLeg")] = AboutX(-0.2f);
  const auto before = pillion::Places(pose, body);
  REQUIRE(before[B("RightFoot")].z < before[B("LeftFoot")].z - 0.2f);
  pillion::SitBehind(pose, body, kSeat, 1.f);
  const auto at = pillion::Places(pose, body);
  const auto left = at[B("LeftFoot")], right = at[B("RightFoot")];
  CHECK(Apart(left, before[B("LeftFoot")]) < 0.005f);
  CHECK(Apart(right, {-left.x, left.y, left.z}) < 0.005f);
  const auto k = at[B("LeftLeg")], l = at[B("RightLeg")];
  CHECK(Apart(l, {-k.x, k.y, k.z}) < 0.06f); // its knee up beside the other, not splayed
  const auto a = at[B("LeftToeBase")], b = at[B("RightToeBase")];
  CHECK(Apart(b, {-a.x, a.y, a.z}) < 0.03f);
}

TEST_CASE("pillion: a pose sat behind twice is the same pose") {
  const auto body = PlainBody();
  auto once = Riding();
  pillion::SitBehind(once, body, kSeat, 1.f);
  auto twice = once;
  pillion::SitBehind(twice, body, kSeat, 1.f);
  const auto a = pillion::Places(once, body), b = pillion::Places(twice, body);
  for (std::size_t bone = 0; bone < pose::kBones; ++bone)
    CHECK(Apart(a[bone], b[bone]) < 0.01f); // (the neck's share of the trunk's turn)
}

TEST_CASE("pillion: no bone changes its length, whatever the seat") {
  const auto body = PlainBody();
  for (const auto &seat : {kSeat, proto::Vec3{0.f, -0.1f, 0.f}, proto::Vec3{0.f, -1.5f, 0.5f}}) {
    auto pose = Riding();
    pillion::SitBehind(pose, body, seat, 1.f);
    const auto at = pillion::Places(pose, body);
    for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
      const auto &q = pose.local[bone];
      const float n = q.i * q.i + q.j * q.j + q.k * q.k + q.r * q.r;
      CHECK(n == doctest::Approx(1.f).epsilon(0.001));
      REQUIRE(std::isfinite(at[bone].x + at[bone].y + at[bone].z));
    }
    CHECK(Apart(at[B("LeftArm")], at[B("LeftForeArm")]) == doctest::Approx(0.29f).epsilon(0.001));
    CHECK(Apart(at[B("LeftForeArm")], at[B("LeftHand")]) == doctest::Approx(0.27f).epsilon(0.001));
  }
}

TEST_CASE("pillion: the eyes move back on the bike, wherever V looks") {
  const auto aboutZ = [](float a) {
    return proto::Quat{0.f, 0.f, std::sin(a / 2), std::cos(a / 2)};
  };
  const auto turn = [](const proto::Quat &q, const proto::Vec3 &v) {
    const auto r = pose::Multiply(pose::Multiply(q, {v.x, v.y, v.z, 0.f}), pose::Conjugate(q));
    return proto::Vec3{r.i, r.j, r.k};
  };
  const auto bike = pose::Multiply(aboutZ(1.1f), AboutX(0.2f)); // on a slope
  const proto::Vec3 move{0.02f, -0.20f, 0.08f};
  const auto want = turn(bike, move);
  for (const float yaw : {0.f, 0.8f, 1.57f, 2.4f, -1.57f}) {
    for (const float pitch : {0.f, -0.7f, 0.5f}) {
      // whichever of the two carries the look: what it hangs on, or itself
      const auto look = pose::Multiply(aboutZ(yaw), AboutX(pitch));
      for (const auto &own : {proto::Quat{}, look, AboutX(pitch)}) {
        const auto hung = pose::Multiply(pose::Multiply(bike, look), pose::Conjugate(own));
        const auto local = pillion::EyesFrom(move, pose::Multiply(hung, own), own, bike);
        CHECK(Apart(turn(hung, local), want) < 1e-4f);
      }
    }
  }
  CHECK(Apart(pillion::EyesFrom(move, bike, {}, bike), move) < 1e-5f);
}

TEST_CASE("pillion: getting on and off, the hands move without a jump") {
  const auto body = PlainBody();
  const auto clip = Riding();
  auto last = pillion::Places(clip, body);
  float weight = 0.f, most = 0.f;
  for (int frame = 0; frame < 60; ++frame) {
    weight = pillion::SettleWeight(weight, frame < 30, 1.f / 60.f);
    auto pose = clip;
    pillion::SitBehind(pose, body, kSeat, weight);
    const auto at = pillion::Places(pose, body);
    most = std::max(most, Apart(at[B("RightHand")], last[B("RightHand")]));
    last = at;
  }
  CHECK(weight == 0.f);
  CHECK(most < 0.06f); // m a frame at 60 a second: about 3 m/s
  auto pose = clip;
  pillion::SitBehind(pose, body, kSeat, 0.f);
  CHECK(pose.local == clip.local);
}

TEST_CASE("pillion: with the rider gone the hands rest on its own thighs, within reach") {
  const auto body = PlainBody();
  auto pose = Riding();
  pillion::SitBehind(pose, body, kSeat, 1.f, 1.f);
  const auto at = pillion::Places(pose, body);
  for (const std::string n : {"Left", "Right"}) {
    const auto hip = at[B(n + "UpLeg")], knee = at[B(n + "Leg")];
    const proto::Vec3 on{hip.x + (knee.x - hip.x) * 0.35f, hip.y + (knee.y - hip.y) * 0.35f,
                         hip.z + (knee.z - hip.z) * 0.35f + 0.09f};
    // there, not stopped short by an arm held out straight
    CHECK(Apart(at[B(n + "Hand")], on) < 0.02f);
  }
}

TEST_CASE("pillion: it holds from the end of getting on until it gets off") {
  CHECK_FALSE(pillion::Holds(false, false, 0.f));
  CHECK_FALSE(pillion::Holds(true, false, 1.5f)); // the leg still going over
  CHECK(pillion::Holds(true, false, 0.3f));
  CHECK(pillion::Holds(true, false, 0.f));
  CHECK_FALSE(pillion::Holds(true, true, 0.f));
}
