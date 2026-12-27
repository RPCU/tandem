// World vehicles and police: the plugin's natives (plugin/src/street_natives.cpp).
// Keep the two in sync: tools/check-natives.py checks them with Natives.reds.

// One thing that happened to a shared vehicle, or a crime of our V seen by
// the area's owner.
public native struct TandemStreetEvent {
  // 1 spawn, 2 gone, 3 status, 4 hit (its owner), 5 crime (ours), 6 give
  // (the host asks us to give one of ours to `player`), 7 take (ours now:
  // the giver's state), 8 owner changed (`player` runs it now, `reason` did)
  native let kind: Int32;
  native let id: Uint32;
  native let record: TweakDBID;
  native let appearance: CName;
  // a placed vehicle's id in its owner's world (the same in ours); else 0
  native let entity: EntityID;
  // Where (plain floats: a 16-byte aligned field crashes the script VM).
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  // spawn, status: 1 parked, 2 police, 4 destroyed, 8 burning, 16 siren,
  // 32 lights, 64 panic, 128 abandoned; hit: 1 collision, 2 explosion,
  // 4 melee; crime: 1 the victim is police, 2 a vehicle
  native let flags: Int32;
  // gone: 0 out of range, 1 taken (it is `player`'s car now), 2 removed;
  // crime: 1 witnessed, 2 combat with the police, 3 damage, 4 kill; take:
  // 16 inherited (its owner is gone: nobody read the car); owner: who ran it
  native let reason: Int32;
  native let player: Uint32;
  // status, take: health 0..1; hit: damage; crime: the share of the victim's health
  native let amount: Float;
  // hit: the push given (collision, m/s) or the way it went; take: its velocity
  native let dx: Float;
  native let dy: Float;
  native let dz: Float;
  // crime: the victim or the witness as the host shares it; its attack type
  native let npc: Uint32;
  native let attack: Int32;
}

// One shared vehicle as the session's record has it.
public native struct TandemStreetCar {
  native let id: Uint32;
  native let record: TweakDBID;
  native let appearance: CName;
  native let entity: EntityID;
  native let x: Float;
  native let y: Float;
  native let z: Float;
  native let i: Float;
  native let j: Float;
  native let k: Float;
  native let r: Float;
  native let flags: Int32;
  native let health: Float;
  // Record only: who runs it, whether we show it as a proxy.
  native let owner: Uint32;
  native let shown: Bool;
}

// A traffic light's colour (Lights.reds): another game's word (owner: that
// game; full: it named every light it knows round its V) or our own game's
// (owner 0). Colours as worldTrafficLightColor: 0 green, 1 red, 2 yellow.
public native struct TandemStreetLight {
  native let entity: EntityID;
  native let owner: Uint32;
  native let color: Int32;
  native let full: Bool;
}

public native class TandemStreet extends IScriptable {
  // Our lights while our game runs our street: those that changed, or all
  // we know round our V (full).
  public static native func SendLights(full: Bool, entities: array<EntityID>, colors: array<Int32>)
  // The other games' lights since the last call.
  public static native func TakeLights() -> array<TandemStreetLight>
  // (a light's own event hook: any thread) the colour our game gave it.
  public static native func LightSaid(entity: EntityID, color: Int32)
  public static native func TakeLightsSaid() -> array<TandemStreetLight>
  // The lights that show another game's colours now, and the question a
  // light's hook asks (any thread).
  public static native func FollowLights(entities: array<EntityID>)
  public static native func FollowsLight(entity: EntityID) -> Bool
  // Our crowd's own spawners (pedestrians, traffic, parked cars) off while
  // another game runs our street, on again after (any thread).
  public static native func SpawnersOff(off: Bool)
  public static native func SpawnersReport() -> String
  // A new id for a vehicle of ours: its announcer's player id and the
  // plugin's counter, never one given in this session before (a save loaded
  // inside it made the scripts anew, not the session's record).
  public static native func NewId(owner: Uint32) -> Uint32
  // Who announced it (the id says), and who runs it now (a hand-over moves
  // it; 0: not one the session knows).
  public static native func OwnerOf(id: Uint32) -> Uint32
  public static native func RunBy(id: Uint32) -> Uint32
  // TandemNative.SendNpcSeat's owner for a seat in a shared vehicle, and back.
  public static native func SeatOwner(id: Uint32) -> Uint32
  public static native func IsStreetSeat(owner: Uint32) -> Bool
  public static native func CarOfSeat(owner: Uint32) -> Uint32
  // Area owner: its world vehicles.
  public static native func SendSpawn(id: Uint32, record: TweakDBID, appearance: CName, entity: EntityID, position: Vector4, orientation: Quaternion, flags: Int32, racer: Bool)
  public static native func SendStates(ids: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, velocities: array<Vector4>, lamps: array<Int32>, viewers: array<Vector4>)
  public static native func SendNearStates(ids: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, velocities: array<Vector4>, lamps: array<Int32>, viewers: array<Vector4>)
  public static native func SendGone(id: Uint32, reason: Int32)
  public static native func SendStatus(id: Uint32, health: Float, flags: Int32)
  // Anyone: we hit a vehicle another game owns; our V gets into one.
  public static native func SendHit(id: Uint32, damage: Float, flags: Int32, position: Vector4, impulse: Vector4)
  public static native func Claim(id: Uint32, seat: CName)
  // Hand-over: one of ours as we leave it, to `to`; our answer to a give
  // (false: we keep it) or a take (whether we run it now).
  public static native func Give(id: Uint32, to: Uint32, position: Vector4, orientation: Quaternion, velocity: Vector4, health: Float, flags: Int32)
  public static native func Answer(id: Uint32, accepted: Bool)
  public static native func TakeEvents() -> array<TandemStreetEvent>
  // Where to draw a shared vehicle now (W 0: nothing says).
  public static native func Position(id: Uint32) -> Vector4
  public static native func Orientation(id: Uint32) -> Quaternion
  // How fast the world of the game that runs it goes (1: real time; 0: not
  // known).
  public static native func WorldRate(id: Uint32) -> Float
  public static native func Velocity(id: Uint32) -> Vector4
  // Its lamps, horn and doors as its owner shows them then (TrafficEntry
  // lamps bits; 0: nothing says).
  public static native func LampsOf(id: Uint32) -> Int32
  // Our engine's brake and reverse lamps and indicators of a vehicle (-1:
  // the feature "vehicle lamps" is off); a proxy's controller turned from
  // `before` to `after` as the engine turns them (false: off).
  public static native func ReadLamps(vehicle: ref<IScriptable>) -> Int32
  public static native func ApplyLamps(controller: ref<IScriptable>, before: Int32, after: Int32) -> Bool
  // The proxies we must show (the vehicles another game runs).
  public static native func Shared() -> array<TandemStreetCar>
  // The session's record in one snapshot: every vehicle it knows, who runs
  // it (`owner`, as RunBy) and whether we show it (`shown`, Shared's list).
  public static native func Record() -> array<TandemStreetCar>
  public static native func IsShared(id: Uint32) -> Bool
  // Police: our V's wanted level (0..5) and EStarState; another player's.
  public static native func SendHeat(stage: Int32, state: Int32)
  public static native func HeatStage(player: Uint32) -> Int32
  public static native func HeatState(player: Uint32) -> Int32
  // Area owner: `player`'s puppet committed a crime here.
  public static native func SendCrime(player: Uint32, kind: Int32, flags: Int32, attack: Int32, amount: Float, npc: Uint32, car: Uint32, position: Vector4)
}

// The rules Traffic.reds asks (tandem/traffic.hpp, its doctests in
// tests/traffic_rules_test.cpp; plugin/src/street_natives.cpp). Pure: any
// thread.
public native class TandemTrafficRules extends IScriptable {
  // How far a new one of ours is shared, one shared kept (a racer: as far
  // as a race spreads); near ones how often, how many of ours at most.
  public static native func ShareReach(racer: Bool) -> Float
  public static native func KeepReach(racer: Bool) -> Float
  public static native func CarNearRange() -> Float
  public static native func CarNearInterval() -> Float
  public static native func CarsMax() -> Int32
  public static native func KeepsShared(away: Bool, taken: Bool, nearest: Float, reach: Float) -> Bool
  public static native func MayAnnounce(owns: Bool, racer: Bool, held: Bool, away: Bool, known: Bool) -> Bool
  // A car or a bike, or with avs an AV (not the NCART); nobody's.
  public static native func Shareable(wheeled: Bool, av: Bool, metro: Bool, avs: Bool, playerVehicle: Bool, managed: Bool, taken: Bool) -> Bool
  public static native func Waits(racer: Bool, waiting: Bool, nearest: Float, waitingNear: Float) -> Bool
  public static native func Swaps(waitingNear: Float, farNear: Float) -> Bool
  // A round's share. OursStep: 0 dropped, 1 shared, 2 shared and near a V.
  // PlaceStep: 0 out of reach, 1 announced, 2 waiting for a place.
  public static native func Afoot(mounted: Bool, hidden: Bool) -> Bool
  // The riders of a crowd car of ours within reach of another V, asked twice
  // a second (RiderInterval, `due`), and on the round it comes (`asked` false).
  public static native func AsksRiders(mine: Bool, nearestOther: Float, closing: Float, due: Bool, asked: Bool) -> Bool
  public static native func RiderInterval() -> Float
  public static native func LeavesOneSided(body: Bool, away: Bool, owns: Bool, seated: Bool, taken: Bool, flags: Int32) -> Bool
  // Ours and another game's car of its record at one spot, where another
  // game runs our area: ours leaves the share (`apart` below 0: none).
  public static native func Paired(owns: Bool, apart: Float, claimed: Bool) -> Bool
  public static native func OneAnnouncer(a: Uint32, b: Uint32) -> Bool
  // Of two games' cars of one spot, each run in its own area, ours gives way
  // to theirs (traffic::YieldsSpot): `seconds` both stood.
  public static native func YieldsSpot(ours: Uint32, theirs: Uint32, seconds: Float) -> Bool
  public static native func TakesOver(mine: Bool, claimed: Bool, seated: Bool, flags: Int32, health: Float, apart: Float) -> Bool
  // Where a car was parked as it was announced, as an id (traffic::SpotId).
  public static native func SpotId(x: Float, y: Float, z: Float) -> EntityID
  public static native func AtSpot(entity: EntityID, x: Float, y: Float, z: Float) -> Bool
  public static native func SameSpot(a: EntityID, b: EntityID) -> Bool
  public static native func AdoptsOwn(apart: Float, claimed: Bool, parked: Bool) -> Bool
  public static native func StreamedHeir(distances: array<Float>) -> Int32
  public static native func PairMetres() -> Float
  // A vehicle of our world keeps another game's car without a body here
  // (traffic::OwnInTheWay). `whose`: 0 our world's, 1 a player's that every
  // game has, 2 one of our V's the others do not have.
  public static native func OwnInTheWay(whose: Int32, ours: Vector4, oursYaw: Float, theirs: Vector4, theirsYaw: Float) -> Bool
  public static native func OursStep(body: Bool, away: Bool, taken: Bool, nearest: Float, reach: Float) -> Int32
  public static native func HoldAsked(away: Bool, known: Bool, remote: Bool) -> Bool
  public static native func RacerOurs(held: Bool, away: Bool, racing: Bool, remote: Bool) -> Bool
  // A police car with its crew aboard: announced wherever it stands.
  public static native func UnitAboard(flags: Int32) -> Bool
  // A racer of ours (or a car our V drives remotely), or a police car with
  // its crew aboard: announced whatever area we own.
  public static native func AnnouncedAnywhere(flags: Int32, racer: Bool) -> Bool
  public static native func PlaceStep(distance: Float, racer: Bool, count: Int32, waiting: Bool, waitingNear: Float) -> Int32
  public static native func Swappable(mine: Bool, seen: Bool) -> Bool
  public static native func Farther(racer: Bool, nearest: Float, farNear: Float) -> Bool
  public static native func KeptShared(mine: Bool, seen: Bool) -> Bool
  // A crowd car stopping for a V on foot. YieldStep: 0 keep, 1 blocked, 2
  // its lane clear (timed), 3 drive on.
  public static native func YieldLooks(afoot: Int32, flags: Int32, crowd: Bool) -> Bool
  public static native func SpeedSample(lookedAt: Float, since: Float) -> Bool
  public static native func LaneReach(speed: Float, measured: Float) -> Float
  public static native func LaneBlocked(at: Vector4, forward: Vector4, right: Vector4, reach: Float, afoot: array<Vector4>) -> Bool
  public static native func YieldStep(blocked: Bool, yields: Bool, clearSince: Float, now: Float) -> Int32
  // The checks. RespawnSaid: 0 its first body, 1 it went with our rebuilt
  // world, 2 a fallback.
  public static native func Rebuilt(rebuiltAt: Float, now: Float) -> Bool
  public static native func MissingDue(since: Float, now: Float) -> Bool
  // A proxy's body newly ready, `readyFor` s ago: still looked for in sight.
  public static native func SightPending(readyFor: Float) -> Bool
  public static native func ProxyChecked(mine: Bool, claimed: Bool, own: Bool, body: Bool) -> Bool
  // GoneStep: 0 its body there, 1 being spawned, 2 gone from now, 3 gone a
  // while.
  public static native func GoneStep(body: Bool, spawning: Bool, goneSince: Float) -> Int32
  public static native func StillMissing(listed: Bool, found: Bool) -> Bool
  public static native func RespawnWait(tries: Int32) -> Float
  public static native func RespawnDue(asked: Bool, goneSince: Float, wait: Float, now: Float) -> Bool
  public static native func RespawnSaid(first: Bool, rebuilt: Bool, tries: Int32) -> Int32
  // One of ours removed (overlap_despawn = remove): asked, timed, never
  // with a player seated.
  public static native func RemoveAsked(removeMode: Bool, playerMounted: Bool) -> Bool
  public static native func RemoveTimed(density: Float, removedAt: Float, now: Float) -> Bool
  public static native func SeatsPlayer(isPlayer: Bool, puppetOf: Uint32) -> Bool
  public static native func SeatKept(isPlayer: Bool, puppetOf: Uint32, pinned: Bool) -> Bool
  public static native func OneSidedOurs(placed: Bool, eligible: Bool, questMarked: Bool, questDriven: Bool, crowd: Bool, parked: Bool, police: Bool, crewed: Bool, wreck: Bool) -> Bool
  public static native func Orphaned(mine: Bool, listed: Bool, claimed: Bool, runBy: Uint32, you: Uint32) -> Bool
  // A proxy as its owner says. WreckStep: 0 keep, 1 put a wreck there, 2
  // blow it up, 3 show its health. Lamps: 2 lit, 1 dark.
  public static native func TakesLook(joining: Bool, own: Bool, said: Bool, differs: Bool) -> Bool
  public static native func WreckStep(destroyed: Bool, wrecked: Bool, joining: Bool) -> Int32
  public static native func WreckLook(look: Bool, said: Bool) -> Bool
  public static native func ShownHealth(health: Float) -> Float
  public static native func Lamps(flags: Int32) -> Int32
  public static native func LampsSay(lamps: Int32, current: Int32, destroyed: Bool, off: Bool) -> Bool
  public static native func LampsCheck(off: Bool, lampsAt: Float, now: Float, flags: Int32) -> Bool
  // Hand-overs; a proxy retired (0 leave, 1 keep for reuse, 2 delete); a
  // vehicle's flags; our hit's flags by its gamedataAttackType's name.
  public static native func CarGiveRefused(mine: Bool, claimed: Bool, boarded: Bool, remote: Bool, taken: Bool, away: Bool) -> Bool
  public static native func StaysInOurTraffic(crowd: Bool, managed: Bool, takerDrivesIt: Bool) -> Bool
  public static native func DrivesOn(flags: Int32, remote: Bool) -> Bool
  // One of ours nobody else has, standing in our V's sight: 0 it waits, 1 drawn
  // out now, 2 gone (`fading`: seconds since it began, below 0: not yet).
  public static native func FadeStep(stood: Float, parked: Bool, nearest: Float, fading: Float) -> Int32
  // A partner's V there, turned so (radians), sees a car at that place.
  public static native func LooksAt(from: Vector4, yaw: Float, at: Vector4) -> Bool
  // A partner's car pushed one of ours: out of its lane; into it again.
  public static native func Shoved(push: Float) -> Bool
  public static native func LaneAgain(since: Float, speed: Float) -> Bool
  // How far from its body a car of ours is told, that the engine put farther
  // along its lane (W 1.0: now); it glides there.
  public static native func GlideOff(off: Vector4, from: Vector4, to: Vector4, way: Vector4, read: Float, known: Bool, seconds: Float) -> Vector4
  // It joins our lanes now, or waits for the way ahead (JoinLane); a waiting
  // one no longer drives on.
  public static native func JoinsNow(speed: Float, at: Vector4, forward: Vector4, right: Vector4, others: array<Vector4>) -> Bool
  public static native func JoinOff(flags: Int32) -> Bool
  public static native func RetireStep(own: Bool, defined: Bool, managed: Bool, seated: Bool, claimed: Bool, mounted: Bool) -> Int32
  // A body someone sat in, left over by a session (Leftovers.reds): 0
  // removed, else why it stays, and those words.
  public static native func LeftoverStep(gate: Bool, occupied: Bool, leaving: Bool, freeFor: Float, held: Bool, inView: Bool, distance: Float) -> Int32
  public static native func LeftoverWhy(step: Int32) -> String
  public static native func CarFlags(driver: Bool, remote: Bool, prevention: Bool, destroyed: Bool, siren: Bool, lit: Bool, panic: Bool, abandoned: Bool) -> Int32
  public static native func AttackFlags(attackType: String) -> Int32
  // Lamps, horn and doors (traffic.md): what one of ours shows (engine bits
  // or -1, its horn, seconds since the traffic honked it or -1, open doors
  // 1 << EVehicleDoor); what turns on a proxy for `mask` (1 on, -1 off).
  public static native func CarLamps(engine: Int32, hornOn: Bool, sinceHorn: Float, doors: Int32) -> Int32
  public static native func LampTurn(before: Int32, after: Int32, mask: Int32) -> Int32
  // Police roadblocks for a remote V (police.md, item 10): due (from three
  // stars, mounted, not blinking, under the level's tickets, after its
  // cooldown), how far ahead try `attempt` looks (0: no more tries), where
  // (ahead of the car), which place (-1 none), the car's forward across the
  // road, taken away once that V is past it, asked again how long after
  // every try found no place.
  public static native func RoadblockDue(stage: Int32, mounted: Bool, starState: Int32, standing: Int32, limit: Int32, now: Float, next: Float) -> Bool
  public static native func RoadblockAhead(near: Float, far: Float, attempt: Int32) -> Float
  public static native func RoadblockOrigin(at: Vector4, forward: Vector4, ahead: Float) -> Vector4
  // turn: RoadblockTurn, degrees a second (0 unknown).
  public static native func RoadblockPick(at: Vector4, forward: Vector4, origin: Vector4, points: array<Vector4>, ahead: Float, turn: Float) -> Int32
  // How fast that V's car turns: its forward `seconds` ago and now (0 unknown).
  public static native func RoadblockTurn(before: Vector4, now: Vector4, seconds: Float) -> Float
  public static native func RoadblockAcross(forward: Vector4) -> Vector4
  public static native func RoadblockLeft(distance: Float, despawn: Float) -> Bool
  public static native func RoadblockRetry() -> Float
  // `police not spawned` once this many rounds in a row found no place.
  public static native func RoadblockFallback(missedRounds: Int32) -> Bool
  // The ring round that V's car its places are asked in.
  public static native func RoadblockRingMin(ahead: Float) -> Float
  public static native func RoadblockRingMax(ahead: Float) -> Float
}
