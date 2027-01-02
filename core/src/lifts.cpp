#include "tandem/lifts.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::lifts {
namespace {
float Flat(const Cabin &cabin, const proto::Vec3 &at) {
  return std::hypot(at.x - cabin.at.x, at.y - cabin.at.y);
}
bool Level(const Cabin &cabin, const proto::Vec3 &at) {
  return std::abs(at.z - cabin.at.z) <= kFloor;
}
} // namespace

bool Inside(const Cabin &cabin, const proto::Vec3 &at) {
  return Flat(cabin, at) <= kAboard && Level(cabin, at);
}

bool Beside(const Cabin &cabin, const proto::Vec3 &at) {
  const float flat = Flat(cabin, at);
  return flat > kAboard && flat <= kBeside && Level(cabin, at);
}

float Rider::Step(const Cabin &cabin, const Seen &seen, float dt) {
  dt = std::clamp(dt, 0.f, 0.5f);
  const bool steady =
      m_seen && dt > 0.f && std::abs(seen.at.z - m_lastZ) <= std::max(kSteady * dt, 0.001f);
  m_lastZ = seen.at.z;
  m_seen = true;

  const float flat = Flat(cabin, seen.at);
  // Its own game's word that it rides: any lift wide enough to hold it.
  const bool near = flat <= (seen.inLift || m_rides ? kBeside : kAboard + 1.f);
  const float apart = std::abs(seen.at.z - cabin.at.z);

  if (!m_rides) {
    if (!near) {
      m_known = false;
    } else if (cabin.movement == Movement::Stopped && steady && !seen.air) {
      m_known = apart <= kFloor;
      m_offset = seen.at.z - cabin.at.z;
      m_restZ = seen.at.z;
    }
    const float way = cabin.movement == Movement::Up     ? seen.at.z - m_restZ
                      : cabin.movement == Movement::Down ? m_restZ - seen.at.z
                                                         : 0.f;
    const bool goes = near && m_known && way >= kLeaves;
    const bool said = near && seen.inLift && (m_known || apart <= kFarApart / 2);
    if (goes || said) {
      if (!m_known)
        m_offset = 0.f; // (on its feet)
      m_rides = true;
      m_still = 0.f;
    }
  }

  if (m_rides) {
    const float wanted = cabin.at.z + m_offset - seen.at.z;
    const bool stands = cabin.movement == Movement::Stopped && !seen.inLift;
    m_still = stands && steady ? m_still + dt : 0.f;
    if (!near || std::abs(wanted) > kFarApart || (stands && std::abs(wanted) <= kArrived) ||
        m_still >= kStands) {
      m_rides = m_known = false;
    } else if (!seen.air) {
      m_carry = wanted;
    }
  }
  const float step = dt / kEase;
  m_weight = std::clamp(m_weight + (m_rides ? step : -step), 0.f, 1.f);
  return m_carry * m_weight;
}

bool Waits(float nearing, float waited) {
  return waited < (nearing >= kComing ? kWaitComing : kWaitStanding);
}
} // namespace tandem::lifts
