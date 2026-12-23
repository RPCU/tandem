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
  m_hold = hold;
  m_last = nowSeconds;
}

Act Guard::Step(const proto::Vec3 &at, const proto::Vec3 *partner, bool partnerStands,
                float nowSeconds, std::uint16_t ourFlags, float groundBelow, bool water) {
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
  const auto over = [&] {
    m_active = false;
    return m_holds > 0 || m_backs > 0 ? Act::Stood : Act::None;
  };

  // The teleport lands a few ticks later: nothing judged until our V is
  // seen near the spot. Then, gone from it (its own way, a quest's or the
  // game's teleport): over.
  if (!m_arrived) {
    m_arrived = near || m_elapsed >= kArriveSeconds;
    if (!m_arrived)
      return Act::None;
  }
  if (!near)
    return over();
  // Swimming, or stood still on something near the spot (at any height for
  // a second, at the spot's height for a moment): its ground is there.
  if (move.known && placement == Placement::Swim)
    return over();
  const bool still = move.known && haveSpeed && std::abs(vz) <= kStillSpeed &&
                     (placement == Placement::Ground || placement == Placement::Platform);
  m_still = still ? m_still + dt : 0.f;
  m_landed = still && std::abs(drop) <= kLevelMetres ? m_landed + dt : 0.f;
  m_stood = std::abs(drop) <= kLevelMetres ? m_stood + dt : 0.f;
  if (m_still >= kStoodSeconds || m_landed >= kLandedSeconds || m_stood >= kStoodSeconds)
    return over();

  // A put-back on found ground lands a few ticks later: V seen back at its
  // spot (over), or kLandSeconds; a long fall again after it is lost.
  if (m_backLanding) {
    m_landing += dt;
    if (std::abs(drop) <= kDropMetres)
      return over();
    if (m_landing < kLandSeconds)
      return Act::None;
    if (falling && drop >= kFallMetres) {
      m_active = false;
      return Act::Lost;
    }
    return Act::None;
  }

  // The trace under the spot: its ground there (or water on the way down).
  if (!m_proven && groundBelow != kNotTraced) {
    const float reach = m_hold ? kFloorMetres : kGroundMetres;
    m_proven = water || (groundBelow >= -kLevelMetres && groundBelow <= reach);
    if (m_proven) {
      // Fallen through before it came: put back on it, once.
      if (falling && drop > kDropMetres) {
        ++m_backs;
        m_backLanding = true;
        m_landing = 0.f;
        return Act::Back;
      }
      return over();
    }
  }
  if (m_proven)
    return over();

  // Not there yet: a fall under the spot is put back, as often as it takes.
  if (m_elapsed > kWaitSeconds) {
    m_active = false;
    return falling && drop > kDropMetres ? Act::Lost : Act::None;
  }
  if (stands && falling && drop > kDropMetres) {
    ++m_holds;
    // Nothing behind the partner: its own place, which has ground.
    if (m_withPartner && !m_atFeet && m_holds > kFeetHolds) {
      m_target = {m_target.x - m_spot.x + m_partnerFrom.x, m_target.y - m_spot.y + m_partnerFrom.y,
                  m_target.z - m_spot.z + m_partnerFrom.z};
      m_spot = m_partnerFrom;
      m_atFeet = true;
      return Act::Feet;
    }
    return Act::Hold;
  }
  return Act::None;
}
} // namespace tandem::landing
