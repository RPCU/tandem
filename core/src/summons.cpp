#include "tandem/summons.hpp"

namespace tandem::summons {
Step OursStep(bool saidMoving, bool enRoute, bool arrival, float speed, float still, bool checkDue,
              float fromSaid) {
  const bool rolling = speed > kMoveSpeed;
  if (arrival) {
    // Arrived: said where it stands, once it does.
    if (!rolling)
      return Step::Arrived;
    return saidMoving ? Step::Stream : Step::Moving;
  }
  // Still by its speed alone: the summon can stay en route on a car stuck
  // on its way (41 m off, not moving, garage-summon-host 2026-11-28).
  const bool driving = (enRoute && still < kStuckSeconds) || rolling;
  if (!saidMoving) {
    if (driving)
      return Step::Moving;
    if (checkDue && still >= kRestCheck && fromSaid > kMovedFar)
      return Step::Parked;
    return Step::Keep;
  }
  if (still >= (enRoute ? kStuckSeconds : kStillSeconds))
    return enRoute ? Step::Stuck : Step::Parked;
  return Step::Stream;
}

bool ArrivalPending(bool arrival, Step step) { return arrival && step != Step::Arrived; }
} // namespace tandem::summons
