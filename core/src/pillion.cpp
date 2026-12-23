#include "tandem/pillion.hpp"

#include <algorithm>
#include <cmath>
#include <string>

namespace tandem::pillion {
Offer OfferFor(const Asked &asked) {
  if (!asked.inSession || !asked.bike || !asked.driverSeat || !asked.partnerRides)
    return Offer::Game;
  if (!asked.hasBack || !asked.backFree || !(asked.speed < kBoardSpeed))
    return Offer::None;
  return Offer::Back;
}

bool MayTakeInstead(bool bike, bool driverSeat, bool askedDriverSeat) {
  return !bike || !driverSeat || askedDriverSeat;
}

std::optional<proto::Vec3> SeatOffset(std::string_view seatingTemplate) {
  if (seatingTemplate == "sportbike1_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.08f};
  if (seatingTemplate == "sportbike2_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.05f};
  if (seatingTemplate == "sportbike3_vehicle")
    return proto::Vec3{0.f, -0.40f, 0.05f};
  return std::nullopt;
}

bool FallsWith(proto::ExitKind rider, float speed) {
  switch (rider) {
  case proto::ExitKind::Thrown:
  case proto::ExitKind::Knocked:
  case proto::ExitKind::Exploded:
    return true;
  case proto::ExitKind::Bail:
  case proto::ExitKind::Dead:
    return speed >= kFallSpeed;
  case proto::ExitKind::Normal:
    break;
  }
  return false;
}

proto::Vec3 Throw(const proto::Vec3 &v) {
  const float speed = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
  if (!std::isfinite(speed))
    return {0.f, 0.f, kThrowUp};
  const float s = speed > kThrowMost ? kThrowMost / speed : 1.f;
  return {v.x * s, v.y * s, v.z * s + kThrowUp};
}

// ---- the pose behind the rider ----

namespace {
using proto::Quat;
using proto::Vec3;

Vec3 operator+(const Vec3 &a, const Vec3 &b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
Vec3 operator-(const Vec3 &a, const Vec3 &b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
Vec3 operator*(const Vec3 &a, float s) { return {a.x * s, a.y * s, a.z * s}; }
float Dot(const Vec3 &a, const Vec3 &b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
Vec3 Cross(const Vec3 &a, const Vec3 &b) {
  return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
float Length(const Vec3 &a) { return std::sqrt(Dot(a, a)); }
Vec3 Unit(const Vec3 &a, const Vec3 &otherwise) {
  const float l = Length(a);
  return l > 1e-5f ? a * (1.f / l) : otherwise;
}
// `a` with its part along the unit `n` taken off.
Vec3 Across(const Vec3 &a, const Vec3 &n) { return a - n * Dot(a, n); }

Vec3 Turn(const Quat &q, const Vec3 &v) {
  const Vec3 u{q.i, q.j, q.k};
  const Vec3 t = Cross(u, v) * 2.f;
  return v + t * q.r + Cross(u, t);
}

// The shortest turn that takes the direction `a` to `b`.
Quat Between(const Vec3 &a, const Vec3 &b) {
  const Vec3 from = Unit(a, {0.f, 1.f, 0.f}), to = Unit(b, {0.f, 1.f, 0.f});
  const float d = Dot(from, to);
  if (d < -0.9999f) {
    const Vec3 side = std::abs(from.x) < 0.9f ? Vec3{1.f, 0.f, 0.f} : Vec3{0.f, 1.f, 0.f};
    const Vec3 axis = Unit(Cross(from, side), {0.f, 0.f, 1.f});
    return {axis.x, axis.y, axis.z, 0.f};
  }
  const Vec3 c = Cross(from, to);
  return pose::Normalized({c.x, c.y, c.z, 1.f + d});
}

Quat About(const Vec3 &axis, float angle) {
  const float s = std::sin(angle / 2.f);
  return {axis.x * s, axis.y * s, axis.z * s, std::cos(angle / 2.f)};
}

// The turn that takes the frame of `x` and `y` (unit, square) to that of
// `toX` and `toY`.
Quat FrameTo(const Vec3 &x, const Vec3 &y, const Vec3 &toX, const Vec3 &toY) {
  const Quat first = Between(x, toX);
  const Vec3 turned = Turn(first, y);
  const float angle = std::atan2(Dot(Cross(turned, toY), toX), Dot(turned, toY));
  return pose::Multiply(About(toX, angle), first);
}

std::size_t Bone(std::string_view name) { return static_cast<std::size_t>(pose::BoneIndex(name)); }

struct Limb {
  std::size_t upper, lower, end;
};
struct Hand {
  std::size_t thumb, index, middle, pinky;
  std::array<std::size_t, 12> fingers; // four fingers' joints, parents first
};
struct Side {
  float out; // -1 the left, +1 the right
  Limb arm, leg;
  Hand hand;
};
const std::array<Side, 2> &Sides() {
  static const auto sides = [] {
    std::array<Side, 2> both{};
    for (int i = 0; i < 2; ++i) {
      const std::string name = i == 0 ? "Left" : "Right";
      auto &side = both[static_cast<std::size_t>(i)];
      side.out = i == 0 ? -1.f : 1.f;
      side.arm = {Bone(name + "Arm"), Bone(name + "ForeArm"), Bone(name + "Hand")};
      side.leg = {Bone(name + "UpLeg"), Bone(name + "Leg"), Bone(name + "Foot")};
      side.hand.thumb = Bone(name + "HandThumb1");
      side.hand.index = Bone(name + "HandIndex1");
      side.hand.middle = Bone(name + "HandMiddle1");
      side.hand.pinky = Bone(name + "HandPinky1");
      side.hand.fingers = {
          Bone(name + "HandIndex1"),  Bone(name + "HandMiddle1"), Bone(name + "HandRing1"),
          Bone(name + "HandPinky1"),  Bone(name + "HandIndex2"),  Bone(name + "HandMiddle2"),
          Bone(name + "HandRing2"),   Bone(name + "HandPinky2"),  Bone(name + "HandIndex3"),
          Bone(name + "HandMiddle3"), Bone(name + "HandRing3"),   Bone(name + "HandPinky3")};
    }
    return both;
  }();
  return sides;
}

// A posed body in model space.
struct Model {
  std::array<Quat, pose::kBones> turn{};
  std::array<Vec3, pose::kBones> at{};
};
Model Stand(const pose::Pose &pose, const Body &body) {
  Model m;
  m.turn = pose::ToModel(pose);
  for (std::size_t bone = 0; bone < pose::kBones; ++bone) {
    const int parent = pose::kParents[bone];
    if (parent < 0) {
      m.at[bone] = {};
      continue;
    }
    const auto up = static_cast<std::size_t>(parent);
    const Vec3 off =
        bone == static_cast<std::size_t>(pose::kHips) ? pose.hips * body.hips : body.offset[bone];
    m.at[bone] = m.at[up] + Turn(m.turn[up], off);
  }
  return m;
}

// The limb bent so that its end is at `to`, its joint toward `bend`: the
// turns of its two bones, its end's own direction kept.
void Reach(Model &m, const Limb &limb, const Vec3 &to, const Vec3 &bend) {
  const Vec3 root = m.at[limb.upper];
  const Vec3 upper = m.at[limb.lower] - root, lower = m.at[limb.end] - m.at[limb.lower];
  const float a = Length(upper), b = Length(lower);
  const Vec3 along = Unit(to - root, {0.f, 1.f, 0.f});
  // Never quite straight: a straight limb has no bend and snaps.
  const float far = std::clamp(Length(to - root), std::abs(a - b) + 0.01f, (a + b) * 0.985f);
  const float ahead = (a * a - b * b + far * far) / (2.f * far);
  const float aside = std::sqrt(std::max(0.f, a * a - ahead * ahead));
  const Vec3 out = Unit(Across(bend, along), {0.f, 0.f, -1.f});
  const Vec3 joint = root + along * ahead + out * aside;
  const Vec3 end = root + along * far;
  m.turn[limb.upper] =
      pose::Normalized(pose::Multiply(Between(upper, joint - root), m.turn[limb.upper]));
  m.turn[limb.lower] =
      pose::Normalized(pose::Multiply(Between(lower, end - joint), m.turn[limb.lower]));
  m.at[limb.lower] = joint;
  m.at[limb.end] = end;
}

// Where the hands hold the rider: from its hips, to the side, forward and
// up; the wrist, the hand lying forward from it along the waist.
constexpr Vec3 kEmptySeat{0.10f, 0.02f, -0.02f};
constexpr float kWaistSide = 0.17f, kWaistForward = -0.05f, kWaistUp = 0.12f;
// The knees swung out about the line from hip to foot: past the rider's hips.
constexpr float kKneesOut = 0.45f;
// Each joint of the fingers bent a little round the waist.
constexpr float kFingerBend = 0.35f;

void Set(pose::Pose &out, const Model &m, std::size_t bone) {
  const auto up = static_cast<std::size_t>(pose::kParents[bone]);
  out.local[bone] = pose::Normalized(pose::Multiply(pose::Conjugate(m.turn[up]), m.turn[bone]));
}

// The hand laid along the rider's side, its palm to the waist, its fingers
// bent round it. The hand's own axes are its rig's: toward the middle
// finger, and square to that and to its row of knuckles.
void LayHand(pose::Pose &out, Model &m, const Side &side, const Body &body, float alone) {
  const auto hand = side.arm.end;
  const auto knuckle = [&](std::size_t finger) {
    // The first joint hangs from an in-hand bone: its place in the hand's frame.
    const auto in = static_cast<std::size_t>(pose::kParents[finger]);
    return body.offset[in] + Turn(body.rest[in], body.offset[finger]);
  };
  const Vec3 finger = Unit(knuckle(side.hand.middle), {1.f, 0.f, 0.f});
  const Vec3 row =
      Unit(Across(knuckle(side.hand.index) - knuckle(side.hand.pinky), finger), {0.f, 1.f, 0.f});
  // The fingers forward along the waist, slightly round it and down; the
  // thumb's side of the knuckles up: the palm then faces the rider.
  // On an empty seat: palms down, so the knuckles' row to the middle.
  const Vec3 forward = Unit({-side.out * 0.30f, 0.93f, -0.18f - 0.12f * alone}, {0.f, 1.f, 0.f});
  const Vec3 thumb{-side.out * alone, 0.f, 1.f - alone};
  const Vec3 up = Unit(Across(thumb, forward), {0.f, 0.f, 1.f});
  m.turn[hand] = pose::Normalized(FrameTo(finger, row, forward, up));
  Set(out, m, hand);
  // The fingers bend about the row of knuckles, toward the rider.
  const Vec3 inward{-side.out * (1.f - alone), 0.f, -alone};
  const float way = Dot(Cross(up, forward), inward) > 0.f ? 1.f : -1.f;
  std::array<float, pose::kBones> bent{};
  for (const auto joint : side.hand.fingers) {
    const auto parent = static_cast<std::size_t>(pose::kParents[joint]);
    if (parent != hand && bent[parent] == 0.f) { // an in-hand bone: at rest
      m.turn[parent] = pose::Multiply(m.turn[hand], body.rest[parent]);
      out.local[parent] = body.rest[parent];
    }
    bent[joint] = bent[parent] + kFingerBend;
    // At rest under its parent as that parent is without its bend, then the
    // whole bend about the one axis.
    const Quat straight = pose::Multiply(
        pose::Multiply(About(up, -way * bent[parent]), m.turn[parent]), body.rest[joint]);
    m.turn[joint] = pose::Normalized(pose::Multiply(About(up, way * bent[joint]), straight));
    Set(out, m, joint);
  }
}
} // namespace

std::array<proto::Vec3, pose::kBones> Places(const pose::Pose &pose, const Body &body) {
  return Stand(pose, body).at;
}

void SitBehind(pose::Pose &pose, const Body &body, const proto::Vec3 &seat, float weight,
               float alone) {
  if (!(weight > 0.f))
    return;
  const float t = std::min(weight, 1.f);
  pose::Pose out = pose;
  Model m = Stand(pose, body);
  const Vec3 rider = m.at[pose::kHips] - seat;
  for (const auto &side : Sides()) {
    // The leg: the foot stays where the clip puts it, the knee swings out.
    const Vec3 hip = m.at[side.leg.upper], foot = m.at[side.leg.end];
    const Vec3 line = Unit(foot - hip, {0.f, 0.f, -1.f});
    const Vec3 knee = Unit(Across(m.at[side.leg.lower] - hip, line), {0.f, 1.f, 0.f});
    const Vec3 outward = Unit(Across({side.out, 0.f, 0.f}, line), {side.out, 0.f, 0.f});
    const Vec3 ahead = Unit(Across(knee, outward), Unit(Cross(outward, line), {0.f, 1.f, 0.f}));
    // (an angle, not a turn from where it is: a pose sat behind twice, by its
    // own game and by the one that draws it, is the same)
    const float now = std::atan2(Dot(knee, outward), Dot(knee, ahead));
    const float swung = std::max(now, kKneesOut);
    Reach(m, side.leg, foot, ahead * std::cos(swung) + outward * std::sin(swung));
    for (const auto bone : {side.leg.upper, side.leg.lower, side.leg.end})
      Set(out, m, bone);
    // The arm.
    const float off = std::clamp(alone, 0.f, 1.f);
    const Vec3 waist{side.out * kWaistSide, kWaistForward, kWaistUp};
    const Vec3 empty{side.out * kEmptySeat.x, kEmptySeat.y, kEmptySeat.z};
    Reach(m, side.arm, rider + waist * (1.f - off) + empty * off,
          {side.out * 0.75f, -0.35f, -0.55f});
    for (const auto bone : {side.arm.upper, side.arm.lower})
      Set(out, m, bone);
    LayHand(out, m, side, body, off);
  }
  if (t >= 1.f) {
    pose = out;
    return;
  }
  for (std::size_t bone = 0; bone < pose::kBones; ++bone)
    pose.local[bone] = pose::Slerp(pose.local[bone], out.local[bone], t);
}

bool Holds(bool sitsBehind, bool gettingOff, float left) {
  return sitsBehind && !gettingOff && left < kHoldBefore;
}

float SettleWeight(float weight, bool seated, float seconds) {
  const float step = seconds > 0.f ? seconds / kSettleSeconds : 0.f;
  return std::clamp(weight + (seated ? step : -step), 0.f, 1.f);
}
} // namespace tandem::pillion
