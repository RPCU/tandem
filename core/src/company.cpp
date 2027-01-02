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
bool AtPeace(bool fights, int tier) { return !fights || tier >= 3; }
} // namespace

CompanyAnswer Company::Update(const CompanyAsk &ask, float now) {
  if (ask.quest)
    m_questAt = now;
  const bool quest = m_questAt >= 0 && now >= m_questAt && now - m_questAt <= kCompanyHold;
  const bool known = ask.metres >= 0;
  if (!quest || (known && ask.metres > kCompanyLost))
    m_with = false;
  else if (known && ask.metres <= kCompanyNear)
    m_with = true;
  CompanyAnswer answer{.with = m_with};
  answer.unseen = m_with && known && AtPeace(ask.fights, ask.tier);
  const bool still = m_with && known && !ask.moving && !ask.busy;
  // In a fight of its own beyond a few steps, a guest is left to it, but for a
  // door that shut it in.
  const bool free = still && !ask.weFight;
  const float shut = For(still && ask.shut && ask.metres >= kShutMetres, m_shutAt, now);
  const float floor =
      For(free && std::abs(ask.up) >= kFloorUp && ask.metres >= kFloorMetres, m_floorAt, now);
  const float far = For(free && ask.metres >= kFarMetres, m_farAt, now);
  const bool again = m_fetchedAt < 0 || now < m_fetchedAt || now - m_fetchedAt >= kFetchAgain;
  if (again && (shut >= kShutSeconds || floor >= kFloorSeconds || far >= kFarSeconds)) {
    answer.fetch = true;
    m_fetchedAt = now;
    m_shutAt = m_floorAt = m_farAt = -1;
  }
  return answer;
}

bool PeaceRefuses(bool quest, bool fights, int tier, bool hostile) {
  return quest && AtPeace(fights, tier) && !hostile;
}

} // namespace tandem::story
