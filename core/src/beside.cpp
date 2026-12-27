#include "tandem/beside.hpp"

#include "tandem/traffic.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::beside {
namespace {
struct Flat {
  float x, y;
};
Flat Forward(float yaw) {
  const float r = yaw * 0.01745329f;
  return {-std::sin(r), std::cos(r)};
}
float Along(Flat a, Flat b) { return a.x * b.x + a.y * b.y; }
float Reach(const Box &box, Flat axis) {
  const Flat forward = Forward(box.yaw), right{forward.y, -forward.x};
  return box.halfLength * std::abs(Along(forward, axis)) +
         box.halfWidth * std::abs(Along(right, axis));
}
bool Finite(const proto::Vec3 &v) {
  return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}
} // namespace

Box BoxOf(Kind kind, const proto::Vec3 &at, float yaw) {
  switch (kind) {
  case Kind::Bike:
    return {at, yaw, 1.15f, 0.45f};
  case Kind::Foot:
    return {at, yaw, 0.4f, 0.4f};
  case Kind::Car:
    break;
  }
  return {at, yaw, traffic::kHalfLength, traffic::kHalfWidth};
}

Apart Between(const Box &ours, const Box &it) {
  Apart out;
  if (!Finite(ours.at) || !Finite(it.at) || !std::isfinite(ours.yaw) || !std::isfinite(it.yaw) ||
      std::abs(ours.at.z - it.at.z) > kLevel)
    return out;
  const Flat between{it.at.x - ours.at.x, it.at.y - ours.at.y};
  const Flat a = Forward(ours.yaw), b = Forward(it.yaw);
  float most = -1e9f;
  for (const Flat axis : {a, Flat{a.y, -a.x}, b, Flat{b.y, -b.x}}) {
    const float along = Along(between, axis);
    const float gap = std::abs(along) - Reach(ours, axis) - Reach(it, axis);
    if (gap > most) {
      most = gap;
      const float way = along < 0.f ? -1.f : 1.f;
      out = {gap, axis.x * way, axis.y * way};
    }
  }
  return out;
}

proto::Vec3 Landing(const Box &ours, const Box &it) {
  const auto apart = Between(ours, it);
  if (apart.gap >= kClear)
    return it.at;
  const float out = kClear - apart.gap;
  return {it.at.x + apart.x * out, it.at.y + apart.y * out, it.at.z};
}

proto::Vec3 Step(const Box &ours, const proto::Vec3 &is, const Box &it, float told, float seconds) {
  Box now = it;
  now.at = is;
  if (!Finite(is) || !Finite(it.at) || !std::isfinite(told) || !(seconds > 0.f))
    return it.at;
  if (Between(ours, now).gap > kNear && Between(ours, it).gap > kNear)
    return it.at;
  proto::Vec3 by{it.at.x - is.x, it.at.y - is.y, it.at.z - is.z};
  const float far = std::sqrt(by.x * by.x + by.y * by.y + by.z * by.z);
  const float most = (std::max(told, 0.f) + kOver) * seconds;
  if (far > most) {
    const float share = most / far;
    by = {by.x * share, by.y * share, by.z * share};
  }
  Box next = it;
  next.at = {is.x + by.x, is.y + by.y, is.z + by.z};
  const auto apart = Between(ours, next);
  // Only its own way toward us is cut short.
  const float toward = -(by.x * apart.x + by.y * apart.y);
  const float cut = std::min(-kPress - apart.gap, toward);
  if (cut > 0.f) {
    next.at.x += apart.x * cut;
    next.at.y += apart.y * cut;
  }
  return next.at;
}

float Told(float before, bool known, float went, float seconds) {
  if (!std::isfinite(went) || !(seconds > 0.f))
    return known ? before : 0.f;
  const float reads = went / seconds;
  return known ? std::min(reads, before + kGain * seconds) : std::min(reads, kFirst);
}
} // namespace tandem::beside
