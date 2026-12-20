// A vehicle's brake and reverse lamps and indicators (lamps.hpp; research
// vehicles.md §13.400, measured on 2.51 offline with tools/re, read-only).
//
// Read: vehicleBaseObject +0x2C0 (the brake input the drive update keeps:
// non-zero, the brake lamps bright), +0xB42 (the traffic's turn: -1 left, 1
// right), and a wheeled vehicle's gearbox (+0xBC8) gear at +0x1C8 (-1 while
// it shifts, the gear it goes to at +0x1C4): 0 is reverse. Set: the
// controller's own calls, as the engine makes them: its brake lamps
// (1707347893: `void (controller, bool)`) and its lamps (1646139387:
// `void (controller, bool on, uint32 mask, float time, CName curve, bool
// loop)`; the traffic's indicator: time 0, `default_alarm`, looped). The
// code of each is compared with what was measured: any difference turns the
// feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "lamps.hpp"

#include "tandem/protocol.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <cstdint>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kVehicleLamps;

// Address-library hashes (2.51).
constexpr std::uint32_t kLamps = 1646139387;      // the controller's lamps on or off
constexpr std::uint32_t kBrakeLamps = 1707347893; // the controller's brake lamps
constexpr std::uint32_t kDrive = 3222407986;      // a wheeled vehicle's drive update
constexpr std::uint32_t kGear = 3572502876;       // its gearbox's gear set
constexpr std::uint32_t kUpdate = 2709001554;     // a vehicle's update (the traffic's turn)

constexpr std::uint32_t kVehicleSize = 0xBC0;
constexpr std::uint32_t kWheeledSize = 0xC10;
constexpr std::uint32_t kControllerSize = 0xD8;
constexpr std::uint32_t kBrake = 0x2C0;   // float, vehicleBaseObject
constexpr std::uint32_t kTurn = 0xB42;    // int16, vehicleBaseObject
constexpr std::uint32_t kGearbox = 0xBC8; // pointer, vehicleWheeledBaseObject
constexpr std::uint32_t kGearNow = 0x1C8; // int32, the gearbox
constexpr std::uint32_t kGearTo = 0x1C4;  // int32, the gearbox

// The engine's light types (vehicleELightType, RTTI: flags).
constexpr std::uint32_t kReverseMask = 16, kLeftMask = 4, kRightMask = 8;
// CName `default_alarm` (FNV-1a 64), the traffic's indicator curve.
constexpr std::uint64_t kAlarmCurve = 0x2F74DEF21C68AFB0ull;

using LampsFn = void (*)(void *, bool, std::uint32_t, float, std::uint64_t, bool);
using BrakeLampsFn = void (*)(void *, bool);

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex
  const char *what;
};

// Measured on 2.51.
constexpr Code kCode[] = {
    // The lamps call: its whole start, the mask in edi, the time in xmm6.
    {kLamps, 0x00,
     "48895c24084889742410574881ecb00000000fb6f20f29b424a0000000488d9198000000488bd9488d4c24200f28f"
     "3418bf8",
     "the lamps call"},
    // ...its curve and loop read from the stack: the fifth and sixth arguments.
    {kLamps, 0x45, "488b8424e00000004889442438", "the lamps call"},
    {kLamps, 0x52, "0fb68424e8000000", "the lamps call"},
    // The brake lamps call: its start, then the frozen lamps' test (+0x1F4).
    {kBrakeLamps, 0x00, "48895c24184889742420574881ec900000000fb6f2488bd9488d9198000000",
     "the brake lamps call"},
    {kBrakeLamps, 0x33, "80b8f401000000", "the brake lamps call"},
    // The drive update: mov r8,[rdi+0BC8h] the gearbox; its gears read.
    {kDrive, 0x13B, "4c8b87c80b0000", "the drive update"},
    {kDrive, 0x1B1, "418b80c8010000", "the drive update"},
    {kDrive, 0x1BC, "418b90c4010000", "the drive update"},
    // lea rsi,[rdi+2C0h]: the brake input it keeps.
    {kDrive, 0x26C, "488db7c0020000", "the drive update"},
    // The gear set: cmp [rcx+1C8h],0 (reverse now), the reverse lamps
    // (mask 16), the gears stored.
    {kGear, 0x0F, "83b9c801000000", "the gear set"},
    {kGear, 0x54, "41b810000000", "the gear set"},
    {kGear, 0x68, "8b83c801000089b3c8010000", "the gear set"},
    {kGear, 0x7F, "89bbc4010000", "the gear set"},
    // The vehicle's update: movsx eax,word [rsi+0B42h] the turn; the
    // controller (+0x528) and the turn stored; the curve `default_alarm`.
    {kUpdate, 0x3B2, "0fbf86420b0000", "the vehicle's update"},
    {kUpdate, 0x408, "488b8e28050000668986420b0000", "the vehicle's update"},
    {kUpdate, 0x479, "48bbb0af681cf2de742f", "the vehicle's update"},
};

// The drive update's call at +0x2B0 lands on the brake lamps call.
constexpr std::uint32_t kDriveCall = 0x2B0;

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// The function behind a jump stub (a lone jmp rel32).
std::uintptr_t Follow(std::uintptr_t entry) {
  for (int i = 0; i < 4 && entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9; ++i)
    entry += 5 + *reinterpret_cast<const std::int32_t *>(entry + 1);
  return entry;
}

std::uintptr_t At(std::uint32_t hash, const char *what) {
  return Follow(FindAddress(kFeature, what, hash));
}

bool CodeMatches(const Code &code) {
  const auto base = At(code.hash, code.what);
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(kFeature,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  }
  return true;
}

bool CallLands() {
  const auto drive = At(kDrive, "the drive update");
  const auto brake = At(kBrakeLamps, "the brake lamps call");
  if (!drive || !brake)
    return false;
  const auto *call = reinterpret_cast<const std::uint8_t *>(drive + kDriveCall);
  const auto target =
      drive + kDriveCall + 5 + *reinterpret_cast<const std::int32_t *>(drive + kDriveCall + 1);
  if (*call != 0xE8 || Follow(target) != brake) {
    FeatureOff(kFeature, std::format("the drive update's call at +0x{:X} is not the brake "
                                     "lamps call (2.51)",
                                     kDriveCall));
    return false;
  }
  return true;
}

bool Checked() {
  static const bool s_on = [] {
    bool ok = ClassSizeIs(kFeature, "vehicleBaseObject", kVehicleSize);
    ok = ClassSizeIs(kFeature, "vehicleWheeledBaseObject", kWheeledSize) && ok;
    ok = ClassSizeIs(kFeature, "vehicleController", kControllerSize) && ok;
    for (const auto &code : kCode)
      ok = CodeMatches(code) && ok; // every mismatch named
    ok = ok && CallLands();
    if (!ok)
      return false;
    FeatureOn(kFeature);
    log::Info("vehicle lamps: on (2.51: brake +0x{:X}, turn +0x{:X}, gearbox +0x{:X})", kBrake,
              kTurn, kGearbox);
    return true;
  }();
  return s_on;
}

bool IsA(RED4ext::IScriptable *object, const char *name) {
  auto *type = RED4ext::CRTTISystem::Get()->GetClass(name);
  return object && type && object->GetType()->IsA(type);
}
} // namespace

bool CheckLamps() { return Checked(); }

std::int32_t ReadLamps(RED4ext::IScriptable *vehicle) {
  if (!Checked() || !IsA(vehicle, "vehicleBaseObject"))
    return -1;
  const auto *base = reinterpret_cast<const std::uint8_t *>(vehicle);
  std::int32_t lamps = 0;
  if (*reinterpret_cast<const float *>(base + kBrake) != 0.f)
    lamps |= proto::kTrafficBrake;
  const auto turn = *reinterpret_cast<const std::int16_t *>(base + kTurn);
  if (turn == -1)
    lamps |= proto::kTrafficBlinkLeft;
  else if (turn == 1)
    lamps |= proto::kTrafficBlinkRight;
  if (IsA(vehicle, "vehicleWheeledBaseObject")) {
    const auto *gearbox = *reinterpret_cast<const std::uint8_t *const *>(base + kGearbox);
    if (gearbox) {
      const auto now = *reinterpret_cast<const std::int32_t *>(gearbox + kGearNow);
      const auto to = *reinterpret_cast<const std::int32_t *>(gearbox + kGearTo);
      if (now == 0 || (now == -1 && to == 0))
        lamps |= proto::kTrafficReverse;
    }
  }
  return lamps;
}

bool ApplyLamps(RED4ext::IScriptable *controller, std::int32_t before, std::int32_t after) {
  if (!Checked() || !IsA(controller, "vehicleController"))
    return false;
  static const auto lamps = reinterpret_cast<LampsFn>(At(kLamps, "the lamps call"));
  static const auto brake = reinterpret_cast<BrakeLampsFn>(At(kBrakeLamps, "the brake lamps call"));
  if (!lamps || !brake)
    return false;
  const auto changed = before ^ after;
  if (changed & proto::kTrafficBrake)
    brake(controller, (after & proto::kTrafficBrake) != 0);
  if (changed & proto::kTrafficReverse)
    lamps(controller, (after & proto::kTrafficReverse) != 0, kReverseMask, 0.f, 0, false);
  constexpr auto kBlinkers = proto::kTrafficBlinkLeft | proto::kTrafficBlinkRight;
  if (changed & kBlinkers) {
    // As the traffic turns one: both off, then the one on, blinking.
    lamps(controller, false, kLeftMask, 0.f, 0, false);
    lamps(controller, false, kRightMask, 0.f, 0, false);
    if (after & proto::kTrafficBlinkLeft)
      lamps(controller, true, kLeftMask, 0.f, kAlarmCurve, true);
    if (after & proto::kTrafficBlinkRight)
      lamps(controller, true, kRightMask, 0.f, kAlarmCurve, true);
  }
  return true;
}
} // namespace tandem::plugin::engine
