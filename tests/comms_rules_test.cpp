// The phone's call to a partner and a link's change (core/include/tandem/
// comms.hpp; Comms.reds asks them through TandemCommsRules).

#include "tandem/comms.hpp"

#include <doctest/doctest.h>

#include <string_view>

using namespace tandem;
using comms::LinkNews;
using comms::LinkSetting;
using comms::LinkState;

TEST_CASE("comms rules: the phone's call by the link as it stands") {
  CHECK(comms::PhoneCall(LinkSetting::Off, LinkState::None, false, false) == comms::kCallLinksOff);
  CHECK(comms::PhoneCall(LinkSetting::Off, LinkState::Linked, false, false) ==
        comms::kCallLinksOff);
  // Their request on screen: accepted.
  CHECK(comms::PhoneCall(LinkSetting::Ask, LinkState::Offered, true, false) == comms::kCallAccept);
  // Theirs, not the one offered: answered by the call.
  CHECK(comms::PhoneCall(LinkSetting::Ask, LinkState::Offered, false, false) ==
        static_cast<int>(LinkState::Offered));
  // Ours, still ringing: cancelled; ours with no call: withdrawn, called again.
  CHECK(comms::PhoneCall(LinkSetting::Ask, LinkState::Asking, false, true) ==
        static_cast<int>(LinkState::Asking));
  CHECK(comms::PhoneCall(LinkSetting::Ask, LinkState::Asking, false, false) ==
        comms::kCallWithdrawn + static_cast<int>(LinkState::None));
  CHECK(comms::PhoneCall(LinkSetting::Auto, LinkState::None, false, false) == 0);
  CHECK(comms::PhoneCall(LinkSetting::Auto, LinkState::Linked, false, false) == 3);

  CHECK(comms::CallsOn(LinkState::None));
  CHECK(comms::CallsOn(LinkState::Offered));
  CHECK_FALSE(comms::CallsOn(LinkState::Asking));
  CHECK_FALSE(comms::CallsOn(LinkState::Linked));
  CHECK(std::string_view(comms::CallWhat(LinkState::None)) == "calling");
  CHECK(std::string_view(comms::CallWhat(LinkState::Asking)) == "cancelling our call to");
  CHECK(std::string_view(comms::CallWhat(LinkState::Offered)) == "answering");
  CHECK(std::string_view(comms::CallWhat(LinkState::Linked)) == "hanging up on");

  CHECK(comms::CallNotice(true, LinkState::Asking, LinkSetting::Ask) == 1);
  CHECK(comms::CallNotice(false, LinkState::Asking, LinkSetting::Ask) == 0);
  CHECK(comms::CallNotice(true, LinkState::None, LinkSetting::Auto) == 2);
  CHECK(comms::CallNotice(true, LinkState::None, LinkSetting::Ask) == 0);
  CHECK(comms::CallNotice(true, LinkState::Linked, LinkSetting::Auto) == 0);
}

TEST_CASE("comms rules: the ping key on a partner never ends a link") {
  using comms::PartnerPress;
  using comms::PressOnPartner;
  // Linked, however it began (automatic, asked, theirs accepted), a call on
  // or not: the press is a ping.
  for (const auto setting : {LinkSetting::Auto, LinkSetting::Ask})
    for (const bool ringing : {false, true})
      CHECK(PressOnPartner(setting, LinkState::Linked, ringing) == PartnerPress::Ping);
  for (const auto setting : {LinkSetting::Auto, LinkSetting::Ask}) {
    // Nothing between us, or their request: the phone's call, which asks or
    // accepts, never cancels or hangs up.
    for (const auto state : {LinkState::None, LinkState::Offered}) {
      CHECK(PressOnPartner(setting, state, false) == PartnerPress::Call);
      CHECK(comms::CallsOn(state));
    }
    // Ours: ringing, left alone; not taken, asked again.
    CHECK(PressOnPartner(setting, LinkState::Asking, true) == PartnerPress::Asked);
    CHECK(PressOnPartner(setting, LinkState::Asking, false) == PartnerPress::Call);
    CHECK(comms::PhoneCall(setting, LinkState::Asking, false, false) ==
          comms::kCallWithdrawn + static_cast<int>(LinkState::None));
  }
  for (const auto state :
       {LinkState::None, LinkState::Asking, LinkState::Offered, LinkState::Linked})
    CHECK(PressOnPartner(LinkSetting::Off, state, false) == PartnerPress::LinksOff);
  // The phone ends every link, an automatic one too.
  CHECK(comms::PhoneCall(LinkSetting::Auto, LinkState::Linked, false, false) ==
        static_cast<int>(LinkState::Linked));
  CHECK_FALSE(comms::CallsOn(LinkState::Linked));
}

TEST_CASE("comms rules: what a link's change says, and when a call ends") {
  CHECK(comms::NewsOf(false, LinkState::Linked, LinkState::None, LinkSetting::Ask) ==
        LinkNews::Gone);
  CHECK(comms::NewsOf(true, LinkState::Linked, LinkState::Offered, LinkSetting::Ask) ==
        LinkNews::Linked);
  CHECK(comms::NewsOf(true, LinkState::Offered, LinkState::Linked, LinkSetting::Ask) ==
        LinkNews::Broken);
  CHECK(comms::NewsOf(true, LinkState::None, LinkState::Linked, LinkSetting::Ask) ==
        LinkNews::Broken);
  // A new request of theirs, not the standing consent of a link we broke.
  CHECK(comms::NewsOf(true, LinkState::Offered, LinkState::None, LinkSetting::Ask) ==
        LinkNews::Offer);
  CHECK(comms::NewsOf(true, LinkState::Offered, LinkState::Asking, LinkSetting::Ask) ==
        LinkNews::None);
  CHECK(comms::NewsOf(true, LinkState::Asking, LinkState::None, LinkSetting::Ask) ==
        LinkNews::Sent);
  CHECK(comms::NewsOf(true, LinkState::Asking, LinkState::None, LinkSetting::Auto) ==
        LinkNews::None);
  CHECK(comms::NewsOf(true, LinkState::None, LinkState::Asking, LinkSetting::Ask) ==
        LinkNews::None);

  CHECK(comms::CallEnds(LinkState::None, LinkState::Offered, false));
  CHECK(comms::CallEnds(LinkState::None, LinkState::Asking, false));
  CHECK_FALSE(comms::CallEnds(LinkState::None, LinkState::Asking, true));
  CHECK(comms::CallEnds(LinkState::None, LinkState::Offered, true));
  CHECK_FALSE(comms::CallEnds(LinkState::Linked, LinkState::None, false));
}

TEST_CASE("comms rules: the call view's time, by its mode") {
  CHECK_FALSE(comms::CallLapsed(2, 30.f, 10.f, false));
  CHECK(comms::CallLapsed(2, 30.5f, 10.f, false));
  CHECK_FALSE(comms::CallLapsed(3, 18.f, 10.f, false));
  CHECK(comms::CallLapsed(3, 18.5f, 10.f, false));
  CHECK_FALSE(comms::CallLapsed(3, 39.f, 10.f, true));
  CHECK(comms::CallLapsed(3, 40.5f, 10.f, true));
  CHECK_FALSE(comms::CallLapsed(4, 12.f, 10.f, false));
  CHECK(comms::CallLapsed(4, 12.5f, 10.f, false));
  // A clock gone back (a load): over, whatever the mode.
  CHECK(comms::CallLapsed(2, 5.f, 10.f, false));
  CHECK(comms::CallLapsed(3, 5.f, 10.f, true));
  // Ringing (theirs) has no time of its own.
  CHECK_FALSE(comms::CallLapsed(1, 100.f, 10.f, false));
}

TEST_CASE("a passenger's waypoint offered to the driver") {
  using comms::Follow;
  using comms::FollowStep;
  CHECK(FollowStep(false, true, false, 10.f, 10.f) == Follow::Keep);
  CHECK(FollowStep(false, true, false, 24.9f, 10.f) == Follow::Keep);
  CHECK(FollowStep(false, true, false, 25.f, 10.f) == Follow::Over);
  CHECK(FollowStep(true, true, false, 12.f, 10.f) == Follow::Track);
  // Pressed on its last frame: taken.
  CHECK(FollowStep(true, true, false, 25.f, 10.f) == Follow::Track);
  // The pin gone, its player out of the car, a call on the key: no answer.
  CHECK(FollowStep(true, false, false, 12.f, 10.f) == Follow::Over);
  CHECK(FollowStep(true, true, true, 12.f, 10.f) == Follow::Over);
  // A new world's clock.
  CHECK(FollowStep(false, true, false, 5.f, 10.f) == Follow::Over);
}

TEST_CASE("comms rules: the ping key's hint shows once, in a quiet moment") {
  using comms::Tip;
  using comms::TipStep;
  // 3 s of calm, then 12 s on screen, then never again.
  CHECK(TipStep(true, false, true, false, 12.9f, 10.f) == Tip::Keep);
  CHECK(TipStep(true, false, true, false, 13.f, 10.f) == Tip::Show);
  CHECK(TipStep(true, true, true, false, 24.9f, 13.f) == Tip::Keep);
  CHECK(TipStep(true, true, true, false, 25.f, 13.f) == Tip::Seen);
  // A fight: off, still owed.
  CHECK(TipStep(true, true, false, false, 15.f, 13.f) == Tip::Hide);
  CHECK(TipStep(true, false, false, false, 99.f, 10.f) == Tip::Keep);
  // The key pressed, the hint up or not: known.
  CHECK(TipStep(true, true, true, true, 14.f, 13.f) == Tip::Seen);
  CHECK(TipStep(true, false, false, true, 14.f, 13.f) == Tip::Seen);
  // Seen, or pings off: nothing, and nothing left on screen.
  CHECK(TipStep(false, false, true, true, 99.f, 0.f) == Tip::Keep);
  CHECK(TipStep(false, true, true, false, 99.f, 0.f) == Tip::Hide);
}
