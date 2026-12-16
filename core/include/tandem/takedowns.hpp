#pragma once

// Takedowns' rules (docs/architecture/combat.md, combat-coverage.md
// "Finishers and takedowns"): a V's action on a shared NPC (grab, takedown,
// finisher, carry, throw, disposal), held by whom, and a guest's request
// checked where the NPC lives. The script (scripts/tandem/Takedowns.reds)
// reads the game into these values and acts on the answers, through
// `TandemTakedownRules` (plugin/src/takedown_natives.cpp, TakedownNatives.reds).

#include <cstdint>
#include <string>

namespace tandem::takedowns {
// The actions (proto::NpcAction's `action`).
inline constexpr std::int32_t kGrab = 1, kRelease = 2, kTakedown = 3, kKnockout = 4, kAnimate = 5,
                              kFinisher = 6, kPickUp = 7, kDrop = 8, kThrow = 9, kDispose = 10;
// Its name in the log ("action N" for one unknown).
std::string KindName(std::int32_t kind);

// How a V holds the NPC after its action (TandemTakedowns.Hold's `how`): 1
// grappled, 2 carried, 3 in a takedown's animation, 4 in a finisher's; 0 let
// go. A guest's own action holds its proxy while its V plays it, a throw and
// a disposal included (GuestHold); the host's own action on its NPC lets go
// of it on a throw or a disposal (HostHold), and a takedown's or finisher's
// hold ends after HostHoldFor seconds (0: when it is let go).
std::int32_t GuestHold(std::int32_t kind);
std::int32_t HostHold(std::int32_t kind);
float HostHoldFor(std::int32_t kind);

// A guest's request, checked by the NPC's owner (OnRequest). The reasons of
// a refusal (proto::NpcActionReply): 1 not possible (no body or puppet here,
// a grab of one down, a takedown of a corpse), 2 another V holds it, 3 a
// finisher's condition gone or a carry of one standing, 4 a drop or throw of
// what that V does not hold, 5 out of reach, 6 an actor of the host's scene.
// Checked in that order, in stages so the script asks the costly ones
// (the reach's rewind, the scene) only when they decide:
//   Early, then the reach when NeedsReach, then Late, then the scene when
//   NeedsScene; the first refusal stands (0: none yet). A let-go (release,
//   drop, throw, disposal) needs no scene check: its V has already let go
//   on its own game, and a refusal left the body on its puppet here.
std::int32_t Early(bool body, bool puppet, bool heldByOther, std::int32_t kind, bool dead,
                   bool defeated, bool unconscious);
bool NeedsReach(std::int32_t kind);
inline constexpr float kReach = 6.0f; // m, as the guest saw them (lagcomp.hpp)
std::int32_t Late(std::int32_t kind, bool finisherHolds, bool dead, bool defeated, bool unconscious,
                  bool held, bool heldByThem);
bool NeedsScene(std::int32_t kind);

// A guest's request that waited longer than kRequestStaleUs on the owner
// (a stall, a loading screen) is void: its V's grab or takedown is over on
// its game. Not a let-go (release, drop, throw, disposal): it only ends what
// that V holds, and voided it left the body on its puppet here for good
// (the owner keeps a hold until its let-go, HostKeep).
inline constexpr std::uint64_t kRequestStaleUs = 3'000'000;
bool VoidWhenLate(std::int32_t kind);
} // namespace tandem::takedowns
