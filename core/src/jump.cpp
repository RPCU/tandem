#include "tandem/jump.hpp"

#include <cmath>
#include <utility>

namespace tandem::travel {
void TakenFar::Taken(const Place &at) {
  m_taken = at;
  m_said.reset();
}

std::optional<TakenFar::Place> TakenFar::Loading(bool loading) {
  if (!loading || !m_taken)
    return std::nullopt;
  m_said = std::exchange(m_taken, std::nullopt);
  return m_said;
}

bool TakenFar::Stands(const proto::Vec3 &at) {
  const auto said = std::exchange(m_said, std::nullopt);
  m_taken.reset();
  if (!said)
    return true;
  const auto &there = said->position;
  return !(std::hypot(at.x - there.x, at.y - there.y, at.z - there.z) <= kThereM);
}

Along GoesAlong(const AlongAsk &ask) {
  if (!ask.taken || !ask.grouped || ask.beside > kBesideSeconds)
    return Along::Offered;
  if (ask.gateBetween)
    return Along::Gated;
  if (ask.gateMayLie && ask.hostLoads)
    return Along::Waits;
  return ask.locked ? Along::Offered : Along::Goes;
}

std::int32_t JoinAgainIn(float since) {
  if (since < 0.f || since >= kJoinAgainS)
    return 0;
  return static_cast<std::int32_t>(std::ceil(kJoinAgainS - since));
}

JoinHow HowToJoin(const JoinAsk &ask) {
  if (ask.fights)
    return JoinHow::Fights;
  if (ask.hunted)
    return JoinHow::Hunted;
  if (JoinAgainIn(ask.since) > 0)
    return JoinHow::Again;
  // Where a quest shut the doors behind them, nobody walks in after them.
  if (!ask.guarded || ask.lockedIn)
    return JoinHow::Beside;
  const bool nearby = ask.pointToThem >= 0.f && ask.pointToThem <= kNearbyM &&
                      ask.pointToThem + kNearerM <= ask.usToThem;
  return nearby ? JoinHow::Nearby : JoinHow::OnFoot;
}
} // namespace tandem::travel
