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
                float nowSeconds, std::uint16_t ourFlags) {
  if (!m_active)
    return Act::None;
  const float realDt = nowSeconds - m_last;
  const float dt = std::clamp(realDt, 0.f, kTickCap);
  m_last = nowSeconds;
  m_elapsed += dt;
  // How fast our V goes up or down since the last tick, and how it stands.
  const bool haveSpeed = m_haveZ && realDt > 0.f;
  const float vz = haveSpeed ? (at.z - m_lastZ) / realDt : 0.f;
  m_lastZ = at.z;
  m_haveZ = true;
  const auto move = movement::Unpack(ourFlags);
  const auto placement = movement::PlacementOf(move);
  using movement::Placement;
  // Only a fall is put back: carried (a moving lift, a workspot, a scene),
  // climbing, swimming, down or standing still is not, whatever its height.
  const bool falling = !move.known || placement == Placement::Air ||
                       (placement == Placement::Ground && haveSpeed && vz < -kCarrySpeed);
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

  // Stood still on something near the spot, at any height: the ground is
  // there, the guard's job is done (a ride down after it is V's own).
  const bool still = move.known && haveSpeed && std::abs(vz) <= kStillSpeed &&
                     (placement == Placement::Ground || placement == Placement::Platform);
  m_still = near && still ? m_still + dt : 0.f;
  if (m_still >= kStoodSeconds) {
    m_active = false;
    return m_holds > 0 ? Act::Stood : Act::None;
  }
  // A long fall's put-back lands a few ticks later: V seen back at its spot
  // first (or kLandSeconds), then a fall counts again.
  if (m_backLanding) {
    m_landing += dt;
    if (near && std::abs(drop) <= kDropMetres)
      m_backLanding = false;
    else if (m_landing < kLandSeconds)
      return Act::None;
    else
      m_backLanding = false;
  }

  if (m_holding) {
    if (near && stands && falling && drop > kDropMetres) {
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
    // Stood there: its ground came, the guard is over. Gone its own way,
    // or out of time with nothing missing under it: the long fall's guard
    // alone.
    if (m_stood >= kStoodSeconds) {
      m_active = false;
      return m_holds > 0 ? Act::Stood : Act::None;
    }
    if (!near || m_elapsed - m_holdFrom > kHoldSeconds)
      m_holding = false;
  }

  const bool fallen = near && falling && drop >= kFallMetres;
  // Out of time: over. Its put-backs spent: a fall again is lost.
  const bool timeUp = m_elapsed > kGuardSeconds;
  if (!fallen) {
    if (timeUp && !m_holding)
      m_active = false;
    return Act::None;
  }
  if (timeUp || m_backs >= kFallBacks) {
    m_active = false;
    return Act::Lost;
  }
  ++m_backs;
  m_backLanding = true;
  m_landing = 0.f;
  return Act::Back;
}
} // namespace tandem::landing
