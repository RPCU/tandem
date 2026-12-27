#pragma once

// Down, revive, respawn's rules (docs/architecture/revive.md): when our V
// goes down or out, who may revive it and how a revive is held, done or
// waits, when an out V respawns and where, when a downed V dies, what is
// sent. The script (scripts/tandem/Revive.reds) reads the game into these
// values and acts on the answers, through `TandemReviveRules`
// (plugin/src/revive_natives.cpp, ReviveNatives.reds). Times are the
// script's seconds (Float, the session's clock), distances metres, speeds
// m/s, healths percents; floats are `float`, as the script's.

#include <cstdint>
#include <span>

namespace tandem::revive {
// A V's life (proto::Life).
inline constexpr std::int32_t kUp = 0;
inline constexpr std::int32_t kDown = 1;
inline constexpr std::int32_t kOut = 2;
// Vitals' flags: the V fights (only while up).
inline constexpr std::int32_t kFights = 1;
// A Revive's steps.
inline constexpr std::int32_t kStart = 0;
inline constexpr std::int32_t kCancel = 1;
inline constexpr std::int32_t kDone = 2;

// ---- clocks ----

// Every `every` seconds since `last`.
bool Every(float now, float last, float every);
inline constexpr float kSampleEvery = 0.5f; // our Vitals looked at
inline constexpr float kDropEvery = 1.0f;   // down: threats dropped, invulnerable again
inline constexpr float kWaterEvery = 0.5f;  // down: in a car, in deep water
inline constexpr float kSpeedEvery = 0.25f; // speeds from positions
inline constexpr float kFootEvery = 0.5f;   // partners' spots on foot
inline constexpr float kMarkEvery = 2.0f;   // downed puppets outlined again
inline constexpr float kPromptEvery = 0.25f;
// A timer set for `at` is due (0: none set).
bool Due(float at, float now);
// A timer started at `since` (< 0: not running): started now if not.
float Started(float since, float now);
// Seconds since the last tick (`last` 0: none yet).
float Dt(float now, float last);

// ---- our V ----

// The health floor of our Immortal god mode: the death state is entered
// there, as for Second Heart (DeathDecisions: 1.1 %).
inline constexpr float kFloor = 1.1f;
// `kept`: the game itself keeps V alive there, on purpose: a quest's
// Immortal god mode (a moment V cannot lose), or a fist fight, whose blows
// leave V its last point (hitFlag.CannotKillPlayer, StatPoolsManager
// .ApplyDamageSingle) for the quest to end the fight on. Vanilla's V stands
// there, and so does ours: our own Immortal override is refused by the
// engine (research §13.224), so a V at the floor is only ever one of those
// (or Second Heart's, which vanilla's own rule takes first), and going
// down there laid V in the death state under the quest's own ending.
bool AtFloor(float health, bool kept);
// Our V is kept from dying: another player is here, or it is down or out,
// or being stood up (a partner leaving then takes nothing from under it).
bool Protect(std::int32_t others, std::int32_t life, bool release);
// Down or out and not let go: the state machine holds its resurrection,
// leaving or a lost session kills it.
bool Held(std::int32_t life, bool release);
// Down or out and not dying for real: the death screen's fade held off.
bool KeepsWorld(std::int32_t life, bool dying);
// Something of being down, out or dying to clear when up.
bool WasDown(std::int32_t life, bool release, bool dying, bool lost);
// Respawned into a partner's car: seated once up.
bool SeatsWhenUp(bool car, std::int32_t life, bool release);
// Invulnerable a moment after getting up; the state machine looked at
// after; the seat taken after; out of a seat before being placed.
inline constexpr float kGrace = 3.0f;
inline constexpr float kUpCheck = 2.0f;
inline constexpr float kSeatAfter = 0.5f;
inline constexpr float kUnmount = 0.25f;
bool GraceOver(bool invulnerable, std::int32_t life, float graceUntil, float now);
// Health on getting up: 40 % from our revive or respawn, 20 % from Second
// Heart in a session (vanilla multiplayer's rule), -1 the game's own.
inline constexpr float kUpHealth = 40.0f;
inline constexpr float kSecondHeartHealth = 20.0f;
float UpHealth(bool ours, bool protect);
// What the game's death (PlayerPuppet.OnDeath) put on our V, taken off on
// getting up: the stacks of a restriction (BlockAllMenu, NoPhone) beyond
// those it held when it died (`seen`: our V's death was seen); the ones it
// held before stay.
std::uint32_t StacksOff(bool seen, std::uint32_t before, std::uint32_t now);
// The phone's visibility (UI_ComDevice.PhoneVisibility, worlduiEntryVisibility:
// 0 by tier, 1 forced shown, 2 forced hidden) to put back on getting up, -1
// to leave it: the death forced it hidden, and nothing since changed it.
inline constexpr std::int32_t kPhoneForceHide = 2;
std::int32_t PhoneViewBack(bool seen, std::int32_t before, std::int32_t now);
// The record of what V held before its death (`held`: one not yet given back
// on getting up): a death takes a new one, a second death before getting up
// (down again while down or being stood up) keeps the first. Getting up gives
// it back (StacksOff, PhoneViewBack), any resurrection drops what is left.
bool RecordsDeath(bool held);

// What our V's death becomes.
enum class Fall : std::uint8_t {
  None = 0,      // not ours to keep (nobody else, or already down)
  HostDies = 1,  // the host's V, nobody up or killed outright: it dies the game's way
  OutAlone = 2,  // a guest's V, nobody up: out, waiting for the host
  OutTest = 3,   // (test) "revive out"
  OutKilled = 4, // a guest's V killed outright (BaseStatusEffect.ForceKill)
  OutAgain = 5,  // down again within kCooldown of a revive
  Down = 6,      // revivable
};
inline constexpr float kCooldown = 300.0f;
Fall FallOf(bool protect, std::int32_t life, std::int32_t upOthers, bool host, bool testOut,
            bool forceKilled, float now, float revivedAt);
// The life a fall leaves (0 for None and HostDies: not ours).
std::int32_t LifeAfter(Fall fall);
// The notice on going down: 0 down (someone up), 1 down alone, 2 out
// (someone up), 3 all down.
std::int32_t DownNotice(std::int32_t life, std::int32_t upOthers);

// Down: what our V sees is logged this long in.
inline constexpr float kViewAfter = 1.0f;
bool ViewDue(bool said, float now, float downAt);
// Down: in a car, in deep water, looked at (not while being placed).
bool WaterDue(float placeAt, float now, float last);

// Nobody else in the session: our downed V dies after kAloneFor (a roster
// in flight), after kLostFor following a lost session: a line lost for a moment. (A host
// that reloads keeps its line; one whose game crashed is not told from it.)
inline constexpr float kAloneFor = 3.0f;
inline constexpr float kLostFor = 20.0f;
float AloneFor(bool lost);
bool AloneDies(bool lost, float now, float since);
// Down with nobody reviving it for kDownFor (since it went down or the last
// revive stopped): out, and up beside a partner by the respawn's rules. A
// partner who cannot reach it (a locked scene, an unreachable ledge, away
// from the keyboard) never leaves it on the ground for good.
inline constexpr float kDownFor = 120.0f;
bool GivesUp(std::int32_t life, bool reviving, float now, float since);
// ...and what our downed V is told of it: the whole seconds left before it
// gets up beside a partner by itself; -1: nothing to count (not down, being
// revived, a revive waiting for our car, or nobody up to get up beside).
std::int32_t DownLeft(std::int32_t life, bool reviving, std::int32_t upOthers, float now,
                      float since);
// After a lost session (guest): back in the host's session, the host's V up
// and seen (its position's W > 0).
bool BackAfterLoss(bool back, std::int32_t hostLife, float hostW);
// ...then up beside it once we know where it stands in its new world
// (`fresh`: seen on foot since the loss, or seated): its last spot on foot
// before is its old world's, where it died, not where it reloaded. At most
// kReloadSpotWait after it was first seen up (`upSince`), then that last
// spot all the same (its new one beyond our navmesh).
inline constexpr float kReloadSpotWait = 5.0f;
bool AfterLossWaits(bool fresh, float now, float upSince);

// ---- someone reviving our V ----

// A reviver's start shows on our bar when none shows, or it is the one.
bool ShowsStart(std::uint32_t shown, std::uint32_t reviver);
// The bar's progress of a hold begun at `since`.
inline constexpr float kHold = 10.0f;
float Progress(float now, float since);
// A position's distance, -1 when it is not known (W 0).
float SeenDistance(float w, float distance);

// A reviver's done.
enum class Done : std::uint8_t {
  Refused = 0, // not beside us (kDoneReach), or not seen
  Waits = 1,   // our car still moves: taken once it stops
  Revived = 2,
};
inline constexpr float kDoneReach = 4.0f;
// A car this slow has stopped (m/s).
inline constexpr float kStill = 1.0f;
Done DoneOf(float distance, float speed, bool seated);

// A done that waits for our car to stop.
enum class Waiting : std::uint8_t {
  Keep = 0,
  Drop = 1, // its reviver gone, or kWaitFor past
  Go = 2,   // our car stopped
};
inline constexpr float kWaitFor = 30.0f;
Waiting WaitingOf(bool present, float now, float since, float speed);
// A reviver whose hold, started at `since`, said neither its stop nor its
// done in kHold + kWaitFor (its game's scripts began anew under it: the
// host's save load runs no session end, research re.md §13.349): no longer
// one reviving us, else its bar stood full and our kDownFor never ran. A
// done it says later still stands us up.
inline constexpr float kReviverStale = kHold + kWaitFor;
bool ReviverStale(float now, float since);

// ---- out: the respawn ----

// The partner fights (its Vitals' flags).
bool Calm(std::int32_t flags);
// Since when the partner is calm (-1: it fights).
float CalmSince(bool calm, float since, float now);
// Up beside the partner: 0 not yet, 1 calm for kCalmFor, 2 out for kOutFor.
inline constexpr float kCalmFor = 3.0f;
inline constexpr float kOutFor = 30.0f;
std::int32_t RespawnWhy(bool calm, float now, float calmSince, float downAt);
// Down while we wait for a lost line (session.md): the time stands still,
// `dt` seconds gone since the last tick; back, at least kLeftAfterWait is left.
inline constexpr float kLeftAfterWait = 10.0f;
float DownAtWaiting(float downAt, float dt, float now);
// The nearest partner that is up and seen (distance < 0: not seen): its
// index, -1 none.
std::int32_t NearestUp(std::span<const std::int32_t> lives, std::span<const float> distances);
// A partner's free seat is ours unless it is the driver's.
bool SeatFits(bool valid, bool driver);

// Where beside the partner.
enum class Spot : std::uint8_t {
  None = 0,
  Foot = 1,      // its last spot on foot
  BesideCar = 2, // beside its car, (nearly) stopped and not under water
};
// A partner's car this slow has (nearly) stopped (m/s).
inline constexpr float kCarStopped = 2.0f;
Spot SpotOf(bool foot, bool testNoSpot, bool car, float partnerSpeed, bool sunken);
// Its car still moves (it may stop: kSpotWait for it).
bool Moving(bool car, bool sunken, bool testNoSpot, float partnerSpeed);
// No spot beside the partner.
enum class NoSpot : std::uint8_t {
  Wait = 0, // a moving car, or leaving refused: kSpotWait for a spot
  Near = 1, // leaving refused: up near where we lie
  Far = 2,  // a ripperdoc of our map, else a fast travel point
};
inline constexpr float kSpotWait = 10.0f;
NoSpot NoSpotOf(bool moving, bool refused, float now, float since);
// Why no spot, for the log: 0 a test, 1 its car under water, 2 its car
// still moving, 3 no ground beside its car, 4 never seen on foot.
std::int32_t NoSpotWhy(bool testNoSpot, bool sunken, bool moving, bool car);
// A partner's spot fit to get up at: seen, up, on foot on the ground (no
// seat, no ride, no swim, climb or air: placement 0), in our city.
bool FootFit(bool seen, std::int32_t life, bool seated, std::int32_t transit,
             std::int32_t placement, bool elsewhere, bool hidden);
// A speed from two positions `dt` apart, both known (0 otherwise, or over
// kSpeedGap).
inline constexpr float kSpeedGap = 2.0f;
float Speed(float distance, float dt, bool known, bool knownBefore);

// Down in a seat: put out beside the car once it is below kCarStopped, when
// it is 1 wrecked, 2 upside down, 3 under water (0: stay).
std::int32_t CarOut(bool wrecked, bool upsideDown, bool underWater, float speed);
// Deep water: the head under, or a floor this far under the surface.
inline constexpr float kHeadUnder = 1.7f;
inline constexpr float kDeepFloor = 1.8f;
bool HeadUnder(float depth);
bool FloorDeep(float floor);
// The far respawn's ripperdoc (story-coop.md, inventory 9): of the map's
// ripperdoc pins (`ServicePointRipperdocVariant`), each pin's phase
// (gamedataMappinPhase: 0 completed, 1 default, 2 discovered, 3 undiscovered,
// 4 Count, 5 Invalid; -1 unknown) and distance from our V, the nearest our
// map shows (RipperdocLeftOut: any phase but undiscovered; the map gates
// only quest pins by IsActive): its index; -1 none, or a test (the
// nearest fast travel point then). No story fact: what our story has not
// opened, our map does not show.
std::int32_t FarRipperdoc(std::span<const std::int32_t> phases, std::span<const float> distances,
                          bool test);
// Why one ripperdoc pin is left out of FarRipperdoc: 0 not (shown), 1
// undiscovered (3), 2 no phase read (< 0), 3 no distance (negative or not
// a number). A phase past undiscovered (4 Count, 5 Invalid: a pin no phase
// applies to) is shown: the world map hides no service point by its phase
// (BaseWorldMapMappinController.UpdateVisibility, 2.51; revive-water
// 2026-12-21: 13 pins, none undiscovered, none taken by 0..2).
inline constexpr std::int32_t kPinShown = 0, kPinUndiscovered = 1, kPinNoPhase = 2,
                              kPinNoDistance = 3;
std::int32_t RipperdocLeftOut(std::int32_t phase, float distance);
// A ripperdoc pin's phase as our map keeps it: its point-of-interest saved
// state's (MappinSystem.GetPointOfInterestMappinSavedState by the pin's
// journal hash; savedPhase -1: not a point-of-interest pin or none saved)
// when that is a phase (0..3), undiscovered (3) when saved inactive or
// when its journal entry is Inactive (entryState: gameJournalEntryState,
// 0 Undefined, 1 Inactive, 2 Active, 3 Succeeded, 4 Failed; -1 not read),
// else the pin's own (IMappin.GetPhase). On 2.51 every ripperdoc pin has
// no saved state (-1) and its own phase is 5 Invalid (revive-water
// 2026-12-21; one pin's entry state 2).
std::int32_t RipperdocPhase(std::int32_t pinPhase, std::int32_t savedPhase, bool savedActive,
                            std::int32_t entryState);
// The far respawn's loading screen: 0 wait, 1 ended kFarSettle ago, 2 none
// seen in kFarMax.
inline constexpr float kFarSettle = 1.5f;
inline constexpr float kFarMax = 30.0f;
std::int32_t FarUp(float endedAt, float now, float farAt);

// ---- reviving a partner ----

// Our V may revive: up, in a session, on foot, in our world.
bool Able(std::int32_t life, std::uint32_t you, bool seated, bool inside);
// A partner to revive: down, its puppet here and not hidden.
bool Revivable(std::int32_t life, bool body, bool hidden);
// The game's own prompt on its body: lying in the open, no hold running.
bool GamePrompt(bool seated, std::uint32_t holding, bool prompts);
// Our drawn prompt's reach: on foot, seated (facing it, its car stopped).
inline constexpr float kReach = 2.0f;
inline constexpr float kSeatedReach = 2.5f;
// Within reach and nearer than `best` (< 0: none yet).
bool Closer(float distance, float best, bool seated, bool facing, float speed);
// Our camera faces a seated body (the flat dot product).
inline constexpr float kFacing = 0.5f;
bool Faces(float dot);
// A press on the game's prompt starts a hold.
bool PressStarts(std::uint32_t pressed, bool able, std::uint32_t holding, std::int32_t life);
// The drawn prompt shown again (another target, or kPromptEvery).
bool PromptAgain(std::uint32_t nearest, std::uint32_t target, float now, float promptAt);
// Seconds left of our hold on `player` (-1: not ours).
float HoldLeft(std::uint32_t holding, std::uint32_t player, float now, float holdAt);

// Our hold, each tick.
enum class Hold : std::uint8_t {
  Gone = 0,   // they are no longer down, or we cannot
  Away = 1,   // moved away
  Hit = 2,    // our V was hit
  Paused = 3, // their car moves: the hold waits, its progress kept
  Runs = 4,
  Done = 5, // kHold held: the revive is sent
};
inline constexpr float kLetGo = 2.5f;
inline constexpr float kSeatedLetGo = 3.0f;
// (test) "revive hold": the teleport beside the body settles.
inline constexpr float kTestGrace = 2.0f;
// Health lost that is a hit (percents).
inline constexpr float kHitBy = 0.5f;
// A seated downed V's revive waits while its car moves (Paused): the
// reviver's hold keeps its progress, and the downed V's bar follows it,
// from its own seat and speed (no word on the wire: both games read the
// same rule, the reviver from the downed V's seen speed).
bool CarHolds(bool seated, float speed);
// `distance` < 0: no puppet.
Hold HoldOf(bool able, std::int32_t life, float distance, bool seated, bool testHold, float now,
            float holdAt, float health, float holdHealth, float partnerSpeed);

// The interaction key (Choice1): 0 nothing, 1 a hold starts on `target`, 2
// our hold is let go.
std::int32_t KeyOf(bool pressed, bool released, std::uint32_t holding, std::uint32_t target,
                   bool testHold);

// ---- what is sent, what is shown of the others ----

std::int32_t VitalsFlags(bool inCombat, std::int32_t life);
// Our Vitals change (or were never sent).
bool SendVitals(bool sent, std::int32_t life, std::int32_t flags, std::int32_t sentLife,
                std::int32_t sentFlags);
// A partner's life changed: 0 no notice, 1 down, 2 out, 3 up.
std::int32_t LifeNotice(std::int32_t was, std::int32_t life);
// The newest pose heard of a partner, for its downed puppet.
struct PoseSeen {
  bool stream{}; // the pose stream is on here
  bool heard{};  // a pose of theirs came
  float age{};   // how long ago the newest, seconds
  float every{}; // how far apart they come, seconds (a far partner's: less often)
  float hips{};  // the newest one's hips, 1 standing (pose::PoseTrack::NewestHips)
};
// A downed (4) or out (1) puppet's outline.
std::int32_t Outline(std::int32_t life);
// A downed or out partner's puppet on foot, when no pose shows its owner's
// death state here: the workspot it lies in instead (0: none; its poses, or
// its seat's death animation, show it), so that nobody runs past a V in need
// that stands. The stream off: at once. No pose for `kPoseMissing` (or three
// of their intervals): after that long down. Poses that come but stay upright:
// after `kFallFor`, for a V's fall comes in them. A pose with its hips at or under
// `kLyingHips` is a downed one, fresh or held: theirs again. `lying`: it lies
// in ours already, and upright poses do not raise it while they are down; out
// of ours, theirs is upright only over `kUprightHips`, so that hips about the
// limit do not go in and out of ours.
// Measured in the golden traces (our own V's poses while down, 2026-12-24):
// hips 0.13 once it lies, 0.17 at most (in a car), under 0.25 at 0.9 s of a
// fall, 1.4 s at the latest; one session's stayed at 0.83 for the 12.8 s it
// was down. A crouch is 0.54 to 0.57 there (40 poses), and about 0.37 when low
// (0.35 m, docs/research/pose-streaming.md): one that sticks is no lying V.
// `base\workspots\common\ground\
// generic__lie_ground_lean_right__knockdown__01.workspot` (generic male and
// female average sets), its path hashed as the game hashes it. Not its
// sibling `..._lean_back__knockdown__01`: that one puts WorkspotStatus.Death on
// who enters it, and the puppet lost its clothes, head and arms for good
// (research 13.492).
inline constexpr float kPoseMissing = 0.5f;
inline constexpr float kFallFor = 2.f;
inline constexpr float kLyingHips = 0.25f;
inline constexpr float kUprightHips = 0.32f;
inline constexpr std::uint64_t kDownedWorkspot = 0x9621e024c14d2dddull;
std::uint64_t DownedPose(std::int32_t life, bool seated, const PoseSeen &pose, float downFor,
                         bool lying);
} // namespace tandem::revive
