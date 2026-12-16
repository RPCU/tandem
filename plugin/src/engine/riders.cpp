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
// forced places after each reference update (as the engine appends one), the
// places' read also counts a kind 2 entity within one of ours (each copy of
// the read hooked by an assembly thunk that keeps every register:
// riders_thunk.hpp), and the cars of ours near it get their spawner's own
// spawn. While there is such a place, a rider already attached is held
// traffic::kRiderHoldMargin farther, past our places and past its own
// sphere: one at the sphere's edge was attached in sight and detached out of
// range every half second (§13.231).
//
// Measured on 2.51 (offline, its exe; §13.231). On 2.50 the read was one leaf
// function (0x1403C3BDC, hash 3607762575) with seven calls, and the append
// one too (1282348787): 2.51 inlined the read into its six callers (seven
// copies) and the append into the reference update. Each copy's kind test is
// hooked where it is (kSiteCode below).
//
// Behind a check of the measured code: each copy's code from its kind test
// through its walk of the places and the branches to its "in place" and "not
// in place" code (by digest; the offsets of where the thunks go on follow
// from it), the reference update's start, its clear of the places' count and
// its own append (the list's layout), the sphere test (the thunk does as it
// does), the spawn's guards and the appearance handler's gate; and the
// classes' sizes. After each copy's hook, its bytes past those the hook took
// are checked unchanged. Any difference leaves the feature off (`partner
// riders`), logged once.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "guards.hpp"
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

// The population system's reference update (0x142781D50 on 2.51; 2.50:
// 0x1409B6664): its spheres, then its forced places (cleared, then the GPS
// route's points and the active areas' appended, inline).
constexpr std::uint32_t kReferenceUpdate = 4031648472;
// The occupant spawner's spawn (0x14273ECB0 on 2.51) and its appearance
// handler (0x14273E3D0), which calls it when the car turns to its full
// appearance.
constexpr std::uint32_t kSpawn = 3339523767;
constexpr std::uint32_t kAppearanceHandler = 3542819803;
// The pooling update's sphere test (0x142793F30 on 2.51): the thunk reads a
// rider's sphere as it does.
constexpr std::uint32_t kInSphere = 2392069372;

constexpr const char *kPopulationClass = "gamePopulationSystem";
constexpr std::uint32_t kPopulationSize = 0x20D0;
constexpr const char *kSpawnerClass = "gameSimpleOccupantSlotSpawner";
constexpr std::uint32_t kSpawnerSize = 0x158;
// The population system's forced places (12 bytes each), their count.
constexpr std::size_t kPlaces = riders::kPlaces;
constexpr std::size_t kPlaceCount = riders::kPlaceCount;
// The occupant spawner: its riders rolled (count), rolled at all, spawned,
// and a player getting in (the riders' spawn cancelled).
constexpr std::size_t kRolledCount = 0x118;
constexpr std::size_t kRolled = 0x14C;
constexpr std::size_t kSpawned = 0x14D;
constexpr std::size_t kPlayerIn = 0x150;
constexpr std::uint32_t kMaxPlaces = 3;
constexpr std::uint64_t kPlacesKeptMs = 2000;

// The reference update's start (hooked), its clear of the places' count
// (+0x7DB on 2.51; 2.50: +0x674) and its own append (+0x9B4: the count, at
// most 6, then x, y, radius at +0x1C74 + 12 * the new count, i.e. the list
// at +0x1C80).
constexpr std::array<std::uint8_t, 13> kUpdateStart{0x40, 0x55, 0x53, 0x56, 0x57, 0x41, 0x54,
                                                    0x41, 0x55, 0x41, 0x56, 0x41, 0x57};
constexpr std::size_t kUpdateClearAt = 0x7DB;
constexpr std::array<std::uint8_t, 10> kUpdateClear{0xC7, 0x83, 0xC8, 0x1C, 0x00,
                                                    0x00, 0x00, 0x00, 0x00, 0x00};
constexpr std::size_t kUpdateAppendAt = 0x9B4;
constexpr std::array<std::uint8_t, 0x3F> kUpdateAppend{
    0x8B, 0x93, 0xC8, 0x1C, 0x00, 0x00, 0x83, 0xFA, 0x06, 0x74, 0x39, 0xFF, 0xC2, 0x89, 0x93, 0xC8,
    0x1C, 0x00, 0x00, 0xF3, 0x0F, 0x10, 0x40, 0x04, 0x4C, 0x8D, 0x14, 0x52, 0x8B, 0x10, 0xF3, 0x42,
    0x0F, 0x11, 0x84, 0x93, 0x78, 0x1C, 0x00, 0x00, 0x42, 0x89, 0x94, 0x93, 0x74, 0x1C, 0x00, 0x00,
    0x8B, 0x50, 0x08, 0x48, 0x83, 0xC0, 0x0C, 0x42, 0x89, 0x94, 0x93, 0x7C, 0x1C, 0x00, 0x00};
// The spawn's guards: spawned (+0x06), riders rolled and no player getting
// in (+0x16) (2.50: +0x10, +0x2D).
constexpr std::size_t kSpawnedAt = 0x06;
constexpr std::array<std::uint8_t, 7> kSpawnSpawned{0x80, 0xB9, 0x4D, 0x01, 0x00, 0x00, 0x00};
constexpr std::size_t kSpawnRolledAt = 0x16;
constexpr std::array<std::uint8_t, 20> kSpawnRolled{0x83, 0xB9, 0x18, 0x01, 0x00, 0x00, 0x00,
                                                    0x0F, 0x84, 0x7D, 0x02, 0x00, 0x00, 0x80,
                                                    0xB9, 0x50, 0x01, 0x00, 0x00, 0x00};
// The appearance handler: status 2 sets +0x14E (+0x16), then the gate asks
// +0x14C and jumps to the spawn (+0x98; 2.50: +0x1D, +0x2D).
constexpr std::size_t kHandlerStatusAt = 0x16;
constexpr std::array<std::uint8_t, 11> kHandlerAppearance{0x83, 0xF9, 0x01, 0x75, 0x0F, 0x88,
                                                          0x8B, 0x4E, 0x01, 0x00, 0x00};
constexpr std::size_t kHandlerGateAt = 0x98;
constexpr std::array<std::uint8_t, 18> kHandlerRolled{0x80, 0xBB, 0x4C, 0x01, 0x00, 0x00,
                                                      0x00, 0x74, 0x0D, 0x48, 0x8B, 0xCB,
                                                      0x48, 0x83, 0xC4, 0x20, 0x5B, 0xE9};
// The sphere test: another shape (+0x384) jumps away; the sphere (+0x7E): x,
// y, z, radius, `<=` (2.50: the same sphere code, after its shape test).
constexpr std::array<std::uint8_t, 9> kInSphereShape{0x80, 0xB9, 0x84, 0x03, 0x00,
                                                     0x00, 0x00, 0x74, 0x75};
constexpr std::size_t kInSphereAt = 0x7E;
constexpr std::array<std::uint8_t, 0x3E> kInSphereCode{
    0xF3, 0x0F, 0x10, 0x11, 0xF3, 0x0F, 0x10, 0x59, 0x08, 0xF3, 0x0F, 0x10, 0x41, 0x04, 0xF3, 0x0F,
    0x10, 0x69, 0x0C, 0xF3, 0x0F, 0x5C, 0x12, 0xF3, 0x0F, 0x5C, 0x5A, 0x08, 0xF3, 0x0F, 0x5C, 0x42,
    0x04, 0x0F, 0x28, 0xE2, 0x0F, 0x14, 0xDD, 0x0F, 0x14, 0xE0, 0xF3, 0x0F, 0x59, 0xED, 0x0F, 0x16,
    0xE3, 0x66, 0x0F, 0x3A, 0x40, 0xE4, 0x7F, 0x0F, 0x2F, 0xEC, 0x0F, 0x93, 0xC0, 0xC3};

// Each copy of the read (riders::Site order), measured on 2.51: its
// function, its kind test (the hook's place; `taken`, the whole instructions
// the hook's jump takes), the code checked by its length and FNV-1a 64 (from
// the kind test through the walk of the places and its branches out, the
// walk's "in place" code too; no relocation in any), and where the thunk
// goes on (riders::Target), all from the function's start. What each copy's
// answer does (§13.231): the pooling update files an entity in place to be
// attached; the pool's lookup takes its body from the pool; the cancelling
// keeps its spawn request; a request's class is 3; the priorities take it in.
struct Site {
  std::uint32_t function;
  std::size_t at;
  std::size_t taken;
  std::size_t from, to;
  std::uint64_t digest;
  std::array<std::size_t, riders::kTargets> targets;
};
constexpr std::array<Site, riders::kSites> kSiteCode{{
    // 0x142782D80: `cmp bl, 2; jae` at +0x9D; the walk at +0xA2, not in place
    // +0xF4, in place +0x158.
    {4174257692, 0x9D, 5, 0x9D, 0x15C, 0x0437ca48279413a6, {0xA2, 0xF4, 0x158, 0xF4}},
    // 0x142789F20: `cmp r10b, 2; jb` (its walk, +0x292) at +0x1AE in a part
    // of its own (0x14278A00A); not in place +0x1B8, in place +0x32F.
    {3528596192, 0x1AE, 10, 0x1AE, 0x334, 0x796492073dc65603, {0x292, 0x1B8, 0x32F, 0x1B8}},
    // 0x1427831B0: `movzx eax, [r8+0x4D]; and al, 0xF; cmp al, 1; ja` at
    // +0x940 (part 0x142783AEC); not in place +0x9A6, in place +0x9C5.
    {326636206, 0x940, 5, 0x940, 0x9C9, 0xd453e43cbcf5209c, {0x947, 0x947, 0x9C5, 0x9A6}},
    // 0x142783CC0: the same at +0x15E (part 0x142783D6E); not in place
    // +0x1C8, in place +0x2E7.
    {2217678090, 0x15E, 5, 0x15E, 0x1D7, 0x64f4de6d46c84942, {0x165, 0x165, 0x2E7, 0x1C8}},
    // 0x142786F20: `cmp r9b, 2; jb` (its walk, +0x4AB) at +0x391 (part
    // 0x1427871ED); not in place +0x39B, in place +0x553.
    {770118628, 0x391, 10, 0x391, 0x558, 0x54ae8dd8a7880944, {0x4AB, 0x39B, 0x553, 0x39B}},
    // 0x142782B20, the cancelling's test (a leaf): state 2, `movzx eax, [rdx+0x4D]; and al,
    // 0xF` at +0xB7, then `cmp al, 2; jae`; cancel +0x124, keep (in place)
    // +0x127. The whole leaf checked.
    {3044219385, 0xB7, 6, 0, 0x12A, 0x04c7df0b7982d844, {0xBD, 0xBD, 0x127, 0x124}},
    // The same leaf, state 3: at +0x40, then `cmp al, r8b; ja`.
    {3044219385, 0x40, 6, 0, 0x12A, 0x04c7df0b7982d844, {0x46, 0x46, 0x127, 0x124}},
}};
using ThunkFn = void (*)();
const std::array<ThunkFn, riders::kSites> kThunks{
    &tandem_riders_site0, &tandem_riders_site1, &tandem_riders_site2, &tandem_riders_site3,
    &tandem_riders_site4, &tandem_riders_site5, &tandem_riders_site6};
// The bytes kept to compare after a site's hook (past those it took).
constexpr std::size_t kKeptAfter = 16;

using UpdateFn = void (*)(void *population);
using SpawnFn = void (*)(void *spawner);

UpdateFn g_original = nullptr;
void *g_target = nullptr;
// The copies of the read hooked to their thunks (0: none), removed at unload.
std::array<std::uintptr_t, riders::kSites> g_sites{};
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

std::uintptr_t Base() { return reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)); }

template <std::size_t N> std::string Hex(std::uintptr_t at) {
  std::string seen;
  for (std::size_t i = 0; i < N; ++i)
    seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
  return seen;
}

template <std::size_t N>
bool Same(const char *what, std::uintptr_t at, const std::array<std::uint8_t, N> &expected) {
  if (!InGameImage(at) || !InGameImage(at + N - 1)) {
    log::Error("partner riders: {} is outside the game's image (0x{:X})", what, at);
    return false;
  }
  if (std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  log::Error("partner riders: {} differs from 2.51 (exe+0x{:X}: {})", what, at - Base(),
             Hex<N>(at));
  return false;
}

std::uint64_t Digest(std::uintptr_t at, std::size_t size) {
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(at)[i]) * 0x100000001B3ull;
  return h;
}

std::uintptr_t Follow(std::uintptr_t entry) {
  // A library address may be a jump to the function (`jmp rel32`).
  if (entry && InGameImage(entry) && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9) {
    std::int32_t rel = 0;
    std::memcpy(&rel, reinterpret_cast<const void *>(entry + 1), sizeof rel);
    return entry + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
  }
  return entry;
}

// Where a `jmp rel32` (E9) at `at` goes.
std::uintptr_t JumpTarget(std::uintptr_t at) {
  std::int32_t rel = 0;
  std::memcpy(&rel, reinterpret_cast<const void *>(at + 1), sizeof rel);
  return at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
}

// A copy of the read as measured: its targets set in tandem_riders_sites, its
// hook's place, 0 if it is not 2.51's (said).
std::uintptr_t SiteMeasured(std::size_t i) {
  const auto &site = kSiteCode[i];
  const auto function = Follow(FindAddress(kFeature, riders::kSiteNames[i], site.function));
  if (!function)
    return 0;
  if (!InGameImage(function + site.from) || !InGameImage(function + site.to - 1)) {
    log::Error("partner riders: {} copy of the places' read is outside the game's image",
               riders::kSiteNames[i]);
    return 0;
  }
  if (const auto seen = Digest(function + site.from, site.to - site.from); seen != site.digest) {
    log::Error("partner riders: {} copy of the places' read differs from 2.51 (exe+0x{:X}, "
               "digest {:016x})",
               riders::kSiteNames[i], function + site.at - Base(), seen);
    return 0;
  }
  for (std::size_t k = 0; k < riders::kTargets; ++k)
    tandem_riders_sites[i][k] = function + site.targets[k];
  return function + site.at;
}

// Any thread (the population's update runs on a job): ours appended as the
// engine appends a place (at most six), the place written before the count.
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
  auto *base = reinterpret_cast<std::uint8_t *>(population);
  auto *placeCount = reinterpret_cast<volatile std::uint32_t *>(base + kPlaceCount);
  // The engine's places come first: ours from here (none without a partner).
  const std::uint32_t first = *placeCount;
  tandem_riders_first.store(count ? first : riders::kPlacesMax, std::memory_order_relaxed);
  for (std::uint32_t i = 0; i < count; ++i) {
    const std::uint32_t n = *placeCount;
    if (n >= riders::kPlacesMax) {
      std::lock_guard _(g_lock);
      ++g_addRefused;
      break;
    }
    const float place[3]{places[2 * i], places[2 * i + 1], traffic::kRiderKeep};
    std::memcpy(base + kPlaces + 12 * n, place, sizeof place);
    *placeCount = n + 1;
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

// The thunks' globals (riders_thunk.hpp).
extern "C" {
std::uint64_t tandem_riders_sites[tandem::plugin::engine::riders::kSites]
                                 [tandem::plugin::engine::riders::kTargets]{};
std::atomic<std::uint32_t> tandem_riders_first{tandem::plugin::engine::riders::kPlacesMax};
std::atomic<std::uint64_t> tandem_riders_kept{0};
std::atomic<std::uint64_t> tandem_riders_held{0};
float tandem_riders_margin = tandem::traffic::kRiderHoldMargin;
}

namespace tandem::plugin::engine {
std::string InstallPartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = kFeature;
  const auto update =
      Follow(FindAddress(f, "the population system's reference update", kReferenceUpdate));
  const auto spawn = Follow(FindAddress(f, "the occupant spawner's spawn", kSpawn));
  const auto handler =
      Follow(FindAddress(f, "the occupant spawner's appearance handler", kAppearanceHandler));
  const auto inSphere = Follow(FindAddress(f, "the population system's sphere test", kInSphere));
  if (!update || !spawn || !handler || !inSphere)
    return "off (not found)";
  bool ok = Same("the reference update's start", update, kUpdateStart);
  ok = Same("the reference update's clear", update + kUpdateClearAt, kUpdateClear) && ok;
  ok = Same("the reference update's append", update + kUpdateAppendAt, kUpdateAppend) && ok;
  ok = Same("the sphere test's shape", inSphere, kInSphereShape) && ok;
  ok = Same("the sphere test", inSphere + kInSphereAt, kInSphereCode) && ok;
  ok = Same("the spawn's spawned guard", spawn + kSpawnedAt, kSpawnSpawned) && ok;
  ok = Same("the spawn's rolled guard", spawn + kSpawnRolledAt, kSpawnRolled) && ok;
  ok =
      Same("the appearance handler's status", handler + kHandlerStatusAt, kHandlerAppearance) && ok;
  ok = Same("the appearance handler's gate", handler + kHandlerGateAt, kHandlerRolled) && ok;
  if (ok && JumpTarget(handler + kHandlerGateAt + kHandlerRolled.size() - 1) != spawn) {
    log::Error("partner riders: the appearance handler's gate does not go to the spawn");
    ok = false;
  }
  // Every copy of the read, its targets set before any hook can send there.
  std::array<std::uintptr_t, riders::kSites> sites{};
  std::array<std::array<std::uint8_t, kKeptAfter>, riders::kSites> after{};
  for (std::size_t i = 0; i < riders::kSites; ++i) {
    sites[i] = SiteMeasured(i);
    if (!sites[i]) {
      ok = false;
      continue;
    }
    std::memcpy(after[i].data(), reinterpret_cast<const void *>(sites[i] + kSiteCode[i].taken),
                kKeptAfter);
  }
  if (!ok) {
    FeatureOff(f, "the population system's forced places or the occupant spawner differ from 2.51");
    return "off (code differs from 2.51)";
  }
  g_spawn = reinterpret_cast<SpawnFn>(spawn);
  g_target = reinterpret_cast<void *>(update);
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&Detour),
                            reinterpret_cast<void **>(&g_original))) {
    FeatureOff(f, "could not hook the population system's reference update");
    g_target = nullptr;
    return "off (hook refused)";
  }
  // Each copy: the hook's jump to its thunk (no trampoline asked: the thunk
  // runs the instructions it took itself). All or none.
  const auto undo = [&](std::size_t hooked) {
    for (std::size_t j = 0; j < hooked; ++j)
      sdk->hooking->Detach(handle, reinterpret_cast<void *>(sites[j]));
    sdk->hooking->Detach(handle, g_target);
    g_target = nullptr;
  };
  for (std::size_t i = 0; i < riders::kSites; ++i) {
    auto *target = reinterpret_cast<void *>(sites[i]);
    if (!sdk->hooking->Attach(handle, target, reinterpret_cast<void *>(kThunks[i]), nullptr)) {
      undo(i);
      FeatureOff(f, std::format("could not hook {} copy of the forced places' read",
                                riders::kSiteNames[i]));
      return "off (hook refused)";
    }
    // The hook took the instructions the thunk runs (a `jmp rel32`) and
    // nothing past them, where the engine's code goes on.
    const auto *code = reinterpret_cast<const std::uint8_t *>(sites[i]);
    if (code[0] != 0xE9 ||
        std::memcmp(code + kSiteCode[i].taken, after[i].data(), kKeptAfter) != 0) {
      log::Error("partner riders: {} copy of the forced places' read once hooked: exe+0x{:X}: {}",
                 riders::kSiteNames[i], sites[i] - Base(), Hex<0x20>(sites[i]));
      undo(i + 1);
      FeatureOff(f, std::format("the hook on {} copy of the forced places' read took other bytes",
                                riders::kSiteNames[i]));
      return "off (hook took other bytes)";
    }
  }
  g_sites = sites;
  return "hooked (armed by the first frame's check)";
}

// RED4ext unloads its plugins (their DLLs freed) before it detaches the hooks
// they left (PluginSystem, then HookingSystem, at its shutdown): the update's
// detour and the thunks are ours, so they go with us.
void RemovePartnerRiders(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (!g_target)
    return;
  g_armed.store(false, std::memory_order_relaxed);
  tandem_riders_first.store(riders::kPlacesMax, std::memory_order_relaxed);
  for (auto &site : g_sites) {
    if (site)
      sdk->hooking->Detach(handle, reinterpret_cast<void *>(site));
    site = 0;
  }
  sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
  std::lock_guard _(g_lock);
  g_asked.clear();
}

void CheckPartnerRiders() {
  // Off already, with its reason (the hash, the bytes, the hook).
  if (!g_target)
    return;
  if (!ClassSizeIs(kFeature, kPopulationClass, kPopulationSize) ||
      !ClassSizeIs(kFeature, kSpawnerClass, kSpawnerSize))
    return; // the detour and the thunks stay pass-throughs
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
    // Not a car leaving our world since it was asked for (streamed out, a
    // world unloading): its spawner's riders would spawn into nothing.
    if (EntityDetached(vehicle.GetPtr()))
      continue;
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
