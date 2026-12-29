// A drive replayed between a driver's game and a passenger's, frame by
// frame (docs/architecture/smoothing.md, "Vehicles"): the driver's uneven
// frames read the car, the net thread sends the newest read at its own
// passes, the network delays each packet by 10 to 60 ms with jitter, the
// compact wire form rounds it (VehicleMotion: a 5-byte quaternion, cm/s),
// and the passenger draws the copy at its own uneven frames
// (VehicleTrack::Draw, 100 ms in the past). Hitches of either game as the
// engine has them: a frame of 250 ms or more whose world moves 31 to 33 ms
// only (its frame step clamped), the driver's car frozen while the clock
// runs (ride pass, 2026-12-23: 486 ms, the world 31 ms). Measured against
// the true drive at the moments drawn: the position's and the orientation's
// error, and the copy's own pitch, roll and yaw accelerations and its
// linear acceleration less the true car's own (its physics, on its world's
// time: a hitch is no acceleration of the car), each frame's step the
// engine's (a hitch's held as the engine holds it; no slow motion here, so
// the world's too; the copy is given it: VehicleTrack::At). Both ways: as
// before 0.4.1 (stamped when the net thread sent it, slerped, on at full
// speed, faded, snapped past 5 m), and as now.

#include "tandem/interpolation.hpp"
#include "tandem/netcode.hpp"
#include "tandem/pose.hpp"
#include "tandem/vehicle.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <utility>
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
double Wrap(double a) { return std::remainder(a, 2 * 3.14159265358979); }

// What a car does each moment of its world's time: speed (m/s), yaw rate,
// pitch, roll.
struct Motion {
  double speed, yawRate, pitch, roll;
};
// 4 to 20 m/s, weaving, over crests, leaning in its turns.
Motion Weave(double t) {
  const double speed = 12 + 8 * std::sin(0.25 * t);
  const double yawRate = 0.25 * std::sin(0.4 * t) + 0.15 * std::sin(1.3 * t);
  return {speed, yawRate, 0.06 * std::sin(0.35 * t) + 0.01 * std::sin(2.1 * t),
          -0.04 * yawRate * speed / 10 + 0.005 * std::sin(3 * t)};
}
// The ride pass's road (2026-12-23): straight, about 15.5 m/s.
Motion Road(double t) { return {15.5 + 0.5 * std::sin(0.7 * t), 0, 0, 0}; }
// 16 m/s into a wall at 10 s: stopped in 40 ms (400 m/s2).
Motion Wall(double t) { return {t < 10 ? 16 : std::max(0.0, 16 - 400 * (t - 10)), 0, 0, 0}; }
// 16 m/s scraping a wall at 10 s: 8 m/s in 20 ms (400 m/s2), and on at it.
Motion Glance(double t) { return {t < 10 ? 16 : std::max(8.0, 16 - 400 * (t - 10)), 0, 0, 0}; }
// 16 m/s into a wall at 10 s, stopped in 40 ms, then rolling back off it:
// -2 m/s in 100 ms, and on backwards at it.
Motion Rebound(double t) {
  if (t < 10.04)
    return {t < 10 ? 16 : std::max(0.0, 16 - 400 * (t - 10)), 0, 0, 0};
  return {std::max(-2.0, -20 * (t - 10.04)), 0, 0, 0};
}

// The true drive, integrated every millisecond of its world's time.
class Drive {
public:
  static constexpr std::uint64_t kStepUs = 1'000;
  Drive(double seconds, const std::function<Motion(double)> &motion) {
    double yaw = 0.7, x = 0, y = 0, z = 0;
    const double dt = kStepUs / 1e6;
    for (std::uint64_t n = 0; n * kStepUs <= static_cast<std::uint64_t>(seconds * 1e6); ++n) {
      const auto m = motion(n * dt);
      const auto q = Orientation(yaw, m.pitch, m.roll);
      const auto forward = Rotate(q, {0.f, 1.f, 0.f});
      const proto::Vec3 velocity{static_cast<float>(forward.x * m.speed),
                                 static_cast<float>(forward.y * m.speed),
                                 static_cast<float>(forward.z * m.speed)};
      m_states.push_back(
          {.position = {static_cast<float>(x), static_cast<float>(y), static_cast<float>(z)},
           .orientation = q,
           .velocity = velocity});
      m_at.push_back({x, y, z});
      x += velocity.x * dt;
      y += velocity.y * dt;
      z += velocity.z * dt;
      yaw += m.yawRate * dt;
    }
  }
  // At `us` of its world's time, between its milliseconds.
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
  // Its own acceleration and angular accelerations at `us` (its world's
  // time), over 4 ms.
  std::array<double, 3> Accel(std::uint64_t us) const {
    const auto n = std::clamp<std::size_t>(us / kStepUs, 4, m_at.size() - 5);
    std::array<double, 3> a{};
    for (int k = 0; k < 3; ++k)
      a[k] = (m_at[n + 4][k] - 2 * m_at[n][k] + m_at[n - 4][k]) / (16e-6);
    return a;
  }
  Angles AngleAccel(std::uint64_t us) const {
    const auto n = std::clamp<std::size_t>(us / kStepUs, 4, m_states.size() - 5);
    const auto a = AnglesOf(m_states[n - 4].orientation), b = AnglesOf(m_states[n].orientation),
               c = AnglesOf(m_states[n + 4].orientation);
    const auto second = [&](double Angles::*axis) {
      return (Wrap(c.*axis - b.*axis) - Wrap(b.*axis - a.*axis)) / 16e-6;
    };
    return {second(&Angles::yaw), second(&Angles::pitch), second(&Angles::roll)};
  }

private:
  std::vector<proto::VehicleState> m_states;
  std::vector<std::array<double, 3>> m_at;
};

struct Hitch {
  std::uint64_t atUs, realUs, worldUs;
};

struct Link {
  double driverFps{30};
  int readEvery{1};       // a read every Nth driver frame (30 a second)
  bool stampAtRead{true}; // else when the net thread sends it (before)
  bool asBefore{};        // drawn as before (SetAsBefore)
  double minDelayMs{10}, maxDelayMs{60};
  bool bursts{true}; // every 7 s 150 ms held, every 11 s one 80 ms late
  double passengerFps{60};
  std::vector<Hitch> driverHitches, passengerHitches;
  std::uint64_t seed{1};
};

struct Measure {
  int frames{};
  double posErrRms{}, posErrMax{}, turnErrRms{};
  double calmErrMax{}; // the position's, 3 s and more after any hitch
  // The copy's acceleration less the true car's own.
  double accelRms{}, pitchAccelRms{}, rollAccelRms{}, yawAccelRms{};
  double pitchAccelMax{}, rollAccelMax{};
  double accelMax{}; // the worst frame's
  double accelMaxAt{};
  double accelMaxAfter{}; // the worst frame's from Run's `afterWorldUs` on
  double lastOffUs{};     // the last moment drawn (world) more than 5 cm off the car
};

double Rms(double sum, int n) { return n > 0 ? std::sqrt(sum / n) : 0.0; }

// A game's world time at each real moment: real time, less what each hitch
// clamped away (its world moved `worldUs` over its `realUs`).
std::uint64_t WorldOf(const std::vector<Hitch> &hitches, std::uint64_t realUs) {
  std::uint64_t lost = 0;
  for (const auto &h : hitches) {
    if (realUs <= h.atUs)
      continue;
    const auto into = std::min(realUs - h.atUs, h.realUs);
    lost += into - into * h.worldUs / h.realUs;
  }
  return realUs - lost;
}

Measure Run(const Drive &drive, const Link &link, double seconds,
            std::uint64_t afterWorldUs = UINT64_MAX) {
  Rng rng{link.seed};
  constexpr std::uint64_t kStartUs = 1'000'000;
  const auto endUs = static_cast<std::uint64_t>(seconds * 1e6);
  // The driver's frames, uneven (±30%, a long one now and then), its
  // hitches as given.
  std::vector<std::uint64_t> reads;
  {
    const double base = 1e6 / link.driverFps;
    double at = kStartUs;
    for (int frame = 0; at < endUs; ++frame) {
      if (frame % link.readEvery == 0)
        reads.push_back(static_cast<std::uint64_t>(at));
      double step = base * (rng.Next() < 0.02 ? 2.5 : rng.In(0.7, 1.3));
      for (const auto &h : link.driverHitches)
        if (at < h.atUs && h.atUs <= at + step)
          step = (h.atUs - at) + h.realUs;
      at += step;
    }
  }
  // The net thread's passes (2 to 12 ms apart): each sends the newest read
  // not sent yet, through the compact wire form, delayed with jitter.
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
      auto state = drive.At(WorldOf(link.driverHitches, *waiting));
      state.timeUs = link.stampAtRead ? *waiting : passUs;
      state.seq = ++seq;
      state.player = 2;
      auto delayUs = static_cast<std::uint64_t>(rng.In(link.minDelayMs, link.maxDelayMs) * 1'000);
      if (link.bursts) {
        if (const auto held = passUs % 7'000'000; held < 150'000)
          delayUs += 150'000 - held;
        if (passUs % 11'000'000 < 12'000)
          delayUs += 80'000;
      }
      packets.push_back({passUs + delayUs, netcode::Whole(netcode::Compact(state))});
      waiting.reset();
    }
    std::ranges::stable_sort(packets, {}, &Packet::arrivalUs);
  }
  // The passenger's frames, uneven (±25%), 100 ms behind.
  sync::VehicleTrack track;
  track.SetAsBefore(link.asBefore);
  constexpr std::uint64_t kDelayUs = 100'000;
  const auto calm = [&](std::uint64_t us) {
    for (const auto *hitches : {&link.driverHitches, &link.passengerHitches})
      for (const auto &h : *hitches)
        if (us >= h.atUs && us < h.atUs + h.realUs + 3'000'000 + kDelayUs)
          return false;
    return true;
  };
  struct Sample {
    std::uint64_t us;
    double step; // s of the passenger's world time since the frame before
    proto::Vec3 drawn;
    Angles drawnAngles;
  };
  std::vector<Sample> samples;
  Measure m;
  double posSum = 0, turnSum = 0;
  std::size_t delivered = 0;
  std::uint64_t lastFrame = 0;
  double worldStep = sync::VehicleTrack::kMaxFrameS;
  for (double frame = kStartUs + 2e6; frame < endUs - 1e6;) {
    const auto frameUs = static_cast<std::uint64_t>(frame);
    while (delivered < packets.size() && packets[delivered].arrivalUs <= frameUs)
      track.Push(packets[delivered++].state);
    // The engine's step to this frame (Runtime::VehicleOf): a hitch's held,
    // less than its real time.
    const auto view = track.Draw(frameUs, frameUs - kDelayUs, static_cast<float>(worldStep));
    // Accelerations judged over the step the copy is given.
    const double since = lastFrame ? worldStep : 0.0;
    double step = rng.In(12'500, 20'833) * 60 / link.passengerFps;
    worldStep = step / 1e6;
    for (const auto &h : link.passengerHitches)
      if (frame < h.atUs && h.atUs <= frame + step) {
        worldStep = h.worldUs / 1e6; // one frame, the engine's step clamped
        step = (h.atUs - frame) + h.realUs;
      }
    frame += step;
    // Guessed frames count too: leaving a guess is where a jolt was.
    if (!view.valid) {
      samples.clear(); // nothing drawn: the differences start again after it
      continue;
    }
    const auto renderWorld = WorldOf(link.driverHitches, frameUs - kDelayUs);
    const auto truth = drive.At(renderWorld);
    const float err =
        std::hypot(view.position.x - truth.position.x, view.position.y - truth.position.y,
                   view.position.z - truth.position.z);
    const float turn = pose::Angle(view.orientation, truth.orientation);
    ++m.frames;
    posSum += err * err;
    turnSum += turn * turn;
    m.posErrMax = std::max(m.posErrMax, static_cast<double>(err));
    if (err > 0.05f)
      m.lastOffUs = static_cast<double>(renderWorld);
    if (calm(frameUs))
      m.calmErrMax = std::max(m.calmErrMax, static_cast<double>(err));
    lastFrame = frameUs;
    samples.push_back({frameUs, since, view.position, AnglesOf(view.orientation)});
    if (samples.size() < 3)
      continue;
    // Second differences over the last three frames, on the passenger's
    // world time, less the true car's own at the middle one.
    const auto &s0 = samples[samples.size() - 3];
    const auto &s1 = samples[samples.size() - 2];
    const auto &s2 = samples[samples.size() - 1];
    const double d1 = s1.step, d2 = s2.step, mid = (d1 + d2) / 2;
    const auto second = [&](double a, double b, double c) {
      return ((c - b) / d2 - (b - a) / d1) / mid;
    };
    const auto middleWorld = WorldOf(link.driverHitches, s1.us - kDelayUs);
    const auto own = drive.Accel(middleWorld);
    const auto ownTurn = drive.AngleAccel(middleWorld);
    const auto angular = [&](double Angles::*axis) {
      const double first = Wrap(s1.drawnAngles.*axis - s0.drawnAngles.*axis);
      return second(0, first, first + Wrap(s2.drawnAngles.*axis - s1.drawnAngles.*axis)) -
             ownTurn.*axis;
    };
    const double pitch = angular(&Angles::pitch), roll = angular(&Angles::roll),
                 yaw = angular(&Angles::yaw);
    double accel = 0;
    int k = 0;
    for (const auto axis : {&proto::Vec3::x, &proto::Vec3::y, &proto::Vec3::z}) {
      const double drawn = second(s0.drawn.*axis, s1.drawn.*axis, s2.drawn.*axis) - own[k++];
      accel += drawn * drawn;
    }
    m.accelRms += accel;
    if (std::sqrt(accel) > m.accelMax) {
      m.accelMax = std::sqrt(accel);
      m.accelMaxAt = s1.us / 1e6;
    }
    if (middleWorld >= afterWorldUs)
      m.accelMaxAfter = std::max(m.accelMaxAfter, std::sqrt(accel));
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
                            << " cm (3 s past a hitch " << m.calmErrMax * 100
                            << " cm); turn error rms " << m.turnErrRms * 1000
                            << " mrad; acceleration's own rms " << m.accelRms
                            << " m/s2 (worst frame " << m.accelMax << " at " << m.accelMaxAt
                            << " s); pitch's own rms " << m.pitchAccelRms << " rad/s2 (max "
                            << m.pitchAccelMax << "), roll's " << m.rollAccelRms << " (max "
                            << m.rollAccelMax << "), yaw's " << m.yawAccelRms);
}

constexpr double kOneG = 9.81;

// A hitch of the driver's game every 9 s, of the passenger's every 9 s
// between them: 250 ms and 377 ms, their worlds moving 33 ms.
std::vector<Hitch> Every(std::uint64_t firstUs, std::uint64_t realUs, double seconds) {
  std::vector<Hitch> hitches;
  for (auto at = firstUs; at < static_cast<std::uint64_t>(seconds * 1e6); at += 9'000'000)
    hitches.push_back({at, realUs, 33'000});
  return hitches;
}
} // namespace

TEST_CASE("a drive's copy: stamped when read, drawn smoothly, never a jolt") {
  // No frame of the copy off the true car's own acceleration by more than
  // this, through hitches of both games, late states and bursts (a
  // passenger feels a jolt: ride pass 2, 2026-12-23, one frame at 389 m/s2
  // as the copy left a guess). Above 1 g on a curve only: the reference of
  // a frozen car turns no more, and its copy corrects at kCorrectAccel.
  // 1.6 g: until its driver's game is known frozen (0.3 s), the copy drives
  // on along its curve as if its states were lost, not easing down at once.
  constexpr double kMostAccel = 1.6 * kOneG;
  constexpr double kSeconds = 60;
  const Drive drive(kSeconds, Weave);
  for (const double fps : {30.0, 60.0}) {
    CAPTURE(fps);
    const int every = fps > 45 ? 2 : 1;
    Link before{
        .driverFps = fps, .readEvery = every, .stampAtRead = false, .asBefore = true, .seed = 7};
    before.driverHitches = Every(9'000'000, 250'000, kSeconds);
    before.passengerHitches = Every(13'500'000, 377'000, kSeconds);
    auto stamped = before;
    stamped.stampAtRead = true;
    auto after = stamped;
    after.asBefore = false;
    const auto b = Run(drive, before, kSeconds);
    const auto s = Run(drive, stamped, kSeconds);
    const auto a = Run(drive, after, kSeconds);
    MESSAGE("driver at " << fps
                         << " fps, 10-60 ms delay with jitter, hitches, late states, bursts");
    Say("before (stamped at send, slerped, faded)", b);
    Say("stamped at read, drawn as before", s);
    Say("after (stamped at read, cubic turns, followed)", a);
    REQUIRE(b.frames > 2000);
    REQUIRE(a.frames > 2000);
    // The read's stamp: the net thread's uneven pass is out of every step.
    CHECK(s.accelRms < b.accelRms);
    // The drawing: the turning speed no longer steps at each state, a
    // correction no longer starts at full speed nor snaps.
    CHECK(a.pitchAccelRms < s.pitchAccelRms * 0.8);
    CHECK(a.rollAccelRms < s.rollAccelRms * 0.8);
    CHECK(a.accelMax < kMostAccel);
    CHECK(a.accelMax < s.accelMax);
    CHECK(a.calmErrMax < 0.5);
    // Facing as the car does (measured here from the start, and never
    // checked: a copy that always faced north passed, 2026-12-24).
    CHECK(b.turnErrRms < 0.004);
    CHECK(s.turnErrRms < 0.004);
    CHECK(a.turnErrRms < 0.02);
  }
}

TEST_CASE("a hitch of the driver's game: the copy eases, no jump (ride pass 2026-12-23)") {
  // 11:06:39.299 to .782 on the driver's game: 486 ms with no frame, its
  // world 31 ms on (its car 0.63 m at 15.5 m/s). The copy ran on at full
  // speed 6.4 m past the car and snapped back in one frame (7 m). And at
  // 38.129 the passenger's own game: 377 ms, its copy 4 m behind after it,
  // put there at once. Both under 1 g now, back on the car in 3 s.
  constexpr double kSeconds = 22;
  const Drive drive(kSeconds, Road);
  Link link{.minDelayMs = 20, .maxDelayMs = 40, .bursts = false, .seed = 3};
  link.driverHitches = {{10'000'000, 486'000, 31'000}};
  link.passengerHitches = {{15'000'000, 377'000, 66'000}};
  auto before = link;
  before.asBefore = true;
  const auto b = Run(drive, before, kSeconds);
  const auto a = Run(drive, link, kSeconds);
  Say("before", b);
  Say("after", a);
  CHECK(b.accelMax > 10 * kOneG); // the jolt there was
  CHECK(a.accelMax < kOneG);
  CHECK(a.posErrMax < 8.0); // eased along the road, never put back
  CHECK(a.calmErrMax < 0.1);
  CHECK(a.turnErrRms < 0.001);
}

TEST_CASE("a car that hits a wall: its copy stops, scrapes on or rolls back with it") {
  // 16 m/s to nothing in 40 ms, to 8 m/s scraping on, or stopped and rolling
  // back at 2 m/s: what the states' velocities show, the copy does at their
  // pace (what the bound held back paid at it), late states or not; never
  // braking a car that goes on.
  // Late states (past the 100 ms it is drawn behind): a guess runs on
  // into the wall until the stop is heard, then stops at once and rolls
  // back slowly (never backwards fast). What a passenger sees is judged
  // there: how deep (under 1 m), no jolt after the stop (under 1 g), back
  // within 5 cm in under 1 s. Not the whole run's position rms: the seeds
  // whose stop is heard latest (0.7 m deep) roll back over 0.8 s, rms 0.11;
  // 0.4.0's drawing scores 0.08 there only by snapping back at 200 to
  // 235 m/s2 (as deep, 0.29 to 0.80 m; back in 351 to 584 ms).
  // Standing there, the driver's long frames (2.5 usual gaps, longer than a
  // standing car's guess lasts) go on its stream: the copy settles gently,
  // never put on its states (a new stream there jolted it 530 m/s2 at
  // 10.42 s, 7f23b7aae; up to 3955 over other seeds). Several seeds: each
  // places the long frames elsewhere.
  constexpr double kSeconds = 14;
  // Judged from 160 ms after the change is over (heard and drawn, late
  // states too); back within 5 cm from its end.
  constexpr std::uint64_t kHeardUs = 160'000;
  struct Hit {
    const char *name;
    Motion (*motion)(double);
    std::uint64_t overUs; // the change of speed over (world)
  };
  for (const auto &hit :
       {Hit{"into a wall", Wall, 10'040'000}, Hit{"scraping a wall", Glance, 10'020'000},
        Hit{"into a wall and back off it", Rebound, 10'140'000}}) {
    const Drive drive(kSeconds, hit.motion);
    for (const bool late : {false, true}) {
      for (std::uint64_t seed = 1; seed <= 8; ++seed) {
        CAPTURE(hit.name);
        CAPTURE(late);
        CAPTURE(seed);
        Link link{.minDelayMs = late ? 90.0 : 20.0,
                  .maxDelayMs = late ? 130.0 : 40.0,
                  .bursts = false,
                  .seed = seed};
        const auto a = Run(drive, link, kSeconds, hit.overUs + kHeardUs);
        const std::string what = std::string(hit.name) + (late ? ", states late" : "");
        if (seed == 1)
          Say(what.c_str(), a);
        const auto overUs = static_cast<double>(hit.overUs);
        const double backS = a.lastOffUs > overUs ? (a.lastOffUs - overUs) / 1e6 : 0.0;
        MESSAGE(what << ", seed " << seed << ": position error rms " << a.posErrRms << " m, max "
                     << a.posErrMax << " m, back within 5 cm " << backS
                     << " s after; worst frame after the change " << a.accelMaxAfter
                     << " m/s2, of all " << a.accelMax << " at " << a.accelMaxAt << " s");
        CHECK(a.posErrMax < (late ? 1.0 : 0.3));
        CHECK(a.accelMaxAfter < kOneG); // settling at kCorrectAccel, never put
        if (late)
          CHECK(backS < 1.0);
        else
          CHECK(a.posErrRms < 0.1);
      }
    }
  }
}

TEST_CASE("a car that hits a wall stops there on a slow passenger's screen too") {
  // A stop within 40 ms falls between two frames at 25 a second: the copy
  // must not go on through the wall at 8 m/s2.
  constexpr double kSeconds = 14;
  for (Motion (*motion)(double) : {Wall, Glance}) {
    const Drive drive(kSeconds, motion);
    for (const double fps : {20.0, 28.0, 40.0}) {
      double deepest = 0;
      for (std::uint64_t seed = 1; seed <= 12; ++seed) {
        const auto a = Run(drive,
                           {.minDelayMs = 20,
                            .maxDelayMs = 40,
                            .bursts = false,
                            .passengerFps = fps,
                            .seed = seed},
                           kSeconds);
        deepest = std::max(deepest, a.posErrMax);
      }
      MESSAGE((motion == Wall ? "into a wall" : "scraping a wall")
              << " at " << fps << " fps: off its car by " << deepest << " m at most");
      CHECK(deepest < 0.8);
    }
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

// A partner's car over a home connection, as Runtime::VehicleOf draws it:
// as far behind as the car's own stream needs (a sync::Track fed with its
// states, kDelaySlew), its driver's body's delay the floor, the moment
// through the RenderClock, the copy moved by the engine's step. A lost state
// comes back with the next one (VehicleMotion's `before`).
namespace {
struct Home {
  const char *name;
  double latencyMs, tailMs; // one way; the mean of an exponential tail on top
  double loss;
  double holdLoMs, holdHiMs; // everything held this long (Wi-Fi), at most...
  double everyLoS, everyHiS; // ...this often (0: never)
};
constexpr Home kHomes[] = {
    {"cable", 12, 1.5, 0.001, 0, 0, 0, 0},
    {"Wi-Fi", 20, 4, 0.005, 40, 90, 2, 6},
    {"busy Wi-Fi", 30, 10, 0.01, 60, 160, 1, 4},
};
struct Smooth {
  double rms{}, worst{};          // m/s2: the copy's acceleration less the car's
  double over2{}, over5{};        // share of frames past 2 and 5 m/s2
  double guesses{};               // share of frames past the newest state
  double delayMean{}, delayMax{}; // ms
  double offMax{};                // m off the car at the moment drawn
};
Smooth OverHome(const Drive &drive, const Home &home, double seconds, std::uint64_t seed) {
  Rng rng{seed};
  constexpr std::uint64_t kStart = 1'000'000;
  const auto end = static_cast<std::uint64_t>(seconds * 1e6);
  struct Packet {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
    std::optional<proto::VehicleState> before;
  };
  std::vector<Packet> packets;
  std::optional<proto::VehicleState> last;
  std::uint32_t seq = 0;
  double holdFrom = -1, holdTo = -1, nextHold = home.everyHiS > 0 ? 3e6 : 1e18;
  std::uint64_t lastArrival = 0;
  for (double at = kStart; at < end; at += rng.In(0.8, 1.2) * 33'333) {
    const auto us = static_cast<std::uint64_t>(at);
    auto state = drive.At(us);
    state.timeUs = us;
    state.seq = ++seq;
    state.player = 2;
    state = netcode::Whole(netcode::Compact(state));
    const double sent = at + rng.In(1'000, 8'000); // the net thread's pass
    double arrival = sent + home.latencyMs * 1e3 - home.tailMs * 1e3 * std::log(1 - rng.Next());
    if (arrival > nextHold) {
      holdFrom = nextHold;
      holdTo = holdFrom + rng.In(home.holdLoMs, home.holdHiMs) * 1e3;
      nextHold = holdTo + rng.In(home.everyLoS, home.everyHiS) * 1e6;
    }
    if (arrival > holdFrom && arrival < holdTo)
      arrival = holdTo;
    lastArrival = std::max(lastArrival + 100, static_cast<std::uint64_t>(arrival));
    if (rng.Next() >= home.loss)
      packets.push_back({lastArrival, state, last});
    last = state;
  }
  sync::VehicleTrack track;
  sync::Track body, pace(30, sync::VehicleTrack::kDelaySlew);
  std::size_t heard = 0;
  std::uint32_t newest = 0;
  std::uint64_t newestUs = 0;
  Smooth out;
  int frames = 0, judged = 0;
  struct Shot {
    double nowUs;
    proto::Vec3 at;
    std::uint64_t moment;
  };
  std::vector<Shot> shots;
  for (double now = kStart + 1e6; now < end - 1e6;) {
    const auto us = static_cast<std::uint64_t>(now);
    for (; heard < packets.size() && packets[heard].arrivalUs <= us; ++heard) {
      const auto &p = packets[heard];
      const auto take = [&](const proto::VehicleState &state, bool recovered) {
        const proto::PlayerState at{
            .seq = state.seq, .timeUs = state.timeUs, .position = state.position};
        track.Push(state);
        pace.Push(at, p.arrivalUs); // (as Runtime::PushRemoteVehicle)
        body.Push(at, p.arrivalUs, recovered);
        newest = state.seq;
        newestUs = state.timeUs;
      };
      if (p.before && newest != 0 && p.before->seq > newest)
        take(*p.before, true);
      if (p.state.seq > newest)
        take(p.state, false);
    }
    const double step = rng.In(12'500, 20'833);
    if (track.Empty()) {
      now += step;
      continue;
    }
    body.At(us);
    pace.FloorDelay(body.DelayUs());
    pace.At(us);
    const std::uint64_t delay = pace.DelayUs();
    const double lastStep = shots.empty() ? 0.0166 : (now - shots.back().nowUs) / 1e6;
    const auto view = track.Draw(us, us - delay, static_cast<float>(lastStep));
    const auto moment = track.LastTrace().renderUs;
    shots.push_back({now, view.position, moment});
    now += step;
    if (us < kStart + 6'000'000 || shots.size() < 3)
      continue;
    ++frames;
    out.guesses += moment > newestUs ? 1 : 0;
    out.delayMean += delay / 1e3;
    out.delayMax = std::max(out.delayMax, delay / 1e3);
    const auto truth = drive.At(moment);
    out.offMax =
        std::max(out.offMax, static_cast<double>(std::hypot(view.position.x - truth.position.x,
                                                            view.position.y - truth.position.y,
                                                            view.position.z - truth.position.z)));
    const auto &a = shots[shots.size() - 3], &b = shots[shots.size() - 2], &c = shots.back();
    const double d1 = (b.nowUs - a.nowUs) / 1e6, d2 = (c.nowUs - b.nowUs) / 1e6;
    const auto own = drive.Accel(b.moment);
    double sum = 0;
    int k = 0;
    for (const auto axis : {&proto::Vec3::x, &proto::Vec3::y, &proto::Vec3::z}) {
      const double accel =
          ((c.at.*axis - b.at.*axis) / d2 - (b.at.*axis - a.at.*axis) / d1) / ((d1 + d2) / 2) -
          own[k++];
      sum += accel * accel;
    }
    out.rms += sum;
    ++judged;
    out.worst = std::max(out.worst, std::sqrt(sum));
    out.over2 += sum > 4 ? 1 : 0;
    out.over5 += sum > 25 ? 1 : 0;
  }
  out.rms = Rms(out.rms, judged);
  out.over2 /= frames;
  out.over5 /= frames;
  out.guesses /= frames;
  out.delayMean /= frames;
  return out;
}
} // namespace

TEST_CASE("a partner's car over a home connection: as smooth as its own drive") {
  // Measured 2026-12-26 (smoothing.md, "Over a home connection"): the copy's
  // acceleration off the car's by 0.63 to 0.85 m/s2 rms, 10.0 at worst, 15 cm
  // off its place at most. Drawn 400 ms behind, where nothing is ever late,
  // the same drive measures 0.39 rms (the rounding of the wire and of floats).
  constexpr double kSeconds = 120;
  const Drive drive(kSeconds, Weave);
  for (const auto &home : kHomes)
    for (std::uint64_t seed = 1; seed <= 3; ++seed) {
      const std::string name = home.name;
      CAPTURE(name);
      CAPTURE(seed);
      const auto s = OverHome(drive, home, kSeconds, seed);
      MESSAGE(name << ", seed " << seed << ": rms " << s.rms << " m/s2, worst " << s.worst
                   << ", past 2 on " << s.over2 * 100 << " % of frames, past 5 on " << s.over5 * 100
                   << " %; guesses " << s.guesses * 100 << " %; behind " << s.delayMean
                   << " ms, most " << s.delayMax << "; off at most " << s.offMax << " m");
      CHECK(s.rms < 1.1);
      CHECK(s.worst < 1.3 * kOneG);
      CHECK(s.over5 < 0.006);
      CHECK(s.guesses < 0.05);
      CHECK(s.offMax < 0.25);
      CHECK(s.delayMax < 200);
    }
}
