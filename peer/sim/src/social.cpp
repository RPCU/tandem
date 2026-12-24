#include "tandem/sim/social.hpp"

#include "tandem/presence.hpp"
#include "tandem/sim/player.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::sim {
namespace {
namespace p = proto;

constexpr std::uint64_t kSecond = 1'000'000;

// The test field's devices: a door, an access point, two windows and a
// security turret, placed entities (the same ids in every game).
constexpr std::uint64_t kDoor = 0xD00A'0000'0000'0001ull;
constexpr std::uint64_t kAccessPoint = 0xACCE'0000'0000'0001ull;
constexpr std::uint64_t kFieldTv = 0x7E1E'0000'0000'0001ull;
constexpr std::uint64_t kWindows[] = {0x61A5'0000'0000'0001ull, 0x61A5'0000'0000'0002ull};
constexpr std::uint64_t kSecurityTurret = 0x7E77'0000'0000'0001ull;
constexpr proto::Vec3 kTurretAt{-905.f, 1899.5f, 37.f};

// What shows on a V (presence.md, "Status effects"): the records its own
// game has on it for a Sandevistan and for optical camo.
constexpr std::string_view kSandevistanVisual = "BaseStatusEffect.SandevistanPlayerBuff";

const char *OutcomeName(p::SkipOutcome outcome) {
  switch (outcome) {
  case p::SkipOutcome::Applied:
    return "social.skip-applied";
  case p::SkipOutcome::Declined:
    return "social.skip-declined";
  case p::SkipOutcome::Lapsed:
    return "social.skip-lapsed";
  case p::SkipOutcome::Withdrawn:
    return "social.skip-withdrawn";
  case p::SkipOutcome::Refused:
    return "social.skip-refused";
  }
  return "social.skip-refused";
}
} // namespace

Social::Social(const Persona &persona, Config config, Random random, Coverage *coverage)
    : m_persona(persona), m_config(config), m_random(random), m_coverage(coverage) {
  m_level = static_cast<std::uint8_t>(5 + m_random.Index(40));
  // Who may drive our cars: a loner lends them to nobody.
  m_lend = m_persona.region > 0.f ? p::Lend::Never
           : m_random.Chance(0.7) ? p::Lend::Crew
                                  : p::Lend::WithOwner;
  // One game in three runs without something, by its own tandem.ini.
  if (m_random.Chance(0.3))
    m_degraded = p::Degraded{.entries = {{.id = "anim trace", .flags = p::kDegradedChosen}}};
  // Its car's paint: a custom colour half the time.
  m_paint = p::CarPaint{.vehicle = m_config.car};
  if (m_random.Chance(0.5)) {
    m_paint.flags = p::kPaintPrimary;
    m_paint.primaryR = static_cast<std::uint8_t>(m_random.Index(256));
    m_paint.primaryG = static_cast<std::uint8_t>(m_random.Index(256));
    m_paint.primaryB = static_cast<std::uint8_t>(m_random.Index(256));
  }
  // The host's rules: friendly fire and enemy scaling by its tandem.ini (a
  // hostile V's player plays with friendly fire on).
  if (m_config.host) {
    const bool friendlyFire = m_random.Chance(0.5) || persona.hostile;
    m_rules.flags = static_cast<std::uint8_t>((friendlyFire ? p::kRuleFriendlyFire : 0) |
                                              (m_random.Chance(0.6) ? p::kRuleEnemyScaling : 0));
    m_rules.enemyHealth = static_cast<std::uint8_t>(40 + m_random.Index(60));
    m_rules.levelGap = static_cast<std::uint8_t>(m_random.Index(13));
    m_rules.detection = static_cast<std::uint8_t>(m_random.Index(p::kMaxDetection + 1));
    m_rules.enemyDamage = static_cast<std::uint16_t>(
        p::kMinEnemyDamage + m_random.Index(p::kMaxEnemyDamage - p::kMinEnemyDamage + 1));
  }
  // Its own story's gates: Watson open, Dogtown by its save.
  m_gates = static_cast<std::uint8_t>(p::kGateWatsonOpen |
                                      (m_random.Chance(0.5) ? p::kGateDogtownOpen : 0));
  m_door = {.entity = kDoor, .cls = CName("DoorControllerPS"), .status = p::kDeviceOn};
  if (m_coverage && !m_config.host)
    for (const char *feature :
         {"social.interact-asked", "social.interact-answered", "social.text-reply", "device.ask",
          "device.use", "device.heard", "device.turret-seen", "device.turret-lost", "device.breach",
          "device.breach-answered"})
      m_coverage->Declare(feature);
  if (m_coverage && m_config.host)
    for (const char *feature :
         {"device.report", "device.requested", "device.asked", "device.turret-aim",
          "device.turret-shot", "device.turret-idle", "device.breach-by"})
      m_coverage->Declare(feature);
  if (m_coverage)
    for (const char *feature : {"device.fracture", "device.fractured"})
      m_coverage->Declare(feature);
  if (m_coverage)
    for (const char *feature : {"social.level-up",
                                "social.session-level",
                                "social.lend-heard",
                                "social.paint",
                                "social.paint-heard",
                                "social.degraded-heard",
                                "social.presence-heard",
                                "social.cue",
                                "social.cue-heard",
                                "social.hit-taken",
                                "social.hit-taken-heard",
                                "social.visuals",
                                "social.visuals-heard",
                                "social.throw",
                                "social.throw-knife",
                                "social.throw-heard",
                                "social.defended",
                                "social.heat",
                                "social.heat-heard",
                                "social.heat-cleared",
                                "social.crime",
                                "social.mark",
                                "social.mark-danger",
                                "social.mark-heard",
                                "social.tag",
                                "social.tag-heard",
                                "social.link-heard",
                                "social.link-declined",
                                "social.waypoint",
                                "social.waypoint-heard",
                                "social.skip-asked",
                                "social.skip-answered",
                                "social.skip-applied",
                                "social.skip-declined",
                                "social.skip-lapsed",
                                "social.skip-withdrawn",
                                "social.skip-refused",
                                "social.trade-asked",
                                "social.trade-accepted",
                                "social.trade-declined",
                                "social.trade-offer",
                                "social.trade-committed",
                                "social.trade-closed",
                                "social.rules-heard",
                                "social.install-heard",
                                "social.gates-heard"})
      m_coverage->Declare(feature);
}

std::uint64_t Social::Seconds(float low, float high) {
  const float scale = std::max(m_persona.tempo * m_config.pace, 0.05f);
  return static_cast<std::uint64_t>(m_random.Between(low, high) / scale * 1e6f);
}

void Social::Introduce(Outbox &out) const {
  if (m_config.host)
    out.push_back({m_rules});
  out.push_back({p::PlayerLevel{.level = m_level}});
  out.push_back({p::CarLend{.lend = m_lend}});
  if (m_degraded)
    out.push_back({*m_degraded});
  if (m_link)
    out.push_back({*m_link});
  out.push_back({p::StoryGates{.flags = m_gates}});
}

void Social::Rejoined() {
  m_presence.reset();
  m_visuals.clear();
  m_shown.clear();
  m_tagged.reset();
  m_waypoint = false;
  m_lastGoal = Goal::Count;
  m_declined.clear();
  m_heat = 0;
  m_heatState = {};
  m_flights.clear();
  m_skipOpen.reset();
  m_skipAsked.clear();
  m_skipTo.reset();
  m_deals.clear();
  m_applied.clear();
  m_painted = false;
  m_door = {.entity = kDoor, .cls = CName("DoorControllerPS"), .status = p::kDeviceOn};
  m_doorAsked = m_turretSeen = false;
  m_broken.clear();
  m_turretAim = p::kNoPlayer;
}

std::optional<std::int32_t> Social::TakeSkip() { return std::exchange(m_skipTo, std::nullopt); }

void Social::SayPresence(std::uint64_t nowUs, const SimV &v, Outbox &out) {
  const auto &self = v.Self();
  p::Presence now{.health = self.life == p::Life::Up ? presence::HealthCode(v.Health() / 100.f)
                                                     : std::uint8_t{0}};
  if (self.paused)
    now.flags |= p::kPresenceMenu;
  if (v.Doing() == Goal::Fight || nowUs - m_lastHurtUs < 5 * kSecond)
    now.flags |= p::kPresenceCombat;
  // Said when it changed enough to show (a few health points), at most four
  // times a second.
  if (m_presence && m_presence->flags == now.flags &&
      std::abs(int{m_presence->health} - int{now.health}) < 8 &&
      (now.health == 0) == (m_presence->health == 0))
    return;
  if (nowUs < m_nextPresenceUs)
    return;
  m_nextPresenceUs = nowUs + 250'000;
  m_presence = now;
  out.push_back({now});
}

void Social::Tick(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out) {
  if (scene.self == p::kNoPlayer)
    return;
  if (m_nextLevelUs == 0) {
    m_nextLevelUs = nowUs + Seconds(40.f, 90.f);
    m_nextSkipUs = nowUs + Seconds(20.f, 60.f);
    m_nextTradeUs = nowUs + Seconds(15.f, 45.f);
  }
  // A level now and then (the host's endpoint works out the session's).
  if (nowUs >= m_nextLevelUs) {
    m_nextLevelUs = nowUs + Seconds(40.f, 90.f);
    if (m_level < p::kMaxLevel) {
      ++m_level;
      out.push_back({p::PlayerLevel{.level = m_level}});
      Hit("social.level-up");
    }
  }
  // Our link: everyone (link = auto), a loner nobody, a speedrunner its
  // partner by name.
  if (!m_link) {
    p::Link link{.mode = m_persona.region > 0.f ? p::LinkMode::Off : p::LinkMode::Everyone};
    if (m_persona.name == "speedrunner") {
      if (const auto *partner = scene.Partner()) {
        link.mode = p::LinkMode::Listed;
        link.players = {partner->id};
      }
    }
    if (link.mode != p::LinkMode::Listed || !link.players.empty()) {
      m_link = link;
      out.push_back({link});
    }
  }
  // Our car's paint, once we sit in it.
  if (!m_painted && v.Self().seat.vehicle == m_config.car && v.Self().seat.owner == scene.self) {
    m_painted = true;
    out.push_back({m_paint});
    Hit("social.paint");
  }
  SayPresence(nowUs, v, out);
  Comms(nowUs, scene, v, out);
  Skips(nowUs, scene, v, out);
  Trades(nowUs, scene, v, out);
  Heat(nowUs, out);
  Throws(nowUs, out);
  Devices(nowUs, scene, v, out);
  m_lastGoal = v.Doing();
}

void Social::Comms(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out) {
  const auto goal = v.Doing();
  const auto &self = v.Self();
  if (goal == m_lastGoal)
    return;
  // What the last goal pinged, tagged or pinned goes with it.
  for (const auto &[id, target] : std::exchange(m_shown, {}))
    out.push_back({p::Mark{.id = id, .kind = p::MarkKind::None, .target = target}});
  if (m_tagged) {
    out.push_back(
        {p::Tag{.on = false, .targets = {{.kind = p::TargetKind::Npc, .id = *m_tagged}}}});
    m_tagged.reset();
  }
  if (m_waypoint && goal != Goal::Wander && goal != Goal::Drive) {
    m_waypoint = false;
    out.push_back({p::Waypoint{.kind = p::WaypointKind::None}});
  }
  if (self.life != p::Life::Up)
    return;
  // A fight: the enemy pinged ("look at this"), again as a danger now and then.
  const SeenNpc *nearest = nullptr;
  float best = 60.f;
  for (const auto &[id, npc] : scene.npcs)
    if (npc.live && !npc.body && Distance(npc.position, self.position) < best) {
      best = Distance(npc.position, self.position);
      nearest = &npc;
    }
  if ((goal == Goal::Fight || goal == Goal::Takedown) && nearest && m_random.Chance(0.5)) {
    const p::TargetRef target{.kind = p::TargetKind::Npc, .id = nearest->id};
    const auto id = ++m_marks;
    out.push_back({p::Mark{
        .id = id, .kind = p::MarkKind::Enemy, .target = target, .position = nearest->position}});
    m_shown[id] = target;
    Hit("social.mark");
    if (m_random.Chance(0.3)) {
      out.push_back({p::Mark{
          .id = id, .kind = p::MarkKind::Danger, .target = target, .position = nearest->position}});
      Hit("social.mark-danger");
    }
  }
  // A hack: its target scanned and tagged for the players linked with us.
  if (goal == Goal::Hack && nearest) {
    m_tagged = nearest->id;
    out.push_back(
        {p::Tag{.reason = m_random.Chance(0.5) ? p::TagReason::Scan : p::TagReason::Reveal,
                .on = true,
                .seconds = 8,
                .targets = {{.kind = p::TargetKind::Npc, .id = nearest->id}}}});
    Hit("social.tag");
  }
  // Where we go: a pin on the map.
  if ((goal == Goal::Wander || goal == Goal::Drive) && m_random.Chance(0.4)) {
    const float angle = m_random.Between(0.f, 2.f * kPi);
    m_waypoint = true;
    out.push_back(
        {p::Waypoint{.kind = m_random.Chance(0.7) ? p::WaypointKind::Pin : p::WaypointKind::Point,
                     .position = self.position + p::Vec3{std::cos(angle), std::sin(angle), 0.f} *
                                                     m_random.Between(40.f, 160.f)}});
    Hit("social.waypoint");
  }
  // A quest object of the host's on the way (a terminal of the field): our
  // game asks the host's whether to use it (story.md, "Quest interactions").
  if (!m_config.host && goal == Goal::Wander && m_random.Chance(0.3)) {
    out.push_back({p::QuestInteract{.target = 0x7E57'0000'0000'0001ull,
                                    .choice = CName("ActivateDevice"),
                                    .detail = CName("Open"),
                                    .seq = ++m_interacts,
                                    .position = self.position,
                                    .verdict = p::kInteractAsk,
                                    .flags = p::kInteractChecked}});
    Hit("social.interact-asked");
  }
  // A spot pinged on the way.
  if (goal == Goal::Wander && m_random.Chance(0.2)) {
    const auto id = ++m_marks;
    out.push_back({p::Mark{.id = id,
                           .kind = p::MarkKind::Spot,
                           .position = self.position + Forward(self.yaw) * 12.f,
                           .seconds = 5}});
    Hit("social.mark");
  }
}

void Social::Devices(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out) {
  const auto &self = v.Self();
  // A guest's world loads the door as its own save had it: the host is asked.
  if (!m_config.host && !m_doorAsked) {
    m_doorAsked = true;
    auto mine = m_door;
    mine.how = p::kDeviceAsk;
    out.push_back({mine});
    Hit("device.ask");
  }
  // The door used on the way (a new goal, now and then): the host's game
  // says what it is now, a guest's is its request.
  if (v.Doing() != m_lastGoal && self.life == p::Life::Up && m_random.Chance(0.15)) {
    const auto flags = static_cast<std::uint16_t>(m_door.flags ^ p::kDeviceOpen);
    if (m_config.host) {
      m_door.flags = flags;
      m_door.how = p::kDeviceLive;
      m_door.by = scene.self;
      out.push_back({m_door});
      Hit("device.report");
    } else {
      out.push_back({p::DeviceUse{.entity = kDoor,
                                  .cls = m_door.cls,
                                  .status = m_door.status,
                                  .flags = flags,
                                  .value = m_door.value,
                                  .seen = m_door.revision}});
      Hit("device.use");
    }
  }
  // A breach of the field's access point as a hack begins, now and then.
  if (v.Doing() == Goal::Hack && m_lastGoal != Goal::Hack && m_random.Chance(0.4)) {
    out.push_back({p::Breach{.entity = kAccessPoint,
                             .cls = CName("AccessPointControllerPS"),
                             .programs = {TweakDBID("MinigameAction.NetworkCameraFriendly")},
                             .flags = m_random.Chance(0.2) ? p::kBreachFailed : std::uint8_t{0}}});
    Hit("device.breach");
  }
  // A distraction on the field's TV as a hack begins, now and then: every
  // other game plays it (the host drops a second one while one holds).
  if (v.Doing() == Goal::Hack && m_lastGoal != Goal::Hack && m_random.Chance(0.4)) {
    out.push_back({p::DeviceHack{.entity = kFieldTv,
                                 .cls = CName("TVControllerPS"),
                                 .kind = p::DeviceHackKind::Distraction,
                                 .action = TweakDBID("DeviceAction.MalfunctionClassHack"),
                                 .seconds = m_random.Between(4.f, 12.f)}});
    Hit("device.hack");
  }
  // The host's security turret: it aims at a guest's V near it and fires;
  // a guest's copy says when it has locked its own V. A guest apart from
  // the host that speaks for its area's turrets (v56) aims and fires too.
  if (nowUs < m_nextTurretUs)
    return;
  m_nextTurretUs = nowUs + kSecond;
  if (!m_config.host && !scene.speaksForTurrets)
    m_turretAim = p::kNoPlayer; // the host, or another, speaks now
  if (m_config.host || scene.speaksForTurrets) {
    proto::PlayerId target = p::kNoPlayer;
    for (const auto &[id, player] : scene.players)
      if (player.Present() && player.life == p::Life::Up &&
          Distance(player.position, kTurretAt) < 25.f)
        target = id;
    if (target != p::kNoPlayer) {
      const auto *player = scene.Find(target);
      const p::TargetRef at{.kind = p::TargetKind::Player, .id = target};
      out.push_back({p::DeviceFire{.entity = kSecurityTurret,
                                   .kind = p::DeviceFireKind::Aim,
                                   .target = at,
                                   .at = player->position}});
      Hit(m_config.host ? "device.turret-aim" : "device.turret-speaker");
      if (m_random.Chance(0.5)) {
        out.push_back({p::DeviceFire{.entity = kSecurityTurret,
                                     .kind = p::DeviceFireKind::Shot,
                                     .target = at,
                                     .at = player->position,
                                     .timeUs = net::NowUs()}});
        Hit("device.turret-shot");
      }
    } else if (m_turretAim != p::kNoPlayer) {
      out.push_back({p::DeviceFire{.entity = kSecurityTurret, .kind = p::DeviceFireKind::Idle}});
      Hit("device.turret-idle");
    }
    m_turretAim = target;
  }
  if (!m_config.host) {
    const bool sees = self.life == p::Life::Up && self.place == p::Place::City &&
                      Distance(self.position, kTurretAt) < 25.f;
    if (sees != m_turretSeen) {
      m_turretSeen = sees;
      out.push_back(
          {p::DeviceFire{.entity = kSecurityTurret,
                         .kind = sees ? p::DeviceFireKind::Seen : p::DeviceFireKind::Lost}});
      Hit(sees ? "device.turret-seen" : "device.turret-lost");
    }
  }
}

void Social::Skips(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out) {
  const auto &self = v.Self();
  const bool free = self.life == p::Life::Up && self.place == p::Place::City && !self.paused &&
                    self.abilities == 0 && v.Doing() != Goal::Fight && !scene.players.empty();
  // Ours: asked now and then, withdrawn by chaos.
  if (!m_skipOpen && nowUs >= m_nextSkipUs) {
    m_nextSkipUs = nowUs + Seconds(45.f, 100.f);
    if (free && m_random.Chance(0.6)) {
      const auto hours = static_cast<std::int32_t>(1 + m_random.Index(6));
      m_skipOpen = ++m_skips;
      // Chaos takes it back a moment later, now and then.
      m_skipOpenUs =
          m_persona.worstMoments && m_random.Chance(0.4) ? nowUs + Seconds(0.5f, 2.f) : 0;
      out.push_back(
          {p::TimeSkip{.request = *m_skipOpen,
                       .reason = m_random.Chance(0.3) ? p::SkipReason::Sleep : p::SkipReason::Wait,
                       .fromSeconds = m_clock,
                       .toSeconds = m_clock + hours * 3600}});
      Hit("social.skip-asked");
    }
  }
  if (m_skipOpen && m_skipOpenUs != 0 && nowUs >= m_skipOpenUs) {
    m_skipOpenUs = 0;
    out.push_back({p::TimeSkipVote{
        .asker = scene.self, .request = *m_skipOpen, .accepted = false}}); // withdrawn
  }
  // Theirs: answered after a moment's thought, by the game's own conditions.
  for (auto it = m_skipAsked.begin(); it != m_skipAsked.end();) {
    if (nowUs < it->answerUs) {
      ++it;
      continue;
    }
    std::uint8_t why = p::kSkipNoReason;
    if (self.life != p::Life::Up)
      why = p::kSkipDown;
    else if (self.place != p::Place::City)
      why = p::kSkipElsewhere;
    else if (self.paused)
      why = p::kSkipPaused;
    else if (self.abilities != 0)
      why = p::kSkipTimeAbility;
    else if (v.Doing() == Goal::Fight)
      why = p::kSkipCombat;
    const bool yes = why == p::kSkipNoReason && m_persona.comes && m_random.Chance(0.85);
    // (A loner never answers: the request lapses.)
    if (m_persona.comes || m_random.Chance(0.3))
      out.push_back({p::TimeSkipVote{.asker = it->skip.from,
                                     .request = it->skip.request,
                                     .accepted = yes,
                                     .why = yes ? p::kSkipNoReason : why}});
    Hit("social.skip-answered");
    it = m_skipAsked.erase(it);
  }
}

void Social::Offer(p::TradeId id, Outbox &out) {
  auto &deal = m_deals[id];
  ++deal.mine;
  deal.mineSaid = true;
  deal.confirmed = false;
  p::TradeOffer offer{.id = id, .revision = deal.mine};
  // A few eddies, a med kit, or both; a sale now and then.
  if (m_random.Chance(0.6))
    offer.money = static_cast<std::uint32_t>(50 + m_random.Index(2000));
  if (m_random.Chance(0.7) || offer.money == 0)
    offer.items.push_back({.item = {.record = TweakDBID("Items.FirstAidWhiffV0"),
                                    .quantity = static_cast<std::uint32_t>(1 + m_random.Index(3))},
                           .stats = {{.stat = 0, .value = 1.f}}});
  if (m_random.Chance(0.15))
    offer.asks = static_cast<std::uint32_t>(m_random.Index(100));
  out.push_back({offer});
  Hit("social.trade-offer");
}

void Social::Trades(std::uint64_t nowUs, const Scene &scene, const SimV &v, Outbox &out) {
  const auto &self = v.Self();
  const auto *partner = scene.Partner();
  // Ours: asked when we stand together, both up and out of a fight.
  if (nowUs >= m_nextTradeUs) {
    m_nextTradeUs = nowUs + Seconds(40.f, 90.f);
    if (partner && partner->Present() && partner->life == p::Life::Up && self.life == p::Life::Up &&
        Distance(partner->position, self.position) < 10.f && m_deals.empty() && m_persona.helps &&
        m_random.Chance(0.6)) {
      const auto id = p::MakeTradeId(scene.self, ++m_tradeCount);
      m_deals[id] = {.id = id, .other = partner->id, .sinceUs = nowUs};
      out.push_back({p::Trade{.id = id, .to = partner->id, .verb = p::TradeVerb::Request}});
      Hit("social.trade-asked");
    }
  }
  for (auto it = m_deals.begin(); it != m_deals.end();) {
    auto &deal = it->second;
    // One asked of us: answered after a moment.
    if (deal.asked && !deal.open && nowUs >= deal.answerUs) {
      const bool yes = m_persona.helps && self.life == p::Life::Up && m_random.Chance(0.75);
      out.push_back({p::Trade{.id = deal.id,
                              .to = deal.other,
                              .verb = yes ? p::TradeVerb::Accept : p::TradeVerb::Close,
                              .reason = yes ? p::TradeReason::None : p::TradeReason::Declined}});
      Hit(yes ? "social.trade-accepted" : "social.trade-declined");
      if (!yes) {
        it = m_deals.erase(it);
        continue;
      }
      deal.open = true;
      deal.sinceUs = nowUs;
      Offer(deal.id, out);
    }
    // At the table: we confirm the pair we see; nobody waits for ever.
    if (deal.open && deal.mineSaid && deal.theirs != 0 && !deal.confirmed) {
      deal.confirmed = true;
      out.push_back({p::Trade{.id = deal.id,
                              .to = deal.other,
                              .verb = p::TradeVerb::Confirm,
                              .mine = deal.mine,
                              .theirs = deal.theirs}});
    }
    if (nowUs - deal.sinceUs > 40 * kSecond) {
      out.push_back({p::Trade{.id = deal.id,
                              .to = deal.other,
                              .verb = p::TradeVerb::Close,
                              .reason = p::TradeReason::Cancelled}});
      Hit("social.trade-closed");
      it = m_deals.erase(it);
      continue;
    }
    ++it;
  }
}

void Social::Heat(std::uint64_t nowUs, Outbox &out) {
  if (m_heat == 0)
    return;
  // The police lose us, search, give up.
  const auto since = nowUs - m_heatUs;
  auto state = m_heatState;
  std::uint8_t stage = m_heat;
  if (since > 24 * kSecond) {
    stage = 0;
    state = p::HeatState::Default;
  } else if (since > 16 * kSecond) {
    state = p::HeatState::Blinking;
  } else if (since > 8 * kSecond) {
    state = p::HeatState::Searching;
  }
  if (stage == m_heat && state == m_heatState)
    return;
  m_heat = stage;
  m_heatState = state;
  out.push_back({p::Heat{.stage = stage, .state = state}});
  if (stage == 0)
    Hit("social.heat-cleared");
}

void Social::OwnCrime(const p::Crime &crime, std::uint64_t nowUs, Outbox &out) {
  // Our own prevention system scores it.
  const std::uint8_t stage = crime.kind == p::CrimeKind::Kill ? 2 : 1;
  m_heat = static_cast<std::uint8_t>(std::min<int>(p::kMaxHeat, m_heat + stage));
  m_heatState = p::HeatState::Active;
  m_heatUs = nowUs;
  out.push_back({p::Heat{.stage = m_heat, .state = m_heatState}});
  Hit("social.heat");
}

void Social::Throws(std::uint64_t nowUs, Outbox &out) {
  for (auto &flight : m_flights) {
    if (flight.ended) {
      // A knife stuck in a wall: picked up a while later.
      if (flight.goneUs != 0 && nowUs >= flight.goneUs) {
        out.push_back(
            {p::ThrowEnd{.id = flight.id, .how = p::ThrowEndKind::Gone, .position = flight.to}});
        flight.goneUs = 0;
      }
      continue;
    }
    if (nowUs >= flight.endUs) {
      flight.ended = true;
      const bool knife = flight.kind == p::ThrowKind::Knife;
      out.push_back({p::ThrowEnd{.id = flight.id,
                                 .how = knife ? p::ThrowEndKind::Stuck : p::ThrowEndKind::Exploded,
                                 .position = flight.to}});
      if (knife)
        flight.goneUs = nowUs + Seconds(3.f, 6.f);
      continue;
    }
    if (nowUs >= flight.nextPathUs) {
      flight.nextPathUs = nowUs + static_cast<std::uint64_t>(1e6f / p::kThrowPathHz);
      const float at =
          static_cast<float>(nowUs - flight.startUs) /
          static_cast<float>(std::max<std::uint64_t>(flight.endUs - flight.startUs, 1));
      const auto way = flight.to - flight.from;
      const float seconds = static_cast<float>(flight.endUs - flight.startUs) / 1e6f;
      auto position = flight.from + way * at;
      position.z += 4.f * at * (1.f - at) * 3.f; // its arc
      out.push_back({p::ThrowPath{.id = flight.id,
                                  .position = position,
                                  .velocity = way * (1.f / std::max(seconds, 0.1f))}});
    }
  }
  std::erase_if(m_flights, [](const Flight &f) { return f.ended && f.goneUs == 0; });
}

void Social::Saw(const Outbox &written, std::uint64_t nowUs, const Scene &scene, const SimV &v,
                 Outbox &out) {
  const auto &self = v.Self();
  bool visuals = false;
  for (const auto &outgoing : written) {
    const auto &message = outgoing.message;
    if (const auto *shot = std::get_if<p::Shot>(&message); shot && shot->effect == 16) {
      // Where the bullet stopped: on a body in front of us, or nowhere.
      const bool flesh = m_random.Chance(0.5);
      out.push_back({p::Cue{.kind = p::CueKind::Trace,
                            .arg = flesh ? p::kTraceCharacter : p::kTraceNothing,
                            .at = self.position + Forward(self.yaw) * (flesh ? 12.f : 40.f) +
                                  p::Vec3{0.f, 0.f, 1.3f}}});
      Hit("social.cue");
      // A window of the field in the way, now and then: it breaks, for good.
      for (std::size_t i = 0; i < std::size(kWindows); ++i) {
        const auto at = kTurretAt + p::Vec3{static_cast<float>(i) * 6.f - 3.f, -6.f, 0.f};
        if (!m_broken.contains(kWindows[i]) && Distance(at, self.position) < 30.f &&
            m_random.Chance(0.05)) {
          m_broken.insert(kWindows[i]);
          out.push_back({p::Fracture{
              .entity = kWindows[i], .component = CName("glass"), .at = at, .level = 1}});
          Hit("device.fracture");
        }
      }
    } else if (const auto *strike = std::get_if<p::NpcStrike>(&message);
               strike && (strike->flags & p::kStrikeMelee)) {
      out.push_back({p::Cue{
          .kind = p::CueKind::MeleeHit, .arg = p::kTraceCharacter, .at = strike->position}});
      Hit("social.cue");
    } else if (const auto *effect = std::get_if<p::TimeEffect>(&message)) {
      std::erase(m_visuals, TweakDBID(kSandevistanVisual));
      if (effect->abilities & p::kTimeSandevistan)
        m_visuals.push_back(TweakDBID(kSandevistanVisual));
      visuals = true;
    } else if (const auto *stealth = std::get_if<p::Stealth>(&message)) {
      std::erase_if(m_visuals,
                    [&](std::uint64_t record) { return record != TweakDBID(kSandevistanVisual); });
      if ((stealth->flags & p::kStealthCamo) && stealth->camo != 0)
        m_visuals.push_back(stealth->camo);
      visuals = true;
    } else if (std::holds_alternative<p::AreaHit>(message)) {
      // A grenade at the partner: thrown, it flies, it goes off.
      const auto &area = std::get<p::AreaHit>(message);
      Flight flight{.id = ++m_throws,
                    .kind = p::ThrowKind::Grenade,
                    .from = self.position + p::Vec3{0.f, 0.f, 1.5f},
                    .to = area.position,
                    .startUs = nowUs,
                    .endUs = nowUs + 1'200'000,
                    .nextPathUs = nowUs + 250'000};
      out.push_back({p::Throw{.id = flight.id,
                              .kind = flight.kind,
                              .item = area.weapon,
                              .origin = flight.from,
                              .velocity = (flight.to - flight.from) * (1.f / 1.2f),
                              .at = area.player}});
      m_flights.push_back(flight);
      Hit("social.throw");
    }
  }
  // A knife thrown in a fight, now and then, at what we fight.
  if (v.Doing() != Goal::Fight)
    m_nextKnifeUs = 0;
  else if (m_nextKnifeUs == 0)
    m_nextKnifeUs = nowUs + Seconds(3.f, 12.f);
  if (v.Doing() == Goal::Fight && self.life == p::Life::Up && m_flights.size() < 3 &&
      nowUs >= m_nextKnifeUs) {
    m_nextKnifeUs = nowUs + Seconds(8.f, 20.f);
    for (const auto &[id, npc] : scene.npcs) {
      if (!npc.live || Distance(npc.position, self.position) > 25.f ||
          std::abs(npc.position.z - self.position.z) > 10.f)
        continue;
      Flight flight{.id = ++m_throws,
                    .kind = p::ThrowKind::Knife,
                    .from = self.position + p::Vec3{0.f, 0.f, 1.5f},
                    .to = npc.position + p::Vec3{0.f, 0.f, 1.2f},
                    .startUs = nowUs,
                    .endUs = nowUs + 500'000,
                    .nextPathUs = nowUs + 250'000};
      out.push_back({p::Throw{.id = flight.id,
                              .kind = flight.kind,
                              .item = TweakDBID("Items.Preset_Knife_Default"),
                              .origin = flight.from,
                              .velocity = (flight.to - flight.from) * 2.f,
                              .npc = id}});
      m_flights.push_back(flight);
      Hit("social.throw-knife");
      break;
    }
  }
  if (visuals) {
    std::ranges::sort(m_visuals);
    out.push_back({p::StatusVisuals{.records = m_visuals}});
    Hit("social.visuals");
  }
}

void Social::HitBy(const p::PlayerHit &hit, const Scene &scene, const SimV &v, Outbox &out) {
  (void)scene;
  m_lastHurtUs = net::NowUs();
  const float damage = hit.physical + hit.thermal + hit.electric + hit.chemical;
  const auto direction = v.Self().position - hit.position;
  const float length = std::max(Length(direction), 0.01f);
  out.push_back({p::HitTaken{
      .by = hit.npc != 0 ? p::HitBy::Npc : p::HitBy::World,
      .attacker = hit.npc,
      .attackType = hit.attackType,
      .flags = static_cast<std::uint8_t>((hit.flags & p::kHitMelee) ? p::kHitTakenMelee : 0),
      .share = static_cast<std::uint8_t>(std::clamp(damage / 100.f * 255.f, 1.f, 255.f)),
      .offset = {0.f, 0.f, 1.2f},
      .direction = {direction.x / length, direction.y / length, 0.f}}});
  Hit("social.hit-taken");
}

void Social::On(const SessionEvent &event, std::uint64_t nowUs, const Scene &scene, const SimV &v,
                Outbox &out) {
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::HitByNpc>) {
          // A guest's V hit by the host's NPC: shown on our puppet there;
          // a melee blow blocked now and then (its attacker staggers).
          if (m_config.host)
            return;
          HitBy(e.hit, scene, v, out);
          if ((e.hit.flags & p::kHitMelee) && e.hit.npc != 0 && m_random.Chance(0.3)) {
            out.push_back({p::Defended{.npc = e.hit.npc,
                                       .how = m_random.Chance(0.7) ? p::DefendKind::Blocked
                                                                   : p::DefendKind::Parried}});
            Hit("social.defended");
          }
        } else if constexpr (std::is_same_v<E, events::HostWorld>) {
          m_clock = e.world.gameTimeSeconds;
        } else if constexpr (std::is_same_v<E, events::HostDevice>) {
          if (e.state.entity == kDoor) {
            m_door = e.state;
            Hit("device.heard");
          }
        } else if constexpr (std::is_same_v<E, events::DeviceRequested>) {
          // Host: our game brings its own door there, and says what it is.
          if (e.use.entity != kDoor)
            return;
          m_door.status = e.use.status;
          m_door.flags = e.use.flags;
          m_door.value = e.use.value;
          m_door.by = e.use.player;
          m_door.how = p::kDeviceLive;
          out.push_back({m_door});
          Hit("device.requested");
        } else if constexpr (std::is_same_v<E, events::DeviceAsked>) {
          // Host: a guest's world has a device our record lacks: our game's.
          if (e.state.entity != kDoor)
            return;
          auto ours = m_door;
          ours.how = p::kDeviceQuiet;
          out.push_back({ours});
          Hit("device.asked");
        } else if constexpr (std::is_same_v<E, events::BreachBy>) {
          Hit("device.breach-by");
        } else if constexpr (std::is_same_v<E, events::BreachAnswered>) {
          Hit("device.breach-answered");
        } else if constexpr (std::is_same_v<E, events::Fractured>) {
          m_broken.insert(e.fracture.entity);
          Hit("device.fractured");
        } else if constexpr (std::is_same_v<E, events::CrimeReported>) {
          OwnCrime(e.crime, nowUs, out);
          Hit("social.crime");
        } else if constexpr (std::is_same_v<E, events::RemoteHeat>) {
          Hit("social.heat-heard");
        } else if constexpr (std::is_same_v<E, events::RemotePresence>) {
          Hit("social.presence-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteCue>) {
          Hit("social.cue-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteHitTaken>) {
          Hit("social.hit-taken-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteStatusVisuals>) {
          Hit("social.visuals-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteInstall>) {
          Hit("social.install-heard");
        } else if constexpr (std::is_same_v<E, events::MarkFrom>) {
          Hit("social.mark-heard");
        } else if constexpr (std::is_same_v<E, events::TagFrom>) {
          Hit("social.tag-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteWaypoint>) {
          Hit("social.waypoint-heard");
        } else if constexpr (std::is_same_v<E, events::RemoteLink>) {
          Hit("social.link-heard");
          // Asked to link while we link with nobody: declined, once.
          const bool asks = (e.link.mode == p::LinkMode::Everyone &&
                             !std::ranges::contains(e.link.players, scene.self)) ||
                            (e.link.mode == p::LinkMode::Listed &&
                             std::ranges::contains(e.link.players, scene.self));
          if (asks && m_link && m_link->mode == p::LinkMode::Off &&
              m_declined.insert(e.link.player).second) {
            out.push_back({p::LinkDecline{.to = e.link.player, .reason = p::kLinkDeclineRefused}});
          }
        } else if constexpr (std::is_same_v<E, events::LinkDeclined>) {
          Hit("social.link-declined");
        } else if constexpr (std::is_same_v<E, events::TimeSkipAsked>) {
          m_skipAsked.push_back({.skip = e.skip, .answerUs = nowUs + Seconds(1.f, 4.f)});
        } else if constexpr (std::is_same_v<E, events::TimeSkipEnded>) {
          Hit(OutcomeName(e.result.outcome));
          if (e.result.asker == scene.self && m_skipOpen && e.result.request == *m_skipOpen)
            m_skipOpen.reset();
          std::erase_if(m_skipAsked, [&](const Asked &asked) {
            return asked.skip.from == e.result.asker && asked.skip.request == e.result.request;
          });
          if (e.result.outcome == p::SkipOutcome::Applied) {
            m_clock = e.result.toSeconds;
            m_skipTo = e.result.toSeconds;
          }
        } else if constexpr (std::is_same_v<E, events::Story>) {
          if (const auto *journal = std::get_if<p::Journal>(&e.message)) {
            // A text of the host's thread: a guest answers it.
            for (const auto &entry : journal->entries)
              if (!m_config.host && !journal->snapshot && (entry.hash >> 24) == 0x7E) {
                out.push_back({p::PhoneReply{.choiceEntry = entry.hash}});
                Hit("social.text-reply");
              }
          } else if (const auto *answer = std::get_if<p::QuestInteract>(&e.message);
                     answer && answer->verdict != p::kInteractAsk) {
            Hit("social.interact-answered");
          } else if (std::holds_alternative<p::StoryGates>(e.message)) {
            Hit("social.gates-heard");
          }
        } else if constexpr (std::is_same_v<E, events::Trade>) {
          if (const auto *trade = std::get_if<p::Trade>(&e.message)) {
            if (trade->verb == p::TradeVerb::Request && trade->to == scene.self) {
              m_deals[trade->id] = {.id = trade->id,
                                    .other = trade->from,
                                    .answerUs = nowUs + Seconds(1.f, 3.f),
                                    .sinceUs = nowUs,
                                    .asked = true};
            } else if (const auto it = m_deals.find(trade->id); it != m_deals.end()) {
              if (trade->verb == p::TradeVerb::Accept && !it->second.open) {
                it->second.open = true;
                it->second.sinceUs = nowUs;
                Offer(trade->id, out);
              } else if (trade->verb == p::TradeVerb::Close) {
                Hit("social.trade-closed");
                m_deals.erase(it);
              }
            }
          } else if (const auto *offer = std::get_if<p::TradeOffer>(&e.message)) {
            if (const auto it = m_deals.find(offer->id); it != m_deals.end() &&
                                                         offer->player != scene.self &&
                                                         offer->revision != it->second.theirs) {
              it->second.theirs = offer->revision;
              it->second.confirmed = false;
            }
          } else if (const auto *commit = std::get_if<p::TradeCommit>(&e.message)) {
            // Each game applies a trade once: what its side gives, what it takes.
            if (m_applied.insert(commit->id).second) {
              out.push_back({p::Trade{.id = commit->id,
                                      .to = m_deals.contains(commit->id) ? m_deals[commit->id].other
                                                                         : p::kNoPlayer,
                                      .verb = p::TradeVerb::Applied}});
              Hit("social.trade-committed");
            }
            m_deals.erase(commit->id);
          }
        } else if constexpr (std::is_same_v<E, events::Combat>) {
          if (std::holds_alternative<p::SessionLevel>(e.message))
            Hit("social.session-level");
          else if (std::holds_alternative<p::CarLend>(e.message))
            Hit("social.lend-heard");
          else if (std::holds_alternative<p::CarPaint>(e.message))
            Hit("social.paint-heard");
          else if (std::holds_alternative<p::Degraded>(e.message))
            Hit("social.degraded-heard");
          else if (std::holds_alternative<p::Rules>(e.message))
            Hit("social.rules-heard");
          else if (std::holds_alternative<p::Throw>(e.message))
            Hit("social.throw-heard");
          else if (const auto *area = std::get_if<p::AreaHit>(&e.message);
                   area && area->player == scene.self) {
            m_lastHurtUs = nowUs;
            const auto direction = area->direction;
            out.push_back({p::HitTaken{.by = p::HitBy::Player,
                                       .attacker = area->from,
                                       .attackType = area->attackType,
                                       .share = 20,
                                       .offset = {0.f, 0.f, 1.f},
                                       .direction = direction}});
            Hit("social.hit-taken");
          }
        }
      },
      event);
}
} // namespace tandem::sim
