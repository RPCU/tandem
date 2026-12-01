#pragma once

// Our summoned car's word (docs/architecture/garage.md, "Summoned cars"):
// what Summons.reds says of the car our garage summoned, tick by tick, once
// its car is found and is the one said (TandemSummonRules,
// SummonsNatives.reds). Speeds m/s, times the script's seconds.

#include <cstdint>

namespace tandem::summons {
// It moves above kMoveSpeed; at rest at or below kRestSpeed (its still time
// counts from then).
inline constexpr float kMoveSpeed = 0.5f;
inline constexpr float kRestSpeed = 0.3f;
// Still this long, said moving: parked where it stands (en route,
// kStuckSeconds: a summon pauses on its way, or is stuck there).
inline constexpr float kStillSeconds = 1.f;
inline constexpr float kStuckSeconds = 3.f;
// At rest, said parked: checked this often, said again once this still and
// kMovedFar from where it was said (we drove it and got out, it was pushed).
// Said parked, it is said driving in again only kMovedFar from there.
inline constexpr float kRestCheck = 0.5f;
inline constexpr float kMovedFar = 1.f;
// A car said parked that ends a summon this slowly, where it was said, only
// jolts as it settles (0.9 m/s, garage-summon-host 2026-12-01); faster, it
// drives in.
inline constexpr float kJoltSpeed = 2.f;

enum class Step : std::int32_t {
  Keep = 0,    // nothing to say
  Stream = 1,  // driving in: its transform for the copies
  Moving = 2,  // said driving in now
  Parked = 3,  // said parked where it stands (its last transform first, if it drove)
  Stuck = 4,   // Parked, the summon still en route
  Arrived = 5, // the summon's end: parked there, honked and flashed on every copy
};

// saidMoving: our last word; enRoute: the game's summon state (EnRoute);
// arrival: its summon ended (Arrived, AlreadySummoned) this tick, or earlier
// while it still rolled; still: seconds at rest; checkDue: kRestCheck since
// the last check; fromSaid: metres from where it was said.
//
// An arrival said while the car still rolls is said once it stands: the
// engine ends the summon before the car stops, and the copies parked 6.5 m
// short of it (garage-summon-host, 2026-11-29). One on a car said parked
// that only jolts where it was said (kMovedFar) waits the same way, said
// parked: never driving in.
Step OursStep(bool saidMoving, bool enRoute, bool arrival, float speed, float still, bool checkDue,
              float fromSaid);
// The arrival still to say after `step`.
bool ArrivalPending(bool arrival, Step step);
} // namespace tandem::summons
