// People and street cars as real games told them (tests/data/rides), through
// today's sync::Track and VehicleTrack, judged as another player sees them;
// then on machines and links drawn from a seed, as ride_mix_test.cpp does for
// rides (docs/architecture/recordings.md, "Ride moments").

#include "ride_mix.hpp"
#include "walk_judge.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <string>

using namespace tandem;

namespace {
ride::Cut Load(const std::string &name) {
  return ride::Read(std::string(TANDEM_TEST_DATA) + "/rides/" + name + ".ride").cuts.front();
}

struct Bound {
  std::string name;
  bool street;
  float changeRms;   // m/s from frame to frame
  float worstChange; // m/s: a sudden stop or start of its own
};
const Bound kBounds[] = {
    {"walk", false, 0.2f, 2.f},
    {"v-few-steps", false, 0.15f, 2.f},
    {"fight-run", false, 0.6f, 7.f},
    {"street", true, 0.4f, 2.f},
};

ride::Walked JudgeOf(const Bound &bound, const ride::Cut &cut) {
  return bound.street ? ride::JudgeStreet(cut) : ride::JudgeWalk(cut);
}
} // namespace

TEST_CASE("real people and a street car: drawn at their pace, on their path") {
  for (const auto &bound : kBounds) {
    CAPTURE(bound.name);
    const auto walked = JudgeOf(bound, Load(bound.name));
    MESSAGE(bound.name << ": " << walked.frames << " frames, " << walked.changeRms
                       << " m/s rms a frame, " << walked.worstChange << " at most; "
                       << walked.fastest << " m/s drawn, " << walked.fastestTold << " told; "
                       << walked.worstOff << " m off its path; " << walked.worstLagMs << " ms");
    CHECK(walked.frames > 300);
    CHECK(walked.jumps == 0);
    CHECK(walked.changeRms < bound.changeRms);
    CHECK(walked.worstChange < bound.worstChange);
    CHECK(walked.fastest < walked.fastestTold * 1.05f + 0.1f);
    CHECK(walked.worstOff < 0.1f);
    CHECK(walked.worstLagMs < 200.0);
  }
}

TEST_CASE("a real V put 7 m off: there at once, not flown past") {
  // As its game told it: 112 m/s for one state, then nothing for 0.2 s.
  const auto cut = Load("put-7m");
  const auto far = [&](const proto::Vec3 &from, const proto::Vec3 &to) {
    return std::hypot(to.x - from.x, to.y - from.y, to.z - from.z);
  };
  const auto &first = cut.driver.front().position, &last = cut.driver.back().position;
  REQUIRE(far(first, last) == doctest::Approx(7.f).epsilon(0.01));
  int there = 0;
  for (const auto &frame : ride::ReplayBody(cut)) {
    const bool here = far(frame.view.position, last) < 0.05f;
    there += here;
    CHECK((here || far(frame.view.position, first) < 0.05f));
  }
  CHECK(there > 100);
}

TEST_CASE("real people and a street car on mixed machines") {
  const char *seeds = std::getenv("TANDEM_RIDE_SEEDS"), *only = std::getenv("TANDEM_RIDE_SEED");
  const std::uint64_t first = only ? std::strtoull(only, nullptr, 10) : 1;
  const std::uint64_t last = only ? first : seeds ? std::strtoull(seeds, nullptr, 10) : 40;
  for (const auto &bound : kBounds) {
    const auto cut = Load(bound.name);
    float over = 0.f, off = 0.f;
    double lag = 0;
    std::string overMix, offMix;
    for (auto seed = first; seed <= last; ++seed) {
      const auto mix = ride::Mix::Of(seed);
      const auto said = mix.Say();
      CAPTURE(bound.name);
      CAPTURE(said);
      const auto walked = JudgeOf(bound, ride::Mixed(cut, mix));
      const float faster = walked.fastest - walked.fastestTold;
      if (faster > over) {
        over = faster;
        overMix = said;
      }
      if (walked.worstOff > off) {
        off = walked.worstOff;
        offMix = said;
      }
      lag = std::max(lag, walked.worstLagMs);
      // A lost state is guessed over and corrected at 1.5 m/s at most
      // (a street car's fade: its own, VehicleTrack::AtBefore).
      if (!bound.street)
        CHECK(faster < walked.fastestTold * 0.25f + 2.f * sync::Track::kBlendSpeed);
      CHECK(walked.worstLagMs <= 450.0);
    }
    MESSAGE(bound.name << ": at most " << over << " m/s faster than told (" << overMix << "), "
                       << off << " m off its path (" << offMix << "), " << lag
                       << " ms in the past");
  }
}
