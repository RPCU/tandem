// A guard around an engine crash seen under Proton only
// (docs/research/engine/re.md §13.98): the transform update job locks each
// entity's weak handle and, when the entity has expired, still calls the
// per-entity update with null + 0x2E0. That call's first write faults. The
// guard skips exactly that call; any other goes to the original.
//
// Raw code, so it is behind a byte check of the caller and the callee as
// measured on 2.51 (offline; 2.50's values in the comments): any difference (another patch, another
// mod's hook on the same function) leaves it off, with the reason in the log.
//
// A second one, on every platform (§13.142): an entity being detached tells
// its components that its mask changed, the dismemberment component among
// them after its own detach, and that component reads through the pointer
// its detach zeroed. The guard skips the notification of a detached
// dismemberment component: there is no entry left for it to mark.
//
// A third, on every platform (§13.154): the SlideToSimple action's move
// controller casts the entity its move component refers to into a gamePuppet
// and asks whether that is the local player without checking the cast; an
// entity that is not a puppet (an NPC proxy mounted in a vehicle copy) makes
// it read through null. The guard answers "not the local player" for it, as
// the original does for any other puppet, through the controller's base.
//
// A fourth, on every platform (puppets.md §13.198): the teleportation
// facility's queued teleport of a vehicle wakes it and stills it through the
// physics state's setter, which reads the vehicle's physics object's +0x68
// unchecked; a vehicle whose physics object is there without it (a copy just
// spawned, a body being detached) made it read through null. The guard skips
// exactly that teleport.
//
// A fifth, on every platform (re.md §13.244): V's spawn, on a job thread,
// tells the targeting system that the player took control, which hands the
// player to a helper the system makes only in its world attach, on another
// thread; a spawn that ran first read through null. The guard keeps that
// call until the attach has run, then makes it.

// A sixth, on every platform (vehicles.md §13.651): an attached entity whose
// root component has no owner, seen as a vehicle's part came off: marking its
// transform changed read through null. The guard skips exactly that mark.

// Beside them, on every platform (stealth.md §13.527): V's count of those who
// hunt it, which the engine drops for good at V's death, kept in a session,
// where a V that lies down gets up again.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../combat.hpp"
#include "../log.hpp"
#include "access.hpp"
#include "guards.hpp"

#include "tandem/combat.hpp"

#include <windows.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <cstring>
#include <format>
#include <mutex>

namespace tandem::plugin::engine {
namespace {
// The per-entity transform update (0x1422E9BF0 on 2.51, 0x1406107B0 on
// 2.50) and its only caller, the job that walks a list of weak entity handles
// (0x1422DA930; 2.50: 0x140D408A4).
constexpr std::uint32_t kTransformUpdate = 2451640480;
constexpr std::uint32_t kTransformJob = 469381152;
// What the job passes for an entity whose weak handle no longer locks.
constexpr std::uintptr_t kExpiredEntity = 0x2E0;
// Hits logged as warnings, one by one; after that, one line every kEvery.
constexpr std::uint64_t kLoggedHits = 5;
constexpr std::uint64_t kEvery = 1000;

// The callee's start on 2.51: its prologue, the read that faults (`mov
// rax, [rcx+8]` at +0x18, the first use of its argument), up to the write
// 2.50 faulted on (`mov byte [rcx+0x39], 1` at +0x30; 2.50: its first use,
// at +0x1A after a 0x1A-byte prologue).
constexpr std::array<std::uint8_t, 0x34> kUpdateStart{
    0x4C, 0x8B, 0xDC,                         // mov r11, rsp
    0x49, 0x89, 0x4B, 0x08,                   // mov [r11+8], rcx
    0x55, 0x41, 0x55,                         // push rbp; push r13
    0x49, 0x8D, 0xAB, 0x38, 0xFF, 0xFF, 0xFF, // lea rbp, [r11-0xC8]
    0x48, 0x81, 0xEC, 0xB8, 0x01, 0x00, 0x00, // sub rsp, 0x1B8
    0x48, 0x8B, 0x41, 0x08,                   // mov rax, [rcx+8]: the fault
    0x49, 0x89, 0x5B, 0x10,                   // mov [r11+0x10], rbx
    0x49, 0x89, 0x73, 0x18,                   // mov [r11+0x18], rsi
    0x4D, 0x89, 0x7B, 0xD8,                   // mov [r11-0x28], r15
    0x4C, 0x8B, 0xF9,                         // mov r15, rcx
    0x41, 0x0F, 0x29, 0x73, 0xC8,             // movaps [r11-0x38], xmm6
    0xC6, 0x41, 0x39, 0x01,                   // mov byte [rcx+0x39], 1
};
// In the caller: the locked handle starts null (+0x66; 2.50: +0x76), and the
// call passes its pointer + 0x2E0 whether the lock succeeded or not (+0xB6,
// 2.50: +0xA9; then the call's rel32, which must land on the callee).
constexpr std::size_t kZeroAt = 0x66;
// movdqu [rsp+0x20], xmm0 (xmm0 zeroed just before)
constexpr std::array<std::uint8_t, 6> kZero{0xF3, 0x0F, 0x7F, 0x44, 0x24, 0x20};
constexpr std::size_t kCallAt = 0xB6;
constexpr std::array<std::uint8_t, 13> kCall{
    0x48, 0x8B, 0x4C, 0x24, 0x20,             // mov rcx, [rsp+0x20]
    0x48, 0x81, 0xC1, 0xE0, 0x02, 0x00, 0x00, // add rcx, 0x2E0
    0xE8,                                     // call rel32
};

using Update = std::uintptr_t (*)(void *, void *, void *, void *);
Update g_original = nullptr;
void *g_target = nullptr;
std::atomic<std::uint64_t> g_skipped{0};

// On a job thread: compares one argument, logs, nothing else.
// alone: guards: an update on an expired entity, a crash, is left out.
std::uintptr_t Detour(void *self, void *a2, void *a3, void *a4) {
  if (reinterpret_cast<std::uintptr_t>(self) == kExpiredEntity) {
    const auto n = g_skipped.fetch_add(1, std::memory_order_relaxed) + 1;
    if (n <= kLoggedHits || n % kEvery == 0)
      log::Warn("transform guard: skipped the update of an expired entity ({} so far)", n);
    return 0;
  }
  return g_original(self, a2, a3, a4);
}

// gameDismembermentComponent's slot +0x198 (0x14238C450 on 2.51, 0x14025302C
// on 2.50), "the entity's mask changed": called by the entity for every
// component (0x1403D1BF8 on 2.50), its return value unused. The component is 0xB0 bytes; +0xA8
// is the dismemberment system's data, set when the component is initialized
// (slot +0x170) and zeroed by its detach (slot +0x190, which gives the
// component's entry back first) and by slot +0x178.
constexpr std::uint32_t kDismembermentNotify = 2784304484;
constexpr const char *kDismembermentClass = "gameDismembermentComponent";
constexpr std::uint32_t kDismembermentSize = 0xB0;
constexpr std::size_t kDismembermentData = 0xA8;
// The function's start on 2.51, up to the read that faults: nothing in it
// depends on where the game is loaded. (2.50: the same reads, ebx for esi,
// one register fewer saved.)
constexpr std::array<std::uint8_t, 0x20> kNotifyStart{
    0x48, 0x89, 0x5C, 0x24, 0x08,             // mov [rsp+8], rbx
    0x48, 0x89, 0x74, 0x24, 0x10,             // mov [rsp+0x10], rsi
    0x57,                                     // push rdi
    0x48, 0x83, 0xEC, 0x20,                   // sub rsp, 0x20
    0x48, 0x8B, 0xB9, 0xA8, 0x00, 0x00, 0x00, // mov rdi, [rcx+0xA8]
    0x8B, 0xB1, 0x90, 0x00, 0x00, 0x00,       // mov esi, [rcx+0x90]
    0x48, 0x8B, 0x5F, 0x68,                   // mov rbx, [rdi+0x68]: the fault
};
// The SlideToSimple move controller's slot 15 (0x142A718D0 on 2.51,
// 0x142C46940 on 2.50), "the move component's reference entity is set": its
// base (0x142512A50; 2.50: 0x1408AAD70, called) keeps the entity's id, inlined
// on 2.51; then the gamePuppet cast (0x141E57C60; 2.50: 0x1401BCA1C),
// unchecked, into "is it the local player" (0x14217DB00; 2.50: 0x142AE4A04),
// whose read of +0xC0 faults on null.
constexpr std::uint32_t kSlideSet = 2938119384;
constexpr std::uint32_t kSlideBase = 1165500739;
constexpr std::uint32_t kPuppetCast = 2632196524;
// The base on 2.51, whole: the entity's id (+0x48, 0 for none) kept at
// +0x18; false when it was kept already.
constexpr std::array<std::uint8_t, 0x21> kSlideBaseCode{
    0x49, 0x8B, 0x00,       // mov rax, [r8]
    0x48, 0x85, 0xC0,       // test rax, rax
    0x74, 0x04,             // je
    0x48, 0x8B, 0x40, 0x48, // mov rax, [rax+0x48]
    0x48, 0x3B, 0x41, 0x18, // cmp rax, [rcx+0x18]
    0x75, 0x08,             // jne
    0x48, 0x85, 0xC0,       // test rax, rax
    0x74, 0x03,             // je
    0x32, 0xC0,             // xor al, al
    0xC3,                   // ret
    0x48, 0x89, 0x41, 0x18, // mov [rcx+0x18], rax
    0xB0, 0x01,             // mov al, 1
    0xC3,                   // ret
};
// Its start on 2.51, the base inlined (the same reads and write as
// kSlideBaseCode), the two calls included (relative: independent of where
// the game is loaded); the first must land on the cast's hash.
constexpr std::array<std::uint8_t, 0x46> kSlideStart{
    0x40, 0x57,                   // push rdi
    0x48, 0x83, 0xEC, 0x30,       // sub rsp, 0x30
    0x49, 0x8B, 0x00,             // mov rax, [r8]
    0x48, 0x8B, 0xF9,             // mov rdi, rcx
    0x48, 0x85, 0xC0,             // test rax, rax
    0x74, 0x04,                   // je
    0x48, 0x8B, 0x40, 0x48,       // mov rax, [rax+0x48]
    0x48, 0x3B, 0x41, 0x18,       // cmp rax, [rcx+0x18]
    0x75, 0x0D,                   // jne
    0x48, 0x85, 0xC0,             // test rax, rax
    0x74, 0x08,                   // je
    0x32, 0xC0,                   // xor al, al
    0x48, 0x83, 0xC4, 0x30,       // add rsp, 0x30
    0x5F,                         // pop rdi
    0xC3,                         // ret
    0x48, 0x89, 0x41, 0x18,       // mov [rcx+0x18], rax
    0x49, 0x8B, 0xD0,             // mov rdx, r8
    0x48, 0x8D, 0x4C, 0x24, 0x20, // lea rcx, [rsp+0x20]
    0x48, 0x89, 0x5C, 0x24, 0x40, // mov [rsp+0x40], rbx
    0xE8, 0x52, 0x63, 0x3E, 0xFF, // call the gamePuppet cast
    0x48, 0x8B, 0xC8,             // mov rcx, rax
    0xE8, 0xEA, 0xC1, 0x70, 0xFF, // call "is the local player"
};
constexpr std::size_t kSlideCastCall = 0x39;

// A handle as the engine passes it: the instance first.
struct AnyHandle {
  RED4ext::ISerializable *instance;
  void *refCount;
};
using SlideSet = bool (*)(void *, void *, AnyHandle *);
SlideSet g_slideOriginal = nullptr;
SlideSet g_slideBase = nullptr;
void *g_slideTarget = nullptr;
// Set by the first frame's check (gamePuppet's class): until then the
// detour only calls the engine.
std::atomic<const RED4ext::CClass *> g_puppetClass{nullptr};
std::atomic<std::uint64_t> g_slideSkipped{0};

// On engine job threads: two reads (the instance, its class), one count.
// alone: guards: a slide of what is no puppet, a crash, takes the base's way.
bool SlideDetour(void *controller, void *moves, AnyHandle *entity) {
  const auto *puppet = g_puppetClass.load(std::memory_order_relaxed);
  if (puppet && (!entity || !entity->instance || !entity->instance->GetType()->IsA(puppet))) {
    g_slideSkipped.fetch_add(1, std::memory_order_relaxed);
    return g_slideBase(controller, moves, entity);
  }
  return g_slideOriginal(controller, moves, entity);
}

// A vehicle's teleport as the teleportation facility applies it (0x1426265D0
// on 2.51, 0x141545970 on 2.50; the vehicle's teleport handler, 0x142B97338
// on 2.50, calls it from the facility's job): the physics state's setter
// (hash 2592348558, 0x14261DF20; 2.50: 0x1406E4E80, `(vehicle, bit, clear)`)
// clears 0x10 (asleep), then sets 0x20 (still). A call that changes the state
// calls the physics object's (+0x2D0) virtual +0x70, then passes its +0x68
// unchecked to 0x142702110 (2.50: 0x14053A738), which reads +0x20 (2.50's
// fault at +0x53A742) and the setter then writes its +0x8.
constexpr std::uint32_t kVehicleTeleport = 2250642713;
constexpr std::uint32_t kPhysicsStateSetter = 2592348558;
constexpr const char *kVehicleClass = "vehicleBaseObject";
constexpr std::uint32_t kVehicleSize = 0xBC0;
constexpr std::size_t kVehicleState = 0x260;
constexpr std::size_t kVehiclePhysics = 0x2D0;
constexpr std::size_t kPhysicsPart = 0x68;
constexpr std::size_t kVehicleRigidBody = 0x2D8;
constexpr std::uint32_t kAsleep = 0x10, kStill = 0x20;
// The teleport's start on 2.51, its two calls of the setter included
// (relative: independent of where the game is loaded).
constexpr std::array<std::uint8_t, 0x37> kTeleportStart{
    0x41, 0x56,                   // push r14
    0x48, 0x83, 0xEC, 0x40,       // sub rsp, 0x40
    0x48, 0x89, 0x5C, 0x24, 0x50, // mov [rsp+0x50], rbx
    0x41, 0xB0, 0x01,             // mov r8b, 1 (clear)
    0x48, 0x8B, 0xDA,             // mov rbx, rdx
    0x48, 0x89, 0x6C, 0x24, 0x58, // mov [rsp+0x58], rbp
    0xBA, 0x10, 0x00, 0x00, 0x00, // mov edx, 0x10 (asleep)
    0x48, 0x89, 0x74, 0x24, 0x60, // mov [rsp+0x60], rsi
    0x4C, 0x8B, 0xF1,             // mov r14, rcx
    0xE8, 0x28, 0x79, 0xFF, 0xFF, // call the setter
    0x45, 0x33, 0xC0,             // xor r8d, r8d (set)
    0x49, 0x8B, 0xCE,             // mov rcx, r14
    0x41, 0x8D, 0x50, 0x20,       // lea edx, [r8+0x20] (still)
    0xE8, 0x19, 0x79, 0xFF, 0xFF, // call the setter
};
constexpr std::size_t kTeleportWakeCall = 0x23;  // 2.50: 0x1D
constexpr std::size_t kTeleportStillCall = 0x32; // 2.50: 0x2C
// The setter's reads on 2.51: the state, the physics object, its +0x68
// (2.50: at +0x1D, +0x69 and +0x8B).
constexpr std::size_t kSetterStateAt = 0x0E;
constexpr std::array<std::uint8_t, 7> kSetterState{0x44, 0x8B, 0xB9, 0x60, 0x02, 0x00, 0x00};
constexpr std::size_t kSetterPhysicsAt = 0x40;
constexpr std::array<std::uint8_t, 7> kSetterPhysics{0x48, 0x8B, 0x89, 0xD0, 0x02, 0x00, 0x00};
constexpr std::size_t kSetterPartAt = 0x70;
constexpr std::array<std::uint8_t, 4> kSetterPart{0x48, 0x8B, 0x78, 0x68};
// What the teleport reads after its two setter calls, on 2.51 (read
// 2026-12-13, exe 3.0.88.65183, 0x1426265D0), each through a pointer it does
// not check, whether or not the setter changed the state:
// - the request's byte +0x60 set: the rigid body (+0x2D8) is zeroed
//   (`mov rcx, [r14+0x2D8]; mov [rcx], rsi` at +0x3F);
// - else its call at +0x7E (hash 457775029, 0x14261DC70) writes the new
//   transform into the vehicle's +0x5F0 (`mov r9, [rbx+0x5F0]; movsd
//   [r9+0x10], xmm0` at +0x31) and, with a physics object (+0x2D0, checked at
//   +0x55), calls 0x1426EFB60 (hash 3870038721) at +0x61, which reads the
//   object's +0x60 (its vehicle) and writes that one's rigid body
//   (`mov rax, [rcx+0x60]` at +0x12, `mov rcx, [rax+0x2D8]; movsd
//   [rcx+0x150], xmm0` at +0x24).
// Checked apart from the guard's own code (the wide guard): where it differs
// the guard keeps to the setter's reads.
constexpr std::uint32_t kTeleportPlace = 457775029;
constexpr std::uint32_t kPlaceBody = 3870038721;
constexpr std::size_t kRequestReset = 0x60;
constexpr std::size_t kVehiclePlace = 0x5F0;
constexpr std::size_t kPhysicsVehicle = 0x60;
constexpr std::size_t kTeleportResetAt = 0x39;
constexpr std::array<std::uint8_t, 16> kTeleportReset{
    0x40, 0x38, 0x73, 0x60,                   // cmp [rbx+0x60], sil
    0x74, 0x35,                               // je +0x74
    0x49, 0x8B, 0x8E, 0xD8, 0x02, 0x00, 0x00, // mov rcx, [r14+0x2D8]
    0x48, 0x89, 0x31,                         // mov [rcx], rsi
};
constexpr std::size_t kTeleportPlaceCall = 0x7E;
constexpr std::size_t kPlaceTransformAt = 0x31;
constexpr std::array<std::uint8_t, 13> kPlaceTransform{
    0x4C, 0x8B, 0x8B, 0xF0, 0x05, 0x00, 0x00, // mov r9, [rbx+0x5F0]
    0xF2, 0x41, 0x0F, 0x11, 0x41, 0x10,       // movsd [r9+0x10], xmm0
};
constexpr std::size_t kPlacePhysicsAt = 0x4E;
constexpr std::array<std::uint8_t, 12> kPlacePhysics{
    0x48, 0x8B, 0x8B, 0xD0, 0x02, 0x00, 0x00, // mov rcx, [rbx+0x2D0]
    0x48, 0x85, 0xC9,                         // test rcx, rcx
    0x74, 0x11,                               // je +0x6B
};
constexpr std::size_t kPlaceBodyCall = 0x61;
constexpr std::size_t kBodyVehicleAt = 0x12;
constexpr std::array<std::uint8_t, 4> kBodyVehicle{0x48, 0x8B, 0x41, 0x60}; // mov rax, [rcx+0x60]
constexpr std::size_t kBodyRigidAt = 0x24;
constexpr std::array<std::uint8_t, 7> kBodyRigid{0x48, 0x8B, 0x88, 0xD8,
                                                 0x02, 0x00, 0x00}; // mov rcx, [rax+0x2D8]

using VehicleTeleport = void (*)(void *, void *);
VehicleTeleport g_teleportOriginal = nullptr;
void *g_teleportTarget = nullptr;
// Set by the first frame's check (the class's size): until then the detour
// only calls the engine.
std::atomic_bool g_teleportArmed{false};
// The teleport's later reads are as measured too (kTeleportReset…).
std::atomic_bool g_teleportWide{false};
std::atomic<std::uint64_t> g_teleportSkipped{0};

// The teleport's reads after the setter would go through null (the wide
// guard, see kTeleportReset).
bool TeleportFaultsLater(const std::uint8_t *vehicle, const std::uint8_t *physics,
                         const void *request) {
  const auto pointer = [](const std::uint8_t *at) {
    return *reinterpret_cast<const std::uint8_t *const *>(at);
  };
  if (!request)
    return true; // read at +0x39
  if (*(static_cast<const std::uint8_t *>(request) + kRequestReset) != 0)
    return !pointer(vehicle + kVehicleRigidBody);
  if (!pointer(vehicle + kVehiclePlace))
    return true;
  if (!physics)
    return false;
  const auto *owner = pointer(physics + kPhysicsVehicle);
  return !owner || !pointer(owner + kVehicleRigidBody);
}

// On the teleportation facility's job thread: a few reads, one count. No
// lock, no allocation, no log. Skipped only when the original would read
// through null: the missing +0x68 in a setter call that changes the state,
// or no rigid body (+0x2D8), which the setter zeroes unchecked when it sets
// the still bit; and, with the wide guard, what the teleport itself reads
// after the setter (TeleportFaultsLater).
// alone: guards: a vehicle's teleport that would read through null is left out.
void TeleportDetour(void *vehicle, void *request) {
  if (g_teleportArmed.load(std::memory_order_relaxed) && vehicle) {
    const auto *bytes = static_cast<const std::uint8_t *>(vehicle);
    const auto *physics = *reinterpret_cast<const std::uint8_t *const *>(bytes + kVehiclePhysics);
    const auto state = *reinterpret_cast<const std::uint32_t *>(bytes + kVehicleState);
    const bool changes = (state & kAsleep) != 0 || (state & kStill) == 0;
    if (changes && (!*reinterpret_cast<void *const *>(bytes + kVehicleRigidBody) ||
                    (physics && !*reinterpret_cast<void *const *>(physics + kPhysicsPart)))) {
      g_teleportSkipped.fetch_add(1, std::memory_order_relaxed);
      return;
    }
    if (g_teleportWide.load(std::memory_order_relaxed) &&
        TeleportFaultsLater(bytes, physics, request)) {
      g_teleportSkipped.fetch_add(1, std::memory_order_relaxed);
      return;
    }
  }
  g_teleportOriginal(vehicle, request);
}

// V's vehicle camera placed for the seat its V is in (vehicles.md §13.474;
// 0x1426A3FD0 on 2.51): it reads its vehicle (+0x128) unchecked, and so
// faults when that vehicle is gone. Its callers: getting in (two), and the
// listener of V's vehicle state (0x1426A8C10), run as that state enters or
// leaves seated combat (2, 6). With no vehicle there is no seat to place it
// for: skipped.
constexpr std::uint32_t kCameraPlace = 2294617448;
constexpr std::size_t kCameraVehicle = 0x128;
constexpr std::array<std::uint8_t, 32> kCameraPlaceStart{
    0x40, 0x53, 0x48, 0x83, 0xEC, 0x50,       // push rbx; sub rsp, 0x50
    0x48, 0x8B, 0xD9,                         // mov rbx, rcx
    0x48, 0x8D, 0x54, 0x24, 0x40,             // lea rdx, [rsp+0x40]
    0x48, 0x8B, 0x89, 0x28, 0x01, 0x00, 0x00, // mov rcx, [rcx+0x128]
    0x48, 0x8B, 0x01,                         // mov rax, [rcx]
    0xFF, 0x90, 0x18, 0x03, 0x00, 0x00,       // call [rax+0x318]
    0x4C, 0x8B,                               // mov r8, rax
};
using CameraPlace = void (*)(void *);
CameraPlace g_cameraOriginal = nullptr;
void *g_cameraTarget = nullptr;
std::atomic<std::uint64_t> g_cameraSkipped{0};
// Any thread the game calls it on: one read, one count. (The game reads the
// vehicle again after: one emptied in between, by an unmount on another
// thread, faults as it does without us.)
// alone: guards: the read of a null vehicle at exe+0x26A3FE5, when the
// vehicle under V is gone.
void CameraPlaceDetour(void *camera) {
  if (camera && !*reinterpret_cast<void *const *>(static_cast<const std::uint8_t *>(camera) +
                                                  kCameraVehicle)) {
    g_cameraSkipped.fetch_add(1, std::memory_order_relaxed);
    return;
  }
  g_cameraOriginal(camera);
}

// An entity's transform marked changed (vehicles.md §13.651; 0x1417A7610 on
// 2.51): for an attached entity (+0x156 is 4) it goes up to the entity its
// root component (+0xB0) hangs from, then reads that one's group (+0x15A)
// through its root's owner (+0x50), unchecked. A root with no owner and
// nothing attached (+0x80) has nowhere to go up to: the call faults, or does
// nothing when the mark is there already. Why a root has no owner is not
// known; what is logged of it is for that.
constexpr std::uint32_t kMarkTransform = 2122649714;
constexpr std::size_t kEntityId = 0x48;
constexpr std::size_t kEntityStatus = 0x156;
constexpr std::uint8_t kAttached = 4;
constexpr std::size_t kEntityRoot = 0xB0;
constexpr std::size_t kEntityComponents = 0xAC;
constexpr std::size_t kComponentOwner = 0x50;
constexpr std::size_t kComponentAttachments = 0x80;
constexpr std::array<std::uint8_t, 0x2B> kMarkStart{
    0x40, 0x56,                                     // push rsi
    0x48, 0x83, 0xEC, 0x60,                         // sub rsp, 0x60
    0x80, 0xB9, 0x56, 0x01, 0x00, 0x00, 0x04,       // cmp byte [rcx+0x156], 4
    0x48, 0x8B, 0xF1,                               // mov rsi, rcx
    0x0F, 0x85, 0x33, 0x02, 0x00, 0x00,             // jne (the end)
    0x48, 0x89, 0x9C, 0x24, 0x80, 0x00, 0x00, 0x00, // mov [rsp+0x80], rbx
    0x66, 0x90,                                     // nop
    0x48, 0x8B, 0x8E, 0xB0, 0x00, 0x00, 0x00,       // mov rcx, [rsi+0xB0]
    0x48, 0x8D,                                     // lea rdx, [rsp+0x20]
};
// The read that faults: the root, its owner, the owner's +0x15A.
constexpr std::size_t kMarkRootAt = 0x16D;
constexpr std::array<std::uint8_t, 7> kMarkRoot{0x48, 0x8B, 0xB6, 0xB0, 0x00, 0x00, 0x00};
constexpr std::size_t kMarkOwnerAt = 0x17E;
constexpr std::array<std::uint8_t, 11> kMarkOwner{0x48, 0x8B, 0x46, 0x50, 0x0F, 0xB6,
                                                  0xB8, 0x5A, 0x01, 0x00, 0x00};
using MarkTransform = void (*)(void *);
MarkTransform g_markOriginal = nullptr;
void *g_markTarget = nullptr;
std::atomic<std::uint64_t> g_marksSkipped{0};
// The last one skipped: its id, its components, its root's class (the vtable).
std::atomic<std::uint64_t> g_markEntity{0};
std::atomic<std::uint32_t> g_markComponents{0};
std::atomic<std::uintptr_t> g_markRootClass{0};
// Any thread the game calls it on, for every entity that moves: four reads.
// alone: guards: the read of a null owner at exe+0x17A7792, seen once as a
// vehicle's part came off.
void MarkTransformDetour(void *entity) {
  const auto *bytes = static_cast<const std::uint8_t *>(entity);
  if (bytes[kEntityStatus] == kAttached) {
    const auto *root = *reinterpret_cast<const std::uint8_t *const *>(bytes + kEntityRoot);
    if (root && !*reinterpret_cast<void *const *>(root + kComponentOwner) &&
        *reinterpret_cast<const std::uint16_t *>(root + kComponentAttachments) == 0) {
      g_markEntity.store(*reinterpret_cast<const std::uint64_t *>(bytes + kEntityId),
                         std::memory_order_relaxed);
      g_markComponents.store(*reinterpret_cast<const std::uint32_t *>(bytes + kEntityComponents),
                             std::memory_order_relaxed);
      g_markRootClass.store(*reinterpret_cast<const std::uintptr_t *>(root),
                            std::memory_order_relaxed);
      g_marksSkipped.fetch_add(1, std::memory_order_relaxed);
      return;
    }
  }
  g_markOriginal(entity);
}

// gametargetingTargetingSystem (re.md §13.244): its slot +0x1C0 (0x141FEB130
// on 2.51, 0x14091527C on 2.50), "the player took control of this entity",
// called by the player system's set control (§13.121) from V's spawn on a job
// thread, passes its +0x310 (a helper of 0x248 bytes) unchecked to the
// helper's player setter (0x1421A1C30; 2.50: 0x140AFA434), which reads its
// +0x58. Only the system's world attach, slot +0x110 (0x141FEA7F0; 2.50:
// 0x14096D2E0), makes that helper; a spawn that ran before it faulted at
// +0xAFA460 on 2.50 (three dumps, 2026-12-06, at a load or the boot world).
constexpr std::uint32_t kTargetingControl = 2188581991;
constexpr std::uint32_t kTargetingAttach = 2475498772;
constexpr std::uint32_t kHelperPlayer = 2235769325;
constexpr std::size_t kTargetingHelper = 0x310;
// The control on 2.51, from its start to past its two calls of the helper's
// setter (the system's entry and the entity's handle inlined since 2.50):
// its FNV-1a 64 (calls relative: independent of where the game is loaded).
constexpr std::size_t kControlSize = 0x18B;
constexpr std::uint64_t kControlDigest = 0x970c5ee2177739ba;
// mov rsi, [rsi+0x310]: the helper, unchecked (+0x4C on 2.50).
constexpr std::size_t kControlHelperAt = 0xC2;
constexpr std::array<std::uint8_t, 7> kControlHelper{0x48, 0x8B, 0xB6, 0x10, 0x03, 0x00, 0x00};
// mov rcx, rsi; call the helper's setter: twice, on its two paths (2.50: once,
// at +0x75).
constexpr std::size_t kControlSetterCalls[] = {0x15B, 0x183};
constexpr std::array<std::uint8_t, 4> kControlSetterCall{0x48, 0x8B, 0xCE, 0xE8};
// The attach's start on 2.51: the helper's allocation (0x248), its
// constructor, a handle of it, then that handle stored at +0x310.
constexpr std::array<std::uint8_t, 0x56> kAttachStart{
    0x40, 0x55, 0x53, 0x56, 0x57, 0x41, 0x57, // push rbp, rbx, rsi, rdi, r15
    0x48, 0x8B, 0xEC,                         // mov rbp, rsp
    0x48, 0x83, 0xEC, 0x60,                   // sub rsp, 0x60
    0x48, 0x8B, 0xF1,                         // mov rsi, rcx
    0x48, 0x8B, 0xFA,                         // mov rdi, rdx
    0xB9, 0x48, 0x02, 0x00, 0x00,             // mov ecx, 0x248
    0xE8, 0x62, 0xE6, 0x00, 0x00,             // call (allocate)
    0x48, 0x8B, 0xC8,                         // mov rcx, rax
    0xE8, 0xFA, 0x60, 0x1B, 0x00,             // call (construct)
    0x48, 0x8B, 0xD0,                         // mov rdx, rax
    0x48, 0x8D, 0x4D, 0xE0,                   // lea rcx, [rbp-0x20]
    0xE8, 0xDE, 0x5E, 0x2B, 0xFE,             // call (a handle of it)
    0x48, 0x8B, 0x86, 0x18, 0x03, 0x00, 0x00, // mov rax, [rsi+0x318]
    0x45, 0x33, 0xFF,                         // xor r15d, r15d
    0x48, 0x8B, 0x4D, 0xE0,                   // mov rcx, [rbp-0x20]
    0x48, 0x8B, 0x55, 0xE8,                   // mov rdx, [rbp-0x18]
    0x48, 0x89, 0x45, 0xD8,                   // mov [rbp-0x28], rax
    0x48, 0x8B, 0x86, 0x10, 0x03, 0x00, 0x00, // mov rax, [rsi+0x310]
    0x48, 0x89, 0x8E, 0x10, 0x03, 0x00, 0x00, // mov [rsi+0x310], rcx: the helper
};

using TargetingControl = void (*)(void *, void *);
using TargetingAttach = void (*)(void *, void *);
TargetingControl g_controlOriginal = nullptr;
TargetingAttach g_attachOriginal = nullptr;
void *g_controlTarget = nullptr;
void *g_attachTarget = nullptr;
// A control kept for the attach: the system and the entity (weak: it may be
// gone by then). V's spawn makes one; a few slots spare.
struct KeptControl {
  void *system = nullptr;
  RED4ext::WeakHandle<RED4ext::ISerializable> entity;
};
constexpr std::size_t kKeptControls = 4;
// Guards the kept controls and the system being attached; never held across
// an engine call.
std::mutex g_targetingLock;
std::array<KeptControl, kKeptControls> g_kept;
void *g_attaching = nullptr;
std::atomic<std::uint64_t> g_controlsKept{0};
std::atomic<std::uint64_t> g_controlsMade{0};
std::atomic<std::uint64_t> g_controlsLost{0};

void *TargetingHelper(void *system) {
  return __atomic_load_n(
      reinterpret_cast<void **>(static_cast<std::uint8_t *>(system) + kTargetingHelper),
      __ATOMIC_ACQUIRE);
}

// The slot for an entity: its own if kept already, else a free one (its
// handle empty: filling it lets nothing go). Under g_targetingLock.
KeptControl *KeptSlot(void *entity) {
  for (auto &kept : g_kept)
    if (kept.system && kept.entity.instance == entity)
      return &kept;
  for (auto &kept : g_kept)
    if (!kept.system)
      return &kept;
  return nullptr;
}

// On V's spawn's job thread: one read under our lock, a weak reference kept
// (an atomic increment). No allocation, no log, no engine call under it.
// alone: guards: V's control before the system's attach, a crash, waits for it.
void TargetingControlDetour(void *system, void *entity) {
  if (system && entity) {
    std::lock_guard lock(g_targetingLock);
    if (g_attaching == system || !TargetingHelper(system)) {
      // No slot left: dropped, as the original would read through null.
      auto *kept = KeptSlot(entity);
      if (!kept) {
        g_controlsLost.fetch_add(1, std::memory_order_relaxed);
        return;
      }
      if (!kept->system)
        kept->entity = static_cast<RED4ext::ISerializable *>(entity)->ref;
      kept->system = system;
      g_controlsKept.fetch_add(1, std::memory_order_relaxed);
      return;
    }
  }
  g_controlOriginal(system, entity);
}

// On the thread that attaches the game's systems to a world: the original,
// then the controls kept for this system, made in order. Those of another
// system (a world gone) are dropped.
// alone: guards: it makes the control kept above, once.
void TargetingAttachDetour(void *system, void *world) {
  {
    std::lock_guard lock(g_targetingLock);
    g_attaching = system;
  }
  g_attachOriginal(system, world);
  std::array<KeptControl, kKeptControls> taken;
  {
    std::lock_guard lock(g_targetingLock);
    g_attaching = nullptr;
    for (std::size_t i = 0; i < kKeptControls; ++i)
      if (g_kept[i].system) {
        taken[i] = std::move(g_kept[i]);
        g_kept[i].system = nullptr;
      }
  }
  // Outside the lock: the original, and the weak references let go.
  for (auto &kept : taken) {
    if (kept.system != system)
      continue;
    const auto entity = kept.entity.Lock();
    if (!entity || !TargetingHelper(system))
      continue;
    g_controlOriginal(system, entity.instance);
    g_controlsMade.fetch_add(1, std::memory_order_relaxed);
  }
}

// The dispose gate (engine/vehicles.md §13.157): the entity scene's request
// (0x1418E5F50 on 2.51, 0x14074BC5C on 2.50, hash 3800374702) runs a removal at once on the
// caller's thread while the scene's async detach phase is on (its flag at
// scene+0x229F5C), and the same entity may then be detached on two threads
// (five crashes on 2026-11-23, +0x22CA324, our V arriving in another game's
// area while we disposed of our own cars there). A script's Dispose waits
// while the phase is on, or while the entity is not attached (status +0x156
// is not 4) or has a request pending (+0x68 & 0xF). The scene is
// **(entity+0xB8), as entEntity.Dispose reads it (0x1417ACB70 on 2.51).
constexpr std::uint32_t kSceneRequest = 3800374702;
// add rcx, 0x229F58: the lock (2.50: lea rdx, [rcx+0x229F58] at +0x16).
constexpr std::size_t kSceneLockAt = 0x1B;
constexpr std::array<std::uint8_t, 7> kSceneLock{0x48, 0x81, 0xC1, 0x58, 0x9F, 0x22, 0x00};
// mov eax, [rbp+0x229F5C]; test eax, eax; je: the phase (2.50: rdi, je +0x10).
constexpr std::size_t kScenePhaseAt = 0x2A;
constexpr std::array<std::uint8_t, 10> kScenePhase{0x8B, 0x85, 0x5C, 0x9F, 0x22,
                                                   0x00, 0x85, 0xC0, 0x74, 0x11};
constexpr std::size_t kScenePhaseFlag = 0x229F5C;
constexpr std::size_t kEntitySceneRef = 0xB8;
constexpr std::size_t kEntityRequest = 0x68;
std::atomic_bool g_gateOn{false};
std::atomic<std::uint64_t> g_gateWaited{0};

// An entity the population system spawned (a parked car, a crowd car, its
// driver) has a stub that keeps a raw pointer to it: disposed behind that
// system's back, the stub's next pooling update read the freed entity
// (2026-11-23, +0x61DDD7, the fifth arrival: §13.157). It goes through that
// system instead: the stub system's FindStub (slot +0x1D0, hash 2978355632,
// 0x141C0BB40 on 2.51; 2.50: 0x140219D60, then compared by its offset) and
// the population system's RemoveEntity (slot +0x1F8, hash 46405381, a jump
// stub to 0x142789100 on 2.51; the vendored SDK header is a slot short,
// §13.101), which despawns it and lets its stub go.
constexpr std::size_t kFindStubSlot = 0x1D0;
constexpr std::uint32_t kFindStub = 2978355632;
constexpr std::size_t kRemoveEntitySlot = 0x1F8;
constexpr std::uint32_t kRemoveEntity = 46405381;
// A stub's state (+0x30) and its class there (+0xB8): `<PARKED_CROWD>` for
// a car the crowd parked, as IsVehicleParked reads it (0x14261E170 on 2.51,
// checked by `crowd agents`, crowd.cpp); a crowd manager writes its own name
// there for each of its agents (0x1427BBA80: `<CROWD_VEHICLE>`,
// `<CROWD_PEDESTRIAN>`; vehicles.md §13.345).
constexpr std::size_t kStubState = 0x30;
constexpr std::size_t kStubClass = 0xB8;
// RemoveEntity's start on 2.51: its prologue, then the stub system it asks.
constexpr std::array<std::uint8_t, 0x2B> kRemoveStart{
    0x4C, 0x89, 0x44, 0x24, 0x18,             // mov [rsp+0x18], r8
    0x89, 0x54, 0x24, 0x10,                   // mov [rsp+0x10], edx
    0x55, 0x53, 0x56, 0x57,                   // push rbp, rbx, rsi, rdi
    0x41, 0x54, 0x41, 0x56, 0x41, 0x57,       // push r12, r14, r15
    0x48, 0x8D, 0x6C, 0x24, 0xD9,             // lea rbp, [rsp-0x27]
    0x48, 0x81, 0xEC, 0xC0, 0x00, 0x00, 0x00, // sub rsp, 0xC0
    0x4C, 0x8B, 0xF1,                         // mov r14, rcx
    0x8B, 0xF2,                               // mov esi, edx
    0x48, 0x8B, 0x89, 0xC0, 0x1F, 0x00, 0x00, // mov rcx, [rcx+0x1FC0]
};
// FindStub's start on 2.51 (its map inlined since 2.50): cmp dword
// [rcx+0x80], 0; mov r8, rdx; je.
constexpr std::array<std::uint8_t, 12> kFindStart{0x83, 0xB9, 0x80, 0x00, 0x00, 0x00,
                                                  0x00, 0x4C, 0x8B, 0xC2, 0x74, 0x41};
using FindStubFn = void *(*)(void *, std::uint64_t);
using RemoveEntityFn = void (*)(void *, std::uint32_t, std::uint64_t);
// 0 not checked yet, 1 on, 2 off (its reason logged once).
std::atomic<int> g_stubPath{0};
std::uintptr_t g_removeEntity = 0;
std::atomic<std::uint64_t> g_stubRemoved{0};

void *GameSystem(const char *name) {
  auto *engine = RED4ext::CGameEngine::Get();
  auto *type = RED4ext::CRTTISystem::Get()->GetClass(name);
  if (!engine || !engine->framework || !engine->framework->gameInstance || !type)
    return nullptr;
  return engine->framework->gameInstance->GetSystem(type);
}

std::uintptr_t Slot(void *object, std::size_t slot) {
  return (*reinterpret_cast<const std::uintptr_t *const *>(object))[slot / sizeof(void *)];
}

// Skips are said at most once per kReportFrames frames (game thread).
constexpr std::uint32_t kReportFrames = 600;

using Notify = void (*)(void *, std::uint16_t);
Notify g_notifyOriginal = nullptr;
void *g_notifyTarget = nullptr;
// Set by the first frame's check (the class's size): until then the detour
// only calls the engine.
std::atomic_bool g_notifyArmed{false};
std::atomic<std::uint64_t> g_notifySkipped{0};

// On engine job threads, for every dismemberment component of an entity
// whose mask changes: one read, one count. No lock, no allocation, no log.
// alone: guards: a notification that would read through null is left out.
void NotifyDetour(void *self, std::uint16_t mask) {
  if (g_notifyArmed.load(std::memory_order_relaxed) &&
      !*reinterpret_cast<void *const *>(reinterpret_cast<const std::uint8_t *>(self) +
                                        kDismembermentData)) {
    g_notifySkipped.fetch_add(1, std::memory_order_relaxed);
    return;
  }
  g_notifyOriginal(self, mask);
}

// AITargetTrackerComponent's answer to its own entity's death or defeat
// (0x141FCD050 on 2.51 behind the jump 0x141FCD140 both events call;
// 0x14039EAC0 on 2.50; stealth.md §13.527): its threats cleared, its place in
// the tracker manager given back, its count of the trackers that hold its
// entity as hostile zeroed (+0x200), and the byte every one of its functions
// asks first (+0x1FC) off, which only its initialization sets again. V's
// "started" and "stopped being tracked as hostile" come from that count alone.
constexpr std::uint32_t kTrackerEnd = 4134343353;
constexpr std::size_t kTrackerEntity = 0x120;
// Its start, up to its first call: the component's lock (+0x230) taken.
constexpr std::array<std::uint8_t, 0x22> kTrackerEndStart{
    0x48, 0x89, 0x5C, 0x24, 0x08,             // mov [rsp+8], rbx
    0x48, 0x89, 0x74, 0x24, 0x10,             // mov [rsp+0x10], rsi
    0x48, 0x89, 0x7C, 0x24, 0x18,             // mov [rsp+0x18], rdi
    0x41, 0x56,                               // push r14
    0x48, 0x83, 0xEC, 0x70,                   // sub rsp, 0x70
    0x48, 0x8D, 0x99, 0x30, 0x02, 0x00, 0x00, // lea rbx, [rcx+0x230]
    0x48, 0x8B, 0xF9,                         // mov rdi, rcx
    0x48, 0x8B, 0xCB,                         // mov rcx, rbx
};
// The entity's id (+0x120) read, and the two stores.
constexpr std::size_t kTrackerEndIdAt = 0x30;
constexpr std::array<std::uint8_t, 7> kTrackerEndId{0x48, 0x8B, 0x97, 0x20, 0x01, 0x00, 0x00};
constexpr std::size_t kTrackerEndStoresAt = 0xC1;
constexpr std::array<std::uint8_t, 18> kTrackerEndStores{
    0x40, 0x88, 0xB7, 0xFC, 0x01, 0x00, 0x00, // mov [rdi+0x1FC], sil
    0x4C, 0x8D, 0x5C, 0x24, 0x70,             // lea r11, [rsp+0x70]
    0x89, 0xB7, 0x00, 0x02, 0x00, 0x00,       // mov [rdi+0x200], esi
};
using TrackerEnd = void (*)(void *);
TrackerEnd g_trackerEndOriginal = nullptr;
void *g_trackerEndTarget = nullptr;
// Our V's entity id while its count is kept (a session), else 0.
std::atomic<std::uint64_t> g_countedV{0};
std::atomic<std::uint64_t> g_countsKept{0};

// Where an entity's events are handled, any thread: one read, one count.
// alone: nothing: the id is 0 without a session, every tracker ends as the engine has it.
void TrackerEndDetour(void *tracker) {
  if (const auto ours = g_countedV.load(std::memory_order_relaxed)) {
    std::uint64_t entity = 0;
    std::memcpy(&entity, reinterpret_cast<const std::uint8_t *>(tracker) + kTrackerEntity,
                sizeof entity);
    if (entity == ours) {
      g_countsKept.fetch_add(1, std::memory_order_relaxed);
      return;
    }
  }
  g_trackerEndOriginal(tracker);
}

// gameEffectObjectFilter_PlayerIgnoreFriendlyAndAlive (research
// engine/combat.md §13.562): in the effects of V's guns and most of its
// blows, it drops from what was struck every living friend of V, before any
// hit is made: a partner's body among them. What it asks of each target
// (0x141E4E620 on 2.51, called at its two places alone: 0x1402D4DF4 on 2.50)
// is `bool (asked, target)`, true to drop: false at once for the one
// character record the filter names (+0x40: Silverhand), else whether the
// target is friendly and alive. `asked` holds the filter, V and the stat
// pools; of the filter it reads +0x40 alone (its whole code compared). So a
// target it drops is asked about again, naming each record a partner's body
// has: false then says it is one.
constexpr std::uint32_t kIgnoreFriend = 2574981144;
constexpr std::size_t kIgnoreFriendSize = 0x2BC;
constexpr std::uint64_t kIgnoreFriendDigest = 0x70bcc879391d134full;
constexpr std::size_t kFilterRecord = 0x40;
constexpr std::size_t kFilterSize = 0x48;
struct FriendAsked {
  const void *filter;
  void *player, *playerCount;
  void *pools, *poolsCount;
};
using IgnoreFriend = bool (*)(const FriendAsked *, void *);
IgnoreFriend g_ignoreFriendOriginal = nullptr;
void *g_ignoreFriendTarget = nullptr;
std::atomic<std::uint64_t> g_partnersKept{0};
// The records of a player's body here (tweaks/tandem/puppet.tweak).
constexpr std::array kPartnerRecords{"Character.TandemPuppetWa", "Character.TandemPuppetMa",
                                     "Character.TandemPuppetWaPlain",
                                     "Character.TandemPuppetMaPlain", "Character.TandemJohnny"};
struct alignas(8) NamedFilter {
  std::array<std::uint8_t, kFilterSize> bytes{};
};
std::array<NamedFilter, kPartnerRecords.size()> g_partnerFilters{};

// On engine job threads, for each living friend V's own attack struck: the
// engine's own reads again, one count. No lock, no allocation, no log.
// alone: nothing: only another V's body has these records.
bool IgnoreFriendDetour(const FriendAsked *asked, void *target) {
  if (!g_ignoreFriendOriginal(asked, target))
    return false;
  if (!combat::FriendlyFire(Combat::Get().Rules()))
    return true;
  auto named = *asked;
  for (const auto &filter : g_partnerFilters) {
    named.filter = filter.bytes.data();
    if (!g_ignoreFriendOriginal(&named, target)) {
      g_partnersKept.fetch_add(1, std::memory_order_relaxed);
      return false;
    }
  }
  return true;
}

template <std::size_t N>
bool Matches(const char *guard, const char *what, std::uintptr_t at,
             const std::array<std::uint8_t, N> &expected) {
  if (std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0)
    return true;
  std::string seen;
  for (std::size_t i = 0; i < N; ++i)
    seen += std::format("{:02x}", reinterpret_cast<const std::uint8_t *>(at)[i]);
  log::Error("{}: {} differs from 2.51 (exe+0x{:X}: {})", guard, what,
             at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)), seen);
  return false;
}

// The same without a word in the log (a check apart from a guard's own).
template <std::size_t N>
bool Same(const char *, std::uintptr_t at, const std::array<std::uint8_t, N> &expected) {
  return std::memcmp(reinterpret_cast<const void *>(at), expected.data(), N) == 0;
}

// A stretch of code as measured, by its FNV-1a 64.
bool DigestIs(const char *guard, const char *what, std::uintptr_t at, std::size_t size,
              std::uint64_t expected) {
  std::uint64_t h = 0xCBF29CE484222325ull;
  for (std::size_t i = 0; i < size; ++i)
    h = (h ^ reinterpret_cast<const std::uint8_t *>(at)[i]) * 0x100000001B3ull;
  if (h == expected)
    return true;
  log::Error("{}: {} differs from 2.51 (exe+0x{:X}, digest {:016x})", guard, what,
             at - reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)), h);
  return false;
}

// The function behind a jump stub (a lone jmp rel32: 2.51 puts some
// address-library entries on one); 0 stays 0.
std::uintptr_t Follow(std::uintptr_t entry) { return CodeOf(entry); }

// Where the call (E8 rel32) at `at` lands.
std::uintptr_t CallTarget(std::uintptr_t at) {
  std::int32_t rel = 0;
  std::memcpy(&rel, reinterpret_cast<const void *>(at + 1), sizeof rel);
  return at + 5 + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel));
}

// Proton's ntdll is Wine's, which exports its version.
const char *WineVersion() {
  using GetVersion = const char *(__cdecl *)();
  auto *ntdll = GetModuleHandleW(L"ntdll.dll");
  auto get =
      ntdll ? reinterpret_cast<GetVersion>(GetProcAddress(ntdll, "wine_get_version")) : nullptr;
  if (!get)
    return nullptr;
  const char *version = get();
  return version ? version : "?";
}
} // namespace

std::string InstallCrashGuards(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kTransformGuard;
  const char *wine = WineVersion();
  if (!wine) {
    FeatureNotAsked(f, "not Wine");
    return "off (not Wine)";
  }
  const auto update = Follow(FindAddress(f, "the transform update", kTransformUpdate));
  const auto job = Follow(FindAddress(f, "the transform job", kTransformJob));
  if (!update || !job)
    return "off (not found)";
  // Every check, so the log names each difference at once.
  constexpr const char *guard = "transform guard";
  bool ok = Matches(guard, "the update's start", update, kUpdateStart);
  ok = Matches(guard, "the job's handle", job + kZeroAt, kZero) && ok;
  ok = Matches(guard, "the job's call", job + kCallAt, kCall) && ok;
  if (ok) {
    std::int32_t rel = 0;
    std::memcpy(&rel, reinterpret_cast<const void *>(job + kCallAt + kCall.size()), sizeof rel);
    const auto next = job + kCallAt + kCall.size() + sizeof rel;
    if (next + static_cast<std::uintptr_t>(static_cast<std::intptr_t>(rel)) != update) {
      log::Error("transform guard: the job's call goes elsewhere than the update");
      ok = false;
    }
  }
  if (!ok) {
    FeatureOff(f, "the transform update or its job differ from 2.51");
    return "off (code differs from 2.51)";
  }
  g_target = reinterpret_cast<void *>(update);
  if (!sdk->hooking->Attach(handle, g_target, reinterpret_cast<void *>(&Detour),
                            reinterpret_cast<void **>(&g_original))) {
    FeatureOff(f, "could not hook the transform update");
    g_target = nullptr;
    return "off (hook refused)";
  }
  FeatureOn(f);
  log::Info("transform guard: on (Wine {}): an expired entity's transform update is skipped", wine);
  return "on";
}

std::string InstallDismembermentGuard(const RED4ext::v1::Sdk *sdk,
                                      RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kDismembermentGuard;
  const auto notify = Follow(
      FindAddress(f, "the dismemberment component's mask notification", kDismembermentNotify));
  if (!notify)
    return "off (not found)";
  // Another game version, another patch or another mod's hook on it: off,
  // rather than a hook on something else.
  if (!Matches("dismemberment guard", "the notification's start", notify, kNotifyStart)) {
    FeatureOff(f, "the dismemberment component's mask notification differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_notifyTarget = reinterpret_cast<void *>(notify);
  if (!sdk->hooking->Attach(handle, g_notifyTarget, reinterpret_cast<void *>(&NotifyDetour),
                            reinterpret_cast<void **>(&g_notifyOriginal))) {
    FeatureOff(f, "could not hook the dismemberment component's mask notification");
    g_notifyTarget = nullptr;
    return "off (hook refused)";
  }
  return "hooked (armed by the first frame's check)";
}

std::string InstallSlideGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kSlideGuard;
  const auto set = Follow(FindAddress(f, "the slide controller's reference", kSlideSet));
  const auto base = Follow(FindAddress(f, "the slide controller's base", kSlideBase));
  const auto cast = Follow(FindAddress(f, "the gamePuppet cast", kPuppetCast));
  if (!set || !base || !cast)
    return "off (not found)";
  bool ok = Matches("slide guard", "the slide controller's reference", set, kSlideStart);
  ok = Matches("slide guard", "the slide controller's base", base, kSlideBaseCode) && ok;
  if (ok && Follow(CallTarget(set + kSlideCastCall)) != cast) {
    log::Error("slide guard: the slide controller's cast goes elsewhere than 2.51's");
    ok = false;
  }
  if (!ok) {
    FeatureOff(f, "the slide controller's reference differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_slideBase = reinterpret_cast<SlideSet>(base);
  g_slideTarget = reinterpret_cast<void *>(set);
  if (!sdk->hooking->Attach(handle, g_slideTarget, reinterpret_cast<void *>(&SlideDetour),
                            reinterpret_cast<void **>(&g_slideOriginal))) {
    FeatureOff(f, "could not hook the slide controller's reference");
    g_slideTarget = nullptr;
    return "off (hook refused)";
  }
  return "hooked (armed by the first frame's check)";
}

void CheckSlideGuard() {
  if (!g_slideTarget)
    return;
  const auto *puppet = RED4ext::CRTTISystem::Get()->GetClass("gamePuppet");
  if (!puppet) {
    FeatureOff(feature::kSlideGuard, "no gamePuppet class");
    return; // the detour stays a pass-through
  }
  g_puppetClass.store(puppet, std::memory_order_relaxed);
  FeatureOn(feature::kSlideGuard);
  log::Info("slide guard: on: a slide whose reference entity is not a puppet is not asked "
            "whether it is the local player");
}

std::string InstallVehicleTeleportGuard(const RED4ext::v1::Sdk *sdk,
                                        RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kVehicleTeleportGuard;
  const auto teleport = Follow(FindAddress(f, "the vehicle's teleport", kVehicleTeleport));
  const auto setter =
      Follow(FindAddress(f, "the vehicle's physics state setter", kPhysicsStateSetter));
  if (!teleport || !setter)
    return "off (not found)";
  constexpr const char *guard = "vehicle teleport guard";
  bool ok = Matches(guard, "the teleport's start", teleport, kTeleportStart);
  ok = Matches(guard, "the setter's state", setter + kSetterStateAt, kSetterState) && ok;
  ok = Matches(guard, "the setter's physics object", setter + kSetterPhysicsAt, kSetterPhysics) &&
       ok;
  ok = Matches(guard, "the setter's read of +0x68", setter + kSetterPartAt, kSetterPart) && ok;
  const auto lands = [&](std::size_t at) { return Follow(CallTarget(teleport + at)); };
  if (ok && (lands(kTeleportWakeCall) != setter || lands(kTeleportStillCall) != setter)) {
    log::Error("vehicle teleport guard: the teleport's calls go elsewhere than the setter");
    ok = false;
  }
  if (!ok) {
    FeatureOff(f, "the vehicle's teleport or its physics state setter differ from 2.51");
    return "off (code differs from 2.51)";
  }
  // The wide guard: the teleport's reads after the setter, in itself and in
  // its two callees (their hashes asked for without turning the guard off).
  const auto place = Follow(Resolve(kTeleportPlace));
  const auto body = Follow(Resolve(kPlaceBody));
  bool wide = place && body;
  wide = wide && Same("the teleport's reset of the rigid body", teleport + kTeleportResetAt,
                      kTeleportReset);
  wide = wide && Same("the transform into +0x5F0", place + kPlaceTransformAt, kPlaceTransform);
  wide = wide && Same("the physics object's test", place + kPlacePhysicsAt, kPlacePhysics);
  wide = wide && Same("the object's vehicle", body + kBodyVehicleAt, kBodyVehicle);
  wide = wide && Same("that vehicle's rigid body", body + kBodyRigidAt, kBodyRigid);
  if (wide && Follow(CallTarget(teleport + kTeleportPlaceCall)) != place)
    wide = false;
  if (wide && Follow(CallTarget(place + kPlaceBodyCall)) != body)
    wide = false;
  g_teleportWide.store(wide, std::memory_order_relaxed);
  if (!wide)
    log::Error("vehicle teleport guard: the teleport's reads after the setter differ from 2.51: "
               "only the setter's are guarded");
  g_teleportTarget = reinterpret_cast<void *>(teleport);
  if (!sdk->hooking->Attach(handle, g_teleportTarget, reinterpret_cast<void *>(&TeleportDetour),
                            reinterpret_cast<void **>(&g_teleportOriginal))) {
    FeatureOff(f, "could not hook the vehicle's teleport");
    g_teleportTarget = nullptr;
    return "off (hook refused)";
  }
  return wide ? "hooked (armed by the first frame's check)"
              : "hooked, the setter's reads only (armed by the first frame's check)";
}

void CheckVehicleTeleportGuard() {
  // Off already, with its reason (the hash, the bytes, the hook).
  if (!g_teleportTarget)
    return;
  if (!ClassSizeIs(feature::kVehicleTeleportGuard, kVehicleClass, kVehicleSize))
    return; // the detour stays a pass-through
  g_teleportArmed.store(true, std::memory_order_relaxed);
  FeatureOn(feature::kVehicleTeleportGuard);
  log::Info("vehicle teleport guard: on: a vehicle's teleport is skipped while its physics object "
            "lacks +0x68{}",
            g_teleportWide.load(std::memory_order_relaxed)
                ? ", or its rigid body, its +0x5F0 or its physics object's vehicle are missing"
                : "");
}

std::string InstallVehicleCameraGuard(const RED4ext::v1::Sdk *sdk,
                                      RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kVehicleCameraGuard;
  const auto place = Follow(FindAddress(f, "V's vehicle camera's placing", kCameraPlace));
  if (!place)
    return "off (not found)";
  if (!Matches("vehicle camera guard", "its start", place, kCameraPlaceStart)) {
    FeatureOff(f, "V's vehicle camera's placing differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_cameraTarget = reinterpret_cast<void *>(place);
  if (!sdk->hooking->Attach(handle, g_cameraTarget, reinterpret_cast<void *>(&CameraPlaceDetour),
                            reinterpret_cast<void **>(&g_cameraOriginal))) {
    FeatureOff(f, "could not hook V's vehicle camera's placing");
    g_cameraTarget = nullptr;
    return "off (hook refused)";
  }
  FeatureOn(f);
  return "on";
}

std::string InstallRootOwnerGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kRootOwnerGuard;
  const auto mark = Follow(FindAddress(f, "an entity's transform mark", kMarkTransform));
  if (!mark)
    return "off (not found)";
  constexpr const char *guard = "root owner guard";
  bool ok = Matches(guard, "the mark's start", mark, kMarkStart);
  ok = Matches(guard, "the mark's read of the root", mark + kMarkRootAt, kMarkRoot) && ok;
  ok = Matches(guard, "the mark's read of its owner", mark + kMarkOwnerAt, kMarkOwner) && ok;
  if (!ok) {
    FeatureOff(f, "an entity's transform mark differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_markTarget = reinterpret_cast<void *>(mark);
  if (!sdk->hooking->Attach(handle, g_markTarget, reinterpret_cast<void *>(&MarkTransformDetour),
                            reinterpret_cast<void **>(&g_markOriginal))) {
    FeatureOff(f, "could not hook an entity's transform mark");
    g_markTarget = nullptr;
    return "off (hook refused)";
  }
  FeatureOn(f);
  return "on";
}

std::string InstallTargetingGuard(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kTargetingGuard;
  const auto control =
      Follow(FindAddress(f, "the targeting system's player control", kTargetingControl));
  const auto attach =
      Follow(FindAddress(f, "the targeting system's world attach", kTargetingAttach));
  const auto setter = Follow(FindAddress(f, "the targeting helper's player setter", kHelperPlayer));
  if (!control || !attach || !setter)
    return "off (not found)";
  constexpr const char *guard = "targeting guard";
  bool ok = DigestIs(guard, "the control", control, kControlSize, kControlDigest);
  ok = Matches(guard, "the control's read of the helper", control + kControlHelperAt,
               kControlHelper) &&
       ok;
  for (const auto at : kControlSetterCalls) {
    ok = Matches(guard, "the control's call of the helper's setter", control + at,
                 kControlSetterCall) &&
         ok;
    if (ok && Follow(CallTarget(control + at + 3)) != setter) {
      log::Error("targeting guard: the control's call goes elsewhere than the helper's setter");
      ok = false;
    }
  }
  ok = Matches(guard, "the attach's start", attach, kAttachStart) && ok;
  if (!ok) {
    FeatureOff(f, "the targeting system's control or world attach differ from 2.51");
    return "off (code differs from 2.51)";
  }
  g_controlTarget = reinterpret_cast<void *>(control);
  if (!sdk->hooking->Attach(handle, g_controlTarget,
                            reinterpret_cast<void *>(&TargetingControlDetour),
                            reinterpret_cast<void **>(&g_controlOriginal))) {
    FeatureOff(f, "could not hook the targeting system's player control");
    g_controlTarget = nullptr;
    return "off (hook refused)";
  }
  g_attachTarget = reinterpret_cast<void *>(attach);
  if (!sdk->hooking->Attach(handle, g_attachTarget,
                            reinterpret_cast<void *>(&TargetingAttachDetour),
                            reinterpret_cast<void **>(&g_attachOriginal))) {
    // Both or neither: a control kept for an attach not hooked would be lost.
    sdk->hooking->Detach(handle, g_controlTarget);
    g_controlTarget = nullptr;
    g_attachTarget = nullptr;
    FeatureOff(f, "could not hook the targeting system's world attach");
    return "off (hook refused)";
  }
  FeatureOn(f);
  log::Info("targeting guard: on: the player's control reaching the targeting system before its "
            "world attach is made after it");
  return "on";
}

std::string InstallHunterCount(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kHunterCount;
  const auto end = Follow(FindAddress(f, "the target tracker's end at a death", kTrackerEnd));
  if (!end)
    return "off (not found)";
  constexpr const char *guard = "hunter count";
  bool ok = Matches(guard, "its start", end, kTrackerEndStart);
  ok = Matches(guard, "its entity's id", end + kTrackerEndIdAt, kTrackerEndId) && ok;
  ok = Matches(guard, "its stores", end + kTrackerEndStoresAt, kTrackerEndStores) && ok;
  if (!ok) {
    FeatureOff(f, "the target tracker's end at a death differs from 2.51");
    return "off (code differs from 2.51)";
  }
  g_trackerEndTarget = reinterpret_cast<void *>(end);
  if (!sdk->hooking->Attach(handle, g_trackerEndTarget, reinterpret_cast<void *>(&TrackerEndDetour),
                            reinterpret_cast<void **>(&g_trackerEndOriginal))) {
    FeatureOff(f, "could not hook the target tracker's end at a death");
    g_trackerEndTarget = nullptr;
    return "off (hook refused)";
  }
  FeatureOn(f);
  return "on (a pass-through without a session)";
}

std::string InstallPartnerHits(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  const auto f = feature::kPartnerHits;
  const auto ask = Follow(FindAddress(f, "what leaves a friend out of V's hits", kIgnoreFriend));
  if (!ask)
    return "off (not found)";
  if (!DigestIs("partner hits", "what leaves a friend out of V's hits", ask, kIgnoreFriendSize,
                kIgnoreFriendDigest)) {
    FeatureOff(f, "what leaves a friend out of V's hits differs from 2.51");
    return "off (code differs from 2.51)";
  }
  for (std::size_t i = 0; i < kPartnerRecords.size(); ++i) {
    const std::uint64_t record = RED4ext::TweakDBID(kPartnerRecords[i]).value;
    std::memcpy(g_partnerFilters[i].bytes.data() + kFilterRecord, &record, sizeof record);
  }
  g_ignoreFriendTarget = reinterpret_cast<void *>(ask);
  if (!sdk->hooking->Attach(handle, g_ignoreFriendTarget,
                            reinterpret_cast<void *>(&IgnoreFriendDetour),
                            reinterpret_cast<void **>(&g_ignoreFriendOriginal))) {
    FeatureOff(f, "could not hook what leaves a friend out of V's hits");
    g_ignoreFriendTarget = nullptr;
    return "off (hook refused)";
  }
  FeatureOn(f);
  return "on (a pass-through without a partner's body)";
}

bool KeepHunterCount(std::uint64_t entity) {
  if (!FeatureIsOn(feature::kHunterCount))
    return false;
  g_countedV.store(entity, std::memory_order_relaxed);
  return entity != 0;
}

void CheckDisposeGate() {
  const auto f = feature::kDisposeGate;
  const auto request = Follow(FindAddress(f, "the entity scene's request", kSceneRequest));
  if (!request)
    return;
  bool ok = Matches("dispose gate", "the scene request's lock", request + kSceneLockAt, kSceneLock);
  ok = Matches("dispose gate", "the scene request's phase test", request + kScenePhaseAt,
               kScenePhase) &&
       ok;
  // The entity's fields the gate and the stub path read (+0x48, +0x68,
  // +0xB8, +0x156): entEntity as measured on 2.51 (as on 2.50).
  ok = ClassSizeIs(f, "entEntity", 0x160) && ok;
  if (!ok) {
    FeatureOff(f, "the entity scene's request or entEntity differ from 2.51");
    return;
  }
  g_gateOn.store(true, std::memory_order_relaxed);
  FeatureOn(f);
  log::Info("dispose gate: on: no entity is disposed of while the scene detaches");
}

// The game thread: whether the entity has a stub, and if so its removal by
// the population system. 0: no stub (the caller disposes of it); 1: removed;
// 2: it has one and cannot be removed now (the path off, or its id wider
// than the population system's): left alone.
// The stub path (FindStub, RemoveEntity), checked once whichever thread asks
// first: on, or off with its reason.
static bool StubPathOn(void *stubs, void *population) {
  static std::once_flag s_checked;
  std::call_once(s_checked, [&] {
    const auto f = feature::kDisposeGate;
    // The library's address is a jump to the function (`jmp rel32`).
    const auto entry = FindAddress(f, "the population system's RemoveEntity", kRemoveEntity);
    g_removeEntity = Follow(entry);
    const auto findEntry = FindAddress(f, "the stub system's FindStub", kFindStub);
    const auto findStub = Follow(findEntry);
    bool ok = g_removeEntity != 0 && findStub != 0;
    ok = ok && ClassSizeIs(f, "entEntity", 0x160); // its id at +0x48
    ok = ok && Matches("dispose gate", "RemoveEntity's start", g_removeEntity, kRemoveStart);
    ok = ok && Matches("dispose gate", "FindStub's start", findStub, kFindStart);
    const auto slot = ok ? Slot(population, kRemoveEntitySlot) : 0;
    const auto findSlot = ok ? Slot(stubs, kFindStubSlot) : 0;
    if (ok && ((findSlot != findStub && findSlot != findEntry) ||
               (slot != g_removeEntity && slot != entry))) {
      log::Error("dispose gate: the stub or population system's slots differ from 2.51");
      ok = false;
    }
    if (!ok)
      FeatureOff(f, "the stub and population systems differ from 2.51: their entities are left");
    g_stubPath.store(ok ? 1 : 2, std::memory_order_release);
  });
  return g_stubPath.load(std::memory_order_acquire) == 1;
}

int RemoveIfStubbed(void *entity, bool mayRemove) {
  if (!entity)
    return 2;
  auto *stubs = GameSystem("gameIEntityStubSystem");
  auto *population = GameSystem("gameIPopulationSystem");
  if (!stubs || !population)
    return 2;
  if (!StubPathOn(stubs, population))
    return 2; // nothing we can tell: never disposed behind its back
  const auto id = *reinterpret_cast<const std::uint64_t *>(
      static_cast<const std::uint8_t *>(entity) + kEntityId);
  const auto find = reinterpret_cast<FindStubFn>(Slot(stubs, kFindStubSlot));
  if (!find(stubs, id))
    return 0;
  // RemoveEntity looks its stub up by 32 bits and reads it unchecked. It only
  // despawns: a crowd manager that has the entity as its agent keeps its stub
  // and the stub its raw pointer (vehicles.md §13.192): the caller asked.
  if (!mayRemove || id > 0xFFFFFFFFull || !find(stubs, id & 0xFFFFFFFFull))
    return 2;
  reinterpret_cast<RemoveEntityFn>(g_removeEntity)(population, static_cast<std::uint32_t>(id), 0);
  g_stubRemoved.fetch_add(1, std::memory_order_relaxed);
  return 1;
}

std::uint64_t StubClassOf(void *entity) {
  if (!entity)
    return 0;
  auto *stubs = GameSystem("gameIEntityStubSystem");
  auto *population = GameSystem("gameIPopulationSystem");
  if (!stubs || !population || !StubPathOn(stubs, population))
    return 0;
  const auto id = *reinterpret_cast<const std::uint64_t *>(
      static_cast<const std::uint8_t *>(entity) + kEntityId);
  const auto *stub = static_cast<const std::uint8_t *>(
      reinterpret_cast<FindStubFn>(Slot(stubs, kFindStubSlot))(stubs, id));
  const auto *state =
      stub ? *reinterpret_cast<const std::uint8_t *const *>(stub + kStubState) : nullptr;
  return state ? *reinterpret_cast<const std::uint64_t *>(state + kStubClass) : 0;
}

bool DisposeAllowed(void *entity, bool attachedOnly) {
  if (!entity)
    return false;
  if (!g_gateOn.load(std::memory_order_relaxed))
    return true;
  const auto *bytes = static_cast<const std::uint8_t *>(entity);
  const auto *ref = *reinterpret_cast<const std::uint8_t *const *>(bytes + kEntitySceneRef);
  const auto *scene = ref ? *reinterpret_cast<const std::uint8_t *const *>(ref) : nullptr;
  const bool busy = !scene ||
                    *reinterpret_cast<const std::uint32_t *>(scene + kScenePhaseFlag) != 0 ||
                    (attachedOnly && bytes[kEntityStatus] != kAttached) ||
                    (*reinterpret_cast<const std::uint32_t *>(bytes + kEntityRequest) & 0xF) != 0;
  if (busy)
    g_gateWaited.fetch_add(1, std::memory_order_relaxed);
  return !busy;
}

bool SceneDetaching(void *entity) {
  if (!entity || !g_gateOn.load(std::memory_order_relaxed))
    return false;
  const auto *bytes = static_cast<const std::uint8_t *>(entity);
  const auto *ref = *reinterpret_cast<const std::uint8_t *const *>(bytes + kEntitySceneRef);
  const auto *scene = ref ? *reinterpret_cast<const std::uint8_t *const *>(ref) : nullptr;
  return scene && *reinterpret_cast<const std::uint32_t *>(scene + kScenePhaseFlag) != 0;
}

bool DisposeGateOn() { return g_gateOn.load(std::memory_order_relaxed); }

bool EntityDetached(void *entity) {
  if (!entity || !g_gateOn.load(std::memory_order_relaxed))
    return false;
  return static_cast<const std::uint8_t *>(entity)[kEntityStatus] != kAttached;
}

void CheckDismembermentGuard() {
  // Off already, with its reason (the hash, the bytes, the hook).
  if (!g_notifyTarget)
    return;
  if (!ClassSizeIs(feature::kDismembermentGuard, kDismembermentClass, kDismembermentSize))
    return; // the detour stays a pass-through
  g_notifyArmed.store(true, std::memory_order_relaxed);
  FeatureOn(feature::kDismembermentGuard);
  log::Info("dismemberment guard: on: a detached dismemberment component's mask notification "
            "is skipped");
}

void ReportCrashGuards() {
  static std::uint64_t s_said = 0;
  static std::uint32_t s_frames = kReportFrames;
  if (s_frames < kReportFrames)
    ++s_frames;
  static std::uint64_t s_slideSaid = 0;
  static std::uint64_t s_gateSaid = 0;
  const auto waited = g_gateWaited.load(std::memory_order_relaxed);
  if (waited != s_gateSaid && s_frames >= kReportFrames) {
    // The window starts again: without it, a gate putting off one disposal
    // a frame was said every frame (30 lines a second, regr 2026-12-01).
    s_frames = 0;
    s_gateSaid = waited;
    log::Info(
        "dispose gate: {} disposals put off (the scene detaching, or the entity not attached), "
        "{} removed by the population system",
        waited, g_stubRemoved.load(std::memory_order_relaxed));
  }
  // Rare (a spawn before the attach, at a load): said when it changed.
  static std::uint64_t s_keptSaid = 0, s_madeSaid = 0, s_lostSaid = 0;
  const auto kept = g_controlsKept.load(std::memory_order_relaxed);
  const auto made = g_controlsMade.load(std::memory_order_relaxed);
  const auto lost = g_controlsLost.load(std::memory_order_relaxed);
  if (kept != s_keptSaid || made != s_madeSaid || lost != s_lostSaid) {
    s_keptSaid = kept;
    s_madeSaid = made;
    s_lostSaid = lost;
    log::Warn("targeting guard: {} player controls kept for the targeting system's world attach, "
              "{} made after it, {} lost (no slot left)",
              kept, made, lost);
  }
  static std::uint64_t s_cameraSaid = 0;
  if (const auto cameras = g_cameraSkipped.load(std::memory_order_relaxed);
      cameras != s_cameraSaid) {
    s_cameraSaid = cameras;
    log::Warn(
        "vehicle camera guard: V's vehicle state changed with no vehicle under it, {} so far: "
        "its camera left as it is",
        cameras);
  }
  // (Said at the first, then as the count doubles: one entity may be marked
  // every frame.)
  static std::uint64_t s_marksSaid = 0;
  if (const auto marks = g_marksSkipped.load(std::memory_order_relaxed);
      marks && marks >= s_marksSaid * 2) {
    s_marksSaid = marks;
    log::Warn("root owner guard: {} transform marks of an entity whose root has no owner skipped "
              "so far; the last: entity {:#x}, {} components, its root's class at exe+{:#x}",
              marks, g_markEntity.load(std::memory_order_relaxed),
              g_markComponents.load(std::memory_order_relaxed),
              g_markRootClass.load(std::memory_order_relaxed) -
                  reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr)));
  }
  static std::uint64_t s_countSaid = 0;
  if (const auto counts = g_countsKept.load(std::memory_order_relaxed); counts != s_countSaid) {
    s_countSaid = counts;
    log::Info("hunter count: our V went down and still counts who hunts it, {} so far", counts);
  }
  // (Said at the first, then as the count doubles: an automatic gun's every
  // round is one.)
  static std::uint64_t s_partnersSaid = 0;
  if (const auto found = g_partnersKept.load(std::memory_order_relaxed);
      found && found >= s_partnersSaid * 2) {
    s_partnersSaid = found;
    log::Info("partner hits: our V's own fire or blow found a partner's body, {} so far", found);
  }
  static std::uint64_t s_teleportSaid = 0;
  const auto n = g_notifySkipped.load(std::memory_order_relaxed);
  const auto slides = g_slideSkipped.load(std::memory_order_relaxed);
  const auto teleports = g_teleportSkipped.load(std::memory_order_relaxed);
  if ((n == s_said && slides == s_slideSaid && teleports == s_teleportSaid) ||
      s_frames < kReportFrames)
    return;
  s_frames = 0;
  if (n != s_said)
    log::Warn("dismemberment guard: {} detached notifications skipped", n);
  if (slides != s_slideSaid)
    log::Warn("slide guard: {} slides of a non-puppet reference answered by the base", slides);
  if (teleports != s_teleportSaid)
    log::Warn("vehicle teleport guard: {} teleports of a vehicle without its physics skipped",
              teleports);
  s_said = n;
  s_slideSaid = slides;
  s_teleportSaid = teleports;
}

void RemoveCrashGuards(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  if (g_controlTarget) {
    sdk->hooking->Detach(handle, g_controlTarget);
    sdk->hooking->Detach(handle, g_attachTarget);
    g_controlTarget = nullptr;
    g_attachTarget = nullptr;
  }
  if (g_trackerEndTarget) {
    g_countedV.store(0, std::memory_order_relaxed);
    sdk->hooking->Detach(handle, g_trackerEndTarget);
    g_trackerEndTarget = nullptr;
  }
  if (g_ignoreFriendTarget) {
    sdk->hooking->Detach(handle, g_ignoreFriendTarget);
    g_ignoreFriendTarget = nullptr;
  }
  if (g_markTarget) {
    sdk->hooking->Detach(handle, g_markTarget);
    g_markTarget = nullptr;
  }
  if (g_cameraTarget) {
    sdk->hooking->Detach(handle, g_cameraTarget);
    g_cameraTarget = nullptr;
  }
  if (g_teleportTarget) {
    g_teleportArmed.store(false, std::memory_order_relaxed);
    sdk->hooking->Detach(handle, g_teleportTarget);
    g_teleportTarget = nullptr;
    if (const auto n = g_teleportSkipped.load())
      log::Info("vehicle teleport guard: {} teleports skipped this run", n);
  }
  if (g_slideTarget) {
    g_puppetClass.store(nullptr, std::memory_order_relaxed);
    sdk->hooking->Detach(handle, g_slideTarget);
    g_slideTarget = nullptr;
    if (const auto n = g_slideSkipped.load())
      log::Info("slide guard: {} slides answered by the base this run", n);
  }
  if (g_notifyTarget) {
    g_notifyArmed.store(false, std::memory_order_relaxed);
    sdk->hooking->Detach(handle, g_notifyTarget);
    g_notifyTarget = nullptr;
    if (const auto n = g_notifySkipped.load())
      log::Info("dismemberment guard: {} detached notifications skipped this run", n);
  }
  if (!g_target)
    return;
  sdk->hooking->Detach(handle, g_target);
  g_target = nullptr;
  if (const auto n = g_skipped.load())
    log::Info("transform guard: {} expired entities skipped this run", n);
}
} // namespace tandem::plugin::engine
