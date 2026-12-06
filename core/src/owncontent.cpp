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
} // namespace

std::span<const Content> Catalogue() { return kCatalogue; }

const Content *Find(std::string_view id) {
  if (id.empty())
    return nullptr;
  for (const auto &content : kCatalogue)
    if (content.id == id)
      return &content;
  return nullptr;
}

std::vector<std::string_view> FactsOf(const Content &content) {
  std::vector<std::string_view> out;
  std::string_view rest = content.facts;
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
