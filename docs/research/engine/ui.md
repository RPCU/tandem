# HUD, UI, archives, tweaks, saves, Steam, menus

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 9. HUD / UI / archives / tweaks / saves / Steam

- **inkhud override staleness** (`MAP:2407`): adding a HUD entry means replacing the whole
  `base\gameplay\gui\prototype_hud.inkhud` in your archive; every game patch makes it stale. NCO's 2024
  copy on 2.5 lacked `police`, `reaper_mq062`, `cyberware_mq062` and aimed the car HUD at a slot 2.5
  renamed. Procedure: unbundle from `basegame_1_engine.archive` (WolvenKit CLI), `convert serialize`,
  insert entry (`multiplayer_ui` after `new_phone`), `convert deserialize`, repack. 2.5's file has 72
  entries (73 with ours); the speedometer slot was renamed `BottomLeftSpeedometer`; 8 other entries
  changed contexts/margins (`1308b165`). [broken-on-2.5 if stale; rebuilt file unverified in play]
- `AsyncSpawnFromExternal` of a CLI-authored `.inkwidget` hard-crashed the client seconds after spawn;
  spawning library widgets from a game-authored file works (`6f6ed6b9`, 2.31). An `inkImage` binds an
  `.inkatlas`, never a raw xbm; ship extra content as a separate `zz_*.archive` (`1a4d06a8`).
- HUD widgets have no UI context: `navigate_up`/`proceed` never fire there; custom input actions
  appended to `UIBase` in the input_loader XML do fire in gameplay (`9fb1bfe1`). A modal on a HUD widget
  (`PushGameContext(ModalPopup)` + cursor visibility + `radialMenu` dilation) blocked typing but gave no
  cursor/freeze — a real cursor needs a menu controller (`6e1c52a6`). Never make a full-screen canvas
  interactive (soft-lock, `d6240d9d`).
- Ink coordinates: menus author at 1920×1080 (menu root is a fixed 3840×2160 virtual space on 1080p and
  1440p); `GetScreenSpacePosition` returns real display pixels (clicks were 1.333× off at 1440p);
  `GetWindowSpacePosition` is dead (`a90ef259`, `3082f066`). `ToString(inkActionName)` prints the type,
  not the value (`d22e0fe9`).
- `@addMethod/@addField/@wrapMethod` attach only to pre-compiled game classes (`d64ffe2f`); adding a field
  to a _native_ class = "constant pool error"; no `continue`; no Int64→Int32 cast; class params need
  `ref<>`/`wref<>`; a native struct event field needs a matching `public native let` (`8a50a9c1`).
- `FTLog` output reaches no collectable file and `LogChannel` needs CET → route script logs through a
  native function into your own log (`534ca258`, `4a41f34c`).
- Steam: a Steam copy launched while Steam is closed boots Steam and relaunches itself **bare**,
  dropping custom command-line args (`9788e383`). The exe's ProductVersion reads "2.5" (RED4ext says
  "2.50"); FileVersion is 3.0.80.x (`af2a3661`, `d3a04459`).
- CET was treated as incompatible: CET's ImGui overlay plus the mod's DX12 ImGui overlay on the same
  present path hard-locked the GPU (`46f61a5b`, `d014c945`). ImGui 1.92 stopped filling
  `ImDrawData::CmdListsCount` (use `CmdLists.Size`) (`75c5f080`).
- Pause: `PauseMenuBackgroundGameController.OnInitialize` queues SetMenuModeEvent then calls native
  `GetSystemRequestsHandler().PauseGame()` (can't wrap); unpause after a 0.25 s delay (`197d02ca`).
- Difficulty lives in UserSettings `/gameplay/difficulty` var `GameDifficulty`, list
  `["Story","Easy","Hard","VeryHard"]` (`858d723d`).
- TweakDBID = CRC32(name) | (length << 32) (not FNV); verify by hashing and searching
  `r6/cache/tweakdb.bin` (`31590288`). Lifepath enum {Corporate 0, Nomad 1, StreetKid 2}; a fresh save
  reads `Invalid` = 4294967295 / −1 (`9e37b8ff`).
- HUD canvas stays at authored `(0,0)` until a `to_vehicle`/`from_vehicle` animation moves it — play
  `from_vehicle` at connect or the custom HUD draws top-left (`MAP:1495-1510`).
- A HUD widget spawned on the menu root swallows all input (`MAP:189`).
- `inkWidget` parentWidget 0x168, layerProxy 0x148 (2.31 decode, `NetworkWorldSystem.cpp:769`). [2.31-only]
- WolvenKit JSON traps: entry names at `hudEntryName.'$value'`; library tree at
  `item.package.Data.File.RootChunk.rootWidget`; `HandleRefId` indirection (`MAP:2406`).
- redscript: ONE compilation unit — a single bad file (BOM, hex literal `0xFF`, Int32/Uint32 mismatch,
  missing `native func` for an RTTI method) boots the game with **no scripts**; game script dialect ≠
  redscript (`ref<T>` params, `script_ref<String>`); don't run `scc.exe` directly (pops a blocking dialog)
  (`MAP:2402,2415`, `CONTRIBUTING.md:96-123`). `import X.*` can shadow game classes.
- TweakXL skips an unresolvable record and logs it (doesn't kill the file) (`tweak:336-337`).
- Input contexts: custom `playerStateMachineInputContext.ui*Context` records with `alias
["allUIContexts"]`, `forceInputContext` names (`tweak:243-323`); Input Loader required.
- Plugin must not be symlinked (resolves its own path to find assets; failure in `Load` unloads it and
  all scripts silently vanish); first diagnostic `red4ext/logs/red4ext-*.log` (`MAP:446-464`). Install
  folder `red4ext/plugins/zzz…` to load after Codeware/ArchiveXL/TweakXL (`CONTRIBUTING.md:80-81`).
- Script validator hook: `ScriptValidator::Validate` **898639042** (CW same name) used to register RPC
  classes; 2.5 script-bundle layout from CW `b054150f`: `ScriptDefinition` 0x18→**0x40**, `ScriptClass`
  +0x20 before `functions` (parent 0x48, properties 0x50, functions 0x90, flags 0xD1), `ScriptFunction`
  0xF8 (params 0x58, flags 0xC0), `ScriptBundle` leading pointer (classes 0xD8, types 0xE8)
  (`Game/ScriptValidation.h`). [2.5-verified]
- Rendering hooks: `CRenderNode_Present_DoInternal` **2468877568** (addr: `GpuApi::Present`),
  `CRenderGlobal_Resize` **239671909** (addr: `GpuApi::ResizeBackbuffer`), `CRenderGlobal_Shutdown`
  **3192982283**; get swapchain/queue from `RED4ext::GpuApi::GetDeviceData()` + `swapChains.GetData(id)`
  (1-based id, check IsValidID/IsUsedID) — the 2.31 hand-located render context (displacement at
  present+0x1F; devices 0xC97F38, queue 0x13BC4D0) moved on 2.5 (swapchains 0xCEBF30, queue 0x14104D0)
  and crashed 1.5 s after load with nothing failing at compile time (`Game/Rendering.h`, `60a8ba47`).
  [2.5-verified]
- 2.5 `ScriptFunction` `isNative` bit at 0xC0 (unasserted); game shows at most 9 "Missing native
  function" errors (`bdeed85f`). Validator-hook crash signature on the old layout: AV reading 0x0
  313 ms after scc (`f42065f8`).
- Saves: `SaveLocksManager` lock; loading is not covered.
- Boot: `-skipStartScreen` (`MAP:200-201`). Launch args must be `--key=value` (`MAP:2399`).
- Pause menu unpause must be deferred (0.25 s) — `SetMenuModeEvent` is consumed a frame later (`MAP:719-728`).
- Steam networking: NCO uses GNS directly over UDP (port 11778), no Steam relay.

**CAMP SteamTunnel / CoopConnect** (`code/client/App/World/{SteamApi,SteamTunnel,CoopConnect,ServerHost}.cpp`,
`d639f03`, `179a6ec`; 2.31, untested)

- Uses the **game's own `steam_api64.dll`** via `GetModuleHandleW` + flat exports, no SDK link:
  `SteamAPI_SteamFriends_v017`, `SteamAPI_SteamNetworkingMessages_SteamAPI_v002`, `SteamAPI_SteamUser_v021`,
  `SteamAPI_SteamNetworkingUtils_SteamAPI_v004`, `SteamAPI_ISteamUser_GetSteamID`,
  `SteamAPI_RegisterCallback`, `…ActivateGameOverlayInviteDialogConnectString`, `…SetRichPresence`,
  `…ISteamNetworkingMessages_SendMessageToUser/ReceiveMessagesOnChannel/AcceptSessionWithUser/
CloseSessionWithUser`, `SteamAPI_SteamNetworkingMessage_t_Release`, `…InitRelayNetworkAccess`
  (`SteamApi.cpp:57-73`). [unverified on 2.5 — check the versioned export names in 2.5's DLL; no
  GOG/Epic path]
- Callbacks: a `CCallbackBase` mimic dispatched by the game's own `SteamAPI_RunCallbacks` on the main
  thread; `SteamNetworkingMessagesSessionRequest_t` id **1251**, `GameRichPresenceJoinRequested_t` id
  **337** (`{u64 friendId; char connect[256]}`, packed 8). `SteamNetworkingIdentity` (packed 8, 136 B,
  type 16 = SteamID); message_t `{data@00, size@08, conn@0C, peer@10}`. Send flags `1|32`
  (UnreliableNoNagle | AutoRestartBrokenSession).
- Tunnel: GNS UDP datagrams carried unchanged over `ISteamNetworkingMessages` (Valve relay when no direct
  path); channels guest→host **0x4350**, host→guest **0x4351**; max datagram 2048 B; guest binds a
  non-blocking UDP socket on 127.0.0.1 and the client connects to it; host keeps one loopback socket per
  guest SteamID so the real server sees distinct clients; idle 120 s → closed; worker thread detached
  (a joinable one `std::terminate`s at game exit), 1 ms sleep. Windows reports ICMP port-unreachable on
  the next `recvfrom` → `WSAIoctl(SIO_UDP_CONNRESET, FALSE)` (`2f3dfae`). Under Proton, Windows-socket
  semantics come from Wine — untested.
- Embedded server: `Server.Loader.exe` started outside `red4ext\plugins` (RED4ext would load its DLLs),
  suspended + `CREATE_NO_WINDOW`, in a Job object with `KILL_ON_JOB_CLOSE`, needs .NET 8 runtime.
- Invite: `--online --steamhost=<SteamID64> --coopjoin` or `--ip= --port=`; rich presence keys
  `connect`/`status`.

### 13.25 The main menu and the pause menu, for a co-op entry (2026-11-18, read in final.reds, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/vanilla/final.reds` (2.50).
All [2.5-untested]: written into `scripts/tandem/Coop.reds`, not yet seen
in game.

- Both menus are `gameuiMenuItemListGameController`s (`:275489`): a
  `ListController` (`m_menuListController`) fed `PauseMenuListItemData`
  (`:275579`: `label`, `eventName`, `action: PauseMenuAction`, `:7937`).
  `ShowActionsList` (`:275561`) clears the list, calls the subclass's
  private `PopulateMenuItemList`, appends Quit (`UI-Labels-CloseGame`) when
  `CanExitGame`, and refreshes. `PopulateMenuItemList` does not clear by
  itself (NCO 7b4c9531). A subclass of `PauseMenuListItemData` pushed into
  the list shows its `label` like the vanilla items.
- Main menu: `SingleplayerMenuGameController` (`:385861`):
  `PopulateMenuItemList` (`:386507`: Continue as `PauseMenuAction.QuickLoad`
  when `m_savesCount > 0`, New game `OnNewGame`, Load game `OnLoadGame`,
  Settings, Credits), `HandleMenuItemActivate` (`:386636`: QuickLoad →
  `LoadModdedSave(0)` or `LoadLastCheckpoint(false)`; other items spawn
  their `eventName` on `m_menuEventDispatcher` in the base, `:275520`),
  `OnGlobalRelease` (`:386533`: `back` → `OnBack`, the quit prompt),
  `ShowActionsList` (`:386483`: the save preview tooltip hangs on the
  list's index 0, `OnContinueButtonEnter`). NCO wrapped the same two
  methods with `ref<PauseMenuListItemData>` (facts only).
- Pause menu: `PauseMenuGameController` (`:340290`): `PopulateMenuItemList`
  (`:340378`), and its own `OnMenuItemActivated` (`:340451`, a switch on
  the action; it does not call `HandleMenuItemActivate`); Exit to main menu
  is `PauseMenuAction.ExitToMainMenu` → `GotoMainMenu`. Its back key is not
  handled in `OnGlobalRelease` (the menu scenario's `OnBack`): whether
  handling `back` there keeps the pause menu open is to see.
- Text input: the game has no script text field; Codeware's
  `GenericMessageNotification.ShowInput(controller, title, message, type)`
  is the game's message popup (`:273144`, `generic_fullscreen_message_notification`)
  with Codeware's `HubTextInput` in it, upper case; the token's
  `GenericMessageNotificationCloseData` carries `result` and Codeware's
  `input`. The vanilla benchmark results screen shows the same popup from a
  pre-game menu (`:328896`), so it should work in the main menu. To check:
  that typing a letter bound to `cancel` (C) does not close it.
- A menu's own clock: delayed callbacks stand still while the world is
  paused (§ Pause), and our system does not tick in the main menu; a
  looping `inkAnimProxy` (`loopInfinite`, `inkanimLoopType.Cycle`,
  `OnStartLoop` callback, the way Codeware's text input ticks) runs in
  menus whether the world is paused or not.
- The menu's ink space is 3840 × 2160 whatever the screen (NCO a90ef259):
  the status panel is placed top right with margins in that space; a
  full-screen interactive widget would take the menu's input (NCO d6240d9d),
  so the panel is never interactive.

### 13.130 A new game from the main menu, and a fresh V's first moments (2026-11-21, read in final.reds, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/vanilla/final.reds` (2.50).
All [2.5-untested] unless tagged otherwise.

- The main menu's New game is the item `OnNewGame` (`:386515`), an event
  on `m_menuEventDispatcher` like Load game's `OnLoadGame`. The pre-game
  scenario's `OnNewGame` (`:376634`) closes the sub-menu and switches to
  `MenuScenario_ExpansionNewGame` when `IsAdditionalContentEnabled(n"EP1")`
  (the "start from the beginning or at Phantom Liberty" choice, whose
  `OnAccept` goes on to `MenuScenario_Difficulty`, `:378373`), else
  straight to `MenuScenario_Difficulty` (`:376639`); then the lifepath,
  body, attributes and summary screens (`BaseCharacterCreationController`s:
  `DifficultySelectionMenu` `:363336`, `CharacterCreationBackstorySelectionMenu`
  `:363544`, `characterCreationSummaryMenu` `:363107`). The summary's
  `OnOutroComplete` (`:363291`) calls `FinalizeState()` and
  `GetSystemRequestsHandler().StartNewGame(state)` (`:363294`): the new
  world loads from there. Backing out returns to `MenuScenario_SingleplayerMenu`
  (`:374022`), a new `SingleplayerMenuGameController`.
- So a session chosen before the event (`TandemNative.StartHost` / `Join`,
  kept in the plugin until a game loads) is still chosen when the new
  world attaches its player, as for a load. That `IsPreGame()` is false at
  that attach (`TandemSystem.OnPlayerAttach`), as after a load, is [I]: to
  see in game.
- Vanilla's fast travel takes every gameplay restriction off first:
  `FastTravelSystem.PerformFastTravel` (`:50415`) calls
  `PlayerGameplayRestrictions.RemoveAllGameplayRestrictions` (`:179037`:
  `RemoveStatusEffectsWithTag(target, n"GameplayRestriction")`), then
  `TeleportToNode` and `SetFastTravelStarted` (`UISystem.NotifyFastTravelStart`,
  `:50332`). A restriction tagged `BlockFastTravel` is itself a fast travel
  lock (`OnGameplayRestrictionAdded` → `ChangeFastTravelSystemState`,
  `:179061`). That the fast travel's loading screen also covers a plain
  `TeleportationFacility.Teleport` to a position (no node) and ends once
  the world there has streamed in is [I]: tandem's arrival relies on it.
- What a new V's first minutes hold is quest data, not script: the
  lifepath openings (`q000` phases: a scene, the lifepath's items, the
  restrictions the scene puts on V, its interiors) run from the gamedef's
  root quest as the world starts. Which nodes run before the player's
  attach, and so before any script can hold them, is [native]. The
  prologue (q000 to q005) is also the Watson lockdown (§13.112). A
  Phantom Liberty start (`SetIsExpansionStandalone`) is another gamedef
  (`ep1_standalone`, §7) with Songbird's opening holocall, which froze a
  fresh character in the campaign fork on 2.31 (§7). [2.31-only]

### 13.446 The New Game's pages, taken by their own controllers (2026-12-22, read in 2.51's scripts, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/game/final-2.51.reds`.
All [2.5-untested] (read from 2.51's scripts; not run in game).

- Each page is a menu of its own scenario, chained by `OnAccept`:
  `MenuScenario_ExpansionNewGame` (`:388189`) → `_Difficulty` (`:388167`)
  → `_LifePathSelection` (`:386406`) → `_BodyTypeSelection` (`:386431`) →
  `_CharacterCustomization` (`:386792`) → `_StatsAdjustment` (`:387284`) →
  `_Summary` (`:388145`), whose `OnAccept` hides the menus. Leaving the
  main menu's scenario closes `singleplayer_menu` (`:383031`): its
  controller, and the co-op menu's command tick, are gone on these pages.
- Their controllers all extend `BaseCharacterCreationController`
  (`:275143`), whose `NextMenu` spawns `OnAccept` (`:275204`) and whose
  `OnInitialize` every page calls first (`super.OnInitialize()`).
  `characterCreationBodyMorphMenu` is also the mirror's in game
  (`MenuScenario_CharacterCustomizationMirror`, `:340919`):
  `IsPreGame()` tells them apart.
- What each page's own button does: Phantom Liberty's start choice
  `SetIsExpansionStandalone(false)` then `NextMenu` (the base game,
  `OnPressBaseGame`, `:364139`); difficulty `SetDifficulty(gameDifficulty)`
  (private, it calls `NextMenu`, `:367475`), its four buttons
  `Story`, `Easy`, `Hard`, `VeryHard` in that order (`:367379`: the second
  is the game's "Normal"); lifepath `SetLifePath(t"LifePaths.Nomad" |
.StreetKid | .Corporate)` then `SpawnEvent(n"OnAccept")` (`:366662`);
  body `SetIsBodyGenderMale`, `SetIsBrainGenderMale`, `OnAccept`
  (`:368469`), the page having set the lifepath's attribute preset as it
  opened (`SetAttributePreset`, 7 points to spend); appearance
  `ConfirmCustomizedCharacter` (public, `NextMenu` before a game,
  `:378704`); attributes `NextMenu` (`SaveChanges`, then its outro,
  `:370904`; no check of unspent points: the confirmation popup is the
  button's); summary `NextMenu`, which does nothing while
  `WaitForRunningInstalations()` (`:363926`), else its outro, whose end
  calls `FinalizeState` and `StartNewGame(state)` (`:363944`).
- No page has a default chosen on PC (the cursor picks): the test command
  `coop newv next` (`scripts/tandem/NewGameTest.reds`) takes the base
  game, the second difficulty, Nomad, male, the preset shown and the
  lifepath's attributes.

### 13.37 Phantom Liberty: the game's own check (2026-11-19, read in final.reds, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/vanilla/final.reds` (2.50).
[2.5-untested]: used by `TandemCoop.ReportExpansion` (`scripts/tandem/Coop.reds`).

- `inkISystemRequestsHandler` (`:272564`) has `IsAdditionalContentOwned`,
  `IsAdditionalContentEnabled`, `IsAdditionalContentInstalled` and
  `IsAdditionalContentReleased` (`:272710`…), each taking the content's
  `CName`; the expansion is `n"EP1"`.
- The main menu's banner (`SingleplayerMenuGameController.UpdateExpansionBannerState`,
  `:386130`) reads Enabled → `ExpansionStatus.Downloaded`, else Owned →
  `Owned`, else `Available`; the logo switches on
  `IsAdditionalContentEnabled(n"EP1")` (`:340342`, `:386952`), as do the
  in-game checks (`:363555`, `:370086`, `:376636`). Enabled is the test
  the game itself uses for "this game has Phantom Liberty".
- The handler is reached from any `inkIGameController` or
  `inkMenuScenario` (`GetSystemRequestsHandler`, `:56686`, `:273464`);
  Codeware adds `GameInstance.GetSystemRequestsHandler()` (a new
  `inkMenuScenario`'s), usable from a scriptable system.
- RTTI 2.50 (`data/rtti-natives-2.50.tsv`): `IsAdditionalContentOwned`
  `0x142790df8`, `IsAdditionalContentEnabled` `0x140fa5744`.
- To see in game: that it answers true in the main menu already, and false
  with the DLC unticked in the store's client.

### 13.39 Pings, tags, reveals and waypoints, for comms (2026-11-19, read in final.reds, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/vanilla/final.reds`
(2.50). All [2.5-untested]: written into `scripts/tandem/Comms.reds`
(docs/architecture/comms.md), not yet seen in game.

- **The cut multiplayer's ping.** `gamedataMappinVariant` keeps
  `CPO_PingDoorVariant` 143, `CPO_PingGoHereVariant` 144,
  `CPO_PingLootVariant` 145 next to `CPO_RemotePlayerVariant` 146
  (`:1319`); `gamedataPingType` (`:5539`: Device, Door, Elevator, Junction,
  Location, Loot, Trap) names `PingTypes.*` records (`Ping_Record`:
  `WorldIconName`, `MinimapIconName`, `VoTriggerName`, `:397255`). The
  input was `MP_TriggerPing`, released outside focus mode
  (`PlayerPuppet.OnActionMultiplayer`, `:40546`), into the native
  `PingSystem.TriggerPing` (`:248036`, a replicated system with
  `IsPingSystemEnabled`); its mappin class `gamemappinsPingSystemMappin`
  draws from `multi\gameplay\gui\widgets\world_mappins\pingsystem_mappin.inkwidget`
  (`:398585`). tandem uses none of it but the variant
  `CPO_PingGoHereVariant` (never registered in single player: UI wraps on
  it touch no vanilla marker). Whether `MP_TriggerPing` is bound in 2.50's
  single-player input contexts, and whether the `multi\` widgets ship, is
  not known.
- **The scanner's tag.** `FocusModeTaggingSystem` (`:108750`) listens to
  `TagButton` on the player from attach (`Register`,
  `RegisterInputListenerWithOwner`, `:108839`) and acts only in focus mode
  (`OnActionWithOwner` checks `PlayerStateMachine.Vision == 1`, `:108960`):
  outside the scanner the key is the game's but unused by it.
  `TagObject(target)` / `UntagObject(target)` / `UntagAll()` (private,
  `:108846`) do the work: `ScanningController.TagObject`, a
  `RevealObjectEvent` (reason `tag`), the scanner blackboard's
  `LastTaggedTarget`, `HUDManager` (`TagStatusNotification`) and the
  `TaggedObjectsList` blackboard. Everything else tags through
  `GameObject.TagObject` (`:12873`: a queued `TagObjectRequest`, checked
  by `CanBeTagged`); `CanTag` needs the `HasCybereye` stat and no
  `GameplayRestriction.NoScanning`. Wrapping the three private methods
  catches every tag; applying a partner's through an added method calls
  the same private ones synchronously.
- **Reveals with a lifetime.** `RevealObjectEvent` (`:104459`: `reveal`,
  `reason` = `gameVisionModeSystemRevealIdentifier {sourceEntityId,
reason}`, script field `lifetime`) goes to `GameObject.RevealObject`
  (`:104032`), which removes itself after `lifetime` when it is > 0
  (`RemoveRevealWithDelay`). The automatic tagging perk reveals a noticer
  this way for 15 s (reason `AutomaticTagging`, `:40840`).
- **The Ping quickhack.** `PingSquadEffector` (`:315552`): `ActionOn` reads
  the squad (`AISquadHelper.GetSquadmatesID` into `m_squadMembers`) and
  `MarkSquad(mark, root)` applies or removes the ping status effect
  (`GetPingLevel`) on each member; the effects with the gameplay tag
  `Ping` are what `RefreshPingEffector` refreshes (`:315815`). Devices
  come from `EffectExecutor_PingNetwork` (`:492950`) as network links
  (`RegisterPingNetworkLinkRequest`), the beams. The remaining time:
  `StatusEffect.GetRemainingDuration` (`:83702`) of the root's effect
  tagged `Ping`.
- **Mappins.** `MappinSystem` (`:51096`): `RegisterMappin(data, position)`,
  `RegisterMappinWithObject(data, object, slot, offset)` (the mappin
  follows the entity), `UnregisterMappin`, `GetManuallyTrackedMappinID`
  (the world map's custom pin is that one, `CustomPositionVariant`: the
  autodrive code unregisters it so, `:216600`). `MappinData` (`IMappinData`)
  has `scriptData: MappinScriptData`, a scripted subclass allowed
  (vanilla's `GameplayRoleMappinData`, `:205649`), read back with
  `IMappin.GetScriptData()`. Icons: `MappinUIUtils.MappinToTexturePart`
  (`:276382`) maps a variant to a part of the mappin atlas (`quest`,
  `dynamic_event` for the custom pin, `car`, `Hit`, `Use`, `resource`,
  `failed_crossing`…); each controller sets it in `UpdateIcon`
  (`QuestMappinController` in the world, `MinimapPOIMappinController`,
  `BaseWorldMapMappinController` `:276215`), so a wrap that runs after it
  can set another part by the mappin's script data. Which of those parts
  read well as a ping's icon is for the eye.
- **Look-at.** `TargetingSystem.GetLookAtObject(instigator, withLOS,
ignoreTransparent)` and `GetLookAtPosition` (`:108382`); the camera's
  forward `CameraSystem.GetActiveCameraForward` (`:174229`).
- **What a ping picks** (2026-12-24, read, not run). The scanner's tag
  (`FocusModeTaggingSystem.OnActionWithOwner`): the scanner's own target,
  else `GetLookAtObject(owner, true, true)`, else, already revealed,
  `GetLookAtObject(owner, false)`; no angle in the scripts. The cut
  `PingSystem.TriggerPing` (2.50: 0x142e21e7c, its work 0x142e218cc) takes
  the camera's place and forward, queries the segment 100 m along it
  (0x14046ebdc, read as a physics ray) and pings only on a hit: no angle or
  radius among what it passes. Whether the native `GetLookAtObject` has a tolerance
  of its own is not read. `GetObjectClosestToCrosshair` (a query, with an
  angle) is the weapons' and takedowns' call, no ping's.
- **UI sounds** played with `GameObject.PlaySoundEvent(player, name)`
  (2D): the map's own `ui_menu_map_pin_created` / `ui_menu_map_pin_on`,
  `ui_hacking_access_granted`, `ui_hacking_close`, `ui_phone_sms`,
  `ui_jingle_chip_malfunction` all occur in vanilla calls; how each sounds
  as a ping is for the ear.
- **The quickhack panel's list** (for "Mark target", 2026-11-19, read, not
  run). Each target builds its own list in `SendQuickhackCommands`:
  - `ScriptedPuppet` (`:23719`: `GetAllChoices`, then
    `TranslateChoicesIntoQuickSlotCommands` against
    `RPGManager.GetPlayerQuickHackListWithQuality`, the deck's programs);
  - `VehicleObject` (`:88238`) and `Device` (`:100092`): `GetRemoteActions`,
    then `QuickHackableHelper.TranslateActionsIntoQuickSlotCommands`.

  Each sends one `RevealInteractionWheel` (`:118949`: `lookAtObject`,
  `commands: [QuickhackData]`, `shouldReveal`) to the UI. There
  `QuickhacksListGameController.OnQuickhackStarted` (`:206512` class)
  populates the list from `commands` (`PopulateData`). If `commands[0]`
  has `m_noQuickhackData` (no program at all: `LocKey#42171`), the list is
  hidden for the "no quickhacks" page.

  `QuickhackData` (`:106119`) is a plain script class. The list item reads
  `m_title`, `m_icon` (a TweakDB id, through `RequestSetImage`),
  `m_category` (guarded by `IsDefined`), `m_cost`, `m_costRaw`, `m_type`.
  Choosing an entry calls `ApplyQuickHack(shouldUseUI)`: the accept
  animation, then `QuickSlotCommandUsed { action = m_action }` queued to
  `m_actionOwner`. That action is what uploads, costs RAM and can trace.
  `ApplyQuickhackSelection` sends the target a `QHackWheelItemChangedEvent`
  carrying the entry, whose `m_action` the target reads for area-hack
  previews (`:105969`). An entry with no action is safe once those two are
  bypassed.

  The Ping program's own record, for an icon: `QuickHack.FreePingHack`
  (`ObjectActionUI().CaptionIcon().TexturePartID()`, `HackCategory()`).

- **The quickhack indicator over a target** (for a partner's quickhacks,
  2026-11-19, read, not run).
  - A device's upload and duration are role mappins of its
    `GameplayRoleComponent`: `QuickHackVariant` (`Mappins.DeviceMappinDefinition`)
    and `Zzz15_QuickHackDurationVariant` (`Mappins.DeviceMappinHackDurationDefinition`,
    `:102631`). They are toggled from `UploadProgramProgressEvent`
    (`:102495`: state, `progressBarType` UPLOAD or DURATION, `duration`,
    the action's interaction icon).
  - A vehicle registers one itself (`VehicleComponent.CreateQuickHackMappin`,
    `:94765`): `Mappins.InteractionMappinDefinition`, `QuickHackVariant`,
    a `GameplayRoleMappinData` as script data (`m_textureID`,
    `m_duration`, `m_progressBarType`, `m_progressBarContext` QuickHack,
    `m_visibleThroughWalls`), on `GetQuickHackIndicatorSlotName()`, which
    every `GameObject` has (`:13308`).
  - The widget is `QuickHackMappinController` (`:398821`): `OnIntro` sets
    the icon on `iconWidget` and `m_iconWidgetActive`; `UpdateView` reads
    `m_data.m_action.m_IsAppliedByMonowire` for the upload state, so an
    entry with no action must not reach it; the bar `m_bar` is scaled by
    the private `OnStatsDataUpdated(progress)`, which a stat pool listener
    calls. An added method can call it to drive the bar from elsewhere.
- **Player colours on ink** (for the identity colour):
  `inkWidgetRef.SetTintColor(widget, HDRColor)`, as `polish` does for the
  marker's icon.

### 13.80 Vendors: what the shop's screen is bound to, from a proxy (2026-11-19, read in final.reds, not run)

Line numbers are `~/.cache/tandem/ref/gamescripts/vanilla/final.reds`
(2.50). All [2.5-untested]: written into `scripts/tandem/Vendors.reds`
(docs/architecture/progression.md, "Vendors"), not yet seen in game.
§13.38.5 has the economy around it.

- **The screen is bound to an entity, found by id.**
  `UISystem.RequestVendorMenu(data: VendorPanelData, opt scenarioName)`
  (`:50115`) takes `VendorPanelData.data: VendorData {vendorId: String,
entityID, isActive}` (`:203110`). The only script caller is the drop
  point (`DropPoint.OnOpenVendorUI`, `:202557`: its own record path and
  entity id). It enters `MenuScenario_Vendor` (`:378671`):
  `vendor_hub_menu`, then `fullscreen_vendor` (`OnSwitchToVendor`) or
  `ripperdoc` (`OnSwitchToRipperDoc`); `OnVendorClose` (`:378716`) goes
  back to idle.
- `VendorHubMenuGameController` (`:387764`) takes the panel data in
  `OnSetUserData` (`:387832`), wraps it in a `VendorUserData` and calls
  `VendorDataManager.Initialize(player, entityID)`; it shows the
  ripperdoc's tabs when `vendorObject.IsRipperdoc()` (`:387882`). The
  trade screen (`FullscreenVendorGameController.OnSetUserData`,
  `:403966`) and the ripperdoc's (`:226226`) do the same.
  `VendorDataManager.Initialize(owner, entityID)` (`:230039`) is
  `GameInstance.FindEntityByID` → `m_VendorObject`, then
  `MarketSystem.GetVendorID(object)` (the character record's `VendorID()`,
  `:130447`) and `MarketSystem.OnVendorMenuOpen(object)`. Nothing reads
  `vendorId` but the drop point's: **the entity decides**, and it must be
  in the world (a null object breaks the screen).
- **The vendor is per entity, per save.** `MarketSystem.m_vendors` is
  persistent (`:130219`), found by `GetVendorHashMap(EntityID)` (native,
  `:130212`); `GetOrAddVendor` (`:130292`) adds one for any object whose
  record has a vendor id (`AddVendor`, `:130308`: `SetPersistentID` of the
  object). `OnRestored` (`:130234`) maps each back by the entity of its
  persistent id. So a vendor of the world (the same NPC in every game,
  under an entity id of its own in each on 2.50: `TandemVendors.IdOf`,
  `progression.md`) is one vendor in each game's own save, and opening the screen on
  **our own** entity of that id is our own stock, prices and sold items.
  `Vendor.OnVendorMenuOpen` (`:130818`) counts a first ripperdoc visit (the
  fact `number_of_ripperdocs_visited`, in our own quest system), fills the
  vendor object's inventory from the stock (`FillVendorInventory`) and
  rescales its items to our V's stats.
- **The buyer is always our V.** `Vendor.PlayerCanBuy` (`:130878`) checks
  each ware's generation and availability prereqs against `GetPlayer`
  (the street cred gates); `GetItemsForSale(checkPlayerCanBuy)`
  (`:130719`). `MarketSystem.IsAccessible(player, vendorID)` (`:130327`:
  the vendor record's `AccessPrereqs`) has no caller in the scripts: the
  scenes gate an NPC's shop natively. We ask it before we open one.
- **A proxy would make a vendor in the save.** `NPCPuppet.OnGameAttached`
  (`:125518`) calls `PrepareVendor` (`:125370`) for every NPC that is not
  crowd: a queued `AttachVendorRequest` (its record's vendor id) that
  `MarketSystem.OnAttachVendorRequest` (`:130471`) answers with
  `GetOrAddVendor(owner)`. For a tandem proxy (a dynamic entity) that is a
  new persistent entry under a dynamic id at every spawn.
  `OnDeattachVendorRequest` (`:130476`, from `RemoveVendor` on detach) also
  goes through `GetOrAddVendor`, so a detach of an entity that never had a
  vendor makes one. Both are private methods of a scriptable system: a
  `@wrapMethod` skips them for our proxies (the dynamic entity system's tag
  `Tandem.Proxy`, Codeware `DynamicEntitySystem.IsTagged`) and for a
  dynamic entity with no vendor on detach.
- **What a vendor NPC is.** `ScriptedPuppet.IsVendor()` (`:20861`) and
  `GetVendorType()` (`:20869`) read the character record's `VendorID()`;
  the vendor record's `LocalizedName()` is the shop's name.
- **Vending machines are the buyer's world.** `VendingMachine.OnDispenceItemFromVendor`
  (`:201573`) checks `GetPlayer`'s money; `MarketSystem.OnDispenseRequest`
  (`:130531`) takes the price from `GetPlayer` and the vendor drops the
  item in front of the machine with `LootManager.SpawnItemDrop`
  (`:131602`): an item drop of that game's world, for that game's V. Their
  vendors are not saved (`m_vendingMachinesVendors`, `:130220`).
- To see in game: the screen opening on a hidden, brain-off copy of the
  vendor (its inventory filled while hidden); a ripperdoc's tabs; that no
  vendor entry appears for a proxy (the list's size before and after a
  session, `cmd vendor`); `IsAccessible` for a vendor the save has not
  reached.

### 13.163 A call of the game's, for a contact that is no journal entry (2026-11-28, Ghidra of 2.50, final.reds)

- `PhoneSystem.OnTriggerCall(questTriggerCallRequest)` (F:230213) takes
  any contact name: it plays `ui_phone_incoming_call` (or
  `ui_phone_initiation_call` when the player calls), writes
  `UI_ComDevice.PhoneCallInformation` and the `phonecall_A_with_B` fact.
  `NewHudPhoneGameController.OnPhoneCall` and `IncomingCallGameController`
  find the contact by `GetIncomingContact`: the journal's contacts whose
  `GetId()` is the name; none found, the widget has no name. [2.5-verified]
  (final.reds)
- `gameJournalContact` (0xD8; `name: LocalizationString` +0xA0, `type`
  +0xC8, `avatarID` +0xCC, `isCallableDefault` +0xD5; `id` +0x40 of
  `gameJournalEntry`) is not abstract in RTTI. Its `GetLocalizedName`
  (`0x141193f7c`) returns the name's text at +0xA8 as it is, and
  `GetAvatarID` (`0x141194020`) the TweakDBID at +0xCC, when the journal
  manager's check passes (none given: always). So an instance made at run
  time with a name and an avatar is a contact the call UI draws.
  [2.5-verified] (Ghidra; in game: `phone-holocall-ring`, to run)

### 13.460 The pictures a phone contact can show (2026-12-24, the game's archives and TweakDB of 2.51)

- A contact's picture is a `UIIcon` record by id (`avatarID`, §13.163):
  `InkImageUtils.RequestSetImage` takes any, not only `PhoneAvatars.*`.
  [2.51-static]
- `base\gameplay\gui\common\icons\avatars\avatars0.inkatlas` to `avatars2`:
  one part per contact, all named after the story's people, brands or signs
  (`ncpd`, `betting`, `restricted`, `unknown`…); none for V, of either body.
  [2.51-static]
- `UIIcon.WardrobeOutfitSilhouette` (its record, `atlasPartName` and
  `atlasResourcePath` are in 2.51's TweakDB): what the wardrobe puts in an
  outfit's slot (`UpdateIcon`, an item's empty image). Its look at a
  caller's size: [to-see].

### 13.461 A map marker asked for while the mappin queue is full is lost, with an id (2026-12-24, the 2.50 and 2.51 exes read with capstone, not run)

- **One queue for every request**: `MappinSystem.RegisterMappin`,
  `RegisterMappinWithObject` and `UnregisterMappin` (natives `0x140DD07C8`,
  `0x140DD0984`, `0x141311938` on 2.50) make a request object and push it
  on a bounded queue of 4096 slots in the system (+0x2C0 on 2.50; the push
  `0x1409B7438`, inlined on 2.51, the pop there `0x141FAB3D0`). [2.51-offline]
- **Full: dropped, unsaid.** The push answers false, no caller looks, and
  the register returns the id it made all the same: an id of non-zero value
  proves nothing, and a marker taken off may stay. The queue is emptied
  later: `GetMappin(id)` has nothing in the same tick. [2.51-offline]
- **When**: a save loading with many map mods; fast travel points, asked
  for last, go missing (the page of Map Waypoint Bug Fixes, Nexus 32175
  v1.2.1, read 2026-12-23). [unverified]
- Its other finding: marker controllers are pooled and update on job
  threads; a `wref` to a destroyed mappin reads as defined in
  `UpdateTrackedState`, and a call on it crashes; in `UpdateIcon` the
  mappin is bound. [unverified]
- Used: `Objectives.reds` (`story::PinLost`: asked again after 1, 2, 4,
  8 and 16 s; one taken off is looked for 30 s more, `TakeOff`).

### 13.525 The routes on the minimap and the world map: a line widget each, two of them one yellow (2026-12-26, 2.51's widget files and scripts read)

- **Who draws them**: the engine, no script. `gameuiMappinsContainerController`
  (the minimap's `MinimapContainerController` and the map's
  `WorldMapMenuGameController` are ones) holds an `inkLinePatternWidget`
  reference per route: `gpsQuestPathWidget` (+0x198),
  `gpsPlayerTrackedPathWidget` (+0x1B0, what is tracked by hand),
  `gpsDelamainPathWidget` (+0x1C8), `autodrivePathWidget` (+0x1E0, the
  minimap's alone). Codeware declares them for scripts. [2.5-verified offline:
  the SDK's RTTI, the widget files]
- **Their colour** is a style binding of the widget (`tintColor`), in
  `base\gameplay\gui\widgets\minimap\minimap.inkwidget` and
  `base\gameplay\gui\fullscreen\world_map\world_map.inkwidget`: the
  quest's and the tracked-by-hand one both `Mappin.IconColor` (so the
  player's own map pin beside a tracked quest is the quest's yellow too: seen
  with a partner's, `pair-follow-waypoint` 2026-12-26), Delamain's
  `MainColors.Purple`, autodrive's `Mappin.IconColor` in the state
  `Autodrive`. All sit under the same styled parent, so any of them can be
  bound to any of these (`inkWidget.BindProperty`). [2.5-verified offline]
  [unverified in game: that nothing binds them again]
- The line on the road in the world is another thing: an effect
  (`gamegpsSettings` `lineEffectVehicle`), untouched.
- Used: `Route.reds`.
