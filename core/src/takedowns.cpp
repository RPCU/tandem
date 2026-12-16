#include "tandem/takedowns.hpp"

namespace tandem::takedowns {
std::string KindName(std::int32_t kind) {
  switch (kind) {
  case kGrab:
    return "grab";
  case kRelease:
    return "release";
  case kTakedown:
    return "takedown";
  case kKnockout:
    return "knockout";
  case kAnimate:
    return "animate";
  case kFinisher:
    return "finisher";
  case kPickUp:
    return "pick up";
  case kDrop:
    return "drop";
  case kThrow:
    return "throw";
  case kDispose:
    return "dispose";
  default:
    return "action " + std::to_string(kind);
  }
}

namespace {
bool Animates(std::int32_t kind) {
  return kind == kTakedown || kind == kKnockout || kind == kAnimate || kind == kFinisher;
}
} // namespace

std::int32_t GuestHold(std::int32_t kind) {
  if (kind == kPickUp)
    return 2;
  if (kind == kGrab)
    return 1;
  if (kind == kFinisher)
    return 4;
  if (Animates(kind) || kind == kThrow || kind == kDispose)
    return 3;
  return 0;
}

std::int32_t HostHold(std::int32_t kind) {
  if (kind == kGrab)
    return 1;
  if (Animates(kind))
    return kind == kFinisher ? 4 : 3;
  if (kind == kPickUp)
    return 2;
  return 0;
}

float HostHoldFor(std::int32_t kind) {
  if (!Animates(kind))
    return 0.0f;
  return kind == kFinisher ? 5.0f : 4.0f;
}

std::int32_t Early(bool body, bool puppet, bool heldByOther, std::int32_t kind, bool dead,
                   bool defeated, bool unconscious) {
  if (!body || !puppet)
    return 1;
  if (heldByOther && kind != kRelease)
    return 2;
  if (kind == kGrab && (dead || defeated || unconscious))
    return 1;
  if (Animates(kind) && dead)
    return 1;
  return 0;
}

bool NeedsReach(std::int32_t kind) { return kind == kGrab || kind == kPickUp; }

std::int32_t Late(std::int32_t kind, bool finisherHolds, bool dead, bool defeated, bool unconscious,
                  bool held, bool heldByThem) {
  if (kind == kFinisher && !finisherHolds)
    return 3;
  // Only a body (or one they are holding) is carried.
  if (kind == kPickUp && !dead && !defeated && !unconscious && !held)
    return 3;
  if ((kind == kDrop || kind == kThrow) && (!held || !heldByThem))
    return 4;
  return 0;
}

bool NeedsScene(std::int32_t kind) {
  return kind != kRelease && kind != kDrop && kind != kThrow && kind != kDispose;
}

bool VoidWhenLate(std::int32_t kind) {
  return kind != kRelease && kind != kDrop && kind != kThrow && kind != kDispose;
}
} // namespace tandem::takedowns
