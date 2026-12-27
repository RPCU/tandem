// A partner's car our car runs into (tandem/ramming.hpp; docs/architecture/
// vehicle-combat.md, "Two players' cars"): when its copy gets its weight
// back, and two games running one hit between them over a line with a delay.

#include "tandem/ramming.hpp"
#include "tandem/vehicle_combat.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <deque>
#include <limits>
#include <tuple>
#include <utility>
#include <vector>

using namespace tandem;
using ramming::Body;
using ramming::Phase;

namespace {
// A car heading +Y at `speed`.
Body Car(float x, float y, float speed, float yaw = 0.f) {
  const float r = yaw * 0.01745329f;
  return {
      .at = {x, y, 0.f}, .velocity = {-std::sin(r) * speed, std::cos(r) * speed, 0.f}, .yaw = yaw};
}
} // namespace

TEST_CASE("ramming: a car about to be hit is let loose, a graze or a convoy is not") {
  // From behind: 7 m apart, middles; bumpers 2 m apart at 10 m/s.
  CHECK(ramming::Rams(Car(0, 0, 10), Car(0, 7, 0)));
  // Too far yet: 4 m of clear way is 0.4 s.
  CHECK_FALSE(ramming::Rams(Car(0, 0, 10), Car(0, 9.5f, 0)));
  // Its own speed counts: both at 20, no hit; it at 15, one.
  CHECK_FALSE(ramming::Rams(Car(0, 0, 20), Car(0, 5.6f, 20)));
  CHECK(ramming::Rams(Car(0, 0, 20), Car(0, 6, 15)));
  // In a row, bumpers touching, 2 m/s faster: a nudge, a wall as before.
  CHECK_FALSE(ramming::Rams(Car(0, 0, 17), Car(0, 5.2f, 15)));
  // Overtaking 10 m/s faster, a lane beside, and a graze at 0.2 m.
  CHECK_FALSE(ramming::Rams(Car(0, 0, 25), Car(3.2f, 5, 15)));
  CHECK_FALSE(ramming::Rams(Car(0, 0, 25), Car(2.3f, 2, 15)));
  // Side by side, drifting together at 1 m/s: no. A sideswipe at 4: yes.
  auto drifting = Car(0, 0, 20);
  drifting.velocity.x = 1.f;
  CHECK_FALSE(ramming::Rams(drifting, Car(2.5f, 0, 20)));
  drifting.velocity.x = 4.f;
  CHECK(ramming::Rams(drifting, Car(2.5f, 0, 20)));
  // Across its way (90 degrees), and head on.
  CHECK(ramming::Rams(Car(0, 0, 12), Car(0, 6, 0, 90)));
  CHECK(ramming::Rams(Car(0, 0, 12), Car(0, 12, 12, 180)));
  // Driving off, on a bridge above, or read as nothing.
  CHECK_FALSE(ramming::Rams(Car(0, 0, -10), Car(0, 6, 0)));
  auto above = Car(0, 6, 0);
  above.at.z = 5.f;
  CHECK_FALSE(ramming::Rams(Car(0, 0, 10), above));
  auto lost = Car(0, 6, 0);
  lost.velocity.x = std::numeric_limits<float>::quiet_NaN();
  CHECK_FALSE(ramming::Rams(Car(0, 0, 10), lost));
}

TEST_CASE("ramming: loose, free, led back, held again") {
  using ramming::Next;
  CHECK(Next(Phase::Held, false, true, false, 9.f, 0.f) == Phase::Held);
  CHECK(Next(Phase::Held, true, false, false, 9.f, 0.f) == Phase::Loose);
  // Missed after all: held again a moment later.
  CHECK(Next(Phase::Loose, false, false, false, 0.2f, 0.f) == Phase::Loose);
  CHECK(Next(Phase::Loose, false, false, false, 0.26f, 0.f) == Phase::Held);
  CHECK(Next(Phase::Loose, true, false, false, 5.f, 0.f) == Phase::Loose);
  CHECK(Next(Phase::Loose, true, true, false, 0.f, 0.f) == Phase::Free);
  // Free: a second touch of the same hit is no new one. A bike less long.
  CHECK(Next(Phase::Free, true, true, false, 0.5f, 0.f) == Phase::Free);
  CHECK(Next(Phase::Free, false, false, false, 0.61f, 0.f) == Phase::Back);
  CHECK(Next(Phase::Free, false, false, true, 0.36f, 0.f) == Phase::Back);
  // Hit again on its way back: free again.
  CHECK(Next(Phase::Back, true, true, false, 0.1f, 0.f) == Phase::Free);
  CHECK(Next(Phase::Back, false, false, false, 0.5f, 0.f) == Phase::Back);
  CHECK(Next(Phase::Back, false, false, false, 0.71f, 0.f) == Phase::Held);
  // From farther off, pulled no faster: 3 m take 3 s. Lost: put there.
  CHECK(ramming::BackFor(3.f) == doctest::Approx(3.f));
  CHECK(Next(Phase::Back, false, false, false, 2.9f, 3.f) == Phase::Back);
  CHECK(Next(Phase::Back, false, false, false, 3.1f, 3.f) == Phase::Held);
  CHECK(ramming::BackFor(50.f) == ramming::kBackMost);
  CHECK(Next(Phase::Free, false, false, false, 0.1f, 13.f) == Phase::Held);
  CHECK(Next(Phase::Back, false, false, false, 0.1f, std::nanf("")) == Phase::Held);
  // Hit: its speed is no longer the one it was given (its bounce is none).
  CHECK_FALSE(ramming::Hit({0, 15, 0}, {0.5f, 14, -3}));
  CHECK(ramming::Hit({0, 15, 0}, {0, 17, 0}));
  CHECK(ramming::Left(0.f, 0.f) == 1.f);
  CHECK(ramming::Left(0.35f, 0.f) == doctest::Approx(0.5f));
  CHECK(ramming::Left(0.7f, 0.f) == 0.f);
  CHECK(ramming::Left(9.f, 0.f) == 0.f);
  // Its turn: as it was found at first, its driver's at the end.
  const proto::Quat said{0, 0, 0.7071068f, 0.7071068f}, tipped{0.3826834f, 0, 0, 0.9238795f};
  const auto off = ramming::Off(tipped, said);
  const auto dot = [](const proto::Quat &a, const proto::Quat &b) {
    return std::abs(a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r);
  };
  CHECK(dot(ramming::Led(off, said, 1.f), tipped) == doctest::Approx(1.f));
  CHECK(dot(ramming::Led(off, said, 0.f), said) == doctest::Approx(1.f));
}

namespace {
// One line, two games, a car each: game 0 drives car 0, behind, game 1 car 1.
// Each game draws the other's car `delay` late, and works a hit out between
// what it has: two cars of one mass, or a wall for a copy held.
struct TwoGames {
  static constexpr double kStep = 1.0 / 60.0;
  static constexpr double kLength = 5.0;
  static constexpr double kBounce = 0.2;
  struct Side {
    double at{}, speed{};       // its own car, for real
    double copy{}, copySpeed{}; // the other's, as drawn here
    double given{};             // the speed its last move gave the copy
    double off{};               // from its driver's word as the way back began
    Phase phase = Phase::Held;
    double since{};
    int freed = 0;
    double pushed{};                            // all our car took, m/s
    std::deque<std::pair<double, double>> said; // our car, newest last
    vehiclecombat::BumpLedger ledger;
  };
  Side side[2];
  std::vector<std::pair<double, std::pair<int, proto::VehicleBump>>> wire;
  double delay;
  double now = 0.0;
  bool yields; // the copies give way (false: walls, as before)

  TwoGames(double behind, double ahead, double gap, double late, bool gives = true)
      : delay(late), yields(gives) {
    side[0].at = -kLength - gap;
    side[0].speed = behind;
    side[1].at = 0.0;
    side[1].speed = ahead;
    for (auto &s : side)
      for (int i = 60; i >= 0; --i)
        s.said.emplace_back(s.at - s.speed * i * kStep, s.speed);
    for (int i = 0; i < 2; ++i)
      std::tie(side[i].copy, side[i].copySpeed) = Drawn(1 - i);
  }
  static std::uint64_t Us(double t) { return 1'000'000'000 + static_cast<std::uint64_t>(t * 1e6); }
  std::pair<double, double> Drawn(int who) const {
    const auto &said = side[who].said;
    const auto back = static_cast<std::size_t>(std::lround(delay / kStep));
    return said[said.size() - 1 - std::min(back, said.size() - 1)];
  }
  void Move(int i) {
    auto &s = side[i];
    const auto [to, speed] = Drawn(1 - i);
    const auto body = [](double at, double v) {
      return Body{.at = {0, static_cast<float>(at), 0}, .velocity = {0, static_cast<float>(v), 0}};
    };
    const bool rams = yields && ramming::Rams(body(s.at, s.speed), body(to, speed));
    const bool hit =
        (s.phase == Phase::Loose || s.phase == Phase::Back) &&
        ramming::Hit({0, static_cast<float>(s.given), 0}, {0, static_cast<float>(s.copySpeed), 0});
    const auto next =
        ramming::Next(s.phase, rams, hit, false, static_cast<float>(s.since),
                      static_cast<float>(s.phase == Phase::Free ? s.copy - to : s.off));
    if (next == Phase::Loose && rams)
      s.since = 0.0;
    if (next != s.phase) {
      s.since = 0.0;
      if (next == Phase::Free) {
        ++s.freed;
        // The push it gave theirs goes to its driver's game.
        wire.push_back({now + delay / 2,
                        {1 - i,
                         {.player = static_cast<proto::PlayerId>(i + 1),
                          .impulse = {0, static_cast<float>(s.copySpeed - s.given), 0},
                          .atUs = Us(now)}}});
      }
      if (next == Phase::Back)
        s.off = s.copy - to;
    }
    s.phase = next;
    s.since += kStep;
    if (next == Phase::Free)
      return;
    const double left = next == Phase::Back
                            ? ramming::Left(static_cast<float>(s.since), static_cast<float>(s.off))
                            : 0.0;
    const double target = to + s.off * left;
    if (next == Phase::Held) {
      s.copy = target;
      s.copySpeed = s.given = speed;
    } else {
      s.copySpeed = s.given = (target - s.copy) / kStep;
    }
  }
  void Physics(int i) {
    auto &s = side[i];
    // Our car's place on the line: behind the other's (0) or ahead (1).
    auto &rear = i == 0 ? s.at : s.copy, &rearV = i == 0 ? s.speed : s.copySpeed;
    auto &front = i == 0 ? s.copy : s.at, &frontV = i == 0 ? s.copySpeed : s.speed;
    if (front - rear < kLength && rearV > frontV) {
      const double closing = (1 + kBounce) * (rearV - frontV);
      const bool wall = s.phase == Phase::Held;
      const double ours = wall ? closing : closing / 2, theirs = wall ? 0.0 : closing / 2;
      rearV -= i == 0 ? ours : theirs;
      frontV += i == 0 ? theirs : ours;
      s.pushed += ours;
      s.ledger.Contact(static_cast<proto::PlayerId>(2 - i), Us(now), static_cast<float>(ours));
    }
    s.at += s.speed * kStep;
    if (s.phase != Phase::Held)
      s.copy += s.copySpeed * kStep;
    s.said.emplace_back(s.at, s.speed);
  }
  void Run(double seconds) {
    for (const double end = now + seconds; now < end; now += kStep) {
      for (auto it = wire.begin(); it != wire.end();) {
        if (it->first > now) {
          ++it;
          continue;
        }
        side[it->second.first].ledger.Receive(it->second.second, Us(now));
        it = wire.erase(it);
      }
      for (int i = 0; i < 2; ++i) {
        for (const auto &push : side[i].ledger.Due(Us(now))) {
          side[i].speed += push.impulse.y;
          side[i].pushed += std::abs(push.impulse.y);
        }
        Move(i);
      }
      for (int i = 0; i < 2; ++i)
        Physics(i);
    }
  }
};
} // namespace

TEST_CASE("ramming: one hit counts once in two games, 0.1 to 0.25 s apart") {
  for (const double delay : {0.1, 0.15, 0.25}) {
    CAPTURE(delay);
    // Into one that stands, into one that drives, and gently.
    for (const auto &[behind, ahead] :
         {std::pair{10.0, 0.0}, {20.0, 12.0}, {5.0, 0.0}, {25.0, 0.0}}) {
      CAPTURE(behind);
      TwoGames games(behind, ahead, 6.0, delay);
      games.Run(6.0);
      const double fair = 0.6 * (behind - ahead); // two cars of one mass
      // Both end as after one hit between two cars, neither pushed twice.
      CHECK(games.side[0].pushed >= fair * 0.75);
      CHECK(games.side[0].pushed <= fair * 1.5);
      CHECK(games.side[1].pushed >= fair * 0.75);
      CHECK(games.side[1].pushed <= fair * 1.5);
      CHECK(games.side[0].freed == 1);
      CHECK(games.side[1].freed <= 1);
      // Each copy is where its driver says again.
      for (int i = 0; i < 2; ++i) {
        CHECK(games.side[i].phase == Phase::Held);
        // (drawn a frame before its driver's newest word)
        CHECK(std::abs(games.side[i].copy - games.Drawn(1 - i).first) < 0.5);
      }
    }
  }
}

TEST_CASE("ramming: a wall before: the one who hits took twice what a car would give it") {
  TwoGames games(10.0, 0.0, 6.0, 0.15, false);
  games.Run(3.0);
  CHECK(games.side[0].pushed >= 11.0);
}

TEST_CASE("ramming: two in convoy, touching now and then, never free each other") {
  for (const double delay : {0.1, 0.25}) {
    CAPTURE(delay);
    TwoGames games(15.8, 15.0, 0.3, delay);
    for (int i = 0; i < 20; ++i) {
      games.Run(0.5);
      games.side[0].speed = 15.8; // its driver keeps on it
    }
    CHECK(games.side[0].freed == 0);
    CHECK(games.side[1].freed == 0);
  }
}
