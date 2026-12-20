#include "tandem/sim/story.hpp"

#include "tandem/hostworld.hpp"
#include "tandem/pose.hpp"
#include "tandem/sim/names.hpp"

#include <algorithm>
#include <cmath>
#include <format>
#include <fstream>
#include <sstream>

namespace tandem::sim {
namespace {
namespace p = proto;

std::uint32_t Hash32(const std::string &text) {
  return static_cast<std::uint32_t>(std::stoul(text, nullptr, 0));
}

constexpr const char *kDefaultStory = R"(# The sim's own quest: every story message once.
0 snapshot 1000001:2 1000002:2 1000003:3
1 tracked 1000002
2 hostworld 3
2 hostnodes 4
3 progress 12 ep1
3 journal 1000004 2 notify
4 objectives 2
5 call judy 1
5 await answer 8
6 call judy 2
7 line 2 Judy Hey, V. Got a minute?
10 line 1 host Sure, what's up?
12 hub 501 Judy|Tell me more.|Not now.
12 await suggest 6
13 pick 501 auto
14 hub 501
15 hide
15 call judy 3
16 hostworld 6
16 hostnodes 8
17 tier 4
17 effect BaseStatusEffect.JohnnySicknessLow on
22 effect BaseStatusEffect.JohnnySicknessLow off
22 tier 1
24 private on
29 private off
30 scene 0x5CE1A0001 4
30 restrict on
30 scenesection 0x5EC7100001
31 cinematic 5
32 sceneprop Items.Preset_Lexington_Default
32 sceneline 0x9001
32 scenegrip
32 scenelook out 0.5
33 sceneplace 0xBEEF0001
35 sceneline 0x9002
35 scenesection 0x5EC7100002
35 scenelook in 0.5
36 sceneprop off
36 sceneplace off
37 scene end
37 restrict off
37 reward QuestRewards.MinigameMoney 1000002
38 journal 1000002 3 notify
38 objectives 3
38 unlock Vehicle.v_sport2_quadra_type66_player 1000002
39 text 0x7E000001 0x7E000002 0x7E000003
40 replacer on
40 prefabs on
44 replacer off
45 prefabs off
46 world braindance moved settled
54 world city
56 noreturn checkpoint
70 loop 30
)";
} // namespace

std::vector<StoryStep> ParseStory(std::istream &in, const std::string &name, std::string &error) {
  std::vector<StoryStep> steps;
  std::string line;
  for (int number = 1; std::getline(in, line); ++number) {
    if (line.empty() || line[0] == '#')
      continue;
    std::istringstream words(line);
    StoryStep step;
    if (!(words >> step.at >> step.verb)) {
      error = std::format("{}:{}: expected SECONDS VERB", name, number);
      return {};
    }
    std::getline(words, step.rest);
    if (const auto first = step.rest.find_first_not_of(' '); first != std::string::npos)
      step.rest = step.rest.substr(first);
    std::istringstream rest(step.rest);
    for (std::string word; rest >> word;)
      step.args.push_back(word);
    steps.push_back(std::move(step));
  }
  return steps;
}

std::vector<StoryStep> LoadStory(const std::string &path, std::string &error) {
  std::ifstream in(path);
  if (!in) {
    error = std::format("cannot read {}", path);
    return {};
  }
  return ParseStory(in, path, error);
}

std::vector<StoryStep> DefaultStory() {
  std::istringstream in(kDefaultStory);
  std::string error;
  return ParseStory(in, "the default story", error);
}

p::Place PlaceNamed(const std::string &name) {
  if (name == "cyberspace")
    return p::Place::Cyberspace;
  if (name == "braindance")
    return p::Place::Braindance;
  if (name == "johnny")
    return p::Place::Johnny;
  if (name == "other")
    return p::Place::Other;
  return p::Place::City;
}

std::optional<p::Message> StoryMessage(const StoryStep &step, std::uint64_t &lastLine,
                                       p::PlayerId host) {
  const auto &a = step.args;
  try {
    if (step.verb == "snapshot") {
      p::Journal journal{.snapshot = true};
      for (const auto &pair : a) {
        const auto colon = pair.find(':');
        journal.entries.push_back({Hash32(pair.substr(0, colon)),
                                   static_cast<std::uint8_t>(std::stoi(pair.substr(colon + 1))),
                                   0});
      }
      return journal;
    }
    if (step.verb == "journal" && a.size() >= 2)
      return p::Journal{.entries = {{Hash32(a[0]), static_cast<std::uint8_t>(std::stoi(a[1])),
                                     static_cast<std::uint8_t>(a.size() > 2)}}};
    if (step.verb == "tracked" && !a.empty())
      return p::Tracked{Hash32(a[0])};
    if (step.verb == "call" && a.size() >= 2)
      return p::PhoneCall{.contact = CName(a[0]),
                          .phase = static_cast<std::uint8_t>(std::stoi(a[1])),
                          .mode = 1,
                          .flags = p::kCallRejectable | p::kCallShowAvatar};
    if (step.verb == "line" && a.size() >= 3) {
      p::Subtitle line{
          .line = ++lastLine, .type = static_cast<std::uint8_t>(std::stoi(a[0])), .duration = 4.f};
      if (a[1] == "host")
        line.speakerPlayer = host;
      else
        line.speakerName = a[1];
      const auto text = step.rest.find(a[1]);
      line.text = step.rest.substr(text + a[1].size() + 1);
      return line;
    }
    if (step.verb == "hide")
      return p::Subtitle{.line = lastLine, .flags = p::kLineHide};
    if (step.verb == "hub" && !a.empty()) {
      p::ChoiceHub hub{.hub = std::stoi(a[0])};
      const auto rest = step.rest.substr(step.rest.find(a[0]) + a[0].size());
      if (const auto bar = rest.find('|'); bar != std::string::npos) {
        hub.title = rest.substr(rest.find_first_not_of(' '), bar - rest.find_first_not_of(' '));
        std::size_t start = bar + 1;
        for (;;) {
          const auto next = rest.find('|', start);
          hub.options.push_back({rest.substr(start, next - start), 0});
          if (next == std::string::npos)
            break;
          start = next + 1;
        }
      }
      return hub;
    }
    if (step.verb == "pick" && a.size() >= 2)
      return p::ChoiceCursor{.hub = std::stoi(a[0]),
                             .index = static_cast<std::int8_t>(std::stoi(a[1])),
                             .kind = p::kCursorPicked};
    if (step.verb == "tier" && !a.empty())
      return p::StoryState{.tier = static_cast<std::uint8_t>(std::stoi(a[0]))};
    if (step.verb == "private" && !a.empty())
      return p::StoryState{.tier = static_cast<std::uint8_t>(a[0] == "on" ? 3 : 1),
                           .flags = a[0] == "on" ? p::kStoryPrivate : std::uint8_t{0}};
    if (step.verb == "replacer" && !a.empty())
      return p::StoryState{.tier = 1, .flags = a[0] == "on" ? p::kStoryReplacer : std::uint8_t{0}};
    if (step.verb == "effect" && a.size() >= 2)
      return p::StoryEffect{.effect = TweakDBID(a[0]), .applied = a[1] == "on"};
    if (step.verb == "world" && !a.empty()) {
      p::Elsewhere away{.place = PlaceNamed(a[0])};
      for (std::size_t i = 1; i < a.size(); ++i) {
        if (a[i] == "moved")
          away.flags |= p::kElsewhereMoved;
        else if (a[i] == "settled")
          away.flags |= p::kElsewhereSettled;
      }
      return away;
    }
    if (step.verb == "reward" && !a.empty())
      return p::QuestReward{.reward = TweakDBID(a[0]), .quest = a.size() > 1 ? Hash32(a[1]) : 0};
    if (step.verb == "unlock" && !a.empty())
      return p::VehicleUnlock{.vehicle = TweakDBID(a[0]), .quest = a.size() > 1 ? Hash32(a[1]) : 0};
    // The gameplay restrictions a quest puts on the host's V (sorted).
    if (step.verb == "restrict" && !a.empty()) {
      p::StoryRestrictions restrictions;
      if (a[0] == "on")
        restrictions.effects = {TweakDBID("GameplayRestriction.NoCombat"),
                                TweakDBID("GameplayRestriction.NoSprint")};
      std::ranges::sort(restrictions.effects);
      return restrictions;
    }
    // The quest prefabs its phase streamed in (sorted).
    if (step.verb == "prefabs" && !a.empty()) {
      p::WorldPrefabs prefabs;
      if (a[0] == "on")
        prefabs.prefabs = {0x3A11'0000'0000'0001ull, 0x3A11'0000'0000'0002ull};
      return prefabs;
    }
    // The host's world (story-coop.md): its story's facts and journal
    // entries by catalogue index, the whole state each time (the first N of
    // each), and the world nodes and variants its facts show or hide.
    if (step.verb == "hostworld" && !a.empty()) {
      p::HostWorld world{.catalogue = hostworld::CatalogueHash()};
      const auto count = static_cast<std::size_t>(std::stoul(a[0]));
      const auto entries = hostworld::Entries();
      for (std::size_t i = 0; i < count && i < hostworld::Facts().size(); ++i)
        world.facts.push_back({.index = static_cast<std::uint16_t>(i),
                               .value = static_cast<std::int32_t>(1 + i % 3)});
      for (std::size_t i = 0; i < count && i < entries.size(); ++i)
        world.entries.push_back(
            {.index = static_cast<std::uint16_t>(i),
             .phase = static_cast<std::uint8_t>(hostworld::PhasesOf(entries[i]).empty() ? 0 : 1)});
      return world;
    }
    if (step.verb == "hostnodes" && !a.empty()) {
      p::HostWorldNodes nodes{.catalogue = hostworld::CatalogueHash()};
      const auto count = static_cast<std::size_t>(std::stoul(a[0]));
      for (std::size_t i = 0; i < count && i < hostworld::Nodes().size(); ++i)
        nodes.nodes.push_back(
            {.index = static_cast<std::uint16_t>(i), .show = static_cast<std::uint8_t>(i % 2)});
      for (std::size_t i = 0; i < count && i < hostworld::Variants().size(); ++i)
        nodes.variants.push_back({.index = static_cast<std::uint16_t>(i), .show = 1});
      return nodes;
    }
    // A text in the phone's thread: its journal entry, notified, and the
    // choice entries its readers may answer with, active.
    if (step.verb == "text" && !a.empty()) {
      p::Journal text{.entries = {{Hash32(a[0]), 1, 1}}};
      for (std::size_t i = 1; i < a.size(); ++i)
        text.entries.push_back({Hash32(a[i]), 1, 0});
      return text;
    }
    // The host's objective counters ("2/5") and its tracked pin
    // (story-coop.md plan 5): the first N counters, each objective once.
    if (step.verb == "objectives" && !a.empty()) {
      p::QuestObjectives objectives;
      const auto count = std::min<std::size_t>(std::stoul(a[0]), p::kMaxObjectiveCounters);
      for (std::size_t i = 0; i < count; ++i)
        objectives.counters.push_back({.objective = 0x0B000001u + static_cast<std::uint32_t>(i),
                                       .value = static_cast<std::int32_t>(i + 1)});
      objectives.pins.push_back(
          {.objective = 0x0B000001u, .phase = 0x0B100001u, .position = {12.f, -4.f, 1.f}});
      return objectives;
    }
    // The host's story mark for a joiner's notes (quest-carryover.md A2).
    if (step.verb == "progress" && !a.empty()) {
      p::StoryProgress progress{.mainDone = static_cast<std::uint16_t>(std::stoul(a[0]))};
      for (std::size_t i = 1; i < a.size(); ++i) {
        if (a[i] == "ending")
          progress.flags |= p::kProgressEnding;
        else if (a[i] == "ep1")
          progress.flags |= p::kProgressEp1;
      }
      return progress;
    }
    // Past the point of no return (story-coop.md): what told the host's game.
    if (step.verb == "noreturn")
      return p::NoReturn{.how = !a.empty() && a[0] == "prompt" ? p::kNoReturnPrompt
                                                               : p::kNoReturnCheckpoint};
  } catch (const std::exception &) {
  }
  return std::nullopt;
}

StoryDirector::StoryDirector(std::vector<StoryStep> steps, Coverage *coverage, float pace)
    : m_steps(std::move(steps)), m_coverage(coverage), m_pace(std::max(pace, 0.05f)) {
  if (m_coverage)
    for (const char *feature :
         {"story.snapshot",    "story.journal",       "story.tracked",       "story.call",
          "story.line",        "story.hide",          "story.hub",           "story.pick",
          "story.tier",        "story.reward",        "story.effect",        "story.replacer",
          "story.private",     "story.world",         "story.await",         "story.cinematic",
          "story.loop",        "story.await-timeout", "story.call-answered", "story.hub-suggested",
          "story.text-reply",  "story.dial",          "story.reward-nobody", "story.reward-once",
          "story.scene",       "story.scene-end",     "story.scene-line",    "story.scene-prop",
          "story.scene-place", "story.restrict",      "story.prefabs",       "story.text",
          "story.unlock",      "story.actor-pose",    "story.camera",        "story.interact",
          "story.hostworld",   "story.hostnodes",     "story.noreturn",      "story.objectives",
          "story.progress",    "story.scene-section", "story.scene-grip",    "story.scene-look"})
      m_coverage->Declare(feature);
}

void StoryDirector::On(const SessionEvent &event) {
  const auto *story = std::get_if<events::Story>(&event);
  if (!story)
    return;
  if (const auto *action = std::get_if<p::PhoneAction>(&story->message)) {
    if (action->action == p::kPhoneDial) {
      Hit("story.dial");
    } else {
      m_answered = true;
      Hit("story.call-answered");
    }
  } else if (const auto *cursor = std::get_if<p::ChoiceCursor>(&story->message)) {
    if (cursor->kind == p::kCursorSuggest) {
      m_suggested = cursor->index;
      Hit("story.hub-suggested");
    }
  } else if (std::holds_alternative<p::PhoneReply>(story->message)) {
    Hit("story.text-reply");
  }
}

void StoryDirector::Tick(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self,
                         Outbox &out) {
  const double dt = m_lastUs == 0 ? 0. : static_cast<double>(nowUs - m_lastUs) / 1e6;
  m_lastUs = nowUs;
  // A story is told to someone: it waits while we are alone.
  if (scene.players.empty())
    return;
  if (m_cinemaUntilUs && nowUs >= *m_cinemaUntilUs) {
    m_cinemaUntilUs.reset();
    m_tier = 1;
    out.push_back({p::StoryState{.tier = 1}});
  }
  if (m_wait != Wait::None) {
    const bool came = m_wait == Wait::Answer ? m_answered : m_suggested.has_value();
    if (!came && nowUs < m_waitUntilUs)
      return; // the story's clock stands still
    if (!came)
      Hit("story.await-timeout");
    m_wait = Wait::None;
  }
  m_clock += dt * m_pace;
  if (m_next == m_steps.size() && m_restartUs && nowUs >= *m_restartUs) {
    m_restartUs.reset();
    m_next = 0;
    m_clock = 0.;
    ++m_laps;
  }
  while (m_next < m_steps.size() && m_steps[m_next].at <= m_clock && m_wait == Wait::None)
    Play(m_steps[m_next++], nowUs, scene, self, out);
  Streams(nowUs, scene, self, out);
}

void StoryDirector::Streams(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self,
                            Outbox &out) {
  // The camera of a cutscene (tier 5), twenty times a second.
  if (m_cinemaUntilUs && nowUs >= m_nextCameraUs) {
    m_nextCameraUs = nowUs + 50'000;
    const float t = static_cast<float>(nowUs % 10'000'000) / 1e6f;
    p::SceneCamera camera{
        .play = Play(),
        .position = self.position + p::Vec3{std::cos(t) * 3.f, std::sin(t) * 3.f, 1.7f},
        .fov = 55.f,
        .flags = static_cast<std::uint8_t>(m_cameraSeq++ == 0 ? p::kCameraCut : 0)};
    pose::PackQuat5(QuatOfYaw(t + kPi), camera.orientation.data());
    out.push_back({camera});
    Hit("story.camera");
  } else if (!m_cinemaUntilUs) {
    m_cameraSeq = 0;
  }
  if (!m_sceneOn)
    return;
  // An actor that fell or went is out of the cast.
  const auto before = m_cast.size();
  std::erase_if(m_cast, [&](p::NpcId npc) {
    const auto it = scene.npcs.find(npc);
    return it == scene.npcs.end() || !it->second.live;
  });
  if (m_cast.size() != before) {
    p::SceneCast cast{.play = m_play};
    for (const auto npc : m_cast)
      cast.actors.push_back({.npc = npc, .flags = p::kActorPosed});
    out.push_back({std::move(cast)});
  }
  // Each actor's body, ten times a second: a speaker's gestures.
  if (nowUs < m_nextPoseUs)
    return;
  m_nextPoseUs = nowUs + 100'000;
  const float t = static_cast<float>(nowUs % 4'000'000) / 1e6f;
  for (const auto npc : m_cast) {
    pose::Pose body;
    for (auto &bone : body.local)
      bone = {0.f, 0.f, 0.f, 1.f};
    if (const int arm = pose::BoneIndex("RightArm"); arm >= 0) {
      const float angle = 0.4f * std::sin(t * 2.f + static_cast<float>(npc));
      body.local[static_cast<std::size_t>(arm)] = {std::sin(angle / 2.f), 0.f, 0.f,
                                                   std::cos(angle / 2.f)};
    }
    body.hips = {0.f, 0.f, 1.f};
    out.push_back({pose::ForActor(npc, pose::Pack(body))});
    Hit("story.actor-pose");
  }
}

void StoryDirector::Play(const StoryStep &step, std::uint64_t nowUs, const Scene &scene,
                         const SeenPlayer &self, Outbox &out) {
  const auto &a = step.args;
  const auto seconds = [&](std::size_t index, double fallback) {
    try {
      return index < a.size() ? std::stod(a[index]) : fallback;
    } catch (const std::exception &) {
      return fallback;
    }
  };
  // The guests taking part: near our V now (story.hpp, "taking part").
  std::vector<p::PlayerId> near;
  for (const auto &[id, player] : scene.players)
    if (player.heard && Distance(player.position, self.position) <= story::kNearMetres)
      near.push_back(id);

  ++m_played;
  if (step.verb == "await" && !a.empty()) {
    m_wait = a[0] == "answer" ? Wait::Answer : Wait::Suggest;
    m_waitUntilUs = nowUs + static_cast<std::uint64_t>(seconds(1, 5.) / m_pace * 1e6);
    Hit("story.await");
    return;
  }
  if (step.verb == "cinematic") {
    m_tier = 5;
    m_cinemaUntilUs = nowUs + static_cast<std::uint64_t>(seconds(0, 5.) / m_pace * 1e6);
    out.push_back({p::StoryState{.tier = 5}});
    Hit("story.cinematic");
    return;
  }
  if (step.verb == "loop") {
    m_restartUs = nowUs + static_cast<std::uint64_t>(seconds(0, 30.) / m_pace * 1e6);
    Hit("story.loop");
    return;
  }
  // A scene of the host's story as its guests watch it (scene-replay.md):
  // where it plays, who acts in it (its NPCs near our V), their lines and
  // props, their bodies and faces streamed while it lasts.
  if (step.verb == "scene" && !a.empty()) {
    if (a[0] == "end") {
      if (!m_sceneOn)
        return;
      m_sceneOn = false;
      m_cast.clear();
      out.push_back({p::SceneState{}});
      Hit("story.scene-end");
      return;
    }
    m_sceneOn = true;
    ++m_play;
    m_props = 0;
    m_held.reset();
    m_placed.reset();
    m_cast.clear();
    // (Of our own world's: a scene's actors are the host's, pinned.)
    for (const auto &[id, npc] : scene.npcs)
      if (npc.live && npc.ours && m_cast.size() < 3 && Distance(npc.position, self.position) < 30.f)
        m_cast.push_back(id);
    out.push_back(
        {p::SceneState{.scene = std::stoull(a[0], nullptr, 0),
                       .play = m_play,
                       .startUs = net::NowUs(),
                       .tier = static_cast<std::uint8_t>(a.size() > 1 ? std::stoi(a[1]) : 3),
                       .flags = p::kSceneStaged,
                       .anchor = self.position,
                       .yaw = self.yaw,
                       .radius = 4.f}});
    p::SceneCast cast{.play = m_play};
    for (const auto npc : m_cast)
      cast.actors.push_back({.npc = npc, .flags = p::kActorPosed});
    out.push_back({std::move(cast)});
    Hit("story.scene");
    return;
  }
  if (step.verb == "sceneline" && !a.empty() && m_sceneOn) {
    p::SceneLine line{.play = m_play,
                      .line = std::stoull(a[0], nullptr, 0),
                      .startUs = net::NowUs(),
                      .duration = 3.f};
    if (!m_cast.empty())
      line.speaker = m_cast.front();
    else
      line.speakerPlayer = self.id;
    out.push_back({line});
    Hit("story.scene-line");
    return;
  }
  if (step.verb == "sceneprop" && !a.empty() && m_sceneOn) {
    if (a[0] == "off") {
      if (m_held)
        out.push_back({p::SceneProp{.play = m_play, .prop = *m_held, .flags = p::kPropGone}});
      m_held.reset();
      return;
    }
    m_held = ++m_props;
    p::SceneProp prop{.play = m_play, .prop = *m_held, .record = TweakDBID(a[0])};
    if (!m_cast.empty())
      prop.holder = m_cast.front();
    else
      prop.holderPlayer = self.id;
    out.push_back({prop});
    Hit("story.scene-prop");
    return;
  }
  // The scene's section and its clock, a held prop's grip, the quest's
  // fades on the watch camera (scene-replay.md, "Sections, grips, fades").
  if (step.verb == "scenesection" && !a.empty() && m_sceneOn) {
    out.push_back({p::SceneSection{
        .play = m_play, .section = std::stoull(a[0], nullptr, 0), .sinceUs = net::NowUs()}});
    Hit("story.scene-section");
    return;
  }
  if (step.verb == "scenegrip" && m_sceneOn && m_held) {
    out.push_back({p::SceneGrip{.play = m_play,
                                .prop = *m_held,
                                .offset = {0.04f, 0.02f, -0.01f},
                                .rotation = QuatOfYaw(0.3f)}});
    Hit("story.scene-grip");
    return;
  }
  if (step.verb == "scenelook" && !a.empty() && m_sceneOn) {
    out.push_back({p::SceneLook{.play = m_play,
                                .timeUs = net::NowUs(),
                                .fade = a[0] == "in" ? p::kFadeIn : p::kFadeOut,
                                .color = {0, 0, 0, 255},
                                .fadeSeconds = static_cast<float>(seconds(1, 0.5))}});
    Hit("story.scene-look");
    return;
  }
  if (step.verb == "sceneplace" && !a.empty() && m_sceneOn) {
    if (a[0] == "off") {
      if (m_placed)
        out.push_back({p::ScenePlace{.play = m_play, .prop = *m_placed, .flags = p::kPropGone}});
      m_placed.reset();
      return;
    }
    m_placed = ++m_props;
    out.push_back({p::ScenePlace{.play = m_play,
                                 .prop = *m_placed,
                                 .entity = std::stoull(a[0], nullptr, 0),
                                 .position = self.position + Forward(self.yaw) * 1.5f,
                                 .orientation = QuatOfYaw(self.yaw)}});
    Hit("story.scene-place");
    return;
  }
  auto resolved = step;
  if (step.verb == "pick" && a.size() >= 2 && a[1] == "auto")
    resolved.args[1] = std::to_string(m_suggested.value_or(0));
  auto message = StoryMessage(resolved, m_lastLine, self.id);
  if (!message) {
    ++m_notUnderstood;
    return;
  }
  // The point of no return is passed once: a replayed quest says nothing.
  if (std::holds_alternative<p::NoReturn>(*message) && m_laps > 0)
    return;
  Hit("story." + step.verb);
  if (const auto *journal = std::get_if<p::Journal>(&*message)) {
    if (!journal->snapshot && !journal->entries.empty())
      m_participation.Note(journal->entries.front().hash, near, nowUs);
  } else if (const auto *call = std::get_if<p::PhoneCall>(&*message)) {
    if (call->phase == 1)
      m_answered = false;
  } else if (const auto *hub = std::get_if<p::ChoiceHub>(&*message)) {
    if (!hub->options.empty())
      m_suggested.reset();
  } else if (const auto *state = std::get_if<p::StoryState>(&*message)) {
    m_tier = state->tier;
    m_private = state->flags & p::kStoryPrivate;
  } else if (auto *away = std::get_if<p::Elsewhere>(&*message)) {
    // Another world is our V's own state: its body stays where it stood.
    m_away = away->place != p::Place::City;
    away->anchor = self.position;
    away->yaw = self.yaw;
  } else if (auto *unlock = std::get_if<p::VehicleUnlock>(&*message)) {
    // A car for the garage: to the guests who took part, once.
    if (m_laps > 0)
      return;
    for (const auto player : near)
      out.push_back({*unlock, player});
    return;
  } else if (auto *reward = std::get_if<p::QuestReward>(&*message)) {
    // Paid once, to the guests who took part; a replayed quest pays nothing.
    if (m_laps > 0) {
      Hit("story.reward-once");
      return;
    }
    const auto award = m_participation.Attribute(nowUs, near);
    if (reward->quest == 0)
      reward->quest = award.quest;
    if (award.players.empty())
      Hit("story.reward-nobody");
    for (const auto player : award.players)
      out.push_back({*message, player});
    return;
  }
  out.push_back({std::move(*message)});
}
} // namespace tandem::sim
