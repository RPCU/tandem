#pragma once
// Which of a look's variants a body is drawn in. In the game's appearance
// files a look may have children (`caribbean_29_1`, `_2`… of `caribbean_29`:
// the same person in other colours or clothes). As a body is built the engine
// rolls one of them, or the look itself, and the entity goes on answering the
// look: a partner's copy, built by that name, was another of the family
// (research appearance.md §13.530; a walker in orange on one screen, in grey on
// the other, 2026-12-27).
//
// Two hooks, on the function that builds the appearance and on the roll it
// calls. The request it works from has a field for the variant (the engine's
// own: a body streamed back in keeps its one): filled in for a copy whose owner
// said its variant, before anything is built. The engine looks the name up among
// that look's own children: any other is as none, and it rolls.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At load: the hook, behind a check of the code it stands on. What came of it,
// for the log.
std::string InstallLookVariants(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveLookVariants(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.hpp): the feature "look variants". Off: a copy
// rolls its own.
void CheckLookVariants();

// The variant (a CName's hash) this entity was built in, the look's own name when
// it is drawn as itself; 0: not known. Any thread.
std::uint64_t VariantOf(std::uint64_t entity);
// A copy just asked for under this id is to be built in `variant` (0: as the
// engine likes). Any thread.
void WantVariant(std::uint64_t entity, std::uint64_t variant);
// Log counters since the last report: bodies built, copies asked in their
// owner's variant, those the engine built in another.
void LookVariantsReport();
} // namespace tandem::plugin::engine
