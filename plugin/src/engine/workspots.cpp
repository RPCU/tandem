// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "workspots.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/CResource.hpp>
#include <RED4ext/Scripting/Natives/Generated/work/WorkspotInstance.hpp>
#include <RED4ext/Scripting/Natives/Generated/work/WorkspotSystem.hpp>
#include <RED4ext/SharedSpinLock.hpp>
#include <RedLib.hpp>

#include <windows.h>

#include <atomic>
#include <cstring>
#include <mutex>
#include <shared_mutex>

namespace tandem::plugin::engine {
namespace {
// workWorkspotSystem's instances by entity: a HashMap<EntityID hash,
// workWorkspotInstance*> at +0x70 (its index table +0x70, size +0x78, bucket
// count +0x7C, nodes +0x80, node stride +0x8C; a node {u32 next, u32 hashed
// key = the id's low 32 bits, u64 key, the instance +0x10}), read under the
// system's shared lock (+0x50). Measured on 2.51 (2.50: the lookup function
// 2234523611, (system, EntityID hash) -> instance, which 2.51 inlines into
// every caller): read here as 2.51's IsActorInWorkspot does it, the
// function behind the native (address-library hash 138155917, 0x141d31810),
// whose code is checked at startup byte for byte up to its read of the
// instance's tree (+0x60); its lock call's rel32 (+0x1A) is not compared.
constexpr std::uint32_t kIsActorInWorkspot = 138155917;
constexpr std::uint8_t kLookupCode[] = {
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10, 0x57, 0x48, 0x83, 0xEC, 0x20, 0x48,
    0x8B, 0xF1, 0x48, 0x8B, 0xDA, 0x48, 0x83, 0xC1, 0x50, 0xE8, 0x12, 0xA0, 0xA6, 0x01, 0x83, 0x7E,
    0x78, 0x00, 0x74, 0x46, 0x33, 0xD2, 0x8B, 0xC3, 0xF7, 0x76, 0x7C, 0x48, 0x8B, 0x46, 0x70, 0x8B,
    0x0C, 0x90, 0x83, 0xF9, 0xFF, 0x74, 0x33, 0x8B, 0x96, 0x8C, 0x00, 0x00, 0x00, 0x4C, 0x8B, 0x86,
    0x80, 0x00, 0x00, 0x00, 0x0F, 0x1F, 0x40, 0x00, 0x0F, 0x1F, 0x84, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x8B, 0xC2, 0x0F, 0xAF, 0xC1, 0x49, 0x03, 0xC0, 0x39, 0x58, 0x04, 0x75, 0x06, 0x48, 0x39, 0x58,
    0x08, 0x74, 0x09, 0x8B, 0x08, 0x83, 0xF9, 0xFF, 0x75, 0xE6, 0x33, 0xC0, 0x48, 0x85, 0xC0, 0x74,
    0x25, 0x48, 0x8B, 0x48, 0x10, 0x48, 0x85, 0xC9, 0x74, 0x1C, 0x48, 0x83, 0x79, 0x60, 0x00,
};
constexpr std::size_t kLookupCall = 0x1A; // the lock call's rel32, 4 bytes
constexpr std::size_t kMapIndex = 0x70, kMapSize = 0x78, kMapBuckets = 0x7C, kMapNodes = 0x80,
                      kMapStride = 0x8C;
constexpr std::size_t kNodeNext = 0, kNodeHash = 4, kNodeKey = 8, kNodeValue = 0x10;

// workWorkspotSystem and workWorkspotInstance as measured on 2.50
// (decompiled IsActorInWorkspot, the instance's constructor and destructor;
// the same as Codeware 1.21.5's): the lock, then the instance's handles and
// names. Every handle is checked for its RTTI class before it is read. On
// 2.51 the same sizes, and the instance's constructors (568663548,
// 3473017818) initialize the same fields up to +0x124; 2.51's RTTI no longer
// describes tree, resource, animName, idleAnim and entryId.
constexpr std::size_t kSystemLock = 0x50;
constexpr std::size_t kInstanceTree = 0x60;     // Handle<workWorkspotTree>
constexpr std::size_t kInstanceResource = 0x70; // Handle<workWorkspotResource>
constexpr std::size_t kInstanceAnim = 0x110;    // CName
constexpr std::size_t kInstanceIdle = 0x118;    // CName
constexpr std::size_t kInstanceEntry = 0x120;   // workWorkEntryId { Uint32 id }
constexpr std::uint32_t kSystemSize = 0xAE0;
constexpr std::uint32_t kInstanceSize = 0x2E0;

RED4ext::CClass *ClassOf(const char *name) {
  auto *rtti = RED4ext::CRTTISystem::Get();
  return rtti ? rtti->GetClass(name) : nullptr;
}

// CheckWorkspots (the first frame): both classes have the sizes measured on
// 2.50 and 2.51, and the lookup's code is 2.51's.
std::atomic_bool g_layoutOk{false};

// The function behind a jump stub (2.51's address list points some hashes
// at a lone `jmp rel32` in front of the body); the address itself otherwise.
std::uintptr_t FollowStub(std::uintptr_t at) {
  for (int i = 0; i < 4 && InGameImage(at); ++i) {
    const auto *code = reinterpret_cast<const std::uint8_t *>(at);
    if (code[0] != 0xE9)
      break;
    std::int32_t rel = 0;
    std::memcpy(&rel, code + 1, sizeof rel);
    at = at + 5 + rel;
  }
  return at;
}

bool LookupCodeIs(std::uintptr_t function) {
  const auto body = FollowStub(function);
  if (!InGameImage(body) || !InGameImage(body + sizeof kLookupCode))
    return false;
  const auto *code = reinterpret_cast<const std::uint8_t *>(body);
  for (std::size_t i = 0; i < sizeof kLookupCode; ++i)
    if ((i < kLookupCall || i >= kLookupCall + 4) && code[i] != kLookupCode[i])
      return false;
  return true;
}

// The object a handle at `offset` of `base` points to, when it is of class
// `type` (or derives from it); null otherwise.
RED4ext::ISerializable *HandleOf(const void *base, std::size_t offset, RED4ext::CClass *type) {
  RED4ext::ISerializable *object = nullptr;
  std::memcpy(&object, static_cast<const std::uint8_t *>(base) + offset, sizeof(object));
  if (!object || !type)
    return nullptr;
  auto *actual = object->GetType();
  return actual && actual->IsA(type) ? object : nullptr;
}

template <class T> T Read(const void *base, std::size_t offset) {
  T value{};
  std::memcpy(&value, static_cast<const std::uint8_t *>(base) + offset, sizeof(T));
  return value;
}

// The instance of an entity in the system's map (kLookupCode's walk), or
// null. Under the system's shared lock; a fault reads as none.
RED4ext::work::WorkspotInstance *FindInstance(const void *system, std::uint64_t entity) {
  __try {
    const auto size = Read<std::uint32_t>(system, kMapSize);
    const auto buckets = Read<std::uint32_t>(system, kMapBuckets);
    if (size == 0 || buckets == 0)
      return nullptr;
    const auto *index = Read<const std::uint32_t *>(system, kMapIndex);
    const auto *nodes = Read<const std::uint8_t *>(system, kMapNodes);
    const auto stride = Read<std::uint32_t>(system, kMapStride);
    if (!index || !nodes || stride < kNodeValue + 8)
      return nullptr;
    const auto hashed = static_cast<std::uint32_t>(entity);
    auto at = index[hashed % buckets];
    for (std::uint32_t steps = 0; at != 0xFFFFFFFFu && steps <= size; ++steps) {
      const auto *node = nodes + static_cast<std::uint32_t>(stride * at);
      if (Read<std::uint32_t>(node, kNodeHash) == hashed &&
          Read<std::uint64_t>(node, kNodeKey) == entity)
        return Read<RED4ext::work::WorkspotInstance *>(node, kNodeValue);
      at = Read<std::uint32_t>(node, kNodeNext);
    }
    return nullptr;
  } __except (EXCEPTION_EXECUTE_HANDLER) {
    return nullptr;
  }
}
} // namespace

bool CheckWorkspots() {
  const auto f = feature::kWorkspots;
  bool ok = ClassSizeIs(f, "workWorkspotSystem", kSystemSize);
  ok = ClassSizeIs(f, "workWorkspotInstance", kInstanceSize) && ok;
  const auto lookup = FindAddress(f, "IsActorInWorkspot's lookup", kIsActorInWorkspot);
  if (lookup && !LookupCodeIs(lookup)) {
    FeatureOff(f, "IsActorInWorkspot's lookup (138155917) is not as measured on 2.51: the "
                  "system's instance map not read");
    ok = false;
  }
  g_layoutOk = ok && lookup;
  if (g_layoutOk)
    FeatureOn(f);
  else
    log::Error("workspots: not as measured on 2.51: workspots not read");
  return g_layoutOk;
}

WorkspotRead WorkspotOf(std::uint64_t entity) {
  WorkspotRead read;
  if (entity == 0 || !g_layoutOk)
    return read;
  auto *system = Red::GetRuntimeSystem<Red::workWorkspotSystem>();
  if (!system)
    return read;
  static auto *instanceClass = ClassOf("workWorkspotInstance");
  static auto *treeClass = ClassOf("workWorkspotTree");
  static auto *resourceClass = ClassOf("workWorkspotResource");
  auto &lock = *reinterpret_cast<RED4ext::SharedSpinLock *>(
      reinterpret_cast<std::uint8_t *>(system) + kSystemLock);
  std::shared_lock guard(lock);
  auto *instance = FindInstance(system, entity);
  if (!instance)
    return read;
  auto *type = instance->GetType();
  if (!type || !instanceClass || !type->IsA(instanceClass) ||
      !HandleOf(instance, kInstanceTree, treeClass)) {
    static std::atomic<bool> said{false};
    if (!said.exchange(true))
      log::Warn("workspots: an instance of entity {:x} is not laid out as measured on 2.51 "
                "(class {}): not read",
                entity, type ? type->GetName().ToString() : "none");
    read.state = WorkspotRead::State::Refused;
    return read;
  }
  read.entry = Read<std::uint32_t>(instance, kInstanceEntry);
  read.anim = Read<std::uint64_t>(instance, kInstanceAnim);
  read.idle = Read<std::uint64_t>(instance, kInstanceIdle);
  auto *resource =
      static_cast<RED4ext::CResource *>(HandleOf(instance, kInstanceResource, resourceClass));
  if (!resource || resource->path.hash == 0) {
    read.state = WorkspotRead::State::NoResource;
    return read;
  }
  read.path = resource->path.hash;
  read.state = WorkspotRead::State::Found;
  return read;
}
} // namespace tandem::plugin::engine
