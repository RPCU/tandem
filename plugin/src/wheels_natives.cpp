// What scripts/tandem/Wheels.reds can call: `TandemWheels` static functions
// and their structs (docs/architecture/vehicle-combat.md). Declared on the
// script side in scripts/tandem/WheelsNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). All of these run on the game
// thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "degradations.hpp"
#include "engine/crowd.hpp"
#include "engine/dissolve.hpp"
#include "engine/guards.hpp"
#include "engine/posestream.hpp"
#include "engine/ride_frame.hpp"
#include "engine/riders.hpp"
#include "engine/turret.hpp"
#include "engine/vehiclemove.hpp"
#include "log.hpp"
#include "ride_record.hpp"
#include "runtime.hpp"

#include "tandem/beside.hpp"
#include "tandem/moves.hpp"
#include "tandem/npcs.hpp"
#include "tandem/pose.hpp"
#include "tandem/puppet_rules.hpp"
#include "tandem/ramming.hpp"
#include "tandem/vehicle_combat.hpp"

#include <RED4ext/RTTISystem.hpp>
#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/Entity.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <format>
#include <iterator>
#include <mutex>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace tandem::plugin {
namespace {
proto::Vec3 Of(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }
// The disposals asked for by the scripts (which may run on job threads),
// done on the game thread's frame (engine::RunDisposals).
std::mutex g_disposeLock;
std::vector<Red::Handle<Red::ent::Entity>> g_disposals;
// Of those, the ones only the population system may remove (a wreck: never
// disposed behind its back). Under g_disposeLock.
std::vector<Red::Handle<Red::ent::Entity>> g_systemOnly;
// The times each waiting disposal was put off (the dispose gate, a teleport
// of ours queued), by its entity. Under g_disposeLock.
std::vector<std::pair<const void *, std::uint32_t>> g_disposalWaits;
// A queue this long is not served any more (four a frame): refused, said.
constexpr std::size_t kDisposalsMost = 256;
// Times a disposal is put off before it is given up. A body the scene never
// lets go (detached, pooled) was tried every frame for as long as the game
// ran, kept alive by our handle, and removed minutes later if it came back.
constexpr std::uint32_t kDisposalTries = 600;
// A body given up while out of its scene (pooled, streamed out: a crowd
// car's rider the population system keeps detached out of the camera's
// sight, research traffic-police.md §13.231, and Traffic.reds removes only
// cars out of sight) is on nobody's screen: not a body left in our world.
// Watched by a weak handle (never kept alive by us), queued again if it is
// ever attached. Under g_disposeLock. (traffic-guest on 2.51, 2026-12-14:
// a `body not removed` for a rider pooled before its car was removed.)
struct Watched {
  Red::WeakHandle<Red::ent::Entity> entity;
  bool systemOnly{};
};
std::vector<Watched> g_watched;
constexpr std::size_t kWatchedMost = 256;
// Frames between two looks at the watched bodies.
constexpr std::uint32_t kWatchEvery = 30;
// The bodies the scripts hide for good (HideForGood), with the frames each
// has waited for the scene. Under g_disposeLock.
struct Hide {
  Red::Handle<Red::ent::Entity> entity;
  std::uint32_t frames{};
};
std::vector<Hide> g_hides;
// Our vehicles' deletions, done on the game thread's frame through the
// dispose gate (RunGatedDeletes), with the times each was put off: the
// bodies someone sat in that a session left over (Leftovers.reds,
// `vehicle` false), and every other deletion of a vehicle of ours
// (TandemEntities.Delete, `vehicle` true). Under g_disposeLock.
struct GatedDelete {
  Red::Handle<Red::ent::Entity> entity;
  std::uint32_t frames{};
  bool vehicle{};
};
std::vector<GatedDelete> g_gated;
constexpr std::size_t kLeftoversMost = 64;
constexpr std::size_t kGatedMost = 256;
// Gated deletions served a frame (RunDisposals serves four disposals).
constexpr std::size_t kGatedPerFrame = 4;
// The characters' bodies of ours to delete (TandemEntities.Delete: a proxy, a
// player's puppet, the ledger's body), done on the game thread's frame
// through the dispose gate too (RunBodyDeletes; npcs::RemovalStep). Under
// g_disposeLock.
struct BodyDelete {
  Red::Handle<Red::ent::Entity> entity;
  std::chrono::steady_clock::time_point asked;
  // Its wait counts from here: `asked`, or the test's hold letting go of it.
  std::chrono::steady_clock::time_point from;
  bool hidden{};
};
std::vector<BodyDelete> g_bodies;
// Their entities' ids, those a frame is just serving too: still leaving.
std::vector<std::uint64_t> g_leaving;
// Those to put out of sight, for the script tick (TakeBodyToHide): the frame's
// callback only notes them.
std::vector<std::uint64_t> g_toHide;
// (test, `npc bodies hold S`) Every body waits this long first, as for a busy
// scene, so that a picture can be taken of the wait; 0 in play.
std::atomic<float> g_bodyHold{0.f};
// Whether any is (read without the lock: most frames none).
std::atomic_bool g_anyLeaving{false};
constexpr std::size_t kBodiesMost = 512;
constexpr std::size_t kBodiesPerFrame = 16;
// What became of them since the game started, for the log.
struct BodyCounts {
  std::uint64_t deleted{}, waited{}, hidden{}, anyway{};
  float longest{};
};
bool Finite(const Red::Vector4 &v) {
  return std::isfinite(v.X) && std::isfinite(v.Y) && std::isfinite(v.Z);
}
} // namespace

// One thing that happened to a vehicle, or to a V in one. Plain fields only
// (the script VM aligns struct locals to 8).
struct TandemWheelsEvent {
  // 1 damage, 2 hit (ours), 3 exit, 4 weapons in a vehicle, 5 mounted shot,
  // 6 gunner seat, 7 ram (area owner), 8 chase
  std::int32_t kind{};
  std::uint32_t player{};
  std::uint32_t vehicle{};
  std::int32_t a{}, b{}, c{};
  Red::TweakDBID item; // weapon, or the damaged vehicle's record
  Red::TweakDBID slot; // a mounted shot's slot
  Red::CName seat;     // a gunner seat
  float amount{};
  std::uint32_t npc{};
  float x{}, y{}, z{};
  float dx{}, dy{}, dz{};
};
static_assert(alignof(TandemWheelsEvent) <= 8, "the script VM aligns struct locals to 8");

// How a vehicle another game owns is damaged, as last heard.
struct TandemWheelsDamage {
  bool known{};
  std::uint32_t vehicle{};
  Red::TweakDBID record;
  float health{1.f};
  std::int32_t flags{};
  std::int32_t tyres{};
  std::int32_t windows{};
  std::uint32_t instigator{};
};
static_assert(alignof(TandemWheelsDamage) <= 8, "the script VM aligns struct locals to 8");

// A push another player's car gave ours, due now.
struct TandemWheelsPush {
  std::uint32_t player{};
  float dx{}, dy{}, dz{};
  float x{}, y{}, z{};
};
static_assert(alignof(TandemWheelsPush) <= 8, "the script VM aligns struct locals to 8");

struct TandemWheels : Red::IScriptable {
  // A vehicle another game drives, moved to where its driver's game says in
  // `seconds`: the engine's own kinematic move (engine/vehiclemove.hpp), with
  // the velocity that takes it there. False: not moved (the caller teleports).
  // The kinematic move can be used in this game (the vehicle class is the one
  // measured): checked once, a mismatch logged once.
  static bool CanMove() { return engine::CanMoveVehicles(); }
  static bool Move(Red::Handle<Red::ent::Entity> vehicle, Red::Vector4 position,
                   Red::Quaternion orientation, float seconds, float worldRate) {
    engine::CountScriptMove(vehicle.instance, position.X, position.Y, position.Z, orientation.i,
                            orientation.j, orientation.k, orientation.r);
    return engine::MoveVehicle(vehicle.instance, position.X, position.Y, position.Z, orientation.i,
                               orientation.j, orientation.k, orientation.r, seconds, worldRate);
  }
  static float MoveSeconds(float seconds, float worldRate) {
    float real = 0.f;
    if (!engine::EngineStep(real, Runtime::Get().EngineFrame()))
      real = 0.f;
    return moves::MoveSeconds(seconds, 0.f, real, worldRate);
  }
  // The engine's kinematic state for a vehicle driven by Move
  // (engine/vehiclemove.hpp): on, its body is kinematic and Move puts it
  // where told; off, its physics are its own again. False: not so now (not
  // a vehicle, or the setter is not the one measured: CanHold).
  // The ride's frame (engine/ride_frame.hpp), test switches: the early move
  // of the car our V rides in that another game drives (RideEarly: false when
  // it cannot run), the car and its owner asked every tick (null: none), and
  // whether this frame's early move moved it; the camera watch, the car it
  // reads against every tick, and the reports.
  static bool RideEarly(bool on) { return engine::AskRideEarly(on); }
  static bool RideEarlyIs() { return engine::RideEarlyAsked(); }
  static void RideEarlyFor(Red::Handle<Red::ent::Entity> vehicle, std::uint32_t owner) {
    engine::RideEarlyFor(vehicle, owner);
  }
  static bool RideMovedEarly(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::RideMovedEarly(vehicle.instance);
  }
  static float RideEarlyMiss(Red::Handle<Red::ent::Entity> vehicle, Red::Vector4 at) {
    return engine::RideEarlyMiss(vehicle.instance, at.X, at.Y, at.Z);
  }
  static Red::CString RideEarlyReport() { return Red::CString(engine::RideEarlyReport().c_str()); }
  static bool CameraWatch(bool on) { return engine::WatchRideCamera(on); }
  static void CameraWatchCar(Red::Handle<Red::ent::Entity> vehicle) {
    engine::RideCameraCar(vehicle);
  }
  static bool CameraDump(std::int32_t frames) { return engine::DumpRideCamera(frames); }
  static bool RideRecord(float seconds) {
    return ride::Start(seconds, Runtime::Get().config.commandFile.parent_path() / "recordings");
  }
  static Red::CString CameraReport() { return Red::CString(engine::RideCameraReport().c_str()); }
  static bool CanHold() { return engine::CanHoldVehicles(); }
  static bool Hold(Red::Handle<Red::ent::Entity> vehicle, bool on) {
    return engine::HoldVehicle(vehicle.instance, on);
  }
  static bool TakeIntoPhysics(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::TakeIntoPhysics(vehicle.instance);
  }
  static bool Held(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::VehicleHeld(vehicle.instance);
  }
  // Its whole physics state (engine/vehiclemove.hpp), -1 not readable.
  // Our vehicle's own guns turned to a remote gunner's world point at each
  // of its updates for the next half second (engine/turret.hpp); false:
  // the feature is off or not a vehicle. StopAim: back to its own aim.
  static bool AimGuns(Red::Handle<Red::ent::Entity> vehicle, float x, float y, float z) {
    return engine::AimTurret(vehicle.instance, x, y, z);
  }
  static void StopAim(Red::Handle<Red::ent::Entity> vehicle) {
    engine::StopTurret(vehicle.instance);
  }
  // The vehicle updates whose aim was a gunner's, since the game started.
  static std::int32_t GunAims() {
    return static_cast<std::int32_t>(engine::TurretAims() & 0x7FFFFFFF);
  }
  // Its guns as its update sees them (engine::TurretState): 1 every weapon
  // in its slot, 2 an NPC burst's shots still to fire; -1 the feature off.
  static std::int32_t GunsState(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::TurretState(vehicle.instance);
  }
  static std::int32_t PhysicsState(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::VehiclePhysicsState(vehicle.instance);
  }
  // Our teleports of a vehicle (Vehicles.reds TandemVehicles.Teleport,
  // puppets.md §13.198): only once its physics are ready, noted so that its
  // deletion waits for the facility to run it.
  static bool PhysicsReady(Red::Handle<Red::ent::Entity> vehicle) {
    return vehicle && engine::VehiclePhysicsReady(vehicle.instance);
  }
  static void NoteTeleport(Red::EntityID id) { engine::NoteTeleport(id.hash); }
  // The game's drawn fade (engine/dissolve.hpp): an event to queue on an
  // entity, shown or hidden; null when the feature "dissolve" is off.
  static Red::Handle<Red::IScriptable> DissolveEvent(bool visible) {
    return engine::DissolveEvent(visible);
  }
  static bool TeleportPending(Red::EntityID id) { return engine::TeleportPending(id.hash); }
  // The engine's own removal of an entity from the world (entEntity.Dispose,
  // a native the scripts do not declare): our own crowd's vehicles and their
  // riders where another game runs the street (Traffic.reds Remove).
  // Queued for the game thread's frame (RunDisposals): never in a script
  // tick, which may run on a job thread beside the scene's (§13.157).
  static bool Dispose(Red::Handle<Red::ent::Entity> entity) {
    if (!entity)
      return false;
    {
      std::scoped_lock lock(g_disposeLock);
      if (g_disposals.size() < kDisposalsMost) {
        g_disposals.push_back(entity);
        return true;
      }
    }
    // Not queued: the caller asks the game's own despawn (Traffic.reds).
    Degradations::Get().Fallback("body not removed",
                                 "256 bodies of ours wait to be removed: one more is left");
    return false;
  }
  // The same, only when the population system spawned it (removed by it);
  // otherwise left where it is: a wreck of our own crowd's (Traffic.reds).
  static bool DisposeBySystem(Red::Handle<Red::ent::Entity> entity) {
    if (!entity)
      return false;
    {
      std::scoped_lock lock(g_disposeLock);
      if (g_disposals.size() < kDisposalsMost) {
        g_disposals.push_back(entity);
        g_systemOnly.push_back(entity);
        return true;
      }
    }
    Degradations::Get().Fallback("body not removed",
                                 "256 bodies of ours wait to be removed: one more is left");
    return false;
  }
  // A car the crowd's traffic spawned, its slot lost or not (an abandoned
  // one, its driver fled): its stub holds the vehicle manager's name,
  // `<CROWD_VEHICLE>` (engine/guards.hpp StubClassOf, research vehicles.md
  // §13.345). False when `crowd agents` is off (its read not measured).
  static bool CrowdSpawned(Red::Handle<Red::ent::Entity> entity) {
    constexpr std::uint64_t kCrowdVehicle = 0x847BDA445D0037E3ull; // <CROWD_VEHICLE>
    return entity && engine::CrowdAgentsOn() &&
           engine::StubClassOf(entity.instance) == kCrowdVehicle;
  }
  // The world goes, or the session: nothing of it is removed any more (the
  // queues held their bodies alive past their world).
  static void ForgetDisposals() {
    // Let go of out of the lock: a handle of ours that is the last one frees
    // its entity as it goes, an engine call (AGENTS.md, no lock of ours
    // across one).
    std::vector<Red::Handle<Red::ent::Entity>> disposals, systemOnly;
    std::vector<Hide> hides;
    std::vector<Watched> watched;
    std::vector<GatedDelete> gated;
    std::vector<BodyDelete> bodies;
    {
      std::scoped_lock lock(g_disposeLock);
      bodies.swap(g_bodies);
      g_leaving.clear();
      g_toHide.clear();
      g_anyLeaving.store(false, std::memory_order_relaxed);
      gated.swap(g_gated);
      disposals.swap(g_disposals);
      systemOnly.swap(g_systemOnly);
      hides.swap(g_hides);
      watched.swap(g_watched);
      g_disposalWaits.clear();
    }
  }
  // A body of ours someone sat in, left over by a session (Leftovers.reds):
  // deleted (DynamicEntitySystem.DeleteEntity, through the script) on the
  // game thread's frame once the dispose gate lets it, nobody in it then.
  // That deletion disposes of the entity at once on its caller's thread
  // (the population system's RemoveEntity, research vehicles.md §13.416):
  // from a script tick beside the scene's detach phase, the scene detached
  // it twice, the freeze of §13.6. False: not queued (the gate off, or 64
  // waiting): the body stays, the caller says so.
  static bool CanRemoveLeftover() { return engine::DisposeGateOn(); }
  static bool RemoveLeftover(Red::Handle<Red::ent::Entity> entity) { return Gate(entity, false); }
  // Any other deletion of a vehicle of ours (TandemEntities.Delete: a
  // summon's old copy, a race car, a retired proxy, a test reset's copies),
  // the same way: on the game thread's frame once the dispose gate lets it
  // (TandemEntities.DeleteNow), never from a script tick. False: not queued
  // (the gate off: the caller deletes it as before, the gate's own entry
  // says so; 256 waiting: the caller tries again on a later tick).
  static bool DeleteVehicle(Red::Handle<Red::ent::Entity> entity) { return Gate(entity, true); }
  // A character's body of ours, the same way, with a longest wait instead of
  // a body left behind (RunBodyDeletes). False: not queued (the gate off,
  // 512 waiting): the caller deletes it as before.
  static bool DeleteBody(Red::Handle<Red::ent::Entity> entity) {
    if (!entity || !engine::DisposeGateOn())
      return false;
    std::scoped_lock lock(g_disposeLock);
    const auto id = entity.instance->entityID.hash;
    if (std::ranges::contains(g_leaving, id))
      return true;
    if (g_bodies.size() >= kBodiesMost)
      return false;
    const auto now = std::chrono::steady_clock::now();
    g_bodies.push_back({entity, now, now, false});
    g_leaving.push_back(id);
    g_anyLeaving.store(true, std::memory_order_relaxed);
    return true;
  }
  // Whether that body waits to be deleted (nobody's any more: not an NPC to
  // share), and how many do. Any thread the scripts run on.
  static bool BodyLeaving(Red::EntityID id) {
    if (!g_anyLeaving.load(std::memory_order_relaxed))
      return false;
    std::scoped_lock lock(g_disposeLock);
    return std::ranges::contains(g_leaving, id.hash);
  }
  static std::int32_t BodiesLeaving() {
    std::scoped_lock lock(g_disposeLock);
    return static_cast<std::int32_t>(g_leaving.size());
  }
  // Theirs, for a look-up of many at once.
  static Red::DynArray<Red::EntityID> LeavingBodies() {
    Red::DynArray<Red::EntityID> ids;
    if (!g_anyLeaving.load(std::memory_order_relaxed))
      return ids;
    std::vector<std::uint64_t> leaving;
    {
      std::scoped_lock lock(g_disposeLock);
      leaving = g_leaving;
    }
    // (The array grows by the engine's allocator: not under our lock.)
    for (const auto id : leaving)
      ids.PushBack(Red::EntityID(id));
    return ids;
  }
  // The next body that has waited kRemovalHide, to put out of sight (an empty
  // id: none). The script tick asks, every frame.
  static Red::EntityID TakeBodyToHide() {
    if (!g_anyLeaving.load(std::memory_order_relaxed))
      return Red::EntityID(0ull);
    std::scoped_lock lock(g_disposeLock);
    if (g_toHide.empty())
      return Red::EntityID(0ull);
    const Red::EntityID id(g_toHide.back());
    g_toHide.pop_back();
    return id;
  }
  // (test) See g_bodyHold.
  static void HoldBodies(float seconds) {
    g_bodyHold.store(std::isfinite(seconds) ? std::clamp(seconds, 0.f, 20.f) : 0.f,
                     std::memory_order_relaxed);
  }
  // How many vehicles wait (test reset: ready once none does).
  static std::int32_t VehiclesWaiting() {
    std::scoped_lock lock(g_disposeLock);
    return static_cast<std::int32_t>(
        std::ranges::count_if(g_gated, [](const GatedDelete &g) { return g.vehicle; }));
  }
  // Whether this one waits there (its mark as going, System.reds): not in the
  // moment RunGatedDeletes has it in hand.
  static bool VehicleWaits(Red::EntityID id) {
    std::scoped_lock lock(g_disposeLock);
    return std::ranges::any_of(g_gated, [id](const GatedDelete &g) {
      return g.entity && g.entity.instance->entityID.hash == id.hash;
    });
  }
  static bool Gate(const Red::Handle<Red::ent::Entity> &entity, bool vehicle) {
    if (!entity || !engine::DisposeGateOn())
      return false;
    std::scoped_lock lock(g_disposeLock);
    for (auto &waiting : g_gated)
      if (waiting.entity.instance == entity.instance) {
        // A deletion asked over a left-over's wait is a deletion.
        waiting.vehicle = waiting.vehicle || vehicle;
        return true;
      }
    const auto kind = static_cast<std::size_t>(std::ranges::count_if(
        g_gated, [vehicle](const GatedDelete &g) { return g.vehicle == vehicle; }));
    if (kind >= (vehicle ? kGatedMost : kLeftoversMost))
      return false;
    g_gated.push_back({entity, 0, vehicle});
    return true;
  }
  // gamePuppet.HideIrreversibly done the engine's way for a body of ours we
  // hold back (Npcs.reds Suppress, a body handed over, a disposed corpse):
  // a crowd manager's agent is taken out by its manager (MarkIfCrowdAgent),
  // any other is hidden on the game thread's frame outside the scene's
  // detach phase (the dispose gate). Hidden from a script tick on a job
  // thread, the scene's detach ran at once on that thread beside the
  // scene's own, and the crowd's walk later wrote through a freed passer-by
  // (+0x61DDD7, vehicles.md §13.194). Queued for RunDisposals.
  static bool HideForGood(Red::Handle<Red::ent::Entity> entity) {
    if (!entity)
      return false;
    {
      std::scoped_lock lock(g_disposeLock);
      if (g_hides.size() < 512) {
        g_hides.push_back({entity, 0});
        return true;
      }
    }
    // Not queued: the body stays shown (never silently, AGENTS.md).
    Degradations::Get().Fallback("body not hidden",
                                 "512 bodies of ours wait to be hidden: one more is left shown");
    return false;
  }

  // The riders of our crowd cars near another V (engine/riders.hpp,
  // Traffic.reds Riders): the other Vs' places, kept by the population
  // system (three at most; none lets them go), and a car of ours whose
  // occupant spawner spawns its riders on the game thread's frame. False:
  // not asked (the feature is off).
  static void SetPartnerPlaces(Red::DynArray<Red::Vector4> places) {
    float xy[6]{};
    std::uint32_t n = 0;
    for (const auto &place : places) {
      if (n == 3)
        break;
      if (!Finite(place))
        continue;
      xy[2 * n] = place.X;
      xy[2 * n + 1] = place.Y;
      ++n;
    }
    engine::SetPartnerPlaces(xy, n);
  }
  static bool SpawnRiders(Red::Handle<Red::ent::Entity> vehicle) {
    return engine::AskRiders(vehicle);
  }

  // A vehicle named across games: a player's car, a shared world vehicle.
  static std::uint32_t CarOf(std::uint32_t player) { return proto::PlayerCar(player); }
  static std::uint32_t StreetOf(std::uint32_t id) { return proto::StreetCar(id); }
  static bool IsStreet(std::uint32_t vehicle) { return proto::IsStreetCar(vehicle); }
  static std::uint32_t TrafficIdOf(std::uint32_t vehicle) { return proto::TrafficOfSeat(vehicle); }
  // The game that runs it: a player's car its player's; a shared one its
  // owner's as the session has it now (a hand-over moves it).
  static std::uint32_t OwnerOf(std::uint32_t vehicle) {
    if (proto::IsStreetCar(vehicle))
      if (const auto owner = Runtime::Get().TrafficOwnerOf(proto::TrafficOfSeat(vehicle)))
        return owner;
    return proto::OwnerOfVehicle(vehicle);
  }

  // ---- our own vehicles ----

  // The destruction grid our car's game reports (VehicleGridDestructionEvent.state).
  static void NoteGrid(std::uint32_t vehicle, Red::DynArray<float> cells) {
    std::vector<float> values;
    for (std::uint32_t n = 0; n < cells.Size() && n < proto::kDamageGrid; ++n)
      values.push_back(cells[n]);
    Runtime::Get().NoteOwnGrid(vehicle, values);
  }
  // The body our car is now (each sample): another one than before is said
  // as that body was left, or whole (Runtime::OwnCarIs).
  static void OwnCar(std::uint32_t vehicle, Red::EntityID body) {
    Runtime::Get().OwnCarIs(vehicle, body.hash);
  }
  // A part came off our car (VehicleOnPartDetachedEvent).
  static void NotePart(std::uint32_t vehicle, Red::CName part) {
    Runtime::Get().NoteOwnPart(vehicle, part.hash);
  }
  // How one of our vehicles stands now; sent when it changed. A wreck says
  // when it blew up: seen now, or kept for that body from before (a new
  // session says our car again), else none (Runtime::OwnExplosion).
  static void SendDamage(std::uint32_t vehicle, Red::TweakDBID record, float health,
                         std::int32_t flags, std::int32_t tyres, std::int32_t windows,
                         std::uint32_t instigator) {
    auto &runtime = Runtime::Get();
    auto damage = runtime.OwnDamage(vehicle);
    const bool wasDestroyed = (damage.flags & proto::kDamageDestroyed) != 0;
    damage.vehicle = vehicle;
    damage.record = record.value;
    damage.health = std::isfinite(health) ? std::clamp(health, 0.f, 1.f) : 1.f;
    damage.flags = static_cast<std::uint8_t>(flags);
    damage.tyres = static_cast<std::uint8_t>(tyres);
    damage.windows = static_cast<std::uint8_t>(windows);
    const bool destroyed = (damage.flags & proto::kDamageDestroyed) != 0;
    if (destroyed && !wasDestroyed) {
      // On the session's clock; 0 before it is known (a wreck to the
      // others, never a fresh blast).
      damage.explodedUs = runtime.HostOf(runtime.OwnExplosion(vehicle, true));
      damage.instigator = instigator;
    }
    if (!destroyed) {
      runtime.OwnExplosion(vehicle, false);
      damage.explodedUs = 0; // repaired
      damage.instigator = 0;
    }
    runtime.SetOwnDamage(damage);
    runtime.SubmitWheels(damage);
  }
  // A car we no longer own (another player took it): forget what we said.
  static void ForgetDamage(std::uint32_t vehicle) { Runtime::Get().ForgetOwnDamage(vehicle); }

  // ---- what our V does ----

  // We hit a vehicle another game owns (kVehicleHit* flags; -1: no tyre or window).
  static void SendHit(std::uint32_t vehicle, float damage, std::int32_t flags, std::int32_t tyre,
                      std::int32_t window, Red::Vector4 position, Red::Vector4 direction) {
    Runtime::Get().SubmitWheels(proto::VehicleHit{.vehicle = vehicle,
                                                  .damage = damage,
                                                  .flags = static_cast<std::uint8_t>(flags),
                                                  .tyre = static_cast<std::int8_t>(tyre),
                                                  .window = static_cast<std::int8_t>(window),
                                                  .position = Of(position),
                                                  .direction = Of(direction)});
  }
  // Our V left `vehicle` the hard way, or by a plain exit from a car still
  // rolling (proto::ExitKind, kExit* flags).
  static void SendExit(std::uint32_t vehicle, std::int32_t kind, std::int32_t flags,
                       Red::Vector4 velocity) {
    if (kind < 0 || kind > static_cast<std::int32_t>(proto::ExitKind::Exploded))
      return;
    Runtime::Get().SubmitWheels(proto::VehicleExit{.vehicle = vehicle,
                                                   .kind = static_cast<proto::ExitKind>(kind),
                                                   .flags = static_cast<std::uint8_t>(flags),
                                                   .velocity = Of(velocity)});
  }
  // Our V's weapons in a vehicle (proto::SeatCombat; 0: none).
  static void SendCombat(std::int32_t mode, std::uint32_t vehicle, Red::TweakDBID weapon) {
    if (mode < 0 || mode > static_cast<std::int32_t>(proto::SeatCombat::Gunner))
      return;
    engine::PoseSeatCombat(mode);
    Runtime::Get().SubmitWheels(proto::VehicleCombat{
        .mode = static_cast<proto::SeatCombat>(mode), .vehicle = vehicle, .weapon = weapon.value});
  }
  // One shot of a vehicle's weapon our V fired.
  static void SendFire(std::uint32_t vehicle, Red::TweakDBID weapon, Red::TweakDBID slot,
                       Red::Vector4 target) {
    Runtime::Get().SubmitWheels(proto::MountedFire{
        .vehicle = vehicle, .weapon = weapon.value, .slot = slot.value, .target = Of(target)});
  }
  // Our V asks for (or leaves) a gunner seat of another player's vehicle.
  static void AskGunner(std::uint32_t vehicle, Red::CName seat, bool leave) {
    Runtime::Get().SubmitWheels(
        proto::GunnerRequest{.vehicle = vehicle, .seat = seat.hash, .leave = leave});
  }
  // Owner: our game could not seat the gunner of one of our vehicles.
  static void FreeGunner(std::uint32_t vehicle) {
    Runtime::Get().SubmitWheels(proto::Gunner{.vehicle = vehicle});
  }
  // Our aim as a gunner, relative to the vehicle (radians).
  static void SendAim(std::uint32_t vehicle, float yaw, float pitch, bool firing) {
    Runtime::Get().SubmitWheels(
        proto::GunnerAim{.vehicle = vehicle,
                         .yaw = yaw,
                         .pitch = pitch,
                         .flags = firing ? proto::kAimFiring : std::uint8_t{0}});
  }
  // Our car touched `player`'s car (its copy here), which pushed it by
  // `strength` (m/s): our game ran our side.
  static void NoteContact(std::uint32_t player, float strength) {
    Runtime::Get().NoteContact(player, strength);
  }
  // ... and its speed changed by `change` as that copy was by it.
  static void NoteJolt(std::uint32_t player, float change) {
    Runtime::Get().NoteJolt(player, change);
  }
  // ...and the push it gave theirs, for their game.
  static void SendBump(std::uint32_t other, Red::Vector4 impulse, Red::Vector4 position) {
    if (!Finite(impulse) || !Finite(position))
      return;
    Runtime::Get().SubmitWheels(
        proto::VehicleBump{.other = other, .impulse = Of(impulse), .position = Of(position)});
  }
  // Our car ran into one of the area owner's NPCs (its proxy here).
  static void SendRam(std::uint32_t npc, Red::Vector4 velocity, Red::Vector4 position,
                      std::int32_t flags) {
    Runtime::Get().SubmitWheels(proto::NpcRam{.npc = npc,
                                              .velocity = Of(velocity),
                                              .position = Of(position),
                                              .flags = static_cast<std::uint8_t>(flags)});
  }
  // Area owner: one of our shared vehicles chases `target` (0: nobody).
  static void SendChase(std::uint32_t id, std::uint32_t target, std::int32_t flags) {
    Runtime::Get().SubmitWheels(
        proto::Chase{.vehicle = id, .target = target, .flags = static_cast<std::uint8_t>(flags)});
  }

  // ---- what the others say ----

  static Red::DynArray<TandemWheelsEvent> TakeEvents() {
    Red::DynArray<TandemWheelsEvent> out;
    for (const auto &e : Runtime::Get().TakeWheelsEvents())
      out.EmplaceBack(TandemWheelsEvent{.kind = static_cast<std::int32_t>(e.kind),
                                        .player = e.player,
                                        .vehicle = e.vehicle,
                                        .a = e.a,
                                        .b = e.b,
                                        .c = e.c,
                                        .item = Red::TweakDBID(e.id),
                                        .slot = Red::TweakDBID(e.id2),
                                        .seat = Red::CName(e.id),
                                        .amount = e.amount,
                                        .npc = e.npc,
                                        .x = e.position.x,
                                        .y = e.position.y,
                                        .z = e.position.z,
                                        .dx = e.vector.x,
                                        .dy = e.vector.y,
                                        .dz = e.vector.z});
    return out;
  }
  // How a vehicle another game owns stands (known false: nothing heard).
  static TandemWheelsDamage DamageOf(std::uint32_t vehicle) {
    const auto damage = Runtime::Get().DamageOf(vehicle);
    if (!damage)
      return {.vehicle = vehicle};
    return {.known = true,
            .vehicle = vehicle,
            .record = Red::TweakDBID(damage->record),
            .health = damage->health,
            .flags = damage->flags,
            .tyres = damage->tyres,
            .windows = damage->windows,
            .instigator = damage->instigator};
  }
  // Its destruction grid, cell by cell (0..1), and the parts that came off.
  static float GridCell(std::uint32_t vehicle, std::int32_t cell) {
    const auto damage = Runtime::Get().DamageOf(vehicle);
    return damage && cell >= 0
               ? vehiclecombat::GridCell(damage->grid, static_cast<std::size_t>(cell))
               : 0.f;
  }
  // The points a copy's two layers are set to for its owner's dents (30:
  // the body's 15, the roof's 15; vehiclecombat::GridPoints), and the
  // stamp of those dents (an unknown vehicle's: an undented one's).
  static Red::DynArray<float> GridPoints(std::uint32_t vehicle) {
    Red::DynArray<float> out;
    const auto damage = Runtime::Get().DamageOf(vehicle);
    for (const float point : vehiclecombat::GridPoints(
             damage ? damage->grid : std::array<std::uint8_t, proto::kDamageGrid>{}))
      out.EmplaceBack(point);
    return out;
  }
  static std::uint32_t GridStamp(std::uint32_t vehicle) {
    const auto damage = Runtime::Get().DamageOf(vehicle);
    return vehiclecombat::GridStamp(damage ? damage->grid
                                           : std::array<std::uint8_t, proto::kDamageGrid>{});
  }
  static Red::DynArray<Red::CName> Parts(std::uint32_t vehicle) {
    Red::DynArray<Red::CName> out;
    if (const auto damage = Runtime::Get().DamageOf(vehicle))
      for (const auto part : damage->parts)
        out.EmplaceBack(Red::CName(part));
    return out;
  }
  // Who holds a vehicle's gunner seat (0: nobody), and where they aim.
  static std::uint32_t GunnerOf(std::uint32_t vehicle) {
    return Runtime::Get().GunnerOf(vehicle).gunner;
  }
  static Red::Vector4 AimOf(std::uint32_t vehicle) {
    // X yaw, Y pitch, Z 1 when firing, W 0 when nobody aims.
    const auto aim = Runtime::Get().AimOf(vehicle);
    if (!aim)
      return {0.f, 0.f, 0.f, 0.f};
    return {aim->yaw, aim->pitch, (aim->flags & proto::kAimFiring) ? 1.f : 0.f, 1.f};
  }
  // A player's weapons in a vehicle (proto::SeatCombat; 0: none).
  static std::int32_t SeatCombatOf(std::uint32_t player) {
    return static_cast<std::int32_t>(Runtime::Get().SeatCombatOf(player).mode);
  }
  // The pushes other players' cars gave ours that our game did not feel.
  static Red::DynArray<TandemWheelsPush> TakePushes() {
    return Pushes(Runtime::Get().TakeDuePushes());
  }
  // ...and gave the street's cars we run (`player`: the vehicle).
  static Red::DynArray<TandemWheelsPush> TakeStreetPushes() {
    return Pushes(Runtime::Get().TakeDueStreetPushes());
  }
  // A player's car (its copy here) pushed a street car we run by `strength`.
  static void NoteStreetContact(std::uint32_t vehicle, float strength) {
    Runtime::Get().NoteStreetContact(vehicle, strength);
  }
  static Red::DynArray<TandemWheelsPush>
  Pushes(const std::vector<vehiclecombat::BumpLedger::Push> &due) {
    Red::DynArray<TandemWheelsPush> out;
    for (const auto &push : due)
      out.EmplaceBack(TandemWheelsPush{.player = push.from,
                                       .dx = push.impulse.x,
                                       .dy = push.impulse.y,
                                       .dz = push.impulse.z,
                                       .x = push.position.x,
                                       .y = push.position.y,
                                       .z = push.position.z});
    return out;
  }

  // ---- the rules (core/include/tandem/vehicle_combat.hpp) ----

  // How our V left a vehicle (proto::ExitKind), from the exit state the game ran.
  static std::int32_t ExitKindOf(bool speed, bool collision, bool death, bool forced, bool bike,
                                 bool destroyed) {
    return static_cast<std::int32_t>(vehiclecombat::Classify({.speed = speed,
                                                              .collision = collision,
                                                              .death = death,
                                                              .forced = forced,
                                                              .bike = bike,
                                                              .destroyed = destroyed}));
  }
  static bool Rolls(std::int32_t kind, float speed, bool driver) {
    return vehiclecombat::Rolls(static_cast<proto::ExitKind>(kind), speed, driver);
  }
  static float RestSpeed() { return vehiclecombat::kRestSpeed; }
  static float RollSeconds() { return static_cast<float>(vehiclecombat::kRollUs) / 1e6f; }
  static std::int32_t RamFlags(float speed, bool crowd) {
    return vehiclecombat::RamFlags(speed, crowd);
  }
  static bool CollisionOurs(bool copy, bool weDrive, bool partnerDrives) {
    return vehiclecombat::CollisionOurs(copy, weDrive, partnerDrives);
  }
  // Quickhacks from a partner's passenger seat (SeatHacks.reds).
  static bool RidesWithPartner(bool session, bool seated, bool driving, std::uint32_t driver,
                               std::uint32_t owner) {
    return vehiclecombat::RidesWithPartner(session, seated, driving, driver, owner);
  }
  static std::int32_t SeatTargetOf(bool found, bool panel, bool there, float metres, float lost) {
    return static_cast<std::int32_t>(
        vehiclecombat::SeatTargetOf(found, panel, there, metres, lost));
  }
  // A dent the game reported on a body (its grid's 16 cells): how far from
  // its owner's word as last heard (none: undamaged), and what to do with it.
  static float GridApart(std::uint32_t vehicle, Red::DynArray<float> cells) {
    // Ours, or nobody's: said as it stands, nothing to compare.
    if (vehicle == 0 || OwnerOf(vehicle) == Runtime::Get().You())
      return 0.f;
    std::vector<float> values;
    for (std::uint32_t n = 0; n < cells.Size() && n < proto::kDamageGrid; ++n)
      values.push_back(cells[n]);
    const auto damage = Runtime::Get().DamageOf(vehicle);
    return vehiclecombat::GridApart(
        damage ? damage->grid : std::array<std::uint8_t, proto::kDamageGrid>{}, values);
  }
  // `vehicle` as RefOf names it (0: nobody shares it), `you` our player.
  static std::int32_t DentStep(std::uint32_t vehicle, std::uint32_t you, bool part, float apart) {
    return static_cast<std::int32_t>(vehiclecombat::DentStep(
        vehicle != 0, vehicle != 0 && OwnerOf(vehicle) == you, part, apart));
  }
  static float DentWait() { return vehiclecombat::kDentWait; }
  // The bit of a vehicle's damage a pane of glass is said by, from its
  // component's name (vehiclecombat::WindowBit); -1 for none.
  static std::int32_t WindowBit(Red::CString component) {
    return vehiclecombat::WindowBit(component.c_str());
  }

  RTTI_IMPL_TYPEINFO(TandemWheels);
  RTTI_IMPL_ALLOCATOR();
};
// How a vehicle another game runs is moved here (tandem/moves.hpp,
// tests/moves_test.cpp; System.reds MoveBody): `TandemMoveRules`. Pure: they
// only convert and call core, any thread may call them.
struct TandemMoveRules : Red::IScriptable {
  // The path of this run: 1 the engine's move, 2 held kinematic, 4 off.
  static std::int32_t MovePathOf(Red::CString mode, bool canMove, bool canHold) {
    return moves::Path(mode.c_str(), canMove, canHold);
  }
  static bool PathRefused(std::int32_t path) { return moves::PathRefused(path); }
  static float SnapDistanceOf() { return moves::kSnap; }
  // A body that does not follow: 1 woken now, 2 given up (teleported from
  // now on), 4 it followed; and its stalls after, times 8.
  static std::int32_t StallStep(float asked, float went, float gap, std::int32_t stalls,
                                bool woken) {
    const auto s = moves::StallStep(asked, went, gap, stalls, woken);
    return (s.wake ? 1 : 0) | (s.giveUp ? 2 : 0) | (s.followed ? 4 : 0) | (s.stalls * 8);
  }
  static bool StallSaid(std::int32_t stalledBodies) { return moves::StallSaid(stalledBodies); }
  static bool PathFails(std::int32_t stalledBodies, std::int32_t followed) {
    return moves::PathFails(stalledBodies, followed);
  }
  static bool ErrorWindow(float errorAt, float now) { return moves::ErrorWindow(errorAt, now); }
  static bool SameTransform(bool first, float dx, float dy, float dz, float dot) {
    return moves::Same(first, dx, dy, dz, dot);
  }
  static bool StaysAtRest(bool same, bool rested, float gap) {
    return moves::StaysAtRest(same, rested, gap);
  }
  static bool MayHold(bool hold, bool teleportOnly) { return moves::MayHold(hold, teleportOnly); }
  static bool GivesNoWay(std::int32_t state) { return moves::GivesNoWay(state); }
  static bool HoldLost(bool held, std::int32_t state) { return moves::HoldLost(held, state); }
  static bool MovesKinematic(bool kinematic, bool hold, bool held, bool teleportOnly, bool first,
                             float gap) {
    return moves::MovesKinematic(kinematic, hold, held, teleportOnly, first, gap);
  }
  static float MoveStep(float step) { return moves::MoveStep(step); }
  // 0 its first placement, 1 the path off, 2 it does not follow, 3 not held
  // yet, 4 too far.
  static std::int32_t SnapReason(bool first, bool kinematic, bool teleportOnly, bool hold,
                                 bool held) {
    return moves::SnapReason(first, kinematic, teleportOnly, hold, held);
  }
  static bool StillHeld(bool held, float at, float now) { return moves::StillHeld(held, at, now); }
  static bool RideTeleports(bool holdOff, std::int32_t waiting, std::int32_t frames) {
    return moves::RideTeleports(holdOff, waiting, frames);
  }

  RTTI_IMPL_TYPEINFO(TandemMoveRules);
  RTTI_IMPL_ALLOCATOR();
};

// Where a copy may be put beside our V's vehicle or our V (tandem/beside.hpp,
// its doctests in tests/beside_test.cpp; VehicleMoves.reds MoveBody). `kind`:
// 0 a car, 1 a bike, 2 our V on foot. Pure: any thread.
struct TandemBesideRules : Red::IScriptable {
  static Red::Vector4 Landing(std::int32_t ourKind, Red::Vector4 ours, float ourYaw,
                              std::int32_t kind, Red::Vector4 it, float yaw) {
    const auto at = beside::Landing(BoxOf(ourKind, ours, ourYaw), BoxOf(kind, it, yaw));
    return {at.x, at.y, at.z, 1.f};
  }
  static Red::Vector4 Step(std::int32_t ourKind, Red::Vector4 ours, float ourYaw, Red::Vector4 is,
                           std::int32_t kind, Red::Vector4 it, float yaw, float told,
                           float seconds) {
    const auto at =
        beside::Step(BoxOf(ourKind, ours, ourYaw), Of(is), BoxOf(kind, it, yaw), told, seconds);
    return {at.x, at.y, at.z, 1.f};
  }
  static float Told(float before, bool known, float went, float seconds) {
    return beside::Told(before, known, went, seconds);
  }
  // W 1: clear of us, it may jump; 0: its next step away.
  static Red::Vector4 Leave(std::int32_t ourKind, Red::Vector4 ours, float ourYaw, float going,
                            std::int32_t kind, Red::Vector4 is, float yaw, float told,
                            float seconds) {
    const auto next =
        beside::Leave(BoxOf(ourKind, ours, ourYaw), going, BoxOf(kind, is, yaw), told, seconds);
    return {next.at.x, next.at.y, next.at.z, next.apart ? 1.f : 0.f};
  }
  static Red::Quaternion Turned(Red::Quaternion is, Red::Quaternion said, float seconds) {
    const auto q =
        beside::Turned({is.i, is.j, is.k, is.r}, {said.i, said.j, said.k, said.r}, seconds);
    return {q.i, q.j, q.k, q.r};
  }
  static float Push(float impact, float ours, float told) {
    return beside::Push(impact, ours, told);
  }
  static float Over(float change, float before, float after, float told, bool bike) {
    return beside::Over(change, before, after, told, bike);
  }

  RTTI_IMPL_TYPEINFO(TandemBesideRules);
  RTTI_IMPL_ALLOCATOR();

private:
  static beside::Box BoxOf(std::int32_t kind, const Red::Vector4 &at, float yaw) {
    return beside::BoxOf(kind == 2   ? beside::Kind::Foot
                         : kind == 1 ? beside::Kind::Bike
                                     : beside::Kind::Car,
                         Of(at), yaw);
  }
};

// A partner's car our car runs into (tandem/ramming.hpp, tests/
// ramming_test.cpp; VehicleMoves.reds Ramming): `TandemRamRules`. Pure: any
// thread.
struct TandemRamRules : Red::IScriptable {
  // `ourBike`, `bike`: a bike's box, not a car's.
  static bool Rams(Red::Vector4 ours, Red::Vector4 oursVelocity, float oursYaw, bool ourBike,
                   Red::Vector4 theirs, Red::Vector4 theirsVelocity, float theirsYaw, bool bike) {
    return ramming::Rams({Of(ours), Of(oursVelocity), oursYaw, ourBike},
                         {Of(theirs), Of(theirsVelocity), theirsYaw, bike});
  }
  static bool Soon(Red::Vector4 ours, Red::Vector4 oursVelocity, float oursYaw, bool ourBike,
                   Red::Vector4 theirs, Red::Vector4 theirsVelocity, float theirsYaw, bool bike) {
    return ramming::Soon({Of(ours), Of(oursVelocity), oursYaw, ourBike},
                         {Of(theirs), Of(theirsVelocity), theirsYaw, bike});
  }
  static bool Comes(Red::Vector4 ours, Red::Vector4 oursVelocity, float oursYaw, bool ourBike,
                    Red::Vector4 theirs, Red::Vector4 theirsVelocity, float theirsYaw, bool bike) {
    return ramming::Comes({Of(ours), Of(oursVelocity), oursYaw, ourBike},
                          {Of(theirs), Of(theirsVelocity), theirsYaw, bike});
  }
  static float Jolt(float before, float now, float seconds) {
    return ramming::Jolt(before, now, seconds);
  }
  // What then (ramming::Then): 0 held, 1 loose, 2 free, 3 led back, 4 put
  // there, 5 too fast.
  static std::int32_t Next(std::int32_t phase, bool rams, bool soon, bool comes, bool hit,
                           float touch, bool bike, float since, float gap, float turned,
                           float speed, bool clear, bool seen, bool presses) {
    return static_cast<std::int32_t>(
        ramming::Next(static_cast<ramming::Phase>(phase), {.rams = rams,
                                                           .soon = soon,
                                                           .comes = comes,
                                                           .hit = hit,
                                                           .touch = touch,
                                                           .bike = bike,
                                                           .since = since,
                                                           .gap = gap,
                                                           .turned = turned,
                                                           .speed = speed,
                                                           .clear = clear,
                                                           .seen = seen,
                                                           .presses = presses}));
  }
  static bool Presses(Red::Vector4 is, float yaw, bool bike, Red::Vector4 said, Red::Vector4 their,
                      Red::Vector4 ours, Red::Vector4 oursVelocity, float oursYaw, bool ourBike,
                      float seconds) {
    return ramming::Presses({.at = Of(is), .yaw = yaw, .bike = bike}, Of(said), Of(their),
                            {Of(ours), Of(oursVelocity), oursYaw, ourBike}, seconds);
  }
  // Where it goes in the next `seconds` (`ours`: W 0, no car of ours).
  static Red::Vector4 Toward(Red::Vector4 is, float yaw, bool bike, Red::Vector4 said,
                             Red::Vector4 their, Red::Vector4 ours, Red::Vector4 oursVelocity,
                             float oursYaw, bool ourBike, bool back, float seconds) {
    const ramming::Body it{.at = Of(is), .yaw = yaw, .bike = bike};
    const ramming::Body car{Of(ours), Of(oursVelocity), oursYaw, ourBike};
    const auto to =
        ramming::Toward(it, Of(said), Of(their), ours.W > 0.f ? &car : nullptr, back, seconds);
    return {to.x, to.y, to.z, 1.f};
  }
  static float Angle(Red::Quaternion is, Red::Quaternion said) {
    return pose::Angle({is.i, is.j, is.k, is.r}, {said.i, said.j, said.k, said.r});
  }
  static Red::Quaternion Turned(Red::Quaternion is, Red::Quaternion said, float seconds) {
    const auto q =
        ramming::Turned({is.i, is.j, is.k, is.r}, {said.i, said.j, said.k, said.r}, seconds);
    return {q.i, q.j, q.k, q.r};
  }

  RTTI_IMPL_TYPEINFO(TandemRamRules);
  RTTI_IMPL_ALLOCATOR();
};
// What a remote player's puppet is due each tick (tandem/puppet_rules.hpp,
// tests/puppet_rules_test.cpp; System.reds DrivePuppets): `TandemPuppetRules`.
// Pure: any thread.
struct TandemPuppetRules : Red::IScriptable {
  // LookStep: 0 keep, 1 dress, 2 dress again, 3 a stand-in looked for.
  static std::int32_t LookStep(bool dressed, bool lookChanged, bool bodyOn, float lookRetryAt,
                               float now) {
    return static_cast<std::int32_t>(
        puppets::LookStep(dressed, lookChanged, bodyOn, lookRetryAt, now));
  }
  static bool StandsIn(Red::CString record) { return puppets::StandsIn(record.c_str()); }
  // DressStep: 0 hidden still, 1 shown, 2 shown as it is, its clothes late.
  static std::int32_t DressStep(bool clothesOn, float waited, bool again, bool needed) {
    return static_cast<std::int32_t>(puppets::DressStep(clothesOn, waited, again, needed));
  }
  // ArmStep: 0 keep, 1 armed again, 2 checked.
  static std::int32_t ArmStep(bool dressed, bool heldChanged, float armCheckAt, float now,
                              bool handBusy) {
    return static_cast<std::int32_t>(
        puppets::ArmStep(dressed, heldChanged, armCheckAt, now, handBusy));
  }
  static bool Reseats(bool dressed, bool seatChanged) {
    return puppets::Reseats(dressed, seatChanged);
  }
  static Red::CString ArmsGroup(Red::CString holstered) {
    return Red::CString(std::string(puppets::ArmsGroup(holstered.c_str())).c_str());
  }
  static bool ArmsPart(Red::CString component) { return puppets::ArmsPart(component.c_str()); }
  // ArmsStep: 0 keep, 1 its own arms hidden, 2 shown again.
  static std::int32_t ArmsStep(bool hide, bool hidden, float armsCheckAt, float now) {
    return static_cast<std::int32_t>(puppets::ArmsStep(hide, hidden, armsCheckAt, now));
  }
  // PlatesStep: 0 held, 1 shown and looked at again, 2 shown for good.
  static std::int32_t PlatesStep(bool settled, bool seen, float since) {
    return static_cast<std::int32_t>(puppets::PlatesStep(settled, seen, since));
  }
  static bool YieldsSeat(bool yielded, bool driverSeat, bool claimed) {
    return puppets::YieldsSeat(yielded, driverSeat, claimed);
  }
  // SeatStep: 0 keep, 1 tried, 2 checked.
  static std::int32_t SeatStep(bool wantsSeat, float seatRetryAt, bool seated, float seatCheckAt,
                               float now) {
    return static_cast<std::int32_t>(
        puppets::SeatStep(wantsSeat, seatRetryAt, seated, seatCheckAt, now));
  }
  static bool FollowsCar(bool car, bool ourWheel) { return puppets::FollowsCar(car, ourWheel); }
  static bool Posed(bool dressed, bool mirror) { return puppets::Posed(dressed, mirror); }
  static bool ReattachDue(bool controlled, float reattachAt, float now) {
    return puppets::ReattachDue(controlled, reattachAt, now);
  }
  static bool ControllerDue(bool mirror, bool controlled, bool wants, bool seatMoving) {
    return puppets::ControllerDue(mirror, controlled, wants, seatMoving);
  }
  static bool KeepsBody(bool mirror, bool controlled, bool mounted, bool inWorkspot, bool busy) {
    return puppets::KeepsBody(mirror, controlled, mounted, inWorkspot, busy);
  }
  static bool ArrivalDue(float arrivalAt, float now) { return puppets::ArrivalDue(arrivalAt, now); }
  static bool PutThere(float metres, float seconds) { return puppets::PutThere(metres, seconds); }
  // puppets::Jump: 0 plain, 1 hidden, 2 the glitch.
  static std::int32_t JumpOf(bool put, float metres, bool watches, std::int32_t tier, bool hidden,
                             bool unseen) {
    return static_cast<std::int32_t>(puppets::JumpOf({.put = put,
                                                      .metres = metres,
                                                      .watches = watches,
                                                      .tier = tier,
                                                      .hidden = hidden,
                                                      .unseen = unseen}));
  }
  static bool GuestUnseen(bool quest, bool fights, std::int32_t tier, float metres) {
    return puppets::GuestUnseen(quest, fights, tier, metres);
  }
  static bool GlitchOnScreen(bool watches, std::int32_t tier, bool moment) {
    return puppets::GlitchOnScreen(watches, tier, moment);
  }
  // puppets::SettleSeat, its answer in one number: the request on its way (0
  // none, 1 in, 2 out), + 4 x what to do (0 nothing, 1 take it out, 2 ask for
  // its seat anew, 3 build its body again), + 16 where its word has it for a
  // second, + 32 x the tries so far.
  static std::int32_t SettleSeat(std::int32_t want, std::int32_t seen, std::int32_t flight,
                                 float since, std::int32_t tries, bool rebuilt) {
    const auto step =
        puppets::SettleSeat(static_cast<puppets::SeatWant>(std::clamp(want, 0, 3)),
                            static_cast<puppets::SeatSeen>(std::clamp(seen, 0, 2)),
                            static_cast<puppets::SeatFlight>(std::clamp(flight, 0, 2)), since,
                            std::max(tries, 0), rebuilt);
    return static_cast<std::int32_t>(step.flight) + 4 * static_cast<std::int32_t>(step.act) +
           (step.steady ? 16 : 0) + 32 * step.tries;
  }
  // puppets::FootStep: 0 nothing, 1 hand our controller over again, 2 build
  // its body again, 3 it stands, moved by us.
  static std::int32_t FootStep(bool ours, float since, float again, bool inView) {
    return static_cast<std::int32_t>(puppets::FootStep(ours, since, again, inView));
  }
  static bool LostController(bool controlled, bool ours, bool held) {
    return puppets::LostController(controlled, ours, held);
  }
  static bool LostForGood(float lostFor) { return puppets::LostForGood(lostFor); }
  static float LostCheck() { return puppets::kLostCheck; }
  static bool SeatPoseLate(std::uint64_t posed, std::uint64_t seatPosed, float since) {
    return puppets::SeatPoseLate(posed, seatPosed, since);
  }
  static bool ColliderOff(bool off, float flat, float rise) {
    return puppets::ColliderOff(off, flat, rise);
  }
  // EnterMove, ExitMove: true for the engine's own entry or exit of the seat.
  static bool EnterMove(bool fromFoot, float distance, float vehicleSpeed, bool guarded) {
    return puppets::EnterMove(fromFoot, distance, vehicleSpeed, guarded) ==
           puppets::SeatMove::Animated;
  }
  static bool ExitMove(float sinceHardExit, float vehicleSpeed, bool guarded) {
    return puppets::ExitMove(sinceHardExit, vehicleSpeed, guarded) == puppets::SeatMove::Animated;
  }
  static float SeatMoveSeconds(float authored) { return puppets::SeatMoveSeconds(authored); }
  // VehicleGoStep: 0 deleted, 1 our V let out first, 2 waits, 3 let out
  // again and said.
  static std::int32_t VehicleGoStep(bool holds, bool mounted, float waited, float sinceOut) {
    return static_cast<std::int32_t>(puppets::VehicleGoStep(holds, mounted, waited, sinceOut));
  }
  static std::int32_t LostSeatStep(std::int32_t state, bool gone, float seconds,
                                   std::int32_t done) {
    return puppets::LostSeatStep(state, gone, seconds, done);
  }
  static std::int32_t SeatMoveEnd(bool mounted, bool inSeatSlot, bool inSeatWorkspot, float late) {
    return static_cast<std::int32_t>(
        puppets::SeatMoveEnd(mounted, inSeatSlot, inSeatWorkspot, late));
  }
  static float ReattachDelay(float sinceHardExit) { return puppets::ReattachDelay(sinceHardExit); }
  static bool ObstacleOn(bool mounted, bool away) { return puppets::ObstacleOn(mounted, away); }

  RTTI_IMPL_TYPEINFO(TandemPuppetRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemWheelsEvent, "TandemWheelsEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(vehicle);
  RTTI_PROPERTY(a);
  RTTI_PROPERTY(b);
  RTTI_PROPERTY(c);
  RTTI_PROPERTY(item);
  RTTI_PROPERTY(slot);
  RTTI_PROPERTY(seat);
  RTTI_PROPERTY(amount);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemWheelsDamage, "TandemWheelsDamage", {
  RTTI_PROPERTY(known);
  RTTI_PROPERTY(vehicle);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(health);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(tyres);
  RTTI_PROPERTY(windows);
  RTTI_PROPERTY(instigator);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemWheelsPush, "TandemWheelsPush", {
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemWheels, "TandemWheels", {
  RTTI_METHOD(CanMove);
  RTTI_METHOD(Move);
  RTTI_METHOD(MoveSeconds);
  RTTI_METHOD(RideEarly);
  RTTI_METHOD(RideEarlyIs);
  RTTI_METHOD(RideEarlyFor);
  RTTI_METHOD(RideMovedEarly);
  RTTI_METHOD(RideEarlyMiss);
  RTTI_METHOD(RideEarlyReport);
  RTTI_METHOD(CameraWatch);
  RTTI_METHOD(CameraWatchCar);
  RTTI_METHOD(CameraReport);
  RTTI_METHOD(CameraDump);
  RTTI_METHOD(RideRecord);
  RTTI_METHOD(CanHold);
  RTTI_METHOD(Hold);
  RTTI_METHOD(TakeIntoPhysics);
  RTTI_METHOD(Held);
  RTTI_METHOD(AimGuns);
  RTTI_METHOD(StopAim);
  RTTI_METHOD(GunAims);
  RTTI_METHOD(GunsState);
  RTTI_METHOD(PhysicsState);
  RTTI_METHOD(PhysicsReady);
  RTTI_METHOD(DissolveEvent);
  RTTI_METHOD(NoteTeleport);
  RTTI_METHOD(TeleportPending);
  RTTI_METHOD(Dispose);
  RTTI_METHOD(DisposeBySystem);
  RTTI_METHOD(CrowdSpawned);
  RTTI_METHOD(ForgetDisposals);
  RTTI_METHOD(HideForGood);
  RTTI_METHOD(CanRemoveLeftover);
  RTTI_METHOD(RemoveLeftover);
  RTTI_METHOD(DeleteVehicle);
  RTTI_METHOD(VehiclesWaiting);
  RTTI_METHOD(DeleteBody);
  RTTI_METHOD(BodyLeaving);
  RTTI_METHOD(BodiesLeaving);
  RTTI_METHOD(LeavingBodies);
  RTTI_METHOD(TakeBodyToHide);
  RTTI_METHOD(HoldBodies);
  RTTI_METHOD(VehicleWaits);
  RTTI_METHOD(SetPartnerPlaces);
  RTTI_METHOD(SpawnRiders);
  RTTI_METHOD(CarOf);
  RTTI_METHOD(StreetOf);
  RTTI_METHOD(IsStreet);
  RTTI_METHOD(TrafficIdOf);
  RTTI_METHOD(OwnerOf);
  RTTI_METHOD(NoteGrid);
  RTTI_METHOD(NotePart);
  RTTI_METHOD(SendDamage);
  RTTI_METHOD(OwnCar);
  RTTI_METHOD(ForgetDamage);
  RTTI_METHOD(SendHit);
  RTTI_METHOD(SendExit);
  RTTI_METHOD(SendCombat);
  RTTI_METHOD(SendFire);
  RTTI_METHOD(AskGunner);
  RTTI_METHOD(FreeGunner);
  RTTI_METHOD(SendAim);
  RTTI_METHOD(NoteContact);
  RTTI_METHOD(NoteJolt);
  RTTI_METHOD(SendBump);
  RTTI_METHOD(SendRam);
  RTTI_METHOD(SendChase);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(DamageOf);
  RTTI_METHOD(GridCell);
  RTTI_METHOD(Parts);
  RTTI_METHOD(GunnerOf);
  RTTI_METHOD(AimOf);
  RTTI_METHOD(SeatCombatOf);
  RTTI_METHOD(TakePushes);
  RTTI_METHOD(TakeStreetPushes);
  RTTI_METHOD(NoteStreetContact);
  RTTI_METHOD(ExitKindOf);
  RTTI_METHOD(Rolls);
  RTTI_METHOD(RestSpeed);
  RTTI_METHOD(RollSeconds);
  RTTI_METHOD(RamFlags);
  RTTI_METHOD(CollisionOurs);
  RTTI_METHOD(RidesWithPartner);
  RTTI_METHOD(SeatTargetOf);
  RTTI_METHOD(GridPoints);
  RTTI_METHOD(GridStamp);
  RTTI_METHOD(GridApart);
  RTTI_METHOD(DentStep);
  RTTI_METHOD(DentWait);
  RTTI_METHOD(WindowBit);
});

namespace tandem::plugin::engine {
// Game thread, every frame: up to four of the disposals asked for, each by
// its crowd manager when one has it, through the population system when it
// spawned it, else entEntity.Dispose
// outside the scene's detach phase (the dispose gate); one the gate refuses
// waits for a later frame.
namespace {
// Frames a body to hide waits for the scene (no request pending, outside the
// detach phase) before it is given up: 10 s at 60 frames a second.
constexpr std::uint32_t kHideWait = 600;

// Whether someone of ours got into a body since its removal was asked for
// (our V, a partner's puppet, a pinned NPC: Traffic.reds
// TandemTraffic.DisposalHeld), asked as it is finally removed (the scene may
// refuse it up to 10 s). A car removed with someone seated froze the game
// (research engine/vehicles.md §13.101). No answer (the script missing):
// removed as before, said once.
// A script class's static function by its qualified name ("Class::Func"),
// found once. redscript registers a class's static functions as globals
// named "Class::Func;Params", in neither of the class's own lists, so
// Red::CallStatic never finds them (research engine/re.md §13.13): every
// call of ours made that way here failed, "could not be asked" each time
// (2026-12-20, 2026-12-21). Not found (the scripts not loaded yet): looked
// for again at the next call. Game thread only.
RED4ext::CBaseFunction *ScriptStatic(std::string_view qualified) {
  static std::vector<std::pair<std::string, RED4ext::CBaseFunction *>> s_found;
  for (const auto &[name, function] : s_found)
    if (name == qualified)
      return function;
  RED4ext::DynArray<RED4ext::CBaseFunction *> globals;
  RED4ext::CRTTISystem::Get()->GetGlobalFunctions(globals);
  for (auto *function : globals) {
    const std::string_view full = function->fullName.ToString();
    if (full.starts_with(qualified) &&
        (full.size() == qualified.size() || full[qualified.size()] == ';')) {
      s_found.emplace_back(qualified, function);
      return function;
    }
  }
  return nullptr;
}

// Calls a script class's static function (ScriptStatic): false when it is
// not there or its types are not the arguments' (nothing ran).
template <typename... Args> bool CallScriptStatic(std::string_view qualified, Args &&...args) {
  auto *function = ScriptStatic(qualified);
  return function && Red::CallFunction(function, std::forward<Args>(args)...);
}

// A script's answer (1 or 0) about a body, asked of the abstract
// TandemEntities (Entities.reds); -1: the call never ran.
std::int32_t AskScript(std::string_view qualified, const Red::Handle<Red::ent::Entity> &entity) {
  std::int32_t answer = -1;
  Red::Handle<Red::ent::Entity> asked = entity;
  if (!CallScriptStatic(qualified, answer, asked))
    return -1;
  return answer;
}

bool DisposalHeld(const Red::Handle<Red::ent::Entity> &entity) {
  const auto held = AskScript("TandemEntities::AskDisposalHeld", entity);
  if (held < 0) {
    static bool s_said = false;
    if (!std::exchange(s_said, true))
      log::Warn(
          "dispose: TandemEntities.AskDisposalHeld could not be asked: bodies removed unasked");
    return false;
  }
  return held == 1;
}

// Game thread, every frame: up to eight of the bodies the scripts hide for
// good (HideForGood).
void RunHides() {
  std::vector<Hide> now;
  {
    std::scoped_lock lock(g_disposeLock);
    if (g_hides.empty())
      return;
    const auto n = std::min<std::size_t>(g_hides.size(), 8);
    now.assign(g_hides.begin(), g_hides.begin() + static_cast<std::ptrdiff_t>(n));
    g_hides.erase(g_hides.begin(), g_hides.begin() + static_cast<std::ptrdiff_t>(n));
  }
  std::vector<Hide> later;
  for (auto &hide : now) {
    if (!hide.entity)
      continue;
    // A crowd manager's passer-by goes its manager's way (despawned by its
    // next update, as the crowd thins), never detached behind it.
    if (MarkIfCrowdAgent(hide.entity.instance) == 1)
      continue;
    // The scene's request, as entEntity.Dispose's (§13.157): never during
    // its detach phase, never over one pending. A body already detached (the
    // crowd's pool, streaming) is hidden all the same: its request is then a
    // no-op (one waited 10 s for its attach, 2026-11-29).
    if (!DisposeAllowed(hide.entity.instance, false)) {
      if (++hide.frames < kHideWait) {
        later.push_back(std::move(hide));
      } else {
        Degradations::Get().Fallback(
            "body not hidden", "a body to hide had a scene request pending for 10 s: not hidden");
      }
      continue;
    }
    Red::CallVirtual(hide.entity.instance, "HideIrreversibly");
  }
  if (!later.empty()) {
    std::scoped_lock lock(g_disposeLock);
    g_hides.insert(g_hides.end(), later.begin(), later.end());
  }
}

// Game thread, every kWatchEvery frames: the bodies given up out of their
// scene (Watched). Freed: forgotten. Attached again: queued to be removed
// (its 600 tries anew).
void RunWatched() {
  static std::uint32_t s_frames = 0;
  if (++s_frames < kWatchEvery)
    return;
  s_frames = 0;
  // Out of the lock: a handle of ours that is the last one frees its
  // entity when it goes, an engine call.
  std::vector<Watched> all;
  {
    std::scoped_lock lock(g_disposeLock);
    all.swap(g_watched);
  }
  std::vector<Watched> kept;
  for (auto &watched : all) {
    const auto entity = watched.entity.Lock();
    if (!entity)
      continue;
    if (EntityDetached(entity.instance)) {
      kept.push_back(std::move(watched));
      continue;
    }
    std::scoped_lock lock(g_disposeLock);
    if (g_disposals.size() >= kDisposalsMost) {
      kept.push_back(std::move(watched)); // the queue is full: looked at again later
      continue;
    }
    g_disposals.push_back(entity);
    if (watched.systemOnly)
      g_systemOnly.push_back(entity);
    log::Debug("dispose: a body given up out of its scene is attached again: queued");
  }
  if (kept.empty())
    return;
  std::scoped_lock lock(g_disposeLock);
  g_watched.insert(g_watched.end(), std::make_move_iterator(kept.begin()),
                   std::make_move_iterator(kept.end()));
}

// Game thread, every frame: up to four of the gated deletions (RemoveLeftover,
// DeleteVehicle), each once its scene is quiet (attached, no request
// pending, outside the detach phase: the gate) and no teleport of ours is
// queued on it; then the script deletes it (a left-over: looked at again
// first). One no longer the script's to delete is dropped. Put off 600
// times: given up, the body stays (`car left behind`); a left-over is
// queued again by its sweep later.
bool StillWanted(const Red::Handle<Red::ent::Entity> &entity, bool vehicle) {
  bool wanted = false;
  Red::Handle<Red::ent::Entity> asked = entity;
  if (vehicle)
    return CallScriptStatic("TandemEntities::StillToDelete", wanted, asked) && wanted;
  return CallScriptStatic("TandemLeftovers::Listed", wanted, asked) && wanted;
}

void RunGatedDeletes() {
  std::vector<GatedDelete> now;
  {
    std::scoped_lock lock(g_disposeLock);
    if (g_gated.empty())
      return;
    const auto n = std::min(g_gated.size(), kGatedPerFrame);
    now.assign(std::make_move_iterator(g_gated.begin()),
               std::make_move_iterator(g_gated.begin() + static_cast<std::ptrdiff_t>(n)));
    g_gated.erase(g_gated.begin(), g_gated.begin() + static_cast<std::ptrdiff_t>(n));
  }
  std::vector<GatedDelete> later;
  for (auto &item : now) {
    if (!item.entity)
      continue;
    if (!DisposeAllowed(item.entity.instance, true) ||
        TeleportPending(item.entity.instance->entityID.hash)) {
      // Deleted meanwhile, seen again, taken off its list: out of the
      // queue, nothing said.
      if (!StillWanted(item.entity, item.vehicle))
        continue;
      if (++item.frames >= kDisposalTries) {
        Degradations::Get().Fallback("car left behind",
                                     "its scene refused its removal 600 times: it stays for now");
        continue;
      }
      later.push_back(std::move(item));
      continue;
    }
    if (item.vehicle) {
      bool removed = false;
      Red::Handle<Red::ent::Entity> asked = item.entity;
      if (!CallScriptStatic("TandemEntities::DeleteNow", removed, asked)) {
        static bool s_said = false;
        if (!std::exchange(s_said, true))
          log::Warn("dispose: TandemEntities.DeleteNow could not be asked: nothing deleted");
      }
    } else if (AskScript("TandemEntities::AskRemoveLeftover", item.entity) < 0) {
      static bool s_said = false;
      if (!std::exchange(s_said, true))
        log::Warn("dispose: TandemEntities.AskRemoveLeftover could not be asked: nothing deleted");
    }
  }
  if (later.empty())
    return;
  std::scoped_lock lock(g_disposeLock);
  g_gated.insert(g_gated.end(), std::make_move_iterator(later.begin()),
                 std::make_move_iterator(later.end()));
}

// One body's deletion now (its script's DeleteEntity).
void DeleteBodyNow(const Red::Handle<Red::ent::Entity> &entity) {
  bool removed = false;
  Red::Handle<Red::ent::Entity> asked = entity;
  if (!CallScriptStatic("TandemEntities::DeleteNow", removed, asked)) {
    static bool s_said = false;
    if (!std::exchange(s_said, true))
      log::Warn("bodies: TandemEntities.DeleteNow could not be asked: nothing deleted");
  }
}

// The counts, when they changed and at most every ten seconds.
void SayBodies(const BodyCounts &counts, std::size_t waiting) {
  static std::uint64_t s_deleted = 0;
  static std::chrono::steady_clock::time_point s_next{};
  const auto now = std::chrono::steady_clock::now();
  if (counts.deleted + counts.anyway == s_deleted || now < s_next)
    return;
  s_deleted = counts.deleted + counts.anyway;
  s_next = now + std::chrono::seconds(10);
  log::Info("bodies: {} of ours deleted so far, {} waited for their scene ({:.2f} s at most), {} "
            "hidden meanwhile, {} deleted without its leave; {} waiting",
            s_deleted, counts.waited, counts.longest, counts.hidden, counts.anyway, waiting);
}

// Game thread, every frame: the characters' bodies to delete
// (npcs::RemovalStep). Never two of our locks nor one of ours across an
// engine or script call.
void RunBodyDeletes() {
  static BodyCounts s_counts;
  std::vector<BodyDelete> now;
  {
    std::scoped_lock lock(g_disposeLock);
    if (!g_bodies.empty()) {
      const auto n = std::min(g_bodies.size(), kBodiesPerFrame);
      const auto end = g_bodies.begin() + static_cast<std::ptrdiff_t>(n);
      now.assign(std::make_move_iterator(g_bodies.begin()), std::make_move_iterator(end));
      g_bodies.erase(g_bodies.begin(), end);
    }
  }
  if (now.empty()) {
    SayBodies(s_counts, 0);
    return;
  }
  std::vector<BodyDelete> later;
  std::vector<std::uint64_t> done, hide;
  const float hold = g_bodyHold.load(std::memory_order_relaxed);
  for (auto &body : now) {
    auto *entity = body.entity.instance;
    const auto id = entity->entityID.hash;
    const auto at = std::chrono::steady_clock::now();
    const float since = std::chrono::duration<float>(at - body.asked).count();
    // (Held by the test: hidden as for a busy scene. Let go of, by its time or
    // by the hold turned off, it waits anew for its scene's leave.)
    const bool held = since < hold;
    if (held)
      body.from = at;
    const float waited = held ? std::min(since, npcs::kRemovalHide)
                              : std::chrono::duration<float>(at - body.from).count();
    const bool quiet = !held && engine::DisposeAllowed(entity, true) && !TeleportPending(id);
    // (Deleted another way meanwhile: nothing left to do.)
    if (!quiet && !StillWanted(body.entity, true)) {
      done.push_back(id);
      continue;
    }
    switch (npcs::RemovalStep(quiet, engine::SceneDetaching(entity), body.hidden, waited)) {
    case npcs::Removal::Hide:
      ++s_counts.hidden;
      body.hidden = true;
      hide.push_back(id);
      later.push_back(std::move(body));
      continue;
    case npcs::Removal::Wait:
      later.push_back(std::move(body));
      continue;
    case npcs::Removal::Anyway:
      ++s_counts.anyway;
      Degradations::Get().Fallback("body deleted late",
                                   std::format("its scene refused it for {:.1f} s", waited));
      break;
    case npcs::Removal::Delete:
      ++s_counts.deleted;
      break;
    }
    // (A frame's wait is every deletion's: counted from the hiding's.)
    s_counts.waited += waited >= npcs::kRemovalHide ? 1 : 0;
    s_counts.longest = std::max(s_counts.longest, waited);
    DeleteBodyNow(body.entity);
    done.push_back(id);
  }
  std::size_t waiting = 0;
  {
    std::scoped_lock lock(g_disposeLock);
    std::erase_if(g_leaving, [&](auto id) { return std::ranges::contains(done, id); });
    std::erase_if(g_toHide, [&](auto id) { return std::ranges::contains(done, id); });
    for (const auto id : hide)
      if (std::ranges::contains(g_leaving, id))
        g_toHide.push_back(id);
    // (Not those forgotten meanwhile, ForgetDisposals: their world is gone.)
    for (auto &body : later)
      if (std::ranges::contains(g_leaving, body.entity.instance->entityID.hash))
        g_bodies.push_back(std::move(body));
    waiting = g_bodies.size();
    g_anyLeaving.store(!g_leaving.empty(), std::memory_order_relaxed);
  }
  SayBodies(s_counts, waiting);
}
} // namespace

void RunDisposals() {
  RunHides();
  RunWatched();
  RunGatedDeletes();
  RunBodyDeletes();
  std::vector<Red::Handle<Red::ent::Entity>> now;
  {
    std::scoped_lock lock(g_disposeLock);
    if (g_disposals.empty())
      return;
    const auto n = std::min<std::size_t>(g_disposals.size(), 4);
    now.assign(g_disposals.begin(), g_disposals.begin() + static_cast<std::ptrdiff_t>(n));
    g_disposals.erase(g_disposals.begin(), g_disposals.begin() + static_cast<std::ptrdiff_t>(n));
  }
  std::vector<Red::Handle<Red::ent::Entity>> later;
  // Whether it was asked by DisposeBySystem (taken off that list).
  const auto takeSystemOnly = [](const Red::Handle<Red::ent::Entity> &entity) {
    std::scoped_lock lock(g_disposeLock);
    const auto it = std::ranges::find_if(
        g_systemOnly, [&](const auto &e) { return e.instance == entity.instance; });
    if (it == g_systemOnly.end())
      return false;
    g_systemOnly.erase(it);
    return true;
  };
  // The times it was put off so far, forgotten (served, or given up).
  const auto takeWaits = [](const Red::Handle<Red::ent::Entity> &entity) {
    std::scoped_lock lock(g_disposeLock);
    const auto it = std::ranges::find_if(
        g_disposalWaits, [&](const auto &wait) { return wait.first == entity.instance; });
    if (it == g_disposalWaits.end())
      return std::uint32_t{0};
    const auto waits = it->second;
    g_disposalWaits.erase(it);
    return waits;
  };
  for (auto &entity : now) {
    if (!entity)
      continue;
    const auto waits = takeWaits(entity);
    // Someone got into it meanwhile: it stays, out of the queue.
    if (DisposalHeld(entity)) {
      takeSystemOnly(entity);
      Degradations::Get().Fallback("body not removed",
                                   "someone got into a vehicle of ours before its removal: kept");
      continue;
    }
    // A crowd manager's agent (a traffic car, a passer-by, often detached in
    // the crowd's pool) goes only its manager's way: freed behind it, the
    // crowd's walk wrote through it (vehicles.md §13.192). Not knowing, no
    // entity the population system spawned is removed (RemoveIfStubbed).
    const int agent = MarkIfCrowdAgent(entity.instance);
    if (agent == 1) {
      takeSystemOnly(entity);
      continue;
    }
    // A teleport of ours still queued on it (puppets.md §13.198): after it.
    if (!DisposeAllowed(entity.instance) || TeleportPending(entity.instance->entityID.hash)) {
      if (waits + 1 >= kDisposalTries) {
        const bool systemOnly = takeSystemOnly(entity);
        // Out of its scene: on nobody's screen, watched (Watched).
        if (EntityDetached(entity.instance)) {
          std::scoped_lock lock(g_disposeLock);
          if (g_watched.size() < kWatchedMost) {
            g_watched.push_back({entity, systemOnly});
            continue;
          }
        }
        Degradations::Get().Fallback(
            "body not removed",
            "a body of ours to remove was refused by its scene 600 times: left where it is");
        continue;
      }
      later.push_back(entity);
      std::scoped_lock lock(g_disposeLock);
      g_disposalWaits.emplace_back(entity.instance, waits + 1);
      continue;
    }
    const bool systemOnly = takeSystemOnly(entity);
    if (RemoveIfStubbed(entity.instance, agent == 0) == 0 && !systemOnly)
      Red::CallVirtual(entity.instance, "Dispose");
  }
  if (!later.empty()) {
    std::scoped_lock lock(g_disposeLock);
    g_disposals.insert(g_disposals.end(), later.begin(), later.end());
  }
}
} // namespace tandem::plugin::engine

RTTI_DEFINE_CLASS(tandem::plugin::TandemMoveRules, "TandemMoveRules", {
  RTTI_METHOD(MovePathOf);
  RTTI_METHOD(PathRefused);
  RTTI_METHOD(SnapDistanceOf);
  RTTI_METHOD(StallStep);
  RTTI_METHOD(StallSaid);
  RTTI_METHOD(PathFails);
  RTTI_METHOD(ErrorWindow);
  RTTI_METHOD(SameTransform);
  RTTI_METHOD(StaysAtRest);
  RTTI_METHOD(MayHold);
  RTTI_METHOD(GivesNoWay);
  RTTI_METHOD(HoldLost);
  RTTI_METHOD(MovesKinematic);
  RTTI_METHOD(MoveStep);
  RTTI_METHOD(SnapReason);
  RTTI_METHOD(StillHeld);
  RTTI_METHOD(RideTeleports);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemBesideRules, "TandemBesideRules", {
  RTTI_METHOD(Landing);
  RTTI_METHOD(Step);
  RTTI_METHOD(Leave);
  RTTI_METHOD(Told);
  RTTI_METHOD(Turned);
  RTTI_METHOD(Push);
  RTTI_METHOD(Over);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemRamRules, "TandemRamRules", {
  RTTI_METHOD(Comes);
  RTTI_METHOD(Presses);
  RTTI_METHOD(Rams);
  RTTI_METHOD(Soon);
  RTTI_METHOD(Jolt);
  RTTI_METHOD(Next);
  RTTI_METHOD(Toward);
  RTTI_METHOD(Angle);
  RTTI_METHOD(Turned);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemPuppetRules, "TandemPuppetRules", {
  RTTI_METHOD(LookStep);
  RTTI_METHOD(DressStep);
  RTTI_METHOD(StandsIn);
  RTTI_METHOD(ArmStep);
  RTTI_METHOD(ArmsGroup);
  RTTI_METHOD(ArmsPart);
  RTTI_METHOD(ArmsStep);
  RTTI_METHOD(PlatesStep);
  RTTI_METHOD(Reseats);
  RTTI_METHOD(YieldsSeat);
  RTTI_METHOD(SeatStep);
  RTTI_METHOD(FollowsCar);
  RTTI_METHOD(Posed);
  RTTI_METHOD(ReattachDue);
  RTTI_METHOD(ControllerDue);
  RTTI_METHOD(KeepsBody);
  RTTI_METHOD(ArrivalDue);
  RTTI_METHOD(PutThere);
  RTTI_METHOD(JumpOf);
  RTTI_METHOD(GuestUnseen);
  RTTI_METHOD(GlitchOnScreen);
  RTTI_METHOD(SettleSeat);
  RTTI_METHOD(FootStep);
  RTTI_METHOD(LostController);
  RTTI_METHOD(LostForGood);
  RTTI_METHOD(LostCheck);
  RTTI_METHOD(SeatPoseLate);
  RTTI_METHOD(ColliderOff);
  RTTI_METHOD(EnterMove);
  RTTI_METHOD(ExitMove);
  RTTI_METHOD(SeatMoveSeconds);
  RTTI_METHOD(VehicleGoStep);
  RTTI_METHOD(LostSeatStep);
  RTTI_METHOD(SeatMoveEnd);
  RTTI_METHOD(ReattachDelay);
  RTTI_METHOD(ObstacleOn);
});
