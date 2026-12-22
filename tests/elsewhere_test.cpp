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

TEST_CASE("a start refused on its way is tried again once the body is back, if ours lead") {
  using elsewhere::Retry;
  using elsewhere::RetryOf;
  constexpr float far = 900.f, near = 9.f;
  // Where our V landed is told a moment after the body is back.
  CHECK(RetryOf(0, true, far) == Retry::Wait);
  CHECK(RetryOf(elsewhere::kLandingUs - 1, true, far) == Retry::Wait);
  CHECK(RetryOf(elsewhere::kLandingUs, true, far) == Retry::Start);
  // Beside the host's V: the host's world leads (or will as the regions
  // link), the stale lead of our region not believed.
  CHECK(RetryOf(elsewhere::kLandingUs, true, near) == Retry::Drop);
  CHECK(RetryOf(elsewhere::kLandingUs, false, near) == Retry::Drop);
  // Far, ours not leading yet: waits, then given up.
  CHECK(RetryOf(elsewhere::kLandingUs, false, far) == Retry::Wait);
  CHECK(RetryOf(elsewhere::kRetryUs, false, far) == Retry::Wait);
  CHECK(RetryOf(elsewhere::kRetryUs + 1, false, far) == Retry::Drop);
  // The host's V not placed: our world's word, or given up.
  CHECK(RetryOf(elsewhere::kLandingUs, true, -1.f) == Retry::Start);
  CHECK(RetryOf(elsewhere::kRetryUs + 1, false, -1.f) == Retry::Drop);
}

TEST_CASE("the side characters' gates wait while our V is on its way, then run") {
  // pair-listen-vendor 2026-12-22: the partner teleported from Misty's
  // counter (32 m, past Viktor's 25 m gate) to his stool. The gate waking as
  // the jump landed opened his subphase, and his start, met on its way, was
  // held and given back: no hub. The gate waits instead, and runs after.
  elsewhere::Gates gates;
  std::uint64_t now = 1'000'000;
  // Never held: every gate runs.
  CHECK_FALSE(gates.Waits(true, now, true, true));
  CHECK_FALSE(gates.Waits(false, now, true, true));
  // On its way (the teleport said before it, the body held after it): a
  // wake waits, however long (a loading screen); a first signal runs (the
  // engine sends it once).
  gates.Held(true, now);
  CHECK(gates.Waits(true, now, true, true));
  CHECK_FALSE(gates.Waits(false, now, true, true));
  now += 7'000'000;
  gates.Held(true, now);
  CHECK(gates.Waits(true, now, true, true));
  // Back with its body: where it landed is told first.
  gates.Held(false, now);
  CHECK(gates.Waits(true, now, true, true));
  CHECK(gates.Waits(true, now + elsewhere::kLandingUs - 1, true, true));
  // Then the gate runs: the engine's own start, where our world leads.
  CHECK_FALSE(gates.Waits(true, now + elsewhere::kLandingUs, true, true));
  // Each later sample says back again: the time back is not moved.
  gates.Held(false, now + elsewhere::kLandingUs);
  CHECK_FALSE(gates.Waits(true, now + elsewhere::kLandingUs, true, true));
  // Another move: the landing waits again.
  gates.Held(true, now + 2 * elsewhere::kLandingUs);
  gates.Held(false, now + 2 * elsewhere::kLandingUs);
  CHECK(gates.Waits(true, now + 2 * elsewhere::kLandingUs, true, true));
  gates.Reset();
  CHECK_FALSE(gates.Waits(true, now, true, true));
}

TEST_CASE("the side characters' gates wait while whose world leads is changing") {
  // pair-vendors-apart 2026-12-22: landed at the Kabuki bar 690 m from the
  // host, the regions said ours 0.05 s after the landing, the script 1.4 s
  // after: the barman's start, met between, was refused as the host's.
  elsewhere::Gates gates;
  std::uint64_t now = 1'000'000;
  // Both words agree: the gates run (the host's world leads, or ours).
  CHECK_FALSE(gates.Waits(true, now, false, false));
  CHECK_FALSE(gates.Waits(true, now, true, true));
  // The regions say ours, the script still the host's: a wake waits until
  // the script says it too; a first signal runs.
  CHECK(gates.Waits(true, now, false, true));
  CHECK_FALSE(gates.Waits(false, now, false, true));
  CHECK(gates.Waits(true, now + 1'400'000, false, true));
  CHECK_FALSE(gates.Waits(true, now + 1'400'000, true, true));
  // The other way, beside the host: waits until both say the host's.
  now += 10'000'000;
  CHECK(gates.Waits(true, now, true, false));
  CHECK_FALSE(gates.Waits(true, now + 100'000, false, false));
  // Two words that never agree: the gates run again after kLeadsSettleUs.
  now += 10'000'000;
  CHECK(gates.Waits(true, now, true, false));
  CHECK(gates.Waits(true, now + elsewhere::kLeadsSettleUs - 1, true, false));
  CHECK_FALSE(gates.Waits(true, now + elsewhere::kLeadsSettleUs, true, false));
}

TEST_CASE("the starts refused on its way: each kept once, never started twice") {
  elsewhere::Postponed<int, int> waiting;
  constexpr float far = 900.f;
  std::uint64_t now = 1'000'000;
  CHECK(waiting.Refused(7, 70));
  CHECK_FALSE(waiting.Refused(7, 71)); // woken again while it waits
  CHECK(waiting.Refused(8, 80));
  CHECK(waiting.Size() == 2);
  // On its way: nothing yet, however long (a 7 s loading screen).
  CHECK(waiting.Take(true, now, true, far).start.empty());
  now += 7'000'000;
  CHECK(waiting.Take(true, now, true, far).start.empty());
  // Back: the landing told first.
  CHECK(waiting.Take(false, now, true, far).start.empty());
  now += elsewhere::kLandingUs / 2;
  CHECK(waiting.Take(false, now, true, far).start.empty());
  // On its way again (another move): the wait starts over.
  CHECK(waiting.Take(true, now, true, far).start.empty());
  CHECK(waiting.Take(false, now, true, far).start.empty());
  now += elsewhere::kLandingUs;
  auto due = waiting.Take(false, now, true, far);
  CHECK(due.start == std::vector<int>{70, 80}); // in the order refused
  CHECK(due.drop.empty());
  CHECK(waiting.Size() == 0);
  CHECK(waiting.Take(false, now + 1'000'000, true, far).start.empty()); // once
  // One the engine ran meanwhile is not given back.
  CHECK(waiting.Refused(7, 72));
  CHECK(waiting.Refused(9, 90));
  waiting.Started(7);
  CHECK(waiting.Take(false, now, true, far).start.empty());
  now += elsewhere::kLandingUs;
  CHECK(waiting.Take(false, now, true, far).start == std::vector<int>{90});
  // Landed beside the host's V: dropped.
  CHECK(waiting.Refused(7, 73));
  CHECK(waiting.Take(false, now, true, 9.f).drop.empty());
  now += elsewhere::kLandingUs;
  due = waiting.Take(false, now, true, 9.f);
  CHECK(due.start.empty());
  CHECK(due.drop == std::vector<int>{73});
  // The freeze over: forgotten.
  CHECK(waiting.Refused(7, 74));
  waiting.Clear();
  CHECK(waiting.Size() == 0);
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
