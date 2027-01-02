#include "tandem/sim/referee.hpp"

#include "tandem/remote_views.hpp"
#include "tandem/sim/names.hpp"

#include "tandem/combat.hpp"
#include "tandem/comms.hpp"
#include "tandem/consistency.hpp"
#include "tandem/hostworld.hpp"
#include "tandem/optics.hpp"
#include "tandem/regions.hpp"
#include "tandem/trade.hpp"

#include <algorithm>
#include <cmath>
#include <format>
#include <utility>

namespace tandem::sim {
namespace {
namespace p = proto;

template <class... Ts> constexpr bool IsAny(const p::Message &message) {
  return (std::holds_alternative<Ts>(message) || ...);
}

// Who may say each message: every alternative of proto::Message has its
// line here, and a message without one does not compile (SpeakerOf).
template <class M> struct SaidBy;
#define TANDEM_SAID_BY(speaker, ...)                                                               \
  template <> struct SaidBy<p::__VA_ARGS__> {                                                      \
    static constexpr Speaker value = Speaker::speaker;                                             \
  };

// What only the host may say: the session, the story, the world, the
// arbitration (docs/architecture/regions.md, "What stays host-only").
TANDEM_SAID_BY(Host, Welcome)
TANDEM_SAID_BY(Host, Refused)
TANDEM_SAID_BY(Host, Pong)
TANDEM_SAID_BY(Host, Roster)
TANDEM_SAID_BY(Host, World)
TANDEM_SAID_BY(Host, Journal)
TANDEM_SAID_BY(Host, Tracked)
TANDEM_SAID_BY(Host, PhoneCall)
TANDEM_SAID_BY(Host, Subtitle)
TANDEM_SAID_BY(Host, ChoiceHub)
TANDEM_SAID_BY(Host, QuestReward)
TANDEM_SAID_BY(Host, StoryEffect)
// The host past a point of no return: its story's word (story-coop.md).
TANDEM_SAID_BY(Host, NoReturn)
TANDEM_SAID_BY(Host, QuestObjectives)
TANDEM_SAID_BY(Host, StoryProgress)
// The host's save load inside the session: its world's word (consistency.md).
TANDEM_SAID_BY(Host, WorldRewound)
// A player away, its place kept: the session's word (session.md, "Away").
TANDEM_SAID_BY(Host, PlayerAway)
// A guest nothing comes from: only the host can tell (session.md, "Silent").
TANDEM_SAID_BY(Host, PlayerSilent)
// A ledger death's body at rest: the host's, from its owner's CorpsePose.
TANDEM_SAID_BY(Host, DeathPose)
TANDEM_SAID_BY(Host, GameOver)
TANDEM_SAID_BY(Host, Difficulty)
TANDEM_SAID_BY(Host, Digest)
TANDEM_SAID_BY(Host, Regions)
TANDEM_SAID_BY(Host, NpcHandover)
TANDEM_SAID_BY(Host, OwnedDigest)
TANDEM_SAID_BY(Host, DeviceDigest)
TANDEM_SAID_BY(Host, SceneState)
TANDEM_SAID_BY(Host, SceneCast)
TANDEM_SAID_BY(Host, SceneLine)
TANDEM_SAID_BY(Host, ActorPose)
TANDEM_SAID_BY(Host, ActorFrame)
TANDEM_SAID_BY(Host, RigPose)
TANDEM_SAID_BY(Host, RigTracks)
TANDEM_SAID_BY(Host, SceneCamera)
TANDEM_SAID_BY(Host, SceneProp)
TANDEM_SAID_BY(Host, ScenePlace)
TANDEM_SAID_BY(Host, SceneSection)
TANDEM_SAID_BY(Host, SceneGrip)
TANDEM_SAID_BY(Host, SceneLook)
TANDEM_SAID_BY(Host, Rules)
TANDEM_SAID_BY(Host, HostCard)
TANDEM_SAID_BY(Host, SessionLevel)
TANDEM_SAID_BY(Host, TradeCommit)
TANDEM_SAID_BY(Host, TimeSkipResult)
TANDEM_SAID_BY(Host, VehicleUnlock)
TANDEM_SAID_BY(Host, StoryRestrictions)
TANDEM_SAID_BY(Host, WorldPrefabs)
TANDEM_SAID_BY(Host, OpenWorldDone)
TANDEM_SAID_BY(Host, HostWorld)
TANDEM_SAID_BY(Host, HostWorldNodes)
TANDEM_SAID_BY(Host, BreachResult)
// Who holds a turret is the host's to say (devices::TurretHolds).
TANDEM_SAID_BY(Host, TurretBusy)

// What only a guest sends, and the host never passes on: its hello, its
// questions, its answers to the host's call, a V's own level (the host's
// never travels).
TANDEM_SAID_BY(Guest, Hello)
TANDEM_SAID_BY(Guest, Ping)
TANDEM_SAID_BY(Guest, PhoneAction)
TANDEM_SAID_BY(Guest, PhoneReply)
// A gig of a guest's own under way, for the host's player (regions.md).
TANDEM_SAID_BY(Guest, OwnGig)
TANDEM_SAID_BY(Guest, ResyncRequest)
TANDEM_SAID_BY(Guest, DeviceUse)
TANDEM_SAID_BY(Guest, PlayerLevel)

// Either side: a player's word in its own name (SenderOf: the host stamps
// it and relays it), an NPC's or a vehicle's owner's (OwnedBy,
// TrafficOwnedBy), a request to an owner (AsksOwner), or a message with its
// own rule in FromGuest, FromHost or Received (DeviceState, NpcOwner...).
TANDEM_SAID_BY(Either, PlayerState)
TANDEM_SAID_BY(Either, Bye)
TANDEM_SAID_BY(Either, PoseState)
TANDEM_SAID_BY(Either, Appearance)
TANDEM_SAID_BY(Either, Held)
TANDEM_SAID_BY(Either, Shot)
TANDEM_SAID_BY(Either, Seat)
TANDEM_SAID_BY(Either, VehicleState)
TANDEM_SAID_BY(Either, NpcSpawn)
TANDEM_SAID_BY(Either, NpcStates)
TANDEM_SAID_BY(Either, NpcMotion)
TANDEM_SAID_BY(Either, NpcGone)
TANDEM_SAID_BY(Either, NpcHit)
TANDEM_SAID_BY(Either, NpcHealth)
TANDEM_SAID_BY(Either, NpcEffect)
TANDEM_SAID_BY(Either, Pause)
TANDEM_SAID_BY(Either, VehicleRadio)
TANDEM_SAID_BY(Either, PlayerHit)
TANDEM_SAID_BY(Either, NpcAwareness)
TANDEM_SAID_BY(Either, Stealth)
TANDEM_SAID_BY(Either, Noise)
TANDEM_SAID_BY(Either, NpcHack)
TANDEM_SAID_BY(Either, NpcHackState)
TANDEM_SAID_BY(Either, NpcStatus)
TANDEM_SAID_BY(Either, PlayerHack)
TANDEM_SAID_BY(Either, VehicleHack)
TANDEM_SAID_BY(Either, ChoiceCursor)
TANDEM_SAID_BY(Either, StoryState)
TANDEM_SAID_BY(Either, TimeEffect)
TANDEM_SAID_BY(Either, NpcAction)
TANDEM_SAID_BY(Either, NpcActionReply)
TANDEM_SAID_BY(Either, NpcHold)
TANDEM_SAID_BY(Either, NpcCue)
TANDEM_SAID_BY(Either, Regroup)
TANDEM_SAID_BY(Either, RegroupAnswer)
TANDEM_SAID_BY(Either, LinkDecline)
TANDEM_SAID_BY(Either, WorldItem)
TANDEM_SAID_BY(Either, WorldItemTaken)
// What a thing holds: a guest asks with its own copy's, the host says the
// list; a claim, and who took it.
TANDEM_SAID_BY(Either, LootList)
TANDEM_SAID_BY(Either, LootTaken)
TANDEM_SAID_BY(Either, SharedItem)
TANDEM_SAID_BY(Either, Vitals)
TANDEM_SAID_BY(Either, Revive)
TANDEM_SAID_BY(Either, NpcAnims)
TANDEM_SAID_BY(Either, NpcShot)
TANDEM_SAID_BY(Either, NpcStrike)
TANDEM_SAID_BY(Either, NpcWound)
TANDEM_SAID_BY(Either, NpcPoise)
TANDEM_SAID_BY(Either, NpcLevel)
TANDEM_SAID_BY(Either, Defended)
TANDEM_SAID_BY(Either, AreaHit)
TANDEM_SAID_BY(Either, NpcSet)
TANDEM_SAID_BY(Either, Epoch)
TANDEM_SAID_BY(Either, Elsewhere)
TANDEM_SAID_BY(Either, Transit)
TANDEM_SAID_BY(Either, NpcSeat)
TANDEM_SAID_BY(Either, NpcShotAt)
TANDEM_SAID_BY(Either, ShotHit)
TANDEM_SAID_BY(Either, DeviceState)
TANDEM_SAID_BY(Either, DeviceSet)
TANDEM_SAID_BY(Either, NpcOwner)
TANDEM_SAID_BY(Either, NpcHandoverState)
TANDEM_SAID_BY(Either, NpcHandoverDone)
TANDEM_SAID_BY(Either, RegionHold)
TANDEM_SAID_BY(Either, TrafficSpawn)
TANDEM_SAID_BY(Either, TrafficStates)
TANDEM_SAID_BY(Either, TrafficGone)
TANDEM_SAID_BY(Either, TrafficStatus)
TANDEM_SAID_BY(Either, TrafficHit)
TANDEM_SAID_BY(Either, TrafficHack)
TANDEM_SAID_BY(Either, DeviceHack)
TANDEM_SAID_BY(Either, TrafficClaim)
TANDEM_SAID_BY(Either, TrafficSet)
TANDEM_SAID_BY(Either, Heat)
TANDEM_SAID_BY(Either, Crime)
TANDEM_SAID_BY(Either, Presence)
TANDEM_SAID_BY(Either, Cue)
TANDEM_SAID_BY(Either, HitTaken)
TANDEM_SAID_BY(Either, NpcReaction)
TANDEM_SAID_BY(Either, Install)
TANDEM_SAID_BY(Either, Throw)
TANDEM_SAID_BY(Either, ThrowEnd)
TANDEM_SAID_BY(Either, Activity)
TANDEM_SAID_BY(Either, TimeSkip)
TANDEM_SAID_BY(Either, TimeSkipVote)
TANDEM_SAID_BY(Either, Trade)
TANDEM_SAID_BY(Either, TradeOffer)
TANDEM_SAID_BY(Either, CarLend)
TANDEM_SAID_BY(Either, CarPaint)
TANDEM_SAID_BY(Either, OwnCar)
TANDEM_SAID_BY(Either, Degraded)
TANDEM_SAID_BY(Either, Mark)
TANDEM_SAID_BY(Either, Tag)
TANDEM_SAID_BY(Either, Link)
TANDEM_SAID_BY(Either, Waypoint)
// A player's eyes, for those looking through them (remote-views.md).
TANDEM_SAID_BY(Either, OpticsView)
TANDEM_SAID_BY(Either, VehicleDamage)
TANDEM_SAID_BY(Either, VehicleHit)
TANDEM_SAID_BY(Either, VehicleExit)
TANDEM_SAID_BY(Either, VehicleCombat)
TANDEM_SAID_BY(Either, MountedFire)
TANDEM_SAID_BY(Either, GunnerRequest)
TANDEM_SAID_BY(Either, Gunner)
TANDEM_SAID_BY(Either, GunnerAim)
TANDEM_SAID_BY(Either, VehicleBump)
TANDEM_SAID_BY(Either, NpcRam)
TANDEM_SAID_BY(Either, Chase)
TANDEM_SAID_BY(Either, PoseFrame)
TANDEM_SAID_BY(Either, PlayerMotion)
TANDEM_SAID_BY(Either, VehicleMotion)
TANDEM_SAID_BY(Either, NpcScale)
TANDEM_SAID_BY(Either, Breach)
TANDEM_SAID_BY(Either, NpcVendor)
TANDEM_SAID_BY(Either, StatusVisuals)
TANDEM_SAID_BY(Either, ModList)
TANDEM_SAID_BY(Either, Substitutes)
TANDEM_SAID_BY(Host, TrafficOwnership)
TANDEM_SAID_BY(Host, TrafficHandover)
TANDEM_SAID_BY(Either, TrafficHandoverState)
TANDEM_SAID_BY(Either, TrafficHandoverDone)
TANDEM_SAID_BY(Either, QuestInteract)
TANDEM_SAID_BY(Either, Fracture)
TANDEM_SAID_BY(Either, DeviceFire)
TANDEM_SAID_BY(Either, ThrowPath)
// A placed NPC: its owner's word. A death of the ledger: its owner's to the
// host (unstamped), the host's to everyone (stamped): Received.
TANDEM_SAID_BY(Either, NpcPlaced)
TANDEM_SAID_BY(Either, NpcDeath)
TANDEM_SAID_BY(Either, TurretHands)
// A player's story gates: its own word about its own story (stamped).
TANDEM_SAID_BY(Either, StoryGates)
// A street race: a player's word in its own name; what describes the race,
// seats, orders and pays is its starter's alone (CheckValues).
TANDEM_SAID_BY(Either, Race)
// What a proxy cannot do, asked of the NPC's owner (AsksOwner).
TANDEM_SAID_BY(Either, WeakSpotHit)
TANDEM_SAID_BY(Either, HackTraced)
TANDEM_SAID_BY(Either, HackDone)
TANDEM_SAID_BY(Either, TrafficLights)
// An NPC's voice line: its owner's word (OwnedBy), as its reactions.
TANDEM_SAID_BY(Either, NpcVoice)
// A body's rest: its owner's word (the host checks whose, as a wound's).
TANDEM_SAID_BY(Either, CorpsePose)
// A body its owner cannot read: asked by the owner, answered by who shows it,
// once an ask (stamped; Seen).
TANDEM_SAID_BY(Either, CorpseSeen)
// Physics props: the game that runs a prop's area says how it moves and
// rests (stamped: owner); a push is a player's own (stamped: player).
TANDEM_SAID_BY(Either, PropStates)
TANDEM_SAID_BY(Either, PropRest)
TANDEM_SAID_BY(Either, PropPush)
// A push the prop's game cannot give: its answer, to the pusher (stamped:
// owner).
TANDEM_SAID_BY(Either, PropRefused)
// A boss's scripted state: its owner's word (OwnedBy), never ours back.
TANDEM_SAID_BY(Either, BossState)
// An NPC's attitude to each V: its owner's word (OwnedBy), never ours back.
TANDEM_SAID_BY(Either, NpcAttitude)
// An NPC's rarity: its owner's word (OwnedBy), never ours back.
TANDEM_SAID_BY(Either, NpcRarity)
// An NPC's scripted kill of a V: its owner's word, to that V (OwnedBy).
TANDEM_SAID_BY(Either, ScriptedKill)
// Who left an NPC defeated: its owner's word (OwnedBy), never ours back.
TANDEM_SAID_BY(Either, NpcDefeat)
// Listen in (scene-replay.md §14): any game's minor conversation, its
// owner's word (stamped), passed on by the host to the scene's audience.
TANDEM_SAID_BY(Either, ListenScene)
TANDEM_SAID_BY(Either, ListenLine)
TANDEM_SAID_BY(Either, ListenPose)
// Its actors' faces (protocol 36): as their bodies.
TANDEM_SAID_BY(Either, ListenRig)
TANDEM_SAID_BY(Either, ListenTracks)
#undef TANDEM_SAID_BY

// A new message without its SaidBy line above fails here ("incomplete type").
constexpr auto kSaidBy = []<std::size_t... I>(std::index_sequence<I...>) {
  return std::array<Speaker, sizeof...(I)>{
      SaidBy<std::variant_alternative_t<I, p::Message>>::value...};
}(std::make_index_sequence<std::variant_size_v<p::Message>>{});

bool HostOnly(const p::Message &m) { return kSaidBy[m.index()] == Speaker::Host; }
// (Noise goes to every linked player since regions: each owner's NPCs hear it.)
bool GuestOnly(const p::Message &m) { return kSaidBy[m.index()] == Speaker::Guest; }

// What an NPC's owner says about it (the host, or since regions the guest
// whose game runs it): the NPCs it names.
std::vector<p::NpcId> OwnedBy(const p::Message &m) {
  return std::visit(
      [](const auto &x) -> std::vector<p::NpcId> {
        using M = std::decay_t<decltype(x)>;
        if constexpr (std::is_same_v<M, p::NpcSpawn> || std::is_same_v<M, p::NpcGone> ||
                      std::is_same_v<M, p::NpcHealth> || std::is_same_v<M, p::NpcHold> ||
                      std::is_same_v<M, p::NpcSeat> || std::is_same_v<M, p::NpcPoise> ||
                      std::is_same_v<M, p::NpcWound> || std::is_same_v<M, p::NpcHackState> ||
                      std::is_same_v<M, p::NpcStatus> || std::is_same_v<M, p::PlayerHit> ||
                      std::is_same_v<M, p::PlayerHack> || std::is_same_v<M, p::NpcCue> ||
                      std::is_same_v<M, p::NpcShotAt> || std::is_same_v<M, p::NpcActionReply> ||
                      std::is_same_v<M, p::NpcReaction> || std::is_same_v<M, p::NpcVoice> ||
                      std::is_same_v<M, p::NpcScale> || std::is_same_v<M, p::NpcLevel> ||
                      std::is_same_v<M, p::NpcPlaced> || std::is_same_v<M, p::BossState> ||
                      std::is_same_v<M, p::ScriptedKill> || std::is_same_v<M, p::NpcAttitude> ||
                      std::is_same_v<M, p::NpcRarity> || std::is_same_v<M, p::NpcDefeat>)
          return {x.npc};
        else if constexpr (std::is_same_v<M, p::NpcDeath>)
          // Its owner's report names its NPC; the host's word names none.
          return x.npc != 0 ? std::vector<p::NpcId>{x.npc} : std::vector<p::NpcId>{};
        else if constexpr (std::is_same_v<M, p::NpcVendor>)
          // A live vendor is its owner's word; a death names no NPC.
          return x.npc != 0 ? std::vector<p::NpcId>{x.npc} : std::vector<p::NpcId>{};
        else if constexpr (std::is_same_v<M, p::SharedItem>)
          return x.kind == p::kSharedOnCorpse ? std::vector<p::NpcId>{x.npc}
                                              : std::vector<p::NpcId>{};
        else if constexpr (std::is_same_v<M, p::NpcAnims>) {
          std::vector<p::NpcId> ids;
          for (const auto &anim : x.npcs)
            ids.push_back(anim.npc);
          return ids;
        } else
          return {};
      },
      m);
}

// A world vehicle its owner speaks for (traffic.md: the announcer's id is in
// it, a hand-over moves it): what it is, how it stands, that it is gone, its
// damage, whom it chases.
std::optional<p::TrafficId> TrafficOwnedBy(const p::Message &m) {
  if (const auto *spawn = std::get_if<p::TrafficSpawn>(&m))
    return spawn->id;
  if (const auto *status = std::get_if<p::TrafficStatus>(&m))
    return status->id;
  if (const auto *gone = std::get_if<p::TrafficGone>(&m))
    return gone->id;
  if (const auto *chase = std::get_if<p::Chase>(&m))
    return chase->vehicle;
  if (const auto *damage = std::get_if<p::VehicleDamage>(&m);
      damage && p::IsStreetCar(damage->vehicle))
    return p::TrafficOfSeat(damage->vehicle);
  return std::nullopt;
}
std::optional<p::TrafficId> TrafficAsked(const p::Message &m) {
  if (const auto *hit = std::get_if<p::TrafficHit>(&m))
    return hit->id;
  if (const auto *claim = std::get_if<p::TrafficClaim>(&m))
    return claim->id;
  return std::nullopt;
}

// A request to an NPC's owner (through the host, which stamps the sender).
bool AsksOwner(const p::Message &m) {
  return IsAny<p::NpcHit, p::NpcStrike, p::NpcEffect, p::NpcHack, p::NpcAction, p::ShotHit,
               p::Defended, p::WeakSpotHit, p::HackTraced, p::HackDone>(m);
}
p::NpcId NpcOf(const p::Message &m) {
  return std::visit(
      [](const auto &x) -> p::NpcId {
        if constexpr (requires { x.npc; })
          return static_cast<p::NpcId>(x.npc);
        else
          return 0;
      },
      m);
}

// The field of a message a game sends in its own name (nullptr: none).
p::PlayerId *SenderOf(p::Message &message) {
  return std::visit(
      [](auto &m) -> p::PlayerId * {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::AreaHit> || std::is_same_v<M, p::Regroup> ||
                      std::is_same_v<M, p::RegroupAnswer> || std::is_same_v<M, p::LinkDecline> ||
                      std::is_same_v<M, p::NpcHandoverState> ||
                      std::is_same_v<M, p::TrafficHandoverState> || std::is_same_v<M, p::Mark> ||
                      std::is_same_v<M, p::Tag> || std::is_same_v<M, p::TimeSkip> ||
                      std::is_same_v<M, p::TimeSkipVote> || std::is_same_v<M, p::Trade>)
          return &m.from;
        else if constexpr (std::is_same_v<M, p::TrafficLights> ||
                           std::is_same_v<M, p::PropStates> || std::is_same_v<M, p::PropRest> ||
                           std::is_same_v<M, p::PropRefused>)
          return &m.owner;
        else if constexpr (std::is_same_v<M, p::PropPush>)
          return &m.player;
        else if constexpr (std::is_same_v<M, p::WorldItem>)
          return &m.dropper;
        else if constexpr (std::is_same_v<M, p::WorldItemTaken> || std::is_same_v<M, p::LootTaken>)
          return &m.taker;
        else if constexpr (std::is_same_v<M, p::PlayerState> || std::is_same_v<M, p::PoseState> ||
                           std::is_same_v<M, p::Appearance> || std::is_same_v<M, p::Held> ||
                           std::is_same_v<M, p::Shot> || std::is_same_v<M, p::Seat> ||
                           std::is_same_v<M, p::VehicleState> ||
                           std::is_same_v<M, p::VehicleRadio> || std::is_same_v<M, p::Pause> ||
                           std::is_same_v<M, p::Stealth> || std::is_same_v<M, p::TimeEffect> ||
                           std::is_same_v<M, p::Elsewhere> || std::is_same_v<M, p::Transit> ||
                           std::is_same_v<M, p::Vitals> || std::is_same_v<M, p::Revive> ||
                           std::is_same_v<M, p::NpcHit> || std::is_same_v<M, p::NpcEffect> ||
                           std::is_same_v<M, p::NpcHack> || std::is_same_v<M, p::NpcAction> ||
                           std::is_same_v<M, p::NpcStrike> || std::is_same_v<M, p::Noise> ||
                           std::is_same_v<M, p::ShotHit> || std::is_same_v<M, p::VehicleHack> ||
                           std::is_same_v<M, p::SharedItem> || std::is_same_v<M, p::Epoch> ||
                           std::is_same_v<M, p::PhoneAction> || std::is_same_v<M, p::PhoneReply> ||
                           std::is_same_v<M, p::ChoiceCursor> || std::is_same_v<M, p::StoryState> ||
                           std::is_same_v<M, p::RegionHold> || std::is_same_v<M, p::DeviceUse> ||
                           std::is_same_v<M, p::Heat> || std::is_same_v<M, p::Presence> ||
                           std::is_same_v<M, p::Cue> || std::is_same_v<M, p::TrafficHit> ||
                           std::is_same_v<M, p::HitTaken> || std::is_same_v<M, p::TrafficHack> ||
                           std::is_same_v<M, p::TrafficClaim> || std::is_same_v<M, p::PoseFrame> ||
                           std::is_same_v<M, p::PlayerMotion> ||
                           std::is_same_v<M, p::VehicleMotion> || std::is_same_v<M, p::Throw> ||
                           std::is_same_v<M, p::ThrowEnd> || std::is_same_v<M, p::Activity> ||
                           std::is_same_v<M, p::CarLend> || std::is_same_v<M, p::CarPaint> ||
                           std::is_same_v<M, p::OwnCar> || std::is_same_v<M, p::Degraded> ||
                           std::is_same_v<M, p::Link> || std::is_same_v<M, p::Waypoint> ||
                           std::is_same_v<M, p::Defended> || std::is_same_v<M, p::TradeOffer> ||
                           std::is_same_v<M, p::Breach> || std::is_same_v<M, p::StatusVisuals> ||
                           std::is_same_v<M, p::QuestInteract> || std::is_same_v<M, p::Fracture> ||
                           std::is_same_v<M, p::DeviceFire> || std::is_same_v<M, p::ThrowPath> ||
                           std::is_same_v<M, p::TurretHands> || std::is_same_v<M, p::Race> ||
                           std::is_same_v<M, p::StoryGates> || std::is_same_v<M, p::OwnGig> ||
                           std::is_same_v<M, p::WeakSpotHit> || std::is_same_v<M, p::HackTraced> ||
                           std::is_same_v<M, p::HackDone> || std::is_same_v<M, p::CorpseSeen> ||
                           std::is_same_v<M, p::DeviceHack> || std::is_same_v<M, p::ListenScene> ||
                           std::is_same_v<M, p::ListenLine> || std::is_same_v<M, p::ListenPose> ||
                           std::is_same_v<M, p::ListenRig> || std::is_same_v<M, p::ListenTracks>)
          return &m.player;
        else
          return nullptr;
      },
      message);
}

bool Finite(const p::Vec3 &v) {
  return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}
bool Finite(const p::Quat &q) {
  return std::isfinite(q.i) && std::isfinite(q.j) && std::isfinite(q.k) && std::isfinite(q.r);
}

// A sequence number that is not newer than the last (wrapping).
bool NotNewer(std::uint32_t seq, std::uint32_t last) {
  return static_cast<std::int32_t>(seq - last) <= 0;
}

bool Fires(const p::Shot &shot) {
  return shot.effect == 15 || shot.effect == 16 || shot.effect == 17 || shot.effect >= 200;
}

constexpr std::uint64_t kAgainUs = 10'000'000; // a rate finding repeats this seldom
// A turret claim of ours unrefused this long is ours: the host passes no
// other player's hands on it while we keep saying ours. At least a reliable
// message's lag (Limits::reliableLagUs): the host's refusal, TurretBusy, may
// come that late on a lossy link while its hands, on the State channel, do
// not (a chaos guest's claim, refused 2.2 s late, 2026-12-20).
constexpr std::uint64_t kTurretOursUs = 1'500'000;
constexpr std::uint64_t kTurretQuietUs = 500'000;
// A trace's end may come this long after its PlayerHack: its upload alone
// is 60 s on 2.50 (60.01 s from the hack to its end in game, past a 60 s
// window: hacks-trace-squad 2026-12-01), plus the link both ways.
constexpr std::uint64_t kTraceEndUs = 90'000'000;
// Two owners' twins of one placed entity, linked: the lower-ranked one's
// gives way within this (merged 0.3 s after its proxy came, 0.34 s after the
// link in game: soak-guest 2026-12-02; the proxy's spawn and the NpcGone
// back on the link's way).
constexpr std::uint64_t kTwinMergeUs = 3'000'000;
// One post: each world's own copy of a placed person stands a step from the
// next one's, and an entry's several people further apart than this (metres).
constexpr float kSamePost = 1.f;

// A car driven remotely is its driver's own (Seat's slot tandemRemote).
bool RemoteSeatOfAnother(const p::Seat &seat) {
  static const auto slot = sim::CName(remote_views::kRemoteSlot);
  return seat.vehicle != 0 && seat.seat == slot && seat.owner != seat.player;
}
constexpr p::PlayerId kTakenByUnknown = 0xFFFFFFFF;
} // namespace

Speaker SpeakerOf(std::size_t index) { return kSaidBy.at(index); }

const char *MessageName(std::size_t index) { return p::NameOfKind(index); }

std::string Finding::Line() const {
  return std::format("{}: [{}] {}", hint ? "referee-hint" : "referee", rule, text);
}

Referee::Referee(bool host, Options options)
    : m_host(host), m_options(options), m_received(std::variant_size_v<p::Message>),
      m_sent(std::variant_size_v<p::Message>) {
  if (host) {
    m_self = m_hostPlayer = 1;
    m_players = m_everPlayers = {1};
    m_welcomed = true;
  }
}

void Referee::Attach(Endpoint &endpoint) {
  m_endpoint = &endpoint;
  const auto us = [](std::chrono::milliseconds ms) {
    return static_cast<std::uint64_t>(ms.count()) * 1000;
  };
  const auto &timing = endpoint.Timings();
  m_options.limits.digestGraceUs =
      2 * us(timing.digest) + 2 * us(timing.resyncCooldown) + 4'000'000;
  m_options.limits.digestSilenceUs = 6 * us(timing.digest) + 2'000'000;
  // Digests at the endpoint's own pace (tests shorten it), with room.
  if (timing.digest.count() > 0) {
    m_options.limits.digestHz =
        std::max(m_options.limits.digestHz, 2.f * 1e6f / static_cast<float>(us(timing.digest)));
    // A guest asks at most once per digest it hears (consistency::Checker,
    // each domain once per cooldown): its requests follow the digests' pace,
    // with the same room. 6 in 10 s at the game's 3 s.
    m_options.limits.resyncsPer10s =
        std::max(m_options.limits.resyncsPer10s,
                 static_cast<std::uint32_t>(2 * 10'000'000 / us(timing.digest)));
  }
  // A guest that vanished owes nothing once the host has noticed it is gone.
  m_options.limits.epochAckUs =
      std::max(m_options.limits.epochAckUs, us(timing.timeout) + 2'000'000);
  m_options.limits.reliableLagUs = std::max(m_options.limits.reliableLagUs, us(timing.timeout));
  endpoint.SetWireTap(
      [this, &endpoint](Endpoint::Wire wire, p::PlayerId peer, const p::Message &message) {
        // (A watcher's clock: no reading of the endpoint's, golden traces.)
        const auto now = net::PeekNowUs();
        if (wire == Endpoint::Wire::Out) {
          Sent(peer, message, now);
        } else if (!m_host && std::holds_alternative<p::Digest>(message)) {
          const auto ours = endpoint.LocalDigest();
          Received(peer, message, now, endpoint.PeekHostNowUs(), &ours);
        } else {
          Received(peer, message, now, endpoint.PeekHostNowUs());
        }
        if (m_onJournal)
          if (auto line = JournalLine(wire == Endpoint::Wire::Out, peer, message); !line.empty())
            m_onJournal(line);
      });
}

std::string Describe(const p::Message &message,
                     const std::function<std::string(p::NpcId)> &npcBelief,
                     const std::function<std::string(p::TrafficId)> &carBelief) {
  const auto ids = [](const auto &list) {
    std::string text;
    for (const auto id : list)
      text += std::format(" {:#x}", id);
    return text;
  };
  const auto npc = [&](p::NpcId id) {
    return npcBelief ? npcBelief(id) : std::format(" npc {}", id);
  };
  const auto car = [&](p::TrafficId id) {
    return carBelief ? carBelief(id) : std::format(" car {:#x}", id);
  };
  return std::visit(
      [&](const auto &m) -> std::string {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::Welcome>)
          return std::format("Welcome you {} host {}", m.you, m.host);
        else if constexpr (std::is_same_v<M, p::Roster>) {
          std::string players;
          for (const auto &player : m.players)
            players += std::format(" {}", player.id);
          return "Roster" + players;
        } else if constexpr (std::is_same_v<M, p::Bye>)
          return "Bye";
        else if constexpr (std::is_same_v<M, p::Epoch>)
          return std::format("Epoch player {} epoch {} seen-host {} reason {} first-seq {}",
                             m.player, m.epoch, m.seenHost, m.reason, m.firstNpcSeq);
        else if constexpr (std::is_same_v<M, p::Regions>) {
          std::string pairs;
          for (std::size_t i = 0; i + 1 < m.pairs.size(); i += 2)
            pairs += std::format(" {}-{}", m.pairs[i], m.pairs[i + 1]);
          return std::format("Regions rev {}{}", m.revision, pairs);
        } else if constexpr (std::is_same_v<M, p::RegionHold>)
          return std::format("RegionHold player {} {}", m.player, m.held ? "held" : "free");
        else if constexpr (std::is_same_v<M, p::OwnGig>)
          return std::format("OwnGig player {} quest {} {}", m.player, m.quest,
                             m.goesOn ? "goes on" : "waits");
        else if constexpr (std::is_same_v<M, p::ResyncRequest>)
          return std::format("ResyncRequest domains {:#x}", m.domains);
        else if constexpr (std::is_same_v<M, p::OwnedDigest>)
          return std::format("OwnedDigest seq {} npcs {:#x} count {}", m.seq, m.npcs, m.count);
        else if constexpr (std::is_same_v<M, p::Seat>)
          return std::format("Seat player {} rev {} vehicle {:#x} seat {:#x} owner {}", m.player,
                             m.revision, m.vehicle, m.seat, m.owner);
        else if constexpr (std::is_same_v<M, p::NpcSpawn>)
          return std::format("NpcSpawn{}", npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcGone>)
          return std::format("NpcGone reason {} killer {}{}", m.reason, m.killer, npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcOwner>)
          return std::format("NpcOwner owner {} flags {:#x}{}", m.owner, m.flags, npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcHandover>)
          return std::format("NpcHandover to {}{}", m.to, npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcHandoverState>)
          return std::format("NpcHandoverState from {} to {} flags {:#x}{}", m.from, m.to, m.flags,
                             npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcHandoverDone>)
          return std::format("NpcHandoverDone {}{}", m.accepted ? "accepted" : "refused",
                             npc(m.npc));
        else if constexpr (std::is_same_v<M, p::NpcSet>)
          return std::format("NpcSet{}", ids(m.npcs));
        else if constexpr (std::is_same_v<M, p::NpcReaction>)
          return std::format("NpcReaction by {} type {}{}", m.by, m.type, npc(m.npc));
        else if constexpr (std::is_same_v<M, p::TrafficSpawn>)
          return std::format("TrafficSpawn{}", car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficGone>)
          return std::format("TrafficGone reason {} player {}{}", m.reason, m.player, car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficOwnership>)
          return std::format("TrafficOwnership owner {}{}", m.owner, car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficHandover>)
          return std::format("TrafficHandover to {}{}", m.to, car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficHandoverState>)
          return std::format("TrafficHandoverState from {} to {} handover {:#x}{}", m.from, m.to,
                             m.handover, car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficHandoverDone>)
          return std::format("TrafficHandoverDone {}{}", m.accepted ? "accepted" : "refused",
                             car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficClaim>)
          return std::format("TrafficClaim player {}{}", m.player, car(m.id));
        else if constexpr (std::is_same_v<M, p::TrafficSet>)
          return std::format("TrafficSet{}", ids(m.ids));
        else
          return {};
      },
      message);
}

std::string Referee::JournalLine(bool sent, p::PlayerId peer, const p::Message &message) const {
  // What we believe of an NPC, of a vehicle, after the message.
  const auto what = Describe(
      message,
      [&](p::NpcId id) {
        const auto known = m_npcs.find(id);
        const auto shown = known == m_npcs.end() ? std::string{"unknown"}
                           : known->second.live  ? std::string{"shown"}
                                                 : std::format("gone {}", known->second.goneReason);
        return std::format(" | npc {}: player {}'s, {}", id, OwnerOf(id), shown);
      },
      [&](p::TrafficId id) {
        return std::format(" | car {:#x}: player {}'s", id, CarOwnerOf(id));
      });
  if (what.empty())
    return what;
  return std::format("wire {} {} {}", sent ? "to" : "from", peer, what);
}

void Referee::Tick() { Tick(net::PeekNowUs()); }

void Referee::Add(std::string rule, std::string text, bool hint) {
  ++(hint ? m_hints : m_violations);
  if (m_onFinding)
    m_onFinding({rule, text, hint, m_nowUs});
  // The first few of each rule are told; the rest are only counted.
  if (++m_counts[rule] <= 12)
    m_new.push_back({std::move(rule), std::move(text), hint, m_nowUs});
}

std::vector<Finding> Referee::Take() { return std::exchange(m_new, {}); }

void Referee::Forget(p::PlayerId player) {
  m_lives.erase(player);
  m_wasDownUs.erase(player);
  m_time.erase(player);
  m_seats.erase(player);
  m_epochs.erase(player);
  m_epochOwed.erase(player);
  std::erase_if(m_seqs, [&](const auto &entry) { return entry.first.second == player; });
  std::erase_if(m_revisions, [&](const auto &entry) { return entry.first.second == player; });
  std::erase_if(m_rates, [&](const auto &entry) { return entry.first.second == player; });
  std::erase_if(m_revives, [&](const auto &entry) {
    return entry.first.first == player || entry.first.second == player;
  });
  std::erase_if(m_dropTokens, [&](const auto &entry) { return entry.first == player; });
  std::erase_if(m_resyncs, [&](const auto &entry) { return entry.first.first == player; });
  std::erase_if(m_turretRefusals, [&](const auto &entry) { return entry.first.first == player; });
  // Its listen-in scene was its old game's (a fresh one casts its own).
  m_listen.erase(player);
  std::erase_if(m_listenEarly, [&](const auto &entry) { return entry.first.first == player; });
  std::erase_if(m_unknownNpcEarly, [&](const auto &entry) { return entry.second.from == player; });
}

void Referee::NeedAlive(p::NpcId npc, const char *what) {
  const auto known = m_npcs.find(npc);
  if (known != m_npcs.end() && known->second.dead && known->second.goneReason == p::kGoneDead)
    Add("authority.dead-npc-acts",
        std::format("{} names npc {}, which its owner said dead", what, npc));
}

void Referee::NeedNpc(p::NpcId npc, const char *what) {
  if (m_npcs.contains(npc))
    return;
  // An unreliable word (a twitch) may overtake its NPC's spawn, on another
  // channel, and the spawn (reliable) may be lost and resent: told only if
  // no spawn names it within a reliable message's lag while its sender goes
  // on talking (Tick).
  if (m_lossy) {
    m_unknownNpcEarly.try_emplace(npc, NpcEarly{std::string(what), m_nowUs, m_from});
    return;
  }
  Add("ids.unknown-npc", std::format("{} names npc {}, which the host never announced", what, npc));
}

void Referee::NeedShown(p::NpcId npc, const char *what) {
  // Out of our view (it went "away": a link broke, its region's edge, a
  // resync's set), and not back: its owner's word on it is for the games
  // that show it (regions.md, "What travels where").
  const auto known = m_npcs.find(npc);
  if (known == m_npcs.end() || known->second.live || known->second.dead ||
      known->second.goneReason != p::kGoneAway ||
      m_nowUs - known->second.goneUs < m_options.limits.notSharedGraceUs)
    return;
  const auto told =
      std::format("{} names npc {}, which the host no longer shares with us ({:.1f} "
                  "s ago)",
                  what, npc, static_cast<double>(m_nowUs - known->second.goneUs) / 1e6);
  // An unreliable word (a twitch) may overtake the reliable spawn that
  // shows it to us again, on another channel: told only if none comes
  // within 2 s (Tick), as an unknown NPC's (sim-fuzz --players 4, seed 5019:
  // our own NPC, gone with our world as it was rebuilt, inherited by the
  // host, whose twitches crossed its spawn to us on chaos's lossy link).
  if (m_lossy) {
    m_notShownEarly.try_emplace(npc, told, m_nowUs);
    return;
  }
  Add("authority.not-shared", told);
}

void Referee::NeedPresent(p::PlayerId player, const char *what) {
  if (player != p::kNoPlayer && m_leftUs.contains(player) &&
      (!m_players.contains(player) || m_away.contains(player)))
    Add("stuck.after-leave", std::format("{} of player {}, who {} the session", what, player,
                                         m_away.contains(player) ? "is away from" : "left"));
}

// A player gone from the roster, or away (PlayerAway): what its game said
// is over, and a game that comes back counts its words afresh.
void Referee::ForgetGone(p::PlayerId player) {
  m_leftUs[player] = m_nowUs;
  // Down as it went: a revive another game started while it lay
  // there crosses the word that it left (sim-fuzz party seed
  // 7019: player 2 down, vanished and timed out; player 3's
  // revive came 0.8 s after, on a lossy link).
  if (const auto life = m_lives.find(player);
      life != m_lives.end() && life->second.life == p::Life::Down)
    m_wasDownUs[player] = m_nowUs;
  m_lives.erase(player);
  std::erase_if(m_revives, [&](const auto &entry) { return entry.first.second == player; });
  m_seats.erase(player);
  m_epochOwed.erase(player);
  // Its listen-in scene went with it (a body whose cast it never
  // got out: nothing more will come).
  m_listen.erase(player);
  std::erase_if(m_listenEarly, [&](const auto &entry) { return entry.first.first == player; });
  std::erase_if(m_unknownNpcEarly, [&](const auto &entry) { return entry.second.from == player; });
  // A game that comes back counts its words from 1 again, and
  // its streams (a chaos guest back under its old id whose last
  // run sent one Cue: "Cue 1 after 1", sim-fuzz --players 3,
  // seed 603047).
  std::erase_if(m_revisions, [&](const auto &entry) { return entry.first.second == player; });
  std::erase_if(m_seqs, [&](const auto &entry) { return entry.first.second == player; });
}

void Referee::NeedPlayer(p::PlayerId player, const char *what) {
  if (player == p::kNoPlayer || m_everPlayers.contains(player))
    return;
  // (Ids are given in turn: one under ours was in the session before us, and
  // its last words may cross its leave and our join. sim-fuzz --mix, seed
  // 105644: a turret fired by a player who left as we came.)
  if (!m_host && m_welcomed && player < m_self && m_nowUs - m_welcomedUs < LagUs())
    return;
  // A joiner's first unreliable words (a Cue, its conversation's poses) may
  // overtake the roster that brings it, on another channel: told only if no
  // roster names it within 2 s (Tick). sim-fuzz --players 4, 2026-12-13.
  if (m_lossy) {
    m_unknownEarly.try_emplace(player, std::string(what), m_nowUs);
    return;
  }
  Add("ids.unknown-player",
      std::format("{} names player {}, who was never in the session", what, player));
}

p::PlayerId Referee::OwnerOf(p::NpcId npc) const {
  const auto it = m_owners.find(npc);
  return it == m_owners.end() ? regions::Announcer(npc) : it->second;
}

bool Referee::CarRanBy(p::TrafficId car, p::PlayerId player, std::uint64_t withinUs) const {
  const auto was = m_carWas.find(car);
  if (was == m_carWas.end())
    return false;
  const auto at = was->second.find(player);
  return at != was->second.end() && m_nowUs - at->second < withinUs;
}

bool Referee::NpcRanBy(p::NpcId npc, p::PlayerId player, std::uint64_t withinUs) const {
  const auto was = m_npcWas.find(npc);
  if (was == m_npcWas.end())
    return false;
  const auto at = was->second.find(player);
  return at != was->second.end() && m_nowUs - at->second < withinUs;
}

std::uint64_t Referee::CrossingUs() const {
  // The State channel's words are never sent again: a link's delay. A
  // reliable one sent before its sender heard of a move may come as late as
  // its resends allow (CheckValues' reliable lag).
  return m_lossy ? 3'000'000 : std::max<std::uint64_t>(3'000'000, LagUs());
}

// A cut link (Referee::Cut): this many states over this long at least, no gap
// among them longer than this, then a gap longer than this.
constexpr std::uint32_t kSteady = 5;
constexpr std::uint64_t kCutUs = 1'000'000;

bool Referee::SpokeSteadily(p::PlayerId from) const {
  const auto steady = m_steady.find(from);
  const auto heard = m_heardUs.find(from);
  return steady != m_steady.end() && heard != m_heardUs.end() && steady->second.states >= kSteady &&
         heard->second >= steady->second.sinceUs + kCutUs;
}

// What a player said while its link passed nothing comes after it, resent, and
// the host passes it on: as late as a reliable word may come, and the cut on
// top. Only for as long after the cut as those resends take; in a session
// where no link was cut, nothing (sim-fuzz seeds 10219, 20077, 20413).
std::uint64_t Referee::CutUs(std::uint64_t agoUs) const {
  std::uint64_t cut = 0;
  for (const auto &[player, last] : m_cuts)
    if (m_nowUs - last.overUs <= agoUs)
      cut = std::max(cut, last.lastedUs);
  // (What a cut held up comes within a reliable word's lag of its end: a view
  // we had stopped looking through, 3.005 s after it. sim-fuzz --mix, seed
  // 110685.)
  if (m_toldCutSinceUs && *m_toldCutSinceUs < m_nowUs)
    cut = std::max(cut, m_nowUs - *m_toldCutSinceUs);
  else if (m_toldCut &&
           m_nowUs <= m_toldCut->overUs + std::max(agoUs, m_options.limits.reliableLagUs))
    cut = std::max(cut, m_toldCut->lastedUs);
  // One that goes on now: what is owed since is not late yet.
  for (const auto &[player, heardUs] : m_heardUs)
    if (heardUs <= m_nowUs && SpokeSteadily(player))
      if (const auto quiet = m_nowUs - heardUs;
          quiet > kCutUs && quiet <= m_options.limits.reliableLagUs + kCutUs)
        cut = std::max(cut, quiet);
  return cut;
}

void Referee::NoteCut(bool cut, std::uint64_t nowUs) {
  if (cut) {
    m_toldCutSinceUs = nowUs;
  } else if (m_toldCutSinceUs) {
    m_toldCut = {.lastedUs = nowUs - *m_toldCutSinceUs, .overUs = nowUs};
    m_toldCutSinceUs.reset();
  }
}

// How late a reliable word may be.
std::uint64_t Referee::LagUs() const { return m_options.limits.reliableLagUs + CutUs(); }

p::PlayerId Referee::CarOwnerOf(p::TrafficId car) const {
  const auto it = m_carOwners.find(car);
  return it == m_carOwners.end() ? p::TrafficOwner(car) : it->second;
}

void Referee::Sent(p::PlayerId to, const p::Message &message, std::uint64_t nowUs) {
  m_nowUs = nowUs;
  m_lossy = false;
  ++m_sent[message.index()];
  // Our goodbye: what still comes on this connection is moot.
  if (std::holds_alternative<p::Bye>(message))
    m_left = true;
  if (const auto *welcome = std::get_if<p::Welcome>(&message)) {
    // A player joins, or is back from a crash under its old id: a fresh game.
    // Down as it went, it is up now by the host's word (sent next): a
    // revive another game started before hearing it crosses that word
    // (sim-fuzz --players 4, seed 7019: authority.revive-not-down).
    const auto life = m_lives.find(welcome->you);
    const auto was = m_wasDownUs.find(welcome->you);
    const bool wasDown = (life != m_lives.end() && life->second.life == p::Life::Down) ||
                         (was != m_wasDownUs.end() && nowUs - was->second <= LagUs());
    Forget(welcome->you);
    if (wasDown)
      m_wasDownUs[welcome->you] = nowUs;
    m_everPlayers.insert(welcome->you);
    return;
  }
  if (const auto *epoch = std::get_if<p::Epoch>(&message)) {
    // A host also passes the guests' own on: only ours is our world's.
    if (m_host && epoch->player != m_self)
      return;
    m_ourEpoch = epoch->epoch;
    // Our world was rebuilt: every guest owes us its word that it saw it.
    if (m_host && to == p::kNoPlayer && epoch->reason != p::kEpochJoin)
      for (const auto player : m_players)
        if (player != m_self)
          m_epochOwed[player] = {nowUs};
    return;
  }
  if (const auto *busy = std::get_if<p::TurretBusy>(&message); busy && m_host) {
    // Host: a guest's claim on a turret another holds, refused. Its game
    // lets go once it hears; refused again and again (once a second while
    // it claims) past a reliable message's lag, it never did. (The refusal
    // is reliable: a guest on a bad link heard one 2.8 s after it was sent
    // and claimed till then, seed 6019, 2026-12-21.)
    auto &run = m_turretRefusals[{to, busy->entity}];
    if (run.count == 0 || nowUs > run.lastUs + 1'500'000) {
      run = TurretRefusals{.firstUs = nowUs, .lastUs = nowUs, .count = 1};
    } else {
      run.lastUs = nowUs;
      if (++run.count >= 3 && !run.reported && nowUs - run.firstUs > LagUs()) {
        run.reported = true;
        Add("authority.turret-taken",
            std::format("player {} kept claiming turret {:x} for {:.1f} s after we refused it "
                        "(player {} holds it): its game did not let go",
                        to, busy->entity, static_cast<double>(nowUs - run.firstUs) / 1e6,
                        busy->holder));
      }
    }
  }
  if (const auto *seen = std::get_if<p::CorpseSeen>(&message); seen && seen->bodies.empty())
    m_restAsked[seen->npc].clear();
  if (m_host) {
    // What a guest's game may answer: an NPC's attack on its V (blocked or
    // parried), its trace (run to its end), a trade's commit (applied).
    if (const auto *hit = std::get_if<p::PlayerHit>(&message); hit && hit->npc != 0)
      m_attacks[{hit->npc, hit->player}] = nowUs;
    else if (const auto *shot = std::get_if<p::NpcShotAt>(&message))
      m_attacks[{shot->npc, shot->player}] = nowUs;
    else if (const auto *hack = std::get_if<p::PlayerHack>(&message)) {
      m_hacks[{hack->npc, hack->player}] = nowUs;
      if (hack->flags & p::kPlayerHackReveal)
        m_traces[{hack->npc, hack->player}] = nowUs;
    } else if (const auto *commit = std::get_if<p::TradeCommit>(&message))
      m_commits.insert({to, commit->id});
  } else {
    // Our trades and time skips: the host's word on them answers ours.
    if (const auto *trade = std::get_if<p::Trade>(&message))
      m_trades.insert(trade->id);
    else if (const auto *offer = std::get_if<p::TradeOffer>(&message))
      m_trades.insert(offer->id);
    else if (const auto *skip = std::get_if<p::TimeSkip>(&message))
      m_skipsAsked.insert(skip->request);
    else if (const auto *link = std::get_if<p::Link>(&message))
      m_links[m_self] = {*link, nowUs};
    else if (const auto *busy = std::get_if<p::Activity>(&message)) {
      auto mine = *busy;
      mine.player = m_self;
      if (const auto at = optics::TargetOf(mine); at != m_looksAt) {
        m_looksAt = at;
        m_looksAtUs = nowUs;
      }
    }
  }
  if (!m_host) {
    // Our claims on turrets: the host may refuse them. Unrefused, a held
    // one is ours while we keep saying it.
    if (const auto *hands = std::get_if<p::TurretHands>(&message)) {
      if (hands->flags & p::kHandsLetGo) {
        m_turretsHeld.erase(hands->entity);
      } else {
        m_turretsClaimed.insert(hands->entity);
        auto &held = m_turretsHeld[hands->entity];
        if (held.lastUs == 0 || nowUs - held.lastUs > 1'000'000)
          held.firstUs = nowUs;
        held.lastUs = nowUs;
      }
    }
    // Our breach: the host answers it (unless the minigame was lost).
    if (const auto *breach = std::get_if<p::Breach>(&message);
        breach && !(breach->flags & p::kBreachFailed))
      ++m_breachesAsked[{breach->entity, breach->cls, breach->npc}];
    if (const auto *action = std::get_if<p::NpcAction>(&message)) {
      const std::pair key{action->npc, action->kind};
      ++m_asked[key];
      const bool needsLife = action->kind == p::NpcActionKind::Grab ||
                             action->kind == p::NpcActionKind::Takedown ||
                             action->kind == p::NpcActionKind::Knockout;
      if (const auto it = m_npcs.find(action->npc); needsLife && it != m_npcs.end() &&
                                                    it->second.dead &&
                                                    nowUs - it->second.goneUs > 1'000'000)
        m_askedOnDead.insert(key);
    } else if (const auto *taken = std::get_if<p::WorldItemTaken>(&message)) {
      m_claimed.insert({taken->id, taken->stack});
    } else if (const auto *loot = std::get_if<p::LootTaken>(&message)) {
      ++m_lootClaimed[{loot->what, loot->item.record, loot->item.seed}];
    } else if (const auto *hack = std::get_if<p::NpcHack>(&message)) {
      m_uploads.insert({hack->npc, hack->action});
    } else if (const auto *ping = std::get_if<p::Ping>(&message)) {
      m_pings.push_back(ping->sentUs);
      if (m_pings.size() > 64)
        m_pings.pop_front();
    } else if (const auto *strike = std::get_if<p::NpcStrike>(&message)) {
      ++m_hitsAndDrops[strike->npc].first;
    } else if (const auto *hit = std::get_if<p::NpcHit>(&message)) {
      ++m_hitsAndDrops[hit->npc].first;
    }
  }
  Note(message, true);
}

void Referee::Received(p::PlayerId from, const p::Message &message, std::uint64_t nowUs,
                       std::uint64_t hostUs, const p::Digest *ours) {
  m_nowUs = nowUs;
  m_lossy = p::ChannelOf(message) == p::Channel::State;
  m_from = from;
  m_hostNowUs = hostUs;
  ++m_received[message.index()];
  // Its link was cut: it spoke steadily, then nothing came for over a second.
  // (Longer than the timeout is no cut: it had left.)
  if (const auto heard = m_heardUs.find(from);
      heard != m_heardUs.end() && nowUs > heard->second + kCutUs) {
    if (SpokeSteadily(from) && nowUs - heard->second <= m_options.limits.reliableLagUs + kCutUs)
      m_cuts[from] = {.lastedUs = nowUs - heard->second, .overUs = nowUs};
    m_steady.erase(from);
  }
  if (m_lossy && ++m_steady[from].states == 1)
    m_steady[from].sinceUs = nowUs;
  // Another guest's, as the host says it: silent for 3 s by then (Timing).
  if (const auto *silent = std::get_if<p::PlayerSilent>(&message); silent && !m_host) {
    if (silent->silent)
      m_silentUs[silent->player] = nowUs;
    else if (const auto since = m_silentUs.find(silent->player); since != m_silentUs.end()) {
      m_cuts[silent->player] = {.lastedUs = nowUs - since->second + 3'000'000, .overUs = nowUs};
      m_silentUs.erase(since);
    }
  }
  m_heardUs[from] = nowUs;
  if (m_left)
    return;
  const auto bytes = p::Encode(message);
  const char *name = p::NameOf(message);
  // What a game has installed: said once by each side after the Welcome.
  if (std::holds_alternative<p::Install>(message)) {
    if (m_installHeard && !m_host)
      Add("oneshot.install-twice", "the host said what it has installed twice");
    m_installHeard = true;
  }

  if (m_host) {
    if (HostOnly(message) ||
        (std::holds_alternative<p::DeviceState>(message) &&
         std::get<p::DeviceState>(message).how != p::kDeviceAsk) ||
        // A quest interaction's verdict is the host's game's (a guest asks).
        (std::holds_alternative<p::QuestInteract>(message) &&
         std::get<p::QuestInteract>(message).verdict != p::kInteractAsk) ||
        // What a device turns to and shoots at is the host's turret's doing
        // (a guest says only that its copy sees its own V), but for a guest
        // apart from the host, which speaks for its own turrets (v56:
        // devices::TurretSpeaker).
        (std::holds_alternative<p::DeviceFire>(message) &&
         std::get<p::DeviceFire>(message).kind <= p::DeviceFireKind::Shot &&
         !ApartFromHost(from)) ||
        (std::holds_alternative<p::NpcOwner>(message) &&
         !(std::get<p::NpcOwner>(message).flags & p::kNpcPinned)) ||
        // A death of the ledger is stamped by the host alone.
        (std::holds_alternative<p::NpcDeath>(message) &&
         std::get<p::NpcDeath>(message).order != 0)) {
      Add("authority.host-only",
          std::format("player {} sent {}: only the host says that", from, name));
      return;
    }
    // A guest speaks for the NPCs its game runs, and no others. (States may
    // lag a hand-over by a datagram: the endpoint drops those.)
    // (What crossed a move its sender never gave moves nothing in the
    // endpoint, nor in our record: an old owner's "gone" must not take the
    // heir's NPC or vehicle out of it.)
    std::size_t named = 0, crossedOnes = 0;
    // A word on a vehicle that is not its sender's: the endpoint drops it
    // (OnGuestTraffic), so it moves nothing in our record either.
    bool notItsCar = false;
    if (p::ChannelOf(message) != p::Channel::State)
      for (const auto npc : OwnedBy(message)) {
        // A spawn: of its own range, or one it took over (its set again).
        // Never one of its range that another game runs now (respawned
        // after a hand-over), unless its word crossed the host's move.
        const bool spawn = std::holds_alternative<p::NpcSpawn>(message);
        const auto owner = OwnerOf(npc);
        // (Its word on the NPC as its world was rebuilt, that it went, that
        // an upload on it failed, may cross the host's move of it to an
        // heir, which it never gave: the host drops it, as a vehicle's
        // below. sim-fuzz seed 237, 2026-12-13: a guest's NpcHackState
        // "failed" in the frame the host inherited its NPC.)
        // (Any game that ran it a moment ago, as a vehicle's below: sim-fuzz
        // --players 4, seed 7021, player 2's NPC inherited by 3 and 140 ms
        // later by 4; player 2's NpcHackState crossed both moves.)
        const bool crossed = NpcRanBy(npc, from, CrossingUs());
        const auto known = m_npcs.find(npc);
        const bool runByAnother = owner != from && known != m_npcs.end() && known->second.live;
        // (Its game's answer to a request the host passed it as the
        // announcer of an NPC the record no longer holds: RouteToOwner.)
        const bool announcerAnswer = (std::holds_alternative<p::NpcHackState>(message) ||
                                      std::holds_alternative<p::NpcActionReply>(message)) &&
                                     regions::Announcer(npc) == from && known != m_npcs.end() &&
                                     !known->second.live;
        ++named;
        if ((crossed || announcerAnswer) && owner != from) {
          ++crossedOnes;
          continue;
        }
        if (owner != from && (!spawn || regions::Announcer(npc) != from || runByAnother)) {
          Add("authority.not-owner",
              std::format("player {} sent {} about npc {}, which {}", from, name, npc,
                          spawn && regions::Announcer(npc) != from
                              ? "is not in its range of ids"
                              : std::format("player {} runs", owner)));
          break;
        }
      }
    // ...and for the shared vehicles its game runs: a new one of its own
    // range, else one it runs now (a hand-over moves it). A gone that is
    // a claim it granted is its word too.
    if (const auto car = TrafficOwnedBy(message); car) {
      const bool spawn = std::holds_alternative<p::TrafficSpawn>(message);
      const auto owner = spawn ? p::TrafficOwner(*car) : CarOwnerOf(*car);
      // (Its old owner's word may cross the host's hand-over of it: a guest
      // whose world was rebuilt says its vehicles went as the host gives
      // them to an heir; the host drops those.)
      // (Any game that ran it a moment ago: it may have changed hands twice
      // within a link's delay, sim-fuzz --players 4, seed 7024: two old
      // owners' "gone" each crossed the move after theirs.)
      // (A reliable word may come as late as its resends: sim-fuzz
      // --players 4, seed 1105119, a chaos guest's "gone" of its car, sent
      // as its world was rebuilt, came 3.2 s later, 3.04 s after the host
      // gave the car to an heir: CrossingUs.)
      const bool crossed = CarRanBy(*car, from, CrossingUs());
      if (owner != from && !crossed) {
        Add("authority.not-owner", std::format("player {} sent {} about vehicle {:#x}, which "
                                               "player {} runs",
                                               from, name, *car, owner));
        // (seed 1105119: the flagged "gone" took the heir's car out of our
        // record; the heir's own word on it was then "not its".)
        notItsCar = true;
      }
      // (sim-fuzz --players 3, 2026-12-13: a guest's "gone" of its vehicle,
      // crossing the host's gift of it to an heir, took the heir's vehicle
      // out of our record: the heir's own word on it was then "not its".)
      if (owner != from && crossed)
        return;
    }
    if (named > 0 && crossedOnes == named)
      return;
    // A hand-over's state only from the vehicle's owner, or again from the
    // giver to the same receiver (the host asked again before its first
    // came: a slow link's resend). (Dropped by the endpoint: it moves
    // nothing, here either.)
    if (const auto *given = std::get_if<p::TrafficHandoverState>(&message)) {
      const auto again = m_carGivenBy.find(given->id);
      const bool repeat = again != m_carGivenBy.end() && again->second.from == from &&
                          again->second.to == given->to && m_nowUs - again->second.atUs < LagUs();
      // (Its give may cross the host's taking of it, as its other words do:
      // its world rebuilt, the car went to an heir as the giver answered an
      // ask; the host drops that give. sim-fuzz --players 4, seed 7011.)
      const bool crossed = CarRanBy(given->id, from, CrossingUs());
      // (Dropped by the host: it moves nothing, here either.)
      if (CarOwnerOf(given->id) != from && crossed && !repeat)
        return;
      if (CarOwnerOf(given->id) != from && !repeat) {
        Add("authority.not-owner",
            std::format("player {} gave vehicle {:#x} away, which player {} runs", from, given->id,
                        CarOwnerOf(given->id)));
        return;
      }
      if (!repeat)
        m_carGivenBy[given->id] = {from, given->to, m_nowUs};
    }
    // A guest speaks for props where its game runs the area, or for one it
    // speaks for already (its rest after the area changed hands). Views of
    // the area lag by a link: a hint, not a failure.
    if (m_endpoint && (std::holds_alternative<p::PropStates>(message) ||
                       std::holds_alternative<p::PropRest>(message))) {
      std::uint64_t entity = 0;
      std::uint8_t part = 0;
      if (const auto *states = std::get_if<p::PropStates>(&message);
          states && !states->props.empty()) {
        entity = states->props.front().entity;
        part = states->props.front().part;
      } else if (const auto *rest = std::get_if<p::PropRest>(&message)) {
        entity = rest->entity;
        part = rest->part;
      }
      if (entity != 0 && m_endpoint->AreaOwner(from) != from &&
          m_endpoint->PropSpeaker(entity, part) != std::optional<p::PlayerId>{from})
        Hint("authority.not-owner",
             std::format("player {} sent {} about prop {:#x} in an area player {} runs", from, name,
                         entity, m_endpoint->AreaOwner(from)));
    }
    // A guest speaks in its own name only.
    auto stamped = message;
    if (auto *sender = SenderOf(stamped)) {
      if (*sender != p::kNoPlayer && *sender != from)
        Add("authority.not-yours",
            std::format("player {} sent {} in the name of player {}", from, name, *sender));
      *sender = from;
    }
    CheckValues(stamped, hostUs);
    CheckRate(from, stamped, bytes.size());
    CheckSequence(from, stamped);
    CheckRevision(from, stamped);
    CheckOneShot(from, stamped, bytes);
    CheckThrow(from, stamped);
    FromGuest(from, stamped);
    if (!notItsCar)
      Note(stamped, false);
    return;
  }

  if (const auto *welcome = std::get_if<p::Welcome>(&message)) {
    if (m_welcomed)
      Add("oneshot.welcome-twice", "the host welcomed us twice on one connection");
    m_welcomed = true;
    m_welcomedUs = nowUs;
    m_self = welcome->you;
    m_hostPlayer = welcome->host;
    m_everPlayers.insert({m_self, m_hostPlayer});
    m_lastDigestUs = nowUs;
    return;
  }
  if (GuestOnly(message) ||
      (std::holds_alternative<p::DeviceState>(message) &&
       std::get<p::DeviceState>(message).how == p::kDeviceAsk) ||
      (std::holds_alternative<p::QuestInteract>(message) &&
       std::get<p::QuestInteract>(message).verdict == p::kInteractAsk) ||
      // A copy seeing its V is a guest's word, passed to us only when we
      // speak for our turrets, apart from the host (v56).
      (std::holds_alternative<p::DeviceFire>(message) &&
       std::get<p::DeviceFire>(message).kind > p::DeviceFireKind::Shot &&
       (std::get<p::DeviceFire>(message).player == p::kNoPlayer ||
        std::get<p::DeviceFire>(message).player == m_self || !ApartFromHost(m_self))) ||
      // A death not stamped is its owner's report, for the host.
      (std::holds_alternative<p::NpcDeath>(message) && std::get<p::NpcDeath>(message).order == 0)) {
    Add("authority.guest-only", std::format("the host sent {}: only a guest sends that", name));
    return;
  }
  if (const auto *seen = std::get_if<p::CorpseSeen>(&message))
    CheckSeen(seen->player, *seen);
  // A request reaches us only for an NPC our game runs; what is said of an
  // NPC is said by its owner, never of ours by another.
  // (One we just gave away: the host passes requests on to us until our
  // gift reaches it; they cross. sim-fuzz --players 3, 2026-12-13.)
  // ...or that the host took from us (our world rebuilt) a moment ago.
  // ...or one of our range the session's record no longer holds (it went,
  // its last runner another game): the host passes a request for it to its
  // announcer (Endpoint::RouteToOwner), whose game answers that it has no
  // such NPC (sim-fuzz --players 4, seed 604010: the host inherited our NPC,
  // let it go, and passed us a quickhack on it a player had started).
  const auto gave = m_gaveAwayUs.find(NpcOf(message));
  const auto record = m_npcs.find(NpcOf(message));
  const bool leftRecord = regions::Announcer(NpcOf(message)) == m_self && record != m_npcs.end() &&
                          !record->second.live;
  // An NPC's or a vehicle's strike or effect passed on: by one its
  // striker's game runs.
  if (const auto *strike = std::get_if<p::NpcStrike>(&message))
    CheckNpcStriker(strike->player, static_cast<std::uint16_t>(strike->flags & p::kStrikeBy),
                    strike->attacker, strike->source, strike->npc);
  if (const auto *effect = std::get_if<p::NpcEffect>(&message))
    CheckNpcStriker(effect->player, effect->by, effect->attacker, effect->source, effect->npc);
  if (AsksOwner(message) && OwnerOf(NpcOf(message)) != m_self && !leftRecord &&
      !m_gaveAway.contains(NpcOf(message)) &&
      !(gave != m_gaveAwayUs.end() && m_nowUs - gave->second < LagUs()) &&
      !NpcRanBy(NpcOf(message), m_self, LagUs()))
    Add("authority.not-owner", std::format("the host passed us {} for npc {}, which player {} runs",
                                           name, NpcOf(message), OwnerOf(NpcOf(message))));
  // (The host's record letting go of one of ours, NpcGone "away": nobody
  // could take it over, or our set named one it no longer holds. ...or of
  // another player's hold on one of ours: that player left, and the host
  // frees what it held for every game, ours too, whose world frees its NPC
  // on the leave without a word (RemovePlayer; sim-fuzz --players 3, seed
  // 4103: "the host sent NpcHold about npc …, which our game runs").)
  const auto *letGo = std::get_if<p::NpcGone>(&message);
  const auto *freed = std::get_if<p::NpcHold>(&message);
  const auto heldBy = freed ? m_holds.find(freed->npc) : m_holds.end();
  // (Our own word that it is over, the NPC dead, crosses the host's: sim-fuzz
  // --mix, seed 95280.)
  const auto heldUntil = freed ? m_heldUntilUs.find(freed->npc) : m_heldUntilUs.end();
  const bool leaverFreed =
      freed && freed->player == p::kNoPlayer &&
      ((heldBy != m_holds.end() && heldBy->second.player != m_self) ||
       (heldUntil != m_heldUntilUs.end() && m_nowUs - heldUntil->second < LagUs()));
  if (p::ChannelOf(message) != p::Channel::State && !(letGo && letGo->reason == p::kGoneAway) &&
      !leaverFreed)
    for (const auto npc : OwnedBy(message))
      if (OwnerOf(npc) == m_self && !std::holds_alternative<p::NpcSpawn>(message)) {
        Add("authority.not-owner",
            std::format("the host sent {} about npc {}, which our game runs", name, npc));
        break;
      }
  // (Requests the host passed on before our gift, or our refusal, reached
  // it, or as it took the vehicle from us, cross them: as an NPC's.)
  const auto carTaken = [&](p::TrafficId id) { return CarRanBy(id, m_self, LagUs()); };
  if (const auto car = TrafficAsked(message);
      car && CarOwnerOf(*car) != m_self && !m_carsGaveAway.contains(*car) && !carTaken(*car))
    Add("authority.not-owner", std::format("the host passed us {} for vehicle {:#x}, which player "
                                           "{} runs",
                                           name, *car, CarOwnerOf(*car)));
  // (A spawn of ours sent back is a repeat the endpoint ignores.)
  if (const auto car = TrafficOwnedBy(message);
      car && CarOwnerOf(*car) == m_self && !std::holds_alternative<p::TrafficSpawn>(message) &&
      // (One of our old session's, back under our id: the host may say that it
      // chases nobody, its target gone, before it shows it to our new game,
      // which has no such car. sim-fuzz --players 4, seed 6019.)
      m_carsKnown.contains(*car) &&
      // (The host's record letting go of one of ours, "away": as an NPC's.)
      !(std::holds_alternative<p::TrafficGone>(message) &&
        std::get<p::TrafficGone>(message).reason == p::kTrafficAway))
    Add("authority.not-owner",
        std::format("the host sent {} about vehicle {:#x}, which our game runs", name, *car));
  // (Asked again for one we gave away: the host passes the request on to
  // us until our gift reaches it; they cross, as an NPC's. ...or one the
  // host took from us a moment ago. sim-fuzz --players 4, 2026-12-14.)
  if (const auto *handover = std::get_if<p::TrafficHandover>(&message);
      handover && CarOwnerOf(handover->id) != m_self && !m_carsGaveAway.contains(handover->id) &&
      !carTaken(handover->id))
    Add("authority.not-owner", std::format("the host asks us to hand over vehicle {:#x}, which "
                                           "player {} runs",
                                           handover->id, CarOwnerOf(handover->id)));
  if (const auto *given = std::get_if<p::TrafficHandoverState>(&message);
      given && given->to != m_self)
    Add("authority.misdelivered", std::format("the host gave us the state of vehicle {:#x}, which "
                                              "goes to player {}",
                                              given->id, given->to));
  if (const auto *crime = std::get_if<p::Crime>(&message); crime && crime->player != m_self)
    Add("authority.misdelivered",
        std::format("a crime of player {} came to us (player {})", crime->player, m_self));
  if (const auto *handover = std::get_if<p::NpcHandover>(&message);
      handover && OwnerOf(handover->npc) != m_self &&
      // (Asked while we ran it, before the host heard that it went or that we
      // refused it: sim-fuzz --mix, seed 21108.)
      !(gave != m_gaveAwayUs.end() && m_nowUs - gave->second < LagUs()) &&
      !NpcRanBy(handover->npc, m_self, LagUs()) &&
      !(m_gaveAway.contains(handover->npc) && m_gaveAway.at(handover->npc) == handover->to))
    Add("authority.not-owner", std::format("the host asks us to hand over npc {}, which player {} "
                                           "runs",
                                           handover->npc, OwnerOf(handover->npc)));
  from = m_hostPlayer;
  CheckValues(message, hostUs);
  CheckRate(from, message, bytes.size());
  CheckSequence(from, message);
  CheckRevision(from, message);
  CheckOneShot(from, message, bytes);
  CheckThrow(from, message);
  FromHost(message, ours);
  Note(message, false);
}

void Referee::CheckValues(const p::Message &message, std::uint64_t hostUs) {
  const char *name = p::NameOf(message);
  bool finite = true, inRange = true;
  std::uint64_t timeUs = 0;
  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::PlayerState> || std::is_same_v<M, p::VehicleState>) {
          finite = Finite(m.position) && Finite(m.orientation) && Finite(m.velocity);
          timeUs = m.timeUs;
        } else if constexpr (std::is_same_v<M, p::PoseState>) {
          timeUs = m.timeUs;
        } else if constexpr (std::is_same_v<M, p::NpcSpawn>) {
          finite = Finite(m.position) && std::isfinite(m.yaw);
          inRange = m.variant == 0 || m.appearance != 0; // a variant is one of a look
        } else if constexpr (std::is_same_v<M, p::NpcDeath>) {
          finite = Finite(m.position) && std::isfinite(m.yaw);
        } else if constexpr (std::is_same_v<M, p::NpcStates>) {
          timeUs = m.timeUs;
          for (const auto &entry : m.npcs)
            finite = finite && Finite(entry.position) && std::isfinite(entry.yaw);
        } else if constexpr (std::is_same_v<M, p::NpcAwareness>) {
          timeUs = m.timeUs;
        } else if constexpr (std::is_same_v<M, p::NpcShotAt>) {
          timeUs = m.timeUs;
          finite = std::isfinite(m.tbh) && std::isfinite(m.factor);
          inRange = (!finite || (m.factor > 0.f && m.factor <= 1.001f)) &&
                    (m.flags & ~p::kShotAtFlags) == 0 &&
                    // A grab that landed is a grab (v56).
                    (!(m.flags & p::kShotAtLanded) || (m.flags & p::kShotAtMelee));
        } else if constexpr (std::is_same_v<M, p::Cue>) {
          // A shot's end, a bounce, a swing's landing, a slam, a chain's
          // link, an explosion: a real place, an arg of its kind (v56); a
          // charge: one of its steps, how charged (0..1), a hand (v16).
          finite = Finite(m.at);
          inRange = p::CueArgFits(m.kind, m.arg) &&
                    (m.kind != p::CueKind::Charge || !finite ||
                     (m.at.x >= 0.f && m.at.x <= 1.001f &&
                      (m.at.y == p::kChargeRightHand || m.at.y == p::kChargeLeftHand)));
        } else if constexpr (std::is_same_v<M, p::HitTaken>) {
          // A hit a V took: on its body (within reach of its position),
          // a real way; a known kind of attacker, named when there is
          // one; known flags.
          finite = Finite(m.offset) && Finite(m.direction);
          inRange = p::Fits(m) && (!finite || (std::abs(m.offset.x) <= p::kHitTakenReach &&
                                               std::abs(m.offset.y) <= p::kHitTakenReach &&
                                               std::abs(m.offset.z) <= p::kHitTakenReach));
        } else if constexpr (std::is_same_v<M, p::NpcHit>) {
          finite = std::isfinite(m.damage) && Finite(m.position) && Finite(m.direction);
          inRange = !finite || m.damage >= 0.f;
        } else if constexpr (std::is_same_v<M, p::NpcStrike>) {
          finite = std::isfinite(m.damage) && std::isfinite(m.poise) &&
                   std::isfinite(m.minHealth) && Finite(m.position) && Finite(m.direction);
          // Known flags only (kStrikeLeftHand, v16: the off hand's hit is a
          // strike like the right's, never another message).
          // Another striker than a V (v52, v53) is named as it fits
          // (combat::StrikerFits: an NPC never the one it struck, a device
          // by its entity, a vehicle by its TrafficId and its driver).
          inRange = (!finite || (m.damage >= 0.f && m.poise >= 0.f)) &&
                    (m.flags & ~p::kStrikeFlags) == 0 &&
                    combat::StrikerFits(static_cast<std::uint16_t>(m.flags & p::kStrikeBy),
                                        m.attacker, m.source, m.npc);
        } else if constexpr (std::is_same_v<M, p::NpcEffect>) {
          // Who put it (v53), as a strike names its striker.
          inRange = combat::StrikerFits(m.by, m.attacker, m.source, m.npc);
        } else if constexpr (std::is_same_v<M, p::PlayerHit> || std::is_same_v<M, p::AreaHit>) {
          finite = std::isfinite(m.physical) && std::isfinite(m.thermal) &&
                   std::isfinite(m.electric) && std::isfinite(m.chemical) && Finite(m.position) &&
                   Finite(m.direction);
          // Known flags; only an NPC's hit is said to be an enemy's (v57).
          constexpr auto kKnown =
              std::is_same_v<M, p::PlayerHit> ? p::kPlayerHitFlags : p::kAreaHitFlags;
          inRange =
              (m.flags & ~kKnown) == 0 && (!finite || (m.physical >= 0.f && m.thermal >= 0.f &&
                                                       m.electric >= 0.f && m.chemical >= 0.f));
        } else if constexpr (std::is_same_v<M, p::NpcAnims>) {
          // An AI event and its count come together (none: both 0); a
          // pulse is an event's (v52); known flags.
          inRange = std::ranges::all_of(m.npcs, [](const p::NpcAnim &anim) {
            return (anim.aiEvent == 0) == (anim.aiSeq == 0) &&
                   (anim.flags & ~p::kNpcAnimFlags) == 0 &&
                   (!(anim.flags & p::kNpcAnimAiPulse) || anim.aiSeq != 0);
          });
        } else if constexpr (std::is_same_v<M, p::NpcHealth>) {
          finite = std::isfinite(m.health);
          inRange = (!finite || (m.health >= 0.f && m.health <= 1.001f)) &&
                    (m.flags & ~p::kNpcHealthFlags) == 0;
        } else if constexpr (std::is_same_v<M, p::NpcGone>) {
          // Known flags (v49), on a death only: a body that is not dead
          // spreads no pool to speak of.
          inRange = (m.flags & ~p::kGoneFlags) == 0 && (m.flags == 0 || m.reason == p::kGoneDead);
        } else if constexpr (std::is_same_v<M, p::WeakSpotHit>) {
          // A share of a named weak spot's health, never nothing.
          finite = std::isfinite(m.drain);
          inRange = m.record != 0 && (!finite || (m.drain > 0.f && m.drain <= 100.001f));
        } else if constexpr (std::is_same_v<M, p::NpcPoise>) {
          finite = std::isfinite(m.poise);
          inRange = !finite || (m.poise >= 0.f && m.poise <= 1.001f);
        } else if constexpr (std::is_same_v<M, p::Regroup>) {
          finite = Finite(m.position) && std::isfinite(m.yaw);
        } else if constexpr (std::is_same_v<M, p::WorldItem>) {
          finite = Finite(m.position);
        } else if constexpr (std::is_same_v<M, p::World>) {
          // The rain's wetness: 0..1, or none (v47).
          // And a change of weather: its length and how far it is.
          finite = std::isfinite(m.rainMoisture) && std::isfinite(m.rainPuddles) &&
                   std::isfinite(m.weatherBlend) && std::isfinite(m.weatherProgress);
          inRange = !finite || (p::WetnessFits(m.rainMoisture) && p::WetnessFits(m.rainPuddles) &&
                                p::WeatherChangeFits(m.weatherBlend, m.weatherProgress));
        } else if constexpr (std::is_same_v<M, p::Elsewhere>) {
          finite = Finite(m.anchor) && std::isfinite(m.yaw);
        } else if constexpr (std::is_same_v<M, p::TimeEffect>) {
          finite = std::isfinite(m.scale);
        } else if constexpr (std::is_same_v<M, p::Stealth>) {
          finite = std::isfinite(m.visibility);
        } else if constexpr (std::is_same_v<M, p::NpcWound> || std::is_same_v<M, p::ShotHit>) {
          finite = Finite(m.position);
        } else if constexpr (std::is_same_v<M, p::PhoneAction>) {
          inRange = m.action >= p::kPhoneAnswer && m.action <= p::kPhoneDial;
        } else if constexpr (std::is_same_v<M, p::StoryState>) {
          inRange = m.tier <= 5;
        } else if constexpr (std::is_same_v<M, p::StoryGates>) {
          inRange = (m.flags & ~p::kGateFlags) == 0;
        } else if constexpr (std::is_same_v<M, p::OwnGig> || std::is_same_v<M, p::LootList> ||
                             std::is_same_v<M, p::LootTaken>) {
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::WorldPrefabs>) {
          inRange = m.prefabs.size() <= p::kMaxWorldPrefabs;
        } else if constexpr (std::is_same_v<M, p::OpenWorldDone>) {
          inRange =
              m.markers.size() <= p::kMaxOpenWorldDone && m.active.size() <= p::kMaxOpenWorldActive;
        } else if constexpr (std::is_same_v<M, p::HostWorld>) {
          // Indices in the catalogue both games compile in (hostworld.hpp),
          // each fact said non-zero, an entry's phase among its own.
          const auto facts = hostworld::Facts();
          const auto entries = hostworld::Entries();
          inRange = m.facts.size() <= p::kMaxHostWorldFacts &&
                    m.entries.size() <= p::kMaxHostWorldEntries;
          if (m.catalogue == hostworld::CatalogueHash()) {
            for (const auto &fact : m.facts)
              inRange = inRange && fact.index < facts.size() && fact.value != 0;
            for (const auto &entry : m.entries)
              inRange = inRange && entry.index < entries.size() &&
                        entry.phase <= hostworld::PhasesOf(entries[entry.index]).size();
          }
        } else if constexpr (std::is_same_v<M, p::HostWorldNodes>) {
          // Indices in the catalogue's nodes and variants, each a state of
          // 0 or 1.
          inRange = m.nodes.size() <= p::kMaxHostWorldNodes &&
                    m.variants.size() <= p::kMaxHostWorldVariants;
          for (const auto *list : {&m.nodes, &m.variants})
            for (const auto &node : *list)
              inRange = inRange && node.show <= 1;
          if (m.catalogue == hostworld::CatalogueHash()) {
            for (const auto &node : m.nodes)
              inRange = inRange && node.index < hostworld::Nodes().size();
            for (const auto &variant : m.variants)
              inRange = inRange && variant.index < hostworld::Variants().size();
          }
        } else if constexpr (std::is_same_v<M, p::SceneState>) {
          finite = std::isfinite(m.rate) && Finite(m.anchor) && std::isfinite(m.yaw) &&
                   std::isfinite(m.radius);
          inRange = !finite || (m.rate >= 0.f && m.rate <= p::kMaxSceneRate && m.tier <= 5);
        } else if constexpr (std::is_same_v<M, p::TrafficHandoverState>) {
          finite = Finite(m.position) && Finite(m.orientation) && Finite(m.velocity) &&
                   std::isfinite(m.health);
          inRange = !finite || (m.health >= 0.f && m.health <= 1.001f);
        } else if constexpr (std::is_same_v<M, p::NpcHandoverState>) {
          finite = Finite(m.position) && std::isfinite(m.yaw) && std::isfinite(m.health) &&
                   std::isfinite(m.poise);
          inRange =
              !finite || (m.health <= 1.001f && m.poise <= 1.001f &&
                          m.effects.size() <= p::kMaxNpcEffects && (m.drawnIn & ~m.hostileTo) == 0);
        } else if constexpr (std::is_same_v<M, p::SceneCast>) {
          inRange = m.actors.size() <= p::kMaxSceneActors;
        } else if constexpr (std::is_same_v<M, p::ActorPose> ||
                             std::is_same_v<M, p::TrafficStates> || std::is_same_v<M, p::RigPose> ||
                             std::is_same_v<M, p::RigTracks>) {
          timeUs = m.timeUs;
        } else if constexpr (std::is_same_v<M, p::SceneCamera>) {
          timeUs = m.timeUs;
          finite = Finite(m.position) && std::isfinite(m.fov);
          inRange = !finite || (m.fov > 0.f && m.fov <= 180.f);
        } else if constexpr (std::is_same_v<M, p::SceneProp>) {
          inRange = m.prop != 0 && (m.flags & ~p::kPropFlags) == 0;
        } else if constexpr (std::is_same_v<M, p::ScenePlace>) {
          finite = Finite(m.position) && Finite(m.orientation);
          inRange = !finite || (m.prop != 0 && (m.flags & ~p::kPropGone) == 0);
        } else if constexpr (std::is_same_v<M, p::SceneSection>) {
          // A section of a play, entered never after the host's now (a
          // joiner's is long past: no skew check).
          inRange =
              p::Fits(m) && (hostUs == 0 || m.sinceUs <= hostUs + m_options.limits.clockSkewUs);
        } else if constexpr (std::is_same_v<M, p::SceneGrip>) {
          finite = Finite(m.offset) && Finite(m.rotation);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::SceneLook>) {
          finite = std::isfinite(m.fadeSeconds);
          inRange = !finite || (p::Fits(m) &&
                                (hostUs == 0 || m.timeUs <= hostUs + m_options.limits.clockSkewUs));
        } else if constexpr (std::is_same_v<M, p::LinkDecline>) {
          // A known reason, to a player.
          inRange = m.reason >= p::kLinkDeclineOther && m.reason <= p::kLinkDeclineMissed &&
                    m.to != p::kNoPlayer;
        } else if constexpr (std::is_same_v<M, p::TrafficStatus>) {
          finite = std::isfinite(m.health);
          inRange = !finite || (m.health >= 0.f && m.health <= 1.001f);
        } else if constexpr (std::is_same_v<M, p::TrafficHit>) {
          finite = std::isfinite(m.damage) && Finite(m.position) && Finite(m.impulse);
          inRange = !finite || m.damage >= 0.f;
        } else if constexpr (std::is_same_v<M, p::TrafficHack>) {
          // A named vehicle, a hack this version knows, a length.
          finite = std::isfinite(m.seconds);
          inRange = m.id != 0 && m.hack <= p::CarHack::Accelerate && (!finite || m.seconds >= 0.f);
        } else if constexpr (std::is_same_v<M, p::DeviceHack>) {
          // A device, a kind this version knows, a length (devices.md).
          finite = std::isfinite(m.seconds);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::CarPaint>) {
          // Flags this version knows, a template or colours, a hue in degrees.
          finite = std::isfinite(m.lightsHue);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::OwnCar>) {
          // Flags this version knows; no car is nothing else.
          finite = Finite(m.position) && Finite(m.orientation);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::Degraded>) {
          // Ids as the registry writes them, sorted, each once; known flags.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::TrafficLights>) {
          // Lights by their entity, colours the game has, a bounded list.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::PropStates>) {
          // Placed props, a bounded list, places that are places (props.md).
          timeUs = m.timeUs;
          inRange = p::Fits(m);
          for (const auto &prop : m.props)
            finite = finite && Finite(prop.position);
        } else if constexpr (std::is_same_v<M, p::PropRest>) {
          finite = Finite(m.position) && Finite(m.orientation);
          inRange = m.entity != 0;
        } else if constexpr (std::is_same_v<M, p::PropPush>) {
          finite = Finite(m.position) && Finite(m.velocity);
          timeUs = m.timeUs;
          inRange = m.entity != 0;
        } else if constexpr (std::is_same_v<M, p::PropRefused>) {
          inRange = m.entity != 0 && static_cast<std::uint8_t>(m.reason) <= p::kPropRefusalMax;
        } else if constexpr (std::is_same_v<M, p::TrafficSpawn>) {
          finite = Finite(m.position) && Finite(m.orientation);
        } else if constexpr (std::is_same_v<M, p::Crime>) {
          finite = std::isfinite(m.amount) && Finite(m.position);
          inRange = !finite || (m.amount >= 0.f && m.amount <= 1.001f);
        } else if constexpr (std::is_same_v<M, p::Heat>) {
          inRange = m.stage <= p::kMaxHeat;
        } else if constexpr (std::is_same_v<M, p::NpcReaction>) {
          finite = std::isfinite(m.angle) && Finite(m.way);
          inRange = m.type <= p::kReactionMax;
        } else if constexpr (std::is_same_v<M, p::HostCard>) {
          // An ID: never all zero.
          inRange = std::ranges::any_of(m.id, [](std::uint8_t b) { return b != 0; });
        } else if constexpr (std::is_same_v<M, p::NpcVoice>) {
          // A context, a delay within its bound, flags this version knows.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::ScriptedKill>) {
          // A V, an NPC, a place.
          finite = Finite(m.position);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::BossState>) {
          // A health in 0..1, effects ascending, spots percents (Fits).
          finite = std::isfinite(m.health);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::CorpseSeen>) {
          // An ask names its NPC; an answer is a body's rest.
          finite = Finite(m.position) && std::isfinite(m.yaw);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::CorpsePose>) {
          // An NPC named, a place and a heading, its ragdoll's bodies (1 to
          // kMaxRagdollBodies), each turned by a unit quaternion.
          finite = Finite(m.position) && std::isfinite(m.yaw);
          inRange = m.npc != 0 && !m.bodies.empty() && m.bodies.size() <= p::kMaxRagdollBodies &&
                    std::ranges::all_of(m.bodies, [](const p::RagdollBody &body) {
                      double sum = 0;
                      for (const auto c : body.rotation)
                        sum += double(c) * c;
                      const double unit = 32767.0 * 32767.0;
                      return sum > 0.9 * unit && sum < 1.1 * unit;
                    });
        } else if constexpr (std::is_same_v<M, p::Waypoint>) {
          // A place on the map, of a kind this version knows (Objective: v9).
          finite = Finite(m.position);
          inRange = m.kind <= p::WaypointKind::Objective;
        } else if constexpr (std::is_same_v<M, p::Fracture>) {
          finite = Finite(m.at);
          // When it broke, the host clock: never unsaid, never ahead of it
          // (a record's is long past: no skew check).
          inRange =
              m.timeUs != 0 && (hostUs == 0 || m.timeUs <= hostUs + m_options.limits.clockSkewUs);
        } else if constexpr (std::is_same_v<M, p::DeviceFire>) {
          finite = Finite(m.at);
          timeUs = m.timeUs;
          // A device is named; a shot is stamped (the host clock).
          inRange = m.entity != 0 && (m.kind != p::DeviceFireKind::Shot || m.timeUs != 0);
        } else if constexpr (std::is_same_v<M, p::TurretHands>) {
          finite = Finite(m.at);
          // A device by its place: the place's key has its top bit.
          inRange = m.entity != 0 && ((m.flags & p::kHandsByPlace) == 0 || (m.entity >> 63) != 0);
        } else if constexpr (std::is_same_v<M, p::TurretBusy>) {
          // A named turret, held by a player.
          inRange = m.entity != 0 && m.holder != p::kNoPlayer;
        } else if constexpr (std::is_same_v<M, p::Activity>) {
          // As activity::Sanitized leaves it: a remote view holds no body and
          // names a shared vehicle only as a car; no other kind names one. A
          // pair (kActivityPaired) is a workspot's, one it names.
          finite = Finite(m.anchor) && std::isfinite(m.yaw);
          const auto car = static_cast<std::uint32_t>(p::RemoteSort::Vehicle);
          const bool paired = (m.flags & p::kActivityPaired) != 0;
          // Through another player's eyes: it names that player, never itself.
          const auto optics = static_cast<std::uint32_t>(p::RemoteSort::Optics);
          inRange =
              m.kind <= p::ActivityKind::Remote && (m.flags & ~p::kActivityFlags) == 0 &&
              (!paired || (m.kind == p::ActivityKind::Workspot && m.workspot != 0)) &&
              (m.kind == p::ActivityKind::Remote
                   ? m.entry <= optics && m.flags == 0 && (m.traffic == 0 || m.entry == car) &&
                         (m.entry != optics || optics::TargetOf(m) != p::kNoPlayer)
                   : m.traffic == 0);
        } else if constexpr (std::is_same_v<M, p::ThrowPath>) {
          // Nothing thrown flies faster than a launcher's round.
          finite = Finite(m.position) && Finite(m.velocity);
          inRange = !finite || (std::abs(m.velocity.x) <= 400.f &&
                                std::abs(m.velocity.y) <= 400.f && std::abs(m.velocity.z) <= 400.f);
        } else if constexpr (std::is_same_v<M, p::Noise>) {
          finite = std::isfinite(m.radius);
          inRange = !finite || (m.radius >= 0.f && m.stim < 65);
        } else if constexpr (std::is_same_v<M, p::PlayerLevel>) {
          inRange = m.level >= 1 && m.level <= p::kMaxLevel;
        } else if constexpr (std::is_same_v<M, p::SessionLevel>) {
          inRange = m.level >= 1 && m.level <= p::kMaxLevel && m.players >= 1;
        } else if constexpr (std::is_same_v<M, p::NpcLevel>) {
          finite = std::isfinite(m.level) && std::isfinite(m.health);
          inRange = !finite || (m.level >= 1.f && m.level <= p::kMaxLevel && m.health >= 0.f &&
                                m.health <= p::kMaxNpcHealth);
        } else if constexpr (std::is_same_v<M, p::NpcScale>) {
          inRange = m.players >= 1;
        } else if constexpr (std::is_same_v<M, p::NpcRarity>) {
          finite = std::isfinite(m.hitShapeArmor) && std::isfinite(m.blastReduction);
          inRange = !finite || p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::NpcDefeat>) {
          // An NPC, a player of the session's range.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::NoReturn>) {
          // A known way the host's game told it.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::WorldRewound>) {
          // A load counted from 1.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::QuestObjectives>) {
          // Within its sizes, each objective once, sorted, every pin somewhere.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::StoryProgress>) {
          // Known flags only.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::PlayerAway>) {
          // A player of the session's range, away or back.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::PlayerSilent>) {
          // A player of the session's range, silent or heard again.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::DeathPose>) {
          // An entity, finite, 1 to 32 bodies.
          inRange = p::Fits(m);
        } else if constexpr (std::is_same_v<M, p::Appearance>) {
          // Each region of a body has one target, and a default one is none.
          for (std::size_t i = 0; i < m.shape.size(); ++i)
            inRange = inRange && m.shape[i].region != 0 && m.shape[i].target != 0 &&
                      std::ranges::find(m.shape.begin(), m.shape.begin() + static_cast<long>(i),
                                        m.shape[i].region, &p::ShapePart::region) ==
                          m.shape.begin() + static_cast<long>(i);
          // Drawn arms are of an arm cyberware the game has.
          inRange = inRange && m.drawnArms <= p::kMaxDrawnArms &&
                    (m.drawnArms != 0 || (m.drawn.empty() && m.armColours == 0)) &&
                    p::ArmColoursFit(m.armColours);
        } else if constexpr (std::is_same_v<M, p::Rules>) {
          inRange = m.Fits();
        } else if constexpr (std::is_same_v<M, p::Presence>) {
          inRange = (m.flags & ~(p::kPresenceMenu | p::kPresencePhoto | p::kPresenceCombat |
                                 p::kPresenceLoading | p::kPresenceNoticed | p::kPresenceGuarded |
                                 p::kPresenceRecord | p::kPresenceCall)) == 0;
        } else if constexpr (std::is_same_v<M, p::StatusVisuals>) {
          // The whole set, sorted, each record once, bounded (StatusSet).
          inRange = m.records.size() <= p::kMaxStatusVisuals &&
                    std::ranges::adjacent_find(m.records, std::greater_equal{}) == m.records.end();
        } else if constexpr (std::is_same_v<M, p::Link>) {
          inRange = m.mode <= p::LinkMode::Everyone && m.players.size() <= p::kMaxLinkPlayers;
        } else if constexpr (std::is_same_v<M, p::Mark>) {
          finite = Finite(m.position);
          inRange = m.kind <= p::MarkKind::Target && m.target.kind <= p::TargetKind::Car;
        } else if constexpr (std::is_same_v<M, p::Tag>) {
          inRange = m.targets.size() <= p::kMaxTagTargets &&
                    std::ranges::all_of(m.targets, [](const p::TargetRef &t) {
                      return t.kind <= p::TargetKind::Car;
                    });
        } else if constexpr (std::is_same_v<M, p::OpticsView>) {
          // A camera's view of a player of the session, a stream numbered
          // (the player is the host's stamp: a guest's own says none).
          finite = Finite(m.camera.position) && std::isfinite(m.camera.fov);
          inRange = m.camera.play != 0 && m.camera.fov > 0.f && m.camera.fov <= 180.f &&
                    m.camera.flags <= p::kCameraCut && m.player <= p::kMaxPlayerId;
        } else if constexpr (std::is_same_v<M, p::TimeSkipVote> ||
                             std::is_same_v<M, p::TimeSkipResult>) {
          inRange = m.why <= p::kSkipWhyMax;
        } else if constexpr (std::is_same_v<M, p::Trade>) {
          inRange = m.verb <= p::TradeVerb::Applied && m.reason <= p::TradeReason::Short;
        } else if constexpr (std::is_same_v<M, p::TradeOffer>) {
          // What the host passes on: within the limits, every stack there.
          inRange = trade::Valid(m);
        } else if constexpr (std::is_same_v<M, p::Install>) {
          inRange = m.build.size() <= p::kMaxInstallText && m.game.size() <= p::kMaxInstallText;
        } else if constexpr (std::is_same_v<M, p::Throw>) {
          finite = Finite(m.origin) && Finite(m.velocity);
          inRange = m.kind <= p::ThrowKind::Smart;
        } else if constexpr (std::is_same_v<M, p::Race>) {
          finite = Finite(m.at) && std::isfinite(m.heading) && std::isfinite(m.metres) &&
                   std::ranges::all_of(m.points, [](const p::Vec3 &v) { return Finite(v); });
          // The race's description, its seats, order and rewards: its starter's word.
          const bool starters = m.kind == p::RaceKind::Info || m.kind == p::RaceKind::Seat ||
                                m.kind == p::RaceKind::Standings || m.kind == p::RaceKind::Reward ||
                                m.kind == p::RaceKind::Route;
          inRange = !finite || (m.metres >= 0.f && m.starter != p::kNoPlayer &&
                                (!starters || m.player == m.starter) &&
                                (m.kind != p::RaceKind::Join || m.player != m.starter) &&
                                // A route is whole or none.
                                (m.kind != p::RaceKind::Route || m.points.empty() ||
                                 m.points.size() == m.checkpoints));
        }
      },
      message);
  if (!finite)
    Add("value.not-finite", std::format("{} carries a number that is not finite", name));
  if (!inRange) {
    std::string what;
    if (const auto *path = std::get_if<p::ThrowPath>(&message))
      what = std::format(" (throw {} at {:.0f},{:.0f},{:.0f} going {:.0f},{:.0f},{:.0f} m/s)",
                         path->id, path->position.x, path->position.y, path->position.z,
                         path->velocity.x, path->velocity.y, path->velocity.z);
    Add("value.range", std::format("{} carries a value out of its range{}", name, what));
  }
  if (timeUs == 0)
    if (const auto *dealt = consistency::DealtAt(message))
      timeUs = *dealt;
  // One clock, the host's: a state stamped far from it was made on another.
  // A reliable one (NpcShotAt: sim-fuzz --players 4, seed 7019, "stamped
  // 3 s behind" across two chaos links that lose a seventh of their
  // datagrams) may be late by its resends as well, never early.
  if (timeUs != 0 && hostUs != 0) {
    const auto skew = timeUs > hostUs ? timeUs - hostUs : hostUs - timeUs;
    const auto allowed =
        m_options.limits.clockSkewUs +
        (timeUs < hostUs && p::ChannelOf(message) != p::Channel::State ? LagUs() : 0);
    auto &rate = m_rates[{message.index() + 1000, p::kNoPlayer}];
    if (skew > allowed && (rate.flaggedUs == 0 || m_nowUs - rate.flaggedUs > kAgainUs)) {
      rate.flaggedUs = m_nowUs;
      Add("value.clock",
          std::format("{} is stamped {:.1f} s {} the host clock", name,
                      static_cast<double>(skew) / 1e6, timeUs > hostUs ? "ahead of" : "behind"));
    }
  }
}

void Referee::CheckRate(p::PlayerId from, const p::Message &message, std::size_t bytes) {
  const auto &limits = m_options.limits;
  const char *name = p::NameOf(message);
  const double window = static_cast<double>(limits.rateWindowUs) / 1e6;
  const auto count = [&](Rate &rate) {
    rate.times.push_back(m_nowUs);
    while (m_nowUs - rate.times.front() > limits.rateWindowUs)
      rate.times.pop_front();
    return static_cast<double>(rate.times.size());
  };
  const auto due = [&](Rate &rate) {
    if (rate.flaggedUs != 0 && m_nowUs - rate.flaggedUs < kAgainUs)
      return false;
    rate.flaggedUs = m_nowUs;
    return true;
  };

  float budget = 0.f;
  if (std::holds_alternative<p::PlayerState>(message))
    budget = limits.playerStateHz;
  else if (std::holds_alternative<p::PoseState>(message))
    budget = limits.poseHz;
  else if (std::holds_alternative<p::VehicleState>(message))
    budget = limits.vehicleHz;
  else if (std::holds_alternative<p::Shot>(message))
    budget = limits.shotHz;
  else if (std::holds_alternative<p::NpcStates>(message) ||
           std::holds_alternative<p::NpcMotion>(message))
    budget = limits.npcStatesHz;
  else if (std::holds_alternative<p::NpcAwareness>(message))
    // (A host passes on every other owner's frames with its own.)
    budget = limits.awarenessHz *
             static_cast<float>(m_host || m_players.size() < 3 ? 1 : m_players.size() - 1);
  else if (std::holds_alternative<p::Digest>(message))
    budget = limits.digestHz;
  else if (std::holds_alternative<p::Ping>(message))
    budget = limits.pingHz;
  else if (std::holds_alternative<p::Noise>(message))
    budget = limits.noiseHz;
  else if (std::holds_alternative<p::ThrowPath>(message))
    budget = limits.throwPathHz;
  else if (std::holds_alternative<p::TurretHands>(message))
    budget = limits.turretHandsHz;
  else if (std::holds_alternative<p::NpcVoice>(message))
    budget = limits.npcVoiceHz;
  else if (std::holds_alternative<p::PropStates>(message))
    budget = limits.propStatesHz;
  if (budget > 0.f) {
    // A relayed player's states count against that player.
    auto copy = message;
    const auto *sender = SenderOf(copy);
    auto &rate = m_rates[{message.index(), sender ? *sender : from}];
    // (What was said while a link was cut comes at once behind it, a state,
    // never sent again, does not: 13 pings of 6 s, sim-fuzz seed 5023.)
    const double owed = p::IsReliable(message)
                            ? static_cast<double>(CutUs(3'000'000 + limits.rateWindowUs)) / 1e6
                            : 0.;
    if (const auto n = count(rate); n > budget * (window + owed) && due(rate))
      Add("rate.over-budget", std::format("{} at {:.0f} a second from player {} (budget {:.0f})",
                                          name, n / window, sender ? *sender : from, budget));
  }
  if (p::IsReliable(message)) {
    auto &rate = m_events[from];
    if (const auto n = count(rate); n > limits.eventsHz * window && due(rate))
      Hint("rate.events",
           std::format("{:.0f} reliable messages a second from player {}", n / window, from));
  }
  m_bytes.emplace_back(m_nowUs, bytes);
  m_bytesInWindow += bytes;
  while (m_nowUs - m_bytes.front().first > limits.rateWindowUs) {
    m_bytesInWindow -= m_bytes.front().second;
    m_bytes.pop_front();
  }
  if (static_cast<double>(m_bytesInWindow) > limits.bytesPerSecond * window &&
      (m_bytesFlaggedUs == 0 || m_nowUs - m_bytesFlaggedUs > kAgainUs)) {
    m_bytesFlaggedUs = m_nowUs;
    Hint("rate.bytes", std::format("{:.0f} KB a second received",
                                   static_cast<double>(m_bytesInWindow) / window / 1e3));
  }

  if (std::holds_alternative<p::PlayerState>(message) && bytes > limits.playerStateBytes)
    Add("size.over-budget",
        std::format("PlayerState is {} bytes (budget {})", bytes, limits.playerStateBytes));
  if (!p::IsReliable(message) && bytes > limits.stateBytes)
    Hint("size.state-fragmented",
         std::format("{} is {} bytes: over a datagram, ENet sends it in reliable fragments", name,
                     bytes));
}

void Referee::CheckSequence(p::PlayerId from, const p::Message &message) {
  std::optional<std::pair<p::PlayerId, std::uint32_t>> seq;
  if (const auto *state = std::get_if<p::PlayerState>(&message))
    seq = {state->player, state->seq};
  else if (const auto *pose = std::get_if<p::PoseState>(&message))
    seq = {pose->player, pose->seq};
  else if (const auto *vehicle = std::get_if<p::VehicleState>(&message))
    seq = {vehicle->player, vehicle->seq};
  else if (const auto *shot = std::get_if<p::Shot>(&message))
    seq = {shot->player, shot->seq};
  else if (const auto *cue = std::get_if<p::Cue>(&message))
    seq = {cue->player, cue->seq};
  else if (const auto *cars = std::get_if<p::TrafficStates>(&message))
    seq = {from, cars->seq};
  else if (const auto *fire = std::get_if<p::MountedFire>(&message))
    seq = {fire->player, fire->seq};
  else if (const auto *aim = std::get_if<p::GunnerAim>(&message))
    seq = {aim->player, aim->seq};
  else if (const auto *view = std::get_if<p::OpticsView>(&message))
    seq = {view->player == p::kNoPlayer ? from : view->player, view->camera.seq};
  // Each owner numbers its NPCs' states (a host its own and those it relays).
  else if (const auto *motion = std::get_if<p::NpcMotion>(&message))
    seq = {from, motion->seq};
  else if (const auto *npcs = std::get_if<p::NpcStates>(&message))
    seq = {from, npcs->seq};
  else if (const auto *awareness = std::get_if<p::NpcAwareness>(&message))
    seq = {from, awareness->seq};
  if (!seq)
    return;
  const TypeAndPlayer key{message.index(), seq->first};
  const auto last = m_seqs.find(key);
  // Sequenced by ENet: an older one never arrives, so a repeat was sent
  // twice. (A 1 after more: a game that started again, back under its old
  // id; the others are told nothing of it. sim-fuzz --players 3.)
  // On a guest, of another guest's stream the host passes on, any number
  // back is that restart (its first ones may be lost: the stream is
  // unreliable); the same number again is a repeat.
  // A moving car's last state said again whole, stamp and all, a while
  // after: its driver's game is frozen (netcode::FrozenWatch). Sooner, it is
  // a double send, which the others would take for a freeze; later, one that
  // never ended (a save's load said the old car for 13 s).
  if (const auto *vehicle = std::get_if<p::VehicleState>(&message)) {
    constexpr auto kSoonest = netcode::FrozenWatch::kAfterUs - 50'000;
    auto &[said, saidUs] = m_carSaid[vehicle->player];
    if (last != m_seqs.end() && last->second == vehicle->seq && said == *vehicle) {
      const auto &v = vehicle->velocity;
      const auto age =
          m_hostNowUs > vehicle->timeUs ? m_hostNowUs - vehicle->timeUs : m_nowUs - saidUs;
      if (std::hypot(v.x, v.y, v.z) > netcode::FrozenWatch::kMovingMs && age >= kSoonest &&
          age <= netcode::FrozenWatch::kLatestUs)
        return;
    } else {
      said = *vehicle;
      saidUs = m_nowUs;
    }
  }
  const bool again = last != m_seqs.end() && ((seq->second == 1 && last->second > 1) ||
                                              (!m_host && seq->first != m_hostPlayer &&
                                               seq->first != from && seq->second != last->second));
  if (last != m_seqs.end() && !again && NotNewer(seq->second, last->second))
    Add("oneshot.seq-repeated",
        std::format("{} {} of player {} after {}: sent twice, or numbered backwards",
                    p::NameOf(message), seq->second, seq->first, last->second));
  m_seqs[key] = seq->second;
}

// An NPC's strike or effect (kStrikeByNpc, combat.md "Hits between NPCs")
// is made by an NPC its striker's game runs: one of its own range, one the
// session gave it, or one it ran a moment ago (its hit crossed the
// hand-over); a vehicle's by a world vehicle that game runs (or ran a
// moment ago). A device's names none: the host runs every device, and a
// guest's copy fires alone where the host's game runs none.
void Referee::CheckNpcStriker(p::PlayerId striker, std::uint16_t by, p::NpcId attacker,
                              std::uint64_t source, p::NpcId npc) {
  if (striker == p::kNoPlayer)
    return;
  // (A guest, of an NPC it is shown: one gone from its view may change hands
  // without a word to it. sim-fuzz --mix, seed 90762: handed to the striker
  // by a player linked with us, the striker not.)
  const auto known = m_npcs.find(attacker);
  if ((by & p::kStrikeByNpc) && attacker != 0 && known != m_npcs.end() &&
      (m_host || known->second.live)) {
    if (OwnerOf(attacker) != striker && regions::Announcer(attacker) != striker &&
        !NpcRanBy(attacker, striker, LagUs()))
      Add("authority.not-yours",
          std::format("player {}'s NPC strike on npc {} names npc {}, which player {} runs",
                      striker, npc, attacker, OwnerOf(attacker)));
  }
  if ((by & p::kStrikeByVehicle) && source != 0) {
    const auto car = static_cast<p::TrafficId>(source);
    if (CarOwnerOf(car) != striker && p::TrafficOwner(car) != striker &&
        !CarRanBy(car, striker, LagUs()))
      Add("authority.not-yours",
          std::format("player {}'s vehicle strike on npc {} names vehicle {:#x}, which player {} "
                      "runs",
                      striker, npc, car, CarOwnerOf(car)));
  }
}

void Referee::CheckOneShot(p::PlayerId from, const p::Message &message,
                           const std::vector<std::byte> &bytes) {
  if (!IsAny<p::NpcStrike, p::NpcHit, p::AreaHit, p::PlayerHit, p::ShotHit, p::NpcWound>(message))
    return;
  auto &last = m_lastOneShot[{message.index(), from}];
  if (last.first == bytes && m_nowUs - last.second < 30'000)
    Hint("oneshot.duplicate", std::format("{} from player {} twice, byte for byte, within 30 ms",
                                          p::NameOf(message), from));
  last = {bytes, m_nowUs};
}

// A thrown object ends once: exploded, or gone (released, picked up); a
// knife may stick first, once, and go when its owner picks it up
// (combat-coverage.md, "Throws"). The thrower is the message's player (the
// host stamps a guest's), else the sender.
void Referee::CheckThrow(p::PlayerId from, const p::Message &message) {
  const auto *end = std::get_if<p::ThrowEnd>(&message);
  if (!end)
    return;
  // (A clock fed out of order, as the tests do, keeps them.)
  std::erase_if(m_throwEnds, [&](const auto &entry) {
    return entry.second.second + 60 * 1'000'000ull < m_nowUs;
  });
  const auto thrower = end->player != p::kNoPlayer ? end->player : from;
  const auto [it, fresh] = m_throwEnds.try_emplace({thrower, end->id}, end->how, m_nowUs);
  if (fresh)
    return;
  const auto before = it->second.first;
  if (before == p::ThrowEndKind::Stuck && end->how != p::ThrowEndKind::Stuck) {
    it->second = {end->how, m_nowUs};
    return;
  }
  Add("oneshot.throw-end-twice",
      std::format("player {}'s throw {} ended again ({} after {})", thrower, end->id,
                  static_cast<int>(end->how), static_cast<int>(before)));
}

// A player's kept word is numbered by its game (its endpoint counts each
// change): an older one never follows a newer on its reliable channel, and
// one number is one word (a resync repeats it as it was). A game that starts
// again counts from 1; 0 is the host's own "none" for a player who left.
void Referee::CheckRevision(p::PlayerId from, const p::Message &message) {
  std::optional<std::pair<p::PlayerId, std::uint32_t>> numbered;
  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::Presence> || std::is_same_v<M, p::Heat> ||
                      std::is_same_v<M, p::Link> || std::is_same_v<M, p::Waypoint> ||
                      std::is_same_v<M, p::StatusVisuals> || std::is_same_v<M, p::Stealth> ||
                      std::is_same_v<M, p::VehicleCombat>)
          numbered = {m.player != p::kNoPlayer ? m.player : from, m.revision};
        else if constexpr (std::is_same_v<M, p::VehicleDamage> || std::is_same_v<M, p::Gunner>) {
          // A player's car is its player's to number (a shared vehicle's
          // owner changes with its area, and counts on its own).
          if (!p::IsStreetCar(m.vehicle))
            numbered = {m.vehicle, m.revision};
        }
      },
      message);
  if (!numbered || numbered->second == 0)
    return;
  const auto [subject, revision] = *numbered;
  auto bytes = p::Encode(message);
  const auto [it, fresh] = m_revisions.try_emplace({message.index(), subject}, revision, bytes);
  if (fresh)
    return;
  auto &[last, said] = it->second;
  if (revision == last && said != bytes && revision != 1)
    Add("revision.reused",
        std::format("{} {} of {} {} says another thing than before", p::NameOf(message), revision,
                    std::holds_alternative<p::VehicleDamage>(message) ||
                            std::holds_alternative<p::Gunner>(message)
                        ? "vehicle"
                        : "player",
                    subject));
  else if (revision != last && NotNewer(revision, last) && revision != 1)
    Add("revision.backwards", std::format("{} of {} went from revision {} back to {}",
                                          p::NameOf(message), subject, last, revision));
  if (!NotNewer(revision, last) || revision == 1) {
    last = revision;
    said = std::move(bytes);
  }
}

void Referee::CheckListen(p::PlayerId owner, const p::Message &message, const char *name) {
  // scene-replay.md §14: a line of the owner's scene now, by its V or an
  // actor of it; a body of an actor of it (a moment's grace after its end:
  // a body rides another channel); a cast of NPCs we were told of.
  const auto scene = m_listen.find(owner);
  if (const auto *said = std::get_if<p::ListenScene>(&message)) {
    if (said->scene == 0) {
      if (scene != m_listen.end() && scene->second.play == said->play) {
        m_listen.erase(scene);
        m_listenEndedUs[owner] = m_nowUs;
      }
      return;
    }
    for (const auto &actor : said->actors) {
      NeedNpc(actor.npc, name);
      m_listenCastUs[{owner, actor.npc}] = m_nowUs;
    }
    // A body that overtook the word that cast it (another channel) is its.
    std::erase_if(m_listenEarly, [&](const auto &early) {
      return early.first.first == owner &&
             std::ranges::any_of(
                 said->actors, [&](const auto &actor) { return actor.npc == early.first.second; });
    });
    m_listen[owner] = *said;
    return;
  }
  const auto casts = [&](p::NpcId npc) {
    return scene != m_listen.end() &&
           std::ranges::any_of(scene->second.actors, [&](const auto &a) { return a.npc == npc; });
  };
  if (const auto *line = std::get_if<p::ListenLine>(&message)) {
    if (scene == m_listen.end() || scene->second.play != line->play)
      Add("listen.no-scene", std::format("player {}'s line {:#x} of play {}, a scene we never "
                                         "heard of",
                                         owner, line->line, line->play));
    if (line->speakerPlayer != p::kNoPlayer && line->speakerPlayer != owner)
      Add("listen.not-owner",
          std::format("player {}'s scene spoke for player {}'s V", owner, line->speakerPlayer));
    else if ((line->flags & p::kListenPicked) && line->speakerPlayer != owner)
      Add("listen.not-owner",
          std::format("player {}'s pick {:#x} named no V of its", owner, line->line));
    if (line->speaker != 0 && !casts(line->speaker))
      Add("listen.not-cast", std::format("player {}'s line {:#x} by npc {}, not of its scene",
                                         owner, line->line, line->speaker));
    return;
  }
  // A body or a face (ListenRig, ListenTracks) of an actor of it.
  p::NpcId actor = 0;
  if (const auto *pose = std::get_if<p::ListenPose>(&message))
    actor = pose->npc;
  else if (const auto *rig = std::get_if<p::ListenRig>(&message))
    actor = rig->rig.npc;
  else if (const auto *tracks = std::get_if<p::ListenTracks>(&message))
    actor = tracks->tracks.npc;
  if (actor != 0 && !casts(actor)) {
    // (A body rides another channel than the cast: one of an actor that
    // just left it, or that overtook the word casting it, is its.)
    const auto ended = m_listenEndedUs.find(owner);
    const auto cast = m_listenCastUs.find({owner, actor});
    const bool late = (ended != m_listenEndedUs.end() && m_nowUs - ended->second <= 1'000'000) ||
                      (cast != m_listenCastUs.end() && m_nowUs - cast->second <= 1'000'000);
    if (!late)
      m_listenEarly.try_emplace({owner, actor}, m_nowUs);
  }
}

// A body its owner cannot read (regions.md §5): asked by the game that runs its
// NPC alone; answered by another, only when asked, once each.
void Referee::CheckSeen(p::PlayerId from, const p::CorpseSeen &seen) {
  NeedNpc(seen.npc, "CorpseSeen");
  const bool owns = OwnerOf(seen.npc) == from || NpcRanBy(seen.npc, from, LagUs());
  if (seen.bodies.empty()) {
    if (!owns)
      Add("authority.not-owner",
          std::format("player {} asks how npc {}'s body lies, which player {} runs", from, seen.npc,
                      OwnerOf(seen.npc)));
    m_restAsked[seen.npc].clear();
    return;
  }
  const auto asked = m_restAsked.find(seen.npc);
  if (OwnerOf(seen.npc) == from)
    Add("authority.own-state-back",
        std::format("player {} answers how its own npc {}'s body lies", from, seen.npc));
  else if (asked == m_restAsked.end())
    Add("reply.unasked",
        std::format("player {} says how npc {}'s body lies, and nobody asked", from, seen.npc));
  else if (!asked->second.insert(from).second)
    Add("oneshot.corpse-seen-twice",
        std::format("player {} says twice how npc {}'s body lies", from, seen.npc));
}

void Referee::FromGuest(p::PlayerId from, const p::Message &message) {
  const auto &limits = m_options.limits;
  const char *name = p::NameOf(message);
  if (const auto *seen = std::get_if<p::CorpseSeen>(&message))
    CheckSeen(from, *seen);
  if (std::holds_alternative<p::ListenScene>(message) ||
      std::holds_alternative<p::ListenLine>(message) ||
      std::holds_alternative<p::ListenPose>(message) ||
      std::holds_alternative<p::ListenRig>(message) ||
      std::holds_alternative<p::ListenTracks>(message))
    CheckListen(from, message, name);
  const auto life = m_lives.find(from);
  const bool lying = life != m_lives.end() && life->second.life != p::Life::Up &&
                     m_nowUs - life->second.sinceUs > limits.downGraceUs;
  const auto whileDown = [&](const char *what) {
    if (!lying)
      return;
    // Its V's way up (Vitals) rides the Event channel, a shot the State
    // channel: a Vitals lost and sent again comes after the shots that
    // follow it (sim-fuzz --players 4, seed 6019: a chaos guest up again and
    // firing 0.25 s before its Vitals came). Told once it kept acting that
    // long with no life said.
    if (m_lossy) {
      const auto first = m_actingDownUs.try_emplace(from, m_nowUs).first->second;
      if (m_nowUs - first < LagUs())
        return;
    }
    Add("authority.acting-while-down",
        std::format("player {} {} while its V is {}", from, what,
                    life->second.life == p::Life::Down ? "down" : "out"));
  };

  if (const auto *hit = std::get_if<p::NpcHit>(&message)) {
    NeedNpc(hit->npc, name);
  } else if (const auto *damage = std::get_if<p::VehicleDamage>(&message);
             damage && !p::IsStreetCar(damage->vehicle)) {
    // A player's car is its player's game's (vehicle-combat.md): its damage too.
    if (damage->vehicle != from)
      Add("authority.not-owner",
          std::format("player {} said how player {}'s car is damaged: its owner's game says that",
                      from, damage->vehicle));
  } else if (const auto *crime = std::get_if<p::Crime>(&message)) {
    // The word of the game that runs the witness or the officer on another's
    // V: a game never blames its own.
    if (crime->player == from)
      Add("authority.own-state-back",
          std::format("player {} reported its own V's crime: its game scores those itself", from));
    NeedPlayer(crime->player, name);
  } else if (const auto *defended = std::get_if<p::Defended>(&message)) {
    // A block or a parry answers an attack of that NPC on that V, as late as
    // the attack's way there and the answer's back (5.8 s over a cut of 4.3:
    // sim-fuzz --mix, seed 20044).
    NeedNpc(defended->npc, name);
    const auto it = m_attacks.find({defended->npc, from});
    if (it == m_attacks.end() || m_nowUs - it->second > LagUs())
      Add("reply.unasked", std::format("player {} defended against npc {}, which never attacked "
                                       "its V",
                                       from, defended->npc));
  } else if (const auto *traced = std::get_if<p::HackTraced>(&message)) {
    // A trace runs to its end on the V it was uploaded to.
    NeedNpc(traced->npc, name);
    const auto it = m_traces.find({traced->npc, from});
    if (it == m_traces.end() || m_nowUs - it->second > kTraceEndUs)
      Add("reply.unasked",
          std::format("player {} says npc {}'s trace ran on its V, and it never traced it", from,
                      traced->npc));
  } else if (const auto *done = std::get_if<p::HackDone>(&message)) {
    // A hack runs to its end on the V it was uploaded to (a trace the
    // longest: kTraceEndUs).
    NeedNpc(done->npc, name);
    const auto it = m_hacks.find({done->npc, from});
    if (it == m_hacks.end() || m_nowUs - it->second > kTraceEndUs)
      Add("reply.unasked",
          std::format("player {} says npc {}'s hack ran on its V, and it never hacked it", from,
                      done->npc));
  } else if (const auto *vendor = std::get_if<p::NpcVendor>(&message);
             vendor && (vendor->flags & p::kVendorDead)) {
    Add("authority.host-only",
        std::format("player {} said a vendor died: the host derives that from its NPC's end",
                    from));
  } else if (const auto *trade = std::get_if<p::Trade>(&message)) {
    // A player numbers its own trades; it applies what the host committed to it.
    if (trade->verb == p::TradeVerb::Request && p::TradeAsker(trade->id) != from)
      Add("authority.not-yours",
          std::format("player {} asked for trade {:#x}, which is player {}'s to number", from,
                      trade->id, p::TradeAsker(trade->id)));
    if (trade->verb == p::TradeVerb::Applied && !m_commits.contains({from, trade->id}))
      Add("reply.unasked",
          std::format("player {} applied trade {:#x}, which we never committed to it", from,
                      trade->id));
    NeedPlayer(trade->to, name);
  } else if (const auto *state = std::get_if<p::StoryState>(&message);
             state && (state->flags & (p::kStoryMoment | p::kStoryWatch))) {
    // The story's moments are the host's V's (story.md, "Spectating").
    Add("authority.host-only",
        std::format("player {} says its V is in a scripted moment: only the host's is", from));
  } else if (const auto *state = std::get_if<p::StoryState>(&message);
             state && (state->flags & p::kStoryNoFastTravel)) {
    // The quest's locks are the host's (a guest's own story is frozen).
    Add("authority.host-only",
        std::format("player {} says its quest blocks fast travel: only the host's quest counts",
                    from));
  } else if (const auto *breach = std::get_if<p::Breach>(&message)) {
    // Granting a breach and passing it on is the host's word.
    if (breach->flags & p::kBreachApply)
      Add("authority.host-only",
          std::format("player {} sent a granted breach: only the host passes breaches on", from));
    if (breach->npc != 0)
      NeedNpc(breach->npc, name);
    if (breach->entity == 0 && breach->npc == 0)
      Add("value.range", std::format("player {} breached nothing (no network, no NPC)", from));
    whileDown("breaches a network");
  } else if (const auto *strike = std::get_if<p::NpcStrike>(&message)) {
    NeedNpc(strike->npc, name);
    CheckNpcStriker(from, static_cast<std::uint16_t>(strike->flags & p::kStrikeBy),
                    strike->attacker, strike->source, strike->npc);
  } else if (const auto *effect = std::get_if<p::NpcEffect>(&message)) {
    NeedNpc(effect->npc, name);
    CheckNpcStriker(from, effect->by, effect->attacker, effect->source, effect->npc);
  } else if (const auto *shotHit = std::get_if<p::ShotHit>(&message)) {
    NeedNpc(shotHit->npc, name);
  } else if (const auto *hack = std::get_if<p::NpcHack>(&message)) {
    NeedNpc(hack->npc, name);
    whileDown("uploads a quickhack");
  } else if (const auto *action = std::get_if<p::NpcAction>(&message)) {
    NeedNpc(action->npc, name);
    if (action->kind == p::NpcActionKind::Grab || action->kind == p::NpcActionKind::PickUp ||
        action->kind == p::NpcActionKind::Finisher)
      whileDown("grabs an NPC");
  } else if (const auto *shot = std::get_if<p::Shot>(&message)) {
    if (Fires(*shot))
      whileDown("fires");
  } else if (const auto *revive = std::get_if<p::Revive>(&message)) {
    NeedPlayer(revive->target, name);
    if (revive->target == from) {
      Add("authority.revive-self", std::format("player {} revives its own V", from));
    } else if (revive->step == p::ReviveStep::Start) {
      whileDown("revives someone");
      const auto target = m_lives.find(revive->target);
      const bool down = target != m_lives.end() && target->second.life == p::Life::Down;
      const auto was = m_wasDownUs.find(revive->target);
      if (!down && (was == m_wasDownUs.end() || m_nowUs - was->second > LagUs()) &&
          m_everPlayers.contains(revive->target))
        Add("authority.revive-not-down",
            std::format("player {} revives player {}, whose V is not down", from, revive->target));
    }
  } else if (const auto *carHack = std::get_if<p::VehicleHack>(&message)) {
    NeedPlayer(carHack->driver, name);
  } else if (const auto *area = std::get_if<p::AreaHit>(&message)) {
    NeedPlayer(area->player, name);
  } else if (const auto *offer = std::get_if<p::Regroup>(&message)) {
    NeedPlayer(offer->to, name);
  } else if (const auto *decline = std::get_if<p::LinkDecline>(&message)) {
    NeedPlayer(decline->to, name);
  } else if (const auto *answer = std::get_if<p::RegroupAnswer>(&message)) {
    NeedPlayer(answer->to, name);
    if (answer->to == m_self && answer->offer > m_offers)
      Add("ids.unknown-offer", std::format("player {} answers our regroup offer {}, and we made {}",
                                           from, answer->offer, m_offers));
  } else if (const auto *seat = std::get_if<p::Seat>(&message)) {
    NeedPlayer(seat->owner, name);
    if (RemoteSeatOfAnother(*seat))
      Add("authority.vehicle-not-yours",
          std::format("player {} drives player {}'s car remotely: only its own", from,
                      seat->owner));
  } else if (const auto *boss = std::get_if<p::BossState>(&message)) {
    NeedAlive(boss->npc, name);
  } else if (const auto *kill = std::get_if<p::ScriptedKill>(&message)) {
    NeedAlive(kill->npc, name);
    // Its own V's scripted kill is its own game's already.
    if (kill->player == from)
      Add("authority.own-state-back",
          std::format("player {} sent its own V's scripted kill: its game did it", from));
  } else if (const auto *item = std::get_if<p::WorldItem>(&message)) {
    if (!m_dropTokens.insert({from, item->token}).second)
      Add("oneshot.drop-twice",
          std::format("player {} dropped its bag {} twice", from, item->token));
  } else if (const auto *taken = std::get_if<p::WorldItemTaken>(&message)) {
    const auto known = m_items.find(taken->id);
    if (known == m_items.end() || taken->stack >= known->second.size())
      Add("ids.unknown-item", std::format("player {} claims stack {} of world item {}, which "
                                          "never lay in the world",
                                          from, taken->stack, taken->id));
  } else if (const auto *loot = std::get_if<p::LootTaken>(&message)) {
    if (!m_loot.contains(loot->what))
      Add("ids.unknown-loot",
          std::format("player {} claims {:#x} of thing {}:{:#x}, which no list names", from,
                      loot->item.record, static_cast<int>(loot->what.kind), loot->what.id));
  } else if (const auto *resync = std::get_if<p::ResyncRequest>(&message)) {
    for (std::uint8_t bit = 0; bit < 4; ++bit) {
      if (!(resync->domains & (1u << bit)))
        continue;
      auto &times = m_resyncs[{from, bit}];
      times.push_back(m_nowUs);
      while (m_nowUs - times.front() > 3 * limits.digestGraceUs / 2)
        times.pop_front();
      // The same domain again and again: the resync does not heal it.
      if (times.size() == 4 && !m_options.faulty)
        Add("digest.resync-loop",
            std::format("player {} asked for domain {} four times in {:.0f} s: our resync does "
                        "not bring it back in step",
                        from, 1u << bit, static_cast<double>(m_nowUs - times.front()) / 1e6));
    }
    auto &all = m_resyncs[{from, 0xFF}];
    all.push_back(m_nowUs);
    while (m_nowUs - all.front() > 10'000'000)
      all.pop_front();
    if (all.size() == limits.resyncsPer10s + 1)
      Add("rate.over-budget",
          std::format("ResyncRequest {} times in 10 s from player {}", all.size(), from));
  } else if (const auto *epoch = std::get_if<p::Epoch>(&message)) {
    if (epoch->seenHost > m_ourEpoch)
      Add("epoch.unknown", std::format("player {} has seen our epoch {}, and we are in {}", from,
                                       epoch->seenHost, m_ourEpoch));
    if (epoch->seenHost >= m_ourEpoch)
      m_epochOwed.erase(from);
    auto &last = m_epochs[from];
    if (epoch->epoch < last && epoch->reason != p::kEpochJoin)
      Add("epoch.backwards",
          std::format("player {}'s epoch went from {} back to {}", from, last, epoch->epoch));
    last = epoch->epoch;
  }
}

void Referee::FromHost(const p::Message &message, const p::Digest *ours) {
  const auto &limits = m_options.limits;
  const char *name = p::NameOf(message);
  const auto notOurs = [&](p::PlayerId subject) {
    if (subject == m_self)
      Add("authority.own-state-back",
          std::format("the host sent us our own {}: our game is its owner", name));
    else
      NeedPlayer(subject, name);
  };
  const auto forUs = [&](p::PlayerId target) {
    if (target != m_self)
      Add("authority.misdelivered",
          std::format("{} for player {} came to us (player {})", name, target, m_self));
  };

  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::Breach>) {
          // Another player's breach, granted, for the NPCs our game runs:
          // of its network, or the one it breached (ours).
          notOurs(m.player);
          if (!(m.flags & p::kBreachApply))
            Add("breach.ungranted",
                std::format("the host passed on player {}'s breach without granting it", m.player));
          if (m.entity == 0 && m.npc != 0 && OwnerOf(m.npc) != m_self)
            Add("authority.not-owner",
                std::format("the host passed us a breach of npc {}, which player {} runs", m.npc,
                            OwnerOf(m.npc)));
          if (m.entity != 0 && !(m.flags & p::kBreachFailed)) {
            const auto [first, fresh] = m_breached.emplace(std::pair{m.entity, m.cls}, m.player);
            if (!fresh && first->second != m.player)
              Add("oneshot.breach-twice",
                  std::format("network {:x} breached by player {} and by player {}", m.entity,
                              first->second, m.player));
          }
        } else if constexpr (std::is_same_v<M, p::Trade> || std::is_same_v<M, p::TradeOffer>) {
          // A trade we are in: one we asked, or one we are asked into now.
          const auto *trade = std::get_if<p::Trade>(&message);
          if (trade && trade->verb == p::TradeVerb::Request) {
            forUs(trade->to);
            notOurs(trade->from);
            m_trades.insert(m.id);
          } else if (!m_trades.contains(m.id) && !(trade && trade->verb == p::TradeVerb::Close)) {
            // (A close may answer a request of the other's that never
            // reached us: lost, or sent as we joined.)
            Add("ids.unknown-trade",
                std::format("the host sent {} of trade {:#x}, which we are not in", name, m.id));
          }
        } else if constexpr (std::is_same_v<M, p::TradeCommit>) {
          // To each party, naming both offers: one of them ours.
          if (m.first.player != m_self && m.second.player != m_self)
            Add("authority.misdelivered",
                std::format("the commit of trade {:#x} between players {} and {} came to us", m.id,
                            m.first.player, m.second.player));
          // (A game back from a crash under its old id is handed the commit
          // of what its former self agreed: decided, it stands. sim-fuzz
          // seed 177, 2026-12-13.)
          // (A trade cut off goes on as its other party comes back, at any time.)
          else if (m.hold)
            m_trades.insert(m.id);
          else if (!m_trades.contains(m.id) && m_nowUs - m_welcomedUs > 30'000'000)
            Add("ids.unknown-trade",
                std::format("the host committed trade {:#x}, which we are not in", m.id));
        } else if constexpr (std::is_same_v<M, p::TimeSkip>) {
          // Another player's request, passed on for our answer.
          notOurs(m.from);
        } else if constexpr (std::is_same_v<M, p::TimeSkipVote>) {
          // An answer to our request, ours only.
          forUs(m.asker);
          NeedPlayer(m.from, name);
          if (m.asker == m_self && !m_skipsAsked.contains(m.request))
            Add("reply.unasked",
                std::format("player {} answered our time skip {}, which we never asked", m.from,
                            m.request));
        } else if constexpr (std::is_same_v<M, p::TimeSkipResult>) {
          NeedPlayer(m.asker, name);
          NeedPlayer(m.by, name);
          if (m.asker == m_self && !m_skipsAsked.contains(m.request))
            Add("reply.unasked",
                std::format("the host ended our time skip {}, which we never asked", m.request));
        } else if constexpr (std::is_same_v<M, p::Link>) {
          notOurs(m.player);
          m_links[m.player] = {m, m_nowUs};
        } else if constexpr (std::is_same_v<M, p::Tag>) {
          // Outlined only for the players linked with its sender: both
          // consent (comms.md), as each last said (a change in flight aside).
          notOurs(m.from);
          const auto theirs = m_links.find(m.from);
          const auto ours = m_links.find(m_self);
          const bool settled =
              (theirs == m_links.end() || m_nowUs - theirs->second.second > 2'000'000) &&
              (ours == m_links.end() || m_nowUs - ours->second.second > 2'000'000);
          const bool linked =
              comms::Consents(theirs == m_links.end() ? nullptr : &theirs->second.first, m_self) &&
              comms::Consents(ours == m_links.end() ? nullptr : &ours->second.first, m.from);
          if (settled && !linked)
            Add("authority.not-linked",
                std::format("player {}'s tag came to us, and we are not linked", m.from));
        } else if constexpr (std::is_same_v<M, p::OpticsView>) {
          // Another player's eyes, only while we look through them (our own
          // Activity names it) and our link holds: a view is private to
          // those who asked (a change in flight aside: the sender stops
          // when our Activity reaches it, a reliable message, as late as
          // Limits::reliableLagUs on a lossy link; a chaos guest's look over,
          // views still coming 2.6 s later, 2026-12-21).
          notOurs(m.player);
          const bool settled = m_nowUs - m_looksAtUs > std::max<std::uint64_t>(2'000'000, LagUs());
          const bool unwatched = settled && m.player != m_looksAt;
          if (unwatched)
            Add("optics.unwatched",
                std::format("player {}'s view came to us, and we look through {}", m.player,
                            m_looksAt == p::kNoPlayer ? std::string("nobody's eyes")
                                                      : std::format("player {}'s", m_looksAt)));
          const auto theirs = m_links.find(m.player);
          const auto ours = m_links.find(m_self);
          const bool linkSettled =
              (theirs == m_links.end() || m_nowUs - theirs->second.second > 2'000'000) &&
              (ours == m_links.end() || m_nowUs - ours->second.second > 2'000'000);
          const bool linked =
              comms::Consents(theirs == m_links.end() ? nullptr : &theirs->second.first, m_self) &&
              comms::Consents(ours == m_links.end() ? nullptr : &ours->second.first, m.player);
          // (Eyes we did not ask for are that rule's alone, in flight too.)
          if (m.player == m_looksAt && linkSettled && !linked)
            Add("authority.not-linked",
                std::format("player {}'s view came to us, and we are not linked", m.player));
        } else if constexpr (std::is_same_v<M, p::Mark> || std::is_same_v<M, p::Waypoint> ||
                             std::is_same_v<M, p::Presence> || std::is_same_v<M, p::Heat> ||
                             std::is_same_v<M, p::StatusVisuals> || std::is_same_v<M, p::CarLend> ||
                             std::is_same_v<M, p::Cue>) {
          // Another player's word, passed on; never ours back.
          if constexpr (std::is_same_v<M, p::Mark>)
            notOurs(m.from);
          else if constexpr (std::is_same_v<M, p::Heat>) {
            // "No longer wanted" is said to everyone when a player comes back
            // (as its pause and its time effect), ours too.
            if (m.stage != 0 || m.player != m_self)
              notOurs(m.player);
          } else
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::VehicleDamage>) {
          // Our own car's damage is our game's word.
          if (!p::IsStreetCar(m.vehicle) && m.vehicle == m_self)
            Add("authority.own-state-back",
                "the host sent us our own car's damage: our game is its owner");
          else if (!p::IsStreetCar(m.vehicle))
            NeedPlayer(m.vehicle, name);
        } else if constexpr (std::is_same_v<M, p::VehicleHit>) {
          // A hit on a player's car goes to that car's owner only.
          if (!p::IsStreetCar(m.vehicle))
            forUs(m.vehicle);
          NeedPlayer(m.player, name);
        } else if constexpr (std::is_same_v<M, p::VehicleBump>) {
          forUs(m.other);
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::VehicleExit> ||
                             std::is_same_v<M, p::VehicleCombat> ||
                             std::is_same_v<M, p::MountedFire> || std::is_same_v<M, p::GunnerAim>) {
          // Another V's word in a vehicle, passed on; never ours back.
          if constexpr (std::is_same_v<M, p::VehicleCombat>) {
            if (m.mode != p::SeatCombat::None || m.player != m_self)
              notOurs(m.player);
          } else {
            notOurs(m.player);
          }
        } else if constexpr (std::is_same_v<M, p::Gunner>) {
          NeedPlayer(m.gunner, name);
        } else if constexpr (std::is_same_v<M, p::Chase>) {
          NeedPlayer(m.target, name);
        } else if constexpr (std::is_same_v<M, p::Substitutes>) {
          // What another's game shows for our records: ours only.
          forUs(m.owner);
          NeedPlayer(m.seer, name);
        } else if constexpr (std::is_same_v<M, p::NpcReaction>) {
          // A reaction of an NPC we were told of, while it is shown to us.
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          NeedPlayer(m.by, name);
        } else if constexpr (std::is_same_v<M, p::NpcLevel> || std::is_same_v<M, p::NpcScale> ||
                             std::is_same_v<M, p::NpcPlaced>) {
          NeedNpc(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::NpcVendor>) {
          // A live vendor names its NPC; a death of one, its entity alone.
          if (m.flags & p::kVendorDead) {
            if (m.npc != 0)
              Add("value.range", std::format("a vendor's death names npc {}", m.npc));
          } else {
            NeedNpc(m.npc, name);
          }
        } else if constexpr (std::is_same_v<M, p::WorldRewound>) {
          // The host's save load: its count never goes back, the same load
          // said again (a resync, a late join) is the same, and the ledger's
          // order at it never goes back either. Its deaths up to that order
          // are forgotten: a later kill of one is a new entry.
          // (One that names no load is CheckValues'.)
          const bool back = p::Fits(m) && m_rewound &&
                            (m.loads < m_rewound->loads || m.deaths < m_rewound->deaths ||
                             (m.loads == m_rewound->loads && m.deaths != m_rewound->deaths));
          if (back)
            Add("ledger.rewound-back",
                std::format("the host's load {} (deaths to {}) after its load {} (deaths to {})",
                            m.loads, m.deaths, m_rewound->loads, m_rewound->deaths));
          else if (p::Fits(m) && (!m_rewound || m.loads > m_rewound->loads)) {
            m_rewound = m;
            std::erase_if(m_deaths,
                          [&](const auto &entry) { return entry.second.first <= m.deaths; });
          }
        } else if constexpr (std::is_same_v<M, p::DeathPose>) {
          // The body of a death the ledger holds (its pose follows its
          // death, never before it, never after the host forgot it).
          if (p::Fits(m) && !m_deaths.contains(m.entity))
            Add("ledger.unknown-pose",
                std::format("the host told us the body's rest of placed npc {:x}, no death of "
                            "the ledger",
                            m.entity));
        } else if constexpr (std::is_same_v<M, p::NpcDeath>) {
          // The ledger: one death per placed NPC, the host's order for it
          // never changing (a resync says the same again), never more than
          // the cap in play. (By whom: maybe a player that left before we
          // joined.) A knock-out becomes a death once, stamped anew, never
          // back (npcs.md, "Outcomes"). A host's save load forgot the deaths
          // before it (WorldRewound): none of them is said again.
          if (m_rewound && m.order != 0 && m.order <= m_rewound->deaths)
            Add("ledger.forgotten",
                std::format("the death of placed npc {:x}, number {}, was forgotten by the host's "
                            "load {} (deaths to {})",
                            m.entity, m.order, m_rewound->loads, m_rewound->deaths));
          const auto [known, fresh] = m_deaths.try_emplace(m.entity, m.order, m.flags);
          const auto [order, flags] = known->second;
          const bool killed = (flags & p::kDeathKnockedOut) != 0 &&
                              (m.flags & p::kDeathKnockedOut) == 0 && m.order > order;
          if (!fresh && killed)
            known->second = {m.order, m.flags};
          else if (!fresh && (order != m.order || flags != m.flags))
            Add("ledger.changed",
                std::format("the death of placed npc {:x} was number {} (flags {}) and is now "
                            "number {} (flags {})",
                            m.entity, order, flags, m.order, m.flags));
          if (fresh && m_deaths.size() > 2 * p::kMaxDeaths)
            Add("ledger.unbounded", std::format("the host told us {} deaths: its ledger keeps {}",
                                                m_deaths.size(), p::kMaxDeaths));
        } else if constexpr (std::is_same_v<M, p::BreachResult>) {
          const std::tuple key{m.entity, m.cls, m.npc};
          auto asked = m_breachesAsked.find(key);
          if (asked == m_breachesAsked.end() || asked->second == 0) {
            Add("reply.unasked", std::format("the host answered a breach of {:x} (npc {}) that we "
                                             "never made",
                                             m.entity, m.npc));
            return;
          }
          if (--asked->second == 0)
            m_breachesAsked.erase(asked);
          if (m.verdict == p::BreachVerdict::Granted && m.by != m_self)
            Add("authority.not-yours",
                std::format("the host granted our breach in the name of player {}", m.by));
          if (m.verdict == p::BreachVerdict::Granted && m.entity != 0) {
            const auto [first, fresh] = m_breached.emplace(std::pair{m.entity, m.cls}, m_self);
            if (!fresh && first->second != m_self)
              Add("oneshot.breach-twice",
                  std::format("network {:x} breached by player {} and by us", m.entity,
                              first->second));
          }
        } else if constexpr (std::is_same_v<M, p::Fracture>) {
          // What broke in a player's game, stamped by the host. Not checked:
          // our own comes back for the session's record, and a late joiner
          // hears breaks by players who left before it came (devices.md,
          // "Glass and breakable scenery").
        } else if constexpr (std::is_same_v<M, p::TurretHands>) {
          // A turret in another player's hands; never our own back. Never
          // one we hold: the host keeps one holder per turret, first come.
          notOurs(m.player);
          if (const auto held = m_turretsHeld.find(m.entity);
              held != m_turretsHeld.end() && !(m.flags & p::kHandsLetGo) &&
              m_nowUs - held->second.firstUs > std::max(kTurretOursUs, LagUs()) &&
              m_nowUs - held->second.lastUs < kTurretQuietUs && m.player != m_self)
            Add("authority.turret-two-hands",
                std::format("the host passed on player {}'s hands on turret {:x}, which we have "
                            "held for {:.1f} s",
                            m.player, m.entity,
                            static_cast<double>(m_nowUs - held->second.firstUs) / 1e6));
        } else if constexpr (std::is_same_v<M, p::HitTaken>) {
          // A hit another player's V took; never our own back. (Its NPC
          // may overtake its spawn on the State channel: not checked.)
          notOurs(m.player);
          if (m.by == p::HitBy::Player && m.attacker != m_self)
            NeedPlayer(m.attacker, name);
        } else if constexpr (std::is_same_v<M, p::TurretBusy>) {
          // Our claim refused: another player holds a turret we claimed.
          notOurs(m.holder);
          m_turretsHeld.erase(m.entity);
          if (!m_turretsClaimed.contains(m.entity))
            Add("reply.unasked",
                std::format("the host refused us turret {:x}, which we never claimed", m.entity));
        } else if constexpr (std::is_same_v<M, p::DeviceFire>) {
          // The host's turret's target: a player of the session (an NPC's
          // shot may overtake its spawn on the State channel: not checked).
          if (m.target.kind == p::TargetKind::Player)
            NeedPlayer(static_cast<p::PlayerId>(m.target.id), name);
          // A turret's doing in a guest's name: that guest speaks for its
          // turrets, apart from the host, and is never us (v56).
          if (m.kind <= p::DeviceFireKind::Shot && m.player != p::kNoPlayer &&
              (m.player == m_self || !ApartFromHost(m.player)))
            Add("authority.turret-speaker",
                std::format("the host passed us player {}'s word on turret {:x}, a game that does "
                            "not speak for it",
                            m.player, m.entity));
        } else if constexpr (std::is_same_v<M, p::Roster>) {
          std::set<p::PlayerId> ids;
          for (const auto &player : m.players)
            if (!ids.insert(player.id).second)
              Add("roster.broken", std::format("player {} is twice in the roster", player.id));
          if (!ids.contains(m_self) || !ids.contains(m_hostPlayer)) {
            std::string listed;
            for (const auto id : ids)
              listed += std::format(" {}", id);
            Add("roster.broken", std::format("a roster of players{} without us (player {}) or the "
                                             "host (player {})",
                                             listed, m_self, m_hostPlayer));
          }
          if (ids.size() > 1 + kMaxGuests)
            Add("roster.broken", std::format("{} players in the roster", ids.size()));
        } else if constexpr (std::is_same_v<M, p::PlayerAway>) {
          // A guest of the roster: never the host, never ourselves (we are
          // here to hear it).
          if (m.player == m_self || m.player == m_hostPlayer || !m_players.contains(m.player))
            Add("away.broken", std::format("player {} said {} (us {}, host {}, {} the roster)",
                                           m.player, m.away ? "away" : "back", m_self, m_hostPlayer,
                                           m_players.contains(m.player) ? "in" : "not in"));
        } else if constexpr (std::is_same_v<M, p::PlayerSilent>) {
          // As PlayerAway: a guest of the roster, never the one who hears it.
          if (m.player == m_self || m.player == m_hostPlayer || !m_players.contains(m.player))
            Add("silent.broken",
                std::format("player {} said {} (us {}, host {}, {} the roster)", m.player,
                            m.silent ? "silent" : "heard", m_self, m_hostPlayer,
                            m_players.contains(m.player) ? "in" : "not in"));
        } else if constexpr (std::is_same_v<M, p::PlayerState> || std::is_same_v<M, p::PoseState> ||
                             std::is_same_v<M, p::Shot>) {
          // State channel: it may overtake the roster that brings its player.
          if (m.player == m_self)
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::VehicleState>) {
          if (m.player == m_self)
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::Appearance> || std::is_same_v<M, p::Held> ||
                             std::is_same_v<M, p::VehicleRadio> || std::is_same_v<M, p::Stealth> ||
                             std::is_same_v<M, p::Transit> || std::is_same_v<M, p::ChoiceCursor>) {
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::StoryGates>) {
          // Every player's own word, passed on: never ours sent back.
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::QuestObjectives>) {
          // The host's journal: its objectives' counters and pins.
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format(
                    "quest objectives said to be player {}'s: only the host's story has them",
                    m.player));
        } else if constexpr (std::is_same_v<M, p::StoryProgress>) {
          // The host's story mark.
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("a story mark said to be player {}'s: only the host's story has one",
                            m.player));
        } else if constexpr (std::is_same_v<M, p::WorldPrefabs>) {
          // The host's world: what its own quests loaded.
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("world prefabs said to be player {}'s: only the host's world has them",
                            m.player));
        } else if constexpr (std::is_same_v<M, p::HostWorld>) {
          // The host's world: what its own story's progress set.
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format(
                    "the host's world said to be player {}'s: only the host's story sets it",
                    m.player));
        } else if constexpr (std::is_same_v<M, p::HostWorldNodes>) {
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("the host's world nodes said to be player {}'s: only the host's story "
                            "sets them",
                            m.player));
        } else if constexpr (std::is_same_v<M, p::OpenWorldDone>) {
          // The host's world: the activities its own game finished. Done
          // should stay done (a hint: its map's pins are what it reads, and
          // the whole set may come back as none).
          if (m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("open-world activities said to be player {}'s: only the host's world "
                            "decides them",
                            m.player));
          const std::set<std::uint32_t> now(m.markers.begin(), m.markers.end());
          if (m.markers.size() < p::kMaxOpenWorldDone)
            for (const auto marker : m_openWorld)
              if (!now.contains(marker)) {
                Hint("story.undone",
                     std::format("the host's open-world activity {:#x} was done and is no longer",
                                 marker));
                break;
              }
          m_openWorld = now;
          // A running pin (an airdrop) has no phase: it is never done too.
          for (const auto &pin : m.active)
            if (now.contains(pin.marker)) {
              Add("story.active-done",
                  std::format("the host's open-world pin {:#x} said running and done at once",
                              pin.marker));
              break;
            }
        } else if constexpr (std::is_same_v<M, p::HostCard>) {
          // One host, one ID: the same card again changes nothing. (No ID
          // at all is value.range.)
          if (std::ranges::any_of(m.id, [](std::uint8_t b) { return b != 0; })) {
            if (m_hostCard && *m_hostCard != m)
              Add("ids.host-card-changed", "the host's card changed within one session");
            m_hostCard = m;
          }
        } else if constexpr (std::is_same_v<M, p::StoryState>) {
          notOurs(m.player);
          // A moment is the host's V's; a spectator is a guest watching it.
          if ((m.flags & (p::kStoryMoment | p::kStoryWatch)) && m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("player {} is said to be in a scripted moment: only the host's V is",
                            m.player));
          if ((m.flags & p::kStorySpectating) && m.player == m_hostPlayer)
            Add("value.range", "the host is said to spectate its own moment");
          if ((m.flags & p::kStoryWatch) && !(m.flags & p::kStoryMoment))
            Add("value.range",
                std::format("player {} is said to be in a moment to watch, not in a moment",
                            m.player));
          // Fast travel blocked by the quest: the host's game's word.
          if ((m.flags & p::kStoryNoFastTravel) && m.player != m_hostPlayer)
            Add("authority.host-only",
                std::format("player {}'s quest is said to block fast travel: only the host's does",
                            m.player));
        } else if constexpr (std::is_same_v<M, p::Seat>) {
          notOurs(m.player);
          NeedPlayer(m.owner, name);
          if (RemoteSeatOfAnother(m))
            Add("authority.vehicle-not-yours",
                std::format("player {} drives player {}'s car remotely: only its own", m.player,
                            m.owner));
        } else if constexpr (std::is_same_v<M, p::Vitals>) {
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::Pause>) {
          // "No longer" is said to everyone when a player comes back.
          if (m.paused || m.player != m_self)
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::TimeEffect>) {
          if (m.abilities != 0 || m.player != m_self)
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::Elsewhere>) {
          if (m.place != p::Place::City || m.player != m_self)
            notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::PlayerHit>) {
          forUs(m.player);
          if (m.npc != 0) {
            NeedNpc(m.npc, name);
            NeedShown(m.npc, name);
          }
        } else if constexpr (std::is_same_v<M, p::QuestInteract>) {
          // The host's verdict on our own question, to us alone.
          forUs(m.player);
        } else if constexpr (std::is_same_v<M, p::PlayerHack>) {
          forUs(m.player);
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::NpcCue>) {
          forUs(m.player);
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::NpcShotAt>) {
          forUs(m.player);
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          if (!m_shotsAt.insert({m.npc, m.timeUs}).second)
            Add("oneshot.duplicate",
                std::format("npc {}'s shot at us of {} came twice", m.npc, m.timeUs));
        } else if constexpr (std::is_same_v<M, p::AreaHit>) {
          forUs(m.player);
          NeedPlayer(m.from, name);
        } else if constexpr (std::is_same_v<M, p::VehicleHack>) {
          forUs(m.driver);
          NeedPlayer(m.player, name);
        } else if constexpr (std::is_same_v<M, p::TrafficHack>) {
          // Another player's quickhack on a shared vehicle; never ours back.
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::DeviceHack>) {
          // Another player's quickhack on a device; never ours back, never a
          // second one while another player's holds it (devices::Hacks).
          notOurs(m.player);
          // (Judged by the host as it came, on its clock: a hack started as
          // another's ran out may reach it after, a resend late on a lossy
          // link; sim-fuzz --players 4, seed 5019. We heard it no earlier
          // than the host judged it: told when even that was inside the
          // hold, else by its start.)
          const auto key = std::pair{m.entity, m.cls};
          const auto held = m_deviceHacks.find(key);
          const auto judgedUs = std::max(m.startUs, m_hostNowUs);
          if (held != m_deviceHacks.end() && held->second.first != m.player &&
              judgedUs + 500'000 < held->second.second)
            Add("authority.device-held",
                std::format("player {}'s hack of device {:#x} passed on while player {}'s held it",
                            m.player, m.entity, held->second.first));
          const auto length = m.seconds > 0.f ? static_cast<std::uint64_t>(m.seconds * 1e6f)
                                              : std::uint64_t{1'000'000};
          m_deviceHacks[key] = {m.player, m.startUs + length};
        } else if constexpr (std::is_same_v<M, p::CarPaint>) {
          // Another player's car's paint; never ours back.
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::OwnCar>) {
          // Another player's summoned car; never ours back, never a car of
          // a player who left (it goes with its player).
          notOurs(m.player);
          if (m.vehicle != 0)
            NeedPresent(m.player, name);
        } else if constexpr (std::is_same_v<M, p::Degraded>) {
          // What another player's game runs without; never ours back.
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::TrafficLights>) {
          // Another game's traffic lights; never ours back.
          notOurs(m.owner);
        } else if constexpr (std::is_same_v<M, p::PropStates>) {
          // Another game's moving props; never ours back.
          notOurs(m.owner);
        } else if constexpr (std::is_same_v<M, p::PropRest>) {
          // A rest of the session's record: our own comes back for it, and
          // a late joiner hears rests by players who left (props.md).
        } else if constexpr (std::is_same_v<M, p::PropPush>) {
          // Another V's push on a prop our game runs; never ours back.
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::PropRefused>) {
          // The answer to our own push, by another game; never ours back.
          forUs(m.player);
          notOurs(m.owner);
        } else if constexpr (std::is_same_v<M, p::Revive>) {
          forUs(m.target);
          NeedPlayer(m.player, name);
        } else if constexpr (std::is_same_v<M, p::Regroup>) {
          if (m.to != p::kNoPlayer)
            forUs(m.to);
          notOurs(m.from);
        } else if constexpr (std::is_same_v<M, p::LinkDecline>) {
          forUs(m.to);
          notOurs(m.from);
        } else if constexpr (std::is_same_v<M, p::RegroupAnswer>) {
          forUs(m.to);
          notOurs(m.from);
          if (m.to == m_self && m.offer > m_offers)
            Add("ids.unknown-offer",
                std::format("player {} answers our regroup offer {}, and we made {}", m.from,
                            m.offer, m_offers));
        } else if constexpr (std::is_same_v<M, p::NpcSpawn>) {
          const auto known = m_npcs.find(m.npc);
          if (known == m_npcs.end())
            return;
          // (A new look is the same NPC: its owner's game changed it, a
          // boss's stage, and says it again for those who see it later.)
          // One first heard of by its NpcGone has no record yet: our game
          // back under its old id (a fresh referee), its NPCs inherited by
          // another game we are not linked with, told gone as away, then
          // shown on the link's resync (sim-fuzz --players 3, seed 803011).
          if (known->second.announced && known->second.record != m.record)
            Add("ids.reused", std::format("npc {} announced again as another NPC: ids are never "
                                          "reused in a session",
                                          m.npc));
          // Out of our view and back (a link broke and formed again: regions)
          // is the same NPC; one that died or was disposed of never returns.
          // (Unless our own word of its fall crossed the host's move of it:
          // our world rebuilt, the host gave it to an heir before our death
          // of it came, dropped that death and shows us the heir's NPC; the
          // heir's game decides its outcome from then on. sim-fuzz
          // --players 4, seed 405007; sim.md, the fourth pass.)
          else if (!known->second.live && known->second.dead &&
                   !(OwnerOf(m.npc) != m_self && NpcRanBy(m.npc, m_self, 3'000'000)))
            Add("ids.reused",
                std::format("npc {} announced again after it {}", m.npc,
                            known->second.goneReason == p::kGoneDisposed ? "was disposed of"
                                                                         : "died"));
        } else if constexpr (std::is_same_v<M, p::NpcGone>) {
          NeedPlayer(m.killer, name);
          const auto known = m_npcs.find(m.npc);
          if (known != m_npcs.end() && known->second.dead && m.reason == p::kGoneDead)
            Add("oneshot.death-twice", std::format("npc {} died twice", m.npc));
          // An outcome moves on, never back (npcs.md, "Outcomes"): a body
          // dead or disposed of is not knocked out again, nor one twice.
          if (known != m_npcs.end() && m.reason == p::kGoneKnockedOut) {
            if (known->second.dead)
              Add("authority.outcome-back",
                  std::format("npc {} knocked out after it {}", m.npc,
                              known->second.goneReason == p::kGoneDisposed ? "was disposed of"
                                                                           : "died"));
            else if (!known->second.live && known->second.goneReason == p::kGoneKnockedOut)
              Add("oneshot.knockout-twice", std::format("npc {} knocked out twice", m.npc));
          }
        } else if constexpr (std::is_same_v<M, p::NpcStates>) {
          for (const auto &entry : m.npcs) {
            const auto known = m_npcs.find(entry.npc);
            if (known == m_npcs.end() || known->second.live || known->second.lateFlagged ||
                known->second.goneReason == p::kGoneKnockedOut ||
                m_nowUs - known->second.goneUs < limits.goneGraceUs)
              continue;
            known->second.lateFlagged = true;
            Hint("authority.state-after-gone",
                 std::format("npc {} is still in the host's states {:.0f} s after it went",
                             entry.npc, static_cast<double>(m_nowUs - known->second.goneUs) / 1e6));
          }
        } else if constexpr (std::is_same_v<M, p::NpcHealth>) {
          NeedNpc(m.npc, name);
          auto &health = m_health.try_emplace(m.npc, 1.f).first->second;
          auto &[hits, drops] = m_hitsAndDrops[m.npc];
          if (m.health < health - 1e-4f && ++drops == hits + 3 &&
              m_nowUs - m_othersFoughtUs > 5'000'000)
            Hint("oneshot.hit-twice",
                 std::format("npc {} lost health {} times for {} hits of ours, nobody else "
                             "fighting",
                             m.npc, drops, hits));
          health = m.health;
        } else if constexpr (std::is_same_v<M, p::NpcPoise>) {
          NeedNpc(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::SceneCast>) {
          for (const auto &actor : m.actors)
            NeedNpc(actor.npc, name);
        } else if constexpr (std::is_same_v<M, p::SceneLine>) {
          if (m.speaker != 0)
            NeedNpc(m.speaker, name);
          NeedPlayer(m.speakerPlayer, name);
        } else if constexpr (std::is_same_v<M, p::SceneProp>) {
          // Held by an actor the host shares, or by a V of the session.
          if (m.holder != 0)
            NeedNpc(m.holder, name);
          NeedPlayer(m.holderPlayer, name);
        } else if constexpr (std::is_same_v<M, p::NpcHandoverState>) {
          forUs(m.to);
          // A give asked for our id's former game (crashed, back under it):
          // its owner's answer crossed our join, and we refuse it. (An
          // inheritance is the host's own, of our game as it is. sim-fuzz
          // --real-time --players 3, seed 4022, 2026-12-26.)
          if ((m.flags & p::kHandoverInherited) || m_nowUs - m_welcomedUs >= LagUs())
            NeedNpc(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::RegionHold>) {
          notOurs(m.player);
        } else if constexpr (std::is_same_v<M, p::NpcAnims>) {
          for (const auto &anim : m.npcs) {
            NeedNpc(anim.npc, name);
            NeedShown(anim.npc, name);
          }
        } else if constexpr (std::is_same_v<M, p::NpcVoice>) {
          // A line of an NPC we were told of (its spawn goes first, on the
          // same channel), and only while it is shown to us.
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::ListenScene> ||
                             std::is_same_v<M, p::ListenLine> || std::is_same_v<M, p::ListenPose> ||
                             std::is_same_v<M, p::ListenRig> ||
                             std::is_same_v<M, p::ListenTracks>) {
          // Another player's conversation near us, never our own back.
          notOurs(m.player);
          CheckListen(m.player, message, name);
        } else if constexpr (std::is_same_v<M, p::ScriptedKill>) {
          // Of our V, by an NPC we were told of, alive.
          forUs(m.player);
          NeedNpc(m.npc, name);
          NeedAlive(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::BossState>) {
          // A boss we were told of and are shown, alive (one of ours back
          // is authority.not-owner: OwnedBy).
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          NeedAlive(m.npc, name);
        } else if constexpr (std::is_same_v<M, p::NpcAttitude>) {
          // An NPC we were told of and are shown, never one of ours back.
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          if (OwnerOf(m.npc) == m_self)
            Add("authority.own-state-back",
                std::format("the host sent us npc {}'s attitudes, which our game runs", m.npc));
        } else if constexpr (std::is_same_v<M, p::NpcDefeat>) {
          // Of an NPC we were told of and are shown, alive (a defeat leaves
          // it so), never one of ours back.
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          NeedAlive(m.npc, name);
          if (OwnerOf(m.npc) == m_self)
            Add("authority.own-state-back",
                std::format("the host sent us who defeated npc {}, which our game runs", m.npc));
        } else if constexpr (std::is_same_v<M, p::NpcRarity>) {
          // The same of its rarity.
          NeedNpc(m.npc, name);
          NeedShown(m.npc, name);
          if (OwnerOf(m.npc) == m_self)
            Add("authority.own-state-back",
                std::format("the host sent us npc {}'s rarity, which our game runs", m.npc));
        } else if constexpr (std::is_same_v<M, p::Activity>) {
          // Another's; a player who left is free again for everyone.
          if (m.kind != p::ActivityKind::None)
            NeedPresent(m.player, name);
        } else if constexpr (std::is_same_v<M, p::CorpsePose>) {
          // The body of an NPC we were told of, and never one of ours back.
          NeedNpc(m.npc, name);
          if (OwnerOf(m.npc) == m_self)
            Add("authority.own-state-back",
                std::format("the host sent us npc {}'s body, which our game runs", m.npc));
        } else if constexpr (std::is_same_v<M, p::NpcSeat>) {
          if (m.owner != p::kNoPlayer)
            NeedNpc(m.npc, name);
          // A shared world vehicle's seat names the vehicle (kSeatInTraffic):
          // its id carries its area owner.
          NeedPlayer(p::IsTrafficSeat(m.owner) ? p::TrafficOwner(p::TrafficOfSeat(m.owner))
                                               : m.owner,
                     name);
        } else if constexpr (std::is_same_v<M, p::NpcHold>) {
          NeedPlayer(m.player, name);
          if (m.player != p::kNoPlayer && !m_npcs.contains(m.npc))
            Hint("ids.unknown-npc",
                 std::format("NpcHold names npc {}, which the host never announced to us", m.npc));
        } else if constexpr (std::is_same_v<M, p::NpcStatus> || std::is_same_v<M, p::NpcWound>) {
          NeedPlayer(m.player, name);
        } else if constexpr (std::is_same_v<M, p::NpcHackState>) {
          NeedPlayer(m.player, name);
          if (m.step == p::HackStep::Started) {
            NeedNpc(m.npc, name);
            if (m.player == m_self && !m_uploads.contains({m.npc, m.action}))
              Add("reply.unasked",
                  std::format("the host started an upload of ours on npc {} that we never asked",
                              m.npc));
          }
        } else if constexpr (std::is_same_v<M, p::NpcActionReply>) {
          const std::pair key{m.npc, m.kind};
          auto asked = m_asked.find(key);
          if (asked == m_asked.end() || asked->second == 0) {
            Add("reply.unasked",
                std::format("the host answered an action {} on npc {} that we never asked",
                            static_cast<int>(m.kind), m.npc));
            return;
          }
          --asked->second;
          if (m_askedOnDead.erase(key) > 0 && m.accepted)
            Add("authority.accepted-on-dead",
                std::format("the host accepted action {} on npc {}, which it had said dead",
                            static_cast<int>(m.kind), m.npc));
        } else if constexpr (std::is_same_v<M, p::Pong>) {
          if (std::ranges::find(m_pings, m.pingSentUs) == m_pings.end())
            Add("reply.unasked", "a Pong for a Ping we never sent");
        } else if constexpr (std::is_same_v<M, p::WorldItem>) {
          NeedPlayer(m.dropper, name);
          if (m.id == 0)
            Add("ids.unknown-item", "a world item with no id from the host");
        } else if constexpr (std::is_same_v<M, p::WorldItemTaken>) {
          NeedPlayer(m.taker, name);
          const bool claimed = m_claimed.erase({m.id, m.stack}) > 0;
          if (m.taker == m_self && !claimed)
            Add("reply.unasked", std::format("the host gave us stack {} of world item {}, which "
                                             "we never claimed",
                                             m.stack, m.id));
          const auto known = m_items.find(m.id);
          if (known == m_items.end()) {
            // A refusal names nobody when the bag is gone; a grant needs a bag.
            if (m.taker != p::kNoPlayer)
              Add("ids.unknown-item",
                  std::format("player {} took a stack of world item {}, which the host never "
                              "announced",
                              m.taker, m.id));
          } else if (m.stack < known->second.size()) {
            const auto before = known->second[m.stack];
            if (before != p::kNoPlayer && before != kTakenByUnknown && m.taker != p::kNoPlayer &&
                before != m.taker)
              Add("oneshot.item-taken-twice",
                  std::format("stack {} of world item {} went to player {} and to player {}",
                              m.stack, m.id, before, m.taker));
          }
        } else if constexpr (std::is_same_v<M, p::LootList>) {
          if (m.flags != 0)
            Add("authority.loot-ask-back",
                std::format("the host sent an ask (flags {:#x}) for thing {}:{:#x}: it says lists",
                            m.flags, static_cast<int>(m.what.kind), m.what.id));
        } else if constexpr (std::is_same_v<M, p::LootTaken>) {
          NeedPlayer(m.taker, name);
          // A refusal (nothing of it given), or a grant to us: our claim's answer.
          if (m.item.quantity == 0 || m.taker == m_self) {
            const auto asked = m_lootClaimed.find({m.what, m.item.record, m.item.seed});
            if (asked == m_lootClaimed.end() || asked->second == 0) {
              Add("reply.unasked",
                  std::format("the host answered a claim on {:#x} of thing {}:{:#x} that we never "
                              "made",
                              m.item.record, static_cast<int>(m.what.kind), m.what.id));
              return;
            }
            --asked->second;
          }
          // More of it given than the list it told us had.
          if (const auto list = m_loot.find(m.what); list != m_loot.end()) {
            const auto left = list->second.find({m.item.record, m.item.seed});
            const auto had = left == list->second.end() ? 0u : left->second;
            if (m.item.quantity > had)
              Add("oneshot.loot-taken-twice",
                  std::format("player {} took {} of {:#x} from thing {}:{:#x}, which had {} left",
                              m.taker, m.item.quantity, m.item.record,
                              static_cast<int>(m.what.kind), m.what.id, had));
          }
        } else if constexpr (std::is_same_v<M, p::SharedItem>) {
          notOurs(m.player);
          if (m.kind == p::kSharedOnCorpse)
            return;
          if (m.item.seed != 0 &&
              !m_sharedItems.insert({m.player, m.item.record, m.item.seed}).second)
            Add("oneshot.item-twice",
                std::format("player {} got the one item {:#x} twice", m.player, m.item.record));
        } else if constexpr (std::is_same_v<M, p::QuestReward>) {
          if (m.quest != 0 && !m_rewards.insert({m.reward, m.quest}).second)
            Add("oneshot.reward-twice",
                std::format("reward {:#x} of quest {} paid twice", m.reward, m.quest));
        } else if constexpr (std::is_same_v<M, p::GameOver>) {
          if (!m_gameOvers.insert(m.round).second)
            Add("oneshot.gameover-twice", std::format("loss {} declared twice", m.round));
        } else if constexpr (std::is_same_v<M, p::PhoneCall>) {
          NeedPlayer(m.answeredBy, name);
        } else if constexpr (std::is_same_v<M, p::Subtitle>) {
          NeedPlayer(m.speakerPlayer, name);
        } else if constexpr (std::is_same_v<M, p::StoryEffect>) {
          NeedPlayer(m.player, name);
        } else if constexpr (std::is_same_v<M, p::Epoch>) {
          NeedPlayer(m.player, name);
          if (m.player == m_hostPlayer) {
            if (m.epoch < m_hostEpoch)
              Add("epoch.backwards",
                  std::format("the host's epoch went from {} back to {}", m_hostEpoch, m.epoch));
            m_hostEpoch = std::max(m_hostEpoch, m.epoch);
          } else {
            // A join epoch is a game's first word. Heard again from a player
            // we knew, it may be a game back under its old id that took its
            // place before the old link timed out (Endpoint's takeover: no
            // roster without it in between, so the leave's rule below never
            // ran): its streams and revisions count from 1 again (sim-fuzz
            // --players 4, seed 7021: a chaos guest vanished and back within
            // 4 s, its last run's one Cue then "Cue 1 after 1"). Its own
            // repeats of that word as it joins only forget numbers it is
            // still starting. A game that joined after that player's own
            // join epochs never heard one, yet holds its numbers (seeds 4012
            // and 5011: the newcomer then saw the old game's Cue numbers
            // again): known means either.
            const auto ofPlayer = [&](const auto &entry) { return entry.first.second == m.player; };
            const bool known = m_epochs.contains(m.player) ||
                               std::ranges::any_of(m_seqs, ofPlayer) ||
                               std::ranges::any_of(m_revisions, ofPlayer);
            if (m.reason == p::kEpochJoin && m.player != m_self && known) {
              std::erase_if(m_seqs, ofPlayer);
              std::erase_if(m_revisions, ofPlayer);
              // (The first word of a burst: its own repeats are not a return.)
              auto &back = m_returnedUs[m.player];
              if (back == 0 || m_nowUs - back > 10'000'000)
                back = m_nowUs;
            }
            auto &last = m_epochs[m.player];
            if (m.epoch < last && m.reason != p::kEpochJoin)
              Add("epoch.backwards", std::format("player {}'s epoch went from {} back to {}",
                                                 m.player, last, m.epoch));
            last = m.epoch;
          }
        } else if constexpr (std::is_same_v<M, p::Digest>) {
          m_lastDigestUs = m_nowUs;
          m_digestSilent = false;
          if (m.epoch < m_hostEpoch)
            Add("epoch.backwards", std::format("a digest of epoch {} after the host's epoch {}",
                                               m.epoch, m_hostEpoch));
          m_hostEpoch = std::max(m_hostEpoch, m.epoch);
          if (!ours)
            return;
          const auto differs = consistency::Differences(m, *ours);
          constexpr const char *domains[] = {"world", "npcs", "story", "players"};
          for (std::size_t bit = 0; bit < 4; ++bit) {
            auto &since = m_differs[bit];
            if (!(differs & (1u << bit))) {
              since = {};
              continue;
            }
            if (since.sinceUs == 0)
              since.sinceUs = m_nowUs;
            if (!since.flagged && !m_options.faulty &&
                m_nowUs - since.sinceUs > limits.digestGraceUs) {
              since.flagged = true;
              Add("digest.diverged",
                  std::format("our {} differ from the host's for {:.0f} s: longer than a resync "
                              "takes",
                              domains[bit], static_cast<double>(m_nowUs - since.sinceUs) / 1e6));
            }
          }
        }
      },
      message);
}

void Referee::Moved(p::PlayerId subject) {
  const auto seat = m_seats.find(subject);
  if (seat == m_seats.end())
    return;
  const auto &[where, sinceUs] = seat->second;
  if (where.vehicle == 0 || where.owner == p::kNoPlayer || where.owner == subject ||
      m_nowUs - sinceUs < m_options.limits.seatGraceUs) {
    m_seatMovesUs.erase(subject);
    return;
  }
  // Its seat rides the Event channel, its vehicle's states the State
  // channel: a Seat lost and sent again comes after the states that follow
  // it (sim-fuzz --players 4, seed 7024: a guest out of the host's car and
  // into its own, both through the host's bad link). Told once its states
  // kept coming that long with no other seat said.
  const auto first = m_seatMovesUs.try_emplace(subject, m_nowUs).first->second;
  if (m_nowUs - first < LagUs())
    return;
  auto &rate = m_rates[{2000, subject}];
  if (rate.flaggedUs != 0 && m_nowUs - rate.flaggedUs < kAgainUs)
    return;
  rate.flaggedUs = m_nowUs;
  Add("authority.vehicle-not-yours",
      std::format("player {} moves a vehicle while it rides in player {}'s", subject, where.owner));
}

bool Referee::ApartFromHost(p::PlayerId player) const {
  if (player == p::kNoPlayer || player == m_hostPlayer)
    return false;
  if (!m_regionLinks.Linked(player, m_hostPlayer))
    return true;
  const auto linked = m_linkedWithHostUs.find(player);
  // The host's Regions to it and its words back are reliable: each may take
  // a reliable message's lag on a lossy link.
  return linked != m_linkedWithHostUs.end() &&
         m_nowUs - linked->second <= std::max(kLinkGraceUs, 2 * LagUs());
}

void Referee::Note(const p::Message &message, bool sent) {
  // The host's word on its world: what it sends (host), what we hear (guest).
  const bool hostsWord = sent == m_host;
  std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        if constexpr (std::is_same_v<M, p::Regions>) {
          if (hostsWord) {
            // Who comes into the host's links now: its words of a moment
            // ago, as apart, may still be on their way (ApartFromHost).
            // (A player new to them too: one just welcomed.)
            std::set<p::PlayerId> apart;
            std::set<p::PlayerId> named(m_players.begin(), m_players.end());
            named.insert(m.pairs.begin(), m.pairs.end());
            for (const auto player : named)
              if (player != m_hostPlayer && player != p::kNoPlayer &&
                  !m_regionLinks.Linked(player, m_hostPlayer))
                apart.insert(player);
            m_regionLinks.Set(m);
            for (const auto player : apart)
              if (m_regionLinks.Linked(player, m_hostPlayer))
                m_linkedWithHostUs[player] = m_nowUs;
          }
        } else if constexpr (std::is_same_v<M, p::PlayerAway>) {
          // Away: its game's words are over as at a leave (its holds must
          // go, holdAfterLeaveUs); back: a new game, counting afresh.
          if (!hostsWord)
            return;
          if (m.away) {
            if (m_away.insert(m.player).second)
              ForgetGone(m.player);
          } else if (m_away.erase(m.player) > 0) {
            m_leftUs.erase(m.player);
          }
        } else if constexpr (std::is_same_v<M, p::Roster>) {
          if (!hostsWord)
            return;
          std::set<p::PlayerId> next;
          for (const auto &player : m.players)
            next.insert(player.id);
          for (const auto player : m_players)
            if (!next.contains(player))
              ForgetGone(player);
          std::erase_if(m_away, [&](p::PlayerId player) { return !next.contains(player); });
          for (const auto player : next)
            if (!m_away.contains(player))
              m_leftUs.erase(player);
          m_players = std::move(next);
          m_everPlayers.insert(m_players.begin(), m_players.end());
        } else if constexpr (std::is_same_v<M, p::NpcSpawn>) {
          // Whoever runs it announces it (the host, or a guest since regions).
          m_npcs[m.npc] =
              Npc{.record = m.record, .appearance = m.appearance, .live = true, .announced = true};
          // (Here, not at the next tick: it may go again within the same poll,
          // and its next absence is not the one an early word was of.
          // sim-fuzz --mix, seed 61083.)
          m_notShownEarly.erase(m.npc);
          m_npcs[m.npc].position = m.position;
        } else if constexpr (std::is_same_v<M, p::NpcOwner>) {
          if (!sent)
            m_gaveAway.erase(m.npc);
          if (!(m.flags & p::kNpcPinned) || m.owner != OwnerOf(m.npc)) {
            // A move its old owner never gave may cross that owner's word.
            if (OwnerOf(m.npc) != m.owner)
              m_npcWas[m.npc][OwnerOf(m.npc)] = m_nowUs;
            m_owners[m.npc] = m.owner;
          }
        } else if constexpr (std::is_same_v<M, p::NpcHandoverState>) {
          // The giver's state makes the receiver its owner (the receiver
          // learns it from this, not from an NpcOwner). Inherited (its
          // owner's world was rebuilt, nobody asked it): as a vehicle's.
          // Host: a give from a game that no longer runs it moves nothing
          // (Endpoint::OnGiven drops it): a guest's answer to a request
          // the host sent again, landing after its first answer and after
          // the host's world was rebuilt and the NPC inherited by another
          // game (sim-fuzz --players 4, seed 507225: player 4's own word
          // on it then read as not its).
          if (m_host && !sent && OwnerOf(m.npc) != m.from)
            return;
          if (sent && !m_host && m.to != m_self) {
            m_gaveAway[m.npc] = m.to;
            m_gaveAwayUs[m.npc] = m_nowUs;
          }
          if (m.to != p::kNoPlayer) {
            if ((m.flags & p::kHandoverInherited) && OwnerOf(m.npc) != m.to)
              m_npcWas[m.npc][OwnerOf(m.npc)] = m_nowUs;
            m_owners[m.npc] = m.to;
          }
          if (!sent && m.to == m_self)
            m_given.insert(m.npc);
        } else if constexpr (std::is_same_v<M, p::DeviceState>) {
          // A network is breached once for everyone while the record says
          // so: an access point the host's record holds unbreached, or
          // sends anew (DeviceSet), may be breached again. A host's save
          // loaded inside the session makes its new world the record's
          // word (devices::Anew; its breaches forgotten, OurRecordsAnew):
          // sim-fuzz --players 3/4, seeds 602055, 603031, 605033.
          if (!sent && !m_host && m.how != p::kDeviceAsk && !(m.flags & p::kDeviceBreached))
            m_breached.erase(std::pair{m.entity, m.cls});
        } else if constexpr (std::is_same_v<M, p::DeviceSet>) {
          if (!sent && !m_host)
            m_breached.clear();
        } else if constexpr (std::is_same_v<M, p::TrafficSpawn>) {
          m_carsKnown.insert(m.id);
        } else if constexpr (std::is_same_v<M, p::TrafficOwnership>) {
          m_carsKnown.insert(m.id);
          // A move its old owner never gave (no state of its: inherited)
          // may cross that owner's word.
          if (CarOwnerOf(m.id) != m.owner)
            m_carWas[m.id][CarOwnerOf(m.id)] = m_nowUs;
          m_carOwners[m.id] = m.owner;
          if (!sent)
            m_carsGaveAway.erase(m.id);
        } else if constexpr (std::is_same_v<M, p::TrafficHandoverState>) {
          // As for an NPC: the giver's state makes the receiver its owner.
          m_carsKnown.insert(m.id);
          // (Host: a give from a game that no longer runs it moves nothing, as
          // an NPC's: a guest's answers to asks a cut held up, after the car
          // went from its first answer to another player. sim-fuzz --mix,
          // seed 30459: that player's own word on it then read as not its.)
          if (m_host && !sent && CarOwnerOf(m.id) != m.from)
            return;
          if (sent && !m_host && m.to != m_self)
            m_carsGaveAway[m.id] = m.to;
          if (m.to != p::kNoPlayer) {
            // Inherited (its owner's world was rebuilt, nobody asked it): its
            // old owner may still speak for it until it hears.
            if ((m.handover & p::kHandoverInherited) && CarOwnerOf(m.id) != m.to)
              m_carWas[m.id][CarOwnerOf(m.id)] = m_nowUs;
            m_carOwners[m.id] = m.to;
          }
          if (!sent && m.to == m_self)
            m_carsGiven[m.id] = {m.from, (m.handover & p::kHandoverInherited) != 0};
        } else if constexpr (std::is_same_v<M, p::TrafficHandoverDone>) {
          // A receiver that cannot run it gives it up: back to its giver
          // (traffic.md, RefuseTraffic), an inherited one the host's to end.
          // What the host passes us for it until our refusal reaches it
          // crosses that refusal (as after a give of ours).
          if (const auto gift = m_carsGiven.find(m.id);
              sent && !m.accepted && gift != m_carsGiven.end()) {
            m_carOwners[m.id] = gift->second.inherited || gift->second.from == p::kNoPlayer
                                    ? m_hostPlayer
                                    : gift->second.from;
            m_carWas[m.id][m_self] = m_nowUs;
            m_carsGiven.erase(gift);
          } else if (sent) {
            m_carsGiven.erase(m.id);
          }
        } else if constexpr (std::is_same_v<M, p::TrafficGone>) {
          // Ours that we let go: what the host passes us for it until our
          // word reaches it crosses that word, as after a give of ours (one
          // of another's range would read as its range owner's once its
          // record goes: sim-fuzz --players 4, seed 7024, "the host asks us
          // to hand over vehicle 0x1000001, which player 1 runs").
          // A host's gone to one player may also be a move it cannot see:
          // an heir it does not see inherited the car (MoveTraffic), which
          // stays in the session; our record of it goes here, and the move
          // that follows on another wire names the range's owner, as our
          // record now does. Whoever ran it may still speak for it, as for
          // any move (sim-fuzz --players 3, seed 300008: a guest's world
          // rebuilt, the host its heir; its gone of them crossed the move).
          if (sent)
            m_carWas[m.id][CarOwnerOf(m.id)] = m_nowUs;
          m_carOwners.erase(m.id);
          m_carsGiven.erase(m.id);
        } else if constexpr (std::is_same_v<M, p::NpcHandoverDone>) {
          // A receiver that cannot run what it was given gives it up: the
          // host speaks for it from then on (its end for everyone). A giver
          // that refuses keeps it.
          // The host passes us requests for it until our refusal reaches it:
          // they cross it, as they cross a gift (sim-fuzz --players 4, seed
          // 7010: a ShotHit after our game refused an NPC it was slow to take).
          if (sent && !m.accepted && m_given.erase(m.npc) > 0) {
            m_owners[m.npc] = m_hostPlayer;
            m_gaveAwayUs[m.npc] = m_nowUs;
            // Ours until now, as a vehicle's: what we said of it (its fall,
            // between a gift taken and the same one refused, sent twice over
            // a cut) crosses the host's next move of it (sim-fuzz --mix,
            // seed 30002).
            m_npcWas[m.npc][m_self] = m_nowUs;
          } else if (sent)
            m_given.erase(m.npc);
        } else if constexpr (std::is_same_v<M, p::NpcGone>) {
          auto &npc = m_npcs[m.npc];
          npc.live = false;
          npc.dead = npc.dead || m.reason == p::kGoneDead || m.reason == p::kGoneDisposed;
          npc.goneReason = m.reason;
          npc.goneUs = m_nowUs;
          if (const auto held = m_holds.find(m.npc); held != m_holds.end()) {
            if (sent && held->second.player != m_self)
              m_heldUntilUs[m.npc] = m_nowUs;
            m_holds.erase(held);
          }
          m_gaveAway.erase(m.npc);
        } else if constexpr (std::is_same_v<M, p::NpcSet>) {
          // A guest's record only: the host's set is what it shares with us
          // (ours stay); ours (regions) is the NPCs our game runs. A host's
          // set goes to one guest and changes nothing of the session.
          if (m_host)
            return;
          const std::set<p::NpcId> shared(m.npcs.begin(), m.npcs.end());
          for (auto &[id, npc] : m_npcs)
            if (npc.live && !shared.contains(id) && (OwnerOf(id) == m_self) == sent) {
              npc.live = false;
              npc.goneReason = p::kGoneAway;
              npc.goneUs = m_nowUs;
              m_holds.erase(id);
            }
        } else if constexpr (std::is_same_v<M, p::NpcHold>) {
          if (m.player == p::kNoPlayer) {
            if (const auto held = m_holds.find(m.npc); held != m_holds.end()) {
              if (sent && held->second.player != m_self)
                m_heldUntilUs[m.npc] = m_nowUs;
              m_holds.erase(held);
            }
          } else if (const auto held = m_holds.find(m.npc); held == m_holds.end() ||
                                                            held->second.player != m.player ||
                                                            held->second.how != m.how) {
            m_holds[m.npc] = {m.player, m.how, m_nowUs};
          }
        } else if constexpr (std::is_same_v<M, p::Vitals>) {
          m_actingDownUs.erase(m.player);
          auto &life = m_lives[m.player];
          if (life.life == p::Life::Down || m.life == p::Life::Down)
            m_wasDownUs[m.player] = m_nowUs;
          if (life.life != m.life || life.sinceUs == 0)
            life = {m.life, m_nowUs};
          // Up, or out: nobody is reviving it any more.
          if (m.life != p::Life::Down)
            std::erase_if(m_revives,
                          [&](const auto &entry) { return entry.first.second == m.player; });
        } else if constexpr (std::is_same_v<M, p::TimeEffect>) {
          if ((m.abilities & p::kTimeBubbleAbilities) == 0)
            m_time.erase(m.player);
          else
            m_time.try_emplace(m.player, Since{m_nowUs});
        } else if constexpr (std::is_same_v<M, p::Seat>) {
          m_seats[m.player] = {m, m_nowUs};
          m_seatMovesUs.erase(m.player);
        } else if constexpr (std::is_same_v<M, p::VehicleState>) {
          if (!sent)
            Moved(m.player);
        } else if constexpr (std::is_same_v<M, p::Shot>) {
          if (!sent && Fires(m))
            m_othersFoughtUs = m_nowUs;
        } else if constexpr (std::is_same_v<M, p::Revive>) {
          const std::pair key{m.player, m.target};
          if (m.step == p::ReviveStep::Start)
            m_revives.try_emplace(key, Since{m_nowUs});
          else
            m_revives.erase(key);
        } else if constexpr (std::is_same_v<M, p::PhoneCall>) {
          if (!hostsWord)
            return;
          if (m.phase == 1 && m.answeredBy == p::kNoPlayer && !(m.flags & p::kCallRejected)) {
            if (!m_ringing)
              m_ringing = Since{m_nowUs};
          } else {
            m_ringing.reset();
          }
        } else if constexpr (std::is_same_v<M, p::WorldItem>) {
          if (!hostsWord || m.id == 0)
            return;
          auto &takers = m_items[m.id];
          takers.resize(m.stacks.size(), p::kNoPlayer);
          for (std::size_t i = 0; i < m.stacks.size(); ++i)
            if (m.stacks[i].quantity == 0 && takers[i] == p::kNoPlayer)
              takers[i] = kTakenByUnknown;
        } else if constexpr (std::is_same_v<M, p::WorldItemTaken>) {
          if (!hostsWord || m.taker == p::kNoPlayer)
            return;
          if (const auto known = m_items.find(m.id);
              known != m_items.end() && m.stack < known->second.size())
            known->second[m.stack] = m.taker;
        } else if constexpr (std::is_same_v<M, p::LootList>) {
          if (!hostsWord)
            return;
          auto &left = m_loot[m.what];
          left.clear();
          for (const auto &stack : m.stacks)
            left[{stack.item.record, stack.item.seed}] += stack.item.quantity;
        } else if constexpr (std::is_same_v<M, p::LootTaken>) {
          if (!hostsWord)
            return;
          if (const auto list = m_loot.find(m.what); list != m_loot.end())
            if (const auto left = list->second.find({m.item.record, m.item.seed});
                left != list->second.end())
              left->second -= std::min(left->second, m.item.quantity);
        } else if constexpr (std::is_same_v<M, p::Regroup>) {
          if (sent && m.from == m_self)
            m_offers = std::max(m_offers, m.offer);
        } else if constexpr (std::is_same_v<M, p::NpcPlaced>) {
          // One entity of the world is one person: never two living NPCs of
          // one owner; of two, only while they are apart (Tick: twins).
          const auto [it, fresh] = m_placed.try_emplace(m.entity, m.npc);
          if (!fresh && it->second != m.npc) {
            if (Shared(it->second)) {
              // (One handed to a game that runs its own of it: as between two
              // games, one gives way in time.)
              const auto owner = OwnerOf(m.npc);
              if (OwnerOf(it->second) == owner && regions::Announcer(it->second) == owner &&
                  regions::Announcer(m.npc) == owner)
                Add("ids.reused", std::format("placed entity {:#x} is npc {} and npc {} at once",
                                              m.entity, it->second, m.npc));
              else {
                const Twin twin{.a = std::min(it->second, m.npc), .b = std::max(it->second, m.npc)};
                const auto known = m_twins.find(m.entity);
                if (known == m_twins.end() || known->second.a != twin.a ||
                    known->second.b != twin.b)
                  m_twins[m.entity] = twin;
              }
            }
            it->second = m.npc;
          }
          // One person, one place: another member of its entry, alive, at
          // its very post (Tick: samePost).
          const auto named = m_npcs.find(m.npc);
          const auto first = m.entity / regions::kEntryMembers * regions::kEntryMembers;
          for (auto near = m_placed.lower_bound(first); // (0: no entry's id)
               m_options.limits.onePostUs != 0 && first != 0 && near != m_placed.end() &&
               regions::OfEntry(near->first, first);
               ++near) {
            const auto other = m_npcs.find(near->second);
            if (near->first != m.entity && near->second != m.npc && named != m_npcs.end() &&
                Shared(near->second) && named->second.live &&
                regions::Distance(other->second.position, named->second.position) < kSamePost)
              m_samePost.try_emplace(std::minmax(near->second, m.npc), 0);
          }
        } else if constexpr (std::is_same_v<M, p::Throw>) {
          m_thrown.insert({m.player != p::kNoPlayer ? m.player : m_self, m.id});
        } else if constexpr (std::is_same_v<M, p::ThrowEnd> || std::is_same_v<M, p::ThrowPath>) {
          // (A late joiner may hear the end of a throw made before it came.)
          const auto thrower = m.player != p::kNoPlayer ? m.player : m_self;
          if (!sent && !m_thrown.contains({thrower, m.id}))
            Hint("ids.unknown-throw",
                 std::format("{} of player {}'s throw {}, which was never thrown",
                             p::NameOf(message), thrower, m.id));
        }
      },
      message);
}

bool Referee::Shared(p::NpcId npc) const {
  const auto known = m_npcs.find(npc);
  return known != m_npcs.end() && known->second.live &&
         (!m_endpoint || m_endpoint->SharedNpcs().contains(npc));
}

void Referee::Tick(std::uint64_t nowUs) {
  if (m_ended)
    return;
  // A clock read before the last message was stamped: no earlier than it.
  nowUs = std::max(nowUs, m_nowUs);
  m_nowUs = nowUs;
  // A name no roster brought within 2 s (NeedPlayer), a cut link's time on top
  // (the roster lost with it: sim-fuzz seeds 40519, 50119).
  std::erase_if(m_unknownEarly, [&](const auto &early) {
    if (m_everPlayers.contains(early.first))
      return true;
    if (nowUs - early.second.second <= 2'000'000 + CutUs())
      return false;
    Add("ids.unknown-player", std::format("{} names player {}, who was never in the session",
                                          early.second.first, early.first));
    return true;
  });
  std::erase_if(m_notShownEarly, [&](const auto &early) {
    const auto known = m_npcs.find(early.first);
    if (known == m_npcs.end() || known->second.live || known->second.dead ||
        known->second.goneReason != p::kGoneAway)
      return true; // shown again (or dead: other rules)
    if (nowUs - early.second.second <= 2'000'000 + CutUs())
      return false;
    Add("authority.not-shared", early.second.first);
    return true;
  });
  std::erase_if(m_unknownNpcEarly, [&](const auto &early) {
    if (m_npcs.contains(early.first))
      return true;
    const auto &[what, us, from] = early.second;
    if (nowUs - us <= std::max<std::uint64_t>(2'000'000, LagUs()))
      return false;
    // Its sender silent since (host: the game that sent it; guest: the
    // host's relay): the spawn, lost on its last datagrams, has no game left
    // to resend it. A chaos guest back in the session lost the host's resync
    // with the spawn in it, and the host quit 0.4 s after its twitch, its
    // goodbye lost too (sim-fuzz --players 3, seed 3012, 2026-12-23). One
    // quiet for a second is taken for gone; its leave or the session's end
    // forgets the entry (CheckListen's rule).
    const auto sender = m_host ? from : m_hostPlayer;
    if (const auto heard = m_heardUs.find(sender);
        heard == m_heardUs.end() || heard->second <= us || nowUs - heard->second > 1'000'000)
      return false;
    Add("ids.unknown-npc",
        std::format("{} names npc {}, which the host never announced", what, early.first));
    return true;
  });
  // A listen-in body no word cast within a reliable message's lag
  // (CheckListen: the cast is reliable, and resent after a loss, each wait
  // doubled; a second was too short on chaos's link, 15 % lost: sim-fuzz
  // seed 167, 2026-12-13; 3 s too, the cast 3.9 s behind its first bodies:
  // seed 610032, 2026-12-14).
  std::erase_if(m_listenEarly, [&](const auto &early) {
    if (nowUs - early.second <= LagUs())
      return false;
    // The game that sent it silent since (host: the owner's; guest: the
    // host's, which relays only bodies of a cast it knows and sent us
    // first): it may have vanished with the cast lost on its last
    // datagrams, never resent (sim-fuzz --players 4, seed 7019: a chaos
    // guest left, its goodbye lost too, and came back under its id; seed
    // 5019: the host quit as it relayed a body, its goodbye to us lost
    // too). Its last datagrams may still land after the body (its states;
    // the cast, reliable, lost with no game left to resend it): a game that
    // plays says something every frame, so one quiet for a second is taken
    // for gone as well. Its takeover, its leave or the session's end forgets
    // the entry; a game that goes on talking and never casts it is told.
    const auto sender = m_host ? early.first.first : m_hostPlayer;
    if (const auto heard = m_heardUs.find(sender); heard == m_heardUs.end() ||
                                                   heard->second <= early.second ||
                                                   nowUs - heard->second > 1'000'000)
      return false;
    Add("listen.not-cast", std::format("player {} sent npc {}'s body or face, not of its scene",
                                       early.first.first, early.first.second));
    return true;
  });
  // Twins of one placed entity (NpcPlaced): the lower-ranked owner's gives
  // way once their owners are linked (regions.md, section 3).
  for (auto it = m_twins.begin(); it != m_twins.end();) {
    auto &twin = it->second;
    if (!Shared(twin.a) || !Shared(twin.b)) {
      it = m_twins.erase(it);
      continue;
    }
    const auto ownerA = OwnerOf(twin.a), ownerB = OwnerOf(twin.b);
    if (ownerA != ownerB && !m_regionLinks.Linked(ownerA, ownerB)) {
      twin.linkedUs = 0;
      ++it;
      continue;
    }
    if (!twin.linkedUs)
      twin.linkedUs = nowUs;
    // (One owner running both: told at once, unless one of them was handed
    // to it: its own copy gives way as between two games, the block, sim.md,
    // 2026-12-24.)
    const bool handed =
        regions::Announcer(twin.a) != ownerA || regions::Announcer(twin.b) != ownerB;
    if ((ownerA != ownerB || handed) && nowUs - twin.linkedUs <= kTwinMergeUs) {
      ++it;
      continue;
    }
    Add("ids.reused",
        std::format("placed entity {:#x} is npc {} (player {}) and npc {} (player {}) at once, "
                    "{:.1f} s after their owners were linked: the twin never gave way",
                    it->first, twin.a, ownerA, twin.b, ownerB,
                    static_cast<double>(nowUs - twin.linkedUs) / 1e6));
    it = m_twins.erase(it);
  }
  // Two members of one entry at one post, once both are in one place's
  // screens: their owners linked, or one owner running both.
  std::erase_if(m_samePost, [&](auto &post) {
    const auto &[first, second] = post.first;
    if (!Shared(first) || !Shared(second))
      return true;
    const auto ownerA = OwnerOf(first), ownerB = OwnerOf(second);
    if (ownerA != ownerB && !m_regionLinks.Linked(ownerA, ownerB)) {
      post.second = 0;
      return false;
    }
    if (post.second == 0)
      post.second = nowUs;
    if (nowUs - post.second <= m_options.limits.onePostUs)
      return false;
    Add("ids.one-person",
        std::format("npc {} (player {}) and npc {} (player {}) are one person of a community "
                    "entry, at one post, for {:.1f} s: two bodies on every screen near",
                    first, ownerA, second, ownerB, static_cast<double>(nowUs - post.second) / 1e6));
    return true;
  });
  const auto &limits = m_options.limits;
  const auto seconds = [&](std::uint64_t sinceUs) {
    return static_cast<double>(nowUs - sinceUs) / 1e6;
  };
  const auto gone = [&](p::PlayerId player) {
    const auto left = m_leftUs.find(player);
    return left != m_leftUs.end() && nowUs - left->second > limits.holdAfterLeaveUs;
  };

  // Host: a hold ends in the session's record even when no guest is shown
  // its NPC any more (the release goes only to the games that show it: a
  // guest that fast travelled away mid-takedown hears none).
  if (m_host && m_endpoint)
    std::erase_if(m_holds, [&](const auto &entry) {
      const auto &record = m_endpoint->NpcHolds();
      const auto it = record.find(entry.first);
      return it == record.end() || it->second.player != entry.second.player;
    });
  // A hold its old game made, still standing after a new game of that
  // player came back under its id (Endpoint::FreeHoldsOf; pass 5: frozen in
  // the old grab, or on the puppet's shoulder, for good).
  const auto oldGames = [&](const Held &held) {
    const auto back = m_returnedUs.find(held.player);
    return back != m_returnedUs.end() && held.sinceUs < back->second &&
           nowUs - back->second > limits.holdAfterLeaveUs;
  };
  for (auto &[npc, held] : m_holds) {
    if (held.flagged)
      continue;
    if (oldGames(held)) {
      held.flagged = true;
      Add("stuck.after-return",
          std::format("npc {} is still held by player {}'s old game, {:.0f} s after its new one "
                      "came back",
                      npc, held.player, seconds(m_returnedUs[held.player])));
    } else if (gone(held.player)) {
      held.flagged = true;
      Add("stuck.after-leave", std::format("npc {} is still held by player {}, who left {:.0f} s "
                                           "ago",
                                           npc, held.player, seconds(m_leftUs[held.player])));
    } else if ((held.how == p::NpcHoldKind::Takedown || held.how == p::NpcHoldKind::Finisher) &&
               nowUs - held.sinceUs > limits.takedownHoldUs) {
      held.flagged = true;
      Add("stuck.hold", std::format("npc {} has been in player {}'s takedown for {:.0f} s", npc,
                                    held.player, seconds(held.sinceUs)));
    } else if (held.how == p::NpcHoldKind::Grappled &&
               nowUs - held.sinceUs > limits.grappleHoldUs) {
      held.flagged = true;
      Hint("stuck.hold", std::format("npc {} has been grappled by player {} for {:.0f} s", npc,
                                     held.player, seconds(held.sinceUs)));
    }
  }
  for (auto &[player, since] : m_time) {
    if (since.flagged)
      continue;
    if (gone(player)) {
      since.flagged = true;
      Add("stuck.after-leave",
          std::format("player {} left and its time bubble never ended", player));
    } else if (nowUs - since.sinceUs > limits.timeEffectUs) {
      since.flagged = true;
      Add("stuck.time-effect",
          std::format("player {} has slowed time for {:.0f} s", player, seconds(since.sinceUs)));
    }
  }
  // The host calls off a revive whose reviver left (ours: our endpoint did).
  if (m_host)
    std::erase_if(m_revives, [&](const auto &entry) { return gone(entry.first.first); });
  for (auto &[who, since] : m_revives) {
    if (since.flagged)
      continue;
    if (gone(who.first)) {
      since.flagged = true;
      Add("stuck.after-leave",
          std::format("player {} left while reviving player {}, and nobody called it off",
                      who.first, who.second));
    } else if (nowUs - since.sinceUs > limits.reviveUs) {
      since.flagged = true;
      Add("stuck.revive", std::format("player {} has been reviving player {} for {:.0f} s",
                                      who.first, who.second, seconds(since.sinceUs)));
    }
  }
  for (auto &[player, life] : m_lives) {
    if (life.flagged || life.life == p::Life::Up)
      continue;
    const bool down = life.life == p::Life::Down;
    if (nowUs - life.sinceUs > (down ? limits.downUs : limits.outUs)) {
      life.flagged = true;
      Hint("stuck.life", std::format("player {} has been {} for {:.0f} s", player,
                                     down ? "down" : "out", seconds(life.sinceUs)));
    }
  }
  if (m_ringing && !m_ringing->flagged && nowUs - m_ringing->sinceUs > limits.ringingUs) {
    m_ringing->flagged = true;
    Hint("stuck.call",
         std::format("the host's call has been ringing for {:.0f} s", seconds(m_ringing->sinceUs)));
  }
  for (auto &[player, since] : m_epochOwed) {
    // (It may have said so just before a cut: a guest that saw our epoch in
    // its Welcome's frame, its link cut 1 ms later, was heard to say it
    // 7.7 s after we sent it. sim-fuzz --mix, seed 75973.)
    if (since.flagged || nowUs - since.sinceUs <= limits.epochAckUs + CutUs())
      continue;
    // Only a game still talking to us owes the word: one whose link died
    // as we rebuilt is gone before its timeout says so (sim-fuzz
    // --players 4, seed 7019: nothing heard of a guest since just before
    // our epoch, its ack lost with the rest, its leave 8 s later). A game
    // quiet for a second is taken for gone, as listen.not-cast does.
    if (const auto heard = m_heardUs.find(player); heard == m_heardUs.end() ||
                                                   heard->second <= since.sinceUs ||
                                                   nowUs - heard->second > 1'000'000)
      continue;
    since.flagged = true;
    Add("epoch.unacknowledged",
        std::format("player {} has not said it saw our epoch {} after {:.0f} s", player, m_ourEpoch,
                    seconds(since.sinceUs)));
  }
  if (!m_host && m_welcomed && !m_digestSilent && m_lastDigestUs != 0 &&
      nowUs - m_lastDigestUs > limits.digestSilenceUs) {
    m_digestSilent = true;
    Add("rate.digest-silent",
        std::format("no digest from the host for {:.0f} s", seconds(m_lastDigestUs)));
  }
}
} // namespace tandem::sim
