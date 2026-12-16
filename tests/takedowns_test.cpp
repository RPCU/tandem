// Takedowns' rules without the game (core/include/tandem/takedowns.hpp): who
// holds an NPC after a V's action, and a guest's request checked where the
// NPC lives.

#include "tandem/takedowns.hpp"

#include <doctest/doctest.h>

using namespace tandem::takedowns;

TEST_CASE("each action's name, an unknown one by its number") {
  CHECK(KindName(kGrab) == "grab");
  CHECK(KindName(kPickUp) == "pick up");
  CHECK(KindName(kDispose) == "dispose");
  CHECK(KindName(11) == "action 11");
  CHECK(KindName(0) == "action 0");
}

TEST_CASE("a guest's own action holds its proxy while its V plays it") {
  CHECK(GuestHold(kGrab) == 1);
  CHECK(GuestHold(kPickUp) == 2);
  CHECK(GuestHold(kTakedown) == 3);
  CHECK(GuestHold(kKnockout) == 3);
  CHECK(GuestHold(kAnimate) == 3);
  CHECK(GuestHold(kFinisher) == 4);
  CHECK(GuestHold(kThrow) == 3);
  CHECK(GuestHold(kDispose) == 3);
  // Let go: the host's position takes over again.
  CHECK(GuestHold(kRelease) == 0);
  CHECK(GuestHold(kDrop) == 0);
}

TEST_CASE("the host's own action: held while it plays, let go on a throw or a disposal") {
  CHECK(HostHold(kGrab) == 1);
  CHECK(HostHold(kTakedown) == 3);
  CHECK(HostHold(kFinisher) == 4);
  CHECK(HostHold(kPickUp) == 2);
  CHECK(HostHold(kThrow) == 0);
  CHECK(HostHold(kDispose) == 0);
  CHECK(HostHold(kRelease) == 0);
  CHECK(HostHoldFor(kTakedown) == 4.0f);
  CHECK(HostHoldFor(kAnimate) == 4.0f);
  CHECK(HostHoldFor(kFinisher) == 5.0f);
  CHECK(HostHoldFor(kGrab) == 0.0f);
  CHECK(HostHoldFor(kPickUp) == 0.0f);
}

TEST_CASE("a guest's request: nothing here, someone else's, a grab of one down") {
  CHECK(Early(false, true, false, kGrab, false, false, false) == 1);
  CHECK(Early(true, false, false, kGrab, false, false, false) == 1);
  CHECK(Early(true, true, true, kTakedown, false, false, false) == 2);
  // A release of one held by another V is no refusal.
  CHECK(Early(true, true, true, kRelease, false, false, false) == 0);
  CHECK(Early(true, true, false, kGrab, false, true, false) == 1);
  CHECK(Early(true, true, false, kGrab, false, false, true) == 1);
  CHECK(Early(true, true, false, kFinisher, true, false, false) == 1);
  // A knocked-out NPC may still be taken down; a corpse picked up.
  CHECK(Early(true, true, false, kTakedown, false, false, true) == 0);
  CHECK(Early(true, true, false, kPickUp, true, false, false) == 0);
}

TEST_CASE("the reach is asked of grabs and pick-ups, the scene of all but a let-go") {
  CHECK(NeedsReach(kGrab));
  CHECK(NeedsReach(kPickUp));
  CHECK_FALSE(NeedsReach(kTakedown));
  CHECK(NeedsScene(kGrab));
  CHECK(NeedsScene(kTakedown));
  CHECK(NeedsScene(kPickUp));
  // A V that let go on its own game: refused, the body stayed on its puppet.
  CHECK_FALSE(NeedsScene(kRelease));
  CHECK_FALSE(NeedsScene(kDrop));
  CHECK_FALSE(NeedsScene(kThrow));
  CHECK_FALSE(NeedsScene(kDispose));
}

TEST_CASE("a request held up past its time is void, but a let-go: the owner would keep the body") {
  CHECK(VoidWhenLate(kGrab));
  CHECK(VoidWhenLate(kTakedown));
  CHECK(VoidWhenLate(kFinisher));
  CHECK(VoidWhenLate(kPickUp));
  CHECK_FALSE(VoidWhenLate(kRelease));
  CHECK_FALSE(VoidWhenLate(kDrop));
  CHECK_FALSE(VoidWhenLate(kThrow));
  CHECK_FALSE(VoidWhenLate(kDispose));
}

TEST_CASE("a guest's request: a finisher's condition, a carry, a drop of what they hold") {
  CHECK(Late(kFinisher, false, false, false, false, false, false) == 3);
  CHECK(Late(kFinisher, true, false, false, false, false, false) == 0);
  // Only a body, or one they hold, is carried.
  CHECK(Late(kPickUp, false, false, false, false, false, false) == 3);
  CHECK(Late(kPickUp, false, false, true, false, false, false) == 0);
  CHECK(Late(kPickUp, false, false, false, false, true, true) == 0);
  CHECK(Late(kDrop, false, true, false, false, false, false) == 4);
  CHECK(Late(kThrow, false, true, false, false, true, false) == 4);
  CHECK(Late(kThrow, false, true, false, false, true, true) == 0);
  CHECK(Late(kRelease, false, false, false, false, false, false) == 0);
}
