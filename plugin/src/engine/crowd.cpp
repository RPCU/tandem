// The crowd's own spawners, held where another game runs the street
// (docs/research/engine/traffic-police.md §13.158, vehicles.md §13.192). The
// community system's crowd (gameCommunitySystem +0xD0 on 2.50) holds its
// crowd managers (+0x640, their count at +0x650: pedestrians and traffic
// vehicles) and the parking-space spawner (+0x670), which rolls a parked car
// for a space streaming in only while its byte +0x9C is set. The game's own
// enable (2843676965) sets the managers' +0x248, +0x9C and the distant
// crowd's switch; a quest's crowd node disables them through a request list
// the community update works through (its active count at +0x6D4).
//
// A manager's +0x248 switches its whole update off, its cleanup with it
// (0x140469DA0: the agents whose entity went are dropped there), while the
// crowd's walk (0x140469BE8) keeps writing each agent's place through its
// stub's raw entity pointer: an entity freed meanwhile (one of ours removed,
// one the pool let go after a teleport) is written through once its memory
// is reused (2026-11-29, +0x61DDD7, §13.192). So the managers keep running
// and only their spawn (0x140430E40, called by their update alone) is held,
// by a hook; the parked spawner's byte is cleared as before (it gates a roll
// only). An entity a manager has as its agent is never freed behind it: its
// stub is marked dropped (the population system's own mark, 0x142A2A654) and
// the manager despawns it the crowd's way (MarkIfCrowdAgent).
//
// Density 0 thins the pedestrians and leaves the vehicles. Not the request
// list: its disable deletes every parked car at once, in sight too, and is
// written into the save.
//
// Behind a check of the measured code: the enable's own writes, the request
// functions in the crowd's vtable, the update's read of the active count,
// and every function of the managers' spawn, walk, cleanup and mark (each
// whole, by its digest). Any difference leaves the feature off (`crowd
// spawners`, `crowd agents`), logged once.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "crowd.hpp"

#include <intrin.h>
#include <windows.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <string>

namespace tandem::plugin::engine {
namespace {
constexpr const char *kCommunityClass = "gameCommunitySystem";
constexpr std::uint32_t kCommunitySize = 0x110;
constexpr std::size_t kCrowd = 0xD0;          // gameCommunitySystem: its crowd
constexpr std::size_t kManagers = 0x640;      // the crowd managers, inline
constexpr std::size_t kManagerCount = 0x650;  // u32
constexpr std::size_t kManagerOn = 0x248;     // byte, per manager: its update
constexpr std::size_t kParked = 0x670;        // the parking-space spawner
constexpr std::size_t kParkedOn = 0x9C;       // byte
constexpr std::size_t kDisabledCount = 0x6D4; // u32: quests holding it off
constexpr std::size_t kDisableSlot = 0x18;    // the request functions
constexpr std::size_t kEnableSlot = 0x20;
constexpr std::uint32_t kMaxManagers = 4;
// A manager's agents (0x18 bytes each: its place, its stub at +0x10), their
// count and the lock both the walk and the cleanup take (vehicles.md §13.192).
constexpr std::size_t kAgents = 0xD8;
constexpr std::size_t kAgentCount = 0xE4;
constexpr std::size_t kAgentsLock = 0xF8;
constexpr std::size_t kAgentSize = 0x18;
constexpr std::size_t kAgentStub = 0x10;
constexpr std::uint32_t kMaxAgents = 4096;
constexpr std::size_t kStubState = 0x30;   // the stub's state
constexpr std::size_t kStateEntity = 0xA8; // its entity, a raw pointer

constexpr std::uint32_t kEnableAll = 2843676965;
constexpr std::uint32_t kUpdateRequests = 1426265232;
constexpr std::uint32_t kDisableRequest = 3834778093;
constexpr std::uint32_t kEnableRequest = 2891845843;

// The enable on 2.50 (0x142BD26CC): every manager's +0x248, the parked
// spawner's +0x9C, the distant crowd's +0x15, each set to 1.
constexpr std::array<std::uint8_t, 0x46> kEnableAllCode{
    0x48, 0x8D, 0x81, 0x40, 0x06, 0x00, 0x00, // lea rax, [rcx+0x640]
    0x8B, 0x50, 0x10,                         // mov edx, [rax+0x10]
    0x4C, 0x8D, 0x04, 0xD0,                   // lea r8, [rax+rdx*8]
    0x49, 0x3B, 0xC0, 0x74, 0x19,             // cmp rax, r8; je
    0x48, 0x8B, 0x10,                         // mov rdx, [rax]
    0x80, 0xBA, 0x48, 0x02, 0x00, 0x00, 0x01, // cmp byte [rdx+0x248], 1
    0x74, 0x07,                               // je
    0xC6, 0x82, 0x48, 0x02, 0x00, 0x00, 0x01, // mov byte [rdx+0x248], 1
    0x48, 0x83, 0xC0, 0x08, 0xEB, 0xE2,       // add rax, 8; jmp
    0x48, 0x8B, 0x81, 0x70, 0x06, 0x00, 0x00, // mov rax, [rcx+0x670]
    0xC6, 0x80, 0x9C, 0x00, 0x00, 0x00, 0x01, // mov byte [rax+0x9c], 1
    0x48, 0x8B, 0x81, 0x60, 0x06, 0x00, 0x00, // mov rax, [rcx+0x660]
    0xC6, 0x40, 0x15, 0x01, 0xC3,             // mov byte [rax+0x15], 1; ret
};
// The community update's read of the active count (0x140DC9E61 on 2.50).
constexpr std::size_t kUpdateCountAt = 0x61;
constexpr std::array<std::uint8_t, 7> kUpdateCount{0x83, 0xBF, 0xD4, 0x06, 0x00, 0x00, 0x00};

// Whole functions of 2.50, each by its length and the FNV-1a 64 of its bytes
// (none holds a relocation: the same at any base). Measured in the exe with
// tools/re (vehicles.md §13.192).
struct Code {
  const char *what;
  std::uint32_t hash;
  std::size_t size;
  std::uint64_t digest;
};
// The manager's spawn (0x140430E40): up to its target less its agents.
constexpr Code kSpawn{"a crowd manager's spawn", 3508214325, 0x100, 0x585a95cc13fc7b73};
// The manager's update (0x140430858): it alone calls the spawn, and the
// cleanup, while its +0x248 is set.
constexpr Code kManagerUpdate{"a crowd manager's update", 2024542248, 0x256, 0x58d37999b3baee69};
// The crowd's update (0x1405370DC): the walk on every manager, whatever +0x248.
constexpr Code kCrowdUpdate{"the crowd's update", 18551433, 0xF0, 0xef25c6276a14ce82};
// The walk (0x140469BE8): each agent's place written through its stub.
constexpr Code kWalk{"the crowd's agent walk", 1535907055, 0x9F, 0x67af0c24f68a2f3f};
// The cleanup (0x140469DA0): an agent whose stub is marked dropped is
// despawned by its manager and forgotten.
constexpr Code kCleanup{"a crowd manager's cleanup", 1160780740, 0x2B1, 0x1b9935a8bf7b928c};
// The population system's drop mark (0x142A2A654): the stub state's +0xD0
// under its own lock +0xD1.
constexpr Code kMark{"the population system's drop mark", 3005747560, 0x31, 0x4521a4a40fa4e3c8};
// The engine's spin lock (0x141FFAD60): (holder, lock), released by a store
// of 0 to the lock's byte.
constexpr Code kLock{"the engine's spin lock", 2588612770, 0x1D, 0x68cb34212719eb2c};

using EnableAllFn = void (*)(void *);
using SpawnFn = void (*)(void *, void *, char);
using MarkFn = void (*)(void *);
using LockFn = void **(*)(void **, void *);

// 0 not checked, 1 on, 2 off.
std::atomic<int> g_state{0};
std::atomic<int> g_agents{0};
EnableAllFn g_enableAll = nullptr;
std::uintptr_t g_disable = 0;
std::uintptr_t g_enable = 0;
std::atomic_bool g_wantOff{false};
// The spawn hook: set at load; why it is not, for the first frame's check.
void *g_spawnTarget = nullptr;
SpawnFn g_spawnOriginal = nullptr;
std::string g_spawnWhy = "not installed";
// Read by the hook on the crowd's job thread.
std::atomic_bool g_spawnHeld{false};
std::atomic<std::uint64_t> g_spawnsHeld{0};
MarkFn g_mark = nullptr;
LockFn g_lock = nullptr;
// Game thread.
std::uint64_t g_marked = 0;
bool g_turnedOff = false;
std::uint64_t g_kept = 0;

std::uintptr_t Follow(std::uintptr_t entry) {
  // A library address may be a jump to the function (`jmp rel32`).
  if (entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9) {
    std::int32_t rel = 0;
    std::memcpy(&rel, reinterpret_cast<const void *>(entry + 1), sizeof rel);
    return entry + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
  }
  return entry;
}

std::uintptr_t Base() { return reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)); }

template <std::size_t N>
bool Same(const char *what, std::uintptr_t at, const std::array<std::uint8_t, N> &expected) {
  if (std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  std::string seen;
  for (std::size_t i = 0; i < N; ++i)
    seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
  log::Error("crowd spawners: {} differs from 2.50 (exe+0x{:X}: {})", what, at - Base(), seen);
  return false;
}

std::uint64_t Digest(std::uintptr_t at, std::size_t size) {
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(at)[i]) * 0x100000001B3ull;
  return h;
}

// The function of `code` in this game, 0 if it is not 2.50's (said once).
std::uintptr_t Measured(std::string_view feature, const Code &code) {
  const auto at = Follow(FindAddress(feature, code.what, code.hash));
  if (!at)
    return 0;
  if (!InGameImage(at) || !InGameImage(at + code.size - 1)) {
    log::Error("{}: {} is outside the game's image (0x{:X})", feature, code.what, at);
    return 0;
  }
  if (const auto seen = Digest(at, code.size); seen != code.digest) {
    log::Error("{}: {} differs from 2.50 (exe+0x{:X}, digest {:016x})", feature, code.what,
               at - Base(), seen);
    return 0;
  }
  return at;
}

// On the crowd's job thread, for each manager's update that would spawn: one
// read, one count. No lock, no allocation, no log.
void SpawnDetour(void *manager, void *area, char unbounded) {
  if (g_spawnHeld.load(std::memory_order_relaxed)) {
    g_spawnsHeld.fetch_add(1, std::memory_order_relaxed);
    return;
  }
  g_spawnOriginal(manager, area, unbounded);
}

// The community system's crowd, checked; `why` says which step failed, and
// `lasting` whether it is this game's layout (not a world still loading).
std::uint8_t *Crowd(std::string *why = nullptr, bool *lasting = nullptr) {
  const auto fail = [&](std::string reason, bool layout = false) -> std::uint8_t * {
    if (why)
      *why = std::move(reason);
    if (lasting)
      *lasting = layout;
    return nullptr;
  };
  auto *engine = RED4ext::CGameEngine::Get();
  if (!engine || !engine->framework || !engine->framework->gameInstance)
    return fail("no game instance");
  auto *communityClass = RED4ext::CRTTISystem::Get()->GetClass(kCommunityClass);
  RED4ext::IScriptable *system = nullptr;
  for (const char *name : {"gameICommunitySystem", kCommunityClass})
    if (auto *type = RED4ext::CRTTISystem::Get()->GetClass(name); type && !system)
      system = engine->framework->gameInstance->GetSystem(type);
  auto *community = reinterpret_cast<std::uint8_t *>(system);
  if (!community)
    return fail("no community system");
  // +0xD0 is read in a gameCommunitySystem only (its size checked at startup).
  const auto *type = system->GetType();
  if (!communityClass || !type || !type->IsA(communityClass))
    return fail(std::format("the community system is a {}",
                            type ? type->GetName().ToString() : "class of no name"),
                true);
  auto *crowd = *reinterpret_cast<std::uint8_t **>(community + kCrowd);
  if (!crowd)
    return fail("no crowd at +0xD0");
  // The crowd's own class: its vtable carries the request functions.
  const auto vtable = *reinterpret_cast<const std::uintptr_t *>(crowd);
  const auto base = Base();
  if (!InGameImage(vtable))
    return fail(std::format("its vtable 0x{:X} is not the game's", vtable), true);
  const auto *slots = reinterpret_cast<const std::uintptr_t *>(vtable);
  const auto disable = Follow(slots[kDisableSlot / 8]), enable = Follow(slots[kEnableSlot / 8]);
  if (disable != g_disable || enable != g_enable)
    return fail(
        std::format("vtable exe+0x{:X}: slots exe+0x{:X} exe+0x{:X}, the requests exe+0x{:X} "
                    "exe+0x{:X}",
                    vtable - base, disable - base, enable - base, g_disable - base,
                    g_enable - base),
        true);
  return crowd;
}

std::uint32_t Managers(const std::uint8_t *crowd) {
  const auto n = *reinterpret_cast<const std::uint32_t *>(crowd + kManagerCount);
  return n <= kMaxManagers ? n : 0;
}

std::uint8_t *Manager(std::uint8_t *crowd, std::uint32_t i) {
  return *reinterpret_cast<std::uint8_t **>(crowd + kManagers + i * sizeof(void *));
}

// Under the manager's own lock: its agent whose stub's entity is `entity`,
// marked dropped (lock order as the walk's: the manager's, then the stub's).
bool MarkIn(std::uint8_t *manager, const void *entity) {
  auto *lock = manager + kAgentsLock;
  void *holder = nullptr;
  g_lock(&holder, lock);
  bool found = false;
  const auto *agents = *reinterpret_cast<std::uint8_t *const *>(manager + kAgents);
  const auto n = *reinterpret_cast<const std::uint32_t *>(manager + kAgentCount);
  for (std::uint32_t k = 0; agents && n <= kMaxAgents && k < n && !found; ++k) {
    auto *stub = *reinterpret_cast<std::uint8_t *const *>(agents + k * kAgentSize + kAgentStub);
    const auto *state =
        stub ? *reinterpret_cast<const std::uint8_t *const *>(stub + kStubState) : nullptr;
    if (state && *reinterpret_cast<const void *const *>(state + kStateEntity) == entity) {
      g_mark(stub);
      found = true;
    }
  }
  _InterlockedExchange8(reinterpret_cast<volatile char *>(lock), 0);
  return found;
}
} // namespace

std::string InstallCrowdSpawnHook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kCrowdSpawners;
  const auto spawn = Measured(f, kSpawn);
  const auto update = Measured(f, kManagerUpdate);
  if (!spawn || !update) {
    g_spawnWhy = "a crowd manager's spawn or update differs from 2.50";
    return "off (code differs from 2.50)";
  }
  g_spawnTarget = reinterpret_cast<void *>(spawn);
  if (!sdk->hooking->Attach(handle, g_spawnTarget, reinterpret_cast<void *>(&SpawnDetour),
                            reinterpret_cast<void **>(&g_spawnOriginal))) {
    g_spawnTarget = nullptr;
    g_spawnWhy = "could not hook a crowd manager's spawn";
    return "off (hook refused)";
  }
  g_spawnWhy.clear();
  return "hooked (held only while another game runs our street)";
}

void RemoveCrowdSpawnHook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (!g_spawnTarget)
    return;
  g_spawnHeld.store(false, std::memory_order_relaxed);
  sdk->hooking->Detach(handle, g_spawnTarget);
  g_spawnTarget = nullptr;
  if (const auto n = g_spawnsHeld.load())
    log::Info("crowd spawners: {} manager spawns held this run", n);
}

void CheckCrowdSpawners() {
  const auto f = feature::kCrowdSpawners;
  const auto enableAll = Follow(FindAddress(f, "the crowd's enable", kEnableAll));
  const auto update = Follow(FindAddress(f, "the crowd's request update", kUpdateRequests));
  g_disable = Follow(FindAddress(f, "the crowd's disable request", kDisableRequest));
  g_enable = Follow(FindAddress(f, "the crowd's enable request", kEnableRequest));
  bool layout = enableAll && update && g_disable && g_enable;
  layout = layout && Same("the crowd's enable", enableAll, kEnableAllCode);
  layout = layout && Same("the crowd's request update", update + kUpdateCountAt, kUpdateCount);
  // Its crowd at +0xD0 (traffic-police.md §13.158, read live on 2.50).
  layout = layout && ClassSizeIs(f, kCommunityClass, kCommunitySize);

  // The managers' agents (vehicles.md §13.192): asked by every removal of an
  // entity the population system spawned (RunDisposals).
  const auto a = feature::kCrowdAgents;
  const auto crowdUpdate = Measured(a, kCrowdUpdate);
  const auto walk = Measured(a, kWalk);
  const auto cleanup = Measured(a, kCleanup);
  const auto mark = Measured(a, kMark);
  const auto lock = Measured(a, kLock);
  const auto managerUpdate = Measured(a, kManagerUpdate);
  if (layout && crowdUpdate && walk && cleanup && mark && lock && managerUpdate) {
    g_mark = reinterpret_cast<MarkFn>(mark);
    g_lock = reinterpret_cast<LockFn>(lock);
    g_agents = 1;
    FeatureOn(a);
    log::Info("crowd agents: on: an entity a crowd manager has is taken out by that manager");
  } else {
    g_agents = 2;
    FeatureOff(a, layout ? "the crowd managers' walk, cleanup or drop mark differ from 2.50: "
                           "our own crowd's bodies there are left"
                         : "the community system's crowd differs from 2.50: our own crowd's "
                           "bodies there are left");
  }

  if (!layout || !g_spawnTarget) {
    FeatureOff(f, !layout ? std::string("the community system's crowd differs from 2.50")
                          : g_spawnWhy);
    g_state = 2;
    return;
  }
  g_enableAll = reinterpret_cast<EnableAllFn>(enableAll);
  g_state = 1;
  FeatureOn(f);
  log::Info("crowd spawners: on: where another game runs the street, our crowd spawns no "
            "pedestrian, traffic car or parked car (its managers keep running)");
}

void WantCrowdSpawnersOff(bool off) { g_wantOff.store(off, std::memory_order_relaxed); }

void RunCrowdSpawners() {
  if (g_state.load(std::memory_order_relaxed) != 1)
    return;
  const bool want = g_wantOff.load(std::memory_order_relaxed);
  if (!want && !g_turnedOff)
    return;
  std::string why;
  bool lasting = false;
  auto *crowd = Crowd(&why, &lasting);
  if (!crowd) {
    // Not this game's layout: off for good, and said (never silently). A
    // world still loading is tried again on the next frame.
    if (lasting) {
      g_state = 2;
      g_spawnHeld.store(false, std::memory_order_relaxed);
      FeatureOff(feature::kCrowdSpawners,
                 std::format("the community system's crowd is not the one measured ({})", why));
    }
    return;
  }
  if (want) {
    // The managers keep running (their cleanup with them): only their spawn
    // is held, and the parked spawner's roll.
    g_spawnHeld.store(true, std::memory_order_relaxed);
    auto *parked = *reinterpret_cast<std::uint8_t **>(crowd + kParked);
    const bool cleared = parked && parked[kParkedOn] != 0;
    if (cleared)
      parked[kParkedOn] = 0;
    if (cleared && g_turnedOff)
      ++g_kept; // the game turned it on again (a quest's crowd node)
    else if (!g_turnedOff)
      log::Info("crowd spawners: off ({} managers, parked cars): another game runs our street",
                Managers(crowd));
    g_turnedOff = true;
    return;
  }
  g_turnedOff = false;
  g_spawnHeld.store(false, std::memory_order_relaxed);
  if (*reinterpret_cast<const std::uint32_t *>(crowd + kDisabledCount) != 0) {
    log::Info("crowd spawners: our street again, the crowd left off: a quest holds it off");
    return;
  }
  g_enableAll(crowd);
  log::Info("crowd spawners: on again (our street), parked turned on again {} times meanwhile",
            g_kept);
  g_kept = 0;
}

std::string CrowdSpawnersReport() {
  const auto state = g_state.load(std::memory_order_relaxed);
  const auto agents = g_agents.load() == 1 ? std::format("; crowd agents: {} marked", g_marked)
                                           : std::string("; crowd agents: unavailable");
  if (state != 1)
    return (state == 0 ? "crowd spawners: not checked" : "crowd spawners: unavailable") + agents;
  std::string why;
  auto *crowd = Crowd(&why);
  if (!crowd)
    return "crowd spawners: no crowd (" + why + ")" + agents;
  int stopped = 0; // switched off (a quest's crowd node; never by us)
  for (std::uint32_t i = 0; i < Managers(crowd); ++i)
    if (const auto *manager = Manager(crowd, i); manager && manager[kManagerOn] == 0)
      ++stopped;
  const auto *parked = *reinterpret_cast<std::uint8_t *const *>(crowd + kParked);
  return std::format("crowd spawners: {}{}, {} managers, {} switched off, their spawns {} ({} "
                     "held so far), parked {}, quests holding the crowd off {}, parked turned on "
                     "again {}",
                     g_wantOff.load() ? "wanted off" : "ours", g_turnedOff ? " (held by us)" : "",
                     Managers(crowd), stopped, g_spawnHeld.load() ? "held" : "free",
                     g_spawnsHeld.load(), parked && parked[kParkedOn] ? "on" : "off",
                     *reinterpret_cast<const std::uint32_t *>(crowd + kDisabledCount), g_kept) +
         agents;
}

int MarkIfCrowdAgent(void *entity) {
  if (!entity)
    return 0;
  if (g_agents.load(std::memory_order_relaxed) != 1)
    return 2;
  std::string why;
  bool lasting = false;
  auto *crowd = Crowd(&why, &lasting);
  if (!crowd) {
    if (lasting) {
      g_agents = 2;
      FeatureOff(feature::kCrowdAgents,
                 std::format("the community system's crowd is not the one measured ({}): our "
                             "own crowd's bodies there are left",
                             why));
    }
    return 2; // a world still loading: nothing it spawned is removed meanwhile
  }
  for (std::uint32_t i = 0; i < Managers(crowd); ++i)
    if (auto *manager = Manager(crowd, i); manager && MarkIn(manager, entity)) {
      ++g_marked;
      return 1;
    }
  return 0;
}
} // namespace tandem::plugin::engine
