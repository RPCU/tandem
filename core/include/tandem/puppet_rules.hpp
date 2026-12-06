#pragma once

// What a remote player's puppet is due each tick (System.reds DrivePuppets;
// docs/architecture/players.md, vehicles.md): its look, what it holds, its
// seat and its car's copy, its pose, its movement controller, its arrival.
// The script reads the session and the puppet into these values and does
// what they answer, through `TandemPuppetRules` (plugin/src/wheels_natives.cpp,
// WheelsNatives.reds). Times are the script's seconds, as floats.

#include <cstdint>
#include <string_view>

namespace tandem::puppets {
// Its look: dressed first; dressed again when its player's look changed;
// else, hidden for want of a body, a stand-in looked for again when due.
enum class Look : std::uint8_t { Keep = 0, Dress = 1, Redress = 2, Retry = 3 };
Look LookStep(bool dressed, bool lookChanged, bool bodyOn, float lookRetryAt, float now);
// A stand-in fits one of our own puppet bodies (Character.TandemPuppet*),
// not the test's (Character.TandemPuppetTest).
bool StandsIn(std::string_view record);
// What it holds, once dressed: armed again when its player's changed, else
// checked when due.
enum class Arm : std::uint8_t { Keep = 0, Rearm = 1, Check = 2 };
Arm ArmStep(bool dressed, bool heldChanged, float armCheckAt, float now);
// Its seat: changed (once dressed), then tried until it sits, checked while
// seated when due.
bool Reseats(bool dressed, bool seatChanged);
enum class Seat : std::uint8_t { Keep = 0, Try = 1, Check = 2 };
Seat SeatStep(bool wantsSeat, float seatRetryAt, bool seated, float seatCheckAt, float now);
// Its car's copy follows its player's word, unless it is the car our V is at
// the wheel of.
bool FollowsCar(bool car, bool ourWheel);
// Posed once dressed (not in the mirror experiment, where nothing of ours
// drives the body).
bool Posed(bool dressed, bool mirror);
// Its movement controller: put back once on foot again after `reattachAt`
// (a seat detached it); attached when its player wants one.
bool ReattachDue(bool controlled, float reattachAt, float now);
bool ControllerDue(bool mirror, bool controlled, bool wants);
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
} // namespace tandem::puppets
