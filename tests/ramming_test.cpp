// A partner's car our car runs into (tandem/ramming.hpp; docs/architecture/
// vehicle-combat.md, "Two players' cars"): when its copy gets its weight
// back, and two games running one hit between them over a line with a delay.

#include "tandem/ramming.hpp"
#include "tandem/vehicle_combat.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <deque>
#include <functional>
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

TEST_CASE("ramming: loose, free after a touch of ours alone, led back, held again") {
  using ramming::Next;
  using ramming::Now;
  using ramming::Then;
  const auto now = [](auto set) {
    Now n{.clear = true, .seen = true};
    set(n);
    return n;
  };
  CHECK(Next(Phase::Held, now([](Now &n) { n.touch = 9.f; })) == Then::Held);
  CHECK(Next(Phase::Held, now([](Now &n) { n.rams = true; })) == Then::Loose);
  // Missed after all: held again a moment later, led back if it is off by then.
  CHECK(Next(Phase::Loose, now([](Now &n) { n.since = 0.2f; })) == Then::Loose);
  CHECK(Next(Phase::Loose, now([](Now &n) { n.since = 0.26f; })) == Then::Held);
  CHECK(Next(Phase::Loose, now([](Now &n) { n.since = 0.26f, n.gap = 0.5f; })) == Then::Back);
  // It slows by itself as nobody drives it: no hit. (wheels-shove-bike: nine
  // of them, 1.6 to 2.4 m/s, before our car had touched it.)
  CHECK(Next(Phase::Loose, now([](Now &n) { n.rams = true, n.speed = 9.6f; })) == Then::Loose);
  CHECK(Next(Phase::Loose, now([](Now &n) { n.touch = 1.4f; })) == Then::Loose);
  CHECK(Next(Phase::Loose, now([](Now &n) { n.touch = 4.9f; })) == Then::Free);
  CHECK(Next(Phase::Free, now([](Now &n) { n.touch = 4.9f, n.since = 0.5f; })) == Then::Free);
  CHECK(Next(Phase::Free, now([](Now &n) { n.hit = true, n.since = 0.59f; })) == Then::Free);
  CHECK(Next(Phase::Free, now([](Now &n) { n.hit = true, n.since = 0.61f; })) == Then::Back);
  CHECK(Next(Phase::Free, now([](Now &n) { n.hit = n.bike = true, n.since = 0.36f; })) ==
        Then::Back);
  // Left to itself before the touch; missed after all: led back soon.
  CHECK(Next(Phase::Loose, now([](Now &n) { n.rams = n.soon = true; })) == Then::Free);
  CHECK(Next(Phase::Free, now([](Now &n) { n.since = 0.29f; })) == Then::Free);
  CHECK(Next(Phase::Free, now([](Now &n) { n.since = 0.31f; })) == Then::Back);
  // A weak touch then is the hit all the same, and of one still loose as they
  // meet (0.91 of a hit of 9.4 m/s, 2026-12-29); with none coming, not. Led back,
  // it is its physics' again before it presses.
  CHECK(Next(Phase::Free, now([](Now &n) { n.since = 0.31f, n.touch = 0.94f; })) == Then::Free);
  CHECK(Next(Phase::Loose, now([](Now &n) { n.rams = true, n.touch = 0.94f; })) == Then::Free);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.touch = 0.94f; })) == Then::Free);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.rams = n.soon = true; })) == Then::Free);
  // Against our car still, its word in it: its physics' own until they part.
  CHECK(Next(Phase::Free, now([](Now &n) { n.hit = n.presses = true, n.since = 9.f; })) ==
        Then::Free);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 0.8f, n.presses = true; })) == Then::Free);
  // On its way back: hit again; there, but lying on its side still; there.
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.touch = 2.f; })) == Then::Free);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.since = 14.f; })) == Then::Back);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 0.1f, n.turned = 1.4f; })) == Then::Back);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 0.1f; })) == Then::Held);
  // Not in time: put there, sooner where nobody sees it; never into what
  // stands there: it waits.
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.since = 15.f; })) == Then::Put);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.since = 1.1f, n.seen = false; })) ==
        Then::Put);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 2.f, n.since = 60.f, n.clear = false; })) ==
        Then::Back);
  CHECK(Next(Phase::Free, now([](Now &n) { n.gap = 13.f; })) == Then::Put);
  CHECK(Next(Phase::Back, now([](Now &n) { n.gap = 13.f, n.clear = false; })) == Then::Back);
  // Faster than any car: that ends it, whatever it is.
  for (const auto phase : {Phase::Loose, Phase::Free, Phase::Back}) {
    CHECK(Next(phase, now([](Now &n) { n.speed = 1698.9f; })) == Then::TooFast);
    CHECK(Next(phase, now([](Now &n) { n.speed = std::nanf(""); })) == Then::TooFast);
  }
}

TEST_CASE("ramming: never moved faster than its driver goes and a little") {
  const auto speed = [](const proto::Vec3 &from, const proto::Vec3 &to, float seconds) {
    return std::hypot(to.x - from.x, to.y - from.y, to.z - from.z) / seconds;
  };
  // 11.3 m off (wheels-shove-bike): the whole way in a frame read 340 m/s.
  for (const float seconds : {0.007f, 0.016f, 0.033f, 0.1f})
    for (const float off : {0.3f, 5.4f, 9.7f, 11.3f, 40.f})
      for (const bool back : {false, true}) {
        CAPTURE(off);
        const Body it{.at = {off, 0, 0}};
        const auto to = ramming::Toward(it, {0, 0, 0}, {0, 12, 0}, nullptr, back, seconds);
        CHECK(speed(it.at, to, seconds) <= 12.f + ramming::kCatchUp + 0.1f);
        CHECK(to.x < off);
      }
  // Where it should be: its driver's word, to the place.
  auto to = ramming::Toward({.at = {0, 0, 0}}, {0, 0.4f, 0}, {0, 12, 0}, nullptr, false, 0.0333f);
  CHECK(to.y == doctest::Approx(0.4f));
  // Its word jumped 30 m: no speed of its.
  to = ramming::Toward({.at = {0, 0, 0}}, {0, 30, 0}, {0, 900, 0}, nullptr, true, 0.0333f);
  CHECK(to.y < 0.15f);
  // Our car stands in its way back: it goes no nearer, off it a little. Ours
  // moving off faster, or beside its way: on it goes.
  const Body ours{.at = {0, 0, 0}};
  const Body it{.at = {0, 5.1f, 0}};
  CHECK(ramming::Toward(it, {0, 0, 0}, {}, &ours, true, 0.0333f).y >= 5.1f);
  const Body leaves{.at = {0, 0, 0}, .velocity = {0, -4, 0}};
  CHECK(ramming::Toward(it, {0, 0, 0}, {}, &leaves, true, 0.0333f).y < 5.1f);
  const Body beside{.at = {6, 3, 0}};
  CHECK(ramming::Toward(it, {0, 0, 0}, {}, &beside, true, 0.0333f).y < 5.1f);
  // Lying on its side: turned up over half a second or more, not in a frame.
  const proto::Quat lies{0, 0.7071068f, 0, 0.7071068f}, up{};
  proto::Quat turn = lies;
  int frames = 0;
  while (std::abs(turn.r) < 0.9988f && frames < 200) {
    const auto next = ramming::Turned(turn, up, 0.0333f);
    CHECK(std::abs(next.r) - std::abs(turn.r) < 0.05f);
    turn = next;
    ++frames;
  }
  CHECK(frames > 12);
  CHECK(frames < 30);
}

namespace {
constexpr double kStep = 1.0 / 60.0;
constexpr double kLength = 5.8; // (between their middles, as measured in game)
constexpr double kBounce = 1.2; // two cars that touch: 1 and what they spring back

Body On(double at, double speed) {
  return {.at = {0, static_cast<float>(at), 0}, .velocity = {0, static_cast<float>(speed), 0}};
}

// A copy on one line, moved as the game's script moves one (Ramming).
struct Copy {
  double at{}, speed{};
  double drag{}; // m/s²: free, nobody drives it: it slows by itself
  Phase phase = Phase::Held;
  double since{}, touch{};
  double fastest{}; // past its driver's word, as we moved it
  int freed = 0, put = 0;
  bool hit = false; // free: touched since

  bool Gives() const { return phase != Phase::Held; }
  void Move(double said, double their, const Body &ours, bool rams, bool clear) {
    const bool touched = touch >= ramming::kHit || (phase == Phase::Free && touch > 0.0);
    const ramming::Now now{
        .rams = rams,
        .hit = hit,
        .touch = static_cast<float>(touch),
        .since = static_cast<float>(since),
        .gap = static_cast<float>(std::abs(said - at - their * kStep)),
        .speed = static_cast<float>(std::abs(speed)),
        .clear = clear,
        .seen = true,
    };
    touch = 0.0;
    const auto then = ramming::Next(phase, now);
    REQUIRE(then != ramming::Then::TooFast);
    put += then == ramming::Then::Put;
    const auto next = then == ramming::Then::Put ? Phase::Held : static_cast<Phase>(then);
    if (next != phase || (next == Phase::Loose && rams) || (touched && !hit))
      since = 0.0;
    hit = next == Phase::Free && (hit || touched);
    freed += next == Phase::Free && phase != Phase::Free;
    phase = next;
    since += kStep;
    if (next == Phase::Held) {
      at = said;
      speed = their;
    } else if (next == Phase::Free) {
      speed -= std::clamp(speed, -drag * kStep, drag * kStep);
    } else {
      const auto to = ramming::Toward(On(at, 0.0), {0, static_cast<float>(said), 0},
                                      {0, static_cast<float>(their), 0}, &ours, next == Phase::Back,
                                      static_cast<float>(kStep));
      speed = (static_cast<double>(to.y) - static_cast<float>(at)) / kStep;
      fastest = std::max(fastest, std::abs(speed) - std::abs(their));
    }
  }
};

// Two games, a car each: game 0 drives car 0, behind, game 1 car 1. Each
// draws the other's `delay` late and works a hit out between what it has.
struct TwoGames {
  struct Side {
    double at{}, speed{};                       // its own car, for real
    Copy copy;                                  // the other's, as drawn here
    double pushed{};                            // all our car took, m/s
    double told = -9.0;                         // when we last told theirs of a push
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
      std::tie(side[i].copy.at, side[i].copy.speed) = Drawn(1 - i);
  }
  static std::uint64_t Us(double t) { return 1'000'000'000 + static_cast<std::uint64_t>(t * 1e6); }
  std::pair<double, double> Drawn(int who) const {
    const auto &said = side[who].said;
    const auto back = static_cast<std::size_t>(std::lround(delay / kStep));
    return said[said.size() - 1 - std::min(back, said.size() - 1)];
  }
  void Physics(int i) {
    auto &s = side[i];
    // Our car's place on the line: behind the other's (0) or ahead (1).
    auto &rear = i == 0 ? s.at : s.copy.at, &rearV = i == 0 ? s.speed : s.copy.speed;
    auto &front = i == 0 ? s.copy.at : s.at, &frontV = i == 0 ? s.copy.speed : s.speed;
    if (front - rear < kLength && rearV > frontV) {
      const double closing = kBounce * (rearV - frontV);
      const double ours = s.copy.Gives() ? closing / 2 : closing, theirs = closing - ours;
      rearV -= i == 0 ? ours : theirs;
      frontV += i == 0 ? theirs : ours;
      if (!s.copy.Gives()) // (a wall takes nothing)
        (i == 0 ? frontV : rearV) = Drawn(1 - i).second;
      s.pushed += ours;
      s.ledger.Contact(static_cast<proto::PlayerId>(2 - i), Us(now), static_cast<float>(ours));
      s.copy.touch = std::max(s.copy.touch, s.copy.Gives() ? theirs : 0.0);
      // The engine's bump event, once a contact, told to its driver's game.
      if (s.copy.Gives() && theirs > 0.5 && now - s.told >= 0.4) {
        s.told = now;
        wire.push_back({now + delay / 2,
                        {1 - i,
                         {.player = static_cast<proto::PlayerId>(i + 1),
                          .impulse = {0, static_cast<float>(i == 0 ? theirs : -theirs), 0},
                          .atUs = Us(now)}}});
      }
    }
    s.at += s.speed * kStep;
    if (s.copy.Gives())
      s.copy.at += s.copy.speed * kStep;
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
        auto &s = side[i];
        for (const auto &push : s.ledger.Due(Us(now))) {
          s.speed += push.impulse.y;
          s.pushed += std::abs(push.impulse.y);
        }
        const auto [to, speed] = Drawn(1 - i);
        s.copy.Move(to, speed, On(s.at, s.speed),
                    yields && ramming::Rams(On(s.at, s.speed), On(to, speed)),
                    std::abs(to - s.at) >= kLength);
      }
      for (int i = 0; i < 2; ++i)
        Physics(i);
    }
  }
};

// One game: our car, the copies of others by their drivers' word, parked cars
// of its own, a wall. A copy held, or a wall, does not give.
struct Street {
  struct Thing {
    double at{}, speed{};
    std::function<std::pair<double, double>(double)> word; // a copy: place, speed
    bool wall = false;
    Copy copy;

    double &At() { return word ? copy.at : at; }
    double &Speed() { return word ? copy.speed : speed; }
    bool Gives() const { return !wall && (!word || copy.Gives()); }
  };
  std::vector<Thing> things; // [0]: our car
  double now = 0.0;

  explicit Street(std::vector<Thing> all) : things(std::move(all)) {
    for (auto &t : things)
      if (t.word)
        std::tie(t.copy.at, t.copy.speed) = t.word(0.0);
  }
  void Run(double seconds, const std::function<void(double, Thing &)> &drive = {}) {
    for (const double end = now + seconds; now < end; now += kStep) {
      if (drive)
        drive(now, things[0]);
      const auto ours = On(things[0].at, things[0].speed);
      for (auto &t : things) {
        if (!t.word)
          continue;
        const auto [said, their] = t.word(now);
        bool clear = true;
        for (auto &other : things)
          if (&other != &t && std::abs(said - other.At()) < kLength)
            clear = false;
        t.copy.Move(said, their, ours, ramming::Rams(ours, On(said, their)), clear);
      }
      for (int again = 0; again < 4; ++again)
        for (auto &a : things)
          for (auto &b : things) {
            if (!(a.At() < b.At()) || b.At() - a.At() >= kLength || a.Speed() <= b.Speed())
              continue;
            const bool ga = a.Gives(), gb = b.Gives();
            if (!ga && !gb)
              continue;
            const double closing = kBounce * (a.Speed() - b.Speed());
            const double da = ga ? (gb ? closing / 2 : closing) : 0.0, db = closing - da;
            if (ga)
              a.Speed() -= da;
            if (gb)
              b.Speed() += db;
            if (&b == &things[0] && a.word)
              a.copy.touch = std::max(a.copy.touch, da);
            if (&a == &things[0] && b.word && gb)
              b.copy.touch = std::max(b.copy.touch, db);
          }
      for (auto &t : things)
        if (t.Gives())
          t.At() += t.Speed() * kStep;
    }
  }
};
Street::Thing Drives(double at, double speed) { return {.at = at, .speed = speed}; }
Street::Thing Stands(double at) {
  return {.word = [at](double) { return std::pair{at, 0.0}; }};
}
} // namespace

TEST_CASE("ramming: one hit counts once in two games, 0.1 to 0.25 s apart") {
  for (const double delay : {0.1, 0.15, 0.25}) {
    CAPTURE(delay);
    // Into one that stands, into one that drives, gently, and hard.
    for (const auto &[behind, ahead] :
         {std::pair{10.0, 0.0}, {20.0, 12.0}, {5.0, 0.0}, {25.0, 0.0}}) {
      CAPTURE(behind);
      TwoGames games(behind, ahead, 6.0, delay);
      games.Run(8.0);
      const double fair = 0.6 * (behind - ahead); // two cars of one mass
      // Both end as after one hit between two cars, neither pushed twice.
      for (const auto &s : games.side) {
        CHECK(s.pushed >= fair * 0.75);
        CHECK(s.pushed <= fair * 1.5);
        // (Led back, a light touch of the two leaves it to its physics once more:
        // no push of its own, `pushed` says.)
        CHECK(s.copy.freed <= 2);
        CHECK(s.copy.fastest <= ramming::kCatchUp + 0.1);
      }
      CHECK(games.side[0].copy.freed >= 1);
      // Each copy is where its driver says again (a frame's way apart).
      for (int i = 0; i < 2; ++i)
        CHECK(std::abs(games.side[i].copy.at - games.Drawn(1 - i).first) < 0.8);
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
    CHECK(games.side[0].copy.freed == 0);
    CHECK(games.side[1].copy.freed == 0);
  }
}

TEST_CASE("ramming: hit again and again, against a wall, wedged, two at once") {
  const double most = ramming::kCatchUp + 0.1;
  SUBCASE("hit every 3 s, then left alone: back in its place") {
    Street s({Drives(-9, 8), Stands(0)});
    s.Run(9.0, [](double now, Street::Thing &ours) {
      if (std::fmod(now, 3.0) < kStep && now < 7.0)
        ours.speed = 8.0;
    });
    s.things[0].at = -60.0;
    s.things[0].speed = 0.0;
    s.Run(8.0);
    const auto &copy = s.things[1].copy;
    CHECK(copy.freed >= 1);
    CHECK(copy.phase == Phase::Held);
    CHECK(copy.at == 0.0);
    CHECK(copy.fastest <= most);
  }
  SUBCASE("a wall behind it, our car left against it: it waits, then goes home") {
    Street s({Drives(-12, 10), Stands(0), {.at = 6, .wall = true}});
    s.Run(10.0);
    CHECK(s.things[1].copy.freed == 1);
    CHECK(s.things[1].copy.at <= 1.1);
    CHECK(s.things[1].copy.fastest <= most);
    s.Run(10.0, [](double, Street::Thing &ours) { ours.speed = -4.0; });
    CHECK(s.things[1].copy.at == 0.0);
  }
  SUBCASE("our car stands in its place: it waits beside, never pressed into it") {
    Street s({Drives(-9, 8), Stands(0)});
    s.Run(12.0, [](double now, Street::Thing &ours) {
      if (now < 0.6)
        ours.speed = 9.0;
      else if (now > 1.0)
        ours.speed = std::clamp(-2.0 * ours.at, -3.0, 3.0);
    });
    const auto &copy = s.things[1].copy;
    CHECK(copy.put == 0);
    CHECK(std::abs(copy.at) >= kLength - 0.1);
    CHECK(copy.fastest <= most);
    CHECK(std::abs(s.things[0].at) < 0.5); // nor ours by it
    s.Run(10.0, [](double, Street::Thing &ours) { ours.speed = -4.0; });
    CHECK(copy.at == 0.0);
  }
  SUBCASE("wedged between our car and a parked one") {
    Street s({Drives(-9, 8), Stands(0), Drives(5.2, 0)});
    s.Run(12.0);
    CHECK(s.things[1].copy.freed <= 2);
    CHECK(s.things[1].copy.fastest <= most);
    CHECK(std::abs(s.things[2].speed) < 6.0);
  }
  SUBCASE("knocked into another copy: only our car's touch frees one") {
    Street s({Drives(-9, 10), Stands(0), Stands(6)});
    s.Run(12.0);
    CHECK(s.things[1].copy.freed == 1);
    CHECK(s.things[1].copy.fastest <= most);
    CHECK(s.things[2].copy.freed == 0);
    CHECK(s.things[2].copy.at == 6.0);
  }
  SUBCASE("one that never stops, back and forth through our standing car") {
    // The mock's (--drive-through): 25 m each way at 12 m/s.
    Street s({Drives(0, 0),
              {.word =
                   [](double now) {
                     const double p = std::fmod(now * 0.12, 1.0);
                     return p < 0.5 ? std::pair{-25.0 + 100.0 * p, 12.0}
                                    : std::pair{75.0 - 100.0 * p, -12.0};
                   },
               .copy = {.drag = 6.0}}});
    s.Run(25.0, [](double, Street::Thing &ours) { ours.at = ours.speed = 0.0; });
    CHECK(s.things[1].copy.fastest <= most);
    CHECK(s.things[1].copy.freed <= 8); // one a pass, about
  }
  SUBCASE("it brakes before our car: no touch, never free") {
    Street s({Drives(3.5, 0),
              {.word =
                   [](double now) {
                     return now < 1.4 ? std::pair{-25.0 + 12.0 * now, 12.0} : std::pair{-8.2, 0.0};
                   },
               .copy = {.drag = 6.0}}});
    s.Run(6.0);
    CHECK(s.things[1].copy.freed == 0);
    CHECK(s.things[1].copy.phase == Phase::Held);
  }
}

namespace {
// Our car at `speed` into a copy that stands, both 1.5 t, as the engine does it
// at `step`: a touch gives both their share, and is told `late` frames after.
// The script puts a copy that is not left to itself back on its place, at rest.
double After(double speed, double step, int late, bool before) {
  double at = -12.0, theirs = 0.0, their = 0.0;
  Phase phase = Phase::Held;
  double since = 0.0;
  bool hit = false;
  std::deque<double> told(static_cast<std::size_t>(late), 0.0);
  for (double t = 0.0; t < 2.5; t += step) {
    // The script's tick.
    const auto ours = On(at, speed), it = On(0.0, 0.0);
    const bool rams = ramming::Rams(ours, it);
    const double touch = told.front();
    told.pop_front();
    const auto then = ramming::Next(phase, {.rams = rams,
                                            .soon = before && rams && ramming::Soon(ours, it),
                                            .hit = hit,
                                            .touch = static_cast<float>(touch),
                                            .since = static_cast<float>(since),
                                            .gap = static_cast<float>(std::abs(theirs)),
                                            .speed = static_cast<float>(std::abs(their)),
                                            .seen = true});
    const auto next = static_cast<Phase>(then);
    const bool touched = touch >= ramming::kHit || (phase == Phase::Free && touch > 0.0);
    if (next != phase || (next == Phase::Loose && rams) || (touched && !hit))
      since = 0.0;
    hit = next == Phase::Free && (hit || touched);
    phase = next;
    since += step;
    if (phase == Phase::Held || phase == Phase::Loose)
      theirs = their = 0.0;
    // The engine's step.
    double gave = 0.0;
    if (theirs - at < kLength && speed > their) {
      const double meets = (speed - their) * kBounce;
      const bool wall = phase == Phase::Held;
      gave = wall ? 0.0 : meets / 2.0;
      speed -= wall ? meets : meets / 2.0;
      their += gave;
    }
    told.push_back(gave);
    at += speed * step;
    theirs += their * step;
    if (hit && since > 0.3)
      return speed;
  }
  return speed;
}
} // namespace

TEST_CASE("ramming: a copy hit at 10 m/s is no wall, however late the touch is told") {
  // Two of the game's own cars: 9.6 to 5.1 m/s (wheels-shove-own). Told at
  // once, or three frames late at 30 frames a second.
  for (const double step : {1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0})
    for (const int late : {1, 2, 3}) {
      CAPTURE(step);
      CAPTURE(late);
      const double left = After(9.9, step, late, true);
      CHECK(left > 3.0);
      CHECK(left < 6.5);
    }
  // Left to itself by the touch's report alone: our car stops dead, as in game.
  CHECK(After(9.9, 1.0 / 30.0, 3, false) < 1.6);
}

namespace {
// A copy driven past or at our car, as the script runs one, at 30 frames a
// second: how far it falls behind its driver's word at most, how often it is
// let go, and put there by a jump.
struct Pass {
  float behind{};
  int freed{}, jumps{};
  bool rammed{};
};
Pass Drive(Body ours, Body word, float seconds) {
  constexpr float kFrame = 1.f / 30.f;
  Pass out;
  auto it = word;
  Phase phase = Phase::Held;
  float since = 0.f;
  for (float t = 0.f; t < seconds; t += kFrame) {
    ours.at.x += ours.velocity.x * kFrame;
    ours.at.y += ours.velocity.y * kFrame;
    word.at.x += word.velocity.x * kFrame;
    word.at.y += word.velocity.y * kFrame;
    const bool rams = ramming::Rams(ours, word);
    out.rammed |= rams;
    const float gap = std::hypot(word.at.x - it.at.x, word.at.y - it.at.y);
    out.behind = std::max(out.behind, phase == Phase::Held ? 0.f : gap);
    const auto then = ramming::Next(phase, {.rams = rams,
                                            .soon = rams && ramming::Soon(ours, word),
                                            .bike = word.bike,
                                            .since = since,
                                            .gap = gap,
                                            .clear = true,
                                            .seen = true});
    out.jumps += then == ramming::Then::Put;
    const auto next = then == ramming::Then::Put ? Phase::Held : static_cast<Phase>(then);
    if (next != phase || (next == Phase::Loose && rams))
      since = 0.f;
    out.freed += next == Phase::Free && phase != Phase::Free;
    phase = next;
    since += kFrame;
    if (phase == Phase::Held) {
      it.at = word.at;
    } else if (phase == Phase::Free) { // rolling, at three quarters of its speed (the log's)
      it.at.x += word.velocity.x * 0.75f * kFrame;
      it.at.y += word.velocity.y * 0.75f * kFrame;
    } else {
      it.at = ramming::Toward(it, word.at, word.velocity, &ours, phase == Phase::Back, kFrame);
    }
  }
  return out;
}
} // namespace

TEST_CASE("ramming: a bike that rides past our standing car keeps its way") {
  const auto ours = Car(0, 0, 0);
  // Its box 0.45 m each side, ours 1.05: from a hand's breadth to a metre off.
  for (const float x : {1.55f, 1.6f, 1.8f, 2.0f, 2.5f}) {
    CAPTURE(x);
    auto bike = Car(x, -20, 12);
    bike.bike = true;
    const auto pass = Drive(ours, bike, 4.f);
    CHECK_FALSE(pass.rammed);
    CHECK(pass.freed == 0);
    CHECK(pass.jumps == 0);
    CHECK(pass.behind == 0.f);
    // A car taken for it, as before: it was.
    bike.bike = false;
    if (x < 2.f)
      CHECK(Drive(ours, bike, 4.f).rammed);
  }
  // At it: let go before the touch, as ours into it.
  auto at = Car(0, -20, 12);
  at.bike = true;
  CHECK(Drive(ours, at, 1.2f).rammed);
  CHECK(Drive(ours, at, 1.5f).freed == 1);
  // Ours into it, standing: let go before the touch.
  auto stands = Car(0, 20, 0);
  stands.bike = true;
  CHECK(Drive(Car(0, 0, 12), stands, 1.4f).freed == 1);
}

TEST_CASE("ramming: a bike that grazes our standing car's box is not let go") {
  // 0.05 to 0.15 m of the boxes' widths. Our car a little askew too.
  for (const float x : {1.35f, 1.45f, -1.35f})
    for (const float yaw : {0.f, 3.f, -4.f}) {
      CAPTURE(x);
      CAPTURE(yaw);
      auto bike = Car(x, -20, 12);
      bike.bike = true;
      auto ours = Car(0, 0, 0);
      ours.yaw = yaw;
      const auto pass = Drive(ours, bike, 4.f);
      CHECK(pass.freed == 0);
      CHECK(pass.jumps == 0);
    }
  // Into our nose, half a metre off the middle: it is.
  auto at = Car(0.5f, -20, 12);
  at.bike = true;
  CHECK(Drive(Car(0, 0, 0), at, 1.5f).freed == 1);
}

TEST_CASE("ramming: led back, a copy never presses into our car") {
  // Two cars nose to tail touch at 5.8 m between their middles, 0.8 m before the
  // two boxes do. Led back from there the copy threw ours: 1.6 m/s to 10 in a
  // frame (pair-cars-touch), 5.8 to 21.5 (pair-cars-ram, 2026-12-29).
  struct Case {
    float ours, their, apart, off;
  };
  for (const auto &c : {Case{1.62f, 2.61f, 5.89f, 0.65f}, Case{5.84f, 6.40f, 5.83f, 0.31f},
                        Case{0.f, 0.f, 5.85f, 0.65f}}) {
    CAPTURE(c.ours);
    constexpr float kFrame = 1.f / 30.f;
    Body ours{.at = {0, c.apart, 0}, .velocity = {0, c.ours, 0}};
    Body it{.at = {0, 0, 0}};
    float word = c.off, least = c.apart;
    for (int i = 0; i < 30; ++i) {
      word += c.their * kFrame;
      it.at = ramming::Toward(it, {0, word, 0}, {0, c.their, 0}, &ours, true, kFrame);
      ours.at.y += c.ours * kFrame; // (the same step moves ours)
      least = std::min(least, ours.at.y - it.at.y);
    }
    CHECK(least > 5.79f);
  }
  // 2.6 and 4 m off in our sight: there within three seconds, no jump. Past our
  // car's side too, not stopped at it.
  for (const float off : {2.59f, 3.95f}) {
    Body it{.at = {0, 0, 0}};
    const Body ours{.at = {0, -9, 0}};
    for (int i = 0; i < 90; ++i)
      it.at = ramming::Toward(it, {0, off, 0}, {}, &ours, true, 1.f / 30.f);
    CHECK(it.at.y == doctest::Approx(off).epsilon(0.05));
  }
}

TEST_CASE("ramming: led back behind our rolling car, a copy never gets into it") {
  // pair-cars-ram, 2026-12-29: led back 0.77, 1.14 and 1.96 m off a word that was
  // inside our car by the bodies, ours was thrown at 14.5 to 20.5 m/s 0.3 to 0.8 s
  // later. The engine carries a body it is given a place on by about a third of its
  // speed over the step (freed at 8.0 m/s and ahead, its word going 10.6).
  struct Case {
    float ours, their, apart, off;
  };
  constexpr float kFrame = 1.f / 30.f;
  for (const auto &c : {Case{3.34f, 3.1f, 5.81f, 0.77f}, Case{4.2f, 4.3f, 5.79f, 1.14f},
                        Case{3.5f, 3.4f, 5.80f, 1.96f}}) {
    CAPTURE(c.off);
    Body ours{.at = {0, c.apart, 0}, .velocity = {0, c.ours, 0}};
    Body it{.at = {0, 0, 0}, .velocity = {0, c.ours - 0.3f, 0}};
    float word = c.off, least = c.apart;
    for (int i = 0; i < 60; ++i) {
      word += c.their * kFrame;
      const proto::Vec3 said{0, word, 0}, their{0, c.their, 0};
      float went = 0.f;
      if (ramming::Presses(it, said, their, ours, kFrame)) { // its physics' own
        it.velocity.y *= 0.99f;                              // rolling
        went = it.velocity.y * kFrame;
      } else {
        const auto to = ramming::Toward(it, said, their, &ours, true, kFrame);
        it.velocity.y = (to.y - it.at.y) / kFrame;
        went = it.velocity.y * kFrame * 1.35f;
      }
      it.at.y += went;
      ours.at.y += c.ours * kFrame;
      least = std::min(least, ours.at.y - it.at.y);
    }
    CHECK(least > c.apart - 0.03f);
  }
}

TEST_CASE("ramming: a slow car that comes at ours touches it with its weight, not held") {
  // pair-cars-touch, 2026-12-29: 4.4 m/s, then 2.6, held at the touch: ours was given
  // 6.1 m/s. The bodies touch at 5.8 m between their middles.
  for (const float speed : {0.8f, 1.5f, 2.6f, 3.5f, 4.4f, 9.f}) {
    CAPTURE(speed);
    const auto ours = Car(0, 0, 0);
    auto word = Car(0, -9, speed);
    Phase phase = Phase::Held;
    float since = 0.f;
    while (word.at.y < -5.8f) {
      word.at.y += speed / 30.f;
      const bool rams = ramming::Rams(ours, word);
      ramming::Now now{
          .rams = rams, .soon = rams && ramming::Soon(ours, word), .since = since, .seen = true};
      now.comes = ramming::Comes(ours, word);
      const auto next = static_cast<Phase>(ramming::Next(phase, now));
      since = next == phase ? since + 1.f / 30.f : 0.f;
      phase = next;
    }
    CHECK(phase == Phase::Free);
  }
}

TEST_CASE("ramming: only one that comes at ours slowly is let go for it") {
  const auto ours = Car(0, 0, 0);
  // Standing against it, going by, going off, a bike (it would fall), a ram's speed.
  CHECK_FALSE(ramming::Comes(ours, Car(0, -5.8f, 0)));
  CHECK_FALSE(ramming::Comes(ours, Car(2.2f, -2, 4)));
  CHECK_FALSE(ramming::Comes(ours, Car(1.8f, -6, 4)));
  CHECK_FALSE(ramming::Comes(ours, Car(0, -5.8f, -2)));
  CHECK_FALSE(ramming::Comes(Car(0, 0, -2), Car(0, -5.8f, 0)));
  CHECK_FALSE(ramming::Comes(ours, Car(0, -6, 8)));
  auto bike = Car(0, -4.2f, 2);
  bike.bike = true;
  CHECK_FALSE(ramming::Comes(ours, bike));
  CHECK(ramming::Comes(ours, Car(0, -5.9f, 1)));
}

TEST_CASE("ramming: two cars that pass 0.2 m apart at 15 m/s each pass") {
  const auto pass = Drive(Car(0, -30, 15), Car(2.3f, 30, 15, 180), 4.f);
  CHECK_FALSE(pass.rammed);
  CHECK(pass.freed == 0);
  CHECK(pass.jumps == 0);
  // Taking a corner of it is no miss.
  CHECK(Drive(Car(0, -30, 15), Car(2.0f, 30, 15, 180), 2.f).rammed);
  // Freed for a touch that does not come (it steers off): back on its way
  // without a jump, a little behind for a moment.
  auto word = Car(0.f, 6.f, 8.f);
  Body it = word;
  it.at.y -= 0.9f;
  const Body ours{.at = {0, -9, 0}};
  for (int i = 0; i < 40; ++i) {
    word.at.y += 8.f / 30.f;
    it.at = ramming::Toward(it, word.at, word.velocity, &ours, true, 1.f / 30.f);
  }
  CHECK(std::abs(word.at.y - it.at.y) < 0.05f);
}

namespace {
// Our car stands, a partner's copy comes at 9.4 m/s and its driver's word slows
// to 3.9 as that car hits ours on its own game. What ours leaves at. A copy put
// on its place each frame is put into ours, which leaves it by the whole depth
// in a step; one left to itself shares its speed with it, once.
double Rammed(int late, double told) {
  constexpr double step = 1.0 / 30.0;
  double ours = 0.0, speed = 0.0, word = -12.0, copy = -12.0, fast = 9.4, own = 9.4;
  Phase phase = Phase::Held;
  double since = 0.0;
  bool hit = false;
  std::deque<double> tells(static_cast<std::size_t>(late), 0.0);
  for (double t = 0.0; t < 1.6; t += step) {
    fast = word > -kLength ? 3.9 : 9.4;
    word += fast * step;
    const auto our = On(ours, speed), it = On(word, fast);
    const bool rams = ramming::Rams(our, it);
    const double touch = tells.front();
    tells.pop_front();
    const auto next =
        static_cast<Phase>(ramming::Next(phase, {.rams = rams,
                                                 .soon = rams && ramming::Soon(our, it),
                                                 .hit = hit,
                                                 .touch = static_cast<float>(touch),
                                                 .since = static_cast<float>(since),
                                                 .gap = static_cast<float>(std::abs(word - copy)),
                                                 .speed = static_cast<float>(own),
                                                 .seen = true}));
    if (next != phase || (next == Phase::Loose && rams))
      since = 0.0;
    hit = next == Phase::Free && (hit || touch > 0.0);
    phase = next;
    since += step;
    if (hit && since > 0.3)
      return speed;
    double gave = 0.0;
    if (phase == Phase::Free) {
      copy += own * step;
      if (ours - copy < kLength && own > speed) {
        gave = (own - speed) * kBounce / 2.0;
        own -= gave;
        speed += gave;
      }
    } else {
      copy = word;
      own = fast;
      if (const double deep = copy + kLength - ours; deep > 0.0) {
        gave = std::max(0.0, deep / step - speed);
        speed += gave;
      }
    }
    tells.push_back(gave > 0.0 ? told : 0.0);
    ours += speed * step;
  }
  return speed;
}
} // namespace

TEST_CASE("ramming: our standing car takes a rammer's share, never more than it came at") {
  // Told weakly, late, or not at all (pair-cars-ram, 2026-12-29: 9.4 m/s came,
  // 0.91 was told, ours left at 14.7; the copy on the rammer's screen at 5.5).
  for (const int late : {1, 2, 3})
    for (const double told : {0.91, 6.28}) {
      CAPTURE(late);
      CAPTURE(told);
      const double left = Rammed(late, told);
      CHECK(left > 3.5);
      CHECK(left < 7.0);
    }
  // Still loose as they touch (a long frame): a weak touch lets it go.
  CHECK(ramming::Next(Phase::Loose, {.rams = true, .touch = 0.91f}) == ramming::Then::Free);
  CHECK(ramming::Next(Phase::Loose, {.touch = 0.91f}) == ramming::Then::Loose);
}

TEST_CASE("ramming: a car of ours at a standing one, as the six good hits, is let go in time") {
  for (const float speed : {8.7f, 10.1f, 8.05f, 10.7f, 10.2f, 7.8f}) {
    CAPTURE(speed);
    // Nose on its side, as wheels-shove: 8.45 m of way (to a moment after the
    // touch: nothing here stops our car, it would meet it again inside it).
    CHECK(Drive(Car(0, -12, speed), Car(0, 0, 0, 90), 8.45f / speed + 0.1f).freed == 1);
    CHECK(Drive(Car(0, -12, speed), Car(0, 0, 0, 90), 8.45f / speed - 0.2f).freed == 0);
  }
}

TEST_CASE("ramming: our car's own jolt is a hit the engine did not tell") {
  constexpr float kFrame = 1.f / 30.f;
  // The hits of 2026-12-28: told as 0.94 and 1.18 m/s, and not at all.
  CHECK(ramming::Jolt(9.52f, 4.82f, kFrame) == doctest::Approx(4.7f));
  CHECK(ramming::Jolt(8.33f, 5.40f, kFrame) == doctest::Approx(2.93f));
  // Full brakes, at 30 frames a second and at 10; driving on; speeding up.
  CHECK(ramming::Jolt(9.0f, 9.0f - 12.5f * kFrame, kFrame) == 0.f);
  CHECK(ramming::Jolt(9.0f, 7.75f, 0.1f) == 0.f);
  CHECK(ramming::Jolt(9.0f, 8.9f, kFrame) == 0.f);
  // Ours, standing, is given 4.4 m/s: no engine does that.
  CHECK(ramming::Jolt(0.0f, 4.39f, kFrame) == doctest::Approx(4.39f));
  CHECK(ramming::Jolt(5.0f, 5.33f, kFrame) == 0.f);
  // At 120 frames a second a hit is as hard; nothing read is none.
  CHECK(ramming::Jolt(8.33f, 5.40f, 1.f / 120.f) > 2.f);
  CHECK(ramming::Jolt(std::nanf(""), 5.f, kFrame) == 0.f);
  CHECK(ramming::Jolt(9.f, 5.f, 0.f) == 0.f);
}
