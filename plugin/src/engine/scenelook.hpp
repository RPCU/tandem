#pragma once
// What the host's scene says beside its camera, for the guests who watch it
// (docs/architecture/scene-replay.md, "Sections", "Look"; research
// docs/research/engine/story.md §13.410):
//
// - its sections: the scene system tells its own listeners which section a
//   scene instance entered or left (the quest's "scene section" condition
//   is one). A listener of ours, registered for the scene playing, hears
//   them (feature `scene sections`);
// - its fades: a quest's questSetFadeInOut_NodeType, seen by the quest node
//   hook as it runs (feature `scene fades`; RTTI only).
//
// Both only queue what they hear; the story's sample (game thread) takes it.

#include <array>
#include <cstdint>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
// A section the scene `path` entered (or left), at `atUs` (net::NowUs).
struct SectionHeard {
  std::uint64_t path{};
  std::uint64_t section{}; // its CName hash
  bool entered{};
  std::uint64_t atUs{};
};
// A fade a quest began, at `atUs` (net::NowUs).
struct FadeHeard {
  bool in{};
  std::array<std::uint8_t, 4> color{}; // RGBA
  float seconds{};
  std::uint64_t atUs{};
};

// The first frame (CheckAccess, game thread).
bool CheckSceneSections();
bool CheckSceneFades();
// Game thread: hear the sections of the scene `path` (0: of none); the
// scene heard before is let go. The scene system's own registration, by
// its vtable; it is checked against 2.51's at the first one.
void FollowSceneSections(std::uint64_t path);
// Game thread: what was heard since the last call, oldest first.
std::vector<SectionHeard> TakeSceneSections();
// Any thread (the quest hook): a node is about to run.
void ObserveFade(void *node);
std::vector<FadeHeard> TakeFades();
// One line for the scene report.
std::string SceneLookReport();
} // namespace tandem::plugin::engine
