# Animation

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 4. Animation

- **AnimationDriver** = an engine struct NCO calls through three hashes: `Attach(Entity*)`
  **2624656810**, `Detach()` **2385973466**, `SendParameters(AnimationData&)` **2132808949**; plus
  `AnimationControllerComponent::GetAnimLength(CName)` **3750304414**
  (`Game/Animation/AnimationDriver.cpp`). Struct members: `Handle<anim::AnimFeature_Locomotion>`,
  `Handle<anim::AnimFeature_CrowdLocomotion>`, `WeakHandle<AnimationControllerComponent>`
  (`AnimationDriver.h:20-22`). Engine struct size **0x30** on 2.5 (`e3c5e455`). Hashes present in
  2.50, used on 2.5 via the MultiMovementController path (test.85+). [2.5-verified via the default path]
- `AnimationData` (passed to SendParameters / the idle controller): `{CName controller; bool debug;
Locomotion_Style style; MotionTableAction action; float path, slope, delta; bool stairs; float ground,
time, footScale(=1), startAngle; bool unk; float speed}` (`AnimationData.h`) — field order is the ABI;
  engine size **0x3C** on 2.5 (`e3c5e455`). `speed` is the graph's blend parameter — it was never
  written at first (`0d3a747e`). A missing clip stalls the motion pipeline (frozen puppet) → degrade to
  idle-glide; jog band falls back to `sprint_0` if no `jog_0` (`feb1e504`, `b4bfc201`).
- Enums: `Locomotion_Style {Idle, Rotation, Walk, Jog, Sprint, Any}`; `MotionTableAction`
  (None 0, Start 1, Stop 2, Move 3, TurnInPlace 4 … CrowdDirectionalStartFast 47); `Locomotion_AnimType`
  clip ids (idle_stand 1, walk_0 7, jog_0 10, sprint_0 13 …) (`Game/Animation/Base.h`).
- State machine (Spawning→Idling/Walking/Jogging/Sprinting): Walking sends `action=MTA_Move,
style=LS_Walk, time=fmod(t, len(walk_0)), speed`; if the clip length is 0 it degrades to idle
  (`States/Walking.cpp`). Band thresholds **walk 1.2, jog 4.0, sprint 6.5 m/s** (real speeds: walk
  ~1.8, jog ~5.5, sprint 7.5+; old walk threshold 3.0 made walkers glide) (`States/Base.h:24-29`).
- `AnimationControllerComponent::ApplyFeature(CName, Handle<AnimFeature>)` hash **316482401** declared
  but unused (`MultiMovementController.cpp:11`). [unverified]
- `PuppetDriver` (mod-owned, ticked on main thread, re-binds when the weak component handle expires —
  mounts rebuild components; rate-limited 1/s) is the transform-only path; idle controller then gets no
  vanilla writes for driver puppets on 2.31 (`PuppetDriver.h:10-19`). Off 2.31 driver puppets must still
  run the vanilla idle, or they have no idle pose (test.80: invisible body) (`InterpolationSystem.cpp:1329-1338`).
- AI-steered bodies (fallback) get the engine's own locomotion; a jump cannot be reproduced (AI walk
  can't jump) → steer to ground height.

### 13.2 Animation: from an entity to its pose

All offsets measured on the local V and checked on every live
`entAnimatedComponent` (≈760 at the time, ≈357 of them root components).

- **`entAnimatedComponent` unmapped fields** (RTTI size 0x2B0, instance
  vtable `0x1430320F8`): +0x168 the `worldAnimationSystem`, +0x170 the
  `workWorkspotSystem` (the two "global objects" of pose-streaming.md),
  **+0x178 the entity's animated object** (null on non-root components:
  deformations, face rig, shadow…), +0x250/+0x258 a weak handle to itself,
  **+0x270 its graph instance**, +0x288 `controlBinding`. [2.5-verified]
- **Graph instance** (`GI = [component+0x270]`, one per animated component,
  ≥ 0x25C8 bytes): +0x20 the `animAnimGraph`, +0x28 the instance data (third
  argument of a node's sample function), +0x40 the `animRig`, +0x2510 root
  motion of the last sample (48-byte transform), +0x2540 / +0x2544 update /
  sample counters (≈ frames). `[GI+0x40]` is the component's rig on 757 of
  758 components, `[GI+0x20]` its graph likewise. [2.5-verified]
- **Animated object** (`obj = [root component+0x178]`, one per entity, stable
  while the entity lives; no vtable): +0x00 a 32-bit id (-1 = unusable),
  **+0x08 the merged skeleton**, **+0x18 the pose**, +0x60 the root
  component's graph instance (equal to `[component+0x270]` on 356 of 356).
  Without +0x178 the engine finds it through the animation system:
  `0x140286A3C(system, component)` (hash 1353065690). [2.5-verified]
- **Merged skeleton** (`[obj+0x08]`): the root rig's bones first, then the
  bones of every other animated component of the entity (deformations, face
  rig, shadow, dangles). +0x00 reference transforms (count at +0x08), +0x10
  parent indices (int16), +0x20 bone names (CName), +0x40/+0x50 float track
  defaults and names (count at +0x48), +0x60 a signature that changes when
  the skeleton is rebuilt (appearance or equipment change: 677 → 619
  transforms on V during the session, new skeleton and pose objects, same
  animated object). Lists for V and for NPCs on V's two body rigs:
  `data/skeletons-2.50.txt`. [2.5-verified]
- **Pose** (`[obj+0x18]`): +0x00 → transforms, 48 bytes each (translation,
  rotation quaternion, scale: 3 × 4 floats), one per skeleton entry, count at
  +0x08; +0x18 → float tracks (count at +0x20); +0x28 / +0x38 extra named
  tracks and transforms (64-byte entries, name first). The arrays keep their
  address from frame to frame and are rewritten in place. They hold
  **model space** except for a short window each frame (≈3 % of 700
  samples): the graph's local-space result is copied in, then converted in
  place, parents first. Hips of a standing male V: z = 0.95–0.98 m.
  [2.5-verified]
- **Reading one bone** as the engine does: `0x14032AA4C(component, boneRef,
out WorldTransform)` (hash 3930267764; `boneRef` = index, name, skeleton
  signature: re-resolved by name when the signature differs) →
  `0x14032B1E8(obj, boneRef, out)` (hash 444473555), which is
  `pose.transforms[boneRef.index]`. Slots use it. [2.5-static]
- **V's own entity** has four animated components (`root` on rig
  7304775167351189356 with 152 bones, `deformations`, `shadow`,
  `face_rig`) and one animated object of 619 transforms. Its skeleton has
  `shadow_Hips … shadow_WeaponRight` (indices 236–261), a 26-bone copy of
  the body that follows the main bones. [2.5-verified]

### 13.3 Animation: where a frame's pose is produced

From the code (decompiled), consistent with the live counters and buffers:

1. `0x1401B25DC(GI, params)` (hash 4286257933) runs once per graph instance
   and frame, on a job thread: it updates the graph
   (`0x1403A9D90(graph, ctx)`), samples it (`0x1403A98D0(graph, ctx)` →
   `0x1403A9C80` → the root node's virtual at vtable +0x128), stores the root
   motion at GI+0x2510, then commits. `params[7]` (+0x38) is the entity's
   pose (13.2), `params[6]` (+0x30) the bone mapping from this component's
   rig to the merged skeleton. [2.5-static]
2. **The commit: `0x1401B3C08(GI, params, pose, lod)`** (hash 2074943978,
   hooked and written to by tandem in game 2026-11-18: **[2.5-verified]**;
   also called from `0x1401B5AF4` and `0x142430540`). It copies
   `[pose+0x30][src]` into the entity's pose at `[dst]` for each (src, dst)
   pair of the mapping, and the float tracks from `[pose+0x38]`. `pose` is
   the graph's output: bone count at +0x00, extra transform and track counts
   at +0x08 / +0x0C, **a pointer to the transforms at +0x30** (local space,
   in the rig's bone order, 48 bytes each), a pointer to the float tracks at
   +0x38. [2.5-verified: count 71 for a body rig, LeftHand 0.275 m from its
   parent = the reference forearm]
3. The entity's pose is then converted to model space in place (seen live,
   13.2); the function was not looked for.

**What this gives tandem** (pose streaming): one hook on the commit sees
every character's final local-space pose with its identity:
`GI == [component+0x270]`. Read V's pose there (copy `pose` when GI is the
local V's root component's); write a puppet's there (overwrite the
transforms before calling the original). No need to tell characters apart
by bone count, as the CTO mod does at the output node.

- **Node sample function**: `animAnimNode_Output` (instance vtable
  `0x1430C1160`) has it at vtable **+0x128** (`0x1403AACCC`), as CTO found:
  `Sample(node, ctx, instanceData, out)`. `out[0]` is the pose, `out[1]` a
  root-motion transform. `ctx` is a **per-call struct on the stack** (bone
  counts by LOD first, a "reference pose only" byte at +0x34, a pointer to
  the rig at +0x40): it does not identify the entity; `instanceData` does
  (`== [GI+0x28]`). With no input the node writes the rig's reference pose
  (`0x1403B1D5C(pose, rig)`). 255 node classes share the slot.
  [2.5-static; the +0x30 pointer contradicts "bones at +0x30" in
  pose-streaming.md's fourth pass: check which when the hook runs]

### 13.3b The whole per-entity animation job (second pass, 2026-11-18)

- **`0x1401B3E00(obj, entityParams)`** (hash 2251364700, hooked by tandem in
  game 2026-11-18: [2.5-verified]; the pose is complete model space when it
  returns) is the job for one entity: `obj` is the animated object of 13.2 (`[root component+0x178]`).
  It walks the entity's graph instances, a linked list from `[obj+0x60]`
  through `[GI+0x08]` (parent instance at `[GI+0x10]`), builds each one's
  parameters (skeleton at +0x28, bone mapping at +0x30 =
  `[skeleton+0x68] + index * 0x80`, pose at +0x38) and calls
  **`0x1401B5AF4(GI, params)`** (hash 1991448876), which runs
  `0x1401B25DC` (update, sample, commit). When its loop ends it calls
  **`0x140582B3C(pose, skeleton)`** (hash 1343032985): the local → model
  space conversion, in place, parents first (the short local-space window
  seen live in 13.2). [2.5-static]
- So three hook points, by need: the commit (local space, per graph
  instance, before conversion); **after `0x1401B3E00` returns** (the
  entity's complete model-space pose, identity = `obj`, nothing half
  written: the simplest place to _read_ V's pose and a candidate to _write_
  a puppet's, if nothing reads the pose in between); the conversion itself.
  [2.5-static]
- **`GI+0x25C8` (byte)**: when set, `0x1401B5AF4` does not run the graph: it
  commits the rig's reference pose (`0x142741E44(pose, rig)`). A way to
  silence a puppet's own graph while its pose is driven from outside; who
  sets it was not looked for. Other fields: `GI+0x25CA` (int16) the bone of
  the merged skeleton this instance hangs from (-1: none), `GI+0x25B1` a
  "skipped, needs re-init" flag, `GI+0x2490 / +0x24C0 / +0x24F0` transforms
  copied from the parameters each tick. [2.5-static]
- **V's first-person body is a complete body.** Model-space read of the
  local V standing (z up, metres): Hips 0.95, Spine3 1.33, Head 1.64,
  hands 0.96, knees 0.52, feet 0.09. The `shadow_*` copies equal the main
  bones for limbs and differ by ≈5 cm in the spine, neck, head and
  shoulders (the first-person camera pull): for other players, take
  `shadow_*` where it exists, the main bone elsewhere. [2.5-verified]
- A component's world transform (+0xE0) stores its position as three
  32-bit fixed-point numbers, 1/131072 m (`WorldPosition`), then the
  rotation quaternion at +0xF0. [2.5-verified]

### 13.284 The remote player's body on 2.51: every function and layout of §3, §4, §13.2–13.3b found again (2026-12-09, the 2.51 exe read and a vanilla 2.51 game at the main menu)

None of these hashes is a jump stub on 2.51; each still names the function
it named on 2.50, with the same arguments. [2.51-offline]

- **Movement** (puppets.md §3, §13.211): `AttachController` 4018412273 at
  `0x142239AE0` inlines its slot store (2.50: `0x14022EDC4`): slot
  `move+0xA8`, the priority rule on `+0xC`, the lock byte `move+0x128`, the
  outgoing controller's +0x88 then +0x10/+0x18/+0x20 cleared, the incoming
  one's +0x10 set, +0x80 called, +0x20 = 1, +0x78 with `move+0x270`. Idle
  `SetAnimation` 2268141838 (`0x14255BFC0`, same code) is the last of the
  idle controller's 19 slots (vtable `0x14480FA78`; +0x78 is guards.cpp's
  1165500739, as on 2.50). [2.51-offline]
- `entIPlacedComponent.worldTransform` has no RTTI description on 2.51; the
  field is still at +0xE0 (position, fixed point) and +0xF0 (rotation):
  `GetLocalToWorld` (`0x141810CE0`) and `entEntity.GetWorldPosition`
  (`0x1417AFC40`, through `transformComponent` +0xB0) read them there.
  `localTransform` +0xC0 and `parentTransform` +0x90 keep theirs; every
  other class size and property `CheckMovement` reads is unchanged.
  [2.51-offline]
- **Animation driver** (§4): Attach 2624656810 `0x142559C00`, Detach
  2385973466 `0x142559E30`, Send 2132808949 `0x142559EC0` (copies
  `AnimationData` +0x0C…+0x38 to the same locomotion feature fields, then
  calls `ApplyFeature`), `GetAnimLength` 3750304414 `0x1418B00A0`
  (CName by value). Driver: handles +0x00, +0x10, weak handle +0x20.
  `ApplyFeature` 316482401 `0x1418AEF80` copies the handle it is given; its
  caller releases its own after the call (as on 2.50). [2.51-offline]
- **Pose stream** (§13.3, §13.3b): the entity job 2251364700 `0x1438A6360`
  (`obj`, params; parameters +0x28 skeleton, +0x30 bone mapping, +0x38
  pose; graph instances from `obj+0x60` through +0x08, each run by
  `0x1438A93E0`; local → model space `0x1438B5130`) and the commit
  2074943978 `0x1438AC3B0` (GI, params, sampled, lod; sampled +0x30
  transforms, +0x38 float tracks; GI +0x40 the rig). [2.51-offline]
- Read live on 2.51 (23 animated components, 3 roots, at the main menu):
  component +0x178 the animated object on root components only, +0x270 the
  graph instance on all; `[GI+0x40]` the component's rig (an `animRig`,
  equal to the resource behind the token at +0x140, +0x28); `obj+0x60` the
  root's graph instance; skeleton (`obj+0x08`) +0x08 count = names' count
  (+0x20) = pose count (`obj+0x18`, +0x0C), +0x60 a signature; the bone
  reader 3930267764 (`0x14183B050`) re-resolves by +0x60 and +0x20 as on
  2.50. [2.51-offline: live layout, no loaded world]
- **Pose hook**: `animAnimNode_Output` 0x60 bytes, its sample function at
  vtable `0x1444D2048` +0x128 (`0x140715910`), same arguments. [2.51-offline]
- **Looks** (appearance.md §5): the customization state's vtable
  `0x14494EEF0` holds 4921241, 3766105236, 56573295, 110771572 at +0x120,
  +0x190, +0x1A0, +0x1B0 (`0x1430D0AC0`, `0x1430D1030`, `0x1430D11F0`,
  `0x1430D13B0`), the getters' arguments and 0x28-byte source entries
  unchanged; their new offsets +0x78…+0x88 are stack slots. The schedule
  386815609 (`0x14176E470`): same six arguments, the callback an MSVC
  `std::function` (impl +0x38, copy slot 0, destroy +0x20). [2.51-offline]
- **Body slots** (stealth.md §13.46): `entSlotComponent` vtable
  `0x14468CA50`: +0x28 `0x141732040` builds the name index at +0x150
  (`0x140419350`: hash = name's high ^ low 32 bits, 0x18-byte nodes, stride
  +0x1C); +0x180 `0x141730D10` → `0x141731850` sizes the 0x28-byte bindings
  at +0x140 to `slots` (+0x120, size +0x12C). [2.51-offline]
- **Pose data, third-person mark**: every RTTI class, size and property
  they read is unchanged (`gamePuppetPS` 0x78, +0x71, +0x74; the workspot
  and scene properties of `poses.cpp`). The byte `gamePuppetPS+0x72` is not
  RTTI; it is the game's third-person flag, `GamePuppetPS.GetTpp()`, whose
  native reads it on both (2.50 `0x142A1BBAC`, 2.51 `0x141B94E10`); the
  class's constructor (2.51 `0x141B94E20`) clears +0x68…+0x76 as on 2.50.
  No script calls GetTpp; the native code that reads the flag to pick
  clothes was not found on either version (the item factory's
  `itemsFactoryAppearanceSuffix.Camera` resolver is the likely one).
  `MarkThirdPerson` asks GetTpp after its first write. [2.51-offline]

### 13.454 A seated puppet's own graph puts its WeaponRight bone 0.42 m off its hand; V's shadow arms rest on the door in a seat's combat (2026-12-23, game 2.50, `puppet hands 2` on rc-041b 6afe17098 + gun-probe ddff735df, gunprobe 70 on instances a and c)

- **The bone, not the slot.** Rook's puppet as a passenger in mode 2,
  four readings while it leaned out and fired: the `WeaponRight` slot
  0.42 m from the `RightHand` slot each time, the offset turning with
  the streamed hand ((-0.20, -0.12, +0.35) to (-0.14, -0.18, +0.35)
  right, forward, up), the item's root on its slot (0 m), its muzzle
  0.18 m from the root. A fixed length turning with the hand is the
  child bone's local translation, which the pose stream leaves to the
  puppet's own graph (it writes rotations and the hips only). On foot,
  pistol: 0.08 m. [2.5-verified]
- **V's shadow arms do not aim from a seat.** The streamed hands, from
  V's `shadow_*` bones, sat at 0.88 m up, 0.5 m right, 0.28 m forward of
  the puppet's feet (resting on the door's edge) while V aimed and fired
  through its first-person arms; on foot at 1.43 m (aim height). The
  first-person arms (V's own `RightArm` … `WeaponRight`) hold and aim
  the gun. [2.5-verified]
- **The weapon's graph is told of the seat** (`WeaponObject.SendWeaponOwnerVehicleData`
  at attach and detach: `isOwnerMountedToVehicle`, `isOwnerDriver`); the
  muzzle 0.18 m from the root says it does not move the mesh off the root
  in that state. [2.5-verified]
- Used: `posestream.cpp` (a seated puppet's weapon bones at the rig's rest
  grip; the sender's arms from V's own bones while it aims from a seat,
  `pose::AimArms`); vehicle-combat.md, "Hands".

### 13.471 Rigs and clips read from the archives; the game's seat clips park the weapon bone off the hand (2026-12-24, 2.51 files; `tools/archive/anims.py`)

- **A rig** (`animRig`) keeps after its properties its parents (int16 a bone)
  and its reference pose (local, 48 bytes a bone). The third-person body:
  `base\characters\base_entities\man_base\man_base.rig` and `woman_base`, 71
  bones; V's own: `base\characters\entities\player\player_man_skeleton.rig`, 152. `WeaponRight` rests 0.099 m from `RightHand` on both men's.
  The two bodies at rest: `data/body-rest-2.51.tsv`. [2.51-offline]
- **A clip** (`animAnimationBufferCompressed`): keys of 10 bytes (time,
  bone and channel, three u16), of 16 (the same, floats), constants of 16,
  track keys of 8; a rotation is `(v sqrt(2 - v.v), 1 - v.v)`, its w's sign
  in the bone's top bit. Not read: `animAnimationBufferSimd`; additive
  clips are named, not applied. [2.51-offline]
- **The weapon bone in a seat.** The body rig's own clips key it: passenger
  `idle` 0.421 m from the hand, constant ((0.13, 0.37, 0.17),
  `ma_sport1_passenger_r`, the woman's the same), 0.236 m
  (`ma_standard25_passenger_r`), 0.152 m (`…_passenger_l`); driver `idle`
  0.414 m, `aim_loop` 0.86 to 1.06 m. V's own seat clips
  (`pma_…`): 0.10 to 0.12 m in every idle. §13.454's 0.42 m is likely the
  first; no log names the clip that puppet played. [2.51-offline]
- Used: `pose::WriteOnto` puts a seated puppet's weapon bones back at rest;
  `tests/pose_body_test.cpp`.
