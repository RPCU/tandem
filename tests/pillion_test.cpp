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
  auto without = Waiting(); // the switch off, or a layout mismatch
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
  // it sits on its seat, not where the clip has it
  CHECK(Apart(hips, {0.f, -0.03f, 0.10f}) < 1e-4f);
}

TEST_CASE("pillion: it sits up whatever the clip under it, its head where it was turned") {
  const auto body = PlainBody();
  // the last frame of getting on (hips under the seat, bent to the
  // handlebars, looking down), riding hunched, and sitting straight
  auto crouched = Riding();
  crouched.hips = {0.f, 0.05f, -0.10f};
  crouched.local[B("Spine")] = AboutX(-0.9f);
  auto hunched = Riding();
  hunched.local[B("Spine")] = AboutX(-0.5f);
  auto straight = Riding();
  straight.local[B("Spine1")] = {};
  for (auto pose : {crouched, hunched, straight}) {
    pillion::SitBehind(pose, body, kSeat, 1.f);
    const auto at = pillion::Places(pose, body);
    const auto head = at[B("Head")], hips = at[pose::kHips];
    CHECK(head.z > 0.70f); // over its own seat
    CHECK(std::atan2(head.y - hips.y, head.z - hips.z) == doctest::Approx(0.20f).epsilon(0.05));
    CHECK(pose::Angle(pose::ToModel(pose)[B("Head")], {}) < 0.01f); // level, ahead
  }
  // looking 50 degrees to the right and down: to the right still
  auto aside = crouched;
  aside.local[B("Head")] = pose::Multiply(
      pose::Conjugate(pose::ToModel(crouched)[B("Neck1")]),
      pose::Multiply({0.f, 0.f, std::sin(-0.436f), std::cos(-0.436f)}, AboutX(-0.4f)));
  pillion::SitBehind(aside, body, kSeat, 1.f);
  CHECK(pose::Angle(pose::ToModel(aside)[B("Head")],
                    {0.f, 0.f, std::sin(-0.436f), std::cos(-0.436f)}) < 0.02f);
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

TEST_CASE("pillion: high on a tail it sits, it does not kneel") {
  // The Kusanagi: the rider's feet, tucked up behind it, one seat back and
  // 0.25 m up are level with that seat.
  const auto body = PlainBody();
  const auto seat = *pillion::SeatOffset("sportbike1_vehicle");
  auto pose = Riding();
  for (const std::string n : {"Left", "Right"}) {
    pose.local[B(n + "UpLeg")] = AboutX(1.0f);
    pose.local[B(n + "Leg")] = AboutX(-2.6f);
    pose.local[B(n + "Foot")] = AboutX(-0.2f);
  }
  const auto clip = pillion::Places(pose, body);
  REQUIRE(clip[B("LeftFoot")].z > -0.30f);
  REQUIRE(clip[B("LeftFoot")].y < -0.03f);
  for (int again = 0; again < 2; ++again) { // (twice, the same)
    pillion::SitBehind(pose, body, seat, 1.f);
    const auto at = pillion::Places(pose, body);
    for (const std::string n : {"Left", "Right"}) {
      const auto hip = at[B(n + "UpLeg")], knee = at[B(n + "Leg")], foot = at[B(n + "Foot")];
      CHECK(knee.y > hip.y + 0.20f);                          // the thigh forward
      CHECK(foot.z < knee.z - 0.15f);                         // the shin down
      CHECK(foot.z == doctest::Approx(-0.47f).epsilon(0.02)); // at the rider's pegs' height
      CHECK(at[B(n + "ToeBase")].z > foot.z - 0.10f);
    }
  }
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

TEST_CASE("pillion: the trunk follows the head a part of the way, softly, not for a glance") {
  CHECK(pillion::TrunkTurn(0.f) == 0.f);
  CHECK(pillion::TrunkTurn(0.29f) == 0.f);
  CHECK(pillion::TrunkTurn(pillion::kLookAside) == doctest::Approx(pillion::kTrunkMost));
  CHECK(pillion::TrunkTurn(3.f) == doctest::Approx(pillion::kTrunkMost));
  float last = 0.f;
  for (float aside = 0.f; aside < 1.4f; aside += 0.01f) {
    const float turn = pillion::TrunkTurn(aside);
    CHECK(turn >= last);
    CHECK(turn - last < 0.007f); // slower than the head, no step
    CHECK(turn <= aside * 0.5f); // the head leads
    CHECK(pillion::TrunkTurn(-aside) == doctest::Approx(-turn));
    last = turn;
  }
}

TEST_CASE("pillion: looking aside turns the chest; hands, hips, feet and head stay") {
  const auto body = PlainBody();
  for (auto family : {"sportbike1_vehicle", "sportbike2_vehicle", "sportbike3_vehicle"})
    for (const float alone : {0.f, 1.f}) {
      const auto seat = *pillion::SeatOffset(family);
      auto ahead = Riding();
      pillion::SitBehind(ahead, body, seat, 1.f, alone, 0.f);
      const auto was = pillion::Places(ahead, body);
      for (const float look : {-3.f, -1.2f, -0.8f, 0.8f, 1.2f, 3.f}) {
        CAPTURE(family);
        CAPTURE(alone);
        CAPTURE(look);
        auto pose = Riding();
        pillion::SitBehind(pose, body, seat, 1.f, alone, look);
        const auto at = pillion::Places(pose, body);
        for (const auto name : {"Hips", "Neck", "Head", "LeftHand", "RightHand", "LeftFoot",
                                "RightFoot", "LeftLeg", "RightLeg"})
          CHECK(Apart(at[B(name)], was[B(name)]) < 0.002f);
        // (the shoulder on the side it looks to goes back)
        const auto left = at[B("LeftArm")], right = at[B("RightArm")];
        const float chest = std::atan2(left.y - right.y, right.x - left.x);
        const float turned = pillion::TrunkTurn(look);
        CHECK(chest * turned > 0.f);
        CHECK(std::abs(chest) > std::abs(turned) * 0.6f);
        CHECK(std::abs(chest) < std::abs(turned) * 1.1f);
        for (const std::string n : {"Left", "Right"}) {
          CHECK(Apart(at[B(n + "Arm")], at[B(n + "ForeArm")]) ==
                doctest::Approx(0.29f).epsilon(0.001));
          CHECK(Apart(at[B(n + "ForeArm")], at[B(n + "Hand")]) ==
                doctest::Approx(0.27f).epsilon(0.001));
        }
        // sent and sat again by another game, whatever its own clip's head:
        // the same body
        auto sent = Riding();
        pillion::LookAside(sent, body, look, 1.f);
        pillion::SitBehind(sent, body, seat, 1.f, alone);
        auto twice = pose;
        pillion::SitBehind(twice, body, seat, 1.f, alone);
        const auto there = pillion::Places(sent, body), again = pillion::Places(twice, body);
        for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
          CHECK(Apart(there[bone], at[bone]) < 0.002f);
          CHECK(Apart(again[bone], at[bone]) < 0.01f);
        }
      }
    }
}

TEST_CASE("pillion: the look comes in with the hold, and moves without a jump") {
  const auto body = PlainBody();
  const auto clip = Riding();
  auto pose = clip;
  pillion::LookAside(pose, body, 1.f, 0.f);
  CHECK(pose.local == clip.local);
  pillion::LookAside(pose, body, std::numeric_limits<float>::quiet_NaN(), 1.f);
  CHECK(pose.local == clip.local);
  // a flick from one side to the other, told ten times a second, drawn at 60
  float look = pillion::kLookAside, most = 0.f;
  for (int frame = 0; frame < 60; ++frame) {
    const float next = pillion::EaseLook(look, -2.f, 1.f / 60.f);
    CHECK(next <= look);
    most = std::max(most, look - next);
    look = next;
  }
  CHECK(look == doctest::Approx(-pillion::kLookAside).epsilon(0.02));
  CHECK(most <= pillion::kLookFastest / 60.f + 1e-4f);
  CHECK(pillion::EaseLook(0.5f, std::numeric_limits<float>::quiet_NaN(), 0.1f) == 0.f);
  CHECK(pillion::EaseLook(0.5f, 1.f, 0.f) == 0.5f);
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

namespace {} // namespace

TEST_CASE("pillion: the eyes go to V's own head, whatever the camera's joint hangs from") {
  const auto turn = [](const proto::Quat &q, const proto::Vec3 &v) {
    const auto r = pose::Multiply(pose::Multiply(q, {v.x, v.y, v.z, 0.f}), pose::Conjugate(q));
    return proto::Vec3{r.i, r.j, r.k};
  };
  // The Arch man's clip: the joint 0.36 m over the seat, the head at 0.69.
  const proto::Vec3 eyes{0.f, 0.30f, 0.36f}, head{0.f, 0.21f, 0.69f}, rest{0.f, 0.041f, -0.036f};
  // (the rig's own frame there, and that clip's lean)
  for (const auto &hangs : {proto::Quat{}, proto::Quat{0.f, 0.7071f, 0.7071f, 0.f},
                            proto::Quat{0.f, -0.78f, -0.62f, 0.f}}) {
    const auto norm = pose::Normalized(hangs);
    const auto whole = turn(norm, pillion::EyesToHead(eyes, head, rest, hangs, 1.f));
    CHECK(Apart({eyes.x + whole.x, eyes.y + whole.y, eyes.z + whole.z}, {0.f, 0.251f, 0.654f}) <
          1e-4f);
    const auto half = turn(norm, pillion::EyesToHead(eyes, head, rest, hangs, 0.5f));
    CHECK(Apart(half, {whole.x / 2, whole.y / 2, whole.z / 2}) < 1e-4f);
    CHECK(Apart(pillion::EyesToHead(eyes, head, rest, hangs, 0.f), {}) < 1e-6f);
  }
}

TEST_CASE(
    "pillion: on every bike, from every clip, V's eyes are over its seat and past the rider") {
  const auto body = PlainBody();
  const proto::Vec3 rest{0.f, 0.041f, -0.036f}; // V's own rig's
  for (auto family : {"sportbike1_vehicle", "sportbike2_vehicle", "sportbike3_vehicle"}) {
    const auto seat = *pillion::SeatOffset(family);
    auto crouched = Riding();
    crouched.hips = {0.f, 0.05f, -0.10f};
    crouched.local[B("Spine")] = AboutX(-0.9f);
    for (auto pose : {Riding(), crouched}) {
      pillion::SitBehind(pose, body, seat, 1.f);
      const auto head = pillion::Places(pose, body)[B("Head")];
      const proto::Vec3 eyes{head.x + rest.x, head.y + rest.y, head.z + rest.z};
      CHECK(pillion::EyesFault(pillion::RiderAhead(seat), eyes, eyes) == "");
    }
  }
}

TEST_CASE("pillion: V's eyes at its head look past the rider, and to either side") {
  const auto rider = pillion::RiderAhead(*pillion::SeatOffset("sportbike2_vehicle"));
  // where the rule puts them, a man's and a woman's, over V's own seat
  for (const auto &eyes : {proto::Vec3{0.f, 0.13f, 0.73f}, proto::Vec3{0.f, 0.15f, 0.67f}}) {
    CHECK(pillion::EyesFault(rider, eyes, eyes) == "");
    CHECK(pillion::ToRider(rider, eyes, 0.785f) == pillion::kNothing);
  }
}

TEST_CASE("pillion: the eyes of 84b97c026, in the rider's jacket, are refused") {
  // pillion-look on the Arch, 2026-12-24: ahead of the rider's seat, over
  // it, aside; the look, degrees to the right. Its stills showed the
  // rider's back over the whole picture, and V's own empty collar.
  struct Seen {
    float ahead, over, aside, look;
  };
  constexpr Seen kSeen[] = {{-0.333f, 0.361f, -0.003f, 0.2f},   {-0.373f, 0.435f, -0.079f, 27.2f},
                            {-0.306f, 0.417f, -0.151f, 54.2f},  {-0.219f, 0.404f, -0.189f, 81.0f},
                            {-0.123f, 0.419f, -0.178f, 108.1f}, {-0.323f, 0.385f, 0.101f, -25.3f},
                            {-0.278f, 0.371f, 0.164f, -51.6f},  {-0.204f, 0.373f, 0.205f, -78.8f},
                            {-0.150f, 0.410f, 0.204f, -105.3f}, {-0.397f, 0.444f, 0.005f, 0.7f}};
  const auto rider = pillion::RiderAhead(*pillion::SeatOffset("sportbike2_vehicle"));
  const proto::Vec3 meant{0.f, 0.25f, 0.65f};
  for (const auto &seen : kSeen) {
    CAPTURE(seen.look);
    const proto::Vec3 eyes{seen.aside, seen.ahead + 0.34f, seen.over - 0.04f};
    CHECK(pillion::EyesFault(rider, eyes, meant) == "lower than anyone's over their seat");
    // and at the right height, off the head all the same
    CHECK(pillion::EyesFault(rider, {eyes.x, eyes.y, 0.65f}, meant) == "not where our V's head is");
  }
  // Straight ahead, the rider's back was a hand's breadth away: refused by
  // that alone, were V's head there.
  const proto::Vec3 ahead{-0.003f, 0.007f, 0.321f};
  CHECK(pillion::ToRider(rider, ahead, 0.f) < 0.25f);
  const proto::Vec3 higher{0.f, 0.25f, 0.56f};
  CHECK(pillion::EyesFault(rider, higher, higher) == "the rider's body fills the view ahead");
  // beside the rider's shoulder, looking across it
  const proto::Vec3 beside{-0.60f, 0.62f, 0.56f};
  CHECK(pillion::EyesFault(rider, beside, beside) == "the rider's body fills the view aside");
  const float nan = std::numeric_limits<float>::quiet_NaN();
  CHECK(pillion::EyesFault(rider, {nan, nan, nan}, meant) != "");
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
    const proto::Vec3 on{hip.x + (knee.x - hip.x) * 0.20f, hip.y + (knee.y - hip.y) * 0.20f,
                         hip.z + (knee.z - hip.z) * 0.20f + 0.09f};
    // there, not stopped short by an arm held out straight
    CHECK(Apart(at[B(n + "Hand")], on) < 0.02f);
  }
}

TEST_CASE("pillion: it sits up once its leg is over the bike, not before") {
  const auto body = PlainBody();
  auto pose = Riding();
  for (const float side : {-1.f, 1.f}) // a foot on each side, 0.2 m out
    pose.local[B(side < 0.f ? "LeftUpLeg" : "RightUpLeg")] =
        pose::Multiply({0.f, side * std::sin(-0.12f), 0.f, std::cos(0.12f)}, AboutX(1.2f));
  REQUIRE(pillion::Places(pose, body)[B("RightFoot")].x > 0.12f);
  CHECK(pillion::LegOver(pose, body));
  auto swinging = pose; // the right leg up over the tail
  swinging.local[B("RightUpLeg")] = AboutX(-1.7f);
  CHECK_FALSE(pillion::LegOver(swinging, body));
  auto beside = pose; // both feet on the left of it
  beside.hips = {-0.5f, 0.f, 0.f};
  CHECK_FALSE(pillion::LegOver(beside, body));
  // a clip that never shows it: once the getting on is done, all the same
  CHECK_FALSE(pillion::SitsUp(false, pillion::kHoldBefore));
  CHECK(pillion::SitsUp(true, 0.f));
  CHECK(pillion::SitsUp(false, 1.5f));
}

TEST_CASE("pillion: it holds from the end of getting on until it gets off") {
  CHECK_FALSE(pillion::Holds(false, false, 0.f));
  CHECK_FALSE(pillion::Holds(true, false, 1.5f)); // it has only just begun
  CHECK(pillion::Holds(true, false, 0.3f));
  CHECK(pillion::Holds(true, false, 0.f));
  CHECK_FALSE(pillion::Holds(true, true, 0.f));
}
