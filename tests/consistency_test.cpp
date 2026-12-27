// Consistency (docs/architecture/consistency.md): digests, resyncs, epochs, idempotent
// application, and sessions that converge although messages are lost or
// sent twice. Unit tests, then a real host and guests over loopback UDP.

#include "ports.hpp"
#include "referee_expect.hpp"
#include "slowdown.hpp"
#include "tandem/consistency.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;

TEST_CASE("a game thread's queue holds a burst and a loading screen, never a game gone") {
  using consistency::Admit;
  // Under its cap: always, even from a game that stopped.
  CHECK(Admit(0, 256, 60'000'000, false));
  CHECK(Admit(255, 256, 60'000'000, false));
  // Past it: while the game takes them (ticked within 2 s) or is held.
  CHECK(Admit(256, 256, 0, false));
  CHECK(Admit(1054, 1024, 16'000, false));        // pair-listen-far's burst
  CHECK(Admit(4000, 1024, 30'000'000, true));     // a long loading screen
  CHECK_FALSE(Admit(256, 256, 2'000'000, false)); // stopped, not held
  // Never past 16 times the cap.
  CHECK(Admit(256 * 16 - 1, 256, 0, true));
  CHECK_FALSE(Admit(256 * 16, 256, 0, true));
}

TEST_CASE("digests: the same state hashes the same, any change shows") {
  std::map<proto::NpcId, proto::NpcSpawn> npcs{{1, {.npc = 1, .record = 10}},
                                               {2, {.npc = 2, .record = 20}}};
  std::map<proto::NpcId, proto::NpcHealth> health{{1, {.npc = 1, .health = 0.5f}}};
  const auto base = consistency::NpcDigest(npcs, health);
  CHECK(consistency::NpcDigest(npcs, health) == base);
  // Positions are state (newest wins): not in the digest.
  npcs[1].position = {5, 5, 5};
  CHECK(consistency::NpcDigest(npcs, health) == base);
  health[1].health = 0.4f;
  CHECK(consistency::NpcDigest(npcs, health) != base);
  health[1].health = 0.5f;
  npcs.erase(2);
  CHECK(consistency::NpcDigest(npcs, health) != base);
  // Health of an NPC no longer shared counts for nothing.
  health[2] = {.npc = 2, .health = 0.1f};
  CHECK(consistency::NpcDigest(npcs, health) == consistency::NpcDigest(npcs, {{1, health[1]}}));

  CHECK(consistency::WorldDigest(std::nullopt) != consistency::WorldDigest(proto::World{}));
  CHECK(consistency::WorldDigest(proto::World{.weather = 1}) !=
        consistency::WorldDigest(proto::World{.weather = 2}));
  CHECK(consistency::WorldDigest(proto::World{.rainPuddles = 0.5f}) !=
        consistency::WorldDigest(proto::World{.rainPuddles = 0.25f}));
}

TEST_CASE("the players digest leaves out what is the viewer's own") {
  std::map<proto::PlayerId, proto::PlayerInfo> roster{{1, {1, "host"}}, {2, {2, "guest"}}};
  std::map<proto::PlayerId, proto::Appearance> looks{{1, {.player = 1, .revision = 1}}};
  std::map<proto::PlayerId, proto::Held> held;
  std::map<proto::PlayerId, proto::Seat> seats;
  std::map<proto::PlayerId, proto::VehicleRadio> radios;
  std::map<proto::PlayerId, proto::Stealth> stealth;
  std::set<proto::PlayerId> paused;
  std::map<proto::PlayerId, proto::TimeEffect> time;
  std::map<proto::PlayerId, proto::Vitals> lives;
  std::map<proto::PlayerId, proto::Elsewhere> elsewhere;
  std::map<proto::PlayerId, proto::Heat> heat;
  std::map<proto::PlayerId, proto::Activity> activities;
  const consistency::PlayersView view{roster, looks, held,  seats,     radios, stealth,
                                      paused, time,  lives, elsewhere, heat,   activities};
  const auto before = consistency::PlayersDigest(view, 2);
  // The guest's own look and pause are its game's: the host's record of
  // them does not count in the guest's digest.
  looks[2] = {.player = 2, .revision = 7};
  paused.insert(2);
  CHECK(consistency::PlayersDigest(view, 2) == before);
  CHECK(consistency::PlayersDigest(view, 1) != consistency::PlayersDigest(view, 2));
  // Someone else's counts.
  seats[1] = {.player = 1, .vehicle = 5};
  CHECK(consistency::PlayersDigest(view, 2) != before);
  // Another world: the host's dive counts for the guest, the guest's own not.
  const auto seated = consistency::PlayersDigest(view, 2);
  elsewhere[2] = {.player = 2, .place = proto::Place::Braindance};
  CHECK(consistency::PlayersDigest(view, 2) == seated);
  elsewhere[1] = {.player = 1, .place = proto::Place::Cyberspace, .flags = 1, .anchor = {1, 2, 3}};
  CHECK(consistency::PlayersDigest(view, 2) != seated);
  // Wanted: the host's stars count for the guest, the guest's own do not,
  // and no heat is the same as never heard of.
  const auto away = consistency::PlayersDigest(view, 2);
  heat[2] = {.player = 2, .stage = 3, .state = proto::HeatState::Active};
  heat[1] = {.player = 1};
  CHECK(consistency::PlayersDigest(view, 2) == away);
  heat[1] = {.player = 1, .stage = 2, .state = proto::HeatState::Searching};
  CHECK(consistency::PlayersDigest(view, 2) != away);
  // Busy: the host on a bench counts for the guest, the guest's own not.
  const auto busy = consistency::PlayersDigest(view, 2);
  activities[2] = {.player = 2, .kind = proto::ActivityKind::Photo};
  CHECK(consistency::PlayersDigest(view, 2) == busy);
  activities[1] = {.player = 1,
                   .kind = proto::ActivityKind::Workspot,
                   .flags = proto::kActivityAnchored,
                   .workspot = 9,
                   .anchor = {4, 5, 6}};
  CHECK(consistency::PlayersDigest(view, 2) != busy);

  // Who is linked with whom (regions): a lost Regions is a difference.
  std::vector<proto::PlayerId> pairs{1, 2}, none;
  auto linked = view, apart = view;
  linked.regionPairs = &pairs;
  apart.regionPairs = &none;
  CHECK(consistency::PlayersDigest(linked, 2) != consistency::PlayersDigest(apart, 2));
  CHECK(consistency::PlayersDigest(linked, 2) == consistency::PlayersDigest(linked, 2));
}

// A word the digest leaves out is never healed when it is lost: each thing
// kept of a player, an NPC, a car or the world changes its domain's digest,
// and no two of them the same way.
namespace {
struct PlayersKept {
  std::map<proto::PlayerId, proto::PlayerInfo> roster{{1, {1, "host"}}, {2, {2, "guest"}}};
  std::map<proto::PlayerId, proto::Appearance> looks;
  std::map<proto::PlayerId, proto::Held> held;
  std::map<proto::PlayerId, proto::Seat> seats;
  std::map<proto::PlayerId, proto::VehicleRadio> radios;
  std::map<proto::PlayerId, proto::Stealth> stealth;
  std::set<proto::PlayerId> paused;
  std::map<proto::PlayerId, proto::TimeEffect> time;
  std::map<proto::PlayerId, proto::Vitals> lives;
  std::map<proto::PlayerId, proto::Elsewhere> elsewhere;
  std::map<proto::PlayerId, proto::Heat> heat;
  std::map<proto::PlayerId, proto::Activity> activities;
  std::map<proto::PlayerId, proto::Link> links;
  std::map<proto::PlayerId, proto::Waypoint> waypoints;
  std::vector<proto::PlayerId> pairs;
  std::uint32_t Digest(proto::PlayerId self) const {
    return consistency::PlayersDigest({roster, looks, held, seats, radios, stealth, paused, time,
                                       lives, elsewhere, heat, activities, &links, &waypoints,
                                       &pairs},
                                      self);
  }
};
} // namespace

TEST_CASE("the players digest: every word kept of another player counts, none of our own") {
  using Kept = PlayersKept;
  using Id = proto::PlayerId;
  const std::vector<std::pair<const char *, std::function<void(Kept &, Id)>>> words{
      {"look", [](Kept &k, Id p) { k.looks[p] = {.player = p, .revision = 1, .look = {{5, 6}}}; }},
      {"another look",
       [](Kept &k, Id p) { k.looks[p] = {.player = p, .revision = 1, .look = {{5, 7}}}; }},
      {"clothes", [](Kept &k, Id p) { k.looks[p] = {.player = p, .revision = 1, .items = {9}}; }},
      {"right hand", [](Kept &k, Id p) { k.held[p] = {.player = p, .right = 9}; }},
      {"left hand", [](Kept &k, Id p) { k.held[p] = {.player = p, .left = 9}; }},
      {"hands' revision", [](Kept &k, Id p) { k.held[p] = {.player = p, .revision = 9}; }},
      {"vehicle", [](Kept &k, Id p) { k.seats[p] = {.player = p, .vehicle = 9}; }},
      {"seat", [](Kept &k, Id p) { k.seats[p] = {.player = p, .seat = 9}; }},
      {"whose vehicle", [](Kept &k, Id p) { k.seats[p] = {.player = p, .owner = 9}; }},
      {"radio on", [](Kept &k, Id p) { k.radios[p] = {.player = p, .on = true}; }},
      {"station", [](Kept &k, Id p) { k.radios[p] = {.player = p, .on = true, .station = 4}; }},
      {"track", [](Kept &k, Id p) { k.radios[p] = {.player = p, .on = true, .track = 4}; }},
      {"stealth", [](Kept &k, Id p) { k.stealth[p] = {.player = p, .flags = 1}; }},
      {"visibility", [](Kept &k, Id p) { k.stealth[p] = {.player = p, .visibility = 0.5f}; }},
      {"camouflage", [](Kept &k, Id p) { k.stealth[p] = {.player = p, .camo = 9}; }},
      {"paused", [](Kept &k, Id p) { k.paused.insert(p); }},
      {"time ability", [](Kept &k, Id p) { k.time[p] = {.player = p, .abilities = 1}; }},
      {"time scale", [](Kept &k, Id p) { k.time[p] = {.player = p, .scale = 0.5f}; }},
      {"down", [](Kept &k, Id p) { k.lives[p] = {.player = p, .life = proto::Life::Down}; }},
      {"out", [](Kept &k, Id p) { k.lives[p] = {.player = p, .life = proto::Life::Out}; }},
      {"another world",
       [](Kept &k, Id p) { k.elsewhere[p] = {.player = p, .place = proto::Place::Braindance}; }},
      {"wanted", [](Kept &k, Id p) { k.heat[p] = {.player = p, .stage = 2}; }},
      {"more wanted", [](Kept &k, Id p) { k.heat[p] = {.player = p, .stage = 3}; }},
      {"searched for",
       [](Kept &k, Id p) {
         k.heat[p] = {.player = p, .stage = 2, .state = proto::HeatState::Searching};
       }},
      {"busy",
       [](Kept &k, Id p) {
         k.activities[p] = {.player = p, .kind = proto::ActivityKind::Workspot, .workspot = 7};
       }},
      {"linked with everyone",
       [](Kept &k, Id p) { k.links[p] = {.player = p, .mode = proto::LinkMode::Everyone}; }},
      {"linked with one", [](Kept &k, Id p) { k.links[p] = {.player = p, .players = {3}}; }},
      {"waypoint",
       [](Kept &k, Id p) {
         k.waypoints[p] = {.player = p, .kind = proto::WaypointKind::Pin, .position = {1, 2, 3}};
       }},
      {"waypoint's height",
       [](Kept &k, Id p) {
         k.waypoints[p] = {.player = p, .kind = proto::WaypointKind::Pin, .position = {1, 2, 9}};
       }},
  };
  const auto nothing = PlayersKept{}.Digest(2);
  std::map<std::uint32_t, std::string> seen{{nothing, "nothing"}};
  for (const auto &[what, say] : words) {
    CAPTURE(what);
    PlayersKept theirs, ours;
    say(theirs, 1);
    say(ours, 2);
    const auto [same, fresh] = seen.try_emplace(theirs.Digest(2), what);
    CAPTURE(same->second);
    CHECK(fresh);
    CHECK(ours.Digest(2) == nothing); // our own game knows better
    CHECK(ours.Digest(1) != PlayersKept{}.Digest(1));
  }
  // The roster and the links' pairs count for everyone.
  PlayersKept named, swapped, paired;
  named.roster[2].name = "V";
  swapped.roster[2].body = proto::Body::Male;
  swapped.roster[1].body = proto::Body::Female;
  paired.pairs = {1, 2};
  for (const auto *kept : {&named, &swapped, &paired})
    CHECK(kept->Digest(2) != nothing);
}

TEST_CASE("the NPC digest: what its owner said of one that lasts counts, by whoever runs it") {
  const std::map<proto::NpcId, proto::NpcSpawn> npcs{{7, {.npc = 7, .record = 1}},
                                                     {8, {.npc = 8, .record = 1}}};
  struct Kept {
    std::map<proto::NpcId, proto::NpcHealth> health{{7, {.npc = 7, .health = 1.f}}};
    std::map<proto::NpcId, proto::NpcHold> holds;
    std::map<proto::NpcId, proto::PlayerId> owners;
    std::map<proto::NpcId, proto::NpcScale> scales;
    std::map<proto::NpcId, proto::BossState> bosses;
    std::map<proto::NpcId, proto::NpcAttitude> attitudes;
    std::map<proto::NpcId, proto::NpcRarity> rarities;
  };
  std::uint16_t count = 0;
  const auto of = [&](const Kept &k, const consistency::NpcFilter &only = {}) {
    return consistency::NpcDigest(npcs, k.health, k.holds, k.owners, only, &count, &k.scales,
                                  &k.bosses, &k.attitudes, &k.rarities);
  };
  const std::vector<std::pair<const char *, std::function<void(Kept &)>>> words{
      {"protected", [](Kept &k) { k.health[7].flags = 1; }},
      {"held", [](Kept &k) { k.holds[7] = {.npc = 7, .player = 2}; }},
      {"held by another", [](Kept &k) { k.holds[7] = {.npc = 7, .player = 3}; }},
      {"handed over", [](Kept &k) { k.owners[7] = 2; }},
      {"handed to another", [](Kept &k) { k.owners[7] = 3; }},
      {"scaled for two", [](Kept &k) { k.scales[7] = {.npc = 7, .players = 2}; }},
      {"scaled for three", [](Kept &k) { k.scales[7] = {.npc = 7, .players = 3}; }},
      {"a boss's phase", [](Kept &k) { k.bosses[7] = {.npc = 7, .effects = {9}}; }},
      {"a boss's weak spot", [](Kept &k) { k.bosses[7] = {.npc = 7, .spots = {9}}; }},
      {"attitude", [](Kept &k) { k.attitudes[7] = {.npc = 7, .towards = 2}; }},
      {"rarity", [](Kept &k) { k.rarities[7] = {.npc = 7, .rarity = 2}; }},
      {"armour", [](Kept &k) { k.rarities[7] = {.npc = 7, .hitShapeArmor = 2.f}; }},
      {"blast armour", [](Kept &k) { k.rarities[7] = {.npc = 7, .blastReduction = 2.f}; }},
  };
  const auto nothing = of({});
  CHECK(count == 2);
  std::map<std::uint32_t, std::string> seen{{nothing, "nothing"}};
  for (const auto &[what, say] : words) {
    CAPTURE(what);
    Kept kept;
    say(kept);
    const auto [same, fresh] = seen.try_emplace(of(kept), what);
    CAPTURE(same->second);
    CHECK(fresh);
  }
  // Said to be as it is anyway, or of an NPC nobody shares: nothing.
  Kept plain;
  plain.owners[7] = 1;
  plain.scales[7] = {.npc = 7, .players = 1};
  plain.health[99] = {.npc = 99, .health = 0.1f};
  plain.holds[99] = {.npc = 99, .player = 2};
  CHECK(of(plain) == nothing);
  // One game's NPCs alone: those it runs now, whoever announced them.
  Kept given;
  given.owners[8] = 2;
  const auto theirs = [](proto::NpcId, proto::PlayerId owner) { return owner == 2; };
  const auto before = of(given, theirs);
  CHECK(count == 1);
  given.health[7].health = 0.5f; // the host's own
  CHECK(of(given, theirs) == before);
  given.health[8] = {.npc = 8, .health = 0.5f};
  CHECK(of(given, theirs) != before);
}

TEST_CASE("the world and traffic digests: each word that lasts counts") {
  using consistency::WorldDigest;
  const proto::World world{.revision = 3, .gameTimeSeconds = 40'000, .weather = 5};
  std::set<std::uint32_t> seen;
  auto later = world, paused = world, wet = world, other = world;
  later.gameTimeSeconds += 60;
  paused.timePaused = true;
  wet.rainMoisture = 0.5f;
  other.revision = 4;
  for (const auto &w : {world, later, paused, wet, other})
    CHECK(seen.insert(WorldDigest(w)).second);
  CHECK(seen.insert(WorldDigest(world, proto::Difficulty{.level = 1})).second);
  CHECK(seen.insert(WorldDigest(world, proto::Difficulty{.level = 2})).second);
  CHECK(seen.insert(WorldDigest(world, std::nullopt, proto::Rules{})).second);
  CHECK(seen.insert(WorldDigest(world, std::nullopt, proto::Rules{.flags = 1})).second);
  CHECK(seen.insert(WorldDigest(world, std::nullopt, proto::Rules{.enemyHealth = 61})).second);
  CHECK(seen.insert(WorldDigest(world, std::nullopt, proto::Rules{.levelGap = 9})).second);

  const std::map<proto::TrafficId, proto::TrafficSpawn> cars{{7, {.id = 7, .record = 1}},
                                                             {8, {.id = 8, .record = 1}}};
  std::uint16_t count = 0;
  const auto alone = consistency::TrafficDigest(cars, {}, {}, {}, &count);
  CHECK(count == 2);
  const std::map<proto::TrafficId, proto::PlayerId> given{{8, 2}}, elsewhere{{8, 3}};
  const auto handed = consistency::TrafficDigest(cars, {}, given);
  CHECK(handed != alone);
  CHECK(handed != consistency::TrafficDigest(cars, {}, elsewhere));
  const auto theirs = [](proto::TrafficId, proto::PlayerId owner) { return owner == 2; };
  const auto two = consistency::TrafficDigest(cars, {}, given, theirs, &count);
  CHECK(count == 1);
  CHECK(two == consistency::TrafficDigest(cars, {{7, {.id = 7, .health = 0.2f}}}, given, theirs));
  CHECK(two != consistency::TrafficDigest(cars, {{8, {.id = 8, .health = 0.2f}}}, given, theirs));
  // Two things said of one car are two: a dent, a deeper one, a wreck.
  std::set<std::uint32_t> stood;
  for (const auto &status :
       {proto::TrafficStatus{.id = 8, .health = 0.5f},
        proto::TrafficStatus{.id = 8, .health = 0.2f},
        proto::TrafficStatus{.id = 8, .health = 0.5f, .flags = proto::kTrafficDestroyed}})
    CHECK(stood.insert(consistency::TrafficDigest(cars, {{8, status}})).second);
  auto painted = cars;
  painted[8].appearance = 4;
  CHECK(consistency::TrafficDigest(painted, {}) != alone);
}

TEST_CASE("the traffic digest follows the set, the records and how each vehicle stands") {
  std::map<proto::TrafficId, proto::TrafficSpawn> cars{{7, {.id = 7, .record = 0x11}}};
  std::map<proto::TrafficId, proto::TrafficStatus> status;
  const auto one = consistency::TrafficDigest(cars, status);
  CHECK(one == consistency::TrafficDigest(cars, status));
  // Where it is does not count: positions are state.
  cars[7].position = {5, 6, 7};
  CHECK(consistency::TrafficDigest(cars, status) == one);
  cars[8] = {.id = 8, .record = 0x11, .flags = proto::kTrafficParked};
  const auto two = consistency::TrafficDigest(cars, status);
  CHECK(two != one);
  // A wreck is not the car it was.
  status[8] = {.id = 8, .health = 0.f, .flags = proto::kTrafficDestroyed};
  CHECK(consistency::TrafficDigest(cars, status) != two);
  // What was said of a car that is gone is nobody's business.
  cars.erase(8);
  CHECK(consistency::TrafficDigest(cars, status) == one);
  // A status that says what its spawn said (whole, its flags) is none: a
  // hand-over's receiver keeps one, the host only what differs.
  cars[9] = {.id = 9, .record = 0x11, .flags = proto::kTrafficLights};
  const auto three = consistency::TrafficDigest(cars, status);
  status[9] = {.id = 9,
               .health = 1.f,
               .flags =
                   static_cast<std::uint16_t>(proto::kTrafficLights & proto::kTrafficStatusMask)};
  CHECK(consistency::TrafficDigest(cars, status) == three);
  status[9].health = 0.5f;
  CHECK(consistency::TrafficDigest(cars, status) != three);
}

TEST_CASE("the story record says when a message changes nothing, and hashes what lasts") {
  story::Record host, guest;
  const proto::Journal snapshot{.snapshot = true, .entries = {{1, 2, 0}, {2, 3, 0}}};
  CHECK(host.Note(snapshot));
  CHECK(guest.Note(snapshot));
  CHECK(host.Digest() == guest.Digest());
  // The same snapshot again (a resync): nothing to apply.
  CHECK_FALSE(guest.Note(snapshot));
  CHECK(guest.Note(proto::Tracked{.hash = 1}));
  CHECK_FALSE(guest.Note(proto::Tracked{.hash = 1}));
  CHECK(host.Digest() != guest.Digest());
  CHECK(host.Note(proto::Tracked{.hash = 1}));
  CHECK(host.Digest() == guest.Digest());
  // A lost change shows.
  CHECK(host.Note(proto::Journal{.entries = {{3, 2, 1}}}));
  CHECK(host.Digest() != guest.Digest());
  // Effects: once on, again changes nothing; off once.
  CHECK(guest.Note(proto::StoryEffect{.player = 1, .effect = 9, .applied = true}));
  CHECK_FALSE(guest.Note(proto::StoryEffect{.player = 1, .effect = 9, .applied = true}));
  CHECK(guest.Note(proto::StoryEffect{.player = 1, .effect = 9, .applied = false}));
  CHECK_FALSE(guest.Note(proto::StoryEffect{.player = 1, .effect = 9, .applied = false}));
}

TEST_CASE("a guest asks for a domain that differs twice in a row, then waits out a cooldown") {
  consistency::Checker checker(1'000'000);
  const proto::Digest host{.world = 1, .npcs = 2, .story = 3, .players = 4};
  auto ours = host;
  CHECK(checker.Compare(host, ours, 10) == 0);
  ours.npcs = 9;
  // Once: may be a transfer still on its way.
  CHECK(checker.Compare(host, ours, 20) == 0);
  CHECK(checker.Compare(host, ours, 30) == proto::kDomainNpcs);
  // Asked: counted afresh, and not again within the cooldown.
  CHECK(checker.Compare(host, ours, 40) == 0);
  CHECK(checker.Compare(host, ours, 50) == 0);
  // Still different once the cooldown is over: asked again at once.
  CHECK(checker.Compare(host, ours, 2'000'000) == proto::kDomainNpcs);
  // Healed: nothing more.
  CHECK(checker.Compare(host, host, 3'000'000) == 0);
  CHECK(checker.Compare(host, host, 4'000'000) == 0);
  CHECK(checker.Requests() == 2);
  // A one-off difference never asks.
  ours = host;
  ours.world = 7;
  CHECK(checker.Compare(host, ours, 5'000'000) == 0);
  CHECK(checker.Compare(host, host, 5'000'010) == 0);
  CHECK(checker.Requests() == 2);

  // Each domain is asked for by its own difference, on a clock that has run
  // for hours, its cooldown its own.
  constexpr std::uint64_t kLater = 9'000'000'000;
  consistency::Checker each(1'000'000);
  auto world = host, npcs = host, count = host, story = host, players = host;
  world.world = 9;
  npcs.npcs = 9;
  count.npcCount = 9;
  story.story = 9;
  players.players = 9;
  std::uint64_t now = kLater;
  for (const auto &[other, domain] :
       {std::pair{&world, proto::kDomainWorld}, std::pair{&npcs, proto::kDomainNpcs},
        std::pair{&story, proto::kDomainStory}, std::pair{&players, proto::kDomainPlayers}}) {
    CHECK(consistency::Differences(host, *other) == domain);
    CHECK(each.Compare(host, *other, now += 10) == 0);
    CHECK(each.Compare(host, *other, now += 10) == domain);
    CHECK(each.Compare(host, *other, now += 10) == 0);
    CHECK(each.Compare(host, *other, now += 10) == 0); // within its cooldown
  }
  CHECK(consistency::Differences(host, count) == proto::kDomainNpcs);
}

TEST_CASE("notices: at most one per key and gap") {
  consistency::NoticeGate gate;
  CHECK(gate.Allow("resync", 0, 60'000'000));
  CHECK_FALSE(gate.Allow("resync", 1'000'000, 60'000'000));
  CHECK(gate.Allow("lost", 1'000'000, 60'000'000));
  CHECK(gate.Allow("resync", 61'000'000, 60'000'000));
  // Hours into a session as at its start.
  CHECK(gate.Allow("resync", 9'000'000'000, 60'000'000));
  CHECK_FALSE(gate.Allow("resync", 9'059'999'999, 60'000'000));
  CHECK(gate.Allow("resync", 9'060'000'000, 60'000'000));
}

TEST_CASE("a one-shot with an age limit is stamped once, and is as old here as when it was made") {
  const std::vector<proto::Message> aged{
      proto::PlayerHit{}, proto::PlayerHack{}, proto::NpcHack{},
      proto::NpcAction{}, proto::VehicleHit{}, proto::VehicleExit{},
      proto::NpcRam{},    proto::TrafficHit{}, proto::Crime{}};
  for (auto message : aged) {
    CAPTURE(proto::NameOf(message));
    REQUIRE(consistency::DealtAt(message));
    CHECK(*consistency::DealtAt(message) == 0);
    consistency::StampDealt(message, 5'000);
    consistency::StampDealt(message, 9'000); // a relay's: as it is
    CHECK(*consistency::DealtAt(message) == 5'000);
  }
  CHECK_FALSE(consistency::DealtAt(proto::NpcHit{}));
  // Made 3 s ago on the host's clock, 100 s ahead of ours.
  CHECK(consistency::DealtHereUs(147'000'000, 150'000'000, 50'000'000) == 47'000'000);
  // No time, or one ahead of our idea of the host's clock: now.
  CHECK(consistency::DealtHereUs(0, 150'000'000, 50'000'000) == 50'000'000);
  CHECK(consistency::DealtHereUs(151'000'000, 150'000'000, 50'000'000) == 50'000'000);
  // Older than our own clock counts (a machine just started), or as old: as
  // old as it goes, never 0 ("no time": the queues would take it for new).
  CHECK(consistency::DealtHereUs(1, 150'000'000, 50'000'000) == 1);
  CHECK(consistency::DealtHereUs(100'000'000, 150'000'000, 50'000'000) == 1);
}

TEST_CASE("stale time-sensitive events are dropped, the rest kept in order") {
  std::vector<consistency::Timed<int>> hits{{1, 100}, {2, 2'000'000}, {3, 2'900'000}};
  CHECK(consistency::DropStale(hits, 3'000'000, 1'500'000) == 1);
  REQUIRE(hits.size() == 2);
  CHECK(hits[0].value == 2);
  CHECK(hits[1].value == 3);
  // A stamp a little in the future (clock offsets) is young.
  hits.push_back({4, 3'100'000});
  CHECK(consistency::DropStale(hits, 3'000'000, 1'500'000) == 0);
}

TEST_CASE("a new session gets our seat and ride again only when they name no other player") {
  // Our own car, or on foot: ours in any session.
  CHECK(consistency::CarriesOver(proto::Seat{.vehicle = 0x1234, .seat = 7}));
  CHECK(consistency::CarriesOver(proto::Seat{}));
  // A copy of player 3's car: the next session's player 3 is someone else.
  CHECK_FALSE(consistency::CarriesOver(proto::Seat{.vehicle = 0x1234, .seat = 7, .owner = 3}));
  CHECK(consistency::CarriesOver(proto::Transit{.kind = proto::TransitKind::Ride, .vehicle = 9}));
  CHECK_FALSE(consistency::CarriesOver(
      proto::Transit{.kind = proto::TransitKind::Along, .vehicle = 9, .carrier = 2}));
}

TEST_CASE("faults never touch the handshake and never send a one-shot twice") {
  consistency::FaultyLink link;
  link.Set({.drop = 0.0, .dup = 1.0});
  CHECK(link.Decide(proto::Hello{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::Welcome{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::NpcHit{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::QuestReward{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::Journal{.snapshot = false}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::NpcSpawn{}) == consistency::FaultyLink::Action::Twice);
  CHECK(link.Decide(proto::Journal{.snapshot = true}) == consistency::FaultyLink::Action::Twice);
  link.Set({.drop = 1.0});
  CHECK(link.Decide(proto::Bye{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::NpcHit{}) == consistency::FaultyLink::Action::Drop);
  CHECK(link.Dropped() == 1);
  CHECK(consistency::IsOneShot(proto::PlayerHit{}));
  CHECK_FALSE(consistency::IsOneShot(proto::Appearance{}));
  // A shot at a V and its hit: doubling either would be a second shot.
  CHECK(consistency::IsOneShot(proto::NpcShotAt{}));
  CHECK(consistency::IsOneShot(proto::ShotHit{}));
  // A breach runs its daemons once; its answer is said once.
  CHECK(consistency::IsOneShot(proto::Breach{}));
  CHECK(consistency::IsOneShot(proto::BreachResult{}));
  // A race's join, seat and reward are acted on once.
  CHECK(consistency::IsOneShot(proto::Race{}));
  CHECK(consistency::IsOneShot(proto::LinkDecline{}));
  // A device's shot is fired once; its aim is state, and a break is for good.
  CHECK(consistency::IsOneShot(proto::DeviceFire{.kind = proto::DeviceFireKind::Shot}));
  CHECK_FALSE(consistency::IsOneShot(proto::DeviceFire{.kind = proto::DeviceFireKind::Aim}));
  CHECK_FALSE(consistency::IsOneShot(proto::Fracture{}));
  // A time skip's request, answers and result: each one counts.
  CHECK(consistency::IsOneShot(proto::TimeSkip{}));
  CHECK(consistency::IsOneShot(proto::TimeSkipVote{}));
  CHECK(consistency::IsOneShot(proto::TimeSkipResult{}));
  CHECK_FALSE(consistency::IsOneShot(proto::Activity{}));
  link.Set({.dup = 1.0});
  CHECK(link.Decide(proto::NpcShotAt{}) == consistency::FaultyLink::Action::Send);
  // A throw doubled is a second grenade; a defence doubled, a second stagger.
  CHECK(consistency::IsOneShot(proto::Throw{}));
  CHECK(consistency::IsOneShot(proto::ThrowEnd{}));
  CHECK(consistency::IsOneShot(proto::Defended{}));
  // A weak spot's share doubled breaks it sooner; a trace's end doubled, no harm, but once.
  CHECK(consistency::IsOneShot(proto::WeakSpotHit{}));
  CHECK(consistency::IsOneShot(proto::HackTraced{}));
  // A turret's refusal: its game lets go and says so once.
  CHECK(consistency::IsOneShot(proto::TurretBusy{}));
  // A hit a V took: shown once on its puppet.
  CHECK(consistency::IsOneShot(proto::HitTaken{}));
  CHECK(consistency::IsOneShot(proto::TrafficHack{}));
  CHECK_FALSE(consistency::IsOneShot(proto::Rules{}));
  CHECK(link.Decide(proto::Throw{}) == consistency::FaultyLink::Action::Send);
  CHECK(link.Decide(proto::Rules{}) == consistency::FaultyLink::Action::Twice);
}

TEST_CASE("the session's rules are part of the world digest") {
  const proto::World world{.revision = 1};
  const auto none = consistency::WorldDigest(world, std::nullopt, std::nullopt);
  const auto off = consistency::WorldDigest(world, std::nullopt, proto::Rules{});
  const auto on = consistency::WorldDigest(world, std::nullopt,
                                           proto::Rules{.flags = proto::kRuleFriendlyFire});
  CHECK(none != off);
  CHECK(off != on);
  CHECK(on == consistency::WorldDigest(world, std::nullopt,
                                       proto::Rules{.flags = proto::kRuleFriendlyFire}));
  // The level gap is a rule too.
  CHECK(off != consistency::WorldDigest(world, std::nullopt, proto::Rules{.levelGap = 0}));
}

namespace {
using test::NextPort;

bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 3s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline)
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  return finished;
}

// What a guest's game would show of the host's NPCs: the proxies its
// events spawn and remove. A spawn of one it shows already would be a
// duplicate proxy; a removal of one it never showed, an orphan event.
struct Game {
  std::set<proto::NpcId> proxies, corpses;
  int duplicateSpawns{}, strayGones{}, resyncs{}, worlds{};
  std::map<proto::PlayerId, int> looks;

  void See(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *spawn = std::get_if<events::HostNpcSpawn>(&event))
        duplicateSpawns += proxies.insert(spawn->spawn.npc).second ? 0 : 1;
      else if (const auto *gone = std::get_if<events::HostNpcGone>(&event)) {
        // Dead: a corpse until the host's goes (reason 0).
        const bool live = proxies.erase(gone->gone.npc) > 0;
        if (live && gone->gone.reason == 1)
          corpses.insert(gone->gone.npc);
        else if (!live && (gone->gone.reason == 1 || corpses.erase(gone->gone.npc) == 0))
          ++strayGones;
      } else if (std::holds_alternative<events::Resync>(event))
        ++resyncs;
      else if (std::holds_alternative<events::HostWorld>(event))
        ++worlds;
      else if (const auto *look = std::get_if<events::RemoteAppearance>(&event))
        ++looks[look->appearance.player];
    }
  }
};

std::set<proto::NpcId> Keys(const std::map<proto::NpcId, proto::NpcSpawn> &npcs) {
  std::set<proto::NpcId> out;
  for (const auto &[id, spawn] : npcs)
    out.insert(id);
  return out;
}

// Quick digests and resyncs: the same rules, scaled down.
constexpr Timing kQuick{.digest = 100ms, .resyncCooldown = 200ms};
} // namespace

TEST_CASE(
    "a guest that joins in a change of weather hears where it is now, not where it was said") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  // The host's game says its world every 10 s: the word kept for a newcomer
  // is as old as that (here 4 s, of a change of 40 s).
  host->SetWorld(
      {.weather = 0x77, .weatherFrom = 0x78, .weatherBlend = 40.f, .weatherProgress = 0.25f});
  Pump({host.get()}, [](std::size_t, const auto &) { return false; }, 4s);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  std::optional<proto::World> heard;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *world = std::get_if<events::HostWorld>(&event); world && i == 1 && !heard)
        heard = world->world;
    return heard.has_value();
  }));
  CHECK(heard->weatherFrom == 0x78);
  CHECK(heard->weatherProgress >= 0.34f);
  CHECK(heard->weatherProgress < 1.f);
}

TEST_CASE("a guest converges on the host's world although a third of what the host sends is lost") {
  // Lost and doubled on purpose: an NPC's word whose spawn was lost, a state twice.
  test::ExpectReferee({"ids.unknown-npc", "oneshot.seq-repeated", "digest.resync-loop"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  Game game;
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      game.See(events);
    return guest->IsJoined();
  }));
  // The guest's own sends are lossy too (its requests for a resync).
  guest->SetFaults({.drop = 0.2, .seed = 11});

  // A third of everything the host sends never leaves (even reliable
  // messages: as if a bug lost them), and a third of its state goes twice.
  host->SetFaults({.drop = 0.33, .dup = 0.33, .seed = 7});
  host->SetLocalAppearance({.body = proto::Body::Male, .look = {{1, 2}}});
  host->SetWorld({.gameTimeSeconds = 3600, .weather = 0x77});
  host->SendStory(proto::Journal{.snapshot = true, .entries = {{1, 2, 0}, {2, 3, 0}}});
  for (proto::NpcId npc = 1; npc <= 30; ++npc) {
    host->SendNpcSpawn({.npc = npc, .record = 100 + npc});
    host->SendNpcHealth({.npc = npc, .health = 1.f});
  }
  for (proto::NpcId npc = 1; npc <= 30; npc += 3)
    host->SendNpcGone({.npc = npc, .reason = 0});
  host->SendNpcHealth({.npc = 2, .health = 0.25f});
  host->SendStory(proto::Journal{.entries = {{3, 2, 1}}});
  host->SendStory(proto::Tracked{.hash = 3});
  host->SetWorld({.gameTimeSeconds = 7200, .weather = 0x78});

  // Lossy for a while, then clean: within a few digests the guest's copy
  // and what its game shows are the host's.
  Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          game.See(events);
        return false;
      },
      1500ms);
  host->SetFaults({});
  guest->SetFaults({});
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          game.See(events);
        return Keys(guest->SharedNpcs()) == Keys(host->SharedNpcs()) &&
               game.proxies == Keys(host->SharedNpcs()) && guest->Checks().Mismatches() > 0;
      },
      5s));
  // Settled: a few more digests find nothing to fix.
  const auto requests = guest->Checks().Requests();
  Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          game.See(events);
        return false;
      },
      600ms);
  CHECK(guest->Checks().Requests() == requests);
  CHECK(game.resyncs > 0);
  CHECK(game.duplicateSpawns == 0);
  CHECK(game.strayGones == 0);
  CHECK(game.proxies.size() == 20);
  CHECK(game.looks[1] == 1); // one look, applied once
}

TEST_CASE("state sent twice is applied once") {
  // Everything the host sends goes twice, on purpose.
  test::ExpectReferee({"oneshot.death-twice"});
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
  REQUIRE((host && a));
  Game game;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SetFaults({.dup = 1.0});
  host->SetWorld({.gameTimeSeconds = 60, .weather = 1});
  host->SetLocalAppearance({.look = {{1, 2}}});
  host->SendNpcSpawn({.npc = 5, .record = 1});
  host->SendNpcGone({.npc = 5, .reason = 1});
  host->SendNpcGone({.npc = 5, .reason = 0}); // the corpse goes, once
  Pump(
      {host.get(), a.get()},
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          game.See(events);
        return false;
      },
      500ms);
  CHECK(game.worlds == 1);
  CHECK(game.looks[1] == 1);
  CHECK(game.duplicateSpawns == 0);
  CHECK(game.strayGones == 0);
  CHECK(game.proxies.empty());
  CHECK(game.corpses.empty());
  CHECK(a->Checks().Requests() == 0); // nothing diverged
}

TEST_CASE("after the host's world is rebuilt, hits aimed at the old one are dropped") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kQuick);
  REQUIRE((host && a && b));
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return a->IsJoined() && b->IsJoined(); }));
  host->SendNpcSpawn({.npc = 1, .record = 1});
  REQUIRE(Pump({host.get(), a.get(), b.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().contains(1); }));

  // The host fast travels; a's hit left before a heard of it.
  host->BumpEpoch(proto::kEpochFastTravel);
  a->SendNpcHit({.npc = 1, .damage = 10.f});
  int hitsAtHost = 0;
  bool aSawEpoch = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events) {
      hitsAtHost += i == 0 && std::holds_alternative<events::NpcHitBy>(event);
      if (const auto *e = std::get_if<events::EpochChanged>(&event); e && i == 1)
        aSawEpoch = e->epoch.player == 1 && e->epoch.reason == proto::kEpochFastTravel;
    }
    return aSawEpoch && a->HostEpoch() == host->WorldEpoch() && host->Fenced() == 1;
  }));
  CHECK(hitsAtHost == 0);
  // Now a knows: its hits count again.
  Pump({host.get(), a.get(), b.get()}, [&](std::size_t, const auto &) { return false; }, 200ms);
  a->SendNpcHit({.npc = 1, .damage = 10.f});
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      hitsAtHost += i == 0 && std::holds_alternative<events::NpcHitBy>(event);
    return hitsAtHost == 1;
  }));

  // a's own world is rebuilt (its loading screen): the host and b hear it.
  a->BumpEpoch(proto::kEpochLoading);
  bool hostHeard = false, bHeard = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *e = std::get_if<events::EpochChanged>(&event);
          e && e->epoch.player == a->You()) {
        hostHeard |= i == 0;
        bHeard |= i == 2;
      }
    return hostHeard && bHeard;
  }));
}

TEST_CASE(
    "the host's V moved far by a quest: hits in flight are void, its NPCs and cars stay its") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 1, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().contains(1); }));

  host->BumpEpoch(proto::kEpochMoved);
  a->SendNpcHit({.npc = 1, .damage = 10.f});
  int hits = 0, gone = 0;
  const auto see = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      hits += i == 0 && std::holds_alternative<events::NpcHitBy>(event);
      gone += std::holds_alternative<events::HostNpcGone>(event) ||
              std::holds_alternative<events::NpcTake>(event);
    }
  };
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return a->HostEpoch() == host->WorldEpoch() && host->Fenced() == 1;
  }));
  CHECK(hits == 0);
  // The one that came along is still the host's, and is hit again.
  Pump(
      {host.get(), a.get()},
      [&](std::size_t i, const auto &events) {
        see(i, events);
        return false;
      },
      200ms);
  CHECK(gone == 0);
  CHECK(a->SharedNpcs().contains(1));
  a->SendNpcHit({.npc = 1, .damage = 10.f});
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    see(i, events);
    return hits == 1;
  }));
}

TEST_CASE("NPC states never bring back an NPC the guest does not know") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 1, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().contains(1); }));
  // NPC 2 was never announced (its spawn lost, or it left already).
  host->SendNpcStates({.npcs = {{.npc = 1}, {.npc = 2}}});
  std::optional<proto::NpcStates> states;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *s = std::get_if<events::HostNpcStates>(&event); s && i == 1)
        states = s->states;
    return states.has_value();
  }));
  REQUIRE(states->npcs.size() == 1);
  CHECK(states->npcs[0].npc == 1);
}

TEST_CASE("a guest that missed everything after its Welcome is healed by the digests") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  host->SetLocalAppearance({.look = {{1, 2}}});
  // Only the Welcome gets through: the roster, the host's epoch and its
  // look are lost.
  host->SetFaults({.drop = 1.0});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 200ms);
  CHECK(guest->HostEpoch() == 0);
  host->SetFaults({});
  bool sawHost = false, gotLook = false;
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        for (const auto &event : events)
          if (i == 1) {
            if (const auto *joined = std::get_if<events::PlayerJoined>(&event))
              sawHost |= joined->player.id == 1;
            gotLook |= std::holds_alternative<events::RemoteAppearance>(event);
          }
        return sawHost && gotLook;
      },
      3s));
  CHECK(guest->HostEpoch() == host->WorldEpoch());
}

TEST_CASE("a story resync converges when the host never said its world or activities") {
  // soak-host, 2026-12-05: a resync's empty HostWorld (and nodes, and
  // open-world activities) the host's game had never said made the guest's
  // record count them said, its story digest apart from the host's for good.
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));
  host->SendStory(proto::Journal{.snapshot = true, .entries = {{1, 2, 0}}});
  // A story change lost: the guest's digest differs and it asks a resync.
  host->SetFaults({.drop = 1.0});
  host->SendStory(proto::Tracked{.hash = 1});
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 50ms);
  host->SetFaults({});
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t, const auto &) {
        return guest->Checks().Requests() > 0 &&
               guest->LocalDigest().story == host->LocalDigest().story;
      },
      3s));
  // Settled: more digests find nothing to fix.
  const auto requests = guest->Checks().Requests();
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 600ms);
  CHECK(guest->Checks().Requests() == requests);
  CHECK(guest->LocalDigest().story == host->LocalDigest().story);
}

TEST_CASE(
    "the others' car lends, paints, summoned cars and degradations heal through the digests") {
  // Pass 6: these four were in no digest, so a copy lost other than through
  // a cooldown never healed (a partner refused a car it may drive, a car
  // painted or parked on one screen only, a degradation never shown).
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));
  const auto hostId = host->You();
  // Each change lost on its way: the guest's copy is what nobody said.
  host->SetFaults({.drop = 1.0});
  REQUIRE(host->SendCombat(proto::CarLend{.lend = proto::Lend::Never}));
  REQUIRE(host->SendCombat(
      proto::CarPaint{.vehicle = 9, .flags = proto::kPaintPrimary, .primaryR = 255}));
  REQUIRE(host->SendCombat(proto::OwnCar{.vehicle = 9, .position = {6.f, 0.f, 0.f}}));
  REQUIRE(host->SendCombat(proto::Degraded{.entries = {{.id = "workspots"}}}));
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 50ms);
  host->SetFaults({});
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t, const auto &) {
        return guest->Checks().Requests() > 0 && guest->CarLends().contains(hostId) &&
               guest->CarPaints().contains(hostId) && guest->OwnCars().contains(hostId) &&
               guest->Degradations().contains(hostId);
      },
      3s));
  CHECK(guest->CarLends().at(hostId).lend == proto::Lend::Never);
  CHECK(guest->CarPaints().at(hostId).primaryR == 255);
  CHECK(guest->OwnCars().at(hostId).vehicle == 9);
  CHECK(guest->Degradations().at(hostId).entries.front().id == "workspots");

  // Now each back to what is kept nowhere (stock paint, no car out, nothing
  // off), lost again: the resync says so, and the guest drops its copies.
  host->SetFaults({.drop = 1.0});
  REQUIRE(host->SendCombat(proto::CarLend{.lend = proto::Lend::Crew}));
  REQUIRE(host->SendCombat(proto::CarPaint{.vehicle = 9}));
  REQUIRE(host->SendCombat(proto::OwnCar{}));
  REQUIRE(host->SendCombat(proto::Degraded{}));
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 50ms);
  host->SetFaults({});
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t, const auto &) {
        return guest->CarLends().at(hostId).lend == proto::Lend::Crew &&
               guest->CarPaints().empty() && guest->OwnCars().empty() &&
               guest->Degradations().empty();
      },
      3s));
  // Settled: more digests find nothing to fix.
  const auto requests = guest->Checks().Requests();
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 600ms);
  CHECK(guest->Checks().Requests() == requests);
}

TEST_CASE("a guest whose game missed the host's word asks for it again and hears it anew") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kQuick);
  REQUIRE_MESSAGE(host, error);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kQuick);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t, const auto &) { return guest->IsJoined(); }));
  const auto difficultyHeard = [](const std::vector<SessionEvent> &events) {
    return std::ranges::any_of(events, [](const SessionEvent &event) {
      const auto *combat = std::get_if<events::Combat>(&event);
      return combat && std::holds_alternative<proto::Difficulty>(combat->message);
    });
  };
  REQUIRE(host->SendCombat(proto::Difficulty{.level = 2}));
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    return i == 1 && difficultyHeard(events);
  }));
  // The host saying it again changes nothing: a repeat is dropped.
  REQUIRE(host->SendCombat(proto::Difficulty{.level = 2}));
  CHECK_FALSE(Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) { return i == 1 && difficultyHeard(events); }, 300ms));
  // The game lost it (a queue was full): asked again, it comes back.
  bool resync = false;
  guest->AskResync(proto::kDomainWorld);
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      resync = resync || std::ranges::any_of(events, [](const SessionEvent &event) {
                 return std::holds_alternative<events::Resync>(event);
               });
    return i == 1 && difficultyHeard(events);
  }));
  CHECK(resync);
  // An NPC's level and the ledger's deaths are said once too: lost by the
  // game, they come back the same way (before, only the difficulty did).
  host->SendNpcSpawn({.npc = 1, .record = 5});
  host->SendCombat(proto::NpcLevel{.npc = 1, .level = 12.f, .health = 1.f});
  const auto levelHeard = [](const std::vector<SessionEvent> &events) {
    return std::ranges::any_of(events, [](const SessionEvent &event) {
      const auto *combat = std::get_if<events::Combat>(&event);
      return combat && std::holds_alternative<proto::NpcLevel>(combat->message);
    });
  };
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t i, const auto &events) { return i == 1 && levelHeard(events); }));
  // (Past the host's pace of one resync per guest each half cooldown.)
  Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) { return false; }, 150ms);
  guest->AskResync(proto::kDomainNpcs);
  CHECK(Pump({host.get(), guest.get()},
             [&](std::size_t i, const auto &events) { return i == 1 && levelHeard(events); }));
  // The world too (a load of the guest's: its clock and weather are its
  // save's): heard again at the resync, not 10 s later at the next World.
  const auto worldHeard = [](const std::vector<SessionEvent> &events) {
    return std::ranges::any_of(events, [](const SessionEvent &event) {
      return std::holds_alternative<events::HostWorld>(event);
    });
  };
  host->SetWorld({.gameTimeSeconds = 3600});
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t i, const auto &events) { return i == 1 && worldHeard(events); }));
  // (Past the host's pace again.)
  Pump({host.get(), guest.get()}, [](std::size_t, const auto &) { return false; }, 150ms);
  guest->AskResync(proto::kDomainWorld);
  REQUIRE(Pump({host.get(), guest.get()},
               [&](std::size_t i, const auto &events) { return i == 1 && worldHeard(events); }));
  // The host asks nobody.
  host->AskResync(proto::kDomainWorld);
}

TEST_CASE("a resync asked inside the host's cooldown is answered when it ends, not dropped") {
  // sim-fuzz --players 4, seeds 607043 and 607099: a guest's save load asked
  // for the players' domain 1.5 s after a digest's ask for the NPCs'; the
  // host dropped it (one resync per guest each half cooldown), and the
  // guest, which forgets the others' word in what it asks for, kept no copy
  // of the others' car lending and paint, which no digest heals.
  constexpr Timing kCooled{.digest = 100ms, .resyncCooldown = 1s};
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kCooled);
  REQUIRE_MESSAGE(host, error);
  REQUIRE(host->SendCombat(proto::CarLend{.lend = proto::Lend::WithOwner}));
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", port, error, kCooled);
  REQUIRE_MESSAGE(guest, error);
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t, const auto &) {
    return guest->IsJoined() && guest->CarLends().contains(host->You());
  }));
  int answers = 0;
  const auto count = [&](std::size_t i, const std::vector<SessionEvent> &events) {
    if (i == 0)
      answers += static_cast<int>(std::ranges::count_if(events, [](const SessionEvent &event) {
        return std::holds_alternative<events::Resync>(event);
      }));
  };
  guest->AskResync(proto::kDomainNpcs);
  REQUIRE(Pump({host.get(), guest.get()}, [&](std::size_t i, const auto &events) {
    count(i, events);
    return answers == 1;
  }));
  // At once again (a save load of the guest's): its copy of the host's
  // lending goes, to be heard anew...
  guest->AskResync(proto::kDomainPlayers);
  CHECK_FALSE(guest->CarLends().contains(host->You()));
  // ...in the host's answer once its half cooldown (500 ms) is over.
  CHECK(Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        count(i, events);
        return guest->CarLends().contains(host->You());
      },
      2s));
  CHECK(answers == 2);
  REQUIRE(guest->CarLends().contains(host->You()));
  CHECK(guest->CarLends().at(host->You()).lend == proto::Lend::WithOwner);
  // Nothing more owed: no third answer.
  Pump(
      {host.get(), guest.get()},
      [&](std::size_t i, const auto &events) {
        count(i, events);
        return false;
      },
      700ms);
  CHECK(answers == 2);
}
