#include "tandem/host_clock.hpp"
#include "tandem/interpolation.hpp"
#include "tandem/netcode.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>
#include <optional>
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

TEST_CASE("a state no body can be in is never drawn, nor anything after it spoilt") {
  auto track = Walk(30);
  const float nan = std::numeric_limits<float>::quiet_NaN();
  auto at = kStart + 30 * kStep;
  std::uint32_t seq = 30;
  for (const float x : {nan, std::numeric_limits<float>::infinity(), 2.0e6f}) {
    CAPTURE(x);
    auto lost = StateAt(++seq, x, 0.f, 3.f);
    track.Push(lost, lost.timeUs + 20'000);
    lost = StateAt(++seq, 0.f, 0.f, x);
    track.Push(lost, lost.timeUs + 20'000);
    at = lost.timeUs;
    const auto view = track.At(at);
    REQUIRE(view.valid);
    CHECK(view.position.x > 2.f);
    CHECK(view.position.x < 4.f);
  }
  CHECK(track.Stats().dropped == 6);
  // Heard again: drawn where it is.
  for (std::uint32_t i = 0; i < 20; ++i) {
    const auto state = StateAt(++seq, 3.f);
    track.Push(state, state.timeUs + 20'000);
    at = state.timeUs;
  }
  CHECK(track.At(at).position.x == doctest::Approx(3.f).epsilon(0.05));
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

TEST_CASE("a jump after a silence is put there, not walked; a move the velocities explain is") {
  // Standing, then silent for `silenceUs` (a respawn, a fast travel, a
  // loading screen), then standing (or moving on) `jump` metres along.
  // States every `intervalUs` (a V's 30 a second, an NPC's 10).
  const auto run = [](std::uint64_t silenceUs, float jump, float speed, float &worstBetween,
                      float &worstSpeed, std::uint64_t intervalUs = kStep) {
    Track track;
    std::vector<proto::PlayerState> states;
    for (std::uint32_t i = 1; i <= 30; ++i) {
      auto s = StateAt(i, speed * static_cast<float>(i * intervalUs) / 1e6f, 0.f, speed);
      s.timeUs = kStart + i * intervalUs;
      states.push_back(s);
    }
    const float from = states.back().position.x;
    for (std::uint32_t i = 31; i <= 60; ++i) {
      auto s = StateAt(i, 0.f, 0.f, speed);
      s.timeUs = kStart + i * intervalUs + silenceUs;
      s.position.x = from + jump + speed * static_cast<float>((i - 31) * intervalUs) / 1e6f;
      states.push_back(s);
    }
    worstBetween = 0.f;
    worstSpeed = 0.f;
    std::size_t heard = 0;
    for (auto now = kStart + 20 * kStep; now < states.back().timeUs; now += 16'667) {
      while (heard < states.size() && states[heard].timeUs + 20'000 <= now) {
        track.Push(states[heard], states[heard].timeUs + 20'000);
        ++heard;
      }
      const auto view = track.At(now);
      REQUIRE(view.valid);
      // How far inside the jump the body is drawn (0 at either end).
      const float inside =
          std::min(std::abs(view.position.x - from), std::abs(view.position.x - from - jump));
      if (heard > 30 && std::abs(view.position.x - from) < std::abs(jump))
        worstBetween = std::max(worstBetween, inside);
      worstSpeed = std::max(worstSpeed, view.speed);
    }
  };
  float between = 0.f, speed = 0.f;
  // A respawn 200 m away after 5 s, and 40 m after 1 s: read by their speed
  // alone (40 m/s), drawn gliding the last metres with a sprint's animation.
  run(5'000'000, 200.f, 0.f, between, speed);
  CHECK(between < 0.01f);
  CHECK(speed < 0.5f);
  run(1'000'000, 40.f, 0.f, between, speed);
  CHECK(between < 0.01f);
  CHECK(speed < 0.5f);
  // A V in a car at 30 m/s silent for a second: where its velocity carries
  // it, drawn on as before.
  run(1'000'000, 30.f, 30.f, between, speed);
  CHECK(speed > 25.f);
  // An NPC walking at 10 states a second put 30 m on (respawned under its
  // id) with one state lost: 200 ms apart, under 150 m/s, so it was drawn
  // crossing them at 150 m/s, its animation's speed 100.
  run(100'000, 30.f, 1.5f, between, speed, 100'000);
  CHECK(between < 0.01f);
  CHECK(speed < 2.f);
}

namespace {
// Told along +X at 30 Hz, each speed as a V's game measures it (the way since
// the last state), `lost` left out; drawn at 60 fps.
struct Told {
  std::vector<float> drawn; // x of each frame
  float back{};             // the most a frame went back, m
  float fastest{};          // m/s from frame to frame
};
Told DrawTold(const std::vector<float> &places, const std::vector<std::size_t> &lost = {}) {
  Track track;
  Told told;
  std::size_t next = 0;
  constexpr std::uint64_t kFrame = 16'667;
  for (std::uint64_t now = kStart + 20'000; now < kStart + (places.size() + 6) * kStep;
       now += kFrame) {
    for (; next < places.size() && kStart + next * kStep + 20'000 <= now; ++next) {
      if (std::ranges::find(lost, next) != lost.end())
        continue;
      const float speed =
          next ? (places[next] - places[next - 1]) / (static_cast<float>(kStep) / 1e6f) : 0.f;
      const auto s = StateAt(static_cast<std::uint32_t>(next), places[next], 0.f, speed);
      track.Push(s, s.timeUs + 20'000);
    }
    const auto view = track.At(now);
    REQUIRE(view.valid);
    if (!told.drawn.empty()) {
      const float way = view.position.x - told.drawn.back();
      told.back = std::max(told.back, -way);
      told.fastest = std::max(told.fastest, way / (static_cast<float>(kFrame) / 1e6f));
    }
    told.drawn.push_back(view.position.x);
  }
  return told;
}
} // namespace

TEST_CASE("a V put a few metres off is there at once: neither flown past nor drawn back") {
  for (const float way : {1.5f, 2.f, 3.5f, 7.f, 12.f, 19.f}) {
    // Alone, and with the states after it lost: its last word is the jump.
    for (const auto &lost :
         {std::vector<std::size_t>{}, std::vector<std::size_t>{21, 22, 23, 24}}) {
      CAPTURE(way);
      CAPTURE(lost.size());
      std::vector<float> places(20, 0.f);
      places.resize(40, way);
      const auto told = DrawTold(places, lost);
      for (const float x : told.drawn)
        CHECK((x == doctest::Approx(0.f) || x == doctest::Approx(way)));
      CHECK(told.back == 0.f);
      CHECK(told.drawn.back() == doctest::Approx(way));
    }
  }
}

TEST_CASE("a real V put 7 m off, as its game told it: there at once") {
  // Two games, 2026-12-06 (pair-blade-deflect), places from its first: the
  // jump told as 112 m/s, then nothing for 0.2 s, standing. Drawn before
  // #1224: some 20 m on, then 13 m back in a frame.
  struct Heard {
    std::uint64_t atUs, wayUs; // stamped, and on its way
    float x, y, z, vx, vy, vz;
  };
  constexpr Heard kHeard[] = {
      {0, 193, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {267'236, 1'025, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {490'844, 176, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {700'648, 400, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {932'571, 530, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'191'883, 227, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'423'905, 242, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'632'566, 251, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'859'187, 243, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'933'535, 57'320, 0.f, 0.f, 0.f, 0.f, 0.f, 0.f},
      {1'990'607, 248, 7.f, 0.0409f, -0.0028f, 112.f, 0.65f, -0.05f},
      {2'190'909, 209, 7.f, 0.0409f, -0.0028f, 0.f, 0.f, 0.f},
      {2'424'411, 206, 7.f, 0.0409f, -0.0028f, 0.f, 0.f, 0.f},
      {2'632'861, 276, 7.f, 0.0409f, -0.0028f, 0.f, 0.f, 0.f},
      {2'858'766, 167, 7.f, 0.0409f, -0.0028f, 0.f, 0.f, 0.f},
      {3'135'730, 1'490, 7.f, 0.0409f, -0.0028f, 0.f, 0.f, 0.f},
  };
  Track track;
  std::size_t next = 0;
  std::uint32_t seq = 0;
  int before = 0, there = 0;
  for (std::uint64_t now = kStart + 1'000; now < kStart + 3'100'000; now += 16'667) {
    for (; next < std::size(kHeard) && kStart + kHeard[next].atUs + kHeard[next].wayUs <= now;
         ++next) {
      const auto &heard = kHeard[next];
      proto::PlayerState s;
      s.seq = ++seq;
      s.timeUs = kStart + heard.atUs;
      s.position = {heard.x, heard.y, heard.z};
      s.velocity = {heard.vx, heard.vy, heard.vz};
      track.Push(s, now);
    }
    const auto x = track.At(now).position.x;
    CAPTURE(now - kStart);
    CHECK((std::abs(x) < 0.01f || std::abs(x - 7.f) < 0.01f));
    ++(x < 3.5f ? before : there);
  }
  CHECK(before > 100);
  CHECK(there > 50);
}

TEST_CASE("a put heard late, several states at once: there at once, no slide") {
  // 1.5 to 3 m: within what a correction would fade.
  for (const float way : {1.5f, 2.5f}) {
    CAPTURE(way);
    Track track;
    std::vector<proto::PlayerState> late;
    for (std::uint32_t n = 1; n < 40; ++n) {
      const bool put = n >= 20;
      auto s = StateAt(n, put ? way : 0.f, 0.f,
                       n == 20 ? way / (static_cast<float>(kStep) / 1e6f) : 0.f);
      const auto now = s.timeUs + 20'000;
      if (n >= 20 && n < 27) {
        late.push_back(s);
      } else {
        for (const auto &one : late)
          track.Push(one, now);
        late.clear();
        track.Push(s, now);
      }
      const auto x = track.At(now).position.x;
      CHECK((x == doctest::Approx(0.f) || x == doctest::Approx(way)));
    }
  }
}

TEST_CASE("a V put a few metres on as it runs runs on from there") {
  std::vector<float> places;
  for (int n = 0; n < 60; ++n)
    places.push_back(0.2f * static_cast<float>(n) + (n >= 30 ? 7.f : 0.f));
  const auto told = DrawTold(places);
  int jumps = 0;
  for (std::size_t n = 1; n < told.drawn.size(); ++n)
    jumps += told.drawn[n] - told.drawn[n - 1] > 1.f;
  CHECK(jumps == 1);
  // The state of the jump says nothing of the run: held for it at most.
  CHECK(told.back < 0.01f);
  CHECK(told.drawn.back() >= places.back() - 0.1f);
}

TEST_CASE("a dash, a fall and a ride are fast, not puts: drawn all the way") {
  const float step = static_cast<float>(kStep) / 1e6f;
  const auto along = [&](auto speedAt) {
    std::vector<float> places{0.f};
    for (int n = 1; n < 120; ++n)
      places.push_back(places.back() + speedAt(static_cast<float>(n) * step) * step);
    return places;
  };
  struct Move {
    const char *what;
    std::vector<float> places;
    float fastest;
  };
  const Move moves[] = {
      // From standing to its full speed in one state, and over in 0.3 s.
      {"a dash", along([](float t) { return t > 1.f && t < 1.3f ? 25.f : 0.f; }), 25.f},
      {"a dash under a Sandevistan",
       along([](float t) { return t > 1.f && t < 1.3f ? 38.f : 5.f; }), 38.f},
      {"a fall", along([](float t) { return 9.81f * t; }), 40.f},
      {"a fast car", along([](float t) { return std::min(20.f * t, 75.f); }), 75.f},
  };
  for (const auto &move : moves) {
    for (const auto &lost : {std::vector<std::size_t>{}, std::vector<std::size_t>{50, 51}}) {
      CAPTURE(move.what);
      CAPTURE(lost.size());
      const auto told = DrawTold(move.places, lost);
      // Every frame of it a frame's way: none held and then put on.
      CHECK(told.fastest < move.fastest * 1.15f + 2.f * Track::kBlendSpeed);
      CHECK(told.fastest > move.fastest * 0.9f);
    }
  }
}

TEST_CASE("a V that runs and stops, as it is sent: drawn to where it stopped, no further") {
  netcode::StillGate<proto::PlayerState> gate;
  Track track;
  float x = 0.f, most = 0.f, last = 0.f, back = 0.f;
  for (std::uint32_t n = 1; n < 90; ++n) {
    const float speed = n < 45 ? 6.f : 0.f;
    x += speed * static_cast<float>(kStep) / 1e6f;
    for (const auto &state : gate.Offer(StateAt(n, x, 0.f, speed), 0))
      track.Push(state, state.timeUs + 20'000);
    for (int frame = 0; frame < 2; ++frame) {
      const auto view = track.At(kStart + n * kStep + 20'000 + frame * 16'667u);
      most = std::max(most, view.position.x);
      back = std::max(back, last - view.position.x);
      last = view.position.x;
    }
  }
  CHECK(most == doctest::Approx(x).epsilon(0.001));
  CHECK(back < 0.01f);
}

TEST_CASE("after a hitch of our own game a runner is where its owner has it, not glided there") {
  // An enemy at 6 m/s, told 7.5 times a second; our game at 30 fps guesses it
  // on (a state late), then stands still for a while.
  for (const std::uint64_t hitchUs : {160'000u, 250'000u, 450'000u, 600'000u, 1'500'000u}) {
    CAPTURE(hitchUs);
    Track track;
    constexpr std::uint64_t kGap = 133'333;
    std::uint32_t told = 0;
    const auto hear = [&](std::uint64_t now) {
      for (; kStart + told * kGap + (told == 30 ? 180'000u : 40'000u) <= now; ++told) {
        proto::PlayerState s;
        s.seq = told + 1;
        s.timeUs = kStart + told * kGap;
        s.position = {6.f * static_cast<float>(told * kGap) / 1e6f, 0.f, 0.f};
        s.velocity = {6.f, 0.f, 0.f};
        track.Push(s, now);
      }
    };
    bool stood = false;
    for (std::uint64_t now = kStart + 40'000; now < kStart + 7'000'000; now += 33'333) {
      // As it is about to be heard again: guessed for as long as it lasts.
      if (!stood && now > kStart + 30 * kGap + 130'000) {
        now += hitchUs;
        stood = true;
      }
      hear(now);
      const auto view = track.At(now);
      if (!stood)
        continue;
      const float there = 6.f * static_cast<float>(now - track.DelayUs() - kStart) / 1e6f;
      CHECK(std::abs(view.position.x - there) < 0.15f);
    }
  }
}

TEST_CASE("found driving fast after a silence: put there once, then driven on") {
  Track track;
  std::uint64_t at = kStart;
  auto s = StateAt(1, 0.f);
  s.timeUs = at;
  track.Push(s, at + 20'000);
  float x = 8.f;
  at += 5'000'000;
  std::vector<float> ways;
  std::optional<float> before;
  for (std::uint32_t n = 2; n < 40;
       ++n, at += kStep, x += 45.f * static_cast<float>(kStep) / 1e6f) {
    s = StateAt(n, x, 0.f, 45.f);
    s.timeUs = at;
    track.Push(s, at + 20'000);
    const auto view = track.At(at + 20'000);
    if (before)
      ways.push_back(view.position.x - *before);
    before = view.position.x;
  }
  // From the first state after it is past, 1.5 m a state, evenly.
  for (std::size_t n = 8; n < ways.size(); ++n)
    CHECK(ways[n] == doctest::Approx(1.5f).epsilon(0.12));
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

// A body going along +X at `speed`, its owner's game at `ownerFps` and ours
// at `ourFps`, each frame's step up to `uneven` off the mean (a share).
// 0.4.0 (`atCall`): the owner's state stamped by its net thread as it sends
// (2 to 12 ms after its game read it), and drawn at our clock read by each
// call, 0 to 8 ms into our frame. Now: each side's moment is its clock read
// as its engine frame begins (Runtime::NoteEngineFrame), the same for every
// read of that frame, `startJitterMs` of spread in where that read falls.
// States 20 to 40 ms on the way, drawn by sync::Track.
Wobble Walked(bool atCall, double speed, double uneven, double ownerFps, double ourFps,
              double startJitterMs) {
  Lcg rng{7};
  struct Sent {
    std::uint64_t arrivalUs;
    proto::PlayerState state;
  };
  const auto us = [](double seconds) { return static_cast<std::uint64_t>(seconds * 1e6); };
  std::vector<Sent> sent;
  double frame = 1.0, x = 0.0;
  std::uint32_t seq = 0;
  while (frame < 21.0) {
    const auto readUs = us(frame + rng.In(0, atCall ? 8.0 : startJitterMs) / 1e3);
    const auto sendUs = readUs + us(rng.In(0.002, 0.012));
    proto::PlayerState state;
    state.seq = ++seq;
    state.timeUs = atCall ? sendUs : readUs;
    state.position = {static_cast<float>(x), 0.f, 0.f};
    state.orientation = sync::FromYaw(0.f);
    state.velocity = {static_cast<float>(speed), 0.f, 0.f};
    sent.push_back({sendUs + us(rng.In(0.020, 0.040)), state});
    // Sent at 30 a second at most, as a V's state.
    const double step = rng.In(1.0 - uneven, 1.0 + uneven) / ownerFps;
    x += speed * step;
    frame += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  Track track;
  std::size_t heard = 0;
  double at = 3.0, step = 1.0 / ourFps, lastX = 0.0, lastSpeed = 0.0, sum = 0.0;
  int frames = 0, counted = 0;
  Wobble wobble;
  while (at < 19.0) {
    const auto readUs = us(at + rng.In(0, atCall ? 8.0 : startJitterMs) / 1e3);
    while (heard < sent.size() && sent[heard].arrivalUs <= readUs)
      track.Push(sent[heard].state, sent[heard].arrivalUs), ++heard;
    const auto view = track.At(readUs);
    const double drawnSpeed = (view.position.x - lastX) / step;
    if (at >= 4.0) { // after the first second
      const double change = std::abs(drawnSpeed - lastSpeed);
      wobble.worst = std::max(wobble.worst, change);
      sum += change * change;
      ++counted;
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    step = rng.In(1.0 - uneven, 1.0 + uneven) / ourFps;
    at += step;
  }
  wobble.rms = std::sqrt(sum / counted);
  return wobble;
}
} // namespace

TEST_CASE("a V running and an NPC walking, stamped and drawn at their frames' moments") {
  // 0.4.0: a V's states stamped by the net thread as it sent them, and
  // every body drawn at the clock read by the call: its speed changed from
  // frame to frame by what those reads differed, not by the engine's steps.
  // Read as each frame begins, the read's place in the frame spreads by
  // what runs before it (other plugins, the loop): unmeasured yet, so
  // 0.1, 0.25 and 1 ms. The bound, a share of the speed, rms and worst, is
  // each spread's; 0.4.0 is outside every one.
  struct Spread {
    double ms, rms, worst;
  };
  for (const auto spread :
       {Spread{0.1, 0.03, 0.1}, Spread{0.25, 0.05, 0.15}, Spread{1.0, 0.12, 0.3}}) {
    double rms = 0.0, worst = 0.0;
    for (const double ourFps : {20.0, 30.0, 60.0, 120.0}) {
      for (const double ownerFps : {30.0, 60.0}) {
        for (const double uneven : {0.02, 0.2}) {
          for (const double speed : {6.0, 1.5}) {
            CAPTURE(spread.ms);
            CAPTURE(ourFps);
            CAPTURE(ownerFps);
            CAPTURE(uneven);
            CAPTURE(speed);
            const auto read = Walked(true, speed, uneven, ownerFps, ourFps, spread.ms);
            const auto start = Walked(false, speed, uneven, ownerFps, ourFps, spread.ms);
            const auto within = [speed, spread](const Wobble &w) {
              return w.rms < spread.rms * speed && w.worst < spread.worst * speed;
            };
            CHECK(within(start));
            CHECK_FALSE(within(read));
            if (ourFps == 120.0)
              MESSAGE(spread.ms << " ms spread, " << speed << " m/s, ours 120 fps, owner's "
                                << ownerFps << ", frames " << uneven * 100 << " % uneven: rms "
                                << start.rms << " (worst " << start.worst << "), 0.4.0 rms "
                                << read.rms << " (worst " << read.worst << ")");
            rms = std::max(rms, start.rms / speed);
            worst = std::max(worst, start.worst / speed);
          }
        }
      }
    }
    MESSAGE(spread.ms << " ms spread: at most rms " << rms * 100 << " % of the speed, worst "
                      << worst * 100 << " %");
  }
}
