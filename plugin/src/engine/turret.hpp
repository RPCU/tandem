#pragma once
// A vehicle's own guns aimed at a remote gunner's point between shots
// (turret.cpp; research vehicles.md §13.403, measured on 2.51 offline).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include <RED4ext/Api/v1/PluginHandle.hpp>
#include <RED4ext/Api/v1/Sdk.hpp>

#include <cstdint>
#include <string>

namespace tandem::plugin::engine {
// At plugin load: the weapons' camera aim of every vehicle (its vtable's
// +0x3A8) hooked when its code is the one measured. A pass-through until a
// vehicle is given a point. For the startup line: "hooked" or "off (why)".
std::string InstallTurretAim(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
void RemoveTurretAim(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle);
// At the first frame (access.cpp): the layout the hook writes. Off on a
// mismatch, with the reason.
bool CheckTurretAim();

// Game thread. The vehicle's guns turn to this world point at each of its
// updates for the next half second (the caller says it again, ten times a
// second); false: the feature is off, not a vehicle, or no slot free.
bool AimTurret(void *vehicle, float x, float y, float z);
// The vehicle's guns back to its own aim (its driver's camera).
void StopTurret(void *vehicle);
// The vehicle updates whose aim the hook replaced, since the plugin loaded.
std::uint64_t TurretAims();
} // namespace tandem::plugin::engine
