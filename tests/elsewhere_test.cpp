#include "tandem/elsewhere.hpp"

#include <doctest/doctest.h>

#include <cmath>
#include <limits>

using namespace tandem;
using elsewhere::Sample;
using elsewhere::Tracker;
using proto::Place;

namespace {
constexpr std::uint64_t kFrameUs = 33'333;

// Our V walking at 1.5 m/s along X from `from`, a sample per frame.
struct Walk {
  Tracker tracker;
  std::uint64_t nowUs = 1'000'000;
  proto::Vec3 at{100.f, 200.f, 10.f};
  bool settled = false;
  bool mounted = false;
  Place place = Place::City;

  elsewhere::Body Step(float dx = 0.05f) {
    nowUs += kFrameUs;
    at.x += dx;
    return tracker.Feed({.timeUs = nowUs,
                         .position = at,
                         .orientation = {},
                         .mounted = mounted,
                         .settled = settled,
                         .place = place});
  }
  // A teleport: one sample far away.
  elsewhere::Body Jump(proto::Vec3 to) {
    at = to;
    return Step(0.f);
  }
  void For(std::uint64_t us) {
    const auto until = nowUs + us;
    while (nowUs < until)
      Step();
  }
};

const proto::Vec3 kVoid{-9000.f, 9000.f, -500.f};
} // namespace

TEST_CASE("a player as Johnny in place wears Johnny's body for the others") {
  using proto::Place;
  CHECK(elsewhere::WearsJohnny(Place::Johnny, 0));
  // A flashback took V away: nothing of it is here.
  CHECK_FALSE(elsewhere::WearsJohnny(Place::Johnny, proto::kElsewhereMoved));
  // V's body left sitting (moved and settled): V's body shows.
  CHECK_FALSE(
      elsewhere::WearsJohnny(Place::Johnny, proto::kElsewhereMoved | proto::kElsewhereSettled));
  for (const auto other : {Place::City, Place::Cyberspace, Place::Braindance, Place::Other})
    CHECK_FALSE(elsewhere::WearsJohnny(other, 0));
}

TEST_CASE("a puppet as Johnny: built as him, his glitch out, then V again") {
  using elsewhere::JohnnyStep;
  using elsewhere::JohnnyStepOf;
  CHECK(JohnnyStepOf(false, false, -1.f) == JohnnyStep::Keep);
  CHECK(JohnnyStepOf(true, false, -1.f) == JohnnyStep::Wear);
  CHECK(JohnnyStepOf(true, true, -1.f) == JohnnyStep::Keep);
  // V again: his glitch out first, V's body once it has played.
  CHECK(JohnnyStepOf(false, true, -1.f) == JohnnyStep::GlitchOut);
  CHECK(JohnnyStepOf(false, true, 0.1f) == JohnnyStep::Keep);
  CHECK(JohnnyStepOf(false, true, elsewhere::kJohnnyLeaveSeconds) == JohnnyStep::BackToV);
  // Johnny again before V came back: he stays.
  CHECK(JohnnyStepOf(true, true, 0.1f) == JohnnyStep::Stay);
}

TEST_CASE("walking in the city holds nothing and says nothing") {
  Walk walk;
  for (int i = 0; i < 100; ++i) {
    const auto body = walk.Step();
    CHECK_FALSE(body.held);
    CHECK(body.position == walk.at);
  }
  CHECK(walk.tracker.State() == proto::Elsewhere{});
}

TEST_CASE("cyberspace through a teleport: the body stays, settled, until V is back") {
  Walk walk;
  walk.settled = true; // V sat in the netrunner chair
  walk.For(500'000);
  const auto chair = walk.at;
  const auto chairTime = walk.nowUs;
  // Jacked in: the place and the teleport into the void together.
  walk.place = Place::Cyberspace;
  auto body = walk.Jump(kVoid);
  CHECK(body.held);
  CHECK(body.position == chair);
  REQUIRE(body.holdPoseFrom);
  CHECK(*body.holdPoseFrom == chairTime);
  const auto &state = walk.tracker.State();
  CHECK(state.place == Place::Cyberspace);
  CHECK(state.flags == (proto::kElsewhereMoved | proto::kElsewhereSettled));
  CHECK(state.anchor == chair);

  // Walking around cyberspace (and teleporting inside it) keeps the body.
  walk.settled = false;
  walk.For(2'000'000);
  body = walk.Jump({kVoid.x + 400.f, kVoid.y, kVoid.z});
  CHECK(body.held);
  CHECK(body.position == chair);
  CHECK_FALSE(body.holdPoseFrom);
  CHECK(walk.tracker.State().flags == (proto::kElsewhereMoved | proto::kElsewhereSettled));

  // The world ends first, the way back a moment later: still held between.
  walk.place = Place::City;
  body = walk.Step();
  CHECK(body.held);
  CHECK(walk.tracker.State().place == Place::Cyberspace);
  body = walk.Jump({chair.x + 1.f, chair.y, chair.z});
  CHECK_FALSE(body.held);
  CHECK(body.releasePose);
  CHECK(walk.tracker.State() == proto::Elsewhere{});
}

TEST_CASE("a teleport with no world is a teleport in the city") {
  Walk walk;
  walk.For(300'000);
  const auto before = walk.at;
  auto body = walk.Jump({before.x + 2000.f, before.y, before.z});
  CHECK(body.held); // not yet explained
  CHECK(body.position == before);
  CHECK(walk.tracker.State() == proto::Elsewhere{}); // nothing told
  walk.For(elsewhere::kTeleportUs + kFrameUs);
  body = walk.Step();
  CHECK_FALSE(body.held);
  CHECK(body.position == walk.at);
  CHECK(walk.tracker.State() == proto::Elsewhere{});
}

TEST_CASE("a jump nobody announced is said, once; a move of ours, a walk and a vehicle are not") {
  Walk v;
  v.For(200'000);
  CHECK_FALSE(v.Step().unsaidJump);
  CHECK(v.Jump({900.f, 200.f, 10.f}).unsaidJump);
  CHECK_FALSE(v.Step().unsaidJump);
  // A second one while the body is still held at the first's start.
  CHECK(v.Jump({100.f, 200.f, 10.f}).unsaidJump);
  v.For(elsewhere::kTeleportUs + 100'000);
  // Under kJumpMetres: a hop.
  CHECK_FALSE(v.Jump({v.at.x + 40.f, 200.f, 10.f}).unsaidJump);
  // Ours, said before it.
  v.tracker.Arriving(v.nowUs, proto::Vec3{900.f, 900.f, 10.f});
  CHECK_FALSE(v.Jump({900.f, 900.f, 10.f}).unsaidJump);
  v.For(elsewhere::kTeleportUs + 100'000);
  v.mounted = true;
  v.Step();
  CHECK_FALSE(v.Jump({100.f, 200.f, 10.f}).unsaidJump);
}

TEST_CASE("on its way from a move of ours until the body is back, with no gap before the hold") {
  Walk walk;
  walk.For(300'000);
  CHECK_FALSE(walk.tracker.OnItsWay());
  // A fast travel: the world rebuilt before the teleport, before any sample
  // shows the jump (a join's arrival: a conversation began in that gap,
  // pair-listen-vendor, 2026-12-21).
  walk.tracker.Arriving(walk.nowUs);
  CHECK(walk.tracker.OnItsWay());
  walk.Step();
  CHECK(walk.tracker.OnItsWay()); // the teleport not done yet
  const auto before = walk.at;
  // Behind the loading screen no sample comes; the first after it shows the
  // jump, the body held from there.
  walk.nowUs += 7'000'000;
  CHECK(walk.Jump({before.x + 2000.f, before.y, before.z}).held);
  CHECK(walk.tracker.OnItsWay());
  walk.For(elsewhere::kTeleportUs - 2 * kFrameUs);
  CHECK(walk.tracker.OnItsWay());
  walk.For(4 * kFrameUs);
  CHECK_FALSE(walk.tracker.Holding());
  CHECK_FALSE(walk.tracker.OnItsWay()); // back with its body
}

TEST_CASE("a move of ours that brings no jump is on its way only for a teleport's time") {
  Walk walk;
  walk.For(300'000);
  walk.tracker.Arriving(walk.nowUs);
  walk.For(elsewhere::kTeleportUs - 2 * kFrameUs);
  CHECK(walk.tracker.OnItsWay());
  walk.For(4 * kFrameUs);
  CHECK_FALSE(walk.tracker.OnItsWay());
  CHECK_FALSE(walk.tracker.Holding());
  // A jump in the city with no move of ours said first: on its way from the
  // sample that shows it.
  const auto before = walk.at;
  walk.Jump({before.x, before.y + 900.f, before.z});
  CHECK(walk.tracker.OnItsWay());
  walk.tracker.Reset();
  CHECK_FALSE(walk.tracker.OnItsWay());
}

TEST_CASE("another world's hold is not on its way: the body is where it is") {
  Walk walk;
  walk.For(300'000);
  walk.tracker.Arriving(walk.nowUs);
  walk.place = Place::Cyberspace;
  walk.Jump(kVoid);
  CHECK(walk.tracker.Holding());
  CHECK_FALSE(walk.tracker.OnItsWay());
}

TEST_CASE("where our V stands for what starts now: a move's destination, never where it was") {
  Walk walk;
  CHECK_FALSE(walk.tracker.Here()); // nothing sampled yet
  walk.For(300'000);
  CHECK(*walk.tracker.Here() == walk.at);
  const auto before = walk.at;
  // A teleport of ours behind a fast travel's loading screen (a join's
  // arrival beside the host): its spot from the moment it is said, before
  // the teleport, through a sample of the old place in the same tick and
  // the screen (pair-listen-vendor 2026-12-21: read 915 m off, its body held
  // where it was, while it landed beside the host).
  const proto::Vec3 spot{before.x + 900.f, before.y, before.z};
  walk.tracker.Arriving(walk.nowUs, spot);
  CHECK(*walk.tracker.Here() == spot);
  walk.Step();
  CHECK(*walk.tracker.Here() == spot);
  walk.nowUs += 7'000'000;
  CHECK(walk.Jump({spot.x + 2.f, spot.y, spot.z}).held);
  // From the jump's sample: where V landed (the landing's guard may put it
  // a few metres off its spot), the body still held for the others.
  CHECK(walk.tracker.OnItsWay());
  CHECK(*walk.tracker.Here() == walk.at);
  walk.Step();
  CHECK(*walk.tracker.Here() == walk.at);
  walk.For(elsewhere::kTeleportUs + 2 * kFrameUs);
  CHECK_FALSE(walk.tracker.OnItsWay());
  CHECK(*walk.tracker.Here() == walk.at);
}

TEST_CASE("a short move of ours: its spot until a sample shows our V there") {
  Walk walk;
  walk.For(300'000);
  // A test's teleport 32 m off (no jump: under kJumpMetres), Viktor's start
  // met 50 ms after it (pair-listen-vendor 2026-12-21 21:48:19).
  const proto::Vec3 spot{walk.at.x + 30.f, walk.at.y + 10.f, walk.at.z};
  walk.tracker.Arriving(walk.nowUs, spot);
  CHECK(walk.tracker.OnItsWay());
  walk.Step(); // the old place, the teleport not done yet
  CHECK(*walk.tracker.Here() == spot);
  walk.Jump(spot);
  CHECK_FALSE(walk.tracker.Holding());
  CHECK_FALSE(walk.tracker.OnItsWay()); // seen there: the move is done
  CHECK(*walk.tracker.Here() == spot);
  walk.Step();
  CHECK(*walk.tracker.Here() == walk.at);
  // A spot never reached: on its way, at the spot, a teleport's time.
  const proto::Vec3 far{walk.at.x + 20.f, walk.at.y, walk.at.z};
  walk.tracker.Arriving(walk.nowUs, far);
  walk.For(elsewhere::kTeleportUs - 2 * kFrameUs);
  CHECK(*walk.tracker.Here() == far);
  walk.For(4 * kFrameUs);
  CHECK_FALSE(walk.tracker.OnItsWay());
  CHECK(*walk.tracker.Here() == walk.at);
}

TEST_CASE("a move to a place not said: where our V stands is not known until it shows") {
  Walk walk;
  walk.For(300'000);
  const auto before = walk.at;
  // Vanilla's fast travel to a point's node: the world rebuilt first.
  walk.tracker.Arriving(walk.nowUs);
  CHECK_FALSE(walk.tracker.Here());
  walk.Step();
  CHECK_FALSE(walk.tracker.Here()); // a sample of the old place proves nothing
  walk.nowUs += 7'000'000;
  walk.Jump({before.x, before.y + 1500.f, before.z});
  CHECK(*walk.tracker.Here() == walk.at);
  // A jump in the city with no move said: from its sample, where V landed.
  walk.For(elsewhere::kTeleportUs + 2 * kFrameUs);
  walk.Jump({before.x, before.y, before.z});
  CHECK(walk.tracker.OnItsWay());
  CHECK(*walk.tracker.Here() == before);
  // A later move with no spot forgets the last one's.
  walk.tracker.Arriving(walk.nowUs, proto::Vec3{1.f, 2.f, 3.f});
  walk.tracker.Arriving(walk.nowUs);
  CHECK_FALSE(walk.tracker.Here());
  walk.tracker.Reset();
  CHECK_FALSE(walk.tracker.Here());
}

TEST_CASE("a world that starts just after its teleport still keeps the body") {
  Walk walk;
  walk.For(300'000);
  const auto before = walk.at;
  walk.Jump(kVoid);
  walk.For(elsewhere::kTeleportUs + 2 * kFrameUs); // let go as a city teleport
  CHECK_FALSE(walk.Step().held);
  walk.place = Place::Johnny; // the flashback's replacer comes in late
  const auto body = walk.Step();
  CHECK(body.held);
  CHECK(body.position == before);
  CHECK(body.holdPoseFrom);
  CHECK(walk.tracker.State().place == Place::Johnny);
  CHECK(walk.tracker.State().flags == proto::kElsewhereMoved); // V stood: hidden
}

TEST_CASE("a world in place moves nothing; a teleport in it does") {
  Walk walk;
  walk.place = Place::Johnny; // Johnny takes over in the city
  walk.For(1'000'000);
  CHECK(walk.tracker.State() == proto::Elsewhere{.place = Place::Johnny});
  CHECK_FALSE(walk.Step().held);
  // The scene then takes him somewhere else: the body is where he was.
  const auto before = walk.at;
  const auto body = walk.Jump(kVoid);
  CHECK(body.held);
  CHECK(body.position == before);
  CHECK(walk.tracker.State().flags == proto::kElsewhereMoved);
}

TEST_CASE("a vehicle's jumps are not teleports of V") {
  Walk walk;
  walk.mounted = true;
  walk.place = Place::Johnny; // "Johnny drives"
  walk.For(200'000);
  CHECK_FALSE(walk.Jump(kVoid).held);
  CHECK(walk.tracker.State() == proto::Elsewhere{.place = Place::Johnny});
}

TEST_CASE("a braindance in place: the body stays where it began, V flies off as its camera") {
  Walk walk;
  walk.settled = true; // the braindance chair
  walk.For(300'000);
  walk.place = Place::Braindance;
  auto body = walk.Step(0.f);
  const auto chair = walk.at;
  CHECK(body.held);
  CHECK(body.position == chair);
  CHECK(body.holdPoseFrom);
  CHECK(walk.tracker.State().flags == (proto::kElsewhereMoved | proto::kElsewhereSettled));
  // Flying around the scene (no jump): the body stays.
  walk.settled = false;
  for (int i = 0; i < 60; ++i)
    CHECK(walk.Step(0.2f).position == chair);
  // Out of it, back in the chair: let go at once.
  walk.place = Place::City;
  walk.at = chair;
  body = walk.Step(0.f);
  CHECK_FALSE(body.held);
  CHECK(body.releasePose);
  CHECK(walk.tracker.State() == proto::Elsewhere{});
}

TEST_CASE("back from a world far from the body: let go after the grace") {
  Walk walk;
  walk.For(200'000);
  walk.place = Place::Cyberspace;
  walk.Jump(kVoid);
  walk.place = Place::City; // the world ends, V stays put out there
  walk.For(elsewhere::kReturnUs - 3 * kFrameUs);
  CHECK(walk.Step().held);
  walk.For(3 * kFrameUs);
  const auto body = walk.Step();
  CHECK_FALSE(body.held);
  CHECK(walk.tracker.State() == proto::Elsewhere{});
}

TEST_CASE("received states are made safe") {
  using proto::Elsewhere;
  CHECK(elsewhere::Sanitized({.place = Place::City, .flags = 3, .anchor = {1, 2, 3}, .yaw = 1}) ==
        Elsewhere{});
  CHECK(elsewhere::Sanitized({.place = static_cast<Place>(9), .flags = 1}) == Elsewhere{});
  // Settled only with moved; no anchor when not moved.
  CHECK(elsewhere::Sanitized(
            {.place = Place::Braindance, .flags = proto::kElsewhereSettled, .anchor = {1, 2, 3}}) ==
        Elsewhere{.place = Place::Braindance});
  CHECK(elsewhere::Sanitized({.place = Place::Cyberspace, .flags = 0xFF, .anchor = {1, 2, 3}}) ==
        Elsewhere{.place = Place::Cyberspace, .flags = 3, .anchor = {1, 2, 3}});
  // A broken anchor: no place to show a body at.
  const float nan = std::numeric_limits<float>::quiet_NaN();
  CHECK(elsewhere::Sanitized({.place = Place::Johnny, .flags = 3, .anchor = {nan, 0, 0}}) ==
        Elsewhere{.place = Place::Johnny, .flags = proto::kElsewhereMoved});
}

TEST_CASE("the pose history gives the body's pose as it was") {
  elsewhere::PoseHistory history;
  CHECK_FALSE(history.At(5));
  for (std::uint32_t i = 0; i < 300; ++i) {
    proto::PoseState pose;
    pose.seq = i;
    history.Push(1'000'000 + i * kFrameUs, pose);
  }
  // Only the last kPoseHistoryUs are kept.
  CHECK(history.Size() <= elsewhere::kPoseHistoryUs / kFrameUs + 2);
  const auto newest = 1'000'000 + 299 * kFrameUs;
  CHECK(history.At(newest)->seq == 299);
  CHECK(history.At(newest - 10 * kFrameUs - 1)->seq == 288);
  // Older than kept: the oldest.
  CHECK(history.At(0)->seq == 300 - history.Size());
}
