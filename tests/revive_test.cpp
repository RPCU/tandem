// Down, revive, respawn's rules without the game (docs/architecture/revive.md):
// what a death becomes, how a revive is held, done or waits, when an out V
// respawns and where, when a downed V dies, what is sent and shown.

#include "tandem/revive.hpp"

#include <doctest/doctest.h>

#include <array>
#include <cstdint>
#include <limits>

using namespace tandem;
using revive::Done;
using revive::Fall;
using revive::Hold;
using revive::NoSpot;
using revive::Spot;
using revive::Waiting;

TEST_CASE("revive: clocks") {
  CHECK(revive::Every(10.5f, 10.0f, revive::kSampleEvery));
  CHECK_FALSE(revive::Every(10.49f, 10.0f, revive::kSampleEvery));
  CHECK(revive::Every(1.0f, 0.0f, revive::kDropEvery));
  CHECK(revive::kSpeedEvery == 0.25f);
  CHECK(revive::kFootEvery == 0.5f);
  CHECK(revive::kMarkEvery == 2.0f);
  // A timer of 0 is none.
  CHECK_FALSE(revive::Due(0.0f, 100.0f));
  CHECK(revive::Due(5.0f, 5.0f));
  CHECK_FALSE(revive::Due(5.0f, 4.9f));
  CHECK(revive::Started(-1.0f, 7.0f) == 7.0f);
  CHECK(revive::Started(3.0f, 7.0f) == 3.0f);
  CHECK(revive::Started(0.0f, 7.0f) == 0.0f);
  CHECK(revive::Dt(5.0f, 0.0f) == 0.0f);
  CHECK(revive::Dt(5.0f, 4.75f) == 0.25f);
}

TEST_CASE("revive: our V's protection and its holds") {
  CHECK(revive::AtFloor(1.1f, false));
  CHECK(revive::AtFloor(0.0f, false));
  CHECK_FALSE(revive::AtFloor(1.2f, false));
  // Kept alive there by the game itself (a quest's Immortal, a fist fight's
  // last point): V stands, as vanilla's.
  CHECK_FALSE(revive::AtFloor(1.1f, true));
  CHECK_FALSE(revive::AtFloor(0.25f, true));
  // Another player here, or down, or being stood up.
  CHECK(revive::Protect(1, revive::kUp, false));
  CHECK(revive::Protect(0, revive::kDown, false));
  CHECK(revive::Protect(0, revive::kOut, false));
  CHECK(revive::Protect(0, revive::kUp, true));
  CHECK_FALSE(revive::Protect(0, revive::kUp, false));
  CHECK(revive::Held(revive::kDown, false));
  CHECK(revive::Held(revive::kOut, false));
  CHECK_FALSE(revive::Held(revive::kDown, true));
  CHECK_FALSE(revive::Held(revive::kUp, false));
  CHECK(revive::KeepsWorld(revive::kDown, false));
  CHECK_FALSE(revive::KeepsWorld(revive::kDown, true));
  CHECK_FALSE(revive::KeepsWorld(revive::kUp, false));
  CHECK_FALSE(revive::WasDown(revive::kUp, false, false, false));
  CHECK(revive::WasDown(revive::kDown, false, false, false));
  CHECK(revive::WasDown(revive::kUp, true, false, false));
  CHECK(revive::WasDown(revive::kUp, false, true, false));
  CHECK(revive::WasDown(revive::kUp, false, false, true));
  CHECK(revive::SeatsWhenUp(true, revive::kUp, false));
  CHECK_FALSE(revive::SeatsWhenUp(false, revive::kUp, false));
  CHECK_FALSE(revive::SeatsWhenUp(true, revive::kDown, false));
  CHECK_FALSE(revive::SeatsWhenUp(true, revive::kUp, true));
}

TEST_CASE("revive: up again, what the death put on taken off, the rest kept") {
  // The death added one stack to none, or one to the save's own.
  CHECK(revive::StacksOff(true, 0, 1) == 1);
  CHECK(revive::StacksOff(true, 1, 2) == 1);
  // Not stackable: the save's own stack refreshed, none added; or gone since.
  CHECK(revive::StacksOff(true, 1, 1) == 0);
  CHECK(revive::StacksOff(true, 2, 1) == 0);
  // No death seen (Second Heart, a test's god mode): nothing is ours.
  CHECK(revive::StacksOff(false, 0, 1) == 0);
  // The phone forced hidden by the death: back as it was.
  CHECK(revive::PhoneViewBack(true, 0, revive::kPhoneForceHide) == 0);
  CHECK(revive::PhoneViewBack(true, 1, revive::kPhoneForceHide) == 1);
  // Hidden before the death, changed since, or no death seen: left.
  CHECK(revive::PhoneViewBack(true, revive::kPhoneForceHide, revive::kPhoneForceHide) == -1);
  CHECK(revive::PhoneViewBack(true, 0, 1) == -1);
  CHECK(revive::PhoneViewBack(false, 0, revive::kPhoneForceHide) == -1);
}

TEST_CASE("revive: every death's record given back, a second death before getting up kept") {
  // The script's record (PlayerPuppet.OnDeath's wrap, TandemRevive.TakeOffDeath)
  // over a save that holds one BlockAllMenu stack: each death adds one of
  // each restriction and forces the phone hidden.
  struct V {
    std::uint32_t menus = 1, phones = 0;
    std::int32_t view = 0;
    bool held = false;
    std::uint32_t heldMenus = 0, heldPhones = 0;
    std::int32_t heldView = 0;
    void Dies() {
      if (revive::RecordsDeath(held)) {
        held = true;
        heldMenus = menus;
        heldPhones = phones;
        heldView = view;
      }
      ++menus;
      ++phones;
      view = revive::kPhoneForceHide;
    }
    void GetsUp() {
      const bool seen = held;
      held = false;
      menus -= revive::StacksOff(seen, heldMenus, menus);
      phones -= revive::StacksOff(seen, heldPhones, phones);
      if (const auto back = revive::PhoneViewBack(seen, heldView, view); back >= 0)
        view = back;
    }
  };
  V v;
  // Down, revived; down again right after (out), respawned: as before both.
  v.Dies();
  v.GetsUp();
  CHECK((v.menus == 1 && v.phones == 0 && v.view == 0));
  v.Dies();
  CHECK(v.heldMenus == 1);
  v.GetsUp();
  CHECK((v.menus == 1 && v.phones == 0 && v.view == 0 && !v.held));
  // A second death before getting up keeps the first record: both taken off.
  v.Dies();
  v.Dies();
  CHECK((v.heldMenus == 1 && v.heldPhones == 0));
  v.GetsUp();
  CHECK((v.menus == 1 && v.phones == 0 && v.view == 0));
  // A record not given back (no session: the game's own stand-up) is
  // dropped by the resurrection, so the next death records anew.
  CHECK(revive::RecordsDeath(false));
  CHECK_FALSE(revive::RecordsDeath(true));
}

TEST_CASE("revive: up again, at 40 % ours, 20 % Second Heart's, a grace of 3 s") {
  CHECK(revive::UpHealth(true, true) == 40.0f);
  CHECK(revive::UpHealth(true, false) == 40.0f);
  CHECK(revive::UpHealth(false, true) == 20.0f);
  CHECK(revive::UpHealth(false, false) == -1.0f);
  CHECK(revive::kGrace == 3.0f);
  CHECK(revive::kUpCheck == 2.0f);
  CHECK(revive::GraceOver(true, revive::kUp, 13.0f, 13.0f));
  CHECK_FALSE(revive::GraceOver(true, revive::kUp, 13.0f, 12.9f));
  // No grace set, not invulnerable, or down again meanwhile.
  CHECK_FALSE(revive::GraceOver(true, revive::kUp, 0.0f, 13.0f));
  CHECK_FALSE(revive::GraceOver(false, revive::kUp, 13.0f, 20.0f));
  CHECK_FALSE(revive::GraceOver(true, revive::kDown, 13.0f, 20.0f));
}

TEST_CASE("revive: a death becomes down, out, or the session's loss") {
  const float never = -1000.0f;
  // Not ours: nobody else (not protected), or already down.
  CHECK(revive::FallOf(false, revive::kUp, 1, false, false, false, 50.0f, never) == Fall::None);
  CHECK(revive::FallOf(true, revive::kDown, 1, false, false, false, 50.0f, never) == Fall::None);
  // Nobody up: the host dies (the session is lost), a guest waits out.
  CHECK(revive::FallOf(true, revive::kUp, 0, true, false, false, 50.0f, never) == Fall::HostDies);
  CHECK(revive::FallOf(true, revive::kUp, 0, false, false, false, 50.0f, never) == Fall::OutAlone);
  // Nobody up wins over a test's out (which is kept for the next fall).
  CHECK(revive::FallOf(true, revive::kUp, 0, false, true, true, 50.0f, never) == Fall::OutAlone);
  CHECK(revive::FallOf(true, revive::kUp, 1, false, true, false, 50.0f, never) == Fall::OutTest);
  // Killed outright (a quest's kill, a car blown up under it): the host's V
  // dies the game's way (its death screen and reload, the quest's end of a
  // run), a guest's is out.
  CHECK(revive::FallOf(true, revive::kUp, 1, true, false, true, 50.0f, never) == Fall::HostDies);
  CHECK(revive::FallOf(true, revive::kUp, 1, false, false, true, 50.0f, never) == Fall::OutKilled);
  CHECK(revive::FallOf(true, revive::kUp, 1, false, false, true, 399.9f, 100.0f) ==
        Fall::OutKilled);
  // Down again within 5 minutes of a revive: out.
  CHECK(revive::FallOf(true, revive::kUp, 1, false, false, false, 399.9f, 100.0f) ==
        Fall::OutAgain);
  CHECK(revive::FallOf(true, revive::kUp, 1, false, false, false, 400.0f, 100.0f) == Fall::Down);
  CHECK(revive::FallOf(true, revive::kUp, 2, false, false, false, 50.0f, never) == Fall::Down);
  CHECK(revive::LifeAfter(Fall::Down) == revive::kDown);
  CHECK(revive::LifeAfter(Fall::OutAlone) == revive::kOut);
  CHECK(revive::LifeAfter(Fall::OutTest) == revive::kOut);
  CHECK(revive::LifeAfter(Fall::OutKilled) == revive::kOut);
  CHECK(revive::LifeAfter(Fall::OutAgain) == revive::kOut);
  CHECK(revive::LifeAfter(Fall::None) == revive::kUp);
  CHECK(revive::LifeAfter(Fall::HostDies) == revive::kUp);
  CHECK(revive::DownNotice(revive::kDown, 1) == 0);
  CHECK(revive::DownNotice(revive::kDown, 0) == 1);
  CHECK(revive::DownNotice(revive::kOut, 2) == 2);
  CHECK(revive::DownNotice(revive::kOut, 0) == 3);
}

TEST_CASE("revive: down, the view is said 1 s in, water looked at twice a second") {
  CHECK_FALSE(revive::ViewDue(false, 10.9f, 10.0f));
  CHECK(revive::ViewDue(false, 11.0f, 10.0f));
  CHECK_FALSE(revive::ViewDue(true, 20.0f, 10.0f));
  CHECK(revive::WaterDue(0.0f, 10.5f, 10.0f));
  CHECK_FALSE(revive::WaterDue(0.0f, 10.4f, 10.0f));
  // Being placed: not.
  CHECK_FALSE(revive::WaterDue(11.0f, 20.0f, 10.0f));
}

TEST_CASE("revive: down 120 s with nobody reviving it, our V is out") {
  CHECK(revive::kDownFor == 120.0f);
  CHECK_FALSE(revive::GivesUp(revive::kDown, false, 129.9f, 10.0f));
  CHECK(revive::GivesUp(revive::kDown, false, 130.0f, 10.0f));
  // A revive under way holds it down; out already, or up: nothing.
  CHECK_FALSE(revive::GivesUp(revive::kDown, true, 500.0f, 10.0f));
  CHECK_FALSE(revive::GivesUp(revive::kOut, false, 500.0f, 10.0f));
  CHECK_FALSE(revive::GivesUp(revive::kUp, false, 500.0f, 10.0f));
}

TEST_CASE("revive: a downed V is told how long it lies there, while nobody revives it") {
  using revive::DownLeft;
  CHECK(DownLeft(revive::kDown, false, 1, 10.0f, 10.0f) == 120);
  CHECK(DownLeft(revive::kDown, false, 1, 10.5f, 10.0f) == 120);
  CHECK(DownLeft(revive::kDown, false, 1, 100.0f, 10.0f) == 30);
  CHECK(DownLeft(revive::kDown, false, 1, 129.9f, 10.0f) == 1);
  // At 0 it is out (GivesUp); never under, nor over on a clock gone back.
  CHECK(DownLeft(revive::kDown, false, 1, 500.0f, 10.0f) == 0);
  CHECK(DownLeft(revive::kDown, false, 1, 5.0f, 10.0f) == 120);
  // Being revived, nobody up to get up beside, out or up: nothing to count.
  CHECK(DownLeft(revive::kDown, true, 1, 50.0f, 10.0f) == -1);
  CHECK(DownLeft(revive::kDown, false, 0, 50.0f, 10.0f) == -1);
  CHECK(DownLeft(revive::kOut, false, 1, 50.0f, 10.0f) == -1);
  CHECK(DownLeft(revive::kUp, false, 1, 50.0f, 10.0f) == -1);
}

TEST_CASE("revive: alone and down, our V dies after 3 s, 120 s after a lost session") {
  CHECK(revive::AloneFor(false) == 3.0f);
  CHECK(revive::AloneFor(true) == 120.0f);
  CHECK_FALSE(revive::AloneDies(false, 12.9f, 10.0f));
  CHECK(revive::AloneDies(false, 13.0f, 10.0f));
  CHECK_FALSE(revive::AloneDies(true, 129.0f, 10.0f));
  CHECK(revive::AloneDies(true, 130.0f, 10.0f));
  // Back in the host's session after its reload: once its V is up and seen.
  CHECK(revive::BackAfterLoss(true, revive::kUp, 1.0f));
  CHECK_FALSE(revive::BackAfterLoss(false, revive::kUp, 1.0f));
  CHECK_FALSE(revive::BackAfterLoss(true, revive::kDown, 1.0f));
  CHECK_FALSE(revive::BackAfterLoss(true, revive::kUp, 0.0f));
  // ...up beside it where it reloaded: its spot on foot seen since the
  // loss, else after 5 s its last one (its old world's).
  CHECK(revive::kReloadSpotWait == 5.0f);
  CHECK(revive::AfterLossWaits(false, 104.9f, 100.0f));
  CHECK_FALSE(revive::AfterLossWaits(false, 105.0f, 100.0f));
  CHECK_FALSE(revive::AfterLossWaits(true, 100.0f, 100.0f));
}

TEST_CASE("revive: a reviver silent 40 s after its start reviving us no more") {
  CHECK(revive::kReviverStale == 40.0f);
  CHECK_FALSE(revive::ReviverStale(50.0f, 10.0f));
  CHECK(revive::ReviverStale(50.5f, 10.0f));
  // (A hold restarted is a new start.)
  CHECK_FALSE(revive::ReviverStale(50.5f, 45.0f));
}

TEST_CASE("revive: a reviver's start, its bar, its done within 4 m") {
  CHECK(revive::ShowsStart(0, 7));
  CHECK(revive::ShowsStart(7, 7));
  CHECK_FALSE(revive::ShowsStart(3, 7));
  CHECK(revive::Progress(15.0f, 10.0f) == 0.5f);
  CHECK(revive::Progress(20.0f, 10.0f) == 1.0f);
  CHECK(revive::SeenDistance(1.0f, 3.0f) == 3.0f);
  CHECK(revive::SeenDistance(0.0f, 3.0f) == -1.0f);
  CHECK(revive::DoneOf(4.0f, 0.0f, false) == Done::Revived);
  CHECK(revive::DoneOf(4.01f, 0.0f, false) == Done::Refused);
  CHECK(revive::DoneOf(-1.0f, 0.0f, false) == Done::Refused);
  // Seated in a car still moving: it waits; on foot a speed is no matter.
  CHECK(revive::DoneOf(2.0f, 1.5f, true) == Done::Waits);
  CHECK(revive::DoneOf(2.0f, 1.0f, true) == Done::Revived);
  CHECK(revive::DoneOf(2.0f, 5.0f, false) == Done::Revived);
  // A waiting done: taken once the car stops, dropped when its reviver goes
  // or after 30 s.
  CHECK(revive::WaitingOf(true, 20.0f, 10.0f, 1.0f) == Waiting::Go);
  CHECK(revive::WaitingOf(true, 20.0f, 10.0f, 1.5f) == Waiting::Keep);
  CHECK(revive::WaitingOf(false, 20.0f, 10.0f, 0.0f) == Waiting::Drop);
  CHECK(revive::WaitingOf(true, 40.0f, 10.0f, 1.5f) == Waiting::Keep);
  CHECK(revive::WaitingOf(true, 40.1f, 10.0f, 0.0f) == Waiting::Drop);
}

TEST_CASE("revive: out, up beside the nearest partner up, 3 s calm or 30 s out") {
  CHECK(revive::Calm(0));
  CHECK_FALSE(revive::Calm(revive::kFights));
  CHECK(revive::CalmSince(false, 5.0f, 9.0f) == -1.0f);
  CHECK(revive::CalmSince(true, -1.0f, 9.0f) == 9.0f);
  CHECK(revive::CalmSince(true, 5.0f, 9.0f) == 5.0f);
  // (The game's clock is never 0 when a V goes down: from 100 s here.)
  CHECK(revive::RespawnWhy(true, 113.0f, 110.0f, 100.0f) == 1);
  CHECK(revive::RespawnWhy(true, 112.9f, 110.0f, 100.0f) == 0);
  CHECK(revive::RespawnWhy(false, 129.9f, -1.0f, 100.0f) == 0);
  // A lost line: 12 s gone when it goes, 12 s gone when it is back; with less
  // than 10 s left, 10 s; never down in the time to come.
  float downAt = 100.0f;
  for (float now = 112.0f; now < 172.0f; now += 0.5f)
    downAt = revive::DownAtWaiting(downAt, 0.5f, now);
  CHECK(171.5f - downAt == doctest::Approx(11.5f));
  CHECK(revive::DownAtWaiting(100.0f, 0.5f, 128.0f) == doctest::Approx(108.0f));
  CHECK(revive::DownAtWaiting(100.0f, 9.0f, 100.0f) == doctest::Approx(100.0f));
  CHECK(revive::RespawnWhy(false, 130.0f, -1.0f, 100.0f) == 2);
  // Calm wins when both hold.
  CHECK(revive::RespawnWhy(true, 140.0f, 110.0f, 100.0f) == 1);
  const std::array<std::int32_t, 4> lives{revive::kUp, revive::kDown, revive::kUp, revive::kUp};
  const std::array<float, 4> distances{9.0f, 1.0f, -1.0f, 4.0f};
  CHECK(revive::NearestUp(lives, distances) == 3);
  // Unseen or down: none; a tie keeps the first.
  const std::array<std::int32_t, 2> down{revive::kDown, revive::kUp};
  const std::array<float, 2> unseen{1.0f, -1.0f};
  CHECK(revive::NearestUp(down, unseen) == -1);
  const std::array<std::int32_t, 2> up{revive::kUp, revive::kUp};
  const std::array<float, 2> tie{2.0f, 2.0f};
  CHECK(revive::NearestUp(up, tie) == 0);
  CHECK(revive::NearestUp({}, {}) == -1);
  CHECK(revive::SeatFits(true, false));
  CHECK_FALSE(revive::SeatFits(true, true));
  CHECK_FALSE(revive::SeatFits(false, false));
}

TEST_CASE("revive: where a respawn puts you") {
  // Its last spot on foot first; beside its car once (nearly) stopped and
  // dry; none under a test's "nospot".
  CHECK(revive::SpotOf(true, false, true, 10.0f, true) == Spot::Foot);
  CHECK(revive::SpotOf(true, true, false, 0.0f, false) == Spot::None);
  CHECK(revive::SpotOf(false, false, true, 2.0f, false) == Spot::BesideCar);
  CHECK(revive::SpotOf(false, false, true, 2.1f, false) == Spot::None);
  CHECK(revive::SpotOf(false, false, true, 0.0f, true) == Spot::None);
  CHECK(revive::SpotOf(false, true, true, 0.0f, false) == Spot::None);
  CHECK(revive::SpotOf(false, false, false, 0.0f, false) == Spot::None);
  CHECK(revive::Moving(true, false, false, 2.1f));
  CHECK_FALSE(revive::Moving(true, false, false, 2.0f));
  CHECK_FALSE(revive::Moving(true, true, false, 9.0f));
  CHECK_FALSE(revive::Moving(true, false, true, 9.0f));
  CHECK_FALSE(revive::Moving(false, false, false, 9.0f));
  // No spot: 10 s for one beside a moving car or where leaving is refused;
  // then near (refused) or far.
  CHECK(revive::NoSpotOf(true, false, 19.9f, 10.0f) == NoSpot::Wait);
  CHECK(revive::NoSpotOf(false, true, 19.9f, 10.0f) == NoSpot::Wait);
  CHECK(revive::NoSpotOf(true, false, 20.0f, 10.0f) == NoSpot::Far);
  CHECK(revive::NoSpotOf(true, true, 20.0f, 10.0f) == NoSpot::Near);
  CHECK(revive::NoSpotOf(false, false, 10.0f, 10.0f) == NoSpot::Far);
  CHECK(revive::NoSpotWhy(true, true, true, true) == 0);
  CHECK(revive::NoSpotWhy(false, true, true, true) == 1);
  CHECK(revive::NoSpotWhy(false, false, true, true) == 2);
  CHECK(revive::NoSpotWhy(false, false, false, true) == 3);
  CHECK(revive::NoSpotWhy(false, false, false, false) == 4);
  // A partner's spot on foot: seen, up, no seat, no ride, on the ground,
  // in our city, its body in sight.
  CHECK(revive::FootFit(true, revive::kUp, false, 0, 0, false, false));
  CHECK_FALSE(revive::FootFit(false, revive::kUp, false, 0, 0, false, false));
  CHECK_FALSE(revive::FootFit(true, revive::kDown, false, 0, 0, false, false));
  CHECK_FALSE(revive::FootFit(true, revive::kUp, true, 0, 0, false, false));
  CHECK_FALSE(revive::FootFit(true, revive::kUp, false, 1, 0, false, false));
  CHECK_FALSE(revive::FootFit(true, revive::kUp, false, 0, 2, false, false));
  CHECK_FALSE(revive::FootFit(true, revive::kUp, false, 0, 0, true, false));
  CHECK_FALSE(revive::FootFit(true, revive::kUp, false, 0, 0, false, true));
  CHECK(revive::Speed(1.0f, 0.25f, true, true) == 4.0f);
  CHECK(revive::Speed(1.0f, 0.25f, false, true) == 0.0f);
  CHECK(revive::Speed(1.0f, 0.25f, true, false) == 0.0f);
  // A gap of 2 s: no speed (a hitch, a load).
  CHECK(revive::Speed(8.0f, 2.0f, true, true) == 0.0f);
  CHECK(revive::Speed(8.0f, 1.9f, true, true) == 8.0f / 1.9f);
}

TEST_CASE("revive: down in a car, in deep water, the far respawn's ripperdoc and wait") {
  CHECK(revive::CarOut(true, true, true, 2.0f) == 1);
  CHECK(revive::CarOut(false, true, true, 0.0f) == 2);
  CHECK(revive::CarOut(false, false, true, 0.0f) == 3);
  CHECK(revive::CarOut(false, false, false, 0.0f) == 0);
  // Still moving: stays seated.
  CHECK(revive::CarOut(true, false, false, 2.1f) == 0);
  CHECK(revive::HeadUnder(1.7f));
  CHECK_FALSE(revive::HeadUnder(1.69f));
  CHECK(revive::FloorDeep(1.8f));
  CHECK_FALSE(revive::FloorDeep(1.79f));
  // The nearest ripperdoc our map shows: undiscovered (3) and unknown (-1)
  // pins never, completed, default and discovered alike.
  {
    const std::int32_t phases[] = {3, 2, -1, 0, 1};
    const float distances[] = {10.0f, 400.0f, 20.0f, 300.0f, 350.0f};
    CHECK(revive::FarRipperdoc(phases, distances, false) == 3);
    CHECK(revive::FarRipperdoc(phases, distances, true) == -1);
    const std::int32_t hidden[] = {3, -1, 2};
    const float far[] = {1.0f, 2.0f, -3.0f};
    CHECK(revive::FarRipperdoc(hidden, far, false) == -1);
    // A phase no pin of the map is hidden by (Count, Invalid): shown
    // (revive-water 2026-12-21: 13 pins, none undiscovered, none taken).
    const std::int32_t unphased[] = {5, 4};
    const float near[] = {40.0f, 30.0f};
    CHECK(revive::FarRipperdoc(unphased, near, false) == 1);
    CHECK(revive::FarRipperdoc({}, {}, false) == -1);
    CHECK(revive::RipperdocLeftOut(1, 10.0f) == revive::kPinShown);
    CHECK(revive::RipperdocLeftOut(5, 0.0f) == revive::kPinShown);
    CHECK(revive::RipperdocLeftOut(3, 10.0f) == revive::kPinUndiscovered);
    CHECK(revive::RipperdocLeftOut(-1, 10.0f) == revive::kPinNoPhase);
    CHECK(revive::RipperdocLeftOut(0, -1.0f) == revive::kPinNoDistance);
    CHECK(revive::RipperdocLeftOut(0, std::numeric_limits<float>::quiet_NaN()) ==
          revive::kPinNoDistance);
    // The saved point-of-interest phase before the pin's own (Invalid on
    // 2.51): undiscovered there is left out; saved inactive is undiscovered;
    // none saved (-1) or a saved phase past 3 keeps the pin's.
    CHECK(revive::RipperdocPhase(5, 3, true, -1) == 3);
    CHECK(revive::RipperdocPhase(5, 2, true, -1) == 2);
    CHECK(revive::RipperdocPhase(5, 0, false, -1) == 0);
    CHECK(revive::RipperdocPhase(5, 5, false, -1) == 3);
    CHECK(revive::RipperdocPhase(5, 5, true, -1) == 5);
    CHECK(revive::RipperdocPhase(5, -1, false, -1) == 5);
    CHECK(revive::RipperdocPhase(1, -1, true, -1) == 1);
    // No saved state (every ripperdoc on 2.51): a journal entry Inactive is
    // undiscovered; Active, Succeeded, Failed, Undefined or not read keep
    // the pin's own phase.
    CHECK(revive::RipperdocPhase(5, -1, false, 1) == 3);
    CHECK(revive::RipperdocPhase(5, -1, false, 2) == 5);
    CHECK(revive::RipperdocPhase(5, -1, false, 3) == 5);
    CHECK(revive::RipperdocPhase(5, -1, false, 4) == 5);
    CHECK(revive::RipperdocPhase(5, -1, false, 0) == 5);
    // A saved phase still comes first.
    CHECK(revive::RipperdocPhase(5, 2, true, 1) == 2);
    // Ties: the first.
    const std::int32_t two[] = {2, 2};
    const float same[] = {5.0f, 5.0f};
    CHECK(revive::FarRipperdoc(two, same, false) == 0);
  }
  CHECK(revive::FarUp(-1.0f, 129.9f, 100.0f) == 0);
  CHECK(revive::FarUp(-1.0f, 130.0f, 100.0f) == 2);
  CHECK(revive::FarUp(110.0f, 111.4f, 100.0f) == 0);
  CHECK(revive::FarUp(110.0f, 111.5f, 100.0f) == 1);
  // Ended late, past the 30 s: still the end it saw.
  CHECK(revive::FarUp(129.0f, 131.0f, 100.0f) == 1);
}

TEST_CASE("revive: who our V may revive, and from how near") {
  CHECK(revive::Able(revive::kUp, 2, false, false));
  CHECK_FALSE(revive::Able(revive::kDown, 2, false, false));
  CHECK_FALSE(revive::Able(revive::kUp, 0, false, false));
  CHECK_FALSE(revive::Able(revive::kUp, 2, true, false));
  CHECK_FALSE(revive::Able(revive::kUp, 2, false, true));
  CHECK(revive::Revivable(revive::kDown, true, false));
  CHECK_FALSE(revive::Revivable(revive::kOut, true, false));
  CHECK_FALSE(revive::Revivable(revive::kDown, false, false));
  CHECK_FALSE(revive::Revivable(revive::kDown, true, true));
  CHECK(revive::GamePrompt(false, 0, true));
  CHECK_FALSE(revive::GamePrompt(true, 0, true));
  CHECK_FALSE(revive::GamePrompt(false, 3, true));
  CHECK_FALSE(revive::GamePrompt(false, 0, false));
  // On foot within 2 m; seated within 2.5 m, facing it, its car stopped.
  CHECK(revive::Closer(2.0f, -1.0f, false, false, 9.0f));
  CHECK_FALSE(revive::Closer(2.01f, -1.0f, false, false, 0.0f));
  CHECK(revive::Closer(2.5f, -1.0f, true, true, 1.0f));
  CHECK_FALSE(revive::Closer(2.51f, -1.0f, true, true, 0.0f));
  CHECK_FALSE(revive::Closer(1.0f, -1.0f, true, false, 0.0f));
  CHECK_FALSE(revive::Closer(1.0f, -1.0f, true, true, 1.1f));
  // Nearer than the best so far only.
  CHECK(revive::Closer(1.0f, 1.5f, false, false, 0.0f));
  CHECK_FALSE(revive::Closer(1.5f, 1.5f, false, false, 0.0f));
  CHECK(revive::Faces(0.5f));
  CHECK_FALSE(revive::Faces(0.49f));
  CHECK(revive::PressStarts(4, true, 0, revive::kDown));
  CHECK_FALSE(revive::PressStarts(0, true, 0, revive::kDown));
  CHECK_FALSE(revive::PressStarts(4, false, 0, revive::kDown));
  CHECK_FALSE(revive::PressStarts(4, true, 5, revive::kDown));
  CHECK_FALSE(revive::PressStarts(4, true, 0, revive::kUp));
  CHECK(revive::PromptAgain(4, 3, 10.0f, 10.0f));
  CHECK_FALSE(revive::PromptAgain(4, 4, 10.2f, 10.0f));
  CHECK(revive::PromptAgain(4, 4, 10.25f, 10.0f));
}

TEST_CASE("revive: our hold, 10 s, let go past 2.5 m (3 m seated), when hit, paused") {
  CHECK(revive::HoldLeft(0, 0, 105.0f, 100.0f) == -1.0f);
  CHECK(revive::HoldLeft(3, 4, 105.0f, 100.0f) == -1.0f);
  CHECK(revive::HoldLeft(3, 3, 104.0f, 100.0f) == 6.0f);
  CHECK(revive::HoldLeft(3, 3, 114.0f, 100.0f) == 0.0f);
  const auto hold = [](bool able, std::int32_t life, float distance, bool seated, bool test,
                       float now, float health, float speed) {
    return revive::HoldOf(able, life, distance, seated, test, now, 10.0f, health, 50.0f, speed);
  };
  CHECK(hold(true, revive::kDown, 1.0f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Runs);
  CHECK(hold(true, revive::kDown, 1.0f, false, false, 20.0f, 50.0f, 0.0f) == Hold::Done);
  CHECK(hold(false, revive::kDown, 1.0f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Gone);
  CHECK(hold(true, revive::kUp, 1.0f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Gone);
  // No puppet.
  CHECK(hold(true, revive::kDown, -1.0f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Gone);
  CHECK(hold(true, revive::kDown, 2.5f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Runs);
  CHECK(hold(true, revive::kDown, 2.6f, false, false, 15.0f, 50.0f, 0.0f) == Hold::Away);
  CHECK(hold(true, revive::kDown, 3.0f, true, false, 15.0f, 50.0f, 0.0f) == Hold::Runs);
  CHECK(hold(true, revive::kDown, 3.1f, true, false, 15.0f, 50.0f, 0.0f) == Hold::Away);
  // A test hold settles 2 s after its teleport.
  CHECK(hold(true, revive::kDown, 9.0f, false, true, 11.9f, 50.0f, 0.0f) == Hold::Runs);
  CHECK(hold(true, revive::kDown, 9.0f, false, true, 12.0f, 50.0f, 0.0f) == Hold::Away);
  // Hit: half a point of health lost.
  CHECK(hold(true, revive::kDown, 1.0f, false, false, 15.0f, 49.5f, 0.0f) == Hold::Runs);
  CHECK(hold(true, revive::kDown, 1.0f, false, false, 15.0f, 49.4f, 0.0f) == Hold::Hit);
  // Their car moves: paused; on foot, a speed is no matter.
  CHECK(hold(true, revive::kDown, 1.0f, true, false, 25.0f, 50.0f, 1.1f) == Hold::Paused);
  CHECK(hold(true, revive::kDown, 1.0f, false, false, 15.0f, 50.0f, 9.0f) == Hold::Runs);
  // ...and the downed V's bar holds by the same rule, from its own seat.
  CHECK(revive::CarHolds(true, 1.1f));
  CHECK_FALSE(revive::CarHolds(true, revive::kStill));
  CHECK_FALSE(revive::CarHolds(false, 9.0f));
  // The key: a press starts on the prompt's target, a release lets go (not
  // a test's hold).
  CHECK(revive::KeyOf(true, false, 0, 4, false) == 1);
  CHECK(revive::KeyOf(true, false, 0, 0, false) == 0);
  CHECK(revive::KeyOf(true, false, 4, 4, false) == 0);
  CHECK(revive::KeyOf(false, true, 4, 0, false) == 2);
  CHECK(revive::KeyOf(false, true, 4, 0, true) == 0);
  CHECK(revive::KeyOf(false, true, 0, 4, false) == 0);
  CHECK(revive::KeyOf(false, false, 4, 4, false) == 0);
}

TEST_CASE("revive: what is sent, what is shown of the others") {
  CHECK(revive::VitalsFlags(true, revive::kUp) == revive::kFights);
  CHECK(revive::VitalsFlags(true, revive::kDown) == 0);
  CHECK(revive::VitalsFlags(false, revive::kUp) == 0);
  CHECK(revive::SendVitals(false, revive::kUp, 0, revive::kUp, 0));
  CHECK_FALSE(revive::SendVitals(true, revive::kUp, 0, revive::kUp, 0));
  CHECK(revive::SendVitals(true, revive::kDown, 0, revive::kUp, 0));
  CHECK(revive::SendVitals(true, revive::kUp, 1, revive::kUp, 0));
  CHECK(revive::LifeNotice(revive::kUp, revive::kDown) == 1);
  CHECK(revive::LifeNotice(revive::kOut, revive::kDown) == 1);
  CHECK(revive::LifeNotice(revive::kDown, revive::kOut) == 2);
  CHECK(revive::LifeNotice(revive::kOut, revive::kOut) == 0);
  CHECK(revive::LifeNotice(revive::kDown, revive::kUp) == 3);
  CHECK(revive::LifeNotice(revive::kUp, revive::kUp) == 0);
  CHECK(revive::Outline(revive::kDown) == 4);
  CHECK(revive::Outline(revive::kOut) == 1);
}

TEST_CASE("a downed puppet lies in a workspot only when no pose shows its owner's") {
  using revive::DownedPose;
  using revive::kDownedWorkspot;
  const revive::PoseSeen off{};
  CHECK(DownedPose(revive::kDown, false, off, 0.f, false) == kDownedWorkspot);
  CHECK(DownedPose(revive::kOut, false, off, 0.f, false) == kDownedWorkspot);
  // Seated: the seat's death animation. Up: nothing.
  CHECK(DownedPose(revive::kDown, true, off, 9.f, false) == 0);
  CHECK(DownedPose(revive::kUp, false, off, 9.f, true) == 0);
}

TEST_CASE("a downed puppet whose poses do not come lies all the same") {
  using revive::DownedPose;
  using revive::kDownedWorkspot;
  const auto at = [](const revive::PoseSeen &pose, float downFor, bool lying = false) {
    return DownedPose(revive::kDown, false, pose, downFor, lying);
  };
  // Never one, or none any more, the last one upright: half a second.
  const revive::PoseSeen never{.stream = true};
  CHECK(at(never, 0.4f) == 0);
  CHECK(at(never, 0.5f) == kDownedWorkspot);
  const revive::PoseSeen stopped{
      .stream = true, .heard = true, .age = 0.6f, .every = 0.033f, .hips = 1.f};
  CHECK(at(stopped, 0.4f) == 0);
  CHECK(at(stopped, 0.6f) == kDownedWorkspot);
  // A far partner's come once a second: not missing, a fall may come.
  const revive::PoseSeen far{.stream = true, .heard = true, .age = 0.9f, .every = 1.f, .hips = 1.f};
  CHECK(at(far, 1.f) == 0);
  // Upright ones that come: its fall plays in them, then it lies all the same
  // (a mock player sends a standing V's).
  const revive::PoseSeen upright{
      .stream = true, .heard = true, .age = 0.05f, .every = 0.033f, .hips = 0.83f};
  CHECK(at(upright, 1.f) == 0);
  CHECK(at(upright, 2.f) == kDownedWorkspot);
  // Lying in ours, upright poses do not raise it; a downed one takes over,
  // and goes on when it is the last to come.
  CHECK(at(upright, 1.f, true) == kDownedWorkspot);
  const revive::PoseSeen lies{
      .stream = true, .heard = true, .age = 0.05f, .every = 0.033f, .hips = 0.13f};
  CHECK(at(lies, 9.f, true) == 0);
  const revive::PoseSeen held{
      .stream = true, .heard = true, .age = 20.f, .every = 0.033f, .hips = 0.13f};
  CHECK(at(held, 9.f, true) == 0);
  // Hips about the limit, slumped or a noisy pose: once theirs, theirs.
  bool lying = true;
  int taken = 0;
  for (int i = 0; i < 20; ++i) {
    auto pose = upright;
    pose.hips = i % 2 == 0 ? 0.24f : 0.27f;
    const bool now = at(pose, 5.f + static_cast<float>(i) * 0.1f, lying) != 0;
    taken += now && !lying ? 1 : 0;
    lying = now;
  }
  CHECK_FALSE(lying);
  CHECK(taken == 0);
  // Its last poses a crouch's, high or low, coming or stopped: no lying V.
  for (const float hips : {0.55f, 0.37f}) {
    auto crouch = upright;
    crouch.hips = hips;
    CHECK(at(crouch, 1.f) == 0);
    CHECK(at(crouch, 2.f) == kDownedWorkspot);
    crouch.age = 5.f;
    CHECK(at(crouch, 0.5f) == kDownedWorkspot);
  }
  // Upright again while still down: ours.
  CHECK(at(upright, 8.f, lying) == kDownedWorkspot);
}
