#include "tandem/endpoint.hpp"
#include "tandem/vehicle.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <limits>
#include <vector>

using namespace tandem;

namespace {
proto::VehicleState At(std::uint32_t seq, std::uint64_t timeUs, float x, float vx = 0.f) {
  return {.seq = seq, .timeUs = timeUs, .position = {x, 0.f, 0.f}, .velocity = {vx, 0.f, 0.f}};
}
} // namespace

TEST_CASE("a car is drawn between its states, then on for a usual gap, then easing down") {
  using Track = sync::VehicleTrack;
  Track track;
  CHECK_FALSE(track.At(0).valid);
  track.Push(At(1, 1'000'000, 0.f, 10.f));
  track.Push(At(2, 1'100'000, 1.f, 10.f));
  track.Push(At(1, 1'000'000, 0.f)); // late: dropped
  // Drawn frame by frame (10 ms): the copy moves on from the last frame.
  sync::VehicleView view;
  std::uint64_t next = 1'000'000;
  const auto drawTo = [&](std::uint64_t untilUs) {
    for (; next <= untilUs; next += 10'000)
      view = track.At(next);
  };
  drawTo(1'050'000);
  REQUIRE(view.valid);
  CHECK(view.position.x == doctest::Approx(0.5f));
  CHECK_FALSE(view.extrapolated);

  // The usual gap (one of 100 ms measured), on at 10 m/s for 1.5 of it.
  const float gap = Track::kFirstGapS + 0.2f * (0.1f - Track::kFirstGapS);
  const float carry = Track::kCarryGaps * gap;
  drawTo(1'160'000); // 60 ms past the newest: on at its speed
  CHECK(view.extrapolated);
  CHECK(view.position.x == doctest::Approx(1.6f).epsilon(0.002));
  CHECK(view.velocity.x == doctest::Approx(10.f).epsilon(0.002));

  drawTo(1'300'000); // 200 ms past: easing down since `carry`
  const float easing = 0.2f - carry;
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * 0.2f - 0.5f * Track::kEaseAccel * easing * easing)
            .epsilon(0.01));
  CHECK(view.velocity.x == doctest::Approx(10.f - Track::kEaseAccel * easing).epsilon(0.01));

  drawTo(4'000'000); // long gone: it stands, where easing down took it
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * carry + 100.f / (2.f * Track::kEaseAccel)).epsilon(0.01));
  CHECK(view.velocity.x == doctest::Approx(0.f));
}

TEST_CASE("a copy follows a correction at under 1 g, and is put back only metres apart") {
  using Track = sync::VehicleTrack;
  Track track;
  // 15 m/s, states every 33 ms; then 500 ms of the car standing still (the
  // driver's game frozen, its clock running), then on at 15 m/s.
  std::uint32_t seq = 0;
  float x = 0.f;
  std::uint64_t t = 1'000'000;
  // Drawn 100 ms behind: the states up to 100 ms past the moment drawn are
  // heard, as a link has them (a track keeps the newest kMaxSamples).
  std::vector<proto::VehicleState> states;
  std::size_t heard = 0;
  const auto send = [&](float speed, std::uint64_t step) {
    states.push_back(At(++seq, t, x, 15.f));
    x += speed * static_cast<float>(step) / 1e6f;
    t += step;
  };
  const auto hear = [&](std::uint64_t us) {
    while (heard < states.size() && states[heard].timeUs <= us + 100'000)
      track.Push(states[heard++]);
  };
  for (int i = 0; i < 30; ++i)
    send(15.f, 33'000);
  send(0.f, 500'000); // frozen
  for (int i = 0; i < 90; ++i)
    send(15.f, 33'000);
  float lastV = 15.f, worst = 0.f, farthest = 0.f;
  bool first = true;
  for (std::uint64_t us = 1'200'000; us < t - 100'000; us += 16'000) {
    hear(us);
    const auto view = track.At(us);
    REQUIRE(view.valid);
    if (!first)
      worst = std::max(worst, std::abs(view.velocity.x - lastV) / 0.016f);
    first = false;
    lastV = view.velocity.x;
    farthest = std::max(farthest, std::abs(view.position.x - track.ReferenceAt(us).position.x));
  }
  CHECK(worst < Track::kCorrectAccel + 0.5f); // no jolt: under 1 g
  CHECK(farthest > 1.f);                      // eased, not put back
  CHECK(farthest < Track::kSnapM);
  // Metres apart (a teleport): put there.
  track.Push(At(++seq, t, x + 100.f, 15.f));
  track.Push(At(++seq, t + 33'000, x + 100.5f, 15.f));
  const auto view = track.At(t + 20'000);
  CHECK(view.position.x == doctest::Approx(track.ReferenceAt(t + 20'000).position.x));
}

TEST_CASE("a copy moves no faster than our world: a short world step, a world paused") {
  using Track = sync::VehicleTrack;
  Track track;
  // 15 m/s, states every 33 ms, drawn every 16 ms 100 ms behind (the states
  // up to 100 ms past the moment drawn heard; a track keeps kMaxSamples).
  std::uint64_t t = 1'000'000;
  std::vector<proto::VehicleState> states;
  for (std::uint32_t seq = 1; seq <= 150; ++seq, t += 33'000)
    states.push_back(At(seq, t, 15.f * static_cast<float>(t - 1'000'000) / 1e6f, 15.f));
  std::size_t heard = 0;
  const auto at = [&](std::uint64_t us, float step) {
    while (heard < states.size() && states[heard].timeUs <= us + 100'000)
      track.Push(states[heard++]);
    return track.At(us, step);
  };
  std::uint64_t us = 1'100'000;
  for (; us < 1'500'000; us += 16'000)
    at(us, 0.016f);
  // A frame 377 ms long in real time whose world moved 33 ms: the copy goes
  // 33 ms on at 15 m/s (and its slack), not the 0.1 s a frame may move, nor
  // 377 ms.
  const float before = at(us, 0.016f).position.x;
  us += 377'000;
  const auto hitch = at(us, 0.033f);
  CHECK(hitch.position.x - before ==
        doctest::Approx(15.f * Track::kWorldSlack * 0.033f).epsilon(0.05));
  CHECK(hitch.velocity.x == doctest::Approx(15.f).epsilon(0.02)); // no change of speed
  // Paused (a world step of 0): it stays.
  us += 16'000;
  const auto paused = at(us, 0.f);
  CHECK(paused.position.x == hitch.position.x);
  // Then it catches up on the states at under 1 g, forward.
  float lastV = paused.velocity.x, worst = 0.f;
  for (us += 16'000; us < t - 100'000; us += 16'000) {
    const auto view = at(us, 0.016f);
    worst = std::max(worst, std::abs(view.velocity.x - lastV) / 0.016f);
    CHECK(view.velocity.x > 13.f); // caught up going on, never held back
    lastV = view.velocity.x;
  }
  CHECK(worst < Track::kCorrectAccel + 0.5f);
  CHECK(at(us, 0.016f).position.x ==
        doctest::Approx(track.ReferenceAt(us).position.x).epsilon(0.001));
}

TEST_CASE("a state no car can be in is dropped: not finite, or beyond any world") {
  sync::VehicleTrack track;
  const float nan = std::numeric_limits<float>::quiet_NaN();
  const float inf = std::numeric_limits<float>::infinity();
  track.Push(At(1, 1'000'000, nan));
  CHECK(track.Empty());
  track.Push(At(2, 1'000'000, 0.f, inf));
  CHECK(track.Empty());
  track.Push(At(3, 1'000'000, 2.0e6f));
  CHECK(track.Empty());
  auto turned = At(4, 1'000'000, 0.f);
  turned.orientation.r = nan;
  track.Push(turned);
  CHECK(track.Empty());
  CHECK_FALSE(track.At(1'000'000).valid);
  // One among good ones: the car goes on along its last good state.
  track.Push(At(5, 1'000'000, 1.f, 10.f));
  track.Push(At(6, 1'100'000, nan, 10.f));
  const auto view = track.At(1'200'000);
  REQUIRE(view.valid);
  CHECK(view.extrapolated);
  // 200 ms past it: on for 1.5 usual gaps, then easing down.
  using Track = sync::VehicleTrack;
  const float carry = Track::kCarryGaps * Track::kFirstGapS, easing = 0.2f - carry;
  CHECK(view.position.x ==
        doctest::Approx(1.f + 10.f * 0.2f - 0.5f * Track::kEaseAccel * easing * easing));
}

TEST_CASE("the moment a car is drawn at spreads a step of the clock over frames") {
  sync::RenderClock clock;
  constexpr std::uint64_t kFrame = 33'333;
  std::uint64_t local = 5'000'000, target = 1'000'000;
  CHECK(clock.At(local, target) == target);
  // A steady clock: the moment follows it exactly.
  for (int i = 0; i < 10; ++i) {
    local += kFrame;
    target += kFrame;
    CHECK(clock.At(local, target) == target);
  }
  // The estimate steps 20 ms ahead: never more than a tenth of a frame more
  // per frame, always forward, and caught up within 7 frames.
  target += 20'000;
  std::uint64_t last = clock.At(local, target);
  int frames = 0;
  while (last + 1 < target && frames < 100) {
    local += kFrame;
    target += kFrame;
    const auto now = clock.At(local, target);
    CHECK(now > last);
    CHECK(now - last <= kFrame + kFrame / 10 + 1);
    last = now;
    ++frames;
  }
  CHECK(frames <= 7);
  // A jump (a loading screen, a new clock): taken at once.
  target += 2'000'000;
  local += kFrame;
  CHECK(clock.At(local, target) == target);
}

TEST_CASE("where a player sits reaches a late joiner") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41901, error);
  REQUIRE_MESSAGE(host, error);
  host->SetLocalSeat({.vehicle = 77, .seat = 5});
  auto late = Endpoint::Join({"late"}, "127.0.0.1", 41901, error);
  REQUIRE_MESSAGE(late, error);
  std::optional<proto::Seat> seat;
  for (int i = 0; i < 400 && !seat; ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : late->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::RemoteSeat>(&event))
        seat = s->seat;
  }
  REQUIRE(seat);
  CHECK(seat->vehicle == 77);
  CHECK(seat->owner == 1); // the host drives its own car
}

TEST_CASE("the host's world reaches guests, late joiners included; a guest cannot set it") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41902, error);
  REQUIRE_MESSAGE(host, error);
  host->SetWorld({.gameTimeSeconds = 64800, .weather = 99});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", 41902, error);
  REQUIRE_MESSAGE(guest, error);
  std::optional<proto::World> world;
  bool hostHeard = false;
  for (int i = 0; i < 400 && !world; ++i) {
    for (const auto &event : host->Update(std::chrono::milliseconds(1)))
      hostHeard |= std::holds_alternative<events::HostWorld>(event);
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *w = std::get_if<events::HostWorld>(&event))
        world = w->world;
  }
  REQUIRE(world);
  CHECK(world->gameTimeSeconds == 64800);
  CHECK(world->weather == 99);
  guest->SetWorld({.gameTimeSeconds = 1}); // ignored: guests follow
  for (int i = 0; i < 50; ++i) {
    guest->Update(std::chrono::milliseconds(1));
    for (const auto &event : host->Update(std::chrono::milliseconds(1)))
      hostHeard |= std::holds_alternative<events::HostWorld>(event);
  }
  CHECK_FALSE(hostHeard);
}

TEST_CASE("a late joiner gets the host's NPCs where they are now, not the gone ones") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 41903, error);
  REQUIRE_MESSAGE(host, error);
  host->SendNpcSpawn({.npc = 1, .record = 10, .position = {0, 0, 0}});
  host->SendNpcSpawn({.npc = 2, .record = 20});
  host->SendNpcStates({.npcs = {{.npc = 1, .position = {5, 0, 0}}}});
  host->SendNpcGone({.npc = 2});
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", 41903, error);
  REQUIRE_MESSAGE(guest, error);
  std::vector<proto::NpcSpawn> spawns;
  for (int i = 0; i < 400 && spawns.empty(); ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::HostNpcSpawn>(&event))
        spawns.push_back(s->spawn);
  }
  for (int i = 0; i < 20; ++i) {
    host->Update(std::chrono::milliseconds(1));
    for (const auto &event : guest->Update(std::chrono::milliseconds(1)))
      if (const auto *s = std::get_if<events::HostNpcSpawn>(&event))
        spawns.push_back(s->spawn);
  }
  REQUIRE(spawns.size() == 1);
  CHECK(spawns[0].npc == 1);
  CHECK(spawns[0].position.x == 5.f);
}
