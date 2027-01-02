// What a remote player's puppet is due each tick (System.reds DrivePuppets):
// its look, what it holds, its seat, its car's copy, its pose, its movement
// controller, its arrival.

#include "tandem/puppet_rules.hpp"

#include <algorithm>
#include <array>
#include <doctest/doctest.h>
#include <random>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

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

TEST_CASE("puppets: a body's shape is asked for once, and a region back to its default") {
  using Shape = std::vector<proto::ShapePart>;
  const Shape face{{1, 11}, {2, 12}};
  CHECK(puppets::ShapeSteps({}, face) == face); // a new body
  CHECK(puppets::ShapeSteps(face, face).empty());
  CHECK(puppets::ShapeSteps({}, {}).empty());
  // A mirror: another nose, the eyes the default's again.
  CHECK(puppets::ShapeSteps(face, {{2, 13}}) == Shape{{2, 13}, {1, 0}});
  CHECK(puppets::ShapeSteps(face, {}) == Shape{{1, 0}, {2, 0}});
  // What a broken game says is not asked of the engine.
  CHECK(puppets::ShapeSteps({}, {{1, 11}, {1, 12}, {0, 9}, {4, 0}}) == Shape{{1, 11}});
}

TEST_CASE("puppets: a chosen breast size shows on a bare chest alone") {
  using Shape = std::vector<proto::ShapePart>;
  // The names' hashes as the engine has them.
  constexpr std::uint64_t kBreast = 0xC875A9D7A49A37AC, kNose = 11;
  const Shape chosen{{kNose, 1}, {kBreast, 2}};
  CHECK(puppets::ShownShape(chosen, false) == chosen);
  CHECK(puppets::ShownShape(chosen, true) == Shape{{kNose, 1}});
  CHECK(puppets::ShownShape({}, true).empty());
  // The shirt off, then on again: hers, then the default a garment is cut for.
  CHECK(puppets::ShapeSteps(puppets::ShownShape(chosen, true),
                            puppets::ShownShape(chosen, false)) == Shape{{kBreast, 2}});
  CHECK(puppets::ShapeSteps(puppets::ShownShape(chosen, false),
                            puppets::ShownShape(chosen, true)) == Shape{{kBreast, 0}});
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

TEST_CASE("puppets: a V that goes to another glitches out and in, one put right by us does not") {
  using puppets::Jump;
  // A hop of 20 m in a tick; a run, a dash, a fall, a hitch of a second are none.
  CHECK(puppets::PutThere(20.f, 0.016f));
  CHECK(puppets::PutThere(900.f, 2.f));
  CHECK_FALSE(puppets::PutThere(3.f, 0.016f));
  CHECK_FALSE(puppets::PutThere(50.f, 1.f));
  CHECK_FALSE(puppets::PutThere(0.f, 0.f));
  const puppets::JumpAsk put{.put = true, .metres = 20.f};
  CHECK(puppets::JumpOf(put) == Jump::Glitch);
  auto ask = put;
  ask.metres = 2.f;
  CHECK(puppets::JumpOf(ask) == Jump::Plain);
  // Our own correction: as before, hidden when far.
  ask = put;
  ask.put = false;
  CHECK(puppets::JumpOf(ask) == Jump::Plain);
  ask.metres = 30.f;
  CHECK(puppets::JumpOf(ask) == Jump::Hidden);
  ask = put;
  ask.metres = 700.f;
  ask.watches = true;
  CHECK(puppets::JumpOf(ask) == Jump::Plain);
  ask.watches = false;
  ask.tier = 3;
  CHECK(puppets::JumpOf(ask) == Jump::Hidden);
  ask.tier = 2;
  CHECK(puppets::JumpOf(ask) == Jump::Glitch);
  ask.hidden = true;
  CHECK(puppets::JumpOf(ask) == Jump::Hidden);
  ask.hidden = false;
  ask.unseen = true;
  CHECK(puppets::JumpOf(ask) == Jump::Hidden);

  CHECK(puppets::GuestUnseen(true, false, 1, 2.f));
  CHECK_FALSE(puppets::GuestUnseen(false, false, 1, 2.f));
  CHECK_FALSE(puppets::GuestUnseen(true, true, 1, 2.f)); // the host's fight is everybody's
  CHECK(puppets::GuestUnseen(true, true, 4, 2.f));
  CHECK_FALSE(puppets::GuestUnseen(true, false, 1, 200.f));

  CHECK(puppets::GlitchOnScreen(false, 1, false));
  CHECK_FALSE(puppets::GlitchOnScreen(true, 1, false));
  CHECK_FALSE(puppets::GlitchOnScreen(false, 3, false));
  CHECK_FALSE(puppets::GlitchOnScreen(false, 1, true));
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

TEST_CASE("puppet rules: a styled arm's plates wait for their colours, and none stays off") {
  using puppets::Plates;
  CHECK(puppets::PlatesStep(false, false, 0.1f) == Plates::Hold);
  // Its other parts were seen first and its picture came 1.4 s later: held for
  // good, the plates were not drawn at all (arms-colours, 2026-12-27 16:02).
  CHECK(puppets::PlatesStep(false, true, 1.4f) == Plates::Hold);
  CHECK(puppets::PlatesStep(true, true, 1.5f) == Plates::Done);
  CHECK(puppets::PlatesStep(true, false, 0.3f) == Plates::Go);
  CHECK(puppets::PlatesStep(false, true, 3.0f) == Plates::Done);
  CHECK(puppets::PlatesStep(false, false, 9.0f) == Plates::Done);
}

namespace {
std::uint64_t Fnv(std::string_view text) {
  std::uint64_t hash = 0xCBF29CE484222325;
  for (const unsigned char c : text)
    hash = (hash ^ c) * 0x100000001B3;
  return hash;
}
proto::AppearanceKey Key(const std::string &app, std::string_view appearance) {
  return {Fnv("base\\characters\\common\\player_base_bodies\\appearances\\" + app),
          Fnv(appearance)};
}
// What the drawn arms strike with: a blade, a cable, knuckles, a round.
proto::AppearanceKey Strikes(const std::string &app, std::string_view appearance) {
  return {Fnv("base\\characters\\cyberware\\player\\" + app), Fnv(appearance)};
}
const std::string kEdge = "a0_003__mantisblade\\appearances\\a0_003_wa__mantisblades_edge.app";
const std::string kCable = "a0_002__monowire_whip\\appearances\\a0_002_wa__monowire_whip_cable.app";
const std::string kKnuckles = "a0_005__strongarms\\appearances\\a0_005_wa_strongarms_knuckles.app";
const std::string kRound =
    "a0_006__launcher\\entities\\appearances\\a0_006_ma__launcher_fragment.app";
} // namespace

TEST_CASE("puppets: a woman wears one pair of feet, by her shoes") {
  const auto torso = Key("t0_000_base__full.app", "t0_000_pwa_base__05_bl_espresso");
  const auto raised = Key("l0_000_base__full.app", "l0_000_pwa_base__05_bl_espresso");
  const auto flat = Key("l0_000_base__cs_flat.app", "l0_000_pwa_base__05_bl_espresso");
  using Keys = std::vector<proto::AppearanceKey>;
  const Keys woman{torso, raised, flat};
  CHECK(puppets::SplitFeet(woman, true).look == Keys{torso});
  CHECK(puppets::SplitFeet(woman, true).feet == Keys{raised});
  CHECK(puppets::SplitFeet(woman, false).look == Keys{torso});
  CHECK(puppets::SplitFeet(woman, false).feet == Keys{flat});
  // A man's look has none, a mod's body may have one of its own: left alone.
  for (const auto &look : {Keys{torso}, Keys{torso, raised}, Keys{flat}, Keys{}}) {
    CHECK(puppets::SplitFeet(look, false).look == look);
    CHECK(puppets::SplitFeet(look, false).feet.empty());
  }
}

// The engine's arms controller has no arms for a body of the other sex than
// our V's (arms-host, combat-throw-launcher, fpp-pose-wheelchair, 2026-12-25).
TEST_CASE("puppets: the drawn arms of a partner in its own sex, skin and nails") {
  using puppets::DrawnArms;
  const std::vector<proto::AppearanceKey> woman = {
      Key("arms\\mantisblade\\tpp\\a0_000_holstered_mantisblade__base_tpp.app",
          "female__05_bl_espresso"),
      Key("t0_000_base__full.app", "t0_000_pwa_base__05_bl_espresso"),
      Key("a0_000_base__nails.app", "a0_000_pwa_base__nails_02_fire__multilayer")};
  CHECK(puppets::DrawnArmsKeys(woman, false, DrawnArms::Mantis) ==
        std::vector{Key("arms\\mantisblade\\a0_000_unholstered_mantisblade__base.app",
                        "female__05_bl_espresso"),
                    Key("arms\\mantisblade\\a0_000_unholstered_mantisblade__cyberware_01.app",
                        "female__05_bl_espresso"),
                    Key("arms\\mantisblade\\a0_000_unholstered_mantisblade__nails.app",
                        "a0_000_pwa_base__nails_02_fire__multilayer"),
                    Strikes(kEdge, "female_base")});
  CHECK(puppets::DrawnArmsKeys(woman, false, DrawnArms::Strong).size() == 3);
  CHECK(puppets::DrawnArmsKeys(woman, false, DrawnArms::Nanowire) ==
        std::vector{Key("arms\\monowire_whip\\a0_000_unholstered_monowire_whip.app",
                        "female__05_bl_espresso"),
                    Strikes(kCable, "female_base")});
  CHECK(puppets::DrawnArmsKeys(woman, false, DrawnArms::Launcher).size() == 4);
  // A man on a woman's game, his skin read from his arms.
  const std::vector<proto::AppearanceKey> man = {
      Key("a0_000_base__full.app", "a0_000_pma_base__01_ca_pale_00_warm_ivory")};
  CHECK(puppets::DrawnArmsKeys(man, true, DrawnArms::Launcher) ==
        std::vector{Key("arms\\launcher\\a0_000_unholstered_launcher__base.app",
                        "male__01_ca_pale_00_warm_ivory"),
                    Key("arms\\launcher\\a0_000_unholstered_launcher__cyberware_01.app",
                        "male__01_ca_pale_00_warm_ivory"),
                    Strikes(kRound, "male_base")});
  // Every skin of the creator, both sexes: the names the game's drawn arms
  // have (2.51's .app files, each with these for both, down to the meshes).
  for (const std::string skin :
       {"01_ca_pale", "01_ca_pale_00_warm_ivory", "02_ca_limestone", "02_ca_limestone_00_beige",
        "03_ca_senna", "03_ca_senna_00_amber", "03_ca_senna_01_honey", "03_ca_senna_02_band",
        "04_ca_almond", "04_ca_almond_00_umber", "05_bl_espresso", "06_bl_dark"})
    for (const bool male : {false, true})
      for (const auto &[arms, apps] : std::vector<std::pair<DrawnArms, std::vector<std::string>>>{
               {DrawnArms::Mantis,
                {"arms\\mantisblade\\a0_000_unholstered_mantisblade__base.app",
                 "arms\\mantisblade\\a0_000_unholstered_mantisblade__cyberware_01.app"}},
               {DrawnArms::Strong,
                {"arms\\strong_arms\\a0_000_unholstered_strong_arms__base.app",
                 "arms\\strong_arms\\a0_000_unholstered_strong_arms__cyberware_01.app"}},
               {DrawnArms::Nanowire, {"arms\\monowire_whip\\a0_000_unholstered_monowire_whip.app"}},
               {DrawnArms::Launcher,
                {"arms\\launcher\\a0_000_unholstered_launcher__base.app",
                 "arms\\launcher\\a0_000_unholstered_launcher__cyberware_01.app"}}}) {
        CAPTURE(skin);
        CAPTURE(male);
        std::vector<proto::AppearanceKey> real;
        for (const auto &app : apps)
          real.push_back(Key(app, (male ? "male__" : "female__") + skin));
        real.push_back(Strikes(arms == DrawnArms::Mantis     ? kEdge
                               : arms == DrawnArms::Strong   ? kKnuckles
                               : arms == DrawnArms::Nanowire ? kCable
                                                             : kRound,
                               male ? "male_base" : "female_base"));
        CHECK(
            puppets::DrawnArmsKeys({Key("t0_000_base__full.app",
                                        (male ? "t0_000_pma_base__" : "t0_000_pwa_base__") + skin)},
                                   male, arms) == real);
      }
  // What its player's game says of its drawn arms goes before the plain ones:
  // their own style, and a skin the creator has not.
  proto::Appearance said{
      .look = woman,
      .drawnArms = 1,
      .drawn = {
          Key("arms\\mantisblade\\a0_000_unholstered_mantisblade__base.app", "female__mod_skin"),
          Key("arms\\mantisblade\\pimp_chrome\\arasaka\\a0.app", "female")}};
  const auto all = [](std::uint64_t) { return true; };
  const auto wear = [&](DrawnArms arms, const auto &has) {
    return puppets::DrawnArmsToWear(said, false, arms, has);
  };
  CHECK(wear(DrawnArms::Mantis, all) == said.drawn);
  // Another cyberware in the hand than the one said, a style our game lacks:
  // the plain arms in her skin.
  CHECK(wear(DrawnArms::Launcher, all) ==
        puppets::DrawnArmsKeys(woman, false, DrawnArms::Launcher));
  const auto lacks = [&](std::uint64_t resource) { return resource != said.drawn[1].resource; };
  CHECK(wear(DrawnArms::Mantis, lacks) == puppets::DrawnArmsKeys(woman, false, DrawnArms::Mantis));
  // No skin of the creator to make plain ones of: what we have of hers.
  said.look.clear();
  CHECK(wear(DrawnArms::Mantis, lacks) == std::vector{said.drawn[0]});
  CHECK(wear(DrawnArms::None, all).empty());
  // The nails a look wears already are never taken off with the arms.
  said.look = woman;
  said.drawnArms = 3;
  said.drawn = {
      Key("arms\\monowire_whip\\a0_000_unholstered_monowire_whip.app", "female__05_bl_espresso"),
      Key("a0_000_fpp__nails.app", "a0_000_pwa_fpp__nails_02_fire__multilayer"), woman[2]};
  CHECK(wear(DrawnArms::Nanowire, all) == std::vector{said.drawn[0]});
  // Each arms group has its drawn one.
  for (const auto arms :
       {DrawnArms::Mantis, DrawnArms::Strong, DrawnArms::Nanowire, DrawnArms::Launcher})
    CHECK(puppets::DrawnArmsOf("holstered_" + std::string(puppets::DrawnGroup(arms)).substr(12)) ==
          arms);
  CHECK(puppets::DrawnArmsOf("holstered_default") == DrawnArms::None);
  CHECK(puppets::DrawnGroup(DrawnArms::None).empty());
  // And what it strikes with, by its damage.
  CHECK(puppets::ElementGroup(DrawnArms::Mantis, "thermal") == "elemental_mantis_thermal");
  CHECK(puppets::ElementGroup(DrawnArms::Strong, "chemical") == "elemental_strong_chemical");
  CHECK(puppets::ElementGroup(DrawnArms::Nanowire, "electric") == "elemental_nanowire_electric");
  CHECK(puppets::ElementGroup(DrawnArms::Launcher, "") == "elemental_launcher_base");
  CHECK(puppets::ElementGroup(DrawnArms::Mantis, "physical") == "elemental_mantis_base");
  CHECK(puppets::ElementGroup(DrawnArms::None, "base").empty());
  // None drawn, a mod's skin, no look: nothing.
  CHECK(puppets::DrawnArmsKeys(woman, false, DrawnArms::None).empty());
  CHECK(puppets::DrawnArmsKeys({Key("t0_000_base__full.app", "t0_000_pwa_base__mod")}, false,
                               DrawnArms::Mantis)
            .empty());
  CHECK(puppets::DrawnArmsKeys({}, false, DrawnArms::Mantis).empty());
}

namespace {
using puppets::SeatAct;
using puppets::SeatFlight;
using puppets::SeatSeen;
using puppets::SeatSettle;
using puppets::SeatWant;
using puppets::SettleSeat;

// The engine as the logs show it, and a little worse. Each request takes
// effect 1 to 5 frames after it was asked, 1 in 50 after 1 to 3 s, 1 in 20
// never; an unmount of a body not mounted does nothing; a mount of a body
// still mounted waits, and lands some frames after it is out; 1 mount in 30
// lets go again. A car that goes takes its rider's mount with it.
// And the body's own mind (its behaviour tree; seat-exit-in-wait on round-2,
// 2026-12-24): a mount leaves it a request for that car, which it looks at
// every 0.2 s: in that car, it drops it; in none, it mounts it itself.
struct LateMounts {
  struct Request {
    int lands{}; // the frame
    int car{};   // mounted in (1, 2); 0: taken out
  };
  std::mt19937 &random;
  bool deaf{}; // nothing it is asked ever lands
  std::vector<Request> asked;
  std::vector<int> waiting; // cars whose mount found it mounted
  int in{};                 // the car it is in (0: none)
  int letsGo{};             // the frame a loose mount lets go (0: it holds)
  bool minds{};             // it has a mind of its own
  bool stubborn{};          // which forgets nothing it is told to
  int wants{};              // the car its mind wants to be in (0: none)
  int looks{};              // the frame its mind looks next
  int own{};                // mounts its mind did
  std::array<bool, 3> here{true, true, true};

  int Dice(int sides) { return std::uniform_int_distribution(0, sides - 1)(random); }
  void Ask(int frame, int car) {
    if (deaf || Dice(20) == 0)
      return;
    asked.push_back({frame + (Dice(50) == 0 ? 30 + Dice(60) : 1 + Dice(5)), car});
  }
  void Land(int frame, int car) {
    in = here[static_cast<std::size_t>(car)] ? car : 0;
    letsGo = in != 0 && Dice(30) == 0 ? frame + 1 + Dice(3) : 0;
    if (minds)
      wants = in;
  }
  void Forget() {
    if (!stubborn)
      wants = 0;
  }
  void Think(int frame) {
    if (frame < looks)
      return;
    looks = frame + 6 + Dice(3);
    if (wants != 0 && in == 0 && here[static_cast<std::size_t>(wants)]) {
      in = wants;
      ++own;
    } else if (wants == in) {
      wants = 0;
    }
  }
  void Gone(int car) {
    here[static_cast<std::size_t>(car)] = false;
    if (in == car)
      in = 0;
    std::erase(waiting, car);
    std::erase_if(asked, [&](const Request &request) { return request.car == car; });
  }
  void Step(int frame) {
    if (letsGo != 0 && frame >= letsGo)
      in = letsGo = 0;
    for (std::size_t i = 0; i < asked.size();) {
      const auto request = asked[i];
      if (request.lands > frame) {
        ++i;
        continue;
      }
      asked.erase(asked.begin() + static_cast<std::ptrdiff_t>(i));
      if (request.car == 0)
        in = letsGo = 0;
      else if (in != 0)
        waiting.push_back(request.car);
      else
        Land(frame, request.car);
    }
    if (in == 0 && !waiting.empty() && Dice(8) == 0) {
      const int car = waiting.front();
      waiting.erase(waiting.begin());
      Land(frame, car);
    }
    Think(frame);
  }
};

// The puppet as Seats.reds drives it. `settled`: by SettleSeat; else asked at
// once and believed, as until 2026-12-24.
struct SeatScript {
  LateMounts engine;
  bool settled{};
  int word{}; // the car its player sits in, by its Seat (0: on foot)
  int held{}; // the one its body does, by our word
  int last{}; // the one it was last mounted in
  float seatAt{};
  SeatFlight flight{};
  float askedAt{};
  int tries{};
  bool rebuilt{};
  int rebuilds{};
  bool forgets{}; // its mind told to forget a mount as the body is taken out

  SeatSeen Seen() const {
    return engine.in == 0 ? SeatSeen::Out : engine.in == last ? SeatSeen::In : SeatSeen::Elsewhere;
  }
  void Ask(int frame, float now, int car) {
    engine.Ask(frame, car);
    flight = car != 0 ? SeatFlight::In : SeatFlight::Out;
    askedAt = now;
  }
  // Out of its seat: on foot, for another seat, or to be seated again.
  void Out(int frame, float now) {
    if (held == 0)
      return;
    held = 0;
    if (settled && flight == SeatFlight::In && engine.in == 0)
      return; // its mount not landed: taken out once it has
    Ask(frame, now, 0);
    if (forgets)
      engine.Forget();
  }
  void Settle(int frame, float now) {
    if (last == 0)
      return;
    const auto want = held != 0 ? SeatWant::Seat : word != 0 ? SeatWant::Again : SeatWant::Foot;
    const auto step = SettleSeat(want, Seen(), flight, now - askedAt, tries, rebuilt);
    if (step.act != SeatAct::None || step.flight != flight)
      askedAt = now;
    flight = step.flight;
    tries = step.tries;
    if (step.steady)
      rebuilt = false;
    if (forgets && held == 0 && flight != SeatFlight::In)
      engine.Forget();
    if (step.act == SeatAct::Rebuild) {
      // A new body: nothing asked for the old one reaches it.
      engine.asked.clear();
      engine.waiting.clear();
      engine.in = engine.wants = held = last = 0;
      flight = SeatFlight::None;
      rebuilt = true;
      ++rebuilds;
    } else if (step.act != SeatAct::None) {
      if (step.act == SeatAct::Dismount)
        engine.Ask(frame, 0);
      if (held != 0)
        seatAt = now + 0.2f;
      held = 0;
    }
  }
  void Sit(int frame, float now) {
    if (word == 0 || held != 0 || now < seatAt || !engine.here[static_cast<std::size_t>(word)] ||
        (settled && (engine.in != 0 || flight != SeatFlight::None)))
      return;
    Ask(frame, now, word);
    held = last = word;
  }
};

struct Ends {
  int wrong{};     // minutes that ended with the body where the word does not have it
  float longest{}; // the longest it was so, in seconds
  int rebuilds{};
};

// Minutes of words at 30 frames a second, in any order: seated in one of two
// cars, on foot (a door, a revive or a respawn elsewhere), seated again, the
// other car, a car gone and back; then 12 s of quiet.
Ends Minutes(bool settled) {
  Ends ends;
  for (unsigned seed = 0; seed < 600; ++seed) {
    std::mt19937 random(seed);
    SeatScript puppet{.engine = {.random = random}, .settled = settled};
    auto &engine = puppet.engine;
    std::array<int, 3> back{};
    int wrong = 0;
    for (int frame = 0; frame < 72 * 30; ++frame) {
      const float now = static_cast<float>(frame) / 30.f;
      engine.Step(frame);
      if (settled)
        puppet.Settle(frame, now);
      for (std::size_t car = 1; car < 3; ++car)
        if (!engine.here[car] && frame >= back[car])
          engine.here[car] = true;
      if (frame < 60 * 30) {
        const int said = engine.Dice(60);
        if (said == 0 && puppet.word == 0) {
          puppet.word = 1 + engine.Dice(2);
          puppet.seatAt = now;
        } else if (said == 1) {
          puppet.word = puppet.tries = 0;
          puppet.Out(frame, now);
        } else if (said <= 4 && puppet.held != 0) {
          puppet.Out(frame, now);
          puppet.seatAt = now + 0.2f;
        } else if (said == 5 && puppet.word != 0) {
          puppet.word = 3 - puppet.word;
          puppet.tries = 0;
          puppet.Out(frame, now);
          puppet.seatAt = now;
        } else if (said == 6 && engine.Dice(4) == 0) {
          const int car = 1 + engine.Dice(2);
          engine.Gone(car);
          back[static_cast<std::size_t>(car)] = frame + 1 + engine.Dice(90);
        }
      }
      puppet.Sit(frame, now);
      const bool away = puppet.word != 0 && !engine.here[static_cast<std::size_t>(puppet.word)];
      wrong = engine.in == puppet.word || away ? 0 : wrong + 1;
      ends.longest = std::max(ends.longest, static_cast<float>(wrong) / 30.f);
    }
    ends.wrong += engine.in != puppet.word;
    ends.rebuilds += puppet.rebuilds;
  }
  return ends;
}
} // namespace

TEST_CASE("puppets: a seat's request, step by step") {
  constexpr auto kNone = SeatFlight::None;
  constexpr auto kIn = SeatFlight::In;
  constexpr auto kOut = SeatFlight::Out;
  constexpr auto kNoAct = SeatAct::None;
  using enum SeatSeen;
  const auto settle = [](SeatWant want, SeatSeen seen, SeatFlight flight, float since,
                         int tries = 0, bool rebuilt = false) {
    return SettleSeat(want, seen, flight, since, tries, rebuilt);
  };
  // As its word has it: the tries kept until it has stayed so for a second.
  CHECK(settle(SeatWant::Seat, In, kNone, 0.5f, 3) == SeatSettle{kNone, kNoAct, 3, false});
  CHECK(settle(SeatWant::Seat, In, kNone, 1.f, 3) == SeatSettle{kNone, kNoAct, 0, true});
  CHECK(settle(SeatWant::Foot, Out, kNone, 1.f, 3) == SeatSettle{kNone, kNoAct, 0, true});
  // Out to be seated again: kept for the next mount, however long.
  CHECK(settle(SeatWant::Again, Out, kNone, 9.f, 3) == SeatSettle{kNone, kNoAct, 3, false});
  // A request on its way is waited for, and over once seen.
  CHECK(settle(SeatWant::Seat, Out, kIn, 0.05f) == SeatSettle{kIn, kNoAct, 0, false});
  CHECK(settle(SeatWant::Seat, In, kIn, 0.05f) == SeatSettle{});
  CHECK(settle(SeatWant::Foot, In, kOut, 0.05f) == SeatSettle{kOut, kNoAct, 0, false});
  CHECK(settle(SeatWant::Foot, Out, kOut, 0.05f) == SeatSettle{});
  // Got out before its mount landed: waited for, then taken out.
  CHECK(settle(SeatWant::Foot, Out, kIn, 0.05f) == SeatSettle{kIn, kNoAct, 0, false});
  CHECK(settle(SeatWant::Foot, In, kIn, 0.1f) == SeatSettle{kOut, SeatAct::Dismount, 0, false});
  // A mount landed long after; an unmount lost; the same while it waits for
  // its next seat; the mount of the car before.
  CHECK(settle(SeatWant::Foot, In, kNone, 30.f) == SeatSettle{kOut, SeatAct::Dismount, 3, false});
  // Again before it stood still for a second: a new body, whatever it was given.
  CHECK(settle(SeatWant::Foot, In, kNone, .2f, 3) == SeatSettle{kNone, SeatAct::Rebuild, 0, false});
  CHECK(settle(SeatWant::Foot, In, kNone, .2f, 3, true) ==
        SeatSettle{kNone, SeatAct::Rebuild, 0, false});
  CHECK(settle(SeatWant::Foot, In, kOut, 1.f, 1) == SeatSettle{kOut, SeatAct::Dismount, 2, false});
  CHECK(settle(SeatWant::Again, In, kNone, .3f) == SeatSettle{kOut, SeatAct::Dismount, 0, false});
  CHECK(settle(SeatWant::Seat, Elsewhere, kNone, 9.f) ==
        SeatSettle{kOut, SeatAct::Dismount, 1, false});
  CHECK(settle(SeatWant::Foot, Elsewhere, kNone, 9.f) ==
        SeatSettle{kOut, SeatAct::Dismount, 3, false});
  // A mount that never came, and a rider the engine let go of (its car
  // gone): watched for a request's time, then asked for anew.
  CHECK(settle(SeatWant::Seat, Out, kIn, 1.f) == SeatSettle{kNone, SeatAct::Reseat, 1, false});
  CHECK(settle(SeatWant::Seat, Out, kNone, 9.f) == SeatSettle{kIn, kNoAct, 0, false});
  // The engine's own way in or out is left to end.
  CHECK(settle(SeatWant::Moving, Out, kNone, 1.5f) == SeatSettle{});
  CHECK(settle(SeatWant::Moving, In, kNone, 1.5f) == SeatSettle{});
  // Enough of it: a new body, once; then asked for every five seconds.
  constexpr int kMax = puppets::kSeatTries;
  CHECK(settle(SeatWant::Foot, In, kOut, 1.f, kMax) ==
        SeatSettle{kNone, SeatAct::Rebuild, 0, false});
  CHECK(settle(SeatWant::Seat, Out, kIn, 1.f, kMax) ==
        SeatSettle{kNone, SeatAct::Rebuild, 0, false});
  CHECK(settle(SeatWant::Foot, In, kOut, 1.f, kMax, true) ==
        SeatSettle{kOut, SeatAct::Dismount, kMax + 1, false});
  CHECK(settle(SeatWant::Foot, In, kOut, 4.9f, kMax + 1, true) ==
        SeatSettle{kOut, kNoAct, kMax + 1, false});
  CHECK(settle(SeatWant::Foot, In, kOut, 5.f, kMax + 1, true) ==
        SeatSettle{kOut, SeatAct::Dismount, kMax + 1, false});
}

TEST_CASE("puppets: out of its seat, our controller is on its body or it gets a new one") {
  using puppets::FootAct;
  using puppets::FootStep;
  constexpr float kNot = -1.f;
  CHECK(FootStep(true, 0.6f, kNot, true) == FootAct::None);
  CHECK(FootStep(true, puppets::kFootMost, kNot, true) == FootAct::Done);
  // Not yet handed over: nothing for a second. Then once more.
  CHECK(FootStep(false, 0.9f, kNot, false) == FootAct::None);
  CHECK(FootStep(false, 1.f, kNot, true) == FootAct::HandOver);
  CHECK(FootStep(false, 1.1f, 0.1f, false) == FootAct::None);
  // Out of our V's view at once, in it a second later at most.
  CHECK(FootStep(false, puppets::kFootSoon, 0.5f, false) == FootAct::Rebuild);
  CHECK(FootStep(false, puppets::kFootSoon, 0.5f, true) == FootAct::None);
  CHECK(FootStep(false, puppets::kFootMost, 1.5f, true) == FootAct::Rebuild);
  // Lost late (a hit's reaction): the second hand-over gets its time, seen or
  // not, and is not taken for done the moment it is made.
  CHECK(FootStep(false, 2.4f, kNot, true) == FootAct::HandOver);
  CHECK(FootStep(false, 2.6f, 0.2f, false) == FootAct::None);
  CHECK(FootStep(true, 2.6f, 0.2f, false) == FootAct::None);
  CHECK(FootStep(true, 2.9f, 0.5f, false) == FootAct::Done);
  CHECK(FootStep(false, 2.9f, 0.5f, true) == FootAct::Rebuild);
  static_assert(puppets::kFootMost - puppets::kFootSoon <= 1.f);
}

TEST_CASE("puppets: our controller lost on foot, no seat in it, is seen") {
  CHECK(puppets::LostController(true, false, false));
  CHECK_FALSE(puppets::LostController(true, true, false));
  CHECK_FALSE(puppets::LostController(true, false, true));   // something else places it
  CHECK_FALSE(puppets::LostController(false, false, false)); // not on it yet
  CHECK_FALSE(puppets::LostForGood(puppets::kLostFor - 0.1f));
  CHECK(puppets::LostForGood(puppets::kLostFor));
}

TEST_CASE("puppets: the body where its player's word has it, whatever the order") {
  const auto now = Minutes(true);
  MESSAGE("longest away from its word: ", now.longest, " s; new bodies: ", now.rebuilds);
  CHECK(now.wrong == 0);
  CHECK(now.longest < 6.f);
  // Late, lost and loose mounts alone hardly ever need a new body.
  CHECK(now.rebuilds < 3);
  // Asked at once and believed, as until 2026-12-24: some never come right.
  const auto before = Minutes(false);
  MESSAGE("before: ", before.wrong, " of 600 minutes ended wrong");
  CHECK(before.wrong > 0);
}

TEST_CASE("puppets: seated again every 50 ms is no stuck body") {
  // seat-exit-in-wait's storm, 12 s of it, then on foot.
  int rebuilds = 0, wrong = 0;
  for (unsigned seed = 0; seed < 200; ++seed) {
    std::mt19937 random(seed);
    SeatScript puppet{.engine = {.random = random}, .settled = true, .word = 1};
    for (int frame = 0; frame < 24 * 30; ++frame) {
      const float now = static_cast<float>(frame) / 30.f;
      puppet.engine.Step(frame);
      puppet.Settle(frame, now);
      if (frame < 12 * 30 && frame % 2 == 0 && puppet.held != 0) {
        puppet.Out(frame, now);
        puppet.seatAt = now + 0.2f;
      } else if (frame == 12 * 30) {
        puppet.word = puppet.tries = 0;
        puppet.Out(frame, now);
      }
      puppet.Sit(frame, now);
    }
    rebuilds += puppet.rebuilds;
    wrong += puppet.engine.in != 0;
  }
  CHECK(wrong == 0);
  // Six requests lost with no quiet second between: 1 storm in 200 here, where
  // 1 request in 20 is lost.
  CHECK(rebuilds <= 2);
}

namespace {
struct Exits {
  int again{};     // of 200 exits, those whose body was put back in the car
  int wrong{};     // those that ended in it
  int rebuilds{};  // new bodies for it
  float longest{}; // the last time it was put back, seconds after the exit
};

// seat-exit-in-wait's storm with a body that has a mind of its own, then on
// foot for 20 s.
Exits StormThenOut(bool forgets, bool stubborn) {
  Exits exits;
  for (unsigned seed = 0; seed < 200; ++seed) {
    std::mt19937 random(seed);
    SeatScript puppet{.engine = {.random = random, .minds = true, .stubborn = stubborn},
                      .settled = true,
                      .word = 1,
                      .forgets = forgets};
    int before = 0, last = 0;
    for (int frame = 0; frame < 32 * 30; ++frame) {
      const float now = static_cast<float>(frame) / 30.f;
      puppet.engine.Step(frame);
      puppet.Settle(frame, now);
      if (frame < 12 * 30 && frame % 2 == 0 && puppet.held != 0) {
        puppet.Out(frame, now);
        puppet.seatAt = now + 0.2f;
      } else if (frame == 12 * 30) {
        puppet.word = puppet.tries = 0;
        puppet.Out(frame, now);
        before = puppet.engine.own;
        puppet.rebuilds = 0;
      }
      puppet.Sit(frame, now);
      if (frame > 12 * 30 && puppet.engine.own != before) {
        before = puppet.engine.own;
        last = frame - 12 * 30;
      }
    }
    exits.again += last != 0;
    exits.wrong += puppet.engine.in != 0;
    exits.rebuilds += puppet.rebuilds;
    exits.longest = std::max(exits.longest, static_cast<float>(last) / 30.f);
  }
  return exits;
}
} // namespace

TEST_CASE("puppets: a body whose own mind wants back in the car") {
  // The mount it was taken out of is still asked for in its mind, and each
  // mount of its own asks again: 8 of 11 exits of seat-exit-in-wait were put
  // back every 0.27 s until their player left (round-2, 2026-12-24). Whatever
  // it is told, the second time ends it: a new body, soon after the exit.
  for (const bool told : {false, true}) {
    const auto stubborn = StormThenOut(told, true);
    MESSAGE("stubborn: ", stubborn.again, " of 200 put back, ", stubborn.rebuilds,
            " new bodies, until ", stubborn.longest, " s after the exit");
    CHECK(stubborn.again > 20);
    CHECK(stubborn.wrong == 0);
    // (Requests lost or 3 s late here too: seconds, never as long as it stays.)
    CHECK(stubborn.longest < 3.f);
    // (A mount of ours that lands late may be the first of the two.)
    CHECK(stubborn.rebuilds < stubborn.again + 10);
  }
  // A mind that forgets when told: never put back, no new body.
  const auto forgets = StormThenOut(true, false);
  CHECK(forgets.wrong == 0);
  CHECK(forgets.rebuilds <= 2);
  CHECK(forgets.longest < 1.f);
}

TEST_CASE("puppets: an engine that hears no seat request ends in a new body, once") {
  std::mt19937 random(1);
  for (const int word : {1, 0}) {
    SeatScript puppet{.engine = {.random = random, .deaf = true}, .settled = true, .word = word};
    puppet.engine.in = word == 0 ? 1 : 0;
    puppet.last = 1;
    int first = 0;
    for (int frame = 0; frame < 120 * 30; ++frame) {
      const float now = static_cast<float>(frame) / 30.f;
      puppet.engine.Step(frame);
      puppet.Settle(frame, now);
      puppet.Sit(frame, now);
      if (puppet.rebuilds == 1 && first == 0)
        first = frame;
    }
    CHECK(puppet.rebuilds == 1);
    CHECK(first < 10 * 30);
    CHECK(puppet.engine.in == 0); // on foot, or beside its seat, not stuck in one
  }
}

TEST_CASE("puppets: a mount that never holds ends in a new body too") {
  // Seen in its seat for one tick, gone the next, for ever.
  SeatFlight flight = SeatFlight::None;
  float askedAt = 0.f;
  int tries = 0;
  bool held = true, asked = true, in = false, rebuilt = false;
  for (int frame = 0; frame < 60 * 30 && !rebuilt; ++frame) {
    const float now = static_cast<float>(frame) / 30.f;
    in = std::exchange(asked, false);
    const auto step =
        SettleSeat(held ? SeatWant::Seat : SeatWant::Again, in ? SeatSeen::In : SeatSeen::Out,
                   flight, now - askedAt, tries, false);
    if (step.act != SeatAct::None || step.flight != flight)
      askedAt = now;
    flight = step.flight;
    tries = step.tries;
    rebuilt = step.act == SeatAct::Rebuild;
    if (step.act == SeatAct::Reseat) {
      held = false;
    } else if (!held) {
      held = asked = true;
      flight = SeatFlight::In;
      askedAt = now;
    }
  }
  CHECK(rebuilt);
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

TEST_CASE("a look's piece is worn only once it is known to be an appearance") {
  using puppets::Piece;
  CHECK(puppets::PieceStep(false, false, false, 0.f) == Piece::Wait);
  CHECK(puppets::PieceStep(false, false, false, puppets::kPieceLoads - 0.1f) == Piece::Wait);
  CHECK(puppets::PieceStep(true, false, true, 0.1f) == Piece::Wear);
  CHECK(puppets::PieceStep(true, false, true, 60.f) == Piece::Wear);
  // A mesh, an entity, a scene: any other file of the game.
  CHECK(puppets::PieceStep(true, false, false, 0.1f) == Piece::LeaveOff);
  // No such file: the engine's own to skip, as before.
  CHECK(puppets::PieceStep(false, true, false, 0.1f) == Piece::Wear);
  CHECK(puppets::PieceStep(false, false, false, puppets::kPieceLoads) == Piece::LeaveOff);
}

TEST_CASE("the scene's arm colours are a partner's only while our V has no style") {
  using Colours = puppets::SceneArmColours;
  using Step = Colours::Step;
  const auto red = puppets::ArmColoursOf(0xFF0000, 0x00FF00);
  const auto blue = puppets::ArmColoursOf(0x0000FF, 0x101010);
  CHECK(red == (proto::kArmColoursOn | 0xFF000000FF00ULL));
  CHECK(puppets::ArmColoursOf(0, 0) == proto::kArmColoursOn);
  CHECK(puppets::ArmColoursOf(-1, 5) == 0);
  CHECK(puppets::ArmColoursOf(5, -1) == 0);
  const std::vector<Colours::Partner> none, plain{{2, 0}, {3, 0}}, one{{2, 0}, {3, red}},
      two{{2, blue}, {3, red}};

  // Alone, or nobody with a style: nothing is ever asked of the engine,
  // whatever our own V wears and the game does.
  Colours solo;
  for (const bool ours : {false, true})
    for (const bool gameSet : {false, true})
      for (const auto &there : {none, plain})
        CHECK(solo.Next(ours, gameSet, there) == Step::Keep);
  CHECK(solo.On() == 0);

  // Theirs once, and ours back as they leave (or the session ends).
  Colours scene;
  CHECK(scene.Next(false, false, one) == Step::Theirs);
  CHECK(scene.On() == red);
  CHECK(scene.Whose() == 3);
  CHECK(scene.Next(false, false, one) == Step::Keep);
  CHECK(scene.Next(false, false, none) == Step::Ours);
  CHECK(scene.Next(false, false, none) == Step::Keep);

  // The first keeps them; the next has them once the first has none.
  CHECK(scene.Next(false, false, one) == Step::Theirs);
  CHECK(scene.Next(false, false, two) == Step::Keep);
  CHECK(scene.Whose() == 3);
  CHECK(scene.Next(false, false, std::vector<Colours::Partner>{{2, blue}, {3, 0}}) == Step::Theirs);
  CHECK(scene.On() == blue);
  // Other colours of the same partner.
  CHECK(scene.Next(false, false, std::vector<Colours::Partner>{{2, red}}) == Step::Theirs);

  // We choose a style: the game hands ours over by itself. Then we take it off.
  CHECK(scene.Next(true, true, two) == Step::Keep);
  CHECK(scene.On() == 0);
  CHECK(scene.Next(true, false, two) == Step::Keep);
  CHECK(scene.Next(false, true, two) == Step::Theirs);
  // A style of ours the game said nothing of: ours are put back by us.
  CHECK(scene.Next(true, false, two) == Step::Ours);
  // The game sets its own while we have none (a load): theirs again.
  CHECK(scene.Next(false, false, one) == Step::Theirs);
  CHECK(scene.Next(false, true, one) == Step::Theirs);
}

TEST_CASE("puppets: another arm alone is changed on the body it is on") {
  const auto head = Key("h0_000_base__basehead.app", "pale"),
             torso = Key("t0_000_base__full.app", "pale"),
             plain = Key("a0_000_base__full.app", "pale"),
             nails = Key("a0_000_base__nails.app", "one"),
             fists = Key("arms\\strong_arms\\mox_tpp.app", "male");
  const std::vector was{head, torso, plain, nails}, now{head, torso, fists, nails};
  const auto swap = puppets::ArmsAlone(was, now);
  REQUIRE(swap);
  CHECK(swap->off == std::vector{plain});
  CHECK(swap->on == std::vector{fists});
  // Two parts in the place of one, and back.
  const auto more = puppets::ArmsAlone(was, {head, torso, fists, plain, nails});
  CHECK_FALSE(more); // nothing goes: never one arm on top of another
  const auto link = Key("arms\\personal_link.app", "default");
  const auto both = puppets::ArmsAlone(was, {head, torso, fists, link, nails});
  REQUIRE(both);
  CHECK(both->on.size() == 2);
  // The same head and body named in another order, as a look read again.
  const auto hair = Key("hh_000_base__hair.app", "red");
  const auto turned =
      puppets::ArmsAlone({head, hair, torso, plain, nails}, {hair, head, torso, nails, fists});
  REQUIRE(turned);
  CHECK(turned->off == std::vector{plain});
  CHECK(turned->on == std::vector{fists});
  CHECK_FALSE(puppets::ArmsAlone({head, hair, torso, plain}, {head, torso, fists}));
  // Another head, another skin, no torso, the same look, an arm less.
  CHECK_FALSE(puppets::ArmsAlone(was, {fists, torso, fists, nails}));
  CHECK_FALSE(puppets::ArmsAlone(was, {head, Key("t0_000_base__full.app", "dark"), fists, nails}));
  CHECK_FALSE(puppets::ArmsAlone({head, plain}, {head, fists}));
  CHECK_FALSE(puppets::ArmsAlone(was, was));
  CHECK_FALSE(puppets::ArmsAlone(was, {head, torso, plain}));
  CHECK_FALSE(puppets::ArmsAlone({}, now));
}

TEST_CASE("puppets: eyes, lashes and brows under ArchiveXL's names are the game's") {
  // The two looks of 2026-12-28 11:06, their keys that differed: another style
  // of the arms, and one face named twice.
  const proto::AppearanceKey eyes{0x7aa10b870b773e8b, 0x1071a544bd0da7b3},
      brows{0x9abf187c3555613c, 0x6875ad728eaa4cf8}, lashes{0x5ffbfe358af802dd, 0xfad0da2e569314a2},
      eyes2{0xdea52cf038a18f64, 0x1071a544bd0da7b3}, brows2{0xfbe31b1dab0b8915, 0x6875ad728eaa4cf8},
      lashes2{0xf1da7edfe34c0b1e, 0xfad0da2e569314a2}, plain{0x9fe8cc9d970ce64a, 0x49a80e5de57789a},
      styled{0xc174f742769a60bf, 0x1f6a59a2cea667b0};
  const auto torso = Key("t0_000_base__full.app", "pale");
  const std::vector was{eyes, brows, lashes, torso, plain};
  const auto swap = puppets::ArmsAlone(was, {eyes2, brows2, lashes2, torso, styled});
  REQUIRE(swap);
  CHECK(swap->off == std::vector{plain});
  CHECK(swap->on == std::vector{styled});
  CHECK(puppets::SameLook(was, {eyes2, brows2, lashes2, torso, plain}));
  CHECK_FALSE(puppets::SameLook(was, {eyes2, brows2, lashes2, torso, styled}));
  // Eyes of another colour are others, under either name.
  const proto::AppearanceKey green{eyes2.resource, 1};
  CHECK_FALSE(puppets::SameLook(was, {green, brows2, lashes2, torso, plain}));
  CHECK_FALSE(puppets::ArmsAlone(was, {green, brows2, lashes2, torso, styled}));
  CHECK_FALSE(puppets::SameLook({}, {}));
}
