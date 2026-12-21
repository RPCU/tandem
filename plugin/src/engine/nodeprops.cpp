// World node props (nodeprops.hpp; research devices.md §13.212, measured on
// the 2.51 exe offline with tools/re, read-only; §13.312 for 2.51).
//
// worldINodeInstance (0x90): its setup's position at +0x30 and orientation
// at +0x40 (copied verbatim by Initialize), its node's handle at +0x60, its
// state byte at +0x8C (attached: 0x20; 0x04 while its attach runs). 2.50's
// WorldNodeInstance_Attach and _Detach (RHT's names) are inlined in 2.51:
// each prop class's own attach and detach (vtable slots 0x168, 0x170) are
// hooked instead. worldInstancedDestructibleMeshNodeInstance
// (0x230): its physics proxy id at +0x160 (u32), read by its attach (vtable
// slot 0x168), which walks the node's instanceTransforms (the array's size
// at node +0xC4) and reads the proxy's actor i for instance i.
// entPhysicalBodyInterface (0x48): the proxy id at +0x40, the actor at +0x44:
// all its natives read. worldDynamicMeshNodeInstance (0x1B0): one body, its
// proxy at +0x108; worldPhysicalDestructionNodeInstance (0x240): its pieces,
// the actors of its proxy at +0x1E8 (research §13.213). An instanced node's
// break: its destruction controller at +0x168 (a health byte per instance,
// its damage factors at +0x118 to +0x124), its present bits at +0x1F8, its
// hit listener at +0x100 (slot 2 of its vtable). An entity's
// entPhysicalDestructionComponent (0x340): its proxy id at +0x310, read by
// its own CreatePhysicalBodyInterface; its actors are the whole before its
// fracture, its pieces after (research §13.222). A proxy's actor count
// (2.50's PhysicsProxy_GetNumActors, inlined in 2.51): its object's vtable
// +0x48, the object looked up as the ragdoll's read does.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "nodeprops.hpp"

#include "tandem/prop_filters.hpp"
#include "tandem/props.hpp"

#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Transform.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/physics/SimulationFilter.hpp>

#include <windows.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <format>
#include <initializer_list>
#include <mutex>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kNodeProps;
constexpr const char *kNodeClass = "worldInstancedDestructibleMeshNode";
constexpr const char *kBodyClass = "entPhysicalBodyInterface";
constexpr const char *kDestructionClass = "entPhysicalDestructionComponent";
constexpr std::size_t kDestructionProxy = 0x310; // u32, its physics proxy

constexpr std::size_t kPosition = 0x30;    // worldINodeInstance: Vector4
constexpr std::size_t kOrientation = 0x40; // Quaternion
constexpr std::size_t kNode = 0x60;        // handle: the node
constexpr std::size_t kState = 0x8C;       // byte
constexpr std::uint8_t kAttached = 0x20;
constexpr std::uint8_t kAttaching = 0x04;    // set around the class's own attach
constexpr std::size_t kInstanceCount = 0xC4; // u32, the node's instanceTransforms' size
constexpr std::size_t kInstanceData = 0xB8;  // the node's instanceTransforms' data (0x20 each)
constexpr std::size_t kListener = 0x100;     // the instanced node's hit listener
constexpr std::size_t kController = 0x168;   // its destruction controller (none: whole for good)
// Its woke bits (4 x u64): set by its hit listener (listener +0xD8, in the
// code kHit's digest covers), the engine's first touch of that instance.
constexpr std::size_t kWoke = 0x1D8;
constexpr std::size_t kPresent = 0x1F8; // its present bits (4 x u64)
// Its copy of its node's systemsToNotifyFlags (node +0xB6, u16): the notices
// still to send; the engine clears a bit as it sends it (research §13.242).
constexpr std::size_t kNotifyLeft = 0x222;
constexpr std::size_t kNotifyAsked = 0xB6;      // the node's systemsToNotifyFlags
constexpr std::size_t kImpulseToDamage = 0x118; // floats, in the controller
constexpr std::size_t kDamageThreshold = 0x11C;
constexpr std::size_t kDamageScale = 0x124; // 255 / damageEndurance
constexpr std::size_t kBodyProxy = 0x40;    // entPhysicalBodyInterface
constexpr std::size_t kBodyActor = 0x44;
constexpr std::size_t kAttachSlot = 0x168 / 8; // the instance's own attach
constexpr std::size_t kActorCount = 0x48;      // a physics proxy object's vtable: its actors
// Nodes read per NodeTouches call: those near V (a few hundred, research
// §13.171) within a few tenths of a second at 60 frames.
constexpr std::size_t kPerCall = 32;
// A node farther than this past the radius holds no body within it.
constexpr float kNodeReach = 10.f;

// Address-library hashes (2.51; 2.50's WorldNodeInstance_Attach 3515291207,
// _Detach 3473806907 and PhysicsProxy_GetNumActors 1627852665 are gone).
constexpr std::uint32_t kOnAttachHash = 3963887076;     // the instanced node's attach (slot 0x168)
constexpr std::uint32_t kInitializeHash = 624308217;    // WorldNodeInstance_Initialize
constexpr std::uint32_t kGetTransformHash = 2774868580; // entPhysicalBodyInterface.GetTransform
constexpr std::uint32_t kHitHash = 1292248277;          // the instanced node's hit listener
constexpr std::uint32_t kLookupHash = 1570510966;       // physics: the object of a proxy id
constexpr std::uint32_t kRagdollApplyHash =
    352523151; // the ragdoll's apply: an actor count inlined

// The node classes whose bodies are props: their physics proxy, their own
// attach (the one that reads it) and detach (vtable slots 0x168 and 0x170,
// both hooked), how their bodies are counted.
enum class Kind : std::uint8_t { Instanced, Dynamic, Pieces };
struct NodeClass {
  const char *name;
  std::uint32_t size;
  std::size_t proxy;
  std::uint32_t attachHash;
  std::uint32_t detachHash;
  Kind kind;
};
constexpr NodeClass kClasses[] = {
    {"worldInstancedDestructibleMeshNodeInstance", 0x230, 0x160, kOnAttachHash, 3903528408,
     Kind::Instanced},
    {"worldDynamicMeshNodeInstance", 0x1B0, 0x108, 1233000486, 1183651866, Kind::Dynamic},
    {"worldPhysicalDestructionNodeInstance", 0x240, 0x1E8, 1000610741, 944970665, Kind::Pieces},
};
constexpr std::size_t kClassCount = std::size(kClasses);

struct Code {
  const char *what;
  std::uint32_t hash;
  std::size_t size;
  std::uint64_t digest;
};
// Measured on 2.51 (each function up to its first int3 padding; 2.50's
// digests were of its own code).
constexpr Code kDetaches[] = {
    {"the instanced node's detach", 3903528408, 0xCD, 0x359b832bb9ce7ee6},
    {"a dynamic mesh node's detach", 1183651866, 0x15C, 0xc5093fd678e13bf3},
    {"a physical destruction node's detach", 944970665, 0x1D9, 0xe6d961c93777f20b},
};
static_assert(std::size(kDetaches) == std::size(kClasses));
constexpr Code kGetTransform{"a body's GetTransform", kGetTransformHash, 0xD7, 0x93dd09e563ca48f3};
constexpr Code kHit{"the instanced node's hit", kHitHash, 0x715, 0xe4d2f0f476143ad2};
// The object of a proxy id (its handle let go before it returns).
constexpr Code kLookup{"a proxy's object", kLookupHash, 0x5D, 0x0a99dd0af531c59d};
// The ragdoll's apply up to its actor count: the same lookup (manager and
// call) as kLookup's, then `call [rax+48h]` on the object.
constexpr Code kNumActors{"a proxy's actor count", kRagdollApplyHash, 0x5D, 0xb944ce06dce7092a};

// Stretches of code (no relative operands) as measured.
struct Bytes {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  const char *hex;
};
// Measured on 2.51 (2.50: the same reads at other offsets, research §13.212,
// §13.213, §13.222).
constexpr Bytes kBytes[] = {
    // mov edx,[rsi+0x160]: the instanced node's proxy (checked valid).
    {"the instanced node's attach (its proxy)", kOnAttachHash, 0x11E, "8b9660010000"},
    // mov ebx,[rbx+0xC4]: its node's instance count.
    {"the instanced node's attach (its instances)", kOnAttachHash, 0x138, "8b9bc4000000"},
    // movzx r8d,word [rsi+0x222]: the notices it still sends, passed to the
    // destructible spots system.
    {"the instanced node's attach (its notices)", kOnAttachHash, 0x1F4, "440fb78622020000"},
    // movups xmm0,[rdx]; mov rdi,rdx; movups [rcx+30],xmm0; mov rbx,rcx;
    // movups xmm1,[rdx+10]; movups [rcx+40],xmm1: the setup's pose, verbatim.
    {"a node's initialize (its pose)", kInitializeHash, 0x1E,
     "0f1002488bfa0f114130488bd90f104a100f114940"},
    // mov [rbx+0x60],rdx: its node's handle (the setup's +0x50, locked).
    {"a node's initialize (its node)", kInitializeHash, 0xFC, "48895360"},
    // mov edx,[rbx+0x108]: a dynamic mesh node's proxy (checked valid).
    {"a dynamic mesh node's attach (its proxy)", 1233000486, 0x8D, "8b9308010000"},
    // mov edx,[rsi+0x1e8]; mov ecx,[rsi+0x1ec]: a physical destruction
    // node's proxy and its scene.
    {"a physical destruction node's attach (its proxy)", 1000610741, 0x22A,
     "8b96e80100008b8eec010000"},
    // mov ecx,[rdi+0x310] … mov [rax+40h],ecx … mov [rax+44h],r8d: a
    // destruction component's proxy put in the body its own (inlined)
    // CreatePhysicalBodyInterface makes, with the actor asked.
    {"a destruction component's body (its proxy)", 1392061280, 0x6C, "8b8f10030000"},
    {"a destruction component's body (its proxy)", 1392061280, 0xA7, "894840"},
    {"a destruction component's body (its actor)", 1392061280, 0xB7, "44894044"},
};

// A body's own simulation filter, read before NodeHold zeroes it (feature
// kPropFilters; research devices.md §13.421, measured on the 2.51 exe
// offline). The engine's body property read (`0x1406b4190`): (the proxy's
// queued writes, proxy id, actor, shape, code, out, size) -> found; a
// queued write of that code first, else the proxy object's vtable +0x50.
// A destruction proxy's +0x50 hands any code it does not answer itself to
// an actor's read (`0x1406f01b0`), which answers 0x19 (the actor's shape
// count, PxRigidActor::getNbShapes) and 0x20 (shape i's PxShape::
// getSimulationFilterData, vtable +0xA8, PhysX 3.4's order: 16 bytes, the
// same as physicsSimulationFilter's, which the setter splits into the
// filter's four words as they lie). Called as the IsQueryable native calls
// it (code 0x29): the queued writes of the proxy looked up in the physics
// manager, a global this native reads.
constexpr std::string_view kFilterFeature = feature::kPropFilters;
constexpr Code kIsQueryable{"a body's IsQueryable", 2062754286, 0x67, 0xeb160967bb63a9b8};
constexpr Code kPropertyRead{"a body property's read", 1182933946, 0x18A, 0xf0e03f9047c11bd0};
constexpr Code kQueued{"a proxy's queued writes", 3183549718, 0xA4, 0xe40b404682e98799};
constexpr std::uint32_t kActorReadHash = 1077026505;
constexpr Bytes kFilterBytes[] = {
    // cmp esi,20h … call [rax+C8h] (getNbShapes); the shape asked (5th
    // argument) below it; call [rax+D0h] (getShapes, one from it); call
    // [rax+A8h] on the shape (getSimulationFilterData, returned through
    // rdx); its 16 bytes copied out.
    {"an actor's read (a shape's filter)", kActorReadHash, 0x428,
     "83fe207559488b07488bcfff90c8000000448b4d7f443bc80f831d070000488b07448d46e1488d5577"
     "4c896577488bcfff90d0000000488b4d77488d559f488b01ff90a80000000f28459f660fd603660f73d8"
     "08660fd64308"},
    // cmp esi,19h … call [rax+C8h]; mov [rbx],eax: its shape count.
    {"an actor's read (its shapes)", kActorReadHash, 0x55A,
     "83fe197513488b07488bcfff90c80000008903"},
    // jmp to the actor's read: a destruction proxy's +0x50, any other code.
    {"a destruction proxy's read", 3205436849, 0x15B, "e940390300"},
    // call the actor's read: the other proxy classes' +0x50 (their vtables
    // at 0x14448EC20, 0x14448EEE8 and 0x14448F568 in 2.51), past their own
    // codes (0x18, 0x27).
    {"a proxy's read", 143726305, 0x49, "e892560200"},
    {"a proxy's read (a second class)", 1885018232, 0x31, "e83a040200"},
    {"a proxy's read (a third class)", 1502352370, 0x58, "e8c3280000"},
};
// The IsQueryable native: mov rcx,[rip+d] (the manager) at +0x15, its
// calls of kQueued at +0x21 and of kPropertyRead at +0x4B.
constexpr std::size_t kManagerLoad = 0x15, kQueuedCall = 0x21, kReadCall = 0x4B;
constexpr std::uint32_t kShapeCount = 0x19, kShapeFilter = 0x20;
constexpr std::uint32_t kMostShapes = 64;
// A body whose shapes have filters of their own (a node whose filter source
// is its colliders) gets each one back on its own shape (research
// devices.md §13.425): the property write SetSimulationFilter's native
// makes, with one shape named in place of its 0xFFFFFFFF (every shape).
// The native begins a proxy's write batch (+0x61: (batch, proxy) ->
// batch), writes through it (+0x9E: (proxy, queued, record, actor, shape,
// code, data, size, false)) and commits it (+0xB1: (the record's proxy,
// record)); the applier's code 0x20 sets shape i alone when i is below the
// actor's shape count.
constexpr Code kSetFilter{"a body's SetSimulationFilter", 3210159423, 0xCF, 0x99504270d30ba3ee};
constexpr Code kWriteBegin{"a proxy's write batch", 1210388152, 0x157, 0x62ebbe44963cbad8};
constexpr Code kPropertyWrite{"a body property's write", 1403400784, 0xED, 0x2deb7cc01181e6f2};
constexpr Code kWriteCommit{"a proxy's write batch's commit", 1157372833, 0x77, 0x33b332ea2e5a7a3b};
constexpr std::size_t kBeginCall = 0x61, kWriteCall = 0x9E, kCommitCall = 0xB1;
// physicsFilterDataSource's Collider (= Body): each collider's own filter.
constexpr std::int8_t kSourceCollider = 1;

using HookFn = std::uintptr_t (*)(void *, void *);
// The instanced node's hit: a place, an impulse, two floats (+0x1C: an
// impulse is applied when 0 or more; +0x18 read only then, with it).
struct Hit {
  float at[3];
  float impulse[3];
  float extra;
  float apply;
};
static_assert(sizeof(Hit) == 0x20);
// The physics listener's slot 2 (research §13.213): the body's actor, then a
// second index (its shape, likely); no result. The instanced node's own
// zeroes r9 before any read: passed on as given, 0 from our own calls.
using HitFn = void (*)(void *, const Hit *, std::uint32_t actor, std::uint32_t shape);
using LookupFn = std::uintptr_t (*)(std::uint32_t);
using QueuedFn = void *(*)(void *manager, std::uint32_t proxy);
using PropertyReadFn = bool (*)(void *queued, std::uint32_t proxy, std::uint32_t actor,
                                std::uint32_t shape, std::uint32_t code, void *out,
                                std::uint32_t size);
// The native's write batch (0x18 bytes on its stack): the proxy's queued
// writes, the record begun (null: written at once), the proxy.
struct WriteBatch {
  void *queued{};
  void *record{};
  std::uint32_t proxy{};
  std::uint32_t pad{};
};
static_assert(sizeof(WriteBatch) == 0x18);
using WriteBeginFn = WriteBatch *(*)(WriteBatch *, std::uint32_t proxy);
using PropertyWriteFn = void (*)(std::uint32_t proxy, void *queued, void *record,
                                 std::uint32_t actor, std::uint32_t shape, std::uint32_t code,
                                 const void *data, std::uint32_t size, bool flag);
using WriteCommitFn = void (*)(std::uint32_t proxy, void *record);

// Set at load (the hooks and every code check), then at the first frame
// (the rest).
std::array<void *, kClassCount> g_attachTargets{}, g_detachTargets{};
void *g_hitTarget = nullptr;
std::array<HookFn, kClassCount> g_attachOriginals{}, g_detachOriginals{};
// The hit listener as the engine had it (our own wakes and breaks call it,
// past the shield); g_hit is its address, which a listener's vtable names.
HitFn g_hitOriginal = nullptr;
std::string g_why = "not installed";
// Each class's own attach as measured (before its hook).
std::array<std::uintptr_t, kClassCount> g_onAttach{};
HitFn g_hit = nullptr;
LookupFn g_lookup = nullptr;
// The hooks note instances once the first frame's check passed.
std::atomic_bool g_on{false};
// The body filter's read (kPropFilters): measured at load, on with g_on.
void *const *g_manager = nullptr;
QueuedFn g_queued = nullptr;
PropertyReadFn g_propertyRead = nullptr;
WriteBeginFn g_writeBegin = nullptr;
PropertyWriteFn g_propertyWrite = nullptr;
WriteCommitFn g_writeCommit = nullptr;
std::string g_filtersWhy = "not measured";
std::atomic_bool g_filtersOn{false};
// Held bodies' filters read from their shapes, and not; of those read, the
// ones whose shapes differ (game thread).
std::uint64_t g_filtersRead = 0, g_filtersUnread = 0, g_filtersPerShape = 0;
// Why the latest NodeHold that returned false did (game thread; NodeHoldWhy).
std::string g_holdWhy;
std::array<std::atomic<RED4ext::CClass *>, kClassCount> g_classes{};
RED4ext::CClass *g_bodyClass = nullptr;
RED4ext::CClass *g_destructionClass = nullptr;

// The instances streamed in, by node name and by address (the hooks, any
// thread; nothing but these maps under the lock).
struct Noted {
  RED4ext::WeakHandle<RED4ext::ISerializable> weak;
  void *instance{};
  RED4ext::Vector4 at{}; // where its node stands (its setup's place)
  std::uint8_t kind{};   // its kClasses index
};
std::mutex g_lock;
std::unordered_map<std::uint64_t, Noted> g_byName;
std::unordered_map<void *, std::uint64_t> g_byInstance;
std::atomic<std::uint64_t> g_noted{0}, g_twins{0};
// The instances shielded from damage (NodeShield; under g_lock: the hit
// listener runs on whatever thread physics reports on), until when
// (props::ShieldUntil, on Clock). Few: at most the props held and put.
struct Shield {
  void *instance{};
  std::uint32_t index{};
  std::uint64_t untilUs{};
};
constexpr std::size_t kMostShields = 128;
std::vector<Shield> g_shields;
std::atomic<std::size_t> g_shieldCount{0}; // g_shields' size: no lock when none
std::atomic<std::uint64_t> g_shieldedHits{0};
// Game thread.
std::uint64_t g_touches = 0, g_read = 0, g_breaks = 0, g_broke = 0;
// The present bits of each destructible node as last read (game thread):
// a bit that clears between two reads is a break.
std::unordered_map<std::uint64_t, std::array<std::uint64_t, 4>> g_present;
// The woke bits of each instanced node as last read (game thread): a bit
// set between two reads is a touch.
std::unordered_map<std::uint64_t, std::array<std::uint64_t, 4>> g_woke;
std::uint64_t g_wakes = 0;

std::uintptr_t Base() { return reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)); }

// The shields' clock (any thread), in microseconds.
std::uint64_t Clock() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}

// One stub at most, never into a hook (CodeOf): a function another mod
// hooked (RedHotTools: WorldNodeInstance_Initialize) is still read past its
// patch, ours are compared with what was measured before them.
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry, 1); }

// The first code check that failed, for the feature's reason.
std::string g_codeWhy;
void CodeFailed(std::string why) {
  log::Error("node props: {}", why);
  if (g_codeWhy.empty())
    g_codeWhy = std::move(why);
}

std::uint64_t Digest(std::uintptr_t at, std::size_t size) {
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(at)[i]) * 0x100000001B3ull;
  return h;
}

// The function of `code` in this game, 0 if it is not 2.51's (said once).
// Before any hook of ours on it.
std::uintptr_t Measured(const Code &code, std::string_view feature = kFeature) {
  const auto at = Follow(FindAddress(feature, code.what, code.hash));
  if (!at)
    return 0;
  if (!InGameImage(at) || !InGameImage(at + code.size - 1)) {
    CodeFailed(std::format("{} is outside the game's image (0x{:X})", code.what, at));
    return 0;
  }
  if (const auto seen = Digest(at, code.size); seen != code.digest) {
    // Its first bytes are read too: another mod's hook there is named.
    if (const auto by = HookedBy(at); !by.empty())
      CodeFailed(std::format("{} is patched by another mod ({}, at exe+0x{:X})", code.what, by,
                             at - Base()));
    else
      CodeFailed(std::format("{} differs from 2.51 (exe+0x{:X}, digest {:016x})", code.what,
                             at - Base(), seen));
    return 0;
  }
  return at;
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// Before any hook of ours on it.
bool Same(const Bytes &bytes, std::string_view feature = kFeature) {
  const auto base = Follow(FindAddress(feature, bytes.what, bytes.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + bytes.offset);
  const std::size_t n = std::strlen(bytes.hex) / 2;
  if (!InGameImage(base) || !InGameImage(base + bytes.offset + n - 1)) {
    CodeFailed(std::format("{} is outside the game's image (0x{:X})", bytes.what, base));
    return false;
  }
  for (std::size_t i = 0; i < n; ++i) {
    const int high = Nibble(bytes.hex[2 * i]), low = Nibble(bytes.hex[2 * i + 1]);
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      const auto by = HookedBy(base);
      CodeFailed(by.empty()
                     ? std::format("{} differs from 2.51 at +0x{:X}", bytes.what, bytes.offset + i)
                     : std::format("{} differs from 2.51 at +0x{:X} (the function is "
                                   "patched by another mod: {})",
                                   bytes.what, bytes.offset + i, by));
      return false;
    }
  }
  return true;
}

template <class T> T Read(const void *base, std::size_t offset) {
  T value{};
  std::memcpy(&value, static_cast<const std::uint8_t *>(base) + offset, sizeof value);
  return value;
}

float Distance(const RED4ext::Vector4 &a, const RED4ext::Vector4 &b) {
  return std::hypot(a.X - b.X, a.Y - b.Y, a.Z - b.Z);
}

// The name of an instance being attached: its setup's pose (any thread:
// the instance is its attach's to change, not another's).
std::uint64_t NameOf(const void *instance) {
  const auto p = Read<RED4ext::Vector4>(instance, kPosition);
  const auto q = Read<RED4ext::Quaternion>(instance, kOrientation);
  return props::NodeId({p.X, p.Y, p.Z}, {q.i, q.j, q.k, q.r});
}

// Its class's index in kClasses, -1 for any other node.
int KindOf(void *instance) {
  if (!instance)
    return -1;
  const auto *type = static_cast<RED4ext::ISerializable *>(instance)->GetType();
  for (std::size_t k = 0; k < kClassCount; ++k)
    if (type && type == g_classes[k].load(std::memory_order_relaxed))
      return static_cast<int>(k);
  return -1;
}

// A proxy's actor count (0: no object): its object's vtable +0x48, as the
// engine's own (inlined) count calls it (kNumActors).
std::uint32_t NumActors(std::uint32_t proxy) {
  const auto object = g_lookup ? g_lookup(proxy) : 0;
  if (!object)
    return 0;
  const auto vtable = Read<std::uintptr_t>(reinterpret_cast<const void *>(object), 0);
  if (!InGameImage(vtable))
    return 0;
  using CountFn = std::uint32_t (*)(std::uintptr_t);
  const auto count = Read<std::uintptr_t>(reinterpret_cast<const void *>(vtable), kActorCount);
  return InGameImage(count) ? reinterpret_cast<CountFn>(count)(object) : 0;
}

// A body's filters (core props::BodyFilters: one on every shape, or each
// shape's own), and the ones kept for the bodies held (props::FilterKeep).
// The game thread (the scripts' NodeHold), under its own lock all the same.
using Filters = props::BodyFilters;
std::mutex g_keptLock;
props::FilterKeep g_kept;
// Held bodies whose filters came from another instance of their node
// (their own read zero on every shape; game thread).
std::uint64_t g_filtersFromSiblings = 0;

props::Filter ToFilter(const RED4ext::physics::SimulationFilter &f) { return {f.mask1, f.mask2}; }
RED4ext::physics::SimulationFilter ToEngine(const props::Filter &f) {
  RED4ext::physics::SimulationFilter out{};
  out.mask1 = f.mask1;
  out.mask2 = f.mask2;
  return out;
}

bool KeptFilters(std::uint64_t node, std::uint32_t instance, bool held, Filters &out) {
  std::lock_guard _(g_keptLock);
  return g_kept.Take(node, instance, held, out);
}

bool Keep(std::uint64_t node, std::uint32_t instance, const Filters &filters) {
  std::lock_guard _(g_keptLock);
  return g_kept.Keep(node, instance, filters);
}

// One property of a body as the engine reads it (kPropertyRead, after
// the proxy's queued writes). `out` holds `size` bytes and more.
bool PropertyOf(std::uint32_t proxy, std::uint32_t actor, std::uint32_t shape, std::uint32_t code,
                void *out, std::uint32_t size) {
  auto *manager = g_manager ? *g_manager : nullptr;
  if (!manager || !g_queued || !g_propertyRead)
    return false;
  return g_propertyRead(g_queued(manager, proxy), proxy, actor, shape, code, out, size);
}

// One shape's simulation filter written as SetSimulationFilter's native
// writes every shape's (kSetFilter: its batch begun, written, committed).
// False: the write is not measured.
bool WriteShapeFilter(std::uint32_t proxy, std::uint32_t actor, std::uint32_t shape,
                      const RED4ext::physics::SimulationFilter &filter) {
  if (!g_writeBegin || !g_propertyWrite || !g_writeCommit)
    return false;
  WriteBatch batch{};
  auto *begun = g_writeBegin(&batch, proxy);
  g_propertyWrite(begun->proxy, begun->queued, begun->record, actor, shape, kShapeFilter, &filter,
                  sizeof filter, false);
  if (begun->record) {
    g_writeCommit(Read<std::uint32_t>(begun->record, 0), begun->record);
    begun->record = nullptr;
  }
  return true;
}

// BodyFilter's answer for a body that has an actor and no shape: it
// touches nothing (a PhysX actor collides only through its shapes).
constexpr const char *kNoShape = "it has no shape";
// Its shapes read, every one zero: zeroed already (ours, or a write that
// went astray), nothing of its own to put back.
constexpr const char *kAllZero = "every shape's filter is zero";

// A body's simulation filters as its shapes have them now (game thread).
// Null: read, one on every shape or each its own (`each`: put back shape by
// shape, which needs the write measured). Otherwise the step that failed:
// the read off, the shape count unread, no shape (or more than we read),
// a shape's filter unread, every shape's zero (nothing to put back: one
// zeroed already).
const char *BodyFilter(std::uint32_t proxy, std::uint32_t actor, Filters &out) {
  if (!g_filtersOn.load(std::memory_order_relaxed))
    return "the read is off";
  // Room past what is asked: a proxy class we did not read writes its own.
  struct alignas(16) Room {
    std::uint8_t bytes[32];
  };
  Room room{};
  if (!PropertyOf(proxy, actor, 0, kShapeCount, &room, sizeof(std::uint32_t)))
    return "its shape count was not read";
  const auto shapes = Read<std::uint32_t>(room.bytes, 0);
  out.shapes = shapes;
  if (shapes == 0)
    return kNoShape;
  if (shapes > kMostShapes)
    return "it has more than 64 shapes";
  std::vector<props::Filter> each(shapes);
  bool differ = false;
  for (std::uint32_t i = 0; i < shapes; ++i) {
    room = {};
    if (!PropertyOf(proxy, actor, i, kShapeFilter, &room,
                    sizeof(RED4ext::physics::SimulationFilter)))
      return "a shape's filter was not read";
    each[i] = ToFilter(Read<RED4ext::physics::SimulationFilter>(room.bytes, 0));
    differ = differ || !(each[i] == each[0]);
  }
  if (differ && !g_propertyWrite)
    return "its shapes' filters differ and the shape write is not measured";
  out.one = each[0];
  out.each.clear();
  if (differ)
    out.each = std::move(each);
  if (!props::Known(out))
    return kAllZero;
  return nullptr;
}

const char *CountedBodyFilter(std::uint32_t proxy, std::uint32_t actor, Filters &out) {
  if (!g_filtersOn.load(std::memory_order_relaxed))
    return "the read is off";
  const auto *why = BodyFilter(proxy, actor, out);
  ++(why ? g_filtersUnread : g_filtersRead);
  if (!why && !out.each.empty())
    ++g_filtersPerShape;
  return why;
}

// On whatever thread streams the world: the class's own attach (inside the
// engine's attach, which sets kAttaching around it and kAttached after),
// then the instance noted. No engine call under our lock; no log.
template <std::size_t K> std::uintptr_t AttachDetour(void *instance, void *context) {
  const auto result = g_attachOriginals[K](instance, context);
  const int kind = g_on.load(std::memory_order_relaxed) ? KindOf(instance) : -1;
  if (kind == static_cast<int>(K) && (Read<std::uint8_t>(instance, kState) & kAttaching)) {
    const auto name = NameOf(instance);
    const auto at = Read<RED4ext::Vector4>(instance, kPosition);
    // Its weak handle (the instance's own, made with it): taken and, when
    // not kept, let go outside our lock.
    RED4ext::WeakHandle<RED4ext::ISerializable> weak =
        static_cast<RED4ext::ISerializable *>(instance)->ref;
    std::lock_guard _(g_lock);
    if (g_byName.contains(name)) {
      // Two nodes posed alike (a node in two sectors' levels at once): the
      // first one streamed in is the prop.
      g_twins.fetch_add(1, std::memory_order_relaxed);
    } else {
      g_byName.emplace(name, Noted{std::move(weak), instance, at, static_cast<std::uint8_t>(kind)});
      g_byInstance[instance] = name;
      g_noted.fetch_add(1, std::memory_order_relaxed);
    }
  }
  return result;
}

// The class's own detach (the engine's calls it while kAttached is set).
template <std::size_t K> std::uintptr_t DetachDetour(void *instance, void *context) {
  RED4ext::WeakHandle<RED4ext::ISerializable> dropped;
  {
    std::lock_guard _(g_lock);
    if (const auto it = g_byInstance.find(instance); it != g_byInstance.end()) {
      if (const auto named = g_byName.find(it->second);
          named != g_byName.end() && named->second.instance == instance) {
        dropped = std::move(named->second.weak);
        g_byName.erase(named);
      }
      g_byInstance.erase(it);
    }
    if (std::erase_if(g_shields, [&](const Shield &s) { return s.instance == instance; }))
      g_shieldCount.store(g_shields.size(), std::memory_order_relaxed);
  }
  return g_detachOriginals[K](instance, context);
}

template <std::size_t... K> constexpr auto Detours(std::index_sequence<K...>) {
  return std::pair{std::array<HookFn, sizeof...(K)>{&AttachDetour<K>...},
                   std::array<HookFn, sizeof...(K)>{&DetachDetour<K>...}};
}
constexpr auto kDetours = Detours(std::make_index_sequence<kClassCount>{});

// On whatever thread physics reports a hit on an instanced node's instance:
// a shielded instance's hit is handed on as a wake alone (no impulse, none
// applied: no damage, research §13.215), any other untouched. No engine
// call under our lock; no log.
void HitDetour(void *listener, const Hit *hit, std::uint32_t index, std::uint32_t shape) {
  if (hit && listener && g_shieldCount.load(std::memory_order_relaxed) > 0) {
    void *instance = static_cast<std::uint8_t *>(listener) - kListener;
    const auto now = Clock();
    bool shielded = false;
    {
      std::lock_guard _(g_lock);
      for (const auto &shield : g_shields)
        if (shield.instance == instance && shield.index == index &&
            props::Shielded(shield.untilUs, now))
          shielded = true;
    }
    if (shielded) {
      g_shieldedHits.fetch_add(1, std::memory_order_relaxed);
      const Hit wake{.at = {hit->at[0], hit->at[1], hit->at[2]},
                     .impulse = {},
                     .extra = hit->extra,
                     .apply = -1.f};
      g_hitOriginal(listener, &wake, index, shape);
      return;
    }
  }
  g_hitOriginal(listener, hit, index, shape);
}

// A streamed instance, held while we read it: attached, its class's own
// attach (the one that reads its proxy), its proxy and its bodies' count.
struct Held {
  RED4ext::Handle<RED4ext::ISerializable> strong;
  std::uint8_t *instance{};
  Kind kind{};
  std::uint32_t proxy{}, bodies{};
};

bool Hold(const RED4ext::WeakHandle<RED4ext::ISerializable> &weak, std::uint8_t kind, Held &out) {
  if (kind >= kClassCount)
    return false;
  out.strong = weak.Lock();
  if (!out.strong)
    return false;
  auto *instance = reinterpret_cast<std::uint8_t *>(out.strong.GetPtr());
  if (!(instance[kState] & kAttached))
    return false;
  const auto vtable = Read<std::uintptr_t>(instance, 0);
  if (!InGameImage(vtable))
    return false;
  // The slot names the attach itself (whose first bytes are our hook's jump
  // now: not followed), or a jump to it.
  const auto slot = reinterpret_cast<const std::uintptr_t *>(vtable)[kAttachSlot];
  if (slot != g_onAttach[kind] && Follow(slot) != g_onAttach[kind])
    return false;
  const auto &cls = kClasses[kind];
  out.instance = instance;
  out.kind = cls.kind;
  out.proxy = Read<std::uint32_t>(instance, cls.proxy);
  std::uint32_t bodies = 0;
  if (cls.kind == Kind::Instanced) {
    const auto *node = Read<const std::uint8_t *>(instance, kNode);
    if (!node)
      return false;
    bodies = Read<std::uint32_t>(node, kInstanceCount);
  } else if (cls.kind == Kind::Dynamic) {
    bodies = 1;
  } else {
    bodies = NumActors(out.proxy);
  }
  out.bodies = std::min<std::uint32_t>(bodies, static_cast<std::uint32_t>(props::kMaxNodeBodies));
  return true;
}

// An instanced node's destruction controller (null: it never breaks).
const std::uint8_t *Controller(const Held &held) {
  return held.kind == Kind::Instanced ? Read<const std::uint8_t *>(held.instance, kController)
                                      : nullptr;
}

std::array<std::uint64_t, 4> Present(const Held &held) {
  std::array<std::uint64_t, 4> bits{};
  std::memcpy(bits.data(), held.instance + kPresent, sizeof bits);
  return bits;
}

// An instanced node's woke bits (none for the other nodes: no listener).
std::array<std::uint64_t, 4> Woke(const Held &held) {
  std::array<std::uint64_t, 4> bits{};
  if (held.kind == Kind::Instanced)
    std::memcpy(bits.data(), held.instance + kWoke, sizeof bits);
  return bits;
}

// The instanced node's hit listener, if it is the one measured (kHit).
std::uint8_t *Listener(const Held &held) {
  if (held.kind != Kind::Instanced || !g_hit)
    return nullptr;
  auto *listener = held.instance + kListener;
  const auto vtable = Read<std::uintptr_t>(listener, 0);
  if (!InGameImage(vtable))
    return nullptr;
  // The slot names the function itself (whose first bytes are our hook's
  // jump now: not followed), or a jump to it.
  const auto slot = reinterpret_cast<const std::uintptr_t *>(vtable)[2];
  const auto hit = reinterpret_cast<std::uintptr_t>(g_hit);
  if (slot != hit && Follow(slot) != hit)
    return nullptr;
  return listener;
}

// Where an instanced node's instance `i` stands as its sector puts it: its
// node's pose applied to its instanceTransforms entry.
RED4ext::Vector4 PlaceOf(const Held &held, std::uint32_t i) {
  const auto p = Read<RED4ext::Vector4>(held.instance, kPosition);
  const auto q = Read<RED4ext::Quaternion>(held.instance, kOrientation);
  const auto *node = Read<const std::uint8_t *>(held.instance, kNode);
  const auto *data = node ? Read<const std::uint8_t *>(node, kInstanceData) : nullptr;
  if (!data)
    return p;
  const auto v = Read<RED4ext::Vector4>(data, static_cast<std::size_t>(i) * 0x20);
  // v + 2w(u x v) + 2u x (u x v), u = (i j k), w = r.
  const float tx = 2.f * (q.j * v.Z - q.k * v.Y);
  const float ty = 2.f * (q.k * v.X - q.i * v.Z);
  const float tz = 2.f * (q.i * v.Y - q.j * v.X);
  return {p.X + v.X + q.r * tx + (q.j * tz - q.k * ty),
          p.Y + v.Y + q.r * ty + (q.k * tx - q.i * tz),
          p.Z + v.Z + q.r * tz + (q.i * ty - q.j * tx), 1.f};
}

bool IsSet(const std::array<std::uint64_t, 4> &bits, std::uint32_t i) {
  return (bits[i >> 6] >> (i & 63)) & 1;
}

// The body natives no game script declares (research devices.md §13.220).
constexpr const char *kBodyNatives[] = {"GetLinearVelocity", "SetLinearVelocity", "SetIsSleeping",
                                        "SetSimulationFilter"};

// A native method of `context`'s class, called with `args` and its result
// written to `ret`, whatever its RTTI lists. A native the game's scripts do
// not declare has no parameter and no result there (the scripts' bundle
// gives them), so Red::CallVirtual refuses it, every time (its count check:
// `prop velocity` on every push, no node touch ever read, 2026-12-05); its
// handler reads its parameters off the frame and writes its result all the
// same. Each argument goes on the frame as the VM's own param opcode, as
// RedLib's calls do. False: no such native.
struct NativeArg {
  RED4ext::rtti::IType *type;
  void *value;
};
bool CallNative(RED4ext::IScriptable *context, RED4ext::CName name, NativeArg ret,
                std::initializer_list<NativeArg> args) {
  constexpr char kParamOp = 27, kParamEndOp = 38;
  constexpr std::size_t kMost = 4;
  if (!context || args.size() > kMost)
    return false;
  auto *func = Red::GetMemberFunction(context->GetType(), name);
  if (!func || !func->flags.isNative)
    return false;
  char code[kMost * (1 + 2 * sizeof(void *)) + 1];
  char *at = code;
  for (const auto &arg : args) {
    if (!arg.type || !arg.value)
      return false;
    *at++ = kParamOp;
    std::memcpy(at, &arg.type, sizeof(void *));
    at += sizeof(void *);
    std::memcpy(at, &arg.value, sizeof(void *));
    at += sizeof(void *);
  }
  *at = kParamEndOp;
  RED4ext::CStackFrame frame(nullptr, code);
  frame.func = func;
  return Red::Detail::CallFunctionWithFrame(func, context, &frame, ret.value, ret.type);
}

template <typename T> NativeArg ArgOf(T &value) { return {Red::ResolveType<T>(), &value}; }
constexpr NativeArg kNoResult{nullptr, nullptr};

RED4ext::Handle<RED4ext::IScriptable> MakeBody(std::uint32_t proxy, std::uint32_t actor) {
  if (!g_bodyClass)
    return {};
  auto *instance = static_cast<RED4ext::IScriptable *>(g_bodyClass->CreateInstance(true));
  if (!instance)
    return {};
  RED4ext::Handle<RED4ext::IScriptable> body(instance);
  auto *bytes = reinterpret_cast<std::uint8_t *>(instance);
  std::memcpy(bytes + kBodyProxy, &proxy, sizeof proxy);
  std::memcpy(bytes + kBodyActor, &actor, sizeof actor);
  return body;
}

// One reused interface for the scans (the game thread only). At namespace
// scope, as the touches' list (NodeTouches): released by
// RemoveNodePropHooks while the engine is there, not by the DLL's static
// teardown after it.
RED4ext::Handle<RED4ext::IScriptable> g_scratch;
bool g_scratchMade = false;
RED4ext::Handle<RED4ext::IScriptable> &Scratch() {
  if (!g_scratchMade) {
    g_scratchMade = true;
    g_scratch = MakeBody(0, 0);
  }
  return g_scratch;
}

bool ReadBody(RED4ext::IScriptable *body, std::uint32_t proxy, std::uint32_t actor,
              NodeBodyRead &out, bool always) {
  auto *bytes = reinterpret_cast<std::uint8_t *>(body);
  std::memcpy(bytes + kBodyProxy, &proxy, sizeof proxy);
  std::memcpy(bytes + kBodyActor, &actor, sizeof actor);
  RED4ext::Vector4 velocity{};
  if (!CallNative(body, "GetLinearVelocity", ArgOf(velocity), {}))
    return false;
  ++g_read;
  out.speed = std::hypot(velocity.X, velocity.Y, velocity.Z);
  // At rest (asleep): no further read, unless all of it is asked for.
  if (!always && !(out.speed >= props::kNodeTouchSpeed))
    return true;
  RED4ext::Transform pose{};
  Red::CallVirtual(body, "IsSimulated", out.simulated);
  Red::CallVirtual(body, "IsKinematic", out.kinematic);
  Red::CallVirtual(body, "GetTransform", pose);
  out.position = pose.position;
  return true;
}

// The streamed nodes standing within `reach` of `at`.
struct Seen {
  std::uint64_t name{};
  RED4ext::WeakHandle<RED4ext::ISerializable> weak;
  std::uint8_t kind{};
};
// NodeTouches' pass over the bodies near our V, a few each call (the game
// thread only).
std::vector<Seen> g_touchList;
std::size_t g_touchNext = 0;
std::vector<Seen> Snapshot(const RED4ext::Vector4 &at, float reach) {
  std::vector<Seen> out;
  std::lock_guard _(g_lock);
  for (const auto &[name, noted] : g_byName)
    if (Distance(noted.at, at) <= reach)
      out.push_back({name, noted.weak, noted.kind});
  return out;
}

bool Find(std::uint64_t node, Held &held) {
  RED4ext::WeakHandle<RED4ext::ISerializable> weak;
  std::uint8_t kind = 0;
  {
    std::lock_guard _(g_lock);
    const auto it = g_byName.find(node);
    if (it == g_byName.end())
      return false;
    weak = it->second.weak;
    kind = it->second.kind;
  }
  return Hold(weak, kind, held);
}
} // namespace

namespace {
// Every hook of ours let go (at load, after a refusal; at unload).
void Unhook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  for (auto *targets : {&g_attachTargets, &g_detachTargets})
    for (auto *&target : *targets) {
      if (target)
        sdk->hooking->Detach(handle, target);
      target = nullptr;
    }
  if (g_hitTarget)
    sdk->hooking->Detach(handle, g_hitTarget);
  g_hitTarget = nullptr;
}

// Every function this feature reads the code of, checked before any hook
// (a hooked function's first bytes are the hook's): false names the first.
bool CodeChecked(std::uintptr_t &hit) {
  bool ok = true;
  for (const auto &bytes : kBytes)
    ok = Same(bytes) && ok; // every mismatch named at once
  for (std::size_t k = 0; k < kClassCount; ++k) {
    g_onAttach[k] = Follow(FindAddress(kFeature, kClasses[k].name, kClasses[k].attachHash));
    ok = g_onAttach[k] != 0 && Measured(kDetaches[k]) != 0 && ok;
  }
  ok = Measured(kGetTransform) != 0 && ok;
  g_lookup = reinterpret_cast<LookupFn>(Measured(kLookup));
  ok = g_lookup && Measured(kNumActors) != 0 && ok;
  hit = Measured(kHit);
  return ok && hit;
}

// rel32 operand of the instruction at `code` + `at` (`size` bytes long):
// where it lands, from the end of the instruction.
std::uintptr_t TargetOf(std::uintptr_t code, std::size_t at, std::size_t size) {
  const auto rel = static_cast<std::intptr_t>(
      Read<std::int32_t>(reinterpret_cast<const void *>(code), at + size - 4));
  return code + at + size + static_cast<std::uintptr_t>(rel);
}

// The shape filter's write (WriteShapeFilter), on with the read: its three
// functions by digest, called by SetSimulationFilter's native (by digest)
// where measured. Not measured: a body whose shapes differ is left
// colliding, its reason said (`prop held colliding`), the rest as before.
void ShapeWriteChecked() {
  const auto native = Measured(kSetFilter, kFilterFeature);
  const auto begin = Measured(kWriteBegin, kFilterFeature);
  const auto write = Measured(kPropertyWrite, kFilterFeature);
  const auto commit = Measured(kWriteCommit, kFilterFeature);
  if (!native || !begin || !write || !commit)
    return;
  if (TargetOf(native, kBeginCall, 5) != begin || TargetOf(native, kWriteCall, 5) != write ||
      TargetOf(native, kCommitCall, 5) != commit) {
    CodeFailed("a body's SetSimulationFilter no longer writes through the batch measured");
    return;
  }
  g_writeBegin = reinterpret_cast<WriteBeginFn>(begin);
  g_propertyWrite = reinterpret_cast<PropertyWriteFn>(write);
  g_writeCommit = reinterpret_cast<WriteCommitFn>(commit);
}

// The body filter's read (none of it hooked), its reason in g_filtersWhy:
// its code by digest and bytes, then the IsQueryable native's calls, which
// must be the two measured, and its manager.
bool FiltersChecked() {
  const auto before = std::exchange(g_codeWhy, std::string());
  bool ok = true;
  for (const auto &bytes : kFilterBytes)
    ok = Same(bytes, kFilterFeature) && ok;
  const auto native = Measured(kIsQueryable, kFilterFeature);
  const auto read = Measured(kPropertyRead, kFilterFeature);
  const auto queued = Measured(kQueued, kFilterFeature);
  ok = native && read && queued && ok;
  if (ok) {
    const auto *code = reinterpret_cast<const void *>(native);
    // rel32 operands: from the end of their instruction.
    const auto target = [&](std::size_t at, std::size_t size) {
      const auto rel = static_cast<std::intptr_t>(Read<std::int32_t>(code, at + size - 4));
      return native + at + size + static_cast<std::uintptr_t>(rel);
    };
    const auto manager = target(kManagerLoad, 7);
    if (target(kQueuedCall, 5) != queued || target(kReadCall, 5) != read || !InGameImage(manager)) {
      CodeFailed("a body's IsQueryable no longer calls the property read measured");
      ok = false;
    } else {
      g_manager = reinterpret_cast<void *const *>(manager);
      g_queued = reinterpret_cast<QueuedFn>(queued);
      g_propertyRead = reinterpret_cast<PropertyReadFn>(read);
    }
  }
  if (ok)
    ShapeWriteChecked();
  g_filtersWhy = ok ? std::string()
                    : std::format("the body filter's read differs from 2.51: {}",
                                  g_codeWhy.empty() ? "its address" : g_codeWhy);
  g_codeWhy = before;
  return ok;
}
} // namespace

std::string InstallNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  std::uintptr_t hit = 0;
  g_codeWhy.clear();
  FiltersChecked();
  if (!CodeChecked(hit)) {
    g_why = g_codeWhy.empty()
                ? std::string("the world nodes' code differs from 2.51")
                : std::format("the world nodes' code differs from 2.51: {}", g_codeWhy);
    return "off (code differs from 2.51)";
  }
  // Each class's own attach and detach (the engine's attach and detach that
  // call them are inlined in 2.51), then the hit listener: a shielded
  // instance takes no damage (NodeShield).
  for (std::size_t k = 0; k < kClassCount; ++k) {
    auto *attach = reinterpret_cast<void *>(g_onAttach[k]);
    auto *detach = reinterpret_cast<void *>(Measured(kDetaches[k]));
    if (!sdk->hooking->Attach(handle, attach, reinterpret_cast<void *>(kDetours.first[k]),
                              reinterpret_cast<void **>(&g_attachOriginals[k]))) {
      Unhook(sdk, handle);
      g_why = std::format("could not hook {}'s attach", kClasses[k].name);
      return "off (hook refused)";
    }
    g_attachTargets[k] = attach;
    if (!sdk->hooking->Attach(handle, detach, reinterpret_cast<void *>(kDetours.second[k]),
                              reinterpret_cast<void **>(&g_detachOriginals[k]))) {
      Unhook(sdk, handle);
      g_why = std::format("could not hook {}'s detach", kClasses[k].name);
      return "off (hook refused)";
    }
    g_detachTargets[k] = detach;
  }
  if (!sdk->hooking->Attach(handle, reinterpret_cast<void *>(hit),
                            reinterpret_cast<void *>(&HitDetour),
                            reinterpret_cast<void **>(&g_hitOriginal))) {
    Unhook(sdk, handle);
    g_hitOriginal = nullptr;
    g_why = "could not hook the instanced node's hit";
    return "off (hook refused)";
  }
  g_hitTarget = reinterpret_cast<void *>(hit);
  g_why.clear();
  return "hooked (world node props noted as they stream; their hits shielded while placed)";
}

void RemoveNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_on = false;
  Unhook(sdk, handle);
  g_shieldCount = 0;
  // The engine handles we keep, released while the engine is there.
  g_touchList.clear();
  g_touchNext = 0;
  g_scratch.Reset();
  g_filtersOn = false;
  {
    std::lock_guard _(g_keptLock);
    g_kept = {};
  }
  std::unordered_map<std::uint64_t, Noted> dropped;
  std::lock_guard _(g_lock);
  dropped.swap(g_byName);
  g_byInstance.clear();
  g_shields.clear();
}

void CheckNodeProps() {
  const auto f = kFeature;
  if (!g_hitTarget) {
    FeatureOff(f, g_why);
    FeatureOff(kFilterFeature, "node props is off");
    return;
  }
  bool ok = ClassSizeIs(f, "worldINodeInstance", 0x90);
  for (const auto &cls : kClasses)
    ok = ClassSizeIs(f, cls.name, cls.size) && ok;
  ok = ClassSizeIs(f, kBodyClass, 0x48) && ok;
  ok = ClassSizeIs(f, kDestructionClass, 0x340) && ok;
  ok = PropertyAt(f, kNodeClass, "instanceTransforms", 0xB8) && ok;
  ok = PropertyAt(f, kNodeClass, "systemsToNotifyFlags", kNotifyAsked) && ok;
  // Measured at load, before its hook (its first bytes are the hook's now).
  g_hit = reinterpret_cast<HitFn>(g_hitTarget);
  ok = g_hit && g_hitOriginal && g_lookup && ok;
  auto *rtti = RED4ext::CRTTISystem::Get();
  std::array<RED4ext::CClass *, kClassCount> classes{};
  for (std::size_t k = 0; k < kClassCount; ++k) {
    classes[k] = rtti->GetClass(kClasses[k].name);
    ok = g_onAttach[k] && classes[k] && ok;
  }
  g_bodyClass = rtti->GetClass(kBodyClass);
  g_destructionClass = rtti->GetClass(kDestructionClass);
  for (const auto *name : kBodyNatives) {
    auto *native = g_bodyClass ? Red::GetMemberFunction(g_bodyClass, name) : nullptr;
    if (!native || !native->flags.isNative) {
      log::Warn("node props: {}.{} is not a native here", kBodyClass, name);
      ok = false;
    }
  }
  if (!ok || !g_bodyClass || !g_destructionClass) {
    FeatureOff(f, "the world nodes' layout differs from 2.51");
    FeatureOff(kFilterFeature, "node props is off");
    return;
  }
  for (std::size_t k = 0; k < kClassCount; ++k)
    g_classes[k] = classes[k];
  g_on = true;
  FeatureOn(f);
  // A held body's filter: read and put back, or its node's alone.
  if (g_filtersWhy.empty() && g_propertyRead) {
    g_filtersOn = true;
    FeatureOn(kFilterFeature);
  } else {
    FeatureOff(kFilterFeature, g_filtersWhy);
  }
  log::Info("node props: on (2.51 layout: instanced destructible, dynamic mesh and physical "
            "destruction nodes; a body is its node proxy's actor)");
}

Red::Handle<Red::IScriptable> NodeBody(std::uint64_t node, std::uint32_t instance) {
  if (!g_on.load(std::memory_order_relaxed) || instance >= props::kMaxNodeBodies)
    return {};
  Held held;
  if (!Find(node, held) || instance >= held.bodies)
    return {};
  // A broken instance has no body any more.
  if (Controller(held) && !IsSet(Present(held), instance))
    return {};
  return MakeBody(held.proxy, instance);
}

// The simulation filter of a physicsFilterData (its own RTTI). False: none.
bool FilterOf(const RED4ext::Handle<RED4ext::ISerializable> *data,
              RED4ext::physics::SimulationFilter &out) {
  if (!data || !*data)
    return false;
  auto *dataType = data->GetPtr()->GetType();
  auto *filter = dataType ? dataType->GetProperty("simulationFilter") : nullptr;
  if (!filter)
    return false;
  out = *filter->GetValuePtr<RED4ext::physics::SimulationFilter>(data->GetPtr());
  return true;
}

// A physical destruction node's filter, the same for every piece: its
// pieces take the filter of their level (`destructionLevelData`, one
// `filterData` each, RTTI), and which level a body is cannot be read, so
// only a node whose levels all have one filter has one to put back. In the
// 2.50 sectors round Watson (pass 6, tools/archive's cached 2.50 files),
// 455 of 1,662 such nodes: the rest name "Destructible" and "Debris" by
// level. False: none read, or not one for every level.
bool LevelsFilter(RED4ext::ISerializable *node, RED4ext::CClass *type,
                  RED4ext::physics::SimulationFilter &out) {
  auto *levels = type->GetProperty("destructionLevelData");
  if (!levels || !levels->type || levels->type->GetType() != RED4ext::ERTTIType::Array)
    return false;
  auto *array = static_cast<RED4ext::CRTTIBaseArrayType *>(levels->type);
  auto *element = array->GetInnerType();
  if (!element || element->GetType() != RED4ext::ERTTIType::Class)
    return false;
  auto *data = static_cast<RED4ext::CClass *>(element)->GetProperty("filterData");
  if (!data)
    return false;
  auto *instance = levels->GetValuePtr<void>(node);
  const auto count = instance ? array->GetLength(instance) : 0u;
  if (count == 0)
    return false;
  for (std::uint32_t i = 0; i < count; ++i) {
    auto *level = array->GetElement(instance, i);
    RED4ext::physics::SimulationFilter filter{};
    if (!level ||
        !FilterOf(data->GetValuePtr<RED4ext::Handle<RED4ext::ISerializable>>(level), filter))
      return false;
    if (i > 0 && (filter.mask1 != out.mask1 || filter.mask2 != out.mask2))
      return false;
    out = filter;
  }
  return true;
}

// The simulation filter its node gives its bodies (its `filterData`, RTTI:
// the node's own, as the sector has it; a physical destruction node's, the
// one of all its levels). Null: read. Otherwise why not: none named, or
// an instanced node whose `filterDataSource` is Collider (each of its
// colliders' own: its node's is not theirs).
const char *OwnFilter(const Held &held, RED4ext::physics::SimulationFilter &out) {
  auto *node = Read<RED4ext::ISerializable *>(held.instance, kNode);
  auto *type = node ? node->GetType() : nullptr;
  if (!type)
    return "its node is gone";
  if (held.kind == Kind::Pieces)
    return LevelsFilter(node, type, out) ? nullptr : "its levels name no one filter";
  if (auto *source = type->GetProperty("filterDataSource");
      source && *source->GetValuePtr<std::int8_t>(node) == kSourceCollider)
    return "its node takes its colliders' own filters";
  auto *property = type->GetProperty("filterData");
  if (!property ||
      !FilterOf(property->GetValuePtr<RED4ext::Handle<RED4ext::ISerializable>>(node), out))
    return "its node names none";
  return nullptr;
}

namespace {
// Its filters put back: one on every shape through SetSimulationFilter,
// else each shape's own through the property write.
bool PutBack(const RED4ext::Handle<RED4ext::IScriptable> &body, std::uint32_t proxy,
             std::uint32_t actor, const Filters &filters) {
  if (filters.each.empty()) {
    auto one = ToEngine(filters.one);
    return CallNative(body.GetPtr(), "SetSimulationFilter", kNoResult, {ArgOf(one)});
  }
  for (std::uint32_t i = 0; i < filters.each.size(); ++i)
    if (!WriteShapeFilter(proxy, actor, i, ToEngine(filters.each[i])))
      return false;
  return true;
}

// Zeroed (it touches nothing) with the writes its put back makes
// (props::ZeroShapeByShape): the engine queues a body's writes by code,
// actor and shape, so a zero on every shape and a put back shape by shape
// would not replace each other (research devices.md §13.437).
bool ZeroBody(const RED4ext::Handle<RED4ext::IScriptable> &body, std::uint32_t proxy,
              std::uint32_t actor, const Filters &filters) {
  if (props::ZeroShapeByShape(filters)) {
    for (std::uint32_t i = 0; i < filters.each.size(); ++i)
      if (!WriteShapeFilter(proxy, actor, i, {}))
        return false;
    return true;
  }
  RED4ext::physics::SimulationFilter zero{};
  return CallNative(body.GetPtr(), "SetSimulationFilter", kNoResult, {ArgOf(zero)});
}

// A body of an instanced node whose shapes all read zero: its own filters
// from another instance of its node (one mesh, so the same colliders and
// their own filters; props::FilterKeep::Sibling): one kept, else one read
// now, with as many shapes and known. False: none.
constexpr std::uint32_t kMostSiblingsRead = 32;
bool SiblingFilters(std::uint64_t node, std::uint32_t instance, const Held &found, Filters &out) {
  if (found.kind != Kind::Instanced || out.shapes == 0 ||
      !g_filtersOn.load(std::memory_order_relaxed))
    return false;
  const auto shapes = out.shapes;
  {
    std::lock_guard _(g_keptLock);
    if (g_kept.Sibling(node, instance, shapes, out))
      return true;
  }
  std::vector<Filters> read;
  for (std::uint32_t i = 0; i < found.bodies && read.size() < kMostSiblingsRead; ++i) {
    if (i == instance)
      continue;
    Filters theirs;
    const auto *why = BodyFilter(found.proxy, i, theirs);
    if (!why || why == kAllZero)
      read.push_back(std::move(theirs));
  }
  const auto *sibling = props::SiblingOf(read, shapes);
  if (!sibling)
    return false;
  out = *sibling;
  return true;
}

bool Refused(std::string why) {
  g_holdWhy = std::move(why);
  return false;
}

// Bodies held with no shape (NodeHold): touching nothing for now, their
// shape count read again while they are held, once a second at most
// (NodeRecheck): shapes that came are zeroed then, the normal way. The
// game thread, under its own lock all the same.
struct Shapeless {
  std::uint64_t node{};
  std::uint32_t instance{};
  std::uint64_t nextUs{};
};
constexpr std::size_t kMostShapeless = 64;
constexpr std::uint64_t kShapelessEveryUs = 1'000'000;
std::mutex g_shapelessLock;
std::vector<Shapeless> g_shapeless;

void NoteShapeless(std::uint64_t node, std::uint32_t instance, bool held) {
  std::lock_guard _(g_shapelessLock);
  std::erase_if(g_shapeless,
                [&](const Shapeless &s) { return s.node == node && s.instance == instance; });
  if (!held)
    return;
  if (g_shapeless.size() >= kMostShapeless)
    g_shapeless.erase(g_shapeless.begin());
  g_shapeless.push_back({node, instance, Clock() + kShapelessEveryUs});
}

// Held touching nothing: its filters read (the shapes', else its node's,
// else, every shape zero on an instanced node, another instance's) and
// kept, then zeroed. 1 zeroed, 0 it has no shape (nothing to zero), -1
// refused (g_holdWhy).
int ZeroHeld(std::uint64_t node, std::uint32_t instance, const Held &found,
             const RED4ext::Handle<RED4ext::IScriptable> &body) {
  Filters filters;
  if (!KeptFilters(node, instance, true, filters)) {
    const auto *shapes = CountedBodyFilter(found.proxy, instance, filters);
    const char *own = nullptr;
    if (shapes) {
      RED4ext::physics::SimulationFilter mine{};
      own = OwnFilter(found, mine);
      if (!own) {
        filters.one = ToFilter(mine);
        filters.each.clear();
      }
    }
    // No shape (its count read, none: pair-crowd-crossings 2026-12-21, a
    // destruction node's piece): it touches nothing, held as it is,
    // kinematic, nothing zeroed or kept (its release then writes nothing).
    // A read that failed is the fallback below.
    if (shapes == kNoShape && own)
      return 0;
    if (shapes && own) {
      // Every shape zero on a node whose filters are its colliders' (a body
      // let go zero: spectate-ride-av 2026-12-21): its node's other
      // instances have the same colliders.
      if (shapes != kAllZero || !SiblingFilters(node, instance, found, filters)) {
        Refused(std::format("no filter to put back: its shapes' read: {}; {}{}", shapes, own,
                            shapes == kAllZero ? "; no other instance of its node read" : ""));
        return -1;
      }
      ++g_filtersFromSiblings;
    }
    if (!Keep(node, instance, filters)) {
      Refused(std::format("{} bodies held at once", props::FilterKeep::kMost));
      return -1;
    }
  }
  if (!ZeroBody(body, found.proxy, instance, filters)) {
    Refused("its zero was not written");
    return -1;
  }
  return 1;
}
} // namespace

bool NodeHold(std::uint64_t node, std::uint32_t instance, bool held) {
  Filters filters;
  bool kept = false;
  if (!held) {
    NoteShapeless(node, instance, false);
    // Let go here, its node streamed in or not: a kept entry left held
    // would never be dropped (FilterKeep), and the others would be.
    kept = KeptFilters(node, instance, false, filters);
  }
  Held found;
  if (!g_on.load(std::memory_order_relaxed))
    return Refused("node props is off");
  if (!Find(node, found))
    return Refused("no node of that name streamed in");
  if (instance >= found.bodies)
    return Refused(std::format("part {} past its {} bodies", instance, found.bodies));
  // Held: zeroed only when the filters to put back are known: the body's
  // own as its shapes have them (BodyFilter), else its node's (OwnFilter:
  // none on a dynamic mesh node or a node that takes its colliders', one
  // per level of a physical destruction node's pieces), else another
  // instance's of an instanced node (SiblingFilters); a zeroed body given
  // back dynamic would fall through everything, for good. False: left as
  // it is, the step that failed in g_holdWhy (NodeHoldWhy).
  auto body = MakeBody(found.proxy, instance);
  if (!body)
    return Refused("no body interface made");
  if (held) {
    const auto zeroed = ZeroHeld(node, instance, found, body);
    NoteShapeless(node, instance, zeroed == 0);
    return zeroed >= 0;
  }
  if (!kept) {
    RED4ext::physics::SimulationFilter mine{};
    if (const auto *own = OwnFilter(found, mine)) {
      // None kept and none of its node's: a body that reads zero on every
      // shape (let go so) gets another instance's back.
      if (BodyFilter(found.proxy, instance, filters) != kAllZero ||
          !SiblingFilters(node, instance, found, filters))
        return Refused(std::format("no filter kept to put back; {}", own));
      ++g_filtersFromSiblings;
    } else {
      filters.one = ToFilter(mine);
      filters.each.clear();
    }
  }
  if (!PutBack(body, found.proxy, instance, filters))
    return Refused("its filters were not put back");
  return true;
}

std::string NodeHoldWhy() { return g_holdWhy; }

int NodeRecheck(std::uint64_t node, std::uint32_t instance) {
  {
    std::lock_guard _(g_shapelessLock);
    const auto now = Clock();
    auto it = std::ranges::find_if(
        g_shapeless, [&](const Shapeless &s) { return s.node == node && s.instance == instance; });
    if (it == g_shapeless.end() || now < it->nextUs)
      return 0;
    it->nextUs = now + kShapelessEveryUs;
  }
  Held found;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, found) || instance >= found.bodies)
    return 0; // (its node streamed out: nothing of it here to touch)
  auto body = MakeBody(found.proxy, instance);
  if (!body) {
    NoteShapeless(node, instance, false);
    Refused("read again while held: no body interface made");
    return -1;
  }
  const auto zeroed = ZeroHeld(node, instance, found, body);
  if (zeroed == 0)
    return 0;
  NoteShapeless(node, instance, false);
  if (zeroed < 0)
    g_holdWhy = "read again while held: " + g_holdWhy;
  return zeroed;
}

bool NodeSleep(std::uint64_t node, std::uint32_t instance) {
  Held found;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, found) || instance >= found.bodies)
    return false;
  auto body = MakeBody(found.proxy, instance);
  bool asleep = true;
  return body && CallNative(body.GetPtr(), "SetIsSleeping", kNoResult, {ArgOf(asleep)});
}

bool NodeShield(std::uint64_t node, std::uint32_t instance, bool held) {
  Held found;
  if (!g_on.load(std::memory_order_relaxed) || !g_hitOriginal || !Find(node, found) ||
      instance >= found.bodies || !Controller(found))
    return false;
  const auto now = Clock();
  const auto until = props::ShieldUntil(held, now);
  std::lock_guard _(g_lock);
  std::erase_if(g_shields, [&](const Shield &s) { return !props::Shielded(s.untilUs, now); });
  auto it = std::find_if(g_shields.begin(), g_shields.end(), [&](const Shield &s) {
    return s.instance == found.instance && s.index == instance;
  });
  bool kept = true;
  if (it != g_shields.end())
    it->untilUs = until;
  else if (g_shields.size() < kMostShields)
    g_shields.push_back({found.instance, instance, until});
  else
    kept = false;
  g_shieldCount.store(g_shields.size(), std::memory_order_relaxed);
  return kept;
}

namespace {
// A destruction component's proxy (0: none, not that class, the feature off).
std::uint32_t DestructionProxy(RED4ext::IScriptable *component) {
  if (!g_on.load(std::memory_order_relaxed) || !component || !g_destructionClass ||
      !component->GetType()->IsA(g_destructionClass))
    return 0;
  return Read<std::uint32_t>(component, kDestructionProxy);
}
} // namespace

std::uint32_t Pieces(RED4ext::IScriptable *component) {
  const auto proxy = DestructionProxy(component);
  return proxy ? NumActors(proxy) : 0;
}

Red::Handle<Red::IScriptable> PieceBody(RED4ext::IScriptable *component, std::uint32_t piece) {
  const auto proxy = DestructionProxy(component);
  if (proxy == 0 || piece >= NumActors(proxy))
    return {};
  return MakeBody(proxy, piece);
}

bool SetBodyVelocity(RED4ext::IScriptable *body, Red::Vector4 velocity) {
  return CallNative(body, "SetLinearVelocity", kNoResult, {ArgOf(velocity)});
}

bool SetBodySleeping(RED4ext::IScriptable *body) {
  bool asleep = true;
  return CallNative(body, "SetIsSleeping", kNoResult, {ArgOf(asleep)});
}

NodeState NodeStateOf(std::uint64_t node, std::uint32_t instance) {
  Held held;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, held) || instance >= held.bodies)
    return NodeState::Absent;
  if (!Controller(held))
    return NodeState::Whole;
  return IsSet(Present(held), instance) ? NodeState::Breakable : NodeState::Broken;
}

bool NodeBreak(std::uint64_t node, std::uint32_t instance, const Red::Vector4 &at) {
  Held held;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, held) || instance >= held.bodies)
    return false;
  const auto *controller = Controller(held);
  if (!controller || !IsSet(Present(held), instance))
    return false;
  const float perImpulse = Read<float>(controller, kImpulseToDamage);
  const float threshold = Read<float>(controller, kDamageThreshold);
  const float scale = Read<float>(controller, kDamageScale);
  const std::uint8_t health = controller[instance];
  if (!(perImpulse > 0.f) || !std::isfinite(threshold) || !(scale > 0.f))
    return false;
  // The listener is this class's: its vtable's slot 2 is the hit measured.
  auto *listener = Listener(held);
  if (!listener)
    return false;
  // An impulse past the threshold and past the instance's health: the break
  // path, which returns before any impulse (and `apply` -1 keeps any off).
  const float damage = std::max(threshold, static_cast<float>(health) / scale) + 1.f;
  const float impulse = 2.f * damage / perImpulse;
  const Hit hit{
      .at = {at.X, at.Y, at.Z}, .impulse = {0.f, 0.f, impulse}, .extra = 0.f, .apply = -1.f};
  g_hitOriginal(listener, &hit, instance, 0);
  const bool broke = !IsSet(Present(held), instance);
  if (broke) {
    ++g_breaks;
    // Ours: no break to tell when the scan reads it.
    if (auto it = g_present.find(node); it != g_present.end())
      it->second = Present(held);
  }
  return broke;
}

bool NodeWake(std::uint64_t node, std::uint32_t instance, bool touch) {
  Held held;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, held) || instance >= held.bodies)
    return false;
  if (Controller(held) && !IsSet(Present(held), instance))
    return false;
  auto *listener = Listener(held);
  if (!listener)
    return false;
  if (IsSet(Woke(held), instance))
    return true;
  // No impulse (no damage: 0 never passes the threshold) and +0x1C -1 (none
  // applied): the hit's wake alone (research §13.213).
  const auto place = PlaceOf(held, instance);
  const Hit hit{.at = {place.X, place.Y, place.Z}, .impulse = {}, .extra = 0.f, .apply = -1.f};
  g_hitOriginal(listener, &hit, instance, 0);
  ++g_wakes;
  // Not a touch: no wake for the scan to find (it was noted woken already).
  if (!touch)
    if (auto it = g_woke.find(node); it != g_woke.end())
      it->second = Woke(held);
  return true;
}

bool NodeNoticeAt(const Red::Vector4 &at) {
  if (!g_on.load(std::memory_order_relaxed))
    return false;
  for (const auto &seen : Snapshot(at, kNodeReach)) {
    Held held;
    if (!Hold(seen.weak, seen.kind, held) || held.kind != Kind::Instanced)
      continue;
    const auto *node = Read<const std::uint8_t *>(held.instance, kNode);
    if (!node)
      continue;
    // The node's own place, else the nearest of its instances'.
    float distance = Distance(Read<RED4ext::Vector4>(held.instance, kPosition), at);
    for (std::uint32_t i = 0; i < held.bodies; ++i)
      distance = std::min(distance, Distance(PlaceOf(held, i), at));
    if (props::NodesNotice(distance, Read<std::uint16_t>(node, kNotifyAsked),
                           Read<std::uint16_t>(held.instance, kNotifyLeft)))
      return true;
  }
  return false;
}

std::vector<NodeBodyRead> NodeTouches(const Red::Vector4 &at, float radius) {
  std::vector<NodeBodyRead> out;
  if (!g_on.load(std::memory_order_relaxed) || !Scratch())
    return out;
  auto &s_list = g_touchList;
  auto &s_next = g_touchNext;
  if (s_next >= s_list.size()) {
    s_list = Snapshot(at, radius + kNodeReach);
    s_next = 0;
  }
  for (std::size_t n = 0; n < kPerCall && s_next < s_list.size(); ++n, ++s_next) {
    const auto &seen = s_list[s_next];
    const auto name = seen.name;
    Held held;
    if (!Hold(seen.weak, seen.kind, held))
      continue;
    const auto where = Read<RED4ext::Vector4>(held.instance, kPosition);
    if (Distance(where, at) > radius + kNodeReach)
      continue;
    // A destructible node: an instance present at our last read and gone
    // now broke here (the first read only notes them).
    if (Controller(held)) {
      const auto present = Present(held);
      const auto [it, first] = g_present.try_emplace(name, present);
      for (std::uint32_t i = 0; !first && i < held.bodies; ++i)
        if (IsSet(it->second, i) && !IsSet(present, i)) {
          ++g_broke;
          out.push_back({.node = name,
                         .instance = static_cast<std::uint8_t>(i),
                         .position = where,
                         .broke = true});
        }
      it->second = present;
    }
    // An instance woken since our last read: touched (the first read only
    // notes them; a node streamed in again keeps its bits).
    const auto woke = Woke(held);
    const auto [was, firstWoke] = g_woke.try_emplace(name, woke);
    const auto before = was->second;
    was->second = woke;
    for (std::uint32_t i = 0; i < held.bodies; ++i) {
      if (Controller(held) && !IsSet(Present(held), i))
        continue;
      const bool woken = !firstWoke && !IsSet(before, i) && IsSet(woke, i);
      NodeBodyRead body{.node = name, .instance = static_cast<std::uint8_t>(i)};
      if (!ReadBody(Scratch().GetPtr(), held.proxy, i, body, woken))
        break;
      if (props::NodeTouched(body.simulated, body.kinematic, body.speed,
                             Distance(body.position, at), woken)) {
        ++g_touches;
        out.push_back(body);
      }
    }
  }
  return out;
}

std::vector<NodeBodyRead> NodeBodiesAround(const Red::Vector4 &at, float radius, std::size_t most) {
  std::vector<NodeBodyRead> out;
  if (!g_on.load(std::memory_order_relaxed) || !Scratch())
    return out;
  for (const auto &seen : Snapshot(at, radius + kNodeReach)) {
    const auto name = seen.name;
    Held held;
    if (!Hold(seen.weak, seen.kind, held) ||
        Distance(Read<RED4ext::Vector4>(held.instance, kPosition), at) > radius + kNodeReach)
      continue;
    for (std::uint32_t i = 0; i < held.bodies; ++i) {
      if (Controller(held) && !IsSet(Present(held), i))
        continue;
      NodeBodyRead body{.node = name, .instance = static_cast<std::uint8_t>(i)};
      if (ReadBody(Scratch().GetPtr(), held.proxy, i, body, true) &&
          Distance(body.position, at) <= radius)
        out.push_back(body);
    }
  }
  std::sort(out.begin(), out.end(), [&](const NodeBodyRead &a, const NodeBodyRead &b) {
    return Distance(a.position, at) < Distance(b.position, at);
  });
  if (out.size() > most)
    out.resize(most);
  return out;
}

std::string NodePropsReport() {
  std::size_t streamed = 0;
  {
    std::lock_guard _(g_lock);
    streamed = g_byName.size();
  }
  if (!g_on.load())
    return std::format("node props: off ({})", g_why.empty() ? "the layout check" : g_why);
  return std::format("node props: on, {} node(s) streamed in ({} noted, {} posed alike), {} "
                     "touch(es) found, {} break(s) seen, {} broken here, {} woken here, {} body "
                     "read(s), {} hit(s) shielded ({} shield(s) now); held bodies' filters {}: {} "
                     "read ({} shape by shape), {} not, {} from another instance of their node",
                     streamed, g_noted.load(), g_twins.load(), g_touches, g_broke, g_breaks,
                     g_wakes, g_read, g_shieldedHits.load(), g_shieldCount.load(),
                     g_filtersOn.load() ? "on" : "off", g_filtersRead, g_filtersPerShape,
                     g_filtersUnread, g_filtersFromSiblings);
}
} // namespace tandem::plugin::engine
