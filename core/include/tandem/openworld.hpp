#pragma once

// The host's open-world activities on a guest's map (docs/architecture/story.md,
// "Open-world activities"): the NCPD scanner activities (hustles, reported
// crimes, gang watches, outposts, hidden stashes) and Dogtown's (its world
// encounters, its sandbox activities' bounties), each by its point-of-
// interest mappin's journal path hash, done when that mappin's phase is
// CompletedPhase. Rules only: the scripts read the pins, the plugin sets a
// pin's phase the engine's way.

#include "tandem/exceptions.hpp"
#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <span>
#include <string_view>
#include <vector>

namespace tandem::openworld {
// gamedataMappinPhase (final.reds (2.50):1333).
inline constexpr std::uint8_t kCompleted = 0;
inline constexpr std::uint8_t kDefault = 1;
inline constexpr std::uint8_t kDiscovered = 2;
inline constexpr std::uint8_t kUndiscovered = 3;
inline constexpr std::uint8_t kPhases = 4;

// What a quest phase is to a frozen guest (the freeze, plugin
// engine/quests.cpp; docs/architecture/story.md, "Open-world activities"),
// by its resource path, or an ancestor's on the phase stack: the open
// world's always runs, an activity's follows the group's leader (LeadOf), a
// gig's runs apart from the host (story::RunsFrozen; quest-carryover.md,
// "Whose gig is it"), everything else (the story, the quests) waits: the
// story and the quests are the host's, what is repeatable or open-world is
// anyone's (the user, 2026-12-06). Night City and
// Phantom Liberty's Dogtown by the same rule: each Dogtown root is the twin
// of a city one (read from the 2.50 archives with tools/archive, engine
// facts §13.168). Never a parent of another root here: ep1_open_world
// itself is not one (its activities would run as the open world): its graph
// makes it a router (story::Router).
//
// Which phase is which is no rule of the game's data (research story.md
// §13.250): the roots are the exception file's `phase` lines
// (dist/exceptions.txt, tandem/exceptions.hpp), never a list here.
enum class PhaseClass : std::uint8_t { Story = 0, World = 1, Activity = 2, Gig = 3 };
// A resource path's class (any case, `\` or `/`): by the exception file's
// `phase` lines alone; in none, the story's.
PhaseClass ClassOf(const exceptions::List &exceptions, std::string_view resource);

// gamedataMappinVariant (final.reds (2.50):1178).
inline constexpr std::int32_t kBountyHuntVariant = 13;
inline constexpr std::int32_t kGangWatchVariant = 56;
inline constexpr std::int32_t kHiddenStashVariant = 64;
inline constexpr std::int32_t kMinorActivityVariant = 75;
inline constexpr std::int32_t kOutpostVariant = 85;
inline constexpr std::int32_t kNcpdGigVariant = 126;
inline constexpr std::int32_t kCourierSandboxVariant = 129;
inline constexpr std::int32_t kWorldEncounterVariant = 133;
// Whether a point-of-interest pin is an open-world activity's (the pins the
// host's done set names and a guest's map mirrors): the NCPD scanner's, as
// the game's minimap tells them apart (MinimapPOIMappinController
// .IsNcpdScanner, final.reds (2.50):434330), Dogtown's world encounters,
// and every pin of Dogtown's sandbox activities (`folder`: the id of the
// journal folder its entry is in) but the repeating airdrops' and car
// deliveries' (their variant has no phase: never done, §13.168).
bool IsActivityPin(std::int32_t variant, std::string_view folder);

// One of our own activity pins as our game shows it now.
struct Seen {
  std::uint32_t marker{}; // its journal path hash (never 0)
  std::uint8_t phase{};   // gamedataMappinPhase
  bool tracked{};         // the player tracks it (IMappin.IsPlayerTracked)
};
// One pin to set: `marker` to `phase`; `track`: tracked again after (our
// setter untracked it when it showed the host's done, §13.167).
struct Step {
  std::uint32_t marker{};
  std::uint8_t phase{};
  bool track{};
  friend bool operator==(const Step &, const Step &) = default;
};

// Host: what its world has done, as OpenWorldDone says it (sorted, each
// once, no 0, at most kMaxOpenWorldDone).
std::vector<std::uint32_t> DoneOf(std::span<const Seen> ours);

// A pin of the host's world that shows only while its activity runs and
// has no phase (Dogtown's airdrops, El Capitan's car deliveries: research
// story.md §13.168): sent where it stands (OpenWorldDone.active).
bool IsRunningPin(std::int32_t variant, std::string_view folder);
// Those the host's world shows now, said one way: no marker 0, nothing not
// where it stands, sorted by marker, each once, at most kMaxOpenWorldActive.
std::vector<proto::OpenWorldActive> ActiveOf(std::vector<proto::OpenWorldActive> pins);

// The phase the host's world gives our pin: done there, done; done here but
// open there, discovered (it is there to play, with the host's game running
// it); else our own.
std::uint8_t Wanted(bool doneThere, std::uint8_t own);

// Whose world leads where a guest stands (regions.md §9, the group's
// leader): ours apart or leading (Run: our activities run); grouped under
// another, our activities wait; under the host, our pins show its state too
// (a third player holding the region leads a world we have no word of).
enum class Lead : std::uint8_t { Run = 0, Wait = 1, Mirror = 2 };
Lead LeadOf(bool grouped, std::uint32_t leader, std::uint32_t you, std::uint32_t host);

// Whose world leads where a guest's V stands at this moment, for a side
// character's conversation whose node is met now (plugin engine/quests.cpp):
// decided there and then, never put off (a wake of the gates before it is
// one per change of their condition: one refused is lost, and a scene node
// given back later plays without its talk choices: story.md §13.247).
// LeadOf, read by the script each 3 s, lags a move: a guest teleported
// beside the host still led for seconds and Viktor's dialogue started for
// it there (pair-listen-host, 2026-12-06); after a teleport apart, the
// script still said the host's for 13 s (pair-vendors-apart, 2026-12-22).
// And the regions read our V where its body was held, 915 m from where it
// landed beside the host (a join's arrival, pair-listen-vendor 2026-12-21).
// So from places, not words:
// - `here`: where our V stands (elsewhere::Tracker::Here: a move's
//   destination from the moment it is said, then each sample's);
// - `host`: the host's V as last heard (nullopt: not heard yet);
// - `others`: every other V as last heard, the host's included;
// - `leader`, `holds`: our group's leader and whether we hold our region,
//   from the regions as the net thread last heard them.
// The host's within regions::kLinkIn of its V (the regions link us under
// it, or will); ours where no other V is within regions::kLinkOut (the
// regions part us, or will); between the two, the link as it stands (ours
// when we lead). Holding our region (a quest of ours runs here): ours, by
// the host too. No session yet (`you` 0) or the host's V not heard: the
// host's. `here` not known (on its way to a fast travel's node, nothing
// sampled since): NotKnown, which a conversation takes as the host's.
enum class Starts : std::uint8_t { Ours = 0, Host = 1, NotKnown = 2 };
Starts ConversationLeadOf(std::uint32_t leader, std::uint32_t you, bool holds,
                          std::optional<proto::Vec3> here, std::optional<proto::Vec3> host,
                          std::span<const proto::Vec3> others);

// An activity the host's world finished is ours too when its pins showed on
// ours (Mirror) and our V was within story::kNearMetres of the host's (the
// reward rule; a distance below 0: not known).
bool Credited(bool mirrored, float distance);

// Our own state of it, for the ledger: 3 done in our world, else 1 not
// started. `kept`: the phase we kept of a pin we set (-1: not one of ours);
// else `phase`, the pin's own now (-1: not on our map).
std::int32_t OwnState(std::int32_t kept, std::int32_t phase);

// A guest's rule. Grouped with the host, each of our activity pins shows the
// host's state; the ones we changed remember their own phase, and are the
// only ones we ever put back: when the host's state matches ours again, when
// we go apart, when we leave. Our game putting a pin back (it streamed in
// again from its own record) while grouped is set again. A pin the player
// tracked when we set it done (the engine's setter untracks a completed pin)
// is tracked again when it is put back. Nothing here is our save's: the save
// keeps what our own game did (the session never saves).
class Mirror {
public:
  // The host's set heard. Answers what it adds to the set heard before it
  // (none for the first set of a session: that is the host's past, not done
  // with us), for the ledger.
  std::vector<std::uint32_t> Host(const proto::OpenWorldDone &message);
  const std::vector<std::uint32_t> &HostSet() const { return m_host; }
  // Each check: what to set now (the plugin sets the pins it finds).
  std::vector<Step> Update(bool grouped, std::span<const Seen> ours);
  // The session is over or the host vanished: every pin we changed back to
  // its own phase, the host's set forgotten.
  std::vector<Step> Lift();
  // Our game loaded a save inside the session: its pins are its save's, none
  // set by us. Nothing is ours (nothing to put back), the host's set stays,
  // heard (a repeat of it credits nothing): the next Update sets it again.
  void Reload() {
    m_ours.clear();
    m_untracked.clear();
  }
  // Ours: marker -> its own phase from before we changed it.
  const std::map<std::uint32_t, std::uint8_t> &Ours() const { return m_ours; }
  // Ours set again after our game put them back.
  std::uint32_t Reapplied() const { return m_reapplied; }
  // Ours the player tracked when we set them done: tracked again at the
  // put-back.
  const std::set<std::uint32_t> &Untracked() const { return m_untracked; }
  // The host's running pins (its airdrops) to show on our map: the host's
  // word while its world leads where we stand (`mirrored`), else none.
  std::vector<proto::OpenWorldActive> Active(bool mirrored) const {
    return mirrored ? m_active : std::vector<proto::OpenWorldActive>{};
  }

private:
  std::vector<Step> Release();
  Step Back(std::uint32_t marker, std::uint8_t own);

  std::vector<std::uint32_t> m_host;
  std::vector<proto::OpenWorldActive> m_active;
  bool m_heard{};
  std::map<std::uint32_t, std::uint8_t> m_ours;
  std::set<std::uint32_t> m_untracked;
  std::uint32_t m_reapplied{};
};
} // namespace tandem::openworld
