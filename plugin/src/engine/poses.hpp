#pragma once

// What a workspot or a scene authors for V's body, read from the resource
// itself (docs/architecture/fpp-poses.md; research engine/story.md §13.183):
// the rigs a workspot's final anim sets are for, the anim sets a scene's
// player actors play, the rig an anim set is for. Fields by RTTI name
// (their offsets from the running game's RTTI, never by hand); a class or
// property the game does not have turns the feature off (`pose data`), and
// every read is guarded: a reading that fails is "unread", never
// "authored". Game thread, on resources the caller holds (a loaded token).

#include <cstdint>
#include <optional>
#include <vector>

namespace tandem::plugin::engine {
// The startup check (CheckAccess): every class and property below is found.
void CheckPoseData();

// workWorkspotResource: workspotTree -> finalAnimsets[].rig (an anim set
// for a rig is an animation of it; the tree's own workspotRig is not).
// nullopt: not a workspot, or unreadable.
std::optional<std::vector<std::uint64_t>> WorkspotRigs(const void *resource);

// scnSceneResource: each player actor's bodyCinematicAnimSets, as the anim
// set paths in resouresReferences.cinematicAnimSets they index. nullopt: not
// a scene, or unreadable.
std::optional<std::vector<std::uint64_t>> SceneBodySets(const void *resource);

// animAnimSet.rig. nullopt: not an anim set, or unreadable.
std::optional<std::uint64_t> AnimSetRig(const void *resource);
} // namespace tandem::plugin::engine
