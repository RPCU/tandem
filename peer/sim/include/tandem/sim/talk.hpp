#pragma once

// A simulated game's minor conversations (docs/architecture/scene-replay.md
// §14, "Listen in when near"; sim.md, "Conversations"): now and then its V
// talks with an NPC beside it (ours or another game's proxy), a scene its
// game plays and says as listen::Stage does in the plugin (ListenScene on
// each change and every 2 s, a ListenLine for each line and its cut, the
// actors' bodies as ActorPose, which the endpoint sends as ListenPose). One
// in four is a romance: private, never announced. What another game's V
// hears of it (it comes near mid-scene, walks off) is the host's audience.

#include "tandem/listen.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/sim/scene.hpp"

#include <cstdint>
#include <optional>
#include <string_view>
#include <vector>

namespace tandem::sim {
class Talk {
public:
  struct Config {
    float pace{1.f};
  };
  Talk(Config config, Random random, Coverage *coverage);

  // One frame: `self` our V, `hostNowUs` the session's clock; `free`: our V
  // may start one (up, in the city, on foot, no story scene of ours on).
  void Tick(std::uint64_t nowUs, std::uint64_t hostNowUs, const Scene &scene,
            const SeenPlayer &self, bool free, Outbox &out);
  // What the session tells this game: another's scene heard, or its line.
  void On(const SessionEvent &event);
  // A new session: our scene ended with the old one, unsaid.
  void Rejoined();

  // Our scene as we last said it (nullopt: none, or a private one).
  std::optional<proto::ListenScene> Said() const;
  // A romance of ours is on: nobody may hear anything of it.
  bool Private() const { return m_private; }
  // When our scene began (0: none on).
  std::uint64_t StartedUs() const { return m_startUs; }

private:
  void End(std::uint64_t hostNowUs, Outbox &out);
  void Hit(std::string_view feature) {
    if (m_coverage)
      m_coverage->Hit(feature);
  }

  Config m_config;
  Random m_random;
  Coverage *m_coverage{};
  listen::Stage m_stage;
  std::uint64_t m_nextUs{}, m_startUs{}, m_endUs{}, m_nextSampleUs{}, m_nextLineUs{},
      m_nextPoseUs{};
  std::uint64_t m_sceneHash{}, m_lineSeq{}, m_pickAtUs{};
  std::int32_t m_hub{};             // our hubs' count (a pick's line id names it)
  std::vector<proto::NpcId> m_cast; // the NPCs we talk with
  bool m_private{}, m_held{}, m_ownLine{};
  struct Spoken {
    std::uint64_t line{}, endUs{};
    bool cut{};
  };
  std::vector<Spoken> m_spoken;
};
} // namespace tandem::sim
