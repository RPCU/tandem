# Remote player puppets: spawning and moving

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 2. Spawning remote player puppets

**Records** (`code/assets/Tweaks/CyberpunkMP.tweak`)

- `Character.MaMuppet` / `Character.WaMuppet` **inherit from `Character.Panam`** (not `Character.Muppet`
  — editing `Muppet` does nothing; `MAP:2404`). Overrides: `appearanceName = "TPP_Body"`,
  `priority = SpawnableObjectPriority.Regular`, `reactionPreset = ReactionPresets.NoReaction`,
  `uiNameplate = UINameplate.MpPlayerSettings`, `abilities += [CanCrouch, CanSprint]`,
  `entityTemplatePath = mods\cyberpunkmp\player_{ma,wa}_tpp_cutscene.ent` (a copy of the player TPP
  cutscene template), one `genders` entry each.
- Must blank `displayName`, `fullDisplayName`, `alternativeDisplayName`, else every remote is labelled
  "Panam" (nameplate reads the record first) (`tweak:11-18`). Set the shown name at runtime via
  `displayName.unk08` on the object (`App/World/AppearanceSystem.cpp:332-333`). [2.5-verified]
- `tags -= ["Invulnerable","Immortal"]`: NPC god mode comes from record tags
  (`NPCManager.Init → SetNPCImmortalityMode`, npcManager.script:123, god-mode source `'Default'`);
  `Invulnerable` makes every hit DealNoDamage on the shooter's side, so PvP silently does nothing
  (`tweak:84-99`). Runtime backstop: remove god mode source `'Default'` and re-check after 1 s
  (NPCManager init can land after `OnEntityAttached`) (`9079c107`). [2.5-verified]
- Cutscene player rigs ship almost no locomotion clips ("the male glide"); story NPC records (Panam,
  Jackie) carry full locomotion sets. `Character.MaJackie`/`WaPanam` variants exist, unvalidated
  (`tweak:325-361`). The state machine logs `walk_0` clip length at attach; 0 = no walk clip
  (`Game/Animation/PuppetDriver.cpp:36-41`).
- `Character.Player_Puppet_Base` (real player rig): identity worked (real faces/bodies) but player
  records never enter the NPC idle-controller pipeline → frozen statues, clothes as painted fragments;
  `walk_0` length −1 (no NPC locomotion clips in the player graph) (`1845cfd3`, `bb738cad`,
  `0a6f2912`); round 2 with transform writes did not visibly move (`d3587258`,
  `App/Settings.h:126-131`). Reverted to mannequins. [2.31-only]
- The cutscene template is a PLAYER template: it customises itself from the **local** player, so without
  a working remote appearance apply every remote looks like you (`9e640e36`).
- Server-declared NPCs: `NotifyCharacterLoad.puppet_record` optional (absent for players), standing
  only, no AI (`c84e82d9`).
- Male cutscene template lacks most locomotion clips (male glide); female animates (`feb1e504`).

**Spawn call** (`code/assets/redscript/World/NetworkWorldSystem.reds:525-547`)

- `DynamicEntitySpec{recordID, alwaysSpawned=true, position, orientation, persistState=false,
persistSpawn=false, tags=[n"CyberpunkMP.Puppet"]}` → `GameInstance.GetDynamicEntitySystem().CreateEntity`.
  An invalid `TDBID` spawns nothing silently → fall back to the muppet. Lookup:
  `DynamicEntitySystem.GetEntity(id)`; delete via script. [2.5-verified]
- Vehicles use the same spec with tag `CyberpunkMP.Vehicle`, and readiness via Codeware's
  `CallbackSystem.RegisterCallback(n"Entity/Attached", …).AddTarget(DynamicEntityTarget.Tag(...))`
  (`World/VehicleSystem.reds:12-43`). [2.5-verified]
- `CreateEntity` returns an id immediately; the entity arrives later. Register the id in your own
  lock-free registry **before** it finishes assembling (animation-thread hooks look puppets up by id
  hash only) (`NetworkWorldSystem.cpp:145-160`). Spawn requests that arrive before the world is ready
  are queued (`:60-65`). A respawn for a known id replaces (despawn first), else frozen duplicates
  ("ghosts") accumulate (`:67-74`, `:193-201`).
- `id.IsDynamic()` false → spawn failed; garbage `/npc` records (`Character.<record>` pasted literally)
  produced half-spawned ghosts and were suspect #1 in a crash (`MAP:1331-1342`).
- Body gender is sent by the server next to the name; never re-derive it from the ccstate blob (a parse
  hiccup made a female spawn as the male mannequin, `NetworkWorldSystem.cpp:89-94`, `82c0ab9c`).
- ECS gotchas around spawn: a 4-field component constructed with 3 args shifted `usesDriver` into
  `AuthorityEpoch` for every puppet ever spawned (`832f3eb1`); after `emplace`/`add` an entity can
  change archetype, so references to its other components go stale (`162aca8c`); register every
  non-POD component before first use (else memcpy + double free) and keep components
  default-constructible (`98b12fa2`, `cc0629c2`).
- Registry the animation hook reads: fixed array of atomics + high-water mark (a mutex in a hook that
  fires for every animated entity cost frame rate) (`dd9c0744`).
- On world detach: first clear the registry (hook goes silent), destroy the interpolator, drop vehicle
  state, then forward (crash-on-quit, `d2e9ba53`).
- Entity readiness: Codeware's status byte at entity **+0x156** (2.31; CW still declares
  `Status = OffsetPtr<0x156>` in `Red/Entity.hpp:57`) (`01f92ab6`). [2.5: CW uses it]

**Making the puppet a target / hostile** (`MAP:2404`, `tweak:101-138`, `code/assets/redscript/Hackable.reds`)

- `IsQuickHackAble()` needs `objectActions` with ≥1 `PuppetQuickHack`; Panam has none. Working list
  dumped live from `Character.rcr_sixthstreet_hooligan_melee1_knife_wa`: `QuickHack.BaseOverheatHack,
BrainMeltBaseHack, BaseContagionHack, OverloadBaseHack, SystemCollapseHackBase, MadnessHackBase,
SuicideHackBase, GrenadeHackBase, BaseBlindHack, BaseWeaponMalfunctionHack,
BaseLocomotionMalfunctionHack, BaseCyberwareMalfunctionHack, BaseMemoryWipeHack, BasePingHack,
BaseCommsCallInHack, BaseCommsNoiseHack, BaseWhistleHack`. Names in game scripts are wrong
  (`BlindHack`, `MadnessLvl3Hack` don't exist).
- Hostile attitude (`Att_Hostile`) toward the local player, per puppet (no faction change), satisfies
  both targeting gates: weapons use `TSF_EnemyNPC` = All(Obj_Puppet|Att_Hostile|St_Alive) AND
  Not(Obj_Player) (targetingSearchFilter.script:79); quickhacks need `IsQuickHackAble()`
  (scriptedPuppet.script:4045: active, not crowd, `IsAggressive()`, record objectActions incl.
  PuppetQuickHack, attacker has a cyberdeck). `GameplayRestriction.FistFight` did not work. Templates
  already have 16 `gameTargetingComponent`s (`6f431c54`, `4e16bb91`). [2.5-verified] Side-effect: NCPD/NPC AI treat players as threats — and on 2.5 the puppet's
  own Panam combat brain then joins fights and walks the body around (see §3).

**Stopping the puppet's own AI**

- `reactionPreset = NoReaction` alone is not enough on 2.5: the Panam behaviour tree owns movement;
  teleports lose to it; in combat it walks the body away (`InterpolationSystem.cpp:106-116`). [2.5-verified]
- What works: an engine movement controller attached to the move component (the MultiMovementController
  hijack, §3), or an always-active `AIMoveToCommand` with `finishWhenDestinationReached=false`,
  `ignoreInCombat=false`, `removeAfterCombat=false` (the tree yields movement to an active move command,
  tweakAIConditionChecks.script:3417) (`NetworkWorldSystem.reds:786-871`).
- Cancel `AIMoveToCommand` before mounting a puppet into a vehicle (mount is an AI event)
  (`World/VehicleSystem.reds:86-92`).

**What crashed on 2.5 during spawn/dress**

- Dressing remotes through hand-numbered `ITransactionSystem` vtable slots (`GiveItem`/`AddItemToSlot`,
  "0x250 and on") — 0xC0000005 reading 0xFFFFFFFF 16 s after join, every client that saw anyone
  (2026-11-01 23:05/23:08). Fix: call `TransactionSystem` from redscript (compiler-checked)
  (`AppearanceSystem.cpp:395-412`). [broken-on-2.5]
- Engine-attached `MultiMovementController` crashed an observer 2.2 s after attach on 2026-11-01
  (0xC0000005 writing into the exe image, test.74) — later re-enabled as default, see §3.
- 21 C++ exceptions at one address during world attach (2.31, not chased, `MAP:713-715`).

**Threading (the biggest crash class, 2.31 but engine-generic)** (`MAP:1289-1325`)

- Engine callbacks reached from redscript (hit hook, `OnVehicleEnter`, `OnVehicleReady`, mount events)
  are dispatched by the **job system on arbitrary threads**. "Called from redscript" ≠ main thread. Two
  threads inside flecs' unlocked stack allocator = the crash that looked like an entity-readiness bug.
  Fix: no ECS/world access off the main thread; lock-free id registries; marshal to main thread by id
  (never by component pointer — mounts rebuild components, `InterpolationSystem.cpp:1368-1377`).
- Never structurally modify an ECS entity inside an OnAdd observer dispatch (`:994-1019`).

## 3. Moving puppets — every method tried

<!-- prettier-ignore -->
| Method | Where | Result |
| --- | --- | --- |
| **MultiMovementController (MMC)**: C++ object mimicking the engine's 19-slot idle/movement-controller vtable, attached via `AttachController` (hash **4018412273**, `float(move::Component*, Controller*)`) when the hooked `IdleController::SetAnimation` (hash **2268141838**) first fires for a registered puppet | `Game/Animation/MultiMovementController.{h,cpp}`, `InterpolationSystem.cpp:1296-1431` | 2.31 original. test.73: needed the 2.5 `IComponent::owner` fix first (`7bef6e17`). test.74: observer crashed 2.2 s after attach, AV writing `0x7FF7012DBCE8` (inside the exe image), RIP `exe+0x3E7863` inside function hash **2582323196** (`74de8dfd`, `b88e1040`) → retired. Static re-measure against the 2.5 exe (`e3c5e455`): IdleController vtable exactly 19 slots, same order; `AttachController` reads only `type` at **+0x8** and pushes the controller onto **move component +0xA8**; engine `AnimationDriver` size **0x30** (Detach zeroes +0x00..+0x28); `AnimationData` size **0x3C**, same field order. Crash-free on test.85/86; **default since test.87** (`0662a27a`, `App/Settings.h:140-146`). [2.5-verified; test.74 crash never explained] |
| Transform-only: write `IPlacedComponent::SetTransform` (hash **1828854026**, same native Codeware's `Entity.SetWorldTransform` uses) each frame + `PuppetDriver` feeding anim features | `InterpolationSystem.cpp:100-104,498-525` | Used as the 2.5 fallback after test.74: bodies glide with no walk cycle (`74de8dfd`). test.75: **an NPC-record body's own movement component writes the position back every frame** — no visible movement (`fbade8f7`, `NetworkWorldSystem.reds:718-726`). [broken-on-2.5 for NPC records] |
| `TeleportationFacility.Teleport` ≤10×/s, only after 2 cm | `NetworkWorldSystem.reds:727-741` | Did not visibly move the body (test.79, `832f3eb1`); as a snap, every one failed and the gap stuck at 13.5/9.2/22 m for minutes (test.80, `ea776938`). [broken-on-2.5] |
| **AI steering**: `AIMoveToCommand` re-issued ≤4/s (retarget at 0.75 m, gait change, or ≥1/s); lead 0.6 s of velocity (≤4 m); target = lowest Z in last 0.8 s (ground, so jumps don't float the body); gait bands stand/walk/run/sprint at <0.3/<2.5/<5.5 m/s, +1 gait past 1.5 m behind, sprint past 3.5 m; straight line (`ignoreNavigation`) inside 3 m; "unstick" (straight line) if <0.5 m progress in 1.5 s while >2 m off; snap via `AITeleportCommand` (`doNavTest=false`) if >8 m for 1 s or >20 m, ≤1 per 2 s, cancel pending teleports before every move (a dead one froze the body at 12-15 m) | `InterpolationSystem.cpp:106-376`, `NetworkWorldSystem.reds:786-871` | Evolution: test.79 first walk cycle on 2.5 (`832f3eb1`); test.80 first 30 s good (0.3–2.5 m, 0 snaps) then lost (`ea776938`) and the body was **invisible** because the hook skipped vanilla idle (`56c559ce`); test.82 pathfinder parks ~2.2–2.5 m short (it treats ~2 m as arrived) and a dead `AITeleportCommand` blocks later moves (`fcb7ce5c`); test.83 jumps made the body float (`5487654f`). Final measure: **3–10 m behind (worst 17 m), 2–38 unsticks / 10 s** on a healthy link (test.86, `0662a27a`). Kept as per-machine fallback `mod-steered-movement.on`. [2.5-verified, poor quality] |
| Mod-spawned puppet _as the local player_ (`LocalPuppet.reds`, `-mod-local-puppet`) | `MAP:1403-1412` | Ruled out by design decision, dead code. |

**Final choice on 2.5** (`0662a27a`): engine-attached MultiMovementController (original 2.31 design),
default since test.87 — exact per-frame position, the engine's own locomotion animation, and it keeps the
Panam AI off the body (when it was removed on 2.5 the AI walked bodies around on its own, e.g. after the
local player fought police). Steering is the fallback. Remaining lag after test.85 was the
interpolation buffer, not the controller (`c193e801`).

**Measurement method worth copying**: a 10 s per-puppet summary line (commands, snaps, landed snaps,
unsticks, body vs target position, worst gap, engine view via `MpDescribePuppet` = attached / active /
appearance / AI LOD / high-level state) (`InterpolationSystem.cpp:334-375`, `56c559ce`).

**Upstream 2.31 traps**: `moveComponent->speed` at the hand offset read ~3e8 → use measured
distance/time (`88d58885`); read position from `worldTransform`, not `localTransform` (not updated
while walking) (`9732c461`).

**MultiMovementController facts** (layout is an **engine ABI** — no base class may be added, it would
reorder the vtable, `MultiMovementController.h:51-54`)

- Fields after vptr: `u32 type` (+8; `kMulti = 1<<10` marks ours), `bool attached`, `bool highPriority`,
  `move::Component*` (+0x10), `EntityID`, then own data. Allocated with the engine's
  `Memory::AI_MovementAllocator` / `PoolAI_Movement` (`Game/Entity.h:12-22`).
- Vtable: GetMemoryPool, dtor, PreTick, Tick(delta), **GetDeltaTransform(Vector4& posDelta,
  Quaternion& rotDelta)** (the engine moves the body by the returned delta = target − current placed
  position), sub_28(bool&), sub_30, sub_38, **SendAnimationParameters(delta, pos, orient)**, sub_48,
  sub_50, GetName (CName "Multiplayer Controller"), sub_60 (return true), sub_68, sub_70, Mount, Attach,
  Detach, GetAnimationParameters — 19 slots.
- `GetDeltaTransform` runs on the **animation thread**; null-check `component->owner->placedComponent`
  (mounting reparents the entity; unchecked derefs killed a driver ~25 s after a remote mounted). A
  frozen target while seated produced a 250 m "delta runaway" impulse (`MultiMovementController.cpp:43-95`).
- The hook: on the animation thread, match puppets by **entity id hash only** (reading `tags` raced the
  main thread's construction and crashed); skip driver puppets; skip during a 4 s vehicle-exit grace
  (attaching into the post-unmount component rebuild crashed an observer); attach on the main thread,
  re-resolving the entity and move component from the id (`InterpolationSystem.cpp:1308-1426`;
  UAF `1845cfd3`, exit grace `5a606f11`). On 2.5 the hook must still call the vanilla idle for puppets
  nothing else animates, or the body is invisible/unposed (`56c559ce`).
- **2.5 offset trap**: the 2.31 `Game::EntityPtr` = component+0x90 is past the end of `IComponent` on
  2.5; use the SDK's `IComponent::owner` at **0x50** (`InterpolationSystem.cpp:1310-1313`). With the
  wrong owner nothing matched and remotes stood still. [2.5-verified]
- `move::Component` 2.5 (vendored SDK `moveComponent.hpp:29-56`): size 0x2C0; `MovementRepresentation`
  (0x30, activeEntry 0x28) at **0x138**; worldTransform 0x1C0, position 0x1E8, speed 0x220,
  deltaFrame 0x22C. 2.31 stub had controller* at 0xA8 and a SpinLock at 0x128 (`Game/Movement.h`). [2.31-only for the stub]
- Old `ExPuppet` decode: `Teleport` virtual after 34 `sub_*` slots from 0x108, `m_moveComponent` at
  0x420 (`Game/Puppet.h`) — **retired**; SDK notes its moveComponent offset "was already wrong on 2.31"
  (`vendor/RED4ext.SDK/NCO-PROVENANCE.md:77-78`). [broken-on-2.5]

**Other movement facts**

- Local player placement: `TeleportationFacility.Teleport(player, pos, EulerAngles(deg))` (radians on
  the wire ×57.2957795); setting position directly drops people through the world. Even the facility
  lands before collision is ready on a fresh spawn → the game's out-of-bounds recovery parks you in a
  holding volume ("the box") in a loop; arm a 1.5 s watchdog and re-place up to 3× (`MAP:688-700`,
  `NetworkWorldSystem.reds:873-899`). Teleporting while mounted: tell the network you left, unmount
  (instant `UnmountingRequest` + `AIEvent "ExitVehicle"`), wait 0.5 s, retry ≤4, last resort
  `WorkspotSystem.UnmountFromVehicle(vehicle, player, true)` (`:616-715`).
- Don't build `EulerAngles`/native structs with constructor args in redscript (UB warning); set fields.
- While driving, the client sends the **vehicle's** transform as the player's position
  (`NetworkWorldSystem.reds:625-630`).
- A mounting event where the player is the **parent** (carrying a body, grappling) is not a vehicle
  entry — check `childId == player` and `parentId` resolves to `VehicleObject` (the bug sent no position
  until unmount: 237/349 "Couldn't find vehicle: 1", send rate fell to 12–17/s, observers dry on up to
  81/1038 frames) (`World/VehicleSystem.reds:169-198`, `0cfdaa0b`). [2.5-verified]
- Mounted passengers send no movement (parented to the car) → the server must measure them from the
  vehicle for range checks (`6336bd5d`). Clients ignore movement for attached entities.
- Teleport while mounted fires `OnVehicleExit` twice (0.115 s and 0.123 s); suppress the second
  (`e53b7b86`).
- 4 s vehicle-exit grace froze the target while the player moved → 250 m pop; fix was a 250 ms ease
  out of the frozen position (`MAP:1512-1515`, `InterpolationSystem.cpp:469-496`).

### 13.22 Every way a V moves: the signals, and NPC bodies in water (2026-11-18, scripts and exe read)

Read from the 2.50 scripts (`final.reds` line numbers) and the exe on
disk; none of it run in game yet. Used by `core/include/tandem/movement.hpp`
and `scripts/tandem/Movement.reds`.

- **`LocomotionDetailed` is the placement signal.** Every locomotion state
  writes it on entry through `LocomotionTransition.SetDetailedState`
  (281168: Stand 280901, Fall 285568, Crouch 289647, Climb 529545, Ladder
  530440, Slide 553244, Vault 556464, Jump 557425, DoubleJump 557518,
  Knockdown 558466); values are `gamePSMDetailedLocomotionStates`
  (6855, 0..31: fits 5 bits). `Fall` (282014–282037) and `Landing`
  (558037–558115) are written too. [2.5-untested]
- **Swimming** is a separate high-level state (`gamePSMHighLevel.Swimming
= 6`), with `Swimming` = `gamePSMSwimming` (6965: Surface 1, Diving 2,
  Climbing 3 = getting out); vanilla treats `Swimming <= 1` as at the
  surface (21410). `LocomotionDetailed` is then stale: the swim value wins.
  [2.5-untested]
- **Elevators**: the elevator device sets `IsPlayerInsideElevator` and
  `IsPlayerInsideMovingElevator` on the player's PSM blackboard (198537,
  198545). `IsInWorkspot` is an Int set to 1/0 on workspot enter/exit
  (549017, 549035); `Felled` a Bool set from the felled status (44692).
  [2.5-untested]
- **`IsOnGround` has no script writer** (only listeners, 313710): whether
  the engine fills it is unknown, so it is not sent; the PSM scripts ask
  `StateGameScriptInterface.IsOnGround()` instead (247352, with
  `IsOnMovingPlatform()`, only inside a state). [2.5-untested]
- **NPC bodies in water.** The scripts have no NPC swimming: an NPC in
  water is a ragdoll or a corpse. `NPCPuppet.KillIfUnderwater` (128196)
  force-kills an NPC whose head slot is below
  `AIGeneralSettings.underwaterDepthKillThreshold` under the water level
  (`AIScriptUtils.GetWaterLevel`, 158907); it runs from the AI ragdoll
  behaviour (`AIRagdollDelegate.DoCheckWaterLevel`, 471005). Puppets are
  spared it (wrapped in Movement.reds). With the pose stream on, a puppet
  gets V's own swim and dive pose (every body bone and the hips' height),
  so placement is the whole job; without it, the body has no swim
  animation (the controller plays idle). Whether the engine lets an
  NPC-record body sit below the water surface (buoyancy, a character
  controller) is what the `movement-course` scenario will show. [2.5-untested]
- **What the engine does with `GetDeltaTransform`** is not traced yet. The
  engine's idle controller (vtable `0x1430333b0`, 19 slots; slot 18 =
  `0x14053c970`, hash 2268141838, the `SetAnimation` NCO hooks) has slots
  2 and 3 (PreTick, Tick) as a bare `ret` (`0x1401ff2b0`); its slot 4 is
  `0x141956030` (hash 1662787369); slot 5 (`Unknown05(bool&)`) only writes
  false (`0x14020b000`), as ours does; slot 11 returns its CName
  (`0x14053c91c`). The move component (`moveComponent`,
  vtable `0x143033168`, constructor `0x14022f2fc`) keeps the controller
  stack at +0xA8 with the default controller inline at +0xB0
  (`AttachController` 0x14022ed40 compares types at +0x8, pushes with
  `0x14022edc4`). If the delta goes through a character controller
  (gravity, collisions, step height), a puppet in the air or on a ladder
  would be held back: the controller then teleports the body
  (`TeleportationFacility.Teleport`, 192802) and logs `teleport #N`.

### 13.198 The crash at exe+0x53A742 is a vehicle teleported while its physics are not ready, not a controller's Detach (2026-12-05, b30 and b32 crash dumps and the exe read, not run)

Source: the partner's four REDEngine crash dumps on instance c
(`ReportQueue/Cyberpunk2077-20261201-210853-312-420`, `…-215133-308-400`,
b30 at `coop leave`; `…-20261202-154506-312-316`, `…-155101-308-420`, b32), each crashing thread's
context and stack read from the `.dmp`; the 2.50 exe disassembled and
decompiled (`tools/re`).

- All four: EXCEPTION_ACCESS_VIOLATION reading 0x20 at exe+0x53A742 (hash
  3526693378, `0x14053a738`: `movss xmm2,[rcx+0x20]`, `rcx` null), on a
  job thread, the same call chain each time: the teleportation facility's
  update (3386721022, `0x1402f01d4`) → its queued request
  (1200757766, `0x1407e4e08`, the weak handle locked, a virtual call
  `+0x220`) → the vehicle's teleport handler (3847493374, `0x142b97338`) →
  the vehicle's teleport (2250642713, `0x141545970`) → the physics state's
  setter (2592348558, `0x1406e4e80`, §13.155: clear `0x10`, then set
  `0x20`) → `0x14053a738` with the physics object's (`+0x2D0`) `+0x68`,
  null. The teleports' targets, on the stack, are street spots: two of
  four where the partner's logs show street vehicle copies spawning
  (`(-1448.3, 1272.7, 57.7)`, a parking spot copies spawn at in b32 and
  b30; `(-995.3, 1898.7, 50.3)`). [2.5-verified] for the crash, its stack
  and targets
- The b30 reading of this section (exe+0x53a742 under an array destructor
  1825441722 from 1636899834, the move component's controllers torn down,
  our `PuppetController::Detach` nulling the controller's `component`) was
  wrong: no controller is on the stack; the `controller detached` lines
  before it were puppets going at the same time. #396 (Detach leaves
  `component` to the engine, our reads go by `m_onComponent`) stays:
  harmless, and the engine's field. [2.5-verified]
- The setter reads the physics object's `+0x68` unchecked whenever the
  state changes, so a teleport faults when the vehicle has a physics
  object without its `+0x68` and the state has `0x10` set or `0x20` clear.
  A copy just spawned is in that state for a few frames (the same read
  killed both games on 2026-11-22 through our own setter call, now gated by
  `vehiclemove.cpp`'s readiness); tandem's first-placement and "not held
  yet" teleports (`VehicleMoves.reds` `MoveBody`), a reused retired proxy
  (`Traffic.reds` `Reuse`) and copies deleted at a leave with a teleport
  still queued (the request holds a weak handle and runs later on the
  facility's job) all reach it. [2.5-static]
- The **vehicle teleport guard** (`engine/guards.cpp`, feature `vehicle
teleport guard`) hooks the teleport (2250642713) behind a check of its
  first 0x31 bytes, its two calls landing on the setter and the setter's
  three reads; armed once `vehicleBaseObject` is 0xBC0 bytes. It skips
  exactly a teleport that would fault (a state change with the physics
  object's +0x68 or the rigid body, +0x2D8, missing; reads only, on the job
  thread, a count said by `vehicle teleport guard: N teleports of a vehicle
without its physics skipped`). A safety net for what is not ours.
  [unverified] until a sweep runs it
- **What the teleport reads after the setter** (2.51, exe read 2026-12-13,
  `task engine:check`), each through a pointer it does not check and
  whether or not the setter changed the state: with the request's byte
  +0x60 set, the rigid body (+0x2D8) is zeroed (`mov rcx, [r14+0x2D8]; mov
[rcx], rsi` at +0x3F); else its call at +0x7E (457775029, `0x14261DC70`)
  writes the transform into the vehicle's +0x5F0 (+0x31) and, with a
  physics object, calls 3870038721 (`0x1426EFB60`) at +0x61, which reads
  the object's +0x60 (its vehicle) and writes that one's rigid body's
  +0x150 (+0x12, +0x24). The guard skips those too (the wide guard, its
  bytes checked apart: where they differ only the setter's reads are
  guarded). Whether a vehicle the engine detaches has them null is
  [unverified]. [2.5-static]
- **Our own cause, removed**: every vehicle teleport of ours goes through
  `TandemVehicles.Teleport` (`Vehicles.reds`), which asks
  `TandemWheels.PhysicsReady` (the rigid body, and the physics object's
  +0x60, +0x68, +0xD0 when it has one) and notes the teleport
  (`TandemWheels.NoteTeleport`); `MoveBody` leaves a body whose physics are
  not ready where it spawned (neither held, moved nor teleported), `Reuse`
  takes no such retired body, a police car is placed once ready. A body
  with a teleport of ours noted less than 0.5 s ago is not deleted
  (`TandemEntities.Delete` → `DeleteLater`, `TickDeleting`) nor disposed
  (`RunDisposals`) until it has run, at a leave too. Scenario
  `vehicle-churn` (spawn, teleport every tick, delete in the tick of a
  teleport, then `coop leave`) refuses any guard skip. [unverified]
- Where the b32 two struck (main fa57d25d, #396 in): `…-154506-312-316`
  (thread 316, mid-session, 0.2 s after the partner rebuilt a puppet,
  `puppet N: clips …`; pair-device-distract-guest) and `…-155101-308-420`
  (thread 420, at the end of pair-device-distract-streamed). Return
  addresses read from the stacks (not unwound), the same in all four:
  exe+0x1082d88, +0x6e4f17 (in the setter, after its call), +0x15459a1
  (the teleport), +0x2b973b1 (its handler), +0x1fc6ab (stale), +0x323be58,
  +0x7e4ecc (the facility's request), +0x2e03c8, +0x2f02c0 (the facility's
  update), +0x21adabe. [2.5-verified]

### 13.204 Two Vs on one spot shove each other: the copies' feedback, and V's template's Player Blocker capsule (2026-12-05, the b29 pair-glass and pair-same-spot logs, 2.50 scripts and the template read)

Source: pair-glass of 2026-12-01 15:12 (`.cache/scenarios/pair-glass-151131-on-a`,
both games' logs), `final.reds (2.50)`.

- Both Vs put on one spot ran together 102 m down Kabuki's street in 26 s:
  the host's copy of the partner went from (-1158.8, 2012.2) to
  (-1156.0, 1910.8) at 4.3 to 6.6 m/s, 0.1 to 0.3 m from its target
  (the partner's V itself moved), while each HUD said the other V was 1 m
  away the whole time; footsteps at walking gait, poles and lights broken on
  the way. [2.5-verified] for the run
- Why (inferred, not measured): each game draws the other V where it was
  about 65 ms ago (`drawn 66 ms behind`). Two Vs closer than that delay
  times their speed each see the other's copy behind them, and the copy's
  body, moved there by its controller through the engine's character
  movement, walks into the local V and pushes it forward; the pushed V's
  new place is sent and its copy on the other game pushes that V forward
  in turn. Stable at about the speed where the lag covers the gap.
  [inferred]
- Vanilla's switch for a body that must not push: `NPCPuppet.DisableCollision`
  / `EnableCollision` (109680, 109685) set `m_disableCollisionRequested`;
  `UpdateCollisionState` (109661) then calls the AI component's native
  `DisableCollider` / `EnableCollider` (67505, 67507) and toggles the trace
  obstacle; a downed, ragdolled or defeated body stays off whatever the
  flag. Used for a grappled body (`MountingStartDisableComponents`, 110226)
  and a body dead on spawn; the AI sub-action `DisableCollider` (377132)
  turns it off for an animated action while the NPC keeps moving.
  Shots still hit such a body (a grappled shield is shot). [2.5-untested]
  for a puppet's controller with the collider off
- The flag alone does not stop it: pair-same-spot on main 073c6377
  (2026-12-05 15:06, instances a and c) logged `its collider off` on both
  games, and the two Vs still ran 28 m in 8 s at 5 m/s (the host's copy
  of the partner from (-1158.8, 2012.2) to (-1185.5, 2001.8)). Either the
  puppet resolves no `npcCollision` (then `UpdateCollisionState` does
  nothing) or that collider is not what pushes. Now the AI component's
  `DisableCollider` and every `SimpleColliderComponent` are switched
  directly, and the line names what was. [2.5-verified] for the run
- Neither was what pushes: pair-same-spot on main bfe012b9 (2026-12-05
  22:20, `.cache/scenarios/pair-same-spot-221754-on-a`) switched
  `AI collider NameplateCollider npcTraceObstacle` off on both games, and
  the two Vs still ran 94 m in 24 s at 5 m/s. [2.5-verified] for the run
- What a puppet's template holds (`player_wa_tpp_cutscene.ent`, its
  compiled package read from 2.50's files, 2026-12-05): no `npcCollision`
  at all; its two `entSimpleColliderComponent`s are query shapes only
  (`isQueryShapeOnly`): `NameplateCollider` (capsule r 0.3 m, h 0.85,
  preset "Nameplate") and `npcTraceObstacle` (r 0.4, h 0.9, "NPC Trace
  Obstacle"). Its one physical body is an `entColliderComponent` named
  `Collider`: a capsule r 0.3 m, h 1.3, mass 481 kg, filter preset
  **"Player Blocker"**, moved with the entity. Each copy, put where its V
  was 65 ms ago, presses that capsule into the local V from behind; the
  character controller is pushed out forward. [2.5-verified] for the
  template's contents; [inferred] that the blocker is the pusher
- Vanilla switches a player blocker with `IComponent.Toggle` on its
  `ColliderComponent` (a device's `player_blocker`, `final.reds (2.50)`
  :202027-202034). `SetCollider` now toggles every `ColliderComponent` of
  the copy but `HitPhysicalQueryMesh` (shots), with the flag and the AI
  collider, and leaves the query shapes alone. [2.5-untested]
- Also: the host's copy logged `off` at 1.01 m, `on again` at 0.80 m and
  `off` at 0.80 m within 160 ms: the rise test (2.2 m) had no hysteresis;
  on again now needs 3.2 m up or down (or 2.5 m on the flat). [inferred]
- Used: core `puppets::ColliderOff`, `PuppetDriving.reds` `DriveContact`;
  `players.md`, "Two Vs on one spot"; scenario `pair-same-spot`.

### 13.211 A move component holds one controller: a proxy's own behaviour takes it from ours (2026-12-05, the arms-guest logs of bd65121a on instance c and the 2.50 exe read, not run)

Source: `tandem-2026-12-05-19-05-01.log` (instance c), the exe at
`AttachController` (hash 4018412273, `0x14022ED40`).

- **One slot, not a stack.** `AttachController(move, controller)`
  (`0x14022ED40`) reads the current controller at `move+0xA8` (null: the
  component's own idle controller at `+0xB0`) and calls `0x14022EDC4`, which
  refuses the new one only when the current one's dword at `+0xC` is
  non-zero and the new one's is not above it; otherwise it detaches the
  current one (`0x14022FE9C`, its `Detach`, slot 17), stores the new one,
  calls its `Attach` (slot 16), writes `+0x20 = 1` (the "engine wrote
  +0x20=01" line) and gives it the mount parent (slot 15). Ours leaves
  `+0xC` at 0, so any controller of the game's replaces it, and when that
  one goes the slot falls back to the idle controller: ours never comes
  back by itself. [2.5-static]
- **What took it.** Our V's first blow on proxy 127 (19:07:18.015, the
  mantis blades) put our V in combat (`stealth: combat state 1`, 18.051);
  the three proxies of that recording lost their controller one after the
  other (127 at 18.090, 126 at 18.888, 125 at 19.923), 126 then fired at
  our V through `AIWeapon.Fire` "with its brain off", and the proxies'
  ranged hits on our V (type 10) came every few hundred ms. Put back
  (`consistency: proxy 126 was 4.1 m from its owner's NPC`, 25.517), 126
  lost the controller again 66 ms later, and walked away from our V as the
  pilot came at it (5.17, 3.03, 3.08 m when the gorilla arms' blows
  spawned; 8.35 m from its owner at 38.516); 125, put back at 28.517,
  kept it (0.00 m for 20 s). The behaviour tree runs actions with the AI
  component off (§13.154: a slide's controller added through
  `0x14022ED40`), and Pacify had only cleared the trackers once: a threat
  learnt again (our V's hit on their squad mate) took them into combat,
  where a ranged NPC backs off from a melee attacker. [2.5-verified] the
  sequence; the cause [inferred]
- **Fix** (`TandemProxies.Pacify`, `TandemNpcs.KeepController`): the
  target tracker cleared and switched off, vanilla's own pair for an
  aggressive crowd NPC it quiets (`NPCPuppet.UnregisterAggressiveNPC`,
  `final.reds (2.50)` 110770; `Wake` switches it on); and ours back on any
  ready, standing, unseated proxy outside a workspot whose idle controller
  runs again (the idle hook's request, as for a player's puppet:
  `npcs::ControllerBack`, every 0.5 s at most). [2.5-untested]

### 13.219 A guest's block met a knife from a proxy its own behaviour had walked off; vanilla's defence reads the attacker's facing (2026-12-05, the pair-blade-deflect logs of ebf4ce61 on instance a and the 2.50 scripts and exe read, not run)

Source: `.cache/scenarios/pair-blade-deflect-234255-on-a` (`partner.log`,
`game.log`, `pilot-partner-tap.log`), `final.reds (2.50)`, the exe at
`AttachController` (`0x14022ED40`, `0x14022EDC4`).

- **The guest's defence is vanilla's, and reads the attacker.** A
  forwarded hit queued on our V runs `PreProcess` → `ModifyHitData` →
  `DamageManager.ModifyHitData` → `ProcessDefensiveState` (`:178173`). A
  melee hit is parried (`IsDeflecting`, any type but quick melee) or
  blocked (`IsBlocking` with an `Attack_Melee_Record` that cannot skip a
  block) only when `IsValidDirectionToDefendMeleeAttack` (`:178131`),
  given the instigator's forward and the target's, holds: more than 135 degrees
  between them (`player.melee.meleeMaxDefendAngle`, 45). Otherwise it
  falls to the ranged branch and is a hit. The instigator is the NPC's
  proxy. A tap of block is the deflect state (`MeleeDeflectEvents`,
  `IsDeflecting` for `duration` 0.4 s), a held one the block state
  (`MeleeBlockEvents`, `IsBlocking`). [2.5-static]
- **The proxy was elsewhere.** Knife hooligan npc 291 hit the puppet 24
  times on the host; each hit landed on the guest's V (82.43 physical,
  `NPCAttacks.StrongAttack`, type 12), none blocked or parried, while the
  pilot tapped block every 0.7 s for 12.7 s. Its proxy (puppet 65827)
  lost our controller 0.5 s after the first blow (`controller detached`,
  23:43:40.675), was `7.08 m from its owner's NPC: put back` (51.244) and
  `6.54 m` (56.243), each time detached again 30 to 70 ms later; the
  others' proxies the same (290 12.57 m, 292 up to 8.40 m). The proxies
  ran their own combat meanwhile: their own hits on our V (type 9) and on
  the host's puppet (type 12, dropped). So the swing the guest blocked
  against came from a body metres off, facing its own target, and the
  direction test refused every one. [2.5-verified] the displacement; the
  refused direction [inferred]
- **Fix** (§13.211 only brought ours back once the idle controller ran):
  the plugin hooks `AttachController` and, while our controller holds a
  standing, unmounted proxy outside a workspot (`npcs::KeepsController`,
  `TandemNpcs.HoldBody`) that nothing holds, seats or carries (the
  plugin's placement), refuses a controller of the game's of no priority
  (its `+0xC` dword 0, which ours, at 0, could never refuse by the
  engine's rule) before the engine runs: the engine's own refusal of a
  lower priority (`0x14022EDC4` stores nothing; the caller keeps its
  controller). One with a priority still takes the slot, and a hold
  (`HoldPuppet`: a workspot, a seat, a grapple) comes before what places
  the body. Each of the first 20 is logged with the game's controller
  type and priority (debug); so is each melee hit as it lands on the
  guest's V (`npcs: npc N's melee hit lands on our V`, with its block,
  parry and facing). That the behaviour's moves carry no
  priority is [inferred]: put back, ours took the slot from them
  (51.244). [2.5-untested]

### 13.225 The host's copy of a guest's V lost our controller to an NPC's knife and never got it back: the proxy faced the copy, not the V (2026-12-06, the pair-blade-deflect logs of 27768759 on instance a, not run)

Source: `.cache/scenarios/pair-blade-deflect-020820-on-a` (`game.log`,
`partner.log`, `pilot-partner-tap.log`).

- **With §13.219's fix the proxy stayed on its owner's NPC** (`puppet
66270: … 0.00 m from target`, every 5 s), and the host's knife hooligan
  734 faced the guest's puppet at each blow (`threats: … starts at puppet
… 1.0 m off, 0.0 degrees off its facing`, 19 blows). Yet on the guest
  the proxy was 1.0, 0.1, 1.7, 2.7, then 4.3 to 7.7 m from our V, and
  its facing 153, 155, 65, 34, then 8 to 39 degrees from our V's
  (defended above 135): from the third blow on, none could be blocked or
  parried, though 13 of 25 landed with our V parrying (`parrying 1`) or
  blocking. [2.5-verified]
- **The host's copy of the guest's V was elsewhere.** Its controller was
  detached 230 ms after the first blow (`puppet 6: controller detached`,
  02:12:15.101) and never came back in the 27 s that followed (no health
  line of puppet 6 after 02:12:10; no idle-controller request): the
  game's controller that took the slot was not the idle one, and each
  StrongAttack moved the body, the NPC following it, away from where the
  guest's V stood (-908.0, 1879.5); the proxy, on the NPC, went with it.
  Which controller took it is [inferred] (a hit reaction's or the
  puppet's behaviour's, as §13.211's proxies). [2.5-verified] the
  detach and the drift
- **Fix** (`puppets::KeepsBody`, `TandemPuppetDriving.KeepBody`): a
  remote V's puppet's body is kept by our controller as a proxy's is
  (§13.219: the `AttachController` hook refuses a controller of the
  game's of no priority, and lets it in while seated, riding or held),
  while ours is on it and it is not mounted, in a workspot or busy in an
  activity. The first 20 refused are logged with the controller's type
  and priority (debug). [2.5-untested]

### 13.411 The NPCs' paths go around V by its influence obstacle; the copy's template has none; V's first-person body is only the player's own template (2026-12-20, the 2.51 archives read with `tools/archive/rdar.py`, the RTTI dump of 2.51, final.reds 2.51; not run)

- **V on the influence map.** `player_wa_fpp.ent` (V's own template) holds
  a `gameinfluenceObstacleComponent` named `influenceObstacle` with its
  `gameinfluenceObstacleAgent` (RTTI: `boundingBoxType`,
  `customBoundingBox`, `obstacleAgent` {`useMeshes`, `radius`},
  `isEnabled`; script class `InfluenceObstacleComponent`, final.reds
  2.51:288947) beside a `gameinfluenceBumpComponent`. Vehicles carry one
  too (the Excalibur's, the Hella's templates). The influence system is
  what the NPCs' movement reads for obstacles and reservations
  (`InfluenceComponent.IsLineEmpty`, `IsPositionEmpty`,
  `SetReservationRadius`, :154689). [2.51-offline] for the templates;
  [inferred] that an NPC's path steers around an obstacle agent.
- **The copy has none.** `player_wa_tpp_cutscene.ent` (the puppets'
  template, `tweaks/tandem/puppet.tweak`) holds an `InfluenceComponent`
  and a `BumpComponent` (`autoPlayBumpAnimation`, crowd bumps) but no
  obstacle component: on the host's game an NPC walking a path (a scene's,
  a quest's move command) does not know a guest's V is there.
  [2.51-offline]
- **Not the repelling component**: `entDynamicActorRepellingComponent`
  (on V's and the vehicles' templates) is a wind shape (`entRepellingType`
  Debris, BigObjects, WindImpulse, WaterImpulse; `bendIntensity`): foliage
  and debris, not actors. [2.51-offline]
- **No first-person body but the player's.** `player_wa_fpp.ent`, the only
  template with V's first-person skeleton, is the player entity itself:
  `PlayerPuppetPS`, `gameFPPCameraComponent`,
  `gamePlayerCommandConsumerComponent`, `entSoundListenerComponent`,
  `gamePlayerTierComponent`, `gameInventory`, the player's phone, garage
  and interactions, the customization controllers. Its arms and clothes
  are components of that entity dressed by them (appearance.md, worn
  clothes). Spawning it again is a second player entity; tandem ships no
  archive (`docs/architecture/release.md`) to carry a rig template of its
  own; the pose stream sends the `shadow_*` bones (animation.md §13.3b),
  the body without the first-person camera pull. No first-person rig can
  be put on the watch camera. [2.51-offline]
- Used: `Body.reds` `MakeObstacle` (each body given a clone of our V's
  `influenceObstacle` while it is built), `PuppetDriving.reds`
  `DriveObstacle` (core `puppets::ObstacleOn`), the test command
  `npc walkpast` (`PathTest.reds`), scenario `npc-path-puppet`;
  scripted-moments.md, gaps 1, 2 and 4.

### 13.641 The move component's lock: around a controller's Attach and Detach, not around its send (2026-12-27, the 2.51 exe read; not run)

- `move::Component` +0x128 is a reader/writer lock of one byte
  (`0x14379b980` takes it alone, `0x14379b840` with others).
  `AttachController` (`0x142239AE0`) and the removal of a controller
  (`0x14251EA90`) hold it alone while they call the old one's Detach and the
  new one's Attach: two threads never run those at once on one body, and
  only the first finds our controller in the slot. [2.51-static]
- The update (`0x142239CB0`, `0x142239E90`) takes it with others for slots 2
  to 6, then calls slot 8 (`SendAnimationParameters`, `0x14223A881`) with no
  lock. It runs in the puppets' update (`PuppetUpdaterSystem/UpdateFirstPhase`)
  and the vehicles' (`VehicleSystem_BeginUpdate`'s job): never beside our
  script tick (re.md §13.229), so never beside our own attach; beside an
  attach of the game's in the same stage (a behaviour's, a workspot's):
  nothing found that forbids it. The game's own controllers would meet it
  the same way. [2.51-static]
- The driver's Send (`0x142559EC0`) reads the locomotion handle many times
  and copies it with a plain increment; its Detach (`0x142559E30`) takes the
  handle out and zeroes it in between: met, a null read or one count too
  many. Ours gives each call a binding of its own, taken under a lock held
  for the copy or the swap only (`tandem/guarded.hpp`, `engine/animation.cpp`).
  [2.51-static] that it could; never seen
- Our controllers are never deleted (`AttachController` in `hooks.cpp` hands
  each to the engine, which only detaches it): the hook's read of the slot
  before the lock finds ours alive. [2.51-static]
