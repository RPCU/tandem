// What scripts/tandem/Objects.reds and Props.reds can call: `TandemObjects`
// static functions and the `TandemObjectEvent`, `TandemPropEvent` and
// `TandemPropPose` structs (docs/architecture/devices.md, "Glass and
// breakable scenery", "A device's fire"; docs/architecture/props.md). Declared on the script
// side in scripts/tandem/ObjectsNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). All of these run on the game
// thread (the wraps that feed them only queue: streaming_natives.cpp).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "engine/nodeprops.hpp"
#include "log.hpp"
#include "runtime.hpp"

#include "tandem/consistency.hpp"
#include "tandem/devices.hpp"
#include "tandem/props.hpp"
#include "tandem/protocol.hpp"
#include "tandem/session.hpp"

#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <cstdint>
#include <format>
#include <map>
#include <string_view>
#include <vector>

namespace tandem::plugin {
// Something of the world for the script to show. Plain fields only: the
// script VM aligns struct locals to 8.
struct TandemObjectEvent {
  // 1 something broke, 2 a device's fire, 3 a turret in a player's hands,
  // 4 our claim on a turret refused (another player holds it)
  std::int32_t kind{};
  // 1: whose game saw it break; 2 (seen, lost): whose V; 3: whose hands; 4: who holds it
  std::uint32_t player{};
  // 1: the placed entity it is a part of (none: the world's); 2 to 4: the device
  Red::EntityID entity;
  Red::CName name;      // 1: its destruction component
  float x{}, y{}, z{};  // where (3: where it points)
  std::int32_t value{}; // 1: the level of destruction; 2: proto::DeviceFireKind; 3: proto::kHands*
  std::int32_t targetKind{};  // 2: proto::TargetKind
  std::uint32_t target{};     // 2: the NPC, or the player
  Red::EntityID targetEntity; // 2: the placed entity
  // 1: as it happens (devices::FreshBreak): its pieces fall now; else a
  // break of the session's past (the record's, a late joiner's replay)
  bool fresh{};
};
static_assert(alignof(TandemObjectEvent) <= 8, "the script VM aligns struct locals to 8");

// A physics prop for the script (Props.reds). Plain fields only (no Vector4
// or Quaternion: the script VM aligns struct locals to 8).
struct TandemPropEvent {
  // 1 another game's prop starts to move (its first state of a motion),
  // 2 a prop came to rest (another game's word, or the record round our V),
  // 3 another V pushed a prop our game runs, 4 a world node's body physics
  // moves here (NodeTouches), 5 a world node's body (NodeBodies), 6 a world
  // node's instance broke here (NodeTouches), 7 our push on another game's
  // prop refused there: broken in its world, 8 the same: no such body in its
  // world (ours to say from now; proto::PropRefused), 9 the same: its world
  // took no word of it in time (stood still; ours to say from now), 10 the
  // host's answer: our game speaks for it already (ours to say)
  std::int32_t kind{};
  std::uint32_t player{}; // 1, 2: whose game; 3: whose V; 7 to 10: whose game refused
  Red::EntityID entity;   // or a world node's name (props::NodeId)
  std::int32_t part{}; // its body's index among the entity's physical components, or its instance's
  float x{}, y{}, z{}; // 2: where it rests; 3: where the pusher's instance stood; 4, 5: where it is
  float qi{}, qj{}, qk{}, qr{1.f}; // 2: its pose
  float vx{}, vy{}, vz{};          // 3: the velocity the push gave it; 4: vx its speed
};
static_assert(alignof(TandemPropEvent) <= 8, "the script VM aligns struct locals to 8");

namespace {
TandemPropEvent NodeEvent(std::int32_t kind, const engine::NodeBodyRead &body) {
  return {.kind = body.broke ? 6 : kind,
          .entity = Red::EntityID(body.node),
          .part = body.instance,
          .x = body.position.X,
          .y = body.position.Y,
          .z = body.position.Z,
          .vx = body.speed};
}
} // namespace

// Where another game's moving prop is drawn now.
struct TandemPropPose {
  bool found{}; // false: no word for it lately (its game went quiet: let it go)
  std::uint32_t owner{};
  float x{}, y{}, z{};
  float qi{}, qj{}, qk{}, qr{1.f};
};
static_assert(alignof(TandemPropPose) <= 8, "the script VM aligns struct locals to 8");

namespace {
// What broke lately, ours and theirs (the game thread only).
devices::Fractures &Glass() {
  static devices::Fractures glass;
  return glass;
}
// A device's shot older than this on the host clock is not fired (a stall,
// a loading screen: a pile of them at once would be wrong).
constexpr std::uint64_t kShotMaxAgeUs = 1'500'000;
std::uint64_t g_staleShots = 0;

// Physics props (the game thread only): the others' moving props as their
// states came (drawn in the past), the record of rests as the host sent it
// (our own written at once), what the scripts are to hear, ours moving this
// round.
struct PropStore {
  struct Moving {
    proto::PlayerId owner{};
    props::Track track;
    bool again{}; // its next state heard as a new motion (PropHearAgain)
  };
  std::map<props::Key, Moving> theirs;
  props::Record record;
  props::Placed placed; // the record's rests put on our bodies (Props.reds Check)
  std::vector<TandemPropEvent> events;
  std::vector<props::Prop> ours;
  props::Budget budget;
  // Motions whose game went quiet with no rest (PropDrawn let them go), and
  // when: a rest that comes after is said, late (soak-host 2026-12-22).
  std::map<props::Key, std::uint64_t> quieted;
  std::uint64_t states{}, rests{}, pushes{}, told{}, restsTold{}, pushesTold{}, stalePushes{},
      refusals{}, refusalsTold{}, restsKnown{}, restsLate{};
};
PropStore &Props() {
  static PropStore store;
  return store;
}

props::Key KeyOf(Red::EntityID entity, std::int32_t part) {
  return {entity.hash, static_cast<std::uint8_t>(std::clamp(part, 0, 255))};
}

proto::Vec3 VecOf(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }
proto::Quat QuatOf(const Red::Quaternion &q) { return {q.i, q.j, q.k, q.r}; }

TandemPropEvent RestEvent(const proto::PropRest &rest) {
  return {.kind = 2,
          .player = rest.owner,
          .entity = Red::EntityID(rest.entity),
          .part = rest.part,
          .x = rest.position.x,
          .y = rest.position.y,
          .z = rest.position.z,
          .qi = rest.orientation.i,
          .qj = rest.orientation.j,
          .qk = rest.orientation.k,
          .qr = rest.orientation.r};
}

// Another game's word on props, from the object queue.
void TakeProp(const proto::Message &message) {
  auto &store = Props();
  if (const auto *states = std::get_if<proto::PropStates>(&message)) {
    for (const auto &entry : states->props) {
      const props::Key key{entry.entity, entry.part};
      auto &moving = store.theirs[key];
      // A new motion: its owner's first word, or one after a silence.
      const bool fresh = moving.track.Empty() || moving.owner != states->owner ||
                         states->timeUs > moving.track.LastUs() + props::kHoldUs;
      store.quieted.erase(key);
      if (fresh)
        moving = {.owner = states->owner};
      if (fresh || moving.again) {
        moving.again = false;
        store.events.push_back({.kind = 1,
                                .player = states->owner,
                                .entity = Red::EntityID(entry.entity),
                                .part = entry.part,
                                .x = entry.position.x,
                                .y = entry.position.y,
                                .z = entry.position.z});
      }
      moving.track.Add(states->timeUs, props::Unpack(entry));
      // Bounded while nobody takes them (a loading screen).
      if (store.events.size() > 1024)
        store.events.erase(store.events.begin());
      ++store.states;
    }
  } else if (const auto *rest = std::get_if<proto::PropRest>(&message)) {
    // The record as the host has it; ours came back (written already).
    const bool news = store.record.Note(*rest);
    if (!news && rest->owner != Runtime::Get().You())
      ++store.restsKnown;
    const props::Key key{rest->entity, rest->part};
    if (const auto quiet = store.quieted.find(key); quiet != store.quieted.end()) {
      if (news && rest->owner != Runtime::Get().You()) {
        ++store.restsLate;
        const auto now = Runtime::Get().HostNowUs();
        log::Debug("props: player {}'s rest of {:x} part {} came {} ms after its motion went "
                   "quiet here",
                   rest->owner, rest->entity, rest->part,
                   now > quiet->second ? (now - quiet->second) / 1000 : 0);
      }
      store.quieted.erase(quiet);
    }
    if (rest->owner != Runtime::Get().You() && news) {
      store.theirs.erase({rest->entity, rest->part});
      store.events.push_back(RestEvent(*rest));
      ++store.rests;
    }
  } else if (const auto *refused = std::get_if<proto::PropRefused>(&message)) {
    store.events.push_back({.kind = refused->reason == proto::PropRefusal::Broken  ? 7
                                    : refused->reason == proto::PropRefusal::Late  ? 9
                                    : refused->reason == proto::PropRefusal::Yours ? 10
                                                                                   : 8,
                            .player = refused->owner,
                            .entity = Red::EntityID(refused->entity),
                            .part = refused->part});
    ++store.refusals;
  }
}
// Another V's push on a prop our game runs, for Props.reds to give.
void TakePush(const proto::PropPush &push) {
  auto &store = Props();
  // A kick a stall held back is wrong late (consistency::DropStale): not
  // given, but answered (its pusher's game speaks for it, never waits).
  std::vector<consistency::Timed<proto::PropPush>> one{{push, push.timeUs}};
  if (consistency::DropStale(one, Runtime::Get().HostNowUs(), proto::kPropPushMaxAgeUs) > 0) {
    ++store.stalePushes;
    Runtime::Get().SubmitObject(proto::PropRefused{.player = push.player,
                                                   .entity = push.entity,
                                                   .part = push.part,
                                                   .reason = proto::PropRefusal::Late});
    return;
  }
  store.events.push_back({.kind = 3,
                          .player = push.player,
                          .entity = Red::EntityID(push.entity),
                          .part = push.part,
                          .x = push.position.x,
                          .y = push.position.y,
                          .z = push.position.z,
                          .vx = push.velocity.x,
                          .vy = push.velocity.y,
                          .vz = push.velocity.z});
  ++store.pushes;
}

// Game thread: whether another game's broken part is a world node's
// instance that stands whole in our world now (mended since an earlier
// break: theirs to replay again).
bool StandsWhole(const proto::Fracture &fracture) {
  const auto instance = props::NodePartOf(fracture.component);
  if (fracture.entity == 0 || !instance)
    return false;
  const auto state = engine::NodeStateOf(fracture.entity, *instance);
  return state == engine::NodeState::Whole || state == engine::NodeState::Breakable;
}
} // namespace

struct TandemObjects : Red::IScriptable {
  // Something broke in our game: a destruction component of a placed entity
  // (entity and name), or a piece of the world at a place. True: the others
  // are told (not the echo of a break we replayed, not a piece told already).
  static bool Broke(Red::EntityID entity, Red::CName name, Red::Vector4 position,
                    std::int32_t level) {
    proto::Fracture fracture{.entity = entity.hash,
                             .component = name.hash,
                             .at = {position.X, position.Y, position.Z},
                             .level = static_cast<std::uint8_t>(std::clamp(level, 0, 255))};
    if (fracture.entity == 0 || fracture.component == 0)
      fracture.entity = fracture.component = 0;
    if (!Glass().Ours(fracture, net::NowUs()))
      return false;
    Runtime::Get().SubmitObject(fracture);
    return true;
  }

  // Another game's break that waited for our V (Objects.reds), replayed
  // now: its echo is not told.
  static void Replaying(Red::EntityID entity, Red::CName name, Red::Vector4 position) {
    proto::Fracture fracture{
        .entity = entity.hash, .component = name.hash, .at = {position.X, position.Y, position.Z}};
    if (fracture.entity == 0 || fracture.component == 0)
      fracture.entity = fracture.component = 0;
    Glass().Replaying(fracture, net::NowUs());
  }

  // A device's fire. Host: our turret turned to a target (kind 1), shot at
  // it (2) or follows nobody (0); the target a shared NPC, a player, a
  // placed entity, else the place alone. Guest: our copy of it locked our
  // own V (3) or lost it (4).
  static void Fire(Red::EntityID entity, std::int32_t kind, std::uint32_t npc, std::uint32_t player,
                   Red::EntityID target, Red::Vector4 position) {
    if (entity.hash == 0 || kind < 0 ||
        kind > static_cast<std::int32_t>(proto::DeviceFireKind::Lost))
      return;
    proto::DeviceFire fire{.entity = entity.hash,
                           .kind = static_cast<proto::DeviceFireKind>(kind),
                           .at = {position.X, position.Y, position.Z}};
    if (npc != 0)
      fire.target = {proto::TargetKind::Npc, npc};
    else if (player != 0)
      fire.target = {proto::TargetKind::Player, player};
    else if (target.hash != 0)
      fire.target = {proto::TargetKind::Entity, target.hash};
    Runtime::Get().SubmitObject(fire);
  }

  // A turret in our V's hands: where it points, whether it fires (1), or
  // that we let go of it (2).
  static void Hands(Red::EntityID entity, Red::Vector4 position, std::int32_t flags) {
    if (entity.hash == 0)
      return;
    Runtime::Get().SubmitObject(
        proto::TurretHands{.entity = entity.hash,
                           .at = {position.X, position.Y, position.Z},
                           .flags = static_cast<std::uint8_t>(flags & proto::kHandsFlags)});
  }

  // A held device no id names (a spawned one): the key of its place, and
  // the place a key names (devices::PlaceKey, PlaceOf; flags 4 with Hands).
  static Red::EntityID PlaceKey(Red::Vector4 position) {
    return Red::EntityID(devices::PlaceKey({position.X, position.Y, position.Z}));
  }
  static Red::Vector4 PlaceOf(Red::EntityID key) {
    const auto at = devices::PlaceOf(key.hash);
    return {at.x, at.y, at.z, 1.f};
  }

  // What the others' games say since the last call: breaks for ours to
  // replay (those not broken here already), a device's fire.
  static Red::DynArray<TandemObjectEvent> TakeEvents() {
    Red::DynArray<TandemObjectEvent> out;
    // Pushes come apart, with when they came (Runtime::TakeUnheardPushes).
    for (const auto &push : Runtime::Get().TakePropPushes())
      TakePush(push);
    for (const auto &message : Runtime::Get().TakeObjects()) {
      if (std::holds_alternative<proto::PropStates>(message) ||
          std::holds_alternative<proto::PropRest>(message) ||
          std::holds_alternative<proto::PropRefused>(message)) {
        // Physics props: kept for Props.reds (TakeProps, PropDrawn).
        TakeProp(message);
      } else if (const auto *fracture = std::get_if<proto::Fracture>(&message)) {
        if (!Glass().Theirs(*fracture, net::NowUs(), StandsWhole(*fracture)))
          continue;
        out.EmplaceBack(TandemObjectEvent{
            .kind = 1,
            .player = fracture->player,
            .entity = Red::EntityID(fracture->entity),
            .name = Red::CName(fracture->component),
            .x = fracture->at.x,
            .y = fracture->at.y,
            .z = fracture->at.z,
            .value = fracture->level,
            .fresh = devices::FreshBreak(fracture->timeUs, Runtime::Get().HostNowUs())});
      } else if (const auto *hands = std::get_if<proto::TurretHands>(&message)) {
        out.EmplaceBack(TandemObjectEvent{.kind = 3,
                                          .player = hands->player,
                                          .entity = Red::EntityID(hands->entity),
                                          .x = hands->at.x,
                                          .y = hands->at.y,
                                          .z = hands->at.z,
                                          .value = hands->flags});
      } else if (const auto *busy = std::get_if<proto::TurretBusy>(&message)) {
        out.EmplaceBack(TandemObjectEvent{
            .kind = 4, .player = busy->holder, .entity = Red::EntityID(busy->entity)});
      } else if (const auto *fire = std::get_if<proto::DeviceFire>(&message)) {
        if (fire->kind == proto::DeviceFireKind::Shot) {
          const auto now = Runtime::Get().HostNowUs();
          if (now > fire->timeUs && now - fire->timeUs > kShotMaxAgeUs) {
            ++g_staleShots;
            continue;
          }
        }
        const auto &target = fire->target;
        out.EmplaceBack(TandemObjectEvent{
            .kind = 2,
            .player = fire->player,
            .entity = Red::EntityID(fire->entity),
            .x = fire->at.x,
            .y = fire->at.y,
            .z = fire->at.z,
            .value = static_cast<std::int32_t>(fire->kind),
            .targetKind = static_cast<std::int32_t>(target.kind),
            .target =
                target.kind == proto::TargetKind::Npc || target.kind == proto::TargetKind::Player
                    ? static_cast<std::uint32_t>(target.id)
                    : 0,
            .targetEntity =
                Red::EntityID(target.kind == proto::TargetKind::Entity ? target.id : 0)});
      }
    }
    return out;
  }

  // A new session (or its end): nothing broken is remembered. What the
  // others said stays queued: a joiner's replay of the session's breaks
  // comes with the welcome, before the scripts see the new session (the net
  // thread empties the queue between sessions, Runtime::ResetSession).
  static void Reset() {
    Glass().Clear();
    Props() = {};
  }

  // ---- physics props (Props.reds, docs/architecture/props.md) ----

  // A prop our game runs moves: its state for this round (PropsRound).
  static void PropMoving(Red::EntityID entity, std::int32_t part, Red::Vector4 position,
                         Red::Quaternion orientation, Red::Vector4 velocity,
                         Red::Quaternion previous, float seconds) {
    if (entity.hash == 0)
      return;
    const auto key = KeyOf(entity, part);
    Props().ours.push_back({.entity = key.first,
                            .part = key.second,
                            .position = VecOf(position),
                            .orientation = QuatOf(orientation),
                            .velocity = VecOf(velocity),
                            .spin = props::SpinOf(QuatOf(previous), QuatOf(orientation), seconds)});
  }

  // The round's states to the others (ten a second): the nearest to our V
  // first, at most a packet's (props::Budget). True: some went.
  static bool PropsRound(Red::Vector4 ours) {
    auto &store = Props();
    if (store.ours.empty())
      return false;
    const std::vector<proto::Vec3> viewers{VecOf(ours)};
    proto::PropStates states{.props = store.budget.Pick(store.ours, viewers)};
    store.ours.clear();
    store.told += states.props.size();
    Runtime::Get().SubmitObject(std::move(states));
    return true;
  }

  // A prop our game runs came to rest: the session's record (ours at once).
  static void PropRested(Red::EntityID entity, std::int32_t part, Red::Vector4 position,
                         Red::Quaternion orientation) {
    if (entity.hash == 0)
      return;
    const auto key = KeyOf(entity, part);
    proto::PropRest rest{.owner = Runtime::Get().You(),
                         .entity = key.first,
                         .part = key.second,
                         .position = VecOf(position),
                         .orientation = QuatOf(orientation)};
    // In the record, and put already: our body lies there (Props.reds Check
    // puts it again only once it streamed out and in).
    props::TellOwnRest(Props().record, Props().placed, rest);
    ++Props().restsTold;
    Runtime::Get().SubmitObject(rest);
  }

  // Our V pushed our instance of a prop another game runs.
  static void PropPushed(Red::EntityID entity, std::int32_t part, Red::Vector4 position,
                         Red::Vector4 velocity) {
    if (entity.hash == 0)
      return;
    const auto key = KeyOf(entity, part);
    ++Props().pushesTold;
    Runtime::Get().SubmitObject(proto::PropPush{.entity = key.first,
                                                .part = key.second,
                                                .position = VecOf(position),
                                                .velocity = VecOf(velocity)});
  }

  // Another V's push on a prop our game runs that ours cannot give: the
  // answer to its game. `broken`: broken in our world (else no such body here).
  static void PropRefuse(Red::EntityID entity, std::int32_t part, std::uint32_t player,
                         bool broken) {
    if (entity.hash == 0 || player == 0)
      return;
    const auto key = KeyOf(entity, part);
    ++Props().refusalsTold;
    Runtime::Get().SubmitObject(proto::PropRefused{.player = player,
                                                   .entity = key.first,
                                                   .part = key.second,
                                                   .reason = broken ? proto::PropRefusal::Broken
                                                                    : proto::PropRefusal::Absent});
  }

  // What the others said of props since the last call.
  static Red::DynArray<TandemPropEvent> TakeProps() {
    Red::DynArray<TandemPropEvent> out;
    for (const auto &event : std::exchange(Props().events, {}))
      out.EmplaceBack(event);
    return out;
  }

  // Where another game's moving prop is drawn now (its states
  // props::kDrawDelayUs in the past); not found once its game has said
  // nothing of it for props::kHoldUs (it went: ours lets it go).
  static TandemPropPose PropDrawn(Red::EntityID entity, std::int32_t part) {
    auto &store = Props();
    const auto it = store.theirs.find(KeyOf(entity, part));
    if (it == store.theirs.end())
      return {};
    const auto now = Runtime::Get().HostNowUs();
    if (now > it->second.track.LastUs() + props::kHoldUs) {
      // Bounded: one entry per prop its game went quiet on, the oldest
      // forgotten first.
      if (store.quieted.size() >= 256)
        store.quieted.erase(std::ranges::min_element(
            store.quieted, {}, [](const auto &entry) { return entry.second; }));
      store.quieted[it->first] = now;
      store.theirs.erase(it);
      return {};
    }
    const auto prop = it->second.track.At(now - std::min(now, props::kDrawDelayUs));
    if (!prop)
      return {};
    return {.found = true,
            .owner = it->second.owner,
            .x = prop->position.x,
            .y = prop->position.y,
            .z = prop->position.z,
            .qi = prop->orientation.i,
            .qj = prop->orientation.j,
            .qk = prop->orientation.k,
            .qr = prop->orientation.r};
  }

  // Another game moves this prop now (ours holds its instance to it). Not
  // once that game has said nothing of it for props::kHoldUs (as
  // PropDrawn): a motion whose rest never came as news (its owner gone, or
  // the record's) left the prop another's for good, our V's touches on it
  // skipped (pass 5, 2026-12-15).
  static bool PropTheirs(Red::EntityID entity, std::int32_t part) {
    auto &store = Props();
    const auto it = store.theirs.find(KeyOf(entity, part));
    if (it == store.theirs.end())
      return false;
    if (Runtime::Get().HostNowUs() > it->second.track.LastUs() + props::kHoldUs) {
      store.theirs.erase(it);
      return false;
    }
    return true;
  }

  // Another game's motion of this prop not taken here (a piece waiting for
  // our fracture): its next state is heard as a new motion (TakeProp).
  static void PropHearAgain(Red::EntityID entity, std::int32_t part) {
    if (const auto it = Props().theirs.find(KeyOf(entity, part)); it != Props().theirs.end())
      it->second.again = true;
  }

  // The record's rests within `radius` of `position` (at most 32): a prop
  // that streamed in where its sector puts it is put where it rests. The
  // rests put farther than `radius` are forgotten (props::Placed).
  static Red::DynArray<TandemPropEvent> PropsAround(Red::Vector4 position, float radius) {
    Red::DynArray<TandemPropEvent> out;
    auto &store = Props();
    store.placed.Keep(VecOf(position), radius);
    for (const auto &rest : store.record.Around(VecOf(position), radius, 32))
      out.EmplaceBack(RestEvent(rest));
    return out;
  }

  // A touch on our instance of a prop another game runs, this tick
  // (props::KickStep): 0 wait, 1 tell its owner, 2 put it back, 3 drop it.
  // `since`: seconds since the tell when told, else since the touch.
  static std::int32_t KickStep(bool told, float moved, float since) {
    const auto us = static_cast<std::uint64_t>(std::clamp(since, 0.f, 3600.f) * 1e6f);
    return static_cast<std::int32_t>(props::KickStep(told, moved, us));
  }

  // One of ours this tick (props::FollowOf): 0 moving, 1 at rest, 2 settled,
  // 3 followed too long. Seconds since it last moved 1 cm, since it last
  // moved 10 cm, since it was first followed.
  static std::int32_t PropFollow(float still, float settling, float followed) {
    const auto us = [](float seconds) {
      return static_cast<std::uint64_t>(std::clamp(seconds, 0.f, 3600.f) * 1e6f);
    };
    return static_cast<std::int32_t>(props::FollowOf(us(still), us(settling), us(followed)));
  }

  // A touch on our instance of a prop another game runs, `since` seconds
  // after our put back of it (props::TouchAfterPutBack): true, told; false,
  // its settling after our put back (our V's own touch is always told).
  static bool TouchAfterPutBack(bool byUs, float since) {
    const auto us = static_cast<std::uint64_t>(std::clamp(since, 0.f, 3600.f) * 1e6f);
    return props::TouchAfterPutBack(byUs, us);
  }

  // Another game's push on a prop ours runs, or one given whose body went
  // before a state of it was told (props::AnswerPush): 0 give it, 1 followed
  // already, 2 refuse it as broken here, 3 refuse it as no body here.
  static std::int32_t PushAnswer(bool body, bool broken, bool gone, bool following, bool full) {
    return static_cast<std::int32_t>(props::AnswerPush(body, broken, gone, following, full));
  }

  // Another game's part of an entity as ours has it (props::PartHereOf, with
  // when our game last saw it break this session, and whether in an earlier
  // one): 0 a body here, 1 wait for our fracture, 2 none here, 3 gone here,
  // 4 break ours again.
  static std::int32_t PartHere(Red::EntityID entity, std::int32_t part, std::int32_t solid,
                               std::int32_t pieces, std::int32_t next, float since, bool rebroke) {
    const auto us = static_cast<std::uint64_t>(std::clamp(since, 0.f, 3600.f) * 1e6f);
    const auto now = net::NowUs();
    const auto at = Glass().BrokeAt(entity.hash);
    const auto broke = !at ? props::kNeverBroke : now > *at ? now - *at : 0;
    const auto uncounted = static_cast<props::Uncounted>(std::clamp(next, 0, 2));
    return static_cast<std::int32_t>(props::PartHereOf(part, solid, pieces, uncounted, us, broke,
                                                       rebroke, Glass().BrokeEarlier(entity.hash)));
  }

  // Whether the record's rest of this prop is to be put on our body, now at
  // `pose` (props::Placed: once, never in a loop).
  static bool PropDue(Red::EntityID entity, std::int32_t part, Red::Vector4 pose) {
    const auto key = KeyOf(entity, part);
    const auto *rest = Props().record.Find(key);
    return rest && Props().placed.Due(key, rest->position, VecOf(pose));
  }

  // A rest put on our body (`rest`: where), or (`gone`) its body not in our
  // world.
  static void PropPut(Red::EntityID entity, std::int32_t part, Red::Vector4 rest, bool gone) {
    const auto key = KeyOf(entity, part);
    if (gone)
      Props().placed.Gone(key);
    else
      Props().placed.Put(key, VecOf(rest));
  }

  // The body's own velocity, set the engine's way (its native setter, which
  // the game's scripts do not declare). False: the setter is not there.
  static bool SetBodyVelocity(Red::Handle<Red::IScriptable> body, Red::Vector4 velocity) {
    return body && engine::SetBodyVelocity(body.instance, velocity);
  }

  // The body asleep where it lies, the engine's way (its native setter,
  // which the game's scripts do not declare); never a kinematic one. False:
  // the setter is not there.
  static bool SetBodySleeping(Red::Handle<Red::IScriptable> body) {
    return body && engine::SetBodySleeping(body.instance);
  }

  // Piece `piece` of a destruction component (an entity's breakable part:
  // the whole before its fracture, its pieces after); null when it has no
  // such piece (or `node props` is off).
  static Red::Handle<Red::IScriptable> PieceBody(Red::Handle<Red::IScriptable> component,
                                                 std::int32_t piece) {
    if (!component || piece < 0 || piece >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return {};
    return engine::PieceBody(component.instance, static_cast<std::uint32_t>(piece));
  }
  // How many pieces a destruction component has now (1, the whole, before
  // its fracture; 0: none, or `node props` off).
  static std::int32_t Pieces(Red::Handle<Red::IScriptable> component) {
    if (!component)
      return 0;
    return static_cast<std::int32_t>(
        std::min<std::uint32_t>(engine::Pieces(component.instance), props::kMaxNodeBodies));
  }

  // ---- world node props (props.md, "World nodes") ----

  // The body of instance `part` of the world node named `node` (its
  // props::NodeId) in our world; null when it is not streamed in (or `node
  // props` is off).
  static Red::Handle<Red::IScriptable> NodeBody(Red::EntityID node, std::int32_t part) {
    if (node.hash == 0 || part < 0)
      return {};
    return engine::NodeBody(node.hash, static_cast<std::uint32_t>(part));
  }

  // The node bodies physics moves within `radius` of `position` (a share of
  // the streamed nodes each call: all within a few tenths of a second).
  static Red::DynArray<TandemPropEvent> NodeTouches(Red::Vector4 position, float radius) {
    Red::DynArray<TandemPropEvent> out;
    for (const auto &body : engine::NodeTouches(position, radius))
      out.EmplaceBack(NodeEvent(4, body));
    return out;
  }

  // (test: props nodes) the node bodies within `radius` of `position`, the
  // nearest 16.
  static Red::DynArray<TandemPropEvent> NodeBodies(Red::Vector4 position, float radius) {
    Red::DynArray<TandemPropEvent> out;
    for (const auto &body : engine::NodeBodiesAround(position, radius, 16))
      out.EmplaceBack(NodeEvent(5, body));
    return out;
  }

  static Red::CString NodePropsReport() { return Red::CString(engine::NodePropsReport().c_str()); }

  // How an instance of a world node stands here: 0 not in our world, 1
  // there (it never breaks), 2 there and whole (destructible), 3 broken.
  static std::int32_t NodeState(Red::EntityID node, std::int32_t part) {
    if (node.hash == 0 || part < 0)
      return 0;
    return static_cast<std::int32_t>(
        engine::NodeStateOf(node.hash, static_cast<std::uint32_t>(part)));
  }

  // Break that instance here the engine's way (its fracture played at
  // `position`). True: it broke now.
  static bool NodeBreak(Red::EntityID node, std::int32_t part, Red::Vector4 position) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    return engine::NodeBreak(node.hash, static_cast<std::uint32_t>(part), position);
  }

  // A world node's instance broke in our game: told as any break (a
  // Fracture of its instance, props::NodePart). True: the others are told
  // (not the echo of a break we replayed, not one told already). It stood
  // whole right before (the scan saw it go, or `props break` broke it
  // whole): one the engine mended since an earlier break broke anew.
  static bool NodeBroke(Red::EntityID node, std::int32_t part, Red::Vector4 position) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    const proto::Fracture fracture{.entity = node.hash,
                                   .component = props::NodePart(static_cast<std::uint8_t>(part)),
                                   .at = {position.X, position.Y, position.Z}};
    if (!Glass().Ours(fracture, net::NowUs(), true))
      return false;
    Runtime::Get().SubmitObject(fracture);
    return true;
  }

  // A world node's body held to another game's word touches nothing (true),
  // or is given back its own collisions (false): made kinematic
  // before, made dynamic after. False: no world node's body by that name
  // (an entity's: nothing to do).
  static bool NodeHold(Red::EntityID node, std::int32_t part, bool held) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    return engine::NodeHold(node.hash, static_cast<std::uint32_t>(part), held);
  }

  // Why the latest NodeHold that returned false did: the step that failed
  // (a prop held colliding names it).
  static Red::CString NodeHoldWhy() { return Red::CString(engine::NodeHoldWhy().c_str()); }

  // A body NodeHold held with no shape, read again once a second at most:
  // 1 its shapes came and are zeroed, -1 they came unread (colliding, why in
  // NodeHoldWhy), 0 nothing done.
  static std::int32_t NodeRecheck(Red::EntityID node, std::int32_t part) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return 0;
    return engine::NodeRecheck(node.hash, static_cast<std::uint32_t>(part));
  }

  // A world node's body given back dynamic sleeps where it was put; never a
  // kinematic one (PhysX sleeps dynamic bodies only). False: no world
  // node's body by that name.
  static bool NodeSleep(Red::EntityID node, std::int32_t part) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    return engine::NodeSleep(node.hash, static_cast<std::uint32_t>(part));
  }

  // A world node's instance takes no damage while held to another game's
  // word or put somewhere by us (true), nor props::kShieldUs after it is
  // let go (false). False: no destructible world node's body by that name.
  static bool NodeShield(Red::EntityID node, std::int32_t part, bool held) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    return engine::NodeShield(node.hash, static_cast<std::uint32_t>(part), held);
  }

  // Wake a world node's instance the engine's way before ours moves it (as
  // our V's touch, which the scan then finds, or for another game's word).
  // False: no world node's body by that name with a hit listener.
  static bool NodeWake(Red::EntityID node, std::int32_t part, bool touch) {
    if (node.hash == 0 || part < 0 || part >= static_cast<std::int32_t>(props::kMaxNodeBodies))
      return false;
    return engine::NodeWake(node.hash, static_cast<std::uint32_t>(part), touch);
  }

  // The engine's fracture notice at this place is an instanced world node's
  // (its wake or its break, told by its name), not a piece of the world.
  static bool NodeAt(Red::Vector4 position) { return engine::NodeNoticeAt(position); }

  // The instance a break's component names, if it is a world node's (-1:
  // a destruction component's name).
  static std::int32_t NodePartOf(Red::CName component) {
    const auto part = props::NodePartOf(component.hash);
    return part ? static_cast<std::int32_t>(*part) : -1;
  }

  // A placed entity's id from its hex (as EntityHex writes it): the tests'
  // commands (props at HEX, test query prop HEX). None: not hex.
  static Red::EntityID EntityFromHex(Red::CString text) {
    std::string_view hex(text.c_str());
    if (hex.starts_with("0x"))
      hex.remove_prefix(2);
    std::uint64_t value = 0;
    if (hex.empty() || hex.size() > 16)
      return Red::EntityID(0ull);
    for (const char c : hex) {
      const int digit = c >= '0' && c <= '9'   ? c - '0'
                        : c >= 'a' && c <= 'f' ? c - 'a' + 10
                        : c >= 'A' && c <= 'F' ? c - 'A' + 10
                                               : -1;
      if (digit < 0)
        return Red::EntityID(0ull);
      value = value * 16 + static_cast<std::uint64_t>(digit);
    }
    return Red::EntityID(value);
  }

  // (tools/game.sh cmd props) one line for the log.
  static Red::CString PropsReport() {
    const auto &store = Props();
    return Red::CString(
        std::format("props: {} state(s) told, {} rest(s) told, {} push(es) told; heard {} "
                    "state(s), {} rest(s) ({} the record had, {} after their motion went "
                    "quiet), {} push(es) ({} stale); {} "
                    "push(es) refused here, {} of ours refused; {} moving here by another game, "
                    "{} in the record",
                    store.told, store.restsTold, store.pushesTold, store.states, store.rests,
                    store.restsKnown, store.restsLate, store.pushes, store.stalePushes,
                    store.refusalsTold, store.refusals, store.theirs.size(), store.record.Size())
            .c_str());
  }

  // (tools/game.sh cmd glass) one line for the log.
  static Red::CString Report() {
    const auto &glass = Glass();
    return Red::CString(std::format("objects: {} break(s) told, {} replayed, {} echo(es) of our "
                                    "replays, {} repeat(s), {} held by our rate; {} stale device "
                                    "shot(s) dropped",
                                    glass.Told(), glass.Replayed(), glass.Echoes(), glass.Repeats(),
                                    glass.Held(), g_staleShots)
                            .c_str());
  }

  // (the parity dump) the session's record of what broke, the same on every
  // game that heard it all: its pieces and their digest.
  static Red::CString Record() {
    const auto record = Runtime::Get().FractureRecord();
    return Red::CString(std::format("record: {} piece(s), digest {:08x}", record >> 32,
                                    static_cast<std::uint32_t>(record))
                            .c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemObjects);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemObjectEvent, "TandemObjectEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(name);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(value);
  RTTI_PROPERTY(targetKind);
  RTTI_PROPERTY(target);
  RTTI_PROPERTY(targetEntity);
  RTTI_PROPERTY(fresh);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPropEvent, "TandemPropEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(part);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(qi);
  RTTI_PROPERTY(qj);
  RTTI_PROPERTY(qk);
  RTTI_PROPERTY(qr);
  RTTI_PROPERTY(vx);
  RTTI_PROPERTY(vy);
  RTTI_PROPERTY(vz);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPropPose, "TandemPropPose", {
  RTTI_PROPERTY(found);
  RTTI_PROPERTY(owner);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(qi);
  RTTI_PROPERTY(qj);
  RTTI_PROPERTY(qk);
  RTTI_PROPERTY(qr);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemObjects, "TandemObjects", {
  RTTI_METHOD(Broke);
  RTTI_METHOD(Replaying);
  RTTI_METHOD(Fire);
  RTTI_METHOD(Hands);
  RTTI_METHOD(PlaceKey);
  RTTI_METHOD(PlaceOf);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(Reset);
  RTTI_METHOD(Report);
  RTTI_METHOD(Record);
  RTTI_METHOD(PropMoving);
  RTTI_METHOD(PropsRound);
  RTTI_METHOD(PropRested);
  RTTI_METHOD(PropPushed);
  RTTI_METHOD(PropRefuse);
  RTTI_METHOD(TakeProps);
  RTTI_METHOD(PropDrawn);
  RTTI_METHOD(PropTheirs);
  RTTI_METHOD(PropHearAgain);
  RTTI_METHOD(PropsAround);
  RTTI_METHOD(PropDue);
  RTTI_METHOD(KickStep);
  RTTI_METHOD(PropFollow);
  RTTI_METHOD(TouchAfterPutBack);
  RTTI_METHOD(PushAnswer);
  RTTI_METHOD(PartHere);
  RTTI_METHOD(PropPut);
  RTTI_METHOD(SetBodyVelocity);
  RTTI_METHOD(SetBodySleeping);
  RTTI_METHOD(PieceBody);
  RTTI_METHOD(Pieces);
  RTTI_METHOD(NodeBody);
  RTTI_METHOD(NodeTouches);
  RTTI_METHOD(NodeBodies);
  RTTI_METHOD(NodePropsReport);
  RTTI_METHOD(NodeState);
  RTTI_METHOD(NodeBreak);
  RTTI_METHOD(NodeBroke);
  RTTI_METHOD(NodePartOf);
  RTTI_METHOD(NodeHold);
  RTTI_METHOD(NodeHoldWhy);
  RTTI_METHOD(NodeRecheck);
  RTTI_METHOD(NodeSleep);
  RTTI_METHOD(NodeShield);
  RTTI_METHOD(NodeWake);
  RTTI_METHOD(NodeAt);
  RTTI_METHOD(EntityFromHex);
  RTTI_METHOD(PropsReport);
});
