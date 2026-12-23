#pragma once

// A remote driver's car: its recent states, and where to draw the copy now.
// Drawn in the past as far as its own stream needs (kDelaySlew), on a
// cubic through the two states around that moment and their velocities;
// short gaps are extrapolated along the velocity (500 ms, as docs/architecture/smoothing.md says
// for vehicles), then the car holds; a correction after a gap fades out, as for a body.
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
  // A car is drawn as far back as its own stream needs (a sync::Track fed
  // with its states: transit, their interval, twice the jitter, an interval
  // more on loss, at most Track::kMaxDelayUs), never less than its driver's
  // body. The delay moves by at most kDelaySlew of the time passing, either
  // way: the copy's speed is that much off meanwhile (a body's grows at
  // Track::kDelayGrow, 10 %: a car 10 % slow is seen). Twice as much is a
  // change of speed one may see; half, twice as long extrapolated before
  // the delay holds the next state.
  static constexpr double kDelaySlew = 0.03;
  static constexpr std::size_t kMaxSamples = 32;
  static constexpr float kMaxBlendM = 5.f;  // a bigger correction is a snap
  static constexpr float kBlendSpeed = 6.f; // m/s at most

  void Push(const proto::VehicleState &state);
  // Where the car is drawn at `renderUs` (host clock, the car's delay
  // applied). Called once a frame: it fades corrections as time goes.
  VehicleView At(std::uint64_t renderUs);
  // The same, the moment smoothed (RenderClock): `targetUs` on the host
  // clock, `localUs` our own clock now.
  VehicleView Draw(std::uint64_t localUs, std::uint64_t targetUs) {
    return At(m_clock.At(localUs, targetUs));
  }
  bool Empty() const { return m_samples.empty(); }

  // What the last At drew from (the ride record, plugin/src/ride_record.cpp):
  // the moment, the newest state's stamp, how many states lie past the
  // moment, the branch (Branch) and the fading correction's size.
  enum class Branch : std::uint8_t { None, First, Cubic, Chord, Along, Held };
  struct Trace {
    std::uint64_t renderUs{};
    std::uint64_t newestUs{};
    std::uint32_t ahead{};
    Branch branch{Branch::None};
    float offsetM{};
  };
  const Trace &LastTrace() const { return m_trace; }

private:
  Trace m_trace;
  std::deque<proto::VehicleState> m_samples;
  std::uint32_t m_lastSeq{};
  bool m_haveSeq{};
  std::uint64_t m_lastRenderUs{};
  proto::Vec3 m_offset{};
  std::optional<proto::VehicleState> m_guess;
  RenderClock m_clock;
};
} // namespace tandem::sync
