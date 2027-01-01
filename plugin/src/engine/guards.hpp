#pragma once
// Guards around engine crashes that are not ours to fix: see guards.cpp.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At plugin load, under Wine (Proton) only: the transform update's guard
// against an expired entity (docs/research/engine/re.md §13.98). Its state
// for the startup line: "on", or "off (why)", the reason also logged.
std::string InstallCrashGuards(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At plugin load, on every platform: the guard of a dismemberment component
// told of its entity's mask change after its own detach (re.md §13.142).
// Only installed when the function's start is the one measured on 2.51; it
// passes through until CheckDismembermentGuard (CheckAccess, the first
// frame) has found the class's size. For the startup line: "hooked (…)" or
// "off (why)".
std::string InstallDismembermentGuard(const RED4ext::v1::Sdk *sdk,
                                      RED4ext::v1::PluginHandle handle);
void CheckDismembermentGuard();
// At plugin load, on every platform: the guard of the SlideToSimple move
// controller handed an entity that is not a puppet (engine/npcs.md
// §13.154). A pass-through until CheckSlideGuard (the first frame) has
// gamePuppet's class. For the startup line: "hooked (…)" or "off (why)".
std::string InstallSlideGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void CheckSlideGuard();
// At plugin load, on every platform: the guard of a vehicle's teleport while
// its physics object lacks the part the physics state's setter reads
// (puppets.md §13.198). A pass-through until CheckVehicleTeleportGuard (the
// first frame) has found vehicleBaseObject's size. For the startup line:
// "hooked (…)" or "off (why)".
std::string InstallVehicleTeleportGuard(const RED4ext::v1::Sdk *sdk,
                                        RED4ext::v1::PluginHandle handle);
void CheckVehicleTeleportGuard();
// At plugin load, on every platform: the guard of V's vehicle camera placed
// for a vehicle that is no more (vehicles.md §13.474). On at once. For the
// startup line: "on" or "off (why)".
std::string InstallVehicleCameraGuard(const RED4ext::v1::Sdk *sdk,
                                      RED4ext::v1::PluginHandle handle);
// At plugin load, on every platform: the guard of an attached entity's
// transform marked changed while its root component has no owner
// (vehicles.md §13.651). On at once. For the startup line: "on" or "off (why)".
std::string InstallRootOwnerGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At plugin load, on every platform: the guard of the player's control
// reaching the targeting system before its world attach made the helper it
// hands the player to (re.md §13.244): kept, then made after the attach.
// On at once. For the startup line: "on" or "off (why)".
std::string InstallTargetingGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At plugin load, on every platform: V's own target tracker keeps counting who
// hunts it through a death in a session (stealth.md §13.527). For the startup
// line: "on (…)" or "off (why)".
std::string InstallHunterCount(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// Game thread: from now on, the V whose count a death leaves alone (its entity
// id; 0: none, the engine's own way). Whether it is kept.
bool KeepHunterCount(std::uint64_t entity);
// At plugin load, on every platform: V's own shots and blows find another V's
// body while friendly fire is on, which the engine leaves out as a friend's
// (combat.md §13.562). For the startup line: "on (…)" or "off (why)".
std::string InstallPartnerHits(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// The first frame: whether the entity scene's request is 2.51's (engine/
// vehicles.md §13.157); then DisposeAllowed: false while the scene runs its
// async detach phase or the entity is not attached with nothing pending
// (the script retries on a later tick); `attachedOnly` false: a detached
// entity too (a hide: its detach request is then a no-op). Game thread.
void CheckDisposeGate();
bool DisposeAllowed(void *entity, bool attachedOnly = true);
// Whether the entity's scene runs its async detach phase now, as the gate
// reads it. False while the gate is off (nothing read). Game thread.
bool SceneDetaching(void *entity);
// Whether the gate is on (its check passed). Any thread.
bool DisposeGateOn();
// Whether an entity is out of its scene now (its status +0x156 not 4:
// pooled, streamed out, not attached yet), as the dispose gate reads it.
// False while the gate is off (nothing read). Game thread.
bool EntityDetached(void *entity);
// Game thread: an entity the population system spawned is removed by it (1),
// or left alone (2: also whenever `mayRemove` is false, the caller not knowing
// whether a crowd manager still has it, crowd.hpp); 0: not one of its own
// (the caller disposes of it).
int RemoveIfStubbed(void *entity, bool mayRemove = true);
// The class the population system's stub of an entity holds (its state's
// +0xB8, a CName's hash): `<CROWD_VEHICLE>` for a car the crowd's traffic
// spawned, kept after it lost its traffic slot (vehicles.md §13.345). 0: no
// stub, or the stub path off. Any thread the scripts run on (as the game's
// own IsVehicleParked reads it).
std::uint64_t StubClassOf(void *entity);
// Game thread, every frame (main.cpp): the disposals the scripts asked for
// (wheels_natives.cpp), a few a frame.
void RunDisposals();
// Game thread, every frame: what the guards skipped on job threads, said
// when it changed and at most every 600 frames
// (`dismemberment guard: N detached notifications skipped`).
void ReportCrashGuards();
void RemoveCrashGuards(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
} // namespace tandem::plugin::engine
