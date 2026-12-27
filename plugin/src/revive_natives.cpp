// Down, revive, respawn's rules (tandem/revive.hpp; docs/architecture/revive.md):
// `TandemReviveRules` static functions, declared on the script side in
// scripts/tandem/ReviveNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). Pure: they only convert and
// call core, any thread may call them.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "engine/access.hpp"
#include "runtime.hpp"

#include "tandem/revive.hpp"

#include <RedLib.hpp>

#include <cstdint>
#include <vector>

namespace tandem::plugin {
struct TandemReviveRules : Red::IScriptable {
  // ---- clocks ----
  static bool SampleDue(float now, float last) {
    return revive::Every(now, last, revive::kSampleEvery);
  }
  static bool DropDue(float now, float last) {
    return revive::Every(now, last, revive::kDropEvery);
  }
  static bool SpeedDue(float now, float last) {
    return revive::Every(now, last, revive::kSpeedEvery);
  }
  static bool FootDue(float now, float last) {
    return revive::Every(now, last, revive::kFootEvery);
  }
  static bool MarkDue(float now, float last) {
    return revive::Every(now, last, revive::kMarkEvery);
  }
  static bool Due(float at, float now) { return revive::Due(at, now); }
  static float Started(float since, float now) { return revive::Started(since, now); }
  static float Dt(float now, float last) { return revive::Dt(now, last); }

  // ---- our V ----
  static bool AtFloor(float health, bool kept) { return revive::AtFloor(health, kept); }
  static bool Protect(std::int32_t others, std::int32_t life, bool release) {
    return revive::Protect(others, life, release);
  }
  static bool Held(std::int32_t life, bool release) { return revive::Held(life, release); }
  static bool KeepsWorld(std::int32_t life, bool dying) { return revive::KeepsWorld(life, dying); }
  static bool WasDown(std::int32_t life, bool release, bool dying, bool lost) {
    return revive::WasDown(life, release, dying, lost);
  }
  static bool SeatsWhenUp(bool car, std::int32_t life, bool release) {
    return revive::SeatsWhenUp(car, life, release);
  }
  static float Grace() { return revive::kGrace; }
  static float UpCheck() { return revive::kUpCheck; }
  static float SeatAfter() { return revive::kSeatAfter; }
  static float Unmount() { return revive::kUnmount; }
  static bool GraceOver(bool invulnerable, std::int32_t life, float graceUntil, float now) {
    return revive::GraceOver(invulnerable, life, graceUntil, now);
  }
  static float UpHealth(bool ours, bool protect) { return revive::UpHealth(ours, protect); }
  static std::uint32_t StacksOff(bool seen, std::uint32_t before, std::uint32_t now) {
    return revive::StacksOff(seen, before, now);
  }
  static std::int32_t PhoneViewBack(bool seen, std::int32_t before, std::int32_t now) {
    return revive::PhoneViewBack(seen, before, now);
  }
  static bool RecordsDeath(bool held) { return revive::RecordsDeath(held); }
  // What our V's death becomes (revive::Fall): 0 not ours, 1 the host dies,
  // 2 out alone, 3 out (test), 4 out (killed outright), 5 out (again), 6 down.
  static std::int32_t Fall(bool protect, std::int32_t life, std::int32_t upOthers, bool host,
                           bool testOut, bool forceKilled, float now, float revivedAt) {
    return static_cast<std::int32_t>(
        revive::FallOf(protect, life, upOthers, host, testOut, forceKilled, now, revivedAt));
  }
  static std::int32_t LifeAfter(std::int32_t fall) {
    return revive::LifeAfter(static_cast<revive::Fall>(fall));
  }
  static std::int32_t DownNotice(std::int32_t life, std::int32_t upOthers) {
    return revive::DownNotice(life, upOthers);
  }
  static bool ViewDue(bool said, float now, float downAt) {
    return revive::ViewDue(said, now, downAt);
  }
  static bool WaterDue(float placeAt, float now, float last) {
    return revive::WaterDue(placeAt, now, last);
  }
  static float AloneFor(bool lost) { return revive::AloneFor(lost); }
  static bool AloneDies(bool lost, float now, float since) {
    return revive::AloneDies(lost, now, since);
  }
  static bool GivesUp(std::int32_t life, bool reviving, float now, float since) {
    return revive::GivesUp(life, reviving, now, since);
  }
  static std::int32_t DownLeft(std::int32_t life, bool reviving, std::int32_t upOthers, float now,
                               float since) {
    return revive::DownLeft(life, reviving, upOthers, now, since);
  }
  static bool BackAfterLoss(bool back, std::int32_t hostLife, float hostW) {
    return revive::BackAfterLoss(back, hostLife, hostW);
  }
  static bool AfterLossWaits(bool fresh, float now, float upSince) {
    return revive::AfterLossWaits(fresh, now, upSince);
  }

  // ---- someone reviving our V ----
  static bool ShowsStart(std::uint32_t shown, std::uint32_t reviver) {
    return revive::ShowsStart(shown, reviver);
  }
  static float Progress(float now, float since) { return revive::Progress(now, since); }
  static bool CarHolds(bool seated, float speed) { return revive::CarHolds(seated, speed); }
  static float SeenDistance(float w, float distance) { return revive::SeenDistance(w, distance); }
  // A reviver's done (revive::Done): 0 refused, 1 waits, 2 revived.
  static std::int32_t DoneOf(float distance, float speed, bool seated) {
    return static_cast<std::int32_t>(revive::DoneOf(distance, speed, seated));
  }
  // A waiting done (revive::Waiting): 0 keep, 1 drop, 2 go.
  static std::int32_t WaitingOf(bool present, float now, float since, float speed) {
    return static_cast<std::int32_t>(revive::WaitingOf(present, now, since, speed));
  }
  static bool ReviverStale(float now, float since) { return revive::ReviverStale(now, since); }

  // ---- out: the respawn ----
  static bool Calm(std::int32_t flags) { return revive::Calm(flags); }
  static float CalmSince(bool calm, float since, float now) {
    return revive::CalmSince(calm, since, now);
  }
  static std::int32_t RespawnWhy(bool calm, float now, float calmSince, float downAt) {
    return revive::RespawnWhy(calm, now, calmSince, downAt);
  }
  static float DownAtWaiting(float downAt, float dt, float now) {
    return revive::DownAtWaiting(downAt, dt, now);
  }
  static std::int32_t NearestUp(Red::DynArray<std::int32_t> lives, Red::DynArray<float> distances) {
    const std::vector<std::int32_t> l(lives.begin(), lives.end());
    const std::vector<float> d(distances.begin(), distances.end());
    return revive::NearestUp(l, d);
  }
  static bool SeatFits(bool valid, bool driver) { return revive::SeatFits(valid, driver); }
  // Where beside the partner (revive::Spot): 0 none, 1 on foot, 2 beside its car.
  static std::int32_t SpotOf(bool foot, bool testNoSpot, bool car, float partnerSpeed,
                             bool sunken) {
    return static_cast<std::int32_t>(revive::SpotOf(foot, testNoSpot, car, partnerSpeed, sunken));
  }
  static bool Moving(bool car, bool sunken, bool testNoSpot, float partnerSpeed) {
    return revive::Moving(car, sunken, testNoSpot, partnerSpeed);
  }
  // No spot (revive::NoSpot): 0 wait, 1 near, 2 far.
  static std::int32_t NoSpotOf(bool moving, bool refused, float now, float since) {
    return static_cast<std::int32_t>(revive::NoSpotOf(moving, refused, now, since));
  }
  static std::int32_t NoSpotWhy(bool testNoSpot, bool sunken, bool moving, bool car) {
    return revive::NoSpotWhy(testNoSpot, sunken, moving, car);
  }
  static bool FootFit(bool seen, std::int32_t life, bool seated, std::int32_t transit,
                      std::int32_t placement, bool elsewhere, bool hidden) {
    return revive::FootFit(seen, life, seated, transit, placement, elsewhere, hidden);
  }
  static float Speed(float distance, float dt, bool known, bool knownBefore) {
    return revive::Speed(distance, dt, known, knownBefore);
  }
  static std::int32_t CarOut(bool wrecked, bool upsideDown, bool underWater, float speed) {
    return revive::CarOut(wrecked, upsideDown, underWater, speed);
  }
  static bool HeadUnder(float depth) { return revive::HeadUnder(depth); }
  static bool FloorDeep(float floor) { return revive::FloorDeep(floor); }
  static std::int32_t FarRipperdoc(Red::DynArray<std::int32_t> phases,
                                   Red::DynArray<float> distances, bool test) {
    const std::vector<std::int32_t> p(phases.begin(), phases.end());
    const std::vector<float> d(distances.begin(), distances.end());
    return revive::FarRipperdoc(p, d, test);
  }
  static std::int32_t RipperdocLeftOut(std::int32_t phase, float distance) {
    return revive::RipperdocLeftOut(phase, distance);
  }
  static std::int32_t RipperdocPhase(std::int32_t pinPhase, std::int32_t savedPhase,
                                     bool savedActive, std::int32_t entryState) {
    return revive::RipperdocPhase(pinPhase, savedPhase, savedActive, entryState);
  }
  static std::int32_t FarUp(float endedAt, float now, float farAt) {
    return revive::FarUp(endedAt, now, farAt);
  }

  // ---- reviving a partner ----
  static bool Able(std::int32_t life, std::uint32_t you, bool seated, bool inside) {
    return revive::Able(life, you, seated, inside);
  }
  static bool Revivable(std::int32_t life, bool body, bool hidden) {
    return revive::Revivable(life, body, hidden);
  }
  static bool GamePrompt(bool seated, std::uint32_t holding, bool prompts) {
    return revive::GamePrompt(seated, holding, prompts);
  }
  static bool Closer(float distance, float best, bool seated, bool facing, float speed) {
    return revive::Closer(distance, best, seated, facing, speed);
  }
  static bool Faces(float dot) { return revive::Faces(dot); }
  static bool PressStarts(std::uint32_t pressed, bool able, std::uint32_t holding,
                          std::int32_t life) {
    return revive::PressStarts(pressed, able, holding, life);
  }
  static bool PromptAgain(std::uint32_t nearest, std::uint32_t target, float now, float promptAt) {
    return revive::PromptAgain(nearest, target, now, promptAt);
  }
  static float HoldLeft(std::uint32_t holding, std::uint32_t player, float now, float holdAt) {
    return revive::HoldLeft(holding, player, now, holdAt);
  }
  // Our hold (revive::Hold): 0 gone, 1 away, 2 hit, 3 paused, 4 runs, 5 done.
  static std::int32_t HoldOf(bool able, std::int32_t life, float distance, bool seated,
                             bool testHold, float now, float holdAt, float health, float holdHealth,
                             float partnerSpeed) {
    return static_cast<std::int32_t>(revive::HoldOf(able, life, distance, seated, testHold, now,
                                                    holdAt, health, holdHealth, partnerSpeed));
  }
  static std::int32_t KeyOf(bool pressed, bool released, std::uint32_t holding,
                            std::uint32_t target, bool testHold) {
    return revive::KeyOf(pressed, released, holding, target, testHold);
  }

  // ---- what is sent, what is shown ----
  static std::int32_t VitalsFlags(bool inCombat, std::int32_t life) {
    return revive::VitalsFlags(inCombat, life);
  }
  static bool SendVitals(bool sent, std::int32_t life, std::int32_t flags, std::int32_t sentLife,
                         std::int32_t sentFlags) {
    return revive::SendVitals(sent, life, flags, sentLife, sentFlags);
  }
  static std::int32_t LifeNotice(std::int32_t was, std::int32_t life) {
    return revive::LifeNotice(was, life);
  }
  static std::int32_t Outline(std::int32_t life) { return revive::Outline(life); }
  // With the pose stream's state here and that player's newest pose
  // (core revive::DownedPose). Not pure, but any thread may call it.
  static std::uint64_t DownedPose(std::uint32_t player, std::int32_t life, bool seated,
                                  float downFor, bool lying) {
    auto pose = Runtime::Get().PoseSeenOf(player);
    pose.stream = engine::FeatureIsOn(engine::feature::kPoseStream);
    return revive::DownedPose(life, seated, pose, downFor, lying);
  }

  RTTI_IMPL_TYPEINFO(TandemReviveRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemReviveRules, "TandemReviveRules", {
  RTTI_METHOD(SampleDue);
  RTTI_METHOD(DropDue);
  RTTI_METHOD(SpeedDue);
  RTTI_METHOD(FootDue);
  RTTI_METHOD(MarkDue);
  RTTI_METHOD(Due);
  RTTI_METHOD(Started);
  RTTI_METHOD(Dt);
  RTTI_METHOD(AtFloor);
  RTTI_METHOD(Protect);
  RTTI_METHOD(Held);
  RTTI_METHOD(KeepsWorld);
  RTTI_METHOD(WasDown);
  RTTI_METHOD(SeatsWhenUp);
  RTTI_METHOD(Grace);
  RTTI_METHOD(UpCheck);
  RTTI_METHOD(SeatAfter);
  RTTI_METHOD(Unmount);
  RTTI_METHOD(GraceOver);
  RTTI_METHOD(UpHealth);
  RTTI_METHOD(StacksOff);
  RTTI_METHOD(PhoneViewBack);
  RTTI_METHOD(RecordsDeath);
  RTTI_METHOD(Fall);
  RTTI_METHOD(LifeAfter);
  RTTI_METHOD(DownNotice);
  RTTI_METHOD(ViewDue);
  RTTI_METHOD(WaterDue);
  RTTI_METHOD(AloneFor);
  RTTI_METHOD(AloneDies);
  RTTI_METHOD(GivesUp);
  RTTI_METHOD(DownLeft);
  RTTI_METHOD(BackAfterLoss);
  RTTI_METHOD(AfterLossWaits);
  RTTI_METHOD(ShowsStart);
  RTTI_METHOD(Progress);
  RTTI_METHOD(CarHolds);
  RTTI_METHOD(SeenDistance);
  RTTI_METHOD(DoneOf);
  RTTI_METHOD(WaitingOf);
  RTTI_METHOD(ReviverStale);
  RTTI_METHOD(Calm);
  RTTI_METHOD(CalmSince);
  RTTI_METHOD(RespawnWhy);
  RTTI_METHOD(DownAtWaiting);
  RTTI_METHOD(NearestUp);
  RTTI_METHOD(SeatFits);
  RTTI_METHOD(SpotOf);
  RTTI_METHOD(Moving);
  RTTI_METHOD(NoSpotOf);
  RTTI_METHOD(NoSpotWhy);
  RTTI_METHOD(FootFit);
  RTTI_METHOD(Speed);
  RTTI_METHOD(CarOut);
  RTTI_METHOD(HeadUnder);
  RTTI_METHOD(FloorDeep);
  RTTI_METHOD(FarRipperdoc);
  RTTI_METHOD(RipperdocLeftOut);
  RTTI_METHOD(RipperdocPhase);
  RTTI_METHOD(FarUp);
  RTTI_METHOD(Able);
  RTTI_METHOD(Revivable);
  RTTI_METHOD(GamePrompt);
  RTTI_METHOD(Closer);
  RTTI_METHOD(Faces);
  RTTI_METHOD(PressStarts);
  RTTI_METHOD(PromptAgain);
  RTTI_METHOD(HoldLeft);
  RTTI_METHOD(HoldOf);
  RTTI_METHOD(KeyOf);
  RTTI_METHOD(VitalsFlags);
  RTTI_METHOD(SendVitals);
  RTTI_METHOD(LifeNotice);
  RTTI_METHOD(Outline);
  RTTI_METHOD(DownedPose);
});
