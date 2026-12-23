#include "tandem/host_clock.hpp"
#include "tandem/interpolation.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <numbers>
#include <vector>

using namespace tandem;
using sync::Track;

namespace {
constexpr std::uint64_t kStart = 1'800'000'000'000'000; // an epoch-sized time: floats would break
constexpr std::uint64_t kStep = 33'333;                 // 30 Hz

proto::PlayerState StateAt(std::uint32_t seq, float x, float yaw = 0.f, float vx = 0.f) {
  proto::PlayerState s;
  s.seq = seq;
  s.timeUs = kStart + seq * kStep;
  s.position = {x, 0.f, 0.f};
  s.orientation = sync::FromYaw(yaw);
  s.velocity = {vx, 0.f, 0.f};
  return s;
}

// Walking along +X at 3 m/s, states arriving after `transit`.
Track Walk(std::uint32_t count, std::uint64_t transit = 20'000) {
  Track track;
  for (std::uint32_t i = 1; i <= count; ++i) {
    const auto s = StateAt(i, 3.f * i * kStep / 1e6f, 0.f, 3.f);
    track.Push(s, s.timeUs + transit);
  }
  return track;
}
} // namespace

TEST_CASE("yaw survives a quaternion round trip") {
  for (float yaw : {0.f, 0.5f, -1.2f, 3.f}) {
    CHECK(sync::YawOf(sync::FromYaw(yaw)) == doctest::Approx(yaw).epsilon(1e-4));
  }
}

TEST_CASE("an empty track has nothing to draw") {
  Track track;
  CHECK_FALSE(track.At(kStart).valid);
}

TEST_CASE("the body is drawn between two states, in the past by the delay") {
  auto track = Walk(30);
  const auto now = kStart + 20 * kStep;
  const auto view = track.At(now);
  REQUIRE(view.valid);
  CHECK_FALSE(view.extrapolated);
  const float expected = 3.f * static_cast<float>(now - track.DelayUs() - kStart) / 1e6f;
  CHECK(view.position.x == doctest::Approx(expected).epsilon(1e-3));
  // The delay stays near the 65 ms base on a clean link.
  CHECK(track.DelayUs() >= 65'000);
  CHECK(track.DelayUs() < 120'000);
}

TEST_CASE("smoothed speed settles on the walking speed") {
  auto track = Walk(60);
  sync::View view;
  for (std::uint64_t t = kStart + 10 * kStep; t < kStart + 55 * kStep; t += 16'000)
    view = track.At(t);
  CHECK(view.speed == doctest::Approx(3.f).epsilon(0.05));
}

TEST_CASE("past the last state it extrapolates briefly, then holds") {
  auto track = Walk(10);
  const auto lastTime = kStart + 10 * kStep;
  const auto lastX = 3.f * 10 * kStep / 1e6f;

  const auto soon = track.At(lastTime + track.DelayUs() + 100'000);
  CHECK(soon.extrapolated);
  CHECK(soon.position.x == doctest::Approx(lastX + 0.3f).epsilon(1e-3));

  const auto later = track.At(lastTime + track.DelayUs() + 2'000'000);
  CHECK(later.position.x ==
        doctest::Approx(lastX + 3.f * Track::kExtrapolateUs / 1e6f).epsilon(1e-3));
}

TEST_CASE("late and duplicate states are dropped") {
  Track track;
  track.Push(StateAt(5, 5.f), kStart + 5 * kStep);
  track.Push(StateAt(4, 4.f), kStart + 5 * kStep); // older
  track.Push(StateAt(5, 5.f), kStart + 5 * kStep); // duplicate
  proto::PlayerState never = StateAt(6, 6.f);
  never.timeUs = 0; // "never moved"
  track.Push(never, kStart + 6 * kStep);
  CHECK(track.Stats().received == 1);
  CHECK(track.Stats().dropped == 3);
}

TEST_CASE("jitter widens the delay, within the cap") {
  Track track;
  for (std::uint32_t i = 1; i <= 120; ++i) {
    const auto s = StateAt(i, static_cast<float>(i));
    const std::uint64_t transit = (i % 2) ? 20'000 : 90'000; // 70 ms of swing
    track.Push(s, s.timeUs + transit);
  }
  CHECK(track.DelayUs() > 120'000);
  CHECK(track.DelayUs() <= Track::kMaxDelayUs);
}

// netcode.md, Still: a still V goes 5 times a second, and the receiver's
// interval estimate leaves those gaps out, so standing does not widen the
// delay. A V 200 m away is sent 5 times a second whether it moves or not:
// that interval is the stream's, and the delay holds it (a companion 242 m
// away was drawn 217 ms behind, every 213 ms, running or standing,
// 2026-11-23).
TEST_CASE("a V standing still is drawn as soon as one walking; a far one later") {
  auto drawn = [](bool far) {
    Track track;
    std::uint32_t seq = 1;
    float x = 0.f;
    for (; seq <= 60; ++seq) {
      x = 3.f * seq * kStep / 1e6f;
      const auto s = StateAt(seq, x, 0.f, 3.f);
      track.Push(s, s.timeUs + 2'000);
      track.At(s.timeUs + 2'000);
    }
    const auto last = kStart + 60 * kStep;
    for (std::uint32_t i = 1; i <= 50; ++i, ++seq) {
      auto s = StateAt(seq, far ? x + 1.3f * i : x, 0.f, far ? 6.5f : 0.f);
      s.timeUs = last + i * 200'000;
      track.Push(s, s.timeUs + 2'000);
      for (std::uint64_t f = 0; f < 200'000; f += 16'000)
        track.At(s.timeUs + 2'000 + f);
    }
    return track.Stats();
  };
  const auto still = drawn(false);
  CHECK(still.intervalUs < 60'000);
  CHECK(still.delayUs < 120'000);
  const auto far = drawn(true);
  CHECK(far.intervalUs > 150'000);
  CHECK(far.delayUs > 150'000);
}

TEST_CASE("turning across ±pi takes the short way") {
  Track track;
  constexpr float pi = std::numbers::pi_v<float>;
  track.Push(StateAt(1, 0.f, pi - 0.1f), kStart + kStep);
  track.Push(StateAt(2, 0.f, -pi + 0.1f), kStart + 2 * kStep);
  const auto mid = kStart + kStep + kStep / 2 + track.DelayUs();
  const float yaw = track.At(mid).yaw;
  CHECK(std::abs(std::abs(yaw) - pi) < 0.05f);
}

namespace {
// The same draws on every standard library.
struct Lcg {
  std::uint64_t state;
  double Next() {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return static_cast<double>(state >> 11) / 9007199254740992.0;
  }
  double In(double lo, double hi) { return lo + (hi - lo) * Next(); }
};

struct Wobble {
  double worst{}, rms{}; // the drawn speed's change from frame to frame, m/s
};

// A body going along +X at `speed`, its owner's game at 30 fps and ours at
// 60, each frame's step `uneven` off the mean (a share), both reading their
// clock 0 to `lateMs` after their frame began. 0.4.0 (`atCall`): the owner's
// state stamped by its net thread as it sends (2 to 12 ms after the read,
// the coordinator's measure for a V) and ours drawn at the clock read by the
// movement controller. Now: stamped with the owner's frame's moment, drawn
// at ours (the controller runs before our tick in its frame:
// clock::AheadMoment's guess, graded at the tick). States 20 to 40 ms on the
// way, drawn by sync::Track.
Wobble Walked(bool atCall, double speed, double lateMs, double uneven) {
  Lcg rng{7};
  struct Sent {
    std::uint64_t arrivalUs;
    proto::PlayerState state;
  };
  std::vector<Sent> sent;
  clock::FrameMoment owner;
  double frame = 1.0, x = 0.0, led = 0.0;
  std::uint32_t seq = 0;
  while (frame < 21.0) {
    const auto readUs = static_cast<std::uint64_t>((frame + rng.In(0, lateMs) / 1e3) * 1e6);
    const auto moment = owner.Frame(static_cast<std::uint64_t>(led * 1e6), readUs);
    const auto sendUs = readUs + static_cast<std::uint64_t>(rng.In(2'000, 12'000));
    proto::PlayerState state;
    state.seq = ++seq;
    state.timeUs = atCall ? sendUs : moment;
    state.position = {static_cast<float>(x), 0.f, 0.f};
    state.orientation = sync::FromYaw(0.f);
    state.velocity = {static_cast<float>(speed), 0.f, 0.f};
    sent.push_back({sendUs + static_cast<std::uint64_t>(rng.In(20'000, 40'000)), state});
    const double step = rng.In(1.0 - uneven, 1.0 + uneven) / 30;
    led = step;
    x += speed * step;
    frame += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  Track track;
  clock::FrameMoment ours;
  clock::AheadMoment ahead;
  std::uint64_t engine = 1;
  std::size_t heard = 0;
  double at = 3.0, step = 1.0 / 60, lastX = 0.0, lastSpeed = 0.0, sum = 0.0;
  int frames = 0, counted = 0;
  Wobble wobble;
  while (at < 19.0) {
    // The controller, before our tick in this frame.
    const auto readUs = static_cast<std::uint64_t>((at + rng.In(0, lateMs) / 1e3) * 1e6);
    while (heard < sent.size() && sent[heard].arrivalUs <= readUs)
      track.Push(sent[heard].state, sent[heard].arrivalUs), ++heard;
    const auto drawn = ahead.At(engine, readUs);
    const auto view = track.At(atCall || drawn == 0 ? readUs : drawn);
    // Our tick, later in the frame: the frame's moment noted.
    const auto stepUs = frames ? static_cast<std::uint64_t>(step * 1e6) : 0;
    ahead.Noted(
        engine,
        ours.Frame(stepUs, static_cast<std::uint64_t>((at + rng.In(0, lateMs) / 1e3) * 1e6)),
        stepUs);
    ++engine;
    const double drawnSpeed = (view.position.x - lastX) / step;
    if (at >= 4.0) { // after our game's first second (its first frame has no step)
      const double change = std::abs(drawnSpeed - lastSpeed);
      wobble.worst = std::max(wobble.worst, change);
      sum += change * change;
      ++counted;
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    step = rng.In(1.0 - uneven, 1.0 + uneven) / 60;
    at += step;
  }
  wobble.rms = std::sqrt(sum / counted);
  return wobble;
}
} // namespace

TEST_CASE("a V running and an NPC walking, stamped and drawn at their frames' moments") {
  // 0.4.0: a V's states stamped by the net thread as it sent them (2 to 12
  // ms after its game read them), and every body drawn at the clock read by
  // the movement controller (0 to 8 ms into its frame): its speed changed
  // from frame to frame by what those reads differed, not by the engine's
  // steps. Frames as even as a frame cap keeps them (2 %) and as uneven as
  // a busy street without one (20 %: there, read 0 to 8 ms late, neither of
  // clock::AheadMoment's guesses is good, a little better than 0.4.0).
  for (const double uneven : {0.02, 0.2}) {
    for (const double speed : {6.0, 1.5}) {
      for (const double late : {0.0, 8.0}) {
        CAPTURE(uneven);
        CAPTURE(speed);
        CAPTURE(late);
        const auto read = Walked(true, speed, late, uneven);
        const auto moment = Walked(false, speed, late, uneven);
        MESSAGE(speed << " m/s, frames " << uneven * 100 << " % uneven, clock read 0 to " << late
                      << " ms late: speed change a frame, 0.4.0 rms " << read.rms << " (worst "
                      << read.worst << "), at the frames' moments rms " << moment.rms << " (worst "
                      << moment.worst << ")");
        CHECK(moment.rms < read.rms);
        if (uneven < 0.1) {
          // A frame cap's frames: within 7 % of the speed (rms), 20 % at
          // worst, from frame to frame; 0.4.0 was not.
          const auto within = [speed](const Wobble &w) {
            return w.rms < 0.07 * speed && w.worst < 0.2 * speed;
          };
          CHECK(within(moment));
          CHECK_FALSE(within(read));
        }
      }
    }
  }
}
