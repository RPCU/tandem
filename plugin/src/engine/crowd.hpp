#pragma once
// The crowd's own spawners, held where another game runs the street
// (docs/architecture/regions.md §6, "Deep inside"; engine facts:
// docs/research/engine/traffic-police.md §13.158, vehicles.md §13.192), and
// the crowd managers' agents, taken out only the managers' way.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <string>

namespace tandem::plugin::engine {
// At plugin load: the hook on a crowd manager's spawn (0x1427B8D50 on 2.51),
// which spawns nothing while our crowd is held; a pass-through otherwise.
// Checked against the measured code first. For the startup line.
std::string InstallCrowdSpawnHook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveCrowdSpawnHook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// The first frame (CheckAccess): whether the community system's crowd is the
// one measured on 2.51 (`crowd spawners`), and its managers' agents walk,
// cleanup and drop mark (`crowd agents`). Each off otherwise, logged once.
void CheckCrowdSpawners();
// Any thread: whether our crowd's spawners should be off (our V deep inside a
// region another game populates). Applied on the game thread's frame.
void WantCrowdSpawnersOff(bool off);
// Game thread, every frame (main.cpp): applies the wanted state, and keeps it
// against the game's own enable (a quest's crowd node) while wanted off.
void RunCrowdSpawners();
// (test: `cmd overlap`) `crowd spawners: wanted off (held by us), 2 managers,
// 0 switched off, their spawns held (12 held so far), parked off, …`.
std::string CrowdSpawnersReport();

// Game thread: an entity that is a crowd manager's agent is taken out by that
// manager (its stub marked dropped: the manager's next update despawns it the
// crowd's way), never freed behind it. 0: no manager's agent; 1: marked;
// 2: cannot tell (`crowd agents` off): the caller removes no entity the
// population system spawned.
int MarkIfCrowdAgent(void *entity);
// Any thread: `crowd agents` on (its code and the stub class's read, as
// IsVehicleParked has it, measured).
bool CrowdAgentsOn();
} // namespace tandem::plugin::engine
