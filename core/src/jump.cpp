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
} // namespace tandem::travel
