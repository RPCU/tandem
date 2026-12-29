// A guest's own content done apart in a session, and made to stand at home
// (docs/architecture/quest-carryover.md, "A guest's own content at home").

#include "tandem/carryover.hpp"
#include "tandem/owncontent.hpp"
#include "tandem/regions.hpp"

#include <algorithm>
#include <doctest/doctest.h>

#include <set>
#include <string>

using namespace tandem;
using own::Watch;
using Seen = openworld::Seen;

namespace {
std::vector<Seen> Pins(std::initializer_list<std::pair<std::uint32_t, std::uint8_t>> pins) {
  std::vector<Seen> out;
  for (const auto &[marker, phase] : pins)
    out.push_back({marker, phase, false});
  return out;
}
const std::map<std::uint32_t, std::uint8_t> kNone;
constexpr std::uint8_t kDone = openworld::kCompleted, kOpen = openworld::kDiscovered;
} // namespace

TEST_CASE("our own game completing an activity while our world leads is ours") {
  Watch watch;
  // A first sight never counts: done before the session, or the host's.
  CHECK(watch.Check(true, Pins({{11, kDone}, {12, kOpen}}), kNone).empty());
  CHECK(watch.Check(true, Pins({{11, kDone}, {12, kDone}}), kNone) ==
        std::vector<std::uint32_t>{12});
  // Once: still done at the next check.
  CHECK(watch.Check(true, Pins({{11, kDone}, {12, kDone}}), kNone).empty());
}

TEST_CASE("the host's world, the mirror and a put-back are never our own completions") {
  Watch watch;
  CHECK(watch.Check(true, Pins({{12, kOpen}}), kNone).empty());
  // Grouped under the host: the pin shows its state, set by the mirror.
  const std::map<std::uint32_t, std::uint8_t> mirrored{{12, kOpen}};
  CHECK(watch.Check(false, Pins({{12, kDone}}), mirrored).empty());
  // Back apart, the first check still reads the host's phase, the mirror
  // still holds it: not ours.
  CHECK(watch.Check(true, Pins({{12, kDone}}), mirrored).empty());
  // Put back to our own, then done by our game: ours.
  CHECK(watch.Check(true, Pins({{12, kOpen}}), kNone).empty());
  CHECK(watch.Check(true, Pins({{12, kDone}}), kNone) == std::vector<std::uint32_t>{12});

  // Done while another's world led: not ours (the check before was not).
  Watch other;
  CHECK(other.Check(false, Pins({{13, kOpen}}), kNone).empty());
  CHECK(other.Check(true, Pins({{13, kDone}}), kNone).empty());
  // Nor done at a check where ours no longer lead.
  Watch leaving;
  CHECK(leaving.Check(true, Pins({{14, kOpen}}), kNone).empty());
  CHECK(leaving.Check(false, Pins({{14, kDone}}), kNone).empty());
}

TEST_CASE("a pin out of one scan keeps the phase it was last seen with") {
  Watch watch;
  CHECK(watch.Check(true, Pins({{12, kOpen}, {13, kOpen}}), kNone).empty());
  CHECK(watch.Check(true, Pins({{13, kOpen}}), kNone).empty());
  CHECK(watch.Check(true, Pins({{12, kDone}, {13, kOpen}}), kNone) ==
        std::vector<std::uint32_t>{12});
  watch.Reset();
  CHECK(watch.Check(true, Pins({{13, kDone}}), kNone).empty()); // forgotten: a first sight
}

TEST_CASE("our own gig is done when its quest succeeds while we are apart") {
  CHECK(own::GigDone(3, 3, true));        // a street story
  CHECK(own::GigDone(4, 3, true));        // a cyberpsycho sighting
  CHECK(own::GigDone(5, 3, true));        // a contract
  CHECK(own::GigDone(8, 3, true));        // a courier job
  CHECK(own::GigDone(9, 3, true));        // a courier side job
  CHECK_FALSE(own::GigDone(3, 3, false)); // grouped: the mirror's or held
  CHECK_FALSE(own::GigDone(3, 2, true));  // active
  CHECK_FALSE(own::GigDone(3, 4, true));  // failed
  CHECK_FALSE(own::GigDone(0, 3, true));  // a main quest is the host's story
  CHECK_FALSE(own::GigDone(1, 3, true));  // a side quest
  CHECK_FALSE(own::GigDone(6, 3, true));  // a vehicle quest
}

TEST_CASE("our own world's rewards are matched to the completion they belong to") {
  own::Tally tally;
  // A hustle: its reward, then its pin seen done at the next check.
  tally.Reward(0xA1, 100.f);
  CHECK(tally.Settle(101.f).empty()); // its completion may still come
  tally.Done(12, 102.5f);
  using Pairs = std::vector<std::pair<std::uint32_t, std::uint64_t>>;
  CHECK(tally.Settle(102.5f) == Pairs{{12, 0xA1}});
  // A fixer's threshold, a minute after the gig it counted.
  tally.Done(0x6161, 200.f);
  tally.Reward(0xF1, 260.f);
  CHECK(tally.Settle(265.f).empty());
  CHECK(tally.Settle(271.f) == Pairs{{0x6161, 0xF1}});
  // A reward with no completion near: dropped, never held back at home.
  tally.Reward(0xB2, 500.f);
  CHECK(tally.Settle(511.f).empty());
  CHECK(tally.Waiting() == 0);
  // Two completions: the one seen right after the reward claims it.
  tally.Done(21, 600.f);
  tally.Reward(0xC3, 650.f);
  tally.Done(22, 652.f);
  CHECK(tally.Settle(652.f) == Pairs{{22, 0xC3}});
  // Too late after a completion: not its.
  tally.Done(31, 1000.f);
  tally.Reward(0xD4, 1000.f + own::kRewardAfter + 1.f);
  CHECK(tally.Settle(1000.f + own::kRewardAfter + 20.f).empty());
}

TEST_CASE("at home a noted piece waits for its pin a minute, then stands with or without it") {
  using own::HomeStep;
  CHECK(own::StepAtHome(false, true, 1) == HomeStep::Apply);
  CHECK(own::StepAtHome(false, false, 1) == HomeStep::Wait);
  CHECK(own::StepAtHome(false, false, own::kHomeTries) == HomeStep::Apply); // set without it
  CHECK(own::StepAtHome(true, true, 1) == HomeStep::Stands);
  CHECK(own::StepAtHome(true, false, 1) == HomeStep::Wait); // its pin, for the guard
  CHECK(own::StepAtHome(true, false, own::kHomeTries) == HomeStep::Stands);
}

TEST_CASE(
    "at home a reward of our own content is held back while its loops answer or at its spot") {
  CHECK(own::HomeHolds(0.f, -1.f));
  CHECK(own::HomeHolds(own::kHomeWindow, -1.f));
  CHECK_FALSE(own::HomeHolds(own::kHomeWindow + 1.f, -1.f));
  CHECK_FALSE(own::HomeHolds(-1.f, -1.f)); // not applied in this load, no pin
  CHECK(own::HomeHolds(-1.f, 40.f));       // its scene played again where it stands
  CHECK(own::HomeHolds(-1.f, own::kNearPin));
  CHECK_FALSE(own::HomeHolds(-1.f, own::kNearPin + 1.f));
}

TEST_CASE("the catalogue knows each piece of content once, with the facts the game reads") {
  std::set<std::string_view> ids;
  for (const auto &content : own::Catalogue()) {
    CHECK(ids.insert(content.id).second);
    CHECK(content.pin.ends_with(content.id));
    for (const auto fact : own::FactsOf(content))
      CHECK((fact.ends_with("_finished") || fact.ends_with("_done")));
  }
  CHECK(own::Catalogue().size() > 200);
  // An NCPD hustle of the Badlands: its fact is the one the game's own
  // bugfixing pairs with its pin (open_world_bugfixing.questphase).
  const auto *hustle = own::Find("ma_bls_ina_se1_01");
  REQUIRE(hustle != nullptr);
  CHECK_FALSE(hustle->gig);
  CHECK(hustle->pin == "points_of_interest/minor_activities/ma_bls_ina_se1_01");
  CHECK(own::FactsOf(*hustle) == std::vector<std::string_view>{"ma_ina_se1_01_finished"});
  // A gig of Wakako's: its fact is the one her loop counts.
  const auto *gig = own::Find("sts_wbr_jpn_05");
  REQUIRE(gig != nullptr);
  CHECK(gig->gig);
  CHECK(gig->quest == "quests/street_stories/wesbrook/japan_town/sts_wbr_jpn_05");
  CHECK(own::FactsOf(*gig) == std::vector<std::string_view>{"jpn_05_finished"});
  CHECK(own::Find("") == nullptr);
  CHECK(own::Find("not_content") == nullptr);
}

TEST_CASE("our own content and its rewards survive the ledger's durable form") {
  carry::Ledger ledger;
  ledger.NoteOwn(12, false, false);
  ledger.NoteOwn(12, true, true); // the first note's kind stands; the quest is added
  ledger.NoteOwn(0x6161, true, false);
  ledger.NoteOwn(0, false, false); // nothing
  ledger.NoteOwnReward(12, 0xA1);
  ledger.NoteOwnReward(0x6161, 0xF1);
  ledger.NoteOwnReward(99, 0xB2); // no such content: not ours to hold
  ledger.OwnApplied(0x6161);
  REQUIRE(ledger.FindOwn(12) != nullptr);
  CHECK_FALSE(ledger.FindOwn(12)->gig);
  CHECK(ledger.FindOwn(12)->questDone);
  CHECK(ledger.FindOwn(0x6161)->questDone); // a gig is its quest
  CHECK(ledger.FindOwn(0x6161)->applied);
  CHECK(ledger.Owns().size() == 2);
  CHECK(ledger.OwnPaidFor(0xA1) == std::vector<std::uint32_t>{12});
  CHECK(ledger.OwnPaidFor(0xB2).empty());
  // A gig's rewards are its quest's paid rewards: our own story's reward
  // hook holds them back when its journal moves at home.
  CHECK_FALSE(ledger.PayInOwnStory(0x6161, 0xF1));

  const auto words = ledger.Pack();
  carry::Ledger back;
  back.Unpack(words);
  CHECK(back == ledger);
  back.Unpack(words); // twice: nothing changes
  CHECK(back == ledger);

  // The record's ledger (applied nowhere yet) and the home save's (applied)
  // merge: applied on either side is applied.
  carry::Ledger record;
  record.NoteOwn(0x6161, true, true);
  record.Unpack(words);
  CHECK(record.FindOwn(0x6161)->applied);
}

namespace {
using own::ApartGigs;
using Verdict = ApartGigs::Verdict;
const own::GigPhase *GigPhaseOf(std::string_view id) {
  for (const auto &gig : own::GigPhases())
    if (gig.id == id)
      return &gig;
  return nullptr;
}
// One phase met (its node path, its resource), with its ancestors.
ApartGigs::Answer
Meet(ApartGigs &gigs,
     std::initializer_list<std::pair<std::vector<std::uint16_t>, std::uint64_t>> chain) {
  std::vector<ApartGigs::Met> met;
  for (const auto &[path, resource] : chain)
    met.push_back({path, resource});
  return gigs.Check(met);
}
} // namespace

TEST_CASE("an activity's people are its own: each known piece, nobody's twice, no gig") {
  using People = std::vector<std::string_view>;
  CHECK(own::PeopleOf("ma_bls_ina_se1_01") ==
        People{"c #ma_bls_ina_se1_01_com", "c #ma_bls_ina_se1_01_victim_com"});
  CHECK(own::PeopleOf("").empty());
  CHECK(own::PeopleOf("sts_ep1_03").empty());
  std::set<std::string_view> all;
  std::size_t activities = 0;
  for (const auto &content : own::Catalogue()) {
    const auto people = own::PeopleOf(content.id);
    activities += !people.empty();
    for (const auto ref : people) {
      CAPTURE(ref);
      CHECK((ref.starts_with("c ") || ref.starts_with("s ")));
      CHECK(ref.size() > 3);
      CHECK(all.insert(ref).second);
    }
  }
  CHECK(activities >= 150);
}

TEST_CASE("each gig's own phase is read from the game data, under a gig root") {
  CHECK(own::NodePath("7.2.7") == std::vector<std::uint16_t>{7, 2, 7});
  CHECK(own::NodePath("50") == std::vector<std::uint16_t>{50});
  CHECK(own::NodePath("").empty());
  CHECK(own::NodePath("7..2").empty());
  CHECK(own::NodePath("7.2.").empty());
  CHECK(own::NodePath("7.x").empty());
  CHECK(own::NodePath("70000").empty());
  std::set<std::uint64_t> roots;
  std::set<std::string_view> gigs;
  for (const auto &phase : own::GigPhases()) {
    const auto *content = own::Find(phase.id);
    REQUIRE(content != nullptr);
    CHECK(content->gig);
    CHECK_FALSE(own::NodePath(phase.path).empty());
    // A phase of the gig's own folder.
    CHECK(phase.resourcePath.find("\\" + std::string(phase.id) + "\\") != std::string_view::npos);
    CHECK(phase.resource != 0);
    roots.insert(phase.root);
    gigs.insert(phase.id);
  }
  // The base game's street stories and Phantom Liberty's.
  CHECK(roots.size() == 2);
  CHECK(gigs.size() >= 76);
}

TEST_CASE("a gig done apart has its own phase refused once its root and its phase are met") {
  const auto *gig = GigPhaseOf("sts_wat_kab_02");
  REQUIRE(gig != nullptr);
  const auto ids = std::vector<std::string_view>{"sts_wat_kab_02", "not_a_gig"};
  ApartGigs gigs;
  CHECK(gigs.Set(ids) == std::vector<std::string_view>{"not_a_gig"});
  CHECK(gigs.Size() == 1);
  const auto own = own::NodePath(gig->path);
  std::vector<std::uint16_t> at{1, 4};
  at.insert(at.end(), own.begin(), own.end());
  auto under = at;
  under.push_back(3);
  auto district = at;
  district.pop_back();
  auto neighbour = district;
  neighbour.push_back(static_cast<std::uint16_t>(at.back() + 1));
  // Its root not met yet: nothing to compare with.
  CHECK(Meet(gigs, {{under, 99}}).verdict == Verdict::Run);
  // The root phase runs a node: its path learnt.
  const auto learnt = Meet(gigs, {{{1, 4}, gig->root}});
  CHECK(learnt.verdict == Verdict::Run);
  CHECK(learnt.learnt == gig->root);
  CHECK(gigs.RootsMet() == 1);
  // Under its path, its phase not met yet: runs, waiting.
  CHECK(Meet(gigs, {{under, 99}}).verdict == Verdict::Wait);
  // Its phase itself, its resource the one read from the files: refused.
  const auto refused = Meet(gigs, {{at, gig->resource}});
  CHECK(refused.verdict == Verdict::Refuse);
  CHECK(refused.first);
  CHECK(refused.gig == gig);
  CHECK(gigs.Confirmed() == 1);
  // And all under it; nothing beside it.
  const auto again = Meet(gigs, {{under, 99}});
  CHECK(again.verdict == Verdict::Refuse);
  CHECK_FALSE(again.first);
  CHECK(Meet(gigs, {{district, 5}}).verdict == Verdict::Run);
  CHECK(Meet(gigs, {{neighbour, 5}}).verdict == Verdict::Run);
  // None stands any more: everything runs.
  gigs.Set({});
  CHECK(gigs.Empty());
  CHECK(Meet(gigs, {{at, gig->resource}}).verdict == Verdict::Run);
}

TEST_CASE(
    "a gig's phase met as an ancestor confirms it, and another resource there is left running") {
  const auto *gig = GigPhaseOf("sts_wat_kab_02");
  REQUIRE(gig != nullptr);
  const auto ids = std::vector<std::string_view>{"sts_wat_kab_02"};
  const auto own = own::NodePath(gig->path);
  std::vector<std::uint16_t> at{2};
  at.insert(at.end(), own.begin(), own.end());
  auto under = at;
  under.push_back(9);
  {
    // A node of a phase under it, the root and its phase on the stack.
    ApartGigs gigs;
    gigs.Set(ids);
    const auto answer = Meet(gigs, {{under, 7}, {at, gig->resource}, {{2}, gig->root}});
    CHECK(answer.learnt == gig->root);
    CHECK(answer.verdict == Verdict::Refuse);
    CHECK(answer.first);
  }
  {
    // The game's graph is not the files': another resource at its path.
    ApartGigs gigs;
    gigs.Set(ids);
    Meet(gigs, {{{2}, gig->root}});
    const auto answer = Meet(gigs, {{at, 1234}});
    CHECK(answer.verdict == Verdict::Mismatch);
    CHECK(answer.first);
    CHECK(answer.seen == 1234);
    const auto later = Meet(gigs, {{under, 7}});
    CHECK(later.verdict == Verdict::Mismatch);
    CHECK_FALSE(later.first);
    CHECK(gigs.Confirmed() == 0);
    // Set again (a load): the root stays known, the phase is looked at again.
    gigs.Set(ids);
    CHECK(Meet(gigs, {{at, gig->resource}}).verdict == Verdict::Refuse);
  }
}

TEST_CASE("the gigs a save's ledger has made to stand are the ones refused there") {
  carry::Ledger ledger;
  ledger.NoteOwn(21, true, true);  // a gig, made to stand below
  ledger.NoteOwn(22, true, true);  // a gig not standing yet
  ledger.NoteOwn(23, false, true); // an activity, standing
  ledger.OwnApplied(21);
  ledger.OwnApplied(23);
  const auto words = ledger.Pack();
  CHECK(own::StandingGigs(words) == std::vector<std::uint32_t>{21});
  CHECK(own::StandingGigs({}).empty());
}

TEST_CASE("the phases running when the gigs are told confirm them at once") {
  const auto *kabuki = GigPhaseOf("sts_wat_kab_02");
  const auto *other = GigPhaseOf("sts_wat_kab_03");
  const auto *later = GigPhaseOf("sts_wat_kab_04");
  REQUIRE(kabuki != nullptr);
  REQUIRE(other != nullptr);
  REQUIRE(later != nullptr);
  REQUIRE(kabuki->root == other->root);
  const auto ids = std::vector<std::string_view>{"sts_wat_kab_02", "sts_wat_kab_03",
                                                 "sts_wat_kab_04", "sts_hey_rey_09"};
  ApartGigs gigs;
  CHECK(gigs.Set(ids).empty());
  // A gig of two phases counts once.
  CHECK(gigs.Gigs() == 4);
  CHECK(gigs.Size() == 5);
  const auto at = [](std::vector<std::uint16_t> root, const own::GigPhase *gig) {
    for (const auto id : own::NodePath(gig->path))
      root.push_back(id);
    return root;
  };
  const std::vector<std::uint16_t> root{0, 2, 82, 3, 19, 2}, quest{0, 2};
  const auto kabukiAt = at(root, kabuki), otherAt = at(root, other), laterAt = at(root, later);
  // The tree: the root, its gig phase running, another's at its path with
  // another resource; the third not started.
  std::vector<ApartGigs::Met> running{{quest, 0x84642c97f5c71116},
                                      {root, kabuki->root},
                                      {kabukiAt, kabuki->resource},
                                      {otherAt, 7}};
  const auto learnt = gigs.Learn(running);
  REQUIRE(learnt.roots.size() == 1);
  CHECK(learnt.roots[0].resource == kabuki->root);
  CHECK(std::ranges::equal(learnt.roots[0].path, root));
  REQUIRE(learnt.confirmed.size() == 2);
  for (const auto &answer : learnt.confirmed) {
    CHECK(answer.first);
    if (answer.gig == kabuki) {
      CHECK(answer.verdict == Verdict::Refuse);
    } else {
      CHECK(answer.gig == other);
      CHECK(answer.verdict == Verdict::Mismatch);
      CHECK(answer.seen == 7);
    }
  }
  CHECK(gigs.RootsMet() == 1);
  CHECK(gigs.Confirmed() == 1);
  // Its nodes are refused from then on, the mismatched one's run; the one
  // not running is confirmed when it starts.
  auto under = kabukiAt;
  under.push_back(4);
  CHECK(Meet(gigs, {{under, 0}}).verdict == Verdict::Refuse);
  CHECK(Meet(gigs, {{otherAt, 7}}).verdict == Verdict::Mismatch);
  CHECK(Meet(gigs, {{laterAt, later->resource}}).verdict == Verdict::Refuse);
  // Read again: nothing new.
  const auto again = gigs.Learn(running);
  CHECK(again.roots.empty());
  CHECK(again.confirmed.empty());
}

TEST_CASE("a gig of ours under way holds the region until it is over, left or forgotten") {
  own::GigHold hold;
  const proto::Vec3 here{100.f, 200.f, 10.f}, yard{160.f, 260.f, 10.f}, far{400.f, 200.f, 10.f};
  CHECK_FALSE(hold.Update(here, true, false, 0.0)); // none under way
  hold.Moved(7, here, 10.0);
  CHECK(hold.Quest() == 7);
  CHECK(hold.Update(yard, true, false, 60.0)); // the host may come: it goes on
  hold.Moved(7, yard, 300.0);                  // each objective done moves it with us
  CHECK(hold.Update({230.f, 300.f, 10.f}, true, false, 301.0));
  // Its quest over: its last nodes run, then the host's world leads again.
  CHECK(hold.Update(yard, false, false, 310.0));
  CHECK(hold.Update(yard, false, false, 329.0));
  CHECK_FALSE(hold.Update(yard, false, false, 331.0));
  CHECK(hold.Quest() == 0);
  // Left behind half done.
  hold.Moved(7, here, 400.0);
  CHECK_FALSE(hold.Update(far, true, false, 401.0));
  CHECK_FALSE(hold.Update(here, true, false, 402.0)); // back: not before it moves again
  // Nothing of it moved for long: the pair is doing something else.
  hold.Moved(7, here, 500.0);
  CHECK(hold.Update(here, true, false, 500.0 + own::kGigQuiet - 1.0));
  CHECK_FALSE(hold.Update(here, true, false, 501.0 + own::kGigQuiet));
  // The host's story near us comes first.
  hold.Moved(7, here, 2000.0);
  CHECK_FALSE(hold.Update(here, true, true, 2001.0));
  // Another gig's step takes its place.
  hold.Moved(7, here, 3000.0);
  hold.Moved(8, yard, 3010.0);
  CHECK(hold.Quest() == 8);
}

TEST_CASE("an activity's people go while nobody can see them vanish") {
  CHECK(own::PeopleGo(0, -1.f, false)); // none stands here
  CHECK(own::PeopleGo(5, 74.f, false)); // our V has its back to them
  CHECK_FALSE(own::PeopleGo(5, 74.f, true));
  CHECK_FALSE(own::PeopleGo(1, 39.f, false)); // heard and felt, if not seen
  CHECK(own::PeopleGo(1, own::kPeopleUnseen, false));
  CHECK_FALSE(own::PeopleGo(1, -1.f, false)); // how far is not known
}

TEST_CASE("only a gig's objective done while apart is one under way") {
  CHECK(own::GigMoved(3, 3, true));        // a street story's, succeeded
  CHECK(own::GigMoved(4, 3, true));        // a cyberpsycho's
  CHECK_FALSE(own::GigMoved(3, 2, true));  // only offered: active
  CHECK_FALSE(own::GigMoved(3, 3, false)); // near the host: the host's
  CHECK_FALSE(own::GigMoved(0, 3, true));  // the story's
}

TEST_CASE("both players are told of a gig under way before their games link, once an approach") {
  using own::GigNear;
  CHECK(own::GigNearOf(false, 480.f) == GigNear::Nothing);
  CHECK(own::GigNearOf(false, own::kGigNearIn) == GigNear::Say);
  CHECK(own::kGigNearIn > regions::kLinkOut); // told first, and not while still linked
  CHECK(own::GigNearOf(true, 29.f) == GigNear::Nothing);
  CHECK(own::GigNearOf(true, 280.f) == GigNear::Nothing);
  CHECK(own::GigNearOf(true, 301.f) == GigNear::Forget);
  CHECK(own::GigNearOf(false, -1.f) == GigNear::Nothing); // not known
  CHECK(own::GigNearOf(true, -1.f) == GigNear::Nothing);
}
