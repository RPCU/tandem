# Traffic, world vehicles and police: what the game exposes (2.50)

Read on 2026-11-19 for [`architecture/traffic.md`](../../architecture/traffic.md)
and [`architecture/police.md`](../../architecture/police.md). **Nothing here
was run in game**: the game machine was in use, so every line is from the
decompiled scripts, the RTTI dump or Codeware's source. Earlier notes on the
same systems: [`coop-quests-world.md`](../coop-quests-world.md) §9 (police)
and §10 (crowds and traffic), [`coop-regions.md`](../coop-regions.md) §5,
[`engine-knowledge.md`](../engine-knowledge.md) §6 and §13.6 (vehicles).

| Cited as          | What                                                                                     |
| ----------------- | ---------------------------------------------------------------------------------------- |
| `final.reds:LINE` | decompiled vanilla scripts of 2.50, `~/.cache/tandem/ref/gamescripts/vanilla/final.reds` |
| RTTI              | `docs/research/data/rtti-natives-2.50.tsv` (live dump of 2.50)                           |
| `CW path`         | Codeware source (MIT), `~/.cache/tandem/ref/codeware`                                    |

Tags: `[S]` read in the vanilla scripts, `[R]` read in the RTTI dump, `[C]`
Codeware's source, `[T]` measured by tandem in game, `[I]` inferred from
those (stated nowhere, not tested), `[U]` reported by the user from play.

## 13.32 Traffic and world vehicles

### What traffic is

- **Traffic vehicles are crowd members.** A traffic car is a vehicle with a
  `gameCrowdMemberComponent` driven along lane splines by the native
  `worldRuntimeSystemTraffic` (size 0x92d0, no script functions); its
  driver and passengers are ordinary crowd NPCs mounted in it. The vehicle
  side: `vehicleBaseObject.IsCrowdVehicle()`, `HasTrafficSlot()` (the same
  native handler, `0x141525d70`), `IsInTrafficPhysicsState()`
  (`0x142b99670`), the blackboard flag `Vehicle.IsCrowd`, the script
  callbacks `OnInCrowd` / `OnOutOfCrowd` (`final.reds:88921-88937`, they
  set `m_inTrafficLane`) and `m_crowdMemberComponent.ChangeMoveType(n"stop"
/ n"normal")`. `[S]` `[R]`
- **The script interface to the traffic system has two queries and no
  switch**: `TrafficSystem.IsPathIntersectingWithTraffic` and
  `FindEntitiesNearPlane` (`final.reds:317434`, RTTI
  `worldTrafficScriptInterface`). Nothing spawns, despawns or scales
  traffic from scripts. `[S]` `[R]`
- **Crowd density covers the cars.** With the guest's crowd turned off
  (`CommunitySystem.ChangeDensityModifier(0.0)`, `Npcs.reds`), its streets
  are empty of traffic too: this is what the user sees today ("each game
  has its own traffic, or none where the crowd is suppressed"). `[U]` It
  fits traffic vehicles being crowd members. Not measured: how long cars
  already spawned stay, and whether parked crowd cars
  (`worldCompiledCrowdParkingSpaceNode`) go with them. `[I]`
- **Parked cars** come in two kinds. Placed vehicles (a quest's car, a
  gang's cars in front of its hideout) are world entities with a static
  `EntityID`, the same in every game (`EntityID.IsStatic`,
  `final.reds` native struct). Crowd parking spaces are filled by the crowd
  system per game: their cars have dynamic ids and differ between two games
  (the roll is not seeded by anything shared). `[S]` for the id kinds,
  `[I]` for the roll.
- **No script call removes a vehicle that is not ours.** Codeware's
  `DynamicEntitySystem.DeleteEntity` only knows entities it spawned
  (`CW scripts/World/DynamicEntitySystem.reds`); `gamePuppet.HideIrreversibly`
  is for puppets; `PreventionSpawnSystem.RequestDespawn` /
  `RequestDespawnVehicleAndPassengers(vehicle)` take any id or vehicle but
  are written for what that system spawned (`IsEntityRegistered`);
  `ReactionSystem.MarkDespawnCandidate(id)` is used by an AI task on NPCs
  (`final.reds:474500`). Whether the last two take a traffic car away is a
  probe for a day the game is free. `[S]` `[C]` `[I]`

### Finding the vehicles of the world

- The targeting filters have no vehicle class (`TSFMV`: player, puppet,
  sensor, device, other; `final.reds` enum), so
  `GetEntitiesAroundObject` is not a way to list cars. `[S]`
- Every vehicle runs script callbacks when it enters and leaves the world:
  `VehicleObject.OnGameAttached()` and `OnDetach()`
  (`final.reds:88001`, `:88015`). Wrapping both gives a complete list of
  the vehicles of a game's world, by name, with no engine layout.
  `[S]`; used by `Traffic.reds`, not yet run.
- Telling them apart: `IsCrowdVehicle()`, `IsVehicleParked()`,
  `IsPlayerVehicle()` (a garage car), `IsPrevention()`
  (`final.reds:87731`), `IsQuest()` (`VehicleComponentPS.IsMarkedAsQuest`),
  `IsAbandoned()`, `IsStolen()`, `IsDestroyed()`, `HasPassengers()`,
  `VehicleComponent.HasActiveDriverMounted(game, id)`,
  `VehicleComponent.GetAllPassengers(game, id, includeTrunkBody, out)`
  (`final.reds:89773`); classes `WheeledObject` (cars and bikes: `CarObject`,
  `BikeObject`), `AVObject`, `TankObject`. `[S]`
- State worth sharing, all readable: `GetWorldPosition/Orientation`,
  `GetLinearVelocity()`, the `Health` stat pool of the vehicle's id (a
  street car has about 1050 points, engine-knowledge §6),
  `GetVehiclePS().GetSirenState()`, `IsPerformingPanicDriving()`. `[S]`

### Collisions, hits, explosions

- **A bump is an event on the vehicle**: `VehicleBumpEvent{impactVelocityChange,
isInTraffic, hitVehicle, hitNormal}` → `VehicleObject.OnVehicleBumpEvent`
  (`final.reds:88458`). For a vehicle in traffic it calls the private
  `HandleTrafficBump(impact)`: above `AIGeneralSettings.minUnconsciousImpact`
  (6.5 m/s) the passengers may be knocked out
  (`TriggerUnconsciousBehaviorForPassengers`), else the driver escalates
  (`EscalateBumpVehicleReaction`), and it honks below the honking
  threshold. `[S]`
- **Damage goes through the damage system like an NPC's**: `OnHit` →
  `DamagePipelineFinalized(evt)` (`final.reds:88832`: a stim to the driver
  when the passengers are police, then `ApplyDamagesToDriver`). The
  vehicle's `Health` pool reaching zero is `VehicleComponent.OnDeath`
  (`:91722`): `ExplodeVehicle(instigator)` (the `Attacks.CarMediumKill`
  game effect, parts detached, the explosion effects, `KillPassengers`,
  the wreck appearance), then `PreventionSystem.NotifyVehicleExplosion`
  when `ShouldPreventionReactToExplosion()` (hit by the player, a crowd or
  parked car). So **setting a proxy's health to zero is the game's own
  explosion**, with its sound, fire and wreck. `[S]`
- The damage stages in between (smoke, fire) follow the health pool by
  themselves on whatever game holds the vehicle. `[I]` from the stage
  effects being driven from `VehicleComponent`'s health callbacks.
- A fleeing driver: `TriggerDrivingPanicBehavior(threatPosition)` (private,
  `final.reds:88621`), guarded by `CanStartPanicDriving()`. `[S]`

### Getting in, stealing

- `VehicleObject.OnMountingEvent(evt)` (`final.reds:88088`) runs for every
  mount; for the player it calls `ReevaluateStealing(character, slot,
occupiedByNonFriendly)` and then `StealVehicle(thief)`: a
  `CrowdIllegalAction` stim, a `CrimeWitness` active stim for 4.4 s, and
  `GetVehiclePS().SetIsStolen(true)`. `[S]`
- The driver being pulled out is the player's own workspot sequence;
  `VehicleComponent.StealVehicle(slotID)` (`:92056`) sends the passenger a
  `VehicleHijackEvent{driverAllowedToGetAggressive}` and the vehicle a
  `StealVehicleEvent` (which sets `m_abandoned`). `[S]`
- **Stealing a car is no heat by itself**: `PreventionVehicleStolenRequest`
  only counts for NCPD vehicles (`OnVehicleStolenRequest`, `:141470`), and
  nothing in the scripts creates that request (native, or dead). What a
  theft costs is the witnesses' `CrimeWitness` reaction. `[S]`

### Moving a vehicle we do not simulate

Unchanged from engine-knowledge §13.6 `[T]`: a dynamic vehicle teleported
every frame with the teleportation facility stays exactly where it is put;
deleting a dynamic vehicle that has had an occupant crashes the game.
New for traffic, all `[I]`: forty teleports a frame were never measured
(the plugin only teleports the ones that moved); a real traffic vehicle
moved by teleport after its driver left it (the owner's side of a theft)
was never tried, nor was `DynamicEntitySystem.DisableEntity` as a way to
retire a proxy.

## 13.33 Police: the prevention system

The prevention system is described in `coop-quests-world.md` §9: a script
system (`PreventionSystem`, `final.reds:138624-143058`) that keeps the
score, the heat stage and the stars, over a native spawn system
(`PreventionSpawnSystem`, `:189163`). What follows is what the co-op rule
needed beyond it.

### How a crime is attributed

Every input checks for **the local player**, by `IsPlayer()` on the
instigator or by taking the local player outright. There is no notion of
"a player":

| Crime                              | Where                                                                                                                                                                                                                      | Attributed by                   |
| ---------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------- |
| damage to a civilian, a cop, a car | the damage system, when a hit lands: `SendDamageRequestToPreventionSystem(hitEvent)` when `hitEvent.attackData.GetInstigator().IsPlayer()` and the damage is above 1.5 % of the target's health (`final.reds:85852-85875`) | the hit's instigator            |
| a kill                             | `NPCPuppet.CheckIfPreventionShouldReact(damageDealers)`: any dealer `IsPlayer()` (`:12644`)                                                                                                                                | the damage dealers              |
| attacking the police               | `ScriptedPuppet` damage handler: `instigator.IsPlayer() && ShouldPreventionSystemReactToDamageDealt(this)` → `CombatStartedRequestToPreventionSystem` (`:21899`)                                                           | the hit's instigator            |
| a witness calls it in              | the AI task `CallPolice.Activate` → `CrimeWitnessRequestToPreventionSystem(game, localPlayer.GetWorldPosition())` (`:483172`)                                                                                              | **nobody: always the local V**  |
| hacking a police car               | `VehicleComponentPS`, with the local `player` (`:96505-96530`)                                                                                                                                                             | the quickhack's own player      |
| a prevention turret acquiring      | `SecurityTurret.OnCurrentTargetAppears` → `CombatStartedRequestToPreventionSystem(game, this)` (`:171422`)                                                                                                                 | **nobody: whatever the target** |
| the police see V                   | `OnSenseVisibilityEvent`: `evt.target.IsPlayer()` and the owner is prevention → `RegisterAsViewerToPreventionSystem` / `UnRegister…` (`:144065-144074`)                                                                    | the seen target                 |
| a car V shot blows up              | `VehicleComponent.OnDeath` → `NotifyVehicleExplosion` when `m_hitByPlayer` (`:91722`)                                                                                                                                      | a flag set by the local V's hit |

What counts as a victim: `ShouldPreventionSystemReactToAttack(target, …)`
(`:141717`): a puppet that is crowd, vendor, civilian or prevention (or
tagged `TriggerPrevention`, and not `DoNotTriggerPrevention`), once per
puppet for a kill (`PuppetPS.IsPreventionNotified`); a vehicle that is
prevention or has passengers and is not destroyed. `IsPrevention()` is the
record's (`IsCharacterPolice`), so **a proxy spawned from a police record is
police on the guest's game too**. `[S]`

Consequences `[I]`:

- A guest's hit on a proxy runs the guest's own damage system with its V
  as instigator: its own prevention system scores it. Nothing to add.
- The host applies that hit to the real NPC with the guest's **puppet** as
  instigator (`Outcomes.reds`): not a player, so the host's V is not
  blamed. Nothing to add.
- The two inputs that name nobody (`CallPolice`, the turret) would blame
  the host's V for what a guest's puppet did. Those are the ones to wrap.
- The stimulus an NPC reacts to keeps its source:
  `ScriptedPuppet.GetStimReactionComponent().GetActiveReactionData()` (or
  `GetDesiredReactionData()`) is an `AIReactionData` whose `stimTarget` is
  the object the stimulus came from (`final.reds:147824-147828`, class
  `AIReactionData`). That is the culprit a witness saw. `[S]`

### The score and the stars

- `ProcessPreventionDamageRequest` (`:140645`) adds to `m_totalCrimeScore`
  by victim and attack type from the district's heat table and raises the
  stage by one when the score passes `HeatThresholdCapacity`
  (`HeatPipeline`, `:140714`). `OnCrimeWitnessRequest`,
  `OnCombatStartedRequest` and `OnVehicleStolenRequest` raise it by one
  when it was zero. `[S]`
- `ChangeHeatStage` (`:140733`) is the one place the stage changes; it
  writes `UI_WantedBar.CurrentWantedLevel`. `GetHeatStageAsInt()`,
  `GetStarState()` (`EStarState`: Default 0, Active 1, Searching 2,
  Blinking 3) and `IsChasingPlayer()` are public. `[S]`
- Nothing reacts while `CanPreventionReactToInput()` is false
  (`:139635`): no player, the system off or locked, a security area reset,
  a scene tier above 1, or V in vehicle combat. `IsMultiplayer()` is one
  of its conditions and is false in tandem. `[S]`
- Forcing a stage: the quest request `SetWantedLevel{m_wantedLevel, …}`
  (`:141996`); standing down: `PreventionForceDeescalateRequest`. `[S]`

### Who the police are hostile to

`ChangeAgentsAttitude` (`:141851`) sets the **group** relation between
`police` (and the registered agent groups) and the local player's attitude
group, persistently. So hostility is per attitude group, and tandem's
puppets, each in a group of its own (`Attitudes.reds`), are not touched by
it. But `Attitudes.reds` copies V's relations onto the puppets every 2 s:
without an exception the host's stars would make the police hostile to
every guest. `[S]` `[I]`

A unit's hostility is not only its group's. Vanilla turns a fighting NPC
hostile to whatever tops its threats (`SetTopThreatToCombatTarget.SetCombatTarget`,
`:456609`, `ChangeAttitudeToHostile` on any target but a player), and
`AIActionHelper.TryChangingAttitudeToHostile` (`:169916`: help an ally,
a hostile stimulus, a hit) turns an aggressive NPC's whole group on a
neutral target's (`SetAttitudeTowardsAgentGroup`). The one guard for the
police is in the combat target check (`:456663`): a prevention NPC drops
the player only when `ShouldReactionBeAgressive` is false, which it is not
for a V that is simply not wanted (`:141620`). `[S]` Units sent after a
puppet took the spawning game's own clean V on and killed it
(police-host-cars, 2026-11-21) `[T]`; which of these paths put V among
their threats was not seen `[I]`.
`GameObject.GetReceivedDamageByPlayerLastTimeStamp()` (`:12472`) is the
engine time of the last player hit in an NPC's damage history, which keeps
only the latest frame's hits. `[S]`

At stage 0 (`OnHeatChanged`, `:140769`) each registered unit drops the
player as a threat, turns neutral to it, goes `Relaxed`, gets the status
effects `PreventionStatusEffect.OnStarDropToZero` and
`BaseStatusEffect.MemoryWipeLevel2Police`, and
`StopPoliceBehaviour()`. That is the recipe for standing a unit down. `[S]`

### 13.170 The prevention system's stars follow its agent registry, not its viewers; what a viewer does (2026-11-28, game 2.50, scripts read)

- The star state follows the agent registry, not the viewers.
  `TryUpdateStarState` (`:141358`, each `PreventionTickRequest`) and
  `UpdateStarState` (`:141478`) ask `PoliceAgentRegistry.IsPoliceInCombatWithPalyer`
  (`:144013`: any registered NPC agent `NPCPuppet.IsInCombatWithTarget` the
  local player): yes keeps the stars `Active` and the last known position
  on V; no starts the grey transition (2.5 s), then `Searching`, and the
  last known position check (`CheckPlayerDistanceToLKP`, 175 m) loses V.
  NPC agents are the units the prevention spawn system spawned on this
  game: another game's officers, proxies here, are none of them. `[S]`
  `[2.5-untested]`
- Viewers (`m_viewers`, `:139631`) are `RegisterAsViewerToPreventionSystem`
  / `UnRegister…` (`:143118`, `:143130`, both doing nothing at heat 0,
  queued requests): a registration sets the last known position to V's;
  the list feeds `m_hasViewers` (the prevention turrets' support,
  `SetAgentsSupport`) and the spawn origins (`GetFindSpawnPointsOriginsData`,
  `:140386`: each viewer within range is one). `UpdateViewers` (`:142326`)
  drops only an undefined or inactive viewer: one never unregistered and
  still in the world stays. `[S]` `[2.5-untested]`

### Spawning

Four script functions are the only callers of the native spawn requests
`[S]`:

| Script (private)                      | Native                                                     |
| ------------------------------------- | ---------------------------------------------------------- |
| `RequestUnitSpawn(record, transform)` | `PreventionSpawnSystem.RequestUnitSpawn` (`:140129`)       |
| `SpawnPoliceVehicle() -> Uint32`      | `RequestChaseVehicle(vehicle, passengers, strategy)`       |
| `SpawnRoadblockade(heatStage)`        | `RequestRoadBlockadeSpawn`                                 |
| `RequestAVSpawnAtPosition(position)`  | `RequestAVSpawnAtLocation` (MaxTac, `Vehicle.max_tac_av*`) |

- On-foot units are placed by the script at points the native system finds
  around given origins: `FindPursuitPointsRangeAsync(origins, radiusMin,
radiusMax, unitCount, characterRecords, navVisCheck, agentSize,
scriptable, functionName)` calls `functionName(spawnPoints: [Vector3],
characterRecords: [TweakDBID], unitCount: Uint32) -> Int32` on the
  scriptable (`TrySpawnPoliceOnFootFallback`, `SpawnFallbackUnits`,
  `:140949-141006`). **The origins are arguments**: units can be asked
  around any point, a remote V's puppet included. `[S]`
- Chase vehicles, roadblocks and the AV search are **placed** around "the
  player" inside the native system (`IsPlayerOnHighway`,
  `GetIntersectionInFrontOfPlayerPos`, the strategies
  `DriveTowardsPlayer`…). `[S]` `[I]` What a chase car then **does** is an
  AI command with any target ("Police cars and the AV for someone else").
- Every finished request comes back as
  `PreventionSpawnSystem.SpawnRequestFinished(result)` →
  `PreventionUnitSpawnedRequest` → `PreventionSystem.OnPreventionUnitSpawnedRequest`
  (`:189272`, `:140183`), which looks the ticket up in its registry and
  drops a result it has no ticket for. `SpawnRequestResult{requestID,
policeStrategy, vehicleType, spawnedObjects, success}`. `[S]`
- Records named in the scripts: `Character.prevention_unit_tier1`,
  `_tier2`, `_tier3` (`:138797`, the fallback's failsafe), the MaxTac
  squads `Character.maxtac_av_*` (`:317672`). The pools the game really
  draws from are per district and stage in TweakDB
  (`PreventionHeatData.UnitRecordsPool`, weighted
  `PreventionUnitPoolData` entries; the district's preset is
  `PreventionSystem.m_preventionPreset`, `PreventionData.NCPD` by
  default, `:141848`). `[S]`
- **The three tier records are not in 2.50's TweakDB**: their ids
  (CRC32 of the name and its length) are nowhere in `r6/cache/tweakdb_ep1.bin`
  (2026-11-21), where `Character.Judy`, `Character.Panam` and
  `PreventionData.NCPD` are. `RequestUnitSpawn` with one comes back
  `success = false` some 50 ms later, every time (`police-host`,
  2026-11-21). `Police.reds` draws from the district's pool instead.
  [2.5-verified]

### Police cars and the AV for someone else

Read on 2026-11-21 for `Police.reds`'s cars and AV for a remote V; none of
it has run in game. [2.5-untested]

- `RequestChaseVehicle(vehicle, passengers, strategy)` (`:189170`) spawns
  a car with its crew seated; the prevention system picks the car by
  weight from the level's `PreventionHeatData.VehicleRecordPool`
  (`GetVehicleRecordFromPool`, `:139139`), the crew from the car's
  `Vehicle_Record.PreventionPassengers`, between its
  `Min/MaxVehiclePassengersCount` (`:139301`, `SpawnPoliceVehicle`
  `:141278-141356`). The strategy request carries only ranges
  (`BaseStrategyRequest{distanceRange, minDirectDistance}` and an
  `angleRange` for some, `:199187-199280`), made from the level's
  `PreventionHeatTable.StrategyN()` (`CreateStrategyRequest`, `:141228`).
  `[S]`
- **Strategies are only available while asked for**: the spawn system
  checks the ones given to `SetStrategyPreCheckRequests` (`IsStrategyAvailable`,
  `GetRandomAvailableStrategy`), and the prevention system gives them only
  while V is chased and clears them otherwise (`UpdateStrategyPreCheckRequests`,
  `:141167`). `[S]` That a car spawns for a script that sets them itself
  while V is not chased is `[I]`.
- The car's behaviour is a vehicle AI command sent as
  `AICommandEvent{command}` to the car and kept as
  `AIVehicleAgent.SetInitCmd` (`:160847`). The police's own chase:
  `AIVehicleChaseCommand{target, distanceMin 3, distanceMax 10,
forcedStartSpeed}` with the local V as target (`ChasePlayer`, `:142449`);
  the dynamic spawn system's chase cars add `ignoreChaseVehiclesLimit` and
  `boostDrivingStats` (`DynamicSpawnSystem.SpawnCallback`, `:189617-189633`).
  `target` is any `GameObject`. Standing a car down: the spawn system's
  `InterruptAllActionAndCommands(car)` and an `AIVehiclePanicCommand`
  (`StartVehicleDeescalationBehavior`, `:142670`, sent by `execInstructionSafe`, `:142654`); taking it away,
  `RequestDespawnVehicleAndPassengers` (`:193565`). No
  `AINPCCommandEvent` in 2.50's scripts. `[S]`
- A crew gets out near its target by `AITargetInUnmountingRangeCond`
  (`:163458-163488`): the spawn system's unmounting range for the player,
  **15 m from any other target**. `[S]`
- `NavGenAgentSize` is `Human 0, Vehicle 1` in the RTTI (RED4ext.SDK's
  generated `NavGenAgentSize.hpp`); the scripts declare `Human` alone. `[R]`
- The AV: `RequestAVSpawnAtLocation(record, location)` (`:189220`); the
  prevention system's first wave is `Vehicle.max_tac_av1/2/3`, the second
  `Vehicle.max_tac_av_2nd_wave*`, one AV at a time, at five stars only
  (`CanRequestAVSpawn`, `RequestAVSpawnAtPosition`, `:140016`, `:141117`).
  `RequestAVSpawnAtPosition` also stops the local V's car
  (`PreventionSystemHackerLoop.ForceCarToStop`). `[S]`
- From a study of another co-op mod (NightCoop, on 2.31, facts only): its
  host gives a wanted guest chase cars at points found with agent size
  "vehicle", skipping the points inside the guest's camera view, crewed,
  each given an `AIVehicleChaseCommand` on the guest's body (`target`,
  `distanceMin`, `distanceMax`, `forcedStartSpeed`,
  `ignoreChaseVehiclesLimit`, `boostDrivingStats`) as an event and as its
  init command; at five stars one AV per guest by
  `RequestAVSpawnAtLocation` near the guest's body; units on foot when no
  car can be placed. It also reports that a unit spawned off the spawning
  game's screen may not see a remote V: its sensor stays where it spawned,
  its skeleton not being updated off screen. [2.5-untested]

### 13.102 The strategy pre-check needs all seven strategies (2026-11-21, game 2.50, exe read)

`SetStrategyPreCheckRequests` (`0x1408fcf28`, then `0x1408fd010`) stores
each request in a fixed slot by strategy, (strategy − 1) × 0x1d8 from +0x2d8
of the checker at system+0x40, gives it a callback (`0x1408fd118`) and turns
the checker on (+0xfd8 = 1). Its timed updater (`0x14044dc98`) queues all
seven slots, set or not, and the job (`0x14044e0a4`, hash 1848187983) reads
the strategy byte at req+0 and calls the slot's callback (req+0x28, its
implementation at req+0xa8) through a thunk (`0x14044efec`, hashes
1034173256 and 1856516452: `mov rax,[rcx+0x80]; jmp [rax]`). A slot never
set has no callback: a null call at `Cyberpunk2077.exe+0x44eff3`. `ClearStrategyPreCheckRequests`
(`0x1408fdea8`) leaves the slots filled, so the crash needs slots vanilla
has not filled yet (a fresh load, our V never chased). Vanilla always sets
all seven (`UpdateStrategyPreCheckRequests`, final.reds :141167); a set of
three (strategies 1, 5, 7) crashed a job thread 30 ms later (`police-host`,
2026-11-21). `Police.reds` now asks all seven. [broken-on-2.5]

### 13.156 Traffic lights: the native crossing tells each light its colour (2026-11-22, game 2.50, scripts read)

A traffic light is a placed device entity, `TrafficLight` (a `Device`;
pedestrian lights `CrossingLight`, its subclass), with the same static
`EntityID` in every game. Its phase is not the script's: the native
`TrafficLightListenerComponent` (RTTI `worldTrafficLightListenerComponent`,
0xb8, no script surface) queues `TrafficLightChangeEvent{lightColor}`
(`worldTrafficLightColor`: GREEN 0, RED 1, YELLOW 2, INVALID 3) on the
light, and `TrafficLight.OnTrafficLightChangeEvent` (final.reds :280206)
turns its lamps: off, then for YELLOW `CommenceLightChangeSequence` from the
colour it had (to red: yellow; to green: red and yellow), else the colour
(`CompleteLightChangeSequence`), kept in `m_lightState`. The NPCs' crossing
(`CrosswalkEvent`) and the traffic system's lanes read the native phase, not
the device; no seed or clock of the phase is exposed, so two games' crossings
run apart. A light given a colour by script the same way shows it until the
next event. `Lights.reds` (traffic.md, "Traffic lights"). [2.5-untested]

The walk markings painted on a crossing are a third kind, `TrafficZebra`
(a `TrafficLight`, controller `TrafficZebraController`, display name
"Gameplay-Devices-DisplayNames-Zebra"; final.reds :508381): it **overrides**
`OnTrafficLightChangeEvent` without calling the light's, keeps the colour in
`m_lightState` and shows it as its mesh appearance, `default` for GREEN and
`stop` for any other (`SetMeshAppearance`). A wrap of the light's handler
never sees a zebra. [2.5-static]

## 13.158 The crowd's spawners: managers, parked cars, the quest's switch (2026-11-23, game 2.50, exe read)

All read in the exe, nothing run. The community system's crowd is the
object at `gameCommunitySystem +0xD0` (`ChangeDensityModifier`, hash
509682613, writes its `+0x720`); its vtable (`0x14307E008`, read live) has the
request functions at `+0x18` and `+0x20`. [2.5-verified]

- **Crowd managers** at `+0x640`, inline, their count (u32) at `+0x650`
  (room for two). A manager's update (`0x140430858`) runs only while its
  byte `+0x248` and the config variable `Crowd/Enabled` (`0x143917610`) are
  set; it spawns up to its target (`+0x1D0`) less its count (`+0x1D4`),
  capped by `Crowd/SpawnLimit` (100, `0x140430E40`). Its enable
  (`0x140FA35F0`, hash 2088899922) zeroes its counters when turned off.
  [2.5-static]
- **The parking-space spawner** at `+0x670` (`0x1407D3D68`, called per
  parking space as it streams in): only while its byte `+0x9C` is set, for
  a space not already in its list (`+0x48`), outside the null areas
  (`0x1407D3F28`), with fewer than 50 cars, it rolls the crowd's parked
  probability times `Crowd/BaseParkedCarProbability` (`0x143C0DC70`) and
  spawns one. So a parked crowd car is rolled when its space streams in:
  one removed is rolled again on the next arrival. [2.5-static]
- **The quest's switch** (`questCrowdManagerNodeType_ControlCrowd`,
  `questControlCrowdAction` Disable/Enable, `distantCrowdOnly`): a request
  list on the crowd. Disable (`0x1421DBEC0`, hash 3834778093, `(crowd, key,
distantOnly)`) and enable (`0x142BD257C`, hash 2891845843, `(crowd, key)`)
  queue under the lock `+0x6F8` into `+0x6D8`; the community update
  (`0x140DC9E00`, hash 1426265232) moves them to the active keys (`+0x6C8`,
  count `+0x6D4`). From none to some: `0x1421DBF40` turns the distant crowd
  off (`+0x660` byte `+0x15`) and, unless every key is distant-only, deletes
  every parked car's stub (`0x14193936C` → DeleteStub: in sight too), clears
  `+0x9C`, turns every manager off and tells the traffic object (`+0x6A8`,
  virtual `+0x40`, "disable crowd"). From some to none: the enable
  (`0x142BD26CC`, hash 2843676965) sets every manager's `+0x248`, `+0x9C`
  and the distant crowd's `+0x15`. The active keys are written into the
  save (`gameCommunitySystem` slot 41, `0x140A5C5BC`, reads them back and
  disables again). [2.5-static]
- `Crowd/EnablePedestrians` and `Crowd/EnableVehicles` exist as config
  variables (`0x143917620`, `0x143917658`) and nothing in the exe reads them.
  [2.5-static]
- **tandem** (`engine/crowd.cpp`, feature `crowd spawners`): the game that
  does not run its street (deep inside a cover, `regions.md` §6) holds its
  managers' spawn (a hook on `0x140430E40`; a manager switched off by its
  `+0x248` keeps agents its walk writes through after their bodies are
  freed: a crash, §13.192) and clears the parked spawner's `+0x9C` every
  frame while so (a quest's enable may set it again), and calls the enable
  when it runs its street again unless a quest holds the crowd off. Not the
  request list: it deletes parked cars in sight and goes into the save.
  [unverified]
- **Game 2.51** (exe read 2026-12-09): every offset above unchanged (the
  crowd at `+0xD0` read by `ChangeDensityModifier` `0x142772850`; managers
  `+0x640`/`+0x650`, `+0x248`, parked `+0x670`/`+0x9C`, distant `+0x660`
  `+0x15`, requests `+0x6D8` under `+0x6F8`, active count `+0x6D4`). The
  enable (2843676965) is `0x142799C50` (0x58 bytes, the same writes); the
  community update (1426265232) `0x142799980` reads the count at +0x9D; the
  disable and enable requests `0x1427995E0`, `0x142799710`, slots +0x18 and
  +0x20 of the crowd's vtable `0x144840F28`; the request list's turn-off
  `0x142799B50`. A manager's spawn (3508214325) `0x1427B8D50`, still
  called only by its update (2024542248, `0x1427B8440`). [2.51-offline]

## 13.560 A crowd car whose look is a family's first: drawn as any of the family (2026-12-27, two screens of one street, 2.51's appearance files read with `tools/archive`)

- **Families**: in a vehicle's `.app`, `poor_02` to `poor_05` have
  `parentAppearance` `poor_01`; each look's compiled components are whole
  and paint their meshes on their own (`body_01`'s `meshAppearance`:
  `poor_01`, `poor_02`…). 145 such first looks, 422 variants; 18 % of 6588
  lane cars announced in a night had one. [2.51-offline]
- **On the game whose crowd spawned it** the body wears any of the family,
  while `GetCurrentAppearanceName` answers the first. Five cars of one street in
  two minutes had another paint on the partner's game, and all five were
  said by a first look; the cars said by a variant matched. The partner's copy (a dynamic entity spawned
  by the name) is the one drawn as named: a van said `poor_01` (body
  `poor_01`, red) was red there and cream, `poor_02`'s, at its owner's; a
  Thrax said `poor_01` was blue at its owner's, as one said `poor_02`
  was on both. [seen on both screens; which code picks the variant: not read]
- **The way to know it**: the painted mesh's `meshAppearance`
  (Codeware's field) of the body, against the family's. [unverified: not
  read in game yet]

## 13.561 A car joins the traffic in one frame out of the camera's sight, by driving in it (2026-12-27, the wire records of 165 hand-overs, lane-join run in game)

- `AIVehicleJoinTrafficCommand` on a car 13 m before our V, in its sight, on a
  lane of the raised road: it drives off, first moved 0.7 to 0.9 s later, 64
  to 96 m gone in 8 s, no frame over 2 mm past its own speed; `useKinematic` on
  or off alike (two each). [2.51-tested]
- Of 165 cars handed over with a driver, 82 were put on along their lane in one frame
  (0.03 to 0.15 s between two states), 0.1 to 1.3 s after in most: 4.85 m ahead
  in most, 1.5 to 7 in all; 56 of 83 on the move, 26 of 82 standing. That frame's
  velocity reads the jump over the frame, 150 m/s and more. [2.51-tested]
- None of the 82 was within 45 degrees of where our V faced, none nearer than 20 m;
  of those in that angle or that near, none was put on. The condition is the
  camera's sight by all signs (`AIbehaviorInstantJoinTrafficConditionDefinition` is
  a class of its own). [inferred, not read]

## 13.217 A crowd car's riders: spawned with its full appearance, kept detached while far (2026-12-05, game 2.50, exe read, live reads)

- **Each crowd car has a `gameSimpleOccupantSlotSpawner`** (an
  `entIComponent`, size 0x158, vtable `0x14307E608`). Its handlers:
  `gameSpawnOccupantsEvent` (`0x1408168C8`, hash 3780124944: rolls the
  occupants once, `0x140816D70`: each a seat, a character record and an
  appearance at `+0x78 + 0x20·i`, their count `+0x118`; `+0x14C` set),
  `entAppearanceStatusEvent` (`0x1407D933C`, hash 3542819803: status 2
  `Appearance` sets `+0x14E`, `None`/`Proxy` clear it; enum
  `entAppearanceStatus { None, Proxy, Appearance }`) and
  `vehicleStartedMountingEvent` (`0x14128C1F0`). The gate (`0x140816D3C`,
  hash 3669497595) spawns when `+0x151` (an occupant the community system
  holds important) or `+0x14E` and (not `+0x14F`, or the handler's byte
  `+0x38`); `+0x14F` is "farther than 17.3 m from the camera" (squared
  300.0 at `0x1437BA2B8`, `0x1408167A4`). The spawn (`0x1407D939C`, hash
  3339523767; `+0x14D` set by `0x1407D97C0`) asks the dynamic spawner
  (callback `SpawnerCallback_OccupantSlotSpawner`) for every occupant into
  its spawn set `+0x120`. The community system's handler (crowd `+0x678`,
  its spawners at `+0x0`, count `+0xC`, camera point `+0x14`) walks them 8
  at a time (`0x1408166C8`, job `CommunitySystem/CrowdVehicleOccupantsHandler/UpdateBucket`).
  [2.5-static]
- **Live** (instance a, 2026-12-05, `tools/re/run` over `live.py`): the
  handler's `+0x38` set; of 20 crowd cars 2 had spawned riders (`+0x14D`,
  `+0x14E`), the rest held rolled occupants unspawned; cars 34 to 178 m
  from V had none spawned (`+0x14E` clear: proxies). A car that spawned
  its riders and turned proxy kept them mounted, their bodies **detached**
  (entity status `+0x156` 2, not 4), and so did one in full appearance (two
  riders, status 2). [2.5-verified]
- **So** a crowd car's riders are in the world only near the camera of the
  game that runs the car; farther, its seats still name them (the mounting
  facility) while `FindEntityByID` and `GetNPCsAroundObject` do not find
  them: nobody sees them, and their owner cannot share them. proof-seated
  (2026-12-05, both Vs 3 m apart): every car whose owner's seats named a
  rider its copy lacked had a rider the owner's own search did not find
  (`npcs: N seated in our shared vehicles` counted 3 while the street list
  counted 7 seats taken within 130 m); each found later as its car came
  within about 17 m (`npcs: 1101 sits in … 16777854`, seated on the copy
  3 s on). `street list` says them apart (`detached N seats N`). A car
  near a partner far from its owner's camera has no rider on either game:
  spawning them for the partner would take the spawn above (`0x1407D939C`)
  and keeping its bodies attached, a lever not found. [2.5-verified]

## 13.221 Why a crowd car's riders exist only near its game's camera and V; the population system's forced places (2026-12-06, game 2.50, exe read, live reads)

- **The full appearance is the camera's alone.** The entity visual
  controller system (`worldRuntimeSystemEntityVisualController`, its update
  `0x140284D64` from one camera: `0x1402A6A4C`) gives each entity with a
  proxy appearance (`entVisualControllerComponent` +0x88 bit 1) its mode:
  full when the squared distance from the camera times a field-of-view
  factor is under a global 16.0 (`0x143C02760`, set at run time; per entity
  `0x14028677C`), proxy beyond (about 17 m). `0x140286390` (hash 283909870)
  applies it to the component (+0xF1 the mode, +0xF4 a minimum LOD, +0xF5
  bit 0 forces the full appearance) and queues the
  `entAppearanceStatusEvent` that the occupant spawner reads (§13.217). The
  handler's camera gate (`+0x14F`) is skipped while the crowd handler's
  `+0x38` is set (both live games, V on foot). [2.5-static]
- **The riders are population entities.** The spawn (`0x1407D939C`) asks
  the entity stub system (`gameEntityStubSystem`) for each rider; the
  population system (`gamePopulationSystem`, 0x20D0) attaches or pools each
  entity at its update (`0x1403C2E0C`, hash 770118628): in range of the
  sphere its kind picks (`0x1403C3B84`: +0x390, +0x720, +0xE40… around V,
  rebuilt by the reference update `0x1409B6664`, hash 4031648472; its own
  range 200 m, `+0x1CCC`, detach past `+0x1CD0` 60² m), **or within one of
  its forced places** (`0x1403C3BDC`, hash 3607762575: an entity whose
  `+0x4D & 0xF` is 0 or 1 within a place's x, y and radius). [2.5-static]
- **The forced places**: `gamePopulationSystem +0x1C80`, 12 bytes each (x,
  y, radius), six at most, the count at `+0x1CC8`; the reference update
  clears them, appends the GPS system's route points (`gamegpsIGPSSystem`
  slot +0x1D8, index 0 radius 20, 1 and 2 radius 25) then the active
  areas' (a map at `+0x1CE0` the world fills at attach, keys `+0x1D10`),
  each through `0x1421DA910` (hash 1282348787: false when full).
  [2.5-static] Live (instance c, 2026-12-06): one place, the GPS's
  (3379.8, -356.4, radius 20). [2.5-verified]
- **Live** (instance c, V standing): a crowd car 50 m from V in its full
  appearance (`+0x14E` set, its visual controller's mode 2) had spawned
  its rider, whose body was detached (status 2): spawned near the camera
  and pooled once away from V. The population system's reference was V's
  place (`+0x152C`). [2.5-verified]
- **So** a rider near a partner far from its owner's V needs both: the
  spawner's own spawn, and the partner's place among the forced places.
  tandem appends each other V's place (radius 25 m) after each reference
  update and asks the spawn of the cars of ours within 20 m of another V
  (`engine/riders.cpp`, feature `partner riders`; `traffic.md`,
  "Occupants"). [2.5-untested] Not enough: the riders are kind 2, which
  the forced places do not hold (§13.231). [2.5-verified] The places' read
  now counts a kind 2 within ours (an assembly thunk, §13.231).
  [2.5-untested]

## 13.231 A crowd car's riders are population kind 2: pooled out of the camera's sight, never held by a forced place (2026-12-06, game 2.50, exe read, live reads)

- **The records**: `gamePopulationSystem +0xF8`, a hash map (entity id →
  record; nodes of 0x60, the record at node +0x10): +0x20 the entity's
  handle while attached (null when out of the world), +0x40 x, y, z,
  `+0x4C & 7` a state, `(+0x4C >> 3) & 3` a sphere class, `+0x4D & 0xF`
  the kind, +0x4E flags. The pooling update (`0x1403C2E0C`) weighs the ids
  of the set at +0x128 (about 400 of 3900 records). [2.5-static]
- **In range** (its kind's sphere, §13.221; a forced place, kinds 0 and 1
  only; or the id at sphere +0x380) the update files an entity: seen by
  the camera within 50 m (`0x140B54A54`) in a first list (+0x180), seen
  (`0x14029A208`) or in a forced place in +0x190, else in +0x1A0. A kind 2
  entity of +0x1A0 already in the pool (+0x1D8: detached bodies kept,
  count +0x374, at most +0x378 = 50) stays there (`0x140537D4C` stops at
  its pool lookup); from +0x180 or +0x190 the pool's body is attached
  (`0x1405398F8`, within the attached budget +0x36C of +0x370: 99 of 400
  live). The forced places' read is also asked by the spawn requests'
  priority (`0x1404F75B4`) and their cancelling (`0x1404F8394`: a state 2
  entity in a place is not cancelled). [2.5-static]
- **Live** (instance a, V standing, 2026-12-06, `tools/re/run`): crowd
  cars kind 3 (+0x4D 0x23, +0x4E 0x0C); the riders at a car that spawned
  them kind 2 (+0x4D 0x12, state 2, +0x4E 0x05; every kind 2 record seen
  was a rider). Riders 34 to 60 m from V (sphere +0x390, 85 m), in the
  update's set, never attached while their car was (entity status 4); four
  riders among the pool's 50 (priority 0.82, 0.83); two riders of another
  car had no entity at all. [2.5-verified]
- **So** a rider the camera does not see is in no game's world, near V or
  not; the partner's forced place (§13.221) held none: pair-partner-riders
  (2026-12-06 04:35), 7 riders spawned near the partner, every one
  detached. [2.5-verified]
- **The read cannot take a C++ detour**: its caller in the pooling update
  passes the record in `rdx` (`0x1403C2F6B`), calls the read
  (`0x1403C2F71`), then the kind's sub-list getter `0x1403C3B84`
  (`test byte [rdx+0x4D], 0xF`) without reloading `rdx`: the compiler knew
  the leaf read (it writes only `rax`, `rcx`, `r8`, `xmm0`-`xmm2`) keeps it.
  tandem's detour (main aca82bc4, PR #552: the engine's read, then a kind 2
  entity within one of ours) clobbered `rdx` (6, the places' maximum): every
  game crashed reading `0x53` at `0x1403C3B84` on a job thread while a save
  loaded or soon after (instances a and c, 2026-12-06 05:45, 05:49, 05:52;
  three minidumps, the same registers, no tandem frame on the stack).
  Reverted; a hook there needs a thunk keeping every register the read
  keeps (`rdx`, `r9`-`r11`, `xmm3`-`xmm5`), and so does any hook on a leaf
  function whose callers are all in the exe. [2.5-verified] the dumps
- **The read's callers** (exe scan: seven `call rel32`, no other reference,
  no 64-bit or RVA pointer to it): the pooling update (+0x165; keeps `rdx`,
  `rsi`), two spawn priorities (`0x1404F75B4` +0x55 keeps `r10`, `r11`;
  `0x1404F7638` +0x8B keeps `r11`), a spawn request's class (`0x1404F7D80`
  +0x34D, keeps `rdx`; 3 in place), the cancelling (`0x1404F8394` +0x1E and
  +0x40, keeps `r9`), and a cold part (`0x14248BC2A`) of the pool's lookup
  `0x140537D4C` (hash 2217678090, its `jb` at +0x83; keeps `rdx`; in
  place, the body leaves the pool). Each passes the population system in
  `rcx`, the record in `rdx`. [2.5-verified] the exe's bytes, checked
  at each start
- **The thunk** (`plugin/src/engine/riders_thunk.hpp`, assembly; the
  hook's 5-byte `jmp` takes exactly `mov al, [rdx+0x4D]; and al, 0xF`):
  it runs those two, and any kind but 2 jumps to the read + 5 (`cmp al,
1`) with every register as the read had it there; kind 2 (the engine's
  answer false, writing only `al` and the flags) saves `rax`, `rcx`, `r8`,
  `xmm0`-`xmm2` in a 0x48-byte frame (unwind data), answers `al` = 1 when
  the record's x, y lies within a forced place from our first
  (`tandem_riders_first`, set by the reference update's hook) to the count
  (at most 6), and gives every register back but `al`. Startup checks: the
  read whole, the seven calls with what takes their answer, and after the
  hook `E9` at +0 and the bytes from +5 unchanged; any difference: feature
  off. `tests/riders_thunk_test.cpp` runs it against the read's own bytes
  with every register and xmm set (20 000 random cases): identical for
  every kind but 2, identical but `al` for kind 2. [2.5-verified] the test;
  in game [2.5-untested]

- **A rider at its sphere's edge churns** (the pooling update read whole,
  2026-12-07): in range is our places' read, or the kind's sphere
  (`0x1403C3B84`, hash 1268195789: kind 2 takes `+0x720` when
  `+0x4C & 0x18` is 0x10, else `+0x390`; its test `0x1403C3C48`, hash
  2392069372: x, y, z, radius, `<=`, another shape when its byte `+0x384`
  is set), or the sphere's id (`+0x380`). Out of range and attached, past
  `+0x1CD0` (60², 3D from the reference `+0x152C`) and not kept by
  `0x1403C3CB0` (needs `+0x4E & 8`; riders have 0x05), it is detached at
  once; in range and seen (`0x14029A208`) it is attached from the pool. No
  margin between the two: pair-glass (2026-12-07 13:31, V standing), the
  driver of a car standing 84.7 m from V (its seat about 85.2 m) attached 9
  times in 4.7 s, its stance reset each time, its copy on the partner's game
  leaving its seat. [2.5-static] the code; the cause from the log's
  distances. tandem's thunk now answers in range for an attached rider
  (`+0x20` set) within its sphere's radius + 10 m, or within one of our
  places' + 10 m, while we have a place (`traffic::RiderReach`).
  [2.5-untested]
- **Game 2.51 inlined the read** (exe read 2026-12-09): hashes 3607762575
  (the read), 1282348787 (the append) and 1268195789 (the sphere getter)
  are gone from the address list; nothing reads `+0x1C80`/`+0x1CC8` but
  inline copies, each with its own registers, each a kind test, a walk of
  the places, then "in place" or "not in place" code (offsets from the
  function; population, record; byte-scan hits of each walk's count read:
  `0x142782E23`, `0x14278A1B2`, `0x142783AFC`, `0x142783E29`, `0x1427873CC`):

  | Caller                                                                 | Kind test                                                 | Walk, in, not in                                     | Registers |
  | ---------------------------------------------------------------------- | --------------------------------------------------------- | ---------------------------------------------------- | --------- |
  | spawn priority 4174257692 `0x142782D80`                                | +0x9D `cmp bl, 2; jae`                                    | +0xA2, +0x158, +0xF4                                 | r11, r10  |
  | spawn priority 3528596192 `0x142789F20`                                | +0x1AE `cmp r10b, 2; jb` (walk)                           | +0x292, +0x32F, +0x1B8                               | rsi, rbx  |
  | request class 326636206 `0x1427831B0`                                  | +0x940 `movzx eax, [r8+0x4D]; and al, 0xF; cmp al, 1; ja` | +0x94B, +0x9C5 (class 3), +0x9A6                     | r15, r8   |
  | pool's lookup 2217678090 `0x142783CC0`                                 | +0x15E, the same                                          | +0x169, +0x2E7 (out of the pool), +0x1C8             | rsi, r8   |
  | pooling update 770118628 `0x142786F20`                                 | +0x391 `cmp r9b, 2; jb` (walk)                            | +0x4AB, +0x553 (`+0x508` = 1), +0x39B                | r14, r11  |
  | cancelling's test 3044219385 `0x142782B20` (a leaf; state `+0x4C & 7`) | 2: +0xB7, 3: +0x40, `movzx eax, [rdx+0x4D]; and al, 0xF`  | in place: keep (+0x127, false), else cancel (+0x124) | rcx, rdx  |

  Kinds 0 and 1 only, as on 2.50. The append is inlined into the
  reference update (4031648472, `0x142781D50`): the count cleared at
  +0x7DB, then each place: the count (at most 6) raised, x, y, radius
  written at `+0x1C74` + 12 × the new count. The kind 2 sphere is chosen
  inline (`+0x720` when `+0x4C & 0x18` is 0x10, else `+0x390`, as on 2.50);
  the sphere test (2392069372, `0x142793F30`) now jumps on its shape byte
  `+0x384` to the same sphere code (+0x7E). The occupant spawner's spawn
  (3339523767, `0x14273ECB0`) guards `+0x14D` at +0x06, `+0x118`, `+0x150` at
  +0x16; its appearance handler (3542819803, `0x14273E3D0`) sets `+0x14E`
  at +0x1B and, `+0x14C` set (+0x98), jumps to the spawn; sizes unchanged.
  [2.51-offline]

- **tandem on 2.51** (`riders.cpp`, `riders_thunk.hpp`): each copy's kind
  test is hooked (Detours' 5-byte jump; it takes 5, 10 or 6 bytes, whole
  instructions) to a thunk of its own that runs what the jump took; any
  kind but 2 goes on where the copy's own test sends it, every register
  and flag as that test leaves them; kind 2 asks one shared test (the
  population and the record pushed; the 2.50 thunk's rule: our places, an
  attached rider a margin farther and within its sphere) and goes to the
  copy's "in place" or "not in place" code with every register as it came.
  The reference update's hook appends our places itself as the engine
  does (the place written, then the count). Checks at load: each copy's code
  from its kind test through its walk and its branches out by digest, the
  update's start, clear and append, the sphere test, the spawner's guards
  and gate; after each hook, `E9` at the copy and the 16 bytes after what
  it took unchanged. `tests/riders_thunk_test.cpp` runs every copy's thunk
  (21 000 random cases, every register and xmm set). Not run in game: the
  per-copy thunks have no unwind data (a stack walk inside one goes wrong
  past it; the shared test has its own). It replaces the switch that kept
  the feature off (`kInlinedOn251`, commit d726f89f). [2.51-offline]

## 13.34 Traffic and police: open questions (need the game)

1. Does `ChangeDensityModifier(0.0)` remove the crowd's **parked** cars,
   and how fast do already spawned traffic cars leave? (Measured: density
   0 does not stop the traffic, `traffic.md`; the spawners' own bytes,
   §13.158.)
2. Do `PreventionSpawnSystem.RequestDespawnVehicleAndPassengers` or
   `ReactionSystem.MarkDespawnCandidate` take a traffic car away?
3. Cost of teleporting 30–40 vehicles a frame; wheels and suspension of a
   teleported proxy (they were not checked for player car copies either).
4. Does a proxy whose health is set to zero explode with the same timing
   on every game, and does the explosion's own attack hurt the local V
   only (it should: the target's game decides)?
5. A real traffic vehicle whose NPC driver was unmounted by script and
   which is then teleported every frame (the owner's side of a theft): does
   the traffic system let go of it?
6. Does a unit spawned by `RequestUnitSpawn` whose ticket the script
   registry does not know behave (it is not registered as a police agent:
   no `StartPoliceBehaviour`), and does it chase a puppet it was made
   hostile to? Another co-op mod reports units spawned off the
   spawning game's screen not seeing a remote V (the sensor stays where it
   spawned, the skeleton not being updated off screen, §13.33 "Police cars
   and the AV"): `Police.reds` injects the puppet as a threat into every
   unit it spawns, which needs no sight; whether they keep it is the test.
7. Does `AIReactionData.stimTarget` name the puppet when the stimulus was
   broadcast from it (`Stealth.reds` broadcasts a guest's noise from its
   puppet)?
8. Do a guest's hits on police proxies raise its own heat (the proxies'
   `IsPrevention()` and `IsCrowd()` on a dynamic entity)?
9. Does `RequestChaseVehicle` spawn a car when the script set the strategy
   pre-checks itself while the local V is not chased (§13.33 "Police cars
   and the AV")? Does the result list the crew with the car?
10. Does a fresh chase car teleported once to a point found with
    `NavGenAgentSize` 1 (with its crew seated) drive on from there, and
    does its `AIVehicleChaseCommand` on a puppet bring it to the puppet,
    its crew out within 15 m?
11. Does `RequestAVSpawnAtLocation` land the AV at a navmesh point 15–40 m
    from a puppet, and do its MaxTac come back as passengers or in the
    spawn result?
