#include "tandem/jump.hpp"

#include <doctest/doctest.h>

using namespace tandem;
using travel::Along;
using travel::AlongAsk;
using travel::GoesAlong;
using travel::TakenFar;

namespace {
constexpr TakenFar::Place kPlaza{{-230.5f, 306.f, 29.5f}, 1.f};
}

TEST_CASE("the host taken far: said as its loading screen shows, not after it") {
  TakenFar far;
  CHECK_FALSE(far.Loading(true)); // a loading screen of its own (a fast travel): nothing
  far.Taken(kPlaza);
  CHECK_FALSE(far.Loading(false)); // the moment before it shows
  CHECK(far.Loading(true) == kPlaza);
  CHECK_FALSE(far.Loading(true)); // once, however long it lasts
  // Sixteen seconds later our V stands there: said already.
  CHECK_FALSE(far.Stands({-231.f, 310.f, 29.5f}));
  // Its next is its own.
  CHECK(far.Stands({-231.f, 310.f, 29.5f}));
}

TEST_CASE("taken close by, no loading screen: said once it stands there") {
  TakenFar far;
  far.Taken({{0.f, 300.f, 0.f}, 0.f});
  CHECK_FALSE(far.Loading(false));
  CHECK(far.Stands({0.f, 300.f, 0.f}));
  CHECK_FALSE(far.Loading(true)); // a later loading screen says nothing of it
}

TEST_CASE("the story moves it on: said again, where it stands") {
  TakenFar far;
  far.Taken(kPlaza);
  CHECK(far.Loading(true));
  // Moved on behind the screen: 200 m from what was said.
  CHECK(far.Stands({-230.5f, 506.f, 29.5f}));
  // Moved on in sight, behind another screen: the second place is said.
  far.Taken(kPlaza);
  CHECK(far.Loading(true));
  const TakenFar::Place second{{1000.f, 0.f, 10.f}, 0.f};
  far.Taken(second);
  CHECK(far.Loading(true) == second);
  CHECK_FALSE(far.Stands(second.position));
}

TEST_CASE("explained after all, or the session over: nothing is said") {
  TakenFar far;
  far.Taken(kPlaza);
  far.Clear();
  CHECK_FALSE(far.Loading(true));
  CHECK(far.Stands(kPlaza.position)); // (the script asks only after a move)
}

TEST_CASE("a guest beside the host goes along at once") {
  const AlongAsk beside{.taken = true, .grouped = true, .beside = 1.3f, .hostLoads = true};
  CHECK(GoesAlong(beside) == Along::Goes);
  auto ask = beside;
  ask.beside = 8.5f; // it had walked off
  CHECK(GoesAlong(ask) == Along::Offered);
  ask = beside, ask.taken = false; // its own fast travel: offered
  CHECK(GoesAlong(ask) == Along::Offered);
  ask = beside, ask.grouped = false;
  CHECK(GoesAlong(ask) == Along::Offered);
  ask = beside, ask.locked = true; // in combat, in a vehicle
  CHECK(GoesAlong(ask) == Along::Offered);
}

TEST_CASE("never across a gate our story keeps closed, known or not") {
  AlongAsk ask{.taken = true, .grouped = true, .beside = 1.f, .gateMayLie = true};
  // Behind its loading screen the host still says the side it left.
  ask.hostLoads = true;
  CHECK(GoesAlong(ask) == Along::Waits);
  // Its screen over: its side is known.
  ask.hostLoads = false;
  CHECK(GoesAlong(ask) == Along::Goes);
  ask.gateBetween = true;
  CHECK(GoesAlong(ask) == Along::Gated);
}
