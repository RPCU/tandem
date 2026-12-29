// The simulated second game (docs/architecture/sim.md): its models alone,
// then simulated games against each other over loopback, refereed.

#include "tandem/puppet_rules.hpp"
#include "tandem/sim/game.hpp"
#include "tandem/sim/host_pace.hpp"
#include "tandem/sim/looks.hpp"

#include "ports.hpp"
#include "tandem/combat.hpp"
#include "tandem/regions.hpp"
#include "tandem/shaping.hpp"

#include <doctest/doctest.h>

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <format>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using namespace std::chrono_literals;
using namespace tandem;
using sim::operator+;

namespace {
constexpr std::uint64_t kSecond = 1'000'000;

// A V walking 6 m north at 1.5 m/s, standing 2 s, then running east.
play::Recording Walk() {
  play::Recording recording;
  std::uint64_t t = 0;
  proto::Vec3 at{100.f, 100.f, 10.f};
  const auto add = [&](proto::Vec3 velocity, float yaw, float seconds) {
    for (float s = 0.f; s < seconds; s += 1.f / 30.f, t += 33'333) {
      at = at + proto::Vec3{velocity.x / 30.f, velocity.y / 30.f, 0.f};
      recording.entries.push_back({t, proto::PlayerState{.position = at,
                                                         .orientation = sim::QuatOfYaw(yaw),
                                                         .velocity = velocity}});
    }
  };
  add({0.f, 1.5f, 0.f}, 0.f, 4.f);
  add({}, 0.f, 3.f);
  add({4.f, 0.f, 0.f}, -sim::kPi / 2.f, 4.f);
  return recording;
}

void Report(const sim::PairResult &result, const sim::Coverage &coverage) {
  for (const auto &finding : result.findings)
    MESSAGE(finding);
  for (const auto &line : coverage.Report())
    std::cout << line << '\n';
}
} // namespace

TEST_CASE("sim: motion stitched from a recording heads for its goal") {
  sim::Motion motion;
  REQUIRE(motion.Add(Walk()) >= 3);
  sim::Random random(3);
  sim::Body body{.position = {0.f, 0.f, 0.f}};
  const proto::Vec3 goal{-30.f, 0.f, 0.f};
  float before = sim::Distance(body.position, goal);
  for (int frame = 0; frame < 30 * 8; ++frame)
    motion.Step(body, goal, sim::Gait::Walk, false, 1.f / 30.f, random);
  // Eight seconds of the recorded stride: about 12 m closer, never a jump.
  const float after = sim::Distance(body.position, goal);
  // (A recorded walk stops and starts: clips mix walking and standing.)
  CHECK(after < before - 4.f);
  CHECK(motion.Stitched() >= 2);
  // Within a metre of it, it stands.
  body.position = goal + proto::Vec3{0.5f, 0.f, 0.f};
  before = sim::Distance(body.position, goal);
  motion.Step(body, goal, sim::Gait::Run, false, 0.5f, random);
  CHECK(sim::Distance(body.position, goal) <= before + 1.f);

  // No recording: the plain walk, at the game's speeds and flags.
  sim::Motion plain;
  sim::Body walker{};
  for (int frame = 0; frame < 30; ++frame)
    plain.Step(walker, {0.f, 50.f, 0.f}, sim::Gait::Sprint, false, 1.f / 30.f, random);
  CHECK(walker.position.y == doctest::Approx(6.5f).epsilon(0.05));
  CHECK(walker.stance == 2);
}

TEST_CASE("sim: the host's world answers by the real host's rules") {
  sim::Coverage coverage;
  sim::HostWorld world({.npcs = 3}, sim::Random(5), &coverage);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {.id = 2, .heard = true, .position = {40.f, 0.f, 0.f}};
  sim::SeenPlayer self{.id = 1, .heard = true, .position = {0.f, 0.f, 0.f}};
  sim::Outbox out;
  world.Tick(kSecond, scene, self, out);
  REQUIRE(world.Alive() == 3);
  const auto npc = world.Npcs().begin()->first;
  out.clear();
  // A takedown of a dead NPC is refused; a grab of a live one far off too.
  world.OnAction({.player = 2, .npc = npc, .kind = proto::NpcActionKind::Grab}, kSecond, scene,
                 self, out);
  const auto *reply = std::get_if<proto::NpcActionReply>(&out.back().message);
  REQUIRE(reply);
  CHECK(out.back().to == 2);
  CHECK(!reply->accepted);
  CHECK(reply->reason == proto::kRefusedTooFar);
  // Strikes by the game's rules: health falls, then it dies once.
  out.clear();
  for (int i = 0; i < 10; ++i)
    world.OnStrike({.player = 2, .npc = npc, .damage = 30.f}, kSecond, out);
  const auto deaths = std::ranges::count_if(out, [](const auto &o) {
    const auto *gone = std::get_if<proto::NpcGone>(&o.message);
    return gone && gone->reason == proto::kGoneDead;
  });
  CHECK(deaths == 1);
  CHECK(coverage.Hits("npc.death") == 1);
  CHECK(coverage.Hits("npc.hit-ignored") > 0);
}

// docs/architecture/combat.md, "Hits between NPCs": our gangers fighting
// fire at a rival gang's NPC another game runs (its proxy here) as NPC
// strikes, merged per pair; a friend of theirs (one record) is never hit;
// another game's NPC's strike on ours credits no player.
TEST_CASE("sim: NPCs of two games fight each other through NPC strikes") {
  sim::Coverage coverage;
  sim::HostWorld world({.npcs = 4, .bossShare = 0}, sim::Random(11), &coverage);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {.id = 2, .heard = true, .position = {3.f, 0.f, 0.f}};
  sim::SeenPlayer self{.id = 1, .heard = true, .position = {0.f, 0.f, 0.f}};
  sim::Outbox out;
  world.Tick(kSecond, scene, self, out);
  REQUIRE(world.Alive() >= 4);
  // A rival (another record) and a friend of the Tyger Claws, both another
  // game's, among ours.
  const auto rival = regions::MakeNpcId(2, 1), friendOf = regions::MakeNpcId(2, 2);
  scene.npcs[rival] = {.id = rival,
                       .record =
                           sim::TweakDBID("Character.rcr_sixthstreet_hooligan_melee1_knife_wa"),
                       .position = {2.f, 2.f, 0.f}};
  scene.npcs[friendOf] = {
      .id = friendOf,
      .record = sim::TweakDBID("Character.kab_tyger_claws_biker1_ranged1_saratoga_ma"),
      .position = {40.f, 40.f, 0.f}};
  std::map<proto::NpcId, std::vector<std::uint64_t>> sentAt; // by attacker
  std::vector<std::uint64_t> sentryAt;                       // the host's sentry's
  for (std::uint64_t t = kSecond; t < 30 * kSecond; t += 50'000) {
    out.clear();
    // Our V stands among them: they fight it, and the rival beside it.
    world.Tick(t, scene, self, out);
    for (const auto &o : out)
      if (const auto *strike = std::get_if<proto::NpcStrike>(&o.message)) {
        // The host's sentry by its V fires too: a device's strike (v53).
        if (strike->flags & proto::kStrikeByDevice) {
          CHECK(strike->attacker == 0);
          CHECK(strike->source != 0);
          CHECK(strike->npc == rival);
          sentryAt.push_back(t);
          continue;
        }
        CHECK((strike->flags & proto::kStrikeByNpc) != 0);
        CHECK(world.Runs(strike->attacker));
        CHECK(strike->npc == rival);
        sentAt[strike->attacker].push_back(t);
      }
  }
  REQUIRE_FALSE(sentAt.empty());
  CHECK(coverage.Hits("npc.cross-strike") > 0);
  CHECK_FALSE(sentryAt.empty());
  for (std::size_t i = 1; i < sentryAt.size(); ++i)
    CHECK(sentryAt[i] - sentryAt[i - 1] >= combat::kNpcStrikeWindowUs - 50'000);
  // Never more than one strike of a pair a window (a burst merged).
  for (const auto &[attacker, times] : sentAt)
    for (std::size_t i = 1; i < times.size(); ++i)
      CHECK(times[i] - times[i - 1] >= combat::kNpcStrikeWindowUs - 50'000);
  // Another game's NPC kills one of ours: no player's kill, no crime.
  const auto ours = world.Npcs().begin()->first;
  out.clear();
  world.OnStrike(
      {.player = 2, .npc = ours, .damage = 1000.f, .flags = proto::kStrikeByNpc, .attacker = rival},
      31 * kSecond, out);
  bool died = false;
  for (const auto &o : out) {
    CHECK_FALSE(std::holds_alternative<proto::Crime>(o.message));
    CHECK_FALSE(std::holds_alternative<proto::NpcDefeat>(o.message));
    if (const auto *gone = std::get_if<proto::NpcGone>(&o.message); gone && gone->npc == ours) {
      died = gone->reason == proto::kGoneDead;
      CHECK(gone->killer == proto::kNoPlayer);
    }
  }
  CHECK(died);
  CHECK(coverage.Hits("npc.cross-kill") == 1);
}

// Per-player regions (regions.md): a guest's game runs the NPCs round its V
// with ids of its own range, says nothing of the session's world, spawns
// none where another game runs its area, and keeps counting after a rejoin.
TEST_CASE("sim: a guest's world runs NPCs of its own range") {
  sim::Coverage coverage;
  sim::HostWorld world({.npcs = 3, .host = false}, sim::Random(7), &coverage);
  sim::Scene scene;
  scene.self = 2;
  scene.host = 1;
  scene.players[1] = {.id = 1, .heard = true, .position = {400.f, 0.f, 0.f}};
  sim::SeenPlayer self{.id = 2, .heard = true, .position = {0.f, 0.f, 0.f}};
  sim::Outbox out;
  scene.ownsArea = false; // deep in the host's region: its game populates it
  world.Tick(kSecond, scene, self, out);
  CHECK(world.Alive() == 0);
  scene.ownsArea = true;
  world.Tick(2 * kSecond, scene, self, out);
  REQUIRE(world.Alive() == 3);
  for (const auto &[id, npc] : world.Npcs())
    CHECK(regions::Announcer(id) == 2);
  for (const auto &outgoing : out) {
    CHECK_FALSE(std::holds_alternative<proto::World>(outgoing.message));
    CHECK_FALSE(std::holds_alternative<proto::Difficulty>(outgoing.message));
    CHECK_FALSE(std::holds_alternative<proto::OpenWorldDone>(outgoing.message));
  }
  // Ours in the scene beside another game's proxy, which Fill leaves alone.
  scene.npcs[5] = {.id = 5};
  world.Fill(scene);
  CHECK(scene.npcs.size() == 4);
  CHECK_FALSE(scene.npcs.at(5).ours);
  // A new session under another id: the old ones go without a word, the
  // new ones carry the new range and a counter that never starts again.
  const auto before = world.Npcs().rbegin()->first;
  world.Forget();
  CHECK(world.Alive() == 0);
  scene.self = self.id = 3;
  out.clear();
  world.Tick(3 * kSecond, scene, self, out);
  REQUIRE(world.Alive() == 3);
  for (const auto &[id, npc] : world.Npcs()) {
    CHECK(regions::Announcer(id) == 3);
    CHECK((id & 0xFFFFFFu) > (before & 0xFFFFFFu));
  }
}

// Listen in (scene-replay.md §14): a minor conversation with an NPC beside
// our V is said as the plugin's stage says it (its scene, its lines by the
// NPC or our V, its actors' bodies), and ended; a romance says nothing.
TEST_CASE("sim: a V's conversations, said or private") {
  sim::Coverage coverage;
  sim::Talk talk({.pace = 4.f}, sim::Random(3), &coverage);
  sim::Scene scene;
  scene.self = 2;
  scene.npcs[7] = {.id = 7, .position = {2.f, 0.f, 0.f}};
  sim::SeenPlayer self{.id = 2, .heard = true};
  int scenes = 0, lines = 0, poses = 0, ends = 0, privates = 0;
  for (std::uint64_t t = 0; t < 600 * kSecond; t += 50'000) {
    sim::Outbox out;
    const bool before = talk.Private();
    talk.Tick(kSecond + t, t, scene, self, true, out);
    privates += talk.Private() && !before ? 1 : 0;
    for (const auto &outgoing : out) {
      if (const auto *said = std::get_if<proto::ListenScene>(&outgoing.message)) {
        CHECK_FALSE(talk.Private());
        if (said->scene == 0)
          ++ends;
        else {
          ++scenes;
          REQUIRE(said->actors.size() == 1);
          CHECK(said->actors.front().npc == 7);
        }
      } else if (const auto *line = std::get_if<proto::ListenLine>(&outgoing.message)) {
        ++lines;
        CHECK((line->speaker == 7) != (line->speakerPlayer == 2));
      } else if (std::holds_alternative<proto::ActorPose>(outgoing.message)) {
        ++poses;
      }
    }
  }
  CHECK(scenes > 0);
  CHECK(lines > 0);
  CHECK(poses > 0);
  CHECK(ends > 0);
  CHECK(privates > 0);
  CHECK(coverage.Hits("listen.private") > 0);
}

TEST_CASE("sim: the story waits for a guest's answer") {
  sim::Coverage coverage;
  std::string error;
  std::istringstream in("0 call judy 1\n0 await answer 5\n1 call judy 2\n");
  sim::StoryDirector story(sim::ParseStory(in, "test", error), &coverage);
  sim::Scene scene;
  scene.players[2] = {.id = 2, .heard = true};
  sim::SeenPlayer self{.id = 1, .heard = true};
  sim::Outbox out;
  story.Tick(kSecond, scene, self, out);
  story.Tick(3 * kSecond, scene, self, out);
  CHECK(out.size() == 1); // ringing, and the clock stands still
  story.On(events::Story{proto::PhoneAction{.player = 2, .action = proto::kPhoneAnswer}});
  story.Tick(4 * kSecond, scene, self, out);
  story.Tick(5 * kSecond, scene, self, out);
  CHECK(out.size() == 2);
  CHECK(coverage.Hits("story.call-answered") == 1);
}

// The default story at a fuzz seed's pace (sim.md, "Coverage"): every story
// message a host's game says, its scene and the scene's streams among them,
// within a 30 s seed at pace 4; the point of no return said once, a reward
// and an unlock to the guest that took part once, however many laps.
TEST_CASE("sim: the default story says every story message within a fuzz seed") {
  sim::Coverage coverage;
  sim::StoryDirector story(sim::DefaultStory(), &coverage, 4.f);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {.id = 2, .heard = true, .position = {3.f, 0.f, 0.f}};
  scene.npcs[7] = {.id = 7, .position = {2.f, 2.f, 0.f}, .ours = true};
  sim::SeenPlayer self{.id = 1, .heard = true, .position = {0.f, 0.f, 0.f}};
  std::map<std::string, int> said;
  std::map<std::string, std::uint64_t> first; // when each was first said
  std::set<std::uint32_t> replies;
  bool facesStreamed = false;
  // (Two laps: the second ends past 50 s.)
  for (std::uint64_t t = kSecond; t <= 50 * kSecond; t += 50'000) {
    sim::Outbox out;
    story.Tick(t, scene, self, out);
    facesStreamed = facesStreamed || !story.Cast().empty();
    for (const auto &outgoing : out) {
      const std::string name = proto::NameOf(outgoing.message);
      ++said[name];
      first.try_emplace(name, t);
      if (const auto *journal = std::get_if<proto::Journal>(&outgoing.message);
          journal && !journal->snapshot && journal->entries.size() > 1)
        for (std::size_t i = 1; i < journal->entries.size(); ++i)
          replies.insert(journal->entries[i].hash);
      if (std::holds_alternative<proto::QuestReward>(outgoing.message) ||
          std::holds_alternative<proto::VehicleUnlock>(outgoing.message))
        CHECK(outgoing.to == 2);
    }
  }
  for (const char *type :
       {"SceneState",    "SceneCast",       "SceneLine",         "ScenePlace",     "SceneProp",
        "SceneCamera",   "ActorPose",       "StoryRestrictions", "WorldPrefabs",   "QuestReward",
        "VehicleUnlock", "NoReturn",        "HostWorld",         "HostWorldNodes", "StoryEffect",
        "Elsewhere",     "QuestObjectives", "StoryProgress",     "SceneSection",   "SceneGrip",
        "SceneLook"}) {
    CAPTURE(type);
    REQUIRE(first.contains(type));
    CHECK(first.at(type) < 25 * kSecond); // a 30 s seed, its guest in after a few
  }
  CHECK(facesStreamed); // the runner streams the actors' faces (RigPose, RigTracks)
  CHECK(replies == std::set<std::uint32_t>{0x7E000002u, 0x7E000003u});
  CHECK(story.Laps() >= 1);
  CHECK(said["NoReturn"] == 1);
  CHECK(said["QuestReward"] == 1);
  CHECK(said["VehicleUnlock"] == 1);
}

// A guest answers a text of the host's that has replies with one of them.
TEST_CASE("sim: a guest replies to the host's text") {
  const auto *persona = sim::PersonaNamed("companion");
  REQUIRE(persona);
  sim::Motion motion;
  const sim::SimV::Config config{.pace = 4.f};
  sim::SimV v(*persona, config, sim::Random(2), nullptr, &motion);
  sim::Scene scene;
  scene.self = 2;
  scene.host = 1;
  scene.players[1] = {.id = 1, .heard = true, .position = config.start};
  sim::Outbox out;
  v.On(events::Story{proto::Journal{.entries = {{0x7E000001u, 1, 1}, {0x7E000002u, 1, 0}}}},
       kSecond, scene, out);
  std::vector<std::uint32_t> replies;
  for (std::uint64_t t = kSecond; t < 4 * kSecond; t += 33'000) {
    out.clear();
    v.Tick(t, scene, out);
    for (const auto &outgoing : out)
      if (const auto *reply = std::get_if<proto::PhoneReply>(&outgoing.message))
        replies.push_back(reply->choiceEntry);
  }
  CHECK(replies == std::vector<std::uint32_t>{0x7E000002u});
}

// Games on the older wire (GameOptions::legacyWire): whole poses, states
// and NPC lists cross, refereed like the compact forms.
TEST_CASE("sim: games on the older wire play by the same rules") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  sim::Coverage coverage;
  const auto result = sim::RunPair({.hostPersona = "companion",
                                    .guestPersona = "companion",
                                    .seed = 3,
                                    .seconds = 12.,
                                    .pace = 4.f,
                                    .timing = fast,
                                    .playDir = "no-recordings",
                                    .hostLegacy = true,
                                    .guestLegacy = true},
                                   coverage);
  Report(result, coverage);
  CHECK(result.joined);
  CHECK(result.violations == 0);
  CHECK(result.checkFailures == 0);
  const auto never = coverage.NeverSeen();
  for (const char *type : {"PlayerState", "PoseState", "NpcStates"}) {
    CAPTURE(type);
    CHECK(std::ranges::find(never, type) == never.end());
  }
}

// The mock host answers every push as the real game's script does
// (props::AnswerPush, props::Budget): soak-guest 2026-12-06, 41 pieces of
// fractured entities pushed in 5 s, the mock said the 16 first by key each
// round and nothing of the rest, and the guest put 13 back for want of a
// word.
TEST_CASE("sim: every push on the mock's props is answered: given and said, or refused") {
  const auto *persona = sim::PersonaNamed("companion");
  REQUIRE(persona);
  sim::Motion motion;
  const sim::SimV::Config config{.host = true};
  sim::SimV v(*persona, config, sim::Random(1), nullptr, &motion);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {.id = 2, .heard = true, .position = config.start};
  constexpr std::uint64_t kPieces = 0xA0000000u;
  constexpr std::size_t kPushed = props::kMaxFollowed + 8;
  std::set<props::Key> said;
  std::map<props::Key, proto::PropRefusal> refused;
  const auto read = [&](const sim::Outbox &out) {
    for (const auto &outgoing : out)
      if (const auto *states = std::get_if<proto::PropStates>(&outgoing.message)) {
        CHECK(states->props.size() <= proto::kMaxPropsPerState);
        for (const auto &prop : states->props)
          said.insert({prop.entity, prop.part});
      } else if (const auto *no = std::get_if<proto::PropRefused>(&outgoing.message)) {
        CHECK(no->player == 2);
        refused[{no->entity, no->part}] = no->reason;
      }
  };
  sim::Outbox out;
  for (std::size_t i = 0; i < kPushed; ++i) {
    const auto x = static_cast<float>(i);
    v.On(events::PropPushed{proto::PropPush{.player = 2,
                                            .entity = kPieces + i / 8,
                                            .part = static_cast<std::uint8_t>(i % 8),
                                            .position = config.start + proto::Vec3{x, 2.f, 0.f},
                                            .velocity = {0.f, 3.f, 0.f}}},
         0, scene, out);
  }
  read(out);
  // The first kMaxFollowed given; the rest refused as no body ours can
  // follow (their pusher's to say).
  CHECK(refused.size() == kPushed - props::kMaxFollowed);
  for (const auto &[key, reason] : refused)
    CHECK(reason == proto::PropRefusal::Absent);
  // Every given one said within a few rounds, never only the first 16.
  for (std::uint64_t t = 33'000; t < 500'000; t += 33'000) {
    out.clear();
    v.Tick(t, scene, out);
    read(out);
  }
  for (std::size_t i = 0; i < props::kMaxFollowed; ++i) {
    CAPTURE(i);
    CHECK(said.contains({kPieces + i / 8, static_cast<std::uint8_t>(i % 8)}));
  }
  // One broken in the mock's world is refused as broken.
  out.clear();
  v.On(events::Fractured{proto::Fracture{.entity = kPieces, .component = props::NodePart(0)}},
       500'000, scene, out);
  v.On(events::PropPushed{proto::PropPush{
           .player = 2, .entity = kPieces, .part = 0, .velocity = {0.f, 3.f, 0.f}}},
       500'000, scene, out);
  refused.clear();
  read(out);
  REQUIRE(refused.contains({kPieces, 0}));
  CHECK(refused.at({kPieces, 0}) == proto::PropRefusal::Broken);
}

// A helper holding a revive calls it off when hit or downed, as the game's
// hold does (soak-guest 2026-12-05: downed mid-revive, it said nothing and
// the referee saw a revive held 30 s).
// A push given by a game whose prop falls (the real host's, after our word
// stopped) moves the mock's along the ground only: the mock has no floor,
// and the pusher's fall, followed, rested ours under the street; the host
// put its body there, which fell and was a touch again (soak-host
// 2026-12-22: the host's piece at z -336 by the end).
TEST_CASE("sim: a prop pushed downwards slides on the mock's ground and rests on it") {
  const auto *persona = sim::PersonaNamed("companion");
  REQUIRE(persona);
  sim::Motion motion;
  const sim::SimV::Config config{};
  sim::SimV v(*persona, config, sim::Random(1), nullptr, &motion);
  sim::Scene scene;
  scene.self = 2;
  scene.host = 1;
  scene.ownsArea = true;
  scene.players[1] = {.id = 1, .heard = true, .position = config.start};
  constexpr std::uint64_t kPiece = 0xA0000001u;
  const proto::Vec3 at = config.start + proto::Vec3{3.f, 2.f, 0.5f};
  std::vector<float> heights;
  std::optional<proto::PropRest> rest;
  const auto read = [&](const sim::Outbox &out) {
    for (const auto &outgoing : out)
      if (const auto *states = std::get_if<proto::PropStates>(&outgoing.message)) {
        for (const auto &prop : states->props)
          if (prop.entity == kPiece)
            heights.push_back(prop.position.z);
      } else if (const auto *r = std::get_if<proto::PropRest>(&outgoing.message);
                 r && r->entity == kPiece) {
        rest = *r;
      } else if (const auto *no = std::get_if<proto::PropRefused>(&outgoing.message)) {
        FAIL("refused: " << static_cast<int>(no->reason));
      }
  };
  const auto push = [&](proto::Vec3 velocity, std::uint64_t nowUs) {
    sim::Outbox out;
    v.On(events::PropPushed{proto::PropPush{
             .player = 1, .entity = kPiece, .part = 0, .position = at, .velocity = velocity}},
         nowUs, scene, out);
    read(out);
    rest.reset();
    for (std::uint64_t t = nowUs + 33'000; t < nowUs + 5'000'000 && !rest; t += 33'000) {
      out.clear();
      v.Tick(t, scene, out);
      read(out);
    }
    REQUIRE(rest);
    return rest->position;
  };
  // Along and down: it slides along, never down.
  const auto first = push({2.f, 0.f, -4.f}, kSecond);
  CHECK(first.z == at.z);
  CHECK(first.x > at.x + 0.1f);
  CHECK_FALSE(heights.empty());
  for (const float z : heights)
    CHECK(z == at.z);
  // Only down (a body falling): answered, at rest where it lay.
  heights.clear();
  const auto second = push({0.f, 0.f, -5.f}, 10 * kSecond);
  CHECK(second.x == first.x);
  CHECK(second.y == first.y);
  CHECK(second.z == first.z);
}

// soak-host 2026-12-22: 23 of the 40 rests a chaos guest told never reached
// the host's game, each touch held to the guest's word, then let go to the
// host's physics 2 s later. A guest that runs the host's area (its region
// held, a boss of its world fighting) is pushed again and again over a bad
// link, as the real host's script pushes (props::KickStep): every push it
// takes is answered by its states, then a rest the host hears.
TEST_CASE("sim: a guest's props pushed over a bad link each end in a rest the host hears") {
  const auto *persona = sim::PersonaNamed("companion");
  REQUIRE(persona);
  std::string error;
  const auto port = test::NextPort();
  auto host = Endpoint::Host({"host"}, port, error);
  REQUIRE(host);
  auto shaper =
      net::Shaper::Start(0, "127.0.0.1", port,
                         {.latencyMs = 40, .jitterMs = 10, .loss = 0.15f, .burst = 3.f}, error, 7);
  REQUIRE(shaper);
  auto guest = Endpoint::Join({"guest"}, "127.0.0.1", shaper->Port(), error);
  REQUIRE(guest);
  sim::Motion motion;
  const sim::SimV::Config config{};
  sim::SimV v(*persona, config, sim::Random(3), nullptr, &motion);
  sim::Scene scene;
  const auto start = std::chrono::steady_clock::now();
  const auto now = [&] {
    return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                          std::chrono::steady_clock::now() - start)
                                          .count()) +
           kSecond;
  };
  std::uint64_t guestRestsRefused = 0, guestStatesRefused = 0;
  const auto guestStep = [&] {
    sim::Outbox out;
    for (const auto &event : guest->Update(0ms)) {
      scene.On(event, now());
      v.On(event, now(), scene, out);
    }
    v.Tick(now(), scene, out);
    for (const auto &outgoing : out) {
      if (const auto *rest = std::get_if<proto::PropRest>(&outgoing.message)) {
        guestRestsRefused += guest->SendPropRest(*rest) ? 0 : 1;
      } else if (const auto *states = std::get_if<proto::PropStates>(&outgoing.message)) {
        guestStatesRefused += guest->SendPropStates(*states) ? 0 : 1;
      } else {
        sim::Deliver(*guest, outgoing);
      }
    }
  };
  // The host's game, as its script: four pieces, each pushed 0.3 s after its
  // rest or its owner's silence.
  enum class Phase { Idle, Asked, Held };
  struct Piece {
    Phase phase{Phase::Idle};
    std::uint64_t sinceUs{}, wordUs{};
    proto::Vec3 at;
  };
  std::map<std::uint64_t, Piece> pieces;
  for (std::uint64_t i = 0; i < 4; ++i)
    pieces[0xB0B0'0000'0000'0001ULL + i].at =
        config.start + proto::Vec3{2.f + static_cast<float>(i), 3.f, 0.f};
  std::uint32_t pushes = 0, holds = 0, rests = 0, released = 0, unanswered = 0, refused = 0;
  const auto hostStep = [&] {
    const auto t = now();
    for (const auto &event : host->Update(1ms)) {
      if (const auto *moved = std::get_if<events::PropsMoved>(&event)) {
        for (const auto &entry : moved->states.props)
          if (auto it = pieces.find(entry.entity); it != pieces.end()) {
            auto &piece = it->second;
            if (piece.phase == Phase::Asked)
              ++holds;
            if (piece.phase != Phase::Idle) {
              piece.phase = Phase::Held;
              piece.wordUs = t;
            }
            piece.at = entry.position;
          }
      } else if (const auto *rested = std::get_if<events::PropRested>(&event)) {
        if (auto it = pieces.find(rested->rest.entity); it != pieces.end()) {
          if (it->second.phase != Phase::Idle)
            ++rests;
          it->second = {.phase = Phase::Idle, .sinceUs = t, .at = rested->rest.position};
        }
      } else if (const auto *no = std::get_if<events::PropPushRefused>(&event)) {
        if (auto it = pieces.find(no->refused.entity); it != pieces.end()) {
          ++refused;
          it->second.phase = Phase::Idle;
          it->second.sinceUs = t;
        }
      }
    }
    for (auto &[entity, piece] : pieces) {
      if (piece.phase == Phase::Idle && t - piece.sinceUs > 300'000) {
        host->SendPropPush({.entity = entity,
                            .position = piece.at,
                            .velocity = {2.5f + 0.5f * static_cast<float>(entity & 3), 1.f, -2.f}});
        piece.phase = Phase::Asked;
        piece.sinceUs = t;
        ++pushes;
      } else if (piece.phase == Phase::Asked && t - piece.sinceUs > props::kPushAnswerUs) {
        ++unanswered;
        piece.phase = Phase::Idle;
        piece.sinceUs = t;
      } else if (piece.phase == Phase::Held && t - piece.wordUs > props::kHoldUs) {
        ++released;
        piece.phase = Phase::Idle;
        piece.sinceUs = t;
      }
    }
  };
  // In the session, both Vs together, the guest's region held: its game
  // runs the host's area (soak-host: "leader: player 4").
  const auto until = [&](const std::function<bool()> &done, std::chrono::seconds limit) {
    const auto deadline = std::chrono::steady_clock::now() + limit;
    while (std::chrono::steady_clock::now() < deadline && !done()) {
      host->SendLocalState({.position = config.start});
      guestStep();
      host->Update(1ms);
    }
    return done();
  };
  REQUIRE(until([&] { return guest->IsJoined() && scene.self != 0; }, 10s));
  guest->SetRegionHold(true);
  REQUIRE(until([&] { return host->AreaOwner(host->You()) == guest->You(); }, 10s));
  const auto deadline = std::chrono::steady_clock::now() + 20s;
  while (std::chrono::steady_clock::now() < deadline) {
    host->SendLocalState({.position = config.start});
    guestStep();
    hostStep();
  }
  const auto &words = host->PropWordsRefusedBy();
  MESSAGE(std::format("{} pushes, {} held, {} rests, {} let go, {} unanswered, {} refused; guest "
                      "refused {} rests, {} states; host refused states {}+{}, rests {}+{}+{}",
                      pushes, holds, rests, released, unanswered, refused, guestRestsRefused,
                      guestStatesRefused, words.statesOther, words.statesArea, words.restsOther,
                      words.restsArea, words.restsSame));
  CHECK(pushes > 20);
  CHECK(released == 0);
  CHECK(unanswered == 0);
  CHECK(rests + refused + 4 >= pushes);
}

TEST_CASE("sim: a reviver that is hit or goes down calls its revive off") {
  const auto *persona = sim::PersonaNamed("companion");
  REQUIRE(persona);
  REQUIRE(persona->helps);
  sim::Motion motion;
  const sim::SimV::Config config{.host = true};
  sim::SimV v(*persona, config, sim::Random(1), nullptr, &motion);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {.id = 2,
                      .heard = true,
                      .position = config.start + proto::Vec3{1.f, 0.f, 0.f},
                      .life = proto::Life::Down};
  const auto steps = [](const sim::Outbox &out) {
    std::vector<proto::ReviveStep> found;
    for (const auto &outgoing : out)
      if (const auto *revive = std::get_if<proto::Revive>(&outgoing.message)) {
        CHECK(revive->target == 2);
        found.push_back(revive->step);
      }
    return found;
  };
  using Steps = std::vector<proto::ReviveStep>;
  sim::Outbox out;
  v.Tick(kSecond, scene, out);
  REQUIRE(steps(out) == Steps{proto::ReviveStep::Start});
  // Hit: let go.
  out.clear();
  v.HitBy({.player = 1, .physical = 10.f}, kSecond + 100'000, scene, out);
  CHECK(steps(out) == Steps{proto::ReviveStep::Cancel});
  // Pressed again, then downed (out: nobody else is up): let go first.
  out.clear();
  v.Tick(kSecond + 200'000, scene, out);
  REQUIRE(steps(out) == Steps{proto::ReviveStep::Start});
  out.clear();
  v.HitBy({.player = 1, .physical = 500.f}, kSecond + 300'000, scene, out);
  CHECK(steps(out) == Steps{proto::ReviveStep::Cancel});
  CHECK(v.Self().life == proto::Life::Out);
}

// A save loaded inside the session puts our V on foot, and its game says so,
// as the game's new scripts do (sim-fuzz --players 4, seed 5019: the host
// rode in player 2's car, loaded a save and said nothing; player 2 left, and
// the host's seat, still in player 2's car, went to a guest joining again).
TEST_CASE("sim: a V riding when a save of its own loads says it is on foot") {
  sim::Persona rider{.name = "rider", .what = "rides in its partner's car"};
  rider.weights[static_cast<std::size_t>(sim::Goal::Ride)] = 1.f;
  sim::Motion motion;
  const sim::SimV::Config config{.host = true};
  sim::SimV v(rider, config, sim::Random(1), nullptr, &motion);
  sim::Scene scene;
  scene.self = scene.host = 1;
  scene.players[2] = {
      .id = 2,
      .heard = true,
      .position = config.start + proto::Vec3{2.f, 0.f, 0.f},
      .seat = {.player = 2, .vehicle = 0x277002deb0, .seat = 0xb000b1d029d0cea0, .owner = 2}};
  sim::Outbox out;
  std::uint64_t now = kSecond;
  for (; now < 6 * kSecond && v.Self().seat.vehicle == 0; now += 33'000)
    v.Tick(now, scene, out);
  REQUIRE(v.Self().seat.vehicle != 0);
  CHECK(v.Self().seat.owner == 2);
  struct Said {
    std::vector<proto::Seat> seats;
    bool up{};
  };
  const auto read = [](const sim::Outbox &said) {
    Said found;
    for (const auto &outgoing : said) {
      if (const auto *seat = std::get_if<proto::Seat>(&outgoing.message))
        found.seats.push_back(*seat);
      if (const auto *vitals = std::get_if<proto::Vitals>(&outgoing.message))
        found.up = vitals->life == proto::Life::Up;
    }
    return found;
  };
  out.clear();
  v.SaveLoaded(now + 100'000, out);
  CHECK(v.Self().seat.vehicle == 0);
  auto said = read(out);
  REQUIRE(said.seats.size() == 1);
  CHECK(said.seats[0].vehicle == 0);
  CHECK(said.seats[0].owner == proto::kNoPlayer);
  CHECK_FALSE(said.up); // up already: nothing to say of its life
  // Down when the save loads: up again, said too.
  v.HitBy({.player = 1, .physical = 500.f}, now + 200'000, scene, out);
  REQUIRE(v.Self().life != proto::Life::Up);
  out.clear();
  v.SaveLoaded(now + 300'000, out);
  CHECK(v.Self().life == proto::Life::Up);
  said = read(out);
  CHECK(said.seats.size() == 1);
  CHECK(said.up);
}

// Simulated games against each other, refereed both ways: no rule broken,
// the world and its record in step.
TEST_CASE("sim: simulated games against each other break no rule") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  struct Pairing {
    const char *host, *guest;
    std::uint64_t seed;
    double seconds;
  };
  for (const auto &pairing :
       {Pairing{"companion", "companion", 1, 10.}, Pairing{"companion", "chaos", 2, 14.},
        Pairing{"speedrunner", "loner", 3, 6.}}) {
    CAPTURE(pairing.host);
    CAPTURE(pairing.guest);
    sim::Coverage coverage;
    const auto result = sim::RunPair({.hostPersona = pairing.host,
                                      .guestPersona = pairing.guest,
                                      .seed = pairing.seed,
                                      .seconds = pairing.seconds,
                                      .pace = 4.f,
                                      .timing = fast,
                                      .playDir = "no-recordings"},
                                     coverage);
    Report(result, coverage);
    CHECK(result.joined);
    CHECK(result.violations == 0);
    CHECK(result.checkFailures == 0);
    CHECK(coverage.FeaturesHit() > 10);
    CHECK(coverage.Hits("npc.spawn") > 0);
  }
}

// The turret race (sim.md): the host on a field turret once its guest is
// near, a chaos guest wanting its turn, the host's refusal (TurretBusy)
// within a short seed. The fuzz's every-type gate rests on it.
TEST_CASE("sim: a guest is refused a turret the host holds, within a short seed") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  bool crossed = false;
  for (std::uint64_t seed = 1; seed <= 8 && !crossed; ++seed) {
    CAPTURE(seed);
    sim::Coverage coverage;
    const auto result = sim::RunPair({.hostPersona = "companion",
                                      .guestPersona = "chaos",
                                      .seed = seed,
                                      .seconds = 30.,
                                      .pace = 4.f,
                                      .timing = fast,
                                      .playDir = "no-recordings"},
                                     coverage);
    CHECK(result.joined);
    CHECK(result.violations == 0);
    const auto never = coverage.NeverSeen();
    crossed = std::ranges::find(never, std::string("TurretBusy")) == never.end();
    MESSAGE(std::format("seed {}: TurretBusy {}", seed, crossed ? "crossed" : "not crossed"));
  }
  CHECK(crossed);
}

// The car run (sim.md): a speedrunner's first pick once its partner is
// near; a hostile V's shots, quickhacks and grenade on sight, a hostile
// guest's kick at the pieces of a body it broke; a guest's first ride, in
// the gunner seat, and a guest's bursts in the air a civilian reports; a V's
// first looks through its partner's eyes. Each message type crosses within a
// short seed, one of eight at most: the fuzz's every-type gate rests on them.
namespace {
void Crosses(const char *host, const char *guest, std::vector<std::string> types) {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  std::set<std::string> crossed;
  for (std::uint64_t seed = 1; seed <= 8 && crossed.size() < types.size(); ++seed) {
    CAPTURE(seed);
    sim::Coverage coverage;
    const auto result = sim::RunPair({.hostPersona = host,
                                      .guestPersona = guest,
                                      .seed = seed,
                                      .seconds = 30.,
                                      .pace = 4.f,
                                      .timing = fast,
                                      .playDir = "no-recordings"},
                                     coverage);
    CHECK(result.joined);
    CHECK(result.violations == 0);
    const auto never = coverage.NeverSeen();
    for (const auto &type : types)
      if (std::ranges::find(never, type) == never.end() && crossed.insert(type).second)
        MESSAGE(std::format("seed {}: {} crossed", seed, type));
  }
  for (const auto &type : types) {
    CAPTURE(type);
    CHECK(crossed.contains(type));
  }
}
} // namespace

TEST_CASE("sim: the car run: a guest steals a car of the host's street and bumps the host's") {
  Crosses("speedrunner", "speedrunner", {"TrafficClaim", "VehicleBump"});
}

TEST_CASE("sim: a hostile guest shoots and quickhacks the host's car, and a world car, on sight, "
          "and kicks the pieces of a body it broke") {
  Crosses("speedrunner", "chaos",
          {"VehicleHit", "VehicleHack", "TrafficHack", "TrafficHit", "PropRefused"});
}

TEST_CASE("sim: a hostile host throws a grenade at its guest's feet on sight, friendly fire on") {
  Crosses("chaos", "companion", {"AreaHit"});
}

TEST_CASE("sim: a companion guest's bursts in the air beside its host are reported") {
  Crosses("speedrunner", "companion", {"Crime"});
}

TEST_CASE("sim: a V's first picks are looks through its partner's eyes") {
  Crosses("companion", "companion", {"OpticsView"});
}

TEST_CASE("sim: a guest's first ride with the host at the wheel, in the gunner seat") {
  Crosses("speedrunner", "companion", {"GunnerRequest", "GunnerAim"});
}

// A party (sim.md, "A party"): four games, the guests arriving in turn
// through networks of their own, a game of another release refused in
// words, the host quitting and hosting again on its port.
TEST_CASE("sim: a party of four plays on through late joins, a refused game and the host "
          "hosting again") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  sim::Coverage coverage;
  const auto result = sim::RunParty(
      {.personas = {"companion", "companion", "speedrunner", "partner"},
       .seed = 5,
       .seconds = 26.,
       .pace = 4.f,
       .timing = fast,
       .playDir = "no-recordings",
       .links = {std::nullopt, net::LinkShape{.latencyMs = 15, .jitterMs = 10, .loss = 0.01f},
                 net::LinkShape{.latencyMs = 120, .jitterMs = 25},
                 net::LinkShape{.latencyMs = 60, .jitterMs = 40, .loss = 0.06f, .reorder = 0.03f}},
       .hostQuitsAt = 0.5,
       .stranger = true},
      coverage);
  for (const auto &finding : result.findings)
    MESSAGE(finding);
  MESSAGE(std::format("busiest guest link: up {:.0f} down {:.0f} kbit/s", result.upKbps,
                      result.downKbps));
  CHECK(result.guestsJoined == 3);
  CHECK(result.backAfterHost == 3);
  CHECK(result.violations == 0);
  CHECK(result.checkFailures == 0);
  REQUIRE(result.refusal);
  CHECK(result.refusal->starts_with("refused: "));
}

// A party's check on a V's presence (sim-fuzz --players 3, seed 903027): a
// copy one change behind, the next on its way, is no difference; one left
// behind longer is.
TEST_CASE("sim: a presence on its way is not a presence that differs") {
  constexpr std::uint64_t kS = 1'000'000, kGrace = 6 * kS;
  sim::PresenceTrail trail;
  trail.Saw(1, 1 * kS);
  trail.Saw(3, 2 * kS); // 2 came between two looks
  trail.Saw(4, 3 * kS);
  // The copy holds 1: 2 or 3 came about 2 s ago.
  CHECK(trail.InFlight(1, 4 * kS, kGrace));
  CHECK(trail.InFlight(3, 4 * kS, kGrace));
  // Long after the next came, the copy is stuck.
  CHECK_FALSE(trail.InFlight(1, 9 * kS, kGrace));
  CHECK(trail.InFlight(3, 8 * kS, kGrace));
  CHECK_FALSE(trail.InFlight(3, 10 * kS, kGrace));
  // Not behind: nothing is on its way.
  CHECK_FALSE(trail.InFlight(4, 4 * kS, kGrace));
  // Before the first revision seen, only the one right after it tells.
  sim::PresenceTrail late;
  late.Saw(5, 1 * kS);
  late.Saw(6, 2 * kS);
  CHECK(late.InFlight(4, 3 * kS, kGrace));
  CHECK_FALSE(late.InFlight(2, 3 * kS, kGrace));
  // A new endpoint counts from 1 again: its old revisions go.
  late.Saw(1, 4 * kS);
  late.Saw(2, 5 * kS);
  CHECK(late.InFlight(1, 6 * kS, kGrace));
  CHECK_FALSE(late.InFlight(5, 6 * kS, kGrace));
}

// A party's check on a guest's NPC domain (sim-fuzz --players 3, seed
// 703027): NPCs said gone on the host one after the other in a fight, each
// heard 0.4 to 2.1 s later over a lossy link, kept the domain apart 6.5 s in
// a row with no difference older than 2.1 s. Only one same difference past
// the grace fails the check.
TEST_CASE("sim: a domain apart by one message on its way after another does not differ") {
  constexpr std::uint64_t kMs = 1'000, kS = 1'000 * kMs, kGrace = 6 * kS;
  sim::LastingDifferences seen;
  // The seed's run, looked at every 250 ms from 16.8 s to 22.8 s: npc 16
  // gone on the host at 16.791, heard at 17.714; health on its way until
  // 19.452; npc 17 from 18.913 to 19.975, npc 19 from 20.015 to 20.413,
  // npc 18 from 20.725 to 22.843.
  const auto at = [&](std::uint64_t nowUs) {
    std::vector<std::string> now;
    const auto in = [&](std::uint64_t from, std::uint64_t to) {
      return nowUs >= from && nowUs < to;
    };
    if (in(16'791 * kMs, 17'714 * kMs))
      now.push_back("npc 16:guest only (player 1's)");
    if (in(17'714 * kMs, 19'452 * kMs))
      now.push_back(
          std::format("npc 17:health {} here", nowUs < 18'326 * kMs ? "0.800,0x0" : "0.600,0x0"));
    if (in(18'913 * kMs, 19'975 * kMs))
      now.push_back("npc 17:guest only (player 1's)");
    if (in(19'975 * kMs, 20'413 * kMs))
      now.push_back("npc 19:guest only (player 1's)");
    if (in(20'413 * kMs, 20'725 * kMs))
      now.push_back("npc 18:health 0.300,0x0 here");
    if (in(20'725 * kMs, 22'843 * kMs))
      now.push_back("npc 18:guest only (player 1's)");
    return now;
  };
  bool apart = true;
  for (std::uint64_t now = 16'800 * kMs; now < 22'843 * kMs; now += 250 * kMs) {
    const auto differences = at(now);
    apart = apart && !differences.empty();
    seen.Saw(differences, now);
    CHECK(seen.Lasting(now, kGrace).empty());
  }
  CHECK(apart); // the domain was never the same at a look
  // Healed: nothing left.
  seen.Saw({}, 23 * kS);
  CHECK(seen.Oldest(23 * kS) == 0);
  // One that stays fails at the grace, and only it is named.
  for (std::uint64_t now = 24 * kS; now <= 30 * kS; now += 250 * kMs) {
    std::vector<std::string> differences{"npc 18:guest only (player 1's)"};
    if (now % (2 * kS) == 0)
      differences.push_back("npc 20:health 0.500,0x0 here");
    seen.Saw(differences, now);
    if (now < 30 * kS)
      CHECK(seen.Lasting(now, kGrace).empty());
  }
  const std::vector<std::string> lasting{"npc 18:guest only (player 1's)"};
  CHECK(seen.Lasting(30 * kS, kGrace) == lasting);
  CHECK(seen.Oldest(30 * kS) == kGrace);
  // A copy catching up is a new difference each time it moves.
  sim::LastingDifferences moving;
  for (std::uint64_t now = 0; now <= 8 * kS; now += 250 * kMs) {
    const float health = 1.f - static_cast<float>(now / kS) / 10.f;
    moving.Saw({std::format("npc 5:health {:.3f},0x0 here", health)}, now);
  }
  CHECK(moving.Lasting(8 * kS, kGrace).empty());
  // Gone at a look: it starts again.
  moving.Saw({}, 9 * kS);
  moving.Saw({"npc 5:guest only (player 1's)"}, 10 * kS);
  CHECK(moving.Oldest(10 * kS) == 0);
}

// A guest whose link passes nothing for 4 s: the host says it silent to the
// other guest, then heard again, before the timeout (session.md, "Silent").
TEST_CASE("sim: a guest's link cut a while is said to the other guest, and taken back") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  sim::Coverage coverage;
  const net::LinkShape link{.latencyMs = 15, .jitterMs = 10};
  const auto result = sim::RunParty({.personas = {"companion", "companion", "companion"},
                                     .seed = 11,
                                     .seconds = 16.,
                                     .pace = 4.f,
                                     .timing = fast,
                                     .playDir = "no-recordings",
                                     .links = {std::nullopt, link, std::nullopt},
                                     .joinAt = {0., 0.1},
                                     .cutAt = 0.4},
                                    coverage);
  for (const auto &finding : result.findings)
    MESSAGE(finding);
  CHECK(result.guestsJoined == 2);
  CHECK(result.violations == 0);
  CHECK(result.checkFailures == 0);
  CHECK(coverage.Hits("session.silent") > 0);
  CHECK(coverage.Hits("session.heard-again") > 0);
  CHECK_FALSE(std::ranges::contains(coverage.NeverSeen(), std::string("PlayerSilent")));
}

// A guest that knocks in the frame the host quits: the same connection is
// welcomed by the host that hosts again, in the new session (sim-fuzz
// --players 3, seeds 604119 and 604146: counted as never back).
TEST_CASE("sim: a guest knocking as the host quits is of the host's next session") {
  const Timing fast{.digest = 1000ms, .resyncCooldown = 2000ms};
  sim::Coverage coverage;
  const auto result = sim::RunParty({.personas = {"companion", "companion", "companion"},
                                     .seed = 7,
                                     .seconds = 12.,
                                     .pace = 4.f,
                                     .timing = fast,
                                     .playDir = "no-recordings",
                                     .joinAt = {0., 0.5},
                                     .hostQuitsAt = 0.5},
                                    coverage);
  for (const auto &finding : result.findings)
    MESSAGE(finding);
  CHECK(result.guestsJoined == 2);
  CHECK(result.backAfterHost == 2);
  CHECK(result.violations == 0);
  CHECK(result.checkFailures == 0);
}

// tandem-peer sim's V: a real V's saved body keys (male first), random
// clothes of its seed; no keys, no body to say.
TEST_CASE("sim look: the saved body keys, male by default") {
  const auto dir = std::filesystem::temp_directory_path() /
                   std::format("tandem-looks-test-{}", std::random_device{}());
  std::filesystem::create_directories(dir);
  CHECK_FALSE(sim::SavedBody(dir).has_value());
  std::ofstream(sim::LookKeysFile(dir, proto::Body::Female))
      << "00000000000000aa 00000000000000bb\n";
  CHECK(sim::SavedBody(dir) == proto::Body::Female);
  std::ofstream(sim::LookKeysFile(dir, proto::Body::Male))
      << "0000000000000001 0000000000000002\n0000000000000003 0000000000000004\n";
  CHECK(sim::SavedBody(dir) == proto::Body::Male);
  const auto keys = sim::LoadLookKeys(sim::LookKeysFile(dir, proto::Body::Male));
  REQUIRE(keys.size() == 2);
  CHECK(keys[1].resource == 3);
  CHECK(keys[1].definition == 4);
  std::string picked;
  const auto look = sim::RandomLook(proto::Body::Male, 7, keys, {}, &picked);
  CHECK(look.body == proto::Body::Male);
  CHECK(look.look == keys);
  CHECK(look.items.size() >= 4);
  CHECK(look.hints.size() == look.items.size());
  CHECK(look == sim::RandomLook(proto::Body::Male, 7, keys));
  CHECK_FALSE(picked.empty());
  // A brand's drawn arms, in the skin of its V: four, none without a skin.
  const auto arms = [](proto::Body body, std::string_view name) {
    proto::Appearance v{.body = body};
    for (const auto &part : sim::StockLook(body))
      v.look.push_back(sim::KeyOf(part));
    v.drawnArms = sim::ArmsOf(name);
    return sim::BrandArms(v);
  };
  for (const auto body : {proto::Body::Male, proto::Body::Female})
    for (const std::string_view name : {"mantis", "gorilla", "monowire", "launcher"}) {
      CAPTURE(name);
      const auto keys = arms(body, name);
      CHECK(keys.size() == (name == "monowire" ? 2 : name == "gorilla" ? 3 : 4));
    }
  CHECK(arms(proto::Body::Male, "mantis")[0] != arms(proto::Body::Female, "mantis")[0]);
  CHECK(arms(proto::Body::Male, "").empty());
  CHECK(sim::LookKeysOf("creator", proto::Body::Male).size() ==
        sim::StockLook(proto::Body::Male).size());
  // Another skin: head, torso and arms, and the drawn arms with them.
  proto::Appearance dark{.body = proto::Body::Male, .drawnArms = 1};
  for (const auto &part : sim::StockLook(proto::Body::Male))
    dark.look.push_back(sim::KeyOf(part));
  CHECK(sim::Reskin(dark.look, "no_such_skin") == 0);
  CHECK(sim::Reskin(dark.look, "05_bl_espresso") == 3);
  CHECK(sim::BrandArms(dark)[0] != arms(proto::Body::Male, "mantis")[0]);
  // A glamdoc's style changes a V's arms alone, on the body it is on.
  proto::Appearance fists{.body = proto::Body::Female};
  for (const auto &part : sim::StockLook(proto::Body::Female))
    fists.look.push_back(sim::KeyOf(part));
  const auto swap = puppets::ArmsAlone(fists.look, sim::StyledFists(fists).look);
  REQUIRE(swap);
  CHECK(swap->off.size() == 1);
  CHECK(swap->on.size() == 1);
  // The shoes off: one piece less, with its hint.
  const auto bare = sim::Barefoot(look);
  CHECK(bare.items.size() == look.items.size() - 1);
  CHECK(bare.hints.size() == bare.items.size());
  CHECK(sim::ClothesNames(bare).find("Shoes") == std::string::npos);
  CHECK(sim::ClothesNames(bare).find("Boots") == std::string::npos);
  // Another jacket: one piece differs. Another outfit: every one does.
  const auto differ = [&](const proto::Appearance &other) {
    REQUIRE(other.items.size() == look.items.size());
    std::size_t n = 0;
    for (std::size_t i = 0; i < look.items.size(); ++i)
      n += other.items[i] != look.items[i] ? 1 : 0;
    return n;
  };
  const auto jacket = sim::OtherClothes(look, false);
  CHECK(differ(jacket) == 1);
  CHECK(jacket.look == look.look);
  CHECK(differ(sim::OtherClothes(look, true)) == look.items.size());
  CHECK(sim::ClothesNames(look) != sim::ClothesNames(jacket));
  CHECK(sim::ClothesNames(look).find("Items.") == 0);
  std::filesystem::remove_all(dir);
}

// The mock's own V of each body, as the game's creator starts one: whole,
// and nothing of the other's (partner-woman; a man's head on a woman's body,
// soak-guest 2026-12-22).
TEST_CASE("sim look: a woman's V and a man's share no part") {
  const auto woman = sim::StockLook(proto::Body::Female);
  const auto man = sim::StockLook(proto::Body::Male);
  CHECK(woman.size() == 16);
  CHECK(man.size() == 13);
  for (const auto &hers : woman) {
    CAPTURE(hers.appearance);
    CHECK(hers.appearance.find("pma") == std::string_view::npos);
    CHECK(hers.resource.find("pma") == std::string_view::npos);
    for (const auto &his : man)
      CHECK(sim::KeyOf(hers) != sim::KeyOf(his));
  }
  for (const auto &his : man) {
    CHECK(his.appearance.find("pwa") == std::string_view::npos);
    CHECK(his.appearance.find("female") == std::string_view::npos);
  }
  // The head, the body and the arms, each of its own.
  for (const std::string_view part : {"h0_000_pwa", "t0_000_pwa", "a0_000_pwa"})
    CHECK(std::ranges::any_of(woman,
                              [&](const auto &hers) { return hers.appearance.starts_with(part); }));
  // The game's own hashes: the face rig's key, as a real man's V sent it.
  CHECK(sim::KeyOf(man[2]) == proto::AppearanceKey{0xc2c5694529df1f96ull, 0x187347ae5788bac0ull});
}

TEST_CASE("sim look: a shape by the creator's sliders") {
  std::string error;
  const auto one = sim::ShapeOf(proto::Body::Female, "eyes=1,breast=1", error);
  REQUIRE(one);
  // (The game's own names and hashes: "eyes", "h011".)
  CHECK(*one == std::vector<proto::ShapePart>{{0xef907f6092ccf1abull, 0xd787d2cd653b46b7ull}});
  CHECK(sim::ShapeOf(proto::Body::Female, "creator", error)->size() == 8);
  CHECK(sim::ShapeOf(proto::Body::Male, "creator", error)->size() == 4);
  CHECK(sim::ShapeOf(proto::Body::Male, "", error)->empty());
  CHECK_FALSE(sim::ShapeOf(proto::Body::Male, "breast=2", error));
  CHECK_FALSE(sim::ShapeOf(proto::Body::Male, "eyes=21", error));
  CHECK_FALSE(sim::ShapeOf(proto::Body::Female, "chin=2", error));
}

TEST_CASE("sim look: the keys of the body asked for, never the other's") {
  const auto dir = std::filesystem::temp_directory_path() /
                   std::format("tandem-looks-test-{}", std::random_device{}());
  std::filesystem::create_directories(dir);
  std::ofstream(sim::LookKeysFile(dir, proto::Body::Male)) << "0000000000000001 0000000000000002\n";
  // A directory of the caller's own: what it holds, else none.
  CHECK(sim::LookKeysOf(dir.string(), proto::Body::Female).empty());
  CHECK(sim::LookKeysOf(dir.string(), proto::Body::Male).size() == 1);
  std::filesystem::remove_all(dir);
  // None said: a whole look, either body's.
  CHECK(sim::LookKeysOf("", proto::Body::Female).size() >= 10);
  CHECK(sim::LookKeysOf("", proto::Body::Male).size() >= 10);
}

// time-tutorial 2026-12-25: the World kept for the join, 9 s old, then the
// host's own 1.04 s later read as a clock at 78 times real time.
TEST_CASE("sim: the host's pace is not measured from the World kept for a join") {
  tandem::sim::HostPace pace;
  CHECK_FALSE(pace.Heard(1000, 50.0));
  CHECK_FALSE(pace.Heard(1081, 51.04));
  const auto measured = pace.Heard(1162, 61.04);
  REQUIRE(measured);
  CHECK(measured->gameSeconds == 81);
  CHECK(measured->Rate() == doctest::Approx(8.1));
  // Two in a row (the weather changed): no measure, the next from the last.
  CHECK_FALSE(pace.Heard(1166, 61.5));
  CHECK(pace.Heard(1247, 71.5)->Rate() == doctest::Approx(8.1));
}
