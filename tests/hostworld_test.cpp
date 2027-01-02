// The host's world on a guest, without the game (docs/architecture/story.md,
// "The host's world"): the catalogue's classification (the gates' facts in,
// a V's own facts out), the host's reader, the guest's overlay (what it sets,
// what it switches, what it noted of its own world before), the story
// record and the message through real endpoints over loopback UDP (stamped,
// sorted, a late joiner, never from a guest).

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/hostworld.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <functional>
#include <optional>
#include <string>

using namespace std::chrono_literals;
using namespace tandem;
using namespace tandem::hostworld;

namespace {
using test::NextPort;

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};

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

const proto::HostWorld *WorldIn(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (const auto *story = std::get_if<events::Story>(&event))
      if (const auto *world = std::get_if<proto::HostWorld>(&story->message))
        return world;
  return nullptr;
}

const proto::HostWorldNodes *NodesIn(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (const auto *story = std::get_if<events::Story>(&event))
      if (const auto *nodes = std::get_if<proto::HostWorldNodes>(&story->message))
        return nodes;
  return nullptr;
}

std::uint16_t Fact(std::string_view name) {
  const auto index = FactIndex(name);
  REQUIRE(index.has_value());
  return *index;
}

// An entry of the catalogue that names phases, and one that names none.
std::uint16_t EntryWithPhases(bool phases) {
  const auto entries = Entries();
  for (std::size_t i = 0; i < entries.size(); ++i)
    if (PhasesOf(entries[i]).empty() != phases)
      return static_cast<std::uint16_t>(i);
  FAIL("no such entry");
  return 0;
}

std::uint16_t NodeAt(std::string_view ref) {
  const auto nodes = Nodes();
  const auto it = std::ranges::find(nodes, ref);
  REQUIRE(it != nodes.end());
  return static_cast<std::uint16_t>(it - nodes.begin());
}

std::uint16_t VariantAt(std::string_view prefab, std::string_view name) {
  const auto variants = Variants();
  const auto it = std::ranges::find_if(variants, [&](const Variant &variant) {
    return variant.name == name && Prefabs()[variant.prefab] == prefab;
  });
  REQUIRE(it != variants.end());
  return static_cast<std::uint16_t>(it - variants.begin());
}
} // namespace

TEST_CASE("host world: the catalogue holds the gates and the city, not a V's own") {
  // The Watson lockdown (the roadblocks' fact), Dogtown's gate, the acts;
  // the gates of Dogtown's router, ep1_open_world (story::Router, its gates
  // found by the tool's rule): ep1_active (its vendors, encounters, sandbox
  // activities) and ep1_side_content (Mr. Hands' gigs, the rest);
  // ep1_installed, its third, is the install's own, below.
  for (const auto *name : {"watson_prolog_lock", "ep1_side_content", "q304_block_dogtown_gate",
                           "q101_done", "q005_done", "ep1_active"})
    CHECK_MESSAGE(FactIndex(name).has_value(), name);
  // Every catalogue fact passes the rule core keeps of the tool's.
  for (const auto fact : Facts())
    CHECK_MESSAGE(!IsVsOwn(fact), std::string(fact));
  // A V's, an install's or a save's own: never the host's world.
  for (const auto *name : {"q000_corpo_background", "q000_street_kid_male", "johnny_default_on",
                           "wanted_level", "holo_setup_active", "codex_songbird", "ep1_standalone",
                           "ep1_installed", "IconicReworkCompleted", "game_was_loaded", "CYB-12345",
                           "tutorial_ripperdoc_eyes_passed"}) {
    CHECK_MESSAGE(IsVsOwn(name), name);
    CHECK_FALSE(FactIndex(name).has_value());
  }
  CHECK_FALSE(IsVsOwn("q101_done"));
  // Bounded, and the catalogue's hash is stable within a build.
  CHECK(Facts().size() > 300);
  CHECK(Facts().size() <= proto::kMaxHostWorldFacts);
  CHECK(Entries().size() > 4000);
  CHECK(Entries().size() <= proto::kMaxHostWorldEntries);
  CHECK(CatalogueHash() == CatalogueHash());
  CHECK(CatalogueHash() != 0);
}

TEST_CASE("host world: an entry of our own story's goes at once, one the host had waits unseen") {
  Overlay overlay;
  const auto ours = EntryWithPhases(false), theirs = EntryWithPhases(true);
  REQUIRE(overlay.Host(
      proto::HostWorld{.player = 1, .catalogue = CatalogueHash(), .entries = {{.index = theirs}}}));
  CHECK(overlay.WantEntry(ours, true) == Act::Deactivate);
  CHECK(overlay.GoesNow(ours, true, 2, 3.f, true));        // before our V's eyes
  CHECK_FALSE(overlay.GoesNow(ours, false, 2, 3.f, true)); // apart: the host may only not find it
  CHECK(overlay.GoesNow(ours, false, 1, 60.f, false));
  // The host's story moves its own on: never vanishing in our picture.
  REQUIRE(overlay.Host(proto::HostWorld{.player = 1, .catalogue = CatalogueHash()}));
  CHECK(overlay.WantEntry(theirs, true) == Act::Deactivate);
  CHECK_FALSE(overlay.GoesNow(theirs, true, 1, 3.f, true));
  CHECK_FALSE(overlay.GoesNow(theirs, true, 1, 10.f, false));
  CHECK(overlay.GoesNow(theirs, true, 1, 60.f, false));
  CHECK(overlay.GoesNow(theirs, true, 0, -1.f, false));
}

TEST_CASE("host world: a spawner of one NPC or car is only ever switched off") {
  const auto entries = Entries();
  const auto it = std::ranges::find_if(entries, &Entry::spawner);
  REQUIRE(it != entries.end());
  CHECK(std::ranges::count_if(entries, &Entry::spawner) == 735);
  CHECK(it->entry == "None");
  const auto index = static_cast<std::uint16_t>(it - entries.begin());
  Overlay overlay;
  REQUIRE(overlay.Host(proto::HostWorld{.player = 1, .catalogue = CatalogueHash()}));
  CHECK(overlay.WantEntry(index, true) == Act::Deactivate);
  REQUIRE(overlay.Host(
      proto::HostWorld{.player = 1, .catalogue = CatalogueHash(), .entries = {{.index = index}}}));
  CHECK(overlay.WantEntry(index, false) == Act::None); // the host's is shown as its proxy
  CHECK(overlay.WantEntry(index, true) == Act::None);
}

TEST_CASE("host world: an entry's phases, by name and index") {
  const Entry entry{.ref = "#x", .entry = "e", .phases = "day|night|None"};
  CHECK(PhasesOf(entry) == std::vector<std::string_view>{"day", "night", "None"});
  CHECK(PhaseIndex(entry, "day") == 1);
  CHECK(PhaseIndex(entry, "night") == 2);
  CHECK(PhaseIndex(entry, "dusk") == 0);
  CHECK(PhaseIndex(entry, "None") == 0);
  CHECK(PhaseIndex(entry, "") == 0);
  CHECK(PhasesOf(Entry{.ref = "#x", .entry = "e", .phases = ""}).empty());
}

TEST_CASE("host world: the host's reader says the whole state when it changes") {
  Reader reader;
  CHECK_FALSE(reader.Changed());
  const auto lock = Fact("watson_prolog_lock"), gate = Fact("ep1_side_content");
  reader.Fact(lock, 0); // a fact at 0 is no change
  CHECK_FALSE(reader.Changed());
  reader.Fact(gate, 1);
  reader.Fact(lock, 2);
  const auto named = EntryWithPhases(true), plain = EntryWithPhases(false);
  const auto phase = PhasesOf(Entries()[named]).front();
  reader.Entry(named, true, phase);
  reader.Entry(plain, true, "");
  reader.Entry(9999 + static_cast<std::uint16_t>(Entries().size()), true, ""); // out of range
  REQUIRE(reader.Changed());
  auto world = reader.Take();
  CHECK_FALSE(reader.Changed());
  CHECK(world.catalogue == CatalogueHash());
  REQUIRE(world.facts.size() == 2);
  CHECK(std::ranges::is_sorted(world.facts, {}, &proto::HostWorldFact::index));
  CHECK(std::ranges::is_sorted(world.entries, {}, &proto::HostWorldEntry::index));
  CHECK(world.entries.size() == 2);
  for (const auto &entry : world.entries)
    CHECK(entry.phase == (entry.index == named ? 1 : 0));
  // The same again: nothing to say. A fact back to 0 and an entry off: said.
  reader.Fact(gate, 1);
  reader.Entry(plain, true, "");
  CHECK_FALSE(reader.Changed());
  reader.Fact(gate, 0);
  reader.Entry(plain, false, "");
  CHECK(reader.Changed());
  world = reader.Take();
  CHECK(world.facts.size() == 1);
  CHECK(world.entries.size() == 1);
  CHECK(reader.ActiveEntries() == 1);
}

TEST_CASE("host world: a guest's overlay takes the host's facts and entries, and notes its own") {
  Overlay overlay;
  const auto lock = Fact("watson_prolog_lock"), gate = Fact("ep1_side_content");
  const auto named = EntryWithPhases(true), plain = EntryWithPhases(false);
  // No word yet: nothing is done.
  CHECK_FALSE(overlay.WantFact(gate, 0).has_value());
  CHECK(overlay.WantEntry(plain, true) == Act::None);
  // Another build's catalogue: heard, not applied.
  CHECK_FALSE(overlay.Host(proto::HostWorld{.player = 1, .catalogue = CatalogueHash() + 1}));
  CHECK(overlay.Heard());
  CHECK_FALSE(overlay.Usable());
  CHECK_FALSE(overlay.WantFact(gate, 0).has_value());

  const auto phase = PhasesOf(Entries()[named]).back();
  REQUIRE(overlay.Host(proto::HostWorld{
      .player = 1,
      .catalogue = CatalogueHash(),
      .facts = {{.index = gate, .value = 1}},
      .entries = {{.index = named, .phase = PhaseIndex(Entries()[named], phase)}}}));
  CHECK(overlay.Usable());
  // An early guest: Dogtown shut, Watson locked. The host's: open, lifted.
  CHECK(overlay.WantFact(gate, 0) == 1);
  CHECK(overlay.WantFact(lock, 1) == 0);
  // Its game took them: nothing more. Its own game writes one back: again.
  CHECK_FALSE(overlay.WantFact(gate, 1).has_value());
  CHECK_FALSE(overlay.WantFact(lock, 0).has_value());
  CHECK(overlay.WantFact(lock, 1) == 0);
  // Its own world before the first change is what was first read.
  CHECK(overlay.BeforeFact(gate) == 0);
  CHECK(overlay.BeforeFact(lock) == 1);
  CHECK_FALSE(overlay.BeforeFact(Fact("q101_done")).has_value());
  // The story's people: the host's on, ours off where the host's is.
  CHECK(overlay.WantEntry(named, false) == Act::Activate);
  CHECK(overlay.WantPhase(named) == phase);
  CHECK(overlay.WantEntry(plain, true) == Act::Deactivate);
  CHECK(overlay.WantPhase(plain).empty());
  CHECK(overlay.WantEntry(named, true) == Act::None);
  CHECK(overlay.BeforeEntry(plain) == true);
  CHECK(overlay.BeforeEntry(named) == false);
  CHECK(overlay.FactsChanged() == 3);
  CHECK(overlay.EntriesChanged() == 2);
  overlay.Reset();
  CHECK_FALSE(overlay.Heard());
}

TEST_CASE("host world: the catalogue's world nodes and prefab variants") {
  // §13.191: 633 story-only nodes, 2,219 variants on 2.50 (3 named relative
  // to their phase's prefab, left out); 2.51's data: 2,221 (mq062's
  // briefing chairs, its final choice's invisible walls).
  CHECK(Nodes().size() == 633);
  CHECK(Variants().size() == 2218);
  CHECK(Nodes().size() <= proto::kMaxHostWorldNodes);
  CHECK(Variants().size() <= proto::kMaxHostWorldVariants);
  for (const auto node : Nodes())
    CHECK_MESSAGE((node.starts_with("#") || node.starts_with("$/")), std::string(node));
  // Each prefab once, every variant's prefab one of them.
  const auto prefabs = Prefabs();
  CHECK(prefabs.size() < Variants().size());
  for (std::size_t i = 1; i < prefabs.size(); ++i)
    CHECK(prefabs[i - 1] != prefabs[i]);
  for (const auto &variant : Variants()) {
    REQUIRE(variant.prefab < prefabs.size());
    CHECK_FALSE(prefabs[variant.prefab].starts_with("~"));
  }
  // A CName's hash: FNV-1a 64, None 0.
  CHECK(NameHash("None") == 0);
  CHECK(NameHash("") == 0);
  CHECK(NameHash("a") == 0xaf63dc4c8601ec8cull);
}

TEST_CASE("host world: the prefabs only the story streams in, among those on here") {
  CHECK(StoryPrefabs().size() == 607);
  for (const auto prefab : StoryPrefabs())
    CHECK_MESSAGE((prefab.starts_with("#") || prefab.starts_with("$/")), std::string(prefab));
  Keys keys;
  CHECK(keys.StoryOf({0x10, 0x20}).empty());
  keys.StoryPrefab(0, 0x20);
  keys.StoryPrefab(1, 0x30);
  keys.StoryPrefab(0xFFFF, 0x10); // no such one
  CHECK(keys.Resolved() == 2);
  // The open world's own, and one that names nothing here (0), are not.
  CHECK(keys.StoryOf({0, 0x10, 0x20, 0x30}) == std::vector<std::uint64_t>{0x20, 0x30});
}

TEST_CASE("host world: what a world's state says of the catalogue's nodes and variants") {
  Keys keys;
  CHECK(keys.Resolved() == 0);
  // Nothing resolved: every one unset, whatever the state holds.
  WorldState state{.nodes = {{.node = 0x11, .show = false}}};
  CHECK(std::ranges::all_of(keys.NodesOf(state), [](Shown s) { return s == Shown::Unset; }));

  // A variant and its prefab, and a second variant of the same prefab.
  std::uint16_t v1 = 0, v2 = 0;
  for (std::size_t i = 1; i < Variants().size(); ++i)
    if (Variants()[i].prefab == Variants()[i - 1].prefab) {
      v1 = static_cast<std::uint16_t>(i - 1);
      v2 = static_cast<std::uint16_t>(i);
      break;
    }
  REQUIRE(v2 != 0);
  const auto prefab = Variants()[v1].prefab;
  keys.Node(0, 0x11);
  keys.Node(1, 0x22);
  keys.Node(2, 0x33);
  keys.Prefab(prefab, 0x99);
  CHECK(keys.Resolved() == 4);
  CHECK(keys.NodeHash(1) == 0x22);
  CHECK(keys.PrefabHash(prefab) == 0x99);
  state = {.nodes = {{.node = 0x11, .show = false},
                     {.node = 0x22, .show = true},
                     {.node = 0x5555, .show = true}},
           .prefabs = {
               {.node = 0x99, .variants = {{.name = NameHash(Variants()[v1].name), .show = true}}},
               {.node = 0x77, .variants = {{.name = 1, .show = true}}}}};
  const auto nodes = keys.NodesOf(state);
  REQUIRE(nodes.size() == Nodes().size());
  CHECK(nodes[0] == Shown::Hidden);
  CHECK(nodes[1] == Shown::Shown);
  CHECK(nodes[2] == Shown::Unset); // resolved, never set by a quest
  const auto variants = keys.VariantsOf(state);
  REQUIRE(variants.size() == Variants().size());
  CHECK(variants[v1] == Shown::Shown);
  CHECK(variants[v2] == Shown::Unset);

  // The host says only what its quests set.
  const auto message = NodesMessage(nodes, variants);
  CHECK(message.catalogue == CatalogueHash());
  REQUIRE(message.nodes.size() == 2);
  CHECK(message.nodes[0] == proto::HostWorldNode{.index = 0, .show = 0});
  CHECK(message.nodes[1] == proto::HostWorldNode{.index = 1, .show = 1});
  REQUIRE(message.variants.size() == 1);
  CHECK(message.variants[0] == proto::HostWorldNode{.index = v1, .show = 1});
}

TEST_CASE(
    "host world: a guest's overlay takes the host's nodes and variants, and the world's own") {
  Overlay overlay;
  // No word yet, or another build's: nothing.
  CHECK_FALSE(overlay.WantNode(0, Shown::Hidden).has_value());
  CHECK_FALSE(overlay.HostNodes(proto::HostWorldNodes{.catalogue = CatalogueHash() + 1}));
  CHECK(overlay.NodesHeard());
  CHECK_FALSE(overlay.NodesUsable());
  CHECK_FALSE(overlay.WantNode(0, Shown::Hidden).has_value());

  REQUIRE(overlay.HostNodes(proto::HostWorldNodes{.player = 1,
                                                  .catalogue = CatalogueHash(),
                                                  .nodes = {{.index = 0, .show = 1}, {.index = 1}},
                                                  .variants = {{.index = 5, .show = 0}}}));
  CHECK(overlay.NodesUsable());
  // The host's shown where ours is hidden or never set; hidden where ours shows.
  CHECK(overlay.WantNode(0, Shown::Hidden) == true);
  CHECK(overlay.WantNode(1, Shown::Unset) == false);
  CHECK(overlay.WantVariant(5, Shown::Shown) == false);
  // Taken: nothing more. Our own game sets one back: again.
  CHECK_FALSE(overlay.WantNode(0, Shown::Shown).has_value());
  CHECK(overlay.WantNode(0, Shown::Hidden) == true);
  // One the host's story never set: the world data's own state, once (this
  // one shows until a quest hides it); what a gig of ours sets
  // after stays.
  const auto store = NodeAt("#coastview_content_tr");
  REQUIRE(NodeDefault(store) == Default::Shown);
  CHECK(overlay.WantNode(store, Shown::Hidden) == true);
  CHECK(overlay.WantNode(store, Shown::Hidden) == true); // asked until it is there
  CHECK(overlay.PutBack() == 0);
  CHECK_FALSE(overlay.WantNode(store, Shown::Shown).has_value());
  CHECK(overlay.PutBack() == 1);
  CHECK_FALSE(overlay.WantNode(store, Shown::Hidden).has_value());
  // Konpeki Plaza's lights: lit, its lockdown's out, whatever our Heist left.
  const auto lit = VariantAt("#arasaka_hotel_floor_lobby", "floor_lobby_normal");
  const auto lockdown = VariantAt("#arasaka_hotel_floor_lobby", "floor_lobby_lockdown");
  CHECK(overlay.WantVariant(lit, Shown::Hidden) == true);
  CHECK(overlay.WantVariant(lockdown, Shown::Shown) == false);
  // Never set here either: as the world has it, nothing to do.
  CHECK_FALSE(overlay.WantVariant(6, Shown::Unset).has_value());
  // A variant the data has no node of: nothing to see, nothing to say.
  const auto nothing = VariantAt("#02_corpo_plaza_v", "02_corpo_plaza_v");
  REQUIRE(VariantDefault(nothing) == Default::Nothing);
  CHECK_FALSE(overlay.WantVariant(nothing, Shown::Shown).has_value());
  CHECK(overlay.OursOnly() == 0);
  // One whose default is not known: ours, counted.
  const auto unknown = NodeAt("#q110_gun");
  REQUIRE(NodeDefault(unknown) == Default::Unknown);
  CHECK_FALSE(overlay.WantNode(unknown, Shown::Hidden).has_value());
  CHECK(overlay.OursOnly() == 1);
  // What our world had at its first read.
  CHECK(overlay.BeforeNode(0) == Shown::Hidden);
  CHECK(overlay.BeforeNode(1) == Shown::Unset);
  CHECK(overlay.BeforeVariant(5) == Shown::Shown);
  CHECK_FALSE(overlay.BeforeNode(3).has_value());
  // The host's story sets them later: the host's word.
  auto later = proto::HostWorldNodes{.player = 1, .catalogue = CatalogueHash()};
  later.nodes = {{.index = store, .show = 0}, {.index = unknown, .show = 1}};
  std::ranges::sort(later.nodes, {}, &proto::HostWorldNode::index);
  REQUIRE(overlay.HostNodes(later));
  CHECK(overlay.WantNode(unknown, Shown::Hidden) == true);
  CHECK(overlay.OursOnly() == 0);
  CHECK(overlay.WantNode(store, Shown::Shown) == false);
  CHECK(overlay.PutBack() == 0); // (the lights were asked, not seen back yet)
  // The host loads an earlier save, which never set it: its default again.
  REQUIRE(overlay.HostNodes(proto::HostWorldNodes{.player = 1, .catalogue = CatalogueHash()}));
  CHECK(overlay.WantNode(store, Shown::Hidden) == true);
  overlay.Reset();
  CHECK_FALSE(overlay.NodesHeard());
}

TEST_CASE("host world: the host's world nodes are kept for late joiners and the digest") {
  story::Record record;
  const auto unsaid = record.Digest();
  const proto::HostWorldNodes none{.player = 1, .catalogue = CatalogueHash()};
  CHECK(record.Note(none));
  CHECK(record.HostNodesSaid());
  CHECK_FALSE(record.Note(none));
  const auto saidNone = record.Digest();
  CHECK(saidNone != unsaid);
  const proto::HostWorldNodes some{
      .player = 1, .catalogue = CatalogueHash(), .variants = {{.index = 3, .show = 1}}};
  CHECK(record.Note(some));
  CHECK(record.Digest() != saidNone);
  bool sent = false;
  for (const auto &message : record.ForJoiner())
    if (const auto *nodes = std::get_if<proto::HostWorldNodes>(&message))
      sent = *nodes == some;
  CHECK(sent);
}

TEST_CASE("host world: the story record keeps it for late joiners and the digest") {
  story::Record record;
  const auto unsaid = record.Digest();
  const proto::HostWorld none{.player = 1, .catalogue = CatalogueHash()};
  CHECK(record.Note(none)); // the first word, empty too, is news
  CHECK(record.HostWorldSaid());
  CHECK_FALSE(record.Note(none));
  const auto saidNone = record.Digest();
  CHECK(saidNone != unsaid);
  const proto::HostWorld some{
      .player = 1, .catalogue = CatalogueHash(), .facts = {{.index = 3, .value = 1}}};
  CHECK(record.Note(some));
  CHECK(record.Digest() != saidNone);
  bool sent = false;
  for (const auto &message : record.ForJoiner())
    if (const auto *world = std::get_if<proto::HostWorld>(&message))
      sent = *world == some;
  CHECK(sent);
}

TEST_CASE("host world: the host's state through the endpoints") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));

  // Unsorted, a repeat and a zero inside: the guest hears one sorted state,
  // stamped with the host. A guest cannot speak for the host's world.
  host->SendStory(proto::HostWorld{.player = 9,
                                   .catalogue = CatalogueHash(),
                                   .facts = {{.index = 7, .value = 2},
                                             {.index = 3, .value = 1},
                                             {.index = 5, .value = 0},
                                             {.index = 3, .value = 1}},
                                   .entries = {{.index = 40}, {.index = 12, .phase = 1}}});
  a->SendStory(proto::HostWorld{.facts = {{.index = 1, .value = 1}}});
  // Its world nodes the same way, a state of 7 said as shown.
  host->SendStory(
      proto::HostWorldNodes{.player = 9,
                            .catalogue = CatalogueHash(),
                            .nodes = {{.index = 5, .show = 1}, {.index = 2}, {.index = 5}},
                            .variants = {{.index = 1, .show = 7}}});
  a->SendStory(proto::HostWorldNodes{.nodes = {{.index = 1}}});
  std::optional<proto::HostWorld> heard;
  std::optional<proto::HostWorldNodes> nodes;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1) {
      if (const auto *world = WorldIn(events))
        heard = *world;
      if (const auto *said = NodesIn(events))
        nodes = *said;
    } else if (WorldIn(events) || NodesIn(events)) {
      ++hostHeard;
    }
    return heard.has_value() && nodes.has_value();
  }));
  CHECK(nodes->player == 1);
  REQUIRE(nodes->nodes.size() == 2);
  CHECK(nodes->nodes[0] == proto::HostWorldNode{.index = 2, .show = 0});
  CHECK(nodes->nodes[1] == proto::HostWorldNode{.index = 5, .show = 1});
  REQUIRE(nodes->variants.size() == 1);
  CHECK(nodes->variants[0].show == 1);
  CHECK(heard->player == 1);
  CHECK(heard->catalogue == CatalogueHash());
  REQUIRE(heard->facts.size() == 2);
  CHECK(heard->facts[0].index == 3);
  CHECK(heard->facts[1].index == 7);
  REQUIRE(heard->entries.size() == 2);
  CHECK(heard->entries[0].index == 12);
  CHECK(hostHeard == 0);

  // A late joiner gets the host's world.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  std::optional<proto::HostWorld> atB;
  std::optional<proto::HostWorldNodes> nodesAtB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2) {
      if (const auto *world = WorldIn(events))
        atB = *world;
      if (const auto *said = NodesIn(events))
        nodesAtB = *said;
    }
    return atB.has_value() && nodesAtB.has_value();
  }));
  CHECK(*atB == *heard);
  CHECK(*nodesAtB == *nodes);
}
