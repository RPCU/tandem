// What scripts/tandem/Outcomes.reds and Combat.reds call for hit outcomes:
// `TandemFight` static functions and the `TandemFightEvent` struct. Declared
// on the script side in scripts/tandem/CombatNatives.reds: keep the two in
// sync (tools/check-natives.py reads every pair). All of these run on the
// game thread, or on a job thread inside the damage pipeline: they only queue.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "combat.hpp"
#include "degradations.hpp"
#include "log.hpp"
#include "regions.hpp"
#include "runtime.hpp"

#include "tandem/combat.hpp"
#include "tandem/scaling.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <cmath>

namespace tandem::plugin {
// One thing the session said about hits (kinds in CombatNatives.reds).
// Plain fields only (the script VM aligns struct locals to 8).
struct TandemFightEvent {
  std::int32_t kind{};
  std::uint32_t npc{};
  std::uint32_t player{};
  float damage{};
  float poise{};
  float minHealth{};
  std::int32_t flags{};
  std::int32_t attackType{};
  std::int32_t zone{};
  std::int32_t part{};
  std::int32_t shape{};
  std::int32_t level{};
  Red::TweakDBID attack;
  Red::TweakDBID weapon;
  float physical{}, thermal{}, electric{}, chemical{};
  float x{}, y{}, z{};
  float dx{}, dy{}, dz{};
  std::uint32_t id{};
  std::uint32_t target{};
  std::uint32_t attacker{};
  std::uint64_t source{}; // 1: a device's entity, a vehicle's TrafficId (kStrikeBy*)
};
static_assert(alignof(TandemFightEvent) <= 8, "the script VM aligns struct locals to 8");

// What a boss's behaviour did that its proxies must do (Bosses.reds).
struct TandemBossAiEvent {
  Red::EntityID entity;
  Red::CName name;
  bool pulse{};
};
struct TandemBossKill {
  Red::EntityID npc;
  Red::EntityID target;
  float x{}, y{}, z{};
};
// An attack of an NPC of ours at a puppet that only that V's game lands
// (Shots.reds hands it over).
struct TandemHandedAttack {
  Red::EntityID npc;
  Red::EntityID target;
  Red::TweakDBID action; // the AISubActionAttackWithWeapon record
  bool landed;           // its hit found the puppet's capsule here (combat::OwnersGrab)
};

namespace {
enum Kind : std::int32_t {
  kStrike = 1,
  kWound = 2,
  kPoise = 3,
  kDifficulty = 4,
  kAreaHit = 5,
  kThrow = 6,
  kThrowEnd = 7,
  kRules = 8,
  kDefended = 9,
  kSessionLevel = 10,
  kNpcLevel = 11,
  kNpcScale = 12,
  kThrowPath = 13,
  kWeakSpot = 14,
  kTraced = 15,
  kBoss = 16,
  kScriptedKill = 17,
  kNpcRarity = 18,
  kNpcDefeat = 19,
  kHackDone = 20
};

proto::Vec3 Vec(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }

TandemFightEvent EventOf(const proto::Message &message) {
  TandemFightEvent out;
  if (const auto *s = std::get_if<proto::NpcStrike>(&message)) {
    out = {.kind = kStrike,
           .npc = s->npc,
           .player = s->player,
           .damage = s->damage,
           .poise = s->poise,
           .minHealth = s->minHealth,
           .flags = s->flags,
           .attackType = s->attackType,
           .zone = s->zone,
           .part = s->part,
           .shape = s->shape,
           .attack = Red::TweakDBID(s->attack)};
    out.x = s->position.x, out.y = s->position.y, out.z = s->position.z;
    out.dx = s->direction.x, out.dy = s->direction.y, out.dz = s->direction.z;
    out.attacker = s->attacker;
    out.source = s->source;
  } else if (const auto *w = std::get_if<proto::NpcWound>(&message)) {
    out = {.kind = kWound, .npc = w->npc, .player = w->player, .part = w->part, .shape = w->wound};
    out.x = w->position.x, out.y = w->position.y, out.z = w->position.z;
  } else if (const auto *p = std::get_if<proto::NpcPoise>(&message)) {
    out = {.kind = kPoise, .npc = p->npc, .poise = p->poise};
  } else if (const auto *d = std::get_if<proto::Difficulty>(&message)) {
    out = {.kind = kDifficulty, .level = d->level};
  } else if (const auto *a = std::get_if<proto::AreaHit>(&message)) {
    out = {.kind = kAreaHit,
           .player = a->from,
           .flags = a->flags,
           .attackType = a->attackType,
           .attack = Red::TweakDBID(a->attack),
           .weapon = Red::TweakDBID(a->weapon),
           .physical = a->physical,
           .thermal = a->thermal,
           .electric = a->electric,
           .chemical = a->chemical};
    out.x = a->position.x, out.y = a->position.y, out.z = a->position.z;
    out.dx = a->direction.x, out.dy = a->direction.y, out.dz = a->direction.z;
  } else if (const auto *t = std::get_if<proto::Throw>(&message)) {
    out = {.kind = kThrow,
           .npc = t->npc,
           .player = t->player,
           .flags = t->flags,
           .level = static_cast<std::int32_t>(t->kind),
           .attack = Red::TweakDBID(t->item)};
    out.x = t->origin.x, out.y = t->origin.y, out.z = t->origin.z;
    out.dx = t->velocity.x, out.dy = t->velocity.y, out.dz = t->velocity.z;
    out.id = t->id;
    out.target = t->at;
  } else if (const auto *e = std::get_if<proto::ThrowEnd>(&message)) {
    out = {.kind = kThrowEnd, .player = e->player, .level = static_cast<std::int32_t>(e->how)};
    out.x = e->position.x, out.y = e->position.y, out.z = e->position.z;
    out.id = e->id;
  } else if (const auto *r = std::get_if<proto::Rules>(&message)) {
    out = {.kind = kRules, .flags = r->flags, .level = r->enemyHealth};
  } else if (const auto *d = std::get_if<proto::Defended>(&message)) {
    out = {.kind = kDefended,
           .npc = d->npc,
           .player = d->player,
           .level = static_cast<std::int32_t>(d->how)};
  } else if (const auto *s = std::get_if<proto::SessionLevel>(&message)) {
    out = {.kind = kSessionLevel, .player = s->players, .level = s->level};
  } else if (const auto *n = std::get_if<proto::NpcLevel>(&message)) {
    out = {.kind = kNpcLevel, .npc = n->npc, .damage = n->level, .poise = n->health};
  } else if (const auto *r = std::get_if<proto::NpcRarity>(&message)) {
    out = {.kind = kNpcRarity,
           .npc = r->npc,
           .damage = r->hitShapeArmor,
           .poise = r->blastReduction,
           .level = r->rarity};
  } else if (const auto *c = std::get_if<proto::NpcScale>(&message)) {
    out = {.kind = kNpcScale, .npc = c->npc, .player = c->players};
  } else if (const auto *path = std::get_if<proto::ThrowPath>(&message)) {
    out = {.kind = kThrowPath, .player = path->player};
    out.x = path->position.x, out.y = path->position.y, out.z = path->position.z;
    out.dx = path->velocity.x, out.dy = path->velocity.y, out.dz = path->velocity.z;
    out.id = path->id;
  } else if (const auto *weak = std::get_if<proto::WeakSpotHit>(&message)) {
    out = {.kind = kWeakSpot,
           .npc = weak->npc,
           .player = weak->player,
           .damage = weak->drain,
           .level = weak->index,
           .attack = Red::TweakDBID(weak->record)};
  } else if (const auto *traced = std::get_if<proto::HackTraced>(&message)) {
    out = {.kind = kTraced, .npc = traced->npc, .player = traced->player};
  } else if (const auto *done = std::get_if<proto::HackDone>(&message)) {
    out = {.kind = kHackDone, .npc = done->npc, .player = done->player};
  } else if (const auto *defeat = std::get_if<proto::NpcDefeat>(&message)) {
    out = {.kind = kNpcDefeat, .npc = defeat->npc, .player = defeat->by};
  } else if (const auto *kill = std::get_if<proto::ScriptedKill>(&message)) {
    out = {.kind = kScriptedKill, .npc = kill->npc, .player = kill->player};
    out.x = kill->position.x, out.y = kill->position.y, out.z = kill->position.z;
  } else if (const auto *boss = std::get_if<proto::BossState>(&message)) {
    out = {.kind = kBoss,
           .npc = boss->npc,
           .damage = boss->health,
           .level = static_cast<std::int32_t>(boss->effects.size())};
  }
  return out;
}
} // namespace

struct TandemFight : Red::IScriptable {
  // Our hit on another game's NPC (its proxy), with its whole outcome: our
  // V's, or (proto::kStrikeByNpc in flags) our NPC `attacker`'s.
  static void SendStrike(std::uint32_t npc, float damage, float poise, float minHealth,
                         std::int32_t flags, std::int32_t attackType, std::int32_t zone,
                         std::int32_t part, std::int32_t shape, Red::TweakDBID attack,
                         Red::Vector4 position, Red::Vector4 direction, std::uint32_t attacker,
                         std::uint64_t source) {
    const bool byNpc = (flags & proto::kStrikeByNpc) != 0;
    const bool bySource = (flags & (proto::kStrikeByDevice | proto::kStrikeByVehicle)) != 0;
    Combat::Get().Send(proto::NpcStrike{
        .npc = npc,
        .damage = damage,
        .poise = std::max(poise, 0.f),
        .minHealth = std::clamp(minHealth, 0.f, 100.f),
        .flags = static_cast<std::uint16_t>(flags),
        .attackType = static_cast<std::uint8_t>(attackType),
        .zone = zone < 0 || zone > 254 ? proto::kNoZone : static_cast<std::uint8_t>(zone),
        .part = static_cast<std::int8_t>(std::clamp(part, -1, 5)),
        .shape = static_cast<std::int8_t>(std::clamp(shape, -1, 3)),
        .attack = attack.value,
        .position = Vec(position),
        .direction = Vec(direction),
        .attacker = byNpc ? attacker : 0,
        .source = bySource ? source : 0});
  }
  // Host: one of our NPCs lost a limb (gameDismBodyPart) or got a wound.
  static void SendWound(std::uint32_t npc, std::uint32_t player, std::int32_t part,
                        std::int32_t wound, Red::Vector4 position) {
    if (part < 0 || part > 5 || wound < 0 || wound > 2)
      return;
    Combat::Get().Send(proto::NpcWound{.npc = npc,
                                       .player = player,
                                       .part = static_cast<std::uint8_t>(part),
                                       .wound = static_cast<std::uint8_t>(wound),
                                       .position = Vec(position)});
  }
  // Host: one of our NPCs' poise (fraction 0..1) changed.
  static void SendPoise(std::uint32_t npc, float poise) {
    Combat::Get().Send(proto::NpcPoise{.npc = npc, .poise = std::clamp(poise, 0.f, 1.f)});
  }
  // Host: the session's difficulty (gameDifficulty).
  static void SendDifficulty(std::int32_t level) {
    if (level >= 0 && level <= 3)
      Combat::Get().Send(proto::Difficulty{.level = static_cast<std::uint8_t>(level)});
  }
  // Our V's hit on `player`'s puppet: the attacker's side, for their game
  // to apply on their V. `at`: its attack's time (the game's own mark of a
  // shot, combat::PartnerShots).
  static void SendAreaHit(std::uint32_t player, float physical, float thermal, float electric,
                          float chemical, std::int32_t attackType, std::int32_t flags,
                          Red::Vector4 position, Red::Vector4 direction, Red::TweakDBID attack,
                          Red::TweakDBID weapon, float at) {
    Combat::Get().SendPartnerHit(proto::AreaHit{.player = player,
                                                .physical = physical,
                                                .thermal = thermal,
                                                .electric = electric,
                                                .chemical = chemical,
                                                .attackType = static_cast<std::uint8_t>(attackType),
                                                .flags = static_cast<std::uint8_t>(flags),
                                                .position = Vec(position),
                                                .direction = Vec(direction),
                                                .attack = attack.value,
                                                .weapon = weapon.value},
                                 at);
  }
  // Our V hit by `player` (AreaHit, `flags`): the number of its shot; and
  // what of such a hit's damage lands. Any thread.
  static std::uint32_t PartnerShot(std::uint32_t player, std::int32_t flags) {
    return Combat::Get().PartnerShot(player, (flags & proto::kHitSameShot) != 0);
  }
  static float PartnerLands(std::uint32_t shot, float damage, float cap, bool whole) {
    return Combat::Get().PartnerLands(shot, damage, cap, whole);
  }
  // An effect's kind as the script has it (combat::PartnerShots::Leaves).
  static combat::PartnerShots::Leaves LeavesOf(std::int32_t kind) {
    using enum combat::PartnerShots::Leaves;
    return kind >= 1 && kind <= 4 ? static_cast<combat::PartnerShots::Leaves>(kind) : None;
  }
  static void PartnerLeft(std::uint32_t shot, std::uint32_t player, std::int32_t kind, float lands,
                          float now) {
    Combat::Get().PartnerLeft(shot, player, LeavesOf(kind), lands, now);
  }
  static float PartnerTicks(std::uint32_t player, std::int32_t kind, float damage, float cap,
                            float now) {
    return Combat::Get().PartnerTicks(player, LeavesOf(kind), damage, cap, now);
  }
  static void PartnerForget() { Combat::Get().PartnerForget(); }
  // Our V threw, launched or fired (smart) an object the others must see
  // (proto::Throw; kind: 0 grenade, 1 knife, 2 launcher round, 3 smart round).
  static void SendThrow(std::uint32_t id, std::int32_t kind, std::int32_t flags,
                        Red::TweakDBID item, Red::Vector4 origin, Red::Vector4 velocity,
                        std::uint32_t npc, std::uint32_t at) {
    if (kind < 0 || kind > static_cast<std::int32_t>(proto::ThrowKind::Smart))
      return;
    Combat::Get().Send(proto::Throw{.id = id,
                                    .kind = static_cast<proto::ThrowKind>(kind),
                                    .flags = static_cast<std::uint8_t>(flags),
                                    .item = item.value,
                                    .origin = Vec(origin),
                                    .velocity = Vec(velocity),
                                    .npc = npc,
                                    .at = at});
  }
  // Its end (how: 0 exploded, 1 stuck, 2 gone).
  static void SendThrowEnd(std::uint32_t id, std::int32_t how, Red::Vector4 position) {
    if (how < 0 || how > static_cast<std::int32_t>(proto::ThrowEndKind::Gone))
      return;
    Combat::Get().Send(proto::ThrowEnd{
        .id = id, .how = static_cast<proto::ThrowEndKind>(how), .position = Vec(position)});
  }
  // Where a thrown object of ours is now and how it moves (proto::ThrowPath),
  // a few times a second while it flies.
  static void SendThrowPath(std::uint32_t id, Red::Vector4 position, Red::Vector4 velocity) {
    Combat::Get().Send(
        proto::ThrowPath{.id = id, .position = Vec(position), .velocity = Vec(velocity)});
  }
  // A copy at `copy` against the real one's word: 0 leave it, 1 lay it
  // there, 2 put it there flying on (combat::FollowPath).
  static std::int32_t PathFix(Red::Vector4 copy, Red::Vector4 position, Red::Vector4 velocity) {
    return static_cast<std::int32_t>(combat::FollowPath(
        Vec(copy), proto::ThrowPath{.position = Vec(position), .velocity = Vec(velocity)}));
  }
  // Whether a thrown blade asked to go goes (combat::BladeGoes): a copy of
  // another V's only at its owner's word. Any thread (a projectile's hooks).
  static bool BladeGoes(bool copy, bool ownersWord) { return combat::BladeGoes(copy, ownersWord); }
  // Host: the rules tandem.ini asks for (RulesOf), sent; and as a line, for
  // the scripts to compare with what they sent, and the log.
  static void SendRules() { Combat::Get().Send(RulesOf(Runtime::Get().config)); }
  static Red::CString ConfiguredRules() {
    return Red::CString(scaling::RulesText(RulesOf(Runtime::Get().config)).c_str());
  }
  // The session's rules as this game knows them, the same line.
  static Red::CString RulesText() {
    return Red::CString(scaling::RulesText(Combat::Get().Rules()).c_str());
  }
  // The session's rules as this game knows them: the Vs hurt each other.
  static bool FriendlyFire() { return combat::FriendlyFire(Combat::Get().Rules()); }
  // The session's level gap as this game knows them (0: the plain mean).
  static std::int32_t LevelGap() { return Combat::Get().Rules().levelGap; }
  // Guest: a host NPC's attack on our V was blocked (1) or parried (2) here.
  static void SendDefended(std::uint32_t npc, std::int32_t how) {
    if (how != static_cast<std::int32_t>(proto::DefendKind::Blocked) &&
        how != static_cast<std::int32_t>(proto::DefendKind::Parried))
      return;
    Combat::Get().Send(proto::Defended{.npc = npc, .how = static_cast<proto::DefendKind>(how)});
  }
  // Our fire took `drain` percent of the health of weak spot `index`
  // (record `record`) of the proxy of NPC `npc`: for its owner.
  static void SendWeakSpot(std::uint32_t npc, Red::TweakDBID record, std::int32_t index,
                           float drain) {
    if (npc == 0 || index < 0 || index > 255 || !(drain > 0.f))
      return;
    Combat::Get().Send(proto::WeakSpotHit{.npc = npc,
                                          .record = record.value,
                                          .index = static_cast<std::uint8_t>(index),
                                          .drain = std::min(drain, 100.f)});
  }
  // NPC `npc`'s trace on our V ran to its end: its owner sets its squad on us.
  static void SendTraced(std::uint32_t npc) {
    if (npc != 0)
      Combat::Get().Send(proto::HackTraced{.npc = npc});
  }
  // NPC `npc`'s hack on our V ran to its end: its owner ends its AI's hack.
  static void SendHackDone(std::uint32_t npc) {
    if (npc != 0)
      Combat::Get().Send(proto::HackDone{.npc = npc});
  }
  // Owner: one of our bosses' scripted state (bosses.md): its health
  // (fraction), the status effects its scripts read (any order: sorted
  // here, repeats and 0 dropped, at most kMaxBossEffects), each weak spot's
  // health in percent (-1: unread).
  static void SendBossState(std::uint32_t npc, float health, Red::DynArray<Red::TweakDBID> effects,
                            Red::DynArray<std::int32_t> spots) {
    if (npc == 0 || !std::isfinite(health))
      return;
    proto::BossState boss{.npc = npc, .health = std::clamp(health, 0.f, 1.f)};
    for (const auto &effect : effects)
      if (effect.value != 0)
        boss.effects.push_back(effect.value);
    std::ranges::sort(boss.effects);
    const auto [first, last] = std::ranges::unique(boss.effects);
    boss.effects.erase(first, last);
    if (boss.effects.size() > proto::kMaxBossEffects)
      boss.effects.resize(proto::kMaxBossEffects);
    for (const auto spot : spots) {
      if (boss.spots.size() >= proto::kMaxBossSpots)
        break;
      boss.spots.push_back(spot < 0 ? proto::kSpotUnknown
                                    : static_cast<std::uint8_t>(std::min(spot, 100)));
    }
    Combat::Get().Send(boss);
  }
  // Another game's boss (event kind 16 said it changed): the effects and
  // the weak spots' health (-1 unread) its owner said last; none: empty.
  static Red::DynArray<Red::TweakDBID> BossEffects(std::uint32_t npc) {
    Red::DynArray<Red::TweakDBID> out;
    for (const auto effect : Combat::Get().BossOf(npc).effects)
      out.PushBack(Red::TweakDBID(effect));
    return out;
  }
  static Red::DynArray<std::int32_t> BossSpots(std::uint32_t npc) {
    Red::DynArray<std::int32_t> out;
    for (const auto spot : Combat::Get().BossOf(npc).spots)
      out.PushBack(spot == proto::kSpotUnknown ? -1 : static_cast<std::int32_t>(spot));
    return out;
  }
  // Owner: one of our NPCs' attitude to each V (npcs::AttitudeMask), when it
  // changes (npcs.md, "Attitudes").
  static void SendNpcAttitude(std::uint32_t npc, std::int32_t towards) {
    if (npc != 0 && towards >= 0 && towards <= 0xFFFF)
      Combat::Get().Send(
          proto::NpcAttitude{.npc = npc, .towards = static_cast<std::uint16_t>(towards)});
  }
  // Another game's NPC: its attitude to each V as its owner said last
  // (npcs::AttitudeMask's form; never said: every V unknown).
  static std::int32_t NpcAttitudes(std::uint32_t npc) { return Combat::Get().AttitudesOf(npc); }
  // Its NPC is gone (Bosses.reds forgets it too).
  static void ForgetBoss(std::uint32_t npc) { Combat::Get().ForgetBoss(npc); }
  // Any thread (a boss component's OnAIEvent, a behaviour task): queued
  // for Bosses.reds' tick, nothing else (bosses.md).
  // `component`: the class of the component that heard it (one event
  // reaches each of the boss's components).
  static void QueueBossAiEvent(Red::EntityID entity, Red::CName component, Red::CName name) {
    Combat::Get().QueueBossAiEvent(
        {.entity = entity.hash, .component = component.hash, .name = name.hash});
  }
  static void QueueBossKill(Red::EntityID npc, Red::EntityID target, Red::Vector4 position) {
    Combat::Get().QueueBossKill(
        {.npc = npc.hash, .target = target.hash, .position = Vec(position)});
  }
  // The game thread: what was queued since the last ask.
  static Red::DynArray<TandemBossAiEvent> TakeBossAiEvents() {
    Red::DynArray<TandemBossAiEvent> out;
    for (const auto &event : Combat::Get().TakeBossAiEvents())
      out.PushBack({.entity = Red::EntityID(event.entity),
                    .name = Red::CName(event.name),
                    .pulse = event.pulse});
    return out;
  }
  static Red::DynArray<TandemBossKill> TakeBossKills() {
    Red::DynArray<TandemBossKill> out;
    for (const auto &kill : Combat::Get().TakeBossKills())
      out.PushBack({.npc = Red::EntityID(kill.npc),
                    .target = Red::EntityID(kill.target),
                    .x = kill.position.x,
                    .y = kill.position.y,
                    .z = kill.position.z});
    return out;
  }
  // Any thread (the AI's attack sub action): queued for Shots.reds' tick.
  static void QueueHandedAttack(Red::EntityID npc, Red::EntityID target, Red::TweakDBID action) {
    Combat::Get().QueueHandedAttack(
        {.npc = npc.hash, .target = target.hash, .action = action.value});
  }
  // Any thread (the damage pipeline's job): such an attack's hit found the
  // puppet's capsule here (combat::OwnersGrab), queued for the same tick.
  static void QueueGrabLanded(Red::EntityID npc, Red::EntityID target) {
    Combat::Get().QueueHandedAttack({.npc = npc.hash, .target = target.hash, .landed = true});
  }
  static Red::DynArray<TandemHandedAttack> TakeHandedAttacks() {
    Red::DynArray<TandemHandedAttack> out;
    for (const auto &attack : Combat::Get().TakeHandedAttacks())
      out.PushBack({.npc = Red::EntityID(attack.npc),
                    .target = Red::EntityID(attack.target),
                    .action = Red::TweakDBID(attack.action),
                    .landed = attack.landed});
    return out;
  }
  // Owner: our NPC's scripted kill of `player`'s V (proto::ScriptedKill).
  static void SendScriptedKill(std::uint32_t player, std::uint32_t npc, Red::Vector4 position) {
    Combat::Get().Send(proto::ScriptedKill{
        .player = static_cast<proto::PlayerId>(player), .npc = npc, .position = Vec(position)});
  }
  // Owner: `by`'s hit left our NPC defeated, alive (proto::NpcDefeat).
  static void SendNpcDefeat(std::uint32_t npc, std::uint32_t by) {
    Combat::Get().Send(proto::NpcDefeat{.npc = npc, .by = static_cast<proto::PlayerId>(by)});
  }
  // Guest: how long (seconds) a melee hit of the host's NPC `npc` waits
  // before our game runs it, so it lands when its proxy is drawn landing it.
  static float MeleeHold(std::uint32_t npc) {
    const auto stats = Runtime::Get().StatsOf(kNpcPuppetBase + npc);
    if (!stats)
      return 0.f;
    return static_cast<float>(combat::MeleeHoldUs(stats->delayUs, stats->transitUs)) / 1e6f;
  }
  // Throws dropped since the start for arriving too late (a stall).
  static std::int32_t StaleThrows() {
    return static_cast<std::int32_t>(Combat::Get().StaleThrows());
  }
  // What the session said about hits since the last call (vendors and
  // lending are kept for their own natives instead).
  static Red::DynArray<TandemFightEvent> TakeEvents() {
    Red::DynArray<TandemFightEvent> out;
    for (const auto &message : Combat::Get().TakeInbound()) {
      // Who may drive whose cars: kept here for the vehicle scripts.
      if (const auto *lend = std::get_if<proto::CarLend>(&message)) {
        Combat::Get().NoteLend(*lend);
        continue;
      }
      // Each player's car's paint: kept here for Paint.reds (TandemProgress).
      if (const auto *paint = std::get_if<proto::CarPaint>(&message)) {
        Combat::Get().NotePaint(*paint);
        continue;
      }
      // Each player's summoned car: kept here for Summons.reds (TandemNative).
      if (const auto *car = std::get_if<proto::OwnCar>(&message)) {
        Combat::Get().NoteOwnCar(*car);
        continue;
      }
      // What each other game runs without: kept for Degraded.reds
      // (TandemDegraded), which tells the player.
      if (const auto *degraded = std::get_if<proto::Degraded>(&message)) {
        Degradations::Get().NoteRemote(*degraded);
        continue;
      }
      // The session's vendors: kept here for Vendors.reds (TandemProgress).
      if (const auto *vendor = std::get_if<proto::NpcVendor>(&message)) {
        Combat::Get().NoteVendor(*vendor);
        continue;
      }
      // Placed NPCs and the session's dead: kept for Npcs.reds and
      // Ledger.reds (TandemRegions).
      if (const auto *placed = std::get_if<proto::NpcPlaced>(&message)) {
        Regions::Get().NotePlaced(*placed);
        continue;
      }
      if (const auto *death = std::get_if<proto::NpcDeath>(&message)) {
        Regions::Get().NoteDeath(*death);
        continue;
      }
      // The host's save load (ours or theirs): the ledger's deaths and the
      // dead vendors before it are forgotten (its new world runs them).
      if (const auto *rewound = std::get_if<proto::WorldRewound>(&message)) {
        Regions::Get().Rewind(rewound->deaths);
        Combat::Get().ForgetDeadVendors();
        log::Info("ledger: the host's save load {}: the deaths up to {} and the dead vendors "
                  "before it are forgotten",
                  rewound->loads, rewound->deaths);
        continue;
      }
      // A boss's state: its effects and weak spots kept here (BossEffects,
      // BossSpots), its event says it changed.
      if (const auto *boss = std::get_if<proto::BossState>(&message))
        Combat::Get().NoteBoss(*boss);
      // An NPC's attitudes: kept here for Attitudes.reds (NpcAttitudes),
      // which polls its proxies.
      if (const auto *attitude = std::get_if<proto::NpcAttitude>(&message)) {
        Combat::Get().NoteAttitude(*attitude);
        continue;
      }
      if (auto event = EventOf(message); event.kind != 0)
        out.EmplaceBack(event);
    }
    return out;
  }
  // Host: the health points a guest's strike takes (core/combat.hpp).
  static float StrikeLoss(float health, float maxHealth, float damage, std::int32_t flags,
                          float minHealth, bool immortal) {
    return combat::StrikeLoss(
        {.damage = damage, .minHealth = minHealth, .flags = static_cast<std::uint16_t>(flags)},
        health, maxHealth, immortal);
  }

  // Host: whether that strike kills the NPC outright (core/combat.hpp).
  static bool StrikeKills(std::int32_t flags, float loss, float health, bool immortal,
                          bool defeatFirst) {
    return combat::StrikeKills({.flags = static_cast<std::uint16_t>(flags)}, loss, health, immortal,
                               defeatFirst);
  }

  RTTI_IMPL_TYPEINFO(TandemFight);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemFightEvent, "TandemFightEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(damage);
  RTTI_PROPERTY(poise);
  RTTI_PROPERTY(minHealth);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(attackType);
  RTTI_PROPERTY(zone);
  RTTI_PROPERTY(part);
  RTTI_PROPERTY(shape);
  RTTI_PROPERTY(level);
  RTTI_PROPERTY(attack);
  RTTI_PROPERTY(weapon);
  RTTI_PROPERTY(physical);
  RTTI_PROPERTY(thermal);
  RTTI_PROPERTY(electric);
  RTTI_PROPERTY(chemical);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(attacker);
  RTTI_PROPERTY(source);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBossAiEvent, "TandemBossAiEvent", {
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(pulse);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBossKill, "TandemBossKill", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemHandedAttack, "TandemHandedAttack", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(action);
  RTTI_PROPERTY(landed);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemFight, "TandemFight", {
  RTTI_METHOD(SendStrike);
  RTTI_METHOD(SendWound);
  RTTI_METHOD(SendPoise);
  RTTI_METHOD(SendDifficulty);
  RTTI_METHOD(SendAreaHit);
  RTTI_METHOD(PartnerShot);
  RTTI_METHOD(PartnerLands);
  RTTI_METHOD(PartnerLeft);
  RTTI_METHOD(PartnerTicks);
  RTTI_METHOD(PartnerForget);
  RTTI_METHOD(SendThrow);
  RTTI_METHOD(SendThrowEnd);
  RTTI_METHOD(SendThrowPath);
  RTTI_METHOD(PathFix);
  RTTI_METHOD(BladeGoes);
  RTTI_METHOD(SendRules);
  RTTI_METHOD(ConfiguredRules);
  RTTI_METHOD(RulesText);
  RTTI_METHOD(FriendlyFire);
  RTTI_METHOD(LevelGap);
  RTTI_METHOD(SendDefended);
  RTTI_METHOD(SendWeakSpot);
  RTTI_METHOD(SendTraced);
  RTTI_METHOD(SendHackDone);
  RTTI_METHOD(SendBossState);
  RTTI_METHOD(BossEffects);
  RTTI_METHOD(BossSpots);
  RTTI_METHOD(SendNpcAttitude);
  RTTI_METHOD(NpcAttitudes);
  RTTI_METHOD(ForgetBoss);
  RTTI_METHOD(QueueBossAiEvent);
  RTTI_METHOD(QueueBossKill);
  RTTI_METHOD(TakeBossAiEvents);
  RTTI_METHOD(TakeBossKills);
  RTTI_METHOD(QueueHandedAttack);
  RTTI_METHOD(QueueGrabLanded);
  RTTI_METHOD(TakeHandedAttacks);
  RTTI_METHOD(SendScriptedKill);
  RTTI_METHOD(SendNpcDefeat);
  RTTI_METHOD(MeleeHold);
  RTTI_METHOD(StaleThrows);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(StrikeLoss);
  RTTI_METHOD(StrikeKills);
});
