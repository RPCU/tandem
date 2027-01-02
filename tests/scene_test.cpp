// Scene replay without the game (docs/architecture/scene-replay.md): what
// the host says of its scene, what a guest does with it, where a guest's V
// may stand, and the whole path through real endpoints over loopback UDP: a
// guest arriving mid-scene, a skip, an interruption, a host that vanishes,
// the epoch fence and the digests.

#include "ports.hpp"
#include "slowdown.hpp"
#include "tandem/endpoint.hpp"
#include "tandem/pose.hpp"
#include "tandem/rigpose.hpp"
#include "tandem/scene.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <cmath>
#include <functional>
#include <numbers>

using namespace std::chrono_literals;
using namespace tandem;

namespace {
using test::NextPort;
using Kind = scene::Cue::Kind;

constexpr std::uint64_t kSecond = 1'000'000;
constexpr std::uint64_t kT0 = 5'000 * kSecond; // a host clock
constexpr std::uint64_t kScene = 0xabcdef0123ull;

bool Pump(std::vector<Endpoint *> endpoints,
          const std::function<bool(std::size_t, const std::vector<SessionEvent> &)> &done,
          std::chrono::milliseconds limit = 3s) {
  const auto deadline = std::chrono::steady_clock::now() + test::Patience(limit);
  bool finished = false;
  while (!finished && std::chrono::steady_clock::now() < deadline)
    for (std::size_t i = 0; i < endpoints.size(); ++i)
      finished = done(i, endpoints[i]->Update(1ms)) || finished;
  return finished;
}

constexpr Timing kFast{.timeout = 1000ms, .takeover = 400ms};

template <class T> const T *Find(const std::vector<proto::Message> &messages) {
  for (const auto &message : messages)
    if (const auto *found = std::get_if<T>(&message))
      return found;
  return nullptr;
}

std::size_t Count(const std::vector<scene::Cue> &cues, Kind kind) {
  return static_cast<std::size_t>(
      std::ranges::count_if(cues, [&](const auto &cue) { return cue.kind == kind; }));
}

const scene::Cue *First(const std::vector<scene::Cue> &cues, Kind kind) {
  for (const auto &cue : cues)
    if (cue.kind == kind)
      return &cue;
  return nullptr;
}

scene::HostSample Talk(std::uint64_t which = kScene) {
  return {.scene = which,
          .tier = 3,
          .host = {10.f, 10.f, 5.f},
          .actors = {{.npc = 7, .position = {10.f, 13.f, 5.f}},
                     {.npc = 4, .position = {12.f, 12.f, 5.f}, .flags = proto::kActorGhost}}};
}

// A guest's game as the plugin drives it: every scene message through a
// Replay at that endpoint's host clock.
struct Watcher {
  scene::Replay replay;
  std::vector<scene::Cue> cues;
  void Take(Endpoint &endpoint, const std::vector<SessionEvent> &events) {
    for (const auto &event : events) {
      if (const auto *story = std::get_if<events::Story>(&event)) {
        auto more = replay.Note(story->message, endpoint.HostNowUs());
        cues.insert(cues.end(), more.begin(), more.end());
      } else if (std::holds_alternative<events::Ended>(event)) {
        auto more = replay.Reset();
        cues.insert(cues.end(), more.begin(), more.end());
      }
    }
  }
};
} // namespace

TEST_CASE(
    "the host's stage: a scene begins with its cast and staging, and says only what changes") {
  scene::Stage stage;
  CHECK(stage.Update({}, kT0).empty());

  auto out = stage.Update(Talk(), kT0);
  REQUIRE(out.size() == 2);
  const auto *state = Find<proto::SceneState>(out);
  const auto *cast = Find<proto::SceneCast>(out);
  REQUIRE((state && cast));
  CHECK(state->scene == kScene);
  CHECK(state->play == 1);
  CHECK(state->startUs == kT0);
  CHECK(state->tier == 3);
  CHECK(state->rate == 1.f);
  CHECK((state->flags & proto::kSceneStaged) != 0);
  // The middle of the host's V and the two actors; facing it from the host.
  CHECK(state->anchor.x == doctest::Approx(32.f / 3.f));
  CHECK(state->anchor.y == doctest::Approx(35.f / 3.f));
  CHECK(state->radius > 1.f);
  CHECK(std::abs(state->yaw) < 1.f);
  REQUIRE(cast->actors.size() == 2);
  CHECK(cast->play == 1);
  CHECK(cast->actors[0].npc == 4); // sorted
  CHECK(cast->actors[0].flags == proto::kActorGhost);

  // The same again: nothing. A small shuffle: nothing.
  CHECK(stage.Update(Talk(), kT0 + kSecond).empty());
  auto shuffled = Talk();
  shuffled.actors[0].position.x += 0.3f;
  CHECK(stage.Update(shuffled, kT0 + 2 * kSecond).empty());
  // An actor walks off: the staging follows.
  auto walked = Talk();
  walked.actors[0].position.y += 6.f;
  out = stage.Update(walked, kT0 + 3 * kSecond);
  REQUIRE(out.size() == 1);
  CHECK(Find<proto::SceneState>(out)->anchor.y > state->anchor.y + 1.f);

  // Johnny goes: the cast says so, whole.
  walked.actors.pop_back();
  out = stage.Update(walked, kT0 + 4 * kSecond);
  const auto *smaller = Find<proto::SceneCast>(out);
  REQUIRE(smaller);
  CHECK(smaller->actors.size() == 1);

  // The host fast-forwards, then a hub holds the scene's time.
  walked.rate = 4.f;
  out = stage.Update(walked, kT0 + 5 * kSecond);
  REQUIRE(Find<proto::SceneState>(out));
  CHECK((Find<proto::SceneState>(out)->flags & proto::kSceneSkipping) != 0);
  walked.rate = 1.f;
  walked.held = true;
  out = stage.Update(walked, kT0 + 6 * kSecond);
  CHECK((Find<proto::SceneState>(out)->flags & proto::kSceneHeld) != 0);
  CHECK(Find<proto::SceneState>(out)->rate == 0.f);

  // Over, with nobody speaking: a plain end. The next scene is another play.
  out = stage.Update({}, kT0 + 7 * kSecond);
  REQUIRE(out.size() == 1);
  CHECK(Find<proto::SceneState>(out)->scene == 0);
  CHECK(Find<proto::SceneState>(out)->play == 1);
  CHECK(Find<proto::SceneState>(out)->flags == 0);
  CHECK_FALSE(stage.On());
  out = stage.Update(Talk(), kT0 + 8 * kSecond);
  CHECK(Find<proto::SceneState>(out)->play == 2);
  // One scene straight into another: a new play, a new cast.
  out = stage.Update(Talk(kScene + 1), kT0 + 9 * kSecond);
  REQUIRE(out.size() == 2);
  CHECK(Find<proto::SceneState>(out)->play == 3);
  CHECK(Find<proto::SceneCast>(out)->play == 3);
}

TEST_CASE("the host's stage: a tier 1 scene with nobody to show is not announced; a play keeps "
          "its name") {
  scene::Stage stage;
  scene::Replay replay;
  // Full gameplay, V counted in a quest's background scene, no actor: nothing.
  scene::HostSample background{.scene = scene::kUnnamedScene, .tier = 1, .host = {10.f, 10.f, 5.f}};
  CHECK(stage.Update(background, kT0).empty());
  CHECK_FALSE(stage.On());
  CHECK(stage.Play() == 0);

  // An actor comes into it (the test scene, a walk-and-talk): a play, unnamed.
  auto walk = Talk(scene::kUnnamedScene);
  walk.tier = 1;
  auto out = stage.Update(walk, kT0 + kSecond);
  REQUIRE(Find<proto::SceneState>(out));
  CHECK(Find<proto::SceneState>(out)->play == 1);
  CHECK(Find<proto::SceneState>(out)->scene == scene::kUnnamedScene);
  std::size_t begins = 0;
  for (const auto &message : out)
    begins += Count(replay.Note(message, kT0 + kSecond), Kind::Begin);
  CHECK(begins == 1);

  // Its node is seen: the same play takes the name, for a guest a change.
  walk.scene = kScene;
  out = stage.Update(walk, kT0 + 2 * kSecond);
  REQUIRE(out.size() == 1);
  CHECK(Find<proto::SceneState>(out)->play == 1);
  CHECK(Find<proto::SceneState>(out)->scene == kScene);
  const auto cues = replay.Note(out[0], kT0 + 2 * kSecond);
  CHECK(Count(cues, Kind::Change) == 1);
  CHECK(Count(cues, Kind::Begin) == 0);
  CHECK(Count(cues, Kind::End) == 0);

  // The node is older than the plugin looks back: the play goes on, named.
  walk.scene = scene::kUnnamedScene;
  CHECK(stage.Update(walk, kT0 + 6 * kSecond).empty());
  CHECK(stage.State().scene == kScene);
  CHECK(stage.Play() == 1);

  // Another scene's node: another play.
  walk.scene = kScene + 1;
  out = stage.Update(walk, kT0 + 7 * kSecond);
  CHECK(Find<proto::SceneState>(out)->play == 2);

  // Its actors leave, V still in it at tier 1: over for the guests.
  out = stage.Update(background, kT0 + 8 * kSecond);
  REQUIRE(out.size() == 1);
  CHECK(Find<proto::SceneState>(out)->scene == 0);
  CHECK(Find<proto::SceneState>(out)->play == 2);
  CHECK(stage.Update(background, kT0 + 9 * kSecond).empty());

  // A scene that holds V (tier 2 and up) is announced with nobody in it.
  background.tier = 2;
  out = stage.Update(background, kT0 + 10 * kSecond);
  REQUIRE(Find<proto::SceneState>(out));
  CHECK(Find<proto::SceneState>(out)->play == 3);
}

TEST_CASE("the host's stage: lines carry their start, a hide before the end is a cut, an end "
          "mid-line an interruption") {
  scene::Stage stage;
  stage.Update(Talk(), kT0);
  const auto line = stage.Line(501, 7, proto::kNoPlayer, 4.f, 0, kT0 + kSecond);
  REQUIRE(line);
  CHECK(line->play == 1);
  CHECK(line->startUs == kT0 + kSecond);
  CHECK(line->speaker == 7);
  // Its subtitle goes when it is over: nothing to say.
  CHECK_FALSE(stage.Hide(501, kT0 + 5 * kSecond).has_value());
  CHECK_FALSE(stage.Hide(501, kT0 + 5 * kSecond).has_value()); // nor twice

  // The host skips the next one: a cut.
  REQUIRE(stage.Line(502, 0, 1, 6.f, 0, kT0 + 6 * kSecond));
  const auto cut = stage.Hide(502, kT0 + 7 * kSecond);
  REQUIRE(cut);
  CHECK((cut->flags & proto::kVoiceStop) != 0);
  CHECK(cut->line == 502);

  // A bark and a holocall are no scene's.
  const auto bark = stage.Line(600, 9, proto::kNoPlayer, 2.f, proto::kVoiceOverhead, kT0);
  REQUIRE(bark);
  CHECK(bark->play == 0);

  // The scene ends while someone speaks: interrupted.
  REQUIRE(stage.Line(503, 7, proto::kNoPlayer, 8.f, 0, kT0 + 10 * kSecond));
  const auto out = stage.Update({}, kT0 + 11 * kSecond);
  REQUIRE(out.size() == 1);
  CHECK((Find<proto::SceneState>(out)->flags & proto::kSceneInterrupted) != 0);
}

TEST_CASE("the host's stage: a line before its scene's announcement waits for it and carries its "
          "play; a V's line out of any scene is its bark") {
  // pair-same-spot 2026-12-21: a V's line said outside any scene, its guest
  // looked for its lipsync clip in no scene (`v lipsync`).
  scene::Stage stage;
  const auto at = [](const std::vector<proto::Message> &out, auto pick) {
    for (std::size_t i = 0; i < out.size(); ++i)
      if (pick(out[i]))
        return static_cast<int>(i);
    return -1;
  };
  const auto isState = [](const proto::Message &m) {
    return std::holds_alternative<proto::SceneState>(m);
  };
  const auto isLine = [](const proto::Message &m) {
    return std::holds_alternative<proto::SceneLine>(m);
  };
  // Our V's first line comes before the sample that announces its scene.
  CHECK_FALSE(stage.Line(501, 0, 1, 3.f, 0, kT0).has_value());
  const auto begun = stage.Update(Talk(), kT0 + 200'000);
  REQUIRE(at(begun, isLine) > at(begun, isState));
  REQUIRE(at(begun, isState) >= 0);
  const auto *first = Find<proto::SceneLine>(begun);
  REQUIRE(first);
  CHECK(first->line == 501);
  CHECK(first->play == 1);
  CHECK(first->startUs == kT0);
  CHECK(first->flags == 0);
  CHECK(stage.Update(Talk(), kT0 + kSecond).empty()); // said once
  // Held and cut: never said; its hide says nothing either.
  stage.Update({}, kT0 + 2 * kSecond); // the scene is over
  CHECK_FALSE(stage.Line(502, 0, 1, 2.f, 0, kT0 + 3 * kSecond).has_value());
  CHECK_FALSE(stage.Hide(502, kT0 + 3 * kSecond + 100'000).has_value());
  CHECK(stage.Update({}, kT0 + 3 * kSecond + 250'000).empty());
  // No scene holds our V: its line is its bark; an NPC's line outside a
  // scene is said as it was, outside a scene.
  CHECK_FALSE(stage.Line(503, 0, 1, 2.f, 0, kT0 + 4 * kSecond).has_value());
  CHECK_FALSE(stage.Line(504, 7, proto::kNoPlayer, 2.f, 0, kT0 + 4 * kSecond).has_value());
  const auto loose = stage.Update({}, kT0 + 4 * kSecond + 250'000);
  REQUIRE(loose.size() == 2);
  for (const auto &message : loose) {
    const auto *line = std::get_if<proto::SceneLine>(&message);
    REQUIRE(line);
    CHECK(line->play == 0);
    CHECK(((line->flags & proto::kVoiceOverhead) != 0) == (line->line == 503));
  }
  // A scene holds our V but is not announced (tier 1, nobody to show):
  // neither a play nor a bark (its scene is not known to the guests).
  CHECK_FALSE(stage.Line(505, 0, 1, 2.f, 0, kT0 + 5 * kSecond).has_value());
  const auto quiet = stage.Update({.scene = kScene, .tier = 1}, kT0 + 5 * kSecond + 250'000);
  const auto *unknown = Find<proto::SceneLine>(quiet);
  REQUIRE(unknown);
  CHECK(unknown->play == 0);
  CHECK(unknown->flags == 0);
  // No sample for longer than kLineHoldUs (a loading screen): it is past.
  CHECK_FALSE(stage.Line(506, 0, 1, 5.f, 0, kT0 + 6 * kSecond).has_value());
  CHECK(stage.Update({}, kT0 + 6 * kSecond + scene::kLineHoldUs + 1).empty());
  // A bark and a holocall still go at once.
  CHECK(stage.Line(600, 9, proto::kNoPlayer, 2.f, proto::kVoiceOverhead, kT0 + 8 * kSecond));
  CHECK(stage.Line(601, 0, 1, 2.f, proto::kVoiceHolocall, kT0 + 8 * kSecond));
}

TEST_CASE("the host's stage: a scene whose class is not known waits for it, kClassWaitUs at most, "
          "then begins as first sampled with its lines") {
  // pair-listen-host 2026-12-22: Viktor's conversation, its class known
  // 2.4 s after it held V, was staged as the host's story scene meanwhile.
  auto pending = Talk();
  pending.classPending = true;
  // Known private within the wait: never announced, nor its lines.
  {
    scene::Stage stage;
    CHECK(stage.Update(pending, kT0).empty());
    CHECK_FALSE(stage.Line(701, 7, proto::kNoPlayer, 4.f, 0, kT0 + 300'000).has_value());
    CHECK(stage.Update(pending, kT0 + kSecond).empty());
    auto minor = Talk();
    minor.isPrivate = true;
    CHECK(stage.Update(minor, kT0 + 2 * kSecond).empty());
    CHECK_FALSE(stage.On());
    CHECK(stage.Update(Talk(), kT0 + 2 * kSecond + 250'000).size() > 0); // another, known
  }
  // Known open within the wait: announced as begun at its first sample, its
  // line held since then said with its own start (the guest seeks into it).
  {
    scene::Stage stage;
    CHECK(stage.Update(pending, kT0).empty());
    CHECK_FALSE(stage.Line(702, 7, proto::kNoPlayer, 4.f, 0, kT0 + 300'000).has_value());
    CHECK(stage.Update(pending, kT0 + kSecond + kSecond / 2).empty());
    const auto out = stage.Update(Talk(), kT0 + 2 * kSecond);
    const auto *state = Find<proto::SceneState>(out);
    REQUIRE(state);
    CHECK(state->play == 1);
    CHECK(state->startUs == kT0);
    const auto *line = Find<proto::SceneLine>(out);
    REQUIRE(line);
    CHECK(line->line == 702);
    CHECK(line->play == 1);
    CHECK(line->startUs == kT0 + 300'000);
  }
  // Never known (an unnamed scene): announced once the wait is over, as
  // begun at its first sample.
  {
    scene::Stage stage;
    CHECK(stage.Update(pending, kT0).empty());
    CHECK(stage.Update(pending, kT0 + scene::kClassWaitUs - 1).empty());
    const auto out = stage.Update(pending, kT0 + scene::kClassWaitUs);
    const auto *state = Find<proto::SceneState>(out);
    REQUIRE(state);
    CHECK(state->startUs == kT0);
    // A pending class later is no matter: the play is on.
    CHECK(stage.On());
    CHECK(stage.Update(pending, kT0 + scene::kClassWaitUs + kSecond).empty());
  }
  // Known at once: no wait.
  {
    scene::Stage stage;
    const auto out = stage.Update(Talk(), kT0);
    const auto *state = Find<proto::SceneState>(out);
    REQUIRE(state);
    CHECK(state->startUs == kT0);
  }
}

TEST_CASE("a private scene is never announced, nor its lines") {
  scene::Stage stage;
  auto date = Talk();
  date.isPrivate = true;
  CHECK(stage.Update(date, kT0).empty());
  CHECK_FALSE(stage.On());
  CHECK_FALSE(stage.Line(501, 7, proto::kNoPlayer, 4.f, 0, kT0).has_value());
  CHECK_FALSE(stage.Line(502, 7, proto::kNoPlayer, 4.f, proto::kVoiceHolocall, kT0).has_value());

  // A scene everyone watched turns private (the others walk off, the
  // classification arrives late): it ends for them, and stays ended.
  scene::Stage open;
  REQUIRE(open.Update(Talk(), kT0).size() == 2);
  const auto out = open.Update(date, kT0 + kSecond);
  REQUIRE(out.size() == 1);
  CHECK(Find<proto::SceneState>(out)->scene == 0);
  CHECK(open.Update(date, kT0 + 2 * kSecond).empty());
  CHECK_FALSE(open.Line(503, 7, proto::kNoPlayer, 4.f, 0, kT0 + 2 * kSecond).has_value());
  // Private no more (a public scene follows): lines go again.
  open.Update(Talk(kScene + 5), kT0 + 3 * kSecond);
  CHECK(open.Line(504, 7, proto::kNoPlayer, 4.f, 0, kT0 + 3 * kSecond).has_value());
}

TEST_CASE("a guest's replay: begin, cast, voices, a skip, the end") {
  scene::Stage stage;
  scene::Replay replay;
  std::vector<scene::Cue> cues;
  const auto feed = [&](const std::vector<proto::Message> &messages, std::uint64_t now) {
    cues.clear();
    for (const auto &message : messages) {
      auto more = replay.Note(message, now);
      cues.insert(cues.end(), more.begin(), more.end());
    }
  };
  feed(stage.Update(Talk(), kT0), kT0 + 40'000);
  REQUIRE(cues.size() == 3);
  CHECK(cues[0].kind == Kind::Begin);
  CHECK(cues[0].state.scene == kScene);
  CHECK(Count(cues, Kind::Actor) == 2);
  CHECK(replay.On());
  CHECK(replay.Acts(7));
  CHECK_FALSE(replay.Acts(8));

  // A line, heard 40 ms after it began: from its start.
  const auto first = *stage.Line(501, 7, proto::kNoPlayer, 4.f, 0, kT0 + kSecond);
  feed({first}, kT0 + kSecond + 40'000);
  REQUIRE(cues.size() == 1);
  CHECK(cues[0].kind == Kind::Voice);
  CHECK(cues[0].seconds == 0.f);
  CHECK(cues[0].line.speaker == 7);
  // The same again (a resync): it plays already.
  feed({first}, kT0 + 2 * kSecond);
  CHECK(cues.empty());
  // The same line said again later (a bark twice): it starts over.
  auto again = first;
  again.startUs += kSecond;
  feed({again}, kT0 + 2 * kSecond + 100'000);
  REQUIRE(cues.size() == 2);
  CHECK(cues[0].kind == Kind::VoiceStop);
  CHECK(cues[1].kind == Kind::Voice);
  CHECK(replay.Speaking() == 1);
  // The same speaker's next line stops the first.
  feed({*stage.Line(502, 7, proto::kNoPlayer, 4.f, 0, kT0 + 3 * kSecond)}, kT0 + 3 * kSecond);
  REQUIRE(cues.size() == 2);
  CHECK(cues[0].kind == Kind::VoiceStop);
  CHECK(cues[0].line.line == 501);
  CHECK(cues[1].kind == Kind::Voice);
  // The host's V answers over it: both play.
  feed({*stage.Line(503, 0, 1, 5.f, 0, kT0 + 4 * kSecond)}, kT0 + 4 * kSecond);
  CHECK(Count(cues, Kind::Voice) == 1);
  CHECK(Count(cues, Kind::VoiceStop) == 0);
  CHECK(replay.Speaking() == 2);

  // The host fast-forwards: the voices stop, lines begun meanwhile are not
  // played, the scene goes on.
  auto fast = Talk();
  fast.rate = 4.f;
  feed(stage.Update(fast, kT0 + 5 * kSecond), kT0 + 5 * kSecond);
  CHECK(Count(cues, Kind::VoiceStop) == 2);
  CHECK(Count(cues, Kind::Change) == 1);
  CHECK(replay.Speaking() == 0);
  feed({*stage.Line(504, 7, proto::kNoPlayer, 4.f, 0, kT0 + 5 * kSecond)}, kT0 + 5 * kSecond);
  CHECK(cues.empty());
  feed(stage.Update(Talk(), kT0 + 6 * kSecond), kT0 + 6 * kSecond);
  CHECK(Count(cues, Kind::Change) == 1);

  // A choice made, the scene goes on with another cast.
  auto after = Talk();
  after.actors.erase(after.actors.begin());
  after.actors.push_back({.npc = 9, .position = {9.f, 12.f, 5.f}});
  feed(stage.Update(after, kT0 + 7 * kSecond), kT0 + 7 * kSecond);
  REQUIRE(Count(cues, Kind::ActorGone) == 1);
  CHECK(First(cues, Kind::ActorGone)->actor.npc == 7);
  REQUIRE(Count(cues, Kind::Actor) == 1);
  CHECK(First(cues, Kind::Actor)->actor.npc == 9);

  // A cut line, then the end: voices stop, every actor is let go.
  feed({*stage.Line(505, 9, proto::kNoPlayer, 9.f, 0, kT0 + 8 * kSecond)}, kT0 + 8 * kSecond);
  feed(stage.Update({}, kT0 + 9 * kSecond), kT0 + 9 * kSecond);
  CHECK(Count(cues, Kind::VoiceStop) == 1);
  CHECK(Count(cues, Kind::ActorGone) == 2);
  REQUIRE(Count(cues, Kind::End) == 1);
  CHECK((cues.back().state.flags & proto::kSceneInterrupted) != 0);
  CHECK(cues.back().kind == Kind::End);
  CHECK_FALSE(replay.On());
  CHECK(replay.Cast().empty());
}

TEST_CASE(
    "a guest's replay: late lines seek or are dropped, old plays are void, a reset frees all") {
  scene::Replay replay;
  proto::SceneState state{.scene = kScene, .play = 4, .startUs = kT0, .tier = 4};
  // Heard 12 s into the scene (a late joiner).
  auto cues = replay.Note(state, kT0 + 12 * kSecond);
  REQUIRE(cues.size() == 1);
  CHECK(cues[0].seconds == doctest::Approx(12.f));
  CHECK(replay.Seconds(kT0 + 13 * kSecond) == doctest::Approx(13.f));
  replay.Note(proto::SceneCast{.play = 4, .actors = {{7, 0}}}, kT0 + 12 * kSecond);

  // A line begun 2 s ago of 6: from 2 s in.
  cues = replay.Note(
      proto::SceneLine{
          .play = 4, .line = 1, .speaker = 7, .startUs = kT0 + 10 * kSecond, .duration = 6.f},
      kT0 + 12 * kSecond);
  REQUIRE(cues.size() == 1);
  CHECK(cues[0].kind == Kind::Voice);
  CHECK(cues[0].seconds == doctest::Approx(2.f));
  // One that is all but over: not played.
  cues = replay.Note(
      proto::SceneLine{
          .play = 4, .line = 2, .speakerPlayer = 1, .startUs = kT0 + 8 * kSecond, .duration = 4.1f},
      kT0 + 12 * kSecond);
  CHECK(cues.empty());
  CHECK(replay.Stale() == 1);
  // A line or a cast of another play, the end of another play: void.
  CHECK(replay
            .Note(proto::SceneLine{.play = 3, .line = 3, .startUs = kT0 + 12 * kSecond},
                  kT0 + 12 * kSecond)
            .empty());
  CHECK(replay.Note(proto::SceneCast{.play = 3}, kT0 + 12 * kSecond).empty());
  CHECK(replay.Note(proto::SceneState{.play = 3}, kT0 + 12 * kSecond).empty());
  CHECK(replay.On());
  // A cut of a line we never played: nothing.
  CHECK(replay
            .Note(proto::SceneLine{.play = 4, .line = 2, .flags = proto::kVoiceStop},
                  kT0 + 12 * kSecond)
            .empty());
  // A bark outside any scene plays; it survives the scene's end.
  cues = replay.Note(proto::SceneLine{.line = 9,
                                      .speaker = 30,
                                      .startUs = kT0 + 12 * kSecond,
                                      .duration = 20.f,
                                      .flags = proto::kVoiceOverhead},
                     kT0 + 12 * kSecond);
  CHECK(Count(cues, Kind::Voice) == 1);

  // Another scene with no end of this one in between: ours ends first.
  state.play = 5;
  state.scene = kScene + 1;
  cues = replay.Note(state, kT0 + 13 * kSecond);
  REQUIRE(cues.size() == 4);
  CHECK(cues[0].kind == Kind::VoiceStop);
  CHECK(cues[0].line.line == 1);
  CHECK(cues[1].kind == Kind::ActorGone);
  CHECK(cues[2].kind == Kind::End);
  CHECK(cues[3].kind == Kind::Begin);
  CHECK(replay.Speaking() == 1); // the bark

  // Lines end by themselves.
  replay.Tick(kT0 + 40 * kSecond);
  CHECK(replay.Speaking() == 0);

  // The host is gone: the scene stops, as an interruption.
  replay.Note(proto::SceneCast{.play = 5, .actors = {{7, 0}, {8, proto::kActorGhost}}},
              kT0 + 41 * kSecond);
  replay.Note(proto::SceneLine{.play = 5, .line = 11, .speaker = 8, .startUs = kT0 + 41 * kSecond},
              kT0 + 41 * kSecond);
  cues = replay.Reset();
  CHECK(Count(cues, Kind::VoiceStop) == 1);
  CHECK(Count(cues, Kind::ActorGone) == 2);
  REQUIRE(Count(cues, Kind::End) == 1);
  CHECK((First(cues, Kind::End)->state.flags & proto::kSceneInterrupted) != 0);
  CHECK_FALSE(replay.On());
  CHECK(replay.Reset().empty());
}

TEST_CASE("a place to watch from: beside the host, clear of everyone, out of its line of sight") {
  // The host at the origin looks north at two actors.
  const proto::Vec3 host{0.f, 0.f, 2.f};
  const std::vector<proto::Vec3> actors{{-0.6f, 3.f, 2.f}, {0.7f, 3.2f, 2.f}};
  proto::SceneState state{.scene = kScene,
                          .play = 1,
                          .flags = proto::kSceneStaged,
                          .anchor = {0.f, 2.f, 2.f},
                          .radius = 2.f};
  // Our V arrives from the east.
  const proto::Vec3 own{9.f, 1.f, 2.4f};
  const auto spot = scene::WatchSpot(state, actors, host, own);
  REQUIRE(spot.found);
  CHECK(spot.position.x > 0.f);                // our side
  CHECK(spot.position.y < state.anchor.y + 1); // the host's half of the ring
  CHECK(spot.position.z == host.z);            // the host's floor
  for (const auto &body : actors)
    CHECK(std::hypot(spot.position.x - body.x, spot.position.y - body.y) >=
          scene::kSpotClearMetres);
  CHECK(std::hypot(spot.position.x, spot.position.y) >= scene::kSpotClearMetres);
  // Not between the host and the actors, nor right behind the host.
  const float bearing = std::atan2(spot.position.y - state.anchor.y, spot.position.x);
  const float toHost = std::atan2(host.y - state.anchor.y, host.x);
  CHECK(std::abs(std::remainder(bearing - toHost, 2.f * 3.14159265f)) > 0.4f);
  // It faces the scene: forward (-sin yaw, cos yaw) points at the middle.
  const float fx = -std::sin(spot.yaw), fy = std::cos(spot.yaw);
  const float tx = state.anchor.x - spot.position.x, ty = state.anchor.y - spot.position.y;
  CHECK((fx * tx + fy * ty) / std::hypot(tx, ty) > 0.99f);

  // Another watcher already stands there: the next place.
  std::vector<proto::Vec3> taken = actors;
  taken.push_back(spot.position);
  const auto second = scene::WatchSpot(state, taken, host, own);
  REQUIRE(second.found);
  CHECK(std::hypot(second.position.x - spot.position.x, second.position.y - spot.position.y) >=
        scene::kSpotClearMetres);

  // No staging, no place.
  state.flags = 0;
  CHECK_FALSE(scene::WatchSpot(state, actors, host, own).found);
  CHECK_FALSE(scene::WatchSpot({}, actors, host, own).found);
}

TEST_CASE("our V is never left inside an actor") {
  const std::vector<proto::Vec3> actors{{0.f, 0.f, 0.f}, {5.f, 0.f, 0.f}};
  // Clear: no step.
  auto step = scene::KeepOut({2.f, 0.f, 0.f}, actors, 0.6f, 0.15f);
  CHECK(step.x == 0.f);
  CHECK(step.y == 0.f);
  // An actor walked into us: out the short way, a step at a time.
  step = scene::KeepOut({0.2f, 0.f, 0.f}, actors, 0.6f, 0.15f);
  CHECK(step.x == doctest::Approx(0.15f));
  CHECK(step.y == doctest::Approx(0.f));
  step = scene::KeepOut({0.55f, 0.f, 0.f}, actors, 0.6f, 0.15f);
  CHECK(step.x == doctest::Approx(0.05f));
  // Right on it: any way out, never nowhere.
  step = scene::KeepOut({0.f, 0.f, 0.f}, actors, 0.6f, 0.15f);
  CHECK(std::hypot(step.x, step.y) == doctest::Approx(0.15f));
  // The floor above is not in the way.
  step = scene::KeepOut({0.f, 0.f, 3.f}, actors, 0.6f, 0.15f);
  CHECK(std::hypot(step.x, step.y) == 0.f);
}

TEST_CASE("the story record keeps the scene for a joiner and hashes it") {
  story::Record host, guest;
  const proto::SceneState state{.scene = kScene, .play = 2, .startUs = kT0, .tier = 4};
  const proto::SceneCast cast{.play = 2, .actors = {{7, proto::kActorPosed}}};
  const proto::SceneLine line{
      .play = 2, .line = 31, .speaker = 7, .startUs = kT0 + kSecond, .duration = 5.f};
  const auto before = host.Digest();
  for (auto *record : {&host, &guest}) {
    CHECK(record->Note(state));
    CHECK_FALSE(record->Note(state)); // a repeat changes nothing
    CHECK(record->Note(cast));
    CHECK_FALSE(record->Note(cast));
    CHECK(record->Note(line));
    CHECK_FALSE(record->Note(line));
  }
  CHECK(host.Digest() != before);
  CHECK(host.Digest() == guest.Digest());

  // A joiner: the state, then the cast, then the line being spoken.
  const auto joiner = host.ForJoiner();
  REQUIRE(joiner.size() == 3);
  CHECK(std::get<proto::SceneState>(joiner[0]) == state);
  CHECK(std::get<proto::SceneCast>(joiner[1]) == cast);
  CHECK(std::get<proto::SceneLine>(joiner[2]) == line);
  // With the host's clock: the line while it is spoken, not once it is over
  // (5 s from kT0 + 1 s); a bark of unknown length for kUnknownLineSeconds.
  CHECK(host.ForJoiner(kT0 + 2 * kSecond).size() == 3);
  CHECK(host.ForJoiner(kT0 + 7 * kSecond).size() == 2);
  {
    story::Record barks;
    const proto::SceneLine bark{.line = 50, .speaker = 3, .startUs = kT0};
    CHECK(barks.Note(bark));
    CHECK(barks.ForJoiner(kT0 + 10 * kSecond).size() == 1);
    CHECK(barks.ForJoiner(kT0 + 31 * kSecond).empty());
  }

  // A cast or a line of another play is not kept.
  CHECK_FALSE(host.Note(proto::SceneCast{.play = 1, .actors = {{9, 0}}}));
  CHECK_FALSE(host.Note(proto::SceneLine{.play = 1, .line = 40}));
  // A cut line goes; a staging that moves does not change the digest.
  auto cut = line;
  cut.flags = proto::kVoiceStop;
  CHECK(host.Note(cut));
  CHECK_FALSE(host.Note(cut));
  auto moved = state;
  moved.anchor = {1.f, 2.f, 3.f};
  moved.flags = proto::kSceneStaged;
  const auto staged = host.Digest();
  CHECK(host.Note(moved));
  CHECK(host.Digest() == staged);

  // The guest never heard the end: the digests differ until it does.
  CHECK(host.Note(proto::SceneState{.play = 2}));
  CHECK(host.Digest() != guest.Digest());
  CHECK(host.Digest() == before);
  CHECK(host.ForJoiner().empty());
  CHECK(guest.Note(proto::SceneState{.play = 2}));
  CHECK(host.Digest() == guest.Digest());
  // An end is always passed on (the game lets its proxies go again).
  CHECK(guest.Note(proto::SceneState{.play = 2}));
}

TEST_CASE("a scene through the endpoints: a guest watches, another arrives mid-scene") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 2; }));

  // The host's game: a scene begins, an actor speaks.
  scene::Stage stage;
  for (const auto &message : stage.Update(Talk(), host->HostNowUs()))
    host->SendStory(message);
  host->SendStory(*stage.Line(501, 7, proto::kNoPlayer, 30.f, 0, host->HostNowUs()));
  // A guest cannot speak for the scene.
  a->SendStory(proto::SceneState{.scene = 99, .play = 9});
  a->SendStory(proto::SceneLine{.line = 77});

  Watcher atA;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    else
      for (const auto &event : events)
        hostHeard += std::holds_alternative<events::Story>(event);
    return Count(atA.cues, Kind::Voice) == 1;
  }));
  CHECK(hostHeard == 0);
  CHECK(Count(atA.cues, Kind::Begin) == 1);
  CHECK(Count(atA.cues, Kind::Actor) == 2);
  CHECK(First(atA.cues, Kind::Voice)->seconds == 0.f);
  CHECK(atA.replay.State().scene == kScene);

  // Poses: for the actors the guest knows, never for others, never from a guest.
  proto::ActorPose pose{.npc = 7};
  pose.hips = {0, 0, 8192};
  host->SendActorPose(pose);
  pose.npc = 55; // not shared
  host->SendActorPose(pose);
  pose.npc = 4;
  a->SendActorPose(pose); // a guest's word: nothing
  std::vector<proto::ActorPose> poses;
  Pump(
      {host.get(), a.get()},
      [&](std::size_t i, const auto &events) {
        for (const auto &event : events)
          if (const auto *heard = std::get_if<events::HostActorPose>(&event)) {
            CHECK(i == 1);
            poses.push_back(heard->pose);
          }
        return false;
      },
      300ms);
  REQUIRE(poses.size() == 1);
  CHECK(poses[0].npc == 7);
  CHECK(poses[0].timeUs != 0);
  // It is a pose a track takes.
  pose::PoseTrack track;
  track.Push(pose::FromActor(poses[0]));
  CHECK(track.Received() == 1);

  // Two seconds in, b joins: the scene at its current time, the line from
  // where it is now.
  Pump({host.get(), a.get()}, [](std::size_t, const auto &) { return false; }, 2000ms);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  Watcher atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      atB.Take(*b, events);
    return Count(atB.cues, Kind::Voice) == 1;
  }));
  REQUIRE(Count(atB.cues, Kind::Begin) == 1);
  CHECK(First(atB.cues, Kind::Begin)->seconds > 1.5f);
  CHECK(First(atB.cues, Kind::Begin)->seconds < 4.f);
  CHECK(Count(atB.cues, Kind::Actor) == 2);
  CHECK(First(atB.cues, Kind::Voice)->seconds > 1.5f);
  CHECK(First(atB.cues, Kind::Voice)->seconds < 4.f);
  CHECK(First(atB.cues, Kind::Voice)->line.speaker == 7);

  atA.cues.clear();
  atB.cues.clear();

  // The scene ends: both let go, and all three records agree.
  for (const auto &message : stage.Update({}, host->HostNowUs()))
    host->SendStory(message);
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    if (i == 2)
      atB.Take(*b, events);
    return Count(atA.cues, Kind::End) == 1 && Count(atB.cues, Kind::End) == 1;
  }));
  for (const auto *watcher : {&atA, &atB}) {
    CHECK(Count(watcher->cues, Kind::VoiceStop) == 1);
    CHECK(Count(watcher->cues, Kind::ActorGone) == 2);
    CHECK((First(watcher->cues, Kind::End)->state.flags & proto::kSceneInterrupted) != 0);
    CHECK_FALSE(watcher->replay.On());
  }
}

TEST_CASE("a line names only a speaker the guests were told of") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  // The scene's cast (Talk: npcs 7 and 4) is shared; 55 never is.
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 2; }));

  host->SendStory(proto::SceneLine{.line = 1, .speaker = 55}); // a bark of an NPC not shared
  host->SendStory(proto::SceneLine{.line = 2, .speaker = 7});
  scene::Stage stage;
  for (const auto &message : stage.Update(Talk(), host->HostNowUs()))
    host->SendStory(message);
  host->SendStory(*stage.Line(4, 55, proto::kNoPlayer, 3.f, 0, host->HostNowUs()));
  std::vector<proto::SceneLine> heard;
  Pump(
      {host.get(), a.get()},
      [&](std::size_t i, const auto &events) {
        for (const auto &event : events)
          if (const auto *story = std::get_if<events::Story>(&event); story && i == 1)
            if (const auto *line = std::get_if<proto::SceneLine>(&story->message))
              heard.push_back(*line);
        return false;
      },
      300ms);
  REQUIRE(heard.size() == 2);
  CHECK(heard[0].line == 2);
  CHECK(heard[0].speaker == 7);
  CHECK(heard[1].line == 4);
  CHECK(heard[1].speaker == 0);
}

TEST_CASE("a cast names only the actors each guest is shown: none apart, all once linked") {
  // soak-host, 2026-11-22: a joiner's cast named npc 186, which it was never
  // told of (the referee: ids.unknown-npc). Each guest's cast, line and
  // props name only the NPCs it shows; its digest agrees.
  constexpr Timing kDigests{
      .timeout = 1000ms, .takeover = 400ms, .digest = 100ms, .resyncCooldown = 200ms};
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kDigests);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kDigests);
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kDigests);
  REQUIRE((a && b));
  const std::vector<Endpoint *> all{host.get(), a.get(), b.get()};
  REQUIRE(Pump(all, [&](std::size_t, const auto &) {
    return a->IsJoined() && b->IsJoined() && host->Players().size() == 3;
  }));
  // a stands by the host; b is 1 km away: linked with nobody.
  host->SendLocalState({.position = {10.f, 10.f, 5.f}});
  a->SendLocalState({.position = {12.f, 10.f, 5.f}});
  b->SendLocalState({.position = {1000.f, 10.f, 5.f}});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) {
    return host->LinkedWith(a->You()) && !host->LinkedWith(b->You());
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  REQUIRE(Pump(all, [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 2; }));

  // The scene: 7 and 4, and 55, which the host's game never shared.
  auto sample = Talk();
  sample.actors.push_back({.npc = 55, .position = {11.f, 11.f, 5.f}});
  scene::Stage stage;
  for (const auto &message : stage.Update(sample, host->HostNowUs()))
    host->SendStory(message);
  host->SendStory(*stage.Line(501, 7, proto::kNoPlayer, 30.f, 0, host->HostNowUs()));
  host->SendStory(proto::SceneProp{.play = 1, .prop = 1, .record = 9, .holder = 7});
  Watcher atA, atB;
  std::vector<proto::SceneLine> linesAtB;
  std::size_t propsAtB = 0;
  const auto watch = [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    if (i == 2) {
      atB.Take(*b, events);
      for (const auto &event : events)
        if (const auto *story = std::get_if<events::Story>(&event)) {
          if (const auto *line = std::get_if<proto::SceneLine>(&story->message))
            linesAtB.push_back(*line);
          propsAtB += std::holds_alternative<proto::SceneProp>(story->message);
        }
    }
    return false;
  };
  Pump(all, watch, 500ms);
  CHECK(Count(atA.cues, Kind::Actor) == 2);
  CHECK(std::ranges::none_of(
      atA.cues, [](const auto &cue) { return cue.kind == Kind::Actor && cue.actor.npc == 55; }));
  CHECK(Count(atA.cues, Kind::Prop) == 1);
  REQUIRE(Count(atB.cues, Kind::Begin) == 1);
  CHECK(Count(atB.cues, Kind::Actor) == 0);
  REQUIRE(linesAtB.size() == 1);
  CHECK(linesAtB[0].speaker == 0);
  CHECK(propsAtB == 0);

  // b comes over: linked, it is told of the NPCs, then of them in the cast.
  b->SendLocalState({.position = {12.f, 12.f, 5.f}});
  REQUIRE(Pump(all, [&](std::size_t i, const auto &events) {
    watch(i, events);
    return Count(atB.cues, Kind::Actor) == 2;
  }));
  CHECK(b->SharedNpcs().size() == 2);
  // Every record agrees with the host's for it: nothing asked again.
  Pump(all, watch, 600ms);
  CHECK(a->Checks().Requests() == 0);
  CHECK(Count(atB.cues, Kind::Actor) == 2);
}

TEST_CASE("the host vanishes mid-scene: the scene stops and every proxy is released") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  scene::Stage stage;
  for (const auto &message : stage.Update(Talk(), host->HostNowUs()))
    host->SendStory(message);
  host->SendStory(*stage.Line(501, 4, proto::kNoPlayer, 60.f, 0, host->HostNowUs()));
  Watcher atA;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    return Count(atA.cues, Kind::Voice) == 1;
  }));
  atA.cues.clear();

  host.reset(); // no goodbye
  REQUIRE(Pump({a.get()}, [&](std::size_t, const auto &events) {
    atA.Take(*a, events);
    return Count(atA.cues, Kind::End) == 1;
  }));
  CHECK(Count(atA.cues, Kind::VoiceStop) == 1);
  CHECK(Count(atA.cues, Kind::ActorGone) == 2);
  CHECK_FALSE(atA.replay.On());
  CHECK(atA.replay.Speaking() == 0);
}

TEST_CASE("actor poses of the host's old world are void, as its NPC states are") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().contains(7); }));
  // The NPC goes; a pose for it sent after is for nobody.
  host->SendNpcGone({.npc = 7});
  host->SendActorPose({.npc = 7});
  int heard = 0;
  Pump(
      {host.get(), a.get()},
      [&](std::size_t, const auto &events) {
        for (const auto &event : events)
          heard += std::holds_alternative<events::HostActorPose>(event);
        return false;
      },
      300ms);
  CHECK(heard == 0);
  CHECK_FALSE(a->SharedNpcs().contains(7));
}

TEST_CASE("a guest that missed a scene's end is told by the resync that none plays") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE((host && a));
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) { return a->IsJoined(); }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  scene::Stage stage;
  for (const auto &message : stage.Update(Talk(), host->HostNowUs()))
    host->SendStory(message);
  Watcher atA;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    return atA.replay.Cast().size() == 2;
  }));
  atA.cues.clear();

  // The end is lost on the way (a bug, a full queue): the host's record has
  // no scene, the guest's still does. What the digests then ask for, the
  // story again, says that no scene plays.
  host->SetFaults({.drop = 1.f});
  for (const auto &message : stage.Update({}, host->HostNowUs()))
    host->SendStory(message);
  Pump({host.get(), a.get()}, [](std::size_t, const auto &) { return false; }, 100ms);
  host->SetFaults({});
  CHECK(atA.replay.On());
  REQUIRE(Pump(
      {host.get(), a.get()},
      [&](std::size_t i, const auto &events) {
        if (i == 1)
          atA.Take(*a, events);
        return !atA.replay.On();
      },
      15s));
  CHECK(Count(atA.cues, Kind::ActorGone) == 2);
  CHECK(Count(atA.cues, Kind::End) == 1);
}

// ---- props (docs/architecture/scene-replay.md, "Props") ----

TEST_CASE("the host's stage says what its actors hold: taken, handed over, put away") {
  scene::Stage stage;
  auto sample = Talk();
  sample.props = {{.key = 900, .record = 0x61, .holder = 7}};
  auto out = stage.Update(sample, kT0);
  const auto *held = Find<proto::SceneProp>(out);
  REQUIRE(held);
  CHECK(*held == proto::SceneProp{.play = 1, .prop = 1, .record = 0x61, .holder = 7});
  // The same again: nothing to say.
  CHECK(Find<proto::SceneProp>(stage.Update(sample, kT0 + kSecond)) == nullptr);

  // Handed to the host's V, in its left hand: the same prop, another holder.
  sample.props = {{.key = 900, .record = 0x61, .holderPlayer = 1, .leftHand = true}};
  out = stage.Update(sample, kT0 + 2 * kSecond);
  held = Find<proto::SceneProp>(out);
  REQUIRE(held);
  CHECK(
      *held ==
      proto::SceneProp{
          .play = 1, .prop = 1, .record = 0x61, .holderPlayer = 1, .flags = proto::kPropLeftHand});

  // Another thing appears; the first is put away.
  sample.props = {{.key = 901, .record = 0x62, .holder = 4}};
  out = stage.Update(sample, kT0 + 3 * kSecond);
  std::vector<proto::SceneProp> said;
  for (const auto &message : out)
    if (const auto *prop = std::get_if<proto::SceneProp>(&message))
      said.push_back(*prop);
  REQUIRE(said.size() == 2);
  CHECK(said[0].prop == 1);
  CHECK((said[0].flags & proto::kPropGone) != 0);
  CHECK(said[1] == proto::SceneProp{.play = 1, .prop = 2, .record = 0x62, .holder = 4});

  // The scene ends: its props go with it, unsaid; the next play counts anew.
  out = stage.Update({}, kT0 + 4 * kSecond);
  CHECK(Find<proto::SceneProp>(out) == nullptr);
  sample.props = {{.key = 901, .record = 0x62, .holder = 4}};
  out = stage.Update(sample, kT0 + 5 * kSecond);
  REQUIRE(Find<proto::SceneProp>(out));
  CHECK(Find<proto::SceneProp>(out)->play == 2);
  CHECK(Find<proto::SceneProp>(out)->prop == 1);

  // A private scene announces nothing, its props included.
  scene::Stage own;
  sample.isPrivate = true;
  CHECK(own.Update(sample, kT0).empty());
}

TEST_CASE("a guest's replay puts props in hands and takes them back with the scene") {
  scene::Replay replay;
  replay.Note(proto::SceneState{.scene = kScene, .play = 3, .startUs = kT0, .tier = 4}, kT0);
  replay.Note(proto::SceneCast{.play = 3, .actors = {{7, 0}}}, kT0);
  const proto::SceneProp glass{.play = 3, .prop = 1, .record = 0x61, .holder = 7};
  auto cues = replay.Note(glass, kT0);
  REQUIRE(Count(cues, Kind::Prop) == 1);
  CHECK(First(cues, Kind::Prop)->prop == glass);
  CHECK(replay.Holds(7, proto::kNoPlayer));
  CHECK_FALSE(replay.Holds(4, proto::kNoPlayer));
  // A repeat (a resync) is not a second glass.
  CHECK(replay.Note(glass, kT0).empty());
  // Another play's prop is nobody's.
  CHECK(replay.Note(proto::SceneProp{.play = 2, .prop = 5, .record = 1, .holder = 7}, kT0).empty());

  // Handed to player 1.
  auto handed = glass;
  handed.holder = 0;
  handed.holderPlayer = 1;
  cues = replay.Note(handed, kT0 + kSecond);
  REQUIRE(Count(cues, Kind::Prop) == 1);
  CHECK(First(cues, Kind::Prop)->prop.holderPlayer == 1);
  CHECK(replay.Holds(0, 1));
  CHECK_FALSE(replay.Holds(7, proto::kNoPlayer));

  // Gone: once, with what the guest held of it.
  auto gone = handed;
  gone.flags = proto::kPropGone;
  cues = replay.Note(gone, kT0 + 2 * kSecond);
  REQUIRE(Count(cues, Kind::PropGone) == 1);
  CHECK(First(cues, Kind::PropGone)->prop.holderPlayer == 1);
  CHECK(replay.Note(gone, kT0 + 2 * kSecond).empty());
  CHECK(replay.Props() == 0);

  // The scene's end takes what is still held, before the actors go.
  replay.Note(glass, kT0 + 3 * kSecond);
  cues = replay.Note(proto::SceneState{.play = 3}, kT0 + 4 * kSecond);
  REQUIRE(Count(cues, Kind::PropGone) == 1);
  const auto propGone = First(cues, Kind::PropGone) - cues.data();
  const auto actorGone = First(cues, Kind::ActorGone) - cues.data();
  CHECK(propGone < actorGone);
  CHECK(replay.Props() == 0);
  // So does a host that vanishes.
  replay.Note(proto::SceneState{.scene = kScene, .play = 4, .startUs = kT0, .tier = 4}, kT0);
  replay.Note(proto::SceneProp{.play = 4, .prop = 1, .record = 0x61, .holder = 7}, kT0);
  CHECK(Count(replay.Reset(), Kind::PropGone) == 1);
}

TEST_CASE("the story record keeps a scene's props for a joiner and hashes them") {
  story::Record host, guest;
  const proto::SceneState state{.scene = kScene, .play = 2, .startUs = kT0, .tier = 4};
  const proto::SceneProp glass{.play = 2, .prop = 1, .record = 0x61, .holder = 7};
  for (auto *record : {&host, &guest}) {
    CHECK(record->Note(state));
    CHECK(record->Note(glass));
    CHECK_FALSE(record->Note(glass));
  }
  CHECK(host.Digest() == guest.Digest());
  const auto joiner = host.ForJoiner();
  REQUIRE(joiner.size() == 2);
  CHECK(std::get<proto::SceneProp>(joiner[1]) == glass);
  // A hand-over the guest missed: the digests differ.
  auto handed = glass;
  handed.holder = 0;
  handed.holderPlayer = 1;
  CHECK(host.Note(handed));
  CHECK(host.Digest() != guest.Digest());
  CHECK(guest.Note(handed));
  CHECK(host.Digest() == guest.Digest());
  // Gone, once; of another play: not kept.
  auto gone = handed;
  gone.flags = proto::kPropGone;
  CHECK(host.Note(gone));
  CHECK_FALSE(host.Note(gone));
  CHECK_FALSE(host.Note(proto::SceneProp{.play = 9, .prop = 1, .record = 1, .holder = 7}));
  // The play's end takes its props.
  CHECK(guest.Note(proto::SceneState{.play = 2}));
  CHECK(guest.ForJoiner().empty());
}

TEST_CASE("a prop nobody holds: set down, moved, taken, gone with the scene") {
  scene::Stage stage;
  auto sample = Talk();
  sample.placed = {{.key = 950, .entity = 0xE1, .appearance = 0xA1, .position = {1.f, 2.f, 0.8f}}};
  auto out = stage.Update(sample, kT0);
  const auto *set = Find<proto::ScenePlace>(out);
  REQUIRE(set);
  CHECK(
      *set ==
      proto::ScenePlace{
          .play = 1, .prop = 1, .entity = 0xE1, .appearance = 0xA1, .position = {1.f, 2.f, 0.8f}});
  // Still, or moved a little: nothing to say.
  sample.placed[0].position.x += 0.01f;
  CHECK(Find<proto::ScenePlace>(stage.Update(sample, kT0 + kSecond)) == nullptr);
  // Moved, but just said: not yet; then said.
  sample.placed[0].position.x = 1.5f;
  CHECK(Find<proto::ScenePlace>(stage.Update(sample, kT0 + kSecond + 100'000)) != nullptr);
  sample.placed[0].position.x = 2.f;
  CHECK(Find<proto::ScenePlace>(stage.Update(sample, kT0 + kSecond + 200'000)) == nullptr);
  out = stage.Update(sample, kT0 + 2 * kSecond);
  REQUIRE(Find<proto::ScenePlace>(out));
  CHECK(Find<proto::ScenePlace>(out)->prop == 1);
  CHECK(Find<proto::ScenePlace>(out)->position.x == 2.f);

  // Someone takes it: it is held (a SceneProp, a number of its own), the
  // placed one goes.
  sample.placed.clear();
  sample.props = {{.key = 950, .record = 0x61, .holder = 7}};
  out = stage.Update(sample, kT0 + 3 * kSecond);
  REQUIRE(Find<proto::ScenePlace>(out));
  CHECK((Find<proto::ScenePlace>(out)->flags & proto::kPropGone) != 0);
  REQUIRE(Find<proto::SceneProp>(out));
  CHECK(Find<proto::SceneProp>(out)->prop == 2);

  // The guest: spawned, moved, gone; the scene's end takes what is left.
  scene::Replay replay;
  replay.Note(proto::SceneState{.scene = kScene, .play = 3, .startUs = kT0, .tier = 4}, kT0);
  const proto::ScenePlace bottle{
      .play = 3, .prop = 1, .entity = 0xE1, .position = {1.f, 2.f, 0.8f}};
  auto cues = replay.Note(bottle, kT0);
  REQUIRE(Count(cues, Kind::Place) == 1);
  REQUIRE(replay.PlaceOf(1));
  CHECK(*replay.PlaceOf(1) == bottle);
  CHECK(replay.Note(bottle, kT0).empty()); // a repeat
  CHECK(replay.Note(proto::ScenePlace{.play = 2, .prop = 1, .entity = 0xE1}, kT0).empty());
  auto moved = bottle;
  moved.position.x = 3.f;
  CHECK(Count(replay.Note(moved, kT0 + kSecond), Kind::Place) == 1);
  CHECK(replay.PlaceOf(1)->position.x == 3.f);
  auto gone = moved;
  gone.flags = proto::kPropGone;
  CHECK(Count(replay.Note(gone, kT0 + 2 * kSecond), Kind::PlaceGone) == 1);
  CHECK(replay.Placed() == 0);
  CHECK(replay.PlaceOf(1) == nullptr);
  replay.Note(bottle, kT0 + 3 * kSecond);
  CHECK(Count(replay.Note(proto::SceneState{.play = 3}, kT0 + 4 * kSecond), Kind::PlaceGone) == 1);
  CHECK(replay.Placed() == 0);

  // The record: kept for a joiner, hashed by which, not where.
  story::Record host, guest;
  const proto::SceneState state{.scene = kScene, .play = 2, .startUs = kT0, .tier = 4};
  auto kept = bottle;
  kept.play = 2;
  for (auto *record : {&host, &guest}) {
    CHECK(record->Note(state));
    CHECK(record->Note(kept));
    CHECK_FALSE(record->Note(kept));
  }
  const auto joiner = host.ForJoiner();
  REQUIRE(joiner.size() == 2);
  CHECK(std::get<proto::ScenePlace>(joiner[1]) == kept);
  auto there = kept;
  there.position.y = 9.f;
  CHECK(host.Note(there));
  CHECK(host.Digest() == guest.Digest());
  auto taken = kept;
  taken.flags = proto::kPropGone;
  CHECK(host.Note(taken));
  CHECK(host.Digest() != guest.Digest());
  CHECK(guest.Note(proto::SceneState{.play = 2}));
  CHECK(guest.ForJoiner().empty());

  // Nothing of a private scene.
  scene::Stage own;
  sample.isPrivate = true;
  sample.props.clear();
  sample.placed = {{.key = 950, .entity = 0xE1}};
  CHECK(own.Update(sample, kT0).empty());
}

TEST_CASE("a prop through the endpoints: only the host's word, and a joiner gets it") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  scene::Stage stage;
  auto sample = Talk();
  sample.props = {{.key = 900, .record = 0x61, .holder = 7}};
  for (const auto &message : stage.Update(sample, host->HostNowUs()))
    host->SendStory(message);
  // A guest cannot put things in the scene's hands.
  a->SendStory(proto::SceneProp{.play = 1, .prop = 9, .record = 5, .holder = 4});
  Watcher atA;
  std::size_t hostHeard = 0;
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    else
      for (const auto &event : events)
        hostHeard += std::holds_alternative<events::Story>(event);
    return Count(atA.cues, Kind::Prop) == 1;
  }));
  CHECK(hostHeard == 0);
  CHECK(atA.replay.Holds(7, proto::kNoPlayer));

  // A second guest arrives: the prop comes with the scene and its cast.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  Watcher atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      atB.Take(*b, events);
    return Count(atB.cues, Kind::Prop) == 1;
  }));
  CHECK(Count(atB.cues, Kind::Actor) == 2);
  CHECK(atB.replay.Holds(7, proto::kNoPlayer));
}

// ---- a held prop's grip, the section, the picture (scene-replay.md,
// "Grip", "Sections", "Look") ----

namespace {
bool Near(const proto::Vec3 &a, const proto::Vec3 &b, float within = 1e-4f) {
  return std::abs(a.x - b.x) <= within && std::abs(a.y - b.y) <= within &&
         std::abs(a.z - b.z) <= within;
}
bool Near(const proto::Quat &a, const proto::Quat &b, float within = 1e-4f) {
  const float dot = a.i * b.i + a.j * b.j + a.k * b.k + a.r * b.r;
  return std::abs(std::abs(dot) - 1.f) <= within;
}
// A turn of `radians` about Z.
proto::Quat AboutZ(float radians) {
  return {0.f, 0.f, std::sin(radians / 2.f), std::cos(radians / 2.f)};
}
} // namespace

TEST_CASE("a grip: the item against its hand's slot, and the local transform that puts it there") {
  // A slot at (1, 2, 3), turned a quarter about Z; the item 10 cm along the
  // slot's own X, turned a quarter more.
  const scene::Placement slot{{1.f, 2.f, 3.f}, AboutZ(std::numbers::pi_v<float> / 2.f)};
  const scene::Placement item{{1.f, 2.1f, 3.f}, AboutZ(std::numbers::pi_v<float>)};
  const auto grip = scene::GripOf(slot, item);
  REQUIRE(grip);
  CHECK(Near(grip->position, {0.1f, 0.f, 0.f}));
  CHECK(Near(grip->orientation, AboutZ(std::numbers::pi_v<float> / 2.f)));
  // Farther than a hand holds, or a slot with no orientation: no grip.
  CHECK_FALSE(scene::GripOf(slot, {{1.f, 2.f, 3.7f}, {}}));
  CHECK_FALSE(scene::GripOf({{1.f, 2.f, 3.f}, {0.f, 0.f, 0.f, 0.f}}, item));

  // The guest's copy: its root component sits at `local` under a binding the
  // guest cannot read, the item at `now` against the slot. The new local
  // transform puts it where the host's sits, whatever the binding.
  const scene::Placement binding{{0.02f, -0.01f, 0.03f}, AboutZ(0.3f)};
  const scene::Placement local{{0.f, 0.05f, 0.f}, AboutZ(-0.2f)};
  const auto compose = [](const scene::Placement &a, const scene::Placement &b) {
    const auto q = a.orientation;
    const auto r = pose::Multiply(
        pose::Multiply(q, {b.position.x, b.position.y, b.position.z, 0.f}), pose::Conjugate(q));
    return scene::Placement{{a.position.x + r.i, a.position.y + r.j, a.position.z + r.k},
                            pose::Normalized(pose::Multiply(a.orientation, b.orientation))};
  };
  const auto now = compose(binding, local);
  const auto set = scene::GripLocal(local, now, *grip);
  const auto after = compose(binding, set);
  CHECK(Near(after.position, grip->position));
  CHECK(Near(after.orientation, grip->orientation));
}

TEST_CASE("a grip checked after it was set: set again only when undone, read again when it lags") {
  using scene::GripCheck;
  using scene::GripStep;
  // Sits: within 2 cm of the host's.
  CHECK(GripCheck(0.f, true, true, 3, 4) == GripStep::Sits);
  CHECK(GripCheck(scene::kGripSitsMetres, true, true, 0, 0) == GripStep::Sits);
  // Undone: the item read exactly as off as before the set, its local
  // transform no longer ours (soak-guest, 2026-12-21: 0.133029 m before and
  // after), or another item of the same record in the hand: set again, then
  // the item's own grip stays.
  CHECK(GripCheck(0.133029f, true, false, 2, 4) == GripStep::SetAgain);
  CHECK(GripCheck(0.133029f, false, true, 1, 4) == GripStep::SetAgain);
  CHECK(GripCheck(0.133029f, true, false, 0, 4) == GripStep::Fails);
  // Ours still in place, the item read elsewhere (a moving holder's hand a
  // frame ahead of the item: 0.0898 m before, 0.1568 after): read again,
  // never set on top of a stale reading.
  CHECK(GripCheck(0.1568f, true, true, 3, 3) == GripStep::Again);
  CHECK(GripCheck(0.1568f, true, true, 3, 0) == GripStep::Fails);
  // Not at the hand at all.
  CHECK(GripCheck(-1.f, true, true, 3, 1) == GripStep::Again);
  CHECK(GripCheck(-1.f, false, true, 1, 1) == GripStep::SetAgain);

  // Kept: what was set reads back, to a millimetre and a tenth of a degree.
  const scene::Placement set{{0.04f, 0.02f, -0.01f}, AboutZ(0.3f)};
  CHECK(scene::GripKept(set, set));
  CHECK(scene::GripKept(set, {{0.0405f, 0.02f, -0.01f}, AboutZ(0.301f)}));
  CHECK_FALSE(scene::GripKept(set, {{0.f, 0.f, 0.f}, {0.f, 0.f, 0.f, 1.f}})); // put back
  CHECK_FALSE(scene::GripKept(set, {{0.04f, 0.02f, -0.01f}, AboutZ(0.31f)}));
  CHECK_FALSE(scene::GripKept(set, {{0.043f, 0.02f, -0.01f}, AboutZ(0.3f)}));
}

TEST_CASE("the host's stage says a held prop's grip after it, again when it moved in the hand") {
  scene::Stage stage;
  auto sample = Talk();
  sample.props = {{.key = 900,
                   .record = 0x61,
                   .holder = 7,
                   .gripped = true,
                   .grip = {0.05f, 0.f, 0.02f},
                   .gripRotation = AboutZ(0.5f)}};
  auto out = stage.Update(sample, kT0);
  const auto prop = std::ranges::find_if(
      out, [](const auto &m) { return std::holds_alternative<proto::SceneProp>(m); });
  const auto grip = std::ranges::find_if(
      out, [](const auto &m) { return std::holds_alternative<proto::SceneGrip>(m); });
  REQUIRE(grip != out.end());
  CHECK(prop < grip);
  CHECK(std::get<proto::SceneGrip>(*grip).play == 1);
  CHECK(std::get<proto::SceneGrip>(*grip).prop == 1);
  CHECK(Near(std::get<proto::SceneGrip>(*grip).offset, {0.05f, 0.f, 0.02f}));
  // A hand that trembles says nothing; one that moved the glass says it.
  sample.props[0].grip.x += 0.005f;
  CHECK(Find<proto::SceneGrip>(stage.Update(sample, kT0 + kSecond)) == nullptr);
  sample.props[0].grip.x += 0.03f;
  REQUIRE(Find<proto::SceneGrip>(stage.Update(sample, kT0 + 2 * kSecond)));
  sample.props[0].gripRotation = AboutZ(0.7f);
  REQUIRE(Find<proto::SceneGrip>(stage.Update(sample, kT0 + 3 * kSecond)));
  // Farther than a hand holds: no grip said (the prop still is).
  scene::Stage far;
  sample.props[0].grip = {0.f, 0.f, 0.9f};
  out = far.Update(sample, kT0);
  CHECK(Find<proto::SceneProp>(out));
  CHECK(Find<proto::SceneGrip>(out) == nullptr);
  // Not measured: none.
  scene::Stage unmeasured;
  sample.props[0].gripped = false;
  CHECK(Find<proto::SceneGrip>(unmeasured.Update(sample, kT0)) == nullptr);
}

TEST_CASE("the host's stage says the scene system's section with its time, and the picture") {
  scene::Stage stage;
  auto sample = Talk();
  auto out = stage.Update(sample, kT0);
  // No section heard, no fade: nothing of either.
  CHECK(Find<proto::SceneSection>(out) == nullptr);
  CHECK(Find<proto::SceneLook>(out) == nullptr);

  sample.section = 0x5ec7;
  sample.sectionUs = kT0 + kSecond / 2;
  out = stage.Update(sample, kT0 + kSecond);
  REQUIRE(Find<proto::SceneSection>(out));
  CHECK(*Find<proto::SceneSection>(out) ==
        proto::SceneSection{.play = 1, .section = 0x5ec7, .sinceUs = kT0 + kSecond / 2});
  CHECK(Find<proto::SceneSection>(stage.Update(sample, kT0 + 2 * kSecond)) == nullptr);
  // A time to come (another clock's): now.
  sample.section = 0x5ec8;
  sample.sectionUs = kT0 + 99 * kSecond;
  out = stage.Update(sample, kT0 + 3 * kSecond);
  REQUIRE(Find<proto::SceneSection>(out));
  CHECK(Find<proto::SceneSection>(out)->sinceUs == kT0 + 3 * kSecond);

  // A fade to black begins: said with its time, once.
  sample.fades = {{.in = false, .color = {0, 0, 0, 255}, .seconds = 1.5f}};
  out = stage.Update(sample, kT0 + 6 * kSecond);
  sample.fades.clear();
  REQUIRE(Find<proto::SceneLook>(out));
  CHECK(*Find<proto::SceneLook>(out) == proto::SceneLook{.play = 1,
                                                         .timeUs = kT0 + 6 * kSecond,
                                                         .fade = proto::kFadeOut,
                                                         .color = {0, 0, 0, 255},
                                                         .fadeSeconds = 1.5f});
  CHECK(Find<proto::SceneLook>(stage.Update(sample, kT0 + 7 * kSecond)) == nullptr);
  // Two in one sample: the latest is what shows.
  sample.fades = {{.in = false, .color = {0, 0, 0, 255}, .seconds = 1.f},
                  {.in = true, .color = {0, 0, 0, 255}, .seconds = 99.f}};
  out = stage.Update(sample, kT0 + 8 * kSecond);
  sample.fades.clear();
  REQUIRE(Find<proto::SceneLook>(out));
  CHECK(Find<proto::SceneLook>(out)->fade == proto::kFadeIn);
  CHECK(Find<proto::SceneLook>(out)->fadeSeconds == proto::kMaxFadeSeconds);
  // The play's end forgets it: the next play is not dark.
  stage.Update({}, kT0 + 9 * kSecond);
  CHECK(Find<proto::SceneLook>(stage.Update(sample, kT0 + 10 * kSecond)) == nullptr);

  // A private scene says none of it.
  scene::Stage own;
  sample.isPrivate = true;
  sample.fades = {{.in = false, .color = {0, 0, 0, 255}, .seconds = 1.f}};
  CHECK(own.Update(sample, kT0).empty());
}

TEST_CASE("a guest's replay: a grip on a held prop, the section and its clock, the picture") {
  scene::Replay replay;
  replay.Note(proto::SceneState{.scene = kScene, .play = 3, .startUs = kT0, .tier = 4}, kT0);
  const proto::SceneGrip grip{
      .play = 3, .prop = 1, .offset = {0.05f, 0.f, 0.f}, .rotation = AboutZ(0.4f)};
  // Of a prop nobody holds: nothing.
  CHECK(replay.Note(grip, kT0).empty());
  replay.Note(proto::SceneProp{.play = 3, .prop = 1, .record = 0x61, .holder = 7}, kT0);
  auto cues = replay.Note(grip, kT0);
  REQUIRE(Count(cues, Kind::Grip) == 1);
  CHECK(First(cues, Kind::Grip)->grip == grip);
  REQUIRE(replay.GripOf(1));
  CHECK(*replay.GripOf(1) == grip);
  CHECK(replay.Note(grip, kT0).empty()); // a repeat
  // The prop goes: its grip with it.
  replay.Note(proto::SceneProp{.play = 3, .prop = 1, .flags = proto::kPropGone}, kT0);
  CHECK(replay.GripOf(1) == nullptr);

  // The section: when it began on the host, how long ago here.
  const proto::SceneSection section{.play = 3, .section = 0x5ec7, .sinceUs = kT0 + kSecond};
  cues = replay.Note(section, kT0 + 3 * kSecond);
  REQUIRE(Count(cues, Kind::Section) == 1);
  CHECK(First(cues, Kind::Section)->seconds == doctest::Approx(2.f));
  CHECK(replay.Section() == section);
  CHECK(replay.SectionSeconds(kT0 + 4 * kSecond) == doctest::Approx(3.f));
  CHECK(replay.Note(section, kT0 + 4 * kSecond).empty());
  CHECK(replay.Note(proto::SceneSection{.play = 2, .section = 9, .sinceUs = kT0}, kT0).empty());

  // The picture: a fade-out over its time, held, let go.
  proto::SceneLook look{.play = 3,
                        .timeUs = kT0 + 10 * kSecond,
                        .fade = proto::kFadeOut,
                        .color = {10, 20, 30, 255},
                        .fadeSeconds = 2.f};
  cues = replay.Note(look, kT0 + 10 * kSecond);
  REQUIRE(Count(cues, Kind::Look) == 1);
  auto now = replay.Look(kT0 + 10 * kSecond);
  CHECK(now.fade == doctest::Approx(0.f));
  CHECK(now.color == std::array<std::uint8_t, 3>{10, 20, 30});
  CHECK(replay.Look(kT0 + 11 * kSecond).fade == doctest::Approx(0.5f));
  CHECK(replay.Look(kT0 + 15 * kSecond).fade == doctest::Approx(1.f));
  CHECK(replay.Look(kT0 + 23 * kSecond).fade == doctest::Approx(0.f)); // held too long
  // A fade back in, at once.
  look.fade = proto::kFadeIn;
  look.fadeSeconds = 0.f;
  look.timeUs = kT0 + 12 * kSecond;
  replay.Note(look, kT0 + 12 * kSecond);
  CHECK(replay.Look(kT0 + 12 * kSecond).fade == doctest::Approx(0.f));
  // The scene ends: nothing drawn, nothing kept.
  cues = replay.Note(proto::SceneState{.play = 3}, kT0 + 13 * kSecond);
  look.fade = proto::kFadeOut;
  CHECK(replay.Note(look, kT0 + 13 * kSecond).empty()); // of no play now
  CHECK(replay.Look(kT0 + 13 * kSecond).fade == 0.f);
  CHECK(replay.Section().section == 0);
}

TEST_CASE("the story record keeps a scene's grips, section and picture for a joiner") {
  story::Record record;
  const proto::SceneState state{.scene = kScene, .play = 2, .startUs = kT0, .tier = 4};
  const proto::SceneProp glass{.play = 2, .prop = 1, .record = 0x61, .holder = 7};
  const proto::SceneGrip grip{.play = 2, .prop = 1, .offset = {0.05f, 0.f, 0.f}};
  const proto::SceneSection section{.play = 2, .section = 0x5ec7, .sinceUs = kT0};
  const proto::SceneLook look{.play = 2, .timeUs = kT0, .fade = proto::kFadeOut};
  CHECK(record.Note(state));
  const auto digest = record.Digest();
  CHECK_FALSE(record.Note(grip)); // of a prop not held yet
  CHECK(record.Note(glass));
  CHECK(record.Note(grip));
  CHECK_FALSE(record.Note(grip));
  CHECK(record.Note(section));
  CHECK_FALSE(record.Note(section));
  CHECK(record.Note(look));
  CHECK_FALSE(record.Note(proto::SceneLook{.play = 9, .fade = proto::kFadeOut}));
  const auto joiner = record.ForJoiner();
  REQUIRE(joiner.size() == 5);
  CHECK(std::get<proto::SceneGrip>(joiner[2]) == grip);
  CHECK(std::get<proto::SceneSection>(joiner[3]) == section);
  CHECK(std::get<proto::SceneLook>(joiner[4]) == look);
  // The grips come back with the cast (a guest newly shown the holder).
  const auto cast = record.SceneCastNow();
  REQUIRE(cast.size() == 2);
  CHECK(std::holds_alternative<proto::SceneGrip>(cast[1]));
  // The picture and the section move too often to hash; a grip with its prop.
  auto other = record;
  CHECK(record.Note(proto::SceneProp{.play = 2, .prop = 1, .flags = proto::kPropGone}));
  CHECK(record.Digest() == digest);
  CHECK(record.ForJoiner().size() == 3); // the state, the section, the picture
  // Another play: all of it goes.
  CHECK(record.Note(proto::SceneState{.play = 2}));
  CHECK(record.ForJoiner().empty());
  CHECK(other.Note(proto::SceneState{.scene = kScene, .play = 3, .startUs = kT0}));
  CHECK(other.ForJoiner().size() == 1);
}

TEST_CASE("a grip, a section and the picture through the endpoints: the host's, a joiner's too") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  host->SendNpcSpawn({.npc = 4, .record = 2});
  scene::Stage stage;
  auto sample = Talk();
  sample.props = {{.key = 900,
                   .record = 0x61,
                   .holder = 7,
                   .gripped = true,
                   .grip = {0.05f, 0.f, 0.f},
                   .gripRotation = AboutZ(0.4f)}};
  sample.section = 0x5ec7;
  sample.fades = {{.in = false, .color = {0, 0, 0, 255}, .seconds = 1.f}};
  for (const auto &message : stage.Update(sample, host->HostNowUs()))
    host->SendStory(message);
  // A guest cannot speak for the scene's grips, sections or picture.
  a->SendStory(proto::SceneSection{.play = 1, .section = 9, .sinceUs = 1});
  a->SendStory(proto::SceneLook{.play = 1, .fade = proto::kFadeOut});
  a->SendStory(proto::SceneGrip{.play = 1, .prop = 1});
  Watcher atA;
  std::size_t hostHeard = 0;
  const auto all = [](const Watcher &w) {
    return Count(w.cues, Kind::Grip) == 1 && Count(w.cues, Kind::Section) == 1 &&
           Count(w.cues, Kind::Look) == 1;
  };
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t i, const auto &events) {
    if (i == 1)
      atA.Take(*a, events);
    else
      for (const auto &event : events)
        hostHeard += std::holds_alternative<events::Story>(event);
    return all(atA);
  }));
  CHECK(hostHeard == 0);
  CHECK(atA.replay.Section().section == 0x5ec7);
  CHECK(atA.replay.Look(a->HostNowUs() + 2 * kSecond).fade == doctest::Approx(1.f));

  // A second guest arrives: all of it comes with the scene.
  auto b = Endpoint::Join({"b"}, "127.0.0.1", port, error, kFast);
  REQUIRE(b);
  Watcher atB;
  REQUIRE(Pump({host.get(), a.get(), b.get()}, [&](std::size_t i, const auto &events) {
    if (i == 2)
      atB.Take(*b, events);
    return all(atB);
  }));
  REQUIRE(atB.replay.GripOf(1));
  CHECK(Near(atB.replay.GripOf(1)->offset, {0.05f, 0.f, 0.f}));
}

// ---- the watch camera (docs/architecture/scene-replay.md, "The watch camera") ----

TEST_CASE("the watch camera: a view survives the wire, a cut is told from a move") {
  const scene::CameraView a{{10.f, 20.f, 3.f}, {0.f, 0.f, 0.38268343f, 0.92387953f}, 48.f};
  const auto packed = scene::PackCamera(3, a, false);
  const auto back = scene::UnpackCamera(packed);
  CHECK(back.position == a.position);
  CHECK(back.fov == 48.f);
  CHECK(std::abs(back.orientation.k - a.orientation.k) < 0.002f);
  CHECK(std::abs(back.orientation.r - a.orientation.r) < 0.002f);
  CHECK(packed.play == 3);
  CHECK(packed.flags == 0);
  CHECK(scene::PackCamera(3, a, true).flags == proto::kCameraCut);
  // A dolly moves 30 cm in a frame; another shot is somewhere else at once.
  auto b = a;
  b.position.x += 0.3f;
  CHECK_FALSE(scene::IsCut(a, b, 0.033f));
  b.position.x += 5.f;
  CHECK(scene::IsCut(a, b, 0.033f));
  b = a;
  b.orientation = {0.f, 0.f, 0.70710678f, 0.70710678f}; // 45 degrees further
  CHECK(scene::IsCut(a, b, 0.033f));
  b = a;
  b.fov = 50.f; // a slow zoom
  CHECK_FALSE(scene::IsCut(a, b, 0.033f));
}

TEST_CASE("a guest's camera track: a camera that moves goes on evenly, whatever the line takes") {
  // 30 views a second of a camera at 3 m/s, `transitUs` on their way, drawn 60
  // times a second: the frames it stood still, over the last three seconds.
  const auto still = [](std::uint64_t transitUs, bool told) {
    constexpr std::uint64_t kStep = 33'333, kFrame = 16'667;
    scene::CameraTrack track;
    std::uint32_t seq = 0;
    std::uint64_t at = kT0;
    int out = 0;
    float last = -1.f;
    for (std::uint64_t now = kT0; now < kT0 + 5'000'000; now += kFrame) {
      for (; at + transitUs <= now; at += kStep) {
        const float x = 3.f * static_cast<float>(at - kT0) / 1e6f;
        auto camera = scene::PackCamera(1, {{x, 0.f, 2.f}, {}, 50.f}, false);
        camera.seq = ++seq;
        camera.timeUs = at;
        track.Push(camera, told ? at + transitUs : 0);
      }
      scene::CameraView view;
      if (now < kT0 + 2'000'000 || !track.At(now, view))
        continue;
      out += view.position.x == last ? 1 : 0;
      last = view.position.x;
    }
    return out;
  };
  for (const std::uint64_t transitUs : {2'000ull, 40'000ull, 90'000ull, 200'000ull}) {
    CAPTURE(transitUs);
    CHECK(still(transitUs, true) == 0);
  }
  // Without the line's part (as it was): half the frames of a 90 ms line.
  CHECK(still(90'000, false) > 60);
}

TEST_CASE("a guest's camera track: drawn in the past, blended, a cut jumps, a silence ends it") {
  scene::CameraTrack track;
  scene::CameraView out;
  CHECK_FALSE(track.At(kT0, out));
  constexpr std::uint64_t kStep = 66'000; // 15 views a second
  const auto push = [&](std::uint32_t seq, std::uint64_t at, float x, bool cut = false,
                        std::uint32_t play = 1) {
    auto camera = scene::PackCamera(play, {{x, 0.f, 2.f}, {}, 50.f}, cut);
    camera.seq = seq;
    camera.timeUs = at;
    return track.Push(camera);
  };
  // A camera moving a metre a second along x.
  for (std::uint32_t i = 0; i < 16; ++i)
    CHECK(push(i + 1, kT0 + i * kStep, static_cast<float>(i) * 0.066f));
  const auto delay = track.DelayUs();
  CHECK(delay >= 60'000);
  CHECK(delay <= 200'000);
  // Between two views: between their places.
  REQUIRE(track.At(kT0 + 10 * kStep + kStep / 2 + delay, out));
  CHECK(out.position.x == doctest::Approx(10.5f * 0.066f).epsilon(0.01));
  CHECK(out.fov == doctest::Approx(50.f));
  // An old view is dropped.
  CHECK_FALSE(push(3, kT0, 0.f));
  // A cut: the old shot until the new one's time, then the new one, unblended.
  CHECK(push(17, kT0 + 16 * kStep, 100.f, true));
  REQUIRE(track.At(kT0 + 15 * kStep + kStep / 2 + track.DelayUs(), out));
  CHECK(out.position.x < 2.f);
  REQUIRE(track.At(kT0 + 16 * kStep + 1'000 + track.DelayUs(), out));
  CHECK(out.position.x == doctest::Approx(100.f));
  // The views stop: the last one holds a moment, then the guest's own eyes.
  CHECK(track.At(kT0 + 17 * kStep + 500'000, out));
  CHECK_FALSE(
      track.At(kT0 + 16 * kStep + track.DelayUs() + scene::CameraTrack::kStaleUs + 1'000, out));
  // Another scene's views start over; an earlier one's are refused.
  CHECK(push(1, kT0 + 10 * kSecond, 5.f, true, 2));
  CHECK(track.Play() == 2);
  CHECK_FALSE(push(99, kT0 + 11 * kSecond, 5.f, false, 1));
}

TEST_CASE("eyes that ride sit where they sat in the host's car, in our copy") {
  // The host's: 1 m right, 2 m ahead of its car's origin, looking as it heads.
  const proto::Quat north{}, west{0.f, 0.f, std::sin(0.7853982f), std::cos(0.7853982f)};
  scene::CameraView view{{101.f, 52.f, 11.f}, north, 50.f};
  scene::RideIn(view, {100.f, 50.f, 10.f}, north);
  auto packed = scene::PackCamera(1, view, false);
  packed.seq = 1;
  packed.timeUs = kT0;
  scene::CameraTrack track;
  CHECK(track.Push(packed));
  scene::CameraView out;
  REQUIRE(track.AtMoment(kT0, out));
  REQUIRE(out.rides);
  // Our copy is elsewhere and turned a quarter to the left.
  scene::RideLens lens;
  lens.Put({0.f, 0.f, 0.f}, west, nullptr, out);
  CHECK(out.position.x == doctest::Approx(-2.f).epsilon(0.01));
  CHECK(out.position.y == doctest::Approx(1.f).epsilon(0.01));
  CHECK(out.position.z == doctest::Approx(1.f).epsilon(0.01));
}

TEST_CASE("how well eyes that ride sat is said now and then") {
  scene::RideFit fit;
  fit.Seen({}, {}, {5.f, 0.f, 0.f}); // nothing asked yet
  for (std::uint32_t i = 0; i < scene::RideFit::kFrames; ++i) {
    CHECK_FALSE(fit.Take());
    fit.Set({0.f, 1.f, 0.f});
    fit.Seen({10.f, 0.f, 0.f}, {}, {10.f, i == 7 ? 0.5f : 1.f, 0.f});
  }
  const auto said = fit.Take();
  REQUIRE(said);
  CHECK(said->most == doctest::Approx(0.5f));
  CHECK(said->mean < 0.01f);
  CHECK_FALSE(fit.Take());
}

TEST_CASE("eyes that ride do not trail a car that is drawn a frame later") {
  // 30 m/s at 60 frames a second; what we set is seen with the car one frame on.
  scene::RideLens lens;
  float was = 0.f, off = 0.f;
  for (int frame = 0; frame < 120; ++frame) {
    const float car = 0.5f * static_cast<float>(frame);
    scene::CameraView view;
    view.rides = true;
    view.position = {0.f, 1.f, 1.f};
    const proto::Vec3 shown{0.f, was, 1.f};
    lens.Put({0.f, car, 0.f}, {}, frame > 0 ? &shown : nullptr, view);
    off = was - car - 1.f;
    was = view.position.y;
  }
  CHECK(std::abs(off) < 0.02f);
  CHECK(lens.Lead() == doctest::Approx(1.f).epsilon(0.05));
  // It stops: set where it is, whatever it led by.
  scene::CameraView view;
  view.position = {0.f, 1.f, 1.f};
  lens.Put({0.f, 59.5f, 0.f}, {}, nullptr, view);
  CHECK(view.position.y == doctest::Approx(60.5f));
}

TEST_CASE("the scene's streams share one budget, whatever their number") {
  struct Offered {
    std::uint64_t name;
    float weight;
    std::size_t bytes;
    std::size_t wire{}, count{};
  };
  const auto run = [](scene::Pacer &pacer, std::vector<Offered> &streams, double seconds) {
    // Each stream has a frame 30 times a second.
    for (std::uint64_t t = kT0; t < kT0 + static_cast<std::uint64_t>(seconds * 1e6); t += 33'333)
      for (auto &stream : streams)
        if (pacer.Due(stream.name, stream.weight, t)) {
          pacer.Sent(stream.name, stream.bytes, t);
          stream.wire += stream.bytes + scene::kStreamOverhead;
          ++stream.count;
        }
    std::size_t total = 0;
    for (const auto &stream : streams)
      total += stream.wire;
    return total;
  };

  // Two bodies near, one far, a face, the camera.
  scene::Pacer pacer(2000);
  std::vector<Offered> streams{{scene::StreamOf(7, proto::kRigBody), 1.f, 110},
                               {scene::StreamOf(4, proto::kRigBody), 1.f, 110},
                               {scene::StreamOf(9, proto::kRigBody), 0.5f, 110},
                               {scene::StreamOf(7, proto::kRigFace), 2.f, 60},
                               {scene::kCameraStream, scene::kCameraWeight, 39}};
  const auto total = run(pacer, streams, 10.0);
  CHECK(total <= 2000 * 10 * 105 / 100);
  CHECK(total >= 2000 * 10 * 70 / 100);
  CHECK(pacer.Served() == 5);
  for (const auto &stream : streams)
    CHECK(stream.count >= 18);                // none slower than two a second
  CHECK(streams[4].count > streams[0].count); // the picture first
  CHECK(streams[3].count > streams[0].count); // a speaker's face before a body
  CHECK(streams[2].count < streams[0].count); // a far body after a near one

  // More bodies than the budget serves at two a second each: the ones that
  // matter most are served, the others are not sent at all (their actors
  // keep their own animation), and the total still holds.
  scene::Pacer crowded(1000);
  std::vector<Offered> crowd;
  for (std::uint32_t i = 0; i < 20; ++i)
    crowd.push_back(
        {scene::StreamOf(100 + i, proto::kRigBody), 2.f - 0.05f * static_cast<float>(i), 110});
  const auto crowdTotal = run(crowded, crowd, 20.0);
  CHECK(crowdTotal <= 1000 * 20 * 105 / 100);
  CHECK(crowded.Served() >= 2);
  CHECK(crowded.Served() <= 4);
  CHECK(crowd.front().count >= 36);
  CHECK(crowd.back().count == 0);
  for (std::size_t i = 1; i < crowd.size(); ++i)
    CHECK((crowd[i].count == 0 || crowd[i - 1].count > 0)); // by weight, no gap

  // A stream nobody offers any more has ended: the others get its share.
  scene::Pacer two(1000);
  CHECK(two.Due(1, 1.f, kT0));
  CHECK(two.Due(2, 1.f, kT0));
  const float shared = two.Share(1);
  CHECK(two.Due(1, 1.f, kT0 + scene::kStreamIdleUs + 300'000));
  CHECK(two.Streams() == 1);
  CHECK(two.Share(1) > shared * 1.5f);
}

TEST_CASE("the host's camera through the endpoints: paced, the host's only, a cut never lost") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  scene::CameraTrack track;
  int heard = 0, cuts = 0, hostHeard = 0;
  // 80 frames of the host's game; the 40th view is a cut.
  for (int frame = 0; frame < 80; ++frame) {
    const scene::CameraView view{{static_cast<float>(frame) * 0.05f, 0.f, 2.f}, {}, 55.f};
    host->SendSceneCamera(scene::PackCamera(1, view, frame == 40));
    a->SendSceneCamera(scene::PackCamera(1, view, false)); // a guest's word: nothing
    Pump(
        {host.get(), a.get()},
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *story = std::get_if<events::Story>(&event))
              if (const auto *camera = std::get_if<proto::SceneCamera>(&story->message)) {
                if (i == 0) {
                  ++hostHeard;
                } else {
                  ++heard;
                  cuts += (camera->flags & proto::kCameraCut) ? 1 : 0;
                  track.Push(*camera);
                }
              }
          return false;
        },
        8ms);
  }
  CHECK(hostHeard == 0);
  CHECK(heard >= 8);
  CHECK(heard <= 80);
  CHECK(cuts == 1);
  CHECK(track.Play() == 1);
  scene::CameraView out;
  CHECK(track.At(a->HostNowUs(), out));
  CHECK(out.fov == doctest::Approx(55.f));
}

// ---- the actors' bodies within the scene's budget ----

TEST_CASE("actor poses are paced and delta coded on the wire, whole for the guest's game") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  for (proto::NpcId npc = 1; npc <= 4; ++npc)
    host->SendNpcSpawn({.npc = npc, .record = npc});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().size() == 4; }));
  // A small budget (22 kbit/s, the default before 2026-11-23): the actors
  // share it, none gets every frame.
  host->SetSceneBudget(2750);
  // What the guest hears on the wire, and what its game is told.
  std::map<std::string, int> wire;
  a->SetWireTap([&](Endpoint::Wire way, proto::PlayerId, const proto::Message &message) {
    if (way == Endpoint::Wire::In)
      ++wire[proto::NameOf(message)];
  });
  std::map<proto::NpcId, int> heard;
  std::size_t offered = 0;
  // A second and a half of the host's game: every actor's body each frame.
  for (int frame = 0; frame < 90; ++frame) {
    for (proto::NpcId npc = 1; npc <= 4; ++npc) {
      proto::ActorPose pose{.npc = npc};
      pose.hips = {0, 0, static_cast<std::int16_t>(8000 + frame)};
      host->SendActorPose(pose);
      ++offered;
    }
    Pump(
        {host.get(), a.get()},
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *pose = std::get_if<events::HostActorPose>(&event)) {
              CHECK(i == 1);
              ++heard[pose->pose.npc];
              CHECK(pose->pose.timeUs != 0);
              CHECK(pose->pose.hips[2] >= 8000);
            }
          return false;
        },
        16ms);
  }
  // Every actor is served, none at every frame: the budget's share each.
  std::size_t total = 0;
  for (proto::NpcId npc = 1; npc <= 4; ++npc) {
    CHECK(heard[npc] >= 2);
    total += static_cast<std::size_t>(heard[npc]);
  }
  CHECK(total < offered / 2);
  // On the wire they are frames, never whole poses.
  CHECK(wire["ActorFrame"] >= 8);
  CHECK(wire["ActorPose"] == 0);
}

// ---- other rigs: a face, a body that is not the humanoid one ----

namespace {
// A 60-joint rig at rest, and a turn of `angle` about x.
std::vector<rig::Bone> RestingRig() {
  std::vector<rig::Bone> reference(60);
  for (std::size_t i = 0; i < reference.size(); ++i)
    reference[i].translation = {0.01f * static_cast<float>(i), 0.f, 0.02f};
  return reference;
}
proto::Quat AboutX(float angle) { return {std::sin(angle / 2.f), 0.f, 0.f, std::cos(angle / 2.f)}; }
const rig::Entry *EntryOf(const std::vector<rig::Entry> &entries, std::uint16_t bone) {
  for (const auto &entry : entries)
    if (entry.bone == bone)
      return &entry;
  return nullptr;
}
} // namespace

TEST_CASE("a rig's pose on the wire: what moved, in its smallest form, within the cap") {
  const auto reference = RestingRig();
  rig::Encoder encoder;
  encoder.Reset(reference);
  encoder.Skip(0);
  auto pose = reference;
  // Nothing moved: a few bones in turn, each "at rest" in two bytes.
  auto data = encoder.Encode(pose, 200);
  auto entries = rig::Read(data, 60);
  REQUIRE(entries);
  CHECK(entries->size() == rig::kRefreshed);
  CHECK(data.size() == 2 * rig::kRefreshed);
  for (const auto &entry : *entries)
    CHECK(entry.form == proto::kRigRest);

  // A jaw opens, a lip moves 3 mm, a bone goes far; the root is never said.
  pose[10].rotation = AboutX(0.3f);
  pose[20].translation.z += 0.003f;
  pose[30].translation = {2.f, 1.f, 0.5f};
  pose[0].translation.x = 5.f;
  data = encoder.Encode(pose, 200);
  entries = rig::Read(data, 60);
  REQUIRE(entries);
  const auto *jaw = EntryOf(*entries, 10), *lip = EntryOf(*entries, 20),
             *farOne = EntryOf(*entries, 30);
  REQUIRE((jaw && lip && farOne));
  CHECK(EntryOf(*entries, 0) == nullptr);
  CHECK(jaw->form == proto::kRigTurn);
  CHECK(lip->form == proto::kRigShift);
  CHECK(farOne->form == proto::kRigWhole);
  CHECK(pose::Angle(rig::Placed(*jaw, reference[10]).rotation, pose[10].rotation) < 0.006f);
  CHECK(std::abs(rig::Placed(*lip, reference[20]).translation.z - pose[20].translation.z) <
        0.0002f);
  CHECK(std::abs(rig::Placed(*farOne, reference[30]).translation.x - 2.f) < 0.0003f);
  CHECK(encoder.Moved() == 3);
  // Said once: the next frame only goes on with its turn.
  entries = rig::Read(encoder.Encode(pose, 200), 60);
  REQUIRE(entries);
  CHECK(entries->size() == rig::kRefreshed);

  // Many bones at once and a small cap: the largest moves first.
  for (std::size_t i = 31; i < 60; ++i)
    pose[i].translation.z += 0.001f * static_cast<float>(i - 30);
  data = encoder.Encode(pose, 40);
  CHECK(data.size() <= 40);
  entries = rig::Read(data, 60);
  REQUIRE(entries);
  CHECK(EntryOf(*entries, 59) != nullptr);
  CHECK(EntryOf(*entries, 31) == nullptr);

  // A frame that is not one: an entry cut short, a bone the rig has not.
  data.pop_back();
  CHECK_FALSE(rig::Read(data, 60).has_value());
  CHECK_FALSE(rig::Read(encoder.Encode(pose, 200), 20).has_value());
  // The rig's name: its bones' names, in order.
  CHECK(rig::RigHash(std::vector<std::uint64_t>{1, 2, 3}) !=
        rig::RigHash(std::vector<std::uint64_t>{1, 3, 2}));
}

TEST_CASE("a rig's pose on a proxy: it follows, lets go at rest, heals a lost frame") {
  const auto reference = RestingRig();
  rig::Encoder encoder;
  encoder.Reset(reference);
  rig::Track track;
  const auto hash = rig::RigHash(std::vector<std::uint64_t>{1, 2, 3});
  std::uint32_t seq = 0;
  std::uint64_t now = kT0;
  const auto send = [&](const std::vector<rig::Bone> &pose) {
    return track.Push(proto::RigPose{.npc = 7,
                                     .part = proto::kRigFace,
                                     .seq = ++seq,
                                     .timeUs = now,
                                     .rig = hash,
                                     .bones = 60,
                                     .data = encoder.Encode(pose, 200)});
  };
  // The proxy's rig animates on its own (bone 40 idles).
  auto own = reference;
  own[40].translation.x += 0.001f;
  auto shown = own;
  const auto draw = [&](int frames) {
    std::size_t written = 0;
    for (int frame = 0; frame < frames; ++frame) {
      now += 16'000;
      shown = own;
      written = track.Apply(now, hash, reference, shown);
    }
    return written;
  };

  auto host = reference;
  host[10].rotation = AboutX(0.3f);
  host[20].translation.z += 0.003f;
  CHECK(send(host));
  CHECK(draw(10) == 2);
  CHECK(pose::Angle(shown[10].rotation, host[10].rotation) < 0.008f);
  CHECK(std::abs(shown[20].translation.z - host[20].translation.z) < 0.0003f);
  CHECK(shown[40].translation.x == own[40].translation.x); // not the host's to say
  CHECK(track.Held() == 2);
  // A body on another rig takes nothing.
  shown = own;
  CHECK(track.Apply(now, hash + 1, reference, shown) == 0);
  std::vector<rig::Bone> small(10);
  const auto smallReference = small;
  CHECK(track.Apply(now, hash, smallReference, small) == 0);

  // Back at rest on the host: the proxy's own animation again, let go.
  CHECK(send(reference));
  draw(40);
  CHECK(track.Held() == 0);
  CHECK(shown[10].rotation == own[10].rotation);
  // An old frame is dropped.
  CHECK_FALSE(track.Push(
      proto::RigPose{.npc = 7, .part = proto::kRigFace, .seq = 1, .rig = hash, .bones = 60}));

  // A frame is lost: the bone it said comes again when its turn does.
  host = reference;
  host[12].translation.z += 0.004f;
  (void)encoder.Encode(host, 200); // never arrives
  bool healed = false;
  for (int frame = 0; frame < 30 && !healed; ++frame) {
    CHECK(send(host));
    draw(10);
    healed = std::abs(shown[12].translation.z - host[12].translation.z) < 0.0005f;
  }
  CHECK(healed);
}

TEST_CASE("a face's float tracks on a proxy: they follow, let go at rest, heal a lost frame") {
  const std::vector<float> reference(50, 0.f);
  rig::TrackEncoder encoder;
  encoder.Reset(reference);
  rig::TrackSet tracks;
  const auto hash = rig::RigHash(std::vector<std::uint64_t>{7, 8});
  std::uint32_t seq = 0;
  std::uint64_t now = kT0;
  const auto send = [&](const std::vector<float> &values, std::size_t cap = 200) {
    const proto::Message message = proto::RigTracks{.npc = 7,
                                                    .part = proto::kRigFace,
                                                    .seq = ++seq,
                                                    .timeUs = now,
                                                    .rig = hash,
                                                    .tracks = 50,
                                                    .data = encoder.Encode(values, cap)};
    const auto decoded = proto::Decode(proto::Encode(message)); // what goes is well formed
    REQUIRE(decoded.has_value());
    return tracks.Push(std::get<proto::RigTracks>(*decoded));
  };
  // The proxy's own: track 30 idles.
  auto own = reference;
  own[30] = 0.2f;
  auto shown = own;
  const auto draw = [&](int frames) {
    std::size_t written = 0;
    for (int frame = 0; frame < frames; ++frame) {
      now += 16'000;
      shown = own;
      written = tracks.Apply(now, hash, reference, shown);
    }
    return written;
  };

  auto host = reference;
  host[3] = 1.f;    // a blink
  host[12] = -0.4f; // a wrinkle
  CHECK(send(host));
  CHECK(draw(10) >= 2);
  CHECK(std::abs(shown[3] - 1.f) < 0.01f);
  CHECK(std::abs(shown[12] + 0.4f) < 0.01f);
  CHECK(shown[30] == own[30]); // not the host's to say
  // Other tracks take nothing.
  shown = own;
  CHECK(tracks.Apply(now, hash + 1, reference, shown) == 0);

  // Back at rest on the host: the proxy's own again, let go.
  CHECK(send(reference));
  draw(40);
  CHECK(tracks.Held() == 0);
  CHECK(shown[3] == own[3]);

  // The cap holds the largest moves first; the rest come in later frames.
  host = reference;
  for (std::size_t track = 0; track < 40; ++track)
    host[track] = 0.01f * static_cast<float>(track + 1);
  CHECK(send(host, 40)); // ten entries
  draw(1);
  CHECK(std::abs(shown[39] - host[39]) < 0.4f);
  bool all = false;
  for (int frame = 0; frame < 20 && !all; ++frame) {
    CHECK(send(host, 40));
    draw(10);
    all = true;
    for (std::size_t track = 0; track < 40; ++track)
      all = all && std::abs(shown[track] - host[track]) < 0.01f;
  }
  CHECK(all);
}

TEST_CASE("a face through the endpoints: the host's, of an NPC the guest knows") {
  const auto port = NextPort();
  std::string error;
  auto host = Endpoint::Host({"host"}, port, error, kFast);
  REQUIRE_MESSAGE(host, error);
  auto a = Endpoint::Join({"a"}, "127.0.0.1", port, error, kFast);
  REQUIRE(a);
  REQUIRE(Pump({host.get(), a.get()}, [&](std::size_t, const auto &) {
    return a->IsJoined() && host->Players().size() == 2;
  }));
  host->SendNpcSpawn({.npc = 7, .record = 1});
  REQUIRE(Pump({host.get(), a.get()},
               [&](std::size_t, const auto &) { return a->SharedNpcs().contains(7); }));
  const std::vector<rig::Bone> reference(40);
  auto pose = reference;
  const auto hash = rig::RigHash(std::vector<std::uint64_t>{4, 5, 6});
  rig::Track track;
  int heard = 0, hostHeard = 0;
  for (int frame = 0; frame < 60; ++frame) {
    pose[5].translation.z = 0.004f * std::sin(static_cast<float>(frame) * 0.3f);
    host->SendRigPose(7, proto::kRigFace, hash, reference, pose);
    host->SendRigPose(55, proto::kRigFace, hash, reference, pose); // not shared: nothing
    a->SendRigPose(7, proto::kRigFace, hash, reference, pose);     // a guest's word: nothing
    Pump(
        {host.get(), a.get()},
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *story = std::get_if<events::Story>(&event))
              if (const auto *said = std::get_if<proto::RigPose>(&story->message)) {
                if (i == 0) {
                  ++hostHeard;
                } else {
                  ++heard;
                  CHECK(said->npc == 7);
                  CHECK(said->part == proto::kRigFace);
                  track.Push(*said);
                }
              }
          return false;
        },
        8ms);
  }
  CHECK(hostHeard == 0);
  CHECK(heard >= 3);
  CHECK(heard < 60);
  CHECK(track.Rig() == hash);
  CHECK(track.Bones() == 40);

  // Its float tracks: the same path, the host's only.
  const std::vector<float> rest(30, 0.f);
  auto values = rest;
  rig::TrackSet tracks;
  int tracksHeard = 0, tracksHostHeard = 0;
  for (int frame = 0; frame < 60; ++frame) {
    values[4] = 0.5f + 0.5f * std::sin(static_cast<float>(frame) * 0.3f);
    host->SendRigTracks(7, proto::kRigFace, hash, rest, values);
    host->SendRigTracks(55, proto::kRigFace, hash, rest, values); // not shared: nothing
    a->SendRigTracks(7, proto::kRigFace, hash, rest, values);     // a guest's word: nothing
    Pump(
        {host.get(), a.get()},
        [&](std::size_t i, const auto &events) {
          for (const auto &event : events)
            if (const auto *story = std::get_if<events::Story>(&event))
              if (const auto *said = std::get_if<proto::RigTracks>(&story->message)) {
                if (i == 0) {
                  ++tracksHostHeard;
                } else {
                  ++tracksHeard;
                  CHECK(said->npc == 7);
                  tracks.Push(*said);
                }
              }
          return false;
        },
        8ms);
  }
  CHECK(tracksHostHeard == 0);
  CHECK(tracksHeard >= 3);
  CHECK(tracks.Rig() == hash);
}
