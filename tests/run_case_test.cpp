// A run record as cases (sim/run_case.hpp): what a recorded session's
// endpoint was told moves, cut out with its frames and read back by the
// replays (ride_replay.hpp). On the simulated sessions of tests/data/traces.

#include "ride_replay.hpp"
#include "walk_judge.hpp"

#include "tandem/run_frames.hpp"
#include "tandem/sim/run_case.hpp"
#include "tandem/trace.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <string>
#include <unistd.h>

using namespace tandem;

namespace {
ride::Moment ReadBack(const std::string &text) {
  const auto file = std::filesystem::temp_directory_path() /
                    ("tandem-" + std::to_string(getpid()) + "-case.ride");
  std::ofstream(file) << text;
  auto moment = ride::Read(file.string());
  std::filesystem::remove(file);
  return moment;
}
float Apart(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}
} // namespace

TEST_CASE("a recorded run as cases: each thing that moved, read back and drawn") {
  std::string error;
  const auto trace =
      trace::Load(std::string(TANDEM_TEST_DATA) + "/traces/sim-seed-2/guest.ttrace", error);
  REQUIRE_MESSAGE(trace, error);
  const auto heard = sim::HeardIn(*trace);
  CHECK(heard.report.diffCount == 0); // taking the events reads no clock
  CHECK(heard.report.clockOff == 0);
  REQUIRE(!heard.things.empty());
  int bodies = 0;
  for (const auto &thing : heard.things) {
    const auto name = std::string(sim::NameOf(thing.mover)) + ":" + std::to_string(thing.id);
    CAPTURE(name);
    if (thing.states.size() < 20)
      continue;
    const auto text = sim::CaseOf(thing, {}, {.what = name}, error);
    REQUIRE_MESSAGE(!text.empty(), error);
    const auto moment = ReadBack(text);
    CHECK(moment.what == name);
    CHECK(moment.kind == sim::NameOf(thing.mover));
    REQUIRE(moment.cuts.size() == 1);
    const auto &cut = moment.cuts.front();
    REQUIRE(cut.driver.size() == thing.states.size());
    // As it was told: the times between, the places from the first.
    const auto &first = thing.states.front().state;
    for (std::size_t n = 0; n < cut.driver.size(); ++n) {
      const auto &state = thing.states[n].state;
      CHECK(cut.driver[n].timeUs - cut.driver.front().timeUs == state.timeUs - first.timeUs);
      const proto::Vec3 moved{state.position.x - first.position.x,
                              state.position.y - first.position.y,
                              state.position.z - first.position.z};
      CHECK(Apart(cut.driver[n].position, moved) < 0.002f);
    }
    std::size_t came = 0, frames = 0;
    for (const auto &event : cut.events)
      ++(event.frame ? frames : came);
    CHECK(came == thing.states.size());
    CHECK(static_cast<double>(frames) > thing.Seconds() * 55.0);
    if (moment.Body()) {
      ++bodies;
      const auto walked = ride::JudgeWalk(cut);
      MESSAGE(name << ": " << walked.frames << " frames, " << walked.jumps << " jumps, at most "
                   << walked.fastest << " m/s drawn (" << walked.fastestTold
                   << " told); speed changes " << walked.changeRms << " m/s rms a frame, "
                   << walked.worstChange << " at most between states; " << walked.worstOff
                   << " m off its path, " << walked.worstLagMs << " ms in the past at most");
      CHECK(walked.frames > 0);
      // No faster than it went, but for a correction's fade.
      CHECK(walked.fastest < walked.fastestTold * 1.15f + 2.f * sync::Track::kBlendSpeed);
      CHECK(walked.worstLagMs <= 400.0);
    } else if (moment.kind == "street") {
      CHECK(!ride::ReplayStreet(cut).empty());
    } else {
      CHECK(!ride::Replay(cut).empty());
    }
  }
  CHECK(bodies > 0);
}

TEST_CASE("a recorded run as cases: its own frames, and only those it was drawn in") {
  sim::Moved car{.mover = sim::Mover::Car, .id = 3, .states = {}};
  constexpr std::uint64_t kHost = 900'000'000'000, kLocal = 5'000'000;
  for (int n = 0; n < 60; ++n) {
    sim::Told told;
    told.state.timeUs = kHost + static_cast<std::uint64_t>(n) * 33'000;
    told.hostUs = told.state.timeUs + 15'000;
    told.state.position = {100.f + static_cast<float>(n) * 0.33f, 7.f, 0.f};
    told.state.velocity = {10.f, 0.f, 0.f};
    told.state.orientation = {0.f, 0.f, 0.6f, 0.8f};
    car.states.push_back(told);
  }
  runs::Writer writer(1'000);
  writer.Begin(1'000, kLocal, "guest");
  for (int n = 0; n < 60; ++n) {
    const auto us = static_cast<std::uint64_t>(n) * 33'000 + 20'000;
    writer.Add(runs::Frame{.number = 10u + static_cast<std::uint64_t>(n),
                           .momentUs = kLocal + us,
                           .hostUs = kHost + us,
                           .engineStepS = 0.033f,
                           .worldStepS = 0.033f,
                           .dilation = 1.f});
    if (n >= 20) // our V gets in
      writer.Add(runs::Car{.player = 3, .bodyDelayUs = 66'000, .delayUs = 70'000, .turn = {}});
  }
  std::string error;
  const auto entries = runs::Read(writer.Take(), error);
  const auto text = sim::CaseOf(car, entries, {.what = "a ride"}, error);
  REQUIRE_MESSAGE(!text.empty(), error);
  const auto moment = ReadBack(text);
  const auto drawn = ride::Replay(moment.cuts.front());
  CHECK(drawn.size() == 40);
  // Each state came 5 ms before the frame of its number.
  std::uint64_t came = 0;
  for (const auto &event : moment.cuts.front().events) {
    if (event.frame)
      CHECK(event.hostUs == came + 5'000);
    came = event.hostUs;
  }
  for (const auto &frame : drawn) {
    CHECK(frame.event->bodyUs == 66'000);
    CHECK(frame.event->stepS == doctest::Approx(0.033f));
    CHECK(frame.event->hostUs == frame.event->localUs); // one clock, as nothing moved it
  }
  // Drawn where it was, less than a tenth of a second ago.
  const auto &last = drawn.back();
  CHECK(last.drawn.view.position.x == doctest::Approx(59 * 0.33f).epsilon(0.1));
  CHECK(last.drawn.view.orientation.r == doctest::Approx(0.8f).epsilon(0.01));
  // Nothing of it in another minute.
  CHECK(sim::CaseOf(car, entries, {.what = "", .fromUs = kHost * 2}, error).empty());
  CHECK(!error.empty());
}

TEST_CASE(
    "a recorded run as cases: its time by the wall clock, from frames before the clocks met") {
  runs::Writer writer(1'000);
  writer.Begin(50'000, 5'000'000, "guest");
  std::string error;
  CHECK(!sim::HostAtWall(runs::Read(runs::Writer(writer).Take(), error), 50'000));
  // As a game that joins records it: 0 for a host not heard yet.
  writer.Add(runs::Frame{.number = 1, .momentUs = 5'010'000, .hostUs = 0});
  writer.Add(runs::Frame{.number = 2, .momentUs = 5'043'000, .hostUs = 900'000'043'000});
  const auto entries = runs::Read(writer.Take(), error);
  CHECK(sim::HostAtWall(entries, 50'000) == 900'000'000'000);
  CHECK(sim::HostAtWall(entries, 52'000) == 900'002'000'000);
  CHECK(sim::HostAtWall(entries, 49'000) == 899'999'000'000);
}
