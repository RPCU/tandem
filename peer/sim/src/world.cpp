#include "tandem/sim/world.hpp"

#include "tandem/combat.hpp"
#include "tandem/regions.hpp"

#include <algorithm>
#include <cmath>
#include <format>

namespace tandem::sim {
namespace {
namespace p = proto;

// The game's enums (docs/research/engine-knowledge.md §13.21).
constexpr std::uint8_t kRelaxed = 5, kCombat = 2, kAlerted = 0; // gamedataNPCHighLevelState
constexpr std::uint8_t kNormal = 6, kAim = 0, kShoot = 9;       // gamedataNPCUpperBodyState
constexpr std::uint8_t kStand = 3, kCrouch = 2, kInCover = 1;   // gamedataNPCStanceState
constexpr std::uint8_t kRanged = 10, kMeleeAttack = 7;          // gamedataAttackType
constexpr std::uint8_t kSemiAuto = 4;                           // gamedataTriggerMode
constexpr std::uint8_t kFxShoot = 16;                           // gamedataFxAction
constexpr std::uint8_t kStimGunshot = 28;                       // gamedataStimType

constexpr float kSight = 28.f, kCombatSight = 45.f;
constexpr std::uint64_t kLoseUs = 8'000'000;    // unseen this long: lost
constexpr std::uint64_t kEffectUs = 10'000'000; // a status effect lasts
constexpr std::uint64_t kPoiseBackUs = 4'000'000;

const std::uint64_t kBlind = TweakDBID("BaseStatusEffect.Blind");
const std::uint64_t kStun = TweakDBID("BaseStatusEffect.Stun");
const std::uint64_t kEmp = TweakDBID("BaseStatusEffect.EMP");
const std::uint64_t kUnconscious = TweakDBID("BaseStatusEffect.Unconscious");
// A boss's effects its scripts read (Oda's: bosses.md, the catalogue). 2.50
// has no Oda.Phase3: his third phase keeps Phase2, with Emergency.
const std::uint64_t kMasked = TweakDBID("Oda.Masked");
const std::uint64_t kPhases[] = {TweakDBID("Oda.Phase1"), TweakDBID("Oda.Phase2")};
const std::uint64_t kEmergency = TweakDBID("Oda.Emergency");
// Its behaviour's AI events for its own components (OdaComponent.OnAIEvent).
const std::uint64_t kBladesOn = CName("BladesOn"), kBladesOff = CName("BladesOff");
// ...and Cerberus's, a pulse its behaviour repeats (research §13.218).
const std::uint64_t kEyeFlare = CName("eye_flare_red");
const std::uint64_t kBurning = TweakDBID("BaseStatusEffect.Burning");
// The host's sentry: a placed turret's entity (a static hash, the same on
// every game).
constexpr std::uint64_t kSentry = 0x00C0'FFEE'5E47'0001ULL;
// Where its scripted kill sends its target (CerberusRangedKillTask.Activate).
constexpr p::Vec3 kKillPlace{-2174.81f, -2376.33f, -192.68f};
constexpr std::uint64_t kBossSayUs = 2'000'000; // bosses::kSayEvery

constexpr const char *kWeather[] = {
    "24h_weather_sunny",        "24h_weather_light_clouds", "24h_weather_cloudy",
    "24h_weather_heavy_clouds", "24h_weather_fog",          "24h_weather_rain",
    "24h_weather_toxic_rain",   "24h_weather_pollution",    "24h_weather_sandstorm"};

std::uint8_t Bit(p::PlayerId player) {
  return player >= 1 && player <= 8 ? static_cast<std::uint8_t>(1u << (player - 1)) : 0;
}

bool Fights(const SimNpc &npc) { return npc.mode == NpcMode::Combat || npc.mode == NpcMode::Cover; }
} // namespace

const char *NameOf(NpcMode mode) {
  constexpr const char *names[] = {"idle",      "patrol", "alerted", "combat",      "cover",
                                   "staggered", "flee",   "held",    "unconscious", "dead"};
  return names[static_cast<std::size_t>(mode)];
}

std::vector<p::RagdollBody> GangerRest() {
  return {{.offset = {0, 0, 0}, .rotation = {-12450, 15844, 10516, -23602}},
          {.offset = {0, 0, 0}, .rotation = {3811, -29970, -11405, 5559}},
          {.offset = {0, 0, 0}, .rotation = {-11338, -4019, -4561, -30136}},
          {.offset = {3, -8, 5}, .rotation = {-10441, 15359, 9280, -25351}},
          {.offset = {-7, -3, 2}, .rotation = {10394, 30164, 1530, 7311}},
          {.offset = {7, 3, -1}, .rotation = {-3932, -14292, -15215, -24949}},
          {.offset = {6, -14, 9}, .rotation = {-12408, 13275, 13018, -23959}},
          {.offset = {-38, 24, -15}, .rotation = {-22668, 16522, -13382, 10381}},
          {.offset = {16, 39, -25}, .rotation = {12038, -8282, 18692, -22600}},
          {.offset = {9, -22, 11}, .rotation = {-13005, 11868, 16180, -22403}},
          {.offset = {13, -34, 12}, .rotation = {3447, -19427, -21280, 15217}},
          {.offset = {13, -34, 12}, .rotation = {-19874, 2626, 9769, -24007}},
          {.offset = {13, -34, 12}, .rotation = {-10048, 10629, 13148, -26208}},
          {.offset = {-1, -52, 22}, .rotation = {-2431, 9423, 30265, 7937}},
          {.offset = {33, -47, 6}, .rotation = {-24309, -20256, 5873, -6162}},
          {.offset = {24, -54, 19}, .rotation = {-15464, 2136, 17977, -22512}},
          {.offset = {-26, -40, 14}, .rotation = {-1779, 9408, 30726, 6159}},
          {.offset = {38, -22, -8}, .rotation = {-25906, -18224, 5333, -6479}},
          {.offset = {-32, -18, -4}, .rotation = {-15847, 21790, -16790, 8115}},
          {.offset = {25, -2, -22}, .rotation = {10801, -6258, 16131, -25645}},
          {.offset = {-51, -31, 9}, .rotation = {-7801, 2154, 29100, 12703}},
          {.offset = {47, 0, -21}, .rotation = {-19429, -23581, 11825, 568}}};
}

std::vector<p::RagdollBody> RestOf(std::string_view record) {
  // Measured rigs only: the 6th Street hooligan (a woman's rig) and Oda (a
  // boss's) were never read in game.
  if (record == "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma")
    return GangerRest();
  return {};
}

std::vector<NpcSpec> HostWorld::DefaultCast() {
  const std::string ranged = "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
  const std::string melee = "Character.rcr_sixthstreet_hooligan_melee1_knife_wa";
  const std::string gun = "Items.Preset_Lexington_Default";
  return {
      {NpcKind::Ranged, ranged, gun, 100.f, 100.f, ""},
      {NpcKind::Melee, melee, "Items.Preset_Katana_Default", 120.f, 80.f, ""},
      {NpcKind::Ranged, ranged, gun, 100.f, 100.f, "Items.Preset_Overture_Kerry"},
      {NpcKind::Netrunner, ranged, gun, 80.f, 60.f, ""},
      {NpcKind::Civilian, melee, "", 60.f, 40.f, ""},
  };
}

NpcSpec HostWorld::Boss() {
  return {NpcKind::Melee,
          "Character.main_boss_oda",
          "Items.Preset_Katana_Default",
          220.f,
          200.f,
          "",
          true};
}

HostWorld::HostWorld(Config config, Random random, Coverage *coverage)
    : m_config(std::move(config)), m_random(random), m_coverage(coverage) {
  if (m_config.cast.empty())
    m_config.cast = DefaultCast();
  m_gameTime = m_config.startTime;
  m_gameSeconds = m_config.startTime;
  m_weather = CName(kWeather[0]);
  if (m_coverage)
    for (const char *feature : {"npc.spawn",
                                "npc.despawn",
                                "npc.patrol",
                                "npc.notice",
                                "npc.detect",
                                "npc.lose",
                                "npc.hear",
                                "npc.combat",
                                "npc.cover",
                                "npc.flee",
                                "npc.shoot-guest",
                                "npc.shoot-host",
                                "npc.melee-guest",
                                "npc.melee-host",
                                "npc.hack-guest",
                                "npc.hit",
                                "npc.hit-ignored",
                                "npc.poise-broken",
                                "npc.knockout",
                                "npc.death",
                                "npc.wound",
                                "npc.kill-capped",
                                "npc.status-effect",
                                "npc.status-expired",
                                "npc.upload",
                                "npc.upload-failed",
                                "npc.grab",
                                "npc.break-free",
                                "npc.release",
                                "npc.takedown",
                                "npc.takedown-knockout",
                                "npc.finisher",
                                "npc.carry",
                                "npc.drop",
                                "npc.throw",
                                "npc.dispose",
                                "npc.refuse-gone",
                                "npc.refuse-held",
                                "npc.refuse-conditions",
                                "npc.refuse-not-yours",
                                "npc.refuse-too-far",
                                "npc.freed-on-leave",
                                "npc.given",
                                "npc.taken",
                                "npc.time-bubble",
                                "npc.corpse-removed",
                                "npc.quest-item",
                                "npc.wave",
                                "npc.shot-hit-reported",
                                "npc.rarity",
                                "npc.attitude",
                                "npc.defeat-credit",
                                "npc.boss",
                                "npc.boss-phase",
                                "npc.boss-spot",
                                "npc.boss-unmasked",
                                "npc.boss-ai",
                                "npc.boss-ai-pulse",
                                "npc.cross-strike",
                                "npc.cross-merged",
                                "npc.cross-friendly",
                                "npc.cross-hit",
                                "npc.cross-kill",
                                "npc.cross-effect",
                                "npc.sentry-strike",
                                "npc.striker-effect",
                                "npc.scripted-kill",
                                "npc.voice",
                                "npc.voice-trigger",
                                "npc.voice-line",
                                "npc.reaction",
                                "npc.death-reaction",
                                "npc.level",
                                "npc.scale",
                                "npc.placed",
                                "npc.vendor",
                                "npc.corpse-pose",
                                "npc.corpse-asked",
                                "npc.corpse-told-by-other",
                                "npc.crime-guest",
                                "npc.crime-host",
                                "npc.defended",
                                "npc.traced",
                                "npc.hack-done",
                                "npc.weak-spot-hit",
                                "npc.rammed",
                                "world.time-skip",
                                "world.open-world-done",
                                "world.time",
                                "world.weather",
                                "world.paused",
                                "world.rebuilt",
                                "world.difficulty"})
      m_coverage->Declare(feature);
}

SimNpc *HostWorld::Find(p::NpcId npc) {
  const auto it = m_npcs.find(npc);
  return it == m_npcs.end() ? nullptr : &it->second;
}

std::size_t HostWorld::Alive() const {
  return static_cast<std::size_t>(
      std::ranges::count_if(m_npcs, [](const auto &entry) { return entry.second.Alive(); }));
}

bool HostWorld::BossUp() const {
  return std::ranges::any_of(
      m_npcs, [](const auto &entry) { return entry.second.spec.boss && entry.second.Alive(); });
}

bool HostWorld::BossFights(const p::Vec3 &at) const {
  return std::ranges::any_of(m_npcs, [&](const auto &entry) {
    const auto &npc = entry.second;
    return npc.spec.boss && npc.Alive() && Fights(npc) &&
           Distance(npc.position, at) < regions::kRadius;
  });
}

void HostWorld::Fill(Scene &scene) const {
  // Ours as they stand; what we no longer run is gone from our game (one we
  // gave away is a proxy now: the runner keeps it, ours false).
  std::erase_if(scene.npcs, [](const auto &entry) { return entry.second.ours; });
  for (const auto &[id, npc] : m_npcs)
    scene.npcs[id] = SeenNpc{.id = id,
                             .record = TweakDBID(npc.spec.record),
                             .position = npc.position,
                             .yaw = npc.yaw,
                             .health = npc.spec.health > 0.f ? npc.health / npc.spec.health : 0.f,
                             .live = npc.Alive(),
                             .body = npc.body,
                             .dead = npc.mode == NpcMode::Dead,
                             .holder = npc.holder,
                             .detected = npc.detected,
                             .boss = npc.spec.boss,
                             .ours = true};
}

void HostWorld::Spawn(std::uint64_t nowUs, const p::Vec3 &anchor, Outbox &out, bool fighter,
                      bool boss) {
  SimNpc npc;
  // The host's ids are its counter (below 2^24); a guest's carry its range.
  const auto counter = m_nextNpc++;
  npc.id = m_config.host ? counter : regions::MakeNpcId(m_self, counter);
  npc.spec = m_config.cast[(counter - 1) % m_config.cast.size()];
  if (fighter && npc.spec.kind == NpcKind::Civilian)
    npc.spec = m_config.cast.front();
  if (boss)
    npc.spec = Boss();
  const float angle = m_random.Between(0.f, 2.f * kPi);
  const float range = m_config.ring * m_random.Between(0.7f, 1.3f);
  npc.position = anchor + p::Vec3{std::cos(angle) * range, std::sin(angle) * range, 0.f};
  npc.home = npc.goal = npc.position;
  npc.yaw = YawTo(npc.position, anchor);
  npc.health = npc.spec.health;
  npc.poise = npc.spec.poise;
  npc.mode = m_random.Chance(0.5) ? NpcMode::Patrol : NpcMode::Idle;
  npc.modeUntilUs = nowUs + static_cast<std::uint64_t>(m_random.Between(3.f, 9.f) * 1e6f);
  npc.anim = {.npc = npc.id};
  out.push_back({p::NpcSpawn{.npc = npc.id,
                             .record = TweakDBID(npc.spec.record),
                             .appearance = 0,
                             .position = npc.position,
                             .yaw = npc.yaw}});
  out.push_back({p::NpcHealth{.npc = npc.id, .health = 1.f}});
  // Its level, the session's give or take (its owner's word, scaling
  // included: every proxy computes hits against the same).
  if (m_level > 0) {
    const float level = std::clamp(static_cast<float>(m_level) + m_random.Between(-2.f, 2.f), 1.f,
                                   static_cast<float>(p::kMaxLevel));
    out.push_back({p::NpcLevel{.npc = npc.id, .level = std::round(level)}});
    Hit("npc.level");
  }
  // Its rarity with the defences that enter a striker's damage, and its
  // attitude to each V (two bits a player: hostile for a fighter, neutral
  // for a civilian): its owner's word, every proxy takes the same.
  {
    const bool civilian = npc.spec.kind == NpcKind::Civilian;
    out.push_back({p::NpcRarity{.npc = npc.id,
                                .rarity = static_cast<std::uint8_t>(npc.spec.boss ? 0
                                                                    : civilian    ? 7
                                                                                  : 4),
                                .hitShapeArmor = civilian ? 0.f : 1.1f,
                                .blastReduction = npc.spec.boss ? 0.5f : 0.f}});
    Hit("npc.rarity");
    std::uint16_t towards = 0;
    for (int player = 0; player < 8; ++player)
      towards = static_cast<std::uint16_t>(towards | ((civilian ? 1u : 2u) << (2 * player)));
    out.push_back({p::NpcAttitude{.npc = npc.id, .towards = towards}});
    Hit("npc.attitude");
  }
  // Placed in the world (a guard at its post: its entity's static id, the
  // same in every game), or a vendor at its stall.
  if (!npc.spec.boss && m_random.Chance(npc.spec.kind == NpcKind::Civilian ? 0.6 : 0.3)) {
    // (A guest's world is another part of the map: its own placed people,
    // never the host's twins.)
    // Each guest's, its own (two guests' worlds placing one entity were
    // twins that never gave way: sim-fuzz --players 3).
    npc.entity = (m_config.host ? 0x0E57'0000'0000'0000ull
                                : 0x0E58'0000'0000'0000ull + (std::uint64_t{m_self} << 32)) +
                 (++m_nextEntity << 20); // (each an entry's id: regions::OfEntry)
    out.push_back({p::NpcPlaced{.npc = npc.id, .entity = npc.entity}});
    Hit("npc.placed");
    if (npc.spec.kind == NpcKind::Civilian && m_random.Chance(0.6)) {
      npc.vendor = true;
      out.push_back({p::NpcVendor{.npc = npc.id, .entity = npc.entity}});
      Hit("npc.vendor");
    }
  }
  if (npc.spec.boss) {
    // Its component's attach-time effects: masked, phase 1; its one weak
    // spot, the mask (a real Oda has one: two said here were the proxy's
    // 'boss state' fallback, soak-host and soak-guest 2026-12-05).
    npc.bossEffects = {kMasked, kPhases[0]};
    npc.spots = {100};
    npc.phase = 1;
    SayBoss(npc, nowUs, out);
    Hit("npc.boss");
  }
  m_npcs[npc.id] = std::move(npc);
  Hit("npc.spawn");
}

void HostWorld::SayBoss(SimNpc &npc, std::uint64_t nowUs, Outbox &out) {
  auto effects = npc.bossEffects;
  std::ranges::sort(effects);
  effects.erase(std::unique(effects.begin(), effects.end()), effects.end());
  npc.bossSaidUs = nowUs;
  out.push_back({p::BossState{
      .npc = npc.id,
      .health = npc.spec.health > 0.f ? std::clamp(npc.health / npc.spec.health, 0.f, 1.f) : 0.f,
      .effects = std::move(effects),
      .spots = npc.spots}});
}

void HostWorld::Phase(SimNpc &npc, std::uint64_t nowUs, Outbox &out) {
  const float share = npc.health / npc.spec.health;
  const int phase = share < 0.35f ? 3 : share < 0.7f ? 2 : 1;
  if (phase == npc.phase)
    return;
  npc.phase = phase;
  std::erase_if(npc.bossEffects, [](std::uint64_t effect) {
    return std::ranges::find(kPhases, effect) != std::end(kPhases);
  });
  npc.bossEffects.push_back(kPhases[std::min(phase, 2) - 1]);
  if (phase == 3 && std::ranges::find(npc.bossEffects, kEmergency) == npc.bossEffects.end())
    npc.bossEffects.push_back(kEmergency);
  SayBoss(npc, nowUs, out);
  Hit("npc.boss-phase");
  // At its last phase, its scripted kill takes the V it fights, when that
  // V is a guest's (our own V's is our game's: never a message).
  if (phase == 3 && !npc.scriptedKill && npc.target != p::kNoPlayer && npc.target != m_self) {
    npc.scriptedKill = true;
    out.push_back({p::ScriptedKill{.player = npc.target, .npc = npc.id, .position = kKillPlace}});
    Hit("npc.scripted-kill");
  }
}

void HostWorld::Voice(SimNpc &npc, const char *context, bool trigger, std::uint64_t nowUs,
                      Outbox &out) {
  if (nowUs < npc.nextVoiceUs)
    return;
  npc.nextVoiceUs = nowUs + 400'000;
  p::NpcVoice voice{.npc = npc.id,
                    .context = CName(context),
                    .delayMs = static_cast<std::uint16_t>(m_random.Index(400))};
  if (trigger) {
    // The variation the audio system picked, and the VO context it overrides.
    constexpr std::uint8_t contexts[] = {0, 1, 2, 3, p::kVoContextDefault};
    voice.flags = p::kVoiceTrigger;
    voice.variations = static_cast<std::uint16_t>(2 + m_random.Index(5));
    voice.variation = static_cast<std::uint16_t>(m_random.Index(voice.variations));
    voice.voContext = contexts[m_random.Index(std::size(contexts))];
  } else if (m_random.Index(3) == 0) {
    // A dialog line the engine started on it (a voiceset's or a chat
    // scene's): its string id (the context's hash stands in), community
    // context, spoken or another expression.
    voice.flags = p::kVoiceLine;
    voice.delayMs = 0;
    voice.voContext = 1;
    voice.expression = static_cast<std::uint8_t>(m_random.Index(3));
    out.push_back({voice});
    Hit("npc.voice-line");
    return;
  }
  out.push_back({voice});
  Hit(trigger ? "npc.voice-trigger" : "npc.voice");
}

void HostWorld::Remove(SimNpc &npc, std::uint8_t reason, Outbox &out) {
  out.push_back({p::NpcGone{.npc = npc.id,
                            .reason = reason,
                            .killer = npc.killer,
                            .flags = reason == p::kGoneDead && npc.noPool ? p::kGoneNoPool
                                                                          : std::uint8_t{0}}});
  std::erase_if(m_uploads, [&](const Upload &upload) {
    if (upload.state.npc != npc.id)
      return false;
    auto failed = upload.state;
    failed.step = p::HackStep::Failed;
    out.push_back({failed});
    Hit("npc.upload-failed");
    return true;
  });
}

void HostWorld::Free(SimNpc &npc, Outbox &out) {
  if (npc.holder == p::kNoPlayer)
    return;
  npc.holder = p::kNoPlayer;
  npc.hold = p::NpcHoldKind::None;
  out.push_back({p::NpcHold{.npc = npc.id}});
}

// It falls: knocked out, or dead. Its body stays (NpcGone says which).
void HostWorld::Fall(SimNpc &npc, bool dead, p::PlayerId by, std::uint64_t nowUs, Outbox &out) {
  if (npc.mode == NpcMode::Dead || (!dead && npc.mode == NpcMode::Unconscious))
    return;
  const bool wasBody = npc.body;
  npc.mode = dead ? NpcMode::Dead : NpcMode::Unconscious;
  npc.body = true;
  npc.killer = by;
  npc.detected = 0;
  npc.target = p::kNoPlayer;
  npc.awareness.clear();
  npc.goneAtUs = nowUs;
  if (dead)
    npc.health = 0.f;
  for (const auto &[effect, state] : npc.effects)
    out.push_back({p::NpcStatus{.npc = npc.id, .player = state.player, .effect = effect}});
  npc.effects.clear();
  if (!dead)
    out.push_back({p::NpcHealth{.npc = npc.id, .health = 0.001f}});
  // Whose hit put it down alive: that V's game pays it as its own
  // (NpcDefeat, npcs.md "Outcomes"; said while the record still has it, the
  // sim's NPCs having no defeated state to get up from).
  if (!dead && !wasBody && by != p::kNoPlayer) {
    out.push_back({p::NpcDefeat{.npc = npc.id, .by = by}});
    Hit("npc.defeat-credit");
  }
  // It goes down the game's way (its death animation, or a ragdoll), and its
  // body comes to rest a moment later.
  React(npc, by, dead ? p::kReactionDeath : p::kReactionRagdoll, Forward(npc.yaw + kPi), out);
  npc.restAtUs = nowUs + 1'500'000;
  Hit("npc.death-reaction");
  Remove(npc, dead ? p::kGoneDead : p::kGoneKnockedOut, out);
  Hit(dead ? "npc.death" : "npc.knockout");
  // What it carried for the story is every player's.
  if (dead && !wasBody && !npc.spec.questItem.empty()) {
    out.push_back(
        {p::SharedItem{.kind = p::kSharedOnCorpse,
                       .npc = npc.id,
                       .item = {.record = TweakDBID(npc.spec.questItem), .quantity = 1}}});
    Hit("npc.quest-item");
  }
}

void HostWorld::Clock(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  const bool paused =
      std::ranges::any_of(scene.players, [](const auto &entry) { return entry.second.paused; });
  bool changed = paused != m_paused;
  if (changed && paused && m_config.host)
    Hit("world.paused");
  m_paused = paused;
  if (!m_config.host)
    return; // the session's clock and weather are the host's
  if (nowUs >= m_nextWeatherUs) {
    if (m_nextWeatherUs != 0) {
      m_weather = CName(kWeather[m_random.Index(std::size(kWeather))]);
      changed = true;
      Hit("world.weather");
    }
    m_nextWeatherUs = nowUs + static_cast<std::uint64_t>(static_cast<float>(m_config.weatherUs) *
                                                         m_random.Between(0.6f, 1.4f));
  }
  if (!changed && nowUs < m_nextWorldUs)
    return;
  m_nextWorldUs = nowUs + 10'000'000;
  m_gameTime = static_cast<std::int32_t>(m_gameSeconds);
  // The rain's wetness: grown or dried somewhat since the last word (from
  // the clock, so no draw of the session's random changes).
  m_rainPuddles = static_cast<float>(m_gameTime % 3600) / 3600.f;
  out.push_back({p::World{.gameTimeSeconds = m_gameTime,
                          .weather = m_weather,
                          .timePaused = m_paused,
                          .rainMoisture = std::min(1.f, m_rainPuddles + 0.1f),
                          .rainPuddles = m_rainPuddles}});
  Hit("world.time");
}

void HostWorld::Tick(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self, Outbox &out) {
  // (Our player id from the session: our V's lags a frame after a rejoin.)
  m_self = scene.self != p::kNoPlayer ? scene.self : self.id;
  if (m_self == p::kNoPlayer)
    return;
  if (!m_started) {
    m_started = true;
    m_startUs = m_lastUs = nowUs;
    if (m_config.host) {
      out.push_back({p::Difficulty{m_config.difficulty}});
      Hit("world.difficulty");
      // Our world's open-world activities: the first word, empty too.
      out.push_back({p::OpenWorldDone{}});
    }
  }
  const float dt = std::min(static_cast<float>(nowUs - m_lastUs) / 1e6f, 0.5f);
  m_lastUs = nowUs;
  if (!m_paused)
    m_gameSeconds += static_cast<double>(dt) * m_config.clockScale;
  Clock(nowUs, scene, out);
  if (m_paused)
    return; // the pause menu pauses everyone's world

  // Who the world is around: the partner's V (the real game's, so its
  // player sees the NPCs), or our own.
  const auto *partner = scene.Partner();
  const p::Vec3 anchor =
      m_config.aroundSelf || !partner || !partner->Present() ? self.position : partner->position;
  // New NPCs only where our game runs the area round our V (regions.md §6:
  // never inside a higher-ranked linked player's region).
  const bool anyone = (self.heard || (partner && partner->heard)) && scene.ownsArea;

  // The first group at once; then, a while after the last fighter fell, a
  // new one.
  const bool fighters = std::ranges::any_of(m_npcs, [](const auto &entry) {
    return entry.second.Alive() && entry.second.spec.kind != NpcKind::Civilian;
  });
  if (fighters) {
    m_waveAtUs = 0;
  } else if (anyone) {
    if (m_waveAtUs == 0) {
      // The last fighter fell: the gang's hideout here is done (an NCPD
      // scanner activity: the whole set to the guests).
      if (m_everSpawned && m_fought && m_config.host) {
        m_done.insert(static_cast<std::uint32_t>(
            CName(std::format("ncpd_hustle_{}", m_done.size() + 1)) | 1u));
        out.push_back({p::OpenWorldDone{.markers = {m_done.begin(), m_done.end()}}});
        Hit("world.open-world-done");
      }
      m_waveAtUs = nowUs + (m_everSpawned ? m_config.waveUs : 0);
    }
    m_fought = false;
    if (nowUs >= m_waveAtUs) {
      if (m_everSpawned)
        Hit("npc.wave");
      m_everSpawned = true;
      m_waveAtUs = 0;
      ++m_waves;
      const bool boss = m_random.Chance(m_config.bossShare);
      Spawn(nowUs, anchor, out, true, false);
      if (boss)
        Spawn(nowUs, anchor, out, true, true);
      for (auto count = Alive(); count < m_config.npcs; ++count)
        Spawn(nowUs, anchor, out, false, false);
    }
  }

  // Time bubbles: the NPCs around a V whose ability is on are slowed.
  std::vector<sync::TimeBubbles::Owner> owners;
  const auto bubbleOf = [&](const SeenPlayer &player) {
    if ((player.abilities & p::kTimeBubbleAbilities) && player.timeScale < 1.f && player.heard)
      owners.push_back({player.id, player.timeScale, player.position});
  };
  bubbleOf(self);
  for (const auto &[id, player] : scene.players)
    bubbleOf(player);
  std::vector<sync::TimeBubbles::Npc> inWorld;
  for (const auto &[id, npc] : m_npcs)
    if (npc.Alive())
      inWorld.push_back({id, npc.position});
  for (const auto &change : m_bubbles.Update(owners, inWorld))
    if (auto *npc = Find(change.npc)) {
      npc->factor = change.factor;
      if (change.factor < 1.f)
        Hit("npc.time-bubble");
    }

  // Uploads that are done, takedowns that end.
  for (auto it = m_uploads.begin(); it != m_uploads.end();) {
    if (nowUs < it->doneUs) {
      ++it;
      continue;
    }
    auto done = it->state;
    done.step = p::HackStep::Done;
    out.push_back({done});
    if (auto *npc = Find(done.npc); npc && npc->Alive() && (it->flags & p::kUploadTraceable)) {
      // A traced hack tells it where its netrunner is.
      npc->awareness[done.player] = std::max(npc->awareness[done.player], 0.7f);
      if (npc->mode == NpcMode::Idle || npc->mode == NpcMode::Patrol)
        npc->mode = NpcMode::Alerted;
    }
    Hit("npc.upload");
    it = m_uploads.erase(it);
  }
  for (auto it = m_endings.begin(); it != m_endings.end();) {
    if (nowUs < it->atUs) {
      ++it;
      continue;
    }
    const auto ending = *it;
    it = m_endings.erase(it);
    auto *npc = Find(ending.npc);
    if (!npc)
      continue;
    Free(*npc, out);
    if (ending.part >= 0) {
      npc->wounded = true;
      out.push_back({p::NpcWound{.npc = npc->id,
                                 .player = ending.by,
                                 .part = static_cast<std::uint8_t>(ending.part),
                                 .wound = 0,
                                 .position = npc->position}});
    }
    if (ending.by != p::kNoPlayer)
      Fall(*npc, ending.dead, ending.by, nowUs, out);
    else if (npc->Alive())
      npc->mode = NpcMode::Alerted;
  }

  std::vector<p::NpcId> gone;
  for (auto &[id, npc] : m_npcs) {
    Think(npc, dt, nowUs, scene, self, out);
    CrossFire(npc, nowUs, scene, out);
    // Bodies are cleared after a while; the living that everyone left go.
    if (npc.body && npc.holder == p::kNoPlayer && nowUs - npc.goneAtUs > m_config.corpseUs) {
      out.push_back({p::NpcGone{.npc = id, .reason = p::kGoneAway}});
      gone.push_back(id);
      Hit("npc.corpse-removed");
    } else if (npc.Alive() && npc.holder == p::kNoPlayer) {
      // The host's region: its NPCs are its V's surroundings (regions.md,
      // kLose); others' are their own games'.
      float nearest = Distance(npc.position, self.position);
      if (!m_config.aroundSelf)
        for (const auto &[player, seen] : scene.players)
          if (seen.heard)
            nearest = std::min(nearest, Distance(npc.position, seen.position));
      if (nearest > m_config.leash) {
        Remove(npc, p::kGoneAway, out);
        gone.push_back(id);
        Hit("npc.despawn");
      }
    }
  }
  for (const auto id : gone)
    m_npcs.erase(id);

  SentryFire(nowUs, scene, self.position, out);
  // Our NPCs' fire on other games' NPCs whose window is over, merged.
  for (auto &strike : m_crossStrikes.Due(nowUs)) {
    out.push_back({strike});
    Hit("npc.cross-merged");
  }
  Scale(nowUs, scene, self, out);
  for (auto &[id, npc] : m_npcs)
    if (npc.restAtUs != 0 && nowUs >= npc.restAtUs && npc.body && npc.holder == p::kNoPlayer) {
      npc.restAtUs = 0;
      // Its ragdoll's bodies as a real one of its rig settled (RestOf); a
      // rig never measured says none, as a real owner whose read failed. So
      // does a body that lost a part: its copy's ragdoll may have lost a body
      // with it (a head off: 22 told, the copy's had others, soak-guest
      // 2026-12-05), and a real owner's read has that count, ours not.
      auto bodies = npc.wounded ? std::vector<p::RagdollBody>{} : RestOf(npc.spec.record);
      if (bodies.empty())
        continue;
      // One the engine let go, its owner cannot read (Corpses.reds: far from its
      // V, and one in four here wherever it is): the others are asked.
      if (Distance(npc.position, self.position) > presence::kSettleReach || id % 4 == 0) {
        m_restSeen.Asked(id);
        out.push_back({p::CorpseSeen{.npc = id}});
        Hit("npc.corpse-asked");
        continue;
      }
      out.push_back({p::CorpsePose{
          .npc = id, .position = npc.position, .yaw = npc.yaw, .bodies = std::move(bodies)}});
      Hit("npc.corpse-pose");
    }

  // How another game sees one we could not read: our word from then on.
  for (const auto &[id, npc] : m_npcs)
    if (npc.body && npc.holder == p::kNoPlayer)
      if (auto rest = m_restSeen.Take(id, nowUs)) {
        out.push_back({std::move(*rest)});
        Hit("npc.corpse-told-by-other");
      }

  if (nowUs >= m_nextStatesUs) {
    m_nextStatesUs = nowUs + 100'000;
    p::NpcStates states;
    p::NpcAnims anims;
    for (auto &[id, npc] : m_npcs) {
      if (!npc.Alive())
        continue;
      if (npc.spec.boss && nowUs - npc.bossSaidUs >= kBossSayUs)
        SayBoss(npc, nowUs, out);
      if (states.npcs.size() < p::kMaxNpcsPerState)
        states.npcs.push_back(
            {.npc = id, .position = npc.position, .yaw = npc.yaw, .detected = npc.detected});
      Animate(npc, anims);
    }
    if (!states.npcs.empty())
      out.push_back({std::move(states)});
    if (!anims.npcs.empty())
      out.push_back({std::move(anims)});
  }
  if (nowUs >= m_nextAwarenessUs) {
    m_nextAwarenessUs = nowUs + 200'000;
    p::NpcAwareness awareness;
    for (const auto &[id, npc] : m_npcs)
      for (const auto &[player, level] : npc.awareness)
        if (player != m_self && level > 0.f && npc.Alive() &&
            awareness.entries.size() < p::kMaxNpcAwareness)
          awareness.entries.push_back(
              {id, player, static_cast<std::uint8_t>(std::clamp(level, 0.f, 1.f) * 255.f)});
    // Nobody noticed any more is said once, with an empty list.
    if (!awareness.entries.empty() || m_awarenessShown) {
      m_awarenessShown = !awareness.entries.empty();
      out.push_back({std::move(awareness)});
    }
  }
}

void HostWorld::Animate(SimNpc &npc, p::NpcAnims &changed) {
  p::NpcAnim anim{.npc = npc.id};
  const bool armed = !npc.spec.weapon.empty();
  switch (npc.mode) {
  case NpcMode::Combat:
    anim.highLevel = kCombat;
    anim.upperBody = npc.burst > 0 ? kShoot : kAim;
    anim.stance = kStand;
    break;
  case NpcMode::Cover:
    anim.highLevel = kCombat;
    anim.stance = kInCover;
    break;
  case NpcMode::Alerted:
  case NpcMode::Flee:
    anim.highLevel = kAlerted;
    break;
  case NpcMode::Staggered:
    anim.highLevel = kCombat;
    anim.stance = kCrouch;
    break;
  default:
    anim.highLevel = kRelaxed;
    anim.upperBody = kNormal;
    anim.stance = kStand;
    break;
  }
  if (armed && Fights(npc)) {
    anim.flags = p::kNpcAnimWeaponDrawn;
    anim.weapon = TweakDBID(npc.spec.weapon);
    anim.target = npc.target;
  }
  anim.aiEvent = npc.aiEvent;
  anim.aiSeq = npc.aiSeq;
  if (npc.aiPulse && npc.aiSeq != 0)
    anim.flags = static_cast<std::uint8_t>(anim.flags | p::kNpcAnimAiPulse);
  if (anim == npc.anim)
    return;
  npc.anim = anim;
  if (changed.npcs.size() < p::kMaxNpcAnims)
    changed.npcs.push_back(anim);
}

void HostWorld::Detect(SimNpc &npc, p::PlayerId player, std::uint64_t nowUs, Outbox &out) {
  npc.awareness[player] = 1.f;
  npc.seenUs[player] = nowUs;
  if (npc.detected & Bit(player))
    return;
  npc.detected |= Bit(player);
  Hit("npc.detect");
  if (npc.spec.kind == NpcKind::Civilian) {
    npc.mode = NpcMode::Flee;
    npc.modeUntilUs = nowUs + 10'000'000;
    Voice(npc, "fear_run", false, nowUs, out);
    Hit("npc.flee");
    return;
  }
  if (!Fights(npc) && npc.mode != NpcMode::Staggered && npc.mode != NpcMode::Held) {
    Voice(npc, "vo_combat_start", true, nowUs, out);
    npc.mode = NpcMode::Combat;
    npc.nextShotUs = nowUs + 600'000;
    npc.nextCoverUs = nowUs + static_cast<std::uint64_t>(m_random.Between(4.f, 8.f) * 1e6f);
    npc.nextHackUs = nowUs + static_cast<std::uint64_t>(m_random.Between(4.f, 9.f) * 1e6f);
    Hit("npc.combat");
  }
  if (npc.target == p::kNoPlayer)
    npc.target = player;
  // Its game plays "the player's" half of the reaction.
  if (player != m_self)
    out.push_back({p::NpcCue{.npc = npc.id, .player = player, .cue = p::NpcCueKind::CombatStart}});
}

void HostWorld::Perceive(SimNpc &npc, float dt, std::uint64_t nowUs, const Scene &scene,
                         const SeenPlayer &self, Outbox &out) {
  const bool blind = npc.effects.contains(kBlind);
  const auto look = [&](const SeenPlayer &player) {
    const float distance = Distance(npc.position, player.position);
    const bool fighting = Fights(npc);
    const bool hidden =
        !player.Present() || player.life != p::Life::Up || (player.stealth & p::kStealthCamo) ||
        player.transit == p::TransitKind::Metro || player.transit == p::TransitKind::Along;
    const bool sees = !blind && !hidden && distance < (fighting ? kCombatSight : kSight);
    auto &level = npc.awareness[player.id];
    const bool detected = npc.detected & Bit(player.id);
    if (sees) {
      npc.seenUs[player.id] = nowUs;
      float rate = std::max(1.3f - distance / kSight, 0.1f) * std::max(player.visibility, 0.05f);
      if (player.stealth & p::kStealthCrouch)
        rate *= 0.4f;
      if (level == 0.f && rate > 0.f)
        Hit("npc.notice");
      level = std::min(level + rate * dt * npc.factor, 1.f);
      if (level >= 1.f && !detected)
        Detect(npc, player.id, nowUs, out);
    } else if (!detected) {
      level = std::max(level - 0.25f * dt, 0.f);
    } else if (nowUs - npc.seenUs[player.id] > kLoseUs) {
      // Lost: it looks for them a while, then forgets.
      npc.detected &= static_cast<std::uint8_t>(~Bit(player.id));
      level = 0.5f;
      Hit("npc.lose");
      if (npc.target == player.id) {
        npc.target = p::kNoPlayer;
        for (p::PlayerId other = 1; other <= 8; ++other)
          if (npc.detected & Bit(other))
            npc.target = other;
        if (npc.target == p::kNoPlayer && Fights(npc)) {
          npc.mode = NpcMode::Alerted;
          npc.modeUntilUs = nowUs + 6'000'000;
          npc.goal = player.position;
        }
      }
    }
  };
  look(self);
  for (const auto &[id, player] : scene.players)
    look(player);
  // Whoever left is forgotten.
  std::erase_if(npc.awareness, [&](const auto &entry) {
    return entry.first != self.id && !scene.players.contains(entry.first);
  });
}

void HostWorld::Fire(SimNpc &npc, const SeenPlayer &target, std::uint64_t nowUs, Outbox &out) {
  const auto weapon = TweakDBID(npc.spec.weapon);
  if (target.id != m_self) {
    // The guest's game fires it from its proxy and decides the hit; the
    // cosmetic shot goes to everyone else (the endpoint pairs the two).
    out.push_back({p::NpcShotAt{.player = target.id,
                                .npc = npc.id,
                                .weapon = weapon,
                                .tbh = 1.f,
                                .trigger = kSemiAuto,
                                .factor = npc.factor}});
    Hit("npc.shoot-guest");
  } else {
    Hit("npc.shoot-host");
    if (hitOwnV && m_random.Chance(0.3))
      hitOwnV({.player = m_self,
               .npc = npc.id,
               .physical = 9.f,
               .attackType = kRanged,
               .flags = p::kHitByEnemy,
               .position = target.position,
               .direction = Forward(npc.yaw),
               .weapon = weapon});
  }
  out.push_back({p::NpcShot{.npc = npc.id, .effect = kFxShoot, .target = target.position}});
  (void)nowUs;
}

void HostWorld::Melee(SimNpc &npc, const SeenPlayer &target, Outbox &out) {
  const p::PlayerHit hit{.player = target.id,
                         .npc = npc.id,
                         .physical = 16.f,
                         .attackType = kMeleeAttack,
                         .flags = p::kHitMelee | p::kHitByEnemy,
                         .position = target.position,
                         .direction = Forward(npc.yaw),
                         .weapon = TweakDBID(npc.spec.weapon)};
  if (target.id == m_self) {
    Hit("npc.melee-host");
    if (hitOwnV)
      hitOwnV(hit);
  } else {
    out.push_back({hit});
    Hit("npc.melee-guest");
  }
}

void HostWorld::CrossFire(SimNpc &npc, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (!npc.Alive() || npc.spec.kind == NpcKind::Civilian || npc.spec.boss ||
      (npc.mode != NpcMode::Combat && npc.mode != NpcMode::Alerted) || nowUs < npc.nextCrossUs)
    return;
  const SeenNpc *nearest = nullptr;
  float best = npc.spec.kind == NpcKind::Melee ? 2.f : 25.f;
  for (const auto &[id, seen] : scene.npcs)
    if (!seen.ours && seen.live && !seen.body && !seen.dead && !Runs(id))
      if (const float d = Distance(npc.position, seen.position); d < best) {
        best = d;
        nearest = &seen;
      }
  if (!nearest) {
    npc.nextCrossUs = nowUs + 1'000'000;
    npc.crossBurst = 0;
    return;
  }
  // A burst of shots 100 ms apart (a rifle's), then a pause.
  if (npc.crossBurst <= 0)
    npc.crossBurst = 4;
  npc.nextCrossUs = nowUs + (--npc.crossBurst > 0
                                 ? 100'000
                                 : static_cast<std::uint64_t>(m_random.Between(1.5f, 3.f) * 1e6f));
  const bool melee = npc.spec.kind == NpcKind::Melee;
  const float damage = melee ? 14.f : 6.f;
  // One gang (one record) is one attitude group: friends, never hurt.
  const bool friendly = nearest->record == TweakDBID(npc.spec.record);
  if (combat::ReportOf(combat::Striker::OurNpc, friendly, false, damage, false, false) !=
      combat::ProxyHitReport::OurNpc) {
    Hit("npc.cross-friendly");
    return;
  }
  npc.yaw = YawTo(npc.position, nearest->position);
  const p::NpcStrike strike{
      .npc = nearest->id,
      .damage = damage,
      .poise = melee ? 8.f : 1.f,
      .flags = static_cast<std::uint16_t>(p::kStrikeByNpc | (melee ? p::kStrikeMelee : 0)),
      .attackType = melee ? kMeleeAttack : kRanged,
      .zone = 1, // ChestLeft
      .shape = 0,
      .attack = TweakDBID(melee ? "Attacks.ForwardPush" : "Attacks.REMOVE_BulletWithDamage"),
      .position = nearest->position,
      .direction = Forward(npc.yaw),
      .attacker = npc.id};
  for (auto &now : m_crossStrikes.Offer(strike, nowUs))
    out.push_back({now});
  if (!melee)
    out.push_back({p::NpcShot{.npc = npc.id, .effect = kFxShoot, .target = nearest->position}});
  Hit("npc.cross-strike");
  // A blade sets it alight now and then (a hot blade): the effect it put on the proxy goes
  // to its owner too, put by our NPC (combat.hpp ForwardsEffectOf).
  if (melee && m_random.Chance(0.3) &&
      combat::ForwardsEffectOf(combat::Striker::OurNpc, false) == combat::ProxyHitReport::OurNpc) {
    out.push_back({p::NpcEffect{
        .npc = nearest->id, .effects = {kBurning}, .by = p::kStrikeByNpc, .attacker = npc.id}});
    Hit("npc.cross-effect");
  }
}

void HostWorld::SentryFire(std::uint64_t nowUs, const Scene &scene, const p::Vec3 &at,
                           Outbox &out) {
  // The host's sentry by its V (devices.md, "A device's fire": the host
  // fires, the copies draw): a burst at the nearest proxy of another game's
  // NPC within its reach, each shot a device's strike, merged.
  if (!m_config.host || nowUs < m_nextSentryUs)
    return;
  const SeenNpc *nearest = nullptr;
  float best = 30.f;
  for (const auto &[id, seen] : scene.npcs)
    if (!seen.ours && seen.live && !seen.body && !seen.dead && !Runs(id))
      if (const float d = Distance(at, seen.position); d < best) {
        best = d;
        nearest = &seen;
      }
  m_nextSentryUs = nowUs + (nearest && --m_sentryBurst > 0
                                ? 150'000
                                : static_cast<std::uint64_t>(m_random.Between(3.f, 6.f) * 1e6f));
  if (m_sentryBurst <= 0)
    m_sentryBurst = 5;
  if (!nearest || combat::ReportOf(combat::Striker::OurDevice, false, false, 4.f, false, false) !=
                      combat::ProxyHitReport::OurDevice)
    return;
  const p::NpcStrike strike{.npc = nearest->id,
                            .damage = 4.f,
                            .flags = p::kStrikeByDevice,
                            .attackType = kRanged,
                            .zone = 1,
                            .shape = 0,
                            .attack = TweakDBID("Attacks.REMOVE_BulletWithDamage"),
                            .position = nearest->position,
                            .direction = {0.f, 1.f, 0.f},
                            .source = kSentry};
  for (auto &now : m_crossStrikes.Offer(strike, nowUs))
    out.push_back({now});
  Hit("npc.sentry-strike");
}

void HostWorld::Think(SimNpc &npc, float dt, std::uint64_t nowUs, const Scene &scene,
                      const SeenPlayer &self, Outbox &out) {
  if (npc.body)
    return;
  // Status effects that ran out leave it, for everyone.
  for (auto it = npc.effects.begin(); it != npc.effects.end();) {
    if (nowUs < it->second.untilUs) {
      ++it;
      continue;
    }
    out.push_back({p::NpcStatus{.npc = npc.id, .player = it->second.player, .effect = it->first}});
    Hit("npc.status-expired");
    it = npc.effects.erase(it);
  }
  if (npc.poise < npc.spec.poise && nowUs >= npc.poiseBackUs) {
    npc.poise = npc.spec.poise;
    out.push_back({p::NpcPoise{.npc = npc.id, .poise = 1.f}});
  }
  const auto playerOf = [&](p::PlayerId id) -> const SeenPlayer * {
    return id == self.id ? &self : scene.Find(id);
  };
  const auto walk = [&](const p::Vec3 &to, float speed) {
    const float distance = Distance(npc.position, to);
    if (distance < 0.05f)
      return;
    npc.yaw = YawTo(npc.position, to);
    const float step = std::min(speed * npc.factor * dt, distance);
    npc.position = npc.position + (to - npc.position) * (step / distance);
    // On the target's floor when it stands near ours (a V far below, sent
    // by a scripted kill, is not a step down: sim-fuzz, a knife's 458 m/s).
    if (std::abs(to.z - npc.position.z) < 3.f)
      npc.position.z = to.z;
  };

  if (npc.mode == NpcMode::Held) {
    // In its holder's arms; a grapple left alone breaks free.
    const auto *holder = playerOf(npc.holder);
    if (holder && holder->heard)
      npc.position = holder->position + Forward(holder->yaw) * 0.6f;
    if (npc.hold == p::NpcHoldKind::Grappled && nowUs - npc.heldSinceUs > m_config.grappleUs) {
      const auto by = npc.holder;
      Free(npc, out);
      npc.mode = NpcMode::Idle;
      Detect(npc, by, nowUs, out);
      Hit("npc.break-free");
    }
    return;
  }
  if (npc.mode == NpcMode::Staggered) {
    if (nowUs < npc.modeUntilUs)
      return;
    npc.mode = npc.detected ? NpcMode::Combat : NpcMode::Alerted;
    npc.modeUntilUs = nowUs + 5'000'000;
  }
  Perceive(npc, dt, nowUs, scene, self, out);

  switch (npc.mode) {
  case NpcMode::Idle:
    if (nowUs >= npc.modeUntilUs) {
      npc.mode = NpcMode::Patrol;
      npc.goal = npc.home + p::Vec3{m_random.Between(-6.f, 6.f), m_random.Between(-6.f, 6.f), 0.f};
      Hit("npc.patrol");
    }
    break;
  case NpcMode::Patrol:
    walk(npc.goal, 1.3f);
    if (Distance(npc.position, npc.goal) < 0.3f) {
      npc.mode = NpcMode::Idle;
      npc.modeUntilUs = nowUs + static_cast<std::uint64_t>(m_random.Between(2.f, 7.f) * 1e6f);
    }
    break;
  case NpcMode::Alerted:
    walk(npc.goal, 1.8f);
    if (nowUs >= npc.modeUntilUs) {
      npc.mode = NpcMode::Idle;
      npc.modeUntilUs = nowUs + 3'000'000;
    }
    break;
  case NpcMode::Flee: {
    const auto *from = playerOf(npc.target ? npc.target : self.id);
    const p::Vec3 danger = from ? from->position : self.position;
    const float away = YawTo(danger, npc.position);
    walk(npc.position + Forward(away) * 5.f, 5.f);
    if (nowUs >= npc.modeUntilUs) {
      npc.mode = NpcMode::Idle;
      npc.detected = 0;
      npc.home = npc.position;
      npc.modeUntilUs = nowUs + 4'000'000;
    }
    break;
  }
  case NpcMode::Cover:
    if (nowUs >= npc.modeUntilUs) {
      npc.mode = NpcMode::Combat;
      npc.nextShotUs = nowUs + 400'000;
    }
    break;
  case NpcMode::Combat: {
    const auto *target = playerOf(npc.target);
    if (!target || !target->heard) {
      npc.target = p::kNoPlayer;
      npc.mode = NpcMode::Alerted;
      npc.modeUntilUs = nowUs + 5'000'000;
      break;
    }
    m_fought = true;
    // A boss's behaviour tells its own components (its blades): each
    // event counted, its proxies play it once per count.
    // Now and then a burst of eye flares, 130 ms apart: a pulse (its
    // proxies that come late do not play it).
    if (npc.spec.boss && nowUs >= npc.nextAiUs) {
      if (npc.nextAiUs != 0) {
        if (npc.flares == 0 && m_random.Chance(0.3))
          npc.flares = 5;
        const std::uint64_t event =
            npc.flares > 0 ? kEyeFlare : (npc.aiEvent == kBladesOn ? kBladesOff : kBladesOn);
        npc.aiEvent = event;
        npc.aiSeq = npc.aiSeq == 255 ? 1 : static_cast<std::uint8_t>(npc.aiSeq + 1);
        npc.aiPulse = m_pulses.Heard(npc.id, event, nowUs);
        Hit(npc.aiPulse ? "npc.boss-ai-pulse" : "npc.boss-ai");
      }
      npc.nextAiUs = nowUs + (npc.flares > 0 && --npc.flares > 0
                                  ? 130'000
                                  : static_cast<std::uint64_t>(m_random.Between(2.f, 5.f) * 1e6f));
    }
    if (m_random.Chance(0.003))
      Voice(npc, "vo_combat_taunt", true, nowUs, out);
    const float distance = Distance(npc.position, target->position);
    npc.yaw = YawTo(npc.position, target->position);
    const auto wait = [&](float low, float high) {
      return static_cast<std::uint64_t>(m_random.Between(low, high) * 1e6f / npc.factor);
    };
    if (npc.spec.kind == NpcKind::Melee) {
      if (distance > 1.6f)
        walk(target->position, 5.f);
      else if (nowUs >= npc.nextMeleeUs && target->life == p::Life::Up) {
        npc.nextMeleeUs = nowUs + wait(1.4f, 2.2f);
        Melee(npc, *target, out);
      }
      break;
    }
    // Ranged: keep its distance, fire in bursts, duck into cover now and then.
    if (distance > 16.f)
      walk(target->position, 3.5f);
    else if (distance < 7.f)
      walk(npc.position + Forward(YawTo(target->position, npc.position)) * 3.f, 3.f);
    if (nowUs >= npc.nextCoverUs && npc.health < npc.spec.health * 0.8f && npc.burst == 0) {
      npc.mode = NpcMode::Cover;
      npc.modeUntilUs = nowUs + wait(2.f, 4.f);
      npc.nextCoverUs = npc.modeUntilUs + wait(5.f, 10.f);
      Hit("npc.cover");
      break;
    }
    if (nowUs >= npc.nextShotUs && distance < kCombatSight && target->life == p::Life::Up) {
      if (npc.burst == 0)
        npc.burst = 3;
      Fire(npc, *target, nowUs, out);
      npc.nextShotUs = nowUs + (--npc.burst > 0 ? wait(0.15f, 0.2f) : wait(1.6f, 3.2f));
    }
    if (npc.spec.kind == NpcKind::Netrunner && nowUs >= npc.nextHackUs) {
      npc.nextHackUs = nowUs + wait(10.f, 16.f);
      if (target->id != m_self) {
        out.push_back({p::PlayerHack{.player = target->id,
                                     .npc = npc.id,
                                     .action = TweakDBID("AIQuickHack.HackRevealPosition"),
                                     .flags = p::kPlayerHackReveal}});
        Hit("npc.hack-guest");
      }
    }
    break;
  }
  default:
    break;
  }
}

void HostWorld::OnStrike(const p::NpcStrike &given, std::uint64_t nowUs, Outbox &out) {
  // Another game's NPC's, device's or vehicle's strike (combat.md, "Hits
  // between NPCs"): by the same rules, but no player struck: no crime, no
  // cue, no kill credit; it turns on nobody we know (its attacker is a
  // proxy here).
  auto strike = given;
  const bool byNpc = strike.flags & p::kStrikeBy;
  if (byNpc) {
    strike.player = p::kNoPlayer;
    Hit("npc.cross-hit");
  }
  auto *npc = Find(strike.npc);
  // A dead NPC ignores hits; one that is gone was never there to hit.
  if (!npc || npc->mode == NpcMode::Dead) {
    Hit("npc.hit-ignored");
    return;
  }
  const float before = npc->health;
  // An unconscious body takes lethal hits only (a later one kills it).
  if (npc->mode == NpcMode::Unconscious && (strike.flags & p::kStrikeNonlethal)) {
    Hit("npc.hit-ignored");
    return;
  }
  npc->health -= combat::StrikeLoss(strike, npc->health, npc->spec.health, false);
  Hit("npc.hit");
  if (npc->health > 0.f && npc->Alive()) {
    // A twitch for a light hit, an impact or a stagger for a heavier one.
    const std::uint8_t type = strike.damage > 25.f ? 3 : strike.damage > 12.f ? 2 : 1;
    React(*npc, strike.player, type, strike.direction, out);
    Hit("npc.reaction");
  }
  // A civilian hurt or killed: a crime of whoever did it.
  if (npc->spec.kind == NpcKind::Civilian && strike.player != p::kNoPlayer)
    Crime(*npc, strike.player, npc->health > 0.f ? p::CrimeKind::Damage : p::CrimeKind::Kill,
          std::clamp((before - std::max(npc->health, 0.f)) / npc->spec.health, 0.f, 1.f), nowUs,
          out);
  if (npc->spec.boss && npc->Alive()) {
    // Our own V's shot on a weak spot drains it (its own pool: not scaled); a
    // broken mask is its scripts' cue (Oda.Masked off). A guest's proxy
    // drains its own and says how much (WeakSpotHit: OnWeakSpot).
    if ((strike.flags & p::kStrikeWeakSpot) && strike.player == m_self && !npc->spots.empty()) {
      auto &spot = npc->spots[m_random.Index(npc->spots.size())];
      if (spot > 0) {
        spot = static_cast<std::uint8_t>(std::max(0.f, spot - strike.damage * 1.5f));
        Hit("npc.boss-spot");
        if (spot == 0 && std::erase(npc->bossEffects, kMasked) > 0)
          Hit("npc.boss-unmasked");
        SayBoss(*npc, nowUs, out);
      }
    }
    if (npc->health > 0.f)
      Phase(*npc, nowUs, out);
  }
  if (strike.poise > 0.f && npc->Alive()) {
    npc->poise = std::max(npc->poise - strike.poise, 0.f);
    npc->poiseBackUs = nowUs + kPoiseBackUs;
    out.push_back({p::NpcPoise{.npc = npc->id, .poise = npc->poise / npc->spec.poise}});
    if (npc->poise <= 0.f && npc->mode != NpcMode::Held) {
      npc->mode = NpcMode::Staggered;
      npc->modeUntilUs = nowUs + 2'000'000;
      if (strike.player != m_self && strike.player != p::kNoPlayer)
        out.push_back({p::NpcCue{
            .npc = npc->id, .player = strike.player, .cue = p::NpcCueKind::PoiseBroken}});
      Hit("npc.poise-broken");
    }
  }
  if (npc->health > 0.f) {
    if (npc->health != before)
      out.push_back({p::NpcHealth{.npc = npc->id, .health = npc->health / npc->spec.health}});
    if ((strike.flags & p::kStrikeLeaveOneHp) || strike.minHealth > 0.f)
      Hit("npc.kill-capped");
    // It turns on whoever hit it (a V; another game's NPC is no target of
    // our sim's NPCs, which fight Vs).
    if (npc->Alive() && npc->mode != NpcMode::Held && strike.player != p::kNoPlayer)
      Detect(*npc, strike.player, nowUs, out);
    return;
  }
  if (byNpc)
    Hit("npc.cross-kill");
  if (strike.flags & p::kStrikeNonlethal) {
    Free(*npc, out);
    Fall(*npc, false, strike.player, nowUs, out);
    return;
  }
  // A blade, or a hit the attacker's game marked: the limb it landed on.
  if (strike.part >= 0 && strike.part <= 5) {
    const bool clean = strike.flags & p::kStrikeMelee;
    npc->wounded = true;
    out.push_back({p::NpcWound{.npc = npc->id,
                               .player = strike.player,
                               .part = static_cast<std::uint8_t>(strike.part),
                               .wound = static_cast<std::uint8_t>(clean ? 0 : 1),
                               .position = strike.position}});
    Hit("npc.wound");
  }
  Free(*npc, out);
  Fall(*npc, true, strike.player, nowUs, out);
}

void HostWorld::OnEffect(const p::NpcEffect &given, std::uint64_t nowUs, Outbox &out) {
  // Put by another game's NPC, device or vehicle (v53): no player's.
  auto effect = given;
  if (effect.by != 0) {
    effect.player = p::kNoPlayer;
    Hit("npc.striker-effect");
  }
  auto *npc = Find(effect.npc);
  if (!npc || !npc->Alive())
    return;
  for (const auto record : effect.effects) {
    if (record == kUnconscious) {
      Free(*npc, out);
      Fall(*npc, false, effect.player, nowUs, out);
      return;
    }
    const bool fresh = !npc->effects.contains(record);
    npc->effects[record] = {effect.player, nowUs + kEffectUs};
    if (fresh)
      out.push_back({p::NpcStatus{
          .npc = npc->id, .player = effect.player, .effect = record, .applied = true}});
    if ((record == kStun || record == kEmp) && npc->mode != NpcMode::Held) {
      npc->mode = NpcMode::Staggered;
      npc->modeUntilUs = nowUs + 3'000'000;
    }
    Hit("npc.status-effect");
  }
}

void HostWorld::OnHack(const p::NpcHack &hack, std::uint64_t nowUs, Outbox &out) {
  auto *npc = Find(hack.npc);
  p::NpcHackState state{.npc = hack.npc,
                        .player = hack.player,
                        .action = hack.action,
                        .step = p::HackStep::Started,
                        .uploadMs = hack.uploadMs};
  if (!npc || !npc->Alive()) {
    // Nothing to upload to: its game hears it failed.
    out.push_back({state});
    state.step = p::HackStep::Failed;
    out.push_back({state});
    Hit("npc.upload-failed");
    return;
  }
  out.push_back({state});
  // One upload at a time on a target: a second one waits for the first.
  std::uint64_t start = nowUs;
  for (const auto &upload : m_uploads)
    if (upload.state.npc == hack.npc)
      start = std::max(start, upload.doneUs);
  m_uploads.push_back(
      {state, hack.flags, start + std::uint64_t{std::min(hack.uploadMs, 30'000u)} * 1000});
}

// The refusals of the real host (scripts/tandem/Takedowns.reds OnRequest),
// in its order.
void HostWorld::OnAction(const p::NpcAction &action, std::uint64_t nowUs, const Scene &scene,
                         const SeenPlayer &self, Outbox &out) {
  using Kind = p::NpcActionKind;
  auto *npc = Find(action.npc);
  const auto *asker = action.player == self.id ? &self : scene.Find(action.player);
  const auto kind = action.kind;
  const bool ending = kind == Kind::Takedown || kind == Kind::Knockout || kind == Kind::Animate ||
                      kind == Kind::Finisher;
  std::uint8_t reason = 0;
  if (!npc || !asker) {
    reason = p::kRefusedGone;
  } else if (npc->holder != p::kNoPlayer && npc->holder != action.player && kind != Kind::Release) {
    reason = p::kRefusedHeld;
  } else if (kind == Kind::Grab && npc->body) {
    reason = p::kRefusedGone;
  } else if (ending && npc->mode == NpcMode::Dead) {
    reason = p::kRefusedGone;
  } else if ((kind == Kind::Grab || kind == Kind::PickUp) && asker->heard &&
             Distance(npc->position, asker->position) > 6.f) {
    reason = p::kRefusedTooFar;
  } else if (kind == Kind::Finisher && npc->poise > 0.f &&
             npc->health / npc->spec.health > action.amount + 0.05f) {
    reason = p::kRefusedConditions;
  } else if (kind == Kind::PickUp && !npc->body && npc->holder == p::kNoPlayer) {
    reason = p::kRefusedConditions; // only a body, or one we hold, is carried
  } else if ((kind == Kind::Drop || kind == Kind::Throw) && npc->holder != action.player) {
    reason = p::kRefusedNotYours;
  }
  out.push_back({p::NpcActionReply{
                     .npc = action.npc, .kind = kind, .accepted = reason == 0, .reason = reason},
                 action.player});
  if (reason != 0) {
    constexpr const char *why[] = {"",
                                   "npc.refuse-gone",
                                   "npc.refuse-held",
                                   "npc.refuse-conditions",
                                   "npc.refuse-not-yours",
                                   "npc.refuse-too-far"};
    Hit(why[reason]);
    return;
  }
  const auto hold = [&](p::NpcHoldKind how) {
    npc->holder = action.player;
    npc->hold = how;
    npc->heldSinceUs = nowUs;
    if (npc->Alive())
      npc->mode = NpcMode::Held;
    out.push_back(
        {p::NpcHold{.npc = npc->id, .player = action.player, .how = how, .name = action.name}});
  };
  switch (kind) {
  case Kind::Grab:
    hold(p::NpcHoldKind::Grappled);
    Hit("npc.grab");
    break;
  case Kind::Release:
    if (npc->holder == action.player) {
      Free(*npc, out);
      if (npc->Alive()) {
        npc->mode = NpcMode::Idle;
        Detect(*npc, action.player, nowUs, out);
      }
      Hit("npc.release");
    }
    break;
  case Kind::Takedown:
  case Kind::Knockout:
  case Kind::Animate:
    hold(p::NpcHoldKind::Takedown);
    // A takedown's target bleeds no pool, as vanilla's DefeatTarget (and
    // the real owner, Takedowns.reds Apply) turns it off.
    npc->noPool = true;
    m_endings.push_back({.npc = npc->id,
                         .atUs = nowUs + m_config.takedownUs,
                         .dead = kind == Kind::Takedown,
                         .by = kind == Kind::Animate ? p::kNoPlayer : action.player});
    Hit(kind == Kind::Knockout ? "npc.takedown-knockout" : "npc.takedown");
    break;
  case Kind::Finisher:
    hold(p::NpcHoldKind::Finisher);
    m_endings.push_back({.npc = npc->id,
                         .atUs = nowUs + m_config.takedownUs,
                         .dead = true,
                         .by = action.player,
                         .part = static_cast<std::int8_t>(action.item ? 0 : -1)});
    Hit("npc.finisher");
    break;
  case Kind::PickUp:
    hold(p::NpcHoldKind::Carried);
    Hit("npc.carry");
    break;
  case Kind::Drop:
  case Kind::Throw:
    Free(*npc, out);
    npc->position = asker->position + action.direction * (kind == Kind::Throw ? 0.4f : 0.f);
    npc->goneAtUs = nowUs; // the body lies anew
    if (npc->Alive())
      npc->mode = NpcMode::Alerted;
    Hit(kind == Kind::Throw ? "npc.throw" : "npc.drop");
    break;
  case Kind::Dispose: {
    Free(*npc, out);
    npc->killer = action.player;
    out.push_back(
        {p::NpcGone{.npc = npc->id, .reason = p::kGoneDisposed, .killer = action.player}});
    m_npcs.erase(npc->id);
    Hit("npc.dispose");
    break;
  }
  }
}

void HostWorld::OnNoise(const p::Noise &noise, std::uint64_t nowUs, const Scene &scene,
                        const SeenPlayer &self, Outbox &out) {
  const auto *source = noise.player == self.id ? &self : scene.Find(noise.player);
  if (!source || !source->heard)
    return;
  const float radius = noise.radius > 0.f ? noise.radius : 25.f;
  for (auto &[id, npc] : m_npcs) {
    if (!npc.Alive() || npc.mode == NpcMode::Held || Fights(npc) ||
        Distance(npc.position, source->position) > radius)
      continue;
    // A civilian who hears a V's gunfire calls the police on it: its first
    // time always (Crime: the fuzz's every-type gate), then now and then.
    if (npc.spec.kind == NpcKind::Civilian && noise.stim == kStimGunshot &&
        (!m_crimeUs.contains(noise.player) || m_random.Chance(0.3)))
      Crime(npc, noise.player, p::CrimeKind::Witness, 0.f, nowUs, out);
    npc.awareness[noise.player] = std::max(npc.awareness[noise.player], 0.6f);
    if (npc.mode == NpcMode::Idle || npc.mode == NpcMode::Patrol) {
      npc.mode = NpcMode::Alerted;
      npc.modeUntilUs = nowUs + 6'000'000;
      npc.goal = source->position;
    }
    Hit("npc.hear");
  }
}

void HostWorld::OnShotHit(const p::ShotHit &) { Hit("npc.shot-hit-reported"); }

void HostWorld::React(const SimNpc &npc, p::PlayerId by, std::uint8_t type, const p::Vec3 &way,
                      Outbox &out) {
  out.push_back({p::NpcReaction{.npc = npc.id,
                                .by = by,
                                .type = type,
                                .direction = static_cast<std::int8_t>(m_random.Index(4)),
                                .intensity = static_cast<std::int8_t>(type >= 3 ? 2 : type - 1),
                                .bodyPart = static_cast<std::int8_t>(1 + m_random.Index(6)),
                                .angle = m_random.Between(-kPi, kPi),
                                .way = way}});
}

void HostWorld::Crime(const SimNpc &npc, p::PlayerId by, p::CrimeKind kind, float amount,
                      std::uint64_t nowUs, Outbox &out) {
  // Its witnesses call it in once in a while, a death always.
  auto &last = m_crimeUs[by];
  if (kind != p::CrimeKind::Kill && last != 0 && nowUs - last < 3'000'000)
    return;
  last = nowUs;
  const p::Crime crime{.player = by,
                       .kind = kind,
                       .attackType = kRanged,
                       .amount = kind == p::CrimeKind::Damage ? amount : 1.f,
                       .npc = npc.id,
                       .position = npc.position};
  if (by == m_self) {
    // Our own V's: our own prevention system scores it.
    if (crimeOwnV)
      crimeOwnV(crime);
    Hit("npc.crime-host");
    return;
  }
  // (Only the host's endpoint reports a crime to another player's game.)
  if (!m_config.host)
    return;
  out.push_back({crime});
  Hit("npc.crime-guest");
}

void HostWorld::Scale(std::uint64_t nowUs, const Scene &scene, const SeenPlayer &self,
                      Outbox &out) {
  if (nowUs < m_nextScaleUs)
    return;
  m_nextScaleUs = nowUs + 1'000'000;
  if (!(m_rules.flags & p::kRuleEnemyScaling))
    return;
  // The players near a fighter (scaling.hpp: within 100 m): its health,
  // poise and armour for that many, its fractions kept.
  for (auto &[id, npc] : m_npcs) {
    if (!npc.Alive() || npc.spec.kind == NpcKind::Civilian)
      continue;
    std::uint8_t near = Distance(npc.position, self.position) < 100.f ? 1 : 0;
    for (const auto &[player, seen] : scene.players)
      if (seen.Present() && Distance(npc.position, seen.position) < 100.f)
        ++near;
    near = std::max<std::uint8_t>(near, 1);
    if (near == npc.scale)
      continue;
    npc.scale = near;
    out.push_back({p::NpcScale{.npc = id, .players = near}});
    Hit("npc.scale");
  }
}

void HostWorld::OnRam(const p::NpcRam &ram, std::uint64_t nowUs, Outbox &out) {
  auto *npc = Find(ram.npc);
  if (!npc || !npc->Alive() || npc->mode == NpcMode::Held)
    return;
  Hit("npc.rammed");
  React(*npc, ram.player, (ram.flags & p::kRamLethal) ? p::kReactionRagdoll : 5, ram.velocity, out);
  npc->position = npc->position + ram.velocity * 0.2f;
  npc->mode = NpcMode::Staggered;
  npc->modeUntilUs = nowUs + 2'500'000;
}

void HostWorld::OnDefended(const p::Defended &defended, std::uint64_t nowUs) {
  // Its blow was blocked or parried: it staggers, as vanilla's attacker does.
  auto *npc = Find(defended.npc);
  if (!npc || !npc->Alive() || npc->mode == NpcMode::Held)
    return;
  npc->mode = NpcMode::Staggered;
  npc->modeUntilUs = nowUs + (defended.how == p::DefendKind::Parried ? 2'000'000 : 800'000);
  npc->nextMeleeUs = npc->modeUntilUs + 500'000;
  Hit("npc.defended");
}

void HostWorld::OnHackDone(const p::HackDone &done) {
  // Its upload ran to its end on the V's game: the netrunner's hack is over.
  if (auto *runner = Find(done.npc); runner && runner->Alive())
    Hit("npc.hack-done");
}

void HostWorld::OnCorpseSeen(const p::CorpseSeen &seen, std::uint64_t nowUs) {
  m_restSeen.Heard(seen, nowUs);
}

std::vector<p::RagdollBody> RestOf(std::uint64_t record) {
  for (const auto &spec : HostWorld::DefaultCast())
    if (TweakDBID(spec.record) == record)
      return RestOf(spec.record);
  return {};
}

void HostWorld::OnTraced(const p::HackTraced &traced, std::uint64_t nowUs, Outbox &out) {
  // The trace ran to its end: the netrunner and its squad know where that V is.
  auto *runner = Find(traced.npc);
  if (!runner || !runner->Alive())
    return;
  const auto at = runner->position;
  for (auto &[id, npc] : m_npcs)
    if (npc.Alive() && npc.spec.kind != NpcKind::Civilian && npc.mode != NpcMode::Held &&
        Distance(npc.position, at) < 40.f)
      Detect(npc, traced.player, nowUs, out);
  Hit("npc.traced");
}

void HostWorld::OnWeakSpot(const p::WeakSpotHit &hit, std::uint64_t nowUs, Outbox &out) {
  // The proxy's weak spot lost that share on the shooter's game: ours too.
  auto *npc = Find(hit.npc);
  if (!npc || !npc->Alive() || hit.index >= npc->spots.size())
    return;
  auto &spot = npc->spots[hit.index];
  if (spot == 0)
    return;
  spot = static_cast<std::uint8_t>(std::max(0.f, static_cast<float>(spot) - hit.drain));
  Hit("npc.weak-spot-hit");
  if (spot == 0 && std::erase(npc->bossEffects, kMasked) > 0)
    Hit("npc.boss-unmasked");
  SayBoss(*npc, nowUs, out);
}

void HostWorld::SkipTo(std::int32_t gameSeconds) {
  // The session agreed to skip: our clock is there, said with the next World.
  m_gameSeconds = gameSeconds;
  m_nextWorldUs = 0;
  Hit("world.time-skip");
}

void HostWorld::OnPlayerLeft(p::PlayerId player, std::uint64_t nowUs, Outbox &out) {
  for (auto &[id, npc] : m_npcs) {
    npc.awareness.erase(player);
    npc.detected &= static_cast<std::uint8_t>(~Bit(player));
    if (npc.target == player)
      npc.target = p::kNoPlayer;
    if (npc.holder != player)
      continue;
    // The endpoint told everyone it is free; ours is free too.
    npc.holder = p::kNoPlayer;
    npc.hold = p::NpcHoldKind::None;
    if (npc.Alive()) {
      npc.mode = NpcMode::Alerted;
      npc.modeUntilUs = nowUs + 4'000'000;
    }
    Hit("npc.freed-on-leave");
  }
  std::erase_if(m_endings, [&](const Ending &ending) { return ending.by == player; });
  (void)out;
}

void HostWorld::LetGo(p::NpcId id, std::uint64_t nowUs) {
  auto *npc = Find(id);
  if (!npc || npc->holder == p::kNoPlayer)
    return;
  // The endpoint told everyone it is free; ours is free too (as on a leave).
  const auto by = npc->holder;
  npc->holder = p::kNoPlayer;
  npc->hold = p::NpcHoldKind::None;
  if (npc->Alive()) {
    npc->mode = NpcMode::Alerted;
    npc->modeUntilUs = nowUs + 4'000'000;
  }
  std::erase_if(m_endings,
                [&](const Ending &ending) { return ending.npc == id && ending.by == by; });
  Hit("npc.freed-on-leave");
}

bool HostWorld::Give(p::NpcId id, p::PlayerId to, p::NpcHandoverState &state) {
  const auto *npc = Find(id);
  if (!npc || !npc->Alive() || npc->holder != p::kNoPlayer || npc->spec.boss)
    return false;
  state = {.npc = id,
           .to = to,
           .position = npc->position,
           .yaw = npc->yaw,
           .health = npc->spec.health > 0.f ? npc->health / npc->spec.health : 1.f,
           .poise = npc->spec.poise > 0.f ? npc->poise / npc->spec.poise : 1.f,
           .target = npc->target};
  if (npc->target != p::kNoPlayer)
    state.hostileTo = static_cast<std::uint8_t>(1u << ((npc->target - 1) & 7));
  Release(id);
  Hit("npc.given");
  return true;
}

void HostWorld::Adopt(const p::NpcHandoverState &state, const p::NpcSpawn &spawn,
                      std::uint64_t nowUs) {
  SimNpc npc;
  npc.id = state.npc;
  // Its kind by its record (what it carried for a quest stays with its own
  // game's word: a quest NPC is never handed over).
  npc.spec = m_config.cast.front();
  for (auto it = m_config.cast.rbegin(); it != m_config.cast.rend(); ++it)
    if (TweakDBID(it->record) == spawn.record && it->questItem.empty())
      npc.spec = *it;
  // A blind hand-over (its owner left, or its world was rebuilt) has no
  // state: where the record last had it.
  const bool blind = (state.flags & p::kHandoverBlind) != 0;
  npc.position = blind ? spawn.position : state.position;
  npc.home = npc.goal = npc.position;
  npc.yaw = blind ? spawn.yaw : state.yaw;
  npc.health = npc.spec.health * (state.health >= 0.f ? std::min(state.health, 1.f) : 1.f);
  npc.poise = npc.spec.poise * (state.poise >= 0.f ? std::min(state.poise, 1.f) : 1.f);
  npc.mode = state.target != p::kNoPlayer ? NpcMode::Alerted : NpcMode::Idle;
  npc.target = state.target;
  npc.modeUntilUs = nowUs + 4'000'000;
  npc.anim = {.npc = npc.id};
  m_npcs[npc.id] = std::move(npc);
  Hit("npc.taken");
}

void HostWorld::Held(p::NpcId id, const p::NpcHold &hold, std::uint64_t nowUs) {
  auto *npc = Find(id);
  if (!npc || hold.player == p::kNoPlayer)
    return;
  npc->holder = hold.player;
  npc->hold = hold.how;
  npc->heldSinceUs = nowUs;
  if (npc->Alive())
    npc->mode = NpcMode::Held;
}

void HostWorld::Release(p::NpcId id) {
  m_npcs.erase(id);
  std::erase_if(m_uploads, [&](const Upload &upload) { return upload.state.npc == id; });
  std::erase_if(m_endings, [&](const Ending &ending) { return ending.npc == id; });
}

void HostWorld::Forget() {
  m_npcs.clear();
  m_restSeen.Clear();
  m_uploads.clear();
  m_endings.clear();
  m_bubbles.Clear();
  m_crimeUs.clear();
  m_waveAtUs = 0;
  m_fought = false;
  m_everSpawned = false; // the next session's world streams in at once
  m_awarenessShown = false;
  m_paused = false;
  // Our NPCs' strikes still held name the session's NPCs: none for the next
  // (a held one went to a host come back before it announced that id:
  // sim-fuzz --players 3, seed 4020).
  m_crossStrikes.Clear();
}

void HostWorld::Rebuild(std::uint64_t nowUs, Outbox &out) {
  for (auto &[id, npc] : m_npcs) {
    Free(npc, out);
    if (npc.Alive())
      Remove(npc, p::kGoneAway, out);
    else
      out.push_back({p::NpcGone{.npc = id, .reason = p::kGoneAway}});
  }
  m_npcs.clear();
  m_restSeen.Clear();
  m_uploads.clear();
  m_endings.clear();
  m_bubbles.Clear();
  m_crossStrikes.Clear(); // their attackers went with them
  // The place we came to has its own people, once it has streamed in.
  m_waveAtUs = nowUs + 2'000'000;
  m_nextStatesUs = nowUs + 500'000;
  Hit("world.rebuilt");
}

std::string HostWorld::Check(const Endpoint &endpoint) const {
  const auto &shared = endpoint.SharedNpcs();
  for (const auto &[id, npc] : m_npcs) {
    if (npc.Alive() != shared.contains(id))
      return std::format("npc {} is {} in the world and {} in the session's record", id,
                         NameOf(npc.mode), shared.contains(id) ? "shared" : "not shared");
    if (!npc.Alive())
      continue; // a body's hold ends with its NPC in the record
    const auto held = endpoint.NpcHolds().find(id);
    const auto holder = held == endpoint.NpcHolds().end() ? p::kNoPlayer : held->second.player;
    if (holder != npc.holder)
      return std::format("npc {} is held by player {} in the world and by player {} in the "
                         "session's record",
                         id, npc.holder, holder);
  }
  for (const auto &[id, spawn] : shared)
    if (endpoint.NpcOwner(id) == endpoint.You() && !m_npcs.contains(id))
      return std::format("npc {} is in the session's record and not in the world", id);
  return {};
}
} // namespace tandem::sim
