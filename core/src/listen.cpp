#include "tandem/listen.hpp"

#include <algorithm>
#include <cmath>
#include <cstddef>

namespace tandem::listen {
bool NamesActor(std::string_view actor, std::string_view wanted) {
  const auto alnum = [](char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
  };
  const auto lower = [](char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c + 32) : c; };
  if (wanted.empty())
    return false;
  for (std::size_t at = 0; at < actor.size();) {
    while (at < actor.size() && !alnum(actor[at]))
      ++at;
    std::size_t end = at;
    while (end < actor.size() && alnum(actor[end]))
      ++end;
    if (end - at == wanted.size() &&
        std::equal(actor.begin() + static_cast<std::ptrdiff_t>(at),
                   actor.begin() + static_cast<std::ptrdiff_t>(end), wanted.begin(),
                   [&](char a, char b) { return lower(a) == lower(b); }))
      return true;
    at = end;
  }
  return false;
}

namespace {
float Distance(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

std::uint64_t Micros(float seconds) {
  return seconds <= 0.f ? 0 : static_cast<std::uint64_t>(static_cast<double>(seconds) * 1e6);
}

std::uint64_t EndOf(const proto::ListenLine &line) {
  return line.startUs + Micros(line.duration > 0.f ? line.duration : scene::kUnknownLineSeconds);
}

// At most `bytes` of `text`, never cut inside a UTF-8 character.
std::string Cut(std::string text, std::size_t bytes) {
  if (text.size() <= bytes)
    return text;
  std::size_t end = bytes;
  while (end > 0 && (static_cast<unsigned char>(text[end]) & 0xC0) == 0x80)
    --end;
  text.resize(end);
  return text;
}

// The same scene said again, but for a staging that moved less than the
// stage's own threshold.
bool Same(const proto::ListenScene &a, const proto::ListenScene &b) {
  return a.play == b.play && a.scene == b.scene && a.flags == b.flags && a.actors == b.actors &&
         Distance(a.anchor, b.anchor) < scene::kStageMoveMetres &&
         std::abs(a.radius - b.radius) < scene::kStageMoveMetres;
}
} // namespace

Share ShareOf(bool forced, std::int32_t tier, std::int32_t kind, Share before) {
  if (forced)
    return Share::Private;
  if (tier < 2)
    return Share::Open;
  switch (kind) {
  case kClassRomance:
  case kClassMarked:
    return Share::Private;
  case kClassMinor:
    return Share::Listen;
  case kClassNone:
    return before; // not known yet: what it was while the scene holds our V
  default:
    return Share::Open;
  }
}

Heard Hears(float metres) {
  if (metres < 0.f || !std::isfinite(metres))
    return {};
  return {.voice = metres <= kVoiceMetres, .subtitle = metres <= kSubtitleMetres};
}

// ---- the owner ----

bool SampleDue(float now, float last, bool on, bool wasOn) {
  return on != wasOn || now - last >= kSampleEvery;
}

proto::ListenScene Stage::Staged(const Sample &sample, std::uint32_t play,
                                 proto::NpcId speaking) const {
  proto::ListenScene next{.play = play,
                          .scene = sample.scene,
                          .flags = sample.held ? proto::kListenHeld : std::uint8_t{0}};
  const auto of = [&](const scene::ActorSample &actor) {
    const float metres = Distance(actor.position, sample.own);
    const bool spoke = m_speakers.contains(actor.npc) || (speaking != 0 && actor.npc == speaking);
    return metres <= kActorMetres || (spoke && metres <= kSpeakerMetres);
  };
  proto::Vec3 sum = sample.own;
  float count = 1.f;
  for (const auto &actor : sample.actors) {
    if (actor.npc == 0 || next.actors.size() >= proto::kMaxListenActors || !of(actor) ||
        std::ranges::any_of(next.actors, [&](const auto &a) { return a.npc == actor.npc; }))
      continue;
    next.actors.push_back({.npc = actor.npc, .flags = actor.flags});
    sum.x += actor.position.x;
    sum.y += actor.position.y;
    sum.z += actor.position.z;
    count += 1.f;
  }
  next.anchor = {sum.x / count, sum.y / count, sum.z / count};
  float radius = Distance(sample.own, next.anchor);
  for (const auto &actor : sample.actors)
    if (std::ranges::any_of(next.actors, [&](const auto &a) { return a.npc == actor.npc; }))
      radius = std::max(radius, Distance(actor.position, next.anchor));
  next.radius = std::min(radius, proto::kMaxListenRadius);
  next.flags |= proto::kListenStaged;
  return next;
}

std::vector<proto::ListenScene> Stage::Update(const Sample &given, std::uint64_t hostNowUs) {
  std::vector<proto::ListenScene> out;
  // The name is the scene whose node ran last, for a few seconds only: a
  // conversation waiting on its hub runs none, and its play went on as
  // another, unnamed, then again as itself when the hub came up
  // (pair-listen-host, 2026-12-22). A sample with none goes on with the
  // play's, a play with none takes the first one seen; only another name is
  // another conversation (scene::Stage's rule).
  Sample sample = given;
  if (On() && sample.scene == scene::kUnnamedScene)
    sample.scene = m_state.scene;
  const bool named = On() && m_state.scene == scene::kUnnamedScene && sample.scene != 0;
  if (On() && sample.scene != m_state.scene && !named) {
    out.push_back({.play = m_play});
    m_state = {};
    m_lines.clear();
    m_speakers.clear();
    m_recast.reset();
  }
  m_sample = sample;
  if (sample.scene == 0)
    return out;

  auto next = Staged(sample, On() ? m_play : m_play + 1);
  if (!On()) {
    m_play = next.play;
    m_state = next;
    m_saidUs = hostNowUs;
    out.push_back(next);
    return out;
  }
  const bool changed = !Same(next, m_state);
  if (changed || hostNowUs - m_saidUs >= kResayUs || hostNowUs < m_saidUs) {
    // A small move of the staging is not news; it goes with the next word.
    if (!changed && Distance(next.anchor, m_state.anchor) < scene::kStageMoveMetres)
      next.anchor = m_state.anchor;
    m_state = next;
    m_saidUs = hostNowUs;
    out.push_back(next);
  }
  return out;
}

bool Stage::Casts(proto::NpcId npc) const {
  return On() &&
         std::ranges::any_of(m_state.actors, [&](const auto &actor) { return actor.npc == npc; });
}

bool Stage::Takes(proto::NpcId speaker, proto::PlayerId speakerPlayer, bool inScene,
                  float metres) const {
  if (!On())
    return false;
  if (speaker == 0)
    return speakerPlayer != proto::kNoPlayer ||
           (inScene && metres >= 0.f && metres <= kSpeakerMetres);
  if (Casts(speaker))
    return true;
  // As Line would cast it.
  const auto sampled = std::ranges::find_if(
      m_sample.actors, [&](const scene::ActorSample &actor) { return actor.npc == speaker; });
  if (sampled == m_sample.actors.end() ||
      Distance(sampled->position, m_sample.own) > kSpeakerMetres)
    return false;
  const auto next = Staged(m_sample, m_play, speaker);
  return std::ranges::any_of(next.actors, [&](const auto &a) { return a.npc == speaker; });
}

std::optional<proto::ListenLine> Stage::Line(std::uint64_t line, proto::NpcId speaker,
                                             proto::PlayerId speakerPlayer, float duration,
                                             std::uint8_t type, std::string speakerName,
                                             std::string text, std::uint64_t hostNowUs) {
  // A conversation's lines are its speakers': an actor of it, or our V.
  if (!On() || line == 0 || type > 12 || !std::isfinite(duration))
    return std::nullopt;
  if (speaker == 0 && speakerPlayer == proto::kNoPlayer)
    return std::nullopt;
  if (speaker != 0 && !Casts(speaker)) {
    // An NPC in a scene near our V speaks: it is of the conversation, though
    // further than kActorMetres (a shopkeeper at her door). It joins the
    // cast, said again before its line.
    const auto sampled = std::ranges::find_if(
        m_sample.actors, [&](const scene::ActorSample &actor) { return actor.npc == speaker; });
    if (sampled == m_sample.actors.end() ||
        Distance(sampled->position, m_sample.own) > kSpeakerMetres)
      return std::nullopt;
    m_speakers.insert(speaker);
    auto next = Staged(m_sample, m_play);
    if (!std::ranges::any_of(next.actors, [&](const auto &a) { return a.npc == speaker; }))
      return std::nullopt; // no room in the cast
    m_state = next;
    m_saidUs = hostNowUs;
    m_recast = next;
  }
  // Our V speaks: the pick waiting for its line was a spoken one.
  if (speaker == 0 && m_pick && hostNowUs >= m_pick->startUs &&
      hostNowUs - m_pick->startUs < kPickWaitUs) {
    m_pick.reset();
    m_pickSpoken = true;
  }
  proto::ListenLine spoken{.play = m_play,
                           .line = line,
                           .speaker = speaker,
                           .speakerPlayer = speaker != 0 ? proto::kNoPlayer : speakerPlayer,
                           .startUs = hostNowUs,
                           .duration = std::clamp(duration, 0.f, 600.f),
                           .type = type,
                           .speakerName = Cut(std::move(speakerName), proto::kMaxListenName),
                           .text = Cut(std::move(text), proto::kMaxListenText)};
  std::erase_if(m_lines, [&](const auto &entry) { return EndOf(entry.second) <= hostNowUs; });
  m_lines[line] = spoken;
  return spoken;
}

std::optional<proto::ListenLine> Stage::Hide(std::uint64_t line, std::uint64_t hostNowUs) {
  const auto it = m_lines.find(line);
  if (it == m_lines.end())
    return std::nullopt;
  auto spoken = it->second;
  m_lines.erase(it);
  if (!On() || spoken.play != m_play ||
      (spoken.duration > 0.f && hostNowUs + Micros(scene::kCutSeconds) >= EndOf(spoken)))
    return std::nullopt; // it ended, or its scene did
  spoken.flags = proto::kVoiceStop;
  spoken.speakerName.clear();
  spoken.text.clear();
  return spoken;
}

bool Stage::Pick(std::int32_t hub, std::int32_t index, std::string text, std::string speakerName,
                 proto::PlayerId speakerPlayer, std::uint64_t hostNowUs) {
  if (!On() || index < 0 || speakerPlayer == proto::kNoPlayer)
    return false;
  // One pick at a time: an earlier one still waiting was silent.
  m_pick = proto::ListenLine{.play = m_play,
                             .line = PickLine(m_play, hub, index),
                             .speakerPlayer = speakerPlayer,
                             .startUs = hostNowUs,
                             .duration =
                                 std::clamp(2.f + static_cast<float>(text.size()) / 15.f, 2.f, 8.f),
                             .type = 1,
                             .flags = proto::kListenPicked,
                             .speakerName = Cut(std::move(speakerName), proto::kMaxListenName),
                             .text = Cut(std::move(text), proto::kMaxListenText)};
  return true;
}

std::optional<proto::ListenLine> Stage::Due(std::uint64_t hostNowUs) {
  if (!m_pick)
    return std::nullopt;
  if (!On() || m_pick->play != m_play) {
    m_pick.reset(); // its scene is over: nobody to tell
    return std::nullopt;
  }
  if (hostNowUs < m_pick->startUs || hostNowUs - m_pick->startUs < kPickWaitUs)
    return std::nullopt;
  auto said = *m_pick;
  m_pick.reset();
  said.startUs = hostNowUs;
  if (said.text.empty())
    return std::nullopt; // nothing to read
  return said;
}

// ---- the host ----

bool Audience::Reaches(const proto::ListenScene &scene, proto::PlayerId viewer, bool already,
                       const Where &where) const {
  if (viewer == scene.player || !where.linked || !where.position ||
      !where.linked(viewer, scene.player))
    return false;
  const auto at = where.position(viewer);
  std::optional<proto::Vec3> middle;
  if (scene.flags & proto::kListenStaged)
    middle = scene.anchor;
  else
    middle = where.position(scene.player);
  if (!at || !middle)
    return false;
  return Distance(*at, *middle) <= (already ? kLeaveMetres : kReachMetres) + scene.radius;
}

void Audience::Update(proto::PlayerId owner, const Where &where, std::vector<Delivery> &out) {
  auto &heard = m_scenes[owner];
  std::set<proto::PlayerId> now;
  for (const auto player : where.players)
    if (Reaches(heard.scene, player, heard.listeners.contains(player), where))
      now.insert(player);
  for (const auto old : heard.listeners)
    if (!now.contains(old))
      out.push_back({.to = old, .scene = {.player = owner, .play = heard.scene.play}});
  heard.listeners = std::move(now);
}

std::vector<Delivery> Audience::Said(const proto::ListenScene &scene, const Where &where) {
  std::vector<Delivery> out;
  if (scene.scene == 0) {
    if (const auto it = m_scenes.find(scene.player); it != m_scenes.end()) {
      for (const auto listener : it->second.listeners)
        out.push_back({.to = listener, .scene = scene});
      m_scenes.erase(it);
    }
    return out;
  }
  auto &heard = m_scenes[scene.player];
  if (heard.scene.play != 0 && heard.scene.play != scene.play) {
    // Another play: the old one ends for everyone who heard it.
    for (const auto listener : heard.listeners)
      out.push_back({.to = listener, .scene = {.player = scene.player, .play = heard.scene.play}});
    heard.listeners.clear();
  }
  heard.scene = scene;
  Update(scene.player, where, out);
  for (const auto listener : heard.listeners)
    out.push_back({.to = listener, .scene = scene});
  return out;
}

std::vector<Delivery> Audience::Moved(const Where &where) {
  std::vector<Delivery> out;
  for (auto &[owner, heard] : m_scenes) {
    const auto before = heard.listeners;
    Update(owner, where, out);
    for (const auto listener : heard.listeners)
      if (!before.contains(listener))
        out.push_back({.to = listener, .scene = heard.scene});
  }
  return out;
}

std::vector<Delivery> Audience::Forget(proto::PlayerId player) {
  std::vector<Delivery> out;
  if (const auto it = m_scenes.find(player); it != m_scenes.end()) {
    for (const auto listener : it->second.listeners)
      if (listener != player)
        out.push_back({.to = listener, .scene = {.player = player, .play = it->second.scene.play}});
    m_scenes.erase(it);
  }
  for (auto &[owner, heard] : m_scenes)
    heard.listeners.erase(player);
  return out;
}

std::set<proto::PlayerId> Audience::Of(proto::PlayerId owner) const {
  const auto it = m_scenes.find(owner);
  return it == m_scenes.end() ? std::set<proto::PlayerId>{} : it->second.listeners;
}

bool Audience::Casts(proto::PlayerId owner, proto::NpcId npc) const {
  const auto it = m_scenes.find(owner);
  return it != m_scenes.end() &&
         std::ranges::any_of(it->second.scene.actors, [&](const auto &a) { return a.npc == npc; });
}

const proto::ListenScene *Audience::SceneOf(proto::PlayerId owner) const {
  const auto it = m_scenes.find(owner);
  return it == m_scenes.end() ? nullptr : &it->second.scene;
}

// ---- a listener ----

void Board::Wrap(proto::PlayerId owner, std::vector<scene::Cue> cues, std::vector<Cue> &out) {
  for (auto &cue : cues)
    out.push_back({.owner = owner, .cue = std::move(cue)});
}

std::vector<Cue> Board::Note(const proto::ListenScene &said, std::uint64_t hostNowUs) {
  std::vector<Cue> out;
  if (said.player == proto::kNoPlayer || said.play == 0)
    return out;
  if (said.scene == 0) {
    const auto it = m_owners.find(said.player);
    if (it == m_owners.end())
      return out;
    Wrap(said.player, it->second.replay.Note(proto::SceneState{.play = said.play}, hostNowUs), out);
    if (!it->second.replay.On())
      m_owners.erase(it);
    return out;
  }
  auto &owned = m_owners[said.player];
  if (owned.play != said.play) {
    owned.play = said.play;
    owned.startUs = hostNowUs;
    owned.picks.clear();
  }
  const proto::SceneState state{
      .scene = said.scene,
      .play = said.play,
      .startUs = owned.startUs,
      .rate = (said.flags & proto::kListenHeld) ? 0.f : 1.f,
      .tier = 2,
      .flags = static_cast<std::uint8_t>(
          ((said.flags & proto::kListenHeld) ? proto::kSceneHeld : 0) |
          ((said.flags & proto::kListenStaged) ? proto::kSceneStaged : 0)),
      .anchor = said.anchor,
      .radius = said.radius};
  Wrap(said.player, owned.replay.Note(state, hostNowUs), out);
  Wrap(said.player,
       owned.replay.Note(proto::SceneCast{.play = said.play, .actors = said.actors}, hostNowUs),
       out);
  return out;
}

std::vector<Cue> Board::Note(const proto::ListenLine &line, std::uint64_t hostNowUs) {
  std::vector<Cue> out;
  const auto it = m_owners.find(line.player);
  if (it == m_owners.end())
    return out; // a line of a scene we do not hear
  if (line.flags & proto::kListenPicked) {
    // The owner's silent pick: read as its V's line, once; no voice.
    auto &owned = it->second;
    if (!owned.replay.On() || line.play != owned.play ||
        std::ranges::find(owned.picks, line.line) != owned.picks.end())
      return out;
    owned.picks.push_back(line.line);
    out.push_back({.owner = line.player,
                   .cue = {.kind = scene::Cue::Kind::Voice,
                           .line = {.play = line.play,
                                    .line = line.line,
                                    .speakerPlayer = line.speakerPlayer,
                                    .startUs = line.startUs,
                                    .duration = line.duration}},
                   .picked = true,
                   .type = line.type,
                   .speakerName = line.speakerName,
                   .text = line.text});
    return out;
  }
  const proto::SceneLine spoken{.play = line.play,
                                .line = line.line,
                                .speaker = line.speaker,
                                .speakerPlayer = line.speakerPlayer,
                                .startUs = line.startUs,
                                .duration = line.duration,
                                .flags = static_cast<std::uint8_t>(line.flags & proto::kVoiceStop)};
  for (auto &cue : it->second.replay.Note(spoken, hostNowUs)) {
    Cue wrapped{.owner = line.player, .cue = std::move(cue)};
    if (wrapped.cue.kind == scene::Cue::Kind::Voice && wrapped.cue.line.line == line.line) {
      wrapped.type = line.type;
      wrapped.speakerName = line.speakerName;
      wrapped.text = line.text;
    }
    out.push_back(std::move(wrapped));
  }
  return out;
}

std::vector<Cue> Board::Leave(proto::PlayerId owner) {
  std::vector<Cue> out;
  if (const auto it = m_owners.find(owner); it != m_owners.end()) {
    Wrap(owner, it->second.replay.Reset(), out);
    m_owners.erase(it);
  }
  return out;
}

std::vector<Cue> Board::Reset() {
  std::vector<Cue> out;
  for (auto &[owner, owned] : m_owners)
    Wrap(owner, owned.replay.Reset(), out);
  m_owners.clear();
  return out;
}

void Board::Tick(std::uint64_t hostNowUs) {
  for (auto &[owner, owned] : m_owners)
    owned.replay.Tick(hostNowUs);
}

bool Board::Casts(proto::PlayerId owner, proto::NpcId npc) const {
  const auto it = m_owners.find(owner);
  return it != m_owners.end() && it->second.replay.On() && it->second.replay.Acts(npc);
}

std::uint64_t Board::SceneOf(proto::PlayerId owner) const {
  const auto it = m_owners.find(owner);
  return it != m_owners.end() && it->second.replay.On() ? it->second.replay.State().scene : 0;
}

std::size_t Board::Scenes() const {
  return static_cast<std::size_t>(
      std::ranges::count_if(m_owners, [](const auto &entry) { return entry.second.replay.On(); }));
}

std::size_t Board::Speaking() const {
  std::size_t out = 0;
  for (const auto &[owner, owned] : m_owners)
    out += owned.replay.Speaking();
  return out;
}
} // namespace tandem::listen
