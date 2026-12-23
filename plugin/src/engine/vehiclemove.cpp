// A vehicle our game does not simulate, moved as the engine moves one it
// drives kinematically (docs/research/engine/vehicles.md §13.141, §13.155).
//
// vehicleBaseObject's "move to this transform in dt" (address-library hash
// 2933986803, 0x14261D9A0 on 2.51, 2.50: 0x1402E3270): it writes the
// transform to the vehicle's runtime data (+0x5F0) and its placed component,
// gives the rigid body (+0x2D8) the transform and the linear and angular
// velocity that reach it in dt (or puts it there at rest when that is
// 100 m/s or more), then the physics proxy: a dynamic one gets those
// velocities, a kinematic one (below) is put at the transform outright.
// Unlike the teleportation facility it is not a teleport: a player mounted
// in the vehicle is not teleported with it (a teleport of the player's mount
// every frame stops the population system's spawns, §13.141).
//
// The kinematic state (§13.155): bit 0x100 of the vehicle's physics state
// (+0x260), set and cleared by the engine's own setter (hash 2592348558,
// 0x14261DF20 on 2.51, 2.50: 0x1406E4E80: (vehicle, bit, clear)), which a
// quest's DriveToPoint
// (3713079867) sets before moving a car with the move above every frame.
// Any bit but 0x1 and 0x10 makes the physics proxy kinematic.
//
// Bit 0x1 is the crowd's traffic state: while it is set the vehicle's update
// runs the lane drive, which places the car on its lane every frame (§13.239),
// whatever else moved it. A held car leaves that state (moves::LeavesTraffic)
// through the same setter, as a vehicle AI command takes a crowd car out of
// its lane (2725384453), and is never put back in: its lane spot is stale.
// The engine may also take the hold bit away and put the car back in
// traffic (a crowd car re-adopted after its hand-over): the hold is asked
// again at every move (moves::MayHold), which sets it back and takes the
// car out of traffic again.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "../log.hpp"
#include "access.hpp"
#include "tandem/moves.hpp"
#include "vehiclemove.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/WorldTransform.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/Entity.hpp>

#include <chrono>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <string>
#include <unordered_map>

namespace tandem::plugin::engine {
namespace {
constexpr std::uint32_t kMoveTo = 2933986803;
using MoveToFn = void (*)(RED4ext::ent::Entity *, const RED4ext::WorldTransform &, float);
// (vehicle, physics state bit, clear): sets the bit when `clear` is false.
constexpr std::uint32_t kSetPhysicsState = 2592348558;
using SetPhysicsStateFn = void (*)(RED4ext::ent::Entity *, std::uint32_t, bool);

// vehicleBaseObject as measured on 2.51, as on 2.50 (RTTI size; the
// functions' own reads): the move dereferences both pointers without a check.
constexpr std::uint32_t kVehicleSize = 0xBC0;
constexpr std::size_t kRigidBody = 0x2D8;
constexpr std::size_t kRuntimeData = 0x5F0;
constexpr std::size_t kPhysicsState = 0x260;
// The physics object (+0x2D0, null for a body without one): the setter
// calls through its +0x68 and the move writes through its +0x60 and +0xD0
// without a check. A vehicle still being attached (a copy just spawned) or
// detached has the object without them: in game 2026-11-22 the setter read
// +0x68 null and both games died (0xC0000005, +0x53A742). Such a body is
// not moved by the engine this frame (the caller teleports it, and tries
// again on the next). The engine's own teleport calls the same setter: the
// vehicle teleport guard (guards.cpp, puppets.md §13.198) skips one that
// would fault.
constexpr std::size_t kPhysicsObject = 0x2D0;
constexpr std::size_t kPhysicsObjectNeeds[] = {0x60, 0x68, 0xD0};
constexpr std::uint32_t kDrivenKinematically = moves::kDrivenKinematically;
// The setter's own read of the state, measured on 2.51 0xE bytes in (2.50:
// 0x1D) (`mov r15d, [rcx+0x260]`): the offset above is the one it uses.
constexpr std::size_t kSetterReadAt = 0xE;
constexpr std::uint8_t kSetterRead[] = {0x44, 0x8B, 0xB9, 0x60, 0x02, 0x00, 0x00};

// The move's own reads, measured on 2.51 (0x14261D9A0): the runtime data
// (`mov r8, [rbx+0x5F0]` at +0x33) and the physics object (`mov rcx,
// [rbx+0x2D0]` at +0x50).
constexpr std::size_t kMoveRuntimeAt = 0x33;
constexpr std::uint8_t kMoveRuntime[] = {0x4C, 0x8B, 0x83, 0xF0, 0x05, 0x00, 0x00};
constexpr std::size_t kMoveObjectAt = 0x50;
constexpr std::uint8_t kMoveObject[] = {0x48, 0x8B, 0x8B, 0xD0, 0x02, 0x00, 0x00};

// The runtime data's velocity setter (address-library hash 2951222690,
// 0x1421B7620 on 2.51, 2.50: 0x14053B7A4): `void (runtimeData *, const
// Vector4 &)`, writes the velocity at +0x30 (what GetLinearVelocity reads)
// and the speed along the car's forward (+0xC8), its share of the top speed
// (+0xCC) and the sideways speed (+0xD0). The move ends by calling it with
// the rigid body's linear velocity (+0x18, three floats), research
// vehicles.md §13.452.
constexpr std::uint32_t kRuntimeVelocity = 2951222690;
using RuntimeVelocityFn = void (*)(void *, const RED4ext::Vector4 &);
constexpr std::size_t kBodyLinearVelocity = 0x18;
// The setter's own write, measured on 2.51 0x19 bytes in (`movups xmm9,
// [rdx]; movups [rcx+0x30], xmm9`), and the move's read of the rigid body's
// velocity before it calls it, 0x27A bytes in (`movss xmm2, [rax+0x20];
// movsd xmm3, [rax+0x18]`).
constexpr std::size_t kVelocityWriteAt = 0x19;
constexpr std::uint8_t kVelocityWrite[] = {0x44, 0x0F, 0x10, 0x0A, 0x44, 0x0F, 0x11, 0x49, 0x30};
constexpr std::size_t kMoveVelocityAt = 0x27A;
constexpr std::uint8_t kMoveVelocity[] = {0xF3, 0x0F, 0x10, 0x50, 0x20,
                                          0xF2, 0x0F, 0x10, 0x58, 0x18};

enum class Mode { Teleport, Kinematic, Velocity };
Mode g_mode = Mode::Teleport;

RED4ext::CClass *VehicleClass() {
  static RED4ext::CClass *const cls = [] {
    auto *rtti = RED4ext::CRTTISystem::Get();
    auto *found = rtti ? rtti->GetClass("vehicleBaseObject") : nullptr;
    if (!found || found->size != kVehicleSize) {
      log::Error("vehicle move: vehicleBaseObject is 0x{:X} bytes, measured as 0x{:X} on 2.51: "
                 "vehicles are teleported instead",
                 found ? found->size : 0, kVehicleSize);
      return static_cast<RED4ext::CClass *>(nullptr);
    }
    return found;
  }();
  return cls;
}
// The move's address, null when this game's address library lacks it (the
// feature is off then, logged once: engine/access.hpp).
MoveToFn MoveTo() {
  static const MoveToFn fn = [] {
    const auto address =
        FindAddress(feature::kVehicleMove, "the vehicle's kinematic move", kMoveTo);
    if (!address)
      return static_cast<MoveToFn>(nullptr);
    // Its own reads of the two pointers BodyOf answers for: a patch that
    // moves either is no kinematic move (the class's size alone stood for
    // them, the same on 2.50 and 2.51).
    if (!InGameImage(address + kMoveObjectAt + sizeof(kMoveObject)) ||
        std::memcmp(reinterpret_cast<const void *>(address + kMoveRuntimeAt), kMoveRuntime,
                    sizeof(kMoveRuntime)) != 0 ||
        std::memcmp(reinterpret_cast<const void *>(address + kMoveObjectAt), kMoveObject,
                    sizeof(kMoveObject)) != 0) {
      log::Error("vehicle move: the kinematic move does not read +0x{:X} and +0x{:X} as on 2.51: "
                 "vehicles are teleported instead",
                 kRuntimeData, kPhysicsObject);
      return static_cast<MoveToFn>(nullptr);
    }
    return reinterpret_cast<MoveToFn>(address);
  }();
  return fn;
}
// The runtime velocity setter, null when missing, not the one measured, or
// when the move does not read the rigid body's velocity where measured.
RuntimeVelocityFn RuntimeVelocity() {
  static const RuntimeVelocityFn fn = [] {
    const auto address = FindAddress(feature::kRideVelocity,
                                     "the vehicle's runtime velocity setter", kRuntimeVelocity);
    const auto move = FindAddress(feature::kRideVelocity, "the vehicle's kinematic move", kMoveTo);
    if (!address || !move || !MoveTo())
      return static_cast<RuntimeVelocityFn>(nullptr);
    if (!InGameImage(address + kVelocityWriteAt + sizeof(kVelocityWrite)) ||
        !InGameImage(move + kMoveVelocityAt + sizeof(kMoveVelocity)) ||
        std::memcmp(reinterpret_cast<const void *>(address + kVelocityWriteAt), kVelocityWrite,
                    sizeof(kVelocityWrite)) != 0 ||
        std::memcmp(reinterpret_cast<const void *>(move + kMoveVelocityAt), kMoveVelocity,
                    sizeof(kMoveVelocity)) != 0) {
      log::Error("ride velocity: the runtime velocity setter or the move's read of the rigid "
                 "body's velocity is not as on 2.51: the move's own velocity stays");
      return static_cast<RuntimeVelocityFn>(nullptr);
    }
    return reinterpret_cast<RuntimeVelocityFn>(address);
  }();
  return fn;
}

// The physics state's setter, null when missing or not the one measured.
SetPhysicsStateFn SetPhysicsState() {
  static const SetPhysicsStateFn fn = [] {
    const auto address =
        FindAddress(feature::kVehicleMove, "the vehicle's physics state setter", kSetPhysicsState);
    if (!address)
      return static_cast<SetPhysicsStateFn>(nullptr);
    if (!InGameImage(address + kSetterReadAt + sizeof(kSetterRead)) ||
        std::memcmp(reinterpret_cast<const void *>(address + kSetterReadAt), kSetterRead,
                    sizeof(kSetterRead)) != 0) {
      log::Error("vehicle move: the physics state setter does not read +0x{:X} as on 2.51: no "
                 "kinematic vehicles",
                 kPhysicsState);
      return static_cast<SetPhysicsStateFn>(nullptr);
    }
    return reinterpret_cast<SetPhysicsStateFn>(address);
  }();
  return fn;
}

const char *NameOf(Mode mode) {
  return mode == Mode::Kinematic ? "kinematic" : mode == Mode::Velocity ? "velocity" : "teleport";
}

// A vehicle with a body: the class measured, both pointers set.
std::uint8_t *BodyOf(RED4ext::ent::Entity *entity) {
  auto *cls = VehicleClass();
  if (!cls || !entity || !entity->GetType() || !entity->GetType()->IsA(cls))
    return nullptr;
  auto *base = reinterpret_cast<std::uint8_t *>(entity);
  if (!*reinterpret_cast<void *const *>(base + kRigidBody) ||
      !*reinterpret_cast<void *const *>(base + kRuntimeData))
    return nullptr;
  if (const auto *physics = *reinterpret_cast<const std::uint8_t *const *>(base + kPhysicsObject))
    for (const auto at : kPhysicsObjectNeeds)
      if (!*reinterpret_cast<void *const *>(physics + at))
        return nullptr;
  return base;
}

// A held vehicle still in the crowd's traffic state (a crowd car of ours
// handed to another game, or put back in its lane by the crowd since) leaves
// it, by the engine's own setter.
void LeaveTraffic(RED4ext::ent::Entity *entity, const std::uint8_t *base) {
  const auto set = SetPhysicsState();
  if (g_mode != Mode::Kinematic || !set)
    return;
  const auto state = *reinterpret_cast<const std::uint32_t *>(base + kPhysicsState);
  if (!moves::LeavesTraffic(state))
    return;
  set(entity, moves::kTrafficPhysics, true);
  log::Debug("vehicle move: a held vehicle left the crowd's traffic state (0x{:X} -> 0x{:X})",
             state, *reinterpret_cast<const std::uint32_t *>(base + kPhysicsState));
}
} // namespace

void AskVehicleMove(std::string_view mode) {
  g_mode = mode == "kinematic"  ? Mode::Kinematic
           : mode == "velocity" ? Mode::Velocity
                                : Mode::Teleport;
}

bool CheckVehicleMove() {
  // Not asked for (vehicle_move = teleport asked for, vehicles.md "How a copy is
  // moved"): not a degradation.
  if (g_mode == Mode::Teleport) {
    FeatureNotAsked(feature::kVehicleMove, "tandem.ini vehicle_move = teleport");
    return false;
  }
  if (!VehicleClass()) {
    FeatureOff(feature::kVehicleMove, "vehicleBaseObject is not the size measured on 2.51");
    return false;
  }
  if (!MoveTo())
    return false;
  if (g_mode == Mode::Kinematic && !SetPhysicsState()) {
    FeatureOff(feature::kVehicleMove, "the physics state setter is not the one measured on 2.51");
    return false;
  }
  FeatureOn(feature::kVehicleMove);
  log::Info("vehicle move: vehicle_move = {}", NameOf(g_mode));
  return true;
}

bool CheckRideVelocity() {
  if (g_mode == Mode::Teleport) {
    FeatureNotAsked(feature::kRideVelocity, "tandem.ini vehicle_move = teleport");
    return false;
  }
  if (!VehicleClass() || !MoveTo()) {
    FeatureOff(feature::kRideVelocity, "no kinematic move (vehicle move)");
    return false;
  }
  if (!RuntimeVelocity()) {
    FeatureOff(feature::kRideVelocity,
               "the runtime velocity setter is not the one measured on 2.51");
    return false;
  }
  FeatureOn(feature::kRideVelocity);
  return true;
}

bool SetVehicleVelocity(RED4ext::ent::Entity *entity, float vx, float vy, float vz) {
  const auto set = RuntimeVelocity();
  auto *base = BodyOf(entity);
  if (!set || !base || !std::isfinite(vx) || !std::isfinite(vy) || !std::isfinite(vz))
    return false;
  auto *rigid = *reinterpret_cast<std::uint8_t **>(base + kRigidBody);
  auto *velocity = reinterpret_cast<float *>(rigid + kBodyLinearVelocity);
  velocity[0] = vx;
  velocity[1] = vy;
  velocity[2] = vz;
  const RED4ext::Vector4 v{vx, vy, vz, 0.f};
  set(*reinterpret_cast<void **>(base + kRuntimeData), v);
  return true;
}

bool CanMoveVehicles() { return VehicleClass() != nullptr && MoveTo() != nullptr; }
bool CanHoldVehicles() { return CanMoveVehicles() && SetPhysicsState() != nullptr; }

bool MoveVehicle(RED4ext::ent::Entity *entity, float x, float y, float z, float i, float j, float k,
                 float r, float seconds) {
  const auto *base = BodyOf(entity);
  if (!base)
    return false;
  if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(z) || !std::isfinite(i) ||
      !std::isfinite(j) || !std::isfinite(k) || !std::isfinite(r) || !std::isfinite(seconds))
    return false;
  const float norm = std::sqrt(i * i + j * j + k * k + r * r);
  if (norm < 0.5f || seconds <= 0.f)
    return false;
  RED4ext::WorldTransform to{};
  to.Position.x.Bits = static_cast<std::int32_t>(std::lround(x * 131072.0));
  to.Position.y.Bits = static_cast<std::int32_t>(std::lround(y * 131072.0));
  to.Position.z.Bits = static_cast<std::int32_t>(std::lround(z * 131072.0));
  to.Orientation.i = i / norm;
  to.Orientation.j = j / norm;
  to.Orientation.k = k / norm;
  to.Orientation.r = r / norm;
  const MoveToFn move = MoveTo();
  if (!move)
    return false;
  LeaveTraffic(entity, base);
  move(entity, to, seconds);
  return true;
}

namespace {
constexpr std::size_t kBodyTransform = 0x150;
constexpr std::size_t kRuntimePosition = 0x10;
constexpr float kInnerNear = 50.f;

// Three coordinates at `at`, fixed point or floats, whichever lies near (`near` is a Windows
// macro).
char ReadNear(const std::uint8_t *at, const float nearAt[3], float out[3]) {
  const auto *bits = reinterpret_cast<const std::int32_t *>(at);
  const auto *floats = reinterpret_cast<const float *>(at);
  float fixed[3]{}, plain[3]{};
  bool fixedNear = true, plainNear = true;
  for (int i = 0; i < 3; ++i) {
    fixed[i] = static_cast<float>(bits[i] / 131072.0);
    plain[i] = floats[i];
    fixedNear = fixedNear && std::fabs(fixed[i] - nearAt[i]) < kInnerNear;
    plainNear =
        plainNear && std::isfinite(plain[i]) && std::fabs(plain[i] - nearAt[i]) < kInnerNear;
  }
  const float *pick = fixedNear ? fixed : plainNear ? plain : nullptr;
  if (!pick)
    return '-';
  for (int i = 0; i < 3; ++i)
    out[i] = pick[i];
  return fixedNear ? 'f' : 'v';
}
} // namespace

bool VehicleInnerPositions(RED4ext::ent::Entity *entity, const float nearAt[3], float body[3],
                           float runtime[3], char &bodyForm, char &runtimeForm) {
  bodyForm = runtimeForm = '-';
  const auto *base = BodyOf(entity);
  if (!base)
    return false;
  const auto *rigid = *reinterpret_cast<const std::uint8_t *const *>(base + kRigidBody);
  const auto *data = *reinterpret_cast<const std::uint8_t *const *>(base + kRuntimeData);
  bodyForm = ReadNear(rigid + kBodyTransform, nearAt, body);
  runtimeForm = ReadNear(data + kRuntimePosition, nearAt, runtime);
  return true;
}

bool VehiclePhysicsReady(RED4ext::ent::Entity *entity) {
  auto *cls = VehicleClass();
  if (!cls || !entity || !entity->GetType() || !entity->GetType()->IsA(cls))
    return true; // not a vehicle we can read: nothing to wait for
  const auto *base = reinterpret_cast<const std::uint8_t *>(entity);
  if (!*reinterpret_cast<void *const *>(base + kRigidBody))
    return false;
  if (const auto *physics = *reinterpret_cast<const std::uint8_t *const *>(base + kPhysicsObject))
    for (const auto at : kPhysicsObjectNeeds)
      if (!*reinterpret_cast<void *const *>(physics + at))
        return false;
  return true;
}

namespace {
// Long enough for the facility's next update at any frame rate we play at.
constexpr std::uint64_t kPendingUs = 500'000;
std::mutex g_pendingLock;
std::unordered_map<std::uint64_t, std::uint64_t> g_pending; // id hash -> noted at

std::uint64_t NowUs() {
  return static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::microseconds>(
                                        std::chrono::steady_clock::now().time_since_epoch())
                                        .count());
}
} // namespace

void NoteTeleport(std::uint64_t entityHash) {
  if (!entityHash)
    return;
  const auto now = NowUs();
  std::scoped_lock lock(g_pendingLock);
  if (g_pending.size() >= 256)
    std::erase_if(g_pending, [&](const auto &entry) { return now - entry.second >= kPendingUs; });
  g_pending[entityHash] = now;
}

bool TeleportPending(std::uint64_t entityHash) {
  const auto now = NowUs();
  std::scoped_lock lock(g_pendingLock);
  const auto it = g_pending.find(entityHash);
  if (it == g_pending.end())
    return false;
  if (now - it->second < kPendingUs)
    return true;
  g_pending.erase(it);
  return false;
}

// Only the kinematic path holds anything: on the others nothing is looked
// up (a hash missing there is no degradation of theirs).
bool VehicleHeld(RED4ext::ent::Entity *entity) {
  if (g_mode != Mode::Kinematic)
    return false;
  const auto *base = BodyOf(entity);
  return base && SetPhysicsState() &&
         (*reinterpret_cast<const std::uint32_t *>(base + kPhysicsState) & kDrivenKinematically) !=
             0;
}

std::int32_t VehiclePhysicsState(RED4ext::ent::Entity *entity) {
  const auto *base = BodyOf(entity);
  return base ? static_cast<std::int32_t>(
                    *reinterpret_cast<const std::uint32_t *>(base + kPhysicsState) & 0x7FFFFFFF)
              : -1;
}

bool HoldVehicle(RED4ext::ent::Entity *entity, bool on) {
  if (g_mode != Mode::Kinematic)
    return !on;
  const auto set = SetPhysicsState();
  const auto *base = BodyOf(entity);
  if (!set || !base)
    return false;
  if (VehicleHeld(entity) != on)
    set(entity, kDrivenKinematically, !on);
  if (on)
    LeaveTraffic(entity, base);
  return VehicleHeld(entity) == on;
}
} // namespace tandem::plugin::engine
