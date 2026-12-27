// What scripts/tandem/Traffic.reds and Police.reds can call: `TandemStreet`
// static functions and their structs (docs/architecture/traffic.md,
// police.md). Declared on the script side in
// scripts/tandem/StreetNatives.reds: keep the two in sync
// (tools/check-natives.py reads every pair). All of these run on the game
// thread.

// The SDK's headers need its main header first (own group: keep it first).
#include <RED4ext/RED4ext.hpp>

#include "combat.hpp"
#include "engine/crowd.hpp"
#include "engine/lamps.hpp"
#include "mods.hpp"
#include "regions.hpp"
#include "runtime.hpp"

#include "tandem/regions.hpp"
#include "tandem/traffic.hpp"

#include <RED4ext/Scripting/Natives/Generated/Quaternion.hpp>
#include <RED4ext/Scripting/Natives/Generated/Vector4.hpp>
#include <RED4ext/Scripting/Natives/Generated/ent/EntityID.hpp>
#include <RedLib.hpp>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <vector>

namespace tandem::plugin {
namespace {
// A world vehicle its owner's game has and ours lacks (a modded car in
// traffic): the vanilla default car, in its own look.
std::uint64_t VehicleHere(const proto::TrafficSpawn &spawn) {
  return ModRecords::Get().Resolve(mods::Kind::Vehicle, spawn.record, {},
                                   regions::Announcer(spawn.id));
}

// The counter of the last id we gave a vehicle of ours (NewId): the
// plugin's, not the scripts', which a save loaded inside the session makes
// anew while the session's record still holds the ids they gave.
std::atomic<std::uint32_t> g_lastCounter{0};
} // namespace

void SeedTrafficIds(std::uint32_t floor) {
  auto last = g_lastCounter.load(std::memory_order_relaxed);
  while (!g_lastCounter.compare_exchange_weak(last, regions::SeedCounter(last, floor),
                                              std::memory_order_relaxed))
    ;
}

// One thing that happened to a shared vehicle, or a crime of our V seen by
// the area's owner. Plain fields only (the script VM aligns struct locals
// to 8).

struct TandemStreetEvent {
  // 1 spawn, 2 gone, 3 status, 4 hit (owner), 5 crime (ours), 6 give (owner),
  // 7 take (ours now), 8 owner changed
  std::int32_t kind{};
  std::uint32_t id{};
  Red::TweakDBID record;
  Red::CName appearance;
  Red::EntityID entity;
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
  std::int32_t flags{}; // spawn, status: kTraffic*; hit: kTrafficHit*; crime: kCrime*
  // gone: 0 away, 1 taken, 2 removed; crime: its kind; take: kHandover*
  // (16: inherited); owner: who ran it
  std::int32_t reason{};
  // gone taken: whose car it is now; hit: who; give: to whom; take: from
  // whom; owner: who runs it now
  std::uint32_t player{};
  float amount{};         // status, take: health 0..1; hit: damage; crime: share of health
  float dx{}, dy{}, dz{}; // hit: the push (collision) or the way it went; take: velocity
  std::uint32_t npc{};    // crime: the victim or witness as shared
  std::int32_t attack{};  // crime: gamedataAttackType
};
static_assert(alignof(TandemStreetEvent) <= 8, "the script VM aligns struct locals to 8");

// One shared vehicle as the session's record has it.
struct TandemStreetCar {
  std::uint32_t id{};
  Red::TweakDBID record;
  Red::CName appearance;
  Red::EntityID entity;
  float x{}, y{}, z{};
  float i{}, j{}, k{}, r{1.f};
  std::int32_t flags{};
  float health{1.f};
  // Record only (TandemStreet.Record): who runs it, and whether we show it
  // as a proxy (Shared's list).
  std::uint32_t owner{};
  bool shown{};
};
static_assert(alignof(TandemStreetCar) <= 8, "the script VM aligns struct locals to 8");

// A traffic light's colour: another game's word (owner: that game; full: it
// named every light it knows round its V) or our own game's (owner 0).
struct TandemStreetLight {
  Red::EntityID entity;
  std::uint32_t owner{};
  std::int32_t color{};
  bool full{};
};
static_assert(alignof(TandemStreetLight) <= 8, "the script VM aligns struct locals to 8");

struct TandemStreet : Red::IScriptable {
  // A new id for a vehicle of ours shared from now on: the announcer's
  // player id and a counter that goes on for as long as the game runs
  // (traffic::NextCounter), never one given in this session before, a
  // world loaded inside it included.
  static std::uint32_t NewId(std::uint32_t owner) {
    auto last = g_lastCounter.load(std::memory_order_relaxed);
    while (!g_lastCounter.compare_exchange_weak(last, traffic::NextCounter(last),
                                                std::memory_order_relaxed))
      ;
    return proto::MakeTrafficId(owner, traffic::NextCounter(last));
  }
  // The game that announced it (its id says so), and the one that runs it
  // now (a hand-over moves it; 0: not one the session knows).
  static std::uint32_t OwnerOf(std::uint32_t id) { return proto::TrafficOwner(id); }
  static std::uint32_t RunBy(std::uint32_t id) { return Runtime::Get().TrafficOwnerOf(id); }
  // NpcSeat's owner for a seat in a shared vehicle, and back.
  static std::uint32_t SeatOwner(std::uint32_t id) { return proto::TrafficSeatOwner(id); }
  static bool IsStreetSeat(std::uint32_t owner) { return proto::IsTrafficSeat(owner); }
  static std::uint32_t CarOfSeat(std::uint32_t owner) { return proto::TrafficOfSeat(owner); }

  // Area owner: a world vehicle we share from now on. `racer`: a racer of
  // ours or a car our V drives remotely, announced wherever it is
  // (traffic::AnnouncedAnywhere).
  static void SendSpawn(std::uint32_t id, Red::TweakDBID record, Red::CName appearance,
                        Red::EntityID entity, Red::Vector4 position, Red::Quaternion orientation,
                        std::int32_t flags, bool racer) {
    if (racer)
      Runtime::Get().MarkRacerSpawn(id);
    Runtime::Get().SubmitStreet(proto::TrafficSpawn{
        .id = id,
        .record = record.value,
        .appearance = appearance.hash,
        .entity = entity.hash,
        .position = {position.X, position.Y, position.Z},
        .orientation = {orientation.i, orientation.j, orientation.k, orientation.r},
        .flags = static_cast<std::uint16_t>(flags)});
  }
  // Area owner, ten times a second: every shared vehicle as it is now (its
  // lamps, horn and doors: proto::kTrafficLamps, traffic::CarLamps), and
  // where the players are. What moved or changed goes out, the nearest first.
  static void SendStates(Red::DynArray<std::uint32_t> ids, Red::DynArray<Red::Vector4> positions,
                         Red::DynArray<Red::Quaternion> orientations,
                         Red::DynArray<Red::Vector4> velocities, Red::DynArray<std::int32_t> lamps,
                         Red::DynArray<Red::Vector4> viewers) {
    Submit(ids, positions, orientations, velocities, lamps, viewers, false);
  }
  // Between two rounds: the cars near a V (Traffic.reds ShareNear), the
  // moving ones go (traffic::PickNear).
  static void SendNearStates(Red::DynArray<std::uint32_t> ids,
                             Red::DynArray<Red::Vector4> positions,
                             Red::DynArray<Red::Quaternion> orientations,
                             Red::DynArray<Red::Vector4> velocities,
                             Red::DynArray<std::int32_t> lamps,
                             Red::DynArray<Red::Vector4> viewers) {
    Submit(ids, positions, orientations, velocities, lamps, viewers, true);
  }
  static void Submit(const Red::DynArray<std::uint32_t> &ids,
                     const Red::DynArray<Red::Vector4> &positions,
                     const Red::DynArray<Red::Quaternion> &orientations,
                     const Red::DynArray<Red::Vector4> &velocities,
                     const Red::DynArray<std::int32_t> &lamps,
                     const Red::DynArray<Red::Vector4> &viewers, bool nearOnly) {
    std::vector<traffic::Car> cars;
    for (std::uint32_t n = 0; n < ids.Size() && n < positions.Size() && n < orientations.Size() &&
                              n < velocities.Size() && cars.size() < proto::kMaxTrafficSet;
         ++n)
      cars.push_back(
          {.id = ids[n],
           .position = {positions[n].X, positions[n].Y, positions[n].Z},
           .orientation = {orientations[n].i, orientations[n].j, orientations[n].k,
                           orientations[n].r},
           .velocity = {velocities[n].X, velocities[n].Y, velocities[n].Z},
           .lamps = static_cast<std::uint16_t>(
               n < lamps.Size() ? lamps[n] & static_cast<std::int32_t>(proto::kTrafficLamps) : 0)});
    std::vector<proto::Vec3> eyes;
    for (std::uint32_t n = 0; n < viewers.Size(); ++n)
      eyes.push_back({viewers[n].X, viewers[n].Y, viewers[n].Z});
    Runtime::Get().SubmitTrafficCars(cars, eyes, nearOnly);
  }
  // Area owner: it is no longer shared (0 out of range, 2 removed for good).
  static void SendGone(std::uint32_t id, std::int32_t reason) {
    if (reason != proto::kTrafficAway && reason != proto::kTrafficRemoved)
      return; // taken is the session's to say (ClaimTraffic)
    Runtime::Get().SubmitStreet(
        proto::TrafficGone{.id = id, .reason = static_cast<std::uint8_t>(reason)});
  }
  // Area owner: how it stands now (health 0..1, kTraffic* flags).
  static void SendStatus(std::uint32_t id, float health, std::int32_t flags) {
    Runtime::Get().SubmitStreet(proto::TrafficStatus{.id = id,
                                                     .health = std::clamp(health, 0.f, 1.f),
                                                     .flags = static_cast<std::uint16_t>(flags)});
  }
  // We hit a vehicle another game owns (its proxy here).
  static void SendHit(std::uint32_t id, float damage, std::int32_t flags, Red::Vector4 position,
                      Red::Vector4 impulse) {
    Runtime::Get().SubmitStreet(proto::TrafficHit{.id = id,
                                                  .damage = damage,
                                                  .flags = static_cast<std::uint8_t>(flags),
                                                  .position = {position.X, position.Y, position.Z},
                                                  .impulse = {impulse.X, impulse.Y, impulse.Z}});
  }
  // Our V gets into a shared vehicle: it becomes ours if we are first.
  static void Claim(std::uint32_t id, Red::CName seat) {
    Runtime::Get().SubmitStreet(proto::TrafficClaim{.id = id, .seat = seat.hash});
  }
  // Hand-over (traffic.md, "Who owns an area"). The host asked us to give
  // one of ours to `to`: how we leave it (our body stays as its proxy).
  static void Give(std::uint32_t id, std::uint32_t to, Red::Vector4 position,
                   Red::Quaternion orientation, Red::Vector4 velocity, float health,
                   std::int32_t flags) {
    Runtime::Get().SubmitStreet(proto::TrafficHandoverState{
        .id = id,
        .to = to,
        .position = {position.X, position.Y, position.Z},
        .orientation = {orientation.i, orientation.j, orientation.k, orientation.r},
        .velocity = {velocity.X, velocity.Y, velocity.Z},
        .health = std::clamp(health, 0.f, 1.f),
        .flags = static_cast<std::uint16_t>(flags)});
  }
  // Our answer to a give (false: we keep it) or a take (whether we run it).
  static void Answer(std::uint32_t id, bool accepted) {
    Runtime::Get().SubmitStreet(proto::TrafficHandoverDone{.id = id, .accepted = accepted});
  }
  // What happened to the shared vehicles, and our V's crimes seen elsewhere.
  static Red::DynArray<TandemStreetEvent> TakeEvents() {
    Red::DynArray<TandemStreetEvent> out;
    for (const auto &event : Runtime::Get().TakeStreetEvents()) {
      const auto &s = event.spawn;
      const auto record = VehicleHere(s);
      out.EmplaceBack(
          TandemStreetEvent{.kind = static_cast<std::int32_t>(event.kind),
                            .id = s.id,
                            .record = Red::TweakDBID(record),
                            .appearance = Red::CName(record == s.record ? s.appearance : 0),
                            .entity = Red::EntityID(s.entity),
                            .x = s.position.x,
                            .y = s.position.y,
                            .z = s.position.z,
                            .i = s.orientation.i,
                            .j = s.orientation.j,
                            .k = s.orientation.k,
                            .r = s.orientation.r,
                            .flags = event.flags,
                            .reason = event.reason,
                            .player = event.player,
                            .amount = event.amount,
                            .dx = event.vector.x,
                            .dy = event.vector.y,
                            .dz = event.vector.z,
                            .npc = event.npc,
                            .attack = event.attack});
    }
    return out;
  }
  // Where to draw a shared vehicle now; W = 0 when nothing says.
  static Red::Vector4 Position(std::uint32_t id) {
    const auto view = Runtime::Get().TrafficOf(id);
    return {view.position.x, view.position.y, view.position.z, view.valid ? 1.f : 0.f};
  }
  static Red::Quaternion Orientation(std::uint32_t id) {
    const auto q = Runtime::Get().TrafficOf(id).orientation;
    return {q.i, q.j, q.k, q.r};
  }
  static float WorldRate(std::uint32_t id) { return Runtime::Get().TrafficWorldRate(id); }
  static Red::Vector4 Velocity(std::uint32_t id) {
    const auto view = Runtime::Get().TrafficOf(id);
    return {view.velocity.x, view.velocity.y, view.velocity.z, 0.f};
  }
  // Its lamps, horn and doors as its owner shows them at that moment
  // (proto::kTrafficLamps; 0 when nothing says).
  static std::int32_t LampsOf(std::uint32_t id) { return Runtime::Get().TrafficLampsOf(id); }
  // Its brake and reverse lamps and indicators as our engine lit them
  // (engine/lamps.hpp; -1: the feature "vehicle lamps" is off, or no vehicle).
  static std::int32_t ReadLamps(Red::Handle<Red::IScriptable> vehicle) {
    return engine::ReadLamps(vehicle.GetPtr());
  }
  // A proxy's: its controller shows `after` where it showed `before`
  // (false: the feature is off, or no controller).
  static bool ApplyLamps(Red::Handle<Red::IScriptable> controller, std::int32_t before,
                         std::int32_t after) {
    return engine::ApplyLamps(controller.GetPtr(), before, after);
  }
  // The vehicles shared now that another game runs, as the session's record
  // has them: the proxies our game must show, no more, no less.
  static Red::DynArray<TandemStreetCar> Shared() {
    Red::DynArray<TandemStreetCar> out;
    for (const auto &[spawn, status] : Runtime::Get().SharedTraffic())
      out.EmplaceBack(TandemStreetCar{
          .id = spawn.id,
          .record = Red::TweakDBID(VehicleHere(spawn)),
          .appearance = Red::CName(VehicleHere(spawn) == spawn.record ? spawn.appearance : 0),
          .entity = Red::EntityID(spawn.entity),
          .x = spawn.position.x,
          .y = spawn.position.y,
          .z = spawn.position.z,
          .i = spawn.orientation.i,
          .j = spawn.orientation.j,
          .k = spawn.orientation.k,
          .r = spawn.orientation.r,
          .flags =
              static_cast<std::int32_t>((spawn.flags & ~proto::kTrafficStatusMask) | status.flags),
          .health = status.health});
    return out;
  }
  // The session's record in one snapshot (Runtime::TrafficRecord): every
  // vehicle it knows with who runs it and whether we show it (Traffic.reds
  // Check: the proxies to show and the orphans judged from one record).
  static Red::DynArray<TandemStreetCar> Record() {
    Red::DynArray<TandemStreetCar> out;
    for (const auto &entry : Runtime::Get().TrafficRecord()) {
      const auto &spawn = entry.spawn;
      out.EmplaceBack(TandemStreetCar{
          .id = spawn.id,
          .record = Red::TweakDBID(VehicleHere(spawn)),
          .appearance = Red::CName(VehicleHere(spawn) == spawn.record ? spawn.appearance : 0),
          .entity = Red::EntityID(spawn.entity),
          .x = spawn.position.x,
          .y = spawn.position.y,
          .z = spawn.position.z,
          .i = spawn.orientation.i,
          .j = spawn.orientation.j,
          .k = spawn.orientation.k,
          .r = spawn.orientation.r,
          .flags = static_cast<std::int32_t>((spawn.flags & ~proto::kTrafficStatusMask) |
                                             entry.status.flags),
          .health = entry.status.health,
          .owner = entry.owner,
          .shown = entry.shown});
    }
    return out;
  }
  static bool IsShared(std::uint32_t id) { return Runtime::Get().IsTrafficShared(id); }

  // Police. Our V's wanted level (0..5) and star state (EStarState).
  static void SendHeat(std::int32_t stage, std::int32_t state) {
    Runtime::Get().SubmitLocalHeat(
        {.stage = static_cast<std::uint8_t>(std::clamp(stage, 0, int{proto::kMaxHeat})),
         .state = static_cast<proto::HeatState>(std::clamp(state, 0, 3))});
  }
  // Another player's (0 when not wanted, or unknown).
  static std::int32_t HeatStage(std::uint32_t player) {
    return Runtime::Get().HeatOf(player).stage;
  }
  static std::int32_t HeatState(std::uint32_t player) {
    return static_cast<std::int32_t>(Runtime::Get().HeatOf(player).state);
  }
  // Area owner: `player`'s puppet committed a crime here (proto::CrimeKind,
  // kCrime* flags): for that player's own prevention system.
  static void SendCrime(std::uint32_t player, std::int32_t kind, std::int32_t flags,
                        std::int32_t attack, float amount, std::uint32_t npc, std::uint32_t car,
                        Red::Vector4 position) {
    if (kind < static_cast<std::int32_t>(proto::CrimeKind::Witness) ||
        kind > static_cast<std::int32_t>(proto::CrimeKind::Kill))
      return;
    Runtime::Get().SubmitStreet(proto::Crime{.player = player,
                                             .kind = static_cast<proto::CrimeKind>(kind),
                                             .flags = static_cast<std::uint8_t>(flags),
                                             .attackType = static_cast<std::uint8_t>(attack),
                                             .amount = amount,
                                             .npc = npc,
                                             .traffic = car,
                                             .position = {position.X, position.Y, position.Z}});
  }

  // Our lights while our game runs our street: those that changed, or all
  // we know round our V (`full`), entity by entity with its colour.
  static void SendLights(bool full, Red::DynArray<Red::EntityID> entities,
                         Red::DynArray<std::int32_t> colors) {
    proto::TrafficLights lights{.full = full};
    for (std::uint32_t i = 0; i < entities.size() && i < colors.size(); ++i) {
      if (entities[i].hash == 0 || colors[i] < 0 || colors[i] > proto::kLightYellow)
        continue;
      if (lights.lights.size() == proto::kMaxLights) {
        Combat::Get().Send(lights);
        lights.lights.clear();
      }
      lights.lights.push_back(
          {.entity = entities[i].hash, .color = static_cast<std::uint8_t>(colors[i])});
    }
    if (!lights.lights.empty() || full)
      Combat::Get().Send(std::move(lights));
  }
  // The other games' lights since the last call.
  static Red::DynArray<TandemStreetLight> TakeLights() {
    Red::DynArray<TandemStreetLight> out;
    for (const auto &said : Runtime::Get().TakeLights())
      for (const auto &light : said.lights)
        out.PushBack({.entity = Red::EntityID(light.entity),
                      .owner = said.owner,
                      .color = light.color,
                      .full = said.full});
    return out;
  }
  // (a light's own event hook: any thread) the colour our game gave it.
  static void LightSaid(Red::EntityID entity, std::int32_t color) {
    if (entity.hash != 0 && color >= 0 && color <= proto::kLightYellow)
      Runtime::Get().NoteLightSaid(entity.hash, static_cast<std::uint8_t>(color));
  }
  static Red::DynArray<TandemStreetLight> TakeLightsSaid() {
    Red::DynArray<TandemStreetLight> out;
    for (const auto &light : Runtime::Get().TakeLightsSaid())
      out.PushBack({.entity = Red::EntityID(light.entity), .color = light.color});
    return out;
  }
  // The lights that show another game's colours now (the game thread's
  // word), and the question a light's hook asks (any thread).
  static void FollowLights(Red::DynArray<Red::EntityID> entities) {
    std::vector<std::uint64_t> hashes;
    for (const auto &entity : entities)
      hashes.push_back(entity.hash);
    Runtime::Get().FollowLights(std::move(hashes));
  }
  static bool FollowsLight(Red::EntityID entity) {
    return Runtime::Get().FollowsLight(entity.hash);
  }
  // Our crowd's own spawners (pedestrians, traffic, parked cars) off while
  // another game runs our street (Npcs.reds, deep inside a cover), on again
  // after; applied on the game thread's frame (engine/crowd.hpp). Any thread.
  static void SpawnersOff(bool off) { engine::WantCrowdSpawnersOff(off); }
  static Red::CString SpawnersReport() { return engine::CrowdSpawnersReport().c_str(); }

  RTTI_IMPL_TYPEINFO(TandemStreet);
  RTTI_IMPL_ALLOCATOR();
};
// The rules Traffic.reds asks (tandem/traffic.hpp, its doctests in
// tests/traffic_rules_test.cpp): `TandemTrafficRules`. Pure: they only
// convert and call core, any thread may call them.
namespace {
proto::Vec3 Flat(const Red::Vector4 &v) { return {v.X, v.Y, v.Z}; }
} // namespace

struct TandemTrafficRules : Red::IScriptable {
  // How far shared, kept, at most how many of ours, near ones how often.
  static float ShareReach(bool racer) { return traffic::ShareReach(racer); }
  static float KeepReach(bool racer) { return traffic::KeepReach(racer); }
  static float CarNearRange() { return traffic::kNearRange; }
  static float CarNearInterval() { return traffic::kNearInterval; }
  static std::int32_t CarsMax() { return traffic::kMaxAnnounced; }
  static bool KeepsShared(bool away, bool taken, float nearest, float reach) {
    return traffic::KeepsShared(away, taken, nearest, reach);
  }
  static bool MayAnnounce(bool owns, bool racer, bool held, bool away, bool known) {
    return traffic::MayAnnounce(owns, racer, held, away, known);
  }
  static bool Shareable(bool wheeled, bool av, bool metro, bool avs, bool playerVehicle,
                        bool managed, bool taken) {
    return traffic::Shareable(wheeled, av, metro, avs, playerVehicle, managed, taken);
  }
  static bool Waits(bool racer, bool waiting, float nearest, float waitingNear) {
    return traffic::Waits(racer, waiting, nearest, waitingNear);
  }
  static bool Swaps(float waitingNear, float farNear) {
    return traffic::Swaps(waitingNear, farNear);
  }

  // A round's share (OursStep: 0 dropped, 1 shared, 2 shared and near;
  // PlaceStep: 0 out of reach, 1 announced, 2 waiting for a place).
  static bool Afoot(bool mounted, bool hidden) { return traffic::Afoot(mounted, hidden); }
  static bool AsksRiders(bool mine, float nearestOther, float closing, bool due, bool asked) {
    return traffic::AsksRiders(mine, nearestOther, closing, due, asked);
  }
  static float RiderInterval() { return traffic::kRiderInterval; }
  static bool LeavesOneSided(bool body, bool away, bool owns, bool seated, bool taken,
                             std::int32_t flags) {
    return traffic::LeavesOneSided(body, away, owns, seated, taken, flags);
  }
  static bool Paired(bool owns, float apart, bool claimed) {
    return traffic::Paired(owns, apart, claimed);
  }
  static bool OneAnnouncer(std::uint32_t a, std::uint32_t b) { return traffic::OneAnnouncer(a, b); }
  // traffic::YieldsSpot.
  static bool YieldsSpot(std::uint32_t ours, std::uint32_t theirs, float seconds) {
    return traffic::YieldsSpot(ours, theirs, seconds);
  }
  static std::int32_t StreamedHeir(Red::DynArray<float> distances) {
    const std::vector<float> d(distances.begin(), distances.end());
    return traffic::StreamedHeir(d);
  }
  static bool TakesOver(bool mine, bool claimed, bool seated, std::int32_t flags, float health,
                        float apart) {
    return traffic::TakesOver(mine, claimed, seated, flags, health, apart);
  }
  static Red::EntityID SpotId(float x, float y, float z) {
    return Red::EntityID(traffic::SpotId({x, y, z}));
  }
  static bool AtSpot(Red::EntityID entity, float x, float y, float z) {
    return traffic::AtSpot(entity.hash, {x, y, z});
  }
  static bool SameSpot(Red::EntityID a, Red::EntityID b) {
    return traffic::SameSpot(a.hash, b.hash);
  }
  static bool AdoptsOwn(float apart, bool claimed, bool parked) {
    return traffic::AdoptsOwn(apart, claimed, parked);
  }
  static float PairMetres() { return traffic::kPairMetres; }
  static bool OwnInTheWay(std::int32_t whose, const Red::Vector4 &ours, float oursYaw,
                          const Red::Vector4 &theirs, float theirsYaw) {
    return traffic::OwnInTheWay(static_cast<traffic::Standing>(whose), {ours.X, ours.Y, ours.Z},
                                oursYaw, {theirs.X, theirs.Y, theirs.Z}, theirsYaw);
  }
  static std::int32_t OursStep(bool body, bool away, bool taken, float nearest, float reach) {
    return static_cast<std::int32_t>(traffic::OursStep(body, away, taken, nearest, reach));
  }
  static bool HoldAsked(bool away, bool known, bool remote) {
    return traffic::HoldAsked(away, known, remote);
  }
  static bool RacerOurs(bool held, bool away, bool racing, bool remote) {
    return traffic::RacerOurs(held, away, racing, remote);
  }
  static bool UnitAboard(std::int32_t flags) { return traffic::UnitAboard(flags); }
  static bool AnnouncedAnywhere(std::int32_t flags, bool racer) {
    return traffic::AnnouncedAnywhere(flags, racer);
  }
  static std::int32_t PlaceStep(float distance, bool racer, std::int32_t count, bool waiting,
                                float waitingNear) {
    return static_cast<std::int32_t>(
        traffic::PlaceStep(distance, racer, count, waiting, waitingNear));
  }
  static bool Swappable(bool mine, bool seen) { return traffic::Swappable(mine, seen); }
  static bool Farther(bool racer, float nearest, float farNear) {
    return traffic::Farther(racer, nearest, farNear);
  }
  static bool KeptShared(bool mine, bool seen) { return traffic::KeptShared(mine, seen); }

  // A crowd car stopping for a V on foot (YieldStep: 0 keep, 1 blocked, 2
  // clearing, 3 drive on).
  static bool YieldLooks(std::int32_t afoot, std::int32_t flags, bool crowd) {
    return traffic::YieldLooks(afoot, flags, crowd);
  }
  static bool SpeedSample(float lookedAt, float since) {
    return traffic::SpeedSample(lookedAt, since);
  }
  static float LaneReach(float speed, float measured) {
    return traffic::LaneReach(speed, measured);
  }
  static bool LaneBlocked(Red::Vector4 at, Red::Vector4 forward, Red::Vector4 right, float reach,
                          Red::DynArray<Red::Vector4> afoot) {
    std::vector<proto::Vec3> spots;
    spots.reserve(afoot.size());
    for (const auto &spot : afoot)
      spots.push_back(Flat(spot));
    return traffic::LaneBlocked(Flat(at), Flat(forward), Flat(right), reach, spots);
  }
  static std::int32_t YieldStep(bool blocked, bool yields, float clearSince, float now) {
    return static_cast<std::int32_t>(traffic::YieldStep(blocked, yields, clearSince, now));
  }

  // The checks (RespawnSaid: 0 its first, 1 with our rebuilt world, 2 a
  // fallback).
  static bool Rebuilt(float rebuiltAt, float now) { return traffic::Rebuilt(rebuiltAt, now); }
  static bool MissingDue(float since, float now) { return traffic::MissingDue(since, now); }
  static bool SightPending(float readyFor) { return traffic::SightPending(readyFor); }
  static bool ProxyChecked(bool mine, bool claimed, bool own, bool body) {
    return traffic::ProxyChecked(mine, claimed, own, body);
  }
  static std::int32_t GoneStep(bool body, bool spawning, float goneSince) {
    return static_cast<std::int32_t>(traffic::GoneStep(body, spawning, goneSince));
  }
  static bool StillMissing(bool listed, bool found) { return traffic::StillMissing(listed, found); }
  static float RespawnWait(std::int32_t tries) { return traffic::RespawnWait(tries); }
  static bool RespawnDue(bool asked, float goneSince, float wait, float now) {
    return traffic::RespawnDue(asked, goneSince, wait, now);
  }
  static std::int32_t RespawnSaid(bool first, bool rebuilt, std::int32_t tries) {
    return static_cast<std::int32_t>(traffic::RespawnSaid(first, rebuilt, tries));
  }
  static bool RemoveAsked(bool removeMode, bool playerMounted) {
    return traffic::RemoveAsked(removeMode, playerMounted);
  }
  static bool RemoveTimed(float density, float removedAt, float now) {
    return traffic::RemoveTimed(density, removedAt, now);
  }
  static bool SeatsPlayer(bool isPlayer, std::uint32_t puppetOf) {
    return traffic::SeatsPlayer(isPlayer, puppetOf);
  }
  static bool SeatKept(bool isPlayer, std::uint32_t puppetOf, bool pinned) {
    return traffic::SeatKept(isPlayer, puppetOf, pinned);
  }
  static bool OneSidedOurs(bool placed, bool eligible, bool questMarked, bool questDriven,
                           bool crowd, bool parked, bool police, bool crewed, bool wreck) {
    return traffic::OneSidedOurs(placed, eligible, questMarked, questDriven, crowd, parked, police,
                                 crewed, wreck);
  }
  static bool Orphaned(bool mine, bool listed, bool claimed, std::uint32_t runBy,
                       std::uint32_t you) {
    return traffic::Orphaned(mine, listed, claimed, runBy, you);
  }

  // A proxy as its owner says (WreckStep: 0 keep, 1 put a wreck, 2 blow up,
  // 3 show its health).
  static bool TakesLook(bool joining, bool own, bool said, bool differs) {
    return traffic::TakesLook(joining, own, said, differs);
  }
  static std::int32_t WreckStep(bool destroyed, bool wrecked, bool joining) {
    return static_cast<std::int32_t>(traffic::WreckStep(destroyed, wrecked, joining));
  }
  static bool WreckLook(bool look, bool said) { return traffic::WreckLook(look, said); }
  static float ShownHealth(float health) { return traffic::ShownHealth(health); }
  static std::int32_t Lamps(std::int32_t flags) { return traffic::Lamps(flags); }
  static bool LampsSay(std::int32_t lamps, std::int32_t current, bool destroyed, bool off) {
    return traffic::LampsSay(lamps, current, destroyed, off);
  }
  static bool LampsCheck(bool off, float lampsAt, float now, std::int32_t flags) {
    return traffic::LampsCheck(off, lampsAt, now, flags);
  }

  // Hand-overs, retiring (RetireStep: 0 leave, 1 keep for reuse, 2 delete),
  // a vehicle's flags, our hit's kind.
  static bool CarGiveRefused(bool mine, bool claimed, bool boarded, bool remote, bool taken,
                             bool away) {
    return traffic::CarGiveRefused(mine, claimed, boarded, remote, taken, away);
  }
  static bool StaysInOurTraffic(bool crowd, bool managed, bool takerDrivesIt) {
    return traffic::StaysInOurTraffic(crowd, managed, takerDrivesIt);
  }
  static bool DrivesOn(std::int32_t flags, bool remote) { return traffic::DrivesOn(flags, remote); }
  static std::int32_t FadeStep(float stood, bool parked, float nearest, float fading) {
    return static_cast<std::int32_t>(traffic::FadeStep(stood, parked, nearest, fading));
  }
  static bool LooksAt(Red::Vector4 from, float yaw, Red::Vector4 at) {
    return traffic::LooksAt(Flat(from), yaw, Flat(at));
  }
  static bool Shoved(float push) { return traffic::Shoved(push); }
  static bool LaneAgain(float since, float speed) { return traffic::LaneAgain(since, speed); }
  // How far from its body a car of ours is told (W 1: it jumped now).
  static Red::Vector4 GlideOff(Red::Vector4 off, Red::Vector4 from, Red::Vector4 to,
                               Red::Vector4 way, float read, bool known, float seconds) {
    const auto g =
        traffic::GlideOff(Flat(off), Flat(from), Flat(to), Flat(way), read, known, seconds);
    return {g.off.x, g.off.y, g.off.z, g.hop ? 1.f : 0.f};
  }
  static bool JoinsNow(float speed, Red::Vector4 at, Red::Vector4 forward, Red::Vector4 right,
                       Red::DynArray<Red::Vector4> others) {
    std::vector<proto::Vec3> spots;
    spots.reserve(others.size());
    for (const auto &spot : others)
      spots.push_back(Flat(spot));
    return traffic::JoinsNow(speed, Flat(at), Flat(forward), Flat(right), spots);
  }
  static bool JoinOff(std::int32_t flags) { return traffic::JoinOff(flags); }
  static std::int32_t RetireStep(bool own, bool defined, bool managed, bool seated, bool claimed,
                                 bool mounted) {
    return static_cast<std::int32_t>(
        traffic::RetireStep(own, defined, managed, seated, claimed, mounted));
  }
  // A body someone sat in, left over by a session (Leftovers.reds): 0 removed,
  // else why it stays (traffic::Leftover), and those words.
  static std::int32_t LeftoverStep(bool gate, bool occupied, bool leaving, float freeFor, bool held,
                                   bool inView, float distance) {
    return static_cast<std::int32_t>(
        traffic::LeftoverStep(gate, occupied, leaving, freeFor, held, inView, distance));
  }
  static Red::CString LeftoverWhy(std::int32_t step) {
    return traffic::LeftoverWhy(static_cast<traffic::Leftover>(step));
  }
  static std::int32_t CarFlags(bool driver, bool remote, bool prevention, bool destroyed,
                               bool siren, bool lit, bool panic, bool abandoned) {
    return traffic::CarFlags(driver, remote, prevention, destroyed, siren, lit, panic, abandoned);
  }
  static std::int32_t AttackFlags(Red::CString attackType) {
    return traffic::AttackFlags(attackType.c_str());
  }
  static std::int32_t CarLamps(std::int32_t engine, bool hornOn, float sinceHorn,
                               std::int32_t doors) {
    return traffic::CarLamps(engine, hornOn, sinceHorn, doors);
  }
  static std::int32_t LampTurn(std::int32_t before, std::int32_t after, std::int32_t mask) {
    return traffic::LampTurn(before, after, mask);
  }

  // Police roadblocks for a remote V (police.md, item 10).
  static bool RoadblockDue(std::int32_t stage, bool mounted, std::int32_t starState,
                           std::int32_t out, std::int32_t limit, float now, float next) {
    return traffic::RoadblockDue(stage, mounted, starState, out, limit, now, next);
  }
  static float RoadblockAhead(float nearMetres, float farMetres, std::int32_t attempt) {
    return traffic::RoadblockAhead(nearMetres, farMetres, attempt);
  }
  static Red::Vector4 RoadblockOrigin(Red::Vector4 at, Red::Vector4 forward, float ahead) {
    const auto o = traffic::RoadblockOrigin(Flat(at), Flat(forward), ahead);
    return {o.x, o.y, o.z, 1.f};
  }
  static std::int32_t RoadblockPick(Red::Vector4 at, Red::Vector4 forward, Red::Vector4 origin,
                                    Red::DynArray<Red::Vector4> points, float ahead, float turn) {
    std::vector<proto::Vec3> spots;
    spots.reserve(points.size());
    for (const auto &point : points)
      spots.push_back(Flat(point));
    return traffic::RoadblockPick(Flat(at), Flat(forward), Flat(origin), spots, ahead, turn);
  }
  static float RoadblockTurn(Red::Vector4 before, Red::Vector4 now, float seconds) {
    return traffic::RoadblockTurn(Flat(before), Flat(now), seconds);
  }
  static float RoadblockRetry() { return traffic::kRoadblockRetry; }
  static bool RoadblockFallback(std::int32_t missedRounds) {
    return traffic::RoadblockFallback(missedRounds);
  }
  static float RoadblockRingMin(float ahead) { return traffic::RoadblockRingMin(ahead); }
  static float RoadblockRingMax(float ahead) { return traffic::RoadblockRingMax(ahead); }
  static Red::Vector4 RoadblockAcross(Red::Vector4 forward) {
    const auto a = traffic::RoadblockAcross(Flat(forward));
    return {a.x, a.y, a.z, 0.f};
  }
  static bool RoadblockLeft(float distance, float despawn) {
    return traffic::RoadblockLeft(distance, despawn);
  }

  RTTI_IMPL_TYPEINFO(TandemTrafficRules);
  RTTI_IMPL_ALLOCATOR();
};
} // namespace tandem::plugin

RTTI_DEFINE_CLASS(tandem::plugin::TandemStreetEvent, "TandemStreetEvent", {
  RTTI_PROPERTY(kind);
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(appearance);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(reason);
  RTTI_PROPERTY(player);
  RTTI_PROPERTY(amount);
  RTTI_PROPERTY(dx);
  RTTI_PROPERTY(dy);
  RTTI_PROPERTY(dz);
  RTTI_PROPERTY(npc);
  RTTI_PROPERTY(attack);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemStreetCar, "TandemStreetCar", {
  RTTI_PROPERTY(id);
  RTTI_PROPERTY(record);
  RTTI_PROPERTY(appearance);
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(x);
  RTTI_PROPERTY(y);
  RTTI_PROPERTY(z);
  RTTI_PROPERTY(i);
  RTTI_PROPERTY(j);
  RTTI_PROPERTY(k);
  RTTI_PROPERTY(r);
  RTTI_PROPERTY(flags);
  RTTI_PROPERTY(health);
  RTTI_PROPERTY(owner);
  RTTI_PROPERTY(shown);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemStreetLight, "TandemStreetLight", {
  RTTI_PROPERTY(entity);
  RTTI_PROPERTY(owner);
  RTTI_PROPERTY(color);
  RTTI_PROPERTY(full);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemStreet, "TandemStreet", {
  RTTI_METHOD(SendLights);
  RTTI_METHOD(TakeLights);
  RTTI_METHOD(LightSaid);
  RTTI_METHOD(TakeLightsSaid);
  RTTI_METHOD(FollowLights);
  RTTI_METHOD(FollowsLight);
  RTTI_METHOD(SpawnersOff);
  RTTI_METHOD(SpawnersReport);
  RTTI_METHOD(NewId);
  RTTI_METHOD(OwnerOf);
  RTTI_METHOD(RunBy);
  RTTI_METHOD(SeatOwner);
  RTTI_METHOD(IsStreetSeat);
  RTTI_METHOD(CarOfSeat);
  RTTI_METHOD(SendSpawn);
  RTTI_METHOD(SendStates);
  RTTI_METHOD(SendNearStates);
  RTTI_METHOD(SendGone);
  RTTI_METHOD(SendStatus);
  RTTI_METHOD(SendHit);
  RTTI_METHOD(Claim);
  RTTI_METHOD(Give);
  RTTI_METHOD(Answer);
  RTTI_METHOD(TakeEvents);
  RTTI_METHOD(Position);
  RTTI_METHOD(Orientation);
  RTTI_METHOD(WorldRate);
  RTTI_METHOD(Velocity);
  RTTI_METHOD(LampsOf);
  RTTI_METHOD(ReadLamps);
  RTTI_METHOD(ApplyLamps);
  RTTI_METHOD(Shared);
  RTTI_METHOD(Record);
  RTTI_METHOD(IsShared);
  RTTI_METHOD(SendHeat);
  RTTI_METHOD(HeatStage);
  RTTI_METHOD(HeatState);
  RTTI_METHOD(SendCrime);
});

RTTI_DEFINE_CLASS(tandem::plugin::TandemTrafficRules, "TandemTrafficRules", {
  RTTI_METHOD(ShareReach);
  RTTI_METHOD(KeepReach);
  RTTI_METHOD(CarNearRange);
  RTTI_METHOD(CarNearInterval);
  RTTI_METHOD(CarsMax);
  RTTI_METHOD(KeepsShared);
  RTTI_METHOD(MayAnnounce);
  RTTI_METHOD(Shareable);
  RTTI_METHOD(Waits);
  RTTI_METHOD(Swaps);
  RTTI_METHOD(Afoot);
  RTTI_METHOD(AsksRiders);
  RTTI_METHOD(RiderInterval);
  RTTI_METHOD(LeavesOneSided);
  RTTI_METHOD(Paired);
  RTTI_METHOD(OneAnnouncer);
  RTTI_METHOD(YieldsSpot);
  RTTI_METHOD(TakesOver);
  RTTI_METHOD(SpotId);
  RTTI_METHOD(AtSpot);
  RTTI_METHOD(SameSpot);
  RTTI_METHOD(AdoptsOwn);
  RTTI_METHOD(StreamedHeir);
  RTTI_METHOD(PairMetres);
  RTTI_METHOD(OwnInTheWay);
  RTTI_METHOD(OursStep);
  RTTI_METHOD(HoldAsked);
  RTTI_METHOD(RacerOurs);
  RTTI_METHOD(UnitAboard);
  RTTI_METHOD(AnnouncedAnywhere);
  RTTI_METHOD(PlaceStep);
  RTTI_METHOD(Swappable);
  RTTI_METHOD(Farther);
  RTTI_METHOD(KeptShared);
  RTTI_METHOD(YieldLooks);
  RTTI_METHOD(SpeedSample);
  RTTI_METHOD(LaneReach);
  RTTI_METHOD(LaneBlocked);
  RTTI_METHOD(YieldStep);
  RTTI_METHOD(Rebuilt);
  RTTI_METHOD(MissingDue);
  RTTI_METHOD(SightPending);
  RTTI_METHOD(ProxyChecked);
  RTTI_METHOD(GoneStep);
  RTTI_METHOD(StillMissing);
  RTTI_METHOD(RespawnWait);
  RTTI_METHOD(RespawnDue);
  RTTI_METHOD(RespawnSaid);
  RTTI_METHOD(RemoveAsked);
  RTTI_METHOD(RemoveTimed);
  RTTI_METHOD(SeatsPlayer);
  RTTI_METHOD(SeatKept);
  RTTI_METHOD(OneSidedOurs);
  RTTI_METHOD(Orphaned);
  RTTI_METHOD(TakesLook);
  RTTI_METHOD(WreckStep);
  RTTI_METHOD(WreckLook);
  RTTI_METHOD(ShownHealth);
  RTTI_METHOD(Lamps);
  RTTI_METHOD(LampsSay);
  RTTI_METHOD(LampsCheck);
  RTTI_METHOD(CarGiveRefused);
  RTTI_METHOD(StaysInOurTraffic);
  RTTI_METHOD(DrivesOn);
  RTTI_METHOD(FadeStep);
  RTTI_METHOD(LooksAt);
  RTTI_METHOD(Shoved);
  RTTI_METHOD(LaneAgain);
  RTTI_METHOD(GlideOff);
  RTTI_METHOD(JoinsNow);
  RTTI_METHOD(JoinOff);
  RTTI_METHOD(RetireStep);
  RTTI_METHOD(LeftoverStep);
  RTTI_METHOD(LeftoverWhy);
  RTTI_METHOD(CarFlags);
  RTTI_METHOD(AttackFlags);
  RTTI_METHOD(CarLamps);
  RTTI_METHOD(LampTurn);
  RTTI_METHOD(RoadblockDue);
  RTTI_METHOD(RoadblockAhead);
  RTTI_METHOD(RoadblockOrigin);
  RTTI_METHOD(RoadblockPick);
  RTTI_METHOD(RoadblockTurn);
  RTTI_METHOD(RoadblockAcross);
  RTTI_METHOD(RoadblockLeft);
  RTTI_METHOD(RoadblockRetry);
  RTTI_METHOD(RoadblockFallback);
  RTTI_METHOD(RoadblockRingMin);
  RTTI_METHOD(RoadblockRingMax);
});
