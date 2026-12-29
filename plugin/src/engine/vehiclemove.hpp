#pragma once

// The engine's own ways to move a vehicle it does not simulate
// (docs/research/engine/vehicles.md §13.141, §13.155; game 2.51).

#include <cstdint>
#include <string_view>

namespace RED4ext::ent {
struct Entity;
}

namespace tandem::plugin::engine {
// Moves a vehicle's body to a transform over `seconds`, with the velocity
// that takes it there (farther than 100 m/s away: put there, at rest). False
// when the entity is not a vehicle with a body, or the vehicle class is not
// the one measured (logged once): the caller teleports it then. Game thread.
// The vehicle class is the one measured (checked once; a mismatch is logged
// once): MoveVehicle can be used.
bool CanMoveVehicles();
// The startup check (engine/access.cpp): the class size, the move's address
// and, for the kinematic path, the physics state's setter and offset; the
// feature "vehicle move" is on or off after it.
bool CheckVehicleMove();
// How tandem.ini asks the vehicles other games run to be moved
// (vehicle_move: teleport, kinematic, velocity); before the first frame's
// check. Teleport: the feature is "not asked for".
void AskVehicleMove(std::string_view mode);
// `worldRate`: how fast the world of the game that runs it goes
// (moves::MoveSeconds; 0: not known).
bool MoveVehicle(RED4ext::ent::Entity *entity, float x, float y, float z, float i, float j, float k,
                 float r, float seconds, float worldRate = 0.f);

// The engine's own physics state for a vehicle driven kinematically (bit
// 0x100 of vehicleBaseObject's physics state, which a quest's DriveToPoint
// sets before it moves a car with MoveVehicle every frame): its physics
// proxy is kinematic (our world does not push it, gravity and suspension do
// not act on it) and the move puts it where told, with the velocity of the
// motion on its rigid body (what the game reads for the speed). `on` false
// gives its physics back. False when the class or the setter is not the
// one measured (CanHoldVehicles). Game thread.
bool CanHoldVehicles();
bool HoldVehicle(RED4ext::ent::Entity *entity, bool on);
// Into the engine's physics, by its own setter as it does it itself: the bits
// that keep a new vehicle out of them (moves::kNotInPhysics) cleared. False: not
// a vehicle we can read, or the setter is not the one measured.
bool TakeIntoPhysics(RED4ext::ent::Entity *entity);
// The state bit is set now.
bool VehicleHeld(RED4ext::ent::Entity *entity);
// The whole physics state (vehicleBaseObject +0x260: 0x1 traffic, 0x10
// asleep, 0x100 our hold…, §13.155), -1 when not a vehicle of the measured
// class with a body: what the stall line says (VehicleMoves.reds), and
// whether a hold was taken away (moves::HoldLost). Game thread.
std::int32_t VehiclePhysicsState(RED4ext::ent::Entity *entity);

// Whether the engine's teleport may run on this entity now (puppets.md
// §13.198): anything but a vehicle of the measured class, or a vehicle
// whose rigid body is there and whose physics object, if any, has its
// +0x60, +0x68 and +0xD0 (a copy just spawned has them a few frames late).
// The teleport's physics state setter reads them unchecked. Any thread.
bool VehiclePhysicsReady(RED4ext::ent::Entity *entity);
// The teleports of ours queued on an entity (its id's hash): the facility
// runs them later, on its job, through a weak handle; an entity deleted in
// between is torn down under it. Noted when queued, pending for kPendingUs;
// deletions wait (Entities.reds, RunDisposals). Any thread.
void NoteTeleport(std::uint64_t entityHash);
bool TeleportPending(std::uint64_t entityHash);

// (the camera watch, ride_frame.cpp) Where the car's rigid body (+0x2D8,
// its transform at +0x150) and its runtime data (+0x5F0, +0x10) have it, in
// the world: each read as fixed point (a WorldPosition, as the move writes
// it) and as floats, the one within 50 m of `nearAt` (where it is drawn)
// taken, its form in `bodyForm`/`runtimeForm` ('f' fixed, 'v' floats, '-'
// neither). Raw reads with no lock: a probe's numbers, never a decision.
// False: not a vehicle of the measured class with a body.
// (test: the ride record) the forward speed (m/s) and its share of top speed
// in the vehicle's runtime data (+0xC8, +0xCC: what the runtime velocity
// setter writes, read in the exe, not run). Raw reads with no lock: a
// probe's numbers, never a decision. False: not a vehicle of the measured
// class with a body and runtime data.
bool VehicleRuntimeSpeed(RED4ext::ent::Entity *entity, float &forward, float &share);
bool VehicleInnerPositions(RED4ext::ent::Entity *entity, const float nearAt[3], float body[3],
                           float runtime[3], char &bodyForm, char &runtimeForm);
} // namespace tandem::plugin::engine
