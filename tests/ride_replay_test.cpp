// Real rides (tests/data/rides, two games on 2026-12-23) through today's
// sync::RemoteCar, judged as their passenger saw them
// (docs/architecture/recordings.md, "Ride moments").

#include "ride_judge.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <optional>
#include <string>
#include <vector>

using namespace tandem;

using namespace tandem::ride;

namespace {
// TANDEM_RIDE_DUMP=DIR: each cut's frames as DIR/NAME-CUT.csv, for a viewer
// (docs/architecture/recordings.md, "Ride moments").
void Dump(const ride::Cut &cut, const std::string &name, std::size_t number) {
  const char *folder = std::getenv("TANDEM_RIDE_DUMP");
  if (!folder)
    return;
  const Truth truth{cut.driver};
  std::ofstream out(std::filesystem::path(folder) / (name + "-" + std::to_string(number) + ".csv"));
  out << "host_us,moment_us,step_s,x,y,z,qi,qj,qk,qr,vx,vy,vz,true_x,true_y,true_z,put\n";
  // (The first moments drawn lie before the cut's start.)
  const auto signedUs = [](std::uint64_t us) {
    return static_cast<std::int64_t>(us - ride::kStartUs);
  };
  for (const auto &frame : ride::Replay(cut)) {
    const auto &view = frame.drawn.view;
    const auto at = truth.At(frame.trace.renderUs);
    out << signedUs(frame.event->hostUs) << ',' << signedUs(frame.trace.renderUs) << ','
        << frame.event->stepS;
    for (const float value : {view.position.x, view.position.y, view.position.z, view.orientation.i,
                              view.orientation.j, view.orientation.k, view.orientation.r,
                              view.velocity.x, view.velocity.y, view.velocity.z, at.x, at.y, at.z})
      out << ',' << value;
    out << ',' << static_cast<int>(frame.trace.put) << '\n';
  }
}

Seen Judge(const std::string &name, double mostLagMs = 120.0) {
  const auto moment = ride::Read(std::string(TANDEM_TEST_DATA) + "/rides/" + name + ".ride");
  Seen all;
  for (std::size_t n = 0; n < moment.cuts.size(); ++n) {
    CAPTURE(name);
    CAPTURE(n);
    Dump(moment.cuts[n], name, n);
    const auto seen = Judge(moment.cuts[n]);
    all.lagMs += seen.lagMs * seen.frames;
    all.frames += seen.frames;
    all.hits += seen.hits;
    all.puts += seen.puts;
    all.stalls += seen.stalls;
    all.worstChange = std::max(all.worstChange, seen.worstChange);
    all.worstHitChange = std::max(all.worstHitChange, seen.worstHitChange);
    all.worstOff = std::max(all.worstOff, seen.worstOff);
    all.worstCalmOff = std::max(all.worstCalmOff, seen.worstCalmOff);
    all.worstLagMs = std::max(all.worstLagMs, seen.worstLagMs);
    all.worstFromGame = std::max(all.worstFromGame, seen.worstFromGame);
  }
  all.lagMs /= std::max(all.frames, 1);
  MESSAGE(name << " (" << moment.what << "): " << all.frames << " frames, " << all.stalls
               << " stalls, " << all.puts << " puts; speed changes at most " << all.worstChange
               << " m/s a frame (" << all.worstHitChange << " at a hit, " << all.hits
               << " frames over " << kMostChangeMs << "); off the driver's path at most "
               << all.worstCalmOff << " m (" << all.worstOff << " around a stall or a hit); "
               << all.lagMs << " ms in the past, " << all.worstLagMs << " at most; off the game's "
               << "own drawing " << all.worstFromGame << " m");
  // As far in the past as the stream needs, whatever happens.
  CHECK(all.worstLagMs < 260.0);
  CHECK(all.lagMs < mostLagMs);
  return all;
}

// A cut up to its driver's first silence (a car joined to another ride's).
ride::Cut BeforeSilence(ride::Cut cut) {
  for (std::size_t n = 1; n < cut.driver.size(); ++n)
    if (cut.driver[n].timeUs - cut.driver[n - 1].timeUs >= kSilenceUs) {
      const auto endUs = cut.driver[n - 1].timeUs;
      cut.driver.resize(n);
      std::erase_if(cut.events, [&](const ride::Event &event) {
        return event.frame ? event.hostUs > endUs + 200'000 : event.submitted >= n;
      });
      break;
    }
  return cut;
}
} // namespace

TEST_CASE("a real ride: a normal drive") {
  const auto seen = Judge("normal");
  CHECK(seen.frames > 400);
  CHECK(seen.puts == 1);
  CHECK(seen.worstOff < kOneStepM);
}

TEST_CASE("a real ride: 15 stalls of the driver's game") {
  const auto seen = Judge("stalls");
  CHECK(seen.stalls == 15);
  // 630 ms at 25 m/s while its world moved a frame (1.7 m of the 15.8 its
  // speed says): the guess runs on up to the 14.1 left, then waits for it.
  CHECK(seen.worstOff < 15.f);
  CHECK(seen.worstCalmOff < kOneStepM);
}

TEST_CASE("a real ride: slow motion on the passenger's game") {
  const auto seen = Judge("slow-motion");
  CHECK(seen.puts == 1);
  CHECK(seen.worstOff < kOneStepM);
}

TEST_CASE("a real ride: a hard stop at a wall") {
  const auto seen = Judge("wall");
  CHECK(seen.hits > 0);
  CHECK(seen.puts == 1);
  CHECK(seen.worstOff < kOneStepM);
}

// Three moments of one ride with its limits set before it (F1 and L3, two
// games on 2026-12-24): no frame over 1.5 m/s off the one before, never put
// after the first, back on its car within seconds (worstCalmOff). In game:
// 0.98 m/s at most over its five minutes, no put.
TEST_CASE("a real ride: the driver's whole game stopped for a second") {
  // Its net thread too, so nothing said the freeze: driven on as a loss.
  const auto seen = Judge("process-stopped");
  CHECK(seen.puts == 1);
  CHECK(seen.worstCalmOff < 0.5f);
  CHECK(seen.worstOff < 15.f);
}

TEST_CASE("a real ride: the driver's pause menu stops every game for 10 s") {
  const auto seen = Judge("pause-menu");
  CHECK(seen.puts == 1);
  CHECK(seen.worstOff < 1.5f);
}

TEST_CASE("a real ride: over 20 m/s in the passenger's own slow motion") {
  // At a fifth: past the engine's 100 m/s as that world counts it.
  const auto seen = Judge("slow-over-20");
  CHECK(seen.puts == 1);
  CHECK(seen.worstCalmOff < kOneStepM);
  CHECK(seen.worstOff < 6.5f); // the driver's game stalled 446 ms at 17 m/s
}

TEST_CASE("a real ride: stop and go") {
  const auto seen = Judge("stop-and-go");
  CHECK(seen.puts == 1);
  CHECK(seen.worstOff < kOneStepM);
}

TEST_CASE("a real ride: getting in, and out and in again") {
  // A standing car's states come 200 ms apart: drawn as far back as that
  // when it sets off.
  CHECK(Judge("get-in", 200.0).worstOff < 0.3f);
  const auto again = Judge("out-and-in");
  CHECK(again.puts == 1); // on from where it stood
  CHECK(again.worstOff < kOneStepM);
}

TEST_CASE("a real ride: a parked car driven off elsewhere") {
  // Put where it is heard again, once, never slid there.
  const auto seen = Judge("driven-elsewhere");
  CHECK(seen.puts == 2);
  CHECK(seen.worstOff < kOneStepM);
}

// Every made-up variant of two recorded drives: `change` (Frozen, Lost) for
// 0.3 to 1.2 s at 2 to 8 m/s. It is the same car all along: eased, never
// put, no speed change over kMostChangeMs a frame (Judge).
static void Vary(const std::string &what,
                 ride::Cut (*change)(ride::Cut, std::size_t, std::uint64_t)) {
  int made = 0;
  Seen worst;
  for (const float speed : {2.f, 3.f, 4.f, 5.f, 6.f, 7.f, 8.f}) {
    int here = 0;
    for (const std::string name : {"stop-and-go", "driven-elsewhere"}) {
      const auto moment = ride::Read(std::string(TANDEM_TEST_DATA) + "/rides/" + name + ".ride");
      const auto cut = BeforeSilence(moment.cuts.front());
      REQUIRE(Judge(cut).puts == 1);
      std::uint64_t lastUs = 0;
      for (std::size_t n = 30, found = 0; n + 60 < cut.driver.size() && found < 3; ++n) {
        const auto &state = cut.driver[n];
        if (std::abs(Length(state.velocity) - speed) > 0.3f || state.timeUs < lastUs + 1'000'000)
          continue;
        lastUs = state.timeUs;
        ++found;
        ++here;
        for (const std::uint64_t us : {300'000, 600'000, 900'000, 1'200'000}) {
          CAPTURE(what);
          CAPTURE(name);
          CAPTURE(speed);
          CAPTURE(static_cast<double>(state.timeUs - ride::kStartUs) / 1e6);
          CAPTURE(us);
          // Back on its car 4 s after, or ahead of a crawling one and waiting:
          // the copy never backs up while its car moves (1 m/s, 2 m ahead
          // after a freeze not said: 1 of the 252).
          const auto seen = Judge(change(cut, n, us), state.timeUs + us + kOverStallUs);
          CHECK(seen.puts == 1);
          CHECK(seen.settledOff < 2.2f);
          ++made;
          worst.worstChange = std::max(worst.worstChange, seen.worstChange);
          worst.worstOff = std::max(worst.worstOff, seen.worstOff);
        }
      }
    }
    CAPTURE(speed);
    CHECK(here > 0);
  }
  MESSAGE(what << ": " << made << " made: at most " << worst.worstChange << " m/s a frame, "
               << worst.worstOff << " m off");
}

TEST_CASE("made up: the driver's game freezes while its car goes slowly") {
  // Longer than the guess lasts at that speed (1.5 gaps, then 8 m/s2 to a
  // stand): the car is heard again behind where the guess stopped.
  Vary("frozen", ride::Frozen);
  // And known frozen (a 0.4.1 driver's): braked and waited for.
  Vary("frozen and said", ride::FrozenSaid);
}

TEST_CASE("made up: a slow car's states lost while it drives on") {
  // Heard again ahead of where the guess stopped.
  Vary("lost", ride::Lost);
}

TEST_CASE("every ride moment kept is judged by a case above or in walk_replay_test.cpp") {
  std::vector<std::string> judged{
      "driven-elsewhere", "get-in",       "normal", "out-and-in",  "pause-menu", "process-stopped",
      "slow-motion",      "slow-over-20", "stalls", "stop-and-go", "wall"};
  for (const char *walked : {"fight-run", "put-7m", "street", "v-few-steps", "walk"})
    judged.push_back(walked);
  std::ranges::sort(judged);
  std::vector<std::string> kept;
  for (const auto &file :
       std::filesystem::directory_iterator(std::string(TANDEM_TEST_DATA) + "/rides"))
    kept.push_back(file.path().stem().string());
  std::ranges::sort(kept);
  CHECK(kept == judged);
}
