#pragma once

// How a vehicle another game runs is moved here (docs/architecture/
// vehicles.md, "How a copy is moved"; engine/vehicles.md §13.141, §13.155):
// which path this run takes, when a body is teleported rather than moved by
// the engine, when a body that does not follow the move is woken up or given
// up on, when one at rest is left alone. The scripts (scripts/tandem/
// System.reds MoveBody) read the bodies into these values and act on the
// answers, through `TandemMoveRules` (plugin/src/wheels_natives.cpp,
// WheelsNatives.reds). Times are the script's world seconds (Float),
// distances metres; floats are `float`, as the script's.

#include <cstdint>
#include <string_view>

namespace tandem::moves {
// The path of this run (tandem.ini vehicle_move): "kinematic" (a body held
// in the engine's kinematic state, put where its owner says by the engine's
// own move), "velocity" (that move on a simulated body), else teleports.
// The engine's move needs the layout check (canMove), the kinematic hold its
// own (canHold).
inline constexpr std::int32_t kPathMoved = 1, kPathHold = 2, kPathOff = 4;
std::int32_t Path(std::string_view mode, bool canMove, bool canHold);
// A moved path asked for and unavailable is a degradation.
inline constexpr bool PathRefused(std::int32_t path) {
  return (path & (kPathMoved | kPathOff)) == 0;
}

// Beyond this a body is teleported (and at a first placement).
inline constexpr float kSnap = 8.0f;

// A body asked to move kAsked or more and not a fifth of the way there,
// while more than kStallGap from where it should be, stalls; at kWake
// stalls in a row it is woken up, at kGiveUp it is teleported from then
// on. Within kStallGap it follows, whatever a frame's step: a body 0.06 m
// from its place was given up on (pair-clutter, 2026-11-29). Five stalled
// bodies with none that followed: every vehicle is teleported.
inline constexpr float kAsked = 0.05f;
inline constexpr float kStallGap = 0.3f;
inline constexpr float kFollowShare = 0.2f;
inline constexpr std::int32_t kWake = 3;
inline constexpr std::int32_t kGiveUp = 15;
inline constexpr std::int32_t kStallsSaid = 5;
struct Stall {
  std::int32_t stalls{};
  bool wake{};     // woken up now
  bool giveUp{};   // teleported from now on (stalls back to 0)
  bool followed{}; // it followed this move
};
// `asked`: how far the last move sent it; `went`: how far it went; `gap`:
// how far it is now from where it is asked to be.
Stall StallStep(float asked, float went, float gap, std::int32_t stalls, bool woken);
bool StallSaid(std::int32_t stalledBodies);
bool PathFails(std::int32_t stalledBodies, std::int32_t followed);

// The largest error is kept over windows of kErrorWindow.
inline constexpr float kErrorWindow = 10.0f;
bool ErrorWindow(float errorAt, float now);

// The same transform as the last sent: within kSameAt on each axis and the
// rotations' dot product above kSameTurn (not the first placement).
inline constexpr float kSameAt = 0.002f;
inline constexpr float kSameTurn = 0.999999f;
bool Same(bool first, float dx, float dy, float dz, float dot);
// A body at rest where its owner says (the same twice, within kRestGap) is
// left alone (a parked car rests 0.1 to 0.2 m off on its own suspension).
inline constexpr float kRestGap = 1.0f;
bool StaysAtRest(bool same, bool rested, float gap);
// No world time passed (a pause): nothing is moved, but a first placement.
inline constexpr bool Paused(bool first, float step) { return !first && step <= 0.0f; }

// Held kinematic from its first placement (the kinematic path), and the
// hold asked again at every frame it is moved: the engine may take it away
// (a crowd car of ours handed to another game had its hold bit gone and the
// traffic bit back 1.6 s after the hold, then sat on its lane: pair-partner-
// riders 2026-12-06, research §13.239). Asked again, the hold costs a read
// unless the state changed.
bool MayHold(bool hold, bool teleportOnly);
// We held it (`held`) and the engine's physics state (`state`, -1 not
// readable) has no hold bit now: said once per body.
bool HoldLost(bool held, std::int32_t state);
// Moved by the engine: the path on, held when it holds, a body that follows,
// not its first placement, within kSnap.
bool MovesKinematic(bool kinematic, bool hold, bool held, bool teleportOnly, bool first, float gap);
// The engine's move over this frame's step, kStepMin to kStepMax.
inline constexpr float kStepMin = 0.005f;
inline constexpr float kStepMax = 0.2f;
float MoveStep(float step);
// The engine's move puts a body that would go 100 m/s or more at rest where
// it was told (the float at 0x1437BA1F4, research vehicles.md §13.155): no
// velocity for its wheels, sound or what reads its speed, a stop each frame.
// In our slow motion the step is the world's (6.5 ms a 33 ms frame at 0.2)
// while a partner's car moves by real time, so it reads 5 times its speed:
// past 20 m/s at 0.2, every frame (register L3). `seconds` lengthened to
// `distance` over kMoveSpeedCap when the move would reach it over
// `seconds` but not over `realStep` (the engine's undilated step: the
// car's own speed is under the cap, only the world's slow step reads it
// over); else returned as is, bit for bit: every move under the cap (the
// fastest frame of the slow-motion ride of 2026-12-23 17:10, 18.6 m/s at
// 0.2, read 92.9 m/s), and a jump in normal time (3.2 to 8 m in a frame,
// under moves::kSnap), put at rest as before rather than hitting whatever
// it touches at 95 m/s (a51c22's review). `realStep` unknown (0): as is.
// The cap stays under the engine's 100 m/s by what our read of where the
// body is may differ from the engine's own.
inline constexpr float kMoveSpeedCap = 95.0f;
// `rate`: how fast the world of the game that runs the car goes (1: real
// time; 0: not known). Slowed as ours is, the car reads at its own speed over
// our world's step. In a world less slowed than ours it read `rate` over ours
// too fast (5 times, unslowed against 0.2) and pushed our V as hard
// (gameOnCarHitPlayer's push grows with it, research §13.518): then over that
// world's own step.
inline constexpr float kRateSlack = 0.9f; // a rate said in 255 steps
float MoveSeconds(float seconds, float distance, float realStep, float rate = 0.f);
// Why it is teleported: 0 its first placement, 1 the path off, 2 it does not
// follow, 3 not held yet, 4 too far.
std::int32_t SnapReason(bool first, bool kinematic, bool teleportOnly, bool hold, bool held);

// A vehicle's physics state (vehicleBaseObject +0x260, engine/vehicles.md
// §13.155): kTrafficPhysics, the crowd's lane drive, which places the car
// on its lane every frame (§13.239); kDrivenKinematically, tandem's hold.
// A held vehicle in the traffic state leaves it: the lane drive would put
// it back where the crowd left it each frame, and the move never shows
// (a crowd car of ours handed to another game stalled 5 m off, 2026-12-01
// to 12-06). Never put back: the lane spot is stale once the car moved.
inline constexpr std::uint32_t kTrafficPhysics = 0x1;
inline constexpr std::uint32_t kDrivenKinematically = 0x100;
// Set as the engine makes a vehicle, and cleared, both, once it takes it into
// its physics (research §13.571): while either is, its body does not give way,
// whatever else is let go. A copy held from its first frame may keep them: our
// car stopped dead against one at 32 (wheels-shove, 2026-12-28).
inline constexpr std::uint32_t kNotInPhysics = 0x20 | 0x40;
inline constexpr bool GivesNoWay(std::int32_t state) {
  return state > 0 && (static_cast<std::uint32_t>(state) & kNotInPhysics) != 0;
}
inline constexpr bool LeavesTraffic(std::uint32_t state) {
  return (state & kDrivenKinematically) != 0 && (state & kTrafficPhysics) != 0;
}

// A held body nothing moved for kHeldFor of world time gets its physics
// back.
inline constexpr float kHeldFor = 0.5f;
bool StillHeld(bool held, float at, float now);
// The car our own V is mounted to is teleported every other frame while a
// body of ours waits to spawn (§13.141), unless that hold is off.
bool RideTeleports(bool holdOff, std::int32_t waiting, std::int32_t frames);

// The ride's frame (vehicles.md, "The ride's frame"): one mover a frame for
// the car our V rides in, the early move (PreBuckets) or MoveBody
// (PostBuckets), the early move deciding first. MoveBody's move is drawn the
// next frame, the early move's the same frame: taken over at once, the car
// made two frames' steps in one (36.7 m/s on the camera watch at each ride's
// start, ride 71, 2026-12-23). The early move starts a frame behind, where
// MoveBody's last move was going, and sheds that frame over kCatchUpS
// (smoothstep: at 18 m/s and 30 fps, 3.6 m/s² at most). Handed back, the car
// stands one frame (MoveBody's move lands the next): each hand-back is said.
inline constexpr float kCatchUpS = 1.0f;
struct CatchUp {
  float t = kCatchUpS; // seconds since the takeover; kCatchUpS: caught up
  // A frame of the early move: `continued` when it placed the car last
  // (LastSent::Continues), `step` this frame's seconds. The share of a
  // frame's step it draws the car behind its view: 1 at a takeover, 0 once
  // caught up.
  float Lag(bool continued, float step);
};
// Where to aim: `view` less `lag` of the way back to `before` (the view of
// the frame before; at a takeover, MoveBody's last target).
inline float Behind(float view, float before, float lag) { return view - lag * (view - before); }
// Where the ride's car was last sent, by the early move or by MoveBody: a
// takeover starts from it, and a view farther from it than kSnap is a jump
// the early move does not carry. MoveBody's moves count for the car asked
// for the early move and for the one the early move last sent, asked or
// not: kept for the asked one only, a re-entry took the car over from
// where the early move left it at the exit, 4.16 m back on a car that had
// rolled on meanwhile (take 92, 2026-12-23).
struct LastSent {
  std::uint64_t hash = 0; // 0: none known
  float at[3]{0.f, 0.f, 0.f};
  float q[4]{0.f, 0.f, 0.f, 1.f}; // its orientation (i, j, k, r)
  bool early = false;             // by the early move, no MoveBody since
  // The early move sent car `car` to `p`, `r`.
  void Early(std::uint64_t car, const float p[3], const float r[4]);
  // MoveBody sent car `car` to `p`, `r`; `asked` the car asked for the
  // early move (0: none). False: not kept (another car).
  bool Script(std::uint64_t car, std::uint64_t asked, const float p[3], const float r[4]);
  bool Knows(std::uint64_t car) const { return car != 0 && car == hash; }
  // The early move goes on with car `car`, no takeover: nobody moved it
  // since it did, whatever the frames between. A pause menu stops both movers
  // (311 frames, 2026-12-24); told by "it moved it the frame before", the
  // car stood a frame as the menu closed and was drawn up to a frame late
  // for kCatchUpS, a jolt of 0.17 m at our next uneven frame.
  bool Continues(std::uint64_t car) const { return early && Knows(car); }
};
} // namespace tandem::moves
