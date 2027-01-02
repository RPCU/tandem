# Devices and world objects

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

### 13.30 Devices and world objects (2026-11-19, 2.50 scripts and RTTI dump read, not run)

What tandem's device sync (`docs/architecture/devices.md`,
`scripts/tandem/Devices.reds`) relies on. Read offline on 2026-11-19 from
the 2.50 scripts (`~/.cache/tandem/ref/gamescripts/vanilla/final.reds`, line
numbers below) and the live RTTI dump taken earlier (`.cache/re/rtti.json`);
**nothing here has run in game yet**.

Tags, as in `engine-knowledge.md`: [2.5-untested] = read from the 2.50
game's own scripts, not yet run in game; [2.5-static] = read from the 2.50
RTTI dump (types, fields, sizes); _(inferred)_ = our reading, to confirm.

#### Identity

- `gamePersistentID` is `{entityHash: Uint64 @0, componentName: CName @8}`,
  16 bytes; `entEntityID` is `{hash: Uint64}`. [2.5-static]
- A device's state object is addressed by
  `CreatePersistentID(entityID, n"controller")` (97178; devices and
  vehicles both use the component name `controller`, 90512, 154251, 154667, 217233) plus the state's class name:
  `GamePersistencySystem.GetConstAccessToPSObject(id, className)`,
  `QueuePSEvent(id, className, evt)`, `QueuePSDeviceEvent(action)`
  (27524–27530). [2.5-untested]
- A placed entity's id is a function of the world file, not of the run:
  - scripts turn a node reference into an id with no lookup:
    `Cast<EntityID>(ResolveNodeRefWithEntityID(nodeRef, GetMyEntityID()))`
    (124862), and `CreatePersistentID(Cast<EntityID>(globalRef), …)` (292053);
  - states that are saved hold ids of other placed entities:
    `LiftControllerPS.floorIDs: array:entEntityID`, `floorPSIDs:
array:gamePersistentID`, `DoorControllerPS.openingTokens: [EntityID]`,
    all `persistent`: a save would not load on another machine otherwise.
    [2.5-static]
  - `PersistentID.IsStatic` / `IsDynamic` (26207–26209) tell placed from
    spawned.
  - _(inferred)_ so `(entityHash, class name)` names the same device in
    every game. **To verify in game**: `tools/game.sh cmd device near door`
    on two machines at the same spot prints the same id (the first thing the
    `devices-door` scenario shows: the mock player's log carries the id the
    game sent).
- Spawned devices (dynamic ids) are not the same in two games: left out
  (`TandemDevices.Follows`).

#### Where a device's state lives

- `gamePersistentState` → `gameComponentPS` → `gameDeviceComponentPS`
  (native; `markAsQuest`, `isScanned`, `exposeQuickHacks`…) →
  `SharedGameplayPS` (`m_deviceState: EDeviceStatus`, 28928) →
  `ScriptableDeviceComponentPS` (29183) → one `…ControllerPS` per kind.
  `persistent` fields are what a save stores. [2.5-untested]
- `EDeviceStatus` {DISABLED −2, UNPOWERED −1, OFF 0, ON 1, INVALID 2}
  (10473); `EDeviceDurabilityState` {NOMINAL 0, MALFUNCTIONING 1, BROKEN 2,
  DESTROYED 3} (10487); `ESecuritySystemState` {UNINITIALIZED 0, SAFE 1,
  ALERTED 2, COMBAT 3} (10407).
- What tandem reads (all public, const):

  <!-- prettier-ignore -->
  | Class | Read with | Saved fields behind it |
  | --- | --- | --- |
  | `ScriptableDeviceComponentPS` | `GetDeviceState()`, `GetDurabilityState()` (29507), `WasQuickHacked()` (30743), `IsQuickHacksExposed()` (28555), `IsGlitching()` (29665) | `m_deviceState`, `m_durabilityState`, … |
  | `DoorControllerPS` (134529) | `IsOpen()`, `IsLocked()`, `IsSealed()` (134587–134607) | `isOpened @728`, `isLocked @729`, `isSealed @730` |
  | `LiftControllerPS` (137644) | `GetActiveFloor()` (138433), `GetTargetFloor()` (137796), `IsMoving()` (138445) | `activeFloor @784`, `movementState @792` |
  | `ExplosiveDeviceControllerPS` | `IsExploded()` (121176) | `m_exploded` |
  | `SensorDeviceControllerPS` | `IsAttitudeChanged()` (153366): cameras (`SurveillanceCameraControllerPS`, 166500) and turrets (`SecurityTurretControllerPS`, 172039) | `m_isAttitudeChanged` |
  | `AccessPointControllerPS` | `IsNetworkBreached()` (119102) | `m_isBreached` |
  | `MediaDeviceControllerPS` | `GetActiveStationIndex()` (259375): radios (`RadioControllerPS`, 477468), TVs (`TVControllerPS`, 259624) | `m_activeStation` |
  | `SecuritySystemControllerPS` | `GetSecurityState()` (114109) | `m_securitySystemState` |

  Offsets from the RTTI dump. [2.5-static]

- `m_targetFloor` is not saved and is −1 once the lift arrived
  (`ChangeActiveFloor`, 137808); it starts at 0 before any ride, so it only
  means something while `IsMoving()`.
- A state object exists and handles events while its entity is streamed out
  (`LiftControllerPS.ProcessUnstreamedLiftMovement`, 138357, is the game's
  own handling of that case: "no owner entity → just change the floor").
  `GetConstAccessToPSObject` returns one for a device the save has never
  seen too: the world's initial state, or a class default for an id the
  world lacks (§13.352). [2.51-offline]

#### How a device changes

- Everything done to a device is a `DeviceAction` event handled by its
  state in `On<ActionClass>(evt) -> EntityNotificationType` (26111;
  `SendThisEventToEntity` makes the entity play it). The handlers end in
  `UseNotifier(evt)` → **`Notify(notifier, action)`** (33765, 33834): one
  place almost every action passes through, whoever sent it (player,
  quickhack, quest, another device), streamed in or not. tandem wraps it to
  look at the device at once. [2.5-untested]
- Not through `Notify`: an explosive sets `SetExplodedState(true)` on its
  state from the entity when it goes off (`ExplosiveDevice.Explode`, 120621
  → 121187): wrapped too. Other entity-side writes (a lift's
  `ChangeActiveFloor` on arrival, `SetMovementState`) are caught by looking
  at the devices around V every few frames.
- **The setters quests use** are public by name:
  `ScriptableDeviceComponentPS.GetQuestActionByName(name)` (32250) gives a
  ready action for `ForceEnabled`, `ForceDisabled`, `ForcePower`,
  `ForceUnpower`, `ForceON`, `ForceOFF`, `QuestStartGlitch`,
  `QuestStopGlitch`…; doors add `ForceOpen`, `ForceClose`, `ForceLock`,
  `ForceUnlock`, `ForceSeal`, `ForceUnseal` (135033); explosives
  `ForceDetonate` (121327); lifts `GoToFloor`, `ForceGoToFloor`,
  `ForceTeleportToFloor` (138117); media devices `SetChannel` (259208).
  Queued with `QueuePSDeviceEvent`, they run the game's own path: the door
  animates and sounds, the barrel explodes. This is the same entry as
  `questDeviceManager_NodeType` (`coop-quests-world.md` §7.2). [2.5-untested]
- Side effects of the door setters (135528–135716): `ForceOpen` also
  unlocks and unseals; `ForceClose` and `ForceLock` unseal; `ForceSeal`
  closes. Hence the order in `TandemDevices.ApplyDoor`.
- Lifts: `QuestGoToFloor` moves the cabin when it is not already moving and
  not there (`LiftDevice.OnQuestGoToFloor`, 198140);
  `QuestForceTeleportToFloor` puts it there, and with no entity
  `ProcessUnstreamedLiftMovement` just changes the floor. The action's
  floor is `SetProperties(floor)` on `QuestGoToFloor` /
  `QuestForceTeleportToFloor` (199809–199826).
- Explosives: `ForceDetonate`'s state handler does nothing
  (`OnQuestForceDetonate`, 121262); the entity's sets health to 0 and runs
  `StartExplosionPipeline(this)` (120788): attack, physics pulse, effects,
  then `SetExplodedState(true)`. With no entity nothing happens, so an
  unloaded barrel is marked with `SetExplodedState(true)` directly; on
  attach `ResolveGameplayState` hides an exploded one (120519).
- An explosion's hits carry the device as **source** and whoever set it off
  as instigator (`DoAttack`, 120666: `PrepareGameEffectAttack(game,
instigator or this, this, …)`, flag source `ExplosiveDevice`).
- Cameras and turrets: `SetDeviceAttitude` (172588, public fields
  `Attitude`, `Repeat`; factory `ActionSetDeviceAttitude()`, 33755) is what
  the friendly quickhack sends; `SensorDevice.OnSetDeviceAttitude` (152428)
  does the work on the entity (`SetDeviceFriendly`) and the state only
  remembers `SetIsAttitudeChanged`. A camera's Friendly Mode is
  `ForceIgnoreTargets` (154015: `Repeat` true, `Attitude` left at
  `AIA_Friendly`, 0) turned into `SetDeviceAttitude` by
  `OnForceIgnoreTargets` (153837); a turret's is `SetDeviceAttitude` itself
  (172228). `SetDeviceFriendly` (152479) works on the **local** player only:
  its agent friendly to `GetLocalPlayerMainGameObject()`'s, its group that
  player's (`SetAttitudeGroup` when the action is completed, a duration of
  0; `SetAttitudeGroupUnsavable` during a timed hack), its senses off that
  player (`SetDetectionOverwrite`), the group it had cached
  (`CacheInitialAttitude`). A hostile `SetDeviceAttitude` reaches only
  `Device.OnSetDeviceAttitude` (101641), which undoes nothing (the flag
  stays set); the game's own undo is a re-enabled security system
  (`SecuritySystemEnabled`: the state clears the flag, 153633; the entity
  takes the system's group back, 151809). A turned device judges a
  sighting by its own attitude (`SetAsIntrestingTarget`, 151254); the
  security system does not ask who reported (`ProcessInput`, 114902). The
  camera's warning `LocKey#53158` (`SurveillanceCamera.OnCurrentTargetAppears`, 166161) is shown when its target is the local player and it is not
  friendly to the player _(inferred: the "intruder detected" line)_.
  A destroyed device is
  `ForceDisableDevice()` from `Device.OnDeath` (98530): its status goes
  DISABLED.
- Detection is written around the local player: `OnOnDetectedEvent` (151512)
  calls `NotifyAboutSpottingPlayer` only for `evt.target.IsPlayer()`;
  `IsAttitudeFromContextHostile` (153828) and `SetDeviceNeutral` use
  `GetLocalPlayerMainGameObject()`. A camera in the host's game does not
  treat a guest's puppet as a player. Hence each game's own copy senses its
  own V (architecture file).
- Security system: `SetSecuritySystemState{state}` (209767) is a plain
  event its state handles (`OnSetSecuritySystemState`, 116157 →
  `QuestChangeSecuritySystemState`, 116276, with the local player as the
  culprit). With a culprit of our choosing:
  `ReportPotentialSituation(ActionSecurityBreachNotification(position, who,
ESecurityNotificationType.COMBAT | ALARM))` (114892, 30730).
- Breach: a won minigame ends in `SetIsBreached(true)` (119083, also from
  the plain event `BreachAccessPointEvent`, 119812) and
  `RefreshSlaves` (119138): each device of the network gets
  `SetExposeQuickHacks` (199912 → `OnSetExposeQuickHacks`, 33073) and the
  minigame's programs as actions with the local player as executor
  (`ProcessMinigameNetworkActions`, 119626); loot and money
  (`ProcessLoot`, `RewardMoney`) go to the local player, once
  (`m_moneyAwarded`).
- Distraction: `QuickHackDistraction` (118491) sets `m_isGlitching` and
  re-queues itself after its duration to stop
  (`OnQuickHackDistraction`, 31235); the entity starts the effect and the
  stimulus NPCs come to look at (`BasicDistractionDevice`, 120176).
  `QuestStartGlitch` / `QuestStopGlitch` play the look only.
- The engine's own leftovers of device replication: `DoorReplicatedState
{isOpen, wasImmediateChange}`, `SecurityTurretReplicatedState {isOn,
isShooting, isDead, health}`, `WindowBlindersReplicatedState {isOpen,
isTilted}` (`: gameDeviceReplicatedState`). Nothing drives them, but they
  are CDPR's answer to "what does a host send for a door": the state and
  whether to play the change — tandem's `DeviceState` and its `how`.
  [2.5-static]

#### Not devices

- Glass, covers and other breakable scenery are physics destruction
  (`gameDestructionPersistencySystem`: no script functions, no properties),
  not `ScriptableDeviceComponentPS`: no state to sync, only the moment
  they break (§13.90). [2.5-static]
- Loot containers are `gameLootContainerBase` (`coop-quests-world.md`
  §7.3): per player, nothing sent.
- Vehicles have a `ScriptableDeviceComponentPS` too (`VehicleComponentPS`):
  left to the vehicle sync.

#### To verify in game (nothing below has run)

1. The same id on two machines (Identity, above).
2. `GetConstAccessToPSObject` on a streamed-out, and on a never-visited,
   device; `QueuePSDeviceEvent` of a quest action on a streamed-out door
   (state changes, the door is open when walked up to).
3. `ForceOpen` on V's flat door, a shop shutter, a lift door (`IsLiftDoor`).
4. `QuestGoToFloor` with V aboard on the host and a puppet standing in the
   cabin; the puppet's placement flag "in a moving elevator" during the ride.
5. `ForceDetonate` damage on the host's NPCs, and that the wrap in
   `Combat.reds` keeps a device's hit off a guest's puppet.
6. `SetDeviceAttitude` with no executor (the friendly look, and that the
   camera stops filling the meter); a puppet kept out of a turned camera's
   senses by `SetAttitudeTowards` and `SetDetectionOverwrite`; the undo
   (`TandemUnbefriend`) leaving it hostile again (scenarios
   `devices-camera-friendly`, `turret-friendly`).
7. `Device.OnGameAttached` / `OnDetach` wrap cost while driving through the
   city (hundreds of attaches a minute), and the 32-a-frame look.

### 13.90 The world's objects: a ping's beams, a turret's fire, physics destruction (2026-11-20, read in final.reds and the RTTI dump, not run)

Tags as in §13.30. Line numbers: the 2.50 `final.reds`.

#### The Ping quickhack's network beams

- The quickhack on a device is the action `PingDevice` (118580); its state
  passes it to an attached slave when the device itself is not in the
  world (`OnActionPing`, 32755), else to the entity:
  **`Device.OnActionPing`** (101250) → `PulseNetwork(true)` (101258).
  On an NPC, `PuppetDeviceLinkPS.PingDevicesNetwork` (112687) queues the
  same `PingDevice` to the NPC's access points: one entry for both.
  [2.5-untested]
- `PulseNetwork` queues a `StartPingingNetworkRequest` (source: the device,
  `EPingType.SPACE`, `GetSpacePingDuration()`, 111440) to `NetworkSystem`
  (109142, a scriptable system), which runs the game effect
  `pingNetworkEffect` from the source (`AddActivePing`, 110543); its
  executor `EffectExecutor_PingNetwork` (492950) registers a link (a beam)
  from the source to each target in range. Nothing persistent but
  `SetRevealedInNetworkPing` at the pulse's end (`revealNetworkAtEnd`).
  [2.5-untested]
- A quest fact `pingingNetworkDisabled` turns `PulseNetwork` off (101260).
- `PulseNetwork` also runs from the scanner looking at a device
  (`ShouldPulseNetwork`, 100279) and from the vision pulse (100325): those
  are not the quickhack and are not shared.
- To verify in game: the beams on the second game after `TandemPulseNetwork`
  on its copy; that `OnActionPing` runs once per ping (not once per device
  of the network).

#### Physics destruction (glass, covers, breakable scenery)

- Two kinds of breakable things [2.5-static]: a component of an entity
  (`entPhysicalDestructionComponent`, 832 bytes: `destructionParams`,
  `destructionLevelData`, `isEnabled`, `systemsToNotifyFlags`; script
  functions `IsFractured()` and `TriggerDestruction(velocity)`, 290562) and
  world nodes with no entity (`worldPhysicalDestructionNode`,
  `worldInstancedDestructibleMeshNode`, `worldBakedDestructionNode`).
  `gameDestructionPersistencySystem` has no script function and no
  property.
- An entity hears of its own component breaking:
  `PhysicalDestructionEvent {componentName, levelOfDestruction}` (290568),
  handled by `GameObject.OnPhysicalDestructionEvent` (13897, a sound
  distraction stim) and overridden without a call to it in
  `DestructibleMasterDevice` (279959), `DisplayGlass` (478292),
  `BillboardDevice` (486393), `BaseDestructibleDevice` (489055),
  `DestructibleRoadSign` (489246), `DestructibleMasterLight` (489517),
  `RetractableAd` (490972), `ElectricLight` (491659), `Window` (496144),
  `RoadBlock` (506454). [2.5-untested]
- World geometry: the native `gameDestructibleSpotsSystem` calls its one
  script function `OnNotifyAboutFracture(localPlayerObj, fracturePos)`
  (315523; vanilla: a crowd stim when V is in a vehicle within 10 m).
  Which nodes notify is their `systemsToNotifyFlags` (bit `0x8`; §13.242).
  [2.5-untested]
- A physics impulse with no attack: `CombatGadgetHelper.SpawnPhysicalImpulse`
  (208535): the game effect `physicalImpulseSphere` with `radius` and
  `position` in its shared data, run from a source object; grenades
  (302899) and explosive devices (`DoPhysicsPulse`, 120641) use it beside
  their attack. Other levers seen, not used: the events
  `enteventsTriggerDestructionEvent {velocity}`, `ToggleImpulseDestruction`,
  `PhysicalImpulseEvent {worldPosition, worldImpulse, radius}` (to an
  entity), the effect executors `gameEffectExecutor_PhysicalFractureField`
  and `_TriggerDestruction` (in effect resources, not reachable by name
  from script), the quest node `questEntityManagerSetDestructionState`.
  [2.5-static]
- `TriggerDestruction(velocity)` (native 0x142997cd8, hash 3675007000)
  only queues `enteventsTriggerDestructionEvent` (velocity at +0x40, the
  component's proxy at +0x44) to the entity. Its handler (0x142997aac, hash
  2885494345, registered by 0x1412ee37c) acts only when the component's
  `destructionParams.fractureFieldMask` (+0x228) has
  `FF_TriggerDestructionEvent` (4); then 0x140db378c (hash 3163363979)
  queues a fracture field of that velocity over the component's bounds
  (+0x100..+0x118) to the physics system. Every
  `entPhysicalDestructionComponent` live by the kabuki-market test field
  (`desctructible_pole`, `destructible_glass`, `destructible_frame`,
  `PhysicalDestruction*`, 22 read on instance a 2026-12-05) has mask 1
  (`FF_Default`) alone: the call does nothing on them (pair-glass: three
  `DestructibleMasterDevice` poles triggered, none broke, no
  `PhysicalDestructionEvent`). Codeware exposes `destructionParams`
  (`fractureFieldMask: Uint16`) to scripts: the mask is writable before the
  call. Poles: `impulseToDamage` 0.075, `contactToDamage` 25,
  `damageThreshold` 1, `damageEndurance` 1, kinematic; glass and frames 1,
  10, 1, 1. [2.5-static; mask read live]
- To verify in game (`tools/game.sh cmd glass …`):
  1. `glass part` on a `DisplayGlass`, a `Window`, a road sign, a lamp
     post (its mask opened first, `TandemObjectSync.Trigger`):
     `TriggerDestruction(20)` breaks it, with its sound; no hit event.
  2. `glass break` looking at a shop front's pane and at a bus shelter:
     whether the impulse (1 m) shatters world glass; if not, the radius or
     another lever.
  3. Shooting those: `glass` counts a break told for each (the two hooks
     fire), and how many notices one pane gives.
  4. With a second game: the echo count rises on the receiver and nothing
     comes back (`objects: … echo(es)`).
  5. That an NPC or V beside a replayed break takes no damage and is not
     staggered.
  6. A waited break (scenario `glass-latecomer`): the impulse 120 m from V
     right after a teleport shatters a pane (its physics streamed in), and
     `FindEntityByID` finds a placed entity's part within 60 m.

#### A turret's fire

- `SecurityTurret` (171182, a `SensorDevice`) holds its weapon in
  `AttachmentSlots.WeaponRight` (`GiveWeaponToTurret`, 171366:
  `Items.w_special_flak` unless its state names another). A locked target
  (`OnTargetLocked`, 171425) starts `ShootStart` (171475), which sets the
  anim feature `SecurityTurretData.Shoot` and runs `ShootAttachedWeapon`
  (171530): `AIWeapon.Fire(this, weapon, simTime, 1.0, trigger, the
target's position, the target, …)`, the anim event `Shoot`, the effect
  `GetVfxNameOnShoot()`, then the next shot by a delayed event
  (`TurretShootingIntervalEvent`) or after a burst's pause
  (`TurretBurstShootingDelayEvent` → `ShootStart`). `ShootStop` (171492)
  ends it. A player-controlled turret fires with the player as owner
  (171608). The `SniperNest` (155212) fires as its player only.
  [2.5-untested]
- Targets (`SensorDevice`, 150628): a sensed object is recognized
  (`RecognizeTarget`, 151700, private) and is interesting when the
  security system says so (`ShouldReactToTarget`, 114173: its attitude
  group's relation to the target's, blacklists, areas) or, with no system,
  when the device is hostile to it; `RecognizeTarget(x, true)` (a quest's
  forced target) is interesting whatever they say. The followed target is
  `GetCurrentlyFollowedTarget()` (151041); `OnCurrentTargetAppears`
  (151273, overridden at 171407) starts the lock; `LoseTarget(x, true)`
  (151760) lets one go. Sensing treats the local player apart
  (`OnDetectionRiseEvent`, 151470; `OnSecuritySystemSupport`, 151817).
  [2.5-untested]
- Aim is two look-ats (`CreateLookAt`, 152183, private: the vertical and
  horizontal presets of its state) on an entity's `Chest` slot or on a
  place (a metre is added to a place, 152207), with the anim feature's
  `state = 0` (1: its idle sweep). [2.5-untested]
- A puppet of a remote V has its own attitude group, a copy of the
  player's with no relation records (§13.17): a security system reads it
  friendly by group, so the host's turret does not take a puppet on its own
  _(inferred)_; hence the forced target.
- A followed target is not a locked one: `SensorDevice.OnCurrentTargetAppears`
  (151273) of a turret connected to a security system returns before
  `StartLockingTarget` when that system is `SAFE` (nothing) or `ALERTED`
  (`TARGETLOCK`, no lock); only `COMBAT`, follow mode or no security system
  lock (the last after `m_timeToActionAfterSpot`). `ShootStart` (171502)
  needs the sensor state `TARGETLOCK`. arasaka-park's sentry
  17d93f9464117cb6 followed a forced puppet 6 s without a shot, and never
  locked a forced V (2026-11-21, logs; the security state itself not read)
  _(inferred)_; hence `TandemTake`'s own lock, not run in game.
  [2.5-untested]
- To verify in game (`tools/game.sh cmd turret …`, scenarios `turret-host`,
  `turret-guest`):
  1. `turret aim` and `turret shot` on a copy: it turns, one tracer leaves
     its barrels, nothing takes damage.
  2. As a guest in sight of a hostile turret: the copy locks V and stays
     silent until the host's shots; V's health then falls by our own
     game's hits; no shot before the host's word.
  3. As a host: `turret engage` (and a real guest's `Seen`): the turret
     turns to the puppet and fires; the puppet's player is hurt by its own
     copy's shots only; our turret lets go on `Lost`.
  4. The wraps of the private `ShootStart` and `CreateLookAt` take (scc
     compiles them; that the game calls the wrapped ones is to see).
  5. A friendly-turned turret: no copy locks a V; its shots at NPCs are
     drawn on the guests.
  6. A copy's laser and light follow the host's words (scenario
     `turret-guest`): `m_laserMesh.Toggle` and `DetermineLightScanRefs`
     take on a copy whose own senses saw nobody.
  7. A turret in a player's hands (scenario `turret-hands`): the camera's
     forward is the turret's while held; `m_animFeature.Shoot` is true
     while its trigger is held; the copy's `TandemAim` on a place turns it
     there.
- A turret's look: its laser is the `laserMesh` component
  (`SecurityTurret.m_laserMesh`, toggled on in `OnCurrentTargetAppears`,
  171416, off in `OnAllValidTargetsDisappears`, 171449); the scan light is
  `SensorDevice.DetermineLightScanRefs(colour)` (152924, protected final:
  green to a local player it is friendly to, else the colour asked) over
  `m_lightColors` (`LedColors_SensorDevice`: off, red, green, blue, yellow,
  white). Red at a target (151277), blue while it scans the local player
  (151492), yellow when it lost it or all targets (151377, 151530).
  [2.5-untested]
- A turret in the player's hands: `TakeOverControlSystem` (scriptable
  system by that name) `GetControlledObject()` (154115); the trigger
  `ControlledDeviceInputAction(pressed)` (171464) runs `ShootStart` /
  `ShootStop`; a controlled turret's shots are `AIWeapon.Fire` with the
  player as owner (171601). The camera is the device's while held
  (`OnTCSTakeOverControlActivate`, 152744) _(inferred: the active camera's
  forward is the turret's aim)_. [2.5-untested]
- Leaving and taking a device's control from script: the static
  `TakeOverControlSystem.ReleaseControl(game)` (154288) queues
  `RequestReleaseControl` (false when nothing is controlled), whose handler
  gives the player back its body (`ToggleToMainPlayerObject`, 154331); a
  quest's forced release goes this way
  (`SensorDeviceControllerPS.QuestReleaseCurrentObject`, 153789).
  `TakeOverControlSystem.RequestTakeControl(device, ToggleTakeOverControl)`
  (154180) takes one, as a device's own `Device.OnToggleTakeOverControl`
  does (102002) and the chain's `MoveToSpecificEntity` with a bare
  `ToggleTakeOverControl` (`SetProperties(true, false)`, 154681).
  [2.5-untested]

### 13.169 Physics props: what a script reaches of a prop's body, and which props have no entity (2026-11-28, read in final.reds (2.50), the RTTI dump and the node types; not run)

- **Two kinds of physics prop.** A placed _entity_ (`worldEntityNode`, an
  `.ent`) with a `PhysicalMeshComponent` (`final.reds (2.50):209439`,
  `extends MeshComponent`) has a static `EntityID`, the same in every game;
  a `worldDynamicMeshNode` ("a mesh with simulated rigid-body physics, not
  destructible", WolvenKit's object spawner; RTTI `worldDynamicMeshNode <
worldMeshNode`, instance `worldDynamicMeshNodeInstance`, 0x1b0 bytes) is a
  sector node with no entity: no `EntityID`, no script object, no targeting
  component (`parity.md` row 4: "not readable"). Measured since: most
  street clutter is a third kind, `worldInstancedDestructibleMeshNode`
  (§13.171). [2.5-untested]
- **A body by script**: `PhysicalMeshComponent.CreatePhysicalBodyInterface(opt
bodyIndex)` (`:209441`; `ColliderComponent` has one too, `:202652`)
  returns `PhysicalBodyInterface` (`:209478`), whose script declaration has
  `IsSimulated`, `IsKinematic`, `GetTransform`, `SetTransform(Transform)`,
  `SetIsKinematic`, `ToggleKinematic`, `AddLinearImpulse(impulse,
originInCOM, opt offset)`, `SetIsQueryable`. The game's own devices wake a
  mesh that way: `SetIsKinematic(false)` then `AddLinearImpulse`
  (`ActivatedDeviceTrap.ActivatePhysicalMeshes`, `:485463`; a traffic
  light's fallen mesh, `:280246`). [2.5-untested]
- **More natives than the scripts declare**: the RTTI of
  `entPhysicalBodyInterface` also has `GetLinearVelocity`,
  `SetLinearVelocity`, `GetAngularVelocity`, `SetAngularVelocity`,
  `GetMass`, `SetMass`, `SetIsSleeping`, `SetDisplacement`,
  `SetSimulationFilter` (`docs/research/data/rtti-natives-2.50.tsv`,
  handlers `0x142998948` for `SetLinearVelocity`). They have no parameter
  and no result in the RTTI: how the plugin calls them, §13.220. [2.5-untested]
- **The engine's notice of a touch**: `PhysicalCollisionEvent`
  (`:313453`: `myComponent`, `otherEntity`, `otherComponent`,
  `worldPosition`, `worldNormal`, `deltaVelocity`, `impulse`) is sent to
  the entity whose body collided; `ActivatedDeviceTrap.OnPhysicalCollisionEvent`
  (`:485518`) is the one handler in the scripts. Whether every placed
  physics entity gets it, or only one whose mesh asks for collision
  events, is not known. [unverified]
- A component's place: `IPlacedComponent.GetLocalToWorld()` and
  `GetInitialPosition()` (`:19992`). [2.5-untested]

### 13.171 How many of the city's physics props are world nodes (2026-11-28, live RTTI read of 2.50 on instance c in Kabuki, V at (-915, 1885, 36); Ghidra; RHT's world inspector, MIT)

- **Counted live** (`tools/re` scans by vtable, read-only; the whole
  streamed set around V, not a radius): physics clutter is
  overwhelmingly **`worldInstancedDestructibleMeshNode`**, not
  entities and not `worldDynamicMeshNode`. Attached around V: 416 such
  node instances holding 1,306 bodies, of which 181 nodes (818 bodies)
  are `simulationType` Dynamic and 203 (420 bodies) Kinematic with
  `turnDynamicOnImpulse` (they fall when hit): **1,238 bodies a touch
  moves**. Loaded in sectors: 4,855 such nodes, 12,026 instances
  (`instanceTransforms`, node +0xB8), 3,945 `isDestructible`. Against
  that: `worldDynamicMeshNode` 23 nodes (15 `isDebris`), no live
  instance; `worldPhysicalDestructionNode` 201 nodes, no live instance;
  `entPhysicalMeshComponent` 1,963 on 436 entities, of which only 4 are
  Dynamic and 144 leave it to their mesh (13 of those vehicles); 1,408
  are Kinematic, on devices (100 entities), cars (39), containers (49),
  items (17) and plain entities (75). So at most about 150 entity
  bodies against 1,238 node bodies: **about 9 in 10 of what a V or a
  car knocks over in a street has no entity**. Which meshes they are was
  not read (their paths are hashes, node +0x90). [2.5-verified]
- **Their name**: a node instance carries its node at +0x60 (a handle,
  read on all 20 sampled) and its global node id at +0x80, the same in
  every game (sector data; RHT's `WorldNodeInstance` layout); one body
  is that id and its index in `instanceTransforms`. RHT reaches the
  instances by hooking `WorldNodeInstance_Initialize`, `_Attach`,
  `_Detach` (address-library hashes) into a registry. [2.5-verified for
  +0x60; unverified for the rest] Since: that id is 0 for these nodes
  (they have no ref); their name and bodies, §13.212.
- **Their bodies**: the instance's visibility override (vtable slot
  0xF8, `0x14299d388`, decompiled) walks an array of per-instance
  objects at +0x150 (count +0x15C) and a bitset at +0x1D8, one bit per
  instance (hidden or broken), and the render proxy at +0x190. What the
  per-instance objects are (physics actors or proxies), how to read a
  body's pose and speed or hold it kinematic, is not known: no script
  surface, no RTTI function on the node, its instance or
  `worldRuntimeSystemDestruction`. [unverified]

### 13.212 A world node prop's body, its name in every game, its instances (2026-12-05, Ghidra and disassembly of the 2.50 exe, the 2.50 sectors read with `tools/archive/sectors.py`; RHT's world inspector, MIT; not run)

- **The body is a physics proxy's actor**, as an entity's is. A
  `worldInstancedDestructibleMeshNodeInstance` (0x230 bytes, vtable
  `0x1430621b8`) holds one physics proxy id (u32) at **+0x160** for all
  its bodies: its attach (vtable slot 0x168, `0x1405c497c`, hash
  3963887076: `mov ecx,[rdi+0x160]` at +0xB9) checks that proxy, then
  walks its node's `instanceTransforms` (count: the array's size at node
  +0xC4, `mov esi,[rax+0xC4]` at +0xD1) and reads actor `i` of the proxy
  for instance `i`: **actor index = instance index**. Its per-instance
  bitset at +0x1D8 (4 × 64 bits: at most 256 instances) marks the woken
  ones (§13.213), kept by the destruction system at its detach (`0x1405c72d4`).
  [unverified]
- **A script body reaches it unchanged**: `entPhysicalBodyInterface`
  (0x48 bytes) is a proxy id at +0x40 and an actor index at +0x44, and
  nothing else its natives read (`GetTransform` `0x1429983e0`, hash
  2774868580: `mov edx,[rcx+0x40]`, `mov r8d,[rdi+0x44]`, then
  `PhysicsProxy_GetActorWorldTransform`, hash 391385890, RHT's name;
  `IsSimulated`, `IsKinematic`, `GetLinearVelocity`, `SetTransform`,
  `SetLinearVelocity`, `SetIsKinematic`, `SetIsSleeping` the same two
  fields). An interface made with +0x40 = the node instance's proxy and
  +0x44 = the instance's index is that body's, for every native the
  scripts use on an entity's. [unverified]
- **No global id**: a node instance's `+0x80` is its setup's global node
  id (setup +0x58, copied by `Initialize`, hash 624308217), the FNV-1a 64
  of its node ref, **0 for a node with no ref**: every instanced
  destructible near the test field (3,576 setups of
  `exterior_-17_26_0_0`). The engine's registry
  (`worldNodeInstanceRegistry`, `FindNode` at vtable slot 0x190,
  `0x1402fc61c`: buckets by the id's low 16 bits) keys those ids only.
  Setup +0x50 is the node's pointer (a stale one in the file, so the
  sectors tool's "global id at 0x50" was none). [unverified]
- **A name the same in every game**: `Initialize` copies the setup's
  position and orientation verbatim to the instance (+0x30, +0x40: `movups`
  at +0x1E; the node's handle to +0x60 at +0x5D), from the sector data
  every game loads: the FNV-1a 64 of those 28 bytes (x y z, i j k r) is
  the node's name (core's `props::NodeId`, `sectors.py prop_id`); a body
  is that name and its instance index. A node met in two sectors (its
  levels) has one name. [unverified]
- **The instances, as they stream**: `WorldNodeInstance_Attach` (hash
  3515291207, `0x140470d70`, 0x2F bytes: sets +0x8C |= 0x84, calls slot
  0x168, then attached = bit 0x20) and `_Detach` (3473806907,
  `0x140471624`: slot 0x170 while bit 0x20 is set) wrap every node's
  attach and detach (RHT hooks the same, with these hashes). [unverified]
- **Around the test field** (-915 1879.5, `task re:sectors -- props`):
  391 bodies of instanced destructible nodes within 25 m; 222 leave
  `simulationType` unset (the class default: Dynamic, as the live count
  of §13.171 matches), 145 Kinematic with `turnDynamicOnImpulse`, 24
  Kinematic. The nearest: newspapers and a garbage bag pile 3.5 to 4 m
  south (Kinematic, impulse), a foam box `3f910e95869ee72a/0` at -913.09
  1867.98 36.82 (Dynamic). [unverified]
- Not reached: `worldPhysicalDestructionNodeInstance` (0x240; its proxy
  not measured) and `worldDynamicMeshNodeInstance` (0x1B0), both without
  a live instance in §13.171's count.

### 13.213 A world node prop's break; the dynamic mesh and physical destruction nodes' bodies (2026-12-05, Ghidra and disassembly of the 2.50 exe, the 2.50 sectors; not run)

- **Two bitsets, not one** (correcting §13.212): an instanced destructible
  node instance's +0x1D8 marks the instances that **woke** (moved once:
  their static instanced draw hidden, their idle effect stopped, kept by
  the destruction system at detach), +0x1F8 those still **present** (a
  clear bit: broken, drawn as nothing). [unverified]
- **Its destruction**: a node with `isDestructible` (node +0xB0) gets a
  controller at instance +0x168 when its proxy is made
  (`0x1403d2580`): a health byte per instance at +0 (255 each, the count
  at +0x100), `impulseToDamage` +0x118, `damageThreshold` +0x11C,
  `damageEndurance` +0x120, 255 / endurance +0x124 (FLT_MAX for none),
  `accumulateDamage` +0x128; the fracture effect at +0x108 and at
  instance +0x110. [unverified]
- **Its hit**: the instance's physics listener at +0x100 (its vtable's
  slot 2, `0x1430621b0`) is `0x140bb89f8` (hash 1292248277), the hit 32
  bytes: a place (x y z), an impulse (x y z), two floats (+0x1C: an
  impulse is applied when it is 0 or more; +0x18 read only then, copied
  into the impulse's command). It wakes the instance; on a destructible one still present
  whose impulse × impulseToDamage passes the threshold, damage =
  min(that × 255 / endurance, 255): when the instance's health is no
  more, it **breaks**: present bit cleared, health 0, its draw updated,
  the fracture effect played at the hit's place, its actor let go
  (`0x140bb9e08`), its idle effect stopped, and it returns before any
  impulse; else the damage accumulates (`accumulateDamage`) and the
  impulse is applied. Called with an impulse past both bounds and +0x1C
  -1, it is the engine's own break of that instance, with nothing pushed.
  [unverified]
- **The hit listener's signature** (not `(listener, hit, instance)`: a
  fourth argument): void, taking the listener, the hit, then two u32,
  `actor` and `second`, the second index most likely the body's shape
  (the callers take actor and it from one `{proxy, actor, second}`
  record, `0x142994ecc`). Hits are queued (`0x140bb9a24`, hash
  2917012843: proxy, hit, actor, second; at most 0x80, 0x2C bytes each,
  at the proxy manager `[0x143bfcdd0]` +0x32DC0, count +0x343C0) and
  dispatched by `0x140bb8970` (hash 2140738945): a live proxy's listener
  (manager +0x222018 + 8 × low 16 bits of its id), `call [vtable+0x10]`
  with rcx, rdx, r8d, r9d and nothing on the stack, rax unread. The
  interface's own slot 2 is a bare `ret` (`0x1401ff2b0`, base vtable
  `0x1435da7a0`); the physical destruction node's listener (`0x140bb8f78`)
  reads r9d, as does `0x140b08e78`. The instanced node's reads
  rcx, rdx, r8d (32 bits, the instance index), clears r9d before any read
  (+0x99), reads no stack argument and no xmm register before writing it,
  and returns a callee's leftover rax. [2.5-verified for the code]
- **`worldDynamicMeshNodeInstance`** (0x1B0, vtable `0x1431e55b8`, its
  attach slot 0x168 `0x140a768e4`, hash 1233000486): one body, its proxy
  at +0x108 (`mov ecx,[rbx+0x108]` at +0x64; its scene at +0x10C), actor 0.
  Near the test field: none within 40 m; a coffee machine
  `7be99935b65ea24d/0` (-845.61 1864.87 35.67) and makeup, a lighter, a
  rag 68 to 71 m east. [unverified]
- **`worldPhysicalDestructionNodeInstance`** (0x240, vtable `0x14309a290`,
  attach `0x14055e47c`, hash 1000610741): its proxy at +0x1E8
  (`mov edx,[rsi+0x1e8]` at +0x157; scene +0x1EC); its pieces are the
  proxy's actors, how many `PhysicsProxy_GetNumActors` (hash 1627852665,
  `0x14072507c`, RHT's name) says. Its `destructionParams`: Kinematic,
  `turnDynamicOnImpulse`, debris timing out after 3 to 5 s. Near the test
  field: 20 within 30 m (drums, buckets, fences), e.g. a drum
  `e4b7b829cf011a69/0` (-937.95 1885.91 36.16). Whether actor 0 is the
  whole before the break, and whether the pieces' draw follows their
  actors, is not known. [unverified]

### 13.215 A world node instance's wake; a body's queued changes; the bag and the postal box by the test field (2026-12-05, Ghidra of the 2.50 exe; live read of instance c with `tools/re`, read-only; the props scenarios' logs)

- **The hit's wake** (`0x140bb89f8`, §13.213, decompiled): every hit
  first sets the instance's woke bit (listener +0xD8 = instance +0x1D8),
  then `0x140bb8dfc` (the per-instance object at +0x150: its byte +0x6E
  bit 1 cleared, then an update); after the damage check, on an instance
  not woken before and with the listener's +0x120 byte set, the proxy's
  kinematic command (0x15) with 0 for that actor (dynamic) and its idle
  effect stopped (`0x140bb9d8c`); the impulse last, when +0x1C ≥ 0. A hit
  with no impulse and +0x1C -1 is the wake alone (no damage: 0 never
  passes the threshold test `threshold <= d && d != threshold`).
  [unverified]
- **A body's changes are queued**: the body natives
  (`SetTransform` `0x142998c1c`, command 3, 0x20 bytes; `SetIsKinematic`
  `0x142998714`, command 0x15) go through `0x140613258` to the proxy's
  command blocks (`0x140613320`, four commands a block, chained); a
  command of a type already queued for that actor overwrites the queued
  one's value in place. So kinematic on, put, kinematic off in one tick
  queue as kinematic off, put. Seen: props-latecomer 2026-12-05 (a rest
  put that way, the body read 2.03 m from it afterwards, where its
  sector puts it); a body held kinematic over ticks and put each tick
  moved (props-guest). [unverified for the order; the outcome
  2.5-verified]
- **`GetTransform` of a dead proxy is 0 0 0**: the native checks the
  proxy id against the proxy manager (`[0x143bfcdd0]`: generation word at
  +0x102010 + 2 × low 16 bits, the id's high 16 bits) and else returns
  the zero position (props-guest 2026-12-05: 0 0 0 after the held bag
  was put at its rest). [2.5-verified for the code]
- **The fracture notice is a wake**: `gameDestructibleSpotsSystem.
OnNotifyAboutFracture` came, 31 ms after a test push of the bag
  `42f1bed22723ba1c/0`, at -927.816 1874.314 36.633: exactly the postal
  box `c26c560a4a90783d`'s place as its sector puts it; that box read
  woken and present afterwards (woke 0x3, present 0x3, health 255 each),
  and no break of it was found. In props-guest, one came at the held bag's
  own sector place when it was put at its rest. [2.5-verified] Its place is
  the node's, not the instance's (§13.242): both nodes' instance 0 lies at
  their node's place.
- **The two nodes** (live, instance c, after a push): both
  `worldInstancedDestructibleMeshNodeInstance` with a destruction
  controller. The bag: 1 instance, `impulseToDamage` 1, threshold 1,
  endurance 50 (255 / 50 = 5.1 per unit); the box: 2 instances, 1, 1, 21.
  Each instance's `instanceTransforms` entry 0 lies at its node's place.
  530 such instances streamed in round the test field. [2.5-verified]
- **A real push breaks the bag** (2026-12-06, props-host and props-guest
  on instances c and a, the body natives called since c42ba7e6): pushed at
  4 m/s (1 m/s up) into the postal box, the bag broke on the game that ran
  it, the box woke and came to rest whole; on the guest, the bag put at
  the mock host's rest (2 m east, the mock's own pose) broke 0.44 s after
  it got its collisions back, told as a break. Its endurance 50 makes
  about 50 N·s of impulse its whole health. [2.5-verified]

### 13.242 An instanced node's fracture notice: once per instance, at its node's place, its flags the engine's record (2026-12-06, Ghidra and disassembly of the 2.50 exe; instance c read live with `tools/re`, read-only; the 2.50 sectors; every scenario log of 2026-12-05 to 12-06 read, not run)

- **Who sends it**: `gameDestructibleSpotsSystem` (vtable `0x1433d4868`)
  slot 0x1B0 (`0x140703ea4`: a place as `WorldPosition`, a u16 of flags;
  returns 0) acts on each bit: `0x1` (+0x48, slot 0x278), `0x2` (+0x58,
  `0x140703de4`), `0x4` (+0x60, slot 0x208), `0x8` the script's
  `OnNotifyAboutFracture` with the local player (`0x140705060`). Slot 0x1B8
  (`0x140e350e4`: a place, the one before, flags) sends `0x8` at once and
  the others only past a distance moved. [2.5-verified for the code]
- **The instanced destructible node** keeps the system at instance +0x1A0
  (`0x1405c3c74`, slot 0x160) and its node's `systemsToNotifyFlags`
  (node +0xB6, u16) as its copy at instance +0x222, which every call
  replaces with the result: **sent once**. Its two calls: its attach
  (`0x1405c497c`, hash 3963887076, `movzx r8d,[rdi+0x222]` at +0x158), for
  each instance whose woke bit is set (§13.213), and its hit listener's
  break (`0x140bb89f8`, the listener's +0x122). The place: entry i (0x40
  bytes) of the proxy's record (`0x1409330b8`, `0x14260c314`), not the
  instance's sector place. [2.5-verified for the code]
- **Where it lands**: the cardboard pile `ea9ee5726dec7865` (4 instances,
  not destructible, node at -927.98 1868.91 36.38): held to another game's
  word (its instance 1 woken by our hit with no impulse), its notice came
  33 ms later at the node's place, 0.47 to 0.81 m from every instance
  (props-guest and props-latecomer 2026-12-06). Over every log of
  2026-12-05 to 12-06 within 65 m of the test field: 330 notices at an
  instanced node's place (168 of them at no instance's place: garbage
  bags, newspapers, cardboard), 1 at an instance's place only
  (`0c355fdfd47949f7/0`, 0.42 m from its node), 41 at a physical
  destruction or dynamic mesh node's body (the physical destruction node
  sends its own, `0x140b02b40`, on its first fracture: its +0x220, +0x238,
  +0x23A), 37 at none (glass, entities). Which path sent the pile's
  (no break; the hit's wake path calls neither) is not known. [2.5-verified
  for the places]
- **The flags live** (instance c, 1076 attached instances, 2026-12-06):
  node 14 / instance 14 (455 destructible, 185 not), 0 / 0 (410), 15 / 15
  (20); every woken one whose node asks read 14 / 0 (5 of 6): a node asks
  for `0x2 | 0x4 | 0x8` (or all four) or nothing, and an instance that sent
  its notice has 0. [2.5-verified]
- **Used**: `props::NodesNotice`, `engine::NodeNoticeAt` (props.md "World
  nodes"): a notice within 5 cm of a node's place or an instance's whose
  instance has sent it (bit `0x8` asked by the node, gone from its copy)
  is not told as a piece of the world.

### 13.173 An explosive's exploded look without its blast (2026-11-28, read in final.reds, not run)

- Streamed in exploded, an explosive device shows its wreck through its
  own resolve: `ExplosiveDevice.ResolveGameplayState` (129093), when its
  state `DoExplosiveResolveGameplayLogic()` (136869: `m_doExplosiveEngineerLogic`
  and `m_provideExplodeAction`) and `IsExploded()`, calls
  `ToggleVisibility(false)` (129270): `m_mesh` and `m_collider` off, its
  `componentON_i` on and `componentOFF_i` off, the exploded appearance
  when `m_switchAppearanceOnExplosion`, `SetGameplayRoleToNone`, and the
  state `ForceDisableDevice`. No attack, no pulse, no VFX.
  [2.5-untested]
- A live explosion (`StartExplosionPipeline`, 129147, then `Explode`, 129189) also stops what a whole one runs: `KillAllFxInstances`,
  `EffectsOnStartStop(true)`, its `m_loopAudioEvent`, a `ChangeLightEvent`
  of strength 0; `HandleDeath` (129130) turns its `m_distractionCollider`
  off and `RemoveEnvironmentalHazardStimuli` (129546). The mesh swap comes
  last (`SwapMeshDelayedEvent` after `GetTimeToMeshSwap()`: the same
  `ToggleVisibility(false)`). [2.5-untested]
- `SetExplodedState` (136876) only writes `m_exploded` and sends the state's
  changed event: an entity standing whole stays whole until its resolve
  runs again (its next stream-in). [2.5-untested]
- Kin: `SensorDevice` (cameras, turrets, 134230), `C4` (495920) and
  `ExplosiveTriggerDevice` (placed traps, 496916) extend `ExplosiveDevice`,
  their states `ExplosiveDeviceControllerPS`. A door's kind is
  `DoorControllerPS.GetDoorType()` (189977): `EDoorType.AUTOMATIC` opens
  for an authorized V near it (`IsSomeoneAuthorizedNearby`, 201966).
  [2.5-untested]
- Used: `ExplosiveDevice.TandemShowExploded` (`Devices.reds`, a record of
  an exploded barrel applied while it stands in our world).

## 13.182 Remote views: what takes the player's camera off V's body (2026-11-28, game 2.50, scripts read)

Read in the 2.50 scripts (`tools/scripts-decompile.sh`, lines as
`final.reds (2.50):LINE`); nothing here has run in game.

- **A device's takeover** (security cameras, turrets, sniper nests): the
  scriptable system `TakeOverControlSystem` holds one controlled object
  (`GetControlledObject`, 133481). `RequestTakeControl` (133540) refuses a
  quickhack's at the player state machine's `HighLevel` tier 2 to 5 and
  first ends a car's remote control; `RegisterAsCurrentObject` (133704)
  registers the camera, attack, stop, switch and aim inputs on V and puts
  `GameplayRestriction.NoCameraControl` on V (133797), sets the state
  machine's `IsControllingDevice` and `IsInteractingWithDevice`
  (`PSMSetIsPlayerControllDevice`, 133843), and
  `EnablePlayerTPPRepresenation(true)` (133964) shows V's third-person
  body, moves the audio listener to the camera
  (`SetBDCameraListenerOverride`) and plays `camera_mask` on V. The
  device activates its own camera component
  (`Device.OnTCSTakeOverControlActivate` → `TakeControlOverCamera`,
  77859-77894). V stays the local player's controlled object: only the
  prototype `CCTVCamera` (490284) calls `LocalPlayerControlExistingObject`
  (490319), so §13.121's "the camera and turret takeovers" is that
  prototype's path, not 2.50's. [2.5-untested]
- Turning: `OnAction` (133997) queues `TCSInputXAxisEvent` and
  `TCSInputYAxisEvent` to the device, scaled by the zoom; the device's own
  handlers turn it (natives on the sensor device, 77904-77908).
  Leaving: `StopDeviceControl` or `OpenPauseMenu` →
  `ToggleToMainPlayerObject` (133881), unless a quest locked the input
  (`IsInputLockedFromQuest`, 133485); any hit animation of V
  (`PlayerPuppet.OnHitAnimation`, 47398 → `ReleaseControlOnHit`, 133604)
  for a sensor device, unless locked. A chain (`DeviceTakeControl`
  blackboard's `DevicesChain`) jumps between devices still streamed in
  (`ToggleToNextControlledDevice`, 133858; `FindEntityByID`, 133925).
  Sniper nests (`SniperNest extends SensorDevice`, 193904) are held the
  same way, with `ReturnToSniperNest`. The takeover's HUD is
  `hudDroneController` (385887: date, timer, camera id). [2.5-untested]
- **A car driven remotely** (2.0's take control quickhack):
  `VehicleComponentPS.GetQuickHackActions` (145336) offers
  `DeviceAction.TakeControlVehicleClassHack` with the
  `Intelligence_Right_Milestone_1` perk, V on foot, the car within
  `player.vehicleQuickHacks.maxRange`, not remote controlled already, not
  a bike V stands on. Its `OnToggleTakeOverControl` (145405) ends any
  takeover with the follow-up `TriggerVehicleRemoteControlEvent{enable,
unseat passengers, modify interactions}` → `VehicleComponent.
OnTriggerVehicleRemoteControlEvent` (62508) → the native
  `VehicleObject.SetVehicleRemoteControlled` (66203); `OnRemoteControlEvent`
  (62902) disables the doors' interactions and puts the passengers out
  (`TriggerExitBehavior`, 5 s). The state machine's blackboard names the
  car (`EntityIDVehicleRemoteControlled`, 54720;
  `IsVehicleRemoteControlCameraTPP`, 54722); the input context
  `VehicleRemoteControlDriverContext` (544534) toggles its camera, ends it
  on Exit and locks saving (`RemoteControl`) meanwhile. A hit on V ends it
  when V is on foot (47400-47405), so does any device takeover
  (`ReleaseControlOfRemoteControlledVehicle`, 133661). Its HUD's signal
  falls with the car's distance to V over the same `maxRange`
  (`RemoteControlDrivingHUDGameController`, 425517-425523); what happens
  beyond it is native. The context's decision reads
  `scriptInterface.owner as VehicleObject` (281749) _(inferred: the car
  is the state machine's owner while driven)_. A quest node can start one
  (`VehicleQuestNodeSetVehicleRemoteControlled`, 216588; 62500), and a
  passenger's variant exists (`VehiclePassengerRemoteControlDriver
Context`, 544390). The other car quickhacks are refused on a remote
  controlled car (145369, 145389); traffic reads one as driven
  (`DamagePipelineFinalized`, 12659; `GetVehicleNPCData`, 62059;
  `GetDriver`, 61327). [2.5-untested]
- Not remote views in 2.50: Flathead (an AI follower: `AIFlatheadSetSolo
ModeCommand`, 295164); photo mode, braindances and Johnny (Activity,
  Elsewhere); a quest's camera animation (`story.md`). [2.5-untested]
- To read in game: whether the scanner's `focusMode` slows time through a
  camera as on foot (`time report` during a takeover), the remote range in
  metres (`player.vehicleQuickHacks.maxRange`), what V's pose stream reads
  while its third-person body is shown. [to-see]

### 13.188 A device's quickhack: its action, its look, its stimulus, its end (2026-11-29, read in final.reds (2.50), not run)

- Each device state lists its quickhacks (`GetQuickHackActions`, per
  class): `QuickHackDistraction` (TVs, radios, speakers, jukeboxes,
  intercoms, vending and arcade machines, billboards, LCD screens,
  computers, terminals, alarms, security gates, fuse boxes, lights
  `GameplayLightControllerPS`, forklifts, robotic arms, holo tables,
  retractable ads, `ActivatedDevice` traps…), `GlitchScreen` (screens:
  `DeviceAction.GlitchScreenSuicide`/`Blind`/`Grenade` with a
  `QuickHack.*` program, 252423), `OverloadDevice` (fuse boxes and
  generators `FuseBoxControllerPS`, explosives, blinding lights, smoke
  machines, netrunner chairs, server nodes), `ActivateDevice`
  (`ActivatedDeviceControllerPS`, 251242), `QuickHackAoeDamage` and
  `QuickHackHighPitchNoise` (radios, 480498); the rest change what the
  device is (`QuickHackToggleON`, `ForceIgnoreTargets`,
  `SetDeviceAttitude`, `ToggleTakeOverControl`, `QuickHackToggleOpen`,
  `ToggleBlockade`, `QuickHackToggleActivate`…). While a device glitches
  or distracts, every quickhack of it is greyed out (`LocKey#7004`,
  252446). [2.5-untested]
- The state starts it and ends it: `ScriptableDeviceComponentPS.OnQuickHackDistraction`
  (31381) sets `m_isGlitching`, `SetCanTriggerStim(true)` and
  `ExecutePSActionWithDelay(evt, this, duration)`; the delayed copy, with
  duration 0 (`IsCompleted`, 27581), clears it, unless NPCs investigate it
  (`IsInvestigated`: it stays until their task ends, `FinishDistraction`,
  31371, from the entity's `TaskDeactivated`, 77717). `OnGlitchScreen`
  (33269) the same (only on a powered device); `FuseBoxControllerPS.OnOverloadDevice`
  sets `m_isOverloaded` (persistent) and ends in `ToggleActivation`;
  `ActivatedDeviceControllerPS.OnActivateDevice` (251441) toggles its
  status (disabled when `m_disableOnActivation`), glitching when its
  setup says so. `m_isGlitching` is not persistent. [2.5-untested]
- The entity plays its look: `Device.OnQuickHackDistraction` (77517)
  `StartGlitching(DEFAULT)` and `ShowQuickHackDuration` (the duration
  bar, a stat pool on the device); `OnGlitchScreen` `SUBLIMINAL_MESSAGE`
  and the program for who investigates; `FuseBox.StartOverloading`
  (503043) an `emp` game effect of its area effect's range, smoke,
  `ToggleVisibility(false)` (its destroyed parts, `ForceDisableDevice`);
  `Device.StopOverload` kills an NPC in the device's workspot after a
  delay (`KillNPCWorkspotUser`, `npc.Kill(null, true)`). Nothing restores
  a glitch's look when the entity streams in. [2.5-untested]
- The stimulus: `Device.OnPerformedAction` (75087), for an action that
  `CanTriggerStim`, `TriggerAreaEffectDistractionByAction` (76532) then
  `TriggerArreaEffectDistraction` (76604): the device's broadcaster
  `SetSingleActiveStimuli(Distract, lifetime, range)` from its
  `FxResourceMapperComponent` area effect, `attackInstigator` the action's
  executor. It reaches the NPCs of that game only. [2.5-untested]
- What the hacker pays (RAM, the XP, the trace) is its quickhack's
  upload (`ProcessRPGAction`, before the action): an action executed on a
  state with `ExecutePSAction` pays nothing and gives nothing.
  [2.5-untested]
- Used: `Devices.reds` (`PlayHack`, the capture in the `Notify` wrap), the
  core rules (`devices::HackLeft`, `SeenFlags`); `devices.md`, "A
  device's quickhack, on every copy".

### 13.205 Who comes to look at a distraction: the device's willing investigators (2026-12-05, 2.50 scripts and the b30/b32 logs read, not run)

Source: `final.reds (2.50)`; pair-device-distract (b32,
`.cache/scenarios/pair-device-distract-154256-on-a`).

- `ReactionManagerComponent.ShouldStimBeProcessed` (68943) drops a
  `Distract` stimulus for an NPC its device does not list as a willing
  investigator (`GetWillingInvestigators`, 34873): it only looks at the
  device (when someone else is listed), else nothing ("no further
  investigation required"). [2.5-untested]
- The list is filled by the quickhack wheel's hover: the wheel sends the
  device `QHackWheelItemChangedEvent` (`ApplyQuickhackSelection`, 163426;
  `currentEmpty` true on its reset), its `AreaEffectVisualizationComponent`
  (`OnQHackWheelItemChanged`, 208187) runs the action's area effect
  (`StartHighlightingTargets`, 208106: the game effect
  `forceVisionAppearanceOnNPC`/`inRange` over its `stimRange`, path at most
  1.5 times that), and `EffectExecutor_PuppetForceVisionAppearance`
  queues `UpdateWillingInvestigators` to the device for each NPC it
  reaches (497529); its `Init` clears the list first
  (`ResetInvestigators`, 77714). Turned off, the highlight ends; the list
  stays until the device detaches or another hover. [2.5-untested]
- So an action executed on a state with no hover before it (a copy's
  replay, a test command) glitches and broadcasts its stimulus, and no NPC
  comes: b32's 4 NPCs 12 m from a powered vending machine stood at a mean
  12.04 m on both games, the hacker's own included. [2.5-verified] for the
  run; the cause [inferred]
- The hover's area effect reaches only NPCs within the action's stimulus
  range (`Device.GetAreaEffectStimRangeByAction`): a vending machine's
  distraction reaches 12 m, and with the hover sent first the same 4 NPCs
  at 12.04 m were listed by neither game (0 willing investigators, 0 of
  ours; pair-device-distract on 64e5d19e, 2026-12-05). So b30/b32's crowd
  stood out of range too: the missing hover is not shown to be the cause.
  [2.5-verified] for the range and the empty list
- The hover sent by script as the wheel's event
  (`QHackWheelItemChangedEvent` queued to the device, `currentEmpty`
  false, then true 0.3 s later) listed nobody: 4 NPCs 8 m from the vending
  machine, 0 willing investigators on both games (8b2b44e0, 2026-12-05).
  A likely cause: `ResolveAreaQuickHacksVisibility` (208025) returns at
  once when `m_activeEffectIndex` already names the effect, and turns an
  active one off and returns when it names another; that field has no
  initializer (0). [2.5-verified] for the empty list; the cause [inferred]
- Listed (ours, `ListInvestigators`), 4 NPCs 8 m from a powered vending
  machine (each game's 2 gangers, the other's 2 proxies): the host's own
  distraction (executor its V) made both its NPCs voice `stlh_curious`
  within 2 s, then `stlh_investigate`, and one walked to the machine's
  side (8 m to 2.7 m in 6 s, from 6 s after the hack); a guest's, replayed
  on the host (executor the guest's puppet, `QuestStartGlitch` played
  0.34 s before it on the guest's request), the same two voices from both
  of the host's NPCs and neither moved in 20 s. The guest's own NPCs voiced
  only `stlh_curious`, its own hack or the host's replayed (b on 85eb1d12,
  `.cache/scenarios/pair-device-distract-223946-on-a`, `…-guest-224936-on-a`,
  and the instance logs of a and c). [2.5-verified] for the runs (one each)
- One investigator per device spot: the first NPC whose investigation task
  starts (`SetDeviceInvestigationData.Activate`, 472824) sends the device
  `ResetInvestigators` (its willing list cleared) and sets its blackboard's
  `IsInvestigated`; a squad's ticket for it is capped by the device's
  `DeviceInvestigation` workspots (`CheckNumberOfTickets`,
  `ScaleNumberOfTicketsFromWorkspots`, 114866). So one of a squad walks,
  the rest turn and look. [2.5-untested]
- The ticket, in TweakDB (read from `tweakdb_ep1.bin` 2.50, flats by
  name): `Tickets.Investigate` (in `Tickets.BaseSquad.allTickets`):
  `maxNumberOfTickets` 1, `scaleNumberOfTicketsFromWorkspots` true,
  `timeout` 5 s, activation: a filter by `Condition.InvestigateReaction`,
  then `Condition.SquadClosestToStimTarget` (target
  `AIActionTarget.StimTarget`): the willing squad member nearest its own
  stim target (`AITicketCondition.CheckDistanceRelationToTarget`, 181566;
  a member with no behaviour context or no stim target is skipped).
  [2.5-verified] for the records
- The actions (`ReactionsActions.*`, mapped by each archetype's
  `Map_inline*` to the behaviour's nodes `DeviceInvestigationSelector` /
  `ArmedSelector`): `DeviceInvestigation` (and High, Low, Unarmed by the
  spot's height) is the look at the device once there: startup, loop and
  recovery about 4.6 s each, its subactions the voice `stlh_investigate`
  (0.25 s) and the communications `InvestigationStarted` to the
  `StimTarget` and `TargetDevice`, `InvestigationEnded` 3 s into its
  recovery; `DeviceInvestigationLookat` looks at `CustomWorldPosition`;
  `EndDeviceInvestigation` says `stlh_patrol_back`. So `stlh_investigate`
  is the investigation's look itself: an NPC that says it where it stands
  looked at the device from there, with no walk (731 on the host's own
  hack, both host NPCs on a guest's, 2026-12-05). The walk to the spot is
  the behaviour tree's (`base\gameplay\ai\behaviors\reactions\reactions_root.behavior`,
  not read). [2.5-verified] for the records; the walk [inferred]
- On the guest its own NPCs said only `stlh_curious` (the reaction's
  start) and never `stlh_investigate`: they never reached the look, at
  the spot or in place. `LookersReport` now logs, per listed NPC, its
  behaviour's `StimTarget` and `CustomWorldPosition`, its squad (members,
  proxies among them, who holds the `Investigate` order, whether its
  squad action is open), to tell which step stops there. The guest holds
  back its own copies of the street the host runs (117 in that game, 1 on
  the host): brain off (`Pacify`), their reactions still on, so they took
  the stimulus (listed too: 13 of the guest's 30 were not proxies, its
  crowd 2 of them) and could hold the squad's ticket, the member nearest
  the device, and never move. A held-back NPC's reactions are now off
  (`ReactionManagerComponent.Toggle(false)`, as vanilla does at a death,
  `OnHighLevelStateDataEvent`, 72293). [inferred]
- `QuestStartGlitch` (33702) sets the state glitching
  (`m_distractExecuted`), and the entity plays its glitch
  (`StartGlitching`: a vending machine's `HackedEffect` drops its junk);
  it triggers no stimulus (`CanTriggerStim` false). The distraction after
  it plays that look again. Which of the two differences (the quest glitch
  first, the puppet as `attackInstigator`) kept the host's NPCs still is
  not shown: no script path of the reaction reads the instigator for a
  `Distract` but `ShouldIgnoreCombatStim` (a player's is delayed 0.25 s)
  and the help-ally checks (source: the device). The copies now play the
  hack's own glitch only (`devices::GlitchIsTheHacks`), and
  `LookersReport` logs, 8 s on, each listed NPC's reaction. [inferred]
- The guest's own NPCs never came because of where they stood, not which
  game ran them: `device crowd` put each crowd 8 m out on its V's side, and
  the partner stands 4 m east of the `DEVICES_AT` vending machine
  (-1394.38 1278.22 123.06, H10's floor at z 123, Little China), so its
  crowd stood at (-1386.4, 1277.2 to 1279.2): inside V's apartment, by
  its bathroom (the sectors: `mq000_shower` at -1383.76 1278.03,
  `smart_mirror` -1383.84 1276.34, the `mq055` gifts, the apartment's
  `single_door` at -1388.56 1271.94 with its door terminal; the host's
  crowd, west, on the landing by the lift's door, -1395.98 1273.37). Both
  scenarios, every run: the host's crowd sent one NPC over (8 to 2.55 m),
  the guest's voiced `stlh_curious`, never `stlh_investigate`, and 8 s on
  had no reaction, the device's `IsInvestigated` false (main 27768759,
  `.cache/scenarios/pair-device-distract-020025-on-a`,
  `…-guest-015641-on-a`, instance c's log 2026-12-06 01:59 and 02:01).
  [2.5-verified] for the places and the runs; that a walk with no short
  path drops the reaction [inferred]. `device crowd` now stands a crowd
  where each NPC is on the human navmesh with a walk to the device's
  investigation spot (`Device.GetNodePosition`, 76656) at most 1.3 times
  the straight line and 1 m (`NavigationSystem.CalculatePathOnlyHumanNavmesh`),
  its V's side first, then turned 30° at a time; `LookersReport` logs each
  listed NPC's walk to that spot (-1: no path).
- With each crowd where it can walk (main 1737b21f,
  `.cache/scenarios/pair-device-distract-035713-on-a`,
  `…-guest-035500-on-a`, also
  `…-023528-on-a`, `…-guest-023309-on-a`): the host's 2 NPCs voiced
  `stlh_curious` 1 s after the action, `stlh_investigate` 5.1 s later
  where they stood (0.1 m in 20 s) and `stlh_patrol_back` 11 s after
  that, in both scenarios; the guest's 2, on its own hack, walked (7.8
  to 4.5 m in 8 s) and voiced `stlh_investigate` 16 s after it, at the
  machine. Each game's crowd shared one combat squad, `Squad_Basic.Combat`,
  with the other game's crowd (proxies there) and the partner's puppet:
  5 members (2 proxies) on the host, 9 (6 proxies) on the guest; the
  puppet, 4 m from the machine, was listed as a willing investigator
  (`ListInvestigators`). The host's crowd stood 7.95 m from the machine,
  the guest's 7.78 m, on both games: the squad's members nearest the
  machine were the guest's NPCs on the guest and their proxies on the
  host. [2.5-verified] for the runs, the squads and the places
- Vanilla's squad choices go to the member nearest the stimulus, and
  count members that never react: `FirstSquadMemberReaction` (69543:
  a member with no desired reaction is a candidate), the ticket's
  `SquadClosestToStimTarget` (`CheckDistanceRelationToTarget`, 181567),
  and `FilterAICondition` (181624) returns with the list unfiltered when
  one member has no script context; `IsTargetSquadAlly` (71863) makes a
  squad's members allies. A proxy (brain off, no stimulus of its game)
  or a puppet nearer the device than our NPCs kept ours to the in-place
  look: the side whose own NPCs were nearest walked. [inferred] Vanilla
  takes an NPC whose brain stops out of its combat squad and puts it back
  when it wakes (`ScriptedPuppet.SquadUpdate`, 22095: `HandleDefeated`,
  20186; `AndroidTurnOff`/`On`, 21840: back by
  `MySquadNameCurrentOrRecent`). [2.5-untested] No script of ours joins a
  squad: the engine put the puppet and the proxies, all spawned through
  `DynamicEntitySystem`, in the crowd's squad; its name suggests the base
  squad parameters (`AIGeneralSettings.baseSquadParamsID`,
  `AIScriptSquad.GetBaseSquadRecord`, 152272). [inferred] So
  `TandemProxies.Pacify` takes a proxy (and a held-back NPC) out of its
  combat squad, `Wake` puts it back, a proxy is taken out again once its
  controller is on, and a remote V's puppet is no investigator
  (`TandemSquads`, `Proxies.reds`).
- **A puppet out of the squads is seen by no NPC.** From ffaf9d4e to
  this note each remote V's puppet also left every squad
  (`AISquadScriptInterface.Leave` on each of `MySquads()`, every 2 s,
  logged `puppet taken out of the NPCs' squad(s)`). Every check found it
  in `Squad_Basic.Combat` again (17 in 34 s of pair-blade-deflect's knife
  part, 32 in 64 s of pair-listen-npc), and from then on no NPC of the
  host's read it above detection 0 or `IsAgentVisible`: 22 NPC lines of
  the guns and knife parts' reports (main ec6c21c6, 05:35-05:36,
  `.cache/scenarios/pair-blade-deflect-053341-on-a` and instance a's log),
  where every earlier run had one ganger of the two at 100 and visible
  (that one struck, the other taunted: 234255, 020820, 040216, and
  pair-combat-target 041130's knife gangers); the knife gangers stood
  10 m off and taunted, no blow. The NPCs hostile to our V too (pair-aggro 052847) read the puppet at 100 all the same. The engine's `Leave`
  (`0x140258cac`: the member out of the squad's list, its orders revoked
  by the member's `0x140257fb8`, a queue entry on the squad and its
  manager) and `Join` (`0x1412d0c84`) touch no sense; the senses' trace
  choice (`0x14026837c`, `0x140268234`) reads the sensor's and the
  visible object's types (`gamedataSenseObjectType`), their attitude
  (the attitude manager's, entity overrides included) and the forced
  tracings (`SetForcedSensesTracing`), no squad. Which read of the squad
  made one ganger see the puppet is open; the puppet stays in the squad
  the engine puts it in. [2.5-verified] for the runs; the link [inferred]
- `LookersReport`'s `CustomWorldPosition` (the walk's end it names) read
  1895.6 m from the machine, the world's origin, on both games, also for
  the NPCs that walked: `SetDeviceInvestigationData` sets it from
  `distrationPoint`, which `GetDistractionPointPosition` (76735) never
  leaves at the origin (the device's slot, else the device), so the
  context `AIHumanComponent.GetScriptContext` gives is not the
  reaction's; the walk does not go by that read. [inferred]
- Not who hacked: on main b7205a32 (2026-12-06 06:29-06:33, instances a
  host, c guest; `.cache/scenarios/pair-device-distract-guest-063210-on-a`,
  the instances' logs) the host's lure sent one NPC of each game (3.73 and
  6.13 m nearer) and the guest's none (0.10 and 0.18 m). The host's 2
  (the guest's lure played from its puppet) voiced `stlh_curious` 1.5 s
  after the action and `stlh_investigate` together 6.6 s after it where
  they stood, `DeviceInvestigate` 8 s on, `IsInvestigated` true; the
  guest's 2 (its own lure, its V the executor) voiced nothing, stood
  still for 20 s, and 8 s on had no reaction but their behaviour's
  `StimTarget` the machine (the reaction began and ended), `IsInvestigated`
  false. Over the 8 runs kept since 020025 the host's crowd always took
  `DeviceInvestigate` and one walked in 4, whichever game hacked; the
  guest's took it in 2 (035500, its own lure; 062959, the host's replayed)
  and both walked. So a replay from a puppet reaches the same reaction as
  the hacker's own (no `Distract` check reads the instigator as a
  player), and each game's walk is lost on its own. The walker set off
  about 5 s after the action, when the others looked from where they
  stood (062959: 293 7.78 to 6.20 m between 4 and 6 s, 292's look at
  6.8 s), the `Investigate` ticket's 5 s timeout. [2.5-verified] for the
  runs; the timing's link to the ticket [inferred]
- The squads still hold proxies: `Squad_Basic.Combat` of 6 (3 proxies)
  and 8 (5) at 062959, 7 (4) and 9 (4) at 063210, host and guest, though
  `Pacify` takes each proxy out (`TandemSquads.LeaveCombat`, again when its
  controller is on): the engine puts it back, as it does a puppet.
  [2.5-verified] Whether a proxy or a puppet is the member the ticket
  picks is not shown (proxies take no stimulus, `ShouldEventBeProcessed`;
  puppets have `ReactionPresets.NoReaction`). Done: the ticket's choice
  of the member nearest its stim target
  (`AITicketCondition.CheckDistanceRelationToTarget`, 181567) is made
  without bodies our game does not run (`TandemPresence.IsPuppet`:
  `Runtime::PuppetPlayer` non-zero), and `LookersReport` looks 3 s after
  the action too, naming each squad member as that choice reads it.
  [2.5-untested]
- **The tree has no ticket.** `base\gameplay\ai\behaviors\reactions\device_investigate.behavior`
  (read offline, `tools/archive/cr2w.py`; records named by CET's
  `tweakdbstr.kark`, flats read from `tweakdb_ep1.bin`), gated by the
  signal `DeviceInvestigate` under `ReactionManagerTask` (471154: no
  desired reaction at its start, or the exit flag, fails it): a sequence
  of `IncrimentStimThreshold`, `ReactionsActions.HearDeviceNoiseSelector`
  (turn and look: startup 0.77 s voicing `stlh_curious` at 0.3 s and
  sending `npcDistracted`, which takes the device's `Distract` stimulus
  off, loop 3.3 s, recovery 1.57 s; `ReactionsActions.Success` last), then
  `SetDeviceInvestigationData` over `ReactionsActions.MoveToStimSourceInvestigate`
  (activation `Condition.CalculatePathToStimSource`, walk to
  `StimSource`, no ticket), `ReactionsActions.RotateToDistractionSource`,
  `ReactionsActions.DeviceInvestigationSelector` (`stlh_investigate`),
  under the look `ReactionsActions.DeviceInvestigationLookat`. Only
  `ReactionsActions.InvestigateTicket` names `Tickets.Investigate`, and
  no tree read here runs it: the walkers' 5 s is the look's 5.6 s, not
  the ticket's timeout. [2.5-verified] the files; that the ticket plays
  no part [inferred]
- **Leftovers on the partner.** At main b02708b0 pair-device-distract
  (09:07, `.cache/scenarios/pair-device-distract-090711-on-a`, instance
  c's log) failed on a fight: the partner's two gangers of
  pair-device-distract-guest (08:51), still there, hostile to both Vs by
  then, saw the partner's V by the machine 3 s after the host's lure
  (detection 100, `start_combat`), and every crowd NPC of both games
  followed into combat. A partner game is solo at its test reset, which
  kept every earlier scenario's NPCs; 08:51's crowd squad held a ganger an
  08:46 scenario left (`10294067`, held back since 08:49), in 09:07's too,
  where the partner's crowd took `DeviceInvestigate` all the same. The
  solo reset now deletes them (`TandemTestReset.DeleteLeftovers`).
  Pair-device-distract-guest (08:51) is not explained by it: the
  partner's 2, called by its own lure, voiced `stlh_curious` once (2.2 s
  after the action, the host's at 1.1 and 1.4 s) and had no reaction 3 s
  on, their `StimTarget` the machine, Relaxed; how each investigation
  ends is now logged (`devices: npc N ends its DeviceInvestigate: status
…`). [2.5-verified] the runs; the fight's cause [2.5-verified]
- **No investigation is dropped: the walk takes no time.** Main 8f153088
  (11:20 pair-device-distract-guest, 11:22 pair-device-distract,
  `.cache/scenarios/pair-device-distract-guest-111415-on-a`,
  `…-112111-on-a`): in both the host's crowd stood (0.10 m) and the
  guest's walked (5.43, 5.49 m), whichever game hacked. The `ends its
DeviceInvestigate` lines are the host's two NPCs (instance a): status 1
  (success), no exit flag, none desired, Relaxed, 19.5 to 19.9 s after
  the action, after `stlh_curious` (1.1 to 1.5 s), `stlh_investigate`
  (5.5 to 6.6 s, where they stood) and `stlh_patrol_back` (17 to 18 s): the
  whole tree ran. Its device branch is a sequence whose first node is
  `MoveToStimSourceInvestigate` behind its own activation
  (`Condition.CalculatePathToStimSource`: target `AIActionTarget.StimSource`,
  no dynamic obstacle check); failed, the sequence and the investigation
  fail with no look and no `stlh_patrol_back`. So the condition passed and
  the walk (move policy: `Walk` to `StimSource`, tolerance 0, distance 0,
  spot reservation on; `completeWithFailure` false) ended at once. The
  tree's FSM also leaves for `ReactionsActions.UpdateStimSource` on the
  event `updateSource` (`UpdateActiveReaction`, never for a
  `DeviceInvestigate`) and starts over. [2.5-verified] the runs and the
  records; the walk's instant end [inferred]
- Over the 12 runs since 020014, each game's crowd walks about half the
  time, independently of the other's (one side 8 times, both once, neither
  3 times); on the host at most one of its two (the one at about
  (-1401.4, 1274.8)), on the guest both. Neither the squad's nearest
  member (023516 and 035700: the host's own nearest, still; 062637: a proxy
  nearest by 0.01 m, walked) nor the host's pose stream reads (020025 read
  and walked) tells the two apart. The walk's end is the reaction's
  `stimSource` (`GetStimSource`, 69313: the stimulus's `movePositions`
  point nearest the NPC with a `CalculatePathForCharacter` path at
  tolerance 0, else the stimulus's position), set when the reaction
  starts; `LookersReport` (3 and 8 s on) now logs it per investigator
  (`StimSourceReport`: from the NPC, from the device, the walk to it, the
  stimulus's investigation spots) and the investigation's end its distance.
  [2.5-verified] the runs; which value it takes [2.5-untested]
- **The stim source is right; the walk itself does not happen.** Main
  6d0b2c1f (12:49 pair-device-distract-guest,
  `.cache/scenarios/pair-device-distract-guest-124410-on-a`): every
  investigator of both games had the same stim source, the stimulus's one
  spot (-1394.65 1275.73 123.20), 2.50 m from the machine, with a path:
  the host's 2 at 6.81 and 6.21 m (walks 9.12 and 7.82 m, round
  something), the guest's at 10.02 and 10.14 m (walks 10.09 and 10.50 m).
  The guest's 2 walked there from 5.8 s on (one onto it, the other 1 m
  off: the spot reservation), `stlh_investigate` at 16 s; the host's stood
  (0.15 m) and looked at 6.3 s, `DeviceInvestigate` ending with success at
  19.4 s, their stim source 6.39 and 6.93 m off. So not the point the
  reaction picks. [2.5-verified]
- The walk's records (`tweakdb_ep1.bin` 2.50): `MoveToStimSourceInvestigate`'s
  loop ends on `Condition.DestinationReached` (`DistanceToDestination0`:
  0.1 m or less left; `NotIsMoving`; `DestinationCalculated` or
  `MovementIsEvaluated`), checked every 0.5 s; its move policy: `Walk` to
  `StimSource`, distance and tolerance 0, `maxPathLength` -1, no path ratio
  curve, `ignoreRestrictedMovementArea` true, collision avoidance and spot
  reservation on, `avoidThreatRange` 9 and cost 9 (a cost circle round the
  NPC's top hostile threat whenever it has one, `AIActionMovePolicy`,
  294400), `completeWithFailure` false. The movement condition reads only
  the movement policies (113300). So the host's walk "reached" at its first
  check: a distance of 0.1 m or less read with the NPC not moving, a move
  evaluated whose path was not out, or none. [2.5-verified] the records;
  the reading [inferred]
- Since the host's crowd stands at (-1401.4, 1274.8) and (-1400.4, 1273.1)
  (`device crowd`'s 30° turn, from 035713), it walked in 2 runs of 8
  (085144 one, 090711 both part way); the far one of an earlier pair walked
  in 3 of 4. A run in which the host's log repeats `is a placed NPC another
game runs: held back` (the guest runs NPCs of that street, the `mq010`
  police among them, 28 m off and a floor down) walked 1 of 8, one without
  4 of 5. The pose stream's reads of the speakers do not tell them apart.
  [2.5-verified] the counts; a link [2.5-untested]
- `WatchWalks` (`Devices.reds`) now logs, every frame from 3 to 8 s after a
  lure's action, each investigator's move when it changes: the reaction,
  whether its move policies hold a move (`GetTopPolicies`), evaluated,
  destination calculated, pathfinding failed, idle, paused by a collision,
  held to a restricted area, line of sight failed, on an off-mesh link, its
  locomotion action; the distance left, its destination against the stim
  source, and the NPC's top hostile threat. [2.5-verified] the lines
- **The walk ends on a failed path query.** Main 555d2111 (13:48
  pair-device-distract-guest, `.cache/scenarios/pair-device-distract-guest-134649-on-a`):
  the host's 2 investigators' moves came up 5.2 to 5.8 s after the
  action as `Walk`, evaluated, destination calculated (the stim source,
  0 m from it), idle, locomotion `Undefined`, 0 m left, pathfinding failed
  true (read again every 30 to 50 ms, true and false in turn), no
  collision pause, no restricted area, no line of sight failure, no hostile
  threat; at 5.8 to 6.1 s no move: `DestinationReached` read 0 m left. The
  guest's 2, 10 m out on the north-east, pathfinding failed false, 10.2 and
  11.4 m left, `Start` then `Move`. [2.5-verified]
- The engine (2.50, Ghidra): `movePoliciesComponent.IsPathfindingFailed`
  (`0x142c18834`) reads bit 2 of `+0x568`, set by `0x1408d92e8` when the
  path request `0x1408d9740` answers 0 (the navmesh query `0x1405efce4`
  found no path), 5 (the path-ratio curve) or 6 (longer than
  `maxPathLength`). That request asks the query with exclude flag 8
  (`query+0x22 |= 8`; `+0x20` the include flags); after a path is found,
  `0x1408dd43c` frees the mover's earlier reservation (`0x140d98a64`) and,
  behind a global switch, `0x1408dc4a8` sets flag 8 on its path's
  polygons that carry `+0x39` bit 0, failing (answer 7, `+0x568` bit
  `0x100`) when one is flagged already. So a mover holds its lane's
  polygons until its next path, and another NPC's query routes round them,
  or finds none. [2.5-verified] the code (a detour-style filter); the flag
  as a lane reservation [inferred]
- Who held it: in each of the 9 runs since 020014 where the host's crowd
  stood, an NPC of the host's own street stepped out at (-1394.9, 1272.6)
  5 to 7 s after the action and walked west across the landing between the
  crowd (the landing by the lift, `device crowd`'s 30° turn) and the stim
  source, by H10's lift door (`megabuilding_elevator_double_door`,
  -1395.98 1273.37 123.05, 2.7 m from the stim source): at 134649 npc 213
  left its workspot (the lift's ride, 8.3 m from the machine 2 s before)
  at 13:48:15.170, 20 ms before the first failed path. In the 5 where the
  host's crowd walked, one stepped out from the same spot only 10 to 16 s
  on (none in 020025), after the walker set off. On the guest the host's
  street is proxies (no AI, no path, no reservation), and its crowd comes
  from the north-east. So the host's lost walk is vanilla's race between two movers for
  one lane, not co-op's. [2.5-verified] the runs and places; that the
  passenger's lane is what the query left out [inferred]
- So `device crowd` stands a crowd where its walk to the investigation spot
  passes no lift door within 2.5 m on its floor (`CrowdSpots`,
  `PassesBy`, `LiftDoorsNear`), the earlier choice when every side does;
  `WatchWalks` names, while a path fails, the other NPCs moving within 6 m
  of the stim source (`MoversNear`). [2.5-untested]
- **A street machine: no reaction at all.** With `DEVICES_AT` unset,
  `find_spot` took a vending machine of a street row
  (`2d1bae5c116cdae7`, -1362.33 1273.51 35.70; 2026-12-21 02:08,
  `.cache/scenarios/pair-device-distract-020750-on-a` and the guest run
  beside it): the same gangers (`Character.kab_tyger_claws_biker1_ranged1_saratoga_ma`),
  4 listed willing investigators on each game, the stimulus 12 m with all 4
  inside, the machine glitching on both; 3 and 8 s on every investigator
  of both games had no reaction, none desired, `Relaxed`, no stim target
  (at H10 its `StimTarget` was the machine even when it did not walk), the
  device's investigation points none (`-1`) and `IsInvestigated` false, 0
  `DeviceInvestigation` workspots. So the stimulus reached no reaction:
  the record and the hack path are those that worked at H10, the device is
  not. [2.5-verified] for the run; why [unverified]
- The 2.51 path read for it: the state's `OnQuickHackDistraction` (31382)
  sets `CanTriggerStim` and `EndMalfunction` as the action's id, notifies;
  `Device.OnPerformedAction` (75107) broadcasts the area effect matching
  the action (`IsMatching`, 124330: its record id, its class, or the
  effect's `areaEffectID`) from the effect's `stimSource` node, else the
  device's stim target, with `SetSingleActiveStimuli` (76624), the device
  its source; a target with no `StimBroadcasterComponent` sends nothing.
  A vending machine's state adds only its hack count
  (`VendingMachineControllerPS.OnQuickHackDistraction`); tandem's test
  action is built as the machine's own (`MalfunctionClassHack`, its
  distraction duration, V the executor), without the wheel's interaction
  (so not illegal: no `IllegalAction`, as a quickhack's). No difference
  found that keeps the broadcast in. [2.51-offline] Now logged at debug:
  the action performed with a stimulus and its matching effect's index
  (`Device.OnPerformedAction`), the broadcast (type, reach, life, from
  which object, whether it has a broadcaster, its investigation points),
  and per NPC a device's stimulus at the event gate
  (`ShouldEventBeProcessed`) and its verdict (`ShouldStimBeProcessed`:
  listed or not, the reaction after). The scenarios go back to H10's
  machine (`h10`) and require an investigation point (`query … device X
spots`).
- **Two of one squad, one lane.** pair-device-distract-guest at H10
  (2026-12-21 03:05, `.cache/scenarios/pair-device-distract-guest-030416-on-a`):
  the host replayed the guest's distraction (from the vending machine, its
  one investigation point, as its own hack: `devices: E broadcasts Distract
over 12 m … from VendingMachine, 1 investigation point(s)`), both host
  NPCs (one squad, 7.78 m off, on the landing at z 123 like the stim
  source, -1394.65 1275.73 123.20, 6.2 and 6.8 m from them) took
  `DeviceInvestigate`, and from 5.4 s their walks read pathfinding failed
  true and false in turn, nobody else moving within 6 m: neither walked.
  On the guest, its first NPC's path was found at 5.6 s and the second's
  failed at 5.8 s, the first walked 7.61 m. So two movers of one game for
  one lane: each new path frees its old polygons and flags its own
  (§13.205's `0x1408dc4a8`), and two that ask in turn can keep failing each
  other. The host listed 24 NPCs (the street's, the proxies, its own).
  `ListInvestigators` listed ours only (no proxy) and of each squad the
  nearest from then (core `devices::ListedInvestigators`, since removed).
  [2.5-verified] for the run; the livelock [inferred],
  refuted below
- **One listed walks no better.** With only a squad's nearest listed
  (`anya-t3` `.cache/scenarios/pair-device-distract-101916-on-a`,
  `-123501-on-a`, `pair-device-distract-guest-102109-on-a`), the lone
  investigator's walk still read pathfinding failed true (in 102109 true
  and false in turn), no other mover within 6 m of the stim source, and it
  never walked. The host's crowd stands on the same two spots every run:
  the one 6.959661 m from the stim source (7.78 m from the machine, a
  walk of 9.12 m) failed in 074113, 101916 and 123501 but walked in
  guest-123643; the one 6.377441 m off walked in 074113 (listed with its
  squad mate, to 2.36 m) and failed in turn in 030416. Both are 7.78 m from
  the machine, so the nearest-of-squad rule kept the first, whichever could
  walk; the partner's crowd 11 m out (9.8 and 11.1 m, walks 12.2 and
  12.4 m) failed in 074113, 101916 and 123501 with both or one listed. So
  the failed path is no race between squad mates, and the squad's own
  ticket (`Tickets.Investigate`) already picks its walker:
  `ListInvestigators` lists every NPC of ours again, as the hover does.
  [2.5-verified] for the runs; why a path fails from a spot [unverified]
- **The partner's crowd behind ours.** Its two stood 11 m out on the
  partner's V's side, 1 m from ours, so 3 m behind the host's crowd (8 m
  out), whose NPCs stand there as proxies, in the lane to the stim source.
  Its walk failed in every logged run (074113, 101916, 123501, guest-102109,
  guest-123643: pathfinding failed, 0.12 m moved), with one or both of the
  squad listed, while the host's crowd, nothing ahead of it, walked in 2 of 5. `device crowd` takes a start turn (`TURN`); both scenarios stand the
  partner's crowd 8 m out, 90° round from ours. [2.5-verified] for the
  runs; the proxies as the lane's blockers [inferred]
- **The host's crowd by the two Vs.** With the partner's crowd 90° round
  it walked (5.55 m nearer, pair-device-distract-guest-133643), and the
  host's two took `DeviceInvestigate` at 3 s from the guest's hack as from
  its own (the 16 others with no reaction data are the street's, as in
  every run). Both host walks read pathfinding failed true and false in
  turn every 30 to 80 ms from 5.2 s, no other NPC moving within 6 m, then
  no move at 5.8 and 6.0 s (`DestinationReached` at 0 m left): neither set
  off. Their lane from 8 m out on our V's side (west of the machine) to the
  stim source passes 1.5 m from our V (h10, -1397.31 1278.07) and 1.8 m
  from the partner's puppet beside it; the partner's crowd's lane, 90°
  round, passes neither, and walked. Both scenarios stand the host's crowd
  90° the other way. [2.5-verified] for the run; the Vs as the lane's
  blockers [inferred]
- Used: core `devices::PrimeSeconds`, `GlitchIsTheHacks`, `Devices.reds`
  `RunHack`, `RunPrimed`, `ListInvestigators` (the living NPCs within the
  stimulus range added to the device's list, the action 0.3 s later, the
  list, the range and the NPCs in it logged), `LookersReport`, `WatchWalks`,
  `SquadMember`; `Proxies.reds` (the ticket's choice); `devices.md`, "Who
  comes to look", "One glitch".

### 13.210 Where the world places traps (mines) and sniper nests: Dogtown's sectors, exact (2026-12-05, read in the 2.50 archives: quest phases, then the streaming sectors with `tools/archive/sectors.py`)

Source: `~/.cache/tandem/archive/files` (the gamedata files `tools/archive/scan.py`
decompressed); pair-devices-mine (`find_spot mine 10 40`: no mine at any
fixture or the 16 pins nearest the test field, 2026-12-05); the sectors:
`task re:sectors -- nodes --near -2100 -2450 900 --block ep1 --class
ExplosiveTriggerDevice --class SniperNest` (1853 of Phantom Liberty's 2186
sectors), the base game's 4016 within the same 900 m scanned too (each
sector's box from the two blocks' `all.streamingblock`).

- **Mines placed in Dogtown** (Phantom Liberty's sectors; 90 nodes of
  class `ExplosiveTriggerDevice`, the class their template builds; the
  node itself a `worldEntityNode`): open-world ones: a loot stash's laser
  trip mine (`…/monument_av_loot_prefab3GIXYWQ/ep1_ls_ma_15_…/ep1_ls_ma_15_devices_prefabH4BIKNY/laser_trip_mine_prefabDCHFXZQ`)
  at **(-1758.63, -2416.44, 30.59)**, yaw 135, sector
  `ep1\exterior_-28_-38_0_0`, 104 m from the `dogtown` fixture;
  `sa_ep1_304`'s six proximity mines (-1657 to -1671, -2436 to -2450, z
  66 to 78); `cbj_ep1_06`'s three laser mines at (-2074.72, -2520.36,
  24.36); four laser mines named as a devices prefab's (`laser_trip_mine`,
  `_001` to `_003`) at (-2411.53, -2450.23, 0.57) to (-2418.61, -2415.58,
  7.00), `exterior_-38_-39_0_0`, no node ref; fields of proximity mines at
  (-2160 to -2203, -3024 to -3083, z 111 to 115) and (-2264 to -2282,
  -2909 to -2923, z 123). Quest ones: `q303` (tunnels, tower floor),
  `q305` (-2715 to -2772, -2451 to -2496), `mq305`'s lab (z -18),
  `mq306`, `q302`, `we_ep1_05`, `sts_ep1_04`, `sts_ep1_07` (the 22 at
  -2715 to -2772 by `q305_04`'s marker "mines and turrets" among them). The base
  game's sectors within 900 m: two (Coastview's `ma_pac_cvi_10`, at
  (-2165.73, -2237.08, 12.05)). Positions are the node data's, exact; a
  node in a quest's prefab variant may be hidden in the game.
  [2.5-untested]
- **`loc_ma_ij_02`'s trap is in no sector**: its phase names it by the full
  ref `$/03_night_city/c_pacifica/combat_zone_prefab7R6T4VY/boulevard_av_prefabNHSIFOY/loc_ma_ij_02_prefabSVY6V6I/…/laser_trip_mine_001_prefabEZOM3DY`
  (the base game's combat zone prefab; Dogtown's sectors are
  `combat_zone_prefabUEX7DCY`'s), and no sector of either block within 900
  m holds that ref or its hash. [2.5-untested]
- **One sniper nest is placed**: `SniperNest` (template
  `ep1\gameplay\devices\sniper_nest\sniper_nest.ent`) occurs once in all
  2186 Phantom Liberty sectors: `q303`'s, atop a tower at **(-1864.96,
  -2315.96, 345.27)**, yaw 91 (`exterior_-30_-37_5_0`); `we_ep1_17` has a
  nest's trigger and guard area at (-2310.88, -2918.46, 117.47) in a quest
  sector, no nest node: a quest spawns its own. The open world places
  none. [2.5-untested]
- **The format** (sectors, their node data, an entity template's class):
  `tools/archive/sectors.py`'s docstring. A node's ref hash in the node
  data is the FNV-1a 64 of the ref as written (49 of 49 matched in
  `exterior_-28_-38_0_0`; templates and debug names agree with each
  node's class). [2.5-verified] for the format, read from the files

- Only quest phases and scenes name `ExplosiveTriggerDevice` (23 files,
  `questDevice_ConditionType.deviceControllerClass`); their node refs put
  the traps in a minor activity's `devices` prefab:
  Dogtown's `$/03_night_city/c_pacifica/combat_zone/boulevard_av/loc_ma_ij_02/…/loc_ma_ij_02_devices/laser_trip_mine_001`
  (the open-world point of interest
  `ep1/points_of_interest/minor_activities/investigative_testing`, its
  phase waiting on the trap), the Badlands'
  `$/03_night_city/se1/loc_ma_bls_ina_se1_08/…_devices/proximity_mine_001`
  (Regina's `ma_bls_ina_se1_08`; also in `sq027_switch_camp_variants`),
  and quest-only ones (`mq062`'s escape, `q003`'s factory, `q303`,
  `q305`, `mq305`, `mq306`). [2.5-untested]
- The trap entities' templates (five `.ent`, named by no path met:
  `877bd721042f0aa7`, `af20a9dba6f2ab2a`, `d9f8fba55f7befd3`,
  `7ea668613cfca733`, `711f302f6aba0738`) use
  `base\environment\decoration\misc\weapons\mine\proximity_mine_diodes.mesh`;
  four are Phantom Liberty's. The archives' dependency tables are empty;
  the sectors name them (`af20a9dba6f2ab2a` is
  `base\gameplay\devices\explosives\proximity_mine_lethal.ent`; the others
  in Dogtown: `laser_trip_mine.ent`, `_med`, `_long`, `proximity_mine.ent`,
  `q303_tunnel_mine.ent`). [2.5-untested]
- Used: `tools/scenarios/placed.txt` (stands 21 to 25 m from four
  open-world mines, one 49 m from the nest), which `find_spot` tries
  before Dogtown's pins of every sort (`SPOT_DISTRICT=dogtown`):
  `pair-devices-mine`, `pair-remote-nest`. Next: `find_glass`
  (`pair-glass`, `glass-guest`, `glass-latecomer`) could take its spots
  the same way; `break_prop` (`props-*`) finds no dynamic entity because
  the city's dynamic props are world nodes, no entity (§13.171; the
  sectors within 100 m of the test field: 1866 instanced destructible
  mesh node setups, 172 `worldPhysicalDestructionNode`, 5
  `worldDynamicMeshNode`, none an entity).

### 13.220 A native no script declares: no parameter in the RTTI, its handler reads its frame (2026-12-05, the live RTTI dump of 2.50 and disassembly of its exe with `tools/re`; not run)

- **No signature in the RTTI**: of `entPhysicalBodyInterface`'s natives,
  those the game's scripts declare have their parameters and result
  (`AddLinearImpulse(impulse: Vector4, originInCOM: Bool, offset: Vector4)`,
  `IsSimulated() -> Bool`); the others have none (`GetLinearVelocity`,
  `SetLinearVelocity`, `GetMass`, `SetIsSleeping`, `SetSimulationFilter`,
  `GetAngularVelocity`…: `params` empty, no `returns`, in the dump's
  `.cache/re/rtti.json`). The scripts' bundle gives a native its
  signature. So `Red::CallVirtual` (RedLib's `CallFunctionWithArgs`:
  parameters plus result must equal its arguments) refuses every one of
  them, every time: `TandemObjects.SetBodyVelocity` failed on the first
  push (state `prop velocity`, boss-sasquatch and pair-glass
  2026-12-05), `GetLinearVelocity` never read a node body (no node touch
  found), `SetSimulationFilter` and `SetIsSleeping` never held one.
  [2.5-verified]
- **The handlers read their frame all the same**: `SetLinearVelocity`
  (`0x142998948`) takes one parameter off the frame by its opcode
  (`movzx r8d,[code]`, the opcode table at `0x143b3bd30`, into a 16-byte
  local: x y z read), skips the end opcode (`inc qword [rdx]`), then queues
  the change on the body's proxy (`+0x40`) and actor (`+0x44`), a command
  of 12 bytes kind 4 (`0x140613258`); `SetIsSleeping` (`0x14299888c`) one
  byte, kind 0xD; `SetSimulationFilter` (`0x142998b64`) 16 bytes, kind
  0x20. `GetLinearVelocity` (`0x142998270`) and `GetMass`
  (`0x142998374`) read no parameter (skip the end opcode) and write their
  result to the call's result pointer (`r8`: three floats; one float) when
  it is not null. `InternalExecute` (`0x1401b8e98`, hash 404169501, RedLib's
  call with a frame) hands a native's handler the context, the frame, the
  result pointer and its type as given (`rtti::Function::InternalCallNative`,
  `0x140278c10`). So a frame of param opcodes (27, then the argument's
  type and address) and the end opcode (38), as RedLib builds one, calls
  them with their real arguments: the plugin's `CallNative`
  (`plugin/src/engine/nodeprops.cpp`). [2.5-untested]

### 13.222 An entity's breakable part: its pieces are its destruction component's actors; how a lamp post breaks (2026-12-06, Ghidra and disassembly of the 2.50 exe, live read of instance c with `tools/re`, read-only; the props-break-host logs)

- **What `glass part` broke and nothing read**: a lamp post
  (`ElectricLight`) near the test field has 1 to 3 bodies a script reaches
  (its `PhysicalMeshComponent`s, kinematic, and a collider) and one
  `entPhysicalDestructionComponent` named `desctructible_pole`, which is
  no mesh component (`extends IVisualComponent`, `final.reds (2.50):288891`).
  `TriggerDestruction(20)` on it (with `FF_TriggerDestructionEvent` in its
  mask, §13.90) broke it: `PhysicalDestructionEvent` came, the light's
  state went `broken` (`ElectricLight.OnPhysicalDestructionEvent` only
  disables the device); its meshes and collider stayed where they stood,
  kinematic (props-break-host 2026-12-06, 8 lamp posts). The pole is the
  destruction component's own mesh. [2.5-verified]
- **Its body**: the RTTI lists `CreatePhysicalBodyInterface()` on
  `entPhysicalDestructionComponent` (`0x142997c00`, hash 1392061280; no
  script declares it, no parameter in the RTTI, §13.220): its handler
  reads one parameter (the actor index) off its frame and makes an
  `entPhysicalBodyInterface` of the component's proxy id at **+0x310**
  (`lea rdx,[rdi+0x310]` at +0x54) and that index (`0x142993fb0`: proxy at
  +0x40, actor at +0x44). `IsFractured()` (`0x142997cc0`) is bit 1 of
  +0x336; `TriggerDestruction` (`0x142997cd8`) queues an
  `enteventsTriggerDestructionEvent` (proxy +0x40, velocity +0x44) to the
  component. [2.5-untested]
- **Its actors: the whole, then its pieces**: the proxy (vtable
  `0x143099d10`) answers `PhysicsProxy_GetNumActors` (§13.213) by
  `0x141932d9c`: 0 when +0x388 bit 3 is clear, 1 (the whole) while bit 2
  is clear, else the count at +0x164. Read live round the test field
  (instance c, 62 components, none fractured): +0x388 `0x4a148` or
  `0x5a168` (bit 2 clear: one actor), +0x164 48 for a pole, 5 to 100 for
  the others. So a script body of piece `i` after the fracture is that
  proxy's actor `i`, through the same body natives as a mesh's.
  [2.5-untested for the pieces' bodies]
- **How vanilla breaks one**: no script; the proxy's own destruction
  params, read live: a pole (and `PhysicalDestruction0282`) `simulationType`
  Kinematic, `enableImpulseDamage` 1, `impulseToDamage` 0.075,
  `contactToDamage` 25, `damageThreshold` 1, `damageEndurance` 1,
  `turnDynamicOnImpulse` 0, debris timing out after 20 to 50 s,
  `visualsRemain` 1, `fractureFieldMask` FF_Default; the other kind near
  the test field (`PhysicalDestruction1450`) 1, 10, 1, 10, debris 3 to 4 s.
  A car's contact (25 per unit) or an impulse of about 13 N·s breaks a
  pole: its fracture frees pieces as the proxy's actors, the whole never
  turning dynamic. [2.5-untested]

### 13.312 World node props on 2.51: the attach and detach wrappers inlined, each class's own hooked; the actor count by the proxy's object (2026-12-09, capstone and Ghidra of the 2.51 exe 3.0.88.65183, offline; not run)

- **`WorldNodeInstance_Attach`/`_Detach` are gone** (hashes 3515291207,
  3473806907): their bodies are inlined in three callers
  (`0x140E7D824`, `0x140E9FA00`, `0x140E9FBC0`), unchanged: state +0x8C
  |= 0x84, the instance's vtable slot 0x168, then (& ~4) | 0x30; the
  detach: while 0x20, |= 0x88, slot 0x170, &= 0xD7, then +0x8D |= 4. So
  bit 0x04 of +0x8C is set exactly while the class's own attach runs.
  [2.51-offline]
- **Each prop class's own attach and detach have hashes** (vtable
  `0x1446A2D30`, `0x144579F30`, `0x14469D550`, no jump stub; the same
  hashes on 2.50): `worldInstancedDestructibleMeshNodeInstance` 3963887076
  (`0x141801260`) and 3903528408 (`0x141801830`),
  `worldDynamicMeshNodeInstance` 1233000486 (`0x140F21130`) and
  1183651866 (`0x140F21580`), `worldPhysicalDestructionNodeInstance`
  1000610741 (`0x1417C0790`) and 944970665 (`0x1417C0CA0`). None of them
  writes +0x8C bit 0x04. `engine/nodeprops.cpp` hooks those six and notes
  an instance of exactly that class whose bit 0x04 is set after its
  attach. [2.51-offline]
- **Their reads**: the instanced attach checks its proxy (+0x160, at
  +0x11E) and reads its node's count (+0xC4, at +0x138) and its notices
  (+0x222, at +0x1F4); the dynamic mesh attach its proxy (+0x108, at
  +0x8D); the physical destruction attach its proxy and scene (+0x1E8,
  +0x1EC, at +0x22A); `Initialize` (624308217, `0x140F07B20`) copies the
  pose verbatim at +0x1E (+0x30, +0x40) and stores the setup's node handle
  at +0x60 (+0xFC); the destruction component's
  `CreatePhysicalBodyInterface` (1392061280, `0x1417CF250`) is inlined
  into a new 0x48-byte interface: its +0x310 into the body's +0x40
  (+0x6C, +0xA7), the actor into +0x44 (+0xB7). Every RTTI size and
  property offset the feature names is 2.50's. [2.51-offline]
- **The hit listener** (1292248277, `0x1417FDAA0`, 0x715 bytes; the
  listener's vtable slot 2 at `0x1446A2F48`): the same logic as §13.213
  and §13.215 (woke +0xD8, present +0xF8, controller +0x68 and its
  +0x118/+0x11C/+0x124/+0x128, the break's return before any impulse,
  the impulse only when +0x1C ≥ 0, r9 never read). [2.51-offline]
- **`PhysicsProxy_GetNumActors` is gone** (1627852665), inlined
  everywhere: a lookup of the proxy's object (the manager at
  `0x145205488`, `0x1406A3B20`) then its vtable +0x48. The ragdoll's
  apply (352523151) inlines it so; hash 1570510966 (`0x1406B3E80`) is
  that lookup, its handle let go before it returns the object. The
  feature counts by that lookup and +0x48. [2.51-offline]
- Body natives (`GetLinearVelocity`, `SetLinearVelocity`,
  `SetIsSleeping`, `SetSimulationFilter`, `IsSimulated`, `IsKinematic`,
  `GetTransform` 2774868580 `0x1417D1D20`) read +0x40 and +0x44 as on
  2.50. [2.51-offline]

### 13.343 A vending machine's sale: what drops, from where, on whose game (2026-12-11, the 2.51 scripts read; not run)

- **The purchase** (`VendingMachine.OnDispenceItemFromVendor`, the
  machine's screen): money checked against `MarketSystem.GetBuyPrice`,
  then after the device's purchase time a `VendingMachineFinishedEvent`
  (`isFree` false) whose handler queues a `DispenseRequest` (owner the
  machine, `shouldPay` true, the item, `RandomizePosition`: its
  `itemSpawn` slot ±10 cm) to `MarketSystem` and plays the fall's sound
  (`PlayItemFall`: the vendor component's item fall, an ice machine's
  or a gun machine's own). [2.5-untested]
- **The drop** (`MarketSystem.OnDispenseRequest`): takes the price from
  `GetPlayer` (the game's own V), then `Vendor.DispenseItemFromVendor`:
  the item out of the machine's stock, given to the machine and dropped
  by `LootManager.SpawnItemDrop(machine, item, position)`, a
  `gameItemDropObject` (a `gameLootObject`) on that game alone.
  [2.5-untested]
- **Free drops**: a quest's (`DispenseFreeItem`, `DispenseStackOfItems`),
  a hack's (`HackedEffect`: the hacked count, `isFree`) and an ice
  machine's five cubes go the same way with `shouldPay` false; a
  `VendingTerminal` drops its own `SpawnItemDrop` from its own event,
  outside `MarketSystem`. [2.5-untested]
- Used by `Loot.reds` (`loot.md`, "A vending machine's sale"): a paid
  dispense is a shared world item; another game's copy of the machine
  drops it with the same `SpawnItemDrop` and `PlayItemFall`.

### 13.352 A device's state is always there: the world's own for a placed device never visited, a class default for an id it lacks (2026-12-14, disassembly of the 2.51 exe 3.0.88.65183 and its RTTI dump, offline; not run)

- `gamePersistencySystem.GetConstAccessToPSObject` (native `0x141C9A650`)
  logs and returns nothing only for an undefined id or an empty class
  name; otherwise it calls the state lookup `0x141C9E6F0(system, out, id,
class, create = 1)`: the id's entry found or inserted in the map at
  +0x48 (`0x141CA7780`, the find-only `0x141CA7710` when create is 0);
  an entry with serialized data (+0x79 bit 1) is read back
  (`0x141CA9800`), and with none the class's object is made
  (`rtti::ClassType::CreateObject`, `0x141C9E97F`) with the id at +0x48.
  It never answers null for a valid id and class. [2.51-offline]
- Where a placed device's data comes from without a visit: each streaming
  world names `persistentStateData` (+0xA8, a
  `gamePersistentStateDataResource`, one `DataBuffer`), `deviceResource`
  (+0xC0, `gameDeviceResource`) and `deviceInitResource` (+0xD8) (RTTI,
  `worldStreamingWorld`): the world's devices' states compiled with it,
  which is what lets the game's own scripts reach far devices' states
  (device links, `ProcessUnstreamedLiftMovement`) before they stream in.
  That this buffer fills the map's entries at a world's load is inferred
  (the loader not traced). [2.51-offline, inferred]
- So a guest's word on a device its host never visited finds the host's
  state of it (its world's initial one) and is applied there; the "no
  state for it here" branches of `Devices.reds` (`OnRequested`, `OnHostWord`,
  `OnAsked`) cover an id the world lacks, which gets a fresh default
  object (a dynamic id is never followed: `Follows`). Answers §13.30's
  "To verify" item 2, never-visited half. [2.51-offline]

### 13.391 A quest's forced attitude on a camera or turret, against a player's turn (2026-12-15, the 2.50 quest data and the 2.51 scripts read; offline, not run)

- **The same flag.** `SensorDeviceControllerPS.m_isAttitudeChanged` (persistent,
  `IsAttitudeChanged`) is set by three paths (final-2.51.reds): the entity's
  `SensorDevice.OnQuestForceAttitude` (135698: `ClearInitialAttitude`, the
  attitude group from the action's `prop.first`, then the flag), and its
  `SetDeviceFriendly` (136101) and `SetDeviceNeutral` (136071), both from
  `OnSetDeviceAttitude` (the `SetDeviceAttitude` action: Friendly Mode, a
  breach's daemon; group the player's, or neutral to it). It is cleared by the
  state's `OnSecuritySystemEnabled` (138096).
- **Distinct sources.** The quest's comes through the state's
  `OnQuestForceAttitude` (138259, `protected final`, an `EntityNotificationType`:
  sent on to the entity when the group is a valid name), the player's through
  the state's `OnSetDeviceAttitude` (138252; `SurveillanceCameraControllerPS`
  overrides it and calls super, 149327; the turret's and the sniper nest's
  states inherit it).
- **Who uses it.** 33 files of the 2.50 quest and scene cache name the action
  `QuestForceAttitude`: q000 (the VR tutorial), q108 (scenes 14a, 15b, 15c),
  q112 (03 infiltration, 06 abduction, encounter bugfixes), q113 (12 CEO floor),
  q114 (02 main attack), q115 (05 jungle, 07 netrunners' nest, solo nest, solo
  smasher), q116 (smasher), mq015 (02 restaurant combat), mq062 (hook, escape
  final choice), q301 (its phase, border combat, 06a shuttle arrival scene),
  q302, q303 (06b paradise technical, 07b lobby combat), q304 (car retrieval and
  its loading area, inner and outer garage), q305 (03 ambush), the Dogtown
  combat zone gate. The groups they name include `hostile`, `neutral`,
  `friendly` and `player`.

### 13.394 An ad screen's pick and its loop: native, no handle a script or the session can set (2026-12-20, the 2.51 RTTI dump and final.reds 2.51 read; offline, not run)

For `parity.md` row 9's "the ad screens' pick" (inventory 68).

- **Two kinds of screen.** A placed ad is a world node,
  `worldAdvertisementNode` (a `worldStaticMeshNode`, 200 bytes): `format`
  (`AdvertisementFormat`), `adGroupTDBID` (an `AdvertisementGroup` record),
  `enableOverride`, `adOverrideTDBID`, `adVersion`, `glitchValue`,
  `lightsData`. Its instance, `worldAdvertisementNodeInstance` (496 bytes),
  has no RTTI property and no function. A device's screen (billboards,
  vending machines, `LcdScreen`s with ads: final.reds 489751, 203596, 495440, 510873) is an `AdvertisementWidgetComponent` (816 bytes) with the same
  fields at +688 (`format`), +692 (`adGroupTDBID`), +708 (`enableOverride`),
  +712 (`adOverrideTDBID`), +720 (`adVersion`), +724
  (`useOnlyAttachedLights`) and one function, `GetLocalizedDescription`;
  scripts hold it as a bare `IComponent` (`m_advUiComponent`) and never read
  it. [2.51-verified offline: RTTI dump]
- **The pick.** Both name a group, not an ad (unless the node's own
  override is on); which of the group's `Advertisements` plays, and where
  its video loop stands, is decided inside the widget's native code: no
  property, no event, no script callback carries the chosen ad or the
  loop's time. The script side has only `AdvertisementGroup_Record
.Advertisements`/`IncludedGroups` (static TweakDB data). [2.51-verified
  offline: RTTI dump and scripts]
- **What sharing would take.** A device's screen could be made to show one
  ad on every game by writing `enableOverride` and `adOverrideTDBID` on its
  component before its widget spawns (Codeware reflection), from the host's
  word, but the host's own pick is unreadable to say; world nodes (most of
  the city's screens) are static data the instance does not expose. The
  loop's phase lives in the video player, unreached. Not built: the pick
  stays each game's (parity.md). [2.51-static]

### 13.399 A dynamic mesh node's body filter: no getter, a property path that may read it (2026-12-20, Ghidra of the 2.51 exe 3.0.88.65183 and its RTTI dump, offline; not run)

Why held dynamic mesh debris keeps its collisions (`prop held colliding`,
`pair-devices-barrel`, 2026-12-16 sweep): `NodeHold` zeroes a body's
simulation filter only when it can put the node's own back, and a
`worldDynamicMeshNode` names none.

- **No getter on the body.** `entPhysicalBodyInterface`'s natives (RTTI):
  `SetSimulationFilter` (`0x1417d2eb0`) and `SetQueryFilter`, no reader.
- **Where the filter is.** The node (`worldDynamicMeshNode`: `startAsleep`,
  `isDebris`, `initialGuess`, navigation settings) and `worldMeshNode`
  carry no `filterData`. Its bodies come from its mesh: `CMesh.parameters`
  holds `meshMeshParamPhysics.physicsData` (`physicsSystemResource`: bodies,
  each `collisionShapes`, each a `physicsICollider` with its own
  `filterData`, so a filter per shape) or, cooked,
  `meshMeshParamCompiledPhysics.collection` (`physicsDeferredCollection`,
  no RTTI inside). A body whose shapes differ has no one filter to put
  back; `SetSimulationFilter` writes every shape (below).
- **The property path.** The setter reads its `physicsSimulationFilter`
  and calls `0x14069ecd0(proxy id, body +0x44, shape 0xFFFFFFFF: all, code
0x20, the filter, size 0x10)`: queued, or at once through the proxy
  object's vtable +0x58. The matching reader is `0x1406b4190(object, proxy
id, body, shape, code, out, size)`: a queued write of that code first,
  else the proxy object's vtable +0x50 (`IsQueryable`, `0x1417d2560`, reads
  code 0x29 through it). Whether the physical system proxy's +0x50 answers
  code 0x20 (a shape's filter) is not read: the exe has no C++ type names
  to find that class's vtable offline, and a live object (`kLookup`,
  research §13.312) needs the game.
- **Settled offline** by §13.421: every proxy class's +0x50 answers code
  0x20 (a shape's `getSimulationFilterData`) and 0x19 (its shape count);
  `NodeHold` reads and puts back the body's own filter.

### 13.425 A body's filters put back shape by shape: the setter's property write with one shape named (2026-12-21, capstone and Ghidra of the 2.51 exe 3.0.88.65183, offline; not run)

Why `pair-devices-lift-paused` (2026-12-21, a build with §13.421) still
held node aa85aa1b1f5c7a6f colliding (part 3; five bodies in a row at
-1440..-1434 1890 19.3/19.5, under H11): its node named no filter before
the read either, and the read refused it; which step was not logged
(`NodeHoldWhy` names it now), and its sector is not in the offline cache.
The likely one: an instanced node's `filterDataSource`
(`physicsFilterDataSource`: Parent 0 = Component, Collider 1 = Body)
Collider takes each collider's own filter, so its node's `filterData`
(null there) is not its bodies', and a body of several colliders has
shapes whose filters differ, which §13.421's read refused (one filter for
`SetSimulationFilter`). [2.51-offline]

- **The write `SetSimulationFilter`'s native makes** (`0x1417d2eb0`,
  3210159423, 0xCF bytes): a write batch begun on its stack (0x18 bytes:
  the proxy's queued writes, a record, the proxy) by `0x14069f560`
  (1210388152; `(batch, proxy) -> batch`, +0x61), then `0x14069ecd0`
  (1403400784, +0x9E): `(proxy, queued, record, actor (body +0x44), shape
0xFFFFFFFF, code 0x20, the filter, size 0x10, false)`: queued
  (`0x1406b4320`, the record's chain) when the proxy has queued writes,
  else at once through the proxy object's vtable +0x58; then, a record
  begun, `0x1406b3ee0` (1157372833, +0xB1): `(the record's proxy (its
first u32), record)` publishes it in the manager's table (+0x122018,
  by the proxy's low 16 bits). [2.51-offline]
- **One shape named sets that shape alone.** The applier's code 0x20
  (`0x1406f106f`): `getNbShapes` (+0xC8); a shape below it: `getShapes`
  of one from it (+0xD0) and its `setSimulationFilterData` (+0xA0); else
  0xFF: every shape in turn. [2.51-offline]
- **Built** (`engine/nodeprops.cpp` `WriteShapeFilter`, `NodeHold`): a
  body whose shapes differ keeps each shape's filter and gets each back on
  its own shape at its release; one on every shape still goes back through
  `SetSimulationFilter`. `OwnFilter` refuses a node whose source is its
  colliders. Checked at load with the read: the four functions by digest
  and the native's three calls (`task engine:check` reads them on the
  exe); not measured, such a body is left colliding with its reason. To
  see in game: `pair-devices-lift-paused`, `pair-remote-camera` with no
  `prop held colliding`; the props report's `held bodies' filters on: N
read (M shape by shape), 0 not`. [2.51-offline]

### 13.428 A physical destruction node's piece let go has no actor: every read and write of it fails, its pose reads the origin (2026-12-21, Ghidra of the 2.51 exe 3.0.88.65183; `pair-remote-turret` on instance a, its log; offline otherwise)

Why `pair-remote-turret` (2026-12-21 12:51, host, instance a) met
`prop held colliding` on node b8ce50e0bfee244c part 7 ("its shape count
was not read; its levels name no one filter"): the host's piece 7 moved
as ours at 12:51:01, was "gone here: no rest told" at 12:51:02 (its pose
read the origin), a push on it was refused ("no body here") at 12:51:04,
and 36 ms later the partner's move of it was held all the same (`Hold`
took `BodyOf`, not the gone test) and its filter read failed.

- **The destruction proxy's piece actors** (vtable `0x14448EBA0`): its
  pieces' count at +0x164 (the actor count, +0x48 `0x1406BC6E0`: 0 with
  flag bit 3 of +0x388 clear, 1 unfractured (bit 2 clear), else +0x164),
  each piece's `PxRigidActor*` at `[[this+0x1E0]+piece*8]`. The property
  read (+0x50, `0x1406BC710`) answers codes 0x18, 0x0E and 0x0C without
  it; any other code on a null actor returns false (so the shape count,
  code 0x19, and the pose, code 3). The write (+0x58, `0x1406BC870`)
  hands a code to the applier only for a non-null actor and returns 0
  otherwise: `SetSimulationFilter`, `SetIsKinematic` do nothing to such a
  piece. A piece's own data (0x38 bytes each at +0x158; its group at
  +0x36, the groups of 0x78 bytes at +0x188, count +0x194, their actors
  first) outlives its actor. [2.51-offline]
- So a piece our world let go (debris released) has no actor: it touches
  nothing, its pose reads the origin (the script's `TandemPropSync.Gone`)
  and its filter cannot be read, nor needs to be. `Props.reds` `Hold` and
  `Freeze` now hold nothing for a body gone here. [2.51-tested] (the log)
- A piece can also have an actor and no shape: its shape count (code
  0x19) reads 0 (`pair-crowd-crossings`, 2026-12-21, partner: node
  7a5b012e2573c95f part 8, the node broken again at the join, the
  host's rest of that piece put on it). A PhysX actor collides only
  through its shapes, so it touches nothing: `engine::NodeHold` holds it
  kinematic, nothing zeroed. Whether its shapes come later (a piece not
  made yet) is not known: read again while held, once a second at most
  (`engine::NodeRecheck`), they are zeroed if they come. [2.51-tested]
  (the log)

### 13.414 Seeing through another camera with no takeover object: what the camera takeover does to V, and what the targeting reads (2026-12-20, final.reds 2.51 read; offline, not run)

For a partner's optics (`remote-views.md`, "Through a partner's optics"):
a V looks through a camera body of ours at the partner's eyes, with no
device under `TakeOverControlSystem`.

- **What the takeover does to V** (final.reds 2.51): `RegisterSystemOnInput`
  (133822) applies `GameplayRestriction.NoCameraControl` and listens to
  `CameraX`, `CameraY`, `CameraMouseX`, `CameraMouseY` (and the Jcms and
  gyro axes, `DeviceAttack`); `EnablePlayerTPPRepresenation` (133993)
  queues `ActivateTPPRepresentationEvent` on V, calls
  `AudioSystem.SetBDCameraListenerOverride(true)` and starts the
  `camera_mask` effect (not for a sniper nest); undone with
  `DeactivateTPPRepresentationEvent` (unless V sits in a car whose
  third-person camera is on), `SetBDCameraListenerOverride(false)`,
  `camera_mask` stopped. tandem copies all but `camera_mask` (a camera's
  overlay, wrong on a person's eyes) and adds `NoMovement` (the takeover's
  V never walks: its camera is elsewhere). [2.5-untested]
- **Its look-around** (`OnAction`, 134026): an X axis's value times 0.10
  for a mouse (or Jcms), 3.50 for a stick, divided by `|ZoomLevel|`
  (`PlayerStateMachine.ZoomLevel`), clamped to ±180 and queued on the
  controlled device as `TCSInputXAxisEvent` (the sign of `-value` turned
  back: `value * modifier`); a Y axis the same, negated
  (`TCSInputYAxisEvent`). The device turns itself; which way a positive
  value turns is the device's code, not read. tandem's own camera takes
  V's own first person's scale instead since 2027-01-02 (§13.670). [2.5-untested]
- **The proxy executor is a camera's alone**: `GameObject.
TryGetControlledProxy` (13170) returns the takeover's object only when V
  wears `NoCameraControl`, a device is controlled and it is a surveillance
  camera; `ProcessRPGAction` (26588) makes it the action's proxy executor
  (where a quickhack is cast from), and `IsPlayerReachablePrereq` (312207,
  an NPC's path to V) measures from it. With no takeover object, an action
  has no proxy: its executor is V. [2.5-untested]
- **The targeting look-at**: `TargetingSystem.GetLookAtObject` and
  `GetLookAtPosition` (128521, 128525) are native; no script moves the
  look-at's origin during a takeover, V stays the controlled object
  (§13.182), yet V scans and quickhacks what the camera shows: the engine
  casts from the active camera, presumably, not from V's head. Whether a
  free camera of a script's (`simple_free_camera.ent`, a
  `gameCameraComponent` activated) counts as that camera is not known:
  measured each second while looking (`Optics.reds` `CheckAim`, `optics
own eyes`). [native]
- **The body the camera stands in is a target like any other**: through a
  partner's eyes (the camera 0.3 m ahead of them), `GetLookAtObject(V,
true, true)` answered the partner's own puppet in two takes, 41 m from V
  (2026-12-24, no kept target involved: `optics hack`), and with `false,
false` an NPC body whose feet were 1.57 m from the camera. [2.51-tested]
  Whether `UI_TargetingInfo.CurrentVisibleTarget` and
  `UI_Scanner.ScannedObject` (what the HUD chooses from) answered it too was
  not logged. [native]
- **The game leaves that body out itself**: `Device.
TakeControlOverCamera` (final-2.51.reds 77889) calls
  `AddIgnoredLookAtEntity(V, device)` and `AddIgnoredCollisionEntities`
  as V takes a camera, and removes both after; takedowns ignore their
  target's look the same way (284429), an armoured vehicle itself (63858).
  The first is per instigator, the second for everyone. That it covers both
  blackboard values is not read. [2.51-offline]
- **The quickhack's range and line of sight** from a V whose camera is far
  from its body: native (the quickhack menu's own checks), not read.
  [native]

### 13.421 A held body's own filter, read: the property read answers a shape's filter for every proxy class (2026-12-21, capstone and Ghidra of the 2.51 exe 3.0.88.65183, offline; not run)

Settles §13.399 offline: `NodeHold` reads a body's filter before zeroing it
and puts it back (feature `prop filters`).

- **The read.** `0x1406b4190` (1182933946): `bool (queued, proxy id, actor,
shape, code, out, size)`; the proxy object looked up in the physics
  manager (global `0x145205488`), a queued write of the same code, actor
  and shape first when `queued` is given, else the object's vtable +0x50
  `(object, actor, shape, code, out, size)`. `IsQueryable`'s native
  (`0x1417d2560`, 2062754286) is the model: the manager (`mov rcx,[rip+d]`
  at +0x15), the proxy's queued writes `0x1406a3d10(manager, proxy)`
  (3183549718) at +0x21, the read at +0x4B with code 0x29, actor 0,
  shape 0, size 1. [2.51-offline]
- **Every proxy class's +0x50 hands its other codes to an actor's read.**
  The destruction proxy's (vtable `0x14448EBA0`, +0x50 `0x1406bc710`, 3205436849) answers 0x18, 0x0E, 0x0C and 0x23 itself, takes a piece's
  actor `[[this+0x1E0]+actor*8]` (null: false), then `jmp 0x1406f01b0` at
  +0x15B. The classes at `0x14448EC20` (`0x1406caad0`, 143726305; actors
  `[this+0x40]`, count at +0xC), `0x14448EEE8` (`0x1406cfd40`, 1885018232) and `0x14448F568` (`0x1406ed890`, 1502352370; code 0x27
  its own) bound the actor and call it. Which class a dynamic mesh or
  instanced node's proxy is was not read (`physicsProxyType`:
  PhysicalSystem, Destruction, SimpleCollider…); all four answer alike.
  None checks the actor for null below its count, like the setter's
  +0x58 path `SetSimulationFilter` already takes. [2.51-offline]
- **The actor's read** (`0x1406f01b0`, 1077026505; `(out, size, code,
PxRigidActor*, shape)`): code 0x20 at +0x428: `getNbShapes` (actor
  vtable +0xC8), false when the shape asked is not below it, `getShapes`
  (+0xD0) of one from it, then the shape's vtable +0xA8 with rdx a 16-byte
  return slot, copied to `out`; code 0x19 at +0x55A: `getNbShapes` written
  to `out` (u32). True through `mov al,1` at `0x1406f0992`. [2.51-offline]
- **+0xA8 is `PxShape::getSimulationFilterData`.** PhysX 3.4's `PxShape`
  (the game's `PhysX3_x64.dll`) in MSVC vtable order: `PxBase`'s five
  (release, getConcreteTypeName, isReleasable, its destructor, isKindOf),
  getReferenceCount 0x28, acquireReference 0x30, getGeometryType 0x38,
  setGeometry 0x40, getGeometry 0x48, the seven typed geometry getters
  0x50–0x80, getActor 0x88, setLocalPose 0x90, getLocalPose 0x98,
  setSimulationFilterData 0xA0, getSimulationFilterData 0xA8,
  setQueryFilterData 0xB0, getQueryFilterData 0xB8. The exe agrees: the
  command applier (`0x1406f0d90`, code 0x20) calls +0xA0 with the filter;
  the read's code 0x21 calls +0xB8. `PxFilterData` (four u32, a
  constructor of its own) comes back through a hidden pointer in rdx,
  `this` in rcx. [2.51-offline]
- **The bytes are the setter's.** The applier's code 0x20 splits
  `physicsSimulationFilter`'s two u64 into the four words as they lie
  (word0 the low half of `mask1` … word3 the high half of `mask2`), so the
  16 bytes read back are a `physicsSimulationFilter` for
  `SetSimulationFilter`. That writes every shape (shape 0xFF in the
  applier: each in turn), so a body whose shapes differ has no one filter
  to put back. [2.51-offline]
- **Built** (`engine/nodeprops.cpp` `BodyFilter`): the count, then each
  shape's filter, through the queued writes as `IsQueryable` does; one
  filter on every shape (at most 64), not zero (shapes that differ: put
  back shape by shape since §13.425), kept per node and instance
  (256, one held never dropped) and put back on release; a hold again
  before that write is applied reuses it (the read would see the zero
  still queued). Checked at load: the native's, the queued writes' and
  the read's code by digest, the native's two calls to them, the actor's
  read's two branches and each proxy class's hand-off by bytes. To see in
  game: `ride-traffic` and the scenarios that held such pieces with no
  `prop held colliding` (the props report's `held bodies' filters on: N
read, 0 not`).

### 13.437 A body's queued writes are keyed by code, actor and shape: a zero on every shape does not replace a put back shape by shape (2026-12-22, capstone of the 2.51 exe 3.0.88.65183, offline; not run)

Why `spectate-ride-av` (2026-12-21, instance c, 23:46:58-47:02) held node
de380ba6af1ccac3's part 1 colliding: "no filter to put back: its shapes'
read: every shape's filter is zero; its node takes its colliders' own
filters" (an instanced node, `filterDataSource` Collider). The props by the
test field (-899, 1848, 37); the same reason failed `ride-traffic`,
`pair-remote-camera`, `pair-remote-own-car`, `pair-remote-turret`,
`pair-same-spot` and `pair-shot-shape` in an earlier sweep. [2.51-offline]

- **What the log shows**: part 1 at rest on the ground at z 37.18 in the
  session before (23:46:34: it collided then, so its filters were not
  zero); the test reset put 29 props back (23:46:39.97: both parts placed,
  so zeroed, then let go 0.1 s later); in the next session, part 0 held
  twice, then part 1 touched at 1.13 m/s at z 37.2 (falling from where it
  rested) and refused. No `broke here` line for the node, no failed
  release, 22 bodies held before it (far from 256). Its kept filters were
  gone by then (a kept entry would have been used without a read), and
  §13.421's read is exact (the actor is the instance), so its shapes did
  read zero: it was let go zero. Which writes did so was not seen.
- **The queue** (`0x1406b4320`, the writer §13.425's `0x14069ecd0` calls
  when the proxy has queued writes): an entry is keyed by (code, actor
  byte, shape byte); a write whose key is already queued overwrites that
  entry's value in place, any other is appended (blocks of 4, applied in
  order at the next step). A write is dropped when its record's generation
  (+0x10) is not the manager's (+0x84). The read (`0x1406b4190`) answers a
  queued entry of the exact key, else the proxy's vtable +0x50.
  [2.51-offline]
- **So**: a zero through `SetSimulationFilter` (shape 0xFF) and a put back
  shape by shape (shapes 0..n-1) never replace each other. A release (the
  shapes' own queued), a hold (the zero appended after them) and a release
  (the shapes' own overwritten in place, still before the zero) before one
  step leave the zero applied last: the body counts as let go and touches
  nothing; dynamic and woken, it falls through the floor (the 1.13 m/s
  touch), and the next hold reads zero on every shape. A body of one
  filter (0xFF both ways) has no such order. [2.51-offline]
- **An instanced node's instances share their colliders**:
  `worldInstancedDestructibleMeshNode` has one `staticMesh` and one
  `filterDataSource` (RTTI dump), so every instance's body is that mesh's
  colliders with their own filters. [2.51-offline]
- **The instanced node's hit listener on 2.51** (`0x1417fdaa0`,
  1292248277): its break sets the instance's bit in the proxy object's
  bitset (+0x40), flag 8 at +0x37, then calls `0x141803ce0`. A break is
  logged `broke here` by the hook (§13.215); none was. [2.51-offline]
- **Also found**: a release on a node not streamed in returned before its
  kept entry was marked let go; such entries stayed held for good, and
  the 256 kept dropped the ones let go first. [2.51-offline]
- **Built** (`engine/nodeprops.cpp` `ZeroBody`, `SiblingFilters`; core
  `props::ZeroShapeByShape`, `props::FilterKeep`, `props::SiblingOf`): a
  held body is zeroed with its put back's own keys (shape by shape when
  its shapes differ); a release marks its entry let go first, streamed in
  or not; a body of an instanced node that reads zero on every shape, at a
  hold or at a release with nothing kept, takes another instance's filters
  (one kept, else up to 32 read now: as many shapes, not every one zero),
  the props report's `from another instance of their node`. No such
  instance: still held colliding with its reason. To see in game: the
  scenarios above with no `prop held colliding`. [2.51-offline]

### 13.650 A quest's Play FX node and a scene's named effects reach the entity as events (2027-01-01, 2.50's exe read, the 2.51 data counted)

- `questPlayFX_NodeType`'s execute (its vtable's slot 33, `0x140c10ab4`)
  makes an `entSpawnEffectEvent` (`0x1409e9be4`) for the entity of each
  param, or an `entBreakEffectLoopEvent` (`0x140c1206c`), by `effectName`.
  [2.5-static] A script's `GameObjectEffectHelper.StartEffectEvent` is the
  script's way to the same component. Whether a `cb func` added to
  `GameObject` hears the event beside the effect component was not tried in
  game: other events (`MountingEvent`, `entPostInitializeEvent`) have
  handlers on both in the game's scripts. [inferred]
- Counted in the cached quest phases and scenes: Play FX on a placed node
  1,454 (and 536 stops), on a spawned NPC or car 807, on V 997; scenes'
  `scneventsVFXEvent` with a name on a placed node 2,279, on a performer
  11,082, and 1,648 with an effect of the scene's own instead of a name.
  The Heist's: `#q005_security_lights` `alarm`, `#q005_light_from_av`
  `light_off`, smoke and dust. [2.51-offline]
- Light changes by a quest's event node: cars' lamps
  (`VehicleLightQuestToggleEvent`, 708) and none by `ToggleLightEvent` or
  `ChangeLightEvent`; an interior's lights are prefab variants
  (`#loc_q004_q005_arasaka_hotel_lighting`: §13.193). [2.51-offline]

### 13.652 A lift's cabin, its speed and a quest's jumps (2027-01-02, 2.50's scripts; a session's log of 2027-01-01)

- `LiftDevice` stands where its shaft was placed; its cabin is its component
  `movingPlatform` (`MovingPlatform`), whose `GetLocalToWorld()` the game
  itself compares with a floor marker's height (`VerifyDestination`).
  [2.5-untested]
- `LiftControllerPS.GetLiftSpeed` is `m_liftSpeed` (2.5 m/s by default) with
  the local V inside (`IsPlayerInsideLift`, the cabin's trigger), else times
  `m_emptyLiftSpeedMultiplier` (2): the same lift goes at two speeds on two
  games, one V inside. Read as the ride begins, `m_liftStartingDelay` (1 s)
  after the button. Neither is saved; quests set the speed and a fixed ride
  time (`QuestSetLiftSpeed`, `QuestSetLiftTravelTimeOverride`,
  `QuestEnableLiftTravelTimeOverride`). [2.5-untested]
- `QuestForceTeleportToFloor` moves a cabin with no ride and leaves its
  movement at Stopped. Konpeki's lift (2c63b39a02b278a1) went 0, 1, 0 in two
  seconds on the host, its floors' doors unlocking 0.12 s after the other
  locked: two teleports (inferred).
- An NPC's copy played in a workspot from its own component stays where it was
  as its owner rides (All Foods, 5.98 m). Whether that workspot would follow
  its body moved by hand is not tried.

### 13.670 What turns V's own first person: an input listener's axis value is raw, the camera applies the player's settings (2027-01-02, capstone of the 2.51 exe 3.0.88.65183 and `tweakdb_ep1.bin`, offline; not run)

For our own look through another's eyes (`remote-views.md`).

- **The settings are the camera's own.** The first person camera keeps
  `/controls/fppcameramouse` and `fppcamerapad` in its fields (read at
  `0x1423ea5f0`, one changed at `0x1423ec470`): `FPP_MouseX` +0x6c8, `FPP_MouseY`
  +0x6cc, the mouse's inversions +0x6d8 and +0x6dc (-1 or 1), `FPP_PadX` +0x6c0,
  `FPP_PadY` +0x6c4, the pad's inversions +0x6d0 and +0x6d4; the third person's the
  same 0x20 further. Nothing of them is in the value an input listener gets.
  [2.51-offline]
- **The turn of a frame** (`0x1423e8040`; yaw, pitch): a mouse, `-x` and `y` times
  +0x778 times its sensitivity times its inversion, no frame time; a stick,
  `-x` and `y` times the inversion, through the response curve (+0x740), times
  +0x774 times `FPP_PadX` or `FPP_PadY` times the frame's seconds. A stick off its
  centre takes the place of the mouse. +0x778 is TweakDB's
  `SensitivityConfig.Base.mouse` (0.01), +0x774 `SensitivityConfig.Base.pad` (10):
  0.05 degree a count at a sensitivity of 5. [2.51-offline]
- **Limits**: `fppCameraParamSets.Default` `pitchMin` -80, `pitchMax` 80.
  [2.51-offline]
- **What the scripts judge from V's body** (`final-2.51.reds`): a vehicle's four
  quickhacks inside `player.vehicleQuickHacks.maxRange` (100 m,
  `VehicleComponentPS.GetQuickHackActions`, `LocKey#7003`), the scan of a
  civilian in a car inside `distanceAllowedToScanCiviliansInCars` (25 m,
  `ScriptedPuppet.ShouldShowScanner`). No other distance nor line of sight
  refuses a quickhack or ends an upload there; the rest is the look-at's.
  The panel's next target is turned to with `TargetingSystem.LookAt` of V
  (`HUDManager.LookAtNewTarget`, 0.1 s). [2.51-offline]
