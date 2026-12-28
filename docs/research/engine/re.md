# Reverse engineering the running game: RTTI, slots, crashes, script calls

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 13. Reverse engineering of the running game (2026-11-17, game 2.50, read-only)

Measured with `tools/re/` (see `tools/re/README.md`): the live process read
through `/proc/PID/mem` on the game machine (nothing written, nothing
paused), the exe disassembled with capstone and decompiled with Ghidra.
Tags here: [2.5-verified] = read from the live process and consistent over
every object checked; [2.5-static] = read from the exe's code, not yet
exercised by a hook of ours: confirm in game before relying on it.

The image loads at its preferred base `0x140000000` (Proton, no relocation):
addresses below are the exe's own. Every function has an address-library
hash (`tools/re/addr.py`): use the hash, never the address, in the plugin.

### 13.1 RTTI, as the game holds it

- `CRTTISystem` singleton `0x144763320`; name pool `0x144334B80` (entry
  pointers at +0x08, count at +0x14; entry: hash, next, length byte, text at
  +0x14; 580 240 names); native handler table `0x143B7BD30`
  (`handlers[regIndex]`, `regIndex` at +0xF8 of a class function, +0xF0 of a
  global one). [2.5-verified]
- 16 329 classes, 1 606 enums, 4 898 global functions, 13 727 native class
  functions with a handler. Dump: `tools/re/rtti_dump.py` →
  `.cache/re/rtti.json`; query: `tools/re/rtti.py`. Kept in the repository:
  `data/rtti-vtables-2.50.tsv` (7 053 classes with their **instance
  vtable**) and `data/rtti-natives-2.50.tsv` (native function → handler
  address). [2.5-verified]
- A type's kind: `IType::GetType` (type vtable slot 0x20) is `mov al, N; ret`.
  An instance vtable is found from slot 0: `ISerializable::GetNativeType` is
  `mov rax, [rip+g]; ret` with `g` a global holding the class. [2.5-verified]
- A native handler `h(context, frame, out, outType)` reads its parameters
  from the script frame, then calls the real function: the real
  `entSlotComponent::GetSlotTransform` is `0x140CA22E4`, behind its handler
  `0x140CA2200`. Handlers are the way into any engine function a script can
  call. [2.5-static]
- An `IScriptable`'s class is the pointer at +0x30 (the script class for
  scripted types: `PlayerPuppet` on an object whose vtable is `gamePuppet`'s);
  +0x08 is its weak reference to itself (a cheap "is this a live object"
  test when scanning for a vtable). [2.5-verified]

### 13.5 NCO's hand-numbered slots, checked against 2.50

Sizes from the live RTTI match the 2.5 SDK: `gameuiCharacterCustomizationSystem`
0x3D8, `moveComponent` 0x2C0, `vehicleBaseObject` 0xBC0 (`vehicleWheeledBaseObject`
0xC10), `gamePuppetPS` 0x78, `entIComponent` 0x90, `gamePlayerManager` 0xE0,
`inkWidget` 0x210, `questQuestsSystem` 0x300. [2.5-verified]

Vtable slots (instance vtables from `data/rtti-vtables-2.50.tsv`, the slot's
function decompiled): [2.5-static]

<!-- prettier-ignore -->
| Slot | Function on 2.50 (hash) | What it does there | Verdict |
| --- | --- | --- | --- |
| `vehicleWheeledBaseObject` +0x328 | `0x1421BBE60` (3954780831) | `(this, out handle)`: resolves a weak handle through its own slot +0x318 | **not** "engine on (bool)": do not call |
| `vehicleBaseObject` +0x280 | `0x1421BBAA0` (1485377386) | `*(this + 0x6B4) = 0` | **not** `ResetWithNewTransform`: do not call |
| `vehicleMoveSystem` +0x1F0 (vt `0x1432803D8`) | `0x142BA87C8` (2599754135) | `(this, EntityID*, bool)`: finds the vehicle's record and sets its field +0x9D4 to 2 (true) / 3 (false) | consistent with `SetSimpleMovement` |
| `gamePlayerManager` +0x200 (vt `0x1430CF520`) | `0x1419543B0` (1062672294) | returns `[this + 0x58]` | consistent with "local player" getter |

By name instead of the first slot: `vehicleBaseObject.TurnEngineOn(on: Bool)`
and `TurnVehicleOn(on: Bool)` are script natives (handlers `0x1414CE088`,
`0x14059A934`), with `IsEngineTurnedOn`, `GetLinearVelocity`,
`ForceBrakesFor`… on the same class (`tools/re/rtti.py class vehicleBaseObject`).

### 13.8 Crashes that look like freezes, and three ways to cause them (2026-11-18)

- **Under Proton a crash freezes the game instead of closing it.** The
  game's own exception handler (the frames at `+0x2f3a523`…`+0x2f3ae6b` on
  top of `ntdll`'s exception dispatch) waits forever: 0% CPU, every thread
  asleep, the screen as it was (or black with the loading spinner). Before
  calling it a deadlock, read the stacks: `tools/game.sh bt` runs the
  game's own Proton `winedbg` inside its pressure-vessel namespaces
  (`nsenter -U -m -t PID`, the game's `WINEPREFIX`, `LD_LIBRARY_PATH`,
  `WINEDLLPATH`), attaches, dumps `bt all`, detaches (the game keeps
  running), and names tandem's frames from `tandem.pdb`. [2.5-verified]
- **Native structs must be at most 8-byte aligned.** The script VM places
  a function's struct locals (the `event` of `for event in
TakeNpcEvents()`) 8-byte aligned and runs the type's constructor there.
  A RedLib struct with a `Red::Vector4` or `Red::Quaternion` field is
  16-byte aligned, clang zeroes it with `movaps`, and that faults. The
  constructor is `ClassDescriptorDefaultImpl<T>::ConstructCls`, called from
  the VM's frame set-up `sub_14027887c`. `TandemNpcEvent` now carries plain
  floats; `tools/check-natives.py` (`task natives:check`, run before every
  deploy) rejects such fields. Vector4 and Quaternion **parameters and
  return values** of native functions are fine. [2.5-verified]
- **A `TweakDBID` local left unset is not None.** `let record:
TweakDBID;` then `SendSeat(record, …)` on foot sent
  `NewPerks.Intelligence_Left_Milestone_2.preventInQueueAgain` (whatever
  the VM's slot held) in every session of 2026-11-18: guests and the mock
  player saw the host "driving" that record, and a puppet whose seat was
  echoed back sat in a phantom car, its controller holding still (the
  `takedowns-host` grabs were all refused as too far). Write
  `let record = TDBID.None();`. [2.5-verified] Which other types the VM
  leaves as they were is not measured: an unset `CName` local read back
  as `None` in the same function (one sample, so possibly luck), and
  struct and class locals are run through their type's constructor at
  frame set-up (above). Whether `Bool`, `Int32`, `Float` and enums are
  cleared is unknown, so `tools/scripts-uninitialized.py` (run by
  `task scripts:check`) treats every value type alike: fundamental
  numbers, `Bool`, `CName`, `TweakDBID`, `EntityID`, `ItemID`, vectors,
  `Quaternion`, `EulerAngles`, `WorldPosition`/`WorldTransform` and enums
  need an initializer or the comment `// assigned on every path`. To
  measure later: a script function reading a bare `Int32` and `Bool`
  right after another left non-zero values in the same frame slots.
  [2.5-untested]
- **An array intrinsic or a struct field on a call's result reads
  something else.** `ArrayContains(system.PuppetPlayers(), p)` was false
  for a player in the list on every police tick (2026-11-21: each remote
  V's level was forgotten on the tick it was learnt), and
  `Labels()[i]` read an empty String (2026-11-20). The VM takes these
  operands by address and a returned value has none. redscript knows it:
  its `INVALID_TEMP_USE` diagnostic
  (`compiler/src/diagnostics/invalid_temp_use.rs`, 0.5.32) refuses
  `ArraySize`, `ArrayContains`, `ArrayCount`, `ArrayFindFirst`,
  `ArrayFindLast`, `ArrayLast`, `ArrayPop` on a temporary, and a struct
  field or an element of one; but the game's scc runs no diagnostic pass
  (`scc/lib/src/lib.rs`: `CompilationUnit::new(…, vec![])`), and the
  vanilla scripts never write either. `tools/scripts-temporaries.py`
  (run by `task scripts:check` and CI) refuses both. The array cases are
  [2.5-verified]; a struct field of a call's result (`GetWorldPosition().X`)
  is refused on redscript's word alone [2.5-untested].
- **A native declared with other types than the DLL's breaks the VM.**
  redscript never sees the DLL: `SendNpcSpawn(…, orientation: Quaternion)`
  against a C++ `float yaw` compiled with 0 errors and stopped the game on
  the first call. `tools/check-natives.py` compares every function and
  struct. [2.5-verified]
- **The clip-length query blocks while the rig's animations stream.**
  `GetAnimLength` (hash 3750304414, `0x1402d4a18`, (animation controller
  component, CName) → seconds) on an NPC spawned a frame earlier never
  returned: it waits on the game thread for the animations to finish
  loading, and they load on that thread. V's rig (our puppets) is loaded
  with V, so asking at once is fine there. For NPC proxies the controller
  asks after 60 animation updates, and the script attaches it 2 s after
  the entity first exists. [2.5-verified] The script native
  `entAnimationControllerComponent.GetAnimationDuration` (`0x1429b6ca8`)
  only reads its CName and calls the same function: no way around the wait
  (read in the 2.50 exe, 2026-11-22). [2.5-verified]
- The first freeze of the day came behind the loading screen, right after
  the NPC sharing's first tick. That was most likely the native type
  mismatch above, not the loading itself. Sharing is now also held until
  the world plays (`m_playing`). [2.5-tested]

### 13.13 Calling a script static function from the plugin (2026-11-18)

A redscript class's **static** functions are neither in the class's
member list (`CClass::funcs`) nor its static list (`staticFuncs`): the
compiler registers them as **global** functions with a qualified, typed
name, e.g. `TandemPause::Frame;GameInstance`. RedLib's `CallStatic` and
`GetFunction(class, name)` therefore never find them; scan
`CRTTISystem::GetGlobalFunctions` for the qualified name (as
`plugin/src/main.cpp` does) and `Red::CallFunction` it. Its game-instance
parameter arrives empty from native code: the script takes the game from
the global `GetGameInstance()` instead. A RED4ext game-state update
(`RED4ext::v1::GameState`, running state) calls it every frame, also
while the world is paused (scripts' delayed callbacks stand still then).
[2.5-verified]
The dispose gate's questions (`plugin/src/wheels_natives.cpp`
`ScriptStatic`) were asked with `Red::CallStatic` until 2026-12-21: each
one failed in game (`dispose: TandemEntities.AskRemoveLeftover could not
be asked`, leftover-cars, 2.51): no gated deletion reached the script. They
look the qualified name up now (`TandemEntities::DeleteNow`, the part
before `;`). [2.5-static]

### 13.98 Two engine crashes on an entity gone: the transform update, the AI workspot's end (2026-11-21)

Source: a study of another co-op mod (NightCoop), facts only (addresses,
hashes, which argument, what its guards test); each re-read here in the
2.50 exe with `tools/re/` (`asm.py`, `xref.py`, `addr.py`). No code of it
was read or copied.

**The transform update of an expired entity.** The job `0x140D408A4`
(hash 469381152, `0xF4` bytes) walks an array of weak entity handles
(`[[rcx] + 0x12500][i]`). For each it zeroes a 16-byte handle at
`[rsp+0x20]` (+0x76: `f3 0f 7f 44 24 20`), locks the weak handle into it
(the strong count at `[refcount]`, a `lock cmpxchg` loop; a null refcount
or a count of 0 skips the copy), then, **whether the lock worked or not**,
calls the per-entity update with the handle's pointer + 0x2E0 (+0xA9:
`48 8b 4c 24 20 48 81 c1 e0 02 00 00 e8` + rel32 → `0x1406107B0`) and
releases the handle. So an entity that expired between the list's
building and the job passes exactly `0x2E0`. The update `0x1406107B0`
(hash 2451640480, `0x1406107B0..0x140610A32`, its only caller the job)
starts `48 8b c4 48 89 58 10 48 89 70 18 55 57 41 56 48 8d 68 98 48 81 ec
50 01 00 00`, and its first use of the argument is the write
`mov byte [rcx+0x39], 1` (`c6 41 39 01`, `0x1406107CA`): a fault at
address `0x319`. Nothing before it has a side effect (the prologue only),
and the caller ignores its return value (`rax` is the last callee's), so
skipping the call for `0x2E0` is the update of an entity that is gone,
not done. The argument's `+8` points at an object holding fixed-point
world coordinates at `+0xE0..+0xE8` and a vector at `+0xF0` (read, scaled
and stored at `+0x10` of the argument). [2.5-static] The other mod saw
the fault under Proton only; the code path is the same on every platform
(timing, or what Windows maps there, may hide it). Tandem's deletions of NPC
proxies (region hand-overs) may make expired handles in that list
likelier.

The guard (`plugin/src/engine/guards.cpp`): only when `ntdll` exports
`wine_get_version`; the 30 bytes of the update's start (prologue and the
faulting write), the job's zeroing and call bytes and its rel32 landing
on the update are checked first, and any difference leaves it off
(`transform guard: … differs from 2.50 (exe+0x…: bytes)`). On, a call
whose first argument is `0x2E0` returns 0 without calling the original;
the first 5 hits and every 1000th are a `transform guard: skipped the
update of an expired entity (N so far)` warning, the total at unload. The
startup line ends `transform guard on` or `off (why)`. [unverified]

**The dismemberment guard** (§13.142's crash; `guards.cpp`, every
platform; built, not run in game). Hooked: `0x14025302C` (hash
2784304484), found through `engine::Find`. Installed at plugin load only
when the function's first 0x20 bytes are 2.50's (prologue, the two reads
of `this`, the faulting `mov rdx, [rdi+0x68]`; none depends on the load
address), else `dismemberment guard: the notification's start differs from
2.50 (exe+0x…: bytes)` and the feature is off. The detour passes through
until the first frame's check has found `gameDismembermentComponent` at
0xB0 bytes (RTTI), then returns without calling the engine when
`[this+0xA8]` is null. On job threads it reads one pointer and adds to an
atomic; the game thread says the count when it changed, at most every 600
frames (`dismemberment guard: N detached notifications skipped`), and the
total at unload. Feature `dismemberment guard`
(`../../architecture/engine-access.md`); `tools/game.sh bt` names the site.

Why skipping is exact, and what else was read for it (exe 2.50, no game
running). [2.5-static]

- The function is void for its caller: `0x1403D1BF8` calls slot +0x198 of
  each component in a loop and reads nothing back. The exe holds its
  address once, in that vtable slot (`0x14314EA00`); no direct call.
- All it does: lock the dismemberment system's data (`[this+0xA8]`, byte
  counter at `[+0x68]`), look the component's entry up by the id at +0x90
  (`0x1402530CC`: index and generation) and set bit `0x20` at entry
  +0x40B. The detach (`0x140252F44`) has already bumped that id's
  generation and put it on the free list: with the pointer kept, the
  lookup would fail and nothing be marked. Null `[this+0xA8]` also means
  "not initialized": slot +0x170 sets it (`entity+0x50 → +0xB8 → +8 →
+0x180`), slot +0x178 zeroes it.
- The detach zeroes +0x98, +0xA0 and +0xA8 only when the byte at
  `0x143C2B514` is 0 (it is set for the engines named
  `serverServerGameEngine`, `HeadlessTestServerEngine`,
  `HeadlessGameEngine`): always, in the game.
- The component's other overridden slots: +0x1B0 (`0x1402A5268`) tests
  +0x98, +0xA0 and +0xA8 before use; +0x180 (attach) reads +0xA8 after
  +0x170 set it. Only +0x198 reads it untested.
- The same notification in other components: of the 234 `entIComponent`
  classes with a vtable in the RTTI dump (212 have none there: not
  looked at), ten functions fill slot +0x198. `entAnimatedComponent`
  (`0x140220D24`) and `AIObjectSelectionComponent` (`0x140937714`) test
  their pointers; the 34 mesh classes (`0x1403D1C74`) and
  `entVisualControllerComponent` set flags and test the handle they ask
  for; `gameCrowdMemberComponent`, `gameinfluenceComponent`,
  `gameinfluenceHeatAgentComponent` and `senseComponent` go through
  `0x1403D0D40`, which acts only while the attached bit (value 2 at
  component +0x88, cleared by a detach) is set; `AICAgent`'s
  (`0x140D659A4`) reads +0xD8, which its own detach still uses after the
  tree's teardown. None but the dismemberment component's reads a field
  its detach zeroed.
- `0x140823F24`, the mask's clear, has 15 direct callers: any of them on
  an entity being detached reaches the same read. The guard covers them
  all; which bit and which caller it was last night does not matter to it.
- Not removed on our side: the stop came from a behaviour tree node of
  the NPC's own AI (frames 15 to 52 are the tree), which scripts cannot
  reach; a proxy's own reaction action (`GetHitReactionProxyAction`,
  `HitReactions.reds`) is another object, and stopping it before a delete
  is not shown to hold or free that bit. [2.5-untested]

**The AI workspot's end with its actor gone.** Two functions of a
0x18-byte listener object (no RTTI class; vtable `0x1430B35B8`, built by
`0x140AB9858`: vtable, then a weak handle to the actor at +8 whose weak
count it raises), slots +0x10 and +0x20, reached only through the
vtable (no direct caller):

- `0x140821360` (hash 3320125101, the spot user's own end): locks
  `[this+8]` (`0x14027C10C`: copy only when the refcount pointer is
  non-null and the strong count non-zero); when the result is non-null,
  `0x1401CB4CC(actor, true)`; releases. `0x1401CB4CC` writes
  `[actor+0x499]` and dereferences `[actor+0x230]`, then
  `[+0xB8] → [+8] → [+0xF8]`, with no null test.
- `0x14082139C` (hash 1948590813, its result to the actor's motion
  planner): the same lock; when non-null, finds a component in
  `[actor+0x230]`'s 16-byte handle array at `+0xA0` (count `+0xAC`;
  `0x14082140C` tests `[actor+0x230]` for null), and when found writes
  `{result, 1}` into what its vtable +0x250 returns.

Both already do nothing for an actor whose strong count is 0. The
crashes the other mod guards (with fault-safe reads of the handle at +8,
its strong count, the pointer and an entity validity test) can then
only be a freed listener (its +8 read after free) or a live actor torn
down far enough that `[actor+0x230]` or the chain behind it is gone.
Neither is a test that can be stated exactly: a fault-safe read only
catches an unmapped page, not freed memory still mapped, and "torn down"
has no flag we know. **No guard for these in tandem**: the two ranges are
named by `tools/game.sh bt` (`known crash site:`) so a freeze there is
recognized; a crash seen there in game is the evidence to design one
from. [2.5-static]

### 13.142 An NPC detached in the middle of an action: its dismemberment component read after its own detach (2026-11-22, game 2.50, exe read)

The guest of a two-game session (instance b; it had ridden in the host's
car, then fought on foot) crashed at 00:09:39: `0xC0000005` at `+0x253048`,
a read of address `0x68`, on a job thread. The commit that followed took it
for the street's bodies (181 asked again in 90 s, §13.141's cause). The
stack (`tools/game.sh bt`, 63 frames; the crash log's first 20 agree) says
it was an NPC.

- **The stack, named**, innermost first. [2.5-static]
  - `0x14025302C` (hash 2784304484): slot +0x198 of
    `gameDismembermentComponent` (vtable `0x14314E868`, in `rax` at the
    fault). It takes `[this+0xA8]`, then locks and reads `[that+0x68]`, with
    no test: `this+0xA8` was null. Slot +0x170 (`0x142B33CF8`) sets that
    field; slot +0x190, the component's detach (`0x140252ED4`), releases what
    it points at (`0x140252F44`, by the id at +0x90) and zeroes +0x98, +0xA0
    and +0xA8. Found, the entry (0x430 bytes, by that id) gets bit `0x20`
    at +0x40B.
  - `0x1403D1BF8` (hash 2569998565), the entity telling its components that
    its mask changed: clears bit `0x20` of `entity+0x15C`, calls slot +0x198
    of every component (16-byte handles at +0xA0, count +0xAC), then its own
    slot +0x170 with the `u16` at +0x158.
  - `0x140823F24` (hash 237772099) `(runtime, entity handle, u16 bits)`:
    clears `bits` in the entity's mask (pending at +0x68: a count in the
    low 4 bits, the mask above, bit 31 "pending"; current at +0x158) under
    the runtime's lock at +0x229F58. While the count at +0x229F5C is 0 the
    change is queued (a 0x38-byte record, `0x14074BE2C`); otherwise, when
    the flag of value 8 at `entity+0x15C` is clear, it is applied in place
    and `0x1403D1BF8` called.
  - `0x140823D7C` (hash 1672482762): the stop of an action object, slot
    +0x28 of two vtables without an RTTI name (`0x1430965C8`,
    `0x143096760`) that lie on either side of
    `gameActionHitReactionState`'s (`0x1430966A8`): it gives its entry back
    (`0x140823E70`) and clears the mask bit of value 8 of its owner. Called by
    `0x1408234A4` (hash 3287092066: state to 5, and the stop when it was 2
    or 3), from `0x141085E34`, from `0x1402346B0` (hash 3694205479), the
    deactivation shared by the AI behaviour tree's action nodes (some fifty
    vtable slots hold it: by the nearest RTTI vtable, those of
    `AIbehaviorActionMountNodeDefinition`, `…UnmountNodeDefinition`,
    `…ActionDieTreeNodeDefinition`, `…DriveChaseTargetTreeNodeDefinition`
    among them).
  - below it some 35 frames of nested tree nodes being deactivated, down to
    `0x1401AC7FC` (hash 3765574005), the tree's teardown, called by
    `0x1405EE548` (hash 1937315105), `AICAgent`'s slot +0x190, through
    `AIHumanComponent`'s (`0x1410E6ACC`, hash 1258428571).
  - `0x140206A14` (hash 2263681375), the entity's detach: state byte +0x156
    to 5, **slot +0x190 of every component from the last to the first**,
    then the entity's +0x168; from the detach job `0x140DBB958` (§13.101's).
- **So**: the engine detached an NPC whose behaviour tree still had an
  action running that held that bit of the entity's mask. The dismemberment
  component, later in the list, was detached first; the AI component's
  detach then stopped the action, the entity told every component of the
  change, and the dismemberment component read the pointer its own detach
  had just zeroed. An order of the engine's own; it needs the runtime's
  count at +0x229F5C to be non-zero at that moment (else the change is
  queued). [2.5-static]
- **What it is not**: not §13.140's site (no stub, no pooling update), not
  a body freed too early (§13.6, §13.101: the entity is alive), not a
  vehicle. Deleting the old body first and backing off, as the street's
  check now does, and the engine's `CancelStub` both leave it as it was.
- **Which NPC, and which action: not known.** In the 3 s before, ten NPC
  proxies had their controller detached (bodies going), one NPC had been
  knocked out by our V 3 s earlier, and the guest was in combat; the vtables
  around the stop are the hit reaction's. A proxy's AI component is
  switched off (`TandemProxies.Pacify`), which may leave an action begun
  before it running for good: inference, to check live (`AICAgent+0x4EE`
  and the tree at +0xE0 of a proxy that was hit). [2.5-untested]
- **What would cover it** (not built): a guard in the plugin, of the kind
  of §13.98's, on `0x14025302C`: return when `[this+0xA8]` is null (the
  component is detached: there is no entry to mark), the function's bytes
  checked at startup. Stated exactly, no side effect skipped. From scripts
  there is no lever: nothing reads whether an action runs, and a proxy
  deleted a few seconds later is only less likely to be in one.

### 13.229 The frame's update: groups and stages one after another; what can run beside our script tick (2026-12-06, the 2.50 exe read; not run)

- **The frame is one job.** `0x1408ECFA4` (a job handler) builds a job
  queue (`job::Builder`), runs tick groups 0 to 3 (`FrameBegin`,
  `Multiplayer_UpdateStateSnapshots`, `EntityUpdateState`, `PreBuckets`:
  `0x1408ED09C`), the `Buckets` group (`0x1408ED21C`), then groups 5 to 12
  (`PostBuckets` … `Multiplayer_CaptureStateSnapshots`). Within a group,
  each registered update is dispatched as a job into that queue
  (`0x1408ED174`, its handler `0x1404BA568`: a `job::Builder` on the job's
  own group, passed to the update as its `JobQueue&`), none waiting for
  another; after the group, the queue's `SyncWait` (`0x14027316C`): the next
  group's jobs wait for every job before it. The `Buckets` group walks the
  buckets in turn (`Vehicle`, `Character`, `AttachedObject`), each through
  its 12 stages (`Entities_PreTick` … `Entities_PostServiceEvents`), the
  updates whose mask holds the bucket dispatched (`0x1408ED324`, handler
  `0x1404BA494`) and a `SyncWait` after each stage. Group and stage indices
  as RED4ext.SDK's `UpdateTickGroup` and `UpdateBucketStage` name them; the
  stage names are the profiler's (`{P}…`, `0x1408ED3D0`). [2.5-static]
- **A job an update dispatches belongs to its update.** The update's queue
  is built on its job's group (RED4ext.SDK's `JobGroup`: a group completes
  when all its queues do), so the stage's wait covers the jobs it started:
  `DamageSystem/ProcessHitEventQueue` dispatches the hit queue's parallel
  job into it (§13.227, `0x142194EF0` then the queue's sync), and
  `ProcessHitEventQueueFinish` (next stage) also makes its own queue wait on
  the handle the system keeps at +0x210 (`0x140E75920`, `0x140272E1C`).
  [2.5-static]
- **Where our script tick runs.** `gameDelaySystem`'s `OnRegisterUpdates`
  (vtable slot +0x108, `0x140DAA470`) registers `[U]/DelaySystem/Tick` in
  group 5, `PostBuckets` (`0x14217A500`, `mov dl, 5`); its update
  (`0x14217A060`) runs the due delays and callbacks in place, on whatever
  worker runs that job (the thread probe saw the tick change thread,
  `testing.md`). So no update of another group, and no bucket stage, runs
  beside it: not the hit queue's pipelines (`Character`, stages 4-5), the
  entities' events (`Entities_ServiceEvents`, `…PostServiceEvents`), the
  AI's updates (`AI/TargetTracking/Update`, stage 9; the behaviour trees),
  `[U]/BlackboardSystem/FireCallbacks` (stage 9), `ScriptableSystems/Tick`
  (stage 4), the puppets' update (`PuppetUpdaterSystem/PreTick`, all
  buckets, `Entities_PreTick`: one `UpdateFirstPhase` job per puppet,
  `0x1401F8470`, then `UpdateSecondPhase` and `UpdateRelease`). The player
  state machines are no registered update of their own (no `[U]` name;
  their definitions split them into `.stateMachineList_prePhysics` and
  `_postPhysics`): read as run from each puppet's update, not traced to the
  call. [2.5-static]
- **What does run beside it**: the other updates of `PostBuckets`, found
  by their registrations (`0x1420B5370`, `0x142142F70` with group 5):
  `DamageSystem/CallbackUpdate` (its queued native listener calls,
  `0x140FC9AE8`; no script listener of ours), `AINavigationSystem/Update`,
  `CombatQueriesSystem/Tick`, `ContainerManager/Tick`,
  `CooldownSystem/Tick`, `FootstepSystem/Tick`,
  `InteractionManager::Tick`, `LightSystem/Tick`, `LootManager/Tick`,
  `ObjectCarrySystem/Tick`, `PersistencySystem/UpdateCache`,
  `PoliciesSystem/Update`, `QuestsContentSystem/Tick`,
  `RuntimeSystemCamera/UpdateComponents`,
  `SmartCoverManager/RegisterCoversToEntities`,
  `TrafficSystemMovement_UpdatePedestrians`, `TransactionSystem/Tick`,
  `Triggers/UpdateTriggers`, `WatchdogSystem/Log/FrameBegin`,
  `WorkspotManager/PostBucketsTick`. A hook reached from one of these (an
  interaction's or a trigger's callback, an inventory listener) may run
  beside the tick; jobs queued outside the frame's queue
  (`DelaySystem/ProcessScriptTasks`, `QueueTask`) too. Not read: whether
  the next frame's job can start before this one's ends (the main loop).
  [2.5-static]
- **What follows.** A job-thread hook's reads of what the tick resizes
  (Presence's arrays, the NPC lookups, the shots' and fights' lists) never
  meet the resize: no snapshot is needed. Two hooks may still run at once
  (two NPCs' behaviour, two hits, two entities' events, a device's event
  beside V's state machine): what a hook changes goes through a
  `TandemStreaming` queue (`Throws.reds`' `TandemThrowNews`,
  `Takedowns.reds`' `TandemTakedownNews`), or is the hook's own. The thread
  probe agrees: hundreds of calls of each per-entity hook over two sessions,
  every one between ticks, none beside one (anya's instance logs,
  2026-12-06). [2.5-static]
- **But streaming's jobs run beside it**: Codeware's `Entity/Extract` and
  `Entity/Assemble` come from the jobs that build an entity, outside the
  frame's queue. In the kept logs `TandemBodies.OnExtract`'s lines stand
  inside a script tick's, of another thread, hundreds of times (the probe
  only counts the hooks of `scripts-threads.known`, so it said none). Such a
  hook reads only what is written once, before it. It also meets the engine
  building another entity: 239 of 268 puppets copied the donor's live
  components (`Clone` reads every handle they hold) while the donor was
  still being built, some 65 ms after its Extract; copies made in the
  donor's own Extract are kept now (`Body.reds`, `Capture`). [2.51-verified]
  that they overlap; that it cost a reference [unverified]

### 13.236 An engine crash in the targeting system's look-at tick, no tandem frame (2026-12-06, instance c on main 1b0f5184, its minidump read offline; the 2.50 exe read)

- **The fault**: an access violation reading `0x0` at `0x14021C480`
  (`mov rax, [r12]`, r12 = 0) on a job thread, 19 s after a solo load
  (`tandem: solo, passive`, no session, no command yet); the instance's
  `ReportQueue` `Cyberpunk2077-20261206-074941-308-416`. [2.5-verified]
- **The stack**, unwound with the exe's `.pdata` (every frame the exe's,
  down to `kernel32`): `0x14021C3E8`+0x98 ← `0x14021BB28`+0xFB ←
  `0x1402F2430`+0x12E ← `0x1402F238C` ← `0x1402DF910` (the job, per
  targeting user: `[[sys+0x478]][i] + 0x30CE0`) ← the job system. The job
  is created by `0x14019BD60` under the static `0x144E2F020` named
  `TargetingSystem::Tick_UsersLookAt`. The scan's other code addresses
  (`0x1403C5…`, near the forced places' read of §13.231) are stale slots,
  not frames. [2.5-verified]
- **What is null**: `0x14021BB28` walks the user's 32 look-at entries
  (0x60 bytes each, the count at +0xC00) and, for one holding an entity,
  calls `0x14021C3E8` with the user's `+0x38` object, whose vtable slot
  `+0x1C0` (an entity by id) it calls unguarded; that object was null.
  [2.5-static]
- **Not tandem's**: no tandem frame and no thread in tandem.dll; the same
  build ran 12 minutes on that instance with sessions, and the next build
  (all of 1b0f5184's changes) passed the same scenario (pair-listen-host)
  on the same instance at 08:03; the only exe patch new in 1b0f5184 (the
  riders thunk, §13.231) answers the engine's own false in solo. One dump
  of 120 on anya's instances has this address. [2.5-verified]

### 13.244 An engine crash as the player takes control of V at a load: the targeting system's player helper not made yet, no tandem frame (2026-12-06, instance c on main b25be38a, two minidumps read offline; the 2.50 exe read)

- **The fault**: an access violation reading `0x58` at `0x140AFA460`
  (`cmp [rdi], rax`, rdi = rcx + 0x58, rcx = 0) on a job thread while a
  save loaded as join, 0.2 s after `[script] system attached`; the
  instance's `ReportQueue` `Cyberpunk2077-20261206-164954-308-392`, and the
  same stack at 10:10 (`…-101010-308-400`). [2.5-verified]
- **The stack**, unwound with the exe's `.pdata`: `0x140AFA434`+0x2C
  (hash 2235769325) ← `0x14091527C`+0x7A (2188581991,
  `gametargetingTargetingSystem` vtable slot `0x1C0`: the player's object
  taken, given `[sys+0x310]` unchecked) ← `0x140915C64`+0x1BE (2338984095,
  the entity's slot `0x1E0`: it gets the targeting system from the game
  instance and calls its `0x1C0`) ← `0x1409144C0`+0x29 (507647710) ←
  the player system's set control `0x140AF8258` (§13.121) ←
  `cp::PlayerSystem::OnPlayerMainObjectSpawned` (`0x140AF807C`) ← CET's
  hook (`cyber_engine_tweaks.asi`+0x1503A1) ← the job system. [2.5-verified]
- **What is null**: the targeting system's `+0x310` handle, made (an
  object of 0x248 bytes) by its `OnWorldAttached` (slot `0x110`,
  `0x14096D2E0`) and released by `OnAfterWorldDetach` (`0x128`). Neither
  `0x1C0` nor `0x1C8` (`0x140AF94A0`, control lost: the setter given an
  empty handle) tests it; the setter `0x140AFA434` has no other caller.
  V's spawn ended before the targeting system's world attach. [2.5-static]
- **Not tandem's**: no tandem frame on any thread (tandem.dll's only
  stack, its stall watchdog asleep, `stall.cpp`); tandem hooks nothing in
  this chain and calls the targeting system only from its tick. 2 of the 33
  exception dumps on anya's instances since 2026-11-21. [2.5-verified]
- **A third** (instance a, main bf7508b1, role join, 2026-12-06 22:57,
  `…-225711-308-424`): the same fault and frames, without CET (not
  installed there: `OnPlayerMainObjectSpawned` called by the job system
  itself, so CET is not a factor); 0.3 s after the run's **first**
  `[script] system attached`, the boot world before the intro screen (a
  good start logs `main menu world: not a game` 2.5 s after it), not a
  save's load. The thread that ran the scripts' `OnAttach` was idle at the
  fault; only tandem's stall watchdog on tandem.dll's stack. Load Begone
  (Nexus 8144, `Checkpoints: bypass`) was loaded in all three.
  [2.5-verified]
- **The targeting guard** (`engine/guards.cpp`, feature `targeting
guard`) hooks `0x1C0` and `0x110` behind their bytes: a control that
  finds `+0x310` null, or the attach running, is kept (a weak handle of the
  entity) and made, by the original `0x1C0`, right after the attach.
  [2.5-static, not seen in game yet]

### 13.253 An engine crash in the loot manager's tick: an item's TweakDB record object overwritten, no tandem frame (2026-12-07, instance c on main 8de9c35f, its minidump read offline; the 2.50 exe read)

- **The fault**: an access violation reading `0xFFFFFFFFFFFFFFFF` at
  `0x1401BF05C` (`call [rax]`, rax = 0x009A49E8FFFFFFFF, the vtable read
  from the record object `0x5827508B0`) on a job thread, 1 s after a
  `test reset` had teleported V from Megabuilding H10 (a scenario's fast
  travel) back to the test field, where NPCs of the scenarios before had
  died holding their guns; the instance's `ReportQueue`
  `Cyberpunk2077-20261207-110156-312-420`. [2.5-verified]
- **The stack**, unwound with the exe's `.pdata` (every frame the exe's,
  down to `kernel32`): `0x1401BF034`+0x28 (hash 2967285867: the handle's
  class check, `GetType` called when `+0x30` is null) ← `GetItemRecord`
  `0x1401BEFB8`+0x32 (3236045910; TweakDB's lookup `0x1403EE50C` found the
  id) ← `0x140B72D0C`+0x20 ← `0x140B72CC0`+0x3A (an entry's record: cached
  at `+0x48`, else its first item's: the entry's `+0` array, `ItemID` at the
  item's `+0x40`) ← `0x140B7278C`+0x50 (entry by index) ← `0x142486A80`
  (a cold part of `0x1404FA588`: the entries at the manager's `+0x190`,
  from the last, each within a range read from flats) ← `0x140EE2F68`+0x8C
  (a timer at `+0x190`+0x90) ← the job system. `0x140EE2F68` is slot 0 of
  the functor vtable `0x143952800`, made by `0x140DAB5C8` (3431538169),
  slot `0x108` of `gameLootManager` (vtable `0x1430CE310`): the
  `LootManager/Tick` that runs beside our script tick (§13.229).
  [2.5-static]
- **What is broken**: the id looked up (TweakDB's lookup's saved argument
  on the stack) is `0x2218BFD6BF`, `Items.Preset_Saratoga_Arasaka_2077`, the
  gun of an NPC the earlier `npc spawn 3` made (its `npc anims` line); its
  record's handle in TweakDB's map is `{0x5827508B0, 0x199BDBB18}`, and the
  object's first 8 bytes are no vtable (`0xFFFFFFFF`, then `0x009A49E8`, a
  value in this session's range of entity ids). TweakDB keeps a strong
  handle to every record, so the object was written over (a stray write,
  or freed by a reference dropped once too often and reused); the dump
  holds only the threads' stacks, so who wrote it cannot be read. [2.5-verified]
- **Not tandem's frames**: no tandem frame on the faulting thread; tandem's
  net thread in `enet_socket_wait`, its stall watchdog asleep (symbolised
  with the build's `.pdb`); the game thread in the exe. Tandem's code takes
  no handle of an item record natively (TweakDB ids only), changes records
  only at TweakXL's load (`AttitudeTweak.reds`, Attitude records), and its
  loot code logged nothing that session. The only dump with this address of
  91 on anya's instances; watch for a second (a write over TweakDB's
  records would crash wherever the record is read next). [2.5-verified]

### 13.313 The crash guards on 2.51 (2026-12-09, capstone of the 2.51 exe 3.0.88.65183 and 2.50's, offline; not run)

- **Transform update** (§13.98): the update 2451640480 (`0x1422E9BF0`)
  first reads its argument at +0x18 (`mov rax,[rcx+8]`: an expired
  entity faults at `0x2E8`), then writes +0x39 at +0x30; its only caller,
  the job 469381152 (`0x1422DA930`), zeroes the handle at +0x66 and calls
  with its pointer + 0x2E0 at +0xB6 whether the lock worked or not.
  [2.51-offline]
- **Dismemberment notify** (§13.142): 2784304484 (`0x14238C450`,
  `gameDismembermentComponent` vtable `0x1447F3DE0` slot +0x198) still
  reads +0xA8, then its +0x68 unchecked (at +0x1C); the class is 0xB0.
  [2.51-offline]
- **Slide controller** (npcs.md §13.154): 2938119384 (`0x142A718D0`) has
  its base inlined (1165500739, `0x142512A50`, the same 0x21 bytes: id
  +0x48 kept at +0x18, false when kept already), then the `gamePuppet`
  cast (2632196524, `0x141E57C60`) at +0x39 into "is the local player"
  (`0x14217DB00`, its +0xC0 read) at +0x41, unchecked. [2.51-offline]
- **Vehicle teleport** (puppets.md §13.198): 2250642713 (`0x1426265D0`)
  calls the setter 2592348558 (`0x14261DF20`) at +0x23 and +0x32; the
  setter reads the state +0x260 at +0x0E, the physics object +0x2D0 at
  +0x40 (checked), its +0x68 at +0x70 (unchecked, then `0x142702110`
  reads its +0x20); `vehicleBaseObject` 0xBC0. [2.51-offline]
- **Targeting control** (§13.244): 2188581991 (`0x141FEB130`) has the
  system's entry and the entity's handle inlined; it reads +0x310 at
  +0xC2 and calls the helper's setter (2235769325, `0x1421A1C30`, its
  +0x58 read first) at +0x15E or +0x186; the world attach 2475498772
  (`0x141FEA7F0`) allocates 0x248, constructs and stores the handle at
  +0x310 (+0x4F). [2.51-offline]
- **Dispose gate** (vehicles.md §13.157): the scene request 3800374702
  (`0x1418E5F50`) takes the lock at +0x1B (`scene+0x229F58`) and tests
  the phase at +0x2A (`+0x229F5C`); `entEntity.Dispose` (`0x1417ACB70`)
  reads the scene as `**(entity+0xB8)`, status +0x156. FindStub has a
  hash, 2978355632 (`0x141C0BB40`, its map inlined; 2.50's
  `0x140219D60`, compared by its offset exe+0x219D60 until 2.51), the stub system's
  slot +0x1D0 (vtable `0x14470DB50`); RemoveEntity 46405381 is a jump
  stub (`0x1427476B0`, the population system's slot +0x1F8) to
  `0x142789100`, which still looks the stub up by 32 bits and reads it
  unchecked. [2.51-offline]

### 13.314 RED4ext.SDK and Codeware on 2.51 (2026-12-11, the 2.51 exe 3.0.88.65183 and 2.50's, Ghidra and capstone, live memory of a 2.51 game with no plugins; not run with them)

- **The SDK's own address table**: 25 of the 131 hashes in RED4ext.SDK's
  `Detail/AddressHashes.hpp` (wopss a34f0ad0 and 0f5eba42, psiberx's fork)
  are not in 2.51's library; the SDK's `UniversalRelocFunc` ends the process
  on one. They are hex constants (`0x333B1404`): a scan that reads them as
  decimal finds 95 "missing". tandem.dll's code holds 11 as `mov ecx,
imm32` (`Handle_DecWeakRef` 42 times, `Memory_Vault_Free` 7,
  `Memory_PoolStorage_OOM` 7, `CStackFrame_dtor` 3, `CClass_sub_80`/`_88`,
  `TweakDB_Get` 2 each, `CClassStaticFunction_ctor`,
  `ISerializable_Unregister`, `JobHandle_dtor`,
  `ResourceToken_CancelUnk38`). Moved: `Handle_DecWeakRef` 0xE6CF17E4
  (`0x14071EF50`, a body shared by ~467 hashes; 2.50's hash was a thunk to
  it), `JobHandle_dtor` 0x5C900795, `JobQueue_SyncWait` 0x8A38109C,
  `CString_ctor_span` 0xD30B0AF4, `CClass_sub_80` 0x4F59184B and `_88`
  0x83DD18F1 (ClassType's vtable slots 0x80/0x88). Inlined everywhere: the
  vault's free (one of three allocators by address range: 0xA525152F,
  0x29601732, 0x2F12131A), the OOM report (0x3EEA17F9), the static and
  global function constructors (168 and 646 sites; vtables 0xD9550C55,
  0xD8D00C4E; index counter 0xF4D5130C), `~ISerializable`'s unregister
  (registry 0x988210D1, byte +0x38 = enabled, lock byte +0 by 0xF1C20CB2,
  erase 0x97774BC7 with (registry+8, out, &unk28); read live: enabled,
  ~2.27M keys), the job join and handle acquisition, `TweakDB_Get`
  (instance 0xBD95158F, creator 0x9BCF0A2E), the request cancel (flags
  0x50E00F6D), load by path (`ResourceRequest(path)`). Patched in
  `plugin/sdk-patches/` and `deps/` (`deps.md`, "Game patch 2.51").
  [2.51-offline]
- **Codeware**: 89 of its 341 hashes are gone, 39 reached by its code; the
  ports (`deps/codeware/patches`, one commit per subsystem with its proof):
  `Entity_RequestComponents` is inlined into Initialize 3490519617 (+0xED)
  and Reassemble 1560690857 (+0xE1); `IComponent_Toggle` at ~123 sites
  (only the script native 1412242314 is left to hook);
  `ScriptValidator_CompareTypeName` into CompareType 4224523662 and
  ValidateProperty 560604283; `InkWidgetLibrary_AsyncSpawnFromExternal` is
  225197914 without its flag; the loader's post-load and finalize
  scheduling are inlined, their jobs' handlers 2749703608 and 3535021644
  hookable; `RuntimeSystemEntity` attach/detach are the scene's
  3800374702 and 3483573384 on `system+0x48`; weather reads inline
  (+0x60's +0x120; state index +0x84 ? +0x88 : +0x90, then 3215794229).
  Layouts Codeware reads (entity, ink, spawning request, weather, quests)
  unchanged. [2.51-offline]
- **Upstream's ports** (2026-12-13; psiberx's betas of 2026-12-10/11 and
  their source, wopss/RED4ext.SDK PR 241 at 9c76d2a3 and PR 246 = psiberx's
  fork 6061e6e6; compared by hash against 2.51's library and by scanning
  the official DLLs for each hash as 4 bytes; nothing run here):
  - The beta DLLs (Codeware 1.22.0, TweakXL 1.13.0, ArchiveXL 1.29.0) hold
    none of the SDK's 25 lost hashes and the ports' ones, though the SDK
    their repositories vendor (f6601048, 6aa69221) still has the 25: built
    against an unpublished SDK, PR 241's table plus psiberx's job hashes.
  - SDK, PR 241 against ours: the same hash wherever both use one
    (`CClass_sub_80`/`_88`, the function vtables and index counter, the
    vault's three frees, the OOM report, the registry 0x988210D1 and its
    erase 0x97774BC7, TweakDB's instance and creator, `CreateResource`
    0xD8522AB9, the request flags 0x50E00F6D, `CString` 0xD30B0AF4).
    Differences: a weak reference's release is inline there
    (`InterlockedDecrement`, `Memory::Delete`), ours calls the moved
    function 0xE6CF17E4, which the official DLLs do not hold;
    `~CStackFrame` calls 0x36C8238F on `unk68` there (in the official
    DLLs), ours 0x1DE42CBA: one function, 2.51's list gives both
    `0x140306430` (§13.344); the registry's lock is a plain `SpinLock` there, the game's
    shared one in PR 246 (`SerializableMap`) and by 0xF1C20CB2 in ours;
    `JobHandle_dtor` 0x5C900795 and `JobQueue_SyncWait` 0x8A38109C are
    called by PR 246 as by ours, reimplemented by PR 241.
  - Codeware, upstream's port (b73b4341) against ours: the same choices for
    `Component/Toggle` (the script native only), the post-load hook
    (3535021644, their `WaitForPostLoadJob`), the entity attach (the
    scene's 3800374702, their `EntityScene_ScheduleEntityAction`; to
    detach they call the entity system's 1737563910, ours the scene's
    3483573384), node refs and
    `CloneObject` (same hashes under other names). Other approach:
    `Resource/Load` hooks the loader's `RuntimeTables::LoadExports` and
    queues after the load job, ours hooked the post-load job's handler
    2749703608; job waits go through `JobDispatcher_Wait` 1883184116.
    Hashes ours kept because they still resolve on 2.51, and upstream
    changed: `InkLogicController_OnUninitialize` 1159862457 to 3367571987,
    `InkWidget_ScriptAddChild` 3558023194 to 3593805857 (what the old ones
    name on 2.51 was not looked at). Upstream's is what `deps/` builds now.
    [2.51-offline]

### 13.344 Engine access on 2.51 against the exe and the official 2.51 DLLs (2026-12-13, offline: capstone and a CPU emulator on the 2.51 and 2.50 exes; psiberx's Codeware 1.22.0-beta.1, TweakXL 1.13.0-beta.2, ArchiveXL 1.29.0-beta.2, RedHotTools 1.3.0-beta.14 and CET 1.39.0 as shipped; not run)

- **tandem's own hashes** (`plugin/src/engine`, 88): all in 2.51's list.
  13 are also resolved by an official DLL (`mov ecx|edx, imm32` in its
  code), under these names in their sources: `ScriptOpCodes_Handlers`,
  `ResourceLoader_RequestResource`, `EntityScene_ScheduleEntityAction`,
  `AppearanceChangeSystem_ChangeAppearance2`,
  `CharacterCustomizationState_Get{Head,Body,Arms}Appearances`,
  `PointOfInterestMappin_SetPhase`, `WorldNodeInstance_Initialize`,
  `PhysicsSceneIdLookup_Instance`, `QuestPhaseInstance_ExecuteNode`,
  `QuestsSystem_CreateContext`, `rtti::Function::InternalCall`. 75 are ours
  alone. One is a jump stub on 2.51 (`kRemoveEntity`), three name data.
- **Arguments**: the argument registers and stack slots each of the 85
  functions reads before it writes them are the same on 2.50 and 2.51
  (followed up to the first call; the three that differed, 386815609,
  2987275044 and 4031648472, read the same ones after it).
- **Startup checks**: `task engine:check` (engine-access.md, Verifying):
  every byte array, digest, hex table, call target, class size, property
  offset and vtable slot of the sources is what the 2.51 exe and its RTTI
  hold.
- **The SDK table** (vendored SDK with `plugin/sdk-patches`, 131 hashes): all
  in 2.51's list. The official DLLs resolve 132 distinct hashes, none gone
  from 2.51, and where they need a function our series renamed they hold our
  hash: `CClass_sub_80` 0x4F59184B, `_88` 0x83DD18F1, `CString` 0xD30B0AF4,
  the function constructor 0xD6550B7D, its index 0xF4D5130C and vtables,
  the vault's three frees, the OOM report, the registry's erase, TweakDB's
  instance and creator, the request flags. Ours and in no official DLL
  (read, not corroborated by a run): `Handle_DecWeakRef` 0xE6CF17E4
  (`0x14071EF50`: the count at `[this+8]+4` decremented, its block freed at
  0, `[this+8]` cleared, as 2.50's `0x1402750B0`),
  `ISerializable_RegistryLock` 0xF1C20CB2 (the game's own destructor
  `0x1402A1740` calls it on the registry, then the erase with
  `(registry+8, out, &key)`, then `xchg [registry], 0`: the series' body),
  `Memory_HandleAllocateFailure`, `CRTTIScriptReferenceType_MakeName` and
  its vtable, `AllocatorPimpl_CreateResource`, `JobHandle_JoinFamily`.
- **The vault's free on 2.51**, in the game's inlined copies (2265 callers
  of the small free, e.g. `0x14028B331`): `[vault+0xC900, +0xC908)` the
  small `(vault, allocation)`, `[+0xCDA8, +0xCDB0)` the medium
  `(vault+0xCD80, …)`, else the large `(vault+0xCE40, …)`: the series'
  dispatch.
- **The 2.50 functions 2.51 inlined**, run in the 2.50 exe on crafted
  memory (`tools/re/compat250_check.py`, 73 facts): the five moved ones are
  the same function under the new hash; `CString_ctor_span`,
  `CStackFrame_dtor`, the global and static function constructors, the
  barriers' flush, `Allocator_CreateResource`, `ISerializable_Unregister`,
  the pool's OOM, the package reader's constructor (zeroes to +0x84), the
  by-path load (the SDK's default request: +0x19 set, archive -1),
  `ResourceReference_Fetch`, the token's cancel and destructor (cancels
  when +0x58 and +0x5C are both 0; job, request, resource, dependencies,
  self) and `TweakDB_Get` write and call what the series and RED4ext's
  Compat250 do. Where ours departs, by choice: a pool without a handler
  reported through the default handler `0x143BF5378` (ours: 2.51's
  `HandleAllocateFailure`); a cancel without a request was a fatal error
  (ours: nothing); 2.50's `CreateResource` left the pimpl's fifth argument
  unset (ours passes the riid there).
- **Upstream's SDK**: `CNamePool_AddCString` 0xFFD61709 names, on 2.50 and
  2.51, a method of an object with a vtable (its slot +0x10 called with a
  name hashed from the `CString`), not `(CName&, const CString&)`; nothing
  of ours or of the official DLLs calls `CNamePool::Add(const CString&)`.
  psiberx's fork (6061e6e6) still lists 19 hashes gone from 2.51; none is
  in his DLLs' code.
- **Codeware's port, layouts** where both read: the quests system's lock
  +0x60 and root +0x68, a phase's resource +0x30 and path +0x70,
  `ExecutePath` at slot +0x120, the workspot system's lock +0x50 and map
  +0x70: ours. It asks the entity scene's `+0x229F64` before scheduling an
  attach; our dispose gate reads `+0x229F5C`, the one the scheduler
  (3800374702) tests itself. Two flags, and the gate waits on the right
  one:
  - `+0x229F5C`, the detach phase: set and cleared by `xchg` in
    `0x1418E3B70` and `0x1418E7805`, read by the three scheduling functions
    (`0x1418E5B00`, `0x1418E5D20`, `0x1418E5F50`), which run a request at
    once on the caller's thread while it is set (§13.157).
  - `+0x229F64`, the scene shutting down: set once (`xchg 1`, never
    cleared) at the start of `0x1418E3720`, whose only caller is the entity
    runtime system's teardown `0x141772950` (it stops the spawner at +0x58,
    drains the scene at +0x48 through `0x1418E3720`, then clears +0x48 and
    frees the scene). Read in eleven places: nine are the engine's inlined
    "attach unless shutting down" (`mov r8b, 1; call 0x1418E5F50` skipped
    when set: `0x141847150`, `0x14184BA00`, `0x14184C0A0`, `0x141901C70`,
    `0x1421EDBE0`, `0x142281050`, `0x1427899C0`, `0x143015BC0`,
    `0x1432A3F60`), one a runtime-system request that returns at once
    (`0x141772FF0`), one the drain's batch size (`0x1418E5640`: five a pass,
    all of them while shutting down). Codeware's `StaticEntitySystem`
    attach is the same test.
  - No removal asks it: `entEntity.Dispose` (`0x1417ACB70`) reads the status
    +0x156 and the scene and calls `0x1418E5A00` whatever +0x229F64 holds.
    tandem never calls the scheduler (3800374702 is only byte-checked): it
    removes through the script's `Dispose` and the population system's
    `RemoveEntity`, and attaches only through Codeware, which tests the
    flag. So the dispose gate does not wait on +0x229F64 (never cleared: a
    disposal held on it would never run), and nothing of ours needs it.
    [2.51-offline]
- **Three doubts of the 2.51 port, read from the exe** (2026-12-13,
  Ghidra, capstone, `rtti.json`; `tools/re`, nothing run):
  - _The ragdoll write_ (`ragdoll.cpp`, slot 53 on a stand-in): the whole
    of 352523151 (`0x1417A17F0`) decompiled reads of its `this` the state
    at +0x58 and the id at +0x1F4, nothing else, and calls nothing
    through it; of the state +0x20, +0x2C, +0x30. It sets the bodies only
    when the count equals the ragdoll's own (the object's vtable +0x48)
    and is not 0. A zeroed stand-in holding those two fields is all it
    can see. [2.51-offline]
  - _Node props' classes_ (`nodeprops.cpp`, vtable slots 0x168, 0x170):
    each of the six hooked functions (`0x141801260`, `0x140F21130`,
    `0x1417C0790` attach; `0x141801830`, `0x140F21580`, `0x1417C0CA0`
    detach) is named by one pointer in the whole image's data, at that
    slot of its own class's vtable (`0x1446A2D30` instanced, `0x144579F30`
    dynamic mesh, `0x14469D550` physical destruction; sizes 0x230, 0x1B0,
    0x240 in RTTI), and `worldDynamicMeshNodeInstance` has no subclass in
    RTTI: a hook sees its class alone. [2.51-offline]
  - _Partner riders' seven sites_ (`riders.cpp`): the instructions a
    5-byte jump takes at each site are exactly `taken` (5, 10, 5, 5, 10,
    6, 6: whole instructions, so the bytes the post-hook check compares,
    16 from `taken`, are untouched by the hook); no direct branch of the
    image (every rel32 call, jump and conditional jump of `.text`, the
    rel8 ones of each function) lands inside the taken bytes; the sites'
    digests are all read before the first hook, and nothing else in the
    plugin reads or hooks those six functions afterwards (the first
    frame's check reads class sizes only). The hooks are written at the
    plugin's load (`EMainReason::Load`), before a world or a population
    job exists: RED4ext's hook of the game's `WinMain` runs
    `App::Startup` (the plugin system's: each plugin's `Main(Load)`,
    `PluginSystem.cpp`) and only then calls the game's own `WinMain`
    (`Hooks/WinMain.cpp`, RED4ext's source as pinned in `deps/`), and each
    `Attach` is a Detours transaction that queues every other thread for
    update (`DetourTransaction::QueueThreadsForUpdate`). No indirect jump
    (a jump table) in any of the six functions' parts (every `.pdata`
    chunk within 0x1000 of each start, and the leaf `0x142782B20` whole,
    disassembled). The run of 2026-12-11 on 2.51 had every engine feature
    on (32, none off): the post-hook check passed there. [2.51-offline]
  - _The ragdoll write's check_ now digests the whole of slot 53 (0x1F2
    bytes, FNV-1a 64 `0x4760ce4295543c75`; `ragdoll.cpp` `kWhole`,
    `engine:check` recomputes it).

### 13.349 A save loaded in game: every script system made anew, no player detach (2026-12-14, the 2.51 exe 3.0.88.65183 read offline; a 2.50 play session's log of 2026-11-23)

- `gameScriptableSystemsContainer` (instance vtable `0x1447b22b0`):
  `OnWorldAttached` (slot 0x110, `0x142121b90`) calls `0x142121750`
  when the game instance's state byte (+0xC0 of the object at +0x40) is
  4 or 5; that function releases every handle of the systems array
  (+0x58, count +0x64: `0x140288de0` on each 16-byte handle, count set
  to 0), then for each class the type system lists under
  `gameScriptableSystem` calls `rtti::ClassType::CreateObject`
  (`0x1402feb60`). A script system's fields are its new instance's
  defaults after a load; only `persistent` ones come back (from the
  save). `OnWorldDetached` (slot 0x120, `0x142121bb0`) calls each
  system's script `OnDetach` and empties its request queue (+0x44), so a
  `PlayerDetachRequest` the player puppet's `OnDetach` queued
  (final-2.51.reds:45178) is dropped: `OnPlayerDetach` does not run on
  a load. [2.51-offline]
- In game (2.50, build 99014b34, a host's load in a session): no "left
  the game" (`TandemSystem.OnPlayerDetach`), "in game, body 2" again
  with no "session: starting" (`BeginSession` on a new instance,
  `Runtime::Start` a no-op: the net thread ran on, its player count
  every 10 s through the load), and after it no "story: hosting the
  story" and no line of player 2's puppet while its states kept coming.
  [2.5-verified]
- For tandem: the session outlives a load and the scripts do not.
  `Runtime::Start` called again is the sign; the welcome is told again
  (`net_thread.cpp`, `Story::WorldAnew`; architecture `story.md`, "Inside the plugin").

### 13.406 A conditional's `null` written into a wref drops a strong reference (2026-12-20: four minidumps of instances a and c on main 184005e5, the 2.51 exe 3.0.88.65183 read offline, redscript 0.5.32's own output)

- The crash: a DEP at `0x300000004` in `[U]/DelaySystem/Tick`
  (`PostBuckets`), about four ten-second rounds after a host starts
  playing (37 to 45 s alone, about 30 s after a guest joins), 6 of 6
  starts on main. `0x140288de0` (a `Handle`'s release: strong count at
  +0, weak at +4; at a strong count of 0 it calls the object's vtable
  +0xD0) on the temporary of `JournalManager.GetEntry`'s native
  (`0x1427e2e80`, registered by `0x1427cde90`; its function object
  `0x146316ec0`), which copies the entry out of the manager's map
  (`0x1427d5e00`, its vtable slot +0x220: spin lock +0x68, buckets +0x70,
  entries +0x80, each a strong handle at +0x10) and drops it: the entry's
  count was 0 before the copy, the entry already freed. [2.51-offline]
- The script frames are on the native stack (`CStackFrame`: code +0,
  function +8, locals +0x10, context +0x40, parent +0x48): the four dumps
  are `TandemStoryTick.Call` → `TandemStorySystem.Tick` →
  `TandemOpenWorld.Tick` → `ReadRunning`, its locals at the same pin
  (index 297 to 301 of about 563) and the same journal path hash
  `0x100e5907`. [2.51-offline]
- The cause, in a loop:
  `let entry: wref<JournalEntry> = marker != 0u ? journal.GetEntry(marker) : null;`
  redscript 0.5.32 emits the
  conditional's `null` as a bare `Null` (opcode 1, `0x140404f50`), not
  `RefToWeakRef(Null)` as for a plain `x = null`. `Null` treats its
  destination as a strong handle: it zeroes it and releases the old value
  through `0x140288de0`, a strong release. The wref slot held the last
  pin's entry (a weak reference): each non-pin mappin after a pin took one
  strong reference off that entry, until the journal's own was gone. The
  weak null (opcode 101, `0x140404fa0`) releases through the weak count.
  Locals are constructed at a function's entry (`0x14030c8c0`: each
  local's type +0x38) and destructed at its exit (+0x40), not between a
  loop's turns. [2.51-offline]
- Where it bites: any wref destination that may hold an object (a loop's
  local, a field, a function's returned wref assigned into such a slot).
  A fresh local is harmless (releasing an empty handle). The game's own
  2.51 scripts have the pattern once (`gameuiChatBoxGameController.ShowChatBox`,
  a fresh local), ours had 48; written as an if since, and
  `tools/scripts-wrefnull.py` (run by `scripts:check`) refuses it in our
  code from the compiled bundle's decompile. It missed our @wrapMethod
  bodies until 2026-12-23 (the decompile names each `wrapper$N`): two
  fresh locals there (`HitReactionComponent.ProcessHitReactionZone`,
  `AISubActionAttackWithWeapon.AttackWithWeapon`), written as ifs.
- The same release on another path (2026-12-23 20:52:56, instance a,
  rc-041b, 2.51; read from the minidump, no tandem frame on any working
  thread): a job thread's NPC condition (`0x142401540`: the item type of
  the item in a slot, frames `0x141aee4d0`, `0x1428c2010`, `0x141accae0`,
  `0x141ac7930`) looked up `Items.Preset_Pulsar_Neon` (the item in
  `AttachmentSlots.WeaponRight`) in TweakDB and released it: its object
  was already destroyed while TweakDB still held it (vtable word a heap
  address, the call `[rax+0xD0]` non-canonical). Four gangers with that
  gun had fired at an immortal V for 2.5 min. Who took the reference is
  not in the dump; the test probe `engine/record_watch.cpp` (`test = on`)
  logs the record's counts once a second to catch a count that sinks.
  [2.51-offline]

### 13.419 Other plugins' hooks on the functions tandem reads (2026-12-21, offline: the player's install as of 2026-12-20, RED4ext 1.32.3, its plugins' DLLs read with capstone, the 2.51 exe 3.0.88.65183; not run)

- **The plugins' hashes**: of tandem's 134 address-library hashes, the
  player's plugins load these into a register (`mov ecx|edx, imm32` before
  their resolver): RedHotTools 1.3.0 624308217, 2017202228, 2365013187,
  3885377886; ArchiveXL 1.29.2 56573295, 110771572, 3766105236, 386815609,
  2017202228, 2365013187, 3362732471; Codeware 1.22.3 (on the test
  instances too) 803085170, 3144298192, 3227858325, 3800374702 and the
  loader's three; audioware 1.12.0-rc.0 1497764821; mod_settings 2017202228,
  2365013187; CET 3315405319. RadioExt 2.5.0, REDGraph 0.7.5, TweakXL
  1.13.1 and the `bin/x64` DLLs (OptiScaler's `dxgi.dll`, `version.dll`,
  `winmm.dll`) none.
- **Hooked**: RedHotTools `HookAfter`s `WorldNodeInstance_Initialize`
  (624308217, `0x140F07B20`) for its world inspector
  (`src/App/World/WorldNodeRegistry.cpp`, MIT: it calls the original, then
  notes the instance); audioware hooks "a sound's post" (1497764821,
  `0x1438C1FB0`: the hash resolved, then the SDK's `hooking->Attach` with
  its detour and original slot); CET MinHooks the script listeners'
  function (3315405319, `0x1403729A0`). Detours (RED4ext's hooking) and
  MinHook write a `jmp rel32` over the first whole instructions (5 bytes
  for the initialize: `mov [rsp+8], rbx`) to a relay page outside the
  game's image, which jumps on with `jmp [rip+0]`; the code past the patch
  is the engine's.
- **Node props off under RedHotTools**: `nodeprops.cpp` followed the
  `jmp rel32` at an entry wherever it went (meant for 2.51's jump stubs), so
  under the hook it read the initialize's pose copy (+0x1E) and node handle
  (+0xFC) in the relay page: not in the image, the check failed without a
  line, and the feature went off as "the world nodes' code differs from
  2.51". Unhooked offsets +0x1E and +0xFC are past any prologue patch.
  Every reader now goes through `engine::CodeOf`, which follows a stub only
  into the image; a failed check names the module the jump leads to
  (`engine::HookedBy`).
- **Not affected**: audioware's (radio song, +0x29 and +0x392) and CET's
  (casts, +0x283 on) are read from the entry, past the patch; the look
  slots compare vtable entries, which a code hook leaves; the rest are
  calls or data. [2.51-offline]

### 13.453 A struct temporary given to a native's script_ref reads another value (2026-12-23: `npc hashes` on instance a, rc-041b's DLL with the hash-probe scripts, the 2.51 exe; redscript 0.5.32's bytecode and the 2.51 exe read offline)

- In game: `EntityID.ToHash(npc.GetEntityID())` (Codeware's
  `ToHash(id: script_ref<EntityID>)`) against `let id = npc.GetEntityID();
EntityID.ToHash(id)` for the 39 NPCs around V in Kabuki: 0 the same, 39
  different. The local's hash was each NPC's id (`0x9d271f`: 10299167);
  the call's was one value for all, 7177060448. [2.51-tested]
- The bytecode is the form CDPR's own compiler emits: `invokestatic
ToHash` with bit 0 of its parameter flags set (frame +0x60, a bitmask:
  parameter i is a temporary), `asref(EntityID)` over the call. The
  vanilla scripts pass struct and array temporaries so only to script
  functions; to a native, only a `String` one (`StringToName(record.LibraryID())`).
  [2.51-offline]
- In the engine: AsRef (opcode 0x66, `0x1404080e0`) evaluates its operand
  into the buffer the caller's `ScriptRef` holds (RedLib allocates it for
  a flagged parameter), then takes the frame's last lvalue address
  (`CStackFrame` +0x30) instead when that is non-zero. Param and Local set
  it, Context does not clear it, ParamEnd is a bare `ret`. Which address a
  native's call leaves there was not followed. [2.51-offline]
- So: a call's or a cast's struct, array or handle result goes into a
  local before a native's script_ref (`tools/scripts-temporaries.py`
  refuses it, as redscript 1.0's INVALID_TEMP_USE does). The NPC share's
  look-up admitted every NPC as new on every round with it (share-even,
  2026-12-23).

### 13.463 A handle field written from two threads releases its old value twice (2026-12-24: the 2.51 exe and the minidump of 2026-12-23 20:52:56 read offline, a mock of the store run on Linux, the counts read in game)

- **The store**: a native's returned handle goes straight to its
  destination, a field too (Assign, `0x140405850`, passes the field's
  address). `TweakDBInterface.GetWeaponItemRecord` (`0x1416223a0`): one more
  reference to the record, read the field's old count pointer, write the new
  count then the new instance, release the old one (`0x140288de0`). No
  lock, no exchange: two threads that read the same old pointer both
  release it, and the first one's new value is never released. The sum of
  the counts stays the same. [2.51-offline]
- **Where**: `TargetShootComponent.m_weaponRecord`, a strong ref on the
  target, and `m_characterRecord` beside it, each with its id
  (`m_weaponTDBID`, `m_characterTDBID`). Vanilla's `HandleBeingShot`
  rewrites the first, before it decides hit or miss, when the shooter's gun
  differs from the last one; `HandleMissed` the second, when a miss's
  shooter is of another character record. `AIWeapon.Fire` runs for several
  NPCs at once. Nothing else reads or writes the four in the 2.51 scripts,
  the class's RTTI has none of them as native, Codeware's scripts and
  sources do not name the class. [2.51-offline]
- **Measured** (record-drain 2026-12-24 04:32 to 04:46 on rc-041d, hosted, no
  guest, so vanilla's write alone, on V; strong counts read once a second):
  in steady fire (no spawn, no death) V's field shows as one reference that
  moves between the guns' counts; four times in about 8.5 minutes a
  reference moved for good from one gun to another. From 04:38:06 to
  04:41:42 the sum of the seven guns' counts was 44 at every reading while
  two went from `Items.Preset_Pulsar_Neon` (one ganger) to
  `Items.Preset_Saratoga_Neon` (three): two writers of one gun can only
  take from the other. A record held by TweakDB alone reads 2 (by id and by
  type; each attached gun holds one more, `WeaponObject.m_weaponRecord`);
  one came down to 1. Baselines after a deletion hide it: each deletion
  leaves references behind (Saratoga's up by 3 a cycle). [2.51-verified]
- **How often**: about once in two minutes of four gangers' fire. A mock of
  the store (the engine's instructions in their order, a laptop) has a
  window of about 22 ns (229 of 1000 pairs started at the same instant
  released twice, 23 with the starts spread over 1000 ns), which, with the
  shots of one log taken as spread over 20 us, gave ten times less at the
  least: the AI's jobs meet there far more closely.
- **The crash of 2026-12-23** (§13.406, "another path"): the record's
  strong count was 0 before the condition's lookup, which is balanced, and
  its object already freed, its weak count above 0, TweakDB still pointing
  at it: where this ends. Leading cause, race measured, not shown to have
  caused that crash: with one ganger holding that gun some 4 losses were
  needed in 2 min 40 s, 1 to 2 expected from the shots at V alone; the
  guest's puppet was a second target, with our own write then. [unverified]
- **Ours**: `TandemShouldHitAsPlayer` wrote the same field on a partner's
  puppet (2026-11-21 to 0.4.0); a local since. In a session both vanilla
  methods are ours (`Shots.reds`, wraps that run the game's own with no
  session): each shot reads its records into locals.
  Accepted limit: a shot fired as a session starts or ends may take one
  method of each, its miss then raised by another gun's record or none.
- **The same pattern elsewhere** (read, 2.51 scripts): of the functions
  `AIWeapon.Fire` reaches (77, by name, 8 calls deep) only these two store a
  counted reference in an object the shooters share; of the damage
  pipelines' (564, 7 deep) `DamageSystem.m_previewTarget` alone, a wref
  written under the game's own `RWLock`. Not followed: natives, and what
  the events they queue run. [2.51-offline]
- **And in the handlers of entities, components, persistent states and AI
  tasks** (4314 entries of the 2.51 scripts, 9 calls deep, by name;
  2026-12-27): what attach, detach and delete run writes a handle only into
  objects the entity made itself, so bodies removed in numbers and a loaded
  save meet none of this. No handler that several devices receive with one
  action writes a handle into it. Three writes into the police system are
  left, all the game's: `m_lastKnownVehicle` (`SetLastKnownPosition.Activate`,
  each officer's, when our V has changed vehicle), `m_heatChangeReason` (a
  String) and `m_preventionDataTable` (two civilian vehicles exploding at
  once as the heat rises). A session runs them no more often per officer or
  car. Not followed: natives, blackboards, one object's field read while its
  owner writes it. [2.51-offline]
- Read and found right, for that crash: every ref and wref write of the
  scripts compiled from 6afe17098 (three `c ? w : null` left, into empty
  slots), the handle kinds of our natives against their C++, and of 3285
  game natives against the RTTI (2.50's).

### 13.470 The world's collision, read from the archives (2026-12-24, 2.51 files; `tools/archive/ground.py`)

- **Where.** A streaming sector's own collision is in its
  `worldCookedCollisionNode`; the world's shapes are in one
  `physicsGeometryCache`,
  `base\worlds\03_night_city\sectors\_generated\collisions\03_night_city.geometry_cache`
  (named by the `.streamingworld`; 495 buffers, 542 sectors, 146403 shapes:
  128114 triangle meshes, 18289 hulls). [2.51-offline]
- **The node.** After its properties: a packed size, then 48 bytes a group:
  extents (Vector4), the geometry sector's hash (u64), the group's offset in
  `compiledData` (u32), counts (u16 each) of actors, shapes, positions,
  rotations, scales, materials, presets, shape indices, material indices,
  then lod and version. The group, in that order: actors (48 bytes:
  `WorldTransform`, first shape index, shape count, scale index as u16,
  0xffff for none), shapes (32: a key of 12 bytes and its kind, or a box's
  half extents; first material, material count, position, rotation as u16,
  preset as u8), positions (12), rotations (16), scales (12), materials
  and presets (the name's FNV-1a 64), shape indices (u32), material indices
  (u8). Kinds: `physicsShapeType`. [2.51-offline]
- **The cache.** `sectorEntries` (sector hash, first entry, count) into
  `sectorGeometries` (keys) and `sectorCacheEntries` (offset, size) of the
  sector's buffer (`bufferTableSectors`). A shape is PhysX's own cooked
  form: `NXS MESH` version 15 (flags 4: 8-bit indices, 8: 16-bit),
  `NXS CVXM` version 13. [2.51-offline]
- **Terrain.** `worldTerrainCollisionNode`: a cooked height field (`NXS
HFHF`, 4 bytes a sample, i16 height first, at the buffer's end), rows
  along world Y, columns along world X by its `actorTransform`. [2.51-offline]
- **Which presets hold V.** Taken by name: World Static, World Dynamic,
  Simple Environment Collision, Player Blocker and the like; Complex
  Environment Collision is taken as for shots. [inferred]
- **Against the game.** The 910 `teleport: settled at` lines of our logs, 122
  places: ground within 1 m at 109, within 3 cm at 78, 10 cm at 90. The 13
  others: 5 in H11's lift shaft 1 on terrain at (-878, 1880, 26.4)
  steeper than the reader then took for ground (normal z 0.63); 3 a V falling or fallen; 4 some metres from the test
  field, 1 to 2 m over the ground. A ceiling or a wall read close is no proof of
  one: vik-garage reads a surface 1.13 m up, V settled there 15 times.
  [2.5-verified] for the heights
- Not in it: entities' collision, and when the ground is streamed in.
- In it though not in the world: the collision of prefab variants a quest
  has not switched on (story.md §13.193). `ground.py` takes every node of a
  sector as there, likely why vik-garage reads a surface 1.13 m up.
- **Traffic lanes.** `sectors\_generated\traffic\all.traffic_persistent`
  (`worldTrafficPersistentResource`, 33953 lanes: `maxSpeed`, `width`,
  `length`, `accumulatedLengths`) has no points; they are in
  `all.lane_polygons` beside it, after its properties: a u32 count, then per
  lane its index (u16), a packed count of Vector3 along the lane, a packed
  count of Vector2 round it. One point more than `accumulatedLengths` on
  every lane. Straight for 330 m or more within 1 m, lanes joined: 940; two
  read clear of the world's collision for 320 m: (-918.99, 1907.55, 62.48)
  yaw -90, (-247.64, 267.90, 28.60) yaw -125. [2.51-offline]

### 13.472 A crash inside the engine's allocator: a handle's counter written after it was freed (2026-12-24, a minidump of 2.51 read offline, no heap in it)

- record-drain's part without a session (instance a, 05:34:25), within a
  second of `npc hostile clear` (four gangers firing at V deleted from the
  script tick): a write to `0xFFFFFFFE` at `0x1406d407d`, on the worker that
  had run that tick. No tandem, Codeware or TweakXL frame. [2.51-offline]
- **The stack, unwound**: `0x1406d3ee0` (94979435: a list of 0x70-byte
  objects made, each with its handle), `0x141dfd600` (1044976733), the
  update `Audio/BatchRaycastResolverCall` (`0x141de4660`, 3023515296,
  registered by `0x141de1200`), the update job `0x140e2e5c0`. [2.51-offline]
- **The fault**: `0x1402a0850` (3269860719) asks the default allocator for
  the 8 bytes of a handle's counters (strong +0, weak +4) and got
  `0xFFFFFFFE`. A free block holds the next one's address in those 8 bytes
  (`0x140291a00` takes the head, `0x14028ea00` and `0x140291cd0` give one
  back); one given back by another thread ends its list with 0. A strong
  count lowered twice in such a block reads `0x00000000FFFFFFFE`. So: some
  handle released twice more after its last reference had gone; the audio
  update only took the block next. When, and by whom, is not in the dump.
  [unverified] Once is enough, and likelier (§13.640).
- Not §13.463's records: TweakDB held all four watched to the end, so their
  counters were never freed. The crash of 2026-12-23 (§13.406) is a handle
  released too often too, of another object. Of 19 older dumps of instances
  a and c (2026-12-11 to 24) none is at this place.
- **To name it on a live game** (the crash handler keeps the process for
  half a minute at the least): at `0x1406d407d` `rsi` is the list (entries
  +0, count +0xC, 16 bytes each); the last entry's +8 is the damaged block.
  Every other place that holds its address is a stale handle, its object 8
  bytes before.

### 13.481 A dropped answer made from a wref is written to address 8 (2026-12-24: the 2.51 exe's script VM run outside the game, scripts compiled by redscript 0.5.32)

- A function declared to return a `ref` that gives a `wref` (a field, an empty
  one too, or a cast of one) compiles to WeakRefToRef (opcode 99,
  `0x1404084d0`) under its Return. Called as a plain statement, its answer has
  no destination, and the opcode reads and writes the old value at
  `0x14040854f` through a null pointer (+8). Kept in a local, or a real `ref`
  dropped: fine. [2.51-offline, not seen in the game]
- 185 functions of the bundle do this (the game's, the mods', ours); no script
  of ours dropped the answer of one on 2026-12-24 (rc-041f, rc-041g), one test
  did, five times. redscript-vm lets it pass. `tools/scripts-droppedref.py`
  refuses it.
- **References counted in the same VM** (strong and weak, before and after each
  form, three calls): `c ? w : null` over a wref (§13.406) loses one strong
  reference each time its null lands on a slot that held the object: a wref
  local, a field, another object's field, an array's element, a wref returned,
  a cast (`c ? (w as T) : null`), `c ? null : w`. Its answer as an argument or
  into a ref loses none. None of these changes a count: a wref kept as a ref
  and the reverse, casts that fail, arrays (push, insert, erase, remove, pop,
  clear, resize, an element set), structs with references, `for` loops, `out`
  arguments, `= null`, wraps, variants, script_refs, natives that give, take or
  fill a handle in RedLib's order, their answers dropped. In the whole bundle
  (the game's, eleven mods', ours) the losing form is left once, in
  `gameuiChatBoxGameController.ShowChatBox`, a fresh local. [2.51-offline]

### 13.640 One release too many, and how the allocator then fails; every handle tandem's C++ holds, read (2026-12-27, a minidump of 2.51 read offline, the engine's allocator run on a CPU emulator)

- **The crash**: session-load-guest on 587a563d9, a guest 3 s in the world it
  loaded inside the session: a read through `0x0001000000030000` at `0x140291c43`.
  No tandem frame: `0x140291c20` (a thread's heap takes back the small blocks other
  threads freed, linked by their first 8 bytes: head +0x298, tail +0x2D8),
  `0x140291a00`, `0x14028b1c0`, `0x14169d410`, `0x1402feb60` (a class makes an
  instance), Codeware's hook on that, `0x143827900`, `0x1438262d0`, `0x14381ac10`,
  `0x143819660`, `0x140393370` (a streamed package's objects made), the job
  system. [2.51-offline]
- **The damage**: an 8-byte block (`0x1aa1a3488`), a handle's counter's size; the
  same thread had just been given `0x1aa1a3506` and `0x1aa1a350e`: two bytes off.
  [2.51-offline]
- **How**: a free block's first word links to the next free one or, with bit 0
  set, to the slab's untouched rest. A strong count lowered ONCE there makes a
  link to block A into A - 1, which reads as "untouched from A - 2 on": every
  counter made from then lies two bytes low, over blocks in use. Run in the
  emulator: counters at A - 2, A + 6…, and a block in use among them reads
  `0x0001000000030000` (strong 1, weak 3), the crash's own value. A link of 0 (the
  list's end) becomes `0xFFFFFFFF` and the next block handed out is
  `0xFFFFFFFE`: §13.472's crash. Both are one release too many. One that meets a
  link to the untouched rest loses the rest of a slab and no more: such releases
  may be commoner than the crashes. [2.51-offline]
- Two writers of one handle field make exactly one (§13.463).
- **tandem's C++, every place that takes, copies, moves, builds or lets go a
  handle** (7e5c2cbcb, about 235 lines), with what it calls: none releases one
  too many. The engine's functions given a handle by address let go only their
  own copies (the appearance schedule `0x14176e470`, the journal's setter
  `0x1427db190`, the animation driver's three, ApplyFeature `0x1418aef80`, the
  friend filter `0x141e4e620`, which a hook calls up to six times, the slide's
  `0x142a718d0`); those that answer one hand over a count (the thing's body, a
  weather state, the loader's token, whose own destructor `0x1402c7470` does what
  the SDK's does). The SDK's `DynArray` at a34f0ad builds in new memory instead of
  assigning; older ones are harmless too on a grown array, the engine zeroes it
  (`0x14029a500`). [2.51-offline]
- **Codeware**, read at 1.21.5-rc.1 (the games run 1.22.3): nothing that lets go
  one too many. `DeleteStub` (`0x141c0a7e0`) takes the stub out of its caller's
  pointer. Each entity created keeps one count too many of its state (a const
  capture copied where it should move): a small leak. [2.51-offline]
- Not covered: fields two threads write (the game's scripts and natives),
  TweakXL.

### 13.642 An NPC our lists held past its world, and the release too many it makes (2026-12-28, the handle watch's one line in 15 loads inside a session, on 10932593a; the 2.51 exe read)

- **Caught**, 2.2 s after the load was asked, 1 ms after "puppet 1: controller
  detached", the moment of the crash of 03:02:37: a handle released with no
  reference left, its counter in the allocator's queue of freed blocks (it reads
  as a link, `0x93c03b58`). The game did not fall that time. [2.51-verified]
- **Whose**: `gameComponent.persistentState` (+0x98, released at `0x14240032D`)
  of an `AIHumanComponent` (0x5B8 bytes, `0x1422D0AC0`) of a puppet (0x618,
  `0x142173610`: `gamePuppet` and its scripted classes). [2.51-verified]
- **Who let the puppet go**: the last reference was an element of an array
  field of a plain script object (0x40), itself a field of a scriptable system
  of the world that ended, destroyed as the container makes the next one's
  systems (`0x1421228A0`). In the scripts, the game's and ours, one pair of
  classes has that shape: `TandemSystem.m_npcs` or `m_recordNpcs`, a
  `TandemNpcs`, whose `m_roundAround`, `m_roundBodies`, `m_seatedRiders` and
  `m_unlisted` were `array<ref<NPCPuppet>>`. A load inside a session keeps
  them as they stand. Which of the four: not in the line. The
  other mods' scripts of the cached base hold no such array. [2.51-offline]
- **Mended**: the four are weak, and `tools/scripts-held.py` refuses a strong
  one. An NPC then goes with its own world. [2.5-untested]
- **Not known**: who gave the state's count back first. The state outlived by
  its component is what vanilla never has, so the world's end is the
  suspect. That the crashes of 2026-12-27 21:43 and 2026-12-28 03:02 are
  this one: same moment of a load, same damage (§13.640), not shown. Not the one
  of 2026-12-24 05:34: it had no session. [unverified]

### 13.640 The same crash again, and what it reads: counters two bytes off their blocks (2026-12-27, a minidump of 2.51 read offline, the engine's allocator run on a CPU emulator)

- session-load-guest, 587a563d9, a guest 3 s in the world it loaded inside the
  session: a read through `0x0001000000030000` at `0x140291c43`. No tandem frame.
  [2.51-offline]
- **The stack, unwound**: `0x140291c20` (a thread's heap takes back the small
  blocks other threads freed: a queue through each block's first 8 bytes, head
  +0x298, tail +0x2D8), `0x140291a00` (a small block asked for), `0x14028b1c0`,
  `0x14169d410`, `0x1402feb60` (a class makes an instance, 0x1E0 bytes), Codeware's
  hook on that, `0x143827900`, `0x1438262d0`, `0x14381ac10`, `0x143819660`,
  `0x140393370` (a streamed package's objects made), the job system. That thread
  only found the damage. [2.51-offline]
- **The damage**: the block at `0x1aa1a3488`, of the 8-byte class (`rax`: its slab's
  +0x20), a handle's counter's size. The same thread had just been given
  `0x1aa1a3506` and `0x1aa1a350e` for 8 bytes each (left on its stack): two
  bytes off. [2.51-offline]
- **How**: a freed block's first word links to the next free one or, with bit 0
  set, to the slab's untouched rest. A strong count lowered twice there moves
  that by -2: every counter made from it on lies two bytes low, over two blocks.
  Run in the emulator (six blocks, one freed, its word -2, three counters of
  strong 1 and weak 3): the next blocks end in `e`, `6`, `e`, and the aligned words
  read `0x0001000000030000`, the crash's own value. [2.51-offline]
- So, as §13.472 (-2 there too, with no session and an older build): some object's
  handle was released twice after its last reference had gone. Whose, and by
  whom, is in neither dump. How the block at `0x1aa1a3488`, on its boundary, came to
  lie among the shifted ones is not explained. [unverified]
- To name it: `tandem.ini` `handle_watch = on` (`engine/handle_watch.cpp`;
  architecture `testing.md`, "The handle watch").
