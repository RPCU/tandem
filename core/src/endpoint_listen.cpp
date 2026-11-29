// Listen in when near (docs/architecture/scene-replay.md §14): a minor
// conversation is the game's that plays it, host or guest. Its owner says
// the scene (ListenScene), its lines (ListenLine) and its actors' bodies
// (ListenPose); a guest's go to the host, which stamps them and passes them
// to the scene's audience: the games linked with the owner whose V is
// within reach of the scene (listen::Audience), its own game too. Nothing
// is kept for late joiners: the owner says its scene again every
// listen::kResayUs, and a game that comes within reach hears it at once.

#include "tandem/endpoint.hpp"

#include <cmath>

namespace tandem {
namespace {
// The audiences are looked at again this often (players move).
constexpr std::uint64_t kListenMovedUs = 250'000;

float Distance(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

// The NPCs a scene names that a game knows of, only: an actor it was never
// told of is left out (a referee's ids.unknown-npc).
template <class Known> void KeepKnown(proto::ListenScene &scene, const Known &known) {
  std::erase_if(scene.actors, [&](const proto::SceneActor &actor) { return !known(actor.npc); });
}
} // namespace

listen::Where Endpoint::ListenWhere() const {
  listen::Where where;
  for (const auto &[id, info] : m_players)
    where.players.push_back(id);
  where.position = [this](proto::PlayerId player) -> std::optional<proto::Vec3> {
    if (player == m_you)
      return m_ownPosition;
    if (const auto it = m_positions.find(player); it != m_positions.end())
      return it->second;
    return std::nullopt;
  };
  where.linked = [this](proto::PlayerId viewer, proto::PlayerId owner) {
    return viewer != owner && m_links.Linked(viewer, owner);
  };
  return where;
}

bool Endpoint::ShowsNpc(proto::PlayerId viewer, proto::NpcId npc) const {
  return m_npcs.contains(npc) && (NpcOwner(npc) == viewer || SharedWith(npc, viewer));
}

void Endpoint::DeliverListen(const std::vector<listen::Delivery> &deliveries,
                             std::vector<SessionEvent> &out) {
  for (const auto &delivery : deliveries) {
    if (delivery.to == m_you) {
      HearListen(delivery.scene, out);
    } else if (const auto peer = PeerOf(delivery.to)) {
      // Its cast names only the NPCs that game was told of (as SceneFor).
      auto mine = delivery.scene;
      KeepKnown(mine, [&](proto::NpcId npc) { return ShowsNpc(delivery.to, npc); });
      const std::pair key{mine.player, delivery.to};
      if (mine.scene == 0) {
        m_listenCast.erase(key);
      } else {
        auto &cast = m_listenCast[key];
        cast.clear();
        for (const auto &actor : mine.actors)
          cast.push_back(actor.npc);
      }
      Send(*peer, mine);
    }
  }
}

void Endpoint::ToListeners(proto::PlayerId owner, const proto::Message &message, net::PeerId except,
                           std::vector<SessionEvent> &out) {
  const auto *line = std::get_if<proto::ListenLine>(&message);
  const auto *pose = std::get_if<proto::ListenPose>(&message);
  for (const auto listener : m_listenAudience.Of(owner)) {
    if (listener == m_you) {
      if (pose)
        HearListenPose(*pose, out);
      else if (line && m_listenHeard.contains(owner))
        out.push_back(events::Listened{*line});
      continue;
    }
    const auto peer = PeerOf(listener);
    if (!peer || *peer == except)
      continue;
    // Of the cast that game was told of (one it was not, or does not show,
    // names nobody to it: sim-fuzz, a body of an NPC shown to it after its
    // scene was said, listen.not-cast).
    const auto told = m_listenCast.find({owner, listener});
    const auto cast = [&](proto::NpcId npc) {
      return told != m_listenCast.end() &&
             std::ranges::find(told->second, npc) != told->second.end() && ShowsNpc(listener, npc);
    };
    if (pose && !cast(pose->npc))
      continue;
    if (line && line->speaker != 0 && !cast(line->speaker)) {
      // Its speaker is nobody that game shows: its subtitle only.
      auto blank = *line;
      blank.speaker = 0;
      Send(*peer, blank);
      continue;
    }
    Send(*peer, message);
  }
}

void Endpoint::HearListen(const proto::ListenScene &scene, std::vector<SessionEvent> &out) {
  if (scene.player == m_you || scene.player == proto::kNoPlayer)
    return;
  if (scene.scene == 0) {
    const auto it = m_listenHeard.find(scene.player);
    if (it == m_listenHeard.end() || it->second.play != scene.play)
      return; // the end of a play we never heard
    m_listenHeard.erase(it);
    std::erase_if(m_listenDecoders,
                  [&](const auto &entry) { return entry.first.first == scene.player; });
  } else {
    auto mine = scene;
    // Only the NPCs our game shows (a cast is named by session ids).
    KeepKnown(mine, [&](proto::NpcId npc) { return m_npcs.contains(npc); });
    if (const auto it = m_listenHeard.find(scene.player);
        it != m_listenHeard.end() && it->second == mine)
      return; // a repeat: nothing new for our game
    m_listenHeard[scene.player] = mine;
    out.push_back(events::Listened{mine});
    return;
  }
  out.push_back(events::Listened{scene});
}

void Endpoint::HearListenPose(const proto::ListenPose &pose, std::vector<SessionEvent> &out) {
  const auto heard = m_listenHeard.find(pose.player);
  if (heard == m_listenHeard.end() || !m_npcs.contains(pose.npc) ||
      std::ranges::none_of(heard->second.actors,
                           [&](const auto &actor) { return actor.npc == pose.npc; }))
    return;
  if (const auto decoded = m_listenDecoders[{pose.player, pose.npc}].Decode(pose.frame)) {
    const auto whole = pose::ForActor(pose.npc, *decoded);
    if (m_receivedTap)
      m_receivedTap(whole);
    out.push_back(events::HostActorPose{whole});
  }
}

void Endpoint::SendListen(proto::Message message) {
  Record(message);
  if (!IsJoined() || m_ended)
    return;
  if (auto *scene = std::get_if<proto::ListenScene>(&message)) {
    scene->player = m_you;
    if (!proto::Fits(*scene))
      return;
    if (scene->scene == 0) {
      if (!m_listenOut || m_listenOut->play != scene->play)
        return;
      m_listenOut.reset();
      m_listenEncoders.clear();
    } else {
      m_listenOut = *scene;
    }
  } else if (auto *line = std::get_if<proto::ListenLine>(&message)) {
    line->player = m_you;
    // A line of our scene now, by one of its actors or our own V.
    if (!m_listenOut || line->play != m_listenOut->play || !proto::Fits(*line))
      return;
    if (line->speakerPlayer != proto::kNoPlayer && line->speakerPlayer != m_you)
      return;
    if (line->speaker != 0 && std::ranges::none_of(m_listenOut->actors, [&](const auto &actor) {
          return actor.npc == line->speaker;
        }))
      return;
  } else {
    return;
  }
  if (IsHost())
    OnListen(m_you, message, 0, m_pending);
  else
    Send(m_hostPeer, message);
}

void Endpoint::OnListen(proto::PlayerId owner, const proto::Message &message, net::PeerId from,
                        std::vector<SessionEvent> &out) {
  if (const auto *said = std::get_if<proto::ListenScene>(&message)) {
    auto scene = *said;
    scene.player = owner;
    if (scene.scene != 0)
      KeepKnown(scene, [&](proto::NpcId npc) { return m_npcs.contains(npc); });
    if (!proto::Fits(scene))
      return;
    DeliverListen(m_listenAudience.Said(scene, ListenWhere()), out);
    return;
  }
  if (const auto *said = std::get_if<proto::ListenLine>(&message)) {
    auto line = *said;
    line.player = owner;
    const auto *scene = m_listenAudience.SceneOf(owner);
    if (!scene || scene->play != line.play || !proto::Fits(line))
      return;
    // The owner speaks for its own V and the actors of its scene only.
    if (line.speakerPlayer != proto::kNoPlayer && line.speakerPlayer != owner)
      return;
    if (line.speaker != 0 && !m_listenAudience.Casts(owner, line.speaker))
      return;
    ToListeners(owner, line, from, out);
    return;
  }
  if (const auto *said = std::get_if<proto::ListenPose>(&message)) {
    auto pose = *said;
    pose.player = owner;
    if (!m_listenAudience.Casts(owner, pose.npc))
      return;
    ToListeners(owner, pose, from, out);
  }
}

void Endpoint::SendListenPose(const proto::ActorPose &actor) {
  if (!m_listenOut)
    return;
  // Nobody near to see it: not sent at all.
  const auto &scene = *m_listenOut;
  const float reach = listen::kLeaveMetres + scene.radius;
  if (std::ranges::none_of(m_positions, [&](const auto &entry) {
        return entry.first != m_you && Distance(entry.second, scene.anchor) <= reach;
      }))
    return;
  const auto now = net::NowUs();
  const auto stream = scene::StreamOf(actor.npc, proto::kRigBody);
  if (!m_listenPacer.Due(stream, 1.f, now))
    return;
  auto pose = actor;
  pose.seq = ++m_listenSeq;
  pose.timeUs = HostNowUs();
  const auto [encoder, fresh] = m_listenEncoders.try_emplace(pose.npc);
  if (fresh) // as a story actor's: a key every 2 s, bones within 0.006 rad kept
    encoder->second.Pace(64, 2'000'000, 0.006f);
  const proto::Message frame = proto::ListenPose{
      .player = m_you, .npc = pose.npc, .frame = encoder->second.Encode(pose::FromActor(pose))};
  m_listenPacer.Sent(stream, proto::Encode(frame).size(), now);
  if (IsHost())
    ToListeners(m_you, frame, 0, m_pending);
  else
    Send(m_hostPeer, frame);
}

void Endpoint::UpdateListen(std::vector<SessionEvent> &out) {
  const auto now = net::NowUs();
  if (now - m_listenMovedUs < kListenMovedUs)
    return;
  m_listenMovedUs = now;
  DeliverListen(m_listenAudience.Moved(ListenWhere()), out);
}

void Endpoint::ForgetListen(proto::PlayerId player, std::vector<SessionEvent> &out) {
  if (IsHost()) {
    DeliverListen(m_listenAudience.Forget(player), out);
    std::erase_if(m_listenCast, [&](const auto &entry) {
      return entry.first.first == player || entry.first.second == player;
    });
  }
  // Its scene is over for our game (the host's end may come too: a repeat).
  if (const auto it = m_listenHeard.find(player); it != m_listenHeard.end()) {
    const proto::ListenScene end{.player = player, .play = it->second.play};
    m_listenHeard.erase(it);
    out.push_back(events::Listened{end});
  }
  std::erase_if(m_listenDecoders, [&](const auto &entry) { return entry.first.first == player; });
}
} // namespace tandem
