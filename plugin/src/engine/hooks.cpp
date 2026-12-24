// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../degradations.hpp"
#include "../log.hpp"
#include "../runtime.hpp"
#include "access.hpp"
#include "controller.hpp"
#include "hooks.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/entIComponent.hpp>
#include <RED4ext/Scripting/Natives/entIPlacedComponent.hpp>

#include <algorithm>
#include <atomic>
#include <cstring>
#include <windows.h>

namespace tandem::plugin::engine {
namespace {
// IdleController::SetAnimation(controller, AnimationData&): called by the
// engine for every NPC's idle movement controller, on the animation thread.
constexpr std::uint32_t kIdleSetAnimation = 2268141838;
// AttachController(move::Component*, controller*): stores a controller in the
// move component's one slot (+0xA8), unless the current one's priority (its
// dword at +0xC) holds (research §13.211). Measured on 2.51 at 0x142239AE0
// (2.50: 0x14022ED40, whose slot store 2.51 inlined): same slot, same
// priority rule, same controller vtable calls (+0x88 detach, +0x80 attach,
// +0x78 mount). The idle controller's 19-slot vtable is unchanged on 2.51
// (0x14480FA78; SetAnimation, hash 2268141838, its last slot, same code).
constexpr std::uint32_t kAttachController = 4018412273;
constexpr std::size_t kMoveControllerSlot = 0xA8;
constexpr std::size_t kControllerPriority = 0xC;

using SetAnimation = void (*)(void *controller, AnimationData &data);
SetAnimation g_originalSetAnimation = nullptr;
void *g_setAnimationTarget = nullptr;
using AttachFn = void (*)(RED4ext::move::Component *, void *);
AttachFn g_attach = nullptr;
AttachFn g_originalAttach = nullptr;
void *g_attachTarget = nullptr;
std::atomic<std::uint32_t> g_refused{0};
// Set by CheckMovement once the layouts below are the running game's: until
// then, and for good on a mismatch, the detour reads nothing and only calls
// the engine's function.
std::atomic_bool g_movementOn{false};

// What the detour and the controller read of the SDK's structs (2.50; the
// same on 2.51). worldTransform +0xE0 lost its RTTI description on 2.51; the
// game's code still reads the position there and the rotation at +0xF0
// (entIPlacedComponent.GetLocalToWorld 0x141810CE0, entEntity.GetWorldPosition
// 0x1417AFC40 through transformComponent +0xB0).
static_assert(__builtin_offsetof(RED4ext::ent::IComponent, name) == 0x40);
static_assert(__builtin_offsetof(RED4ext::ent::IComponent, owner) == 0x50);
static_assert(__builtin_offsetof(RED4ext::ent::IComponent, id) == 0x60);
static_assert(__builtin_offsetof(RED4ext::ent::Entity, entityID) == 0x48);
static_assert(__builtin_offsetof(RED4ext::ent::Entity, transformComponent) == 0xB0);
static_assert(__builtin_offsetof(RED4ext::ent::Entity, customCameraTarget) == 0x154);
static_assert(__builtin_offsetof(RED4ext::ent::IPlacedComponent, worldTransform) == 0xE0);

// The engine-visible head of every movement controller.
struct ControllerHead {
  void *vtable;                        // 00
  std::uint32_t type;                  // 08
  bool attached;                       // 0C
  bool highPriority;                   // 0D
  RED4ext::move::Component *component; // 10
};

// alone: nothing: only a body registered as a puppet is asked for, and there is none.
void DetourSetAnimation(void *controller, AnimationData &data) {
  static std::atomic_bool s_logged{false};
  if (!s_logged.exchange(true))
    log::Info("idle-controller hook is live");

  if (!g_movementOn.load(std::memory_order_relaxed)) {
    g_originalSetAnimation(controller, data);
    return;
  }
  const auto *head = static_cast<const ControllerHead *>(controller);
  // Ours: the engine must never run its idle code on it.
  if (head->type == PuppetController::kType)
    return;

  // Only the entity id is read on this thread: the entity may still be under
  // construction on the game thread. The attach itself happens there.
  if (auto *owner = head->component ? head->component->owner : nullptr) {
    if (Runtime::Get().PuppetPlayer(owner->entityID.hash) != 0)
      Runtime::Get().RequestController(owner->entityID.hash);
  }
  g_originalSetAnimation(controller, data);
}

// A controller of the game's for a body ours moves: refused, as the engine
// refuses one of a lower priority (its caller keeps it), while our
// controller keeps that body (Runtime::RefusesController): an NPC proxy's,
// whose behaviour tree runs with its brain off (a combat move took the slot
// and walked the copy 6.5 to 7 m off its owner's NPC, which hit our V from
// there), or a remote V's (an NPC's knife hits took the slot from ours on
// the host, and the copy was pushed 7 m off its V; research §13.219). Only a controller of no
// priority (its dword at +0xC: what ours, at 0, could never refuse by the engine's rule); one with
// a priority (a synced animation's, a workspot's, if they carry one) still takes the slot, said.
// Any thread: reads the slot, our controller and the puppet slots, takes no lock across the
// engine's call, logs after.
// alone: nothing: it refuses only where our own controller holds the body.
void DetourAttach(RED4ext::move::Component *move, void *incoming) {
  if (g_movementOn.load(std::memory_order_relaxed) && move && incoming) {
    const auto *current = *reinterpret_cast<ControllerHead *const *>(
        reinterpret_cast<const std::uint8_t *>(move) + kMoveControllerSlot);
    const auto *next = static_cast<const ControllerHead *>(incoming);
    if (current && current->type == PuppetController::kType &&
        next->type != PuppetController::kType) {
      const auto *ours = reinterpret_cast<const PuppetController *>(current);
      std::uint32_t priority = 0;
      std::memcpy(&priority, static_cast<const std::uint8_t *>(incoming) + kControllerPriority,
                  sizeof priority);
      if (ours->canary == PuppetController::kCanary &&
          Runtime::Get().RefusesController(ours->player)) {
        const auto seen = g_refused.fetch_add(1, std::memory_order_relaxed) + 1;
        if (seen <= 20 || seen % 500 == 0)
          log::Debug("puppet {}: the game's controller (type {}, priority {}) {} ({} so far)",
                     ours->player, next->type, priority,
                     priority == 0 ? "refused: ours keeps the body"
                                   : "takes the body by its priority",
                     seen);
        if (priority == 0)
          return;
      }
    }
  }
  g_originalAttach(move, incoming);
}
} // namespace

bool InstallHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_setAnimationTarget =
      Find<void *>(feature::kMovement, "IdleController::SetAnimation", kIdleSetAnimation);
  if (!g_setAnimationTarget)
    return false;
  if (!sdk->hooking->Attach(handle, g_setAnimationTarget,
                            reinterpret_cast<void *>(&DetourSetAnimation),
                            reinterpret_cast<void **>(&g_originalSetAnimation))) {
    FeatureOff(feature::kMovement,
               "could not hook IdleController::SetAnimation: remote players will not move");
    g_setAnimationTarget = nullptr;
    return false;
  }
  g_attachTarget = Find<void *>(feature::kMovement, "AttachController", kAttachController);
  if (!g_attachTarget)
    return false;
  if (!sdk->hooking->Attach(handle, g_attachTarget, reinterpret_cast<void *>(&DetourAttach),
                            reinterpret_cast<void **>(&g_originalAttach))) {
    FeatureOff(feature::kMovement,
               "could not hook AttachController: NPC proxies' own behaviour would move them");
    g_attachTarget = nullptr;
    return false;
  }
  return true;
}

void RemoveHooks(const RED4ext::v1::Sdk *sdk, RED4ext::v1::PluginHandle handle) {
  g_movementOn = false;
  if (g_setAnimationTarget)
    sdk->hooking->Detach(handle, g_setAnimationTarget);
  if (g_attachTarget)
    sdk->hooking->Detach(handle, g_attachTarget);
}

bool CheckMovement() {
  // Every check, so the log names each mismatch at once. Class sizes and
  // property offsets from RTTI, as measured on 2.50 (RED4ext.SDK's structs)
  // and unchanged on 2.51.
  const auto f = feature::kMovement;
  bool ok = g_setAnimationTarget != nullptr; // (said at load when not)
  ok = ClassSizeIs(f, "moveComponent", 0x2C0) && ok;
  ok = ClassSizeIs(f, "entEntity", 0x160) && ok;
  ok = ClassSizeIs(f, "entIPlacedComponent", 0x120) && ok;
  ok = ClassSizeIs(f, "entIComponent", 0x90) && ok;
  // Not read by the controller, but the 2.5 build fingerprint NCO found.
  ok = ClassSizeIs(f, "gameuiCharacterCustomizationSystem", 0x3D8) && ok;
  ok = PropertyAt(f, "entIComponent", "name", 0x40) && ok;
  ok = PropertyAt(f, "entIComponent", "id", 0x60) && ok;
  ok = PropertyAt(f, "entEntity", "customCameraTarget", 0x154) && ok;
  // worldTransform (+0xE0, 0x20 bytes) has no RTTI description on 2.51
  // (2.50: PropertyAt +0xE0): proved by the class size above and the fields
  // around it, parentTransform +0x90 and localTransform +0xC0 (0x20 bytes,
  // ending where worldTransform starts).
  ok = PropertyAt(f, "entIPlacedComponent", "parentTransform", 0x90) && ok;
  ok = PropertyAt(f, "entIPlacedComponent", "localTransform", 0xC0) && ok;
  // Through the hook's trampoline once hooked (ours always passes it).
  g_attach = g_originalAttach ? g_originalAttach
                              : Find<AttachFn>(f, "AttachController", kAttachController);
  ok = g_attach && ok;
  ok = AnimationDriver::Available() && ok;
  if (ok)
    FeatureOn(f);
  else
    log::Error("engine layouts differ from 2.51: puppet movement is off for this game version");
  g_movementOn = ok && FeatureIsOn(f);
  return g_movementOn;
}

namespace {
RED4ext::move::Component *MoveComponentOf(const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  auto *moveClass = RED4ext::CRTTISystem::Get()->GetClass("moveComponent");
  for (const auto &component : entity->components)
    if (component && component->GetType()->IsA(moveClass))
      return reinterpret_cast<RED4ext::move::Component *>(component.instance);
  return nullptr;
}

// A copy that says no where the memory is gone, instead of a fault. (Asked of
// the system, not a __try: clang documents plain loads inside one as not
// surely covered without /EHa, which we do not build with; not measured.)
template <class T> bool ReadOwn(const void *from, T &to) {
  SIZE_T done = 0;
  return ReadProcessMemory(GetCurrentProcess(), from, &to, sizeof to, &done) && done == sizeof to;
}
} // namespace

std::int32_t BodyDriver(const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  if (!g_movementOn.load(std::memory_order_relaxed) || !entity)
    return 1;
  const auto *move = MoveComponentOf(entity);
  if (!move)
    return 1;
  // (The workspot manager's update may run beside the script tick, re.md
  // §13.229: whether it swaps a controller there is not known.)
  const std::uint8_t *head = nullptr;
  std::uint32_t type = 0;
  if (!ReadOwn(reinterpret_cast<const std::uint8_t *>(move) + kMoveControllerSlot, head))
    return 1;
  if (!head)
    return 0;
  if (!ReadOwn(head + __builtin_offsetof(ControllerHead, type), type))
    return 1;
  return type == PuppetController::kType
             ? 1
             : 2 + static_cast<std::int32_t>(std::min<std::uint32_t>(type, 1000));
}

bool AttachController(std::uint32_t player, const RED4ext::Handle<RED4ext::ent::Entity> &entity) {
  if (!g_movementOn.load(std::memory_order_relaxed) || !entity)
    return false;

  auto *move = MoveComponentOf(entity);
  if (!move) {
    log::Warn("puppet {}: no move component, can't drive it", player);
    Degradations::Get().Fallback("puppet not driven",
                                 std::format("puppet {} has no move component", player));
    return false;
  }

  auto *controller = new PuppetController(player);
  controller->id = entity->entityID;
  g_attach(move, controller);
  log::Debug("puppet {}: controller handed to the engine", player);
  return true;
}
} // namespace tandem::plugin::engine
