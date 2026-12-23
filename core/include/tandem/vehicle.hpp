#pragma once

// A remote driver's car: its recent states, and where to draw the copy now.
// Drawn in the past by the driver's own delay (the same as their body, so
// the driver stays in the seat), on a cubic through the two states around
// that moment and their velocities; its orientation on a cubic too, through
// the two states and the slopes their neighbours give (the turning speed
// runs on through each state instead of stepping there); short gaps are
// extrapolated along the velocity and turning on as it turned (500 ms, as
// docs/architecture/smoothing.md says for vehicles), then the car holds; a
// correction after a gap settles with the velocity and turning the copy
// had, its pace changing smoothly (Settle): no jump, no step of its speed.
//
// And whose wheel it is (docs/architecture/garage.md): who may drive a
// partner's car.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <deque>
#include <optional>

namespace tandem::sync {
struct VehicleView {
  bool valid{};
  proto::Vec3 position;
  proto::Quat orientation;
  proto::Vec3 velocity;
  bool extrapolated{};
};

// May a partner take the wheel of `owner`'s car? Its owner's word
// (proto::CarLend; Crew when it said none), whether the owner sits in that
// car now, and whether the owner is still in the session (a car whose owner
// left is no one's: nobody drives it off).
struct DriveAsk {
  proto::Lend lend{proto::Lend::Crew};
  bool ownerAboard{};
  bool ownerInSession{};
};
bool MayDrive(const DriveAsk &ask);

// The moment a remote car is drawn at, frame after frame: it runs with our
// own clock and moves toward the target (the host clock less the delay) by
// at most a tenth of the time that passed, so a step of the clock estimate or
// of the delay is spread over frames instead of moving the car at once (at
// 20 m/s a car moves 2 cm a millisecond: under a passenger's camera a 10 ms
// step was a 20 cm jolt). A target farther than kSnapUs is taken at once.
class RenderClock {
public:
  static constexpr std::uint64_t kSnapUs = 250'000;
  static constexpr double kSlew = 0.1;

  std::uint64_t At(std::uint64_t localUs, std::uint64_t targetUs);

private:
  std::uint64_t m_localUs{};
  double m_renderUs{};
  bool m_have{};
};

class VehicleTrack {
public:
  static constexpr std::uint64_t kExtrapolateUs = 500'000;
  static constexpr std::size_t kMaxSamples = 32;
  static constexpr float kMaxBlendM = 5.f;  // a bigger correction is a snap
  static constexpr float kBlendSpeed = 6.f; // m/s at most
  // A correction settles with its own velocity, carried on from the moment
  // it began (the copy's speed never steps), speeding up and slowing down
  // by kSettleAccel at most, toward kSettleSeconds' pace: the exponential
  // fade it replaces moved at up to kBlendSpeed from its first frame, a
  // 6 m/s step in one frame (a passenger's jolt: 389 m/s2, ride pass 2,
  // 2026-12-23).
  static constexpr float kSettleAccel = 15.f; // m/s2
  static constexpr float kSettleSeconds = 0.25f;
  // The same for its orientation (rad/s, rad/s2).
  static constexpr float kTurnSettleRate = 1.f;
  static constexpr float kTurnSettleAccel = 4.f;
  // Longer between two states, or a bigger turn (a teleport, a crash's
  // spin): their orientation is slerped, not on the cubic.
  static constexpr float kCubicSpanS = 0.3f;
  static constexpr float kCubicTurnRad = 0.5f;

  void Push(const proto::VehicleState &state);
  // Where the car is drawn at `renderUs` (host clock, the body's delay
  // applied). Called once a frame: it fades corrections as time goes.
  VehicleView At(std::uint64_t renderUs);
  // The same, the moment smoothed (RenderClock): `targetUs` on the host
  // clock, `localUs` our own clock now.
  VehicleView Draw(std::uint64_t localUs, std::uint64_t targetUs) {
    return At(m_clock.At(localUs, targetUs));
  }
  bool Empty() const { return m_samples.empty(); }
  // (tests) Drawn as before 0.4.1: the orientation slerped between the two
  // states, a correction faded exponentially (Fade): a drive measured both
  // ways (tests/vehicle_drive_test.cpp).
  void SetAsBefore(bool on) { m_asBefore = on; }

private:
  std::deque<proto::VehicleState> m_samples;
  std::uint32_t m_lastSeq{};
  bool m_haveSeq{};
  std::uint64_t m_lastRenderUs{};
  proto::Vec3 m_offset{};
  proto::Vec3 m_offsetVelocity{};
  // The guess's turning (rad/s, world axes), and the orientation's own
  // correction as a rotation vector, with its rate.
  proto::Vec3 m_guessSpin{};
  proto::Vec3 m_turnOffset{};
  proto::Vec3 m_turnRate{};
  std::optional<proto::VehicleState> m_guess;
  RenderClock m_clock;
  bool m_asBefore{};
};
} // namespace tandem::sync
