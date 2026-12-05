#include "tandem/sim/talk.hpp"

#include "tandem/pose.hpp"

#include <algorithm>
#include <cmath>
#include <format>

namespace tandem::sim {
namespace p = proto;

namespace {
constexpr std::uint8_t kLineRegular = 1; // scnDialogLineType
constexpr const char *kTexts[] = {
    "Got anything new in stock?",     "Prices went up again, huh.",
    "Heard about the Tyger Claws?",   "Come back when you've got eddies.",
    "Best noodles in Kabuki, choom.", "That's the last one I've got."};
} // namespace

Talk::Talk(Config config, Random random, Coverage *coverage)
    : m_config(config), m_random(random), m_coverage(coverage) {
  if (m_coverage)
    for (const char *feature : {"listen.minor", "listen.private", "listen.line", "listen.cut",
                                "listen.held", "listen.pick-silent", "listen.pick-spoken",
                                "listen.pose", "listen.face", "listen.heard", "listen.heard-line"})
      m_coverage->Declare(feature);
}

std::optional<p::ListenScene> Talk::Said() const {
  if (!m_stage.On())
    return std::nullopt;
  return m_stage.State();
}

void Talk::Rejoined() {
  m_stage = {};
  m_startUs = 0;
  m_private = false;
  m_cast.clear();
  m_spoken.clear();
}

void Talk::On(const SessionEvent &event) {
  if (const auto *heard = std::get_if<events::Listened>(&event)) {
    if (const auto *scene = std::get_if<p::ListenScene>(&heard->message); scene && scene->scene)
      Hit("listen.heard");
    if (std::holds_alternative<p::ListenLine>(heard->message))
      Hit("listen.heard-line");
  }
}

void Talk::End(std::uint64_t hostNowUs, Outbox &out) {
  if (!m_private)
    for (auto &said : m_stage.Update({.scene = 0}, hostNowUs))
      out.push_back({std::move(said)});
  m_startUs = 0;
  m_private = false;
  m_cast.clear();
  m_spoken.clear();
  m_nextUs = m_endUs + static_cast<std::uint64_t>(m_random.Between(20.f, 50.f) /
                                                  std::max(m_config.pace, 0.25f) * 1e6f);
}

void Talk::Tick(std::uint64_t nowUs, std::uint64_t hostNowUs, const Scene &scene,
                const SeenPlayer &self, bool free, Outbox &out) {
  if (m_nextUs == 0)
    m_nextUs = nowUs + static_cast<std::uint64_t>(m_random.Between(5.f, 30.f) /
                                                  std::max(m_config.pace, 0.25f) * 1e6f);
  const auto near = [&](const SeenNpc &npc) {
    return npc.live && !npc.body && Distance(npc.position, self.position) < 10.f;
  };
  if (m_startUs == 0) {
    // Sooner while the partner is far off: it may come near mid-scene.
    const auto *partner = scene.Partner();
    const bool far = partner && Distance(partner->position, self.position) > 55.f;
    if (!free || nowUs + (far ? 15'000'000 : 0) < m_nextUs)
      return;
    // Someone beside our V to talk with (a vendor, a passer-by): ours, or
    // another game's NPC we show.
    m_cast.clear();
    for (const auto &[id, npc] : scene.npcs)
      if (near(npc) && npc.detected == 0 && m_cast.size() < 2)
        m_cast.push_back(id);
    if (m_cast.empty()) {
      m_nextUs = nowUs + 3'000'000;
      return;
    }
    m_startUs = nowUs;
    m_endUs = nowUs + static_cast<std::uint64_t>(m_random.Between(15.f, 45.f) * 1e6f);
    m_private = m_random.Chance(0.25);
    m_held = false;
    m_sceneHash = CName(std::format("talk_{}", m_random.Next() % 1000));
    m_nextSampleUs = m_nextLineUs = m_nextPoseUs = nowUs;
    Hit(m_private ? "listen.private" : "listen.minor");
  }
  // Over: its time ran out, our V left it, or its NPCs are gone.
  std::erase_if(m_cast, [&](p::NpcId npc) {
    const auto it = scene.npcs.find(npc);
    return it == scene.npcs.end() || !it->second.live ||
           Distance(it->second.position, self.position) > listen::kActorMetres;
  });
  if (nowUs >= m_endUs || !free || m_cast.empty()) {
    m_endUs = std::min(m_endUs, nowUs);
    End(hostNowUs, out);
    return;
  }
  if (m_private)
    return; // a romance: our game plays it, and says nothing of it
  // What our game samples, four times a second; the stage says what changed.
  if (nowUs >= m_nextSampleUs) {
    m_nextSampleUs = nowUs + 250'000;
    // A choice hub holds it now and then: the owner picks after a moment,
    // a silent option (said as its V's line once listen::kPickWaitUs went
    // by with none) or one its V speaks.
    if (!m_held && m_random.Chance(0.03)) {
      m_held = true;
      ++m_hub;
      m_pickAtUs = nowUs + static_cast<std::uint64_t>(m_random.Between(1.f, 3.f) * 1e6f);
      Hit("listen.held");
    } else if (m_held && nowUs >= m_pickAtUs) {
      m_held = false;
      const bool spoken = m_random.Chance(0.5);
      if (m_stage.Pick(m_hub, static_cast<std::int32_t>(m_random.Index(3)),
                       spoken ? "Sure, I'll take it." : "[Leave]", "V", self.id, hostNowUs) &&
          spoken) {
        // Our V's line comes next: the pick, spoken.
        m_nextLineUs = nowUs;
        m_ownLine = false;
      }
    }
    listen::Sample sample{.scene = m_sceneHash, .held = m_held, .own = self.position};
    for (const auto npc : m_cast)
      sample.actors.push_back(
          {.npc = npc, .position = scene.npcs.at(npc).position, .flags = p::kActorPosed});
    for (auto &said : m_stage.Update(sample, hostNowUs))
      out.push_back({std::move(said)});
  }
  if (!m_stage.On())
    return;
  if (const auto pick = m_stage.Due(hostNowUs)) {
    out.push_back({*pick});
    Hit("listen.pick-silent");
  }
  if (m_stage.TakePickSpoken())
    Hit("listen.pick-spoken");
  // Its lines, by the NPC or our V in turn; now and then one is cut.
  std::erase_if(m_spoken, [&](const Spoken &spoken) {
    if (nowUs < spoken.endUs)
      return false;
    if (const auto hide = m_stage.Hide(spoken.line, hostNowUs)) {
      out.push_back({*hide});
      Hit("listen.cut");
    }
    return true;
  });
  if (nowUs >= m_nextLineUs && !m_held) {
    const float seconds = m_random.Between(1.5f, 3.5f);
    m_nextLineUs = nowUs + static_cast<std::uint64_t>((seconds + 0.5f) * 1e6f);
    m_ownLine = !m_ownLine;
    const auto speaker = m_ownLine ? p::NpcId{0} : m_cast[m_random.Index(m_cast.size())];
    const auto line = 0x7A1C'0000ull + ++m_lineSeq;
    if (const auto said = m_stage.Line(line, speaker, m_ownLine ? self.id : p::kNoPlayer, seconds,
                                       kLineRegular, m_ownLine ? "V" : "Vendor",
                                       kTexts[m_random.Index(std::size(kTexts))], hostNowUs)) {
      out.push_back({*said});
      Hit("listen.line");
      // Its subtitle goes at its end, or before it now and then (a cut).
      const bool cut = m_random.Chance(0.15);
      m_spoken.push_back({.line = line,
                          .endUs = nowUs + static_cast<std::uint64_t>(
                                               (cut ? seconds * 0.5f : seconds + 0.1f) * 1e6f),
                          .cut = cut});
    }
  }
  // The actors' bodies, ten times a second (the endpoint sends them only
  // while another V is near).
  if (nowUs >= m_nextPoseUs) {
    m_nextPoseUs = nowUs + 100'000;
    const float t = static_cast<float>(nowUs % 4'000'000) / 1e6f;
    // (Only its cast as the stage said it: an actor's body is the scene's.)
    for (const auto &actor : m_stage.State().actors) {
      const auto npc = actor.npc;
      pose::Pose body;
      for (auto &bone : body.local)
        bone = {0.f, 0.f, 0.f, 1.f};
      if (const int arm = pose::BoneIndex("LeftArm"); arm >= 0) {
        const float angle = 0.3f * std::sin(t * 3.f + static_cast<float>(npc));
        body.local[static_cast<std::size_t>(arm)] = {std::sin(angle / 2.f), 0.f, 0.f,
                                                     std::cos(angle / 2.f)};
      }
      body.hips = {0.f, 0.f, 1.f};
      out.push_back({pose::ForActor(npc, pose::Pack(body))});
      Hit("listen.pose");
    }
  }
}
} // namespace tandem::sim
