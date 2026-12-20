#pragma once

// A vehicle's brake and reverse lamps and indicators (docs/architecture/
// traffic.md, "Lamps, horn and doors"; research vehicles.md §13.400,
// measured on 2.51 offline with tools/re, read-only).
//
// What lights them: a wheeled vehicle's drive update (hash 3222407986) turns
// the brake lamps bright when its brake input becomes non-zero and back when
// it goes to zero, by the controller's brake lamps call (1707347893), and
// keeps that input at vehicleBaseObject +0x2C0 (non-zero: bright); its
// gearbox (+0xBC8, no RTTI class) lights the reverse lamps at gear 0
// (+0x1C8, or +0x1C4 while it shifts, +0x1C8 then -1: 3572502876); the
// crowd's traffic writes its agent's turn at +0xB42 (a short: -1 left, 1
// right, 0 none) and lights that indicator by the controller's lamps call
// (1646139387) with the curve `default_alarm`, looped (2709001554). The
// script's ToggleLights reads its time, curve and loop and drops them: it
// cannot blink an indicator. Nothing of the engine's lights a copy's lamps
// (no driver, no traffic slot, no gear change): those set here hold.

#include <cstdint>

namespace RED4ext {
struct IScriptable;
}

namespace tandem::plugin::engine {
// The startup check (engine/access.cpp): the classes' sizes and the code of
// the five functions as measured; the feature "vehicle lamps" is on or off
// after it.
bool CheckLamps();

// Game thread. What `vehicle` (a vehicleBaseObject) shows now:
// proto::kTrafficBrake | kTrafficReverse | kTrafficBlinkLeft |
// kTrafficBlinkRight; -1 when the feature is off or it is not a vehicle.
std::int32_t ReadLamps(RED4ext::IScriptable *vehicle);

// Game thread. `controller` (a vehicle's vehicleController, its
// GetAccessoryController()) shows `after` where it showed `before` (the
// same bits): what changed is turned on or off as the engine does. False
// when the feature is off or it is not a vehicle controller.
bool ApplyLamps(RED4ext::IScriptable *controller, std::int32_t before, std::int32_t after);
} // namespace tandem::plugin::engine
