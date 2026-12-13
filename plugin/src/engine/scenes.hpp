#pragma once
// Which scene a game is playing, and whether it is private (romance,
// intimate, one-to-one chats, minor side scenes): docs/research/
// coop-quests-design.md §2.12, engine-knowledge.md §13.23.
//
// The quest hook (quests.cpp) reports every scene node it sees run; the game
// thread reads the scene resource the scene system has loaded for it (its
// category tag and its actors) and classifies it.

#include <cstdint>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
enum class SceneClass : std::int32_t {
  None = 0,      // no scene node seen lately, or its resource is not loaded
  Important = 1, // main and side quest scenes: everyone may watch
  Minor = 2,     // chats, open-world and minor one-to-one scenes: listened in
                 // by the players near (scene-replay.md §14)
  Romance = 3,   // a one-to-one scene with a romance partner (or a joytoy): private
  Marked = 4,    // listed private (the exception file's `scene … private`): private
};

struct ScenePrivacy {
  std::vector<std::string> actors;   // romance partners, by scene actor name
  std::vector<std::string> privates; // scene resource paths always private
  std::vector<std::string> publics;  // and never
};

// Plugin load, and again at the first frame when an exception entry went
// stale (game thread; exceptions.cpp): replaces the last.
void SetScenePrivacy(const ScenePrivacy &privacy);
// The first frame (CheckAccess, game thread): the scene classes' RTTI and
// the loader's load by path (feature `scene privacy`).
bool CheckScenePrivacy();
// Any thread (the quest hook): a node is about to run (never one the
// freeze refuses: it is no scene our V is in).
void ObserveSceneNode(void *node);
// Any thread (the quest hook): a scene node's scene, its resource path hash
// (0: not a scene node, unreadable, or the layout is not known yet).
std::uint64_t SceneFileOf(void *node);
// Game thread: the scene whose node ran within the last `maxAgeMs`.
SceneClass ClassifyRecentScene(std::uint32_t maxAgeMs, std::string &why);
std::uint64_t RecentScenePath();
// Game thread (tests): a scene started outside its quest (scene_test's
// story scene play) is classified as if its node ran, until it is over (0).
void NoteTestScene(std::uint64_t path);
// Any thread: the same, only if its node ran within the last `maxAgeMs` (0:
// none plays). The engine wakes a scene's node again and again while it plays.
std::uint64_t ScenePlaying(std::uint32_t maxAgeMs);
} // namespace tandem::plugin::engine
