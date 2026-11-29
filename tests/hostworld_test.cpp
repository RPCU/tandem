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
} // namespace

TEST_CASE("host world: the catalogue holds the gates and the city, not a V's own") {
  // The Watson lockdown (the roadblocks' fact), Dogtown's gate, the acts.
  for (const auto *name : {"watson_prolog_lock", "ep1_side_content", "q304_block_dogtown_gate",
                           "q101_done", "q005_done"})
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
  std::optional<proto::HostWorld> heard;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1) {
      if (const auto *world = WorldIn(events))
        heard = *world;
    } else if (WorldIn(events)) {
      ++hostHeard;
    }
    return heard.has_value();
  }));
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
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      if (const auto *world = WorldIn(events))
        atB = *world;
    return atB.has_value();
  }));
  CHECK(*atB == *heard);
}
