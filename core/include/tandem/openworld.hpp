#pragma once

// The host's open-world activities on a guest's map (docs/architecture/story.md,
// "Open-world activities"): the NCPD scanner activities (hustles, reported
// crimes, gang watches, outposts, hidden stashes) and Dogtown's (its world
// encounters, its sandbox activities' bounties), each by its point-of-
// interest mappin's journal path hash, done when that mappin's phase is
// CompletedPhase. Rules only: the scripts read the pins, the plugin sets a
// pin's phase the engine's way.

#include "tandem/protocol.hpp"

#include <array>
#include <cstdint>
#include <map>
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
enum class PhaseClass : std::uint8_t { Story = 0, World = 1, Activity = 2, Gig = 3 };
inline constexpr std::array kWorldPhases{
    // Codeware's open-world phases (QuestPhaseRegistry.cpp:12-20), but its
    // minor activities.
    R"(base\open_world\city_scenes\open_world_city_scenes.questphase)",
    R"(base\open_world\community\global_phase\open_world_global_commuinity_phase.questphase)",
    R"(base\open_world\fixers\open_world_fixers.questphase)",
    R"(base\open_world\phases\city_entities\city_entities.questphase)",
    R"(base\open_world\vendors\open_world_vendors.questphase)",
    R"(base\quest\bugfixing\open_world_bugfixing.questphase)",
    // Dogtown's twins: its communities (ep1_community and its children,
    // the city's global community), its vendors, Mr. Hands' gig calls and
    // scenes (the city's fixers), its open world's fixes, and its gate
    // (read by the host's world facts, story.md "The host's world").
    R"(ep1\openworld\community\ep1_community.questphase)",
    R"(ep1\openworld\vendors\ep1_vendors.questphase)",
    R"(ep1\openworld\fixers\mr_hands\phases\mr_hands_fixers_loop.questphase)",
    R"(base\open_world\fixers\mr_hands\scenes\mr_hands_new_scenes_activators.questphase)",
    R"(ep1\openworld\bugfixing\ep1_openworld_bugfixing.questphase)",
    R"(ep1\openworld\combat_zone_gate\combat_zone_gate.questphase)",
    // V's homes: each player's own apartment interactions (the shower, the
    // bed, the coffee, the cat, the decorations; activities.md,
    // "Apartments", engine-knowledge §13.85). The four bought apartments'
    // phases are not named in the resource list: `quest trace on` logs
    // them, quest_freeze_allow adds them.
    R"(base\quest\minor_quests\mq000\phases\mq000_vs_apartment_interactions.questphase)",
    R"(base\quest\minor_quests\mq000\phases\mq000_vs_apartment_decorations.questphase)",
    R"(dlc\dlc6_apart\phases\dlc6_apart_judy_apartment.questphase)",
    // The city's open-world content that is no quest (open_world_content's
    // children naming no main, side or minor quest's journal entry, read
    // from the 2.50 archives: research story.md §13.249): Watson's prologue
    // roadblocks, the metro and its stations' communities, the radio, the
    // chats, fast travel, autodrive, the passenger seat, Delamain's taxis,
    // the car dealers (the vehicle metaquest), the autofixers' spots, the
    // glamdocs, the cats.
    R"(base\open_world\phases\prolog_roadblocks\lch_prolog_roadblocks.questphase)",
    R"(base\open_world\phases\prolog_roadblocks\kab_prolog_roadblocks.questphase)",
    R"(base\open_world\phases\prolog_roadblocks\nid_prolog_roadblocks.questphase)",
    R"(base\open_world\metro\night_city_metro_nge.questphase)",
    R"(base\open_world\metro\ue_metro\ue_metro_main.questphase)",
    R"(base\open_world\community\city_centre\corpo_plaza\community\ultimate_edition_metro_community\arasaka_tower_metro.questphase)",
    R"(base\open_world\community\city_centre\downtown\community\ultimate_edition_metro_community\downtown_metro.questphase)",
    R"(base\open_world\community\heywood\glen\community\ultimate_edition_metro_community\glen_metro.questphase)",
    R"(base\open_world\community\heywood\vista_del_rey\community\ultimate_edition_metro_community\vista_del_rey_metro.questphase)",
    R"(base\open_world\community\heywood\wellsprings\community\ultimate_edition_metro_community\well_springs_metro.questphase)",
    R"(base\open_world\community\pacifica\coastview\community\ultimate_edition_metro_community\pacifica_metro.questphase)",
    R"(base\open_world\community\santo_domingo\arroyo\community\ultimate_edition_metro_community\arroyo_metro.questphase)",
    R"(base\open_world\community\santo_domingo\rancho_coronado\community\ultimate_edition_metro_community\rancho_corronado_metro.questphase)",
    R"(base\open_world\community\watson\arasaka_waterfront\community\ultimate_edition_metro_community\arasaka_waterfront_metro.questphase)",
    R"(base\open_world\community\watson\little_china\little_china_community\ultimate_edition_metro_community\little_china_metro.questphase)",
    R"(base\open_world\community\westbrook\charter_hill\ultimate_edition_metro_community\charter_hill_metro.questphase)",
    R"(base\open_world\community\westbrook\japan_town\communities\ultimate_edition_metro_community\japan_town_metro.questphase)",
    R"(base\open_world\phases\radio\open_world_radio.questphase)",
    R"(base\open_world\phases\chats\open_world_chats.questphase)",
    R"(base\open_world\fast_travel\open_world_fast_travel.questphase)",
    R"(base\open_world\autodrive\autodrive.questphase)",
    R"(base\open_world\passenger\phases\thepassenger.questphase)",
    R"(base\open_world\delamain_taxi\phases\delamain_taxi.questphase)",
    R"(base\open_world\vendors\vehicles_metaquest\phases\vehicles_metaquest.questphase)",
    R"(base\open_world\vendors\vehicles_metaquest\phases\vehicles_metaquest_new.questphase)",
    R"(base\open_world\phases\autofixer_spots\autofixer_spots_poi.questphase)",
    R"(base\open_world\vendors\glamdocs.questphase)",
    R"(base\open_world\scenes\ue_cats\wst_ue_cats.questphase)",
};
inline constexpr std::array kActivityPhases{
    // The NCPD scanner's (hustles, reported crimes, gang watches, outposts,
    // hidden stashes: one child phase each, Codeware's
    // QuestPhaseRegistry.cpp:10).
    R"(base\open_world\minor_activities\open_world_minor_activities.questphase)",
    // Dogtown's: its sandbox activities (the airdrops, El Capitan's car
    // deliveries, its bounties and gang watches) and its world encounters.
    R"(ep1\openworld\sandbox_activities\ep1_sandbox_activities.questphase)",
    R"(ep1\openworld\world_encounters\ep1_world_encounters.questphase)",
    // The city's combat and dynamic events (gangs at it in the street, the
    // living city's passes): the twins of Dogtown's world encounters.
    R"(base\open_world\combat_events\open_world_combat_events.questphase)",
    R"(base\open_world\combat_events\ce_living_city_pass.questphase)",
    R"(base\open_world\dynamic_events\open_world_dynamic_events.questphase)",
};
inline constexpr std::array kGigPhases{
    // The fixers' gigs, Night City's and Dogtown's (Mr. Hands'): the street
    // stories, one child phase each (their journal quests are street
    // stories and contracts). A gig belongs to the world of the player who
    // plays it (quest-carryover.md, "Whose gig is it", rule (a)): ours apart
    // from the host, the host's while grouped with it.
    R"(base\open_world\street_stories\street_stories.questphase)",
    R"(ep1\openworld\street_stories\ep1_street_stories.questphase)",
};
// A resource path's class (any case, `\` or `/`): by the lists alone.
PhaseClass ClassOf(std::string_view resource);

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

// Whether a guest's own world leads where its V stands at this moment, for
// what starts there now: a side character's conversation, as the freeze
// decides its node (plugin engine/quests.cpp). LeadOf, read by the script
// each 3 s, lags a move: a guest teleported beside the host still led for
// seconds and Viktor's dialogue started for it there (pair-listen-guest,
// pair-listen-host, pair-listen-vendor, 2026-12-06). So, from the regions as
// the net thread last heard them: `leader` our group's (0: not known),
// `holds` we hold our region, `hostApart` metres from our V to the host's
// (below 0: not known). Ours only when we lead and either hold our region or
// stand at least regions::kLinkIn from the host's V (nearer, the regions
// have not caught up with a move yet: they will link us under the host).
// Unknown, the host's.
bool OwnLeadsNow(std::uint32_t leader, std::uint32_t you, bool holds, float hostApart);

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
  // Ours: marker -> its own phase from before we changed it.
  const std::map<std::uint32_t, std::uint8_t> &Ours() const { return m_ours; }
  // Ours set again after our game put them back.
  std::uint32_t Reapplied() const { return m_reapplied; }
  // Ours the player tracked when we set them done: tracked again at the
  // put-back.
  const std::set<std::uint32_t> &Untracked() const { return m_untracked; }

private:
  std::vector<Step> Release();
  Step Back(std::uint32_t marker, std::uint8_t own);

  std::vector<std::uint32_t> m_host;
  bool m_heard{};
  std::map<std::uint32_t, std::uint8_t> m_ours;
  std::set<std::uint32_t> m_untracked;
  std::uint32_t m_reapplied{};
};
} // namespace tandem::openworld
