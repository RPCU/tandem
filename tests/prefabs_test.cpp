// The host's quest prefabs in a guest's world and every player's story
// gates, without the game (docs/architecture/story.md, "Quest prefabs",
// "Story gates"): the guest's mirror (what it turns on, and the only ones it
// turns off), the gates' rules, the record, and both messages through real
// endpoints over loopback UDP (a late joiner, a change, the explicit none of
// a resync, a guest's gates passed on and never sent back to it).

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/movement.hpp"
#include "tandem/prefabs.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <map>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};
constexpr std::uint64_t kKonpeki = 0x1001, kAllFoods = 0x1002, kOwn = 0x1003;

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

// A guest's world as the plugin sees it: each prefab's mode, and which our
// own quests hold.
struct World {
  std::map<std::uint64_t, bool> on;
  std::set<std::uint64_t> held;
  prefabs::Local operator()(std::uint64_t prefab) const {
    const auto it = on.find(prefab);
    return {.on = it != on.end() && it->second, .held = held.contains(prefab)};
  }
  void Apply(const std::vector<prefabs::Step> &steps) {
    for (const auto &step : steps)
      on[step.prefab] = step.on;
  }
};

const proto::WorldPrefabs *PrefabsIn(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (const auto *story = std::get_if<events::Story>(&event))
      if (const auto *set = std::get_if<proto::WorldPrefabs>(&story->message))
        return set;
  return nullptr;
}

const proto::StoryGates *GatesIn(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (const auto *story = std::get_if<events::Story>(&event))
      if (const auto *gates = std::get_if<proto::StoryGates>(&story->message))
        return gates;
  return nullptr;
}
} // namespace

TEST_CASE("a guest's mirror turns the host's prefabs on, and only its own off") {
  World world;
  world.on[kOwn] = true; // our own quest's interior, on before the session
  world.held.insert(kOwn);
  prefabs::Mirror mirror;
  const auto query = [&](std::uint64_t prefab) { return world(prefab); };

  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki, kAllFoods, kOwn}});
  auto steps = mirror.Update(true, query);
  CHECK(steps == std::vector<prefabs::Step>{{kKonpeki, true}, {kAllFoods, true}});
  world.Apply(steps);
  CHECK(mirror.Ours() == std::set<std::uint64_t>{kKonpeki, kAllFoods});
  // Nothing to do again.
  CHECK(mirror.Update(true, query).empty());

  // The host's quest moves on: All Foods goes; ours, so off here too.
  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki, kOwn}});
  steps = mirror.Update(true, query);
  CHECK(steps == std::vector<prefabs::Step>{{kAllFoods, false}});
  world.Apply(steps);

  // Our own quest turned Konpeki off (its phase ended): on again, counted.
  world.on[kKonpeki] = false;
  steps = mirror.Update(true, query);
  CHECK(steps == std::vector<prefabs::Step>{{kKonpeki, true}});
  world.Apply(steps);
  CHECK(mirror.Reapplied() == 1);

  // Apart: ours off, our own quest's interior stays.
  steps = mirror.Update(false, query);
  CHECK(steps == std::vector<prefabs::Step>{{kKonpeki, false}});
  world.Apply(steps);
  CHECK(world.on[kOwn]);
  CHECK(mirror.Ours().empty());

  // Grouped again: back on. Then our own quest asks for it too: no longer
  // ours, and the leave leaves it on.
  world.Apply(mirror.Update(true, query));
  CHECK(world.on[kKonpeki]);
  world.held.insert(kKonpeki);
  CHECK(mirror.Update(true, query).empty());
  CHECK(mirror.Ours().empty());
  CHECK(mirror.Lift(query).empty());
  CHECK(world.on[kKonpeki]);
  CHECK(mirror.HostSet().empty());

  // A leave with ours on turns them off; the host's set is forgotten.
  prefabs::Mirror leaving;
  leaving.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kAllFoods}});
  world.Apply(leaving.Update(true, query));
  CHECK(world.on[kAllFoods]);
  steps = leaving.Lift(query);
  CHECK(steps == std::vector<prefabs::Step>{{kAllFoods, false}});
  CHECK(leaving.Update(true, query).empty());
}

TEST_CASE("a guest's leave turns its prefabs off whatever its read of their mode") {
  World world;
  prefabs::Mirror mirror;
  const auto query = [&](std::uint64_t prefab) { return world(prefab); };
  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki, kAllFoods}});
  world.Apply(mirror.Update(true, query));
  // Read as off at the leave (or not read at all): turned off all the same;
  // one our own quest holds now stays its own.
  world.on[kKonpeki] = false;
  world.held.insert(kAllFoods);
  CHECK(mirror.Lift(query) == std::vector<prefabs::Step>{{kKonpeki, false}});
  CHECK(mirror.Ours().empty());
}

TEST_CASE("our own story's prefabs the host's world lacks go, and come back with our world") {
  World world;
  world.on[kOwn] = world.on[kKonpeki] = true; // our own frozen story holds both
  world.held = {kOwn, kKonpeki};
  prefabs::Mirror mirror;
  const auto query = [&](std::uint64_t prefab) { return world(prefab); };
  const std::vector<std::uint64_t> own{kKonpeki, kOwn};
  const auto ours = [&] {
    std::vector<std::uint64_t> on;
    for (const auto prefab : own)
      if (world.on[prefab])
        on.push_back(prefab);
    return on;
  };
  // The host has not said its set: nothing of ours goes.
  CHECK(mirror.Update(true, query, ours()).empty());
  // The host has Konpeki on, not ours: ours goes, Konpeki stays.
  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki}});
  // Away from the host our V may stand in it: none given, none off.
  CHECK(mirror.Update(true, query).empty());
  auto steps = mirror.Update(true, query, ours());
  CHECK(steps == std::vector<prefabs::Step>{{kOwn, false}});
  world.Apply(steps);
  CHECK(mirror.Put() == std::set<std::uint64_t>{kOwn});
  // Once, and it stays off as we part from the host's V.
  CHECK(mirror.Update(true, query, ours()).empty());
  CHECK(mirror.Update(true, query).empty());
  // The host comes to it: on again, our own quest's as before.
  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki, kOwn}});
  steps = mirror.Update(true, query, ours());
  CHECK(steps == std::vector<prefabs::Step>{{kOwn, true}});
  world.Apply(steps);
  CHECK(mirror.Put().empty());
  CHECK(mirror.Ours().empty());
  // The host leaves both behind (an empty set is a word too).
  mirror.Host(proto::WorldPrefabs{.player = 1});
  steps = mirror.Update(true, query, ours());
  CHECK(steps == std::vector<prefabs::Step>{{kKonpeki, false}, {kOwn, false}});
  world.Apply(steps);
  // The leave in place: our story's own world again; one our quest let go of
  // meanwhile stays off.
  world.held.erase(kKonpeki);
  CHECK(mirror.Lift(query) == std::vector<prefabs::Step>{{kOwn, true}});
  CHECK(mirror.Put().empty());

  // A set at the bound may be cut: what it lacks is not turned off.
  World other;
  other.on[1] = true;
  other.held = {1};
  prefabs::Mirror full;
  proto::WorldPrefabs most{.player = 1};
  for (std::uint64_t i = 0; i < proto::kMaxWorldPrefabs; ++i)
    most.prefabs.push_back(0x1000 + i);
  full.Host(most);
  const auto many = full.Update(true, [&](std::uint64_t p) { return other(p); }, {1});
  CHECK(many.size() == proto::kMaxWorldPrefabs);
  CHECK(std::ranges::all_of(many, &prefabs::Step::on));
}

TEST_CASE("a guest's load inside the session: nothing ours, the host's set on again") {
  World world;
  prefabs::Mirror mirror;
  const auto query = [&](std::uint64_t prefab) { return world(prefab); };
  mirror.Host(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki, kAllFoods}});
  world.Apply(mirror.Update(true, query));
  CHECK(mirror.Ours().size() == 2);
  // The save loaded has Konpeki on for its own quest, All Foods off: the
  // world before's changes are gone with it.
  World loaded;
  loaded.on[kKonpeki] = true;
  const auto now = [&](std::uint64_t prefab) { return loaded(prefab); };
  mirror.Reload();
  CHECK(mirror.Ours().empty());
  CHECK(mirror.HostSet().size() == 2);
  // The host's set again, without the host saying it again; Konpeki is the
  // save's own, never ours, so the leave leaves it on.
  CHECK(mirror.Update(true, now) == std::vector<prefabs::Step>{{kAllFoods, true}});
  loaded.Apply({{kAllFoods, true}});
  CHECK(mirror.Lift(now) == std::vector<prefabs::Step>{{kAllFoods, false}});
}

TEST_CASE("story gates: behind at the join, met in play once per crossing") {
  using gates::Gate;
  constexpr std::uint8_t open = proto::kGateWatsonOpen | proto::kGateDogtownOpen;
  // The host further: both gates behind for a guest in Act 1.
  CHECK(gates::Behind(open, proto::kGateInWatson) ==
        std::vector<Gate>{Gate::Watson, Gate::Dogtown});
  CHECK(gates::Behind(open, proto::kGateWatsonOpen) == std::vector<Gate>{Gate::Dogtown});
  CHECK(gates::Behind(proto::kGateWatsonOpen, open).empty()); // the guest further: nothing
  CHECK(gates::Behind(0, 0).empty());

  // Watson: the guest locked in, the host just out, 100 m away.
  const std::uint8_t hostOut = open, guestIn = proto::kGateInWatson;
  CHECK(gates::Met(hostOut, guestIn, true, 100.f) == Gate::Watson);
  CHECK_FALSE(gates::Met(hostOut, guestIn, true, 400.f).has_value()); // too far: not at the barrier
  CHECK_FALSE(gates::Met(hostOut, guestIn, false, 10.f).has_value()); // the host not drawn
  CHECK_FALSE(
      gates::Met(open | proto::kGateInWatson, guestIn, true, 10.f).has_value()); // both in Watson
  CHECK_FALSE(
      gates::Met(hostOut, guestIn | proto::kGateWatsonOpen, true, 10.f).has_value()); // lifted
  // Dogtown: the guest outside its closed gate, the host inside.
  const std::uint8_t guestOut = proto::kGateWatsonOpen;
  CHECK(gates::Met(open | proto::kGateInDogtown, guestOut, true, 50.f) == Gate::Dogtown);
  CHECK_FALSE(gates::Met(open, guestOut, true, 50.f).has_value()); // the host outside too

  gates::Watcher watcher;
  CHECK(watcher.Update(hostOut, guestIn, true, 100.f) == Gate::Watson);
  CHECK_FALSE(watcher.Update(hostOut, guestIn, true, 120.f).has_value());
  // Walking off and back is the same crossing.
  CHECK_FALSE(watcher.Update(hostOut, guestIn, true, 600.f).has_value());
  CHECK_FALSE(watcher.Update(hostOut, guestIn, true, 100.f).has_value());
  // The host back in Watson, out again: told again.
  CHECK_FALSE(watcher.Update(hostOut | proto::kGateInWatson, guestIn, true, 5.f).has_value());
  CHECK(watcher.Update(hostOut, guestIn, true, 100.f) == Gate::Watson);
}

TEST_CASE("the story record keeps the host's prefabs and every player's gates for joiners") {
  story::Record record;
  const auto none = record.Digest();
  CHECK(record.Note(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki}}));
  CHECK_FALSE(record.Note(proto::WorldPrefabs{.player = 1, .prefabs = {kKonpeki}}));
  CHECK(record.PrefabsOn());
  const auto with = record.Digest();
  CHECK(with != none);
  CHECK(record.Note(proto::StoryGates{.player = 2, .flags = proto::kGateInWatson}));
  CHECK_FALSE(record.Note(proto::StoryGates{.player = 2, .flags = proto::kGateInWatson}));
  CHECK(record.Digest() == with); // a player's own word: not the host's world
  const auto joiner = record.ForJoiner();
  REQUIRE(joiner.size() == 2);
  CHECK(std::get<proto::WorldPrefabs>(joiner[0]).prefabs == std::vector<std::uint64_t>{kKonpeki});
  CHECK(std::get<proto::StoryGates>(joiner[1]).player == 2);
  record.Forget(2, 1);
  CHECK_FALSE(record.GatesOf(2).has_value());
  CHECK(record.Note(proto::WorldPrefabs{.player = 1}));
  CHECK_FALSE(record.PrefabsOn());
  CHECK(record.ForJoiner().empty());
  CHECK(record.Digest() == none);
}

TEST_CASE("the story record keeps the host's objectives for joiners") {
  story::Record record;
  const auto none = record.Digest();
  CHECK(record.ForJoiner().empty());
  // The first word, an empty set too, is news and is said to a joiner.
  CHECK(record.Note(proto::QuestObjectives{.player = 1}));
  CHECK_FALSE(record.Note(proto::QuestObjectives{.player = 1}));
  CHECK(record.ForJoiner().size() == 1);
  const auto empty = record.Digest();
  CHECK(empty != none);
  CHECK(record.Note(proto::QuestObjectives{.player = 1, .counters = {{5, 2}}}));
  const auto counted = record.Digest();
  CHECK(counted != empty);
  // A pin's place moves too often for the digest: its objective and NPC count.
  proto::QuestObjectives pinned{.player = 1, .counters = {{5, 2}}, .pins = {{.objective = 5}}};
  CHECK(record.Note(pinned));
  const auto withPin = record.Digest();
  CHECK(withPin != counted);
  pinned.pins[0].position.x = 40.f;
  CHECK(record.Note(pinned));
  CHECK(record.Digest() == withPin);
  const auto joiner = record.ForJoiner();
  REQUIRE(joiner.size() == 1);
  CHECK(std::get<proto::QuestObjectives>(joiner[0]) == pinned);
}

TEST_CASE("world prefabs and story gates through the endpoints") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));

  // Unsorted, a repeat and a zero inside: the guest hears one sorted set,
  // stamped with the host. A guest cannot speak for the host's world.
  host->SendStory(proto::WorldPrefabs{.player = 9, .prefabs = {kAllFoods, kKonpeki, 0, kAllFoods}});
  a->SendStory(proto::WorldPrefabs{.prefabs = {kOwn}});
  std::optional<proto::WorldPrefabs> heard;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1) {
      if (const auto *set = PrefabsIn(events))
        heard = *set;
    } else if (PrefabsIn(events)) {
      ++hostHeard;
    }
    return heard.has_value();
  }));
  CHECK(heard->player == 1);
  CHECK(heard->prefabs == std::vector<std::uint64_t>{kKonpeki, kAllFoods});
  CHECK(hostHeard == 0);

  // The guest's gates reach the host, stamped; never back to the guest.
  a->SendStory(proto::StoryGates{.player = 7, .flags = proto::kGateInWatson});
  std::optional<proto::StoryGates> atHost;
  bool backAtA = false;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 0) {
      if (const auto *gates = GatesIn(events))
        atHost = *gates;
    } else if (GatesIn(events)) {
      backAtA = true;
    }
    return atHost.has_value();
  }));
  CHECK(atHost->player == a->You());
  CHECK(atHost->flags == proto::kGateInWatson);
  // The host's own gates go to the guest.
  host->SendStory(proto::StoryGates{.flags = proto::kGateWatsonOpen | proto::kGateDogtownOpen});

  // The guest's own gig under way: stamped, for the host's player.
  a->SendStory(proto::OwnGig{.player = 7, .quest = 42, .goesOn = 1});
  std::optional<proto::OwnGig> gig;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    for (const auto &event : events)
      if (const auto *story = std::get_if<events::Story>(&event); story && i == 0)
        if (const auto *said = std::get_if<proto::OwnGig>(&story->message))
          gig = *said;
    return gig.has_value();
  }));
  CHECK(*gig == proto::OwnGig{.player = a->You(), .quest = 42, .goesOn = 1});

  // A late joiner gets the host's prefabs, the host's gates and a's.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  std::optional<proto::WorldPrefabs> atB;
  std::map<proto::PlayerId, std::uint8_t> gatesAtB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1 && GatesIn(events) && GatesIn(events)->player == a->You())
      backAtA = true;
    if (i == 2) {
      if (const auto *set = PrefabsIn(events))
        atB = *set;
      for (const auto &event : events)
        if (const auto *story = std::get_if<events::Story>(&event))
          if (const auto *gates = std::get_if<proto::StoryGates>(&story->message))
            gatesAtB[gates->player] = gates->flags;
    }
    return atB.has_value() && gatesAtB.size() == 2;
  }));
  CHECK(atB->prefabs == std::vector<std::uint64_t>{kKonpeki, kAllFoods});
  CHECK(gatesAtB[1] == (proto::kGateWatsonOpen | proto::kGateDogtownOpen));
  CHECK(gatesAtB[a->You()] == proto::kGateInWatson);
  CHECK_FALSE(backAtA);

  // The host's quest moves on: none, for everyone.
  host->SendStory(proto::WorldPrefabs{});
  bool emptyAtA = false, emptyAtB = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (const auto *set = PrefabsIn(events); set && set->prefabs.empty()) {
      if (i == 1)
        emptyAtA = true;
      if (i == 2)
        emptyAtB = true;
    }
    return emptyAtA && emptyAtB;
  }));
}

TEST_CASE("gates: a guest left on the closed side of its own story goes back to its open side") {
  using namespace tandem::gates;
  const std::uint8_t watsonClosed = proto::kGateDogtownOpen; // lockdown on, Dogtown open
  const std::uint8_t dogtownClosed = proto::kGateWatsonOpen; // Dogtown shut
  // In Dogtown (ridden in with the host) while our story has its gate shut.
  CHECK(Stranded(dogtownClosed | proto::kGateInDogtown, false, true) == Strand::Gate);
  // Out of Watson while our lockdown holds.
  CHECK(Stranded(watsonClosed, false, true) == Strand::Gate);
  CHECK(Stranded(watsonClosed | proto::kGateInWatson, false, true) == Strand::None);
  // Where its own story had it at the join (a prologue, the Heist: out of
  // Watson under its own lockdown) it is not stranded; having crossed a
  // gate since, it is.
  const Spot outside{.x = 1, .y = 2, .z = 3, .inWatson = false, .inDogtown = false};
  CHECK(Stranded(watsonClosed, false, true, outside) == Strand::None);
  CHECK(Stranded(dogtownClosed | proto::kGateInDogtown, false, true, outside) == Strand::Gate);
  const Spot inside{.x = 1, .y = 2, .z = 3, .inWatson = true, .inDogtown = false};
  CHECK(Stranded(watsonClosed, false, true, inside) == Strand::Gate);
  // (The prefab's drop strands it wherever it joined from.)
  CHECK(Stranded(watsonClosed, true, false, outside) == Strand::Prefab);
  // A host's prefab dropped under our V: no ground where it stood.
  const std::uint8_t open = proto::kGateWatsonOpen | proto::kGateDogtownOpen;
  CHECK(Stranded(open, true, false) == Strand::Prefab);
  CHECK(Stranded(open, true, true) == Strand::None);
  // Ground is traced, or our V's own movement says it: the trace missed the
  // test field V stood on (prefabs-guest 2026-12-27). In the air, in a car
  // or not read: the trace's to say.
  namespace movement = tandem::movement;
  using movement::Detailed;
  const auto stands = movement::Pack({.known = true, .detailed = Detailed::Stand});
  const auto falls = movement::Pack({.known = true, .detailed = Detailed::Fall});
  CHECK(Grounded(false, stands));
  CHECK(Grounded(false, movement::Pack({.known = true, .swim = movement::Swim::Surface})));
  CHECK_FALSE(Grounded(false, falls));
  CHECK_FALSE(Grounded(false, movement::Pack({.known = true, .workspot = true})));
  CHECK_FALSE(Grounded(false, movement::Pack({.known = true})));
  CHECK_FALSE(Grounded(false, 0));
  CHECK(Grounded(true, falls));
  CHECK(Stranded(open, true, Grounded(false, stands)) == Strand::None);
  CHECK(Stranded(open, true, Grounded(false, falls)) == Strand::Prefab);
  CHECK(Stranded(open, false, false) == Strand::None); // falling, but nothing of ours lifted
  // Back where it joined from, when that is on its open side.
  const Spot joined{.x = 100, .y = 0, .z = 10, .inWatson = false, .inDogtown = false};
  const Spot inDogtown{.x = 5, .y = 0, .z = 0, .inWatson = false, .inDogtown = true};
  const Spot near{.x = 20, .y = 0, .z = 0, .inWatson = false, .inDogtown = false};
  const Spot far{.x = 900, .y = 0, .z = 0, .inWatson = false, .inDogtown = false};
  const Spot at{.x = 0, .y = 0, .z = 0, .inWatson = false, .inDogtown = true};
  CHECK(Back(dogtownClosed, joined, {inDogtown, near, far}, at) == joined);
  // No join spot kept (a crash, an old session): the nearest point open to
  // its story, never one behind its own gate.
  CHECK(Back(dogtownClosed, std::nullopt, {inDogtown, far, near}, at) == near);
  // A join spot behind a gate its story keeps shut is still where its own
  // story had it: there, not a point.
  CHECK(Back(dogtownClosed, inDogtown, {far}, at) == inDogtown);
  CHECK_FALSE(Back(dogtownClosed, std::nullopt, {inDogtown}, at).has_value());
}

TEST_CASE("the story record keeps the host's story mark for joiners") {
  story::Record record;
  const auto none = record.Digest();
  CHECK(record.Note(proto::StoryProgress{.player = 1, .mainDone = 4}));
  CHECK_FALSE(record.Note(proto::StoryProgress{.player = 1, .mainDone = 4}));
  const auto four = record.Digest();
  CHECK(four != none);
  CHECK(record.Note(
      proto::StoryProgress{.player = 1, .mainDone = 4, .flags = proto::kProgressEnding}));
  CHECK(record.Digest() != four);
  const auto joiner = record.ForJoiner();
  REQUIRE(joiner.size() == 1);
  CHECK(std::get<proto::StoryProgress>(joiner[0]).flags == proto::kProgressEnding);
}
