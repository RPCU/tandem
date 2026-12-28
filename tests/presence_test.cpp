#include "tandem/presence.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>
#include <string>
#include <vector>

using namespace tandem;
using movement::Detailed;
using presence::Event;
using presence::Gait;
using presence::Kind;
using presence::Observer;
using presence::Status;

namespace {
constexpr float kFrame = 1.f / 60.f;
constexpr float kPi = std::numbers::pi_v<float>;

std::uint16_t Flags(Detailed detailed, movement::Swim swim = movement::Swim::None) {
  return movement::Pack({.known = true, .detailed = detailed, .swim = swim});
}

// A V walked along +Y at `speed` for `seconds`; what was heard.
struct Walk {
  Observer observer;
  proto::Vec3 at;
  std::vector<Event> heard;

  void For(float seconds, float speed, std::uint16_t flags, bool crouched = false,
           float climb = 0.f) {
    for (float t = 0.f; t < seconds; t += kFrame) {
      at.y += speed * kFrame;
      at.z += climb * kFrame;
      observer.Move(at, flags, crouched, kFrame);
      for (const auto &event : observer.Take())
        heard.push_back(event);
    }
  }
  int Count(Kind kind) const {
    int n = 0;
    for (const auto &event : heard)
      n += event.kind == kind;
    return n;
  }
};

Gait GaitOf(const Event &event) { return static_cast<Gait>(event.arg & presence::kStepGaitMask); }
} // namespace

TEST_SUITE("presence") {
  TEST_CASE("a walking V plants a foot every stride, left then right") {
    Walk walk;
    walk.For(10.f, 1.5f, Flags(Detailed::Stand));
    // 15 m at 0.72 m a step.
    CHECK(walk.Count(Kind::Step) >= 19);
    CHECK(walk.Count(Kind::Step) <= 22);
    REQUIRE(walk.heard.size() >= 2);
    CHECK(GaitOf(walk.heard[0]) == Gait::Walk);
    CHECK((walk.heard[0].arg & presence::kStepLeft) != (walk.heard[1].arg & presence::kStepLeft));
  }

  TEST_CASE("the gait follows the speed and the stance") {
    Walk run;
    run.For(4.f, 4.f, Flags(Detailed::Stand));
    REQUIRE(!run.heard.empty());
    CHECK(GaitOf(run.heard.back()) == Gait::Run);

    Walk sprint;
    sprint.For(4.f, 7.f, Flags(Detailed::Sprint));
    REQUIRE(!sprint.heard.empty());
    CHECK(GaitOf(sprint.heard.back()) == Gait::Sprint);
    // Longer strides: fewer steps per metre than a walk.
    CHECK(sprint.Count(Kind::Step) < 28.f / Observer::kStride[1]);

    Walk sneak;
    sneak.For(4.f, 1.2f, Flags(Detailed::Crouch), true);
    REQUIRE(!sneak.heard.empty());
    CHECK(GaitOf(sneak.heard.back()) == Gait::Sneak);
  }

  TEST_CASE("a second call at the same instant changes nothing") {
    // Two ticks in one frame: the second at dt 0, the body where it was.
    // Read as a put, it reset the stride each frame and nothing was heard.
    Walk walk, swim;
    for (float t = 0.f; t < 10.f; t += kFrame) {
      walk.at.y += 1.5f * kFrame;
      swim.at.y += 1.5f * kFrame;
      for (const float dt : {kFrame, 0.f}) {
        walk.observer.Move(walk.at, Flags(Detailed::Stand), false, dt);
        swim.observer.Move(swim.at, Flags(Detailed::Stand, movement::Swim::Surface), false, dt);
      }
      for (const auto &event : walk.observer.Take())
        walk.heard.push_back(event);
      for (const auto &event : swim.observer.Take())
        swim.heard.push_back(event);
    }
    CHECK(walk.Count(Kind::Step) >= 19);
    CHECK(walk.Count(Kind::Step) <= 22);
    CHECK(swim.Count(Kind::Stroke) >= 8);
    // A put (below 0) still walks nothing.
    Walk put;
    put.For(1.f, 1.5f, Flags(Detailed::Stand));
    const auto before = put.Count(Kind::Step);
    put.at.y += 3.f;
    put.observer.Move(put.at, Flags(Detailed::Stand), false, -1.f);
    put.observer.Move(put.at, Flags(Detailed::Stand), false, kFrame);
    CHECK(put.observer.Take().empty());
    CHECK(put.Count(Kind::Step) == before);
  }

  TEST_CASE("a mock player that fills no flags still walks audibly") {
    Walk walk;
    walk.For(5.f, 1.5f, 0);
    CHECK(walk.Count(Kind::Step) >= 8);
  }

  TEST_CASE("standing still, swimming, sliding and teleports are silent") {
    Walk still;
    still.For(5.f, 0.f, Flags(Detailed::Stand));
    CHECK(still.heard.empty());

    Walk swim;
    swim.For(5.f, 2.f, Flags(Detailed::Stand, movement::Swim::Surface));
    CHECK(swim.Count(Kind::Step) == 0);

    Walk slide;
    slide.For(1.f, 6.f, Flags(Detailed::Slide));
    CHECK(slide.Count(Kind::Step) == 0);

    // In a car (the body moves at the car's speed): nobody walks.
    Walk driven;
    driven.For(5.f, 25.f, Flags(Detailed::Stand));
    CHECK(driven.heard.empty());

    Walk put;
    put.For(1.f, 0.f, Flags(Detailed::Stand));
    put.at = {500.f, 500.f, 20.f};
    put.For(1.f, 0.f, Flags(Detailed::Stand));
    CHECK(put.heard.empty());
  }

  TEST_CASE("swimming is heard: into the water, strokes, under, back up, out") {
    using movement::Swim;
    Walk swim;
    swim.For(1.f, 1.5f, Flags(Detailed::Stand));
    swim.heard.clear();
    // Into the water, then 5 s on the surface at 1.5 m/s: a stroke a second.
    swim.For(5.f, 1.5f, Flags(Detailed::Stand, Swim::Surface));
    REQUIRE(!swim.heard.empty());
    CHECK(swim.heard.front() == Event{Kind::WaterEnter, 0});
    CHECK(swim.Count(Kind::WaterEnter) == 1);
    CHECK(swim.Count(Kind::Stroke) >= 4);
    CHECK(swim.Count(Kind::Stroke) <= 5);
    CHECK(swim.Count(Kind::Step) == 0);
    CHECK(swim.heard.back() == Event{Kind::Stroke, 0});
    // Under: once, and its strokes are a dive's.
    swim.heard.clear();
    swim.For(3.f, 1.f, Flags(Detailed::Stand, Swim::Diving), false, -0.5f);
    CHECK(swim.Count(Kind::Dive) == 1);
    CHECK(swim.Count(Kind::Stroke) >= 2);
    CHECK(swim.heard.back() == Event{Kind::Stroke, presence::kStrokeDiving});
    CHECK(swim.observer.Swimming() == Swim::Diving);
    // Back up, then out (climbing out is out): each once, then footsteps.
    swim.heard.clear();
    swim.For(0.5f, 1.f, Flags(Detailed::Stand, Swim::Surface), false, 1.f);
    swim.For(0.5f, 1.f, Flags(Detailed::Stand, Swim::Climbing));
    swim.For(3.f, 1.5f, Flags(Detailed::Stand));
    CHECK(swim.Count(Kind::Surface) == 1);
    CHECK(swim.Count(Kind::WaterExit) == 1);
    CHECK(swim.Count(Kind::WaterEnter) == 0);
    CHECK(swim.Count(Kind::Step) >= 3);
  }

  TEST_CASE("swimming fast strokes faster, treading water makes none, a late joiner no splash") {
    using movement::Swim;
    Walk fast;
    fast.For(0.1f, 0.f, Flags(Detailed::Stand));
    fast.For(6.f, 4.f, Flags(Detailed::Stand, Swim::Surface));
    CHECK(fast.Count(Kind::Stroke) >= 8);
    CHECK(fast.heard.back() == Event{Kind::Stroke, presence::kStrokeFast});

    Walk still;
    still.For(0.1f, 0.f, Flags(Detailed::Stand));
    still.For(5.f, 0.f, Flags(Detailed::Stand, Swim::Surface));
    CHECK(still.Count(Kind::WaterEnter) == 1);
    CHECK(still.Count(Kind::Stroke) == 0);

    // First seen already under the surface: its water, quietly.
    Walk late;
    late.For(2.f, 0.f, Flags(Detailed::Stand, Swim::Diving));
    REQUIRE(late.heard.size() == 1);
    CHECK(late.heard[0] ==
          Event{Kind::WaterEnter,
                static_cast<std::uint8_t>(presence::kWaterQuiet | presence::kWaterUnder)});

    // A mock player that fills no flags never swims.
    Walk plain;
    plain.For(3.f, 1.5f, 0);
    CHECK(plain.Count(Kind::WaterEnter) == 0);
    CHECK(plain.Count(Kind::Stroke) == 0);
  }

  TEST_CASE("a V's movement noise goes out a few times a second, other noises ten") {
    presence::NoiseGate gate;
    std::uint64_t now = 5'000'000;
    int steps = 0, shots = 0, landings = 0;
    // One second of a run: a footstep every frame, as vanilla broadcasts
    // them, the sprint's among them; a gunshot every frame too.
    for (int frame = 0; frame < 60; ++frame, now += 16'667) {
      steps += gate.ShouldSend(
          frame % 2 ? presence::kStimFootStepRegular : presence::kStimFootStepSprint, now);
      shots += gate.ShouldSend(28, now);
    }
    CHECK(steps == 4);
    CHECK(shots == 10);
    // A landing is its own noise, at once, whatever the footsteps did.
    landings += gate.ShouldSend(presence::kStimLandingHard, now);
    landings += gate.ShouldSend(presence::kStimLandingRegular, now);
    landings += gate.ShouldSend(presence::kStimLandingHard, now + 1000);
    CHECK(landings == 2);
    CHECK_FALSE(gate.ShouldSend(200, now)); // not a stimulus
    CHECK(presence::IsMovementNoise(presence::kStimFootStepSprint));
    CHECK(presence::IsMovementNoise(presence::kStimLandingVeryHard));
    CHECK_FALSE(presence::IsMovementNoise(28));
    gate.Reset();
    CHECK(gate.ShouldSend(presence::kStimFootStepRegular, now));
  }

  TEST_CASE("the first step after standing comes within a stride") {
    Walk walk;
    walk.For(1.f, 0.f, Flags(Detailed::Stand));
    walk.For(0.45f, 1.5f, Flags(Detailed::Stand)); // 0.67 m
    CHECK(walk.Count(Kind::Step) == 1);
  }

  TEST_CASE("a jump is heard once, and its landing by how hard it is") {
    Walk walk;
    walk.For(0.5f, 3.f, Flags(Detailed::Stand));
    walk.heard.clear();
    walk.For(0.3f, 3.f, Flags(Detailed::Jump), false, 3.f);
    walk.For(0.3f, 3.f, Flags(Detailed::Fall), false, -3.f);
    CHECK(walk.Count(Kind::Jump) == 1);
    CHECK(walk.Count(Kind::Step) == 0);
    CHECK(walk.Count(Kind::Land) == 0);
    walk.For(0.2f, 3.f, Flags(Detailed::RegularLand));
    REQUIRE(walk.Count(Kind::Land) == 1);
    CHECK(walk.heard.back() == Event{Kind::Land, 0});

    // A double jump is a second jump.
    walk.heard.clear();
    walk.For(0.2f, 3.f, Flags(Detailed::Jump), false, 3.f);
    walk.For(0.2f, 3.f, Flags(Detailed::DoubleJump), false, 3.f);
    CHECK(walk.Count(Kind::Jump) == 2);
    CHECK(walk.heard.back() == Event{Kind::Jump, 1});
    walk.For(0.5f, 0.f, Flags(Detailed::Fall), false, -12.f);
    walk.heard.clear();
    walk.For(0.1f, 0.f, Flags(Detailed::HardLand));
    CHECK(walk.heard.front() == Event{Kind::Land, 1});
  }

  TEST_CASE("climbs, vaults, dashes and the end of a slide are heard once each") {
    Walk walk;
    walk.For(0.2f, 3.f, Flags(Detailed::Sprint));
    walk.heard.clear();
    walk.For(0.3f, 1.f, Flags(Detailed::Climb), false, 2.f);
    walk.For(0.2f, 3.f, Flags(Detailed::Stand));
    walk.For(0.3f, 3.f, Flags(Detailed::Vault));
    walk.For(0.2f, 3.f, Flags(Detailed::Stand));
    walk.For(0.2f, 8.f, Flags(Detailed::Dodge));
    walk.For(0.2f, 3.f, Flags(Detailed::Sprint));
    walk.For(0.5f, 6.f, Flags(Detailed::Slide));
    walk.For(0.2f, 3.f, Flags(Detailed::Crouch), true);
    CHECK(walk.Count(Kind::Climb) == 1);
    CHECK(walk.Count(Kind::Vault) == 1);
    CHECK(walk.Count(Kind::Dash) == 1);
    CHECK(walk.Count(Kind::SlideEnd) == 1);
    // Climbing onto a ledge is not a jump, and coming off it not a landing.
    CHECK(walk.Count(Kind::Jump) == 0);
    CHECK(walk.Count(Kind::Land) == 0);
  }

  TEST_CASE("a fall with no landing state is judged by its speed") {
    Walk walk;
    walk.For(0.2f, 0.f, Flags(Detailed::Stand));
    walk.For(1.f, 0.f, Flags(Detailed::Fall), false, -15.f);
    walk.heard.clear();
    walk.For(0.1f, 0.f, Flags(Detailed::Stand));
    REQUIRE(!walk.heard.empty());
    CHECK(walk.heard.front() == Event{Kind::Land, 2});
  }

  TEST_CASE("a ladder is climbed rung by rung") {
    Walk walk;
    walk.For(3.f, 0.f, Flags(Detailed::Ladder), false, 1.5f); // 4.5 m up
    CHECK(walk.Count(Kind::Step) >= 9);
    CHECK(walk.Count(Kind::Step) <= 11);
    CHECK((walk.heard.front().arg & presence::kStepLadder) != 0);
  }

  TEST_CASE("pain is heard from a fall of health, not from a gain or a tick") {
    Observer observer;
    observer.Health(255); // where it starts: nothing
    CHECK(observer.Take().empty());
    observer.Move({}, 0, false, 1.f);
    observer.Move({}, 0, false, 1.f);
    observer.Health(254); // a tick
    CHECK(observer.Take().empty());
    observer.Health(240);
    CHECK(observer.Take() == std::vector<Event>{{Kind::Hurt, 0}});
    // Another hit right behind it: one grunt.
    observer.Health(230);
    CHECK(observer.Take().empty());
    observer.Move({}, 0, false, 0.5f);
    observer.Health(150);
    CHECK(observer.Take() == std::vector<Event>{{Kind::Hurt, 2}});
    observer.Move({}, 0, false, 0.5f);
    observer.Health(255); // healed
    CHECK(observer.Take().empty());
    observer.Move({}, 0, false, 0.5f);
    observer.Health(220);
    CHECK(observer.Take() == std::vector<Event>{{Kind::Hurt, 1}});
  }

  TEST_CASE("draws, holsters, going down and abilities are heard on change only") {
    Observer observer;
    observer.Held(42); // drawn before we came: silent
    observer.Life(proto::Life::Up);
    observer.Abilities(0);
    CHECK(observer.Take().empty());
    observer.Held(42);
    CHECK(observer.Take().empty());
    observer.Held(0);
    observer.Held(7);
    observer.Held(8);
    CHECK(observer.Take() ==
          std::vector<Event>{{Kind::Holster, 0}, {Kind::Draw, 0}, {Kind::Draw, 0}});
    observer.Life(proto::Life::Down);
    observer.Life(proto::Life::Out); // still on the ground: no second cry
    observer.Life(proto::Life::Up);
    CHECK(observer.Take() == std::vector<Event>{{Kind::Down, 0}, {Kind::Up, 0}});
    observer.Abilities(proto::kTimeSandevistan);
    observer.Abilities(proto::kTimeSandevistan);
    observer.Abilities(0);
    CHECK(observer.Take() == std::vector<Event>{{Kind::AbilityOn, proto::kTimeSandevistan},
                                                {Kind::AbilityOff, proto::kTimeSandevistan}});
  }

  TEST_CASE("health travels in a byte and a sliver is never dead") {
    CHECK(presence::HealthCode(1.f) == 255);
    CHECK(presence::HealthCode(1.7f) == 255);
    CHECK(presence::HealthCode(0.f) == 0);
    CHECK(presence::HealthCode(-1.f) == 0);
    CHECK(presence::HealthCode(0.0005f) == 1);
    CHECK(presence::HealthFraction(presence::HealthCode(0.5f)) ==
          doctest::Approx(0.5f).epsilon(0.01));
  }

  TEST_CASE("presence is sent at once for flags and losses, else five times a second") {
    presence::Gate gate;
    CHECK(gate.ShouldSend(255, 0, 0));
    CHECK(!gate.ShouldSend(255, 0, 10'000));
    CHECK(gate.ShouldSend(255, proto::kPresenceMenu, 20'000));
    CHECK(gate.ShouldSend(200, proto::kPresenceMenu, 30'000));  // hit
    CHECK(!gate.ShouldSend(201, proto::kPresenceMenu, 40'000)); // regenerating
    CHECK(!gate.ShouldSend(203, proto::kPresenceMenu, 100'000));
    CHECK(gate.ShouldSend(205, proto::kPresenceMenu, 240'000));
    CHECK(!gate.ShouldSend(204, proto::kPresenceMenu, 250'000)); // a tick
    CHECK(gate.ShouldSend(0, proto::kPresenceMenu, 260'000));    // the last of it
  }

  TEST_CASE("an enemy noticing our V is said from a quarter of the meter, until it empties") {
    CHECK_FALSE(presence::Noticed(false, 0.f));
    CHECK_FALSE(presence::Noticed(false, 24.f));
    CHECK(presence::Noticed(false, 25.f));
    CHECK(presence::Noticed(true, 24.f)); // about the limit: no flicker
    CHECK(presence::Noticed(true, 5.f));
    CHECK_FALSE(presence::Noticed(true, 4.f));
    CHECK_FALSE(presence::Noticed(true, 0.f));
  }

  TEST_CASE("a home's record is said from that home, and played where its partner stands") {
    const proto::Vec3 glen{-1520.f, -980.f, 86.f}, street{-1520.f, -980.f, 20.f};
    CHECK(presence::PlaysRecord(1, glen));
    CHECK_FALSE(presence::PlaysRecord(0, glen));
    CHECK_FALSE(presence::PlaysRecord(1, street)); // a save made as it played
    CHECK_FALSE(presence::RecordNear(false, true, 31.f));
    CHECK(presence::RecordNear(false, true, 30.f));
    CHECK(presence::RecordNear(true, true, 39.f));
    CHECK_FALSE(presence::RecordNear(true, true, 41.f));
    CHECK_FALSE(presence::RecordNear(true, false, 1.f));
    CHECK_FALSE(presence::RecordNear(false, true, -1.f)); // no body here
    using presence::RecordMusic;
    RecordMusic now;
    now = presence::RecordStep(now, false, true);
    CHECK(now == RecordMusic{.theirs = true});
    // Our V starts its own, then stops it: silence until theirs ends.
    now = presence::RecordStep(now, true, true);
    CHECK(now == RecordMusic{.hushed = true});
    now = presence::RecordStep(now, false, true);
    CHECK(now == RecordMusic{.hushed = true});
    now = presence::RecordStep(now, false, false);
    CHECK(now == RecordMusic{});
    CHECK(presence::RecordStep(now, true, false) == RecordMusic{}); // ours alone
    CHECK(presence::RecordStep(now, false, true) == RecordMusic{.theirs = true});
  }

  TEST_CASE("our loading screen is said once it lasts, and unsaid when it goes") {
    constexpr std::uint64_t kMs = 1'000;
    presence::LoadingMark mark;
    std::uint64_t t = 50'000 * kMs;
    // Nothing said by our game yet: nothing to add a bit to.
    CHECK_FALSE(mark.Step(std::nullopt, true, t));
    CHECK_FALSE(mark.Step(std::nullopt, true, t + 2'000 * kMs));
    CHECK_FALSE(mark.Step(std::nullopt, false, t + 2'100 * kMs));
    t += 10'000 * kMs;
    const proto::Presence said{.health = 200, .flags = proto::kPresenceCombat};
    CHECK(mark.Step(said, false, t) == said); // as it is
    CHECK_FALSE(mark.Step(std::nullopt, false, t + 10 * kMs));
    // A short one: not a word.
    CHECK_FALSE(mark.Step(std::nullopt, true, t + 20 * kMs));
    CHECK_FALSE(mark.Step(std::nullopt, true, t + 900 * kMs));
    CHECK_FALSE(mark.Step(std::nullopt, false, t + 910 * kMs));
    // One that lasts: once, over what our game said last.
    CHECK_FALSE(mark.Step(std::nullopt, true, t + 1'000 * kMs));
    auto sent = mark.Step(std::nullopt, true, t + 2'000 * kMs);
    REQUIRE(sent);
    CHECK(sent->health == 200);
    CHECK(sent->flags == (proto::kPresenceCombat | proto::kPresenceLoading));
    CHECK_FALSE(mark.Step(std::nullopt, true, t + 30'000 * kMs));
    // Our game speaks behind it (a new world's first tick): the bit stays.
    sent = mark.Step(proto::Presence{.health = 255}, true, t + 31'000 * kMs);
    REQUIRE(sent);
    CHECK(sent->flags == proto::kPresenceLoading);
    // Gone: what our game said last, without it.
    CHECK(mark.Step(std::nullopt, false, t + 32'000 * kMs) == proto::Presence{.health = 255});
    CHECK_FALSE(mark.Step(std::nullopt, false, t + 33'000 * kMs));
  }

  TEST_CASE("the HUD says the most important thing about the partner") {
    using proto::Life;
    using proto::Place;
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, false, 0) == Status::Up);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, false, proto::kPresenceMenu) ==
          Status::Menu);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, true, 0) == Status::Menu);
    CHECK(presence::StatusOf(Life::Up, Place::City, 3, 0, true, 0) == Status::Scene);
    CHECK(presence::StatusOf(Life::Up, Place::City, 2, 0, false, 0) == Status::Up);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, proto::kStorySpectating, false, 0) ==
          Status::Scene);
    CHECK(presence::StatusOf(Life::Up, Place::Cyberspace, 4, 0, false, 0) == Status::Elsewhere);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, proto::kStoryBraindance, false, 0) ==
          Status::Elsewhere);
    CHECK(presence::StatusOf(Life::Down, Place::Braindance, 4, 0, true, proto::kPresenceMenu) ==
          Status::Down);
    CHECK(presence::StatusOf(Life::Out, Place::City, 1, 0, false, 0) == Status::Out);
    // A remote view: said unless something weightier holds.
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, false, 0, true) == Status::Remote);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, true, 0, true) == Status::Menu);
    CHECK(presence::StatusOf(Life::Down, Place::City, 1, 0, false, 0, true) == Status::Down);
    CHECK(std::string(presence::NameOf(Status::Remote)) == "remote");
    // Nothing comes from its game: over what it last said, not over down or
    // out (a revive goes on).
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, false, 0, false, true) == Status::Silent);
    CHECK(presence::StatusOf(Life::Up, Place::City, 3, 0, true, proto::kPresenceMenu, true, true) ==
          Status::Silent);
    CHECK(presence::StatusOf(Life::Down, Place::City, 1, 0, false, 0, false, true) == Status::Down);
    CHECK(presence::StatusOf(Life::Out, Place::City, 1, 0, false, 0, false, true) == Status::Out);
    CHECK(std::string_view(presence::NameOf(Status::Silent)) == "silent");
    // Behind a loading screen: over what stood when it came up; silent, down
    // and out say more. A game that knows nothing of the bit never sets it.
    const std::uint8_t loading = proto::kPresenceLoading | proto::kPresenceMenu;
    CHECK(presence::StatusOf(Life::Up, Place::City, 3, 0, false, loading) == Status::Loading);
    CHECK(presence::StatusOf(Life::Up, Place::City, 1, 0, false, loading, false, true) ==
          Status::Silent);
    CHECK(presence::StatusOf(Life::Down, Place::City, 1, 0, false, loading) == Status::Down);
    CHECK(std::string_view(presence::NameOf(Status::Loading)) == "loading");
    CHECK(std::string_view(presence::NameOf(Status::Scene)) == "scene");
  }

  TEST_CASE("the partner's bearing from the camera") {
    const proto::Vec3 camera{10.f, 10.f, 2.f};
    const proto::Vec3 north{0.f, 1.f, 0.f};
    const float half = 40.f * kPi / 180.f;

    auto ahead = presence::BearingOf(camera, north, half, {10.f, 30.f, 2.f});
    CHECK(ahead.distance == doctest::Approx(20.f));
    CHECK(ahead.angle == doctest::Approx(0.f));
    CHECK(ahead.inView);
    CHECK(ahead.side == 0);

    auto right = presence::BearingOf(camera, north, half, {40.f, 10.f, 2.f});
    CHECK(right.angle == doctest::Approx(kPi / 2.f));
    CHECK(!right.inView);
    CHECK(right.side == 1);

    auto left = presence::BearingOf(camera, north, half, {-20.f, 12.f, 2.f});
    CHECK(left.angle < 0.f);
    CHECK(left.side == 3);

    auto behind = presence::BearingOf(camera, north, half, {11.f, -50.f, 2.f});
    CHECK(!behind.inView);
    CHECK(behind.side == 2);

    // Ahead but far above the frame: not in view, and the arrow points ahead.
    auto above = presence::BearingOf(camera, north, half, {10.f, 20.f, 40.f});
    CHECK(!above.inView);
    CHECK(above.side == 0);
    CHECK(above.pitch > 1.f);

    // The camera's length and tilt do not matter to the heading.
    auto tilted = presence::BearingOf(camera, {0.f, 5.f, -2.f}, half, {40.f, 10.f, 2.f});
    CHECK(tilted.angle == doctest::Approx(kPi / 2.f));
  }

  TEST_CASE("a point of the world on the screen, for the nameplate") {
    const proto::Vec3 camera{0.f, 0.f, 1.7f};
    const proto::Vec3 north{0.f, 2.f, 0.f}, east{3.f, 0.f, 0.f};
    const float half = 45.f * kPi / 180.f; // horizontal: the frame's edge is at 45°
    const float aspect = 16.f / 9.f;

    const auto centre =
        presence::ProjectOf(camera, north, east, half, false, aspect, {0.f, 10.f, 1.7f});
    CHECK(centre.visible);
    CHECK(centre.x == doctest::Approx(0.5f));
    CHECK(centre.y == doctest::Approx(0.5f));

    // To the right and above: right of the centre, and nearer the top.
    const auto upRight =
        presence::ProjectOf(camera, north, east, half, false, aspect, {5.f, 10.f, 3.7f});
    CHECK(upRight.visible);
    CHECK(upRight.x == doctest::Approx(0.75f));
    CHECK(upRight.y < 0.5f);
    // The right edge of the frame is 45° off the axis.
    CHECK(presence::ProjectOf(camera, north, east, half, false, aspect, {10.f, 10.f, 1.7f}).x ==
          doctest::Approx(1.f));
    CHECK_FALSE(
        presence::ProjectOf(camera, north, east, half, false, aspect, {11.f, 10.f, 1.7f}).visible);
    // Behind the camera: never drawn (no mirrored plate).
    CHECK_FALSE(
        presence::ProjectOf(camera, north, east, half, false, aspect, {0.f, -10.f, 1.7f}).visible);

    // The same half angle read as vertical makes the frame wider.
    const auto wide =
        presence::ProjectOf(camera, north, east, half, true, aspect, {5.f, 10.f, 1.7f});
    CHECK(wide.x < 0.75f);
    CHECK(wide.x > 0.5f);
    // The top edge of a vertical 45° half angle.
    CHECK(presence::ProjectOf(camera, north, east, half, true, aspect, {0.f, 10.f, 11.7f}).y ==
          doctest::Approx(0.f).epsilon(0.001));

    // A camera with no direction draws nothing.
    CHECK_FALSE(
        presence::ProjectOf(camera, {}, east, half, false, aspect, {0.f, 10.f, 1.7f}).visible);
  }

  TEST_CASE("distances and the nameplate's fade") {
    CHECK(presence::RoundedMetres(12.4f) == 12);
    CHECK(presence::RoundedMetres(999.4f) == 999);
    CHECK(presence::RoundedMetres(1234.f) == 1200);
    CHECK(presence::RoundedMetres(-3.f) == 0);

    CHECK(presence::NameplateOpacity(3.f) == 1.f);
    CHECK(presence::NameplateOpacity(16.f) == doctest::Approx(0.5f));
    CHECK(presence::NameplateOpacity(25.f) == 0.f);
  }

  TEST_CASE("nameplates near, always or off") {
    using presence::Nameplates;
    const auto near = [](float d) { return presence::NameplateLookOf(d, Nameplates::Near); };
    const auto always = [](float d) { return presence::NameplateLookOf(d, Nameplates::Always); };
    // near: today's, full size while shown.
    CHECK(near(3.f) == presence::PlateLook{1.f, 1.f});
    CHECK(near(16.f).opacity == doctest::Approx(0.5f));
    CHECK(near(16.f).scale == 1.f);
    CHECK(near(25.f).opacity == 0.f);
    // always: the same up close, then smaller and fainter, never gone.
    CHECK(always(3.f) == presence::PlateLook{1.f, 1.f});
    CHECK(always(presence::kNameplateFull) == presence::PlateLook{1.f, 1.f});
    const auto mid = always(81.f);
    CHECK(mid.opacity == doctest::Approx((1.f + presence::kNameplateFarOpacity) / 2.f));
    CHECK(mid.scale == doctest::Approx((1.f + presence::kNameplateFarScale) / 2.f));
    CHECK(always(40.f).scale > always(100.f).scale);
    CHECK(always(40.f).opacity > always(100.f).opacity);
    CHECK(always(presence::kNameplateFar).scale == doctest::Approx(presence::kNameplateFarScale));
    CHECK(always(2000.f) == always(presence::kNameplateFar)); // a floor, never gone
    CHECK(always(2000.f).opacity > 0.f);
    // off: never.
    CHECK(presence::NameplateLookOf(3.f, Nameplates::Off).opacity == 0.f);
  }

  TEST_CASE("the sign over a V that stands in a menu or a remote view") {
    using presence::Status;
    CHECK(presence::StandingSignOpacity(Status::Menu, 3.f) == 1.f);
    CHECK(presence::StandingSignOpacity(Status::Remote, 3.f) == 1.f);
    CHECK(presence::StandingSignOpacity(Status::Silent, 3.f) == 1.f);
    CHECK(presence::StandingSignOpacity(Status::Loading, 3.f) == 1.f);
    CHECK(presence::StandingSignOpacity(Status::Menu, 16.f) == doctest::Approx(0.5f));
    CHECK(presence::StandingSignOpacity(Status::Menu, 25.f) == 0.f);
    // Every other state has its own look (down, a scene) or none.
    for (const auto other :
         {Status::Up, Status::Down, Status::Out, Status::Elsewhere, Status::Scene})
      CHECK(presence::StandingSignOpacity(other, 3.f) == 0.f);
  }

  TEST_CASE("no plate over a V seated in our car or a car nearby") {
    // In our own car, whatever the camera's distance (a chase camera, a drone).
    CHECK(presence::SeatedPlateHidden(true, true, 5.7f));
    CHECK(presence::SeatedPlateHidden(true, true, 300.f));
    // In a car of its own: hidden near, its plate again from kNameplateGone
    // (the `always` mode's far label).
    CHECK(presence::SeatedPlateHidden(true, false, 8.f));
    CHECK(presence::SeatedPlateHidden(true, false, std::nanf("")));
    CHECK_FALSE(presence::SeatedPlateHidden(true, false, presence::kNameplateGone));
    CHECK_FALSE(presence::SeatedPlateHidden(true, false, 80.f));
    // On foot: the plate as ever.
    CHECK_FALSE(presence::SeatedPlateHidden(false, false, 3.f));
    CHECK_FALSE(presence::SeatedPlateHidden(false, true, 3.f));
  }

  TEST_CASE("the marker leaves a partner's face and its nameplate alone") {
    // Its nameplate shows: that has the icon, the name and the distance.
    CHECK(presence::MarkerHidden(true, false, true, 12.f));
    CHECK(presence::MarkerHidden(true, true, true, 80.f));
    // On foot in the frame up close: nothing on the face, nameplates off too.
    CHECK(presence::MarkerHidden(false, false, true, 1.f));
    CHECK(presence::MarkerHidden(false, false, true, std::nanf("")));
    // Farther, behind us, or in a car (its roof): the marker.
    CHECK_FALSE(presence::MarkerHidden(false, false, true, presence::kMarkerFace));
    CHECK_FALSE(presence::MarkerHidden(false, false, false, 2.f));
    CHECK_FALSE(presence::MarkerHidden(false, true, true, 2.f));
  }

  TEST_CASE("a world label writes its name only where it fits") {
    constexpr float kWide = 16.f / 9.f;
    // Held at an edge by the game, wherever along it: the distance alone.
    for (const float x : {0.02f, 0.5f, 0.98f})
      CHECK_FALSE(presence::LabelNamed(true, x, "Al  4M", kWide, true));
    // In the open: the name.
    CHECK(presence::LabelNamed(false, 0.5f, "tandem-peer 2  25M", kWide, false));
    // Close to either side a short one still fits, a longer one does not.
    CHECK(presence::LabelNamed(false, 0.94f, "Al  4M", kWide, false));
    CHECK_FALSE(presence::LabelNamed(false, 0.94f, "tandem-peer 2  25M", kWide, false));
    CHECK_FALSE(presence::LabelNamed(false, 0.06f, "tandem-peer 2  25M", kWide, false));
    // The longest name shown: in the middle, not near the sides.
    const std::string longest(proto::kMaxShownNameBytes, 'W');
    CHECK(presence::LabelNamed(false, 0.5f, longest + "  999M", kWide, false));
    CHECK_FALSE(presence::LabelNamed(false, 0.8f, longest + "  999M", kWide, false));
    // Japanese letters: three bytes, twice as wide, not three times.
    CHECK(presence::LabelNamed(false, 0.96f, "\xE3\x83\xAC", kWide, false));
    // A wider frame: the same letters are a smaller share of it.
    CHECK(presence::LabelNamed(false, 0.94f, "tandem-peer 2  25M", 32.f / 9.f, false));
    // At the limit the name stays once written, and does not come back at once.
    const float limit = 0.98f - 18.f * presence::kLabelLetter * 0.5f + 0.005f;
    CHECK(presence::LabelNamed(false, limit, "tandem-peer 2  25M", kWide, true));
    CHECK_FALSE(presence::LabelNamed(false, limit, "tandem-peer 2  25M", kWide, false));
    // Its place not known, not held: in the frame, the name.
    CHECK(presence::LabelNamed(false, -1.f, "Rook  25M", kWide, false));
    CHECK(presence::LabelNamed(false, std::nanf(""), "Rook  25M", kWide, false));
  }

  TEST_CASE("the nameplate hangs over the head in every pose") {
    const proto::Vec3 feet{10.f, 20.f, 5.f};
    const auto standing = presence::PlatePoint(feet, {10.f, 20.1f, 6.7f}, true);
    CHECK(standing.z == doctest::Approx(7.f)); // as the 2 m of before
    // Lying: over the head on the ground, not 2 m up over the feet.
    const auto lying = presence::PlatePoint(feet, {11.6f, 20.f, 5.2f}, true);
    CHECK(lying.x == doctest::Approx(11.6f));
    CHECK(lying.z == doctest::Approx(5.5f));
    // Not read, or read at the world's origin: over the feet.
    const proto::Vec3 over{10.f, 20.f, 7.f};
    CHECK(presence::PlatePoint(feet, {11.6f, 20.f, 5.2f}, false) == over);
    CHECK(presence::PlatePoint(feet, {}, true) == over);
    CHECK(presence::PlatePoint(feet, {std::nanf(""), 0.f, 0.f}, true) == over);
  }

  TEST_CASE("a hit puppet flinches the way the hit went and comes back to rest") {
    const proto::Vec3 north{0.f, 1.f, 0.f};
    presence::Flinch flinch;
    CHECK(!flinch.Active(0));
    CHECK(flinch.At(123) == presence::Lean{});

    // Facing +Y, shot from the front: the bullet travels −Y.
    flinch.Hit(1.f, {0.f, -1.f, 0.f}, north, 1'000'000);
    CHECK(flinch.Active(1'000'000));
    const auto first = flinch.At(1'010'000);
    CHECK(first.pitch < -0.15f); // knocked back
    CHECK(std::abs(first.roll) < 1e-3f);
    for (std::uint64_t t = 1'000'000; t < 1'450'000; t += 16'000)
      CHECK(std::abs(flinch.At(t).pitch) <= presence::Flinch::kMaxAngle);
    // Nearly at rest before it ends: no pop.
    CHECK(std::abs(flinch.At(1'440'000).pitch) < 0.002f);
    CHECK(!flinch.Active(1'450'000));
    CHECK(flinch.At(1'450'000) == presence::Lean{});

    // From its left side (travelling +X, to its right): it rolls right.
    flinch.Hit(0.5f, {1.f, 0.f, 0.f}, north, 2'000'000);
    const auto side = flinch.At(2'010'000);
    CHECK(side.roll > 0.05f);
    CHECK(std::abs(side.pitch) < 1e-3f);

    // The same hit on a body facing −X: now from the front.
    flinch.Hit(0.5f, {1.f, 0.f, 0.f}, {-1.f, 0.f, 0.f}, 3'000'000);
    CHECK(flinch.At(3'010'000).pitch < -0.05f);

    // No direction known: from the front.
    flinch.Hit(0.5f, {}, north, 4'000'000);
    CHECK(flinch.At(4'010'000).pitch < -0.05f);

    // A light hit shows less than a heavy one, but shows.
    presence::Flinch light, heavy;
    light.Hit(0.f, {0.f, -1.f, 0.f}, north, 0);
    heavy.Hit(1.f, {0.f, -1.f, 0.f}, north, 0);
    const auto l = light.At(10'000), h = heavy.At(10'000);
    CHECK(std::abs(l.pitch) > 0.05f);
    CHECK(std::abs(l.pitch) < std::abs(h.pitch));
  }
}

TEST_CASE("a V's status visuals are one set, and a puppet starts and stops what changed") {
  using V = std::vector<std::uint64_t>;
  // Sorted, no repeats, no null id; at most the bound (the lowest kept).
  CHECK(presence::StatusSet({30, 0, 10, 30, 20}) == V{10, 20, 30});
  CHECK(presence::StatusSet({}).empty());
  V many;
  for (std::uint64_t i = proto::kMaxStatusVisuals + 4; i >= 1; --i)
    many.push_back(i);
  const auto capped = presence::StatusSet(many);
  REQUIRE(capped.size() == proto::kMaxStatusVisuals);
  CHECK(capped.front() == 1);
  CHECK(capped.back() == proto::kMaxStatusVisuals);

  // Burning, then camo too, then the burn ends, then nothing.
  const V none, burning{10}, both{10, 20}, camo{20};
  CHECK(presence::StatusDiff(none, burning) == presence::StatusChange{.started = {10}});
  CHECK(presence::StatusDiff(burning, both) == presence::StatusChange{.started = {20}});
  CHECK(presence::StatusDiff(both, camo) == presence::StatusChange{.ended = {10}});
  CHECK(presence::StatusDiff(camo, none) == presence::StatusChange{.ended = {20}});
  // The same set again: nothing to do (a resync's repeat replays nothing).
  CHECK(presence::StatusDiff(both, both) == presence::StatusChange{});
  // A vanished V: everything it showed ends.
  CHECK(presence::StatusDiff(both, none) == presence::StatusChange{.ended = {10, 20}});
}

TEST_CASE("a death in a seat plays the seat's animation, as VehicleDeathTask picks it") {
  // A bike, or a slot that is not a seat: thrown off, a ragdoll.
  CHECK(presence::SeatDeathType(true, true, true, false) == presence::kSeatDeathThrown);
  CHECK(presence::SeatDeathType(false, false, false, false) == presence::kSeatDeathThrown);
  // In combat: the driver's own death at the wheel, any other seat thrown.
  CHECK(presence::SeatDeathType(false, true, true, true) == presence::kSeatDeathDriverFighting);
  CHECK(presence::SeatDeathType(false, true, false, true) == presence::kSeatDeathThrown);
  // Out of combat (a street driver, a passenger): slumped where it sat.
  CHECK(presence::SeatDeathType(false, true, true, false) == presence::kSeatDeathSlumped);
  CHECK(presence::SeatDeathType(false, true, false, false) == presence::kSeatDeathSlumped);
}

// soak-host, 2026-12-22: npc 9 shot dead in its death animation (told to
// every copy), its forced ragdoll never made in 10 s.
TEST_CASE("an unread body whose copies play its death animation lies as they do") {
  CHECK(presence::UnreadLiesAsCopies(proto::kReactionDeath, false));
  // A ragdoll since (the copies fell their own way), none told, its end.
  CHECK_FALSE(presence::UnreadLiesAsCopies(proto::kReactionRagdoll, false));
  CHECK_FALSE(presence::UnreadLiesAsCopies(-1, false));
  CHECK_FALSE(presence::UnreadLiesAsCopies(proto::kReactionRagdollEnd, false));
  CHECK_FALSE(presence::UnreadLiesAsCopies(proto::kReactionTwitch, false));
  // In a vehicle seat: the fallback, as before.
  CHECK_FALSE(presence::UnreadLiesAsCopies(proto::kReactionDeath, true));
}

TEST_CASE("a material on a puppet's weapons follows its hands") {
  using presence::WeaponMaterialMoves;
  // Nothing changed: nothing to do.
  CHECK(WeaponMaterialMoves(10, 20, 10, 20) == 0);
  // A new right weapon: the old one off, the new one on.
  CHECK(WeaponMaterialMoves(10, 0, 11, 0) ==
        (presence::kWeaponOffRight | presence::kWeaponOnRight));
  // Drawn after the effect began, from empty hands: on only.
  CHECK(WeaponMaterialMoves(0, 0, 11, 0) == presence::kWeaponOnRight);
  // Put away: off only.
  CHECK(WeaponMaterialMoves(10, 20, 0, 20) == presence::kWeaponOffRight);
  // The same weapon moved to the other hand keeps it.
  CHECK(WeaponMaterialMoves(10, 0, 0, 10) == 0);
  // A second pistol drawn into the left hand.
  CHECK(WeaponMaterialMoves(10, 0, 10, 21) == presence::kWeaponOnLeft);
}

TEST_CASE("a dialog line reaching a body by two paths is voiced once") {
  presence::HeardLines heard;
  constexpr std::uint64_t kLine = 0x14CAC22F732B6000ULL;
  CHECK(heard.First(kLine, 1'000'000));
  // Its owner's NpcVoice line after scene replay's SceneLine: left.
  CHECK_FALSE(heard.First(kLine, 1'500'000));
  CHECK(heard.Heard(kLine, 2'000'000));
  CHECK(heard.First(kLine + 1, 2'000'000));
  // Said again long after (a repeated bark): voiced again.
  CHECK(heard.First(kLine, 1'000'000 + presence::HeardLines::kWindowUs));
  // No line: never voiced by this rule.
  CHECK_FALSE(heard.First(0, 1'000'000));
  CHECK_FALSE(heard.Heard(0, 1'000'000));
  // Bounded: the oldest goes first.
  presence::HeardLines many;
  for (std::uint64_t i = 1; i <= presence::HeardLines::kMax + 1; ++i)
    CHECK(many.First(i, 1'000'000));
  CHECK_FALSE(many.Heard(1, 1'000'000));
  CHECK(many.Heard(presence::HeardLines::kMax + 1, 1'000'000));
}

namespace {
// A skeleton for MatchBodies: each body a child of `parent` (-1 the root)
// at a fixed offset in its parent's frame, as a ragdoll's joints hold it;
// a pose turns every joint by its own angle.
struct Quat {
  float i, j, k, r;
};
Quat Mul(Quat a, Quat b) {
  return {
      a.r * b.i + a.i * b.r + a.j * b.k - a.k * b.j, a.r * b.j - a.i * b.k + a.j * b.r + a.k * b.i,
      a.r * b.k + a.i * b.j - a.j * b.i + a.k * b.r, a.r * b.r - a.i * b.i - a.j * b.j - a.k * b.k};
}
std::array<float, 3> Rotate(Quat q, std::array<float, 3> v) {
  const Quat p = Mul(Mul(q, {v[0], v[1], v[2], 0.f}), {-q.i, -q.j, -q.k, q.r});
  return {p.i, p.j, p.k};
}
Quat Turn(float x, float y, float z) { // a small rotation of about these angles
  const float n = std::sqrt(x * x + y * y + z * z);
  if (n == 0.f)
    return {0.f, 0.f, 0.f, 1.f};
  const float s = std::sin(n / 2) / n;
  return {x * s, y * s, z * s, std::cos(n / 2)};
}
constexpr int kParent[] = {-1, 0, 1, 2, 2, 4, 5, 2, 7, 8, 0, 10, 11, 0, 13, 14};
constexpr float kOffset[][3] = {
    {0, 0, 0},       {0, 0, .2f},      {0, .02f, .25f},  {0, 0, .2f},
    {.18f, 0, .05f}, {.29f, 0, 0},     {.27f, .01f, 0},  {-.18f, 0, .05f},
    {-.29f, 0, 0},   {-.27f, .01f, 0}, {.1f, 0, -.05f},  {0, .02f, -.45f},
    {0, 0, -.44f},   {-.1f, 0, -.05f}, {0, .02f, -.45f}, {0, 0, -.44f}};
std::vector<presence::BodyPose> Pose(float seed) {
  std::vector<presence::BodyPose> out;
  std::vector<Quat> rot;
  for (int b = 0; b < 16; ++b) {
    const float s = seed + static_cast<float>(b);
    const Quat joint =
        Turn(0.9f * std::sin(s * 1.7f), 0.8f * std::cos(s * 2.3f), 0.7f * std::sin(s * 0.9f));
    if (kParent[b] < 0) {
      rot.push_back(joint);
      out.push_back({1.f, 2.f, 3.f, joint.i, joint.j, joint.k, joint.r});
      continue;
    }
    const auto &p = out[static_cast<std::size_t>(kParent[b])];
    const Quat pr = rot[static_cast<std::size_t>(kParent[b])];
    const auto at = Rotate(pr, {kOffset[b][0], kOffset[b][1], kOffset[b][2]});
    const Quat q = Mul(pr, joint);
    rot.push_back(q);
    out.push_back({p.x + at[0], p.y + at[1], p.z + at[2], q.i, q.j, q.k, q.r});
  }
  return out;
}
std::vector<presence::BodyPose> Without(std::vector<presence::BodyPose> bodies,
                                        std::vector<std::size_t> drop) {
  for (auto it = drop.rbegin(); it != drop.rend(); ++it)
    bodies.erase(bodies.begin() + static_cast<std::ptrdiff_t>(*it));
  return bodies;
}
std::vector<std::size_t> AllBut(std::size_t n, std::vector<std::size_t> drop) {
  std::vector<std::size_t> out;
  for (std::size_t i = 0; i < n; ++i)
    if (std::find(drop.begin(), drop.end(), i) == drop.end())
      out.push_back(i);
  return out;
}
} // namespace

TEST_CASE("corpses: a copy with fewer bodies is matched to its owner's by its joints") {
  const auto owner = Pose(0.f);
  const auto other = Pose(5.f); // the copy's own fall: another pose
  // The same count: every body as it is.
  CHECK(presence::MatchBodies(owner, other) == AllBut(16, {}));
  // A lower arm cut (its forearm and hand), a leg's foot, the head.
  for (const std::vector<std::size_t> &drop :
       {std::vector<std::size_t>{5, 6}, {8, 9}, {12}, {15}, {3}, {11, 12}, {5, 6, 15}}) {
    CAPTURE(drop.size());
    CHECK(presence::MatchBodies(owner, Without(other, drop)) == AllBut(16, drop));
  }
  // Out of order (no rig of ours): none, the fallback stays.
  auto shuffled = Without(other, {5, 6});
  std::reverse(shuffled.begin(), shuffled.end());
  CHECK_FALSE(presence::MatchBodies(owner, shuffled).has_value());
  // More missing than kMaxMissingBodies, more than told, none.
  CHECK_FALSE(presence::MatchBodies(owner, Without(other, {1, 2, 3, 4, 5})).has_value());
  CHECK_FALSE(presence::MatchBodies(Without(owner, {5}), other).has_value());
  CHECK_FALSE(presence::MatchBodies(owner, {}).has_value());
}

namespace {
// Real gangers' corpses as their owners told them (cm from the body, the
// quaternion x 32767): two whole, one with its left arm cut, one with its
// right leg cut (2026-12-22 to 27, the night's logs).
constexpr std::int16_t kWhole[][7] = {
    {0, 0, 9, 24240, -314, 3433, -21776},       {1, 1, 9, -15561, -9815, 16789, 21292},
    {0, 0, 9, 16038, -17301, 18072, -13805},    {7, -1, 10, 23744, -4780, -616, -22061},
    {5, 10, 10, -2440, 19882, -25260, -5862},   {-4, -9, 9, -2359, -22381, 23543, 3600},
    {15, -2, 8, 24146, 1857, 5404, -21401},     {-35, 19, 25, 1476, 20940, -24727, -4645},
    {-45, 2, 11, -6857, -23260, 20706, 7542},   {23, -4, 11, 24023, 4983, 5876, -20910},
    {34, -4, 17, -24121, -9045, 6610, 19141},   {34, -4, 17, 21417, -6747, 11433, -20946},
    {34, -4, 17, 24523, 775, 2196, -21608},     {50, 9, 17, -7681, -20883, 23981, 1863},
    {47, -18, 21, -19166, 6690, -15975, 20159}, {54, -5, 19, 24305, -2706, -4734, -21289},
    {26, 20, 10, -4112, -22311, 23594, 1507},   {59, -41, 30, -4958, 19345, 10096, 23936},
    {-81, 32, 30, 5292, 19972, -25350, -2041},  {-82, 29, 14, -9362, -22069, 21370, 6502},
    {2, 25, 7, -19307, -16368, 15438, 13952},   {62, -33, 5, 5919, 7957, 17422, 25919}};
constexpr std::int16_t kLeftArmCut[][7] = {
    {0, 0, 10, 19977, 3856, 2820, -25530},     {0, 0, 10, -17445, -18664, 9209, 18336},
    {-1, 0, 10, 15457, -16235, 13620, -19639}, {10, 0, 13, 20324, 917, -1020, -25666},
    {2, 7, 13, 5696, 25076, -20288, 900},      {0, -10, 8, 204, -25451, 20618, -897},
    {17, 1, 13, 20153, 2784, 1346, -25651},    {-40, 17, 3, 1025, 26003, -19147, -5464},
    {-44, -12, 6, 3625, -25854, 19723, -1763}, {26, 2, 15, 19977, 5186, 327, -25448},
    {38, 4, 18, -18190, -11121, 12226, 21671}, {37, 4, 18, 19694, -8842, 3751, -24363},
    {37, 4, 18, 20573, 1052, -4862, -25014},   {50, 25, 19, -10169, -11569, 25918, 12833},
    {59, -8, 12, 7998, -25444, 17963, -6298},  {58, 10, 15, 12376, 11676, -21673, -17733},
    {35, -25, 11, 1894, -25884, 19210, -5576}, {-80, 28, 12, 16249, 20459, -19772, 333},
    {-85, -22, 8, 103, -26084, 18749, -6465},  {10, -33, 6, -5549, -26647, 18235, 565}};
constexpr std::int16_t kWholeToo[][7] = {
    {0, 0, 12, 19176, 13209, -14434, -17976},    {0, 0, 12, -4666, -23446, 21989, 4322},
    {0, 0, 12, 23748, -2675, 2761, -22247},      {2, 7, 12, 21297, 9422, -17492, -15012},
    {-7, 3, 12, -11804, 17295, -19812, 15579},   {7, -2, 13, 14900, -19288, 18115, -12309},
    {4, 13, 9, 17953, 14839, -12777, -19181},    {-20, -38, 10, -12666, 17564, -21172, 12510},
    {-6, -43, 15, 13651, -20983, 18390, -10433}, {6, 22, 9, 16857, 16029, -11369, -20083},
    {10, 33, 12, -12848, -19236, 20109, 11585},  {10, 33, 12, 22724, 5371, -6501, -22050},
    {10, 33, 12, 19352, 12900, -14662, -17827},  {1, 52, 11, 6781, -23583, 20926, -5803},
    {28, 43, 11, 19826, -18617, 12025, -13763},  {15, 52, 10, 16610, 15108, -18260, -15366},
    {-22, 37, 11, 3355, -24165, 20404, -7882},   {30, 16, 10, 13366, -22580, 14367, -13369},
    {-39, -81, 14, -8989, 19916, -16858, 17665}, {-27, -84, 18, 190, -25071, 10190, -18473},
    {-44, 26, 5, -7229, -25217, 19190, 4159},    {21, -7, 5, 9947, -25031, 17209, -7213}};
constexpr std::int16_t kRightLegCut[][7] = {
    {1, -1, 15, -4266, 6596, -31275, -5817},    {0, 0, 15, 22823, -13614, 17666, 7442},
    {1, -1, 15, 26094, 11154, -15977, 3622},    {-9, 2, 18, -3245, 7154, -31791, -1131},
    {1, -3, 22, -27864, 15141, 3530, 7452},     {3, 3, 9, 29871, 9636, 8663, -3676},
    {-16, 2, 19, -3891, 6842, -31548, -4059},   {25, -35, 5, -14362, -27475, -10608, -107},
    {33, 24, 33, 12179, 28998, 8243, 4063},     {-25, 4, 22, -8507, 6203, -29782, -8711},
    {-34, 9, 29, 18551, -9499, 25284, -130},    {-34, 9, 29, 5391, 4719, -31530, -5309},
    {-34, 9, 29, -7086, 7787, -30925, -2544},   {-42, 0, 51, 31261, -2400, -9320, -1954},
    {-56, 18, 22, 28923, -5997, -5125, -13226}, {-55, 10, 39, -574, 7694, -31836, -802},
    {-18, -3, 35, -5551, -31079, 4389, 7595},   {-30, 12, 10, 28641, -7459, 20, -14062},
    {-1, -4, 17, -22624, -21394, -10189, 586},  {-41, 8, 45, -11010, -29520, 5323, 7261},
    {-6, 1, 5, 29380, -3291, 162, -14130}};

// Scenario corpse-limbs (2026-12-27): a right arm, a left leg and a right leg
// cut clean, each with a whole one its joints alone cannot be matched to.
constexpr std::int16_t kWholeForArm[][7] = {
    {0, 0, 51, -12557, 21790, 368, -21002},      {-1, -1, 52, 10606, -24796, -16829, 7946},
    {0, 0, 52, -18420, -133, -7488, -26044},     {2, -7, 61, -9000, 23484, -2917, -20801},
    {-8, -9, 52, 6778, 24153, 16793, 12742},     {10, 4, 55, -3246, -17626, -21469, -17075},
    {1, -9, 68, -10747, 22742, -1325, -20957},   {-37, 24, 35, -23817, 17961, -334, 13555},
    {-11, 42, 34, 15711, -11929, 4879, -25705},  {1, -12, 77, -11158, 22651, -915, -20863},
    {2, -18, 88, 8376, -30095, 617, 9871},       {2, -18, 88, -5698, 14458, -6875, -28016},
    {2, -18, 88, -6401, 24426, -5070, -20258},   {-18, -31, 104, 2083, -27610, -3508, -17168},
    {17, -12, 111, -3043, 14429, 10277, 27397},  {-2, -20, 114, 260, 25145, -10266, -18329},
    {-32, -31, 74, 689, -26868, -5027, -18057},  {30, 3, 85, -1975, 16906, 11401, 25573},
    {-19, -12, 15, 2193, 29999, 10597, 7524},    {21, 15, 16, -1394, -21391, -18159, -16865},
    {-43, -27, 49, 4318, -27143, -2429, -17674}, {37, 16, 61, -4842, 19810, 8858, 24069}};
constexpr std::int16_t kRightArmCut[][7] = {
    {0, 0, 16, -27078, 18346, -1541, -1233},    {0, 0, 16, 13817, -19845, -11173, -19082},
    {0, 0, 16, -7483, 21437, -9840, -21478},    {4, -9, 18, -24069, 22146, -1707, -991},
    {0, -1, 8, 490, 358, 17480, 27709},         {0, 1, 25, 4488, -406, -12096, -30117},
    {4, -17, 19, -26027, 19808, -1617, -1137},  {18, 39, 8, 68, 663, -20032, 25922},
    {32, 31, 19, 7917, -3473, -579, -31601},    {7, -26, 20, -28481, 16072, -1541, -1364},
    {13, -36, 21, 23493, -20029, -8975, -6325}, {13, -36, 21, -22198, 19054, -12226, -8271},
    {13, -36, 21, -24666, 21472, -1770, -1059}, {17, -55, 6, -406, -563, 25443, 20636},
    {14, -51, 41, -1920, 4810, -25313, -20152}, {16, -59, 24, -23865, 22403, 880, 1212},
    {10, -27, 6, -151, 527, 31961, 7203},       {28, -1, 6, -193, 1466, -9202, 31414},
    {73, 30, 10, 6768, -5516, -10193, -29892},  {-15, -15, 5, -2170, 1060, 32266, 5173}};
constexpr std::int16_t kWholeForLeft[][7] = {
    {0, 0, 44, 4417, 19030, 24075, 10603},         {0, 0, 44, -22483, -7882, -13216, -18205},
    {-1, -1, 43, -7227, 6275, 29131, -11552},      {-6, 4, 42, 7883, 17873, 25618, 5985},
    {5, 7, 47, 25932, -8699, -7641, 16345},        {-7, -7, 40, -25726, -5245, 13580, -14139},
    {-12, 9, 43, 2734, 19327, 23032, 12736},       {38, -21, 42, 15348, 10652, -25678, -8081},
    {20, -10, 6, -5829, -25159, 19319, 5786},      {-18, 14, 40, 213, 19173, 20355, 17078},
    {-24, 22, 33, -11074, -12091, -20315, -19803}, {-24, 22, 33, -5200, 23047, 21967, 5737},
    {-23, 22, 33, 3496, 18850, 22977, 13348},      {-24, 43, 32, -10997, -8563, -16043, -24941},
    {-42, 22, 23, -18667, 24214, 11581, 2191},     {-37, 36, 26, -1842, 21267, 21889, 11785},
    {-14, 68, 31, -10594, -10298, -16007, -24478}, {-51, 1, 10, -13905, 28191, 9057, -1892},
    {17, 11, 16, 17384, 1932, -26671, 7509},       {-22, 11, 9, -4452, -25026, 20179, 4514},
    {-6, 92, 27, -4377, -18034, -17151, -20860},   {-67, -18, 7, -18146, 25853, 8145, -3117}};
constexpr std::int16_t kLeftLegCut[][7] = {
    {0, 0, 15, -19548, 13199, 17242, -14834},    {0, 0, 15, 2653, -10449, -30846, 2451},
    {0, 0, 15, -30945, -1386, -835, -10653},     {1, -10, 12, -17383, 15943, 14860, -17219},
    {-8, -2, 14, 21221, 9956, 22380, 4831},      {8, 1, 15, -19745, -7073, -23929, -7821},
    {2, -17, 12, -18759, 14273, 16387, -15797},  {1, 28, 50, -5726, -20808, 2280, -24551},
    {3, -26, 11, -19101, 13823, 16631, -15529},  {5, -37, 9, 8809, -22476, -19293, 10896},
    {5, -38, 8, -20771, 9200, 5246, -23024},     {5, -38, 8, -15931, 17382, 13169, -18556},
    {-11, -57, 12, 2786, 18464, 24770, 10556},   {24, -52, 13, -21030, -12884, -8858, -19671},
    {8, -61, 13, -17217, 16078, 14293, -17733},  {-33, -40, 5, 6124, 15199, 25690, 12050},
    {40, -28, 9, -20294, -15599, -9315, -18213}, {9, 32, 8, -12428, -12120, -10377, -25781},
    {-51, -20, 4, 6459, 15305, 24782, 13549},    {51, -3, 5, -21761, -13706, -11031, -17047}};
constexpr std::int16_t kWholeForRight[][7] = {
    {0, 0, 29, -29833, -182, 2800, -13259},    {0, 0, 29, 16207, -2517, -24435, 14408},
    {1, 1, 30, -21289, -4225, -19327, -15135}, {7, 0, 28, -29350, 5338, 334, -13552},
    {-2, -6, 21, 7059, 15144, 26774, -8813},   {3, 7, 37, 1005, -13037, -29185, -7137},
    {15, -2, 29, -29675, -2836, 4009, -12998}, {-35, -17, 47, -7279, 13739, 18178, 22394},
    {-36, 23, 27, 6685, -6137, -8505, -30315}, {23, -2, 27, -28653, -7673, 6929, -12075},
    {33, 2, 20, 25348, -1756, -15407, 13810},  {33, 1, 20, -29475, -7654, -6179, -10398},
    {33, 1, 20, -29531, -2647, 4763, -13110},  {44, -8, 7, 3840, -13633, -28431, 8047},
    {50, 12, 24, 29326, 9827, 3149, 10354},    {52, 2, 13, -28427, -450, 8916, -13635},
    {21, -22, 7, 6379, -14433, -26780, 10368}, {71, 29, 23, 29417, 8008, 1498, 11914},
    {-33, 10, 9, -1413, 11915, 25800, 16251},  {1, 42, 6, 2257, -5169, -24378, -21156},
    {3, -40, 6, 6211, -14497, -27386, 8657},   {94, 41, 21, 28922, 1743, -7097, 13556}};
constexpr std::int16_t kRightLegClean[][7] = {
    {0, 0, 10, -21641, 8516, 11481, -20026},     {0, 0, 10, 4867, -12317, -28206, 10135},
    {0, 0, 10, -28817, -9241, -3144, -12164},    {6, -7, 8, -20151, 11611, 8421, -21491},
    {-7, -6, 9, 17726, 17262, 21458, 1015},      {7, 5, 9, -17126, -13805, -24178, -2280},
    {11, -13, 10, -21129, 9727, 10329, -20639},  {-25, 21, 40, -2866, 23829, 16733, 14753},
    {17, -21, 9, -21321, 9276, 12005, -19722},   {24, -31, 8, 13564, -20285, -15377, 15549},
    {24, -31, 8, -21620, 4004, -711, -24284},    {24, -31, 8, -19019, 13370, 7787, -21739},
    {19, -54, 13, 7430, 26554, 16019, 7531},     {48, -34, 13, -17463, -18469, -11570, -17138},
    {37, -49, 14, -19858, 12280, 10222, -20593}, {-4, -37, 8, 18222, 20532, 17829, 1483},
    {51, -6, 7, -18209, -19814, -14461, -11849}, {-50, 35, 8, 5673, 23983, 20240, 7526},
    {-14, -17, 23, 23908, 17831, 11758, 6774},   {48, 21, 8, -15887, -21076, -9573, -16896}};
template <std::size_t N> std::vector<presence::BodyPose> Told(const std::int16_t (&rows)[N][7]) {
  std::vector<presence::BodyPose> out;
  for (const auto &r : rows) {
    const float n = std::sqrt(float(r[3]) * r[3] + float(r[4]) * r[4] + float(r[5]) * r[5] +
                              float(r[6]) * r[6]);
    out.push_back(
        {r[0] / 100.f, r[1] / 100.f, r[2] / 100.f, r[3] / n, r[4] / n, r[5] / n, r[6] / n});
  }
  return out;
}
} // namespace

TEST_CASE("corpses: a known cut settles a tie, and only a tie") {
  using V = std::vector<std::size_t>;
  constexpr std::uint32_t kLeftArm = 1, kRightArm = 2, kLeftLeg = 4, kRightLeg = 8, kHead = 16,
                          kBody = 32;
  // What a cut takes, where a log has shown it.
  using presence::CutBodies;
  CHECK(CutBodies(22, kLeftArm, 2) == V{16, 20});
  CHECK(CutBodies(22, kRightArm, 2) == V{17, 21});
  CHECK(CutBodies(22, kLeftLeg, 2) == V{7, 18});
  CHECK(CutBodies(22, kRightLeg, 2) == V{8, 19});
  CHECK(CutBodies(22, kRightLeg, 1) == V{19}); // coarse
  CHECK(CutBodies(22, kLeftArm | kRightLeg, 4) == V{8, 16, 19, 20});
  CHECK(CutBodies(22, kLeftArm | kRightLeg, 3) == V{16, 19, 20});
  // A head takes no body of its own.
  CHECK(CutBodies(22, kHead, 0).empty());
  CHECK(CutBodies(22, kHead | kLeftLeg, 2) == V{7, 18});
  // Another count than the cuts', no cut, the body, no limb, another rig.
  for (const std::size_t missing : {0, 1, 3, 4})
    CHECK(CutBodies(22, kLeftArm, missing).empty());
  for (const auto limbs : {0u, kBody, kLeftArm | kBody, kLeftArm | 64u, kHead})
    CHECK(CutBodies(22, limbs, 2).empty());
  CHECK(CutBodies(16, kLeftArm, 2).empty());

  // The joints alone cannot say it for these two: refused until now.
  const auto whole = Told(kWhole), arm = Told(kLeftArmCut);
  CHECK_FALSE(presence::MatchBodies(whole, arm).has_value());
  CHECK(presence::MatchBodies(whole, arm, V{16, 20}) == AllBut(22, {16, 20}));
  const auto too = Told(kWholeToo), leg = Told(kRightLegCut);
  CHECK_FALSE(presence::MatchBodies(too, leg).has_value());
  CHECK(presence::MatchBodies(too, leg, V{19}) == AllBut(22, {19}));

  // The three of corpse-limbs.
  const auto settles = [&](const auto &all, const auto &rest, std::uint32_t limb) {
    const auto lacks = CutBodies(all.size(), limb, all.size() - rest.size());
    CAPTURE(limb);
    CHECK_FALSE(presence::MatchBodies(all, rest).has_value());
    CHECK(presence::MatchBodies(all, rest, lacks) == AllBut(22, lacks));
  };
  settles(Told(kWholeForArm), Told(kRightArmCut), kRightArm);
  settles(Told(kWholeForLeft), Told(kLeftLegCut), kLeftLeg);
  settles(Told(kWholeForRight), Told(kRightLegClean), kRightLeg);

  // A cut that is none of the best, of another count, or no body: as before.
  for (const auto &cut : {V{17, 21}, V{19}, V{16, 22}, V{}})
    CHECK_FALSE(presence::MatchBodies(whole, arm, cut).has_value());
  // It never beats the better drop.
  const auto owner = Pose(0.f);
  CHECK(presence::MatchBodies(owner, Without(Pose(5.f), {5, 6}), V{8, 9}) == AllBut(16, {5, 6}));
}

TEST_CASE(
    "what a message says is played on any frame, what the body's motion shows only with time") {
  // Heard from messages: a frame with no time since the last (a stall, a
  // second tick at one instant) still plays them (presence-audio
  // 2026-12-22: a draw on such a tick was dropped).
  for (const auto kind : {Kind::Draw, Kind::Holster, Kind::Hurt, Kind::Down, Kind::Up,
                          Kind::AbilityOn, Kind::AbilityOff})
    CHECK_FALSE(presence::FromMotion(kind));
  // Heard from the body's motion: only with time.
  for (const auto kind :
       {Kind::Step, Kind::Jump, Kind::Land, Kind::Climb, Kind::Vault, Kind::Dash, Kind::SlideEnd,
        Kind::WaterEnter, Kind::WaterExit, Kind::Dive, Kind::Surface, Kind::Stroke})
    CHECK(presence::FromMotion(kind));
}

TEST_CASE("a draw soon after a holster is heard, on a frame of no time too") {
  Observer seen;
  seen.Held(0x1234);
  seen.Health(100);
  CHECK(seen.Take().empty());
  seen.Held(0);
  seen.Held(0x1234);
  const auto events = seen.Take();
  REQUIRE(events.size() == 2);
  CHECK(events[0].kind == Kind::Holster);
  CHECK(events[1].kind == Kind::Draw);
  CHECK_FALSE(presence::FromMotion(events[1].kind));
}

TEST_CASE("presence: a partner's eyes glow on a call, scanning and hacking, one at a time") {
  using presence::Eyes;
  using presence::Status;
  const auto eyes = [](std::uint8_t flags, std::uint8_t abilities, bool uploads,
                       Status status = Status::Up, bool hidden = false) {
    return presence::EyesOf(status, hidden, flags, abilities, uploads);
  };
  CHECK(eyes(0, 0, false) == Eyes::None);
  CHECK(eyes(proto::kPresenceCall, 0, false) == Eyes::Call);
  CHECK(eyes(0, proto::kTimeScanning, false) == Eyes::Scan);
  CHECK(eyes(0, 0, true) == Eyes::Hack);
  CHECK(eyes(0, proto::kTimeHacking, false) == Eyes::Hack); // a device, a car
  CHECK(eyes(0, proto::kTimeHacking | proto::kTimeScanning, false) == Eyes::Hack);
  // Nothing else its game says lights them.
  CHECK(eyes(static_cast<std::uint8_t>(~proto::kPresenceCall),
             static_cast<std::uint8_t>(~(proto::kTimeScanning | proto::kTimeHacking)),
             false) == Eyes::None);
  // A hack is sent from the scanner, a call goes on behind both.
  CHECK(eyes(proto::kPresenceCall, proto::kTimeScanning, true) == Eyes::Hack);
  CHECK(eyes(proto::kPresenceCall, proto::kTimeScanning, false) == Eyes::Scan);
  // The call goes on in a menu; down, out, away, in a scene, looking through a
  // camera, silent, loading or not drawn: dark at once.
  CHECK(eyes(proto::kPresenceCall, 0, false, Status::Menu) == Eyes::Call);
  for (const auto status : {Status::Down, Status::Out, Status::Elsewhere, Status::Scene,
                            Status::Remote, Status::Silent, Status::Loading})
    CHECK(eyes(proto::kPresenceCall, proto::kTimeScanning, true, status) == Eyes::Cut);
  CHECK(eyes(proto::kPresenceCall, 0, true, Status::Up, true) == Eyes::Cut);
}

TEST_CASE("corpses: one that lies apart is seen to as our V comes near, not under its eyes") {
  using presence::SettleBody;
  using enum presence::SettleStep;
  // Too far, or no body: left.
  for (const float metres : {-1.f, 70.5f, 82.f, std::nanf("")})
    CHECK(SettleBody(metres, false, 0, -1.f, 9.f) == Wait);
  // Past 25 m it is too small to be seen moving; nearer, out of the picture.
  CHECK(SettleBody(70.f, true, 0, -1.f, -1.f) == TryFar);
  CHECK(SettleBody(25.f, true, 0, -1.f, -1.f) == TryFar);
  CHECK(SettleBody(24.f, true, 0, -1.f, -1.f) == Wait);
  CHECK(SettleBody(24.f, false, 0, -1.f, -1.f) == Try);
  // Seen, but far off its place: put right all the same.
  CHECK(SettleBody(24.f, true, 0, -1.f, 0.9f) == Wait);
  CHECK(SettleBody(2.f, true, 0, -1.f, 1.1f) == Try);
  // Once a second; ten times near it. From farther it is tried for as long as
  // our V is there and not given up: nobody can tell from there how it lies.
  CHECK(SettleBody(20.f, false, 3, 0.5f, 0.f) == Wait);
  CHECK(SettleBody(20.f, false, 9, 1.f, 0.f) == Try);
  CHECK(SettleBody(20.f, false, 10, 1.f, 0.f) == Fail);
  CHECK(SettleBody(40.f, false, 10, 0.5f, 0.f) == Wait);
  CHECK(SettleBody(40.f, false, 10, 1.f, 0.f) == TryFar);
  CHECK(SettleBody(90.f, false, 10, 1.f, 0.f) == Wait);
}

TEST_CASE("corpses: a body off its place moves unseen, one hanging or sunk at once") {
  using presence::MayMoveBody, presence::OffBy;
  CHECK(OffBy(0.3f, 0.4f, 0.f) == doctest::Approx(0.5f));
  // Half a metre up or down is as a metre along the ground.
  CHECK(OffBy(0.f, 0.f, -0.6f) == doctest::Approx(1.2f));
  CHECK(MayMoveBody(5.f, false, 0.4f));
  CHECK_FALSE(MayMoveBody(5.f, true, 0.4f));
  CHECK_FALSE(MayMoveBody(5.f, true, -1.f));
  CHECK(MayMoveBody(5.f, true, OffBy(0.f, 0.f, 0.6f)));
  CHECK(MayMoveBody(5.f, true, 1.2f));
  CHECK(MayMoveBody(25.f, true, 0.4f));
}

TEST_CASE("corpses: of two who see a body, the lowest player's word, once") {
  const auto word = [](proto::PlayerId player, float x) {
    return proto::CorpseSeen{.player = player,
                             .npc = 7,
                             .position = {x, 0.f, 0.f},
                             .bodies = {{.rotation = {0, 0, 0, 32767}}}};
  };
  constexpr std::uint64_t kS = 1'000'000;
  presence::SeenRests seen;
  // Nobody asked: nothing kept.
  seen.Heard(word(2, 2.f), kS);
  CHECK_FALSE(seen.Take(7, 5 * kS).has_value());
  for (const bool lowFirst : {false, true}) {
    CAPTURE(lowFirst);
    seen.Asked(7);
    CHECK_FALSE(seen.Take(7, 9 * kS).has_value());
    seen.Heard(lowFirst ? word(2, 2.f) : word(3, 3.f), 10 * kS);
    seen.Heard(lowFirst ? word(3, 3.f) : word(2, 2.f), 10 * kS + kS / 2);
    // (An ask is no answer.)
    seen.Heard({.player = 1, .npc = 7}, 10 * kS + kS / 2);
    CHECK_FALSE(seen.Take(7, 10 * kS + kS / 2).has_value());
    const auto rest = seen.Take(7, 11 * kS);
    REQUIRE(rest.has_value());
    CHECK(rest->npc == 7);
    CHECK(rest->position.x == 2.f);
    // Taken once: a later word, even a lower player's, changes nothing.
    seen.Heard(word(1, 1.f), 12 * kS);
    CHECK_FALSE(seen.Take(7, 20 * kS).has_value());
  }
}
