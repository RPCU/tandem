#include "tandem/company.hpp"

#include <cmath>

namespace tandem::story {
namespace {
// Seconds `on` has lasted (its start kept in `since`); 0 when it is not.
float For(bool on, float &since, float now) {
  if (!on) {
    since = -1;
    return 0;
  }
  if (since < 0 || now < since)
    since = now;
  return now - since;
}
float Apart(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}
bool AtPeace(bool fights, int tier) { return !fights || tier >= 3; }
} // namespace

CompanyAnswer Company::Update(const CompanyAsk &ask, float now) {
  if (ask.quest)
    m_questAt = now;
  const bool quest = m_questAt >= 0 && now >= m_questAt && now - m_questAt <= kCompanyHold;
  const float metres = Apart(ask.host, ask.ours);
  const bool near = ask.known && metres <= kCompanyNear;
  if (near && (!m_with || metres <= kCompanyTogether)) {
    m_host = ask.host;
    m_ours = ask.ours;
  }
  // The host went, or its quest took it; else our V walked off by itself.
  const bool hostWent = Apart(ask.host, m_host) >= Apart(ask.ours, m_ours);
  if (!quest || (ask.known && (metres > kCompanyLost || (!near && !hostWent))))
    m_with = false;
  else if (near)
    m_with = true;
  CompanyAnswer answer{.with = m_with};
  answer.unseen = m_with && near && AtPeace(ask.fights, ask.tier);
  const bool still = m_with && ask.known && hostWent && !ask.moving && !ask.busy;
  // In a fight of its own, a guest is left to it, but for a door that shut it in.
  const bool free = still && !ask.weFight;
  const float up = std::abs(ask.host.z - ask.ours.z);
  const float shut = For(still && ask.shut && metres >= kShutMetres, m_shutAt, now);
  const float floor = For(free && up >= kFloorUp && metres >= kFloorMetres, m_floorAt, now);
  const float far = For(free && metres >= kFarMetres, m_farAt, now);
  const bool again = m_fetchedAt < 0 || now < m_fetchedAt || now - m_fetchedAt >= kFetchAgain;
  if (again && (shut >= kShutSeconds || floor >= kFloorSeconds || far >= kFarSeconds)) {
    answer.fetch = true;
    m_fetchedAt = now;
    m_shutAt = m_floorAt = m_farAt = -1;
  }
  return answer;
}

bool DoorBetween(const proto::Vec3 &host, const proto::Vec3 &ours, const proto::Vec3 &door) {
  const float facing = (host.x - door.x) * (ours.x - door.x) +
                       (host.y - door.y) * (ours.y - door.y) +
                       (host.z - door.z) * (ours.z - door.z);
  return facing < 0.f && Apart(host, door) + Apart(door, ours) <= Apart(host, ours) + kDoorAside;
}

bool PeaceRefuses(bool quest, bool fights, int tier, bool hostile) {
  return quest && AtPeace(fights, tier) && !hostile;
}

bool StoryWheel(int ride, bool quest, bool drove) {
  const auto kind = static_cast<proto::TransitKind>(ride);
  return kind == proto::TransitKind::Ride || kind == proto::TransitKind::Scene || (quest && !drove);
}

} // namespace tandem::story
