// The host's scene's sections and fades (scenelook.hpp; research
// docs/research/engine/story.md §13.410, read offline on the 2.51 exe
// 3.0.88.65183, not run).
//
// Sections. scnSceneSystem (RTTI size 0x10D0, vtable 0x144914108) keeps at
// +0x50 its listeners' registry: {listener, scene resource path} pairs
// (entries +0x50, u32 count +0x5C, 0x10 each), its running instances, and
// {listener, instance} pairs, under the spin lock at +0xA0. Its vtable slot
// +0x268 (address library 919149358, 0x142de54e0) registers a listener for
// a scene path: (system, path, listener); every running instance of that
// path (instance +0xB8) takes it into its own set (+0x10, count +0x20).
// Slot +0x288 (1463425954, 0x142de5540) takes the same pair out, and
// shrinks the registry by one even when the pair is not there (its move of
// the tail then runs over the array's end): so a pair is taken out only
// while it is seen there. The instance's update (2380012562, 0x142ebb0b0)
// hands each listener of its set the instance, whose first field is the
// DynArray of its events (entries, u32 capacity, u32 size), by the
// listener's vtable slot 1, under the instance's shared lock, on whatever
// thread updates it: so the listener only copies and queues. An event is
// 0x50 bytes: +0x20 the scene's path, +0x30 its kind (0x10: a section),
// +0x40 the section's CName, +0x48 0 entered, 1 left, as the game's own
// listener reads them (questSectionNode_ConditionType's, 732375914,
// 0x142eaa870); the bytes below are its reads and the update's call,
// checked at the startup.
//
// Fades. questRenderFxManagerNodeDefinition (`type`, a handle) whose type
// is a questSetFadeInOut_NodeType (`fadeColor` Color, `duration` Float,
// `fadeIn` Bool), all by RTTI name. The quest hook sees a quest phase's
// nodes; a scene's own quest nodes run another way and are not seen
// (§13.164).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "scenelook.hpp"

#include "tandem/session.hpp"

#include <RED4ext/GameEngine.hpp>
#include <RED4ext/ISerializable.hpp>
#include <RED4ext/RTTISystem.hpp>

#include <windows.h>

#include <atomic>
#include <cstring>
#include <format>
#include <mutex>
#include <utility>

namespace tandem::plugin::engine {
namespace {
constexpr auto kSections = feature::kSceneSections;
constexpr auto kFades = feature::kSceneFades;
constexpr std::uint32_t kSystemSize = 0x10D0;
constexpr std::uint32_t kRegister = 919149358;    // 0x142de54e0, the system's vtable +0x268
constexpr std::uint32_t kUnregister = 1463425954; // 0x142de5540, the system's vtable +0x288
constexpr std::uintptr_t kRegisterSlot = 0x268, kUnregisterSlot = 0x288;
constexpr std::uint32_t kEvents = 732375914;   // questSectionNode_ConditionType's OnEvents
constexpr std::uint32_t kDeliver = 2380012562; // scnSceneInstance's update
constexpr std::uintptr_t kPairs = 0x50;        // the registry's {listener, path} pairs
constexpr std::uint32_t kMaxPairs = 4096, kMaxEvents = 4096;
constexpr std::uintptr_t kEventSize = 0x50, kEventPath = 0x20, kEventKind = 0x30, kEventName = 0x40,
                         kEventLeft = 0x48;
constexpr std::int32_t kKindSection = 0x10;
constexpr std::size_t kMaxQueued = 32;

// The game's code at these offsets of its functions, measured on 2.51.
struct Bytes {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  const char *hex;
};
constexpr Bytes kBytes[] = {
    // lea rdx,[rdx+rdx*4]; shl rdx,4: the events' end, 0x50 an event.
    {"the section condition's walk of the events (0x50 each)", kEvents, 0x0D, "488d149248c1e204"},
    // cmp r10,[rax+0x20]: the event's scene path against the listener's.
    {"the section condition's read of an event's scene (+0x20)", kEvents, 0x25, "4c3b5020"},
    // cmp dword [rax+0x30],0x10; jne: a section's event.
    {"the section condition's read of an event's kind (+0x30)", kEvents, 0x3A, "8378301075"},
    // movups xmm0,[rax+0x40]: the section's name and whether it was left.
    {"the section condition's read of an event's section (+0x40)", kEvents, 0x40, "0f104040"},
    // cmp dword [rsp+0x28],1 (left) ... cmp dword [rsp+0x28],0 (entered).
    {"the section condition's read of a section left (+0x48: 1)", kEvents, 0x6C, "837c242801"},
    {"the section condition's read of a section entered (+0x48: 0)", kEvents, 0x73, "837c242800"},
    // mov rbx,[r14+0x10]; mov eax,[r14+0x20]: the instance's listeners.
    {"the instance update's read of its listeners", kDeliver, 0x4C7, "498b5e10418b4620"},
    // mov rcx,[rbx]; mov rdx,r14; mov rax,[rcx]; call [rax+8]: each one
    // handed the instance by its vtable slot 1.
    {"the instance update's call of a listener", kDeliver, 0x4E0, "488b0b498bd6488b01ff5008"},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// One step only: a hooked function's first bytes are the hook's jump.
std::uintptr_t Follow(std::uintptr_t entry) {
  if (entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9) {
    std::int32_t rel = 0;
    std::memcpy(&rel, reinterpret_cast<const void *>(entry + 1), sizeof rel);
    return entry + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
  }
  return entry;
}

bool Same(const Bytes &bytes) {
  const auto base = Follow(FindAddress(kSections, bytes.what, bytes.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + bytes.offset);
  const std::size_t n = std::strlen(bytes.hex) / 2;
  if (!InGameImage(base + bytes.offset + n - 1))
    return false;
  for (std::size_t i = 0; i < n; ++i) {
    const int high = Nibble(bytes.hex[2 * i]), low = Nibble(bytes.hex[2 * i + 1]);
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      log::Error("scene sections: {} differs from 2.51 at +0x{:X}", bytes.what, bytes.offset + i);
      return false;
    }
  }
  return true;
}

// ---- state ----

std::atomic<bool> g_sectionsOk{false};
std::atomic<bool> g_fadesOk{false};
RED4ext::CClass *g_systemType = nullptr, *g_listenerType = nullptr;
std::uintptr_t g_register = 0, g_unregister = 0;
bool g_vtableChecked = false; // game thread

// The scene we listen to (game thread writes; the listener reads).
std::atomic<std::uint64_t> g_path{0};
void *g_system = nullptr; // where it was registered (game thread)

// Fades by RTTI.
RED4ext::CClass *g_fxNode = nullptr, *g_fadeType = nullptr;
std::uint32_t g_typeAt = 0, g_colorAt = 0, g_durationAt = 0, g_fadeInAt = 0;

// Heard, any thread; taken on the game thread. No engine call under it.
std::mutex g_lock;
std::vector<SectionHeard> g_sections;
std::vector<FadeHeard> g_fades;
std::uint32_t g_sectionsHeard = 0, g_fadesHeard = 0, g_dropped = 0;

// ---- our listener: a vtable of our own, slot 1 the events ----

struct Raw {
  std::uint64_t section;
  bool entered;
};
constexpr int kBatch = 16;

// The instance's events of a section of `path`. -1: not laid out as measured.
int ReadSections(const void *instance, std::uint64_t path, Raw *out) {
  __try {
    const auto *head = static_cast<const std::uint8_t *>(instance);
    const auto entries = *reinterpret_cast<const std::uintptr_t *>(head);
    const auto size = *reinterpret_cast<const std::uint32_t *>(head + 0xC);
    if (size == 0)
      return 0;
    if (size > kMaxEvents || entries < 0x10000)
      return -1;
    int n = 0;
    for (std::uint32_t i = 0; i < size && n < kBatch; ++i) {
      const auto event = entries + i * kEventSize;
      if (*reinterpret_cast<const std::int32_t *>(event + kEventKind) != kKindSection ||
          *reinterpret_cast<const std::uint64_t *>(event + kEventPath) != path)
        continue;
      out[n].section = *reinterpret_cast<const std::uint64_t *>(event + kEventName);
      out[n].entered = *reinterpret_cast<const std::uint32_t *>(event + kEventLeft) == 0;
      ++n;
    }
    return n;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return -1;
  }
}

std::atomic<std::uint32_t> g_unreadable{0};

void *ListenerType(void *) { return g_listenerType; }
void *ListenerEvents(void *, void *instance) {
  const auto path = g_path.load(std::memory_order_relaxed);
  if (path == 0 || !instance)
    return nullptr;
  Raw raw[kBatch];
  const int n = ReadSections(instance, path, raw);
  if (n < 0) {
    g_unreadable.fetch_add(1, std::memory_order_relaxed);
    return nullptr;
  }
  if (n == 0)
    return nullptr;
  const auto now = net::NowUs();
  std::lock_guard lock(g_lock);
  for (int i = 0; i < n; ++i) {
    ++g_sectionsHeard;
    if (g_sections.size() >= kMaxQueued) {
      ++g_dropped;
      continue;
    }
    g_sections.push_back({path, raw[i].section, raw[i].entered, now});
  }
  return nullptr;
}
void *ListenerNothing(void *self, void *) { return self; }

// Slot 0 answers a type, slot 1 hears, the rest do nothing (only slot 1 is
// called: the update's call above).
const void *const kListenerVtable[8] = {reinterpret_cast<const void *>(&ListenerType),
                                        reinterpret_cast<const void *>(&ListenerEvents),
                                        reinterpret_cast<const void *>(&ListenerNothing),
                                        reinterpret_cast<const void *>(&ListenerNothing),
                                        reinterpret_cast<const void *>(&ListenerNothing),
                                        reinterpret_cast<const void *>(&ListenerNothing),
                                        reinterpret_cast<const void *>(&ListenerNothing),
                                        reinterpret_cast<const void *>(&ListenerNothing)};
struct Listener {
  const void *const *vtable;
};
Listener g_listener{kListenerVtable}; // for the plugin's whole life: never freed

// ---- guarded engine reads and calls ----

bool IsSceneSystem(void *system) {
  __try {
    return static_cast<RED4ext::ISerializable *>(system)->GetType() == g_systemType;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

std::uintptr_t SlotOf(void *system, std::uintptr_t slot) {
  __try {
    const auto vtable = *static_cast<const std::uintptr_t *>(system);
    return *reinterpret_cast<const std::uintptr_t *>(vtable + slot);
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return 0;
  }
}

// Our pair is in the registry. -1: the registry is not laid out as measured.
int Registered(void *system, std::uint64_t path) {
  __try {
    const auto *head = static_cast<const std::uint8_t *>(system) + kPairs;
    const auto entries = *reinterpret_cast<const std::uintptr_t *>(head);
    const auto size = *reinterpret_cast<const std::uint32_t *>(head + 0xC);
    if (size == 0)
      return 0;
    if (size > kMaxPairs || entries < 0x10000)
      return -1;
    for (std::uint32_t i = 0; i < size; ++i) {
      const auto *pair = reinterpret_cast<const std::uint64_t *>(entries + i * 0x10);
      if (pair[0] == reinterpret_cast<std::uint64_t>(&g_listener) && pair[1] == path)
        return 1;
    }
    return 0;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return -1;
  }
}

using RegisterFn = void (*)(void *system, std::uint64_t path, void *listener);
bool Call(std::uintptr_t fn, void *system, std::uint64_t path) {
  __try {
    reinterpret_cast<RegisterFn>(fn)(system, path, &g_listener);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

void *SceneSystem() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("scnISceneSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  auto *system = engine->framework->gameInstance->GetSystem(type);
  return system && IsSceneSystem(system) ? system : nullptr;
}

void Off(std::string_view why) {
  g_sectionsOk = false;
  g_path = 0;
  g_system = nullptr;
  FeatureOff(kSections, why);
}

// Fades: the node's fade, if it is one. False: not a fade node, or unreadable.
bool ReadFade(void *node, FadeHeard &out) {
  __try {
    auto *type = static_cast<RED4ext::ISerializable *>(node)->GetType();
    if (type != g_fxNode)
      return false;
    auto *fade = *reinterpret_cast<RED4ext::ISerializable *const *>(
        static_cast<const std::uint8_t *>(node) + g_typeAt);
    if (!fade || !fade->GetType() || !fade->GetType()->IsA(g_fadeType))
      return false;
    const auto *at = reinterpret_cast<const std::uint8_t *>(fade);
    std::memcpy(out.color.data(), at + g_colorAt, 4);
    std::memcpy(&out.seconds, at + g_durationAt, sizeof out.seconds);
    out.in = *(at + g_fadeInAt) != 0;
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}
} // namespace

bool CheckSceneSections() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_systemType = rtti->GetClass("scnSceneSystem");
  g_listenerType = rtti->GetClass("ISerializable");
  g_register =
      Follow(FindAddress(kSections, "the scene system's listener registration", kRegister));
  g_unregister = Follow(FindAddress(kSections, "the scene system's listener removal", kUnregister));
  bool code = g_register && g_unregister;
  for (const auto &bytes : kBytes)
    code = Same(bytes) && code; // every mismatch named at once
  const bool size = ClassSizeIs(kSections, "scnSceneSystem", kSystemSize);
  if (!code || !size || !g_systemType) {
    Off("the scene system's listeners differ from 2.51: a watching guest is not told which "
        "section of the host's scene plays");
    return false;
  }
  g_sectionsOk = true;
  FeatureOn(kSections);
  return true;
}

bool CheckSceneFades() {
  auto *rtti = RED4ext::CRTTISystem::Get();
  g_fxNode = rtti->GetClass("questRenderFxManagerNodeDefinition");
  g_fadeType = rtti->GetClass("questSetFadeInOut_NodeType");
  const auto offset = [](RED4ext::CClass *type, const char *name) -> std::uint32_t {
    const auto *property = type ? type->GetProperty(name) : nullptr;
    return property ? property->valueOffset : 0;
  };
  g_typeAt = offset(g_fxNode, "type");
  g_colorAt = offset(g_fadeType, "fadeColor");
  g_durationAt = offset(g_fadeType, "duration");
  g_fadeInAt = offset(g_fadeType, "fadeIn");
  if (!g_fxNode || !g_fadeType || !g_typeAt || !g_colorAt || !g_durationAt || !g_fadeInAt) {
    FeatureOff(kFades, "questRenderFxManagerNodeDefinition or questSetFadeInOut_NodeType differ "
                       "from 2.51: a watching guest does not see the host's scene fade");
    return false;
  }
  g_fadesOk = true;
  FeatureOn(kFades);
  return true;
}

void FollowSceneSections(std::uint64_t path) {
  if (!g_sectionsOk.load())
    return;
  if (path == g_path.load() && (path == 0 || g_system))
    return;
  auto *system = SceneSystem();
  if (system && !g_vtableChecked) {
    g_vtableChecked = true;
    const auto add = Follow(SlotOf(system, kRegisterSlot));
    const auto take = Follow(SlotOf(system, kUnregisterSlot));
    if (add != g_register || take != g_unregister) {
      Off(std::format("the scene system's vtable (+{:#x} {:#x}, +{:#x} {:#x}) is not 2.51's: a "
                      "watching guest is not told which section of the host's scene plays",
                      kRegisterSlot, add, kUnregisterSlot, take));
      return;
    }
  }
  // The old scene let go: only a pair the registry still holds, and only in
  // the system it was given to (a removal of a pair not there breaks it).
  const auto old = g_path.exchange(0);
  if (old != 0 && g_system && g_system == system) {
    const int there = Registered(system, old);
    if (there < 0) {
      Off("the scene system's listener registry is not laid out as on 2.51: a watching guest is "
          "not told which section of the host's scene plays");
      return;
    }
    if (there == 1 && !Call(g_unregister, system, old))
      log::Warn("scene sections: letting {:#x} go failed", old);
    else if (there == 0)
      log::Info("scene sections: {:#x} was no longer listened to (the registry was cleared)", old);
  }
  g_system = nullptr;
  if (path == 0 || !system)
    return;
  const int there = Registered(system, path);
  if (there < 0) {
    Off("the scene system's listener registry is not laid out as on 2.51: a watching guest is "
        "not told which section of the host's scene plays");
    return;
  }
  // Set before the registration: an instance may hear at once.
  g_path = path;
  if (there == 0 && !Call(g_register, system, path)) {
    g_path = 0;
    Off("the scene system's listener registration failed: a watching guest is not told which "
        "section of the host's scene plays");
    return;
  }
  g_system = system;
  log::Info("scene sections: listening to {:#x}", path);
}

std::vector<SectionHeard> TakeSceneSections() {
  if (const auto bad = g_unreadable.exchange(0); bad > 0)
    log::Warn("scene sections: {} delivery(ies) not laid out as on 2.51 (skipped)", bad);
  std::lock_guard lock(g_lock);
  return std::exchange(g_sections, {});
}

void ObserveFade(void *node) {
  if (!node || !g_fadesOk.load(std::memory_order_relaxed))
    return;
  FadeHeard fade;
  if (!ReadFade(node, fade))
    return;
  fade.atUs = net::NowUs();
  std::lock_guard lock(g_lock);
  ++g_fadesHeard;
  if (g_fades.size() >= kMaxQueued) {
    ++g_dropped;
    return;
  }
  g_fades.push_back(fade);
}

std::vector<FadeHeard> TakeFades() {
  std::lock_guard lock(g_lock);
  return std::exchange(g_fades, {});
}

std::string SceneLookReport() {
  std::lock_guard lock(g_lock);
  return std::format("sections {} ({} heard), fades {} ({} heard), {} dropped",
                     g_sectionsOk.load() ? std::format("on, listening to {:#x}", g_path.load())
                                         : std::string("off"),
                     g_sectionsHeard, g_fadesOk.load() ? "on" : "off", g_fadesHeard, g_dropped);
}
} // namespace tandem::plugin::engine
