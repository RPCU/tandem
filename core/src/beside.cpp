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
    return {at, yaw, 1.15f + kBikeLonger, 0.45f};
  case Kind::Foot:
    return {at, yaw, 0.4f, 0.4f};
  case Kind::Car:
    break;
  }
  return {at, yaw, traffic::kHalfLength + kCarLonger, traffic::kHalfWidth};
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
  Box slim = ours;
  slim.halfWidth -= kAcross;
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
  const auto apart = Between(slim, next);
  // Only its own way toward us is cut short.
  const float toward = -(by.x * apart.x + by.y * apart.y);
  const float cut = std::min(-apart.gap, toward);
  if (cut > 0.f) {
    next.at.x += apart.x * cut;
    next.at.y += apart.y * cut;
  }
  return next.at;
}

Leaving Leave(const Box &ours, float going, const Box &is, float told, float seconds) {
  const auto known = [](float speed) { return std::isfinite(speed) ? std::abs(speed) : 0.f; };
  const auto apart = Between(ours, is);
  const float clear = kApart + known(going) * kLag;
  if (apart.gap >= clear || !(seconds > 0.f))
    return {true, is.at};
  // (The whole step to the last: cut short near the end, it stayed 1.24 m ahead
  // of a car that followed, and never jumped.)
  const float by = (std::max(known(going), known(told)) + kOver) * seconds;
  return {false, {is.at.x + apart.x * by, is.at.y + apart.y * by, is.at.z}};
}

float Told(float before, bool known, float went, float seconds) {
  if (!std::isfinite(went) || !(seconds > 0.f))
    return known ? before : 0.f;
  const float reads = went / seconds;
  return known ? std::min(reads, before + kGain * seconds) : std::min(reads, kFirst);
}

proto::Quat Turned(const proto::Quat &is, const proto::Quat &said, float seconds) {
  const float dot = is.i * said.i + is.j * said.j + is.k * said.k + is.r * said.r;
  const float size =
      std::sqrt((is.i * is.i + is.j * is.j + is.k * is.k + is.r * is.r) *
                (said.i * said.i + said.j * said.j + said.k * said.k + said.r * said.r));
  if (!std::isfinite(dot) || !(size > 0.5f) || !(seconds > 0.f))
    return said;
  // Half the angle between them, the short way round.
  const float half = std::acos(std::min(1.f, std::abs(dot) / size));
  const float most = 0.5f * kTurn * seconds;
  if (half <= most)
    return said;
  const float near = dot < 0.f ? -1.f : 1.f;
  const float a = std::sin(half - most) / std::sin(half),
              b = near * std::sin(most) / std::sin(half);
  return {is.i * a + said.i * b, is.j * a + said.j * b, is.k * a + said.k * b,
          is.r * a + said.r * b};
}

namespace {
float Meeting(float ours, float told) {
  const float closing =
      (std::isfinite(ours) ? std::abs(ours) : 0.f) + (std::isfinite(told) ? std::abs(told) : 0.f);
  return closing * (1.f + kSpring);
}
} // namespace

float Push(float impact, float ours, float told) {
  return std::isfinite(impact) ? std::clamp(impact, 0.f, Meeting(ours, told)) : 0.f;
}

float Over(float change, float before, float after, float told, bool bike) {
  if (!std::isfinite(change) || !std::isfinite(after) || !(change > kRoom))
    return 0.f;
  const auto known = [](float speed) { return std::isfinite(speed) ? std::abs(speed) : 0.f; };
  const float met = change - Meeting(before, told);
  const bool fast = after - std::max(known(before), known(told)) > kRoom;
  const float fair =
      std::max(known(before), known(told) * (1.f + kSpring) * (bike ? kBikeShare : kShare));
  return std::clamp(std::max(met > kRoom ? met : 0.f, fast ? after - fair : 0.f), 0.f, change);
}
} // namespace tandem::beside
