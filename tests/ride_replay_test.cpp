// Real rides (tests/data/rides, two games on 2026-12-23) through today's
// sync::RemoteCar, judged as their passenger saw them
// (docs/architecture/recordings.md, "Ride moments").

#include "ride_replay.hpp"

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

namespace {
using Put = sync::VehicleTrack::Put;

constexpr float kMostChangeMs = 1.5f; // m/s from one frame to the next
// A submission's stamp and its car's place disagree by up to one engine step
// (66 ms at 25 m/s): the copy goes on evenly past one that does.
constexpr float kOneStepM = 1.65f;
constexpr std::uint64_t kHitUs = 400'000;
constexpr std::uint64_t kStallUs = 150'000;
constexpr std::uint64_t kOverStallUs = 4'000'000; // eased back within this
// Silent longer than any freeze of a driver's game seen: a car heard again
// may be put.
constexpr std::uint64_t kSilenceUs = 2'000'000;

float Length(const proto::Vec3 &v) { return std::hypot(v.x, v.y, v.z); }
proto::Vec3 Minus(const proto::Vec3 &a, const proto::Vec3 &b) {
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
  float worstCalmOff{};   // the same, no stall or hit just before
  double lagMs{};         // the mean
  double worstLagMs{};
  float worstFromGame{}; // off what the game drew (a case with --drawn)
};

Seen Judge(const ride::Cut &cut) {
  const Truth truth{cut.driver};
  Seen seen;
  for (std::size_t n = 1; n < cut.driver.size(); ++n) {
    const auto gap = cut.driver[n].timeUs - cut.driver[n - 1].timeUs;
    seen.stalls += gap >= kStallUs && gap < kSilenceUs && Length(cut.driver[n].velocity) > 1.f;
  }
  const auto frames = ride::Replay(cut);
  std::optional<proto::Vec3> speedBefore;
  for (std::size_t n = 0; n < frames.size(); ++n) {
    const auto &frame = frames[n];
    const auto &event = *frame.event;
    const auto &view = frame.drawn.view;
    const auto moment = frame.trace.renderUs;
    CAPTURE(static_cast<double>(event.hostUs - ride::kStartUs) / 1e6);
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
    const float hit = truth.Hit(moment + 100'000, kHitUs);
    seen.worstOff = std::max(seen.worstOff, off);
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
        CHECK(change < kMostChangeMs);
      }
    }
    speedBefore = speed;
    if (event.drawn)
      seen.worstFromGame = std::max(seen.worstFromGame, Length(Minus(view.position, event.at)));
  }
  seen.lagMs /= std::max(seen.frames, 1);
  return seen;
}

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
  // 630 ms at 25 m/s while its world moved a frame: the guess runs on, then
  // waits for it.
  CHECK(seen.worstOff < 14.f);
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
  CHECK(again.puts == 2); // not drawn meanwhile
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
static void Vary(const char *what, ride::Cut (*change)(ride::Cut, std::size_t, std::uint64_t)) {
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
          const auto seen = Judge(change(cut, n, us));
          CHECK(seen.puts == 1);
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
}

TEST_CASE("made up: a slow car's states lost while it drives on") {
  // Heard again ahead of where the guess stopped.
  Vary("lost", ride::Lost);
}

TEST_CASE("every ride moment kept is judged by a case above") {
  const std::vector<std::string> judged{"driven-elsewhere", "get-in", "normal",      "out-and-in",
                                        "slow-motion",      "stalls", "stop-and-go", "wall"};
  std::vector<std::string> kept;
  for (const auto &file :
       std::filesystem::directory_iterator(std::string(TANDEM_TEST_DATA) + "/rides"))
    kept.push_back(file.path().stem().string());
  std::ranges::sort(kept);
  CHECK(kept == judged);
}
