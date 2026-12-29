# Vehicle combat

Damage and destruction, guns in and on vehicles, a guest on someone else's
gun, collisions between players' cars and with NPCs, NPC vehicles chasing
a player, bikes, and every hard way out of a vehicle. Engine facts and
their tags: [`research/engine/vehicles.md`](../research/engine/vehicles.md)
§13.41, §13.70 (passenger combat in a copy) and §13.407 (the owner's turret). **Nothing here has run in the game yet** (written while the game
machine was in use): the core, the mock player and the tests are done and
pass, the scripts compile, the plugin builds; the scenarios at the end are
what to run first.

## The rule

One rule for every vehicle, the authority table's: **the game that
simulates a vehicle owns it, its damage included.**

| Vehicle                                                  | Owner (simulates, decides its damage)                                                            | Others                                           |
| -------------------------------------------------------- | ------------------------------------------------------------------------------------------------ | ------------------------------------------------ |
| a car a player drives                                    | that player's game                                                                               | a copy, moved by `VehicleState`, damaged as told |
| a car a player left (parked, or rolling on after a bail) | still that player's game                                                                         | its copy, parked where the owner says            |
| a traffic, parked or police car, a chase car             | the game that runs it: its announcer (an area owner), or the one it was handed to (`traffic.md`) | a proxy                                          |
| the gunner seat of a vehicle                             | the vehicle's owner gives it                                                                     | the gunner aims and fires from its copy          |
| a shot, a ram, a push, a blast                           | the game of the V who made it                                                                    | its outcome as state from the vehicle's owner    |
| what hits a V (a car, a bullet from a car)               | that V's game                                                                                    | shown on its puppet                              |

A vehicle is named the same way in every game (`proto::VehicleRef`): a
player's car by that player's id, a shared world vehicle by
`kSeatInTraffic | TrafficId` (the encoding `NpcSeat` already uses). Whose it
is: a player's car is that player's; a shared vehicle is the game that runs
it as the session has it now (`Endpoint::VehicleOwner`: the announcer in its
id, which `OwnerOfVehicle` reads from the name alone, until a hand-over moves
it, `traffic.md`). Every request (`VehicleHit`,
`GunnerRequest`, `TrafficHit`, `TrafficClaim`; `NpcRam` goes to the NPC's
owner) is routed to that game by the host, a guest's vehicles' included.

## What travels

Appended to the protocol (`protocol.hpp`, after `Crime`); no existing
message changed, no version bump.

| Message         | Channel         | From → to                            | What                                                                                                                                |
| --------------- | --------------- | ------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------- |
| `VehicleDamage` | Event (kept)    | owner → all                          | health, burning / wreck / drowned, flat tyres, broken windows, the destruction grid (16 cells), parts off, when it blew up, by whom |
| `VehicleHit`    | Event, one-shot | a player's game → owner              | damage, where, a tyre or a window, explosion or melee                                                                               |
| `VehicleExit`   | Event, one-shot | the V's game → all                   | bail, thrown, knocked off a bike, dead, blown out, a plain exit from a car still rolling; whether the car rolls on                  |
| `VehicleCombat` | Event (kept)    | the V's game → all                   | driver combat, a passenger leaning out, the vehicle's own weapons, a gunner seat; the weapon                                        |
| `MountedFire`   | State           | the shooter's game → all             | one shot of a vehicle's own weapon, its slot, where it was aimed                                                                    |
| `GunnerRequest` | Event, one-shot | a V's game → the vehicle's owner     | take, or leave, the gunner seat                                                                                                     |
| `Gunner`        | Event (kept)    | owner → all                          | who holds the vehicle's gunner seat                                                                                                 |
| `GunnerAim`     | State, 20 Hz    | the gunner's game → all              | yaw and pitch relative to the vehicle, trigger held                                                                                 |
| `VehicleBump`   | Event, one-shot | a driver's game → the other driver's | the push our car gave theirs, when (host clock)                                                                                     |
| `NpcRam`        | Event, one-shot | the driver's game → the NPC's owner  | our car ran into one of its NPCs: the car's velocity, knocked down or lethal                                                        |
| `Chase`         | Event (kept)    | the vehicle's owner → linked players | one of its vehicles chases a player (kNoPlayer: over)                                                                               |

## Damage and destruction

- **The owner reads, everyone shows.** The game that owns a car reads how
  it stands four times a second (`Wheels.reds`, `SampleOwn`): its health
  pool, the game's damage stage (fire), wreck, drowned, the flat tyre, the
  broken windows (each pane of its record whose component the engine's
  glass break turned off, a bit per window, `vehiclecombat::WindowBit`;
  research `vehicles.md` §13.408); and
  as the game reports them, its dents (`VehicleComponent.OnGridDestruction`,
  the 16-cell destruction grid) and every part that comes off
  (`OnVehicleOnPartDetached`). It sends `VehicleDamage` when something
  changed (health by 2 % or more); the session keeps the latest of each
  vehicle for late joiners and hashes it into the digests.
- **Every copy the same way.** A copy's health pool follows (the game's
  own smoke, then fire); flat tyres are popped (`ToggleBrokenTire`), a
  window's panes broken the game's way (`VehicleGlassDestructionEvent`), the
  parts detached (`DetachPart`), the grid set when it
  changed (`SetDestructionGridPointValues`: the points that give the
  owner's cells, `traffic.md`, "Dents"). Our car's dents and lost parts
  are one body's (`vehiclecombat::OwnBodies`): a car V takes next is said
  whole, one V returns to as it was left.
- **One explosion, the game's own.** A wreck carries the host-clock time
  it blew up. A copy that hears of it within 3 s
  (`vehiclecombat::kFreshExplosionUs`) sets its health to the minimum and
  the game runs its own end of a vehicle (blast, fire, sound, parts
  flying); one that hears later (a late joiner, a resync, a copy spawned
  after) is put there as a wreck (`OnArrival`): never blown up twice,
  never on arrival. Each V near the blast is hurt by the explosion its own
  game runs (the target's game decides every hit). The owner keeps when
  each body of its car blew up on its own clock, across sessions
  (`vehiclecombat::Explosions`, `Runtime::OwnExplosion`): a wreck said
  again at a new session keeps that moment, one never seen blowing up says
  none (0). Until 2026-12-22 a rejoin said our wreck with the time of the
  re-send, and the others saw an old explosion as a fresh one.
- **Hits are the hitter's to compute, the owner's to apply.** Our V's hit
  on a copy of a player's car is measured by our game (weapon, perks) and
  sent to the car's driver (`VehicleHit`), whose game applies it to the
  real car with our puppet as the instigator; a tyre our shot popped on the
  copy is sent as that tyre, a window it broke there (the pane it hit, or
  one newly broken) as that window. A shared world vehicle's damage and
  rams stay `TrafficHit` (`traffic.md`); only its tyres and windows travel
  as `VehicleHit`, and
  its owner answers with `VehicleDamage` (its health and wreck stay
  `TrafficStatus`'s), which also carries its dents and parts off as its
  owner's game reports them (`traffic.md`, "Dents").
- **A parked car is still its driver's.** The copy of a car its driver left
  is kept with whose it was (`TandemSystem.LastCarOwnerOf`), so a shot at a
  parked car still goes to the right game.

## Shooting from vehicles

- **Hands.** Driver combat and a passenger leaning out are the V's own
  weapons: their shots are `Shot` (the puppet's muzzle, report, shells),
  their hits the shooter's game's, as on foot. The pose stream draws the
  seated body; while V aims its own gun from a seat (`SeatCombat` Driver
  1 or Passenger 2, `pose::AimsByHand`) its arms, shoulders to weapon
  bones, are read from V's own bones, not their `shadow_*` copies, which
  rest on the door (`pose::AimArms`, blended over 0.2 s,
  `pose::kAimBlendSeconds`): the gun points where V's points. A seated
  puppet's weapon bones are written at the rig's rest grip off the hand,
  where its own graph would put them 0.42 m away (research `animation.md`
  §13.454); on foot its graph keeps them. `puppet hands N` (test,
  `GunProbe.reds`) logs the hands, the weapon slot, the weapon's root and
  muzzle and the seat. `VehicleCombat` says which state the V is in (from the
  player state machine's `Vehicle` value: Combat 2, Turret 5,
  DriverCombat 6) and with what, for the others' puppets and for the owner
  of the vehicle a gunner sits in. A V that takes a seat in combat with its
  gun out is in the seat's combat at once, as vanilla's `EnteringEvents`
  makes it (`drawnWeapon`). Tests read the mode as a state: `test query
weapons` (ours as said), `weapons player N` (theirs as heard).
- **The grip watch** (test = on, `GripWatch.reds`): ten times a second,
  each other V's puppet's item in `AttachmentSlots.WeaponRight`
  (WeaponLeft: the left hand) against its slot component's `RightHand`:
  over 0.2 m for 0.5 s is `grip watch: player P's item off its right
hand`; a ranged weapon's muzzle (on the weapon's own bones: where its
  mesh is drawn) over its reach from the hand (its own length, the
  shortest read of that record, a grip and 5 cm; at most 0.45 m for a
  handgun or a revolver, 1.3 m for a sniper or precision rifle, 1 m for any
  other) is `…'s
muzzle off …`. One reading may lag a moving hand by a frame. Each change
  of state (on foot, crouched, in a car or on a bike with its seat and
  mode, the item) logs every position, the WeaponRight slot's with them.
  It came of a partner's pistol drawn 40 cm from its puppet's hand,
  leaning out of our car (2026-12-23): the item sat on its WeaponRight
  slot, and that slot was 0.42 m from the hand (0.08 m on foot), the
  muzzle 0.44 m (0.26 m). `pair-hand-grip` walks the states.
- **The vehicle's own weapons** (2.0's mounted guns and missiles, the
  Basilisk's cannon). The game tells every shot to the vehicle
  (`VehicleComponent.OnWeaponShootEvent`, a `VehicleMountedWeaponShootEvent`
  with the weapon and its slot). Our game sends `MountedFire` for the ones
  our V fires: from our car, or from the gunner seat of someone else's.
  The others play it on their copy (`NPCShoot` at the target), and nothing
  a copy causes does anything to their world (below): the shooter's game
  decides its hits.

## A guest on someone else's gun

1. The guest's V takes the gunner seat of a copy (the game's
   `GunnerEvents`; or `tools/game.sh cmd wheels gun` in a test). Its game
   asks the vehicle's owner (`GunnerRequest`), through the host.
2. The owner's side of the session gives the seat to the first V that asks
   (`vehiclecombat::Turrets`: one seat per V, never the vehicle's own
   driver, a second asker refused and told who has it) and says so to
   everyone (`Gunner`). A V that lost the race is taken out of the seat
   again by its own game.
3. The gunner aims from its copy (`GunnerAim`, 20 Hz, yaw and pitch from
   the camera relative to the vehicle; the host relays only the holder's)
   and fires: its shots are `MountedFire`, its hits its own game's. Aim and
   fire feel local (principle 2).
4. The seat is free again when the gunner leaves it, when its game or the
   owner's vanishes (the host frees it on the timeout), or when the owner's
   game cannot seat the gunner's puppet (`FreeGunner`).

5. **The owner's guns fire where the gunner fires.** The owner's game gets
   every `MountedFire` of the gunner that holds its seat and fires its own
   vehicle's guns at the same point, the way vanilla's armed cars fire at a
   target (`VehicleObject.EnableNPCCombat(true)` then `NPCShoot(point, 1)`,
   `AISubActionShootFromCar`, research §13.70): the owner, and every other
   game through its copy's cosmetic shot, sees and hears the vehicle fire.
   **Its hits are not the owner's**: for 3 s after such a shot a hit that
   carries a weapon and comes from that vehicle (its source, instigator or
   the weapon's owner) does nothing to the owner's world
   (`TandemWheelsSync.GunnerFired`, in `CausedElsewhere`); the gunner's game
   decided them on its copy. Copies' shots now turn NPC combat on first too
   (vanilla always does; without it `NPCShoot` may do nothing).
6. **Its aim between shots.** A vehicle's guns turn to a world point its
   update sets (research §13.407): the driver's camera's, or an NPC's
   target while it fires; the turret and barrels (the Basilisk's
   `turret_wide`) follow the guns. No script call sets that point, so the
   plugin hooks each weapon's turn toward it and writes the gunner's point
   first, whether the camera or a pending shot set it (`engine/turret.cpp`,
   feature `vehicle turret aim`): ten times a second
   while a remote gunner holds the seat, the owner's game gives its
   vehicle that gunner's aim (`GunnerAim` → a point 50 m out,
   `TandemWheels.AimGuns`), with NPC combat on so a vehicle nobody drives
   (a parked Basilisk of the owner's) runs its guns too. When the gunner
   leaves, the guns go back to the driver's camera and NPC combat off.
   With the feature off (`vehicle turret aim`, degraded) the guns turn to
   the gunner's point only when they fire. Guns that do not turn for 3 s
   once their weapons are in their slots, or weapons still not slotted
   15 s after the gunner began to aim (none then turns or fires), are the
   `gunner guns idle` fallback, its reason the guns' state (the weapons
   are slotted in the gunner's first seconds: a 3 s window from its first
   aim fired before every turn, gunner-turret, 2026-12-21).

## Collisions

- **Each game simulates the side it owns, never the other.** Our car is a
  real car on our game; another player's is a copy, a body put where its
  driver's game says. The driver's game runs the whole impact on its own
  car (bounce, damage, sound): nothing waits for the network.
- **Two players' cars.** Each driver's game runs its own car's side against
  the other's copy, and sends the push its car gave (`VehicleBump`, from
  the game's `VehicleBumpEvent`). The other game applies the push to its
  real car (a `PhysicalImpulseEvent`, the push times the car's mass) only
  for what it did not feel itself: a push is held 400 ms
  (`BumpLedger::kWindowUs`), and what our own car took from the sender's copy
  within that window either side counts against it (the copy is drawn a
  little in the past, so our side may come first or second, and weaker: the
  sender's car has slowed by then). 1 m/s or more missing is given 0.1 s after
  our last contact. What it felt is the larger of the engine's figures and our
  car's own changes of speed as that copy was by it (`BumpLedger::Jolted`, from
  `WatchOurs`): the engine said 0.91 of one of 4.4, and nothing of one whose
  push was then given on top (2026-12-29). One hit counts once: never more than it was; a push older
  than 1.5 s or above 25 m/s is dropped.
- **A partner's car, or bike, gives way to ours** (`tandem/ramming.hpp`,
  `TandemVehicleMoves.Ramming`, in place of
  `TandemVehicleMoves.Shove`, which knew a standing car only; each game for the other's car). Held where its
  driver's game says, a copy has no weight: a wall, twice the hit for our
  car. When our car will touch it within 0.35 s, closing at 2.5 m/s or more
  where they touch (two boxes of a car's size; a graze, two abreast or in a
  row close slower, never: below that, 9 km/h, a partner's car stays solid, a
  stated limit of 0.5.0), the copy has its weight back (`Loose`), moved by its
  driver's stream still, so the engine works the hit out between two cars.
  0.12 s before the touch (`ramming::kSoon`) it is left to itself: the engine
  tells a touch two or three frames late, and put back on its driver's place in
  each of those it was a wall (ours from 9.9 m/s to 0.9 in two frames, from 9.6 to
  5.1 against a car of our own game, `wheels-shove` 2026-12-28); not touched
  after all, it is led back 0.3 s later. One that comes at ours standing the same:
  put on in each frame after the touch, it was pressed into our car, which left at
  14.7 m/s from one that came at 9.4 (its copy on the rammer's screen: 5.5;
  `pair-cars-ram` 2026-12-29). One that only grazes ours (`ramming::kGraze`) is let go by its touch
  alone, or a bike riding by fell into us; one that passes beside, however near, is never let go (a bike by its own box, the
  0.3 m of room along the way they close alone; `wheels-pass-by`). Any touch it is told then, or still loose as they
  meet, is the hit, and so is our own car's jolt where the engine tells none
  (`ramming::Jolt`: 8.3 to 5.4 m/s in a frame).
 Our car's touch says it is hit (`Touched`: the engine's own bump event, 1.5 m/s or
  more; never its speed, which falls by itself with nobody driving it: a bike was
  "hit" nine times by nothing, `wheels-shove-bike` 2026-12-27): it is its
  physics' for 0.6 s (a bike 0.35 s, nobody holds it up here), what it took
  sent as the `VehicleBump`; then led back to its driver's word (`Toward`,
  `Turned`): from where it is, 1.5 m/s and 1 for each metre it is off faster than
  its driver goes (4 at most, and while it is loose), upright at 2.5 rad/s, never the whole way in a frame (the
  engine reads that step as its speed). It never comes nearer to our
  car than `kOff` by the bodies' length (`beside::BoxOf`: two cars touch at 5.8 m between
  their middles, 0.8 m before the hit's boxes do; led on from there it threw ours,
  5.8 to 21.5 m/s in a frame), slides along it, and is its
  physics' again at any touch, or while its driver's word leads into ours
  (`Presses`): a body given a place each frame is carried on past it by a third of its
  speed, and behind our rolling car it crept in and threw it (14.5 to 20.5 m/s in a
  frame, 2026-12-29). A car that comes at ours slower than a ram is let go
  too, just before the bodies touch (`Comes`): held, its touch gave our standing car
  6.1 m/s. It pushes with what it rolls on with, no engine behind it, and by the push
  told (`BumpLedger`); a bike stays held (nobody holds it up here), and so does a copy
  our own car comes at that slowly: the limit above. One whose driver's word is in our
  ground stays held as well, and its touch can be a blow (10.2 m/s, 7.2 taken back,
  a car called beside another player's, 2026-12-29). For 2 s after a hit the debug log has each copy within 7 m, its phase and
  place (`near frame`). Not there after 15 s, 1 s unseen, or over 12 m
  off, it is put there by a teleport, which has no speed, once nothing stands there
  (`IsClear`). Over 60 m/s it is held again, a wall (`ram too fast`,
  degraded: a scenario fails on it). Only for the car our
  V drives; never the one our V rides in (held again as our V gets in). Who sits
  in it is hurt, thrown off or ragdolled by its own game alone: a copy's health,
  dents and wreck are its owner's word, a hit between two vehicles is not told to
  a player's (`ByCollision`: 1000 health points at the first touch blew a bike up); a part a real hit knocks off
  the copy stays off on our screen alone, its rider is not knocked off here
  (`RiderElsewhere`). The street's cars a partner's game
  runs too (`traffic.md`, "A ram"). Not in our slow motion (a copy's speed reads off there): firm
  there for that moment, the push told all the same. Two games 0.1 to 0.25 s apart,
  a hit of 5 to 25 m/s: each car hit once, as hard as between two cars
  (`tests/ramming_test.cpp`). Not run in game; a truck's length is not read (let
  loose later, a wall still at a low speed). Scenarios `wheels-shove`,
  `wheels-shove-bike`, `wheels-ram` (the hitter's side), `wheels-pushed` (the owner's).
  **How far ours leans** at a touch is logged for every vehicle it touches
  (`TandemWheelsSync.Lean`: `our car leaned N degrees at most in 1.5 s after it
  touched …`), a car of our own game being the reference (`wheels-shove-own`).
  A copy whose driver's word is in our ground keeps its hold (`InGround`): given
  its weight there it is thrown up out of the ground, 1.04 m under our car, which
  leaned 61 degrees (2026-12-27; the mock's car stood 0.80 m in the road:
  `--drive-road` puts it on it).
- **A car into an NPC.** On the driver's game the proxy is hit by the
  game's own vehicle hit (the damage goes to the NPC's owner as
  `NpcStrike`, as any hit on a proxy); the physical half goes as `NpcRam`
  with the car's velocity, to the game that runs that NPC (with per-player
  regions, `regions.md`, the owner the session names for it): it knocks its real NPC down and throws it
  along that velocity (ragdoll and impulse). Knock-down from 4 m/s; the
  game's own kill thresholds (25 m/s, 20 for crowd and civilians) say
  lethal.
- **What a vehicle runs into is its driver's game's**
  (`vehiclecombat::CollisionOurs`). On every game, a hit whose source is a
  vehicle another game drives (a copy of a player's car, or our own car
  with a partner at its wheel, `garage.md`), or whose instigator is another
  player's puppet sitting in a vehicle (a copy's guns), does nothing to our
  world (`TandemWheelsSync.CausedElsewhere`, and `OnVehicleHit` dropped):
  that player's game decides it. A partner's car our own V drives is ours
  to decide, its rams sent as our car's (before 2026-12-13 a copy's were
  all dropped: a borrowed car ran nobody over on any game). No message
  changed. Not run in game. Not dropped: the hits our game
  makes in a remote player's name on purpose (the host applying a guest's
  strike from its puppet, `Outcomes.reds`; a forwarded area hit), nor
  anything that hits our own V: that is our game's. A copy running over
  our V on foot hurts it as any car of our game does, friendly fire on or
  off (the user, 2026-12-07): vanilla's `PlayerPuppet.OnCarHitPlayer`, its
  knock-down and `Attacks.CarHitPlayer` (one per 5 s, vanilla's cooldown;
  it names the V as source and instigator; until then, friendly fire off
  dropped it, the car read from the event's `carId`). Once: the driver's game, its
  car running into that V's puppet, sends nothing of the collision, even
  with friendly fire on (its V's `Attacks.VehicleCollision` is not
  `TandemOutcomes.HurtsPartner`: `TandemCombat.IsVehicleCollision`). The same
  of a crash with a car a partner's V rides in: neither that car's damage nor its
  passengers' is told (`TandemWheelsSync.ByCollision`,
  `TandemCombat.IsPassengersCrash`: `Attacks.NPCCarInCollision` gave a
  partner's V and its bike 6410 health points at 7.4 m/s, 2026-12-27). Scenario `wheels-run-over` (the mock player drives
  through our V, `--drive-through`): hit, never twice within 1 s, alive;
  four hits of 10 % in 20 s, 2026-12-07.
- **In our slow motion a partner's car pushes our V by its own speed.** The
  engine pushes V in step with the car's speed as our world reads it
  (research `vehicles.md` §13.518), and a copy whose own game does not slow
  with ours read 1/dilation times its speed (5 at 0.2; the hit itself is one
  fixed attack): a host with `time_host = bubble`, a partner in a slow motion of
  its own, one driving through a remote view, and about 0.1 s at each end of every
  bubble (F57). So each state of a car says how fast its game's world runs
  (`worldRate`: `VehicleState`, `VehicleMotion`, `TrafficStates`; the world's step over the
  engine's undilated one, `engine::WorldRate`; 0 when not read: as before),
  and a car of a world less slowed than ours is moved over that world's step
  (`moves::MoveSeconds`): it is put where it was, only the speed read
  changes. A car slowed as we are, and normal time, are as they were, bit
  for bit. Scenario `wheels-run-over-slowmo` (not run).
- **A partner's rider is thrown off its bike by its own game only**
  (`TandemWheelsSync.RiderElsewhere`, over the game's
  `VehicleComponent.HandleBikeCollisionReaction`). To the other games that
  rider is an NPC, and the game threw its puppet off when the bike's copy
  touched any vehicle of theirs (research `vehicles.md` §13.515): seen from
  the seat behind, twice in each of two rides, 2026-12-24; no
  release before 0.5.0 stops it. The copy may touch what its owner's bike passes: a car
  that stands on one game alone, or a proxy drawn a little elsewhere. A real
  fall still comes by its `VehicleExit` and its seat. A street's rider is
  thrown as before. Scenario `bike-bumped-here`;
  `tests/scripts/BikeBumps.reds`.
- Traffic: rams on world vehicles and their drivers' reactions are
  `traffic.md`'s (`TrafficHit` with the push).

## NPC vehicle chases

Built on the traffic branch's ownership, not beside it. A chase car is a
shared world vehicle (`TrafficSpawn`, `TrafficStates`) with its NPCs
seated (`NpcSeat`); its owner is the game that runs it: the area owner that
announced it (a guest that owns its area too), or the one it was handed to
(its riders go with it, the chased V as their target, `traffic.md`). The game's own AI does
the chasing: `InVehicleCombatDecorator` drives the vehicle after its NPCs'
combat target, which on the owner's game can be another player's puppet.
The owner wraps `ChaseNewTarget` and `Deactivate` and says who is chased
(`Chase{vehicle, target}`, only for a vehicle its game runs); the host takes
it from that owner alone, keeps it while it lasts, passes it to the players
linked with the owner and ends it when the vehicle or the target goes. On the target's game the chase car is
a proxy driving after its V; its collisions with our car are our car's to
run, its passengers' shots at our V `NpcShotAt` (the target's game fires
and decides them).

**An NPC's shot that strikes a player's car** (2026-12-24, not yet run in
game) hurts it once, on its driver's game (`combat::NpcShotOnCar`, its
doctest counts every shot of a session of three). The shot is counted by one
game: the V's it is aimed at (`NpcShotAt`, fired there from the proxy), or
the NPC's own when it aims at that game's V; the NPC's own game fires a
handed shot for its looks. That game deals it to its own car
(`TandemCombat.HandedShotOnCar`) or tells the driver's (`VehicleHit`,
`TandemWheelsSync.OurHit`), but not a driver's game that runs the NPC too:
its own shot strikes its own car. The damage is the game's own for a car a
player is in (15 points, then 1 a hit until its cooldown is over), as alone.
Until then every such hit was dropped as a proxy's own: a guest's car could
not be shot to pieces (107 hits dropped in one fight, 2026-12-21).
Known: a shot is told as handed away by its shooter and the last 3 s
(`TandemShots.HandedAway`), so an NPC that turns from a guest to its own
game's V in a partner's car hurts that car only after 3 s: one hit too few,
never two.
Two Vs shot at in one car: each game's hits have their own 15 points.

## Passenger combat in a partner's car copy

A V seated as a passenger in a copy of a partner's car (spawned and moved by
us, the partner's puppet at the wheel, no AI driver) leans out and fires as
in any car of that record. Every check of the player state machine on the
way (research §13.70: the passenger state, the seat's status effects, drawing
a weapon, entering combat) reads the vehicle's record or the V's own state,
never the driver, an AI, the car's speed or how it is moved, so the copy
passes them as the real car does. The one that reads the occupants: vanilla
takes the weapons of a V that took the seat beside the driver through the
door of a car "occupied by someone not friendly" (`occupiedByNonFriendly`,
from each occupant's attitude to V). In a copy those occupants are the
partner's puppet (and the NPCs it carries), which tandem makes friends of V
(`Attitudes.reds`); should the game still read one otherwise, a copy whose
occupants are only players' puppets gives V its weapons back
(`PassengerEvents.OnEnter`, `Wheels.reds`). No record is changed.

Passenger combat puts `GameplayRestriction.Firearms` on V (firearms only)
and takes it off in its normal exit; our instant unmount of our V
(`TandemVehicles.Unseat`, `PutOut`) leaves it by the forced exit, which
does not, so those take it off themselves when V was in passenger combat
(`LeavePassengerCombat`; logged `vehicles: our V out of passenger combat
by an instant exit: …`; research §13.432).

A two-seat car with no seat for a guest is not boarded: the guest follows
(`transit.md`; the carry along, `TandemTransit.Restrict`'s `NoWeapons` and
`NoCombat`, went on 2026-11-27).

`tools/game.sh cmd wheels draw` draws a gun from a seat the game's way (the
stand-in pistol, `Items.Preset_V_Unity_Cutscene`, when V has none a seat
takes, as `EnteringCombatEvents` does) and logs the restrictions the V wears; the passenger state is reported as
`VehicleCombat` mode 2 (`Passenger`).

## Quickhacks from the passenger's seat

A V in any seat but the wheel of a vehicle a partner drives (a car's seat,
the back of a bike) scans and quickhacks as on foot: the game's own keys,
panel, costs, upload times and rules, seated or leaning out with its gun.
2.51's files refuse a passenger nothing (research
[`vehicles.md`](../research/engine/vehicles.md) §13.471), and the hacks
reach the partner by the paths of a hack on foot ([`combat.md`](combat.md),
[`devices.md`](devices.md)): no message is new. Seen in game before what is
ours below (2026-12-24, a standing car, three uploads on an enemy through
the windscreen); **what is ours has not run yet** (scenarios
`pair-seat-hacks`, `pair-seat-hacks-camera`).

Its scanner's slow time is a bubble, as on foot: the car, its driver and
the street slow with it, and so when the driver scans ([`time.md`](time.md)).

Ours, only while our V rides so (`vehiclecombat::RidesWithPartner`: in a
session, seated, not at the wheel, a partner at it or the body a player's
copy; `scripts/tandem/SeatHacks.reds`):

- **Our ride is no target**: no panel on it, and the look passes over it to
  what is beyond. A hack on a partner's car is for a V outside it.
- **The panel's target stays chosen** over a gap in the look (a pillar of
  our car, a turn): 1.5 s at most (`kSeatHoldSeconds`), while it stands,
  within 100 m, and another target looked at takes its place at once. The
  view is never turned.

- **It is said**: the game's hint bar tells a passenger only how to get out
  (seen, 2026-12-24), so ours adds "Scan and quickhack" with the player's
  binding (`VisionHold`) while our V rides so with a cyberdeck, off while it
  scans (`TandemSeatHacks.Hint`; not run in game).

A target dead or gone from this game during the upload loses the hack and
its RAM, as on foot. The tick says which vehicle we ride
(`PlayerPuppet.m_tandemRide`, never saved), the hooks read it; nothing is
put on V nor changed in a record, so any way out ends it: out of the seat,
the wheel taken, the car destroyed, a loading screen, a save loaded, the
session over. `test query scan` says the scanner, its target, the panel,
whether time is slowed and whether our V rides so.

## Bikes, thrown out, bailing out

- **Leaving the hard way** is told by the game's own exit states, which run
  for our V only: `SpeedExitingEvents` (jumped out on the move),
  `CollisionExitingEvents` (thrown out by a crash; off a bike, knocked
  off), `DeathExitingEvents` (died in the seat), any other
  `ImmediateExitWithForceEvents` (ejected); destroyed while seated is
  blown out (`vehiclecombat::Classify`). Our game sends `VehicleExit`
  before its `Seat` says it is on foot.
- **The car rolls on, still ours.** A driver who leaves a car faster than
  2 m/s (`Rolls`) keeps it, by any exit but a blast: its game goes on
  sending the car's `VehicleState` until it is slower than 0.5 m/s (a last
  state at rest) or 30 s are over, and ends it with no last state when its
  V is in a vehicle again (the player's one stream is the new seat's) or
  another player takes the wheel (whose stream moves it). Its own car or a
  partner's lent to it (the car its `VehicleExit` names; on the owner's
  game the owner's own); a plain exit (an unmount, a step out of a car
  still rolling) is said as a `VehicleExit` of kind `Normal` before the
  `Seat`, its puppet getting out its own way. The others keep their copy
  following (`kExitRolling`) instead of parking it, until its newest state
  says it rests (`RemoteVehicleSpeed`, `VehicleTrack::SaidVelocity`: not
  the copy's speed, which stands in a silence or a freeze while the car
  rolls; a silence ends it by the clauses after) and its copy stands
  (its last centimetres to the state's place), its driver says a seat in a car since it got out
  (`RemoteSeatChanges`: its puppet still sits in the car on the tick the
  exit is read, the wheels running before the seats) or is gone, our V or
  a partner takes the wheel, or its body streams out (cases:
  `tests/scripts/Rolls.reds`, in the tick's order). While it rolls by that word (`RollsByWord`), an owner
  riding in it sends nothing for it and no game follows the owner's seat
  in it: one stream moves it. Until 2026-12-24 only a hard exit rolled: the
  host's own car left by an unmount at 15.6 m/s stood still on the guest's
  game from that frame while it rolled on 45 m on the host's (a142,
  2026-12-23 17:39); 0.4.0 too. Scenarios: `pair-driver-jumps-out`
  (`-guest`, `-lent`, `-plain`).
- **The V** is drawn by its own pose stream and position: the bail roll,
  the throw, the fall off a bike are the real V's animation, played on its
  puppet. A bike is a vehicle like any other (`Seat`, `VehicleState`: the
  lean is in its orientation).

## Inside the plugin

- `core/include/tandem/vehicle_combat.hpp` (`core/src/vehicle_combat.cpp`):
  the rules — grid packing, which damage state is newer, explode or wreck
  on arrival, a hit applied by the owner (the mock player's cars), exit
  kinds and rolling, ram flags, `BumpLedger`, `Turrets`.
- `core/src/endpoint_vehicles.cpp`: the session — who may say what, routing
  to a vehicle's owner, the host's record for late joiners (player cars and
  gunner seats with the players, shared vehicles' damage and chases with
  the NPCs), the digests, resyncs, and what goes when a player or a shared
  vehicle does.
- `plugin/src/wheels_natives.cpp` (`TandemWheels`, declared in
  `scripts/tandem/WheelsNatives.reds`): the game's side of it; the
  runtime's queues (`WheelsEvent`), the latest damage, gunner and aim of
  each vehicle, the bump ledger; stale hits, rams, exits and shots dropped
  (1.5 s, 1 s, 0.5 s).
- `scripts/tandem/Wheels.reds` (`TandemWheelsSync`): every hook above.
  `tools/game.sh cmd wheels` reports it; `wheels shoot` and `wheels gun`
  (`wheels ungun`) act on the first remote car copy, for scenarios.

## Consistency

| How it diverges                                                                             | What the player would see                                  | Guard                                                                                                                                                                       |
| ------------------------------------------------------------------------------------------- | ---------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| a late joiner, a copy spawned later                                                         | an undamaged copy of a wreck                               | damage kept by the host and sent with the players (cars) or the NPCs (shared vehicles); the script re-applies it to a new body as a wreck                                   |
| a damage state lost (a bug, a full queue)                                                   | a car whole on one screen, burning on the other            | in the players and NPC digests; a resync sends it again                                                                                                                     |
| sent twice, or an old one late                                                              | a car repaired then damaged again                          | equal states dropped; a state older than the kept one (its revision) never applied; revisions count from the host clock's millisecond, so a game back from a crash is newer |
| an explosion heard after a loading screen                                                   | a car blowing up the moment the world comes back           | only within 3 s of its time; else a wreck put there                                                                                                                         |
| a hit applied twice, or behind a loading screen                                             | double damage; a car wrecked on arrival                    | one-shot; behind the epoch fence (`VehicleHit`, `NpcRam`); dropped after 1.5 s                                                                                              |
| two games simulating one collision                                                          | a double bounce, double damage                             | each game its own car's side; a push applied only when not felt (`BumpLedger`); a copy's hits do nothing here (`CausedElsewhere`)                                           |
| two players asking for one gun                                                              | two gunners                                                | the owner's `Turrets` gives the first; the loser hears who has it and its game unseats it                                                                                   |
| the gunner or the owner vanishes                                                            | a seat held for ever                                       | the host frees the gunner's seats and the vehicle's on the timeout (`ForgetVehiclesOf`), the owner's arbitration follows                                                    |
| a gunner's aim from a V without the seat                                                    | a turret turned by two players                             | the host relays only the holder's aim; the endpoint sends ours only while the seat is ours                                                                                  |
| a chase whose target leaves, or whose vehicle goes                                          | a car chasing nobody, on the guests' screens               | ended by the session (target gone; `ForgetTraffic`); a resync says which shared vehicles chase nobody                                                                       |
| a driver vanishes while its car rolls                                                       | a copy rolling for ever                                    | the copy follows its driver's states for 30 s at most; a vanished player's car is parked as it stood                                                                        |
| a player leaves                                                                             | its weapons-in-a-vehicle state kept                        | forgotten with it on every game; a resync says who has none                                                                                                                 |
| the owner's guns fire for a remote gunner                                                   | every hit counted twice (gunner's copy, owner's real guns) | the owner's game drops what its vehicle's guns hit for 3 s after a gunner's shot (`GunnerFired`, `CausedElsewhere`)                                                         |
| a chase or a damage state from a game that does not run the vehicle (a hand-over in flight) | a car chasing two players, damaged twice                   | the host takes a shared vehicle's `Chase` and `VehicleDamage` from its owner as the session has it only; the guest's own are its game's                                     |

## Stages

Built in this change:

1. **Protocol and session**: the eleven messages, the routing, the host's
   record, late joiners, digests and resyncs, the epoch fence, vanishes.
   Tests: `tests/vehicle_combat_test.cpp` (the rules, and a real host and
   guests over loopback: damage and late joiners, hits to the driver only,
   the gunner race and a vanished gunner, a guest's own vehicle's seat,
   seat combat, exits and mounted shots, bumps, rams and the epoch fence,
   chases, healing by the digests, duplicates), `tests/protocol_test.cpp`.
2. **Mock player**: `--car-damage N`, `--exit-at N --exit-kind K`,
   `--bump N`, `--shoot-cars N`, `--gunner N [--gunner-seat SLOT]`,
   `--ram-npcs N`, `--chase N` (`testing.md`); `tests/peer_wheels.sh`
   runs a mock host and guests through all of it.
3. **Plugin**: `wheels_natives.cpp`, the runtime's queues and state.
4. **Scripts**: `Wheels.reds`, `WheelsNatives.reds`; `TandemSystem`
   keeps whose each parked copy was.
5. **Scenarios**: `wheels-guest`, `wheels-host`, `wheels-bike` (below).

Not built, in the order I would do them:

- A vehicle nobody has had as their car (a quest's parked Basilisk) has no
  gunner seat to give: the seat is a player's car's.
- Quickhacks on vehicles stay `VehicleHack` (`combat.md`); a remote
  driver's car-to-NPC rams by an AI car (a guest's Delamain) are the ride's
  game's like any car.

## Scenarios to run in game

`tools/scenario.sh wheels-guest wheels-bike wheels-host gunner-turret
passenger-combat wheels-guest-area` (`wheels-host` puts our V at the wheel
of its own car itself, `take_car`; `gunner-turret` an armed car of its
garage, `garage armed` then `take_car`: its driver combat
`MountedWeapons`, not a record that only lists weapons (the Caliburn's
two: `armed false`, no gun); a save with none unlocked gets
one until the next test reset: `testing.md`).

- **wheels-guest**: the game joins a mock host that drives round V. Our
  shot (`wheels shoot`) and our V on its gun (`wheels gun`) go to it; its
  street car chases V; its car is dented, loses a tyre and its bumper,
  burns and blows up once on our copy; it bails out and the copy rolls on.
  Look for: the dents and the bumper on the copy matching the mock's
  grid, the tyre flat, the fire, one explosion with its sound, the wreck
  rolling to a stop.
- **wheels-bike**: the host rides a bike and is knocked off it. Look for:
  the bike going on alone and falling, the rider's puppet thrown.
- **wheels-host**: the game hosts at the wheel; a mock guest shoots our
  car, pops a tyre, takes our gun and rams our NPC. Look for: our car's
  damage and tyre, the NPC knocked down along the guest car's way.
- **gunner-turret**: the game hosts at the wheel of an armed vehicle; a mock
  guest takes its gun and fires every 2 s. Checks the seat given and our
  real guns firing for it (`armed true|false` noted: `IsArmedVehicle` of
  that vehicle), then its guns following the guest's sweep between shots
  (`aims its guns`, the gun aims counted). Look for: the muzzle, tracer and
  sound on our vehicle for each guest shot, nothing hurt by them here, the
  turret pointing where it fires and following the guest's sweep between
  shots.
- **passenger-combat**: the game joins a mock host that drives; our V gets
  into a free seat of the copy and draws a gun. Checks no weapon
  restriction on our V and the vehicle state Combat (mode 2). Look for: V
  leaning out of the window, aiming and firing, the window open.
