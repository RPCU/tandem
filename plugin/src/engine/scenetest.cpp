// (test) A scene started by the scene system's own entry, outside any quest:
// docs/research/engine/story.md §13.180 (read from the 2.50 exe, re-read on
// 2.51's; how the TV starts its scenes, `GlobalTvSystem_PlayScene`
// 0x1432868a0 (hash 3398506835), and the cut multiplayer's client,
// 0x142dafb20 (hash 3618381882), which this follows call for call).
// Addresses are 2.51's.
//
//   CreateSceneInstance (scnSceneSystem vtable +0x230, 0x142de3d30):
//     (system, out scnSceneInstanceId, u64 resource path, u64 owner,
//      params*, extra* (0x38 bytes, zero), u8 (unread by both callers),
//      out CString error) -> out
//   params: built by its constructor (0x1439aa8f0, (params, u16 0x100)),
//     the entry point's name inserted in the set at +0x58 (0x1439acc60,
//     (set, out 16 bytes, &{CName, u32 0})), +0xB8 |= 1; its destructor
//     0x1427975c0. The extra's three handles (+0x20, +0x10, +0) released
//     one by one (2.51 inlines the extra's destructor, 0x1401d6f78 on 2.50).
//   requests (vtable +0x1b0, 0x141c8f440): (system, &instance id,
//     &{u64 kind, const char *label, 0, 0}, 0): 1 prepare, 2 start, 6 end.
//   casting (test 3): the dispatcher 0x142dbfe30 (casting, actor entry: its
//     id u32 at +0, its acquisition plan i32 at +0x28, …) -> bool, calls the
//     bind 0x142dc05c0 (casting, performer: id at +0, &resolved {i32 kind,
//     2 = an entity; EntityID u64 at +8}, u8, …) for each actor found.
// Every call goes through the system's own vtable, after checking that its
// slots are these functions: another build turns the feature off.
//
// The end request (6) does not end a running scene (§13.180): what the
// scene holds stays held. Its own clock pauses (questPauseTime_NodeType
// {pause, source}, in a scnQuestNode's questTimeManagerNodeDefinition) are
// given back by the stop, by name through the time system's SetPausedState
// (time.md §13.442; its handler reads a Bool and a CName off the frame, its
// RTTI lists neither: native_call.hpp). q101_07c_johnny_triggers pauses by
// q101_player and unpauses at a node the cut scene never reached: the clock
// stood still after the stop (story-noreturn-pl, story-scene-play,
// 2026-12-22). A screen the scene opened (a ripperdoc's) is closed first by
// SceneTest.reds, its own close giving back its stop of the world.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "native_call.hpp"
#include "scenes.hpp"
#include "scenetest.hpp"

#include <RED4ext/CName.hpp>
#include <RED4ext/CString.hpp>
#include <RED4ext/GameEngine.hpp>
#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/ResourceLoader.hpp>
#include <RED4ext/ResourcePath.hpp>
#include <RED4ext/Scripting/Natives/Generated/scn/SceneResource.hpp>

#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <format>
#include <mutex>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kSceneTest;
// A scene whose node ran within this is playing (ScenePlay refuses it).
constexpr std::uint32_t kPlaysAlreadyMs = 10000;

// Address-library hashes, measured on 2.51. 2.51 inlines three small
// functions 2.50 had: the params' constructor wrapper (2.50: 446828003, which
// passed 0x100), the entry point's setter (2.50: 3259568574, which passed a
// scratch out) and the extra's destructor (2.50: 731975264); the functions
// they called are used instead, with what they passed.
constexpr std::uint32_t kCreate = 171003153;       // CreateSceneInstance, the vtable's
constexpr std::uint32_t kRequest = 2083726687;     // the request queue, the vtable's
constexpr std::uint32_t kParamsCtor = 723851351;   // the create params' constructor
constexpr std::uint32_t kParamsDtor = 449252836;   // and destructor
constexpr std::uint32_t kEntryInsert = 1911699085; // the entry point into the set at +0x58
constexpr std::uint32_t kDispatch = 3969919645;    // one actor acquired, by its plan
constexpr std::uint32_t kBind = 2566022476;        // the acquired entity bound to it
constexpr std::uint32_t kLoad = 2365013187;        // ResourceLoader_IssueLoadingRequest
constexpr std::uint32_t kCreateSlot = 0x230, kRequestSlot = 0x1b0;
constexpr std::uint32_t kEntryAt = 0x58, kFlagsAt = 0xB8;
constexpr std::uint16_t kParamsMode = 0x100; // the constructor's second argument (+0xBC)
// The extra's handles (as 2.51's callers release them, last first).
constexpr std::uint32_t kExtraHandles[] = {0x20, 0x10, 0};
// The handle release, read out of the params' destructor: its call right
// after `lea rcx, [rbx+0x78]` (48 8D 4B 78 E8 rel32; at +0x2d on 2.51, +0x32
// on 2.50: 0x140a73b80, 0x1401a1a68), the same function 2.51's callers
// release the extra's handles with.
constexpr std::uint8_t kReleaseCall[] = {0x48, 0x8D, 0x4B, 0x78, 0xE8};
constexpr std::size_t kReleaseScan = 0x60;
// An owner hash no quest phase uses: "tand" and a play counter.
constexpr std::uint64_t kOwnerBase = 0x74616e6400000000ull;
constexpr const char *kLabel = "TandemSceneTest";

struct InstanceId { // scnSceneInstanceId (0x20)
  std::uint64_t scene = 0, owner = 0;
  std::uint8_t internal = 0;
  std::uint8_t pad[7] = {};
  std::uint64_t hash = 0;
};
static_assert(sizeof(InstanceId) == 0x20);
struct Request {
  std::uint64_t kind;
  const char *label;
  std::uint64_t zero[2];
};
struct EntryName {
  std::uint64_t name;
  std::uint32_t zero, pad;
};

using CreateFn = InstanceId *(*)(void *system, InstanceId *out, std::uint64_t resource,
                                 std::uint64_t owner, void *params, void *extra,
                                 std::uint8_t unread, RED4ext::CString *error);
using RequestFn = void (*)(void *system, const InstanceId *id, const Request *request,
                           std::uint32_t);
using ObjectFn = void *(*)(void *object);
using CtorFn = void *(*)(void *params, std::uint16_t mode);
using EntryInsertFn = void (*)(void *set, void *out, const EntryName *name);
using ReleaseFn = void (*)(void *handle);
using DispatchFn = std::uint8_t (*)(void *casting, void *actor, void *more);
using BindFn = void (*)(void *casting, std::int32_t *performer, std::int32_t *resolved,
                        std::uint8_t found, void *spec, void *more);
using LoadFn = std::uintptr_t (*)(RED4ext::ResourceLoader *,
                                  RED4ext::SharedPtr<RED4ext::ResourceToken<>> &,
                                  const RED4ext::ResourceRequest &);

std::uintptr_t g_create = 0, g_request = 0;
CtorFn g_paramsCtor = nullptr;
ObjectFn g_paramsDtor = nullptr;
ReleaseFn g_release = nullptr;
EntryInsertFn g_entryInsert = nullptr;
LoadFn g_load = nullptr;

// The function behind a jump stub (2.51's address list points some hashes
// at a lone `jmp rel32` in front of the body); the address itself otherwise.
std::uintptr_t FollowStub(std::uintptr_t at) { return CodeOf(at); }

// The handle release the params' destructor calls (kReleaseCall), 0 when
// its code is not as measured.
std::uintptr_t ReleaseOf(std::uintptr_t dtor) {
  const auto body = FollowStub(dtor);
  if (!InGameImage(body) || !InGameImage(body + kReleaseScan + 4))
    return 0;
  const auto *code = reinterpret_cast<const std::uint8_t *>(body);
  for (std::size_t i = 0; i + sizeof kReleaseCall + 4 <= kReleaseScan; ++i) {
    if (std::memcmp(code + i, kReleaseCall, sizeof kReleaseCall) != 0)
      continue;
    std::int32_t rel = 0;
    std::memcpy(&rel, code + i + sizeof kReleaseCall, sizeof rel);
    const auto target = body + i + sizeof kReleaseCall + 4 + rel;
    return InGameImage(target) ? target : 0;
  }
  return 0;
}

void LoadByPath(RED4ext::ResourceLoader *loader,
                RED4ext::SharedPtr<RED4ext::ResourceToken<>> &token, std::uint64_t path) {
  // The request 2.50's by-path wrapper built (the SDK's defaults).
  RED4ext::ResourceRequest request;
  request.path = RED4ext::ResourcePath(path);
  g_load(loader, token, request);
}
bool g_asked = false; // tandem.ini scene_test (set at load)
bool g_ok = false;    // CheckSceneTest passed

// Game thread only: our last play.
InstanceId g_last;
std::uint64_t g_lastResource = 0, g_lastOwner = 0;
std::uint32_t g_plays = 0;
RED4ext::SharedPtr<RED4ext::ResourceToken<>> g_info; // kept loaded while asked about
std::uint64_t g_infoPath = 0;

// Casting (any thread: the scene system may acquire actors on a job).
DispatchFn g_dispatchOriginal = nullptr;
BindFn g_bindOriginal = nullptr;
void *g_dispatchTarget = nullptr, *g_bindTarget = nullptr;
std::atomic_bool g_castLog{false};
std::atomic<std::uint64_t> g_hand{0};
thread_local std::int32_t t_plan = -1;
thread_local std::uint32_t t_actor = 0;
std::mutex g_castLock; // g_cast only; nothing called under it
std::vector<std::uint64_t> g_cast;

// The scene system, its vtable's two slots checked.
void *SceneSystem(std::string &why) {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("scnISceneSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type) {
    why = "no game";
    return nullptr;
  }
  void *system = engine->framework->gameInstance->GetSystem(type);
  if (!system) {
    why = "no scene system";
    return nullptr;
  }
  const auto vtable = *static_cast<const std::uintptr_t *>(system);
  if (!InGameImage(vtable)) {
    why = "its vtable is not in the game's image";
    return nullptr;
  }
  const auto create = *reinterpret_cast<const std::uintptr_t *>(vtable + kCreateSlot);
  const auto request = *reinterpret_cast<const std::uintptr_t *>(vtable + kRequestSlot);
  if (FollowStub(create) != FollowStub(g_create) || FollowStub(request) != FollowStub(g_request)) {
    why = std::format("its vtable slots differ from 2.51 (+{:#x} {:#x}, +{:#x} {:#x})", kCreateSlot,
                      create, kRequestSlot, request);
    return nullptr;
  }
  return system;
}

// ---- guarded engine calls (no C++ objects with destructors in __try) ----

// The params and the extra live in the caller's buffers; error is a CString.
bool CallCreate(void *system, InstanceId *out, std::uint64_t resource, std::uint64_t owner,
                std::uint64_t entry, std::uint8_t *params, std::uint8_t *extra,
                RED4ext::CString *error, std::uint32_t &faultAt) {
  faultAt = 0;
  __try {
    g_paramsCtor(params, kParamsMode);
    faultAt = 1;
    if (entry) {
      const EntryName name{entry, 0, 0};
      alignas(8) std::uint8_t inserted[16] = {}; // {where, whether new}: unread
      g_entryInsert(params + kEntryAt, inserted, &name);
    }
    *reinterpret_cast<std::uint32_t *>(params + kFlagsAt) |= 1;
    faultAt = 2;
    const auto create =
        *reinterpret_cast<const CreateFn *>(*static_cast<std::uintptr_t *>(system) + kCreateSlot);
    create(system, out, resource, owner, params, extra, 0, error);
    faultAt = 3;
    for (const auto at : kExtraHandles)
      g_release(extra + at);
    g_paramsDtor(params);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool CallRequest(void *system, const InstanceId *id, std::uint64_t kind) {
  __try {
    const Request request{kind, kLabel, {0, 0}};
    const auto queue =
        *reinterpret_cast<const RequestFn *>(*static_cast<std::uintptr_t *>(system) + kRequestSlot);
    queue(system, id, &request, 0);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// The dispatcher's actor entry: its id and plan (false: unreadable).
bool ReadActor(const void *actor, std::uint32_t &id, std::int32_t &plan) {
  __try {
    id = *static_cast<const std::uint32_t *>(actor);
    plan = *reinterpret_cast<const std::int32_t *>(static_cast<const std::uint8_t *>(actor) + 0x28);
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

bool ReadBind(const std::int32_t *performer, std::int32_t *resolved, std::uint32_t &id,
              std::int32_t &kind, std::uint64_t &entity, std::uint64_t hand, bool &handed) {
  __try {
    id = static_cast<std::uint32_t>(*performer);
    kind = resolved[0];
    entity = *reinterpret_cast<const std::uint64_t *>(resolved + 2);
    handed = false;
    if (hand && kind == 2) {
      *reinterpret_cast<std::uint64_t *>(resolved + 2) = hand;
      handed = true;
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}

// ---- the casting hooks (any thread: they log and remember, nothing else) ----

// alone: nothing: it reads for a test's command alone.
std::uint8_t DispatchDetour(void *casting, void *actor, void *more) {
  if (!g_castLog.load(std::memory_order_relaxed) && !g_hand.load(std::memory_order_relaxed))
    return g_dispatchOriginal(casting, actor, more);
  std::uint32_t id = 0;
  std::int32_t plan = -1;
  if (!ReadActor(actor, id, plan))
    plan = -2;
  t_plan = plan;
  t_actor = id;
  const auto found = g_dispatchOriginal(casting, actor, more);
  t_plan = -1;
  if (g_castLog.load(std::memory_order_relaxed))
    log::Info("scene play: cast actor {} plan {} on {:#x}: {}", id, plan,
              reinterpret_cast<std::uintptr_t>(casting), found ? "acquired" : "not yet");
  return found;
}

// alone: nothing: it hands a body over for a test's command alone.
void BindDetour(void *casting, std::int32_t *performer, std::int32_t *resolved, std::uint8_t found,
                void *spec, void *more) {
  const bool logging = g_castLog.load(std::memory_order_relaxed);
  const auto hand = g_hand.load(std::memory_order_relaxed);
  if (!logging && !hand) {
    g_bindOriginal(casting, performer, resolved, found, spec, more);
    return;
  }
  std::uint32_t id = 0;
  std::int32_t kind = -1;
  std::uint64_t entity = 0;
  bool handed = false;
  const bool read = ReadBind(performer, resolved, id, kind, entity, hand, handed);
  if (handed)
    g_hand.store(0);
  g_bindOriginal(casting, performer, resolved, found, spec, more);
  if (read && kind == 2) {
    std::lock_guard _(g_castLock);
    if (g_cast.size() < 64)
      g_cast.push_back(handed ? hand : entity);
  }
  if (logging)
    log::Info("scene play: bind actor {} (plan {}) on {:#x}: {}{}", id, t_plan,
              reinterpret_cast<std::uintptr_t>(casting),
              !read       ? std::string("unreadable")
              : kind == 2 ? std::format("entity {:#x}", entity)
                          : std::format("none (kind {})", kind),
              handed ? std::format(", handed {:#x} instead", hand) : "");
}

// ---- the scene's own clock pauses (given back by the stop) ----

using AnyHandle = RED4ext::Handle<RED4ext::ISerializable>;

struct PauseTypes {
  bool read = false, ok = false;
  RED4ext::CClass *scene = nullptr, *graph = nullptr, *questNode = nullptr;
  RED4ext::CClass *timeNode = nullptr, *pauseTime = nullptr;
  RED4ext::CProperty *sceneGraph = nullptr, *nodes = nullptr, *embedded = nullptr;
  RED4ext::CProperty *type = nullptr, *pause = nullptr, *source = nullptr;
};
PauseTypes g_pauseTypes; // game thread

// By RTTI name, at the first stop.
const PauseTypes &Pauses() {
  auto &p = g_pauseTypes;
  if (p.read)
    return p;
  p.read = true;
  auto *rtti = RED4ext::CRTTISystem::Get();
  const auto prop = [](RED4ext::CClass *type, const char *name) {
    return type ? type->GetProperty(name) : nullptr;
  };
  p.scene = rtti->GetClass("scnSceneResource");
  p.graph = rtti->GetClass("scnSceneGraph");
  p.questNode = rtti->GetClass("scnQuestNode");
  p.timeNode = rtti->GetClass("questTimeManagerNodeDefinition");
  p.pauseTime = rtti->GetClass("questPauseTime_NodeType");
  p.sceneGraph = prop(p.scene, "sceneGraph");
  p.nodes = prop(p.graph, "graph");
  p.embedded = prop(p.questNode, "questNode");
  p.type = prop(p.timeNode, "type");
  p.pause = prop(p.pauseTime, "pause");
  p.source = prop(p.pauseTime, "source");
  p.ok = p.scene && p.graph && p.questNode && p.timeNode && p.pauseTime && p.sceneGraph &&
         p.nodes && p.embedded && p.type && p.pause && p.source;
  return p;
}

// The sources the scene's own nodes pause the game's clock by.
std::vector<RED4ext::CName> PauseSources(RED4ext::CResource *resource) {
  std::vector<RED4ext::CName> out;
  const auto &p = Pauses();
  if (!p.ok || !resource || !resource->GetType()->IsA(p.scene))
    return out;
  auto *graph = p.sceneGraph->GetValuePtr<AnyHandle>(resource)->GetPtr();
  if (!graph || !graph->GetType()->IsA(p.graph))
    return out;
  const auto &nodes = *p.nodes->GetValuePtr<RED4ext::DynArray<AnyHandle>>(graph);
  for (std::uint32_t i = 0; i < nodes.size(); ++i) {
    auto *node = nodes[i].GetPtr();
    if (!node || !node->GetType()->IsA(p.questNode))
      continue;
    auto *embedded = p.embedded->GetValuePtr<AnyHandle>(node)->GetPtr();
    if (!embedded || !embedded->GetType()->IsA(p.timeNode))
      continue;
    auto *type = p.type->GetValuePtr<AnyHandle>(embedded)->GetPtr();
    if (!type || !type->GetType()->IsA(p.pauseTime) || !p.pause->GetValue<bool>(type))
      continue;
    const auto source = p.source->GetValue<RED4ext::CName>(type);
    if (std::ranges::find(out, source) == out.end())
      out.push_back(source);
  }
  return out;
}

RED4ext::IScriptable *TimeSystem() {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass("gameITimeSystem");
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

// After the end request: the clock pauses of the scene given back, by their
// sources, when the clock is paused; what was done, for the stop's line.
std::string GiveBackPauses() {
  if (g_infoPath != g_lastResource || !g_info || !g_info->IsLoaded() || !g_info->resource)
    return "; its clock pauses unread (its resource is not held)";
  if (!Pauses().ok)
    return "; its clock pauses unread (questPauseTime_NodeType or its kin differ from 2.51)";
  const auto sources = PauseSources(g_info->resource.GetPtr());
  if (sources.empty())
    return "";
  auto *time = TimeSystem();
  bool before = false;
  if (!time || !CallNative(time, "IsPausedState", ArgOf(before), {}))
    return "; its clock pauses not given back (no time system's IsPausedState)";
  std::string names;
  for (const auto &source : sources)
    names += std::format("{}{}", names.empty() ? "" : " ", source.ToString());
  if (!before)
    return std::format("; the clock runs (its pauses by {} not on)", names);
  for (auto source : sources) {
    bool paused = false;
    CallNative(time, "SetPausedState", kNoResult, {ArgOf(paused), ArgOf(source)});
  }
  bool after = before;
  CallNative(time, "IsPausedState", ArgOf(after), {});
  return std::format("; its clock pauses by {} given back: the clock {}", names,
                     after ? "still paused (by another source)" : "runs again");
}

std::string Off() {
  if (!g_asked)
    return "scene play: off (tandem.ini scene_test = on)";
  return "scene play: unavailable (engine access, said at startup)";
}

std::string IdText(const InstanceId &id) {
  return std::format("{{scene {:#x}, owner {:#x}, internal {}, hash {:#x}}}", id.scene, id.owner,
                     id.internal, id.hash);
}

// The resource, if loaded: its facts (no destructors here: SEH).
bool ReadInfo(const RED4ext::scn::SceneResource *scene, char *out, std::size_t size) {
  __try {
    int n = std::snprintf(out, size,
                          "category %d, entry points:", static_cast<int>(scene->sceneCategoryTag));
    auto put = [&](const char *text) {
      if (n >= 0 && static_cast<std::size_t>(n) < size)
        n += std::snprintf(out + n, size - n, "%s", text);
    };
    char line[192];
    for (std::uint32_t i = 0; i < scene->entryPoints.size() && i < 12; ++i) {
      std::snprintf(line, sizeof(line), " %s", scene->entryPoints[i].name.ToString());
      put(line);
    }
    std::snprintf(line, sizeof(line), "; %u actor(s):", scene->actors.size());
    put(line);
    for (std::uint32_t i = 0; i < scene->actors.size() && i < 16; ++i) {
      const auto &actor = scene->actors[i];
      std::snprintf(line, sizeof(line), " [%u %s plan %d]", actor.actorId.id,
                    actor.actorName.c_str(), static_cast<int>(actor.acquisitionPlan));
      put(line);
    }
    std::snprintf(line, sizeof(line), "; %u player actor(s):", scene->playerActors.size());
    put(line);
    for (std::uint32_t i = 0; i < scene->playerActors.size() && i < 4; ++i) {
      const auto &actor = scene->playerActors[i];
      std::snprintf(line, sizeof(line), " [%u %s plan %d]", actor.actorId.id,
                    actor.playerName.c_str(), static_cast<int>(actor.acquisitionPlan));
      put(line);
    }
    return true;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return false;
  }
}
} // namespace

bool InstallSceneTest(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle, bool asked) {
  g_asked = asked;
  if (!asked) {
    FeatureNotAsked(kFeature, "tandem.ini scene_test = off");
    return false;
  }
  g_dispatchTarget = Find<void *>(kFeature, "the scene actor dispatcher", kDispatch);
  g_bindTarget = Find<void *>(kFeature, "the scene actor bind", kBind);
  if (!g_dispatchTarget || !g_bindTarget)
    return false;
  if (!sdk->hooking->Attach(handle, g_dispatchTarget, reinterpret_cast<void *>(&DispatchDetour),
                            reinterpret_cast<void **>(&g_dispatchOriginal))) {
    FeatureOff(kFeature, "could not hook the scene actor dispatcher");
    g_dispatchTarget = g_bindTarget = nullptr;
    return false;
  }
  if (!sdk->hooking->Attach(handle, g_bindTarget, reinterpret_cast<void *>(&BindDetour),
                            reinterpret_cast<void **>(&g_bindOriginal))) {
    FeatureOff(kFeature, "could not hook the scene actor bind");
    g_bindTarget = nullptr;
    return false;
  }
  log::Info("scene play: casting hooks in (tandem.ini scene_test = on)");
  return true;
}

void RemoveSceneTest(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_castLog = false;
  g_hand = 0;
  if (g_bindTarget)
    sdk->hooking->Detach(handle, g_bindTarget);
  if (g_dispatchTarget)
    sdk->hooking->Detach(handle, g_dispatchTarget);
  g_bindTarget = g_dispatchTarget = nullptr;
}

bool CheckSceneTest() {
  if (!g_asked || FeatureIsOff(kFeature))
    return false;
  g_create = FindAddress(kFeature, "CreateSceneInstance", kCreate);
  g_request = FindAddress(kFeature, "the scene request queue", kRequest);
  g_paramsCtor = Find<CtorFn>(kFeature, "the scene params' constructor", kParamsCtor);
  g_paramsDtor = Find<ObjectFn>(kFeature, "the scene params' destructor", kParamsDtor);
  g_entryInsert = Find<EntryInsertFn>(kFeature, "the scene params' entry point", kEntryInsert);
  g_load = Find<LoadFn>(kFeature, "the resource loader's load request", kLoad);
  if (g_paramsDtor) {
    g_release =
        reinterpret_cast<ReleaseFn>(ReleaseOf(reinterpret_cast<std::uintptr_t>(g_paramsDtor)));
    if (!g_release)
      FeatureOff(kFeature, "the scene params' destructor is not as measured on 2.51 (no handle "
                           "release after +0x78)");
  }
  bool ok =
      g_create && g_request && g_paramsCtor && g_paramsDtor && g_entryInsert && g_release && g_load;
  ok = ClassSizeIs(kFeature, "scnSceneResource", 0x2D8) && ok;
  ok = ClassSizeIs(kFeature, "scnActorDef", 0x1E0) && ok;
  ok = ClassSizeIs(kFeature, "scnPlayerActorDef", 0x100) && ok;
  ok = ClassSizeIs(kFeature, "scnEntryPoint", 0x10) && ok;
  ok = ClassSizeIs(kFeature, "scnSceneInstanceId", 0x20) && ok;
  g_ok = ok;
  if (ok)
    FeatureOn(kFeature);
  return ok;
}

std::string ScenePlay(const std::string &path, const std::string &entry, bool again) {
  if (!g_ok)
    return Off();
  std::string why;
  void *system = SceneSystem(why);
  if (!system)
    return std::format("scene play: refused: {}", why);
  if (again && !g_lastOwner)
    return "scene play: refused: no play to repeat";
  const std::uint64_t resource = again ? g_lastResource : RED4ext::ResourcePath(path.c_str()).hash;
  const std::uint64_t owner = again ? g_lastOwner : kOwnerBase + ++g_plays;
  const std::uint64_t entryName = entry.empty() ? 0 : RED4ext::CName(entry.c_str()).hash;
  // A scene that plays already (the game's own play: Viktor's talk starts
  // itself for a V within 8 m of him; or ours, not over) is never played
  // twice: the second play's choices joined the first's in one hub, nine
  // options for five, on the host's screen and so on the listeners'
  // (listen-26, 2026-12-23). Its node ran within the window: the engine
  // wakes a playing scene's node again and again.
  if (!again && ScenePlaying(kPlaysAlreadyMs) == resource)
    return std::format("scene play: refused: it plays already ({:#x})", resource);
  if (!again) {
    std::lock_guard _(g_castLock);
    g_cast.clear();
  }
  alignas(16) std::uint8_t params[0x200] = {};
  alignas(16) std::uint8_t extra[0x40] = {};
  RED4ext::CString error;
  InstanceId id;
  std::uint32_t faultAt = 0;
  if (!CallCreate(system, &id, resource, owner, entryName, params, extra, &error, faultAt))
    return std::format("scene play: refused: the create faulted (step {})", faultAt);
  const char *message = error.c_str();
  // Refused: the system's invalid id ({0, 0, 0xFF, 0}; 0x1439164c8 on 2.50) and an error.
  if (id.internal == 0xFF || (id.scene == 0 && id.hash == 0))
    return std::format("scene play: refused: {} (owner {:#x})",
                       message && *message ? message : "an empty instance id", owner);
  if (again)
    return std::format("scene play: again accepted (owner {:#x}): {}", owner, IdText(id));
  g_last = id;
  g_lastResource = resource;
  g_lastOwner = owner;
  // Classified as a quest's scene is (engine/scenes.cpp), though no node of
  // it runs: scene privacy and listening in see it. The classifier reads
  // the resource from the loader's token for its path, which a scene this
  // create plays does not leave findable (b29-b32: no scene played so was
  // ever classified, one asked about by `info` first was): asked for and
  // held here, as `info` does.
  if (auto *loader = RED4ext::ResourceLoader::Get();
      loader && (g_infoPath != resource || !g_info)) {
    g_info = {};
    LoadByPath(loader, g_info, resource);
    g_infoPath = resource;
  }
  NoteTestScene(resource);
  const bool prepared = CallRequest(system, &id, 1);
  const bool started = prepared && CallRequest(system, &id, 2);
  return std::format("scene play: playing {} as {}{}{}", path, IdText(id),
                     entry.empty() ? "" : std::format(" from {}", entry),
                     started ? "" : ", a request faulted");
}

std::string SceneStop() {
  if (!g_ok)
    return Off();
  if (!g_lastOwner)
    return "scene play: nothing to stop";
  std::string why;
  void *system = SceneSystem(why);
  if (!system)
    return std::format("scene play: stop refused: {}", why);
  NoteTestScene(0);
  if (!CallRequest(system, &g_last, 6))
    return "scene play: the end request faulted";
  return std::format("scene play: end asked for {}{}", IdText(g_last), GiveBackPauses());
}

std::string SceneInfo(const std::string &path) {
  if (!g_ok)
    return Off();
  const RED4ext::ResourcePath wanted(path.c_str());
  auto *loader = RED4ext::ResourceLoader::Get();
  if (!loader)
    return "scene play: info: no resource loader";
  if (g_infoPath != wanted.hash || !g_info) {
    g_info = {};
    LoadByPath(loader, g_info, wanted.hash);
    g_infoPath = wanted.hash;
  }
  if (!g_info)
    return std::format("scene play: info: {} could not be asked for", path);
  if (g_info->IsFailed())
    return std::format("scene play: info: {} failed to load", path);
  if (!g_info->IsLoaded() || !g_info->resource)
    return std::format("scene play: info: {} loading, ask again", path);
  auto *resource = g_info->resource.GetPtr();
  static auto *sceneClass = RED4ext::CRTTISystem::Get()->GetClass("scnSceneResource");
  if (!resource || resource->GetType() != sceneClass)
    return std::format("scene play: info: {} is not a scene", path);
  char text[2048] = {};
  if (!ReadInfo(reinterpret_cast<const RED4ext::scn::SceneResource *>(resource), text,
                sizeof(text)))
    return std::format("scene play: info: {} unreadable", path);
  return std::format("scene play: info: {}: {}", path, text);
}

std::string SceneCast(bool on) {
  if (!g_ok || !g_bindTarget)
    return Off();
  g_castLog = on;
  return std::format("scene play: cast log {}", on ? "on" : "off");
}

std::string SceneHand(std::uint64_t entity) {
  if (!g_ok || !g_bindTarget)
    return Off();
  g_hand = entity;
  return entity ? std::format("scene play: the next actor found is handed {:#x}", entity)
                : "scene play: no hand";
}

std::vector<std::uint64_t> SceneCastEntities() {
  std::lock_guard _(g_castLock);
  return g_cast;
}
} // namespace tandem::plugin::engine
