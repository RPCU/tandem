#include "tandem/puppet_rules.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::puppets {
Look LookStep(bool dressed, bool lookChanged, bool bodyOn, float lookRetryAt, float now) {
  if (!dressed)
    return Look::Dress;
  if (lookChanged)
    return Look::Redress;
  return !bodyOn && now >= lookRetryAt ? Look::Retry : Look::Keep;
}

std::vector<proto::ShapePart> ShapeSteps(const std::vector<proto::ShapePart> &worn,
                                         const std::vector<proto::ShapePart> &wanted) {
  std::vector<proto::ShapePart> steps;
  for (const auto &part : wanted)
    if (part.region && part.target && !std::ranges::contains(worn, part) &&
        !std::ranges::contains(steps, part.region, &proto::ShapePart::region))
      steps.push_back(part);
  for (const auto &part : worn)
    if (!std::ranges::contains(wanted, part.region, &proto::ShapePart::region))
      steps.push_back({part.region, 0});
  return steps;
}

Dressed DressStep(bool clothesOn, float waited, bool again, bool needed) {
  if (clothesOn || needed)
    return Dressed::Show;
  return waited >= (again ? kRedressMost : kDressMost) ? Dressed::Late : Dressed::Wait;
}

Relook RelookStep(bool wears, std::uint64_t worn, std::uint64_t wanted) {
  if (!wears)
    return Relook::Schedule;
  return worn == wanted ? Relook::Keep : Relook::Rebuild;
}

bool StandsIn(std::string_view record) {
  return record.starts_with("Character.TandemPuppet") && record != "Character.TandemPuppetTest";
}

Arm ArmStep(bool dressed, bool heldChanged, float armCheckAt, float now, bool handBusy) {
  if (!dressed || handBusy)
    return Arm::Keep;
  if (heldChanged)
    return Arm::Rearm;
  return armCheckAt > 0.0f && now >= armCheckAt ? Arm::Check : Arm::Keep;
}

std::string_view ArmsGroup(std::string_view holstered) {
  for (std::string_view group :
       {"holstered_mantis", "holstered_strong", "holstered_nanowire", "holstered_launcher"})
    if (holstered == group)
      return group;
  return "holstered_default";
}

bool ArmsPart(std::string_view component) {
  return component.starts_with("a0_") || component.find("nail") != std::string_view::npos ||
         component == "right_arm" || component == "left_arm";
}

Arms ArmsStep(bool hide, bool hidden, float armsCheckAt, float now) {
  if (!hide)
    return hidden ? Arms::Show : Arms::Keep;
  return !hidden || now >= armsCheckAt ? Arms::Hide : Arms::Keep;
}

bool Reseats(bool dressed, bool seatChanged) { return dressed && seatChanged; }

bool YieldsSeat(bool yielded, bool driverSeat, bool claimed) {
  return claimed && !yielded && !driverSeat;
}

Seat SeatStep(bool wantsSeat, float seatRetryAt, bool seated, float seatCheckAt, float now) {
  if (wantsSeat && now >= seatRetryAt)
    return Seat::Try;
  return seated && seatCheckAt > 0.0f && now >= seatCheckAt ? Seat::Check : Seat::Keep;
}

bool FollowsCar(bool car, bool ourWheel) { return car && !ourWheel; }

bool Posed(bool dressed, bool mirror) { return dressed && !mirror; }

bool ReattachDue(bool controlled, float reattachAt, float now) {
  return !controlled && reattachAt > 0.0f && now > reattachAt;
}

bool ControllerDue(bool mirror, bool controlled, bool wants, bool seatMoving) {
  return !mirror && !controlled && wants && !seatMoving;
}

bool KeepsBody(bool mirror, bool controlled, bool mounted, bool inWorkspot, bool busy) {
  return !mirror && controlled && !mounted && !inWorkspot && !busy;
}

bool ArrivalDue(float arrivalAt, float now) { return arrivalAt > 0.0f && now >= arrivalAt; }

SeatSettle SettleSeat(SeatWant want, SeatSeen seen, SeatFlight flight, float since,
                      std::int32_t tries, bool rebuilt) {
  const bool stuck = rebuilt && tries > kSeatTries;
  const bool landed = flight == SeatFlight::None ||
                      seen == (flight == SeatFlight::In ? SeatSeen::In : SeatSeen::Out);
  if (!landed && since < (stuck ? kSeatStuck : kSeatRequest))
    return {flight, SeatAct::None, tries, false};
  if (want == SeatWant::Moving)
    return {SeatFlight::None, SeatAct::None, tries, false};
  if (seen == (want == SeatWant::Seat ? SeatSeen::In : SeatSeen::Out)) {
    // Right: the tries are forgotten once it stays so (a mount may let go
    // again the next tick), and never between two seats.
    const bool steady =
        want != SeatWant::Again && flight == SeatFlight::None && since >= kSeatRequest;
    return {SeatFlight::None, SeatAct::None, steady ? 0 : tries, steady};
  }
  // In its seat by our word, not by the engine's: as a mount just asked for.
  if (seen == SeatSeen::Out && flight == SeatFlight::None)
    return {SeatFlight::In, SeatAct::None, tries, false};
  // A request lost is a try, and so is a mount nobody asked for (the body's
  // own mind puts it back); a mount of ours that lands after its word went,
  // or while it is seated again and again, is not.
  // On foot such a mount comes again and again: the second ends it, with a new
  // body whatever it was given before (that one was never in the car).
  const bool back = landed && flight == SeatFlight::None && want == SeatWant::Foot;
  if (back)
    tries += kSeatBack;
  else if (!landed || (flight == SeatFlight::None && want != SeatWant::Again))
    ++tries;
  if (tries > kSeatTries && (back || !rebuilt))
    return {SeatFlight::None, SeatAct::Rebuild, 0, false};
  tries = std::min(tries, kSeatTries + 1);
  if (seen != SeatSeen::Out)
    return {SeatFlight::Out, SeatAct::Dismount, tries, false};
  return {SeatFlight::None, SeatAct::Reseat, tries, false};
}

FootAct FootStep(bool ours, float since, float again, bool inView) {
  const bool handed = again >= 0.f, waits = handed && again < kFootAgain;
  if (ours)
    return since >= kFootMost && !waits ? FootAct::Done : FootAct::None;
  if (since < kFootSeen)
    return FootAct::None;
  if (!handed)
    return FootAct::HandOver;
  if (waits || since < kFootSoon || (inView && since < kFootMost))
    return FootAct::None;
  return FootAct::Rebuild;
}

bool SeatPoseLate(std::uint64_t posed, std::uint64_t seatPosed, float since) {
  return seatPosed != 0 && posed <= seatPosed + kSeatPoseUs && since < kSeatPoseWait;
}

bool ColliderOff(bool off, float flat, float rise) {
  if (flat < 0.0f || std::fabs(rise) > (off ? kContactRiseOn : kContactRise))
    return false;
  return flat <= (off ? kContactOn : kContactOff);
}

SeatMove EnterMove(bool fromFoot, float distance, float vehicleSpeed, bool guarded) {
  if (!guarded || !fromFoot || distance < 0.f || distance > kSeatMoveReach ||
      vehicleSpeed > kSeatMoveStill)
    return SeatMove::Instant;
  return SeatMove::Animated;
}

SeatMove ExitMove(float sinceHardExit, float vehicleSpeed, bool guarded) {
  if (!guarded || (sinceHardExit >= 0.f && sinceHardExit < kHardExitSeconds) ||
      vehicleSpeed > kSeatMoveStill)
    return SeatMove::Instant;
  return SeatMove::Animated;
}

float SeatMoveSeconds(float authored) {
  if (!(authored > 0.f))
    return 1.5f;
  return std::clamp(authored, 1.f, 3.f);
}

VehicleGo VehicleGoStep(bool holds, bool mounted, float waited, float sinceOut) {
  if (!holds)
    return VehicleGo::Goes;
  if (sinceOut < 0.f)
    return VehicleGo::LetOut;
  // Out of the seat, its state machine a frame or two behind: left to it
  // (LostSeatStep takes over when it stays).
  if (!mounted && waited < kGoMost)
    return VehicleGo::Waits;
  if (sinceOut < kGoOutAgain)
    return VehicleGo::Waits;
  return waited < kGoMost ? VehicleGo::LetOut : VehicleGo::LetAgain;
}

int LostSeatStep(int state, bool gone, float seconds, int done) {
  constexpr int kNone = 0, kTransition = 4, kScene = 7;
  constexpr float kFirst = 2.f, kNext = 3.f, kLonger = 10.f;
  if (state == kNone || done >= 3)
    return 0;
  if (state == kScene)
    return gone && seconds >= kLonger ? 4 : 0;
  const float first = gone && state != kTransition ? kFirst : kLonger;
  const float due = first + kNext * static_cast<float>(done);
  return seconds >= due ? done + 1 : 0;
}

SeatEnd SeatMoveEnd(bool mounted, bool inSeatSlot, bool inSeatWorkspot, float late) {
  if (mounted && inSeatWorkspot)
    return SeatEnd::Took;
  if (mounted && late < kSeatSettle)
    return SeatEnd::Wait;
  if (mounted && inSeatSlot)
    return SeatEnd::InSlot;
  return SeatEnd::Again;
}

float ReattachDelay(float sinceHardExit) {
  return sinceHardExit >= 0.f && sinceHardExit < kHardExitSeconds ? 0.1f : 0.5f;
}

bool ObstacleOn(bool mounted, bool away) { return !mounted && !away; }
} // namespace tandem::puppets
