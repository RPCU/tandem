#include "tandem/summons.hpp"

namespace tandem::summons {
Step OursStep(bool saidMoving, bool enRoute, bool arrival, float speed, float still, bool checkDue,
              float fromSaid) {
  const bool rolling = speed > kMoveSpeed;
  if (arrival) {
    // Arrived: said where it stands, once it does.
    if (!rolling)
      return Step::Arrived;
    // Said parked where it jolts: not driving in (a second end 0.4 s after
    // its arrival, 0.11 m on, said driving in; garage-summon-host
    // 2026-12-01). Said once it stands.
    if (!saidMoving && speed <= kJoltSpeed && fromSaid <= kMovedFar)
      return Step::Keep;
    return saidMoving ? Step::Stream : Step::Moving;
  }
  // Still by its speed alone: the summon can stay en route on a car stuck
  // on its way (41 m off, not moving, garage-summon-host 2026-11-28).
  const bool driving = (enRoute && still < kStuckSeconds) || rolling;
  if (!saidMoving) {
    // Said parked: driving in again once it has left where it was said (a
    // car that just arrived jolts as it settles: said driving in 65 ms
    // after its arrival, 0.4 mm on, garage-summon-host 2026-11-29).
    if (driving && fromSaid > kMovedFar)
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
