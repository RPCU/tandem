#include "tandem/sim/player.hpp"

#include "tandem/devices.hpp"
#include "tandem/movement.hpp"
#include "tandem/optics.hpp"
#include "tandem/pose.hpp"
#include "tandem/props.hpp"
#include "tandem/races.hpp"
#include "tandem/remote_views.hpp"
#include "tandem/revive.hpp"
#include "tandem/scene.hpp"

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>

namespace tandem::sim {
namespace {
namespace p = proto;

constexpr std::uint64_t kSecond = 1'000'000;
constexpr std::uint64_t kNever = std::numeric_limits<std::uint64_t>::max() / 2;
constexpr std::uint8_t kStimGunshot = 28; // gamedataStimType, as tandem-peer --shoot
constexpr std::uint8_t kAttackRanged = 10, kAttackMelee = 7, kAttackExplosion = 3;

struct Hack {
  const char *action, *effect;
};
// Records of 2.51's TweakDB (tools/records-2.51.txt): its short circuit is
// Overload, its system collapse starts at level 3; no EMP or short circuit
// record of their own.
constexpr Hack kHacks[] = {{"QuickHack.BlindHack", "BaseStatusEffect.Blind"},
                           {"QuickHack.OverloadLvl1Hack", "BaseStatusEffect.EMP"},
                           {"QuickHack.SystemCollapseLvl3Hack", "BaseStatusEffect.Unconscious"},
                           {"QuickHack.OverloadHack", "BaseStatusEffect.Stun"}};

std::uint8_t Bit(p::PlayerId player) {
  return player >= 1 && player <= 8 ? static_cast<std::uint8_t>(1u << (player - 1)) : 0;
}

constexpr float kPropFriction = 3.f; // m/s² a kicked prop slows by on the ground
constexpr float kPropReach = 1.6f;   // a V kicks a prop this close
constexpr float kTurretReach = 2.f;  // and takes a turret this close (a recorded stride's)
} // namespace

std::vector<FieldObject> FieldProps(const p::Vec3 &start) {
  // Bins and crates of the field: their placed entities' static ids.
  constexpr std::uint64_t kBase = 0x0A11'0000'0000'0000ull;
  // A pile of trash, a world node of three bodies (no entity: named by its
  // setup's pose, as every game names it), and a lone bag.
  const auto pile = start + p::Vec3{-7.f, 3.f, 0.f}, bag = start + p::Vec3{4.f, -9.f, 0.f};
  const auto pileId = props::NodeId(pile, {0.f, 0.f, 0.f, 1.f});
  const auto bagId = props::NodeId(bag, {0.f, 0.f, 0.38268343f, 0.9238795f});
  return {{kBase + 1, start + p::Vec3{6.f, 4.f, 0.f}},
          {kBase + 2, start + p::Vec3{-5.f, 9.f, 0.f}},
          {kBase + 3, start + p::Vec3{10.f, -6.f, 0.f}},
          {kBase + 4, start + p::Vec3{-8.f, -7.f, 0.f}},
          {kBase + 5, start + p::Vec3{2.f, 14.f, 0.f}},
          {pileId, pile, 0, true},
          {pileId, pile + p::Vec3{0.4f, 0.1f, 0.f}, 1, true},
          {pileId, pile + p::Vec3{-0.3f, 0.3f, 0.f}, 2, true},
          {bagId, bag, 0, true}};
}

std::vector<p::Vec3> FieldTurrets(const p::Vec3 &start) {
  // Two spawned turrets: no id every game knows, only their place.
  return {start + p::Vec3{14.f, 10.f, 0.5f}, start + p::Vec3{-18.f, 12.f, 0.5f}};
}

p::Vec3 FieldCamera(const p::Vec3 &start) { return start + p::Vec3{4.f, 30.f, 6.f}; }

SimV::SimV(const Persona &persona, Config config, Random random, Coverage *coverage, Motion *motion)
    : m_persona(persona), m_config(std::move(config)), m_random(random), m_coverage(coverage),
      m_motion(motion) {
  m_body.position = m_goalAt = m_config.start;
  m_self.heard = true;
  m_self.position = m_body.position;
  for (const auto &prop : FieldProps(m_config.start))
    m_props[{prop.entity, prop.part}] = {.position = prop.position, .node = prop.node};
  if (m_coverage) {
    for (std::size_t goal = 0; goal < static_cast<std::size_t>(Goal::Count); ++goal)
      if (m_persona.weights[goal] > 0.f)
        m_coverage->Declare(std::string("v.") + NameOf(static_cast<Goal>(goal)));
    for (const char *feature : {"v.hit-by-npc",
                                "v.shot-at",
                                "v.shot-hit",
                                "v.hacked",
                                "v.area-hit",
                                "v.down",
                                "v.out",
                                "v.respawn",
                                "v.revived",
                                "v.revive-other",
                                "v.being-revived",
                                "v.turret-turn",
                                "v.turret-race",
                                "v.car-run",
                                "v.first-ride",
                                "v.car-run-chase",
                                "v.car-run-near",
                                "v.first-grenade",
                                "v.node-kick",
                                "v.pieces-kicked",
                                "v.traffic-shot",
                                "v.first-look",
                                "v.burst",
                                "v.burst-held",
                                "v.race-start",
                                "v.race-join",
                                "v.race-seated",
                                "v.race-checkpoint",
                                "v.race-over",
                                "v.prop-push-late",
                                "v.answer-call",
                                "v.suggest",
                                "v.text-reply",
                                "v.regroup-yes",
                                "v.regroup-no",
                                "v.take-item",
                                "v.item-taken",
                                "v.item-lost",
                                "v.refused",
                                "v.finisher",
                                "v.carry",
                                "v.dispose",
                                "v.hack-landed",
                                "v.car-hacked",
                                "v.epoch",
                                "v.strike",
                                "v.melee",
                                "v.headshot",
                                "v.grab",
                                "v.takedown-lethal",
                                "v.takedown-knockout",
                                "v.summon-car",
                                "v.car-arrived",
                                "v.car-parked",
                                "v.car-gone",
                                "v.saw-own-car",
                                "v.saw-remote-view",
                                "v.saw-remote-drive",
                                "v.prop-simulated",
                                "v.prop-pushed-to-owner",
                                "v.prop-push-taken",
                                "v.prop-push-refused",
                                "v.prop-rest",
                                "v.prop-held",
                                "v.prop-broke",
                                "v.turret-held",
                                "v.turret-seen",
                                "v.heard-voice",
                                "v.heard-voice-trigger",
                                "v.heard-voice-line",
                                "v.heard-boss",
                                "v.boss-ai",
                                "v.scripted-kill",
                                "v.open-world-credit",
                                "v.bail",
                                "v.driver-combat",
                                "v.mounted-fire",
                                "v.car-damaged",
                                "v.gunner-asked",
                                "v.gunner",
                                "v.gunner-heard",
                                "v.bump",
                                "v.bumped",
                                "v.ram",
                                "v.traffic-hit",
                                "v.traffic-hack",
                                "v.car-shot",
                                "v.claim",
                                "v.claimed",
                                "v.claim-lost",
                                "v.chased"})
      m_coverage->Declare(feature);
    if (m_persona.Weight(Goal::Roam) > 0.f)
      m_coverage->Declare("v.roam-far");
    // (A host's V too: a boss or a netrunner a guest's world runs.)
    for (const char *feature : {"v.weak-spot", "v.traced", "v.hack-done"})
      m_coverage->Declare(feature);
    if (m_persona.worstMoments)
      for (const char *feature :
           {"v.chaos-strike-at-rebuild", "v.chaos-grab-dead", "v.chaos-grab-held",
            "v.chaos-early-release", "v.chaos-turret-taken", "v.turret-refused",
            "v.chaos-kick-at-worst"})
        m_coverage->Declare(feature);
  }
}

// Chaos, as another game stands still (a load, a death screen): a kick at
// the prop nearest, legal at the worst time (the push goes to the game that
// runs our area: standing still, it answers late).
void SimV::KickAtWorst(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  const bool free = m_task.goal != Goal::Takedown && m_task.goal != Goal::Turret &&
                    m_task.goal != Goal::PushProp && m_self.seat.vehicle == 0 && !m_paused &&
                    m_self.place == p::Place::City;
  if (!free || nowUs < m_chaosKickUs || !NearProp())
    return;
  m_chaosKickUs = nowUs + 5 * kSecond;
  Finish(nowUs, out);
  Begin(Goal::PushProp, nowUs, scene, out);
  Hit("v.chaos-kick-at-worst");
}

// The walk to a place, in real time, at half a run (a busy machine's ticks
// lag): a task's own time is paced, its walk is not.
std::uint64_t SimV::WalkUs(const p::Vec3 &to) const {
  return static_cast<std::uint64_t>(Distance(to, m_body.position) / 2.f * 1e6f);
}

std::uint64_t SimV::Seconds(float low, float high) {
  const float scale = std::max(m_persona.tempo * m_config.pace, 0.05f);
  return static_cast<std::uint64_t>(m_random.Between(low, high) / scale * 1e6f);
}

void SimV::Introduce(Outbox &out) const {
  // A look of its own (Config::look: by default the body alone).
  auto look = m_config.look;
  look.player = {};
  look.revision = 0;
  out.push_back({std::move(look)});
  out.push_back({p::Held{.right = m_held}});
  if (m_self.life != p::Life::Up)
    out.push_back({p::Vitals{.life = m_self.life}});
}

void SimV::Rejoined(std::uint64_t nowUs) {
  m_replyUs = 0;
  m_race.reset();
  m_self.life = p::Life::Up;
  m_self.seat = {};
  m_self.abilities = 0;
  m_self.timeScale = 1.f;
  m_self.stealth = 0;
  m_self.visibility = 1.f;
  m_self.place = p::Place::City;
  m_self.transit = p::TransitKind::None;
  m_health = 100.f;
  m_held = 0;
  m_car.reset();
  m_ownCar.reset();
  m_summoning = m_remote = false;
  m_heardOpenWorld = false;
  m_traces.clear();
  m_turret = 0;
  m_turretRefused = false;
  for (auto &[key, prop] : m_props)
    prop.speaker = 0; // nobody else's word holds it in a new session
  m_crouch = m_paused = false;
  m_reviving.reset();
  m_claimed.clear();
  m_seenItems.clear();
  m_brokenGuard.clear();
  m_lastCall = 0;
  m_lastHub = -1;
  m_answerUs = m_suggestUs = 0;
  m_aloneDownUs = 0;
  m_task = {.goal = Goal::Follow, .startUs = nowUs, .untilUs = nowUs + Seconds(2.f, 4.f)};
  m_goal = Goal::Follow;
}

void SimV::SaveLoaded(std::uint64_t nowUs, Outbox &out) {
  const bool wasUp = m_self.life == p::Life::Up;
  Rejoined(nowUs);
  m_stillUntilUs = nowUs + Seconds(1.5f, 2.5f); // its loading screen
  Introduce(out);
  // The game's new scripts send their seat at their first tick, sent or not
  // before (Seats.reds: m_sentSeat starts false): on foot. Without it the
  // session kept our V in the seat it had before the load, in the car of a
  // player who may leave since (sim-fuzz --players 4, seed 5019: the host's
  // seat named player 2, gone, to a guest joining again).
  out.push_back({p::Seat{}});
  if (!wasUp)
    out.push_back({p::Vitals{.life = p::Life::Up}});
}

void SimV::Hold(std::uint64_t right, Outbox &out) {
  if (right == m_held)
    return;
  m_held = right;
  out.push_back({p::Held{.right = right}});
}

void SimV::SetLife(p::Life life, std::uint64_t nowUs, Outbox &out) {
  if (m_self.life == life)
    return;
  m_self.life = life;
  m_lifeUs = nowUs;
  m_aloneDownUs = 0;
  out.push_back({p::Vitals{.life = life}});
  if (life != p::Life::Up) {
    // Whatever it was doing stops: it lies there (a revive it held is called
    // off, as the game's hold is when our V goes down).
    Finish(nowUs, out);
    StopReviving(out);
    m_goal = Goal::GoDown;
    m_task = {.goal = Goal::GoDown, .startUs = nowUs, .untilUs = kNever};
    Hit(life == p::Life::Down ? "v.down" : "v.out");
  }
}

void SimV::StopReviving(Outbox &out) {
  if (!m_reviving)
    return;
  out.push_back({p::Revive{.target = m_reviving->first, .step = p::ReviveStep::Cancel}});
  m_reviving.reset();
}

void SimV::Hurt(float damage, bool cannotKill, std::uint64_t nowUs, const Scene &scene,
                Outbox &out) {
  if (m_self.life != p::Life::Up || m_self.place != p::Place::City)
    return;
  m_health -= damage;
  m_hurtUs = nowUs;
  // A hit lets go of a revive, as the game's hold does (revive::HoldOf).
  if (damage >= revive::kHitBy)
    StopReviving(out);
  if (m_health > 0.f)
    return;
  // On the car run, and while it waits for it, a hit leaves it standing: the
  // street's fights downed every one before its car (the every-type gate).
  // So does the turret race, the host's hold and a guest's turn till the
  // host refused it: a down ended either before TurretBusy (a hostile
  // guest's grenade and bursts woke the field's NPCs, #867).
  const bool turretRace =
      m_turretRace || (m_task.goal == Goal::Turret && !m_turretAnswered &&
                       scene.self != scene.host && m_persona.Weight(Goal::Turret) > 0.f);
  if (cannotKill || m_carRun || (m_persona.carRun && !m_carRunDone) || turretRace) {
    m_health = 1.f;
    return;
  }
  m_health = 0.f;
  SetLife(scene.AnyoneElseUp() ? p::Life::Down : p::Life::Out, nowUs, out);
}

void SimV::Travel(const p::Vec3 &to, std::uint8_t reason, std::uint64_t nowUs, Outbox &out) {
  if (m_self.seat.vehicle != 0) {
    out.push_back({p::Seat{}});
    m_self.seat = {};
  }
  // Our summoned car stays behind, and the game despawns it: no car out.
  m_car.reset();
  m_summoning = m_remote = false;
  CarGone(out);
  m_motion->Teleport(m_body, to);
  m_goalAt = to;
  out.push_back({p::Epoch{.reason = reason}});
  m_rebuilt = true;
  m_stillUntilUs = nowUs + Seconds(1.5f, 2.5f); // its loading screen
  Hit("v.epoch");
}

void SimV::SayCar(std::uint8_t flags, Outbox &out) {
  if (!m_car)
    return;
  p::OwnCar car{.vehicle = TweakDBID(m_config.car),
                .flags = flags,
                .position = m_car->position,
                .orientation = QuatOfYaw(m_car->yaw)};
  if (m_ownCar && *m_ownCar == car)
    return;
  m_ownCar = car;
  out.push_back({car});
}

void SimV::CarGone(Outbox &out) {
  if (!m_ownCar)
    return;
  m_ownCar.reset();
  out.push_back({p::OwnCar{}});
  Hit("v.car-gone");
}

void SimV::GetIn(Outbox &out) {
  m_summoning = false;
  m_self.seat = {
      .vehicle = TweakDBID(m_config.car), .seat = CName("seat_front_left"), .owner = m_self.id};
  out.push_back({m_self.seat});
  if (m_random.Chance(0.5))
    out.push_back(
        {p::VehicleRadio{.on = true, .station = static_cast<std::int8_t>(m_random.Index(14))}});
}

std::optional<props::Key> SimV::NearProp(bool nodes) const {
  std::optional<props::Key> best;
  float bestDistance = 40.f;
  for (const auto &[key, prop] : m_props) {
    if (prop.broken || (nodes && !prop.node))
      continue;
    const float distance = Distance(prop.position, m_body.position);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = key;
    }
  }
  return best;
}

// Our turn at a field turret another V holds: our hands on it (refused while
// the other holds it: TurretBusy from the host).
void SimV::TurretTurn(const p::Vec3 &place, std::uint64_t entity, std::uint64_t nowUs,
                      const Scene &scene, Outbox &out) {
  Begin(Goal::Turret, nowUs, scene, out);
  m_task.where = place;
  m_task.entity = entity;
  m_task.untilUs = nowUs + Seconds(2.f, 4.f) + WalkUs(place);
  Hit("v.turret-turn");
}

std::optional<p::Vec3> SimV::NearTurret(const Scene &scene) const {
  std::optional<p::Vec3> free;
  for (const auto &place : FieldTurrets(m_config.start)) {
    if (Distance(place, m_body.position) > 50.f)
      continue;
    if (devices::PlaceKey(place) == m_refusedTurret && m_lastUs < m_refusedUntilUs)
      continue; // refused it a moment ago
    // Another V holds it (its hands heard, or its view on it): chaos goes
    // for that one first (the host refuses it).
    const auto key = devices::PlaceKey(place);
    const bool held =
        scene.turrets.contains(key) || std::ranges::any_of(scene.players, [&](const auto &entry) {
          const auto &busy = entry.second.activity;
          return busy.kind == p::ActivityKind::Remote && busy.device == key &&
                 busy.entry == static_cast<std::uint32_t>(p::RemoteSort::Turret);
        });
    if (held && m_persona.worstMoments)
      return place;
    if (!held && !free)
      free = place;
  }
  return free;
}

const SeenNpc *SimV::Target(const Scene &scene, bool forTakedown) const {
  const SeenNpc *best = nullptr;
  float bestDistance = forTakedown ? 40.f : 55.f;
  for (const auto &[id, npc] : scene.npcs) {
    if (!npc.live || npc.body || npc.holder != p::kNoPlayer)
      continue;
    if (forTakedown && (npc.detected & Bit(m_self.id)))
      continue; // it sees us coming
    if (!forTakedown && !m_persona.hostile && npc.detected == 0 && m_health >= 100.f)
      continue; // not in a fight: left alone
    const float distance = Distance(npc.position, m_body.position);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = &npc;
    }
  }
  return best;
}

bool SimV::Possible(Goal goal, const Scene &scene) const {
  const auto *partner = scene.Partner();
  const bool near =
      partner && partner->Present() && Distance(partner->position, m_body.position) < 30.f;
  const bool seated = m_self.seat.vehicle != 0;
  switch (goal) {
  case Goal::Follow:
    return partner && partner->Present();
  case Goal::Fight:
  case Goal::Hack:
    return Target(scene, false) != nullptr;
  case Goal::Takedown:
    return Target(scene, true) != nullptr;
  case Goal::Drive:
    return !seated;
  case Goal::Ride:
    // (A car its driver drives remotely has nobody at its wheel to ride with.)
    return !seated && partner && partner->Driving() && partner->Seated() &&
           Distance(partner->position, m_body.position) < 25.f;
  case Goal::Turret:
    return !seated && NearTurret(scene).has_value();
  case Goal::PushProp:
    return !seated && NearProp().has_value();
  case Goal::RemoteView:
    return !seated;
  case Goal::Optics:
    // Its partner's eyes, near enough, not looking through another's.
    return !seated && partner && partner->Present() &&
           optics::TargetOf(partner->activity) == p::kNoPlayer &&
           Distance(partner->position, m_body.position) < optics::kReach;
  case Goal::RemoteDrive:
    return !seated && m_ownCar && Distance(m_ownCar->position, m_body.position) < 120.f;
  case Goal::Regroup:
    return partner != nullptr;
  case Goal::Roam:
    return !seated && partner && partner->Present();
  case Goal::DropItem:
  case Goal::Grenade:
    return near;
  case Goal::LootQuest:
    return m_seeds < 16;
  case Goal::GoDown:
    return scene.AnyoneElseUp() || m_persona.worstMoments;
  case Goal::CarHack:
    // The car the partner drives, a world vehicle near us, or (hostile) the
    // partner's car parked near.
    return (partner && partner->Driving() && partner->seat.vehicle != 0) ||
           NearCar(scene, 40.f) != nullptr ||
           (m_persona.hostile && partner && partner->ownCar &&
            Distance(partner->ownCar->position, m_body.position) < 40.f);
  case Goal::Steal:
    return !seated && (NearCar(scene, 40.f) != nullptr || NearCar(scene, 60.f, true) != nullptr);
  case Goal::Dial:
    return !m_config.host;
  case Goal::Elsewhere:
    return !m_config.host; // the host's other worlds are its story's
  default:
    return true;
  }
}

void SimV::Pick(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  std::array<float, static_cast<std::size_t>(Goal::Count)> weights{};
  float total = 0.f;
  for (std::size_t i = 0; i < weights.size(); ++i) {
    const auto goal = static_cast<Goal>(i);
    weights[i] = Possible(goal, scene) ? m_persona.Weight(goal) : 0.f;
    total += weights[i];
  }
  // A loner goes to its own region first.
  if (m_persona.region > 0.f && !m_rebuilt && m_task.startUs == 0) {
    Begin(Goal::FastTravel, nowUs, scene, out);
    return;
  }
  // The turret race: the host's first pick once a guest is near takes a
  // field turret (if it likes turrets and one is near), for a guest that
  // likes turrets to want its turn and be refused (TurretBusy; the fuzz's
  // every-type gate); run once more when a down or a load cuts its hold
  // short.
  if (const auto *partner = scene.Partner();
      !m_turretRaceDone && m_turretRaces < 2 && scene.self == scene.host && partner &&
      partner->Present() && Distance(partner->position, m_body.position) < 40.f &&
      weights[static_cast<std::size_t>(Goal::Turret)] > 0.f) {
    ++m_turretRaces;
    Begin(Goal::Turret, nowUs, scene, out);
    m_turretRace = true;
    Hit("v.turret-race");
    return;
  }
  // ...and a guest that heard the host's hands on it while busy (in a seat,
  // a menu, a load): its turn is its next pick.
  if (m_raceTurret && !m_turretAnswered && scene.self != scene.host && m_self.seat.vehicle == 0 &&
      weights[static_cast<std::size_t>(Goal::Turret)] > 0.f) {
    const auto [place, entity] = *m_raceTurret;
    m_raceTurret.reset();
    TurretTurn(place, entity, nowUs, scene, out);
    return;
  }
  // The car run (a V that lives in cars: speedrunner): its first pick once
  // its partner is near. The host drives its car and waits at the wheel; a
  // guest steals a car of the host's street (TrafficClaim) and drives it
  // into the host's (VehicleBump): the fuzz's every-type gate. Till then
  // (no partner yet, no car to steal) it wanders near, twelve times at most.
  if (m_persona.carRun && !m_carRunDone) {
    const auto *partner = scene.Partner();
    // (A guest's car to steal from farther: any of the host's street within
    // 90 m, sprinting.)
    const bool host = scene.self == scene.host;
    const auto goal = host ? Goal::Drive : Goal::Steal;
    if (partner && partner->Present() && Distance(partner->position, m_body.position) < 60.f &&
        m_persona.Weight(goal) > 0.f && m_self.seat.vehicle == 0 &&
        (host || NearCar(scene, 90.f) != nullptr)) {
      m_carRunDone = true;
      m_carRun = true; // before Begin: a steal's car from farther
      Begin(goal, nowUs, scene, out);
      m_task.untilUs = std::max(m_task.untilUs, nowUs + 25 * kSecond);
      Hit("v.car-run");
      return;
    }
    if (m_carRunWaits < 12 && m_self.seat.vehicle == 0) {
      ++m_carRunWaits;
      Begin(Goal::Wander, nowUs, scene, out);
      return;
    }
  }
  // A guest that likes riding, its partner at the wheel near (the car run's
  // host waits there): its first ride, the gunner seat asked (GunnerRequest,
  // GunnerAim: the every-type gate).
  if (!m_rodeOnce && scene.self != scene.host &&
      weights[static_cast<std::size_t>(Goal::Ride)] > 0.f) {
    m_rodeOnce = true;
    Begin(Goal::Ride, nowUs, scene, out);
    m_firstRide = true;
    Hit("v.first-ride");
    return;
  }
  // Hostile, a guest: a world node's body near kicked till one breaks (three
  // tries at most); its pieces' kick then goes to the game that runs the
  // area, which refuses it (Props; PropRefused: the every-type gate).
  if (m_persona.hostile && !m_nodeBroke && m_nodeKicks < 3 && scene.self != scene.host &&
      m_self.seat.vehicle == 0 && weights[static_cast<std::size_t>(Goal::PushProp)] > 0.f &&
      NearProp(true)) {
    ++m_nodeKicks;
    Begin(Goal::PushProp, nowUs, scene, out);
    Hit("v.node-kick");
    return;
  }
  // A V that looks through its partner's eyes: its first two picks it may
  // make, 10 s apart (the first may come before the link holds), are looks
  // (OpticsView: the every-type gate).
  if (m_looks < 2 && nowUs >= m_nextLookUs &&
      weights[static_cast<std::size_t>(Goal::Optics)] > 0.f && Possible(Goal::Optics, scene)) {
    ++m_looks;
    m_nextLookUs = nowUs + 10 * kSecond;
    Begin(Goal::Optics, nowUs, scene, out);
    Hit("v.first-look");
    return;
  }
  if (total <= 0.f) {
    Begin(Goal::Wander, nowUs, scene, out);
    return;
  }
  float pick = m_random.Between(0.f, total);
  for (std::size_t i = 0; i < weights.size(); ++i) {
    pick -= weights[i];
    if (weights[i] > 0.f && pick <= 0.f) {
      Begin(static_cast<Goal>(i), nowUs, scene, out);
      return;
    }
  }
  Begin(Goal::Wander, nowUs, scene, out);
}

void SimV::Begin(Goal goal, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  const auto *partner = scene.Partner();
  m_goal = goal;
  m_task = {.goal = goal, .startUs = nowUs, .nextUs = nowUs};
  m_gait = Gait::Walk;
  m_crouch = false;
  Hit(std::string("v.") + NameOf(goal));
  const auto lasts = [&](float low, float high) { m_task.untilUs = nowUs + Seconds(low, high); };
  const auto front = m_body.position + Forward(m_body.yaw) * 1.5f;
  switch (goal) {
  case Goal::Follow:
    lasts(8.f, 20.f);
    break;
  case Goal::Wander:
    lasts(8.f, 20.f);
    m_task.step = -1; // a point to go to comes first
    break;
  case Goal::Fight: {
    lasts(10.f, 25.f);
    const auto *npc = Target(scene, false);
    m_task.npc = npc ? npc->id : 0;
    m_task.melee = m_random.Chance(0.35);
    Hold(TweakDBID(m_task.melee ? m_config.blade : m_config.gun), out);
    m_gait = Gait::Run;
    break;
  }
  case Goal::Hack: {
    lasts(5.f, 9.f);
    const auto *npc = Target(scene, false);
    m_task.npc = npc ? npc->id : 0;
    m_task.step = static_cast<int>(m_random.Index(std::size(kHacks)));
    out.push_back(
        {p::NpcHack{.npc = m_task.npc,
                    .action = TweakDBID(kHacks[m_task.step].action),
                    .uploadMs = 1500,
                    .flags = m_random.Chance(0.5) ? p::kUploadTraceable : std::uint8_t{0}}});
    break;
  }
  case Goal::Takedown: {
    lasts(15.f, 25.f);
    const auto *npc = Target(scene, true);
    m_task.npc = npc ? npc->id : 0;
    m_crouch = true;
    m_self.stealth = p::kStealthCrouch;
    out.push_back({p::Stealth{.flags = p::kStealthCrouch, .visibility = 1.f}});
    break;
  }
  case Goal::Sandevistan:
    lasts(4.f, 6.f);
    m_self.abilities = p::kTimeSandevistan;
    m_self.timeScale = 0.25f;
    out.push_back({p::TimeEffect{.abilities = p::kTimeSandevistan, .scale = 0.25f}});
    break;
  case Goal::Drive: {
    lasts(20.f, 40.f);
    m_carSpeed = 0.f;
    m_carHealth = 1.f;
    m_task.step = -1;
    // Our car parked near: we walk to it. (The car run's is out beside us
    // at once.)
    if (!m_carRun && m_ownCar && Distance(m_ownCar->position, m_body.position) < 30.f) {
      m_car = Body{.position = m_ownCar->position, .yaw = YawOf(m_ownCar->orientation)};
      m_task.step = -3;
      m_goalAt = m_car->position;
      break;
    }
    // Summoned (garage.md 1a): it comes from down the street on its own,
    // our stream is it while we sit in nothing.
    if (!m_carRun && m_random.Chance(0.6)) {
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_car =
          Body{.position = m_body.position + p::Vec3{std::cos(angle), std::sin(angle), 0.f} * 35.f};
      m_car->yaw = YawTo(m_car->position, m_body.position);
      m_summoning = true;
      m_task.step = -2;
      m_goalAt = m_body.position;
      SayCar(p::kOwnCarMoving, out);
      Hit("v.summon-car");
      break;
    }
    // Already out beside us (AlreadySummoned): its honk, then in.
    m_car = m_body;
    SayCar(p::kOwnCarArrived, out);
    GetIn(out);
    break;
  }
  case Goal::Ride:
    lasts(15.f, 30.f);
    m_task.who = partner->id;
    m_self.seat = {
        .vehicle = partner->seat.vehicle, .seat = CName("seat_front_right"), .owner = partner->id};
    out.push_back({m_self.seat});
    break;
  case Goal::FastTravel: {
    lasts(6.f, 10.f);
    // Somewhere far: a loner's own region, else across the map.
    const float angle = m_random.Between(0.f, 2.f * kPi);
    const float range = m_persona.region > 0.f ? m_persona.region : m_random.Between(300.f, 800.f);
    const p::Vec3 anchor = m_persona.region > 0.f ? m_config.start : m_body.position;
    Travel(anchor + p::Vec3{std::cos(angle) * range, std::sin(angle) * range, 0.f},
           p::kEpochFastTravel, nowUs, out);
    m_task.where = m_body.position;
    m_task.step = 0;
    break;
  }
  case Goal::Roam: {
    // Far from the partner, past where its NPCs are kept (regions::kKeep)
    // and often past the link (kLinkOut): our world runs our streets there.
    // Its own clock: the way out takes what it takes, whatever the pace.
    m_task.untilUs = nowUs + static_cast<std::uint64_t>(m_random.Between(45.f, 75.f) * 1e6f);
    const float angle = m_random.Between(0.f, 2.f * kPi);
    m_task.where = partner->position +
                   p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(120.f, 230.f);
    m_task.where.z = m_body.position.z;
    m_task.step = 0;
    m_goalAt = m_task.where;
    m_gait = Gait::Sprint;
    break;
  }
  case Goal::Regroup:
    lasts(2.f, 3.f);
    out.push_back({p::Regroup{.offer = ++m_offers,
                              .reason = p::RegroupReason::Asked,
                              .position = m_body.position,
                              .yaw = m_body.yaw}});
    break;
  case Goal::Metro:
    lasts(16.f, 24.f);
    m_task.where = Forward(m_random.Between(0.f, 2.f * kPi));
    m_self.transit = p::TransitKind::Metro;
    out.push_back({p::Transit{.kind = p::TransitKind::Metro, .at = 3, .next = 4}});
    break;
  case Goal::Elsewhere: {
    lasts(8.f, 14.f);
    const auto place = m_random.Chance(0.5) ? p::Place::Braindance : p::Place::Cyberspace;
    m_self.place = place;
    out.push_back({p::Elsewhere{.place = place,
                                .flags = p::kElsewhereMoved | p::kElsewhereSettled,
                                .anchor = m_body.position,
                                .yaw = m_body.yaw}});
    break;
  }
  case Goal::Pause:
    lasts(2.f, 4.f);
    m_paused = m_self.paused = true;
    out.push_back({p::Pause{.paused = true}});
    break;
  case Goal::Camo:
    lasts(4.f, 6.f);
    m_self.stealth = p::kStealthCamo;
    m_self.visibility = 0.1f;
    out.push_back({p::Stealth{.flags = p::kStealthCamo,
                              .visibility = 0.1f,
                              .camo = TweakDBID("BaseStatusEffect.OpticalCamoCoolPerkShort")}});
    break;
  case Goal::DropItem:
    lasts(2.f, 3.f);
    out.push_back({p::WorldItem{.token = ++m_tokens,
                                .position = front,
                                .stacks = {{TweakDBID("Items.FirstAidWhiffV0"), 0, 1}}}});
    break;
  case Goal::LootQuest:
    lasts(1.f, 2.f);
    ++m_seeds;
    out.push_back({p::SharedItem{.kind = p::kSharedLooted,
                                 .item = {.record = TweakDBID("Items.q003_chip"),
                                          .seed = static_cast<std::uint32_t>(m_random.Next() | 1u),
                                          .quantity = 1}}});
    break;
  case Goal::GoDown:
    SetLife(scene.AnyoneElseUp() ? p::Life::Down : p::Life::Out, nowUs, out);
    break;
  case Goal::CarHack: {
    lasts(2.f, 3.f);
    const bool partnersCar = partner && partner->Driving() && partner->seat.vehicle != 0;
    if (!partnersCar || m_random.Chance(0.3)) {
      // A world vehicle no V drives: quickhacked on its proxy here.
      if (const auto *car = NearCar(scene, 40.f)) {
        out.push_back({p::TrafficHack{.id = car->id,
                                      .hack = m_random.Chance(0.5) ? p::CarHack::ForceBrakes
                                                                   : p::CarHack::Accelerate,
                                      .seconds = 3.f}});
        Hit("v.traffic-hack");
        break;
      }
    }
    if (!partnersCar) {
      // Hostile: the partner's own car parked near it takes our bullets.
      if (partner && partner->ownCar && m_persona.hostile &&
          Distance(partner->ownCar->position, m_body.position) < 40.f) {
        out.push_back({p::VehicleHit{.vehicle = p::PlayerCar(partner->id),
                                     .damage = m_random.Between(20.f, 60.f),
                                     .flags = p::kVehicleHitWindow,
                                     .window = 0,
                                     .position = partner->ownCar->position,
                                     .direction = Forward(m_body.yaw)}});
        Hit("v.car-shot");
      }
      break;
    }
    if (m_persona.hostile && m_random.Chance(0.5)) {
      // Its tyre shot out instead: the car's owner applies the hit.
      out.push_back(
          {p::VehicleHit{.vehicle = p::PlayerCar(partner->id),
                         .damage = m_random.Between(20.f, 60.f),
                         .flags = p::kVehicleHitTyre,
                         .tyre = static_cast<std::int8_t>(m_random.Index(4)),
                         .position = partner->position + p::Vec3{0.f, 0.f, 0.5f},
                         .direction = Forward(YawTo(m_body.position, partner->position))}});
      Hit("v.car-shot");
      break;
    }
    out.push_back(
        {p::VehicleHack{.driver = partner->id, .hack = p::CarHack::ForceBrakes, .seconds = 3.f}});
    break;
  }
  case Goal::Steal: {
    lasts(20.f, 35.f);
    // A parked one first: a car on the move is seldom caught on foot. (The
    // car run's from farther: Pick.)
    const auto *car = NearCar(scene, m_carRun ? 50.f : 60.f, true);
    if (!car)
      car = NearCar(scene, m_carRun ? 90.f : 40.f);
    m_task.entity = car ? car->id : 0;
    m_stolenRecord = car ? car->record : 0;
    m_task.step = 0;
    m_gait = m_carRun ? Gait::Sprint : Gait::Run;
    if (m_carRun) {
      // The car run's way to its car: under optical camo (the street's
      // fights would down it on the way).
      m_self.stealth = p::kStealthCamo;
      m_self.visibility = 0.1f;
      out.push_back({p::Stealth{.flags = p::kStealthCamo,
                                .visibility = 0.1f,
                                .camo = TweakDBID("BaseStatusEffect.OpticalCamoCoolPerkShort")}});
    }
    break;
  }
  case Goal::Grenade:
    lasts(1.f, 2.f);
    out.push_back({p::AreaHit{.player = partner->id,
                              .physical = 20.f,
                              .attackType = kAttackExplosion,
                              .flags = p::kHitCannotKill,
                              .position = partner->position,
                              .direction = Forward(YawTo(m_body.position, partner->position)),
                              .weapon = TweakDBID("Items.GrenadeFragRegular")}});
    break;
  case Goal::Dial:
    lasts(1.f, 2.f);
    out.push_back({p::PhoneAction{.action = p::kPhoneDial, .contact = CName("judy")}});
    break;
  case Goal::Turret: {
    lasts(10.f, 16.f);
    m_task.where = NearTurret(scene).value_or(m_body.position);
    m_task.entity = devices::PlaceKey(m_task.where);
    m_gait = Gait::Run;
    m_task.untilUs += WalkUs(m_task.where);
    break;
  }
  case Goal::PushProp: {
    lasts(6.f, 10.f);
    // (Hostile, till one broke: a world node's body first.)
    const auto node = m_persona.hostile && !m_nodeBroke ? NearProp(true) : std::nullopt;
    const auto prop = node ? *node : NearProp().value_or(props::Key{});
    m_task.entity = prop.first;
    m_task.part = prop.second;
    break;
  }
  case Goal::RemoteView: {
    // A hacked camera's view: our body stands where it is.
    lasts(5.f, 9.f);
    const auto camera = FieldCamera(m_config.start);
    out.push_back({p::Activity{.kind = p::ActivityKind::Remote,
                               .device = devices::PlaceKey(camera),
                               .entry = static_cast<std::uint32_t>(p::RemoteSort::Camera),
                               .anchor = camera}});
    break;
  }
  case Goal::Optics:
    // Through the partner's eyes (its game streams them to us while our
    // link holds): our body stands where it is.
    lasts(4.f, 8.f);
    out.push_back({p::Activity{.kind = p::ActivityKind::Remote,
                               .device = partner->id,
                               .entry = static_cast<std::uint32_t>(p::RemoteSort::Optics),
                               .anchor = partner->position}});
    break;
  case Goal::RemoteDrive:
    // The take control quickhack on our own car: our body stays, the car
    // goes (its Seat says the slot tandemRemote, its stream is the car's).
    lasts(12.f, 24.f);
    m_car = Body{.position = m_ownCar->position, .yaw = YawOf(m_ownCar->orientation)};
    m_carSpeed = 0.f;
    m_remote = true;
    m_task.step = -1;
    m_self.seat = {.vehicle = TweakDBID(m_config.car),
                   .seat = CName(remote_views::kRemoteSlot),
                   .owner = m_self.id};
    out.push_back({m_self.seat});
    m_viewSaidAt = m_car->position;
    out.push_back({p::Activity{.kind = p::ActivityKind::Remote,
                               .device = m_ownCar->vehicle,
                               .entry = static_cast<std::uint32_t>(p::RemoteSort::Vehicle),
                               .anchor = m_car->position}});
    break;
  case Goal::Count:
    break;
  }
}

// The goal ends: what it started is put back.
void SimV::Finish(std::uint64_t nowUs, Outbox &out) {
  switch (m_task.goal) {
  case Goal::Fight:
    Hold(0, out);
    break;
  case Goal::Takedown:
    // Still holding it (a grab that never ended, or a body on the shoulder).
    if (m_task.accepted && m_task.step >= 1 && m_task.step != 3)
      out.push_back({p::NpcAction{.npc = m_task.npc,
                                  .kind = m_task.step >= 4 ? p::NpcActionKind::Drop
                                                           : p::NpcActionKind::Release}});
    if (m_self.stealth & p::kStealthCrouch) {
      m_self.stealth = 0;
      out.push_back({p::Stealth{.visibility = 1.f}});
    }
    break;
  case Goal::Sandevistan:
    m_self.abilities = 0;
    m_self.timeScale = 1.f;
    out.push_back({p::TimeEffect{}});
    break;
  case Goal::Drive:
  case Goal::Ride:
  case Goal::Steal:
    m_firstRide = false;
    if (m_task.goal == Goal::Steal && (m_self.stealth & p::kStealthCamo)) {
      m_self.stealth = 0;
      m_self.visibility = 1.f;
      out.push_back({p::Stealth{.visibility = 1.f}});
    }
    m_carRun = false;
    if (m_task.goal == Goal::Drive)
      LeaveRace(out);
    if (m_seatCombat != p::SeatCombat::None) {
      m_seatCombat = p::SeatCombat::None;
      out.push_back({p::VehicleCombat{}});
    }
    if (m_gunner || m_gunnerOf != 0) {
      out.push_back(
          {p::GunnerRequest{.vehicle = m_gunnerOf, .seat = CName("gunner"), .leave = true}});
      m_gunner = false;
      m_gunnerOf = 0;
    }
    // Out of our own car on the move: a bail, the car rolls on a while.
    if (m_self.seat.vehicle != 0 && m_car && m_carSpeed > 6.f && m_random.Chance(0.5)) {
      out.push_back({p::VehicleExit{.vehicle = p::PlayerCar(m_self.id),
                                    .kind = p::ExitKind::Bail,
                                    .flags = p::kExitDriver,
                                    .velocity = m_car->velocity}});
      Hit("v.bail");
    }
    if (m_self.seat.vehicle != 0) {
      out.push_back({p::Seat{}});
      m_self.seat = {};
      m_body.position = m_body.position + Forward(m_body.yaw + kPi / 2.f) * 2.f;
      m_motion->Teleport(m_body, m_body.position);
    }
    // Our car stops where it stands (and stays out: we may come back to it).
    if (m_task.goal == Goal::Drive && m_car) {
      m_car->velocity = {};
      SayCar(0, out);
      Hit("v.car-parked");
    }
    m_summoning = false;
    m_car.reset();
    break;
  case Goal::RemoteDrive:
    if (m_remote) {
      out.push_back({p::Seat{}});
      out.push_back({p::Activity{}});
      m_self.seat = {};
      if (m_car) {
        m_car->velocity = {};
        SayCar(0, out);
      }
    }
    m_remote = false;
    m_car.reset();
    break;
  case Goal::RemoteView:
  case Goal::Optics:
    out.push_back({p::Activity{}});
    break;
  case Goal::Turret:
    if (m_turret != 0) {
      if (!m_turretRefused)
        out.push_back({p::TurretHands{.entity = m_turret,
                                      .at = m_task.where + Forward(m_body.yaw) * 20.f,
                                      .flags = p::kHandsByPlace | p::kHandsLetGo}});
      out.push_back({p::Activity{}});
    }
    // The race's hold run to its end: no other race.
    if (m_turretRace && m_turret != 0 && nowUs >= m_task.untilUs)
      m_turretRaceDone = true;
    m_turret = 0;
    m_turretRefused = false;
    m_turretRace = false;
    break;
  case Goal::Metro:
    m_self.transit = p::TransitKind::None;
    out.push_back({p::Transit{}});
    m_body.position.z = m_config.start.z;
    m_motion->Teleport(m_body, m_body.position);
    break;
  case Goal::Elsewhere:
    m_self.place = p::Place::City;
    out.push_back({p::Elsewhere{.place = p::Place::City}});
    break;
  case Goal::Pause:
    m_paused = m_self.paused = false;
    out.push_back({p::Pause{.paused = false}});
    break;
  case Goal::Camo:
    m_self.stealth = 0;
    m_self.visibility = 1.f;
    out.push_back({p::Stealth{.visibility = 1.f}});
    break;
  default:
    break;
  }
  m_crouch = false;
  m_task.goal = Goal::Wander;
  m_task.untilUs = nowUs;
}

void SimV::Work(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  auto &task = m_task;
  const auto *partner = scene.Partner();
  const auto npcIt = scene.npcs.find(task.npc);
  const SeenNpc *npc = npcIt == scene.npcs.end() ? nullptr : &npcIt->second;
  const auto end = [&] { task.untilUs = nowUs; };
  switch (task.goal) {
  case Goal::Follow: {
    if (!partner || !partner->Present()) {
      end();
      return;
    }
    const float distance = Distance(partner->position, m_body.position);
    m_gait = distance > 25.f ? Gait::Sprint : distance > 9.f ? Gait::Run : Gait::Walk;
    // Beside it, at its persona's distance (down: right by it, to revive it).
    const float keep = partner->life == p::Life::Down ? 0.5f : m_persona.keep;
    m_goalAt = partner->position + Forward(partner->yaw + kPi / 2.f) * keep;
    break;
  }
  case Goal::Roam:
    // Out there, a while (what our world spawns there fights us), then done:
    // a follow brings us back.
    m_goalAt = task.where;
    if (task.step == 0 && Distance(m_body.position, task.where) < 3.f) {
      task.step = 1;
      task.untilUs = nowUs + static_cast<std::uint64_t>(m_random.Between(6.f, 14.f) * 1e6f);
      m_gait = Gait::Walk;
      Hit("v.roam-far");
    }
    break;
  case Goal::Wander:
    if (task.step < 0 || Distance(m_body.position, m_goalAt) < 1.5f) {
      task.step = 0;
      const p::Vec3 home = m_persona.region <= 0.f && partner && partner->Present()
                               ? partner->position
                               : m_body.position;
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt =
          home + p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(5.f, 25.f);
      m_gait = m_random.Chance(0.2) ? Gait::Run : Gait::Walk;
    }
    break;
  case Goal::Fight: {
    if (!npc || !npc->live || npc->body) {
      const auto *next = Target(scene, false);
      if (!next) {
        end();
        return;
      }
      task.npc = next->id;
      return;
    }
    const float distance = Distance(npc->position, m_body.position);
    const float reach = task.melee ? 1.6f : 14.f;
    if (distance > reach) {
      m_goalAt = npc->position;
      m_gait = distance > 25.f ? Gait::Sprint : Gait::Run;
      return;
    }
    m_goalAt = m_body.position;
    m_body.yaw = YawTo(m_body.position, npc->position);
    if (nowUs < task.nextUs)
      return;
    task.nextUs = nowUs + (task.melee ? Seconds(0.8f, 1.2f) : Seconds(0.25f, 0.4f));
    ++task.step;
    out.push_back({p::Shot{.effect = static_cast<std::uint8_t>(task.melee ? 200 : 16)}});
    if (!task.melee && task.step % 3 == 1)
      out.push_back({p::Noise{.stim = kStimGunshot, .radius = 25.f}});
    // A finisher once its guard broke and it is weak (melee).
    if (task.melee && m_brokenGuard.contains(npc->id) && npc->health < 0.5f && !task.asked) {
      task.asked = true;
      out.push_back({p::NpcAction{.npc = npc->id,
                                  .kind = p::NpcActionKind::Finisher,
                                  .name = CName("playFinisher"),
                                  .item = TweakDBID(m_config.blade),
                                  .amount = npc->health}});
      Hit("v.finisher");
      return;
    }
    if (!task.melee && task.step % 2 == 0)
      return; // not every bullet lands
    p::NpcStrike strike{.npc = npc->id,
                        .damage = task.melee ? m_random.Between(20.f, 35.f)
                                             : m_random.Between(12.f, 28.f),
                        .poise = task.melee ? 30.f : 4.f,
                        .attackType = task.melee ? kAttackMelee : kAttackRanged,
                        .position = npc->position + p::Vec3{0.f, 0.f, 1.2f},
                        .direction = Forward(m_body.yaw)};
    if (task.melee) {
      strike.flags |= p::kStrikeMelee;
      strike.part = static_cast<std::int8_t>(m_random.Index(6));
      if (m_random.Chance(0.15))
        strike.flags |= p::kStrikeNonlethal;
      Hit("v.melee");
    } else if (m_random.Chance(npc->boss ? 0.45 : 0.15)) {
      // (A boss's weak spots draw the aim.)
      strike.flags |= p::kStrikeHeadshot | p::kStrikeWeakSpot;
      strike.damage *= 2.f;
      strike.part = 0;
      Hit("v.headshot");
      // A proxy's weak spot breaks on its own screen; the share it lost
      // goes to the boss's owner (npcs.md, "What a proxy cannot do"). Our
      // own world's boss drains its own (the strike's kStrikeWeakSpot).
      if (npc->boss && !npc->ours) {
        out.push_back({p::WeakSpotHit{.npc = npc->id,
                                      .record = TweakDBID("Weakspots.Oda_Mask_Weakspot"),
                                      .index = 0, // its one weak spot, the mask
                                      .drain = std::min(strike.damage * 1.5f, 100.f)}});
        Hit("v.weak-spot");
      }
    }
    out.push_back({strike});
    Hit("v.strike");
    break;
  }
  case Goal::Hack:
    break; // its upload's end (Heard) lands the effect
  case Goal::Takedown: {
    if (task.step == 0) {
      if (!npc || !npc->live || npc->body || npc->holder != p::kNoPlayer) {
        end();
        return;
      }
      m_goalAt = npc->position;
      m_gait = Gait::Walk;
      if (Distance(npc->position, m_body.position) > 1.4f)
        return;
      task.step = 1;
      task.asked = true;
      out.push_back({p::NpcAction{
          .npc = npc->id, .kind = p::NpcActionKind::Grab, .name = CName("GrappleTarget")}});
      Hit("v.grab");
    } else if (task.step == 2 && nowUs >= task.nextUs) {
      // Chaos lets go at once, now and then.
      if (m_persona.worstMoments && m_random.Chance(0.25)) {
        out.push_back({p::NpcAction{
            .npc = task.npc, .kind = p::NpcActionKind::Release, .name = CName("BreakFree")}});
        task.accepted = false;
        Hit("v.chaos-early-release");
        end();
        return;
      }
      const bool lethal = m_random.Chance(0.5);
      task.step = 3;
      task.asked = true;
      task.nextUs = nowUs + Seconds(3.f, 4.f);
      out.push_back(
          {p::NpcAction{.npc = task.npc,
                        .kind = lethal ? p::NpcActionKind::Takedown : p::NpcActionKind::Knockout,
                        .name = CName(lethal ? "kill" : "setUnconscious")}});
      Hit(lethal ? "v.takedown-lethal" : "v.takedown-knockout");
    } else if (task.step == 3 && npc && npc->body && npc->holder == p::kNoPlayer) {
      // The body: carried off now and then.
      if (!m_random.Chance(0.6)) {
        end();
        return;
      }
      task.step = 4;
      task.asked = true;
      task.accepted = false;
      out.push_back({p::NpcAction{.npc = task.npc, .kind = p::NpcActionKind::PickUp}});
    } else if (task.step == 3 && nowUs >= task.nextUs) {
      end(); // the takedown never brought a body
    } else if (task.step == 5) {
      m_gait = Gait::Walk;
      if (nowUs < task.nextUs)
        return;
      const auto kind = m_random.Chance(0.2)   ? p::NpcActionKind::Dispose
                        : m_random.Chance(0.5) ? p::NpcActionKind::Throw
                                               : p::NpcActionKind::Drop;
      out.push_back({p::NpcAction{.npc = task.npc,
                                  .kind = kind,
                                  .name = kind == p::NpcActionKind::Dispose ? CName("kill") : 0,
                                  .direction = Forward(m_body.yaw) * 3.f}});
      if (kind == p::NpcActionKind::Dispose)
        Hit("v.dispose");
      task.accepted = false;
      task.step = 6;
      task.untilUs = nowUs + Seconds(1.f, 2.f);
    }
    break;
  }
  case Goal::Drive: {
    if (task.step == -3) {
      // To our parked car, on foot.
      m_goalAt = m_car->position;
      m_gait = Gait::Run;
      if (Distance(m_car->position, m_body.position) > 2.f)
        return;
      m_body.position = m_car->position;
      GetIn(out);
      task.step = -1;
    } else if (task.step == -2) {
      // It drives in to us; at our side, its honk, and we get in.
      m_goalAt = m_body.position;
      if (Distance(m_car->position, m_body.position) > 4.f)
        return;
      m_car->velocity = {};
      m_carSpeed = 0.f;
      SayCar(p::kOwnCarArrived, out);
      Hit("v.car-arrived");
      GetIn(out);
      task.step = -1;
    }
    // At the wheel: now and then a street race, someone near to race. The
    // car run's host waits there 20 s for its partner's car, a bump letting
    // it go. (Driven away, the street's cars near its partner would be its
    // partner's: a steal of one claims nothing of ours.)
    if (task.step == -1 && m_carRun) {
      m_brakedUntilUs = nowUs + 20 * kSecond;
      task.step = 5;
    } else if (task.step == -1 && m_random.Chance(0.35)) {
      StartRace(nowUs, scene, out);
    }
    if (task.step == 5)
      break;
    if (task.step < 0 || Distance(m_car->position, m_goalAt) < 6.f) {
      task.step = 0;
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt = m_car->position +
                 p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(60.f, 140.f);
    }
    break;
  }
  case Goal::Ride: {
    const auto *driver = scene.Find(task.who);
    if (!driver || driver->seat.vehicle == 0 || !driver->Driving())
      end();
    break;
  }
  case Goal::Steal: {
    if (task.step == 0) {
      // To the car, then in: its owner's game decides who was first. (One
      // that became ours on the way: the car run takes another.)
      if (const auto mine = scene.traffic.find(static_cast<proto::TrafficId>(task.entity));
          m_carRun && mine != scene.traffic.end() && mine->second.ours) {
        const auto *other = NearCar(scene, 90.f);
        task.entity = other ? other->id : 0;
        m_stolenRecord = other ? other->record : 0;
      }
      const auto it = scene.traffic.find(static_cast<proto::TrafficId>(task.entity));
      if (it == scene.traffic.end() || (it->second.flags & p::kTrafficDestroyed)) {
        end();
        return;
      }
      // (One on the move: cut in ahead of it.)
      const bool parked = it->second.flags & p::kTrafficParked;
      m_goalAt = parked ? it->second.position : it->second.position + Forward(it->second.yaw) * 4.f;
      if (Distance(it->second.position, m_body.position) > 3.f)
        return;
      task.step = 1;
      task.nextUs = nowUs + 3 * kSecond;
      if (m_self.stealth & p::kStealthCamo) {
        m_self.stealth = 0; // at the car: its camo off
        m_self.visibility = 1.f;
        out.push_back({p::Stealth{.visibility = 1.f}});
      }
      out.push_back({p::TrafficClaim{.id = it->second.id, .seat = CName("seat_front_left")}});
      Hit("v.claim");
    } else if (task.step == 1 && nowUs >= task.nextUs) {
      end(); // never answered: someone else's, or gone
    } else if (task.step == 2 && m_carRun && m_car && partner && partner->Driving() &&
               partner->car && Distance(partner->car->position, m_car->position) < 200.f) {
      m_goalAt = partner->car->position; // the car run: into its partner's car
      Hit("v.car-run-chase");
      if (Distance(partner->car->position, m_car->position) < 8.f)
        Hit("v.car-run-near");
    } else if (task.step == 2 && (!m_car || Distance(m_car->position, m_goalAt) < 6.f)) {
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt = m_body.position +
                 p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(60.f, 140.f);
    }
    break;
  }
  case Goal::FastTravel:
    if (task.step == 0 && nowUs >= task.startUs + Seconds(1.f, 2.f)) {
      task.step = 1;
      out.push_back({p::Regroup{.offer = ++m_offers,
                                .reason = p::RegroupReason::FastTravel,
                                .point = TweakDBID("FastTravelPoints.wat_kab_ft_01"),
                                .position = m_body.position,
                                .yaw = m_body.yaw}});
    }
    if (Distance(m_body.position, m_goalAt) < 1.5f) {
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt = task.where + p::Vec3{std::cos(angle), std::sin(angle), 0.f} * 10.f;
    }
    break;
  case Goal::Metro: {
    // Along a line, 8 m up, at 20 m/s; the ride skips (ten times faster) for
    // a stretch halfway.
    const float span = static_cast<float>(task.untilUs - task.startUs);
    const float at = static_cast<float>(nowUs - task.startUs) / std::max(span, 1.f);
    const bool skipping = at > 0.4f && at < 0.55f;
    if (skipping != (task.step == 1)) {
      task.step = skipping ? 1 : 2;
      out.push_back({p::Transit{.kind = p::TransitKind::Metro,
                                .flags = skipping ? p::kTransitSkipping : std::uint8_t{0},
                                .at = static_cast<std::uint8_t>(skipping ? 3 : 5),
                                .next = static_cast<std::uint8_t>(skipping ? 5 : 6)}});
    }
    break;
  }
  case Goal::GoDown:
    if (m_self.life == p::Life::Up)
      end();
    break;
  case Goal::Turret:
    if (m_turretRefused) {
      end();
      return;
    }
    if (m_turret == 0) {
      m_goalAt = task.where;
      if (Distance(task.where, m_body.position) > kTurretReach)
        return;
      // In its seat: our view is the turret's (a remote view), our hands on
      // it a while from now, however long the walk took.
      m_turret = task.entity;
      task.untilUs =
          std::max(task.untilUs, nowUs + (m_turretRace ? 30 * kSecond : Seconds(8.f, 12.f)));
      m_nextHandsUs = nowUs;
      m_goalAt = m_body.position;
      out.push_back({p::Activity{.kind = p::ActivityKind::Remote,
                                 .device = m_turret,
                                 .entry = static_cast<std::uint32_t>(p::RemoteSort::Turret),
                                 .anchor = task.where + p::Vec3{0.f, 0.f, 1.5f}}});
      Hit("v.turret-held");
      if (const auto held = scene.turrets.find(m_turret); held != scene.turrets.end())
        Hit("v.chaos-turret-taken");
    }
    Hands(nowUs, scene, out);
    break;
  case Goal::PushProp: {
    const auto it = m_props.find({task.entity, task.part});
    if (it == m_props.end() || task.step > 0) {
      if (task.step == 0)
        end();
      return;
    }
    m_goalAt = it->second.position;
    m_gait = Gait::Run;
    if (Distance(it->second.position, m_body.position) > kPropReach)
      return;
    task.step = 1;
    const bool whole = !it->second.broken;
    Push({task.entity, task.part}, scene, out);
    // A body our kick broke: its pieces kicked once, a moment later, as the
    // game that runs the area learnt the break (Props).
    if (whole && it->second.broken && m_piecesAtUs == 0 && m_pieces == props::Key{}) {
      m_pieces = {task.entity, task.part};
      m_piecesAtUs = nowUs + 2 * kSecond;
    }
    task.untilUs = std::min(task.untilUs, nowUs + Seconds(1.f, 2.f));
    break;
  }
  case Goal::RemoteDrive: {
    if (!m_car) {
      end();
      return;
    }
    if (task.step < 0 || Distance(m_car->position, m_goalAt) < 6.f) {
      task.step = 0;
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt = m_body.position +
                 p::Vec3{std::cos(angle), std::sin(angle), 0.f} * m_random.Between(30.f, 70.f);
    }
    // Its view said again once it moved on (remote_views::kResendMetres).
    if (Distance(m_car->position, m_viewSaidAt) >= remote_views::kResendMetres) {
      m_viewSaidAt = m_car->position;
      out.push_back({p::Activity{.kind = p::ActivityKind::Remote,
                                 .device = TweakDBID(m_config.car),
                                 .entry = static_cast<std::uint32_t>(p::RemoteSort::Vehicle),
                                 .anchor = m_car->position}});
    }
    break;
  }
  default:
    break;
  }
}

const SeenCar *SimV::NearCar(const Scene &scene, float within, bool parked) const {
  const SeenCar *best = nullptr;
  for (const auto &[id, car] : scene.traffic) {
    if (car.ours || (car.flags & p::kTrafficDestroyed) ||
        (parked && !(car.flags & p::kTrafficParked)))
      continue;
    const float distance = Distance(car.position, m_body.position);
    if (distance < within) {
      within = distance;
      best = &car;
    }
  }
  return best;
}

// What a V does with and to vehicles as it goes (vehicle-combat.md): its
// weapons from the driver's seat or a gunner's, its car's bumps on the
// partner's, NPCs and world vehicles it runs into.
void SimV::Vehicles(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (m_self.life != p::Life::Up)
    return;
  // Hostile, on foot: its partner's car within 70 m takes its bullets once,
  // whatever it does (VehicleHit: the fuzz's every-type gate). A tyre of
  // one driven, a window of one parked.
  if (const auto *partner = scene.Partner(); m_persona.hostile && !m_carShot && partner &&
                                             m_self.seat.vehicle == 0 && !m_paused && !m_remote &&
                                             m_self.place == p::Place::City) {
    const bool driven = partner->Driving() && partner->car &&
                        Distance(partner->car->position, m_body.position) < 70.f;
    const bool parked = !driven && partner->ownCar && partner->ownCar->vehicle != 0 &&
                        Distance(partner->ownCar->position, m_body.position) < 70.f;
    if (driven || parked) {
      const auto at = driven ? partner->car->position : partner->ownCar->position;
      m_carShot = true;
      out.push_back({p::VehicleHit{
          .vehicle = p::PlayerCar(partner->id),
          .damage = m_random.Between(20.f, 60.f),
          .flags = driven ? p::kVehicleHitTyre : p::kVehicleHitWindow,
          .tyre = static_cast<std::int8_t>(driven ? static_cast<int>(m_random.Index(4)) : -1),
          .window = static_cast<std::int8_t>(driven ? -1 : 0),
          .position = at + p::Vec3{0.f, 0.f, 0.5f},
          .direction = Forward(YawTo(m_body.position, at))}});
      Hit("v.car-shot");
    }
  }
  // ...throws a grenade at its partner's feet once, within 30 m (AreaHit,
  // friendly fire on: the every-type gate; a hostile host plays with it)...
  if (const auto *partner = scene.Partner();
      m_persona.hostile && !m_grenaded && partner && partner->Present() &&
      m_self.seat.vehicle == 0 && !m_paused && !m_remote && m_self.place == p::Place::City &&
      Distance(partner->position, m_body.position) < 30.f) {
    m_grenaded = true;
    out.push_back({p::AreaHit{.player = partner->id,
                              .physical = 20.f,
                              .attackType = kAttackExplosion,
                              .flags = p::kHitCannotKill,
                              .position = partner->position,
                              .direction = Forward(YawTo(m_body.position, partner->position)),
                              .weapon = TweakDBID("Items.GrenadeFragRegular")}});
    Hit("v.first-grenade");
  }
  // A guest that bursts (chaos, companion) fires in the air near its
  // partner, on foot or from a seat, six times, from 8 s after it first came
  // near (its link holds by then: a noise goes only to games linked with
  // ours) and 5 s apart, not while our region is held (a boss of ours
  // fighting near us: the host runs nothing here), and the host's civilians
  // within 60 m hear and report it (Crime: the every-type gate).
  if (const auto *partner = scene.Partner();
      m_persona.burst && m_bursts < 6 && scene.self != scene.host && partner &&
      partner->Present() && !m_paused && !m_remote && m_self.place == p::Place::City &&
      Distance(partner->position, m_body.position) < 40.f) {
    if (m_burstAtUs == 0) {
      m_burstAtUs = nowUs + 8 * kSecond;
    } else if (nowUs >= m_burstAtUs && scene.holding) {
      Hit("v.burst-held");
    } else if (nowUs >= m_burstAtUs) {
      ++m_bursts;
      m_burstAtUs = nowUs + 5 * kSecond;
      out.push_back({p::Noise{.stim = kStimGunshot, .radius = 60.f}});
      Hit("v.burst");
    }
  }
  // ...and quickhacks it once, driven (VehicleHack), and a world car within
  // 40 m once (TrafficHack), and shoots one (TrafficHit).
  if (const auto *partner = scene.Partner(); m_persona.hostile && partner &&
                                             m_self.seat.vehicle == 0 && !m_paused && !m_remote &&
                                             m_self.place == p::Place::City) {
    if (!m_carHacked && partner->Driving() && partner->seat.vehicle != 0 && partner->car &&
        Distance(partner->car->position, m_body.position) < 70.f) {
      m_carHacked = true;
      out.push_back(
          {p::VehicleHack{.driver = partner->id, .hack = p::CarHack::ForceBrakes, .seconds = 3.f}});
      Hit("v.car-hack");
    }
    if (const auto *car = m_trafficHacked ? nullptr : NearCar(scene, 40.f)) {
      m_trafficHacked = true;
      out.push_back(
          {p::TrafficHack{.id = car->id, .hack = p::CarHack::ForceBrakes, .seconds = 3.f}});
      Hit("v.traffic-hack");
    }
    // ...and shoots one within 40 m once (TrafficHit, a bullet: no flag).
    if (const auto *car = m_trafficShot ? nullptr : NearCar(scene, 40.f)) {
      m_trafficShot = true;
      const auto at = car->position + p::Vec3{0.f, 0.f, 0.8f};
      out.push_back({p::TrafficHit{.id = car->id,
                                   .damage = m_random.Between(10.f, 30.f),
                                   .position = at,
                                   .impulse = Forward(YawTo(m_body.position, at))}});
      Hit("v.traffic-shot");
    }
  }
  const bool driving = m_car && m_self.seat.vehicle != 0 && !m_remote &&
                       (m_task.goal == Goal::Drive || m_task.goal == Goal::Steal);
  // Driver combat: a gun out of the window, or the car's own weapons.
  if (driving && m_seatCombat == p::SeatCombat::None && m_carSpeed > 3.f &&
      (m_persona.hostile || m_task.npc != 0 || !scene.npcs.empty()) && m_random.Chance(0.002)) {
    m_seatCombat = m_random.Chance(0.6) ? p::SeatCombat::Driver : p::SeatCombat::Mounted;
    out.push_back(
        {p::VehicleCombat{.mode = m_seatCombat,
                          .vehicle = p::PlayerCar(m_self.id),
                          .weapon = TweakDBID(m_seatCombat == p::SeatCombat::Driver
                                                  ? m_config.gun
                                                  : "Items.Vehicle_Power_Weapon_Left_A")}});
    Hit("v.driver-combat");
  }
  // A gunner seat in the partner's car: asked as a passenger.
  if (m_task.goal == Goal::Ride && m_gunnerOf == 0 && m_task.step == 0 &&
      nowUs - m_task.startUs > 2 * kSecond) {
    m_task.step = 1; // asked once a ride, half the time
  }
  if (m_task.goal == Goal::Ride && m_gunnerOf == 0 && m_task.step == 1 &&
      (m_firstRide || m_random.Chance(0.5))) {
    m_gunnerOf = p::PlayerCar(m_task.who);
    out.push_back({p::GunnerRequest{.vehicle = m_gunnerOf, .seat = CName("gunner")}});
    Hit("v.gunner-asked");
  }
  if (m_task.goal == Goal::Ride && m_task.step == 1)
    m_task.step = 2;
  if (m_gunner && nowUs >= m_nextAimUs) {
    m_nextAimUs = nowUs + 50'000;
    out.push_back({p::GunnerAim{
        .seq = ++m_aimSeq,
        .vehicle = m_gunnerOf,
        .yaw = std::sin(static_cast<float>(nowUs % 6'000'000) / 1e6f),
        .pitch = 0.1f,
        .flags = static_cast<std::uint8_t>(m_random.Chance(0.3) ? p::kAimFiring : 0)}});
  }
  // The vehicle's own weapon, fired by its driver or its gunner.
  const bool mounted = (driving && m_seatCombat == p::SeatCombat::Mounted) || m_gunner;
  if ((mounted || (driving && m_seatCombat == p::SeatCombat::Driver)) && nowUs >= m_nextFireUs) {
    m_nextFireUs = nowUs + 500'000;
    if (mounted) {
      out.push_back({p::MountedFire{.seq = ++m_fireSeq,
                                    .vehicle = m_gunner ? m_gunnerOf : p::PlayerCar(m_self.id),
                                    .weapon = TweakDBID("Items.Vehicle_Power_Weapon_Left_A"),
                                    .slot = CName("AttachmentSlots.PanzerCannon"),
                                    .target = m_body.position + Forward(m_body.yaw) * 30.f}});
      Hit("v.mounted-fire");
    } else {
      out.push_back({p::Shot{.effect = 16}});
    }
  }
  if (!driving || m_carSpeed < 2.f)
    return;
  const auto &car = *m_car;
  // The partner's car beside ours: the push ours gave it.
  if (const auto *partner = scene.Partner(); partner && partner->Driving() && partner->car &&
                                             nowUs - m_bumpUs > 2 * kSecond &&
                                             Distance(partner->car->position, car.position) < 4.f) {
    m_bumpUs = nowUs;
    if (m_task.goal == Goal::Steal)
      m_carRun = false; // the car run's bump given: it drives on
    out.push_back({p::VehicleBump{.other = partner->id,
                                  .impulse = car.velocity * 0.2f,
                                  .position = (car.position + partner->car->position) * 0.5f}});
    Hit("v.bump");
  }
  // An NPC in the road: knocked down, or killed at speed (its owner's to apply).
  if (nowUs - m_ramUs > kSecond)
    for (const auto &[id, npc] : scene.npcs)
      if (npc.live && !npc.body && Distance(npc.position, car.position) < 2.f) {
        m_ramUs = nowUs;
        const bool lethal = m_carSpeed > 10.f;
        out.push_back({p::NpcRam{.npc = id,
                                 .velocity = car.velocity,
                                 .position = npc.position,
                                 .flags = lethal ? p::kRamLethal : p::kRamKnockdown}});
        out.push_back({p::NpcStrike{.npc = id,
                                    .damage = lethal ? 200.f : 30.f,
                                    .attackType = 0,
                                    .position = npc.position,
                                    .direction = Forward(car.yaw)}});
        Hit("v.ram");
        break;
      }
  // A world vehicle in the way: our car's side of the collision.
  if (const auto *other = NearCar(scene, 3.5f); other && nowUs - m_trafficHitUs > 2 * kSecond) {
    m_trafficHitUs = nowUs;
    out.push_back({p::TrafficHit{.id = other->id,
                                 .damage = m_carSpeed * 8.f,
                                 .flags = p::kTrafficHitCollision,
                                 .position = other->position,
                                 .impulse = car.velocity * 0.3f}});
    Hit("v.traffic-hit");
  }
}

void SimV::Hands(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (nowUs < m_nextHandsUs)
    return;
  m_nextHandsUs = nowUs + 1'000'000 / static_cast<std::uint64_t>(p::kTurretHandsHz);
  // At the NPC in a fight nearest, firing half the time; else down the street.
  p::Vec3 at = m_task.where + Forward(m_body.yaw) * 20.f;
  std::uint8_t flags = p::kHandsByPlace;
  if (const auto *npc = Target(scene, false)) {
    at = npc->position + p::Vec3{0.f, 0.f, 1.2f};
    m_body.yaw = YawTo(m_body.position, npc->position);
    if (m_random.Chance(0.5))
      flags |= p::kHandsFiring;
  }
  out.push_back({p::TurretHands{.entity = m_turret, .at = at, .flags = flags}});
}

// ---- Street races (activities.md, "Races") ----
// A race of ours: three checkpoints down the road ahead of our car's start
// line, its quest a hash of the sim's own; the grid waits for joiners a few
// seconds (real ones: a car must reach it), the board every 3 s while
// someone races us, over once every racer finished or 8 s after we did.
namespace {
constexpr std::uint32_t kRaceQuest = 0x7ACE'0001u;
constexpr float kRaceLeg = 60.f;
constexpr int kRaceCheckpoints = 3;
} // namespace

p::Race SimV::RaceWord(p::RaceKind kind) const {
  const auto &race = *m_race;
  p::Race word{.starter = race.starter,
               .race = race.id,
               .kind = kind,
               .checkpoints = static_cast<std::uint16_t>(race.points.size()),
               .quest = kRaceQuest};
  if (kind == p::RaceKind::Info) {
    word.arg = race.phase;
    word.at = race.at;
    word.heading = race.yaw * 180.f / kPi;
    word.record = TweakDBID(m_config.car);
    word.points = race.points;
  } else if (kind == p::RaceKind::Route) {
    word.points = race.points;
  } else if (kind == p::RaceKind::Standings) {
    word.entries.push_back(
        {.who = m_self.id,
         .checkpoint = race.passed,
         .flags = static_cast<std::uint8_t>(race.finishedUs ? p::kRacerFinished : 0)});
    for (const auto &[who, racer] : race.racers)
      word.entries.push_back(
          {.who = who,
           .checkpoint = racer.checkpoint,
           .flags = static_cast<std::uint8_t>(racer.finished ? p::kRacerFinished : 0)});
    std::ranges::stable_sort(word.entries, [](const p::RaceEntry &a, const p::RaceEntry &b) {
      const bool aDone = a.flags & p::kRacerFinished, bDone = b.flags & p::kRacerFinished;
      return aDone != bDone ? aDone : a.checkpoint > b.checkpoint;
    });
    for (std::size_t i = 0; i < word.entries.size(); ++i)
      word.entries[i].place = static_cast<std::uint8_t>(i + 1);
  }
  return word;
}

void SimV::StartRace(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  // At our car's wheel, another V near enough to come and race us.
  if (m_race || !m_car || m_self.seat.vehicle == 0 || m_remote)
    return;
  const bool someone = std::ranges::any_of(scene.players, [&](const auto &entry) {
    return entry.second.Present() && Distance(entry.second.position, m_body.position) < 80.f;
  });
  if (!someone)
    return;
  Race race{.starter = m_self.id,
            .id = ++m_racesStarted,
            .phase = p::kRaceGrid,
            .at = m_car->position,
            .yaw = m_car->yaw};
  for (int i = 1; i <= kRaceCheckpoints; ++i)
    race.points.push_back(m_car->position + Forward(m_car->yaw) * (kRaceLeg * i) +
                          Forward(m_car->yaw + kPi / 2.f) * m_random.Between(-15.f, 15.f));
  race.phaseUs = nowUs + static_cast<std::uint64_t>(m_random.Between(4.f, 6.f) * 1e6f);
  race.nextInfoUs = nowUs;
  m_race = std::move(race);
  m_brakedUntilUs = m_race->phaseUs; // on the grid
  m_task.untilUs = std::max(m_task.untilUs, nowUs + 30 * kSecond);
  out.push_back({RaceWord(p::RaceKind::Route)});
  Hit("v.race-start");
}

void SimV::RaceTick(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (!m_race)
    return;
  auto &race = *m_race;
  const bool ours = race.starter == m_self.id;
  const bool driving = m_task.goal == Goal::Drive && m_car && m_self.seat.vehicle != 0 && !m_remote;
  // Our car through the checkpoints, in order.
  const auto drive = [&] {
    if (!driving || race.passed >= race.points.size())
      return false;
    m_goalAt = race.points[race.passed];
    if (Distance(m_car->position, m_goalAt) > races::kRadius)
      return false;
    ++race.passed;
    Hit("v.race-checkpoint");
    return true;
  };
  if (!ours) {
    // The starter went quiet: its race is gone for us.
    if (nowUs - race.heardUs > 15 * kSecond) {
      m_race.reset();
      return;
    }
    if (race.phase == p::kRaceGrid && driving) {
      // To its start line, and wait there.
      m_goalAt = race.at;
      if (Distance(m_car->position, race.at) < 10.f)
        m_brakedUntilUs = nowUs + 200'000;
    } else if (race.phase == p::kRaceRunning && race.seated && drive()) {
      const bool done = race.passed >= race.points.size();
      p::Race progress = RaceWord(p::RaceKind::Progress);
      progress.checkpoint = race.passed;
      progress.arg = done ? 1 : 0;
      progress.metres = done ? 0.f : Distance(m_car->position, race.points[race.passed]);
      out.push_back({std::move(progress)});
    }
    return;
  }
  if (race.phase == p::kRaceGrid && driving)
    m_goalAt = race.points.front(); // facing down the road, braked
  if (race.phase == p::kRaceGrid && nowUs >= race.phaseUs) {
    race.phase = p::kRaceRunning;
    race.phaseUs = nowUs;
    race.nextInfoUs = nowUs;
    m_task.untilUs = std::max(m_task.untilUs, nowUs + 30 * kSecond);
    Hit("v.race-run");
  }
  if (race.phase == p::kRaceRunning) {
    if (drive() && race.passed >= race.points.size())
      race.finishedUs = nowUs;
    if (!race.racers.empty() && nowUs >= race.nextBoardUs) {
      race.nextBoardUs = nowUs + 3 * kSecond;
      out.push_back({RaceWord(p::RaceKind::Standings)});
    }
    const bool everyone =
        std::ranges::all_of(race.racers, [](const auto &entry) { return entry.second.finished; });
    if ((race.finishedUs && (everyone || nowUs - race.finishedUs > 8 * kSecond)) ||
        nowUs - race.phaseUs > 45 * kSecond) {
      // Over: the last board, each joiner that finished paid, the end.
      if (!race.racers.empty())
        out.push_back({RaceWord(p::RaceKind::Standings)});
      const auto board = RaceWord(p::RaceKind::Standings);
      for (const auto &entry : board.entries) {
        if (entry.who == m_self.id || !(entry.flags & p::kRacerFinished))
          continue;
        p::Race reward = RaceWord(p::RaceKind::Reward);
        reward.to = entry.who;
        reward.arg = entry.place;
        reward.record = TweakDBID("Items.money");
        out.push_back({std::move(reward)});
        Hit("v.race-paid");
      }
      race.phase = p::kRaceOver;
      out.push_back({RaceWord(p::RaceKind::Info)});
      m_race.reset();
      Hit("v.race-over");
      return;
    }
  }
  if (nowUs >= race.nextInfoUs) {
    race.nextInfoUs = nowUs + static_cast<std::uint64_t>(races::kInfoEvery * 1e6f);
    out.push_back({RaceWord(p::RaceKind::Info)});
  }
  (void)scene;
}

void SimV::HeardRace(const p::Race &word, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (word.player == m_self.id)
    return;
  if (m_race && m_race->starter == m_self.id) {
    // Ours: the joiners' word.
    auto &race = *m_race;
    if (word.starter != m_self.id || word.race != race.id)
      return;
    if (word.kind == p::RaceKind::Join && word.arg != 0 && !race.racers.contains(word.player)) {
      // Seated while on the grid; a race under way has no slot left.
      const bool seat = race.phase == p::kRaceGrid && race.racers.size() < 7;
      p::Race answer = RaceWord(p::RaceKind::Seat);
      answer.to = word.player;
      answer.arg = seat ? static_cast<std::uint8_t>(race.racers.size() + 2) : 0;
      if (seat)
        race.racers[word.player] = {.slot = answer.arg};
      out.push_back({std::move(answer)});
      out.push_back({RaceWord(p::RaceKind::Route)});
      Hit(seat ? "v.race-seat" : "v.race-full");
    } else if (word.kind == p::RaceKind::Join && word.arg == 0) {
      race.racers.erase(word.player);
    } else if (word.kind == p::RaceKind::Progress) {
      if (const auto it = race.racers.find(word.player); it != race.racers.end()) {
        it->second.checkpoint = word.checkpoint;
        it->second.finished = word.arg == 1;
      }
    }
    return;
  }
  const bool mine = m_race && m_race->starter == word.starter && m_race->id == word.race;
  if (mine)
    m_race->heardUs = nowUs;
  switch (word.kind) {
  case p::RaceKind::Info: {
    if (mine) {
      m_race->phase = word.arg;
      if (!races::Open(word.arg)) {
        m_race.reset();
        Hit("v.race-over");
      }
      return;
    }
    // Another V's grid near us: one that likes driving comes and races, in
    // its own car.
    if (m_race || word.arg != p::kRaceGrid || nowUs < m_raceJoinUs || word.points.empty())
      return;
    m_raceJoinUs = nowUs + 20 * kSecond;
    const bool free =
        (m_task.goal == Goal::Follow || m_task.goal == Goal::Wander ||
         (m_task.goal == Goal::Drive && m_car && m_self.seat.vehicle != 0 && !m_remote)) &&
        m_self.life == p::Life::Up && m_self.place == p::Place::City && !m_paused &&
        (m_self.seat.vehicle == 0 || m_task.goal == Goal::Drive);
    if (!free || m_persona.Weight(Goal::Drive) <= 0.f ||
        Distance(word.at, m_body.position) > 80.f ||
        !m_random.Chance(m_persona.worstMoments ? 0.9 : 0.6))
      return;
    m_race = Race{.starter = word.starter,
                  .id = word.race,
                  .phase = word.arg,
                  .at = word.at,
                  .yaw = word.heading * kPi / 180.f,
                  .points = word.points,
                  .heardUs = nowUs};
    p::Race join = RaceWord(p::RaceKind::Join);
    join.arg = 1;
    out.push_back({std::move(join)});
    if (m_task.goal != Goal::Drive) {
      Finish(nowUs, out);
      Begin(Goal::Drive, nowUs, scene, out);
    }
    m_task.untilUs = std::max(m_task.untilUs, nowUs + 30 * kSecond);
    Hit("v.race-join");
    return;
  }
  case p::RaceKind::Route:
    if (mine && !word.points.empty())
      m_race->points = word.points;
    return;
  case p::RaceKind::Seat:
    if (!mine || word.to != m_self.id)
      return;
    if (word.arg == 0) {
      m_race.reset();
      return;
    }
    m_race->seated = true;
    Hit("v.race-seated");
    return;
  case p::RaceKind::Reward:
    if (word.to == m_self.id)
      Hit("v.race-reward");
    return;
  case p::RaceKind::Standings:
    if (mine)
      Hit("v.race-board");
    return;
  default:
    return;
  }
}

void SimV::LeaveRace(Outbox &out) {
  if (!m_race)
    return;
  if (m_race->starter == m_self.id) {
    if (races::Open(m_race->phase)) {
      m_race->phase = p::kRaceAbandoned;
      out.push_back({RaceWord(p::RaceKind::Info)});
      Hit("v.race-abandoned");
    }
  } else if (races::Open(m_race->phase) && m_race->passed < m_race->points.size()) {
    p::Race leave = RaceWord(p::RaceKind::Join);
    leave.arg = 0;
    out.push_back({std::move(leave)});
  }
  m_race.reset();
}

void SimV::Push(const props::Key &key, const Scene &scene, Outbox &out) {
  auto &prop = m_props[key];
  // (Hostile: its first kick at a world node's body is a hard one.)
  const float strength =
      m_persona.hostile && prop.node && !m_nodeBroke ? 4.5f : m_random.Between(2.5f, 4.5f);
  const auto velocity = Forward(YawTo(m_body.position, prop.position)) * strength;
  // A world node's body kicked hard breaks in our game, whoever runs the
  // area: told as any break (props::NodePart), each game breaks its own.
  if (prop.node && !prop.broken && Length(velocity) > 4.f) {
    prop.broken = true;
    prop.velocity = {};
    out.push_back({p::Fracture{
        .entity = key.first, .component = props::NodePart(key.second), .at = prop.position}});
    Hit("v.prop-broke");
    m_nodeBroke = m_nodeBroke || m_persona.hostile;
    return;
  }
  // Our game runs the area and nobody else speaks for it: ours to simulate.
  // Else the push goes to its speaker, or to the game that runs our area,
  // and our own instance moves at once, for feel, until that game's word.
  if (prop.speaker == 0 && scene.ownsArea) {
    prop.ours = true;
    prop.stillSinceUs = 0;
    prop.velocity = velocity;
    Hit("v.prop-simulated");
    return;
  }
  out.push_back({p::PropPush{
      .entity = key.first, .part = key.second, .position = prop.position, .velocity = velocity}});
  prop.velocity = velocity;
  Hit("v.prop-pushed-to-owner");
}

void SimV::Props(std::uint64_t nowUs, float dt, const Scene &scene, Outbox &out) {
  // The pieces of a body our kick broke, kicked once (a guest, or a host
  // whose area another game runs), a push through the host: the game that runs it knows it broken
  // and refuses it, or the host answers that our game runs it (PropRefused Broken or Yours: the
  // fuzz's every-type gate).
  if (m_piecesAtUs != 0 && nowUs >= m_piecesAtUs) {
    m_piecesAtUs = 0;
    const auto it = m_props.find(m_pieces);
    if (it != m_props.end() && it->second.broken && m_self.life == p::Life::Up && !m_paused &&
        (scene.self != scene.host || !scene.ownsArea)) {
      out.push_back(
          {p::PropPush{.entity = m_pieces.first,
                       .part = m_pieces.second,
                       .position = it->second.position,
                       .velocity = Forward(YawTo(m_body.position, it->second.position)) * 3.f}});
      Hit("v.pieces-kicked");
    }
  }
  std::vector<props::Prop> moving;
  for (auto &[key, prop] : m_props) {
    // Another game's word stopped: ours to run again (props::kHoldUs).
    if (prop.speaker != 0 && nowUs - prop.speakerUs > props::kHoldUs)
      prop.speaker = 0;
    const float speed = Length(prop.velocity);
    if (speed > 0.f) {
      const float slower = std::max(speed - kPropFriction * dt, 0.f);
      prop.position = prop.position + prop.velocity * dt;
      prop.velocity = slower > 0.05f ? prop.velocity * (slower / speed) : p::Vec3{};
      prop.yaw += 0.5f * dt * speed;
    }
    if (!prop.ours)
      continue;
    if (Length(prop.velocity) > 0.f) {
      prop.stillSinceUs = 0;
    } else if (prop.stillSinceUs == 0) {
      prop.stillSinceUs = nowUs;
    } else if (nowUs - prop.stillSinceUs >= props::kRestUs) {
      // At rest: where it lies is the session's record.
      prop.ours = false;
      out.push_back({p::PropRest{.entity = key.first,
                                 .part = key.second,
                                 .position = prop.position,
                                 .orientation = QuatOfYaw(prop.yaw)}});
      Hit("v.prop-rest");
      continue;
    }
    moving.push_back({.entity = key.first,
                      .part = key.second,
                      .position = prop.position,
                      .orientation = QuatOfYaw(prop.yaw),
                      .velocity = prop.velocity});
  }
  if (moving.empty() || nowUs < m_nextPropsUs)
    return;
  m_nextPropsUs = nowUs + props::kStatesEveryUs;
  // The nearest a V first, those left out first next round (props::Budget,
  // as the real game): never the same ones starved (soak-guest 2026-12-06:
  // 41 pieces moving, the 16 first by key said, the rest put back on the
  // guest for want of a word).
  std::vector<p::Vec3> viewers{m_body.position};
  for (const auto &[id, player] : scene.players)
    viewers.push_back(player.position);
  p::PropStates states;
  states.props = m_propBudget.Pick(moving, viewers);
  out.push_back({std::move(states)});
}

void SimV::Move(float dt, const Scene &scene) {
  if (m_self.life != p::Life::Up) {
    m_body.velocity = {};
    m_body.stance = 0;
    m_body.flags =
        movement::Pack({.known = true, .detailed = movement::Detailed::Knockdown, .felled = true});
  } else if (m_paused || m_self.place != p::Place::City || m_reviving) {
    m_body.velocity = {};
  } else if ((m_summoning || m_remote) && m_car) {
    // Our car drives in to us, or we drive it remotely: it moves, our body
    // stands (or walks to it).
    auto &car = *m_car;
    const p::Vec3 to = m_summoning ? m_body.position : m_goalAt;
    const float target = std::min(10.f, Distance(car.position, to));
    m_carSpeed += std::clamp(target - m_carSpeed, -8.f * dt, 4.f * dt);
    const float turn = std::remainder(YawTo(car.position, to) - car.yaw, 2.f * kPi);
    car.yaw += std::clamp(turn, -1.2f * dt, 1.2f * dt);
    car.velocity = Forward(car.yaw) * m_carSpeed;
    car.position = car.position + car.velocity * dt;
    m_body.velocity = {};
  } else if (m_task.goal == Goal::RemoteView || m_task.goal == Goal::Optics ||
             (m_task.goal == Goal::Turret && m_turret != 0)) {
    m_body.velocity = {}; // its view is elsewhere, its body in its seat
  } else if (m_task.goal == Goal::Metro) {
    const float speed = (m_task.step == 1 ? 200.f : 20.f);
    m_body.velocity = m_task.where * speed;
    m_body.position = m_body.position + m_task.where * (speed * dt);
    m_body.position.z = m_config.start.z + 8.f;
    m_body.yaw = YawTo({}, m_task.where);
    m_body.flags =
        movement::Pack({.known = true, .detailed = movement::Detailed::Stand, .workspot = true});
  } else if (m_car && m_self.seat.vehicle != 0) {
    auto &car = *m_car;
    const bool braked = m_lastUs < m_brakedUntilUs;
    const float want = YawTo(car.position, m_goalAt);
    const float turn = std::remainder(want - car.yaw, 2.f * kPi);
    const float target = braked ? 0.f : 12.f;
    m_carSpeed += std::clamp(target - m_carSpeed, -8.f * dt, 4.f * dt);
    if (m_carRun && m_task.goal == Goal::Steal && m_task.step == 2)
      car.yaw = want; // the car run's chase heads straight at its mark
    else
      car.yaw += std::clamp(turn, -0.8f * dt, 0.8f * dt);
    car.velocity = Forward(car.yaw) * m_carSpeed;
    car.position = car.position + car.velocity * dt;
    m_body.position = car.position;
    m_body.yaw = car.yaw;
    m_body.velocity = car.velocity;
    m_body.flags =
        movement::Pack({.known = true, .detailed = movement::Detailed::NotInBaseLocomotion});
  } else if (m_self.seat.vehicle != 0) {
    // In the partner's car: carried with it.
    if (const auto *driver = scene.Find(m_self.seat.owner)) {
      const auto &at = driver->car ? driver->car->position : driver->position;
      m_body.position = at;
      m_body.velocity = driver->car ? driver->car->velocity : driver->velocity;
      m_body.yaw = driver->yaw;
    }
    m_body.flags =
        movement::Pack({.known = true, .detailed = movement::Detailed::NotInBaseLocomotion});
  } else {
    m_motion->Step(m_body, m_goalAt, m_gait, m_crouch, dt, m_random,
                   m_task.goal == Goal::Fight || m_task.goal == Goal::Takedown ? 0.3f : 1.f);
  }
  m_self.position = m_body.position;
  m_self.velocity = m_body.velocity;
  m_self.yaw = m_body.yaw;
}

void SimV::Send(std::uint64_t nowUs, Outbox &out) {
  // Away in another world, its game sends where the body is: the anchor.
  out.push_back({p::PlayerState{.position = m_body.position,
                                .orientation = QuatOfYaw(m_body.yaw),
                                .velocity = m_body.velocity,
                                .stance = m_body.stance,
                                .flags = m_body.flags}});
  // Its eyes, for whoever looks through them (the endpoint sends nothing
  // while nobody does, nor while its body is in another world).
  if (m_self.place == p::Place::City)
    out.push_back({p::OpticsView{
        .camera = tandem::scene::PackCamera(
            1, {m_body.position + p::Vec3{0.f, 0.f, 1.65f}, QuatOfYaw(m_body.yaw), 70.f}, false)}});
  // Its body's pose beside it (players.md): a walk's swing of the legs and
  // arms by its speed, the spine leaning into it; lying still when down.
  {
    pose::Pose body;
    for (auto &bone : body.local)
      bone = {0.f, 0.f, 0.f, 1.f};
    const float speed = Length(m_body.velocity);
    const float phase = static_cast<float>(nowUs % 1'000'000) / 1e6f * 2.f * kPi;
    const float swing = std::min(speed / 6.5f, 1.f) * 0.6f * std::sin(phase * 1.6f);
    const auto turn = [&](std::string_view name, float angle) {
      if (const int bone = pose::BoneIndex(name); bone >= 0)
        body.local[static_cast<std::size_t>(bone)] = {std::sin(angle / 2.f), 0.f, 0.f,
                                                      std::cos(angle / 2.f)};
    };
    turn("LeftUpLeg", swing);
    turn("RightUpLeg", -swing);
    turn("LeftArm", -swing * 0.7f);
    turn("RightArm", swing * 0.7f);
    turn("Spine1", m_crouch ? 0.5f : 0.08f * std::min(speed, 6.f) / 6.f);
    body.hips = {0.f, 0.f, m_self.life != p::Life::Up ? 0.2f : m_crouch ? 0.7f : 1.f};
    out.push_back({pose::Pack(body)});
  }
  // Our car's stream: while we drive it, while it drives in to us on its
  // own (OwnCar kOwnCarMoving), while we drive it remotely.
  if (m_car && (m_self.seat.vehicle != 0 || m_summoning))
    out.push_back({p::VehicleState{.position = m_car->position,
                                   .orientation = QuatOfYaw(m_car->yaw),
                                   .velocity = m_car->velocity}});
  (void)nowUs;
}

void SimV::Tick(std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  if (m_lastUs == 0) {
    m_lastUs = nowUs;
    m_task.untilUs = nowUs + Seconds(1.f, 3.f);
  }
  const float dt = std::min(static_cast<float>(nowUs - m_lastUs) / 1e6f, 0.25f);
  m_lastUs = nowUs;
  m_self.id = scene.self;

  // Life: alone and down for 3 s is out; out for 10 s, up again beside a partner.
  if (m_self.life == p::Life::Down) {
    if (scene.AnyoneElseUp())
      m_aloneDownUs = 0;
    else if (m_aloneDownUs == 0)
      m_aloneDownUs = nowUs;
    else if (nowUs - m_aloneDownUs > 3 * kSecond)
      SetLife(p::Life::Out, nowUs, out);
    if (m_self.life == p::Life::Down && m_persona.givesUpDown > 0.f &&
        nowUs - m_lifeUs > static_cast<std::uint64_t>(m_persona.givesUpDown * 1e6f))
      SetLife(p::Life::Out, nowUs, out);
  } else if (m_self.life == p::Life::Out && nowUs - m_lifeUs > 10 * kSecond) {
    m_health = 100.f;
    SetLife(p::Life::Up, nowUs, out);
    if (const auto *partner = scene.Partner(); partner && partner->Present())
      m_motion->Teleport(m_body, partner->position + p::Vec3{2.f, 0.f, 0.f});
    m_goalAt = m_body.position;
    m_task = {.goal = Goal::Wander, .startUs = nowUs, .untilUs = nowUs + Seconds(1.f, 2.f)};
    Hit("v.respawn");
  }
  if (m_self.life == p::Life::Up && nowUs - m_hurtUs > 5 * kSecond)
    m_health = std::min(100.f, m_health + 4.f * dt);
  // Traces that ran to their end (its netrunner still up, our V too).
  std::erase_if(m_traces, [&](const auto &trace) {
    if (nowUs < trace.second)
      return false;
    const auto runner = scene.npcs.find(trace.first);
    if (m_self.life == p::Life::Up && runner != scene.npcs.end() && runner->second.live) {
      out.push_back({p::HackTraced{.npc = trace.first}});
      out.push_back({p::HackDone{.npc = trace.first}});
      Hit("v.traced");
    }
    return true;
  });
  // Other hacks whose upload is done: the netrunner's owner ends its hack.
  std::erase_if(m_uploads, [&](const auto &upload) {
    if (nowUs < upload.second)
      return false;
    const auto runner = scene.npcs.find(upload.first);
    if (m_self.life == p::Life::Up && runner != scene.npcs.end() && runner->second.live) {
      out.push_back({p::HackDone{.npc = upload.first}});
      Hit("v.hack-done");
    }
    return true;
  });

  // Chaos: another V on its death screen, its game standing still.
  if (m_persona.worstMoments && m_self.life == p::Life::Up) {
    for (const auto &[id, player] : scene.players) {
      if (player.life != p::Life::Out) {
        m_seenOut.erase(id);
      } else if (m_seenOut.insert(id).second) {
        KickAtWorst(nowUs, scene, out);
        break;
      }
    }
  }

  // The host's call and hubs (a guest that answers).
  if (!m_config.host && m_persona.answers) {
    if (scene.call && scene.call->phase == 1 && scene.call->answeredBy == p::kNoPlayer) {
      if (scene.call->contact != m_lastCall) {
        m_lastCall = scene.call->contact;
        m_answerUs = nowUs + Seconds(1.f, 3.f);
      }
    } else {
      m_lastCall = 0;
      m_answerUs = 0;
    }
    if (m_answerUs && nowUs >= m_answerUs && m_self.life == p::Life::Up) {
      m_answerUs = 0;
      out.push_back({p::PhoneAction{.action = p::kPhoneAnswer, .contact = m_lastCall}});
      Hit("v.answer-call");
    }
    if (!scene.hub) {
      m_lastHub = -1;
    } else if (scene.hub->hub != m_lastHub) {
      m_lastHub = scene.hub->hub;
      m_suggestUs = nowUs + Seconds(1.f, 2.f);
    }
    // A text of the host's with replies: one picked (the host's game takes
    // the first that comes).
    if (m_replyUs && nowUs >= m_replyUs && m_self.life == p::Life::Up) {
      m_replyUs = 0;
      out.push_back({p::PhoneReply{.choiceEntry = m_replyEntry}});
      Hit("v.text-reply");
    }
    if (m_suggestUs && nowUs >= m_suggestUs && scene.hub) {
      m_suggestUs = 0;
      out.push_back({p::ChoiceCursor{
          .hub = scene.hub->hub,
          .index = static_cast<std::int8_t>(m_random.Index(scene.hub->options.size())),
          .kind = p::kCursorSuggest}});
      Hit("v.suggest");
    }
  }

  // What the others drop: a helper picks it up (the host gives it to the first).
  for (const auto &[id, item] : scene.items) {
    if (item.dropper == m_self.id || m_claimed.contains(id) ||
        !(m_persona.helps || m_persona.hostile))
      continue;
    const auto [seen, fresh] = m_seenItems.try_emplace(id, nowUs + Seconds(2.f, 6.f));
    if (nowUs < seen->second || m_self.life != p::Life::Up || m_self.place != p::Place::City)
      continue;
    m_claimed.insert(id);
    for (std::size_t stack = 0; stack < item.stacks.size(); ++stack)
      if (item.stacks[stack].quantity > 0)
        out.push_back({p::WorldItemTaken{.id = id, .stack = static_cast<std::uint8_t>(stack)}});
    Hit("v.take-item");
  }

  // A partner down: a helper goes to it and holds the revive for 10 s.
  if (m_self.life == p::Life::Up && m_persona.helps && !m_paused &&
      m_self.place == p::Place::City) {
    if (m_reviving) {
      const auto *target = scene.Find(m_reviving->first);
      if (!target || target->life != p::Life::Down) {
        if (target)
          out.push_back({p::Revive{.target = m_reviving->first, .step = p::ReviveStep::Cancel}});
        m_reviving.reset();
      } else if (nowUs >= m_reviving->second) {
        out.push_back({p::Revive{.target = m_reviving->first, .step = p::ReviveStep::Done}});
        m_reviving.reset();
      }
    } else {
      for (const auto &[id, player] : scene.players) {
        if (player.life != p::Life::Down || !player.Present())
          continue;
        if (m_self.seat.vehicle != 0 || m_task.goal == Goal::Metro ||
            m_task.goal == Goal::Takedown || m_task.goal == Goal::Turret ||
            m_task.goal == Goal::RemoteView || m_task.goal == Goal::Optics ||
            m_task.goal == Goal::PushProp)
          break; // first out of what it is in
        if (Distance(player.position, m_body.position) > 2.f) {
          // What it was doing waits: it goes to them.
          if (m_task.goal != Goal::Follow || scene.Partner() != &player) {
            Finish(nowUs, out);
            Begin(Goal::Follow, nowUs, scene, out);
          }
          m_goalAt = player.position;
          m_gait = Gait::Run;
          break;
        }
        out.push_back({p::Revive{.target = id, .step = p::ReviveStep::Start}});
        m_reviving = {{id, nowUs + 10 * kSecond}};
        Hit("v.revive-other");
        break;
      }
    }
  }

  if (m_self.life == p::Life::Up && !m_reviving) {
    if (nowUs >= m_task.untilUs) {
      Finish(nowUs, out);
      Pick(nowUs, scene, out);
    } else if (!m_paused) {
      Work(nowUs, scene, out);
    }
  }
  // A guest's first ride (Pick) from whatever it does on foot but a
  // takedown, once its partner is at the wheel near.
  if (!m_rodeOnce && scene.self != scene.host && m_self.life == p::Life::Up && !m_paused &&
      m_self.place == p::Place::City && m_task.goal != Goal::Takedown &&
      m_task.goal != Goal::Ride && !m_carRun && !m_reviving && m_persona.Weight(Goal::Ride) > 0.f &&
      Possible(Goal::Ride, scene) && !(m_persona.carRun && !m_carRunDone)) {
    Finish(nowUs, out);
    m_rodeOnce = true;
    Begin(Goal::Ride, nowUs, scene, out);
    m_firstRide = true;
    Hit("v.first-ride");
  }
  RaceTick(nowUs, scene, out);
  Move(dt, scene);
  Vehicles(nowUs, scene, out);
  Props(nowUs, dt, scene, out);
  if (nowUs >= m_nextStateUs) {
    m_nextStateUs = nowUs + 33'000;
    Send(nowUs, out);
  }
}

void SimV::Heard(const p::Message &message, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  auto &task = m_task;
  if (const auto *race = std::get_if<p::Race>(&message)) {
    HeardRace(*race, nowUs, scene, out);
    return;
  }
  if (const auto *reply = std::get_if<p::NpcActionReply>(&message)) {
    if (task.goal == Goal::Fight && reply->kind == p::NpcActionKind::Finisher) {
      task.asked = false;
      if (reply->accepted)
        m_brokenGuard.erase(reply->npc);
      else
        Hit("v.refused");
      return;
    }
    if (task.goal != Goal::Takedown || reply->npc != task.npc || !task.asked)
      return;
    task.asked = false;
    if (!reply->accepted) {
      task.accepted = false;
      Hit("v.refused");
      task.untilUs = nowUs;
      return;
    }
    task.accepted = true;
    if (reply->kind == p::NpcActionKind::Grab) {
      task.step = 2;
      task.nextUs = nowUs + Seconds(1.f, 2.5f);
    } else if (reply->kind == p::NpcActionKind::PickUp) {
      task.step = 5;
      task.nextUs = nowUs + Seconds(2.f, 4.f);
      const float angle = m_random.Between(0.f, 2.f * kPi);
      m_goalAt = m_body.position + p::Vec3{std::cos(angle), std::sin(angle), 0.f} * 6.f;
      Hit("v.carry");
    }
  } else if (const auto *upload = std::get_if<p::NpcHackState>(&message)) {
    if (task.goal != Goal::Hack || upload->player != m_self.id || upload->npc != task.npc)
      return;
    if (upload->step == p::HackStep::Done) {
      out.push_back(
          {p::NpcEffect{.npc = task.npc, .effects = {TweakDBID(kHacks[task.step].effect)}}});
      Hit("v.hack-landed");
      task.untilUs = nowUs + Seconds(0.5f, 1.f);
    } else if (upload->step == p::HackStep::Failed) {
      task.untilUs = nowUs;
    }
  } else if (const auto *away = std::get_if<p::Elsewhere>(&message)) {
    // The host's story took our V elsewhere, or brought it back.
    m_self.place = away->place;
    m_self.elsewhere = away->flags;
  } else if (const auto *poise = std::get_if<p::NpcPoise>(&message)) {
    if (poise->poise <= 0.f)
      m_brokenGuard.insert(poise->npc);
  } else if (const auto *kill = std::get_if<p::ScriptedKill>(&message)) {
    // An NPC's scripted kill takes our V: our game sends it where its owner's
    // game sent our puppet; the fall there ends it.
    if (kill->player != m_self.id || m_self.life != p::Life::Up)
      return;
    Finish(nowUs, out);
    m_motion->Teleport(m_body, kill->position);
    m_goalAt = m_body.position;
    m_self.position = m_body.position;
    m_health = 0.f;
    SetLife(p::Life::Out, nowUs, out);
    Hit("v.scripted-kill");
  } else if (std::holds_alternative<p::OwnCar>(message)) {
    Hit("v.saw-own-car");
  } else if (std::holds_alternative<p::BossState>(message)) {
    Hit("v.heard-boss");
  } else if (const auto *area = std::get_if<p::AreaHit>(&message)) {
    if (area->player != m_self.id)
      return;
    Hurt(area->physical + area->thermal + area->electric + area->chemical,
         area->flags & p::kHitCannotKill, nowUs, scene, out);
    Hit("v.area-hit");
  }
}

void SimV::HitBy(const p::PlayerHit &hit, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  Hurt(hit.physical + hit.thermal + hit.electric + hit.chemical, hit.flags & p::kHitCannotKill,
       nowUs, scene, out);
  Hit("v.hit-by-npc");
}

void SimV::On(const SessionEvent &event, std::uint64_t nowUs, const Scene &scene, Outbox &out) {
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::HitByNpc>) {
          HitBy(e.hit, nowUs, scene, out);
        } else if constexpr (std::is_same_v<E, events::ShotAtUs>) {
          Hit("v.shot-at");
          // Its game fires it from the proxy: some land, by the AI's own odds.
          if (m_self.life != p::Life::Up || !m_self.Present() ||
              m_self.transit != p::TransitKind::None)
            return;
          if (!m_random.Chance(0.35 * std::clamp(e.shot.tbh, 0.f, 1.f)))
            return;
          const auto shooter = scene.npcs.find(e.shot.npc);
          const auto from =
              shooter == scene.npcs.end() ? m_body.position : shooter->second.position;
          out.push_back({p::ShotHit{.npc = e.shot.npc,
                                    .position = m_body.position + p::Vec3{0.f, 0.f, 1.3f},
                                    .direction = Forward(YawTo(from, m_body.position))}});
          Hurt(8.f, false, nowUs, scene, out);
          Hit("v.shot-hit");
        } else if constexpr (std::is_same_v<E, events::TurretRefused>) {
          // Another V holds it: our game lets go at once. Not that one again
          // a while, even when the refusal came after we left it (a lossy
          // link's resend, a chaos hold of a second): chaos would claim it
          // straight back (the referee's authority.turret-taken; sim-fuzz
          // seed 1002, chaos/chaos, 2026-12-21).
          if (e.busy.entity != 0 &&
              (e.busy.entity != m_refusedTurret || nowUs >= m_refusedUntilUs)) {
            m_refusedTurret = e.busy.entity;
            m_refusedUntilUs = nowUs + 10 * kSecond;
            m_turretAnswered = true; // the race, if it was one, is run
            if (m_raceTurret && m_raceTurret->second == e.busy.entity)
              m_raceTurret.reset();
          }
          if (e.busy.entity == m_turret && m_turret != 0 && !m_turretRefused) {
            m_turretRefused = true;
            Hit("v.turret-refused");
          }
        } else if constexpr (std::is_same_v<E, events::TrafficLeft>) {
          // Our claim's answer: the car is ours (it was first), or another's.
          if (m_task.goal != Goal::Steal || e.gone.id != m_task.entity || m_task.step != 1)
            return;
          if (e.gone.reason == p::kTrafficTaken && e.gone.player == m_self.id) {
            const auto it = scene.traffic.find(e.gone.id);
            m_car =
                Body{.position = it != scene.traffic.end() ? it->second.position : m_body.position,
                     .yaw = it != scene.traffic.end() ? it->second.yaw : m_body.yaw};
            m_carSpeed = 0.f;
            m_carHealth = 1.f;
            m_self.seat = {.vehicle = m_stolenRecord ? m_stolenRecord : TweakDBID(m_config.car),
                           .seat = CName("seat_front_left"),
                           .owner = m_self.id};
            out.push_back({m_self.seat});
            m_task.step = 2;
            m_goalAt = m_car->position;
            Hit("v.claimed");
          } else {
            Hit("v.claim-lost");
            m_task.untilUs = nowUs;
          }
        } else if constexpr (std::is_same_v<E, events::VehicleHitBy>) {
          // Another V's hit on our car: our game applies it, says how it stands.
          // (Our car parked out in the world is ours too.)
          if (e.hit.vehicle != p::PlayerCar(m_self.id) || (!m_car && !m_ownCar))
            return;
          m_carHealth = std::max(0.f, m_carHealth - e.hit.damage / 500.f);
          p::VehicleDamage damage{.vehicle = p::PlayerCar(m_self.id),
                                  .revision = ++m_damageRevision,
                                  .record = m_self.seat.vehicle ? m_self.seat.vehicle
                                                                : TweakDBID(m_config.car),
                                  .health = m_carHealth};
          if (e.hit.flags & p::kVehicleHitTyre && e.hit.tyre >= 0 && e.hit.tyre < 8)
            damage.tyres = static_cast<std::uint8_t>(1u << e.hit.tyre);
          damage.grid[m_random.Index(damage.grid.size())] = 180;
          out.push_back({damage});
          Hit("v.car-damaged");
        } else if constexpr (std::is_same_v<E, events::GunnerChanged>) {
          if (e.gunner.gunner == m_self.id && e.gunner.vehicle == m_gunnerOf && !m_gunner) {
            m_gunner = true;
            m_seatCombat = p::SeatCombat::Gunner;
            out.push_back(
                {p::VehicleCombat{.mode = p::SeatCombat::Gunner,
                                  .vehicle = m_gunnerOf,
                                  .weapon = TweakDBID("Items.Vehicle_Power_Weapon_Left_A")}});
            Hit("v.gunner");
          } else if (e.gunner.gunner != m_self.id) {
            Hit("v.gunner-heard");
          }
        } else if constexpr (std::is_same_v<E, events::VehicleBumpBy>) {
          Hit("v.bumped");
          if (m_carRun && m_task.goal == Goal::Drive)
            m_brakedUntilUs = 0; // the car run's wait is over
        } else if constexpr (std::is_same_v<E, events::ChaseChanged>) {
          if (e.chase.target == m_self.id)
            Hit("v.chased");
        } else if constexpr (std::is_same_v<E, events::TurretHeld>) {
          if (e.hands.flags & p::kHandsLetGo)
            return;
          Hit("v.turret-seen");
          // Another V on a field turret near us: a V that likes turrets wants
          // its turn (chaos at once, the others half the time) and puts its
          // hands on it, refused while the other holds it (the host's word:
          // TurretBusy to a guest).
          std::optional<p::Vec3> place;
          for (const auto &turret : FieldTurrets(m_config.start))
            if (devices::PlaceKey(turret) == e.hands.entity)
              place = turret;
          // From as far as it looks for a turret (NearTurret); chaos drops
          // whatever it does on foot but a takedown for it. The host's
          // hands are the turret race's: answered at once, whatever we do
          // on foot, again after anything that ended our walk, till the
          // host refuses us once. The host's refusal, TurretBusy,
          // crosses in a fuzz run's shards (sim.md, the every-type gate).
          const bool race =
              !m_turretAnswered && scene.self != scene.host && e.hands.player == scene.host;
          const bool idle = m_task.goal == Goal::Follow || m_task.goal == Goal::Wander;
          const bool onFoot = m_self.life == p::Life::Up && m_self.seat.vehicle == 0 && !m_paused &&
                              m_self.place == p::Place::City;
          const bool free = onFoot && (idle || (race && m_task.goal != Goal::Turret) ||
                                       (m_persona.worstMoments && m_task.goal != Goal::Takedown &&
                                        m_task.goal != Goal::Turret));
          // (The race's from 100 m; one heard busy, kept for our next pick.)
          if (!place || m_persona.Weight(Goal::Turret) <= 0.f ||
              (e.hands.entity == m_refusedTurret && nowUs < m_refusedUntilUs) ||
              Distance(*place, m_body.position) > (race ? 100.f : 50.f))
            return;
          if (race && !free) {
            m_raceTurret = {*place, e.hands.entity};
            return;
          }
          if (!free)
            return;
          if (!race) {
            if (nowUs < m_turnUs)
              return;
            m_turnUs = nowUs + Seconds(8.f, 15.f);
            if (!m_persona.worstMoments && !m_random.Chance(0.5))
              return;
          }
          m_raceTurret.reset();
          Finish(nowUs, out);
          TurretTurn(*place, e.hands.entity, nowUs, scene, out);
        } else if constexpr (std::is_same_v<E, events::PropsMoved>) {
          // Another game's moving props: our instances held to its word.
          for (const auto &entry : e.states.props) {
            const auto it = m_props.find({entry.entity, entry.part});
            if (it == m_props.end())
              continue;
            const auto moved = props::Unpack(entry);
            auto &prop = it->second;
            prop.position = moved.position;
            prop.velocity = moved.velocity;
            prop.yaw = YawOf(moved.orientation);
            prop.speaker = e.states.owner;
            prop.speakerUs = nowUs;
            prop.ours = false;
            Hit("v.prop-held");
          }
        } else if constexpr (std::is_same_v<E, events::PropRested>) {
          if (const auto it = m_props.find({e.rest.entity, e.rest.part}); it != m_props.end()) {
            it->second.position = e.rest.position;
            it->second.velocity = {};
            it->second.yaw = YawOf(e.rest.orientation);
            it->second.speaker = 0;
            it->second.ours = false;
          }
        } else if constexpr (std::is_same_v<E, events::Fractured>) {
          // Another game's world node body broke: ours breaks too.
          if (const auto part = props::NodePartOf(e.fracture.component))
            if (const auto it = m_props.find({e.fracture.entity, *part}); it != m_props.end()) {
              it->second.broken = true;
              it->second.velocity = {};
              it->second.ours = false;
            }
        } else if constexpr (std::is_same_v<E, events::PropPushed>) {
          // Another V pushed a prop our game runs: ours gets the same push,
          // unless it moves already (that V's puppet pushed it here). One
          // we had not met (a prop of the real game's street, soak-guest
          // 2026-12-05) stood where the pusher's did, as a real game's
          // body would: it answers the same, a motion and its rest.
          // Answered as the real game's script answers (props::AnswerPush):
          // given, followed already (our states answer), or refused, never
          // left to wait (soak-guest 2026-12-06: a broken one and pieces
          // past our state budget went unanswered, put back on the guest).
          // Our world stands still (our V's death screen, a loading
          // screen): our script takes no word of it, and the plugin's net
          // thread answers it late (props::PushUnheard), theirs to say.
          if (StandsStill(nowUs)) {
            out.push_back({p::PropRefused{.player = e.push.player,
                                          .entity = e.push.entity,
                                          .part = e.push.part,
                                          .reason = p::PropRefusal::Late}});
            Hit("v.prop-push-late");
            return;
          }
          auto [it, fresh] = m_props.try_emplace({e.push.entity, e.push.part});
          if (fresh)
            it->second.position = e.push.position;
          auto &prop = it->second;
          const auto following = static_cast<std::size_t>(
              std::ranges::count_if(m_props, [](const auto &entry) { return entry.second.ours; }));
          const auto answer = props::AnswerPush(true, prop.broken, false, prop.ours,
                                                following >= props::kMaxFollowed);
          if (answer == props::PushAnswer::Give) {
            // Along the ground only: our world has no ground to land it on
            // nor gravity to bring it down, and a real game's prop comes to
            // rest on its floor. Given the pusher's fall as well, ours rested
            // in the air or under the floor; the host put its body there,
            // which fell, was a touch again and pushed ours further down
            // (soak-host 2026-12-22: pieces held to our word under the
            // street, the host's at z -336 by the end, each touch asked of
            // us until our chaos guest vanished and four were put back).
            prop.velocity = {e.push.velocity.x, e.push.velocity.y, 0.f};
            prop.ours = true;
            prop.speaker = 0;
            prop.stillSinceUs = 0;
          } else if (answer != props::PushAnswer::Moving) {
            out.push_back({p::PropRefused{.player = e.push.player,
                                          .entity = e.push.entity,
                                          .part = e.push.part,
                                          .reason = answer == props::PushAnswer::Broken
                                                        ? p::PropRefusal::Broken
                                                        : p::PropRefusal::Absent}});
            Hit("v.prop-push-refused");
          }
          Hit("v.prop-push-taken");
        } else if constexpr (std::is_same_v<E, events::HostNpcVoice>) {
          Hit(e.voice.flags & p::kVoiceTrigger ? "v.heard-voice-trigger"
              : e.voice.flags & p::kVoiceLine  ? "v.heard-voice-line"
                                               : "v.heard-voice");
        } else if constexpr (std::is_same_v<E, events::HostNpcAnims>) {
          for (const auto &anim : e.anims.npcs)
            if (anim.aiEvent != 0) {
              Hit("v.boss-ai");
              break;
            }
        } else if constexpr (std::is_same_v<E, events::RemoteActivity>) {
          if (e.state.kind == p::ActivityKind::Remote)
            Hit("v.saw-remote-view");
        } else if constexpr (std::is_same_v<E, events::RemoteSeat>) {
          if (e.seat.seat == CName(remote_views::kRemoteSlot))
            Hit("v.saw-remote-drive");
        } else if constexpr (std::is_same_v<E, events::Story>) {
          // A text in the host's phone thread (its entry notified) with the
          // replies its readers may pick (the entries it made active): a
          // guest that answers picks one a moment later.
          if (const auto *text = std::get_if<p::Journal>(&e.message);
              text && !m_config.host && m_persona.answers && !text->snapshot &&
              text->entries.size() >= 2 && text->entries.front().notify) {
            m_replyEntry = text->entries[1 + m_random.Index(text->entries.size() - 1)].hash;
            m_replyUs = nowUs + Seconds(1.f, 3.f);
          }
          // A guest grouped with the host credits what it saw done (a set
          // that adds to the first).
          const auto *done = std::get_if<p::OpenWorldDone>(&e.message);
          if (done && !done->markers.empty() && m_heardOpenWorld)
            Hit("v.open-world-credit");
          if (done)
            m_heardOpenWorld = true;
        } else if constexpr (std::is_same_v<E, events::HostPlayerHack>) {
          Hit("v.hacked");
          Hurt(5.f, false, nowUs, scene, out);
          // A trace: it runs on our V for a while; at its end the netrunner's
          // squad knows where we are (its owner's to apply: HackTraced).
          if (e.hack.flags & p::kPlayerHackReveal)
            m_traces.emplace_back(e.hack.npc, nowUs + Seconds(2.f, 4.f));
          else
            m_uploads.emplace_back(e.hack.npc, nowUs + Seconds(1.f, 3.f));
        } else if constexpr (std::is_same_v<E, events::Combat>) {
          Heard(e.message, nowUs, scene, out);
        } else if constexpr (std::is_same_v<E, events::VehicleHackOn>) {
          if (m_car) {
            m_brakedUntilUs = nowUs + static_cast<std::uint64_t>(e.hack.seconds * 1e6f);
            Hit("v.car-hacked");
          }
        } else if constexpr (std::is_same_v<E, events::ReviveBy>) {
          if (e.revive.step == p::ReviveStep::Start)
            Hit("v.being-revived");
          if (e.revive.step == p::ReviveStep::Done && m_self.life == p::Life::Down) {
            m_health = 40.f;
            SetLife(p::Life::Up, nowUs, out);
            m_task = {.goal = Goal::Wander, .startUs = nowUs, .untilUs = nowUs + Seconds(1.f, 2.f)};
            Hit("v.revived");
          }
        } else if constexpr (std::is_same_v<E, events::SessionLost>) {
          if (m_self.life == p::Life::Down)
            SetLife(p::Life::Out, nowUs, out);
        } else if constexpr (std::is_same_v<E, events::RegroupOffered>) {
          // (Not from a turret's seat: the turret race's hold would end.)
          const bool free = m_self.life == p::Life::Up && m_self.seat.vehicle == 0 &&
                            m_self.place == p::Place::City && m_task.goal != Goal::Metro &&
                            m_task.goal != Goal::Takedown && m_turret == 0 && !m_paused;
          if (free && m_persona.comes && m_random.Chance(0.8)) {
            out.push_back(
                {p::RegroupAnswer{.to = e.offer.from, .offer = e.offer.offer, .accepted = true}});
            Finish(nowUs, out);
            Travel(e.offer.position + Forward(e.offer.yaw + kPi / 2.f) * 2.f, p::kEpochFastTravel,
                   nowUs, out);
            m_task = {
                .goal = Goal::Follow, .startUs = nowUs, .untilUs = nowUs + Seconds(6.f, 12.f)};
            Hit("v.regroup-yes");
          } else if (m_random.Chance(0.6)) {
            out.push_back(
                {p::RegroupAnswer{.to = e.offer.from, .offer = e.offer.offer, .accepted = false}});
            Hit("v.regroup-no");
          }
        } else if constexpr (std::is_same_v<E, events::NpcActionAnswered>) {
          Heard(e.reply, nowUs, scene, out);
        } else if constexpr (std::is_same_v<E, events::HostNpcHackState>) {
          Heard(e.state, nowUs, scene, out);
        } else if constexpr (std::is_same_v<E, events::HostNpcCue>) {
          if (e.cue.cue == p::NpcCueKind::PoiseBroken)
            m_brokenGuard.insert(e.cue.npc);
        } else if constexpr (std::is_same_v<E, events::WorldItemTakenBy>) {
          if (!m_claimed.contains(e.taken.id))
            return;
          Hit(e.taken.taker == m_self.id ? "v.item-taken" : "v.item-lost");
        } else if constexpr (std::is_same_v<E, events::EpochChanged>) {
          // Chaos: a hit aimed at the world that was just rebuilt, a kick at
          // a prop of it (its game, loading, answers late).
          if (!m_persona.worstMoments || m_self.life != p::Life::Up)
            return;
          KickAtWorst(nowUs, scene, out);
          for (const auto &[id, npc] : scene.npcs)
            if (npc.live) {
              out.push_back({p::NpcStrike{.npc = id, .damage = 10.f, .attackType = kAttackRanged}});
              Hit("v.chaos-strike-at-rebuild");
              return;
            }
        } else if constexpr (std::is_same_v<E, events::HostNpcGone>) {
          // Chaos: a grab on what just died (the host must refuse it).
          if (m_persona.worstMoments && e.gone.reason == p::kGoneDead &&
              m_self.life == p::Life::Up && nowUs >= m_chaosUs && m_task.goal != Goal::Takedown) {
            m_chaosUs = nowUs + 5 * kSecond;
            out.push_back({p::NpcAction{.npc = e.gone.npc, .kind = p::NpcActionKind::Grab}});
            Hit("v.chaos-grab-dead");
          }
        } else if constexpr (std::is_same_v<E, events::HostNpcHold>) {
          // Chaos: a grab on what someone else holds.
          if (m_persona.worstMoments && e.hold.player != p::kNoPlayer &&
              e.hold.player != m_self.id && m_self.life == p::Life::Up && nowUs >= m_chaosUs &&
              m_task.goal != Goal::Takedown) {
            m_chaosUs = nowUs + 5 * kSecond;
            out.push_back({p::NpcAction{.npc = e.hold.npc, .kind = p::NpcActionKind::Grab}});
            Hit("v.chaos-grab-held");
          }
        }
      },
      event);
}
} // namespace tandem::sim
