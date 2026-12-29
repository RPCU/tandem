#include "tandem/moves.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::moves {
std::int32_t Path(std::string_view mode, bool canMove, bool canHold) {
  const bool off = mode != "kinematic" && mode != "velocity";
  const bool hold = mode == "kinematic";
  const bool can = !off && canMove && (!hold || canHold);
  return (can ? kPathMoved : 0) | (can && hold ? kPathHold : 0) | (off ? kPathOff : 0);
}

Stall StallStep(float asked, float went, float gap, std::int32_t stalls, bool woken) {
  Stall out{.stalls = stalls};
  if (!(asked > kAsked))
    return out;
  if (went < kFollowShare * asked && gap > kStallGap) {
    out.stalls += 1;
    out.wake = out.stalls == kWake && !woken;
    if (out.stalls >= kGiveUp) {
      out.giveUp = true;
      out.stalls = 0;
    }
  } else {
    out.stalls = 0;
    out.followed = true;
  }
  return out;
}

bool StallSaid(std::int32_t stalledBodies) { return stalledBodies <= kStallsSaid; }

bool PathFails(std::int32_t stalledBodies, std::int32_t followed) {
  return stalledBodies >= kStallsSaid && followed == 0;
}

bool ErrorWindow(float errorAt, float now) { return now - errorAt >= kErrorWindow; }

bool Same(bool first, float dx, float dy, float dz, float dot) {
  return !first && std::abs(dx) < kSameAt && std::abs(dy) < kSameAt && std::abs(dz) < kSameAt &&
         std::abs(dot) > kSameTurn;
}

bool StaysAtRest(bool same, bool rested, float gap) { return same && rested && gap < kRestGap; }

bool MayHold(bool hold, bool teleportOnly) { return hold && !teleportOnly; }
bool HoldLost(bool held, std::int32_t state) {
  return held && state >= 0 && (static_cast<std::uint32_t>(state) & kDrivenKinematically) == 0;
}

bool MovesKinematic(bool kinematic, bool hold, bool held, bool teleportOnly, bool first,
                    float gap) {
  return kinematic && (!hold || held) && !teleportOnly && !first && gap <= kSnap;
}

float MoveStep(float step) { return std::clamp(step, kStepMin, kStepMax); }

float MoveSeconds(float seconds, float distance, float realStep, float rate) {
  if (seconds > 0.f && std::isfinite(rate) && std::isfinite(realStep) && rate > 0.f &&
      realStep > 0.f) {
    const float theirs = std::min(rate, 1.f) * realStep;
    if (seconds < kRateSlack * theirs)
      seconds = theirs;
  }
  if (!std::isfinite(distance) || !(seconds > 0.f) || distance < kMoveSpeedCap * seconds)
    return seconds;
  if (!std::isfinite(realStep) || !(realStep > 0.f) || distance >= kMoveSpeedCap * realStep)
    return seconds;
  return distance / kMoveSpeedCap;
}

std::int32_t SnapReason(bool first, bool kinematic, bool teleportOnly, bool hold, bool held) {
  if (first)
    return 0;
  if (!kinematic)
    return 1;
  if (teleportOnly)
    return 2;
  if (hold && !held)
    return 3;
  return 4;
}

bool StillHeld(bool held, float at, float now) { return held && now - at <= kHeldFor && now >= at; }

bool RideTeleports(bool holdOff, std::int32_t waiting, std::int32_t frames) {
  return holdOff || waiting == 0 || frames % 2 != 0;
}

float CatchUp::Lag(bool continued, float step) {
  if (!continued)
    t = 0.f;
  else
    t = std::min(t + (std::isfinite(step) && step > 0.f ? step : 0.f), kCatchUpS);
  const float u = t / kCatchUpS;
  return 1.f - u * u * (3.f - 2.f * u);
}

void LastSent::Early(std::uint64_t car, const float p[3], const float r[4]) {
  hash = car;
  early = true;
  std::copy(p, p + 3, at);
  std::copy(r, r + 4, q);
}

bool LastSent::Script(std::uint64_t car, std::uint64_t asked, const float p[3], const float r[4]) {
  if (car == 0 || (car != asked && car != hash))
    return false;
  Early(car, p, r);
  early = false;
  return true;
}
} // namespace tandem::moves
