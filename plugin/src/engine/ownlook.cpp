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
// What a thing in a body's slot asks of the customization (0x141F81F80):
// (component, thing, the things, the keys, on or off). A customizable one (arm
// cyberware, holstered arms) adds to the keys those of its own group, and its
// parts' of theirs (a blade, a cable), out of our V's customization of the
// body's sex; none on the other sex.
constexpr std::uint32_t kItemKeys = 3921300146;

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
    // push r12…r15; lea rbp,[rsp-1Fh]; sub rsp,0E0h; mov rsi,[rdx]; mov
    // r12,r9: the keys
    {kItemKeys, 0x0D, "4154415541564157488d6c24e14881ece0000000488b324d8be1", "a slot's thing"},
    // call [r9+1F0h]; cmp [rbp-61h],0; je: no customization, no key
    {kItemKeys, 0x318, "41ff91f001000048837d9f000f84", "a slot's thing without a customization"},
    // mov r9,r12; …; call [rax+1B0h]: the arms' keys
    {kItemKeys, 0x3DF, "4d8bcc450fb6c7488b01ff90b0010000", "a slot's thing's keys"},
};

using BodyStart = std::uintptr_t (*)(void *);
// The keys' array, as the engine has it.
struct KeyArray {
  void *entries;
  std::uint32_t capacity;
  std::uint32_t size;
};
using ItemKeys = std::uintptr_t (*)(void *, void *, void *, KeyArray *, bool);
using PartStart = void (*)(void *, std::uint8_t *);
BodyStart g_bodyStart = nullptr;
PartStart g_partStart = nullptr;
ItemKeys g_itemKeys = nullptr;
void *g_bodyTarget = nullptr;
void *g_partTarget = nullptr;
void *g_itemTarget = nullptr;

// The bodies started without a customization (their entity ids). Taken for a
// moment on a job thread, never across an engine call.
std::mutex g_lock;
std::set<std::uint64_t> g_own;

// The puppet of another player this component is on, 0 for any other entity
// (an NPC's proxy too). Any thread: the entity may still be under
// construction, its id alone is read.
std::uint64_t PuppetOf(const void *component) {
  const auto *owner = static_cast<const RED4ext::ent::IComponent *>(component)->owner;
  if (!owner)
    return 0;
  const auto id = owner->entityID.hash;
  const auto player = Runtime::Get().PuppetPlayer(id);
  return player != 0 && player < kNpcPuppetBase ? id : 0;
}

// alone: nothing: only a partner's puppet is asked for, and there is none.
std::uintptr_t DetourBodyStart(void *controller) {
  const auto puppet = PuppetOf(controller);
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
  if (!PuppetOf(controller))
    return;
  using State = RED4ext::WeakHandle<RED4ext::ISerializable>;
  static_assert(sizeof(State) == 0x10);
  State ours;
  reinterpret_cast<State *>(part + kPartState)->Swap(ours);
}

// The keys a puppet's thing asked of our V's customization are left out again:
// its player's drawn arms are ours to put on (ScheduleParts), and these were
// our V's, over them. As a thing comes and as it goes: the same nothing.
// alone: nothing: only a partner's puppet is asked for, and there is none.
std::uintptr_t DetourItemKeys(void *component, void *thing, void *things, KeyArray *keys, bool on) {
  const auto before = keys ? keys->size : 0;
  const auto answer = g_itemKeys(component, thing, things, keys, on);
  if (keys && keys->size > before && PuppetOf(component))
    keys->size = before; // (a hash and a name each: nothing to let go)
  return answer;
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
  g_itemTarget = reinterpret_cast<void *>(FindAddress(kFeature, "a slot's thing", kItemKeys));
  if (!sdk->hooking->Attach(handle, g_partTarget, reinterpret_cast<void *>(&DetourPartStart),
                            reinterpret_cast<void **>(&g_partStart))) {
    g_partTarget = g_bodyTarget = g_itemTarget = nullptr;
    FeatureOff(kFeature, "could not hook the customization controllers' parts");
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_bodyTarget, reinterpret_cast<void *>(&DetourBodyStart),
                            reinterpret_cast<void **>(&g_bodyStart))) {
    sdk->hooking->Detach(handle, g_partTarget);
    g_partTarget = g_bodyTarget = g_itemTarget = nullptr;
    FeatureOff(kFeature, "could not hook the body controller's start");
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_itemTarget, reinterpret_cast<void *>(&DetourItemKeys),
                            reinterpret_cast<void **>(&g_itemKeys))) {
    sdk->hooking->Detach(handle, g_bodyTarget);
    sdk->hooking->Detach(handle, g_partTarget);
    g_partTarget = g_bodyTarget = g_itemTarget = nullptr;
    FeatureOff(kFeature, "could not hook what a slot's thing asks of the customization");
    return "off (hook refused)";
  }
  return "hooked (a partner's body alone)";
}

void RemoveOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_itemTarget)
    sdk->hooking->Detach(handle, g_itemTarget);
  if (g_bodyTarget)
    sdk->hooking->Detach(handle, g_bodyTarget);
  if (g_partTarget)
    sdk->hooking->Detach(handle, g_partTarget);
  g_bodyTarget = g_partTarget = g_itemTarget = nullptr;
}

void CheckOwnLook() {
  bool ok = g_bodyTarget && g_partTarget && g_itemTarget; // (said at load when not)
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
