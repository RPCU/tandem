// See ownlook.hpp. Measured on 2.51 (offline), hashes from the address
// library; the same code on 2.50.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "../runtime.hpp"
#include "access.hpp"
#include "guarded.hpp"
#include "ownlook.hpp"

#include <RED4ext/Handle.hpp>
#include <RED4ext/Scripting/Natives/entEntity.hpp>
#include <RED4ext/Scripting/Natives/entIComponent.hpp>

#include <array>
#include <cstring>
#include <format>
#include <mutex>
#include <set>

namespace tandem::plugin::engine {
namespace {
constexpr std::string_view kFeature = feature::kOwnLook;

// gameuiCharacterCustomizationBodyController's start (0x1431F9010): asks for
// our V's customization of the body's sex and, given one, puts it on.
constexpr std::uint32_t kBodyStart = 1582048687;
// What each of the other controllers starts its parts by (0x1431FB4F0; its
// callers are those starts alone): (controller, part). The part is given the
// appearance changer (+0x28), our V's customization of the body's sex (+0x30,
// a weak handle; empty on the other sex) and the body (+0x40).
constexpr std::uint32_t kPartStart = 4190576795;
constexpr std::size_t kPartState = 0x30;
// What puts a thing's look on the body whose slot it is in, and takes it off
// again (0x142565630): (job, off). The job has the groups its thing's
// customizable parts are of (an arm cyberware's are its hands and what
// strikes, "unholstered_mantis", "elemental_mantis_base": names, their count
// at +0xC4), and asks our V's customization of the body's sex for each one's
// keys; the other sex's it has none of: the game's default arms, pale. With no
// group it does neither.
constexpr std::uint32_t kThingLook = 3484229115;
constexpr std::size_t kThingGroups = 0xC4;
constexpr std::size_t kHolderSlot = 0x58; // of the job's vtable: the body

// The code as measured on 2.51: each function's first bytes, and what is read
// of it.
struct Code {
  std::uint32_t hash;
  std::uint32_t offset;
  const char *bytes; // hex, no relative operands
  const char *what;
};
constexpr Code kCode[] = {
    // mov [rsp+20h],rsi; push rbp,rdi,r14; lea rbp,[rsp-60h]; sub rsp,160h
    {kBodyStart, 0x00, "488974242055574156488d6c24a04881ec60010000", "the body controller's start"},
    // call [r9+1F0h]; mov rdx,[rsp+78h]; test rdx,rdx; je: no customization,
    // nothing put on.
    {kBodyStart, 0xA6, "41ff91f0010000488b5424784885d20f84",
     "the body controller without a customization"},
    // push rdi,r14; sub rsp,68h; mov r14,rcx; mov rdi,rdx
    {kPartStart, 0x00, "405741564883ec684c8bf1488bfa", "a part's start"},
    // mov rcx,[rdi+38h]; mov [rdi+38h],rdx; mov [rdi+30h],r8
    {kPartStart, 0x1EC, "488b4f38488957384c894730", "where a part keeps the customization"},
    // mov [rsp+10h],dl; push rbp,rbx,r13,r14,r15; lea rbp,[rsp-290h]
    {kThingLook, 0x00, "885424105553415541564157488dac2470fdffff", "a thing's look"},
    // cmp [r15+0C4h],ebx (0): no group, nothing asked
    {kThingLook, 0x562, "41399fc4000000", "a thing's look without a group"},
    // mov rax,[r15]; lea rdx,[rbp+1B8h]; mov rcx,r15; call [rax+58h]: the body,
    // a handle of its own, let go below
    {kThingLook, 0x530, "498b07488d95b8010000498bcfff5058", "the body a thing is on"},
    // mov eax,[r15+0C4h]: its groups, each asked of our V's customization
    {kThingLook, 0x5E8, "418b87c4000000", "the groups of a thing's look"},
};

using BodyStart = std::uintptr_t (*)(void *);
using ThingLook = std::uintptr_t (*)(std::uint8_t *, bool);
using Holder = RED4ext::Handle<RED4ext::ent::Entity>;
using HolderOf = Holder *(*)(void *, Holder *);
using PartStart = void (*)(void *, std::uint8_t *);
BodyStart g_bodyStart = nullptr;
PartStart g_partStart = nullptr;
ThingLook g_thingLook = nullptr;
void *g_bodyTarget = nullptr;
void *g_partTarget = nullptr;
void *g_thingTarget = nullptr;

// The bodies started without a customization (their entity ids). Taken for a
// moment on a job thread, never across an engine call.
std::mutex g_lock;
std::set<std::uint64_t> g_own;

// The puppet of another player this body, or a component's, is, 0 for any other
// entity
// (an NPC's proxy too). Any thread: the entity may still be under
// construction, its id alone is read.
std::uint64_t PuppetOf(const RED4ext::ent::Entity *body) {
  if (!body)
    return 0;
  const auto id = body->entityID.hash;
  const auto player = Runtime::Get().PuppetPlayer(id);
  return player != 0 && player < kNpcPuppetBase ? id : 0;
}
std::uint64_t PuppetWith(const void *component) {
  return PuppetOf(static_cast<const RED4ext::ent::IComponent *>(component)->owner);
}

// alone: nothing: only a partner's puppet is asked for, and there is none.
std::uintptr_t DetourBodyStart(void *controller) {
  const auto puppet = PuppetWith(controller);
  if (!puppet)
    return g_bodyStart(controller);
  {
    std::lock_guard _(g_lock);
    g_own.insert(puppet);
  }
  log::Info("own look: entity {:x} starts with nothing of our V's look", puppet);
  return 1; // what it answers without a customization
}

// alone: nothing: only a partner's puppet is asked for, and there is none.
void DetourPartStart(void *controller, std::uint8_t *part) {
  g_partStart(controller, part);
  if (!PuppetWith(controller))
    return;
  using State = RED4ext::WeakHandle<RED4ext::ISerializable>;
  static_assert(sizeof(State) == 0x10);
  State ours;
  reinterpret_cast<State *>(part + kPartState)->Swap(ours);
}

// An arm cyberware in a puppet's hand puts on nothing of our V's: its player's
// arms are ours to put on (ScheduleParts), and these came over them, in our
// skin. As it comes and as it goes: the same nothing. Asked only for a thing
// that has a group (arm cyberware, holstered arms, V's own head).
// alone: nothing: only a partner's puppet is asked for, and there is none.
std::uintptr_t DetourThingLook(std::uint8_t *job, bool off) {
  auto &groups = *reinterpret_cast<std::uint32_t *>(job + kThingGroups);
  if (groups != 0) {
    Holder body;
    const auto *vtable = *reinterpret_cast<void *const *const *>(job);
    reinterpret_cast<HolderOf>(vtable[kHolderSlot / sizeof(void *)])(job, &body);
    if (const auto puppet = PuppetOf(body.GetPtr())) {
      log::Debug("own look: entity {:x}: {} group(s) of a thing's look not taken from our V's ({})",
                 puppet, groups, off ? "off" : "on");
      groups = 0;
    }
  }
  return g_thingLook(job, off);
}

int Nibble(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

// Whether the code there is the one measured (said when not).
bool CodeMatches(const Code &code) {
  const auto base = FindAddress(kFeature, code.what, code.hash);
  if (!base)
    return false;
  std::array<std::uint8_t, 32> bytes{};
  const auto size = std::strlen(code.bytes) / 2;
  const auto at = base + code.offset;
  bool same = size <= bytes.size() && InGameImage(at) && InGameImage(at + size - 1) &&
              CopyOut(reinterpret_cast<const void *>(at), bytes.data(), size);
  for (std::size_t i = 0; same && i < size; ++i)
    same = bytes[i] == (Nibble(code.bytes[2 * i]) << 4 | Nibble(code.bytes[2 * i + 1]));
  if (!same)
    FeatureOff(kFeature, std::format("{} differs from 2.51 at +0x{:X} (or another mod's hook)",
                                     code.what, code.offset));
  return same;
}

bool Measured() {
  bool ok = true;
  for (const auto &code : kCode)
    ok = CodeMatches(code) && ok; // every mismatch named
  return ok;
}
} // namespace

std::string InstallOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (!Measured())
    return "off (code differs from 2.51)";
  g_partTarget = reinterpret_cast<void *>(FindAddress(kFeature, "a part's start", kPartStart));
  g_bodyTarget =
      reinterpret_cast<void *>(FindAddress(kFeature, "the body controller's start", kBodyStart));
  g_thingTarget = reinterpret_cast<void *>(FindAddress(kFeature, "a thing's look", kThingLook));
  if (!sdk->hooking->Attach(handle, g_partTarget, reinterpret_cast<void *>(&DetourPartStart),
                            reinterpret_cast<void **>(&g_partStart))) {
    g_partTarget = g_bodyTarget = g_thingTarget = nullptr;
    FeatureOff(kFeature, "could not hook the customization controllers' parts");
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_bodyTarget, reinterpret_cast<void *>(&DetourBodyStart),
                            reinterpret_cast<void **>(&g_bodyStart))) {
    sdk->hooking->Detach(handle, g_partTarget);
    g_partTarget = g_bodyTarget = g_thingTarget = nullptr;
    FeatureOff(kFeature, "could not hook the body controller's start");
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_thingTarget, reinterpret_cast<void *>(&DetourThingLook),
                            reinterpret_cast<void **>(&g_thingLook))) {
    sdk->hooking->Detach(handle, g_bodyTarget);
    sdk->hooking->Detach(handle, g_partTarget);
    g_partTarget = g_bodyTarget = g_thingTarget = nullptr;
    FeatureOff(kFeature, "could not hook what puts a thing's look on a body");
    return "off (hook refused)";
  }
  return "hooked (a partner's body alone)";
}

void RemoveOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_thingTarget)
    sdk->hooking->Detach(handle, g_thingTarget);
  if (g_bodyTarget)
    sdk->hooking->Detach(handle, g_bodyTarget);
  if (g_partTarget)
    sdk->hooking->Detach(handle, g_partTarget);
  g_bodyTarget = g_partTarget = g_thingTarget = nullptr;
}

void CheckOwnLook() {
  bool ok = g_bodyTarget && g_partTarget && g_thingTarget; // (said at load when not)
  // (A component's owner, +0x50, and an entity's id are all that is read.)
  ok = ClassSizeIs(kFeature, "entIComponent", 0x90) && ok;
  ok = ClassSizeIs(kFeature, "entEntity", 0x160) && ok;
  if (ok)
    FeatureOn(kFeature);
}

bool HasOwnLook(std::uint64_t entity) {
  std::lock_guard _(g_lock);
  return g_own.contains(entity);
}

void ForgetOwnLook(std::uint64_t entity) {
  std::lock_guard _(g_lock);
  g_own.erase(entity);
}
} // namespace tandem::plugin::engine
