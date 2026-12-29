// gameCommunitySystem's switches, as the quest nodes call them (read offline
// on the 2.50 and 2.51 exes, §13.191; 2.50's addresses in brackets):
//
//   gameCommunitySystem (RTTI 0x110, vtable 0x14483f1e0 [0x1430d3a18],
//   address-library hash 2685274737):
//     +0x1B0  a community on   0x142770270 [0x14036d42c], hash 1816861742
//     +0x1B8  a community off  0x1427702f0 [0x14036c714], hash 2828737783
//             both (this, global node id, entry CName or 0): the id looked
//             up under a lock (+0xA2), {entry, phase, id, kind} appended to
//             the queue at +0x48 under the lock at +0xA0, no more
//     +0x1C0  an entry's phase 0x142770370 [0x14036d540], hash 1826627374
//             (this, global node id, entry CName, phase CName): the same
//             queue, the node's call before +0x1B0
//     +0x1D8  a spawner on     0x142770550 [0x14036e344] (no hash)
//     +0x1E0  a spawner off    0x1427705a0 [0x14036e388], hash 98441075
//             (this, global node id): the id looked up, the request pushed
//             on the spawners' queue (+0xD8, atomic counts)
//   The queues are taken out by the system's own update (hash 975442861, the
//   only caller of the pass 1559565515).
// The quest node that switches a community off (hash 3875743817) also calls
// +0x1D0 first, which edits a list of pending requests with no lock of its
// own (kept only while the byte +0xC0 of the object at +0xF0 is set): left
// out here, since what keeps the nodes' tick apart from the system's jobs is
// not read.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "communities.hpp"
#include "guarded.hpp"

#include <RED4ext/GameEngine.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <cstddef>
#include <format>
#include <string>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kVtable = 2685274737, kCommunityOn = 1816861742, kCommunityOff = 2828737783,
                        kCommunityPhase = 1826627374, kSpawnerOff = 98441075;
constexpr std::size_t kSystemSize = 0x110;
constexpr std::size_t kCommunityOnSlot = 0x1B0, kCommunityOffSlot = 0x1B8,
                      kCommunityPhaseSlot = 0x1C0, kSpawnerOnSlot = 0x1D8, kSpawnerOffSlot = 0x1E0;
const auto kFeature = feature::kCommunitySwitch;

using CommunityFn = void (*)(void *system, std::uint64_t node, std::uint64_t entry);
using PhaseFn = void (*)(void *system, std::uint64_t node, std::uint64_t entry,
                         std::uint64_t phase);
using SpawnerFn = void (*)(void *system, std::uint64_t node);

bool g_startupOk = false, g_checked = false, g_ok = false;
std::uintptr_t g_vtable = 0, g_communityOn = 0, g_communityOff = 0, g_communityPhase = 0,
               g_spawnerOff = 0;

void *System() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("gameICommunitySystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

// The system now (looked up at each call: it lives as long as the game
// instance), its vtable and slots checked once.
void *Checked() {
  if (!g_startupOk)
    return nullptr;
  auto *system = System();
  if (!system)
    return nullptr;
  if (!g_checked) {
    g_checked = true;
    std::uintptr_t vtable = 0, on = 0, off = 0, phase = 0, spawner = 0;
    std::string why;
    if (!ReadAt(reinterpret_cast<std::uintptr_t>(system), vtable) || vtable != g_vtable)
      why = std::format("the community system's vtable is {:#x}, not the 2.51 one ({:#x})", vtable,
                        g_vtable);
    else if (!ReadAt(vtable + kCommunityOnSlot, on) || on != g_communityOn ||
             !ReadAt(vtable + kCommunityOffSlot, off) || off != g_communityOff ||
             !ReadAt(vtable + kCommunityPhaseSlot, phase) || phase != g_communityPhase ||
             !ReadAt(vtable + kSpawnerOffSlot, spawner) || spawner != g_spawnerOff)
      why = std::format(
          "the community system's switches are {:#x}, {:#x}, {:#x} and {:#x}, not 2.51's", on, off,
          phase, spawner);
    g_ok = why.empty();
    if (g_ok) {
      log::Info("communities: switched the quest nodes' way, as on 2.51");
    } else {
      FeatureOff(kFeature, why);
      log::Error("communities: {}: none is switched", why);
    }
  }
  return g_ok ? system : nullptr;
}

template <class Fn> Fn SlotOf(void *system, std::size_t slot) {
  return reinterpret_cast<Fn>(
      *reinterpret_cast<void **>(*reinterpret_cast<std::uintptr_t *>(system) + slot));
}
} // namespace

bool CheckCommunities() {
  const bool size = ClassSizeIs(kFeature, "gameCommunitySystem", kSystemSize);
  g_vtable = FindAddress(kFeature, "gameCommunitySystem's vtable", kVtable);
  g_communityOn = FindAddress(kFeature, "a community switched on", kCommunityOn);
  g_communityOff = FindAddress(kFeature, "a community switched off", kCommunityOff);
  g_communityPhase = FindAddress(kFeature, "a community entry's phase", kCommunityPhase);
  g_spawnerOff = FindAddress(kFeature, "a spawner switched off", kSpawnerOff);
  g_startupOk =
      size && g_vtable && g_communityOn && g_communityOff && g_communityPhase && g_spawnerOff;
  if (g_startupOk)
    FeatureOn(kFeature);
  else
    log::Error("communities: none is switched (an activity's people done as a guest stay at home)");
  return g_startupOk;
}

bool SwitchCommunity(std::uint64_t node, std::uint64_t entry, bool on, std::uint64_t phase) {
  auto *system = Checked();
  if (!system || node == 0)
    return false;
  if (on && phase != 0)
    SlotOf<PhaseFn>(system, kCommunityPhaseSlot)(system, node, entry, phase);
  SlotOf<CommunityFn>(system, on ? kCommunityOnSlot : kCommunityOffSlot)(system, node, entry);
  return true;
}

bool SwitchSpawner(std::uint64_t node, bool on) {
  auto *system = Checked();
  if (!system || node == 0)
    return false;
  SlotOf<SpawnerFn>(system, on ? kSpawnerOnSlot : kSpawnerOffSlot)(system, node);
  return true;
}
} // namespace tandem::plugin::engine
