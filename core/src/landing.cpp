#include "tandem/landing.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::landing {
bool StandsOn(movement::Placement placement) {
  using movement::Placement;
  return placement == Placement::Ground || placement == Placement::Platform ||
         placement == Placement::Down;
}

bool ToFeet(float metresAway, bool groundBehind, bool partnerStands) {
  return partnerStands && !groundBehind && metresAway <= kTraceMetres;
}

void Guard::Start(const proto::Vec3 &spot, bool hold, const proto::Vec3 *partner,
                  float nowSeconds) {
  *this = Guard{};
  m_spot = m_target = spot;
  m_withPartner = partner != nullptr;
  if (partner) {
    m_partnerFrom = *partner;
    const float dx = spot.x - partner->x, dy = spot.y - partner->y;
    m_atFeet = dx * dx + dy * dy < 0.01f;
  }
  m_active = true;
  m_holding = hold;
  m_last = nowSeconds;
}

Act Guard::Step(const proto::Vec3 &at, const proto::Vec3 *partner, bool partnerStands,
                float nowSeconds) {
  if (!m_active)
    return Act::None;
  const float dt = std::clamp(nowSeconds - m_last, 0.f, kTickCap);
  m_last = nowSeconds;
  m_elapsed += dt;
  // The spot moves with its partner (its cabin, its platform); one not
  // heard keeps it where it was.
  bool stands = true;
  if (m_withPartner && partner) {
    m_target = {m_spot.x + partner->x - m_partnerFrom.x, m_spot.y + partner->y - m_partnerFrom.y,
                m_spot.z + partner->z - m_partnerFrom.z};
    stands = partnerStands;
  }
  const float dx = at.x - m_target.x, dy = at.y - m_target.y;
  const bool near = dx * dx + dy * dy <= kNearMetres * kNearMetres;
  const float drop = m_target.z - at.z;

  if (m_holding) {
    if (near && stands && drop > kDropMetres) {
      if (m_elapsed - m_holdFrom > kHoldSeconds) {
        m_active = false;
        return Act::Lost;
      }
      ++m_holds;
      m_stood = 0.f;
      // Nothing behind the partner: its own place, which has ground; that
      // spot's hold has its own time.
      if (m_withPartner && !m_atFeet && m_holds > kFeetHolds) {
        m_target = {m_target.x - m_spot.x + m_partnerFrom.x,
                    m_target.y - m_spot.y + m_partnerFrom.y,
                    m_target.z - m_spot.z + m_partnerFrom.z};
        m_spot = m_partnerFrom;
        m_atFeet = true;
        m_holdFrom = m_elapsed;
        return Act::Feet;
      }
      return Act::Hold;
    }
    m_stood = near && std::abs(drop) <= kLevelMetres ? m_stood + dt : 0.f;
    // Stood there: its ground came. Gone its own way, or out of time with
    // nothing missing under it: the long fall's guard alone.
    if (m_stood >= kStoodSeconds || !near || m_elapsed - m_holdFrom > kHoldSeconds) {
      m_holding = false;
      if (m_holds > 0 && m_stood >= kStoodSeconds)
        return Act::Stood;
    }
  }

  const bool fallen = near && drop >= kFallMetres;
  const bool over = m_elapsed > kGuardSeconds || m_backs >= kFallBacks;
  if (!fallen) {
    if (over && !m_holding)
      m_active = false;
    return Act::None;
  }
  if (over) {
    m_active = false;
    return Act::Lost;
  }
  ++m_backs;
  return Act::Back;
}
} // namespace tandem::landing
