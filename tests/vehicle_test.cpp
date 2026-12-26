#include "tandem/endpoint.hpp"
#include "tandem/interpolation.hpp"
#include "tandem/netcode.hpp"
#include "tandem/pose.hpp"
#include "tandem/vehicle.hpp"

#include "ports.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <numbers>
#include <optional>
#include <string>
#include <utility>
#include <vector>

using namespace tandem;

namespace {
proto::VehicleState At(std::uint32_t seq, std::uint64_t timeUs, float x, float vx = 0.f) {
  return {.seq = seq, .timeUs = timeUs, .position = {x, 0.f, 0.f}, .velocity = {vx, 0.f, 0.f}};
}
} // namespace

TEST_CASE("a car's newest state says its speed while the copy waits (a rolling car's end)") {
  sync::VehicleTrack track;
  CHECK_FALSE(track.SaidVelocity().has_value());
  track.Push(At(1, 1'000'000, 0.f, 8.f));
  track.Push(At(2, 1'100'000, 0.8f, 8.f));
  // No state for 10 s (states lost, the driver's game frozen): the copy
  // eases to a stand; the stream still says 8 m/s.
  sync::VehicleView view;
  for (std::uint64_t us = 1'100'000; us <= 11'100'000; us += 33'000)
    view = track.At(us, 0.033f);
  CHECK(view.valid);
  CHECK(std::abs(view.velocity.x) < 0.5f);
  REQUIRE(track.SaidVelocity().has_value());
  CHECK(track.SaidVelocity()->x == doctest::Approx(8.f));
}

TEST_CASE("a car's draw says how fast its driver's world ran then") {
  sync::VehicleTrack track;
  for (std::uint32_t n = 0; n < 6; ++n) {
    auto state = At(n + 1, 1'000'000 + n * 33'333ull, 0.3f * static_cast<float>(n), 9.f);
    state.worldRate = n < 3 ? 255 : 8;
    track.Push(state);
  }
  CHECK(track.At(1'040'000).worldRate == 1.f);
  CHECK(track.At(1'080'000).worldRate == 1.f); // between the two: the faster
  CHECK(track.At(1'120'000).worldRate == doctest::Approx(8.f / 255.f));
  CHECK(track.At(1'200'000).worldRate == doctest::Approx(8.f / 255.f)); // a guess: the newest's
  CHECK(sync::VehicleTrack{}.WorldRateAt(1) == 0.f);
}

TEST_CASE("a car's draw says what it drew from (the ride record)") {
  using Branch = sync::VehicleTrack::Branch;
  sync::VehicleTrack track;
  track.SetAsBefore(true); // its branches as 0.4.0 drew them
  track.Push(At(1, 1'000'000, 0.f, 10.f));
  track.Push(At(2, 1'100'000, 1.f, 10.f));
  track.Push(At(3, 1'200'000, 2.f, 10.f));

  track.At(900'000);
  CHECK(track.LastTrace().branch == Branch::First);
  CHECK(track.LastTrace().ahead == 3);

  track.At(1'150'000);
  const auto &between = track.LastTrace();
  CHECK(between.branch == Branch::Cubic);
  CHECK(between.renderUs == 1'150'000);
  CHECK(between.newestUs == 1'200'000);
  CHECK(between.ahead == 1);
  CHECK(between.offsetM == 0.f);

  track.At(1'300'000);
  CHECK(track.LastTrace().branch == Branch::Along);
  CHECK(track.LastTrace().ahead == 0);

  track.At(2'000'000);
  CHECK(track.LastTrace().branch == Branch::Held);

  // A state that disagrees with the motion (a teleport): the chord.
  track.Push(At(4, 2'100'000, 50.f, 10.f));
  track.At(2'050'000);
  CHECK(track.LastTrace().branch == Branch::Chord);
}

// Every car of the street is drawn so in play (SetAsBefore: runtime.cpp),
// and nothing looked at which way it faced (mutants, 2026-12-24).
TEST_CASE("a street car turns and stops with its states") {
  const auto turned = [](float yaw) {
    return proto::Quat{0.f, 0.f, std::sin(yaw / 2.f), std::cos(yaw / 2.f)};
  };
  sync::VehicleTrack track;
  track.SetAsBefore(true);
  // Round a bend at 10 m/s, from north to 0.4 rad in 100 ms, climbing.
  track.Push({.seq = 1,
              .timeUs = 1'000'000,
              .position = {5.f, 7.f, 1.f},
              .orientation = turned(0.f),
              .velocity = {0.f, 10.f, 1.f}});
  track.Push({.seq = 2,
              .timeUs = 1'100'000,
              .position = {4.8f, 7.98f, 1.1f},
              .orientation = turned(0.4f),
              .velocity = {-3.9f, 9.2f, 1.f}});
  // Before its first state: there, as it was.
  auto view = track.At(990'000);
  REQUIRE(view.valid);
  CHECK(view.position == proto::Vec3{5.f, 7.f, 1.f});
  CHECK(view.velocity == proto::Vec3{0.f, 10.f, 1.f});
  CHECK(pose::Angle(view.orientation, turned(0.f)) < 0.001f);
  // Halfway: turned halfway, on the way there.
  view = track.At(1'050'000);
  CHECK(pose::Angle(view.orientation, turned(0.2f)) < 0.001f);
  CHECK(view.position.y == doctest::Approx(7.5f).epsilon(0.01));
  CHECK(view.position.z == doctest::Approx(1.05f).epsilon(0.01));
  CHECK_FALSE(view.extrapolated);
  // Past its last: on along its last velocity, in all three directions,
  // facing as it last did.
  view = track.At(1'300'000);
  CHECK(view.extrapolated);
  CHECK(pose::Angle(view.orientation, turned(0.4f)) < 0.001f);
  CHECK(view.position.x == doctest::Approx(4.8f - 3.9f * 0.2f));
  CHECK(view.position.y == doctest::Approx(7.98f + 9.2f * 0.2f));
  CHECK(view.position.z == doctest::Approx(1.1f + 0.2f));
  CHECK(view.velocity == proto::Vec3{-3.9f, 9.2f, 1.f});
  // Unheard for longer than kExtrapolateUs: it stands, facing the same.
  view = track.At(1'900'000);
  CHECK(view.velocity == proto::Vec3{});
  CHECK(view.position.x == doctest::Approx(4.8f - 3.9f * 0.5f));
  CHECK(pose::Angle(view.orientation, turned(0.4f)) < 0.001f);
}

TEST_CASE(
    "a car is drawn between its states, then on, then easing down; braking once known frozen") {
  using Track = sync::VehicleTrack;
  Track track;
  CHECK_FALSE(track.At(0).valid);
  track.Push(At(1, 1'000'000, 0.f, 10.f));
  track.Push(At(2, 1'100'000, 1.f, 10.f));
  track.Push(At(1, 1'000'000, 0.f)); // late: dropped
  // Drawn frame by frame (10 ms): the copy moves on from the last frame.
  sync::VehicleView view;
  std::uint64_t next = 1'000'000;
  const auto drawTo = [&](std::uint64_t untilUs) {
    for (; next <= untilUs; next += 10'000)
      view = track.At(next);
  };
  drawTo(1'050'000);
  REQUIRE(view.valid);
  CHECK(view.position.x == doctest::Approx(0.5f));
  CHECK_FALSE(view.extrapolated);

  // Its states lost: on at 10 m/s for kLostCarryS.
  drawTo(1'160'000);
  CHECK(view.extrapolated);
  CHECK(view.position.x == doctest::Approx(1.6f).epsilon(0.002));
  CHECK(view.velocity.x == doctest::Approx(10.f).epsilon(0.002));
  auto frozen = track;
  auto frozenNext = next;

  constexpr float kCarry = Track::kLostCarryS, kEasing = 0.2f;
  drawTo(2'300'000); // 1.2 s past: easing down since then
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * 1.2f - 0.5f * Track::kEaseAccel * kEasing * kEasing)
            .epsilon(0.01));
  CHECK(view.velocity.x == doctest::Approx(10.f - Track::kEaseAccel * kEasing).epsilon(0.01));
  drawTo(5'000'000); // long gone: it stands, where easing down took it
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * kCarry + 100.f / (2.f * Track::kEaseAccel)).epsilon(0.01));
  CHECK(view.velocity.x == doctest::Approx(0.f));

  // The same, its newest state said again after 60 ms (more than its usual
  // gap's while was drawn): it brakes from there.
  const float gap = Track::kFirstGapS + 0.2f * (0.1f - Track::kFirstGapS);
  const float known = std::max(0.06f, Track::kCarryGaps * gap);
  CHECK(frozen.Push(At(2, 1'100'000, 1.f, 10.f)).frozen);
  for (; frozenNext <= 5'000'000; frozenNext += 10'000)
    view = frozen.At(frozenNext);
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * known + 100.f / (2.f * Track::kFrozenAccel)).epsilon(0.02));
  CHECK(view.velocity.x == doctest::Approx(0.f));
}

TEST_CASE("a copy follows a correction at under 1 g, and is put back only metres apart") {
  using Track = sync::VehicleTrack;
  Track track;
  // 15 m/s, states every 33 ms; then 500 ms of the car standing still (the
  // driver's game frozen, its clock running), then on at 15 m/s.
  std::uint32_t seq = 0;
  float x = 0.f;
  std::uint64_t t = 1'000'000;
  // Drawn 100 ms behind: the states up to 100 ms past the moment drawn are
  // heard, as a link has them (a track keeps the newest kMaxSamples).
  std::vector<proto::VehicleState> states;
  std::size_t heard = 0;
  const auto send = [&](float speed, std::uint64_t step) {
    states.push_back(At(++seq, t, x, 15.f));
    x += speed * static_cast<float>(step) / 1e6f;
    t += step;
  };
  const auto hear = [&](std::uint64_t us) {
    while (heard < states.size() && states[heard].timeUs <= us + 100'000)
      track.Push(states[heard++]);
  };
  for (int i = 0; i < 30; ++i)
    send(15.f, 33'000);
  send(0.f, 500'000); // frozen
  for (int i = 0; i < 90; ++i)
    send(15.f, 33'000);
  float lastV = 15.f, worst = 0.f, farthest = 0.f;
  bool first = true;
  for (std::uint64_t us = 1'200'000; us < t - 100'000; us += 16'000) {
    hear(us);
    const auto view = track.At(us);
    REQUIRE(view.valid);
    if (!first)
      worst = std::max(worst, std::abs(view.velocity.x - lastV) / 0.016f);
    first = false;
    lastV = view.velocity.x;
    farthest = std::max(farthest, std::abs(view.position.x - track.ReferenceAt(us).position.x));
  }
  CHECK(worst < Track::kCorrectAccel + 0.5f); // no jolt: under 1 g
  CHECK(farthest > 1.f);                      // eased, not put back
  CHECK(farthest < Track::kSnapM);
  // Metres apart (a teleport): put there.
  track.Push(At(++seq, t, x + 100.f, 15.f));
  track.Push(At(++seq, t + 33'000, x + 100.5f, 15.f));
  const auto view = track.At(t + 20'000);
  CHECK(view.position.x == doctest::Approx(track.ReferenceAt(t + 20'000).position.x));
}

namespace {
struct NewRide {
  double maxOff{};   // metres off the new car's place once its first state is heard
  double maxSpeed{}; // the copy's speed off the new car's then, m/s
  double between{};  // metres off both places at most (a slide between them)
  double beyond{};   // metres past the new place along the old motion
};

// A driver drives 1.5 s at 20 m/s, stands 0.5 s at 30 m, stops sending for
// `gapS` (out of the car, a walk, a menu), then sends from a car standing
// (or driving at `newSpeed`) at `far` (the review of 69188e41b, 2026-12-23:
// the copy drove on at 23 m/s past a standing car, or slid 15 m). Drawn
// 100 ms behind at 60 fps with the engine's step, through the gap or not.
NewRide RideElsewhere(float far, float gapS, bool drawGap, float newSpeed = 0.f) {
  sync::VehicleTrack track;
  std::uint32_t seq = 0;
  constexpr std::uint64_t kStart = 1'000'000, kDelay = 100'000, kFrame = 16'667;
  const std::uint64_t end1 = kStart + 2'000'000;
  const auto resume = end1 + static_cast<std::uint64_t>(gapS * 1e6f);
  std::uint64_t nextState = kStart, firstNew = 0;
  NewRide ride;
  for (std::uint64_t now = kStart; now < resume + 3'000'000; now += kFrame) {
    for (; nextState <= now; nextState += 33'333) {
      if (nextState < end1 - 500'000) {
        track.Push(
            At(++seq, nextState, 20.f * static_cast<float>(nextState - kStart) / 1e6f, 20.f));
      } else if (nextState < end1) {
        track.Push(At(++seq, nextState, 30.f));
      } else if (nextState >= resume) {
        firstNew = firstNew ? firstNew : nextState;
        track.Push(At(++seq, nextState,
                      far + newSpeed * static_cast<float>(nextState - resume) / 1e6f, newSpeed));
      }
    }
    if (now >= end1 && now < resume && !drawGap)
      continue;
    const auto render = now - kDelay;
    const auto view = track.At(render, static_cast<float>(kFrame) / 1e6f);
    if (!firstNew)
      continue;
    // Where the new car is: on its path, into its first state before it.
    const float there =
        far + newSpeed *
                  static_cast<float>(static_cast<double>(render) - static_cast<double>(resume)) /
                  1e6f;
    const double off = std::abs(view.position.x - there);
    ride.between = std::max(ride.between, std::min<double>(std::abs(view.position.x - 30.f), off));
    ride.beyond = std::max<double>(ride.beyond, view.position.x - there);
    ride.maxOff = std::max(ride.maxOff, off);
    ride.maxSpeed = std::max<double>(ride.maxSpeed, std::abs(view.velocity.x - newSpeed));
  }
  return ride;
}
} // namespace

TEST_CASE("a car parked and driven again elsewhere is drawn there at rest: no slide, no lurch") {
  // A state later than the stream's guess lasts starts a new stream.
  for (const bool drawGap : {false, true}) {
    for (const auto [far, gapS] : {std::pair{500.f, 20.f}, {8.f, 3.f}, {15.f, 5.f}}) {
      CAPTURE(drawGap);
      CAPTURE(far);
      CAPTURE(gapS);
      const auto ride = RideElsewhere(far, gapS, drawGap);
      MESSAGE(far << " m away after " << gapS << " s (drawn through: " << drawGap
                  << "): off its place " << ride.maxOff << " m, speed " << ride.maxSpeed
                  << " m/s, between the two " << ride.between << " m");
      CHECK(ride.maxOff < 0.01);
      CHECK(ride.maxSpeed < 0.01);
      CHECK(ride.between < 0.01);
      CHECK(ride.beyond < 0.01);
    }
  }
  // Driven off at 15 m/s from the new place: on its states from the first.
  const auto driving = RideElsewhere(15.f, 5.f, true, 15.f);
  CHECK(driving.maxOff < 0.05);
  CHECK(driving.between < 0.05);
}

namespace {
struct Interrupted {
  int jumps{};             // frames whose drawn speed changed by more than 1.5 m/s
  double worst{};          // the drawn speed's largest change in a frame otherwise, m/s
  double slowest{99.0};    // the drawn speed's lowest, m/s (below 0: backwards)
  double offAfter{};       // metres off the reference from 0.2 s after a jump or the resume
  double behind{};         // metres behind the true car at most
  double movingAtResume{}; // the copy's speed as the resumed stream is heard
};

// A car at `speed` on a straight road, its states every 33 ms, 30 ms on the
// way. From 5 s, for `gapS`: lost (the car drives on, unheard), or its
// driver's game frozen (one frame of `gapS` whose world moves the engine's
// 66 ms). Drawn 100 ms behind at 60 fps, moved by the engine's step.
Interrupted Interrupt(float speed, float gapS, bool frozen) {
  sync::VehicleTrack track;
  struct Sent {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  const auto gapUs = static_cast<std::uint64_t>(gapS * 1e6f);
  float x = 0.f;
  bool done = false;
  std::uint64_t resumeUs = 0;
  for (std::uint64_t t = 1'000'000; t < 14'000'000;) {
    const bool lost = !frozen && t >= 5'000'000 && t < 5'000'000 + gapUs;
    if (!lost)
      sent.push_back({t + 30'000, At(++seq, t, x, speed)});
    std::uint64_t step = 33'333;
    if (frozen && t >= 5'000'000 && !done) {
      step = gapUs;
      done = true;
      resumeUs = t + step;
    }
    if (!frozen && !resumeUs && t >= 5'000'000 + gapUs)
      resumeUs = t;
    x += speed * static_cast<float>(std::min<std::uint64_t>(step, 66'000)) / 1e6f;
    t += step;
  }
  std::size_t heard = 0;
  double lastX = 0.0, lastSpeed = 0.0;
  double lastVelocity = 0.0;
  bool haveLast = false, haveSpeed = false, resumed = false;
  std::uint64_t settleFrom = 0;
  Interrupted result;
  for (std::uint64_t now = 2'000'000; now < 13'500'000; now += 16'667) {
    bool heardResume = false;
    for (; heard < sent.size() && sent[heard].arrivalUs <= now; ++heard) {
      heardResume = heardResume || (!resumed && sent[heard].state.timeUs >= resumeUs);
      track.Push(sent[heard].state);
    }
    const auto render = now - 100'000;
    const auto view = track.At(render, 1.f / 60.f);
    const double drawnSpeed = (view.position.x - lastX) * 60.0;
    if (heardResume) {
      resumed = true;
      result.movingAtResume = std::abs(lastVelocity); // the frame before
    }
    if (haveSpeed) {
      const double change = std::abs(drawnSpeed - lastSpeed);
      if (change > 1.5) {
        ++result.jumps;
        settleFrom = now + 200'000;
      } else {
        result.worst = std::max(result.worst, change);
      }
    }
    if (haveLast)
      result.slowest = std::min(result.slowest, drawnSpeed);
    if (resumed && !settleFrom)
      settleFrom = now + 200'000;
    if (settleFrom && now >= settleFrom)
      result.offAfter = std::max<double>(
          result.offAfter, std::abs(view.position.x - track.ReferenceAt(render).position.x));
    if (!frozen)
      result.behind = std::max<double>(
          result.behind, speed * static_cast<double>(render - 1'000'000) / 1e6 - view.position.x);
    haveSpeed = haveLast;
    lastSpeed = drawnSpeed;
    lastX = view.position.x;
    lastVelocity = view.velocity.x;
    haveLast = true;
  }
  return result;
}
} // namespace

TEST_CASE("a car unheard for a while or its driver frozen: eased while it can be, then put there") {
  // Lost states at 25 m/s: the guess carries on, then eases down (it
  // cannot tell a loss from a stop); the states back, the copy catches up
  // at kCorrectAccel, or is put there past kSnapM (the stream goes on: no
  // new stream within its guess).
  for (const float lossS : {1.f, 1.5f, 2.f}) {
    CAPTURE(lossS);
    const auto lost = Interrupt(25.f, lossS, false);
    MESSAGE("25 m/s, " << lossS << " s of states lost: " << lost.jumps
                       << " frames put there, speed change a frame otherwise " << lost.worst
                       << ", down to " << lost.slowest << " m/s, " << lost.behind
                       << " m behind the car at most, then " << lost.offAfter << " m off");
    CHECK(lost.slowest > 0.0); // never backwards
    CHECK(lost.worst < 0.5);
    if (lossS <= 1.5f)
      CHECK(lost.jumps == 0); // eased
    else
      CHECK(lost.jumps <= 2); // put there once (two frames' speed changes)
    CHECK(lost.offAfter < sync::VehicleTrack::kSnapM);
  }
  // The driver's game frozen at 14 m/s: within the guess (587 ms) eased; a
  // freeze of 3 s nothing told: the copy has eased down to a stand (never
  // driving on alone), 24 m ahead on its car's own way, and waits there for
  // it (OnItsWay; put back those 24 m until 2026-12-26).
  const auto shortFreeze = Interrupt(14.f, 0.587f, true);
  const auto longFreeze = Interrupt(14.f, 3.f, true);
  MESSAGE("14 m/s, a 587 ms freeze: "
          << shortFreeze.jumps << " frames put there, speed change " << shortFreeze.worst
          << ", down to " << shortFreeze.slowest << " m/s; a 3 s freeze: " << longFreeze.jumps
          << " frames put there, standing at " << longFreeze.movingAtResume
          << " m/s as it resumed, then " << longFreeze.offAfter << " m off");
  CHECK(shortFreeze.jumps == 0);
  CHECK(shortFreeze.worst < 0.5);
  CHECK(shortFreeze.slowest > 0.0);
  CHECK(longFreeze.movingAtResume < 0.01);
  CHECK(longFreeze.jumps == 0);
  CHECK(longFreeze.worst < 0.5);
  CHECK(longFreeze.slowest > -0.5); // it waits, never drives back
  CHECK(longFreeze.offAfter < sync::VehicleTrack::kLineM);
}

TEST_CASE("a jump of the car is drawn as a jump; a freeze of its driver is eased") {
  using Track = sync::VehicleTrack;
  for (const float jump : {3.f, 10.f, 50.f}) {
    CAPTURE(jump);
    Track track;
    std::uint32_t seq = 0;
    std::vector<proto::VehicleState> states;
    float x = 0.f;
    std::uint64_t t = 1'000'000;
    for (int i = 0; i < 60; ++i, t += 33'000) {
      if (i == 30)
        x += jump; // placed by a quest between two states
      states.push_back(At(++seq, t, x, 20.f));
      x += 20.f * 0.033f;
    }
    const std::uint64_t jumpUs = 1'000'000 + 30 * 33'000;
    std::size_t heard = 0;
    double worstOff = 0.0;
    for (std::uint64_t us = 1'200'000; us < t - 100'000; us += 16'000) {
      while (heard < states.size() && states[heard].timeUs <= us + 100'000)
        track.Push(states[heard++]);
      const auto view = track.At(us, 0.016f);
      const float ref = track.ReferenceAt(us).position.x;
      if (us >= jumpUs)
        worstOff = std::max<double>(worstOff, std::abs(view.position.x - ref));
      // Never between the two places: before the jump's moment on the
      // first road, after it on the second.
      if (us + 16'000 > jumpUs && us < jumpUs)
        CHECK(view.position.x < 20.f * 0.033f * 30.f + 1.f);
    }
    MESSAGE("a " << jump << " m jump: the copy off its reference after it " << worstOff << " m");
    CHECK(worstOff < 0.05);
  }
}

TEST_CASE("a jump heard after its moment was drawn is put there too") {
  // 20 m/s, states every 33 ms 30 ms on the way; a 3 m jump whose states
  // come 150 ms late (the review of 8fbbcaedc: eased at kCorrectAccel for
  // 1.2 s, up to 24 m/s).
  sync::VehicleTrack track;
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  std::uint32_t seq = 0;
  float x = 0.f;
  constexpr std::uint64_t kJumpUs = 3'000'000;
  for (std::uint64_t t = 1'000'000; t < 6'000'000; t += 33'000) {
    if (t >= kJumpUs && t < kJumpUs + 33'000)
      x += 3.f;
    const bool late = t >= kJumpUs && t < kJumpUs + 150'000;
    sent.emplace_back(t + (late ? 180'000 : 30'000), At(++seq, t, x, 20.f));
    x += 20.f * 0.033f;
  }
  std::ranges::stable_sort(sent, {}, &std::pair<std::uint64_t, proto::VehicleState>::first);
  std::size_t heard = 0;
  double worstOff = 0.0;
  for (std::uint64_t now = 1'500'000; now < 5'800'000; now += 16'667) {
    for (; heard < sent.size() && sent[heard].first <= now; ++heard)
      track.Push(sent[heard].second);
    const auto render = now - 100'000;
    const auto view = track.At(render, 1.f / 60.f);
    // From when the late states are all heard (eased, it was 1.2 s off).
    if (now > kJumpUs + 500'000)
      worstOff = std::max<double>(worstOff,
                                  std::abs(view.position.x - track.ReferenceAt(render).position.x));
  }
  MESSAGE("a 3 m jump heard 150 ms late: the copy off its reference after " << worstOff << " m");
  CHECK(worstOff < 0.05);
}

TEST_CASE("a driver's stall whose stamps and world disagree by a step is not a jump") {
  // 16 m/s, a state every frame (33 ms, 30 ms on the way). At 5 s the
  // driver's game stalls 300 ms: that frame's stamp read 280 ms late, the
  // next frame's world the engine's capped 66 ms over a stamp 20 ms on
  // (52 m/s of chord: a jump by the chord alone, the copy put 3.4 m back in
  // a frame; 4.25 m on a passenger, ride 72). Drawn 70 ms behind at 30 fps.
  sync::VehicleTrack track;
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  std::uint32_t seq = 0;
  float x = 0.f;
  constexpr std::uint64_t kStallUs = 5'000'000;
  for (std::uint64_t stamp = 1'000'000; stamp < 8'000'000;) {
    if (stamp < kStallUs && stamp + 33'000 >= kStallUs) {
      sent.emplace_back(stamp + 280'000 + 15'000, At(++seq, stamp + 280'000, x, 16.f));
      stamp += 300'000;
      x += 16.f * 0.066f;
      continue;
    }
    sent.emplace_back(stamp + 15'000, At(++seq, stamp, x, 16.f));
    stamp += 33'000;
    x += 16.f * 0.033f;
  }
  std::ranges::stable_sort(sent, {}, &std::pair<std::uint64_t, proto::VehicleState>::first);
  std::size_t heard = 0;
  int puts = 0;
  double worstStepChange = 0.0;
  std::optional<float> lastX, lastStep;
  for (std::uint64_t now = 2'000'000; now < 7'500'000; now += 33'333) {
    for (; heard < sent.size() && sent[heard].first <= now; ++heard)
      track.Push(sent[heard].second);
    const auto view = track.At(now - 70'000, 1.f / 30.f);
    puts += track.LastTrace().put != sync::VehicleTrack::Put::None && now > 2'000'000;
    if (lastX) {
      const float step = view.position.x - *lastX;
      if (lastStep)
        worstStepChange = std::max<double>(worstStepChange, std::abs(step - *lastStep));
      lastStep = step;
    }
    lastX = view.position.x;
  }
  MESSAGE("a 300 ms stall, a 66 ms step over a 20 ms stamp: "
          << puts << " puts, step change " << worstStepChange << " m a frame at most");
  CHECK(puts == 0);
  CHECK(worstStepChange < 0.05); // kCorrectAccel over a frame: 9 mm
}

TEST_CASE("each start over and put of a car says why and how far (the plugin logs it)") {
  using Track = sync::VehicleTrack;
  Track track;
  CHECK(track.Push(At(1, 1'000'000, 0.f, 10.f)).restart == Track::Restart::None);
  CHECK(track.Push(At(2, 1'033'000, 0.33f, 10.f)).restart == Track::Restart::None);
  track.At(1'010'000, 1.f / 60.f);
  CHECK(track.LastTrace().put == Track::Put::First);
  CHECK(track.LastTrace().putM == 0.f); // never drawn before
  track.At(1'026'000, 1.f / 60.f);
  CHECK(track.LastTrace().put == Track::Put::None);
  // A jump of 5 m: put there as the moment passes it.
  track.Push(At(3, 1'066'000, 5.66f, 10.f));
  track.Push(At(4, 1'099'000, 5.99f, 10.f));
  track.At(1'043'000, 1.f / 60.f);
  track.At(1'070'000, 1.f / 60.f);
  CHECK(track.LastTrace().put == Track::Put::Jump);
  CHECK(track.LastTrace().putM == doctest::Approx(5.f).epsilon(0.1));
  // A stamp not past the newest: started over.
  const auto back = track.Push(At(5, 1'090'000, 6.f, 10.f));
  CHECK(back.restart == Track::Restart::ClockBack);
  CHECK(back.gapS == doctest::Approx(-0.009f).epsilon(0.01));
  // 3 s on, 40 m off its guess (standing at 6 m): a new stream.
  track.Push(At(6, 1'123'000, 6.f));
  const auto fresh = track.Push(At(7, 4'123'000, 46.f));
  CHECK(fresh.restart == Track::Restart::NewStream);
  CHECK(fresh.gapS == doctest::Approx(3.f));
  CHECK(fresh.apartM == doctest::Approx(40.f).epsilon(0.01));
  track.At(4'200'000, 1.f / 60.f);
  CHECK(track.LastTrace().put == Track::Put::First);
  CHECK(track.LastTrace().putM > 30.f);
}

TEST_CASE("a car heard again where it stood goes on settling, never put") {
  // 16 m/s to a stand within one state's gap (a wall), states every 33 ms
  // 30 ms on the way; 50 ms into the stand one gap of 100 ms (a long frame
  // of the driver's: longer than a standing car's guess lasts) while the
  // copy is still settling back from the wall (4 cm past it: the stop the
  // states show is taken at their pace). Its stream goes on: no frame moves
  // the copy other than by its own speed (put there, it jumped 0.67 m in a
  // frame; the wall's copy 530 m/s2, 7f23b7aae).
  sync::VehicleTrack track;
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  std::uint32_t seq = 0;
  float x = 0.f;
  constexpr std::uint64_t kStopUs = 3'000'000;
  for (std::uint64_t t = 1'000'000; t < 6'000'000;) {
    const float speed = t < kStopUs ? 16.f : 0.f;
    sent.emplace_back(t + 30'000, At(++seq, t, x, speed));
    x += speed * 0.033f;
    t += t >= kStopUs + 50'000 && t < kStopUs + 100'000 ? 100'000 : 33'000;
  }
  std::size_t heard = 0;
  double worstPut = 0.0, offAtGap = 0.0, offAtEnd = 0.0;
  bool gapEnded = false;
  std::optional<std::pair<float, float>> last; // the copy's position and speed
  constexpr float kStepS = 1.f / 60.f;
  for (std::uint64_t now = 1'500'000; now < 5'800'000; now += 16'667) {
    for (; heard < sent.size() && sent[heard].first <= now; ++heard)
      track.Push(sent[heard].second);
    const auto render = now - 100'000;
    const auto view = track.At(render, kStepS);
    const float off = std::abs(view.position.x - track.ReferenceAt(render).position.x);
    if (last)
      worstPut =
          std::max<double>(worstPut, std::abs(view.position.x - last->first -
                                              (last->second + view.velocity.x) * kStepS / 2));
    if (render >= kStopUs + 150'000 && !gapEnded) {
      offAtGap = off;
      gapEnded = true;
    }
    offAtEnd = off;
    last = {view.position.x, view.velocity.x};
  }
  MESSAGE("a car standing heard again after a long frame: "
          << offAtGap << " m off as the gap ends, moved other than by its speed " << worstPut
          << " m at most in a frame, " << offAtEnd << " m off at the end");
  CHECK(offAtGap > 0.02); // still settling: a put would move it 10 times worstPut's bound
  CHECK(worstPut < 0.002);
  CHECK(offAtEnd < 0.1);
}

TEST_CASE("a copy moves by the step it is given: a hitch's, none") {
  using Track = sync::VehicleTrack;
  Track track;
  // 15 m/s, states every 33 ms, drawn every 16 ms 100 ms behind (the states
  // up to 100 ms past the moment drawn heard; a track keeps kMaxSamples).
  std::uint64_t t = 1'000'000;
  std::vector<proto::VehicleState> states;
  for (std::uint32_t seq = 1; seq <= 150; ++seq, t += 33'000)
    states.push_back(At(seq, t, 15.f * static_cast<float>(t - 1'000'000) / 1e6f, 15.f));
  std::size_t heard = 0;
  const auto at = [&](std::uint64_t us, float step) {
    while (heard < states.size() && states[heard].timeUs <= us + 100'000)
      track.Push(states[heard++]);
    return track.At(us, step);
  };
  std::uint64_t us = 1'100'000;
  for (; us < 1'500'000; us += 16'000)
    at(us, 0.016f);
  // A frame 377 ms long in real time whose engine moved 33 ms: the copy
  // goes 33 ms on at 15 m/s, not 377 ms.
  const float before = at(us, 0.016f).position.x;
  us += 377'000;
  const auto hitch = at(us, 0.033f);
  CHECK(hitch.position.x - before == doctest::Approx(15.f * 0.033f).epsilon(0.05));
  CHECK(hitch.velocity.x == doctest::Approx(15.f).epsilon(0.02)); // no change of speed
  // A step of 0 (no time passed for the engine): it stays.
  us += 16'000;
  const auto paused = at(us, 0.f);
  CHECK(paused.position.x == hitch.position.x);
  // Then it catches up on the states at under 1 g, forward.
  float lastV = paused.velocity.x, worst = 0.f;
  for (us += 16'000; us < t - 100'000; us += 16'000) {
    const auto view = at(us, 0.016f);
    worst = std::max(worst, std::abs(view.velocity.x - lastV) / 0.016f);
    CHECK(view.velocity.x > 13.f); // caught up going on, never held back
    lastV = view.velocity.x;
  }
  CHECK(worst < Track::kCorrectAccel + 0.5f);
  CHECK(at(us, 0.016f).position.x ==
        doctest::Approx(track.ReferenceAt(us).position.x).epsilon(0.001));
}

TEST_CASE("a state no car can be in is dropped: not finite, or beyond any world") {
  sync::VehicleTrack track;
  const float nan = std::numeric_limits<float>::quiet_NaN();
  const float inf = std::numeric_limits<float>::infinity();
  track.Push(At(1, 1'000'000, nan));
  CHECK(track.Empty());
  track.Push(At(2, 1'000'000, 0.f, inf));
  CHECK(track.Empty());
  track.Push(At(3, 1'000'000, 2.0e6f));
  CHECK(track.Empty());
  auto turned = At(4, 1'000'000, 0.f);
  turned.orientation.r = nan;
  track.Push(turned);
  CHECK(track.Empty());
  CHECK_FALSE(track.At(1'000'000).valid);
  // One among good ones: the car goes on along its last good state.
  track.Push(At(5, 1'000'000, 1.f, 10.f));
  track.Push(At(6, 1'100'000, nan, 10.f));
  const auto view = track.At(1'200'000);
  REQUIRE(view.valid);
  CHECK(view.extrapolated);
  CHECK(view.position.x == doctest::Approx(3.f)); // 200 ms past it
}

TEST_CASE("the moment a car is drawn at spreads a step of the clock over frames") {
  sync::RenderClock clock;
  constexpr std::uint64_t kFrame = 33'333;
  std::uint64_t local = 5'000'000, target = 1'000'000;
  CHECK(clock.At(local, target) == target);
  // A steady clock: the moment follows it exactly.
  for (int i = 0; i < 10; ++i) {
    local += kFrame;
    target += kFrame;
    CHECK(clock.At(local, target) == target);
  }
  // The estimate steps 20 ms ahead: never more than a tenth of a frame more
  // per frame, always forward, and caught up within 7 frames.
  // (The step's own frame counts: a clock that took it at once passed here,
  // 2026-12-24.)
  std::uint64_t last = target;
  target += 20'000;
  int frames = 0;
  while (last + 1 < target && frames < 100) {
    local += kFrame;
    target += kFrame;
    const auto now = clock.At(local, target);
    CHECK(now > last);
    CHECK(now - last <= kFrame + kFrame / 10 + 1);
    last = now;
    ++frames;
  }
  CHECK(frames >= 6);
  CHECK(frames <= 7);
  CHECK(clock.SnappedUs() == 0);
  // A jump (a loading screen, a new clock): taken at once, and said.
  target += 2'000'000;
  local += kFrame;
  CHECK(clock.At(local, target) == target);
  CHECK(clock.SnappedUs() ==
        doctest::Approx(2'000'000 - static_cast<double>(kFrame)).epsilon(0.01));
  // Behind it as well as ahead; then it goes on as steadily.
  target -= 1'000'000;
  local += kFrame;
  CHECK(clock.At(local, target) == target);
  CHECK(clock.SnappedUs() < -900'000);
  target += kFrame;
  local += kFrame;
  CHECK(clock.At(local, target) == target);
  CHECK(clock.SnappedUs() == 0);
  // Our own clock started again (another game): as the first time.
  CHECK(clock.At(1'000, target + 50'000) == target + 50'000);
}

// The follower (0.4.1's drawing) as it is put somewhere, not eased there.
TEST_CASE("a copy put where its car is faces and moves as the car does, at once") {
  const auto turned = [](float yaw) {
    return proto::Quat{0.f, 0.f, std::sin(yaw / 2.f), std::cos(yaw / 2.f)};
  };
  sync::VehicleTrack track;
  track.Push({.seq = 1,
              .timeUs = 1'000'000,
              .position = {5.f, 7.f, 1.f},
              .orientation = turned(1.f),
              .velocity = {0.f, 10.f, 0.f}});
  track.Push({.seq = 2,
              .timeUs = 1'100'000,
              .position = {5.f, 8.f, 1.f},
              .orientation = turned(1.f),
              .velocity = {0.f, 10.f, 0.f}});
  auto view = track.At(1'000'000);
  REQUIRE(view.valid);
  CHECK(pose::Angle(view.orientation, turned(1.f)) < 0.001f);
  CHECK(view.velocity.y == doctest::Approx(10.f).epsilon(0.05));
  for (std::uint64_t at = 1'010'000; at <= 1'100'000; at += 10'000)
    view = track.At(at);
  // Its game put the car 200 m off, turned round, driving east.
  for (std::uint32_t k = 0; k < 3; ++k)
    track.Push({.seq = 3 + k,
                .timeUs = 1'200'000 + k * 100'000ull,
                .position = {205.f + 12.f * 0.1f * static_cast<float>(k), 8.f, 30.f},
                .orientation = turned(-2.f),
                .velocity = {12.f, 0.f, 0.f}});
  for (std::uint64_t at = 1'110'000; at <= 1'210'000; at += 10'000)
    view = track.At(at);
  CHECK(view.position.x == doctest::Approx(205.1f).epsilon(0.002));
  CHECK(view.position.z == doctest::Approx(30.f).epsilon(0.002));
  CHECK(view.velocity.x == doctest::Approx(12.f).epsilon(0.05));
  CHECK(std::fabs(view.velocity.y) < 0.5f);
  CHECK(pose::Angle(view.orientation, turned(-2.f)) < 0.01f);
}

// A quest places the car, or its game takes it out of a wall: elsewhere, its
// heading a little other. That is no turning to carry on with.
TEST_CASE("a car put elsewhere facing a little otherwise does not spin") {
  const auto turned = [](float yaw) {
    return proto::Quat{0.f, 0.f, std::sin(yaw / 2.f), std::cos(yaw / 2.f)};
  };
  for (const float metres : {10.f, 200.f}) {
    for (const float turn : {0.1f, 0.5f, -0.5f, 1.5f, 3.f}) {
      CAPTURE(metres);
      CAPTURE(turn);
      sync::VehicleTrack track;
      std::uint32_t seq = 0;
      constexpr std::uint64_t kGap = 33'333, kFrom = 1'000'000, kPut = kFrom + 10 * kGap;
      const auto say = [&](std::uint64_t at) {
        const auto since = static_cast<float>(at - kFrom) / 1e6f;
        if (at < kPut)
          track.Push({.seq = ++seq,
                      .timeUs = at,
                      .position = {0.f, 10.f * since, 0.f},
                      .orientation = turned(0.f),
                      .velocity = {0.f, 10.f, 0.f}});
        else
          track.Push({.seq = ++seq,
                      .timeUs = at,
                      .position = {metres, 10.f * since, 0.f},
                      .orientation = turned(turn),
                      .velocity = {0.f, 10.f, 0.f}});
      };
      std::uint64_t said = kFrom;
      float worst = 0.f;
      for (std::uint64_t at = kFrom; at < kPut + 2'000'000; at += 16'667) {
        for (; said <= at + 100'000; said += kGap) // heard 100 ms ahead of its drawing
          say(said);
        const auto view = track.At(at, 0.016667f);
        worst = std::max(worst, pose::Angle(view.orientation, turned(at > kPut ? turn : 0.f)));
      }
      CHECK(worst < 0.02f);
    }
  }
}

namespace {
// A shared LCG: the same draws on every standard library.
struct Lcg {
  std::uint64_t state;
  double Next() {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return static_cast<double>(state >> 11) / 9007199254740992.0;
  }
  double In(double lo, double hi) { return lo + (hi - lo) * Next(); }
};

// When a game reads its clock for a frame: as the call comes (0.4.0: a
// script tick runs anywhere in its frame, 0 to 24 ms after it began on a
// loaded game, riderec-61), or once as the frame begins (Runtime::FrameUs),
// give or take `spreadMs` either way (what runs between our read and the
// engine's own).
enum class Read { AtCall, AtFrame };

// How the passenger's copy is drawn: 0.4.0's drawing (VehicleTrack's
// AtBefore), or #1071's follower moved each frame by the engine's
// undilated step (Runtime::VehicleOf, engine::EngineStep), by our world's
// step (dilated in slow motion), or given no step (the render step, as
// with the feature "engine time" off).
enum class Copy { Before, Engine, World, Render };

struct Ride {
  double driverFps{30}, passengerFps{60};
  double speed{14};  // m/s, give or take 0.5
  double spreadMs{}; // Read::AtFrame
  bool hitch{};      // one 587 ms frame of the passenger's (riderec-61)
  bool slowMotion{}; // the passenger's world at 0.2 from 8 to 14 s (its world step's)
  Copy copy{Copy::Before};
  std::uint64_t seed{11};
};

struct Shake {
  double worst{}, rms{}; // the drawn speed's change from frame to frame, m/s
  double afterHitch{};   // metres off the car's place 200 ms back, the frame after the hitch
  double off{};          // the same, at most, past 3 s after a hitch
};

// The engine's step for a frame `real` seconds long: its own, held at
// 36.8 ms through a hitch (riderec-61: a 587 ms frame), never dilated.
constexpr double kHitchEngineStep = 0.0368;

// A car on a road, its driver's and its passenger's frames random (each
// ±30 % of the rate's), its states 20 to 60 ms on the way and one in
// twenty lost. Drawn with 0.4.0's drawing (VehicleTrack) 200 ms behind, so
// that every frame is between two states: what changes the drawn speed
// from frame to frame is the moments alone.
Shake DrawnSpeed(Read read, const Ride &ride) {
  Lcg rng{ride.seed};
  const double v = ride.speed;
  const auto place = [v](double t) { return v * t - 0.5 / 0.7 * std::cos(0.7 * t); };
  const auto speed = [v](double t) { return v + 0.5 * std::sin(0.7 * t); };
  const auto moment = [&](double begun, double step) {
    const double late = read == Read::AtCall ? rng.In(0, std::min(0.024, 0.7 * step))
                                             : rng.In(-ride.spreadMs, ride.spreadMs) / 1e3;
    return static_cast<std::uint64_t>((begun + late) * 1e6);
  };
  struct Sent {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  // The driver's frames: its car where it is as each begins.
  for (double begun = 1.0; begun < 23.0;) {
    const double step = rng.In(0.7, 1.3) / ride.driverFps;
    const auto stamp = moment(begun, step);
    proto::VehicleState state{.seq = ++seq,
                              .timeUs = stamp,
                              .position = {static_cast<float>(place(begun)), 0.f, 0.f},
                              .velocity = {static_cast<float>(speed(begun)), 0.f, 0.f}};
    const auto transit = static_cast<std::uint64_t>(rng.In(20'000, 60'000));
    if (rng.Next() >= 0.05)
      sent.push_back({static_cast<std::uint64_t>(begun * 1e6) + transit, state});
    begun += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::VehicleTrack track;
  track.SetAsBefore(ride.copy == Copy::Before);
  std::size_t heard = 0;
  double lastX = 0.0, lastSpeed = 0.0, sum = 0.0, hitchAt = -10.0;
  int frames = 0, measured = 0, sinceHitch = 99;
  Shake shake;
  for (double begun = 3.0, step = 1.0 / ride.passengerFps; begun < 21.0;) {
    const auto local = moment(begun, step);
    while (heard < sent.size() && sent[heard].arrivalUs <= local)
      track.Push(sent[heard++].state);
    const double engine = sinceHitch == 0 ? kHitchEngineStep : step;
    const double dilation = ride.slowMotion && begun > 8.0 && begun < 14.0 ? 0.2 : 1.0;
    const float stepS = ride.copy == Copy::Engine  ? static_cast<float>(engine)
                        : ride.copy == Copy::World ? static_cast<float>(engine * dilation)
                                                   : -1.f;
    const auto view = track.Draw(local, local - 200'000, stepS);
    const double drawnSpeed = (view.position.x - lastX) / step;
    const double off = std::abs(view.position.x - place(begun - 0.2));
    if (sinceHitch == 0) {
      shake.afterHitch = off;
      hitchAt = begun;
    }
    if (frames >= 2 && begun > hitchAt + 3.0)
      shake.off = std::max(shake.off, off);
    if (frames >= 2 && sinceHitch > 1) {
      const double change = std::abs(drawnSpeed - lastSpeed);
      shake.worst = std::max(shake.worst, change);
      sum += change * change;
      ++measured;
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    ++sinceHitch;
    step = rng.In(0.7, 1.3) / ride.passengerFps;
    if (ride.hitch && frames == 300) {
      step = 0.587;
      sinceHitch = 0;
    }
    begun += step;
  }
  shake.rms = std::sqrt(sum / measured);
  return shake;
}
} // namespace

TEST_CASE("a car stamped and drawn at its frames' beginnings: no shake from a clock read late") {
  // Ride passes on anya (2026-12-23): the copy's speed changed by 1.5 to 3
  // m/s from frame to frame, a shake along the car. Read at the call, each
  // side's clock is late by however long its frame had run. Read as each
  // frame begins, it is the frame's own time at any rate, in slow motion
  // (the engine's step is not read) and after a hitch.
  for (const double fps : {20.0, 30.0, 60.0, 120.0}) {
    for (const double speed : {5.0, 14.0, 30.0}) {
      CAPTURE(fps);
      CAPTURE(speed);
      const Ride ride{.driverFps = fps, .passengerFps = 140.0 - fps, .speed = speed};
      const auto atCall = DrawnSpeed(Read::AtCall, ride);
      const auto atFrame = DrawnSpeed(Read::AtFrame, ride);
      MESSAGE(fps << " / " << 140.0 - fps << " fps, " << speed
                  << " m/s: speed change a frame read at the call rms " << atCall.rms << " (worst "
                  << atCall.worst << "), as the frame begins rms " << atFrame.rms << " (worst "
                  << atFrame.worst << ")");
      CHECK(atFrame.worst < 0.5);
      if (speed >= 14.0 && fps <= 60.0)
        CHECK(atCall.worst > 2.0); // 0.4.0's: the shake there was
    }
  }
}

TEST_CASE("a car drawn at its frames' beginnings is where it was after our own hitch") {
  // riderec-61: the passenger's 587 ms frame (its world 36.8 ms). The
  // steered moment fell behind and jumped; at the frame's beginning the car
  // is where the driver's was 200 ms before, the frame after. 0.4.0's
  // drawing moves it there in that frame (5.3 m at 9 m/s); #1071's copy
  // moves by the engine's step (36.8 ms) and closes the rest as a car can:
  // never faster than its bounds, on the car within 3 s.
  for (const double fps : {30.0, 60.0, 120.0}) {
    CAPTURE(fps);
    const auto before = DrawnSpeed(Read::AtFrame, {.passengerFps = fps, .hitch = true});
    CHECK(before.afterHitch < 0.05);
    CHECK(before.worst < 0.5);
    const auto copy =
        DrawnSpeed(Read::AtFrame, {.passengerFps = fps, .hitch = true, .copy = Copy::Engine});
    MESSAGE(fps << " fps, a 587 ms hitch: the copy " << copy.afterHitch
                << " m behind the frame after, speed change a frame at most " << copy.worst << ", "
                << copy.off << " m off past 3 s");
    CHECK(copy.afterHitch == doctest::Approx(14.0 * (0.587 - kHitchEngineStep)).epsilon(0.1));
    CHECK(copy.worst < 0.5);
    CHECK(copy.off < 0.1);
  }
}

TEST_CASE("a copy moved by the engine's time runs at the car's speed through our slow motion") {
  // Our world slowed (0.2: a Sandevistan, a scene), the driver's car is not:
  // the engine's step stays the real time (riderec-62: 34.0 ms of engine
  // time a frame against 6.8 ms of world), the copy at the car's speed,
  // into it and out of it. Moved by our world's step, it fell behind at
  // 80 % of its speed and snapped back 20 m later.
  for (const double fps : {30.0, 60.0}) {
    CAPTURE(fps);
    const auto engine =
        DrawnSpeed(Read::AtFrame, {.passengerFps = fps, .slowMotion = true, .copy = Copy::Engine});
    const auto world =
        DrawnSpeed(Read::AtFrame, {.passengerFps = fps, .slowMotion = true, .copy = Copy::World});
    MESSAGE(fps << " fps, slow motion 8 to 14 s: by the engine's step " << engine.off
                << " m off at most (speed change a frame " << engine.worst << "), by the world's "
                << world.off << " m (" << world.worst << ")");
    CHECK(engine.off < 0.1);
    CHECK(engine.worst < 0.5);
    CHECK(world.off > 5.0);
  }
}

namespace {
struct Freezes {
  int jumps{};          // frames whose drawn speed changed by more than 1.5 m/s
  double worst{};       // the drawn speed's largest change in a frame, m/s
  double off{};         // metres off the reference, at most
  double longestOff{};  // seconds, the longest stretch more than 0.1 m off it
  double slowest{99.0}; // the drawn speed's lowest, m/s
};

// The driver's game freezing 15 times in 60 s, 116 to 262 ms a frame, two
// to four in a row (car041's ride, 2026-12-23, stamps 259192786802 to
// 259193513814): its car's world moves the engine's 66 ms at most in such
// a frame, so its states say 15 m/s while the car covers a third of that
// road. The passenger at 30 fps (+-30 %), the car drawn 100 ms behind its
// states, each 20 to 60 ms on the way.
Freezes DriverFreezes(Copy copy) {
  Lcg rng{23};
  const auto speed = [](double t) { return 15.0 + 0.5 * std::sin(0.7 * t); };
  std::vector<double> freezeAt;
  for (double t = 3.0; freezeAt.size() < 15; t += rng.In(1.5, 5.0)) {
    const int run = static_cast<int>(rng.In(1.0, 4.99));
    for (int i = 0; i < run && freezeAt.size() < 15; ++i)
      freezeAt.push_back(t + 0.3 * i);
  }
  struct Sent {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  double x = 0.0;
  std::size_t next = 0;
  for (double begun = 1.0; begun < 63.0;) {
    proto::VehicleState state{.seq = ++seq,
                              .timeUs = static_cast<std::uint64_t>(begun * 1e6),
                              .position = {static_cast<float>(x), 0.f, 0.f},
                              .velocity = {static_cast<float>(speed(begun)), 0.f, 0.f}};
    sent.push_back({state.timeUs + static_cast<std::uint64_t>(rng.In(20'000, 60'000)), state});
    double step = rng.In(0.7, 1.3) / 30.0;
    if (next < freezeAt.size() && begun >= freezeAt[next]) {
      step = rng.In(0.116, 0.262);
      ++next;
    }
    x += speed(begun) * std::min(step, 0.066); // the engine's longest step
    begun += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::VehicleTrack track;
  track.SetAsBefore(copy == Copy::Before);
  std::size_t heard = 0;
  double lastX = 0.0, lastSpeed = 0.0, offSince = -1.0;
  int frames = 0;
  Freezes result;
  for (double begun = 3.0, step = 1.0 / 30; begun < 62.0;) {
    const auto local = static_cast<std::uint64_t>(begun * 1e6);
    while (heard < sent.size() && sent[heard].arrivalUs <= local)
      track.Push(sent[heard++].state);
    const auto target = local - 100'000;
    const auto view =
        track.Draw(local, target, copy == Copy::Before ? -1.f : static_cast<float>(step));
    const double drawnSpeed = (view.position.x - lastX) / step;
    const double off = std::abs(view.position.x - track.ReferenceAt(target).position.x);
    if (frames >= 2) {
      const double change = std::abs(drawnSpeed - lastSpeed);
      result.worst = std::max(result.worst, change);
      result.jumps += change > 1.5 ? 1 : 0;
      result.slowest = std::min(result.slowest, drawnSpeed);
      result.off = std::max(result.off, off);
      if (off > 0.1 && offSince < 0.0)
        offSince = begun;
      if (off <= 0.1)
        offSince = -1.0;
      if (offSince >= 0.0)
        result.longestOff = std::max(result.longestOff, begun - offSince);
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    step = rng.In(0.7, 1.3) / 30.0;
    begun += step;
  }
  return result;
}
} // namespace

namespace {
struct Scanned {
  double off{};       // metres off the car's own place (as drawn, so late), at most
  double inScan{};    // the same from 1 s into the scan to its end
  double after{};     // the same from 2 s after it on
  double backward{};  // metres it ever went back
  int put{};          // frames it was put there, not moved
  double crawl{99.0}; // its drawn speed, mean from 1 s into the scan to its end
};

// The driver's world slowed to 0.03 from 8 to 13 s (a V scans in its car or
// beside it: its game's own dilation, eased in over 0.2 s, out at once), its
// car at `speed`, its frames at 30 a second (+-30 %) all along. The states
// say the car's speed in real time (`real`), or as the slowed physics reads
// it, undilated.
Scanned ThroughAScan(double speed, bool real, std::uint64_t seed = 41, double fps = 30.0) {
  Lcg rng{seed};
  const auto world = [](double t) {
    return t < 8.0 || t >= 13.0 ? 1.0 : std::max(0.03, 1.0 - (t - 8.0) / 0.2 * 0.97);
  };
  std::vector<double> places; // each ms
  double x = 0.0;
  for (int ms = 0; ms < 20'000; ++ms) {
    places.push_back(x);
    x += speed * world(ms / 1e3) / 1e3;
  }
  const auto place = [&](double t) { return places[static_cast<std::size_t>(t * 1e3)]; };
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  std::uint32_t seq = 0;
  for (double begun = 1.0; begun < 19.0; begun += rng.In(0.7, 1.3) / 30.0) {
    const auto stamp = static_cast<std::uint64_t>(begun * 1e6);
    sent.emplace_back(
        stamp + static_cast<std::uint64_t>(rng.In(20'000, 60'000)),
        proto::VehicleState{
            .seq = ++seq,
            .timeUs = stamp,
            .position = {static_cast<float>(place(begun)), 0.f, 0.f},
            .velocity = {static_cast<float>(real ? speed * world(begun) : speed), 0.f, 0.f}});
  }
  std::ranges::stable_sort(sent, {}, [](const auto &one) { return one.first; });
  sync::VehicleTrack track;
  std::size_t heard = 0;
  double lastX = 0.0, crawled = 0.0, crawledS = 0.0;
  int frames = 0;
  Scanned result;
  for (double begun = 3.0, step = 1.0 / fps; begun < 18.0;) {
    const auto local = static_cast<std::uint64_t>(begun * 1e6);
    while (heard < sent.size() && sent[heard].first <= local)
      track.Push(sent[heard++].second);
    const auto view = track.Draw(local, local - 100'000, static_cast<float>(step));
    const double off = std::abs(view.position.x - place(begun - 0.1));
    if (frames >= 2) {
      const double moved = view.position.x - lastX;
      result.off = std::max(result.off, off);
      result.backward = std::max(result.backward, -moved);
      result.put += std::abs(moved) > 3.0 * speed * step + 0.5 ? 1 : 0;
      if (begun > 9.0 && begun < 13.0) {
        result.inScan = std::max(result.inScan, off);
        crawled += moved;
        crawledS += step;
      }
      if (begun > 15.0)
        result.after = std::max(result.after, off);
    }
    lastX = view.position.x;
    ++frames;
    step = rng.In(0.7, 1.3) / fps;
    begun += step;
  }
  result.crawl = crawled / crawledS;
  return result;
}
} // namespace

TEST_CASE("a car whose driver's world a scan slows crawls on the others' games, and goes on") {
  for (const double speed : {10.0, 25.0, 40.0}) {
    CAPTURE(speed);
    const auto real = ThroughAScan(speed, true);
    const auto raw = ThroughAScan(speed, false);
    for (const auto &[how, copy] :
         {std::pair{std::string("in real time"), real}, std::pair{std::string("undilated"), raw}})
      MESSAGE(speed << " m/s through a scan, its speed said " << how << ": off by " << copy.off
                    << " m at most, " << copy.inScan << " in it, " << copy.after
                    << " after; back by " << copy.backward << " m a frame, put " << copy.put
                    << " times, at " << copy.crawl << " m/s in it");
    CHECK(real.put == 0);
    CHECK(real.backward < 0.01);
    CHECK(real.inScan < 0.3);
    CHECK(real.after < 0.1);
    CHECK(real.crawl == doctest::Approx(0.03 * speed).epsilon(0.1));
    // As it was said until 2026-12-24: put back by its car's length and more.
    CHECK(raw.off > 4.0);
  }
}

TEST_CASE("a car's speed that changes between two frames of ours is taken all the same") {
  // The scan's end on a passenger at 28 fps (pair-scan-bubble-driver,
  // 2026-12-26): the states went from 0.5 to 17 m/s within 34 ms, and no
  // frame fell between those two: seen by none, the change was taken for a
  // correction, at 8 m/s2; the copy fell 6.75 m behind its car and was back
  // on it 2.5 s later.
  for (const double fps : {20.0, 28.0, 60.0}) {
    double worst = 0.0;
    int put = 0;
    for (std::uint64_t seed = 1; seed <= 40; ++seed) {
      const auto copy = ThroughAScan(17.0, true, seed, fps);
      worst = std::max(worst, copy.off);
      put += copy.put;
    }
    MESSAGE(fps << " fps, 40 scans: the copy off its car by " << worst << " m at most, put " << put
                << " times");
    CHECK(worst < 0.8);
    CHECK(put == 0);
  }
}

TEST_CASE("a copy rides through the driver's freezes as a car, not stopping and leaping") {
  // car041's ride: 0.4.0's drawing copied each freeze, the car stopping and
  // leaping on (41 speed jumps over 1.5 m/s, the worst 22). #1071's copy
  // keeps the speed the states say, finds itself ahead of the frozen
  // reference, and falls back onto it braking at kCorrectAccel at most.
  const auto before = DriverFreezes(Copy::Before);
  const auto copy = DriverFreezes(Copy::Engine);
  MESSAGE("15 driver freezes in 60 s: 0.4.0's drawing "
          << before.jumps << " speed jumps over 1.5 m/s (worst " << before.worst << ", down to "
          << before.slowest << " m/s); the copy " << copy.jumps << " (worst " << copy.worst
          << ", down to " << copy.slowest << " m/s), " << copy.off
          << " m off the reference at most, back within "
          << "0.1 m after " << copy.longestOff << " s at most");
  CHECK(before.jumps > 10);
  CHECK(copy.jumps == 0);
  CHECK(copy.worst < 1.0);
  CHECK(copy.off < sync::VehicleTrack::kSnapM / 2);
  CHECK(copy.longestOff < 3.5);
  CHECK(copy.slowest > 5.0);
}

TEST_CASE("a car drawn at its frames' beginnings, our read off the engine's by a spread") {
  // Between our read (RED4ext's Running update) and the engine's own runs
  // what the other plugins do and the loop's own work: each frame's moment
  // off by up to `spreadMs`. With 0.4.0's drawing the speed changes by
  // about speed x 2 spread / step from frame to frame (the rows of the first
  // ride with this build give the spread). #1071's copy moves by the
  // engine's own step, which our read's spread is not in, and takes the
  // moment's error at kCorrectAccel at most; given no step (the render
  // step: "engine time" off), the spread is in its motion again.
  for (const double fps : {60.0, 120.0}) {
    for (const double spread : {0.1, 0.25, 1.0}) {
      CAPTURE(fps);
      CAPTURE(spread);
      Ride ride{.driverFps = 30, .passengerFps = fps, .speed = 14, .spreadMs = spread};
      const auto before = DrawnSpeed(Read::AtFrame, ride);
      ride.copy = Copy::Engine;
      const auto engine = DrawnSpeed(Read::AtFrame, ride);
      ride.copy = Copy::Render;
      const auto render = DrawnSpeed(Read::AtFrame, ride);
      MESSAGE(fps << " fps, our read off by up to " << spread << " ms: speed change a frame rms "
                  << before.rms << " m/s (worst " << before.worst << "); the copy by the "
                  << "engine's step " << engine.rms << " (" << engine.worst << "), by the render "
                  << "step " << render.rms << " (" << render.worst << ")");
      CHECK(before.worst < 14.0 * 6.0 * spread / 1e3 * fps + 0.5);
      CHECK(engine.rms < 0.1);
      CHECK(engine.worst < 0.5);
      CHECK(engine.off < 0.1);
      if (spread >= 0.25)
        CHECK(render.rms > 2.0 * engine.rms);
    }
  }
}

namespace {
struct Paced {
  double guesses{};     // share of frames drawn past the newest state
  double fastest{};     // the delay's change over the time passing, at most
  std::uint64_t most{}; // the longest delay
};

// A driver's car states at `fps` (each frame ±20 %), `lostShare` of them
// lost, each `transitLoUs` to `transitHiUs` on the way; the passenger's
// frames at 60 (±30 %). Drawn `fixedUs` behind, or as far as the car's own
// stream needs (a sync::Track fed with its states, as Runtime::VehicleOf).
Paced CarDelay(double fps, double transitLoUs, double transitHiUs, double lostShare,
               std::uint64_t fixedUs = 0) {
  Lcg rng{5};
  struct Sent {
    std::uint64_t arrivalUs, stampUs;
    std::uint32_t seq;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  for (double begun = 1.0; begun < 31.0; begun += rng.In(0.8, 1.2) / fps) {
    const auto stamp = static_cast<std::uint64_t>(begun * 1e6);
    ++seq;
    if (rng.Next() >= lostShare)
      sent.push_back(
          {stamp + static_cast<std::uint64_t>(rng.In(transitLoUs, transitHiUs)), stamp, seq});
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::Track pace(30, sync::VehicleTrack::kDelaySlew);
  std::size_t heard = 0;
  std::uint64_t newest = 0, lastNow = 0;
  double lastDelay = -1.0;
  int frames = 0, guesses = 0;
  Paced paced;
  for (std::uint64_t now = 1'500'000; now < 30'000'000;
       now += static_cast<std::uint64_t>(rng.In(0.7, 1.3) / 60 * 1e6)) {
    for (; heard < sent.size() && sent[heard].arrivalUs <= now; ++heard) {
      const auto &one = sent[heard];
      if (one.stampUs <= newest)
        continue; // overtaken
      newest = one.stampUs;
      const float x = 14.f * static_cast<float>(one.stampUs) / 1e6f;
      pace.Push({.seq = one.seq, .timeUs = one.stampUs, .position = {x, 0.f, 0.f}}, one.arrivalUs);
    }
    pace.At(now);
    const auto delay = fixedUs ? fixedUs : pace.DelayUs();
    if (now > 6'000'000) {
      ++frames;
      guesses += now - delay > newest ? 1 : 0;
      if (lastDelay >= 0.0)
        paced.fastest = std::max(paced.fastest, std::abs(static_cast<double>(delay) - lastDelay) /
                                                    static_cast<double>(now - lastNow));
      paced.most = std::max(paced.most, delay);
    }
    lastDelay = static_cast<double>(delay);
    lastNow = now;
  }
  paced.guesses = static_cast<double>(guesses) / frames;
  return paced;
}
} // namespace

TEST_CASE("a car is drawn as far back as its own stream needs, its delay moving gently") {
  // riderec-61: car states 33 to 85 ms apart; drawn with its driver's body's
  // delay (66 ms, the body's stream at 30 a second), 2063 of 2230 frames
  // were guesses past the newest state.
  for (const double fps : {20.0, 23.0, 30.0, 60.0}) {
    CAPTURE(fps);
    const auto own = CarDelay(fps, 20'000, 60'000, 0.05);
    const auto body = CarDelay(fps, 20'000, 60'000, 0.05, 66'000);
    MESSAGE(fps << " fps: past the newest state on " << own.guesses * 100 << " % of frames ("
                << body.guesses * 100 << " % at 66 ms), delay up to " << own.most / 1000 << " ms");
    CHECK(own.guesses < 0.04);                                   // about the lost states
    CHECK(own.fastest <= sync::VehicleTrack::kDelaySlew + 1e-4); // a microsecond rounded
    if (fps <= 30.0)
      CHECK(body.guesses > 0.25);
  }
  // Its driver's body's delay, the floor, rises from 66 to 250 ms and falls
  // back: the car's delay follows at kDelaySlew at most either way.
  {
    sync::Track pace(30, sync::VehicleTrack::kDelaySlew);
    std::uint32_t seq = 0;
    double last = -1.0, fastest = 0.0;
    std::uint64_t most = 0;
    for (std::uint64_t now = 1'000'000; now < 20'000'000; now += 16'667) {
      if (now % 33'333 < 16'667)
        pace.Push({.seq = ++seq, .timeUs = now - 30'000, .position = {}}, now);
      pace.FloorDelay(now > 5'000'000 && now < 12'000'000 ? 250'000 : 66'000);
      pace.At(now);
      const auto delay = static_cast<double>(pace.DelayUs());
      if (last >= 0.0 && now > 2'000'000)
        fastest = std::max(fastest, std::abs(delay - last) / 16'667.0);
      most = std::max(most, pace.DelayUs());
      last = delay;
    }
    CHECK(fastest <= sync::VehicleTrack::kDelaySlew + 1e-4);
    CHECK(most >= 240'000); // it got there
  }
  // A link that holds states up to 600 ms: no further back than the cap.
  const auto bad = CarDelay(23, 0, 600'000, 0.05);
  CHECK(bad.most <= sync::Track::kMaxDelayUs);
  CHECK(bad.fastest <= sync::VehicleTrack::kDelaySlew + 1e-4); // a microsecond rounded
}

TEST_CASE("a game frozen while its car moves says so: when") {
  netcode::FrozenWatch watch;
  constexpr std::uint64_t kTick = 5'000'000, kAfter = netcode::FrozenWatch::kAfterUs;
  CHECK_FALSE(watch.Due(kTick + 1'000'000, kTick)); // no car
  watch.Said(At(1, 1'000'000, 0.f, 0.f));
  CHECK_FALSE(watch.Due(kTick + 1'000'000, kTick)); // standing: nothing to tell
  watch.Said(At(2, 1'033'000, 0.f, 9.f));
  CHECK_FALSE(watch.Due(kTick + kAfter - 1, kTick)); // a slow frame
  CHECK(watch.Due(kTick + kAfter, kTick));
  CHECK_FALSE(watch.Due(kTick + kAfter + 20'000, kTick)); // 20 times a second
  CHECK(watch.Due(kTick + kAfter + netcode::FrozenWatch::kEveryUs, kTick));
  CHECK_FALSE(watch.Due(kTick + 1'000'000, kTick + 990'000)); // ticking again
  // For 2 s in all, however long the freeze: heard once is enough.
  int said = 0;
  for (std::uint64_t now = kTick; now < kTick + 20'000'000; now += 1'000)
    if (watch.Due(now, kTick)) {
      ++said;
      CHECK(now < kTick + netcode::FrozenWatch::kForUs);
    }
  CHECK(said > 30);
  CHECK(said < 40);
  watch.Out();
  CHECK_FALSE(watch.Due(kTick + 3'000'000, kTick)); // our V left it at speed
}

TEST_CASE("a frozen game's last car state, said again, reaches the others as it was") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41905, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", 41905, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::VehicleState> heard;
  const auto turn = [&](int times) {
    for (int i = 0; i < times; ++i) {
      host->Update(std::chrono::milliseconds(1));
      for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
        if (const auto *car = std::get_if<events::RemoteVehicle>(&event))
          heard.push_back(car->vehicle);
    }
  };
  for (int i = 0; i < 400 && !guest->IsJoined(); ++i)
    turn(1);
  REQUIRE(guest->IsJoined());
  host->RepeatLocalVehicle(); // nothing said yet: nothing to repeat
  turn(20);
  CHECK(heard.empty());
  auto car = At(0, 0, 5.f, 12.f);
  host->SetLocalSeat({.vehicle = 7, .seat = 8});
  host->SendLocalVehicle(car);
  turn(20);
  REQUIRE(heard.size() == 1);
  // As a frozen game does, kAfterUs later: sooner, the referee every test
  // runs under calls it a double send (referee_test.cpp).
  const auto until = net::NowUs() + netcode::FrozenWatch::kAfterUs;
  while (net::NowUs() < until)
    turn(1);
  REQUIRE(heard.size() == 1);
  host->RepeatLocalVehicle();
  turn(20);
  REQUIRE(heard.size() == 2);
  CHECK(heard[1] == heard[0]);
  sync::VehicleTrack track;
  CHECK_FALSE(track.Push(heard[0]).frozen);
  CHECK(track.Push(heard[1]).frozen);
  CHECK_FALSE(track.Push(heard[1]).frozen); // said once
}

namespace {
// Two endpoints on a clock of their own: a host at the wheel at 12 m/s for a
// second, its net thread as the plugin's (FrozenWatch, then the endpoint),
// its game then frozen; what its guest hears of the car meanwhile.
struct ThreadClock : net::ClockSource {
  std::uint64_t now = net::PeekNowUs();
  ThreadClock() { net::SetThreadClock(this); }
  ~ThreadClock() override { net::SetThreadClock(nullptr); }
  std::uint64_t Now() override { return now; }
  std::uint64_t Peek() override { return now; }
};
struct FrozenDrive {
  enum class How { Driving, LeftIt, LoadsASave };
  int states{}, repeats{};  // heard before the freeze; said again in it
  std::uint64_t oldestUs{}; // how old the last repeat came
  int known{};              // times the copy was told of a freeze
  bool newStream{};         // the drive after it: put, not gone on
};
FrozenDrive DriveAndFreeze(FrozenDrive::How how, double seconds) {
  using How = FrozenDrive::How;
  FrozenDrive out;
  ThreadClock clock;
  std::string error;
  const auto port = test::NextPort();
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(guest, error);
  sync::VehicleTrack track;
  std::uint32_t newest = 0;
  bool frozen = false;
  const auto pass = [&] {
    clock.now += 5'000;
    host->Update(std::chrono::milliseconds(0));
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *car = std::get_if<events::RemoteVehicle>(&event)) {
        if (frozen && car->vehicle.seq == newest) {
          ++out.repeats;
          out.oldestUs = std::max(out.oldestUs, clock.now - car->vehicle.timeUs);
        } else {
          ++out.states;
        }
        newest = car->vehicle.seq;
        const auto pushed = track.Push(car->vehicle);
        out.known += pushed.frozen;
        out.newStream |= pushed.restart != sync::VehicleTrack::Restart::None;
      }
  };
  for (int i = 0; i < 2'000 && !guest->IsJoined(); ++i)
    pass();
  REQUIRE(guest->IsJoined());

  netcode::FrozenWatch watch;
  float x = 0.f;
  std::uint64_t tick = clock.now;
  const auto drive = [&](int ticks) {
    for (int i = 0; i < ticks; ++i) {
      tick = clock.now;
      const auto car = At(0, 0, x += 0.36f, 12.f);
      host->SendLocalVehicle(car);
      watch.Said(car);
      for (int n = 0; n < 6; ++n)
        pass();
    }
  };
  host->SetLocalSeat({.vehicle = 7, .seat = 8});
  drive(33);
  REQUIRE(out.states > 25);
  if (how == How::LeftIt) {
    // Out of it as it rolls; its last state was read in that very tick.
    host->SetLocalSeat({});
    watch.Out();
    const auto rolling = At(0, 0, x += 0.36f, 12.f);
    host->SendLocalVehicle(rolling);
    watch.Said(rolling);
    for (int n = 0; n < 200; ++n) { // a second on foot, its game running
      tick = clock.now;
      pass();
    }
  }
  frozen = true;
  for (const auto until = clock.now + static_cast<std::uint64_t>(seconds * 1e6);
       clock.now < until;) {
    if (watch.Due(net::NowUs(), tick))
      host->RepeatLocalVehicle();
    pass();
  }
  if (how == How::LoadsASave) {
    // The loaded world: nothing of the old one's car is said any more, by
    // whoever asks, until our V sits in one again.
    const int before = out.repeats;
    host->OurWorldAnew();
    host->RepeatLocalVehicle();
    host->SetLocalSeat({});
    host->RepeatLocalVehicle();
    for (int n = 0; n < 40; ++n)
      pass();
    CHECK(out.repeats == before);
  }
  frozen = false;
  if (how == How::Driving) {
    drive(10);
    CHECK(out.states > 35);
  }
  return out;
}
} // namespace

// (The referee every test runs under refuses a repeat past kLatestUs and a
// state 3 s behind the clock: tests/main.cpp.)
TEST_CASE("a freeze of 3 and of 8 s: the car's repeats end after 2 s, the drive goes on") {
  for (const double seconds : {3.0, 8.0}) {
    CAPTURE(seconds);
    const auto got = DriveAndFreeze(FrozenDrive::How::Driving, seconds);
    CHECK(got.repeats > 20);
    CHECK(got.oldestUs < 2'300'000);
    CHECK(got.known == 1);
    CHECK_FALSE(got.newStream);
  }
}

TEST_CASE("a save loaded for 13 s at the wheel: its car is not said for the whole of it") {
  // session-load-busy, rc-041f, 2026-12-24.
  const auto got = DriveAndFreeze(FrozenDrive::How::LoadsASave, 13.0);
  CHECK(got.repeats > 20); // (its first moment is a freeze like any other)
  CHECK(got.oldestUs < 2'300'000);
  CHECK(got.known == 1);
}

TEST_CASE("a freeze or a load on foot, the car left a second ago: nothing is said of it") {
  const auto got = DriveAndFreeze(FrozenDrive::How::LeftIt, 13.0);
  CHECK(got.repeats == 0);
  CHECK(got.known == 0);
}

namespace {
struct Rode {
  double worst{}; // the drawn speed's largest change in a frame, m/s
  double off{};   // m off the car at most, once it is heard again
  double slowest{99.0};
  int puts{};
};
// At `speed` on a straight road at 30 states a second, 30 ms on the way,
// drawn 100 ms behind at 60 fps; from 5 s, for `gapS`: frozen (its world one
// 66 ms step on), its last state said again from kAfterUs on if `told`; or
// its states lost while it drives on.
Rode Ride(float speed, float gapS, bool frozen, bool told) {
  sync::VehicleTrack track;
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  std::uint32_t seq = 0;
  const auto gapUs = static_cast<std::uint64_t>(gapS * 1e6f);
  float x = 0.f;
  bool done = false;
  for (std::uint64_t t = 1'000'000; t < 16'000'000;) {
    std::uint64_t step = 33'333;
    if (frozen || t < 5'000'000 || t >= 5'000'000 + gapUs)
      sent.emplace_back(t + 30'000, At(++seq, t, x, speed));
    if (frozen && !done && t >= 5'000'000) {
      done = true;
      step = gapUs;
      for (auto again = netcode::FrozenWatch::kAfterUs;
           told && again < std::min(gapUs, netcode::FrozenWatch::kForUs);
           again += netcode::FrozenWatch::kEveryUs)
        sent.emplace_back(t + again + 30'000, sent.back().second);
    }
    x += speed * static_cast<float>(std::min<std::uint64_t>(step, 66'000)) / 1e6f;
    t += step;
  }
  Rode rode;
  std::size_t heard = 0;
  std::optional<double> lastX, lastSpeed;
  for (std::uint64_t now = 2'000'000; now < 15'500'000; now += 16'667) {
    for (; heard < sent.size() && sent[heard].first <= now; ++heard)
      CHECK(track.Push(sent[heard].second).restart == sync::VehicleTrack::Restart::None);
    const auto view = track.Draw(now, now - 100'000, 1.f / 60.f);
    if (lastX) {
      const double drawn = (view.position.x - *lastX) * 60.0;
      if (lastSpeed)
        rode.worst = std::max(rode.worst, std::abs(drawn - *lastSpeed));
      if (now > 4'000'000)
        rode.slowest = std::min(rode.slowest, drawn);
      lastSpeed = drawn;
      rode.puts += track.LastTrace().put != sync::VehicleTrack::Put::None;
    }
    if (now > 5'000'000 + gapUs + 130'000)
      rode.off = std::max<double>(rode.off, track.LastTrace().offsetM);
    lastX = view.position.x;
  }
  return rode;
}
} // namespace

TEST_CASE("a frozen driver's car brakes and goes on with it, never put, however long") {
  for (const float speed : {5.f, 12.f, 25.f, 40.f})
    for (const float gapS : {0.3f, 0.6f, 1.f, 1.5f, 2.f, 3.f, 6.f}) {
      CAPTURE(speed);
      CAPTURE(gapS);
      const auto rode = Ride(speed, gapS, true, true);
      CHECK(rode.puts == 0);
      CHECK(rode.worst < 0.5); // 18 m/s2 at 60 fps: 0.3 m/s a frame
      CHECK(rode.off < sync::VehicleTrack::kFrozenSnapM);
      CHECK(rode.slowest > -0.5); // it waits for its car, never drives back to it
    }
}

TEST_CASE(
    "a frozen driver's car stays braked once its last repeat is past, the first ones lost too") {
  // Frozen from 3 s on, for good; its repeats end at 2 s, and only those from
  // `from` on arrive (a burst of loss).
  using Track = sync::VehicleTrack;
  using Watch = netcode::FrozenWatch;
  constexpr std::uint64_t kFroze = 3'000'000;
  for (const float speed : {5.f, 12.f, 25.f, 40.f})
    for (const std::uint64_t from : {std::uint64_t{0}, std::uint64_t{800'000},
                                     std::uint64_t{1'400'000}, Watch::kForUs - Watch::kEveryUs}) {
      CAPTURE(speed);
      CAPTURE(from);
      Track track;
      std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
      std::uint32_t seq = 0;
      std::uint64_t t = 1'000'000;
      for (; t < kFroze; t += 33'333)
        sent.emplace_back(t + 30'000, At(++seq, t, speed * static_cast<float>(t) / 1e6f, speed));
      const auto last = sent.back().second;
      for (auto again = Watch::kAfterUs; again < Watch::kForUs; again += Watch::kEveryUs)
        if (again >= from)
          sent.emplace_back(last.timeUs + again + 30'000, last);
      const auto known = last.timeUs + std::max(from, Watch::kAfterUs) + 30'000;
      std::size_t heard = 0;
      std::optional<double> lastX, lastSpeed, stood;
      double worst = 0;
      for (std::uint64_t now = 2'000'000; now < 20'000'000; now += 16'667) {
        for (; heard < sent.size() && sent[heard].first <= now; ++heard)
          track.Push(sent[heard].second);
        const auto view = track.Draw(now, now - 100'000, 1.f / 60.f);
        if (lastX) {
          const double drawn = (view.position.x - *lastX) * 60.0;
          if (lastSpeed) {
            worst = std::max(worst, std::abs(drawn - *lastSpeed));
            // Told, it brakes: never on at speed again, never back.
            if (now > known + 100'000)
              CHECK(drawn < *lastSpeed + 0.05);
            CHECK(drawn > -0.05);
          }
          lastSpeed = drawn;
        }
        lastX = view.position.x;
        // Standing by the time braking takes, and there from then on.
        if (now > known + 100'000 + static_cast<std::uint64_t>(speed / Track::kFrozenAccel * 1e6f) +
                      300'000) {
          if (!stood)
            stood = view.position.x;
          CHECK(view.position.x == doctest::Approx(*stood).epsilon(0.0001));
        }
      }
      CHECK(worst < 0.5);
    }
}

TEST_CASE("a pause menu stops every game: the ride goes on as if it had not") {
  // The driver opens it at 25 m/s; ours stops 60 ms later (the word's way)
  // and draws nothing; the driver's plays again `ours` ms before or after us.
  using Track = sync::VehicleTrack;
  for (const float pauseS : {0.25f, 0.8f, 3.f, 60.f})
    for (const int oursMs : {-30, 0, 40, 120}) {
      CAPTURE(pauseS);
      CAPTURE(oursMs);
      const auto pauseUs = static_cast<std::uint64_t>(pauseS * 1e6f);
      constexpr std::uint64_t kStop = 4'000'000;
      Track track;
      std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
      std::uint32_t seq = 0;
      float x = 0.f;
      for (std::uint64_t t = 1'000'000; t < kStop + pauseUs + 4'000'000;) {
        sent.emplace_back(t + 20'000, At(++seq, t, x, 25.f));
        std::uint64_t step = 33'333;
        if (t < kStop && t + step >= kStop) {
          for (auto again = netcode::FrozenWatch::kAfterUs;
               again < std::min(pauseUs, netcode::FrozenWatch::kForUs);
               again += netcode::FrozenWatch::kEveryUs)
            sent.emplace_back(t + again + 20'000, sent.back().second);
          step += pauseUs;
        }
        x += 25.f * 0.033333f;
        t += step;
      }
      std::size_t heard = 0;
      std::optional<double> last, lastSpeed;
      double worst = 0, slowest = 99, fastest = 0, off = 0;
      int puts = 0;
      const auto resume =
          static_cast<std::uint64_t>(static_cast<std::int64_t>(kStop + pauseUs) + oursMs * 1'000);
      for (std::uint64_t now = 2'000'000; now < kStop + pauseUs + 3'500'000; now += 16'667) {
        const bool stood = now > kStop + 60'000 && now < resume;
        if (stood)
          continue; // no frame of our world
        for (; heard < sent.size() && sent[heard].first <= now; ++heard)
          CHECK(track.Push(sent[heard].second).restart == Track::Restart::None);
        const auto view = track.Draw(now, now - 80'000, 1.f / 60.f);
        if (last) {
          const double speed = (view.position.x - *last) * 60.0;
          if (lastSpeed)
            worst = std::max(worst, std::abs(speed - *lastSpeed));
          slowest = std::min(slowest, speed);
          fastest = std::max(fastest, speed);
          lastSpeed = speed;
          puts += track.LastTrace().put != Track::Put::None;
        }
        last = view.position.x;
        if (now > resume + 1'500'000)
          off = std::max<double>(off, track.LastTrace().offsetM);
      }
      CHECK(puts == 0);
      CHECK(worst < 0.5);
      CHECK(slowest > 20.0); // no braking worth the name
      CHECK(fastest < 30.0);
      CHECK(off < 0.3);
    }
}

TEST_CASE("a frozen game that comes back elsewhere: a new stream, not a slide") {
  // A loading screen or a fast travel stops the driver's game as a freeze.
  using Track = sync::VehicleTrack;
  const auto back = [](float x, float y) {
    Track track;
    track.Push(At(1, 1'000'000, 0.f, 12.f));
    track.Push(At(2, 1'033'000, 0.4f, 12.f));
    for (std::uint64_t now = 1'033'000; now < 4'000'000; now += 16'667) {
      if (now > 1'350'000)
        track.Push(At(2, 1'033'000, 0.4f, 12.f));
      track.Draw(now, now - 100'000, 1.f / 60.f);
    }
    auto state = At(3, 4'000'000, x, 12.f);
    state.position.y = y;
    return track.Push(state).restart;
  };
  CHECK(back(1.2f, 0.f) == Track::Restart::None);       // where it froze
  CHECK(back(10.f, 0.f) == Track::Restart::None);       // its first states back lost
  CHECK(back(0.4f, 50.f) == Track::Restart::NewStream); // to the side
  CHECK(back(-30.f, 0.f) == Track::Restart::NewStream); // behind
}

TEST_CASE("a car whose states are lost drives on: near where it is when heard again") {
  for (const float speed : {5.f, 12.f, 25.f})
    for (const float gapS : {0.3f, 0.6f, 1.f, 1.5f}) {
      CAPTURE(speed);
      CAPTURE(gapS);
      const auto rode = Ride(speed, gapS, false, false);
      CHECK(rode.puts == 0);
      CHECK(rode.worst < 0.5);
      CHECK(rode.off < (gapS <= 1.f ? 0.3 : 3.0)); // 25 m/s, 1 s: 6.5 m before
    }
}

TEST_CASE("a car heard again on its own way after seconds of silence is eased there, not put") {
  // A line lost for 2 to 4.5 s on a straight road: the copy drove on 1 s,
  // then eased to a stand, up to some 40 m behind its car: put there at once
  // until 2026-12-26 ("a partner's car can jump up to about 30 m").
  for (const auto &[speed, gapS] :
       {std::pair{8.f, 3.f}, std::pair{12.f, 2.5f}, std::pair{15.f, 3.f}, std::pair{12.f, 4.f},
        std::pair{25.f, 2.5f}, std::pair{8.f, 4.5f}}) {
    CAPTURE(speed);
    CAPTURE(gapS);
    const auto rode = Ride(speed, gapS, false, false);
    MESSAGE(speed << " m/s, " << gapS << " s lost: " << rode.off << " m behind at most, put "
                  << rode.puts << " times, " << rode.worst << " m/s a frame at worst");
    CHECK(rode.puts == 0);
    CHECK(rode.worst < 0.5);
    CHECK(rode.off < sync::VehicleTrack::kLineM);
  }
}

TEST_CASE("a car heard again after seconds that turned off is put, never drawn through a corner") {
  using Track = sync::VehicleTrack;
  const auto state = [](std::uint32_t seq, std::uint64_t us, float x, float y, float vx, float vy) {
    auto one = At(seq, us, x, vx);
    one.position.y = y;
    one.velocity.y = vy;
    return one;
  };
  // Heard again round the corner, or to the side of its line: a new stream.
  const auto again = [&](const proto::VehicleState &heard) {
    Track track;
    track.Push(At(1, 1'000'000, 0.f, 15.f));
    track.Push(At(2, 1'033'000, 0.5f, 15.f));
    return track.Push(heard).restart;
  };
  CHECK(again(state(3, 4'033'000, 45.f, 0.f, 15.f, 0.f)) == Track::Restart::None);
  CHECK(again(state(3, 4'033'000, 45.f, 0.f, 0.f, 15.f)) == Track::Restart::NewStream);
  CHECK(again(state(3, 4'033'000, 45.f, 6.f, 15.f, 0.f)) == Track::Restart::NewStream);
  CHECK(again(state(3, 4'033'000, 45.f, 0.f, 0.f, 0.f)) == Track::Restart::NewStream);  // it stands
  CHECK(again(state(3, 7'033'000, 45.f, 0.f, 15.f, 0.f)) == Track::Restart::NewStream); // 6 s
  // Eased, then its car turns left (a corner of 15 m radius from 8.2 s on)
  // before the copy is back on it: put on it there once, the copy never
  // farther beside its car's way than kLineSideM and a frame's more.
  Track track;
  std::uint32_t seq = 0;
  std::size_t heard = 0;
  std::vector<std::pair<std::uint64_t, proto::VehicleState>> sent;
  const auto place = [&](float s) {
    constexpr float kFrom = 8.2f, kRadius = 15.f, kQuarter = std::numbers::pi_v<float> / 2.f;
    const float turned = std::clamp((s - kFrom) * 15.f / kRadius, 0.f, kQuarter);
    const float after = std::max(0.f, s - kFrom - kQuarter * kRadius / 15.f);
    auto one = state(0, 0, 15.f * std::min(s, kFrom) + kRadius * std::sin(turned),
                     kRadius * (1.f - std::cos(turned)) + 15.f * after, 15.f * std::cos(turned),
                     15.f * std::sin(turned));
    one.orientation = sync::FromYaw(turned);
    return one;
  };
  for (std::uint64_t t = 1'000'000; t < 14'000'000; t += 33'333) {
    const float s = static_cast<float>(t - 1'000'000) / 1e6f;
    if (s >= 4.f && s < 7.f)
      continue;
    auto one = place(s);
    one.seq = ++seq;
    one.timeUs = t;
    sent.emplace_back(t + 30'000, one);
  }
  int puts = 0;
  float putM = 0.f, side = 0.f;
  for (std::uint64_t now = 2'000'000; now < 13'500'000; now += 16'667) {
    for (; heard < sent.size() && sent[heard].first <= now; ++heard)
      CHECK(track.Push(sent[heard].second).restart == Track::Restart::None);
    const auto view = track.Draw(now, now - 100'000, 1.f / 60.f);
    if (now > 2'100'000 && track.LastTrace().put != Track::Put::None) {
      ++puts;
      putM = track.LastTrace().putM;
    }
    if (now > 9'300'000) { // beside its car's way from the corner on: the nearest of it
      float nearest = 1e9f;
      for (float s = 4.f; s < 13.f; s += 0.01f) {
        const auto at = place(s).position;
        nearest = std::min(nearest, std::hypot(view.position.x - at.x, view.position.y - at.y));
      }
      side = std::max(side, nearest);
    }
  }
  MESSAGE("turned off while eased: put " << puts << " time(s), from " << putM << " m, " << side
                                         << " m beside its way at most");
  CHECK(puts == 1);
  CHECK(putM < Track::kLineM);
  CHECK(side < 4.f);
}

TEST_CASE("a car its driver leaves at speed is no frozen one: it rolls to a stand") {
  // The Seat says so (SeatChanged), before or after the silence begins.
  using Track = sync::VehicleTrack;
  for (const int late : {0, 9, 30}) { // frames after its last state
    CAPTURE(late);
    Track track;
    std::uint32_t seq = 0;
    std::uint64_t now = 1'000'000;
    float x = 0.f;
    for (; now < 3'000'000; now += 33'333, x += 15.f * 0.033333f) {
      track.Push(At(++seq, now, x, 15.f));
      track.Draw(now, now - 66'000, 1.f / 30.f);
    }
    double last = -1, lastSpeed = 15.0, worst = 0, speed = 15.0;
    for (int frame = 0; frame < 180; ++frame, now += 33'333) {
      if (frame == late)
        track.SeatChanged();
      const auto view = track.Draw(now, now - 66'000, 1.f / 30.f);
      if (last >= 0) {
        speed = (view.position.x - last) * 30.0;
        worst = std::max(worst, std::abs(speed - lastSpeed));
        lastSpeed = speed;
      }
      last = view.position.x;
    }
    CHECK(worst < 0.5); // rolling out at 8 m/s2, never a dead stop
    CHECK(speed == doctest::Approx(0.0).epsilon(0.01));
  }
}

TEST_CASE("where a player sits reaches a late joiner") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41901, error);
  REQUIRE_MESSAGE(host, error);
  host->SetLocalSeat({.vehicle = 77, .seat = 5});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", 41901, error);
  REQUIRE_MESSAGE(late, error);
  std::optional<proto::Seat> seat;
  for (int i = 0; i < 400 && !seat; ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : late->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::RemoteSeat>(&event))
        seat = s->seat;
  }
  REQUIRE(seat);
  CHECK(seat->vehicle == 77);
  CHECK(seat->owner == 1); // the host drives its own car
}

TEST_CASE("the host's world reaches guests, late joiners included; a guest cannot set it") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41902, error);
  REQUIRE_MESSAGE(host, error);
  host->SetWorld({.gameTimeSeconds = 64800, .weather = 99});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", 41902, error);
  REQUIRE_MESSAGE(guest, error);
  std::optional<proto::World> world;
  bool hostHeard = false;
  for (int i = 0; i < 400 && !world; ++i) {
    for (const auto &event : host->Update(std::chrono::milliseconds(1)))
      hostHeard |= std::holds_alternative<events::HostWorld>(event);
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *w = std::get_if<events::HostWorld>(&event))
        world = w->world;
  }
  REQUIRE(world);
  CHECK(world->gameTimeSeconds == 64800);
  CHECK(world->weather == 99);
  guest->SetWorld({.gameTimeSeconds = 1}); // ignored: guests follow
  for (int i = 0; i < 50; ++i) {
    guest->Update(std::chrono::milliseconds(1));
    for (const auto &event : host->Update(std::chrono::milliseconds(1)))
      hostHeard |= std::holds_alternative<events::HostWorld>(event);
  }
  CHECK_FALSE(hostHeard);
}

TEST_CASE("a late joiner gets the host's NPCs where they are now, not the gone ones") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41903, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 1, .record = 10, .position = {0, 0, 0}});
  host->SendNpcSpawn({.npc = 2, .record = 20});
  host->SendNpcStates({.npcs = {{.npc = 1, .position = {5, 0, 0}}}});
  host->SendNpcGone({.npc = 2});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", 41903, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcSpawn> spawns;
  for (int i = 0; i < 400 && spawns.empty(); ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::HostNpcSpawn>(&event))
        spawns.push_back(s->spawn);
  }
  for (int i = 0; i < 20; ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::HostNpcSpawn>(&event))
        spawns.push_back(s->spawn);
  }
  REQUIRE(spawns.size() == 1);
  CHECK(spawns[0].npc == 1);
  CHECK(spawns[0].position.x == 5.f);
}

TEST_CASE("a driver's game frozen while its car goes slowly: eased, never put (C++ review, "
          "2026-12-23)") {
  // The driver's game at 30 fps freezes `freeze` seconds at `speed`: its
  // world moves one 66 ms step while its clock runs. The guess (on for 1.5
  // gaps, then eased to a stand) runs further than the car went: the next
  // state lies on the way the guess drew, short of its end. A new stream
  // put the copy back (0.36 m at 2 m/s after 0.3 s, 4.67 m at 8 m/s after
  // 1.2 s); on the way, it goes on and the copy eases back.
  using Track = sync::VehicleTrack;
  for (const float freeze : {0.2f, 0.3f, 0.5f, 0.8f, 1.2f, 1.5f})
    for (const float speed : {1.f, 2.f, 3.f, 5.f, 8.f}) {
      CAPTURE(freeze);
      CAPTURE(speed);
      Track track;
      std::uint32_t seq = 0;
      float x = 0.f, last = 0.f, worst = 0.f;
      bool frozen = false, drawn = false;
      int puts = 0, fresh = 0;
      double next = 1e6;
      for (double now = 1e6; now < 8e6; now += 16'667) {
        while (next <= now) {
          fresh += track.Push(At(++seq, static_cast<std::uint64_t>(next), x, speed)).restart ==
                   Track::Restart::NewStream;
          if (!frozen && next > 4e6) {
            frozen = true;
            next += freeze * 1e6;
            x += speed * 0.066f;
          } else {
            next += 33'333;
            x += speed * 0.033333f;
          }
        }
        const auto view = track.Draw(static_cast<std::uint64_t>(now),
                                     static_cast<std::uint64_t>(now - 100'000), 1.f / 60.f);
        if (drawn && now > 3e6) {
          worst = std::max(worst, std::abs(view.position.x - last - speed / 60.f));
          puts += track.LastTrace().put != Track::Put::None;
        }
        last = view.position.x;
        drawn = true;
      }
      CHECK(fresh == 0);
      CHECK(puts == 0);
      CHECK(worst < 0.2f); // 0.15 m at 14 m/s after 1.2 s; 0.4.0's 0.04 to 0.09
    }
}

TEST_CASE("a car heard again soon where it could have got to is the same car; else a new stream") {
  using Track = sync::VehicleTrack;
  const auto after = [](proto::VehicleState state, std::uint64_t gapUs = 800'000,
                        bool seat = false) {
    Track track;
    track.Push(At(1, 1'000'000, 0.f, 4.f));
    track.Push(At(2, 1'033'000, 0.13f, 4.f));
    track.Push(At(3, 1'066'000, 0.26f, 4.f)); // its guess runs 1.2 m on and stands
    if (seat)
      track.SeatChanged();
    state.seq = 4;
    state.timeUs = 1'066'000 + gapUs;
    return track.Push(state).restart;
  };
  // Wherever it went meanwhile: short of the guess's end (frozen), past it
  // (lost while it drove on), to the side (it turned), behind (reversed).
  CHECK(after(At(0, 0, 0.6f)) == Track::Restart::None);
  CHECK(after(At(0, 0, 3.4f)) == Track::Restart::None);
  auto beside = At(0, 0, 0.6f);
  beside.position.y = 2.f;
  CHECK(after(beside) == Track::Restart::None);
  CHECK(after(At(0, 0, -0.55f)) == Track::Restart::None);
  CHECK(after(At(0, 0, 5.9f, 8.f)) == Track::Restart::None); // it sped up
  // Farther than it could go (4 m/s, 10 m/s2 for 0.8 s: 6.9 m): elsewhere.
  CHECK(after(At(0, 0, 8.f)) == Track::Restart::NewStream);
  // After more than 2 s (a game frozen for seconds): near its guess only
  // (driven on 1 s, then stopped: standing 5.2 m on).
  CHECK(after(At(0, 0, 0.6f), 3'000'000) == Track::Restart::None);
  CHECK(after(At(0, 0, 12.f), 3'000'000) == Track::Restart::NewStream);
  // Standing, 2 m away in 0.3 s: set there.
  Track stood;
  stood.Push(At(1, 1'000'000, 0.f));
  stood.Push(At(2, 1'033'000, 0.f));
  CHECK(stood.Push(At(3, 1'333'000, 2.f)).restart == Track::Restart::NewStream);
  // Setting off from a stand, its states 200 ms apart there: 0.4 m on.
  Track off;
  off.Push(At(1, 1'000'000, 0.f));
  off.Push(At(2, 1'200'000, 0.f));
  CHECK(off.Push(At(3, 1'400'000, 0.4f, 3.f)).restart == Track::Restart::None);
  // Set upright by its game: as near, turned over.
  auto over = At(0, 0, 0.6f);
  over.orientation = {0.f, 1.f, 0.f, 0.f};
  CHECK(after(over) == Track::Restart::NewStream);
  auto corner = At(0, 0, 0.6f);
  corner.orientation = sync::FromYaw(std::numbers::pi_v<float> / 2.f);
  CHECK(after(corner) == Track::Restart::None);
  // Its driver out of it meanwhile: another car's states, as near.
  CHECK(after(At(0, 0, 0.6f), 800'000, true) == Track::Restart::NewStream);
  // Its driver in another car while the one it left still rolls: the next
  // state is that car's, however near and soon.
  Track rolling;
  rolling.Push(At(1, 1'000'000, 0.f, 9.f));
  rolling.SeatChanged();
  CHECK(rolling.Push(At(2, 1'033'000, 0.3f, 9.f)).restart == Track::Restart::None);
  rolling.SeatChanged();
  rolling.AnotherCar();
  // (A late last state of the old one first: where it would be, still its.)
  CHECK(rolling.Push(At(3, 1'066'000, 0.6f, 9.f)).restart == Track::Restart::None);
  CHECK(rolling.Push(At(4, 1'100'000, 3.f)).restart == Track::Restart::NewStream);
  CHECK(rolling.Push(At(5, 1'133'000, 3.f)).restart == Track::Restart::None);
  // Said while the states still come (the seat's message late): no matter,
  // then or at the next silence.
  Track late;
  late.Push(At(1, 1'000'000, 0.f, 4.f));
  late.SeatChanged();
  CHECK(late.Push(At(2, 1'033'000, 0.13f, 4.f)).restart == Track::Restart::None);
  CHECK(late.Push(At(3, 1'833'000, 0.6f, 4.f)).restart == Track::Restart::None);
}

TEST_CASE("a corner taken unheard is turned into, never snapped; a car set upright is put") {
  using Track = sync::VehicleTrack;
  for (const float lost : {0.8f, 1.2f, 1.6f})
    for (const float way : {-1.f, 1.f}) {
      CAPTURE(lost);
      CAPTURE(way);
      // 6 m/s along x, then a quarter turn at 4 s, on along y.
      Track track;
      std::uint32_t seq = 0;
      float x = 0.f, y = 0.f, worstTurn = 0.f, offAtEnd = 9.f, lastStep = 0.f, worstStep = 0.f;
      std::optional<sync::VehicleView> last;
      int puts = 0;
      const float along = -std::numbers::pi_v<float> / 2.f; // heads +x
      for (double now = 1e6, next = 1e6; now < 10e6; now += 16'667) {
        while (next <= now) {
          const bool turned = next > 4e6;
          auto state = At(++seq, static_cast<std::uint64_t>(next), x, turned ? 0.f : 6.f);
          state.position.y = y;
          state.velocity.y = turned ? way * 6.f : 0.f;
          state.orientation =
              sync::FromYaw(turned ? along + way * std::numbers::pi_v<float> / 2.f : along);
          if (!(turned && next < 4e6 + lost * 1e6))
            CHECK(track.Push(state).restart == Track::Restart::None);
          x += state.velocity.x * 0.033333f;
          y += state.velocity.y * 0.033333f;
          next += 33'333;
        }
        const auto view = track.Draw(static_cast<std::uint64_t>(now),
                                     static_cast<std::uint64_t>(now - 100'000), 1.f / 60.f);
        if (last && now > 3e6) {
          worstTurn = std::max(worstTurn, pose::Angle(view.orientation, last->orientation));
          const float step =
              std::hypot(view.position.x - last->position.x, view.position.y - last->position.y);
          worstStep = std::max(worstStep, std::abs(step - lastStep));
          lastStep = step;
          puts += track.LastTrace().put != Track::Put::None;
        } else if (last) {
          lastStep = std::abs(view.position.x - last->position.x);
        }
        offAtEnd = pose::Angle(view.orientation, sync::FromYaw(along + way * 1.5707963f));
        last = view;
      }
      CHECK(puts == 0);
      CHECK(worstTurn < 0.05f); // 3 rad/s at most, never the quarter turn at once
      CHECK(worstStep < 0.05f);
      CHECK(offAtEnd < 0.02f);
    }
}

TEST_CASE("a slow car that brakes, turns or reverses unheard: eased as a car, never put") {
  // States lost for `lost` s from 4 s while the car goes from 3 m/s to
  // `then` (0.4.0 faded these over at up to 6 m/s; a new stream put them up
  // to 2.7 m off in one frame).
  using Track = sync::VehicleTrack;
  for (const float lost : {0.3f, 0.6f, 0.9f, 1.2f, 1.5f})
    for (const float then : {-2.f, 0.f, 1.f, 5.f})
      for (const float sideways : {0.f, 1.5f}) {
        CAPTURE(lost);
        CAPTURE(then);
        CAPTURE(sideways);
        Track track;
        std::uint32_t seq = 0;
        float x = 0.f, y = 0.f;
        proto::Vec3 last{}, lastStep{};
        bool drawn = false;
        double worst = 0, off = 0;
        int puts = 0;
        for (double now = 1e6, next = 1e6; now < 10e6; now += 16'667) {
          while (next <= now) {
            const bool changed = next > 4e6;
            auto state = At(++seq, static_cast<std::uint64_t>(next), x, changed ? then : 3.f);
            state.position.y = y;
            state.velocity.y = changed ? sideways : 0.f;
            if (!(changed && next < 4e6 + lost * 1e6))
              CHECK(track.Push(state).restart == Track::Restart::None);
            x += state.velocity.x * 0.033333f;
            y += state.velocity.y * 0.033333f;
            next += 33'333;
          }
          const auto render = static_cast<std::uint64_t>(now - 100'000);
          const auto view = track.Draw(static_cast<std::uint64_t>(now), render, 1.f / 60.f);
          const proto::Vec3 step{view.position.x - last.x, view.position.y - last.y, 0.f};
          if (drawn && now > 3e6) {
            worst = std::max<double>(worst, std::hypot(step.x - lastStep.x, step.y - lastStep.y));
            puts += track.LastTrace().put != Track::Put::None;
          }
          if (now > (4 + lost + 3.5) * 1e6)
            off = std::max<double>(off, track.LastTrace().offsetM);
          last = view.position;
          lastStep = step;
          drawn = true;
        }
        CHECK(puts == 0);
        // The speed changes by what the states show at once (an impact's
        // change from a guess: up to 5.2 m/s) or as a car; never a jump.
        CHECK(worst < 0.1);
        CHECK(off <
              0.05); // back on its states in 3.5 s (1.5 s lost speeding up to 5 m/s: 0.5 m at 2.5)
      }
}

TEST_CASE(
    "a slow car's states lost while it drives on: eased, never put (C++ review, 2026-12-23)") {
  // States every 33 ms at `speed`; `lost` seconds of them never arrive
  // while the car drives on. The guess eases down to a stand; the next state
  // is past its end, where the car's speed took it: on the stream, the copy
  // eased on (a new stream put it 1.73 m on at 4 m/s after 0.8 s; 0.4.0
  // 0.17 m).
  using Track = sync::VehicleTrack;
  for (const float lost : {0.4f, 0.8f, 1.2f})
    for (const float speed : {2.f, 3.f, 4.f}) {
      CAPTURE(lost);
      CAPTURE(speed);
      Track track;
      std::uint32_t seq = 0;
      float last = 0.f, lastStep = 0.f, worst = 0.f;
      bool drawn = false;
      int puts = 0, fresh = 0;
      for (double now = 1e6, next = 1e6; now < 8e6; now += 16'667) {
        while (next <= now) {
          const bool gone = next > 4e6 && next < 4e6 + lost * 1e6;
          const float x = speed * static_cast<float>((next - 1e6) / 1e6);
          if (!gone)
            fresh += track.Push(At(++seq, static_cast<std::uint64_t>(next), x, speed)).restart ==
                     Track::Restart::NewStream;
          next += 33'333;
        }
        const auto view = track.Draw(static_cast<std::uint64_t>(now),
                                     static_cast<std::uint64_t>(now - 100'000), 1.f / 60.f);
        const float step = view.position.x - last;
        if (drawn && now > 3e6) {
          worst = std::max(worst, std::abs(step - lastStep));
          puts += track.LastTrace().put != Track::Put::None;
        }
        last = view.position.x;
        lastStep = step;
        drawn = true;
      }
      CHECK(fresh == 0);
      CHECK(puts == 0);
      CHECK(worst < 0.05f); // the drawn step's change a frame
    }
}

TEST_CASE("a state with a velocity no car has is dropped") {
  sync::VehicleTrack track;
  track.Push(At(1, 1'000'000, 0.f, 4.f));
  track.Push(At(2, 1'033'000, 0.13f, 2.0e3f)); // 2 km/s
  const auto view = track.Draw(1'040'000, 1'040'000, 1.f / 60.f);
  CHECK(view.position.x < 0.2f);
}

// What an onlooker sees of a partner's car besides its path (mutants,
// 2026-12-24: each could go wrong unnoticed).
TEST_CASE("a car on its way into its first state, and up to a jump, faces and moves as it did") {
  const auto turned = [](float yaw) {
    return proto::Quat{0.f, 0.f, std::sin(yaw / 2.f), std::cos(yaw / 2.f)};
  };
  sync::VehicleTrack track;
  // Heard from 1 s on, 12 m/s east, facing so; at 1.3 s put 90 m off.
  for (std::uint32_t k = 0; k < 14; ++k) {
    const bool put = k >= 9;
    const float along = 0.4f * static_cast<float>(k);
    track.Push({.seq = k + 1,
                .timeUs = 1'000'000 + k * 33'333ull,
                .position = put ? proto::Vec3{along, 90.f, 0.f} : proto::Vec3{along, 0.f, 0.f},
                .orientation = turned(put ? 0.4f : -1.57f),
                .velocity = {12.f, 0.f, 0.f}});
  }
  // 60 ms before its first state: 0.72 m short of it, already driving.
  auto view = track.At(940'000, 0.f);
  REQUIRE(view.valid);
  CHECK(view.position.x == doctest::Approx(-0.72f).epsilon(0.01));
  CHECK(view.velocity.x == doctest::Approx(12.f));
  CHECK(pose::Angle(view.orientation, turned(-1.57f)) < 0.001f);
  constexpr std::uint64_t kPut = 1'000'000 + 9 * 33'333ull;
  for (std::uint64_t at = 950'000; at < kPut; at += 10'000) {
    view = track.At(at, 0.01f);
    CAPTURE(at);
    // Along its road to the last frame before the jump: no slide towards
    // where it will be, no turn, no change of speed.
    CHECK(std::fabs(view.position.y) < 0.01f);
    CHECK(view.position.x ==
          doctest::Approx(12.f * (static_cast<float>(at) - 1e6f) / 1e6f).epsilon(0.02));
    CHECK(view.velocity.x == doctest::Approx(12.f).epsilon(0.02));
    CHECK(std::fabs(view.velocity.y) < 0.1f);
    CHECK(pose::Angle(view.orientation, turned(-1.57f)) < 0.01f);
  }
  view = track.At(kPut + 1'000, 0.01f);
  CHECK(view.position.y == doctest::Approx(90.f).epsilon(0.001));
}

TEST_CASE("a copy ahead of its car waits for it: never backwards while the car drives on") {
  sync::VehicleTrack track;
  std::uint32_t seq = 0;
  // 14 m/s; unheard for 0.6 s, in which the car braked to 3 m/s.
  constexpr std::uint64_t kFrom = 1'000'000, kGap = 33'333;
  float x = 0.f;
  std::vector<proto::VehicleState> states;
  for (std::uint64_t at = kFrom; at < kFrom + 7'000'000; at += kGap) {
    const bool lost = at > kFrom + 1'000'000 && at < kFrom + 1'600'000;
    const float speed = at <= kFrom + 1'000'000 ? 14.f : 3.f;
    if (!lost)
      states.push_back(
          {.seq = ++seq, .timeUs = at, .position = {x, 0.f, 0.f}, .velocity = {speed, 0.f, 0.f}});
    x += speed * 0.033333f;
  }
  std::size_t next = 0;
  float most = 0.f, slowest = 14.f, drawn = -1.f;
  sync::VehicleView view;
  for (std::uint64_t at = kFrom; at < kFrom + 6'800'000; at += 16'667) {
    for (; next < states.size() && states[next].timeUs <= at + 100'000; ++next)
      track.Push(states[next]);
    view = track.At(at, 0.016667f);
    const auto since = static_cast<float>(at - kFrom) / 1e6f;
    const float car = since <= 1.f ? 14.f * since : 14.f + 3.f * (since - 1.f);
    most = std::max(most, view.position.x - car);
    CAPTURE(since);
    if (drawn >= 0.f)
      CHECK(view.position.x >= drawn - 0.001f);
    drawn = view.position.x;
    slowest = std::min(slowest, view.velocity.x);
  }
  CHECK(most > 2.f); // it did run ahead
  CHECK(slowest > 0.f);
  // It waits as its car draws level (measured: some 0.6 m/s to its 3), and is
  // back on it in the end.
  CHECK(view.position.x == doctest::Approx(14.f + 3.f * 5.8f).epsilon(0.02));
  CHECK(view.velocity.x == doctest::Approx(3.f).epsilon(0.05));
}

TEST_CASE("a car that crept as it was last heard stands soon after, where it crept to") {
  sync::VehicleTrack track;
  for (std::uint32_t k = 0; k < 4; ++k)
    track.Push({.seq = k + 1,
                .timeUs = 1'000'000 + k * 33'333ull,
                .position = {0.4f * 0.033333f * static_cast<float>(k), 0.f, 0.f},
                .velocity = {0.4f, 0.f, 0.f}});
  sync::VehicleView view;
  for (std::uint64_t at = 1'000'000; at < 1'400'000; at += 16'667)
    view = track.At(at, 0.016667f);
  CHECK(view.velocity.x == doctest::Approx(0.4f).epsilon(0.02)); // creeping on
  CHECK(view.position.x == doctest::Approx(0.4f * 0.383f).epsilon(0.1));
  for (std::uint64_t at = 1'400'000; at < 5'000'000; at += 16'667)
    view = track.At(at, 0.016667f);
  CHECK(view.velocity.x == doctest::Approx(0.f));
  CHECK(view.position.x > 0.2f);
  CHECK(view.position.x < 0.4f * (0.1f + sync::VehicleTrack::kLostCarryS) + 0.02f);
}
