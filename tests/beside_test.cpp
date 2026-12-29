// Where a copy of another game's vehicle may be put beside us (tandem/
// beside.hpp), with the numbers of wheels-shove-bike of 2026-12-27.
#include "tandem/beside.hpp"
#include "tandem/moves.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <limits>

using namespace tandem;
using beside::BoxOf;
using beside::Kind;

namespace {
constexpr float kFrame = 1.f / 30.f;
// Our car as it was hit, facing east; a bike the same way.
const beside::Box kOurs = BoxOf(Kind::Car, {-911.5f, 1900.3f, 63.1f}, -90.f);
beside::Box Bike(float x, float y = 1900.3f) { return BoxOf(Kind::Bike, {x, y, 63.1f}, -90.f); }
float Speed(const proto::Vec3 &a, const proto::Vec3 &b, float seconds) {
  return std::hypot(b.x - a.x, b.y - a.y, b.z - a.z) / seconds;
}
} // namespace

TEST_CASE("beside: how far two boxes are apart") {
  // Nose to tail: 2.9 m of ours, 1.25 m of the bike.
  CHECK(beside::Between(kOurs, Bike(-911.5f + 4.5f)).gap == doctest::Approx(0.35f).epsilon(0.01));
  CHECK(beside::Between(kOurs, Bike(-911.5f + 4.5f)).x == doctest::Approx(1.f));
  CHECK(beside::Between(kOurs, Bike(-911.5f)).gap < -1.f);
  // On the bridge above: far.
  auto above = Bike(-911.5f);
  above.at.z += 5.f;
  CHECK(beside::Between(kOurs, above).gap > 100.f);
}

TEST_CASE("beside: a copy is never put inside us") {
  for (float x = -4.f; x <= 4.f; x += 0.25f)
    for (float y = -2.f; y <= 2.f; y += 0.25f) {
      auto it = Bike(-911.5f + x, 1900.3f + y);
      it.at = beside::Landing(kOurs, it);
      CHECK(beside::Between(kOurs, it).gap >= beside::kClear - 0.01f);
    }
  // Clear already: where its owner says, to the bit. The jump of 23.77 m.
  const auto clear = Bike(-911.5f + 25.f);
  CHECK(beside::Landing(kOurs, clear) == clear.at);
  // Our V on foot, a car called onto it.
  const auto v = BoxOf(Kind::Foot, {0.f, 0.f, 0.f}, 0.f);
  auto car = BoxOf(Kind::Car, {0.3f, 1.f, 0.2f}, 30.f);
  car.at = beside::Landing(v, car);
  CHECK(beside::Between(v, car).gap >= beside::kClear - 0.01f);
}

TEST_CASE("beside: a copy comes at us no faster than its owner told") {
  // Behind its owner's word by 7.9 m (under the 8 m of a teleport), our car
  // between them: 237 m/s before.
  const auto word = Bike(-911.5f + 4.2f);
  const proto::Vec3 is{-911.5f - 4.2f, 1900.3f, 63.1f};
  CHECK(Speed(is, word.at, kFrame) > 230.f);
  const auto next = beside::Step(kOurs, is, word, 12.f, kFrame);
  CHECK(Speed(is, next, kFrame) <= 12.f + beside::kOver + 0.01f);
  auto there = word;
  there.at = next;
  CHECK(beside::Between(kOurs, there).gap >= -0.01f);

  // Ridden at us at 12 m/s, our car against a wall: it stops at our side,
  // not pressed in, however long its word goes on through us.
  proto::Vec3 at{-911.5f - 6.f, 1900.3f, 63.1f};
  float x = at.x;
  for (int i = 0; i < 20; ++i) {
    x += 12.f * kFrame;
    const auto to = beside::Step(kOurs, at, Bike(x), 12.f, kFrame);
    CHECK(Speed(at, to, kFrame) <= 14.01f);
    at = to;
  }
  auto stopped = Bike(0.f);
  stopped.at = at;
  CHECK(std::abs(beside::Between(kOurs, stopped).gap) < 0.01f);

  // Our car pushed away at 11 m/s: it follows, against it.
  auto ours = kOurs;
  at = {-911.5f - 4.2f, 1900.3f, 63.1f};
  x = at.x;
  for (int i = 0; i < 20; ++i) {
    x += 12.f * kFrame;
    const auto to = beside::Step(ours, at, Bike(x), 12.f, kFrame);
    CHECK(Speed(at, to, kFrame) <= 14.01f);
    if (i > 0) { // against us by then, at our car's pace
      auto there = Bike(0.f);
      there.at = to;
      CHECK(std::abs(beside::Between(ours, there).gap) < 0.01f);
      CHECK(Speed(at, to, kFrame) == doctest::Approx(11.f).epsilon(0.02));
    }
    at = to;
    ours.at.x += 11.f * kFrame;
  }
}

TEST_CASE("beside: a held copy is never put into our car by the bodies") {
  // Two cars nose to tail touch at some 5.7 m between their middles. The word of one
  // that pushes us, 0.8 m in: it stops at us, our car standing or rolling off.
  for (const float goes : {0.f, 1.6f, 3.3f}) {
    CAPTURE(goes);
    float ours = 0.f;
    proto::Vec3 at{-5.9f, 0.f, 0.f};
    for (int i = 0; i < 40; ++i) {
      const auto car = BoxOf(Kind::Car, {ours, 0.f, 0.f}, -90.f);
      at = beside::Step(car, at, BoxOf(Kind::Car, {ours - 5.f, 0.f, 0.f}, -90.f), 2.5f, kFrame);
      CHECK(ours - at.x > 5.75f);
      ours += goes * kFrame;
    }
  }
  // Put down by us, or before a jump: clear by the bodies too.
  const auto car = BoxOf(Kind::Car, {0.f, 0.f, 0.f}, -90.f);
  CHECK(beside::Landing(car, BoxOf(Kind::Car, {5.f, 0.f, 0.f}, -90.f)).x > 6.f);
}

TEST_CASE("beside: one that grazes our car's side goes by, not stopped at its nose") {
  // 0.1 m of the boxes' widths, no contact of the bodies: a bike, and a car.
  for (const bool bike : {true, false}) {
    CAPTURE(bike);
    const float off = bike ? 1.4f : 2.f;
    proto::Vec3 at{-10.f, off, 0.f};
    const auto car = BoxOf(Kind::Car, {0.f, 0.f, 0.f}, -90.f);
    for (int i = 0; i < 50; ++i) {
      const auto word =
          BoxOf(bike ? Kind::Bike : Kind::Car, {at.x + 12.f * kFrame, off, 0.f}, -90.f);
      const auto to = beside::Step(car, at, word, 12.f, kFrame);
      CHECK(std::abs(to.x - word.at.x) < 0.01f);
      CHECK(std::abs(to.y - off) < 0.01f);
      at = to;
    }
  }
}

TEST_CASE("beside: nothing else changes") {
  // Far from us: where its owner says, to the bit, a correction too.
  const auto far = Bike(-880.f);
  CHECK(beside::Step(kOurs, {-885.f, 1900.f, 63.f}, far, 12.f, kFrame) == far.at);
  // Passing in the next lane, 3.5 m over, at 30 m/s.
  const auto lane = BoxOf(Kind::Car, {-910.5f, 1903.8f, 63.1f}, -90.f);
  CHECK(beside::Step(kOurs, {-911.5f, 1903.8f, 63.1f}, lane, 30.f, kFrame) == lane.at);
  // Our car driven into one that stands: it is not moved.
  const auto stands = Bike(-911.5f + 3.f);
  CHECK(beside::Step(kOurs, stands.at, stands, 0.f, kFrame) == stands.at);
  // One in us rides off: let go at its own speed.
  const proto::Vec3 in{-911.5f + 2.f, 1900.3f, 63.1f};
  const auto off = beside::Step(kOurs, in, Bike(in.x + 0.4f), 12.f, kFrame);
  CHECK(off.x == doctest::Approx(in.x + 0.4f));
  // Nothing read: as told.
  const float bad = std::numeric_limits<float>::quiet_NaN();
  CHECK(beside::Step(kOurs, {bad, 0.f, 0.f}, far, 12.f, kFrame) == far.at);
}

TEST_CASE("beside: a jump of its owner's word is no speed") {
  float told = beside::Told(0.f, false, 0.4f, kFrame);
  CHECK(told == doctest::Approx(12.f));
  told = beside::Told(told, true, 23.77f, kFrame); // 713 m/s
  CHECK(told <= 13.01f);
  CHECK(beside::Told(told, true, 0.4f, kFrame) == doctest::Approx(12.f));
  CHECK(beside::Told(12.f, true, 0.f, kFrame) == 0.f);
  CHECK(beside::Told(0.f, false, 23.77f, kFrame) == beside::kFirst);
  CHECK(beside::Told(12.f, true, 1.f, 0.f) == 12.f);
}

TEST_CASE("beside: in our slow motion a copy is held to its own speed, not to five times it") {
  // Our world at 0.2 (6.67 ms of a 33 ms frame), the partner's in real time,
  // 12 m/s: 0.4 m a frame.
  const float ours = 0.2f * kFrame;
  const float had = moves::MoveSeconds(ours, 0.f, kFrame, 1.f);
  CHECK(had == doctest::Approx(kFrame));
  CHECK(beside::Told(0.f, false, 0.4f, ours) > 55.f); // over our world's step
  CHECK(beside::Told(0.f, false, 0.4f, had) == doctest::Approx(12.f));
  // Into the slow motion and out of it: 12 m/s all along.
  float told = beside::Told(0.f, false, 0.4f, kFrame);
  for (int i = 0; i < 30; ++i) {
    const float world = i % 10 < 5 ? ours : kFrame;
    told = beside::Told(told, true, 0.4f, moves::MoveSeconds(world, 0.f, kFrame, 1.f));
    CHECK(told == doctest::Approx(12.f));
  }
  // 7.9 m behind its word, by our car: 14 m/s of its time, no more.
  const proto::Vec3 is{-911.5f - 3.7f, 1900.3f, 63.1f};
  const auto next = beside::Step(kOurs, is, Bike(-911.5f + 4.2f), told, had);
  CHECK(Speed(is, next, had) <= 14.01f);
  // A partner slowed as we are: over the same slow step.
  CHECK(moves::MoveSeconds(ours, 0.f, kFrame, 0.2f) == doctest::Approx(ours));
}

TEST_CASE("beside: a copy is not turned about in a frame") {
  const auto turned = [](float degrees) {
    const float half = degrees * 0.00872665f;
    return proto::Quat{0.f, 0.f, std::sin(half), std::cos(half)};
  };
  const auto degrees = [](const proto::Quat &q) { return 2.f * std::atan2(q.k, q.r) / 0.0174533f; };
  // Its word turned about by 179 degrees: 5.7 a frame.
  CHECK(degrees(beside::Turned(turned(0.f), turned(179.f), kFrame)) ==
        doctest::Approx(beside::kTurn * kFrame / 0.0174533f).epsilon(0.01));
  // The short way, whichever sign the word has.
  auto back = turned(-20.f);
  back = {-back.i, -back.j, -back.k, -back.r};
  CHECK(degrees(beside::Turned(turned(0.f), back, kFrame)) < 0.f);
  // A car's own turn, 1.5 rad/s: as told, to the bit.
  const auto car = turned(2.8f);
  CHECK(beside::Turned(turned(0.f), car, kFrame).k == car.k);
}

TEST_CASE("beside: the push told is one two vehicles can give") {
  // The bike at 12 m/s, our car standing: the engine said 32.5, 55.6, 433.4.
  for (const float impact : {32.5f, 55.6f, 433.4f})
    CHECK(beside::Push(impact, 0.f, 12.f) == doctest::Approx(14.4f));
  CHECK(beside::Push(6.f, 0.f, 12.f) == 6.f);
  // Our car at 20 into one that stands.
  CHECK(beside::Push(18.f, 20.f, 0.f) == 18.f);
  CHECK(beside::Push(std::numeric_limits<float>::quiet_NaN(), 0.f, 12.f) == 0.f);
}

TEST_CASE("beside: thrown, or only pushed") {
  // Thrown off the road at the jump: 10.9 to 53.9 m/s, 48.6 in all.
  CHECK(beside::Over(48.6f, 10.9f, 53.9f, 12.f) == doctest::Approx(43.f));
  // Pressed by a copy put into it frame after frame (pair-cars-ram, 2026-12-29):
  // faster than the rammer came, whatever its word reads by then.
  CHECK(beside::Over(10.4f, 4.39f, 14.74f, 9.4f) == doctest::Approx(9.1f));
  CHECK(beside::Over(10.4f, 4.39f, 14.74f, 4.49f) > 9.f);
  // Led back into it: 5.84 to 21.5, back to what it went; two from one that stood.
  CHECK(beside::Over(15.69f, 5.84f, 21.51f, 6.40f) == doctest::Approx(15.67f));
  // A bike put on by a jump: 11 m/s were left; one gives a car 2.
  CHECK(beside::Over(41.18f, 1.45f, 42.41f, 12.08f, true) == doctest::Approx(40.2f).epsilon(0.01));
  // The rammer's own share, a head-on, a wall met at 20 with a partner standing by.
  CHECK(beside::Over(5.5f, 0.f, 5.5f, 9.4f) == 0.f);
  CHECK(beside::Over(16.f, 10.f, 6.f, 20.f) == 0.f);
  CHECK(beside::Over(20.f, 20.f, 0.f, 0.f) == 0.f);
  CHECK(beside::Over(std::numeric_limits<float>::quiet_NaN(), 0.f, 5.f, 0.f) == 0.f);
  // What the same bike's touches gave it after the mend.
  for (const float change : {4.5f, 6.7f, 6.6f, 6.0f, 7.1f})
    CHECK(beside::Over(change, 0.f, change, 12.f) == 0.f);
}

TEST_CASE("beside: a copy whose place jumps leaves us first, and pushes nobody") {
  // Pressed to our bonnet as in the recordings, our car following at 11 m/s:
  // it gets clear, no faster than 14 m/s, never nearer.
  auto ours = kOurs;
  auto it = Bike(-911.5f + 4.0f); // 0.15 m in
  float gap = beside::Between(ours, it).gap;
  CHECK(gap == doctest::Approx(-0.15f).epsilon(0.05));
  int frames = 0;
  for (; frames < 60; ++frames) {
    const auto next = beside::Leave(ours, 11.f, it, 12.f, kFrame);
    if (next.apart)
      break;
    CHECK(Speed(it.at, next.at, kFrame) <= 14.01f);
    it.at = next.at;
    CHECK(beside::Between(ours, it).gap > gap); // off us, not into us
    ours.at.x += 11.f * kFrame;
    gap = beside::Between(ours, it).gap;
  }
  CHECK(frames > 0);
  CHECK(frames < 40); // 3.25 m at 3 m/s more than ours
  CHECK(gap >= beside::kApart + 11.f * beside::kLag - 0.01f);
  // Clear, or on a bridge above: it may jump at once.
  CHECK(beside::Leave(kOurs, 0.f, Bike(-911.5f + 5.7f), 12.f, kFrame).apart);
  auto above = Bike(-911.5f);
  above.at.z += 5.f;
  CHECK(beside::Leave(kOurs, 0.f, above, 12.f, kFrame).apart);
  // Both standing: 2 m/s.
  const auto slow = beside::Leave(kOurs, 0.f, Bike(-911.5f + 3.5f), 0.f, kFrame);
  CHECK(Speed(Bike(-911.5f + 3.5f).at, slow.at, kFrame) ==
        doctest::Approx(beside::kOver).epsilon(0.02));
}
