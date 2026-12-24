// What a remote player's puppet is due each tick (System.reds DrivePuppets):
// its look, what it holds, its seat, its car's copy, its pose, its movement
// controller, its arrival.

#include "tandem/puppet_rules.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using puppets::Arm;
using puppets::Arms;
using puppets::Look;
using puppets::Seat;

TEST_CASE("puppets: dressed first, again on a change of look, a stand-in looked for when due") {
  CHECK(puppets::LookStep(false, true, false, 0.0f, 5.0f) == Look::Dress);
  CHECK(puppets::LookStep(true, true, false, 0.0f, 5.0f) == Look::Redress);
  CHECK(puppets::LookStep(true, false, false, 5.0f, 5.0f) == Look::Retry);
  CHECK(puppets::LookStep(true, false, false, 5.1f, 5.0f) == Look::Keep);
  CHECK(puppets::LookStep(true, false, true, 0.0f, 5.0f) == Look::Keep); // its body on
  CHECK(puppets::StandsIn("Character.TandemPuppetFemale"));
  CHECK(puppets::StandsIn("Character.TandemPuppet"));
  CHECK_FALSE(puppets::StandsIn("Character.TandemPuppetTest"));
  CHECK_FALSE(puppets::StandsIn("Character.Judy"));
}

TEST_CASE("puppets: a new body is seen dressed, and never stays unseen") {
  using puppets::Dressed;
  using puppets::DressStep;
  CHECK(DressStep(false, 0.0f, false, false) == Dressed::Wait);
  CHECK(DressStep(true, 0.0f, false, false) == Dressed::Show);
  CHECK(DressStep(false, 0.0f, false, true) == Dressed::Show); // seated, down
  CHECK(DressStep(false, 2.9f, false, false) == Dressed::Wait);
  CHECK(DressStep(false, 3.0f, false, false) == Dressed::Late);
  CHECK(DressStep(false, 1.4f, true, false) == Dressed::Wait); // built again
  CHECK(DressStep(false, 1.5f, true, false) == Dressed::Late);
  CHECK(DressStep(true, 9.0f, false, false) == Dressed::Show);
}

TEST_CASE("puppets: a body that wears a look is never given another on top") {
  using puppets::Relook;
  // Nothing worn: scheduled, whatever the hash (0 is a hash like any other).
  CHECK(puppets::RelookStep(false, 0, 0) == Relook::Schedule);
  CHECK(puppets::RelookStep(false, 7, 9) == Relook::Schedule);
  // The same look again: kept, never scheduled twice.
  CHECK(puppets::RelookStep(true, 9, 9) == Relook::Keep);
  CHECK(puppets::RelookStep(true, 0, 0) == Relook::Keep);
  // Another look (a new hair, their own look after a stand-in): the engine
  // would add it to the one worn; the body is built again.
  CHECK(puppets::RelookStep(true, 9, 10) == Relook::Rebuild);
  CHECK(puppets::RelookStep(true, 9, 0) == Relook::Rebuild);
  CHECK(puppets::kLookWearsAnother < -1); // never a count, never the failure
}

TEST_CASE("puppets: armed again on a change, checked when due, once dressed") {
  CHECK(puppets::ArmStep(false, true, 1.0f, 5.0f, false) == Arm::Keep);
  CHECK(puppets::ArmStep(true, true, 0.0f, 5.0f, false) == Arm::Rearm);
  CHECK(puppets::ArmStep(true, false, 5.0f, 5.0f, false) == Arm::Check);
  CHECK(puppets::ArmStep(true, false, 5.1f, 5.0f, false) == Arm::Keep);
  CHECK(puppets::ArmStep(true, false, 0.0f, 5.0f, false) == Arm::Keep); // no check asked
}

TEST_CASE("puppets: a hand busy with a grenade's copy is neither armed nor checked") {
  CHECK(puppets::ArmStep(true, true, 0.0f, 5.0f, true) == Arm::Keep);
  CHECK(puppets::ArmStep(true, false, 5.0f, 5.0f, true) == Arm::Keep);
  // Once it is thrown, both come as they were waiting.
  CHECK(puppets::ArmStep(true, true, 5.0f, 6.0f, false) == Arm::Rearm);
  CHECK(puppets::ArmStep(true, false, 5.0f, 6.0f, false) == Arm::Check);
}

TEST_CASE("puppets: a seat changed, tried until it sits, checked while seated; its car followed") {
  CHECK(puppets::Reseats(true, true));
  CHECK_FALSE(puppets::Reseats(false, true));
  CHECK_FALSE(puppets::Reseats(true, false));
  CHECK(puppets::YieldsSeat(false, false, true));        // the scene's NPC wants it
  CHECK_FALSE(puppets::YieldsSeat(true, false, true));   // given up once already
  CHECK_FALSE(puppets::YieldsSeat(false, true, true));   // never the driver's
  CHECK_FALSE(puppets::YieldsSeat(false, false, false)); // nobody wants it
  CHECK(puppets::SeatStep(true, 5.0f, true, 1.0f, 5.0f) == Seat::Try);
  CHECK(puppets::SeatStep(true, 5.1f, true, 1.0f, 5.0f) == Seat::Check); // not yet: checked
  CHECK(puppets::SeatStep(false, 0.0f, true, 5.0f, 5.0f) == Seat::Check);
  CHECK(puppets::SeatStep(false, 0.0f, true, 0.0f, 5.0f) == Seat::Keep);
  CHECK(puppets::SeatStep(false, 0.0f, false, 1.0f, 5.0f) == Seat::Keep);
  CHECK(puppets::FollowsCar(true, false));
  CHECK_FALSE(puppets::FollowsCar(true, true)); // our V drives it
  CHECK_FALSE(puppets::FollowsCar(false, false));
}

TEST_CASE("puppets: posed, its controller back on foot or when wanted, its arrival faded in") {
  CHECK(puppets::Posed(true, false));
  CHECK_FALSE(puppets::Posed(true, true));
  CHECK_FALSE(puppets::Posed(false, false));
  CHECK(puppets::ReattachDue(false, 1.0f, 1.1f));
  CHECK_FALSE(puppets::ReattachDue(false, 1.0f, 1.0f));
  CHECK_FALSE(puppets::ReattachDue(true, 1.0f, 2.0f));
  CHECK_FALSE(puppets::ReattachDue(false, 0.0f, 2.0f));
  CHECK(puppets::ControllerDue(false, false, true, false));
  CHECK_FALSE(puppets::ControllerDue(true, false, true, false));
  CHECK_FALSE(puppets::ControllerDue(false, true, true, false));
  CHECK_FALSE(puppets::ControllerDue(false, false, false, false));
  // The engine's exit of a seat playing: ReattachDue's, after it.
  CHECK_FALSE(puppets::ControllerDue(false, false, true, true));
  CHECK(puppets::KeepsBody(false, true, false, false, false));
  CHECK_FALSE(puppets::KeepsBody(true, true, false, false, false));
  CHECK_FALSE(puppets::KeepsBody(false, false, false, false, false));
  CHECK_FALSE(puppets::KeepsBody(false, true, true, false, false));
  CHECK_FALSE(puppets::KeepsBody(false, true, false, true, false));
  CHECK_FALSE(puppets::KeepsBody(false, true, false, false, true));
  CHECK(puppets::ArrivalDue(1.0f, 1.0f));
  CHECK_FALSE(puppets::ArrivalDue(1.0f, 0.9f));
  CHECK_FALSE(puppets::ArrivalDue(0.0f, 5.0f));
}

TEST_CASE("puppets: seated from afar, hidden until a pose of the seat comes") {
  constexpr std::uint64_t kSeated = 10'000'000;
  CHECK(puppets::SeatPoseLate(kSeated, kSeated, 0.0f));
  // Its game loads for 6 s: nothing newer.
  CHECK(puppets::SeatPoseLate(kSeated, kSeated, 6.0f));
  // Sampled before the seat, landed after it: still standing.
  CHECK(puppets::SeatPoseLate(kSeated + 100'000, kSeated, 0.2f));
  // The seat's first pose.
  CHECK_FALSE(puppets::SeatPoseLate(kSeated + 6'000'000, kSeated, 6.1f));
  // Never hidden for good, nor for a player who says no pose.
  CHECK_FALSE(puppets::SeatPoseLate(kSeated, kSeated, puppets::kSeatPoseWait));
  CHECK_FALSE(puppets::SeatPoseLate(0, 0, 0.0f));
}

TEST_CASE("puppets: its collider off while our V touches it, on again once apart") {
  // On one spot, side by side: off.
  CHECK(puppets::ColliderOff(false, 0.0f, 0.0f));
  CHECK(puppets::ColliderOff(false, puppets::kContactOff, 0.5f));
  CHECK(puppets::ColliderOff(false, 1.0f, -1.8f)); // a step below
  // Not yet near: on.
  CHECK_FALSE(puppets::ColliderOff(false, puppets::kContactOff + 0.01f, 0.0f));
  // Off, it stays off until our V is kContactOn away (no flicker at the edge).
  CHECK(puppets::ColliderOff(true, 2.0f, 0.0f));
  CHECK(puppets::ColliderOff(true, puppets::kContactOn, 0.0f));
  CHECK_FALSE(puppets::ColliderOff(true, puppets::kContactOn + 0.01f, 0.0f));
  // A floor apart, or no V of ours: on.
  CHECK_FALSE(puppets::ColliderOff(false, 0.2f, 3.0f));
  CHECK_FALSE(puppets::ColliderOff(false, 0.2f, puppets::kContactRise + 0.01f));
  CHECK_FALSE(puppets::ColliderOff(true, 0.2f, -(puppets::kContactRiseOn + 0.01f)));
  // Off, a step up or down more keeps it off (the edge of kContactRise does
  // not flicker it: pair-same-spot, 2026-12-05).
  CHECK(puppets::ColliderOff(true, 0.8f, puppets::kContactRise + 0.5f));
  CHECK(puppets::ColliderOff(true, 0.8f, -puppets::kContactRiseOn));
  CHECK_FALSE(puppets::ColliderOff(true, -1.0f, 0.0f));
}

TEST_CASE("a puppet gets into and out of a seat the engine's way only beside a still vehicle") {
  using puppets::SeatMove;
  // On foot beside a parked car, the guard on: the engine's entry.
  CHECK(puppets::EnterMove(true, 2.f, 0.f, true) == SeatMove::Animated);
  CHECK(puppets::EnterMove(true, puppets::kSeatMoveReach, 0.5f, true) == SeatMove::Animated);
  // An arrival (far, or not from foot: a change of seat), a moving car, the
  // guard off: instantly, as before.
  CHECK(puppets::EnterMove(true, 40.f, 0.f, true) == SeatMove::Instant);
  CHECK(puppets::EnterMove(true, -1.f, 0.f, true) == SeatMove::Instant);
  CHECK(puppets::EnterMove(false, 2.f, 0.f, true) == SeatMove::Instant);
  CHECK(puppets::EnterMove(true, 2.f, 6.f, true) == SeatMove::Instant);
  CHECK(puppets::EnterMove(true, 2.f, 0.f, false) == SeatMove::Instant);
  // Out by the door of a still car: the engine's exit; after a hard way out
  // (the bail roll, the throw: its player's body in the pose stream), out
  // of a moving car or with the guard off: instantly.
  CHECK(puppets::ExitMove(-1.f, 0.f, true) == SeatMove::Animated);
  CHECK(puppets::ExitMove(puppets::kHardExitSeconds + 1.f, 0.f, true) == SeatMove::Animated);
  CHECK(puppets::ExitMove(0.5f, 0.f, true) == SeatMove::Instant);
  CHECK(puppets::ExitMove(-1.f, 12.f, true) == SeatMove::Instant);
  CHECK(puppets::ExitMove(-1.f, 0.f, false) == SeatMove::Instant);
  // Its length: the vehicle's authored entry, held between 1 and 3 s.
  CHECK(puppets::SeatMoveSeconds(0.f) == doctest::Approx(1.5f));
  CHECK(puppets::SeatMoveSeconds(-2.f) == doctest::Approx(1.5f));
  CHECK(puppets::SeatMoveSeconds(0.4f) == doctest::Approx(1.f));
  CHECK(puppets::SeatMoveSeconds(2.2f) == doctest::Approx(2.2f));
  CHECK(puppets::SeatMoveSeconds(9.f) == doctest::Approx(3.f));
  // Kept mounted in the seat's workspot; mounted out of it, waited on a
  // moment (the entry's end into the seat), then kept when mounted in that
  // seat's slot, seated again when mounted elsewhere; not mounted, seated
  // again at once.
  using puppets::SeatEnd;
  CHECK(puppets::SeatMoveEnd(true, true, true, 0.f) == SeatEnd::Took);
  CHECK(puppets::SeatMoveEnd(true, true, true, 5.f) == SeatEnd::Took);
  CHECK(puppets::SeatMoveEnd(true, false, true, 5.f) == SeatEnd::Took);
  CHECK(puppets::SeatMoveEnd(true, true, false, 0.f) == SeatEnd::Wait);
  CHECK(puppets::SeatMoveEnd(true, true, false, 0.99f) == SeatEnd::Wait);
  CHECK(puppets::SeatMoveEnd(true, false, false, 0.99f) == SeatEnd::Wait);
  // garage-summon 2026-12-21: mounted in seat_front_left, out of its
  // workspot 1 s after the entry's 2.2 s: in its seat, no fallback.
  CHECK(puppets::SeatMoveEnd(true, true, false, 1.f) == SeatEnd::InSlot);
  CHECK(puppets::SeatMoveEnd(true, true, false, 5.f) == SeatEnd::InSlot);
  CHECK(puppets::SeatMoveEnd(true, false, false, 1.f) == SeatEnd::Again);
  CHECK(puppets::SeatMoveEnd(false, true, true, 0.f) == SeatEnd::Again);
  CHECK(puppets::SeatMoveEnd(false, true, false, 0.f) == SeatEnd::Again);
  CHECK(puppets::SeatMoveEnd(false, false, false, 0.f) == SeatEnd::Again);
  // Out at once: our controller back in 0.5 s, 0.1 s after a hard way out.
  CHECK(puppets::ReattachDelay(-1.f) == doctest::Approx(0.5f));
  CHECK(puppets::ReattachDelay(0.4f) == doctest::Approx(0.1f));
  CHECK(puppets::ReattachDelay(puppets::kHardExitSeconds + 1.f) == doctest::Approx(0.5f));
}

TEST_CASE("the copy of another V is an obstacle to our NPCs where its V stands") {
  // On foot where its V stands (a bench, a pose hidden for want of its
  // animation, a spectator parked by the host): our NPCs path around it.
  CHECK(puppets::ObstacleOn(false, false));
  // Mounted: the vehicle is the obstacle; away (another world, the metro, a
  // full car, an arrival's jump): nothing stands there.
  CHECK_FALSE(puppets::ObstacleOn(true, false));
  CHECK_FALSE(puppets::ObstacleOn(false, true));
  CHECK_FALSE(puppets::ObstacleOn(true, true));
}

TEST_CASE("puppets: the arms group of the arm cyberware worn, the plain arms otherwise") {
  CHECK(puppets::ArmsGroup("holstered_mantis") == "holstered_mantis");
  CHECK(puppets::ArmsGroup("holstered_strong") == "holstered_strong");
  CHECK(puppets::ArmsGroup("holstered_nanowire") == "holstered_nanowire");
  CHECK(puppets::ArmsGroup("holstered_launcher") == "holstered_launcher");
  CHECK(puppets::ArmsGroup("holstered_default") == "holstered_default");
  CHECK(puppets::ArmsGroup("None") == "holstered_default"); // none worn
  CHECK(puppets::ArmsGroup("") == "holstered_default");
  CHECK(puppets::ArmsGroup("holstered_mod_claws") == "holstered_default"); // a mod's
}

TEST_CASE("puppets: its own arms hidden while an arm cyberware is drawn, shown after") {
  CHECK(puppets::ArmsPart("a0_000_pwa_base__full"));
  CHECK(puppets::ArmsPart("a0_003_ma__mantisblade_holstered_left6562"));
  CHECK(puppets::ArmsPart("n0_000_pwa_base__nails"));
  CHECK(puppets::ArmsPart("right_arm"));
  CHECK(puppets::ArmsPart("left_arm"));
  CHECK_FALSE(puppets::ArmsPart("right_arm_cover"));
  CHECK_FALSE(puppets::ArmsPart("t0_000_pwa_base__full"));
  CHECK_FALSE(puppets::ArmsPart("h0_000_pwa_c__basehead"));
  CHECK_FALSE(puppets::ArmsPart(""));
  CHECK(puppets::ArmsStep(true, false, 0.0f, 5.0f) == Arms::Hide);
  CHECK(puppets::ArmsStep(true, true, 6.0f, 5.0f) == Arms::Keep);
  CHECK(puppets::ArmsStep(true, true, 5.0f, 5.0f) == Arms::Hide); // looked at again
  CHECK(puppets::ArmsStep(false, true, 9.0f, 5.0f) == Arms::Show);
  CHECK(puppets::ArmsStep(false, false, 0.0f, 5.0f) == Arms::Keep);
}

TEST_CASE("puppets: no vehicle goes under our V: out first, then the vehicle") {
  using Go = puppets::VehicleGo;
  CHECK(puppets::VehicleGoStep(false, false, 0.f, -1.f) == Go::Goes);
  CHECK(puppets::VehicleGoStep(true, true, 0.f, -1.f) == Go::LetOut);
  CHECK(puppets::VehicleGoStep(true, true, 0.5f, 0.5f) == Go::Waits);
  CHECK(puppets::VehicleGoStep(true, true, 1.2f, 1.2f) == Go::LetOut); // it did not take
  // out of the seat, its state machine a moment behind
  CHECK(puppets::VehicleGoStep(true, false, 2.f, 2.f) == Go::Waits);
  // however long: never deleted under it
  CHECK(puppets::VehicleGoStep(true, true, 60.f, 2.f) == Go::LetAgain);
  CHECK(puppets::VehicleGoStep(true, false, 60.f, 2.f) == Go::LetAgain);
  CHECK(puppets::VehicleGoStep(true, true, 60.f, 0.2f) == Go::Waits);
}

TEST_CASE("puppets: our V seated in no vehicle is brought back to its feet, step by step") {
  for (const int state : {1, 2, 3, 5, 6}) {
    CHECK(puppets::LostSeatStep(state, true, 1.9f, 0) == 0);
    CHECK(puppets::LostSeatStep(state, true, 2.f, 0) == 1);
    CHECK(puppets::LostSeatStep(state, true, 4.9f, 1) == 0);
    CHECK(puppets::LostSeatStep(state, true, 5.f, 1) == 2);
    CHECK(puppets::LostSeatStep(state, true, 8.f, 2) == 3);
    CHECK(puppets::LostSeatStep(state, true, 99.f, 3) == 0);  // said once
    CHECK(puppets::LostSeatStep(state, false, 9.9f, 0) == 0); // its vehicle is there
    CHECK(puppets::LostSeatStep(state, false, 10.f, 0) == 1);
  }
  CHECK(puppets::LostSeatStep(0, true, 99.f, 0) == 0);
  // a scene's seat is the scene's: said once its vehicle is gone, no more
  CHECK(puppets::LostSeatStep(7, false, 99.f, 0) == 0);
  CHECK(puppets::LostSeatStep(7, true, 9.f, 0) == 0);
  CHECK(puppets::LostSeatStep(7, true, 10.f, 0) == 4);
  CHECK(puppets::LostSeatStep(7, true, 99.f, 4) == 0);
  CHECK(puppets::LostSeatStep(4, true, 9.f, 0) == 0); // getting in or out
  CHECK(puppets::LostSeatStep(4, true, 10.f, 0) == 1);
}
