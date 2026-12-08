#pragma once
// The kinematic force guard: PhysX's own API check on a force, put back
// (forceguard.cpp, docs/research/engine/vehicles.md §13.237).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <string>

namespace tandem::plugin::engine {
// At plugin load, on every platform: PhysX3_x64.dll's NpRigidDynamic
// addForce, addTorque, clearForce and clearTorque hooked, each dropping the
// call on a kinematic body as PhysX's checked build does. Only installed when
// the DLL's vtable and the four methods are 2.51's (2.50's), byte for byte. For the
// startup line: "on" or "off (why)".
std::string InstallForceGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// Game thread, every frame: the calls dropped, said when they changed and at
// most every 600 frames (`kinematic force guard: N forces, M impulses …`).
void ReportForceGuard();
void RemoveForceGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
} // namespace tandem::plugin::engine
