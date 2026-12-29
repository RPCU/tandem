#include "tandem/ramming.hpp"

#include "tandem/beside.hpp"
#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::ramming {
namespace {
struct Flat {
  float x, y;
};
Flat Forward(float yaw) {
  const float r = yaw * 0.01745329f;
  return {-std::sin(r), std::cos(r)};
}
float Along(Flat a, Flat b) { return a.x * b.x + a.y * b.y; }
float Reach(const beside::Box &box, Flat forward, Flat axis) {
  const Flat right{forward.y, -forward.x};
  return box.halfLength * std::abs(Along(forward, axis)) +
         box.halfWidth * std::abs(Along(right, axis));
}
// As long as the body is.
beside::Box Whole(const Body &b, const proto::Vec3 &at) {
  return beside::BoxOf(b.bike ? beside::Kind::Bike : beside::Kind::Car, at, b.yaw);
}
// The box a hit is foreseen by: a little shorter.
beside::Box BoxOf(const Body &b) {
  auto box = Whole(b, b.at);
  box.halfLength -= b.bike ? beside::kBikeLonger : beside::kCarLonger;
  return box;
}
// The two boxes, `between` their middles, are within kNear of each other along
// `closing`, the way they come together, and touch across it: the side that
// parts them most in `way`, from ours to theirs. The boxes narrower by `less` in all.
bool Touch(Flat between, const Body &ours, const Body &theirs, Flat closing, Flat &way,
           float less) {
  const Flat a = Forward(ours.yaw), b = Forward(theirs.yaw);
  auto boxA = BoxOf(ours), boxB = BoxOf(theirs);
  boxA.halfWidth -= less / 2.f;
  boxB.halfWidth -= less / 2.f;
  const float speed = std::hypot(closing.x, closing.y);
  float most = -1e9f;
  for (const Flat axis : {a, Flat{a.y, -a.x}, b, Flat{b.y, -b.x}}) {
    const float along = Along(between, axis);
    const float gap = std::abs(along) - Reach(boxA, a, axis) - Reach(boxB, b, axis);
    if (gap > (speed > 0.f ? kNear * std::abs(Along(closing, axis)) / speed : kNear))
      return false;
    if (gap > most) {
      most = gap;
      way = along < 0.f ? Flat{-axis.x, -axis.y} : axis;
    }
  }
  return true;
}
bool Finite(const Body &b) {
  return std::isfinite(b.at.x) && std::isfinite(b.at.y) && std::isfinite(b.at.z) &&
         std::isfinite(b.velocity.x) && std::isfinite(b.velocity.y) && std::isfinite(b.yaw);
}
constexpr float kLevel = 2.0f; // m: one on a bridge over the other
} // namespace

namespace {
// They touch within `ahead`: the way from ours to theirs there, in `way`.
bool Meets(const Body &ours, const Body &theirs, float ahead, Flat &closing, Flat &way,
           float less = 0.f) {
  if (!Finite(ours) || !Finite(theirs) || std::abs(ours.at.z - theirs.at.z) > kLevel)
    return false;
  const Flat between{theirs.at.x - ours.at.x, theirs.at.y - ours.at.y};
  closing = {ours.velocity.x - theirs.velocity.x, ours.velocity.y - theirs.velocity.y};
  constexpr int kSteps = 14;
  for (int i = 0; i <= kSteps; ++i) {
    const float t = ahead * static_cast<float>(i) / kSteps;
    if (Touch({between.x - closing.x * t, between.y - closing.y * t}, ours, theirs, closing, way,
              less))
      return true;
  }
  return false;
}
} // namespace

bool Rams(const Body &ours, const Body &theirs, float ahead) {
  Flat closing{}, way{};
  return Meets(ours, theirs, ahead, closing, way) && Along(closing, way) >= kRam;
}

bool Soon(const Body &ours, const Body &theirs) {
  Flat closing{}, way{};
  if (!Meets(ours, theirs, kSoon, closing, way) || Along(closing, way) < kRam)
    return false;
  return Along({ours.velocity.x, ours.velocity.y}, way) >= kRam ||
         (Meets(ours, theirs, kSoon, closing, way, kGraze) && Along(closing, way) >= kRam);
}

bool Comes(const Body &ours, const Body &theirs) {
  if (theirs.bike || !Finite(ours) || !Finite(theirs))
    return false;
  auto a = Whole(ours, ours.at), b = Whole(theirs, theirs.at);
  a.halfWidth -= kGraze / 2.f;
  b.halfWidth -= kGraze / 2.f;
  const auto is = beside::Between(a, b);
  const float own = -(theirs.velocity.x * is.x + theirs.velocity.y * is.y);
  const float closing = own + ours.velocity.x * is.x + ours.velocity.y * is.y;
  return own >= kComes && closing >= kComes && closing <= kComesMost &&
         is.gap < kTight + kBefore * closing;
}

float Jolt(float before, float now, float seconds) {
  const float by = std::abs(before - now);
  return seconds > 0.f && by >= kJolt && by >= kNoBrakes * seconds ? by : 0.f;
}

Then Next(Phase phase, const Now &now) {
  if (phase == Phase::Held)
    return now.rams || now.comes ? Then::Loose : Then::Held;
  if (!(now.speed <= kTooFast))
    return Then::TooFast;
  if (!(now.gap <= kLost) && now.clear)
    return Then::Put;
  const bool there = now.gap <= kThere && now.turned <= kTurned;
  switch (phase) {
  case Phase::Loose:
    if (now.touch >= kHit || now.soon || now.comes || (now.rams && now.touch > 0.f))
      return Then::Free;
    if (now.rams || now.since < kLooseFor)
      return Then::Loose;
    return there ? Then::Held : Then::Back;
  case Phase::Free:
    if (now.touch > 0.f)
      return Then::Free;
    return now.presses || now.since < (!now.hit   ? kMissedFor
                                       : now.bike ? kBikeFreeFor
                                                  : kFreeFor)
               ? Then::Free
               : Then::Back;
  default:
    if (now.touch >= kLight || now.soon || now.presses)
      return Then::Free;
    if (there)
      return Then::Held;
    return now.clear && now.since >= (now.seen ? kBackMost : kBackHidden) ? Then::Put : Then::Back;
  }
}

namespace {
// The way it would go toward `said`, whatever stands there (none: nothing read).
bool Way(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their, bool back,
         float seconds, proto::Vec3 &way) {
  way = their;
  // (its driver's word jumped: that is no speed of its)
  if (!(std::hypot(way.x, way.y, way.z) <= kTooFast))
    way = {};
  proto::Vec3 rest{(said.x - it.at.x) / seconds - way.x, (said.y - it.at.y) / seconds - way.y,
                   (said.z - it.at.z) / seconds - way.z};
  const float asked = std::hypot(rest.x, rest.y, rest.z);
  const float pull = back ? std::min(kCatchUp, kPull + asked * seconds) : kCatchUp;
  if (!std::isfinite(asked))
    return false;
  const float share = asked > pull ? pull / asked : 1.f;
  way = {way.x + rest.x * share, way.y + rest.y * share, way.z + rest.z * share};
  return true;
}
} // namespace

bool Presses(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their, const Body &ours,
             float seconds) {
  proto::Vec3 way{};
  if (!(seconds > 0.f) || !Finite(it) || !Finite(ours) || !Way(it, said, their, true, seconds, way))
    return false;
  const auto is = beside::Between(Whole(ours, ours.at), Whole(it, it.at));
  const float at = std::max(0.f, -(way.x * is.x + way.y * is.y));
  const float parts = (way.x - ours.velocity.x) * is.x + (way.y - ours.velocity.y) * is.y;
  return is.gap < kTight + kCarried * at && parts < kParts;
}

proto::Vec3 Toward(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their,
                   const Body *ours, bool back, float seconds) {
  if (!(seconds > 0.f) || !Finite(it))
    return it.at;
  proto::Vec3 way{};
  if (!Way(it, said, their, back, seconds, way))
    return it.at;
  if (back && ours && Finite(*ours)) {
    // As slow at our car as leaves it kSlow to stop; nearer than kOff it eases
    // off. (Only its own way at us is cut: it does not run ahead of our car, which
    // may hit it again.)
    const auto is = beside::Between(Whole(*ours, ours->at), Whole(it, it.at));
    const float toward = (ours->velocity.x - way.x) * is.x + (ours->velocity.y - way.y) * is.y;
    const float most = is.gap > kOff ? (is.gap - kOff) / std::max(seconds, kSlow) : -kEase;
    const float own = std::max(0.f, -(way.x * is.x + way.y * is.y));
    if (const float cut = std::min(toward - most, own + kEase); cut > 0.f) {
      way.x += is.x * cut;
      way.y += is.y * cut;
    }
  }
  return {it.at.x + way.x * seconds, it.at.y + way.y * seconds, it.at.z + way.z * seconds};
}

proto::Quat Turned(const proto::Quat &is, const proto::Quat &said, float seconds) {
  const float off = pose::Angle(is, said);
  if (!(off > 0.f) || !(seconds > 0.f))
    return said;
  return pose::Normalized(pose::Slerp(is, said, std::min(1.f, kTurn * seconds / off)));
}
} // namespace tandem::ramming
