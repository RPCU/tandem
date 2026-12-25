#pragma once

// A replayed ride (ride_replay.hpp) judged as its passenger saw it: how the
// speed changes from frame to frame by the engine's own step, why the copy
// was put, how far in the past and off the driver's path it is.

#include "ride_replay.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>

namespace tandem::ride {
using Put = sync::VehicleTrack::Put;

// The speed's change from one frame to the next, by the engine's step: at 30
// frames a second at most this (m/s), less at more (a frame of 7 ms: 0.65).
inline constexpr float kMostChangeMs = 1.5f;
inline float MostChange(float stepS) { return std::min(kMostChangeMs, 0.4f + 35.f * stepS); }
// A submission's stamp and its car's place disagree by up to one engine step
// (66 ms at 25 m/s): the copy goes on evenly past one that does.
inline constexpr float kOneStepM = 1.65f;
inline constexpr std::uint64_t kHitUs = 400'000;
inline constexpr std::uint64_t kStallUs = 150'000;
inline constexpr std::uint64_t kOverStallUs = 4'000'000; // eased back within this
// Silent longer than any freeze of a driver's game seen: a car heard again
// may be put.
inline constexpr std::uint64_t kSilenceUs = 2'000'000;

inline float Length(const proto::Vec3 &v) { return std::hypot(v.x, v.y, v.z); }
inline proto::Vec3 Minus(const proto::Vec3 &a, const proto::Vec3 &b) {
  return {a.x - b.x, a.y - b.y, a.z - b.z};
}

// What the driver's own submissions say, whatever came of them.
struct Truth {
  const std::vector<proto::VehicleState> &driver;
  std::size_t After(std::uint64_t us) const {
    return static_cast<std::size_t>(
        std::ranges::upper_bound(driver, us, {}, &proto::VehicleState::timeUs) - driver.begin());
  }
  proto::Vec3 At(std::uint64_t us) const {
    const auto n = After(us);
    if (n == 0)
      return driver.front().position;
    if (n == driver.size())
      return driver.back().position;
    const auto &a = driver[n - 1], &b = driver[n];
    const float t = static_cast<float>(us - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
    const auto way = Minus(b.position, a.position);
    return {a.position.x + way.x * t, a.position.y + way.y * t, a.position.z + way.z * t};
  }
  // The hardest hit (a change of speed at over kImpactAccel) in the
  // `beforeUs` before `us`: its change of speed.
  float Hit(std::uint64_t us, std::uint64_t beforeUs) const {
    float most = 0.f;
    for (auto n = std::max<std::size_t>(After(us - beforeUs), 1);
         n < driver.size() && driver[n - 1].timeUs < us; ++n) {
      const float change = Length(Minus(driver[n].velocity, driver[n - 1].velocity));
      const float seconds = static_cast<float>(driver[n].timeUs - driver[n - 1].timeUs) / 1e6f;
      if (change > sync::VehicleTrack::kImpactAccel * seconds)
        most += change;
    }
    return most;
  }
  // The hardest the car itself sped up, braked or turned in the `beforeUs`
  // before `us` (m/s2), hit or not.
  float Accel(std::uint64_t us, std::uint64_t beforeUs) const {
    float most = 0.f;
    for (auto n = std::max<std::size_t>(After(us - beforeUs), 1);
         n < driver.size() && driver[n - 1].timeUs < us; ++n) {
      const float change = Length(Minus(driver[n].velocity, driver[n - 1].velocity));
      const float seconds = static_cast<float>(driver[n].timeUs - driver[n - 1].timeUs) / 1e6f;
      most = std::max(most, change / std::max(seconds, 0.016f));
    }
    return most;
  }
  bool SilentFor(std::uint64_t us, std::uint64_t gapUs, std::uint64_t beforeUs) const {
    for (std::size_t n = 1; n < driver.size() && driver[n - 1].timeUs < us; ++n)
      if (driver[n].timeUs - driver[n - 1].timeUs >= gapUs && driver[n].timeUs + beforeUs > us)
        return true;
    return false;
  }
};

struct Seen {
  int frames{}, hits{}, puts{}, stalls{};
  float worstChange{};    // m/s, away from a hit
  float worstHitChange{}; // m/s, at one
  float worstOff{};       // m off the driver's own path at the moment drawn
  float settledOff{};     // the same, from Judge's `settledUs` on
  float worstCalmOff{};   // the same, no stall or hit just before
  double lagMs{};         // the mean
  double worstLagMs{};
  float worstFromGame{}; // off what the game drew (a case with --drawn)
};

// `settledUs`: from this moment on (host clock) the copy is to be back on its
// car (Seen::settledOff).
inline Seen Judge(const Cut &cut, std::uint64_t settledUs = UINT64_MAX) {
  const Truth truth{cut.driver};
  Seen seen;
  for (std::size_t n = 1; n < cut.driver.size(); ++n) {
    const auto gap = cut.driver[n].timeUs - cut.driver[n - 1].timeUs;
    seen.stalls += gap >= kStallUs && gap < kSilenceUs && Length(cut.driver[n].velocity) > 1.f;
  }
  const auto frames = Replay(cut);
  std::optional<proto::Vec3> speedBefore;
  std::uint64_t stalledUs = 0, stalledAt = 0; // our own last stall
  for (std::size_t n = 0; n < frames.size(); ++n) {
    const auto &frame = frames[n];
    const auto &event = *frame.event;
    const auto &view = frame.drawn.view;
    const auto moment = frame.trace.renderUs;
    CAPTURE(static_cast<double>(event.hostUs - kStartUs) / 1e6);
    REQUIRE(view.valid);
    ++seen.frames;
    // How far in the past the passenger sees the car.
    const double lag = static_cast<double>(event.hostUs - moment) / 1e3;
    seen.lagMs += lag;
    seen.worstLagMs = std::max(seen.worstLagMs, lag);
    // Never put without a cause.
    const bool notDrawn = n > 0 && event.localUs - frames[n - 1].event->localUs > 900'000;
    if (frame.trace.put != Put::None) {
      seen.puts += frame.trace.put != Put::BeforeFirst;
      CAPTURE(static_cast<int>(frame.trace.put));
      CAPTURE(frame.trace.putM);
      CHECK((n == 0 || notDrawn || frame.trace.put == Put::BeforeFirst ||
             truth.SilentFor(event.hostUs, kSilenceUs, 500'000)));
    }
    CHECK(frame.trace.momentSnapUs == 0);
    // On the driver's path, however it got there.
    const float off = Length(Minus(view.position, truth.At(moment)));
    // (A hit while our own game stalled is drawn after the stall.)
    const auto since = n > 0 ? event.localUs - frames[n - 1].event->localUs : 0;
    if (since > kStallUs) {
      stalledUs = since;
      stalledAt = event.localUs;
    }
    const auto window = kHitUs + (event.localUs - stalledAt < kHitUs ? stalledUs : 0);
    const float hit = truth.Hit(moment + 100'000, window);
    seen.worstOff = std::max(seen.worstOff, off);
    if (event.hostUs >= settledUs)
      seen.settledOff = std::max(seen.settledOff, off);
    if (hit == 0.f && !truth.SilentFor(event.hostUs, kStallUs, kOverStallUs))
      seen.worstCalmOff = std::max(seen.worstCalmOff, off);
    // Its speed by the engine's own step, as the passenger's world shows it.
    if (n == 0 || frame.trace.put != Put::None || !(event.stepS > 0.f)) {
      speedBefore.reset();
      continue;
    }
    const auto way = Minus(view.position, frames[n - 1].drawn.view.position);
    const proto::Vec3 speed{way.x / event.stepS, way.y / event.stepS, way.z / event.stepS};
    if (speedBefore) {
      const float change = Length(Minus(speed, *speedBefore));
      if (hit > 0.f) {
        // A wall: at once, but no more than the car itself changed.
        seen.hits += change > kMostChangeMs;
        seen.worstHitChange = std::max(seen.worstHitChange, change);
        CHECK(change < std::max(kMostChangeMs, hit));
      } else {
        seen.worstChange = std::max(seen.worstChange, change);
        // At 20 frames a second a car braking hard, short of a hit, changes
        // by more in a frame: what it did itself, and a correction, over the
        // longer of the two frames compared (a quarter more: what one frame
        // held back the next pays).
        const float step = std::max(event.stepS, frames[n - 1].event->stepS);
        const float itself =
            (truth.Accel(moment + 100'000, window) + sync::VehicleTrack::kCorrectAccel) * step *
            1.25f;
        CHECK(change < std::max(MostChange(step), itself));
      }
    }
    speedBefore = speed;
    if (event.drawn)
      seen.worstFromGame = std::max(seen.worstFromGame, Length(Minus(view.position, event.at)));
  }
  seen.lagMs /= std::max(seen.frames, 1);
  return seen;
}
} // namespace tandem::ride
