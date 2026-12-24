#pragma once

// A replayed walker, NPC or street car (ride_replay.hpp, ReplayBody,
// ReplayStreet) judged as another player sees it, from a second after its
// first frame (its stream's timing is learnt meanwhile): how its drawn speed changes from frame to
// frame, never faster than it goes, how far in the past and off its own path it is.

#include "ride_replay.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>

namespace tandem::ride {
struct Walked {
  int frames{}, jumps{};
  double changeRms{};  // m/s from frame to frame
  float worstChange{}; // the same, no state late or lost just before
  float fastest{};     // drawn, m/s
  float fastestTold{}; // by its states: their own speed, or the way between two
  float worstOff{};    // m off its states' path at the moment drawn
  double worstLagMs{};
};

struct Step { // one frame of it
  const Event *event{};
  proto::Vec3 position;
  std::uint64_t delayUs{};
  bool valid{}, extrapolated{};
};

inline Walked JudgeSteps(const Cut &cut, const std::vector<Step> &frames) {
  constexpr std::uint64_t kSettledUs = 1'000'000;
  const auto apart = [](const proto::Vec3 &a, const proto::Vec3 &b) {
    return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
  };
  Walked walked;
  const auto &path = cut.driver;
  std::vector<std::uint64_t> jumps; // teleports: put, not walked
  for (std::size_t n = 0; n < path.size(); ++n) {
    const float speed = std::hypot(path[n].velocity.x, path[n].velocity.y, path[n].velocity.z);
    if (n == 0 || path[n].timeUs <= path[n - 1].timeUs)
      continue;
    const float way = apart(path[n].position, path[n - 1].position);
    const float seconds = static_cast<float>(path[n].timeUs - path[n - 1].timeUs) / 1e6f;
    // (A put a few metres off says the way as its own speed.)
    const auto &was = path[n - 1].velocity;
    const float before = std::hypot(was.x, was.y, was.z);
    if (way > 1.f && way / std::max(seconds, 0.02f) > before + sync::Track::kPutSpeedUp)
      jumps.push_back(path[n].timeUs);
    else if (way > 3.f && way > 3.f * std::max(speed, 1.f) * seconds)
      jumps.push_back(path[n].timeUs);
    else
      walked.fastestTold = std::max({walked.fastestTold, speed, way / std::max(seconds, 0.02f)});
  }
  walked.jumps = static_cast<int>(jumps.size());
  std::optional<proto::Vec3> before;
  double sum = 0;
  int changes = 0;
  for (std::size_t n = 0; n < frames.size(); ++n) {
    const auto &frame = frames[n];
    CAPTURE(static_cast<double>(frame.event->hostUs - kStartUs) / 1e6);
    REQUIRE(frame.valid);
    ++walked.frames;
    if (frame.event->hostUs < frames.front().event->hostUs + kSettledUs)
      continue;
    walked.worstLagMs = std::max(walked.worstLagMs, static_cast<double>(frame.delayUs) / 1e3);
    const auto moment = frame.event->hostUs - frame.delayUs;
    const bool jumped = std::ranges::any_of(
        jumps, [&](std::uint64_t us) { return moment + 700'000 > us && us + 1'000'000 > moment; });
    const auto next = std::ranges::upper_bound(path, moment, {}, &proto::VehicleState::timeUs);
    if (next != path.begin() && next != path.end() && !jumped) {
      const auto &a = *(next - 1), &b = *next;
      const float t =
          static_cast<float>(moment - a.timeUs) / static_cast<float>(b.timeUs - a.timeUs);
      const proto::Vec3 at{a.position.x + (b.position.x - a.position.x) * t,
                           a.position.y + (b.position.y - a.position.y) * t,
                           a.position.z + (b.position.z - a.position.z) * t};
      walked.worstOff = std::max(walked.worstOff, apart(at, frame.position));
    }
    if (n == 0 || jumped || frame.event->hostUs <= frames[n - 1].event->hostUs) {
      before.reset();
      continue;
    }
    const float dt = static_cast<float>(frame.event->hostUs - frames[n - 1].event->hostUs) / 1e6f;
    const auto &from = frames[n - 1].position;
    const proto::Vec3 speed{(frame.position.x - from.x) / dt, (frame.position.y - from.y) / dt,
                            (frame.position.z - from.z) / dt};
    walked.fastest = std::max(walked.fastest, std::hypot(speed.x, speed.y, speed.z));
    if (before) {
      const float change = apart(speed, *before);
      sum += change * change;
      ++changes;
      if (!frame.extrapolated && !frames[n - 1].extrapolated)
        walked.worstChange = std::max(walked.worstChange, change);
    }
    before = speed;
  }
  walked.changeRms = changes ? std::sqrt(sum / changes) : 0.0;
  return walked;
}

inline Walked JudgeWalk(const Cut &cut) {
  std::vector<Step> steps;
  for (const auto &frame : ReplayBody(cut))
    steps.push_back({frame.event, frame.view.position, frame.delayUs, frame.view.valid,
                     frame.view.extrapolated});
  return JudgeSteps(cut, steps);
}

inline Walked JudgeStreet(const Cut &cut) {
  std::vector<Step> steps;
  for (const auto &frame : ReplayStreet(cut))
    steps.push_back({frame.event, frame.drawn.view.position, frame.drawn.delayUs,
                     frame.drawn.view.valid, frame.drawn.view.extrapolated});
  return JudgeSteps(cut, steps);
}
} // namespace tandem::ride
