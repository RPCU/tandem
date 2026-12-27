#pragma once

// A partner's car, or bike, our car runs into (docs/architecture/
// vehicle-combat.md, "Two players' cars"). Its copy here is held where its
// driver's game says, with no weight: a wall. Just before our car touches it
// the copy gets its weight back, moved still by its driver's stream, so the
// engine works the hit out between two cars; then it is left to its physics
// for a moment and led back to its driver's word, whose game has had the hit
// by then: its own contact with our car's copy, topped up by the push we
// tell it (vehiclecombat::BumpLedger). Both games do this, each for the
// other's car: who sits in either is hurt or thrown by their own game alone.
// Only a car our own V drives frees one; never the one our V rides in.
// Pure: the script (VehicleMoves.reds, Ramming) reads the bodies into these.

#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::ramming {
struct Body {
  proto::Vec3 at;
  proto::Vec3 velocity;
  float yaw{}; // degrees, 0: +Y, counter-clockwise
};

// Our car touches theirs within kAhead at these speeds, closing on it at
// kRam or more where they touch: a car's box each (its size not read), kNear
// apart. A graze, or two side by side or in a row, closes slower: never.
inline constexpr float kAhead = 0.35f;
inline constexpr float kRam = 2.5f;
inline constexpr float kNear = 0.3f;
bool Rams(const Body &ours, const Body &theirs);

enum class Phase : std::int32_t {
  Held = 0,  // where its driver says, no weight
  Loose = 1, // there too, with its weight: about to be hit
  Free = 2,  // hit: its physics' own
  Back = 3,  // led back to its driver's word, its weight still on
};
// How long it stays loose with no hit coming, and free after one (a bike
// less: nobody holds it up here).
inline constexpr float kLooseFor = 0.25f;
inline constexpr float kFreeFor = 0.6f;
inline constexpr float kBikeFreeFor = 0.35f;
// Led back over kBackLeast, longer from farther off (`off`, m): pulled at
// kPull m/s at most. Faster, it was drawn back into the car that had hit it,
// a second hit of the one (two games 0.25 s apart, ramming_test.cpp).
inline constexpr float kBackLeast = 0.7f;
inline constexpr float kBackMost = 4.0f;
inline constexpr float kPull = 1.5f;
float BackFor(float off);
// Farther than this from its driver's word it is put there, as any copy.
inline constexpr float kLost = 12.0f;
// `since`: seconds in this phase (Loose: since a hit was last coming).
Phase Next(Phase phase, bool rams, bool hit, bool bike, float since, float off);

// Loose or on its way back, it was hit: its speed is not the one its last
// move gave it (level: its suspension's rise and fall is none).
inline constexpr float kHit = 1.5f;
bool Hit(const proto::Vec3 &given, const proto::Vec3 &has);

// The share of the way still off its driver's word, `since` seconds into the
// way back from `off` m: 1 at first, 0 at its end, no jolt at either.
float Left(float since, float off);
// Its turn on the way back: `off`, its turn from the driver's word as the
// way back began (Off), `left` of it kept.
proto::Quat Off(const proto::Quat &is, const proto::Quat &said);
proto::Quat Led(const proto::Quat &off, const proto::Quat &said, float left);
} // namespace tandem::ramming
