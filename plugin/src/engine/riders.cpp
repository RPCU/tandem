// The riders of our crowd cars near another V (riders.hpp; engine facts
// docs/research/engine/traffic-police.md §13.217, §13.221, §13.231).
//
// A crowd car's gameSimpleOccupantSlotSpawner spawns its rolled riders when
// the car turns to its full appearance (entAppearanceStatusEvent), which the
// entity visual controller system decides from our camera alone (about 17 m);
// the riders are population entities of kind 2, which the population system
// attaches only near or in sight of our camera and otherwise keeps detached
// in its pool, even within its spheres around our V. Its forced places (x,
// y, radius: up to six, its GPS route's among them, cleared and refilled at
// each reference update) attach what lies in them, but only kinds 0 and 1.
// A car near another V and far from ours: no rider spawned, or one spawned
// earlier kept detached. So, for each other V: its place is appended to the
// forced places after each reference update (the engine's own append), the
// places' read also counts a kind 2 entity within one of ours (hooked by an
// assembly thunk that keeps every register: riders_thunk.hpp), and the cars
// of ours near it get their spawner's own spawn. While there is such a place,
// a rider already attached is held traffic::kRiderHoldMargin farther, past
// our places and past its own sphere: one at the sphere's edge was attached
// in sight and detached out of range every half second (§13.231).
//
// Game 2.51 (measured offline on its exe, traffic-police.md §13.231): the read
// (hash 3607762575), the append (1282348787) and the sphere getter (1268195789)
// are gone from the address library, inlined: the read into each of its six
// callers (seven copies, 0x142782B20 the cancelling's leaf, 0x142782D80,
// 0x1427831B0, 0x142783CC0, 0x142786F20, 0x142789F20), the append into the
// reference update (0x142781D50). No single function is left to hook, so the
// feature stays off on 2.51 (kInlinedOn251) until it is reworked for those
// sites; the 2.50 code below is kept for that work.
//
// Behind a check of the measured code (2.50): the append (whole), the forced
// places' read (whole) and each of its seven calls in the exe, the kind's
// sphere getter and the sphere test (the thunk does as they do), the reference
// update's clear and its list, the spawn's guards and the appearance
// handler's gate; and the classes' sizes. After the read's hook, its bytes
// past the five the hook took are checked unchanged. Any difference leaves
// the feature off (`partner riders`), logged once.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "riders.hpp"
#include "riders_thunk.hpp"

#include "tandem/traffic.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <windows.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <mutex>
#include <string>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kPartnerRiders;

// The population system's reference update (0x1409B6664 on 2.50): its
// spheres, then its forced places (cleared, then the GPS route's points and
// the active areas' appended).
constexpr std::uint32_t kReferenceUpdate = 4031648472;
// The forced places' append (0x1421DA910): (list, {x, y, radius}) -> false
// when full (six).
constexpr std::uint32_t kAddPlace = 1282348787;
// Their read (0x1403C3BDC): an entity of kind 0 or 1 within one of them is in
// range whatever its sphere, and attached at once, not pooled (the pooling's
// update, 0x1403C2E0C). Hooked by the assembly thunk of riders_thunk.hpp,
// never by C++: its callers keep volatile registers across the call
// (§13.231; a C++ detour crashed every game loading a save).
constexpr std::uint32_t kInPlaces = 3607762575;
// The occupant spawner's spawn (0x1407D939C) and its appearance handler
// (0x1407D933C), which calls it when the car turns to its full appearance.
constexpr std::uint32_t kSpawn = 3339523767;
constexpr std::uint32_t kAppearanceHandler = 3542819803;
// The pooling update's sphere of a record's kind (0x1403C3B84) and its test
// (0x1403C3C48): the thunk picks and reads a rider's sphere as they do.
constexpr std::uint32_t kSphereOf = 1268195789;
constexpr std::uint32_t kInSphere = 2392069372;

constexpr const char *kPopulationClass = "gamePopulationSystem";
constexpr std::uint32_t kPopulationSize = 0x20D0;
constexpr const char *kSpawnerClass = "gameSimpleOccupantSlotSpawner";
constexpr std::uint32_t kSpawnerSize = 0x158;
// The population system's forced places (12 bytes each), their count at
// +0x48 of the list.
constexpr std::size_t kPlaces = riders::kPlaces;
constexpr std::size_t kPlaceCount = riders::kPlaceCount - riders::kPlaces;
// The occupant spawner: its riders rolled (count), rolled at all, spawned,
// and a player getting in (the riders' spawn cancelled).
constexpr std::size_t kRolledCount = 0x118;
constexpr std::size_t kRolled = 0x14C;
constexpr std::size_t kSpawned = 0x14D;
constexpr std::size_t kPlayerIn = 0x150;
constexpr std::uint32_t kMaxPlaces = 3;
constexpr std::uint64_t kPlacesKeptMs = 2000;
// Game 2.51 inlined the read, the append and the sphere getter (above): the
// hooks below would find none of them.
constexpr bool kInlinedOn251 = true;

// The append, whole (0x35 bytes).
constexpr std::array<std::uint8_t, 0x35> kAddCode{
    0x8B, 0x41, 0x48, 0x4C, 0x8B, 0xC1, 0x83, 0xF8, 0x06, 0x75, 0x03, 0x32, 0xC0, 0xC3,
    0xFF, 0xC0, 0x89, 0x41, 0x48, 0xF3, 0x0F, 0x10, 0x42, 0x04, 0x48, 0x8D, 0x0C, 0x40,
    0x8B, 0x02, 0x41, 0x89, 0x44, 0x88, 0xF4, 0xF3, 0x41, 0x0F, 0x11, 0x44, 0x88, 0xF8,
    0x8B, 0x42, 0x08, 0x41, 0x89, 0x44, 0x88, 0xFC, 0xB0, 0x01, 0xC3};
// The reference update's start (hooked), its clear of the places' count
// (+0x674) and its list (+0x68C).
constexpr std::array<std::uint8_t, 13> kUpdateStart{0x48, 0x8B, 0xC4, 0x55, 0x53, 0x56, 0x57,
                                                    0x41, 0x54, 0x41, 0x56, 0x41, 0x57};
constexpr std::size_t kUpdateClearAt = 0x674;
constexpr std::array<std::uint8_t, 7> kUpdateClear{0x44, 0x89, 0xA7, 0xC8, 0x1C, 0x00, 0x00};
constexpr std::size_t kUpdateListAt = 0x68C;
constexpr std::array<std::uint8_t, 7> kUpdateList{0x48, 0x8D, 0xB7, 0x80, 0x1C, 0x00, 0x00};
// The spawn's guards: spawned (+0x10), riders rolled and no player getting
// in (+0x2D).
constexpr std::size_t kSpawnedAt = 0x10;
constexpr std::array<std::uint8_t, 7> kSpawnSpawned{0x80, 0xB9, 0x4D, 0x01, 0x00, 0x00, 0x00};
constexpr std::size_t kSpawnRolledAt = 0x2D;
constexpr std::array<std::uint8_t, 16> kSpawnRolled{0x83, 0xB9, 0x18, 0x01, 0x00, 0x00, 0x00, 0x74,
                                                    0xE6, 0x80, 0xB9, 0x50, 0x01, 0x00, 0x00, 0x00};
// The appearance handler: status 2 sets +0x14E, then the gate, then +0x14C
// asked before the spawn (+0x2D).
constexpr std::size_t kHandlerStatusAt = 0x1D;
constexpr std::array<std::uint8_t, 7> kHandlerAppearance{0x44, 0x88, 0x81, 0x4E, 0x01, 0x00, 0x00};
constexpr std::size_t kHandlerGateAt = 0x2D;
constexpr std::array<std::uint8_t, 6> kHandlerRolled{0x44, 0x38, 0x89, 0x4C, 0x01, 0x00};

// Every caller of the read in the exe (seven calls, no other reference to it:
// §13.231), each call and what takes its answer: what a kind 2 entity in one
// of our places changes is known for each. The thunk keeps every register
// whoever calls; these say the callers are the ones read.
struct CallSite {
  const char *what;
  std::uint32_t function; // address-library hash
  std::size_t at;         // the call, from the function's start
  std::array<std::uint8_t, 14> bytes;
  std::size_t size;
};
constexpr std::array<CallSite, 6> kCallSites{{
    // The pooling update (0x1403C2E0C): in place, the entity is filed to be
    // attached (+0x190).
    {"the pooling update's call",
     770118628,
     0x165,
     {0xE8, 0x66, 0x0C, 0x00, 0x00, 0x48, 0x8B, 0xCF, 0x88, 0x85, 0x78, 0x04, 0x00, 0x00},
     14},
    // Two spawn requests' priorities (0x1404F75B4, 0x1404F7638): one of
    // their inputs.
    {"a spawn priority's call",
     4174257692,
     0x55,
     {0xE8, 0xCE, 0xC5, 0xEC, 0xFF, 0x49, 0x8B, 0xCA, 0x88, 0x44, 0x24, 0x36},
     12},
    {"another spawn priority's call",
     3528596192,
     0x8B,
     {0xE8, 0x14, 0xC5, 0xEC, 0xFF, 0x48, 0x8B, 0xCB, 0x44, 0x8A, 0xD0},
     11},
    // A spawn request's class (0x1404F7D80): 3 in place.
    {"a spawn request's class call",
     326636206,
     0x34D,
     {0xE8, 0x0A, 0xBB, 0xEC, 0xFF, 0x84, 0xC0, 0x75, 0x1E},
     9},
    // The cancelling (0x1404F8394): an entity of state 2 or 3 in place is
    // not cancelled.
    {"the cancelling's first call",
     3044219385,
     0x1E,
     {0xE8, 0x25, 0xB8, 0xEC, 0xFF, 0x34, 0x01, 0x48, 0x83, 0xC4, 0x28, 0xC3},
     12},
    {"the cancelling's second call",
     3044219385,
     0x40,
     {0xE8, 0x03, 0xB8, 0xEC, 0xFF, 0x84, 0xC0, 0x75, 0x03, 0x41, 0xB1, 0x01},
     12},
}};
// The seventh, in a cold part (0x14248BC2A) of the pool's lookup
// (0x140537D4C), reached by its jump at +0x83: in place, the body is taken
// from the pool.
constexpr std::uint32_t kPoolLookup = 2217678090;
constexpr std::size_t kPoolJumpAt = 0x7C;
constexpr std::array<std::uint8_t, 13> kPoolJump{0x0F, 0x2F, 0x87, 0xBC, 0x1E, 0x00, 0x00,
                                                 0x0F, 0x82, 0x55, 0x3E, 0xF5, 0x01};
constexpr std::array<std::uint8_t, 13> kPoolCall{0xE8, 0xAD, 0x7F, 0xF3, 0xFD, 0x84, 0xC0,
                                                 0x0F, 0x85, 0x9E, 0xC1, 0x0A, 0xFE};

using UpdateFn = void (*)(void *population);
using AddFn = bool (*)(void *list, const float *place);
using SpawnFn = void (*)(void *spawner);

UpdateFn g_original = nullptr;
void *g_target = nullptr;
AddFn g_add = nullptr;
SpawnFn g_spawn = nullptr;
std::atomic<bool> g_armed{false};
const RED4ext::CClass *g_spawnerClass = nullptr;

std::mutex g_lock;
std::array<float, 2 * kMaxPlaces> g_places{};
std::uint32_t g_placeCount = 0;
std::uint64_t g_placesAt = 0;
std::vector<RED4ext::Handle<RED4ext::ent::Entity>> g_asked; // under g_lock
std::uint64_t g_spawnedTotal = 0;                           // game thread
std::uint64_t g_addRefused = 0;                             // under g_lock

template <std::size_t N> std::string Hex(std::uintptr_t at) {
  std::string seen;
  for (std::size_t i = 0; i < N; ++i)
    seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
  return seen;
}

template <std::size_t N>
bool Same(const char *what, std::uintptr_t at, const std::array<std::uint8_t, N> &expected) {
  if (std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  log::Error("partner riders: {} differs from 2.50 (exe+0x{:X}: {})", what,
             at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)), Hex<N>(at));
  return false;
}

// Where a `call rel32` (E8) or a `jcc rel32` (0F 8x) at `at`, `size` bytes,
// goes.
std::uintptr_t Rel32Target(std::uintptr_t at, std::size_t size) {
  std::int32_t rel = 0;
  std::memcpy(&rel, reinterpret_cast<const void *>(at + size - 4), sizeof rel);
  return at + size + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
}

// Each of the read's seven calls in the exe as measured, each a call of `in`.
bool CallersSame(std::uintptr_t in) {
  bool ok = true;
  for (const auto &site : kCallSites) {
    const auto function = FindAddress(kFeature, site.what, site.function);
    if (!function) {
      ok = false;
      continue;
    }
    const auto at = function + site.at;
    if (std::memcmp(reinterpret_cast<const void *>(at), site.bytes.data(), site.size) != 0 ||
        Rel32Target(at, 5) != in) {
      log::Error("partner riders: {} differs from 2.50 (exe+0x{:X}: {})", site.what,
                 at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)),
                 Hex<14>(at).substr(0, 2 * site.size));
      ok = false;
    }
  }
  const auto lookup = FindAddress(kFeature, "the pool's lookup", kPoolLookup);
  if (!lookup || !Same("the pool's lookup's jump", lookup + kPoolJumpAt, kPoolJump))
    return false;
  const auto cold = Rel32Target(lookup + kPoolJumpAt + 7, 6);
  return Same("the pool's lookup's call", cold, kPoolCall) && Rel32Target(cold, 5) == in && ok;
}

// Any thread (the population's update runs on a job): the engine's append,
// outside our lock.
void Detour(void *population) {
  g_original(population);
  if (!g_armed.load(std::memory_order_relaxed) || !population)
    return;
  std::array<float, 2 * kMaxPlaces> places{};
  std::uint32_t count = 0;
  {
    std::lock_guard _(g_lock);
    if (GetTickCount64() - g_placesAt <= kPlacesKeptMs) {
      places = g_places;
      count = g_placeCount;
    }
  }
  auto *list = reinterpret_cast<std::uint8_t *>(population) + kPlaces;
  // The engine's places come first: ours from here (none without a partner).
  std::uint32_t first = 0;
  std::memcpy(&first, list + kPlaceCount, sizeof first);
  tandem_riders_first.store(count ? first : riders::kPlacesMax, std::memory_order_relaxed);
  for (std::uint32_t i = 0; i < count; ++i) {
    const float place[3]{places[2 * i], places[2 * i + 1], traffic::kRiderKeep};
    if (!g_add(list, place)) {
      std::lock_guard _(g_lock);
      ++g_addRefused;
      break;
    }
  }
}

void *SpawnerOf(RED4ext::ent::Entity *vehicle) {
  if (!vehicle || !g_spawnerClass)
    return nullptr;
  for (const auto &component : vehicle->components)
    if (component && component->GetType() == g_spawnerClass)
      return component.GetPtr();
  return nullptr;
}
} // namespace
} // namespace tandem::plugin::engine

// The thunk's globals (riders_thunk.hpp).
extern "C" {
void *tandem_riders_resume = nullptr;
std::atomic<std::uint32_t> tandem_riders_first{tandem::plugin::engine::riders::kPlacesMax};
std::atomic<std::uint64_t> tandem_riders_kept{0};
std::atomic<std::uint64_t> tandem_riders_held{0};
float tandem_riders_margin = tandem::traffic::kRiderHoldMargin;
}

namespace tandem::plugin::engine {
std::string InstallPartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = kFeature;
  if (kInlinedOn251) {
    FeatureOff(f, "game 2.51 inlined the population system's forced places' read into its "
                  "callers (seven copies) and their append: not ported");
    return "off (not ported to 2.51: the forced places' read is inlined)";
  }
  const auto update = FindAddress(f, "the population system's reference update", kReferenceUpdate);
  const auto add = FindAddress(f, "the population system's forced places' append", kAddPlace);
  const auto in = FindAddress(f, "the population system's forced places' read", kInPlaces);
  const auto spawn = FindAddress(f, "the occupant spawner's spawn", kSpawn);
  const auto handler =
      FindAddress(f, "the occupant spawner's appearance handler", kAppearanceHandler);
  const auto sphereOf = FindAddress(f, "the population system's sphere of a kind", kSphereOf);
  const auto inSphere = FindAddress(f, "the population system's sphere test", kInSphere);
  if (!update || !add || !in || !spawn || !handler || !sphereOf || !inSphere)
    return "off (not found)";
  bool ok = Same("the reference update's start", update, kUpdateStart);
  ok = Same("the reference update's clear", update + kUpdateClearAt, kUpdateClear) && ok;
  ok = Same("the reference update's places", update + kUpdateListAt, kUpdateList) && ok;
  ok = Same("the forced places' append", add, kAddCode) && ok;
  ok = Same("the forced places' read", in, riders::kInPlacesCode) && ok;
  ok = CallersSame(in) && ok;
  ok = Same("the sphere of a kind", sphereOf, riders::kSphereOfCode) && ok;
  ok = Same("the sphere test", inSphere, riders::kInSphereCode) && ok;
  ok = Same("the spawn's spawned guard", spawn + kSpawnedAt, kSpawnSpawned) && ok;
  ok = Same("the spawn's rolled guard", spawn + kSpawnRolledAt, kSpawnRolled) && ok;
  ok =
      Same("the appearance handler's status", handler + kHandlerStatusAt, kHandlerAppearance) && ok;
  ok = Same("the appearance handler's gate", handler + kHandlerGateAt, kHandlerRolled) && ok;
  if (!ok) {
    FeatureOff(f, "the population system's forced places or the occupant spawner differ from 2.50");
    return "off (code differs from 2.50)";
  }
  g_add = reinterpret_cast<AddFn>(add);
  g_spawn = reinterpret_cast<SpawnFn>(spawn);
  g_target = reinterpret_cast<void *>(update);
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&Detour),
                            reinterpret_cast<void **>(&g_original))) {
    FeatureOff(f, "could not hook the population system's reference update");
    g_target = nullptr;
    return "off (hook refused)";
  }
  // The read: the thunk runs its first five bytes and goes on at the sixth,
  // set before the hook can send anything there.
  tandem_riders_resume = reinterpret_cast<void *>(in + riders::kResumeAt);
  // No trampoline asked: the thunk never calls one.
  void *inTarget = reinterpret_cast<void *>(in);
  if (!sdk->hooking->Attach(handle, inTarget, reinterpret_cast<void *>(&tandem_riders_in_places),
                            nullptr)) {
    FeatureOff(f, "could not hook the population system's forced places' read");
    sdk->hooking->Detach(handle, g_target);
    g_target = nullptr;
    return "off (hook refused)";
  }
  // The hook took the five bytes the thunk runs (a `jmp rel32`) and nothing
  // past them, where the thunk goes on.
  constexpr auto kRest = riders::kInPlacesCode.size() - riders::kResumeAt;
  const auto *code = reinterpret_cast<const std::uint8_t *>(in);
  if (code[0] != 0xE9 ||
      std::memcmp(code + riders::kResumeAt, riders::kInPlacesCode.data() + riders::kResumeAt,
                  kRest) != 0) {
    log::Error("partner riders: the forced places' read once hooked: exe+0x{:X}: {}",
               in - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)),
               Hex<riders::kInPlacesCode.size()>(in));
    FeatureOff(f, "the hook on the population system's forced places' read took other bytes");
    sdk->hooking->Detach(handle, inTarget);
    sdk->hooking->Detach(handle, g_target);
    g_target = nullptr;
    return "off (hook took other bytes)";
  }
  return "hooked (armed by the first frame's check)";
}

void CheckPartnerRiders() {
  // Off already, with its reason (the hash, the bytes, the hook).
  if (!g_target)
    return;
  if (!ClassSizeIs(kFeature, kPopulationClass, kPopulationSize) ||
      !ClassSizeIs(kFeature, kSpawnerClass, kSpawnerSize))
    return; // the detour stays a pass-through
  g_spawnerClass = RED4ext::CRTTISystem::Get()->GetClass(kSpawnerClass);
  if (!g_spawnerClass) {
    FeatureOff(kFeature, "no gameSimpleOccupantSlotSpawner class");
    return;
  }
  g_armed.store(true, std::memory_order_relaxed);
  FeatureOn(kFeature);
  log::Info("partner riders: on: our crowd cars near another V spawn their riders, and the "
            "population system keeps the bodies within {} m of each other V, an attached one "
            "{} m past that and past its own range",
            traffic::kRiderKeep, traffic::kRiderHoldMargin);
}

void SetPartnerPlaces(const float *xy, std::uint32_t count) {
  std::lock_guard _(g_lock);
  g_placeCount = count < kMaxPlaces ? count : kMaxPlaces;
  for (std::uint32_t i = 0; i < 2 * g_placeCount; ++i)
    g_places[i] = xy[i];
  g_placesAt = GetTickCount64();
}

bool AskRiders(const RED4ext::Handle<RED4ext::ent::Entity> &vehicle) {
  if (!vehicle || !g_armed.load(std::memory_order_relaxed))
    return false;
  std::lock_guard _(g_lock);
  if (g_asked.size() < 64)
    g_asked.push_back(vehicle);
  return true;
}

void RunRiderSpawns() {
  if (!g_armed.load(std::memory_order_relaxed))
    return;
  std::vector<RED4ext::Handle<RED4ext::ent::Entity>> now;
  std::uint64_t refused = 0;
  {
    std::lock_guard _(g_lock);
    if (g_asked.empty())
      return;
    now.swap(g_asked);
    refused = g_addRefused;
  }
  std::uint32_t spawned = 0;
  for (const auto &vehicle : now) {
    auto *spawner = reinterpret_cast<std::uint8_t *>(SpawnerOf(vehicle.GetPtr()));
    if (!spawner)
      continue;
    std::uint32_t rolled = 0;
    std::memcpy(&rolled, spawner + kRolledCount, sizeof rolled);
    // As the appearance handler asks (+0x14C), and the spawn's own guards.
    if (!spawner[kRolled] || spawner[kSpawned] || spawner[kPlayerIn] || rolled == 0)
      continue;
    g_spawn(spawner);
    ++spawned;
  }
  if (spawned) {
    g_spawnedTotal += spawned;
    log::Debug("partner riders: {} car(s) of ours near another V spawned their riders ({} in "
               "all; forced places refused full: {}; riders our places held in range: {} "
               "checks; attached riders held past their sphere: {} checks)",
               spawned, g_spawnedTotal, refused, tandem_riders_kept.load(std::memory_order_relaxed),
               tandem_riders_held.load(std::memory_order_relaxed));
  }
}
} // namespace tandem::plugin::engine
