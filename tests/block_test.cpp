// The block (docs/architecture/sim.md): the same placed people and parked
// cars in every simulated game's world, compared body by body on every
// screen. Each fault it was built for is played twice: with the scripts'
// round as it was before the fix, which it must see, and as it is, which it
// must find clean.

#include "tandem/sim/block.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <iostream>
#include <string>
#include <utility>
#include <vector>

using namespace tandem;
using What = sim::BlockStep::What;

namespace {
constexpr proto::Vec3 kAtCorner{2.f, -6.f, 0.f}, kBeside{-3.f, -6.f, 0.f}, kAway{230.f, -7.f, 0.f};

void Say(const sim::BlockResult &result) {
  for (const auto &finding : result.findings)
    MESSAGE(finding);
  std::string counts;
  for (const auto &[what, count] : result.counts)
    counts += what + " " + std::to_string(count) + ", ";
  std::cout << "block: " << counts << "longest in sight " << result.longestInSight << " s\n";
}

// How many seeds the rules of before a fix are played with.
constexpr std::uint64_t kBefore = 8;

// One plan under the rules as they are, and under `before`.
struct Case {
  const char *name;
  sim::BlockOptions options;
  sim::BlockRules before;
  const char *finds; // what the round before the fix must be told
};
} // namespace

TEST_CASE("block: what each fix mended is seen before it, and gone after it") {
  std::vector<Case> cases;
  // #1073: three of a gang at a corner in both worlds; the guest comes from
  // down the street, its own three announced before the two are linked.
  cases.push_back({"three alike, one entry",
                   {.seconds = 22.,
                    .plan = {{3., 1, What::Walk, kAtCorner}, {3., 0, What::Walk, kBeside}},
                    .starts = {{230.f, -7.f, 0.f}, {-190.f, -7.f, 0.f}},
                    .drops = false},
                   {.memberIds = false},
                   "block: twice"});
  // holdback-due: the guest there first, the host after.
  cases.push_back({"the guest first, the host after",
                   {.seconds = 26.,
                    .plan = {{6., 0, What::Walk, kAtCorner}},
                    .starts = {kAway, kBeside},
                    .drops = false},
                   {.heldVerdict = false},
                   "block: twice"});
  // #955: one parked car no game may remove, in both worlds.
  cases.push_back({"one parked car in both worlds",
                   {.seconds = 22.,
                    .plan = {{3., 1, What::Walk, kAtCorner}, {3., 0, What::Walk, kBeside}},
                    .starts = {{230.f, -7.f, 0.f}, {-190.f, -7.f, 0.f}},
                    .drops = false},
                   {.pairsCars = false},
                   "block: car twice"});

  // 2026-12-24, found by the block itself. A post 92 m from the host's V,
  // inside its region and past its people: a guest beside it held its own back.
  cases.push_back(
      {"past the host's people",
       {.seconds = 16., .plan = {}, .starts = {{-92.f, -7.f, 0.f}, kAtCorner}, .drops = false},
       {.standIns = false},
       "block: missing"});
  // One of the corner's three killed there: the ledger kept a living one out.
  cases.push_back({"one of three killed",
                   {.seconds = 22.,
                    .plan = {{6., 0, What::Kill, {}}},
                    .starts = {kAtCorner, kBeside},
                    .drops = false},
                   {.corpseCounts = false},
                   "block: too few"});
  // A parked car nobody may remove streams in where the partner's copy stands.
  cases.push_back({"a parked car streamed in late",
                   {.seconds = 22.,
                    .plan = {{4., 1, What::Walk, kAtCorner}},
                    .starts = {kBeside, {140.f, -7.f, 0.f}},
                    .drops = false},
                   // (The spot rule, a later fix, mends it too: off as it was.)
                   {.lateCar = false, .yieldsSpot = false},
                   "block: car twice"});
  // Two saves: the host has cleared the corner; one of the story's people is
  // the guest's alone. Neither is shared where the host's world decides.
  cases.push_back({"a camp the host has cleared",
                   {.seconds = 30., .starts = {kAtCorner, kBeside}, .differ = 1, .drops = false},
                   {.theirWorld = false},
                   "block: cleared"});
  cases.push_back(
      {"one of the story's people",
       {.seconds = 16., .starts = {{-74.f, -7.f, 0.f}, kAtCorner}, .differ = 2, .drops = false},
       {.theirWorld = false},
       "block: story"});

  std::vector<sim::BlockOptions> runs;
  for (auto &one : cases) {
    if (one.options.plan.empty()) // (none: the seed's own)
      one.options.plan = {{0.5, 1, What::Walk, one.options.starts[1]}};
    runs.push_back(one.options);
    // (Whose body streams in first is the seed's: a fault that needs the
    // other order shows in one of a few.)
    for (std::uint64_t k = 0; k < kBefore; ++k) {
      runs.push_back(one.options);
      runs.back().seed += k;
      runs.back().rules = one.before;
    }
  }
  const auto results = sim::RunBlocks(runs);
  for (std::size_t i = 0; i < cases.size(); ++i) {
    INFO(std::string(cases[i].name));
    const auto *result = &results[(1 + kBefore) * i];
    Say(*result);
    CHECK(result->Clean());
    CHECK(std::any_of(result + 1, result + 1 + kBefore,
                      [&](const auto &before) { return before.Found(cases[i].finds); }));
  }
}

TEST_CASE("block: a V that travels to a corner sees each person there once") {
  // The guest lands beside the host three times: its own copies stream in as
  // the host's people are shown.
  const auto run = [](bool swaps) {
    sim::BlockOptions options{.seconds = 34.,
                              .plan = {{4., 1, What::Jump, kAway},
                                       {9., 1, What::Jump, kAtCorner},
                                       {15., 1, What::Jump, kAway},
                                       {20., 1, What::Jump, kBeside}},
                              .starts = {kAtCorner, kBeside},
                              .drops = false};
    options.rules.swaps = swaps;
    return options;
  };
  const std::vector<sim::BlockOptions> runs{run(true), run(false)};
  const auto results = sim::RunBlocks(runs);
  for (const auto &result : results)
    Say(result);
  CHECK(results[0].Clean());
  MESSAGE("before its eyes, twice: " << results[0].doubledSeen << " s, asked for at once "
                                     << results[1].doubledSeen << " s");
  CHECK(results[0].doubledSeen < results[1].doubledSeen);
  CHECK(results[0].longestDoubledSeen < 1.5);
}

TEST_CASE("block: the awkward moments leave one body of each on every screen") {
  const std::vector<proto::Vec3> together{kAtCorner, kBeside};
  std::vector<sim::BlockOptions> runs{
      // An owner leaves its people to the other as one of them dies.
      {.seconds = 20.,
       .plan = {{4., 0, What::KillGiven, {}}, {4.5, 0, What::Walk, {110.f, -7.f, 0.f}}},
       .starts = together},
      {.seconds = 20.,
       .plan = {{4., 1, What::KillTaken, {}}, {4.5, 0, What::Walk, {110.f, -7.f, 0.f}}},
       .starts = together},
      // A session left and joined again in one world.
      {.seconds = 20.,
       .plan = {{6., 1, What::Leave, {}}, {10., 1, What::Join, {}}},
       .starts = together},
      // A save loaded in the middle, the guest's, then the host's.
      {.seconds = 22.,
       .plan = {{5., 1, What::Load, {}}, {13., 0, What::Load, {}}},
       .starts = together},
      // The crate pushed as its area changes hands.
      {.seconds = 14.,
       .plan = {{5., 1, What::Push, {}}, {5.05, 1, What::Jump, {-190.f, -7.f, 0.f}}},
       .starts = together},
  };
  for (const auto &result : sim::RunBlocks(runs)) {
    Say(result);
    CHECK(result.Clean());
  }
}

TEST_CASE("block: a few seeds, two to four games") {
  std::vector<sim::BlockOptions> runs;
  for (std::uint64_t seed = 1; seed <= 6; ++seed)
    runs.push_back({.games = 2 + seed % 3,
                    .seed = seed,
                    .seconds = 30.,
                    .grace = 6.,
                    .differ = static_cast<int>(seed % 3)});
  const auto results = sim::RunBlocks(runs);
  for (std::size_t i = 0; i < runs.size(); ++i) {
    INFO("seed " << runs[i].seed << ", " << runs[i].games << " games");
    Say(results[i]);
    CHECK(results[i].Clean());
  }
}

TEST_CASE("block: a parked car two games share from their own areas, bumped (F41)") {
  sim::BlockOptions before{.games = 2,
                           .seed = 2,
                           .seconds = 26.,
                           .grace = 6.,
                           .plan = {{4., 1, What::Shove, {}}},
                           .starts = {{85.f, -7.f, 0.f}, {163.f, -6.f, 0.f}},
                           .drops = false},
      after = before;
  before.rules.yieldsSpot = false;
  const std::vector<sim::BlockOptions> runs{before, after};
  const auto results = sim::RunBlocks(runs);
  Say(results[0]);
  Say(results[1]);
  CHECK_FALSE(results[0].Clean());
  CHECK(results[1].Clean());
}

TEST_CASE("block: a moved car handed to a game that runs its own of that spot (F41, seed 2)") {
  sim::BlockOptions before{.games = 4, .seed = 2, .grace = 6.}, after = before;
  before.rules.takenJoins = false;
  const std::vector<sim::BlockOptions> runs{before, after};
  const auto results = sim::RunBlocks(runs);
  Say(results[0]);
  Say(results[1]);
  CHECK_FALSE(results[0].Clean());
  CHECK(results[1].Clean());
}

TEST_CASE("block: a car a session left there, and one moved as another's body (seeds 17, 38)") {
  sim::BlockOptions left{.games = 4, .seed = 17}, moved{.games = 4, .seed = 38};
  const std::vector<sim::BlockOptions> after{left, moved};
  left.rules.takesBackLeft = false;
  moved.rules.movedKnown = false;
  // (Seed 38 needs its timing: several runs.)
  const std::vector<sim::BlockOptions> before{left, moved, moved, moved};
  const auto twice = [](const sim::BlockResult &result) {
    for (const auto &finding : result.findings)
      if (finding.find("car twice") != std::string::npos)
        return true;
    return false;
  };
  const auto off = sim::RunBlocks(before), on = sim::RunBlocks(after);
  CHECK(twice(off[0]));
  CHECK((twice(off[1]) || twice(off[2]) || twice(off[3])));
  CHECK_FALSE(twice(on[0]));
  CHECK_FALSE(twice(on[1]));
}
