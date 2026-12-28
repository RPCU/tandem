#include "tandem/ramming.hpp"

#include "tandem/pose.hpp"
#include "tandem/traffic.hpp"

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
float Reach(Flat forward, Flat axis) {
  const Flat right{forward.y, -forward.x};
  return traffic::kHalfLength * std::abs(Along(forward, axis)) +
         traffic::kHalfWidth * std::abs(Along(right, axis));
}
// The two boxes, `between` their middles, are within kNear of each other: the
// way they touch (the side that parts them most) in `way`, from ours to theirs.
bool Touch(Flat between, float yawA, float yawB, Flat &way) {
  const Flat a = Forward(yawA), b = Forward(yawB);
  float most = -1e9f;
  for (const Flat axis : {a, Flat{a.y, -a.x}, b, Flat{b.y, -b.x}}) {
    const float along = Along(between, axis);
    const float gap = std::abs(along) - Reach(a, axis) - Reach(b, axis);
    if (gap > kNear)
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

bool Rams(const Body &ours, const Body &theirs, float ahead) {
  if (!Finite(ours) || !Finite(theirs) || std::abs(ours.at.z - theirs.at.z) > kLevel)
    return false;
  const Flat between{theirs.at.x - ours.at.x, theirs.at.y - ours.at.y};
  const Flat closing{ours.velocity.x - theirs.velocity.x, ours.velocity.y - theirs.velocity.y};
  constexpr int kSteps = 14;
  for (int i = 0; i <= kSteps; ++i) {
    const float t = ahead * static_cast<float>(i) / kSteps;
    Flat way{};
    if (Touch({between.x - closing.x * t, between.y - closing.y * t}, ours.yaw, theirs.yaw, way))
      return Along(closing, way) >= kRam;
  }
  return false;
}

bool Soon(const Body &ours, const Body &theirs) { return Rams(ours, theirs, kSoon); }

Then Next(Phase phase, const Now &now) {
  if (phase == Phase::Held)
    return now.rams ? Then::Loose : Then::Held;
  if (!(now.speed <= kTooFast))
    return Then::TooFast;
  if (!(now.gap <= kLost) && now.clear)
    return Then::Put;
  const bool there = now.gap <= kThere && now.turned <= kTurned;
  switch (phase) {
  case Phase::Loose:
    if (now.touch >= kHit || now.soon)
      return Then::Free;
    if (now.rams || now.since < kLooseFor)
      return Then::Loose;
    return there ? Then::Held : Then::Back;
  case Phase::Free:
    if (now.touch >= kHit)
      return Then::Free;
    return now.since < (!now.hit   ? kMissedFor
                        : now.bike ? kBikeFreeFor
                                   : kFreeFor)
               ? Then::Free
               : Then::Back;
  default:
    if (now.touch >= kHit)
      return Then::Free;
    if (there)
      return Then::Held;
    return now.clear && now.since >= (now.seen ? kBackMost : kBackHidden) ? Then::Put : Then::Back;
  }
}

proto::Vec3 Toward(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their,
                   const Body *ours, bool back, float seconds) {
  if (!(seconds > 0.f) || !Finite(it))
    return it.at;
  proto::Vec3 way = their;
  // (its driver's word jumped: that is no speed of its)
  if (!(std::hypot(way.x, way.y, way.z) <= kTooFast))
    way = {};
  proto::Vec3 rest{(said.x - it.at.x) / seconds - way.x, (said.y - it.at.y) / seconds - way.y,
                   (said.z - it.at.z) / seconds - way.z};
  const float pull = back ? kPull : kCatchUp;
  const float asked = std::hypot(rest.x, rest.y, rest.z);
  if (!std::isfinite(asked))
    return it.at;
  const float share = asked > pull ? pull / asked : 1.f;
  way = {way.x + rest.x * share, way.y + rest.y * share, way.z + rest.z * share};
  const proto::Vec3 to{it.at.x + way.x * seconds, it.at.y + way.y * seconds,
                       it.at.z + way.z * seconds};
  if (back && ours && Finite(*ours) && std::abs(ours->at.z - to.z) <= kLevel) {
    Flat push{};
    if (Touch({to.x - ours->at.x, to.y - ours->at.y}, ours->yaw, it.yaw, push) &&
        Along({way.x - ours->velocity.x, way.y - ours->velocity.y}, push) < 0.f)
      return it.at;
  }
  return to;
}

proto::Quat Turned(const proto::Quat &is, const proto::Quat &said, float seconds) {
  const float off = pose::Angle(is, said);
  if (!(off > 0.f) || !(seconds > 0.f))
    return said;
  return pose::Normalized(pose::Slerp(is, said, std::min(1.f, kTurn * seconds / off)));
}
} // namespace tandem::ramming
