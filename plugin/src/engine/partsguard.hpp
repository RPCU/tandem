#pragma once
// The guard of a body with more parts than the engine has room for: as parts
// are put on an entity, those that hang from no other are gathered in a list
// of 192 on the stack, with no check, and the game dies at the next ones
// (research appearance.md §13.533; our V changing a glamdoc's style with its
// gorilla arms drawn, 2026-12-27). Whatever the role: solo too.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include <string>

namespace tandem::plugin::engine {
// At plugin load, every platform. On at once. For the startup line: "on" or
// "off (why)".
std::string InstallPartsGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemovePartsGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// (tests) The most loose parts a stretch has, 0: core's own again. Shorter,
// every body goes in several.
void TestStretch(int most);
// (tests) How many parts of this body the engine would gather; their names,
// each once with how often, " " between. -1 and "" while the guard is off (the
// layout is not known). Game thread.
int LooseParts(const RED4ext::ent::Entity *entity);
std::string LoosePartNames(const RED4ext::ent::Entity *entity);
} // namespace tandem::plugin::engine
