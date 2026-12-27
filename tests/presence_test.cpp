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
