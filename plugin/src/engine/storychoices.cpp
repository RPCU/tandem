// The talk choices a frozen guest's V is not offered (storychoices.hpp;
// research docs/research/engine/story.md §13.251, §13.252; 2.51: §13.256).
//
// A scene's choice node, once the scene reaches it, runs as its own object
// (no RTTI; its vtable 0x14492b3e0 on 2.51, 2.50: 0x14313e4a8): a copy of
// the definition's options (+0x90, 0xA8 each), their set as a bit mask
// (+0xC0, bit k: option k), its node id (+0x68) and its condition manager
// (+0xF0), which knows the scene's resource path (+0x08) and points back at
// the node (+0x30). Its conditions are registered from the copy when it
// attaches to its actor and read at every update by the options pass
// (address library 0xD34E2E8C, 0x142f2c760 on 2.51, 2.50: `sub_140d701c0`),
// which walks the mask's options alone and publishes the hub's change. A
// definition changed later is never read again by a node already running
// (Fool on the Hill's mural option at Viktor's, waiting
// since the save's load, 2026-12-06 22:31): so the pass is hooked, and on a
// frozen guest it runs with the options our V may not take left out of the
// mask (core conversations::OfferedChoices), the mask put back right after.
// Nothing registered changes; the first pass after the freeze shows them all
// again. The node and its manager are checked at each pass (the manager's
// back pointer, the vtable in the game's image); the pass's code at the
// startup (its read of the shown set and its walk of the mask, measured on
// 2.51; every offset above as on 2.50, re-read offline on the 2.51 exe).
//
// Which scenes are the story's: the scene system's list of its scene
// resources, scnSceneSystem (RTTI size 0x10D0) +0x118, a DynArray (entries,
// u32 capacity, u32 size) of 0x30-byte entries: +0x00 the resource's path
// hash, +0x18 Handle<scnSceneResource> (measured on two 2.50 games, §13.251;
// the same array in 2.51's code, its destructor 0x142094600, §13.256),
// each one's own category (core story::StoryScene), read on the game thread
// every few seconds of a freeze; the side characters' scenes by their table
// (core conversations).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "../regions.hpp"
#include "access.hpp"
#include "quests.hpp"
#include "storychoices.hpp"

#include "tandem/conversations.hpp"
#include "tandem/story.hpp"

#include <RED4ext/GameEngine.hpp>
#include <RED4ext/ISerializable.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <array>
#include <atomic>
#include <bit>
#include <cstring>
#include <format>
#include <map>
#include <mutex>
#include <set>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kStoryChoices;
constexpr std::uint32_t kOptionsPass = 0xD34E2E8C; // 0x142f2c760 on 2.51 (2.50: sub_140d701c0)
constexpr std::uint32_t kSystemSize = 0x10D0;
constexpr std::uintptr_t kListAt = 0x118, kEntrySize = 0x30, kEntryHandle = 0x18;
constexpr std::uint32_t kMaxEntries = 4096;
// CResource.path (CResource is 0x40; 2.51 dropped the property's description:
// its GetPath, vtable slot 24, still reads +0x30, research story.md §13.256)
constexpr std::uintptr_t kResourcePath = 0x30;
constexpr std::uint32_t kBatch = 512; // entries read per pass
// The running choice node and its condition manager (§13.252).
constexpr std::uintptr_t kNodeId = 0x68, kNodeMask = 0xC0, kNodeManager = 0xF0;
constexpr std::uintptr_t kManagerPath = 0x08, kManagerNode = 0x30;
// The pass's own read of the shown set and its walk of the mask, at these
// offsets of its code, measured on 2.51: mov edi, [rcx+0xC4] at +0x29; add
// rcx, 0xC0 at +0x37 (the mask's address, handed to the bit walk that reads
// it at each option: 0x141aca0b0). 2.50: mov ebx, [rcx+0xC4] at +0x22, mov
// eax, [rcx+0xC0] at +0x4C.
constexpr std::array<std::uint8_t, 6> kReadShown{0x8B, 0xB9, 0xC4, 0x00, 0x00, 0x00};
constexpr std::array<std::uint8_t, 7> kReadMask{0x48, 0x81, 0xC1, 0xC0, 0x00, 0x00, 0x00};
constexpr std::uintptr_t kReadShownAt = 0x29, kReadMaskAt = 0x37;

using PassFn = void *(*)(std::uint8_t *node, void *out, void *update, void *context);
PassFn g_original = nullptr;
void *g_target = nullptr;
bool g_installed = false;

RED4ext::CClass *g_systemType = nullptr, *g_sceneType = nullptr;
std::uint32_t g_category = 0; // scnSceneResource.sceneCategoryTag
std::atomic<bool> g_ok{false};
std::atomic<bool> g_frozen{false}; // the pass leaves options out
std::atomic<int> g_mismatch{0};    // nodes not laid out as measured (the pass's thread)

// Shared with the pass (any thread): the story's scenes by path, and the
// nodes met. No engine call under the lock.
std::mutex g_lock;
std::map<std::uint64_t, std::int8_t> g_story; // path -> category
struct Met {
  std::uint64_t path = 0;
  std::uint32_t node = 0;
  std::uint32_t closed = 0; // options left out
  std::uint32_t left = 0;   // options still offered (0: an empty hub, which the
                            // game may still show in place of another's)
  bool logged = false;
  // First met while our V was on its way (a teleport not settled): whether
  // a hub that never showed was met mid-move (pair-listen-vendor 214656,
  // 2026-12-21: Viktor's node 840 ran 50 ms into a teleport, no hub up).
  bool onItsWay = false;
};
std::vector<Met> g_met;
constexpr std::size_t kMaxMet = 256;

std::set<std::uint64_t> g_decided; // game thread: paths whose category is read

struct ArrayHead {
  std::uint8_t *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};

struct Entry {
  std::uint64_t path = 0;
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

bool IsSceneSystem(void *system) {
  __try {
    return static_cast<RED4ext::ISerializable *>(system)->GetType() == g_systemType;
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
                ->GetType() != g_sceneType ||
        *reinterpret_cast<const std::uint64_t *>(entry.resource + kResourcePath) != entry.path)
      return false;
    category = *reinterpret_cast<const std::int8_t *>(entry.resource + g_category);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// The running node's scene, id and options' set; false when it is not laid
// out as measured (its manager not yet made: no pass runs before it is).
bool NodeOf(const std::uint8_t *node, std::uint64_t &path, std::uint32_t &id, std::uint32_t &mask) {
  __try {
    const auto vtable = *reinterpret_cast<const std::uintptr_t *>(node);
    const auto manager = *reinterpret_cast<const std::uintptr_t *>(node + kNodeManager);
    if (!InGameImage(vtable) || manager < 0x10000 ||
        *reinterpret_cast<const std::uintptr_t *>(manager + kManagerNode) !=
            reinterpret_cast<std::uintptr_t>(node))
      return false;
    path = *reinterpret_cast<const std::uint64_t *>(manager + kManagerPath);
    id = *reinterpret_cast<const std::uint32_t *>(node + kNodeId);
    mask = *reinterpret_cast<const std::uint32_t *>(node + kNodeMask);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool CodeIs(std::uintptr_t at, const std::uint8_t *expected, std::size_t size) {
  __try {
    return std::memcmp(reinterpret_cast<const void *>(at), expected, size) == 0;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// ---- the pass (the scene system's thread) ----

// A node met: logged again when what it offers changes.
void Note(std::uint64_t path, std::uint32_t id, std::uint32_t closed, std::uint32_t left) {
  const bool onItsWay = Regions::Get().OnItsWay(); // (its own lock, before ours)
  std::lock_guard _(g_lock);
  for (auto &met : g_met)
    if (met.path == path && met.node == id) {
      if (met.closed != closed || met.left != left)
        met.logged = false;
      met.closed = closed;
      met.left = left;
      return;
    }
  if (g_met.size() < kMaxMet)
    g_met.push_back({path, id, closed, left, false, onItsWay});
}

// alone: nothing: it changes a node's choices only while the story is frozen (g_frozen).
void *Pass(std::uint8_t *node, void *out, void *update, void *context) {
  if (!g_frozen.load(std::memory_order_acquire) || !node)
    return g_original(node, out, update, context);
  std::uint64_t path = 0;
  std::uint32_t id = 0, mask = 0;
  if (!NodeOf(node, path, id, mask)) {
    g_mismatch.fetch_add(1, std::memory_order_relaxed);
    return g_original(node, out, update, context);
  }
  bool story = false;
  {
    std::lock_guard _(g_lock);
    story = g_story.contains(path);
  }
  const auto offered = conversations::OfferedChoices(mask, true, story, path, id);
  if (offered == mask)
    return g_original(node, out, update, context);
  auto *field = reinterpret_cast<volatile std::uint32_t *>(node + kNodeMask);
  *field = offered;
  auto *result = g_original(node, out, update, context);
  *field = mask;
  Note(path, id, static_cast<std::uint32_t>(std::popcount(mask & ~offered)),
       static_cast<std::uint32_t>(std::popcount(offered)));
  return result;
}
} // namespace

bool InstallStoryChoices(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_target = Find<void *>(kFeature, "the choice node's options pass", kOptionsPass);
  if (!g_target)
    return false;
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&Pass),
                            reinterpret_cast<void **>(&g_original))) {
    FeatureOff(kFeature, "could not hook the choice node's options pass");
    g_target = nullptr;
    return false;
  }
  g_installed = true;
  return true;
}

void RemoveStoryChoices(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_frozen = false;
  if (g_target)
    sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
}

bool CheckStoryChoices() {
  // Without the freeze (tandem.ini quest_freeze = off) nothing is closed:
  // the freeze's own entry says so.
  if (!g_installed) {
    if (!FeatureIsOff(kFeature))
      FeatureNotAsked(kFeature, "tandem.ini quest_freeze = off");
    return false;
  }
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_systemType = rtti->GetClass("scnSceneSystem");
  g_sceneType = rtti->GetClass("scnSceneResource");
  const auto *category = g_sceneType ? g_sceneType->GetProperty("sceneCategoryTag") : nullptr;
  g_category = category ? category->valueOffset : 0;
  const auto target = reinterpret_cast<std::uintptr_t>(g_target);
  const bool code = CodeIs(target + kReadShownAt, kReadShown.data(), kReadShown.size()) &&
                    CodeIs(target + kReadMaskAt, kReadMask.data(), kReadMask.size());
  const bool sizes = ClassSizeIs(kFeature, "scnSceneSystem", kSystemSize) &&
                     ClassSizeIs(kFeature, "CResource", 0x40);
  if (!code || !sizes || !g_systemType || !g_sceneType || !g_category) {
    FeatureOff(kFeature, code ? "scnSceneSystem or scnSceneResource differ from 2.51: a quest's "
                                "scene under way on a guest keeps its talk choices"
                              : "the choice node's options pass is not the one measured on 2.51: "
                                "a quest's scene under way on a guest keeps its talk choices");
    return false;
  }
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
  if (const auto bad = g_mismatch.exchange(0); bad > 0) {
    FeatureOff(kFeature, std::format("{} running choice node(s) not laid out as on 2.51 (their "
                                     "manager's back pointer): a quest's scene under way on a "
                                     "guest keeps its talk choices",
                                     bad));
    ReopenStoryChoices();
    g_ok = false;
    return -1;
  }
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("scnISceneSystem");
  std::size_t scenes = 0;
  if (engine && engine->framework && engine->framework->gameInstance && type) {
    auto *system = engine->framework->gameInstance->GetSystem(type);
    if (system && IsSceneSystem(system)) {
      static std::array<Entry, kBatch> entries; // game thread
      std::uint32_t count = 0;
      if (!ReadList(reinterpret_cast<std::uintptr_t>(system), entries.data(), kBatch, count)) {
        FeatureOff(kFeature,
                   std::format("the scene system's scene list (+{:#x}) is not laid out as on "
                               "2.51: a quest's scene under way on a guest keeps its talk choices",
                               kListAt));
        ReopenStoryChoices();
        g_ok = false;
        return -1;
      }
      for (std::uint32_t i = 0; i < count; ++i) {
        const auto &entry = entries[i];
        if (g_decided.contains(entry.path))
          continue;
        std::int8_t category = -1;
        if (!SceneOf(entry, category))
          continue; // not one (yet): asked again next time
        g_decided.insert(entry.path);
        if (!story::StoryScene(category))
          continue;
        {
          std::lock_guard _(g_lock);
          g_story.emplace(entry.path, category);
        }
        log::Info("story choices: {:#x} ({}): its talk choices closed to our V while our quests "
                  "wait",
                  entry.path, CategoryName(category));
      }
    }
  }
  g_frozen.store(true, std::memory_order_release);
  // The nodes the pass met since: one line each (outside the lock).
  std::vector<Met> fresh;
  {
    std::lock_guard _(g_lock);
    scenes = g_story.size();
    for (auto &met : g_met)
      if (!met.logged) {
        met.logged = true;
        fresh.push_back(met);
      }
  }
  for (const auto &met : fresh) {
    const auto *side = conversations::Find(met.path);
    log::Info("story choices: {:#x} ({}) choice node {}: {} talk choice(s) closed to our V while "
              "our quests wait, {} left{}{}",
              met.path, side ? side->name : std::string_view("the story's"), met.node, met.closed,
              met.left, met.left ? "" : " (its hub empty, the node still running)",
              met.onItsWay ? "; first met while our V was on its way (a move not settled)" : "");
  }
  return static_cast<int>(scenes);
}

void ReopenStoryChoices() {
  g_frozen.store(false, std::memory_order_release);
  g_decided.clear();
  std::size_t scenes = 0, nodes = 0;
  {
    std::lock_guard _(g_lock);
    scenes = g_story.size();
    nodes = g_met.size();
    g_story.clear();
    g_met.clear();
  }
  if (scenes || nodes)
    log::Info("story choices: the talk choices of {} scene(s) ({} choice node(s) met) given back",
              scenes, nodes);
}

std::string StoryChoicesReport() {
  std::lock_guard _(g_lock);
  std::uint32_t closed = 0, empty = 0;
  for (const auto &met : g_met) {
    closed += met.closed;
    empty += met.left == 0;
  }
  return std::format("story choices: {} of the story's scene(s), {} choice node(s) met ({} left "
                     "with an empty hub), {} talk choice(s) closed{}",
                     g_story.size(), g_met.size(), empty, closed, g_ok ? "" : " (feature off)");
}
} // namespace tandem::plugin::engine
