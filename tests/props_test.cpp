// Physics props (docs/architecture/props.md): the pieces (packing, who
// speaks for a moving prop, the record of rests, the drawn track, the
// budget), then real endpoints over loopback UDP: the area owner's moving
// props reach the players linked with it, another game's push reaches the
// owner, one game speaks for a prop at a time, and every record of rests is
// the host's, late joiners' too.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/prop_filters.hpp"
#include "tandem/props.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <bit>
#include <cmath>
#include <functional>
#include <limits>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;

constexpr Timing kQuick{
    .timeout = 1000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};

constexpr std::uint64_t kBin = 0xB1B1'0000'0000'0001ULL, kCone = 0xC0C0'0000'0000'0002ULL;

proto::PropEntry Entry(std::uint64_t entity, float x) {
  return props::Pack({.entity = entity, .position = {x, 0.f, 0.f}, .velocity = {1.f, 0.f, 0.f}});
}

// What one game hears of props.
struct Game {
  Endpoint *endpoint{};
  std::vector<proto::PropStates> moved;
  std::vector<proto::PropRest> rested;
  std::vector<proto::PropPush> pushed;
  std::vector<proto::PropRefused> refused;

  void See(const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *m = std::get_if<events::PropsMoved>(&event))
        moved.push_back(m->states);
      else if (const auto *r = std::get_if<events::PropRested>(&event))
        rested.push_back(r->rest);
      else if (const auto *p = std::get_if<events::PropPushed>(&event))
        pushed.push_back(p->push);
      else if (const auto *f = std::get_if<events::PropPushRefused>(&event))
        refused.push_back(f->refused);
    }
  }
};

struct Session {
  std::unique_ptr<Endpoint> host, a, b;
  Game h, ga, gb;

  std::vector<Game *> Games() {
    std::vector<Game *> out{&h};
    if (a)
      out.push_back(&ga);
    if (b)
      out.push_back(&gb);
    return out;
  }
  bool Until(const std::function<bool()> &done, std::chrono::milliseconds limit = 3s) {
    const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
    while (std::chrono::steady_clock::now() < deadline) {
      for (auto *game : Games())
        game->See(game->endpoint->Update(1ms));
      if (done())
        return true;
    }
    return false;
  }
  void For(std::chrono::milliseconds time) {
    const auto deadline = std::chrono::steady_clock::now() + time;
    while (std::chrono::steady_clock::now() < deadline)
      for (auto *game : Games())
        game->See(game->endpoint->Update(1ms));
  }
};

void Place(Endpoint &endpoint, float x) { endpoint.SendLocalState({.position = {x, 0.f, 0.f}}); }

std::unique_ptr<Session> Start(bool three = false) {
  const auto port = NextPort();
  std::string error;
  auto s = std::make_unique<Session>();
  s->host = Endpoint::Host({"host"}, port, error, kQuick);
  s->a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kQuick);
  REQUIRE((s->host && s->a));
  if (three) {
    s->b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kQuick);
    REQUIRE(s->b);
  }
  s->h.endpoint = s->host.get();
  s->ga.endpoint = s->a.get();
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] {
    return s->a->Players().size() == (three ? 3u : 2u) && (!three || s->b->Players().size() == 3u);
  }));
  return s;
}
} // namespace

TEST_CASE("a moving prop packs into 39 bytes, its pose within a hundredth of a degree") {
  const props::Prop prop{.entity = kBin,
                         .part = 2,
                         .position = {10.f, -4.f, 1.5f},
                         .orientation = {0.f, 0.f, std::sin(0.4f), std::cos(0.4f)},
                         .velocity = {3.25f, -1.f, 0.5f},
                         .spin = {0.f, -12.5f, 40.f}};
  const auto entry = props::Pack(prop);
  const auto back = props::Unpack(entry);
  CHECK(back.entity == kBin);
  CHECK(back.part == 2);
  CHECK(back.position == prop.position);
  CHECK(back.orientation.k == doctest::Approx(prop.orientation.k).epsilon(1e-3));
  CHECK(back.velocity.x == doctest::Approx(3.25f).epsilon(1e-3));
  CHECK(back.spin.y == doctest::Approx(-12.5f).epsilon(1e-3));
  CHECK(back.spin.z == doctest::Approx(40.f).epsilon(1e-3));
  // Beyond the range: held at its end, never wrapped; nonsense is none.
  CHECK(props::UnpackSpin(props::PackSpin({1000.f, -1000.f, NAN})).x > 65.f);
  CHECK(props::UnpackSpin(props::PackSpin({1000.f, -1000.f, NAN})).y < -65.f);
  CHECK(props::UnpackSpin(props::PackSpin({1000.f, -1000.f, NAN})).z == 0.f);
  const auto bytes = proto::Encode(proto::PropStates{.owner = 1, .props = {entry}});
  CHECK(bytes.size() < 64);
}

TEST_CASE("a prop's spin: read from two poses, turned on by it, the way it turns") {
  const proto::Quat still{};
  // A quarter turn about z in 0.1 s: 15.7 rad/s.
  const proto::Quat quarter{0.f, 0.f, std::sin(0.785398f), std::cos(0.785398f)};
  const auto spin = props::SpinOf(still, quarter, 0.1f);
  CHECK(spin.x == doctest::Approx(0.f));
  CHECK(spin.z == doctest::Approx(15.70796f).epsilon(1e-3));
  const auto turned = props::Turn(still, spin, 0.1f);
  CHECK(turned.k == doctest::Approx(quarter.k).epsilon(1e-3));
  CHECK(turned.r == doctest::Approx(quarter.r).epsilon(1e-3));
  // Back again, and no time or no turn is no spin.
  CHECK(props::Turn(turned, spin, -0.1f).r == doctest::Approx(1.f).epsilon(1e-3));
  CHECK(props::SpinOf(still, quarter, 0.f).z == 0.f);
  CHECK(props::SpinOf(quarter, quarter, 0.1f).z == 0.f);
  // About another axis, composed on a pose already turned.
  const auto tilt = props::SpinOf(quarter, props::Turn(quarter, {3.f, 0.f, 0.f}, 0.05f), 0.05f);
  CHECK(tilt.x == doctest::Approx(3.f).epsilon(1e-3));
  CHECK(tilt.z == doctest::Approx(0.f).epsilon(1e-3));
}

TEST_CASE("a prop tumbling three quarters of a turn between two states is drawn turning its "
          "own way") {
  // 30 rad/s about z: 3 rad (172 degrees) between states 0.1 s apart; the
  // shorter way between the two poses would turn it backwards.
  const proto::Vec3 spin{0.f, 0.f, 30.f};
  const proto::Quat start{};
  const auto end = props::Turn(start, spin, 0.1f);
  props::Track track;
  CHECK(track.Add(1'000'000, {.entity = kBin, .orientation = start, .spin = spin}));
  CHECK(track.Add(1'100'000, {.entity = kBin, .orientation = end, .spin = spin}));
  // Halfway: turned 1.5 rad, as the spin says.
  const auto half = track.At(1'050'000)->orientation;
  const auto truth = props::Turn(start, spin, 0.05f);
  CHECK(half.k == doctest::Approx(truth.k).epsilon(1e-3));
  CHECK(half.r == doctest::Approx(truth.r).epsilon(1e-3));
  // Past the last state: turned on by its spin, held 250 ms out.
  const auto ahead = track.At(1'150'000)->orientation;
  CHECK(ahead.k == doctest::Approx(props::Turn(end, spin, 0.05f).k).epsilon(1e-3));
  const auto held = track.At(9'000'000)->orientation;
  CHECK(held.k == doctest::Approx(props::Turn(end, spin, 0.25f).k).epsilon(1e-3));
}

TEST_CASE("a world node's name is its setup's pose hashed, as the sectors tool writes it") {
  // The rolled camping bag by the test field (exterior_-15_29_0_0, 2.50):
  // its setup's floats as stored, and the name `task re:sectors -- props`
  // gives it (research devices.md §13.212).
  const auto f = [](std::uint32_t bits) { return std::bit_cast<float>(bits); };
  const proto::Vec3 at{f(0xc467eece), f(0x44ea4426), f(0x4211df3e)};
  const proto::Quat pose{f(0xbd8f429b), f(0xbc99f244), f(0x3e847d28), f(0x3f769599)};
  CHECK(props::NodeId(at, pose) == 0x42f1bed22723ba1cULL);
  // Any bit of the pose is another node.
  CHECK(props::NodeId({at.x, at.y, std::nextafter(at.z, 100.f)}, pose) != 0x42f1bed22723ba1cULL);
  CHECK(props::NodeId(at, {pose.i, pose.j, pose.k, -pose.r}) != 0x42f1bed22723ba1cULL);
  // A key holds every body of a node.
  CHECK(props::kMaxNodeBodies - 1 == std::numeric_limits<std::uint8_t>::max());
}

TEST_CASE("a world node's broken instance is told as a break, its instance tagged") {
  CHECK(props::NodePart(0) == props::kNodePartTag);
  CHECK(props::NodePartOf(props::NodePart(7)) == std::optional<std::uint8_t>{7});
  CHECK(props::NodePartOf(props::NodePart(255)) == std::optional<std::uint8_t>{255});
  // A destruction component's name, or none: no node's instance.
  CHECK_FALSE(props::NodePartOf(0).has_value());
  CHECK_FALSE(props::NodePartOf(0x9c4c7e8a1b3d2f11ULL).has_value());
  CHECK_FALSE(props::NodePartOf(props::kNodePartTag | 0x100).has_value());
}

TEST_CASE("a fracture notice an instanced node sent is not a piece of the world that broke") {
  // The cardboard pile (flags 14) held to another game's word: its notice
  // at its node's place, the bit gone from its instance's copy.
  CHECK(props::NodesNotice(0.f, 14, 0));
  CHECK(props::NodesNotice(props::kNoticeReach, 15, 7));
  // Not sent yet (a break of something else there), or never asked for.
  CHECK_FALSE(props::NodesNotice(0.f, 14, 14));
  CHECK_FALSE(props::NodesNotice(0.f, 0, 0));
  CHECK_FALSE(props::NodesNotice(0.f, 6, 0));
  // Elsewhere.
  CHECK_FALSE(props::NodesNotice(0.1f, 14, 0));
  CHECK_FALSE(props::NodesNotice(std::nanf(""), 14, 0));
}

TEST_CASE("a node body is a new touch when physics moves it fast enough near our V") {
  CHECK(props::NodeTouched(true, false, 1.f, 10.f, false));
  CHECK(props::NodeTouched(true, false, props::kNodeTouchSpeed, props::kShareRange, false));
  // Settling, or at rest.
  CHECK_FALSE(props::NodeTouched(true, false, 0.2f, 10.f, false));
  // Static, or held kinematic (to another game's word, or by design).
  CHECK_FALSE(props::NodeTouched(false, false, 3.f, 10.f, false));
  CHECK_FALSE(props::NodeTouched(true, true, 3.f, 10.f, false));
  // Too far from our V to share.
  CHECK_FALSE(props::NodeTouched(true, false, 3.f, props::kShareRange + 1.f, false));
  CHECK_FALSE(props::NodeTouched(true, false, std::nanf(""), 10.f, false));
}

TEST_CASE("a node body its engine woke since the last read is a touch, however still it is now") {
  // Pushed into the box beside it, at rest before the read came round.
  CHECK(props::NodeTouched(true, false, 0.f, 10.f, true));
  CHECK(props::NodeTouched(true, false, std::nanf(""), 10.f, true));
  // Woke but held kinematic (no impulse turns it dynamic), static, or far.
  CHECK_FALSE(props::NodeTouched(true, true, 0.f, 10.f, true));
  CHECK_FALSE(props::NodeTouched(false, false, 0.f, 10.f, true));
  CHECK_FALSE(props::NodeTouched(true, false, 0.f, props::kShareRange + 1.f, true));
}

TEST_CASE("one game speaks for a moving prop: the first word, until 2 s after its last") {
  props::Speakers speakers;
  const props::Key bin{kBin, 0};
  // A game that does not run its area never starts one.
  CHECK_FALSE(speakers.Claim(bin, 2, 1'000'000, false));
  CHECK(speakers.Claim(bin, 1, 1'000'000, true));
  CHECK(speakers.Of(bin, 1'500'000) == std::optional<proto::PlayerId>{1});
  // Another area owner's word on the same prop meanwhile: not passed on.
  CHECK_FALSE(speakers.Claim(bin, 3, 1'500'000, true));
  // Its own game finishes it even once its area went to another.
  CHECK(speakers.Claim(bin, 1, 2'000'000, false));
  // Silent 2 s: anyone who runs its area may speak for it.
  CHECK_FALSE(speakers.Of(bin, 4'100'000).has_value());
  CHECK(speakers.Claim(bin, 3, 4'100'000, true));
  speakers.Forget(3);
  CHECK_FALSE(speakers.Of(bin, 4'200'000).has_value());
}

TEST_CASE("where a push went answers it for 4 s, a player gone forgotten, bounded") {
  props::Routed routed;
  const props::Key bin{kBin, 1}, cone{kCone, 0};
  routed.Note(bin, 2, 1, 1'000'000);
  routed.Note(cone, 2, 3, 1'000'000);
  CHECK(routed.To(bin, 2, 4'900'000) == std::optional<proto::PlayerId>{1});
  // Another pusher's push on it went nowhere noted; past kRoutedUs, nor this.
  CHECK_FALSE(routed.To(bin, 3, 1'500'000).has_value());
  CHECK_FALSE(routed.To(bin, 2, 1'000'000 + props::kRoutedUs + 1).has_value());
  // Answered: gone; the game it went to left: its routes go.
  routed.Answered(bin, 2);
  CHECK_FALSE(routed.To(bin, 2, 1'500'000).has_value());
  routed.Forget(3);
  CHECK_FALSE(routed.To(cone, 2, 1'500'000).has_value());
  for (std::uint64_t i = 0; i < props::kMaxRouted + 10; ++i)
    routed.Note({kBin + i, 0}, 2, 1, 2'000'000 + i);
  CHECK(routed.Size() == props::kMaxRouted);
  CHECK_FALSE(routed.To({kBin, 0}, 2, 2'000'500).has_value());
  CHECK(routed.To({kBin + props::kMaxRouted + 9, 0}, 2, 2'000'500) ==
        std::optional<proto::PlayerId>{1});
}

TEST_CASE("the record of rests: the newest rest of each prop, bounded, its digest the same for "
          "the same rests") {
  props::Record host, guest;
  const proto::PropRest bin{.owner = 1, .entity = kBin, .position = {1.f, 2.f, 3.f}};
  const proto::PropRest cone{.owner = 2, .entity = kCone, .position = {4.f, 5.f, 6.f}};
  CHECK(host.Note(bin));
  CHECK(host.Note(cone));
  // The same place again, by anyone: nothing new.
  CHECK_FALSE(host.Note({.owner = 2, .entity = kBin, .position = {1.f, 2.f, 3.f}}));
  // Moved again: the newest.
  auto again = bin;
  again.position.x = 7.f;
  CHECK(host.Note(again));
  CHECK(host.Find({kBin, 0})->position.x == 7.f);
  CHECK(host.InOrder().front().entity == kBin);
  CHECK(host.Size() == 2);
  // A guest that heard the same: the same digest; one rest short: another.
  CHECK(guest.Note(bin));
  CHECK(guest.Note(cone));
  CHECK(guest.Digest() != host.Digest());
  CHECK(guest.Note(again));
  CHECK(guest.Digest() == host.Digest());
  CHECK(host.Around({0.f, 0.f, 0.f}, 8.f, 8).size() == 1);
  // More within reach than asked for: the nearest, whatever their order.
  const auto nearest = host.Around({7.f, 5.f, 6.f}, 100.f, 1);
  REQUIRE(nearest.size() == 1);
  CHECK(nearest.front().entity == kCone);
  CHECK(host.Around({7.f, 2.f, 3.f}, 100.f, 1).front().entity == kBin);
  // Full: a new prop takes the oldest's place (news, passed on: the players
  // there hear it); a known one still moves.
  props::Record full;
  for (std::size_t i = 0; i < props::kMaxRecord; ++i)
    full.Note({.entity = 100 + i, .position = {static_cast<float>(i), 0.f, 0.f}});
  CHECK(full.Full());
  CHECK(full.Note({.entity = 1, .position = {-5.f, 0.f, 0.f}}));
  CHECK(full.Refused() == 1);
  CHECK(full.Size() == props::kMaxRecord);
  CHECK_FALSE(full.Knows({100, 0}));
  CHECK(full.Knows({1, 0}));
  CHECK(full.InOrder().back().entity == 1);
  CHECK(full.Note({.entity = 101, .position = {-5.f, 0.f, 0.f}}));
}

TEST_CASE("a touch on a prop another game runs: told once it moved, put back unanswered, dropped "
          "if it never moved") {
  using props::Kick;
  // Not moved yet: wait; moved a centimetre: told.
  CHECK(props::KickStep(false, 0.f, 0) == Kick::Wait);
  CHECK(props::KickStep(false, 0.004f, 1'000'000) == Kick::Wait);
  CHECK(props::KickStep(false, props::kRestMove, 16'000) == Kick::Tell);
  // Told: the owner has 2 s from the tell, then ours goes back.
  CHECK(props::KickStep(true, 0.5f, 1'999'999) == Kick::Wait);
  CHECK(props::KickStep(true, 0.5f, props::kPushAnswerUs) == Kick::PutBack);
  // A hit in a fight that moved nothing: neither told nor put back.
  CHECK(props::KickStep(false, 0.f, props::kPushAnswerUs) == Kick::Drop);
  // It moved on the last tick: told, not dropped.
  CHECK(props::KickStep(false, 0.2f, props::kPushAnswerUs + 1) == Kick::Tell);
}

TEST_CASE("one of ours: at rest, settled while it rocks, let be when followed too long") {
  using props::Follow;
  CHECK(props::FollowOf(0, 0, 0) == Follow::Moving);
  CHECK(props::FollowOf(499'999, 499'999, 499'999) == Follow::Moving);
  CHECK(props::FollowOf(props::kRestUs, props::kRestUs, props::kRestUs) == Follow::Rest);
  // pair-crowd-crossings 2026-12-21: a piece that moves a few centimetres
  // every tick on what it lies on never rests; it settles 2 s on.
  CHECK(props::FollowOf(16'000, 1'999'999, 3'000'000) == Follow::Moving);
  CHECK(props::FollowOf(16'000, props::kSettleUs, 3'000'000) == Follow::Settled);
  // At rest first when both hold.
  CHECK(props::FollowOf(props::kRestUs, props::kSettleUs, 0) == Follow::Rest);
  // A slow roll, never 10 cm still for 2 s: let be after 20 s.
  CHECK(props::FollowOf(16'000, 1'000'000, props::kFollowMostUs - 1) == Follow::Moving);
  CHECK(props::FollowOf(16'000, 1'000'000, props::kFollowMostUs) == Follow::Long);
}

TEST_CASE("a prop settling after our put back is no new touch; our V's touch always is") {
  // pair-aggro 2026-12-06: a part put back where it was found moving fell
  // again, was found moving 0.27 s later, told and put back: 28 times.
  CHECK_FALSE(props::TouchAfterPutBack(false, 0));
  CHECK_FALSE(props::TouchAfterPutBack(false, 270'000));
  CHECK_FALSE(props::TouchAfterPutBack(false, props::kPutBackSettleUs - 1));
  CHECK(props::TouchAfterPutBack(false, props::kPutBackSettleUs));
  // Our own V kicks it again at once: told.
  CHECK(props::TouchAfterPutBack(true, 0));
  // Never put back (the script's hour): told.
  CHECK(props::TouchAfterPutBack(false, 3'600'000'000ULL));
  // Settled longer than the owner's answer takes: the loop cannot come back.
  CHECK(props::kPutBackSettleUs > props::kPushAnswerUs / 2);
}

TEST_CASE("a push our world took no word of in time is answered, before our script drops it") {
  // Our script takes pushes every tick; one waiting this long means our
  // world stands still (the host on its death screen, pair-aggro 2026-12-06).
  CHECK_FALSE(props::PushUnheard(1'000'000, 1'000'000));
  CHECK_FALSE(props::PushUnheard(1'000'000, 1'000'000 + props::kPushUnheardUs - 1));
  CHECK(props::PushUnheard(1'000'000, 1'000'000 + props::kPushUnheardUs));
  // A clock read before it came: not yet.
  CHECK_FALSE(props::PushUnheard(1'000'000, 999'999));
  // Answered before our script would drop it as late, and well before the
  // pusher puts its instance back.
  CHECK(props::kPushUnheardUs < proto::kPropPushMaxAgeUs);
  CHECK(props::kPushUnheardUs + proto::kPropPushMaxAgeUs < props::kPushAnswerUs);
}

TEST_CASE("every push on a prop ours runs is answered: given, followed, or refused") {
  using props::PushAnswer;
  // A body here, whole, not moving: given (its states answer).
  CHECK(props::AnswerPush(true, false, false, false, false) == PushAnswer::Give);
  // Moving already (our puppet of that V pushed it): its states answer.
  CHECK(props::AnswerPush(true, false, false, true, false) == PushAnswer::Moving);
  // pair-arms 2026-12-06: the host's body read 0 0 0; given, then dropped as
  // gone in the same tick, nothing told, the guest's put back 2 s later.
  CHECK(props::AnswerPush(true, false, true, false, false) == PushAnswer::Absent);
  // The same once followed: a push given whose body went before a state
  // was told is refused, not left to wait.
  CHECK(props::AnswerPush(true, false, true, true, false) == PushAnswer::Absent);
  // No such body here; broken here, found or not.
  CHECK(props::AnswerPush(false, false, false, false, false) == PushAnswer::Absent);
  CHECK(props::AnswerPush(false, true, false, false, false) == PushAnswer::Broken);
  CHECK(props::AnswerPush(true, true, true, false, false) == PushAnswer::Broken);
  // Ours follows as many as it can: one more is its pusher's to say.
  CHECK(props::AnswerPush(true, false, false, false, true) == PushAnswer::Absent);
  CHECK(props::AnswerPush(true, false, false, true, true) == PushAnswer::Moving);
}

TEST_CASE("another game's piece of a fracture waits for ours, then is the same body") {
  using props::PartHere;
  using props::Uncounted;
  constexpr auto never = props::kNeverBroke;
  constexpr auto wait = props::kFractureWaitUs;
  // A lamp post: one mesh, one collider, its pole a destruction component.
  // Its meshes and collider are bodies whatever its pole is.
  CHECK(props::PartHereOf(0, 2, 0, Uncounted::Whole, 0, never, false) == PartHere::Here);
  CHECK(props::PartHereOf(1, 2, 0, Uncounted::Whole, 5'000'000, never, false) == PartHere::Here);
  // Its game fractured the pole and told piece 7 (part 9) in the tick its
  // break was replayed here: our pole is whole yet, the piece waits.
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, 0, never, false) == PartHere::Wait);
  CHECK(props::PartHereOf(2, 2, 0, Uncounted::Whole, wait - 1, never, false) == PartHere::Wait);
  // Our replay just triggered it: fractured, its pieces not freed yet.
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Unfreed, 0, 50'000, false) == PartHere::Wait);
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, 0, 50'000, false) == PartHere::Wait);
  // Our fracture came (48 pieces): parts 2 to 49 are its pieces.
  CHECK(props::PartHereOf(9, 2, 48, Uncounted::None, 100'000, 100'000, false) == PartHere::Here);
  CHECK(props::PartHereOf(49, 2, 48, Uncounted::None, 0, never, false) == PartHere::Here);
  // A part past every piece of ours: none here, at once.
  CHECK(props::PartHereOf(50, 2, 48, Uncounted::None, 0, never, false) == PartHere::Absent);
  CHECK(props::PartHereOf(50, 2, 48, Uncounted::None, 0, 60'000'000, false) == PartHere::Absent);
  // Never fractured here within the wait, nor by any break of ours: the
  // lesser path.
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, wait, never, false) == PartHere::Absent);
  // An entity with no destruction component: nothing to wait for.
  CHECK(props::PartHereOf(3, 3, 0, Uncounted::None, 0, never, false) == PartHere::Absent);
  // Two components, the first fractured here (5 pieces), the second whole:
  // the second's pieces wait.
  CHECK(props::PartHereOf(5, 1, 5, Uncounted::Whole, 0, never, false) == PartHere::Here);
  CHECK(props::PartHereOf(6, 1, 5, Uncounted::Whole, 0, never, false) == PartHere::Wait);
  CHECK(props::PartHereOf(-1, 1, 5, Uncounted::Whole, 0, never, false) == PartHere::Absent);
}

TEST_CASE("another game's piece of a pole ours broke long since is gone here, not missing") {
  using props::PartHere;
  using props::Uncounted;
  constexpr auto never = props::kNeverBroke;
  constexpr auto wait = props::kFractureWaitUs;
  // proof-seated 2026-12-06: the partner replayed the host's pole at its
  // join; 54 s later the host's pole (whole again after its reload) broke
  // anew and the host told its pieces. The partner's pole had no
  // destruction component left (its debris timed out): gone, at once.
  for (const std::int32_t part : {2, 29, 41})
    CHECK(props::PartHereOf(part, 2, 0, Uncounted::None, 0, 54'000'000, false) == PartHere::Gone);
  // Fractured here, its pieces never freed past the wait: gone too, our
  // break known or not (the engine's own word: fractured).
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Unfreed, 0, 54'000'000, false) == PartHere::Gone);
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Unfreed, wait, never, false) == PartHere::Gone);
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Unfreed, wait - 1, never, false) == PartHere::Wait);
  // Our world mended a pole the session broke (our replay played 54 s ago):
  // broken again by its own trigger, once, then waited for.
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, 0, 54'000'000, false) == PartHere::Break);
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, 0, 100'000, true) == PartHere::Wait);
  // Our trigger did nothing: past the wait, the lesser path.
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, wait, wait, true) == PartHere::Absent);
  CHECK(props::PartHereOf(9, 2, 0, Uncounted::Whole, wait - 1, wait, true) == PartHere::Wait);
  // No destruction component and no break of ours to explain it: a part
  // past the meshes names nothing here, a true mismatch.
  CHECK(props::PartHereOf(3, 3, 0, Uncounted::None, 0, never, false) == PartHere::Absent);
  // pair-device-shortcircuit 2026-12-21: a lamp post the host broke in the
  // session before (the new one forgot it), its debris gone, the partner's
  // piece 4 of it: gone here too. Whole again (a reload mended it), it waits
  // and then is none here as before: an earlier break is no session's to
  // break again.
  CHECK(props::PartHereOf(4, 2, 0, Uncounted::None, 0, never, false, true) == PartHere::Gone);
  CHECK(props::PartHereOf(5, 2, 3, Uncounted::None, 0, never, false, true) == PartHere::Absent);
  CHECK(props::PartHereOf(4, 2, 0, Uncounted::Whole, 0, never, false, true) == PartHere::Wait);
  CHECK(props::PartHereOf(4, 2, 0, Uncounted::Whole, wait, never, false, true) == PartHere::Absent);
}

TEST_CASE("our instance of another game's prop takes no damage while held or put, nor a second "
          "after it is given back") {
  // Held to another game's word, or being put at its rest: shielded until
  // let go, however long.
  const auto held = props::ShieldUntil(true, 5'000'000);
  CHECK(held == props::kShieldHeld);
  CHECK(props::Shielded(held, 5'000'000));
  CHECK(props::Shielded(held, 3'600'000'000));
  // Given back to our physics: a second more (its collisions back, a rest
  // that touches something shoves it), then a hit breaks it as any.
  const auto given = props::ShieldUntil(false, 5'000'000);
  CHECK(given == 5'000'000 + props::kShieldUs);
  CHECK(props::Shielded(given, 5'999'999));
  CHECK_FALSE(props::Shielded(given, 6'000'000));
  // Never shielded: a hit always counts.
  CHECK_FALSE(props::Shielded(0, 0));
  // At the clock's end, no wrap to a past time.
  CHECK(props::ShieldUntil(false, ~std::uint64_t{0} - 10) == props::kShieldHeld);
}

TEST_CASE("a rest of the record is put on our body once, not in a loop on one that will not stay") {
  props::Placed placed;
  const props::Key lamp{kBin, 0};
  const proto::Vec3 rest{-859.98f, 1836.17f, 36.10f};
  const proto::Vec3 fallen{-859.f, 1837.f, 35.2f};
  // There already: nothing to put.
  CHECK_FALSE(placed.Due(lamp, rest, {-859.98f, 1836.17f, 36.12f}));
  // Elsewhere: put there, once.
  CHECK(placed.Due(lamp, rest, fallen));
  placed.Put(lamp, rest);
  // Back where it lay a second later (its entity holds it, it fell): left alone.
  CHECK_FALSE(placed.Due(lamp, rest, fallen));
  // Another rest of it: put.
  const proto::Vec3 moved{-858.f, 1836.17f, 35.2f};
  CHECK(placed.Due(lamp, moved, fallen));
  placed.Put(lamp, moved);
  CHECK_FALSE(placed.Due(lamp, moved, fallen));
  // Streamed out (gone, or out of the check's reach), in again: put once more.
  placed.Gone(lamp);
  CHECK(placed.Due(lamp, moved, fallen));
  placed.Put(lamp, moved);
  placed.Keep({0.f, 0.f, 0.f}, 120.f);
  CHECK(placed.Size() == 0);
  CHECK(placed.Due(lamp, moved, fallen));
  placed.Put(lamp, moved);
  placed.Keep(moved, 120.f);
  CHECK(placed.Size() == 1);
}

TEST_CASE("a rest our game told is put already: our prop that moves on after it is not put back") {
  props::Record record;
  props::Placed placed;
  const props::Key part{kBin, 5};
  const proto::Vec3 rest{-1371.07f, 1292.03f, 41.67f};
  const proto::Vec3 slid{-1371.4f, 1292.03f, 41.5f};
  CHECK(props::TellOwnRest(record, placed,
                           {.owner = 1, .entity = kBin, .part = 5, .position = rest}));
  REQUIRE(record.Find(part) != nullptr);
  // Our physics moved it on unfollowed (devices-vending 2026-12-16): ours, left.
  CHECK_FALSE(placed.Due(part, record.Find(part)->position, slid));
  // The same rest again is no news; still ours, still left.
  CHECK_FALSE(props::TellOwnRest(record, placed,
                                 {.owner = 1, .entity = kBin, .part = 5, .position = rest}));
  CHECK_FALSE(placed.Due(part, rest, slid));
  // Streamed out and in again (the sector put it back where it stood): our
  // rest is put there once.
  placed.Keep({0.f, 0.f, 0.f}, 120.f);
  CHECK(placed.Due(part, rest, slid));
}

TEST_CASE("another game's prop is drawn between its states, carried on a little, then held") {
  props::Track track;
  CHECK(track.Add(1'000'000, {.entity = kBin, .position = {0.f, 0.f, 0.f}}));
  CHECK(track.Add(1'100'000,
                  {.entity = kBin, .position = {1.f, 0.f, 0.f}, .velocity = {10.f, 0.f, 0.f}}));
  // Older than the newest (the State channel reorders): dropped.
  CHECK_FALSE(track.Add(1'050'000, {.entity = kBin}));
  CHECK(track.At(1'050'000)->position.x == doctest::Approx(0.5f));
  CHECK(track.At(900'000)->position.x == doctest::Approx(0.f));
  // 100 ms past the last: along its velocity; long past: held 250 ms out.
  CHECK(track.At(1'200'000)->position.x == doctest::Approx(2.f));
  CHECK(track.At(9'000'000)->position.x == doctest::Approx(3.5f));
}

TEST_CASE("a round's props: the nearest 16, those left out first in the rounds after") {
  std::vector<props::Prop> moving;
  for (std::uint64_t i = 0; i < 20; ++i)
    moving.push_back({.entity = 1 + i, .position = {static_cast<float>(i), 0.f, 0.f}});
  const std::vector<proto::Vec3> viewers{{0.f, 0.f, 0.f}};
  props::Budget budget;
  const auto first = budget.Pick(moving, viewers);
  REQUIRE(first.size() == proto::kMaxPropsPerState);
  CHECK(first.front().entity == 1);
  const auto second = budget.Pick(moving, viewers);
  // The four left out are 20 m nearer now: in, ahead of most.
  CHECK(std::ranges::any_of(second, [](const auto &e) { return e.entity == 20; }));
  CHECK(props::Near({50.f, 0.f, 0.f}, viewers));
  CHECK_FALSE(props::Near({150.f, 0.f, 0.f}, viewers));
}

TEST_CASE("the area owner's moving props reach the players linked with it; a guest in its area "
          "asks it with a push") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  // The host's game runs the area: its bin flies, a shows it.
  CHECK(s->host->SendPropStates({.props = {Entry(kBin, 1.f)}}));
  REQUIRE(s->Until([&] { return !s->ga.moved.empty(); }));
  CHECK(s->ga.moved.front().owner == s->host->You());
  CHECK(s->ga.moved.front().props.front().entity == kBin);
  CHECK(s->a->PropSpeaker(kBin, 0) == std::optional<proto::PlayerId>{s->host->You()});
  // a's game does not run its area: it says nothing of props, it asks.
  CHECK_FALSE(s->a->SendPropStates({.props = {Entry(kCone, 2.f)}}));
  CHECK_FALSE(s->a->SendPropRest({.entity = kCone, .position = {2.f, 0.f, 0.f}}));
  s->a->SendPropPush({.entity = kCone, .position = {2.f, 0.f, 0.f}, .velocity = {0.f, 3.f, 0.f}});
  REQUIRE(s->Until([&] { return !s->h.pushed.empty(); }));
  CHECK(s->h.pushed.front().player == s->a->You());
  CHECK(s->h.pushed.front().velocity.y == 3.f);
  // The bin comes to rest: the session's record, a's too, the same.
  CHECK(s->host->SendPropRest({.entity = kBin, .position = {1.5f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return !s->ga.rested.empty(); }));
  CHECK(s->ga.rested.front().owner == s->host->You());
  CHECK(s->a->Props().Digest() == s->host->Props().Digest());
  // Never its own back.
  s->For(100ms);
  CHECK(s->h.moved.empty());
  CHECK(s->h.rested.empty());
  CHECK(s->ga.pushed.empty());
}

TEST_CASE("two games that run their areas: the first to speak for a prop has it, the other "
          "follows") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 120);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && !s->a->Linked().empty(); }));
  // The cone between them: a's game moves it first.
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 60.f)}}));
  REQUIRE(s->Until([&] { return !s->h.moved.empty(); }));
  CHECK(s->host->PropSpeaker(kCone, 0) == std::optional<proto::PlayerId>{s->a->You()});
  // The host's own word on it meanwhile goes nowhere; a's still does.
  const auto refused = s->host->PropsRefused();
  s->host->SendPropStates({.props = {Entry(kCone, 61.f)}});
  CHECK(s->host->PropsRefused() == refused + 1);
  CHECK_FALSE(s->host->SendPropRest({.entity = kCone, .position = {61.f, 0.f, 0.f}}));
  CHECK(s->a->SendPropRest({.entity = kCone, .position = {62.f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return !s->h.rested.empty() && s->a->Props().Size() == 1; }));
  CHECK(s->host->Props().Find({kCone, 0})->position.x == 62.f);
  s->For(100ms);
  CHECK(s->ga.moved.empty());
  CHECK(s->ga.rested.empty());
}

TEST_CASE("a game moving a prop finishes it when its area goes to another game, which waits") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 120);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && !s->a->Linked().empty(); }));
  // a's game moves the cone, then its V walks into the host's area as it
  // still rolls: told every tenth of a second all along.
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 60.f)}}));
  REQUIRE(s->Until([&] { return !s->h.moved.empty(); }));
  Place(*s->a, 3);
  auto told = std::chrono::steady_clock::now();
  REQUIRE(s->Until([&] {
    if (std::chrono::steady_clock::now() - told >= 100ms) {
      told = std::chrono::steady_clock::now();
      s->a->SendPropStates({.props = {Entry(kCone, 60.5f)}});
    }
    return s->a->AreaOwner(s->a->You()) == s->host->You();
  }));
  // Its word on the cone still goes, and is shown.
  const auto heard = s->h.moved.size();
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 61.f)}}));
  REQUIRE(s->Until([&] { return s->h.moved.size() > heard; }));
  CHECK(s->h.moved.back().props.front().position.x == 61.f);
  // The game that runs the area now waits: one game speaks for it at a time.
  CHECK(s->host->PropSpeaker(kCone, 0) == std::optional<proto::PlayerId>{s->a->You()});
  const auto refused = s->host->PropsRefused();
  s->host->SendPropStates({.props = {Entry(kCone, 62.f)}});
  CHECK(s->host->PropsRefused() == refused + 1);
  CHECK_FALSE(s->host->SendPropRest({.entity = kCone, .position = {62.f, 0.f, 0.f}}));
  // A prop a's game never spoke for is not its to start without its area.
  CHECK_FALSE(s->a->SendPropStates({.props = {Entry(kBin, 4.f)}}));
  // Its rest finishes it: the session's record.
  CHECK(s->a->SendPropRest({.entity = kCone, .position = {61.5f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return !s->h.rested.empty(); }));
  CHECK(s->host->Props().Find({kCone, 0})->position.x == 61.5f);
  CHECK(s->h.rested.front().owner == s->a->You());
}

TEST_CASE("props apart: no motion to who is not linked, every rest to everyone, and the record to "
          "a late joiner") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 600);
  REQUIRE(s->Until([&] { return s->a->OwnsArea() && s->a->Linked().empty(); }));
  CHECK(s->a->SendPropStates({.props = {Entry(kBin, 600.f)}}));
  CHECK(s->a->SendPropRest({.entity = kBin, .position = {601.f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return !s->h.rested.empty(); }));
  // The host's game is far: no motion shown, the rest kept for when it comes.
  CHECK(s->h.moved.empty());
  CHECK(s->h.rested.front().entity == kBin);
  s->host->SendPropRest({.entity = kCone, .position = {2.f, 0.f, 0.f}});
  REQUIRE(s->Until([&] { return s->a->Props().Size() == 2; }));

  std::string error;
  s->b = Endpoint::Join({"b"}, "127.0.0.1", s->host->LocalPort(), error, kQuick);
  REQUIRE(s->b);
  s->gb.endpoint = s->b.get();
  REQUIRE(s->Until([&] { return s->gb.rested.size() == 2; }));
  CHECK(s->b->Props().Digest() == s->host->Props().Digest());
  CHECK(s->a->Props().Digest() == s->host->Props().Digest());
  s->For(300ms);
  CHECK(s->gb.rested.size() == 2);
}

TEST_CASE("a push the prop's game cannot give is answered: broken there, or not in its world and "
          "the pusher's to say") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  // a's V kicked the bin and the cone; the host's game has neither to give
  // (pair-listen-far 2026-12-06: a node's instance broken on the host, whole
  // on the guest; the push was dropped and the guest put its instance back).
  s->a->SendPropPush({.entity = kBin, .velocity = {1.f, 0.f, 0.f}});
  s->a->SendPropPush({.entity = kCone, .velocity = {0.f, 1.f, 0.f}});
  REQUIRE(s->Until([&] { return s->h.pushed.size() == 2; }));
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kBin, .reason = proto::PropRefusal::Broken});
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kCone, .reason = proto::PropRefusal::Absent});
  REQUIRE(s->Until([&] { return s->ga.refused.size() == 2; }));
  CHECK(s->ga.refused[0].owner == s->host->You());
  CHECK(s->ga.refused[0].reason == proto::PropRefusal::Broken);
  CHECK(s->ga.refused[1].reason == proto::PropRefusal::Absent);
  // The cone is a's to say now, its area or not; the bin is not (it breaks).
  CHECK_FALSE(s->a->OwnsArea());
  CHECK_FALSE(s->a->SendPropStates({.props = {Entry(kBin, 3.f)}}));
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 3.f)}}));
  REQUIRE(s->Until([&] { return !s->h.moved.empty(); }));
  CHECK(s->h.moved.front().owner == s->a->You());
  CHECK(s->a->SendPropRest({.entity = kCone, .position = {3.5f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return s->host->Props().Knows({kCone, 0}); }));
  CHECK(s->host->Props().Find({kCone, 0})->owner == s->a->You());
  // Only the game the push went to answers it: a's game runs nothing of the
  // host's; the host never answers its own push.
  const auto refused = s->host->PropsRefused();
  s->a->SendPropRefused({.player = s->host->You(), .entity = kBin});
  REQUIRE(s->Until([&] { return s->host->PropsRefused() == refused + 1; }));
  s->host->SendPropRefused({.player = s->host->You(), .entity = kBin});
  s->For(100ms);
  CHECK(s->h.refused.empty());
  CHECK(s->ga.refused.size() == 2);
}

TEST_CASE("a refusal by the game a push went to reaches the pusher once its V parted from there") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  // a's V touched a prop of the host's area as it parted; the host's script
  // refused it (no body there) once a's area was its own, and the refusal
  // was dropped: a put the prop back 2 s later (pair-listen-far 2026-12-22).
  s->a->SendPropPush({.entity = kCone, .part = 1, .velocity = {0.f, 1.f, 0.f}});
  REQUIRE(s->Until([&] { return s->h.pushed.size() == 1; }));
  Place(*s->a, 1000);
  REQUIRE(s->Until([&] { return s->host->AreaOwner(s->a->You()) == s->a->You(); }));
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kCone, .part = 1, .reason = proto::PropRefusal::Absent});
  REQUIRE(s->Until([&] { return s->ga.refused.size() == 1; }));
  CHECK(s->ga.refused[0].owner == s->host->You());
  CHECK(s->ga.refused[0].reason == proto::PropRefusal::Absent);
  // a's to say: its states on that part pass, its area or not.
  auto part = Entry(kCone, 1000.f);
  part.part = 1;
  CHECK(s->a->SendPropStates({.props = {part}}));
  // Answered once: the same refusal again answers nothing.
  const auto refused = s->host->PropsRefused();
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kCone, .part = 1, .reason = proto::PropRefusal::Absent});
  CHECK(s->host->PropsRefused() == refused + 1);
}

TEST_CASE("a push the prop's game took no word of in time is answered late: the pusher's to say") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  // The host's V on its death screen: its world stands still, its script
  // takes no word (pair-aggro 2026-12-06: a's pushes never answered, each
  // part put back 2 s later); its plugin answers for it.
  s->a->SendPropPush({.entity = kCone, .velocity = {0.f, 1.f, 0.f}});
  REQUIRE(s->Until([&] { return s->h.pushed.size() == 1; }));
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kCone, .reason = proto::PropRefusal::Late});
  REQUIRE(s->Until([&] { return s->ga.refused.size() == 1; }));
  CHECK(s->ga.refused[0].reason == proto::PropRefusal::Late);
  // a's game follows the cone as its own: its motion and rest pass, and the
  // host's game puts it there once its world runs again (the record).
  CHECK_FALSE(s->a->OwnsArea());
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 3.f)}}));
  REQUIRE(s->Until([&] { return !s->h.moved.empty(); }));
  CHECK(s->h.moved.front().owner == s->a->You());
  CHECK(s->a->SendPropRest({.entity = kCone, .position = {3.5f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return s->host->Props().Knows({kCone, 0}); }));
  CHECK(s->host->Props().Find({kCone, 0})->owner == s->a->You());
}

TEST_CASE("a push on a prop the pusher's own game runs is nobody's to give, and answered so") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  const auto refused = s->host->PropsRefused();
  s->host->SendPropPush({.entity = kBin, .velocity = {1.f, 0.f, 0.f}});
  // The host's own push on a prop its own game runs: nobody else's to give,
  // and its own game hears so at its next update (never waits 2 s).
  CHECK(s->host->PropsRefused() == refused + 1);
  REQUIRE(s->Until([&] { return s->h.refused.size() == 1; }, 200ms));
  CHECK(s->h.refused[0].owner == s->host->You());
  CHECK(s->h.refused[0].player == s->host->You());
  CHECK(s->h.refused[0].reason == proto::PropRefusal::Yours);
  CHECK(s->ga.refused.empty());
  CHECK(s->a->PropSpeaker(kBin, 0) == std::nullopt);
}

TEST_CASE("a guest's push on a prop its own game speaks for is answered at once: its own to say") {
  auto s = Start();
  Place(*s->host, 0);
  Place(*s->a, 3);
  REQUIRE(s->Until([&] { return s->a->AreaOwner(s->a->You()) == s->host->You(); }));
  // The cone is a's to say (a push the host's game had no body for)...
  s->a->SendPropPush({.entity = kCone, .velocity = {0.f, 1.f, 0.f}});
  REQUIRE(s->Until([&] { return s->h.pushed.size() == 1; }));
  s->host->SendPropRefused(
      {.player = s->a->You(), .entity = kCone, .reason = proto::PropRefusal::Absent});
  REQUIRE(s->Until([&] { return s->ga.refused.size() == 1; }));
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 3.f)}}));
  REQUIRE(s->Until([&] { return !s->h.moved.empty(); }));
  CHECK(s->host->PropSpeaker(kCone, 0) == std::optional<proto::PlayerId>{s->a->You()});
  // ...a's game lost it (gone there: no rest told), then its V touched it
  // and asked the area's owner. The host hears a as its speaker for kHoldUs
  // yet: no other game is to give it, and a's game is told so at once, well
  // within the pusher's put back (pair-combat-target 2026-12-06: dropped at
  // the host, the guest's part put back 2 s later).
  const auto sent = std::chrono::steady_clock::now();
  s->a->SendPropPush({.entity = kCone, .velocity = {0.f, 2.f, 0.f}});
  REQUIRE(s->Until([&] { return s->ga.refused.size() == 2; }));
  CHECK(std::chrono::steady_clock::now() - sent < std::chrono::microseconds(props::kPushAnswerUs));
  CHECK(s->ga.refused[1].owner == s->host->You());
  CHECK(s->ga.refused[1].reason == proto::PropRefusal::Yours);
  CHECK(s->h.pushed.size() == 1);
  // Still a's to say: its motion passes, its area or not.
  CHECK_FALSE(s->a->OwnsArea());
  CHECK(s->a->SendPropStates({.props = {Entry(kCone, 3.5f)}}));
  CHECK(s->a->SendPropRest({.entity = kCone, .position = {3.5f, 0.f, 0.f}}));
  REQUIRE(s->Until([&] { return s->host->Props().Knows({kCone, 0}); }));
  CHECK(s->host->Props().Find({kCone, 0})->owner == s->a->You());
}

namespace {
tandem::props::BodyFilters Shaped(std::vector<tandem::props::Filter> each) {
  tandem::props::BodyFilters out;
  out.shapes = static_cast<std::uint32_t>(each.size());
  out.one = each.front();
  if (std::ranges::any_of(each, [&](const auto &f) { return !(f == each.front()); }))
    out.each = std::move(each);
  return out;
}
} // namespace

TEST_CASE("a held body's filters: known unless every shape is zero; zeroed with its put back's "
          "writes") {
  using namespace tandem::props;
  const Filter a{0x11, 0x22}, b{0x33, 0x44}, zero{};
  CHECK(Known(Shaped({a, a})));
  CHECK(Known(Shaped({a, zero})));
  CHECK_FALSE(Known(Shaped({zero, zero, zero})));
  // One on every shape: zeroed and put back through SetSimulationFilter
  // (one queue key); shapes that differ: both shape by shape (research
  // devices.md §13.437: a zero on every shape and a put back by shape are
  // different keys, and the zero could stay last).
  CHECK_FALSE(ZeroShapeByShape(Shaped({a, a})));
  CHECK(ZeroShapeByShape(Shaped({a, b})));
}

TEST_CASE("kept filters: let go entries make room, held ones never; a let go one is let go even "
          "when its node is gone") {
  using namespace tandem::props;
  FilterKeep keep;
  const auto filters = Shaped({{1, 2}});
  for (std::uint32_t i = 0; i < FilterKeep::kMost; ++i)
    REQUIRE(keep.Keep(7, i, filters));
  CHECK(keep.Held() == FilterKeep::kMost);
  // Every one held: a new one is refused.
  CHECK_FALSE(keep.Keep(8, 0, filters));
  // One let go (its release, whatever became of its node): it makes room.
  BodyFilters out;
  REQUIRE(keep.Take(7, 3, false, out));
  CHECK(out.one == Filter{1, 2});
  CHECK(keep.Keep(8, 0, filters));
  CHECK(keep.Size() == FilterKeep::kMost);
  CHECK_FALSE(keep.Take(7, 3, true, out));
  // Kept again for the same body: replaced, not doubled.
  CHECK(keep.Keep(8, 0, Shaped({{5, 6}})));
  REQUIRE(keep.Take(8, 0, true, out));
  CHECK(out.one == Filter{5, 6});
  CHECK(keep.Size() == FilterKeep::kMost);
}

TEST_CASE("a body whose shapes all read zero takes another instance's of its node: as many "
          "shapes, known") {
  using namespace tandem::props;
  const Filter a{0x11, 0x22}, b{0x33, 0x44}, zero{};
  FilterKeep keep;
  REQUIRE(keep.Keep(9, 0, Shaped({a, b})));
  BodyFilters out;
  // spectate-ride-av 2026-12-21: node de380ba6af1ccac3, part 0 held
  // (its filters kept), part 1 read zero on every shape.
  REQUIRE(keep.Sibling(9, 1, 2, out));
  CHECK(out.each == std::vector<Filter>{a, b});
  // Not its own entry, not another node's, not another shape count.
  CHECK_FALSE(keep.Sibling(9, 0, 2, out));
  CHECK_FALSE(keep.Sibling(10, 1, 2, out));
  CHECK_FALSE(keep.Sibling(9, 1, 3, out));
  // A kept one that is zero itself gives nothing.
  REQUIRE(keep.Keep(11, 0, Shaped({zero, zero})));
  CHECK_FALSE(keep.Sibling(11, 1, 2, out));
  // Read now: the first known one with as many shapes.
  const std::vector<BodyFilters> read{Shaped({zero, zero}), Shaped({a}), Shaped({b, a})};
  const auto *sibling = SiblingOf(read, 2);
  REQUIRE(sibling);
  CHECK(sibling->each == std::vector<Filter>{b, a});
  CHECK(SiblingOf(read, 1)->one == a);
  CHECK_FALSE(SiblingOf(read, 3));
}
