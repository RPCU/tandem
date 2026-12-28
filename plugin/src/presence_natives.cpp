// What scripts/tandem/Presence.reds, PartyHud.reds and Reactions use:
// `TandemPresence` static functions and its structs. Declared on the script
// side in scripts/tandem/PresenceNatives.reds: keep the two in sync
// (tools/check-natives.py reads both). All of these run on the game thread,
// but QueueNpcVoice, QueueNpcTriggerVoice, IsNpcProxy and IsPuppet (any
// thread: they only queue and read).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "combat.hpp"
#include "engine/ragdoll.hpp"
#include "log.hpp"
#include "presence.hpp"
#include "runtime.hpp"

#include "tandem/presence.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <cmath>
#include <format>
#include <map>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace tandem::plugin {
// Something a remote V was heard doing (presence::Event). Plain fields: the
// script VM aligns struct locals to 8.
struct TandemHeard {
  std::int32_t kind{}; // presence::Kind
  std::int32_t arg{};
};
static_assert(alignof(TandemHeard) <= 8, "the script VM aligns struct locals to 8");

// A cue of another player's V (proto::Cue).
struct TandemCue {
  std::uint32_t player{};
  std::int32_t kind{}; // proto::CueKind
  std::int32_t arg{};
  float x{}, y{}, z{};
};
static_assert(alignof(TandemCue) <= 8, "the script VM aligns struct locals to 8");

// A hit another player's V took (proto::HitTaken). Plain fields.
struct TandemHitTaken {
  std::uint32_t player{};
  std::int32_t by{}; // proto::HitBy
  std::uint32_t attacker{};
  Red::TweakDBID attack;
  std::int32_t attackType{}; // gamedataAttackType
  std::int32_t flags{};      // proto::kHitTaken*
  std::int32_t zone{};       // EHitReactionZone, -1: none
  std::int32_t shape{};      // EHitShapeType, -1: none
  float share{};             // the health it took, 0..1 of the V's whole
  float x{}, y{}, z{};       // where it landed, from the V's position
  float dx{}, dy{}, dz{};    // the way it went
};
static_assert(alignof(TandemHitTaken) <= 8, "the script VM aligns struct locals to 8");

// A host NPC's hit reaction (proto::NpcReaction).
struct TandemNpcReaction {
  std::uint32_t npc{};
  std::uint32_t by{};
  std::int32_t type{};
  std::int32_t direction{};
  std::int32_t intensity{};
  std::int32_t bodyPart{};
  std::int32_t variation{};
  std::int32_t source{};
  std::int32_t stance{};
  std::int32_t moveSpeed{};
  std::int32_t moveDirection{};
  bool turns{};
  float angle{};
  float x{}, y{}, z{};
};
static_assert(alignof(TandemNpcReaction) <= 8, "the script VM aligns struct locals to 8");

// A voice line the game started on one of our entities (NpcVoices.reds),
// queued by its handlers of the voice's events. A trigger: `context` is the
// trigger's base name, with its variation and their number.
struct TandemLocalVoice {
  Red::EntityID entity;
  Red::CName context;
  float delay{}; // seconds
  bool inVehicle{};
  bool trigger{};
  std::uint32_t variation{};
  std::uint32_t variations{};
  std::int32_t voContext{};  // locVoiceoverContext
  bool spoken{};             // a dialog line: `line`, `voContext`, `expression`
  std::uint64_t line{};      // its string id
  std::int32_t expression{}; // locVoiceoverExpression
};
static_assert(alignof(TandemLocalVoice) <= 8, "the script VM aligns struct locals to 8");

// A voice line of an NPC we show (proto::NpcVoice); a trigger as above.
struct TandemNpcVoice {
  std::uint32_t npc{};
  Red::CName context;
  float delay{}; // seconds
  bool inVehicle{};
  bool trigger{};
  std::uint32_t variation{};
  std::uint32_t variations{};
  std::int32_t voContext{};  // locVoiceoverContext
  bool spoken{};             // a dialog line: `line`, `voContext`, `expression`
  std::uint64_t line{};      // its string id
  std::int32_t expression{}; // locVoiceoverExpression
};
static_assert(alignof(TandemNpcVoice) <= 8, "the script VM aligns struct locals to 8");

// A body at rest another game told (proto::CorpsePose): where it lies.
struct TandemCorpse {
  std::uint32_t npc{};
  float x{}, y{}, z{};
  float yaw{}; // radians
};
static_assert(alignof(TandemCorpse) <= 8, "the script VM aligns struct locals to 8");

// Where a partner is from our camera (presence::Bearing).
struct TandemBearing {
  float distance{};
  float angle{};
  float pitch{};
  bool inView{};
  std::int32_t side{};
};
static_assert(alignof(TandemBearing) <= 8, "the script VM aligns struct locals to 8");

// Where a point of the world is on the screen (presence::ScreenPoint).
struct TandemScreenPoint {
  float x{}, y{};
  bool visible{};
};
static_assert(alignof(TandemScreenPoint) <= 8, "the script VM aligns struct locals to 8");

namespace {
proto::Vec3 Vec(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }

template <class T> T Clamped(std::int32_t value, std::int32_t low, std::int32_t high) {
  return static_cast<T>(std::clamp(value, low, high));
}

// The last death, ragdoll or ragdoll's end each of our NPCs sent
// (SendNpcReaction, which may run on a job thread: the hit reaction's
// component or AI task), asked of a body its owner could not read
// (Corpses.reds Unreadable, presence::UnreadLiesAsCopies); forgotten with
// its corpse (ForgetCorpse). Bounded: past kMaxDying all are forgotten at
// once (a body still watched then reads as never told: the fallback).
constexpr std::size_t kMaxDying = 1024;
std::mutex g_dyingLock;
std::map<std::uint32_t, std::uint8_t> g_dying;
void NoteDying(std::uint32_t npc, std::uint8_t type) {
  if (type != proto::kReactionDeath && type != proto::kReactionRagdoll &&
      type != proto::kReactionRagdollEnd)
    return;
  std::scoped_lock lock(g_dyingLock);
  if (g_dying.size() >= kMaxDying && !g_dying.contains(npc))
    g_dying.clear();
  g_dying[npc] = type;
}
std::int32_t LastDying(std::uint32_t npc) {
  std::scoped_lock lock(g_dyingLock);
  const auto found = g_dying.find(npc);
  return found == g_dying.end() ? -1 : found->second;
}
void ForgetDying(std::uint32_t npc) {
  std::scoped_lock lock(g_dyingLock);
  g_dying.erase(npc);
}
} // namespace

struct TandemPresence : Red::IScriptable {
  // Our V's health (0..1 of its pool) and proto::kPresence* flags, every
  // frame: sent when it is worth it (presence::Gate). True when it was.
  static bool Send(float health, std::int32_t flags) {
    return PresenceState::Get().SubmitLocal(presence::HealthCode(health),
                                            Clamped<std::uint8_t>(flags, 0, 255), net::NowUs());
  }

  // An enemy is noticing our V (presence::Noticed), by its stealth meter.
  static bool Noticed(bool was, float meter) { return presence::Noticed(was, meter); }

  // Record players of V's homes (presence::PlaysRecord, RecordNear,
  // RecordStep: 1 we started a partner's music, 2 hushed until it ends).
  static bool PlaysRecord(std::int32_t fact, const Red::Vector4 &at) {
    return presence::PlaysRecord(fact, Vec(at));
  }
  static bool RecordNear(bool was, bool plays, float metres) {
    return presence::RecordNear(was, plays, metres);
  }
  static std::int32_t RecordStep(std::int32_t was, bool ours, bool beside) {
    const auto now = presence::RecordStep({.theirs = was == 1, .hushed = was == 2}, ours, beside);
    return now.theirs ? 1 : now.hushed ? 2 : 0;
  }

  // Another player's health as last heard, 0..1 (-1: never heard).
  static float Health(std::uint32_t player) {
    const auto presence = PresenceState::Get().Remote(player);
    return presence ? presence::HealthFraction(presence->health) : -1.f;
  }
  static std::int32_t Flags(std::uint32_t player) {
    const auto presence = PresenceState::Get().Remote(player);
    return presence ? presence->flags : 0;
  }

  // A cue of our V for the others' puppets of it (proto::CueKind, kTrace*).
  static void SendCue(std::int32_t kind, std::int32_t arg, Red::Vector4 at) {
    PresenceState::Get().SubmitCue(
        {.kind = static_cast<proto::CueKind>(Clamped<std::uint8_t>(kind, 0, 255)),
         .arg = Clamped<std::uint8_t>(arg, 0, 255),
         .at = Vec(at)});
  }
  static Red::DynArray<TandemCue> TakeCues() {
    Red::DynArray<TandemCue> out;
    for (const auto &cue : PresenceState::Get().TakeCues(net::NowUs()))
      out.EmplaceBack(TandemCue{cue.player, static_cast<std::int32_t>(cue.kind), cue.arg, cue.at.x,
                                cue.at.y, cue.at.z});
    return out;
  }

  // A hit our V took, as our game ran it, for the others' puppets of it
  // (proto::HitTaken): `by` proto::HitBy and who, the attack's record and
  // type, proto::kHitTaken* flags, the hit shape's zone and kind (-1:
  // none), the share of our V's health it took (0..1), where it landed
  // from our V's position, the way it went.
  static void SendHitTaken(std::int32_t by, std::uint32_t attacker, Red::TweakDBID attack,
                           std::int32_t attackType, std::int32_t flags, std::int32_t zone,
                           std::int32_t shape, float share, Red::Vector4 offset,
                           Red::Vector4 direction) {
    const auto kind = static_cast<proto::HitBy>(Clamped<std::uint8_t>(by, 0, 2));
    PresenceState::Get().SubmitHitTaken(
        {.by = kind,
         .attacker = kind == proto::HitBy::World ? 0u : attacker,
         .attack = attack.value,
         .attackType = Clamped<std::uint8_t>(attackType, 0, 255),
         .flags = static_cast<std::uint8_t>(flags & proto::kHitTakenFlags),
         .zone = zone < 0 || zone > 254 ? proto::kNoZone : static_cast<std::uint8_t>(zone),
         .shape = Clamped<std::int8_t>(shape, -1, 127),
         .share = static_cast<std::uint8_t>(std::clamp(share, 0.f, 1.f) * 255.f + 0.5f),
         .offset = Vec(offset),
         .direction = Vec(direction)});
  }
  static Red::DynArray<TandemHitTaken> TakeHitsTaken() {
    Red::DynArray<TandemHitTaken> out;
    for (const auto &hit : PresenceState::Get().TakeHitsTaken(net::NowUs()))
      out.EmplaceBack(TandemHitTaken{
          hit.player, static_cast<std::int32_t>(hit.by), hit.attacker, Red::TweakDBID(hit.attack),
          hit.attackType, hit.flags, hit.zone == proto::kNoZone ? -1 : hit.zone, hit.shape,
          static_cast<float>(hit.share) / 255.f, hit.offset.x, hit.offset.y, hit.offset.z,
          hit.direction.x, hit.direction.y, hit.direction.z});
    return out;
  }

  // ---- status effects seen on a puppet (StatusVisuals) ----

  // Our V's status effects that show on it (StatusVisuals.reds decides
  // which), a few times a second: sent when the set changed. True then.
  static bool SendStatusVisuals(Red::DynArray<Red::TweakDBID> records) {
    std::vector<std::uint64_t> set;
    for (const auto &record : records)
      set.push_back(record.value);
    return PresenceState::Get().SubmitStatusVisuals(std::move(set));
  }
  // Another player's set as last heard (sorted; empty: none).
  static Red::DynArray<Red::TweakDBID> StatusVisualsOf(std::uint32_t player) {
    Red::DynArray<Red::TweakDBID> out;
    for (const auto record : PresenceState::Get().StatusVisualsOf(player))
      out.EmplaceBack(Red::TweakDBID{record});
    return out;
  }
  // Moves on every change of anyone's set (and when one is forgotten).
  static std::uint32_t StatusChanges() { return PresenceState::Get().StatusChanges(); }

  // What a remote V did since the last frame, heard from what its game
  // already sends (presence::Observer): its puppet's body is at `position`
  // now, `dt` seconds after the last call.
  static Red::DynArray<TandemHeard> Observe(std::uint32_t player, Red::Vector4 position, float dt) {
    auto &runtime = Runtime::Get();
    auto &observer = PresenceState::Get().ObserverOf(player);
    const auto view = runtime.ViewOf(player);
    // gamePSMLocomotionStates: Crouch 1, CrouchSprint 11, CrouchDodge 12.
    const bool crouched = view.stance == 1 || view.stance == 11 || view.stance == 12;
    observer.Move(Vec(position), view.flags, crouched, dt);
    if (const auto presence = PresenceState::Get().Remote(player))
      observer.Health(presence->health);
    std::uint32_t changes = 0;
    if (const auto held = runtime.RemoteHeld(player, changes))
      observer.Held(held->right);
    for (const auto &vitals : runtime.OthersLives(changes))
      if (vitals.player == player)
        observer.Life(vitals.life);
    const auto times = runtime.RemoteTimes(changes);
    const auto time = times.find(player);
    observer.Abilities(time == times.end() ? 0 : time->second.abilities);
    Red::DynArray<TandemHeard> out;
    for (const auto &event : observer.Take())
      out.EmplaceBack(TandemHeard{static_cast<std::int32_t>(event.kind), event.arg});
    return out;
  }
  // Whether a heard event comes of the body's motion (presence::FromMotion):
  // played only on a frame with time since the last; a message's on any.
  static bool FromMotion(std::int32_t kind) {
    return presence::FromMotion(static_cast<presence::Kind>(kind));
  }
  // Its puppet is gone: a later one of that player starts afresh.
  static void Forget(std::uint32_t player) { PresenceState::Get().ObserverOf(player) = {}; }

  // A puppet was hit: its upper body flinches the way the hit went, laid
  // over its streamed pose (it never moves the body). `strength` 0..1.
  static void Flinch(std::uint32_t player, float strength, Red::Vector4 direction,
                     Red::Vector4 forward) {
    PresenceState::Get().Flinch(player, strength, Vec(direction), Vec(forward),
                                Runtime::Get().HostNowUs());
  }

  // Host: one of our shared NPCs starts a hit reaction (proto::NpcReaction).
  static void SendNpcReaction(std::uint32_t npc, std::uint32_t by, std::int32_t type,
                              std::int32_t direction, std::int32_t intensity, std::int32_t bodyPart,
                              std::int32_t variation, std::int32_t source, std::int32_t stance,
                              std::int32_t moveSpeed, std::int32_t moveDirection, bool turns,
                              float angle, Red::Vector4 way) {
    NoteDying(npc, Clamped<std::uint8_t>(type, 0, proto::kReactionMax));
    Runtime::Get().SubmitNpcReaction(
        {.npc = npc,
         .by = by,
         .type = Clamped<std::uint8_t>(type, 0, proto::kReactionMax),
         .direction = Clamped<std::int8_t>(direction, -128, 127),
         .intensity = Clamped<std::int8_t>(intensity, -128, 127),
         .bodyPart = Clamped<std::int8_t>(bodyPart, -128, 127),
         .variation = Clamped<std::int8_t>(variation, -128, 127),
         .source = Clamped<std::int8_t>(source, -128, 127),
         .stance = Clamped<std::uint8_t>(stance, 0, 255),
         .moveSpeed = Clamped<std::uint8_t>(moveSpeed, 0, 255),
         .moveDirection = Clamped<std::uint8_t>(moveDirection, 0, 255),
         .flags = static_cast<std::uint8_t>(turns ? proto::kReactionTurns : 0),
         .angle = angle,
         .way = Vec(way)});
  }
  // Guest: the host's NPCs' reactions since the last ask.
  static Red::DynArray<TandemNpcReaction> TakeNpcReactions() {
    Red::DynArray<TandemNpcReaction> out;
    for (const auto &r : PresenceState::Get().TakeReactions())
      out.EmplaceBack(TandemNpcReaction{r.npc, r.by, r.type, r.direction, r.intensity, r.bodyPart,
                                        r.variation, r.source, r.stance, r.moveSpeed,
                                        r.moveDirection, (r.flags & proto::kReactionTurns) != 0,
                                        r.angle, r.way.x, r.way.y, r.way.z});
    return out;
  }

  // ---- NPC voices (NpcVoices.reds; npcs.md, "Voices") ----
  // Any thread: the wrap of GameObject.PlayVoiceOver may run on a job
  // thread. It only queues; the tick sends what our shared NPCs said.
  static void QueueNpcVoice(Red::EntityID entity, Red::CName context, float delay, bool inVehicle) {
    if (entity.hash == 0 || context.hash == 0)
      return;
    PresenceState::Get().QueueLocalVoice(
        {.entity = entity.hash,
         .context = context.hash,
         .delayMs = static_cast<std::uint16_t>(
             std::clamp(delay * 1000.f, 0.f, static_cast<float>(proto::kNpcVoiceMaxDelayMs))),
         .flags = static_cast<std::uint8_t>(inVehicle ? proto::kVoiceInVehicle : 0)},
        net::NowUs());
  }
  // A trigger's overriding VO context as the wire carries it: one
  // locVoiceoverContext does not know is the engine's default.
  static std::uint8_t VoContext(std::int32_t value) {
    return (value >= 0 && value <= proto::kVoContextMinorActivity) ||
                   value == proto::kVoContextDefault
               ? static_cast<std::uint8_t>(value)
               : proto::kVoContextDefault;
  }
  // Any thread: a voice trigger the audio system picked for one of our
  // entities (its handler of entTriggerVOEvent may run on a job thread).
  // Only queues. Variation counts in the audio metadata are small: one past
  // 16 bits is held at it.
  static void QueueNpcTriggerVoice(Red::EntityID entity, Red::CName trigger,
                                   std::uint32_t variation, std::uint32_t variations,
                                   std::int32_t voContext) {
    if (entity.hash == 0 || trigger.hash == 0)
      return;
    PresenceState::Get().QueueLocalVoice(
        {.entity = entity.hash,
         .context = trigger.hash,
         .flags = proto::kVoiceTrigger,
         .variation = static_cast<std::uint16_t>(std::min<std::uint32_t>(variation, 0xffff)),
         .variations = static_cast<std::uint16_t>(std::min<std::uint32_t>(variations, 0xffff)),
         .voContext = VoContext(voContext)},
        net::NowUs());
  }
  // A line's expression as the wire carries it (one past the enum: spoken).
  static std::uint8_t VoExpression(std::int32_t value) {
    return value >= 0 && value <= proto::kVoExpressionMax ? static_cast<std::uint8_t>(value) : 0;
  }
  // Any thread: a dialog line the engine started on one of our entities
  // (its handler of the dialog line event may run on a job thread): a
  // scene's, a voiceset's, a community chat's. Only queues.
  static void QueueNpcLine(Red::EntityID entity, std::uint64_t line, std::int32_t voContext,
                           std::int32_t expression) {
    if (entity.hash == 0 || line == 0)
      return;
    PresenceState::Get().QueueLocalVoice({.entity = entity.hash,
                                          .context = line,
                                          .flags = proto::kVoiceLine,
                                          .voContext = VoContext(voContext),
                                          .expression = VoExpression(expression)},
                                         net::NowUs());
  }
  // Game thread: whether this dialog line is voiced here for the first time
  // (presence::HeardLines: it reaches a body by several paths); it is from
  // now. 0: never.
  static bool FirstVoicing(std::uint64_t line) {
    return PresenceState::Get().HeardLines().First(line, net::NowUs());
  }
  // Game thread: whether it was voiced here lately, without marking it.
  static bool LineHeard(std::uint64_t line) {
    return PresenceState::Get().HeardLines().Heard(line, net::NowUs());
  }
  // Any thread, lock-free: the entity is our proxy of another game's NPC,
  // whose voice is its owner's word (NpcVoice), not its own game's.
  static bool IsNpcProxy(Red::EntityID entity) {
    return Runtime::Get().PuppetPlayer(entity.hash) >= kNpcPuppetBase;
  }
  // Any thread, lock-free: a body our controller moves for another game (a
  // remote V's puppet or a proxy of another game's NPC): no AI of ours.
  static bool IsPuppet(Red::EntityID entity) {
    return Runtime::Get().PuppetPlayer(entity.hash) != 0;
  }
  // Game thread: the lines queued since the last ask (a second old: dropped).
  static Red::DynArray<TandemLocalVoice> TakeLocalNpcVoices() {
    Red::DynArray<TandemLocalVoice> out;
    for (const auto &v : PresenceState::Get().TakeLocalVoices(net::NowUs()))
      out.EmplaceBack(TandemLocalVoice{
          Red::EntityID(v.entity), Red::CName(v.context), static_cast<float>(v.delayMs) / 1000.f,
          (v.flags & proto::kVoiceInVehicle) != 0, (v.flags & proto::kVoiceTrigger) != 0,
          v.variation, v.variations, v.voContext, (v.flags & proto::kVoiceLine) != 0,
          (v.flags & proto::kVoiceLine) != 0 ? v.context : 0, v.expression});
    return out;
  }
  // Game thread: one of our shared NPCs said a dialog line the engine
  // started (proto::NpcVoice, kVoiceLine).
  static void SendNpcLine(std::uint32_t npc, std::uint64_t line, std::int32_t voContext,
                          std::int32_t expression) {
    if (line == 0)
      return;
    Runtime::Get().SubmitNpcVoice({.npc = npc,
                                   .context = line,
                                   .flags = proto::kVoiceLine,
                                   .voContext = VoContext(voContext),
                                   .expression = VoExpression(expression)});
  }
  // Game thread: one of our shared NPCs said a line (proto::NpcVoice).
  static void SendNpcVoice(std::uint32_t npc, Red::CName context, float delay, bool inVehicle) {
    if (context.hash == 0)
      return;
    Runtime::Get().SubmitNpcVoice(
        {.npc = npc,
         .context = context.hash,
         .delayMs = static_cast<std::uint16_t>(
             std::clamp(delay * 1000.f, 0.f, static_cast<float>(proto::kNpcVoiceMaxDelayMs))),
         .flags = static_cast<std::uint8_t>(inVehicle ? proto::kVoiceInVehicle : 0)});
  }
  // ---- bodies at rest (Corpses.reds; regions.md, "Corpses") ----
  // Owner, game thread: the settled body's ragdoll read (engine/ragdoll.cpp)
  // and sent with its place. "" when sent, else why not.
  static Red::CString SendCorpse(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity,
                                 Red::Vector4 position, float yaw) {
    return SayCorpse(npc, entity, position, yaw, false).c_str();
  }
  // Every other game: how our copy lies, to its owner, who cannot read its own
  // body and asked (proto::CorpseSeen). "" when sent, else why not.
  static Red::CString AnswerCorpse(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity,
                                   Red::Vector4 position, float yaw) {
    return SayCorpse(npc, entity, position, yaw, true).c_str();
  }
  // Owner: a body of ours not read: the games that show it asked how it lies.
  static void AskCorpse(std::uint32_t npc) {
    Runtime::Get().AskCorpse(npc);
    Combat::Get().Send(proto::CorpseSeen{.npc = npc});
  }
  // Owner: the answer taken, said to everyone as our own word and kept for our
  // body to be laid so (LayCorpse). False: none yet.
  static bool TakeCorpseSeen(std::uint32_t npc) {
    const auto rest = Runtime::Get().TakeCorpseSeen(npc);
    if (rest)
      Combat::Get().Send(*rest);
    return rest.has_value();
  }
  // The bodies their owners cannot read and asked us of since the last take.
  static Red::DynArray<std::uint32_t> TakeCorpseAsks() {
    Red::DynArray<std::uint32_t> out;
    for (const auto npc : Runtime::Get().TakeCorpseAsks())
      out.EmplaceBack(npc);
    return out;
  }
  // What to do now with a body not laid or not read (presence::SettleBody): 0
  // wait, 1 try, 2 it stays as it fell, 3 try, from too far to count.
  static std::int32_t SettleBody(float metres, bool inView, std::int32_t tries, float since,
                                 float off) {
    return static_cast<std::int32_t>(presence::SettleBody(metres, inView, tries, since, off));
  }
  // Whether a body off its place may be moved now (presence::MayMoveBody).
  static bool MayMoveBody(float metres, bool inView, float off) {
    return presence::MayMoveBody(metres, inView, off);
  }
  // How far off the place told of it a body here lies (presence::OffBy): its
  // worst body's, or its entity's when its ragdoll cannot be read; -1 when none
  // was told.
  static float CorpseOff(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity,
                         Red::Vector4 position, std::int32_t limbs) {
    const auto corpse = Runtime::Get().CorpseOf(npc);
    if (!corpse || !entity)
      return -1.f;
    std::string why;
    const float worst = Worst(*corpse, engine::ReadRagdoll(entity.GetPtr(), why),
                              static_cast<std::uint32_t>(limbs), presence::OffBy);
    return worst >= 0.f
               ? worst
               : presence::OffBy(position.X - corpse->position.x, position.Y - corpse->position.y,
                                 position.Z - corpse->position.z);
  }
  static std::string SayCorpse(std::uint32_t npc, Red::Handle<Red::ent::Entity> &entity,
                               const Red::Vector4 &position, float yaw, bool answer) {
    if (npc == 0 || !entity)
      return "no body";
    std::string why;
    const auto bodies = engine::ReadRagdoll(entity.GetPtr(), why);
    if (bodies.empty())
      return why;
    if (bodies.size() > proto::kMaxRagdollBodies)
      return std::format("its ragdoll has {} bodies, more than {}", bodies.size(),
                         proto::kMaxRagdollBodies);
    proto::CorpsePose corpse{
        .npc = npc, .position = {position.X, position.Y, position.Z}, .yaw = yaw};
    corpse.bodies = Wire(corpse.position, bodies);
    if (!proto::Fits(corpse))
      return "its place or heading is not a number";
    if (answer) {
      Combat::Get().Send(proto::CorpseSeen{.npc = npc,
                                           .position = corpse.position,
                                           .yaw = corpse.yaw,
                                           .bodies = std::move(corpse.bodies)});
      return "";
    }
    Combat::Get().Send(corpse);
    // The bodies as sent (cm, quaternion × 32767): the mock player's
    // resting body is one of these (peer RestingBodies).
    log::Debug("corpse bodies: npc {}: {}", npc, Listed(corpse.bodies));
    SentCorpses()[npc] = std::move(corpse);
    return "";
  }
  // Bodies as the wire has them, from the body's place: cm, quaternion × 32767.
  static std::vector<proto::RagdollBody> Wire(const proto::Vec3 &position,
                                              const std::vector<engine::RagdollBody> &bodies) {
    const auto cm = [](float from, float to) {
      return static_cast<std::int16_t>(
          std::clamp(std::lround((to - from) * 100.f), -32767L, 32767L));
    };
    const auto unit = [](float c) {
      return static_cast<std::int16_t>(std::clamp(std::lround(c * 32767.f), -32767L, 32767L));
    };
    std::vector<proto::RagdollBody> out;
    for (const auto &b : bodies)
      out.push_back({.offset = {cm(position.x, b.x), cm(position.y, b.y), cm(position.z, b.z)},
                     .rotation = {unit(b.i), unit(b.j), unit(b.k), unit(b.r)}});
    return out;
  }
  static std::string Listed(const std::vector<proto::RagdollBody> &bodies) {
    std::string list;
    for (const auto &b : bodies)
      list += std::format("{{{},{},{},{},{},{},{}}} ", b.offset[0], b.offset[1], b.offset[2],
                          b.rotation[0], b.rotation[1], b.rotation[2], b.rotation[3]);
    return list;
  }
  // Owner: how far the body's ragdoll lies now from what was last sent of
  // it, the worst of its bodies, in metres (it slid on after it was still:
  // sent again); -1 when not readable.
  static float CorpseDrift(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity) {
    const auto sent = SentCorpses().find(npc);
    if (sent == SentCorpses().end() || !entity)
      return -1.f;
    std::string why;
    return Worst(sent->second, engine::ReadRagdoll(entity.GetPtr(), why));
  }
  // Every other game: the bodies told since the last ask.
  static Red::DynArray<TandemCorpse> TakeCorpses() {
    Red::DynArray<TandemCorpse> out;
    for (const auto &c : Runtime::Get().TakeCorpseArrivals())
      out.EmplaceBack(TandemCorpse{c.npc, c.position.x, c.position.y, c.position.z, c.yaw});
    return out;
  }
  // Every other game, game thread: our copy's ragdoll's bodies set where the
  // owner's lie, at rest; `limbs`: the ones cut off it (presence::CutBodies).
  // "" when done, else why not.
  static Red::CString LayCorpse(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity,
                                std::int32_t limbs) {
    const auto corpse = Runtime::Get().CorpseOf(npc);
    if (!corpse)
      return "its owner's body was not told";
    if (!entity)
      return "no copy";
    return Lay(corpse->position, corpse->bodies, entity, static_cast<std::uint32_t>(limbs)).c_str();
  }
  // A ledger death's body (Ledger.reds) laid as its owner's lies, by the
  // placed NPC's entity (DeathPose). "" when done, else why not.
  static Red::CString LayDeathBody(Red::EntityID placed, Red::Handle<Red::ent::Entity> entity) {
    const auto pose = Runtime::Get().DeathPoseOf(placed.hash);
    if (!pose)
      return "its owner's body was not told";
    if (!entity)
      return "no body";
    return Lay(pose->position, pose->bodies, entity).c_str();
  }
  static std::string Lay(const proto::Vec3 &position, const std::vector<proto::RagdollBody> &told,
                         Red::Handle<Red::ent::Entity> &entity, std::uint32_t limbs = 0) {
    auto bodies = Told(position, told);
    // A copy with fewer bodies (a dismembered one's ragdoll lacks its cut
    // limb's): the told ones its bodies are, by their joints
    // (presence::MatchBodies), else nothing set.
    std::string why;
    const auto ours = engine::ReadRagdoll(entity.GetPtr(), why);
    if (!ours.empty() && ours.size() != bodies.size()) {
      const auto keep = Matched(bodies, ours, limbs);
      if (!keep) {
        // Both, from one place: what the match refused, to be run again.
        log::Debug("corpse: refused, limbs cut {:#x}: a copy's {} bodies: {}; its owner's {}: {}",
                   limbs, ours.size(), Listed(Wire(position, ours)), told.size(), Listed(told));
        return std::format("{} bodies told, the copy's ragdoll has {}: not matched by their joints",
                           bodies.size(), ours.size());
      }
      std::vector<engine::RagdollBody> kept;
      std::string dropped;
      for (const auto i : *keep)
        kept.push_back(bodies[i]);
      for (std::size_t i = 0, a = 0; i < bodies.size(); ++i) {
        if (a < keep->size() && (*keep)[a] == i)
          ++a;
        else
          dropped += std::format(" {}", i);
      }
      log::Debug("corpse: a copy's ragdoll of {} bodies matched to its owner's {}, told bodies{} "
                 "not in it",
                 ours.size(), bodies.size(), dropped);
      bodies = std::move(kept);
    }
    return engine::WriteRagdoll(entity.GetPtr(), bodies);
  }
  // The owner's told bodies in world space.
  static std::vector<engine::RagdollBody> Told(const proto::Vec3 &position,
                                               const std::vector<proto::RagdollBody> &told) {
    std::vector<engine::RagdollBody> bodies;
    bodies.reserve(told.size());
    for (const auto &b : told) {
      float q[4];
      double norm = 0;
      for (int c = 0; c < 4; ++c) {
        q[c] = b.rotation[c] / 32767.f;
        norm += double(q[c]) * q[c];
      }
      const auto scale = norm > 0 ? static_cast<float>(1.0 / std::sqrt(norm)) : 1.f;
      bodies.push_back({.x = position.x + b.offset[0] / 100.f,
                        .y = position.y + b.offset[1] / 100.f,
                        .z = position.z + b.offset[2] / 100.f,
                        .i = q[0] * scale,
                        .j = q[1] * scale,
                        .k = q[2] * scale,
                        .r = norm > 0 ? q[3] * scale : 1.f});
    }
    return bodies;
  }
  // Which told body each of the copy's is (presence::MatchBodies).
  static std::optional<std::vector<std::size_t>>
  Matched(const std::vector<engine::RagdollBody> &told,
          const std::vector<engine::RagdollBody> &copy, std::uint32_t limbs) {
    const auto pose = [](const std::vector<engine::RagdollBody> &from) {
      std::vector<presence::BodyPose> out;
      out.reserve(from.size());
      for (const auto &b : from)
        out.push_back({b.x, b.y, b.z, b.i, b.j, b.k, b.r});
      return out;
    };
    const auto owner = pose(told);
    const auto ours = pose(copy);
    return presence::MatchBodies(
        owner, ours, presence::CutBodies(owner.size(), limbs, owner.size() - ours.size()));
  }
  // Every other game: how far the copy's ragdoll's bodies lie from its
  // owner's told ones, the worst of them, in metres; -1 when not readable.
  static float CorpseApart(std::uint32_t npc, Red::Handle<Red::ent::Entity> entity,
                           std::int32_t limbs) {
    const auto corpse = Runtime::Get().CorpseOf(npc);
    if (!corpse || !entity)
      return -1.f;
    std::string why;
    return Worst(*corpse, engine::ReadRagdoll(entity.GetPtr(), why),
                 static_cast<std::uint32_t>(limbs));
  }
  // The copy went, our NPC's body is no more watched, or the session ended:
  // the body forgotten (told and sent).
  static void ForgetCorpse(std::uint32_t npc) {
    Runtime::Get().ForgetCorpse(npc);
    SentCorpses().erase(npc);
    ForgetDying(npc);
  }
  // Owner: a body whose ragdoll could not be read lies as its copies do
  // (presence::UnreadLiesAsCopies: its death animation the last reaction it
  // sent, every copy playing it; not in a vehicle seat).
  static bool UnreadLiesAsCopies(std::uint32_t npc, bool seated) {
    return presence::UnreadLiesAsCopies(LastDying(npc), seated);
  }
  // Owner: the last death, ragdoll (6, 7) or ragdoll's end (0) one of our
  // NPCs sent (-1: none), for the log.
  static std::int32_t LastDyingReaction(std::uint32_t npc) { return LastDying(npc); }
  // Every other game: how many bodies its owner told of it (-1: none told).
  static std::int32_t CorpseBodies(std::uint32_t npc) {
    const auto corpse = Runtime::Get().CorpseOf(npc);
    return corpse ? static_cast<std::int32_t>(corpse->bodies.size()) : -1;
  }
  // The bodies of an entity's ragdoll now (-1: no ragdoll to read).
  static std::int32_t RagdollBodies(Red::Handle<Red::ent::Entity> entity) {
    if (!entity)
      return -1;
    std::string why;
    const auto bodies = engine::ReadRagdoll(entity.GetPtr(), why);
    return bodies.empty() ? -1 : static_cast<std::int32_t>(bodies.size());
  }

  // The worst distance between a told body and a ragdoll read, -1 when they
  // are not the same bodies.
  // A copy with fewer bodies is measured on those matched (as laid).
  static float Straight(float dx, float dy, float dz) {
    return std::sqrt(dx * dx + dy * dy + dz * dz);
  }
  static float Worst(const proto::CorpsePose &corpse,
                     const std::vector<engine::RagdollBody> &bodies, std::uint32_t limbs = 0,
                     float (*apart)(float, float, float) = Straight) {
    if (bodies.empty() || bodies.size() > corpse.bodies.size())
      return -1.f;
    const auto told = Told(corpse.position, corpse.bodies);
    std::vector<std::size_t> keep(bodies.size());
    for (std::size_t i = 0; i < keep.size(); ++i)
      keep[i] = i;
    if (bodies.size() != told.size()) {
      const auto matched = Matched(told, bodies, limbs);
      if (!matched)
        return -1.f;
      keep = *matched;
    }
    float worst = 0.f;
    for (std::size_t i = 0; i < bodies.size(); ++i) {
      const auto &t = told[keep[i]];
      worst = std::max(worst, apart(bodies[i].x - t.x, bodies[i].y - t.y, bodies[i].z - t.z));
    }
    return worst;
  }
  // Owner, game thread only: what was last sent of each of our bodies.
  static std::map<std::uint32_t, proto::CorpsePose> &SentCorpses() {
    static std::map<std::uint32_t, proto::CorpsePose> s_sent;
    return s_sent;
  }

  // Game thread: one of our shared NPCs said a voice trigger (proto::NpcVoice,
  // kVoiceTrigger): its base name, variation and their number.
  static void SendNpcTriggerVoice(std::uint32_t npc, Red::CName trigger, std::uint32_t variation,
                                  std::uint32_t variations, std::int32_t voContext) {
    if (trigger.hash == 0)
      return;
    Runtime::Get().SubmitNpcVoice(
        {.npc = npc,
         .context = trigger.hash,
         .flags = proto::kVoiceTrigger,
         .variation = static_cast<std::uint16_t>(std::min<std::uint32_t>(variation, 0xffff)),
         .variations = static_cast<std::uint16_t>(std::min<std::uint32_t>(variations, 0xffff)),
         .voContext = VoContext(voContext)});
  }
  // Game thread: the lines of the NPCs we show since the last ask.
  static Red::DynArray<TandemNpcVoice> TakeNpcVoices() {
    Red::DynArray<TandemNpcVoice> out;
    for (const auto &v : PresenceState::Get().TakeVoices(net::NowUs()))
      out.EmplaceBack(TandemNpcVoice{
          v.npc, Red::CName(v.context), static_cast<float>(v.delayMs) / 1000.f,
          (v.flags & proto::kVoiceInVehicle) != 0, (v.flags & proto::kVoiceTrigger) != 0,
          v.variation, v.variations, v.voContext, (v.flags & proto::kVoiceLine) != 0,
          (v.flags & proto::kVoiceLine) != 0 ? v.context : 0, v.expression});
    return out;
  }

  // The party HUD (presence.hpp): what the partner's entry says
  // (presence::Status: 0 up, 1 down, 2 out, 3 elsewhere, 4 scene, 5 menu,
  // 6 a remote view: `remote`, its Activity's; 7 `silent`: nothing comes
  // from its game; 8 behind a loading screen).
  static std::int32_t Status(std::int32_t life, std::int32_t place, std::int32_t tier,
                             std::int32_t storyFlags, bool paused, std::int32_t flags, bool remote,
                             bool silent) {
    return static_cast<std::int32_t>(presence::StatusOf(
        static_cast<proto::Life>(Clamped<std::uint8_t>(life, 0, 2)),
        static_cast<proto::Place>(Clamped<std::uint8_t>(place, 0, 4)),
        Clamped<std::uint8_t>(tier, 0, 255), Clamped<std::uint8_t>(storyFlags, 0, 255), paused,
        Clamped<std::uint8_t>(flags, 0, 255), remote, silent));
  }
  // How a partner's eyes glow on its puppet (presence::EyesOf): -1 none, at
  // once; 0 none; 1 a call, 2 its scanner, 3 its quickhack.
  static std::int32_t Eyes(std::int32_t status, bool hidden, std::int32_t flags,
                           std::int32_t abilities, bool uploads) {
    return static_cast<std::int32_t>(presence::EyesOf(
        static_cast<presence::Status>(Clamped<std::uint8_t>(status, 0, 8)), hidden,
        Clamped<std::uint8_t>(flags, 0, 255), Clamped<std::uint8_t>(abilities, 0, 255), uploads));
  }
  // Where `target` is from the camera (`halfFov` in radians).
  static TandemBearing Bearing(Red::Vector4 camera, Red::Vector4 forward, float halfFov,
                               Red::Vector4 target) {
    const auto bearing = presence::BearingOf(Vec(camera), Vec(forward), halfFov, Vec(target));
    return {bearing.distance, bearing.angle, bearing.pitch, bearing.inView, bearing.side};
  }
  // Where `target` falls on the screen (0..1 from the top left corner).
  static TandemScreenPoint Project(Red::Vector4 camera, Red::Vector4 forward, Red::Vector4 right,
                                   float halfFov, bool vertical, float aspect,
                                   Red::Vector4 target) {
    const auto point = presence::ProjectOf(Vec(camera), Vec(forward), Vec(right), halfFov, vertical,
                                           aspect, Vec(target));
    return {point.x, point.y, point.visible};
  }
  static std::int32_t RoundedMetres(float distance) {
    return static_cast<std::int32_t>(presence::RoundedMetres(distance));
  }
  static float NameplateOpacity(float distance, std::int32_t mode) {
    return presence::NameplateLookOf(distance, PlatesOf(mode)).opacity;
  }
  static float NameplateScale(float distance, std::int32_t mode) {
    return presence::NameplateLookOf(distance, PlatesOf(mode)).scale;
  }
  static float StandingSign(std::int32_t status, float distance) {
    if (status < 0 || status > static_cast<std::int32_t>(presence::Status::Loading))
      return 0.f;
    return presence::StandingSignOpacity(static_cast<presence::Status>(status), distance);
  }
  static bool SeatedPlateHidden(bool seated, bool inOurCar, float distance) {
    return presence::SeatedPlateHidden(seated, inOurCar, distance);
  }
  static bool MarkerHidden(bool plate, bool seated, bool inFrame, float distance) {
    return presence::MarkerHidden(plate, seated, inFrame, distance);
  }
  static bool LabelNamed(bool held, float x, Red::CString text, float aspect, bool named) {
    return presence::LabelNamed(held, x, text.c_str(), aspect, named);
  }
  static Red::Vector4 PlatePoint(Red::Vector4 feet, Red::Vector4 head, bool headKnown) {
    const auto at = presence::PlatePoint(Vec(feet), Vec(head), headKnown);
    return {at.x, at.y, at.z, 1.f};
  }
  static std::int32_t WeaponMaterialMoves(std::uint64_t oldRight, std::uint64_t oldLeft,
                                          std::uint64_t right, std::uint64_t left) {
    return static_cast<std::int32_t>(presence::WeaponMaterialMoves(oldRight, oldLeft, right, left));
  }
  static std::int32_t SeatDeathType(bool bike, bool passengerSeat, bool driverSeat, bool fighting) {
    return presence::SeatDeathType(bike, passengerSeat, driverSeat, fighting);
  }
  static presence::Nameplates PlatesOf(std::int32_t mode) {
    return static_cast<presence::Nameplates>(Clamped<std::uint8_t>(mode, 0, 2));
  }

  RTTI_IMPL_TYPEINFO(TandemPresence);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemHeard, "TandemHeard", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(arg);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemCue, "TandemCue", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(arg);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemHitTaken, "TandemHitTaken", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(by);
  RTTI_PROPERTY(attacker);
  RTTI_PROPERTY(attack);
  RTTI_PROPERTY(attackType);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(zone);
  RTTI_PROPERTY(shape);
  RTTI_PROPERTY(share);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcReaction, "TandemNpcReaction", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(by);
  RTTI_PROPERTY(type);
  RTTI_PROPERTY(direction);
  RTTI_PROPERTY(intensity);
  RTTI_PROPERTY(bodyPart);
  RTTI_PROPERTY(variation);
  RTTI_PROPERTY(source);
  RTTI_PROPERTY(stance);
  RTTI_PROPERTY(moveSpeed);
  RTTI_PROPERTY(moveDirection);
  RTTI_PROPERTY(turns);
  RTTI_PROPERTY(angle);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemLocalVoice, "TandemLocalVoice", {
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(context);
  RTTI_PROPERTY(delay);
  RTTI_PROPERTY(inVehicle);
  RTTI_PROPERTY(trigger);
  RTTI_PROPERTY(variation);
  RTTI_PROPERTY(variations);
  RTTI_PROPERTY(voContext);
  RTTI_PROPERTY(spoken);
  RTTI_PROPERTY(line);
  RTTI_PROPERTY(expression);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemNpcVoice, "TandemNpcVoice", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(context);
  RTTI_PROPERTY(delay);
  RTTI_PROPERTY(inVehicle);
  RTTI_PROPERTY(trigger);
  RTTI_PROPERTY(variation);
  RTTI_PROPERTY(variations);
  RTTI_PROPERTY(voContext);
  RTTI_PROPERTY(spoken);
  RTTI_PROPERTY(line);
  RTTI_PROPERTY(expression);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemCorpse, "TandemCorpse", {
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(yaw);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBearing, "TandemBearing", {
  RTTI_PROPERTY(distance);
  RTTI_PROPERTY(angle);
  RTTI_PROPERTY(pitch);
  RTTI_PROPERTY(inView);
  RTTI_PROPERTY(side);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemScreenPoint, "TandemScreenPoint", {
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(visible);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPresence, "TandemPresence", {
  RTTI_METHOD(Send);
  RTTI_METHOD(Noticed);
  RTTI_METHOD(PlaysRecord);
  RTTI_METHOD(RecordNear);
  RTTI_METHOD(RecordStep);
  RTTI_METHOD(Eyes);
  RTTI_METHOD(Health);
  RTTI_METHOD(Flags);
  RTTI_METHOD(SendCue);
  RTTI_METHOD(TakeCues);
  RTTI_METHOD(SendHitTaken);
  RTTI_METHOD(TakeHitsTaken);
  RTTI_METHOD(Observe);
  RTTI_METHOD(FromMotion);
  RTTI_METHOD(Forget);
  RTTI_METHOD(Flinch);
  RTTI_METHOD(SendNpcReaction);
  RTTI_METHOD(TakeNpcReactions);
  RTTI_METHOD(QueueNpcVoice);
  RTTI_METHOD(QueueNpcTriggerVoice);
  RTTI_METHOD(IsNpcProxy);
  RTTI_METHOD(IsPuppet);
  RTTI_METHOD(TakeLocalNpcVoices);
  RTTI_METHOD(SendNpcVoice);
  RTTI_METHOD(SendNpcTriggerVoice);
  RTTI_METHOD(QueueNpcLine);
  RTTI_METHOD(SendNpcLine);
  RTTI_METHOD(FirstVoicing);
  RTTI_METHOD(LineHeard);
  RTTI_METHOD(TakeNpcVoices);
  RTTI_METHOD(SendCorpse);
  RTTI_METHOD(TakeCorpses);
  RTTI_METHOD(AnswerCorpse);
  RTTI_METHOD(AskCorpse);
  RTTI_METHOD(TakeCorpseSeen);
  RTTI_METHOD(TakeCorpseAsks);
  RTTI_METHOD(SettleBody);
  RTTI_METHOD(MayMoveBody);
  RTTI_METHOD(CorpseOff);
  RTTI_METHOD(LayCorpse);
  RTTI_METHOD(LayDeathBody);
  RTTI_METHOD(CorpseApart);
  RTTI_METHOD(CorpseDrift);
  RTTI_METHOD(ForgetCorpse);
  RTTI_METHOD(UnreadLiesAsCopies);
  RTTI_METHOD(LastDyingReaction);
  RTTI_METHOD(CorpseBodies);
  RTTI_METHOD(RagdollBodies);
  RTTI_METHOD(Status);
  RTTI_METHOD(Bearing);
  RTTI_METHOD(Project);
  RTTI_METHOD(RoundedMetres);
  RTTI_METHOD(NameplateOpacity);
  RTTI_METHOD(NameplateScale);
  RTTI_METHOD(StandingSign);
  RTTI_METHOD(SeatedPlateHidden);
  RTTI_METHOD(MarkerHidden);
  RTTI_METHOD(LabelNamed);
  RTTI_METHOD(PlatePoint);
  RTTI_METHOD(WeaponMaterialMoves);
  RTTI_METHOD(SeatDeathType);
  RTTI_METHOD(SendStatusVisuals);
  RTTI_METHOD(StatusVisualsOf);
  RTTI_METHOD(StatusChanges);
});
