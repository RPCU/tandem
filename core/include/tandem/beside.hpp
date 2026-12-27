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
// no deeper than kPress: it touches, it does not come in. One that stands
// is not moved by us, whoever drives into it.
inline constexpr float kNear = 1.0f;
inline constexpr float kOver = 2.0f;
inline constexpr float kPress = 0.15f;
proto::Vec3 Step(const Box &ours, const proto::Vec3 &is, const Box &it, float told, float seconds);

// How fast its owner's word goes, from how far it went this step; a jump of
// the word is no speed: it grows by kGain m/s a second at most. `known`: a
// speed was read before (else this one, kFirst at most).
inline constexpr float kGain = 30.0f;
inline constexpr float kFirst = 60.0f;
float Told(float before, bool known, float went, float seconds);
} // namespace tandem::beside
