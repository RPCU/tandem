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
// places' read also counts a kind 2 entity within one of ours (hooked: the
// engine's own read first, every other entity and place as it says), and the
// cars of ours near it get their spawner's own spawn.
//
// Behind a check of the measured code (2.50): the append (whole), the forced
// places' read (whole), the reference update's clear and its list, the spawn's
// guards and the appearance handler's gate; and the classes' sizes. Any
// difference leaves the feature off (`partner riders`), logged once.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "riders.hpp"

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
// Their read (0x1403C3BDC; hooked): an entity of kind 0 or 1 within one of
// them is in range whatever its sphere and attached at once, not pooled (the
// pooling's update, 0x1403C2E0C).
constexpr std::uint32_t kInPlaces = 3607762575;
// A population entity's record (the pooling update's map +0xF8): its x, y,
// and its kind (+0x4D & 0xF); a car's riders are kind 2 (§13.231).
constexpr std::size_t kRecordX = 0x40;
constexpr std::size_t kRecordY = 0x44;
constexpr std::size_t kRecordKind = 0x4D;
constexpr std::uint8_t kRiderKind = 2;
// The occupant spawner's spawn (0x1407D939C) and its appearance handler
// (0x1407D933C), which calls it when the car turns to its full appearance.
constexpr std::uint32_t kSpawn = 3339523767;
constexpr std::uint32_t kAppearanceHandler = 3542819803;

constexpr const char *kPopulationClass = "gamePopulationSystem";
constexpr std::uint32_t kPopulationSize = 0x20D0;
constexpr const char *kSpawnerClass = "gameSimpleOccupantSlotSpawner";
constexpr std::uint32_t kSpawnerSize = 0x158;
// The population system's forced places (12 bytes each), their count at
// +0x48 of the list.
constexpr std::size_t kPlaces = 0x1C80;
constexpr std::size_t kPlaceCount = 0x48;
constexpr std::uint32_t kPlacesMax = 6;
// The occupant spawner: its riders rolled (count), rolled at all, spawned,
// and a player getting in (the riders' spawn cancelled).
constexpr std::size_t kRolledCount = 0x118;
constexpr std::size_t kRolled = 0x14C;
constexpr std::size_t kSpawned = 0x14D;
constexpr std::size_t kPlayerIn = 0x150;
constexpr std::uint32_t kMaxPlaces = 3;
constexpr std::uint64_t kPlacesKeptMs = 2000;

// The append, whole (0x35 bytes).
constexpr std::array<std::uint8_t, 0x35> kAddCode{
    0x8B, 0x41, 0x48, 0x4C, 0x8B, 0xC1, 0x83, 0xF8, 0x06, 0x75, 0x03, 0x32, 0xC0, 0xC3,
    0xFF, 0xC0, 0x89, 0x41, 0x48, 0xF3, 0x0F, 0x10, 0x42, 0x04, 0x48, 0x8D, 0x0C, 0x40,
    0x8B, 0x02, 0x41, 0x89, 0x44, 0x88, 0xF4, 0xF3, 0x41, 0x0F, 0x11, 0x44, 0x88, 0xF8,
    0x8B, 0x42, 0x08, 0x41, 0x89, 0x44, 0x88, 0xFC, 0xB0, 0x01, 0xC3};
// The read, whole (0x59 bytes): kind (+0x4D & 0xF) at most 1, then each
// place's x, y against the entity's (+0x40, +0x44) within its radius.
constexpr std::array<std::uint8_t, 0x59> kInPlacesCode{
    0x8A, 0x42, 0x4D, 0x24, 0x0F, 0x3C, 0x01, 0x77, 0x17, 0x48, 0x8D, 0x81, 0x80, 0x1C, 0x00,
    0x00, 0x8B, 0x48, 0x48, 0x4C, 0x8D, 0x04, 0x49, 0x4A, 0x8D, 0x0C, 0x80, 0x48, 0x3B, 0xC1,
    0x75, 0x03, 0x32, 0xC0, 0xC3, 0xF3, 0x0F, 0x10, 0x10, 0xF3, 0x0F, 0x5C, 0x52, 0x40, 0xF3,
    0x0F, 0x10, 0x40, 0x04, 0xF3, 0x0F, 0x5C, 0x42, 0x44, 0xF3, 0x0F, 0x10, 0x48, 0x08, 0xF3,
    0x0F, 0x59, 0xC9, 0xF3, 0x0F, 0x59, 0xD2, 0xF3, 0x0F, 0x59, 0xC0, 0xF3, 0x0F, 0x58, 0xD0,
    0x0F, 0x2F, 0xD1, 0x72, 0x06, 0x48, 0x83, 0xC0, 0x0C, 0xEB, 0xC5, 0xB0, 0x01, 0xC3};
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

using UpdateFn = void (*)(void *population);
using AddFn = bool (*)(void *list, const float *place);
using InPlacesFn = bool (*)(void *population, const std::uint8_t *record);
using SpawnFn = void (*)(void *spawner);

UpdateFn g_original = nullptr;
void *g_target = nullptr;
AddFn g_add = nullptr;
InPlacesFn g_inPlaces = nullptr;
void *g_inPlacesTarget = nullptr;
SpawnFn g_spawn = nullptr;
std::atomic<bool> g_armed{false};
// The first of the forced places that are ours (the engine's come first), as
// the last reference update left them.
std::atomic<std::uint32_t> g_firstOurs{kPlacesMax};
// Riders' checks our places answered in range (job threads; read for the log).
std::atomic<std::uint64_t> g_kept{0};
const RED4ext::CClass *g_spawnerClass = nullptr;

std::mutex g_lock;
std::array<float, 2 * kMaxPlaces> g_places{};
std::uint32_t g_placeCount = 0;
std::uint64_t g_placesAt = 0;
std::vector<RED4ext::Handle<RED4ext::ent::Entity>> g_asked; // under g_lock
std::uint64_t g_spawnedTotal = 0;                           // game thread
std::uint64_t g_addRefused = 0;                             // under g_lock

template <std::size_t N>
bool Same(const char *what, std::uintptr_t at, const std::array<std::uint8_t, N> &expected) {
  if (std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  std::string seen;
  for (std::size_t i = 0; i < N; ++i)
    seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
  log::Error("partner riders: {} differs from 2.50 (exe+0x{:X}: {})", what,
             at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)), seen);
  return false;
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
  std::uint32_t first = 0;
  std::memcpy(&first, list + kPlaceCount, sizeof first);
  g_firstOurs.store(count ? first : kPlacesMax, std::memory_order_relaxed);
  for (std::uint32_t i = 0; i < count; ++i) {
    const float place[3]{places[2 * i], places[2 * i + 1], traffic::kRiderKeep};
    if (!g_add(list, place)) {
      std::lock_guard _(g_lock);
      ++g_addRefused;
      break;
    }
  }
}

// Any thread (the pooling update's job, for each entity it weighs): the
// engine's read, then a car's rider within one of our places, as the engine
// reads a place (x, y within its radius).
bool InPlacesDetour(void *population, const std::uint8_t *record) {
  if (g_inPlaces(population, record))
    return true;
  if (!g_armed.load(std::memory_order_relaxed) || !population || !record ||
      (record[kRecordKind] & 0xF) != kRiderKind)
    return false;
  const auto *list = reinterpret_cast<const std::uint8_t *>(population) + kPlaces;
  std::uint32_t count = 0;
  std::memcpy(&count, list + kPlaceCount, sizeof count);
  if (count > kPlacesMax)
    count = kPlacesMax;
  float x = 0, y = 0;
  std::memcpy(&x, record + kRecordX, sizeof x);
  std::memcpy(&y, record + kRecordY, sizeof y);
  for (auto i = g_firstOurs.load(std::memory_order_relaxed); i < count; ++i) {
    float place[3]{};
    std::memcpy(place, list + 12 * i, sizeof place);
    const float dx = place[0] - x, dy = place[1] - y;
    if (dx * dx + dy * dy < place[2] * place[2]) {
      g_kept.fetch_add(1, std::memory_order_relaxed);
      return true;
    }
  }
  return false;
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

std::string InstallPartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = kFeature;
  const auto update = FindAddress(f, "the population system's reference update", kReferenceUpdate);
  const auto add = FindAddress(f, "the population system's forced places' append", kAddPlace);
  const auto in = FindAddress(f, "the population system's forced places' read", kInPlaces);
  const auto spawn = FindAddress(f, "the occupant spawner's spawn", kSpawn);
  const auto handler =
      FindAddress(f, "the occupant spawner's appearance handler", kAppearanceHandler);
  if (!update || !add || !in || !spawn || !handler)
    return "off (not found)";
  bool ok = Same("the reference update's start", update, kUpdateStart);
  ok = Same("the reference update's clear", update + kUpdateClearAt, kUpdateClear) && ok;
  ok = Same("the reference update's places", update + kUpdateListAt, kUpdateList) && ok;
  ok = Same("the forced places' append", add, kAddCode) && ok;
  ok = Same("the forced places' read", in, kInPlacesCode) && ok;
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
  g_inPlacesTarget = reinterpret_cast<void *>(in);
  if (!sdk->hooking->Attach(handle, g_inPlacesTarget, reinterpret_cast<void *>(&InPlacesDetour),
                            reinterpret_cast<void **>(&g_inPlaces))) {
    FeatureOff(f, "could not hook the population system's forced places' read");
    sdk->hooking->Detach(handle, g_target);
    g_target = nullptr;
    g_inPlacesTarget = nullptr;
    return "off (hook refused)";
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
            "population system keeps the bodies within {} m of each other V",
            traffic::kRiderKeep);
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
               "checks)",
               spawned, g_spawnedTotal, refused, g_kept.load(std::memory_order_relaxed));
  }
}
} // namespace tandem::plugin::engine
