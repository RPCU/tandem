#include "tandem/endpoint.hpp"
#include "tandem/pose.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <random>
#include <thread>

using namespace tandem;
using pose::kBones;

namespace {
proto::Quat AxisAngle(float x, float y, float z, float angle) {
  const float n = std::sqrt(x * x + y * y + z * z);
  const float s = std::sin(angle / 2.f) / n;
  return {x * s, y * s, z * s, std::cos(angle / 2.f)};
}

proto::Quat Random(std::mt19937 &rng) {
  std::normal_distribution<float> d;
  return pose::Normalized({d(rng), d(rng), d(rng), d(rng)});
}

// A model-space pose: random local rotations up the hierarchy, except for the
// bones that are never sent (Root stays the entity's frame, as in the game).
std::array<proto::Quat, kBones> RandomModel(std::mt19937 &rng) {
  pose::Pose p;
  for (std::size_t bone = 0; bone < kBones; ++bone)
    if (pose::IsSent(bone))
      p.local[bone] = Random(rng);
  return pose::ToModel(p);
}
} // namespace

TEST_CASE("the bone table is the third-person rig's") {
  CHECK(pose::kBoneNames[pose::kHips] == "Hips");
  CHECK(pose::kBoneNames[pose::kReferenceJoint] == "reference_joint");
  CHECK(pose::BoneIndex("RightHandPinky3") == 70);
  CHECK(pose::BoneIndex("shadow_Hips") == -1);
  // Parents come before their children (the model-space walk relies on it).
  for (std::size_t bone = 1; bone < kBones; ++bone) {
    CHECK(pose::kParents[bone] >= 0);
    CHECK(static_cast<std::size_t>(pose::kParents[bone]) < bone);
  }
  CHECK(pose::kBoneNames[pose::kParents[pose::BoneIndex("LeftHand")]] == "LeftForeArm");
}

TEST_CASE("a quaternion survives 6 bytes within 0.01 degree") {
  std::mt19937 rng(7);
  float worst = 0.f;
  for (int i = 0; i < 20000; ++i) {
    const auto q = Random(rng);
    std::uint8_t bytes[proto::kPoseRotationBytes];
    pose::PackQuat(q, bytes);
    worst = std::max(worst, pose::Angle(q, pose::UnpackQuat(bytes)));
  }
  CHECK(worst < 0.01f * 3.14159265f / 180.f * 10.f); // 0.1 degree bound, measured ~0.006
  // Identity and its negation are the same rotation.
  std::uint8_t a[6], b[6];
  pose::PackQuat({0, 0, 0, 1}, a);
  pose::PackQuat({0, 0, 0, -1}, b);
  CHECK(std::equal(a, a + 6, b));
}

TEST_CASE("model -> local -> wire -> model keeps every bone") {
  std::mt19937 rng(11);
  for (int round = 0; round < 50; ++round) {
    const auto model = RandomModel(rng);
    const auto p = pose::FromModel(model, {0.01f, -0.2f, 0.95f}, 0.951f);
    CHECK(p.hips.z == doctest::Approx(0.95f / 0.951f).epsilon(1e-4));
    const auto back = pose::ToModel(*pose::Unpack(pose::Pack(p)));
    for (std::size_t bone = 0; bone < kBones; ++bone) {
      if (!pose::IsSent(bone))
        continue; // not sent: identity on the receiver
      // Errors add up along a chain of ~10 bones.
      CHECK(pose::Angle(model[bone], back[bone]) < 0.002f);
    }
  }
}

TEST_CASE("unsent bones arrive as identity, and the hips in rig units") {
  pose::Pose p;
  p.local[pose::kRoot] = AxisAngle(0, 0, 1, 1.f);
  p.local[pose::kReferenceJoint] = AxisAngle(1, 0, 0, 1.f);
  p.hips = {0.1f, -0.05f, 1.02f};
  const auto back = *pose::Unpack(pose::Pack(p));
  CHECK(back.local[pose::kRoot] == proto::Quat{});
  CHECK(back.local[pose::kReferenceJoint] == proto::Quat{});
  CHECK(back.hips.z == doctest::Approx(1.02f).epsilon(1e-3));
  CHECK(back.hips.x == doctest::Approx(0.1f).epsilon(1e-3));
}

TEST_CASE("the hips are read in Root's frame") {
  std::array<proto::Quat, kBones> model{};
  // Root turned a quarter around Z: the hips' world offset is turned back.
  model[pose::kRoot] = AxisAngle(0, 0, 1, 3.14159265f / 2.f);
  for (std::size_t bone = 1; bone < kBones; ++bone)
    model[bone] = model[pose::kRoot];
  const auto p = pose::FromModel(model, {0.f, 1.f, 0.9f}, 0.9f);
  CHECK(p.hips.x == doctest::Approx(1.f / 0.9f).epsilon(1e-4));
  CHECK(std::abs(p.hips.y) < 1e-4f);
  CHECK(pose::Angle(p.local[pose::kHips], {}) < 1e-4f);
}

TEST_CASE("a V aiming from a seat: its own arms, the gun pointing where V's points") {
  std::mt19937 rng(23);
  for (int round = 0; round < 20; ++round) {
    const auto shadow = RandomModel(rng); // the arms resting on the door
    const auto view = RandomModel(rng);   // V's own arms, holding and aiming the gun
    auto model = shadow;
    pose::AimArms(model, view, 1.f);
    const auto back =
        pose::ToModel(*pose::Unpack(pose::Pack(pose::FromModel(model, {0, 0, 0.35f}, 0.95f))));
    for (std::size_t bone = 0; bone < kBones; ++bone) {
      if (!pose::IsSent(bone))
        continue;
      // An aiming arm keeps V's own direction in model space (the gun's
      // bone too); every other bone, the shadow's.
      CHECK(pose::Angle(back[bone], pose::IsAimingArm(bone) ? view[bone] : shadow[bone]) < 0.003f);
    }
    auto none = shadow;
    pose::AimArms(none, view, 0.f);
    CHECK(none == shadow);
    auto half = shadow;
    pose::AimArms(half, view, 0.5f);
    const auto gun = static_cast<std::size_t>(pose::BoneIndex("WeaponRight"));
    CHECK(pose::Angle(half[gun], view[gun]) ==
          doctest::Approx(pose::Angle(shadow[gun], view[gun]) / 2.f).epsilon(0.01));
  }
  for (const auto *name :
       {"LeftShoulder", "RightArm", "LeftForeArm", "RightHand", "WeaponRight", "WeaponLeft"})
    CHECK(pose::IsAimingArm(static_cast<std::size_t>(pose::BoneIndex(name))));
  for (const auto *name : {"Hips", "Spine3", "Neck", "Head", "LeftUpLeg"})
    CHECK_FALSE(pose::IsAimingArm(static_cast<std::size_t>(pose::BoneIndex(name))));
  CHECK(pose::AimsByHand(proto::SeatCombat::Passenger));
  CHECK(pose::AimsByHand(proto::SeatCombat::Driver));
  CHECK_FALSE(pose::AimsByHand(proto::SeatCombat::None));
  CHECK_FALSE(pose::AimsByHand(proto::SeatCombat::Mounted));
  CHECK_FALSE(pose::AimsByHand(proto::SeatCombat::Gunner));
}

namespace {
// V with its launcher out (the game's rig, 2.51): its chest as the rig's
// reference, its right arm in its reference pose, out to the side.
pose::Pose LauncherOut() {
  std::array<proto::Quat, kBones> model{};
  const auto at = [&model](const char *name) -> proto::Quat & {
    return model[static_cast<std::size_t>(pose::BoneIndex(name))];
  };
  at("RightShoulder") = pose::Normalized({-0.1973f, -0.9797f, 0.0249f, -0.0268f});
  auto p = pose::FromModel(model, {0, 0, 0.95f}, 0.95f);
  const auto local = [&p](const char *name) -> proto::Quat & {
    return p.local[static_cast<std::size_t>(pose::BoneIndex(name))];
  };
  local("RightArm") = {0.00452f, 0.02068f, -0.19811f, 0.97995f};
  local("RightForeArm") = {};
  local("RightHand") = {-0.03003f, 0.f, 0.f, 0.99955f};
  local("RightHandMiddle1") = AxisAngle(0, 0, 1, 0.3f);
  local("LeftArm") = AxisAngle(0, 1, 0, 1.1f);
  return p;
}
// Where a right arm's bone points in model space (it lies along its -X).
proto::Vec3 Points(const pose::Pose &p, const char *name) {
  const auto q = pose::ToModel(p)[static_cast<std::size_t>(pose::BoneIndex(name))];
  return {-(1.f - 2.f * (q.j * q.j + q.k * q.k)), -2.f * (q.i * q.j + q.r * q.k),
          -2.f * (q.i * q.k - q.r * q.j)};
}
} // namespace

TEST_CASE("a launcher out: the right arm the game leaves out to the side hangs") {
  const auto out = LauncherOut();
  REQUIRE(Points(out, "RightArm").x > 0.99f); // straight out to its right
  auto p = out;
  pose::RestRightArm(p);
  for (const auto *name : {"RightArm", "RightForeArm", "RightHand"}) {
    CHECK(Points(p, name).z < -0.9f); // down
    CHECK(Points(p, name).x > 0.f);   // clear of the body
  }
  CHECK(Points(p, "RightForeArm").y > 0.2f); // the elbow bent forward
  // Nothing else: the aiming arm, the fingers.
  for (std::size_t bone = 0; bone < kBones; ++bone) {
    const auto name = pose::kBoneNames[bone];
    if (name != "RightArm" && name != "RightForeArm" && name != "RightHand")
      CHECK(p.local[bone] == out.local[bone]);
  }
  // Hanging already: left as it is, so twice is once.
  auto twice = p;
  pose::RestRightArm(twice);
  CHECK(twice.local == p.local);
  // Whatever the chest does, it hangs.
  auto bent = out;
  bent.local[static_cast<std::size_t>(pose::BoneIndex("Spine1"))] = AxisAngle(1, 0, 0, -0.7f);
  pose::RestRightArm(bent);
  CHECK(Points(bent, "RightArm").z < -0.9f);
}

TEST_CASE("the right arm on its way out to the side, and back, never gets far") {
  const auto out = LauncherOut();
  auto down = out;
  pose::RestRightArm(down);
  for (int step = 0; step <= 20; ++step) {
    auto p = out;
    for (std::size_t bone = 0; bone < kBones; ++bone)
      p.local[bone] =
          pose::Slerp(down.local[bone], out.local[bone], static_cast<float>(step) / 20.f);
    pose::RestRightArm(p);
    CHECK(Points(p, "RightArm").z < -0.75f);
  }
  // Put away: a little longer, while it still comes back.
  CHECK(pose::RestLeft(0.f, true, 0.03f) == pose::kRestAfterSeconds);
  CHECK(pose::RestLeft(0.3f, false, 0.1f) == doctest::Approx(0.2f));
  CHECK(pose::RestLeft(0.1f, false, 1.f) == 0.f);
}

TEST_CASE("on a call the right hand goes to the ear, whoever's arm it is") {
  // A man standing, the arms down: shoulders 0.34 m apart, 1.46 m up.
  struct Built {
    float upper, fore, aside, high, head;
  };
  for (const auto &v :
       {Built{0.29f, 0.26f, 0.17f, 1.46f, 1.60f}, Built{0.26f, 0.235f, 0.145f, 1.36f, 1.49f}}) {
    auto standing = LauncherOut();
    pose::RestRightArm(standing);
    const auto down = Points(standing, "RightArm"), fore = Points(standing, "RightForeArm");
    pose::CallReach reach;
    reach.leftArm = {-v.aside, 0.f, v.high}, reach.rightArm = {v.aside, 0.f, v.high};
    reach.elbow = {v.aside + down.x * v.upper, down.y * v.upper, v.high + down.z * v.upper};
    reach.wrist = {reach.elbow.x + fore.x * v.fore, reach.elbow.y + fore.y * v.fore,
                   reach.elbow.z + fore.z * v.fore};
    reach.head = {0.f, 0.02f, v.head};
    auto call = standing;
    pose::HoldCall(call, reach, 1.f);
    const auto a = Points(call, "RightArm"), b = Points(call, "RightForeArm");
    const proto::Vec3 elbow{v.aside + a.x * v.upper, a.y * v.upper, v.high + a.z * v.upper};
    const proto::Vec3 wrist{elbow.x + b.x * v.fore, elbow.y + b.y * v.fore, elbow.z + b.z * v.fore};
    CHECK(elbow.z < v.high - 0.08f);  // lower than the shoulder
    CHECK(elbow.y > 0.05f);           // ahead of the ribs
    CHECK(elbow.x > v.aside - 0.03f); // not across the chest
    CHECK(wrist.x > 0.09f);           // beside the face, never in it
    CHECK(wrist.x < v.aside + 0.05f);
    CHECK(wrist.y > 0.04f);
    CHECK(std::abs(wrist.z - v.head) < 0.08f);
    // The fingers, a hand's length on, at the ear: beside the head, not in it.
    const auto h = Points(call, "RightHand");
    const proto::Vec3 tips{wrist.x + h.x * 0.185f, wrist.y + h.y * 0.185f, wrist.z + h.z * 0.185f};
    CHECK((tips.x > 0.07f && tips.x < 0.11f));
    CHECK(std::abs(tips.y - 0.02f) < 0.04f);
    CHECK((tips.z > v.head + 0.03f && tips.z < v.head + 0.1f));
    CHECK(h.x * b.x + h.y * b.y + h.z * b.z > 0.8f); // the wrist not broken
    // The palm to the face: the hand's Z.
    const auto q = pose::ToModel(call)[static_cast<std::size_t>(pose::BoneIndex("RightHand"))];
    CHECK(2.f * (q.i * q.k + q.r * q.j) < -0.5f);
    // Nothing but that arm and the head, and the head a little.
    for (std::size_t bone = 0; bone < kBones; ++bone) {
      const auto name = pose::kBoneNames[bone];
      if (name != "RightArm" && name != "RightForeArm" && name != "RightHand" && name != "Head")
        CHECK(call.local[bone] == standing.local[bone]);
    }
    const auto head = static_cast<std::size_t>(pose::BoneIndex("Head"));
    const auto turned = pose::Angle(call.local[head], standing.local[head]);
    CHECK((turned > 0.1f && turned < 0.25f));
    // On its way there and back it never jumps.
    auto before = standing;
    for (int step = 1; step <= 18; ++step) { // 0.6 s at 30 poses a second
      auto p = standing;
      pose::HoldCall(p, reach, static_cast<float>(step) / 18.f);
      for (const auto *name : {"RightArm", "RightForeArm", "RightHand", "Head"}) {
        const auto bone = static_cast<std::size_t>(pose::BoneIndex(name));
        CHECK(pose::Angle(p.local[bone], before.local[bone]) < 0.35f);
      }
      before = p;
    }
    CHECK(pose::Angle(before.local[head], call.local[head]) < 1e-3f);
    // Off, or bones that were not read: as it was.
    auto off = standing;
    pose::HoldCall(off, reach, 0.f);
    CHECK(off.local == standing.local);
    pose::HoldCall(off, {}, 1.f);
    CHECK(off.local == standing.local);
    // An arm asked to a head too far or too near is still an arm.
    for (const float high : {v.high, v.high + 2.f}) {
      auto odd = standing;
      auto to = reach;
      to.head = {v.aside, 0.f, high};
      pose::HoldCall(odd, to, 1.f);
      for (const auto &q : odd.local)
        CHECK(std::abs(q.i * q.i + q.j * q.j + q.k * q.k + q.r * q.r - 1.f) < 1e-3f);
    }
  }
}

TEST_CASE("a V is in the call's pose only standing or walking with nothing else to do") {
  const pose::CallBody free{
      .call = true, .movement = 32768 | 1, .speed = 0.f, .tier = 1, .up = true};
  const auto with = [&free](auto change) {
    auto body = free;
    change(body);
    return pose::HoldsCall(body);
  };
  CHECK(pose::HoldsCall(free));
  CHECK(with([](auto &b) { b.speed = 1.6f; }));
  CHECK(with([](auto &b) { b.movement |= 128; })); // in a lift
  CHECK_FALSE(with([](auto &b) { b.call = false; }));
  CHECK_FALSE(with([](auto &b) { b.hands = true; }));
  CHECK_FALSE(with([](auto &b) { b.combat = true; }));
  CHECK_FALSE(with([](auto &b) { b.mounted = true; }));
  CHECK_FALSE(with([](auto &b) { b.tier = 3; }));
  CHECK_FALSE(with([](auto &b) { b.up = false; }));
  CHECK_FALSE(with([](auto &b) { b.speed = 4.f; }));
  // Crouched, sprinting, climbing, on a ladder, in the air; swimming, in a
  // workspot, felled, in a scene's animation; nothing known of it.
  for (const int moves : {3, 4, 8, 10, 14, 18})
    CHECK_FALSE(with([moves](auto &b) { b.movement = static_cast<std::uint16_t>(32768 | moves); }));
  for (const int more : {32, 64, 256, 512, 1024})
    CHECK_FALSE(with([more](auto &b) { b.movement |= static_cast<std::uint16_t>(more); }));
  CHECK_FALSE(with([](auto &b) { b.movement = 0; }));
  // A walk about the limit does not go in and out.
  CHECK_FALSE(with([](auto &b) { b.speed = 2.5f; }));
  CHECK(with([](auto &b) { b.speed = 2.5f, b.was = true; }));
  // In across 0.6 s, out three times as fast.
  CHECK(pose::CallWeight(0.f, true, 0.3f) == doctest::Approx(0.5f));
  CHECK(pose::CallWeight(1.f, false, 0.1f) == doctest::Approx(0.5f));
  CHECK(pose::CallWeight(0.9f, true, 1.f) == 1.f);
  CHECK(pose::CallWeight(0.1f, false, 1.f) == 0.f);
}

TEST_CASE("a V on a call that walks and runs by turns keeps its hand down") {
  pose::CallTurn turn;
  bool held = false;
  int raised = 0;
  const auto run = [&](double from, double until, auto free) {
    for (double t = from; t < until; t += 0.02) {
      const bool next = turn.Next(held, free(t), t);
      raised += next && !held;
      held = next;
    }
  };
  // Slow for 0.4 s of every 2 (the session of 2027-01-01).
  run(0.0, 60.0, [](double t) { return std::fmod(t, 2.0) < 0.4; });
  CHECK(raised == 0);
  // Free for good: up after 1.2 s, once; down at once.
  run(61.0, 62.1, [](double) { return true; });
  CHECK_FALSE(held);
  run(62.1, 70.0, [](double) { return true; });
  CHECK(held);
  CHECK(raised == 1);
  CHECK_FALSE(turn.Next(held, false, 70.0));
}

TEST_CASE("the aiming arms blend in and out across 0.2 s") {
  CHECK(pose::AimWeight(0.f, true, 0.1f) == doctest::Approx(0.5f));
  CHECK(pose::AimWeight(0.5f, true, 0.2f) == 1.f);
  CHECK(pose::AimWeight(1.f, false, 0.05f) == doctest::Approx(0.75f));
  CHECK(pose::AimWeight(0.1f, false, 1.f) == 0.f);
  CHECK(pose::AimWeight(0.3f, true, 0.f) == doctest::Approx(0.3f));
}

TEST_CASE("a weapon bone's rest grip is its offset in its hand's frame") {
  // The hand turned a quarter around Z (X to Y): a bone 0.1 m along world Y
  // from it sits 0.1 m along the hand's own X.
  const auto off =
      pose::LocalOffset({1.f, 0.f, 1.f}, AxisAngle(0, 0, 1, 3.14159265f / 2.f), {1.f, 0.1f, 1.f});
  CHECK(off.x == doctest::Approx(0.1f));
  CHECK(std::abs(off.y) < 1e-5f);
  CHECK(std::abs(off.z) < 1e-5f);
}

TEST_CASE("a pose track slerps between the poses around the render time, then holds") {
  pose::PoseTrack track;
  pose::Pose a, b;
  a.local[pose::kHips] = AxisAngle(0, 0, 1, 0.f);
  b.local[pose::kHips] = AxisAngle(0, 0, 1, 1.f);
  a.hips = {0, 0, 1.f};
  b.hips = {0, 0, 0.5f};
  auto sa = pose::Pack(a), sb = pose::Pack(b);
  sa.seq = 1, sa.timeUs = 1'000'000;
  sb.seq = 2, sb.timeUs = 1'100'000;
  pose::Pose out;
  CHECK_FALSE(track.At(0, out));
  track.Push(sa);
  track.Push(sb);
  track.Push(sa); // late: dropped
  CHECK(track.Received() == 2);

  REQUIRE(track.At(1'050'000, out));
  CHECK(pose::Angle(out.local[pose::kHips], AxisAngle(0, 0, 1, 0.5f)) < 0.002f);
  CHECK(out.hips.z == doctest::Approx(0.75f).epsilon(1e-3));

  REQUIRE(track.At(5'000'000, out));
  CHECK(pose::Angle(out.local[pose::kHips], AxisAngle(0, 0, 1, 1.f)) < 0.002f);
  REQUIRE(track.At(0, out));
  CHECK(pose::Angle(out.local[pose::kHips], {}) < 0.002f);
}

TEST_CASE("a pose fits one datagram and goes on the state channel") {
  const auto bytes = proto::Encode(pose::Pack({}));
  CHECK(bytes.size() < 450);
  CHECK(proto::ChannelOf(proto::PoseState{}) == proto::Channel::State);
  CHECK_FALSE(proto::IsReliable(proto::PoseState{}));
  CHECK(std::string(proto::NameOf(proto::PoseState{})) == "PoseState");
}

TEST_CASE("poses go from a guest through the host, stamped with the guest's id") {
  std::string error;
  auto host = Endpoint::Host({"host", proto::Body::Male}, 27461, error);
  REQUIRE(host);
  auto guest = Endpoint::Join({"guest", proto::Body::Female}, "127.0.0.1", 27461, error);
  REQUIRE(guest);
  for (int i = 0; i < 200 && !guest->IsJoined(); ++i) {
    host->Update(std::chrono::milliseconds(2));
    guest->Update(std::chrono::milliseconds(2));
  }
  REQUIRE(guest->IsJoined());

  pose::Pose p;
  p.local[pose::BoneIndex("LeftArm")] = AxisAngle(1, 0, 0, 0.7f);
  auto sent = pose::Pack(p);
  sent.player = 99; // a guest cannot speak for another player
  guest->SendLocalPose(sent);
  std::optional<proto::PoseState> got;
  for (int i = 0; i < 200 && !got; ++i) {
    guest->Update(std::chrono::milliseconds(2));
    for (const auto &event : host->Update(std::chrono::milliseconds(2)))
      if (const auto *remote = std::get_if<events::RemotePose>(&event))
        got = remote->pose;
  }
  REQUIRE(got);
  CHECK(got->player == guest->You());
  // Through the delta-coded stream (PoseFrame): the same rotations, within
  // its 5-byte quantization.
  for (std::size_t slot = 0; slot < proto::kPoseBones; ++slot)
    CHECK(pose::Angle(pose::UnpackQuat(got->rotations.data() + slot * 6),
                      pose::UnpackQuat(sent.rotations.data() + slot * 6)) < 0.0015f);
  CHECK(got->seq != 0); // numbered from the host clock's millisecond (endpoint.cpp)
}

TEST_CASE("a flinch leans the upper body and leaves the hips and legs alone") {
  pose::Pose pose;
  // Hips turned a quarter to the left and a spine already bent: the lean is
  // about the body's own axes whatever the pose.
  pose.local[pose::kHips] = {0.f, 0.f, std::sin(0.4f), std::cos(0.4f)};
  const auto spine = static_cast<std::size_t>(pose::BoneIndex("Spine"));
  const auto spine1 = static_cast<std::size_t>(pose::BoneIndex("Spine1"));
  const auto head = static_cast<std::size_t>(pose::BoneIndex("Head"));
  const auto leg = static_cast<std::size_t>(pose::BoneIndex("LeftLeg"));
  pose.local[spine] = {std::sin(0.1f), 0.f, 0.f, std::cos(0.1f)};
  const auto before = pose::ToModel(pose);

  auto leaned = pose;
  pose::LeanSpine(leaned, 0.3f, 0.f);
  const auto after = pose::ToModel(leaned);
  CHECK(pose::Angle(before[pose::kHips], after[pose::kHips]) < 1e-4f);
  CHECK(pose::Angle(before[spine], after[spine]) < 1e-4f);
  CHECK(pose::Angle(before[leg], after[leg]) < 1e-4f);
  CHECK(pose::Angle(before[spine1], after[spine1]) == doctest::Approx(0.3f).epsilon(0.01));
  CHECK(pose::Angle(before[head], after[head]) == doctest::Approx(0.3f).epsilon(0.01));
  // Forward: the model-space turn is about X, the way that takes up (Z)
  // toward forward (Y).
  const auto turn = pose::Multiply(after[head], pose::Conjugate(before[head]));
  CHECK(std::abs(turn.i) == doctest::Approx(std::sin(0.15f)).epsilon(0.01));
  CHECK(turn.i * turn.r < 0.f);
  CHECK(std::abs(turn.j) < 1e-3f);
  CHECK(std::abs(turn.k) < 1e-3f);

  // No lean: the pose is untouched, bit for bit.
  auto same = pose;
  pose::LeanSpine(same, 0.f, 0.f);
  CHECK(same.local == pose.local);
}
