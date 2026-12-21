// A vehicle's own guns aimed at a remote gunner's point between shots
// (turret.hpp; research vehicles.md §13.407, measured on 2.51 offline with
// tools/re and the game's archives, read-only).
//
// A vehicle's update (66721519) runs its weapons while a player drives it
// or its NPC combat is on (+0xB74, EnableNPCCombat). It first sets their
// world aim point, vehicleBaseObject +0xB34 (three floats): from the NPC
// target while an NPCShoot is pending (+0xB78, the burst's projectiles
// still to fire), else from the camera aim (vtable +0x3A8, 1882525681: the
// driver's camera, raycast). Once every weapon is in its slot (+0xB41),
// each weapon's placed component then turns toward that point within its
// limits (293940795, then its shot), and the vehicle's animgraph follows
// the weapons' orientation (the Basilisk's `turret_wide`, a car's
// `cannon_horizontal_rot`). No script call sets the point: the turn is
// hooked, and for a vehicle given a point the point is written before
// each weapon turns, whichever source set it. The camera aim was hooked
// before: it is skipped while a shot is pending, which a shot that never
// fires keeps forever (it never ran for the gunner of 2026-12-21). The
// code of each function is compared with what was measured: any
// difference leaves the hook out and the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "turret.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>

#include <array>
#include <atomic>
#include <bit>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kVehicleTurretAim;

// Address-library hashes (2.51).
constexpr std::uint32_t kTurn = 293940795;  // a weapon turned toward the aim point
constexpr std::uint32_t kUpdate = 66721519; // a vehicle's update (its weapons)

constexpr std::uint32_t kVehicleSize = 0xBC0; // vehicleBaseObject
constexpr std::uint32_t kAimPoint = 0xB34;    // three floats, vehicleBaseObject
constexpr std::uint32_t kReady = 0xB41;       // byte: every weapon in its slot
constexpr std::uint32_t kPending = 0xB78;     // uint32: an NPC burst's shots to fire

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex
  const char *what;
};

// Measured on 2.51.
constexpr Code kCode[] = {
    // A weapon's turn (vehicle, the weapon's object, the weapon): its start
    // (hooked), the vehicle kept from rcx, its reads of the point.
    {kTurn, 0x00, "488bc448895808488970104889781855488d68a14881ecd0000000", "a weapon's turn"},
    {kTurn, 0x2E, "488bd9", "a weapon's turn"},
    {kTurn, 0x65, "f3440f1081340b0000", "a weapon's turn"},
    {kTurn, 0x72, "f30f10b9380b0000", "a weapon's turn"},
    {kTurn, 0x7A, "f30f10b13c0b0000", "a weapon's turn"},
    // The vehicle's update: its NPC combat read, its pending shots' read,
    // the camera aim called through the vtable, its weapons' readiness test
    // (TurretState reads the last two fields).
    {kUpdate, 0xEF, "8b86740b0000", "the vehicle's update"},
    {kUpdate, 0x123, "8b86780b0000", "the vehicle's update"},
    {kUpdate, 0x175, "ff90a8030000", "the vehicle's update"},
    {kUpdate, 0x17B, "4038ae410b0000", "the vehicle's update"},
};

using TurnFn = void (*)(void *, void *, void *);
TurnFn g_original = nullptr;
void *g_target = nullptr;
std::atomic<bool> g_on{false};
std::atomic<std::uint64_t> g_aims{0};

// A vehicle given a point: its address (compared, never read through), the
// point's floats as bits, and until when (ms on the steady clock). Fixed
// slots: the hook reads them on whatever thread updates the vehicle.
struct Slot {
  std::atomic<void *> vehicle{nullptr};
  std::atomic<std::uint32_t> x{0}, y{0}, z{0};
  std::atomic<std::int64_t> until{0};
};
constexpr std::size_t kSlots = 8;
std::array<Slot, kSlots> g_slots;
std::atomic<std::uint32_t> g_used{0};
constexpr std::int64_t kHoldMs = 500;

std::int64_t NowMs() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

// Our point over the vehicle's, when it was given one. No lock, no
// allocation, no log.
void PutPoint(void *vehicle) {
  if (!vehicle || g_used.load(std::memory_order_relaxed) == 0)
    return;
  for (auto &slot : g_slots) {
    if (slot.vehicle.load(std::memory_order_acquire) != vehicle)
      continue;
    if (slot.until.load(std::memory_order_relaxed) < NowMs())
      return;
    auto *point = reinterpret_cast<float *>(static_cast<std::uint8_t *>(vehicle) + kAimPoint);
    point[0] = std::bit_cast<float>(slot.x.load(std::memory_order_relaxed));
    point[1] = std::bit_cast<float>(slot.y.load(std::memory_order_relaxed));
    point[2] = std::bit_cast<float>(slot.z.load(std::memory_order_relaxed));
    g_aims.fetch_add(1, std::memory_order_relaxed);
    return;
  }
}

// On the thread that updates the vehicle, for each of its weapons: our
// point first, then the engine's turn toward it.
void TurnDetour(void *vehicle, void *object, void *weapon) {
  PutPoint(vehicle);
  g_original(vehicle, object, weapon);
}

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

bool IsVehicle(void *object) {
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("vehicleBaseObject");
  auto *scriptable = static_cast<RED4ext::IScriptable *>(object);
  return scriptable && type && scriptable->GetType()->IsA(type);
}
} // namespace

std::string InstallTurretAim(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  if (!ok)
    return "off (code differs from 2.51)";
  g_target = reinterpret_cast<void *>(At(kTurn, "a weapon's turn"));
  if (!g_target || !sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&TurnDetour),
                                         reinterpret_cast<void **>(&g_original))) {
    g_target = nullptr;
    FeatureOff(kFeature, "could not hook a weapon's turn");
    return "off (hook refused)";
  }
  return "hooked (a pass-through until a remote gunner aims)";
}

void RemoveTurretAim(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_on.store(false);
  g_used.store(0);
  if (!g_target)
    return;
  sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
  if (const auto n = g_aims.load())
    log::Info("vehicle turret aim: {} weapon turns aimed for a gunner this run", n);
}

bool CheckTurretAim() {
  static const bool s_on = [] {
    if (!g_target) {
      FeatureOff(kFeature, "a weapon's turn is not hooked");
      return false;
    }
    if (!ClassSizeIs(kFeature, "vehicleBaseObject", kVehicleSize))
      return false;
    FeatureOn(kFeature);
    g_on.store(true);
    log::Info("vehicle turret aim: on (2.51: the aim point at +0x{:X})", kAimPoint);
    return true;
  }();
  return s_on;
}

bool AimTurret(void *vehicle, float x, float y, float z) {
  if (!g_on.load() || !IsVehicle(vehicle))
    return false;
  const auto now = NowMs();
  Slot *free = nullptr;
  for (auto &slot : g_slots) {
    void *held = slot.vehicle.load(std::memory_order_relaxed);
    if (held == vehicle) {
      free = &slot;
      break;
    }
    if (!free && (!held || slot.until.load(std::memory_order_relaxed) < now))
      free = &slot;
  }
  if (!free)
    return false;
  // Another vehicle's slot is emptied first, then the point written, then
  // whose it is: the hook never reads a point that is not its vehicle's.
  if (void *held = free->vehicle.load(); held != vehicle && held != nullptr) {
    free->vehicle.store(nullptr, std::memory_order_release);
    g_used.fetch_sub(1, std::memory_order_relaxed);
  }
  free->x.store(std::bit_cast<std::uint32_t>(x), std::memory_order_relaxed);
  free->y.store(std::bit_cast<std::uint32_t>(y), std::memory_order_relaxed);
  free->z.store(std::bit_cast<std::uint32_t>(z), std::memory_order_relaxed);
  free->until.store(now + kHoldMs, std::memory_order_relaxed);
  if (free->vehicle.exchange(vehicle, std::memory_order_release) == nullptr)
    g_used.fetch_add(1, std::memory_order_relaxed);
  return true;
}

void StopTurret(void *vehicle) {
  for (auto &slot : g_slots) {
    void *expected = vehicle;
    if (vehicle && slot.vehicle.compare_exchange_strong(expected, nullptr))
      g_used.fetch_sub(1, std::memory_order_relaxed);
  }
}

std::uint64_t TurretAims() { return g_aims.load(std::memory_order_relaxed); }

std::int32_t TurretState(void *vehicle) {
  if (!g_on.load() || !IsVehicle(vehicle))
    return -1;
  const auto *base = static_cast<const std::uint8_t *>(vehicle);
  std::uint32_t pending = 0;
  std::memcpy(&pending, base + kPending, sizeof pending);
  return (base[kReady] != 0 ? 1 : 0) | (pending != 0 ? 2 : 0);
}
} // namespace tandem::plugin::engine
