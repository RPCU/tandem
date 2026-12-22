// Physics props in the session (docs/architecture/props.md): a placed prop
// with a physics body that something moved is simulated by the game that
// runs the area round it (AreaOwner), which says how it moves and where it
// rests; the players linked with that game hold their own instance of the
// prop to its word. One game speaks for a moving prop at a time, first word
// first (props::Speakers, the host's). The host keeps where moved props came
// to rest (the session's record: late joiners, players who come later, the
// world digest) and routes a push one game's V gave a prop to the game that
// runs it, and that game's refusal back (PropRefused).

#include "tandem/endpoint.hpp"

#include <cmath>

namespace tandem {
namespace {
bool Finite(const proto::Vec3 &v) {
  return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z);
}
bool Finite(const proto::Quat &q) {
  return std::isfinite(q.i) && std::isfinite(q.j) && std::isfinite(q.k) && std::isfinite(q.r);
}
} // namespace

bool Endpoint::SendPropStates(proto::PropStates states) {
  if (m_tracer)
    m_tracer->Call(proto::Message(states));
  if (!IsJoined() || m_ended || !proto::Fits(states))
    return false;
  std::erase_if(states.props, [](const proto::PropEntry &prop) { return !Finite(prop.position); });
  if (states.props.empty())
    return false;
  states.owner = m_you;
  states.timeUs = HostNowUs();
  // The host's own word goes through its arbitration as a guest's does.
  if (IsHost())
    return OnPropStates(std::move(states), std::nullopt, nullptr);
  // A prop another game speaks for is that game's to say. Ours to finish
  // while we speak for it, even once our area went to another game (as our
  // rest, and the host's arbitration): dropped, its motion went silent
  // halfway, the other games let their copies go to their own physics 2 s
  // later, and its rest, past our word, was refused too. A new one needs our
  // area, or its owner's world having no body of it (a refused push,
  // OnHostProps).
  const auto now = net::NowUs();
  const bool area = OwnsArea();
  std::erase_if(states.props, [&](const proto::PropEntry &prop) {
    const props::Key key{prop.entity, prop.part};
    const auto speaker = m_propSpeakers.Of(key, now);
    if (speaker)
      return *speaker != m_you;
    return !area && !m_propsGiven.contains(key);
  });
  if (states.props.empty())
    return false;
  for (const auto &prop : states.props)
    m_propSpeakers.Heard({prop.entity, prop.part}, m_you, now);
  Send(m_hostPeer, states);
  return true;
}

bool Endpoint::SendPropRest(proto::PropRest rest) {
  if (m_tracer)
    m_tracer->Call(proto::Message(rest));
  if (!IsJoined() || m_ended || rest.entity == 0 || !Finite(rest.position) ||
      !Finite(rest.orientation))
    return false;
  const auto now = net::NowUs();
  const auto speaker = m_propSpeakers.Of({rest.entity, rest.part}, now);
  if (speaker && *speaker != m_you)
    return false;
  rest.owner = m_you;
  if (IsHost()) {
    const auto before = m_propsRefused;
    OnPropRest(rest, nullptr);
    return m_propsRefused == before;
  }
  // Ours to finish while we speak for it, even once our area went to
  // another game; a new one needs our area.
  if (!speaker && !OwnsArea())
    return false;
  m_propSpeakers.Heard({rest.entity, rest.part}, m_you, now);
  Send(m_hostPeer, rest);
  return true;
}

void Endpoint::SendPropPush(proto::PropPush push) {
  if (m_tracer)
    m_tracer->Call(proto::Message(push));
  if (!IsJoined() || m_ended || push.entity == 0 || !Finite(push.position) ||
      !Finite(push.velocity))
    return;
  push.player = m_you;
  push.timeUs = HostNowUs();
  if (IsHost())
    OnPropPush(push, nullptr);
  else
    Send(m_hostPeer, push);
}

void Endpoint::SendPropRefused(proto::PropRefused refused) {
  if (m_tracer)
    m_tracer->Call(proto::Message(refused));
  if (!IsJoined() || m_ended || refused.entity == 0 ||
      static_cast<std::uint8_t>(refused.reason) > proto::kPropRefusalMax ||
      refused.player == m_you || refused.player == proto::kNoPlayer)
    return;
  refused.owner = m_you;
  if (IsHost())
    OnPropRefused(refused, nullptr);
  else
    Send(m_hostPeer, refused);
}

std::optional<proto::PlayerId> Endpoint::PropSpeaker(std::uint64_t entity,
                                                     std::uint8_t part) const {
  return m_propSpeakers.Of({entity, part}, net::NowUs());
}

bool Endpoint::OnPropStates(proto::PropStates states, std::optional<net::PeerId> peer,
                            std::vector<SessionEvent> *out) {
  const auto now = net::NowUs();
  const auto player = states.owner;
  const bool ownsArea = AreaOwner(player) == player;
  m_propSpeakers.Expire(now);
  const auto before = states.props.size();
  std::erase_if(states.props, [&](const proto::PropEntry &prop) {
    if (!Finite(prop.position))
      return true;
    const auto claimed = m_propSpeakers.Try({prop.entity, prop.part}, player, now, ownsArea);
    if (claimed != props::Claimed::Taken && player != m_you)
      ++(claimed == props::Claimed::Other ? m_propWordsRefused.statesOther
                                          : m_propWordsRefused.statesArea);
    return claimed != props::Claimed::Taken;
  });
  m_propsRefused += before - states.props.size();
  if (states.props.empty())
    return false;
  // For the players linked with its game, as its NPCs' states.
  ShareNpc(states, player, peer.value_or(0));
  if (out && player != m_you && Sees(m_you, player))
    out->push_back(events::PropsMoved{std::move(states)});
  return true;
}

void Endpoint::OnPropRest(proto::PropRest rest, std::vector<SessionEvent> *out) {
  const auto now = net::NowUs();
  const auto player = rest.owner;
  if (!Finite(rest.position) || !Finite(rest.orientation)) {
    ++m_propsRefused;
    return;
  }
  const auto claimed =
      m_propSpeakers.Try({rest.entity, rest.part}, player, now, AreaOwner(player) == player);
  if (claimed != props::Claimed::Taken) {
    ++m_propsRefused;
    if (player != m_you)
      ++(claimed == props::Claimed::Other ? m_propWordsRefused.restsOther
                                          : m_propWordsRefused.restsArea);
    return;
  }
  const bool known = m_propRecord.Knows({rest.entity, rest.part});
  if (!m_propRecord.Note(rest)) {
    // The same rest again, or a new prop past a full record.
    if (!known)
      ++m_propsRefused;
    else if (player != m_you)
      ++m_propWordsRefused.restsSame;
    return;
  }
  // To everyone, its teller too (for its record): one away from it puts the
  // prop there when it comes.
  Broadcast(rest);
  if (out && player != m_you)
    out->push_back(events::PropRested{rest});
}

void Endpoint::OnPropPush(proto::PropPush push, std::vector<SessionEvent> *out) {
  const auto now = HostNowUs();
  if (now > push.timeUs && now - push.timeUs > proto::kPropPushMaxAgeUs) {
    // A kick a stall held back is wrong late: not passed on, answered.
    ++m_propsRefused;
    AnswerPush(push, proto::PropRefusal::Late, out);
    return;
  }
  // Its speaker, while one speaks; else the game that runs the pusher's area.
  auto to = AreaOwner(push.player);
  if (const auto speaker = m_propSpeakers.Of({push.entity, push.part}, net::NowUs()))
    to = *speaker;
  if (to == push.player) {
    // Its own to simulate: nobody else's to give, and its game is told so,
    // never left to wait for a word no game will say (pair-combat-target
    // 2026-12-06: a guest's piece it followed, then gone there, touched and
    // pushed within kHoldUs of its last word; dropped here, put back there).
    ++m_propsRefused;
    AnswerPush(push, proto::PropRefusal::Yours, out);
    return;
  }
  // That game answers it (OnPropRefused), wherever the pusher's V goes.
  m_propRouted.Note({push.entity, push.part}, push.player, to, net::NowUs());
  if (RouteToPlayer(to, push, push.player) && out)
    out->push_back(events::PropPushed{push});
}

void Endpoint::AnswerPush(const proto::PropPush &push, proto::PropRefusal reason,
                          std::vector<SessionEvent> *out) {
  const proto::PropRefused refused{.owner = m_you,
                                   .player = push.player,
                                   .entity = push.entity,
                                   .part = push.part,
                                   .reason = reason};
  // The pusher's game speaks for it from now, its area or not.
  m_propSpeakers.Heard({push.entity, push.part}, push.player, net::NowUs());
  if (push.player != m_you) {
    RouteToPlayer(push.player, refused, m_you);
    return;
  }
  // Our own push (SendPropPush): our game hears the answer at its next update.
  (out ? *out : m_pending).push_back(events::PropPushRefused{refused});
}

void Endpoint::OnPropRefused(proto::PropRefused refused, std::vector<SessionEvent> *out) {
  // Only from the game the push went to (OnPropPush, props::Routed), even
  // once the pusher's area moved on; none noted: its speaker, else the game
  // that runs the pusher's area.
  const props::Key key{refused.entity, refused.part};
  const auto now = net::NowUs();
  auto to = AreaOwner(refused.player);
  if (const auto routed = m_propRouted.To(key, refused.player, now))
    to = *routed;
  else if (const auto speaker = m_propSpeakers.Of(key, now))
    to = *speaker;
  if (refused.entity == 0 || refused.owner != to || refused.owner == refused.player) {
    ++m_propsRefused;
    return;
  }
  m_propRouted.Answered(key, refused.player);
  // No such body in the owner's world, or none it could give in time: the
  // pusher's game speaks for it now (its states and rest pass while it
  // speaks, its area or not).
  if (refused.reason != proto::PropRefusal::Broken)
    m_propSpeakers.Heard(key, refused.player, net::NowUs());
  if (RouteToPlayer(refused.player, refused, refused.owner) && out)
    out->push_back(events::PropPushRefused{refused});
}

bool Endpoint::OnGuestProps(net::PeerId peer, proto::PlayerId player, const proto::Message &message,
                            std::vector<SessionEvent> &out) {
  if (const auto *states = std::get_if<proto::PropStates>(&message)) {
    // Who says is the connection, never the message.
    auto mine = *states;
    mine.owner = player;
    OnPropStates(std::move(mine), peer, &out);
    return true;
  }
  if (const auto *rest = std::get_if<proto::PropRest>(&message)) {
    auto mine = *rest;
    mine.owner = player;
    OnPropRest(mine, &out);
    return true;
  }
  if (const auto *push = std::get_if<proto::PropPush>(&message)) {
    auto mine = *push;
    mine.player = player;
    OnPropPush(mine, &out);
    return true;
  }
  if (const auto *refused = std::get_if<proto::PropRefused>(&message)) {
    auto mine = *refused;
    mine.owner = player;
    OnPropRefused(mine, &out);
    return true;
  }
  return false;
}

bool Endpoint::OnHostProps(const proto::Message &message, std::vector<SessionEvent> &out) {
  const auto now = net::NowUs();
  if (const auto *states = std::get_if<proto::PropStates>(&message)) {
    // Another game's word (never our own back): it speaks for these, and
    // ours stays silent about them.
    if (states->owner == m_you || states->owner == proto::kNoPlayer)
      return true;
    // (Those silent past their hold first, as the host does: one entry per
    // prop ever heard stayed for the session.)
    m_propSpeakers.Expire(now);
    for (const auto &prop : states->props)
      m_propSpeakers.Heard({prop.entity, prop.part}, states->owner, now);
    out.push_back(events::PropsMoved{*states});
    return true;
  }
  if (const auto *rest = std::get_if<proto::PropRest>(&message)) {
    // Kept as the host sent it (our own back too: the record is the
    // session's); shown unless it is our own.
    if (!m_propRecord.Note(*rest))
      return true;
    if (rest->owner != m_you) {
      m_propSpeakers.Heard({rest->entity, rest->part}, rest->owner, now);
      out.push_back(events::PropRested{*rest});
    }
    return true;
  }
  if (const auto *push = std::get_if<proto::PropPush>(&message)) {
    if (push->player != m_you)
      out.push_back(events::PropPushed{*push});
    return true;
  }
  if (const auto *refused = std::get_if<proto::PropRefused>(&message)) {
    // The answer to our own push only; no such body there, or none given in
    // time: ours to say.
    if (refused->player != m_you || refused->owner == m_you)
      return true;
    if (refused->reason != proto::PropRefusal::Broken) {
      m_propSpeakers.Heard({refused->entity, refused->part}, m_you, now);
      m_propsGiven.insert({refused->entity, refused->part});
    }
    out.push_back(events::PropPushRefused{*refused});
    return true;
  }
  return false;
}
} // namespace tandem
