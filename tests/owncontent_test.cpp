// A guest's own content done apart in a session, and made to stand at home
// (docs/architecture/quest-carryover.md, "A guest's own content at home").

#include "tandem/carryover.hpp"
#include "tandem/owncontent.hpp"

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
