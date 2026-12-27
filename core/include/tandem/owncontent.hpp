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

#include "tandem/carryover.hpp"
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
// An activity's people (core/src/own_people.inc, the same tool): the
// communities ("c REF") and spawners ("s REF") its own phase activates as it
// starts, before any V comes by, and sends away at its end. The join's save
// has them active: sent away at home as the piece is made to stand, or its
// fight stood there again. None known: empty.
std::vector<std::string_view> PeopleOf(std::string_view id);
// Whether they are switched off now: a player never sees them vanish. `bodies`
// of them stand in our world, the nearest `nearest` metres from our V, one or
// more in its picture (`seen`).
inline constexpr float kPeopleUnseen = 40.f;
bool PeopleGo(std::int32_t bodies, float nearest, bool seen);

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

// A gig of our own under way where our V stands: our game holds the region
// (regions.md §9), so that a host who comes near joins that gig instead of
// stopping it. It is under way from an objective of it done here, apart (its
// place reached, a target down; the call that offers it is none: the V may be
// anywhere), until its quest ends and its last nodes ran, our V has gone, or
// nothing of it moved for long; the host's story near us comes first.
inline constexpr float kGigReach = 150.f; // from where it last moved
inline constexpr double kGigQuiet = 900.0;
inline constexpr double kGigTail = 20.0;
class GigHold {
public:
  // An objective of our own gig `quest` done, our V at `at`.
  void Moved(std::uint32_t quest, const proto::Vec3 &at, double now);
  std::uint32_t Quest() const { return m_quest; }
  // Each tick: whether the region is held. `active`: Quest() still is;
  // `hostScene`: the host plays a scene we share.
  bool Update(const proto::Vec3 &at, bool active, bool hostScene, double now);
  void Clear() { *this = GigHold{}; }

private:
  std::uint32_t m_quest{}; // 0: none under way
  proto::Vec3 m_at{};
  double m_movedAt{};
  double m_overAt{-1.0}; // its quest seen over
};
// The two Vs come near each other with such a gig under way: both players are
// told what becomes of it, before their games link (regions::kLinkIn, 150 m)
// and the host's world leads; once an approach.
inline constexpr float kGigNearIn = 250.f, kGigNearOut = 300.f;
enum class GigNear : std::uint8_t { Nothing = 0, Say = 1, Forget = 2 };
// `said`: told in this approach; `metres` below 0: not known.
GigNear GigNearOf(bool said, float metres);
// The objective entry itself Succeeded (3), of a gig's quest, while our
// world's gigs are ours.
bool GigMoved(std::int32_t kind, std::int32_t objectiveState, bool apart);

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

// A gig's own phase (core/src/own_gig_phases.inc, generated by
// tools/archive/owncontent.py from the game data): the phase node that
// starts a phase of the gig's folder holding the gig's scenes, by its node
// path under its gig root (a `phase … gig` line of dist/exceptions.txt, the
// street stories: the phase node ids, root first) and the resource it
// starts. The gig's bugfixing, cleanup and prestate phases hold none of its
// scenes and are not among them.
struct GigPhase {
  std::string_view id;
  std::uint64_t root{}; // the gig root's resource path hash
  std::string_view path;
  std::uint64_t resource{}; // the resource the node starts (its path hash)
  std::string_view resourcePath;
};
std::span<const GigPhase> GigPhases();
// "7.2.7" as node ids (empty: not a path).
std::vector<std::uint16_t> NodePath(std::string_view dotted);

// At home, a gig done apart that stands in this world (the ledger: made to
// stand here, docs/architecture/progression.md "The graph position") has
// its own phases refused by the quest node hook: its scene is never set
// again at its spot, its debrief and its rewards never come again. Its
// bugfixing phase runs (it reads the facts set at home). Nothing else is
// refused.
//
// The hook asks for each node about to run, with the phase and its
// ancestors on the quest context's stack (its node path, its resource), the
// phase first. A gig root's node path is learnt from a phase met with its
// resource; a gig's phase is the one at its root's path and its own path,
// and it is refused only once a phase met at that path is confirmed to be
// that resource (else it is left running and said: the game's graph is not
// the one read from its files). Until a phase at that path is met, a phase
// under it runs (Wait).
// The gigs a ledger (a save's durable words) has made to stand in its world:
// their keys (journal quest hashes), the ones whose phases are refused there.
std::vector<std::uint32_t> StandingGigs(std::span<const std::uint64_t> ledgerWords);

class ApartGigs {
public:
  // The gigs (catalogue ids) that stand here; replaces the last. Answers
  // the ids with no phase known (left as they are: their scene may play
  // again).
  std::vector<std::string_view> Set(std::span<const std::string_view> ids);
  bool Empty() const { return m_gigs.empty(); }
  // Their phases (a gig may have two), and the gigs.
  std::size_t Size() const { return m_gigs.size(); }
  std::size_t Gigs() const;
  struct Met {
    std::span<const std::uint16_t> path;
    std::uint64_t resource{};
  };
  enum class Verdict : std::uint8_t {
    Run,      // not a done gig's
    Refuse,   // a done gig's phase, or one under it
    Wait,     // under a done gig's path, not confirmed yet: runs
    Mismatch, // at a done gig's path, another resource: runs, said
  };
  struct Answer {
    Verdict verdict{Verdict::Run};
    const GigPhase *gig{};  // Refuse, Wait, Mismatch: whose
    std::uint64_t seen{};   // Mismatch: the resource met at its path
    bool first{};           // the gig was confirmed (or not) by this call
    std::uint64_t learnt{}; // a gig root's path learnt by this call (its resource)
  };
  Answer Check(std::span<const Met> chain);
  // The phases running now (each its node path and resource, the quests
  // system's tree read at once): the gig roots among them learnt, and each
  // gig phase found at its path confirmed (Refuse) or not (Mismatch), as
  // Check would when meeting them. A gig phase not running is confirmed
  // when Check meets it.
  struct Learnt {
    std::vector<Met> roots;        // learnt by this call (views of `running`)
    std::vector<Answer> confirmed; // first: true; seen: the resource at its path
  };
  Learnt Learn(std::span<const Met> running);
  // Roots met, and gigs confirmed (refused), for the report.
  std::size_t RootsMet() const { return m_roots.size(); }
  std::size_t Confirmed() const;

private:
  bool LearnRoot(const Met &met);
  std::vector<const GigPhase *> m_gigs;
  std::vector<std::vector<std::uint16_t>>
      m_paths; // m_gigs[i]'s root path + own path (empty: root not met)
  std::map<std::uint64_t, std::vector<std::uint16_t>> m_roots;
  std::map<const GigPhase *, Verdict> m_confirmed;
};
} // namespace tandem::own
