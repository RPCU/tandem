#pragma once
// The story's talk choices closed on a frozen guest (docs/architecture/story.md,
// "A guest's own story waits"; research docs/research/engine/story.md
// §13.251): every scene the guest's scene system holds that is a quest's or a
// holocall by its own category (core story::StoryScene) has its talk choices'
// conditions (scnChoiceNodeOption.questCondition) set to one never true, the
// game's own way to close an option, while the freeze lasts; given back as
// it ends. A quest's scene that waits in the world from the guest's own save
// (Fool on the Hill's talk with Viktor) was started before any freeze could
// refuse it: this is what keeps its choice from our V. Feature `story
// choices` (the scene system's list of its scene resources, measured on
// 2.50; RTTI layouts); off, such a scene keeps its choices.

#include <string>

namespace tandem::plugin::engine {
// The first frame (CheckAccess, game thread).
bool CheckStoryChoices();
// Game thread, every few seconds on a guest: while our quests are frozen,
// the story's scenes the scene system holds get their talk choices closed
// (each resource once); not frozen, given back. How many scenes are closed
// now (-1: the feature is off).
int KeepStoryChoices();
// Game thread (the freeze's end): every closed choice given back, the
// scenes let go.
void ReopenStoryChoices();
// One line for the freeze's report.
std::string StoryChoicesReport();
} // namespace tandem::plugin::engine
