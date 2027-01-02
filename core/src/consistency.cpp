#include "tandem/consistency.hpp"

#include "tandem/regions.hpp"

#include <algorithm>
#include <bit>
#include <format>

namespace tandem::consistency {
namespace {
thread_local Trail *g_trail = nullptr;
}

Trail::Trail() : m_outer(g_trail) { g_trail = this; }
Trail::~Trail() { g_trail = m_outer; }

void Hasher::Byte(std::uint8_t byte) {
  m_hash ^= byte;
  m_hash *= 16777619u;
}

Hasher &Hasher::Add(std::uint64_t value) {
  if (g_trail)
    g_trail->m_values.push_back(std::format("{:#x}", value));
  for (int i = 0; i < 8; ++i)
    Byte(static_cast<std::uint8_t>(value >> (8 * i)));
  return *this;
}

Hasher &Hasher::Add(float value) {
  if (g_trail)
    g_trail->m_values.push_back(std::format("{}f", value));
  const auto bits = std::bit_cast<std::uint32_t>(value);
  for (int i = 0; i < 8; ++i)
    Byte(static_cast<std::uint8_t>(std::uint64_t{bits} >> (8 * i)));
  return *this;
}

Hasher &Hasher::Add(std::string_view text) {
  if (g_trail)
    g_trail->m_values.push_back(std::format("\"{}\"", text));
  const auto size = std::uint64_t{text.size()};
  for (int i = 0; i < 8; ++i)
    Byte(static_cast<std::uint8_t>(size >> (8 * i)));
  for (const char c : text)
    Byte(static_cast<std::uint8_t>(c));
  return *this;
}

std::uint32_t WorldDigest(const std::optional<proto::World> &world,
                          const std::optional<proto::Difficulty> &difficulty,
                          const std::optional<proto::Rules> &rules) {
  Hasher hash;
  if (world)
    hash.Add(std::uint64_t{world->revision})
        .Add(static_cast<std::uint64_t>(world->gameTimeSeconds))
        .Add(world->weather)
        .Add(std::uint64_t{world->timePaused})
        .Add(world->rainMoisture)
        .Add(world->rainPuddles);
  if (difficulty)
    hash.Add(std::uint64_t{0xD0}).Add(std::uint64_t{difficulty->level});
  if (rules)
    hash.Add(std::uint64_t{0xD1})
        .Add(std::uint64_t{rules->flags})
        .Add(std::uint64_t{rules->enemyHealth})
        .Add(std::uint64_t{rules->levelGap})
        .Add(std::uint64_t{rules->detection})
        .Add(std::uint64_t{rules->enemyDamage});
  return hash.Value();
}

std::uint32_t NpcDigest(const std::map<proto::NpcId, proto::NpcSpawn> &npcs,
                        const std::map<proto::NpcId, proto::NpcHealth> &health,
                        const std::map<proto::NpcId, proto::NpcHold> &holds,
                        const std::map<proto::NpcId, proto::PlayerId> &owners,
                        const NpcFilter &only, std::uint16_t *count,
                        const std::map<proto::NpcId, proto::NpcScale> *scales,
                        const std::map<proto::NpcId, proto::BossState> *bosses,
                        const std::map<proto::NpcId, proto::NpcAttitude> *attitudes,
                        const std::map<proto::NpcId, proto::NpcRarity> *rarities) {
  Hasher hash;
  std::size_t counted = 0;
  for (const auto &[id, spawn] : npcs) {
    const auto announcer = regions::Announcer(id);
    const auto owned = owners.find(id);
    const auto owner = owned == owners.end() ? announcer : owned->second;
    if (only && !only(id, owner))
      continue;
    ++counted;
    hash.Add(std::uint64_t{id}).Add(spawn.record).Add(spawn.appearance).Add(spawn.variant);
    // Health of the NPCs shared now only: what the host said of one that
    // died or went is no one's business.
    if (const auto it = health.find(id); it != health.end()) {
      hash.Add(it->second.health);
      // Protected (it cannot die now): said, or not (none is the same).
      if (it->second.flags != 0)
        hash.Add(std::uint64_t{0xE3}).Add(std::uint64_t{it->second.flags});
    }
    if (const auto it = holds.find(id); it != holds.end())
      hash.Add(std::uint64_t{0xE0})
          .Add(std::uint64_t{it->second.player})
          .Add(std::uint64_t{static_cast<std::uint8_t>(it->second.how)});
    // Handed over: whoever runs it now.
    if (owner != announcer)
      hash.Add(std::uint64_t{0xE1}).Add(std::uint64_t{owner});
    // Scaled for more than one player (alone, said or not, is the same).
    if (scales)
      if (const auto it = scales->find(id); it != scales->end() && it->second.players > 1)
        hash.Add(std::uint64_t{0xE2}).Add(std::uint64_t{it->second.players});
    // A boss's phase effects and weak spots, as its owner said them.
    if (bosses)
      if (const auto it = bosses->find(id); it != bosses->end()) {
        hash.Add(std::uint64_t{0xE4});
        for (const auto effect : it->second.effects)
          hash.Add(effect);
        hash.Add(std::uint64_t{0xE5});
        for (const auto spot : it->second.spots)
          hash.Add(std::uint64_t{spot});
      }
    // Its attitude to each V, as its owner said it.
    if (attitudes)
      if (const auto it = attitudes->find(id); it != attitudes->end())
        hash.Add(std::uint64_t{0xE6}).Add(std::uint64_t{it->second.towards});
    // Its rarity and the defences it scales, as its owner said them.
    if (rarities)
      if (const auto it = rarities->find(id); it != rarities->end())
        hash.Add(std::uint64_t{0xE7})
            .Add(std::uint64_t{it->second.rarity})
            .Add(it->second.hitShapeArmor)
            .Add(it->second.blastReduction);
  }
  if (count)
    *count = static_cast<std::uint16_t>(std::min<std::size_t>(counted, 0xFFFF));
  return hash.Value();
}

std::uint32_t TrafficDigest(const std::map<proto::TrafficId, proto::TrafficSpawn> &traffic,
                            const std::map<proto::TrafficId, proto::TrafficStatus> &status,
                            const std::map<proto::TrafficId, proto::PlayerId> &owners,
                            const TrafficFilter &only, std::uint16_t *count) {
  Hasher hash;
  std::size_t counted = 0;
  for (const auto &[id, spawn] : traffic) {
    const auto announcer = proto::TrafficOwner(id);
    const auto owned = owners.find(id);
    const auto owner = owned == owners.end() ? announcer : owned->second;
    if (only && !only(id, owner))
      continue;
    ++counted;
    hash.Add(std::uint64_t{id}).Add(spawn.record).Add(spawn.appearance).Add(spawn.entity);
    // Handed over: whoever runs it now.
    if (owner != announcer)
      hash.Add(std::uint64_t{0xE2}).Add(std::uint64_t{owner});
    // Without a status it stands as it was announced; a status that says
    // just that (whole, the spawn's flags) is the same as none: a receiver
    // keeps the hand-over's word as its status, the host only what differs
    // from the spawn (sim-fuzz: a loop of resyncs that never healed it).
    const auto it = status.find(id);
    const bool announced =
        it == status.end() ||
        (it->second.health == 1.f && it->second.flags == (spawn.flags & proto::kTrafficStatusMask));
    if (!announced)
      hash.Add(it->second.health).Add(std::uint64_t{it->second.flags});
    else
      hash.Add(std::uint64_t{0xE1}).Add(std::uint64_t{spawn.flags});
  }
  if (count)
    *count = static_cast<std::uint16_t>(std::min<std::size_t>(counted, 0xFFFF));
  return hash.Value();
}

std::uint32_t PlayersDigest(const PlayersView &players, proto::PlayerId self) {
  Hasher hash;
  for (const auto &[id, info] : players.roster)
    hash.Add(std::uint64_t{id})
        .Add(info.name)
        .Add(std::uint64_t{static_cast<std::uint8_t>(info.body)});
  hash.Add(std::uint64_t{0xA0});
  for (const auto &[id, a] : players.appearances)
    if (id != self) {
      hash.Add(std::uint64_t{id}).Add(std::uint64_t{a.revision}).Add(std::uint64_t{a.look.size()});
      for (const auto &key : a.look)
        hash.Add(key.resource).Add(key.definition);
      for (const auto item : a.items)
        hash.Add(item);
      for (const auto &part : a.shape)
        hash.Add(part.region).Add(part.target);
      hash.Add(std::uint64_t{a.drawnArms});
      for (const auto &key : a.drawn)
        hash.Add(key.resource).Add(key.definition);
      hash.Add(a.armColours);
    }
  hash.Add(std::uint64_t{0xA1});
  for (const auto &[id, h] : players.held)
    if (id != self)
      hash.Add(std::uint64_t{id}).Add(std::uint64_t{h.revision}).Add(h.right).Add(h.left);
  hash.Add(std::uint64_t{0xA2});
  for (const auto &[id, s] : players.seats)
    if (id != self)
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{s.revision})
          .Add(s.vehicle)
          .Add(s.seat)
          .Add(std::uint64_t{s.owner});
  hash.Add(std::uint64_t{0xA3});
  for (const auto &[id, r] : players.radios)
    if (id != self)
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{r.revision})
          .Add(std::uint64_t{r.on})
          .Add(static_cast<std::uint64_t>(r.station))
          .Add(r.track);
  hash.Add(std::uint64_t{0xA4});
  for (const auto &[id, s] : players.stealth)
    if (id != self)
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{s.revision})
          .Add(std::uint64_t{s.flags})
          .Add(s.visibility)
          .Add(s.camo);
  hash.Add(std::uint64_t{0xA5});
  for (const auto id : players.paused)
    if (id != self)
      hash.Add(std::uint64_t{id});
  hash.Add(std::uint64_t{0xA6});
  // (Not its beat: one on its way would read as a mismatch.)
  for (const auto &[id, t] : players.time)
    if (id != self)
      hash.Add(std::uint64_t{id}).Add(std::uint64_t{t.abilities}).Add(t.scale);
  hash.Add(std::uint64_t{0xA7});
  for (const auto &[id, v] : players.lives)
    if (id != self && v.life != proto::Life::Up)
      hash.Add(std::uint64_t{id}).Add(std::uint64_t{static_cast<std::uint8_t>(v.life)});
  hash.Add(std::uint64_t{0xA8});
  for (const auto &[id, e] : players.elsewhere)
    if (id != self && e.place != proto::Place::City)
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{static_cast<std::uint8_t>(e.place)})
          .Add(std::uint64_t{e.flags})
          .Add(e.anchor.x)
          .Add(e.anchor.y)
          .Add(e.anchor.z);
  hash.Add(std::uint64_t{0xA9});
  for (const auto &[id, h] : players.heat)
    if (id != self && h.stage != 0)
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{h.stage})
          .Add(std::uint64_t{static_cast<std::uint8_t>(h.state)});
  hash.Add(std::uint64_t{0xAA});
  for (const auto &[id, a] : players.activities)
    if (id != self && a.kind != proto::ActivityKind::None) {
      // A remote view's place moves with a car it drives: not hashed (the
      // next word carries it), its car is.
      const auto at = a.kind == proto::ActivityKind::Remote ? proto::Vec3{} : a.anchor;
      hash.Add(std::uint64_t{id})
          .Add(std::uint64_t{static_cast<std::uint8_t>(a.kind)})
          .Add(std::uint64_t{a.flags})
          .Add(a.device)
          .Add(a.workspot)
          .Add(std::uint64_t{a.entry})
          .Add(at.x)
          .Add(at.y)
          .Add(at.z)
          .Add(std::uint64_t{a.traffic});
    }
  // Comms: links that share with someone, waypoints that are set (an off
  // link and no waypoint count like one never heard of).
  if (players.links) {
    hash.Add(std::uint64_t{0xAB});
    for (const auto &[id, l] : *players.links)
      if (id != self && (l.mode != proto::LinkMode::Off || !l.players.empty())) {
        hash.Add(std::uint64_t{id}).Add(std::uint64_t{static_cast<std::uint8_t>(l.mode)});
        for (const auto other : l.players)
          hash.Add(std::uint64_t{other});
      }
  }
  if (players.waypoints) {
    hash.Add(std::uint64_t{0xAC});
    for (const auto &[id, w] : *players.waypoints)
      if (id != self && w.kind != proto::WaypointKind::None)
        hash.Add(std::uint64_t{id})
            .Add(std::uint64_t{static_cast<std::uint8_t>(w.kind)})
            .Add(w.position.x)
            .Add(w.position.y)
            .Add(w.position.z);
  }
  if (players.regionPairs) {
    hash.Add(std::uint64_t{0xAD});
    for (const auto id : *players.regionPairs)
      hash.Add(std::uint64_t{id});
  }
  return hash.Value();
}

std::uint8_t Differences(const proto::Digest &a, const proto::Digest &b) {
  std::uint8_t out = 0;
  if (a.world != b.world)
    out |= proto::kDomainWorld;
  if (a.npcs != b.npcs || a.npcCount != b.npcCount)
    out |= proto::kDomainNpcs;
  if (a.story != b.story)
    out |= proto::kDomainStory;
  if (a.players != b.players)
    out |= proto::kDomainPlayers;
  return out;
}

std::uint8_t Checker::Compare(const proto::Digest &host, const proto::Digest &ours,
                              std::uint64_t nowUs) {
  const auto differ = Differences(host, ours);
  if (differ)
    ++m_mismatches;
  // Twice in a row: the first may have raced a transfer still on its way.
  const auto twice = static_cast<std::uint8_t>(differ & m_last);
  m_last = differ;
  std::uint8_t ask = 0;
  for (std::size_t bit = 0; bit < m_askedUs.size(); ++bit) {
    const auto domain = static_cast<std::uint8_t>(1u << bit);
    if ((twice & domain) == 0)
      continue;
    if (m_askedUs[bit] != 0 && nowUs - m_askedUs[bit] < m_cooldownUs)
      continue;
    m_askedUs[bit] = nowUs;
    ask |= domain;
  }
  if (ask) {
    ++m_requests;
    // Asked: what differed is on its way; count afresh from the answer.
    m_last &= static_cast<std::uint8_t>(~ask);
  }
  return ask;
}

bool NoticeGate::Allow(std::string_view key, std::uint64_t nowUs, std::uint64_t gapUs) {
  const auto it = m_lastUs.find(key);
  if (it != m_lastUs.end() && nowUs - it->second < gapUs)
    return false;
  m_lastUs.insert_or_assign(std::string(key), nowUs);
  return true;
}

const std::uint64_t *DealtAt(const proto::Message &message) {
  using namespace proto;
  if (const auto *m = std::get_if<PlayerHit>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<PlayerHack>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<NpcHack>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<NpcAction>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<VehicleHit>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<VehicleExit>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<NpcRam>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<TrafficHit>(&message))
    return &m->timeUs;
  if (const auto *m = std::get_if<Crime>(&message))
    return &m->timeUs;
  return nullptr;
}

void StampDealt(proto::Message &message, std::uint64_t hostNowUs) {
  if (const auto *at = DealtAt(message); at && *at == 0)
    *const_cast<std::uint64_t *>(at) = hostNowUs; // (the message is ours to change)
}

bool IsOneShot(const proto::Message &message) {
  using namespace proto;
  if (const auto *journal = std::get_if<Journal>(&message))
    return !journal->snapshot; // a change notifies (toast, sound); a snapshot is state
  // A device's shot is fired once; what it aims at, and who it sees, is
  // state, said again (devices.md, "A device's fire").
  if (const auto *fire = std::get_if<DeviceFire>(&message))
    return fire->kind == DeviceFireKind::Shot;
  return std::holds_alternative<Shot>(message) || std::holds_alternative<NpcHit>(message) ||
         std::holds_alternative<NpcEffect>(message) || std::holds_alternative<PlayerHit>(message) ||
         std::holds_alternative<Noise>(message) || std::holds_alternative<NpcHack>(message) ||
         std::holds_alternative<NpcHackState>(message) ||
         std::holds_alternative<PlayerHack>(message) ||
         std::holds_alternative<VehicleHack>(message) ||
         std::holds_alternative<TrafficHack>(message) ||
         // A device's quickhack: played once on each copy (devices.md).
         std::holds_alternative<DeviceHack>(message) ||
         std::holds_alternative<PhoneAction>(message) ||
         std::holds_alternative<PhoneReply>(message) || std::holds_alternative<Subtitle>(message) ||
         std::holds_alternative<ChoiceCursor>(message) ||
         std::holds_alternative<QuestReward>(message) ||
         std::holds_alternative<VehicleUnlock>(message) ||
         // Takedowns, regroup, loot, revive, hit outcomes: each counts.
         std::holds_alternative<NpcAction>(message) ||
         std::holds_alternative<NpcActionReply>(message) ||
         std::holds_alternative<NpcCue>(message) || std::holds_alternative<Regroup>(message) ||
         std::holds_alternative<RegroupAnswer>(message) ||
         std::holds_alternative<LinkDecline>(message) ||
         std::holds_alternative<WorldItem>(message) ||
         std::holds_alternative<WorldItemTaken>(message) ||
         std::holds_alternative<LootTaken>(message) ||
         std::holds_alternative<SharedItem>(message) || std::holds_alternative<Revive>(message) ||
         // A shot at a V, and its hit: each one counts.
         std::holds_alternative<NpcShotAt>(message) || std::holds_alternative<ShotHit>(message) ||
         std::holds_alternative<GameOver>(message) || std::holds_alternative<NpcShot>(message) ||
         // A request to operate a device: asked once (its answer is state).
         std::holds_alternative<DeviceUse>(message) || std::holds_alternative<NpcStrike>(message) ||
         // A breach and its answer: the daemons run once (devices.md, "Breach Protocol").
         std::holds_alternative<Breach>(message) || std::holds_alternative<BreachResult>(message) ||
         // A quest interaction: asked once, answered once (story.md).
         std::holds_alternative<QuestInteract>(message) ||
         std::holds_alternative<NpcWound>(message) || std::holds_alternative<AreaHit>(message) ||
         // An NPC's scripted kill of a V: done once (bosses.md).
         std::holds_alternative<ScriptedKill>(message) ||
         // Who left an NPC defeated: its reward is paid once (npcs.md).
         std::holds_alternative<NpcDefeat>(message) ||
         // The host past a point of no return: told once (story-coop.md).
         std::holds_alternative<NoReturn>(message) ||
         // A hand-over's steps: each is acted on once (docs/architecture/regions.md).
         std::holds_alternative<NpcHandover>(message) ||
         std::holds_alternative<NpcHandoverState>(message) ||
         std::holds_alternative<NpcHandoverDone>(message) ||
         // ...and a shared vehicle's (traffic.md, "Who owns an area").
         std::holds_alternative<TrafficHandover>(message) ||
         std::holds_alternative<TrafficHandoverState>(message) ||
         std::holds_alternative<TrafficHandoverDone>(message) ||
         // A hit on a shared vehicle, a claim on one, a crime: each counts.
         std::holds_alternative<TrafficHit>(message) ||
         std::holds_alternative<TrafficClaim>(message) || std::holds_alternative<Crime>(message) ||
         // Presence: a cue is of the moment, a reaction is played once.
         std::holds_alternative<Cue>(message) || std::holds_alternative<NpcReaction>(message) ||
         // An NPC's voice line: said once (npcs.md, "Voices").
         std::holds_alternative<NpcVoice>(message) ||
         // A push on a prop another game runs: given once (props.md).
         std::holds_alternative<PropPush>(message) ||
         // A hit a V took: shown once on its puppet (presence.md).
         std::holds_alternative<HitTaken>(message) || std::holds_alternative<Throw>(message) ||
         std::holds_alternative<ThrowEnd>(message) ||
         // A race's join, seat, reward: each acted on once (activities.md, "Races").
         std::holds_alternative<Race>(message) || std::holds_alternative<Defended>(message) ||
         // A weak spot's share of a hit, a trace's end: acted on once (npcs.md).
         std::holds_alternative<WeakSpotHit>(message) ||
         std::holds_alternative<HackTraced>(message) || std::holds_alternative<HackDone>(message) ||
         // A refused turret's control: let go and told once (devices.md).
         std::holds_alternative<TurretBusy>(message) || std::holds_alternative<TimeSkip>(message) ||
         std::holds_alternative<TimeSkipVote>(message) ||
         std::holds_alternative<TimeSkipResult>(message) || IsTrade(message) ||
         std::holds_alternative<Mark>(message) || std::holds_alternative<Tag>(message) ||
         // Vehicle combat: a hit, an exit, a mounted shot, a seat asked
         // for, a push, a ram: each counts.
         std::holds_alternative<VehicleHit>(message) ||
         std::holds_alternative<VehicleExit>(message) ||
         std::holds_alternative<MountedFire>(message) ||
         std::holds_alternative<GunnerRequest>(message) ||
         std::holds_alternative<VehicleBump>(message) || std::holds_alternative<NpcRam>(message);
}

void FaultyLink::Set(const Faults &faults) {
  m_faults = faults;
  m_random.seed(faults.seed);
}

bool CarriesOver(const proto::Seat &seat) { return seat.owner == proto::kNoPlayer; }

bool CarriesOver(const proto::Transit &transit) { return transit.carrier == proto::kNoPlayer; }

FaultyLink::Action FaultyLink::Decide(const proto::Message &message) {
  using namespace proto;
  if (!Active() || std::holds_alternative<Hello>(message) ||
      std::holds_alternative<Welcome>(message) || std::holds_alternative<Refused>(message) ||
      std::holds_alternative<Bye>(message))
    return Action::Send;
  std::uniform_real_distribution<double> chance(0.0, 1.0);
  if (chance(m_random) < m_faults.drop) {
    ++m_dropped;
    return Action::Drop;
  }
  if (!IsOneShot(message) && chance(m_random) < m_faults.dup) {
    ++m_duplicated;
    return Action::Twice;
  }
  return Action::Send;
}
bool Admit(std::size_t depth, std::size_t cap, std::uint64_t sinceTickUs, bool held) {
  if (depth < cap)
    return true;
  if (depth >= cap * kHeldFactor)
    return false;
  return held || sinceTickUs < kTakingUs;
}
} // namespace tandem::consistency
