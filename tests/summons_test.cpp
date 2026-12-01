// Our summoned car's word, without the game (tandem/summons.hpp;
// docs/architecture/garage.md, "Summoned cars"): driving in, parked when it
// stands, stuck en route, moved while said parked, and an arrival said once
// the car stands.

#include "tandem/summons.hpp"

#include <doctest/doctest.h>

using namespace tandem::summons;

TEST_CASE("summons: our car driving in is streamed, parked once still") {
  // Said parked, the summon en route, gone from where it was said: driving in.
  CHECK(OursStep(false, true, false, 3.f, 0.f, false, 1.5f) == Step::Moving);
  // Said parked, not en route, moving on its own away from there: driving in.
  CHECK(OursStep(false, false, false, 2.f, 0.f, false, 1.5f) == Step::Moving);
  // ...but not while it only jolts where it was said (garage-summon-host,
  // 2026-11-29: an arrived car said driving in 65 ms on, 0.4 mm off).
  CHECK(OursStep(false, false, false, 0.8f, 0.f, false, 0.0004f) == Step::Keep);
  CHECK(OursStep(false, true, false, 0.4f, 0.f, false, 0.2f) == Step::Keep);
  // Driving in: streamed while it moves or stands less than its time.
  CHECK(OursStep(true, true, false, 8.f, 0.f, false, 0.f) == Step::Stream);
  CHECK(OursStep(true, false, false, 0.f, 0.5f, false, 0.f) == Step::Stream);
  // Still a second, not en route: parked.
  CHECK(OursStep(true, false, false, 0.f, 1.f, false, 0.f) == Step::Parked);
  // En route: parked where it stands only after kStuckSeconds, as stuck.
  CHECK(OursStep(true, true, false, 0.f, 2.f, false, 0.f) == Step::Stream);
  CHECK(OursStep(true, true, false, 0.f, kStuckSeconds, false, 0.f) == Step::Stuck);
  // ...and the same stuck car, said parked, is not said driving again.
  CHECK(OursStep(false, true, false, 0.f, kStuckSeconds, false, 0.f) == Step::Keep);
}

TEST_CASE("summons: our parked car said again where it stands once moved") {
  // Said parked, at rest where said: nothing.
  CHECK(OursStep(false, false, false, 0.f, 5.f, true, 0.2f) == Step::Keep);
  // Elsewhere, but not checked this tick, or not still long enough: nothing.
  CHECK(OursStep(false, false, false, 0.f, 5.f, false, 4.f) == Step::Keep);
  CHECK(OursStep(false, false, false, 0.f, 0.2f, true, 4.f) == Step::Keep);
  // Elsewhere, still, checked: parked where it stands.
  CHECK(OursStep(false, false, false, 0.f, 0.5f, true, 4.f) == Step::Parked);
}

TEST_CASE("summons: an arrival said while the car still rolls waits until it stands") {
  // garage-summon-host, 2026-11-29: the engine's Arrived came at speed, the
  // car stopped 6.5 m on; the copies stood where the arrival was said.
  auto step = OursStep(true, false, true, 6.f, 0.f, false, 0.f);
  CHECK(step == Step::Stream);
  CHECK(ArrivalPending(true, step));
  // Slowing, still above kMoveSpeed: driving in still.
  step = OursStep(true, false, true, 0.6f, 0.f, false, 0.f);
  CHECK(step == Step::Stream);
  CHECK(ArrivalPending(true, step));
  // At its stop: the arrival, said once.
  step = OursStep(true, false, true, 0.1f, 0.f, false, 0.f);
  CHECK(step == Step::Arrived);
  CHECK_FALSE(ArrivalPending(true, step));
  // An arrival at rest is said at once (AlreadySummoned: it honks where it
  // stands), said moving or not.
  CHECK(OursStep(false, false, true, 0.f, 0.f, false, 0.f) == Step::Arrived);
  CHECK(OursStep(true, true, true, 0.f, 0.f, false, 0.f) == Step::Arrived);
  // An arrival at speed on a car said parked: said driving in first.
  step = OursStep(false, false, true, 3.f, 0.f, false, 0.f);
  CHECK(step == Step::Moving);
  CHECK(ArrivalPending(true, step));
  // A second end on a car said parked that jolts where it was said
  // (garage-summon-host, 2026-12-01: driving in 0.4 s after its arrival,
  // 0.11 m on): not driving in, said once it stands.
  step = OursStep(false, false, true, 0.9f, 0.f, false, 0.11f);
  CHECK(step == Step::Keep);
  CHECK(ArrivalPending(true, step));
  CHECK(OursStep(false, false, true, 0.1f, 0.f, false, 0.11f) == Step::Arrived);
  // No arrival: nothing pending.
  CHECK_FALSE(ArrivalPending(false, Step::Stream));
}
