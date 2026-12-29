#pragma once

// Presence: what a player perceives of their partner beyond the body's pose
// (docs/architecture/presence.md). The pose stream shows a remote V; this
// is what makes it heard and read: the sounds a puppet must make, the
// flinch of a puppet that is hit, and the party HUD's state.
//
// Most of it is derived on the receiving game from messages that exist
// already, so it costs nothing on the wire: footsteps, jumps and landings
// from PlayerState (position and movement flags), draws and holsters from
// Held, pain from Presence's health, going down from Vitals, time abilities
// from TimeEffect. Only what the receiver cannot know is sent: where a
// shot ended and what a melee swing landed on (Cue), health and the menu
// (Presence), the status effects that show on a V (StatusVisuals).

#include "tandem/movement.hpp"
#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <span>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::presence {
// ---- what a puppet must be heard doing ----

// How a V walks: it picks the footstep the game plays (its own locomotion
// audio has the same four).
enum class Gait : std::uint8_t { Sneak = 0, Walk = 1, Run = 2, Sprint = 3 };

enum class Kind : std::uint8_t {
  Step = 1,        // arg: Gait | 0x10 for the left foot | 0x20 on a ladder
  Jump = 2,        // arg: 1 a double or charged jump
  Land = 3,        // arg: 0 regular, 1 hard, 2 very hard
  Draw = 4,        // a weapon came into its right hand
  Holster = 5,     // its right hand is empty again
  Hurt = 6,        // arg: 0 light, 1 medium, 2 heavy (share of its health lost)
  Down = 7,        // it went down or out: its death cry
  Up = 8,          // it is back up
  AbilityOn = 9,   // arg: the proto::kTime* bits that began
  AbilityOff = 10, // arg: the bits that ended
  Climb = 11,      // it grabbed a ledge
  Vault = 12,      // it went over an obstacle
  Dash = 13,       // a dodge or dash; arg: 1 in the air
  SlideEnd = 14,   // a slide came to its end
  // Water (movement::Swim, the state machine's own word):
  WaterEnter = 15, // arg: kWater* (under at once; already in when first seen)
  WaterExit = 16,  // out of the water: onto the ground, or climbing out
  Dive = 17,       // from the surface under it
  Surface = 18,    // from under it back to the surface
  Stroke = 19,     // one swimming stroke; arg: kStroke*
};
inline constexpr std::uint8_t kStepLeft = 0x10, kStepLadder = 0x20, kStepGaitMask = 0x0F;
inline constexpr std::uint8_t kWaterUnder = 1; // WaterEnter: straight under the surface
inline constexpr std::uint8_t kWaterQuiet = 2; // WaterEnter: it swam before we saw it (no splash)
inline constexpr std::uint8_t kStrokeDiving = 1, kStrokeFast = 2;

struct Event {
  Kind kind{};
  std::uint8_t arg{};
  friend bool operator==(const Event &, const Event &) = default;
};

// Whether an event is heard from the body's motion between two frames
// (steps, jumps, landings, climbs, vaults, dashes, slides, water) rather
// than from a message its game sent (a draw, a holster, pain, going down
// or up, a time ability). The receiver plays one of motion only on a frame
// with time since the last (none after a stall, none on a second tick at
// one instant); a message's plays on any. A draw heard on such a tick was
// dropped, and the puppet's equip sound never played (presence-audio
// 2026-12-22 13:48 on instance c, its frame rate halved).
bool FromMotion(Kind kind);

// One remote V, watched through what its game already sends. The first
// value of each input is where it starts from: someone who joins hears
// nothing for a weapon that was drawn before they came.
class Observer {
public:
  // Distance between two foot plants (m), by gait, as the game's own
  // third-person locomotion clips stride.
  static constexpr float kStride[4] = {0.55f, 0.72f, 1.15f, 1.55f};
  static constexpr float kRung = 0.45f;     // a ladder: one hand or foot per rung
  static constexpr float kIdleSpeed = 0.3f; // m/s: below it nobody walks
  static constexpr float kRunSpeed = 2.6f;  // m/s: walk below, run above
  static constexpr float kSprintSpeed = 5.8f;
  static constexpr float kTeleport = 5.f;         // m in one sample: put, not walked
  static constexpr float kCarried = 14.f;         // m/s: faster than any V runs (a car, a train)
  static constexpr float kHurtGapSeconds = 0.35f; // at most one grunt per
  static constexpr float kHardFall = 9.f;         // m/s down: a hard landing
  static constexpr float kVeryHardFall = 14.f;
  // Swimming: seconds between two strokes while it moves (the state
  // machine's `timeBetween*Stroke` parameters are TweakDB's; these are
  // their script defaults), the speed above which it swims fast, and below
  // which it treads water (no stroke).
  static constexpr float kStrokeSeconds = 1.f;
  static constexpr float kFastStrokeSeconds = 0.6f;
  static constexpr float kSwimFastSpeed = 3.2f; // m/s
  static constexpr float kSwimIdleSpeed = 0.4f; // m/s

  // Once per frame: where the interpolated V is, how it moves
  // (PlayerState::flags), whether it crouches, the frame's length. `dt` 0:
  // the same instant again, ignored; below 0: put there (no session, a
  // stall, carried in a seat), nothing walked.
  void Move(const proto::Vec3 &position, std::uint16_t flags, bool crouched, float dt);
  // On change (or every frame: repeats say nothing).
  void Health(std::uint8_t code);
  void Held(std::uint64_t right);
  void Life(proto::Life life);
  void Abilities(std::uint8_t bits);

  std::vector<Event> Take();
  Gait CurrentGait() const { return m_gait; }
  movement::Swim Swimming() const { return m_swim; }

private:
  void Emit(Kind kind, std::uint8_t arg = 0) { m_events.push_back({kind, arg}); }

  std::vector<Event> m_events;
  // movement
  bool m_moved{};
  proto::Vec3 m_position;
  movement::Placement m_placement{movement::Placement::Ground};
  movement::Detailed m_detailed{};
  float m_walked{}; // metres since the last plant
  bool m_left{};    // the next foot
  float m_fall{};   // fastest fall of this flight, m/s
  float m_speed{};  // smoothed horizontal speed
  float m_sinceHurt{kHurtGapSeconds};
  Gait m_gait{Gait::Walk};
  // water
  movement::Swim m_swim{movement::Swim::None};
  float m_sinceStroke{}; // seconds swum since the last stroke
  float m_swimSpeed{};   // smoothed, all three axes
  // states
  std::optional<std::uint8_t> m_health;
  std::optional<std::uint64_t> m_right;
  std::optional<proto::Life> m_life;
  std::optional<std::uint8_t> m_abilities;
};

// ---- health on the wire ----

// A fraction 0..1 as Presence::health. 0 only for none at all, so a sliver
// of health never reads as dead.
std::uint8_t HealthCode(float fraction);
float HealthFraction(std::uint8_t code);

// When our V's Presence is worth sending: flags at once, a loss of health
// at once (the others' puppets grunt from it), a gain or a small change at
// most five times a second.
class Gate {
public:
  static constexpr std::uint64_t kGapUs = 200'000;
  static constexpr std::uint8_t kLossNow = 6; // codes: ≈2 % of the bar

  bool ShouldSend(std::uint8_t health, std::uint8_t flags, std::uint64_t nowUs);

private:
  bool m_sent{};
  std::uint8_t m_health{}, m_flags{};
  std::uint64_t m_atUs{};
};

// Our V behind a loading screen, for the others (kPresenceLoading): the net
// thread's, as our scripts stand still there. A screen shorter than kLoadingFor
// is not worth a word; what our game says meanwhile carries the bit, and the
// screen gone, what it said last goes again without it.
class LoadingMark {
public:
  static constexpr std::uint64_t kLoadingFor = 1'000'000;
  // One pass of the net thread: what our game said since the last one, and
  // whether its loading screen shows. What to send, if anything.
  std::optional<proto::Presence> Step(std::optional<proto::Presence> fromGame, bool loading,
                                      std::uint64_t nowUs);

private:
  std::optional<proto::Presence> m_last; // as our game said it
  std::uint64_t m_sinceUs{};             // 0: no loading screen
  bool m_said{};
};

// ---- the party HUD ----

// What the partner's entry says, one thing at a time (the most important).
enum class Status : std::uint8_t {
  Up = 0,
  Down = 1,      // revivable: with the revive timer when someone is at it
  Out = 2,       // waiting to respawn
  Elsewhere = 3, // cyberspace, a braindance, playing someone else
  Scene = 4,     // in a cinematic scene
  Menu = 5,      // in the pause menu or another full-screen menu
  Remote = 6,    // looking through a camera, at a turret, driving a car remotely
  Silent = 7,    // nothing comes from its game (Endpoint::SilentPlayers): it stands still
  Loading = 8,   // behind a loading screen (kPresenceLoading)
};
const char *NameOf(Status status);

// `tier` is StoryState::tier (GameplayTier 1..5: 3 and up are scenes that
// take the controls), `storyFlags` its flags; `remote`: its Activity is a
// remote view (proto::ActivityKind::Remote); `silent`: nothing comes from its
// game, said over all but down and out (what it last said may be over).
Status StatusOf(proto::Life life, proto::Place place, std::uint8_t tier, std::uint8_t storyFlags,
                bool paused, std::uint8_t presenceFlags, bool remote = false, bool silent = false);

// A partner's eyes on its puppet, lit as the game lights its own people's
// (presence.md "Eyes"; research presence.md §13.529): on a holocall gold (V's
// own body in a story's), scanning blue (a doorman's who looks V over), while
// a quickhack uploads red (a netrunner's). One at a time: a hack is sent from
// the scanner, and a call goes on behind both.
enum class Eyes : std::int8_t {
  Cut = -1, // none, and what is on goes at once: its V does not look at anything
  None = 0, // none, and what is on fades as the game's does
  Call = 1,
  Scan = 2,
  Hack = 3,
};
// `hidden`: its body is not drawn; `uploads`: a quickhack of its V's is on its
// way to an NPC (its game says so of any target: proto::kTimeHacking). Up or in a menu (a call goes
// on there) alone.
Eyes EyesOf(Status status, bool hidden, std::uint8_t presenceFlags, std::uint8_t timeAbilities,
            bool uploads);

// An enemy is noticing our V, for the others' party list (kPresenceNoticed):
// from the hostile part of its own stealth meter, 0..100. On from a quarter of
// it (a glance across a street is no news), off once it has all but emptied, so
// that a meter about the limit does not go in and out.
inline constexpr float kNoticedFrom = 25.f, kNoticedUntil = 5.f;
bool Noticed(bool was, float meter);

// The record players of V's bought homes (kPresenceRecord; activities.md,
// "V's homes"). Our V's plays: its scene's fact is on, and our V is in that
// home (a save made there keeps the fact).
inline constexpr float kRecordHome = 25.f; // metres from the record player
bool PlaysRecord(std::int32_t fact, const proto::Vec3 &at);
// Which music our game plays: a partner's, whose V is `metres` from ours
// (`theirs`: one near says its record plays), is started here; ours never is,
// the scene does. Ours begun, theirs is ours to stop with it: it stays silent
// until no partner's plays (`hushed`).
struct RecordMusic {
  bool theirs{}; // we started a partner's
  bool hushed{};
  friend bool operator==(const RecordMusic &, const RecordMusic &) = default;
};
inline constexpr float kRecordNear = 30.f, kRecordGone = 40.f;
bool RecordNear(bool was, bool plays, float metres);
RecordMusic RecordStep(RecordMusic was, bool ours, bool beside);

// Where the partner is from our camera: how far, and which way when the
// camera does not see them.
struct Bearing {
  float distance{}; // metres
  float angle{};    // radians, 0 ahead, positive to the right, ±π behind
  float pitch{};    // radians above the view direction
  bool inView{};    // inside the view cone
  // The arrow of an off-screen partner: 0 ahead (above or below the
  // frame), 1 right, 2 behind, 3 left.
  std::uint8_t side{};
  friend bool operator==(const Bearing &, const Bearing &) = default;
};

// `forward` is the camera's direction (any length), `halfFov` half its
// horizontal field of view in radians.
Bearing BearingOf(const proto::Vec3 &camera, const proto::Vec3 &forward, float halfFov,
                  const proto::Vec3 &target);

// Where a point of the world falls on the screen, for a widget drawn over
// it (the nameplate): x and y from the top left corner, 0..1. `right` is
// the camera's right (any length), `halfFov` half its field of view in
// radians, horizontal or `vertical`, `aspect` the frame's width / height.
struct ScreenPoint {
  float x{}, y{};
  bool visible{}; // in front of the camera and inside the frame
  friend bool operator==(const ScreenPoint &, const ScreenPoint &) = default;
};
ScreenPoint ProjectOf(const proto::Vec3 &camera, const proto::Vec3 &forward,
                      const proto::Vec3 &right, float halfFov, bool vertical, float aspect,
                      const proto::Vec3 &target);

// "12 m", "1.2 km": as the game's own markers write a distance.
std::uint32_t RoundedMetres(float distance);

// The nameplate over a puppet: fully shown up close, fading out, gone
// beyond (the marker takes over there).
inline constexpr float kNameplateFull = 12.f, kNameplateGone = 20.f;
float NameplateOpacity(float distance);

// tandem.ini `nameplates`: near (the above), always (at any distance in
// view, smaller and fainter the farther), off.
enum class Nameplates : std::uint8_t { Near = 0, Always = 1, Off = 2 };

// `always`: full size and strength to kNameplateFull, then down to the
// floor at kNameplateFar and beyond, never gone: a far plate stays a small,
// faint label, so a crowded street is not covered in names.
inline constexpr float kNameplateFar = 150.f, kNameplateFarScale = 0.55f,
                       kNameplateFarOpacity = 0.5f;
struct PlateLook {
  float opacity{}; // 0: not shown
  float scale{};   // of the plate's size up close
  friend bool operator==(const PlateLook &, const PlateLook &) = default;
};
PlateLook NameplateLookOf(float distance, Nameplates mode);

// The sign over a partner who stands there without playing: in a menu
// (the pause menu, the inventory, the map…), looking through a remote
// view, or silent (nothing comes from its game). It shows up close whatever tandem.ini `nameplates`
// says (a V that does not move when walked up to says why), fading as the near nameplate does: its
// opacity, 0 for every other status.
float StandingSignOpacity(Status status, float distance);

// A partner seated in a car shows neither nameplate nor sign while it sits in
// our V's own car or nearer than kNameplateGone: the marker on its car's roof
// and the party list name it already, as the game shows no plate over its own
// companions in a car. Beyond (nameplates `always`) its plate hangs on the car.
bool SeatedPlateHidden(bool seated, bool inOurCar, float distance);

// The world marker over a partner (its icon, name and distance) is not drawn
// while its nameplate shows, which has them all, nor over a V on foot in the
// frame nearer than kMarkerFace: up close it sat on the face.
inline constexpr float kMarkerFace = 5.f;
bool MarkerHidden(bool plate, bool seated, bool inFrame, float distance);

// Whether a world label writes its name before the distance: `text` (both),
// centred under its icon at `x` (0..1 across the frame, outside: not known),
// stays inside the frame. Never on a mark the game holds at an edge (`held`):
// it leaves room for a distance there, as under its own quest marks, and a
// name ran out of the picture ("tandem-peer 2…", markers-film, 2026-12-24).
// `aspect`: the frame's (the HUD's letters keep their share of its height).
// `named`: the label has its name now (a name at the limit does not flicker).
inline constexpr float kLabelLetter = 0.006f; // of a 16:9 frame's width, wide ones
inline constexpr float kLabelMargin = 0.01f, kLabelSlack = 0.01f;
bool LabelNamed(bool held, float x, std::string_view text, float aspect, bool named);

// Where the nameplate of a V on foot hangs: kPlateOverHead above its head,
// whatever its pose (lying, crouched, on a ledge); a head not read (or read
// out of any body's reach): kPlateOverFeet above its feet.
inline constexpr float kPlateOverHead = 0.3f, kPlateOverFeet = 2.f;
proto::Vec3 PlatePoint(const proto::Vec3 &feet, const proto::Vec3 &head, bool headKnown);

// ---- a puppet that is hit ----

// A flinch laid over the puppet's pose: the upper body is knocked the way
// the hit went and springs back. It never moves the body: the owner's game
// alone says where its V is. Angles in radians for the spine, to add to
// the streamed pose.
struct Lean {
  float pitch{}; // forward (+) or back (−)
  float roll{};  // to its right (+) or left (−)
  friend bool operator==(const Lean &, const Lean &) = default;
};

class Flinch {
public:
  static constexpr std::uint64_t kLengthUs = 450'000; // then it is over
  static constexpr float kMaxAngle = 0.35f;           // radians, for the heaviest hit
  static constexpr float kFrequency = 14.f;           // rad/s of the swing back

  // `strength` 0..1; `direction` the way the hit travelled and `forward`
  // the way the puppet faces, both in the world (no direction: from the
  // front).
  void Hit(float strength, const proto::Vec3 &direction, const proto::Vec3 &forward,
           std::uint64_t nowUs);
  Lean At(std::uint64_t nowUs) const;
  bool Active(std::uint64_t nowUs) const { return m_hit && nowUs - m_atUs < kLengthUs; }

private:
  bool m_hit{};
  std::uint64_t m_atUs{};
  float m_pitch{}, m_roll{};
};

// ---- status effects seen on a puppet (StatusVisuals) ----

// One set, said one way: sorted, without repeats or the null id, at most
// proto::kMaxStatusVisuals of them (the lowest ids kept), as Decode wants.
std::vector<std::uint64_t> StatusSet(std::vector<std::uint64_t> records);

// What a puppet starts and stops showing as its V's set goes from `before`
// to `after` (both sets as StatusSet makes them).
struct StatusChange {
  std::vector<std::uint64_t> started, ended;
  friend bool operator==(const StatusChange &, const StatusChange &) = default;
};
StatusChange StatusDiff(std::span<const std::uint64_t> before,
                        std::span<const std::uint64_t> after);

// ---- a V's noise, for the NPCs another game runs (proto::Noise) ----

// gamedataStimType: what a V's own state machine broadcasts as it moves
// (engine/stealth.md): a footstep at a run (every frame of it in vanilla),
// at a sprint (every 0.2 s, a slide's and a dodge's start too), a landing by
// how hard. A crouched V broadcasts none, nor one whose perks silence it:
// the sender relays what its game gave out, so vanilla's rules hold.
inline constexpr std::uint8_t kStimFootStepRegular = 25, kStimFootStepSprint = 26,
                              kStimLandingHard = 34, kStimLandingRegular = 35,
                              kStimLandingVeryHard = 36, kStimCount = 65;
bool IsFootstep(std::uint8_t stim);
bool IsLanding(std::uint8_t stim);
inline bool IsMovementNoise(std::uint8_t stim) { return IsFootstep(stim) || IsLanding(stim); }

// When a stimulus of our V is worth sending: footsteps (both kinds
// together) four times a second, since an NPC that hears one hears the
// next; any other kind at most ten times a second each (a burst of
// gunshots is one noise). An unknown kind is never sent.
class NoiseGate {
public:
  static constexpr std::uint64_t kFootstepGapUs = 250'000;
  static constexpr std::uint64_t kGapUs = 100'000;

  bool ShouldSend(std::uint8_t stim, std::uint64_t nowUs);
  void Reset() { *this = {}; }

private:
  // By kind; the two footsteps share kStimFootStepRegular's.
  std::array<std::uint64_t, kStimCount> m_atUs{};
  std::array<bool, kStimCount> m_sent{};
};
// ---- a material on a puppet's weapons ----

// A status effect's material on a puppet's weapons follows its hands: the
// weapons held were `oldRight` and `oldLeft` (entity hashes, 0 none), they
// are `right` and `left` now. What to do: kWeaponOff* on an old one no hand
// holds now, kWeaponOn* on a new one no hand held before (a weapon moved
// from one hand to the other keeps it).
inline constexpr std::uint32_t kWeaponOffRight = 1, kWeaponOffLeft = 2, kWeaponOnRight = 4,
                               kWeaponOnLeft = 8;
std::uint32_t WeaponMaterialMoves(std::uint64_t oldRight, std::uint64_t oldLeft,
                                  std::uint64_t right, std::uint64_t left);

// ---- a death in a seat ----

// A proxy that died seated and was told no death reaction: its owner's NPC
// plays the seat's own death (VehicleDeathTask), which launches no reaction
// action and keeps the body out of ragdoll, so nothing is sent. The proxy
// plays the same animation (AnimFeature_VehicleNPCDeathData), its type as
// VehicleDeathTask.GetVehicleDeathType picks it (final-2.51.reds 469584):
// thrown (a ragdoll) on a bike or in a slot that is not a passenger seat,
// the driver's fighting death in the driver's seat when it was in combat,
// slumped in any other seat.
inline constexpr std::int32_t kSeatDeathSlumped = 1, kSeatDeathDriverFighting = 2,
                              kSeatDeathThrown = 3;
std::int32_t SeatDeathType(bool bike, bool passengerSeat, bool driverSeat, bool fighting);

// An owner's dead body whose ragdoll never got a physics body, though made
// to ragdoll each second for 10 s (Corpses.reds Unreadable; regions.md,
// "Corpses"): the engine's request stays pending while the animation
// system makes no pose for it (research presence.md §13.203). It lies in
// its death animation's pose. When the last reaction it sent is that death
// animation (kReactionDeath: every copy plays the same one where its
// owner's body was, and no ragdoll came after), and it sits in no vehicle
// seat, its copies already lie as it does: the watch ends with a log line.
// Otherwise (no reaction told, a ragdoll since, a seat) the copies lie as
// their own falls left them: the `corpse pose` fallback (soak-host
// 2026-12-22: a crowd NPC shot dead, its death animation told, its forced
// ragdoll never made). `lastReaction`: -1 when none was sent.
bool UnreadLiesAsCopies(std::int32_t lastReaction, bool seated);

// A dialog line voiced on this game (npcs.md, "Voices"): one line may reach
// a body by several paths (the engine's own scene on it, scene replay's
// SceneLine, a listen-in's ListenLine, its owner's NpcVoice line); the
// first voices it, the others leave it. Game thread.
class HeardLines {
public:
  // How long a line stays heard (longer than a line runs).
  static constexpr std::uint64_t kWindowUs = 30'000'000;
  static constexpr std::size_t kMax = 256;
  // Whether `line` (a string id, never 0) was not heard in the last
  // kWindowUs; it is heard from now. 0 is never heard.
  bool First(std::uint64_t line, std::uint64_t nowUs);
  // Whether it was heard, without marking it.
  bool Heard(std::uint64_t line, std::uint64_t nowUs) const;

private:
  std::vector<std::pair<std::uint64_t, std::uint64_t>> m_heard; // line, when
};

// ---- a corpse's bodies (regions.md, "Corpses") ----

// One body of a ragdoll in world space: its position (m) and orientation's
// quaternion (i, j, k, r).
struct BodyPose {
  float x = 0.f, y = 0.f, z = 0.f;
  float i = 0.f, j = 0.f, k = 0.f, r = 1.f;
};

// Which of the owner's told bodies each body of our copy's ragdoll is, when
// the copy has fewer: a dismembered copy's ragdoll lacks its cut limb's
// bodies (pair-arms, 2026-12-21: 22 told, the copy's 20, every other
// corpse 22 on both). The bodies keep the rig's order, so the answer drops
// `owner.size() - copy.size()` (kMaxMissingBodies at most) of the owner's:
// the drop under which the most ordered pairs (a, b) of the copy hold b
// where the owner's same pair does, in a's own frame, within
// kBodyMatchM (a joint holds its child there in any pose; 0.4 to 2.5 cm
// apart over 16 ganger corpses, other pairs scattered). Taken only when
// that drop beats every other by a pair and holds at least one pair per
// body of the copy but two (a tree's joints, one fewer than its bodies):
// over 300 trials of real ganger corpses, 1 to 3 bodies dropped from
// another corpse's pose, the right drop taken 292 times, a wrong one never;
// shuffled, a copy's best held 10 pairs at most. Else none. Each entry
// is the owner's index of the copy's body; the same count: every body as
// it is.
inline constexpr std::size_t kMaxMissingBodies = 4;
inline constexpr float kBodyMatchM = 0.03f;
//
// Drops often tie (a forearm and its hand, or a forearm and the foot beside
// it in the rig's order: one pair of joints tells them apart, and one joint
// stretched past kBodyMatchM is enough: pair-arms npc 50, 2026-12-27). `cut`,
// the bodies its known cuts take (CutBodies), settles a tie it is one of; it
// never beats a better drop. Over 362 pairs of real corpses, a left arm or a
// right leg cut: right 361 times, 253 without it, wrong never.
std::optional<std::vector<std::size_t>> MatchBodies(std::span<const BodyPose> owner,
                                                    std::span<const BodyPose> copy,
                                                    std::span<const std::size_t> cut = {});

// The bodies of a whole human ragdoll (kHumanBodies) that cut limbs take, in
// order, when they are `missing` in all; `limbs`: bit 1 << a limb's index
// (proto::NpcWound::part: left arm 0, right arm 1, left leg 2, right leg 3,
// head 4, body 5). Read off the owners' corpses in the logs: an arm's forearm
// and hand, a leg's shin and foot; a coarse cut of the right leg took the foot
// alone (2026-12-26); a head's none (scenario corpse-limbs, 2026-12-27). Empty
// for another rig, another count, or the body, which no log has shown.
inline constexpr std::size_t kHumanBodies = 22;
std::vector<std::size_t> CutBodies(std::size_t bodies, std::uint32_t limbs, std::size_t missing);

// ---- a body its owner cannot read (Corpses.reds; regions.md §5) ----

// The engine ends a far body's ragdoll, or makes none: such a body lies on
// one game as nobody else's does. It is seen to when our V comes near it: laid
// as told, or read and told, or made to ragdoll for that; past kSettleReach the
// engine lets it go again.
enum class SettleStep : std::uint8_t {
  Wait = 0, // too far, too soon, or our V looks at it
  Try = 1,
  Fail = 2,   // near, kSettleTries times: it stays as it fell
  TryFar = 3, // tried, not counted: nobody can tell from there how it lies
};
inline constexpr float kSettleReach = 70.f;
inline constexpr float kSettleUnseen = 25.f;
inline constexpr float kSettleEvery = 1.f;
inline constexpr int kSettleTries = 10;
// How far off its place a body lies that our V sees put right: one that hangs
// in the air or lies in a wall is a worse sight than one that moves.
inline constexpr float kSettleOff = 1.f;
// How far off a body is, by its place's difference: metres, one up or down
// counting twice.
float OffBy(float dx, float dy, float dz);
// Whether a body may be moved now: not under our V's eyes, but past
// kSettleUnseen it is too small to be seen moving. `off`: OffBy (< 0: unknown).
bool MayMoveBody(float metres, bool inView, float off);
// `metres` from our V (< 0: no body); `since` the last try, seconds (< 0: none);
// `tries` those counted.
SettleStep SettleBody(float metres, bool inView, int tries, float since, float off);

// How the others say a body of ours lies that we cannot read (CorpseSeen's
// answers): the first within kSeenWaitUs of the first, the lowest player's when
// several say it, taken once; whoever answers later is not asked any more.
class SeenRests {
public:
  static constexpr std::uint64_t kSeenWaitUs = 1'000'000;
  static constexpr std::size_t kMax = 64;
  void Asked(proto::NpcId npc);
  void Heard(const proto::CorpseSeen &seen, std::uint64_t nowUs);
  std::optional<proto::CorpsePose> Take(proto::NpcId npc, std::uint64_t nowUs);
  void Clear() { m_asked.clear(); }

private:
  struct Asking {
    std::optional<proto::CorpseSeen> seen;
    std::uint64_t firstUs{};
  };
  std::map<proto::NpcId, Asking> m_asked;
};
} // namespace tandem::presence
