// The host's open-world activities on a guest's map, without the game
// (docs/architecture/story.md, "Open-world activities"): the host's done set,
// the guest's mirror (what it sets, the only pins it puts back, what it
// credits), the story record (late joiners, the digest, a repeat) and the
// message through real endpoints over loopback UDP (stamped, sorted, a late
// joiner, the explicit none of a change, never from a guest).

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/openworld.hpp"
#include "tandem/regions.hpp"
#include "tandem/story.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <fstream>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <string>

using namespace std::chrono_literals;
using namespace tandem;
using namespace tandem::openworld;

namespace {
using test::NextPort;

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};
constexpr std::uint32_t kKabuki = 0x1001, kNorthside = 0x1002, kOwnDone = 0x1003, kFar = 0x1004;

// The exception file as shipped (dist/exceptions.txt).
exceptions::List Shipped() {
  std::ifstream file(TANDEM_SOURCE_DIR "/dist/exceptions.txt");
  REQUIRE(file.good());
  std::stringstream text;
  text << file.rdbuf();
  std::vector<std::string> errors;
  auto list = exceptions::Parse(text.str(), &errors);
  CHECK(errors.empty());
  return list;
}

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

// A guest's pins as the plugin sees them: each marker's phase now.
struct Map {
  std::map<std::uint32_t, std::uint8_t> phase;
  std::vector<Seen> Pins() const {
    std::vector<Seen> out;
    for (const auto &[marker, p] : phase)
      out.push_back({marker, p});
    return out;
  }
  void Apply(const std::vector<Step> &steps) {
    for (const auto &step : steps)
      if (phase.contains(step.marker))
        phase[step.marker] = step.phase;
  }
};

const proto::OpenWorldDone *DoneIn(const std::vector<SessionEvent> &events) {
  for (const auto &event : events)
    if (const auto *story = std::get_if<events::Story>(&event))
      if (const auto *set = std::get_if<proto::OpenWorldDone>(&story->message))
        return set;
  return nullptr;
}
} // namespace

TEST_CASE("open world: the host's done set is its completed pins, one way") {
  const std::vector<Seen> pins{{kNorthside, kCompleted}, {kKabuki, kCompleted},
                               {0, kCompleted},          {kFar, kDiscovered},
                               {kKabuki, kCompleted},    {kOwnDone, kDefault}};
  CHECK(DoneOf(pins) == std::vector<std::uint32_t>{kKabuki, kNorthside});
  CHECK(Wanted(true, kDiscovered) == kCompleted);
  CHECK(Wanted(false, kCompleted) == kDiscovered);
  CHECK(Wanted(false, kUndiscovered) == kUndiscovered);
}

TEST_CASE("open world: Dogtown's quest phases follow the city's rules on a frozen guest") {
  // The verdicts of the shipped exception file (dist/exceptions.txt): the
  // same as the three lists this header held until 2026-12-13.
  const auto shipped = Shipped();
  // The city's: its open world runs, the NCPD scanner's activities follow
  // the leader, its street stories (gigs) and the rest wait.
  CHECK(
      ClassOf(
          shipped,
          R"(base\open_world\community\global_phase\open_world_global_commuinity_phase.questphase)") ==
      PhaseClass::World);
  CHECK(ClassOf(shipped, R"(base\open_world\fixers\open_world_fixers.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped,
                R"(base\open_world\minor_activities\open_world_minor_activities.questphase)") ==
        PhaseClass::Activity);
  CHECK(ClassOf(shipped, R"(base\open_world\street_stories\street_stories.questphase)") ==
        PhaseClass::Gig);
  CHECK(ClassOf(shipped, R"(base\open_world\phases\open_world_content.questphase)") ==
        PhaseClass::Story);
  // Its content that is no quest runs (research story.md §13.249): the
  // metro, the radio, Watson's roadblocks; its combat and dynamic events
  // follow the leader; its mini world stories (minor quests' entries) wait.
  CHECK(ClassOf(shipped, R"(base\open_world\metro\night_city_metro_nge.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped, R"(base\open_world\phases\radio\open_world_radio.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped,
                R"(base\open_world\phases\prolog_roadblocks\kab_prolog_roadblocks.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped, R"(base\open_world\combat_events\open_world_combat_events.questphase)") ==
        PhaseClass::Activity);
  CHECK(
      ClassOf(shipped, R"(base\open_world\dynamic_events\open_world_dynamic_events.questphase)") ==
      PhaseClass::Activity);
  CHECK(
      ClassOf(shipped, R"(base\open_world\mini_world_stories\ow_mini_world_stories.questphase)") ==
      PhaseClass::Story);
  // Dogtown's twins: its communities, vendors, Mr. Hands' calls, its fixes
  // and its gate run; its sandbox activities (the airdrops, the car
  // deliveries) and world encounters follow the leader; Mr. Hands' gigs
  // are gigs as the city's street stories are.
  CHECK(ClassOf(shipped, R"(ep1\openworld\community\ep1_community.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped, R"(ep1\openworld\vendors\ep1_vendors.questphase)") == PhaseClass::World);
  CHECK(
      ClassOf(shipped, R"(ep1\openworld\fixers\mr_hands\phases\mr_hands_fixers_loop.questphase)") ==
      PhaseClass::World);
  CHECK(ClassOf(shipped, R"(ep1\openworld\combat_zone_gate\combat_zone_gate.questphase)") ==
        PhaseClass::World);
  CHECK(ClassOf(shipped, R"(ep1\openworld\sandbox_activities\ep1_sandbox_activities.questphase)") ==
        PhaseClass::Activity);
  CHECK(ClassOf(shipped, R"(ep1\openworld\world_encounters\ep1_world_encounters.questphase)") ==
        PhaseClass::Activity);
  CHECK(ClassOf(shipped, R"(ep1\openworld\street_stories\ep1_street_stories.questphase)") ==
        PhaseClass::Gig);
  // The parent of every Dogtown root is not the open world: as one, it
  // would run the activities as the open world (a phase under an
  // open-world one is); its graph makes it a router (story::Router).
  CHECK(ClassOf(shipped, R"(ep1\openworld\ep1_open_world.questphase)") == PhaseClass::Story);
  CHECK(ClassOf(shipped, R"(ep1\quest\ep1.questphase)") == PhaseClass::Story);
  CHECK(ClassOf(shipped, R"(ep1\quest\main_quests\q301\q301.quest)") == PhaseClass::Story);
  // Any case, either slash.
  CHECK(ClassOf(shipped, "EP1/OpenWorld/Sandbox_Activities/ep1_sandbox_activities.questphase") ==
        PhaseClass::Activity);
  // One class each, and as many of each as the lists held (43 of the open
  // world, 6 activities' roots, the 2 street stories): a line gone or
  // moved to another class is a verdict changed.
  std::set<std::string> seen;
  for (const auto &entry : shipped.Entries())
    if (entry.kind == exceptions::Kind::Phase)
      CHECK(seen.insert(entry.key).second);
  CHECK(shipped.Keys(exceptions::Kind::Phase, "world").size() == 43);
  CHECK(shipped.Keys(exceptions::Kind::Phase, "activity").size() == 6);
  CHECK(shipped.Keys(exceptions::Kind::Phase, "gig").size() == 2);
  // The two quests the open-world fixes phase starts (§13.346).
  CHECK(shipped.Keys(exceptions::Kind::Phase, "story").size() == 2);
  CHECK(openworld::ClassOf(shipped, R"(base\quest\minor_quests\mq059\mq059.questphase)") ==
        openworld::PhaseClass::Story);
  // A line of tandem.ini adds one (V's bought apartments' phases).
  auto more = shipped;
  std::string error;
  CHECK(more.AddLine(R"(phase base\quest\x\bought_apartment.questphase world)", error));
  CHECK(ClassOf(more, R"(base\quest\x\bought_apartment.questphase)") == PhaseClass::World);
  CHECK(ClassOf(shipped, R"(base\quest\x\bought_apartment.questphase)") == PhaseClass::Story);
}

TEST_CASE("open world: Dogtown's activity pins are mirrored as the NCPD scanner's are") {
  // The minimap's NCPD scanner variants, wherever their entry is.
  for (const auto variant : {kMinorActivityVariant, kNcpdGigVariant, kGangWatchVariant,
                             kOutpostVariant, kHiddenStashVariant})
    CHECK(IsActivityPin(variant, "minor_activities"));
  // Dogtown's world encounters (ep1's minor_activities folder).
  CHECK(IsActivityPin(kWorldEncounterVariant, "minor_activities"));
  CHECK(IsActivityPin(kWorldEncounterVariant, ""));
  // Its sandbox activities with a phase (bounties, gang watches)...
  CHECK(IsActivityPin(kBountyHuntVariant, "sandbox_activities"));
  // ...but not the repeating airdrops and car deliveries (no done phase).
  CHECK_FALSE(IsActivityPin(kCourierSandboxVariant, "sandbox_activities"));
  // A gig's pin (a street story's bounty) is not an activity's.
  CHECK_FALSE(IsActivityPin(kBountyHuntVariant, "street_stories"));
  CHECK_FALSE(IsActivityPin(kBountyHuntVariant, ""));
}

TEST_CASE("open world: whose world leads where a guest's V stands as a conversation starts") {
  using openworld::Starts;
  constexpr std::uint32_t you = 2, host = 1, third = 3;
  const proto::Vec3 hostAt{0.f, 0.f, 0.f};
  const auto at = [](float x) { return std::optional<proto::Vec3>{proto::Vec3{x, 0.f, 0.f}}; };
  const std::vector<proto::Vec3> onlyHost{hostAt};
  const auto lead = [&](std::uint32_t leader, bool holds, std::optional<proto::Vec3> here,
                        std::optional<proto::Vec3> hostV, std::span<const proto::Vec3> others) {
    return openworld::ConversationLeadOf(leader, you, holds, here, hostV, others);
  };
  // Far from the host's V: ours, whoever the regions still say leads (a
  // teleport apart: the script said the host's for 13 s more and the Kabuki
  // barman's gate was lost, pair-vendors-apart 2026-12-22).
  CHECK(lead(you, false, at(900.f), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(host, false, at(900.f), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(0, false, at(900.f), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(host, false, at(regions::kLinkOut), hostAt, onlyHost) == Starts::Ours);
  // Beside it: the host's, the regions not caught up (they still say we
  // lead: pair-listen-host 2026-12-06, Viktor 1.8 m away), and where our V
  // lands behind a join's loading screen, its body still held 915 m off
  // (pair-listen-vendor 2026-12-21).
  CHECK(lead(you, false, at(9.f), hostAt, onlyHost) == Starts::Host);
  CHECK(lead(you, false, at(regions::kLinkIn - 0.5f), hostAt, onlyHost) == Starts::Host);
  // Between the two distances: the link as it stands (the regions keep it).
  CHECK(lead(you, false, at(regions::kLinkIn), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(you, false, at(170.f), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(host, false, at(170.f), hostAt, onlyHost) == Starts::Host);
  CHECK(lead(third, false, at(170.f), hostAt, onlyHost) == Starts::Host);
  // Another V near us, the host's far: the group's, ours only if we lead it
  // (a third player holding the region leads a world we have no word of).
  const std::vector<proto::Vec3> withThird{hostAt, proto::Vec3{905.f, 0.f, 0.f}};
  CHECK(lead(third, false, at(900.f), hostAt, withThird) == Starts::Host);
  CHECK(lead(you, false, at(900.f), hostAt, withThird) == Starts::Ours);
  // Holding our region (a quest of ours runs here): ours, by the host too.
  CHECK(lead(you, true, at(9.f), hostAt, onlyHost) == Starts::Ours);
  CHECK(lead(you, true, at(9.f), std::nullopt, {}) == Starts::Ours);
  CHECK(lead(host, true, at(9.f), hostAt, onlyHost) == Starts::Host);
  // The host's V not heard yet (a join, a load), or no session: the host's.
  CHECK(lead(you, false, at(900.f), std::nullopt, {}) == Starts::Host);
  CHECK(openworld::ConversationLeadOf(you, 0, false, at(900.f), hostAt, onlyHost) == Starts::Host);
  // Where our V stands not known (on its way to a fast travel's node, no
  // sample since): not judged, our region held or not.
  CHECK(lead(you, false, std::nullopt, hostAt, onlyHost) == Starts::NotKnown);
  CHECK(lead(you, true, std::nullopt, hostAt, onlyHost) == Starts::NotKnown);
}

TEST_CASE("open world: whose world leads where a guest stands, and what is credited") {
  constexpr std::uint32_t you = 2, host = 1, third = 3;
  // Apart, or leading the group: ours run.
  CHECK(LeadOf(false, host, you, host) == Lead::Run);
  CHECK(LeadOf(true, you, you, host) == Lead::Run);
  // Grouped under the host: ours wait, our pins show its world.
  CHECK(LeadOf(true, host, you, host) == Lead::Mirror);
  // Under a third player: ours wait, our pins stay ours (no word of its world).
  CHECK(LeadOf(true, third, you, host) == Lead::Wait);
  // Credited only mirrored and within the reward rule's reach.
  CHECK(Credited(true, 0.f));
  CHECK(Credited(true, story::kNearMetres));
  CHECK_FALSE(Credited(true, story::kNearMetres + 0.5f));
  CHECK_FALSE(Credited(true, -1.f));
  CHECK_FALSE(Credited(false, 10.f));
  // Our own state: the phase we kept of a pin we set first, else the pin's.
  CHECK(OwnState(kCompleted, kDiscovered) == 3);
  CHECK(OwnState(kDefault, kCompleted) == 1);
  CHECK(OwnState(-1, kCompleted) == 3);
  CHECK(OwnState(-1, kDefault) == 1);
  CHECK(OwnState(-1, -1) == 1);
}

TEST_CASE("open world: a grouped guest shows the host's pins and puts back only its own changes") {
  Map map;
  map.phase = {{kKabuki, kDiscovered},
               {kNorthside, kUndiscovered},
               {kOwnDone, kCompleted},
               {kFar, kDefault}};
  Mirror mirror;
  // Nothing heard yet: nothing changes, not even our own done pin.
  CHECK(mirror.Update(true, map.Pins()).empty());

  // The host's first set is its past: nothing to credit.
  CHECK(mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside}}).empty());
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kKabuki] == kCompleted);
  CHECK(map.phase[kNorthside] == kCompleted);
  CHECK(map.phase[kOwnDone] == kDiscovered); // open in the host's world
  CHECK(map.phase[kFar] == kDefault);        // as both worlds have it
  CHECK(mirror.Ours().size() == 3);
  CHECK(mirror.Ours().at(kKabuki) == kDiscovered);
  // A repeat check changes nothing.
  CHECK(mirror.Update(true, map.Pins()).empty());

  // Our game puts a pin back (streamed in again from its own record): set again.
  map.phase[kKabuki] = kDiscovered;
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kKabuki] == kCompleted);
  CHECK(mirror.Reapplied() == 1);

  // The host finishes kFar with us: credited, shown.
  CHECK(mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside, kFar}}) ==
        std::vector<std::uint32_t>{kFar});
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kFar] == kCompleted);
  // A resync of the same set credits nothing again.
  CHECK(mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside, kFar}})
            .empty());

  // Apart: every pin back as our own game has it.
  map.Apply(mirror.Update(false, map.Pins()));
  CHECK(map.phase[kKabuki] == kDiscovered);
  CHECK(map.phase[kNorthside] == kUndiscovered);
  CHECK(map.phase[kOwnDone] == kCompleted);
  CHECK(map.phase[kFar] == kDefault);
  CHECK(mirror.Ours().empty());

  // Grouped again, then the session ends: back again, the host forgotten.
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kNorthside] == kCompleted);
  map.Apply(mirror.Lift());
  CHECK(map.phase[kNorthside] == kUndiscovered);
  CHECK(map.phase[kOwnDone] == kCompleted);
  CHECK(mirror.HostSet().empty());
  CHECK(mirror.Update(true, map.Pins()).empty());
}

TEST_CASE(
    "open world: a guest's load inside the session: its pins its save's, the host's set again") {
  Map map;
  map.phase = {{kKabuki, kDiscovered}, {kNorthside, kUndiscovered}};
  Mirror mirror;
  mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside}});
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(mirror.Ours().size() == 2);
  // The save loaded: Kabuki done in its own world, Northside as before.
  Map loaded;
  loaded.phase = {{kKabuki, kCompleted}, {kNorthside, kUndiscovered}};
  mirror.Reload();
  CHECK(mirror.Ours().empty());
  CHECK(mirror.HostSet().size() == 2);
  // The host's set told again (the record): nothing new to credit.
  CHECK(mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside}}).empty());
  loaded.Apply(mirror.Update(true, loaded.Pins()));
  CHECK(loaded.phase[kNorthside] == kCompleted);
  // Only Northside is ours: the leave puts it back, Kabuki stays the save's.
  loaded.Apply(mirror.Lift());
  CHECK(loaded.phase[kNorthside] == kUndiscovered);
  CHECK(loaded.phase[kKabuki] == kCompleted);
}

TEST_CASE("open world: a pin the host's world matches again is put back and forgotten") {
  Map map;
  map.phase = {{kOwnDone, kCompleted}};
  Mirror mirror;
  mirror.Host(proto::OpenWorldDone{.player = 1});
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kOwnDone] == kDiscovered);
  // The host's world finishes it too: it shows done, and is ours no longer.
  mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kOwnDone}});
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(map.phase[kOwnDone] == kCompleted);
  CHECK(mirror.Ours().empty());
  CHECK(mirror.Lift().empty());
}

TEST_CASE("open world: a pin the player tracked is tracked again when it is put back") {
  Map map;
  map.phase = {{kKabuki, kDiscovered}, {kNorthside, kDefault}, {kFar, kDiscovered}};
  Mirror mirror;
  mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kKabuki, kNorthside, kFar}});
  // The player tracks kKabuki: set done (the engine untracks it), remembered.
  auto pins = map.Pins();
  for (auto &pin : pins)
    pin.tracked = pin.marker == kKabuki;
  const auto shown = mirror.Update(true, pins);
  CHECK(std::ranges::none_of(shown, [](const Step &step) { return step.track; }));
  map.Apply(shown);
  CHECK(map.phase[kKabuki] == kCompleted);
  CHECK(mirror.Untracked() == std::set<std::uint32_t>{kKabuki});
  // Streamed in again by our game, untracked: set again, still remembered.
  map.phase[kKabuki] = kDiscovered;
  map.Apply(mirror.Update(true, map.Pins()));
  CHECK(mirror.Untracked().size() == 1);

  // Apart: put back, and only kKabuki is tracked again.
  const auto back = mirror.Update(false, map.Pins());
  CHECK(back.size() == 3);
  for (const auto &step : back)
    CHECK(step.track == (step.marker == kKabuki));
  CHECK(std::ranges::find(back, Step{kKabuki, kDiscovered, true}) != back.end());
  CHECK(mirror.Untracked().empty());

  // Grouped again with nothing tracked: the leave tracks nothing.
  map.Apply(back);
  map.Apply(mirror.Update(true, map.Pins()));
  const auto lift = mirror.Lift();
  CHECK(lift.size() == 3);
  CHECK(std::ranges::none_of(lift, [](const Step &step) { return step.track; }));

  // Tracked, set done, and the session ends: the leave tracks it again.
  map.Apply(lift);
  mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kNorthside}});
  pins = map.Pins();
  for (auto &pin : pins)
    pin.tracked = pin.marker == kNorthside;
  map.Apply(mirror.Update(true, pins));
  CHECK(map.phase[kNorthside] == kCompleted);
  CHECK(mirror.Lift() == std::vector<Step>{{kNorthside, kDefault, true}});
}

TEST_CASE("open world: a pin the host's world matches again is put back with its track") {
  Map map;
  map.phase = {{kFar, kDiscovered}};
  Mirror mirror;
  mirror.Host(proto::OpenWorldDone{.player = 1, .markers = {kFar}});
  map.Apply(mirror.Update(true, std::vector<Seen>{{kFar, kDiscovered, true}}));
  CHECK(map.phase[kFar] == kCompleted);
  // A resync without it (its world reset the activity): ours again, tracked.
  mirror.Host(proto::OpenWorldDone{.player = 1});
  CHECK(mirror.Update(true, map.Pins()) == std::vector<Step>{{kFar, kDiscovered, true}});
  CHECK(mirror.Ours().empty());
  CHECK(mirror.Untracked().empty());
}

TEST_CASE("open world: the host's running airdrops, one way, shown while its world leads") {
  // Dogtown's airdrops and car deliveries: no phase, shown while they run.
  CHECK(IsRunningPin(kCourierSandboxVariant, "sandbox_activities"));
  CHECK_FALSE(IsRunningPin(kCourierSandboxVariant, ""));
  CHECK_FALSE(IsRunningPin(kBountyHuntVariant, "sandbox_activities"));
  // Said one way: no 0, nothing not where it stands, by marker, each once.
  const auto active = ActiveOf({{.marker = 7, .position = {7.f, 0.f, 0.f}},
                                {.marker = 0, .position = {1.f, 1.f, 1.f}},
                                {.marker = 3, .position = {3.f, 0.f, 0.f}},
                                {.marker = 5, .position = {std::nanf(""), 0.f, 0.f}},
                                {.marker = 7, .position = {8.f, 0.f, 0.f}}});
  REQUIRE(active.size() == 2);
  CHECK(active[0].marker == 3);
  CHECK(active[1].marker == 7);
  CHECK(active[1].position.x == 7.f);
  std::vector<proto::OpenWorldActive> many;
  for (std::uint32_t i = 20; i > 0; --i)
    many.push_back({.marker = i});
  CHECK(ActiveOf(many).size() == proto::kMaxOpenWorldActive);
  CHECK(ActiveOf(many).front().marker == 1);
  // A guest's map: the host's while the host's world leads where it stands.
  Mirror mirror;
  CHECK(mirror.Active(true).empty());
  mirror.Host(proto::OpenWorldDone{.player = 1, .active = active});
  CHECK(mirror.Active(true) == active);
  CHECK(mirror.Active(false).empty());
  // The host's drop over: gone from our map too.
  mirror.Host(proto::OpenWorldDone{.player = 1});
  CHECK(mirror.Active(true).empty());
  mirror.Host(proto::OpenWorldDone{.player = 1, .active = active});
  mirror.Lift();
  CHECK(mirror.Active(true).empty());
  // The story record: a drop starting or ending is news, its repeat is not;
  // the digest of a record with none is the one it had before (golden traces).
  story::Record record;
  CHECK(record.Note(proto::OpenWorldDone{.player = 1}));
  const auto none = record.Digest();
  CHECK(record.Note(proto::OpenWorldDone{.player = 1, .active = active}));
  CHECK_FALSE(record.Note(proto::OpenWorldDone{.player = 1, .active = active}));
  CHECK(record.Digest() != none);
  CHECK(record.Note(proto::OpenWorldDone{.player = 1}));
  CHECK(record.Digest() == none);
}

TEST_CASE("open world: the story record keeps the host's set, one change at a time") {
  story::Record record;
  const auto unsaid = record.Digest();
  // Nothing said: a joiner is told nothing.
  for (const auto &message : record.ForJoiner())
    CHECK_FALSE(std::holds_alternative<proto::OpenWorldDone>(message));
  // The first word, an empty one too, is news; its repeat is not.
  CHECK(record.Note(proto::OpenWorldDone{.player = 1}));
  CHECK_FALSE(record.Note(proto::OpenWorldDone{.player = 1}));
  const auto none = record.Digest();
  CHECK(none != unsaid);
  const auto saidNone = [&] {
    for (const auto &message : record.ForJoiner())
      if (const auto *set = std::get_if<proto::OpenWorldDone>(&message))
        return set->markers.empty();
    return false;
  };
  CHECK(saidNone());
  CHECK(record.Note(proto::OpenWorldDone{.player = 1, .markers = {kKabuki}}));
  CHECK_FALSE(record.Note(proto::OpenWorldDone{.player = 1, .markers = {kKabuki}}));
  CHECK(record.Digest() != none);
  bool sent = false;
  for (const auto &message : record.ForJoiner())
    if (const auto *set = std::get_if<proto::OpenWorldDone>(&message))
      sent = set->markers == std::vector<std::uint32_t>{kKabuki};
  CHECK(sent);
  // None again: the digest of a record that heard none, and a joiner told so.
  CHECK(record.Note(proto::OpenWorldDone{.player = 1}));
  CHECK(record.Digest() == none);
  CHECK(saidNone());
}

TEST_CASE("open world: the host's set through the endpoints") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));

  // Unsorted, a repeat and a zero inside: the guest hears one sorted set,
  // stamped with the host. A guest cannot speak for the host's world.
  host->SendStory(proto::OpenWorldDone{.player = 9, .markers = {kNorthside, kKabuki, 0, kKabuki}});
  a->SendStory(proto::OpenWorldDone{.markers = {kOwnDone}});
  std::optional<proto::OpenWorldDone> heard;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1) {
      if (const auto *set = DoneIn(events))
        heard = *set;
    } else if (DoneIn(events)) {
      ++hostHeard;
    }
    return heard.has_value();
  }));
  CHECK(heard->player == 1);
  CHECK(heard->markers == std::vector<std::uint32_t>{kKabuki, kNorthside});
  CHECK(hostHeard == 0);

  // A late joiner gets the host's set.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  std::optional<proto::OpenWorldDone> atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      if (const auto *set = DoneIn(events))
        atB = *set;
    return atB.has_value();
  }));
  CHECK(atB->markers == std::vector<std::uint32_t>{kKabuki, kNorthside});

  // The host's world says none (a new game loaded): none, for everyone.
  host->SendStory(proto::OpenWorldDone{});
  bool emptyAtA = false, emptyAtB = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (const auto *set = DoneIn(events); set && set->markers.empty()) {
      if (i == 1)
        emptyAtA = true;
      if (i == 2)
        emptyAtB = true;
    }
    return emptyAtA && emptyAtB;
  }));
}

TEST_CASE("open world: a host whose world has done none says so to the guests") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  // Its first word, empty: news all the same (the guest's mirror waits for it).
  host->SendStory(proto::OpenWorldDone{});
  bool none = false;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (const auto *set = DoneIn(events); i == 1 && set && set->markers.empty())
      none = true;
    return none;
  }));
  // A late joiner hears the same none.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  bool noneAtB = false;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (const auto *set = DoneIn(events); i == 2 && set && set->markers.empty())
      noneAtB = true;
    return noneAtB;
  }));
}
