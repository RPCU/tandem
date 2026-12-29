# Time dilation

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

### 13.42 Time dilation in a shared world (2026-11-18, scripts and RTTI only)

Read from the 2.50 RTTI natives (`docs/research/data/rtti-natives-2.50.tsv`)
and the script dump; used by `scripts/tandem/Time.reds`, **not yet run in
game**. Research behind it: `coop-time.md` §1-2.

- Exactly three scopes, no render-only one: global
  (`gameTimeSystem.SetTimeDilation` / `UnsetTimeDilation` /
  `GetActiveTimeDilation` / `IsTimeDilationActive`), the local player's
  own (`SetTimeDilationOnLocalPlayerZero`, the exemption flag
  `SetIgnoreTimeDilationOnLocalPlayerZero`) and per entity
  (`gameTimeDilatable.SetIndividualTimeDilation(reason, dilation,
duration, easeIn, easeOut, ignoreGlobalDilation, useRealTime)`,
  `UnsetIndividualTimeDilation`, `HasIndividualTimeDilation`,
  `GetTimeDilationValue`, `IsIgnoringGlobalTimeDilation`; final.reds
  14724-14744). Besides them only attacks
  (`gameAttack_GameEffect.OverrideTimeDilationDriver(timeDilatable)`,
  effector drivers `Source`/`Target`, final.reds 299725-299729) follow an
  entity's time. So a host cannot show its own NPCs slowed while
  simulating them at normal speed. [2.5-untested]
- A per-entity dilation is a single slot (`UnsetIndividualTimeDilation`
  takes no reason): setting ours replaces an NPC's own (hit reactions
  `VeryStrongHit`, `MeleeLegKnockdown`, NPC Sandevistan). Vanilla slows a
  single NPC with it: `SetTemporaryIndividualTimeDilation`, 0.05 for 2.5 s
  (final.reds 525198-525204); NPC Sandevistans speed one up (factors above
  1, `AISubActionApplyTimeDilation`, final.reds 427367-427503).
  [2.5-untested]
- `GetActiveTimeDilation()` with no reason is the current global factor
  (`WeaponTransition.CalcCycleTimeDeltaFactor` reads it that way,
  final.reds 286960). [2.5-untested]
- Sandevistan lasts only while `IsTimeDilationActive(n"sandevistan")`
  (`SandevistanDecisions.ToTimeDilationReady`, final.reds 523705), and the
  scanner's state re-sets its dilation whenever none is active
  (`TimeDilationFocusModeEvents.OnUpdate`, final.reds 529164): a dilation
  that must stop slowing the world is re-set at normal speed under the
  same reason, never unset. Whether a factor of exactly 1.0 still reads as
  active is checked once at run time (Time.reds falls back to 0.999 and
  logs it). [2.5-untested]
- While any global dilation is active, NPC guns fire projectiles instead
  of hitscan (`AIWeapon.SetAttackBasedOnTimeDilation`, final.reds 173373):
  a dilation kept active at normal speed keeps that. [2.5-untested]
- The implant's world factor is a stat on the player:
  `gamedataStatType.TimeDilationSandevistanTimeScale` (read by
  `SandevistanEvents.OnEnter`, final.reds 524119-524126),
  `TimeDilationKerenzikovTimeScale` and `TimeDilationKerenzikovPlayerTimeScale`
  (`KerenzikovEvents`, final.reds 527840, 527894). [2.5-untested]
- Effect names on the Sandevistan boss's entity: `sandevistan_low_00..03`,
  `sandevistan_medium_00..03`, `sandevistan_high_00..03`
  (`DisableAllSandyEdgerunnerFxs`, final.reds 296270, 297181).
  Whether a puppet's entity has any of them is unknown; the NPC
  Sandevistan's own effect is in TweakDB/entity data not read. Try names
  with `tools/game.sh cmd time fx NAME`. [unverified]
- `GameInstance.GetSimTime` is assumed dilated and `GetEngineTime` real
  (final.reds 14148-14150); `time test` logs the ratio of the two.
  [2.5-untested]
- **First run, 2026-11-18: the game broke twice** while Time.reds ran from
  the plugin's per-frame call (RED4ext running-state update,
  `OnRunningUpdate`), outside the script tick: a crash loading a save as
  host, in the script VM about three calls deep under `TandemTime.Frame`,
  before "playing"; and a freeze right after "playing", when the work
  began (no backtrace). Suspects, most likely first, all from reading the
  code (none confirmed):
  1. `GetActiveTimeDilation()` with no dilation active answers something
     below 0.99 (0, say): `exempt` was then true on every frame, and the
     first frame set a per-entity dilation (unset, then set) on every
     remote puppet and proxy, entities moved by tandem's own movement
     controller (a hand-built engine class). Fixed: exemption only while
     `IsTimeDilationActive()` and 0 < factor < 0.99, and never on those
     entities.
  2. Engine calls made outside the script tick, and behind the loading
     screen: time system queries, `FindEntityByID`, per-entity dilation and
     effect events, while the world is being built. Fixed: the work runs
     from `TandemSystem.Tick` once the world plays; the plugin's per-frame
     call is back to `TandemPause.Frame` alone.
  3. Something else that started at "playing" on the same frame (stealth,
     takedowns): not Time.reds.

  No deadlock found: the time natives each take `Runtime::m_lock` once and
  release it before returning, never call the engine or the network while
  holding it, and nothing holds it while waiting on the game thread. No
  loop in Time.reds or `TimeBubbles::Update` can run forever.
  [2.5-untested]

### 13.40 The scanner's slow time (2026-11-19, scripts and RTTI only)

Read from the 2.50 script dump and RTTI natives for the scanner's time
bubble (`scripts/tandem/Time.reds`, `../architecture/time.md`); **not yet run
in game**. The earlier reading is `coop-time.md` §2.3.

- **One profile, no stat.** `TimeDilationFocusModeEvents.OnEnter`
  (final.reds 529099-529156) takes its factor, the player's factor, the
  curves and `applyTimeDilationToPlayer` from the TweakDB flats
  `timeSystem.focusModeTimeDilation.*`, reason `focusMode` (the
  `vehicleControlFocusModeTimeDilation` branch is overwritten right after,
  as decompiled). No stat feeds it: the 2.50 `gamedataStatType` time
  stats are the Sandevistan's, Kerenzikov's, `TimeDilationGeneric*`,
  `TimeDilationOnDodges*`, `TimeDilationOnHealthDrop*` and
  `TimeDilationWhenEnteringCombat*` (final.reds 2967-2986); the scanner's
  own stats are `ScanTimeReduction` (how long a scan takes to complete,
  `UI_PlayerScanningTime`, final.reds 198451), `ScanDepth`,
  `KiroshiPierceScanAngle`, `KiroshiPierceScanRange` and
  `KiroshiMaxZoomLevel`, none of them a speed. No script changes the
  profile, so **no perk, implant or Kiroshi optics changes how much the
  scanner slows time**: every build gets the same factor. Anything that
  slows time on a trigger does it through `SetTimeDilationEffector` under
  its own reason (§13.42), already a bubble. [2.5-untested]
- **The same in and out of combat.** `TimeDilationFocusModeDecisions`
  (final.reds 528796-528844) defines `IsPlayerInCombatState` and
  `IsPlayerLookingAtQuickHackTarget` and calls neither. It enters in vision
  mode, outside a braindance, when `enableTimeDilation` is set and
  `ShouldActivate` holds: never in vehicle state 4
  (`gamePSMVehicle.Transition`) or a takedown; with
  `enableTimeDilationOnlyEnemyOrSensorVisible`, only while
  `TargetingSystem.IsAnyEnemyOrSensorVisible` (a native, RTTI
  `0x140d66acc`) is true; else while an active vehicle is in view
  (`IsAnyActiveVehicleVisible`, `0x142ab6024`). It leaves when either
  fails (`ToTimeDilationReady`). So the slow motion comes and goes as
  enemies or sensors enter and leave the view, in combat or not. What the
  native counts as an enemy (hostile only, or any NPC) is not read.
  [2.5-untested]
- **How it slows.** `OnUpdate` (final.reds 529159-529188) sets the global
  dilation for 999 s, and only while no other dilation is active: one
  already set (ours held at normal speed, another ability) keeps it from
  setting its own. `SetTimeDilationGlobal` (final.reds 522191-522212)
  exempts the player for `focusMode` unless `applyTimeDilationToPlayer`
  (`SetIgnoreTimeDilationOnLocalPlayerZero(true)`), else the player gets
  `playerTimeDilation`. `OnExit` and `OnForcedExit` unset it with the
  profile's ease-out; `CleanUpTimeDilationEvent` leaves it while
  `Vision == 1` (final.reds 43307). The Sandevistan may start during it
  (its enter condition excepts `focusMode`, final.reds 523681).
  [2.5-untested]
- **The quickhack panel adds none.**
  `QuickhacksListGameController.SetVisibility` queues PSM bools
  `quickHackScreen` (final.reds 207262, 207281) and `HUDManager`
  `quickHackChangeTarget` (49046, 49098), through
  `PSMPostponedParameterBool` (207318); no script reads the first. The slow
  motion while picking a quickhack is the same `focusMode` one.
  [2.5-untested]
- **Reading its factor.** `GetActiveTimeDilation(reason, ignoreCurves)`
  (final.reds 53882): with `ignoreCurves` the factor asked for, not the
  eased one. Time.reds sends that as the bubble's speed. The profile's
  values were not read: the first scan of a session logs them
  (`time: our abilities 8 (world speed X)`). [unverified]

### 13.100 The physics queue while the world is paused (2026-11-21, game 2.50, exe and live process read)

Lead: a study of another co-op mod (NightCoop), facts only: while its
all-players pause is on it polls a physics object holding 256 pointers at
+0x140, each with a u32 count at +0x40 and a value at +0x80, logs the
growth, and lifts the pause briefly so physics flushes, because past some
limit the game crashes (its offsets from 2.31). Re-derived on 2.50 with
`tools/re`:

- **The physics system** is a global, not an RTTI class: address hash
  3885377886 (`0x143BFCDD8`). It has 256 scene slots: a free-slot bitmap
  at +0x08 (bit set: free), the slots ever used at +0x28, a generation
  byte per slot at +0x38, a **buffered-command queue** pointer per slot at
  +0x140, the scene pointers at +0x948. A slot id is `index | gen << 16`;
  hash 3811643879 (`0x14027D58C`) checks it (index < 0x100, generation),
  3069123790 (`0x14027D560`) returns the slot's queue, 926881634
  (`0x1403DC46C`) its scene. [2.5-static]
- **The queue** (one per scene, 0x400060 bytes, created by hash
  2330137828, `0x140A0DDAC`): entries of 0x30 bytes from +0x88, counted at
  +0x40, room for **0xFFFF** (the creation clears 0x2FFFD0 bytes); a 1 MiB
  arena for the commands' data from +0x300060, bytes used at +0x80;
  a drain count at +0x84. Every game-side write to a physics body opens
  an entry (hash 1210388152, `0x140612ED4`, 105 callers: transforms,
  velocities, simulation flags; up to 4 commands an entry, more chained in
  further entries). The append (hash 3646232200, `0x1406130B4`) is
  `lock xadd [queue+0x40], 1` with **no bound check**: past 0xFFFF entries
  it writes over the arena and then past the allocation. The arena is
  bounded (an allocation past 1 MiB returns -1 and that command is
  dropped). The drain (hash 757733474, `0x1402E2070`) applies every entry
  and zeroes both counts; the physics update calls it before each
  simulation step. [2.5-static]
- **Live, in play** (one world: slot 1; read with
  `tools/re` while scenarios ran): 0 to 230 entries at any read, the
  arena under 3 KB, about 330 drains a second (several a frame).
  [2.5-verified]
- **During a pause**: not measured on 2.50. The study saw the queue grow
  while its pause was on and drain when it lifted it, so the drain stops
  with the world; what fills it then is whatever still writes to bodies.
  tandem writes nothing while paused (its script tick stands still; the
  plugin's per-frame call only runs `TandemPause.Frame`), unless an engine
  update it drives (the puppet controller) still runs. A co-op pause has
  no time limit: it lasts while anyone keeps the pause menu open.
  [2.5-untested]
- **tandem's watch** (`plugin/src/engine/physics.cpp`,
  `scripts/tandem/Pause.reds`): behind a startup check that compares the
  append, the slot getter, the slot check and the queue's creation byte
  for byte with 2.50 (any difference: off, logged once), each frame of a
  co-op pause reads the fullest queue's count; it logs every 4096 entries
  of growth and, at 3/4 of 0xFFFF, unpauses until the count is under 1024
  (at most 10 frames) and pauses again; the end of a pause logs its peak.
  To read in game: the `physics watch:` line at the first pause, then
  `pause: over after N frames, physics backlog peaked at P` after a long
  one. [2.5-untested]
- **Game 2.51** (exe read 2026-12-09): the global (3885377886) is
  `0x145205490`; the append, the slot's queue and the slot check (3646232200,
  3069123790, 3811643879) are inlined and gone from the address list (the
  append in 356723770 `0x1406B4320`, still `lock xadd [queue+0x40]`
  unbounded; the getter and the check in 3183549718 `0x1406A3D10`). The
  queue's creation (2330137828, `0x1406A3580`) shows every offset the watch
  reads: free bitmap +0x08, used +0x28 (0x100 slots), generations +0x38,
  queues +0x140, a new queue's count +0x40, 0xFFFF entries of 0x30 from
  +0x88, the arena at +0x300060. The watch's check is six stretches of it.
  [2.51-offline]

### 13.341 The rain's wetness: the weather runtime system's moisture and puddles (2026-12-11, capstone and Ghidra of the 2.51 exe 3.0.88.65183, offline; not run)

- **Where it lives**: `worldRuntimeSystemWeather` (0x230 bytes, an
  `ISerializable`) keeps the moisture rain built up at +0x100 and the
  puddles at +0x104, floats 0..1. The script interface
  `worldWeatherScriptInterface` (0x50, `GameInstance.GetWeatherSystem`)
  holds that system at +0x40: its natives `GetRainMoisture` (hash 2502239461) and `GetRainPuddles` (1647125598) return
  `(1 − w)·value + w·override`, w at +0x120 (a quest's override weight),
  the overrides at +0x124 and +0x128; `GetRainIntensity` reads +0x108,
  `GetRainIntensityType` +0x11C. [2.51-offline]
- **How it moves**: the system's update (606740149; its vtable's slot 37
  copies two fields to the frame's settings and jumps to it) copies the
  area's rain (+0xAF4 of the settings) to +0x108, its four speeds
  (+0xAE4…+0xAF0) to +0x10C (moisture's build-up), +0x110 (the
  puddles'), +0x114 and +0x118 (their drying), the overrides (+0xAFC…
  +0xB04) to +0x120…+0x128; while its byte +0x84 is set it calls the
  integration (368513926) with the frame's time (+0x1B8): rain above 0
  adds `rain × speed × |dt|` to each, none takes `speed × |dt|` off,
  clamped to 0..1, stored back (its +0x89). Nothing else writes +0x100 or
  +0x104 in that code. So the two values are a game's own history of its
  rain: a guest that joins (or blends into the host's weather) has its
  own, and a value written there is carried on from by the next frame.
  The speeds' names are the render area settings' "Puddles and Wetness"
  (`m_moistureAccumulationSpeed`, `m_puddlesEvaporationSpeed`…, strings
  in `.rdata`, no RTTI). [2.51-offline]
- Used by `plugin/src/engine/weather.cpp` (`world.md`, "Rain"): the host
  sends its two values, a guest writes them when more than 0.02 off.

### 13.541 A change of weather: the state's name comes first, the sky minutes after; read and put as a save does (2026-12-27, capstone of the 2.51 exe, offline; not run)

- **Names**: `worldRuntimeSystemWeather` +0x90 is the index of the state it
  goes to, set at the first instant of a change; the getter Codeware's
  `GetWeatherState` calls answers with it (or an area's, +0x88, while +0x84
  is set). The state it leaves is the same block at +0xB8. A block: index,
  +0x08 the source, +0x10 the priority (0..7: a higher asked is cut to 7),
  +0x18 how long the state lasts, +0x1C the change's time, +0x20 its unit
  (1: game hours, 0: seconds). [2.51-offline]
- **How far** is the environment's (`+0x60`): a list a priority (+0x48,
  0x10 apart) of entries of 0x40: +0x10 the state's area parameters, +0x18
  the time, +0x1C the progress 0..1, +0x24 1 coming or 2 going, +0x28 the
  unit. Entries in game hours move by the clock's step, **back too**: a
  clock set 67 minutes back takes a change to its beginning, and makes the
  cycle pick a state anew. [2.51-offline]
- **Set** by index (2987664085) drops what was still going, lets the
  current state go over the time given (below 0: the transition's own, 0.25
  h when it has none) and brings the new one from 0. By name (2334794340)
  it refuses the state it goes to already, with the same source: Codeware's
  `SetWeather` cannot end a change to the state it names. [2.51-offline]
- **A save** keeps both blocks and both progresses; the load (424222380)
  sets the one, then the other, then puts each progress (3074629726; read
  by 2465669115). `engine::LaySky` does the same. [2.51-offline]

### 13.342 No lightning in the open world's weather, no bird flocks: what 2.51's data holds (2026-12-11, the archives' file list, the live RTTI dump of 2.51 and its scripts read; not run)

- **Weather**: the open world's weather states are the nine
  `24h_weather_*` (sunny, light clouds, cloudy, heavy clouds, fog, rain,
  toxic rain, pollution, sandstorm; `peer/sim`'s list), each an envparam
  (`base\weather\24h_basic\`) and at most one effect (`w_rain_effect`,
  `toxic_rain`, `e_weather_sandstorm` under `base\fx\environment\weather\`).
  No weather effect, envparam or RTTI class names lightning or thunder
  (`worldWeatherState`: durations, probability, env parameters, one
  effect); the lightning files are a weapon's, a perk's, Phantom
  Liberty's quests' (q301, q304, q305, q306: their phases' effects) and a
  sky texture of `ep1\fx\_textures\sky\`. So an open-world storm strikes
  nowhere: there is no strike to share. A name `_distant_thunder_` sits
  in the name pool; what plays it was not found. [2.51-offline]
- **Birds**: no RTTI class names a flock, a bird, a swarm or boids, and
  the archives hold no bird entity or particle besides a swallow mesh
  (`base\characters\common\base_bodies\animals\swallow\`, quest q202's
  prop) and an origami pigeon: nothing flies up from the streets. The
  animals that exist are NPCs (the cat, an iguana) or workspot props.
  [2.51-offline]

### 13.442 What holds a world still after a scene is cut: its own clock pause by source, a shop's screen's stop (2026-12-22, the 2.51 exe read offline with capstone, the scene files, the sweep's logs on instances a and c)

- **The clock pause by source.** `gameTimeSystem.SetPausedState`'s handler
  (`0x141f93850`, registered at `0x141f8e455` beside its name; the scripts
  declare it with no parameter, so its RTTI lists none) reads a byte and a
  CName off the frame and calls the system's vtable `+0x208(paused,
source)`; `IsPausedState` (`0x141f93900`) answers its `+0x210`. It is the
  quest node `questPauseTime_NodeType {pause, source}`'s pair: the pause
  is per source, and only an unpause by the same source lifts it. Called
  from a native with its two values as frame params
  (`plugin/src/engine/native_call.hpp`). [2.51-offline]
- **A scene pauses the clock by its own nodes.**
  `q101_07c_johnny_triggers.scene` holds `questPauseTime_NodeType {pause:
true, source: q101_player}` (export 98, in a `scnQuestNode`'s
  `questTimeManagerNodeDefinition`) and its unpause (export 116, defaults)
  further on. The scene system's end request (6) does not end a running
  scene (story.md §13.180): cut before its unpause, the clock stayed paused
  by `q101_player` (story-noreturn-pl: paused and V still in the scene
  6 s later; story-scene-play: "the world paused" at the next test reset).
  Whether it lifts later depends on whether the scene, still running, gets
  to its unpause (inferred). `victor_vector_default.scene` and
  `mq000_01_apartment.scene` hold no `questPauseTime` or
  `questTimeDilation` node. The test command's stop gives a played scene's
  pauses back by their sources (`scenetest.cpp` `GiveBackPauses`).
  [2.51-offline] for the files and the call, [2.51-tested] (the logs) for
  the pause left.
- **A shop's screen stops the world until its own close.**
  `VendorHubMenuGameController` sets `VendorStash` to 0 on the world and on
  the player (`SetTimeDilation` and `SetTimeDilationOnLocalPlayerZero`)
  through `RipperdocTimeDilationCallback` a second after a ripperdoc's
  screen opens, and unsets it only in its `OnUninitialize`
  (`UninitializeExtraDocData`); the shop's, stash's, wardrobe's and
  mirror's screens do the same on open and close. pair-listen-guest,
  2026-12-22, on c: the partner's pick in Viktor's talk opened his
  ripperdoc (`vendor: the shop's screen is up`, 04:52:13.04), its busy
  flags said "the world stands still" a second later (5 at 04:52:14.12),
  and its clock stopped then (2474491 s at 04:51:47.85, 2474700 s from
  about 04:52:14 at 8 game seconds a second), never to move again: the
  same 2475521 s at each of two later sessions' joins and ends, until the
  game restarted. Our stop (04:52:32.40) and a far teleport with its
  loading screen (04:52:32.94 to 04:52:40.25) took the screen from view
  (`UI_System.IsInMenu` false, `activities: out of vendor` by the
  fallback that reads it), but the thread probe counted
  `VendorHubMenuGameController.OnInitialize`×1, no `OnUninitialize`, and
  no `MenuScenario_BaseMenu.OnLeaveScenario`, through all three sessions:
  the screen was never closed, its stop never unset. Which of the two (the
  stop or the teleport) hid it is not known. The test command now closes
  a bound shop's screen first (its own `OnVendorClose`), and in a session
  a world standing still 5 s, stopped, no menu over it, with `VendorStash`
  on gets the screen's close asked and the stop unset by hand (`menu stop
left`, `Time.reds` `GiveBackMenuStop`). [2.51-tested] (the logs),
  [unverified] the repair.
- **No shipping path ends a scene.** Only the test command sends a
  request to the scene system's queue; a guest's own conversation is cut
  by the engine's own interrupts (distance, facts) when tandem moves or
  holds its V, the scene's authored interrupt branch running its own
  cleanup. The freeze never refuses a scene's quest nodes: they run
  through `scnQuestNode`'s `+0x148`, never `ExecuteNode` (story.md §13.240, §13.405), so a
  scene's unpause is never held. No teleport of ours checks for a menu
  first: the repair above covers a screen one hides in a session.
  [2.51-offline]

### 13.447 The game's own 0.05 slow motion as a loading screen or a fade to black ends (2026-12-22, the sweep's logs on instance c, 2.51)

- **When.** Every global 0.05 dilation of no reason the scripts follow on a
  guest in a day's sweep (40) began two seconds after the game hid its
  HUD's damage numbers' widget and ended as it showed it again: a frame
  (30 to 60 ms) after a save's load or a test teleport's fade, 3 s at a
  fast travel's end (until the fast travel system's
  `FastTravelLoadingScreenFinished`). Never with the HUD shown.
  [2.51-tested]
- **What sets it.** No script: no vanilla `SetTimeDilation` caller sets
  0.05 on the world (`final.reds`: the one 0.05 is
  `SetTemporaryIndividualTimeDilation`, one puppet's, 2.5 s), and no
  `IsTimeDilationActive` of a known reason answers for it, as with a
  shop's screen's 0.05 (`time.md` in architecture). Engine-side, under a
  reason not yet named. [native]
- **Two more without a name** (2026-12-26). Photo mode: 0.05 on the world,
  a tick before `IsPhotoModeActive` says so. A three-hour skip of the clock
  (`SetGameTimeByHMS`, two games): 0.02 or less within 0.03 to 1 s of it,
  for 2 s on one game and 8 s on the other, the HUD shown. [2.51-tested]

### 13.452 A frame's undilated step: `FrameInfo.details` in PreBuckets (2026-12-23, game 2.50, ride records of car-041 f1fe1d525 on two games, `time test 0.2` on the passenger)

- **Layout.** The `FrameInfo` an update group's callback is handed holds
  `details`, RED4ext's `FrameDetailedInfo { float deltaTime @0; float
timeDilation @4; }`; never null in these runs. [2.5-verified]
- **Normal time.** `details->deltaTime` equals `FrameInfo.deltaTime` (the
  world's step) on every frame: 1761 and 1799 frames, 0.0000 ms apart;
  `timeDilation` 1.0. Both differ from our clock's step between two frame
  starts by 0.10 to 0.12 ms rms (p95 0.15 to 0.17, worst 1.74).
  [2.5-verified]
- **A freeze.** On a frame of 121 to 296 ms both read 66.0 ms: the
  engine's clamp of its step, not the real time. [2.5-verified]
- **Slow motion** (`time test 0.2` for 20 s, 600 frames): `deltaTime`
  33.33 ms median while the world's step is 6.67 (ratio 0.2000),
  `timeDilation` 0.200 on every frame; 0.002 ms median from our clock's
  step (rms 0.204, worst 2.27). In and out switch from one frame to the
  next (frame 15518 at 1.0, 15519 at 0.2: world 6.559, details 32.797).
  [2.5-verified]
- **Use.** What a car copy moves by each frame (`vehicles.md` in
  architecture: `engine::EngineStep`). The two rows a record paired
  across two frames (one `seen` row a game, 0.4 and 0.7 ms off) are the
  record's, not the engine's: the draws read both in the same update.
