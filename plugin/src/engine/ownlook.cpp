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

// The code as measured: each function's first bytes, and what is read of it.
struct Code {
  const char *what;
  std::uint32_t hash;
  std::size_t offset;
  std::size_t size;
  std::array<std::uint8_t, 24> bytes;
};
constexpr Code kCode[] = {
    // mov [rsp+0x20], rsi; push rbp, rdi, r14; lea rbp, [rsp-0x60];
    // sub rsp, 0x160
    {"the body controller's start", kBodyStart, 0, 21, {0x48, 0x89, 0x74, 0x24, 0x20, 0x55, 0x57,
                                                        0x41, 0x56, 0x48, 0x8D, 0x6C, 0x24, 0xA0,
                                                        0x48, 0x81, 0xEC, 0x60, 0x01, 0x00, 0x00}},
    // call [r9+0x1F0]; mov rdx, [rsp+0x78]; test rdx, rdx; je: no
    // customization, nothing put on
    {"the body controller without a customization",
     kBodyStart,
     0xA6,
     17,
     {0x41, 0xFF, 0x91, 0xF0, 0x01, 0x00, 0x00, 0x48, 0x8B, 0x54, 0x24, 0x78, 0x48, 0x85, 0xD2,
      0x0F, 0x84}},
    // push rdi, r14; sub rsp, 0x68; mov r14, rcx; mov rdi, rdx
    {"a part's start",
     kPartStart,
     0,
     14,
     {0x40, 0x57, 0x41, 0x56, 0x48, 0x83, 0xEC, 0x68, 0x4C, 0x8B, 0xF1, 0x48, 0x8B, 0xFA}},
    // mov rcx, [rdi+0x38]; mov [rdi+0x38], rdx; mov [rdi+0x30], r8
    {"where a part keeps the customization",
     kPartStart,
     0x1EC,
     12,
     {0x48, 0x8B, 0x4F, 0x38, 0x48, 0x89, 0x57, 0x38, 0x4C, 0x89, 0x47, 0x30}},
};

using BodyStart = std::uintptr_t (*)(void *);
using PartStart = void (*)(void *, std::uint8_t *);
BodyStart g_bodyStart = nullptr;
PartStart g_partStart = nullptr;
void *g_bodyTarget = nullptr;
void *g_partTarget = nullptr;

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

// Whether the code is the one measured (said when not).
bool Measured() {
  bool ok = true;
  for (const auto &code : kCode) {
    const auto at = FindAddress(kFeature, code.what, code.hash);
    std::array<std::uint8_t, 24> bytes{};
    if (!at) {
      ok = false;
    } else if (!InGameImage(at + code.offset) || !InGameImage(at + code.offset + code.size - 1) ||
               !CopyOut(reinterpret_cast<const void *>(at + code.offset), bytes.data(),
                        code.size) ||
               std::memcmp(bytes.data(), code.bytes.data(), code.size) != 0) {
      log::Error("own look: {} differs from 2.51 (another patch, or another mod's hook)",
                 code.what);
      ok = false;
    }
  }
  return ok;
}
} // namespace

std::string InstallOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (!Measured()) {
    FeatureOff(kFeature, "the game's customization controllers differ from 2.51");
    return "off (code differs from 2.51)";
  }
  g_partTarget = reinterpret_cast<void *>(FindAddress(kFeature, "a part's start", kPartStart));
  g_bodyTarget =
      reinterpret_cast<void *>(FindAddress(kFeature, "the body controller's start", kBodyStart));
  if (!sdk->hooking->Attach(handle, g_partTarget, reinterpret_cast<void *>(&DetourPartStart),
                            reinterpret_cast<void **>(&g_partStart))) {
    g_partTarget = g_bodyTarget = nullptr;
    FeatureOff(kFeature, "could not hook the customization controllers' parts");
    return "off (hook refused)";
  }
  if (!sdk->hooking->Attach(handle, g_bodyTarget, reinterpret_cast<void *>(&DetourBodyStart),
                            reinterpret_cast<void **>(&g_bodyStart))) {
    sdk->hooking->Detach(handle, g_partTarget);
    g_partTarget = g_bodyTarget = nullptr;
    FeatureOff(kFeature, "could not hook the body controller's start");
    return "off (hook refused)";
  }
  return "hooked (a partner's body alone)";
}

void RemoveOwnLook(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_bodyTarget)
    sdk->hooking->Detach(handle, g_bodyTarget);
  if (g_partTarget)
    sdk->hooking->Detach(handle, g_partTarget);
  g_bodyTarget = g_partTarget = nullptr;
}

void CheckOwnLook() {
  bool ok = g_bodyTarget && g_partTarget; // (said at load when not)
  ok = ClassSizeIs(kFeature, "gameuiCharacterCustomizationBodyController", 0xB8) && ok;
  ok = ClassSizeIs(kFeature, "gameuiCharacterCustomizationHairstyleController", 0x120) && ok;
  ok = ClassSizeIs(kFeature, "gameuiCharacterCustomizationArmCyberwareController", 0x1C8) && ok;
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
