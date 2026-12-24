#pragma once

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>
#include <RED4ext/Handle.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include <cstdint>

namespace tandem::plugin::engine {
// At plugin load: the idle-controller hook that spots our puppets, and the
// AttachController hook that keeps an NPC proxy's body ours.
bool InstallHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.hpp): the layouts the hook and the controller
// read, and the functions they call. Until it has passed the hook only calls
// the engine's function; on a mismatch it stays that way and no controller
// is attached.
bool CheckMovement();

// Game thread: give a puppet our movement controller. False (and logged) when
// the entity has no move component or the engine layouts don't match.
bool AttachController(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity);

// Game thread: whose movement controller is on this body now (its move
// component's one slot): 0 none, 1 ours, else the game's, 2 + its type. The
// engine drops one handed over while the slot's own has priority. 1 as well
// where nothing can be told (movement off, no move component, a failed read).
std::int32_t BodyDriver(const RED4ext::Handle<RED4ext::ent::Entity> &entity);
} // namespace tandem::plugin::engine
