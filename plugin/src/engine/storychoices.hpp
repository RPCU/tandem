#pragma once
// The talk choices a frozen guest's V is not offered (docs/architecture/story.md,
// "A guest's own story waits"; research docs/research/engine/story.md
// §13.251, §13.252): every choice node the guest's game runs in a scene of
// the story (a quest's or a holocall by its own category, core
// story::StoryScene) offers none, a side character's scene none of the
// options its table closes (core conversations::OfferedChoices), while the
// freeze lasts. A node already waiting when the freeze starts is covered: a
// quest's scene that waits in the world from the guest's own save (Fool on
// the Hill's talk with Viktor) was started before any freeze could refuse it,
// and a running node never reads its definition again. Through the hooked
// options pass of the running node (address library), each pass leaving
// those options out; the first pass after the freeze offers them again.
// Feature `story choices`; off, such a scene keeps its choices.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <string>

namespace tandem::plugin::engine {
// At plugin load, with the quest freeze: the options pass's hook.
bool InstallStoryChoices(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveStoryChoices(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// The first frame (CheckAccess, game thread).
bool CheckStoryChoices();
// Game thread, every few seconds on a guest: while our quests are frozen,
// the story's scenes the scene system holds are read (each once) and the
// pass leaves their options out; not frozen, given back. How many of the
// story's scenes are closed now (-1: the feature is off).
int KeepStoryChoices();
// Game thread (the freeze's end): every option offered again.
void ReopenStoryChoices();
// One line for the freeze's report.
std::string StoryChoicesReport();
} // namespace tandem::plugin::engine
