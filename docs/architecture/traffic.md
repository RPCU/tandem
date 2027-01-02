# Traffic and world vehicles

One Night City has one street: the car one player swerves around is the car
the other sees. Until now only the cars players drive and the quest cars
they ride were shared; each game had its own traffic, or none where its
crowd is off. This is the design for the rest: moving traffic, parked cars,
police cars, wrecks.

Engine facts and their tags are in
[`research/engine/traffic-police.md`](../research/engine/traffic-police.md).
**Nothing here has run in the game yet** (it was written while the game
machine was in use): the core, the mock player and the tests are done and
pass; the scripts compile; the scenarios at the end are what to run first.

**Where the rules live:** what `Traffic.reds` decides (how far a car is
shared and kept, each round's share: ours kept or dropped, new ones held
back, placed or waiting, the farthest swapped; a car stopping for a V on
foot, the checks: a missing proxy, a body gone, spawning or put off, an
orphan; removing ours where another game runs the street; a proxy's
look, wreck, health and lamps, hand-over refusals,
retiring a proxy, a vehicle's flags) is core's:
`tandem/traffic.hpp` (`core/src/traffic_rules.cpp`,
`tests/traffic_rules_test.cpp`), asked through `TandemTrafficRules`
(`plugin/src/street_natives.cpp`, `StreetNatives.reds`).

## The rule

<!-- prettier-ignore -->
| State | Owner | Others |
| --- | --- | --- |
| a traffic car, a parked car, a police car, a wreck | the game that announced it (the owner of its area then), until a hand-over | a proxy: a copy moved where the owner says |
| a placed vehicle (static id, the same everywhere) | the same | their own instance of it, moved and damaged as the owner says |
| who sits in it (driver, passengers, officers) | the vehicle's owner (they are its NPCs, handed over with it) | NPC proxies seated in the vehicle's proxy (`NpcSeat`) |
| a vehicle a player got into | that player's game, from then | the usual car copy (`Seat`, `VehicleState`) |
| the player's own car in a crash | that player's game | its copy |
| the traffic car in that crash | its owner | proxy |

One decider per vehicle, as for NPCs: nobody simulates a competing copy.
Where a higher-ranked player's game runs the street, the others' crowd (and
with it their traffic) is off or thinned, and their own cars there are held
back, as for NPCs (`regions.md` §6).

### Who owns an area

The owner of the NPCs around a player owns the vehicles there too: the
area owner of per-player regions ([`regions.md`](regions.md), "The area
owner": a player's own game, unless its V is deep in the region of a linked
player that outranks it). Traffic follows the same owner, by construction,
because nothing here asks "am I the host". The code asks one question in
one place:

- core: `Endpoint::AreaOwner(player)` and `OwnsArea()` (`endpoint.hpp`);
- scripts: `TandemArea.Owns()` and `OwnsAround(player)` (`Traffic.reds`),
  which ask `TandemRegions.OwnsArea()` and `AreaOwner(player)`: the net
  thread hands the scripts `Endpoint::AreaOwners()` each time it changes
  (each arbitration), not only with the NPC record's changes.

### Several owners, and hand-overs

Built in `core/src/endpoint_traffic.cpp` (`tests/traffic_regions_test.cpp`).
A world vehicle is owned the way an NPC is (`regions.md` §3, §4), with the
same rules and the same thresholds:

- **Who announces.** A game announces a new vehicle of its world only while
  it owns the area around its V (`OwnsArea`, checked by `SendTraffic*`): deep in a higher-ranked linked
  player's region it adds nothing (that game announces the street), but
  for a police car with its crew aboard (`traffic::UnitAboard`: police
  flag, a driver, not a wreck), whose units stay shared wherever they are
  (Occupants): its game announces it anywhere, so their seats can be sent
  (a guest's officer in its own police car in the host's region stood in
  no car, `workspot unread`, pair-car-gunfight-guest 2026-12-21), and for
  a racer of its street race or a car its V drives remotely
  (`traffic::RacerOurs`), which its partners follow wherever it goes. One
  rule, `traffic::AnnouncedAnywhere(flags, racer)`, for the script
  (`Traffic.reds` `Announces`) and the endpoint (`SendTrafficSpawn`'s
  `racer`, from `TandemStreet.SendSpawn`); the endpoint refused the racers
  the script announced there before (2026-12-21). The id
  carries the announcer (`MakeTrafficId(owner, counter)`: its player id in
  the top byte), so two owners never collide. The counter is the plugin's
  (`TandemStreet.NewId`, `traffic::NextCounter`), never one given before in
  the session: a save loaded inside it makes the scripts anew, and their own
  counter, back at 1, named new cars with ids the session still held (the
  new car never shown elsewhere, its states moving the old one's proxy);
  our vehicles of the old world are said gone at that load (session.md).
- **Who runs it** is the announcer until the host says otherwise
  (`TrafficOwnership{id, owner}`); every endpoint keeps the map
  (`Endpoint::TrafficOwnerOf`, `VehicleOwner`; scripts `TandemStreet.RunBy`,
  `TandemWheels.OwnerOf`). Ownership is sticky: players meeting move nothing.
- **What travels where.** The owner's word on its vehicles (spawn, states,
  status, gone, damage, chases) goes to the host, which checks the sender
  runs the vehicle, keeps the record and passes it to the players linked
  with that owner (`ShareTraffic`); its own game shows the vehicle when it is
  linked too. A guest linked with nobody sends its reliable record and its
  states once a second (`regions::kApartStatesUs`), which the host keeps
  and passes to nobody: the record is whole, and where its vehicles are, the
  moment a link forms. Requests (`TrafficHit`,
  `TrafficClaim`, a tyre's `VehicleHit`, an `NpcRam` on a rider) go to the
  vehicle's owner, whoever it is, through the host; the owner answers a claim
  and every game hears `TrafficGone{taken}`.
- **A link forms or breaks**: the newly linked player is sent the owner's
  vehicles (spawns, owners, statuses, damage, chases); a broken link is a
  `TrafficSet` of what it still sees, and the rest goes (`OnLinksChanged`).
- **Hand-over** (host, every 250 ms, `ArbitrateTraffic`): a vehicle whose
  owner's V is farther than 80 m (`kKeep`) and with a player linked with the
  owner within 55 m (`kTake`) goes to the highest-ranked such player
  (`regions::Taker`, on the vehicle's last place), never from an owner that
  holds its region nor while a gunner is on its gun. The steps are the NPC
  hand-over's, one message each (`TrafficHandover` to the giver,
  `TrafficHandoverState` giver → host → receiver, `TrafficHandoverDone`
  back, `TrafficOwnership` to everyone who sees it), retried 3 times after
  1 s, a refusal left alone 5 s. The giver's body is its proxy at once
  (and one taken from us, `OnOwner`), not judged an orphan for 1 s
  (`JustGiven`): `Shared` and `RunBy`, two reads of snapshots the net
  thread replaces, may not show the give in its tick (2 of 12 hand-overs
  left the giver's car untracked and spawned its proxy anew 3 s later,
  fixj 2026-12-23). The check now reads the shown list and each vehicle's
  owner from one snapshot (`TandemStreet.Record`, `Runtime::TrafficRecord`,
  under one lock); the 1 s guard stays until that has run in game. Offered only to a taker whose game has
  shown it 1.5 s (`traffic::ShownLongEnough`: its proxy's body spawns over
  frames). A receiver that cannot run it (no body there) gives it back: the
  giver takes it again where its body stands (inherited), the receiver
  shows it again, and it is left alone 5 s; it goes for everyone
  (`TrafficGone` away) only with no giver to take it back
  (`traffic::GoesBackToGiver`: inherited, a way back refused, the giver
  left). A taker's endpoint answers a state sent again only once its own
  game has accepted, and a give whose retries ran out unanswered is kept
  by the host: the taker's late refusal (its game was behind a loading
  screen) sends the vehicle back the same way, a repeat of it does
  nothing; answered for it by its endpoint, then refused by its game, the
  vehicle had nobody running it. Offered sooner and dropped on refusal, the host's parked cars were
  announced anew, handed and refused four times a second
  (pair-crowd-crossings 2026-12-05). **The riders go with it**: every NPC
  seated in the vehicle and owned by the giver is moved to the receiver in
  the same pass, still seated (no hand-over asks for a seated NPC), its
  chase's target as its target.
- **A crowd car stays with the traffic that drives it.** The giver refuses
  one of its own crowd cars (`IsCrowdVehicle`, not a body tandem spawned:
  `traffic::StaysInOurTraffic`): its traffic system keeps the car in its
  lane (the physics state's traffic bit, engine facts §13.155) whatever
  moves it, so as a proxy it could not follow its new owner: held in its
  lane (`stop`) and kinematic, it stalled 2 to 5 m from its place and was
  teleported (`vehicle teleported`, pair-crowd-crossings and
  pair-device-shortcircuit, 2026-12-01/02). So the giver's traffic drives
  it and the others mirror it; the host asks again after 5 s; when the
  giver's traffic despawns it, it goes (`TrafficGone` away). `street list`
  counts the refusals, and the vehicle bodies tandem spawned (tag
  `Tandem.Traffic`, always spawned) still in our world off its lists:
  left over to go, or that nobody tracks (none, `inherited-cars-go`), with
  the NPC bodies (`Tandem.Proxy`). Only a taker that drives it remotely gets it (that
  game must run it): our body then follows by teleports, registered.
- **An AV stays with the game that flies it.** The giver refuses an AV of
  its world (`AVObject`) as it does a crowd car (`StaysInOurTraffic`'s
  first value): its game flies it on its own path, which a body another
  game spawned does not follow. Handed over in flight at 30 m/s, three AVs
  of one record (`<TDBID:9A889F17:19>`, an AV by its tweakdb flats:
  destruction, drive model, engine, wheel setup and suspension of the AVs'
  base) stood still at 61 m over (-1156, 1998) on both games to the run's
  end (pair-partner-riders 2026-12-23, riders-f2 and riders-f3). One of
  ours whose body left our world is not given to a partner near it
  (`HandsLost`; `LastSeen`: "an AV on its own path") but goes from every
  world, as it would leave their reach within seconds. A take onto a
  proxy body of ours (one inherited from a player that is gone, or from
  an older giver) is refused (`street: handover in: … refused, an AV our
copy cannot fly`): inherited it goes for everyone, else back to its
  giver. Only a taker that drives it remotely gets it.
- **No pop, no duplicate.** Both games already have a body: the giver's real
  car becomes its proxy (a crowd car, given only for a remote drive, is
  stopped in its lane: `TandemHold`, the crowd's own `stop` pattern, then
  moved by the new owner's states); the receiver's proxy
  becomes the real car, put where the giver left it with its health, woken
  up with the giver's velocity and sent back into traffic the way a cab goes
  free (`TandemDriveOn`: an impulse, then `AIVehicleJoinTrafficCommand`,
  research §13.70). A parked car or a wreck stays where it stands. Its driver
  wakes up in its seat (Npcs.reds keeps a rider seated on `Take`).
  **A standing one waits for the way ahead** (`JoinLane`, `traffic::JoinsNow`):
  out of our camera's sight the engine puts a joining car on its lane some way
  ahead in one frame (82 of 165 taken: 4.85 m in most, 7 at most; the
  4.0 m said before was read between two lists, seconds apart),
  whoever stands there. One put 6.9 m on stood 14 s in the car before it, on
  the taker's game (`pair-traffic-drivers` 17:33, 16777289 in 16777284; the only
  such pair of the 252 takes in the kept logs), and the other game, which gives no
  body within 2.5 m of another, had none of it. So it joins once no car we
  know and no V stands within `kJoinReach` (12 m) ahead in its lane, asked twice a
  second; or as soon as our V sees it within 40 m, or is 15 m from it
  (`DrivesOntoItsLane`): there it drives onto its lane, so one stuck behind a wreck is
  the game's own traffic's to take past it (it waited for as long as a V was near);
  one a partner looks at and our V does not, 10 s after we took it, goes to that
  partner's game (`GiveToWhoSees`, `traffic::LooksAt`: 40 m and 37 degrees
  either side of where its V faces, or 12 m), whose camera sees it: it drives there.
  Still waiting: one nobody looks at.
  A wreck, an abandoned or a taken one never does. Not run in game.
  **The engine puts a joining car on in one frame only out of our camera's
  sight** (engine facts §13.561), moving ones too: our V never sees it, a
  partner may (within 80 m in 16 of 82). So it is told gliding there at 3 m/s
  over its own speed (`traffic::GlideOff`, `TandemTraffic.Told`), and never at the
  150 m/s the engine reads for that frame. A jump is one step that stands out against the step before, not
  against the velocity read: that is 0 for many a car in the traffic's hands, and each step
  of two of them was taken for a jump, told ever farther behind (traffic-rammed
  2026-12-27). Never two in a row, never over 8 m in all. Over the kept wire
  records, 1629 cars run and 239 taken: 136 jumps, 3840 by the velocity.
- **A ram** of another game's street car: its copy gives way here as a partner's
  car does (`vehicle-combat.md`, `TandemVehicleMoves.Ramming`; one
  distance read a frame for each beyond 40 m, none has a rule asked), and the push it
  took goes to the game that runs it (`TrafficHit`, `RamTold`). That game had
  only its driver react (`TandemBumped`): now it pushes the real car by what it did not feel itself
  (`BumpLedger`, by vehicle), from 2 m/s (`traffic::Shoved`): out of the traffic's
  hands (`TandemWheels.Hold`), pushed on with its speed, and into the traffic again 2.5 s later once it
  stands (`LaneAgain`), not a wreck nor one whose driver the hit knocked out
  (the game's own rule from 6.5 m/s: it stays put). A copy's rider is not
  knocked off here (`RiderElsewhere`). Not run in game.
- **Coming into sight** (not yet run in game). A link that forms sends
  the newly linked game every vehicle of the owner's at once, and a car
  newly shared near a V comes as its owner announces it: a proxy whose
  body appears in our sight within 50 m (`TandemSight.Seen`, looked for on
  each tick for a second after its body is ready: `traffic::SightPending`;
  on its first frame a body may not stand where its owner says) is drawn in
  by the game's own dissolve (`TandemTraffic.DissolveIn`: an
  `enteventsSetDissolveVisibility` show made by the plugin, feature
  `dissolve`, research `story.md` §13.23), never held back (a car missing
  on one screen is a crash on one screen). Feature off: it appears at once
  (degradation `dissolve`). `street list` counts them ("N came (N
  dissolved in)"). Scenario `traffic-link-dissolve`.
- **An owner that vanishes, or whose world is rebuilt**: its vehicles go to
  the highest-ranked player linked with it within 80 m of each
  (`regions::Heir`, `kHandoverInherited`: the record's place and status; a car
  of the lanes, told as one when announced (`kTrafficLane`), drives on though
  its last owner said "no driver", `traffic::DrivesOn`, `Endpoint::LaneFlags`:
  three stood for good, two lanes queued behind them, pair-near-cars
  2026-12-27);
  the rest go when it vanished, or stay its own after a fast travel (its game
  says what became of them). Rebuilt, only a load or a fast travel leaves
  them (`traffic::LeftOnRebuild`): after a time skip or a frozen game its V
  stands where it stood and its traffic still drives its crowd cars, so
  every vehicle stays its own. Inherited after the 3 h skip, the host's crowd
  cars became their own proxies there, held in their lane and teleported
  (`vehicle teleported`, pair-world 2026-12-05).

## Options weighed

**1. The owner shares its traffic as proxies** (chosen). What NPCs already
do: announce once, stream a transform, apply the lasting state. Cost is
bounded by a budget (below). It needs the others' own traffic off, which
the crowd switch already does for guests (their streets are empty today),
and it makes collisions, theft and wrecks plain cases of "the owner
decides, the others ask".

**2. Deterministic traffic seeded per region, authoritative only near
players.** Rejected. The traffic system is native with no script surface
(two queries, no seed, no spawn, no step), so "the same traffic from the
same seed" would be a rewrite of it, not a setting. And traffic reacts to
everything (a V on the road, a gunshot, a wreck, a light) within seconds:
two simulations diverge the moment either player is near, which is exactly
when it matters. It is the "each game simulates its copy and we sync the
result" the architecture forbids.

**3. Parked cars by their world ids.** Used, as far as it is true. A
placed vehicle has a static `EntityID`, the same in every game: the owner
announces it with that id (`TrafficSpawn::entity`) and the others take
their own instance over as its body, with no copy and no pop. But most
parked cars are the crowd system's (parking spaces filled per game, dynamic
ids): those are shared as proxies like moving traffic, flagged parked, and
cost one message each until someone moves them.

## What travels

Appended to the protocol (`protocol.hpp`); no existing message changed.

<!-- prettier-ignore -->
| Message | Channel | From → to | What |
| --- | --- | --- | --- |
| `TrafficSpawn` | Event | owner → all (kept) | id, record, appearance, static entity id or 0, transform, flags |
| `TrafficStates` | State, 10 Hz (30 near a V) | owner → all | the vehicles that move: id, position, rotation, velocity, lamps (30 bytes) |
| `TrafficStatus` | Event | owner → all (kept) | health 0..1 and the lasting flags (wreck, siren, parked, panic…) |
| `TrafficGone` | Event | owner → all | out of range, removed, or **taken** by a player |
| `TrafficHit` | Event, one-shot | a player's game → owner | damage and, for a ram, the push given |
| `TrafficHack` | Event, one-shot | a player's game → host → every other player | a vehicle quickhack (brakes, explode, accelerate) and its length: the owner applies it, everyone marks it (`devices.md`, "A partner's hack, marked") |
| `TrafficClaim` | Event, one-shot | a player's game → owner | "my V is getting into this one" |
| `TrafficSet` | Event | host → one guest; a guest owner → host | opens a resync: every vehicle shown to it now; from a guest, its whole set |
| `NpcSeat` | (existing) | owner → all (kept) | `owner` with the top bit set names a shared vehicle, not a player |
| `TrafficOwnership` | Event | host → all who see it (kept) | who runs a vehicle now (absent: its announcer) |
| `TrafficHandover` | Event, one-shot | host → owner | give it to `to` |
| `TrafficHandoverState` | Event, one-shot | giver → host → receiver | place, orientation, velocity, health, flags (inherited: the host's record) |
| `TrafficHandoverDone` | Event, one-shot | receiver or giver → host | runs it now (or cannot: it goes); a giver's refusal |
| `TrafficLights` | Event | area owner → its linked players | traffic lights by entity id and colour: on change, all round its V every 5 s ("Traffic lights") |

"Owner → all" reads "owner → the players linked with it, through the host".

### Budget

- **Range**: a vehicle is shared within 120 m of any player and dropped
  beyond 150 m (`traffic::InRange`: no flicker at the edge). At most 48 at
  once (`kMaxShared`): what a game is asked to show, nearest first: with
  the share full, the nearest vehicle left out takes the place of the
  farthest one shared when it is 20 m nearer a V or more, one a round
  (`TandemTraffic.Share`; `street count` ends with how many). A ride's
  host had 53 vehicles, 48 shared in the order they came, the parked cars
  of the start among them (2026-11-22). Sharing goes by range and the
  share's room alone, never by motion: a parked car in range is shared as
  a moving one is. One of ours leaves the share (`TrafficGone`, its copies
  go) out of every V's reach, or with its body gone from our world or its
  entity another car's: `street: vehicle N … no longer shared: why`
  (debug). With its body gone from our world by itself (the population
  system streams out what our V does not see) and a partner's V within
  `traffic::kHeirMetres` (80 m, `regions::kKeep`) of where we last said it
  stood, it is given to the nearest such partner as it last stood
  (`traffic::StreamedHeir`, `TandemTraffic.HandsLost`: `street: vehicle N
… left our world by itself: handed to player P`), a car of the traffic's
  lanes as one that drives, though the engine kept its driver out of it
  (`LostFlags`: given as parked, it stood in the taker's lane for good, a queue
  behind it: 4 of some 13 in one drive, 2026-12-26): that partner's proxy
  body stays and runs on, and ours is a proxy asked for as any other. **Only
  to a player told of it**: the host moves no car (nor its riders, nor an NPC
  given on foot) to one that is not linked with its giver (`Sees`): a partner
  who has just joined, one that parted meanwhile. The car stays its
  giver's (`ReturnTraffic`), or goes when the giver has no body of it either;
  its riders never moved; an NPC on foot goes. A guest was given a car and
  two riders 1.4 s after it joined, before its first word of the street
  (`ids.unknown-npc`, outcomes-defeat-credit-host 2026-12-26). Both
  lines say what the car was at its last state (`LastSeen`: a lane car of
  the traffic, one the crowd parked, or neither; in our view or not; our
  V's distance; its speed). "No driver" (`CarFlags`' 1) is not "parked":
  a lane car stopped far from V has no driver mounted. A test throw took
  such cars (still, no driver): the traffic held them on their rails (one
  drove on at 11 m/s, one never moved) and despawned one 5 s later with
  two untouched cars of its road (16777544, 16777228, proof-dents, retired,
  2026-12-21). The test commands take only a car with no traffic slot
  (`IsCrowdVehicle` false).
- **Both screens, measured** (`street list` on both games at once, then
  `tools/street-compare.py HOST.log GUEST.log`: each list carries our V's
  place, each vehicle's velocity and our own unshared vehicles within
  150 m with why). The 2026-11-22 ride's "45 of 51 vehicles on both" was
  the two lists taken 1.2 s apart while the street moved: the 6 were 3
  vehicles the host announced and 3 it dropped in between (their spawn
  and gone lines say when), and the bodies up to 24 m apart were cars
  moving for those 1.2 s; none was a vehicle one game streamed and the
  other lacked. What the lists did not count: the riding guest's own
  crowd cars, held back (never announced inside the host's region) yet
  driving on its screen, 13 to 34 during the ride; density 0 does not
  stop its traffic (`npcs: guest, own crowd off` at the start of the
  ride). It drove beside the host's traffic and ran into the copies,
  which then burnt out on the guest only.
  Since 0.5.6 each held-back car is kinematic until it is removed or ours
  again (`NoteHeld`, `LetStilledGo`): it pushes nobody and cannot burn
  (not yet run in game).
- **One street, one game's vehicles** (`overlap_despawn = remove`, the
  default): where another game runs the street (our V inside a
  higher-ranked player's region, or that game running our area), our own
  crowd's vehicles and its other cars there (a parked crowd car, a wreck;
  only what is positively the population's own, `traffic::OneSidedOurs`,
  research `vehicles.md` §13.345: a traffic slot, or a traffic car's class
  on its stub after it lost the slot (one its driver left,
  `TandemWheels.CrowdSpawned`), the crowd's parked class, a police car
  without its crew; never a placed one, a quest's by its mark
  or its physics state, any other dynamic car, which a quest or a scene
  may have spawned unmarked, nor one with a quest's NPC, a boss or a police
  unit aboard, `traffic::SeatKept`; parked police cars included since 2026-11-23, and our own
  parked ones we had shared before that game's region came over us) are
  taken out of our world (on the game thread's frame: by its crowd manager
  when one has it as its agent, the drop mark, `crowd agents`; by the
  population system when it spawned it; `entEntity.Dispose` otherwise; never
  freed behind a manager, `../research/engine/vehicles.md` §13.192; never while
  the scene detaches: the dispose gate, `../research/engine/vehicles.md`
  §13.157), two a second and never in the player's sight
  (within 50 m in the camera's view: it waits; one that stands there, 4 s, a
  parked one 10 s, with our V 4 m off or more, is drawn out by the game's dissolve
  and gone 1 s later, `FadesOut`, `traffic::FadeStep`: it stayed for as long as our V
  looked, 96 s in the middle of a road on the guest's screen alone, pair-near-cars
  2026-12-27; not run in game; 27 disposed in one tick,
  a burning wreck among them, and the game died, and again at 30 a second,
  2026-11-23), with whoever
  sits in them. No proxy is spawned within 5 m of one of ours still there
  (`OwnNear`: two bodies in one place collide and burn), nor within
  `traffic::kPairMetres` (2.5 m) of one of ours of its record we share.
  **Two games' cars of one record at one spot are one car**
  (`traffic::Paired`): each world's own at one parking place, which
  neither may take out of its world (a quest's, placed or unmarked: Judy's
  van and the gangs' parked cars at the test field). Where another game
  runs our area, ours within 2.5 m of a car of its record that game
  announced leaves the share and becomes that car's proxy body
  (`street: vehicle N … our body its proxy now`; ours keeps no body, so
  it is never left over: the leftovers removed such a body, a body handed
  over to us, and the pair's check spawned it again, riderec2 2026-12-23): its copy goes from the
  others' screens, and the one body here moves as the owner says (driven
  off or rammed there). Not one of our traffic's passing there: its own driver
  kept the seat, and the pair's rider stood by it (pair-riders-seated,
  2026-12-24). A bodiless parked proxy within 2.5 m of a car of its
  record of ours nobody is shown takes it as its body
  (`traffic::AdoptsOwn`, `street: vehicle N … takes our unshared copy`):
  before, OwnNear put the proxy off for good and the owner's car stood still
  here. So does one that has stood for 3 s with somebody at its wheel (`StandsThere`):
  one placed with its driver is not parked by its flags, and its driver waited for a
  seat for good (`workspot not entered`, two drives 2026-12-26). Shared on both sides after a join, each showed twice on both screens
  (16777608 and 67109536, proof-dents 2026-12-21); pair-devices-mine checks both
  lists for a proxy beside ours or a bodiless one beside our unshared copy. **Our own copy that
  streams in after** a body we spawned for that car (a partner's car shown
  from 150 m off, ours in our world only nearer; one we took over from a
  player that left) takes that body's place (`traffic::TakesOver`, `street:
vehicle N …: our own copy of it streamed in`), unless someone sat in it,
  or it is one we run and is hurt (ours goes then: `Doubled`): both stood there before, in 0.4.0 too
  (the simulated block, sim.md, 2026-12-24; scenario `pair-parked-late`). A
  parked car (never one the traffic spawned for its lanes, `OfTheLanes`: it
  puts the next of its record at the same place, and the two were taken for
  one car) is announced with its spot as its entity (`traffic::SpotId` in
  `TrafficSpawn::entity`, 0 before; a game of 0.4.0 finds no such entity
  and does as before): once it was driven off or rammed away, another
  game's own copy at that spot is still known for it (`AtSpot`,
  `SameSpot`; a placed one by its own id, the same in every game). One of
  ours moved while it was shared, then announced anew (its partner loaded a
  save, whose world has its own at the old spot), keeps the spot it was
  first known by (`TandemTraffic.SpotOf`): announced by where it stood, it
  was there twice (the block, sim.md, 2026-12-24); after the session too
  (forgotten only as the car leaves our world). **Two V's that each run their
  own area** in sight of one street both shared their own of a spot, unseen
  until one was bumped, then there twice on both screens: the car of the
  higher id gives way after 2 s (`traffic::YieldsSpot`, `SpotTwin`), its body
  the other's from then on. One handed to a game that runs its own of that
  spot (the car's game left and came back while a third had it) takes that
  one's body where it was moved to (`JoinOurs`); a wreck, or one with
  somebody in it, keeps its own, and ours goes from our world, seen or not
  (`Doubled`, a copy of ours that streams in there later too, and beside a
  hurt one we run; not a quest's car, which stays: known limit). A wreck of ours
  goes only the population system's way (`TandemWheels.DisposeBySystem`:
  one it did not spawn stays, and no proxy comes onto it) (`entEntity.Dispose`,
  `TandemWheels.Dispose`; `TandemTraffic.Remove`; never one with a player
  or a puppet aboard). Density 0 does not stop the traffic, a crowd null
  area (`overlap = area`) did not either (measured in a ride: 7 to 10 held
  back): the vehicles are removed as they come (862 and 1656 in two rides
  of 150 s), and the riding guest's own within 100 m went from 19 to 36 to
  none. Deep inside another game's region our crowd's own spawners are
  off too (`regions.md` §6; engine facts §13.158; their managers keep
  running, their spawn held, §13.192): no traffic car or
  parked car of ours comes there, and the removal only takes what was
  there before. `ask`: the game's own despawn (`RequestDespawnVehicleAndPassengers`,
  which waits until nobody looks: 39 asked, the cars stayed); `off`.
- **A packet** holds at most 32 entries of 30 bytes: position as floats,
  the rotation in 6 bytes (the quaternion's i, j, k in 1/32767 with r ≥ 0,
  under 0.01° of error), the velocity in cm/s, the lamps in 2. Ten a second is **under
  10 kB/s per guest whatever the street holds**; a quiet street is a few
  hundred bytes.
- **What goes in** (`traffic::Budget`, tested): only vehicles that moved.
  The nearest three quarters of a packet go every round; the rest share
  what is left, longest waiting first, so a far car is refreshed less
  often and never starved. A vehicle that stops is said once more at rest
  (its last state had a velocity: the others would run it on), then leaves
  the stream, with a keepalive every 2 s. A parked car costs nothing until
  something moves it.
- **Near either V** (2026-11-23): between two rounds (30 a second) the
  moving cars of ours within 50 m of a V go again, nearest first, 16 at
  most (`traffic::PickNear`, `TandemTraffic.ShareNear`, the list of the
  last round read anew): where a V could touch them, the copy follows
  closely. Every state carries the moment its game read it (`Runtime`),
  not when the net thread sent it. Two instances at the Kabuki market and
  test field (`street-compare`, 8 lists each, 2026-11-23): the largest gap
  between a car's two bodies 1.5 to 2.9 m (2.3 to 5.2 before), the median
  0.001 to 0.8 m (0.000 to 1.1).
- **Drawing**: each vehicle has its own track (`sync::VehicleTrack`, the
  one player cars use), drawn as far in the past as its own stream needs
  (a `sync::Track` of its arrivals: transit, interval, jitter; about
  100 ms for a near car on a 30 ms link, 150 to 200 for a far one; a fixed
  200 for every car before), extrapolated up to 500 ms along its velocity
  when a far car only gets every third packet, then held. Proxies are moved as
  every vehicle another game runs (`vehicles.md`, "How a copy is moved":
  a kinematic body by default, teleports with `vehicle_move = teleport`);
  one at rest is left alone.
- **Occupants** are NPCs of the owner, shared by the NPC range (100 m,
  `regions::kShare`) together with their vehicle (`npcs::RideOf`,
  `Npcs.reds` `RideOf`): one in a vehicle we hold back is never shared
  (a rider) and one shared that gets into it leaves the shared world at
  once; one in a vehicle not shared (the share full, one the street does
  not share) is not announced, and one shared leaves after
  `npcs::kRideWait` (2 s), a candidate again once its vehicle is shared
  (`npcs: N … sits in a vehicle we hold back|not shared: out of the shared
world with it`). A guest's driver who walked to its own crowd car held
  back inside the host's region was shared, the car not: its copy stood
  in the street (`workspot unread`, pair-crowd-crossings 2026-12-05). A
  quest NPC, a police unit, one in a fight, down or taken over stays
  shared whatever it rides: its copies stand (`workspot unread`), except a
  police unit in a police car of its game, which is announced wherever it
  is (Who announces). Seated
  with `NpcSeat`: one proxy a quarter second at most (`npcs::kSeatEvery`; one a second until 2026-12-26: riding through traffic 67 of 188 riders never had their turn), the one whose vehicle is
  nearest our V first (`npcs::SeatsFirst`), those in our V's view before
  the others, before all a player's own passenger, one that fights or is in a
  scene and one that has waited 10 s (`Npcs.reds` `SeatTurn`; in arrival order, the riders of
  a car passing 10 m from the partner waited 3 s behind six others' and
  were seated after it had gone by, pair-partner-riders 2026-12-06),
  into a street car's body shown for 2 s or more, our V riding or not.
  Seating one took the game down (`engine/npcs.md` §13.154, on foot too,
  2026-11-23) until the **slide guard** (`engine/guards.cpp`): with it, 20
  seated in 12 min on foot, 3 slides answered by the guard, no crash.
  **Until it sits, a rider is out of sight** (`WaitUnseen`,
  `TandemVisibility.Absent`): its body stood through its car's roof, or in the
  road behind it, until its turn, 2 to 3 s for most and 17 s at worst (405
  seated in six games, rideseat 2026-12-24). It is told to sit as it is
  mounted and again once its rig has loaded (`npcs::kRigLoad`), then seen
  0.3 s later (`ShowSitting`) if its bones say that it sits; its car looks
  driverless meanwhile. **By its bones** (`npcs::ReadHips`, `DrawsRider`): told
  alike, 28 of 31 riders in view stood in their seat through the roof (two
  games through Watson, 2026-12-26: hips 0.86 to 1.01 m over the body's root,
  0.65 to 0.68 sitting, 0.04 to 0.16 in the seat's workspot, a biker's 0.07 and
  0.15); their stance and our own flags said they sat. One that
  does not sit after 5 s is put in its seat again, twice (`NeverSits`), then never drawn, animated for 10 s whether our camera sees it or
  not so that its pose can be read, looked at still, and drawn should it sit
  (`rider upright`, once a session); on a bike it is drawn as it is after those 5 s
  (`seatAsIs`), so that none rides with nobody on it; one drawn that turns upright in view goes
  out of sight again. Anew for another seat, car or body. Not judged (`HipsJudged`): a
  player's passenger, a quest's or the story's,
  one that fights or acts in a scene. Each one drawn is said for the run's
  judge (`npcs: proxy N drawn in …`, debug; `tools/run-judge.py`). Seen at
  once all the same: one in a fight, in a scene here (not a crowd
  driver's own voice set's, a scene to the engine while it says a line) or in a
  conversation we listen in on; dead, knocked out, on foot or handed to us,
  as before. Not seated 20 s after its car's body came (`SeatLate`: no seat
  free), or no body of its street car here for 60 s (`CarLate`; their bodies
  come eight a second, and nobody sees one that has none): the fallback `workspot not
entered`, and still seated when it can be; a street car's rider out of sight
  until then (never a person standing in the road), a player's passenger seen
  standing where its owner's sits. `npc riders` counts them;
  pair-riders-seated.
  With the guard off (degraded `slide guard`) or `npc seats hold`, a seated proxy
  waits out of sight and the car has nobody at the wheel (`npc-compare`:
  "its proxy is held"). Seated, a proxy sits the game's way: 0.3 s after its
  mount, its rig loaded, it is put in the seat's own workspot (the car's
  `OccupantSlots`, `TandemVehicles.SeatSpot`), as the engine has each of its
  riders, and out of it before its mount is let go (`LeaveSeatSpot`). With
  the mount, the seat's animset override and the stance `Vehicle` alone it
  stood in its seat, but for a few men's records (engine facts §13.154). Never
  its owner's stance or workspot (engine facts §13.154: drivers stood upright
  through their seat, or were put out of it). A seat is a mount request
  nothing answers: a seated proxy is looked at every 0.5 s, and one out of
  its seat of the body its car has here for a second (the mount undone or
  never taken, the copy's body replaced) is seated again through the same
  gates, a street rider out of sight from the first look (`HideSlipped`), five
  times in a row at most (`npcs::SeatLost`, `Npcs.reds`
  `CheckSeated`: "was out of its seat … seated again"). Two riders seated in
  a street car's copy were out of its seats 4 s on with nothing said, the
  copy empty while its owner's car had both (proof-seated, 2026-12-05).
  The owner looks for riders seat by seat too: twice a second the NPCs
  seated in its shared vehicles within 130 m (`TandemTraffic.OurRiders`,
  `Npcs.reds` `RefreshSeated`) join the NPCs around its V
  (`GetNPCsAroundObject`), which had left out the drivers of six parked
  cars 13 to 35 m from it: never shared, their copies empty (proof-seated,
  2026-12-05; a debug line says how many it lacked). A crowd car's riders
  are in the owner's world only near its camera: farther, the engine keeps
  them mounted with their bodies detached (engine `traffic-police.md`
  §13.217): shown by nobody and found by no search, so not shared, their
  copy's seats empty as the owner's car looks. `street list` counts the
  riders in the world (`seats N`), the detached apart (`detached N`):
  proof-seated compares the first. **Near a partner** (§13.221): the
  engine spawns riders with the car's full appearance (our camera's, about
  17 m), and the population system attaches them (kind 2) only in its
  camera's sight, near V or not, keeping the rest detached in its pool; its
  forced places attach whatever lies in them, but only kinds 0 and 1
  (§13.231). Twice a second
  (`traffic::kRiderInterval`, `Traffic.reds` `Riders`) the owner gives the
  other Vs' places to the plugin, which appends each (radius
  `traffic::kRiderKeep`, 90 m) to those places after each of the
  population system's reference updates, has the places' read count a
  rider (kind 2) within one of ours (on 2.51 the read is inlined in seven
  places: an assembly thunk at each that gives back every register, as
  their code keeps them, and a C++ detour crashed every game, §13.231;
  `tests/riders_thunk_test.cpp`), an attached one
  `traffic::kRiderHoldMargin` (10 m) past our places and past its own
  sphere (`traffic::RiderReach`: the driver of a car standing at the
  sphere's edge, 85.2 m from V, came and went every half second and its
  copy left its seat, pair-glass 2026-12-07), and asks the occupant spawner of
  each car of ours within `traffic::kRiderNear` (45 m) of another V, or
  within `traffic::kRiderReach` (85 m) and coming (at its speed within `kRiderSeen`,
  30 m, in `kRiderLead`, 5 s, or less: `traffic::WantsRiders`), for its own spawn (`TandemWheels.SetPartnerPlaces`, `SpawnRiders`;
  `engine/riders.cpp`), a car just come within reach on the round it comes
  (`traffic::AsksRiders`: one the crowd spawned 29 m from the partner had
  waited 0.54 s); the riders of the cars asked are read every NPC
  round (`TandemTraffic.AskedRiders`, `Npcs.reds` `AddAsked`), the rest
  seat by seat as above. A proxy's seat is followed from its body's coming,
  before our controller (`npcs::FollowsSeat`): seated `kBodySettle` (1 s)
  after its body came, which our controller's `npcs::kRigLoad` (2 s) had
  pushed to 3 s; one seated before then keeps the seat's controller, ours
  going on once it is out of the seat (`Attach`). At 45 m (until 2026-12-27) a street's
  riders were seen 6.9 s after their car was told (median of 100: 4.0 until they
  were asked for, 1.2 to their seat, 1.4 to a pose that sits), and 3 of 12 cars drove past
  the partner with nobody (`pair-near-cars`). At 85 m for every car: seen 3.3 s after,
  17 of 133 looks at a car near with nobody, and 0.5 ms more of the owner's tick (each
  rider is an NPC of its), so past 45 m only one that comes. Of
  those 17 nearly all were riders mounted and shown whose body was 16 to 27 km from
  its car, for as long as it sat, their car empty. The cause (found in the logs of
  2026-12-30 and 2027-01-01): its seat's workspot places a seated body by its
  animation, which the engine runs only for what our camera sees; a rider was forced
  awake until it was drawn and then let go of, and all 348 losses of one drive
  began within a second after (none before; 45 % of a night's cars, mostly all of a
  car's riders or none). That far off no camera saw it again. Now it is animated from
  its mount to its way out (`KeepAwake`; not yet run in game). (A rider still to sit
  in a street car gets none of our controller all the same, `Attach`; on foot it does.) One
  mounted more than 12 m from its car still counts as out of its seat (`OutOfSeat`): out
  of sight and seated again after 1 s. Before, 38 of 118 riders, 143 times, up to 12
  for one. One never sat: its car, handed over at a light, was
  taken as the pair of another of its record; two cars one game announced are never a
  pair (`traffic::OneAnnouncer`). From a car within
  reach to its riders seated there: their spawn, at most 0.1 s to
  be shared, 1 s, and the seat gate (four a second; a car's copy here 2 s,
  `npcs::kFreshCar`), 1.5 s at best: a car at 8 m/s covers the 25 m to
  20 m of the partner in about 3 s. Timeline of a car the crowd spawned
  29 m from the partner (pair-partner-riders, 2026-12-06 11:55): its copy
  there at 29.39, its riders asked at 29.93, shared at 30.13, their bodies
  at 30.22, our controller at 32.21, seated at 33.28 and 34.28 (the gate);
  it had passed 14 m from the partner at 31.16 and stopped 50 m off. Its
  copy's 2 s (`kFreshCar`) alone puts a seat at 31.4: a car born that near
  the partner is still empty there for its first 2 s. Off (degraded `partner riders`): such a car has nobody at its
  wheel on either game. pair-partner-riders checks it.
- **Headlights** are the owner's (flag 32 of the state: a light mode, and
  the car on; a parked crowd car has the mode and is off): a copy gets the
  mode and is turned on, and is checked against its owner's every 2 s (the
  game sets a copy's lights up after it comes). `vehicle lamps [on|off|engine|mode|sync off]`.
- **Lamps, horn and doors** are the owner's too, in each moving vehicle's
  state (`TrafficEntry.lamps`, protocol 55: `kTrafficBrake`, `Reverse`,
  `BlinkLeft`, `BlinkRight`, `Horn`, `DoorOpen << door`; a car at rest is
  said again at once when they change, `traffic::Budget`). The owner reads
  what its engine lit (`TandemStreet.ReadLamps`, `engine/lamps.cpp`:
  the brake input the drive update keeps, the gearbox's reverse gear, the
  traffic's turn; research `vehicles.md` §13.400), its horn (its
  component's `m_hornOn`, or the crowd's traffic honked it within
  `traffic::kHornHeld`: `VehicleObject.OnTrafficAudioEvent` counts each
  honk on the car) and its open doors (its persistent state, twice a
  second), `traffic::CarLamps`. A proxy shows them as they were at the
  moment it is drawn at (`Runtime::TrafficLampsOf`): its controller's own
  brake lamps and lamps calls (`TandemStreet.ApplyLamps`; the indicator
  blinking on the traffic's curve, which the script's `ToggleLights`
  cannot give), `ToggleHorn`, the quests' door event; `street: vehicle N
signals A -> B`. Off (degraded `vehicle lamps`): the lamps stay dark and
  ours are not said; horn and doors still are. Scenario `street-lamps`
  (`--region-lamps`). `NPCBlinkers`, a mod of the player's, still runs
  indicators on each game's own traffic.
- **Proxy bodies** come eight a quarter second, two a tick, at most (`MaySpawn`;
  four a quarter second before 2026-11-23: an area of 96 took 6 s, now 3
  as reckoned; those put off come eight a second, the nearest first
  (`AskPutOff`): left to the check, once a second, they came two a second in no
  order, 35 cars in 17 s, 48 in 25 s with one 16 m off after 16 s; not yet run
  in game; about
  seventy asked for in one tick, our V arriving in an area another game
  shared 96 vehicles of, took the game down twice, `+0x22CA324`), never within
  5 m of a vehicle of ours still standing or 2.5 m of another proxy's body
  (`OwnNear`: copies spawned onto each other flickered and burnt on one
  game). A player's vehicle stays where it stands, so it is judged closer
  (`traffic::OwnInTheWay`): 2.5 m for one every game has (our V's last or
  summoned one, a partner's copy: solid to the car's owner too), and one of
  ours the others do not have (called before it) only where the two would
  touch. By 5 m a guest back in the session had no body, for as long as they
  stood, of two host cars 3.7 m from its own car and bike, and their riders
  waited for a seat (`workspot not entered`, pair-pillion-ride 2026-12-26). `street list` counts the proxies wrecked here only. With this
  moment's spawns spent nothing asks `OwnNear` (`SpawnsSpent`), and
  `OwnNear` and `AdoptOwn` read each vehicle of our world's record and
  place once a tick (`LiveRead`), our cars' bodies looked for only among
  those within reach: every car announced at once (about forty, our V
  arriving in another game's street) asked the engine of every vehicle of
  our world each, the partner's `puppets` 26 to 87 ms in a tick
  (pair-crowd-crossings, 2026-12-23).
- **The look** is the owner's: a proxy takes the appearance its owner
  announced when its body is first shown (a body reused from another proxy,
  our own instance of a placed car, a wreck; a copy of our own world taken
  as its body gets it within a few ticks, one body each half second, once nobody
  sits in it: `Repaint`; 37 of 672 cars kept a paint of ours, 2026-12-27).
  What is announced is the look the body is **drawn** with
  (`TandemCarLooks.Drawn`): a crowd car named by the first of a family of
  looks is drawn as any of them (engine facts §13.560), read from the paint
  of a mesh (`CarLookTable.reds`, generated by `tools/archive/carlooks.py`;
  again after a game update). The wreck's too (an
  overturned wreck was yellow on one screen and red on its owner's,
  2026-11-23). A vehicle whose record changes under the same entity (the
  crowd reusing a body) is gone and announced again; whoever sits in it
  has its seat said again under the new id (`npcs::SeatSaidAgain`: a
  rider seated while our traffic still named the old car kept that car's
  id, its proxy standing beside the copy, proof-seated 2026-12-06). `street-compare`
  compares record and drawn look of every vehicle on both games
  (`pair-car-paint`).
- **The share's round** (`Share`, 10 Hz) reads each of our cars' body, place and speed
  once, the world's clock once (`NoteClock`), and its headlights twice a second (`Lit`;
  its other flags every round): counted 14% lighter (`task scripts:cost`, `TestCostStreet`).
- **The share's cap** is 96 vehicles of ours (`TandemTraffic.MaxShared`,
  48 before: a Kabuki crossing had 71 of ours within the range, most of
  them parked, and 23 went unshared).

## Traffic lights

Run in game 2026-11-22 (a ride, the guest following the host: 736 colours heard, 153 shown, the same light red on both at 53 m). The game runs each crossing natively and tells each light entity its colour
(`TrafficLightChangeEvent`; engine facts §13.156); two games ran their
crossings apart, green on one screen and red on the other. **The area
owner's lights are the truth** (`scripts/tandem/Lights.reds`,
`TrafficLights`, appended, protocol 20):

- A game that owns its area says each colour its game gives a light as it
  changes, and every 5 s all the lights it knows within 150 m of its V
  (`full`); through the host to the players linked with it, as its NPCs'
  word (`Endpoint::SendCombat`, `ShareNpc`), stamped with its id by the
  host.
- A game that does not own its area takes only its area owner's: each light
  that owner named shows the owner's colour the light's own way
  (`TrafficLight.TandemShow`: the lamps off, yellow from the colour it had,
  or red or green), and the game's own changes of those lights are dropped
  (the light's event hook asks `TandemStreet.FollowsLight`: a read, on any
  thread). The others keep their own colours; a light the owner has not
  named for 12 s, an owner that changes, or our game owning its area again
  hands them back to our game from their next change.
- A late joiner or an area that changes owner has the owner's whole set
  within 5 s; a lost change is put right by the next full set.
- What follows the light is only what the light shows: the NPCs' crossings
  and the traffic lanes of the follower's game run on its own phase (its
  traffic is the owner's proxies there).
- A crossing's walk markings are lights of their own (`TrafficZebra`, its
  mesh's `stop` or `default` look) whose handler overrides the light's:
  wrapped and shown the same way (`TandemShowZebra`); before, the markings
  ran on each game's phase while the 8 crossing lights matched (2026-11-23).
- `tools/game.sh cmd lights` lists the counts and each light within 60 m
  with its colour (`crossing`, `zebra`), on each game, to compare. The
  parity dump (`parity`) lists each light the game knows, its own or its
  area owner's (`parity light: ID COLOUR lamp|zebra at X Y Z`), which
  `tools/world-compare.py` compares as the `street` category (a scenario's
  `compare street`, which needs a light both games know; scenario
  `pair-traffic-lights`).

## Collisions: who simulates the impact

Each game simulates the side it owns, and never the other.

- **The player's car** is its driver's: on that game it is a real,
  physical car hitting a proxy, which stands like a wall for the instant
  (a body that is put where it is told). The driver's game runs the whole
  impact on its own car: the bounce, the damage, the sound. Nothing waits
  for the network (principle 2).
- **The traffic car** is its owner's. Two things reach the owner: the
  copy of the player's car arrives at the same place a moment later
  (drawn in the past, as always) and pushes the real traffic car with its
  own body; and the driver's game sends a `TrafficHit` flagged collision
  with the push it gave (from the game's own `VehicleBumpEvent`: the
  velocity change, away from the player's car). The owner wakes the real
  car's physics and runs the game's own reaction to a bump in traffic
  (`HandleTrafficBump`: the driver honks, swerves, panics or is knocked
  out, by the same thresholds as alone). The outcome comes back to
  everyone as state: where the car ends up, its health, its driver.
- Damage is computed where the hit is seen: bullets and blasts from a
  player's game go as `TrafficHit` with health points (that game's weapon
  and perks), and the owner applies them to the real vehicle's health
  pool, with that player's puppet as instigator. The proxy takes the hit
  locally at once, so the smoke starts when the player sees the hit; the
  owner's `TrafficStatus` then says what it really is.
- Two players ramming the same traffic car: two pushes on the one real
  car, in the order the owner gets them.
- **A traffic car running into another game's NPC** is the car's
  owner's: the real car hits the NPC's proxy there, and that game sends a
  vehicle's strike and its ram to the NPC's owner (`combat.md`, "Hits
  between NPCs"); the copy's own collision with the real NPC on the
  owner's game is dropped (`TandemWheelsSync.CollisionOurs`: a copy of a
  world vehicle another game runs is a copy), so it is hit once.
- A traffic car hitting a player's parked car, or a player on foot: the
  owner's car is moved by the owner; the parked car belongs to whoever
  drove it last (its copy elsewhere is not pushed), and a V on foot is
  hurt on its own game by the proxy that hits it: a kinematic body
  (`vehicle_move = kinematic`) carries its owner's velocity, so the game's
  own hit should run (a knockdown, thrown aside); teleported, it had no
  speed and carried a V on its hood. To check in game.
- **Our traffic stops for a partner's V** (`TandemTraffic.Yield`, ten times
  a second on the cars we run; written 2026-11-22, not run in game). The
  native traffic system brakes for our own V by itself and drove through a
  partner's puppet (a host's V run over by a guest's car, 2026-11-22); its
  test for what is in a lane has no script surface (a native of
  `worldRuntimeSystemTraffic`, not decompiled), so the owner's script
  does it: a driven crowd car of ours (not in a panic, not the police,
  not a wreck) with a partner's V on foot in the lane ahead (1.8 m to each
  side, from its nose to 1.5 s of its speed ahead, 5 to 25 m) gets the
  crowd's own `stop` pattern (what `OnStuckEvent` sets) and its horn, and
  `normal` again a second after the lane is clear. A puppet in a seat or
  hidden is not on foot. `tools/game.sh cmd street lanes` lists our driven
  cars and the stops so far; `street count` ends with the stops.
- **No hand-over onto a V** (`regions::ClearOf`, `ArbitrateTraffic`): a
  vehicle within 4 m (`kHandoverClear`, from its origin: half a car and a
  couple of metres) of the V that would take it stays its owner's, asked
  again on a later pass. Handed over, it woke up as a real car of the
  receiver's traffic and drove on with that V on its hood (750 m,
  2026-11-22). Tested (`tests/traffic_regions_test.cpp`,
  `tests/regions_test.cpp`).

## A car a player takes

The vehicle becomes that player's car under the existing rule ("the game
that moves the vehicle owns it"), with no copy spawned on top of it.

1. The player's V starts getting in (`VehicleObject.OnMountingEvent`). Its
   game stops moving the proxy at once (it is the player's to drive now)
   and sends `TrafficClaim`. A game that owns the area claims its own
   vehicle the same way, locally.
2. The owner's side of the session (`Endpoint::TakeTraffic`) grants the
   first claim: the vehicle leaves the shared set and **everyone** gets
   `TrafficGone{taken, player}`, the owner's game too. Whoever sat in it
   is out (`NpcSeat` cleared for all). A claim the host passed on to a
   guest owner that gave the vehicle away before it came (a V getting in
   just as the car is handed over, most often to that V's own game) is
   dropped there, no longer its own: the host keeps the first claim it
   passed on, and when it moves the vehicle it passes it on to the new
   owner, after the state, within 3 s (`Endpoint::RouteClaimOn`; a game
   may be passed its own claim; `tests/traffic_regions_test.cpp`). Before,
   nobody answered it: the giver's crowd car stood beside the claimer's
   car.
3. Every game hands the body it has to that player: at the owner's it is
   the real traffic car (its NPCs are put out beside the door with the
   game's own `VehicleHijackEvent`: they flee or fight as when V jacks a
   car), elsewhere the proxy. Each seat is read as the seat check reads it
   (the mounting facility's child of that slot; `GetAllPassengers` and a
   filter that spared DES-managed NPCs put no one out, 2026-11-21); a
   player stays, an NPC another game runs is its owner's. When the
   player's `Seat` arrives, the puppet's car copy is that body
   (`TandemTraffic.TakeAdopted`): the car never pops, and the puppet sits
   where the driver sat, half a second later (the driver's unmount lands
   first). A `Seat` heard before the `TrafficGone{taken}` (the claim goes
   to the owner first: a lost packet, or a third game hearing through the
   host) waits for it up to 3 s while a shared car of that record stands
   within 8 m (`TandemSeats.OwnCar`), never a copy spawned into the street
   car's body; past 3 s a copy of its car spawns there, said as the
   `taken car copied` fallback. An NPC put out is watched for 3 s (`TandemEvicted`) and put
   out again while it is back in the car: a rider the occupant spawner
   had just spawned for the partner nearing the car (Occupants) was
   still being seated, and its seat came back (traffic-host on 2.51,
   2026-12-14: the puppet sat in the back). The puppet waits that long
   for its own seat (`TandemTraffic.SeatBeingFreed`), then takes another.
4. From then on it is `Seat` + `VehicleState` from the thief, 30 Hz, as
   any car a player drives. When they get out it is a car they left
   parked.

Two players at the same door: the first claim wins; the other hears the
same `TrafficGone{taken, winner}`, and its game takes its V out of the seat
again. A claim on a vehicle that went out of range at that moment is
answered by the `TrafficGone{away}` already on its way: the claimer keeps
the car it sits in (it is theirs to drive either way), mortal again (the
proxy's god mode off, `Retire`). A dynamic body our V took that leaves our
world is out of the taken list (unless it is still a player's car here:
a partner's copy, a car left parked, our V's own): the crowd gives its id
again, and a new car under it was never shared.

The crime, if it is one, is the thief's: its own game ran the mount and
`StealVehicle`, and its own prevention system counts the witnesses (see
[`police.md`](police.md)).

## A car driven remotely

The take control quickhack ([`remote-views.md`](remote-views.md)): the
hacker's game drives the car from where its V stands. A shared vehicle is
run by that game while it does: its `Activity` names it (`traffic`), the
host hands it over at once (`ArbitrateTraffic`: no distance rule, no
`ClearOf`) and hands it to nobody else while its view names it (a second
driver: the owner keeps it, else the lowest id; the second's game refuses
its own takeover). The driver's game leaves its proxy to its own V's hands
the frame it takes the car (`Drive`), keeps it where it drives it when it
is handed over (no teleport, no traffic drive on), and counts it driven
(`FlagsOf`: remote controlled is not parked, so its states stream). Its
giver refuses nothing for it (`OnGive` refuses only a car its own V drives
remotely). A crowd car of the giver's traffic is given too (the one case
`traffic::StaysInOurTraffic` lets go): the giver's body, held in its lane,
does not follow the driver's moves and is teleported after 15 frames (the
`vehicle teleported` fallback; no script call takes a car out of traffic).
Out of the car, the usual rules. Tested in
`tests/traffic_regions_test.cpp`.

## Drivers and passengers

They are the owner's NPCs and travel as NPCs, with the message that
already seats Panam in the host's quest car: `NpcSeat{npc, owner, seat}`.
`owner` names the vehicle; with the top bit set (`kSeatInTraffic`) the
rest is a shared vehicle's id instead of a player's. The host's share loop
sends it for any NPC it shares that sits in a shared vehicle; a guest seats
the proxy in the vehicle's proxy, takes it out when the host says so, and
deletes a seated proxy only once it is out (the rule for car copies). When
the vehicle goes or is taken, the session clears its seats for everyone.

While our own V sits in a vehicle no proxy is seated (mounting one then
crashed the game, engine facts §13.154): it waits out of sight and takes
its seat when our V is on foot again, so from a seat the others' cars have
nobody at the wheel.

A driver that gets out (a crash, a panic, pulled out) is an NPC on foot
from that moment: `NpcSeat` out, then its states as for any NPC.

## Explosions and wrecks

- A vehicle's health is state (`TrafficStatus`), kept for late joiners and
  in the digest. The proxy's own health pool follows it, so the damage
  stages (smoke, then fire) show by themselves on every game. A proxy is
  immortal on the games that do not run it (`TandemTraffic.Spare`: the god
  mode the game gives a quest car tagged `Immortal`) until its owner says
  destroyed or it becomes theirs: crashes into a guest's own cars burnt
  proxies out on that game only, their wrecks and parts on one screen.
  A body that stops being a proxy has its own life back: retired (its
  vehicle gone, the session over: a placed car of our own world, a body
  kept for reuse) or taken by a player (its car from then on,
  `Wheels.reds`). A body someone sat in is never deleted at once when its
  vehicle is dropped (a car deleted with somebody in it or 0.3 s after
  froze the game, engine `vehicles.md` §13.101, §13.416): it is left over,
  in the session too, and goes once settled and out of sight ("Left over",
  below). Until it is handed to that removal, the next vehicle of its
  record and look takes it (`TandemTraffic.Reuse`), its "someone sat in
  it" mark kept; never with a player in it. One
  our V gets into is V's car and stays. Kept until the session's end
  instead, as before 2026-12-24, one stood across a road 36 minutes on the
  host's screen alone, its game and its guest long gone (a hearse, 16777494,
  seathack). At the session's end a car of ours
  stopped for a partner on foot drives on, and every body the session held
  kinematic gets its physics back (`TandemVehicleMoves.TickHeld`).
- At zero the owner's vehicle explodes the game's way. On the others the
  status says destroyed and the proxy's health is set to its minimum: the
  **game's own explosion** runs there too (the blast effect, the sound,
  parts flying, the wreck), once. Each V near it is hurt by the explosion
  its own game runs, by its own armour and difficulty: the target's game
  decides, as for every other hit.
- A wreck stays: it is a shared vehicle with the destroyed flag until it
  goes out of range. A late joiner, or a guest that arrives later, gets it
  as a wreck put there (destroyed state and appearance), not blown up
  again.
- Who pays for it: the owner's `VehicleComponent.OnDeath` runs with the
  instigator the owner applied the damage with (the offender's puppet),
  so the owner's V is not blamed for a car a guest blew up. The heat is
  the offender's game's (its own hit on the proxy; `police.md`).

## Left over

A body of ours someone sat in outlives its session (a partner's car copy
its puppet drove or rode in, a summoned car's old copy too, `garage.md`)
or its vehicle (a street proxy, from the moment it is no longer shared:
`TandemLeftovers.AddSpare`). So does a car of
ours on a body we spawned (a proxy handed over to us, or inherited from a
player that left or timed out, `TandemTraffic.LeaveSpawned`) once it
leaves our street: out of everyone's reach (at once with nobody left to
share it with) or at the session's end, our own leave included
(`street: session over: …` counts them). Spawned
always, nothing else would take it out of that world: before 2026-12-23
such bodies stood about the host, 0, 9, 16, 24 then 32 after the leaves
of five joins in one world, while its ridden cars went from 10 to 2
(pair-partner-riders). Not a car a player took or claimed, nor a quest's.
`street leave untracked` leaves over the ones an older build left. Built
2026-12-20 (`scripts/tandem/Leftovers.reds`, not run in game): at the
session's end the street's proxies someone sat in and, from the tick out of
a session, the parked copies (`LeaveParked`, a
leaving puppet's car parked a few frames after its body went) are ours to
remove. Each goes the way the game lets a parked car it no longer needs
go, once (`traffic::LeftoverStep`, in this order):

- nobody in it by any account: a remote player's puppet seated or on its way
  in, our V (its state machine still seated too, `TandemAboard.Anyone`, or
  driving it from afar), the
  vehicle's own count, a mount in any of its seats, a stale one whose body
  is gone included;
- no leaving player's body still there;
- nobody in it for 5 s (`kLeftoverFreeSeconds`; a car copy deleted 0.3 s
  after an unmount froze the game);
- not held kinematic;
- out of our camera's view beyond 40 m, or beyond 120 m whatever the view
  (`kLeftoverNear`, `kLeftoverFar`);
- the dispose gate on.

A shared car announced again where one stands (a guest that left and came
back: the street's record shared once more) takes it back as its proxy
body: same record, within 5 m of where its owner says the car stands, not
handed to the removal yet, nor a spare of this session, `Reuse`'s
(`TandemLeftovers.TakeBack`,
`TandemTraffic.Reclaim`, as the spawn and the body check ask). Left on the
list, it stood in its own way: the proxy's spawn waits while a body of our
world stands within 5 m (`OwnNear`), and a leftover goes only out of our
sight; a partner that came back had no body for the wreck before its eyes
for 22 s (proof-wreck, 2026-12-21).

Its deletion is the plugin's, never a script tick's: Codeware's
`DeleteEntity` disposes of the entity at once on its caller's thread, and
from a script tick beside the scene's detach phase the scene detached it
twice, the freeze that kept these bodies until a load (engine
`vehicles.md` §13.6, explained in §13.416). The sweep (four times a
second, in a session or out) hands a settled body to
`TandemWheels.RemoveLeftover`; on the game thread's frame, one body a frame,
the dispose gate's read (attached, no scene request pending, outside the
detach phase) and no teleport of ours queued, the script looks again
(`TandemLeftovers.RemoveNow`: anyone in it, a player leaving, or no longer
its answer, and it stays) and deletes it. The dispose gate off: it stays
where it stood until a load (`car left behind`, said once a body); refused
by its scene 600 frames running, the same, and the sweep hands it again
12 s on. Every other deletion of a vehicle of ours, in a session or not
(`TandemEntities.Delete`: a summon's old copy, a race car, a retired
proxy, a test reset's copies), goes through the same gated queue
(`TandemWheels.DeleteVehicle`, then `TandemEntities.DeleteNow`, four a
frame), a few frames after its caller's word; a test reset says ready only
once none waits (`TandemWheels.VehiclesWaiting`). With the gate off those
are deleted from the script tick as before (the `dispose gate` entry says
the crash is not guarded). `tools/game.sh cmd leftovers`: each and why it stays; `test query
leftovers [removed|why]`; scenario `leftover-cars`.

## Dents

A crash is the owner's (built 2026-12-11, not run in game): its car's
dents and the parts it loses are said as they come, and every proxy shows
them, the way a player's car's are (`vehicle-combat.md`, "Damage and
destruction"); before, a traffic car crumpled on its owner's screen stood
clean on the others', its health alone shared (smoke, then fire).

- **The owner says.** Every vehicle's component reports its dents
  (`VehicleComponent.OnGridDestruction`, the 16-cell grid) and a part that
  comes off (`OnVehicleOnPartDetached`); the wraps only queue them
  (`TandemObjectKind.Dent`), the tick decides (`vehiclecombat::DentStep`):
  a shared vehicle we run is noted and said at the next sample, four times
  a second at most, as `VehicleDamage` (its health and wreck stay
  `TrafficStatus`'s), to the players linked with us like its other state.
- **Every proxy shows it**: its grid set when its owner's changed, the
  parts detached, each once, again on a new body (`Wheels.reds` `Apply`,
  `Check`). The owner's word is the 16 cells the engine reports; a body is
  set by points, two layers of 15: the points that give those cells
  (`vehiclecombat::GridPoints`, the engine's own formula inverted,
  research vehicles.md §13.330). The engine reports each set as a dent of
  the body's own: the wrap leaves out a report within `PutEcho` (0.5 s) of
  our set (`VehicleComponent.tandemPutAt`).
- **A proxy dented here alone** (our V's car ran into it: the contact is
  our game's, the dents its owner's) is put back to its owner's grid a
  second later (`kDentWait`; the owner's word on the same contact, from its
  real car pushed by our car's copy, usually comes first); a part it lost
  here stays lost (no call puts one back): a debug line says so. A proxy
  whose owner said no dents and whose record comes dented
  (`VisualDestruction.SetVisualDestruction`) is put back to its record's
  dents, as vanilla sets them (`PutPreset`), not to a clean body.
- **Handed over**, a vehicle keeps its dents: its receiver starts from what
  its giver said (`Runtime::OwnEntry`), and numbers its word after the
  giver's (`Endpoint::SetVehicleDamage`: two games' counts start apart, and
  the receiver's word was dropped as older; `tests/traffic_regions_test.cpp`).
- `street list` ends each row with `dents D parts P` (the session's word:
  the grid's 16 cells summed, the parts off); `tools/street-compare.py`
  reports a vehicle whose dents differ. Scenarios: `traffic-dents-guest`
  (a mock host's parked car dented), `pair-devices-mine` (two games: after
  the mine's blast, every shared car whose dents changed on either game has
  the same dents within 0.1, parts off and wreck on both; none near or none
  dented is a note). `street park M X Y Z` puts a parked car of ours, never
  a lane car, a truck or a bike, at a spot (by a mine, by hand): proof-dents,
  which did so, was retired 2026-12-22 (a Barghest container truck took no
  dent, a Hella 0.02 alike on both games). A blast and traffic's
  crashes dented cars read by the owner and shown alike on the partner
  (16777595 3.41 and 5 parts, 16777319 7.85 and 2: pair-partner-riders,
  pair-devices-mine, 2026-12-21); our own impacts never did (a shove slid
  a car 11.7 m on its wheels; one lifted to be dropped hung where it was
  put, its physics never taken: 16777536, 16777713; `street crash`, which
  did both, is gone). Each engine report is
  logged raw (debug: `wheels: grid report of vehicle N … cells S`), apart
  from the session's sum.

## Consistency

<!-- prettier-ignore -->
| How it diverges | What the player would see | Guard |
| --- | --- | --- |
| a late joiner | an empty street | spawns (at the latest transform), statuses and seats are kept and sent with the NPC domain |
| a spawn, a removal or a status lost (a bug, a full queue) | a missing car, a ghost, a car that should be a wreck | the shared set and each status are hashed into the NPC digest (a status that says what its spawn said, whole with its flags, is hashed as none: a hand-over's receiver keeps one, the host only what differs); a resync opens with `TrafficSet`, says the status of each vehicle it shows (as announced where the host keeps none) and drops the guest's dents of the vehicles it does not run before the host's follow (a car a guest gave away, its last word lost: sim-fuzz seed 7022) |
| sent twice (a resync, a duplicate) | two cars in one place | a known id is not announced again; statuses equal to the copy are dropped; hits and claims are one-shots |
| a state overtakes its `TrafficGone` (other channel) | a car back from nowhere | states only for known ids |
| the owner's world is rebuilt (fast travel) | cars drawn where the old street was | `TrafficStates` share the NPC states' numbering: `Epoch::firstNpcSeq` fences both |
| a hit or a claim aimed at the owner's old world | a wrong car damaged or taken | behind the epoch fence, like `NpcHit` |
| hits queued behind a loading screen | a car wrecked the moment the world is back | dropped after 3 s |
| a proxy's body streamed out or lost in our fast travel | an invisible car | the script's check against the session's record, once a second: spawned again after 3 s |
| our V rides in a car another game moves (its copy here, teleported every frame) | no proxy of anyone's traffic, nor of their NPCs: an empty street from the seat | that car is not teleported two frames running while a body of ours spawns; with `vehicle_move = kinematic` never teleported (`vehicles.md`, "How a copy is moved"; engine-knowledge §13.141) |
| the owner vanishes | frozen cars | the session ends on the 5 s timeout; proxies go with it, our crowd and traffic come back |
| a guest vanishes in a car it took | — | it was its car: it stays parked with its puppet's car copy, as any car of a player that left |
| a guest vanishes mid-claim | a car nobody drives | the claim was granted or not; if granted the body is its (parked) car, if not nothing changed |
| a proxy that had an occupant must go | a crash (engine-knowledge §13.6) | never deleted in the session: kept out of range and reused for the next vehicle of its record; at its end removed once settled and out of sight, on the game thread's frame through the dispose gate ("Left over") |
| a guest owner's spawn or removal lost | a car missing for its linked players, or a ghost | its vehicles are hashed into the `OwnedDigest` with its NPCs; twice different, it sends its whole set (`TrafficSet` from the guest, its spawns, statuses) |
| a hand-over step lost | a car nobody runs, or run twice | one owner at every moment (the host moves it when the giver's state arrives); each step retried 3 times; a repeated state is answered with the same `Done` |
| the receiver cannot run it, or leaves mid hand-over | a frozen car, or one handed and refused in a loop | back to its giver, left alone 5 s; with no giver to take it back it goes for everyone (`TrafficGone` away); a receiver that vanished is an owner that vanished |
| a request aimed at the old owner | a hit or a claim lost | routed by the session's owner map at the host: the new owner gets it |
| a guest's word about a vehicle it does not run | a car moved or wrecked by two games | the host drops it (and the referee flags it: `authority.not-owner`) |

## Stages

Built in this change:

1. **Protocol and session** (`protocol.hpp`, `endpoint.cpp`,
   `traffic.hpp`): the messages, the owner's record, late joiners, claims,
   the epoch fence, the digest and resync. Tests: `tests/traffic_test.cpp`
   (packing, the budget, and a real host and guests over loopback: late
   joiner, claim race, hits, fence, heal by digest, duplicates, a vanish),
   `tests/protocol_test.cpp`, `tests/consistency_test.cpp`.
2. **Mock player**: `tandem-peer host --traffic N [--npc REC]
[--wreck-at S] [--traffic-at S]` drives N cars round the guest and parks
   one (announced S seconds after the guest is there: during its ride,
   with `--mode drive`); `join --ram-traffic S`, `--steal-at S`
   (`--steal-driven`: a car with a driver).
3. **Plugin**: `street_natives.cpp` (`TandemStreet`), the runtime's queues
   and per-vehicle tracks, the packet budget on the game thread.
4. **Scripts**: `Traffic.reds` (the owner's share loop, proxies, status,
   claims and adoption, hits and bumps, checks), `NpcSeat` in shared
   vehicles (`Npcs.reds`), adoption in `System.reds`.
5. **Scenarios**: `traffic-guest`, `traffic-host` (below).

6. **Several owners** (`endpoint_traffic.cpp`): a guest that owns its area
   shares its vehicles, requests go to each vehicle's owner, hand-overs
   when players part (riders with the car), heirs when an owner goes, the
   owned digest. Tests: `tests/traffic_regions_test.cpp`; mock player
   `--mode region --region-cars N [--region-driver] [--region-chase]`;
   scenario `wheels-guest-area`.

- **AVs** are shared as the cars are (`traffic::Shareable`, since
  2026-12-20; not yet run in game): the police's (the MaxTac AV,
  `police.md` item 5), a quest's, any but the NCART. One the sectors place
  has a static id: the others take their own instance of it as its body
  (as a parked car, "Parked cars by their world ids" above), so it is
  never doubled; a spawned one is a proxy on its owner's stream, moved as
  every vehicle another game runs (one function for every class of
  `vehicleBaseObject`, `vehicles.md`). What our game removes where another
  runs the street stays cars and bikes (`OneSided`, `HeldBack`).
- **The probes** this list began with (research §13.34, §13.70) are
  answered: density 0 does not stop a game's traffic ("One street, one
  game's vehicles" removes it instead), per-frame teleports gave way to the
  kinematic body (`vehicles.md`, measured 2026-11-22/23), a crowd car held
  in its lane (`TandemHold`) and a woken proxy joining traffic
  (`TandemDriveOn`) are the hand-over's ("No pop, no duplicate" above).
  Left to see in game: a proxy's wheels turning (`vehicles.md`, "Not the
  default").

Not built:

- The rest that is not a car, a bike or an AV is left to each game.
- A game's own crowd cars where another game runs the street are held
  back (never announced there) and kept from spawning (`regions.md` §6,
  "The overlap, held back": `overlap`, `overlap_despawn`) and removed
  ("One street, one game's vehicles", above).

## Scenarios to run in game

`tools/scenario.sh traffic-guest traffic-host wheels-guest-area` and `ride-traffic traffic-yield`
`traffic-dents-guest pair-devices-mine` (with `police-guest police-host`, see `police.md`).

- **traffic-guest**: the game joins a mock host that drives four cars
  round V and parks one, with a driver in the first; one burns and blows
  up. Checks the proxies' count, the seated driver, one explosion, the
  wreck, and that everything goes with the host. Look for: cars sliding
  or hovering, wheels not turning, the driver's pose, the explosion's
  sound and fire, the wreck staying.
- **traffic-host**: the game hosts on a street with traffic (drake-ave:
  the test field has parked cars only); the mock guest rams a car every
  4 s, then gets into one with a driver. Checks that our cars are
  announced, the ram applied to the real car, the driver put out, the
  taken car handed to the guest's puppet at its wheel (`query mounted
puppet`) with no second copy. Look for: the rammed driver's
  reaction, the evicted driver beside the door, the puppet at the wheel
  of the same car.
- **ride-traffic** (written 2026-11-22, not yet run): the game joins a
  mock host that drives, our V rides in its car copy, and the host's four
  cars and a parked one are announced 30 s in (`--traffic-at`), during the
  ride. Checks that every proxy gets its body from the seat, that a
  vehicle of our own spawns too, and that no body is asked for again
  (`street: check: … body was gone`). Look for: the cars round us while
  we ride, the copy's motion while they appear (held every other frame).
- **traffic-yield**: the game hosts on a street with traffic (`YIELD_AT`,
  default drake-ave), a mock guest stands in a lane: where a car of ours
  heading north drives at the moment (`cmd street lanes`), our V 6 m east
  of it on the kerb (the fixture's fixed offset left the mock 10 m off the
  road in five runs, 2026-11-22). Checks that a car of ours stops for it.
  Look for: the car
  stopping short and honking, the queue behind it, the puppet never pushed.
- **wheels-guest-area**: the game hosts; a mock guest 400 m away owns its
  area and runs three cars of its own (the first driven by its NPC, chasing
  us once we meet). It walks up (its cars appear as proxies, its chase
  reaches us), then off, leaving them by our V: handed over to our game.
  Checks the proxies, the chase, the hand-over in and the driver inherited
  in its seat, nothing refused. Look for: no car popping or doubling when
  it changes hands, the driven one driving on in our traffic (or stopping:
  note which), the driver still at the wheel, the giver's car on the mock's
  side (a proxy now) not fighting its new owner.
