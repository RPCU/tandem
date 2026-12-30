// The real rides of tests/data/rides on machines and links drawn from a seed
// (ride_mix.hpp), judged as ride_replay_test.cpp judges the recorded ones.
// TANDEM_RIDE_SEED=N runs that seed alone; TANDEM_RIDE_SEEDS=COUNT that many
// (CI: the first kSeeds, always the same).

#include "ride_judge.hpp"
#include "ride_mix.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <string>

using namespace tandem;

namespace {
constexpr std::uint64_t kSeeds = 40;

std::uint64_t Asked(const char *name, std::uint64_t otherwise) {
  const char *value = std::getenv(name);
  return value ? std::strtoull(value, nullptr, 10) : otherwise;
}
} // namespace

TEST_CASE("real rides on mixed machines: any frame rate, jitter, loss and stall") {
  const auto only = Asked("TANDEM_RIDE_SEED", 0);
  const auto first = only ? only : 1, last = only ? only : Asked("TANDEM_RIDE_SEEDS", kSeeds);
  for (const std::string name :
       {"normal", "stop-and-go", "wall", "slow-motion", "stalls", "get-in"}) {
    const auto moment = ride::Read(std::string(TANDEM_TEST_DATA) + "/rides/" + name + ".ride");
    float worst = 0.f, worstHit = 0.f, worstOff = 0.f;
    double worstLag = 0;
    std::string worstMix;
    int frames = 0;
    for (auto seed = first; seed <= last; ++seed) {
      const auto mix = ride::Mix::Of(seed);
      const auto said = mix.Say();
      CAPTURE(name);
      CAPTURE(said);
      // One cut a seed: the stalls' 15 in turn.
      const auto seen = ride::Judge(ride::Mixed(moment.cuts[seed % moment.cuts.size()], mix));
      CHECK(seen.puts == 1);
      CHECK(seen.worstLagMs < 400.0);
      frames += seen.frames;
      worstHit = std::max(worstHit, seen.worstHitChange);
      worstOff = std::max(worstOff, seen.worstOff);
      worstLag = std::max(worstLag, seen.worstLagMs);
      if (seen.worstChange > worst) {
        worst = seen.worstChange;
        worstMix = said;
      }
    }
    MESSAGE(name << ": " << frames << " frames, speed changes at most " << worst << " m/s a frame ("
                 << worstMix << "), " << worstHit << " at a hit; " << worstOff
                 << " m off the driver's path, " << worstLag << " ms in the past at most");
  }
}
