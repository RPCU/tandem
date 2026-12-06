// The story's talk choices closed on a frozen guest (storychoices.hpp;
// research docs/research/engine/story.md §13.251).
//
// The scene system keeps the scene resources its scenes play: scnSceneSystem
// (RTTI size 0x10D0 on 2.50) +0x118, a DynArray (entries, u32 capacity, u32
// size) of 0x30-byte entries: +0x00 the resource's path hash, +0x18
// Handle<scnSceneResource>. Measured on two 2.50 games, 2026-12-06 (23
// entries each, every one a scnSceneResource whose own path, CResource
// +0x30, is its key; Fool on the Hill's mq033_1_first_grafitti.scene among
// them right after the save loaded). Each entry is checked before use (the
// array's size and capacity, the handle's class and path); a list that is
// not laid out so turns the feature off.
//
// A scene's talk choices are its scnChoiceNode options; each is closed as
// conversations.cpp closes a side character's quest options, its condition
// (scnChoiceNodeOption.questCondition) set to one never true. Here the scene
// may be playing: the handle is written field by field, its reference count
// pointer first and its instance last (given back: the instance first),
// with no reference counted for the slot, so a copy the scene system makes
// meanwhile holds one of two objects that both outlive it (our never
// condition, kept for the game's life; the slot's own, still the slot's)
// and counts on the reference count it read. The resource itself is held
// until the freeze ends, so no slot of ours is freed under it. Game thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "quests.hpp"
#include "storychoices.hpp"

#include "tandem/story.hpp"

#include <RED4ext/CString.hpp>
#include <RED4ext/GameEngine.hpp>
#include <RED4ext/Handle.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <array>
#include <atomic>
#include <cstring>
#include <format>
#include <set>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kStoryChoices;
constexpr std::uint32_t kSystemSize = 0x10D0;
constexpr std::uintptr_t kListAt = 0x118, kEntrySize = 0x30, kEntryHandle = 0x18;
constexpr std::uint32_t kMaxEntries = 4096;
constexpr std::uintptr_t kResourcePath = 0x30; // CResource.path (CResource is 0x40)
constexpr std::size_t kMaxScenes = 64;
constexpr std::uint32_t kBatch = 512; // entries read per pass

using AnyHandle = RED4ext::Handle<RED4ext::ISerializable>;
struct RawHandle {
  void *instance;
  void *refCount;
};
static_assert(sizeof(AnyHandle) == sizeof(RawHandle));

struct Layout {
  RED4ext::CClass *system = nullptr, *scene = nullptr, *graph = nullptr, *choice = nullptr;
  RED4ext::CClass *factsCondition = nullptr, *comparison = nullptr;
  std::uint32_t category = 0, sceneGraph = 0, graphNodes = 0, options = 0, optionSize = 0;
  std::uint32_t optionCondition = 0, conditionType = 0;
};
Layout g_layout;
bool g_ok = false;
AnyHandle g_never; // made once, never let go: closed slots point at it

struct Slot {
  RawHandle *at = nullptr;
  RawHandle original{};
};
struct Closed {
  std::uint64_t path = 0;
  std::int8_t category = -1;
  AnyHandle resource; // held while its slots are ours
  std::vector<Slot> slots;
};
std::vector<Closed> g_closed;                             // game thread
std::set<std::pair<std::uint64_t, std::uintptr_t>> g_met; // (path, resource) decided this freeze
bool g_full = false;

struct ArrayHead {
  std::uint8_t *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

struct Entry {
  std::uint64_t path = 0;
  std::uintptr_t handle = 0; // the entry's Handle<scnSceneResource>
  std::uintptr_t resource = 0;
};

const char *CategoryName(std::int8_t category) {
  static constexpr std::array kNames{"voiceset",
                                     "mainQuests",
                                     "sideQuests",
                                     "minorQuests",
                                     "otherQuests",
                                     "dialoguesQuests",
                                     "streetOpenWorld",
                                     "vendorsOpenWorld",
                                     "dancefloorsOpenWorld",
                                     "cityOpenWorld",
                                     "chatsOpenWorld",
                                     "otherOpenWorld",
                                     "holocalls",
                                     "other"};
  return category >= 0 && static_cast<std::size_t>(category) < kNames.size()
             ? kNames[static_cast<std::size_t>(category)]
             : "?";
}

// ---- guarded reads (no C++ objects with destructors in __try functions) ----

// The scene system, if it is one (its class by RTTI).
bool IsSceneSystem(void *system) {
  __try {
    return static_cast<RED4ext::ISerializable *>(system)->GetType() == g_layout.system;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// Up to `max` of the system's entries. False: not laid out as measured.
bool ReadList(std::uintptr_t system, Entry *out, std::uint32_t max, std::uint32_t &count) {
  count = 0;
  __try {
    const auto head = *reinterpret_cast<const ArrayHead *>(system + kListAt);
    if (head.size == 0)
      return true; // empty: its entries pointer is not one
    const auto entries = reinterpret_cast<std::uintptr_t>(head.entries);
    if (head.size > head.capacity || head.capacity > kMaxEntries || entries < 0x10000 ||
        InGameImage(entries))
      return false;
    count = head.size < max ? head.size : max;
    for (std::uint32_t i = 0; i < count; ++i) {
      const auto at = entries + i * kEntrySize;
      out[i].path = *reinterpret_cast<const std::uint64_t *>(at);
      out[i].handle = at + kEntryHandle;
      out[i].resource = *reinterpret_cast<const std::uintptr_t *>(at + kEntryHandle);
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    count = 0;
    return false;
  }
}

// The entry's resource is a scene resource of that path: its category.
bool SceneOf(const Entry &entry, std::int8_t &category) {
  __try {
    if (!entry.resource ||
        static_cast<RED4ext::ISerializable *>(reinterpret_cast<void *>(entry.resource))
                ->GetType() != g_layout.scene ||
        *reinterpret_cast<const std::uint64_t *>(entry.resource + kResourcePath) != entry.path)
      return false;
    category = *reinterpret_cast<const std::int8_t *>(entry.resource + g_layout.category);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// ---- the closing ----

AnyHandle &HandleAt(void *object, std::uint32_t offset) {
  return *reinterpret_cast<AnyHandle *>(static_cast<std::uint8_t *>(object) + offset);
}

// questFactsDBCondition { type = questVarComparison_ConditionType {
// factName "tandem_guest_never" } }: never true (a fact nobody sets, > 0).
AnyHandle MakeNever() {
  auto *condition =
      static_cast<RED4ext::ISerializable *>(g_layout.factsCondition->CreateInstance(true));
  auto *comparison =
      static_cast<RED4ext::ISerializable *>(g_layout.comparison->CreateInstance(true));
  if (!condition || !comparison)
    return {};
  AnyHandle out(condition);
  g_layout.comparison->GetProperty("factName")
      ->SetValue<RED4ext::CString>(comparison, RED4ext::CString("tandem_guest_never"));
  HandleAt(condition, g_layout.conditionType) = AnyHandle(comparison);
  return out;
}

RawHandle RawOf(const AnyHandle &handle) {
  RawHandle raw{};
  std::memcpy(&raw, &handle, sizeof raw);
  return raw;
}

// A slot written field by field (see the top of this file).
void Store(RawHandle *at, const RawHandle &value, bool instanceLast) {
  auto *fields = reinterpret_cast<void *volatile *>(at);
  if (instanceLast) {
    fields[1] = value.refCount;
    std::atomic_signal_fence(std::memory_order_seq_cst);
    fields[0] = value.instance;
  } else {
    fields[0] = value.instance;
    std::atomic_signal_fence(std::memory_order_seq_cst);
    fields[1] = value.refCount;
  }
}

// Every talk choice's condition slot in the scene (none: not laid out so).
std::vector<RawHandle *> SlotsOf(RED4ext::ISerializable *resource) {
  std::vector<RawHandle *> slots;
  auto *graph = HandleAt(resource, g_layout.sceneGraph).GetPtr();
  if (!graph || !graph->GetType()->IsA(g_layout.graph))
    return slots;
  const auto &nodes = *reinterpret_cast<const ArrayHead *>(reinterpret_cast<std::uint8_t *>(graph) +
                                                           g_layout.graphNodes);
  for (std::uint32_t i = 0; i < nodes.size; ++i) {
    auto *node = reinterpret_cast<AnyHandle *>(nodes.entries)[i].GetPtr();
    if (!node || !node->GetType()->IsA(g_layout.choice))
      continue;
    const auto &options = *reinterpret_cast<const ArrayHead *>(
        reinterpret_cast<std::uint8_t *>(node) + g_layout.options);
    for (std::uint32_t k = 0; k < options.size; ++k)
      slots.push_back(reinterpret_cast<RawHandle *>(options.entries + k * g_layout.optionSize +
                                                    g_layout.optionCondition));
  }
  return slots;
}

void Close(const Entry &entry, std::int8_t category) {
  Closed closed{.path = entry.path, .category = category};
  closed.resource = *reinterpret_cast<const AnyHandle *>(entry.handle); // held from here
  if (reinterpret_cast<std::uintptr_t>(closed.resource.GetPtr()) != entry.resource)
    return; // changed under us: met again next time
  const auto never = RawOf(g_never);
  for (auto *slot : SlotsOf(closed.resource.GetPtr())) {
    closed.slots.push_back({slot, *slot});
    Store(slot, never, true);
  }
  log::Info("story choices: {:#x} ({}): {} talk choice(s) closed to our V while our quests wait",
            entry.path, CategoryName(category), closed.slots.size());
  g_met.insert({entry.path, entry.resource});
  if (closed.slots.empty())
    return; // nothing to give back: let it go
  g_closed.push_back(std::move(closed));
}
} // namespace

bool CheckStoryChoices() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  const auto offset = [](RED4ext::CClass *type, const char *name) -> std::uint32_t {
    const auto *property = type ? type->GetProperty(name) : nullptr;
    return property ? property->valueOffset : 0;
  };
  Layout l;
  l.system = rtti->GetClass("scnSceneSystem");
  l.scene = rtti->GetClass("scnSceneResource");
  l.graph = rtti->GetClass("scnSceneGraph");
  l.choice = rtti->GetClass("scnChoiceNode");
  l.factsCondition = rtti->GetClass("questFactsDBCondition");
  l.comparison = rtti->GetClass("questVarComparison_ConditionType");
  auto *option = rtti->GetClass("scnChoiceNodeOption");
  l.category = offset(l.scene, "sceneCategoryTag");
  l.sceneGraph = offset(l.scene, "sceneGraph");
  l.graphNodes = offset(l.graph, "graph");
  l.options = offset(l.choice, "options");
  l.optionSize = option ? option->GetSize() : 0;
  l.optionCondition = offset(option, "questCondition");
  l.conditionType = offset(l.factsCondition, "type");
  const bool sizes = ClassSizeIs(kFeature, "scnSceneSystem", kSystemSize) &&
                     ClassSizeIs(kFeature, "CResource", 0x40);
  const bool layout = sizes && l.system && l.scene && l.graph && l.choice && l.factsCondition &&
                      l.comparison && l.category && l.sceneGraph && l.graphNodes && l.options &&
                      l.optionCondition && l.optionSize >= l.optionCondition + sizeof(RawHandle) &&
                      l.conditionType && offset(l.comparison, "factName");
  if (!layout) {
    FeatureOff(kFeature, "scnSceneSystem, scnSceneResource, scnSceneGraph, scnChoiceNode(Option) "
                         "or the conditions differ from 2.50: a quest's scene under way on a "
                         "guest keeps its talk choices");
    return false;
  }
  g_layout = l;
  g_ok = true;
  FeatureOn(kFeature);
  return true;
}

int KeepStoryChoices() {
  if (!g_ok)
    return -1;
  if (!QuestFrozen()) {
    ReopenStoryChoices();
    return 0;
  }
  if (!g_never) {
    g_never = MakeNever();
    if (!g_never) {
      FeatureOff(kFeature, "the never condition could not be made");
      g_ok = false;
      return -1;
    }
  }
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("scnISceneSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return static_cast<int>(g_closed.size());
  auto *system = engine->framework->gameInstance->GetSystem(type);
  if (!system || !IsSceneSystem(system))
    return static_cast<int>(g_closed.size());
  static std::array<Entry, kBatch> entries; // game thread
  std::uint32_t count = 0;
  if (!ReadList(reinterpret_cast<std::uintptr_t>(system), entries.data(), kBatch, count)) {
    FeatureOff(kFeature, std::format("the scene system's scene list (+{:#x}) is not laid out as "
                                     "on 2.50: a quest's scene under way on a guest keeps its "
                                     "talk choices",
                                     kListAt));
    ReopenStoryChoices();
    g_ok = false;
    return -1;
  }
  for (std::uint32_t i = 0; i < count; ++i) {
    const auto &entry = entries[i];
    if (g_met.contains({entry.path, entry.resource}))
      continue;
    std::int8_t category = -1;
    if (!SceneOf(entry, category))
      continue; // not one (yet): asked again next time
    if (!story::StoryScene(category)) {
      g_met.insert({entry.path, entry.resource});
      continue;
    }
    if (g_closed.size() >= kMaxScenes) {
      if (!std::exchange(g_full, true))
        log::Warn("story choices: more than {} of the story's scenes held: the rest keep their "
                  "talk choices",
                  kMaxScenes);
      continue;
    }
    Close(entry, category);
  }
  return static_cast<int>(g_closed.size());
}

void ReopenStoryChoices() {
  g_met.clear();
  g_full = false;
  if (g_closed.empty())
    return;
  std::size_t given = 0;
  for (auto &closed : g_closed) {
    for (const auto &slot : closed.slots) {
      Store(slot.at, slot.original, false);
      ++given;
    }
    closed.slots.clear();
    closed.resource = {};
  }
  const auto scenes = g_closed.size();
  g_closed.clear();
  log::Info("story choices: {} talk choice(s) of {} scene(s) given back", given, scenes);
}

std::string StoryChoicesReport() {
  std::size_t slots = 0;
  for (const auto &closed : g_closed)
    slots += closed.slots.size();
  return std::format("story choices: {} of the story's scene(s) with their {} talk choice(s) "
                     "closed{}",
                     g_closed.size(), slots, g_ok ? "" : " (feature off)");
}
} // namespace tandem::plugin::engine
