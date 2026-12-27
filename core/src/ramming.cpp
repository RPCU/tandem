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

bool Rams(const Body &ours, const Body &theirs) {
  if (!Finite(ours) || !Finite(theirs) || std::abs(ours.at.z - theirs.at.z) > kLevel)
    return false;
  const Flat between{theirs.at.x - ours.at.x, theirs.at.y - ours.at.y};
  const Flat closing{ours.velocity.x - theirs.velocity.x, ours.velocity.y - theirs.velocity.y};
  constexpr int kSteps = 14;
  for (int i = 0; i <= kSteps; ++i) {
    const float t = kAhead * static_cast<float>(i) / kSteps;
    Flat way{};
    if (Touch({between.x - closing.x * t, between.y - closing.y * t}, ours.yaw, theirs.yaw, way))
      return Along(closing, way) >= kRam;
  }
  return false;
}

float BackFor(float off) {
  // (a smoothstep's fastest is 1.5 times its mean)
  return std::clamp(1.5f * std::abs(off) / kPull, kBackLeast, kBackMost);
}

Phase Next(Phase phase, bool rams, bool hit, bool bike, float since, float off) {
  if (!(std::abs(off) <= kLost))
    return Phase::Held;
  switch (phase) {
  case Phase::Held:
    return rams ? Phase::Loose : Phase::Held;
  case Phase::Loose:
    return hit ? Phase::Free : rams || since < kLooseFor ? Phase::Loose : Phase::Held;
  case Phase::Free:
    return since < (bike ? kBikeFreeFor : kFreeFor) ? Phase::Free : Phase::Back;
  case Phase::Back:
    return hit ? Phase::Free : since < BackFor(off) ? Phase::Back : Phase::Held;
  }
  return Phase::Held;
}

bool Hit(const proto::Vec3 &given, const proto::Vec3 &has) {
  return std::hypot(has.x - given.x, has.y - given.y) >= kHit;
}

float Left(float since, float off) {
  const float t = std::clamp(since / BackFor(off), 0.f, 1.f);
  return 1.f - t * t * (3.f - 2.f * t);
}

proto::Quat Off(const proto::Quat &is, const proto::Quat &said) {
  return pose::Normalized(pose::Multiply(is, pose::Conjugate(said)));
}

proto::Quat Led(const proto::Quat &off, const proto::Quat &said, float left) {
  return pose::Normalized(
      pose::Multiply(pose::Slerp(proto::Quat{}, off, std::clamp(left, 0.f, 1.f)), said));
}
} // namespace tandem::ramming
