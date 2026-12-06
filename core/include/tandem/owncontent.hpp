#pragma once

// A guest's own open-world content, done in its own world apart from the
// host while in a session (docs/architecture/quest-carryover.md, "A guest's
// own content at home"; the user, 2026-12-06): what is noted in the
// session, and what makes it stand at home after the trip home loads the
// join's save. Rules only: the scripts read the pins, the journal and the
// rewards, and set the facts, the pins and the journal the game's own way.
//
// The catalogue (core/src/own_catalog.inc) is generated from the game data
// by tools/archive/owncontent.py: for each NCPD or Dogtown activity and
// each gig, by its pin's journal id, the facts its own phases set when it
// is done that the rest of the game reads (a district's bugfixing and
// community phases, a fixer's loop), and a gig's journal quest.

#include "tandem/openworld.hpp"

#include <cstdint>
#include <map>
#include <span>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::own {
// One piece of content: its pin's journal id (the last segment of the pin's
// journal path, JournalEntry.GetId), whether it is a gig (a street story),
// the pin's and the journal quest's paths (JournalManager.GetEntryByString;
// "" no quest), its facts ("a|b"; "" none of its own: the pin is its state).
struct Content {
  std::string_view id;
  bool gig{};
  std::string_view pin;
  std::string_view quest;
  std::string_view facts;
};
std::span<const Content> Catalogue();
const Content *Find(std::string_view id);
std::vector<std::string_view> FactsOf(const Content &content);

// A guest in a session, at each open-world check: which of its activity
// pins its own game just completed. `ours`: its own world leads where it
// stands (openworld::Lead::Run); `seen`: its activity pins now; `setByUs`:
// the pins the mirror set to the host's state (openworld::Mirror::Ours).
// A pin counts when the last check saw it open while ours led, this one
// sees it done while ours still lead, and the mirror set it at neither: the
// host's world, a put-back or a first sight never counts.
class Watch {
public:
  std::vector<std::uint32_t> Check(bool ours, std::span<const openworld::Seen> seen,
                                   const std::map<std::uint32_t, std::uint8_t> &setByUs);
  void Reset() { *this = Watch{}; }

private:
  std::map<std::uint32_t, std::uint8_t> m_last; // marker → phase at the last check
  bool m_ours{};
};

// A change of our own journal in a session is our own gig done: a gig's
// quest (gameJournalQuestType StreetStory 3, CyberPsycho 4, Contract 5,
// CourierQuest 8, CourierSideQuest 9), the quest entry itself Succeeded
// (gameJournalEntryState 3), while our world's gigs are ours (apart: the
// journal mirror leaves a gig's entries alone then).
bool GigDone(std::int32_t kind, std::int32_t state, bool apart);

// Rewards our own world paid in a session (RewardEvent), matched to the own
// completion they belong to: a hustle's reward runs just before its pin is
// seen done (the next 3 s check), a fixer's loop pays a gig's threshold
// after it. Rewards the host's game sent (its quest's, a partner's race)
// are never ours to match.
inline constexpr float kRewardBefore = 10.f; // reward, then the completion seen
inline constexpr float kRewardAfter = 120.f; // completion, then its reward
class Tally {
public:
  void Reward(std::uint64_t reward, float at);
  void Done(std::uint32_t key, float at);
  // The (content key, reward) pairs settled by `now`: each reward to the
  // nearest completion within kRewardBefore after it, else the latest within
  // kRewardAfter before it. A reward no completion can claim any more is
  // dropped (not ours to hold back at home).
  std::vector<std::pair<std::uint32_t, std::uint64_t>> Settle(float now);
  std::size_t Waiting() const { return m_rewards.size(); }
  void Clear() { *this = Tally{}; }

private:
  std::vector<std::pair<std::uint64_t, float>> m_rewards;
  std::vector<std::pair<std::uint32_t, float>> m_done;
};

// At home, one noted piece at a pass (every 5 s): wait (its pin is not on our
// map yet: at most kHomeTries passes, then it is set without it), it stands
// (made to stand in an earlier load: its save keeps it; looked at until its
// pin is known, for the reward guard), or make it stand now.
enum class HomeStep : std::uint8_t { Wait = 0, Stands = 1, Apply = 2 };
inline constexpr std::int32_t kHomeTries = 12;
HomeStep StepAtHome(bool applied, bool pinFound, std::int32_t tries);

// At home: a reward the session's own world paid for a piece of content is
// not paid again when that content was made to stand in this world a moment
// ago (`sinceApplied` seconds; below 0: not in this load), the game's own
// loops answering the facts set (a fixer's threshold), or when our V is
// within kNearPin of its pin (`distance`; below 0: no pin known), its scene
// played again (an activity's graph still waits where the join's save left
// it: no script call moves a quest phase).
inline constexpr float kHomeWindow = 120.f;
inline constexpr float kNearPin = 150.f;
bool HomeHolds(float sinceApplied, float distance);
} // namespace tandem::own
