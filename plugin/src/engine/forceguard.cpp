// The kinematic force guard (docs/research/engine/vehicles.md §13.233 to
// §13.237): PhysX 3.4 refuses a force, a torque or their clearing on a
// kinematic body only in its checked build (`Body must be non-kinematic!`);
// the game's PhysX3_x64.dll is a release build, which takes the call. On a
// kinematic body it replaces the body's kinematic state (its target and the
// mass and damping it gives back when dynamic again) by a velocity change,
// and with a force or an acceleration the next step's solver reads the
// island of a body that has none: island -1, the crash of §13.233. tandem
// holds bodies kinematic for long (every car another game runs, a prop
// another game moves), which vanilla does for a quest's car only, and any
// system that pushes bodies (an explosion, destruction, a character's push)
// may push one of those.
//
// The guard puts the checked build's test back: NpRigidDynamic's addForce,
// addTorque, clearForce and clearTorque are hooked, and a call on a body
// whose rigid body flags have eKINEMATIC goes nowhere, as in that build.
// Any other call goes to PhysX unchanged. Behind a byte check of the DLL as
// measured on 2.50 (its NpRigidDynamic vtable, the four methods and the
// flags' getter): any difference leaves it off, with the reason in the log.
// Game 2.51's PhysX3_x64.dll has every section byte for byte 2.50's (only its
// signature differs; compared offline 2026-12-09): the same RVAs and bytes.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "forceguard.hpp"

#include <windows.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <span>
#include <string>

namespace tandem::plugin::engine {
namespace {
constexpr const wchar_t *kPhysXModule = L"PhysX3_x64.dll";
// NpRigidDynamic's vtable in PhysX3_x64.dll of 2.51, as 2.50 (its constructor
// stores it after its bases', with concrete type 6, eRIGID_DYNAMIC), by RVA.
constexpr std::uintptr_t kVtable = 0x20B2E8;
// PxRigidBody's slots (§13.234: setLinearVelocity +0x130, setRigidBodyFlag
// +0x168 as the exe calls them).
constexpr std::size_t kAddForceSlot = 0x148;
constexpr std::size_t kAddTorqueSlot = 0x150;
constexpr std::size_t kClearForceSlot = 0x158;
constexpr std::size_t kClearTorqueSlot = 0x160;
constexpr std::size_t kFlagsSlot = 0x178;
// PxRigidBodyFlag::eKINEMATIC; PxForceMode: eFORCE 0, eIMPULSE 1,
// eVELOCITY_CHANGE 2, eACCELERATION 3.
constexpr std::uint8_t kKinematic = 0x1;

// addForce (RVA 0x4BF60): its prologue, then addSpatialForce(this, &force,
// null, mode), whose call lands at RVA 0x4D100.
constexpr std::array<std::uint8_t, 37> kAddForce{
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x6C, 0x24, 0x10, // mov [rsp+8], rbx; [rsp+0x10], rbp
    0x48, 0x89, 0x74, 0x24, 0x18, 0x57,                         // mov [rsp+0x18], rsi; push rdi
    0x48, 0x83, 0xEC, 0x20, 0x41, 0x0F, 0xB6, 0xF1,             // sub rsp, 0x20; movzx esi, r9b
    0x48, 0x8B, 0xDA, 0x45, 0x8B, 0xC8, 0x48, 0x8B, 0xF9,       // mov rbx, rdx; r9d, r8d; rdi, rcx
    0x45, 0x33, 0xC0,                                           // xor r8d, r8d (no torque)
    0xE8,                                                       // call addSpatialForce
};
// addTorque (RVA 0x4BFF0): the same, the vector as the torque.
constexpr std::array<std::uint8_t, 39> kAddTorque{
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x6C, 0x24, 0x10, 0x48, 0x89, 0x74,
    0x24, 0x18, 0x57, 0x48, 0x83, 0xEC, 0x20, 0x41, 0x0F, 0xB6, 0xF1, 0x48, 0x8B,
    0xDA, 0x45, 0x8B, 0xC8, 0x48, 0x8B, 0xF9, 0x4C, 0x8B, 0xC2, // mov r8, rdx (the torque)
    0x33, 0xD2,                                                 // xor edx, edx (no force)
    0xE8,                                                       // call addSpatialForce
};
// clearForce (RVA 0x4BFD0) and clearTorque (RVA 0x4C070): a jump to
// clearSpatialForce(this, mode, force, torque) at RVA 0x4D4A0.
constexpr std::array<std::uint8_t, 7> kClearForce{0x45, 0x33, 0xC9, 0x41, 0xB0, 0x01, 0xE9};
constexpr std::array<std::uint8_t, 7> kClearTorque{0x41, 0xB1, 0x01, 0x45, 0x33, 0xC0, 0xE9};
// getRigidBodyFlags (RVA 0x4DED0): the buffered flags while the scene
// simulates (+0x17C bit 0x4000, the buffer +0x70, its +0x15C), else the
// core's (+0xAC); written to the caller's byte, whose address it returns.
constexpr std::array<std::uint8_t, 42> kGetFlags{
    0xF7, 0x81, 0x7C, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x74, 0x11, 0x48, 0x8B,
    0x41, 0x70, 0x0F, 0xB6, 0x88, 0x5C, 0x01, 0x00, 0x00, 0x48, 0x8B, 0xC2, 0x88, 0x0A,
    0xC3, 0x0F, 0xB6, 0x81, 0xAC, 0x00, 0x00, 0x00, 0x88, 0x02, 0x48, 0x8B, 0xC2, 0xC3,
};

struct Method {
  const char *name;
  std::size_t slot;
  std::uintptr_t rva;
  std::span<const std::uint8_t> start;
  std::uintptr_t lands; // the RVA its last call or jump reaches
};
constexpr std::uintptr_t kAddSpatialForce = 0x4D100;
constexpr std::uintptr_t kClearSpatialForce = 0x4D4A0;
const std::array<Method, 4> kMethods{{
    {"addForce", kAddForceSlot, 0x4BF60, kAddForce, kAddSpatialForce},
    {"addTorque", kAddTorqueSlot, 0x4BFF0, kAddTorque, kAddSpatialForce},
    {"clearForce", kClearForceSlot, 0x4BFD0, kClearForce, kClearSpatialForce},
    {"clearTorque", kClearTorqueSlot, 0x4C070, kClearTorque, kClearSpatialForce},
}};
constexpr Method kFlags{"getRigidBodyFlags", kFlagsSlot, 0x4DED0, kGetFlags, 0};

using AddFn = void (*)(void *, const void *, std::int32_t, bool);
using ClearFn = void (*)(void *, std::int32_t);
using FlagsFn = const std::uint8_t *(*)(void *, std::uint8_t *);

FlagsFn g_flags = nullptr;
AddFn g_addForce = nullptr;
AddFn g_addTorque = nullptr;
ClearFn g_clearForce = nullptr;
ClearFn g_clearTorque = nullptr;
std::array<void *, 4> g_targets{};
// Dropped: a force or an acceleration (or its clearing), the solver's crash;
// an impulse or a velocity change (or its clearing), the kinematic state lost.
std::atomic<std::uint64_t> g_forces{0};
std::atomic<std::uint64_t> g_impulses{0};

// On any thread PhysX is called from (job threads): one call of PhysX's own
// getter, which only reads; one count. No lock, no allocation, no log.
bool Refused(void *body, std::int32_t mode) {
  std::uint8_t flags = 0;
  if (!body || (*g_flags(body, &flags) & kKinematic) == 0)
    return false;
  (mode == 1 || mode == 2 ? g_impulses : g_forces).fetch_add(1, std::memory_order_relaxed);
  return true;
}

// alone: guards: a force on a kinematic body, the solver's crash, is dropped; so
// the three below.
void AddForceDetour(void *body, const void *force, std::int32_t mode, bool wake) {
  if (!Refused(body, mode))
    g_addForce(body, force, mode, wake);
}
// alone: guards, as AddForceDetour.
void AddTorqueDetour(void *body, const void *torque, std::int32_t mode, bool wake) {
  if (!Refused(body, mode))
    g_addTorque(body, torque, mode, wake);
}
// alone: guards, as AddForceDetour.
void ClearForceDetour(void *body, std::int32_t mode) {
  if (!Refused(body, mode))
    g_clearForce(body, mode);
}
// alone: guards, as AddForceDetour.
void ClearTorqueDetour(void *body, std::int32_t mode) {
  if (!Refused(body, mode))
    g_clearTorque(body, mode);
}

// The method at its RVA, its slot in the vtable and its bytes as on 2.51,
// and its last call or jump landing where 2.51's does.
bool Matches(std::uintptr_t base, std::uintptr_t size, const Method &m) {
  const auto at = base + m.rva;
  const auto end = m.rva + m.start.size() + (m.lands ? 4 : 0);
  if (end > size || kVtable + m.slot + sizeof(void *) > size) {
    log::Error("kinematic force guard: {} lies past PhysX3_x64.dll's image", m.name);
    return false;
  }
  const auto slot = *reinterpret_cast<const std::uintptr_t *>(base + kVtable + m.slot);
  if (slot != at) {
    log::Error("kinematic force guard: NpRigidDynamic's slot +0x{:X} is RVA 0x{:X}, {} was "
               "0x{:X} on 2.51",
               m.slot, slot - base, m.name, m.rva);
    return false;
  }
  if (std::memcmp(reinterpret_cast<const void *>(at), m.start.data(), m.start.size()) != 0) {
    std::string seen;
    for (std::size_t i = 0; i < m.start.size(); ++i)
      seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
    log::Error("kinematic force guard: {} differs from 2.51 (PhysX3_x64.dll+0x{:X}: {})", m.name,
               m.rva, seen);
    return false;
  }
  if (!m.lands)
    return true;
  std::int32_t rel = 0;
  const auto relAt = at + m.start.size();
  std::memcpy(&rel, reinterpret_cast<const void *>(relAt), sizeof rel);
  if (relAt + 4 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel)) != base + m.lands) {
    log::Error("kinematic force guard: {}'s call goes elsewhere than 2.51's", m.name);
    return false;
  }
  return true;
}

// The loaded image's size, from its own headers.
std::uintptr_t ImageSize(std::uintptr_t base) {
  const auto *dos = reinterpret_cast<const IMAGE_DOS_HEADER *>(base);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE)
    return 0;
  const auto *nt = reinterpret_cast<const IMAGE_NT_HEADERS64 *>(base + dos->e_lfanew);
  return nt->Signature == IMAGE_NT_SIGNATURE ? nt->OptionalHeader.SizeOfImage : 0;
}
} // namespace

std::string InstallForceGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kKinematicForceGuard;
  const auto base = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(kPhysXModule));
  if (!base) {
    FeatureOff(f, "PhysX3_x64.dll is not loaded");
    return "off (no PhysX3_x64.dll)";
  }
  const auto size = ImageSize(base);
  // Every check, so the log names each difference at once.
  bool ok = size != 0 && Matches(base, size, kFlags);
  for (const auto &m : kMethods)
    ok = size != 0 && Matches(base, size, m) && ok;
  if (!ok) {
    FeatureOff(f, "PhysX3_x64.dll's NpRigidDynamic differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_flags = reinterpret_cast<FlagsFn>(base + kFlags.rva);
  const std::array<void *, 4> detours{
      reinterpret_cast<void *>(&AddForceDetour), reinterpret_cast<void *>(&AddTorqueDetour),
      reinterpret_cast<void *>(&ClearForceDetour), reinterpret_cast<void *>(&ClearTorqueDetour)};
  const std::array<void **, 4> originals{
      reinterpret_cast<void **>(&g_addForce), reinterpret_cast<void **>(&g_addTorque),
      reinterpret_cast<void **>(&g_clearForce), reinterpret_cast<void **>(&g_clearTorque)};
  // alone: guards, as AddForceDetour says.
  for (std::size_t i = 0; i < kMethods.size(); ++i) {
    auto *target = reinterpret_cast<void *>(base + kMethods[i].rva);
    if (!sdk->hooking->Attach(handle, target, detours[i], originals[i])) {
      // All or none: a half-guarded body still faults.
      for (std::size_t j = 0; j < i; ++j) {
        sdk->hooking->Detach(handle, g_targets[j]);
        g_targets[j] = nullptr;
      }
      FeatureOff(f, std::format("could not hook PhysX's {}", kMethods[i].name));
      return "off (hook refused)";
    }
    g_targets[i] = target;
  }
  FeatureOn(f);
  log::Info("kinematic force guard: on: a force, torque or impulse on a kinematic PhysX body is "
            "dropped, as PhysX's checked build does");
  return "on";
}

void ReportForceGuard() {
  constexpr std::uint32_t kReportFrames = 600;
  static std::uint32_t s_frames = kReportFrames;
  static std::uint64_t s_forces = 0;
  static std::uint64_t s_impulses = 0;
  if (s_frames < kReportFrames)
    ++s_frames;
  const auto forces = g_forces.load(std::memory_order_relaxed);
  const auto impulses = g_impulses.load(std::memory_order_relaxed);
  if ((forces == s_forces && impulses == s_impulses) || s_frames < kReportFrames)
    return;
  s_frames = 0;
  s_forces = forces;
  s_impulses = impulses;
  log::Warn("kinematic force guard: {} forces and {} impulses on kinematic bodies dropped", forces,
            impulses);
}

void RemoveForceGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  bool any = false;
  for (auto &target : g_targets)
    if (target) {
      sdk->hooking->Detach(handle, target);
      target = nullptr;
      any = true;
    }
  if (any && (g_forces.load() || g_impulses.load()))
    log::Info("kinematic force guard: {} forces and {} impulses dropped this run", g_forces.load(),
              g_impulses.load());
}
} // namespace tandem::plugin::engine
