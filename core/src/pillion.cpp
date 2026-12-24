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

// Read off each bike's own mesh (research vehicles.md §13.469): the top of
// its pad or tail behind the rider, against the rider's own seat.
std::optional<proto::Vec3> SeatOffset(std::string_view seatingTemplate) {
  if (seatingTemplate == "sportbike1_vehicle") // Kusanagi: up on its tail
    return proto::Vec3{0.f, -0.40f, 0.25f};
  if (seatingTemplate == "sportbike2_vehicle") // Arch: a flat pad, short
    return proto::Vec3{0.f, -0.34f, 0.04f};
  if (seatingTemplate == "sportbike3_vehicle") // Apollo: a step up
    return proto::Vec3{0.f, -0.40f, 0.12f};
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
  std::size_t toes;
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
      side.toes = Bone(name + "ToeBase");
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

// Where the two feet go, and where each one's toes point. The rider puts a
// foot down when the bike goes slowly; the one behind keeps both up: the
// lower foot goes where the other one is, on its own side.
struct Feet {
  std::array<Vec3, 2> at{}, toes{};
};
constexpr float kFootDown = 0.05f, kFootWell = 0.15f; // m lower: begins, whole
Feet BothUp(const Model &m) {
  Feet feet;
  const auto &sides = Sides();
  for (std::size_t i = 0; i < 2; ++i) {
    feet.at[i] = m.at[sides[i].leg.end];
    feet.toes[i] = Unit(m.at[sides[i].toes] - feet.at[i], {0.f, 1.f, 0.f});
  }
  const std::size_t low = feet.at[0].z < feet.at[1].z ? 0 : 1, high = 1 - low;
  const float t = std::clamp(
      (feet.at[high].z - feet.at[low].z - kFootDown) / (kFootWell - kFootDown), 0.f, 1.f);
  const float middle = m.at[pose::kHips].x;
  const Vec3 up{2.f * middle - feet.at[high].x, feet.at[high].y, feet.at[high].z};
  const Vec3 toes{-feet.toes[high].x, feet.toes[high].y, feet.toes[high].z};
  feet.at[low] = feet.at[low] * (1.f - t) + up * t;
  feet.toes[low] = Unit(feet.toes[low] * (1.f - t) + toes * t, toes);
  return feet;
}

constexpr float kStraight = 0.985f; // of a limb's length, as far as it reaches

// The limb bent so that its end is at `to`, its joint toward `bend`: the
// turns of its two bones, its end's own direction kept.
void Reach(Model &m, const Limb &limb, const Vec3 &to, const Vec3 &bend) {
  const Vec3 root = m.at[limb.upper];
  const Vec3 upper = m.at[limb.lower] - root, lower = m.at[limb.end] - m.at[limb.lower];
  const float a = Length(upper), b = Length(lower);
  const Vec3 along = Unit(to - root, {0.f, 1.f, 0.f});
  // Never quite straight: a straight limb has no bend and snaps.
  const float far = std::clamp(Length(to - root), std::abs(a - b) + 0.01f, (a + b) * kStraight);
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

// Where the hands hold the rider: this far up its trunk from its hips (more
// for a body that sits higher), beside it and behind its middle; the wrist,
// the hand lying forward from it. The rider leans 9 to 34 degrees in its
// clips: forward by this for each metre up (not the body's own lean: that
// one is straightened below, and bends as V looks about).
constexpr float kHigherHold = 0.5f, kRiderLeans = 0.45f;
// How the one behind sits: its own posture, not the clip's. The game holds a
// passenger's body on the last frame of the rider's getting on (its sitting
// and riding clips are the driver's alone), bent over the handlebars with its
// hips 0.10 m under the seat to 0.02 m over it. So its hips are where a
// sitting body's are, this high over the seat and this far ahead of it (the
// rider's own clips: 0.03 to 0.14 m over theirs, 0.13 m behind to 0.08 m
// ahead), its trunk as its rig stands, leaning ahead by this much.
constexpr float kSitUp = 0.10f, kSitAhead = -0.03f;       // m
constexpr float kSitLean = 0.20f;                         // rad, 11.5 degrees
constexpr float kRestLean = 0.20f;                        // more, on its own thighs
constexpr float kFootBehind = -0.02f, kPegsUnder = 0.22f; // m, from its seat; the rider's
constexpr float kToesDown = 0.42f;                        // sine: 25 degrees
// With nobody ahead: on its own thighs, this far down them, the wrist this
// high over the bone (the empty seat ahead is out of an arm's reach).
constexpr float kThighAlong = 0.20f, kThighUp = 0.09f;
constexpr float kWaistSide = 0.17f, kWaistForward = -0.09f, kWaistUp = 0.12f;
// The knees swung out about the line from hip to foot: past the rider's hips.
constexpr float kKneesOut = 0.30f, kKneesMost = 0.40f; // rad
// Each joint of the fingers bent a little round the waist.
constexpr float kFingerBend = 0.35f;

void Set(pose::Pose &out, const Model &m, std::size_t bone);

// The trunk turned to the right by `angle` about its own line, from the hips
// up to the shoulders, a share a bone, the neck left where it was: `m`, the
// body as it sits, keeps that neck's place and turn. Of `m`, the bones of the
// trunk are turned.
void TurnTrunk(pose::Pose &out, Model &m, const Body &body, float angle) {
  static const std::array spine{Bone("Spine"), Bone("Spine1"), Bone("Spine2"), Bone("Spine3")};
  static const std::size_t neck = Bone("Neck");
  if (angle == 0.f)
    return;
  const Vec3 root = m.at[spine[0]], top = m.at[neck];
  const Vec3 line = Unit(top - root, {0.f, 0.f, 1.f});
  for (std::size_t i = 0; i < spine.size(); ++i) {
    const float share = static_cast<float>(i + 1) / static_cast<float>(spine.size());
    m.turn[spine[i]] = pose::Multiply(About(line, -angle * share), m.turn[spine[i]]);
    Set(out, m, spine[i]);
  }
  // A spine is no straight rod: turned, its top is a hair aside.
  const Quat back = Between(Stand(out, body).at[neck] - root, top - root);
  for (const auto bone : spine)
    m.turn[bone] = pose::Normalized(pose::Multiply(back, m.turn[bone]));
  Set(out, m, spine[0]);
}

// The hips and the trunk sat up, the shoulders as the rig stands; the legs'
// directions kept, and how far the head looks aside, not up or down: that
// clip looks 24 to 38 degrees down at the handlebars (the neck takes half).
// Places, not turns from where they are: done twice, it is the same.
// Where its arms hang from with its trunk straight ahead: the left, the right.
std::array<Vec3, 2> SitUp(pose::Pose &out, const Body &body, float alone,
                          std::optional<float> looks) {
  static const std::size_t neck = Bone("Neck"), head = Bone("Head");
  static const std::array trunk{Bone("Spine"),  Bone("Spine1"),       Bone("Spine2"),
                                Bone("Spine3"), Bone("LeftShoulder"), Bone("RightShoulder"),
                                Bone("Neck"),   Bone("Neck1")};
  const auto hips = static_cast<std::size_t>(pose::kHips);
  const Model before = Stand(out, body);
  pose::Pose standing = out;
  standing.local = body.rest;
  const Model rest = Stand(standing, body);
  Model m = before;
  m.turn[hips] = pose::Normalized(
      pose::Multiply(About({1.f, 0.f, 0.f}, -kSitLean - kRestLean * alone), rest.turn[hips]));
  Set(out, m, hips);
  out.hips = Vec3{0.f, kSitAhead, kSitUp} * (1.f / body.hips);
  for (const auto bone : trunk)
    out.local[bone] = body.rest[bone];
  m = Stand(out, body);
  for (const auto &side : Sides()) {
    m.turn[side.leg.upper] = before.turn[side.leg.upper];
    Set(out, m, side.leg.upper);
  }
  const Vec3 look =
      Turn(pose::Multiply(before.turn[head], pose::Conjugate(rest.turn[head])), {0.f, 1.f, 0.f});
  const float aside =
      std::clamp(looks.value_or(std::atan2(look.x, look.y)), -kLookAside, kLookAside);
  const std::array ahead{m.at[Sides()[0].arm.upper], m.at[Sides()[1].arm.upper]};
  TurnTrunk(out, m, body, TrunkTurn(aside));
  // (about its own line, so that the head, and our V's eyes with it, stay
  // where they are)
  const Vec3 line = Unit(m.at[head] - m.at[neck], {0.f, 0.f, 1.f});
  m.turn[neck] = pose::Normalized(pose::Multiply(About(line, -aside / 2.f), m.turn[neck]));
  Set(out, m, neck);
  m = Stand(out, body);
  m.turn[head] = pose::Normalized(pose::Multiply(About({0.f, 0.f, 1.f}, -aside), rest.turn[head]));
  Set(out, m, head);
  return ahead;
}

// The arm brought to its hand's place `to`: the shoulder that the turned
// trunk took back comes forward by what the arm lacks, no farther than a
// collarbone goes.
constexpr float kShoulderMost = 0.45f; // rad
void BringShoulder(pose::Pose &out, Model &m, const Body &body, const Side &side, const Vec3 &to) {
  const auto collar = static_cast<std::size_t>(pose::kParents[side.arm.upper]);
  const float reach = (Length(m.at[side.arm.lower] - m.at[side.arm.upper]) +
                       Length(m.at[side.arm.end] - m.at[side.arm.lower])) *
                      kStraight;
  const Quat was = m.turn[collar];
  Quat turned{};
  for (int step = 0; step < 6; ++step) { // (each closes most of what is left)
    const float lacks = Length(to - m.at[side.arm.upper]) - reach;
    if (!(lacks > 1e-4f))
      break;
    const Vec3 base = m.at[collar], hangs = m.at[side.arm.upper] - base;
    const Vec3 pull = Across(to - m.at[side.arm.upper], Unit(hangs, {1.f, 0.f, 0.f}));
    const float along = Dot(Unit(pull, {}), Unit(to - m.at[side.arm.upper], {}));
    if (!(along > 0.2f)) // (the arm in line with its collarbone: nothing to gain)
      break;
    turned = pose::Normalized(
        pose::Multiply(Between(hangs, hangs + Unit(pull, {}) * (lacks / along)), turned));
    const float angle = pose::Angle(turned, {});
    if (angle > kShoulderMost)
      turned = pose::Slerp({}, turned, kShoulderMost / angle);
    m.turn[collar] = pose::Normalized(pose::Multiply(turned, was));
    Set(out, m, collar);
    m = Stand(out, body);
    if (angle > kShoulderMost)
      break;
  }
}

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
  // On its thighs: palms down, so the knuckles' row to the middle.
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

float TrunkTurn(float aside) {
  const float t = std::clamp((std::abs(aside) - kGlance) / (kLookAside - kGlance), 0.f, 1.f);
  return std::copysign(kTrunkMost * t * t * (3.f - 2.f * t), aside);
}

void LookAside(pose::Pose &pose, const Body &body, float yaw, float weight) {
  static const std::size_t head = Bone("Head");
  if (!std::isfinite(yaw) || !(weight > 0.f))
    return;
  pose::Pose standing = pose;
  standing.local = body.rest;
  Model m = Stand(pose, body);
  const Quat aside = About({0.f, 0.f, 1.f}, -std::clamp(yaw, -kLookAside, kLookAside));
  const Quat turned = pose::Normalized(pose::Multiply(aside, Stand(standing, body).turn[head]));
  m.turn[head] = pose::Slerp(m.turn[head], turned, std::min(weight, 1.f));
  Set(pose, m, head);
}

float EaseLook(float now, float wanted, float seconds) {
  if (!std::isfinite(wanted) || !std::isfinite(now))
    return 0.f;
  const float to = std::clamp(wanted, -kLookAside, kLookAside);
  const float s = std::clamp(seconds, 0.f, 0.1f);
  const float step = (to - now) * (1.f - std::exp(-s / kLookSettles));
  return now + std::clamp(step, -kLookFastest * s, kLookFastest * s);
}

void SitBehind(pose::Pose &pose, const Body &body, const proto::Vec3 &seat, float weight,
               float alone, std::optional<float> look) {
  if (!(weight > 0.f))
    return;
  const float t = std::min(weight, 1.f);
  pose::Pose out = pose;
  // The feet where the clip has them on the bike: the rider's pegs, one seat
  // back. Up on a tail (the Kusanagi's) that is as high as its own seat and
  // far behind it, a body kneeling: there, no higher than the rider's pegs
  // and under its own hips, on the bike's wide sides behind the rider's feet.
  Feet feet = BothUp(Stand(pose, body));
  for (auto &foot : feet.at) {
    foot.y = std::max(foot.y, kFootBehind);
    foot.z = std::min(foot.z, -kPegsUnder - seat.z);
  }
  // Its soles on them: the toes no steeper down than this.
  for (auto &toes : feet.toes)
    if (toes.z < -kToesDown) {
      const float level = std::hypot(toes.x, toes.y);
      const float out = std::sqrt(1.f - kToesDown * kToesDown) / std::max(level, 1e-3f);
      toes = {toes.x * out, toes.y * out, -kToesDown};
    }
  const auto shoulders = SitUp(out, body, std::clamp(alone, 0.f, 1.f), look);
  Model m = Stand(out, body);
  const Vec3 rider = m.at[pose::kHips] - seat;
  const float held = kWaistUp + kHigherHold * std::max(0.f, seat.z);
  const float leans = kRiderLeans * held;
  for (const auto &side : Sides()) {
    // The leg: the foot where the clip puts it, or up beside the other; the
    // knee swings out.
    const auto which = static_cast<std::size_t>(side.out < 0.f ? 0 : 1);
    const Vec3 hip = m.at[side.leg.upper], foot = feet.at[which];
    const Vec3 pointed = m.at[side.toes] - m.at[side.leg.end];
    const Vec3 line = Unit(foot - hip, {0.f, 0.f, -1.f});
    const Vec3 knee = Unit(Across(m.at[side.leg.lower] - hip, line), {0.f, 1.f, 0.f});
    const Vec3 outward = Unit(Across({side.out, 0.f, 0.f}, line), {side.out, 0.f, 0.f});
    Vec3 ahead = Unit(Cross(outward, line), {0.f, 1.f, 0.f});
    if (ahead.y + ahead.z < 0.f)
      ahead = ahead * -1.f;
    // (an angle, not a turn from where it is: a pose sat behind twice, by its
    // own game and by the one that draws it, is the same; the leg that was
    // down comes up with the other's, not splayed)
    const float now = std::atan2(Dot(knee, outward), Dot(knee, ahead));
    const float swung = std::clamp(now, kKneesOut, kKneesMost);
    Reach(m, side.leg, foot, ahead * std::cos(swung) + outward * std::sin(swung));
    m.turn[side.leg.end] =
        pose::Normalized(pose::Multiply(Between(pointed, feet.toes[which]), m.turn[side.leg.end]));
    for (const auto bone : {side.leg.upper, side.leg.lower, side.leg.end})
      Set(out, m, bone);
    // The arm.
    const float off = std::clamp(alone, 0.f, 1.f);
    const Vec3 waist{side.out * kWaistSide, leans + kWaistForward, held};
    const Vec3 thigh = hip + (m.at[side.leg.lower] - hip) * kThighAlong + Vec3{0.f, 0.f, kThighUp};
    // The hand where its arm lays it with the trunk straight ahead (short of
    // that place where the seat is far), however the trunk is turned.
    const Vec3 from = shoulders[which], wanted = (rider + waist) * (1.f - off) + thigh * off - from;
    const float reach =
        (Length(body.offset[side.arm.lower]) + Length(body.offset[side.arm.end])) * kStraight;
    const Vec3 to = from + Unit(wanted, {0.f, 1.f, 0.f}) * std::min(Length(wanted), reach);
    BringShoulder(out, m, body, side, to);
    Reach(m, side.arm, to, {side.out * 0.55f, -0.40f, -0.70f});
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
  pose.hips = pose.hips * (1.f - t) + out.hips * t;
}

proto::Vec3 EyesToHead(const proto::Vec3 &eyes, const proto::Vec3 &head, const proto::Vec3 &rest,
                       const proto::Quat &hangs, float weight) {
  const Vec3 move = (head + rest - eyes) * std::clamp(weight, 0.f, 1.f);
  return Turn(pose::Conjugate(pose::Normalized(hangs)), move);
}

Rider RiderAhead(const proto::Vec3 &seat) {
  const auto at = [&](float x, float y, float z) { return Vec3{x, y, z} - seat; };
  return {.hips = at(0.f, -0.03f, 0.07f),
          .chest = at(0.f, 0.03f, 0.33f),
          .neck = at(0.f, 0.21f, 0.55f),
          .head = at(0.f, 0.33f, 0.63f),
          .shoulder = {at(-0.19f, 0.23f, 0.50f), at(0.19f, 0.23f, 0.50f)},
          .elbow = {at(-0.30f, 0.34f, 0.25f), at(0.30f, 0.34f, 0.25f)}};
}

float ToRider(const Rider &rider, const proto::Vec3 &eyes, float yaw) {
  struct Part {
    Vec3 from, to;
    float round;
  };
  const Vec3 up{0.f, 0.f, 0.09f};
  const std::array<Part, 8> parts{{{rider.hips, rider.chest, 0.15f},
                                   {rider.chest, rider.neck, 0.14f},
                                   {rider.neck, rider.head, 0.08f},
                                   {rider.head, rider.head + up, 0.11f},
                                   {rider.neck, rider.shoulder[0], 0.08f},
                                   {rider.neck, rider.shoulder[1], 0.08f},
                                   {rider.shoulder[0], rider.elbow[0], 0.07f},
                                   {rider.shoulder[1], rider.elbow[1], 0.07f}}};
  const Vec3 look{std::sin(yaw), std::cos(yaw), 0.f};
  float nearest = kNothing;
  for (const auto &part : parts) {
    const Vec3 along = part.to - part.from;
    const float whole = Dot(along, along);
    // Forward by as much as is free around: never through it.
    for (float gone = 0.f; gone < 3.f && gone < nearest;) {
      const Vec3 here = eyes + look * gone;
      const float t =
          whole > 0.f ? std::clamp(Dot(here - part.from, along) / whole, 0.f, 1.f) : 0.f;
      const float free = Length(here - (part.from + along * t)) - part.round;
      if (free < 0.002f) {
        nearest = gone;
        break;
      }
      gone += free;
    }
  }
  return nearest;
}

std::string_view EyesFault(const Rider &rider, const proto::Vec3 &eyes, const proto::Vec3 &meant) {
  constexpr float kEighth = 0.7853982f; // 45 degrees
  if (!(eyes.z >= kEyesLeast))
    return "lower than anyone's over their seat";
  if (!(Length(eyes - meant) <= kEyesOff))
    return "not where our V's head is";
  if (!(ToRider(rider, eyes, 0.f) >= kRiderAhead))
    return "the rider's body fills the view ahead";
  for (const float yaw : {-2.f * kEighth, -kEighth, kEighth, 2.f * kEighth})
    if (!(ToRider(rider, eyes, yaw) >= kRiderAside))
      return "the rider's body fills the view aside";
  return {};
}

bool LegOver(const pose::Pose &pose, const Body &body) {
  const auto at = Stand(pose, body).at;
  const auto &sides = Sides();
  for (const auto &side : sides) {
    const auto &foot = at[side.leg.end];
    if (!(foot.x * side.out > 0.12f) || !(foot.z < 0.10f))
      return false;
  }
  return true;
}

bool SitsUp(bool legOver, float waited) { return legOver || waited >= kOverMost; }

bool Holds(bool sitsBehind, bool gettingOff, float left) {
  return sitsBehind && !gettingOff && left < kHoldBefore;
}

float SettleWeight(float weight, bool seated, float seconds) {
  const float step = seconds > 0.f ? seconds / kSettleSeconds : 0.f;
  return std::clamp(weight + (seated ? step : -step), 0.f, 1.f);
}
} // namespace tandem::pillion
