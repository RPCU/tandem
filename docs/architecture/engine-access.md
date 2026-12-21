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

**Other mods' hooks.** A check that reads an engine function's code finds
it through `engine::CodeOf(address)`: past 2.51's jump stubs (a `jmp rel32`
into the image), never into a hook, whose `jmp` leaves the image for a relay
page (Detours, RED4ext's hooking; MinHook, CET's). A hook overwrites only
the first instructions, so bytes read at an offset past them still pass
under another mod's hook; a digest or a prologue read fails, and its reason
names the module the jump leads to (`engine::HookedBy`). The player's
plugins hook three functions tandem reads (`../research/engine/re.md`
§13.419): RedHotTools `WorldNodeInstance_Initialize` (node props, which
followed the hook and went off before `CodeOf`), audioware a sound's post
(radio song), CET the script listeners (casts).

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
| puppet movement (`hooks.cpp`, `animation.cpp`) | 2268141838 (idle `SetAnimation`, hooked), 4018412273 (`AttachController`, hooked: the game's controller refused for a proxy or a remote V's puppet ours keeps), 2624656810 / 2385973466 / 2132808949 (animation driver attach, detach, send) | sizes of `moveComponent` 0x2C0, `entEntity` 0x160, `entIPlacedComponent` 0x120, `entIComponent` 0x90, `gameuiCharacterCustomizationSystem` 0x3D8; `entIComponent.name` +0x40, `.id` +0x60, `entEntity.customCameraTarget` +0x154, `entIPlacedComponent.parentTransform` +0x90 and `.localTransform` +0xC0 (2.51 dropped `worldTransform`'s description: the field it reads at +0xE0 is proved by its neighbours, `../research/engine/animation.md` §13.284); `moveComponent` controller slot +0xA8 (static, §13.211; 2.51: §13.284) | the idle and attach hooks read nothing and only call the engine; `AttachController` answers false: remote players and NPC proxies do not move |
| clip lengths (`animation.cpp`) | 3750304414 | — | `ClipLength` answers 0: the gait keeps its default pace |
| looks (`look.cpp`) | 386815609 (the appearance changer's schedule) | — | `ScheduleLook`, `ApplyLook` answer -1: nobody is dressed (scripts fall back to the stand-in body) |
| look keys (`look.cpp`) | 4921241, 3766105236, 56573295, 110771572: the functions in the customization state's vtable slots +0x120, +0x190, +0x1A0, +0x1B0 | each of the four slots of the state at hand holds that function (once per vtable, before any slot is called); slot +0x120 agrees with the gender passed; the same four slots and hashes on 2.51 (§13.284) | `CollectLook` is empty, `ApplyLook` -1: our own look is not read or sent; looks received are still scheduled |
| third-person mark (`natives.cpp`, `MarkThirdPerson`) | — | `gamePuppetPS` 0x78 bytes, `hasQuickHackBegunUpload` +0x71 and `hasAlternativeName` +0x74 (the byte written is +0x72), `gameObject.persistentState` exists; after the first write, the game's `GetTpp()` answers true (its native reads +0x72 on 2.50 and 2.51, §13.284), else the byte is put back and the feature goes off | not marked: a puppet's clothes may stay first-person ones |
| pose stream (`posestream.cpp`) | 2251364700 (entity animation job), 2074943978 (pose commit), both hooked | `entAnimatedComponent` 0x2B0, `.rig` +0x138, `.graph` +0x150; `animRig` 0x180, `boneNames` +0x50, `referencePoseMS` +0x60, `trackNames` +0xE8, `referenceTracks` +0xF8; a graph instance's rig (+0x40) is an `animRig` by its class before it is mapped (vtable in the game's image, guarded); all unchanged on 2.51, the unmapped offsets read live (§13.284) | nothing is bound: the hooks only call the engine, no pose is read or written |
| quest nodes (`quests.cpp`) | 3227858325 (`ExecuteNode`, hooked; on 2.51 with the freeze's, prefabs' and world nodes' hashes the body itself, layouts unchanged: `../research/engine/story.md` §13.256) | `questPhaseInstance` 0x110, `CResource` 0x40, `questNodeDefinition` 0x48, `questQuestsSystem` 0x300 | no freeze, no phase notes, no quest trace, no gig done apart refused at home (`own content partly done`); the scene observer has no node to read |
| quest phase tree (`quests.cpp`) | 2945717782 (0x142c42ae0: its +0xEA reads the root's children, +0x88 and +0x94), 2942765777 (the phase's constructor: its +0x64 clears +0x90 and +0x88); `../research/engine/story.md` §13.422 | quest nodes on; those bytes as on 2.51; each child read one node id deeper than its parent (else off then) | the gigs done apart are learnt as their nodes run (`quest phase tree`) |
| quest freeze (`quests.cpp`) | 3144298192 (`CreateContext`), 3669494853 (its teardown, `../research/engine/story.md` §13.390), 2987275044 and 3749393265 (`ExecutePath` of `questRootInstance` and of `questPhaseInstance`) | quest nodes on; the root phase's vtable slot +0x120 holds one of the two functions; the context (0x340 bytes, not an RTTI class) is built in a buffer with 0x200 guard bytes after it, which `CreateContext` must not touch; the RTTI classes `questJournalNodeDefinition`, `questPhoneManagerNodeDefinition` and `questMappinManagerNodeDefinition` exist (the side characters' nodes held as the story's), and `questPhaseNodeDefinition.phaseResource` (a phase node is the phase it starts) | `FreezeAvailable` is false: a guest's own quests are never frozen. Found while giving signals back: those signals are dropped and said so |
| quest routers (`quests.cpp`: `story::Router`, a story phase whose graph only gates the open world) | — | quest freeze asked for; by RTTI name: the classes of `story::kGatingNodes`, `graphGraphResource.graph`, `graphGraphDefinition.nodes` and `questPhaseNodeDefinition.phaseGraph` | no phase is read as a router: what one starts waits on a frozen guest as the story's (Dogtown's open world) |
| story no return (`quests.cpp`: `ObserveNoReturn`, the host's checkpoint flagged `pointOfNoReturn`, `../research/engine/story.md` §13.389; a scene's own, Phantom Liberty's: `SceneNodeDetour`, §13.405) | 3646963829 (`scnQuestNode`'s run of its quest node, its vtable slot +0x148, hooked passive) | the quest node hook in; by RTTI name: `questCheckpointNodeDefinition.pointOfNoReturn` (a `Bool`); the scene node hook's first 0x63 bytes as 2.51's (before it goes in), `scnQuestNode.questNode` at +0x48 | the host's point of no return is told only by the rewards prompt after an ending; the scene node hook alone off: Phantom Liberty's is (its quest node hook still tells the base game's) |
| quest prefabs (`prefabs.cpp`) | 660547284 (`SetMode`), 3229161081 (a phase's end), 4056026290 (the engine's spin lock): compared, only SetMode called | `questQuestsSystem` 0x300, `questQuestPrefabsHandler` 0xF0, `questQuestPrefabsEntry` 0x10, `worldRuntimeSystemWorldStreaming` 0x3E0; the engine's reads of every handler offset read (2.51): SetMode's modes +0xB0, size +0xBC (+0x12), capacity +0xB8 (+0x71), 16-byte entries (+0x29) of prefab +0 (+0x35) and mode +8 (+0x105, +0x10B), streaming system +0xC8 (+0x120); a phase end's lock +0x30 (+0x18, its call at +0x28 landing on the spin lock), held prefabs +0x60, size +0x6C, 8 bytes each (+0x15A), its call at +0x1B9 landing on SetMode; at the first use, the classes of the objects at system +0x100 and handler +0xC8 | every prefab call answers "unavailable": a guest does not see the host's quest interiors |
| world nodes (`worldstate.cpp`) | 3068201805 (`questWorldStateSystem`'s vtable), 3226605178 and 1577588875 (its world node and prefab variant setters) | `questWorldStateSystem` 0x1F8; at the first read, the object is one by its class, its vtable is the hash's and slots 55 and 59 hold the setters; every read guarded, sized (keys and values of a map the same count) and taken twice, the heads unchanged between | `StateRead` answers false: a guest keeps its own story's world nodes and prefab variants (`HostWorldNodes`, `story.md`) |
| workspots (`workspots.cpp`) | 138155917 (`IsActorInWorkspot`'s function, its code compared: the system's instance map read in place as it does; 2.50's lookup 2234523611 is inlined in 2.51, `../research/engine/npcs.md` §13.271) | `workWorkspotSystem` 0xAE0, `workWorkspotInstance` 0x2E0; the lookup's first 0x7F bytes 2.51's; each instance's class and tree handle at the read | `WorkspotOf` answers None |
| vehicle move (`vehiclemove.cpp`) | 2933986803 (the vehicle's kinematic move); 2592348558 (its physics state's setter, `vehicle_move = kinematic`: bit 0x100 held, bit 0x1 the crowd's traffic state cleared on a held car, §13.239) | `vehicleBaseObject` 0xBC0; the setter's read of the state at +0x260 (`44 8B B9 60 02 00 00` at +0x0E on 2.51, +0x1D on 2.50); the move's own reads of the runtime data and the physics object (`4C 8B 83 F0 05 00 00` at +0x33, `48 8B 8B D0 02 00 00` at +0x50: else no kinematic move, vehicles teleported); the body (+0x2D8) and runtime data (+0x5F0) pointers at each call; `VehiclePhysicsReady` (our teleports) reads the body and the physics object's (+0x2D0) +0x60, +0x68, +0xD0 behind the same class size | `MoveVehicle`, `HoldVehicle` answer false: vehicle copies are teleported (`vehicles.md`); with the class not the measured one, `VehiclePhysicsReady` answers true (the guard is the net) |
| physics watch (`physics.cpp`) | 3885377886 (the system's global), 2330137828 (a slot's queue creation; 2.50's append, slot getter and slot check, 3646232200, 3069123790, 3811643879, are inlined in 2.51) | six stretches of the creation's code giving every offset read (bitmap +0x08, used +0x28, 0x100 slots, generations +0x38, queues +0x140, count +0x40, 0xFFFF entries of 0x30 from +0x88) | `PhysicsBacklog` answers -1: a long pause is not watched |
| transform guard (`guards.cpp`, Wine only) | 2451640480 (hooked), 469381152 | the update's first 0x34 bytes (its first read of the argument at +0x18 on 2.51), its caller's zeroing (+0x66) and call (+0xB6) landing on it | the engine's own crash on an expired entity is not guarded (`../research/engine/re.md` §13.313) |
| dismemberment guard (`guards.cpp`) | 2784304484 (`gameDismembermentComponent`'s slot +0x198, hooked) | the function's first 0x20 bytes, before the hook is installed; `gameDismembermentComponent` 0xB0 bytes, before the hook skips anything | the engine's own crash on an NPC detached in the middle of an action is not guarded (`../research/engine/re.md` §13.142, §13.313) |
| slide guard (`guards.cpp`) | 2938119384 (the SlideToSimple controller's slot 15, hooked; its base inlined on 2.51), 1165500739 (its base, called by the hook), 2632196524 (the `gamePuppet` cast) | the function's first 0x46 bytes, its call landing on the cast; the base's whole 0x21 bytes; before the hook is installed; `gamePuppet` by RTTI name, before the hook answers anything | the engine's own crash on an NPC proxy seated in a vehicle copy is not guarded (`../research/engine/npcs.md` §13.154, `re.md` §13.313) |
| vehicle teleport guard (`guards.cpp`) | 2250642713 (a vehicle's teleport as the teleportation facility applies it, hooked), 2592348558 (the physics state's setter) | the teleport's first 0x37 bytes, its two calls (+0x23, +0x32) landing on the setter; the setter's reads of the state (+0x260 at +0x0E), the physics object (+0x2D0 at +0x40) and its +0x68 (at +0x70), before the hook is installed; `vehicleBaseObject` 0xBC0, before the hook skips anything; apart, for the wide guard only (else the setter's reads alone are guarded, said in the log): the teleport's reads after the setter (+0x39, its call at +0x7E) and its two callees' (the transform into +0x5F0 at +0x31, the physics object at +0x4E, the call at +0x61; the object's +0x60 at +0x12 and that vehicle's +0x2D8 at +0x24) | the engine's own crash on a vehicle teleported while its physics are not ready is not guarded (`../research/engine/puppets.md` §13.198, `re.md` §13.313) |
| kinematic force guard (`forceguard.cpp`) | none: `PhysX3_x64.dll` by RVA (2.51's sections byte for byte 2.50's) (NpRigidDynamic's vtable 0x20B2E8; addForce 0x4BF60, addTorque 0x4BFF0, clearForce 0x4BFD0, clearTorque 0x4C070, hooked; getRigidBodyFlags 0x4DED0, called) | before the hooks: the vtable's slots +0x148, +0x150, +0x158, +0x160, +0x178 are those five; their starts (0x25 to 0x2A bytes, the clears 7) and their calls or jumps landing on addSpatialForce (0x4D100) and clearSpatialForce (0x4D4A0) | a force on a body held kinematic is not stopped (`../research/engine/vehicles.md` §13.237) |
| targeting guard (`guards.cpp`) | 2188581991 (`gametargetingTargetingSystem`'s slot +0x1C0, the player's control, hooked), 2475498772 (its world attach, slot +0x110, hooked), 2235769325 (its helper's player setter) | the control's first 0x18B bytes by digest (+0x310 read at +0xC2), its two calls (+0x15E, +0x186) landing on the setter; the attach's first 0x56 bytes (the helper stored at +0x310); before the hooks are installed | the engine's own crash on V taking control before the targeting system's world attach is not guarded (`../research/engine/re.md` §13.244, §13.313) |
| partner riders (`riders.cpp`) | 4031648472 (the population system's reference update, hooked; its forced places' append is inline in it on 2.51), 4174257692, 3528596192, 326636206, 2217678090, 770118628, 3044219385 (the six functions holding the seven inline copies of the forced places' read on 2.51, each copy's kind test hooked to its own assembly thunk, `riders_thunk.hpp`; 2.50's read 3607762575, append 1282348787 and sphere getter 1268195789 are gone), 3339523767 (the occupant spawner's spawn), 3542819803 (its appearance handler), 2392069372 (the pooling update's sphere test) | before the hooks: the update's start, its clear of the places' count (`+0x1CC8` at +0x7DB; 2.50: +0x674) and its append (at +0x9B4: at most 6, the list at `+0x1C80`; 2.50: +0x68C); each copy's code from its kind test through its walk of the places and its branches out by digest (the thunks' targets follow from it); the sphere test's shape test and sphere; the spawn's guards (+0x14D at +0x06; +0x118, +0x150 at +0x16), the handler's status (+0x14E at +0x16) and gate (+0x14C at +0x98, its jump landing on the spawn); `gamePopulationSystem` 0x20D0, `gameSimpleOccupantSlotSpawner` 0x158, before the hook appends anything; after each copy's hook, `E9` at it and the 16 bytes after those it took unchanged | a crowd car of ours near another V and far from ours has nobody at its wheel (`../research/engine/traffic-police.md` §13.221, §13.231) |
| dispose gate (`guards.cpp`, `wheels_natives.cpp` `RunDisposals`) | 3800374702 (the entity scene's request), 46405381 (`gameIPopulationSystem`'s RemoveEntity, slot +0x1F8), 2978355632 (`gameIEntityStubSystem`'s FindStub, slot +0x1D0) | the request's lock (`scene+0x229F58` at +0x1B) and phase test (`+0x229F5C` at +0x2A); `entEntity` 0x160 bytes (its `+0x48` id, `+0x68` request, `+0xB8` scene, `+0x156` status); at the first disposal, RemoveEntity's and FindStub's starts and both systems' slots | a script's Dispose is not held off while the world detaches; with the stub path off, an entity with a stub is left (`../research/engine/vehicles.md` §13.157, `re.md` §13.313) |
| crowd spawners (`crowd.cpp`) | 2843676965 (the crowd's enable), 1426265232 (the community update), 3834778093, 2891845843 (the disable and enable requests), 3508214325 (a manager's spawn, hooked), 2024542248 (a manager's update, its only caller) | the spawn's and the update's whole code by digest (2.51), before the hook is installed; the enable's 0x58 bytes (managers +0x640, count +0x650, +0x248, parked +0x670 +0x9C), the update's read of the active count (+0x6D4 at +0x9D); `gameCommunitySystem` 0x110 bytes (its crowd at +0xD0); at each use, the system's class, the crowd's vtable in the game's image and its slots +0x18, +0x20 the two requests (a mismatch turns the feature off) | where another game runs the street, our crowd still spawns there (`../research/engine/traffic-police.md` §13.158) |
| node props (`nodeprops.cpp`) | 3963887076, 1233000486, 1000610741 (the instanced destructible, dynamic mesh and physical destruction nodes' own attach, vtable slot 0x168, hooked), 3903528408, 1183651866, 944970665 (their detach, slot 0x170, hooked; 2.50's `WorldNodeInstance_Attach`/`_Detach`, 3515291207 and 3473806907, are inlined in 2.51), 624308217 (`WorldNodeInstance_Initialize`; RedHotTools hooks it, read past its patch), 2774868580 (`entPhysicalBodyInterface.GetTransform`), 1292248277 (the instanced node's hit listener: its break; hooked, a shielded instance's hit handed on as a wake alone), 1570510966 (a physics proxy's object) and 352523151 (the ragdoll's apply, in which 2.50's `PhysicsProxy_GetNumActors`, 1627852665, is inlined: the actor count is the object's vtable +0x48), 1392061280 (`entPhysicalDestructionComponent.CreatePhysicalBodyInterface`) | every code check at load, before the hooks: the detaches', the hit listener's, GetTransform's, the lookup's and the inlined actor count's code by digest; the instanced attach's reads of the proxy (+0x160), its node's count (+0xC4) and its notices (+0x222); the initialize's copy of the pose (+0x30, +0x40) and its node's handle (+0x60); the dynamic mesh node's read of its proxy (+0x108), the physical destruction node's (+0x1E8), a destruction component's (+0x310, put in its body's +0x40 with the actor at +0x44); RTTI: `worldInstancedDestructibleMeshNodeInstance` 0x230, `worldDynamicMeshNodeInstance` 0x1B0, `worldPhysicalDestructionNodeInstance` 0x240, `worldINodeInstance` 0x90, `entPhysicalBodyInterface` 0x48, `entPhysicalDestructionComponent` 0x340, `worldInstancedDestructibleMeshNode.instanceTransforms` +0xB8 and `.systemsToNotifyFlags` +0xB6; an instance noted only inside the engine's attach (+0x8C bit 0x04); at each use, an instance attached (+0x8C bit 0x20) whose vtable's slot 0x168 is its class's attach; a break only on an instance still present (+0x1F8) with a destruction controller (+0x168) and its listener (+0x100) whose vtable's slot 2 is the hit measured | props that are world nodes are not shared (`../research/engine/devices.md` §13.212, §13.312), nor the pieces of an entity's break (§13.222) |
| prop filters (`nodeprops.cpp` `BodyFilter`, `WriteShapeFilter`, `NodeHold`) | 2062754286 (`entPhysicalBodyInterface.IsQueryable`'s native: the physics manager it loads at +0x15, its calls at +0x21 and +0x4B), 3183549718 (a proxy's queued writes, called), 1182933946 (a body's property read: `bool (queued, proxy, actor, shape, code, out, size)`, called with code 0x19 and 0x20), 1077026505 (an actor's read), 3205436849, 143726305, 1885018232, 1502352370 (the proxy classes' vtable +0x50); the shape write: 3210159423 (`SetSimulationFilter`'s native), 1210388152 (a proxy's write batch), 1403400784 (a body property's write), 1157372833 (the batch's commit), called | the native's, the queued writes' and the property read's code by digest, their calls (rel32) to the two measured and a manager in the image; the shape write's four by digest, the setter's calls at +0x61, +0x9E and +0xB1 to the three (not measured: a body whose shapes differ is left colliding, said); the actor's read: code 0x20 (getNbShapes +0xC8, getShapes +0xD0, the shape's getSimulationFilterData +0xA8 into 16 bytes copied out) and 0x19 (the shape count); each proxy class's +0x50 handing other codes to it; at each use, at most 64 shapes, not all zero, each shape's own put back when they differ; on with `node props` only | a held world node body is zeroed only when its node names its filter; any other held colliding (`prop held colliding`; `../research/engine/devices.md` §13.421, §13.425) |
| crowd agents (`crowd.cpp` `MarkIfCrowdAgent`, `wheels_natives.cpp` `RunDisposals`, `CrowdSpawned` with `guards.cpp` `StubClassOf`) | 18551433 (the crowd's update, the agents' walk inlined in it on 2.51), 1160780740 (a manager's cleanup), 2024542248 (a manager's update), 4056026290 (the engine's spin lock, called), 951721852 (`RegisterEntity`: the drop mark, inlined there on 2.51, done by tandem the same way; 2.50's 1535907055, 3005747560, 2588612770 are gone), 2121601085 (`IsVehicleParked`: the stub's class read) | each function's whole code by digest (2.51); `IsVehicleParked`'s read at +0x2A (FindStub of the id +0x48, the state +0x30, its class +0xB8 compared with `<PARKED_CROWD>`), the layout `StubClassOf` reads through the dispose gate's checked FindStub; `RegisterEntity`'s inline mark at +0x60 (state +0x30, lock +0xD1, mark +0xD0) calling that spin lock; the crowd as `crowd spawners` checks it; at each use, a manager's agents (+0xD8, count +0xE4, 0x18 bytes, stub +0x10) read under its lock +0xF8, the stub's state +0x30 and its entity +0xA8 | none of our crowd's bodies the population system spawned is removed where another game runs the street (`../research/engine/vehicles.md` §13.192) |
| npc rarity (`rarity.cpp`, `TandemNative.SetNpcRarity`, `Levels.reds` `ProxyRarity`) | 2703957113 (`gamePuppet.GetNPCRarity`'s native), 1543507853 (the rarity's stat modifiers onto the body, called: `void (gamePuppet *)`; 2.51 inlined the record read, 3567983931, into it) | derived from the code at startup ("Derived offsets", below): the rarity from the native's `mov eax,[rcx+X]` (2.51 +0x588), the record's id from the apply's test and read of it (+0x58C, both the same), its length byte 4 bytes on (+0x590), `mov r14,rcx` there, the list of the modifiers it put on (+0x578, its size 12 bytes in) and its stats system (+0x568), each within its function's first 0x20 to 0x260 bytes; every field inside `gamePuppet` as RTTI sizes it; at each call, a `gamePuppet` by RTTI, the record `NPCRarity.<name>` in TweakDB; the apply only on a body with none listed (size +0x584 = 0) and a stats system | an NPC's copy keeps the rarity its own body got (`../research/engine/combat.md` §13.223) |
| rain wetness (`weather.cpp`, `TandemNative.SendWorld`, `FollowRainWetness`, `World.reds`) | 368513926 (the moisture's and puddles' integration), 606740149 (the weather system's update), 2502239461 and 1647125598 (`worldWeatherScriptInterface.GetRainMoisture`, `GetRainPuddles`'s natives): their code compared, none called | `worldRuntimeSystemWeather` 0x230, `worldWeatherScriptInterface` 0x50; the integration's reads of +0x108 (at +0x00) and +0x100 (+0x0E) and its stores to +0x100 and +0x104 (+0x89), the update's test of +0x84 (+0x9E), each getter's system at +0x40 and its override weight +0x120 (+0x03), its value +0x100 or +0x104 (+0x28); at each call, the interface by RTTI and the system behind it by its native type | a guest's wet streets and puddles stay its own rain's (`../research/engine/time.md` §13.341) |
| vehicle lamps (`lamps.cpp`, `TandemStreet.ReadLamps`, `ApplyLamps`, `Traffic.reds` `SignalsOf`, `FollowSignals`) | 1646139387 (the controller's lamps call), 1707347893 (its brake lamps call): called; 3222407986 (a wheeled vehicle's drive update), 3572502876 (its gearbox's gear set), 2709001554 (a vehicle's update): their code compared, none called | `vehicleBaseObject` 0xBC0, `vehicleWheeledBaseObject` 0xC10, `vehicleController` 0xD8; the lamps call's start (its mask, time) and its reads of the curve and loop (+0x45, +0x52); the brake lamps call's start and its frozen-lamps test (+0x1F4 at +0x33); the drive update's reads of the gearbox (+0xBC8 at +0x13B), its gears (+0x1C8, +0x1C4 at +0x1B1, +0x1BC), the brake input (+0x2C0 at +0x26C) and its call at +0x2B0 landing on the brake lamps call; the gear set's reverse test, mask 16 and stores (+0x0F, +0x54, +0x68, +0x7F); the update's turn (+0xB42 at +0x3B2 and +0x408, the controller +0x528) and its curve `default_alarm` (+0x479); at each call, the object a `vehicleBaseObject` (the gearbox only on a `vehicleWheeledBaseObject`), the controller a `vehicleController` | a proxy's brake and reverse lamps and indicators stay dark, ours are not said (`../research/engine/vehicles.md` §13.400) |
| lipsync (`lipsync.cpp`, `TandemStory.LipsyncSpeak`, `Scenes.reds`, `Listen.reds`) | 2154443964 (the facial mixer slot's entry sort), 3272485395 (its slot fill), 2286886888 (`entAnimGraphCustomDataEvent`'s handler), 3789299141 (`entSceneAnimSetEvent`'s), 2365013187 and 2017202228 (the loader, as conversation options): their code compared, none called | `animMixerSlotParams` 0x70, `entAnimGraphCustomDataEvent` 0x50, `entSceneAnimSetEvent` 0x58; the sort's test of an entry's +0x40 (at +0x33), the fill's reads of +0x14, +0x10, +0x1C, +0x20, +0x24 and +0x48 (+0xA7), the handler's params handle +0x40 (+0x04), the set event's +0x50 and its sets at +0x40 with no target (+0x00); the scene, lipmap, set and component fields by RTTI name | a V's line on its puppet leaves its mouth still (`v lipsync`; `fpp-poses.md`, "V's face"; `../research/engine/story.md` §13.403) |
| dissolve (`dissolve.cpp`, `TandemWheels.DissolveEvent`, `TandemTraffic.DissolveIn`) | none (the event made through RTTI, queued by the script) | `enteventsSetDissolveVisibility` 0x48 bytes and a `redEvent` (0x40): the bytes written at +0x40 (visible), +0x41 (the source, 3) and +0x42 (the kind, 1 a show), as the engine's own makers write them (2.51, read offline) | a proxy car coming into our sight within 50 m appears at once (`../research/engine/story.md` §13.23) |
| vehicle turret aim (`turret.cpp`, `TandemWheels.AimGuns`, `Wheels.reds` `Turret`) | 293940795 (a weapon's turn: hooked) and 66721519 (a vehicle's update): their code compared | `vehicleBaseObject` 0xBC0; the turn's start (+0x00), its copy of the vehicle (+0x2E) and its reads of +0xB34, +0xB38, +0xB3C (+0x65 to +0x7A), the update's NPC combat read +0xB74 (+0xEF), its pending shots' read +0xB78 (+0x123), its call of the camera aim through +0x3A8 (+0x175) and its weapons' readiness test +0xB41 (+0x17B; `GunsState` reads +0xB41 and +0xB78) | a vehicle's own guns turn to a remote gunner's aim only when they fire (`../research/engine/vehicles.md` §13.407) |
| radio song position (`radio_song.cpp`, `TandemNative.RadioSongMs`, `SeekRadioSong`, `Radio.reds` `Drive`, `FollowPoint`) | 2586650354 (Wwise's `PostEvent`: hooked), 63640013 (`SeekOnEvent`), 4166718949 (`GetSourcePlayPosition`), 1691622205 (`GetPlayingSegmentInfo`), 2813533395 (the game's sound callback), 2111179011 and 1497764821 (a sound's play and post), 2041320625 (a radio's song; its audio system global at +0x1D), 1817125969 (`GetRadioReceiverTrackName`), 4221769413 (a station by name: the list's data +0x00, count +0x0C), 2762084546 (a station's song stopped: its sounds +0x58, count +0x64, a sound's CName +0x08 and playing id +0x44), 800336043 (the audio metadata by class and name, `GetRadioReceiverTrackName`'s call at +0x32 landing on it): their code compared | `vehicleBaseObject` 0xBC0; `audioRadioTracksMetadata.radioTracks` +0x38, `audioRadioTrack` 0x20, its `trackEventName` +0x00 (RTTI; the native's reads +0x37); the radio component at +0x608 (the native's read, +0x10); each Wwise call's start; a sound posted with itself as the cookie and its CName at +0x08 (+0x262, +0x2A4; +0x29, +0x392); a station's sound's flags +0x58, state +0x59, object [+0x30]+0x10 (not compared) | a passenger hears the driver's song from where its own game starts it (`../research/engine/vehicles.md` §13.409, §13.418, §13.426); at run time a song unread is its own `radio song unmatched` fallback |
| ragdoll state (`ragdoll.cpp`, `TandemPresence.SendCorpse`, `LayCorpse`) | 352523151 (slot 53, called on a stand-in: 2.51 inlined 646325763 into it), 1828463752, 1570510966 | the bytes of the component's apply (its state at +0x58 and the ragdoll's id at +0x1F4 its only reads of the component; the state's transforms, size, at rest) and of the bodies' read (a ragdoll is type 0x0C), the read's lookup the one called; at each call, the component's vtable slot 53 the measured apply, the ragdoll's body count the one told | `corpse pose` per body: a copy lies as its own fall left it (`../research/engine/presence.md` §13.162) |
| body slots (`slots.cpp`, `TandemBody.AddSlot`, `RenameSlots`) | — | `entSlotComponent` 0x1A0, `.slots` +0x120, `.fallbackSlots` +0x130; `entSlot` 0x30, `slotName` +0x0, `boneName` +0x8, `relativePosition` +0x10, `relativeRotation` +0x20; at each call, the name index at +0x150 (empty, or every slot's name leads to it; its allocator in the game's image) and no bindings at +0x140 yet (not attached); the name and id written through their RTTI properties; the same on 2.51 (§13.284) | `AddSlot` answers why not: a puppet's body has no `grapple` slot, a grappled NPC is held by the per-tick fallback (`../research/engine/stealth.md` §13.46) |
| activity marks (`mappins.cpp`, `TandemStory.SetPoiPhase`, `TrackPin`) | 803085170 (`PointOfInterestMappin_SetPhase`, called: `bool (mappin, gamedataMappinPhase)`, Codeware's signature; unverified in game, `../research/engine/story.md` §13.167); 3769177737 (`MappinSystem`'s TrackMappin, called: `void (system, NewMappinID)`, decompiled, unverified in game, §13.168); both the same on 2.51 (§13.270) | `gamemappinsPointOfInterestMappin` 0x100; at each call the pin's RTTI type is a point of interest, the tracker's object a `gamemappinsMappinSystem`; a fault in either call turns the feature off | a grouped guest's NCPD pins show its own world's state, not the host's (`story.md`, "Open-world activities") |
| scene test (`scenetest.cpp`, `scene_test = on`; `story scene play …`) | 171003153, 2083726687 (`scnSceneSystem` vtable +0x230, +0x1b0), 723851351, 449252836, 1911699085, 2365013187, the handle release read out of 449252836 (2.51 inlines 2.50's 446828003, 3259568574, 731975264, 1250309504; `../research/engine/story.md` §13.270); 3969919645, 2566022476 (hooked) | `scnSceneResource` 0x2D8, `scnActorDef` 0x1E0, `scnPlayerActorDef` 0x100, `scnEntryPoint` 0x10, `scnSceneInstanceId` 0x20; the params' destructor calls a release after `lea rcx, [rbx+0x78]`; at each call, the scene system's vtable in the game's image and its two slots the functions above | every `story scene play` answers why not (`../research/engine/story.md` §13.180) |
| conversation options (`conversations.cpp`: a side character's quest options closed on a guest) | 2365013187 (the loader's load request, with the by-path wrapper's request; 2.50's 1250309504 is inlined in 2.51, `../research/engine/story.md` §13.270); 2017202228 (the SDK's `ResourceLoader::Get`, found first: the SDK's own lookup ends the process on a missing hash) | by RTTI name: `scnSceneResource.sceneGraph`, `scnSceneGraph.graph`, `scnSceneGraphNode.nodeId`, `scnChoiceNode.options`, `scnChoiceNodeOption` size and `.questCondition`, `questFactsDBCondition.type`, `questVarComparison_ConditionType.factName`; at each scene, its class `scnSceneResource` and every closed option found (else that scene stays refused) | a side character's conversation with a quest's talk choice is refused whole on a guest |
| story choices (`storychoices.cpp`: the talk choices a frozen guest's V is not offered, by running choice node) | `0xD34E2E8C` (the running choice node's options pass, hooked) | the pass's code (2.51): `mov edi, [rcx+0xC4]` at +0x29, `add rcx, 0xC0` at +0x37 (the mask walked by address; 2.50: `mov ebx, [rcx+0xC4]` at +0x22, `mov eax, [rcx+0xC0]` at +0x4C); the running node (no RTTI) +0x68 id, +0xC0 options mask, +0xF0 manager (+0x08 the scene's path, +0x30 back to the node, checked at each pass), measured on 2.50, the same on 2.51 (research story.md §13.252, §13.256); `scnSceneSystem` (RTTI size 0x10D0) +0x118: its scene resources, a DynArray of 0x30-byte entries (path +0x00, `Handle<scnSceneResource>` +0x18; §13.251), `scnSceneResource.sceneCategoryTag` by RTTI, `CResource` 0x40; at each pass the array's size and capacity, each handle's class and own path | a quest's scene already under way on a guest keeps its talk choices |
| scene privacy (`scenes.cpp`: private scenes, listening in) | 2365013187 (the loader's load request, by path, for a playing scene whose token is not found; 2.50's 1250309504 is inlined in 2.51); 2017202228, 3362732471 (the SDK's `ResourceLoader::Get` and `FindToken`, found first: the SDK's own lookup ends the process on a missing hash) | by RTTI name: `questSceneNodeDefinition.sceneFile`, `scnSceneResource.sceneCategoryTag` / `.actors`, `scnActorDef.actorName` and size; at each read, the resource's class `scnSceneResource` (guarded) | every scene counts as important: none private, none listened in |
| scene sections (`scenelook.cpp`: the section the host's scene plays, for its watchers) | 919149358, 1463425954 (the scene system's listener registration and removal, called by its vtable +0x268 and +0x288, which must hold these two at the first use); 732375914, 2380012562 (their code read) | `scnSceneSystem` 0x10D0; the code of the section condition's listener (events 0x50 each: scene path +0x20, kind +0x30 with 0x10 a section, its CName +0x40, +0x48 0 entered 1 left) and of the instance update's call of a listener (its set +0x10, count +0x20, slot 1 handed the instance); at each use the registry's pairs (+0x50, count +0x5C, 0x10 each), read before a removal (research story.md §13.415) | a watching guest is not told which section of the host's scene plays |
| scene fades (`scenelook.cpp`: the host's quest fades, for its watchers) | none | by RTTI name: `questRenderFxManagerNodeDefinition.type`, `questSetFadeInOut_NodeType.fadeColor` / `.duration` / `.fadeIn`; at each node, its class and its type's (guarded) | a watching guest does not see the host's scene fade |
| anim trace (`trace.cpp`, `trace` or `mirror` on) | 316482401 (`ApplyFeature`, hooked) | — | no trace, no mirror |
| golden boundary (`boundary.cpp`, `golden` on; a test instrument, not a feature: off is said in its trace file and the log, no degradation) | 0x39532858 (the opcode handler table: `InvokeStatic` 0x24, `InvokeVirtual` 0x25, hooked), 0xE1F920D6 (`CBaseFunction::ExecuteScripted`, hooked) | the handlers in the game image; `TandemGoldenProbe`'s bytecode holds each opcode with its callee (a function pointer, a CName) 4 bytes after it (2.50, not yet run in game; the handlers read the callee at +4 on 2.51 too, read live) | the hooks forward at once: no engine-boundary trace (testing.md, "Replay-proven") |
| pose data (`poses.cpp`, `TandemPoses`) | — | by RTTI name, no offset by hand: `workWorkspotResource.workspotTree`, `workWorkspotTree.finalAnimsets`, `workWorkspotAnimsetEntry.rig`, `.animations`, `.loadingHandles` and size, `animAnimSetup.cinematics` and `.gameplay` (a rig listed with no anim set is not authored), `scnSceneResource.playerActors` / `resouresReferences`, `scnPlayerActorDef.bodyCinematicAnimSets` and size, `scnCinematicAnimSetSRRefId.id`, `scnSRRefCollection.cinematicAnimSets`, `scnCinematicAnimSetSRRef.asyncAnimSet`, `animAnimSet.rig`; at each read, the object's class (guarded) | every workspot and scene reads as unread: a puppet in a workspot or a first-person cinematic is hidden (`fpp-poses.md`) |

Checked at their first use and not in the line: the pose hook (`pose.cpp`,
a probe installed by `TandemNative.PoseHook`: `animAnimNode_Output` 0x60,
its vtable and slot +0x128 inside the game's image), the device-cast reader
(`casts.cpp`: answers Unknown, `interaction casts` registered: the
functions' shape; the code that fills a class's listeners, 3532535727
`RegisterListener` and 3315405319 the script loader's pass, read at the
offsets the reader uses, `CClass` listeners +0x1B0, mask +0x1C0,
eventTypeId +0x2C0, a listener's name +0x18, type +0x20, scripted +0x22,
also `static_assert`ed against the SDK; then Device's listeners: a sane
count, each type in its mask, each scripted one its event function's
type).

Not checkable from RTTI, and said here so nobody assumes otherwise: the
signature of a function found by hash (its arguments, the `std::function`
the appearance changer takes), the animation driver's and the movement
controller's own layouts (`animation.hpp`, `controller.hpp`: no RTTI class),
the quest context's fields (+0xF8, read guarded for the trace and the phase
notes only).

## Derived offsets

Milestone 12 (update resistance): an offset the engine's own code reads
is taken from that code at startup, not compared with a number measured
on one patch. `tandem/codescan.hpp` looks for a pattern (hex, `??` the
displacement) in the first bytes of the function and reads it; every
match must agree, and the feature checks the relations between its
fields (the same field read two ways, a length byte beside its id, every
field inside its RTTI class). A patch that moves the field, or the
instruction inside its function, keeps the feature on; the log names the
value when it is not 2.51's. Built for `npc rarity` (`rarity.cpp`
`kDerived`); `engine_check.py` reads such tables (`derive`) and does the
same search on the exe.

Not derivable: what the plugin reads through the SDK's structs (the
`static_assert`ed members: `entIComponent`, `animRig`, the slot component:
compile-time, guarded by `PropertyAt` and `ClassSizeIs`), the layouts of
objects no code we find reads at a known place (the quest context, the
animation driver), and a function's signature. A class whose RTTI
property moved turns its feature off with the new offset in the log;
`tools/re/patch_diff.py` lists them all for the next build.

## A new patch

1. `tools/re/rtti_dump.py` on the new game (live), its exe and RED4ext's
   new `cyberpunk2077_addresses.json` into a folder like `.cache/re`.
2. `task patch:diff -- OLD NEW` (`tools/re/patch_diff.py`): the startup
   checks OLD passed that NEW fails, by feature, each with the new value
   where it can be found (a property's offset, a class's size, the same
   bytes a few bytes off, a digest's code moved); tandem's hashes gone from
   the address library; the classes and enums tandem names that changed
   (an enum whose values moved is data on the wire or in a save: 2.51's
   `gamedataStatType`, `release.md`). Exit 0: nothing tandem uses
   changed. Run on 2.50 → 2.51: 0 of 2.51's checks fail, 42 named classes
   or enums changed (the device classes' fields 0x10 down, `entIPlacedComponent.worldTransform`
   gone, `gamedataStatType` 94 values moved); 2.51 → 2.50: 111 checks fail
   in 19 features, 17 of them with the bytes found nearby.
3. Until `compat::kGame` is bumped, a newer game runs behind those checks
   (`release.md`, "A newer game", the `game version` state).

## Verifying

- **Offline, before any game**: `task engine:check` (`tools/re/engine_check.py`)
  reads every constant the startup checks compare (byte arrays, digests, hex
  tables, the riders' sites, call and jump targets, `ClassSizeIs`,
  `PropertyAt`, vtable slots, every hash) out of `plugin/src/engine` and does
  each comparison on the exe, address list and RTTI dump in `.cache/re`
  (`--cache DIR`: another version's). A code constant no reader of the tool
  consumed fails it, with or without the exe (CI runs it on the sources
  only): a new kind of check gets its reader there. Not read: the PhysX
  methods (`forceguard.cpp`, no `PhysX3_x64.dll` in the cache), the SDK's
  `sizeof(anim::Rig)`. On 2.51 (2026-12-19): 121 code checks, 85 layout
  checks, 97 hashes, none differ; on 2.50's exe only 10 of the code checks
  pass, as they must.
- The 2.50 functions 2.51 inlined, which the SDK series and RED4ext's
  Compat250 redo in C++: `tools/re/compat250_check.py` (same task) runs each
  original in the 2.50 exe on crafted memory (`tools/re/emu.py`, Unicorn) and
  states its writes, calls and result (research `re.md` §13.344).

- A normal start on 2.50: the line says `0 off`.
- A test build with one hash changed to a missing one must start the game
  with that feature off and the others on (not run in game yet); with a
  core one (the idle `SetAnimation` hash), the Co-op page must show its
  popup naming puppet movement and offer only the bug report.
