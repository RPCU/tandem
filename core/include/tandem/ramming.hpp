#pragma once

// A partner's car, or bike, our car runs into (docs/architecture/
// vehicle-combat.md, "Two players' cars"). Its copy here is held where its
// driver's game says, with no weight: a wall. Just before our car touches it
// the copy gets its weight back, moved still by its driver's stream, so the
// engine works the hit out between two cars; then it is left to its physics
// for a moment and led back to its driver's word, whose game has had the hit
// by then: its own contact with our car's copy, topped up by the push we
// tell it (vehiclecombat::BumpLedger). Both games do this, each for the
// other's car: who sits in either is hurt or thrown by their own game alone.
// Only a car our own V drives frees one; never the one our V rides in.
// Pure: the script (VehicleMoves.reds, Ramming) reads the bodies into these.

#include "tandem/protocol.hpp"

#include <cstdint>

namespace tandem::ramming {
struct Body {
  proto::Vec3 at;
  proto::Vec3 velocity;
  float yaw{}; // degrees, 0: +Y, counter-clockwise
  bool bike{}; // a bike's box, not a car's (beside::BoxOf)
};

// Our car touches theirs within kAhead at these speeds, closing on it at
// kRam or more where they touch: a car's or a bike's box each (its size not
// read), kNear apart along the way they close. A graze, or two side by side or
// in a row, closes slower: never; nor one that passes beside, however near.
inline constexpr float kAhead = 0.35f;
inline constexpr float kRam = 2.5f;
inline constexpr float kNear = 0.3f;
bool Rams(const Body &ours, const Body &theirs, float ahead = kAhead);
// So soon that the copy is left to itself now, before the touch: the engine
// tells a touch two or three frames after it, and a copy put back on its
// driver's place in each of those is a wall. Our car went from 9.9 m/s to 0.9 in
// two frames against one that stood, from 9.6 to 5.1 against a car of our own
// game (wheels-shove, 2026-12-28). One that comes at ours standing as well: put on
// in each frame after the touch it was pressed into our car, which left at 14.7 m/s
// from one that came at 9.4 (pair-cars-ram, 2026-12-29).
// One that comes at ours, and only it: not for a graze. The two boxes overlap by
// more than kGraze across its way, or it is let go by its touch alone.
inline constexpr float kSoon = 0.12f;
inline constexpr float kGraze = 0.5f;
bool Soon(const Body &ours, const Body &theirs);

// One that comes at ours, a car, slower than kSoon is sure to see before the bodies
// touch (kComesMost): let go for it kBefore ahead, by the bodies' length. Held, its
// touch was a blow (6.1 m/s to our standing car from 4.4, pair-cars-touch,
// 2026-12-29). A bike is not: nobody holds it up here. Nor one that stands, whoever
// comes at it: it is its owner's.
inline constexpr float kBefore = 0.15f;
inline constexpr float kComes = 0.3f; // m/s
inline constexpr float kComesMost = 4.5f;
bool Comes(const Body &ours, const Body &theirs);

enum class Phase : std::int32_t {
  Held = 0,  // where its driver says, no weight
  Loose = 1, // there too, with its weight: about to be hit
  Free = 2,  // hit: its physics' own
  Back = 3,  // led back to its driver's word, its weight still on
};
// How long it stays loose with no hit coming, and free after one (a bike
// less: nobody holds it up here).
inline constexpr float kLooseFor = 0.25f;
inline constexpr float kFreeFor = 0.6f;
inline constexpr float kBikeFreeFor = 0.35f;
// Left to itself and not touched after all: led back this soon.
inline constexpr float kMissedFor = 0.3f;
// A touch of our car's, as the engine says it (its bump event, m/s of speed
// given), from here on is a hit. Never read from the copy's own speed: let
// loose, a bike slows by itself, and was "hit" nine times by nothing
// (wheels-shove-bike, 2026-12-27).
// Let go because our car goes into it (Soon), any touch is that hit: the engine
// said 0.94 and 1.18 m/s of two that took ours from 9.5 to 4.8 and from 8.0 to 3.9;
// taken for misses, the copy was led back against our car (2026-12-28). So is any
// touch of one still loose while they meet (0.91 of a hit of 9.4, 2026-12-29).
inline constexpr float kHit = 1.5f;
// Led back, it is its physics' again from here on (the least our script reads of a
// touch), before it presses.
inline constexpr float kLight = 0.5f;
// The engine may tell no touch at all (8.3 to 5.4 m/s in a frame, 2026-12-28):
// our own car's speed says it then. How much it lost, or was given, in this step,
// when that is a hit's: kJolt or more, faster than any brakes (12.5 m/s² at full)
// or engine; else 0.
inline constexpr float kJolt = 1.0f;
inline constexpr float kNoBrakes = 25.0f; // m/s²
float Jolt(float before, float now, float seconds);
// On its way back it is there within kThere and kTurned; not there in time it
// is put there without a way: after kBackHidden where nobody sees it,
// kBackMost in our sight (a jump: led there before that, where it can), or as soon as it is kLost
// off. Only where nothing stands in its place; else it waits.
inline constexpr float kThere = 0.2f;
inline constexpr float kTurned = 0.1f; // rad
inline constexpr float kBackHidden = 1.0f;
inline constexpr float kBackMost = 15.0f;
inline constexpr float kLost = 12.0f;
// Faster than any car: it is held as before, said as degraded.
inline constexpr float kTooFast = 60.0f;

// One let loose, as it is this frame.
struct Now {
  bool rams{};   // our car is about to touch it
  bool soon{};   // ... within kSoon
  bool comes{};  // it is about to touch ours, slowly (Comes)
  bool hit{};    // free: our car has touched it since
  float touch{}; // our car's touch since the last frame (0: none)
  bool bike{};
  float since{};  // seconds in this phase (Loose: since `rams` last; Free: since a touch)
  float gap{};    // m from where its driver's game says it is
  float turned{}; // rad from how it says it is turned
  float speed{};  // it reads, m/s
  bool clear{};   // nothing stands in its place
  bool seen{};    // our V sees it
  bool presses{}; // led back, it would press into our car (Presses)
};
enum class Then : std::int32_t {
  Held = 0,
  Loose = 1,
  Free = 2,
  Back = 3,
  Put = 4,     // put there by a teleport, then held
  TooFast = 5, // the same, and said
};
Then Next(Phase phase, const Now &now);

// Where one let loose goes in the next `seconds`: along its driver's way,
// `their` velocity, and no faster than kCatchUp (loose), or on its way back kPull
// and 1 m/s for each metre it is off (kCatchUp at most), over it toward `said`:
// from where it is, never the whole way at once. The step, over a frame, was the
// speed the engine read: 340 m/s from 11 m off. On its way back it never presses
// into our car: it slides along it (the same place, or a little off, when that is
// all there is).
inline constexpr float kCatchUp = 4.0f;
inline constexpr float kPull = 1.5f;
// Led back it comes no nearer to our car than kOff by the bodies (beside::BoxOf;
// from the shorter boxes here it was led 0.8 m into ours: 1.6 m/s to 10 and 5.8 to
// 21.5 in a frame, pair-cars-touch and -ram, 2026-12-29), slower as it nears it
// (kSlow), and eases off at kEase.
inline constexpr float kOff = 0.15f;
inline constexpr float kSlow = 0.3f; // s
inline constexpr float kEase = 0.5f;
proto::Vec3 Toward(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their,
                   const Body *ours, bool back, float seconds);
// It is against our car, or as good as, and its driver's word leads into ours, not
// away: its physics' own then, not led. A body given a place each frame is carried
// on past it by about a third of its speed (its hit frames: ahead of its word as it
// was let go, at three quarters of its speed), so one led back behind our rolling
// car crept into it and threw it at 14.5 to 20.5 m/s, 3 rams of 4 (2026-12-29).
inline constexpr float kTight = 0.1f;
inline constexpr float kCarried = 0.04f; // s of its way at our car
inline constexpr float kParts = 0.5f;    // m/s: they part
bool Presses(const Body &it, const proto::Vec3 &said, const proto::Vec3 &their, const Body &ours,
             float seconds);
// Its turn after the next `seconds`, toward how its driver's game says it is.
inline constexpr float kTurn = 2.5f; // rad/s, and as fast as that turns itself
proto::Quat Turned(const proto::Quat &is, const proto::Quat &said, float seconds);
} // namespace tandem::ramming
