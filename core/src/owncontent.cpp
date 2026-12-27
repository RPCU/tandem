#include "tandem/owncontent.hpp"

#include <algorithm>
#include <cmath>

namespace tandem::own {
namespace {
constexpr Content kCatalogue[] = {
#define TANDEM_OWN_CONTENT(id, gig, pin, quest, facts) {id, gig, pin, quest, facts},
#include "own_catalog.inc"
#undef TANDEM_OWN_CONTENT
};
constexpr GigPhase kGigPhases[] = {
#define TANDEM_OWN_GIG_PHASE(id, root, path, resource, resourcePath)                               \
  {id, root, path, resource, resourcePath},
#include "own_gig_phases.inc"
#undef TANDEM_OWN_GIG_PHASE
};

bool StartsWith(std::span<const std::uint16_t> path, const std::vector<std::uint16_t> &prefix) {
  return path.size() >= prefix.size() && std::equal(prefix.begin(), prefix.end(), path.begin());
}
bool Same(std::span<const std::uint16_t> a, const std::vector<std::uint16_t> &b) {
  return a.size() == b.size() && std::equal(b.begin(), b.end(), a.begin());
}
} // namespace

std::span<const GigPhase> GigPhases() { return kGigPhases; }

std::vector<std::uint16_t> NodePath(std::string_view dotted) {
  std::vector<std::uint16_t> out;
  std::uint32_t value = 0;
  bool digits = false;
  for (const char c : dotted) {
    if (c >= '0' && c <= '9') {
      value = value * 10 + static_cast<std::uint32_t>(c - '0');
      if (value > 0xFFFF)
        return {};
      digits = true;
    } else if (c == '.' && digits) {
      out.push_back(static_cast<std::uint16_t>(value));
      value = 0;
      digits = false;
    } else {
      return {};
    }
  }
  if (!digits)
    return {};
  out.push_back(static_cast<std::uint16_t>(value));
  return out;
}

std::vector<std::uint32_t> StandingGigs(std::span<const std::uint64_t> ledgerWords) {
  carry::Ledger ledger;
  ledger.Unpack(ledgerWords);
  std::vector<std::uint32_t> out;
  for (const auto &own : ledger.Owns())
    if (own.gig && own.applied)
      out.push_back(own.key);
  return out;
}

std::vector<std::string_view> ApartGigs::Set(std::span<const std::string_view> ids) {
  m_gigs.clear();
  m_paths.clear();
  m_confirmed.clear();
  std::vector<std::string_view> unknown;
  for (const auto id : ids) {
    bool found = false;
    for (const auto &gig : kGigPhases)
      if (gig.id == id && std::ranges::find(m_gigs, &gig) == m_gigs.end()) {
        m_gigs.push_back(&gig);
        found = true;
      }
    if (!found && std::ranges::find(unknown, id) == unknown.end() &&
        std::ranges::none_of(m_gigs, [&](const GigPhase *gig) { return gig->id == id; }))
      unknown.push_back(id);
  }
  m_paths.resize(m_gigs.size());
  for (std::size_t i = 0; i < m_gigs.size(); ++i)
    if (const auto root = m_roots.find(m_gigs[i]->root); root != m_roots.end()) {
      m_paths[i] = root->second;
      for (const auto id : NodePath(m_gigs[i]->path))
        m_paths[i].push_back(id);
    }
  return unknown;
}

std::size_t ApartGigs::Confirmed() const {
  return static_cast<std::size_t>(
      std::ranges::count(m_confirmed, Verdict::Refuse, [](const auto &kv) { return kv.second; }));
}

std::size_t ApartGigs::Gigs() const {
  std::vector<std::string_view> ids;
  for (const auto *gig : m_gigs)
    if (std::ranges::find(ids, gig->id) == ids.end())
      ids.push_back(gig->id);
  return ids.size();
}

bool ApartGigs::LearnRoot(const Met &met) {
  if (met.resource == 0 || m_roots.contains(met.resource))
    return false;
  std::vector<std::uint16_t> root(met.path.begin(), met.path.end());
  bool used = false;
  for (std::size_t i = 0; i < m_gigs.size(); ++i)
    if (m_gigs[i]->root == met.resource) {
      m_paths[i] = root;
      for (const auto id : NodePath(m_gigs[i]->path))
        m_paths[i].push_back(id);
      used = true;
    }
  if (used)
    m_roots.emplace(met.resource, std::move(root));
  return used;
}

ApartGigs::Learnt ApartGigs::Learn(std::span<const Met> running) {
  Learnt out;
  if (m_gigs.empty())
    return out;
  for (const auto &met : running)
    if (LearnRoot(met))
      out.roots.push_back(met);
  for (std::size_t i = 0; i < m_gigs.size(); ++i) {
    const auto &target = m_paths[i];
    const auto *gig = m_gigs[i];
    if (target.empty() || m_confirmed.contains(gig))
      continue;
    const auto at =
        std::ranges::find_if(running, [&](const Met &met) { return Same(met.path, target); });
    if (at == running.end())
      continue;
    Answer answer;
    answer.verdict = at->resource == gig->resource ? Verdict::Refuse : Verdict::Mismatch;
    answer.gig = gig;
    answer.seen = at->resource;
    answer.first = true;
    m_confirmed.emplace(gig, answer.verdict);
    out.confirmed.push_back(answer);
  }
  return out;
}

ApartGigs::Answer ApartGigs::Check(std::span<const Met> chain) {
  Answer answer;
  if (m_gigs.empty() || chain.empty())
    return answer;
  // A gig root met (the phase or an ancestor): its node path, for its gigs.
  for (const auto &met : chain)
    if (LearnRoot(met))
      answer.learnt = met.resource;
  const auto path = chain.front().path;
  for (std::size_t i = 0; i < m_gigs.size(); ++i) {
    const auto &target = m_paths[i];
    if (target.empty() || !StartsWith(path, target))
      continue;
    const auto *gig = m_gigs[i];
    answer.gig = gig;
    auto confirmed = m_confirmed.find(gig);
    if (confirmed == m_confirmed.end()) {
      // The phase at the gig's path, met now (itself or an ancestor).
      const auto at =
          std::ranges::find_if(chain, [&](const Met &met) { return Same(met.path, target); });
      if (at == chain.end()) {
        answer.verdict = Verdict::Wait;
        return answer;
      }
      const auto verdict = at->resource == gig->resource ? Verdict::Refuse : Verdict::Mismatch;
      confirmed = m_confirmed.emplace(gig, verdict).first;
      answer.first = true;
      answer.seen = at->resource;
    }
    answer.verdict = confirmed->second;
    if (answer.verdict == Verdict::Mismatch && !answer.first)
      answer.seen = 0;
    return answer;
  }
  return answer;
}

std::span<const Content> Catalogue() { return kCatalogue; }

const Content *Find(std::string_view id) {
  if (id.empty())
    return nullptr;
  for (const auto &content : kCatalogue)
    if (content.id == id)
      return &content;
  return nullptr;
}

namespace {
std::vector<std::string_view> Pieces(std::string_view rest) {
  std::vector<std::string_view> out;
  while (!rest.empty()) {
    const auto bar = rest.find('|');
    const auto fact = rest.substr(0, bar);
    if (!fact.empty())
      out.push_back(fact);
    if (bar == std::string_view::npos)
      break;
    rest.remove_prefix(bar + 1);
  }
  return out;
}
struct People {
  std::string_view id, refs;
};
constexpr People kPeople[] = {
#define TANDEM_OWN_PEOPLE(id, refs) {id, refs},
#include "own_people.inc"
#undef TANDEM_OWN_PEOPLE
};
} // namespace

std::vector<std::string_view> FactsOf(const Content &content) { return Pieces(content.facts); }

std::vector<std::string_view> PeopleOf(std::string_view id) {
  const auto it = std::ranges::find(kPeople, id, &People::id);
  return id.empty() || it == std::end(kPeople) ? std::vector<std::string_view>{} : Pieces(it->refs);
}

std::vector<std::uint32_t> Watch::Check(bool ours, std::span<const openworld::Seen> seen,
                                        const std::map<std::uint32_t, std::uint8_t> &setByUs) {
  std::vector<std::uint32_t> done;
  const bool counts = ours && m_ours;
  std::map<std::uint32_t, std::uint8_t> now;
  for (const auto &pin : seen) {
    if (pin.marker == 0)
      continue;
    now[pin.marker] = pin.phase;
    if (!counts || pin.phase != openworld::kCompleted || setByUs.contains(pin.marker))
      continue;
    const auto last = m_last.find(pin.marker);
    if (last != m_last.end() && last->second != openworld::kCompleted)
      done.push_back(pin.marker);
  }
  // A pin the mirror set shows the host's phase: never ours to compare
  // later (it is put back to its own before ours lead again).
  for (const auto &[marker, phase] : setByUs)
    now.erase(marker);
  // A pin out of this scan keeps its last phase (the scan is every 30 s).
  for (const auto &[marker, phase] : m_last)
    if (!now.contains(marker) && !setByUs.contains(marker))
      now.emplace(marker, phase);
  m_last = std::move(now);
  m_ours = ours;
  std::ranges::sort(done);
  return done;
}

bool GigDone(std::int32_t kind, std::int32_t state, bool apart) {
  const bool gig = kind == 3 || kind == 4 || kind == 5 || kind == 8 || kind == 9;
  return apart && gig && state == 3;
}

bool PeopleGo(std::int32_t bodies, float nearest, bool seen) {
  return bodies <= 0 || (!seen && nearest >= kPeopleUnseen);
}

bool GigMoved(std::int32_t kind, std::int32_t objectiveState, bool apart) {
  return GigDone(kind, objectiveState, apart);
}

GigNear GigNearOf(bool said, float metres) {
  if (!said && metres >= 0.f && metres <= kGigNearIn)
    return GigNear::Say;
  return said && metres > kGigNearOut ? GigNear::Forget : GigNear::Nothing;
}

void GigHold::Moved(std::uint32_t quest, const proto::Vec3 &at, double now) {
  if (quest == 0)
    return;
  m_quest = quest;
  m_at = at;
  m_movedAt = now;
  m_overAt = -1.0;
}

bool GigHold::Update(const proto::Vec3 &at, bool active, bool hostScene, double now) {
  if (m_quest == 0)
    return false;
  if (!active && m_overAt < 0.0)
    m_overAt = now;
  const float dx = at.x - m_at.x, dy = at.y - m_at.y, dz = at.z - m_at.z;
  const bool gone = !(dx * dx + dy * dy + dz * dz <= kGigReach * kGigReach);
  if (gone || hostScene || now - m_movedAt > kGigQuiet || (!active && now - m_overAt > kGigTail))
    Clear();
  return m_quest != 0;
}

void Tally::Reward(std::uint64_t reward, float at) {
  if (reward != 0 && std::isfinite(at))
    m_rewards.emplace_back(reward, at);
}

void Tally::Done(std::uint32_t key, float at) {
  if (key != 0 && std::isfinite(at))
    m_done.emplace_back(key, at);
}

std::vector<std::pair<std::uint32_t, std::uint64_t>> Tally::Settle(float now) {
  std::vector<std::pair<std::uint32_t, std::uint64_t>> out;
  std::vector<std::pair<std::uint64_t, float>> waiting;
  for (const auto &[reward, at] : m_rewards) {
    // The nearest completion seen after it, within kRewardBefore.
    const std::pair<std::uint32_t, float> *after = nullptr, *before = nullptr;
    for (const auto &done : m_done) {
      if (done.second >= at && done.second - at <= kRewardBefore &&
          (!after || done.second < after->second))
        after = &done;
      if (done.second < at && at - done.second <= kRewardAfter &&
          (!before || done.second > before->second))
        before = &done;
    }
    if (after)
      out.emplace_back(after->first, reward);
    else if (now - at <= kRewardBefore)
      waiting.emplace_back(reward, at); // a completion may still be seen
    else if (before)
      out.emplace_back(before->first, reward);
  }
  m_rewards = std::move(waiting);
  // A completion no reward can reach any more.
  std::erase_if(
      m_done, [now](const auto &done) { return now - done.second > kRewardAfter + kRewardBefore; });
  return out;
}

HomeStep StepAtHome(bool applied, bool pinFound, std::int32_t tries) {
  const bool givenUp = tries >= kHomeTries;
  if (applied)
    return pinFound || givenUp ? HomeStep::Stands : HomeStep::Wait;
  return pinFound || givenUp ? HomeStep::Apply : HomeStep::Wait;
}

bool HomeHolds(float sinceApplied, float distance) {
  if (sinceApplied >= 0.f && sinceApplied <= kHomeWindow)
    return true;
  return distance >= 0.f && distance <= kNearPin;
}
} // namespace tandem::own
