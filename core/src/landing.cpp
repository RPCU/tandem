#include "tandem/landing.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::landing {
bool StandsOn(movement::Placement placement) {
  using movement::Placement;
  return placement == Placement::Ground || placement == Placement::Platform ||
         placement == Placement::Down;
}

bool StoodOnGround(std::uint16_t flags) {
  const auto move = movement::Unpack(flags);
  return move.known && movement::PlacementOf(move) == movement::Placement::Ground;
}

bool ToFeet(float metresAway, bool groundBehind, bool partnerStands) {
  return partnerStands && !groundBehind && metresAway <= kTraceMetres;
}

bool SetDown(std::uint16_t flags, bool seated, float below) {
  const auto move = movement::Unpack(flags);
  return !seated && move.known && movement::PlacementOf(move) == movement::Placement::Air &&
         below >= kSetDownFrom;
}

void Guard::Start(const proto::Vec3 &spot, bool hold, const proto::Vec3 *partner, float nowSeconds,
                  const proto::Vec3 *from) {
  *this = Guard{};
  if (from) {
    m_from = *from;
    m_haveFrom = true;
  }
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

void Guard::Restart(const proto::Vec3 &spot, const proto::Vec3 *partner) {
  m_spot = m_target = spot;
  m_withPartner = partner != nullptr;
  if (partner)
    m_partnerFrom = *partner;
  m_atFeet = m_withPartner;
  m_hold = true; // ground our V stood on, or its partner stands on
  m_elapsed = m_stood = m_still = m_landed = m_landing = 0.f;
  m_arrived = m_proven = m_backLanding = m_haveZ = false;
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
    if (std::abs(drop) <= kDropMetres && drop <= m_ground + kUnderMetres)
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
      // Fallen through before it came (more than a step down, or under the
      // ground found: a floor at the spot's level that came while our V was
      // 0.1 to 2.5 m under it): put back on it, once.
      m_ground = water ? kDropMetres : std::max(groundBelow, 0.f);
      const bool under = !water && drop > m_ground + kUnderMetres;
      if (falling && (drop > kDropMetres || under)) {
        ++m_backs;
        m_backLanding = true;
        m_landing = 0.f;
        return Act::Back;
      }
      // Falling just under it (within kUnderMetres): neither through nor
      // on it yet; traced again next tick, it stands or is put back.
      if (!(falling && !water && drop > m_ground))
        return over();
      m_proven = false;
    }
  }
  if (m_proven)
    return over();

  // Not there in kWaitSeconds: our V, falling still, goes to ground it
  // knows (where it stood before, else its partner's present place, each
  // once), guarded there anew; none left, lost.
  // Not falling on the tick it runs out (just put back, a slope): its next
  // fall, unless it stands meanwhile (over, above) or kSpareSeconds pass.
  if (m_elapsed > kWaitSeconds) {
    if (!(falling && drop > kDropMetres)) {
      if (m_elapsed > kWaitSeconds + kSpareSeconds)
        m_active = false;
      return Act::None;
    }
    // The partner's place, unless that is where our V waited in vain.
    m_triedPartner = m_triedPartner || (m_withPartner && m_atFeet);
    if (m_returned == Returned::None && m_haveFrom) {
      m_returned = Returned::From;
      Restart(m_from, nullptr);
      return Act::Return;
    }
    if (partner && partnerStands && !m_triedPartner) {
      m_returned = Returned::Partner;
      m_triedPartner = true;
      Restart(*partner, partner);
      return Act::Return;
    }
    m_active = false;
    return Act::Lost;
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
