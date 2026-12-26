#include "tandem/revive.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>

namespace tandem::revive {
bool Every(float now, float last, float every) { return now - last >= every; }

bool Due(float at, float now) { return at > 0.0f && now >= at; }

float Started(float since, float now) { return since < 0.0f ? now : since; }

float Dt(float now, float last) { return last > 0.0f ? now - last : 0.0f; }

bool AtFloor(float health, bool kept) { return !kept && health <= kFloor; }

bool Protect(std::int32_t others, std::int32_t life, bool release) {
  return others > 0 || life != kUp || release;
}

bool Held(std::int32_t life, bool release) { return life != kUp && !release; }

bool KeepsWorld(std::int32_t life, bool dying) { return life != kUp && !dying; }

bool WasDown(std::int32_t life, bool release, bool dying, bool lost) {
  return life != kUp || release || dying || lost;
}

bool SeatsWhenUp(bool car, std::int32_t life, bool release) {
  return car && life == kUp && !release;
}

bool GraceOver(bool invulnerable, std::int32_t life, float graceUntil, float now) {
  return invulnerable && life == kUp && Due(graceUntil, now);
}

float UpHealth(bool ours, bool protect) {
  if (ours)
    return kUpHealth;
  return protect ? kSecondHeartHealth : -1.0f;
}

std::uint32_t StacksOff(bool seen, std::uint32_t before, std::uint32_t now) {
  return seen && now > before ? now - before : 0;
}

std::int32_t PhoneViewBack(bool seen, std::int32_t before, std::int32_t now) {
  return seen && now == kPhoneForceHide && before != kPhoneForceHide ? before : -1;
}

bool RecordsDeath(bool held) { return !held; }

Fall FallOf(bool protect, std::int32_t life, std::int32_t upOthers, bool host, bool testOut,
            bool forceKilled, float now, float revivedAt) {
  if (!protect || life != kUp)
    return Fall::None;
  if (upOthers == 0)
    return host ? Fall::HostDies : Fall::OutAlone;
  if (testOut)
    return Fall::OutTest;
  // Killed outright: the host's V is the story's, whose quest kills it to
  // end a run (questCharacterManagerCombat_Kill, q305's Cerberus, research
  // engine/combat.md §13.241) and waits for the game's death screen and
  // reload; a guest's (no quest of its own runs) is out.
  if (forceKilled)
    return host ? Fall::HostDies : Fall::OutKilled;
  if (now - revivedAt < kCooldown)
    return Fall::OutAgain;
  return Fall::Down;
}

std::int32_t LifeAfter(Fall fall) {
  switch (fall) {
  case Fall::None:
  case Fall::HostDies:
    return kUp;
  case Fall::Down:
    return kDown;
  default:
    return kOut;
  }
}

std::int32_t DownNotice(std::int32_t life, std::int32_t upOthers) {
  if (life == kDown)
    return upOthers > 0 ? 0 : 1;
  return upOthers > 0 ? 2 : 3;
}

bool ViewDue(bool said, float now, float downAt) { return !said && now - downAt >= kViewAfter; }

bool WaterDue(float placeAt, float now, float last) {
  return placeAt == 0.0f && Every(now, last, kWaterEvery);
}

float AloneFor(bool lost) { return lost ? kLostFor : kAloneFor; }

bool AloneDies(bool lost, float now, float since) { return now - since >= AloneFor(lost); }

bool GivesUp(std::int32_t life, bool reviving, float now, float since) {
  return life == kDown && !reviving && now - since >= kDownFor;
}

std::int32_t DownLeft(std::int32_t life, bool reviving, std::int32_t upOthers, float now,
                      float since) {
  if (life != kDown || reviving || upOthers <= 0)
    return -1;
  return static_cast<std::int32_t>(std::ceil(std::clamp(kDownFor - (now - since), 0.f, kDownFor)));
}

bool BackAfterLoss(bool back, std::int32_t hostLife, float hostW) {
  return back && hostLife == kUp && hostW > 0.0f;
}

bool AfterLossWaits(bool fresh, float now, float upSince) {
  return !fresh && now - upSince < kReloadSpotWait;
}

bool ShowsStart(std::uint32_t shown, std::uint32_t reviver) {
  return shown == 0 || shown == reviver;
}

float Progress(float now, float since) { return (now - since) / kHold; }

float SeenDistance(float w, float distance) { return w > 0.0f ? distance : -1.0f; }

Done DoneOf(float distance, float speed, bool seated) {
  if (distance < 0.0f || distance > kDoneReach)
    return Done::Refused;
  if (speed > kStill && seated)
    return Done::Waits;
  return Done::Revived;
}

Waiting WaitingOf(bool present, float now, float since, float speed) {
  if (!present || now - since > kWaitFor)
    return Waiting::Drop;
  if (speed <= kStill)
    return Waiting::Go;
  return Waiting::Keep;
}

bool ReviverStale(float now, float since) { return now - since > kReviverStale; }

bool Calm(std::int32_t flags) { return (flags & kFights) == 0; }

float CalmSince(bool calm, float since, float now) {
  if (!calm)
    return -1.0f;
  return Started(since, now);
}

std::int32_t RespawnWhy(bool calm, float now, float calmSince, float downAt) {
  if (calm && now - calmSince >= kCalmFor)
    return 1;
  if (now - downAt >= kOutFor)
    return 2;
  return 0;
}

float DownAtWaiting(float downAt, float dt, float now) {
  return std::min(std::max(downAt + dt, now - (kOutFor - kLeftAfterWait)), now);
}

std::int32_t NearestUp(std::span<const std::int32_t> lives, std::span<const float> distances) {
  std::int32_t nearest = -1;
  float best = -1.0f;
  const auto n = std::min(lives.size(), distances.size());
  for (std::size_t i = 0; i < n; ++i) {
    if (lives[i] != kUp || distances[i] < 0.0f)
      continue;
    if (best < 0.0f || distances[i] < best) {
      best = distances[i];
      nearest = static_cast<std::int32_t>(i);
    }
  }
  return nearest;
}

bool SeatFits(bool valid, bool driver) { return valid && !driver; }

Spot SpotOf(bool foot, bool testNoSpot, bool car, float partnerSpeed, bool sunken) {
  if (foot && !testNoSpot)
    return Spot::Foot;
  if (car && partnerSpeed <= kCarStopped && !sunken && !testNoSpot)
    return Spot::BesideCar;
  return Spot::None;
}

bool Moving(bool car, bool sunken, bool testNoSpot, float partnerSpeed) {
  return car && !sunken && !testNoSpot && partnerSpeed > kCarStopped;
}

NoSpot NoSpotOf(bool moving, bool refused, float now, float since) {
  if ((moving || refused) && now - since < kSpotWait)
    return NoSpot::Wait;
  return refused ? NoSpot::Near : NoSpot::Far;
}

std::int32_t NoSpotWhy(bool testNoSpot, bool sunken, bool moving, bool car) {
  if (testNoSpot)
    return 0;
  if (sunken)
    return 1;
  if (moving)
    return 2;
  return car ? 3 : 4;
}

bool FootFit(bool seen, std::int32_t life, bool seated, std::int32_t transit,
             std::int32_t placement, bool elsewhere, bool hidden) {
  return seen && life == kUp && !seated && transit == 0 && placement == 0 && !elsewhere && !hidden;
}

float Speed(float distance, float dt, bool known, bool knownBefore) {
  return known && knownBefore && dt < kSpeedGap ? distance / dt : 0.0f;
}

std::int32_t CarOut(bool wrecked, bool upsideDown, bool underWater, float speed) {
  if (speed > kCarStopped)
    return 0;
  if (wrecked)
    return 1;
  if (upsideDown)
    return 2;
  return underWater ? 3 : 0;
}

bool HeadUnder(float depth) { return depth >= kHeadUnder; }

bool FloorDeep(float floor) { return floor >= kDeepFloor; }

std::int32_t RipperdocLeftOut(std::int32_t phase, float distance) {
  if (phase < 0)
    return kPinNoPhase;
  if (phase == 3)
    return kPinUndiscovered;
  if (!(distance >= 0.0f)) // NaN too
    return kPinNoDistance;
  return kPinShown;
}

std::int32_t RipperdocPhase(std::int32_t pinPhase, std::int32_t savedPhase, bool savedActive,
                            std::int32_t entryState) {
  if (savedPhase >= 0 && savedPhase <= 3)
    return savedPhase;
  if (savedPhase >= 0 && !savedActive)
    return 3;
  if (entryState == 1) // Inactive: the journal has not opened it
    return 3;
  return pinPhase;
}

std::int32_t FarRipperdoc(std::span<const std::int32_t> phases, std::span<const float> distances,
                          bool test) {
  if (test)
    return -1;
  std::int32_t best = -1;
  const auto n = std::min(phases.size(), distances.size());
  for (std::size_t i = 0; i < n; ++i) {
    if (RipperdocLeftOut(phases[i], distances[i]) != kPinShown)
      continue;
    if (best < 0 || distances[i] < distances[static_cast<std::size_t>(best)])
      best = static_cast<std::int32_t>(i);
  }
  return best;
}

std::int32_t FarUp(float endedAt, float now, float farAt) {
  if (endedAt >= 0.0f && now - endedAt >= kFarSettle)
    return 1;
  if (now - farAt < kFarMax)
    return 0;
  return 2;
}

bool Able(std::int32_t life, std::uint32_t you, bool seated, bool inside) {
  return life == kUp && you != 0 && !seated && !inside;
}

bool Revivable(std::int32_t life, bool body, bool hidden) {
  return life == kDown && body && !hidden;
}

bool GamePrompt(bool seated, std::uint32_t holding, bool prompts) {
  return !seated && holding == 0 && prompts;
}

bool Closer(float distance, float best, bool seated, bool facing, float speed) {
  const float reach = seated ? kSeatedReach : kReach;
  const bool fits = !seated || (facing && speed <= kStill);
  return distance <= reach && fits && (best < 0.0f || distance < best);
}

bool Faces(float dot) { return dot >= kFacing; }

bool PressStarts(std::uint32_t pressed, bool able, std::uint32_t holding, std::int32_t life) {
  return pressed != 0 && able && holding == 0 && life == kDown;
}

bool PromptAgain(std::uint32_t nearest, std::uint32_t target, float now, float promptAt) {
  return nearest != target || Every(now, promptAt, kPromptEvery);
}

float HoldLeft(std::uint32_t holding, std::uint32_t player, float now, float holdAt) {
  if (holding == 0 || holding != player)
    return -1.0f;
  return std::max(0.0f, kHold - (now - holdAt));
}

bool CarHolds(bool seated, float speed) { return seated && speed > kStill; }

Hold HoldOf(bool able, std::int32_t life, float distance, bool seated, bool testHold, float now,
            float holdAt, float health, float holdHealth, float partnerSpeed) {
  if (!able || distance < 0.0f || life != kDown)
    return Hold::Gone;
  if (distance > (seated ? kSeatedLetGo : kLetGo) && !(testHold && now - holdAt < kTestGrace))
    return Hold::Away;
  if (health < holdHealth - kHitBy)
    return Hold::Hit;
  if (CarHolds(seated, partnerSpeed))
    return Hold::Paused;
  return Progress(now, holdAt) >= 1.0f ? Hold::Done : Hold::Runs;
}

std::int32_t KeyOf(bool pressed, bool released, std::uint32_t holding, std::uint32_t target,
                   bool testHold) {
  if (pressed && holding == 0 && target != 0)
    return 1;
  if (released && holding != 0 && !testHold)
    return 2;
  return 0;
}

std::int32_t VitalsFlags(bool inCombat, std::int32_t life) {
  return inCombat && life == kUp ? kFights : 0;
}

bool SendVitals(bool sent, std::int32_t life, std::int32_t flags, std::int32_t sentLife,
                std::int32_t sentFlags) {
  return !(sent && flags == sentFlags && life == sentLife);
}

std::int32_t LifeNotice(std::int32_t was, std::int32_t life) {
  if (life == kDown)
    return 1;
  if (life == kOut && was != kOut)
    return 2;
  if (life == kUp && was != kUp)
    return 3;
  return 0;
}

std::int32_t Outline(std::int32_t life) { return life == kDown ? 4 : 1; }

std::uint64_t DownedPose(std::int32_t life, bool seated, const PoseSeen &pose, float downFor,
                         bool lying) {
  if ((life != kDown && life != kOut) || seated)
    return 0;
  if (!pose.stream)
    return kDownedWorkspot;
  // (Past the newest pose the stream holds it: a downed one goes on showing.)
  if (pose.heard && pose.hips <= (lying ? kLyingHips : kUprightHips))
    return 0;
  const bool missing = !pose.heard || pose.age > std::max(kPoseMissing, 3.f * pose.every);
  return lying || downFor >= (missing ? kPoseMissing : kFallFor) ? kDownedWorkspot : 0;
}
} // namespace tandem::revive
