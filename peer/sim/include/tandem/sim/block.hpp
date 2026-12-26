#pragma once

// One city block that stands in every game (docs/architecture/sim.md, "The
// block"). The simulated games' worlds (world.hpp, streets.hpp) were too
// clean: each spawned its own people and cars, and no two games ever held a
// copy of the same one. Here every game's world has the same placed people
// (a community entry of three alike, one of two, a vendor alone) and the
// same parked cars, streams them in and out round its V, and shares, holds
// back, pairs and hands over as the scripts do.
//
// The endpoint, the referee and the rules (npcs::, twins::, regions::,
// traffic::) are the real ones. What Npcs.reds and Traffic.reds do between
// them (the round, who is held back, whose body becomes a proxy) is written
// again here, by hand: a fault of the scripts themselves is not found here
// but in the redscript VM (tests/scripts), and what a body does once spawned
// or hidden only in the game. A rule of BlockRules turned off gives the
// round as it was before that fix: the tests prove the block sees the fault.
//
// Every game is in one process, so the check compares bodies, not records:
// near a V, one person is one body on that screen, never two, never none
// for more than kBlockGrace, whoever runs it.

#include "tandem/shaping.hpp"
#include "tandem/sim/names.hpp"

#include <cstddef>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <span>
#include <string>
#include <vector>

namespace tandem::sim {
// A person or a car twice, or not at all, on a screen near its V for longer
// than this is told. A twin that waits in its V's sight before it fades
// (Npcs.reds SuppressSoon, 20 s at most) is counted apart: by design.
inline constexpr double kBlockGrace = 2.0;
// One before a V's eyes this long is listed (BlockResult::seen).
inline constexpr double kBlockSeen = 0.8;

// The fixes the block's round has (all on: as the scripts are now).
struct BlockRules {
  // Each NPC of a community entry is named under a member id of its own
  // (#1073); off: the first under the entry's, the others under none.
  bool memberIds{true};
  // Our copies waiting to be held back are looked at again every round,
  // listed or not (d5a9c5aad); off: only when a round lists them.
  bool heldEveryRound{true};
  // ... and their whole verdict is asked again (branch holdback-due); off:
  // one no region covers waits no more, a proxy's twin on the host too.
  bool heldVerdict{true};
  // One of ours the list drops for a moment keeps its number (#1113).
  bool keepsUnlisted{true};
  // Two worlds' parked cars at one spot are one car (#955).
  bool pairsCars{true};
  // A car of ours that became the pair's body keeps none (#1100); off: its
  // body is left over, and removed under the pair's proxy.
  bool pairKeepsNoBody{true};
  // Our copy of a placed person is held back one for one against who stands
  // in for it: a proxy, or one we took over from another game; one nobody
  // stands in for is ours to share after a wait, covered or not, and one
  // held back comes back once its stand-in went. Off: any proxy of its entry
  // holds back every copy of ours, a region over it does alone, one we took
  // over does not, and none held back returns before it streams in again.
  bool standIns{true};
  // A proxy that comes by our own check (put off while far, or missing
  // after a load) has its twin among ours give way too; off: only one that
  // comes by its owner's word.
  bool lateTwin{true};
  // One handed to us before we showed it, refused, is not spawned by the
  // announcement still in our queue; off: it stands there until the checks.
  bool refusedStays{true};
  // Each game names an entry's people under member ids of its own share;
  // off: two games may give two people one id.
  bool ownShare{true};
  // A body lying here counts for its death; off: the ledger keeps one of
  // the living out for it.
  bool corpseCounts{true};
  // A parked car of ours that streams in where another game's copy stands
  // becomes its body; off: both stand there.
  bool lateCar{true};
  // The stand-in of one of ours that just streamed in is asked for once ours
  // may go, and ours goes as it is there; off: both stand there for a
  // second, then while ours fades.
  bool swaps{true};
  // A car of ours that was moved is announced again under the spot it was
  // parked at (a partner's game that loaded a save has its own there); off:
  // under the place it stands.
  bool keepsSpot{true};
  // Near another player's V its world decides who stands there, and the
  // story's people are never shared in its region; off: a guest shares
  // whoever the host's game does not show.
  bool theirWorld{true};
  // Two games that each run their own area share each its own copy of one
  // spot's car: one gives way (traffic::YieldsSpot); off: both stay shared,
  // and once one is moved both are seen.
  bool yieldsSpot{true};
  // A car handed to a game that runs its own of that spot takes that one's
  // body, and that one leaves the share; off: it runs both.
  bool takenJoins{true};
  // A car shown takes back the body of it a session left there (e1e07790e);
  // off: another body is spawned beside it.
  bool takesBackLeft{true};
  // Our own copy, moved as one shared car's body, is known by the spot it was
  // parked at for the next one of it; off: by where it stands.
  bool movedKnown{true};
};

// What a game's V, or its game, does at a moment of the run.
struct BlockStep {
  enum class What : std::uint8_t {
    Walk,      // go to `to`
    Jump,      // a fast travel to `to`: its world streamed anew
    Leave,     // a goodbye; its world stays as it stands
    Vanish,    // killed: a new process, its world from the save
    Join,      // in again (after Leave or Vanish)
    Load,      // a save loaded inside the session
    Kill,      // kill the nearest shared person
    KillGiven, // the next one we are asked to hand over dies as we are asked
    KillTaken, // the next one handed to us dies as we take it
    Push,      // kick the block's crate
    Shove,     // move the nearest parked car our game runs by 6 m
  };
  double at{}; // seconds from the run's start
  std::size_t game{};
  What what{};
  proto::Vec3 to{};
};

struct BlockOptions {
  std::size_t games{2}; // the host and one to three guests
  std::uint64_t seed{1};
  double seconds{30.};
  BlockRules rules;
  // How long a wrong screen may last (0: kBlockGrace). With three games and
  // more, who names whom is settled between each two of them in turn.
  double grace{};
  // The plan (empty: by seed). `starts`: where each V stands first.
  std::vector<BlockStep> plan;
  std::vector<proto::Vec3> starts;
  // Every guest's network, each way (none: loopback as it is).
  std::optional<net::LinkShape> link;
  // The games' worlds differ, as two saves do: a camp the host has cleared
  // stands in the guests' (1), one of the story's people stands in the first
  // guest's alone (2); 0: every world has everyone.
  int differ{};
  // The targeting query leaves people out for a moment (by seed).
  bool drops{true};
  std::function<void(const std::string &)> log; // lines prefixed "game N: "
};

struct BlockResult {
  bool joined{}; // every guest was in the session at some point
  std::uint32_t violations{};
  // "block: ..." (a body twice, missing, on one screen only) and "referee:".
  std::vector<std::string> findings;
  std::map<std::string, std::uint32_t> counts; // what happened (hand-overs, twins...)
  // Seconds, over every screen and person: one twice, one missing (all of
  // it, the first moments too), a parked car twice or missing.
  double doubled{}, missing{}, cars{};
  double longestDoubled{}, longestMissing{}; // the longest of each, at once
  // The same before a V's eyes alone (within 30 m, in its sight).
  double doubledSeen{}, missingSeen{}, longestDoubledSeen{}, longestMissingSeen{};
  // Each of those of kBlockSeen and more: its seconds, and "game N, 12.3 s:
  // twice 104, 2 bodies of one person (...)".
  std::vector<std::pair<double, std::string>> seen;
  double longestInSight{}; // the longest wait of a twin before its V's eyes (s)
  bool Clean() const { return joined && violations == 0 && findings.empty(); }
  bool Found(std::string_view text) const {
    for (const auto &finding : findings)
      if (finding.find(text) != std::string::npos)
        return true;
    return false;
  }
};

// The plan a seed gives (printed with a failed seed).
std::vector<BlockStep> BlockPlan(const BlockOptions &options);
std::string Describe(const BlockStep &step);

// Every block stepped in one thread, side by side, in real time: a run takes
// its longest block's seconds, however many there are.
std::vector<BlockResult> RunBlocks(std::span<const BlockOptions> options);
inline BlockResult RunBlock(const BlockOptions &options) {
  return RunBlocks(std::span{&options, 1}).front();
}
} // namespace tandem::sim
