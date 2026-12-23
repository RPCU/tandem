#include "tandem/endpoint.hpp"
#include "tandem/interpolation.hpp"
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

// When a game reads its clock for a frame: as the call comes (0.4.0: a
// script tick runs anywhere in its frame, 0 to 24 ms after it began on a
// loaded game, riderec-61), or once as the frame begins (Runtime::FrameUs),
// give or take `spreadMs` either way (what runs between our read and the
// engine's own).
enum class Read { AtCall, AtFrame };

struct Ride {
  double driverFps{30}, passengerFps{60};
  double speed{14};  // m/s, give or take 0.5
  double spreadMs{}; // Read::AtFrame
  bool hitch{};      // one 587 ms frame of the passenger's (riderec-61)
  std::uint64_t seed{11};
};

struct Shake {
  double worst{}, rms{}; // the drawn speed's change from frame to frame, m/s
  double afterHitch{};   // metres off the car's place 200 ms back, the frame after the hitch
};

// A car on a road, its driver's and its passenger's frames random (each
// ±30 % of the rate's), its states 20 to 60 ms on the way and one in
// twenty lost. Drawn with 0.4.0's drawing (VehicleTrack) 200 ms behind, so
// that every frame is between two states: what changes the drawn speed
// from frame to frame is the moments alone.
Shake DrawnSpeed(Read read, const Ride &ride) {
  Lcg rng{ride.seed};
  const double v = ride.speed;
  const auto place = [v](double t) { return v * t - 0.5 / 0.7 * std::cos(0.7 * t); };
  const auto speed = [v](double t) { return v + 0.5 * std::sin(0.7 * t); };
  const auto moment = [&](double begun, double step) {
    const double late = read == Read::AtCall ? rng.In(0, std::min(0.024, 0.7 * step))
                                             : rng.In(-ride.spreadMs, ride.spreadMs) / 1e3;
    return static_cast<std::uint64_t>((begun + late) * 1e6);
  };
  struct Sent {
    std::uint64_t arrivalUs;
    proto::VehicleState state;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  // The driver's frames: its car where it is as each begins.
  for (double begun = 1.0; begun < 23.0;) {
    const double step = rng.In(0.7, 1.3) / ride.driverFps;
    const auto stamp = moment(begun, step);
    proto::VehicleState state{.seq = ++seq,
                              .timeUs = stamp,
                              .position = {static_cast<float>(place(begun)), 0.f, 0.f},
                              .velocity = {static_cast<float>(speed(begun)), 0.f, 0.f}};
    const auto transit = static_cast<std::uint64_t>(rng.In(20'000, 60'000));
    if (rng.Next() >= 0.05)
      sent.push_back({static_cast<std::uint64_t>(begun * 1e6) + transit, state});
    begun += step;
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::VehicleTrack track;
  std::size_t heard = 0;
  double lastX = 0.0, lastSpeed = 0.0, sum = 0.0;
  int frames = 0, measured = 0, sinceHitch = 99;
  Shake shake;
  for (double begun = 3.0, step = 1.0 / ride.passengerFps; begun < 21.0;) {
    const auto local = moment(begun, step);
    while (heard < sent.size() && sent[heard].arrivalUs <= local)
      track.Push(sent[heard++].state);
    const auto view = track.Draw(local, local - 200'000);
    const double drawnSpeed = (view.position.x - lastX) / step;
    if (sinceHitch == 0)
      shake.afterHitch = std::abs(view.position.x - place(begun - 0.2));
    if (frames >= 2 && sinceHitch > 1) {
      const double change = std::abs(drawnSpeed - lastSpeed);
      shake.worst = std::max(shake.worst, change);
      sum += change * change;
      ++measured;
    }
    lastX = view.position.x;
    lastSpeed = drawnSpeed;
    ++frames;
    ++sinceHitch;
    step = rng.In(0.7, 1.3) / ride.passengerFps;
    if (ride.hitch && frames == 300) {
      step = 0.587;
      sinceHitch = 0;
    }
    begun += step;
  }
  shake.rms = std::sqrt(sum / measured);
  return shake;
}
} // namespace

TEST_CASE("a car stamped and drawn at its frames' beginnings: no shake from a clock read late") {
  // Ride passes on anya (2026-12-23): the copy's speed changed by 1.5 to 3
  // m/s from frame to frame, a shake along the car. Read at the call, each
  // side's clock is late by however long its frame had run. Read as each
  // frame begins, it is the frame's own time at any rate, in slow motion
  // (the engine's step is not read) and after a hitch.
  for (const double fps : {20.0, 30.0, 60.0, 120.0}) {
    for (const double speed : {5.0, 14.0, 30.0}) {
      CAPTURE(fps);
      CAPTURE(speed);
      const Ride ride{.driverFps = fps, .passengerFps = 140.0 - fps, .speed = speed};
      const auto atCall = DrawnSpeed(Read::AtCall, ride);
      const auto atFrame = DrawnSpeed(Read::AtFrame, ride);
      MESSAGE(fps << " / " << 140.0 - fps << " fps, " << speed
                  << " m/s: speed change a frame read at the call rms " << atCall.rms << " (worst "
                  << atCall.worst << "), as the frame begins rms " << atFrame.rms << " (worst "
                  << atFrame.worst << ")");
      CHECK(atFrame.worst < 0.5);
      if (speed >= 14.0 && fps <= 60.0)
        CHECK(atCall.worst > 2.0); // 0.4.0's: the shake there was
    }
  }
}

TEST_CASE("a car drawn at its frames' beginnings is where it was after our own hitch") {
  // riderec-61: the passenger's 587 ms frame (its world 36.8 ms). The
  // steered moment fell behind and jumped; at the frame's beginning the car
  // is where the driver's was 200 ms before, the frame after. 0.4.0's
  // drawing moves it there in that frame (5.3 m at 9 m/s); #1071's copy
  // moves by our world's step and closes the rest as a car can.
  for (const double fps : {30.0, 60.0, 120.0}) {
    CAPTURE(fps);
    const auto shake = DrawnSpeed(Read::AtFrame, {.passengerFps = fps, .hitch = true});
    CHECK(shake.afterHitch < 0.05);
    CHECK(shake.worst < 0.5);
  }
}

TEST_CASE("a car drawn at its frames' beginnings, our read off the engine's by a spread") {
  // Between our read (RED4ext's Running update) and the engine's own runs
  // what the other plugins do and the loop's own work: each frame's moment
  // off by up to `spreadMs`. With 0.4.0's drawing the speed changes by
  // about speed x 2 spread / step from frame to frame (the rows of the first
  // ride with this build give the spread; #1071's copy moves by our world's
  // step and takes a moment's error at 8 m/s^2 at most).
  for (const double fps : {60.0, 120.0}) {
    for (const double spread : {0.1, 0.25, 1.0}) {
      CAPTURE(fps);
      CAPTURE(spread);
      const auto shake = DrawnSpeed(
          Read::AtFrame, {.driverFps = 30, .passengerFps = fps, .speed = 14, .spreadMs = spread});
      MESSAGE(fps << " fps, our read off by up to " << spread << " ms: speed change a frame rms "
                  << shake.rms << " m/s (worst " << shake.worst << ")");
      CHECK(shake.worst < 14.0 * 6.0 * spread / 1e3 * fps + 0.5);
    }
  }
}

namespace {
struct Paced {
  double guesses{};     // share of frames drawn past the newest state
  double fastest{};     // the delay's change over the time passing, at most
  std::uint64_t most{}; // the longest delay
};

// A driver's car states at `fps` (each frame ±20 %), `lostShare` of them
// lost, each `transitLoUs` to `transitHiUs` on the way; the passenger's
// frames at 60 (±30 %). Drawn `fixedUs` behind, or as far as the car's own
// stream needs (a sync::Track fed with its states, as Runtime::VehicleOf).
Paced CarDelay(double fps, double transitLoUs, double transitHiUs, double lostShare,
               std::uint64_t fixedUs = 0) {
  Lcg rng{5};
  struct Sent {
    std::uint64_t arrivalUs, stampUs;
    std::uint32_t seq;
  };
  std::vector<Sent> sent;
  std::uint32_t seq = 0;
  for (double begun = 1.0; begun < 31.0; begun += rng.In(0.8, 1.2) / fps) {
    const auto stamp = static_cast<std::uint64_t>(begun * 1e6);
    ++seq;
    if (rng.Next() >= lostShare)
      sent.push_back(
          {stamp + static_cast<std::uint64_t>(rng.In(transitLoUs, transitHiUs)), stamp, seq});
  }
  std::ranges::stable_sort(sent, {}, &Sent::arrivalUs);
  sync::Track pace(30, sync::VehicleTrack::kDelaySlew);
  std::size_t heard = 0;
  std::uint64_t newest = 0, lastNow = 0;
  double lastDelay = -1.0;
  int frames = 0, guesses = 0;
  Paced paced;
  for (std::uint64_t now = 1'500'000; now < 30'000'000;
       now += static_cast<std::uint64_t>(rng.In(0.7, 1.3) / 60 * 1e6)) {
    for (; heard < sent.size() && sent[heard].arrivalUs <= now; ++heard) {
      const auto &one = sent[heard];
      if (one.stampUs <= newest)
        continue; // overtaken
      newest = one.stampUs;
      const float x = 14.f * static_cast<float>(one.stampUs) / 1e6f;
      pace.Push({.seq = one.seq, .timeUs = one.stampUs, .position = {x, 0.f, 0.f}}, one.arrivalUs);
    }
    pace.At(now);
    const auto delay = fixedUs ? fixedUs : pace.DelayUs();
    if (now > 6'000'000) {
      ++frames;
      guesses += now - delay > newest ? 1 : 0;
      if (lastDelay >= 0.0)
        paced.fastest = std::max(paced.fastest, std::abs(static_cast<double>(delay) - lastDelay) /
                                                    static_cast<double>(now - lastNow));
      paced.most = std::max(paced.most, delay);
    }
    lastDelay = static_cast<double>(delay);
    lastNow = now;
  }
  paced.guesses = static_cast<double>(guesses) / frames;
  return paced;
}
} // namespace

TEST_CASE("a car is drawn as far back as its own stream needs, its delay moving gently") {
  // riderec-61: car states 33 to 85 ms apart; drawn with its driver's body's
  // delay (66 ms, the body's stream at 30 a second), 2063 of 2230 frames
  // were guesses past the newest state.
  for (const double fps : {20.0, 23.0, 30.0, 60.0}) {
    CAPTURE(fps);
    const auto own = CarDelay(fps, 20'000, 60'000, 0.05);
    const auto body = CarDelay(fps, 20'000, 60'000, 0.05, 66'000);
    MESSAGE(fps << " fps: past the newest state on " << own.guesses * 100 << " % of frames ("
                << body.guesses * 100 << " % at 66 ms), delay up to " << own.most / 1000 << " ms");
    CHECK(own.guesses < 0.04);                                   // about the lost states
    CHECK(own.fastest <= sync::VehicleTrack::kDelaySlew + 1e-4); // a microsecond rounded
    if (fps <= 30.0)
      CHECK(body.guesses > 0.25);
  }
  // A link that holds states up to 600 ms: no further back than the cap.
  const auto bad = CarDelay(23, 0, 600'000, 0.05);
  CHECK(bad.most <= sync::Track::kMaxDelayUs);
  CHECK(bad.fastest <= sync::VehicleTrack::kDelaySlew + 1e-4); // a microsecond rounded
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
