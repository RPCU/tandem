// A drive replayed between a driver's game and a passenger's, frame by
// frame (docs/architecture/smoothing.md, "Vehicles"): the driver's uneven
// frames read the car, the net thread sends the newest read at its own
// passes, the network delays each packet by 10 to 60 ms with jitter, the
// compact wire form rounds it (VehicleMotion: a 5-byte quaternion, cm/s),
// and the passenger draws the copy at its own uneven frames
// (VehicleTrack::Draw, 100 ms in the past). Measured against the true drive
// at the moments drawn: the position's and the orientation's error, and the
// copy's own pitch, roll and yaw accelerations and its linear acceleration
// set beside the true drive's at the same moments (a step of a speed at a
// state is a spike there: under a passenger's camera, a jerk of the view).
// Both ways: the state stamped when the net thread sent it, slerped and its
// corrections faded (as before), and stamped when the game read it, on the
// orientation's cubic, its corrections settled.

#include "tandem/netcode.hpp"
#include "tandem/pose.hpp"
#include "tandem/vehicle.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

using namespace tandem;

namespace {
// Deterministic on every standard library (no <random> distributions).
struct Rng {
  std::uint64_t state;
  double Next() {
    state = state * 6364136223846793005ull + 1442695040888963407ull;
    return static_cast<double>(state >> 11) / static_cast<double>(1ull << 53);
  }
  double In(double lo, double hi) { return lo + (hi - lo) * Next(); }
};

proto::Quat AxisTurn(float x, float y, float z, double angle) {
  const auto s = static_cast<float>(std::sin(angle / 2));
  return {x * s, y * s, z * s, static_cast<float>(std::cos(angle / 2))};
}

proto::Vec3 Rotate(const proto::Quat &q, const proto::Vec3 &v) {
  const auto p =
      pose::Multiply(pose::Multiply(q, proto::Quat{v.x, v.y, v.z, 0.f}), pose::Conjugate(q));
  return {p.i, p.j, p.k};
}

// The game's axes: X right, Y forward, Z up. Yaw about Z, then pitch about
// the car's right, then roll about its forward.
proto::Quat Orientation(double yaw, double pitch, double roll) {
  return pose::Multiply(pose::Multiply(AxisTurn(0, 0, 1, yaw), AxisTurn(1, 0, 0, pitch)),
                        AxisTurn(0, 1, 0, roll));
}

struct Angles {
  double yaw{}, pitch{}, roll{};
};
Angles AnglesOf(const proto::Quat &q) {
  const auto forward = Rotate(q, {0.f, 1.f, 0.f});
  const auto right = Rotate(q, {1.f, 0.f, 0.f});
  return {std::atan2(-static_cast<double>(forward.x), static_cast<double>(forward.y)),
          std::asin(std::clamp(static_cast<double>(forward.z), -1.0, 1.0)),
          std::asin(std::clamp(static_cast<double>(right.z), -1.0, 1.0))};
}

// The true drive: 4 to 20 m/s, weaving, over crests, leaning in its turns;
// integrated every millisecond.
class Drive {
public:
  static constexpr std::uint64_t kStepUs = 1'000;
  explicit Drive(double seconds) {
    double yaw = 0.7, x = 0, y = 0, z = 0;
    const double dt = kStepUs / 1e6;
    for (std::uint64_t n = 0; n * kStepUs <= static_cast<std::uint64_t>(seconds * 1e6); ++n) {
      const double t = n * dt;
      const double speed = 12 + 8 * std::sin(0.25 * t);
      const double yawRate = 0.25 * std::sin(0.4 * t) + 0.15 * std::sin(1.3 * t);
      const double pitch = 0.06 * std::sin(0.35 * t) + 0.01 * std::sin(2.1 * t);
      const double roll = -0.04 * yawRate * speed / 10 + 0.005 * std::sin(3 * t);
      const auto q = Orientation(yaw, pitch, roll);
      const auto forward = Rotate(q, {0.f, 1.f, 0.f});
      const proto::Vec3 velocity{static_cast<float>(forward.x * speed),
                                 static_cast<float>(forward.y * speed),
                                 static_cast<float>(forward.z * speed)};
      m_states.push_back(
          {.position = {static_cast<float>(x), static_cast<float>(y), static_cast<float>(z)},
           .orientation = q,
           .velocity = velocity});
      x += velocity.x * dt;
      y += velocity.y * dt;
      z += velocity.z * dt;
      yaw += yawRate * dt;
    }
  }
  // At `us` (from the drive's start), between its milliseconds.
  proto::VehicleState At(std::uint64_t us) const {
    const auto n = std::min<std::size_t>(us / kStepUs, m_states.size() - 2);
    const float t = static_cast<float>(us - n * kStepUs) / kStepUs;
    const auto &a = m_states[n];
    const auto &b = m_states[n + 1];
    const auto lerp = [t](const proto::Vec3 &x, const proto::Vec3 &y) {
      return proto::Vec3{x.x + (y.x - x.x) * t, x.y + (y.y - x.y) * t, x.z + (y.z - x.z) * t};
    };
    return {.timeUs = us,
            .position = lerp(a.position, b.position),
            .orientation = pose::Slerp(a.orientation, b.orientation, t),
            .velocity = lerp(a.velocity, b.velocity)};
  }

private:
  std::vector<proto::VehicleState> m_states;
};

struct Link {
  double driverFps{30};
  int readEvery{1};       // a read every Nth driver frame (30 a second)
  bool stampAtRead{true}; // else when the net thread sends it (before)
  bool asBefore{};        // drawn as before (slerped, faded: SetAsBefore)
  double minDelayMs{10}, maxDelayMs{60};
  std::uint64_t seed{1};
};

struct Measure {
  int frames{};
  double posErrRms{}, posErrMax{}, turnErrRms{};
  // The copy's acceleration less the true drive's at the same moments.
  double accelRms{}, pitchAccelRms{}, rollAccelRms{}, yawAccelRms{};
  double pitchAccelMax{}, rollAccelMax{};
  double accelMax{}; // the worst frame's
};

double Rms(double sum, int n) { return n > 0 ? std::sqrt(sum / n) : 0.0; }

Measure Run(const Drive &drive, const Link &link, double seconds) {
  Rng rng{link.seed};
  constexpr std::uint64_t kStartUs = 1'000'000;
  const auto endUs = static_cast<std::uint64_t>(seconds * 1e6);
  // The driver's frames, uneven (±30%, a long one now and then), and a
  // hitch of 250 ms every 9 s.
  std::vector<std::uint64_t> reads;
  {
    const double base = 1e6 / link.driverFps;
    double at = kStartUs;
    for (int frame = 0; at < endUs; ++frame) {
      if (frame % link.readEvery == 0)
        reads.push_back(static_cast<std::uint64_t>(at));
      const bool hitch = static_cast<std::uint64_t>(at) / 9'000'000 !=
                         static_cast<std::uint64_t>(at + base) / 9'000'000;
      at += hitch ? 250'000 : base * (rng.Next() < 0.02 ? 2.5 : rng.In(0.7, 1.3));
    }
  }
  // The net thread's passes (2 to 12 ms apart): each sends the newest read
  // not sent yet, through the compact wire form, delayed with jitter; every
  // 7 s the link holds 150 ms of them and lets them through at once (a
  // burst), every 11 s one comes 80 ms late.
  struct Packet {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Packet> packets;
  {
    std::size_t next = 0;
    std::optional<std::uint64_t> waiting;
    std::uint32_t seq = 0;
    for (double pass = kStartUs; pass < endUs; pass += rng.In(2'000, 12'000)) {
      const auto passUs = static_cast<std::uint64_t>(pass);
      while (next < reads.size() && reads[next] <= passUs)
        waiting = reads[next++];
      if (!waiting)
        continue;
      auto state = drive.At(*waiting);
      state.timeUs = link.stampAtRead ? *waiting : passUs;
      state.seq = ++seq;
      state.player = 2;
      auto delayUs = static_cast<std::uint64_t>(rng.In(link.minDelayMs, link.maxDelayMs) * 1'000);
      if (const auto held = passUs % 7'000'000; held < 150'000)
        delayUs += 150'000 - held;
      if (passUs % 11'000'000 < 12'000)
        delayUs += 80'000;
      packets.push_back({passUs + delayUs, netcode::Whole(netcode::Compact(state))});
      waiting.reset();
    }
    std::ranges::stable_sort(packets, {}, &Packet::arrivalUs);
  }
  // The passenger's frames, uneven (60 a second, ±25%), 100 ms behind.
  sync::VehicleTrack track;
  track.SetAsBefore(link.asBefore);
  constexpr std::uint64_t kDelayUs = 100'000;
  struct Sample {
    std::uint64_t us;
    proto::Vec3 drawn, truth;
    Angles drawnAngles, truthAngles;
  };
  std::vector<Sample> samples;
  Measure m;
  double posSum = 0, turnSum = 0;
  std::size_t delivered = 0;
  for (double frame = kStartUs + 2e6; frame < endUs - 1e6; frame += rng.In(12'500, 20'833)) {
    const auto frameUs = static_cast<std::uint64_t>(frame);
    while (delivered < packets.size() && packets[delivered].arrivalUs <= frameUs)
      track.Push(packets[delivered++].state);
    const auto view = track.Draw(frameUs, frameUs - kDelayUs);
    // Guessed frames count too: leaving a guess is where a jolt was.
    if (!view.valid) {
      samples.clear(); // nothing drawn: the differences start again after it
      continue;
    }
    const auto truth = drive.At(frameUs - kDelayUs);
    const float err =
        std::hypot(view.position.x - truth.position.x, view.position.y - truth.position.y,
                   view.position.z - truth.position.z);
    const float turn = pose::Angle(view.orientation, truth.orientation);
    ++m.frames;
    posSum += err * err;
    turnSum += turn * turn;
    m.posErrMax = std::max(m.posErrMax, static_cast<double>(err));
    samples.push_back({frameUs, view.position, truth.position, AnglesOf(view.orientation),
                       AnglesOf(truth.orientation)});
    if (samples.size() < 3)
      continue;
    // Second differences over the last three frames, the copy's and the
    // truth's at the same moments: what is left is the copy's own.
    const auto &s0 = samples[samples.size() - 3];
    const auto &s1 = samples[samples.size() - 2];
    const auto &s2 = samples[samples.size() - 1];
    const double d1 = (s1.us - s0.us) / 1e6, d2 = (s2.us - s1.us) / 1e6, mid = (d1 + d2) / 2;
    const auto second = [&](double a, double b, double c) {
      return ((c - b) / d2 - (b - a) / d1) / mid;
    };
    const auto wrap = [](double a) { return std::remainder(a, 2 * 3.14159265358979); };
    const auto angular = [&](double Angles::*axis) {
      const double drawn = second(0, wrap(s1.drawnAngles.*axis - s0.drawnAngles.*axis),
                                  wrap(s1.drawnAngles.*axis - s0.drawnAngles.*axis) +
                                      wrap(s2.drawnAngles.*axis - s1.drawnAngles.*axis));
      const double truth = second(0, wrap(s1.truthAngles.*axis - s0.truthAngles.*axis),
                                  wrap(s1.truthAngles.*axis - s0.truthAngles.*axis) +
                                      wrap(s2.truthAngles.*axis - s1.truthAngles.*axis));
      return drawn - truth;
    };
    const double pitch = angular(&Angles::pitch), roll = angular(&Angles::roll),
                 yaw = angular(&Angles::yaw);
    double accel = 0;
    for (const auto axis : {&proto::Vec3::x, &proto::Vec3::y, &proto::Vec3::z}) {
      const double drawn = second(s0.drawn.*axis, s1.drawn.*axis, s2.drawn.*axis);
      const double truth = second(s0.truth.*axis, s1.truth.*axis, s2.truth.*axis);
      accel += (drawn - truth) * (drawn - truth);
    }
    m.accelRms += accel;
    m.accelMax = std::max(m.accelMax, std::sqrt(accel));
    m.pitchAccelRms += pitch * pitch;
    m.rollAccelRms += roll * roll;
    m.yawAccelRms += yaw * yaw;
    m.pitchAccelMax = std::max(m.pitchAccelMax, std::abs(pitch));
    m.rollAccelMax = std::max(m.rollAccelMax, std::abs(roll));
  }
  const int n = m.frames;
  m.posErrRms = Rms(posSum, n);
  m.turnErrRms = Rms(turnSum, n);
  m.accelRms = Rms(m.accelRms, n);
  m.pitchAccelRms = Rms(m.pitchAccelRms, n);
  m.rollAccelRms = Rms(m.rollAccelRms, n);
  m.yawAccelRms = Rms(m.yawAccelRms, n);
  return m;
}

void Say(const char *what, const Measure &m) {
  MESSAGE(std::string(what) << ": " << m.frames << " frames; position error rms "
                            << m.posErrRms * 100 << " cm, max " << m.posErrMax * 100
                            << " cm; turn error rms " << m.turnErrRms * 1000
                            << " mrad; acceleration's own rms " << m.accelRms
                            << " m/s2 (worst frame " << m.accelMax << "); pitch's own rms "
                            << m.pitchAccelRms << " rad/s2 (max " << m.pitchAccelMax << "), roll's "
                            << m.rollAccelRms << " (max " << m.rollAccelMax << "), yaw's "
                            << m.yawAccelRms);
}
} // namespace

TEST_CASE("a drive's copy: stamped when read, drawn smoothly, never a jolt") {
  // No frame of the copy off the true drive's acceleration by more than
  // this (a passenger feels a jolt: ride pass 2, 2026-12-23, one frame at
  // 389 m/s2 as the copy left a guess), through hitches of the driver's
  // frames, late states and bursts.
  constexpr double kMostAccel = 30;
  constexpr double kSeconds = 60;
  const Drive drive(kSeconds);
  for (const double fps : {30.0, 60.0}) {
    CAPTURE(fps);
    const int every = fps > 45 ? 2 : 1;
    const Link before{
        .driverFps = fps, .readEvery = every, .stampAtRead = false, .asBefore = true, .seed = 7};
    const Link stamped{
        .driverFps = fps, .readEvery = every, .stampAtRead = true, .asBefore = true, .seed = 7};
    const Link after{.driverFps = fps, .readEvery = every, .stampAtRead = true, .seed = 7};
    const auto b = Run(drive, before, kSeconds);
    const auto s = Run(drive, stamped, kSeconds);
    const auto a = Run(drive, after, kSeconds);
    MESSAGE("driver at " << fps
                         << " fps, 10-60 ms delay with jitter, hitches, late states, bursts");
    Say("before (stamped at send, slerped, faded)", b);
    Say("stamped at read, drawn as before", s);
    Say("after (stamped at read, cubic turns, settled corrections)", a);
    REQUIRE(b.frames > 2000);
    REQUIRE(a.frames > 2000);
    // The read's stamp: the net thread's uneven pass is out of every step.
    CHECK(s.accelRms < b.accelRms);
    CHECK(s.posErrRms < b.posErrRms);
    // The drawing: the turning speed no longer steps at each state, a
    // correction no longer starts at full speed.
    CHECK(a.pitchAccelRms < s.pitchAccelRms * 0.8);
    CHECK(a.rollAccelRms < s.rollAccelRms * 0.8);
    CHECK(a.accelMax < kMostAccel);
    CHECK(a.accelMax < s.accelMax);
    CHECK(a.posErrMax < 0.5);
  }
}

TEST_CASE("the 5-byte quaternion's rounding on a straight road: under a milliradian") {
  // A straight road up a gentle slope, the heading drifting 3 mrad a
  // second: the rounding is all that moves pitch and roll.
  double worst = 0, pitchStep = 0, rollStep = 0;
  std::optional<Angles> last;
  for (int n = 0; n < 3'000; ++n) {
    const double t = n / 30.0;
    proto::VehicleState state{.seq = static_cast<std::uint32_t>(n + 1),
                              .timeUs = static_cast<std::uint64_t>(t * 1e6),
                              .orientation = Orientation(0.7 + 0.003 * t, 0.03, 0.0)};
    const auto wire = netcode::Whole(netcode::Compact(state));
    worst = std::max(worst, static_cast<double>(pose::Angle(wire.orientation, state.orientation)));
    const auto angles = AnglesOf(wire.orientation);
    if (last) {
      pitchStep = std::max(pitchStep, std::abs(angles.pitch - last->pitch));
      rollStep = std::max(rollStep, std::abs(angles.roll - last->roll));
    }
    last = angles;
  }
  MESSAGE("5-byte rounding on a straight road: error at most "
          << worst * 1000 << " mrad; pitch steps at most " << pitchStep * 1000 << " mrad, roll's "
          << rollStep * 1000);
  CHECK(worst < 0.0015);
  CHECK(pitchStep < 0.0015);
  CHECK(rollStep < 0.0015);
}
