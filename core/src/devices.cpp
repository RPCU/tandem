#include "tandem/devices.hpp"

#include "tandem/consistency.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::devices {
std::optional<proto::DeviceState> Ledger::Report(proto::DeviceState state, bool quiet) {
  state.how = quiet ? proto::kDeviceQuiet : proto::kDeviceLive;
  const auto key = KeyOf(state);
  const auto it = m_devices.find(key);
  if (it == m_devices.end()) {
    if (m_devices.size() >= kMaxDevices) {
      ++m_refused;
      return std::nullopt;
    }
    state.revision = 1;
    m_devices.emplace(key, state);
    // The session learns what the device is (someone asked): a record to
    // set. With a player's name on it, that player just made it so.
    if (state.by == proto::kNoPlayer)
      state.how = proto::kDeviceQuiet;
    return state;
  }
  if (WhatOf(it->second) == WhatOf(state))
    return std::nullopt;
  state.revision = it->second.revision + 1;
  it->second = state;
  return state;
}

void Anew::Begin(const Ledger &record, std::uint64_t graceUs, std::uint64_t backstopUs) {
  m_asked.clear();
  m_graceUs = graceUs;
  m_backstopUs = backstopUs;
  m_answered = false;
  for (const auto &[key, state] : record.All())
    m_asked.insert(key);
  m_on = true;
  m_untilUs = 0;
}

bool Anew::Answer(const Key &key, std::uint64_t nowUs) {
  if (!m_on)
    return false;
  if (!m_answered) {
    m_answered = true;
    const auto grace = std::max<std::uint64_t>(nowUs + m_graceUs, 1);
    m_untilUs = m_untilUs == 0 ? grace : std::min(m_untilUs, grace);
  }
  return m_asked.erase(key) > 0;
}

void Anew::Heard(std::uint64_t nowUs) {
  if (m_on && m_untilUs == 0)
    m_untilUs = std::max<std::uint64_t>(nowUs + m_backstopUs, 1);
}

bool Turned(bool controlled, bool attitudeChanged, bool questForced, bool questFriendly) {
  return controlled || (attitudeChanged && (!questForced || questFriendly));
}

bool Queue::Push(proto::Message message, bool pastCap) {
  if (m_items.size() >= m_most && !pastCap) {
    ++m_dropped;
    return false;
  }
  m_items.push_back(std::move(message));
  return true;
}

std::vector<proto::Message> Queue::Take(std::size_t most) {
  std::vector<proto::Message> out;
  const auto n = std::min(most, m_items.size());
  out.reserve(n);
  for (std::size_t i = 0; i < n; ++i) {
    out.push_back(std::move(m_items.front()));
    m_items.pop_front();
  }
  return out;
}

std::optional<std::vector<Key>> Anew::Due(std::uint64_t nowUs) {
  if (!m_on || m_untilUs == 0 || nowUs < m_untilUs)
    return std::nullopt;
  std::vector<Key> unanswered(m_asked.begin(), m_asked.end());
  Clear();
  return unanswered;
}

void Anew::Clear() {
  m_asked.clear();
  m_on = false;
  m_answered = false;
  m_untilUs = 0;
}

Ledger::Verdict Ledger::Judge(const proto::DeviceUse &use) const {
  const auto it = m_devices.find(KeyOf(use));
  if (it == m_devices.end())
    return m_devices.size() >= kMaxDevices ? Verdict::Full : Verdict::Grant;
  const auto &record = it->second;
  if (WhatOf(record) == WhatOf(use))
    return Verdict::Same;
  // The last change was the asker's own: what it has not seen yet is its
  // own doing (two quick actions in a row), not someone else's.
  if (use.seen >= record.revision || (record.by != proto::kNoPlayer && record.by == use.player))
    return Verdict::Grant;
  return Verdict::Stale;
}

bool Ledger::Accept(const proto::DeviceState &state) {
  const auto key = KeyOf(state);
  auto kept = state;
  kept.how = proto::kDeviceLive;
  const auto it = m_devices.find(key);
  if (it == m_devices.end()) {
    if (m_devices.size() >= kMaxDevices)
      return false;
    m_devices.emplace(key, kept);
    return true;
  }
  if (state.revision < it->second.revision || it->second == kept)
    return false;
  it->second = kept;
  return true;
}

const proto::DeviceState *Ledger::Find(const Key &key) const {
  const auto it = m_devices.find(key);
  return it == m_devices.end() ? nullptr : &it->second;
}

std::uint32_t Ledger::Digest() const {
  consistency::Hasher hash;
  for (const auto &[key, state] : m_devices)
    hash.Add(key.entity)
        .Add(key.cls)
        .Add(static_cast<std::uint64_t>(static_cast<std::uint8_t>(state.status)))
        .Add(std::uint64_t{state.flags})
        .Add(static_cast<std::uint64_t>(static_cast<std::uint32_t>(state.value)))
        .Add(std::uint64_t{state.revision});
  return hash.Value();
}

Breaches::Verdict Breaches::Judge(const Key &network, proto::PlayerId player,
                                  const Ledger &record) const {
  if (m_networks.contains(network))
    return Verdict::Breached; // once, whoever asks again (its breacher too)
  // The record has it breached by someone else, or by the host's world:
  // the game would not have let anyone breach it again. The breacher's
  // own copy may have told the host first (its DeviceUse): still its own.
  if (const auto *state = record.Find(network);
      state && (state->flags & proto::kDeviceBreached) && state->by != player)
    return Verdict::Breached;
  if (m_networks.size() >= kMaxDevices)
    return Verdict::Full;
  return Verdict::Granted;
}

Breaches::Verdict Breaches::JudgeNpc(proto::NpcId npc) const {
  if (m_npcs.contains(npc))
    return Verdict::Breached;
  return m_npcs.size() >= kMaxDevices ? Verdict::Full : Verdict::Granted;
}

proto::PlayerId Breaches::By(const Key &network, const Ledger &record) const {
  if (const auto it = m_networks.find(network); it != m_networks.end())
    return it->second;
  if (const auto *state = record.Find(network); state && (state->flags & proto::kDeviceBreached))
    return state->by;
  return proto::kNoPlayer;
}

proto::PlayerId Breaches::ByNpc(proto::NpcId npc) const {
  const auto it = m_npcs.find(npc);
  return it == m_npcs.end() ? proto::kNoPlayer : it->second;
}

proto::DeviceState BreachedState(const Key &network, proto::PlayerId player,
                                 const proto::DeviceState *record) {
  proto::DeviceState state{.entity = network.entity,
                           .cls = network.cls,
                           .status = proto::kDeviceOn,
                           .value = proto::kDeviceNoValue};
  if (record)
    state = *record;
  state.flags |= proto::kDeviceBreached | proto::kDeviceExposed;
  state.by = player;
  state.how = proto::kDeviceLive;
  return state;
}

void BreachHolds::Hold(std::uint32_t hold, Target target, std::uint64_t nowUs) {
  for (auto &held : m_holds)
    if (held.hold == hold) {
      held.waiting.push_back(target);
      return;
    }
  m_holds.push_back({.hold = hold, .waiting = {target}, .sinceUs = nowUs});
}

std::optional<BreachHolds::Decision> BreachHolds::Answer(const proto::BreachResult &result) {
  const Target target{{result.entity, result.cls}, result.npc};
  for (auto held = m_holds.begin(); held != m_holds.end(); ++held) {
    const auto waiting = std::ranges::find(held->waiting, target);
    if (waiting == held->waiting.end())
      continue;
    held->waiting.erase(waiting);
    // Someone was first on one of them: vanilla offers no breach of a
    // device any of whose networks is breached (NetworkBreachedPrereq,
    // ScriptableDeviceComponentPS.IsBreached), so the minigame pays nothing.
    // The first refusal names who.
    if (result.verdict != proto::BreachVerdict::Granted && !held->refused) {
      held->refused = true;
      held->by = result.by;
    }
    // Settled once every network it reached is answered: an answer left
    // waiting would settle a later hold of the same network.
    if (!held->waiting.empty())
      return std::nullopt;
    const Decision decision{.hold = held->hold,
                            .paid = !held->refused,
                            .by = held->refused ? held->by : proto::kNoPlayer,
                            .answered = true};
    m_holds.erase(held);
    return decision;
  }
  return std::nullopt;
}

// A hold settled without every answer: paid as alone, unless a refusal was
// heard already.
static BreachHolds::Decision Unanswered(std::uint32_t hold, bool refused, proto::PlayerId by) {
  return {
      .hold = hold, .paid = !refused, .by = refused ? by : proto::kNoPlayer, .answered = refused};
}

std::vector<BreachHolds::Decision> BreachHolds::Expire(std::uint64_t nowUs) {
  std::vector<Decision> out;
  std::erase_if(m_holds, [&](const Held &held) {
    if (nowUs < held.sinceUs || nowUs - held.sinceUs < kBreachHoldUs)
      return false;
    out.push_back(Unanswered(held.hold, held.refused, held.by));
    return true;
  });
  return out;
}

std::vector<BreachHolds::Decision> BreachHolds::End() {
  std::vector<Decision> out;
  for (const auto &held : m_holds)
    out.push_back(Unanswered(held.hold, held.refused, held.by));
  m_holds.clear();
  return out;
}

std::uint64_t PlaceKey(const proto::Vec3 &place) {
  constexpr std::int64_t kHalf = 1 << 20;
  std::uint64_t key = 1ull << 63;
  int shift = 42;
  for (const float v : {place.x, place.y, place.z}) {
    const auto q =
        std::clamp<std::int64_t>(std::llround(static_cast<double>(v) * 4.0), -kHalf, kHalf - 1);
    key |= static_cast<std::uint64_t>(q + kHalf) << shift;
    shift -= 21;
  }
  return key;
}

proto::Vec3 PlaceOf(std::uint64_t key) {
  constexpr std::int64_t kHalf = 1 << 20;
  const auto at = [&](int shift) {
    const auto q = static_cast<std::int64_t>((key >> shift) & ((1ull << 21) - 1)) - kHalf;
    return static_cast<float>(q) / 4.f;
  };
  return {at(42), at(21), at(0)};
}

proto::PlayerId TurretSpeaker(proto::PlayerId player, proto::PlayerId host, bool linkedWithHost,
                              proto::PlayerId areaOwner) {
  if (player == host || linkedWithHost)
    return host;
  return areaOwner == proto::kNoPlayer ? player : areaOwner;
}

FireRoute RouteFire(proto::DeviceFireKind kind, proto::PlayerId player, proto::PlayerId speaker,
                    proto::PlayerId host) {
  if (player == proto::kNoPlayer || player == host)
    return FireRoute::Drop;
  if (kind <= proto::DeviceFireKind::Shot)
    return speaker == player ? FireRoute::Relay : FireRoute::Drop;
  if (kind > proto::DeviceFireKind::Lost || speaker == player)
    return FireRoute::Drop;
  return speaker == host ? FireRoute::Ours : FireRoute::Speaker;
}

bool HearsFire(proto::DeviceFireKind kind, proto::PlayerId from, proto::PlayerId you,
               proto::PlayerId speaker, proto::PlayerId host) {
  if (you == host)
    return false; // the host hears guests' words from their connections
  if (kind <= proto::DeviceFireKind::Shot)
    return (from == proto::kNoPlayer ? host : from) == speaker && speaker != you;
  return kind <= proto::DeviceFireKind::Lost && speaker == you && from != you &&
         from != proto::kNoPlayer;
}

TurretHolds::Answer TurretHolds::On(proto::PlayerId player, const proto::TurretHands &hands,
                                    std::uint64_t nowUs) {
  const bool letGo = (hands.flags & proto::kHandsLetGo) != 0;
  const auto holder = Holder(hands.entity, nowUs);
  if (holder != proto::kNoPlayer && holder != player) {
    if (letGo)
      return {Verdict::Drop};
    // Refusals nobody claimed again for a while are forgotten.
    if (m_refusedUs.size() > 64)
      std::erase_if(m_refusedUs,
                    [&](const auto &refused) { return nowUs >= refused.second + kTurretHoldUs; });
    const auto [it, fresh] = m_refusedUs.try_emplace(std::pair{player, hands.entity}, nowUs);
    if (!fresh && nowUs < it->second + kTurretHoldUs)
      return {Verdict::Drop};
    it->second = nowUs;
    ++m_refused;
    return {Verdict::Refuse, holder};
  }
  m_refusedUs.erase(std::pair{player, hands.entity});
  if (letGo)
    m_holds.erase(hands.entity);
  else
    m_holds[hands.entity] = {player, nowUs};
  return {Verdict::Pass};
}

proto::PlayerId TurretHolds::Holder(std::uint64_t entity, std::uint64_t nowUs) const {
  const auto it = m_holds.find(entity);
  if (it == m_holds.end() || nowUs > it->second.heardUs + kTurretHoldUs)
    return proto::kNoPlayer;
  return it->second.player;
}

void TurretHolds::Forget(proto::PlayerId player) {
  std::erase_if(m_holds, [&](const auto &hold) { return hold.second.player == player; });
  std::erase_if(m_refusedUs, [&](const auto &refused) { return refused.first.first == player; });
}

bool FreshBreak(std::uint64_t brokeUs, std::uint64_t hostNowUs) {
  return brokeUs != 0 && (hostNowUs <= brokeUs || hostNowUs - brokeUs <= kBreakFreshUs);
}

namespace {
float Distance(const proto::Vec3 &a, const proto::Vec3 &b) {
  return std::sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) +
                   (a.z - b.z) * (a.z - b.z));
}
bool Named(const proto::Fracture &fracture) {
  return fracture.entity != 0 && fracture.component != 0;
}
} // namespace

const Fractures::Spot *Fractures::Near(const proto::Vec3 &at, float within, std::uint64_t nowUs,
                                       std::uint64_t window, Whose whose) const {
  for (const auto &spot : m_spots) {
    if ((whose == Whose::Ours && !spot.ours) || (whose == Whose::Theirs && spot.ours))
      continue;
    if (nowUs >= spot.atUs && nowUs - spot.atUs <= window && Distance(spot.at, at) <= within)
      return &spot;
  }
  return nullptr;
}

void Fractures::Note(const proto::Fracture &fracture, std::uint64_t nowUs, bool ours) {
  if (Named(fracture)) {
    const Part part{fracture.entity, fracture.component};
    if (m_parts.size() < kMaxFracturedParts || m_parts.contains(part))
      m_parts.insert_or_assign(part, Broke{ours, nowUs});
    return;
  }
  m_spots.push_back({fracture.at, nowUs, ours});
  while (m_spots.size() > kMaxFractureSpots ||
         (!m_spots.empty() && nowUs > m_spots.front().atUs &&
          nowUs - m_spots.front().atUs > std::max(kFractureWindowUs, kFractureEchoUs)))
    m_spots.pop_front();
}

bool Fractures::Ours(const proto::Fracture &fracture, std::uint64_t nowUs, bool whole) {
  if (Named(fracture)) {
    // A part breaks once: the one our replay just broke, or one told already
    // (unless it stood whole again here).
    if (const auto known = m_parts.find({fracture.entity, fracture.component});
        known != m_parts.end()) {
      const auto &broke = known->second;
      const bool echo = !broke.ours && nowUs >= broke.atUs && nowUs - broke.atUs <= kFractureEchoUs;
      if (!whole || echo) {
        ++(broke.ours ? m_repeats : m_echoes);
        return false;
      }
    }
  } else if (Near(fracture.at, kFractureEcho, nowUs, kFractureEchoUs, Whose::Theirs)) {
    // A piece without a name of its own is known by its place.
    ++m_echoes;
    return false;
  } else if (Near(fracture.at, kFractureSpot, nowUs, kFractureWindowUs, Whose::Ours)) {
    ++m_repeats;
    return false;
  }
  if (!m_rate.Allow(nowUs)) {
    ++m_held;
    return false;
  }
  Note(fracture, nowUs, true);
  ++m_told;
  return true;
}

bool Fractures::Theirs(const proto::Fracture &fracture, std::uint64_t nowUs, bool whole) {
  // Broken here already, by our own game or an earlier word: the same piece
  // (unless it stands whole here again).
  if (Named(fracture)
          ? !whole && m_parts.contains({fracture.entity, fracture.component})
          : Near(fracture.at, kFractureSpot, nowUs, kFractureWindowUs, Whose::Anyone) != nullptr) {
    ++m_repeats;
    return false;
  }
  Note(fracture, nowUs, false);
  ++m_replayed;
  return true;
}

std::optional<std::uint64_t> Fractures::BrokeAt(std::uint64_t entity) const {
  std::optional<std::uint64_t> at;
  if (entity == 0)
    return at;
  for (auto it = m_parts.lower_bound({entity, 0}); it != m_parts.end() && it->first.first == entity;
       ++it)
    at = std::max(at.value_or(0), it->second.atUs);
  return at;
}

void Fractures::Clear() {
  for (const auto &entry : m_parts)
    if (m_earlier.size() < kMaxFracturedParts)
      m_earlier.insert(entry.first.first);
  m_spots.clear();
  m_parts.clear();
  m_rate = comms::Limiter{kFractureBurst, kFracturesPerSecond};
}

FractureRecord::Piece FractureRecord::KeyOf(const proto::Fracture &fracture) {
  if (Named(fracture))
    return {fracture.entity, fracture.component};
  // A nameless piece: its cell, three signed 21-bit coordinates.
  const auto cell = [](float v) {
    const auto c = std::isfinite(v) ? std::floor(v / kFractureCell) : 0.f;
    return static_cast<std::uint64_t>(static_cast<std::int64_t>(std::clamp(c, -1e6f, 1e6f))) &
           0x1FFFFFu;
  };
  return {0, cell(fracture.at.x) | cell(fracture.at.y) << 21 | cell(fracture.at.z) << 42};
}

bool FractureRecord::Note(const proto::Fracture &fracture) {
  const auto key = KeyOf(fracture);
  if (m_keys.contains(key))
    return false;
  if (Full()) {
    // The oldest piece makes room (every game's record forgets the same:
    // all note in the host's order). Refused, a long session's breaks
    // stopped reaching even the players there (pass 5, 2026-12-15).
    const auto oldest = KeyOf(m_order.front());
    m_keys.erase(oldest);
    m_sum -= consistency::Hasher{}.Add(oldest.first).Add(oldest.second).Value();
    m_order.erase(m_order.begin());
    ++m_forgotten;
  }
  m_keys.insert(key);
  m_order.push_back(fracture);
  m_sum += consistency::Hasher{}.Add(key.first).Add(key.second).Value();
  return true;
}

std::uint32_t FractureRecord::Digest() const {
  return consistency::Hasher{}.Add(std::uint64_t{m_keys.size()}).Add(std::uint64_t{m_sum}).Value();
}

bool DigestCheck::Compare(const proto::DeviceDigest &host, const proto::DeviceDigest &ours,
                          std::uint64_t nowUs) {
  const bool differ = !(host == ours);
  if (differ)
    ++m_mismatches;
  // Twice in a row: the first may have raced states still on their way.
  const bool twice = differ && m_last;
  m_last = differ;
  if (!twice || (m_askedUs != 0 && nowUs - m_askedUs < m_cooldownUs))
    return false;
  m_askedUs = nowUs;
  m_last = false;
  ++m_requests;
  return true;
}

Hacks::Verdict Hacks::Judge(const proto::DeviceHack &hack, std::uint64_t nowUs) {
  std::erase_if(m_holds, [&](const auto &entry) { return entry.second.untilUs <= nowUs; });
  const Key key{hack.entity, hack.cls};
  if (const auto it = m_holds.find(key); it != m_holds.end() && it->second.player != hack.player) {
    ++m_doubled;
    return Verdict::Double;
  }
  if (!m_holds.contains(key) && m_holds.size() >= kMaxDeviceHacks)
    m_holds.erase(std::ranges::min_element(m_holds, {},
                                           [](const auto &entry) { return entry.second.untilUs; }));
  const auto length =
      hack.seconds > 0.f ? static_cast<std::uint64_t>(hack.seconds * 1e6f) : kHackAtOnceHoldUs;
  // From its start (the sender's word on the host clock), never from later than now.
  m_holds[key] = {hack.player, std::min(hack.startUs, nowUs) + length};
  return Verdict::Pass;
}

proto::PlayerId Hacks::Holder(const Key &key, std::uint64_t nowUs) const {
  const auto it = m_holds.find(key);
  return it != m_holds.end() && it->second.untilUs > nowUs ? it->second.player : proto::kNoPlayer;
}

std::optional<float> HackLeft(float seconds, std::uint64_t startUs, std::uint64_t hostNowUs) {
  const float ago = hostNowUs > startUs
                        ? static_cast<float>(static_cast<double>(hostNowUs - startUs) / 1e6)
                        : 0.f;
  if (seconds <= 0.f)
    return ago <= kHackLateS ? std::optional<float>(0.f) : std::nullopt;
  const float left = seconds - ago;
  return left >= kHackLeastS ? std::optional<float>(left) : std::nullopt;
}

bool Lures(std::int32_t kind) {
  return kind == static_cast<std::int32_t>(proto::DeviceHackKind::Distraction) ||
         kind == static_cast<std::int32_t>(proto::DeviceHackKind::GlitchScreen) ||
         kind == static_cast<std::int32_t>(proto::DeviceHackKind::HighPitchNoise);
}

bool GlitchIsTheHacks(std::int32_t kind, float playingLeftS) {
  return playingLeftS > 0.f && Lures(kind);
}

std::vector<std::int32_t> ListedInvestigators(const std::vector<std::int32_t> &groups,
                                              const std::vector<float> &distances) {
  const auto n = std::min(groups.size(), distances.size());
  std::map<std::int32_t, std::size_t> nearest;
  for (std::size_t i = 0; i < n; ++i) {
    if (groups[i] == 0)
      continue;
    const auto [at, fresh] = nearest.try_emplace(groups[i], i);
    if (!fresh && distances[i] < distances[at->second])
      at->second = i;
  }
  std::vector<std::int32_t> out;
  for (std::size_t i = 0; i < n; ++i)
    if (groups[i] == 0 || nearest[groups[i]] == i)
      out.push_back(static_cast<std::int32_t>(i));
  return out;
}

float PrimeSeconds(std::int32_t kind, float leftS) {
  return Lures(kind) && leftS >= kPrimeS + kHackLeastS ? kPrimeS : 0.f;
}

Replay ReplayOf(bool loaded, float playingLeftS) {
  if (!loaded)
    return Replay::NotHere;
  return playingLeftS > 0.f ? Replay::Playing : Replay::Play;
}

std::uint16_t SeenFlags(std::uint16_t flags, bool known, std::uint16_t wanted, float endedAgoS) {
  const bool justEnded = endedAgoS >= 0.f && endedAgoS < kGlitchHoldS;
  if (justEnded && (flags & proto::kDeviceGlitching) == 0 &&
      (!known || (wanted & proto::kDeviceGlitching) != 0))
    return static_cast<std::uint16_t>(flags | proto::kDeviceGlitching);
  return flags;
}

std::uint16_t ToldFlags(std::uint16_t flags, float endedAgoS) {
  const bool ended = endedAgoS >= 0.f && endedAgoS < kGlitchHoldS;
  return ended ? static_cast<std::uint16_t>(flags & ~proto::kDeviceGlitching) : flags;
}

bool Matches(std::uint16_t flags, std::uint16_t wanted, bool exposedByDefault, bool canPause) {
  std::uint16_t compared =
      exposedByDefault ? static_cast<std::uint16_t>(~proto::kDeviceExposed) : 0xFFFF;
  if (!canPause)
    compared &= static_cast<std::uint16_t>(~proto::kDevicePaused);
  return (flags & compared) == (wanted & compared);
}

bool ClosesItself(bool automaticDoor, std::uint16_t flags, std::uint16_t wanted) {
  return automaticDoor && (flags & proto::kDeviceOpen) == 0 && (wanted & proto::kDeviceOpen) != 0 &&
         (flags | proto::kDeviceOpen) == wanted;
}

std::uint16_t OwnFlags(bool automaticDoor, std::uint16_t flags) {
  return automaticDoor ? static_cast<std::uint16_t>(flags & ~proto::kDeviceOpen) : flags;
}

bool CameraFeeds(bool combat, bool on, bool turned, float sinceFedS) {
  return combat && on && !turned && (sinceFedS >= kCameraFeedS || sinceFedS < 0.f);
}

bool TellsHack(std::int32_t kind, bool started, bool byOurV) {
  if (kind < 0 || kind > static_cast<std::int32_t>(proto::kDeviceHackLast) || !byOurV)
    return false;
  const auto hack = static_cast<proto::DeviceHackKind>(kind);
  return started || hack == proto::DeviceHackKind::Overload ||
         hack == proto::DeviceHackKind::Activate || hack == proto::DeviceHackKind::AoeDamage;
}

bool OurHackEnds(float seconds, float untilS, float nowS) {
  if (!(untilS > 0.f))
    return false;
  if (!(seconds > 0.f))
    return nowS < untilS + 1.f;
  return std::abs(nowS - untilS) <= kHackEndS;
}

bool Marked(std::int8_t status, std::uint16_t flags, bool enemy, bool playing, std::int32_t kind) {
  if (playing || ((flags & proto::kDeviceGlitching) != 0 && (kind < 0 || Lures(kind))))
    return true;
  const bool turned = (flags & proto::kDeviceFriendly) != 0;
  const bool shutDown = status == proto::kDeviceOff && (flags & proto::kDeviceHacked) != 0;
  return enemy && (turned || shutDown);
}
} // namespace tandem::devices
