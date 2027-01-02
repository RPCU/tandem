#pragma once

// Who rides a lift, on every game (docs/architecture/devices.md, "Riding a
// lift"). Each game runs its own copy of a cabin; the others' Vs and the NPCs
// they run come as positions, drawn a moment late. Drawn where the stream
// says, a rider sank in or hung over our cabin by that moment's way, or by
// floors when the two cabins were apart. Here a body seen to ride stands in
// OUR cabin, at its own height over the cabin's floor.
//
// Platform-independent: fed by plugin/src/lift_natives.cpp, tested by
// tests/lifts_test.cpp.

#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::lifts {
// gamePlatformMovementState, as the game keeps it.
enum class Movement : std::int32_t { Stopped = 0, Paused = 1, Up = 2, Down = 3 };

struct Cabin {
  proto::Vec3 at; // its floor's middle: the moving platform's own place
  Movement movement{};
};

inline constexpr float kAboard = 3.f;   // m flat from the cabin's middle: inside
inline constexpr float kBeside = 6.5f;  // m flat: on its landing
inline constexpr float kFloor = 1.5f;   // m: as high as the cabin's floor
inline constexpr float kFarApart = 8.f; // m: two cabins this far apart are followed no more

bool Inside(const Cabin &cabin, const proto::Vec3 &at);
bool Beside(const Cabin &cabin, const proto::Vec3 &at);

// One body at one lift, tick after tick.
class Rider {
public:
  struct Seen {
    proto::Vec3 at; // where its stream draws it now
    bool inLift{};  // its V's game says: in a moving lift (movement::kMoveElevator)
    bool air{};     // jumping, falling: its height is its own
  };
  // How much higher (lower: negative) than its stream the body is drawn.
  // `dt`: seconds since the last call.
  float Step(const Cabin &cabin, const Seen &seen, float dt);

  bool Rides() const { return m_rides; }
  // Nothing left to do for it: not riding, drawn where its stream says.
  bool Idle() const { return !m_rides && m_weight <= 0.f; }

  static constexpr float kLeaves = 0.05f; // m along the cabin's way: it goes with it
  static constexpr float kSteady = 0.15f; // m/s: standing on a floor
  static constexpr float kEase = 0.25f;   // s from the stream onto the cabin, and back
  static constexpr float kArrived = 0.1f; // m
  static constexpr float kStands = 1.f;   // s on a floor our cabin is not at: let go

private:
  bool m_seen{}, m_known{}, m_rides{};
  float m_lastZ{};
  float m_offset{}; // its height over the cabin's floor, as it stood in it
  float m_restZ{};  // its height as it last stood there
  float m_still{};  // s it has stood still since it rides
  float m_carry{};
  float m_weight{};
};

// Whether a lift about to leave waits for another V beside it: a moment for
// one that stands there, longer for one that comes nearer. `waited`: seconds
// so far; `nearing`: m/s toward the cabin.
inline constexpr float kWaitStanding = 2.f, kWaitComing = 6.f, kComing = 0.5f;
bool Waits(float nearing, float waited);

// A lift of the host's whose floor changed with no ride: put there (a quest's
// teleport). Every copy is put there too: ridden there, the copies were still
// on their way at the host's next move, and stayed floors apart for the rest
// of the scene (Konpeki, 2027-01-01).
inline bool Jumped(std::int32_t movement, std::int32_t lastFloor, std::int32_t floor) {
  return movement == 0 && lastFloor >= 0 && floor >= 0 && lastFloor != floor;
}

// Whether our copy is on its way, its state no failure to become what the
// host has: looked at again once it stands.
inline bool OnItsWay(std::int32_t movement) { return movement == 2 || movement == 3; }
} // namespace tandem::lifts
