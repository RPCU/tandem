#pragma once

// The riders of our crowd cars near another V (engine facts
// docs/research/engine/traffic-police.md §13.221, docs/architecture/traffic.md
// "Occupants"): the engine spawns a crowd car's riders near our camera only,
// and keeps bodies in our world near our V only. Another V gets both: the
// car's occupant spawner is asked to spawn them (its own spawn), and each
// other V's place is one of the population system's forced places, the
// engine's own list (its GPS route's points are there too), refilled at each
// of its reference updates (a hook appends ours), whose read also holds a
// car's riders within ours (assembly thunks, riders_thunk.hpp, §13.231).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>

#include <string>

namespace tandem::plugin::engine {
// At plugin load: the population system's reference update and its forced
// places' read, hooked (the engine's own until CheckPartnerRiders).
std::string InstallPartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At plugin unload: the hooks taken off (RED4ext frees our DLL before it
// detaches what a plugin left).
void RemovePartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.cpp): the classes measured; arms the hook.
void CheckPartnerRiders();

// The other Vs' places (at most three), from the scripts (any thread). Kept
// 2 s: a script that stops saying them (a session over) lets them go.
void SetPartnerPlaces(const float *xy, std::uint32_t count);

// The riders of a crowd car of ours, spawned by its occupant spawner when
// they are rolled, not spawned and no player is getting in. Queued (any
// thread), done on the game thread's frame (RunRiderSpawns). False: not a
// car with an occupant spawner, or the feature is off.
bool AskRiders(const RED4ext::Handle<RED4ext::ent::Entity> &vehicle);
// Game thread, every frame.
void RunRiderSpawns();
} // namespace tandem::plugin::engine
