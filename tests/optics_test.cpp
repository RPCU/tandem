// Through a partner's optics without the game (docs/architecture/remote-views.md,
// "Through a partner's optics"): the rules of Optics.reds (tandem/optics.hpp)
// and the view's way through a session over loopback.

#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/interpolation.hpp"
#include "tandem/optics.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <functional>
#include <map>
#include <optional>
#include <random>
#include <string>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;
using optics::Why;

namespace {
constexpr auto kOptics = static_cast<std::uint32_t>(proto::RemoteSort::Optics);

optics::Ask Fine() { return {.session = true, .linked = true, .distance = 40.f}; }

proto::Activity Looking(proto::PlayerId player, proto::PlayerId at) {
  return {.player = player, .kind = proto::ActivityKind::Remote, .device = at, .entry = kOptics};
}

proto::Vec3 Forward(const proto::Quat &q) {
  // +Y turned by q.
  const float x = 2.f * (q.i * q.j - q.r * q.k);
  const float y = 1.f - 2.f * (q.i * q.i + q.k * q.k);
  const float z = 2.f * (q.j * q.k + q.r * q.i);
  return {x, y, z};
}
} // namespace

TEST_CASE("optics: a look begins only linked, near, in this world, our V free") {
  CHECK(optics::MayLook(Fine()) == Why::Yes);
  auto ask = Fine();
  ask.session = false;
  CHECK(optics::MayLook(ask) == Why::NoSession);
  ask = Fine();
  ask.linked = false;
  CHECK(optics::MayLook(ask) == Why::NotLinked);
  ask = Fine();
  ask.theyElsewhere = true;
  CHECK(optics::MayLook(ask) == Why::Elsewhere);
  // Our V busy: down, in a car, in a scene, in a camera of its own.
  for (const auto busy : {&optics::Ask::ourDown, &optics::Ask::ourMounted, &optics::Ask::ourScene,
                          &optics::Ask::ourRemote}) {
    ask = Fine();
    ask.*busy = true;
    CHECK(optics::MayLook(ask) == Why::Busy);
  }
  // No chains: one looking through another's eyes shows nothing of its own.
  ask = Fine();
  ask.theyLook = true;
  CHECK(optics::MayLook(ask) == Why::Chained);
  // Far, or nowhere known.
  ask = Fine();
  ask.distance = optics::kReach + 1.f;
  CHECK(optics::MayLook(ask) == Why::Far);
  ask.distance = -1.f;
  CHECK(optics::MayLook(ask) == Why::Far);
  ask.distance = std::nanf("");
  CHECK(optics::MayLook(ask) == Why::Far);
  // Each reason has its words.
  CHECK(std::string(optics::KeyOf(Why::NotLinked)) == "Optics-NotLinked");
  CHECK(std::string(optics::KeyOf(Why::Silent)) == "Optics-Silent");
}

TEST_CASE("optics: a look goes on a little farther, and ends when the view stops coming") {
  auto ask = Fine();
  ask.distance = optics::kReach + 10.f;
  CHECK(optics::MayLook(ask) == Why::Far);
  CHECK(optics::KeepLooking(ask) == Why::Yes);
  ask.distance = optics::kLeaveReach + 1.f;
  CHECK(optics::KeepLooking(ask) == Why::Far);
  ask = Fine();
  ask.silent = optics::kSilentSeconds - 0.1f;
  CHECK(optics::KeepLooking(ask) == Why::Yes);
  ask.silent = optics::kSilentSeconds + 0.1f;
  CHECK(optics::KeepLooking(ask) == Why::Silent);
  // The partner begins looking through someone else's eyes: ours end.
  ask = Fine();
  ask.theyLook = true;
  CHECK(optics::KeepLooking(ask) == Why::Chained);
}

TEST_CASE("optics: who looks through whom, from the activities") {
  std::map<proto::PlayerId, proto::Activity> all{
      {2, Looking(2, 1)},
      {3, Looking(3, 1)},
      {4, Looking(4, 2)},
      {5, {.player = 5, .kind = proto::ActivityKind::Remote, .device = 1, .entry = 1}}};
  CHECK(optics::WatchersOf(all, 1) == std::vector<proto::PlayerId>{2, 3});
  CHECK(optics::WatchersOf(all, 2) == std::vector<proto::PlayerId>{4});
  CHECK(optics::WatchersOf(all, 3).empty());
  CHECK(optics::TargetOf(all[2]) == 1);
  // A camera's takeover names a device, no player.
  CHECK(optics::TargetOf(all[5]) == proto::kNoPlayer);
  // Itself, or one past the range: nobody.
  CHECK(optics::TargetOf(Looking(2, 2)) == proto::kNoPlayer);
  CHECK(optics::TargetOf(Looking(2, proto::kMaxPlayerId + 1)) == proto::kNoPlayer);
  CHECK_FALSE(optics::Looks(Looking(2, 1), proto::kNoPlayer));
}

TEST_CASE("optics: our view is shared while watched, never from a private scene or elsewhere") {
  CHECK(optics::Shares(1, false, false));
  CHECK(optics::Shares(3, false, false));
  CHECK_FALSE(optics::Shares(0, false, false));
  CHECK_FALSE(optics::Shares(1, true, false));
  CHECK_FALSE(optics::Shares(1, false, true));
}

TEST_CASE("optics: the watcher turns its gaze as the camera takeover turns, within bounds") {
  optics::Turn turn;
  // A mouse moved right turns right (the yaw, counted left, goes down).
  turn = optics::Turned(turn, false, 100.f, true, 1.f);
  CHECK(turn.yaw == doctest::Approx(-10.f));
  // A pad's stick: 3.5 degrees a unit; the zoom slows both.
  turn = optics::Turned({}, false, -1.f, false, 2.f);
  CHECK(turn.yaw == doctest::Approx(1.75f));
  turn = optics::Turned({}, true, 50.f, true, 0.5f); // a zoom below 1 counts as 1
  CHECK(turn.pitch == doctest::Approx(5.f));
  // Held within the bounds.
  turn = optics::Turned({}, false, -10000.f, true, 1.f);
  CHECK(turn.yaw == doctest::Approx(optics::kMaxTurnYaw));
  turn = optics::Turned({}, true, -10000.f, true, 1.f);
  CHECK(turn.pitch == doctest::Approx(-optics::kMaxTurnPitch));
  // What is no number changes nothing.
  CHECK(optics::Turned({3.f, 4.f}, true, std::nanf(""), true, 1.f) == optics::Turn{3.f, 4.f});
}

TEST_CASE("optics: the camera sits ahead of the partner's eyes, turned without roll") {
  // The partner looks along +Y, level.
  const proto::Quat level{0.f, 0.f, 0.f, 1.f};
  auto eye = optics::EyeOf({10.f, 20.f, 1.7f}, level, {});
  CHECK(eye.position.x == doctest::Approx(10.f));
  CHECK(eye.position.y == doctest::Approx(20.f + optics::kEyeAhead));
  CHECK(eye.position.z == doctest::Approx(1.7f));
  // Turned 90 degrees left: it looks along -X.
  eye = optics::EyeOf({0.f, 0.f, 0.f}, level, {90.f, 0.f});
  auto forward = Forward(eye.orientation);
  CHECK(forward.x == doctest::Approx(-1.f).epsilon(1e-4));
  CHECK(forward.y == doctest::Approx(0.f).scale(1.f));
  CHECK(eye.position.x == doctest::Approx(-optics::kEyeAhead));
  // The partner looks 30 degrees up and 45 left; ours turns 10 more up: 40
  // up, 45 left, and the horizon stays level (no roll: right has no Z).
  const auto partner = optics::EyeOf({0.f, 0.f, 0.f}, level, {45.f, 30.f}).orientation;
  CHECK(sync::YawOf(partner) == doctest::Approx(0.7854f).epsilon(1e-3));
  CHECK(optics::PitchOf(partner) == doctest::Approx(0.5236f).epsilon(1e-3));
  eye = optics::EyeOf({0.f, 0.f, 0.f}, partner, {0.f, 10.f});
  CHECK(optics::PitchOf(eye.orientation) == doctest::Approx(0.6981f).epsilon(1e-3));
  CHECK(sync::YawOf(eye.orientation) == doctest::Approx(0.7854f).epsilon(1e-3));
  const auto &q = eye.orientation;
  const float rightZ = 2.f * (q.i * q.k - q.r * q.j); // +X turned by q, its Z
  CHECK(rightZ == doctest::Approx(0.f).scale(1.f));
  // Never past straight up.
  eye = optics::EyeOf({0.f, 0.f, 0.f}, partner, {0.f, 80.f});
  CHECK(optics::PitchOf(eye.orientation) <= optics::kMaxPitch * 3.14159f / 180.f + 1e-4f);
}

TEST_CASE("optics: what the look-at follows, the optics camera's ray or our own eyes'") {
  const proto::Vec3 at{0.f, 0.f, 0.f}, forward{0.f, 1.f, 0.f};
  const proto::Vec3 own{100.f, 0.f, 0.f}, ownForward{1.f, 0.f, 0.f};
  using optics::Follows;
  CHECK(optics::FollowsOf(false, {}, at, forward, own, ownForward) == Follows::Nothing);
  CHECK(optics::FollowsOf(true, {0.5f, 30.f, 0.f}, at, forward, own, ownForward) ==
        Follows::Optics);
  CHECK(optics::FollowsOf(true, {130.f, 0.4f, 0.f}, at, forward, own, ownForward) == Follows::Own);
  CHECK(optics::FollowsOf(true, {50.f, 50.f, 50.f}, at, forward, own, ownForward) ==
        Follows::Neither);
  // Behind the camera is no point of its ray.
  CHECK(optics::FollowsOf(true, {0.f, -30.f, 0.f}, at, forward, own, ownForward) ==
        Follows::Neither);
}

namespace {
struct Heard {
  std::vector<proto::OpticsView> views;
};

void Run(const std::vector<Endpoint *> &endpoints, std::vector<Heard> &heard,
         const std::function<void()> &each, const std::function<bool()> &done) {
  heard.resize(endpoints.size());
  const auto cap = std::chrono::steady_clock::now() + test::Patience(5s);
  std::optional<std::chrono::steady_clock::time_point> settled;
  while (!settled || std::chrono::steady_clock::now() < *settled) {
    if (!settled && (done() || std::chrono::steady_clock::now() >= cap))
      settled = std::chrono::steady_clock::now() + 150ms;
    if (each)
      each();
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      for (const auto &event : endpoints[i]->Update(1ms))
        if (const auto *view = std::get_if<events::RemoteOptics>(&event))
          heard[i].views.push_back(view->view);
  }
}

proto::OpticsView View(float x) {
  return {.camera = scene::PackCamera(1, {{x, 2.f, 1.7f}, {0.f, 0.f, 0.f, 1.f}, 70.f}, false)};
}
} // namespace

TEST_CASE("optics: eyes that ride or turn are no jump, a teleport and a car's other camera are") {
  const proto::Vec3 at{10.f, 20.f, 1.7f};
  // 60 frames a second, 50 m/s; 30 frames, 90 m/s; one long frame.
  CHECK_FALSE(optics::EyesJump(at, {10.83f, 20.f, 1.7f}, 0.0167f));
  CHECK_FALSE(optics::EyesJump(at, {13.f, 20.f, 1.7f}, 0.0333f));
  CHECK_FALSE(optics::EyesJump(at, {30.f, 20.f, 1.7f}, 0.25f));
  CHECK_FALSE(optics::EyesJump(at, at, 0.f));
  // From the seat to behind the car, put across the street, a time that is none.
  CHECK(optics::EyesJump(at, {10.f, 16.f, 2.7f}, 0.0167f));
  CHECK(optics::EyesJump(at, {40.f, 20.f, 1.7f}, 0.0167f));
  CHECK(optics::EyesJump(at, {90.f, 20.f, 1.7f}, 9.f));
}

// A partner's eyes and its body, one stream each at 30 a second, told at the
// same moments, `transitUs` on their way: how far the drawn eyes are from the
// drawn body's, at worst, over three seconds at `speed` m/s.
namespace {
struct Drawn {
  float byBody{}, byOwnDelay{}; // m off, the moment the body's or the stream's own
  int still{};                  // frames the eyes by their own delay stood still
};
Drawn RunEyes(float speed, std::uint64_t transitUs) {
  constexpr std::uint64_t kStart = 100'000'000, kStep = 33'333, kFrame = 16'667;
  sync::Track body;
  scene::CameraTrack eyes;
  Drawn out;
  float lastX = 0.f;
  std::uint32_t seq = 0;
  std::uint64_t told = kStart;
  for (std::uint64_t now = kStart; now < kStart + 5'000'000; now += kFrame) {
    for (; told + transitUs <= now; told += kStep) {
      const float x = speed * static_cast<float>(told - kStart) / 1e6f;
      proto::PlayerState state;
      state.seq = ++seq;
      state.timeUs = told;
      state.position = {x, 0.f, 0.f};
      state.velocity = {speed, 0.f, 0.f};
      body.Push(state, told + transitUs);
      auto camera = scene::PackCamera(1, {{x, 0.f, 1.7f}, {0.f, 0.f, 0.f, 1.f}, 70.f}, false);
      camera.seq = seq;
      camera.timeUs = told;
      eyes.Push(camera);
    }
    const auto view = body.At(now);
    scene::CameraView byBody, own;
    if (!view.valid || !eyes.AtMoment(now - body.DelayUs(), byBody) || !eyes.At(now, own) ||
        now < kStart + 2'000'000)
      continue;
    out.byBody = std::max(out.byBody, std::abs(byBody.position.x - view.position.x));
    out.byOwnDelay = std::max(out.byOwnDelay, std::abs(own.position.x - view.position.x));
    out.still += own.position.x == lastX ? 1 : 0;
    lastX = own.position.x;
  }
  return out;
}
} // namespace

TEST_CASE("optics: the eyes are drawn at their body's moment, whatever the line's transit") {
  for (const std::uint64_t transitUs : {2'000ull, 45'000ull, 90'000ull, 150'000ull}) {
    CAPTURE(transitUs);
    // A sprint, then a car.
    CHECK(RunEyes(7.f, transitUs).byBody < 0.05f);
    CHECK(RunEyes(25.f, transitUs).byBody < 0.15f);
  }
  // What it was: 90 ms on the way, the stream's own delay (70 ms) runs out
  // before each next view, and the picture goes on in steps, ahead of the body.
  const auto far = RunEyes(7.f, 90'000);
  CHECK(far.still > 30);
  CHECK(RunEyes(25.f, 90'000).byOwnDelay > 0.5f);
}

// The same V over a line that loses datagrams in bursts, delays each its own
// time and so brings some after later ones; states and views apart, each its
// own fate. It walks to and fro (a turn every 2 s), 20 s.
namespace {
struct Line {
  const char *name;
  std::uint64_t latencyUs, jitterUs;
  int lossPercent, burst;
};
struct Look {
  optics::LookStats stats;
  float off{}; // the eyes from the body's, at worst (m)
};
Look RunLine(const Line &line, float speed, std::uint64_t carryUs) {
  constexpr std::uint64_t kStart = 100'000'000, kEnd = kStart + 20'000'000, kFrame = 16'667;
  std::mt19937 random(7);
  const auto draw = [&](std::uint32_t below) { return below == 0 ? 0u : random() % below; };
  struct Sent {
    std::uint64_t at, told;
    std::uint32_t seq;
  };
  const auto where = [&](std::uint64_t us) {
    const float legs = static_cast<float>(us - kStart) / 2e6f;
    const float in = legs - std::floor(legs);
    return speed * 2.f * (static_cast<int>(legs) % 2 == 0 ? in : 1.f - in);
  };
  const auto send = [&](std::uint64_t everyUs) {
    std::vector<Sent> out;
    int losing = 0;
    std::uint32_t seq = 0;
    for (auto told = kStart; told < kEnd; told += everyUs) {
      ++seq;
      if (losing == 0 &&
          draw(1000) < static_cast<std::uint32_t>(line.lossPercent * 10 / line.burst))
        losing = line.burst;
      if (losing > 0) {
        --losing;
        continue;
      }
      out.push_back(
          {told + line.latencyUs + draw(static_cast<std::uint32_t>(line.jitterUs) + 1), told, seq});
    }
    std::ranges::stable_sort(out, {}, &Sent::at);
    return out;
  };
  // (Views as anya sends them: some 22 a second.)
  const auto states = send(33'333), views = send(45'000);
  sync::Track body;
  scene::CameraTrack eyes;
  Look out;
  std::size_t s = 0, v = 0;
  for (std::uint64_t now = kStart; now < kEnd; now += kFrame) {
    for (; s < states.size() && states[s].at <= now; ++s) {
      proto::PlayerState state;
      state.seq = states[s].seq;
      state.timeUs = states[s].told;
      state.position = {where(states[s].told), 0.f, 0.f};
      state.velocity = {(where(states[s].told + 1'000) - where(states[s].told)) * 1000.f, 0.f, 0.f};
      body.Push(state, states[s].at);
    }
    for (; v < views.size() && views[v].at <= now; ++v) {
      auto camera = scene::PackCamera(
          1, {{where(views[v].told), 0.f, 1.7f}, {0.f, 0.f, 0.f, 1.f}, 70.f}, false);
      camera.seq = views[v].seq;
      camera.timeUs = views[v].told;
      const bool kept = eyes.Push(camera);
      if (now > kStart + 2'000'000)
        out.stats.Heard(camera.seq, now, kept);
    }
    const auto drawn = body.At(now);
    const auto moment = now - body.DelayUs();
    scene::CameraView view;
    if (now < kStart + 2'500'000 || !drawn.valid || !eyes.AtMoment(moment, view, carryUs))
      continue;
    out.stats.Drawn(moment, eyes.NewestUs(), view.position);
    out.off = std::max(out.off, std::abs(view.position.x - drawn.position.x));
  }
  return out;
}
constexpr Line kGood{"good", 15'000, 5'000, 0, 1}, kOrdinary{"ordinary", 45'000, 15'000, 2, 2},
    kBad{"bad", 80'000, 30'000, 8, 3};
} // namespace

TEST_CASE("optics: the eyes stay in their head over a line that delays, shakes and loses") {
  for (const auto &line : {kGood, kOrdinary, kBad})
    for (const float speed : {4.f, 7.f}) {
      const auto held = RunLine(line, speed, 0), now = RunLine(line, speed, optics::kCarryUs);
      MESSAGE(std::string(line.name), " at ", speed, " m/s: ", now.stats.Text(), ", off by ",
              now.off * 100.f, " cm (a held picture: jolt ", held.stats.Jolt() * 100.f,
              " cm, off by ", held.off * 100.f, " cm)");
      CAPTURE(std::string(line.name));
      CAPTURE(speed);
      // (Its turns are instant, harder than any V's; the bad line's bursts wait
      // a third of a second. The bars of pair-optics-line.)
      CHECK(now.stats.Held() * 100 <= now.stats.Frames());
      CHECK(now.stats.Jolt() <= held.stats.Jolt() + 0.01f);
      CHECK(now.stats.Jolt() < (line.lossPercent > 5 ? 0.6f : 0.3f));
      CHECK(now.off < (line.lossPercent > 5 ? 0.9f : 0.3f));
    }
}

TEST_CASE("optics: a jump of the eyes whose cut was lost is not carried on") {
  constexpr std::uint64_t kStep = 45'000;
  // (A seat's camera, a step aside, a teleport told by no cut.)
  for (const float jump : {0.8f, 3.f, 60.f}) {
    CAPTURE(jump);
    scene::CameraTrack eyes;
    std::uint64_t at = 100'000'000;
    float x = 0.f;
    std::uint32_t seq = 0;
    const auto view = [&](float to) {
      x = to;
      at += kStep;
      auto camera = scene::PackCamera(1, {{x, 0.f, 1.7f}, {0.f, 0.f, 0.f, 1.f}, 70.f}, false);
      camera.seq = ++seq;
      camera.timeUs = at;
      REQUIRE(eyes.Push(camera));
    };
    const auto carried = [&] {
      scene::CameraView out;
      REQUIRE(eyes.AtMoment(at + 200'000, out, optics::kCarryUs));
      return out.position.x - x;
    };
    // 2 m/s: 0.4 m on in 0.2 s, the views lost.
    for (int i = 0; i < 6; ++i)
      view(x + 0.09f);
    CHECK(carried() == doctest::Approx(0.4f).epsilon(0.05));
    view(x + jump); // no more than the walk before it
    CHECK(std::abs(carried()) < 0.45f);
    view(x + 0.09f); // the walk after it
    CHECK(std::abs(carried()) < 0.45f);
    // It stands: nothing to go on with.
    view(x);
    CHECK(std::abs(carried()) < 0.01f);
  }
}

TEST_CASE("optics: a look's numbers, one line as it ends") {
  optics::LookStats stats;
  stats.Drawn(1, 1, {}); // before any view: nothing
  CHECK(stats.Frames() == 0);
  std::uint64_t now = 1'000'000;
  for (const std::uint32_t seq : {5u, 6u, 9u}) { // 7 came late, 8 never
    stats.Heard(seq, now, true);
    now += seq == 6u ? 140'000 : 40'000;
  }
  stats.Heard(7, now, false);
  CHECK(stats.Views() == 3);
  CHECK(stats.Late() == 1);
  CHECK(stats.Lost() == 1);
  CHECK(stats.LongGaps() == 1);
  CHECK(stats.LongestGapUs() == 140'000);
  // 2 m/s, a frame each 20 ms, the newest view at 2.1 s.
  const auto frame = [&](std::uint64_t us, float x) { stats.Drawn(us, 2'100'000, {x, 0.f, 0.f}); };
  for (std::uint64_t us = 2'000'000; us <= 2'400'000; us += 20'000)
    frame(us, static_cast<float>(us - 2'000'000) / 500'000.f);
  frame(2'400'000, 0.8f); // asked again in the frame
  CHECK(stats.Frames() == 21);
  CHECK(stats.Carried() == 15);
  CHECK(stats.Held() == 3); // 2.36, 2.38, 2.4
  CHECK(stats.Jolt() < 0.001f);
  frame(2'420'000, 1.04f); // 20 cm past where it was going
  CHECK(stats.Jolt() == doctest::Approx(0.2f).epsilon(0.02));
  frame(2'440'000, 40.f); // a teleport is no jolt
  CHECK(stats.Jolt() == doctest::Approx(0.2f).epsilon(0.02));
  CHECK(stats.Text() == "3 over 0.2 s (16.7 a second), 1 lost, 1 late, 1 gaps over 100 ms "
                        "(longest 140 ms); 23 frames, 17 past the newest view (longest 340 ms), "
                        "5 held, largest jolt 20 cm");
}

TEST_CASE("optics in a session: a view goes to those who look through it alone, paced, and "
          "stops with the look or the link") {
  std::string error;
  auto host = Endpoint::Host({"host"}, 0, error);
  REQUIRE_MESSAGE(host, error);
  const auto port = host->LocalPort();
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(a, error);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error);
  REQUIRE_MESSAGE(b, error);
  std::vector<Heard> heard;
  std::vector<Endpoint *> all{host.get(), a.get(), b.get()};
  Run(all, heard, {},
      [&] { return a->IsJoined() && b->IsJoined() && host->Players().size() == 3; });
  REQUIRE(a->You() == 2);
  REQUIRE(b->You() == 3);
  for (auto *endpoint : all)
    endpoint->SetLocalLink({.mode = proto::LinkMode::Everyone});
  Run(all, heard, {}, [&] { return host->CommsLinks().size() == 3; });

  // Nobody looks: nothing is sent.
  CHECK_FALSE(host->SendOpticsView(View(1.f)));
  CHECK_FALSE(a->SendOpticsView(View(1.f)));

  SUBCASE("a guest looks through the host's eyes: the host's view reaches it alone") {
    a->SetLocalActivity(Looking(0, 1));
    Run(all, heard, {}, [&] { return host->Activities().contains(2); });
    int sent = 0;
    const auto start = std::chrono::steady_clock::now();
    Run(
        all, heard, [&] { sent += host->SendOpticsView(View(static_cast<float>(sent))) ? 1 : 0; },
        [&] { return std::chrono::steady_clock::now() - start > 500ms; });
    // Paced: some 20 in the 0.65 s it ran, not one a loop.
    CHECK(sent >= 5);
    CHECK(sent <= 25);
    REQUIRE_FALSE(heard[1].views.empty());
    CHECK(heard[2].views.empty());
    CHECK(heard[1].views.front().player == 1);
    CHECK((heard[1].views.front().camera.flags & proto::kCameraCut) != 0);
    CHECK(heard[1].views.front().camera.play == 1);
    CHECK(heard[1].views.back().camera.seq > heard[1].views.front().camera.seq);
    // Its game's own moment when it says one, else when it was sent.
    CHECK(heard[1].views.back().camera.timeUs != 0);
    heard[1].views.clear();
    auto stamped = View(3.f);
    stamped.camera.timeUs = 1'234'567;
    Run(
        all, heard, [&] { host->SendOpticsView(stamped); },
        [&] { return !heard[1].views.empty(); });
    REQUIRE_FALSE(heard[1].views.empty());
    CHECK(heard[1].views.back().camera.timeUs == 1'234'567);

    SUBCASE("the look ends: the host sends no more") {
      a->SetLocalActivity({});
      Run(all, heard, {}, [&] { return !host->Activities().contains(2); });
      CHECK_FALSE(host->SendOpticsView(View(9.f)));
    }
    SUBCASE("the guest's link ends: the host sends no more") {
      a->SetLocalLink({.mode = proto::LinkMode::Off});
      Run(all, heard, {}, [&] { return !comms::Linked(host->CommsLinks(), 1, 2); });
      CHECK_FALSE(host->SendOpticsView(View(9.f)));
    }
  }

  SUBCASE("a guest looks through another guest's eyes: through the host, to it alone") {
    b->SetLocalActivity(Looking(0, 2));
    Run(all, heard, {},
        [&] { return host->Activities().contains(3) && a->Activities().contains(3); });
    int sent = 0;
    Run(
        all, heard, [&] { sent += a->SendOpticsView(View(static_cast<float>(sent))) ? 1 : 0; },
        [&] { return heard[2].views.size() >= 3; });
    REQUIRE(heard[2].views.size() >= 3);
    CHECK(heard[2].views.front().player == 2); // stamped by the host
    CHECK(heard[0].views.empty());
    CHECK(heard[1].views.empty());
  }

  SUBCASE("the host looks through a guest's eyes") {
    host->SetLocalActivity(Looking(0, 3));
    Run(all, heard, {}, [&] { return b->Activities().contains(1); });
    int sent = 0;
    Run(
        all, heard, [&] { sent += b->SendOpticsView(View(static_cast<float>(sent))) ? 1 : 0; },
        [&] { return heard[0].views.size() >= 3; });
    REQUIRE(heard[0].views.size() >= 3);
    CHECK(heard[0].views.front().player == 3);
    CHECK(heard[1].views.empty());
  }
}
