#include "tandem/sim/scene.hpp"

#include "tandem/bosses.hpp"
#include "tandem/remote_views.hpp"
#include "tandem/sim/names.hpp"
#include "tandem/traffic.hpp"

#include <algorithm>

namespace tandem::sim {
namespace p = proto;

void Scene::On(const SessionEvent &event, std::uint64_t nowUs) {
  const auto of = [&](p::PlayerId id) -> SeenPlayer & {
    auto &player = players[id];
    player.id = id;
    return player;
  };
  std::visit(
      [&](const auto &e) {
        using E = std::decay_t<decltype(e)>;
        if constexpr (std::is_same_v<E, events::Joined>) {
          self = e.you;
          host = e.host;
        } else if constexpr (std::is_same_v<E, events::PlayerJoined>) {
          of(e.player.id);
        } else if constexpr (std::is_same_v<E, events::PlayerReturned>) {
          players[e.player.id] = SeenPlayer{.id = e.player.id};
        } else if constexpr (std::is_same_v<E, events::PlayerLeft>) {
          players.erase(e.player);
          for (auto &[id, npc] : npcs)
            if (npc.holder == e.player)
              npc.holder = p::kNoPlayer;
          std::erase_if(turrets, [&](const auto &entry) { return entry.second.first == e.player; });
        } else if constexpr (std::is_same_v<E, events::PlayerAway>) {
          // Away: nothing of its game's stays (as a leave); back: as returned.
          if (e.away) {
            players.erase(e.player.id);
            for (auto &[id, npc] : npcs)
              if (npc.holder == e.player.id)
                npc.holder = p::kNoPlayer;
            std::erase_if(turrets,
                          [&](const auto &entry) { return entry.second.first == e.player.id; });
          } else {
            players[e.player.id] = SeenPlayer{.id = e.player.id};
          }
        } else if constexpr (std::is_same_v<E, events::RemoteState>) {
          auto &player = of(e.state.player);
          player.heard = true;
          player.heardUs = nowUs;
          player.position = e.state.position;
          player.velocity = e.state.velocity;
          player.yaw = YawOf(e.state.orientation);
        } else if constexpr (std::is_same_v<E, events::RemoteStealth>) {
          auto &player = of(e.stealth.player);
          player.stealth = e.stealth.flags;
          player.visibility = e.stealth.visibility;
        } else if constexpr (std::is_same_v<E, events::RemoteVitals>) {
          of(e.vitals.player).life = e.vitals.life;
        } else if constexpr (std::is_same_v<E, events::RemoteElsewhere>) {
          auto &player = of(e.state.player);
          player.place = e.state.place;
          player.elsewhere = e.state.flags;
        } else if constexpr (std::is_same_v<E, events::PauseChanged>) {
          of(e.pause.player).paused = e.pause.paused;
        } else if constexpr (std::is_same_v<E, events::RemoteTimeEffect>) {
          auto &player = of(e.effect.player);
          player.abilities = e.effect.abilities;
          player.timeScale = e.effect.scale;
        } else if constexpr (std::is_same_v<E, events::RemoteSeat>) {
          auto &player = of(e.seat.player);
          player.seat = e.seat;
          if (e.seat.vehicle == 0)
            player.car.reset();
        } else if constexpr (std::is_same_v<E, events::RemoteVehicle>) {
          of(e.vehicle.player).car = e.vehicle;
        } else if constexpr (std::is_same_v<E, events::RemoteTransit>) {
          of(e.transit.player).transit = e.transit.kind;
        } else if constexpr (std::is_same_v<E, events::RemoteActivity>) {
          of(e.state.player).activity = e.state;
        } else if constexpr (std::is_same_v<E, events::TurretHeld>) {
          if (e.hands.flags & p::kHandsLetGo)
            turrets.erase(e.hands.entity);
          else
            turrets[e.hands.entity] = {e.hands.player, nowUs};
        } else if constexpr (std::is_same_v<E, events::HostNpcAnims>) {
          // Each new count of an AI event is played once more by the proxy;
          // its first word only when the event is no pulse (bosses.hpp).
          for (const auto &anim : e.anims.npcs)
            if (const auto it = npcs.find(anim.npc); it != npcs.end() && anim.aiSeq != 0) {
              if (anim.aiSeq != it->second.aiSeq &&
                  bosses::PlaysAiEvent(it->second.aiSeq == 0,
                                       (anim.flags & p::kNpcAnimAiPulse) != 0))
                ++it->second.aiPlayed;
              it->second.aiSeq = anim.aiSeq;
            }
        } else if constexpr (std::is_same_v<E, events::Combat>) {
          if (const auto *car = std::get_if<p::OwnCar>(&e.message)) {
            if (car->vehicle == 0)
              of(car->player).ownCar.reset();
            else
              of(car->player).ownCar = *car;
          } else if (const auto *boss = std::get_if<p::BossState>(&e.message)) {
            if (const auto it = npcs.find(boss->npc); it != npcs.end())
              it->second.boss = true;
          }
        } else if constexpr (std::is_same_v<E, events::Story>) {
          if (const auto *state = std::get_if<p::StoryState>(&e.message)) {
            auto &player = of(state->player);
            player.tier = state->tier;
            player.story = state->flags;
          } else if (const auto *phone = std::get_if<p::PhoneCall>(&e.message)) {
            if (phone->phase == 3)
              call.reset();
            else
              call = *phone;
          } else if (const auto *choices = std::get_if<p::ChoiceHub>(&e.message)) {
            if (choices->options.empty())
              hub.reset();
            else
              hub = *choices;
          } else if (const auto *cursor = std::get_if<p::ChoiceCursor>(&e.message)) {
            if (cursor->kind == p::kCursorPicked)
              hub.reset();
          } else if (const auto *done = std::get_if<p::OpenWorldDone>(&e.message)) {
            openWorld.emplace(done->markers.begin(), done->markers.end());
          }
        } else if constexpr (std::is_same_v<E, events::HostNpcSpawn>) {
          // (Another game's word on what our world runs is never ours to take.)
          if (const auto it = npcs.find(e.spawn.npc); it != npcs.end() && it->second.ours)
            return;
          npcs[e.spawn.npc] = SeenNpc{.id = e.spawn.npc,
                                      .record = e.spawn.record,
                                      .position = e.spawn.position,
                                      .yaw = e.spawn.yaw};
        } else if constexpr (std::is_same_v<E, events::HostNpcStates>) {
          for (const auto &entry : e.states.npcs)
            if (const auto it = npcs.find(entry.npc);
                it != npcs.end() && it->second.live && !it->second.ours) {
              it->second.position = entry.position;
              it->second.yaw = entry.yaw;
              it->second.detected = entry.detected;
            }
        } else if constexpr (std::is_same_v<E, events::HostNpcGone>) {
          const auto it = npcs.find(e.gone.npc);
          if (it == npcs.end() || it->second.ours)
            return;
          if (e.gone.reason == p::kGoneAway || e.gone.reason == p::kGoneDisposed) {
            npcs.erase(it);
            return;
          }
          it->second.live = false;
          it->second.body = true;
          it->second.dead = it->second.dead || e.gone.reason == p::kGoneDead;
          it->second.detected = 0;
        } else if constexpr (std::is_same_v<E, events::HostNpcHealth>) {
          if (const auto it = npcs.find(e.health.npc); it != npcs.end() && !it->second.ours)
            it->second.health = e.health.health;
        } else if constexpr (std::is_same_v<E, events::HostNpcHold>) {
          if (const auto it = npcs.find(e.hold.npc); it != npcs.end() && !it->second.ours)
            it->second.holder = e.hold.player;
        } else if constexpr (std::is_same_v<E, events::WorldItemAppeared>) {
          const bool empty = std::ranges::all_of(
              e.item.stacks, [](const auto &stack) { return stack.quantity == 0; });
          if (empty)
            items.erase(e.item.id);
          else
            items[e.item.id] = e.item;
        } else if constexpr (std::is_same_v<E, events::WorldItemTakenBy>) {
          const auto it = items.find(e.taken.id);
          if (it == items.end())
            return;
          if (e.taken.taker == p::kNoPlayer) { // gone for everyone
            items.erase(it);
            return;
          }
          if (e.taken.stack < it->second.stacks.size())
            it->second.stacks[e.taken.stack].quantity = 0;
          if (std::ranges::all_of(it->second.stacks,
                                  [](const auto &stack) { return stack.quantity == 0; }))
            items.erase(it);
        } else if constexpr (std::is_same_v<E, events::TrafficSpawned>) {
          traffic[e.spawn.id] = SeenCar{.id = e.spawn.id,
                                        .record = e.spawn.record,
                                        .position = e.spawn.position,
                                        .yaw = YawOf(e.spawn.orientation),
                                        .flags = e.spawn.flags};
        } else if constexpr (std::is_same_v<E, events::TrafficMoved>) {
          for (const auto &entry : e.states.cars)
            if (const auto it = traffic.find(entry.id); it != traffic.end()) {
              const auto car = traffic::Unpack(entry);
              it->second.position = car.position;
              it->second.yaw = YawOf(car.orientation);
            }
        } else if constexpr (std::is_same_v<E, events::TrafficChanged>) {
          if (const auto it = traffic.find(e.status.id); it != traffic.end()) {
            it->second.health = e.status.health;
            it->second.flags = static_cast<std::uint16_t>(
                (it->second.flags & ~p::kTrafficStatusMask) | e.status.flags);
          }
        } else if constexpr (std::is_same_v<E, events::TrafficLeft>) {
          traffic.erase(e.gone.id);
        } else if constexpr (std::is_same_v<E, events::RemoteHeat>) {
          heat[e.heat.player] = e.heat.stage;
        } else if constexpr (std::is_same_v<E, events::Ended>) {
          traffic.clear();
          heat.clear();
          players.clear();
          npcs.clear();
          items.clear();
          call.reset();
          hub.reset();
          openWorld.reset();
          turrets.clear();
        }
      },
      event);
}

bool SeenPlayer::RemoteDriving() const {
  static const auto slot = CName(remote_views::kRemoteSlot);
  return seat.vehicle != 0 && seat.seat == slot;
}

const SeenPlayer *Scene::Find(p::PlayerId player) const {
  const auto it = players.find(player);
  return it == players.end() ? nullptr : &it->second;
}

const SeenPlayer *Scene::Partner() const {
  if (self != host)
    if (const auto *player = Find(host); player && player->heard)
      return player;
  for (const auto &[id, player] : players)
    if (player.heard)
      return &player;
  return nullptr;
}

bool Scene::AnyoneElseUp() const {
  return std::ranges::any_of(players,
                             [](const auto &entry) { return entry.second.life == p::Life::Up; });
}

bool Deliver(Endpoint &endpoint, const Outgoing &outgoing) {
  const auto &message = outgoing.message;
  if (p::IsStory(message)) {
    endpoint.SendStory(message, outgoing.to);
    return true;
  }
  if (p::IsCombat(message))
    return endpoint.SendCombat(message);
  return std::visit(
      [&](const auto &m) {
        using M = std::decay_t<decltype(m)>;
        // Our own V.
        if constexpr (std::is_same_v<M, p::PlayerState>)
          endpoint.SendLocalState(m);
        else if constexpr (std::is_same_v<M, p::PoseState>)
          endpoint.SendLocalPose(m);
        else if constexpr (std::is_same_v<M, p::Appearance>)
          endpoint.SetLocalAppearance(m);
        else if constexpr (std::is_same_v<M, p::Held>)
          endpoint.SetLocalHeld(m);
        else if constexpr (std::is_same_v<M, p::Shot>)
          endpoint.SendLocalShot(m);
        else if constexpr (std::is_same_v<M, p::Seat>)
          endpoint.SetLocalSeat(m);
        else if constexpr (std::is_same_v<M, p::VehicleState>)
          endpoint.SendLocalVehicle(m);
        else if constexpr (std::is_same_v<M, p::VehicleRadio>)
          endpoint.SetLocalVehicleRadio(m);
        else if constexpr (std::is_same_v<M, p::Pause>)
          endpoint.SetLocalPaused(m.paused);
        else if constexpr (std::is_same_v<M, p::Stealth>)
          endpoint.SetLocalStealth(m);
        else if constexpr (std::is_same_v<M, p::TimeEffect>)
          endpoint.SetLocalTimeEffect(m);
        else if constexpr (std::is_same_v<M, p::Elsewhere>)
          endpoint.SetLocalElsewhere(m);
        else if constexpr (std::is_same_v<M, p::Transit>)
          endpoint.SetLocalTransit(m);
        else if constexpr (std::is_same_v<M, p::Vitals>)
          endpoint.SetLocalVitals(m);
        else if constexpr (std::is_same_v<M, p::Revive>)
          endpoint.SendRevive(m);
        else if constexpr (std::is_same_v<M, p::VehicleHack>)
          endpoint.SendVehicleHack(m);
        else if constexpr (std::is_same_v<M, p::Regroup>)
          endpoint.SendRegroup(m);
        else if constexpr (std::is_same_v<M, p::RegroupAnswer>)
          endpoint.SendRegroupAnswer(m);
        else if constexpr (std::is_same_v<M, p::WorldItem>)
          endpoint.DropWorldItem(m);
        else if constexpr (std::is_same_v<M, p::WorldItemTaken>)
          endpoint.TakeWorldItem(m.id, m.stack);
        else if constexpr (std::is_same_v<M, p::SharedItem>)
          endpoint.SendSharedItem(m);
        else if constexpr (std::is_same_v<M, p::Epoch>)
          endpoint.BumpEpoch(m.reason);
        else if constexpr (std::is_same_v<M, p::Activity>)
          endpoint.SetLocalActivity(m);
        else if constexpr (std::is_same_v<M, p::TurretHands>)
          endpoint.SendTurretHands(m);
        // Physics props (props.md): ours while our game runs the area.
        else if constexpr (std::is_same_v<M, p::PropStates>)
          endpoint.SendPropStates(m);
        else if constexpr (std::is_same_v<M, p::PropRest>)
          endpoint.SendPropRest(m);
        else if constexpr (std::is_same_v<M, p::PropPush>)
          endpoint.SendPropPush(m);
        else if constexpr (std::is_same_v<M, p::PropRefused>)
          endpoint.SendPropRefused(m);
        // What our V shows besides its body (social.hpp).
        else if constexpr (std::is_same_v<M, p::Presence>)
          endpoint.SetLocalPresence(m);
        else if constexpr (std::is_same_v<M, p::Cue>)
          endpoint.SendLocalCue(m);
        else if constexpr (std::is_same_v<M, p::HitTaken>)
          endpoint.SendLocalHitTaken(m);
        else if constexpr (std::is_same_v<M, p::StatusVisuals>)
          endpoint.SetLocalStatusVisuals(m.records);
        else if constexpr (std::is_same_v<M, p::Heat>)
          endpoint.SetLocalHeat(m);
        else if constexpr (std::is_same_v<M, p::Mark>)
          return endpoint.SendMark(m);
        else if constexpr (std::is_same_v<M, p::Tag>)
          endpoint.SendTag(m);
        else if constexpr (std::is_same_v<M, p::Link>)
          endpoint.SetLocalLink(m);
        else if constexpr (std::is_same_v<M, p::Waypoint>)
          endpoint.SetLocalWaypoint(m);
        else if constexpr (std::is_same_v<M, p::OpticsView>)
          endpoint.SendOpticsView(m);
        else if constexpr (std::is_same_v<M, p::LinkDecline>)
          endpoint.SendLinkDecline(m);
        else if constexpr (std::is_same_v<M, p::TimeSkip>)
          return endpoint.AskTimeSkip(m.reason, m.fromSeconds, m.toSeconds) != 0;
        else if constexpr (std::is_same_v<M, p::TimeSkipVote>) {
          // Our own request's "no" takes it back.
          if (m.asker == endpoint.You() && !m.accepted)
            endpoint.WithdrawTimeSkip();
          else
            endpoint.AnswerTimeSkip(m.asker, m.request, m.accepted, m.why);
        } else if constexpr (std::is_same_v<M, p::Trade> || std::is_same_v<M, p::TradeOffer>)
          return endpoint.SendTrade(m);
        else if constexpr (std::is_same_v<M, p::Substitutes>)
          endpoint.SendSubstitutes(m);
        // An area owner's word: a remote V's crime its witnesses saw.
        else if constexpr (std::is_same_v<M, p::Crime>)
          return endpoint.SendCrime(m);
        else if constexpr (std::is_same_v<M, p::NpcReaction>)
          endpoint.SendNpcReaction(m);
        // World vehicles (traffic.md): ours while our game runs the area,
        // our V's hits, hacks and claims on another's.
        else if constexpr (std::is_same_v<M, p::TrafficSpawn>)
          endpoint.SendTrafficSpawn(m);
        else if constexpr (std::is_same_v<M, p::TrafficStates>)
          endpoint.SendTrafficStates(m);
        else if constexpr (std::is_same_v<M, p::TrafficGone>)
          endpoint.SendTrafficGone(m);
        else if constexpr (std::is_same_v<M, p::TrafficStatus>)
          endpoint.SendTrafficStatus(m);
        else if constexpr (std::is_same_v<M, p::TrafficHit>)
          endpoint.SendTrafficHit(m);
        else if constexpr (std::is_same_v<M, p::TrafficHack>)
          endpoint.SendTrafficHack(m);
        else if constexpr (std::is_same_v<M, p::TrafficClaim>)
          endpoint.ClaimTraffic(m.id, m.seat);
        // Vehicle combat (vehicle-combat.md).
        else if constexpr (std::is_same_v<M, p::VehicleDamage>)
          endpoint.SetVehicleDamage(m);
        else if constexpr (std::is_same_v<M, p::VehicleHit>)
          endpoint.SendVehicleHit(m);
        else if constexpr (std::is_same_v<M, p::VehicleExit>)
          endpoint.SendVehicleExit(m);
        else if constexpr (std::is_same_v<M, p::VehicleCombat>)
          endpoint.SetLocalVehicleCombat(m);
        else if constexpr (std::is_same_v<M, p::MountedFire>)
          endpoint.SendMountedFire(m);
        else if constexpr (std::is_same_v<M, p::GunnerRequest>)
          endpoint.AskGunner(m.vehicle, m.seat, m.leave);
        else if constexpr (std::is_same_v<M, p::GunnerAim>)
          endpoint.SendGunnerAim(m);
        else if constexpr (std::is_same_v<M, p::VehicleBump>)
          endpoint.SendVehicleBump(m);
        else if constexpr (std::is_same_v<M, p::NpcRam>)
          endpoint.SendNpcRam(m);
        else if constexpr (std::is_same_v<M, p::Chase>)
          endpoint.SendChase(m);
        // Devices (devices.md): the host's game's word, a guest's use and
        // question, breaches, breaks, a turret's fire.
        else if constexpr (std::is_same_v<M, p::DeviceState>) {
          if (m.how == p::kDeviceAsk)
            endpoint.AskDevice(m);
          else
            endpoint.ReportDevice(m);
        } else if constexpr (std::is_same_v<M, p::DeviceUse>)
          endpoint.UseDevice(m);
        else if constexpr (std::is_same_v<M, p::DeviceHack>)
          endpoint.SendDeviceHack(m);
        // Listen in (scene-replay.md §14): a game's minor conversation.
        else if constexpr (std::is_same_v<M, p::ListenScene> || std::is_same_v<M, p::ListenLine>)
          endpoint.SendListen(m);
        else if constexpr (std::is_same_v<M, p::Breach>)
          endpoint.SendBreach(m);
        else if constexpr (std::is_same_v<M, p::Fracture>)
          endpoint.SendFracture(m);
        else if constexpr (std::is_same_v<M, p::DeviceFire>)
          endpoint.SendDeviceFire(m);
        // The host's scene's streams (scene-replay.md).
        else if constexpr (std::is_same_v<M, p::ActorPose>)
          endpoint.SendActorPose(m);
        else if constexpr (std::is_same_v<M, p::SceneCamera>)
          endpoint.SendSceneCamera(m);
        // A guest's requests to the host.
        else if constexpr (std::is_same_v<M, p::NpcHit>)
          endpoint.SendNpcHit(m);
        else if constexpr (std::is_same_v<M, p::NpcEffect>)
          endpoint.SendNpcEffect(m);
        else if constexpr (std::is_same_v<M, p::NpcHack>)
          endpoint.SendNpcHack(m);
        else if constexpr (std::is_same_v<M, p::NpcAction>)
          endpoint.SendNpcAction(m);
        else if constexpr (std::is_same_v<M, p::Noise>)
          endpoint.SendNoise(m);
        else if constexpr (std::is_same_v<M, p::ShotHit>)
          endpoint.SendShotHit(m);
        // The host's world.
        else if constexpr (std::is_same_v<M, p::World>)
          endpoint.SetWorld(m);
        else if constexpr (std::is_same_v<M, p::NpcSpawn>)
          endpoint.SendNpcSpawn(m);
        else if constexpr (std::is_same_v<M, p::NpcStates>)
          endpoint.SendNpcStates(m);
        else if constexpr (std::is_same_v<M, p::NpcGone>)
          endpoint.SendNpcGone(m);
        else if constexpr (std::is_same_v<M, p::NpcHealth>)
          endpoint.SendNpcHealth(m);
        else if constexpr (std::is_same_v<M, p::NpcAnims>)
          endpoint.SendNpcAnims(m);
        else if constexpr (std::is_same_v<M, p::NpcShot>)
          endpoint.SendNpcShot(m);
        else if constexpr (std::is_same_v<M, p::NpcHackState>)
          endpoint.SendNpcHackState(m);
        else if constexpr (std::is_same_v<M, p::NpcStatus>)
          endpoint.SendNpcStatus(m);
        else if constexpr (std::is_same_v<M, p::PlayerHack>)
          endpoint.SendPlayerHack(m);
        else if constexpr (std::is_same_v<M, p::PlayerHit>)
          endpoint.SendPlayerHit(m);
        else if constexpr (std::is_same_v<M, p::NpcHold>)
          endpoint.SendNpcHold(m);
        else if constexpr (std::is_same_v<M, p::NpcCue>)
          endpoint.SendNpcCue(m);
        else if constexpr (std::is_same_v<M, p::NpcShotAt>)
          endpoint.SendNpcShotAt(m);
        else if constexpr (std::is_same_v<M, p::NpcAwareness>)
          endpoint.SendNpcAwareness(m);
        else if constexpr (std::is_same_v<M, p::NpcSeat>)
          endpoint.SendNpcSeat(m);
        else if constexpr (std::is_same_v<M, p::NpcVoice>)
          endpoint.SendNpcVoice(m);
        else if constexpr (std::is_same_v<M, p::HostCard>)
          endpoint.SetHostCard(m);
        // A minor conversation of ours, for the players near (scene-replay.md §14).
        else if constexpr (std::is_same_v<M, p::ListenScene> || std::is_same_v<M, p::ListenLine>)
          endpoint.SendListen(m);
        else if constexpr (std::is_same_v<M, p::NpcActionReply>)
          endpoint.SendNpcActionReply(outgoing.to, m);
        else
          return false;
        return true;
      },
      message);
}
} // namespace tandem::sim
