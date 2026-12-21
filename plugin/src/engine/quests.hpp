#pragma once
// The guest's quest freeze (docs/research/coop-quests-design.md §1.3, spike
// S1; engine-knowledge.md §13.15). A hook on QuestPhaseInstance::ExecuteNode
// refuses the nodes of the guest's own story phases while it is in a session,
// queues the signals it refused, and gives them back to their phases when the
// freeze ends, so the guest's story resumes where it stopped. Open-world
// phases (communities, vendors, NCPD hustles, city scenes, fixers) keep
// running: a guest away from the host runs its own surroundings
// (coop-regions.md §1.4 point 5).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <cstdint>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
// At plugin load (tandem.ini quest_freeze = on, or scene_privacy = on):
// hook ExecuteNode. It passes every node through (reporting scene nodes to
// scenes.cpp) until SetQuestFreeze(true), which only `freeze` allows.
bool InstallQuestFreeze(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle, bool freeze);
// The phase resources (paths) that are not the story's to a frozen guest:
// the exception file's `phase` lines (exceptions.cpp), at plugin load before
// the hook, and again at the first frame when one went stale. Replaces the
// last.
// `quests`: the `phase … story` lines, a quest's phase the open world
// starts: the story's with all under it (story::OwnerBelow).
void SetFreezePhases(const std::vector<std::string> &world, const std::vector<std::string> &gigs,
                     const std::vector<std::string> &activities,
                     const std::vector<std::string> &quests);
void RemoveQuestFreeze(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.hpp). "quest nodes": the hook and the RTTI
// sizes its reads rely on (off: nothing is observed, no scene is classed).
// "quest freeze": what gives held signals back, the context's constructor
// and the root phase's ExecutePath slot (off: QuestFreezeAvailable is false,
// the guest's quests are never frozen). "quest routers": the node classes a
// router's graph may hold (story::kGatingNodes) and the graphs' fields, by
// RTTI (off: no phase is a router, what one starts waits as the story's).
// "story no return": the checkpoint class's pointOfNoReturn flag, by RTTI,
// and scnQuestNode's questNode field for the scene node hook (off:
// TakeNoReturnCheckpoint answers null, or never "a scene's").
bool CheckQuests();

// Game thread. The hook is in and the engine layouts are the measured ones.
bool QuestFreezeAvailable();
// Game thread. On: refuse story phases' nodes (true when the freeze is now
// on). Off: give the refused signals back to their phases (ExecutePath),
// in the order they came; answers how many were given back.
bool SetQuestFreeze(bool on);
// The freeze off with its held signals dropped, never given back: the trip
// home (story.md, "The host's world") loads our own save next, so none of
// them may run in the host's world first. Returns how many were dropped.
int DropQuestFreeze();
bool QuestFrozen();
// Game thread. Ownership ("Whose gig is it", quest-carryover.md): grouped
// with the host (the default) our gig phases wait like the story; apart
// they run, and the gig signals held meanwhile are given back. A gig phase
// is one under a resource of tandem.ini quest_freeze_gigs (until spike C2
// settles a better test).
void SetQuestGrouped(bool grouped);
bool QuestGrouped();
// Game thread. The same for our NCPD scanner activities (the minor
// activities phase, docs/architecture/story.md "Open-world activities"):
// grouped (another world leads where we stand, the default) they wait;
// ours leading, they run and their held signals are given back.
void SetActivitiesGrouped(bool grouped);
bool ActivitiesGrouped();
// Game thread, each sample of our V (`nowUs`: net::NowUs): the side
// characters' conversations refused only because our V was on its way
// (elsewhere::Postponed) are given back once it is back with its body and
// our world leads where it landed, or dropped.
void RetryPostponed(std::uint64_t nowUs);
// Spike C2: log every phase met (its chain of resources) and every journal
// node in it (the journal entry it names), once each.
void SetQuestTrace(bool on);
// The moment list (tandem/moments.hpp) has phase entries: note the
// resource of every phase that runs a node (and of its ancestors on the
// context's stack), whatever the role. Any thread.
void SetPhaseNotes(bool on);
// The phase resources (path hashes) that ran a node within the last
// `maxAgeMs` (a scene's node runs again and again while it plays). Any thread.
std::vector<std::uint64_t> RecentPhases(std::uint32_t maxAgeMs);
// How many signals are held now, and whether more came than could be held
// or a give-back could not run some (then the guest's own story lost some:
// its leave must reload a save; the latter is still said after the freeze's
// end, until the next freeze begins or one is dropped).
std::uint32_t QuestFreezeHeld();
bool QuestFreezeOverflowed();
// One line of counters (refused / allowed per class of phase).
std::string QuestFreezeReport();
// Game thread: the host's world nodes and prefab variants set on a guest
// (HostWorld.reds, through Codeware's ToggleNode and ToggleVariant, which
// execute a questShowWorldNode or questTogglePrefabVariant node). Between
// PassWorldToggles(true) and (false), on this thread only, a world data
// node of those two types runs whatever phase it is in; every other node is
// frozen as before. False: the node types are not found by RTTI (nothing
// passes; the guest's switches may then be refused).
bool PassWorldToggles(bool on);
// How many such nodes ran through the freeze so far.
std::uint64_t WorldTogglesPassed();
// Game thread. The gigs done apart that stand in this world (catalogue ids,
// own::ApartGigs; progression.md, "The graph position"): from now on, in or
// out of a session, the hook refuses their own phases (their scene is never
// set again). Replaces the last. `on` false: the hook is not in or its
// layouts differ (nothing is refused); `unknown`: the ids with no phase in
// the catalogue (left running); `gigs`: how many have phases refused.
struct ApartGigsSet {
  bool on{};
  std::vector<std::string> unknown;
  std::size_t gigs{};
};
ApartGigsSet SetApartGigs(const std::vector<std::string> &ids);
// One line: how many stand here, roots met, phases and nodes refused.
std::string ApartGigsReport();
// At plugin load, with the quest node hook: hook scnQuestNode's run of its
// embedded quest node (research story.md §13.405), where a scene runs its
// own nodes past ExecuteNode (§13.240), after comparing its code with 2.51's.
// Passive: it only reads a checkpoint's pointOfNoReturn flag. Not in: "story
// no return" off, with why (the phase's checkpoint is still seen).
bool InstallSceneNoReturn(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveSceneNoReturn(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// (test) Scenes' quest nodes the scene node hook saw, and whether it reads
// them (in, its field checked, "story no return" on).
std::uint64_t SceneQuestNodesSeen();
bool SceneNoReturnOn();
// Game thread, each tick: our quest system ran a checkpoint flagged
// pointOfNoReturn (questCheckpointNodeDefinition, by RTTI; research story.md
// §13.389) since the last call: the save the game loads after an ending.
// Answers where it ran ("a quest phase's": the base game's, q115; "a
// scene's": Phantom Liberty's, q307, through the scene node hook), null for
// none. "story no return" off: never.
const char *TakeNoReturnCheckpoint();
} // namespace tandem::plugin::engine
