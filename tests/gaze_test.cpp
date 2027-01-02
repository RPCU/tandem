// Our own look through another's eyes (core/src/gaze.cpp; docs/architecture/
// remote-views.md, "Our own look through their eyes").

#include "tandem/gaze.hpp"
#include "tandem/pose.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>

using namespace tandem;

namespace {
constexpr float kDegrees = 3.14159265f / 180.f;

proto::Quat Facing(float yaw, float pitch = 0.f, float lean = 0.f) {
  const auto half = [](float d) { return d * kDegrees / 2.f; };
  const proto::Quat z{0.f, 0.f, std::sin(half(yaw)), std::cos(half(yaw))};
  const proto::Quat x{std::sin(half(pitch)), 0.f, 0.f, std::cos(half(pitch))};
  const proto::Quat y{0.f, std::sin(half(lean)), 0.f, std::cos(half(lean))};
  return pose::Multiply(z, pose::Multiply(x, y));
}
float Yaw(const proto::Quat &q) {
  return std::atan2(2.f * (q.r * q.k - q.i * q.j), 1.f - 2.f * (q.i * q.i + q.k * q.k)) / kDegrees;
}
float Pitch(const proto::Quat &q) {
  return std::asin(std::clamp(2.f * (q.r * q.i + q.j * q.k), -1.f, 1.f)) / kDegrees;
}
float Lean(const proto::Quat &q) { return 2.f * (q.i * q.k - q.r * q.j); } // their right's Z
// The angle between two turns (degrees).
float Apart(const proto::Quat &a, const proto::Quat &b) {
  const float dot = std::fabs(a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r);
  return 2.f * std::acos(std::min(1.f, dot)) / kDegrees;
}
auto Near(float value) { return doctest::Approx(value).epsilon(1e-3).scale(10.f); }

// A player that looks at `yaw`, a degree of mouse a count left and up.
struct Scene {
  gaze::Look look;
  gaze::Frame frame;
  Scene() {
    look.SetTune({.mouseX = -1.f, .mouseY = 1.f, .padX = -90.f, .padY = 90.f});
    frame.view = Facing(0.f);
    frame.seconds = 1.f / 60.f;
  }
  proto::Quat Run(float seconds) {
    proto::Quat last = frame.view;
    for (int n = static_cast<int>(std::lround(seconds / frame.seconds)); n > 0; --n)
      last = look.Step(frame);
    return last;
  }
};
} // namespace

TEST_CASE("gaze: the game's own sensitivity, inversion and scales") {
  gaze::Settings settings{.mouseX = 5.f, .mouseY = 8.f, .padX = 12.f, .padY = 6.f};
  auto tune = gaze::TuneOf(settings);
  CHECK(tune.mouseX == doctest::Approx(-0.05f));
  CHECK(tune.mouseY == doctest::Approx(0.08f));
  CHECK(tune.padX == doctest::Approx(-120.f));
  CHECK(tune.padY == doctest::Approx(60.f));
  settings.mouseInvertX = settings.padInvertY = true;
  settings.fov = 22.5f; // their scope, twice as near
  tune = gaze::TuneOf(settings);
  CHECK(tune.mouseX == doctest::Approx(0.025f));
  CHECK(tune.mouseY == doctest::Approx(0.04f));
  CHECK(tune.padY == doctest::Approx(-30.f));
  // Settings that could not be read: a look that still turns.
  tune = gaze::TuneOf({.mouseScale = 0.f, .padScale = 0.f, .fov = 90.f});
  CHECK(tune.mouseX == doctest::Approx(-0.05f));
  CHECK(tune.padY == doctest::Approx(100.f));
}

TEST_CASE("gaze: the director's picture is not turned") {
  CHECK(gaze::Allowed(true, 1));
  CHECK(gaze::Allowed(true, 4));        // a talk, from their eyes
  CHECK(gaze::Allowed(false, 1));       // their car's camera behind it
  CHECK_FALSE(gaze::Allowed(false, 3)); // a scene's camera
  CHECK_FALSE(gaze::Allowed(true, 5));
  Scene s;
  s.look.Input(false, true, 40.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(-40.f));
  // A cutscene begins: its picture at once, and what was turned in it is lost.
  s.frame.allowed = false;
  s.look.Input(false, true, 40.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(0.f));
  s.frame.allowed = true;
  CHECK(Yaw(s.look.Step(s.frame)) == Near(0.f));
  CHECK(s.look.Theirs());
}

TEST_CASE("gaze: theirs until turned, then held in the world while they turn") {
  Scene s;
  s.frame.view = Facing(30.f, -10.f, 8.f);
  CHECK(Apart(s.look.Step(s.frame), s.frame.view) < 0.1f); // their lean too
  CHECK(s.look.Theirs());
  s.look.Input(false, true, -50.f);
  s.look.Input(true, true, 15.f);
  auto q = s.look.Step(s.frame);
  CHECK(s.look.Turned());
  CHECK(Yaw(q) == Near(80.f));
  CHECK(Pitch(q) == Near(5.f));
  CHECK(s.look.OffYaw() == Near(50.f));
  // They look elsewhere: the picture does not go with them. Level soon.
  s.frame.view = Facing(-100.f, 20.f, 8.f);
  q = s.Run(1.f);
  CHECK(Yaw(q) == Near(80.f));
  CHECK(Pitch(q) == Near(5.f));
  CHECK(Lean(q) == Near(0.f));
}

TEST_CASE("gaze: all the way round, and no further up or down than V's own camera") {
  Scene s;
  for (int n = 0; n < 5; ++n) {
    s.look.Input(false, true, -100.f);
    s.look.Step(s.frame);
  }
  s.look.Input(true, true, 500.f);
  auto q = s.look.Step(s.frame);
  CHECK(Yaw(q) == Near(140.f)); // 500 degrees left
  CHECK(Pitch(q) == Near(80.f));
  s.look.Input(true, true, -500.f);
  CHECK(Pitch(s.look.Step(s.frame)) == Near(-80.f));
  // They look steeper than that as we begin: no jump, and no way further.
  Scene steep;
  steep.frame.view = Facing(0.f, 86.f);
  steep.look.Input(true, true, 2.f);
  CHECK(Pitch(steep.look.Step(steep.frame)) == Near(86.f));
  steep.look.Input(true, true, -10.f);
  CHECK(Pitch(steep.look.Step(steep.frame)) == Near(76.f));
  // What is no number turns nothing.
  steep.look.Input(true, true, std::nanf(""));
  CHECK(Pitch(steep.look.Step(steep.frame)) == Near(76.f));
}

TEST_CASE("gaze: left alone for 3 s it eases back in 0.7 s, with no jump") {
  for (const float fps : {20.f, 60.f, 144.f}) {
    CAPTURE(fps);
    Scene s;
    s.frame.seconds = 1.f / fps;
    s.frame.view = Facing(170.f, 0.f, 5.f);
    s.look.Input(false, true, -60.f); // 230: past the back
    auto last = s.look.Step(s.frame);
    CHECK(Yaw(s.Run(2.8f)) == Near(-130.f));
    CHECK(s.look.Turned());
    last = s.Run(0.1f);
    float most = 0.f, took = 0.f;
    while (!s.look.Theirs() && took < 2.f) {
      const auto now = s.look.Step(s.frame);
      most = std::max(most, Apart(now, last));
      last = now;
      took += s.frame.seconds;
    }
    CHECK(took > 0.6f);
    CHECK(took < 1.f);
    CHECK(most < 60.f * 1.6f * s.frame.seconds / 0.7f);
    CHECK(Apart(last, s.frame.view) < 0.2f);
  }
}

TEST_CASE("gaze: the scanner up or a hack being chosen holds it, as does a turn on the way back") {
  Scene s;
  s.look.Input(false, true, -60.f);
  s.frame.holds = true;
  CHECK(Yaw(s.Run(20.f)) == Near(60.f));
  s.frame.holds = false;
  CHECK(Yaw(s.Run(2.9f)) == Near(60.f)); // 3 s from the scanner's end
  s.Run(0.4f);
  CHECK_FALSE(s.look.Turned());
  // On its way: the scanner up again stops it where it is.
  s.frame.holds = true;
  const float at = Yaw(s.look.Step(s.frame));
  CHECK(at > 10.f);
  CHECK(at < 55.f);
  CHECK(Yaw(s.Run(5.f)) == Near(at));
  s.frame.holds = false;
  s.Run(3.3f);
  const float later = Yaw(s.look.Step(s.frame));
  s.look.Input(false, true, -5.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(later + 5.f));
  // Held and never turned: still theirs.
  Scene still;
  still.frame.holds = true;
  still.frame.view = Facing(77.f);
  CHECK(Yaw(still.Run(1.f)) == Near(77.f));
  CHECK(still.look.Theirs());
}

TEST_CASE("gaze: a stick turns by the time it is held, whatever the frames") {
  for (const float fps : {30.f, 60.f, 144.f}) {
    CAPTURE(fps);
    Scene s;
    s.frame.seconds = 1.f / fps;
    for (int n = 0; n < static_cast<int>(fps); ++n) {
      s.look.Input(false, false, -0.5f); // half left, said each frame
      s.look.Step(s.frame);
    }
    s.look.Input(false, false, 0.f);
    CHECK(Yaw(s.look.Step(s.frame)) == Near(45.f));
    // Let go with no word of it: still within a tenth of a second.
    s.look.Input(false, false, -1.f);
    s.Run(1.f);
    CHECK(Yaw(s.look.Step(s.frame)) < 45.f + 90.f * 0.15f);
  }
}

TEST_CASE("gaze: in a vehicle it is held to the vehicle, in and out of it to the world") {
  Scene s;
  s.frame.rides = true;
  s.frame.car = Facing(90.f);
  s.frame.view = Facing(90.f);
  s.look.Input(false, true, -40.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(130.f));
  // The car turns under them: the same window.
  s.frame.car = s.frame.view = Facing(10.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(50.f));
  // On a slope the picture leans as the car does.
  s.frame.car = s.frame.view = Facing(10.f, 20.f);
  CHECK(s.look.OffYaw() == Near(40.f));
  s.look.Step(s.frame);
  // Out of it: nothing moves in the picture.
  s.frame.car = s.frame.view = Facing(10.f);
  s.look.Step(s.frame);
  s.frame.rides = false;
  CHECK(Yaw(s.look.Step(s.frame)) == Near(50.f));
  s.frame.view = Facing(-60.f);
  CHECK(Yaw(s.look.Step(s.frame)) == Near(50.f));
}

TEST_CASE("gaze: the next quickhack target is turned to, unless the player turns away") {
  Scene s;
  s.look.Toward({0.f, 0.f, 1.7f}, {-10.f, 0.f, 1.7f}); // on their left
  s.look.Step(s.frame);
  CHECK(Yaw(s.Run(0.15f)) == Near(90.f));
  CHECK(s.look.Turned());
  s.look.Toward({0.f, 0.f, 0.f}, {0.f, 10.f, 10.f});
  s.look.Step(s.frame);
  s.look.Input(false, true, 1.f);
  const float at = Yaw(s.look.Step(s.frame));
  CHECK(at > 30.f);
  CHECK(Yaw(s.Run(0.2f)) == Near(at));
}
