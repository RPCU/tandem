#include "tandem/company.hpp"

#include <algorithm>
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
// One of the two moved, `by` nearer or farther: nearer first takes back what the
// other opened (it follows), then its own.
void Opened(float by, float &own, float &others) {
  if (by > 0) {
    own += by;
    return;
  }
  const float back = std::min(others, -by);
  others -= back;
  own = std::max(0.f, own + by + back);
}
// A door of theirs on the straight way from our V to the host.
bool Between(const proto::Vec3 &door, const proto::Vec3 &ours, const proto::Vec3 &host) {
  const float x = host.x - ours.x, y = host.y - ours.y;
  const float metres = std::hypot(x, y);
  if (metres < 1.f)
    return false;
  const float dx = door.x - ours.x, dy = door.y - ours.y;
  const float along = (dx * x + dy * y) / metres, aside = std::abs(dx * y - dy * x) / metres;
  const float z = ours.z + (host.z - ours.z) * along / metres;
  return along >= 0.5f && along <= metres && aside <= 2.5f && std::abs(door.z - z) <= 3.5f;
}
bool AtPeace(bool fights, int tier) { return !fights || tier >= 3; }
} // namespace

bool InQuest(const QuestSigns &signs) {
  if (signs.tier >= 2 || signs.ride || signs.holds || signs.flags & proto::kStoryWatch)
    return true;
  // (A call locks fast travel as a quest does.)
  const bool locked =
      signs.flags & proto::kStoryNoFastTravel && !(signs.flags & proto::kStoryInCall);
  if (locked || signs.kept || signs.flags & proto::kStoryMoment)
    return signs.place <= kPlaceLoose;
  return signs.place >= 0 && signs.place <= kPlaceNear;
}

// Who of the two opened the distance since the last check.
void Company::Went(const CompanyAsk &ask) {
  if (m_seen) {
    const float between = Apart(m_host, ask.ours);
    Opened(between - Apart(m_host, m_ours), m_oursWent, m_hostWent);
    Opened(Apart(ask.host, ask.ours) - between, m_hostWent, m_oursWent);
  }
  m_seen = true;
  m_host = ask.host;
  m_ours = ask.ours;
}

CompanyAnswer Company::Update(const CompanyAsk &ask, float now) {
  if (ask.quest)
    m_questAt = now;
  const float since = m_questAt < 0 || now < m_questAt ? kCompanyRemember + 1 : now - m_questAt;
  const bool quest = since <= kCompanyHold;
  const float metres = Apart(ask.host, ask.ours), up = std::abs(ask.host.z - ask.ours.z);
  const bool near = ask.known && metres <= kCompanyNear;
  if (!m_seen || Apart(ask.host, m_host) > 0.1f)
    m_movedAt = now;
  if (ask.known)
    Went(ask);
  const bool moving = ask.moving || (ask.carried && now - m_movedAt < 1.5f);
  m_taken = m_taken || moving;
  if (near && metres <= kCompanyTogether && up < kFloorUp) {
    m_hostWent = m_oursWent = 0;
    m_taken = moving;
  }
  if (near)
    m_left = ask.ours;
  // The host went, or its quest took it; else our V walked off by itself.
  const bool hostWent = m_hostWent >= m_oursWent;
  const bool stayed = Apart(ask.ours, m_left) <= kCompanyStayed;
  if (near && quest)
    m_with = true;
  else if (since > kCompanyRemember ||
           (ask.known && !near && (!hostWent || (!stayed && (!quest || metres > kCompanyLost)))))
    m_with = false;
  CompanyAnswer answer{.with = m_with && quest};
  answer.unseen = answer.with && near && AtPeace(ask.fights, ask.tier);
  const bool still = answer.with && ask.known && hostWent && !moving && !ask.busy;
  // In a fight of its own, a guest is left to it, but for a door that shut it in.
  const bool free = still && !ask.weFight;
  const bool between = std::ranges::any_of(
      ask.doors, [&](const proto::Vec3 &door) { return Between(door, ask.ours, ask.host); });
  const bool byUs = std::ranges::any_of(
      ask.doors, [&](const proto::Vec3 &door) { return Apart(door, ask.ours) <= kShutNear; });
  const bool upstairs = free && up >= kFloorUp && metres >= kFloorMetres;
  const bool away = free && metres >= kFarMetres;
  if (!upstairs && !away) {
    m_nearest = -1;
  } else if (m_nearest < 0 || metres < m_nearest - kComing) {
    m_nearest = metres;
    m_floorAt = m_farAt = -1;
  }
  const float shut = For(still && between && !ask.sees && metres >= kShutMetres, m_shutAt, now);
  const float shutFar = For(still && byUs && metres >= kShutFar, m_shutFarAt, now);
  const float floor = For(upstairs, m_floorAt, now), far = For(away, m_farAt, now);
  const bool again = m_fetchedAt < 0 || now < m_fetchedAt || now - m_fetchedAt >= kFetchAgain;
  if (again && (shut >= kShutSeconds || shutFar >= kShutFarSeconds ||
                floor >= (m_taken ? kFloorSeconds : kStairsSeconds) || far >= kFarSeconds)) {
    answer.fetch = true;
    m_fetchedAt = now;
    m_shutAt = m_shutFarAt = m_floorAt = m_farAt = -1;
  }
  return answer;
}

bool PeaceRefuses(const PeaceAsk &ask) {
  if (!ask.quest || ask.hostile)
    return ask.quest && ask.duel;
  return ask.duel || ask.quests || AtPeace(ask.fights, ask.tier);
}

bool StoryWheel(int ride, bool quest, bool drove) {
  const auto kind = static_cast<proto::TransitKind>(ride);
  return kind == proto::TransitKind::Ride || kind == proto::TransitKind::Scene || (quest && !drove);
}

} // namespace tandem::story
