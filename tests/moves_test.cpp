// How a vehicle another game runs is moved here, without the game
// (docs/architecture/vehicles.md, "How a copy is moved"): the path, the
// stalls, a body at rest, teleports and their reasons, the held bodies.

#include "tandem/moves.hpp"

#include <doctest/doctest.h>

using namespace tandem;

TEST_CASE(
    "moves: the path: kinematic held, velocity, else teleports; refused when the check fails") {
  using moves::kPathHold, moves::kPathMoved, moves::kPathOff;
  CHECK(moves::Path("kinematic", true, true) == (kPathMoved | kPathHold));
  CHECK(moves::Path("kinematic", true, false) == 0);
  CHECK(moves::Path("kinematic", false, true) == 0);
  CHECK(moves::Path("velocity", true, false) == kPathMoved);
  CHECK(moves::Path("velocity", false, true) == 0);
  CHECK(moves::Path("teleport", true, true) == kPathOff);
  CHECK(moves::Path("", true, true) == kPathOff);
  CHECK(moves::PathRefused(moves::Path("kinematic", true, false)));
  CHECK(moves::PathRefused(moves::Path("velocity", false, false)));
  CHECK_FALSE(moves::PathRefused(moves::Path("teleport", false, false)));
  CHECK_FALSE(moves::PathRefused(moves::Path("velocity", true, false)));
}

TEST_CASE("moves: a body that does not follow is woken at 3 stalls and teleported at 15") {
  // Asked less than 5 cm: nothing counted.
  auto s = moves::StallStep(0.05f, 0.0f, 1.0f, 4, false);
  CHECK(s.stalls == 4);
  CHECK_FALSE(s.followed);
  // Not a fifth of the way: a stall.
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 1, false);
  CHECK(s.stalls == 2);
  CHECK_FALSE(s.wake);
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 2, false);
  CHECK(s.stalls == 3);
  CHECK(s.wake);
  s = moves::StallStep(1.0f, 0.19f, 1.0f, 2, true); // woken already
  CHECK_FALSE(s.wake);
  s = moves::StallStep(1.0f, 0.0f, 1.0f, 14, true);
  CHECK(s.giveUp);
  CHECK(s.stalls == 0);
  // It went: the stalls start again.
  s = moves::StallStep(1.0f, 0.2f, 1.0f, 9, true);
  CHECK(s.stalls == 0);
  CHECK(s.followed);
  // Within 0.3 m of its place it follows, whatever the frame's step (a
  // body 0.06 m off was given up on, pair-clutter 2026-11-29).
  s = moves::StallStep(1.0f, 0.0f, 0.06f, 14, true);
  CHECK_FALSE(s.giveUp);
  CHECK(s.stalls == 0);
  CHECK(s.followed);
  s = moves::StallStep(1.0f, 0.0f, 0.31f, 14, true);
  CHECK(s.giveUp);
  CHECK(moves::StallSaid(5));
  CHECK_FALSE(moves::StallSaid(6));
  CHECK(moves::PathFails(5, 0));
  CHECK_FALSE(moves::PathFails(4, 0));
  CHECK_FALSE(moves::PathFails(5, 1));
  CHECK(moves::ErrorWindow(0.0f, 10.0f));
  CHECK_FALSE(moves::ErrorWindow(1.0f, 10.9f));
}

TEST_CASE("moves: a body at rest where its owner says is left alone; when it is moved and how") {
  CHECK(moves::Same(false, 0.001f, -0.001f, 0.0f, 1.0f));
  CHECK(moves::Same(false, 0.0f, 0.0f, 0.0f, -1.0f)); // q and -q
  CHECK_FALSE(moves::Same(true, 0.0f, 0.0f, 0.0f, 1.0f));
  CHECK_FALSE(moves::Same(false, 0.002f, 0.0f, 0.0f, 1.0f));
  CHECK_FALSE(moves::Same(false, 0.0f, 0.0f, 0.0f, 0.99999f));
  CHECK(moves::StaysAtRest(true, true, 0.9f));
  CHECK_FALSE(moves::StaysAtRest(true, true, 1.0f));
  CHECK_FALSE(moves::StaysAtRest(true, false, 0.1f));
  CHECK_FALSE(moves::StaysAtRest(false, true, 0.1f));
  CHECK(moves::Paused(false, 0.0f));
  CHECK_FALSE(moves::Paused(true, 0.0f));
  CHECK_FALSE(moves::Paused(false, 0.01f));
  // mayHold(hold, teleportOnly): asked again every frame, held or not.
  CHECK(moves::MayHold(true, false));
  CHECK_FALSE(moves::MayHold(false, false));
  CHECK_FALSE(moves::MayHold(true, true));
  // movesKinematic(kinematic, hold, held, teleportOnly, first, gap)
  CHECK(moves::MovesKinematic(true, false, false, false, false, 8.0f));
  CHECK(moves::MovesKinematic(true, true, true, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, true, false, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(false, false, false, false, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, true, false, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, false, true, 1.0f));
  CHECK_FALSE(moves::MovesKinematic(true, false, false, false, false, 8.1f));
  CHECK(moves::MoveStep(0.0f) == moves::kStepMin);
  CHECK(moves::MoveStep(0.016f) == 0.016f);
  CHECK(moves::MoveStep(1.0f) == moves::kStepMax);
  CHECK(moves::SnapReason(true, false, true, true, false) == 0);
  CHECK(moves::SnapReason(false, false, true, true, false) == 1);
  CHECK(moves::SnapReason(false, true, true, true, false) == 2);
  CHECK(moves::SnapReason(false, true, false, true, false) == 3);
  CHECK(moves::SnapReason(false, true, false, true, true) == 4);
  CHECK(moves::SnapReason(false, true, false, false, false) == 4);
}

TEST_CASE("moves: a held body gets its physics back after half a second unmoved; our seat's car") {
  CHECK(moves::StillHeld(true, 1.0f, 1.5f));
  CHECK_FALSE(moves::StillHeld(true, 1.0f, 1.6f));
  CHECK_FALSE(moves::StillHeld(true, 2.0f, 1.0f)); // the world clock went back
  CHECK_FALSE(moves::StillHeld(false, 1.0f, 1.0f));
  CHECK(moves::RideTeleports(true, 3, 2));
  CHECK(moves::RideTeleports(false, 0, 2));
  CHECK(moves::RideTeleports(false, 3, 3));
  CHECK_FALSE(moves::RideTeleports(false, 3, 2));
}

TEST_CASE("moves: a held vehicle leaves the crowd's lane drive; nothing else does") {
  using moves::kDrivenKinematically, moves::kTrafficPhysics;
  // Held and in traffic (a crowd car of ours handed to another game).
  CHECK(moves::LeavesTraffic(kDrivenKinematically | kTrafficPhysics));
  CHECK(moves::LeavesTraffic(kDrivenKinematically | kTrafficPhysics | 0x10));
  // Not held: the crowd's own car, on its lane.
  CHECK_FALSE(moves::LeavesTraffic(kTrafficPhysics));
  CHECK_FALSE(moves::LeavesTraffic(kTrafficPhysics | 0x80));
  // Held, out of traffic already (a parked car, a proxy we spawned).
  CHECK_FALSE(moves::LeavesTraffic(kDrivenKinematically));
  CHECK_FALSE(moves::LeavesTraffic(kDrivenKinematically | 0x10));
  CHECK_FALSE(moves::LeavesTraffic(0));
}

TEST_CASE("moves: a hold the engine took away is said, and asked again") {
  using moves::kDrivenKinematically, moves::kTrafficPhysics;
  constexpr auto held = static_cast<std::int32_t>(kDrivenKinematically);
  constexpr auto traffic = static_cast<std::int32_t>(kTrafficPhysics);
  // pair-partner-riders 2026-12-06: held, then the traffic bit alone.
  CHECK(moves::HoldLost(true, traffic));
  CHECK(moves::HoldLost(true, 0));
  CHECK(moves::HoldLost(true, 0x10));
  // Still held (in traffic too: LeavesTraffic takes it out).
  CHECK_FALSE(moves::HoldLost(true, held));
  CHECK_FALSE(moves::HoldLost(true, held | traffic));
  // Not ours to hold yet, or the state not readable.
  CHECK_FALSE(moves::HoldLost(false, traffic));
  CHECK_FALSE(moves::HoldLost(true, -1));
  // Asked again, the hold comes back whatever took it.
  CHECK(moves::MayHold(true, false));
}
