#pragma once

// Where a copy of a vehicle another game runs may be put beside our V's own
// vehicle, or our V on foot (docs/architecture/vehicles.md, "A copy beside
// us"). A copy is a kinematic body: the engine pushes whatever it touches by
// the way it is moved over the step, as fast as that is. A bike's copy put
// 23.77 m on from our bonnet, its driver's word having jumped, hit our
// standing car at 433 m/s (wheels-shove-bike with the ramming off,
// 2026-12-27). So: never put inside, never moved into us faster than its
// owner's word goes. (A jump goes with its hold let go: VehicleMoves.reds.)
// Pure; metres, seconds, yaws in degrees (0: +Y, counter-clockwise).

#include "tandem/protocol.hpp"

namespace tandem::beside {
struct Box {
  proto::Vec3 at;
  float yaw{};
  float halfLength{}, halfWidth{};
};
enum class Kind { Car, Bike, Foot };
// As long as the bodies are, by where they touch in game: two cars nose to tail at
// 5.6 to 5.8 m between their middles, 0.6 to 0.8 before two of traffic::kHalfLength
// (pair-cars-ram, 2026-12-29). Not each vehicle's own size: the engine gives none
// that we read; a truck's is longer still. (Ramming's boxes, when a hit comes, stay
// the shorter ones it was proven with.)
inline constexpr float kCarLonger = 0.4f, kBikeLonger = 0.1f;
Box BoxOf(Kind kind, const proto::Vec3 &at, float yaw);

// The gap between two boxes seen from above (below 0: that deep in one
// another), and the way that parts them soonest, from `ours` to `it`. One
// above or below the other by kLevel is far.
inline constexpr float kLevel = 2.0f;
struct Apart {
  float gap{1e9f};
  float x{}, y{};
};
Apart Between(const Box &ours, const Box &it);

// Where a copy that is put there (its first place, a jump) goes: `it`, or
// kClear beside us when that is inside us or nearer.
inline constexpr float kClear = 0.3f;
proto::Vec3 Landing(const Box &ours, const Box &it);

// Where it goes this step from `is`, its owner's word being `it`. Not within
// kNear of us, now or then: there. Else at `told` m/s and kOver at most, and
// not into us: up to contact (0.8 m in by the bodies, the engine parted the two at
// 14 to 20 m/s). So a slow push is felt by the push its driver's game tells alone.
// One that stands
// is not moved by us, whoever drives into it.
inline constexpr float kNear = 1.0f;
inline constexpr float kOver = 2.0f;
// ... but a graze of their sides is no contact: the boxes are this much too wide, or a
// copy that goes by is stopped at our nose.
inline constexpr float kAcross = 0.15f;
proto::Vec3 Step(const Box &ours, const proto::Vec3 &is, const Box &it, float told, float seconds);

// Before its place jumps, a copy leaves what it touches: a jump takes the
// engine's body from where it stood, so whatever touches it there is hit by the
// whole way in a frame. Of 38 jumps in five recordings every one begun
// against our car threw it (40 to 50 m/s), and one that passed right through it
// from 6 m off did nothing (2026-12-27 and 28; letting go of its hold did not
// help). `apart`: kApart clear of `ours`, and of where that is kLag later (the
// hit came 52 to 59 ms after the jump was asked for: the body is there until
// then), it may jump. Else `at`, its next step
// straight away from us, faster than we follow (`going`, m/s) and than it is
// `told`, but no faster than that: moving off, it pushes nobody of ours.
// 0.8 m clear, a bike's jump past us (lying on its side, longer than its box) still
// gave 41 m/s (wheels-copy-jumps, 2026-12-29).
inline constexpr float kApart = 1.5f;
inline constexpr float kLag = 0.1f;
struct Leaving {
  bool apart{};
  proto::Vec3 at;
};
Leaving Leave(const Box &ours, float going, const Box &is, float told, float seconds);

// How fast its owner's word goes, from how far it went this step; a jump of
// the word is no speed: it grows by kGain m/s a second at most. `known`: a
// speed was read before (else this one, kFirst at most).
inline constexpr float kGain = 30.0f;
inline constexpr float kFirst = 60.0f;
float Told(float before, bool known, float went, float seconds);

// How it is turned this step, near us: no faster than kTurn (rad/s; a car turns
// at 1.5, a bike at 3 at most). Turned about in a frame as its owner's word
// jumps, its corner went at 250 m/s.
inline constexpr float kTurn = 3.0f;
proto::Quat Turned(const proto::Quat &is, const proto::Quat &said, float seconds);

// The push we tell its driver's game our car gave it, of the engine's `impact`
// (VehicleBumpEvent.impactVelocityChange). That is what the bump would change a
// free body of its mass by, but the copy is held, and gives way to nothing: 32.5
// m/s for a bike at 12 whose touch changed our car by 6.6 (wheels-copy-jumps,
// 2026-12-27). Two bodies that meet change by their closing speed at most:
// ours and `told`, and kSpring of it for a bounce.
inline constexpr float kSpring = 0.2f;
float Push(float impact, float ours, float told);

// Our car's speed changed by `change` in a step, from `before` to `after`, a copy
// that went at `told` at most having just been by it. How much of that no two
// that meet give each other, 0 within kRoom of it: over their closing speed,
// or faster than either came (4.4 to 14.7 m/s by one that came at 9.4,
// pair-cars-ram 2026-12-29). Our car that loses speed is never over the second:
// it may have met a wall. Taken back to what a fair hit leaves: what it went, or
// kShare of their meeting (a bike's kBikeShare), no less.
inline constexpr float kRoom = 3.0f;
inline constexpr float kShare = 0.5f, kBikeShare = 0.15f;
float Over(float change, float before, float after, float told, bool bike = false);
} // namespace tandem::beside
