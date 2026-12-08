// questWorldStateSystem's world nodes shown and prefab variants
// (engine-knowledge §13.193, read offline on the 2.50 exe with tools/re; the
// setters' stores checked by their disassembly; re-read offline on the 2.51
// exe, unchanged but for the addresses: §13.256; 2.50's in brackets).
//
//   questWorldStateSystem (RTTI 0x1F8, vtable 0x144896140 [0x14321f808],
//   address-library hash 3068201805), each a sorted map: a key DynArray (u64
//   global node hashes: ptr +0, size u32 +0xC), a value DynArray at +0x10
//   (its size u32 +0x1C), a dirty byte at +0x20 (re-sorted at the next
//   look-up):
//     +0x70  world nodes shown: values u8 (slot 55 0x142aa90c0
//            [0x142c51948], hash 3226605178, stores the byte at
//            values[index])
//     +0xE8  prefab variants: values DynArray<{u64 variant CName, u8 show}>
//            (0x10 each; slot 59 0x142aa95c0 [0x1409bcb98], hash 1577588875)
//   On 2.51 the hashes name the bodies (no jump stub) and the vtable's slots
//   hold the same addresses, so the slot check compares as on 2.50.
//   The setters only keep the state; the quest node that calls them shows or
//   hides the node itself (Codeware's ToggleNode and ToggleVariant execute
//   that node: HostWorld.reds).
//
// Game thread only. Reads are guarded (SEH) and sized, and taken twice: the
// heads must not change between the two (a quest node's setter in between
// is read again at the next pass). The layout check runs once: the RTTI
// size, then the object's vtable and its two slots against their hashes.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "worldstate.hpp"

#include <RED4ext/GameEngine.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <cstring>
#include <format>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kVtable = 3068201805, kSetNode = 3226605178, kSetVariants = 1577588875;
constexpr std::size_t kSystemSize = 0x1F8, kNodeMap = 0x70, kVariantMap = 0xE8;
constexpr std::size_t kMapValues = 0x10;
constexpr std::size_t kSetNodeSlot = 55, kSetVariantsSlot = 59;
constexpr std::uint32_t kMaxKeys = 1u << 16, kMaxVariants = 1024;
const auto kFeature = feature::kWorldNodes;

struct ArrayHead {
  std::uintptr_t entries;
  std::uint32_t capacity;
  std::uint32_t size;
  friend bool operator==(const ArrayHead &, const ArrayHead &) = default;
};
static_assert(sizeof(ArrayHead) == 0x10);
struct MapHeads {
  ArrayHead keys;
  ArrayHead values;
  friend bool operator==(const MapHeads &, const MapHeads &) = default;
};
struct VariantEntry {
  std::uint64_t name;
  std::uint8_t show;
  std::uint8_t pad[7];
};
static_assert(sizeof(VariantEntry) == 0x10);

// ---- guarded reads (no C++ objects with destructors in __try functions) ----

bool CopyOut(const void *from, void *to, std::size_t size) {
  __try {
    std::memcpy(to, from, size);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

template <class T> bool ReadAt(std::uintptr_t address, T &value) {
  if (address < 0x10000 || address > 0x00007FFFFFFFFFF0)
    return false;
  return CopyOut(reinterpret_cast<const void *>(address), &value, sizeof(T));
}

bool ReadArray(const ArrayHead &head, std::size_t stride, void *out) {
  return head.size == 0 ||
         (head.entries >= 0x10000 && CopyOut(reinterpret_cast<const void *>(head.entries), out,
                                             static_cast<std::size_t>(head.size) * stride));
}

RED4ext::CClass *NativeTypeOf(void *object) {
  __try {
    return static_cast<RED4ext::ISerializable *>(object)->GetNativeType();
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return nullptr;
  }
}

bool g_startupOk = false;
std::uintptr_t g_vtable = 0, g_setNode = 0, g_setVariants = 0;
bool g_checked = false, g_ok = false;
std::string g_why = "not checked yet";
// Reads that failed in a row (ReadWorldState).
int g_failures = 0;
constexpr int kMaxFailures = 10;

void *System() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("questIWorldStateSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

// The system now (it lives as long as the game instance: looked up at each
// read, its class and vtable checked once).
std::uintptr_t Checked() {
  if (!g_startupOk) {
    g_why = "its size or hashes differ from 2.51 (said at startup)";
    return 0;
  }
  auto *system = System();
  if (!system)
    return 0;
  const auto address = reinterpret_cast<std::uintptr_t>(system);
  if (!g_checked) {
    g_checked = true;
    std::uintptr_t vtable = 0, node = 0, variants = 0;
    if (NativeTypeOf(system) != RED4ext::CRTTISystem::Get()->GetClass("questWorldStateSystem"))
      g_why = "the game's world state system is not a questWorldStateSystem";
    else if (!ReadAt(address, vtable) || vtable != g_vtable)
      g_why = std::format("its vtable is {:#x}, not the 2.51 one ({:#x})", vtable, g_vtable);
    else if (!ReadAt(vtable + kSetNodeSlot * 8, node) || node != g_setNode ||
             !ReadAt(vtable + kSetVariantsSlot * 8, variants) || variants != g_setVariants)
      g_why = std::format("its slots {} and {} hold {:#x} and {:#x}, not the 2.51 setters",
                          kSetNodeSlot, kSetVariantsSlot, node, variants);
    else {
      g_ok = true;
      g_why = "as on 2.51";
    }
    if (g_ok) {
      log::Info("world state: the quests' world nodes and prefab variants are read as on 2.51");
    } else {
      FeatureOff(kFeature, g_why);
      log::Error("world state: {}: the host's world nodes and prefab variants are not shared",
                 g_why);
    }
  }
  return g_ok ? address : 0;
}

bool Heads(std::uintptr_t map, MapHeads &heads) {
  return ReadAt(map, heads.keys) && ReadAt(map + kMapValues, heads.values) &&
         heads.keys.size <= kMaxKeys && heads.keys.size <= heads.keys.capacity &&
         heads.values.size == heads.keys.size;
}

// One pass over both maps; false when a head was unreadable or changed.
bool ReadOnce(std::uintptr_t system, hostworld::WorldState &out) {
  out = {};
  MapHeads nodes{}, variants{};
  if (!Heads(system + kNodeMap, nodes) || !Heads(system + kVariantMap, variants))
    return false;
  std::vector<std::uint64_t> nodeKeys(nodes.keys.size), prefabKeys(variants.keys.size);
  std::vector<std::uint8_t> shown(nodes.values.size);
  std::vector<ArrayHead> lists(variants.values.size);
  if (!ReadArray(nodes.keys, 8, nodeKeys.data()) || !ReadArray(nodes.values, 1, shown.data()) ||
      !ReadArray(variants.keys, 8, prefabKeys.data()) ||
      !ReadArray(variants.values, sizeof(ArrayHead), lists.data()))
    return false;
  out.nodes.reserve(nodeKeys.size());
  for (std::size_t i = 0; i < nodeKeys.size(); ++i)
    out.nodes.push_back({.node = nodeKeys[i], .show = shown[i] != 0});
  out.prefabs.reserve(prefabKeys.size());
  for (std::size_t i = 0; i < prefabKeys.size(); ++i) {
    const auto &list = lists[i];
    if (list.size > kMaxVariants || list.size > list.capacity)
      return false;
    std::vector<VariantEntry> entries(list.size);
    if (!ReadArray(list, sizeof(VariantEntry), entries.data()))
      return false;
    auto &prefab = out.prefabs.emplace_back();
    prefab.node = prefabKeys[i];
    for (const auto &entry : entries)
      prefab.variants.push_back({.name = entry.name, .show = entry.show != 0});
  }
  MapHeads nodesAfter{}, variantsAfter{};
  return Heads(system + kNodeMap, nodesAfter) && Heads(system + kVariantMap, variantsAfter) &&
         nodesAfter == nodes && variantsAfter == variants;
}
} // namespace

bool CheckWorldState() {
  const bool size = ClassSizeIs(kFeature, "questWorldStateSystem", kSystemSize);
  g_vtable = FindAddress(kFeature, "questWorldStateSystem's vtable", kVtable);
  g_setNode = FindAddress(kFeature, "questWorldStateSystem's world node setter", kSetNode);
  g_setVariants =
      FindAddress(kFeature, "questWorldStateSystem's prefab variant setter", kSetVariants);
  g_startupOk = size && g_vtable && g_setNode && g_setVariants;
  if (g_startupOk)
    FeatureOn(kFeature);
  else
    log::Error("world state: the host's world nodes and prefab variants are not shared (a guest "
               "keeps its own story's)");
  return g_startupOk;
}

bool ReadWorldState(hostworld::WorldState &out) {
  const auto system = Checked();
  if (!system)
    return false;
  for (int attempt = 0; attempt < 2; ++attempt)
    if (ReadOnce(system, out)) {
      g_failures = 0;
      return true;
    }
  out = {};
  // A quest node's setter between two reads is a moment; ten reads running
  // (ten seconds of the scripts' pace) are a layout that is not 2.51's.
  if (++g_failures >= kMaxFailures) {
    g_ok = false;
    g_why = std::format("its maps could not be read {} times running (a map's keys and values "
                        "not the same count, or unreadable): not laid out as on 2.51",
                        kMaxFailures);
    FeatureOff(kFeature, g_why);
    log::Error("world state: {}: the host's world nodes and prefab variants are not shared", g_why);
  }
  return false;
}

std::string WorldStateReport() {
  const auto system = Checked();
  if (!system)
    return std::format("world state: unavailable ({})", g_why);
  hostworld::WorldState state;
  if (!ReadWorldState(state))
    return "world state: its maps could not be read (changing under the read)";
  std::size_t variants = 0;
  for (const auto &prefab : state.prefabs)
    variants += prefab.variants.size();
  return std::format("world state: {} world nodes set by quests, {} prefabs with {} variants set",
                     state.nodes.size(), state.prefabs.size(), variants);
}
} // namespace tandem::plugin::engine
