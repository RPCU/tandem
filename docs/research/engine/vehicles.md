# Vehicles and radio

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 6. Vehicles

**Sync model**: the occupant with authority (driver) simulates locally and sends the vehicle transform
as movement; everyone else runs the car **kinematic** and drives it with `ForceMoveTo` every frame.
Authority = parentage on the server + `authority_epoch` bumped on transfer (revoke before assign; late
packets from the previous simulator dropped) (`MAP:1166-1171`, `docs/NETCODE-AUTHORITY.md`).

**Calls** (`App/World/VehicleSystem.cpp:30-73`, `InterpolationSystem.cpp:95-98,891-943`)

<!-- prettier-ignore -->
| Hash / slot | What | Status |
| --- | --- | --- |
| **4039776020** `SetIsPlayerControlled(BaseObject*, bool)` (called from `vehicle::actions::DriveAction::OnStart`) | remote: false; local again: true | in 2.50; used on 2.5 (vehicle rows in 2.5 logs) [2.5-verified, lightly] |
| vtable **+0x328** on `WheeledBaseObject` `(bool)` | "turn on engine" | hand slot from 2.31 [unverified on 2.5] |
| vtable **+0x280** on `vehicle::BaseObject` `(WorldTransform const&)` | `ResetWithNewTransform` — CAMP only, declared, never called (`campaign/code/client/App/World/InterpolationSystem.cpp:60-63`); absent from NCO | [2.31-only, unused] |
| `engineData->unk61 = 0` | after the engine call | engineData at **0xBD0** on 2.5 (jackhumbert `155d285a`) [unverified] |
| **1620777158** `SetFlags(BaseObject*, u32)` with 0x10 then 0x80 | remote-driven flags | [unverified on 2.5] |
| **1585713002** `SetKinematic(BaseObject*, bool)` | true for every network-spawned car, false when we get authority | [2.5-verified, lightly] |
| vtable **+0x1F0** on `vehicle::IMoveSystem` `(EntityID const&, bool)` | `SetSimpleMovement(id, true)` before each ForceMoveTo | hand slot [unverified on 2.5] |
| **2592348558** `EnablePhysics(BaseObject*, u32 flag, bool)` with flag 0x100 when `(physicsState & 0x100)==0`; `physicsState` at **0x260** | modelled on `DriveToPoint::OnUpdate_Internal` (**3713079867**) | [unverified on 2.5] |
| **2933986803** `ForceMoveTo(BaseObject*, WorldTransform const&, float frameDeltaMs)` | per-frame remote drive | [unverified on 2.5] |
| **457775029** `ForceTransform(BaseObject*, WorldTransform const&, bool)` | commented out (ForceMoveTo used instead) | — |
| **1160782872** `MountingFacility::IsMountedToObject`, **3120376212** `GetMountingInfo` | declared, unused | — |

- 2.5 struct placements (vendored SDK, from jackhumbert `155d285a` 2026-10-25): `BaseObject` size
  0xBC0, isOnGround 0x25C, physicsState 0x260, acceleration 0x264, handbrake 0x26C, isReversing 0x2AB,
  burnout 0x2C4, `rigidBody` **0x2D8**, chassisType 0x340, `worldTransform` **0x350**, archetype 0x3B0,
  `runtimeData` **0x5F0**, isVehicleOnStateLocked 0x6F2, `engineData` **0xBD0** (WheeledBaseObject);
  `RigidBody::currentTransform` 0x150 (`NCO-PROVENANCE.md:71`, `vehicleBaseObject.hpp:204-254`).
  CW: vehicle `RecordID` at **0x658** (`CW Red/Vehicle.hpp:5`). [2.5-verified by CW for RecordID; rest from SDK asserts]
- No NCO commit says the vehicle-sync natives were exercised end-to-end on 2.5; `MAP` vehicle sections
  date from 2.31 (2026-08), and the commit bodies never name slots 0x328/0x1F0/0x280 (they exist only
  in source). Treat all vtable slots above as unverified.
- **2.5 made the game's `VehicleSystem` a NATIVE class** (`IVehicleSystem`, natives
  `SpawnActivePlayerVehicle`, `SpawnPlayerVehicle`, `ToggleSummonMode`…); a mod class registering RTTI
  name "VehicleSystem" → 9 validator errors, game closes. Never reuse a game class name (`84df9a48`).
  [2.5-verified]
- 2.5 P0 two-player crash ~90 s in: AV with RIP at a heap address (corrupt function pointer) after ~960
  `[OrphanVehicle] samples 0` lines — suspected the player's own summoned car replicated back as a second
  remote copy (`c92f26b1`). [unverified, open]
- Car radio + vanilla summon are gated by quest fact `unlock_car_hud_dpad` (→ blackboard
  `UIGameData.Popup_Radio_Enabled`, vehicleSystem.script:70); absent from template saves (`9ec6a206`).
- Downed while seated: instant unmount, then force the workspot out after 0.5 s, ≤4×, then teleport
  (`62e48492`). [unverified]
- 2.31 crash sequence (fixed by the threading fix, kept as a signature): quit in a car, rejoin → server
  replays the orphan car → `OnVehicleReady` → `MakeRemoteDriven` (SetIsPlayerControlled, engine vcall,
  engineData, SetKinematic) → dead 1.6 s later; a 9-player sweep: 20× 0xC0000005 + 8× 0x80000003, all
  2–10 s after a queued remote-vehicle mount (`a0553f70`, `a2709440`).
- Garage (2.31 script): `EnablePlayerVehicle(name: String, enable, despawnIfDisabling)`,
  `GetPlayerUnlockedVehicles(out array<PlayerVehicle{name, recordID, isUnlocked}>)`; takes a String,
  and TweakDBID→string is impossible in release → store names (`64951cc9`, `1a4174e1`).

**Mounting / seats**

- Remote puppet into seat: queue `MountAIEvent{name="Mount", data=MountEventData{slotName,
mountParentEntityId, isInstant=true, ignoreHLS=true}}` on the character (`World/VehicleSystem.reds:72-94`).
  Exit: `AIEvent "ExitVehicle"` (plays animation; "messes up orientation, sometimes crashes" note).
  `VehicleComponent.MountEntityToSlot` and `MountingFacility.Mount` variants were tried/commented.
- Local driver promotion: `MountingFacility.Unmount(current)` then mount driver seat after **0.35 s**
  delay (same-frame mount races the unmount) (`NetworkWorldSystem.reds:571-605`, `804e64c4`); driver
  slot name from `VehicleComponent.GetDriverSlotName()` (`seat_front_left`). Driver-exit handoff order:
  front right → back left → back right (`eaeaa792`). A car whose driver leaves is parked, not destroyed
  (`bec22350`).
- Seat ids on the wire = `CName` hash of the slot name (FNV1a64; `seat_front_left` =
  `0xb000b1d029d0cea0`) (`MAP:906-919`). Validate seat **identity**, not count.
- Boarding someone else's car: the engine's mount flow wakes the local copy's physics → re-assert
  kinematic on enter (else "he drives, I'm stationary") (`VehicleSystem.cpp:199-208`).
- A network copy spawning on top of the local world's parked instance of the same car → depenetration
  impulse "cars explode when someone gets in": make every network car kinematic before its first frame
  (`VehicleSystem.cpp:22-29`).
- Seat swap = exit+enter within 1 ms; process order bug emptied the car and destroyed it under the
  driver → exits must name vehicle+seat (`NEW-SERVER-NETCODE-PORTING-HANDOFF.md:236-239`).
- Entering a car must join the existing entity (remember your own car's server id), or a fresh entity is
  spawned per entry (7 copies stacked once) (`MAP:1179-1181`).
- Disconnect while driving then rejoin reproduced THE crash 1.6 s after `MakeRemoteDriven` (flecs race,
  fixed); clearing vehicles at zero players server-side (`MAP:1312-1318`).
- Remote vehicle-mount crash: **unresolved**, dominates crash reports (`NEW-SERVER-NETCODE-PORTING-HANDOFF.md:242-243`).

**Vehicle damage** (2.31 sources, `MAP:785-819`)

- Vehicle health = stat pool `Health` on the vehicle's EntityID; read `GetStatPoolValue(id, Health,
false)`, set `RequestSettingStatPoolValue`, observe `RequestRegisteringListener(id, Health, l)` →
  `OnStatPoolValueChanged`. `VehicleObject.DamagePipelineFinalized` fires **before** the pool settles.
  Street car ≈ **1050 HP**; one shotgun blast = **14 hits within 1 ms** (~8 each) → batch per shot.
  Destruction `gameVehicleDestructionEvent`, `m_damageLevel` 0-3. Whether a kinematic remote car runs
  the damage pipeline: unknown. [2.31-only]

### 13.6 Moving a vehicle we do not simulate (2026-11-18)

`scripts/tandem/VehicleProbe.reds` (`tools/game.sh cmd vehicle probe
[record]`): a dynamic `Vehicle.v_standard2_archer_hella_player` spawned
ahead of V and moved every frame (≈85 frames/s) with the teleportation
facility (`Teleport` with the vehicle, a position and
`EulerAngles(0, 0, yaw)`) along a 6 m circle at 5 m/s.

- The car is exactly where each teleport puts it: **zero drift between
  frames** over 20 s, and `GetLinearVelocity()` reads 0, so its own
  physics does not fight the teleports (or is asleep). [2.5-verified]
- Seen on screen: the car follows the circle; height and orientation
  against the ground were not checked closely (the test was cut short: the
  player was playing). A teleport sets the body's origin at the given
  position: a remote car must be placed at the driver's car's own
  transform, not at a ground point.
- Consequence for tandem: a puppet vehicle can be driven by teleporting it
  every frame to the interpolated `VehicleState`. Still to check: wheels
  turning and suspension (velocity 0 may leave them still), engine sound
  without RPM, collisions of other things against it, a passenger seated in
  it, and whether one teleport per frame is cheap enough with several cars.

**Deleting a car copy freezes the game** (2026-11-18, three engine hang
dumps in `REDEngine/ReportQueue`, all threads waiting in `ntdll`, no stacks
in the dump): `DynamicEntitySystem.DeleteEntity` on a dynamic vehicle that
has had a puppet mounted in it (mounting facility, `MountingRequest`,
instant) froze the whole game at once, whether the body was still seated
or had been unmounted 0.3 s before (`IsMountedToAnything` false). The probe
car, never mounted, deletes fine. Deleting the mounted _body_ after
unmounting it is fine. tandem now leaves car copies parked and never deletes
them in a running game. Not yet found: what the vehicle keeps of a past
occupant (seat reservation in `VehicleComponentPS`? the workspot system?)
and a safe way to remove such a car. [2.5-verified]

**It is a crash, not a hang** (2026-11-18, `tools/game.sh cmd vehicle clear`
on a parked copy whose driver had got out, then `tools/game.sh bt`): a job
thread faults at `sub_14071ca98+0x15`, a virtual call (`[obj]+8`) on an
object that is already gone. It is reached from `sub_140dbb958+0x75`, which
walks a table of objects (`*param_1`, 0x38-byte entries, `ushort` indices)
and calls `sub_140206a14` on each, under the job at `sub_1402e0400`. So
some engine list keeps a raw pointer to the deleted car, most likely
because of its past occupant, and the next pass uses it. The hang dumps
were the game's report queue waiting on that crash. Next: name that table
(decompile `sub_140dbb958`'s caller and the job's owner), then either take
the car out of it before deleting, or reuse parked copies (a pool) rather
than delete them. [2.5-verified] (Decompiled since: §13.101.)

**The full vehicle loop runs** (mock player `--mode drive`): copy spawned
from the record, the driver's puppet mounted in `seat_front_left`
(`MountingFacility.Mount`, no AI), the copy teleported every frame to the
interpolated `VehicleState`, the puppet unmounted when the driver gets out
(`MountingFacility.Unmount`), our movement controller re-attached 0.5 s
later (mounting detaches it), the driver leaving the session while seated.
[2.5-verified]

### 13.43 The car radio and the pocket radio (2026-11-18, 2.50 scripts read)

Read from the 2.50 scripts (`final.reds` line numbers), used by
`scripts/tandem/Radio.reds`; none of it has run in a session yet.

- **Stations** are the `ERadioStationList` index 0..13 (`final.reds`
  9476: AGGRO_INDUSTRIAL 0 … DOWNTEMPO 4 … IMPULSE_FM 13); their audio
  names (`radio_station_09_downtempo`…) come from
  `RadioStationDataProvider.GetStationName` (198877), or
  `GetStationNameByIndex(index, isUI)` (`station_none` for -1). The radio
  popup lists them in another order (`GetRadioStationUIIndex` /
  `GetRadioStationByUIIndex`, 198811/198844) and converts before sending.
  [2.5-untested]
- **The car's radio**, `VehicleObject` natives (87773–87839):
  `ToggleRadioReceiver(Bool)`, `SetRadioReceiverStation(Uint32)` (an
  `ERadioStationList` index: the pocket radio hands its own index to it,
  244342), `NextRadioReceiverStation()`, `SetRadioTier(Uint32, Bool)`,
  `IsRadioReceiverActive()`, `WasRadioReceiverPlaying()`,
  `GetCurrentRadioIndex() -> Uint32` (read back as that index, 244354),
  `GetRadioReceiverStationName()`, `GetRadioReceiverTrackName() -> CName`
  (a localisation key: the popup shows it with `SetLocalizedText`,
  392189). [2.5-untested]
- **Setting it the game's way**: a `VehicleRadioEvent { toggle;
setStation; station }` (215564) queued on the car reaches
  `VehicleComponent.OnVehicleRadioEvent` (93566): `toggle` turns the
  receiver on (or, already on, steps to the next station), `setStation`
  then sets `station`; both update the vehicle blackboard
  (`VehRadioState`, `VehRadioStationName`) and the HUD
  (`UIVehicleRadioEvent`). The popup's choice
  (`VehicleRadioPopupGameController.Activate`, 392196) goes through
  `QuickSlotsManager.SendRadioEvent(toggle, setStation, index)` (240038):
  `(true, true, station)` to tune, `(false, false, -1)` for off. The
  short press of the radio button is a `RadioToggleEvent` (93543).
  [2.5-untested]
- **No playback position**: nothing in the scripts reads or sets where a
  song is. `GetRadioStationCurrentTrackName(stationName)` (244526) names
  the current song of a station; `AudioSystem.RequestSongOnRadioStation(
stationName, songName)` (149608, no script caller) asks a station for a
  song, presumably from its start; whether it takes the track name the
  receiver reports, and whether it cuts in at once, is unknown. So two
  games can be on the same station but not at the same point of a song;
  tandem asks the passenger's station for the driver's song, which lines
  up when the driver's song has just begun. [2.5-untested]
- **The pocket radio** is `PlayerPuppet.GetPocketRadio()` (40614), a
  `PocketRadio` (244010) playing through audio switches on the player's
  `pocket_radio_emitter` (`radio_port_station`, `radio_port_on`,
  `radio_port_off`). Restrictions (`PocketRadioRestrictions`, 1002: scene
  tier, phone call, `VehicleBlockPocketRadio`…) go through
  `HandleRestriction(restriction, Bool)` (244196): while any is set it
  turns off; once all are lifted it waits for the status effect
  `BaseStatusEffect.PocketRadioRestrictionUnlockDelay` (244165), then
  plays its selected station again (or stays off if it was off).
  [2.5-untested]
- **Pocket radio and cars in vanilla**: only the **driver's seat**
  (`seat_front_left`) links the two (`PlayerPuppet.OnMountingEvent` /
  `OnUnmountingEvent`, 40460/40485): with the setting
  `/gameplay/radioport` `radioport_sync_to_car` on, getting in hands the
  pocket station to the car (`HandleVehicleMounted`, 244340) and getting
  out takes the car's back (`HandleVehicleUnmounted`, 244346). In a car
  with the setting off, the pocket radio ignores radio events
  (`ShouldIgnoreEvents`, 244077). Nothing in the scripts turns it off for
  a passenger seat, hence tandem's restriction. [2.5-untested]
- Volumes are each player's own settings (`/audio/volume`
  `CarRadioVolume`, `RadioportVolume`, read by the popup): not synced.
  [2.5-untested]

### 13.41 Vehicle combat: the hooks and setters (2026-11-19, 2.50 scripts read)

Read from the 2.50 game's own scripts (`final.reds` of the game's bundle,
line numbers of that dump); none of it run in game yet: every line is
[2.5-untested]. Used by `scripts/tandem/Wheels.reds`
(`docs/architecture/vehicle-combat.md`).

- **Damage of a car, read**: health pool `Health` on the vehicle's id (as
  traffic, `Traffic.reds`); the damage stage `VehicleDef.DamageState`
  (0–3, `final.reds:182365`; 3 taken as burning); `IsDestroyed()`
  (`:87959`, the PS's `GetIsDestroyed`); `VehicleComponentPS.GetIsSubmerged`
  (`:95483`); `WheeledObject.GetFlatTireIndex() -> Int32` (`:160886`, one
  index: tandem keeps the bits it has seen). [2.5-untested]
- **Dents**: `VehicleComponent.OnGridDestruction(evt:
VehicleGridDestructionEvent)` (`:92968`) gets the grid's `state: [Float;
16]` on every impact. Setting it: `VehicleObject.SetDestructionGridPointValues(layer:
Uint32, values: [Float; 15], accumulate: Bool)` (`:87949`); vanilla's own
  `VehicleComponent.OnVehicleQuestVisualDestructionEvent` (`:91447`) fills
  layer 0 with 15 body points and layer 1 with the roof value: tandem maps
  the event's cells 0–14 to layer 0 and cell 15 to layer 1 (inferred from
  that function; check the look of a copy in game). [2.5-untested]
- **Parts**: `VehicleComponent.OnVehicleOnPartDetached(evt:
VehicleOnPartDetachedEvent { partName: CName })` (`:93487`; names seen:
  `Trunk`, `Hood`, `HoodLeft`, `HoodRight`, `DoorFrontLeft`… with `_A`,
  `_B`, `_C`, `BumperFront`, `BumperBack`); `VehicleObject.DetachPart(partName)`
  (`:87787`). [2.5-untested]
- **Tyres**: `WheeledObject.ToggleBrokenTire(tireID: Uint32, toggle: Bool)
-> Bool` (`:160884`). [2.5-untested]
- **Explosion on a copy**: the game's own, by setting the health pool to its
  minimum (`RequestSettingStatPoolMinValue`, as `Traffic.reds` does for a
  proxy); a wreck put there: `VehicleComponentPS.SetIsDestroyed(true)` and
  the record's `DestroyedAppearance()`. [2.5-untested]
- **A vehicle running into anything**: `GameObject.OnVehicleHit(evt:
gameVehicleHitEvent { vehicleVelocity, preyVelocity })` (`:12386`) builds
  the `Attacks.VehicleCollision` hit and queues it; its source is the
  vehicle. The game's kill rule (`ProcessVehicleHit`, `:85677`): relative
  speed ≥ `AIGeneralSettings.vehicleHitKillThreshold` (25) kills, crowd or
  civilian ≥ `vehicleHitCrowdKillThreshold` (20). [2.5-untested]
- **Knocking an NPC down**: `CreateForceRagdollEvent(debugSourceName)`
  (`:188095`), `CreateRagdollApplyImpulseEvent(worldPos, impulse, radius)`
  (`:188128`), queued on the puppet. The impulse scale (tandem: the car's
  velocity × 70) is a guess to tune. [2.5-untested]
- **Pushing a car**: `PhysicalImpulseEvent { bodyIndex, worldPosition:
Vector3, worldImpulse: Vector3, radius }` (`:293073`) queued on the
  vehicle, as vanilla's bike knock-over does (`:550686`); with
  `PhysicsWakeUp()`. [2.5-untested]
- **Bumps**: `VehicleObject.OnVehicleBumpEvent(evt: VehicleBumpEvent {
impactVelocityChange, hitVehicle, hitNormal })` (`:88458`, `:218437`), the
  one `Traffic.reds` uses. [2.5-untested]
- **Mounted weapons**: `VehicleComponent.OnWeaponShootEvent(evt:
VehicleMountedWeaponShootEvent { weaponID, slotID })` (`:90549`) runs for
  every shot of the vehicle's own weapons (vanilla broadcasts the gunshot
  stim there); `VehicleObject.NPCShoot(target: Vector4, projectiles:
Uint32)` (`:87931`) fires them at a point; `GetActiveWeapons`,
  `IsArmedVehicle` (`:87925`). No call found that turns a turret to an
  aim, or plays a mounted weapon's muzzle without a real shot.
  [2.5-untested]
- **Seat states of the V** (`PlayerStateMachine.Vehicle`): `GunnerEvents`
  (`:548570`) sets it to 2 and equips a ranged weapon; Turret 5 and
  DriverCombat 6 are the enum's (`coop-player-vehicles.md` §8.8). Vanilla's
  gunner seats are a scene's (`PuppetVehicleState.GunnerSlot`, `:3483`): no
  seat name says "gunner". [2.5-untested]
- **The hard exits** run on the player's state machine, for the local V
  only: `SpeedExitingEvents.OnEnter` (`:551283`, jumping out on the move,
  `VehicleExitKnockdownProtection`), `ImmediateExitWithForceEvents.OnEnter`
  (`:550633`) which `CollisionExitingEvents` (`:550742`, applies
  `BikeKnockdown`) and `DeathExitingEvents` (`:551214`) run through `super`.
  [2.5-untested]
- **Chases**: `InVehicleCombatDecorator` (`:473704`) drives a vehicle after
  its driver's `CombatTarget` (`ChaseNewTarget` sends an
  `AIVehicleChaseCommand { target, distanceMin 3, distanceMax 10 }` to the
  mounted vehicle; `Deactivate` interrupts it). Prevention and the dynamic
  spawn system chase `GetLocalPlayerMainGameObject()` directly
  (`:142449`, `:189618`). [2.5-untested]

### 13.70 World vehicles changing hands, the owner's turret, passenger combat in a copy (2026-11-19, 2.50 scripts read)

Read from the 2.50 game's own scripts (`final.reds` of the game's bundle,
`~/.cache/tandem/ref/gamescripts/vanilla`, line numbers of that dump) and
the live RTTI dump (`data/rtti-natives-2.50.tsv`); none of it has run in
game: every line is [2.5-untested]. Used by `scripts/tandem/Traffic.reds`,
`Wheels.reds`, `Transit.reds` (`architecture/traffic.md`, "Several owners,
and hand-overs"; `architecture/vehicle-combat.md`).

**A traffic car changing hands** (the giver keeps its body as a proxy, the
receiver's proxy becomes the real car):

- A crowd car is driven along its lane by the native traffic system through
  its crowd member component (§13.32). `VehicleObject` keeps it as
  `m_crowdMemberComponent` (`:87702`, `GetCrowdMemberComponent()` `:88205`)
  and changes how it drives with `ChangeMoveType(CName)` (`:143068`) on its
  own `m_drivingTrafficPattern`: `n"stop"` when stuck or when its driver is
  knocked out (`OnStuckEvent` `:88430`, `:88640`, `:88659`), `n"panic"`
  (`:88615`), `n"normal"` back in its lane (`:88928`), or a crowd setting's
  `movementType` (`OnCrowdSettingsEvent` `:88421`). tandem's `TandemHold`
  sets `stop` on the giver's car while it is a proxy, `normal` when it is
  that game's again. [2.5-untested] **`stop` does not hand the car to
  anyone else's moves**: our own crowd car given to the partner, held in
  its lane (`stop`, no driver) and in the kinematic state (`0x100`, §13.155;
  woken at the third frame), stayed 1.7 to 4.8 m from where the engine's
  move put it for 15 frames in a row: something places it over the move
  every frame, by all signs the traffic system (the physics state's
  traffic bit `0x1`; inferred, not traced) (pair-device-shortcircuit 2026-12-01, pair-crowd-crossings 2026-12-02;
  the `vehicle teleported` fallback). No script call takes a car out of
  traffic; tandem no longer gives its own crowd cars away
  (`architecture/traffic.md`, "A crowd car stays with the traffic that
  drives it"). [2.5-verified]
- A spawned car (a dynamic entity, like a proxy) goes into traffic the way
  Delamain's cab does when it goes free: an `AIVehicleJoinTrafficCommand
{ needDriver: false; useKinematic: true }` (`:217147`, class `:217291`,
  its handler `AIDriveJoinTrafficCommandHandler` `:472292` maps both
  fields) sent with `vehicle.GetAIComponent().SendCommand(command)`
  (`GetAIComponent() -> AIVehicleAgent` `:87883`, `AIComponent.SendCommand`
  `:143634`). tandem's `TandemDriveOn` sends it to a woken proxy after an
  impulse of its mass times the giver's velocity (`PhysicalImpulseEvent`,
  `GetTotalMass` `:87921`, as for a pushed car §13.41). Whether a car with
  a woken NPC driver drives on, and how it joins a lane, is the probe.
  [2.5-untested]

**The owner's turret for a remote gunner**:

- **No script call sets a vehicle turret's aim.** `VehicleObject`'s weapon
  calls are `GetActiveWeapons(out [wref<WeaponObject>])` (`:87925`),
  `IsArmedVehicle()` (`:87927`), `EnableNPCCombat(Bool)` (`:87929`),
  `NPCShoot(target: Vector4, projectiles: Uint32)` (`:87931`) and
  `IsNPCShooting()` (`:87933`); RTTI lists the same as `vehicleBaseObject.*`.
  The aim limits are TweakDB data (`VehicleWeapon_Record`: `MinYaw`,
  `MaxYaw`, `MinPitch`, `MaxPitch`, `CycleTime`, `WeaponShootAnimEvent`…,
  `:544418`; a vehicle's list `Vehicle_Record.Weapons`, `:95128`). The 2.0
  armed cars' class `vehicleArmedCarBaseObject` and
  `vehicleToggleQuestWeaponEnabledEvent` have no script functions; the
  quest nodes (`questUseWeapon_NodeType`…) are not callable. [2.5-untested]
- **Vanilla's armed cars fire at a point** with
  `AISubActionShootFromCar_Record_Implementation` (`:451963`): if
  `IsArmedVehicle()` and not `IsNPCShooting()`, `EnableNPCCombat(true)`,
  then `NPCShoot(targetPosition, RandRange(vehicles.npc_armed_car
.minBurstProjectiles, maxBurstProjectiles))`. It needs no player. tandem
  fires the owner's real vehicle so at the remote gunner's `MountedFire`
  point (`TandemWheelsSync.FireAt`), and copies' cosmetic shots the same
  way (they lacked `EnableNPCCombat`). Whether `NPCShoot` also turns the
  turret, works with a player at the wheel, and on the Basilisk (a
  `TankObject`, for which `IsArmedVehicle` may be false: the
  `gunner-turret` scenario notes it) is for the game to show. [2.5-untested]
- **The gunner seat is not a turret** in the player state machine:
  `GunnerDecisions` (`:548550`) checks the slots `gunner_back_left` and
  `gunner_back_right`, `GunnerEvents` (`:548570`) equips the V's own gun;
  the vehicle state `Turret` (5, `:6796`) is set by no script;
  `TurretTransition` (`:517239`) is the rip-off of a security turret.
  [2.5-untested]
- **No animation feature turns a vehicle's turret** from scripts: the
  nearest, `AnimFeature_ProceduralDriverCombatData { isEnabled,
yawDirectionFlipped, yaw, pitch, roll }` (`:298801`, applied as
  `n"ProceduralDriverCombatData"` in `DriverCombatFirearmsEvents`,
  `:550206`), turns the V's body; the vehicle gets only `n"VehicleState"`
  (`AnimFeature_VehicleState { tppEnabled }`, `:92220`), `n"SteeringLimit"`
  and `n"spoiler"`. The probe tandem keeps (`wheels turret PART`): a
  `LookAtAddEvent` (`:172727`; `bodyPart`, `SetStaticTarget`, `SetStyle`,
  `SetLimits`, removed with `LookAtRemoveEvent.QueueRemoveLookatEvent`,
  `:174614`) queued on the vehicle, as a security turret turns
  (`SensorDevice.CreateLookAt`, `:152184`); the part names are in the
  vehicle's rig (WolvenKit), not in the scripts. Other routes, unproven:
  the animgraph's inputs (`AnimationControllerComponent.SetInputFloat`…,
  `:57766`), a turret mesh component's `SetLocalOrientation` (`:19484`).
  [2.5-untested]
- **A muzzle without a hit**: `WeaponObject.TriggerWeaponEffects(weapon,
gamedataFxAction.Shoot)` (`:54864`) and `AnimationControllerComponent
.PushEventToReplicate(weapon, n"Shoot")`, as `AIWeapon.Fire` does after
  its shot (`:173340`); no tracer (the projectile draws it). Not used:
  the owner fires real shots and drops their hits instead. [2.5-untested]
- **The shot event** `VehicleMountedWeaponShootEvent { weaponID; slotID }`
  (`:298664`) is the engine's; `VehicleComponent.OnWeaponShootEvent`
  (`:90549`) only broadcasts the gunshot stim. A hit of a weapon shot
  carries the weapon (`AttackData.GetWeapon()`, `:52485`), which tandem uses
  to tell the owner's vehicle's shots from its collisions. [2.5-untested]

**Passenger combat in a copy of a partner's car** (spawned by
`DynamicEntitySystem`, moved by teleports, the partner's puppet mounted at
the wheel, no AI driver):

- The chain: `MountFromParent` adds the vehicle state machine unless the
  mount is silent (`:291571`, `silentUnmount` `:291579`); `EnteringEvents`
  (`:548360`); `PassengerDecisions.EnterCondition` →
  `IsPassengerInVehicle` (a native, `:548455`); `PassengerEvents.OnEnter`
  (`:548479`) puts the seat's restriction on, `SetVehicleStatusEffects`
  (`:282655`): `GameplayRestriction.DriverCombatFirearms` when the record's
  `VehDataPackage().DriverCombat().Type()` allows it
  (`GetVehicleAllowsCombat` `:90458`, `DoesVehicleSupportFireArms`
  `:283453`), else `NoWeapons`; drawing (`EmptyHandsEvents.OnUpdate`
  `:540780`: scene tier ≤ 2, no `NoWeapons`, the driver combat weapon
  request `:540835`); `EnteringCombatDecisions` (`:549539`: no `NoCombat`
  nor `VehicleScene` tag, no `Turret` tag on the record, a weapon in hand);
  `CombatEvents.OnEnter` sets the vehicle state 2 and opens the window
  (`:549741`). [2.5-untested]
- **Every check reads the record or the V**, never the driver, an AI, the
  car's speed, its persistent state or how it moves: a copy of the same
  record passes them as the real car does. [2.5-untested]
- **The one that reads the occupants**: entering by the game's own door,
  `stateMachineInitData.occupiedByNonFriendly` is set from each occupant's
  attitude to V (`MountEntityToSlot` `:291016`, `GetAttitudeOfPassenger`
  `:291043`, `:90268`), and in `seat_front_right` it costs V its weapons
  (`PassengerEvents.OnEnter`, `noWeaponsRestrictionApplied`, `:548503`);
  it also asks the non-friendly occupants out (`:548428`). tandem's own
  mount (`TandemVehicles.Seat`) passes `false`. A partner's puppet is made
  a friend of V (`Attitudes.reds`), but per agent, so the game may read it
  otherwise for a moment: tandem gives the weapons back in a copy whose
  occupants are only players' puppets (`PassengerEvents.OnEnter`,
  `Wheels.reds`). [2.5-untested]
- **A driver the game reads as inactive** is pulled out by a passenger
  getting in (`QueueHijackExitEventToInactiveDriver`, `:89962`;
  `ScriptedPuppet.IsActive` `:21056`: alive, not defeated, unconscious or
  turned off). A puppet is active; a dead puppet at the wheel would be put
  out. [2.5-untested]
- **Carried along** (a two-seat car, no seat): tandem's carry is a silent
  mount, so no vehicle state machine runs and the state never reaches
  Combat; tandem's restrictions keep the V unarmed. `NoWeapons` alone does
  not holster a weapon already drawn (`OnGameplayRestrictionAdded` has no
  branch for it, `:179041`); `NoCombat` does (`ForceEmptyHands`,
  `:540418`): `TandemTransit.Restrict` put both on (the carry and it are
  gone since 2026-11-27 and 2026-12-15, `transit.md`). [2.5-untested]

### 13.101 Removing a car copy: the stub path, and what crashed (2026-11-21, game 2.50, exe read)

Lead: a study of another co-op mod (NightCoop), facts only: it spawns its
vehicle mirrors with a transient id (`gameIDynamicEntityIDSystem`
+0x1B0) and an entity stub (`gameIEntityStubSystem` +0x1B0), and removes
them through the stub system's +0x1C8 and +0x1C0 and
`gameIPopulationSystem` +0x1F8. Decompiled on 2.50:

- **Stub system** (`gameEntityStubSystem`, vtable `0x1431083C0`, RTTI size
  0xC8): +0x1B0 (`0x1402FA044`, hash 184577501) `CreateStub(out token,
request, callback)` queues a request (0xE0-byte entries at +0x48, under
  the lock at +0xB8); +0x1B8 (`0x1409CF378`) the same without an
  orientation (a restore); +0x1C0 (`0x140CB341C`, hash 303576408)
  `CancelStub(token)`: only while the token is still `Requested` (byte
  +0x10 = 0), takes the request out and marks it `Cancelled` (4); +0x1C8
  (`0x1402FD588`, hash 569519567) `DeleteStub(stub)`: tells the
  persistency system (+0xB0, `gameIPersistencySystem`, set at init from
  the game instance) to forget the id (its slot +0x200), then moves the
  stub to a list at +0x58 that the system's update destroys later;
  +0x1D0 (`0x140219D60`) `FindStub(id)`. These slots match
  RED4ext.SDK's `gameIEntityStubSystem.hpp`. [2.5-static]
- **Two SDK headers are one slot short on 2.50**: the population system's
  `RegisterEntity` is +0x1F0 (`0x140465F50`: request in, finds the stub
  with the stub system's +0x1D0) and `RemoveEntity(u32 id, …)` +0x1F8
  (`0x1402FCAFC`, hash 46405381: drops the id from its lists and
  despawns), where the vendored SDK says +0x1E8 and +0x1F0; the id
  system's transient id is +0x1B0 (`0x1404FAC20`: an atomic counter at
  +0xE0 kept under 0xFFFFFF), where the SDK says +0x1A8. Do not call these
  through the vendored headers. [2.5-static]
- **This is the path tandem already used.** Codeware's
  `DynamicEntitySystem` (MIT, `src/App/World/DynamicEntitySystem.cpp`)
  spawns with `GetNextTransientID`, `CreateStub` and the population
  system's `RegisterEntity`, and `DeleteEntity` is `RemoveEntity` then
  `DeleteStub`. NightCoop's only addition is `CancelStub`, which matters
  only for a copy deleted before its stub exists (it would otherwise be
  created after its deletion). The stub path is not a way around the
  crash of §13.6. [2.5-static]
- **What the crash was** (the stack of §13.6, decompiled): the job
  `0x140DBB958` (scheduled by `0x140DBBD14`) walks a range of entities
  queued for detaching (`u16` indices at +0x1FFDA4 into 0x38-byte records)
  and detaches each (`0x140206A14`: state byte +0x156 to 5, each
  component's slot +0x190, the entity's +0x168, state 2); the fault is the
  entity's own virtual call (`0x14071CA98`+0x15) on an entity already
  freed. So the car was freed while still queued for a detach. The
  per-entity state machine is `0x1410D1C04`. [2.5-static]
- **It does not always crash** (tandem logs, 2026-11-21): `test reset`
  (`TandemSystem.ClearTestCars`, `DynamicEntitySystem.DeleteEntity`)
  deleted three car copies in which the mock player's puppet had been
  seated, each about 1.5 s after the puppet's body was deleted, and the
  game went on. The crash of 2026-11-18 deleted the car 0.3 s after an
  unmount, or with the body still seated. [2.5-verified]
- **Design, not built** (needs a game to prove): delete a parked copy
  only when nobody is mounted in it, its last occupant's body is gone or
  unmounted for at least 2 s, and it is not the car of anyone in the
  session; through `DynamicEntitySystem.DeleteEntity` (no vtable call of
  ours); oldest first once more than a few are parked. To prove it: a
  scenario that seats a puppet, unmounts it, waits T in {0.3, 1, 2, 5} s
  and runs `vehicle clear`, `tools/game.sh bt` on a freeze. [2.5-untested]
  Built 2026-12-20 behind the dispose gate, the crash explained: §13.416.

### 13.140 A dynamic entity deleted before its stub exists: freed under the population system (2026-11-21, game 2.50, exe and Codeware source read)

The guest of the first two-game session crashed 23 ms after its first
playing tick (26 street proxies spawned in it, after 2.6 s of queued street
events): `0xC0000005` at `+0x22CA442`, a read of a non-canonical address
that was text (`rcx` `0x6544203043394605`, "4E9C0 De" as the pointer).

- **The stack, named**: thread proc, job runner `0x1402732D0`, the job
  `0x140D32E84` scheduled by `0x140C6C7B0` under the name
  `PopulationSystem/UpdatePooling`, its body `0x1404F6B5C` (hash
  3030128083; `this` is the population system, the update's time step in
  `rdx`), `0x1404F5C18` (hash 4106949370), `0x14046986C`, `0x140469888`
  (hash 3274775909), `0x141FFADA0`, `0x1422CA420` (hash 1301483273: a
  shared spin lock taken for reading). [2.5-static]
- **`0x1404F5C18`** takes two lists of the population system: the ids
  removed since (u32, +0x78 under the lock +0x70), then the registrations
  made since (0x38-byte entries, +0x60 under the lock +0x58: the spawn
  definition, the u32 id at +0x28, flags). For each registration it asks
  the stub system (+0x1FC0, slot +0x1D0 `FindStub`) for the stub and reads
  its place without a null check: `0x140469888` takes `[stub + 0x30]`,
  locks its byte +0xD1 and reads +0x80..+0x88 (or the attached entity's
  transform, +0xA8, state byte +0x156 = 4). The fault is that lock:
  `[stub + 0x30]` was text, so the stub's memory had been freed and
  reused. [2.5-static]
- **`RegisterEntity`** (`0x140465F50`) appends that entry when the stub's
  record resolves to something to spawn; **`RemoveEntity`**
  (`0x1402FCAFC`) takes a registration still in that list out again and
  adds the id to the removed list. Both call `FindStub` and read
  `[stub + 0x30]` unchecked: each needs a live stub. `DeleteStub`
  (`0x1402FD588`) moves the stub to the list the stub system destroys
  later. In order, a spawn then a deletion of a body whose stub exists is
  safe. [2.5-static]
- **What frees a stub outside that order** (Codeware 1.21,
  `DynamicEntitySystem.cpp`, MIT): `CreateEntity` queues `CreateStub`
  with a callback that holds the entity's state; `DeleteEntity` before the
  callback ran finds no stub in the state and only forgets the state. The
  callback then runs all the same: the state takes the stub
  (`UniquePtr<EntityStub>`), `RegisterEntity` queues the registration, and
  the callback's reference, the last one, goes: the stub is freed, still
  in the stub system's map and with its registration queued. The next
  pooling update reads it. While the freed memory is not reused the read
  succeeds and an orphan spawns; this is also §13.101's "created after its
  deletion". [2.5-static]
- **Cause of the crash: not proven**, the likeliest by far: the guest
  logged no removal (they are silent) and ran at `log = info`; the host's
  street has cars leaving the shared range every second, and a join's first
  tick takes every event queued since the session began in one batch, so a
  spawn and its removal met in one tick. Against the mock player the tick
  runs every frame and few vehicles move. [2.5-untested]
- **tandem deletes a body only once it exists** (`TandemEntities.Delete`,
  `scripts/tandem/Entities.reds`): at once when
  `DynamicEntitySystem.IsSpawned`, else at the first tick it is (or after
  10 s: its stub is long there), and not while a teleport of ours is
  queued on it (`TandemWheels.TeleportPending`, puppets.md §13.198). The
  first held deletion of a game is logged at `info` (`entities: body …
deleted before it exists or with a teleport of ours queued`).
  `tools/game.sh bt` names this crash site. [2.5-untested]

### 13.141 A teleport of the player's mount every frame stops every spawn; the vehicle's kinematic move (2026-11-22, game 2.50, two instances and exe read)

A guest riding in the host's car copy saw none of the host's traffic nor
its pedestrians: 89 street proxies asked again in 25 s, and 0 NPC proxy
bodies in 3 minutes of ride (5, 7, 4 a minute on foot before it), every
body `IsManaged`, neither `IsSpawning` nor `IsSpawned`.

- **The cause**: `TeleportationFacility.Teleport` on an entity the player
  is mounted to (a seat or a slot: the mounting facility's parent of V) is
  a teleport of the player, and in a frame with one the population system
  spawns nothing of what is registered with it (Codeware's
  `DynamicEntitySystem.CreateEntity`: vehicles and NPCs alike). tandem
  teleported the car copy every frame (`TandemVehicles.Follow`), moving or
  not. [2.5-verified]
- **How it was measured** (instance b, 30 frames/s; a vehicle asked 14 m
  from V and an NPC 8 m from it, the time until `GetEntity` returns each):

  | V is                                                        | vehicle          | NPC           |
  | ----------------------------------------------------------- | ---------------- | ------------- |
  | on foot                                                     | 0.07 s           | 0.20 s        |
  | at the wheel of its own real car (the host)                 | within the frame | not measured  |
  | in a seat of a dynamic car nobody moves                     | 0.07 s           | 0.06 s        |
  | in that seat, the car teleported to where it is every frame | never (10.7 s)   | never (9.3 s) |
  | … the teleports stopped                                     | 0.065 s later    | 0.39 s later  |
  | in that seat, the car teleported every 2nd frame            | 0.10 s           | not measured  |
  | in that seat, the car teleported every 4th frame            | 0.09 s           | not measured  |
  | in the host's car copy, followed every frame                | never (8.9 s)    | never (7.5 s) |
  | … the follow stopped                                        | 0.10 s later     | 0.39 s later  |
  | … the follow back on, another asked                         | never (6.5 s)    | not measured  |
  | … out of the seat                                           | 0.075 s later    | not measured  |

  A car teleported every frame with nobody of ours in it stops nothing
  (the street's proxies, `vehicle probe`). It is not the seat, its
  workspot, the car being a dynamic entity, nor speed: the car stood
  still. Whether one frame without a teleport among many is enough was not
  measured (every 2nd and every 4th were). [2.5-verified]

- **`Entity.SetWorldTransform`** (Codeware: the placed component's
  transform) does not move a vehicle: asked every frame for a point up to
  20 m away, the car stayed within 0.003 m of where it was, V in it.
  [2.5-verified]
- **The vehicle's own kinematic move** (address-library hash 2933986803,
  `0x1402E3270` on 2.50, five callers in the exe;
  `(vehicleBaseObject *, WorldTransform const &, float seconds)`): writes
  the transform to the runtime data (`+0x5F0`: position `+0x10`,
  orientation `+0x20`), and in its physics half (`0x1402E33FC`, on the
  object at `+0x2D0`) gives the rigid body (`+0x2D8`: linear velocity
  `+0x18`, angular `+0x24`) the velocity that reaches the transform in
  `seconds`, or puts the body there at rest when that is 100 m/s or more
  (the float at `0x1437BA1F4`), then moves the physics proxy; it ends by
  copying the body's velocities to the runtime data. `+0x2D8` and `+0x5F0`
  are read without a check. Nothing in it goes through the teleportation
  facility. [2.5-static]
- **What the decompile says the move does on its own**: the transform is
  written to the rigid body in both branches (`0x1406E101C`), so the body
  is where it was told whatever the velocity; under 100 m/s the physics
  proxy (the weak handle at `+0x2F0`, its id at `+0x160`) gets a kinematic
  target, or, when a query on the proxy says so (`0x140BA9FF8`, mode
  `0x15`) or it is farther than the step allows, its transform and both
  velocities set outright. With no physics object at `+0x2D0` only the
  proxy's transform is set. Not read: what `+0xB0` and `0x14061DDC8` do
  first, which update phase the engine's five callers run in (tandem calls
  it from the script tick), and whether a body whose physics sleep is
  moved. [2.5-static]
- **tandem** (`TandemVehicleMoves.MoveBody`, `scripts/tandem/VehicleMoves.reds`;
  `docs/architecture/vehicles.md`, "How a copy is moved"): the kinematic
  move for every vehicle another game runs (`TandemWheels.Move`,
  `plugin/src/engine/vehiclemove.cpp`, behind the class size `0xBC0`,
  `kinematic_ride = off` to turn it off), a teleport for a first
  placement, over 8 m and for a body that does not follow; the car our V
  is mounted to never teleported two frames running while a body of ours
  waits to spawn (`TandemEntities.Create` keeps the list). **Run in game
  2026-11-22** (two instances, a guest riding in the host's car): the body
  and what is mounted to it follow (56 479 moves on the guest in one ride,
  none refused; the body 0.35 m from where it was sent on the host, 2.9 to
  3.8 m on the guest at speed), the spawns come (no body asked twice), no
  crash traced to it. A parked proxy does not come nearer than 0.1 to
  0.2 m of its owner's transform (its own suspension). It did not come out
  cheaper than the teleports (10 to 17 frames a second on the guest
  against 19 to 22, one run each), a copy with a speed collides with the
  rider's world, and in one of two rides the driver's puppet left its seat
  and the rider's V took the wheel. Off by default
  (`docs/architecture/vehicles.md`, "How a copy is moved"). The lookup
  goes through RED4ext's own resolver (0 for a missing hash: the feature
  turns itself off), not the SDK's, which ends the process.
  [2.5-verified]
- **A hot reload of the scripts in a session** crashed the guest 5 s later
  (`0xC0000005` at `+0x2AE4A10`, a job thread, once; `tools/game.sh reload`
  on instance b, 2026-11-22): restart the game instead while it is in a
  session. [2.5-verified]

### 13.150 CrystalCoat / TwinTone: a vehicle's custom paint (2026-11-22, 2.50 scripts read, not run in game)

All from the decompiled 2.50 scripts (`final.reds`), nothing run:
[2.5-untested] throughout.

- **The template** is `VehicleVisualCustomizationTemplate`: `hasUniqueTemplate`,
  `genericData` (`GenericTemplatePersistentData`: `primaryColorDefined` and
  `primaryColorR/G/B` as `Uint8`, the same for `secondary`,
  `lightsColorDefined`, `lightsColorHue` in degrees) and `uniqueData`
  (`UniqueTemplateData`: `recordId` of a `VehicleColorTemplate` record,
  `twintoneModelName`, multilayers, decals, clear coats, all read from the
  record by `VehicleVisualCustomizationTemplate.FromRecord`). `IsValid`: a
  unique one with multilayers, or a generic one with a primary colour or a
  lights' colour. `Equals`: unique by `recordId`; generic by its flags, its
  colours within 2 and its hue within 2.
- **Where it lives**: `VehicleComponentPS`, persistent:
  `m_vehicleVisualCustomizationTemplate` (a
  `SavedVehicleVisualCustomizationTemplate`: the generic data, or the
  unique record's id and model name), `m_vehicleApperanceCustomizationActive`,
  `…InDistanceTermination`, `m_vehicleAppearanceCustomizationBlockedByDamage`;
  public `Get/SetVehicleVisualCustomizationTemplate`,
  `Get/SetVehicleVisualCustomizationActive`,
  `SetVehicleVisualCustomizationnBlockedByDamage` (two n),
  `SetVehicleApperanceCustomizationInDistanceTermination`. A player's
  templates per vehicle record are stored on the player
  (`PlayerPuppet.GetVehicleVisualCustomizationComponent`,
  `vehicleVisualCustomizationComponent.RetrieveVisualCustomizationForVehicle`).
- **How the game applies one**: the UI queues a
  `NewVehicleVisualCustomizationEvent {template, reset}` on the vehicle
  (`VehicleObject.OnNewVehicleVisualCustomizationEvent`): it asks
  `VehicleComponent.CanApplyTemplateOnVehicle`, writes the template to the
  state, stores it on the player (`StoreVisualCustomizationDataForIDEvent`),
  touches the wanted level (`ProcessHeatLevelOnVisualCustomization`), then
  `ExecuteVehicleVisualCustomizationEvent {set, reset, instant}` after
  0.8 s. `VehicleComponent.ExecuteVehicleVisualCustomization` takes the
  current paint off (`DisableCurrentCustomization`: the unique decals
  hidden, the default decals back, the `vvc_color*` effects' loops broken),
  sets the state's active flag, queues
  `NewVehicleVisualCustomizationTemplateEvent {template, isInstant}` 0.6 s
  later and `VehicleCustomizationLightsEvent` 0.5 s (1.6 s with a paint)
  later, and gives the player `BaseStatusEffect.VehicleVisualModCooldown`.
  The template event ends in the protected
  `VehicleComponent.ApplyVehicleVisualCustomizationTemplate`: the native
  `VehicleCustomizationComponent` (`VehicleObject.GetCustomizationComponent`,
  kept as `VehicleComponent.m_customizationComponent` from the component's
  `OnGameAttach`) gets `SetDefaultDecalsEnabled(false)` and
  `SetupGenericCustomization(record.ExcludedComponentsGeneric(),
record.GenericCustomizationMask(), packedA, packedB, isInstant,
record.CustomizeCarRims())` (a colour packed as
  `r + g / 100 + b / 10000`, each 0.01 to 0.99: `PackColorForEffect`), or
  `SetupUniqueCustomization` and `ShowUniqueCustomizationDecalsWithDisolve`.
  The lights event (`OnProcessVehicleVisualCustomizationLights`) reads the
  state's template: `VehicleLightQuestChangeColorEvent` for the head,
  interior (and a bike's utility) lights from the hue, or back to the
  record's colours; only where the record says `CustomizeLights`.
- **Who may**: `CanApplyTemplateOnVehicle` wants
  `GetIsVehicleVisualCustomizationEnabled` (the fact
  `vvc_visual_customization_for_all_vehicles`, or the record's
  `HasVisualCustomization` with the fact `vvc_visual_customization_unlocked`),
  no damage block, no teaser record, an up-to-date one (`mq058_update_applied`
  where the record asks), and for a unique template the vehicle's
  `TwintoneModelName`. The request events therefore do nothing in a game
  that has not unlocked the feature; the protected apply asks nothing.
- **What takes it off by itself**: a part falling off (trunk, hood, a door,
  a bumper: `OnVehicleOnPartDetached`) calls
  `SignalDamageToVehicleVisualCustomization` (the paint off, the state
  blocked); the local player unmounting starts
  `CheckVehicleVisialCustomizationDistanceTermination` (1 s later, then
  every 0.5 s): past a squared distance of 32 from the local player the
  paint is switched off (`SwitchVehicleVisualCustomizationStateEvent`, the
  active flag cleared, the template kept), and
  `OnVehicleFinishedMounting` switches it on again. The local player
  mounting also writes that player's stored template for the record into
  the state (`SyncVehicleVisualCustomizationDefinition`, an empty one when
  it has none), where the feature is enabled.
- **What tandem does** (`scripts/tandem/Paint.reds`, built, not run): reads
  the owner's car's state; on a copy writes the state and calls the
  protected apply through an added method, 0.6 s after
  `DisableCurrentCustomization` when a paint was on. To see in game
  [to-see]: that `SetupGenericCustomization` paints a vehicle whose game has
  not unlocked CrystalCoat and a record without `HasVisualCustomization`
  (an empty mask); that it starts the `vvc_color` effect itself (no script
  starts it, only breaks its loop); the look of an instant apply on a copy
  that just spawned.

### 13.155 A vehicle's physics state, the engine's kinematic drive and what reads its speed (2026-11-22, game 2.50, exe read)

- **The physics state** (`vehicleBaseObject` `+0x260`, 32 bits, each a
  reason the vehicle's own physics are off): `0x10` asleep
  (`PhysicsWakeUp`, `0x1419079e4`, clears it), `0x80` quest or scene
  (`IsInQuestOrScenePhysicsState`, `0x1421bc800`), `0x1` traffic
  (`IsInTrafficPhysicsState` through `0x14081c4c8`), `0x100` driven
  kinematically (below). The setter is hash 2592348558 (`0x1406e4e80`,
  `(vehicle, bit, clear)`: sets the bit when `clear` is false; its read of
  the state, `44 8B B9 60 02 00 00` at `+0x1D`, is tandem's layout check);
  1620777158 (`0x14081ff30`) clears a bit, 2793083181 (`0x142b94c98`) every
  bit. A change tells the physics object (`+0x2D0`, its virtual `+0x70`)
  and the physics proxy (2421431546, `0x140591658`): with any bit but
  `0x1` and `0x10` set the proxy is made kinematic (proxy command `0x15`,
  426971847 `0x142607e74`; the rule is 850400227 `0x1405917f0`); `0x10`
  zeroes its velocities; `0x20` and `0x40` zero the rigid body.
  [2.5-static]
- **The engine's own kinematic drive** is a quest's DriveToPoint
  (3713079867, `0x142fdaaf0`): unless its condition (`0x1406eb934`) asks
  for the physics, it sets `0x100` when it is not set and moves the car
  with the move (2933986803, §13.141) every frame; when the physics are
  asked for, it clears every bit (2793083181). [2.5-static]
- **The move on a kinematic body** (its physics half 542316499,
  `0x1402e33fc`): the rigid body (`+0x2D8`) gets the transform (3129742900,
  `0x1406e101c`: `+0x150` position, `+0x160` orientation) and the velocity
  of the motion (the target less where the physics object last had the
  body, over the step: linear `+0x18`, angular `+0x24`); the proxy, which
  its query `0x15` says is kinematic, is put at the transform outright
  (command 3, 3058768275 `0x140612bc4`, not woken while a state bit is set)
  and given no velocity; the physics object's per-frame state (`+0xD0`)
  takes flag 2, both velocities and the transform. The move then copies
  the rigid body's velocities to the runtime data. Over 100 m/s of motion:
  at rest there. [2.5-static]
- **What reads the speed**: `GetLinearVelocity` (`0x141918a74`) reads the
  runtime data (`+0x5F0`) at `+0x30`; 2951222690 (`0x14053b7a4`) writes it
  with the speed along the car's forward (`+0xC8`), its share of the top
  speed (`+0xCC`) and the sideways speed (`+0xD0`); the move calls it with
  the rigid body's velocity. A teleport leaves none: §13.6's zero.
  [2.5-static]
- **The direct placement** (457775029, `0x1404db4d0`,
  `(vehicle, WorldTransform const&, bool)`): the placed component, the
  runtime data, the rigid body's transform and, with the bool, the proxy's
  transform, keeping the rigid body's velocity (given to a dynamic proxy).
  The vehicle's update (`0x1401bcf0c`) calls an externally driven step
  instead of its own (2801603953, `0x142b97eb0`) when the object at
  `+0x610` says so (its flag at `+8`): the runtime velocity (2951222690),
  the ground snap (car virtual `+0x2B0`, `0x142bad52c`: a ray down at each
  wheel), the wheels (wheeled virtual `+0x2E8`, the physics object's
  `+0x118`), then this placement. tandem does not use it: the move on a
  kinematic body places the same way and carries the motion's velocity.
  [2.5-static]
- **Why `Entity.SetWorldTransform` did not move a vehicle** (§13.141): it
  writes the placed component (1828854026, `0x14061ddc8`, the move's
  first step too), which the vehicle's update writes back from its rigid
  body every frame. [2.5-static]
- **Game 2.51** (exe read 2026-12-09): `vehicleBaseObject` still 0xBC0;
  the move (2933986803) is `0x14261D9A0`, the same arguments, `+0x5F0`,
  `+0x2D0`, `+0x2D8`, its physics half `0x1426EF390` writing through the
  physics object's `+0x60` and `+0xD0`; the setter (2592348558) is
  `0x14261DF20`, its read of `+0x260` at `+0xE` (2.50: `+0x1D`), then
  `+0x2D0`'s virtual `+0x70` and its `+0x68`. DriveToPoint (3713079867)
  `0x143A61B20`. [2.51-offline]

### 13.157 A Dispose during the scene's detach phase: one entity detached on two threads (2026-11-23, game 2.50, exe read)

Five crashes of a guest whose V had just come into another game's area
while tandem disposed of its own cars there (`TandemWheels.Dispose`, 27 in
one tick, 30 a second), all inside the engine's `EntityScene/DetachAsync`
job (`0x140DBB958`, hash 574635343; set up at `0x140DBBD14`, called from
`0x14074B714`). `entEntity.Dispose` (`0x142993D88`, 52566656) posts a
removal (type 3) to the scene's request (`0x14074BC5C`, 3800374702): under
the lock at `scene+0x229F58`, with `scene+0x229F5C` zero it queues it
(de-duplicated by the entity's request field `+0x68`), and non-zero it runs
it at once on the caller's thread (`0x1410D1C04`: the detach `0x140206A14`,
then Uninitialize `0x140720600`). That flag stays set for the whole async
phase (set in `0x14071A59C`, cleared by a last job `0x140CC5934`). An
entity already in the phase's batch (status `+0x156` 4) is then detached
twice: the collider's OnDetach (`entColliderComponent` slot 50,
`0x140721684`) finds its registry `+0x128` cleared by the other and its
removal (`0x140721E50`) reads `0x16A` (`+0x22CA324`, a spinlock); or the
puppet's OnDetach (`gamePuppet` slot 45, `0x1407C6D94`) finds its
components gone and reads the never-set `+0x538` (`+0x6DC998`); a third
crash (`+0x7C60C0`) was an event handed to a script callback on a freed
object. [2.5-static] The **dispose gate** (`engine/guards.cpp`, feature
`dispose gate`) checks `0x14074BC5C`'s lock and phase test on 2.50 and
refuses a script's Dispose while `scene+0x229F5C` is set, the entity's
status is not 4 or its request field has a request (the scene read as
`entEntity.Dispose` does, `**(entity+0xB8)`); the script tries again on a
later tick. A small race remains between the check and the engine's own
decision. [unverified]

**And a dangling stub** (the fifth of five arrivals with the gate on,
`+0x61DDD7`, a read of `0xfffff748000000cc`): the population system's
pooling update (`0x1405370DC` → `0x140469BE8`, which walks a pool's
entries at `+0xD8` checking each for an `AIHumanComponentPS` →
`0x140469C88` → `0x14046A170`, the stub's place under its lock `+0xD1` from
its entity `+0xA8`'s transform `+0xB0` → `0x14061DDC8`) read the freed
entity of a parked car it had spawned (`Vehicle.hackable_kaukaz_zeya`,
disposed by tandem 0.8 s before, as on each of the four arrivals before:
freed memory crashes once reused). `entEntity.Dispose` frees an entity
behind its stub's back; the stub system clears `stub+0xA8` (its slot
`+0x200`, `0x140501104`, hash 52174438) only in one registration state.
[2.5-static] So an entity with a stub (`gameIEntityStubSystem` slot
`+0x1D0` FindStub, `0x140219D60`) is removed by the population system
(`gameIPopulationSystem` slot `+0x1F8` RemoveEntity, `0x1402FCAFC`, hash
46405381, which finds its stub by 32 bits and reads it unchecked), the
others disposed of, both on the game thread's frame, four a frame, behind
a check of both functions' starts and both slots (`dispose gate` off
otherwise, and such entities are left). A gate check of `+0x229F5C` from a
script tick was itself racy: the scripts ran on job threads 508 to 536.
The walk is a crowd manager's agents, and `RemoveEntity` alone leaves one
of them dangling while its manager does not run: §13.192.

### 13.165 The summoned car: its states, its events, one body per garage vehicle (2026-11-28, game 2.50, scripts and exe read; not run in game)

- **The script surface** [R, `final.reds` (2.50)]: `VehicleSystem` is
  native (`SpawnActivePlayerVehicle` @ `0x1421AE2F0`, `SpawnPlayerVehicle`
  @ `0x142B8AD80`, `ToggleSummonMode`, `DespawnPlayerVehicle`; RTTI
  `gameVehicleSystem`, 0x20A80 bytes). The blackboard
  `VehicleSummonData` holds `GarageState`, `UnlockedVehiclesCount`,
  `SummonState` (`vehicleSummonState`: Idle 0, EnRoute 1,
  AlreadySummoned 2, PathfindingFailed 3, Arrived 4) and
  `SummonedVehicleEntityID`. The HUD's `VehicleSummonWidgetGameController`
  listens to `SummonState` (1: the "on its way" notice, 2: "waiting", 4:
  the arrival animation).
- **The car hears its summon** [R]: native `SummonStartedEvent{state}` and
  `SummonFinishedEvent{state}` (RTTI `vehicleSummonStartedEvent`,
  `vehicleSummonFinishedEvent`, 0x48 bytes, `state` at +0x40) reach its
  `VehicleComponent`: started EnRoute or AlreadySummoned creates its
  mappin, EnRoute takes a bike off its stand (`VehicleParkedEvent{park:
false}`), AlreadySummoned honks and flashes; finished Arrived creates the
  mappin, honks and flashes, parks a bike and plays
  `ui_jingle_vehicle_arrive` on the player. `HonkAndFlash`: the default
  lights toggled at once and back 0.33 s later
  (`VehicleLightQuestToggleEvent`), a 2 s horn (`VehicleQuestHornEvent`).
- **It drives in by the AI** [I, RTTI names]:
  `AIbehaviorDriveSummoningTreeNodeDefinition`,
  `AIbehaviorIsBeingSummonedDefinition`,
  `AIbehaviorWaitSummonConditionDefinition`, `vehicleSummonLogic` (0x1A0
  bytes), `vehicleAbortSummoningActionEvent`.
- **One body per garage vehicle** [2.5-static, read in part]:
  `SpawnActivePlayerVehicle` → `0x142B84C9C` (the active vehicle of the
  type) → `0x1421AA230` (the player's place; a spawn point near a road,
  `0x142B83F70`) → `0x1421A9CE0`, which finds the vehicle's record among
  the garage's 0x68-byte entries (array at +0xC0, count +0xCC) and looks
  its entity up by the entry's id: a body that exists is used again (no
  second one: near enough it takes the AlreadySummoned path, an event of
  state 2 queued to it, `0x142B83418`; otherwise the summon logic at
  +0x158, `0x1421C4D00`, sends it in from a spawn point), and only a
  vehicle with no body is spawned. So a car summoned again is the same
  entity, moved; another vehicle of the garage is another entity.
- Used by `scripts/tandem/Summons.reds` (`architecture/garage.md` 1a): the
  owner's `SummonState` says when its car drives in (EnRoute) and when it
  arrived; a partner's copy of it honks and flashes the game's way on
  arrival and takes the same copy when summoned again.

### 13.166 The garage's sweep: how a summoned car it no longer needs goes (2026-11-28, game 2.50, exe read; not run in game)

- **The garage's list** [2.5-static]: the vehicle system's garage
  (`gameVehicleSystem` +0x1D8, its first entry) keeps its vehicles as
  0x68-byte entries (array +0xC0, count +0xCC; the entity's id at +0x18,
  0 while it has no body), the indices of those spawned in a list at
  +0x108 (count +0x114) and the one summoned last at +0x320 (`0x1466A8`:
  none). A summon (`0x1421A9CE0`, from `SpawnActivePlayerVehicle` with its
  last argument 1, and the spawn callback `0x1421A92D0`) sets the entry's
  byte +0x62; +0x63 is another flag the sweep reads (not named).
- **Another car summoned does not remove the old one** [2.5-static]: the
  summon path despawns only the vehicle it summons, when it must respawn it
  (`0x142B83954`, the entry's own id); the old car stays a spawned entry.
- **The sweep** [2.5-static]: `0x1404CF4FC` (its one caller `0x1421ADC70`, not
  read) walks the spawned list; for each entry with +0x62 set
  and +0x63 clear it asks `0x1404D1EE4`, which keeps the car when its
  vehicle's byte +0x6C5 is set (not named), else queues it for despawning
  when its squared distance to the player is greater than the garage's
  float +0x358 (where it is set, and its value, not found), the camera's
  frustum does not contain it (`0x140265480`, a frustum test, on what a
  system's slot +0x250 fills: read as the camera's), and a query of the garage's object at +0x330 (its slot
  +0x1C0, by the entity's id) finds nothing holding it. Queued cars go
  through `0x1421A9550` (the despawn: the entity removed, the entry's id
  cleared by `0x142B848B8`, the next spawned entry made the summoned one).
  So a summoned car the player no longer needs goes once far and out of
  view, never in front of the player.
- Used by `scripts/tandem/Summons.reds` (`architecture/garage.md` 1a,
  "Old"): a partner's old car copy goes by the same rule on each game,
  by its own V and camera (`CameraSystem.IsInCameraFrustum`), with 60 m
  for the unread distance. To read live: the float at +0x358 of the
  garage (the system's +0x1D8 entry). [2.5-untested]

### 13.192 A crowd manager switched off keeps its agents: the crowd's walk writes through a freed entity (2026-11-29, game 2.50, exe read, one live read)

The partner of pair-glass at kabuki-market (instance c, build 7eef1e51)
died on a job thread reading `0x2000000C2` at `+0x61DDD7`, 150 ms after
its crowd spawners went off (§13.158), a teleport 0.4 s before and two of
its parked cars removed 0.5 and 1.2 s before; stack `+0x537154`,
`+0x469C6C`, `+0x469D56`, `+0x46A1BF`: the fifth crash of §13.157 again.

- **The crowd's update** (`0x1405370DC`, hash 18551433; in the population
  system's pooling job) runs every manager's walk (`0x140469BE8`, hash 1535907055) whatever the manager's switch `+0x248`. The walk takes the
  manager's lock `+0xF8` and goes through its agents (`+0xD8`, count
  `+0xE4`, 0x18 bytes: the agent's place, its stub at `+0x10`); for a
  vehicle manager (`+0x180` set) every agent, for pedestrians those
  without a script-held component. `0x140469C88` reads the stub's state
  (`stub+0x30`; its lock `+0xD1`) and its entity (`state+0xA8`, a raw
  pointer); with none or one not attached (status `+0x156` not 4: the
  crowd's pool keeps far agents' bodies detached) it writes the crowd's
  place into the state and, through `0x14046A170`, into the entity's
  transform component (`entity+0xB0`, `0x14061DDC8`). A freed entity:
  `entity+0xB0` was `0x200000002` (reused memory), read at `+0xC0`.
  [2.5-static]
- **The manager's update** (`0x140430858`, hash 2024542248) does nothing
  while `+0x248` is clear (or the config variable `Crowd/Enabled`); else it
  counts the agents in range (`+0x1D4`), spawns up to its target
  (`0x140430E40`, hash 3508214325, its only caller; `+0x1D0` a float, less
  `+0x1D4`) and ends with the **cleanup** (`0x140469DA0`, hash 1160780740,
  under `+0xF8`): an agent whose state's byte `+0xD0` is set, or out of the
  manager's area, is despawned by the manager (`0x140430618` with 1: its
  spawner `+0x138`, slot `+0x58`) and erased; one whose entity is gone or
  detached and whose id the population system (`+0x108`, slot `+0x1D8`)
  says is in state 3 is dropped too. It skips agents with an entity while
  the population system's float `+0x1EBC` is positive (its slot `+0x2D8`).
  [2.5-static]
- **What drops an agent otherwise**: the stub system's released-stubs
  listeners (registered by its slot `+0x1E0`; the manager's, set up at
  `0x14024C818`, calls `0x14036F75C`, hash 4276954596: under `+0xF8`,
  each given stub's agent dropped without a despawn and erased), fired by
  the pass that destroys deleted stubs (`DeleteStub`, stub system slot
  `+0x1C8`, §13.140). [2.5-static]
- **`RemoveEntity`** (population slot `+0x1F8`, §13.157) despawns a
  spawned entity (`0x14050090C`) and tells the stub system (event 3); it
  does not clear `state+0xA8` (only slot `+0x200`, `0x140501104`, does, in
  registration state 2) nor tell any manager. The population system's
  **drop mark** (`0x142A2A654`, hash 3005747560: `state+0xD0` = 1 under
  `+0xD1`) is what `RegisterEntity` sets on a stub it will not spawn and
  what its unregistering (`0x142BCF7C0`) sets: the managers' cleanup reads
  it. [2.5-static]
- **Live** (instance a, its own street, 2026-11-29, `tools/re/crowd.py`):
  two managers, both on; pedestrians 7 agents (`gamePuppet`), vehicles 40
  (`vehicleCarBaseObject`, ids as the traffic's: the crowd's moving cars),
  most bodies detached (status 2); `+0x108` the population system, `+0x110`
  `AITrafficMovementSystem`, `+0x118` `worldRuntimeSystemTraffic`,
  `+0x158` `gamePreventionSpawnSystem`, `+0x138` vtable `0x1430D3D88`
  (slot `+0x58` `0x14043171C`). [2.5-verified]
- **The cause**: tandem's "crowd spawners off" cleared each manager's
  `+0x248`: no cleanup ran while its walk went on, so any agent whose body
  went meanwhile (one of ours removed by `RemoveEntity`, one the pool let go
  after a teleport) stayed with a dangling pointer, written through once its
  memory was reused. Vanilla switches managers off only with the quest
  request (`0x1421DBF40`, which also disables the traffic) and never frees
  a running manager's agent behind it. [2.5-static; the crash's own entity
  not identified: the dump holds no heap]
- **tandem since** (`engine/crowd.cpp`): the managers are never switched
  off; their spawn is held by a hook (`crowd spawners`), the parked
  spawner's `+0x9C` cleared as before. A body a manager has as its agent
  (found under `+0xF8` by `state+0xA8`) is never removed by tandem: its
  stub gets the drop mark and the manager despawns it the crowd's way
  (`crowd agents`); the others go as §13.157 says, and while the agents
  cannot be told none the population system spawned is removed. Each
  function's whole code is checked by its digest. [unverified]
  The same crash came back with this in: §13.194.
- **Game 2.51** (exe read 2026-12-09): the walk (1535907055) is inlined
  into the crowd's update (18551433, `0x142798940`, 0x461 bytes: under
  each manager's `+0xF8`, agents `+0xD8`/`+0xE4`/0x18, stub `+0x10`; per
  agent `0x1427B79D0`); the manager's update (2024542248) is `0x1427B8440`
  (0x5CE), the spawn (3508214325) `0x1427B8D50` (0x300, its only caller
  the update), the cleanup (1160780740) `0x1427BA1B0` (0x4D8: the state
  `stub+0x30`, its entity `+0xA8`, the mark `+0xD0` read under the state's
  lock `+0xD1` held shared, `0x14379B840`). The drop mark (3005747560) and
  the lock wrapper (2588612770) are gone: the mark is inlined, only into
  `RegisterEntity` (951721852, `0x142788860`, at +0x60: `state+0xD1`
  locked by the spin lock, `+0xD0` = 1, released by a store of 0); the spin
  lock is 4056026290 (`0x14379B980`, (lock), held as 0xFF; on 2.50
  `0x1422CA300` behind the wrapper). tandem marks the same way (the lock,
  the byte, the release) behind a check of that inline mark and the
  digests re-measured on 2.51. [2.51-offline]

### 13.194 A passer-by hidden from a script tick: the crowd's walk writes through it freed (2026-11-29, game 2.50, exe read, one dump, two live watches)

The partner of pair-crowd-crossings (instance c, main 47708dc5, with
§13.192 in) died during its arrival at kabuki-market (18:34:59), at
`+0x61DDD7` again, the same stack (`+0x537154`, `+0x469C6C`,
`+0x469D56`, `+0x46A1BF`).

- **The dump** (stacks only, no heap): `0x14061DDC8` read `[rcx+0xC0]`
  with `rcx` = `entity+0xB0` = `0x3F8000003F800000` (two floats 1.0:
  reused memory; reported as a read of `0xFFFFFFFFFFFFFFFF`). Saved on the
  stack: the stub `0x1A3ACB7C0`, its state `0x186BBE210`, the entity
  `0x5BA612FD0`, the manager `0x5933AE850` with 80 agents after this one:
  the pedestrians' (86 agents at the next run's arrival, the vehicles' 50).
  [2.5-verified]
- **The partner's log**: tandem removed nothing in those seconds (no
  `street: our … removed`: `RemoveTimed` waits 5 s after the density
  change). At 59.035 its crowd went off (`ChangeDensityModifier(0)`,
  `crowd spawners: off`); from 59.036 to 59.154 the scripts held back
  about 60 of its own passers-by (`Npcs.reds` `Suppress`: `Pacify`, then
  `Fade` when seen, else `HideIrreversibly`) on script ticks of threads 432
  and 412 (the game thread is 324); the crash came 170 ms later. The next
  one (19:05:47, its re-entry into kabuki-market in crossing 2): crowd off at
  47.227, ten passers-by held back from 47.229 to 47.236 on thread 388, the
  crash about 80 ms later. The crashes of §13.192 and §13.157's fifth also
  came just after our crowd went off. [2.5-verified]
- **`gamePuppet.HideIrreversibly`** (`0x142AE5918`) posts the entity
  scene's request of type 2 (a detach) through `0x14074BC5C`, the request
  `entEntity.Dispose` posts with type 3 (§13.157): while the scene's async
  detach phase is on (`scene+0x229F5C`) it runs at once on the caller's
  thread (`0x1410D1C04`: type 2 detaches by `0x140206A14` unless the status
  is already 2). Its stub part asks the stub's spawner (a system's slot
  `+0x270`, then the spawner's slot `+0x28`: for the crowd's spawner
  `0x141145950`, which returns none): no crowd manager hears of it.
  [2.5-static]
- **The stub system's entity links** (a map by id at `+0x78`, each entry's
  kind at `+0x18`): slot `+0x1F8` (`0x1404F8EF0`) sets kind 2 and the
  state's entity; slot `+0x1F0` (`0x1404F85F0`) sets kind 1; slot `+0x200`
  (`0x140501104`, the entity gone) clears `state+0xA8` only for kind 2.
  [2.5-static]
- **A manager's update can stop** (`0x140430AB0`, with the update's flag
  set): once the player moved less than 20 m (400 squared,
  `0x1437BA2F4`) in each of 70 updates (count `+0x1E8`, position `+0x1DC`)
  it returns false, and neither spawn nor cleanup runs; the crowd's walk
  runs every update. The crowd's update copies the density modifier
  (crowd `+0x720`, which `ChangeDensityModifier` sets, clamped) into each
  manager's `+0x1D8` before its walk. [2.5-static]
- **Live** (`tools/re/crowd.py -watch`, instance c, two runs that did not
  crash, 60 and 90 s from the join, 50 polls a second): pedestrians 86 → 55
  and 56 → 37 agents, vehicles 50 → 1, a third to half of the bodies
  detached; each agent leaves its list with its entity gone or still
  alive, none dangling. [2.5-verified]
- **The cause** (the likeliest; the freed passer-by itself is not in the
  dump): `HideIrreversibly` on our own crowd's passers-by from script ticks
  on job threads, beside the scene's detach phase, one entity detached on
  two threads as §13.157's Dispose did, and live crowd agents detached
  behind their manager. [2.5-verified: the fix below ended it]
- **tandem since**: `TandemWheels.HideForGood` (`wheels_natives.cpp`) for
  every body the scripts hid for good (`Suppress`, a body handed over, a
  disposed corpse): on the game thread's frame, eight a frame, a crowd
  manager's agent gets the drop mark and goes its manager's way (§13.192,
  never detached by us), any other is hidden only through the dispose gate
  (no request pending, outside the detach phase; a body already detached
  too, its request then a no-op: one waited 10 s for its attach in the
  first proof run); one whose request stays pending 10 s is left
  (`body not hidden`). Proven 2026-11-29/30 (instances a and c,
  pair-crowd-crossings): 0 crashes in 7 runs, 4 of them through all 6
  crossings (before it: 2 crashes in 4), `tools/re/crowd.py -watch` finding
  no dangling agent in any poll, no `body not hidden`. [2.5-verified]
  While it was proven, a guest kept its own crowd by default (`own_crowd =
keep`, `regions.md` §6); `suppress` is the default again since.

### 13.233 PhysX's solver faulted a fraction of a second after a held proxy blew up (2026-12-06, the pair-partner-riders crash of main b7205a32 on instance c, the partner: its minidump in the instance's `ReportQueue`, `PhysX3_x64.dll` of 2.50 read; not run)

- **The fault**: `EXCEPTION_ACCESS_VIOLATION` reading `0x9CB7295EC` at
  `PhysX3_x64.dll+0x12CA9F` on a job thread, no frame of tandem's on any
  stack, the game thread idle. The task is PhysX 3.4's `ScBeforeSolverTask`
  (`+0x1125A0`, its vtable `+0x2157B0`: up to 256 node indices at `+0x28`,
  their count `+0x428`, dt `+0x42C`, the adaptive-force flag `+0x440`):
  each body active in the accurate island graph gets `BodySim::updateForces`
  (`+0x12C910`). Its adaptive-force branch, taken for a body with an
  acceleration (a force) applied that frame, reads the body's island's
  static touch count: the island id (`[[scene+0x748]+0x1A0][node>>6]`) was
  `0xFFFFFFFF`, a node the graph lists as an active dynamic body with no
  island, and `[ids+0x118][-1]` faulted. [2.5-static]
- **What preceded it** (the partner's log): its proxy of the host's car
  16777826, held kinematic by the vehicle move (§13.155, bit `0x100`), blew
  up at the owner's word (`street: vehicle … blows up`, the health pool's
  minimum: the game's own explosion) 13 ms after its two proxy riders died
  in it, at least 0.17 s before the fault, beside 48 pieces of a broken
  prop that the props sync had put there. The last rider spawn of
  `partner riders` on that game was 29 s before: not involved.
  [2.5-verified: the log]
- **The likeliest cause** (the body is not in the dump: no heap): the
  game's explosion and destruction on a kinematic vehicle, which vanilla
  never blows up (a traffic car's state bit `0x1` keeps it simulated), the
  body's physics state changing under it with forces pending. Five earlier
  proxy blow-ups (2026-11-29 to 12-01) did not crash. [2.5-unverified]
- **tandem since**: a proxy or car copy about to blow up leaves the
  kinematic hold first and is never held again
  (`TandemVehicleMoves.Unhold`): the explosion acts on a simulated car,
  teleported to its owner's wreck from then on. [2.5-unverified]

### 13.234 What PhysX lets a body be: a kinematic has no island, the game's build checks nothing; the body natives' commands; a read sees queued writes (2026-12-06, PhysX 3.4's source read (BSD-3, NVIDIAGameWorks/PhysX-3.4), Ghidra and disassembly of the 2.50 exe, `PhysX3_x64.dll` of 2.50 read; not run)

- **§13.233's fault is a force on an active kinematic body**:
  `Sc::Scene::beforeSolver` hands `ScBeforeSolverTask` every body of the
  scene's velocity-modify map (a force or velocity change added that
  step); each one the accurate island graph holds active
  (`getActiveNodeIndex` valid: active dynamic, active kinematic or
  activating) and of the rigid body node type (a kinematic's too) gets
  `BodySim::updateForces`. With an acceleration (`PxForceMode::eFORCE` or
  `eACCELERATION`: `VMF_ACC_DIRTY`) and the scene's `eADAPTIVE_FORCE` (the
  task's +0x440, set in the dump) it reads `getIslandStaticTouchCount`.
  A kinematic node has no island by design (`IslandSim::setKinematic`
  sets `IG_INVALID_ISLAND`; `wakeIslands` asserts an island-less node is
  kinematic): the read is `[-1]`. The body was most likely kinematic and
  moving, not a dynamic one out of its island as §13.233 read it. An
  impulse (`eIMPULSE`, `eVELOCITY_CHANGE`: `VMF_VEL_DIRTY`) changes
  velocities only: no island read. [2.5-static]
- **Nothing stops it**: `NpRigidDynamic::addForce` refuses a kinematic
  only under `PX_CHECKED`, and `Sc::BodyCore::addSpatialAcceleration`
  then replaces the kinematic's sim state by a velocity mod. The game's
  `PhysX3_x64.dll` is a release build: no API check's message (`Body must
be non-kinematic`) is in it. As unchecked: `setLinearVelocity`,
  `wakeUp`, `putToSleep` on a kinematic, an awake body's filter changed.
  [2.5-verified for the build; the rest 2.5-static]
- **The body natives' commands as applied** (`0x140613a80`, per actor;
  PhysX 3.4's `PxRigidDynamic` vtable): 3 → `setKinematicTarget`
  (+0x1B0) on a kinematic, else `setGlobalPose` (+0xA8); 4, 5 →
  `setLinearVelocity`, `setAngularVelocity` (+0x130, +0x140) only when
  `getRigidBodyFlags` (+0x178) has no `eKINEMATIC`; 0xD → `wakeUp`
  (+0x240), or `putToSleep` (+0x248) unless `isSleeping` (+0x1F0), **no
  kinematic test**; 0x15 → `setRigidBodyFlag(eKINEMATIC, v)` (+0x168);
  0x20 → each shape's `setSimulationFilterData` (shape +0xA0; shapes by
  +0xC8, +0xD0); 7, 8 damping; 0x10 mass; 0x11 inertia; 0x26 mass pose.
  `AddLinearImpulse` (`0x140bb9774`) is command 0xC, taken by the proxy
  itself (slot 0x58; the destruction proxy's `0x140725d14` →
  `0x140bb9030`), which pushes its pieces with `addForce(…, eIMPULSE)`
  (`0x14072d45f`). A command goes straight to the proxy (`[vtable+0x58]`)
  unless the proxy manager queues it (`0x140612f90`; §13.215).
  [2.5-static]
- **A read sees queued writes**: an actor query (`0x14027d19c`;
  `GetTransform` asks kind 3 with 0 0 0 and the identity as its default)
  first looks in the proxy's pending block (manager +0x122018) for a
  command of that kind for that actor (`0x1406134a0`) and answers its
  value, else asks the proxy (slot 0x50). 0 0 0: no live proxy, or one
  that does not answer for that actor (a destruction proxy's piece past
  its count, or let go: its actor slot null). [2.5-static]
- **tandem's props against those rules** (`nodeprops.cpp`, `Props.reds`
  of main dee6be7c): never a force (a push is `SetLinearVelocity`, which
  the engine guards; its fallback the impulse command). But a body given
  back kinematic was put to sleep (`NodeHold` false slept every body); a
  body put somewhere then pushed within its 0.1 s (`StopPlacing`, then
  dynamic) kept a zero filter, dynamic and awake; the filter was zeroed
  before the kinematic flag and given back after it. A held prop is what
  vanilla never makes of one: kinematic and active (its target moved
  every tick) while another game moves it, as the held car was; a force
  from a system that does not test the flag then faults the step. The 48
  pieces near §13.233's car lay at rest, put and given back (asleep,
  inactive: never in the task). Which system added the force is not
  known. [2.5-static]
- **tandem since**: kinematic first, then the filter zeroed
  (`TandemPropSync.Freeze`); given back: the filter while still
  kinematic, its own kinematic state, then asleep only if dynamic
  (`TandemPropSync.Release`, `TandemObjects.NodeSleep`); a placing
  stopped gives the filter back (`StopPlacing`). [2.5-untested]

### 13.237 What pushes a held body, and PhysX's kinematic check put back (2026-12-06, `PhysX3_x64.dll` of 2.50 (timestamp `0x64C978B4`) and the exe read, PhysX 3.4's source; not run)

- **Every push goes through four methods**: in PhysX 3.4 only
  `NpRigidDynamic::addForce`, `addTorque` (through `addSpatialForce`) and
  `clearForce`, `clearTorque` (through `clearSpatialForce`) reach
  `Sc::BodyCore::addSpatialAcceleration`, `addSpatialVelocity` and their
  clears; the exe and the other PhysX DLLs call them through the vtable
  (`PxRigidBodyExt`'s at-position forces too). In the DLL: NpRigidDynamic's
  vtable RVA `0x20B2E8` (stored by its constructor `0x4C590` after its
  bases', concrete type 6), addForce `0x4BF60` (+0x148), addTorque
  `0x4BFF0` (+0x150), clearForce `0x4BFD0` (+0x158), clearTorque `0x4C070`
  (+0x160), each referenced by that vtable only; getRigidBodyFlags `0x4DED0`
  (+0x178: the buffered flags while the scene simulates, `+0x17C` bit
  `0x4000`, else `+0xAC`). [2.5-static]
- **On a kinematic body any of them breaks it**: `setupSimStateData(…,
false)` turns its kinematic data (target, and the mass, inertia and
  damping kept for its return to dynamic) into a velocity change; with a
  force, an acceleration or their clear (`VMF_ACC_DIRTY`) the next step
  reads its island: §13.233's `[-1]`. An impulse or velocity change
  (`VMF_VEL_DIRTY`) does not fault the step, but the body later given back
  dynamic restores its mass and damping from that velocity change. A force
  queued while dynamic, then the body made kinematic, is harmless
  (`getSimStateData(false)` is null for kinematic data). Gravity, contacts
  and a vehicle's own physics (off while a state bit holds it, §13.155;
  proxy commands 4, 5 test the flag, §13.234) add no force to it.
  [2.5-static]
- **The game's pushers**: the destruction proxy's pieces
  (`0x14072D3DC`: `eIMPULSE` force and torque unless the piece has flag
  `0x40`, no kinematic test); a rigid body proxy's queued impulses
  (`0x140D27360`, +0x58 linear, +0x64 angular: tests eKINEMATIC first); a
  release with a pop (`0x140C37DEC`: clears eKINEMATIC, then `eIMPULSE`
  up and a torque); `PxRigidBodyExt`'s at-position core (`0x141A0BD50`,
  its four wrappers `0x141A08850`… with no direct caller). Some 270 other
  call sites of slots +0x148 and +0x150 in the exe are not sorted between
  PhysX and other classes; the caller of §13.233's force is not known.
  [2.5-static]
- **tandem since**: the kinematic force guard (`engine/forceguard.cpp`,
  feature `kinematic force guard`) hooks the four methods at plugin load,
  after checking the vtable's five slots, their starts and the calls landing
  on `addSpatialForce` (`0x4D100`) and `clearSpatialForce` (`0x4D4A0`); a
  call on a body whose flags have eKINEMATIC is dropped, as PhysX's checked
  build does, and counted (`kinematic force guard: N forces and M impulses
on kinematic bodies dropped`, at most every 600 frames). Every platform,
  solo too: vanilla's kinematic bodies (a quest's car) are guarded alike.
  [2.5-untested]
- **Game 2.51's `PhysX3_x64.dll`** (2026-12-09, the instance's file read):
  same size, every section (`.text`, `.rdata`, `.data`, `.pdata`, `.reloc`
  …) byte for byte 2.50's; only the file's signature differs. Every RVA and
  byte above holds. [2.51-offline]

### 13.239 A held crowd car stays on its lane: the traffic state's lane drive runs whatever else holds the car (2026-12-06, the 2.50 exe decompiled, instance c read live, the scenario logs of 2026-12-01 to 12-06)

- **The stalls**: every body that did not follow the kinematic move in the
  kept scenario logs (9 bodies in 8 runs of pair-world,
  pair-crowd-crossings, pair-device-shortcircuit, pair-listen-far,
  proof-pose-distance, pair-remote-car, 2026-12-01 to 12-06) was a crowd
  car of ours handed to another game (held and woken where the line says
  so), 0.6 to 5.4 m behind after 15 frames; all but the last came before
  the kinematic force guard (§13.237). [2.5-verified: the logs]
- **The lane drive**: the vehicle's update (`0x1401bcf0c`) runs its
  traffic object's step (`[vehicle+0x3A8]+0x10`, `0x1401f83d0` while its
  `+0x8B` is set) whenever physics state bit `0x1` is set, whatever the
  other bits; the step (`0x14020d084`) evaluates the agent's lane
  (`0x14022dd84`) and writes the result to the entity's placement
  (`0x1404042c4`): the car is put back on its lane spot each frame, which a
  held car in pattern `stop` never leaves. [2.5-static]
- **Who has the bit**: read live on instance c, the cars driving the
  street by the test field had `0x1` (moving or stopped in their lane);
  parked or asleep ones `0x10`, `0x20`, `0x40`. [2.5-verified: live read]
- **How the engine takes a car out**: 2725384453 (`0x1415b5e24`): the
  community system's crowd (`+0xD0`, its slot `+8`, `0x1415b5f3c`) forgets
  the entity's agent, then the setter clears `0x1` (clear = 1), then the
  physics object's `+0x78`. Vehicle AI commands call it (`0x142fdc2e8`,
  `0x14081fb50`, `0x142fd403c`). The bit is set by `0x14081fdc0`
  (3560837705: setter with clear = 0, then `0x40` cleared) and
  `0x142fd41e8`; cleared by 3806859907 and 1613763817 (two commands'
  starts) too. [2.5-static]
- **tandem since**: a held vehicle in the traffic state leaves it by the
  setter alone (`moves::LeavesTraffic`, `engine/vehiclemove.cpp`
  `LeaveTraffic`, at the hold and at each move that finds the bit back),
  the crowd keeping its agent (and its despawn); never put back. The stall
  line says `in traffic`. [2.5-untested]
- **The hold taken away** (pair-partner-riders at main 6d0b2c1f,
  2026-12-06 12:56, host instance a's log): body 10295945, a parked crowd
  car of ours (hand-over flags 32: no driver) handed to the partner with
  its two riders, was held at 12:56:28.5 without bit `0x1` (no `left the
crowd's traffic state` line, which the one hand-over of a moving crowd
  car at 12:53 logged, `0x101 -> 0x100`, and which followed); 1.6 s later
  it stalled 4.4 m off with a driver, `a crowd vehicle true`, in traffic
  (`IsInTrafficPhysicsState`, `0x14081c4c8`: bit `0x1` while its globals
  `0x143917058` = 1 and `0x143917090` = 0, read live on instance a). Every
  move in between found `0x1` without `0x100`: the hold bit was cleared
  and the traffic bit set after the hold, by an engine path. Candidates:
  2793083181 (`0x142b94c98`, clears every bit) from the vehicle AI
  commands' `0x142fd3630` (places the car at a `WorldPosition`, then clears
  all; its caller `0x142fd2dc4` is in a vtable at `0x1437b7dc8`),
  `0x142c76420` (questForcePhysicsWakeUp's area) and DriveToPoint; the
  bit set again by 3560837705 (`0x14081fdc0`, a traffic object adopting
  its vehicle: setter `0x1`, then `0x40` cleared, reached through a vtable
  at `0x143075550`). Which ran is not known. [2.5-verified: the log, the
  live read] for the state, [2.5-static] for the candidates
- **tandem since**: the hold is asked again at every move
  (`moves::MayHold(hold, teleportOnly)`), which sets `0x100` back and
  takes the car out of traffic again; a hold found gone is said once per
  body (`moves::HoldLost`, `lost its kinematic hold (physics state N,
…)`) and counted in the move report; the stall line gives the raw
  `physics state` (`TandemWheels.PhysicsState`). If the state then shows
  `0x1` re-set at every frame, the engine's take-out (2725384453) is the
  next step, the crowd's despawn of the car to be kept. [2.5-untested]

### 13.330 A vehicle's lamps and dents from a script: the controller's light mask, the destruction grid set (2026-12-11, the 2.51 exe decompiled, the 2.51 scripts read; not run)

- **`vehicleController.ToggleLights(on, type)`** (native `0x142694bd0` on
  2.51) reads its arguments and calls `0x142693390(controller, on, type)`
  with `on` and the type alone (`inTime`, `lerpCurve`, `loop` are read and
  dropped). That worker sets or clears the type's bits in a mask of the
  controller's persistent state (component `+0x98` → state, mask `+0x200`;
  bit `1`, the headlights, also sets the state's headlight mode first: off,
  or on or high beams as `0x142692c80` answers), then calls
  `0x1426934c0(controller, 0, ~mask)` and `(controller, 1, mask)`: the
  lamps off and on.
  [2.51-offline]
- **The vehicle's own state turns them**: `0x142693760`, reached when the
  controller state changes (`0x142692f2c`), calls the worker with mask
  `0x2f` on when the state (`+0x1F0`) is `On` (2), else `0x7f` off. What
  brightens a brake light while a car brakes, or lights its reverse lamps,
  was not found in these functions (another per-frame path, or the lamps'
  material); so a script's toggle of `Brake` on a copy may be undone, or
  stand against, whatever drives it. [2.51-offline]
- **Dents**: the destruction component (`vehicle+0x620`) keeps points,
  30 floats at `+0x100`: two layers (0 the body, 1 the roof) of 15, 3
  across and 5 along (row 0 the back: vanilla's `BackLeft`, `Back`,
  `BackRight`; row 4 the front).
  `VehicleObject.SetDestructionGridPointValues(layer, values, accumulate)`
  (native `0x1426373F0`, which calls `0x1426D20C0` with the component, the
  layer, the values and `accumulate`) stores the layer's 15 (`accumulate`
  false, as `OnVehicleQuestVisualDestructionEvent` does, final-2.51.reds 63116) or adds them,
  then builds a `VehicleGridDestructionEvent` (0x128 bytes, zeroed, so
  `damageMultiplier` 0: `state` the 16 cells after, `rawChange` and
  `desiredChange` each cell's change) and queues it on the entity
  (`entity+0xD8`, unless its status `+0x156` is 6 or 7): **a set fires
  `OnGridDestruction`**, with vanilla's handler's stim around the car
  (`CrowdIllegalAction`, 10 m, for a change under 0.03) and, on a bike
  with nobody driving, `TryToKnockDownBike` (`damageMultiplier >= 0`).
  [2.51-offline]
- **Cells are not points**: `VehicleGridDestructionEvent.state` holds the
  16 cells after a contact or a set; cell `c` (`0x1426D26D0(c, points)`) is 1
  less the area of a unit square whose corners are the points `a`, `a+1`,
  `a+3`, `a+4` (`a = c + c/2 + (c/8)*3`: 8 cells per layer, 2 across and 4
  along), each moved by its value: across by `+v` in the left column,
  `-v` in the right, along by `+v` in row 0, `-v` in row 4 (constants 1,
  -1, 0.5 at `0x1449FF494`, `0x1449FFDC8`, `0x1449FF2D8`); points 4, 7
  and 10 move nothing (vanilla sets them 0). A front pushed in by 0.6
  (points 12 to 14) reports cells 6 and 7 at 0.72 and nothing else. Until
  2026-12-13 tandem set a copy's points to its owner's cells (the first
  15 as layer 0, the 16th as all of layer 1): dents elsewhere than the
  owner's, and a report of the copy's that never matched its owner's
  word. `vehiclecombat::GridCells` is this formula,
  `GridPoints` its inverse by descent. [2.51-offline]
- **tandem since**: a shared vehicle's dents and parts off are its owner's
  word on every copy (`traffic.md`, "Dents"); brake, reverse and indicator
  lamps since 2026-12-20 too (§13.400).

### 13.345 Which vehicles are the crowd's own: `IsCrowdVehicle`, `IsVehicleParked`, the quest bit (2026-12-13, the 2.51 exe read; not run)

Three natives of `vehicleBaseObject` say what spawned or drives a vehicle,
read from their handlers (`rtti.json`):

- **`IsCrowdVehicle`** and **`HasTrafficSlot`** are one handler
  (`0x142635C40`): the vehicle's +0x948 holds a live traffic slot. A car
  the crowd's traffic drives, or drove until it lost its slot.
  [2.51-offline]
- **`IsVehicleParked`** (`0x1426371A0`, calling 2121601085,
  `0x14261E170`): the entity stub system's `FindStub` (slot +0x1D0) of the
  vehicle's id, then the stub's state (+0x30) field +0xB8 compared with
  the name `<PARKED_CROWD>` (`0x9207CA5945DD81E2`, found in `names.txt`):
  true exactly for a car the crowd parked. A car a quest or a community
  spawned has another class there. [2.51-offline]
- **`IsInQuestOrScenePhysicsState`** (`0x142637C80`): bit `0x80` of the
  physics state (+0x260, §13.155): only while a quest or a scene drives
  it. [2.51-offline]
- **A crowd manager names its agents' stubs**: when it takes a stub as
  its agent (`0x1427BBA80`, the stub's creation callback), it writes the
  stub's state +0xB0 = 0 and +0xB8 = its own name (manager +0x188, set by
  its constructor `0x1427B7B50` from the crowd's `0x142797810`:
  `<CROWD_PEDESTRIAN>` `0x944654F3C3549206` for the pedestrians',
  `<CROWD_VEHICLE>` `0x847BDA445D0037E3` for the traffic's). Dropping the
  agent (`0x1427BB220`) does not touch that field: a traffic car keeps
  `<CROWD_VEHICLE>` on its stub after it loses its traffic slot (its driver
  fled). A car a quest or a community spawned has neither. [2.51-offline]
- `VehicleObject.IsQuest()` is the persistent state's quest-importance
  mark (`MarkAsQuest`, set by `SetAsQuestImportantEvent`): the highlight,
  not "a quest's car". A quest car that is not highlighted reads false.
  [2.51-offline]
- **tandem**: what our game takes out of its world where another game
  runs the street is only what is positively the population's own
  (`traffic::OneSidedOurs`: a traffic slot or the traffic's class on its
  stub, `TandemWheels.CrowdSpawned` reading it as `IsVehicleParked` reads
  its own, the parked class, a police car without its crew, a wreck),
  never a car with a pinned NPC aboard
  (`traffic::SeatKept`). Before, every dynamic wheeled vehicle without the
  highlight went, a quest's unmarked car with whoever sat in it too.

### 13.400 What lights a vehicle's brake and reverse lamps and its indicators, and its horn (2026-12-20, the 2.51 exe decompiled, the 2.51 scripts read; not run)

Follows §13.330. Functions by address-library hash (2.51 address).

- **The lamps are the controller's light components**, a list at
  `vehicleController` (RTTI 0xD8 bytes) +0xB8, count +0xC4, entries of
  0x18 bytes (a light component handle, its type mask at +0x10:
  `vehicleELightType` is flags in RTTI, Head 1, Brake 2, LeftBlinker 4,
  RightBlinker 8, Reverse 16, Interior 32, Utility 64, Default 47, Blinkers
  12; the script dump's 0..8 are wrong). `0x142694220` walks it and applies
  a functor to each light whose mask meets the asked one; each functor ends
  in the light component's parameter set (`0x14226C7A0`: intensity, time,
  curve, loop). [2.51-offline]
- **On and off**: the lamps call (1646139387, `0x1426934C0`: `void
(controller, bool on, uint32 mask, float time, CName curve, bool loop)`,
  the curve and loop read from the stack at +0x45, +0x52) sets each light
  to its own intensity (+0x210) or 0. `ToggleLights` reads its `inTime`,
  `lerpCurve` and `loop` and drops them (§13.330): a script toggles a lamp
  steady, never blinking. [2.51-offline]
- **Brake lamps** (1707347893, `0x142693600`: `void (controller, bool)`,
  nothing when the state's +0x1F4 freezes the lamps): the Brake lights to
  intensity 1.0 on; off, back to their own (a tail lamp) while the
  headlight mode (state +0x1F8) is not Off, else 0. Called only by a
  wheeled vehicle's drive update (3222407986, `0x14268FF00`, from the
  physics model's update `0x1426BC610`, 2812745220): when the brake input
  (vehicle +0x264, or +0x268 in reverse, at least +0x2BC) goes from zero
  to non-zero, and back; the input it keeps at vehicle +0x2C0 (non-zero:
  bright; its call at +0x2B0). `SetLightStrength(Brake, 1.0)` gives the
  same light by script; its reset gives the tail lamp whatever the mode.
  [2.51-offline]
- **Reverse lamps**: the gearbox (vehicle +0xBC8 of a
  `vehicleWheeledBaseObject`, 0xC10 bytes; no RTTI class) gear at +0x1C8
  (-1 while it shifts, the gear it goes to at +0x1C4); its gear set
  (3572502876, `0x1426B8C60`, and the shift `0x1426B8970`, 2988707990)
  turns mask 16 on at gear 0 and off leaving it. [2.51-offline]
- **Indicators**: a vehicle's update (2709001554, `0x142621270`) reads its
  traffic agent (vehicle +0x948, §13.345) byte +0x438 (0 none, 1 left, 2
  right), keeps it at vehicle +0xB42 as a short (-1 left, 0, 1 right;
  written nowhere else in the exe: a car never in traffic keeps the 0 it
  was allocated with, not traced) and on a change turns both off, then the
  one on with time 0, the curve `default_alarm` (`0x2F74DEF21C68AFB0`) and
  loop on: the blink is the light's looped curve. A copy has no traffic
  agent: nothing turns its indicators back. [2.51-offline]
- **The traffic's horn**: the same update builds a
  `vehicleTrafficAudioEvent` (its `audioAction`, the agent's +0x334, then
  -1) and queues it on the vehicle, which fires the script's
  `VehicleObject.OnTrafficAudioEvent` (vanilla's body is empty: the sound
  is native). Quest, probability and player honks go through
  `VehicleComponent.ToggleVehicleHorn` (`m_hornOn`) to the native
  `ToggleHorn`. [2.51-offline]
- **Doors**: `VehicleComponentPS.GetDoorState(EVehicleDoor)` reads them;
  `VehicleQuestChangeDoorStateEvent { ForceOpen | ForceClose }` queued on
  the persistent state opens or closes one (a `VehicleDoorOpen` or
  `VehicleDoorClose`, final-2.51.reds 145739). [2.51-offline]
- **tandem since** (`traffic.md`, "Lamps, horn and doors";
  `plugin/src/engine/lamps.cpp`, feature `vehicle lamps`): the owner reads
  +0x2C0, the gear and +0xB42; a proxy gets the brake lamps call and the
  lamps call as the engine makes them, its horn and doors by script.

### 13.401 A vehicle's glass: the scripts' way to break a pane, none to read one (2026-12-20, the 2.51 exe and scripts read; not run)

- **Breaking**: `VehicleGlassDestructionEvent { glassName }` (RTTI
  `vehicleGlassDestructionEvent`, 0x48 bytes, `glassName` +0x40) queued on
  the vehicle breaks the pane whose component is that name: vanilla's
  `VehicleComponent.DestroyRandomWindow` (a damage stage, final-2.51.reds 64755) names one of the record's `Destruction().Glass()`
  (`VehicleDestructibleGlass_Record`: `Component`, `Effect`, `Broken`,
  `GridCells`, `Threshold`, `IsWindshield`), and
  `OnVehicleQuestWindowDestructionEvent` (65890) a quest's
  (`vehicleQuestWindowDestruction`: `window_f`, `_fl`, `_fr`, `_bl`, `_br`,
  `_b`). [2.51-offline]
- **Only scripts make that event**: its vtable (`0x144817138`) is
  referenced by the RTTI constructor alone (`0x1425C6320`), its class
  getter (`0x1425B9D30`) by its registration alone, its names by RTTI
  alone; no code holds its CName hash. A pane a bullet or a crash breaks
  goes another way inside the engine, not found (the record's `GridCells`
  and `Threshold` suggest the destruction grid, §13.330, untraced; the
  grid's render update `0x1426D34F0` walks mesh components, no glass).
  No script reads a pane's state. [2.51-offline]
- So a copy can break the pane its owner names, but the owner's game
  cannot tell which pane its engine broke: inventory 23 needs that read
  found (the engine's glass break, or the component it hides) or measured
  in game.

### 13.402 A car's radio is the game's station: song by name, no position (2026-12-20, the 2.51 exe read; not run)

- **A station is one object per game**, not per car: the audio system
  (`[0x144FC5C20]+0xC8`, then +0xE0) finds it by name (`0x140A0F8D0`); a
  car's radio component (vehicle +0x608) holds only which station (+0x15C,
  an index into a table of names at `0x14500C6D0`, 15 of them; 0x19 and
  0xF7 two more). `GetRadioReceiverTrackName` (`0x142637280`) reads the
  station's state (+0x148: 0 playing, its track +0x158; 5, +0x178).
  [2.51-offline]
- **A song is asked for by name**: `GameAudioSystem.RequestSongOnRadioStation
(station, song)` (`0x141DF0720` → `0x140A0F4E0`) stores the song at
  +0x1E8 (with whether the station lists it, +0x1F0) under the station's
  lock (+0x219) for its update to start; nothing there takes a time or an
  offset. A track is a Wwise event (`audioRadioTrack.trackEventName`): its
  point is Wwise's own, inside the exe's static sound engine, no seek
  found. [2.51-offline]
- So the driver's station and song reach a passenger (`vehicles.md`,
  "Inside the plugin"), the same point of the song does not (inventory 26);
  the radio's volume is each player's own audio setting.

### 13.416 Why deleting a car someone had just left froze the game, and its safe removal (2026-12-20, the 2.51 exe decompiled; not run)

- **A deletion is a dispose on the deleting thread.** Codeware's
  `DynamicEntitySystem.DeleteEntity` is the population system's
  `RemoveEntity`, then `DeleteStub` (§13.101). On 2.51 `RemoveEntity`
  (slot +0x1F8, hash 46405381, `0x142789100`) finds the stub (the stub
  system's +0x1D0), takes a registration still pending out of the list at
  +0x60 (lock +0x58), appends the id to the removed list +0x78 (lock +0x70)
  and, for an entity it spawned (its map at +0x1D8, the entity at the
  entry's +0x10), calls `0x1417ACB70` at once, then the stub system's
  +0x200 (the stub forgets its entity). `0x1417ACB70` is the entity's
  dispose (`entEntity.Dispose`'s, `engine/guards.cpp`): with its status
  +0x156 in 2..5 it posts a removal (type 3) to its scene
  (`**(entity+0xB8)`, `0x1418E5A00` → `0x1418E5F50`, §13.157's request),
  else it only sets +0x15C bit 8. [2.51-offline]
- **So it is §13.157's crash.** While the scene's async detach phase is on
  (scene +0x229F5C) that request runs at once on the caller's thread
  (detach, Uninitialize), and an entity already in the phase's batch is
  detached on two threads: §13.6's stack is that (the fault inside
  `EntityScene/DetachAsync`, `0x140DBB958` on 2.50, an entity's own virtual
  call on an entity already freed). Our script ticks may run on job threads
  beside the phase (§13.157), and §13.6's `vehicle clear` deleted from one.
  [2.51-offline]
- **Why a car someone had just left**: an entity is in the batch only with
  a request pending (its +0x68 & 0xF, where the scene de-duplicates them).
  The car deleted with its occupant seated or 0.3 s after an unmount crashed;
  deleted 1.5 s after its occupant's body went (§13.101), and in every sweep
  since (`drive`'s `vehicle clear`, `garage-summon-other`'s old copy after
  5 s, each test reset's `ClearTestCars`), it never did. The likeliest: a
  mount or an unmount (the occupant's transform parented to a seat slot and
  back) leaves the car a scene request in flight for a while. Which request
  was not read. [unverified]
- **tandem** (`traffic.md`, "Left over"; `scripts/tandem/Leftovers.reds`): a
  body someone sat in is deleted only on the game thread's frame
  (`TandemWheels.RemoveLeftover`, `wheels_natives.cpp` `RunGatedDeletes`), the
  dispose gate's read just before it (attached, no request pending, the
  phase off: the removal is then queued, not run at once), never with anyone
  mounted in any of its seats (a stale mount whose body is gone included),
  a leaving player's body still there, or less than 5 s since anyone was in
  it. The gate off, it stays (`car left behind`). Every other deletion of a
  vehicle of ours goes the same gated way (`TandemEntities.Delete`:
  `TandemWheels.DeleteVehicle`, `TandemEntities.DeleteNow`, four a frame; a
  summon's old copy, a race car, a retired proxy, a test reset's copies);
  with the gate off those are deleted as before. A small race remains
  between the gate's read and the engine's own (§13.157). [2.51-offline]

### 13.407 A vehicle's guns aim at a world point the update sets; the Basilisk's turret is two animgraph variables (2026-12-20, the 2.51 exe with `tools/re` (disassembly, Ghidra), the Basilisk's entity, rig and animgraph from the game's archives with `tools/archive/rdar.py` and `cr2w.py`, read-only; not run)

Used by `plugin/src/engine/turret.cpp` and `Wheels.reds` `Turret`
(`architecture/vehicle-combat.md`, "A guest on someone else's gun").

- **The weapons' aim point is `vehicleBaseObject` +0xB34** (three
  floats, world). The vehicle's update (`0x142621CB0`, 66721519) runs its
  weapons while a player drives it, or its NPC combat (+0xB74) or +0x6C5
  is set, and it has weapons (+0xB2C, the count of the array at +0xB20,
  0x68 bytes each). It first sets the point: from the NPC target
  (+0xB7C, which `NPCShoot` writes with its request flag +0xB78 and its
  shot count +0xB88) while a shot is pending; else from the camera aim,
  the vtable's +0x3A8 (`0x142631920`, 1882525681; the same function in 7
  vehicle vtables), which casts a ray along the vehicle's camera
  (+0x548) and stores its end, then where it hit, at +0xB34..+0xB3C
  (its stores at +0x50F to +0x645, its return at +0x6AB; tandem hooked
  it until 2026-12-21).
  Each weapon whose entry's +0x64 is set then turns its placed component
  (the entry's +0x10 → +0xB0, local orientation +0xD0) toward the point
  within its limits (`0x142632290`, 293940795), and fires through
  `0x1426326A0` (2351967998), which copies the NPC target into the point
  only when a shot goes. `EnableNPCCombat` sets +0xB74 (`0x14263DE80`)
  and clears the weapons' disabled bits (+0x538's +0x68, `0x200 << i`).
  [2.51-offline]
- **A record's weapons are not a vehicle's guns.** The Rayfield Caliburn
  (`Vehicle.v_sport1_rayfield_caliburn_player`) lists two weapons, and
  its vehicle reads `IsArmedVehicle()` false at the wheel (the weapons'
  count; 2.50's native reads +0xB30, which 2.51's weapons fill,
  `0x142631020`, vtable +0x390, sets from +0xB2C): no weapons, so the
  update never reaches the camera aim and no point is written (4 runs of
  gunner-turret, 2026-12-20, `armed false`, 0 aims). The player cars with
  guns (Hellhound, Supron Kurtz, Galena Nomad, Shion Nomad) list nine
  and share a driver combat record whose type vanilla's hints test as
  `MountedWeapons` (`VehDataPackageHandle().DriverCombat().Type()`);
  the Caliburn's is another. [2.51-offline; in game 2026-12-20]
- **No script call sets the point**: `NPCShoot(point, 0)` still fires a
  burst (a pending request fires before its count is read), and the
  camera aim rewrites the point at every update. tandem hooks the turn
  (`0x142632290`: vehicle in rcx, the weapon's object, the weapon) and
  writes a remote gunner's point before it, for a vehicle given one
  (`TandemWheels.AimGuns`), whichever source set the point; NPC combat on
  runs the weapons of a car nobody drives. [2.51-offline]
- **The camera aim is skipped while a shot is pending, and nothing turns
  or fires before every weapon is in its slot.** In the update, NPC
  combat on and +0xB78 non-zero (`IsNPCShooting`: the burst's shots
  still to fire, which `NPCShoot` sets and each shot lowers) copy the
  NPC target into the point and skip +0x3A8. The weapons' loop (the turn,
  then the shot, `0x142631FD0`, also the vtable's +0x3B8 through a
  thunk) runs only when +0xB41 is set: `0x1426316C0`, at the top of the
  block, asks for the item in each weapon's slot (the entry's +8) and
  sets +0xB41 once every entry's object (+0x10) is found. A car whose
  weapons are not in their slots so keeps its first `NPCShoot` pending
  for good and never reaches the camera aim again: the hook on the
  camera aim (before 2026-12-21) never ran in gunner-turret (armed car,
  `armed true`, 10 shots asked, 0 gun aims, 2026-12-21; which of the two
  held is not known: `TandemWheels.GunsState` reads both, and the
  `gunner guns idle` fallback says them). [2.51-offline]
- **The visuals follow the weapons' orientation.** The Basilisk
  (`vehicleTankBaseObject`, 0xC20; entity
  `base\vehicles\special\v_militech_basilisk_01__basic_01.ent`, rig
  `…\rig\v_militech_basilisk_01__basic_01.rig`, 87 bones, animgraph
  `…\rig\v_militech_basilisk_01__basic_01_anim_graph.animgraph`) turns
  its turret by the float variables `turret_wide` (yaw, −360 to 360,
  bone `turret_wide_rot`, RotZ) and `turret_wide_vertical` (−40 to 70,
  `turret_wide_rot_vertical`, RotX), and its cannons by
  `cannon_horizontal_rot` (−10 to 10, bone `cannon`) and
  `cannon_vertical_rot` (−10 to 45). The tank's update (`0x14265C5F0`,
  3716354595, reached from `0x142707380`) sets `cannon_*` from weapon 0's
  orientation and `turret_wide` from weapon 1's, through `0x1418AE9F0`
  (the animation controller's float input), at every update: a script's
  `AnimationControllerComponent.SetInputFloat` would be overwritten. The
  graph has no look-at node, so the `LookAtAddEvent` probe of §13.70 could
  not turn it, whatever the part; that probe (`tools/game.sh cmd wheels
turret PART`, `wheels turret off`: a `LookAtAddEvent.SetStaticTarget` on
  the part, ten times a second) is gone, replaced by the hook.
  [2.51-offline]

### 13.408 A pane of a vehicle's glass, broken: its component turned off, a bit of the persistent state (2026-12-20, the 2.51 exe with `tools/re` (disassembly, Ghidra), RTTI and the game's scripts and records; not run)

Used by `Wheels.reds` (`TandemWheelsSync.Windows`, `BreakWindow`,
`WindowShot`, `VehicleObject.TandemPaneBroken`) and core's
`vehicle_combat::WindowBit` (`architecture/vehicle-combat.md`).

- **The engine's glass break is `0x1426D3F70` (3958905496).** Per pane
  (a struct: +0x8 its info, whose +0x40 says it may break and +0x48 holds
  the intact mesh component; +0x10 the broken component; +0x20 the effect;
  +0x28 the component's CName), it clears the intact component's
  `isEnabled` (`entIComponent` +0x8B) through its vtable +0x1E0 (`Toggle`
  false), turns the broken one on, spawns the effect, and lowers the
  cabin's acoustic isolation (vehicle +0x608, then +0x4D8 / +0x4DC; less
  for `window_f`, the CName at 0x14525EFA0).
- **A script reads a pane's state** as
  `FindComponentByName(name).IsEnabled()`: false once broken. The panes
  are the record's: `Vehicle.destruction` → `.glass` (an array of
  `VehicleDestructibleGlass`), each `.component` (`window_f`, `window_fl`,
  `window_fr`, `window_bl`, `window_br`, `window_b`, and variants such as
  `window_bl_02_01`) and `.effect` (`damage_windshield`,
  `damage_glass_fl`…). The Basilisk has none.
- **A script breaks one** with `VehicleGlassDestructionEvent{glassName}`
  queued on the vehicle (the path of a quest's
  `VehicleQuestWindowDestructionEvent`, final.reds
  `VehicleComponent.OnVehicleQuestWindowDestructionEvent`, whose enum
  `vehicleQuestWindowDestruction` numbers `window_f` 0, `fl` 1, `fr` 2,
  `bl` 3, `br` 4, `b` 5). Vanilla scripts break panes only for quests and
  on submersion (`DestroyRandomWindow`); a shot's break is native.
- **The saved state**: `vehiclePersistentDataPS` (0x220) `destruction`
  (`vehicleDestructionPSData`, +256) keeps `brokenGlass` (Uint32, +120),
  `brokenLights` (+124), `flatTire` (+128), `windshieldShattered` (+129),
  `windshieldPoints` and `detachedParts`; nothing in scripts reads them.
  [2.51-offline]

### 13.409 A car radio's song point: Wwise's own calls, exported by the exe; the game's sounds posted with themselves as the cookie (2026-12-20, the 2.51 exe with `tools/re` (export table, disassembly, Ghidra); not run)

Used by `plugin/src/engine/radio_song.cpp` and `Radio.reds` (`Drive`,
`FollowPoint`). The station's own code takes no time or offset (a song is
asked for by name): the seek is Wwise's.

- **The exe exports the Wwise API by its C++ names** (499 exports, 251 of
  them `AK::SoundEngine`): among them `PostEvent` (by id `0x143C90150`,
  2586650354), `SeekOnEvent` (by id, ms: `0x143C94390`, 63640013; by
  percent `0x143C94540`), `GetSourcePlayPosition` (`0x143C8E3F0`,
  4166718949), `MusicEngine::GetPlayingSegmentInfo` (`0x143C3C7F0`,
  1691622205), `Query::GetPlayingIDsFromGameObject`,
  `Query::GetEventIDFromPlayingID` and `GetIDFromString`.
- **Every sound of the game's is posted by two functions** (`0x1438CFA10`,
  2111179011, and `0x1438C1FB0`, 1497764821; a third caller of `PostEvent`
  is `0x1438CA7AB`): one object per sound, its event's CName at +0x08,
  looked up in the audio event table (`[0x144FD3D78]+0x58`, the Wwise id
  at +0x30 of the entry, `0x811C9DC5` for none); its game object at
  [+0x30]+0x10; its flags byte +0x58 (bit 0 or 3: `0x303300` /
  `0x307F10`, music sync with `AK_EnableGetSourcePlayPosition` and
  `AK_EnableGetMusicPlayPosition`; bit 4 adds `0x100000`); the callback is
  `0x1438D4820` (2813533395) and the cookie the object itself; the playing
  id goes to +0x44. A sound with a start time (+0x10, seconds; folded by
  +0x54, a loop length) is moved there right after its post by
  `SeekOnEvent(id, object, ms, false, playing id)`: the game already seeks
  its own sounds.
- **A car's song is its station's**: `0x14264D780` (2041320625; the
  radio component vehicle +0x608, as `GetRadioReceiverTrackName`
  `0x142637280`, 1817125969, reads it) finds the station by name in the
  audio system (`[0x144FC5C20]+0xC8`, +0xE0) and returns its song's event
  CName (+0x158 while it plays, state +0x148 0; +0x178 in state 5).
  `GetRadioReceiverTrackName` then maps it to the song's localisation key
  through `audioRadioTracksMetadata` (entries of 0x20: `trackEventName`
  +0, `primaryLocKey` +0x10): scripts see the key, not the event.
- So the point of a car's song is Wwise's point of the playing sound whose
  event CName is the station's song: kept by a hook on `PostEvent` (sounds
  with a readable point only), read with `GetSourcePlayPosition` (or the
  music segment's `iCurrentPosition`) and set with `SeekOnEvent` on that
  playing id. Whether the radio's songs are posted with a readable point
  is not yet seen in game: if not, the read fails and the song plays
  from its own point (`radio song unmatched`). [2.51-offline]
- **In game, no point read yet** (`pair-radio-point`, 2026-12-21, an
  instance on a PulseAudio null sink, a real output device for Wwise): the
  station's song named (`radio_station_03_elec_ind`), no readable sound of
  that name among the 32 kept in the 2 s after tuning in. The hook now also
  keeps every post by its Wwise event id (1024 buckets), the song's id
  computed as `GetIDFromString` does (FNV-1, 32 bits, of the lowercase
  name; `0x811C9DC5` its basis), and `RadioSongWhy` says which step
  fails: no song named, its event not seen posted, or posted without a
  point Wwise reads (its flags). [2.51-offline]
- **In game, the radio's songs ask for no point** (`pair-radio-point`,
  2026-12-21): `mus_radio_03_elec_ind_neuron` posted (playing id 371),
  its station's sound's flags byte 0x00, so posted with flags `0x19`
  only and `GetSourcePlayPosition` fails. The hook now adds the request
  to those posts (§13.426). [2.51-tested]

### 13.418 A radio station's songs are its own sounds: where a song's playing id is (2026-12-21, the 2.51 exe with `tools/re` (exports, xrefs, disassembly, Ghidra); not run)

Used by `plugin/src/engine/radio_song.cpp` (`StationSoundOf`,
`RadioSongWhy`, the feature turned off at run time) and
`Radio.reds` `Drive` (§13.409).

- **Every sound goes through the exported `PostEvent` by id**
  (`0x143C90150`): its only callers are the game's two sound posts
  (`0x1438C1FB0`, `0x1438CFA10`'s path) and the audio system's update
  (`0x1438CA6C0`, posting queued sounds with flags `0x11` and the callback
  `0x1438D4880`, from `0x1409F8700`); `PostEvent` by name or wide name,
  `DynamicSequence`, `PostTrigger` and `ExecuteActionOnEvent` by id have no
  caller of the game's. So a radio song is posted there or not at all.
  [2.51-offline]
- **A station is an emitter of its own** (vtable `0x1444EEF70`, 0x220
  bytes, made by `0x140A0E210` for each station of the audio system's
  list): its sounds at +0x58 (count +0x64), each entry pointing to a game
  sound (event CName +0x08, playing id +0x44, state +0x59, stop flag
  +0x5B). Its song stops by those (`0x1409FEE10`, 2762084546, vtable +0x10:
  `StopPlayingID` on +0x44 of each sound whose CName is the song;
  `0x1409FEEB0`, 2026510600, the same for states under 6 but 3); its play
  (vtable +0x08, `0x1409FEDA0`, 1619530858) sets the sound's +0x30 (the
  emitter's object when none) and queues it to the audio system
  (`0x1438C5F10`), which posts it on a later update. [2.51-offline]
- **The station's state machine** (`0x1409E7CA0`, 981013554): +0x148 the
  state (0 playing, 2 changing, 5 another), +0x150 the next song, +0x158
  the song, +0x1E8 a song asked for (`RequestSongOnRadioStation`,
  `0x140A0F4E0`, 3414298991), +0x120 its songs; `0x1409E6FE0` picks the
  next song at random from those not yet played (+0x160, count +0x16C).
  The station list (`0x140A0F8D0`, 4221769413): data +0x00, count +0x0C,
  a station active by +0x21A; reached at `[[0x144FC5C20]+0xC8]+0xE0`.
  [2.51-offline]
- So the song's playing id is the station's sound's +0x44, readable without
  the `PostEvent` hook, and its flags byte (+0x58, §13.409) says whether its
  point can be read at all. pair-radio-point found the song not posted
  0.23 s after tuning in (409 posts since load, 2026-12-21): the song is
  posted by the audio update once queued, later, and the point was looked
  for only 2 s. In game the radio's songs ask Wwise for no point (their
  flags byte 0x00, §13.409): the hook asks it for them, §13.426.
  [2.51-tested]

### 13.426 The radio's songs asked for their point: the audio metadata names them, the post's flags take Wwise's position bits (2026-12-21, the 2.51 exe with `tools/re` (strings, disassembly, Ghidra); not run)

Used by `plugin/src/engine/radio_song.cpp` (`BuildSongs`, `PostDetour`,
`RunRadioSong`).

- **Wwise 2023.1.19** (its source paths in the exe's strings,
  `wwise_v2023.1.19`). Its `AkCallbackType`: `AK_EnableGetSourcePlayPosition`
  `0x100000`, `AK_EnableGetMusicPlayPosition` `0x200000`, outside
  `AK_CallbackBits` (`0xFFFFF`): they ask Wwise to keep the point, no
  callback is called for them. The game's own posts use them: flags bit 0
  `0x303300`, bit 3 `0x307F10`, bit 4 `0x100000` alone, with its callback
  `0x1438D4820` and the sound as cookie, `| 0x19` always. [2.51-offline]
- **A song is posted by the sound slots' update** (`0x1438CF480`, the
  audio system's slots of 0x60 bytes at `[0x144FD3DA0]`, state +0x59, from
  `0x1438CA6C0`; `0x1438CFA10` and `0x1438C1FB0` its posts): the station's
  play (`0x1409FEDA0`) queues a request to `0x1438C5F10`, which fills a
  slot (CName +0x08, flags byte +0x58 from the request's byte +0x00), and
  the update posts the slot by the event looked up by that CName, the
  flags from +0x58, the game's callback, the slot as cookie, on its two
  paths (an external source or not). The second queue of `0x1438CA6C0`
  (flags `0x11`, callback `0x1438D4880`) is not a slot's. [2.51-offline]
- **The radio's songs by name**: `GetRadioReceiverTrackName`
  (`0x142637280`, 1817125969) asks the audio metadata by class and name,
  `0x140511BE0` (800336043; its second argument the name
  `radio_tracks_metadata`, CName `0xD189E88520F24F7F`, written by
  `0x140028DC0`; the first unused; the class `[0x144FC25B8]`, checked by
  the lookup), and reads its `radioTracks` (+0x38, count +0x44, entries of
  0x20, `trackEventName` first): the station's song (+0x158) is one of
  those event CNames. RTTI (2.50 dump): `audioRadioTracksMetadata` 0x48,
  `radioTracks` +0x38; `audioRadioTrack` 0x20, `trackEventName` +0x00.
  [2.51-offline]
- So the hook, for a post with the game's callback whose cookie's CName
  (+0x08) is one of those songs, ORs `0x300000` into its flags: Wwise
  keeps the point (read by `GetSourcePlayPosition`, or the segment's by
  `GetPlayingSegmentInfo`) and the game's callback sees nothing new. The
  songs are read on the game thread from the first frame on (once a
  second until the metadata is loaded) into a fixed table the posting
  threads only read. Whether the point is then read and the seek moves
  the song in game: `pair-radio-point`. [2.51-offline]

### 13.410 Where a body rides in a vehicle: the `trunk_body` occupant slot, absent from the AVs, the bikes, the Basilisk and three cars in four (2026-12-20, the 2.51 archives read with `tools/archive/rdar.py`, the 2.51 TweakDB with `tools/archive/tweakdb.py`, the RTTI dump of 2.51, final.reds 2.51; not run)

- **The slot is an occupant slot.** A vehicle template's
  `gameOccupantSlotComponent` named `OccupantSlots` (a subclass of
  `entSlotComponent`, RTTI: `slots`, `fallbackSlots`, and its own
  `slotData`) lists the seats and, on some vehicles, `trunk_body`: the
  Archer Hella's (`v_standard2_archer_hella_player`) holds
  `seat_front_left`, `seat_front_right`, `seat_back_left`,
  `seat_back_right`, `trunk_body`, each with a `gameOccupantSlotData`
  (workspot, role `Passenger`). Vanilla mounts a disposed body there
  (`VehicleComponent.MountEntityToSlot`, final.reds 2.51:64270, with
  `preservePositionAfterMounting`) and offers the disposal only when
  `VehicleDataPackage_Record.CanStoreBody()` (:145024). [2.51-offline]
- **Who has it.** Read from the templates' compiled data (the slot's name
  among the package's names): of the Excalibur
  (`Vehicle.av_rayfield_excalibur`) and the Manticore
  (`Vehicle.av_militech_manticore`), both four-seat AVs, the Basilisk
  (`Vehicle.v_militech_basilisk`: four seats and `gunner_back_left`) and the
  Quadra Type 66, none. Of 65 vehicle templates drawn at random among the
  356 the TweakDB's vehicle records name (61 found in the archives): 20 of
  the 24 whose records set `canStoreBody` hold it, 3 of the 37 that do not
  (no bike among them). So `canStoreBody` is not the slot: a script reads
  the slot itself. Of 1253 car records, 412 set `canStoreBody`; no bike
  record does. [2.51-offline]
- **Read from a script**: `SlotComponent.GetSlotTransform(slot, out
transform)` (final.reds 2.51:127301; native on `entSlotComponent`) on
  the vehicle's `OccupantSlots` component answers false for a slot it does
  not have; `VehicleComponent.HasSlot` (:62110) reads only the seat set
  record, never `trunk_body`. [2.51-offline]
- Used: core `story::CarryWay`, `Spectate.reds` `ChooseCarry` (a watching
  guest's V in the host's vehicle: mounted to `trunk_body` when the copy
  has it free, else placed at its first seat slot each check);
  `Vehicles.reds` `OccupantSlot`; scenarios `spectate-ride`,
  `spectate-ride-av`. Whether the mount on `trunk_body` holds a player
  (not a dead NPC) on a moving car stays [unverified] (§13.27).

### 13.417 A vehicle's horn before its attach: `ToggleHorn` reads a component the attach sets up (2026-12-20, a guest's minidump and the 2.51 exe with `tools/re`; not run)

- **The crash.** A guest, 0.25 s after it spawned a proxy of a host's
  crowd car: access violation reading 0x950 at `0x14264D944`, on the
  script thread. Script frames: `TandemTraffic.Drive` →
  `FollowSignals` (locals: word 16, the horn bit alone) →
  `vehicleBaseObject.ToggleHorn(true)`. [2.51-offline]
- **`ToggleHorn`** (handler `0x142635720`, function object `0x1462EC228`,
  registered just before `ToggleSiren`'s): with `toggle` true it calls
  `0x14264D920` on the vehicle's +0x608, a native object of its own (no
  RTTI). That reads +0x138 (the vehicle), then +0x948/+0x950 of it,
  when its byte +0x448 is 2. [2.51-offline]
- **+0x608's object** is built with +0x138 null and +0x448 at 2
  (`0x142644950`). `0x142644CF0` sets +0x138 (the only writer found
  beside it), called by `0x142618E70`, the base vehicle's attach. The
  vehicle's vtable +0x160 (`0x14265B580`, entity attach) calls
  `0x142618E70` first. `ToggleSiren` (`0x1426357F0`) never reads +0x138.
  [2.51-offline]
- **Entity attach** (`0x1417AC190`): status +0x156 = 3, the components'
  attach (vtable +0x180), the entity's +0x160, then status 4.
  `Entity.IsAttached` is status == 4 (2.50 handler `0x140C92AB0`). An
  entity that `DynamicEntitySystem.GetEntity` returns can be short of
  that. Once `IsAttached` is true, the horn's object is set up.
  [2.51-offline]
- **In tandem**, `TandemTraffic.Drive` takes a proxy's body only once it
  is attached (`Traffic.reds`).
- **`FindEntityByID` does not find such a body yet**: a proxy killed as
  its body came (`GetEntity` had it, 0.2 s after its spawn) took its
  `Kill` and ragdolled, but the blood pool queued for it then, looked up
  by `FindEntityByID` on the next tick, was dropped as gone (corpse-rest,
  2026-12-21; no pool line in 9 s). A proxy's owed death and its pool
  now wait for `IsAttached` (`Npcs.reds` `LiesDown`, `Corpses.reds`
  `TickBleeding`). [inferred]

### 13.432 Passenger combat's `GameplayRestriction.Firearms` (tags `Firearms`, `NoGrenadeOrGadget`: firearms only) outlives a forced exit: `CombatEvents` has no `OnForcedExit`, and the base one's `SetVehicleStatusEffects(false)` skips it (2026-12-21, `final-2.50.reds`; the 2.51 TweakDB read with `tools/archive/tweakdb.py`; pair-arms after pair-car-gunfight-guest, 2026-12-21 15:43, logs read; not run)

- `CombatEvents.OnEnter` (passenger combat, vehicle state 2, `:548388`)
  puts `GameplayRestriction.Firearms` on V (`SetFirearmsGameplayRestriction`,
  `:281733`); only its `OnExit` (`:548418`) takes it off. Its other
  source, `SceneExitingCombatEvents` (`:548219`), has an `OnForcedExit`
  that calls its `OnExit`. [2.5-untested]
- `CombatEvents` has no `OnForcedExit`: an instant unmount leaves it by
  `VehicleEventsTransition.OnForcedExit` (`:286285`), whose
  `SetVehicleStatusEffects(false)` takes off `DriverCombatFirearms`, the
  bike's and `NoWeapons`, not `Firearms`. `DriverCombatEvents.OnForcedExit`
  calls its `OnExit` first (its `InfiniteAmmo`, `BaseStatusEffect.DriverCombat`
  off). [2.5-untested]
- `GameplayRestriction.Firearms`'s gameplay tags: `GameplayRestriction`,
  `Firearms`, `NoGrenadeOrGadget`: on foot V draws firearms only, no arm
  cyberware, melee weapon, grenade or gadget. A partner game's V put out
  of a seat by the test reset then held no Mantis Blades (`test arms: …
held no weapon, melee 0`, every report). [2.51-offline]
- In tandem, `TandemVehicles.Unseat` and `PutOut` take it off our V when
  its vehicle state was 2 before the unmount (`LeavePassengerCombat`), and
  both test resets lift it off a V on foot. [2.5-untested]

### 13.441 A car's radio names its song by its key, a station is asked for its event (2026-12-22, the 2.51 exe read with capstone, offline; a partner's log, not run since)

- **`GetRadioReceiverTrackName` answers the song's `primaryLocKey`**
  (`0x142637280`): it reads the station's song (2041320625, an event
  CName), finds it in `radio_tracks_metadata`'s tracks (+0x38, count
  +0x44, 0x20 bytes each) by `trackEventName` (+0x00) and returns that
  entry's +0x10, the key; none matched: 0. [2.51-offline]
- **So the track sent was a key** (`0xce73`, `0xce77`... in
  `pair-radio-point`, 2026-12-22, read from its partner's log: names that
  print empty), and `GameAudioSystem.RequestSongOnRadioStation`, which
  takes the event (§13.402), was given it: the station never took it ("the
  car still plays , not the driver's"), the copy never played the driver's
  song, and its point was never followed. Comparing a car's track with the
  driver's key stays right: both are keys. [2.51-offline]
- **Built**: the radio's songs read for their point (§13.426) keep each
  one's event and key; a passenger asks for the event the driver's key
  names (core `radio::SongForKey`; `TandemNative.RadioSongEvent`,
  `RadioSongName` for the log's event name). A key with no song here, or
  shared by two events, is not asked for (`radio song unmatched`, with
  the key). To see in game: `pair-radio-point`, the partner's "asked for
  the driver's song mus_radio_…" and "moved to their point". [2.51-offline]

### 13.451 The engine moves what it drives kinematically in PreBuckets, before what rides it is placed (2026-12-23, the 2.50 and 2.51 exes read with `tools/re` (disassembly, Ghidra); not run)

- **Who registers in PreBuckets** (group 3): the calls of the group
  registrar (UpdateRegistrar's RegisterGroupUpdate, address-library hash
  4259268103: 2.50 `0x1420B5370`, 2.51 `0x140E068D0`; arguments: the
  registrar, the group in `dl`, the system's class, the name, the callback, 0) with `mov dl, 3`, on both exes: `[U]/vehicleMoveSystem/Update`,
  `TransformAnimator/OnTick`, `DeviceSystem/TickDeviceVisibility`,
  `EffectorSystem/Tick`, `EnvironmentDamageSystem/Components`,
  `EnvironmentSystem/Tick`, `FunctionalTests/OnPreWorldTick`,
  `GuardAreaManager/UpdateCombatConditions`, `PlayerSystem/Tick`,
  `QuestsSystem/Tick`, `ShootingAccuracySystem/Components`,
  `SOSystem/Update`, `TransformsHistorySystem/Components`,
  `TweakActionSystem/PreBuckets`, `VisionModeSystem/Tick`,
  `WeatherSystem/Tick`; a bucket update `ProjectileSystem/TickPreBuckets`.
  In PreRenderUpdate (11): `EntityVisualController_Update`,
  `RuntimeSystemRendering/AttachPendingProxies`, `SceneSystem_Tick`,
  `EntityStubSystem/Update` and others. [2.5-static] [2.51-offline]
- **`vehicleMoveSystem`** (RTTI class, 0x90 bytes, vtable `0x1432803D8` on
  2.50): its `OnRegisterUpdates` (slot +0x108, `0x141908B74`) registers
  `[U]/vehicleMoveSystem/Update` in group 3 (`0x1421C8990`, `mov dl, 3`);
  the callback calls its slot +0x200 (`0x140BF11D4`) with the frame's
  delta, which walks its vehicles (entries keyed by entity id, about 0x9E0
  bytes each) and moves each along its path (`0x142BAB628`). Whether that
  path ends in the kinematic move (2933986803, §13.141) was not followed.
  [2.5-static]
- **What follows**: the engine's own movers (scripted vehicle paths,
  transform animators: lifts, moving platforms) run before the buckets
  (Vehicle, Character, AttachedObject, §13.229), where what is mounted to
  them is placed, so V riding one is placed against this frame's pose. Our
  script tick moves a copy in PostBuckets, after the buckets: the car is
  drawn where it was moved, V and the camera on its head where the car
  was a frame before (inferred, not measured: the camera watch,
  `docs/architecture/vehicles.md` "The ride's frame", measures it). The
  updates of group 3 run as jobs beside each other on worker threads
  (§13.229), `vehicleMoveSystem/Update` among them with its vehicles'
  physics: a move from an update of ours there is what the engine does
  itself. [2.5-static]

### 13.469 A bike has one seat and no passenger's animation; how a seat's data is found, and what reads a vehicle's seats (2026-12-24, the 2.51 archives with `tools/archive/rdar.py`, the 2.51 TweakDB with `tools/archive/tweakdb.py`, final-2.51.reds, the 2.50 exe with `tools/re/asm.py`; not run)

- **One seat.** All 116 records of type `Vehicle.Bike` list
  `seat_front_left` alone and have one action, `VehicleMount` on the
  interaction layer `seat_front_left`. Four data packages, three seating
  templates: `sportbike1_vehicle` (Kusanagi, 52 records),
  `sportbike2_vehicle` (Arch, 28), `sportbike3_vehicle` (Apollo, 36); each
  `Entering` 1.4 s, `SlideDuration` 0.3 s, `KnockOffForce` 13. Their 14
  templates have an `OccupantSlots` with `seat_front_left` on the bone
  `seat_front` (and slots for scenes: `big__sit_bike__sit_around`,
  `seat_front_walk_to`), its workspot
  `base\vehicles\common\gameplay\vehicle_motorcycle_workspot.workspot`
  for every bike. `seat_front` has no rotation in the three rigs: a slot's
  offset on it is right, forward, up. [2.51-offline]
- **No passenger's animation.** The sets of
  `base\animations\vehicle\sportbike{,2,3}\character\` have the rider's
  clips only (`enter_l`, `enter_r`, `exit_l`, `exit_r`, `idle_stand`,
  `drive_*`, `tpp_aim_*`, the additive leans, impacts and falls); listed:
  man, woman and big man (sportbike), V in third and first person, both
  bodies, on the three (`tpp_pma`, `tpp_pwa`, `pma`, `pwa`). The workspot's sets are switched on by
  the variable `sportbikeN_vehicle_seat_front_left` (`finalAnimsets`):
  `VehicleComponent.SetAnimsetOverrideForPassenger` names it from the
  body's slot, so a body in another slot plays none of them.
  [2.51-offline]
- **A passenger on a bike is held on the last frame of `enter_l`** (our V
  in the seat a session gives, with that variable on): its head bone read in
  game 0.26 m ahead of its seat and 0.29 m over it on the Arch, 0.17 and
  0.43 on the Kusanagi, that frame's (pillion-look, 2026-12-24). There the
  hips are 0.10 m under the seat to 0.02 m over it, and the first-person
  clip shortens `Spine1` to `Spine3` by 0.02 to 0.12 m each. The sitting and
  riding clips play for the driver only: `PassengerEvents` says `isDriver`
  false to the graph (`AnimFeature_VehicleData`), `DriveEvents` true each
  tick (548067, 548270). [2.51-tested]
- **The place behind the rider**, read off each bike's whole-body mesh
  (`base\vehicles\appearances\sportbike\proxy\`:
  `yaiba_kusanagi_basic_player_01`, `arch_nemesis_basic_player_01`,
  `brennan_apollo_police_basic_police_01`; the tops of the points within
  0.11 m of the middle), from the rider's slot: Kusanagi, a tail 0.17 to
  0.32 m up from 0.25 m back; Arch, a pad at 0.03 to 0.06 m to 0.50 m back,
  then down; Apollo, a pad at 0.11 to 0.14 m to 0.60 m back. The rider's
  hips sit 0.03 to 0.14 m over the slot. In `drive_slow_bike` the rider's
  right foot is down on the road; in `drive_fast_bike` both are up. In every
  clip its hands are on the rig's `steering_left` and `steering_right`.
  [2.51-offline]
- **A seat's data** is found by name in a walk of
  `gameOccupantSlotComponent.slotData` (`0x1408A308C`, entries of 0x50
  bytes at +0x1A0, count +0x1AC); no index is kept. Its attach
  (`0x140BEF048`, after `entSlotComponent`'s) and its detach
  (`0x1401E1FD0`) walk the same list and count the users of each workspot
  that is loaded. `HasOccupantSlot` (`0x142B99558`) reads the slots' name
  index alone (`stealth.md` §13.46). So a slot and an entry of `slotData`
  added before the attach make a seat. [2.5-static]
- **A seat on a bike already in the world** (the 2.51 exe with
  `tools/re/mem.py`'s `Exe`). A slot component's bindings (+0x140, one of
  0x28 bytes a slot: the animated component's counted handle +0x00, its bone
  +0x10) are sized and filled by `0x141731850` (hash 2482639100), run at the
  attach and again whenever the component's parent changes (`0x141731D90`,
  only once attached): for each slot, `0x141730530` (2666076295) with the
  binding, the slot and the component, which lets go what the binding held,
  then finds the body and the bone; a slot with no names is only let go. So
  one slot more, with one binding more, is as good as one built in. Of
  `slotData`, three functions read: the attach (`0x1421E5F20`, 1801003031)
  and the detach (`0x1421E6080`, 58135364), which count the users of each
  entry's workspot, and the lookup by name (`0x1421E62D0`, 2867207369:
  component, name, an entry to fill; false and a default one when it has
  none), which copies; its seven callers get a seat's data nowhere else. An
  entry added after the attach would be counted down and never up: answer at
  the lookup instead. A slot is found by name at `0x1417317E0` (688524786,
  2.50's `0x140202734`): it loads the index's size, its capacity, its table,
  then its nodes, in that order. The same hashes on 2.50. [2.51-static]
- **V's camera beside its spine.** In `player_{wa,ma}_fpp.ent` the
  `gameFPPCameraComponent` `camera` hangs on the slot `camera`, bone
  `Torso_fppCamera_Aim_JNT`, under `Torso_fppCamera_Control_GRP`,
  `Torso_Chest_Control_GRP`, `Torso_COG_Control_JNT` and the root: not under
  the spine or the head. In the reference pose it is 0.04 m ahead of the
  `Head` bone and 0.04 m under it, both bodies; in the bikes' clips 0.02 to
  0.12 m ahead of it and up to 0.27 m under it (Arch man, `idle_stand_bike`:
  head 0.63 m over the seat, camera 0.36). [2.51-offline]
- **Who finds a seat, in the scripts** (final-2.51.reds): by the record's
  seats: `HasSlot`, `IsSlotAvailable`, `GetSeats`, `GetFirstAvailableSlot`,
  `GetSeatsStatus`, `GetNumberOfOccupiedSlots`, the scanner's and the
  doors' `GetAnySlotAvailable` and `GetAnyDoorAvailable`, an NPC's search
  for a seat (464784) and the seat switches (282148 to 282449). By who is
  mounted: `GetAllPassengers`, `IsVehicleOccupied`,
  `IsAnyPassengerCrowd`, the exits asked of passengers. By a name they are
  given: `IsSlotOccupied`, the state machine's mount. By the slot list:
  `HasOccupantSlot`, called by no script. A seat no record lists is found
  by none that searches. In the engine the traffic's riders and
  `gameSimpleOccupantSlotSpawner` (on every bike, with no property set)
  were not followed. [2.51-offline]
- **The mount prompt** needs `IsNpcMountedInSlotPrereq` on
  `seat_front_left` to find no NPC: hidden on a bike a puppet rides. Its
  use goes through `gamevehicleVehicleMountableComponent.MountEntityToSlot`
  (289309), the vehicle's one door for it. [2.51-offline]

### 13.471 A passenger may scan and quickhack: nothing in 2.51's scripts, TweakDB or input files refuses it (2026-12-24, `final-2.51.reds`, `tweakdb_ep1.bin` and the install's `r6/config/inputContexts.xml` read; seen in game the same night)

- **Keys.** The contexts `VehiclePassenger` and `VehicleCombat` (leaning
  out) both include `VisionActions` (`VisionHold`, `VisionToggle`, `Ping`).
  The input machine's `vehiclePassengerContext.transitionTo` and
  `vehicleCombatContext.transitionTo` hold `allUIContexts` (TweakDB
  `playerStateMachineInputContext.<state>.transitionTo`, an array of
  strings), as the driver's do; `UiQuickHackPanelContextDecisions` refuses
  only the vehicle states 1 (driving) and 6 (driver combat), which have
  contexts of their own, and gives `UI_QuickHackPanelLocomotion`, without
  `Exit`: the key that accepts a hack (F, X on a pad) leaves the car only
  when no panel is open. [2.51-offline]
- **Restrictions.** The scanner is stopped by a status effect tagged
  `NoScanning` (`UpdateNoScanningRestriction`), the panel by one tagged
  `NoQuickHacks` or a scene tier of 3 to 5
  (`QuickhackModule.IsQuickhackBlockedByScene`); a seat's own
  (`SetVehicleStatusEffects`: `DriverCombatFirearms`,
  `DriverCombatBikeWeapons`, `NoWeapons`; `Firearms` while leaning out,
  §13.432) carry neither tag. [2.51-offline]
- **Lists.** `ScriptedPuppet` and `Device` build theirs without asking
  about a seat; `VehicleComponentPS.GetQuickHackActions` leaves out Take
  Control for a V in any vehicle, needs `Intelligence_Right_Milestone_1` and
  `player.vehicleQuickHacks.maxRange` (100 m) for the rest. [2.51-offline]
- **Time.** `TimeDilationFocusModeDecisions.ShouldActivate` refuses only the
  vehicle state 4 (getting in or out): a passenger's scanner slows the world
  to 0.03 and V to 0.1 as on foot. [2.51-offline] On foot or seated, only
  while `IsAnyEnemyOrSensorVisible` or `IsAnyActiveVehicleVisible`: at a
  parked car the panel opens at full speed. [2.51-tested] (`pair-seat-hacks`
  22:12, 2026-12-24)
- **In game** (2026-12-24 00:39, a passenger in a partner's standing car
  copy, `tools/pilot` holding Tab and pressing F): the scanner opened, and
  three programs of the panel uploaded one after the other to an NPC 11.5 m
  ahead through the windscreen; the world at 0.03 meanwhile. The
  scanner's target was the NPC, while `GetLookAtObject(player, false,
false)` answered V's own car at 0.52 m, and with line of sight and
  transparent things ignored (`true, true`) nothing. A side window, a
  moving car, a car or a camera as the target: not seen. [2.51-tested]

### 13.474 A vehicle deleted with V in it: V's vehicle state stays seated, and the vehicle camera reads a vehicle that is no more (2026-12-24, a crash dump and its log, 2.51; the 2.51 exe with `tools/re/mem.py`'s `Exe`; final-2.51.reds)

- **Seen.** Our copy of a partner's bike deleted by Codeware's
  `DeleteEntity` with V mounted on it: V at (0, 0, 0), mounted on nothing,
  a loading screen; 35 s later V's weapon drawn (its save's own at a reset),
  another loading screen, and 0.2 s after it a read of null at
  exe+0x26A3FE5. [2.51-tested]
- **The function.** `0x1426A3FD0` (hash 2294617448) places V's vehicle camera
  for its seat: `[camera+0x128]`, the vehicle (`0x1426A5DB0`, called next,
  takes its occupant slots at +0x648 and the seat's name at camera+0x360), read
  unchecked and called through +0x318. Three callers: two as V gets in
  (`0x142626A8B`, `0x142628963`: the vehicle's own functions, passing
  themselves), and `0x1426A8C10` (2629049704), the listener of an
  integer that compares it with 2 and 6 (`PlayerStateMachine.Vehicle`'s
  `Combat` and `DriverCombat`) and runs it when that answer changes. So
  neither entering nor leaving seated combat is safe with no vehicle; states
  1, 3 and 4 alone do not reach it. `0x1426A3ED0`, run as the
  camera lets go of its vehicle, puts its mark of combat (+0x358) back: once
  the engine has seen the vehicle go, only entering seated combat reads it
  (a vehicle deleted by the engine alone under a seated V, and under one
  shooting from its seat: V back on foot, no crash, the guard never asked;
  2026-12-24). [2.51-tested]
- **Why the state stays.** `PassengerDecisions` has no way out for an owner
  that is gone (`GunnerDecisions.ToExiting` asks `!IsDefined(owner)`); the
  forced exit (`VehicleEventsTransition.OnForcedExit`, 286285: state 0) runs
  on an unmount, which a deletion does not send. The `Vehicle` state machine
  is added and removed by the player's own handlers of the mounting events
  (`OnStartMountingEvent`, `OnStartUnmountingEvent`, 290140), which go by the
  event's `relationship` (type `Parent`, the other a `Vehicle`), and not at
  all with `silentUnmount`. `OnForcedExit` returns before it writes 0 while
  `wasSwitching` is set (a change of seats). [2.51-offline] That V's state
  was 3 until the weapon is inferred, not logged.

### 13.491 An NPC's own mind mounts it again: the `MountRequest` of its behaviour tree (2026-12-24, 2.51: `root.behavior`, `root_dmm.behavior` and `vehicle.behavior` read with `tools/archive`, `final.reds`; logs of seat-exit-in-wait, 14 exits)

- A puppet (an NPC) taken out by `IMountingFacility.Unmount` shortly
  after its mount was in the seat again 0.267 s later, each time, mostly until its
  player left: 8 exits of 11, up to 76 times in 20 s, no mount of ours asked. [2.51-tested]
- Every mount sends it an AI event `Mount` (an unmount `Unmount`), whose
  resolver sets the tree's argument `MountRequest` (`UnmountRequest`), a
  `MountEventData` in an argument declared `ISerializable`. The root tree goes
  to its vehicle branch while `MountRequest` is set and the body is not in that
  seat (`WaitingMountCommandCondition`, `MountRequestPassiveCondition`); the
  branch copies it to `MountData` and mounts from that (`MountToEntTask`, at
  once when `isInstant`), which sends `Mount` again. Only the in-vehicle
  branch, once it runs, sets it to null (`InVehicleDecorator`). The scripts' `HasNewMountRequest` and
  `MountRequestCondition` (every 0.20 s) read it too. [2.51-offline]
- `AIEvent` `InstantUnmount` queued on such a body halved the time to 0.133 s:
  no way out. [2.51-tested]
- The vehicle the mind has assigned (`HasVehicleAssigned`) stays set after the
  unmount; none of those conditions reads it. [2.51-offline]
- `AIComponent.GetBehaviorArgument` read as a `MountEventData` or an
  `IScriptable` gave null in that state (seat-mind, 2 exits): read it as its
  declared `ISerializable`. That it can be set to null that way from a script
  outside the tree, and that this ends it. [unverified]

### 13.495 Who sits where, in a save: the game drops a mount at the load when it does not have the body (2026-12-24, the four saves of pair-pillion-save on 9fdabb5d8; the 2.51 exe)

- A save's node `MountingStorage` is every mount of the moment: a count, then
  the children's entity ids, the vehicles', the slots' names. 18 to 32 there,
  most of them street drivers and passengers whose bodies are in no other
  node. A partner's puppet behind V on its bike is one more, its id nowhere
  else in the save. [2.51-tested]
- At a load (`0x1425220c5`) each entry's child and vehicle are asked of
  `gameIDynamicEntityIDSystem` (slot +0x1D8, `0x14238a8b0`); one "no" and the
  entry is taken off the list. An id of 10,000,000 or more (up to 16,777,214)
  is a yes only when it is in that system's own list; any other id is a yes.
  [2.51-offline]
- That list is in the save too (node `DynamicEntityIDSystem`: the next
  throw-away id, the next lasting one, a count, the ids): two in all four
  saves, no puppet's. The next id is kept, so the puppet's is not given out
  again. [2.51-offline]
- So the save of a rider whose partner sits behind loads with that seat
  empty, with tandem or without. Loading it is `tools/no-tandem-check.sh`
  with `SAVE` and `EXPECT`: not run yet. [unverified]

### 13.515 A bump throws an NPC off its bike by script, at half a player's force (2026-12-24, final-2.51.reds, the 2.51 TweakDB; logs of two rides)

- `VehicleObject.OnVehicleBumpEvent` (66808) gives a bike's bump with a
  vehicle to `VehicleComponent.HandleBikeCollisionReaction` (64512), and so
  does a front tyre lost over 5 m/s (`OnToggleBrokenTireEvent`, 291313). Only
  for a bike in the camera's view. Over `KnockOffForce` (13; for an
  `NPCPuppet` times `AIGeneralSettings.aiBikeKnockOffModifier`, 0.5: 6.5 m/s
  of velocity change) it queues, for an NPC, a forced ragdoll
  (`BikeknockDownEvent`) after 0.30 s, and for either rider
  `DelayedBikeKnockOffEvent` after 0.40 s, whose handler (64550) takes an NPC
  out of the seat (`UnmountFromVehicle`, instant) and knocks the bike over. A
  car has nothing of the kind. [2.51-offline]
- A puppet at a copy's handlebars is an `NPCPuppet`: the copy dented on a car
  at 14:08:31.367, the puppet in no vehicle at 31.815 (0.45 s), seated again at
  33.084; the owner's rider never left. [2.51-tested]
- Seated again, the body left the seat once or twice more within 2 s with no
  bump seen, in its riding pose, up to 114 m off. The forced ragdoll still on
  as it is mounted is the likely reason. [unverified]

### 13.518 A car hitting V on foot: the push grows with the car's speed (2026-12-26, game 2.50, exe read)

- `gameOnCarHitPlayer` (`PlayerPuppet.OnCarHitPlayer`: its `hitDirection`
  `+0x40`, `seperationImpulse` `+0x50`, `carId` `+0x60`) is made in two places. `0x142b92c80`
  (from `0x141235090`): the direction from the car to V, no impulse.
  `0x142af13d0` (from `0x14252ba54`, reached by the grid walk `0x140b3b4d4`):
  per vehicle an entry of place, reach, forward and a signed speed; past a
  threshold of that speed, V touched and on the side it moves to, with an
  impulse from `0x142ae43e4`. [2.5-static]
- `0x142ae43e4`: a part to the car's side (75 falling to 0 as V's height over
  the car's front goes 0 to 0.2 m, whatever the speed) and a part along the
  motion, 0 to 500 as the speed goes 0 to 50 m/s, and no more. [2.5-static]
- Where the entry's speed comes from (the runtime data's, §13.155, or
  another) was not followed. [unverified]
- The script queues `Attacks.CarHitPlayer` whatever the speed, once per 5 s,
  and gives V the impulse when it is not zero. [2.51-offline]

### 13.571 The physics state's bits 0x20 and 0x40: a vehicle not yet in the engine's physics; a copy held from its first frame may keep them (2026-12-28, the 2.50 exe read with `tools/re`, logs of game 2.51)

- **Set and cleared by the state's own setter** (2592348558, §13.155): `0x20`
  is set where a vehicle is attached (`0x140593118`, unless `0x80` is); both are
  cleared one after the other by `0x1404d9e88`, `0x14059bfb8` and `0x14250deba`,
  `0x20` alone by `0x1404da14c`, `0x1406e4980` and `0x1408a2c40`. [2.5-static]
- **With either set the body is an immovable one**, tandem's hold (`0x100`) let go
  or not (§13.155's rule: any bit but `0x1` and `0x10`): four hits on a partner's
  standing car at 8 to 11 m/s (`wheels-shove`): at state 32 up to the touch our car
  went from 10.8 to 0.8 m/s; at state 0, from 8.6, 9.7 and 8.1 to 4.7, 3.6 and 3.6;
  against a car of our own game from 9.6 to 5.1. [2.51-tested]
- **tandem since**: a copy given its weight is taken into the physics by the
  same setter (`engine::TakeIntoPhysics`), with ground under it. [2.51-untested]

### 13.651 A crash as a vehicle's part came off: an attached entity whose root has no owner (2027-01-01, a guest's game 2.51, its backtrace; the exe read and one function emulated)

- **The crash**: `+0x17A7792`, called from `+0x2705B99`, called from
  `+0x1768C6F`, on a street at night; no registers, no stack kept. One crash.
  [2.51-tested]
- **The path**: a part coming off a vehicle (`0x142704500`, by part name from
  `DetachPart`'s event `0x142639A20` or from the vehicle's own damage) asks the
  entity scene to move the part's components from the vehicle to an entity
  spawned for it. The job `0x1417688D0` takes them off the vehicle
  (`0x1417AE920`), gives each its new owner (component +0x50), picks the new
  entity's root again (`0x1417ACC70`, into entity +0xB0), then calls the part's
  callback `0x142704AC0`. That one goes on in `0x142705020`, for each
  `entPhysicalMeshComponent`: its place (`0x14180F7B0`), which marks its
  owner's transform changed (`0x1417A7610`, hash 2122649714). [2.51-offline]
- **The read**: the mark acts on an attached entity only (status +0x156 is 4),
  goes up to the entity its root hangs from, and reads
  `[[entity+0xB0]+0x50]+0x15A`. Emulated on a root with no owner it faults at
  `0x1417A7792`, the crash's address; with no root it faults earlier
  (`0x1417326CC`). So the entity was attached and its root there, its owner
  null or freed. [2.51-offline]
- **A way the engine makes one**: `0x1417ACC70` takes the entity's placeholder,
  else its only placed component that hangs from nothing; with none, or with
  two before any placeholder, it makes a new `entPlaceholderComponent` and does
  not set its owner. An entity's start sets every owner after that
  (`0x1417B0960`); the part's job set them before and does not again.
  [2.51-offline] But a part's entity starts empty, so with a placeholder of
  its own, which is then taken: that this is what happened is not shown.
  [unverified]
- **Not it**: an entity being uninitialized (`0x1417AC000`) loses its owners
  too, but with status 6, and its root with them. [2.51-offline]
- **tandem's part in it is not known.** It calls `DetachPart` for the parts a
  partner's car lost; the last loss it heard of was 138 s before.
  Riders mounted again and again are on no step of this path.
- **The guard** (`root owner guard`, `engine/guards.cpp`): the mark is skipped
  for an attached entity whose root has no owner and no attachment: a call
  that faults, or that does nothing when the mark is there already. It logs
  the entity, how many components it has and its root's class: a placeholder
  would confirm the way above. A root whose owner was freed, or one further
  up, is not guarded. [2.51-untested]
