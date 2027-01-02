#include "tandem/story.hpp"

#include "tandem/consistency.hpp"
#include "tandem/scene.hpp"

#include <algorithm>
#include <array>
#include <cmath>

namespace tandem::story {
bool Record::Note(const proto::Message &message) {
  if (const auto *journal = std::get_if<proto::Journal>(&message)) {
    auto next = journal->snapshot ? std::map<std::uint32_t, proto::JournalChange>{} : m_journal;
    for (const auto &entry : journal->entries) {
      // Inactive is what a joiner gets for anything not in the snapshot.
      if (entry.state <= 1)
        next.erase(entry.hash);
      else
        next[entry.hash] = {entry.hash, entry.state, 0};
    }
    const bool changed = next != m_journal || (journal->snapshot && !m_haveJournal);
    m_journal = std::move(next);
    m_haveJournal = m_haveJournal || journal->snapshot;
    return changed;
  }
  if (const auto *tracked = std::get_if<proto::Tracked>(&message)) {
    const bool changed = m_tracked != *tracked;
    m_tracked = *tracked;
    return changed;
  }
  if (const auto *call = std::get_if<proto::PhoneCall>(&message)) {
    // A call that ended is nothing for a joiner.
    std::optional<proto::PhoneCall> next;
    if (call->phase != 3 && call->phase != 0)
      next = *call;
    // An ended call always says so (the guest's phone hangs up).
    const bool changed = next != m_call || !next;
    m_call = next;
    return changed;
  }
  if (const auto *hub = std::get_if<proto::ChoiceHub>(&message)) {
    std::optional<proto::ChoiceHub> next;
    if (!hub->options.empty())
      next = *hub;
    const bool changed = next != m_hub || !next;
    m_hub = next;
    return changed;
  }
  if (const auto *state = std::get_if<proto::StoryState>(&message)) {
    const auto it = m_states.find(state->player);
    const bool changed = it == m_states.end() || it->second != *state;
    m_states[state->player] = *state;
    return changed;
  }
  if (const auto *effect = std::get_if<proto::StoryEffect>(&message)) {
    if (effect->applied) {
      const auto it = m_effects.find(effect->effect);
      const bool changed = it == m_effects.end() || it->second != *effect;
      m_effects[effect->effect] = *effect;
      return changed;
    }
    return m_effects.erase(effect->effect) > 0;
  }
  if (const auto *restrictions = std::get_if<proto::StoryRestrictions>(&message)) {
    // The whole set each time; a repeat (a resync of what never changed)
    // changes nothing, the explicit "none" of a resync included.
    const bool changed = restrictions->effects != m_restrictions.effects;
    m_restrictions = *restrictions;
    return changed;
  }
  if (const auto *objectives = std::get_if<proto::QuestObjectives>(&message)) {
    // The whole set each time: a repeat changes nothing, the first word (an
    // empty one too) is news.
    const bool changed = !m_objectivesSaid || *objectives != m_objectives;
    m_objectives = *objectives;
    m_objectivesSaid = true;
    return changed;
  }
  if (const auto *progress = std::get_if<proto::StoryProgress>(&message)) {
    const bool changed = !m_progressSaid || *progress != m_progress;
    m_progress = *progress;
    m_progressSaid = true;
    return changed;
  }
  if (const auto *prefabs = std::get_if<proto::WorldPrefabs>(&message)) {
    // The whole set each time, as the restrictions: a repeat changes nothing.
    const bool changed = prefabs->prefabs != m_prefabs.prefabs;
    m_prefabs = *prefabs;
    return changed;
  }
  if (const auto *done = std::get_if<proto::OpenWorldDone>(&message)) {
    // The whole set each time, as the prefabs: a repeat changes nothing.
    // The first one, an empty one too, is news: a guest's mirror waits for
    // the host's word before it shows anything (openworld::Mirror).
    const bool changed = !m_openWorldSaid || done->markers != m_openWorld.markers ||
                         done->active != m_openWorld.active;
    m_openWorld = *done;
    m_openWorldSaid = true;
    return changed;
  }
  if (const auto *world = std::get_if<proto::HostWorld>(&message)) {
    // The whole state each time, as the activities: a repeat changes
    // nothing, the first word (an empty one too) is news.
    const bool changed = !m_hostWorldSaid || *world != m_hostWorld;
    m_hostWorld = *world;
    m_hostWorldSaid = true;
    return changed;
  }
  if (const auto *nodes = std::get_if<proto::HostWorldNodes>(&message)) {
    const bool changed = !m_hostNodesSaid || *nodes != m_hostNodes;
    m_hostNodes = *nodes;
    m_hostNodesSaid = true;
    return changed;
  }
  if (const auto *gates = std::get_if<proto::StoryGates>(&message)) {
    const auto it = m_gates.find(gates->player);
    const bool changed = it == m_gates.end() || it->second != *gates;
    m_gates[gates->player] = *gates;
    return changed;
  }
  if (const auto *scene = std::get_if<proto::SceneState>(&message)) {
    std::optional<proto::SceneState> next;
    if (scene->scene != 0)
      next = *scene;
    // Another play, or none: the old one's cast and lines went with it.
    if (!next || !m_scene || m_scene->play != next->play) {
      m_cast.reset();
      m_props.clear();
      m_placed.clear();
      m_grips.clear();
      m_section.reset();
      m_look.reset();
      std::erase_if(m_lines, [](const proto::SceneLine &line) { return line.play != 0; });
    }
    // An end always says so (the guest lets its proxies go).
    const bool changed = next != m_scene || !next;
    m_scene = next;
    return changed;
  }
  if (const auto *cast = std::get_if<proto::SceneCast>(&message)) {
    if (!m_scene || m_scene->play != cast->play)
      return false; // of a play that is over
    const bool changed = m_cast != *cast;
    m_cast = *cast;
    return changed;
  }
  if (const auto *prop = std::get_if<proto::SceneProp>(&message)) {
    if (!m_scene || m_scene->play != prop->play)
      return false; // of a play that is over
    if (prop->flags & proto::kPropGone) {
      m_grips.erase(prop->prop);
      return m_props.erase(prop->prop) > 0;
    }
    const auto it = m_props.find(prop->prop);
    if (it != m_props.end() && it->second == *prop)
      return false;
    if (it == m_props.end() && m_props.size() >= proto::kMaxSceneProps)
      return false;
    m_props[prop->prop] = *prop;
    return true;
  }
  if (const auto *place = std::get_if<proto::ScenePlace>(&message)) {
    if (!m_scene || m_scene->play != place->play)
      return false; // of a play that is over
    if (place->flags & proto::kPropGone)
      return m_placed.erase(place->prop) > 0;
    const auto it = m_placed.find(place->prop);
    if (it != m_placed.end() && it->second == *place)
      return false;
    if (it == m_placed.end() && m_placed.size() >= proto::kMaxSceneProps)
      return false;
    m_placed[place->prop] = *place;
    return true;
  }
  // A held prop's grip, the section, the picture: the latest of the play.
  if (const auto *grip = std::get_if<proto::SceneGrip>(&message)) {
    if (!m_scene || m_scene->play != grip->play || !m_props.contains(grip->prop))
      return false; // of a play that is over, or of a prop nobody holds
    const auto it = m_grips.find(grip->prop);
    if (it != m_grips.end() && it->second == *grip)
      return false;
    m_grips[grip->prop] = *grip;
    return true;
  }
  if (const auto *section = std::get_if<proto::SceneSection>(&message)) {
    if (!m_scene || m_scene->play != section->play || m_section == *section)
      return false;
    m_section = *section;
    return true;
  }
  if (const auto *look = std::get_if<proto::SceneLook>(&message)) {
    if (!m_scene || m_scene->play != look->play || m_look == *look)
      return false;
    m_look = *look;
    return true;
  }
  if (const auto *line = std::get_if<proto::SceneLine>(&message)) {
    const auto same = [&](const proto::SceneLine &kept) { return kept.line == line->line; };
    if (line->flags & proto::kVoiceStop)
      return std::erase_if(m_lines, same) > 0;
    if (line->play != 0 && (!m_scene || m_scene->play != line->play))
      return false;
    if (std::ranges::find(m_lines, *line) != m_lines.end())
      return false;
    std::erase_if(m_lines, same);
    m_lines.push_back(*line);
    if (m_lines.size() > kKeptLines)
      m_lines.erase(m_lines.begin());
    return true;
  }
  return true; // nothing kept: every one counts
}

std::uint32_t Record::Digest(const std::function<bool(proto::NpcId)> &shown) const {
  const auto sees = [&](proto::NpcId npc) { return !shown || shown(npc); };
  consistency::Hasher hash;
  hash.Add(std::uint64_t{m_haveJournal});
  for (const auto &[key, entry] : m_journal)
    hash.Add(std::uint64_t{key}).Add(std::uint64_t{entry.state});
  hash.Add(std::uint64_t{m_tracked ? m_tracked->hash + 1ull : 0ull});
  // The scene: which one and who is in it (its staging moves too often).
  hash.Add(std::uint64_t{m_scene ? m_scene->scene : 0u})
      .Add(std::uint64_t{m_scene ? m_scene->play : 0u});
  if (m_cast)
    for (const auto &actor : m_cast->actors)
      if (sees(actor.npc))
        hash.Add(std::uint64_t{actor.npc}).Add(std::uint64_t{actor.flags});
  // Its props: one lost would stay in a proxy's hand, or never get there.
  for (const auto &[id, prop] : m_props)
    if (prop.holder == 0 || sees(prop.holder))
      hash.Add(std::uint64_t{id})
          .Add(prop.record)
          .Add(std::uint64_t{prop.holder})
          .Add(std::uint64_t{prop.holderPlayer})
          .Add(std::uint64_t{prop.flags});
  // The props set down: which ones (where they are moves too often).
  for (const auto &[id, place] : m_placed)
    hash.Add(static_cast<std::uint64_t>(id) | std::uint64_t{1} << 32).Add(place.entity);
  // The host's restrictions: a lift lost would hold a guest for good.
  hash.Add(std::uint64_t{m_restrictions.effects.size()});
  for (const auto effect : m_restrictions.effects)
    hash.Add(effect);
  // The host's world prefabs: a change lost would keep an interior loaded
  // in a guest's world, or missing, for good.
  hash.Add(std::uint64_t{m_prefabs.prefabs.size()} | std::uint64_t{1} << 40);
  for (const auto prefab : m_prefabs.prefabs)
    hash.Add(prefab);
  // The host's objectives: a counter lost would read wrong on a guest's
  // tracker until the next change; a pin's place moves too often (its
  // objective and NPC only).
  hash.Add(std::uint64_t{m_objectives.counters.size()} | std::uint64_t{1} << 43 |
           std::uint64_t{m_objectivesSaid} << 44);
  for (const auto &counter : m_objectives.counters)
    hash.Add(std::uint64_t{counter.objective}).Add(static_cast<std::uint64_t>(counter.value));
  for (const auto &pin : m_objectives.pins)
    hash.Add(std::uint64_t{pin.objective} << 32 | pin.npc);
  // The host's story mark: a joiner's notes read it.
  hash.Add(std::uint64_t{m_progress.mainDone} | std::uint64_t{m_progress.flags} << 16 |
           std::uint64_t{m_progressSaid} << 24 | std::uint64_t{1} << 48);
  // The host's open-world activities done: one lost would show a done
  // hustle open on a guest's map (and run it) for good.
  hash.Add(std::uint64_t{m_openWorld.markers.size()} | std::uint64_t{1} << 41 |
           std::uint64_t{m_openWorldSaid} << 42);
  for (const auto marker : m_openWorld.markers)
    hash.Add(std::uint64_t{marker});
  // Its airdrops running now (protocol 55): one lost would keep a guest's
  // map without the host's drop, or with one long gone. Hashed only when
  // there is one (a session without digests as before: the golden traces).
  if (!m_openWorld.active.empty()) {
    hash.Add(std::uint64_t{m_openWorld.active.size()} | std::uint64_t{1} << 43);
    for (const auto &pin : m_openWorld.active)
      hash.Add(std::uint64_t{pin.marker} |
               std::uint64_t{static_cast<std::uint32_t>(std::lround(pin.position.x))} << 32);
  }
  // The host's world: a change lost would keep a guest's gates and story
  // people as they were for good. Hashed only once said (a session without
  // it digests as before: the golden traces).
  if (m_hostWorldSaid) {
    hash.Add(std::uint64_t{m_hostWorld.facts.size()} |
             std::uint64_t{m_hostWorld.entries.size()} << 16 | std::uint64_t{1} << 43)
        .Add(std::uint64_t{m_hostWorld.catalogue});
    for (const auto &fact : m_hostWorld.facts)
      hash.Add(std::uint64_t{fact.index} << 32 | static_cast<std::uint32_t>(fact.value));
    for (const auto &entry : m_hostWorld.entries)
      hash.Add(std::uint64_t{entry.index} << 8 | entry.phase);
  }
  // Its world nodes and variants: a change lost would keep a barricade or a
  // quest's set dressing as the guest's own story left it. Hashed only once
  // said, as the host's world.
  if (m_hostNodesSaid) {
    hash.Add(std::uint64_t{m_hostNodes.nodes.size()} |
             std::uint64_t{m_hostNodes.variants.size()} << 16 | std::uint64_t{1} << 45)
        .Add(std::uint64_t{m_hostNodes.catalogue});
    for (const auto &node : m_hostNodes.nodes)
      hash.Add(std::uint64_t{node.index} << 8 | node.show);
    for (const auto &variant : m_hostNodes.variants)
      hash.Add(std::uint64_t{1} << 40 | std::uint64_t{variant.index} << 8 | variant.show);
  }
  return hash.Value();
}

std::vector<proto::Message> Record::SceneCastNow() const {
  std::vector<proto::Message> out;
  if (!m_scene)
    return out;
  if (m_cast)
    out.push_back(*m_cast);
  for (const auto &[id, prop] : m_props)
    out.push_back(prop);
  // Their grips after them (a guest keeps a grip only of a prop it holds).
  for (const auto &[id, grip] : m_grips)
    out.push_back(grip);
  return out;
}

void Record::Forget(proto::PlayerId player, proto::PlayerId host) {
  m_states.erase(player);
  m_gates.erase(player);
  if (m_call && m_call->answeredBy == player)
    m_call->answeredBy = host;
}

std::optional<proto::StoryGates> Record::GatesOf(proto::PlayerId player) const {
  const auto it = m_gates.find(player);
  if (it == m_gates.end())
    return std::nullopt;
  return it->second;
}

std::vector<proto::Message> Record::ForJoiner(std::uint64_t hostNowUs) const {
  std::vector<proto::Message> out;
  // No snapshot from the host's game yet: nothing to say (an empty one
  // would empty the joiner's journal).
  if (m_haveJournal) {
    proto::Journal snapshot{.snapshot = true};
    snapshot.entries.reserve(m_journal.size());
    for (const auto &[hash, entry] : m_journal)
      snapshot.entries.push_back(entry);
    out.push_back(std::move(snapshot));
  }
  if (m_tracked)
    out.push_back(*m_tracked);
  for (const auto &[player, state] : m_states)
    out.push_back(state);
  if (m_call)
    out.push_back(*m_call);
  if (m_hub)
    out.push_back(*m_hub);
  for (const auto &[id, effect] : m_effects)
    out.push_back(effect);
  if (RestrictionsOn())
    out.push_back(m_restrictions);
  if (PrefabsOn())
    out.push_back(m_prefabs);
  if (m_openWorldSaid)
    out.push_back(m_openWorld);
  if (m_objectivesSaid)
    out.push_back(m_objectives);
  if (m_progressSaid)
    out.push_back(m_progress);
  if (m_hostWorldSaid)
    out.push_back(m_hostWorld);
  if (m_hostNodesSaid)
    out.push_back(m_hostNodes);
  for (const auto &[player, gates] : m_gates)
    out.push_back(gates);
  if (m_scene) {
    out.push_back(*m_scene);
    if (m_cast)
      out.push_back(*m_cast);
    for (const auto &[id, prop] : m_props)
      out.push_back(prop);
    for (const auto &[id, place] : m_placed)
      out.push_back(place);
    for (const auto &[id, grip] : m_grips)
      out.push_back(grip);
    if (m_section)
      out.push_back(*m_section);
    if (m_look)
      out.push_back(*m_look);
  }
  for (const auto &line : m_lines) {
    const float seconds = line.duration > 0.f ? line.duration : scene::kUnknownLineSeconds;
    const auto endUs =
        line.startUs + static_cast<std::uint64_t>(static_cast<double>(seconds) * 1e6);
    if (hostNowUs == 0 || endUs > hostNowUs)
      out.push_back(line);
  }
  return out;
}

void Participation::Note(std::uint32_t quest, const std::vector<proto::PlayerId> &near,
                         std::uint64_t nowUs) {
  if (quest == 0)
    return;
  auto &players = m_players[quest];
  players.insert(near.begin(), near.end());
  m_lastQuest = quest;
  m_lastUs = nowUs;
}

Participation::Award Participation::Attribute(std::uint64_t nowUs,
                                              const std::vector<proto::PlayerId> &nearNow) const {
  Award award;
  if (m_lastQuest != 0 && nowUs >= m_lastUs && nowUs - m_lastUs <= kRewardWindowUs) {
    award.quest = m_lastQuest;
    // Near now counts too: the completion is usually the change that just
    // happened, noted with the same positions.
    std::set<proto::PlayerId> players = Of(m_lastQuest);
    players.insert(nearNow.begin(), nearNow.end());
    award.players.assign(players.begin(), players.end());
    return award;
  }
  award.players = nearNow;
  std::ranges::sort(award.players);
  return award;
}

std::set<proto::PlayerId> Participation::Of(std::uint32_t quest) const {
  const auto it = m_players.find(quest);
  return it == m_players.end() ? std::set<proto::PlayerId>{} : it->second;
}

void Participation::Forget(proto::PlayerId player) {
  for (auto &[quest, players] : m_players)
    players.erase(player);
}

namespace {
float Distance(const proto::Vec3 &a, const proto::Vec3 &b) {
  const float dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
  return std::sqrt(dx * dx + dy * dy + dz * dz);
}
} // namespace

bool InMoment(const MomentInput &in, bool was) {
  if (in.tier < 2 && !in.restricted)
    return false; // no moment on the host's side
  if (!in.grouped || in.away || !in.hostKnown)
    return false;
  const float near = was ? kMomentNearLeave : kMomentNear;
  if (Distance(in.guest, in.host) <= near)
    return true;
  if (!in.staged || !(in.radius >= 0.f))
    return false;
  const float area =
      std::min(in.radius, kMomentStageCap) + (was ? kMomentStageLeave : kMomentStageMargin);
  return Distance(in.guest, in.anchor) <= area;
}

std::uint16_t MomentReasons(const MomentSignals &signals) {
  if (signals.isPrivate)
    return 0;
  const bool play = signals.listed == moments::Verdict::Play;
  std::uint16_t reasons = 0;
  if (signals.tier >= 2)
    reasons |= kMomentScene;
  if (signals.tier >= 5 && !play)
    reasons |= kMomentCutscene;
  if (signals.restricted)
    reasons |= kMomentRestricted;
  if (signals.questMount)
    reasons |= kMomentMounted;
  if (signals.mode)
    reasons |= kMomentMode;
  if (signals.camera)
    reasons |= play ? kMomentMode : kMomentCamera;
  if (signals.elsewhere)
    reasons |= kMomentElsewhere;
  if (signals.test)
    reasons |= kMomentTest;
  if (signals.listed == moments::Verdict::Watch)
    reasons |= kMomentListed;
  return reasons;
}

namespace {
bool Held(bool &on, std::uint64_t &lastUs, bool now, std::uint64_t nowUs) {
  if (now) {
    on = true;
    lastUs = nowUs;
  } else if (on && (nowUs < lastUs || nowUs - lastUs >= kMomentHoldUs)) {
    on = false;
  }
  return on;
}
} // namespace

bool HostMoment::Update(std::uint16_t reasons, std::uint64_t nowUs) {
  Held(m_watch, m_watchLastUs, (reasons & kMomentWatch) != 0, nowUs);
  return Held(m_on, m_lastUs, reasons != 0, nowUs);
}

void HostMoment::Clear() {
  m_on = m_watch = false;
  m_lastUs = m_watchLastUs = 0;
}

Spectator::Change Spectator::Update(const SpectateInput &in) {
  const bool moment = in.hostMoment && !in.hostPrivate;
  if (!moment)
    m_shared = false;
  const bool ready = in.on && in.grouped && !in.ourAway && !in.hostPrivate;
  const bool able = ready && moment;
  if (able && !m_shared)
    m_shared = InMoment({.grouped = true,
                         .away = false,
                         .hostKnown = in.hostKnown,
                         .host = in.host,
                         .guest = in.guest,
                         .restricted = true},
                        false);
  const float distance = Distance(in.guest, in.host);
  Why why = Why::None;
  if (able && m_shared && in.hostWatch) {
    why = in.hostElsewhere ? Why::Elsewhere : in.hostTier >= 5 ? Why::Cutscene : Why::View;
  } else if (ready && in.cannotLoad &&
             (in.hostKnown
                  ? distance <= (m_why == Why::Missing ? kSpectateMissingLeave : kSpectateReach)
                  : m_why == Why::Missing)) {
    why = Why::Missing; // its V among walls our world does not have
  } else if (able && m_shared && !in.inVehicle) {
    const bool taken = m_watching && m_why == Why::Taken;
    if (m_watching && in.hostRiding)
      why = Why::Taken; // carried in its copy: until its ride ends
    else if (taken && !in.hostKnown)
      why = Why::Taken; // its puppet streaming in
    else if (in.hostFree && !taken)
      why = Why::None; // free roam under a restriction: its own way to go
    else if (in.hostKnown && in.hostRiding && distance > kSpectateLeftBehind)
      why = Why::Taken; // the moment's ride left without us
    else if (in.hostKnown && distance > (taken ? kSpectateReachBack : kSpectateReach))
      why = Why::Taken;
  }
  if (why == Why::None && able && m_shared && in.hostPose)
    why = Why::Pose; // no body of it to show: its own eyes
  if (why == Why::None && able && m_shared && in.chosen)
    why = Why::Chosen; // the player's own choice
  if (why == Why::None)
    m_declined = false; // the next reason is offered again
  if (m_declined)
    why = Why::None;
  const bool want = why != Why::None;
  m_why = why;
  if (want == m_watching)
    return Change::None;
  m_watching = want;
  return want ? Change::Start : Change::Stop;
}

Spectator::Change Spectator::Leave() {
  if (!m_watching)
    return Change::None;
  m_watching = false;
  m_declined = true;
  m_why = Why::None;
  return Change::Stop;
}

Spectator::Change Spectator::Lift() {
  m_declined = false;
  m_shared = false;
  m_why = Why::None;
  if (!m_watching)
    return Change::None;
  m_watching = false;
  return Change::Stop;
}

Restrictions::Change Restrictions::Update(bool inMoment, const std::vector<std::uint64_t> &holds,
                                          bool beside, std::uint64_t nowUs) {
  std::set<std::uint64_t> wanted(holds.begin(), holds.end());
  if (inMoment)
    wanted.insert(m_host.begin(), m_host.end());
  Change change;
  for (auto it = m_held.begin(); it != m_held.end();) {
    auto &held = it->second;
    if (wanted.contains(it->first)) {
      held.inMomentUs = inMoment ? nowUs : 0;
      ++it;
      continue;
    }
    if (held.ours && beside && held.inMomentUs != 0 && nowUs >= held.inMomentUs &&
        nowUs - held.inMomentUs < kLockLinger) {
      ++it;
      continue;
    }
    // Theirs is forgotten (ours to decide again next time), never removed.
    if (held.ours)
      change.remove.push_back(it->first);
    it = m_held.erase(it);
  }
  for (const auto effect : wanted)
    if (m_held.emplace(effect, Held{.ours = true, .inMomentUs = inMoment ? nowUs : 0}).second)
      change.apply.push_back(effect);
  return change;
}

void Restrictions::Theirs(std::uint64_t effect) {
  if (const auto it = m_held.find(effect); it != m_held.end())
    it->second.ours = false;
}

void Restrictions::Gone(std::uint64_t effect) { m_held.erase(effect); }

Restrictions::Change Restrictions::Lift() {
  Change change;
  for (const auto &[effect, held] : m_held)
    if (held.ours)
      change.remove.push_back(effect);
  m_held.clear();
  m_host.clear();
  return change;
}

bool Restrictions::Ours(std::uint64_t effect) const {
  const auto it = m_held.find(effect);
  return it != m_held.end() && it->second.ours;
}

std::size_t Restrictions::OursCount() const {
  return static_cast<std::size_t>(
      std::ranges::count_if(m_held, [](const auto &held) { return held.second.ours; }));
}

void CallArbiter::Update(const proto::PhoneCall &call) {
  if (m_call && m_call->contact == call.contact && call.phase != 1)
    m_call = {call.contact, call.phase, call.mode, call.visuals, call.flags, m_call->answeredBy};
  else
    m_call = call;
  if (call.answeredBy != proto::kNoPlayer)
    m_call->answeredBy = call.answeredBy;
}

void CallArbiter::Forget(proto::PlayerId player, proto::PlayerId host) {
  if (m_call && m_call->answeredBy == player)
    m_call->answeredBy = host;
}

bool CallArbiter::TryAnswer(proto::PlayerId player, std::uint8_t action, std::uint64_t contact) {
  if (!m_call || m_call->phase != 1 || m_call->contact != contact ||
      m_call->answeredBy != proto::kNoPlayer || player == proto::kNoPlayer)
    return false;
  if (action != proto::kPhoneAnswer && action != proto::kPhoneReject)
    return false;
  m_call->answeredBy = player;
  if (action == proto::kPhoneReject)
    m_call->flags |= proto::kCallRejected;
  return true;
}

bool IsSceneActor(const SceneActor &npc) {
  return npc.cast || ((npc.quest || npc.kept) && npc.inScene);
}

Backstop::Verdict Backstop::Judge(bool moment, const SceneActor &npc, GuestAct act,
                                  std::uint64_t nowUs) {
  if (!moment || !IsSceneActor(npc))
    return {};
  const auto i = Index(act);
  ++m_refused[i];
  auto &logged = m_loggedUs[i];
  const bool log = !logged || nowUs - *logged >= kBackstopLogGapUs;
  if (log)
    logged = nowUs;
  return {.refuse = true, .log = log};
}
bool Every(float now, float last, float every) { return now - last >= every; }

bool PrivateDue(float now, float last, std::int32_t tier, std::int32_t lookedTier, float tierAt,
                bool known) {
  if (tier != lookedTier)
    return true;
  if (tier >= 2 && !known && now - tierAt < kClassWait)
    return true;
  return Every(now, last, kPrivateEvery);
}

bool AutosaveDue(float now, float last) { return now - last > kAutosaveDropEvery; }

bool Playing(bool playing, float now, float attachedAt) {
  return playing || now - attachedAt > kPlayAfter;
}

bool Solo(std::uint32_t you, bool playing) { return you == 0 && playing; }

bool Live(std::uint32_t you, bool playing) { return you != 0 && playing; }

bool HoldsEarly(std::uint32_t you, std::int32_t role, bool arriving) {
  return you == 0 && role == 2 && arriving;
}

bool JoinGoesOn(std::int32_t role, std::int32_t state) {
  return role == 2 && state >= 1 && state <= 4;
}

bool OpeningHolds(std::int32_t tier, bool player, bool seated, bool mounted, bool covered) {
  return tier >= 3 || !player || seated || mounted || covered;
}

std::int32_t OpeningStep(OpeningWatch &watch, bool held, float now, float since) {
  if (held) {
    watch.held = true;
    watch.freeSince = 0.0f;
  } else if (watch.freeSince <= 0.0f) {
    watch.freeSince = std::max(now, 0.001f);
  }
  const bool free = !held && now - watch.freeSince >= kOpeningFreeFor;
  const auto seconds = static_cast<std::int32_t>(std::round(now - since));
  if (free && (watch.held || seconds >= kOpeningUnseen))
    return watch.held ? kOpeningLetGo : kOpeningNoSign;
  if (held && !watch.longPast && seconds >= kOpeningLong) {
    watch.longPast = true;
    return kOpeningGoesLong;
  }
  return kOpeningGoesOn;
}

std::int32_t GuestTier(std::int32_t hostFlags, std::int32_t hostTier, bool hostAway, bool ourAway) {
  if ((hostFlags & 8) != 0 || hostAway || ourAway)
    return 1;
  if ((hostFlags & 3) != 0 && hostTier < 4)
    return 4;
  return hostTier;
}

bool NearHost(float distance) { return distance >= 0.0f && distance <= kHoldNear; }

bool HoldsCombat(float distance, std::int32_t tier) { return NearHost(distance) && tier >= 3; }

bool HoldsGod(float distance, std::int32_t tier) { return NearHost(distance) && tier >= 4; }

std::vector<std::int32_t> HoldsFor(float distance, std::int32_t tier, bool watching) {
  std::vector<std::int32_t> holds;
  if (HoldsCombat(distance, tier))
    holds.push_back(0);
  if (HoldsGod(distance, tier))
    holds.push_back(1);
  if (watching) {
    for (const std::int32_t hold : {2, 3, 0, 1}) {
      if (std::find(holds.begin(), holds.end(), hold) == holds.end())
        holds.push_back(hold);
    }
  }
  return holds;
}

std::int32_t JoinOffer(std::int32_t tier, bool watching, float distance) {
  if (tier >= 4 && !watching && (distance < 0.0f || distance > kOfferFar))
    return 1;
  if (tier < 4 || watching)
    return 2;
  return 0;
}

const PostureAnswer &Posture::Update(const PostureInput &in) {
  // Whether we watch first: the moment, the holds and the offers follow it.
  m_moment = in.watch.hostMoment && !in.watch.hostPrivate;
  if (!m_moment)
    m_chosen = false;
  SpectateInput watch = in.watch;
  watch.chosen = m_chosen;
  m_answer.change = m_spectator.Update(watch);
  const bool watching = m_spectator.Watching();
  m_answer.why = m_spectator.Reason();

  // In the moment from our own V: a spectator wears none of the host's set.
  const bool was = m_inMoment;
  MomentInput area{.grouped = in.watch.grouped,
                   .away = in.away,
                   .hostKnown = in.watch.hostKnown,
                   .host = in.watch.host,
                   .guest = in.watch.guest,
                   .tier = in.tier,
                   .restricted = in.restricted,
                   .staged = in.staged,
                   .anchor = in.anchor,
                   .radius = in.radius};
  m_inMoment = story::InMoment(area, was) && !watching;
  area.restricted = true; // a moment or not: the place alone
  const bool near = story::InMoment(area, was || m_answer.beside);
  m_answer.beside = near && !watching;
  m_answer.inMoment = m_inMoment;
  m_answer.inMomentChanged = m_inMoment != was;
  m_answer.stance = watching ? Stance::Watching : m_inMoment ? Stance::InMoment : Stance::Free;
  const float off =
      m_held && in.distance >= 0.f ? std::max(0.f, in.distance - kHoldLeave) : in.distance;
  m_standing = HoldsFor(off, in.guestTier, false);
  m_held = !m_standing.empty();
  m_answer.holds = HoldsFor(off, in.guestTier, watching);
  // (A cutscene, a dive, a camera beside us: no shot in it, looked at or not.)
  if (watching && near && m_moment && m_standing.empty())
    m_standing = {0};

  // The join: once a scene, never across a gate; closed with the cinematic.
  m_answer.joinGated = false;
  m_answer.joinLapsed = false;
  bool joinWanted = false;
  switch (JoinOffer(in.guestTier, watching, in.distance)) {
  case 1:
    if (!m_joinShown && in.gate) {
      m_joinShown = true;
      m_answer.joinGated = true;
    }
    joinWanted = !m_joinShown;
    break;
  case 2:
    m_joinOpen = false;
    m_joinShown = false;
    break;
  default:
    // Within reach of the cinematic (JoinOffer 0): an offer up is spent
    // (pressed beside the host, it took our V there by a loading screen),
    // not offered again this scene.
    m_joinOpen = false;
    break;
  }
  // A place to watch a staged scene from: once a play.
  if (!in.sceneOn || in.scenePlay != m_scenePlay) {
    m_placeShown = false;
    m_placeOpen = false;
  }
  m_scenePlay = in.scenePlay;
  // Not to a V in a vehicle (its own car, the host's ride): the place is a
  // teleport, which a seat holds against (read offline 2026-12-15).
  bool place = in.sceneOn && in.sceneTier >= 3 && in.staged && !watching && !in.watch.inVehicle;
  if (place) {
    const float dx = in.watch.guest.x - in.anchor.x, dy = in.watch.guest.y - in.anchor.y;
    const float distance = std::sqrt(dx * dx + dy * dy);
    place = distance > in.radius + kPlaceBeyond && distance < kPlaceWithin;
  }
  if (!place)
    m_placeOpen = false;
  // The host's eyes, in a conversation we share.
  const bool eyes = m_moment && !watching && !in.finishing && !m_chosen && m_spectator.Shared() &&
                    in.watch.on && in.watch.hostTier >= 2 && in.watch.hostTier <= 4;

  // One offer on the key: the first that holds. One that waits is not
  // counted as shown.
  Offer offer = Offer::None;
  if (watching) {
    offer = Offer::StopWatching;
  } else if (in.sceneCamera) {
    offer = Offer::LeaveCamera;
    // A place shown already is spent: once a play, not again (with its
    // notice) when the camera ends.
    m_placeOpen = false;
  } else {
    if (joinWanted) {
      m_joinShown = m_joinOpen = true;
      m_joinSinceUs = in.nowUs;
    }
    // Let pass: spent for this scene, what waits behind it comes up.
    if (m_joinOpen && in.nowUs >= m_joinSinceUs + kJoinOfferForUs) {
      m_joinOpen = false;
      m_answer.joinLapsed = true;
    }
    if (!m_joinOpen && place && !m_placeShown)
      m_placeShown = m_placeOpen = true;
    offer = m_joinOpen    ? Offer::Join
            : m_placeOpen ? Offer::Place
            : eyes        ? Offer::Eyes
                          : Offer::None;
  }
  m_answer.offer = offer;
  return m_answer;
}

std::vector<std::int32_t> Posture::Holds(bool asked) const {
  return asked ? m_standing : m_answer.holds;
}

void Posture::Taken(Offer offer) {
  if (offer == Offer::None || offer != m_answer.offer)
    return;
  if (offer == Offer::Join)
    m_joinOpen = false;
  else if (offer == Offer::Place)
    m_placeOpen = false;
  else if (offer == Offer::Eyes && m_moment)
    m_chosen = true;
  else
    return;
  m_answer.offer = Offer::None;
}

Spectator::Change Posture::Leave() {
  const auto change = m_spectator.Leave();
  if (change == Spectator::Change::Stop) {
    m_chosen = false; // its own choice undone: offered again
    m_answer.stance = m_inMoment ? Stance::InMoment : Stance::Free;
    m_answer.why = Spectator::Why::None;
    m_answer.offer = Offer::None;
  }
  return change;
}

Spectator::Change Posture::Lift() {
  const auto change = m_spectator.Lift();
  m_chosen = false;
  m_moment = false;
  m_joinShown = m_joinOpen = m_placeShown = m_placeOpen = false;
  m_answer.stance = m_inMoment ? Stance::InMoment : Stance::Free;
  m_answer.why = Spectator::Why::None;
  m_answer.offer = Offer::None;
  m_answer.joinGated = false;
  m_answer.joinLapsed = false;
  return change;
}

void Posture::Reload() {
  m_spectator.Reload();
  m_chosen = false;
  m_inMoment = false;
  m_held = false;
  m_standing.clear();
  m_answer.inMoment = false;
  m_answer.beside = false;
  m_answer.stance = Stance::Free;
  m_answer.change = Spectator::Change::None;
  m_answer.why = Spectator::Why::None;
  m_answer.holds.clear();
}

void Posture::LeaveMoment() {
  m_inMoment = false;
  m_held = false;
  m_standing.clear();
  m_answer.inMoment = false;
  m_answer.beside = false;
  if (m_answer.stance == Stance::InMoment)
    m_answer.stance = Stance::Free;
}

bool TakesPart(float distance) { return distance >= 0.0f && distance <= kNearMetres; }

std::int32_t OurFlags(bool braindance, bool johnny, bool inPrivate, bool host, bool moment,
                      bool watch, bool watching, bool travelLocked) {
  std::int32_t flags = 0;
  if (braindance)
    flags += 1;
  if (johnny)
    flags += 2;
  if (inPrivate)
    flags += 8;
  if (host && moment) {
    flags += 16;
    if (watch)
      flags += 64;
  }
  if (!host && watching)
    flags += 32;
  if (host && travelLocked)
    flags += 128;
  return flags;
}

std::vector<std::int32_t> HostFlagNews(std::int32_t before, std::int32_t flags) {
  const auto on = [&](std::int32_t bit) { return (flags & bit) != 0 && (before & bit) == 0; };
  const auto off = [&](std::int32_t bit) { return (flags & bit) == 0 && (before & bit) != 0; };
  std::vector<std::int32_t> news;
  if (on(2))
    news.push_back(0);
  else if (off(2))
    news.push_back(1);
  if (on(1))
    news.push_back(2);
  if (on(128))
    news.push_back(3);
  else if (off(128))
    news.push_back(4);
  return news;
}

bool PrivateScene(bool forced, std::int32_t tier, std::int32_t kind, bool inPrivate) {
  return forced || (tier >= 2 && (kind >= 3 || (inPrivate && kind == 0)));
}

bool PrivateUndressed(bool undressed, std::int32_t tier) { return undressed && tier >= 2; }

bool CreditsEndSession(bool credits, bool inSession) { return credits && inSession; }

ArrivalAnswer Arrival(const proto::Vec3 &host, float hostYaw, std::uint8_t hostTier,
                      bool hostMoment, bool hostWatch, bool spectate,
                      const proto::SceneState &scene) {
  ArrivalAnswer out;
  out.spot = {host.x + std::sin(hostYaw) * kArriveBehindMetres,
              host.y - std::cos(hostYaw) * kArriveBehindMetres, host.z};
  out.yaw = hostYaw;
  if (!hostMoment)
    return out;
  out.watch = spectate && (hostWatch || hostTier >= 5);
  if (hostTier < 2)
    return out;
  const auto edge = scene::WatchSpot(scene, {}, host, out.spot);
  if (!edge.found ||
      std::hypot(edge.position.x - host.x, edge.position.y - host.y) > kArriveEdgeMetres)
    return out;
  out.spot = edge.position;
  out.yaw = edge.yaw;
  out.edge = true;
  return out;
}

std::uint64_t TimedStart(float seconds, float progress, std::uint64_t nowUs) {
  if (!(seconds > 0.f))
    return 0;
  const double run = static_cast<double>(std::clamp(progress, 0.f, 1.f)) * seconds * 1e6;
  const auto runUs = static_cast<std::uint64_t>(run);
  return nowUs > runUs ? nowUs - runUs : 1;
}

float TimedProgress(float seconds, std::uint64_t startUs, std::uint64_t nowUs) {
  if (!(seconds > 0.f) || startUs == 0 || nowUs <= startUs)
    return 0.f;
  const double share = static_cast<double>(nowUs - startUs) / (static_cast<double>(seconds) * 1e6);
  return static_cast<float>(std::min(share, 1.0));
}

bool ChoiceDrawFailed(std::int32_t why, float waited) {
  const bool ours = why == -1 || why == 1 || why == 2;
  return ours && waited >= kChoiceDrawGrace;
}

bool ObjectivesNews(const proto::QuestObjectives &sent, const proto::QuestObjectives &now) {
  if (sent.counters != now.counters || sent.pins.size() != now.pins.size())
    return true;
  for (std::size_t i = 0; i < now.pins.size(); ++i) {
    const auto &a = sent.pins[i];
    const auto &b = now.pins[i];
    if (a.objective != b.objective || a.phase != b.phase || a.npc != b.npc ||
        a.variant != b.variant)
      return true;
    const float dx = a.position.x - b.position.x, dy = a.position.y - b.position.y,
                dz = a.position.z - b.position.z;
    const float limit = b.npc != 0 ? kPinNpcMoveMetres : kPinMoveMetres;
    if (dx * dx + dy * dy + dz * dz >= limit * limit)
      return true;
  }
  return false;
}

std::int32_t PinFor(bool proxyHere, float ownDistance) {
  if (ownDistance >= 0.f && ownDistance <= kPinSameMetres)
    return kPinOwn;
  return proxyHere ? kPinOnProxy : kPinAtPlace;
}

bool PinLost(bool found, float since, std::int32_t again) {
  return !found && again >= 0 && again < kPinAgain &&
         since > kPinLostSeconds * static_cast<float>(1 << again);
}

std::uint8_t TellNoReturn(bool checkpoint, bool prompted, bool host, bool inSession) {
  if (!host || !inSession)
    return 0;
  if (checkpoint)
    return proto::kNoReturnCheckpoint;
  if (prompted)
    return proto::kNoReturnPrompt;
  return 0;
}

bool JoinHeldBy(std::string_view reason, bool storyFrozen) {
  if (reason.empty() || reason == "None")
    return false;
  const bool moment = reason == "InCombat" || reason == "InVehicle" ||
                      reason == "PreventionSystem" || reason == "PhoneCall_Restriction";
  return moment || !storyFrozen;
}

std::int32_t MoveOverScreen(bool menu, bool stopLeft, bool urgent, float closing) {
  if (!menu)
    return stopLeft ? kMoveClear : kMoveGo;
  if (!urgent)
    return kMoveWait;
  if (closing < 0.f)
    return kMoveClose;
  return closing < kScreenCloseSeconds ? kMoveWait : kMoveForce;
}

FreezePhase OwnerBelow(std::int32_t world, std::int32_t activity, std::int32_t gig,
                       std::int32_t characters, std::int32_t quest) {
  if (world >= 0 && world > quest)
    return FreezePhase::World;
  if (activity >= 0 && activity > quest)
    return FreezePhase::Activity;
  if (gig >= 0 && gig > quest)
    return FreezePhase::Gig;
  return characters >= 0 && characters > quest ? FreezePhase::Characters : FreezePhase::Story;
}

bool RunsFrozen(FreezePhase phase, FrozenNode node, bool grouped, bool activitiesGrouped) {
  switch (phase) {
  case FreezePhase::World:
    return true;
  case FreezePhase::Gig:
    return !grouped;
  case FreezePhase::Activity:
    return !activitiesGrouped;
  case FreezePhase::Characters:
    return node == FrozenNode::Plain || (node == FrozenNode::OwnConversation && !activitiesGrouped);
  case FreezePhase::Story:
    break;
  }
  return false;
}

FrozenNode CharacterJournal(std::string_view journalPath) {
  return journalPath.starts_with("points_of_interest/service_points/") ? FrozenNode::Plain
                                                                       : FrozenNode::WritesStory;
}

bool HeldFrozen(FreezePhase phase, FrozenNode node) {
  return !(phase == FreezePhase::Characters &&
           (node == FrozenNode::Conversation || node == FrozenNode::OwnConversation));
}

bool GiveBackStill(std::uint64_t heldOn, std::uint64_t now, bool finish) {
  if (finish && now == 0)
    return false;
  return heldOn == now;
}

FreezePhase StartedPhase(FreezePhase own, FreezePhase started) {
  return own == FreezePhase::Story ? started : own;
}

bool Router(std::span<const GraphNode> nodes, bool inlinePhase) {
  if (nodes.empty())
    return false;
  bool opens = inlinePhase;
  for (const auto &node : nodes) {
    if (!node.gating)
      return false;
    opens = opens || (node.startsResource && node.started != FreezePhase::Story);
  }
  return opens;
}

FreezePhase RouterNode(bool gating, bool startsResource, FreezePhase started) {
  if (!gating)
    return FreezePhase::Story;
  return startsResource ? started : FreezePhase::World;
}

bool StoryScene(std::int8_t category) {
  return (category >= kMainQuestScene && category <= kOtherQuestScene) ||
         category == kHolocallScene;
}

bool SameState(std::int32_t now, std::int32_t before) {
  return now <= 1 ? before <= 1 : now == before;
}

bool AnotherPass(std::int32_t changed, std::int32_t passes) {
  return changed > 0 && passes < kPasses;
}

std::int32_t PutBackStep(std::int32_t phase, std::int32_t now, std::int32_t before) {
  if (now < 0)
    return -1;
  switch (phase) {
  case 1:
    return (before == 2 && now != 2) || (before == 4 && now <= 1) ? 2 : -1;
  case 2:
    return before <= 1 && now > 1 ? 1 : -1;
  case 3:
    return before >= 3 && now != before ? before : -1;
  default:
    return -1;
  }
}

std::int32_t MovesOnSet(std::int32_t want, std::int32_t now, std::int32_t choice) {
  if (want == now)
    return 0;
  std::int32_t moves = 0;
  if (want == 2) {
    moves |= kMovesAncestors;
    if (choice == kChoiceGroup)
      moves |= kMovesChoices;
  }
  if (want >= 3)
    moves |= kMovesActiveBelow;
  if (want == 3 && choice == kChoiceEntry)
    moves |= kMovesSiblings;
  return moves;
}

std::int32_t LeftOver(bool saveLocked, bool frozen, std::int32_t touched, bool ownTracked,
                      std::int32_t items, bool holdCombat, bool holdGod, std::int32_t effects) {
  std::int32_t left = 0;
  if (saveLocked || frozen || touched > 0 || ownTracked || items > 0)
    left += 1;
  if (holdCombat || holdGod || effects > 0)
    left += 16;
  return left;
}

Carry CarryWay(bool trunkSlot, bool trunkTaken, bool mountFailed, int placeSlot) {
  if (trunkSlot && !trunkTaken && !mountFailed)
    return Carry::Trunk;
  return placeSlot >= 0 ? Carry::PlaceAtSlot : Carry::PlaceInCabin;
}

std::string_view CarryPlaceSlot(int index) {
  static constexpr std::array<std::string_view, 5> kSlots = {"seat_back_left", "seat_back_right",
                                                             "gunner_back_left", "seat_front_right",
                                                             "seat_front_left"};
  if (index < 0 || index >= static_cast<int>(kSlots.size()))
    return {};
  return kSlots[static_cast<std::size_t>(index)];
}

bool Recent(float now, float at) { return now - at <= kRewardWindow && now >= at; }

bool OwnRewardKnown(bool storyOn, bool inSession, std::uint32_t lastQuest, float now, float at) {
  return storyOn && !inSession && lastQuest != 0 && now - at <= kRewardWindow;
}
} // namespace tandem::story
