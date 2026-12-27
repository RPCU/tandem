#pragma once

// A simulated game's world (docs/architecture/sim.md): the NPCs around its
// V with a small behaviour machine and its answers to what the other
// players ask of them, by the rules the real owner applies (combat.hpp
// StrikeLoss, timebubble.hpp, the refusals of scripts/tandem/Takedowns.reds);
// the host's also the time of day and the weather. Under per-player regions
// (regions.md) every game runs one: a guest's NPCs have ids of its own range,
// spawn where its game runs the area, and are handed over by the endpoint.
// It writes protocol messages; the endpoint keeps the session's record and
// the digests from them, so both always agree with what was sent.

#include "tandem/bosses.hpp"
#include "tandem/combat.hpp"
#include "tandem/presence.hpp"
#include "tandem/regions.hpp"
#include "tandem/sim/coverage.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/sim/scene.hpp"
#include "tandem/timebubble.hpp"

#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace tandem::sim {
enum class NpcKind : std::uint8_t { Ranged, Melee, Netrunner, Civilian };
enum class NpcMode : std::uint8_t {
  Idle,
  Patrol,
  Alerted, // heard or half-seen something: looking for it
  Combat,
  Cover,
  Staggered, // its guard was broken, or it was stunned
  Flee,
  Held,        // grappled, or in a takedown
  Unconscious, // a body, alive
  Dead,        // a body
};
const char *NameOf(NpcMode mode);

// One kind of NPC the world spawns.
struct NpcSpec {
  NpcKind kind{};
  std::string record; // TweakDB character record
  std::string weapon; // TweakDB item it holds ("": none)
  float health{100.f};
  float poise{100.f};
  // It carries a quest item: everyone gets one from its body (SharedItem).
  std::string questItem;
  // A boss (bosses.md): pinned to our game, its phases, weak spots and AI
  // events said to its proxies (BossState, NpcAnim aiEvent), its scripted
  // kill of a guest's V at its last phase (ScriptedKill).
  bool boss{};
};

// A body's rest as a real ragdoll's bodies lie (CorpsePose): a Tyger Claw's
// (Character.kab_tyger_claws_biker1_ranged1_saratoga_ma) 22 bodies, thrown
// and settled on instance a, 2026-11-28 (cm from the entity, quaternions ×
// 32767). A game lays a copy's ragdoll only from its own rig's body count.
std::vector<proto::RagdollBody> GangerRest();
// The rest said for a body of this record: the measured one when its rig's
// body count is known, none otherwise (its copies keep their own fall; a
// rest of another count is the game's `corpse pose` fallback, soak-guest
// 2026-12-02: 6 made-up bodies on every copy).
std::vector<proto::RagdollBody> RestOf(std::string_view record);
// The same by the record's id, of the default cast's.
std::vector<proto::RagdollBody> RestOf(std::uint64_t record);

struct SimNpc {
  proto::NpcId id{};
  NpcSpec spec;
  NpcMode mode{};
  proto::Vec3 position, home, goal;
  float yaw{};
  float health{}, poise{};
  float factor{1.f}; // its speed in a time bubble
  // Each player it is noticing (0..1), has detected, and last saw.
  std::map<proto::PlayerId, float> awareness;
  std::map<proto::PlayerId, std::uint64_t> seenUs;
  std::uint8_t detected{};
  proto::PlayerId target{};
  proto::PlayerId holder{};
  proto::NpcHoldKind hold{};
  proto::PlayerId killer{};
  // Status effects on it: the record, whose it is, when it ends.
  struct Effect {
    proto::PlayerId player{};
    std::uint64_t untilUs{};
  };
  std::map<std::uint64_t, Effect> effects;
  std::uint64_t modeUntilUs{}, nextShotUs{}, nextMeleeUs{}, nextCoverUs{}, nextHackUs{};
  std::uint64_t poiseBackUs{}, goneAtUs{}, heldSinceUs{};
  int burst{};
  bool body{};         // lying there (unconscious or dead)
  bool announced{};    // its NpcGone for being a body was sent
  bool wounded{};      // it lost a part (NpcWound): no rest is said for its body
  bool noPool{};       // taken down: its death spreads no blood pool (kGoneNoPool)
  proto::NpcAnim anim; // as last sent
  // A boss: the status effects its scripts read (its phase), each weak
  // spot's health (percent), the AI event its behaviour sent last and its
  // count, when it says its state again, whether its scripted kill came.
  std::vector<std::uint64_t> bossEffects;
  std::vector<std::uint8_t> spots;
  std::uint64_t aiEvent{}, nextAiUs{}, bossSaidUs{}, nextVoiceUs{};
  std::uint8_t aiSeq{};
  bool aiPulse{}; // its last AI event a pulse (bosses::PulseBook)
  int flares{};   // eye flares left in a pulse burst
  // Its fire at another game's NPC (a rival gang's, combat.md "Hits between
  // NPCs"): when next, how many shots left in the burst.
  std::uint64_t nextCrossUs{};
  int crossBurst{};
  int phase{};
  bool scriptedKill{};
  // Its records beyond the spawn (npcs.md): a placed NPC's entity, a
  // vendor's, the players its health is scaled for, when its body comes to
  // rest (CorpsePose; 0: said, or still alive).
  std::uint64_t entity{};
  bool vendor{};
  std::uint8_t scale{1};
  std::uint64_t restAtUs{};
  bool Alive() const { return !body; }
};

class HostWorld {
public:
  struct Config {
    std::size_t npcs{5}; // alive at a time
    float ring{16.f};    // spawned this far from the anchor, give or take
    float leash{130.f};  // an NPC farther than this from our V goes (regions::kLose)
    std::uint64_t corpseUs{40'000'000};
    std::uint64_t waveUs{12'000'000};    // a new group this long after the last fell
    std::uint64_t grappleUs{12'000'000}; // a grappled NPC breaks free after this
    std::uint64_t takedownUs{2'000'000};
    std::uint8_t difficulty{1}; // gameDifficulty (Hard)
    float clockScale{8.f};      // game seconds a second
    std::int32_t startTime{12 * 3600};
    std::uint64_t weatherUs{90'000'000};
    // The host's world: the session's clock, weather, difficulty and open
    // world are its word. A guest's: only its NPCs (ids of its own range).
    bool host{true};
    // The NPCs live around our own V (per-player regions: a host shares
    // what is around itself, with the guests linked to it); off, around the
    // partner's, and kept while anyone is near (before regions).
    bool aroundSelf{true};
    std::vector<NpcSpec> cast; // empty: DefaultCast()
    // A boss comes with a wave this often (0: never).
    double bossShare{0.5};
  };
  static std::vector<NpcSpec> DefaultCast();
  static NpcSpec Boss();

  HostWorld(Config config, Random random, Coverage *coverage);

  // One step: `self` is our own V as it stands (the scene holds the others).
  void Tick(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self, Outbox &out);

  // What players ask of our NPCs (a guest's, stamped; our own V's the same way).
  void OnStrike(const proto::NpcStrike &strike, std::uint64_t nowUs, Outbox &out);
  void OnEffect(const proto::NpcEffect &effect, std::uint64_t nowUs, Outbox &out);
  void OnHack(const proto::NpcHack &hack, std::uint64_t nowUs, Outbox &out);
  void OnAction(const proto::NpcAction &action, std::uint64_t nowUs, const Scene &scene,
                const SeenPlayer &self, Outbox &out);
  void OnNoise(const proto::Noise &noise, std::uint64_t nowUs, const Scene &scene,
               const SeenPlayer &self, Outbox &out);
  void OnShotHit(const proto::ShotHit &hit);
  // What a guest's game did to a proxy that the real NPC must answer
  // (npcs.md, "What a proxy cannot do"): its attack blocked or parried, a
  // netrunner's trace run to its end, a weak spot's share drained.
  void OnDefended(const proto::Defended &defended, std::uint64_t nowUs);
  // A V's car ran into one of our NPCs: knocked down and thrown (its strike
  // brings the damage), or killed at speed.
  void OnRam(const proto::NpcRam &ram, std::uint64_t nowUs, Outbox &out);
  void OnTraced(const proto::HackTraced &traced, std::uint64_t nowUs, Outbox &out);
  void OnHackDone(const proto::HackDone &done);
  // Another game's answer: how a body of ours we could not read lies there.
  void OnCorpseSeen(const proto::CorpseSeen &seen, std::uint64_t nowUs);
  void OnWeakSpot(const proto::WeakSpotHit &hit, std::uint64_t nowUs, Outbox &out);
  // The session's rules (enemy scaling) and level (each NPC's), a time skip
  // the session agreed to.
  void SetRules(const proto::Rules &rules) { m_rules = rules; }
  void SetLevel(std::uint8_t level) { m_level = level; }
  void SkipTo(std::int32_t gameSeconds);
  void OnPlayerLeft(proto::PlayerId player, std::uint64_t nowUs, Outbox &out);
  // The host freed another player's hold on an NPC of ours (that player
  // left, or a new game of it came back under its id): ours lets go too.
  void LetGo(proto::NpcId id, std::uint64_t nowUs);
  // Our world was rebuilt around our V (a fast travel): every NPC goes, and
  // new ones come where we are now.
  void Rebuild(std::uint64_t nowUs, Outbox &out);
  // Our session ended (a guest leaves, or its game was killed): what our
  // world ran was the session's, and goes without a word. The ids go on
  // counting (the plugin's counter lives as long as the game).
  void Forget();
  // Our game was killed: the next run's counter starts from nothing, as the
  // plugin's does in a new process; SeedIds at its Welcome puts it past the
  // ids the session's record held under our player id (Welcome::npcFloor).
  void NewRun() { m_nextNpc = 1; }
  void SeedIds(std::uint32_t floor) {
    m_nextNpc = regions::NextNpcCounter(regions::SeedCounter(m_nextNpc - 1, floor));
  }
  // Regions (regions.md): the endpoint asks us to hand an NPC of ours over
  // to `to` (true: `state` filled, it is no longer ours; false: we keep it,
  // held or a body); one we take over from another game, from its record;
  // one that is no longer ours (another runs it, or it left the record).
  bool Give(proto::NpcId npc, proto::PlayerId to, proto::NpcHandoverState &state);
  bool Runs(proto::NpcId npc) const { return m_npcs.contains(npc); }
  // A boss of ours is up, and one of them fights within a region's radius
  // of `at` (a guest holds its region while it fights one there: a gig
  // phase of its own world where its V stands, regions.md §9).
  bool BossUp() const;
  bool BossFights(const proto::Vec3 &at) const;
  void Adopt(const proto::NpcHandoverState &state, const proto::NpcSpawn &spawn,
             std::uint64_t nowUs);
  void Release(proto::NpcId npc);
  // One we took over that a V holds as the session's record has it (an heir
  // of an NPC mid-grapple: its holder's arms keep it).
  void Held(proto::NpcId npc, const proto::NpcHold &hold, std::uint64_t nowUs);

  // A hit one of our NPCs lands on our own V (never a message), and our
  // own V's crime its witnesses saw (our own prevention system's).
  std::function<void(const proto::PlayerHit &)> hitOwnV;
  std::function<void(const proto::Crime &)> crimeOwnV;

  const std::map<proto::NpcId, SimNpc> &Npcs() const { return m_npcs; }
  // Ours, as our own V sees them, beside the proxies of other games' the
  // scene keeps from the events (SeenNpc::ours).
  void Fill(Scene &scene) const;
  std::int32_t GameTime() const { return m_gameTime; }
  std::uint64_t Weather() const { return m_weather; }
  // The open-world activities our world has done (OpenWorldDone).
  const std::set<std::uint32_t> &OpenWorldDone() const { return m_done; }
  std::size_t Alive() const;
  // What must hold between this world and the session's record of it
  // (Endpoint::SharedNpcs, NpcHolds): "" when it does.
  std::string Check(const Endpoint &endpoint) const;

private:
  SimNpc *Find(proto::NpcId npc);
  void Spawn(std::uint64_t nowUs, const proto::Vec3 &anchor, Outbox &out, bool fighter, bool boss);
  void Clock(std::uint64_t nowUs, const Scene &scene, Outbox &out);
  void Think(SimNpc &npc, float dt, std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self,
             Outbox &out);
  void Perceive(SimNpc &npc, float dt, std::uint64_t nowUs, const Scene &scene,
                const SeenPlayer &self, Outbox &out);
  void Detect(SimNpc &npc, proto::PlayerId player, std::uint64_t nowUs, Outbox &out);
  void Fire(SimNpc &npc, const SeenPlayer &target, std::uint64_t nowUs, Outbox &out);
  void Melee(SimNpc &npc, const SeenPlayer &target, Outbox &out);
  // One of ours fighting fires at the nearest proxy of another game's NPC
  // of a rival gang (another record; one of its own is a friend): NPC
  // strikes, merged (combat::NpcStrikeMerger).
  void CrossFire(SimNpc &npc, std::uint64_t nowUs, const Scene &scene, Outbox &out);
  // Host: its sentry by its V fires at another game's NPC near (device
  // strikes, kStrikeByDevice).
  void SentryFire(std::uint64_t nowUs, const Scene &scene, const proto::Vec3 &at, Outbox &out);
  void Fall(SimNpc &npc, bool dead, proto::PlayerId by, std::uint64_t nowUs, Outbox &out);
  // A crime of a V (a civilian hurt, killed or witnessing a fight).
  void Crime(const SimNpc &npc, proto::PlayerId by, proto::CrimeKind kind, float amount,
             std::uint64_t nowUs, Outbox &out);
  void React(const SimNpc &npc, proto::PlayerId by, std::uint8_t type, const proto::Vec3 &way,
             Outbox &out);
  void Scale(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self, Outbox &out);
  void Free(SimNpc &npc, Outbox &out);
  void Remove(SimNpc &npc, std::uint8_t reason, Outbox &out);
  void Animate(SimNpc &npc, proto::NpcAnims &changed);
  // A boss's state to its proxies (BossState), its phase from its health.
  void SayBoss(SimNpc &npc, std::uint64_t nowUs, Outbox &out);
  void Phase(SimNpc &npc, std::uint64_t nowUs, Outbox &out);
  // A voice line: a voice trigger the audio system picked, or a context line.
  void Voice(SimNpc &npc, const char *context, bool trigger, std::uint64_t nowUs, Outbox &out);
  void Hit(std::string_view feature) {
    if (m_coverage)
      m_coverage->Hit(feature);
  }

  Config m_config;
  Random m_random;
  Coverage *m_coverage{};
  std::map<proto::NpcId, SimNpc> m_npcs;
  std::uint32_t m_nextNpc{1}; // our range's counter (regions::MakeNpcId)
  proto::PlayerId m_self{1};
  sync::TimeBubbles m_bubbles;
  presence::SeenRests m_restSeen; // bodies of ours we could not read (CorpseSeen)
  std::uint64_t m_lastUs{}, m_nextStatesUs{}, m_nextAwarenessUs{}, m_nextWorldUs{};
  std::uint64_t m_nextWeatherUs{}, m_waveAtUs{}, m_startUs{};
  bool m_started{}, m_awarenessShown{}, m_paused{}, m_everSpawned{};
  std::int32_t m_gameTime{};
  double m_gameSeconds{};
  std::uint64_t m_weather{};
  float m_rainPuddles{};
  std::set<std::uint32_t> m_done; // open-world activities done
  std::uint32_t m_waves{};
  proto::Rules m_rules;
  std::uint8_t m_level{};
  std::uint64_t m_nextEntity{}, m_nextScaleUs{};
  std::map<proto::PlayerId, std::uint64_t> m_crimeUs; // the last reported, by offender
  bool m_fought{};                                    // a fight since the last wave came
  // Uploads in progress, in the order they came.
  struct Upload {
    proto::NpcHackState state;
    std::uint8_t flags{};
    std::uint64_t doneUs{};
  };
  std::vector<Upload> m_uploads;
  // Takedowns being played: what the NPC becomes at the end.
  struct Ending {
    proto::NpcId npc{};
    std::uint64_t atUs{};
    bool dead{};
    proto::PlayerId by{};
    std::int8_t part{-1};
  };
  std::vector<Ending> m_endings;
  combat::NpcStrikeMerger m_crossStrikes;
  std::uint64_t m_nextSentryUs{};
  int m_sentryBurst{5};
  bosses::PulseBook m_pulses;
};
} // namespace tandem::sim
