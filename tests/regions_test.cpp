// Per-player regions, the rules alone (docs/architecture/regions.md): links
// with hysteresis, rank, who takes an NPC over and who inherits it.

#include "tandem/regions.hpp"
#include "tandem/traffic.hpp"

#include <doctest/doctest.h>

#include <set>

using namespace tandem;
using namespace tandem::regions;

namespace {
Place At(float x, float y = 0.f) { return {.position = {x, y, 0.f}, .known = true}; }
} // namespace

TEST_CASE("npc ids name the game that announced them; the host's are as they always were") {
  CHECK(MakeNpcId(1, 7) == 7u);
  CHECK(Announcer(7) == 1u);
  CHECK(MakeNpcId(3, 7) == 0x02000007u);
  CHECK(Announcer(MakeNpcId(3, 7)) == 3u);
  CHECK(Announcer(MakeNpcId(4, 0xFFFFFF)) == 4u);
  // Our next id's counter: on from the last, never 0, within its 24 bits.
  CHECK(NextNpcCounter(0) == 1u);
  CHECK(NextNpcCounter(41) == 42u);
  CHECK(NextNpcCounter(0xFFFFFE) == 0xFFFFFFu);
  CHECK(NextNpcCounter(0xFFFFFF) == 1u);
  CHECK(Announcer(MakeNpcId(3, NextNpcCounter(0xFFFFFF))) == 3u);
  CHECK(MakeNpcId(1, NextNpcCounter(0)) != 0u);
  // A game back under its player id after a crash starts past every id its
  // old run gave (the host's high-water marks, its Welcome's floors).
  CHECK(SeedCounter(0, 0) == 0u);
  CHECK(SeedCounter(0, 7'000) == 7'000u);
  // A counter ahead of the floor stays (the same run: a link dropped and back).
  CHECK(SeedCounter(9'000, 7'000) == 9'000u);
  CHECK(SeedCounter(3, 7'000) == 7'000u);
  // Within the 24 bits; at the top, the next id wraps to 1.
  CHECK(SeedCounter(0, 0x1000005u) == 5u);
  CHECK(NextNpcCounter(SeedCounter(0, 0xFFFFFFu)) == 1u);
  // However long the session: an old run that gave an id every 100 ms for six
  // hours (past 2^24 ms, where a seed from the host's clock wrapped back onto
  // its ids), its NPCs and cars still held by heirs.
  IdFloors floors;
  std::set<std::uint32_t> given;
  std::uint32_t last = 0;
  for (std::uint64_t ms = 0; ms < 6ull * 3600 * 1000; ms += 100) {
    last = NextNpcCounter(last);
    given.insert(last);
    floors.NoteNpc(MakeNpcId(2, last));
    floors.NoteTraffic(proto::MakeTrafficId(2, last));
  }
  CHECK(floors.npc == last);
  CHECK(floors.traffic == last);
  // Its new run (counters from 0) gives ids none of which the old run gave.
  auto npc = SeedCounter(0, floors.npc);
  auto car = SeedCounter(0, floors.traffic);
  for (int i = 0; i < 1000; ++i) {
    npc = NextNpcCounter(npc);
    car = traffic::NextCounter(car);
    CHECK_FALSE(given.contains(npc));
    CHECK_FALSE(given.contains(car));
  }
  // A high-water mark is never lowered (an id gone stays counted).
  floors.NoteNpc(MakeNpcId(2, 5));
  CHECK(floors.npc == last);
  CHECK(MakeNpcId(2, 1) != MakeNpcId(3, 1));
}

TEST_CASE("a new epoch takes a game's NPCs out of its world, but a join or a frozen game's") {
  CHECK(regions::NpcsLeftOnEpoch(proto::kEpochLoading));
  CHECK(regions::NpcsLeftOnEpoch(proto::kEpochFastTravel));
  // The clock jumped: the crowd is new.
  CHECK(regions::NpcsLeftOnEpoch(proto::kEpochTimeSkip));
  CHECK_FALSE(regions::NpcsLeftOnEpoch(proto::kEpochJoin));
  // Out of photo mode: nothing was rebuilt, its NPCs stay its own.
  CHECK_FALSE(regions::NpcsLeftOnEpoch(proto::kEpochFrozen));
  CHECK_FALSE(regions::NpcsLeftOnEpoch(proto::kEpochMoved));
}

TEST_CASE("the host ranks first, then the lowest player id") {
  CHECK(Outranks(1, 2));
  CHECK_FALSE(Outranks(2, 1));
  CHECK(Outranks(2, 3));
  CHECK_FALSE(Outranks(3, 2));
  CHECK_FALSE(Outranks(2, 2));
  // Whoever hosts ranks first, whatever its id.
  CHECK(Outranks(5, 2, 5));
}

TEST_CASE("players are linked until they are known to be apart, with hysteresis") {
  Links links;
  Places places{{1, {}}, {2, {}}};
  // Nobody placed yet: together.
  CHECK_FALSE(links.Update(places));
  CHECK(links.Linked(1, 2));
  CHECK_FALSE(links.Linked(1, 1));

  places[1] = At(0);
  CHECK_FALSE(links.Update(places)); // one unknown: still together
  places[2] = At(1000);
  CHECK(links.Update(places));
  CHECK_FALSE(links.Linked(1, 2));
  CHECK_FALSE(links.Linked(2, 1));

  // Coming closer: linked only inside kLinkIn...
  places[2] = At(kLinkIn + 10);
  CHECK_FALSE(links.Update(places));
  CHECK_FALSE(links.Linked(1, 2));
  places[2] = At(kLinkIn - 1);
  CHECK(links.Update(places));
  CHECK(links.Linked(1, 2));
  // ...and apart again only beyond kLinkOut.
  places[2] = At(kLinkOut - 1);
  CHECK_FALSE(links.Update(places));
  CHECK(links.Linked(1, 2));
  places[2] = At(kLinkOut + 1);
  CHECK(links.Update(places));
  CHECK_FALSE(links.Linked(1, 2));

  // A player that is no longer placed (it left, a new one took the id).
  places[2] = {};
  CHECK(links.Update(places));
  CHECK(links.Linked(1, 2));
}

TEST_CASE("a remote view links its player where it looks from, with the same hysteresis") {
  Links links;
  Places places{{1, At(0)}, {2, At(kLinkOut + 100)}};
  CHECK(links.Update(places));
  CHECK_FALSE(links.Linked(1, 2));
  // Player 1 looks through a camera beside player 2: linked as if there.
  Views views{{1, {kLinkOut + 60, 0, 0}}};
  CHECK(Apart(1, places[1], 2, places[2], views) == doctest::Approx(40.f));
  CHECK(Apart(2, places[2], 1, places[1], views) == doctest::Approx(40.f));
  CHECK(links.Update(places, views));
  CHECK(links.Linked(1, 2));
  // Two views: the nearest of the four places.
  views[2] = {kLinkOut + 55, 0, 0};
  CHECK(Apart(1, places[1], 2, places[2], views) == doctest::Approx(5.f));
  // Out of the camera, still near enough: kLinkOut is the edge as for a V.
  views.erase(2);
  views[1] = {kLinkOut + 100 - (kLinkOut - 1), 0, 0};
  CHECK_FALSE(links.Update(places, views));
  CHECK(links.Linked(1, 2));
  views.clear();
  CHECK(links.Update(places, views));
  CHECK_FALSE(links.Linked(1, 2));
}

TEST_CASE("a joiner is linked with nobody until its first place, then only when near") {
  Links links;
  Places places{{1, At(0)}, {2, At(50)}};
  links.Update(places);
  REQUIRE(links.Linked(1, 2));

  // 3 joins: apart from everyone before any pass, and through passes while
  // it is not placed; the host names it alone.
  links.Wait(3);
  places[3] = {};
  CHECK_FALSE(links.Linked(1, 3));
  CHECK_FALSE(links.Linked(3, 2));
  CHECK_FALSE(links.Update(places));
  CHECK_FALSE(links.Linked(1, 3));
  CHECK(links.Pairs({1, 2, 3}) == std::vector<proto::PlayerId>{1, 1, 1, 2, 2, 2, 3, 3});
  // Its first place, 400 m away: apart still, nothing changed.
  places[3] = At(400);
  CHECK_FALSE(links.Update(places));
  CHECK_FALSE(links.Waiting(3));
  CHECK_FALSE(links.Linked(1, 3));
  // Between kLinkIn and kLinkOut it stays apart; inside kLinkIn, linked.
  places[3] = At(-(kLinkIn + 10));
  CHECK_FALSE(links.Update(places));
  CHECK_FALSE(links.Linked(1, 3));
  places[3] = At(20);
  CHECK(links.Update(places));
  CHECK(links.Linked(1, 3));
  CHECK(links.Linked(2, 3));

  // Placed before the first pass: near, linked at once; between the two
  // distances, not (no link is guessed).
  links.Wait(4);
  places[4] = At(10);
  links.Wait(5);
  places[5] = At(-(kLinkIn + 10));
  CHECK(links.Update(places));
  CHECK(links.Linked(1, 4));
  CHECK_FALSE(links.Linked(1, 5));

  // A joiner that never says where it is, once released: linked as any
  // player whose place is unknown.
  links.Wait(6);
  places[6] = {};
  CHECK_FALSE(links.Update(places));
  CHECK_FALSE(links.Linked(1, 6));
  links.Release(6);
  CHECK(links.Update(places));
  CHECK(links.Linked(1, 6));
  // A joiner that leaves waits no more.
  links.Wait(7);
  places[7] = {};
  links.Update(places);
  places.erase(7);
  links.Update(places);
  CHECK_FALSE(links.Waiting(7));
}

TEST_CASE("links are pairwise: three in a row") {
  Links links;
  const Places places{{1, At(0)}, {2, At(120)}, {3, At(240)}};
  links.Update(places);
  CHECK(links.Linked(1, 2));
  CHECK(links.Linked(2, 3));
  CHECK_FALSE(links.Linked(1, 3));
}

TEST_CASE("the links as sent and as a guest reads them") {
  Links host;
  const Places places{{1, At(0)}, {2, At(1000)}, {3, At(20)}};
  host.Update(places);
  const proto::Regions wire{.revision = 1, .pairs = host.Pairs({1, 2, 3})};
  Links guest;
  CHECK(guest.Linked(1, 2)); // before the host said anything
  guest.Set(wire);
  CHECK(guest.Linked(1, 3));
  CHECK_FALSE(guest.Linked(1, 2));
  CHECK_FALSE(guest.Linked(2, 3));
  // A player the host has not named yet (it just joined) is with everyone.
  CHECK(guest.Linked(2, 4));
  // A player linked with nobody is still named.
  Links alone;
  alone.Set({.pairs = host.Pairs({1, 2})});
  CHECK_FALSE(alone.Linked(1, 2));
}

TEST_CASE("the links of a player that left, of the next word, of the next session") {
  Links host;
  Places places{{1, At(0)}, {2, At(1000)}, {3, At(2000)}};
  host.Update(places);
  host.Wait(4);
  REQUIRE_FALSE(host.Linked(1, 2));
  REQUIRE(host.Waiting(4));
  // 2 leaves: another V under its id starts as any whose place is unknown;
  // the pair of those that stay is as it was.
  host.Forget(2);
  CHECK(host.Linked(1, 2));
  CHECK(host.Linked(3, 2));
  CHECK_FALSE(host.Linked(1, 3));
  CHECK(host.Waiting(4));
  host.Forget(4);
  CHECK_FALSE(host.Waiting(4));

  // A guest: the host's newest word is all there is.
  Links guest;
  guest.Set({.revision = 1, .pairs = {1, 1, 2, 2, 3, 3}});
  CHECK_FALSE(guest.Linked(1, 2));
  guest.Set({.revision = 2, .pairs = {1, 1, 3, 3, 1, 3}});
  CHECK(guest.Linked(1, 3));
  CHECK(guest.Linked(1, 2)); // named no more
  guest.Forget(3);
  CHECK(guest.Linked(3, 1));
  guest.Set({.revision = 3, .pairs = {1, 1, 2, 2}});
  CHECK_FALSE(guest.Linked(1, 2));
  // The session is over: nothing of it is left for the next, which this
  // game may host.
  guest.Wait(2);
  guest.Clear();
  CHECK(guest.Linked(1, 2));
  CHECK_FALSE(guest.Waiting(2));
  const Places near{{1, At(0)}, {5, At(1000)}};
  guest.Update(near);
  CHECK_FALSE(guest.Linked(1, 5));
}

TEST_CASE("an NPC is taken over when its owner leaves it and a linked player is near") {
  Links links;
  Places places{{1, At(0)}, {2, At(50)}};
  links.Update(places);
  const proto::Vec3 npc{40.f, 0.f, 0.f};
  // The owner is near: it stays, whoever else is near.
  CHECK(Taker(npc, 1, places, links) == proto::kNoPlayer);
  // The owner walks off: player 2, 10 m from it, takes it.
  places[1] = At(-45);
  links.Update(places);
  CHECK(Taker(npc, 1, places, links) == 2u);
  // Nobody near: it stays (and leaves the shared world with its owner).
  places[2] = At(100);
  links.Update(places);
  CHECK(Taker(npc, 1, places, links) == proto::kNoPlayer);
  // Between kTake and kKeep nothing moves either way.
  places[1] = At(-30); // 70 m: inside kKeep
  places[2] = At(50);
  CHECK(Taker(npc, 1, places, links) == proto::kNoPlayer);
  CHECK(Taker(npc, 2, places, links) == proto::kNoPlayer);
}

// Night City is tall: every place above has one axis, and a rule that forgot
// the height (or the street across) passed them all.
TEST_CASE("how far apart: across and up count as along") {
  CHECK(Distance({1.f, 2.f, 3.f}, {4.f, 6.f, 15.f}) == doctest::Approx(13.f));
  CHECK(Distance({4.f, 6.f, 15.f}, {1.f, 2.f, 3.f}) == doctest::Approx(13.f));
  const auto up = [](float z) { return Place{.position = {300.f, -200.f, z}, .known = true}; };
  const auto across = [](float y) { return Place{.position = {300.f, y, 20.f}, .known = true}; };
  for (const auto &[near, far] : {std::pair{up(20.f), up(20.f + kLinkOut + 1.f)},
                                  std::pair{across(-200.f), across(-200.f - kLinkOut - 1.f)}}) {
    Links links;
    links.Update({{1, near}, {2, near}});
    CHECK(links.Linked(1, 2));
    links.Update({{1, near}, {2, far}});
    CHECK_FALSE(links.Linked(1, 2));
  }
  // The owner took the lift, 90 m up; the other V stayed with the NPC.
  const Places places{{1, up(110.f)}, {2, up(20.f)}};
  Links links;
  links.Update(places);
  REQUIRE(links.Linked(1, 2));
  CHECK(Taker({305.f, -200.f, 20.f}, 1, places, links) == 2u);
}

TEST_CASE("only a player linked with the owner takes its NPC; the highest-ranked of several") {
  Links links;
  // 1 far away; 2 and 3 next to the NPC, linked with each other.
  Places places{{1, At(1000)}, {2, At(10)}, {3, At(20)}};
  links.Update(places);
  const proto::Vec3 npc{15.f, 0.f, 0.f};
  CHECK(Taker(npc, 1, places, links) == proto::kNoPlayer); // unlinked: they never saw it
  Places near{{1, At(-70)}, {2, At(10)}, {3, At(20)}};
  Links together;
  together.Update(near);
  CHECK(Taker(npc, 1, near, together) == 2u);
  // An owner that is not placed keeps what it has.
  near[1] = {};
  CHECK(Taker(npc, 1, near, together) == proto::kNoPlayer);
}

TEST_CASE("an NPC whose owner is gone goes to the highest-ranked player near it, or nobody") {
  const Places places{{1, At(0)}, {2, At(30)}, {3, At(500)}};
  const proto::Vec3 npc{20.f, 0.f, 0.f};
  CHECK(Heir(npc, places, {1, 2}) == 1u);
  CHECK(Heir(npc, places, {2}) == 2u);
  CHECK(Heir(npc, places, {3}) == proto::kNoPlayer);
  CHECK(Heir(npc, places, {}) == proto::kNoPlayer);
  // A player that is not in the session any more inherits nothing.
  CHECK(Heir(npc, places, {7}) == proto::kNoPlayer);
}

TEST_CASE("a player that holds its region ranks first, keeps its NPCs and leads its group") {
  const Holders guest{2};
  CHECK(Outranks(2, 1, 1, guest));
  CHECK_FALSE(Outranks(1, 2, 1, guest));
  CHECK(Outranks(1, 3, 1, guest));         // among those that hold nothing: as before
  CHECK(Outranks(1, 2, 1, Holders{1, 2})); // two holders: the host, then the lowest id

  // Nobody takes an NPC from an owner that holds, however far its V is.
  Links links;
  const Places places{{1, At(10)}, {2, At(-90)}};
  links.Update(places);
  const proto::Vec3 npc{15.f, 0.f, 0.f};
  CHECK(Taker(npc, 2, places, links, 1) == 1u);
  CHECK(Taker(npc, 2, places, links, 1, guest) == proto::kNoPlayer);

  // Groups: a chain is one group, its leader the holder; apart, each leads itself.
  Links row;
  const Places three{{1, At(0)}, {2, At(120)}, {3, At(240)}, {4, At(5000)}};
  row.Update(three);
  const std::set<proto::PlayerId> everyone{1, 2, 3, 4};
  CHECK(GroupOf(3, everyone, row) == std::set<proto::PlayerId>{1, 2, 3});
  CHECK(GroupOf(4, everyone, row) == std::set<proto::PlayerId>{4});
  CHECK(Leader(GroupOf(3, everyone, row)) == 1u);
  CHECK(Leader(GroupOf(3, everyone, row), 1, Holders{3}) == 3u);
  CHECK(Leader(GroupOf(4, everyone, row)) == 4u);
}

TEST_CASE(
    "the area around a player: its own game's, unless deep in a higher-ranked linked region") {
  const std::set<proto::PlayerId> players{1, 2, 3};
  Links links;
  Places places{{1, At(0)}, {2, At(1000)}, {3, At(2000)}};
  links.Update(places);
  // Apart: everyone runs its own area.
  CHECK(AreaOwner(1, players, places, links) == 1u);
  CHECK(AreaOwner(2, players, places, links) == 2u);
  CHECK(AreaOwner(3, players, places, links) == 3u);

  // 2 comes within 100 m of the host: linked, but its V is not inside the
  // host's region yet: still its own.
  places[2] = At(100);
  links.Update(places);
  REQUIRE(links.Linked(1, 2));
  CHECK(AreaOwner(2, players, places, links) == 2u);
  // Deep inside (45 m): the host's; the host's own area stays the host's.
  places[2] = At(40);
  CHECK(AreaOwner(2, players, places, links) == 1u);
  CHECK(AreaOwner(1, players, places, links) == 1u);
  // Hysteresis: at 50 m it stays the host's, it was before; a fresh look says 2.
  places[2] = At(50);
  CHECK(AreaOwner(2, players, places, links, 1, {}, 1) == 1u);
  CHECK(AreaOwner(2, players, places, links) == 2u);
  // Beyond the radius: its own again.
  places[2] = At(65);
  CHECK(AreaOwner(2, players, places, links, 1, {}, 1) == 2u);

  // A holder ranks first: deep in a holding guest's region, the host's area
  // is that guest's.
  places[2] = At(30);
  CHECK(AreaOwner(1, players, places, links, 1, Holders{2}) == 2u);
  CHECK(AreaOwner(2, players, places, links, 1, Holders{2}) == 2u);

  // A place unknown on either side of a link to one that outranks: covered
  // (as a guest was before regions). 2 is not placed yet: linked with
  // everyone, the host's; 3 is placed, but 2 outranks it and could be next
  // to it. The host, placed, outranks everyone: its own.
  Places unknown{{1, At(0)}, {2, {}}, {3, At(2000)}};
  Links fresh;
  fresh.Update(unknown);
  CHECK(AreaOwner(2, players, unknown, fresh) == 1u);
  CHECK(AreaOwner(3, players, unknown, fresh) == 2u);
  CHECK(AreaOwner(1, players, unknown, fresh) == 1u);
}

TEST_CASE("the covers over a player: the linked players that outrank it, where they are") {
  Links links;
  const std::set<proto::PlayerId> players{1, 2, 3};
  Places places{{1, At(0)}, {2, At(100)}, {3, At(130)}};
  links.Update(places);
  // The host is covered by nobody; player 2 by the host; player 3 by both,
  // the host first.
  CHECK(Covers(1, players, places, links).empty());
  CHECK(Covers(2, players, places, links) == std::vector<Cover>{{1, {0.f, 0.f, 0.f}}});
  CHECK(Covers(3, players, places, links) ==
        std::vector<Cover>{{1, {0.f, 0.f, 0.f}}, {2, {100.f, 0.f, 0.f}}});
  // A holder ranks first; a player whose place is unknown covers nothing yet.
  CHECK(Covers(1, players, places, links, 1, {3}) == std::vector<Cover>{{3, {130.f, 0.f, 0.f}}});
  places[1] = {};
  CHECK(Covers(2, players, places, links).empty());
  // Unlinked: no cover.
  places = {{1, At(0)}, {2, At(500)}};
  links.Update(places);
  CHECK(Covers(2, {1, 2}, places, links).empty());

  const std::vector<Cover> covers{{1, {0.f, 0.f, 0.f}}, {2, {100.f, 0.f, 0.f}}};
  CHECK(CoveredBy({30.f, 0.f, 0.f}, covers) == 1u);
  CHECK(CoveredBy({55.f, 0.f, 0.f}, covers) == 1u); // both: the higher rank
  CHECK(CoveredBy({70.f, 0.f, 0.f}, covers) == 2u);
  CHECK(CoveredBy({50.f, 80.f, 0.f}, covers) == proto::kNoPlayer);
  CHECK(CoveredBy({70.f, 0.f, 0.f}, covers, 20.f) == proto::kNoPlayer);
}

TEST_CASE("the crowd a game keeps as its V nears a cover: all, the part outside it, none") {
  const std::vector<Cover> covers{{1, {0.f, 0.f, 0.f}}};
  CHECK(CrowdShare({500.f, 0.f, 0.f}, covers, false) == doctest::Approx(1.f));
  CHECK(CrowdShare({120.f, 0.f, 0.f}, covers, false) == doctest::Approx(1.f));
  // Less and less as the two regions overlap more, in tenths.
  const float at100 = CrowdShare({100.f, 0.f, 0.f}, covers, false);
  const float at60 = CrowdShare({60.f, 0.f, 0.f}, covers, false);
  const float at46 = CrowdShare({46.f, 0.f, 0.f}, covers, false);
  CHECK(at100 == doctest::Approx(0.9f));
  CHECK(at60 == doctest::Approx(0.6f));
  CHECK(at46 == doctest::Approx(0.5f));
  // Deep inside: none, and none until back beyond the radius.
  CHECK(CrowdShare({44.f, 0.f, 0.f}, covers, false) == 0.f);
  CHECK(CrowdShare({55.f, 0.f, 0.f}, covers, true) == 0.f);
  CHECK(CrowdShare({61.f, 0.f, 0.f}, covers, true) == doctest::Approx(0.6f));
  // Several covers: the least; none: all of it.
  CHECK(CrowdShare({60.f, 0.f, 0.f}, {{1, {0.f, 0.f, 0.f}}, {2, {160.f, 0.f, 0.f}}}, false) ==
        doctest::Approx(0.6f));
  CHECK(CrowdShare({0.f, 0.f, 0.f}, {}, true) == doctest::Approx(1.f));
}

TEST_CASE("null areas follow the covers in steps, are renewed, and go with them") {
  NullAreas areas;
  std::vector<Cover> covers{{1, {0.f, 0.f, 0.f}}};
  CHECK(areas.Update(covers, 0.0) == std::vector<NullStep>{{1, true, {0.f, 0.f, 0.f}}});
  // Nothing to do while its V stays near and the area is young.
  CHECK(areas.Update(covers, 1.0).empty());
  covers[0].center = {kNullStep - 1.f, 0.f, 0.f};
  CHECK(areas.Update(covers, 2.0).empty());
  // A step away: placed again there.
  covers[0].center = {kNullStep + 1.f, 0.f, 0.f};
  CHECK(areas.Update(covers, 3.0) == std::vector<NullStep>{{1, true, {kNullStep + 1.f, 0.f, 0.f}}});
  // Before it runs out: placed again where it is.
  CHECK(areas.Update(covers, 3.0 + kNullRenew - 0.5).empty());
  CHECK(areas.Update(covers, 3.0 + kNullRenew).size() == 1);
  CHECK(kNullRenew < kNullLife);
  // A second cover comes, the first goes.
  covers = {{2, {50.f, 0.f, 0.f}}};
  const auto steps = areas.Update(covers, 20.0);
  REQUIRE(steps.size() == 2);
  CHECK(steps[0] == NullStep{1, false, {kNullStep + 1.f, 0.f, 0.f}});
  CHECK(steps[1] == NullStep{2, true, {50.f, 0.f, 0.f}});
  CHECK(areas.Size() == 1);
  // The session ends: every area goes.
  CHECK(areas.Clear() == std::vector<NullStep>{{2, false, {50.f, 0.f, 0.f}}});
  CHECK(areas.Size() == 0);
  CHECK(areas.Clear().empty());
}

TEST_CASE(
    "a vehicle is clear of a V a few metres away, of one not placed, of one not in the session") {
  regions::Places places;
  places[1] = {.position = {0.f, 0.f, 0.f}, .known = true};
  places[2] = {.position = {0.f, 0.f, 0.f}, .known = false};
  CHECK_FALSE(regions::ClearOf({2.f, 0.f, 0.f}, 1, places));
  CHECK_FALSE(regions::ClearOf({0.f, 3.f, 1.f}, 1, places));
  CHECK(regions::ClearOf({4.5f, 0.f, 0.f}, 1, places));
  CHECK(regions::ClearOf({2.f, 0.f, 0.f}, 2, places));
  CHECK(regions::ClearOf({2.f, 0.f, 0.f}, 3, places));
}

TEST_CASE(
    "a placed entity names one NPC of a game's world, whoever runs it now; a twin is not one") {
  constexpr std::uint64_t entity = 0x19c952207186546dull;
  constexpr proto::PlayerId host = 1, guest = 4;
  const auto first = MakeNpcId(host, 570), second = MakeNpcId(host, 582);
  const auto theirs = MakeNpcId(guest, 30);
  // Nobody carries it: free, and the NPC asking never counts itself.
  CHECK(PlacedHolder(entity, second, {}, host) == 0);
  CHECK(PlacedHolder(entity, first, {{first, entity, host}}, host) == 0);
  // One of ours carries it (one community entry, several NPCs): taken.
  CHECK(PlacedHolder(entity, second, {{first, entity, host}}, host) == first);
  // Handed over to the guest, still shared: still taken (seat-moves,
  // 2026-12-22: npc 570 handed over, npc 582 named after it).
  CHECK(PlacedHolder(entity, second, {{first, entity, guest}}, host) == first);
  // The guest's own copy of the person (it announced it): a twin, which
  // gives way once linked; ours is named.
  CHECK(PlacedHolder(entity, second, {{theirs, entity, guest}}, host) == 0);
  // The guest's copy handed to us: ours now, taken.
  CHECK(PlacedHolder(entity, second, {{theirs, entity, host}}, host) == theirs);
  // On the guest: the host's NPC handed to it is taken for its own new ones
  // too; another entity, or none, never.
  CHECK(PlacedHolder(entity, MakeNpcId(guest, 31), {{first, entity, guest}}, guest) == first);
  CHECK(PlacedHolder(entity + 1, second, {{first, entity, host}}, host) == 0);
  CHECK(PlacedHolder(0, second, {{first, 0, host}}, host) == 0);
  CHECK(PlacedHolder(entity, second, {{first, entity, host}}, proto::kNoPlayer) == 0);
}

TEST_CASE("the NPCs of one community entry are each announced under a member id of their own") {
  constexpr std::uint64_t entry = 0xC4CEA62160E34000ull; // (a multiple of kEntryMembers)
  using regions::kEntryMembers;
  using regions::OfEntry;
  using regions::PlacedMember;
  // Each game's share of the indexes, from its new NPC's own counter on: two
  // games never give two people one id.
  const auto host = [](std::uint32_t counter) { return regions::MakeNpcId(1, counter); };
  const auto guest = [](std::uint32_t counter) { return regions::MakeNpcId(3, counter); };
  using regions::kMembersEach;
  CHECK(PlacedMember(entry, {}, host(1)) == entry + 1);
  CHECK(PlacedMember(entry, {}, guest(1)) == entry + 2 * kMembersEach + 1);
  // One held (run or announced by us, or dead in the session) is not given
  // again; the share goes round.
  CHECK(PlacedMember(entry, {entry + 1, entry + 2}, host(1)) == entry + 3);
  CHECK(PlacedMember(entry, {entry + 63}, host(63)) == entry);
  // A player that came back many times has a high id: still of the entry.
  const auto late = PlacedMember(entry, {}, regions::MakeNpcId(200, 5));
  CHECK(OfEntry(late, entry));
  // Every member of our share taken: none (the "placed entry shared"
  // fallback).
  std::vector<std::uint64_t> all;
  for (std::uint64_t index = 0; index < kMembersEach; ++index)
    all.push_back(entry + index);
  CHECK(PlacedMember(entry, all, host(7)) == 0);
  CHECK(PlacedMember(entry, all, guest(7)) != 0);
  CHECK(PlacedMember(0, {}, host(1)) == 0);
  // A static entity: its own id, unless one of ours before it had it.
  CHECK(PlacedMember(entry, {}, guest(1), true) == entry);
  CHECK(PlacedMember(entry, {entry}, guest(1), true) == 0);
  // Members of the entry, and only of it.
  CHECK(OfEntry(entry, entry));
  CHECK(OfEntry(entry + kEntryMembers - 1, entry));
  CHECK_FALSE(OfEntry(entry + kEntryMembers, entry));
  CHECK_FALSE(OfEntry(entry - 1, entry));
  CHECK_FALSE(OfEntry(0, entry));
  CHECK_FALSE(OfEntry(entry, 0));
  // A static entity's id, as the game made it: nobody else's, however near.
  constexpr std::uint64_t placed = 0x19c952207186546dull;
  CHECK(OfEntry(placed, placed));
  CHECK_FALSE(OfEntry(placed + 1, placed));
  CHECK_FALSE(OfEntry(placed + 63, placed));
}
