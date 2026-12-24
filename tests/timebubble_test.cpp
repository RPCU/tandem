#include "tandem/timebubble.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cstdint>
#include <limits>
#include <vector>

using tandem::sync::TimeBubbles;
using Change = TimeBubbles::Change;
using Owner = TimeBubbles::Owner;
using Npc = TimeBubbles::Npc;

namespace {
bool Has(const std::vector<Change> &changes, Change change) {
  return std::ranges::find(changes, change) != changes.end();
}
} // namespace

TEST_CASE("a Sandevistan slows the NPCs around its V, and only them") {
  TimeBubbles bubbles;
  const std::vector<Owner> v{{.player = 2, .scale = 0.25f, .position = {0, 0, 0}}};
  std::vector<Npc> npcs{{1, {30, 0, 0}}, {2, {0, 147, 9}}, {3, {240, 0, 0}}};
  const auto start = bubbles.Update(v, npcs);
  CHECK(start.size() == 2);
  CHECK(Has(start, {1, 0.25f}));
  CHECK(Has(start, {2, 0.25f}));
  CHECK(bubbles.FactorOf(3) == 1.f); // out of reach: normal speed
  CHECK(bubbles.MembersOf(2) == 2);

  // Nothing moved: nothing to change.
  CHECK(bubbles.Update(v, npcs).empty());

  // Sticky: an NPC that runs out stays slowed; one that comes in joins.
  npcs[0].position = {600, 0, 0};
  npcs[2].position = {90, 0, 0};
  const auto moved = bubbles.Update(v, npcs);
  CHECK(moved == std::vector<Change>{{3, 0.25f}});
  CHECK(bubbles.FactorOf(1) == 0.25f);

  // The ability ends: every NPC goes back together.
  const auto end = bubbles.Update({}, npcs);
  CHECK(end.size() == 3);
  for (const auto npc : {1u, 2u, 3u})
    CHECK(Has(end, {npc, 1.f}));
  CHECK(bubbles.Bubbles() == 0);
}

TEST_CASE("two Vs in a Sandevistan: the strongest wins, never the product") {
  TimeBubbles bubbles;
  // Player 1 (a 0.5 implant) at 0, player 2 (0.2) 180 m away: NPC 2 is in both.
  std::vector<Owner> both{{.player = 1, .scale = 0.5f, .position = {0, 0, 0}},
                          {.player = 2, .scale = 0.2f, .position = {180, 0, 0}}};
  const std::vector<Npc> npcs{{1, {-30, 0, 0}}, {2, {90, 0, 0}}, {3, {300, 0, 0}}};
  bubbles.Update(both, npcs);
  CHECK(bubbles.FactorOf(1) == 0.5f);
  CHECK(bubbles.FactorOf(2) == doctest::Approx(0.2f)); // min, not 0.5 * 0.2
  CHECK(bubbles.FactorOf(3) == doctest::Approx(0.2f));

  // Player 2's ends first: what only it held goes back, what both held
  // takes player 1's.
  const std::vector<Owner> first{both[0]};
  const auto changes = bubbles.Update(first, npcs);
  CHECK(changes.size() == 2);
  CHECK(Has(changes, {2, 0.5f}));
  CHECK(Has(changes, {3, 1.f}));
  CHECK(bubbles.FactorOf(1) == 0.5f);

  // Then player 1's: all at normal speed.
  const auto last = bubbles.Update({}, npcs);
  CHECK(last.size() == 2);
  CHECK(Has(last, {1, 1.f}));
  CHECK(Has(last, {2, 1.f}));
}

TEST_CASE("a stronger bubble starting later takes over, and gives back on its end") {
  TimeBubbles bubbles;
  const std::vector<Npc> npcs{{7, {15, 15, 0}}};
  const Owner kerenzikov{.player = 1, .scale = 0.6f, .position = {0, 0, 0}};
  const Owner sandevistan{.player = 3, .scale = 0.1f, .position = {30, 0, 0}};
  bubbles.Update(std::vector{kerenzikov}, npcs);
  CHECK(bubbles.Update(std::vector{kerenzikov, sandevistan}, npcs) ==
        std::vector<Change>{{7, 0.1f}});
  CHECK(bubbles.Update(std::vector{kerenzikov}, npcs) == std::vector<Change>{{7, 0.6f}});
}

TEST_CASE("NPCs that go, scales that slow nothing, and the end of a session") {
  TimeBubbles bubbles;
  const std::vector<Owner> v{{.player = 2, .scale = 0.3f, .position = {0, 0, 0}}};
  bubbles.Update(v, std::vector<Npc>{{1, {3, 0, 0}}, {2, {6, 0, 0}}});
  // NPC 1 is no longer listed (dead, gone): released.
  CHECK(bubbles.Update(v, std::vector<Npc>{{2, {6, 0, 0}}}) == std::vector<Change>{{1, 1.f}});
  CHECK(bubbles.MembersOf(2) == 1);

  // A scale of 1 (scanning, no bubble ability) makes no bubble.
  TimeBubbles none;
  CHECK(
      none.Update(std::vector<Owner>{{.player = 4, .scale = 1.f}}, std::vector<Npc>{{1, {0, 0, 0}}})
          .empty());
  CHECK(none.Bubbles() == 0);

  // The session ends: everything slowed is given back.
  CHECK(bubbles.Clear() == std::vector<Change>{{2, 1.f}});
  CHECK(bubbles.FactorOf(2) == 1.f);
}

TEST_CASE("a bubble slows the other Vs in it by the ratio of their own ability") {
  const std::vector<Owner> owners{{.player = 1, .scale = 0.25f, .position = {0, 0, 0}},
                                  {.player = 2, .scale = 0.5f, .position = {60, 0, 0}},
                                  {.player = 3, .scale = 0.1f, .position = {1500, 0, 0}}};
  struct Case {
    tandem::proto::PlayerId player;
    float own;
    tandem::proto::Vec3 at;
    float slowed;
  };
  const Case cases[] = {
      {4, 1.f, {30, 0, 0}, 0.25f},   // no ability, in 1's and 2's: the strongest
      {4, 1.f, {195, 0, 0}, 0.5f},   // only in 2's
      {4, 1.f, {600, 0, 0}, 1.f},    // in nobody's
      {4, 1.f, {1440, 0, 0}, 0.1f},  // in 3's
      {1, 0.25f, {0, 0, 0}, 1.f},    // an owner is never slowed by its own, nor by a weaker one
      {2, 0.5f, {60, 0, 0}, 0.5f},   // a weaker ability: slowed by the ratio 0.25 / 0.5
      {4, 0.25f, {30, 0, 0}, 1.f},   // the same strength: an equal footing
      {4, 0.1f, {30, 0, 0}, 1.f},    // a stronger one: not slowed, never sped up
      {4, 0.5f, {1440, 0, 0}, 0.2f}, // 0.1 / 0.5
      {4, -7.f, {30, 0, 0}, 1.f},    // nonsense in: clamped (0.25 / 0.05 is above 1)
  };
  for (const auto &c : cases)
    CHECK(TimeBubbles::PlayerFactor(c.player, c.own, c.at, owners) == doctest::Approx(c.slowed));
  // Three bubbles on one spot: the strongest.
  const std::vector<Owner> three{
      {.player = 1, .scale = 0.6f}, {.player = 2, .scale = 0.3f}, {.player = 3, .scale = 0.4f}};
  CHECK(TimeBubbles::PlayerFactor(4, 1.f, {3, 3, 0}, three) == doctest::Approx(0.3f));
  CHECK(TimeBubbles::PlayerFactor(2, 0.3f, {3, 3, 0}, three) == doctest::Approx(1.f));
  CHECK(TimeBubbles::PlayerFactor(1, 0.6f, {3, 3, 0}, three) == doctest::Approx(0.5f));
  CHECK(TimeBubbles::PlayerFactor(4, 1.f, {3, 3, 0}, {}) == 1.f);
}

TEST_CASE("the scanner's bubble: cancelled by the other V's slow time, by its strength") {
  using namespace tandem::proto;
  // Only the abilities that make a bubble count, the scanner among them.
  CHECK(TimeBubbles::BubbleScale(kTimeScanning, 0.2f) == doctest::Approx(0.2f));
  CHECK(TimeBubbles::BubbleScale(kTimeScanning | kTimeSandevistan, 0.1f) == doctest::Approx(0.1f));
  CHECK(TimeBubbles::BubbleScale(kTimeScanning, 1.f) == 1.f); // held at normal speed: none
  CHECK(TimeBubbles::BubbleScale(0, 0.2f) == 1.f);
  CHECK(TimeBubbles::BubbleScale(0x10, 0.2f) == 1.f);
  CHECK(TimeBubbles::BubbleScale(kTimeScanning, 0.f) == doctest::Approx(0.02f));
  // The scanner's own speed (2.51) reaches the others as it is.
  CHECK(TimeBubbles::BubbleScale(kTimeScanning, 0.03f) == doctest::Approx(0.03f));

  // A (player 1) scans at 0.2; B (player 2) stands 10 m away with
  // B's ability. Each game passes its own V's BubbleScale as `own`.
  const Vec3 atA{0, 0, 0}, atB{10, 0, 0};
  const auto scanA = TimeBubbles::BubbleScale(kTimeScanning, 0.2f);
  struct Case {
    std::uint8_t abilities;
    float scale;
    float slowsB; // B's factor in A's bubble
    float slowsA; // A's factor in B's
  };
  const Case cases[] = {
      {0, 1.f, 0.2f, 1.f},                 // B with nothing: as slow as the NPCs
      {kTimeSandevistan, 0.1f, 1.f, 0.5f}, // a stronger Sandevistan: B free, A at 0.1 / 0.2
      {kTimeSandevistan, 0.5f, 0.4f, 1.f}, // a weaker one: B at 0.2 / 0.5, A free
      {kTimeScanning, 0.2f, 1.f, 1.f},     // both scan: neither slows the other
      {kTimeKerenzikov, 0.4f, 0.5f, 1.f},  // 0.2 / 0.4
  };
  for (const auto &c : cases) {
    const auto ownB = TimeBubbles::BubbleScale(c.abilities, c.scale);
    std::vector<Owner> owners{{.player = 1, .scale = scanA, .position = atA}};
    if (ownB < 1.f)
      owners.push_back({.player = 2, .scale = ownB, .position = atB});
    CAPTURE(c.abilities);
    CAPTURE(c.scale);
    CHECK(TimeBubbles::PlayerFactor(2, ownB, atB, owners) == doctest::Approx(c.slowsB));
    CHECK(TimeBubbles::PlayerFactor(1, scanA, atA, owners) == doctest::Approx(c.slowsA));
    // The NPCs between them: the stronger of the two, never the product.
    TimeBubbles bubbles;
    const std::vector<Npc> npc{{7, {5, 0, 0}}};
    bubbles.Update(owners, npc);
    CHECK(bubbles.FactorOf(7) == doctest::Approx(std::min(scanA, ownB)));
  }
}

TEST_CASE("an implant's factor that changes mid-effect reaches its NPCs") {
  TimeBubbles bubbles;
  const std::vector<Npc> npcs{{1, {9, 0, 0}}};
  bubbles.Update(std::vector<Owner>{{.player = 2, .scale = 0.5f}}, npcs);
  CHECK(bubbles.Update(std::vector<Owner>{{.player = 2, .scale = 0.25f}}, npcs) ==
        std::vector<Change>{{1, 0.25f}});
  CHECK(bubbles.Update(std::vector<Owner>{{.player = 2, .scale = 0.4f}}, npcs) ==
        std::vector<Change>{{1, 0.4f}});
}

TEST_CASE("a V at a bubble's edge does not flicker: a margin on the way out") {
  const std::vector<Owner> owner{{.player = 1, .scale = 0.25f, .position = {0, 0, 0}}};
  const float edge = TimeBubbles::kRadius, margin = TimeBubbles::kMargin;
  // Coming in: slowed from the edge on.
  CHECK(TimeBubbles::PlayerFactor(2, 1.f, {edge + 1.f, 0, 0}, owner, false) == 1.f);
  CHECK(TimeBubbles::PlayerFactor(2, 1.f, {edge - 1.f, 0, 0}, owner, false) == 0.25f);
  // Going out: still slowed within the margin, free past it.
  CHECK(TimeBubbles::PlayerFactor(2, 1.f, {edge + 1.f, 0, 0}, owner, true) == 0.25f);
  CHECK(TimeBubbles::PlayerFactor(2, 1.f, {edge + margin + 1.f, 0, 0}, owner, true) == 1.f);
}

TEST_CASE("a shot that arrives late catches up with the host's timeline") {
  // 100 ms late: 0.25 s at 1.4x covers 0.35 s of flight, the 0.25 s
  // window plus the 0.1 s lag.
  const auto late = TimeBubbles::ShotCatchUp(1'000'000, 1'100'000);
  CHECK(late.boost == doctest::Approx(1.4f));
  CHECK(late.seconds == doctest::Approx(0.25f));
  CHECK(late.boost * late.seconds == doctest::Approx(late.seconds + 0.1f));
  // On time, from the future (clock jitter), or stale: no boost.
  CHECK(TimeBubbles::ShotCatchUp(1'000'000, 1'002'000) == TimeBubbles::CatchUp{});
  CHECK(TimeBubbles::ShotCatchUp(2'000'000, 1'000'000) == TimeBubbles::CatchUp{});
  CHECK(TimeBubbles::ShotCatchUp(1'000'000, 2'500'000) == TimeBubbles::CatchUp{});
}

TEST_CASE("a slow motion no known reason explains (another mod's) is shared as a bubble") {
  // A mod slowed the world to 0.3, nothing of ours is on: a bubble at 0.3,
  // shared like a slow-motion perk's (kTimeSlowMo).
  const auto mod = TimeBubbles::UnexplainedSlow(0.3f, 1.f, false);
  CHECK(mod == doctest::Approx(0.3f));
  CHECK(TimeBubbles::BubbleScale(tandem::proto::kTimeSlowMo, mod) == doctest::Approx(0.3f));
  // On top of the scanner's 0.5: the mod's is the slower, so it is the bubble.
  CHECK(TimeBubbles::UnexplainedSlow(0.2f, 0.5f, false) == doctest::Approx(0.2f));
  // A known reason explains it: the Sandevistan's own bubble already says it.
  CHECK(TimeBubbles::UnexplainedSlow(0.1f, 0.1f, false) == 1.f);
  CHECK(TimeBubbles::UnexplainedSlow(0.105f, 0.1f, false) == 1.f);
  // The documented exceptions stay local: melee hit stop, deflect, menus,
  // a ride's skip, our V slowed by another V's bubble.
  CHECK(TimeBubbles::UnexplainedSlow(0.05f, 1.f, true) == 1.f);
  // A ride's skip speeds the world up: never a bubble; nor normal speed.
  CHECK(TimeBubbles::UnexplainedSlow(10.f, 1.f, false) == 1.f);
  CHECK(TimeBubbles::UnexplainedSlow(1.f, 1.f, false) == 1.f);
  CHECK(TimeBubbles::UnexplainedSlow(0.f, 1.f, false) == 1.f);
  // A world nearly stopped is a bubble at the slowest a bubble goes.
  CHECK(TimeBubbles::UnexplainedSlow(0.01f, 1.f, false) == doctest::Approx(0.02f));
}

TEST_CASE("the partner's cue names whose bubble slows its V, and nobody when none does") {
  using tandem::proto::kNoPlayer;
  const std::vector<Owner> owners{{.player = 1, .scale = 0.25f, .position = {0, 0, 0}},
                                  {.player = 2, .scale = 0.5f, .position = {60, 0, 0}},
                                  {.player = 3, .scale = 0.25f, .position = {100, 0, 0}}};
  // The strongest around it; of two as strong, the nearer.
  CHECK(TimeBubbles::SlowedBy(4, 1.f, {30, 0, 0}, owners) == 1);
  CHECK(TimeBubbles::SlowedBy(4, 1.f, {90, 0, 0}, owners) == 3);
  CHECK(TimeBubbles::SlowedBy(4, 1.f, {200, 0, 0}, owners) == 3); // 1 is out of reach
  CHECK(TimeBubbles::SlowedBy(4, 1.f, {600, 0, 0}, owners) == kNoPlayer);
  // Its own ability matches the bubble: not slowed, so no cue and no name.
  CHECK(TimeBubbles::SlowedBy(4, 0.25f, {30, 0, 0}, owners) == kNoPlayer);
  CHECK(TimeBubbles::SlowedBy(1, 0.25f, {0, 0, 0}, owners) == kNoPlayer);
  // A weaker one is still slowed, by the ratio: the cue plays, naming the
  // nearer of the two strongest (3 is 40 m away, 1 is 60 m).
  CHECK(TimeBubbles::SlowedBy(2, 0.5f, {60, 0, 0}, owners) == 3);
  // The margin on the way out, as PlayerFactor's.
  const std::vector<Owner> one{{.player = 1, .scale = 0.2f, .position = {0, 0, 0}}};
  CHECK(TimeBubbles::SlowedBy(2, 1.f, {160, 0, 0}, one) == kNoPlayer);
  CHECK(TimeBubbles::SlowedBy(2, 1.f, {160, 0, 0}, one, true) == 1);
}

TEST_CASE(
    "a mod's slow motion stays shared while the game hides its HUD; the game's own does not") {
  // Shared at 0.3 before the HUD went: still 0.3, shared on.
  CHECK(TimeBubbles::CoveredSlow(0.3f, 0.3f) == doctest::Approx(0.3f));
  CHECK(TimeBubbles::CoveredSlow(0.31f, 0.3f) == doctest::Approx(0.31f));
  // The game's 0.05 as a loading screen ends, nothing shared before: local.
  CHECK(TimeBubbles::CoveredSlow(0.05f, 1.f) == 1.f);
  // A mod's 0.3 shared, then the game's 0.05 under the hidden HUD: local.
  CHECK(TimeBubbles::CoveredSlow(0.05f, 0.3f) == 1.f);
  // Nothing unexplained now: nothing shared.
  CHECK(TimeBubbles::CoveredSlow(1.f, 0.3f) == 1.f);
}

namespace {
using Slowing = TimeBubbles::Slowing;
using Us = TimeBubbles::Us;
// Player 1 scans at the origin.
const std::vector<Owner> kScan{{.player = 1, .scale = 0.03f, .position = {0, 0, 0}, .scan = true}};
} // namespace

TEST_CASE("who scans slows everybody in the bubble alike: the partner's whole world") {
  // Beside it on foot, in its car, at the wheel of the car it rides in, or in
  // a car of its own within reach: that game's world at the scanner's speed.
  for (const bool mounted : {false, true}) {
    CHECK(TimeBubbles::SlowFor({.player = 2, .position = {2, 0, 0}, .mounted = mounted}, kScan) ==
          Slowing{.world = 0.03f, .by = 1});
    CHECK(TimeBubbles::SlowFor({.player = 2, .position = {149, 0, 0}, .mounted = mounted}, kScan)
              .world == 0.03f);
    // Out of reach, and out again 15 m past the edge.
    CHECK(TimeBubbles::SlowFor({.player = 2, .position = {151, 0, 0}, .mounted = mounted}, kScan) ==
          Slowing{});
    CHECK(TimeBubbles::SlowFor(
              {.player = 2, .position = {160, 0, 0}, .inside = true, .mounted = mounted}, kScan)
              .world == 0.03f);
    CHECK(TimeBubbles::SlowFor(
              {.player = 2, .position = {166, 0, 0}, .inside = true, .mounted = mounted}, kScan) ==
          Slowing{});
  }
  // The scanner itself: its own game slows it.
  CHECK(TimeBubbles::SlowFor({.player = 1, .own = 0.03f}, kScan) == Slowing{});
  // Dead, in a remote view, in a scene, in another world: never.
  CHECK(TimeBubbles::SlowFor({.player = 2, .apart = true}, kScan) == Slowing{});
}

TEST_CASE("an ability of our own in another's bubble: never both slow times on our world") {
  // Two who scan at once: on an equal footing, each by its own game.
  std::vector<Owner> both = kScan;
  both.push_back({.player = 2, .scale = 0.03f, .position = {5, 0, 0}, .scan = true});
  CHECK(TimeBubbles::SlowFor({.player = 1, .own = 0.03f}, both) == Slowing{});
  CHECK(TimeBubbles::SlowFor({.player = 2, .own = 0.03f, .position = {5, 0, 0}}, both) ==
        Slowing{});
  // The first lets go: the other's bubble holds it now.
  CHECK(TimeBubbles::SlowFor({.player = 1}, {&both[1], 1}) == Slowing{.world = 0.03f, .by = 2});
  // A Sandevistan started in the bubble: our world has its own slow time
  // (0.3); our V alone is slowed by what is left.
  const auto sandevistan = TimeBubbles::SlowFor({.player = 2, .own = 0.3f}, kScan);
  CHECK(sandevistan.world == 1.f);
  CHECK(sandevistan.self == doctest::Approx(0.1f));
  CHECK(sandevistan.by == 1);
  // In a vehicle its car would go on without it: nothing.
  CHECK(TimeBubbles::SlowFor({.player = 2, .own = 0.3f, .mounted = true}, kScan) == Slowing{});
}

TEST_CASE("a host whose world never slows (time_host = bubble): its V alone, not in a car") {
  CHECK(TimeBubbles::SlowFor({.player = 2, .worldKept = true}, kScan) ==
        Slowing{.self = 0.03f, .by = 1});
  CHECK(TimeBubbles::SlowFor({.player = 2, .mounted = true, .worldKept = true}, kScan) ==
        Slowing{});
}

namespace {
using tandem::sync::BubbleWatch;
using Heard = BubbleWatch::Heard;
using Players = std::vector<tandem::proto::PlayerId>;
// Asks 20 times a second for `seconds`, player 1's newest state standing:
// how long its bubble held.
float HeldFor(BubbleWatch &watch, float seconds, Heard heard) {
  float held = 0.f;
  for (float t = 0.f; t < seconds; t += 0.05f)
    if (!watch.Live(0.05f, {&heard, 1}).empty())
      held += 0.05f;
  return held;
}
} // namespace

TEST_CASE("a scanner's game gone quiet slows nobody after a second") {
  // Crashed, hung, its link lost, or loading a save: its last word was "I
  // scan", and no state of its V comes any more.
  BubbleWatch watch;
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 1000}}) == Players{1});
  const float held = HeldFor(watch, 10.f, {1, 1000});
  CHECK(held > 0.9f);
  CHECK(held < 1.1f);
  CHECK(watch.TakeQuiet() == Players{1}); // said once
  CHECK(watch.TakeQuiet().empty());
  // Another V's bubble is none of its business.
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 1000}, {3, 7}}) == Players{3});
  // Heard again, still scanning (its game hung a while): it holds again;
  // quiet again, said again.
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 2000, false, 1}}) == Players{1});
  HeldFor(watch, 2.f, {1, 2000, false, 1});
  CHECK(watch.TakeQuiet() == Players{1});
}

TEST_CASE("a scanner standing still 5 states a second, a lost one or two: its bubble holds") {
  BubbleWatch watch;
  for (int tick = 0; tick < 1200; ++tick) {
    // A new state each 0.6 s: two in three lost.
    const Heard heard{1, 1000 + static_cast<std::uint64_t>(tick / 12), false,
                      static_cast<std::uint8_t>(tick / 40)};
    CHECK(watch.Live(0.05f, {&heard, 1}) == Players{1});
  }
  CHECK(watch.TakeQuiet().empty());
}

TEST_CASE("a pause menu and a hitch of ours end no bubble; a V dead or away has none") {
  BubbleWatch watch;
  const Heard heard{1, 1000};
  CHECK(watch.Live(0.05f, {&heard, 1}) == Players{1});
  // Five minutes in the pause menu: no tick, then one long step.
  CHECK(watch.Live(300.f, {&heard, 1}) == Players{1});
  // Broken steps count nothing.
  CHECK(watch.Live(-5.f, {&heard, 1}) == Players{1});
  CHECK(watch.Live(std::numeric_limits<float>::quiet_NaN(), {&heard, 1}) == Players{1});
  // Dead, or in a braindance, its game still heard: none, and nothing to say.
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 1001, true}}).empty());
  CHECK(watch.TakeQuiet().empty());
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 1002}}) == Players{1});
  // Its ability over, or it left: forgotten; its next begins afresh.
  CHECK(watch.Live(0.05f, {}).empty());
  CHECK(watch.Live(0.05f, std::vector<Heard>{{1, 1002}}) == Players{1});
}

TEST_CASE("a scan goes on as long as its game says so, and 5 s more at most") {
  // Four minutes of scanning, its sign of life every 2 s: held all along.
  BubbleWatch watch;
  std::uint64_t at = 1000;
  std::uint8_t beat = 250; // (it goes round)
  for (int tick = 0; tick < 4800; ++tick) {
    if (tick % 40 == 0)
      ++beat;
    const Heard heard{1, ++at, false, beat};
    CHECK(watch.Live(0.05f, {&heard, 1}) == Players{1});
  }
  CHECK(watch.TakeUnsaid().empty());
  // Its end never told, its V heard all along: 5 s, and we are free.
  ++beat; // the last one
  float held = 0.f;
  for (float t = 0.f; t < 20.f; t += 0.05f) {
    const Heard heard{1, ++at, false, beat};
    if (!watch.Live(0.05f, {&heard, 1}).empty())
      held += 0.05f;
  }
  CHECK(held > 4.9f);
  CHECK(held < 5.1f);
  CHECK(watch.TakeUnsaid() == Players{1});
  CHECK(watch.TakeUnsaid().empty());
  CHECK(watch.TakeQuiet().empty());
  // Said again after all (its game hung in between): it holds again.
  const Heard again{1, ++at, false, ++beat};
  CHECK(watch.Live(0.05f, {&again, 1}) == Players{1});
}

TEST_CASE("one sign of life late or two: the scan holds") {
  BubbleWatch watch;
  std::uint64_t at = 1000;
  for (int tick = 0; tick < 1200; ++tick) {
    // One each 4 s, not 2.
    const Heard heard{1, ++at, false, static_cast<std::uint8_t>(tick / 80)};
    CHECK(watch.Live(0.05f, {&heard, 1}) == Players{1});
  }
}
