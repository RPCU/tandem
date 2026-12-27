// A ragdoll's bodies, the cut multiplayer's way (docs/research/engine/
// presence.md §13.162, measured on 2.51 offline with tools/re, read-only).
//
// entRagdollComponent (0x220) keeps its physics ragdoll's id at +0x1F4.
// Its vtable slot 52 fills an entRagdollComponentReplicatedState: the
// bodies' transforms (physics, hash 1828463752) and whether it sleeps; slot
// 53 (hash 352523151) applies the one its +0x58 points at (transforms, a
// DynArray at +0x20, its size +0x2C; isSleeping +0x30) to the ragdoll
// +0x1F4 names: every body set when the count matches the ragdoll's, its
// velocities cleared when at rest. On 2.50 the setting was a function of
// its own (hash 646325763: id, {first, end}, at rest); 2.51 inlined it into
// slot 53 and dropped the hash, so slot 53 is called here on a stand-in of
// the component holding only those two fields (it reads nothing else of
// it). The read dereferences the physics object it looks up without a
// check when it is no ragdoll (type byte +0x34 is not 0x0C): that check is
// made here first, with the same lookup.
//
// Slot 53's writes wake every body (their autowake), and no event puts a
// ragdoll to sleep: `RagdollPutToSleepEvent` has no handler in the exe. So the
// bodies laid are put to sleep as the engine does it itself for a far ragdoll
// (hash 1160449814, 0x1417A39B0): a write batch on the ragdoll's proxy, code
// 0x0D (asleep, one byte) for each actor, committed (research presence.md
// §13.564). PhysX wakes them as any sleeping body: a push, an impulse, a pose.
//
// The code of each function is compared with what was measured, and each
// component's slot 53 with the measured function before its +0x1F4 is read:
// any difference turns the feature off.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "ragdoll.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/Generated/Transform.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>
#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <windows.h>

#include <format>

namespace tandem::plugin::engine {
namespace {
constexpr auto kFeature = feature::kRagdoll;

// Address-library hashes (2.51).
constexpr std::uint32_t kApplyState = 352523151;   // entRagdollComponent slot 53
constexpr std::uint32_t kReadBodies = 1828463752;  // physics: out array, id
constexpr std::uint32_t kLookup = 1570510966;      // physics: the object of an id
constexpr std::uint32_t kEngineSleep = 1160449814; // the component's own sleep
constexpr std::uint32_t kWriteBegin = 1210388152;  // physics: a proxy's write batch
constexpr std::uint32_t kPropertyWrite = 1403400784;
constexpr std::uint32_t kWriteCommit = 1157372833;
constexpr std::uint32_t kSleepCode = 0x0D;

constexpr std::uint32_t kRagdollId = 0x1F4;  // entRagdollComponent
constexpr std::uint32_t kState = 0x58;       // its replicated state, as slot 53 reads it
constexpr std::uint32_t kApplySlot = 53 * 8; // its vtable
constexpr std::uint32_t kObjectType = 0x34;  // physics object
// entRagdollComponentReplicatedState (0x38): transforms +0x20, isSleeping +0x30.
constexpr std::uint32_t kStateTransforms = 0x20;
constexpr std::uint32_t kStateSleeping = 0x30;
constexpr std::uint8_t kRagdollType = 0x0C;
constexpr std::uint32_t kMaxBodies = 64;
static_assert(sizeof(RED4ext::Transform) == 0x20); // slot 53's stride (shl rdi,5)

struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};

// Measured on 2.51 (2.50: slot 53 a wrapper "4883ec384c8b41588b89f4010000"
// calling hash 646325763; the read's check at +0x1E).
constexpr Code kCode[] = {
    // mov rax,[rcx+58h]; lea rdx,[rsp+60h]; mov ebx,[rcx+1F4h]; mov r8d,ebx;
    // mov rcx,[rip+…]: the state at +0x58, the ragdoll's id at +0x1F4, and
    // nothing else of the component (rcx replaced right after).
    {kApplyState, 0x19, "488b4158488d5424608b99f4010000448bc3488b0d", "apply state"},
    // mov edi,[rax+2Ch]; mov rsi,[rax+20h]; movzx r12d,byte [rax+30h]; shl
    // rdi,5: the transforms' size and first (32 bytes each), at rest.
    {kApplyState, 0x32, "8b782c488b7020440fb6603048c1e705", "apply state"},
    // xor ebx,ebx; test rax,rax; je; cmp byte [rax+34h],0Ch; cmove rbx,rax:
    // a ragdoll is type 0x0C (and is dereferenced unchecked after).
    {kReadBodies, 0x1C, "33db4885c074088078340c480f44d8", "read bodies"},
};

// The whole of slot 53, to its return (0x1F2 bytes), by FNV-1a 64: it is
// called on a stand-in holding the two fields it reads of its component
// (research re.md §13.344: the function decompiled whole), so any other
// read a patch adds anywhere in it, past the bytes above, must turn the
// feature off rather than read the stand-in's zeroes.
struct Whole {
  const char *what;
  std::uint32_t hash;
  std::size_t size;
  std::uint64_t digest;
};
constexpr Whole kWhole[] = {
    {"apply state, whole", kApplyState, 0x1F2, 0x4760ce4295543c75},
    // The engine's own sleep of a ragdoll, whose write is made here, and the
    // three functions it calls for it (nodeprops.cpp's, as measured there).
    {"a ragdoll's sleep", kEngineSleep, 0x266, 0x43040b54aa3d0fa6},
    {"a proxy's write batch", kWriteBegin, 0x157, 0x62ebbe44963cbad8},
    {"a body property's write", kPropertyWrite, 0xED, 0x2deb7cc01181e6f2},
    {"a proxy's write batch's commit", kWriteCommit, 0x77, 0x33b332ea2e5a7a3b},
};

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// The function behind a jump stub (a lone jmp rel32: 2.51 puts some
// address-library entries on one).
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry); }

bool CodeMatches(const Code &code) {
  const auto base = Follow(FindAddress(kFeature, code.what, code.hash));
  if (!base)
    return false;
  const auto *at = reinterpret_cast<const std::uint8_t *>(base + code.offset);
  std::size_t i = 0;
  for (const char *p = code.bytes; *p; p += 2, ++i) {
    const int high = Nibble(p[0]), low = p[1] ? Nibble(p[1]) : -1;
    if (high < 0 || low < 0 || at[i] != static_cast<std::uint8_t>(high << 4 | low)) {
      FeatureOff(kFeature,
                 std::format("{} differs from 2.51 at +0x{:X}", code.what, code.offset + i));
      return false;
    }
  }
  return true;
}

bool WholeMatches(const Whole &code) {
  const auto base = Follow(FindAddress(kFeature, code.what, code.hash));
  if (!base || !InGameImage(base) || !InGameImage(base + code.size - 1))
    return false;
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < code.size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(base)[i]) * 0x100000001B3ull;
  if (h != code.digest) {
    FeatureOff(kFeature, std::format("{} differs from 2.51 (digest {:016x})", code.what, h));
    return false;
  }
  return true;
}

using ApplyStateFn = void (*)(void *component);
using ReadBodiesFn = void (*)(RED4ext::DynArray<RED4ext::Transform> *, std::uint32_t);
using LookupFn = std::uintptr_t (*)(std::uint32_t);
// A proxy's write batch (0x18 bytes on its caller's stack): the proxy's queued
// writes, the record begun (null: written at once), the proxy.
struct WriteBatch {
  void *queued{};
  std::uint32_t *record{};
  std::uint32_t proxy{};
  std::uint32_t pad{};
};
static_assert(sizeof(WriteBatch) == 0x18);
using WriteBeginFn = WriteBatch *(*)(WriteBatch *, std::uint32_t proxy);
using PropertyWriteFn = void (*)(std::uint32_t proxy, void *queued, void *record,
                                 std::uint32_t actor, std::uint32_t shape, std::uint32_t code,
                                 const void *data, std::uint32_t size, bool flag);
using WriteCommitFn = void (*)(std::uint32_t proxy, void *record);

struct Functions {
  std::uintptr_t applyState = 0;
  ApplyStateFn apply = nullptr;
  ReadBodiesFn read = nullptr;
  LookupFn lookup = nullptr;
  WriteBeginFn writeBegin = nullptr;
  PropertyWriteFn write = nullptr;
  WriteCommitFn commit = nullptr;
};

const Functions *Get() {
  static const Functions s_functions = [] {
    Functions f;
    bool ok = true;
    for (const auto &code : kCode)
      ok = CodeMatches(code) && ok; // every mismatch named
    for (const auto &code : kWhole)
      ok = WholeMatches(code) && ok;
    const auto lookup = Follow(FindAddress(kFeature, "physics object", kLookup));
    // The read's own lookup (a call at +0x17 on 2.51, +0x19 on 2.50) is the
    // one called here.
    const auto read = Follow(Resolve(kReadBodies));
    if (ok && lookup && read) {
      const auto rel = *reinterpret_cast<const std::int32_t *>(read + 0x18);
      if (*reinterpret_cast<const std::uint8_t *>(read + 0x17) != 0xE8 ||
          Follow(read + 0x1C + rel) != lookup) {
        FeatureOff(kFeature, "the bodies' read looks its object up elsewhere than in 2.51");
        ok = false;
      }
    }
    if (!ok || !lookup)
      return f;
    // The vtable's slot 53 is compared with the address itself: 2.51's is
    // the body (no stub), as the hash's.
    f.applyState = Resolve(kApplyState);
    f.apply = reinterpret_cast<ApplyStateFn>(Follow(f.applyState));
    f.read = reinterpret_cast<ReadBodiesFn>(read);
    f.lookup = reinterpret_cast<LookupFn>(lookup);
    f.writeBegin = reinterpret_cast<WriteBeginFn>(Follow(Resolve(kWriteBegin)));
    f.write = reinterpret_cast<PropertyWriteFn>(Follow(Resolve(kPropertyWrite)));
    f.commit = reinterpret_cast<WriteCommitFn>(Follow(Resolve(kWriteCommit)));
    FeatureOn(kFeature);
    log::Info("ragdoll state: on (2.51: the ragdoll's id at entRagdollComponent +0x{:X})",
              kRagdollId);
    return f;
  }();
  return s_functions.apply ? &s_functions : nullptr;
}

// The entity's ragdoll's physics id: 0 when it has no entRagdollComponent
// laid out as measured (its slot 53 the measured function).
std::uint32_t RagdollOf(RED4ext::ent::Entity *entity, const Functions &f, std::string &why) {
  static auto *ragdollClass = RED4ext::CRTTISystem::Get()->GetClass("entRagdollComponent");
  if (!entity || !ragdollClass) {
    why = "no entity";
    return 0;
  }
  // The first ragdoll component with a physics body (an entity may carry
  // more than one).
  std::uint32_t components = 0;
  for (const auto &component : entity->components) {
    if (!component || !component->GetType()->IsA(ragdollClass))
      continue;
    ++components;
    const auto base = reinterpret_cast<std::uintptr_t>(component.GetPtr());
    const auto vtable = *reinterpret_cast<const std::uintptr_t *>(base);
    if (!InGameImage(vtable) ||
        *reinterpret_cast<const std::uintptr_t *>(vtable + kApplySlot) != f.applyState) {
      why = "its ragdoll component is not laid out as on 2.51";
      return 0;
    }
    const auto id = *reinterpret_cast<const std::uint32_t *>(base + kRagdollId);
    if (id != 0 && id != 0xFFFFFFFF)
      return id;
  }
  why = components
            ? std::format("none of its {} ragdoll component(s) has a physics body", components)
            : "it has no ragdoll component";
  return 0;
}

bool IsRagdoll(const Functions &f, std::uint32_t id) {
  return Guarded<bool>(false, [&] {
    const auto object = f.lookup(id);
    return object && *reinterpret_cast<const std::uint8_t *>(object + kObjectType) == kRagdollType;
  });
}

bool ReadInto(const Functions &f, std::uint32_t id, RED4ext::DynArray<RED4ext::Transform> *out) {
  return Guarded<bool>(false, [&] {
    f.read(out, id);
    return true;
  });
}

// Slot 53 on a stand-in of the component: its state at +0x58, the
// ragdoll's id at +0x1F4 (all slot 53 reads of it, checked at startup).
struct alignas(16) StandIn {
  std::uint8_t component[0x220];
  std::uint8_t state[0x38];
};

bool SetFrom(const Functions &f, StandIn *standIn) {
  return Guarded<bool>(false, [&] {
    f.apply(standIn->component);
    return true;
  });
}

// Every actor of the ragdoll asleep, as the engine's own sleep writes it.
bool PutToSleep(const Functions &f, std::uint32_t id, std::uint32_t actors) {
  return Guarded<bool>(false, [&] {
    WriteBatch batch;
    f.writeBegin(&batch, id);
    const std::uint8_t asleep = 1;
    for (std::uint32_t actor = 0; actor < actors; ++actor)
      f.write(batch.proxy, batch.queued, batch.record, actor, 0, kSleepCode, &asleep, sizeof asleep,
              false);
    if (batch.record)
      f.commit(*batch.record, batch.record);
    return true;
  });
}

// The number of bodies the ragdoll has now (0 when it cannot be read).
std::uint32_t CountOf(const Functions &f, std::uint32_t id) {
  RED4ext::DynArray<RED4ext::Transform> transforms;
  transforms.Reserve(kMaxBodies);
  return ReadInto(f, id, &transforms) ? transforms.Size() : 0;
}
} // namespace

bool CheckRagdoll() { return Get() != nullptr; }

std::vector<RagdollBody> ReadRagdoll(RED4ext::ent::Entity *entity, std::string &why) {
  const auto *f = Get();
  if (!f) {
    why = "the ragdoll's code differs from 2.51";
    return {};
  }
  const auto id = RagdollOf(entity, *f, why);
  if (!id)
    return {};
  if (!IsRagdoll(*f, id)) {
    why = "its physics body is no ragdoll";
    return {};
  }
  RED4ext::DynArray<RED4ext::Transform> transforms;
  transforms.Reserve(kMaxBodies); // the read then fills it without growing it
  if (!ReadInto(*f, id, &transforms)) {
    why = "its bodies could not be read";
    return {};
  }
  if (transforms.Size() == 0 || transforms.Size() > kMaxBodies) {
    why = std::format("its ragdoll has {} bodies", transforms.Size());
    return {};
  }
  std::vector<RagdollBody> out;
  out.reserve(transforms.Size());
  for (const auto &t : transforms)
    out.push_back({t.position.X, t.position.Y, t.position.Z, t.orientation.i, t.orientation.j,
                   t.orientation.k, t.orientation.r});
  return out;
}

std::string WriteRagdoll(RED4ext::ent::Entity *entity, const std::vector<RagdollBody> &bodies) {
  const auto *f = Get();
  if (!f)
    return "the ragdoll's code differs from 2.51";
  std::string why;
  const auto id = RagdollOf(entity, *f, why);
  if (!id)
    return why;
  if (!IsRagdoll(*f, id))
    return "its physics body is no ragdoll";
  if (bodies.empty() || bodies.size() > kMaxBodies)
    return std::format("{} bodies told", bodies.size());
  std::vector<RED4ext::Transform> transforms(bodies.size());
  for (std::size_t i = 0; i < bodies.size(); ++i) {
    const auto &b = bodies[i];
    transforms[i].position = {b.x, b.y, b.z, 1.f};
    transforms[i].orientation = {b.i, b.j, b.k, b.r};
  }
  // Slot 53 sets nothing, silently, when the ragdoll has another number of
  // bodies (another rig): asked first.
  const auto count = CountOf(*f, id);
  if (count != bodies.size())
    return std::format("{} bodies told, the copy's ragdoll has {}", bodies.size(), count);
  StandIn standIn{};
  const auto component = reinterpret_cast<std::uintptr_t>(standIn.component);
  const auto state = reinterpret_cast<std::uintptr_t>(standIn.state);
  *reinterpret_cast<std::uintptr_t *>(component + kState) = state;
  *reinterpret_cast<std::uint32_t *>(component + kRagdollId) = id;
  // A DynArray's entries, capacity and size, read only.
  *reinterpret_cast<RED4ext::Transform **>(state + kStateTransforms) = transforms.data();
  *reinterpret_cast<std::uint32_t *>(state + kStateTransforms + 8) =
      static_cast<std::uint32_t>(transforms.size());
  *reinterpret_cast<std::uint32_t *>(state + kStateTransforms + 0xC) =
      static_cast<std::uint32_t>(transforms.size());
  *reinterpret_cast<std::uint8_t *>(state + kStateSleeping) = 1; // at rest
  if (!SetFrom(*f, &standIn))
    return "the engine's apply failed";
  if (!PutToSleep(*f, id, count))
    return "its bodies could not be put to sleep";
  return "";
}
} // namespace tandem::plugin::engine
