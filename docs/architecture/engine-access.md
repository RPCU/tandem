# Engine access that fails soft

The rule (`../ARCHITECTURE.md`, "Talking to the engine safely"): what goes
by an address-library hash, a raw offset or a vtable slot is checked against
the running game, and what does not match turns **one feature** off with one
log line. The game always starts. Code: `plugin/src/engine/access.{hpp,cpp}`.

Never silently ([`degradations.md`](degradations.md)): `FeatureOff`
registers the feature, under its name here, with what the game runs
without. The player reads it (a notice, the co-op menu's status panel), the
other players are told, a scenario fails on it, and a **core** feature
(puppet movement, pose stream, quest nodes, quest freeze) off means no
session: the Co-op page says which and why.

## The lookup

`engine::Resolve(hash)` answers the address, or 0 when the game's address
library lacks the hash. It calls RED4ext's own export
(`RED4ext_ResolveAddress` of `RED4ext.dll`, the function RED4ext.SDK's
`UniversalRelocBase::Resolve` calls); the SDK's wrapper ends the process on
0 (`vendor/RED4ext.SDK/include/RED4ext/Relocation-inl.hpp`), so
`UniversalRelocFunc`, `UniversalRelocPtr` and `UniversalRelocBase::Resolve`
are not used in `plugin/src/`.

`engine::Find<Fn>(feature, what, hash)` is `Resolve` for a feature: on 0 it
turns the feature off and logs
`engine: FEATURE is off: WHAT (hash N) is not in this game's address library`.

A new call or hook by hash:

```cpp
static const auto move = engine::Find<MoveToFn>(feature, "MoveTo", kMoveTo);
if (!move)
  return false; // logged once, the feature is off
```

and its check called from `CheckAccess` (`access.cpp`), so that the startup
line lists it.

## Features

A feature is a named piece of engine access with three states: on, off (the
first reason is kept), not asked for (`tandem.ini`, or not Wine).
`CheckAccess` runs every feature's check once, on the game thread at the
first frame of the Running state (the game's classes are registered by
then; hooks are installed earlier, at plugin load, and only call the
engine's function until their check has passed). A blocked plugin
(`release.md`, the startup check) checks nothing. Then one line:

```
engine: 12 features on, 0 off, 1 not asked for: puppet movement on, clip lengths on, …, anim trace not asked (tandem.ini trace and mirror off)
```

A warning when one is off: `…, looks OFF (the appearance changer's schedule
(hash 386815609) is not in this game's address library), …`.

- `tools/game.sh engine`: the line of the newest log (`cmd engine` asked of
  a running game first); exit 1 when a feature is off.
- Scripts: `TandemNative.EngineOn("puppet movement")`,
  `TandemNative.EngineOff()` (the names that are off, `""` when none),
  `TandemNative.EngineReport()`. What the player is shown comes from the
  registry (`degradations.md`), a notice per feature by name.
- `FeatureSwitchedOff(feature, why)`: not asked for because `tandem.ini`
  switched a path of the sync off (`pose = off`, `quest_freeze = off`):
  listed as not asked here, and registered as a chosen state there.

Layouts and hashes below were measured on 2.50.

<!-- prettier-ignore -->
| Feature | Hashes | Layout check | Off means |
| --- | --- | --- | --- |
| puppet movement (`hooks.cpp`, `animation.cpp`) | 2268141838 (idle `SetAnimation`, hooked), 4018412273 (`AttachController`, hooked: the game's controller refused for a proxy or a remote V's puppet ours keeps), 2624656810 / 2385973466 / 2132808949 (animation driver attach, detach, send) | sizes of `moveComponent` 0x2C0, `entEntity` 0x160, `entIPlacedComponent` 0x120, `entIComponent` 0x90, `gameuiCharacterCustomizationSystem` 0x3D8; `entIComponent.name` +0x40, `.id` +0x60, `entEntity.customCameraTarget` +0x154, `entIPlacedComponent.worldTransform` +0xE0; `moveComponent` controller slot +0xA8 (static, §13.211) | the idle and attach hooks read nothing and only call the engine; `AttachController` answers false: remote players and NPC proxies do not move |
| clip lengths (`animation.cpp`) | 3750304414 | — | `ClipLength` answers 0: the gait keeps its default pace |
| looks (`look.cpp`) | 386815609 (the appearance changer's schedule) | — | `ScheduleLook`, `ApplyLook` answer -1: nobody is dressed (scripts fall back to the stand-in body) |
| look keys (`look.cpp`) | 4921241, 3766105236, 56573295, 110771572: the functions in the customization state's vtable slots +0x120, +0x190, +0x1A0, +0x1B0 | each of the four slots of the state at hand holds that function (once per vtable, before any slot is called); slot +0x120 agrees with the gender passed | `CollectLook` is empty, `ApplyLook` -1: our own look is not read or sent; looks received are still scheduled |
| third-person mark (`natives.cpp`, `MarkThirdPerson`) | — | `gamePuppetPS` 0x78 bytes, `hasQuickHackBegunUpload` +0x71 and `hasAlternativeName` +0x74 (the byte written is +0x72), `gameObject.persistentState` exists | not marked: a puppet's clothes may stay first-person ones |
| pose stream (`posestream.cpp`) | 2251364700 (entity animation job), 2074943978 (pose commit), both hooked | `entAnimatedComponent` 0x2B0, `.rig` +0x138, `.graph` +0x150; `animRig` 0x180, `boneNames` +0x50, `referencePoseMS` +0x60, `trackNames` +0xE8, `referenceTracks` +0xF8; a graph instance's rig (+0x40) is an `animRig` by its class before it is mapped (vtable in the game's image, guarded) | nothing is bound: the hooks only call the engine, no pose is read or written |
| quest nodes (`quests.cpp`) | 3227858325 (`ExecuteNode`, hooked) | `questPhaseInstance` 0x110, `CResource` 0x40, `questNodeDefinition` 0x48, `questQuestsSystem` 0x300 | no freeze, no phase notes, no quest trace; the scene observer has no node to read |
| quest freeze (`quests.cpp`) | 3144298192 (`CreateContext`), 2987275044 and 3749393265 (`ExecutePath` of `questRootInstance` and of `questPhaseInstance`) | quest nodes on; the root phase's vtable slot +0x120 holds one of the two functions; the context (0x340 bytes, not an RTTI class) is built in a buffer with 0x200 guard bytes after it, which `CreateContext` must not touch; the RTTI classes `questJournalNodeDefinition`, `questPhoneManagerNodeDefinition` and `questMappinManagerNodeDefinition` exist (the side characters' nodes held as the story's), and `questPhaseNodeDefinition.phaseResource` (a phase node is the phase it starts); for the routers (`story::Router`, a story phase whose graph only gates), the classes of `story::kGatingNodes`, `graphGraphResource.graph`, `graphGraphDefinition.nodes` and `questPhaseNodeDefinition.phaseGraph` | `FreezeAvailable` is false: a guest's own quests are never frozen. Found while giving signals back: those signals are dropped and said so |
| quest prefabs (`prefabs.cpp`) | 660547284 (`SetMode`) | `questQuestsSystem` 0x300, `questQuestPrefabsHandler` 0xF0, `questQuestPrefabsEntry` 0x10, `worldRuntimeSystemWorldStreaming` 0x3E0; at the first use, the classes of the objects at system +0x100 and handler +0xC8 | every prefab call answers "unavailable": a guest does not see the host's quest interiors |
| world nodes (`worldstate.cpp`) | 3068201805 (`questWorldStateSystem`'s vtable), 3226605178 and 1577588875 (its world node and prefab variant setters) | `questWorldStateSystem` 0x1F8; at the first read, the object is one by its class, its vtable is the hash's and slots 55 and 59 hold the setters; every read guarded, sized (keys and values of a map the same count) and taken twice, the heads unchanged between | `StateRead` answers false: a guest keeps its own story's world nodes and prefab variants (`HostWorldNodes`, `story.md`) |
| workspots (`workspots.cpp`) | 2234523611 (instance lookup) | `workWorkspotSystem` 0xAE0, `workWorkspotInstance` 0x2E0; each instance's class and tree handle at the read | `WorkspotOf` answers None |
| vehicle move (`vehiclemove.cpp`) | 2933986803 (the vehicle's kinematic move); 2592348558 (its physics state's setter, `vehicle_move = kinematic`: bit 0x100 held, bit 0x1 the crowd's traffic state cleared on a held car, §13.239) | `vehicleBaseObject` 0xBC0; the setter's read of the state at +0x260 (`44 8B B9 60 02 00 00` at +0x1D); the body (+0x2D8) and runtime data (+0x5F0) pointers at each call; `VehiclePhysicsReady` (our teleports) reads the body and the physics object's (+0x2D0) +0x60, +0x68, +0xD0 behind the same class size | `MoveVehicle`, `HoldVehicle` answer false: vehicle copies are teleported (`vehicles.md`); with the class not the measured one, `VehiclePhysicsReady` answers true (the guard is the net) |
| physics watch (`physics.cpp`) | 3885377886, 3646232200, 3069123790, 3811643879, 2330137828 | the bytes of four functions that give the queues' offsets | `PhysicsBacklog` answers -1: a long pause is not watched |
| transform guard (`guards.cpp`, Wine only) | 2451640480 (hooked), 469381152 | the bytes of the update's start and of its caller's call | the engine's own crash on an expired entity is not guarded |
| dismemberment guard (`guards.cpp`) | 2784304484 (`gameDismembermentComponent`'s slot +0x198, hooked) | the function's first 0x20 bytes, before the hook is installed; `gameDismembermentComponent` 0xB0 bytes, before the hook skips anything | the engine's own crash on an NPC detached in the middle of an action is not guarded (`../research/engine/re.md` §13.142) |
| slide guard (`guards.cpp`) | 2938119384 (the SlideToSimple controller's slot 15, hooked), 1165500739 (its base), 2632196524 (the `gamePuppet` cast) | the function's first 0x36 bytes, its two calls landing on the base and the cast, before the hook is installed; `gamePuppet` by RTTI name, before the hook answers anything | the engine's own crash on an NPC proxy seated in a vehicle copy is not guarded (`../research/engine/npcs.md` §13.154) |
| vehicle teleport guard (`guards.cpp`) | 2250642713 (a vehicle's teleport as the teleportation facility applies it, hooked), 2592348558 (the physics state's setter) | the teleport's first 0x31 bytes, its two calls landing on the setter; the setter's reads of the state (+0x260 at +0x1D), the physics object (+0x2D0 at +0x69) and its +0x68 (at +0x8B), before the hook is installed; `vehicleBaseObject` 0xBC0, before the hook skips anything | the engine's own crash on a vehicle teleported while its physics are not ready is not guarded (`../research/engine/puppets.md` §13.198) |
| kinematic force guard (`forceguard.cpp`) | none: `PhysX3_x64.dll` of 2.50 by RVA (NpRigidDynamic's vtable 0x20B2E8; addForce 0x4BF60, addTorque 0x4BFF0, clearForce 0x4BFD0, clearTorque 0x4C070, hooked; getRigidBodyFlags 0x4DED0, called) | before the hooks: the vtable's slots +0x148, +0x150, +0x158, +0x160, +0x178 are those five; their starts (0x25 to 0x2A bytes, the clears 7) and their calls or jumps landing on addSpatialForce (0x4D100) and clearSpatialForce (0x4D4A0) | a force on a body held kinematic is not stopped (`../research/engine/vehicles.md` §13.237) |
| targeting guard (`guards.cpp`) | 2188581991 (`gametargetingTargetingSystem`'s slot +0x1C0, the player's control, hooked), 2475498772 (its world attach, slot +0x110, hooked), 2235769325 (its helper's player setter) | the control's first 0x7A bytes (+0x310 read at +0x4C), its call at +0x75 landing on the setter; the attach's first 0x41 bytes (the helper stored at +0x310); before the hooks are installed | the engine's own crash on V taking control before the targeting system's world attach is not guarded (`../research/engine/re.md` §13.244) |
| partner riders (`riders.cpp`) | 4031648472 (the population system's reference update, hooked), 1282348787 (its forced places' append), 3607762575 (their read, hooked by an assembly thunk, `riders_thunk.hpp`), 770118628, 4174257692, 3528596192, 326636206, 3044219385, 2217678090 (the read's callers), 3339523767 (the occupant spawner's spawn), 3542819803 (its appearance handler), 1268195789 (the pooling update's sphere of a kind), 2392069372 (its sphere test) | before the hooks: the update's start, its clear of the places' count (`+0x1CC8` at +0x674) and its list (`+0x1C80` at +0x68C), the append and the read whole, the read's seven calls and what takes their answer, the spawn's guards (+0x14D at +0x10; +0x118, +0x150 at +0x2D), the handler's status (+0x14E at +0x1D) and gate (+0x14C at +0x2D), the sphere of a kind and the sphere test whole (the thunk holds an attached rider by them); `gamePopulationSystem` 0x20D0, `gameSimpleOccupantSlotSpawner` 0x158, before the hook appends anything; after the read's hook, `E9` at +0 and its bytes from +5 unchanged | a crowd car of ours near another V and far from ours has nobody at its wheel (`../research/engine/traffic-police.md` §13.221, §13.231) |
| dispose gate (`guards.cpp`, `wheels_natives.cpp` `RunDisposals`) | 3800374702 (the entity scene's request), 46405381 (`gameIPopulationSystem`'s RemoveEntity, slot +0x1F8) | the request's lock (`scene+0x229F58`) and phase test (`+0x229F5C`); `entEntity` 0x160 bytes (its `+0x48` id, `+0x68` request, `+0xB8` scene, `+0x156` status); at the first disposal, RemoveEntity's and FindStub's (exe+0x219D60, `gameIEntityStubSystem` slot +0x1D0) starts and both systems' slots | a script's Dispose is not held off while the world detaches; with the stub path off, an entity with a stub is left (`../research/engine/vehicles.md` §13.157) |
| crowd spawners (`crowd.cpp`) | 2843676965 (the crowd's enable), 1426265232 (the community update), 3834778093, 2891845843 (the disable and enable requests), 3508214325 (a manager's spawn, hooked), 2024542248 (a manager's update, its only caller) | the spawn's and the update's whole code by digest, before the hook is installed; the enable's 0x46 bytes (managers +0x640, count +0x650, +0x248, parked +0x670 +0x9C), the update's read of the active count (+0x6D4); `gameCommunitySystem` 0x110 bytes (its crowd at +0xD0); at each use, the system's class, the crowd's vtable in the game's image and its slots +0x18, +0x20 the two requests (a mismatch turns the feature off) | where another game runs the street, our crowd still spawns there (`../research/engine/traffic-police.md` §13.158) |
| node props (`nodeprops.cpp`) | 3515291207, 3473806907 (`WorldNodeInstance_Attach`, `_Detach`, hooked), 3963887076 (the instanced destructible node's attach), 624308217 (`WorldNodeInstance_Initialize`), 2774868580 (`entPhysicalBodyInterface.GetTransform`), 1292248277 (the instanced node's hit listener: its break; hooked, a shielded instance's hit handed on as a wake alone), 1627852665 (`PhysicsProxy_GetNumActors`), 1233000486, 1000610741 (the dynamic mesh and physical destruction nodes' attach), 1392061280 (`entPhysicalDestructionComponent.CreatePhysicalBodyInterface`) | the attach's, detach's and hit listener's whole code and the native's by digest, before the hooks; the instanced attach's reads of the proxy (+0x160) and its node's count (+0xC4); the initialize's copy of the pose (+0x30, +0x40) and its node's handle (+0x60); the hit listener's and the actor count's whole code by digest; the dynamic mesh node's read of its proxy (+0x108), the physical destruction node's (+0x1E8), a destruction component's (+0x310); RTTI: `worldInstancedDestructibleMeshNodeInstance` 0x230, `worldDynamicMeshNodeInstance` 0x1B0, `worldPhysicalDestructionNodeInstance` 0x240, `worldINodeInstance` 0x90, `entPhysicalBodyInterface` 0x48, `entPhysicalDestructionComponent` 0x340, `worldInstancedDestructibleMeshNode.instanceTransforms` +0xB8; at each use, an instance attached (+0x8C bit 0x20) whose vtable's slot 0x168 is its class's attach; a break only on an instance still present (+0x1F8) with a destruction controller (+0x168) and its listener (+0x100) whose vtable's slot 2 is the hit measured | props that are world nodes are not shared (`../research/engine/devices.md` §13.212), nor the pieces of an entity's break (§13.222) |
| crowd agents (`crowd.cpp` `MarkIfCrowdAgent`, `wheels_natives.cpp` `RunDisposals`) | 18551433 (the crowd's update), 1535907055 (the agents' walk), 1160780740 (a manager's cleanup), 2024542248 (a manager's update), 3005747560 (the population system's drop mark), 2588612770 (the engine's spin lock) | each function's whole code by digest; the crowd as `crowd spawners` checks it; at each use, a manager's agents (+0xD8, count +0xE4, 0x18 bytes, stub +0x10) read under its lock +0xF8, the stub's state +0x30 and its entity +0xA8 | none of our crowd's bodies the population system spawned is removed where another game runs the street (`../research/engine/vehicles.md` §13.192) |
| npc rarity (`rarity.cpp`, `TandemNative.SetNpcRarity`, `Levels.reds` `ProxyRarity`) | 2703957113 (`gamePuppet.GetNPCRarity`'s native), 3567983931 (the body's rarity record's read), 1543507853 (the rarity's stat modifiers onto the body, called: `void (gamePuppet *)`) | `gamePuppet` 0x618; the native's read of the rarity (+0x588 at +0x08); the record read's checks of its id (+0x58C at +0x06, its length +0x590 at +0x12); the apply's list of the modifiers it put on (+0x578 at +0x2E), its stats system (+0x568 at +0xAC) and its call (+0x1C) landing on the record read; at each call, a `gamePuppet` by RTTI, the record `NPCRarity.<name>` in TweakDB; the apply only on a body with none listed (size +0x584 = 0) and a stats system | an NPC's copy keeps the rarity its own body got (`../research/engine/combat.md` §13.223) |
| ragdoll state (`ragdoll.cpp`, `TandemPresence.SendCorpse`, `LayCorpse`) | 352523151, 646325763, 1828463752, 1570510966 | the bytes of the component's apply (its state at +0x58, the ragdoll's id at +0x1F4), of the bodies' set (id, bodies, at rest) and read (a ragdoll is type 0x0C), the read's lookup the one called; at each call, the component's vtable slot 53 the measured apply | `corpse pose` per body: a copy lies as its own fall left it (`../research/engine/presence.md` §13.162) |
| body slots (`slots.cpp`, `TandemBody.AddSlot`, `RenameSlots`) | — | `entSlotComponent` 0x1A0, `.slots` +0x120, `.fallbackSlots` +0x130; `entSlot` 0x30, `slotName` +0x0, `boneName` +0x8, `relativePosition` +0x10, `relativeRotation` +0x20; at each call, the name index at +0x150 (empty, or every slot's name leads to it; its allocator in the game's image) and no bindings at +0x140 yet (not attached); the name and id written through their RTTI properties | `AddSlot` answers why not: a puppet's body has no `grapple` slot, a grappled NPC is held by the per-tick fallback (`../research/engine/stealth.md` §13.46) |
| activity marks (`mappins.cpp`, `TandemStory.SetPoiPhase`, `TrackPin`) | 803085170 (`PointOfInterestMappin_SetPhase`, called: `bool (mappin, gamedataMappinPhase)`, Codeware's signature; unverified in game, `../research/engine/story.md` §13.167); 3769177737 (`MappinSystem`'s TrackMappin, called: `void (system, NewMappinID)`, decompiled, unverified in game, §13.168) | `gamemappinsPointOfInterestMappin` 0x100; at each call the pin's RTTI type is a point of interest, the tracker's object a `gamemappinsMappinSystem`; a fault in either call turns the feature off | a grouped guest's NCPD pins show its own world's state, not the host's (`story.md`, "Open-world activities") |
| scene test (`scenetest.cpp`, `scene_test = on`; `story scene play …`) | 171003153, 2083726687 (`scnSceneSystem` vtable +0x230, +0x1b0), 446828003, 449252836, 3259568574, 731975264, 1250309504; 3969919645, 2566022476 (hooked) | `scnSceneResource` 0x2D8, `scnActorDef` 0x1E0, `scnPlayerActorDef` 0x100, `scnEntryPoint` 0x10, `scnSceneInstanceId` 0x20; at each call, the scene system's vtable in the game's image and its two slots the functions above | every `story scene play` answers why not (`../research/engine/story.md` §13.180) |
| conversation options (`conversations.cpp`: a side character's quest options closed on a guest) | 1250309504 (the loader's load by path) | by RTTI name: `scnSceneResource.sceneGraph`, `scnSceneGraph.graph`, `scnSceneGraphNode.nodeId`, `scnChoiceNode.options`, `scnChoiceNodeOption` size and `.questCondition`, `questFactsDBCondition.type`, `questVarComparison_ConditionType.factName`; at each scene, its class `scnSceneResource` and every closed option found (else that scene stays refused) | a side character's conversation with a quest's talk choice is refused whole on a guest |
| story choices (`storychoices.cpp`: the talk choices a frozen guest's V is not offered, by running choice node) | `0xD34E2E8C` (the running choice node's options pass, hooked) | the pass's code: `mov ebx, [rcx+0xC4]` at +0x22, `mov eax, [rcx+0xC0]` at +0x4C; the running node (no RTTI) +0x68 id, +0xC0 options mask, +0xF0 manager (+0x08 the scene's path, +0x30 back to the node, checked at each pass), measured on 2.50 (research story.md §13.252); `scnSceneSystem` (RTTI size 0x10D0) +0x118: its scene resources, a DynArray of 0x30-byte entries (path +0x00, `Handle<scnSceneResource>` +0x18; §13.251), `scnSceneResource.sceneCategoryTag` by RTTI, `CResource` 0x40; at each pass the array's size and capacity, each handle's class and own path | a quest's scene already under way on a guest keeps its talk choices |
| scene privacy (`scenes.cpp`: private scenes, listening in) | 1250309504 (the loader's load by path, for a playing scene whose token is not found) | by RTTI name: `questSceneNodeDefinition.sceneFile`, `scnSceneResource.sceneCategoryTag` / `.actors`, `scnActorDef.actorName` and size; at each read, the resource's class `scnSceneResource` (guarded) | every scene counts as important: none private, none listened in |
| anim trace (`trace.cpp`, `trace` or `mirror` on) | 316482401 (`ApplyFeature`, hooked) | — | no trace, no mirror |
| golden boundary (`boundary.cpp`, `golden` on; a test instrument, not a feature: off is said in its trace file and the log, no degradation) | 0x39532858 (the opcode handler table: `InvokeStatic` 0x24, `InvokeVirtual` 0x25, hooked), 0xE1F920D6 (`CBaseFunction::ExecuteScripted`, hooked) | the handlers in the game image; `TandemGoldenProbe`'s bytecode holds each opcode with its callee (a function pointer, a CName) 4 bytes after it (2.50, not yet run in game) | the hooks forward at once: no engine-boundary trace (testing.md, "Replay-proven") |
| pose data (`poses.cpp`, `TandemPoses`) | — | by RTTI name, no offset by hand: `workWorkspotResource.workspotTree`, `workWorkspotTree.finalAnimsets`, `workWorkspotAnimsetEntry.rig` and size, `scnSceneResource.playerActors` / `resouresReferences`, `scnPlayerActorDef.bodyCinematicAnimSets` and size, `scnCinematicAnimSetSRRefId.id`, `scnSRRefCollection.cinematicAnimSets`, `scnCinematicAnimSetSRRef.asyncAnimSet`, `animAnimSet.rig`; at each read, the object's class (guarded) | every workspot and scene reads as unread: a puppet in a workspot or a first-person cinematic is hidden (`fpp-poses.md`) |

Checked at their first use and not in the line: the pose hook (`pose.cpp`,
a probe installed by `TandemNative.PoseHook`: `animAnimNode_Output` 0x60,
its vtable and slot +0x128 inside the game's image), the device-cast reader
(`casts.cpp`: answers Unknown).

Not checkable from RTTI, and said here so nobody assumes otherwise: the
signature of a function found by hash (its arguments, the `std::function`
the appearance changer takes), the animation driver's and the movement
controller's own layouts (`animation.hpp`, `controller.hpp`: no RTTI class),
the quest context's fields (+0xF8, read guarded for the trace and the phase
notes only).

## Verifying

- A normal start on 2.50: the line says `0 off`.
- A test build with one hash changed to a missing one must start the game
  with that feature off and the others on (not run in game yet); with a
  core one (the idle `SetAnimation` hash), the Co-op page must show its
  popup naming puppet movement and offer only the bug report.
