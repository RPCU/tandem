#pragma once

// What a remote player's puppet is due each tick (System.reds DrivePuppets;
// docs/architecture/players.md, vehicles.md): its look, what it holds, its
// seat and its car's copy, its pose, its movement controller, its arrival.
// The script reads the session and the puppet into these values and does
// what they answer, through `TandemPuppetRules` (plugin/src/wheels_natives.cpp,
// WheelsNatives.reds). Times are the script's seconds, as floats.

#include "tandem/protocol.hpp"

#include <cstdint>
#include <functional>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::puppets {
// Its look: dressed first; dressed again when its player's look changed;
// else, hidden for want of a body, a stand-in looked for again when due.
enum class Look : std::uint8_t { Keep = 0, Dress = 1, Redress = 2, Retry = 3 };
Look LookStep(bool dressed, bool lookChanged, bool bodyOn, float lookRetryAt, float now);
// What a body shows of its player's shape: a chosen breast size on a bare
// chest alone, as the game's own V (a garment is cut for the default one: a
// big one came through a shirt and a jacket, seen 2026-12-24).
std::vector<proto::ShapePart> ShownShape(std::vector<proto::ShapePart> shape, bool chestCovered);
// The shape of a body (its face's regions, breast size, long nails) as asked
// of the engine's morph target manager, a region each: the target it is to
// have. Region by region, what differs from what it wears: a new target
// takes the old one's place; one gone from the look goes back to the
// default (`target` 0). The manager keeps what it was given for parts that
// come later, so nothing is asked twice of one body.
std::vector<proto::ShapePart> ShapeSteps(const std::vector<proto::ShapePart> &worn,
                                         const std::vector<proto::ShapePart> &wanted);
// A new body whose look was just put on, hidden while its clothes come:
// shown once they are on; at once when it must be seen (seated, down); at the
// latest `kDressMost` seconds of a world that runs after its look, one built
// again in place of another (`again`: its player was in sight a moment ago)
// after `kRedressMost`, as it is then (Late: a lesser path, said).
enum class Dressed : std::uint8_t { Wait = 0, Show = 1, Late = 2 };
inline constexpr float kDressMost = 3.0f;
inline constexpr float kRedressMost = 1.5f; // (they came just over 1 s, 2026-12-24)
Dressed DressStep(bool clothesOn, float waited, bool again, bool needed);
// A look asked of a body, by the hash of its keys (engine/look.cpp). The
// engine's appearance change adds the keys it is given and removes only the
// ones named to it as old, which we never name: a body that wears one look
// and is asked for another (its player's hair after a mirror, an arm after
// a ripperdoc, their own look after a stand-in) would wear both. So the
// same look again is kept (scheduling one a body wears again and again
// crashed NCO's observers), another is not scheduled: the body is built
// again and the new one dressed.
enum class Relook : std::uint8_t { Schedule = 0, Keep = 1, Rebuild = 2 };
Relook RelookStep(bool wears, std::uint64_t worn, std::uint64_t wanted);
// Another look whose arms alone differ (a glamdoc's style, another arm
// cyberware): those can be taken off and the new ones put on in one change, as
// a drawn arm's are, and the body stays: a new one is not there for a second
// and a half (2026-12-27). The arms come after the torso in a look (engine/
// look.cpp CollectKeys). None: something else differs, the torso is in none
// of them, or there is nothing to put in the place of what goes.
struct ArmsSwap {
  std::vector<proto::AppearanceKey> off, on;
};
std::optional<ArmsSwap> ArmsAlone(const std::vector<proto::AppearanceKey> &worn,
                                  const std::vector<proto::AppearanceKey> &wanted);
// The two are one look, in any order, an eye, lash or brow named by the game or
// by ArchiveXL (its copies of them; a V's look is read under either).
bool SameLook(const std::vector<proto::AppearanceKey> &worn,
              const std::vector<proto::AppearanceKey> &wanted);
// What the natives answer when it could be so, but a drawn arm is on the
// body: that one is put away first, and the look asked again.
inline constexpr std::int32_t kLookArmsOut = -4;
// What the natives answer the script for Relook::Rebuild (a count of keys
// otherwise, -1 a failure).
inline constexpr std::int32_t kLookWearsAnother = -2;
// A look's piece names a resource by its path. The engine looks an appearance
// up in it whatever it is, and dies in one that is none (research
// appearance.md §13.528), so each is loaded and its class read first: left off
// when it is another class, or still loads after kPieceLoads s. One that does
// not load is no danger and no news here: the engine skips it itself, and a
// piece of a mod we lack is the resolver's (mods.hpp). The native's answer meanwhile, for the
// script to ask again on the next tick: kLookLoading.
inline constexpr std::int32_t kLookLoading = -3;
inline constexpr float kPieceLoads = 20.f;
enum class Piece : std::uint8_t { Wait = 0, Wear = 1, LeaveOff = 2 };
Piece PieceStep(bool loaded, bool failed, bool isAppearance, float waited);
// A stand-in fits one of our own puppet bodies (Character.TandemPuppet*),
// not the test's (Character.TandemPuppetTest).
bool StandsIn(std::string_view record);
// What it holds, once dressed: armed again when its player's changed, else
// checked when due; neither while a hand is busy (a grenade's copy waits in
// its left hand to be thrown: asked then, the hands took it out and the copy
// never flew).
enum class Arm : std::uint8_t { Keep = 0, Rearm = 1, Check = 2 };
Arm ArmStep(bool dressed, bool heldChanged, float armCheckAt, float now, bool handBusy);
// Its arms (players.md, "Arm cyberware"). Holstered: the arms group of its
// player's look is the one of the arm cyberware it wears, the appearance
// name of that cyberware's holstered item (Items.MantisBlades' is
// "holstered_mantis"), as the game's own third-person V shows it; any other
// name (none worn, a mod's) is the plain arms, "holstered_default".
std::string_view ArmsGroup(std::string_view holstered);
// Drawn: the cyberware's weapon item in its hand brings arms and hands of its
// own, so the body's own arms (its look's components named "a0_…",
// "right_arm", "left_arm" and the nails) are hidden while it is there, as photo mode takes V's
// holstered arms off once the cyberware's arms show (PhotoModePlayerEntityComponent
// ReevaluateArmsVisibility). Hidden when `hide` (an arm cyberware drawn and
// in its hand) and not yet, and looked at again when due (each second,
// TandemArms.Drive) while hidden (parts its look puts on later, a body built again); shown again
// once `hide` is over.
bool ArmsPart(std::string_view component);
enum class Arms : std::uint8_t { Keep = 0, Hide = 1, Show = 2 };
Arms ArmsStep(bool hide, bool hidden, float armsCheckAt, float now);
// A drawn arm of a style: its plates are held back, off, until they are in
// their player's own colours, and none is ever left off. `settled`: none waits
// for its picture and none was changed at this look; `seen`: every hand of it
// is on the body; `since`: seconds since it was drawn. Go: those held are shown,
// and looked at again (more may come); Done: shown for good.
inline constexpr float kPlatesHeldS = 3.0f;
enum class Plates : std::uint8_t { Hold = 0, Go = 1, Done = 2 };
Plates PlatesStep(bool settled, bool seen, float since);
// The item in its hand has no mesh of its own: the engine's arms controller
// puts the drawn arms on the body from our own V's customization, in our
// skin and style, and has none for a body of the other sex (research
// appearance.md §13.517). It is silenced on a puppet (engine::QuietArms) and
// we ask the engine for its player's ourselves (DrawnArmsToWear).
enum class DrawnArms : std::uint8_t {
  None = 0,
  Mantis = 1,
  Strong = 2,
  Nanowire = 3,
  Launcher = 4
};
// Which one a look's arms group is (ArmsGroup), and the group of the V's
// customization its drawn arms are ("unholstered_mantis"; none: "").
DrawnArms DrawnArmsOf(std::string_view armsGroup);
std::string_view DrawnGroup(DrawnArms arms);
// The group of what strikes, by the cyberware's damage: its blades, its cable,
// its knuckles, its round ("elemental_mantis_thermal"). `element` "base",
// "chemical", "electric" or "thermal"; any other is the base.
std::string ElementGroup(DrawnArms arms, std::string_view element);
// What the drawn arms are made of: what its player's game said of them
// (Appearance::drawn), when it said it of these arms and our game `has` every
// file of it; else the plain style (DrawnArmsKeys), else what we have. Never
// one the look wears already (its nails: taken off with the arms, they would
// be gone from the body).
std::vector<proto::AppearanceKey>
DrawnArmsToWear(const proto::Appearance &appearance, bool male, DrawnArms arms,
                const std::function<bool(std::uint64_t resource)> &has);
// The plain style, in the skin and nails of the look its player sent. Empty:
// the look names no skin the game has them in.
std::vector<proto::AppearanceKey> DrawnArmsKeys(const std::vector<proto::AppearanceKey> &look,
                                                bool male, DrawnArms arms);
// The two colours of a glamdoc's style (0xRRGGBB, linear; -1: no style) as
// Appearance.armColours has them.
std::uint64_t ArmColoursOf(int first, int second);
// Whose colours the scene's one pair is (research appearance.md §13.462): the
// renderer has no other, and only the plates of a style read it. Our own V's
// while it has a style; else the first partner there who has one, for as long
// as they are there with it; else our own V's again. Nothing is asked of the
// engine while no partner's are on and none are wanted: alone, or with no
// styled arms about, the game's own are never touched.
class SceneArmColours {
public:
  struct Partner {
    proto::PlayerId player{};
    std::uint64_t colours{}; // Appearance.armColours
  };
  enum class Step : std::uint8_t { Keep = 0, Theirs = 1, Ours = 2 };
  // `ours`: our V has a style; `gameSet`: the game handed its own over since
  // the last step (ours are on again); `there`: the partners with a body here,
  // in the order they came.
  Step Next(bool ours, bool gameSet, std::span<const Partner> there);
  // What is on of a partner's (0: our own V's are), and whose.
  std::uint64_t On() const { return m_on; }
  proto::PlayerId Whose() const { return m_whose; }

private:
  std::uint64_t m_on{};
  proto::PlayerId m_whose{};
};
// Its seat: changed (once dressed), then tried until it sits, checked while
// seated when due.
// A woman's look has both pairs of her feet, those of a foot in a shoe
// (raised) and a bare one's (flat): the game shows one, by whether shoes are
// on (its feet controller, research appearance.md §13.519). The look without
// either, and the pair to wear. A look with one pair or none (a man's, a mod's
// body) is left as it is.
struct FeetSplit {
  std::vector<proto::AppearanceKey> look;
  std::vector<proto::AppearanceKey> feet;
};
FeetSplit SplitFeet(const std::vector<proto::AppearanceKey> &look, bool shod);

bool Reseats(bool dressed, bool seatChanged);
// Its seat given up to someone of the world it sits in (claimed: an NPC
// reserved it or is mounted there too, the host's scene seating its
// companion): once per seat said, never the driver's.
bool YieldsSeat(bool yielded, bool driverSeat, bool claimed);
enum class Seat : std::uint8_t { Keep = 0, Try = 1, Check = 2 };
Seat SeatStep(bool wantsSeat, float seatRetryAt, bool seated, float seatCheckAt, float now);
// Its car's copy follows its player's word, unless it is the car our V is at
// the wheel of.
bool FollowsCar(bool car, bool ourWheel);
// Posed once dressed (not in the mirror experiment, where nothing of ours
// drives the body).
bool Posed(bool dressed, bool mirror);
// Its movement controller: put back once on foot again after `reattachAt`
// (a seat detached it); attached when the engine offers one, but not while
// the engine's entry or exit of a seat plays on the body (`seatMoving`:
// ReattachDue puts it back after the exit; attached 1.9 s into the exit,
// it took the body from the vehicle's workspot, seat-moves 2026-12-21).
bool ReattachDue(bool controlled, float reattachAt, float now);
bool ControllerDue(bool mirror, bool controlled, bool wants, bool seatMoving);
// Its body kept by our controller against the game's own (the plugin's
// AttachController hook refuses one of no priority; a seat, a ride or a
// hold lets it in at once): its player's stream places it, and an NPC's hit
// on it took the slot from ours on the host, which never came back, so the
// knife fighter pushed the copy 7 m off the guest's V and swung at it there
// (pair-blade-deflect 2026-12-06, research §13.219). Not in the mirror
// experiment, not before ours is on it, nor while mounted, in a workspot or
// busy in an activity (what places it then).
bool KeepsBody(bool mirror, bool controlled, bool mounted, bool inWorkspot, bool busy);
// Faded in once its arrival's jump is done.
bool ArrivalDue(float arrivalAt, float now);

// A V that goes to another (a join, an arrival, brought along, a respawn) is
// seen to vanish and to appear with Johnny Silverhand's glitch
// (docs/architecture/travel.md, "The glitch"; the user, 2027-01-02).
//
// Its player was put there, and did not run or fall there: its own word jumped
// `metres` within `seconds`. A body put right by us has no such word.
inline constexpr float kPutMetres = 8.f; // the controller's own teleport (Placer::kFarGap)
inline constexpr float kPutSpeed = 60.f; // m/s: faster than a V runs, dashes or falls
bool PutThere(float metres, float seconds);

// What a body's jump of `metres` here looks like.
enum class Jump : std::uint8_t {
  Plain,  // put there, nothing said
  Hidden, // out of sight for the jump, then faded in
  Glitch, // the same, with the glitch at both places
};
struct JumpAsk {
  bool put{}; // its player's own jump (PutThere)
  float metres{};
  bool watches{}; // we look through another's eyes: its picture is the game's
  int tier{};     // our own scene tier: a cinematic is no place for it
  bool hidden{};  // unseen here for a reason of its own (another world, no seat)
  bool unseen{};  // a guest nobody sees (GuestUnseen)
};
inline constexpr float kArrivalMetres = 25.f;
Jump JumpOf(const JumpAsk &ask);

// A guest not there for anybody (story::Company): beside the host, `metres`
// from it, in its quest, at peace.
bool GuestUnseen(bool quest, bool fights, int tier, float metres);

// Our own screen's glitch, as our V goes and comes: not over another's eyes, a
// cinematic, or the moment an arrival lands in.
bool GlitchOnScreen(bool watches, int tier, bool moment);
// Who holds a puppet's body: the seat its player's word gives it, or its own
// feet. The engine mounts and unmounts it a few frames after it is asked, an
// unmount asked before its mount landed does nothing, and a mount asked while
// it still sat may land after it was taken out (seat-exit-in-wait,
// 2026-12-24: on foot by our word, in the car by the engine's, our controller
// driving a mounted body 16 km off). So one request at a time, and each tick
// what the engine shows is set right against the word.
// `want`: what its player's word says of it now: on its feet; in the seat it
// was given; out of it for a moment, to be seated again; the engine's own way
// in or out of a seat playing (left to end). `seen`: where the engine has it:
// in no vehicle, in its seat's, in another. `flight`: our last request, not
// seen done; `since`: seconds since it was asked, or since `flight` was
// answered. `tries`: how many requests were lost, or mounts came that nobody
// asked for, since it last stayed right, given back each time; `rebuilt`: its body was built again
// for that already.
enum class SeatWant : std::uint8_t { Foot = 0, Seat = 1, Again = 2, Moving = 3 };
enum class SeatSeen : std::uint8_t { Out = 0, In = 1, Elsewhere = 2 };
enum class SeatFlight : std::uint8_t { None = 0, In = 1, Out = 2 };
// Dismount: take it out of the vehicle it is in. Reseat: its mount never came,
// its seat is asked for anew. Rebuild: neither helped, a new body for it (a
// fallback, said).
enum class SeatAct : std::uint8_t { None = 0, Dismount = 1, Reseat = 2, Rebuild = 3 };
inline constexpr float kSeatRequest = 1.f; // seconds a request may take: then lost
inline constexpr std::int32_t kSeatTries = 5;
// What a mount nobody asked for counts on foot: the second before it stood a
// quiet second is one too many. Taken out again and again, the body was back
// every 0.27 s for as long as its player stayed (seat-exit-in-wait on
// round-2, 2026-12-24).
inline constexpr std::int32_t kSeatBack = 3;
// Its new body stuck too: still asked for, this far apart.
inline constexpr float kSeatStuck = 5.f;
struct SeatSettle {
  SeatFlight flight{};
  SeatAct act{};
  std::int32_t tries{};
  bool steady{}; // where its player's word has it, for kSeatRequest
  friend bool operator==(const SeatSettle &, const SeatSettle &) = default;
};
SeatSettle SettleSeat(SeatWant want, SeatSeen seen, SeatFlight flight, float since,
                      std::int32_t tries, bool rebuilt);
// Out of its seat onto its feet: whether our movement controller really is on
// its body. The game's own may stay on it after a seat (5 partners of 15 stood
// frozen on foot until they left, seat-exit-ways, 2026-12-24), and one handed
// over then is dropped without a word. `ours`: the body's one slot holds ours;
// `since`: seconds it has stood out of any vehicle; `again`: seconds since it
// was handed over again (< 0: it was not); `inView`: our V has it in view. Handed over once more
// after kFootSeen; a new body (a fallback, said) from kFootSoon on, out of our V's view, at
// kFootMost whatever our V sees.
enum class FootAct : std::uint8_t { None = 0, HandOver = 1, Rebuild = 2, Done = 3 };
inline constexpr float kFootSeen = 1.f, kFootSoon = 1.5f, kFootMost = 2.5f; // s
// What the second hand-over is given, however late it came.
inline constexpr float kFootAgain = 0.5f; // s
FootAct FootStep(bool ours, float since, float again, bool inView);
// The same for a body that lost our controller with no seat in it: a hit's
// reaction with a priority takes the slot (engine puppets.md §13.211), and
// what leaves it never says so. The script took it for ours still, so the
// engine's own offer was not taken: a partner back from death stood frozen
// for 115 s and 39 s of its time on foot (soak-guest 2026-12-26). `controlled`:
// what the script believes; `ours`: whose the body's slot holds; `held`:
// mounted, in a workspot or an activity, which place it. Looked at every
// kLostCheck; lost for kLostFor (a reaction's end awaited), it is watched as
// one out of a seat is (FootStep).
inline constexpr float kLostCheck = 0.5f, kLostFor = 3.f; // s
bool LostController(bool controlled, bool ours, bool held);
bool LostForGood(float lostFor);
// A puppet seated from afar (its player respawned into a partner's car, took
// a scene ride's seat) waits hidden for a pose of the seat: that player's
// game stands in a loading screen and says none, and the last one it said, a
// standing V, stuck through the car's roof (gunprobe 75, 2026-12-23, 6 s).
// `posed`, `seatPosed`: the newest pose's time now and when it was seated (0:
// none ever: not waited for); `since`: seconds in the seat. A pose sampled
// before the seat may land a moment after it (kSeatPoseUs).
inline constexpr std::uint64_t kSeatPoseUs = 300'000;
inline constexpr float kSeatPoseWait = 20.f;
bool SeatPoseLate(std::uint64_t posed, std::uint64_t seatPosed, float since);
// Its collider against our V (players.md, "Two Vs on one spot"). Each game
// moves its copy of the other V to where that V was a few frames ago, so
// two Vs that touch each see the other's copy a step behind them, walking
// into them: each copy shoves its game's V forward, each V's new place is
// sent, and the pair ran 104 m down a street in 26 s (pair-glass,
// 2026-12-01). The copy's collider (its "Player Blocker" capsule, and
// NPCPuppet.DisableCollision, the NPC rule for a body carried or in a sync
// animation) is off while our V is within kContactOff of it on the flat and
// kContactRise up or down, and on again once our V is kContactOn away on
// the flat or kContactRiseOn up or down (a copy put back on our V's spot
// from a step above flickered on and off at 0.8 m, 2026-12-05). `flat` < 0:
// no V of ours (on).
inline constexpr float kContactOff = 1.5f, kContactOn = 2.5f;
inline constexpr float kContactRise = 2.2f, kContactRiseOn = 3.2f;
bool ColliderOff(bool off, float flat, float rise);
// How it gets into and out of a seat (vehicles.md, "Getting in and out").
// Animated: the engine's own entry or exit of the seat, the vehicle's
// `OccupantSlots` workspot as V's vehicle state machine plays it
// (WorkspotGameSystem.MountToVehicle, UnmountFromVehicle), with no slide:
// the AI's slide to a seat is what crashed a guest (research npcs.md
// §13.154), and no AI action runs. Only beside a vehicle that stands still
// (within kSeatMoveReach, slower than kSeatMoveStill), into a seat it
// walked to on foot (not an arrival, not a change of seat), out of one its
// player left by the door (no hard way out told within kHardExitSeconds:
// the bail roll, the throw, the fall off a bike are its player's body, in
// the pose stream), and with the engine's slide guard on. Else instantly,
// as before.
enum class SeatMove : std::uint8_t { Instant = 0, Animated = 1 };
inline constexpr float kSeatMoveReach = 6.f;   // m from the vehicle
inline constexpr float kSeatMoveStill = 1.f;   // m/s
inline constexpr float kHardExitSeconds = 3.f; // since a VehicleExit of that player
SeatMove EnterMove(bool fromFoot, float distance, float vehicleSpeed, bool guarded);
// `sinceHardExit` < 0: none told.
SeatMove ExitMove(float sinceHardExit, float vehicleSpeed, bool guarded);
// How long an animated move holds the body (the pose stream off; out, the
// seat kept until it ends): the vehicle's authored entry (its data
// package's Entering + SlideDuration), between 1 and 3 s; 1.5 s unknown.
float SeatMoveSeconds(float authored);

// ---- our own V in a vehicle that goes ----

// A vehicle of ours to be deleted (scripts/tandem/Aboard.reds). `holds`: our
// V is in it, or its state machine still is; `mounted`: the engine's own
// word; `waited`: since the deletion was asked; `sinceOut`: since our V was
// last let out (< 0: not yet).
enum class VehicleGo : std::uint8_t {
  Goes,     // nobody of ours in it: deleted
  LetOut,   // our V let out first
  Waits,    // on its way out
  LetAgain, // still in it past kGoMost: let out again, said; never deleted under it
};
inline constexpr float kGoOutAgain = 1.f; // s between two ways out asked
inline constexpr float kGoMost = 5.f;     // s, then it is said
VehicleGo VehicleGoStep(bool holds, bool mounted, float waited, float sinceOut);

// Our V in no vehicle while its vehicle state (gamePSMVehicle) says it sits
// in one, for `seconds`; `done`: the last step taken (0 none). The next: 1
// the game's own unmounting event, 2 its vehicle state machine ended, 3 the
// state itself put back to 0, and said as a fallback; 0: nothing yet. `gone`:
// the vehicle it was in is no more; a vehicle that is still there, or getting
// in or out (4), is given longer. A scene's seat (7) is the scene's: only
// said (4), once its vehicle is gone.
int LostSeatStep(int state, bool gone, float seconds, int done);
// After an animated entry, `late` seconds after its time was up: kept
// when the body is mounted in the seat's workspot (Took); mounted but not
// in it yet, waited on up to kSeatSettle (the entry's own end into the
// seat's idle: a body read out of it at that instant was seated again,
// pair-car-gunfight-guest 2026-12-21); then kept when it is mounted in
// that seat's slot of that car (InSlot: where the fallback's instant mount
// would put it, its pose stream drawing it seated; every entry in the
// 2026-12-21 sweep ended so, garage-summon, garage-summon-other); else
// (unmounted, or mounted elsewhere) seated again instantly (Again:
// fallback `seat move`).
enum class SeatEnd : std::uint8_t { Took = 0, Wait = 1, Again = 2, InSlot = 3 };
inline constexpr float kSeatSettle = 1.f; // s
SeatEnd SeatMoveEnd(bool mounted, bool inSeatSlot, bool inSeatWorkspot, float late);
// Out of a seat at once: our movement controller back after this many
// seconds (once the body is unmounted); sooner after a hard way out, its
// player's body thrown off in the pose stream. `sinceHardExit` < 0: none.
float ReattachDelay(float sinceHardExit);
// Its influence obstacle (scripted-moments.md, "An NPC's path through
// another V"; research §13.411): our own V's template carries a
// gameinfluenceObstacleComponent, which puts the player on the influence
// map the NPCs' movement steers around; the copy's template
// (player_{wa,ma}_tpp_cutscene.ent) has none, so our NPCs walked their
// paths through the other V. The copy is given ours, on while it stands
// where its V stands: off while it is mounted (the vehicle is the obstacle)
// or `away` (hidden because its body is not where its V is: another world,
// the metro, a full car, an arrival's jump).
bool ObstacleOn(bool mounted, bool away);
} // namespace tandem::puppets
