#include "tandem/locks.hpp"

#include "tandem/records.hpp"

#include <algorithm>
#include <array>
#include <string_view>

namespace tandem::story {
namespace {
constexpr std::uint64_t Id(std::string_view name) { return records::Id(name); }

// Put on by the game's own state machines, many for longer than a moment with
// our V up and walking (a blade held to throw, the scanner, a time skip): they
// keep nothing of it that matters, and go with the act. The locker of a club
// holds our V's weapons until it takes them back.
constexpr std::array kHarmless = {
    Id("GameplayRestriction.NoRadialMenus"),
    Id("GameplayRestriction.FirearmsNoUnequipNoSwitch"),
    Id("GameplayRestriction.FocusModeLocomotion"),
    Id("GameplayRestriction.InfiniteAmmo"),
    Id("GameplayRestriction.FastForward"),
    Id("GameplayRestriction.FastForwardCrouchLock"),
    Id("GameplayRestriction.FastForwardHintActive"),
    Id("GameplayRestriction.SecurityLocker"),
};
constexpr std::array kCall = {
    Id("GameplayRestriction.PhoneCallRestriction"),
    Id("GameplayRestriction.PhoneCallDeviceActionRestrictions"),
};
constexpr std::array kContest = {Id("GameplayRestriction.FistFight")};

template <std::size_t N> bool In(const std::array<std::uint64_t, N> &list, std::uint64_t id) {
  return std::ranges::find(list, records::Key(id)) != list.end();
}
} // namespace

bool LockLives(const LockOn &lock, const LockFacts &facts) {
  if (lock.held || facts.busy || In(kHarmless, lock.id))
    return true;
  if (In(kCall, lock.id))
    return facts.call;
  if (In(kContest, lock.id))
    return facts.contest;
  // A quest of ours that runs (apart, a gig; no freeze) keeps what it puts on
  // our V, and takes it off itself.
  return !facts.frozen || facts.apart || facts.contest;
}

std::vector<std::int32_t> Locks::Update(std::span<const LockOn> on, const LockFacts &facts,
                                        float now) {
  std::map<std::uint64_t, float> since;
  std::vector<std::int32_t> lift;
  for (std::size_t i = 0; i < on.size(); ++i) {
    if (LockLives(on[i], facts))
      continue;
    const auto was = m_since.find(on[i].id);
    const float from = was == m_since.end() || now < was->second ? now : was->second;
    if (now - from >= kLockStray)
      lift.push_back(static_cast<std::int32_t>(i)); // (counted anew if it comes back)
    else
      since.emplace(on[i].id, from);
  }
  m_since = std::move(since);
  return lift;
}

} // namespace tandem::story
