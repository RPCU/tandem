// Vehicle combat: the plugin's natives (plugin/src/wheels_natives.cpp).
// Keep the two in sync: tools/check-natives.py checks them with Natives.reds.

// One thing that happened to a vehicle, or to a V in one.
public native struct TandemWheelsEvent {
  // 1 damage (a: 0 shows its health, 1 blows up now, 2 a wreck put there),
  // 2 hit on our vehicle (amount: damage; a: 1 explosion, 2 melee, 4 tyre,
  // 8 window; b: tyre; c: window), 3 exit (a: 0 normal, 1 bail, 2 thrown,
  // 3 knocked off a bike, 4 dead, 5 blown up; b: 1 it rolls on, 2 the
  // driver), 4 weapons in a vehicle (a: 0 none, 1 driver, 2 passenger,
  // 3 mounted, 4 gunner; item: the weapon), 5 a vehicle weapon fired (item:
  // weapon, slot: its slot; x, y, z: its target), 6 gunner seat (player:
  // the gunner, 0 free; seat), 7 ram on our NPC (npc; dx, dy, dz: the
  // car's velocity; a: 1 knocked down, 2 lethal), 8 chase (vehicle: the
  // shared vehicle's id; player: its target, 0 nobody)
  native let kind: Int32;
  native let player: Uint32;
  native let vehicle: Uint32;
  native let a: Int32;
  native let b: Int32;
  native let c: Int32;
  native let item: TweakDBID;
  native let slot: TweakDBID;
  native let seat: CName;
  native let amount: Float;
  native let npc: Uint32;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
}

// How a vehicle another game owns is damaged, as last heard.
public native struct TandemWheelsDamage {
  native let known: Bool;
  native let vehicle: Uint32;
  native let record: TweakDBID;
  native let health: Float;
  // 1 burning, 2 destroyed, 4 drowned
  native let flags: Int32;
  // bit n: tyre n flat; window n broken
  native let tyres: Int32;
  native let windows: Int32;
  native let instigator: Uint32;
}

// A push another player's car gave ours, due now.
public native struct TandemWheelsPush {
  native let player: Uint32;
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  native let x: Float;
  native let y: Float;
  native let z: Float;
}

public native class TandemWheels extends IScriptable {
  // A vehicle named across games: a player's car, or a shared world vehicle.
  public static native func CarOf(player: Uint32) -> Uint32
  public static native func StreetOf(id: Uint32) -> Uint32
  public static native func IsStreet(vehicle: Uint32) -> Bool
  public static native func TrafficIdOf(vehicle: Uint32) -> Uint32
  public static native func OwnerOf(vehicle: Uint32) -> Uint32

  // A vehicle another game drives, moved to where its driver's game says in
  // `seconds` (the engine's kinematic move; false: not moved, teleport it),
  // its driver's world running at `worldRate` (1.0 real time, 0.0 not known).
  // ... and whether it can be used in this game (the layout check).
  public static native func CanMove() -> Bool
  public static native func Move(vehicle: ref<Entity>, position: Vector4, orientation: Quaternion, seconds: Float, worldRate: Float) -> Bool
  // The time a copy had for a step of `seconds` of our world, its own running at
  // `worldRate` (moves::MoveSeconds, as Move reads it): `seconds`, or longer in
  // our slow motion.
  public static native func MoveSeconds(seconds: Float, worldRate: Float) -> Float
  // The ride's frame (vehicles.md, "The ride's frame"), test switches: the
  // early move of the car our V rides in that another game drives (false:
  // it cannot run), the car and its owner every tick (null: none), whether
  // this frame's early move moved it and how far a point is from where it
  // moved it (-1.0: it did not); the camera watch, its car every tick, and
  // the reports.
  public static native func RideEarly(on: Bool) -> Bool
  public static native func RideEarlyIs() -> Bool
  public static native func RideEarlyFor(vehicle: ref<Entity>, owner: Uint32) -> Void
  public static native func RideMovedEarly(vehicle: ref<Entity>) -> Bool
  public static native func RideEarlyMiss(vehicle: ref<Entity>, at: Vector4) -> Float
  public static native func RideEarlyReport() -> String
  public static native func CameraWatch(on: Bool) -> Bool
  public static native func CameraWatchCar(vehicle: ref<Entity>) -> Void
  public static native func CameraReport() -> String
  public static native func CameraDump(frames: Int32) -> Bool
  // (test: "vehicle ride record SECONDS") the remote car's drawing and its
  // states to recordings/ride-HHMMSS.csv (false: one runs).
  public static native func RideRecord(seconds: Float) -> Bool
  // The engine's kinematic state for a vehicle Move drives (on: a kinematic
  // body, put where told; off: its physics its own again), whether it can
  // be used here, and whether a body is in it now.
  public static native func CanHold() -> Bool
  public static native func Hold(vehicle: ref<Entity>, on: Bool) -> Bool
  // Let go too of what the engine keeps a new vehicle out of its physics by
  // (moves::kNotInPhysics): held from its first frame, a copy may keep it.
  public static native func TakeIntoPhysics(vehicle: ref<Entity>) -> Bool
  public static native func Held(vehicle: ref<Entity>) -> Bool
  // Our vehicle's own guns turned to a remote gunner's world point at each
  // of its weapons' turns for the next half second (false: the feature is
  // off, or not a vehicle); StopAim: back to its own aim; GunAims: the
  // weapon turns aimed so, since the game started; GunsState: 1 every
  // weapon in its slot, 2 an NPC burst's shots still to fire, -1 off.
  public static native func AimGuns(vehicle: ref<Entity>, x: Float, y: Float, z: Float) -> Bool
  public static native func StopAim(vehicle: ref<Entity>) -> Void
  public static native func GunAims() -> Int32
  public static native func GunsState(vehicle: ref<Entity>) -> Int32
  // Its whole physics state (0x1 traffic, 0x100 our hold…), -1 not readable.
  public static native func PhysicsState(vehicle: ref<Entity>) -> Int32
  // Our teleports of a vehicle (TandemVehicles.Teleport): its physics ready
  // for the engine's teleport, a teleport noted, and one still queued (its
  // deletion waits).
  public static native func PhysicsReady(vehicle: ref<Entity>) -> Bool
  public static native func NoteTeleport(id: EntityID)
  // The game's drawn fade: an event (an enteventsSetDissolveVisibility) to
  // queue on an entity, shown or hidden; null when the feature is off.
  public static native func DissolveEvent(visible: Bool) -> ref<IScriptable>
  public static native func TeleportPending(id: EntityID) -> Bool
  // The engine's removal of an entity (entEntity.Dispose): our own crowd's
  // vehicles and riders where another game runs the street.
  public static native func Dispose(entity: ref<Entity>) -> Bool
  // The same, only when the population system spawned it; else left (a wreck).
  public static native func DisposeBySystem(entity: ref<Entity>) -> Bool
  // A car the crowd's traffic spawned, its traffic slot lost or not (its
  // stub's class, research vehicles.md §13.345).
  public static native func CrowdSpawned(entity: ref<Entity>) -> Bool
  // The world or the session goes: the bodies queued to be removed or
  // hidden are forgotten.
  public static native func ForgetDisposals() -> Void
  // gamePuppet.HideIrreversibly the engine's way, on the game thread's frame:
  // a crowd manager's passer-by is taken out by its manager, any other body
  // hidden outside the scene's detach phase (never from a script tick).
  public static native func HideForGood(entity: ref<Entity>) -> Bool
  // A body of ours someone sat in, left over by a session (Leftovers.reds):
  // deleted on the game thread's frame once the dispose gate lets it
  // (TandemLeftovers.RemoveNow). False: not queued (the gate off, or 64
  // waiting); CanRemoveLeftover: the gate is on.
  public static native func CanRemoveLeftover() -> Bool
  public static native func RemoveLeftover(entity: ref<Entity>) -> Bool
  // Any other deletion of a vehicle of ours (TandemEntities.Delete), the
  // same way (TandemEntities.DeleteNow). False: not queued (the gate off, or
  // 256 waiting). VehiclesWaiting: how many wait; VehicleWaits: this one
  // does (not in the moment the plugin has it in hand).
  public static native func DeleteVehicle(entity: ref<Entity>) -> Bool
  public static native func VehiclesWaiting() -> Int32
  public static native func VehicleWaits(id: EntityID) -> Bool
  // A character's body of ours (TandemEntities.Delete: a proxy, a player's
  // puppet, the ledger's), the same way, but never left standing: hidden
  // while its scene is busy, deleted all the same after 2 s
  // (npcs::RemovalStep). False: not queued (the gate off, or 512 waiting).
  // BodyLeaving: that body waits so, nobody's any more; BodiesLeaving: how
  // many do; LeavingBodies: which. TakeBodyToHide: the next one to put out
  // of sight (none: an empty id), for the tick. HoldBodies (test): every body
  // waits that long first.
  public static native func DeleteBody(entity: ref<Entity>) -> Bool
  public static native func BodyLeaving(id: EntityID) -> Bool
  public static native func BodiesLeaving() -> Int32
  public static native func LeavingBodies() -> array<EntityID>
  public static native func TakeBodyToHide() -> EntityID
  public static native func HoldBodies(seconds: Float)
  // The riders of our crowd cars near another V (engine traffic-police.md
  // §13.221): the other Vs' places (three at most; none lets them go), kept
  // in our world by the population system, and a car of ours whose occupant
  // spawner spawns its riders. False: not asked (`partner riders` off).
  public static native func SetPartnerPlaces(places: array<Vector4>)
  public static native func SpawnRiders(vehicle: ref<Entity>) -> Bool

  // Our own vehicles: the destruction grid and parts as the game reports
  // them, then how it stands (sent when it changed).
  public static native func NoteGrid(vehicle: Uint32, cells: array<Float>)
  // The body our car is now: its dents and lost parts are that body's.
  public static native func OwnCar(vehicle: Uint32, body: EntityID)
  public static native func NotePart(vehicle: Uint32, part: CName)
  public static native func SendDamage(vehicle: Uint32, record: TweakDBID, health: Float, flags: Int32, tyres: Int32, windows: Int32, instigator: Uint32)
  public static native func ForgetDamage(vehicle: Uint32)

  // What our V does.
  public static native func SendHit(vehicle: Uint32, damage: Float, flags: Int32, tyre: Int32, window: Int32, position: Vector4, direction: Vector4)
  public static native func SendExit(vehicle: Uint32, kind: Int32, flags: Int32, velocity: Vector4)
  public static native func SendCombat(mode: Int32, vehicle: Uint32, weapon: TweakDBID)
  public static native func SendFire(vehicle: Uint32, weapon: TweakDBID, slot: TweakDBID, target: Vector4)
  public static native func AskGunner(vehicle: Uint32, seat: CName, leave: Bool)
  public static native func FreeGunner(vehicle: Uint32)
  public static native func SendAim(vehicle: Uint32, yaw: Float, pitch: Float, firing: Bool)
  public static native func NoteContact(player: Uint32, strength: Float)
  public static native func NoteJolt(player: Uint32, change: Float)
  public static native func SendBump(other: Uint32, impulse: Vector4, position: Vector4)
  public static native func SendRam(npc: Uint32, velocity: Vector4, position: Vector4, flags: Int32)
  public static native func SendChase(id: Uint32, target: Uint32, flags: Int32)

  // What the others say.
  public static native func TakeEvents() -> array<TandemWheelsEvent>
  public static native func DamageOf(vehicle: Uint32) -> TandemWheelsDamage
  public static native func GridCell(vehicle: Uint32, cell: Int32) -> Float
  // Its owner's dents as the points a copy's layers are set to (30: the
  // body's 15, then the roof's), and those dents' stamp.
  public static native func GridPoints(vehicle: Uint32) -> array<Float>
  public static native func GridStamp(vehicle: Uint32) -> Uint32
  public static native func Parts(vehicle: Uint32) -> array<CName>
  public static native func GunnerOf(vehicle: Uint32) -> Uint32
  // X yaw, Y pitch (radians), Z 1 when firing, W 0 when nobody aims.
  public static native func AimOf(vehicle: Uint32) -> Vector4
  public static native func SeatCombatOf(player: Uint32) -> Int32
  public static native func TakePushes() -> array<TandemWheelsPush>
  // The same for the street's cars we run (`player`: the vehicle).
  public static native func TakeStreetPushes() -> array<TandemWheelsPush>
  public static native func NoteStreetContact(vehicle: Uint32, strength: Float)

  // The rules (core/include/tandem/vehicle_combat.hpp).
  public static native func ExitKindOf(speed: Bool, collision: Bool, death: Bool, forced: Bool, bike: Bool, destroyed: Bool) -> Int32
  public static native func Rolls(kind: Int32, speed: Float, driver: Bool) -> Bool
  public static native func RestSpeed() -> Float
  public static native func RollSeconds() -> Float
  public static native func RamFlags(speed: Float, crowd: Bool) -> Int32
  public static native func CollisionOurs(copy: Bool, weDrive: Bool, partnerDrives: Bool) -> Bool
  // Our V in a seat, not the wheel, of a vehicle a partner drives (`driver`)
  // or whose body is a player's copy (`owner`); 0: none (SeatHacks.reds).
  public static native func RidesWithPartner(session: Bool, seated: Bool, driving: Bool, driver: Uint32, owner: Uint32) -> Bool
  // The scanner's target then: 0 what the look finds, 1 the panel's kept, 2 none.
  public static native func SeatTargetOf(found: Bool, panel: Bool, there: Bool, metres: Float, lost: Float) -> Int32
  // A dent (or a part lost) seen on a body: how far from its owner's grid;
  // 0 nothing, 1 our dents to say, 2 our part to say, 3 put back to its
  // owner's after DentWait seconds, 4 a part lost here only.
  public static native func GridApart(vehicle: Uint32, cells: array<Float>) -> Float
  public static native func DentStep(vehicle: Uint32, you: Uint32, part: Bool, apart: Float) -> Int32
  public static native func DentWait() -> Float
  // The bit of a vehicle's damage a pane of glass is said by, from its
  // component's name (window_f 0 … window_b 5, a variant its window's); -1.
  public static native func WindowBit(component: String) -> Int32
}

// How a vehicle another game runs is moved here (tandem/moves.hpp, its
// doctests in tests/moves_test.cpp; plugin/src/wheels_natives.cpp). Pure:
// any thread.
public native class TandemMoveRules extends IScriptable {
  // The path of this run (tandem.ini vehicle_move, the layout checks): 1 the
  // engine's move, 2 held kinematic, 4 off (teleports); refused: a moved
  // path asked for and unavailable.
  public static native func MovePathOf(mode: String, canMove: Bool, canHold: Bool) -> Int32
  public static native func PathRefused(path: Int32) -> Bool
  public static native func SnapDistanceOf() -> Float
  // A body that does not follow the move: 1 woken now, 2 given up, 4 it
  // followed; its stalls after: the answer / 8.
  public static native func StallStep(asked: Float, went: Float, gap: Float, stalls: Int32, woken: Bool) -> Int32
  public static native func StallSaid(stalledBodies: Int32) -> Bool
  public static native func PathFails(stalledBodies: Int32, followed: Int32) -> Bool
  public static native func ErrorWindow(errorAt: Float, now: Float) -> Bool
  public static native func SameTransform(first: Bool, dx: Float, dy: Float, dz: Float, dot: Float) -> Bool
  public static native func StaysAtRest(same: Bool, rested: Bool, gap: Float) -> Bool
  // Held from its first placement, asked again at every move; a hold the
  // engine took away (state -1: not readable).
  public static native func MayHold(hold: Bool, teleportOnly: Bool) -> Bool
  // A body in this physics state gives way to nothing (moves::GivesNoWay).
  public static native func GivesNoWay(state: Int32) -> Bool
  public static native func HoldLost(held: Bool, state: Int32) -> Bool
  public static native func MovesKinematic(kinematic: Bool, hold: Bool, held: Bool, teleportOnly: Bool, first: Bool, gap: Float) -> Bool
  public static native func MoveStep(step: Float) -> Float
  // Why it is teleported: 0 first, 1 the path off, 2 it does not follow, 3
  // not held yet, 4 too far.
  public static native func SnapReason(first: Bool, kinematic: Bool, teleportOnly: Bool, hold: Bool, held: Bool) -> Int32
  public static native func StillHeld(held: Bool, at: Float, now: Float) -> Bool
  public static native func RideTeleports(holdOff: Bool, waiting: Int32, frames: Int32) -> Bool
}

// Where a copy may be put beside our V's vehicle or our V (tandem/beside.hpp,
// its doctests in tests/beside_test.cpp; plugin/src/wheels_natives.cpp).
// Kinds: 0 a car, 1 a bike, 2 our V on foot. Pure: any thread.
public native class TandemBesideRules extends IScriptable {
  public static native func Landing(ourKind: Int32, ours: Vector4, ourYaw: Float, kind: Int32, it: Vector4, yaw: Float) -> Vector4
  public static native func Step(ourKind: Int32, ours: Vector4, ourYaw: Float, is: Vector4, kind: Int32, it: Vector4, yaw: Float, told: Float, seconds: Float) -> Vector4
  // W 1.0: clear of us, it may jump; 0.0: its next step away.
  public static native func Leave(ourKind: Int32, ours: Vector4, ourYaw: Float, going: Float, kind: Int32, is: Vector4, yaw: Float, told: Float, seconds: Float) -> Vector4
  public static native func Told(before: Float, known: Bool, went: Float, seconds: Float) -> Float
  public static native func Turned(is: Quaternion, said: Quaternion, seconds: Float) -> Quaternion
  public static native func Push(impact: Float, ours: Float, told: Float) -> Float
  public static native func Over(change: Float, before: Float, after: Float, told: Float, bike: Bool) -> Float
}

// A partner's car our car runs into (tandem/ramming.hpp, its doctests in
// tests/ramming_test.cpp; plugin/src/wheels_natives.cpp). Pure: any thread.
public native class TandemRamRules extends IScriptable {
  // `ourBike`, `bike`: a bike's box, not a car's.
  public static native func Rams(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool
  public static native func Soon(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool
  // A slow car about to touch ours.
  public static native func Comes(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool
  // How much our car lost, or was given, in this step when that is a hit's; else 0.0.
  public static native func Jolt(before: Float, now: Float, seconds: Float) -> Float
  // What then: 0 held, 1 loose, 2 free, 3 led back, 4 put there, 5 too fast.
  public static native func Next(phase: Int32, rams: Bool, soon: Bool, comes: Bool, hit: Bool, touch: Float, bike: Bool, since: Float, gap: Float, turned: Float, speed: Float, clear: Bool, seen: Bool, presses: Bool) -> Int32
  // Led back, it would press into our car.
  public static native func Presses(is: Vector4, yaw: Float, bike: Bool, said: Vector4, their: Vector4, ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, seconds: Float) -> Bool
  // Where it goes in the next `seconds` (`ours`: W 0.0, no car of ours).
  public static native func Toward(is: Vector4, yaw: Float, bike: Bool, said: Vector4, their: Vector4, ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, back: Bool, seconds: Float) -> Vector4
  public static native func Angle(is: Quaternion, said: Quaternion) -> Float
  public static native func Turned(is: Quaternion, said: Quaternion, seconds: Float) -> Quaternion
}

// What a remote player's puppet is due each tick (tandem/puppet_rules.hpp,
// its doctests in tests/puppet_rules_test.cpp; plugin/src/wheels_natives.cpp).
// Pure: any thread.
public native class TandemPuppetRules extends IScriptable {
  // LookStep: 0 keep, 1 dress, 2 dress again, 3 a stand-in looked for.
  public static native func LookStep(dressed: Bool, lookChanged: Bool, bodyOn: Bool, lookRetryAt: Float, now: Float) -> Int32
  public static native func StandsIn(record: String) -> Bool
  // DressStep: 0 hidden still, 1 shown, 2 shown as it is, its clothes late.
  public static native func DressStep(clothesOn: Bool, waited: Float, again: Bool, needed: Bool) -> Int32
  // ArmStep: 0 keep, 1 armed again, 2 checked.
  public static native func ArmStep(dressed: Bool, heldChanged: Bool, armCheckAt: Float, now: Float, handBusy: Bool) -> Int32
  public static native func ArmsGroup(holstered: String) -> String
  public static native func ArmsPart(component: String) -> Bool
  // ArmsStep: 0 keep, 1 its own arms hidden, 2 shown again.
  public static native func ArmsStep(hide: Bool, hidden: Bool, armsCheckAt: Float, now: Float) -> Int32
  // PlatesStep: 0 held, 1 shown and looked at again, 2 shown for good.
  public static native func PlatesStep(settled: Bool, seen: Bool, since: Float) -> Int32
  public static native func Reseats(dressed: Bool, seatChanged: Bool) -> Bool
  public static native func YieldsSeat(yielded: Bool, driverSeat: Bool, claimed: Bool) -> Bool
  // SeatStep: 0 keep, 1 tried, 2 checked.
  public static native func SeatStep(wantsSeat: Bool, seatRetryAt: Float, seated: Bool, seatCheckAt: Float, now: Float) -> Int32
  public static native func FollowsCar(car: Bool, ourWheel: Bool) -> Bool
  public static native func Posed(dressed: Bool, mirror: Bool) -> Bool
  public static native func ReattachDue(controlled: Bool, reattachAt: Float, now: Float) -> Bool
  public static native func ControllerDue(mirror: Bool, controlled: Bool, wants: Bool, seatMoving: Bool) -> Bool
  public static native func KeepsBody(mirror: Bool, controlled: Bool, mounted: Bool, inWorkspot: Bool, busy: Bool) -> Bool
  public static native func ArrivalDue(arrivalAt: Float, now: Float) -> Bool
  // A V that goes to another (Glitch.reds): its player's word jumped; what its
  // body's jump looks like here (0 plain, 1 hidden then faded in, 2 the glitch);
  // a guest nobody sees beside the host; our own screen's glitch.
  public static native func PutThere(metres: Float, seconds: Float) -> Bool
  public static native func JumpOf(wasPut: Bool, metres: Float, watches: Bool, tier: Int32, hidden: Bool, unseen: Bool) -> Int32
  public static native func GuestUnseen(inQuest: Bool, fights: Bool, tier: Int32, metres: Float) -> Bool
  public static native func GlitchOnScreen(watches: Bool, tier: Int32, moment: Bool) -> Bool
  // A puppet's body against its player's word (`want`: 0 on foot, 1 in its
  // seat, 2 out of it to be seated again, 3 the engine's way in or out
  // playing; `seen`: 0 in no vehicle, 1 in its seat's, 2 in another): the
  // request on its way (0 none, 1 in, 2 out), + 4 x what to do (0 nothing, 1
  // take it out, 2 ask for its seat anew, 3 build its body again), + 16 where
  // its word has it for a second, + 32 x the tries so far.
  public static native func SettleSeat(want: Int32, seen: Int32, flight: Int32, since: Float, tries: Int32, rebuilt: Bool) -> Int32
  // Out of its seat, on foot: 0 nothing, 1 our controller handed over again,
  // 2 its body built again, 3 it stands, moved by us. `again`: seconds since it
  // was handed over again (< 0: it was not).
  public static native func FootStep(ours: Bool, since: Float, again: Float, inView: Bool) -> Int32
  // Our controller gone from a body on its feet, nothing else placing it;
  // looked at every LostCheck, watched as after a seat once lost for good.
  public static native func LostController(controlled: Bool, ours: Bool, held: Bool) -> Bool
  public static native func LostForGood(lostFor: Float) -> Bool
  public static native func LostCheck() -> Float
  // Seated from afar: hidden until a pose newer than the seat comes.
  public static native func SeatPoseLate(posed: Uint64, seatPosed: Uint64, since: Float) -> Bool
  // Its collider off (players.md, "Two Vs on one spot"): our V within
  // reach of it (flat: metres on the flat, < 0 no V; rise: up or down);
  // `off`: it is off now.
  public static native func ColliderOff(off: Bool, flat: Float, rise: Float) -> Bool
  // The engine's own entry or exit of a seat (vehicles.md, "Getting in and
  // out"): in, from foot within reach of a still vehicle (distance < 0:
  // unknown); out, no hard way out told for sinceHardExit seconds (< 0:
  // none); both only with the slide guard on.
  public static native func EnterMove(fromFoot: Bool, distance: Float, vehicleSpeed: Float, guarded: Bool) -> Bool
  public static native func ExitMove(sinceHardExit: Float, vehicleSpeed: Float, guarded: Bool) -> Bool
  public static native func SeatMoveSeconds(authored: Float) -> Float
  // VehicleGoStep: 0 deleted, 1 our V let out first, 2 waits, 3 let out
  // again and said. LostSeatStep: 0 nothing, 1 the unmounting event, 2 the
  // state machine ended, 3 the state put back to 0 and said, 4 only said.
  public static native func VehicleGoStep(holds: Bool, mounted: Bool, waited: Float, sinceOut: Float) -> Int32
  public static native func LostSeatStep(state: Int32, gone: Bool, seconds: Float, done: Int32) -> Int32
  // After an animated entry, `late` s after its time: 0 kept, 1 waited on
  // (mounted, not in the seat's workspot yet), 2 seated again, 3 kept
  // (mounted in that seat's slot, out of its workspot).
  public static native func SeatMoveEnd(mounted: Bool, inSeatSlot: Bool, inSeatWorkspot: Bool, late: Float) -> Int32
  // Out at once: seconds until our controller goes back (sinceHardExit < 0: none).
  public static native func ReattachDelay(sinceHardExit: Float) -> Float
  // Its influence obstacle on (scripted-moments.md, "An NPC's path through
  // another V"): not mounted, not away from where its V stands.
  public static native func ObstacleOn(mounted: Bool, away: Bool) -> Bool
}
