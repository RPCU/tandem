// How a vehicle another game runs is moved here, without the game
// (docs/architecture/vehicles.md, "How a copy is moved"): the path, the
// stalls, a body at rest, teleports and their reasons, the held bodies.

#include "tandem/moves.hpp"
#include "tandem/protocol.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>

using namespace tandem;

TEST_CASE("moves: a body the engine has not taken into its physics gives no way") {
  for (const std::int32_t state : {32, 33, 64, 96, 288, 352})
    CHECK(moves::GivesNoWay(state));
  // Its own, asleep, in the traffic's lane, our hold alone, not readable.
  for (const std::int32_t state : {0, 0x10, 1, 0x100, -1})
    CHECK_FALSE(moves::GivesNoWay(state));
}

TEST_CASE(
    "moves: the path: kinematic held, velocity, else teleports; refused when the check fails") {
  using moves::kPathHold, moves::kPathMoved, moves::kPathOff;
  CHECK(moves::Path("kinematic", true, true) == (kPathMoved | kPathHold));
  CHECK(moves::Path("kinematic", true, false) == 0);
  CHECK(moves::Path("kinematic", false, true) == 0);
  CHECK(moves::Path("velocity", true, false) == kPathMoved);
  CHECK(moves::Path("velocity", false, true) == 0);
  CHECK(moves::Path("teleport", true, true) == kPathOff);
  CHECK(moves::Path("", true, true) == kPathOff);
  CHECK(moves::PathRefused(moves::Path("kinematic", true, false)));
  CHECK(moves::PathRefused(moves::Path("velocity", false, false)));
  CHECK_FALSE(moves::PathRefused(moves::Path("teleport", false, false)));
  CHECK_FALSE(moves::PathRefused(moves::Path("velocity", true, false)));
}

TEST_CASE("moves: a body that does not follow is woken at 3 stalls and teleported at 15") {
  // Asked less than 5 cm: nothing counted.
  auto s = moves::StallStep(0.05f, 0.0f, 1.0f, 4, false);
  CHECK(s.stalls == 4);
  CHECK_FALSE(s.followed);
  // Not a fifth of the way: a stall.
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 1, false);
  CHECK(s.stalls == 2);
  CHECK_FALSE(s.wake);
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 2, false);
  CHECK(s.stalls == 3);
  CHECK(s.wake);
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 2, true); // woken already
  CHECK_FALSE(s.wake);
  s = moves::StallStep(1.0f, 0.0f, 1.0f, 14, true);
  CHECK(s.giveUp);
  CHECK(s.stalls == 0);
  // It went: the stalls start again.
  s = moves::StallStep(1.0f, 0.2f, 1.0f, 9, true);
  CHECK(s.stalls == 0);
  CHECK(s.followed);
  // Within 0.3 m of its place it follows, whatever the frame's step (a
  // body 0.06 m off was given up on, pair-clutter 2026-11-29).
  s = moves::StallStep(1.0f, 0.0f, 0.06f, 14, true);
  CHECK_FALSE(s.giveUp);
  CHECK(s.stalls == 0);
  CHECK(s.followed);
  s = moves::StallStep(1.0f, 0.0f, 0.31f, 14, true);
  CHECK(s.giveUp);
  CHECK(moves::StallSaid(5));
  CHECK_FALSE(moves::StallSaid(6));
  CHECK(moves::PathFails(5, 0));
  CHECK_FALSE(moves::PathFails(4, 0));
  CHECK_FALSE(moves::PathFails(5, 1));
  CHECK(moves::ErrorWindow(0.0f, 10.0f));
  CHECK_FALSE(moves::ErrorWindow(1.0f, 10.9f));
}

TEST_CASE("moves: a body at rest where its owner says is left alone; when it is moved and how") {
  CHECK(moves::Same(false, 0.001f, -0.001f, 0.0f, 1.0f));
  CHECK(moves::Same(false, 0.0f, 0.0f, 0.0f, -1.0f)); // q and -q
  CHECK_FALSE(moves::Same(true, 0.0f, 0.0f, 0.0f, 1.0f));
  CHECK_FALSE(moves::Same(false, 0.002f, 0.0f, 0.0f, 1.0f));
  CHECK_FALSE(moves::Same(false, 0.0f, 0.0f, 0.0f, 0.99999f));
  CHECK(moves::StaysAtRest(true, true, 0.9f));
  CHECK_FALSE(moves::StaysAtRest(true, true, 1.0f));
  CHECK_FALSE(moves::StaysAtRest(true, false, 0.1f));
  CHECK_FALSE(moves::StaysAtRest(false, true, 0.1f));
  CHECK(moves::Paused(false, 0.0f));
  CHECK_FALSE(moves::Paused(true, 0.0f));
  CHECK_FALSE(moves::Paused(false, 0.01f));
  // mayHold(hold, teleportOnly): asked again every frame, held or not.
  CHECK(moves::MayHold(true, false));
  CHECK_FALSE(moves::MayHold(false, false));
  CHECK_FALSE(moves::MayHold(true, true));
  // movesKinematic(kinematic, hold, held, teleportOnly, first, gap)
  CHECK(moves::MovesKinematic(true, false, false, false, false, 8.0f));
  CHECK(moves::MovesKinematic(true, true, true, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, true, false, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(false, false, false, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, true, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, false, true, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, false, false, 8.1f));
  CHECK(moves::MoveStep(0.0f) == moves::kStepMin);
  CHECK(moves::MoveStep(0.016f) == 0.016f);
  CHECK(moves::MoveStep(1.0f) == moves::kStepMax);
  CHECK(moves::SnapReason(true, false, true, true, false) == 0);
  CHECK(moves::SnapReason(false, false, true, true, false) == 1);
  CHECK(moves::SnapReason(false, true, true, true, false) == 2);
  CHECK(moves::SnapReason(false, true, false, true, false) == 3);
  CHECK(moves::SnapReason(false, true, false, true, true) == 4);
  CHECK(moves::SnapReason(false, true, false, false, false) == 4);
}

TEST_CASE("moves: a held body gets its physics back after half a second unmoved; our seat's car") {
  CHECK(moves::StillHeld(true, 1.0f, 1.5f));
  CHECK_FALSE(moves::StillHeld(true, 1.0f, 1.6f));
  CHECK_FALSE(moves::StillHeld(true, 2.0f, 1.0f)); // the world clock went back
  CHECK_FALSE(moves::StillHeld(false, 1.0f, 1.0f));
  CHECK(moves::RideTeleports(true, 3, 2));
  CHECK(moves::RideTeleports(false, 0, 2));
  CHECK(moves::RideTeleports(false, 3, 3));
  CHECK_FALSE(moves::RideTeleports(false, 3, 2));
}

TEST_CASE("moves: a held vehicle leaves the crowd's lane drive; nothing else does") {
  using moves::kDrivenKinematically, moves::kTrafficPhysics;
  // Held and in traffic (a crowd car of ours handed to another game).
  CHECK(moves::LeavesTraffic(kDrivenKinematically | kTrafficPhysics));
  CHECK(moves::LeavesTraffic(kDrivenKinematically | kTrafficPhysics | 0x10));
  // Not held: the crowd's own car, on its lane.
  CHECK_FALSE(moves::LeavesTraffic(kTrafficPhysics));
  CHECK_FALSE(moves::LeavesTraffic(kTrafficPhysics | 0x80));
  // Held, out of traffic already (a parked car, a proxy we spawned).
  CHECK_FALSE(moves::LeavesTraffic(kDrivenKinematically));
  CHECK_FALSE(moves::LeavesTraffic(kDrivenKinematically | 0x10));
  CHECK_FALSE(moves::LeavesTraffic(0));
}

TEST_CASE("moves: a hold the engine took away is said, and asked again") {
  using moves::kDrivenKinematically, moves::kTrafficPhysics;
  constexpr auto held = static_cast<std::int32_t>(kDrivenKinematically);
  constexpr auto traffic = static_cast<std::int32_t>(kTrafficPhysics);
  // pair-partner-riders 2026-12-06: held, then the traffic bit alone.
  CHECK(moves::HoldLost(true, traffic));
  CHECK(moves::HoldLost(true, 0));
  CHECK(moves::HoldLost(true, 0x10));
  // Still held (in traffic too: LeavesTraffic takes it out).
  CHECK_FALSE(moves::HoldLost(true, held));
  CHECK_FALSE(moves::HoldLost(true, held | traffic));
  // Not ours to hold yet, or the state not readable.
  CHECK_FALSE(moves::HoldLost(false, traffic));
  CHECK_FALSE(moves::HoldLost(true, -1));
  // Asked again, the hold comes back whatever took it.
  CHECK(moves::MayHold(true, false));
}

namespace {
// The ride's frame without the game: a car at constant speed along x; each
// frame one mover, the early move (its target drawn this frame) or MoveBody
// (its target drawn the next), as the ride's frame decides. The body's
// position drawn each frame.
struct Ride {
  static constexpr float kStep = 1.f / 30.f, kSpeed = 18.f;
  moves::CatchUp catchUp;
  float body = 0.f;    // where the car is drawn
  float pending = 0.f; // MoveBody's last target, drawn next frame
  bool havePending = false;
  bool earlyLast = false; // the early move placed the car last frame
  float lastView = 0.f;   // the view of the frame before
  float lastTarget = 0.f; // where the car was last sent, by either mover
  int frame = 0;
  // One frame; `early`: the early move takes it. The step drawn.
  float Frame(bool early) {
    ++frame;
    const float view = kSpeed * kStep * static_cast<float>(frame);
    const float before = body;
    if (havePending) { // MoveBody's move of the frame before lands now
      body = pending;
      havePending = false;
    }
    if (early) {
      const float lag = catchUp.Lag(earlyLast, kStep);
      const float from = earlyLast ? lastView : lastTarget;
      const float target = moves::Behind(view, from, lag);
      body = target; // drawn this frame (over MoveBody's that was landing)
      lastTarget = target;
    } else {
      pending = view; // drawn the next frame
      havePending = true;
      lastTarget = view;
    }
    earlyLast = early;
    lastView = view;
    return body - before;
  }
};
} // namespace

TEST_CASE("moves: the ride's frame hands over without two steps in one") {
  Ride ride;
  const float d = Ride::kSpeed * Ride::kStep; // one frame's step
  for (int i = 0; i < 10; ++i)
    ride.Frame(false); // MoveBody: a frame behind
  CHECK(ride.Frame(false) == doctest::Approx(d));
  // Taken over by the early move: never more than 10 % above a frame's step,
  // never less, caught up to the view within kCatchUpS.
  float most = 0.f, least = 1e9f;
  for (int i = 0; i < 40; ++i) {
    const float step = ride.Frame(true);
    most = std::max(most, step);
    least = std::min(least, step);
  }
  CHECK(most <= d * 1.1f);
  CHECK(least >= d * 0.99f);
  CHECK(ride.body == doctest::Approx(Ride::kSpeed * Ride::kStep * ride.frame));
  // A refusal (one frame's hand-back): the car stands that frame (MoveBody's
  // move lands the next), then the early move takes over again from a frame
  // behind: no step of two frames.
  CHECK(ride.Frame(false) == doctest::Approx(0.f).epsilon(0.001));
  most = 0.f;
  for (int i = 0; i < 40; ++i)
    most = std::max(most, ride.Frame(true));
  CHECK(most <= d * 1.1f);
  CHECK(ride.body == doctest::Approx(Ride::kSpeed * Ride::kStep * ride.frame));
  // Handed back for good (V out of the car, the driver gone): one frame
  // standing, then MoveBody a frame behind, a frame's step each.
  CHECK(ride.Frame(false) == doctest::Approx(0.f).epsilon(0.001));
  for (int i = 0; i < 5; ++i)
    CHECK(ride.Frame(false) == doctest::Approx(d));
}

TEST_CASE("moves: the catch-up's lag: 1 at a takeover, 0 after kCatchUpS, smooth") {
  moves::CatchUp catchUp;
  CHECK(catchUp.Lag(false, 0.033f) == doctest::Approx(1.f));
  float last = 1.f;
  for (int i = 0; i < 60; ++i) {
    const float lag = catchUp.Lag(true, 1.f / 60.f);
    CHECK(lag <= last);
    last = lag;
  }
  CHECK(last == doctest::Approx(0.f));
  CHECK(catchUp.Lag(true, std::nanf("")) == doctest::Approx(0.f)); // a bad step: no time
  CHECK(catchUp.Lag(false, 0.033f) == doctest::Approx(1.f));       // taken over again
}

TEST_CASE("moves: a takeover after a re-entry starts where MoveBody last sent the car") {
  // Take 92 (2026-12-23): our V out of the car (no ask), the car rolled on
  // 4.16 m under MoveBody and stood; back in, the takeover drew it at the
  // early move's last target from the exit, 4.16 m back, for two frames.
  constexpr std::uint64_t kCar = 7, kOther = 9;
  const float r[4]{0.f, 0.f, 0.f, 1.f};
  moves::LastSent sent;
  CHECK_FALSE(sent.Knows(kCar));
  const float exit[3]{-1090.39f, 2008.10f, 13.37f};
  sent.Early(kCar, exit, r); // the early move's last frame before the exit
  // Out of the car: MoveBody moves it on, 4 m along -y, nobody asking.
  float at[3]{exit[0], exit[1], exit[2]};
  for (int i = 0; i < 40; ++i) {
    at[1] -= 0.1f;
    CHECK(sent.Script(kCar, 0, at, r));
  }
  // Another car MoveBody moves (a street car): not the ride's.
  const float elsewhere[3]{0.f, 0.f, 0.f};
  CHECK_FALSE(sent.Script(kOther, 0, elsewhere, r));
  // Back in: the takeover aims a full frame back, at MoveBody's last target,
  // which is where the car stands.
  REQUIRE(sent.Knows(kCar));
  moves::CatchUp catchUp;
  const float lag = catchUp.Lag(false, 1.f / 30.f);
  CHECK(lag == doctest::Approx(1.f));
  for (int axis = 0; axis < 3; ++axis)
    CHECK(moves::Behind(at[axis], sent.at[axis], lag) == doctest::Approx(at[axis]));
  CHECK(std::abs(sent.at[1] - exit[1]) == doctest::Approx(4.f).epsilon(0.01));
  // A car never sent before is not known: its first frame is MoveBody's.
  CHECK_FALSE(sent.Knows(kOther));
  // Asked, any car's MoveBody moves are kept.
  CHECK(sent.Script(kOther, kOther, elsewhere, r));
  CHECK(sent.Knows(kOther));
}

namespace {
// The passenger's frames around the driver's pause menu (two games,
// 2026-12-24, 07:24:34 to :45; engine frames 28726 to 28728, then 29039 on:
// between them nobody moved the car): the engine's step (ms), where the
// view had the car and where it was shown, metres from the first.
struct PauseFrame {
  float stepMs, view[3], shown[3];
};
constexpr std::size_t kBeforePause = 3;
constexpr PauseFrame kPause[] = {
    {37.85f, {0.0000f, 0.0000f, 0.0000f}, {0.0000f, 0.0000f, 0.0000f}},
    {28.36f, {0.1965f, -0.6437f, 0.0067f}, {0.1965f, -0.6437f, 0.0067f}},
    {43.79f, {0.4961f, -1.6258f, 0.0170f}, {0.4961f, -1.6258f, 0.0170f}},
    {33.14f, {0.7202f, -2.3601f, 0.0247f}, {0.4961f, -1.6258f, 0.0170f}},
    {33.66f, {0.9435f, -3.0921f, 0.0324f}, {0.7209f, -2.3626f, 0.0247f}},
    {33.20f, {1.1580f, -3.7949f, 0.0398f}, {0.9463f, -3.1011f, 0.0325f}},
    {33.95f, {1.3731f, -4.4997f, 0.0472f}, {1.1641f, -3.8149f, 0.0400f}},
    {32.67f, {1.5790f, -5.1739f, 0.0544f}, {1.3831f, -4.5325f, 0.0476f}},
    {33.32f, {1.7886f, -5.8604f, 0.0618f}, {1.5945f, -5.2248f, 0.0550f}},
    {33.32f, {1.9985f, -6.5475f, 0.0692f}, {1.8105f, -5.9319f, 0.0626f}},
    {33.38f, {2.2102f, -7.2405f, 0.0767f}, {2.0277f, -6.6432f, 0.0702f}},
    {33.44f, {2.4237f, -7.9397f, 0.0842f}, {2.2477f, -7.3634f, 0.0780f}},
    {37.58f, {2.6657f, -8.7320f, 0.0927f}, {2.4774f, -8.1153f, 0.0861f}},
    {29.09f, {2.8545f, -9.3499f, 0.0993f}, {2.7148f, -8.8924f, 0.0944f}},
    {33.18f, {3.0716f, -10.0602f, 0.1070f}, {2.9207f, -9.5665f, 0.1017f}},
    {33.34f, {3.2915f, -10.7805f, 0.1147f}, {3.1490f, -10.3139f, 0.1097f}},
    {33.41f, {3.5145f, -11.5108f, 0.1225f}, {3.3809f, -11.0733f, 0.1178f}},
    {33.74f, {3.7426f, -12.2578f, 0.1305f}, {3.6173f, -11.8477f, 0.1261f}},
    {32.85f, {3.9674f, -12.9942f, 0.1383f}, {3.8551f, -12.6261f, 0.1344f}},
    {33.68f, {4.2001f, -13.7562f, 0.1464f}, {4.0956f, -13.4138f, 0.1428f}},
    {32.97f, {4.4297f, -14.5080f, 0.1544f}, {4.3377f, -14.2070f, 0.1512f}},
    {33.69f, {4.6662f, -15.2826f, 0.1626f}, {4.5831f, -15.0105f, 0.1597f}},
    {33.01f, {4.8991f, -16.0456f, 0.1706f}, {4.8282f, -15.8133f, 0.1682f}},
    {33.35f, {5.1354f, -16.8191f, 0.1796f}, {5.0742f, -16.6187f, 0.1773f}},
    {33.30f, {5.3723f, -17.5945f, 0.1894f}, {5.3211f, -17.4271f, 0.1873f}},
    {33.31f, {5.6100f, -18.3727f, 0.1997f}, {5.5683f, -18.2363f, 0.1979f}},
    {33.37f, {5.8490f, -19.1540f, 0.2123f}, {5.8161f, -19.0463f, 0.2105f}},
    {33.27f, {6.0884f, -19.9344f, 0.2275f}, {6.0635f, -19.8533f, 0.2259f}},
    {33.46f, {6.3299f, -20.7209f, 0.2438f}, {6.3121f, -20.6628f, 0.2426f}},
    {34.23f, {6.5777f, -21.5271f, 0.2595f}, {6.5658f, -21.4885f, 0.2588f}},
    {33.24f, {6.8189f, -22.3117f, 0.2748f}, {6.8123f, -22.2902f, 0.2743f}},
    {39.19f, {7.1039f, -23.2382f, 0.2932f}, {7.1010f, -23.2287f, 0.2930f}},
    {39.18f, {7.3868f, -24.1588f, 0.3089f}, {7.3864f, -24.1576f, 0.3089f}},
    {30.75f, {7.6088f, -24.8816f, 0.3190f}, {7.6088f, -24.8816f, 0.3190f}},
    {32.64f, {7.8460f, -25.6551f, 0.3279f}, {7.8460f, -25.6551f, 0.3279f}},
    {35.41f, {8.1031f, -26.4957f, 0.3350f}, {8.1031f, -26.4957f, 0.3350f}},
};

// Those frames moved by the early move, a pause between: where it puts the
// car; `takenOver`: the pause read as MoveBody's, as until 2026-12-24.
struct Shown {
  float worstChange = 0.f; // of the speed from one frame to the next (m/s)
  float offShown = 0.f;    // m from where that game showed it, at most
};
Shown ThroughThePause(bool takenOver) {
  constexpr std::uint64_t kCar = 7;
  const float r[4]{0.f, 0.f, 0.f, 1.f};
  moves::LastSent sent;
  moves::CatchUp catchUp;
  float before[3]{}, last[3]{}, speed[3]{};
  Shown result;
  for (std::size_t n = 0; n < std::size(kPause); ++n) {
    const auto &frame = kPause[n];
    const bool goesOn = n > 0 && sent.Continues(kCar) && !(takenOver && n == kBeforePause);
    const float lag = n == 0 ? 0.f : catchUp.Lag(goesOn, frame.stepMs / 1e3f);
    float to[3], change = 0.f, off = 0.f;
    for (int i = 0; i < 3; ++i) {
      to[i] = moves::Behind(frame.view[i], goesOn ? before[i] : sent.at[i], lag);
      const float now = (to[i] - last[i]) / (frame.stepMs / 1e3f);
      change += (now - speed[i]) * (now - speed[i]);
      off += (to[i] - frame.shown[i]) * (to[i] - frame.shown[i]);
      speed[i] = now;
      last[i] = to[i];
      before[i] = frame.view[i];
    }
    if (n >= 2)
      result.worstChange = std::max(result.worstChange, std::sqrt(change));
    result.offShown = std::max(result.offShown, std::sqrt(off));
    sent.Early(kCar, to, r);
  }
  return result;
}
} // namespace

TEST_CASE("moves: after a pause menu the ride's car goes on, no takeover: a real second of it") {
  // As it was: what that game showed, within a millimetre or so, and over
  // the ride's limit of 1.5 m/s from one frame to the next.
  const auto was = ThroughThePause(true);
  CHECK(was.offShown < 0.005f);
  CHECK(was.worstChange > 1.5f);
  const auto now = ThroughThePause(false);
  MESSAGE("after the pause: " << now.worstChange << " m/s from frame to frame at most, "
                              << was.worstChange << " before");
  CHECK(now.worstChange < 1.5f);
}

TEST_CASE("moves: the early move goes on only with a car nobody else moved since") {
  constexpr std::uint64_t kCar = 7;
  const float p[3]{1.f, 2.f, 3.f}, r[4]{0.f, 0.f, 0.f, 1.f};
  moves::LastSent sent;
  CHECK_FALSE(sent.Continues(kCar));
  sent.Early(kCar, p, r);
  CHECK(sent.Continues(kCar));
  CHECK_FALSE(sent.Continues(kCar + 1));
  // MoveBody moved it, once: a takeover, as before.
  CHECK(sent.Script(kCar, kCar, p, r));
  CHECK(sent.Knows(kCar));
  CHECK_FALSE(sent.Continues(kCar));
  sent.Early(kCar, p, r);
  CHECK(sent.Continues(kCar));
}

TEST_CASE("moves: the engine's move kept under its 100 m/s in slow motion, unchanged otherwise") {
  // Normal time (the real step the world's) and the slow-motion ride of
  // 2026-12-23 17:10 (0.641 m in a world step of 6.903 ms, 34.4 ms real:
  // 92.9 m/s): bit for bit.
  CHECK(moves::MoveSeconds(0.0333f, 0.55f, 0.0333f) == 0.0333f);
  CHECK(moves::MoveSeconds(0.006903f, 0.641f, 0.0344f) == 0.006903f);
  CHECK(moves::MoveSeconds(0.0333f, 0.f, 0.0333f) == 0.0333f);
  // At 0.2, a 25 m/s car's 33 ms frame (0.833 m) in a 6.67 ms world step:
  // 125 m/s, put at rest by the engine; lengthened to the cap.
  const float seconds = moves::MoveSeconds(0.00667f, 0.833f, 0.0333f);
  CHECK(seconds > 0.00667f);
  CHECK(0.833f / seconds == doctest::Approx(moves::kMoveSpeedCap));
  CHECK(0.833f / seconds < 100.f);
  // A jump in normal time (5 m in a 33 ms frame, under kSnap): as before,
  // never carried at 95 m/s.
  CHECK(moves::MoveSeconds(0.0333f, 5.f, 0.0333f) == 0.0333f);
  // In slow motion too, a move past the cap in real time stays as it is.
  CHECK(moves::MoveSeconds(0.00667f, 5.f, 0.0333f) == 0.00667f);
  // The car's own world (register F57): a partner's not slowed, our world at
  // 0.2: a 10 m/s car (0.333 m a frame) reads 10, not 50; one of a world
  // slowed as ours goes 0.0667 m a frame and reads 10 as before, bit for
  // bit; one slowed more than ours, as before.
  const auto reads = [](float world, float moved, float rate) {
    return moved / moves::MoveSeconds(world, moved, 0.0333f, rate);
  };
  CHECK(reads(0.00667f, 0.333f, 0.f) == doctest::Approx(50.f).epsilon(0.01));
  CHECK(reads(0.00667f, 0.333f, 1.f) == doctest::Approx(10.f).epsilon(0.01));
  const float alike = proto::UnpackRate(proto::PackRate(0.2f));
  CHECK(moves::MoveSeconds(0.00667f, 0.0667f, 0.0333f, alike) == 0.00667f);
  CHECK(moves::MoveSeconds(0.00667f, 0.02f, 0.0333f, 0.05f) == 0.00667f);
  // A scan's 0.03 against a partner's own 0.5; both at the scan's.
  CHECK(reads(0.005f, 0.167f, proto::UnpackRate(proto::PackRate(0.5f))) ==
        doctest::Approx(10.f).epsilon(0.02));
  CHECK(moves::MoveSeconds(0.005f, 0.01f, 0.0333f, proto::UnpackRate(proto::PackRate(0.03f))) ==
        0.005f);
  // Normal time, the partner's too: bit for bit; the cap holds after it.
  CHECK(moves::MoveSeconds(0.0333f, 0.55f, 0.0333f, 1.f) == 0.0333f);
  CHECK(moves::MoveSeconds(0.00667f, 5.f, 0.0333f, 1.f) == 0.0333f);
  CHECK(proto::PackRate(0.f) == 0);
  CHECK(proto::PackRate(-1.f) == 0);
  CHECK(proto::PackRate(0.001f) == 1);
  CHECK(proto::PackRate(1.5f) == 255);
  // The real step unknown, or nothing absurd: as is.
  CHECK(moves::MoveSeconds(0.00667f, 0.833f, 0.f) == 0.00667f);
  CHECK(moves::MoveSeconds(0.01f, std::nanf(""), 0.05f) == 0.01f);
  CHECK(moves::MoveSeconds(0.f, 1.f, 0.05f) == 0.f);
}
