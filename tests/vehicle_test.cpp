#include "tandem/endpoint.hpp"
#include "tandem/host_clock.hpp"
#include "tandem/vehicle.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <vector>

using namespace tandem;

namespace {
proto::VehicleState At(std::uint32_t seq, std::uint64_t timeUs, float x, float vx = 0.f) {
  return {.seq = seq, .timeUs = timeUs, .position = {x, 0.f, 0.f}, .velocity = {vx, 0.f, 0.f}};
}
} // namespace

TEST_CASE("a car's draw says what it drew from (the ride record)") {
  using Branch = sync::VehicleTrack::Branch;
  sync::VehicleTrack track;
  track.Push(At(1, 1'000'000, 0.f, 10.f));
  track.Push(At(2, 1'100'000, 1.f, 10.f));
  track.Push(At(3, 1'200'000, 2.f, 10.f));

  track.At(900'000);
  CHECK(track.LastTrace().branch == Branch::First);
  CHECK(track.LastTrace().ahead == 3);

  track.At(1'150'000);
  const auto &between = track.LastTrace();
  CHECK(between.branch == Branch::Cubic);
  CHECK(between.renderUs == 1'150'000);
  CHECK(between.newestUs == 1'200'000);
  CHECK(between.ahead == 1);
  CHECK(between.offsetM == 0.f);

  track.At(1'300'000);
  CHECK(track.LastTrace().branch == Branch::Along);
  CHECK(track.LastTrace().ahead == 0);

  track.At(2'000'000);
  CHECK(track.LastTrace().branch == Branch::Held);

  // A state that disagrees with the motion (a teleport): the chord.
  track.Push(At(4, 2'100'000, 50.f, 10.f));
  track.At(2'050'000);
  CHECK(track.LastTrace().branch == Branch::Chord);
}

TEST_CASE("a car is drawn between its states, then along its velocity, then held") {
  sync::VehicleTrack track;
  CHECK_FALSE(track.At(0).valid);
  track.Push(At(1, 1'000'000, 0.f, 10.f));
  track.Push(At(2, 1'100'000, 1.f, 10.f));
  track.Push(At(1, 1'000'000, 0.f)); // late: dropped

  auto view = track.At(1'050'000);
  REQUIRE(view.valid);
  CHECK(view.position.x == doctest::Approx(0.5f));
  CHECK_FALSE(view.extrapolated);

  view = track.At(1'300'000); // 200 ms past the newest, at 10 m/s
  CHECK(view.extrapolated);
  CHECK(view.position.x == doctest::Approx(3.f));

  view = track.At(5'000'000); // long gone: held 500 ms ahead
  CHECK(view.position.x == doctest::Approx(6.f));
  CHECK(view.velocity.x == 0.f);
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
  CHECK(view.position.x == doctest::Approx(3.f));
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

namespace {
// A shared LCG: the same draws on every standard library.
struct Lcg {
  std::uint64_t state;
  double Next() {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return static_cast<double>(state >> 11) / 9007199254740992.0;
  }
  double In(double lo, double hi) { return lo + (hi - lo) * Next(); }
};

struct Shake {
  double worst{}, rms{}; // the drawn speed's change from frame to frame, m/s
};

// A car at about 14 m/s, its driver's game at 30 fps and the passenger's at
// 60 (each frame's step uneven, ±20 %), both reading their clock 0 to
// `lateMs` after their frame began. Stamped and drawn either with the
// clock as read (`atCall`: 0.4.0) or with the frame's moment. The car
// drawn with 0.4.0's drawing (VehicleTrack), 100 ms behind, its states 20
// to 40 ms on the way.
Shake DrawnSpeed(bool atCall, double lateMs) {
  Lcg rng{11};
  const auto speed = [](double t) { return 14.0 + 0.5 * std::sin(0.7 * t); };
  // The driver's frames: its world moved by each step.
  struct Sent {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Sent> sent;
  clock::FrameMoment driverMoment;
  double engine = 1.0, x = 0.0;
  std::uint32_t seq = 0;
  double ledHere = 0.0; // the step that led to this frame (none to the first)
  while (engine < 21.0) {
    const auto readUs = static_cast<std::uint64_t>((engine + rng.In(0, lateMs) / 1e3) * 1e6);
    const auto stamp =
        atCall ? readUs : driverMoment.Frame(static_cast<std::uint64_t>(ledHere * 1e6), readUs);
    const double step = rng.In(0.8, 1.2) / 30;
    ledHere = step;
    proto::VehicleState state{.seq = ++seq,
                              .timeUs = stamp,
                              .position = {static_cast<float>(x), 0.f, 0.f},
                              .velocity = {static_cast<float>(speed(engine)), 0.f, 0.f}};
    sent.push_back({readUs + static_cast<std::uint64_t>(rng.In(20'000, 40'000)), state});
    x += speed(engine) * step;
    engine += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::VehicleTrack track;
  clock::FrameMoment passengerMoment;
  std::size_t heard = 0;
  double frame = 3.0, lastX = 0.0, lastSpeed = 0.0, sum = 0.0;
  int frames = 0;
  Shake shake;
  double step = 1.0 / 60;
  while (frame < 19.0) {
    const auto readUs = static_cast<std::uint64_t>((frame + rng.In(0, lateMs) / 1e3) * 1e6);
    while (heard < sent.size() && sent[heard].arrivalUs <= readUs)
      track.Push(sent[heard++].state);
    const auto local =
        atCall ? readUs : passengerMoment.Frame(static_cast<std::uint64_t>(step * 1e6), readUs);
    const auto view = track.Draw(local, local - 100'000);
    const double drawnSpeed = (view.position.x - lastX) / step;
    if (frames >= 2) {
      const double change = std::abs(drawnSpeed - lastSpeed);
      shake.worst = std::max(shake.worst, change);
      sum += change * change;
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    step = rng.In(0.8, 1.2) / 60;
    frame += step;
  }
  shake.rms = std::sqrt(sum / (frames - 2));
  return shake;
}
} // namespace

TEST_CASE("a car stamped and drawn at its frames' moments: no shake from a clock read late") {
  // Ride passes on anya (2026-12-23): at steady 33.3 ms frames the copy's
  // speed changed by 1.5 to 3 m/s from frame to frame, a shake along the
  // car. Read at the call, each side's clock is late by however long its
  // frame had run; the car moved by the engine's step.
  for (const double late : {0.0, 4.0, 8.0}) {
    CAPTURE(late);
    const auto read = DrawnSpeed(true, late);
    const auto moment = DrawnSpeed(false, late);
    MESSAGE("clock read 0 to " << late << " ms late: speed change a frame, read at the call rms "
                               << read.rms << " m/s (worst " << read.worst
                               << "), at the frame's moment rms " << moment.rms << " (worst "
                               << moment.worst << ")");
    CHECK(moment.worst < 0.5);
    if (late >= 4.0)
      CHECK(read.worst > 2.0); // 0.4.0's: the shake there was
  }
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
