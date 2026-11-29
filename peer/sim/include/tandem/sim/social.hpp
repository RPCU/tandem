#pragma once

// What a simulated game says about its V besides its body, its goals and its
// fights (docs/architecture/sim.md, "Beyond the body"), and how it answers
// the others' word of the same kind: its level and its car's lending and
// paint, what it runs without, its party HUD (Presence), the cues and hits
// its puppet shows (Cue, HitTaken, StatusVisuals), its throws, its blocks,
// its wanted level, the comms (pings, tags, its link and waypoint), time
// skips and trades. As host also the session's rules.
//
// It reads the simulated V (player.hpp) and what it just wrote (Saw), and
// writes protocol messages to an Outbox, as the other models do.

#include "tandem/sim/coverage.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/sim/persona.hpp"
#include "tandem/sim/scene.hpp"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace tandem::sim {
class SimV;

class Social {
public:
  struct Config {
    bool host{};
    float pace{1.f};
    std::uint64_t car{}; // our car's record (its paint)
  };
  Social(const Persona &persona, Config config, Random random, Coverage *coverage);

  // One frame, after the V's: what changed about our V goes out.
  void Tick(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out);
  // What our models just wrote (our V's shots, its grenade, its camo...):
  // the cues, throws and visuals that go with them.
  void Saw(const Outbox &written, std::uint64_t nowUs, const Scene &scene, const SimV &v,
           Outbox &out);
  // What the session tells this game.
  void On(const SessionEvent &event, std::uint64_t nowUs, const Scene &scene, const SimV &v,
          Outbox &out);
  // One of our own world's NPCs hit our V (host: never a message), or our
  // own V's crime in our own world (host).
  void HitBy(const proto::PlayerHit &hit, const Scene &scene, const SimV &v, Outbox &out);
  void OwnCrime(const proto::Crime &crime, std::uint64_t nowUs, Outbox &out);
  // A new session: the old one's requests and tables are gone; what our
  // game keeps (its level, lending, paint, link) is said again (Introduce).
  void Rejoined();
  void Introduce(Outbox &out) const;
  // Host: the session's rules (tandem.ini), said once at the start.
  const proto::Rules &Rules() const { return m_rules; }
  // A time skip the host's clock took (TimeSkipResult Applied), to apply once.
  std::optional<std::int32_t> TakeSkip();
  // Host: our world's clock (a guest hears the host's World).
  void Clock(std::int32_t gameSeconds) { m_clock = gameSeconds; }
  // Our V's wanted level now (0: none).
  std::uint8_t HeatStage() const { return m_heat; }

private:
  void Hit(std::string_view feature) {
    if (m_coverage)
      m_coverage->Hit(feature);
  }
  std::uint64_t Seconds(float low, float high);
  void SayPresence(std::uint64_t nowUs, const SimV &v, Outbox &out);
  void Comms(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out);
  void Skips(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out);
  void Trades(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out);
  void Heat(std::uint64_t nowUs, Outbox &out);
  void Throws(std::uint64_t nowUs, Outbox &out);
  void Offer(proto::TradeId id, Outbox &out);

  const Persona &m_persona;
  Config m_config;
  Random m_random;
  Coverage *m_coverage{};
  proto::Rules m_rules;
  std::uint8_t m_level{};
  proto::Lend m_lend{};
  std::optional<proto::Degraded> m_degraded;
  proto::CarPaint m_paint;
  bool m_painted{};
  // Party HUD as last said.
  std::optional<proto::Presence> m_presence;
  std::uint64_t m_nextPresenceUs{}, m_nextLevelUs{}, m_nextSkipUs{}, m_nextTradeUs{};
  std::uint64_t m_lastHurtUs{};
  std::vector<std::uint64_t> m_visuals;
  // Comms: our pings (by id, what they name), our tags, our waypoint.
  std::uint32_t m_marks{};
  std::map<std::uint32_t, proto::TargetRef> m_shown;
  std::optional<proto::NpcId> m_tagged;
  bool m_waypoint{};
  Goal m_lastGoal{Goal::Count};
  std::optional<proto::Link> m_link;
  std::set<proto::PlayerId> m_declined;
  // Our wanted level: its stage, its state, when it last changed.
  std::uint8_t m_heat{};
  proto::HeatState m_heatState{};
  std::uint64_t m_heatUs{};
  // Throws in flight: what, where to, when they end.
  struct Flight {
    std::uint32_t id{};
    proto::ThrowKind kind{};
    proto::Vec3 from, to;
    std::uint64_t startUs{}, endUs{}, nextPathUs{}, goneUs{};
    bool ended{};
  };
  std::vector<Flight> m_flights;
  std::uint32_t m_throws{};
  std::uint64_t m_nextKnifeUs{};
  // Time skips: ours open (its number), those we were asked (asker, request,
  // when we answer), the host's clock as last heard, one to apply.
  std::uint32_t m_skips{};
  std::optional<std::uint32_t> m_skipOpen;
  std::uint64_t m_skipOpenUs{};
  struct Asked {
    proto::TimeSkip skip;
    std::uint64_t answerUs{};
  };
  std::vector<Asked> m_skipAsked;
  std::int32_t m_clock{};
  std::optional<std::int32_t> m_skipTo;
  // Trades: ours asked or open (id, the other party, our revision, theirs
  // heard, confirmed), commits applied.
  struct Deal {
    proto::TradeId id{};
    proto::PlayerId other{};
    bool open{}, mineSaid{}, confirmed{};
    std::uint32_t mine{}, theirs{};
    std::uint64_t answerUs{}, sinceUs{};
    bool asked{}; // asked of us (ours to accept)
  };
  std::map<proto::TradeId, Deal> m_deals;
  std::set<proto::TradeId> m_applied;
  std::uint32_t m_tradeCount{};
  // Quest objects of the host's we asked to use (their count), our story gates.
  std::uint32_t m_interacts{};
  // The field's devices (devices.md): its door as the session has it (the
  // host's record, the revision we saw), the windows broken, whether the
  // host's turret sees our V (guest) or whom it aims at (host).
  void Devices(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out);
  proto::DeviceState m_door;
  bool m_doorAsked{}, m_turretSeen{};
  std::set<std::uint64_t> m_broken;
  proto::PlayerId m_turretAim{};
  std::uint64_t m_nextTurretUs{};
  std::uint8_t m_gates{};
};
} // namespace tandem::sim
