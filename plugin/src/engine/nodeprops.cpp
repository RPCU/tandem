// World node props (nodeprops.hpp; research devices.md §13.212, measured on
// the 2.50 exe with tools/re, read-only; RHT's world inspector, MIT, hooks
// the same two functions by the same hashes).
//
// worldINodeInstance (0x90): its setup's position at +0x30 and orientation
// at +0x40 (copied verbatim by Initialize), its node's handle at +0x60, its
// state byte at +0x8C (attached: 0x20). worldInstancedDestructibleMeshNodeInstance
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
// fracture, its pieces after (research §13.222).

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "nodeprops.hpp"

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
// Nodes read per NodeTouches call: those near V (a few hundred, research
// §13.171) within a few tenths of a second at 60 frames.
constexpr std::size_t kPerCall = 32;
// A node farther than this past the radius holds no body within it.
constexpr float kNodeReach = 10.f;

// Address-library hashes (2.50).
constexpr std::uint32_t kAttachHash = 3515291207;       // WorldNodeInstance_Attach
constexpr std::uint32_t kDetachHash = 3473806907;       // WorldNodeInstance_Detach
constexpr std::uint32_t kOnAttachHash = 3963887076;     // the instanced node's attach (slot 0x168)
constexpr std::uint32_t kInitializeHash = 624308217;    // WorldNodeInstance_Initialize
constexpr std::uint32_t kGetTransformHash = 2774868580; // entPhysicalBodyInterface.GetTransform
constexpr std::uint32_t kHitHash = 1292248277;          // the instanced node's hit listener
constexpr std::uint32_t kNumActorsHash = 1627852665;    // PhysicsProxy_GetNumActors

// The node classes whose bodies are props: their physics proxy, their
// attach (the one that reads it), how their bodies are counted.
enum class Kind : std::uint8_t { Instanced, Dynamic, Pieces };
struct NodeClass {
  const char *name;
  std::uint32_t size;
  std::size_t proxy;
  std::uint32_t attachHash;
  Kind kind;
};
constexpr NodeClass kClasses[] = {
    {"worldInstancedDestructibleMeshNodeInstance", 0x230, 0x160, kOnAttachHash, Kind::Instanced},
    {"worldDynamicMeshNodeInstance", 0x1B0, 0x108, 1233000486, Kind::Dynamic},
    {"worldPhysicalDestructionNodeInstance", 0x240, 0x1E8, 1000610741, Kind::Pieces},
};
constexpr std::size_t kClassCount = std::size(kClasses);

struct Code {
  const char *what;
  std::uint32_t hash;
  std::size_t size;
  std::uint64_t digest;
};
constexpr Code kAttach{"a node's attach", kAttachHash, 0x2F, 0xb5f4bdbf2f78c1ce};
constexpr Code kDetach{"a node's detach", kDetachHash, 0x38, 0xedca4050f598a26c};
constexpr Code kGetTransform{"a body's GetTransform", kGetTransformHash, 0x73, 0x99c8d0cfb6baf19a};
constexpr Code kHit{"the instanced node's hit", kHitHash, 0x402, 0xc6e52053f4144e83};
constexpr Code kNumActors{"a proxy's actor count", kNumActorsHash, 0x40, 0x9b4e68278310c8a0};

// Stretches of code (no relative operands) as measured.
struct Bytes {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  const char *hex;
};
constexpr Bytes kBytes[] = {
    // mov ecx,[rdi+0x160]: the instanced node's proxy.
    {"the instanced node's attach (its proxy)", kOnAttachHash, 0xB9, "8b8f60010000"},
    // mov esi,[rax+0xC4]: its node's instance count.
    {"the instanced node's attach (its instances)", kOnAttachHash, 0xD1, "8bb0c4000000"},
    // movzx r8d,word [rdi+0x222]: the notices it still sends, passed to the
    // destructible spots system.
    {"the instanced node's attach (its notices)", kOnAttachHash, 0x158, "440fb78722020000"},
    // movups xmm0,[rdx]; mov rsi,rcx; movups [rcx+30],xmm0; mov rdi,r8;
    // movups xmm1,[rdx+10]; movups [rcx+40],xmm1: the setup's pose, verbatim.
    {"a node's initialize (its pose)", kInitializeHash, 0x1E,
     "0f1002488bf10f114130498bf80f104a100f114940"},
    // lea rcx,[rsi+0x60]: its node's handle.
    {"a node's initialize (its node)", kInitializeHash, 0x5D, "488d4e60"},
    // mov ecx,[rbx+0x108]: a dynamic mesh node's proxy.
    {"a dynamic mesh node's attach (its proxy)", 1233000486, 0x64, "8b8b08010000"},
    // mov edx,[rsi+0x1e8]: a physical destruction node's proxy.
    {"a physical destruction node's attach (its proxy)", 1000610741, 0x157, "8b96e8010000"},
    // lea rdx,[rdi+0x310]: a destruction component's proxy, as its own
    // CreatePhysicalBodyInterface reads it.
    {"a destruction component's body (its proxy)", 1392061280, 0x54, "488d9710030000"},
};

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
using NumActorsFn = std::uint32_t (*)(std::uint32_t);

// Set at load (the hooks), then at the first frame (the rest).
void *g_attachTarget = nullptr, *g_detachTarget = nullptr, *g_hitTarget = nullptr;
HookFn g_attachOriginal = nullptr, g_detachOriginal = nullptr;
// The hit listener as the engine had it (our own wakes and breaks call it,
// past the shield); g_hit is its address, which a listener's vtable names.
HitFn g_hitOriginal = nullptr;
std::string g_why = "not installed";
std::array<std::uintptr_t, kClassCount> g_onAttach{};
HitFn g_hit = nullptr;
NumActorsFn g_numActors = nullptr;
// The hooks note instances once the first frame's check passed.
std::atomic_bool g_on{false};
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

std::uintptr_t Follow(std::uintptr_t entry) {
  // A library address may be a jump to the function (`jmp rel32`).
  if (entry && *reinterpret_cast<const std::uint8_t *>(entry) == 0xE9) {
    std::int32_t rel = 0;
    std::memcpy(&rel, reinterpret_cast<const void *>(entry + 1), sizeof rel);
    return entry + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
  }
  return entry;
}

std::uint64_t Digest(std::uintptr_t at, std::size_t size) {
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(at)[i]) * 0x100000001B3ull;
  return h;
}

// The function of `code` in this game, 0 if it is not 2.50's (said once).
std::uintptr_t Measured(const Code &code) {
  const auto at = Follow(FindAddress(kFeature, code.what, code.hash));
  if (!at)
    return 0;
  if (!InGameImage(at) || !InGameImage(at + code.size - 1)) {
    log::Error("node props: {} is outside the game's image (0x{:X})", code.what, at);
    return 0;
  }
  if (const auto seen = Digest(at, code.size); seen != code.digest) {
    log::Error("node props: {} differs from 2.50 (exe+0x{:X}, digest {:016x})", code.what,
               at - Base(), seen);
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

bool Same(const Bytes &bytes) {
  const auto base = Follow(FindAddress(kFeature, bytes.what, bytes.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + bytes.offset);
  const std::size_t n = std::strlen(bytes.hex) / 2;
  if (!InGameImage(base + bytes.offset + n - 1))
    return false;
  for (std::size_t i = 0; i < n; ++i) {
    const int high = Nibble(bytes.hex[2 * i]), low = Nibble(bytes.hex[2 * i + 1]);
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      log::Error("node props: {} differs from 2.50 at +0x{:X}", bytes.what, bytes.offset + i);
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

// On whatever thread streams the world: the engine's attach, then the
// instance noted. No engine call under our lock; no log.
std::uintptr_t AttachDetour(void *instance, void *context) {
  const auto result = g_attachOriginal(instance, context);
  const int kind = g_on.load(std::memory_order_relaxed) ? KindOf(instance) : -1;
  if (kind >= 0 && (Read<std::uint8_t>(instance, kState) & kAttached)) {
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

std::uintptr_t DetachDetour(void *instance, void *context) {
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
  return g_detachOriginal(instance, context);
}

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
  if (!InGameImage(vtable) ||
      Follow(reinterpret_cast<const std::uintptr_t *>(vtable)[kAttachSlot]) != g_onAttach[kind])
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
    bodies = g_numActors(out.proxy);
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

// One reused interface for the scans (the game thread only).
RED4ext::Handle<RED4ext::IScriptable> &Scratch() {
  static RED4ext::Handle<RED4ext::IScriptable> s_body = MakeBody(0, 0);
  return s_body;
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

std::string InstallNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto attach = Measured(kAttach), detach = Measured(kDetach);
  if (!attach || !detach) {
    g_why = "a node's attach or detach differs from 2.50";
    return "off (code differs from 2.50)";
  }
  g_attachTarget = reinterpret_cast<void *>(attach);
  g_detachTarget = reinterpret_cast<void *>(detach);
  if (!sdk->hooking->Attach(handle, g_attachTarget, reinterpret_cast<void *>(&AttachDetour),
                            reinterpret_cast<void **>(&g_attachOriginal))) {
    g_attachTarget = g_detachTarget = nullptr;
    g_why = "could not hook a node's attach";
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_detachTarget, reinterpret_cast<void *>(&DetachDetour),
                            reinterpret_cast<void **>(&g_detachOriginal))) {
    sdk->hooking->Detach(handle, g_attachTarget);
    g_attachTarget = g_detachTarget = nullptr;
    g_why = "could not hook a node's detach";
    return "off (hook refused)";
  }
  // The hit listener: a shielded instance takes no damage (NodeShield).
  const auto hit = Measured(kHit);
  if (!hit || !sdk->hooking->Attach(handle, reinterpret_cast<void *>(hit),
                                    reinterpret_cast<void *>(&HitDetour),
                                    reinterpret_cast<void **>(&g_hitOriginal))) {
    sdk->hooking->Detach(handle, g_attachTarget);
    sdk->hooking->Detach(handle, g_detachTarget);
    g_attachTarget = g_detachTarget = nullptr;
    g_hitOriginal = nullptr;
    g_why = hit ? "could not hook the instanced node's hit"
                : "the instanced node's hit differs from 2.50";
    return hit ? "off (hook refused)" : "off (code differs from 2.50)";
  }
  g_hitTarget = reinterpret_cast<void *>(hit);
  g_why.clear();
  return "hooked (world node props noted as they stream; their hits shielded while placed)";
}

void RemoveNodePropHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_on = false;
  if (g_attachTarget)
    sdk->hooking->Detach(handle, g_attachTarget);
  if (g_detachTarget)
    sdk->hooking->Detach(handle, g_detachTarget);
  if (g_hitTarget)
    sdk->hooking->Detach(handle, g_hitTarget);
  g_attachTarget = g_detachTarget = g_hitTarget = nullptr;
  g_shieldCount = 0;
  std::unordered_map<std::uint64_t, Noted> dropped;
  std::lock_guard _(g_lock);
  dropped.swap(g_byName);
  g_byInstance.clear();
  g_shields.clear();
}

void CheckNodeProps() {
  const auto f = kFeature;
  if (!g_attachTarget || !g_detachTarget) {
    FeatureOff(f, g_why);
    return;
  }
  bool ok = ClassSizeIs(f, "worldINodeInstance", 0x90);
  for (const auto &cls : kClasses)
    ok = ClassSizeIs(f, cls.name, cls.size) && ok;
  ok = ClassSizeIs(f, kBodyClass, 0x48) && ok;
  ok = ClassSizeIs(f, kDestructionClass, 0x340) && ok;
  ok = PropertyAt(f, kNodeClass, "instanceTransforms", 0xB8) && ok;
  ok = PropertyAt(f, kNodeClass, "systemsToNotifyFlags", kNotifyAsked) && ok;
  for (const auto &bytes : kBytes)
    ok = Same(bytes) && ok; // every mismatch named at once
  ok = Measured(kGetTransform) != 0 && ok;
  // Measured at load, before its hook (its first bytes are the hook's now).
  g_hit = reinterpret_cast<HitFn>(g_hitTarget);
  g_numActors = reinterpret_cast<NumActorsFn>(Measured(kNumActors));
  ok = g_hit && g_hitOriginal && g_numActors && ok;
  auto *rtti = RED4ext::CRTTISystem::Get();
  std::array<RED4ext::CClass *, kClassCount> classes{};
  for (std::size_t k = 0; k < kClassCount; ++k) {
    g_onAttach[k] = Follow(FindAddress(f, kClasses[k].name, kClasses[k].attachHash));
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
    FeatureOff(f, "the world nodes' layout or code differs from 2.50");
    return;
  }
  for (std::size_t k = 0; k < kClassCount; ++k)
    g_classes[k] = classes[k];
  g_on = true;
  FeatureOn(f);
  log::Info("node props: on (2.50 layout: instanced destructible, dynamic mesh and physical "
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

// The simulation filter its node gives its bodies (its `filterData`, RTTI:
// the node's own, as the sector has it). False: none to read.
bool OwnFilter(const Held &held, RED4ext::physics::SimulationFilter &out) {
  auto *node = Read<RED4ext::ISerializable *>(held.instance, kNode);
  auto *type = node ? node->GetType() : nullptr;
  auto *property = type ? type->GetProperty("filterData") : nullptr;
  if (!property)
    return false;
  const auto *data = property->GetValuePtr<RED4ext::Handle<RED4ext::ISerializable>>(node);
  if (!data || !*data)
    return false;
  auto *dataType = data->GetPtr()->GetType();
  auto *filter = dataType ? dataType->GetProperty("simulationFilter") : nullptr;
  if (!filter)
    return false;
  out = *filter->GetValuePtr<RED4ext::physics::SimulationFilter>(data->GetPtr());
  return true;
}

bool NodeHold(std::uint64_t node, std::uint32_t instance, bool held) {
  Held found;
  if (!g_on.load(std::memory_order_relaxed) || !Find(node, found) || instance >= found.bodies)
    return false;
  RED4ext::physics::SimulationFilter filter{}; // ZERO: it touches nothing
  if (!held && !OwnFilter(found, filter))
    return false;
  auto body = MakeBody(found.proxy, instance);
  return body && CallNative(body.GetPtr(), "SetSimulationFilter", kNoResult, {ArgOf(filter)});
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
  return proxy ? g_numActors(proxy) : 0;
}

Red::Handle<Red::IScriptable> PieceBody(RED4ext::IScriptable *component, std::uint32_t piece) {
  const auto proxy = DestructionProxy(component);
  if (proxy == 0 || piece >= g_numActors(proxy))
    return {};
  return MakeBody(proxy, piece);
}

bool SetBodyVelocity(RED4ext::IScriptable *body, Red::Vector4 velocity) {
  return CallNative(body, "SetLinearVelocity", kNoResult, {ArgOf(velocity)});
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
  static std::vector<Seen> s_list;
  static std::size_t s_next = 0;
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
                     "read(s), {} hit(s) shielded ({} shield(s) now)",
                     streamed, g_noted.load(), g_twins.load(), g_touches, g_broke, g_breaks,
                     g_wakes, g_read, g_shieldedHits.load(), g_shieldCount.load());
}
} // namespace tandem::plugin::engine
