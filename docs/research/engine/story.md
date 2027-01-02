# Quests, facts and scenes

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 7. Quests / facts / scenes (campaign fork + NCO)

Full detail: `cpmp/notes-campaign.md`. CAMP was built on **2.31** (RED4ext 1.30.0, Codeware 1.20.5,
ArchiveXL 1.27.1, TweakXL 1.11.4, redscript 0.5.31, Input Loader 0.2.3; `tools/campaign/BuildInstaller.ps1:21-31`)
and is **untested in game** — `docs/MISSIONS.md` test-notes table is empty and `docs/CAMPAIGN.md:249-252`
leaves open whether a scene node run outside its phase plays the scene. Paths below relative to `campaign/`.

**Architecture** (`docs/CAMPAIGN.md:34-60`): host-authoritative; first player in the lobby = host; the
host's game runs every quest; guests start a **quest-free world** ("a running quest cannot be stopped,
only prevented from starting", `:43-49`) and mirror journal + facts (script), "what you see/hear" quest
nodes (native QuestMirror), tracked objective, scene tier/position, NPC health/death; dialog choices are
voted, the winner applied by synthetic key presses. Guests start New Game with
`SetIsExpansionStandalone(true)` so the game loads `ep1\quest\ep1_standalone.gamedef`, replaced by a
quest-free gamedef (`zz_CampaignCoop_GuestStart.archive`, from NCO `9e1832f`)
(`code/assets/redscript/Plugins/CampaignLobby.reds:1021,1165`). [unverified on 2.5]

- "In game" detection: Codeware `Session/Ready` with `GameSessionEvent.IsPreGame() == false`; the main
  menu is a world with a player ~8 s after launch so `OnWorldAttached`/`OnPlayerAttach` fire there too
  (`CampaignLobby.reds:106-121`, `9a1e671`). Codeware 2.5 still has these. [2.5-verified API]
- Lobby state lives in a Codeware **ScriptableService** — ScriptableSystems don't exist at the main menu
  (`CampaignLobby.reds:97-99`).

**Running quest nodes on a guest (QuestMirror)** (`code/client/App/World/QuestMirror.cpp`, `7f88bec`)

<!-- prettier-ignore -->
| Hash | Use | Signature | Tag |
| --- | --- | --- | --- |
| **3227858325** | `QuestPhaseInstance::ExecuteNode` — hooked on host (record), called on guest (replay) | `u8 (PhaseInstance*, questNodeDefinition*, QuestContext&, const QuestNodeSocket& in, DynArray<QuestNodeSocket>& out)` (`:67-72`) | [2.5-verified] = CW `QuestPhaseInstance_ExecuteNode`, `CW Red/QuestsSystem.hpp:286-292` |
| **3144298192** | `QuestsSystem::CreateContext` | `void* (QuestsSystem*, QuestContext*, i32, i8, i32, i32)`, called `(sys,&ctx,1,0,-1,-1)` (`:63-65,348`) | [2.5-verified] same call in `CW App/Quest/QuestPhaseExecutor.hpp:31` |

- Layouts (identical to CW, [2.5-verified]): `QuestsSystem+0x60` SharedSpinLock (hold while executing),
  `+0x68` `Handle<questPhaseInstance>` root phase, (CW: `+0x78` NodePathHash map, `+0xF8` `FactManager*`);
  `questPhaseInstance+0x30` `Handle<questQuestPhaseResource>`, `+0x40` `Handle<questGraphDefinition>`
  (CW: +0x70 NodePath, +0x80 NodePathHash, +0x88 children, +0x98 handlers; `ExecutePath` vfunc +0x120);
  `QuestContext` size **0x340**, `phaseStack` (DynArray<questPhaseInstance*>) @0xF8, `nodeID` u16 @0x108,
  `QuestPhaseContext` @0x110 (size 0x230: vtbl, game@08, prefabLoader@30); `QuestNodeSocket{CName name;
u8 unk08}` (`QuestMirror.cpp:21-61`).
- Replay recipe (= CW `QuestPhaseExecutor::ExecuteNode`): lock `sys+0x60`, zero a QuestContext,
  CreateContext, push root phase on `phaseStack`, ExecuteNode(root, node, ctx, socket, out), clear stack.
  CAMP passes the recorded input socket name (CW passes empty); a thread_local flag stops re-recording
  (`:335-359`).
- Node address recorded by the host: `<resource path hash>/<phase node id>.<…>/<node id>/<input socket
CName hash>`; resource from the phase, else nearest parent in `ctx.phaseStack`; phase chain by DFS from
  `resource->graph` through `questPhaseNodeDefinition.phaseGraph` (`:198-282`). Guest:
  `ResourceLoader::LoadAsync<graphGraphResource>(ResourcePath(hash))`, run strictly in order, skip a
  resource not loaded after 30 s (one stuck resource blocked every later scene, `2f3dfae`) (`:396-481`).
- 31 mirrored node classes: questScene*, questPhoneManager, questAudio*, questVoicesetManager,
  questSpawnManager, questDynamicSpawnSystem, questEntityManager, questCharacterManager, questCrowdManager,
  questPopulactionController, questWorldDataManager, questEnvironmentManager, questTimeManager,
  questFXManager, questRenderFxManager, questInteractiveObjectManager, questTeleportPuppet, questMovePuppet,
  questRotateTo, questUseWorkspot, questPuppetAIManager, questForcedBehaviour, questClearForcedBehaviours,
  questBehaviourManager, questSendAICommand, questVehicle, questTeleportVehicle, questMappinManager,
  questRewardManager (`:76-108`). NOT mirrored: facts (questSetVar), journal, control flow, conditions,
  phases, checkpoints. Scene and phone nodes are re-woken by the engine while they run → dedup 5 min per
  address, others 2 s (`:110-116`). Late joiners get no old nodes (`CampaignSession.cs:517-530`).

**Fact sync** (script only, `code/assets/redscript/Plugins/Campaign.reds`; server `CampaignSession.cs`)

- Host: one `QuestsSystem.RegisterListener(StringToName(name), watcher, n"OnFactChanged")` per fact, one
  watcher object per fact (the callback gets only the value) (`Campaign.reds:274-285,485-491`); read
  `GetFactStr`, guest writes `SetFactStr` only if different (`:495,580-589`). [unverified on 2.5]
- Watched list: 16,164 names (11,083 base + 5,081 PL) = every fact a `.quest/.questphase/.scene` graph
  **writes** via `questSetVar_NodeType` (`factName`, `factName1`, `factName2`), minus debug/test/demo
  facts; facts only _read_ by graphs are set by game code per player and deliberately excluded
  (`tools/campaign/extract_facts.py:20-40`). Regenerate from 2.5 archives (WolvenKit CLI `unbundle -r
"\.(quest|questphase|scene)$"` + `convert serialize`).
- Snapshot protocol (`docs/CAMPAIGN.md:62-75`): role first; host registers listeners, sends non-zero facts,
  journal tree, `SnapshotDone`; **only then** guests get journal, then every watched fact including unset
  ones as 0 (otherwise a guest further along keeps stale facts), then tracked objective; then deltas.
  Nothing goes to guests before the snapshot is complete. Batches = one `"k:v,k:v"` string ≤16,000 chars
  (RPC buffer 64 KB; the C# stub generator misnames arrays of primitives).
- Concern noted by the author: thousands of script listeners at once; native alternative =
  CW `FactManager*` at `QuestsSystem+0xF8`, vtable `+0x10 GetFact(store,id)`, `+0x18 SetFact(store,id,v)`,
  store 1 = named facts, 2..10 graph stores, `FactID = FNV1a32(name)` (`CW Red/QuestsSystem.hpp:114-192,223`).
  [2.5-verified layout per CW]

**Journal + tracked objective** (`Campaign.reds:411-578`, `1079f52`)

- Host: `JournalManager.RegisterScriptCallback(this, n"OnJournalEntryStateChanged",
gameJournalListenerType.State)` → `(entryHash: Uint32, className, notifyOption, changeType)`; snapshot via
  `GetQuests` (filter active/succeeded/failed) + recursive `GetChildren`. Guest: `GetEntry(hash)`, skip
  unknown/same, `ChangeEntryStateByHash(hash, state, JournalNotifyOption.Notify)`. Tracked: host polls
  `GetTrackedEntry()` every 0.25 s; guest `TrackEntry` only once the entry exists and is Active.
- CW 2.5 journal vfuncs: `GetEntries 0x210`, `GetEntryByHash 0x220`, `ChangeEntryState 0x268`,
  `GetEntryState 0x2B0`, `GetEntryTimestamp 0x2C8`; hashes `JournalManager_LoadJournal 1964512489`,
  `JournalManager_TrackQuest 3274382593` (`CW Red/JournalManager.hpp`). [2.5-verified per CW]

**Scenes** (`CampaignDialog.reds`, `CampaignExtras.reds`, `SceneSpots.cpp`)

- Wrap `PlayerPuppet.OnSceneTierChange(newState)`; host reports tier+position; guest ≥`Tier3_LimitedGameplay`
  and >25 m away → teleport next to host; ≥`Tier4_FPPCinematic` while the guest's own scene didn't start →
  `GameplayRestriction.NoMovement` until it ends (`CampaignDialog.reds:476-595`). Holds ref-counted per
  reason (`d652278`). Block saving while held with a ScriptableSystem `IsSavingLocked()` override;
  remove leftover god modes by source name on load (`2f3dfae`).
- Remote puppets within 1.5 m of V during a scene are pushed 1.2 m left/right; held puppets skip
  interpolation.
- Extras: V in a car → `MountAIEvent` puppets into free seats (`seat_front_right, seat_back_left,
seat_back_right, seat_front_left`) and pause vehicle sync (each game has its own scene car); V sitting
  → nearest free sit spot ≤8 m via `AIUseWorkspotCommand{workspotNode = NodeRef(globalNodeID)}` after
  teleporting the puppet there; standing → stand spot ≤5 m or a 1.6 m half circle facing the current
  speaker (wrap `BaseSubtitlesGameController.SpawnDialogLine`). Whether MaMuppet/WaMuppet accept
  `AIUseWorkspotCommand` is unchecked.
- `SceneSpots`: raw `worldStreamingSector + 0x40` DataBuffer of `worldCompiledNodeInstanceSetupInfo`,
  stride 0x90 (Transform@00, scale@20, node*@50, globalNodeID@58, proxyNodeID@60, nodeIndex@78), filter
  `worldAISpotNode`/`AIActionSpot` + workspot path whitelist (142 sit + 194 stand `generic` workspots).
  **[unverified/risky on 2.5]**: CW now reads node setups through buffer-version-dependent accessors
  (`CW App/World/NodeSetupWrapper.hpp:24-170`); use CW's script API
  `worldStreamingSector.GetNodeSetupCount/GetNodeSetup` instead. Sector source: CW `Resource/Ready`
  callback filtered to `worldStreamingSector`.
- Host modes: braindance (`BraindanceSystem.GetIsInBraindance()`) → guests held + Invulnerable; Johnny
  (`PlayerPuppet.IsJohnnyReplacer()`) → message only; regroup if host jumps >150 m between 0.5 s polls
  (fast travel) and isn't mounted.

**Dialog choice injection (ChoiceInput)** (`code/client/App/World/ChoiceInput.cpp`, technique from
VedalAI/neuro-cyberpunk via alphanin9/SharedPunk, MIT)

- Hook `Player::ProcessInput` **3535541945** `void (cpPlayer*, RawInputBuffer&)` (`:66-70`) — hash in
  2.50, not used by CW, signature [2.5-present, unverified]. Local cpPlayer via `gamePlayerManager`
  vtable **+0x200** (`:72-82`) [unverified].
- CAMP's `RawInputData` = **0x40** bytes {`EInputKey key@00`, `EInputAction action@04`, `float value@08`,
  `u32 mouseX@0C`, `u32 mouseY@10`, `unk14`, `u32 unk18@18` (must be 1), `u64 unk20..unk38`}; **CW on 2.5
  has the same fields plus `u64 unk40` → size 0x48** (`CW Red/Input.hpp:17-32`) → CAMP's stride is
  **[broken-on-2.5]**. `RawInputBuffer{vtbl; DynArray<RawInputData> inputs}`; vtbl +0x08 = GetInputs;
  CAMP's synthetic buffer fills +0x10..+0x88 with no-ops and +0x90 returning 0; allocator
  `Memory::InputInternalAllocator`. Alternative on 2.5: CW `InkSystem_ProcessInputEvents` **673454961**
  `void (InkSystem*, u64, RawInputBuffer&)` (`CW Red/InkSystem.hpp:42-44`). [2.5-verified]
- Mechanics: while voting strip confirm keys `IK_F`, `IK_Enter`, `IK_Pad_X_SQUARE`, `IK_LeftMouse` and count
  them as the host's vote; apply the winner as N× `IK_Up`/`IK_Down` then `IK_F`, one key per update,
  **120 ms apart**, each a Press (value 1, unk18 1) + Release buffer. Breaks with rebound keys.
- Script side: blackboard `UIInteractions.DialogChoiceHubs` (`{choiceHubs[{id, choices[ListChoiceData],
timeProvider}]}`), `ActiveChoiceHubID` (<0 = none), `SelectedIndex`; only the active hub counts;
  global index = choices of earlier hubs + SelectedIndex; `~` = unavailable
  (`gameinteractionsChoiceType.Inactive`/`CheckFailed`). Vote 15 s, **5 s for timed dialogs** (must end
  before the game's timer), only with ≥2 players in world. Counts drawn by wrapping
  `dialogWidgetGameController.UpdateDialogsData` and re-setting the variant with force=true. Guests with a
  different option count get a stand-in hub (id 77000) written to `UIInteractions`.

**Server (C#)** (`code/server/scripting/CampaignSystem/`): state = journal `Dictionary<uint,int>`, facts
`Dictionary<string,int>`, tracked, watched facts, hostId, snapshotReady, dialog vote, scene tier/pos
(`CampaignSession.cs:141-166`); host-only for journal/facts/tracked/nodes/scene/NPCs; 27 client→server
RPCs, ~25 server→client (`Campaign.reds:16-214`); timer ticks and join/leave are called from native
code **without a catch** — an exception kills the server (`:183-196`, `9a910b7`). RPC ids = FNV1a64 of
the script class name / function name (redscript mangled name for client funcs, e.g. `SetRole;Bool`).
Lifepath vote on `CharacterCreationBackstorySelectionMenu`, forced via
`m_characterCustomizationState.SetLifePath(TDBID)` + `SpawnEvent(n"OnAccept")`.

**NCO world-start facts** (`MAP:2418`)

- A game start is a `.gamedef` (root quests + spawn tag + world); 824 ship. NCO overrides
  `ep1\quest\ep1_standalone.gamedef` with `cyberpunk2077_ep1_standalone.quest` (base city, prologue
  skipped) + `ep1.quest` (non-standalone EP1 root: sets `ep1_installed=1`, enters `ep1.questphase` at
  `Base`) + `ep1_preorder.quest`, spawn tag `#q000_spwn_start` (a holding room; the server teleports
  arrivals out). Result: empty quest log, no Songbird, level 1. [2.31-verified; archive needs re-check on 2.5]
- A spawn tag is owned by its quest; keeping `#q301_spwn_ep1standalone_opener` without its quest made
  players fall through the map.
- `MainMenu → SpawnEvent(n"OnNewGame")` → preGameScenarios.script:308 routes to the EP1 branch whenever
  Phantom Liberty is installed.
- Dogtown gate = fact **`ep1_side_content >= 1`** (pause condition in
  `ep1\openworld\combat_zone_gate\combat_zone_gate.questphase`), not q301.
- `ep1_standalone` is read by 69 quest phases (metro, apartments, Dogtown community) — never touch it.
  Setting 8 `q301_*`/`holo_songbird_*` facts did NOT stop the Songbird holocall
  (`docs/songbird-holocall-hang.md:63-92`) — facts like `q301_failed` are written by the graph but never
  read. What does work (`08f1ed3b`): `songbird_holocall.questphase` gates every call variant on
  `holo_<call>_activate > 0 AND holo_setup_active < 1 AND holo_setup_started < 1`, so holding
  **`holo_setup_active = 1`** blocks Songbird and ~20 PL holocalls (Reed, Myers, Alex, Kurtz, courier);
  set it at connect, before world facts. The holocall on a new character produced a 120 s main-thread
  watchdog stall (`Watchdog timeout!`, engineWatchdog.cpp:198) with all mod threads idle — never
  root-caused; delivered by `HoloAudioCallLogicController` (scene `q301_00_holocall_hook`), refusing that
  controller's init froze the game outright (`902bfacf`, `2a11cb6b`). 2.5 mitigation
  `MpSilenceStoryHolocalls` (`3d7e8a23`).
- Fact `ep1_side_content`: game writes it =1 in 13 places, never 0; CDPR's `ep1_chicken_unlocks.questphase`
  opens Dogtown the same way (`06af8b5b`).
- The quest engine keeps running underneath; blocking the phone does not stop quest scenes; full PL
  quest stack is loaded (`ffe4c9c1`). Quest-scoped interiors (Konpeki, All Foods, Clouds, Arasaka
  Industrial Park) only stream during their quest; doors are gated on facts (`2ef73dcb`).
- 2.31 scripts expose only `LoadLastCheckpoint` (no LoadSave/LoadSaveInSlot/GetSaveSystem); the MP path
  `singleplayerMenu.script:1012` = `m_isModded ? LoadModdedSave(0) : LoadLastCheckpoint(false)` (= newest
  save) (`65cc869f`, `2b60289a`). Journal `ChangeEntryState` is import-only (`1610ed5e`). **On 2.50** `ChangeEntryState` and `ChangeEntryStateByHash` are
  ordinary script natives that vanilla code calls, and `LoadSavedGame(saveId)` / `ManualSave(saveName)`
  exist; the `SetScriptedQuest*` journal functions are stubs returning false (`coop-quests-world.md`).
  [2.5-static]
- Phone (2.31): `questPhoneCallPhase` (phoneSystem.script:9); answer = `PhoneInteract` BUTTON_RELEASED,
  decline = `PhoneReject` BUTTON_HOLD_COMPLETE, both require `callPhase == IncomingCall`
  (newHudPhoneGameController.script:512); `ui_phone_incoming_call` loops — call StopRingtone on every exit
  (`b6242c85`, `d58ad961`); `PhoneCallInformation{callPhase, contactName: CName, isAudioCall,
isRejectable, isPlayerCalling, visuals}` written to the `UI_ComDevice` blackboard presents a call
  (`1d5aec2a`).
- Phone: block calls at `PhoneSystem.OnTriggerCall` (blocking at `SetCallInfo` traps the player in an
  invisible call); phone phase enum `{Undefined, IncomingCall, StartCall, EndCall}`;
  `questTriggerCallRequest.isPlayerTriggered` means "the player triggered a quest call", not a
  multiplayer call (`MAP:927-944`, `NEW-SERVER-NETCODE-PORTING-HANDOFF.md:295-298`).
- Server world facts (`worldfacts.json`) applied client-side at join; facts open areas without faking
  quest completion.

### 13.15 Quest phases: making a node wait (2026-11-18, offline, spike S1)

Read in the 2.50 exe with `tools/re/decompile` (offline, no game). Feeds
`plugin/src/engine/quests.cpp`, the guest's quest freeze
(`coop-quests-design.md` §1.3).

- `QuestPhaseInstance::ExecuteNode` (hash 3227858325, `0x1402b3aa0`):
  returns 1 at once when the node is a disableable node in the phase's
  disabled set (`phase+0xC8`, by `node+0x40` id) or when the node's
  pre-check vfunc `+0x150(node, ctx+0x110, socket)` returns 1; otherwise
  notifies the context's listener (`ctx+0x70`, vfuncs `+0x1B8` before,
  `+0x1C0` after), runs the node (`0x14034fa80`: `ctx+0x110` vfunc `+0xE0`
  with the node id, clears the outputs, node vfunc `+0x158`), and maps the
  result through node vfunc `+0x160`; a context state byte `ctx+1 == 7`
  forces 3. [2.5-verified offline]
- Its only direct caller, `0x1402b393c`, runs one entry of
  `ExecuteGraph`'s work list (`0x140352984`, entered through
  `QuestPhaseInstance_ExecuteGraph` 779107884 = `0x1403528a4`, which
  pushes the phase on `ctx.phaseStack` at `+0xF8` around the call):
  result **0**: the node finished; a `questOutputNodeDefinition` (size
  0x58: socket name `+0x48`, type `+0x50`) ends the pass with its socket,
  any other node queues its output sockets; **2**: finished, outputs
  queued; **1 or 3**: nothing queued, the pass goes on with the other
  queued nodes. [2.5-verified offline]
- So a hook returning **1 without calling the original** makes a node act
  as a disabled one: nothing, no outputs, the phase stays active. The
  engine keeps no trace of that signal: tandem holds it (phase `NodePath`
  `+0x70`, node id, input socket CName) and gives it back when the freeze
  ends with the root phase's `ExecutePath` (vfunc `+0x120`, under the
  quests system's lock `+0x60`, after `QuestsSystem::CreateContext`
  3144298192 `(sys, ctx, 1, 0, -1, -1)`: Codeware's
  `QuestPhaseExecutor::ExecutePath`, used by its `OpenWorldSystem`). [I] —
  whether every node resumes cleanly that way is the in-game check.
- Per-phase filter: a phase is open-world when its resource
  (`phase+0x30` → `CResource.path` `+0x30`) or an ancestor's on
  `ctx.phaseStack` is one of Codeware's open-world phases
  (`QuestPhaseRegistry.cpp:12-20`), or its `NodePath` extends one of
  theirs; the root phase (empty path) always runs. [C][I]
- To check in game (`quest_freeze = on`, `tools/game.sh cmd quest freeze
on`, `quest report`, `quest freeze off`): refused-node counts by phase;
  no pending call rings and the tracker does not move while frozen; on
  `off`, the held signals resume (a call queued during the freeze rings);
  vendors, metro, apartment, car summon, NCPD hustles still work; no
  crash in the 1 s after `off`. [2.5-untested]
- On 2.51: the same at new addresses, ExecuteGraph inlined (§13.256).
  [2.51-offline]

### 13.16 Story levers in the scripts (2026-11-18, read in final.reds, not run)

What `scripts/tandem/Story.reds`, `Phone.reds` and `Dialogue.reds` rely
on; every line is [2.5-untested] until `story-guest.sh` / `story-host.sh`
pass.

- A guest presents the host's call through its own
  `PhoneSystem.TriggerCall` (`final.reds:240618`, private: reached from an
  `@addMethod`), which writes `UI_ComDevice.PhoneCallInformation` and the
  `phonecall_*` fact; a wrap of `SetPhoneFact` (`:240841`) holds the fact
  back while a mirrored call is up. The HUD's answer goes through
  `PickupPhoneRequest` → `OnPickupPhone` (`:240662`), wrapped to send it to
  the host. The incoming widget finds the contact by journal id
  (`GetIncomingContact`, `:409000`): a contact the guest's journal lacks
  shows no name.
- Subtitles: `UIGameData.ShowDialogLine` carries `array<scnDialogLineData>`,
  `HideDialogLine` `array<CRUID>` (`:268284`, `:268327`). Scripts cannot
  build a `CRUID`: `TandemStory.LineId` / `LineValue` convert it.
- Choice hubs: `UIInteractions.DialogChoiceHubs` (`DialogChoiceHubs{
choiceHubs: array<ListChoiceHubData>}`, `:243020`, `:389618`),
  `ActiveChoiceHubID`, `SelectedIndex`, `LastAttemptedChoice`
  (`InteractionAttemptedChoice`, `:199455`). The guest's stand-in hub has
  no native backing: its cursor moves on the input actions
  `ChoiceScrollUp` / `ChoiceScrollDown` / `ChoiceApply` (names from the
  input contexts, not seen in the scripts: to confirm).
- Holds: `GameplayRestriction.NoCombat` and `BaseStatusEffect.Invulnerable`
  status effects (`:128602`); script god mode does not protect V (§13.11).
- Saving: a `ScriptableSystem` overriding `IsSavingLocked` (`:48411`) and
  `SaveLocksManager.RequestSaveLockAdd(game, n"tandem")` (`:195179`, not
  saved: re-added after a load); `AutoSaveSystem.InvalidateAutoSaveRequests`
  (`:203134`). Whether the pause menu greys out Save with only these: to
  see.
- The co-op reward ledger is a `persistent` array on `TandemStorySystem`:
  it reaches the guest's save with its next save after the session.
- Johnny is an NPC of the host's world, `Character.Silverhand`
  (`PlayerPuppet.IsTargetFriendlyNPC`, `:40624`); playing as Johnny is the
  `Character.johnny_replacer` puppet (`:39363`), `UI_PlayerStats.isReplacer`
  (`:83411`) and the fact `isPlayerPossessedByJohnny` (`:50012`). His relic
  glitches are status effects with the `JohnnySickness` tag
  (`BaseStatusEffect.JohnnySicknessLow/Medium/Heavy/MediumQuest`, `:44352`).
  `GetPlayer` is the _controlled_ object (`:39193`): as Johnny, the host's
  streamed position and pose are the replacer's.
- Songbird's calls use `questPhoneCallVisuals.Somi` (`:10735`), drawn by
  `HudPhoneGameController` (extends the native
  `SongbirdAudioCallGameController`, `:389152`, `:389380`) instead of the
  regular call widget (`:408912`).
- `PlayerPuppet.OnStatusEffectApplied` / `OnStatusEffectRemoved`
  (`:43899`, `:44474`) are where the host sees a story effect come and go;
  `ApplyStatusEffectEvent.isNewApplication`,
  `RemoveStatusEffect.isFinalRemoval` (`:203824`, `:203958`).

### 13.23 Scenes: what kind, from the game's data (2026-11-18, offline and SDK)

For private scenes (`plugin/src/engine/scenes.cpp`,
`coop-quests-design.md` §2.12).

- A quest scene starts from a `questSceneNodeDefinition` (RTTI 0x88): its
  `sceneFile` (`RaRef<scnSceneResource>`, +0x48) is the scene's resource
  path. It runs through `QuestPhaseInstance::ExecuteNode` (§13.15), which
  the engine calls again while the scene plays (the campaign fork's dedup
  of scene nodes, §7). [2.5-verified offline: RTTI size = the SDK's
  generated struct; the re-wake is [K]]
- `scnSceneResource` (RTTI 0x2D8 = SDK): `sceneCategoryTag` at +0x290,
  `scnSceneCategoryTag` = voiceset 0, mainQuests 1, sideQuests 2,
  minorQuests 3, otherQuests 4, dialoguesQuests 5, streetOpenWorld 6,
  vendorsOpenWorld 7, dancefloorsOpenWorld 8, cityOpenWorld 9,
  chatsOpenWorld 10, otherOpenWorld 11, holocalls 12, other 13;
  `actors` (`scnActorDef`, 0x1E0: `actorName` +0x1B0,
  `specCharacterRecordId` +0x1D0), `playerActors`. [SDK; sizes checked
  against `rtti-vtables-2.50.tsv`. tandem reads every field by its RTTI
  property offset, logged at the first use: `scenes: sceneFile +…`]
- No scene, node or resource field says "private", "romance" or
  "intimate", and the vanilla scripts never mention romance: the category
  tag and the actors are the only data. Romance state lives in quest
  facts the scripts do not name. [2.5-verified offline: final.reds has no
  match]
- Phone contacts carry no such mark either: a `JournalContact`
  (final.reds:196998) has a name, an avatar, `IsKnown`, `IsCallable` and
  `GetType()`, which is `gameContactType` `Caller` or `Texter` only
  (:7037); a call names its contact by journal id (the contact's last path
  segment, `judy` in `story-guest`). A contact list is the only way to tell
  a romance partner's calls (`Phone.reds` `HostOnly`). [2.5-verified
  offline]
- **The romance partners' phone contacts** (2026-12-13, the 2.50 journals
  read with `tools/archive/ownership.py scan`, by `tools/exceptions.py`):
  207 `gameJournalContact`s. `contacts/judy`, `contacts/panam`,
  `contacts/river_ward`, `contacts/kerry_eurodyne`; Meredith Stout's is
  `contacts/stout` (no id starts with `meredith`: the entry tandem held for
  her matched nothing and was dropped); Phantom Liberty adds
  `ep1/contacts/q307_judy`, `q307_panam`, `q307_river`, `q307_kerry`, which
  a match on the id's start misses. Neither `stout` nor the `q307_` ones
  is host-only today. [2.5-static]
- A loaded resource by path: `ResourceLoader::FindToken` (address hash
  0xC86F39B7 = `res::ResourceLoader::TryAcquireResourceToken_NoLock` at
  0x14027d834 on 2.50; the SDK takes the loader's token lock around it).
  Game thread only. [2.5-verified offline]
- A playing scene's resource is not always findable so: a real scene at
  Viktor's clinic (path 0xdc84f496178163ff) held V at tier 2 four times
  and its class never came, nor did any `story scene play` scene's before
  that command asked for its resource itself (b29-b32). tandem now asks the
  loader for it by path (`ResourceLoader_IssueLoadingRequestByPath`,
  1250309504, as `scenetest.cpp`; inlined in 2.51, §13.270), holds the token until it is read, and
  caches the class. [2.5-verified in game for the miss, 2026-12-05 instance
  a's log; the load for a real scene 2.5-untested]
- Hiding a puppet with a fade:
  `GameObject.ToggleForcedVisibilityInAnimSystemEvent(owner, source,
visible, transitionTime)` (final.reds:14006, a
  `ToggleVisibilityInAnimSystemEvent`, per source name). [2.5-untested]
  **It is no fade** (2.51's scripts read, 2026-12-13): the event reaches
  `AnimationSystemForcedVisibilityManager.ToggleForcedVisibilityInAnimSystem`
  (final-2.51.reds:127334), which only has `AnimationSystem.SetForcedVisible`
  animate an entity the camera does not see (§13.228 uses it for that).
  `visible` false with no request of that entity returns at once; true adds
  the source's request, after `transitionTime` when it is not 0 (a delayed
  request, not a blend). Nothing of it changes what is drawn: a puppet
  "faded" by it stays whole until its meshes are hidden
  (`IVisualComponent.TemporaryHide`), and one shown is animated out of view
  from then on. [2.51-offline]
- **The drawn fade the game has: `enteventsSetDissolveVisibility`**
  (2026-12-13, 2.51's exe and RTTI dump; not run). An entity event (RTTI:
  parent `redEvent`, 0x48 bytes, vtable `0x1446903F0`, no reflected field;
  Codeware imports the class to scripts, empty). Three places build it and
  queue it on an entity (its event queue at +0xD8), each writing three
  bytes after the event's 0x40: +0x40 visible, +0x41 the source, always 3,
  +0x42 a kind: `0x142784330` hides (0, 3, kind 0) and notes the time in a
  list of its system (a timed removal after the dissolve: a despawn),
  `0x1427AEA7A` shows (1, 3, kind 1), `0x1427538B0` shows (1, 3, kind 2).
  The spawn and despawn dissolve of the game's characters, by all signs
  (`entAppearanceDissolveFinishEvent` and the mesh components'
  `visibilityAnimationParam` are its other ends). No script can fill the
  three bytes: a fade for a puppet is a native that makes the event (class
  size 0x48 checked, a feature of its own in `access.cpp`), handed to the
  script to queue on the body and, if they do not follow it, on each item
  entity. To learn in game first: what the handler does on a body the
  population system does not manage, how long it takes, the two show kinds,
  whether item entities follow. Built (2026-12-20, not run): the feature
  `dissolve` (`plugin/src/engine/dissolve.cpp`, class size and parent
  checked) makes a show (kind 1) for a proxy car come into sight within
  50 m (`TandemTraffic.DissolveIn`, `traffic.md` "Coming into sight"):
  whether a vehicle's meshes follow it is the first thing to see. Scripts have no other entity fade (2.51's
  scripts searched: only UI, decals, the AV's `cloak_on`/`cloak_off` effects
  and the Cloaked status effects' materials, which stay half seen).
  [2.51-offline]
- To check in game: the log's `scenes: 0x… is private (…)` lines for a
  vendor chat, Judy's or Panam's romance scenes, a main quest scene with
  Judy (must be important); the category of a few known scenes.
  [2.5-untested]

### 13.29 What a quest's completion is made of, and what quests test (2026-11-19, scripts, SDK and RTTI read)

For `docs/architecture/quest-carryover.md`. Nothing here was run.

- Quest kinds: `gameJournalQuestType` = MainQuest 0, SideQuest 1,
  MinorQuest 2, StreetStory 3 (gigs), CyberPsycho 4, Contract 5,
  VehicleQuest 6, ApartmentQuest 7, CourierQuest 8, CourierSideQuest 9
  (final.reds:7102); `JournalManager.GetQuestType(entry)` (:196627 class).
  [2.5-verified offline]
- **Quests test the player's inventory.** `questInventory_ConditionType`
  has `isPlayer`, `itemID` (a TweakDBID), `itemTag` (a CName), `quantity`
  and a comparison; `questInventoryDuplicate_ConditionType` an `itemID`;
  the quests system also has inventory listeners
  (`questObjectInventoryListener`, `questObjectItemListener`). Quest nodes
  add and remove items (`questAddRemoveItem_NodeTypeParams`: `isPlayer`,
  `itemID`, `quantity`, `removeAllQuantity`, `tagToRemove`) and set item
  tags (`questSetItemTags_NodeType`). So an item, or any item with a tag,
  in a V's inventory can satisfy a quest condition of that V's own story.
  [SDK structs; classes in `rtti-vtables-2.50.tsv`]
- Quest items are the tag `Quest` (`itemData.HasTag(n"Quest")`,
  final.reds:52919, :68485; the tag is dynamic: crafting removes it,
  :70795); iconics are `RPGManager.IsItemIconic` (:35655).
  [2.5-verified offline]
- Rewards: `RPGManager.GiveReward` gives the record's items, XP, money and
  **achievements** (`SendAddAchievementRequest`, :37606) to the local
  player. Some script rewards count facts on the way
  (`prologue_ma_done`, `prologue_sts_done` before `q005_done`, :37349-37386;
  gig rewards are recognised by the record name `sts_…`, :37546).
  [2.5-verified offline]
- Open-world completion state: an NCPD hustle's is its point-of-interest
  mappin's phase (`gamedataMappinPhase`: CompletedPhase 0, DefaultPhase 1,
  DiscoveredPhase 2, UndiscoveredPhase 3; final.reds:1327) plus its
  community and containers, all modelled by Codeware's `OpenWorldSystem`
  (`CW src/App/World/OpenWorldSystem.cpp`), which resets one; the mappin
  phase has no script setter (`Raw::MappinSystem::SetPoiMappinPhase`,
  `CW src/Red/MappinSystem.hpp`). A gig is a quest phase: its journal
  entries and facts can be set by script, its graph position cannot (no
  script or Codeware call moves a phase; Codeware's `StopPhase` /
  `RestartPhase` vfuncs are commented out, `CW src/Red/QuestsSystem.hpp`).
  [C] [I]
- District and fixer progress shown in the UI:
  `JournalManager.GetMetaQuestData(gamedataMetaQuest)` →
  `JournalMetaQuestScriptedData{hidden, percent, text}` (:196722, :319408);
  what feeds it is native. [2.5-verified offline for the API; the source
  of the percentage is unknown]
- Vehicles are unlocked by `VehicleSystem.EnablePlayerVehicle(vehicle,
enable)` (:189919), called by quest nodes, not by reward records: a
  guest paid a reward record gets no car from it. [I]
- Phantom Liberty: `IsEP1()` (:223600), `JournalManager.IsEp1Entry(entry)`
  (:196693). The point of no return is a save type
  (`inkSaveType.PointOfNoReturn`, :8239) and a reward screen
  (`UI_PointOfNoReturnRewardScreen`, :315025). [2.5-verified offline]
- To check in game (spikes C1a, C1b of the carry-over design): a hustle
  marked done from outside stays done across a save and load; a gig whose
  end facts are set finishes through its own graph. [2.5-untested]

### 13.45 Gameplay restrictions: how quests hold V, and how a guest wears the host's (2026-11-19, scripts, Codeware and RTTI read)

For `docs/architecture/story.md`, "Restrictions"
(`scripts/tandem/Restrictions.reds`). Nothing here was run; F is
`final.reds` (2.50).

- **The status effect API.** `StatusEffectSystem.ApplyStatusEffect(objID,
statusEffectID, opt instigatorID: TweakDBID, opt instigatorEntityID,
opt applyCount, opt direction, opt isSavable, opt proxyEntityID)` and
  `RemoveStatusEffect(objID, statusEffectID, opt removeCount: Uint32)`
  (F:51168, :51180); `GetAppliedEffects(objID, out array)`,
  `HasStatusEffectWithTag`, the static `ObjectHasStatusEffect(target, id)`
  and `ObjectHasStatusEffectWithTag(target, tag)` (:51214). **No remove by
  source or instigator**: `StatusEffectHelper.RemoveStatusEffectsByInstigatorID`
  (:169066) matches the instigator, then removes the whole record. One
  `StatusEffect` per record per target: `GetStackCount`, `GetMaxStacks`,
  `GetInstigatorStaticDataID`, `GetInstigatorEntityID` (:83695), the
  instigator being the last application's. The game's own counted uses
  apply one stack and take one off (`RemoveStatusEffect(…,
t"GameplayRestriction.NoWeapons", 1u)`, :282682/:282700, :548508…:548809).
  Events: `ApplyStatusEffectEvent { isNewApplication, isAppliedOnSpawn,
instigatorEntityID, proxyEntityID }` (:203824) and
  `RemoveStatusEffect { isFinalRemoval }` (:203958), both with
  `staticData` and `stackCount` (:179275). [2.5-verified offline for the
  signatures; maxStacks of the restriction records is TweakDB data, not
  read]
- **Codeware's view of the sources**: `StatusEffect.sourcesData:
array<gameSourceData{name: CName, savable}>`, `applicationSource`,
  `instigatorRecordID`, `maxStacks` (CW
  `scripts/Base/Addons/StatusEffect.reds`). Quests name a source when they
  add restrictions (below), so this is the one place that tells a quest's
  from another's. **Not readable from script**: `gameSourceData` is a class
  (`ISerializable`, 0x40 bytes, `name` at +0x30) held by value, without
  `ref`; `for x in` over the array is refused, and
  `NameToString(effect.sourcesData[i].name)` compiles but overwrites the
  VM's native frame: the host crashed 2 s into every car ride (2026-11-21,
  access violation at `NameToString`'s native, +0xd38a7c, a saved register
  holding data; script frames read off the frozen thread's stack:
  `TandemRestrictions.HostTick`). Read it in C++ through RTTI if it is
  ever needed. [broken-on-2.5]
- **What a gameplay restriction is**: a status effect with the gameplay
  tag `GameplayRestriction`. `PlayerPuppet.OnStatusEffectApplied` (F:43899)
  hands those to `PlayerGameplayRestrictions.OnGameplayRestrictionAdded`
  (:43931, :179041; removal :44490, :179082), and pushes the record's
  `ActionRestriction` into the state machine's blackboard on a **new**
  application only (:43934, `AddGameplayRestriction` :39826) while every
  removal event pops it (:44492, :39842): taking one stack off a record
  another source also holds can drop its action restriction early.
  `RemoveAllGameplayRestrictions` removes the tag (:179037), on every fast
  travel (:50417). There is no restriction value in
  `gamedataStatusEffectType` (:4332); records cast to
  `GameplayRestrictionStatusEffect_Record` (:249721). [2.5-untested]
- **Records the scripts name** (`t"GameplayRestriction.*"`): BlockAllHubMenu,
  BlockAllMenu, NoWeapons, NoMovement, FistFight, BlockFastTravel,
  NoRadialMenus, NoJump, NoCameraControl, InfiniteAmmo, FastForward
  (+CrouchLock, HintActive), Tier2Locomotion (Slow, Fast), BodyCarrying*,
  VehicleNoInteraction, VehicleCombatNoInterruptions, PhoneCall*,
  NoScanning, ForceCrouch, FocusModeLocomotion, FirearmsNoUnequipNoSwitch,
  Firearms, DriverCombat*, Braindance, SecurityLocker,
  NoWorldInteractions, BlockDeviceInteractions. `GameplayRestriction.NoCombat`
  is named by no vanilla script (quests and tandem use it; it exists in
  TweakDB). [2.5-untested]
- **How the game answers them** (tags the player state machine reads):
  `NoCombat` (unless `FastForward`), or `VehicleScene`, is
  `IsNoCombatActionsForced` (F:246203), one of the reasons of
  `IsEmptyHandsForced` (:246315); the upper body state machine's
  `ForceEmptyHands` state then sends `EquipmentManipulationAction.UnequipAll`
  (:540443) and sets `PlayerStateMachine.UpperBody` = 5 (:540449), and the
  quick slots, the wheel and the hints are blocked (:239164, :420961,
  :246807). So **holstering the game's way is a NoCombat-tagged effect**: a
  one-off `EquipmentSystemWeaponManipulationRequest` (UnequipWeapon 21,
  UnequipAll 25, :11190) does not stop a redraw. Fists, Melee, Firearms,
  FirearmsNoUnequip/NoSwitch (:246185-:246202; on add, Fists and Melee
  request the weapon, :179052); NoWeapons (`EmptyHandsEvents`, :540826);
  NoJump (vault and climb, :246174; the jump hint by record, :246810);
  ForceCrouch (:246168); NoDriving (:545366); NoScanning (:43929). Forced
  walk is no tag: a state machine parameter (:244637); NoSprint, NoRun and
  VehicleNoSummoning are read by no script (their records' action
  restrictions or stats). [2.5-untested]
- **The other reasons hands are forced empty**: the state machine's
  `ForceEmptyHands` (the scene tier's `emptyHands`,
  `SceneTierAbstractEvents`, :529823-:529861; `questSetTier_NodeType
{ forceEmptyHands }`), `ForceEmptyHandsByZone` (a safe zone), and the
  quest fact `ForceEmptyHands` (:246315). `SceneAimForced` and
  `SceneSafeForced` (events `SceneForceWeaponAim` / `SceneForceWeaponSafe`,
  :44668, :44708) override them. None of these is a status effect: the host
  reads `PlayerStateMachine.UpperBody == 5` and reports it as NoCombat.
  [2.5-untested]
- **Quests**: `questGameplayRestrictions_NodeType { action
(AddRestriction, RemoveRestriction, RemoveAllRestrictions), source: CName,
restrictionIDs: array<TweakDBID> }`, `questCharacterManagerParameters_SetStatusEffect`,
  `questSetTier_NodeType`, `questEquipItemParams { unequipTypes }` (CW
  imports; the RTTI dump). Quest unequips go through
  `OnUnequipByContextRequest` (F:56330). The scene tier is the state
  machine's `SceneTier` parameter; `PlayerPuppet.GetSceneTier` reads
  `PlayerStateMachine.HighLevel` (:44340); tiers 2 to 5 are "safe"
  (`IsInSafeSceneTier`, :245890). `IsInLoreAnimationScene` (:53783) has no
  script reader; lore animations are the status effect tag `LoreAnim`.
  [2.5-untested]
- **Static zones are not status effects.** `SecuritySystemControllerPS`
  sets the player's security area type when it crosses a perimeter
  (:114622, :114668, `SetSecurityAreaTypeE3HACK` :46209); `SAFE` maps to
  `PublicZone`, not `SafeZone` (:46273), so security areas never holster.
  The no-weapons safe zone is the quest fact `CityAreaType` = 2 (:45927,
  :46262) → `OnEnterSafeZone`: `ForceEmptyHandsByZone` and
  `PlayerStateMachine.Zones` = 2 (:46231-:46240). Security areas are placed
  world devices (`SecurityArea` :502149, `SecurityAreaControllerPS`
  :117493, quest-driven transitions :117830-:117914), and the safe-zone
  fact is set by the world's own quest triggers: **a guest's world has
  them on its own** (its own phases set the fact; the quest freeze lets
  open-world phases run, `architecture/story.md`), so the host shares none
  of them. [2.5-untested: that a frozen guest's safe zones still apply]
- **Telling ours from the game's**: an invented instigator TweakDBID is
  only a hash and one instance keeps one instigator, so it proves nothing.
  Two ways: our own TweakXL clones of the records (only our instances are
  touched; tag checks still fire, record-ID checks such as the jump hint
  do not), or the vanilla records with a ledger: apply only when the V
  does not have the effect (else it is the guest's own), one stack, take
  one stack off; a later re-application by the guest's game shows as an
  `ApplyStatusEffectEvent` with `isNewApplication` false: one stack means
  it refreshed ours (it is the guest's now), two that it stacked (ours
  comes off, its stays). tandem uses the second (record IDs behave exactly
  as for the host). [2.5-untested]
- **The host's backstop**: `GameObject.IsQuest()` (`m_markAsQuest`,
  F:13517); `GodModeSystem.HasGodMode(id, gameGodModeType.Immortal |
Invulnerable)` (:87673, types :530; quests set it through
  `questCharacterManagerParameters_SetMortality { source }`);
  `GameInstance.GetSceneSystem(game).GetScriptInterface().IsEntityInScene(id)`
  (:193151). [2.5-verified offline]
- To check in game (scenarios `story-restrict-guest`, `story-restrict-host`):
  which records a real quest scene puts on the host's V (the host logs
  them); that NoCombat applied to a guest
  holsters it and blocks the wheel; that taking our stack off leaves a
  restriction the guest's own game holds; maxStacks of NoCombat and
  NoWeapons. [2.5-untested]

### 13.65 Interactions: where a choice goes, what marks a quest's object, and what casts the doer (2026-11-19, scripts, SDK and RTTI read)

For `docs/architecture/story.md`, "Quest interactions"
(`scripts/tandem/Interact.reds`, `plugin/src/engine/casts.cpp`). Nothing
here was run; F is `final.reds` (2.50).

- **A choice is an event on its object.** The interaction component sends
  `InteractionChoiceEvent { choice: InteractionChoice, actionType }`
  (F:209855; its base `InteractionBaseEvent { hotspot, activator,
layerData.tag }`, SDK `game/interactions/InteractionBaseEvent.hpp`) to
  the hotspot and its components. `InteractionChoice { caption,
captionParts, data: array<Variant>, choiceMetaData { tweakDBName, type } }`
  (F:107418): a device's choice carries its action in `data`. About forty
  script classes handle it, by kind of object, not by quest (F:22359
  `ScriptedPuppet`, :69278 `Inventory`, :104828 `InteractiveDevice`,
  :175135 `gameLootContainerBase`, :298060 `gameLootBag`…).
  [2.5-verified offline]
- **Devices: one funnel.** `InteractiveDevice.OnInteractionUsed` →
  `Device.ExecuteAction(choice, executor, layerTag)` (F:98567: returns on a
  `CheckFailed` choice, the skill or item check, then runs each
  `DeviceAction` of `choice.data` and stamps the layer) →
  `Device.ExecuteAction(action, executor) -> Bool` (F:98590:
  `RegisterAsRequester`, `SetExecutor`, `ProcessRPGAction`). A device's
  screen goes there too (`DeviceInkGameControllerBase.ExecuteAction` queues
  a `UIActionEvent`, F:211574; `Device.OnUIAction` calls the same
  `ExecuteAction`, F:99471). Both are `const final` script functions:
  `@wrapMethod` takes them (scripts:check, redscript 0.5.32). The device's
  own actions for a V: `ScriptableDeviceComponentPS.GetActions(out
actions, GenerateContext(requestType, Device.GetInteractionClearance(),
executor))` (F:30174, :32102, :98744). **`GetActionByName` is broken in
  2.50** (F:30076, :30091: an `if` where a `while` was meant, only the
  first action is compared): walk `GetActions` instead.
  `FinalizeGetActions(out actions)` (F:30290, `final`) is the one place a
  Direct action list passes before it becomes choices, and
  `SetInactiveWithReason(false, reason)` (F:28336) greys an action with its
  reason. [2.5-untested]
- **Loot is taken by the engine.** `Inventory.OnInteractionUsed` (F:69278)
  unwraps `LootChoiceActionWrapper { itemId, action }` (F:175357); when
  `IsHandledByCode` the engine itself moves the item and the script only
  plays its sound, so a script cannot stop a pick-up, only see it (before
  it calls the wrapped function the item is still in its source). A host's
  V takes an item the game's way with `TransactionSystem.TakeItem(newOwner,
itemObject)` (a world item: `gameItemDropObject.GetItemObject()`,
  F:294978) or `TransferItem(source, target, itemID, amount)` (F:52081,
  :52093). [2.5-untested]
- **The game's own mark of a quest's object.** `GameObject.IsQuest()`
  returns `m_markAsQuest` (F:13517), set by a quest through
  `SetAsQuestImportantEvent` (F:13521) and overridden by kind: a device's
  persistent state's `IsMarkedAsQuest()` (F:101483, :28690, saved with the
  device); an item's `Quest` tag (F:52918); a container marked or holding a
  quest item (F:175152); a puppet (F:22687), a vehicle (F:88972), a dropped
  item (F:295086), a loot bag (F:298190). This is the yellow highlight the
  scanner shows. A frozen guest's copies carry **its own** story's marks,
  not the host's: only the host's copy can say whether an object is its
  quest's. [2.5-verified offline for the code; that every objective object
  is marked: to see]
- **How quests see an object being used** (SDK): `questInteraction_ConditionType
{ objectRef, eventType: Entered | Exited | Executed }` (an interaction
  executed on that placed object) and `questDevice_ConditionType {
objectRef, deviceControllerClass, deviceConditionFunction,
functionParameters }` (a function of the device's persistent state, run
  by the quest); `questInventory_ConditionType` for items (§13.29). All are
  evaluated in the game whose quest waits, against that game's object and
  that game's V: only an interaction done in the host's game, on the host's
  copy, by the host's V meets them. [native: no script lever; SDK structs]
- **What casts the doer.** A device puts a V in a workspot from the
  entity's callback for the action's event, after its persistent state
  handled the action: `Device.EnterWorkspot(activator, freeCamera,
componentName, deviceData)` (F:99542, only for `activator.IsPlayer()`) →
  `WorkspotGameSystem.PlayInDeviceSimple` (native, F:53212); the personal
  link through `EnterWorkspotWithIK` and `InitiatePersonalLinkWorkspot` →
  `PlayInDevice(this, puppet, n"unlockedCamera",
n"personalLinkPlayerWorkspot")` (F:99110-:99160; the action is
  `TogglePersonalLink`, F:113751); a computer's engineering spot
  (`Terminal.OnActionEngineering`, F:254455), a turret taken apart
  (F:171757), a door forced by hand (F:133818), the data-driven device
  operations (`DeviceOperations.EnterWorkspot`, F:214837, from their
  `SWorkspotData`). Whether a V is in one: `WorkspotGameSystem.IsActorInWorkspot`
  (F:53275); in a lore animation: the `PlayerStateMachine` blackboard's
  `IsInLoreAnimationScene` (F:53783, no script reader); an entity in a
  scene: `SceneSystemInterface.IsEntityInScene` (F:193151). [2.5-verified
  offline]
- **Reading that from the RTTI.** A class's event callbacks are its
  `CClass::listeners` (+0x1B0, `{callbackName +0x18, eventTypeId +0x20}`),
  matched to the event class's `eventTypeId` (+0x2C0); a scripted
  function's compiled code is `CBaseFunction::bytecode` (a `CCompiledCode`
  at +0x78, its `DataBuffer` data and size at +0x08), `flags.isNative`
  (+0xA8) for natives (SDK `RTTITypes.hpp`, `Scripting/Functions.hpp`;
  generated for 2.x). In loaded bytecode a final or static call names its
  `CBaseFunction*`, a virtual call its short name (a 64-bit CName): an
  8-byte window equal to a target's address or name hash is a call to it.
  `engine/casts.cpp` follows those from the callbacks for an action (5
  levels, 400 functions) and looks for `PlayInDevice`, `PlayInDeviceSimple`,
  `EnterWorkspot`, `EnterWorkspotWithIK`. Its first use checks the shape
  (`WorkspotGameSystem.PlayInDevice` native, `Device.EnterWorkspot`
  scripted with bytecode) and answers "unknown" otherwise. [unverified: the
  in-memory operand layout of call opcodes and that script callbacks are in
  `listeners`; read `casts:` in the log]
- **Ids.** `EntityID.GetHash` is 32 bits in script (F:14696): the 64-bit
  static id of a placed entity travels through natives that take an
  `EntityID`. `EntityID.IsStatic` (F:14690) tells a placed entity (the same
  in every game) from a spawned one. `TDBID.ToNumber` (F:14797) gives an
  item record's 64 bits. [2.5-verified offline]
- To check in game (scenarios `interact-guest-pickup`,
  `interact-guest-hostonly`, `interact-apart-own-gig`): the log's `casts:`
  lines for an access point's `TogglePersonalLink` (casts), a door's
  `ToggleOpen` and a computer's screen actions (do not); that a quest
  objective's object is `IsQuest()` on the host; that the host's V doing a
  guest's action on a quest switch moves the quest; that a greyed prompt
  shows the reason. [2.5-untested]

### 13.153 A choice of our own on a puppet's interaction component (2026-11-22, read in final.reds (2.50); run on instance b)

For `docs/architecture/prompts.md` (`scripts/tandem/Prompts.reds`). F is
`final.reds (2.50)` (`tools/scripts-decompile.sh`).

- **The component.** `ScriptedPuppet` asks for a component named
  `Interaction` (`m_interactionComponent`, F:20342) and never requires
  it. `InteractionComponent` (F:66048): `SetSingleChoice(choice, opt
layer)`, `SetChoices`, `ResetChoices(opt layer, opt deactivate)`,
  `GetActiveInputLayers(out)`, `GetActivatorsForLayer(layer, out)` (each
  `gameinteractionsActiveLayerData { activator, linkedLayersName,
layerName }`, F:216602). A layer is switched by
  `InteractionSetEnableEvent { enable, layer, linkedLayers }` queued on
  the entity (`ScriptedPuppet.EnableInteraction`, F:22893). Layers are
  the component's data: none can be added from script.
  [2.5-verified offline]
- **An NPC's layers** (F:20776 `ToggleInteractionLayers`, once, attaching;
  F:22580): `GenericTalk` (on for a crowd NPC whose record says
  `CanHaveGenericTalk`, or `ForceCanHaveGenericTalk`; off under a `Busy`
  status effect, F:72373), `ReturnTalk`, `Loot`, `Grapple`,
  `TakedownLayer`, `AerialTakedown`, `BossTakedownLayer`,
  `MassiveTargetTakedownLayer`, `RemoteTakedownLayer`,
  `NewPerkFinisherLayer`, `OnePunchAttackLayer`, `QualityRange_*`.
  [2.5-verified offline]
- **What vanilla does on those layers.** Activation
  (`OnInteractionActivated`, F:22556, an `InteractionActivationEvent {
eventType: EIET_activate | EIET_deactivate }`): for the named layers,
  `ScriptedPuppetPS.DetermineInteractionState` (F:25238) builds choices
  from the record's `objectActions` and `PushChoicesToInteractionComponent`
  (F:25526) **resets the layer's choices first**; deactivation resets
  them too. A press (`OnInteractionUsed`, F:22615): the actions in
  `choice.data` (none in a choice of ours), a takedown **for any choice on
  `Grapple`, `TakedownLayer`, `BossTakedownLayer` or
  `MassiveTargetTakedownLayer`** (`ProcessSyncedAnimationPuppetActions`,
  F:22826), then `ResetChoices()` on every layer but `Loot`. A second
  handler of the same event, `ScriptedPuppet.OnInteraction` (F:22780),
  acts on the names `Loot` and `Revive` (the cut multiplayer's: a
  `ResurrectEvent` to a `PlayerPuppet` hotspot, nothing on an NPC).
  [2.5-verified offline]
- **A choice.** `InteractionChoice { caption: String, captionParts, data,
choiceMetaData { tweakDBName, tweakDBID, type } }` (F:118045). The key
  and the default caption come from `Interactions.<tweakDBName>`
  (`InteractionBase_Record`: `Name`, `Action`, `Caption`, F:19035); the
  cut multiplayer's pickup sets only `tweakDBName = "PickUp"` and reads
  `InteractionChoiceEvent.actionType == BUTTON_PRESSED` (F:515492).
  Vanilla puts a reason in `caption` to show it (`SetInactiveReasonAsCaption`,
  F:28013): that `caption` replaces the record's text is read from that,
  not seen. Records the scripts name: `Interactions.Open`, `On`, `Off`,
  `Arm`, `Disarm`, `None`, `NewPerkFinisherBluntHold`. No input action
  with `Hold` in its name appears in the scripts: a hold choice's action
  is to read from the game's `inputContexts.xml`. [2.5-untested]
- **What the UI is told.** The engine writes the prompt on screen into
  `UIInteractions.InteractionChoiceHub` (`InteractionChoiceHubData { id,
active, title, choices: [InteractionChoiceData { inputAction,
isHoldAction, localizedName, … }] }`, F:232377, F:395204):
  `Prompts.reds` reads it to know its choice shows.
  `InteractionManager.IsInteractionLookAtTarget(activator, hotspot)`
  (F:193622). [2.5-untested]
- **A lead.** `PlayerPuppet.OnIncapacitated` (F:49362) turns on a layer
  named `Revive` when V is dead, and `ScriptedPuppet.OnResurrected`
  (F:22158) turns `Grapple`, `TakedownLayer`, `AerialTakedown` and
  `NewPerkFinisherLayer` back on: a player template may carry an
  interaction component of its own with a `Revive` layer. [unverified]
- **Measured on a running game** (instance b, 2026-11-22, a stand-in
  body `Character.TandemStandInWa`, Panam's template): its descriptor
  links `Grapple`, `TakedownLayer`, `Loot` (+ `QualityRange_*`),
  `AerialTakedown`, `GenericTalk`, `ReturnTalk`, `BossTakedownLayer`,
  `MassiveTargetTakedownLayer` (each a `DeviceVisualizerDefinition`,
  `LookAt`, not dynamic), `NewPerkFinisherLayer`, `RemoteTakedownLayer`
  (`Proximity`); `GenericTalk` and `ReturnTalk` are off by default. Panam's
  record's `objectActions` start with `GenericInteraction.PickUpBody`,
  `.Talk` (UI `Interactions.GenericTalk`, caption `LocKey#312`, "Talk"),
  `.ReturnTalk`, then the takedowns. [2.5-verified]
  - The game's prompt is built from the choices a layer holds **as it
    activates** (vanilla's `OnInteractionActivated` pushes the record's
    choices then): a choice set from a later tick shows only in place of
    one already up, never brings a prompt up. Set in the same event (a
    wrap after vanilla's handler), it shows. [2.5-verified]
  - `SetSingleChoice(choice, layer)` never showed a choice; `SetChoices([choice],
layer)` and `InteractionSetChoicesEvent` do. [2.5-verified]
  - The prompt shows `GetLocalizedText(localizedName)`, and the hub's
    `localizedName` is the **record's caption** followed by the choice's
    `caption` (`'LocKey#273 Trade'` read "Open"). A record caption
    `"LocKey#Tandem-Trade-Prompt"` (a Codeware localization key of
    `Text.reds`) shows our text ("[F] Trade"). [2.5-verified]
  - `GenericTalk` deactivates ~1.2 s after it activates and activates again
    a second later, our V still and looking at the body (the crowd talk's
    own logic, not ours); `ReturnTalk` stays active. [2.5-verified]
  - With a dialogue's choices on our screen (`UIInteractions.DialogChoiceHubs`
    not empty, our V at tier 2), the `ReturnTalk` layer of a vendor's proxy
    (Viktor's, our choice on it) never activated, our V 1.3 m in front of
    it looking at it for 2 s: 7 runs on 2026-12-06 (pair-listen-vendor,
    pair-listen-guest, a guest on instance c; the hub its own Viktor's
    dialogue's or mq033's mural's). No run has had that layer on a vendor's
    proxy with no dialogue up: whether the hub, the scene holding V or the
    proxy keeps it off is not separated. [2.5-verified]
- **A dump that crashed the game**: reading `HotSpotLayerDefinition`'s
  Codeware fields (`group`, `priorityMultiplier`, `areaFilterDefinition`,
  `gameLogicFilterDefinition` and the prereqs' class names) in a loop over
  a descriptor's layers: an access violation in the script VM
  (`Cyberpunk2077.exe+0x4753d00`). `tag`, `enabled` and the linked layers'
  `tag` and `visualizerDefinition` read safely. [2.5-verified]
- **Unknown until run**: which layers the `Interaction` component of V's
  own `player_*_tpp_cutscene.ent` has (`Prompts.reds` falls back to
  `GenericTalk` when it has no `ReturnTalk`). [unverified]

### 13.92 Contests: what the game's own data says of a fist fight, a race, a shooting competition (2026-11-20, read in final.reds, not run)

- **Fist fights** (Beat on the Brat and every other brawl): the quest puts
  the status effect `GameplayRestriction.FistFight` on V **and on each
  opponent**. Vanilla reads it on both: an NPC wearing it is aggressive
  whatever its preset (`ScriptedPuppet.IsAggressive`, `:21118`), is
  defeated, never killed, by a hit from or on a wearer
  (`NPCPuppet` `:128701`, `HitReactionComponent.CanDieCondition`
  `:185843-185847`), cannot be taken down by a wearer (`:514051`); a
  wearer's melee stimulus is ignored by bystanders (`:146182`); V's weapon
  wheel is fists only (`:239572`); devices read the tag `FistFight` on V
  (`:172198`, `:278038`). [2.5-untested]
- **Shooting competitions**: a status effect tagged
  `ShootingRangeCompetition` on V (`:246200`, `:542732`: the weapon states
  read it; the competition's scope is `Items.Lexington_Shooting_
Competition_scope`, `:71882`). [2.5-untested]
- **Races**: `GameInstance.GetRacingSystem(game).IsRaceInProgress()`
  (`RacingSystem`, `:189724`; also `IsAIVehicleRegistered(vehicle)`), read
  by the vehicle states (`:246236`, `:287898`); the race's HUD is a
  `VehicleRaceQuestEvent` on V's car (`vehicleRaceUI`: PreRaceSetup 0,
  CountdownStart 1, RaceStart 2, RaceEnd 3, Disable 4; `:94639`); the quest
  fact `sq024_current_race_checkpoint_fact_add` forwards checkpoints
  (`:94632`). [2.5-untested]
- **The race HUD, for co-op races** (2026-11-21, read in final.reds, not
  run): the car's `VehicleRaceQuestEvent` becomes a
  `ForwardVehicleRaceUIEvent` (mode, `maxPosition`, `maxCheckpoints`) queued
  to the UI system (`:97148`), heard by `hudCarRaceController`
  (`OnForwardVehicleRaceUIEvent`, `:415728`): every race's HUD, so its
  modes and counts are every race's. The checkpoint count it shows is that
  same `sq024_…_fact_add` fact (`:415807`, read as `fact/maxCheckpoints`);
  the place is the native's blackboard `UI_ActiveVehicleData.PositionInRace`
  (`:415830`, out of `maxPosition`: the race's NPCs and V), which the clock
  tick writes back as the fact `sq024_current_race_player_position`
  (`:415839`). The clock tick is the car's own (`ToggleRaceClock`,
  `:94649`), from the quest's RaceStart. So the vanilla HUD takes one place
  and one count, no extra racers; driving it on another game would write
  that game's `sq024` facts. The NPC racers are cars the racing system
  registered (`IsAIVehicleRegistered`), driven by `AIVehicleRacingCommand`
  along a spline (`:294569`). A car's engine can be held by the quest's own
  `VehicleQuestToggleEngineEvent` (`toggle`, `lockState` Lock 1 / Unlock 2;
  `:94690`). [2.5-untested]
- **A race's route and rewards, for joiners** (2026-11-21, read in final.reds
  and the game's `tools/redmod/tweaks`, not run): the racing system shows no
  checkpoint list to scripts (`RacingSystem` has only the two calls above;
  its native layout is opaque, `unk48[0x130-0x48]`); the AI racers follow a
  `worldRaceSplineNode` named by the quest (`questvehicleRacingParams.
splineRef`). Script-side, a quest's map pins are journal entries
  (`JournalQuestMapPinBase`, children of an objective), placed by
  `MappinSystem.GetQuestMappinPosition(pinHash)`, the quest menu's own read
  of an objective's pins (`:360688`); `GetQuestMappinPositionsByObjective`
  gives an objective's (`:358454`). Whether a race's objective holds a pin
  per checkpoint is not known. The checkpoint holograms are LCD screens
  (`RaceCheckpoint_Record`, `RaceCheckpointSelector`, `:324769`). The Beast
  in Me's races pay `QuestRewards.sq024_finish_<race>_race` (XP: 486, the
  big race 728) and `sq024_win_<race>_race` (eddies: the badlands 3860),
  `<race>` badlands, big, city, santo_domingo
  (`quest_rewards/side_quests.tweak`); mq056's races (racing map pins
  `Mappins.mq056_*_poi`, `mappins_racing.tweak`) have no reward record.
  [2.5-untested]
- So a contest is told with no list of quests: the restriction (or tag) on
  our V, or the racing system's word. Arcade machines are minigames, a
  cyberpsycho is a fight like any other, rides are workspots or vehicle
  scenes: none is a contest here.

### 13.96 Spectating: what makes a scripted moment, a V the NPCs do not see (2026-11-21, read in final.reds, not run)

- **A V the NPCs do not see**: `PlayerPuppet.SetInvisible(isInvisible)`
  toggles its `senseVisibleObject` component off (`VisibleObjectComponent`,
  `:43505`; `IsInvisible()` reads it back, `:43509`). Vanilla's own use:
  the grace period after a spawn turns it off together with
  `GodModeSystem.AddGodMode(..., Invulnerable, n"GracePeriodAfterSpawn")`
  (`GracePeriodAfterSpawn`, `:39489-39500`), and optical camo
  (`:44037`). Every `ScriptedPuppet` has the same component
  (`GetVisibleObjectComponent()`, `:20573`), so a puppet's can be toggled
  too. [2.5-untested]
- **Holding V still**: `GameplayRestriction.NoMovement` (`:43866`, applied
  by the locomotion states, `:283592`, `:520797`) and
  `GameplayRestriction.NoCameraControl` (`:12857`, `:154482`), the records
  the game's own scripted modes use. [2.5-untested]
- **What a scripted moment is made of, as a game can read it of its own
  V**: its scene tier (`PlayerPuppet.GetSceneTier`, §13.16), status effects
  tagged `GameplayRestriction` (§13.45: movement rules a quest puts on,
  apart from weapons-only zones, and body or camera holds: NoMovement,
  NoCameraControl, ForceCrouch, the `CameraAnimation` tag), a vehicle its
  scene drives (the player state machine's vehicle state Scene = 7, tier 3+
  or the `VehicleScene` tag: §13.27), and another world (§13.26). None
  names a quest: the list is the same for the base game and Phantom
  Liberty. [2.5-untested]
- **The audio listener is the player's, not the active camera's**: a
  camera takes it only when activated with
  `CameraComponent.Activate(blendTime, shouldOverrideAudioListeners =
true)` (`:106188`, `Deactivate` the same, `:106190`); vanilla's camera
  takeover does (`TakeControlOverCamera`, `:102040`, `:102051`), and a
  braindance moves it by `AudioSystem.SetBDCameraListenerOverride`
  (`:45364`, `:149636`). A camera of ours activated with `false` leaves the
  listener on our V. [2.5-untested]
- **A puppet's head in first person**: the game draws V's own first person
  from its FPP head (no face, hair or headgear; the head groups `FPP`,
  `FPP_hairs`, §5) and dresses a TPP puppet with `Items.PlayerMaTppHead` /
  `Items.PlayerWaTppHead` (`:347449`). On tandem's puppet the head is its
  own mesh components (§13.4: morph target skinned meshes), each hidden
  with `IVisualComponent.TemporaryHide` (§13.26): which components by name
  (the meshes' `h0_`, `hh_`, `he_`… prefixes) is unmeasured
  (`tools/game.sh cmd story spectate parts` lists them). [unverified]

### 13.99 One journal change moves others: the engine's rules (2026-11-21, decompiled, not run)

What `JournalManager.ChangeEntryStateByHash(hash, state, notify)`
(`0x142bde814`) does: it finds the entry (vtable `+0x220`) and calls the
manager's `ChangeEntryState` slot `+0x268` (`0x1406c1a48` on 2.50), which
dispatches on the new state (`gameJournalEntryState`: Undefined 0,
Inactive 1, Active 2, Succeeded 3, Failed 4). Read with
`tools/re/decompile`; the class tests are the RTTI class globals
`0x143bc89c8` `gameJournalRootFolderEntry`, `0x143bc8a28`
`gameJournalQuestDescription`, `0x143bc8ac8` `gameJournalPhoneChoiceGroup`,
`0x143bc8ac0` `gameJournalPhoneChoiceEntry`, `0x143bc8b18`
`gameJournalMetaQuestObjective` (named from their registration functions).

- **The setter of one entry** (`0x140654c0c`) changes nothing when the
  state is the same, and **refuses Failed on an Inactive entry**; an
  ancestor that is a quest description is never changed for a child. It
  then calls the journal listeners (script callbacks included) at once.
- **Inactive** (and Undefined): that entry only.
- **Active** (`0x1406543ec`): the entry and **every ancestor up to (not
  including) the root folder that is not Active, whatever its state**
  (a Succeeded quest goes back to Active), top down. Then
  (`0x140d42168`): a phone choice group's children not Active go Active;
  a meta quest objective's group (slot `+0x240`) others go Inactive.
- **Succeeded, Failed** (`0x140d4201c`): the entry, then each **Active**
  child, and so on down from each child it changed: the recursion goes
  only through Active children, so an entry that is not Active keeps every
  descendant as it is (a done quest with an Active entry under an Inactive
  phase is a state the game makes, and Active on that entry climbs through
  the phase; read again 2026-12-22); a phone choice chosen (Succeeded)
  fails the other choices of its group.
- **The one-entry setter** is address-library hash 633488107 (2.51
  `0x1427DB190`, the same code shape as 2.50's): (manager, &entry handle,
  state, notify, 1 the entry or 2 an ancestor, 1 to call the listeners).
  `ChangeEntryState`'s Inactive path calls it once with (…, 1, 1); called
  so for any state it writes that entry alone. A guest's save held Active
  phases and objectives directly under done quests (q003_stout's phase
  stout and its objective, mq012_stud's 00_stud, call_panam,
  00_talk_judy…; 11 on c's save, 2026-12-22): no order of
  `ChangeEntryState` calls makes that (each Active climbs, each end ends
  its Active children), so the leave writes each entry alone
  (`engine/journal.cpp`).

So a journal cannot be put back by replaying each entry's old state once:
the order matters (an Active child reactivates its finished parent; a
finished parent ends its Active children), a Failed entry hidden as
Inactive cannot come back directly (Active first), and entries outside
the replayed list move too (a choice group's children, folders). What
tandem's mirror does about it: `docs/architecture/story.md`, "Saves".
Seen in game (2026-11-21, `story-gigs-apart`, before the fix): 176 own
gig entries given back in reverse order, 174 found again; 91 of 1150
entries not as before after the leave, 19 of 1318 the next session.
[2.5-untested]

### 13.111 Quest prefabs: how a phase loads an interior, and how another game can (2026-11-21, decompiled; the handler's place read live)

Read with `tools/re` on the 2.50 exe (`decompile`, `xref.py`, `asm.py`,
RTTI); one live read of a running 2.50 game confirmed the system's field.
Used by `plugin/src/engine/prefabs.cpp` (`docs/architecture/story.md`,
"Quest prefabs").

- **What a quest prefab is.** World sectors are tagged with the prefab
  they belong to (`worldStreamingSectorDescriptor.questPrefabNodeRef`,
  `worldNodeEditorData.questPrefabRefHash`); a phase lists the prefabs it
  needs (`questPhaseNodeDefinition.phaseInstancePrefabs`,
  `questQuestPhaseResource.phasePrefabs`: `questQuestPrefabEntry
{prefabNodeRef}`). The mode is `worldQuestPrefabLoadingMode` {Disable 0,
  ForceLoad 1}. [2.5-rtti]
- **The handler.** `questQuestsSystem` (0x300) creates a
  `questQuestPrefabsHandler` (0xF0) in its init (`0x140697564`) and holds
  it at **+0x100** (a handle; seen live: the object there is of that
  class). Its fields: +0x30 a `SharedSpinLock` (every phase change holds
  it); +0x38 the requests (id → prefabs, pending); +0x60 a sorted map
  GlobalNodeRef → count of phases asking (keys `DynArray<u64>` +0x60/+0x6C,
  counts +0x70); +0x88 the set not loaded yet (its listener's); **+0xB0
  `DynArray<{u64 ref, u8 mode}>`**, 16 bytes each (the layout of
  `questQuestPrefabsEntry`, what CDPR's cancelled multiplayer replicated as
  `questQuestsSystemReplicatedState.replicatedQuestPrefabs`): every prefab
  ever set, its mode now; +0xC8 the world streaming system;
  +0xD0 the next request id. [2.5-untested]
- **A phase's prefabs.** A phase instance's creation (`0x1402b13f0`)
  resolves its prefabs' NodeRefs and asks the handler (`0x140699f78`,
  request id kept at phase +0x84); each prefab's count goes up
  (`0x1406996c0`) and **0→1 calls `SetMode(handler, ref, ForceLoad)`**. The
  phase's end (`0x1402b1d30`) releases the request (`0x140698e24`): each
  count goes down (`0x140698f24`) and **1→0 calls `SetMode(ref,
Disable)`**. Both under the +0x30 lock. [2.5-untested]
- **`SetMode`** (hash **660547284**, `0x140699498`): looks the ref up in
  +0xB0; the same mode: nothing; else sets it (adds the pair when new) and
  queues `{ref, mode}` for the streaming system (`0x140699520`: under its
  SRW lock at +0x2E8, into its array at +0x2D8). No other effect, no
  check. The MP leftover that applied a replicated state (`0x142c9f548`)
  called it for every pair it was given: the engine's own "load another
  game's prefabs". [2.5-untested]
- **The streaming side** (`worldRuntimeSystemWorldStreaming`, 0x3E0; its
  update `0x14069b1fc` → `0x14069b450`): each queued pair finds the
  prefab's sectors (a map at +0x128 built from the sector descriptors); an
  unknown ref only tells the listeners "unknown" (state 2) and loads
  nothing; a new mode marks the sectors to stream in (ForceLoad) or out
  (Disable) and keeps the mode (+0x2A8). Listeners
  (`worldIQuestPrefabStateListener` vfunc +0xD8, `(listener, ref, state)`)
  hear 0 loaded, 1 not loaded, 2 unknown. The phone's holocall prefabs
  (`questPhonePrefabsListener`) and photo mode queue to the streaming
  system directly, not through the handler, so +0xB0 holds the quests'
  only. [2.5-untested]
- **Persistence.** Nothing above was seen being saved: a loaded save's
  phases start again and ask again. A guest never saves in a session, and
  its leave turns off what it turned on. [unverified]
- **What this makes possible.** The host reads +0xB0 (mode ForceLoad) under
  the lock once a second; a guest calls `SetMode` for the host's, under the
  same lock, as a phase does; off again only for those it turned on and no
  phase of its own counts (+0x60). One its own phase releases later goes
  Disable by the engine; the guest's next check puts it back while the
  host still has it. GlobalNodeRefs are hashes of the world data: the same
  in every game of the same version and DLC (Phantom Liberty is required).
  [2.5-untested]
- **What is inside.** Devices placed in a prefab's sectors have static ids
  (the same in every game) and follow the host's word like any placed
  device once streamed in (`devices.md`); its NPCs come from the host's
  quest spawners (`questSpawnManager` nodes the guest never runs), so the
  guest sees the host's as proxies; a population spawner set to spawn on
  start in such a sector would spawn the guest's own copy (a twin,
  `regions.md` §3). Not yet seen in game. [unverified]
- On 2.51: the handler's layout and SetMode's as above, at new addresses
  (§13.256). [2.51-offline]

### 13.112 The story's gates: the Watson lockdown and Dogtown's gate (2026-11-21, scripts and data read offline, not run)

- **Watson lockdown.** Act 1 (the data's `prologue` quests, q000 to q005)
  and Playing for Time (`act_01/q101_resurrection`) keep V in Watson; the
  journal names it ("Take part in more fights after the Watson lockdown is
  lifted", `mq025_psycho_brawl/psycho_brawl/barricade`). Vanilla reads
  `q005_done` as "past the prologue" (`RPGManager`'s minor activity XP,
  `final.reds:37349`) and `q101_done` (`HubMenuUtility.CreateMenuData`,
  `:332681`). tandem takes **`q101_done >= 1` as the lockdown lifted** (the barricades themselves read `watson_prolog_lock`, §13.191).
  [inferred: when exactly the barricades go, to see in game]
- **What the barrier is.** Players report road barricades and blocked
  bridges (physical, placed world nodes) that a glitch can get past, not a
  kill zone; `gameWorldBoundarySystem` has no script functions and the
  boundary is per player (`coop-quests-world.md` §6.3). The game's archives
  were not read here (no unpacker): which nodes, and whether they are
  prefab variants or quest prefabs, is open. [unverified]
- **Dogtown's gate.** Fact **`ep1_side_content >= 1`**, the pause condition
  of `ep1\openworld\combat_zone_gate\combat_zone_gate.questphase` (NCO,
  §7, on 2.31); the gate's entities in the resource list
  (`ep1\openworld\combat_zone_gate\entities\dogtown_gate_border_scanner.ent`,
  `loc_q303_combat_zone_gate_*` meshes). [2.31-only]
- **Where a V is.** `PreventionSystem.GetCurrentDistrict()`
  (`final.reds:138920`): `District.IsDogTown()` (`:193970`), and the
  district record's `Type()` up its `ParentDistrict()` chain (`:51044`)
  for `gamedataDistrict.Watson` (128). [2.5-untested]

### 13.131 The campaign's quest ids, as the 2.50 scripts name them (2026-11-21, read in final.reds, not run)

The scripts name no quest resource, but their facts, records and sound
events carry the quests' ids (`final.reds` line numbers), enough to name
the audit's moments (`architecture/scripted-moments.md`). The phase and
scene resource paths behind them are read in game (`tools/game.sh cmd quest
trace on`, `cmd story moments`). [2.5-untested]

- **q000, the prologue**: the lifepaths (`q000_corpo_scrollbar_office`,
  `_mirror`, `_disconnect`, `_after_meeting`: the Corpo office's scroll
  bars, `:379891`) and the VR tutorial (`q000_vr_*`; its V is a replacer,
  `Character.q000_vr_replacer`, `:39349`, `:39778`, which Elsewhere.reds
  counts as "playing as someone else", §13.26).
- **q001, The Rescue and The Ripperdoc**: the morning in V's room
  (`q001_in_v_room`, `q001_get_dressed`, `q001_took_vroom_jacket`), T-Bug's
  hack before the mission (sound `q001_sc_00a_before_mission_tbug_hack`,
  `:166154`), Viktor's visit (`q001_ripperdoc_done`, read by the
  cyberware capacity tutorial, `:42352`).
- **q003, The Pickup**: Royce (`Character.q003_royce_boss`, `:285074`), the
  plant's weapon containers (`q003_*_container`).
- **q005, The Heist**: Johnny's chip (`q005_johnny_chip_acquired`,
  `:362336`), Saburo's dog tag, `q005_done`.
- **q101, Playing for Time**: `q101_done` opens Act 2 (§13.112).
- **q112, Play It Safe**: Oda's fight (`q112_oda_*`, his `Oda.Masked`
  effect, `:294473`).
- **Bosses by quest** (`:285067-285083`): `q110_animals_boss`,
  `q113_boss_smasher`, `q114_main_boss_sasquatch`, `q116_boss_smasher`;
  `q104_turret_broken` (`:384488`), `q108_active` (`:379493`),
  `q115_thruster_start` (a sound, `:556838`). Which quests these are is not
  in the scripts.
- **q201 to q204, the endings' epilogues**: the achievement art each
  `q20N_done` picks, `:388490`: q201 the Devil, q202 the Star, q203 the Sun,
  q204 Temperance.
- **Phantom Liberty, q301 to q307**: Songbird's Blackwall holocall
  (`q301_holocall_blackwall`, `:381148`), the Chimera (`q302_sc_02_chimera_*`
  rumble cases, `:43549`), server cores (`q303_server_core*`), Farida
  (`q304_04d_farida_done`), Cynosure's shutdown and MaxTac
  (`q305_*_shutdown_*`, `q305_maxtac`, `:24066`), and q307's hub locked but
  for the journal (`q307_hub_disabled_except_journal`, `:332662`: the
  endings' sequence).
- **Side quests**: a braindance (`sq030_braindance_active`, `:380271`), the
  street races (`sq024_*`).

### 13.132 Whether the game lets V fast travel now (2026-11-21, read in final.reds, not run)

What `revive.md`'s "No far respawn out of a locked quest area" reads
(`TandemRevive.TravelLock`). [2.5-untested]

- `FastTravelSystem.IsFastTravelEnabled()` (`:50501`): no entry in its
  persistent `m_fastTravelLocks` (`FastTravelSystemLock`: `lockReason`, a
  CName, and an optional `linkedStatusEffectID`). Locks come and go through
  `EnableFastTravelRequest` (`OnEnableFastTravelRequest`, `:50653`; the
  static `AddFastTravelLock` / `RemoveFastTravelLock`, `:50764`), which
  quests send with their own reasons. The scripts' own reasons pass with
  the moment: `InCombat` (`:242893`), `InVehicle` (`:90614`),
  `PreventionSystem` (removed at `:138840`), `DEBUG` (non-final builds).
- A `BlockFastTravel` status-effect tag on V keeps fast travel points from
  registering (`RegisterFastTravelPoint`, `:50507`); the replacers (Johnny,
  the VR tutorial, mq304's assassin, Kurt) apply
  `GameplayRestriction.BlockFastTravel` (`:39769` on).
- `IsFastTravelEnabledOnMap()` (`:50394`) is **not** that test: its
  `m_isFastTravelEnabledOnMap` is set by `FastTravelMenuToggledEvent` from
  `OnEnterFastTravelMenu` / `OnExitFastTravelMenu` (`:50131`): true only
  while the fast travel menu is open at a terminal.

### 13.160 The quest's own fade, and the game's choice widget (2026-11-27, read in the 2.50 exe and final.reds; not run)

For `docs/architecture/parity.md` rows 1 and 3. F is `final.reds (2.50)`.

- **The quest fade** is a node of the render fx manager:
  `questSetFadeInOut_NodeType` (parent `questIRenderFxManagerNodeType`,
  size 0x48; `fadeColor: Color` at 56, `duration: Float` at 60, `fadeIn:
Bool` at 64; vtable 0x143179a18), held by a
  `questRenderFxManagerNodeDefinition` (`type` handle at 72). Its vtable
  holds only the type getter and the destructor (0x14120ce68); the only
  code referencing its class is its RTTI registration (0x1416a0c60,
  0x142410bd0). What applies the fade is the definition's runtime node
  instance, not in RTTI: still to find (from the definition's
  instance-creating slot), before a guest can fade the game's way
  instead of `Curtain.reds`. [2.5-verified offline]
- **The choice widget** (`dialogWidgetGameController`, F:405469) draws
  `m_data`, its copy of `UIInteractions.DialogChoiceHubs`, and ends each
  redraw (`OnInteractionsChanged`) in `m_root.SetVisible(m_AreDialogsOpen)`,
  set by `InteractionUIBase.OnDialogsData` (F:277754) from the board. A
  hub put in `m_data` by script while the board holds none is drawn and
  then hidden by the same redraw. An option's tag is the "[TAG] text"
  prefix of its `localizedName`, split by
  `DialogHubLogicController.UpdateDialogHubData` (F:405765), unless its
  caption parts carry tags (`GetCaptionTagsFromArray`, F:400197).
  [2.5-verified offline]
- **Input**: `ChoiceScrollUp`, `ChoiceScrollDown` and `ChoiceApply` are
  in the `InteractionActions` context, which `UIExploration` includes
  (`r6/config/inputContexts.xml`); `Choice1_Hold` is a 0.3 s hold of
  `Choice1` (`<hold action="Choice1_Hold" timeout="0.3" />`).
  [2.5-verified offline]

### 13.164 A scene's camera is a baked animation; the cut multiplayer ran scenes on every peer (2026-11-28, live RTTI of 2.50; not run)

For `docs/architecture/parity.md` row 1 (spectating): can a guest run a
scene of its own whose camera plays the host's camera track?

- **A scene's camera is a recorded animation, not a stream.** Its camera
  actor plays `scnCameraRid` (`animations: array:scnCameraAnimationRid`,
  each a `handle:animIAnimationBuffer` and `scnCameraAnimationLOD`, a
  trajectory and 3×7 float tracks, baked) through `scnPlayRidAnimEvent`
  (`animResRefId: scnRidAnimationSRRefId` into the scene's `.rid`
  resource, `animOriginMarker`, `actorPlacement`); the FPP events
  (`scnPlayFPPControlAnimEvent`) only blend, limit or smooth the player's
  own camera (`cameraBlendInDuration`, `yawLimitLeft`…,
  `enableWorldSpaceSmoothing`). No scene event or node takes a camera
  transform at run time, and a scene resource of ours cannot hold the
  host's track: it is known only as it plays. So "a scene of the guest's
  own playing the host's camera track" has no lever: the guest's watch
  camera (a camera entity placed every frame from `scene::CameraTrack`)
  is the only way to show a track that is streamed. [2.5-verified]
  (RTTI)
- **What the engine was built for instead**: every peer runs the same
  scene. `scnPlayerActorDef` acquires its performer by
  `findNetworkPlayerParams: scnFindNetworkPlayerParams` (`networkId`), so
  a scene can cast a network player; `scnISceneSystem` still exports
  `GetPeerIdDialogChoiceFactName` (dialogue choices per peer); and the
  quest system replicated its state (`questQuestsSystemReplicatedState`,
  `replicatedQuestPrefabs`). The cut multiplayer's path to a shared
  cutscene is each game playing the scene from replicated quest state,
  with its baked camera, the players cast by network id: the camera then
  needs no stream at all. [2.5-verified] (RTTI; never called)
- **Why it is not built**: that path runs the host's scene, and so its
  quest outputs, on the guest. Its other actors are found in the quest's
  context (`findActorInContextParams`), in the world
  (`findActorInWorldParams`, community entries) or spawned by the scene
  (`spawnDespawnParams`); on a guest those are its own frozen quest's
  (story sync) or the host's proxies, not the cast, so a scene started
  there finds nobody or spawns a second cast. Making it work means binding
  each actor to the host's proxy and suppressing every fact, reward and
  choice the guest's copy would emit: a scene engine of our own around
  the game's. Until that is designed (parity.md row 1, "Next"), the watch
  camera stays, registered as what it is. [unverified] What the cut
  multiplayer replicated for a scene was the scene system's own state,
  not the quest's; its entry, casting and outputs: §13.180.

### 13.180 Playing one scene on every game: the scene system's entry, its casting, the cut multiplayer's client path (2026-11-28, decompiled 2.50 exe and RTTI; not run)

For `docs/architecture/parity.md` row 1: can tandem take the cut
multiplayer's path (every game plays the scene, §13.164) instead of the
watch camera? Read with `tools/re` (`decompile`, `xref.py`, `addr.py`,
the RTTI dump) on the 2.50 exe; nothing was called in game.

**Starting a scene from code**

- **One engine call starts any scene, quest or not.** `scnSceneSystem`
  vtable (`0x1430f7d48`) **+0x230 = CreateSceneInstance** (`0x1405053f8`,
  hash 171003153; the thunk every caller uses, `0x1405053b0`, hash
  3166522547): `(system, out scnSceneInstanceId, raRef:scnSceneResource,
u64 ownerHash, params*, …, bool, out error String)`. It refuses (the
  empty id) when `(resource, owner)` already runs ("Cannot
  CreateSceneInstance %llu %llu", "Scene already exist!"). The params
  struct (ctor `0x1402cae4c`, hash 446828003; 2.51: §13.270) holds the location at +0
  (copied by `0x1402bcaa0`), a mode byte at +0x50, the entry point at
  +0x58, a **context-actor list at +0x98** (`DynArray` of 0x20-byte
  `{kind, EntityID, …}`), flags at +0xB8. [2.5-untested]
- **Then requests.** vtable **+0x1b0** (`0x1409dca60`, hash 2083726687)
  queues `{instanceId, {kind, debug label}}` under a lock (+0x298 =
  `0x1409dcaa0`, hash 2690000313; the queue at +0xA8, a counter at
  +0x540). Every non-quest caller sends kind 1 then kind 2 (prepare,
  start); the quest's listener sends 1, then **kind 9 with an entry-point
  name** (`ActivateSceneEntryPoint`, `0x140a2acac`, hash 3559855749); the
  cut multiplayer's cleanup sends 6 for a finished scene. The kinds'
  meanings are inferred from those callers. [2.5-untested]
- **The game itself starts scenes outside quests this way**, each under
  an owner hash of its own (a system id and a counter): the TV
  (`GlobalTvSystem_PlayScene`, `0x140670d20`, hash 3398506835), voiceset
  scenes (`0x140504c38`, hash 3763819169: the owner entity passed as
  context actor kind 1), chatter (`InterestingConversations_PlayScene`,
  `0x140791c38`, hash 3444523778: each participant as context actor kind
  3 or 4), radio announcements, the police radio, the loading screen. So
  no script function starts a scene, but a native can, as the engine
  does (`research/scene-replay.md` §1 found no reflected way). [2.5-untested]
- **The quest's scene node** (`questSceneNodeDefinition` execute,
  `0x140a2a018`, hash 1352280896) calls the same create through its
  listener (`SceneListener_CreateAndPrepareSceneInstance`, `0x1421fe230`,
  hash 4230174398) with the node's `sceneFile`, `sceneLocation` and an
  owner hash from its phase, activates the entry point its input socket
  names, and **collects the scene's fired output sockets** from a store
  keyed by that owner, as its outputs to the quest graph. A scene created
  under an owner no quest node knows fires its out sockets into nobody.
  [2.5-untested]
- **Keeping it in step**: no seek for an ordinary section; time control
  exists only for rewindable (braindance) sections
  (`scnScriptInterface.JumpRewindableSection`,
  `SetRewindableSectionPlaySpeed`); fast forward is a mode
  (`scnFastForwardMode` Default, GameplayReview). A copy can start at the
  host's start or at a named entry point (`scnSceneResource.entryPoints`),
  and follow a skip only by fast forwarding itself. Nothing found picks a
  choice option, forces a randomizer's (`scnRandomizerNode`: Random,
  IgnoreLastUsed, IgnoreAllUsed) or an xor's output, or feeds a node
  signal from outside. [2.5-untested]

**The cut multiplayer's client path, still compiled**

- **Run mode**: `worldRuntimeInfo` +0x40 is 2 on a client, 3 on a server
  (the `IsClient`, `IsServer` natives; `IsMultiplayer` is 2 or 3);
  single player is neither. [2.5-untested]
- **Server**: CreateSceneInstance, when the system has a replicator
  (+0xA68) and the mode is server, builds a `scnSceneSharedState` (0x148:
  resource +0x38, entry point +0x40, the create params +0x58, owner hash
  +0x118, instance id +0x120, `finishedOnClient` +0x140,
  `finishedOnServer` +0x141, `syncNodesVisited` +0x48) and sends it. A
  server plays no voiceset scene. [2.5-untested]
- **Client**: the replicator (`0x142ce8b2c`, hash 3618381882; reached
  from the net receive callback `0x142d0962c`, hash 1446782785) **plays
  the server's scene locally**: CreateSceneInstance with the state's
  resource, owner hash and params (its entry point), then requests 1 and
  2 (label "SystemSharedState"). A cleanup (`0x142ce91dc`, hash 1458247833) ends each state's scene (request 6) once its finished flags
  say so. This is the engine's own "a scene the host started, played on
  another game"; tandem can make the same three calls from a message of
  its own. Who reads `syncNodesVisited` (`scnSyncNodeSignal {nodeId,
name, ordinal, numRuns}`, the server's visited nodes) was not traced:
  if it steers a client's branches, it is the lever for choices and
  randomizers. [2.5-untested]
- **Choices per peer**: `GetPeerIdDialogChoiceFactName` returns a
  constant fact name (a global String at `0x143c0f370`, filled at run
  time; vtable +0x220, `0x142cef9e0`); `questMultiplayerChoiceTokenNodeDefinition
{timeout, compatibleDeviceName}`, `questMultiplayerJunctionDialogNodeDefinition`
  and the prereq `SelectedForMultiplayerChoiceDialog` exist; no 2.50
  script calls them. [2.5-rtti]

**Casting**

- **One dispatcher acquires every actor**: `0x140381d1c` (hash 3969919645) switches on the actor's `scnEntityAcquisitionPlan` (its
  entry's +0x28) and calls one resolver per plan: 1 findInContext
  (`0x140e6bbac`, hash 2962112565), 2 findInWorld (`0x140382544`, hash
  2677880933: resolves the `gameEntityReference`), 3 spawnDespawn
  (`0x1409d08d8`), 4 findInEntity, 5 spawnSet (`0x140382470`), 6
  community (`0x140e449b8`), 7 spawner and 8 findInNode (`0x140e6ba00`,
  hash 1037120594), **9 findNetworkPlayer** (`0x142d07e34`, hash
  3659936854). Each returns `{kind 2, EntityID +8}` or an error string;
  the dispatcher binds it to the performer (`0x1401e4138`). **A hook on
  the dispatcher, or on the bind, is the single point where a guest's
  copy could be handed our entities**: the host V's proxy for the player
  actor, the NPC copies for the rest. [2.5-untested]
- **findInContext** reads `scnContextualActorName` {Player 0,
  VoicesetHolder 1, Voice 2, SpecificVoicetagHolder 3, ContextActorName
  4}: Player and Voice give the local player (`gameIPlayerSystem` vfunc
  +0x1E0; with a peer set, one of up to 7 players matched on its +0x260;
  in multiplayer Player fails, "Not Supported in multiplayer"); 1, 3 and
  4 are looked up in the **creator's context-actor list** (params +0x98)
  by kind, voicetag or name. So a native creator hands entities to
  findInContext actors without a hook; actors with other plans (the
  story's NPCs, as their data has them) need the hook. [2.5-untested]
- **findNetworkPlayer runs in single player.** It asks
  `gameIPlayerManager` for its players (vfunc +0x208), sorts their peer
  ids (byte +0xC0), takes the `networkId`-th (an index, not a peer id)
  and returns that player's puppet's EntityID (vfunc +0x1F0, object
  +0xB0, +0x48). Single player's `gamePlayerManager` (vtable
  `0x1430cf520`) lists one player and returns it for any id
  (`0x142aee188`, hash 3808568678; `0x1419543b0`): networkId 0 is the
  local V, any other id fails. `mpPlayerManager` (0x128, vtable
  `0x14376d6e8`) held up to 7, found by peer (`0x142bec574`, hash
  116725490; `0x142bec6bc`, hash 2501846185). No session is needed to
  reach it; nothing in it names a remote V without the hook.
  [2.5-untested]

**What a guest's copy would emit**

- **Out sockets**: into the owner's store only: harmless under an owner
  hash of ours. [2.5-untested]
- **Quest nodes inside the scene** (`scnQuestNode`, vtable slot +0x148
  `0x1402b3ccc`, hash 3646963829) go through the quest node's **vfunc
  +0x168**, not the +0x158 that `QuestPhaseInstance::ExecuteNode` (§13.15,
  the freeze's hook) calls: for a signal-stopping node `0x14037ac14`
  (hash 2256484101); for a fact node its type's +0xF8
  (`questSetVar_NodeType`: `0x1401d38bc`, hash 2313433512, where the
  phase path's +0xE8, `0x1409ddcb0`, hash 885529461, writes the fact).
  Both in-scene paths queue work entries with the phase's own helpers
  (`0x1402b56ec`, `0x1402b7c14`) instead of acting at once: whether those
  pass through `ExecuteNode` later, so that the freeze already refuses
  them, is unknown. [2.5-untested]
- **Timeline events** (spawn, despawn, equip, mount, clue facts,
  gameplay transitions: `research/scene-replay.md` §2) act on the
  guest's world directly. No spectator or replica mode was found: the
  only mode scene code branches on is the run mode, and making the guest
  a "client" is global (every `IsClient` path in the scripts too).
  [2.5-untested]
- So the choke points are the owner hash (sockets), the actor dispatcher
  (who is acted on), and for quest nodes and events either the freeze
  hook (if test 2 shows it sees them) or a hook per node type and per
  event. [unverified]

**To settle in game** (on an instance; the test commands are
`story scene play …`, `scripts/tandem/SceneTest.reds` and
`plugin/src/engine/scenetest.cpp`, with `scene_test = on`; the create's
shape, from the TV's and the client's calls: `(system, out id, u64
resource, u64 owner, params*, extra* (0x38 bytes zeroed), u8 unread, out
CString error)`, refused as the invalid id `{0, 0, 0xFF, 0}`; a request
`{u64 kind, const char *label, 0, 0}`):

1. **Start**: CreateSceneInstance and requests 1, 2 for a short vanilla
   scene under an owner hash of ours: the scene plays (`IsEntityInScene`
   on its actors), request 6 ends it, a second create with the same owner
   is refused.
2. **Outputs**: the same for a scene with a `scnQuestNode` that sets a
   fact, on a guest with its story frozen: the fact before and after, and
   whether the `ExecuteNode` hook saw the node.
3. **Casting**: hook the dispatcher, log each actor's plan and entity for
   that scene; then hand one actor a spawned puppet: it plays the actor's
   animation.
4. **Network player**: a scene actor with plan 9, networkId 0 then 1: the
   local V, then an error.
5. **Live read**: `scnSceneSystem` +0xA68 (the replicator) and the run
   mode, in single player.

**Run in game** (2026-11-28, instances a hosting and c joined, 2.50;
scenario `story-scene-play`, the scene
`q101_07c_johnny_triggers.scene`, entry `johnny_triggers`):

- Test 1: **the create plays a quest scene outside its quest**: under owner
  `0x74616e6400000001` it ran (our V in a scene, tier 3, the wheelchair,
  Johnny, his lines, then its hub and V's lines once its choice was taken).
  A second create with the same resource and owner was refused: "Scene
  already exist! Scene state: running". **Request 6 does not end a running
  scene**: our V was still in it 14 s later (the cleanup's 6 follows a
  scene that finished; what stops one is not found). [2.5-verified]
- Test 2: **its quest nodes run**: on the host the scene wrote the journal
  (q101 "Playing for Time" objectives) and asked a time skip (both
  mirrored to the guest); **on a frozen guest the freeze refuses them**:
  the same scene there added 4 refused nodes, 3 held signals and a frozen
  phase to the freeze's counts. [2.5-verified] Not so: a scene's own quest
  nodes never reach the freeze's hook, and a frozen guest's count rises
  every second from its story's own repeats (§13.240). [2.5-static]
- Test 3: **the dispatcher hook sees every actor**: plans 1 (the player:
  entity `0x1`, our V, for both player actors), 3 (Johnny and the two
  third-person Vs: spawned), 5 (Misty: an EntityID found), 6 (the
  wheelchair: "not yet" until it streams). Handing an actor another entity
  was not tried. [2.5-verified]
- Tests 4 and 5: not run.
- **A scene started so holds V only by its own tier events**
  (2026-12-01, the 2.50 archives; `drink_generic_store` in game, b29):
  every scene's player actor is acquired `findInContext` (our V, found as
  in test 3); `gameSceneTier*Data` events are what put V in it. The
  generic vendors' `drink_generic_store.scene` (otherOpenWorld, its vendor
  `findInContext`) has none: it played as a tier-1 bark with one actor,
  V in no scene, so nothing of it was listened in (§14 of
  `scene-replay.md` needs tier 2). `mq000_01_apartment` (31 tier-4 events)
  and `misty_default` (dialoguesQuests, 8, its actor `spawnSet`) have
  them. [2.5-verified] (archives; the vendor scene in game)

**For co-op: every game runs the scene, or the host's scene streamed**
[unverified: a comparison from the facts above]

- **Feel**: the shared scene is native on the guest (animation, lipsync,
  cloth and props at its own frame rate, a cinematic scene's own camera
  cuts). But a scene has one player actor: cast as the host's V, the
  guest's own V is in no scene and stays parked as today, and in a
  first-person scene (most of the story) the guest sees from its own V,
  not through the host's eyes. Streamed, the guest sees the host's exact
  view, late by the network; a gap is a hitch.
- **Desync and branches**: each copy evaluates its own randomizers,
  conditions (the guest's facts are not the host's: its story is frozen),
  interrupts (distances, combat) and choice timeouts; nothing found forces
  the host's branch or seeks a section. Streamed: one authority, no
  branch to lose.
- **Story safety**: the copy runs quest nodes and timeline events on the
  guest; only out sockets are proven harmless. Streamed: the guest runs
  nothing of the scene.
- **Crash risk and fallback**: new engine paths (a hand-built params
  struct, a hook inside actor acquisition, workspots driving proxies that
  tandem's sync also drives). A copy that cannot bind its cast or
  diverges must end (request 6) and fall back to the watch camera, which
  must therefore stay. Streamed is that fallback.
- **Verdict**: the streamed path stays the general one. The shared scene
  is better only for non-interactive cinematic scenes (no choice,
  randomizer or quest node; a camera of their own), where the guest would
  get the scene natively: worth a narrow version once tests 1 to 3 pass.

### 13.167 An NCPD activity's pin, by its journal path, and its phase set from outside (2026-11-28, read in final.reds (2.50), Codeware's source and the 2.50 exe decompiled; not run)

For `docs/architecture/story.md`, "Open-world activities". F is
`final.reds (2.50)`; CW is Codeware's `src/` (MIT).

- **Which pins**: the game's own test for the NCPD scanner's pins is
  `MinimapPOIMappinController.IsNcpdScanner` (F:434330): the variants
  `MinorActivityVariant`, `Zzz06_NCPDGigVariant`, `GangWatchVariant`,
  `OutpostVariant`, `HiddenStashVariant` (all drawn `map_bounty`,
  `MappinUIUtils.MappinToTexturePart`, F:275587). [2.5-verified offline]
- **Their identity**: each is a `PointOfInterestMappin` (F:276234) whose
  `GetJournalPathHash()` names its `gameJournalPointOfInterestMappin`
  entry: static journal data, the same hash in every game. Codeware reads
  the same field (`Raw::PointOfInterestMappin::JournalHash`, +0x8C of the
  0x100-byte `gamemappinsPointOfInterestMappin`). Codeware's
  `MappinSystem.GetAllMappins()` lists every registered pin.
  [2.5-verified offline] [unverified: that every NCPD pin of the map is
  registered at once, wherever V is]
- **Done** is the pin's phase `CompletedPhase` (0; `gamedataMappinPhase`,
  F:1333): Codeware's `OpenWorldSystem` answers `completed` from it alone
  (`MakeActivityState`, `GetPoiMappinPhase` by the journal hash). The map,
  the minimap and the world pins read `IMappin.GetPhase()` at each update
  (F:275385, F:403273, F:434194) and dim a completed one
  (`CompletedPOIOpacity`). [2.5-verified offline]
- **Setting it**: no script function does (`MappinSystem` has
  `SetMappinActive`, `ChangeMappinVariant`, no phase setter, F:44139).
  The engine's own setter of a pin is `PointOfInterestMappin_SetPhase`
  (address-library hash 803085170, at 0x142d3f2c8; Codeware's
  `Raw::PointOfInterestMappin::SetPhase`), decompiled: `(mappin in rcx,
phase in edx, all 32 bits)`. It looks the pin's journal hash (+0x8C) up
  in its system's table of saved point-of-interest states (the pin's
  `MappinSystem` at +0xE0; the table at system +0x110: keys at +0x118, a
  count at +0x124, 6-byte records at +0x128 of phase u16, variant u16,
  active bit; lookup 0x140d6cf2c, the same one
  `GetPointOfInterestMappinSavedState`, 0x142d44f68, reads), and when the
  record's phase differs writes the new one there, under the table's
  lock: **the phase lives in the system's saved state, so it reaches the
  save.** Set to `CompletedPhase`, a pin the player tracks is untracked
  (system +0x1B8, 0x142d44a70). Then it tells its system the pin changed
  (0x142d3efc4: system vtable +0x390, unless the pin's +0x94 is set), and
  the map redraws it. A journal hash with no record is left alone (a
  phase other than completed returns at once). `IMappin.GetPhase` is the
  pin's vtable +0x190 (0x14104106c), which asks the object at +0xB0
  (its slot +0x20); the setter's answer is that object's slot +0x30.
  Codeware calls it `bool (mappin, phase)`. Its other path, the system's
  vtable +0x1D0 `SetPoiMappinPhase(journal hash, phase)`, is what its
  activity reset calls. [2.5-verified
  offline: decompiled with tools/re] [unverified in game: the drawn pin,
  and that GetPhase reads the record back; `openworld-guest` reads it]
- **The activity's scene** is a child phase of
  `base\open_world\minor_activities\open_world_minor_activities.questphase`
  (CW `QuestPhaseRegistry.cpp:10`) with its communities, spawners, facts
  and loot (CW `OpenWorldSystem.cpp`, `ProcessActivity`); holding that
  phase's nodes keeps a game from setting the scene again. A community
  already active from the save spawns its people all the same.
  [2.5-verified offline for the resource; the hold: unverified]

### 13.168 A map pin tracked again from outside; what Dogtown's open-world pins are (2026-11-28, read in final.reds (2.50) and the 2.50 exe disassembled; not run)

For `docs/architecture/story.md`, "Open-world activities". F is
`final.reds (2.50)`.

- **Who tracks a pin**: the world map's `TrackMappin(controller)` native
  (`gameuiWorldMapMenuGameController`, 0x142d5ca28) calls 0x142d5913c,
  which takes the controller's pin (its weak handle at +0xA0) and calls its
  `MappinSystem`'s vtable +0x220 with the pin's `NewMappinID` (pin +0x40),
  or +0x228 when there is none. +0x228 is 0x142d44a20, the same function
  the script native `MappinSystem.UntrackMappin` jumps to (F:51151); +0x220
  is 0x142d449bc (address-library hash 3769177737): under the system's
  lock (+0x198) it stores the id as the manually tracked pin (+0x1B8, what
  `GetManuallyTrackedMappinID` answers, F:51147, and what
  `PointOfInterestMappin_SetPhase` clears for a completed pin, §13.167),
  then tells the system (0x142d426a8: system, old id, new id). So
  `void (system, NewMappinID by value)` tracks a pin as the player does.
  Scripts read it back with `IMappin.IsPlayerTracked()` and give the id
  with `IMappin.GetNewMappinID()` (`NewMappinID.value`, Uint64, F:177615).
  [2.5-verified offline: disassembled with tools/re] [unverified in game:
  the drawn track, the GPS path; `openworld-track` reads it]
- **No script call tracks a given pin**: `MappinSystem` has
  `SetMappinTrackingAlternative`, `GetManuallyTrackedMappinID`,
  `UntrackMappin` (F:51145-51151) and no track; the world map's needs its
  controller. [2.5-verified offline]
- **Dogtown's open-world pins are points of interest** (corrected
  2026-12-06; the earlier reading, F:276540 and F:337908, had them outside
  the minimap's point-of-interest branch): `MinimapPOIMappinController
.CreateMappinUIProfile` gives `Zzz09_CourierSandboxActivityVariant` and
  `Zzz12_WorldEncounterVariant` their widgets inside its
  `IsExactlyA(n"gamemappinsPointOfInterestMappin")` branch (F:337488-337494),
  and the world map counts both among its gig pins (F:353536). Phantom
  Liberty's journal (`ep1\journal\cooked_journal.journal`, read with
  `tools/archive` `cr2w`) holds them as `gameJournalPointOfInterestMappin`
  entries: `ep1/points_of_interest/minor_activities/we_ep1_01`, `_05`,
  `_17` (world encounters, a phase variant, `DiscoveredPhase`),
  `ep1/points_of_interest/sandbox_activities/sa_ep1_*` (bounties
  `BountyHuntVariant` with a phase: `sa_ep1_1`, `3`, `4`, `7`, `8`, `9`,
  `104`; a gang watch `sa_ep1_15`; the rest, among them the airdrops
  `sa_ep1_30`-`39` and `300`-`306` and El Capitan's car deliveries,
  `Zzz09_CourierSandboxActivityVariant` as a `gamemappinsCommonVariant`:
  no phase, a dynamic pin of radius 10,000), `street_stories/sts_ep1_*`
  (Mr. Hands' gigs, the city's gig variants), `dogtown_gate/gate`. No
  `sandbox_activities` folder in the base journal. A pin's entry is
  `JournalManager.GetEntry(PointOfInterestMappin.GetJournalPathHash())`,
  the world map's own way (F:355395). No script system runs the airdrops
  (no airdrop class in F; only their loot status effects, F:41290): their
  quest phases do. [2.5-verified offline: scripts and archives] [unverified
  in game: a world encounter's pin reaching `CompletedPhase` when done]
- **Dogtown's quest phases** (2.50 archives, `tools/archive`): the
  Phantom Liberty root phase `ep1\quest\ep1.questphase` starts
  `ep1\openworld\ep1_open_world.questphase`, whose children are the twins
  of the city's `open_world_content`: `community\ep1_community`,
  `vendors\ep1_vendors`, `combat_zone_gate\combat_zone_gate`,
  `sandbox_activities\ep1_sandbox_activities` (the airdrops
  `ep1_airdrop_activities`, the car deliveries `courier_sandbox_activity`
  and `courier_spot`, `ep1_cyberjunkies`), `world_encounters\
ep1_world_encounters`, `street_stories\ep1_street_stories` (Mr. Hands'
  gigs `sts_ep1_*` and his gig calls `fixers\mr_hands\phases\
mr_hands_fixers_loop`), `dynamic_events`, `combat_zone_convoy`,
  `combat_zone_drones`, `mini_world_stories`, `world_stories`, the
  stadium's chats, `vehicle_metaquest_ep1`, and the city's
  `base\open_world\fixers\mr_hands\scenes\mr_hands_new_scenes_activators`.
  `ep1\openworld\bugfixing\ep1_openworld_bugfixing` hangs from
  `ep1\quest\ep1_bugfixing`. None was in the freeze's lists before
  2026-12-06: every one was a story phase on a frozen guest.
  [2.5-verified offline]
- **What starts them** (2026-12-06, `ep1_open_world.questphase` read with
  `tools/archive` `cr2w`): `ep1.questphase` starts `ep1_open_world` from
  its `Base` input, unconditionally. In `ep1_open_world`'s graph, its
  input starts at once `combat_zone_gate`, `ep1_community` (both phase
  nodes with `unfreezingTriggerNodeRef` `#combat_zone_content_tr`,
  Dogtown's area), `q306_spaceport` and `mr_hands_new_scenes_activators`.
  Corrected 2026-12-06 (the graph's sockets followed node by node): a
  deletion marker (node 41) feeds two pauses. On `ep1_installed` (node
  38; a comparison with no `comparisonType` nor value written, read as
  "set" [inferred: the inline stadium phase pauses on
  `q304_stadium_escape_active` written the same way, then on `Less 1`, so
  the default cannot be "is 0"]):
  two inline phases toggling the world's boundary variants (the
  spaceport's, `combat_zone_boundaries_new`, Coastview's, West Wind's).
  On `ep1_active >= 1` (node 40): `ep1_vendors`, the mini world stories,
  a hub (node 11) starting `ep1_world_encounters`, the world stories, the
  billboard switcher and two inline phases (the stadium's chats with its
  crowds on `q304_stadium_escape_active`; the container zone's vehicle
  summon restriction), a variant toggle (`sts_ep1_07`'s fence), and a
  deletion marker (node 34) starting `ep1_sandbox_activities`,
  `vehicle_metaquest_ep1` and the pause on `ep1_side_content >= 1` (node
  33, Dogtown open): the street stories (Mr. Hands' gigs; they start
  `mr_hands_fixers_loop` at their input), `ep1_sandbox_activities` again,
  an inline phase (the data terminals' variants and fast-travel point),
  `ep1_dynamic_events` (Dogtown's trigger too), the convoys and drones.
  No node of this graph writes a fact, a journal entry, a call or a pin:
  open-world gating only (a router by tandem's rule, `story::Router`).
  `ep1_active` is set by `ep1.questphase` as Phantom Liberty's story
  opens (also `q110b`, `mq303`, `bugfixing.questphase`); `ep1_installed`
  by `ep1.quest` on every game with Phantom Liberty. So the communities
  and the gate run whatever the story's progress; the vendors and world
  encounters wait for Phantom Liberty's story to begin, the gigs and the
  rest for the gate's fact. [2.5-verified offline: archives] On a frozen guest of the
  test save (Dogtown shut), teleported into Dogtown: one line
  `freezing story phase` for `ep1_open_world` (depth 4) during the loading
  screen, then about 189 refused repeats a second (13,635 in 72 s, none
  before Dogtown): read as its trigger-gated phase nodes run again each
  frame while refused. [inferred from one run's counts, openworld-dogtown
  2026-12-06; the freeze's lines now name the node]

### 13.183 V's poses with no third-person animation: what the scenes and workspots author for each body (2026-11-28, read in the 2.50 archives with `tools/archive`; not run)

For `docs/architecture/fpp-poses.md`: the host's V in q101's wheelchair
showed on the guest as its puppet on the floor (2026-11-28, two instances).
Read offline from the 2.50 archives on the game machine (read only), every
file found by its class, not by a path list (`tools/archive/scan.py`: 7639
scenes, 2115 workspots, 3905 quest phases in the two game data archives;
55 files over 8 MB not read); the table:
[`data/v-poses-2.50.tsv`](../data/v-poses-2.50.tsv).

**Two bodies, two rigs**

- `player_{wa,ma}_fpp.ent` animate
  `base\characters\entities\player\player_{woman,man}_skeleton.rig`, with
  the deformation rig and a shadow rig (`shadow_rig_wa\shadow_rig_wa.rig`),
  and no head or face rig. `player_{wa,ma}_tpp.ent` (and the `_cutscene`
  pair) animate the humanoid base rigs (`woman_base.rig`, `man_base.rig`
  under `base\characters\base_entities\`; FNV-1a 64 10037276762472186253
  and 14264052059588999261, the man's as `Probe.reds` measured), the NPCs'.
  [2.5-verified] (archives)
- **An anim set names its rig** (`animAnimSet.rig`, rRef, +0x130), **a
  workspot the rig of each of its sets** (`workWorkspotTree.finalAnimsets[]
.rig`; `workWorkspotAnimsetEntry` 0x78, `rig` +0x8; the tree is
  `workWorkspotResource.workspotTree` +0x120): a body plays the entry whose
  rig is its own. [2.5-verified] (archives, RTTI)
- **A scene's player actor** (`scnPlayerActorDef` 0x100) names its body
  sets: `bodyCinematicAnimSets` (+0x68, ids) into
  `scnSceneResource.resouresReferences.cinematicAnimSets` (+0x150, +0x70;
  `scnCinematicAnimSetSRRef` 0x10, `asyncAnimSet` raRef +0x0). Its
  animations are `scnPlaySkAnimEvent`s on performer `actorId << 8 | 1`,
  each with its tier (`playerData.tierData`: a `gameSceneTier{N}Data`); its
  workspots are `questUseWorkspotNodeDefinition`s inside the scene with
  `paramsV1.isPlayer` (`scnUseSceneWorkspotParamsV1.workspotInstanceId`
  into `workspotInstances`, then `workspots`; `playerParams.tier`: `Tier3`
  or `Tier4`). `GameplayTier` 4 is `Tier4_FPPCinematic`. [2.5-verified]
  (archives, RTTI)

**What they author** (per body, woman / man)

- **Scenes**: 3540 have a player actor; 1751 play animations on it, and in
  **every one of them all the player's body sets are for the first-person
  skeletons: no scene has a body set of its player on a base rig**. Their
  events' tiers: 4 in 1650 scenes, 3 in 47 (q105's dollhouse among them),
  none set in 483 (the section's). 13 play recorded (`.scenerid`) clips on
  the player. A third-person V in a scene's shots is another actor the
  scene spawns, on a base rig (`V_tpp_female`, `V_tpp_male` in q101_07c):
  264 scenes have one. [2.5-verified] (archives)
- **Workspots a scene puts the player in** (distinct): 440 / 489 first
  person only, 32 / 30 with a set for the base rig holding every animation
  the tree plays, 10 / 8 with one holding some (partial), 84 / 39 with no
  set for that body. The scenes' seats, beds, floors and chairs are first
  person: q101's wheelchair (`player__sit_wheelchair__sit_around__01`),
  bed, shower, crawl and kneel; Viktor's chair
  (`q001_04_ripperdoc__sit_ripper_chair_lean180__*`,
  `player__sit_ripper_chair_lean_back__01`); the scenes' car seats
  (`player__sit_car__*`, 33, workspots, not the vehicle's seat); bathtubs
  (`player__sit_bathtub__wait__01`, `q114__player__sit_bathtub__*`),
  medical beds (`player__lie_medical_bed__01`), Mikoshi's
  (`q116__player__*`, q204's embedded trees), Phantom Liberty's q306
  (`ep1__q306__synced__player__*`), the cuffed prologue
  (`q000__synced__player__lie_ground__cuffed__01`), grabs
  (`synced__corpo_grabs_player__player__01`), sq023's braindance and cross.
  Authored for the base rig too: q101's floor
  (`q101_07c__player_lying_on_ground`, the generic NPC lie-on-ground
  sets), `q110__player__sit_tub__01`, two rail smokes, the mirror's
  `mq062_07_bathroom_mirror_tpp`. [2.5-verified] (archives)
- **Every workspot with a set for V** (device and community ones too): 727
  / 685 for the base rig, 125 / 104 partial, 476 / 538 first person only.
  [2.5-verified] (archives)
- By the brief's cases (by name, research only; distinct workspots, the
  woman's, base rig / first person only): sitting 97 / 93; lying 19 / 40;
  beds 10 / 26; car seats 47 / 33; bars 23 / 12; tables 25 / 12; ripperdoc
  chairs 3 / 11; braindance chairs 6 / 4; bathtubs 4 / 3; Mikoshi 3 / 4;
  PL's q306 5 / 3; showers 0 / 4; the wheelchair 0 / 1. [2.5-verified]
  (archives)

**V's face**

- The first-person template has no head: the host's game animates no face
  for its own V. [2.5-verified] (archives)
- **V has lipsync**: `lang_en_voice` holds 729 anim sets on
  `base\characters\head\pma\h0_001_ma_c__player\h0_001_ma_c__player_skeleton.rig`
  and 227 on
  `base\characters\head\pwa\h0_000_pwa_c__basehead\h0_000_pwa_c__basehead_skeleton.rig`
  (from the archive's dependency lists), clips named `m_`/`f_<string id>`,
  both voices, as NPCs' are (`research/scene-replay.md` §4); the female
  head has an `animFacialSetup` on that skeleton (`basegame_4_appearance`).
  The paths the scenes name for the player's set
  (`…\lipsync\en\<scene>\v.anims`) are not in the archives: the language's
  lipmap resolves them. The modding wiki's "V has no lipsync" describes its
  generator. [2.5-verified] (archives)
- **`Localization_LoadLipsyncs` is no attach**: address hash 1488657506 is
  `0x140356ae4`, `(manager, bool)`: it builds the language's lipmap path
  (`0x140356b6c`, hash 712385616, from a global's +0x198), stores it at
  `manager+0x180` and loads that resource into `manager+0x188` through
  `0x1403d234c` (hash 1157708450, a load request); its one caller is
  `0x1402c92f4`. It puts no clip on an entity: the scene system's
  per-actor lipsync attachment: §13.184. [2.5-verified] (decompiled)

**For co-op** [unverified: a rule from the facts above]

- Whether a pose has a third-person animation is the resource's own
  statement: a workspot's sets' rigs against the puppet's, a scene's player
  body sets' rigs against it, read at run time, no list (`fpp-poses.md`).
- A scene's animations of the player are first person in the whole game:
  at tier 4, V's body in a scene has nothing for a puppet. The tier-3 ones
  (47 scenes) are told by V's own game: its player state machine's
  `StateGameScriptInterface.IsSceneAnimationActive()` (`final-2.51.reds`
  236701, a native of the state interface only), which vanilla asks in
  `ForceIdleDecisions.EnterCondition` and `ToStand` (549624-549635: V held
  in ForceIdle while a scene animates it); no blackboard value says it.
  [2.5-static] Sent as `PlayerState`'s `kMoveSceneAnim` (`fpp-poses.md`).
- V's face cannot be streamed (no source); its clips are in every game's
  archives, in each language.

### 13.184 Where a scene attaches lipsync to an actor: the lipmap lookup, the per-performer anim-set requests, the face component (2026-11-29, decompiled 2.50 exe and RTTI; not run)

For V's face on a puppet (§13.183). Read statically with `tools/re`
(Ghidra, xrefs); the game was not run. Every fact below is
[2.5-untested] (decompiled) unless tagged otherwise.

**Loading: one set per actor, chosen by scene and voicetag**

- The scene instance's preparation is a state machine, `0x1402c92f4`
  (hash 1344613639; state at `instance+0x1584`; caller `0x1402b5208`,
  hash 1851941360). Its resource loader lives at `instance+0x868` (the
  "manager" of §13.183's `Localization_LoadLipsyncs`); the scene resource
  is `instance+0x150` (a `scnSceneResource`: `actors` +0x80, stride 0x1E0;
  `playerActors` +0x90, stride 0x100; `resouresReferences` +0x150, a
  `scnSRRefCollection` whose `lipsyncAnimSets` is +0x50, 0x20 each).
- State 2 loads the language's lipmap into `loader+0x188`
  (`0x140356ae4`, §13.183); state 4 waits for it; **state 5,
  `0x1402c8d78` (hash 536495046)**, walks every `scnActorDef` whose
  `lipsyncAnimSet` (+0x1A8) is not the invalid id (global `0x14392deb8`)
  and whose `voicetagId` (+0x8) is not 0, then every `scnPlayerActorDef`
  the same way (`voicetagId` +0x20, `lipsyncAnimSet` +0xD8), and calls
  `0x1402c8e90` (hash 1340945009) for each with
  `(loader, resouresReferences, &instance+0xB8, actor index, &voicetag)`.
- `0x1402c8e90` checks `loader+0x188` holds an `animLipsyncMapping`
  (class global `0x143bbd508`) and looks it up with **`0x1402c90e0`
  (hash 1565927048)**: a binary search of `scenePaths` (+0x48, sorted
  `Uint64`) for the 8 bytes at `instance+0xB8` (the scene's key), then a
  linear search of that entry's `actorVoiceTags` (`sceneEntries` +0x58,
  0x20 each) for the actor's voicetag CRUID; the hit is the same index in
  `animSets` (a path hash). With no hit it falls back to the scene's own
  `lipsyncAnimSets[actor index]` (async ref +0x18, else +0x0; the
  `…\lipsync\en\<scene>\v.anims` paths that are not in the archives,
  §13.183), and past the array's end it queues an empty handle. The load
  request (`0x1403d234c`) goes into a ring at `loader+0xF0` (capacity
  +0xF8, count +0xFC, head +0x100).
- State 7, `0x1402c91d8` (hash 2534021615), moves each loaded set, in
  that order, into the array `loader+0x70` (16-byte handles; empty where
  the load failed). The set is found later by the actor's
  `lipsyncAnimSet.id` as an index into that array, so the ids follow the
  actors' order (NPC actors, then player actors) as compiled; not
  checked against a scene file.
- **So the player actor's set is picked at load by (the scene, the player
  actor's voicetag)**, not by the entity that will play it: no entity is
  read on this path.

**Attaching: an anim-set request per kind, applied to the acquired entity**

- State 8 calls `0x1402c9f30` (hash 3491828114) once per actor id
  (`instance+0x718`; ids below the NPC actor count are `scnActorDef`s, the
  rest `scnPlayerActorDef`s). It builds the performer's requests:
  `0x1402cb114` (hash 3929361458) for an NPC actor, `0x14128da90` (hash 3616166156) for a player actor, one request per kind: **0** `animSets`,
  **1** `facialAnimSets`, **2** `cyberwareAnimSets`, **3**
  `deformationAnimSets`, **4** `bodyCinematicAnimSets`, **5**
  `facialCinematicAnimSets`, **6** `cyberwareCinematicAnimSets`, **7**
  `lipsyncAnimSet` (`0x1402cb7c0`, hash 686117276, skips the invalid id).
  NPC actors get further requests (`0x1402caf0c`, `0x1402cb494`,
  `0x1402cb558`, `0x1402caa10`), player actors none. The list goes with
  the actor's acquisition request (`0x1402ca140`, hash 1511546850: a
  request id from a counter at +0x31C of the acquirer).
- A request (0x50, vtable `0x143042178`; ctor `0x1402cbefc`, hash 3759548164) holds the scene's key (`instance+0xB8`…`+0xD4`) at +0x8, the
  kind at +0x28, flags at +0x30 and the resolved sets at +0x40 (0x18 each:
  a set handle and a byte 0x80). `0x1402cc2a8` (hash 3539880448)
  resolves each id through a per-kind table (`0x145073750`, stride 0x48):
  kinds 0–3 index `loader+0x30/+0x40/+0x50/+0x60`, kinds 4–6 go through
  `0x1410badd4`, **kind 7 indexes `loader+0x70`** (`0x14220bc10`, hash
  1912746313).
- **Apply** is the request's vtable +0x20, `0x1402cbc90` (hash
  2037587860; remove is +0x10, `0x141193db4`, hash 3565951571), reached
  virtually: per kind it calls one handler (`0x145073e40` table); kind 7's
  is `0x141287c68` → `0x1402cd664` (hash 508642749), as for every kind
  but 4 (which sorts its sets by rig, `0x1402cb950`). Its argument is the
  performer's holder: the entity at +0x40, its
  `entAnimationControllerComponent` cached at +0x60 (`0x1402cc680`, hash
  2745707719); for the cyberware kinds 2 and 6 another controller, found
  through the entity's components (`0x142d25f30`, hash 3944101578),
  cached at +0x50 (`0x142d2785c`, hash 1683501163).
- `0x1402cd664` first finds the kind's target component (`0x1402cd6d8`,
  hash 5188593; table `0x1450739a0`). For kinds 1, 5 and 7 that is
  `0x141160124` (hash 3044616019): the entity's components (handles at
  `entity+0xA0`, count +0xAC), each searched with `0x140205c64` (hash
  3830007134, recursing into a component's list at +0x70, count +0x7C,
  from the `u16` at +0x80) for an **`entAnimatedComponent` (class global
  `0x143bc3020`) whose `rig` (+0x138) is loaded and whose rig's
  `trackNames[0]` (+0xE8) is `faceEnvelope`** (`0x1403a6f9c`, hash
  2352417147): the face rig. **No face component: a facial or lipsync
  request is dropped** (`0x141917864`, hash 173085316, is true for kinds
  1, 5, 7), silently; the other kinds are applied without one.
- Found, `0x1402cbeac` (hash 1228418931) appends the sets to the
  controller's scene sets (`controller+0xE8`, `0x1402cbdf8`, hash 1396581904) and `0x1402cbf78` (hash 2503290382) → `0x1402cbfd0` (hash 3630771354) queues them with the face component as their target
  (`controller+0xD8`).
- `entSceneAnimSetEvent` reaches the same two functions: the controller
  registers a handler for it (`0x1411a6250`, hash 3786490785, from the
  controller's event table `0x1411a5724`, hash 3626049085); the handler
  `0x1429b6958` (hash 3789299141) takes the sets at event +0x40 (event
  +0x48/+0x4C: capacity, count) and, when the byte at +0x50 is set, calls
  `0x1402cbfd0` with no target, else `0x1402cbdf8`. The event's
  constructor (`0x142985ab8`) is only called through its class: no code
  of the scene system makes one.

**Playing a line**

- `scnDialogLineEvent`'s vtable +0xE0 (`0x140891564`, hash 844443047)
  reads the screenplay line (`scnscreenplayDialogLine`, 0x28) and, when
  the line's flags have bit 2, queues an animation command (`0x14088fbc8`,
  hash 3871310582; vtable `0x14308b4e0`) on the speaker's performer
  (`scnscreenplayDialogLine.speaker` +0x4) with both clip names
  (`femaleLipsyncAnimationName` +0x20, `maleLipsyncAnimationName` +0x18).
  Which of the two plays (body or `voParams.alwaysUseBrainGender`) and how
  the command finds the clip in the controller's sets was not traced.

**For co-op** [unverified: a rule from the facts above]

- A puppet gets V's lipsync from a scene when it is the entity the
  scene's player actor is acquired as (§13.180's findNetworkPlayer, or a
  scene copy cast with the puppet): the set is chosen by scene and V's
  voicetag, the entity only has to carry a face rig whose first track is
  `faceEnvelope` (an NPC-style head on the puppet's own components or
  their sub-lists). Whether V's third-person head (an item) is reached by
  that search is open; a first-person V has no face (§13.183), so the
  host's own V drops the request.
- Outside a scene there is no caller to borrow: the set would have to be
  loaded by hand (the lipmap's path for the scene key and V's voicetag)
  and pushed with the face component as target (`0x1402cbfd0`, or
  `entSceneAnimSetEvent`, whose layout is decompiled only), and the clip
  played by a line's animation command, which only a scene issues.

**Outside a scene, NPCs' barks too are scenes** (2026-12-05, the 2.50
archives' path list and the RTTI dump; not run)

- The base game's generic barks are 1,058 `.scene` files under
  `base\open_world\voicesets\` (`civ_depr_f_01_enus_30.scene`…), and a
  voicetag names its voiceset's scene (`locVoiceTag.voicesetScenePath`,
  `locVoiceTagListResource`); a voiceset scene has its lipsync sets as a
  story scene does (`…\scenes\lipsync\en\sts_wbr_jpn_02_lauren_voiceset_ovr\lauren_costigan.anims`).
  [2.5-verified] (archives, RTTI)
- `DialogLineEvent` is `gameaudioeventsDialogLine` (`data`:
  `audioDialogLineEventData`, no clip name, no scene): an audio event.
  No reflected function or event plays a facial clip by name: faces are
  reached through `ReactionManagerComponent`'s facial presets,
  `AnimFeature_FacialReaction` and `AnimFeature_PhotomodeFacial`.
  [2.5-rtti]
- So the game lip-syncs a line only where its scene runs with the speaker
  as an actor, an NPC's bark included; a puppet voicing a V line by
  `DialogLineEvent` gets no lipsync. [2.5-untested] (no screenshot yet)

### 13.191 What sets the world a quest leaves behind, and what a guest's game rebuilds from the host's facts (2026-11-29, read in the 2.50 archives with `tools/archive/worldstate.py`; not run)

Every `.questphase` and `.quest` of the base game and Phantom Liberty
(3,905 phases, 738 quests, the cached gamedata archives) read by their
exports. Used by `docs/architecture/story.md`, "The host's world".
[2.5-untested]

- **The world a quest leaves is set by its nodes, not read from its
  facts.** Counted exports: `questCommunityTemplate_NodeType` 34,017 (a
  community entry or a spawner: `action` Activate, Deactivate,
  Reactivate, ResetKillCount; `spawnerReference` NodeRef,
  `communityEntryName`, `communityEntryPhaseName`), spawn managers
  35,276, `questTogglePrefabVariant_NodeType` 9,464 (`params:
[{prefabNodeRef, variantStates: [{name, show}]}]`),
  `questShowWorldNode_NodeType` 1,795 (`objectRef`, `show`,
  `componentName`), device managers 9,964, phase prefabs (§13.111).
  Facts are the graphs' memory and conditions
  (`questVarComparison_ConditionType` 32,349 reads, `questSetVar_NodeType`
  30,093 writes). A game whose story phases never run (a frozen guest,
  `QuestPhaseInstance::ExecuteNode` refused) never acts on a story fact:
  setting the host's story facts there changes nothing the story owns.
- **What a frozen guest does read them with: its open world.** The phases
  the freeze keeps running (its six open-world roots, the minor
  activities, V's homes, every phase they import, and every phase under
  `base\open_world\` and `ep1\openworld\`: 2,618 of them by that rule) read
  the story's progress and build the city from it. 372 facts are written
  by a story phase, read by a running one, written by no running phase
  (a test or cheat phase's writes not counted) and are none of a V's
  (lifepath, body, Johnny, police, phone, codex, romance), an install's or
  a save's own. They are the world-visible facts
  (`core/src/host_world_catalog.inc`). Among them:
  - **the Watson lockdown is `watson_prolog_lock`**, written by
    `q001_ride_to_mb`, `q101` and `mq048`, read by the three
    `prolog_roadblocks` phases (`kab_`, `lch_`, `nid_prolog_roadblocks`:
    the `prolog_blockades` prefab variants), `open_world_content` (the
    metro stations' `prologue_blockade` variants), the Watson metro
    communities and the metro's fast-travel points. tandem's gate rule
    read `q101_done` (§13.112); the barricades read this fact;
  - **Dogtown's gate** is `combat_zone_gate.questphase` (running), which
    reads `ep1_side_content`, `q304_block_dogtown_gate`, `q302_started`,
    `q304_done`, `q304_04_trunk_entered`, `mq301_paco_trunk`; Dogtown's
    communities (`ep1_community` and its 20 children) read
    `ep1_side_content`;
  - `q101_done` and `q005_done` are read by the radio, the TV channels,
    Watson's street stories and fixers (Regina, `reggie.questphase`) and
    the internet's pages; the `*_default_on` facts by the vendors' and
    characters' default communities.
- **Community entries the story alone switches**: 4,296 (community
  NodeRef, entry) pairs appear only in story phases' nodes (333 in both,
  8,225 only in running phases). They are where the story puts its
  people (Jackie, Misty, the quest communities); on a guest they stay as
  its own story last set them, in its save. Codeware reads and switches
  them (`WorldStateSystem.GetCommunity(ref).GetEntries()`:
  `IsActive`, `GetName`, `GetPhases`; `ActivateCommunity`,
  `DeactivateCommunity`, `SetCommunityPhase`, coop-quests-world §6.2).
  What `GetPhases` returns (the entry's phases, or the one it plays) is
  not read. [2.5-verified] (Codeware)
- **World nodes and prefab variants the story alone toggles**: 633 of
  911 nodes and 2,219 of 5,202 (prefab, variant) pairs. Their state lives
  in `questWorldStateSystem` (0x1f8, no script function, no read in
  Codeware; the cut multiplayer's `questWorldStateSystemReplicatedState`
  has `nodeVisibilityMapArray [{globalNodeRef, visible}]`,
  `nodeCollisionMapArray`, `prefabVariants [{globalNodeRef,
[{variantNameKey, show}]}]`, whose fill was not found, §13.179).
  Codeware's `ToggleNode` and `ToggleVariant` set them by executing the
  same quest nodes; reading the host's needs the system's maps found
  (RE). [2.5-rtti]
- **Switching off a community entry whose NPCs are in the world crashes
  the game** (2026-11-29, instance a, two dumps the same): an access
  violation reading 0xD1 at `0x1422ca442` (a spin lock's acquire,
  `0x1422ca420`, under `0x141ffada0`), its object `0x1404d0e94`'s `this`
  null: that function locks `this+0xD1` and reads a transform (`+0x80`,
  or its component at `+0xA8` when its state `+0x156` is 4), called by
  `0x1404d2254` with `*(*(*arg3 + 0x18) + 0x30)`, a callback run by a
  `std::function` invoker (`0x1421394c0`) on a job thread. Seen 2 to 3 s
  after a run of `DeactivateCommunity` calls (Codeware) on entries near
  the player: a job still holding one of their entities read it after the
  despawn. The entries of a community share its spots and areas: with
  the entry's own entities checked alone (spawned, spawning, restored,
  reserved) the crash still came in 2 of 5 runs, on entries whose own
  lists were empty; checked for the whole community (its active entity
  ids and every entry's lists, #349), in none of 26 (2026-11-29, instance
  a: 20 runs switching entries, 6 setting the facts alone, none of those
  crashed either: the facts take no part). tandem switches an entry only
  while none of its community's entities exist, one every 0.25 s.
  [broken-on-2.5] (dumps, the runs; the job's own hold inferred)
- **What that crash read is a stub's state, not a body** (2.50's exe,
  2026-12-27): `0x1404d2254` calls `0x1404d0e94` on `*(stub + 0x30)`, the
  state §13.192's crowd walk reads (lock `+0xD1`, entity `+0xA8`), null in
  both dumps. `0x1404d0e94` has a branch for a state with no entity
  (`+0xA8` null: its own place, `+0x80`), so a missing body is no fault
  there; a stub whose state is gone is. A community's
  `GetActiveEntityIDs` keeps its ids with our V 1.7 km off and no body in
  the world, while an entry's spawned, spawning, restored and reserved
  lists were empty with five bodies 74 m from us (`own-hustle-gone`,
  2.51, one community, a minute). So "nobody stands there" does not show
  that a switch is safe, and a rule that waits for the active ids to end
  never switches off an entry that is on. That those ids are the stubs is
  inferred; whether a switch without bodies crashes was not tried.
  [2.5-static] (the ids: read in game)
- **How the game's quest node switches a community** (2.50's exe decompiled,
  2.51's read by its hashes): `questCommunityTemplate_NodeType`'s execute
  (hash 3875743817) calls the community system's slots: activate +0x1C0
  (phase, if one) and +0x1B0; deactivate +0x1D0 (takes that community's
  pending requests off a list) and +0x1B8; a spawner's node (hash 2280466276)
  +0x1D8 and +0x1E0. +0x1B0, +0x1B8 and +0x1C0 append to a queue at +0x48
  under the lock at +0xA0 (0x20 a request: entry, phase, id, kind), and the
  node ends there. The queue is taken out by `0x1404676dc` (hash 1559565515),
  whose only direct caller in 2.50 is the system's own update (`0x14071edd0`,
  hash 975442861, between its other passes). Codeware's calls push the same
  request, then run that pass themselves on the script's thread: it swaps the
  queue under the lock and works through it with none, so it can run beside
  the system's own. That this is what crashed is inferred. tandem's
  (`communities.cpp`) push and leave it. [2.51-offline]
- **What firing the open world costs.** A running phase that a host's
  fact wakes goes on: it sets its own facts, switches its communities and
  variants, can start a fixer's call or a street story. None of it can
  be wound back in place with certainty (a phase past its pause
  condition does not return to it), so a game that took the host's world
  facts must never save that world: the guest's leave loads its own save
  (`docs/architecture/progression.md`, "The trip home"). [inferred]

### 13.193 Where `questWorldStateSystem` keeps the world nodes shown and the prefab variants (2026-11-29, game 2.50, exe read with `tools/re` (vtable, Ghidra); not read live)

The state §13.191's 633 story-only world nodes and 2,219 prefab variants
leave behind. `questWorldStateSystem` (size 0x1f8, vtable `0x14321f808`,
address-library hash 3068201805) holds them in sorted maps: a key array
(`u64` global node ref hashes, ptr +0, size `u32` +0xC), a value array at
+0x10 and a dirty byte at +0x20 (sorted on the next look-up, the
look-ups `0x142c4ff48`/`0x1407e899c`: a binary search, the key at the found
index compared). [2.5-ida] (exe, decompiled)

| Offset | Map                                                     | Values                                                                                              | Setter (vtable slot)                                 | Replicated into                   |
| ------ | ------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | ---------------------------------------------------- | --------------------------------- |
| +0x48  | the player's components shown (keyed by component name) | `u8`                                                                                                | slot 54 `0x140a82f08`                                | (none)                            |
| +0x70  | **world nodes shown**                                   | `u8` show, at +0x80                                                                                 | slot 55 (+0x1b8) `0x142c51948`, hash 3226605178      | `nodeVisibilityMapArray` (+0x08)  |
| +0x98  | nodes in a mirrors area                                 | `u8`, at +0xa8                                                                                      | slot 56 `0x142c518a4` (getter slot 57 `0x142c51124`) | `isInMirrorsAreaMapArray` (+0x18) |
| +0xc0  | a node's components (collision)                         | array of `{u64 component, u8, u8}` (0x10 each), at +0xd0                                            | slot 58 `0x142c513c0`                                | `nodeCollisionMapArray` (+0x28)   |
| +0xe8  | **prefab variants**                                     | array of `{u64 variant CName, u8 show}` (0x10 each; the array 0x10: ptr, size `u32` +0xC), at +0xf8 | slot 59 (+0x1d8) `0x1409bcb98`, hash 1577588875      | `prefabVariants` (+0x38)          |

- `questShowWorldNode_NodeType` (vtable `0x1430d8658`, its execute slot
  33 `0x140a82e64`): with `isPlayer` the player's component map (slot
  54); else the node's global ref resolved, then slot 55 (+0x70) with
  `show`, and for a node the streaming has as a prefab, slot 59 with
  variant 0 (the prefab's own visibility). [2.5-ida]
- The save (slot 41 `0x1409bcdec`) writes and reads +0x48, +0x70, +0xc0,
  +0xe8 and more; after a load +0x70 is applied per node
  (`0x1409bcac0`), +0xe8 per prefab and variant (`0x1409bd3c8`), +0x48
  and +0xc0 per component (slot 42 `0x140a5dc88`). The state is the
  save's: a guest's game holds its own story's. [2.5-ida]
- +0x1b0: a `questWorldStateSystemReplicatedState` (0x58: the four
  arrays at +0x08, +0x18, +0x28, +0x38) made by slot 63 (`0x142c511e8`);
  each setter also writes it when it exists and its owner's mode byte
  (`*(*(rs+0x48)+0x40)+0xC0`) is 3, the cut multiplayer's server
  (§13.179: its fill found). Null in a single-player game. [2.5-ida]
- To read the host's: the vtable checked against hash 3068201805 and
  slots 55 and 59 against their hashes, the class size 0x1f8; then
  +0x70/+0x7c/+0x80 and +0xe8/+0xf4/+0xf8, on the game thread (the
  setters run there, from quest nodes). To set them on a guest the
  engine's way: Codeware's `ToggleNode` / `ToggleVariant` execute a
  `questShowWorldNode_NodeType` / `questTogglePrefabVariant_NodeType`
  through its own quest phase executor, which a guest's quest freeze
  (`ExecuteNode` refused for story phases) must let through. Built
  (`engine/worldstate.cpp`, `docs/architecture/story.md`, "The overlay",
  item 5). [inferred]
- The setters' disassembly (2026-11-29, `tools/re/asm.py`): slot 55
  inserts the key at +0x70 and a byte at +0x80, then stores `show` at
  `values[index]` (a `DynArray<u8>`, its size beside the keys'); slot 59's
  values at +0xf8 are 0x10 apart, each a `DynArray` (ptr +0, size `u32`
  +0xC) of `{u64 name, u8 show at +8}`, the name compared as a `u64`.
  Neither shows or hides anything itself (the replicated state aside):
  the quest node that calls it does. Hash 3068201805 resolves to the
  vtable 0x14321f808 (`tools/re/addr.py`). [2.5-ida]
- On 2.51: the same offsets and slots, at new addresses (§13.256).
  [2.51-offline]
- **Where a variant stands** (2026-12-24): the world's two
  `all.streamingblock` files list, per sector, its `variants`: the prefab's
  ref, the name, `enabledByDefault`, the range of the sector's nodes it
  holds (`rangeIndex`), the sector's box and category. 1713 of the
  catalogue's 2218 have sectors, 1338 of them in one that is not a quest
  prefab's: those stream in on any game. Such a one, compact and off by
  default: `#loc_sq024_watson_racetrack_gameplay` `finish_barriers`, 22
  meshes and their collision about (-1047, 1499, 25.9), one sector
  (`exterior_-17_23_0_0`). [2.51-offline]

### 13.660 A quest's world node and variant switches only queue the change; its environment and cyberspace look (2027-01-02, the 2.51 exe decompiled, the 2.51 data counted; not run)

- `questShowWorldNode_NodeType`'s execute (hash 505815993, `0x142b26ba0`):
  the node's instance asked of the streaming, then `{instance, show}` and
  `{ref, show}` put in the visibility system's two maps (+0x120, +0x150)
  under its lock byte (+0x180); for a prefab, the streaming's prefab map
  (`0x140fad700`) as for a variant; then the world state's setter. Nothing is
  shown or hidden in the call. [2.51-offline]
- `questTogglePrefabVariant_NodeType`'s (hash 207103505, `0x142b280e0`), per
  (prefab, variant): `0x140fad700` sets the variant's byte in that map
  (+0x30 of its entry; with no lock) and hands its sector range on; 1 when the
  prefab has that variant. Then the setter (slot 59). So near the player or
  not, the call does the same; what streams goes at the streaming's own pass.
  [2.51-offline]
- A node's hash in the sectors (`worldCompiledNodeInstanceSetupInfo` +0x58)
  is the FNV-1a 64 of its whole ref **without its `#` marks**: with them only
  refs with no alias matched. Of the catalogue's 633 story nodes, 561 are in
  a sector (`isVisibleInGame`) or are a prefab with a variant `None`. A node
  the story only ever shows is hidden by default in 225 of 236, one it only
  hides shown in 46 of 47. [2.51-offline]
- **Quest prefabs**: 3230 refs in every phase's `phasePrefabs` and
  `phaseInstancePrefabs`; 607 in story phases alone. **Spawners**
  (`questSpawner_NodeType`, 5553 nodes): 735 that only story phases switch and
  no community node names. [2.51-offline]
- **Environment**: `questPlayEnv_NodeType` (32 nodes; execute hash
  1408703455, `0x142c67180`): loads `envParams`, keeps it in
  `questWorldStateSystem` (slot +0x1E8 on, +0x1F0 off) and adds an area to
  the environment system (+0x48 of it) with its blend time. Ten `.envparam`s:
  the sandstorms (`q202`, `mq056`, `sq024`, `sq004`), the valley's dust
  (`q114`), Mikoshi's sky (`q101`, `q110`, `q114`), clouds, a mini story's.
  `questSetCyberspacePostFX_NodeType` (12 nodes; hash 3655934097,
  `0x142bec700`) calls the post effect system's +0x1B0 or +0x1B8.
  [2.51-offline]

### 13.216 How a vendor's default dialogue waits for V: its talk choice's reach; where Misty and Viktor stand (2026-12-05, read in the 2.50 archives with `tools/archive/cr2w.py` and `task re:sectors`; not run)

- `misty_default.scene` (dialoguesQuests): entry `live_in` (node 1) runs
  five branches at once; its notable point `misty_default_choicehub` is
  choice node 4, whose options (each behind facts: `q001_done`,
  `misty_dd_is_call`, `misty_tarot_tried`…) lead to sections of Misty's
  lines (section 6: `scnDialogLineEvent`s). The choice is offered by an
  interaction shape on her: `scnInteractionShapeParams` preset `small`,
  indication and activation range 2.8 m, `activationYawLimit` 82°, a
  nameplate mappin. So the scene plays and holds its actor from the
  start, and says nothing until V comes within 2.8 m of Misty, faces her
  and takes the choice: from Viktor's clinic (31 m) she never spoke.
  Its actor 0 is acquired by `spawnSet` (`#misty`, entry `misty`).
  [2.5-static]
- `victor_vector_default.scene`: entry `victor_vector_default_start`; its
  choices' shapes have `activationYawLimit` 360° (preset `Dialogue` on two),
  no custom range. [2.5-static]
- Where they stand (2.50 sectors, AI spot nodes): `ws_misty_default`
  -1543.33 1197.88 15.88, yaw 129 (her counter, facing the customer's side;
  `mq033_ep1_misty_stands` the same); `q001_ws_jackie_at_misty_counter`
  -1544.43 1197.09 15.86, 1.35 m in front of her (the `misty-counter`
  fixture, facing her: yaw -54); `ws_victor_vector_default` -1542.59
  1230.24 11.52 (his stool; 5.03 m from the `vik-clinic` fixture, not 3.6:
  `scene play state` read 5.026 m, 2026-12-06, and his talk choice never
  came up there; `vik-stool` is 1.3 m from it). [2.5-static]
- Misty's entity (`dynamic: '9002148'`, `Character.Misty`) came into the
  host's world on its first tick at the clinic (the attitudes' fresh-NPC
  line), yet `GetNPCsAroundObject` (the targeting system's
  `GetTargetParts`, `TargetingSet.Complete`) did not list it: the host never
  shared her (npc 0 at 31 m, 4 s on) while a guest there listed her 25 s
  after arriving and held its own back (covered, not engaged). Why the
  targeting system leaves her out is not read. [inferred]
- Misty is not at `ws_misty_default` when V comes in: she meditates at
  `mq033_misty_meditation` (§13.240), 3.9 m from the `misty-counter`
  fixture. [2.5-verified]

### 13.240 Why the guest never took Misty's talk choice (pair-listen-vendor): its hub came up, then went; the host's hub at her counter is mq033's; a scene's own quest nodes never reach the freeze; where Misty stands (2026-12-06, pair-listen-vendor's 6 failed runs and both games' logs, the 2.50 archives with `tools/archive/cr2w.py`, the 2.50 exe with `tools/re` decompile)

- **The guest's own hub was up as its scene began**: `Listen.reds`
  `HubUp` (a hub on its `UIInteractions.DialogChoiceHubs` board) was true
  at its first sample: the host logged `Rook chooses: their options are
theirs` 44 ms after the guest's play began (10:25:00.679). `test choice`
  read 0 hubs 27 s and 43 s on. Between, 11 s in, the guest held its own
  Misty back (the twin of the host's npc 4: `TandemProxies.Pacify` (AI,
  senses and their map pin, bump, threat tracker, squad), reactions off,
  faded) and lent her 0.16 s later (`Wake`, faded in). The scenario's
  first 15 s wait for a line without a pick. Which step took the choice,
  or whether it went before, is not read. [inferred]
- **The host's Misty hub is its story's**: the hub up on the host at its
  counter with no test scene playing (1 option, "Saw a weird image in
  town", 10:24:57, mirrored to the guest as hub 7700008 with the co-op
  marks) belongs to `mq033_1_first_grafitti.scene` (path hash
  `0x1258af3d5ae68c44`, minorQuests: important; Fool on the Hill), classed
  a second later. Whether pair-listen-host's pick takes it rather than
  `misty_default`'s is not read (at 02:46 a hub of 6 options came up on the
  host as its test scene began, gone 0.26 s later, none up 8 s on).
  [inferred]
- **A scene's own quest nodes never reach `QuestPhaseInstance::ExecuteNode`**
  (`0x1402b3aa0`, hash 3227858325, the freeze's hook; its one caller
  `0x1402b393c`, under ExecuteGraph `0x1403528a4`, hash 779107884):
  `scnQuestNode`'s slot +0x148 (`0x1402b3ccc`) calls the embedded quest
  node's vfunc +0x168 directly: a manager node's (`0x1401d2844`,
  `0x1401d26d0`) runs its type's +0xF8, a condition node's (`0x14037af2c`)
  its condition, a signal-stopping node's (`0x14037ac14`) queues its
  outputs in the scene's work list (0x1F0 bytes each) and its wait in the
  node's instance data. So the freeze holds none of a scene's own nodes,
  whoever started the scene; §13.180 test 2's rising count is no proof (a
  frozen guest refuses its story's nodes again and again: 4758 repeats in
  86 s, 2026-12-06). [2.5-static]
- **Who starts a character's default dialogue**:
  `base\quest\default_dialogs.questphase` (path hash `0xb46b9f11076c8524`),
  one `questSceneNodeDefinition` per character and case (71: Misty, Judy,
  Panam, River, Kerry, Jackie, Mama Welles, Dex, Rogue, Saul…), Misty's
  `misty_default.scene` at `sceneLocation` `#misty_sm_default` (a static
  marker, -1542.58 1197.59 15.87, yaw -59). Beside the scenes: 43 journal
  nodes (contacts mostly, q003's entry), 15 phone nodes, 16 map pin nodes,
  72 spawn managers, 158 fact sets, 339 pause conditions. It is no
  open-world phase (§13.15): on a frozen guest no default dialogue starts
  by itself (§13.245 ran it, §13.247 holds its scenes again); `story scene play` starts the scene outside it. [2.5-static]
- **Where Misty stands**: at `mq033_misty_meditation` (-1540.68 1197.05
  15.89, yaw -56: her back to the counter), not at `ws_misty_default`. The
  host's Misty's proxy stood on the guest at (-1540.7, 1197.0, 15.9)
  (2026-12-06 10:24:53); `scene play state` read 3.883 m (host) and 3.889 m
  (guest, 5 runs) from the `misty-counter` fixture; the guest's own Misty,
  lent, was in a workspot (not moved). The guest's hub came up from there
  for 0.34 s only: out of the choice's reach (§13.243). [2.5-verified]
- **Built** (`Npcs.reds` `Suppress`): our own copy of an NPC another game
  runs that a scene holds within 6 m of our V (`npcs::Lend` now) is lent at
  once, never pacified or faded first; `listen: our conversation's hub
up|gone` logs the owner's hub. [unverified]

### 13.243 What takes a default dialogue's hub 0.3 s after it comes up: its talk choice is a pie in front of the actor, and V stood behind Misty (pair-listen-vendor, pair-listen-host); Viktor's dialogue starts within 8 m (2026-12-06, both games' logs of pair-listen-vendor 14:44 and pair-listen-host 02:46, the 2.50 archives with `tools/archive/cr2w.py` and `task re:sectors`, the RTTI dump)

- **The hub goes on the host too, with nothing of co-op on it**:
  pair-listen-host 2026-12-06 02:46, the host's own `misty_default`
  (`live_in`) at the `misty-counter` fixture, Misty 3.883 m off: `choice:
our hub 8 sent (6 options)` at 13.634, `choice: our hub closed` at
  13.895 (+0.26 s), `test choice` 0 hubs 8 s on; no quest freeze, no lent
  twin, no replayed scene on that game. On the guest (pair-listen-vendor
  14:44, 3.889 m) `listen: our conversation's hub up` at 53.099, `gone` at
  53.442 (+0.34 s), 10 s before its Misty was lent, with no hub write of
  ours between (`Dialogue.reds` logs each: no `choice: hub closed|shown`).
  The freeze of story phase `0x1361aa1a` 0.16 s later came after; the host's
  replayed mq033 scene began 2.7 s before the guest's play. [2.5-verified]
- **`misty_default`'s talk choice is a pie on Misty's front**: choice node
  4 (`misty_default_choicehub`) is `attachToActor` actor 0 (Misty), its
  `scnInteractionShapeParams` preset `small`, ranges 2.8 m, yaw limit 82°;
  the shape params' fields are those of `gameinteractionsPieDefinition`
  (`center` ← `offset`, `radius` ← range, `angle` ← yaw limit,
  `baseLength`, `halfExtentZ` ← height): a sector set in the actor's frame
  (`scnChoiceNodeNsSizePreset` has `Dialogue` and `Dialogue360`). Misty
  meditates at `mq033_misty_meditation` facing her altar (statue, candles,
  a shard case 0.76 m in front at 1.2 m up): V at her counter is 3.9 m
  off and behind her, out of both; nowhere in front of her within 2.8 m is
  floor. mq033's own talk choice there (`mq033_1_first_grafitti.scene` node
  4, default preset, 360°) stays up on the host at her counter (hub 8,
  1 option, 14:44:49 on). [2.5-static]
- **Why it shows first** (0.26-0.34 s): the choice node publishes its hub
  before the interaction system's first test of the pie. [inferred]
- **Viktor's**: `victor_vector_default.scene`'s talk choices are
  `attachToActor` Viktor, default preset, 360° (mq033's shape): from
  `vik-stool`, 1.3 m off, in reach whatever way V faces (pair-listen-npc
  ran there 2026-12-06 08:22 and 10:32: screenshots kept, no failure
  evidence). `default_dialogs.questphase`
  starts it (`victor_vector_default_start`) from pause condition 22:
  the player within 8 m of `#victor_vector`. A host V nearer than that has
  its own Viktor dialogue; `vik-garage` (`q101_ws_gar_sob_start`, 9.0 m
  from his stool) is beyond. [2.5-static]
- **Built**: pair-listen-vendor, -host and -far play Viktor's dialogue at
  `vik-stool` (the vendor's host at `vik-garage`), not Misty's at her
  counter. [unverified]

### 13.245 Why a frozen guest has no Viktor of its own: his spawn set is activated by `default_dialogs.questphase`, behind a 25 m condition the freeze refused (2026-12-06, pair-listen-vendor 16:03 and 17:44, both games' logs; the 2.50 archives with `tools/archive/cr2w.py`)

- **The guest's scene cast no Viktor**: `victor_vector_default.scene`'s
  actors 0 `Victor_Vector` and 1 `Victor_holocall` are acquired by
  spawnSet (plan 5); on the partner (instance c, a guest at `vik-stool`,
  the host 9 m off) both cast `not yet` at the play's start (17:44:13.754),
  where Misty's runs cast her `acquired`. The guest's log (17:41 to the
  end) names no `Character.Victor_Vector`: no own copy spawned, held back
  or lent, while the host ran Viktor (its npc 230, a proxy on the guest).
  So `Listen.reds` `Gather` found no actor in the scene (no own copy in
  it, the proxy in none): `listen: our conversation … (play 1, 0
actor(s))`, and the host never heard `npc N acts`. [2.5-verified]
- **Who spawns Viktor**: `base\quest\default_dialogs.questphase` (9191
  exports): phase node id 3 (prefab `#victor_vector_default_prefab`) runs
  In1 → pause condition 41 (V within 25 m of
  `#loading_conditions_ent_wat_lch_ripperdoc_01`) → cut control 48 →
  subphase 40, whose In1 starts spawn manager 2
  (`questSpawnSet_NodeType` Activate `#victor_vector` entry `ripperdoc`
  phase `default`) and pause condition 22 (V within 8 m of
  `#victor_vector`) → the scene's `victor_vector_default_start`; spawn
  manager 10 deactivates the entry. The file activates 61 spawn sets this
  way (Panam, Judy, Kerry, Misty, Mitch, Jackie, Wilson, named vendors…),
  beside 43 journal nodes (contacts, service points, q003, sq018,
  sq_q001_wilson, q105, sq006), 15 phone nodes (13 contacts added or
  removed, 2 calls) and 16 map pin nodes. [2.5-static]
- **Why the guest's never ran**: the freeze counted the file as the story
  (§13.240) and refused pause condition 41; its spawn set entry was never
  activated on the guest. Misty's is in a save's state already (her
  mq033 meditation). [inferred]
- **Built** (`quests.cpp` `kCharacters`, `story::RunsFrozen`): on a frozen
  guest the file runs as its surroundings, but for its
  `questJournalNodeDefinition`, `questPhoneManagerNodeDefinition` and
  `questMappinManagerNodeDefinition` nodes, held as the story's; its
  scenes since §13.247; a vendor's service point journal node runs since
  §13.445. [unverified]

### 13.247 What in `default_dialogs.questphase` starts a character's conversation with V: its 71 `questSceneNodeDefinition`s, nothing else; Viktor's has a start with no distance; the named vendors' start at 30-50 m (2026-12-06, the 2.50 archive with `tools/archive/cr2w.py`)

- **The file's node classes** (9191 exports): 339 pause conditions (108
  distance conditions), 158 fact sets, 135 phase nodes, 72 spawn managers
  (61 spawn sets), 71 scene nodes, 65 deletion markers, 49 conditions, 47
  logical hubs, 43 cut controls, 43 journal, 16 map pin, 15 phone nodes, 9
  character managers (visuals, mortality, attitudes, one kill), 4 event
  managers (`PreventionSystem`), 2 device managers (Judy's windows,
  sq026), 2 `questUseWorkspotNodeDefinition` (`cassious_assistant`), 1
  scene manager (`questToggleEventExecutionTag_NodeType` `holo` on
  `kerry_default.scene`), 1 world data manager, 1 crowd manager. No
  interaction node: a talk choice is a scene's own choice node, which never
  reaches the quest node hook (§13.240). [2.5-static]
- **The scenes** (`sceneFile`): each character's
  `<name>_default.scene` (Delamain, Evelyn, Johnny, Panam, Sobchak,
  Takemura, Dex, Jackie, Judy, Rogue, Saul, Bob, Carol, Cassidy, Dum Dum,
  Peralez, Kerry, Mama Welles, Misty, Mitch, Placide, Royce, Teddy, the
  Voodoo Queen, Nix, Joss, Yawen Packard, Gloria, Zuleikha, Claire, the
  Totentanz bouncer, Lucy Thackery, Aaron McCarlson, Benedict McAdams,
  Robert Tanner, Max Jones, Tiny Mike, Viktor), some with a
  second entry for a holocall (`holocall_in`, `holo_in`) or a hug; the
  four romances' `dlc6_apart_*_interactions.scene` (Panam's camp, River's
  trailer, Judy's apartment, Kerry's villa: `in_bed`); and named vendors'
  (`bls_ina_se5_gunsmith_01`, `bls_ina_se1_foodshop_01`,
  `cct_dtn_cloth_01`, `q204_05_buying_guitar`, El Coyote's barman,
  `hey_rey_junkshop_01`, `std_arr_foodshop_03`, `mq022_01_diner`,
  `wat_kab_foodshop_02`, `wat_kab_netrunner_01`, `wat_lch_melee_01`,
  `wat_lch_gunsmith_01` (Wilson), `wat_lch_foodshop_03`, `wbr_jpn_ripdoc_02`
  (Fingers), `wbr_jpn_junk_01`/`02`, `wbr_jpn_tech_01`,
  `wat_nid_ripperdoc_01`). [2.5-static]
- **What starts them**: a pause condition on V's distance to the
  character (Viktor 8 m, El Coyote's barman 6 m, `wat_nid_ripperdoc_01`
  4 m, Claire 10 m; the named vendors 12-50 m: 30 m mostly, Fingers and
  `wat_lch_melee_01` 50 m), a fact, a time condition, a spawn manager's
  output, or the subphase's input itself (no condition: the subphase is
  entered as V comes near, behind the phase node's own distance
  condition, §13.245). Viktor's subphase starts `victor_vector_default_start`
  from pause condition 22 (within 8 m of `#victor_vector`) or, once fact
  `q001_left_clinic_first_time` is set, through cut control 6 and pause
  condition 7 (a time condition), with no distance; `holocall_in` from the
  subphase's input 11. [2.5-static]
- **A scene that never starts is started again** as V comes back: the
  scene node's inputs are reached anew each time the subphase is entered,
  and the subphase is cut as V goes (cut controls 6, 48). Not read for
  every character. [inferred]
- **Not reached again while V stays**: refused once, a scene node's
  distance or time condition does not fire again with V still in reach.
  The Little China melee trainer's node (50 m), refused 16 ms before the
  hold of a teleport behind a loading screen ended, was met no more in the
  following 30 s at Wilson's counter (no second refusal, no start, no
  conversation heard: pair-listen-vendor, 2026-12-21 22:24:56). [2.5-verified]
- **A start given back plays without its talk choices**: Viktor's scene
  node refused on a guest's way and replayed once its body was back (the
  held signals' replay, `quests.cpp` `GiveBack`: `ExecutePath` on a fresh
  context, §13.390) played his scene, but its choice node 840 was never
  reached and no hub came up, 3 runs of 3 (#968's `elsewhere::Postponed`
  and `RetryPostponed`, since removed; pair-listen-vendor 2026-12-21/22). Inside his scene nothing waits before it: start 1,
  condition 411 (`q001_just_after_rd_scene`), false to xor 834, hub 830,
  choice 840. Why the replayed run stops short is not read. [2.5-verified]
- **The gates before it wake once per change**: the pause conditions on
  the way to the scene node (Viktor's 41, 25 m of his loading entity, and
  22, 8 m) are woken as their condition changes, not each frame. Refused
  while the guest's V was on its way (#1003), each was woken once or twice
  per wait and never again: Viktor never started (pair-listen-vendor
  110544), nor the Kabuki barman (pair-vendors-apart 110726, 2026-12-22).
  A start is decided as its node is met, or lost. [2.5-verified]
- **The engine's own start met 50 ms into a teleport**: Viktor's scene
  started on a guest 50 ms after a test's teleport 32 m to his stool (no
  replay, before #968), its node 840 ran 0.13 s before the teleport
  settled, and no hub came up; the scene was over 3.5 s later. An empty
  hub of a quest's scene at his clinic (mq033's choice node 4, its one
  option closed by the freeze) had run 5 s before. Which of the two kept
  his hub off is not read: the choice-node line now says when a node was
  first met with the guest's V on its way (pair-listen-vendor 214656,
  2026-12-21). [unverified]
- **Built** (`quests.cpp` `kConversations`, `story::RunsFrozen`,
  `HeldFrozen`): on a frozen guest a `questSceneNodeDefinition` of the
  file is refused and its signal dropped, never given back; the spawn
  sets, facts, conditions and the rest run. `quest: a side character's
conversation is not started for our V (phase …, node N, …): <why>` once a node
  and reason a freeze (Viktor's node 3 is reached at a guest's join, apart,
  by his time start, its options not loaded yet, then within 8 m beside the
  host: 2026-12-06 20:37); the freeze report counts them. A scene already playing when
  the freeze starts (a guest joining at Viktor's stool) is not stopped.
  Since §13.249 only a quest's scene is (or one met where the host's
  world leads). Whose world leads is judged as the node is met, from where
  the Vs stand then, a move's spot from the moment it is said
  (`openworld::ConversationLeadOf`, `elsewhere::Tracker::Here`; story.md,
  "A guest's own story waits"): nothing is held or given back. [unverified]

### 13.249 Which side characters' conversations a guest may have: the 61 scenes of `default_dialogs.questphase` by what they write (41 repeatable, 12 mixed, 8 a quest's; since §13.436); a talk choice's condition is the game's way to close it; the city's open-world content that is no quest; the gig roots (2026-12-06, the 2.50 archives with `tools/archive/cr2w.py`, `tools/archive/conversations.py`, `task re:sectors`, the RTTI dump)

- **What a scene writes is its own `scnQuestNode`s** (they run outside the
  freeze's hook, §13.240): fact sets (`questFactsDBManagerNodeDefinition`,
  `questSetVar_NodeType.factName`), journal, phone, map pin, reward, item,
  checkpoint, UI (`questVendorPanel_NodeType`: a shop;
  `questSwitchToScenario_NodeType`: the mirror), time shift (Viktor's
  install: 3 to 5 hours), devices, gameplay restrictions. Read per scene
  from its entry points up to its first `scnChoiceNode`, from each choice's
  non-option sockets (stamp name 1 to 6) up to the next, and per option
  (socket stamp name 0, ordinal = the option's index) up to the next choice
  node. After a scene, the phase itself runs only call and scene control
  facts (`holo_v_calls_*`, `*_dd_*`), but Judy's (`dlc6_slept_with_judy`)
  and Kerry's (`dlc6_kerry_sleep_hack_done`). [2.5-static]
- **The rule** (`conversations.py`'s docstring): a story write is a journal
  entry (not a vendor's `points_of_interest/service_points/` one), a call or
  phone status (not a contact added), a map pin, a reward, an item given to
  or taken from V, or a fact of a main, side or minor quest or a romance by
  name (`q###_`, `sq###_`, `sq_`, `mq###_`, `dlc#_`, `ep1_`; `romance`,
  `slept_with`, `debt_paid`, `codex_`, `_discount`, `_expert`, `_refused`)
  that is no scene control flag (`_dd_`, `_holo`, `_active`, `_talking`,
  `_pose`, `_default`, `_dialogue_off`…); a checkpoint is none (a guest in
  a session never saves). A scene-level story write: a quest's; only some
  options: mixed, those options closed (and an option leading only to hubs
  whose live options are all closed); else repeatable. The verdicts are by
  name and by node class, not by what each fact does later. [inferred]
- **A quest's (8 since §13.436)**: Delamain's (sq025's contact entries and facts),
  Evelyn's (a call, phone status), Judy's (`judy_default_ep1_romance_greet_furious`),
  Claire's (`sq024_intro_dialogues_done`), q204's guitar shop, mq022's
  diner, `wat_kab_netrunner_01` (q305), Wilson's `wat_lch_gunsmith_01`
  (`sq_q001_wilson` entries, `q001_*` facts); until §13.435 the Little
  China melee vendor `wat_lch_melee_01` (mq025), until §13.436 Zane's
  `cct_dtn_cloth_01` (mq030's), Lizzie's bar barman `wat_kab_foodshop_02`
  (q004) and `wbr_jpn_junk_01` (`q105_04c_shop_visited`). [2.5-static]
- **Mixed (8; 9 with the melee vendor, §13.435; 12 with three shops,
  §13.436)**, with their closed options: Viktor's (`victor_vector_default`,
  `0xdc84f496178163ff`): 840.1 and 351.1 "Want to pay off my debt."
  (`victor_debt_paid_full`), 9.0 "Why am I seeing his memories?"
  (`q101_delamain_on_silverhand`), and since §13.252 840.0 "Let's talk
  Johnny and the chip." (its way in); his implants (the ripperdoc's shop
  `Vendors.wat_lch_medicstore_01`), his mirror, his small talk and the
  rest run. Misty's: 4.10 "Are Minor Arcana a thing?" (mq033's journal),
  3407.0-3 the graffiti reward, since §13.252 3345.0 "Think I found all
  the Minor Arcana." (its way in). Nix's: 6.0 "Can you teach me something?"
  (`nix_old_school_expert`), 6.3 "Might have a gig for you…" and its hubs
  387, 389, 391 (q305). Takemura's: 6.3 and hub 25 (`q112_wakako_drive_talked`),
  6.0 leading only there. The four romances' apartment interactions: "[Go
  to sleep]" (`dlc6_slept_with_*`) and its "[Stand]". [2.5-static]
- **Repeatable (41)**: Johnny, Panam, River (`sobchak`), Dex, Jackie,
  Rogue, Saul, Bob, Carol, Cassidy, Dum Dum, Peralez, Kerry, Mama Welles,
  Mitch, Placide, Royce, Teddy, the Voodoo Queen, Joss, Yawen Packard,
  Gloria, Zuleikha, the Totentanz bouncer, Lucy Thackery, Aaron McCarlson,
  Benedict McAdams, Robert Tanner, Max Jones, Tiny Mike, and the vendors
  `bls_ina_se5_gunsmith_01`, `bls_ina_se1_foodshop_01`, El Coyote's barman,
  `hey_rey_junkshop_01`, `std_arr_foodshop_03`, `wat_nid_foodshop_02`,
  `wat_lch_foodshop_03`, Fingers (`wbr_jpn_ripdoc_02`), `wbr_jpn_junk_02`,
  `wbr_jpn_tech_01`, `wat_nid_ripperdoc_01`. [2.5-static]
- **A talk choice is closed by its condition**: `scnChoiceNodeOption`
  (0xA8 bytes) `.questCondition` (Handle<questIBaseCondition>, +0x28);
  CDPR closes options the same way (Viktor's 351.0, 434.0-4: a
  `questFactsDBCondition` on `FAKE_FACT_DONT_TOUCH_THIS` ≥ or > 999).
  `questVarComparison_ConditionType` (0x60): `factName` String +0x38,
  `value` +0x58, `comparisonType` +0x5C (`EComparisonType`: Greater 0,
  GreaterOrEqual 1, Equal 2, NotEqual 3, Less 4, LessOrEqual 5; Greater by
  default). [2.5-static] Whether the scene system reads the option's
  condition from the resource each time the hub comes up, and plays the
  resource a held token keeps (the loader's one per path), is not read.
  [inferred]
- **The city's open-world content** (`open_world_content.questphase`, 40
  children, by the journal paths their subtrees name): no quest's entry in
  the metro (`night_city_metro_nge`, `ue_metro_main`, 12 stations'
  communities), the radio, the chats, Watson's three prologue roadblocks,
  fast travel, autodrive, the passenger seat, Delamain's taxis (contacts),
  the vehicle metaquest's two phases (`quests/vehicle_metaquest`, contacts),
  the autofixers' spots, the glamdocs, the cats; combat events and dynamic
  events none either; the mini world stories name 39 minor quests'
  entries; `street_stories.questphase` (267 phases) 4561 street stories'.
  [2.5-static]
- **The gig roots**: `base\open_world\street_stories\street_stories.questphase`
  and `ep1\openworld\street_stories\ep1_street_stories.questphase`, under
  `open_world_content` (and Dogtown's open world), in no list until now: a
  frozen guest held every gig. [2.5-static]
- **Wilson's counter** is in H10's mall, not in Little China's street:
  `wat_sm_lch_gunsmith_01` (static marker) -1445.17 1311.96 119.07, his
  `Wat_lch_gunsmith_01_mp` -1449.99 1317.98 119.13, 65 m from `h10`.
  [2.5-static]
- **Built** (the table stays, §13.250; core `conversations::KindOf`, `MayRun`, the table
  `conversations.inc`; `story::RunsFrozen` `OwnConversation`; plugin
  `engine/conversations.cpp`, feature `conversation options`; core
  `openworld::kGigPhases`, the lists): a repeatable conversation starts for
  a frozen guest's V where its world leads, a mixed one once its options
  are closed (each loaded by path at the freeze's start, held, given back
  at its end), a quest's never; the gigs run apart; the content above runs
  (combat and dynamic events follow the leader). `pair-listen-vendor`.
  [unverified]

### 13.248 What makes an NCPD activity or a gig done, by the game data: its facts, who reads them (2026-12-06, the 2.50 quest phases read with tools/archive; not run)

For `docs/architecture/quest-carryover.md`, "A guest's own content at
home". Read with `tools/archive/owncontent.py` (and its catalogue,
`core/src/own_catalog.inc`).

- **An NCPD hustle's phase** (one per activity, a child of its district's
  `*_minor_activities.questphase`, e.g. `ma_bls_ina_se1_01_phase`): its
  community is activated at the phase's input (no condition), the
  player's entering its trigger area starts it (`*_start` fact), its
  gangers' deaths and the loot's interaction (or the shard in the
  inventory, or its onscreen journal entry Active: a logical XOR) end it:
  `ma_token` +1, its pin `CompletedPhase` (`questJournalChangeMappinPhase`
  on the pin's `gameJournalPointOfInterestMappin` path), `questGiveReward`
  (one reward record per activity: 189 distinct records over 202 phases,
  7 shared by two), and its own `*_finished` fact +1 on the loot; then, 3
  game hours later and the player away, its community off. [2.5-untested]
- **The game reconciles the pin with that fact**:
  `base\quest\bugfixing\open_world_bugfixing.questphase` holds 87
  conditions "fact at 0: that pin `DiscoveredPhase`" (a completed pin
  without its fact is put back); the district's community phase waits on
  the same fact (`bad_ina_phase`: 3 hours later, away, the place's next
  state, a rave party's audio for `ma_bls_ina_se1_01`), and a district's
  bugfixing counts the facts for its achievement (`std_achievement`,
  guarded by `*_achievement_added`). So the fact is the activity's done
  state for the rest of the game; the pin is what the map reads.
  [2.5-untested]
- **A gig** (a street story's folder of phases, e.g.
  `sts_wbr_jpn_05\phases\*`): its `*_openworld` phase sets its journal
  quest's entries, its pin `CompletedPhase`, its district's achievement
  counter (`wbr_achievement` +1, guarded by `jpn_05_achievement_finished`,
  which the gig's bugfixing phase sets from its quest Succeeded),
  `jpn_05_finished` +1 and its reward. **The fixer's loop counts the gig
  from that fact**: `street_stories_new_fixer_loop.questphase` waits on
  each gig's `*_finished` and raises the district's counter
  (`wbr_sts_counter`), whose thresholds give the fixer's calls and reward
  (`fixer_reward_delay`); Wakako's phase reads the same facts for her
  pins. A district's street-stories phase (`sts_wbr_japantown`) sets some
  gigs' facts too. [2.5-untested]
- **Nothing moves a phase's position from outside** (E§13.29): a quest
  graph waits where its save left it whatever facts, journal or pin say;
  an activity's community activated at its phase's input stays.
  [2.5-untested]

### 13.250 Whose content a quest phase or a conversation is, by the game's data alone: what the journal and the graphs say, and what they do not (2026-12-06, the 2.50 quest phases and journals read with `tools/archive/ownership.py`; not run)

For removing the hand lists (core `openworld::kWorldPhases`,
`kActivityPhases`, `kGigPhases`, `conversations.inc`; the user,
2026-12-06: nothing hardcoded).

- **The journal types every quest**: `base` and `ep1`
  `journal\cooked_journal.journal` (the second rooted at `ep1/`), 409
  `gameJournalQuest`s: MainQuest 92, StreetStory 90, MinorQuest 85,
  Contract 48, SideQuest 47, VehicleQuest 36, CyberPsycho 17, couriers 3.
  The NCPD activities that have a quest are Contract
  (`quests/minor_activities/*`), Regina's cyberpsychos CyberPsycho beside
  MinorQuest in `quests/minor_quest`; one car-dealer quest is MinorQuest
  (`quests/vehicle_metaquest/archer_bandit`), the game-version trackers and
  `quests/meta` MainQuest. A journal path names its quest by its prefix.
  [2.5-static]
- **A quest phase names no owner of its own**: `questQuestPhaseResource`
  is its graph alone; a `questPhaseNodeDefinition` its `phaseResource`
  and an inline `phaseGraph`. What it writes is what tells: its
  `questJournal*_NodeType`s' paths (a quest's entries, a pin's phase), its
  facts (`questSetVar_NodeType`, untyped names), its calls, scenes,
  spawns. 3529 phase files, 206 MB uncompressed (median 26 KB): reading a
  subtree at run time means loading it (`ResourceLoader`), its children
  being references. [2.5-static]
- **The rule tried** (`ownership.py`'s docstring: a file's own kind by the
  types of the quests its journal nodes write; from the root down, the
  outermost phase whose subtree writes no story quest takes its subtree's
  kind, a mixed one is a router) **agrees with today's verdicts on 2590 of
  the 3413 phases reached and differs on 823**: combat and dynamic events
  (no journal: Activity today, World by the rule, 254), the holocalls (135)
  and the quests' bugfixing phases (134: no journal, only calls and facts:
  the story today, World by the rule), Dogtown's dynamic events,
  mini world stories, convoys and drones (the story today, started by
  `ep1_open_world`: World by the rule), Regina's `open_world_cyberpsychos`
  and two hustles that start a vehicle minor quest (mq043, mq046, mq047:
  activities today, the story by type), `sts_ep1_08`'s cleanup (a minor
  quest), the car dealers (`archer_bandit` makes them the story unless the
  majority of their quests decides); the 83 street-story phases reached
  through `open_world_bugfixing` first are the walk's, not the rule's.
  What decides World against Activity (an encounter that follows the
  region's leader against what every game runs) and the story against the
  world for a phase that writes no journal is in no type: in node classes
  at best (calls, combat, rewards), in fact names at worst. [inferred]
- **Conversations**: with a journal write counted as the story when its
  entry belongs to a `gameJournalQuest` (a point-of-interest pin never),
  `conversations.py`'s 61 verdicts and closed options are unchanged (0
  differ); facts still by name. Counting a fact as the story when a phase
  whose own kind is the story reads it instead changes 18 (the holocall
  flags `holo_v_calls_*_done` count, `sq024_intro_dialogues_done` and
  `q105_04c_shop_visited` do not): a fact's owner is not in the data.
  [2.5-static]
- **Decided** (the user, 2026-12-06): the 2.50 lists and tables stay (no
  more quests are coming to the game). A run-time conversation classifier
  (#652: core `conversations::Classify` on each scene's graph as loaded,
  `conversations::Journal::StoryFactSet` on the journal's quests handed
  over by `TandemStory.JournalRoot`, its golden
  `tests/data/conversations-2.50.txt`) changed 12 of the 61 verdicts
  (Joss's refused by `sq021_joss_default_table_activated`, Tiny Mike's
  drink by `sts_tiny_mike_drinking`, Viktor's debt open…) and its layout
  check turned `conversation options` off in game (revive-peer, 22:39):
  taken back to the table. [inferred]

### 13.251 Why a frozen guest was offered Fool on the Hill's talk with Viktor: a quest's scene loaded with the save waits at his clinic, out of the freeze's reach; where the scene system keeps its scenes; mq033 nested in the side characters' phase (2026-12-06, pair-listen-vendor 21:27 both games' logs; the 2.50 archives with `tools/archive/cr2w.py`; two 2.50 games read live with `tools/re/mem.py`)

- **The hub**: on the partner (a frozen guest at `vik-stool`, the host 9 m
  off) `test choice` read `1 hub(s) up, no call: "So – saw a weird mural on
the wall."`: `mq033_1_first_grafitti.scene` (`0x1258af3d5ae68c44`,
  `minorQuests`) choice node 18, `attachToActor` actor 1 (Viktor, spawnSet
  `#victor_vector` `ripperdoc`), reached from entry point
  `mq033_1_victor_about_grafitti_in` (node 16). No line of the freeze named
  that scene: neither refused as a side character's (a scene the table
  lacks is a quest's: logged) nor started in a session. [2.5-verified]
- **What starts it**: `mq033_tarot.questphase` scene node 4 (entry
  `victor_about`) behind subphase 7 (pause condition 6:
  `mq033_vic_dialogue_off` < 1) behind subphase 41 (pause condition 40:
  `victor_vector_default_on` ≥ 1, the fact Viktor's default subphase sets):
  no distance of its own. The scene then waits at choice 18 until V comes
  into its reach. [2.5-static]
- **It is there from the save's load**: right after a load (instance c, solo,
  before any session) the scene system held `0x1258af3d5ae68c44` among its
  23 scene resources (`+0x10` 3), on two of its loads (21:42 and 21:5x).
  A freeze that starts later never sees its start. [2.5-verified]
- **Where the scene system keeps its scenes**: `scnSceneSystem` (RTTI size
  0x10D0) +0x118, a DynArray (entries, u32 capacity, u32 size; empty: size
  0 and no entries pointer) of 0x30-byte entries: +0x00 the resource's path
  hash, +0x08 (9 mostly, 0 for two), +0x10 a count (1 to 0xD), +0x18
  `Handle<scnSceneResource>` (its own path, `CResource` +0x30, the entry's
  key, every entry), +0x28 1. The resource has no loader token while it
  plays (`ResourceLoader` tokens' path +0x48, resource +0x28: none held
  it): a load by path gives another copy, so closing a playing scene's
  options goes through this list. Its `sceneCategoryTag` (+0x290) read
  1 to 13 there. [2.5-verified]
- **Categories by folder** (every cached 2.50 scene but `versions\`): main
  quests `mainQuests`, side `sideQuests`, minor `minorQuests` (base and
  ep1), `base\quest\holocalls` and `ep1\quest\holocalls` `holocalls`, the
  characters' default dialogues `dialoguesQuests`, street stories
  `streetOpenWorld`, vendors `vendorsOpenWorld`, NCPD activities and the
  open world's conversations `otherOpenWorld`, chats `chatsOpenWorld`.
  [2.5-static]
- **mq033 runs inside the side characters' phase too**:
  `default_dialogs.questphase` phase node 55 starts `mq033_tarot.questphase`
  (beside `anna_hamill_default` and `prostitutes`); `minorquests.questphase`,
  `bugfixing.questphase` and `ep1_minor_quests.questphase` start it as
  well. Under the side characters' phase the freeze takes its nodes as the
  characters' (`OwnerOf`, by node path prefix): they run on a frozen guest
  but for journal, phone, map pin nodes and its scenes. [2.5-static]
- **Built, then replaced** (§13.252): every scene the list holds whose
  category is a quest's (main, side, minor, other) or a holocall had its
  talk choices' conditions set to never, by the list's handle. A choice
  node already waiting never reads them again: the mural was still offered
  (pair-listen-guest 2026-12-06 22:31, `27 talk choice(s) closed` for
  `0x1258af3d5ae68c44`). [2.5-verified]
- **Viktor's dialogue for a V near him**: pause condition 5
  (`q001_left_clinic_first_time` > 0) → cut control 6 → pause condition 7
  (200 ms) → scene node 3: on any game past the prologue it starts 200 ms
  after V enters his subphase (25 m), not at 8 m (pause condition 22 is the
  prologue's). A host at `vik-garage` (9 m) plays its own (21:48, its
  `scene: 0x1 plays (play 1, tier 2)`, then `0xdc84f496178163ff`). [2.5-static]

### 13.252 A running choice node: its own copy of the options, its conditions registered from that copy, its options pass at every update; a story topic's way in (2026-12-06, the 2.50 exe with `tools/re/decompile`; two 2.50 games read live with `tools/re/mem.py`, mq033's node 18 waiting at Viktor's; the 2.50 archives with `tools/archive/conversations.py`)

- **The node at run time** is an object of its own (no RTTI; vtable
  `0x14313e4a8`), made as the scene reaches the node: +0x68 its node id,
  +0x90 a copy of the definition's options (DynArray, 0xA8 each: the
  condition handles copied, not shared: a scan found one copy of mq033's
  option 18.0 beside the definition's), +0xC0 their set (u32 bit mask, bit
  k option k; 32 at most), +0xC4 those shown, +0xCC the bluelined, +0xF0
  its condition manager, +0x1C8 a copy of `forceAttachToScreenCondition`,
  +0x200 flags (2 attached to its actor, 4 actor changed, 8 conditions
  registered). The manager: +0x08 the scene's resource path hash, +0x30 the
  node (back pointer), +0x60 its condition slots (0x20 each: the
  definition's condition, its instance). Read on games c (22:58, 23:10):
  mq033's node 18 mask 1. [2.5-verified]
- **Its update** (vtable slot 4, `sub_1401efd94`): registers its options'
  conditions from its copy (`sub_140ca68ec`: each option's
  `questCondition`, `triggerCondition`, `bluelineCondition`,
  `emphasisCondition`, `iconCondition` gets an instance, a facts listener,
  through the condition's vfunc +0xE8) once attached, again when the
  actor changes (flag 4: unregister by the copy, then register), and drops
  them when detached; then the options pass (`sub_140d701c0`, address
  library 0xD34E2E8C, its only caller): for each option of the mask, shown
  when its copy's condition is null or its registered instance is true
  (looked up by the condition's address, `sub_140f07200`: a condition the
  manager lacks is read past its slots), the shown set and its change to
  the hub. So a definition changed after the node is made is never read
  (§13.251's closing), and a copy changed while registered breaks the
  lookup. [2.5-static]
- **Built** (`engine/storychoices.cpp`, core
  `conversations::OfferedChoices`): the pass is hooked; on a frozen guest
  it runs with the mask holding only the options our V may take (none in a
  scene of the story, by its own category from the scene system's list,
  §13.251; a side character's scene without its table's closed options),
  the mask put back after. Nothing registered changes; the first pass
  after the freeze shows them all. Checked: the pass's two mask reads at
  +0x22 and +0x4C of its code, at each pass the manager's back pointer.
  `story choices: <path> (<scene>) choice node N: M talk choice(s) closed
to our V while our quests wait`. [unverified]
- On 2.51 the pass reads the mask through its address: the reads checked
  are at +0x29 and +0x37 (§13.256). [2.51-offline]
- **A story topic's way in**: Viktor's 840.0 "Let's talk Johnny and the
  chip." writes nothing itself; its condition is `q101_ask_victor_ab_chip`
  ≥ 1 (set by `q101_p2_meet_takemura.questphase`) and it leads to hub 9,
  whose 9.0 writes `q101_delamain_on_silverhand`. The rule
  (`conversations.py`): an option the story opened (its condition reads a
  fact of a main, side or minor quest by name) that leads to a hub of its
  own (not one of the scene's first hubs) where an option is closed is
  closed too. Over the 61 scenes it closes those two and Misty's 3345.0
  (mq033's reward hub), and in the quests' scenes (refused whole anyway)
  `wat_kab_foodshop_02` 21.1 (mixed since §13.436) and `wat_kab_netrunner_01` 779.2; an option
  behind a quest's fact leading back to a first hub (Panam's "No problems
  with Kang Tao?", Takemura's 91.x) stays. [2.5-static]

### 13.256 The quest side on 2.51: quest nodes, quest freeze, story choices, quest prefabs, world nodes (2026-12-09, the 2.51 exe 3.0.88.65183 read with tools/re and Ghidra against 2.50's, its RTTI dump; no game run)

For `quests.cpp`, `storychoices.cpp`, `prefabs.cpp`, `worldstate.cpp`.

- **No jump stubs here**: each hash names its body on 2.51 (`Exe.follow`
  moves none): ExecuteNode 3227858325 `0x142c75160`, CreateContext
  3144298192 `0x142c474b0`, ExecutePath 2987275044 `0x142c36a40` (root)
  and 3749393265 `0x142c70eb0`, the options pass 0xD34E2E8C
  `0x142f2c760`, SetMode 660547284 `0x142c5a150`, `questWorldStateSystem`'s
  vtable 3068201805 `0x144896140`, its setters 3226605178 `0x142aa90c0`
  and 1577588875 `0x142aa95c0`. The vtables hold the same addresses
  (`questRootInstance` `0x1448d9de8` and `questPhaseInstance`
  `0x1448e1018` +0x120; the world state's slots 55 and 59), so a slot
  compared with a resolved hash matches as on 2.50. [2.51-offline]
- **ExecuteNode** (§13.15): the same arguments and returns: 1 at once for
  a node in the phase's disabled set (read in place: sorted u16 at +0xC8,
  size +0xD4, a dirty bit at +0xD8) or when the node's vfunc +0x150 says
  so; then vfuncs +0x158 and +0x160, ctx+1 == 7 forcing 3. Its only
  caller `0x142c753e0` (630663353) treats 0 (an output node ends the
  pass), 2 (outputs queued), 1 and 3 (nothing queued) as on 2.50; the work
  list `0x142c74f50` (855850164) reads the phase's NodePathHash at +0x80.
  ExecuteGraph (2.50's 779107884) is gone, inlined into its callers: the
  phase pushed on ctx +0xF8 (`0x142d31eb0`, 8-byte entries, size +0x104),
  the list run, `dec [ctx+0x104]`. [2.51-offline]
- **Giving signals back**: both ExecutePath take `(phase, ctx, path, u16
node, socket, outputs)` and call the child's +0x120 as before.
  CreateContext builds the context inline (2.50 called its constructor)
  with the same stores: the phase stack at +0xF8 reserved for 16, the
  inner object at +0x110, the back pointer at +0x330; 0x340 bytes and the
  guard after them stand. The quests system's lock +0x60 and root handle
  +0x68 (`0x142c42bc1`: the lock, then the root's children +0x88).
  [2.51-offline]
- **Layouts**: `questPhaseInstance` 0x110 (constructor `0x142c6eb30`:
  DynArrays at +0x70 and +0x88, the handle at +0x30 cleared),
  `questNodeDefinition.id` +0x40, `questQuestsSystem` 0x300, the RTTI
  properties the freeze reads (`questPhaseNodeDefinition.phaseResource`
  +0x88 and `.phaseGraph` +0x60, `graphGraphResource.graph` +0x40,
  `graphGraphDefinition.nodes` +0x30,
  `questWorldDataManagerNodeDefinition.type` +0x48,
  `scnSceneResource.sceneCategoryTag` +0x290) and every class named: as on
  2.50. `CResource.path` lost its RTTI description, the field did not
  move: GetPath, slot 24 of `CResource`'s vtable (`0x144415740`), is `mov
rax, [rcx+0x30]` on both. [2.51-offline]
- **Story choices** (§13.252): the options pass now reads the shown set
  first (`mov edi, [rcx+0xC4]` at +0x29) and walks the mask by its address
  (`add rcx, 0xC0` at +0x37; `0x141aca0b0` reads the u32 at each option)
  where 2.50 loaded it once (`mov eax, [rcx+0xC0]` at +0x4C): the startup
  check reads those two. Same arguments `(node, out, update, context)`.
  The running node: vtable `0x14492b3e0`, its update (slot 4)
  `0x142f29090` calls the pass; its constructor `0x142f284b0` keeps id
  +0x68, options +0x90 (0xA8 each), mask +0xC0, shown +0xC4; its manager
  (0x70 bytes, made by `0x142f27630`) holds the scene's 32-byte key from
  +0x08 (the path first), the node in its callback at +0x30, the
  condition slots at +0x60 (0x20 each). The scene system's +0x118 is still
  a DynArray of 0x30-byte entries, a handle at +0x18 (its destructor
  `0x142094600`). [2.51-offline]
- **Quest prefabs** (§13.111): SetMode keeps the modes at +0xB0 (16
  bytes each, size +0xBC) and the streaming system at +0xC8; a phase's
  start counts up (inlined, `0x142c597ba`) and its end down
  (`0x142c599d0`) in the keys +0x60/+0x6C and counts +0x70; the lock
  +0x30 (`0x142c595a3`); the handler (0xF0 bytes, constructor
  `0x142c593d0`) is a handle at system +0x100 (`0x142c3f8c6`).
  [2.51-offline]
- **Quest prefabs, the reads the startup check compares** (2026-12-15,
  disassembled): SetMode reads the modes' capacity at +0xB8 (+0x71), an
  entry's prefab at +0 (`cmp [rax], rbx` at +0x35) and its mode at +8
  (+0x105, written at +0x10B). A phase's start is 1661022233
  (`0x142c59560`), its end 3229161081 (`0x142c598c0`): the end takes the
  lock with `add rcx, 0x30` (+0x18) and a call at +0x28 of the engine's
  spin lock 4056026290 (`0x14379b980`, `lock cmpxchg byte [rcx], -1` from
  0: the SDK's `SharedSpinLock::Lock`), reads the keys' size +0x6C and
  entries +0x60 with an 8-byte stride (+0x15A), and calls SetMode at
  +0x1B9 on the same handler. [2.51-offline]
- **World nodes** (§13.193): slot 55 inserts at +0x70 and stores the byte
  through the values (+0x80) its lookup returns; slot 59 works on +0xE8
  (values +0xF8: per prefab a 0x10-byte array head, its entries
  `{u64 name, u8 show}`, 0x10 each; so in a loaded 2.51 world, 1081
  prefabs, keys sorted). [2.51-offline]
- To check in game first: the `engine:` line has quest nodes, quest
  freeze, story choices, quest prefabs and world nodes on; then a freeze
  and its give-back (`story-guest`, `story-gigs-apart`), a talk choice
  closed (`pair-listen-vendor`), `prefabs-guest` / `prefabs-host`, the
  host's world nodes passed (`pair-hostworld-nodes`), `quest-trace`
  naming phase resources (the +0x30 reads).

### 13.270 Scenes, conversations, map pins and device casts on 2.51: what moved (2026-12-09, the 2.51 exe read with tools/re and Ghidra, its RTTI dump, the running game at its main menu)

For `scenes.cpp`, `conversations.cpp`, `scenetest.cpp`, `mappins.cpp`,
`casts.cpp` on 2.51 (exe 3.0.88.65183). Every class these read
(`questSceneNodeDefinition`, `scnSceneResource`, `scnActorDef`,
`scnPlayerActorDef`, `scnEntryPoint`, `scnSceneInstanceId`, `scnSceneGraph`,
`scnSceneGraphNode`, `scnChoiceNode`, `scnChoiceNodeOption`,
`questFactsDBCondition`, `questVarComparison_ConditionType`,
`gamemappinsPointOfInterestMappin`, `gamemappinsMappinSystem`,
`gameJournalContact`) has 2.50's size and property offsets. [2.51-offline]

- **The loader's load by path is inlined.** 2.50's
  `IssueLoadingRequestByPath` (1250309504, §13.23) is gone from 2.51's
  address list; its 90 callers call `IssueLoadingRequest` (2365013187,
  `0x140356500`, no jump stub) with the request the wrapper built: path
  +0, zero +8/+0x10, word 0x100 at +0x18, -1 at +0x20, zero +0x24/+0x28,
  which is the SDK's `ResourceRequest` as it defaults. tandem builds it so.
  `FindTokenFast` (0xC86F39B7, `0x140356830`) inlines its map lookup:
  `(map, out token, path)`, the key hashed `hi ^ lo`. `CResource.path` lost
  its RTTI description; 2.51's code still reads a resource's path at +0x30
  (2412188868, `0x140355cde`). [2.51-offline]
- **Creating a scene from code** (§13.180): `scnSceneSystem`'s vtable
  (`0x144914108`) +0x230 is CreateSceneInstance (171003153,
  `0x142de3d30`) and +0x1b0 the request queue (2083726687, `0x141c8f440`,
  forwarding the 0x20-byte request to +0x298), the same arguments. The TV
  (3398506835, `0x1432868a0`) and the cut multiplayer's client
  (3618381882, `0x142dafb20`) inline three helpers: the params' constructor
  wrapper (2.50 446828003) calls the constructor 723851351
  (`0x1439aa8f0`, `(params, u16 0x100)`, 0x100 kept at +0xBC; the same
  code and hash on 2.50, `0x1402cae6c`); the entry point's setter (2.50 3259568574) is the set insert 1911699085 (`0x1439acc60`, `(params +0x58,
out {where, new}, &{CName, u32 0})`; 2.50 `0x1411d1168`); the extra's
  destructor (2.50 731975264) is three handle releases of extra +0x20,
  +0x10, +0 by `0x140a73b80`, the function the params' destructor (449252836,
  `0x1427975c0`, unchanged) calls after `lea rcx, [rbx+0x78]`. Params +0xB8
  |= 1 as before. [2.51-offline]
- **Casting**: the dispatcher (3969919645, `0x142dbfe30`) still reads the
  actor's id at +0 and its plan at +0x28 and calls the bind (2566022476,
  `0x142dc05c0`) with `(casting, performer, resolved {i32 kind, 2 = an
entity; EntityID +8}, u8, …)`. [2.51-offline]
- **Map pins** (§13.167, §13.168): `PointOfInterestMappin_SetPhase`
  (803085170, `0x142faeaf0`) inlines its table lookup with the same
  offsets (system +0xE0, journal hash +0x8C, table +0x110/+0x118/+0x124/
  +0x128, 6-byte records, tracked pin +0x1B8); TrackMappin (3769177737,
  `0x142fc65d0`) is still `gamemappinsMappinSystem`'s vtable (`0x144931198`)
  +0x220, lock +0x198, id +0x1B8. [2.51-offline]
- **Device casts** (§13.65), read in the running 2.51 game at its main
  menu: `CClass` funcs +0x48, listeners +0x1B0 (Device: 113, each callback
  name one of its functions), an event class's `eventTypeId` +0x2C0
  (`ActionBool` 1817, others -1); `Device.EnterWorkspot` scripted with 203
  bytes of bytecode at `CBaseFunction` +0x80/+0x88; `PlayInDevice` and
  `PlayInDeviceSimple` native. [2.51-offline]
- **Who fills a class's listeners** (2026-12-15, disassembled):
  `CClass::RegisterListener` 3532535727 (`0x140305960`, `(class, name,
event class, callback)`) reads the event class's type, a word at +0x2C0
  (+0x14), gives it the next one from a global counter when it is -1 (no
  type yet), builds a listener on the stack (name +0x18, type +0x20,
  scripted +0x22 = 0) and appends it to the class's +0x1B0 (+0x77), then
  sets the type's bit in the 2048-bit mask at +0x1C0. The script loader's
  pass 3315405319 (`0x1403729a0`) does the same for every function of
  every scripted class that is an event (flags +0xA8 bit 3, +0x283) with
  one parameter (params +0x28, size +0x34 = 1) holding a handle to an
  event class: the listener's name is the function's full name (+0x08,
  +0x2DB), its type the parameter's class's, scripted = 1 (+0x364), on
  the function's own class. So a scripted listener of Device names one of
  Device's own functions, whose parameter's class carries its type.
  `casts.cpp` checks those reads, then Device's listeners so.
  [2.51-offline]
- To check in game first: `story scene play` (params built by hand), a
  closed conversation option and a private scene's class (the load
  request), an NCPD pin's phase and track (openworld-guest).

### 13.331 How a dialog line's lipsync clip reaches the face, and the two events that carry it outside a scene (2026-12-13, disassembled and decompiled 2.51 exe, 2.51 RTTI; not run)

Continues §13.184 ("Playing a line"). Read statically with `tools/re` on
the 2.51 exe (3.0.88.65183); the game was not run. Every fact below is
[2.51-offline] (decompiled) unless tagged otherwise. Addresses are
2.51's, each with its address-library hash.

**§13.184's functions on 2.51**

- Still hashed: the dialog line handler `0x142e80430` (844443047), the
  per-actor lipsync load `0x142f13570` (1340945009, the lipmap lookup
  inlined in it: 1565927048 is gone), the request's apply `0x142f75810`
  (2037587860), the face component search `0x143998e40` (3044616019),
  the controller's event table `0x1418ac130` (3626049085), queue-with-
  target `0x1418b2c70` (3630771354), the `entSceneAnimSetEvent` handler
  `0x1418b2ea0` (3789299141), `0x142f39f00` (1228418931), `0x142f39db0`
  (2503290382). Gone (inlined or rebuilt): 3871310582, 1396581904,
  508642749, 3786490785, 3759548164, 2745707719, 536495046, 3929361458, 3616166156.
- `0x142f13570` reads the lipmap from `loader+0x188` (a load token, the
  resource handle at token +0x28, checked `animLipsyncMapping`), binary
  searches `scenePaths` (+0x48, `Uint64`) for the 8-byte scene key,
  then `sceneEntries` (+0x58, 0x20 each: `actorVoiceTags` +0x0
  `array:CRUID`, `animSets` +0x10 `array:raRef:animAnimSet`, a path
  hash each) for the voicetag, and requests the set (`0x1403583e0`)
  into the ring at `loader+0xF0`: as on 2.50. Where the scene key
  (`instance+0xB8`) is written: not traced. A lipmap reachable without
  a scene instance (a global, the localization manager): not traced.
  V's voicetag: `scnPlayerActorDef.voicetagId` (+0x20, `scnVoicetagId`:
  one `CRUID`), `locVoiceTag.id` (+0x30) in a `locVoiceTagListResource`;
  what it is derived from: not traced.

**The line's command**

- The handler copies the `scnscreenplayDialogLine` (0x28, index
  `screenplayLineId >> 8`) and, when the event's flags (`*arg3`) have
  bit 1 and the override byte is 0, builds a play-animation command
  with `0x142e824e0` (2459466634): 0xD0 bytes, vtable `0x1449299b0`
  (dtor `0x142eb19f0`, 2397048884), pushed on the scene's command list
  (64 inline pointers, count +0x200, overflow +0x208). One more per
  `additionalSpeakers` entry.
- Command layout: +0x18/+0x1C performer id (`id << 8 | 1`); **+0x20
  `femaleLipsyncAnimationName`, +0x28 `maleLipsyncAnimationName`**;
  +0x30…+0x44 six floats (two event times scaled by the constant at
  `0x1449fef8c`, 0, 1.0, 0 or 1.0; meaning not decoded); +0x48…+0x4A
  three bytes 1; +0x58 byte 1; **+0x60 the line's `locstringId`** (8
  bytes); +0x78 a `scnAnimName` (0x48; `type` +0x30 `direct`, the
  female name at +0x38); +0xC0 dword 1; +0xC4 float; +0xC8 byte; +0xCC
  dword 0…2. The command has no execute slot (its vtable +0x18 only
  appends it to its performer's list, `0x142d7e560`).
- The scene's animation pass `0x142eae120` (2921076202) turns each
  performer's play commands into 0xB0 entries (`0x142eb0fd0`,
  2918194132: the name, the command's +0x20…+0x78, a duration from
  `0x142f03790` or `0x140a04260` with the locstring id) and hands the
  batch to a per-performer-kind table; only kind 0 has a handler,
  **`0x142f04040` (1100816455; thunk `0x142f05570`, 419506411)**, the
  other three slots are an empty function.

**Playing: mixer-slot params, as anim graph custom data**

- `0x142f04040` allocates an **`animMixerSlotParams`** (RTTI class,
  0x70, vtable `0x1444a5c68`, no reflected property): +0x30 dword,
  +0x34 flag byte, three arrays of 0x58-byte entries at +0x38, +0x48,
  +0x58, +0x68 byte. `0x142f208d0` (2980327566) appends one entry per
  command to the array at +0x38: a copy of the command's +0x20…+0x78,
  then
  - +0x00 `CName` the clip to play, +0x08 `CName` the other one: the
    `scnAnimName`'s name (female) first; when +0x40 is not 0 and the
    performer's byte +9 is 0, swapped (male first). That byte is
    `(x+0x19) == 2` of an object of the scene context (+0x18 feeds
    byte +8); which of body and `alwaysUseBrainGender` it is: not
    traced.
  - +0x10, +0x14 floats (shifted by a latency term when +0x40 is not
    0), +0x18…+0x24 floats, +0x28…+0x2A three bytes, +0x38 byte
    **facial** (the command's +0xC0 == 1), **+0x40 the locstring id
    (not 0: a lipsync entry)**, +0x48 byte (name type reference or
    container), +0x50 byte (name type dynamic).
- The params go to the scene's per-entity store (`0x142ec83b0`,
  3816564138: map at system +0x1E0; facial params, by the predicate
  below, in the map at +0x60, the others at +0x0; a second batch for
  the same entity is merged) and from there to the entity's
  `entAnimationControllerComponent` with **`0x1418ae8f0` (1384980888):
  `(controller, handle<animMixerSlotParams>*, bool)`**, the scene
  passing 1. It takes the controller's spin byte (+0x1DB), gets the
  controller's pending block (`0x1418b27a0`, 0xF0 bytes, at controller
  +0xC8), appends the handle to the block's array +0xD0 (16-byte
  handles, no duplicate), ORs the bool into block +0xE6 and sets
  controller +0x1DA. What the bool changes, and the code that hands
  the block's array to the animated components' graphs: not traced.
- **`entAnimGraphCustomDataEvent`** (RTTI class, 0x50, `redEvent`,
  vtable `0x144692e98`, no reflected property) reaches the same
  function: the controller's event table registers `0x1418b2c30`
  (2286886888) for it, which takes the handle at event +0x40 and calls
  `0x1418ae8f0` with the bool 0. Other callers of `0x1418ae8f0` outside
  scenes: `0x142a6ed80` (3732083290, an empty params to the controller
  at its object's +0x280) and code at `0x1418e0ae2`…`0x1418e2560`.
- Both mixer nodes listen for custom data of class
  `animMixerSlotParams` (class pointer global `0x144fc34b8`, read at
  `0x1407d8c25` and `0x1409040b8` where each node instance registers
  its listener): `animAnimNode_MixerSlot` (0x150) and
  **`animAnimNode_FacialMixerSlot`** (0x2D8, vtable `0x1444ac120`).
- The facial node's listener `0x1407d1990` (3453694534) drops params
  for which `0x1407b4d40` is false (true when params +0x68 is set or
  any entry of the three arrays has +0x38 set), clears its lists
  (`0x1407d1ab0`) and sorts each entry (`0x1407d1bd0`, 2154443964):
  **+0x40 not 0: the node's one lipsync slot** (instance offset at node
  +0x198); else +0x48 set: the list at node +0x1D8; else the three
  bytes +0x28…+0x2A all set: the list at +0x1A8; else the list at
  +0x1C0. A new batch replaces the previous one.
- A slot is filled by `0x1407ce090` (3272485395): the clip is looked
  up by name in the listener's anim-set context with `0x1409a0410`
  (name, 1, 1, 0); **not found, the entry's second name is looked up**
  (so both genders' names may be given); neither found, the slot keeps
  index -1 and plays nothing. No other mouth movement is produced on
  this path: no audio-driven or generic clip. RTTI has no class named
  Viseme, JawOpen or a lipsync fallback; `animAnimNode_Sermo` (0x70)
  and `animFacialSetup`'s sermo buffers are the facial pose solver.

**Attaching sets by event (2.51)**

- `entSceneAnimSetEvent` (0x58, `redEvent`, vtable `0x144692fa0`, no
  reflected property): handler `0x1418b2ea0`: byte +0x50 set:
  `0x1418b2c70(controller, &event+0x40, target = 0)`, which copies the
  array (elements **0x18 bytes**; on 2.50 a set handle and a byte, not
  re-read) and appends `{array, target}` (0x18) to controller +0xD8;
  byte clear: `0x1418b2dd0` (2215521791) appends the array to
  controller +0xE8. The scene's own call passes the face component as
  target (§13.184); what a null target attaches to: not traced.

**For co-op** [unverified: a path from the facts above, nothing run]

- A plugin path exists on paper, two events on the puppet, no scene
  instance: (a) the set: `entSceneAnimSetEvent` with the loaded
  `animAnimSet` and byte +0x50 = 1, or `0x1418b2c70` (3630771354)
  called with the face component (`0x143998e40`, 3044616019) as
  target, as the scene does; (b) the clip:
  `entAnimGraphCustomDataEvent` whose +0x40 handle is an
  `animMixerSlotParams` with one entry in the array at +0x38: +0x00
  `f_<string id>`, +0x08 `m_<string id>` (or the reverse), +0x38 = 1,
  +0x40 = the line's string id, the floats and bytes as the dialog
  handler writes them. Both classes are created through RTTI; every
  field is a raw offset: a startup layout check on the classes' sizes
  (0x58, 0x50, 0x70) is the least guard.
- The set itself: the lipmap's `animSets` path hash for (scene key,
  V's voicetag), loaded by the plugin. The scene key and a lipmap
  outside a scene instance are not traced: the host's game runs the
  scene and could send the set's path hash with the line (its loader's
  lookup `0x142f13570`), or the key must be traced first.
- To verify in a running game before any use, in this order:
  1. the puppet has an `entAnimatedComponent` whose rig's
     `trackNames[0]` is `faceEnvelope` (`tools/re/live.py anim`), and
     that component's graph holds an `animAnimNode_FacialMixerSlot`;
  2. on an NPC speaking in a scene: the controller's pending block
     (+0xC8) array +0xD0 holds an `animMixerSlotParams` with the entry
     layout above (the six floats' values, the bytes, +0x40);
  3. the 0x18 element of the sets array (`entSceneAnimSetEvent` +0x40,
     controller +0xD8) read on a scene actor;
  4. custom data pushed with the bool 0 (the event's way) reaches the
     face component's graph as the scene's bool 1 does;
  5. a set queued with a null target is found by the facial node's
     name lookup (else call `0x1418b2c70` with the face component);
  6. the lipmap entry for a known scene: its key against the scene
     file's path hash, V's voicetag against the scene's
     `playerActors[].voicetagId`;
  7. removal: the scene's remove (request vtable +0x10) was not
     traced on 2.51; a set left on a puppet must be shown harmless or
     removed.
- Riskiest: (a) with a hand-built array element and an untraced
  target, read by the animation jobs; the params of (b) are freed by
  their handle and replaced by the next batch.

### 13.346 A quest's phase under an open-world phase: what was tried to tell it, and the two the fixes phase starts (2026-12-13, 2.50's archives, offline; not run)

For the freeze (`story::OwnerBelow`, the exception file's `phase … story`
lines; `docs/architecture/story-audit.md`, finding 5). After §13.250.

- **The fault**: `base\quest\bugfixing\open_world_bugfixing.questphase`
  (an open-world phase, Codeware's list) starts
  `base\quest\minor_quests\mq059\mq059.questphase`, the whole quest (78
  nodes of the journal's `quests/minor_quest/mq059_freedom` in 8 phases,
  17 messages, its scene `mq059_play_vos.scene`, a chase, 25 spawns, a
  reward),
  and through `sts_glen_bugfixing` and `sts_hey_gle_06_bugfixing`
  `mq044_main.questphase` (8 journal nodes), which `mq044.questphase`
  starts too. A phase under an open-world one ran on a frozen guest
  (`quests.cpp` `OwnerOf`): two games played `mq059`. [2.5-static]
- **Signals tried over every node an open-world phase runs** (252,488
  nodes, `tools/archive/storyaudit.py`), none telling these two apart:
  - _a journal node of a quest entry_ (`questJournalQuestEntry_NodeType`:
    quest, phase, objective, description): the open world sets 1,700 of
    them itself (the vehicle metaquest 180, the courier and Dogtown's
    street stories 1,083, the gigs' open-world parts 350);
  - _the journal's folder_ (`quests/minor_quest/…`, `ep1/quests/minor_quest/…`):
    19 phases, of which 10 are these two quests' and 9 are not (Dogtown's
    world stories `wst_ep1_02`, `_04`, `_05`, `_09`, `_11`, `_21`, two gig
    clean-ups, a fix), and `regina_bugfixing` and `ma_hey_spr_06_bugfixing`
    mend one entry each of `mq043` and an NCPD activity;
  - _a phase the story starts too_: 60 phases are met under both (the
    world stories, the scavenger hunts, Dogtown's dynamic events): all
    would wait.
    The journal's quest type (§13.250) is not in a phase. [2.5-static]
- **The rule**: a phase listed `story` and everything under it is the
  story's, whatever is above it; a listed open-world phase deeper still is
  its own again. Two lines; the audit's verdicts change for `mq059` and
  `mq044` alone (633 quests). [2.5-static; the freeze's hook 2.5-untested]
- **Left for the game machine**: `worldstate.py` counts both as running
  (they are under a running root), so the facts they write are in no
  catalogue of the host's world; rerun it on the archives.
- To check in game: a guest whose save has `mq059` not started, `quest
trace on`: `quest: a quest's phase, the story's wherever it is started`
  and none of its nodes run.

### 13.347 A romance's night, told from the scenes' own data: V undressed by the quest; the two it misses (2026-12-13, 2.50's archives and 2.51's scripts read, offline; not run)

For private scenes (`story::PrivateUndressed`, `dist/exceptions.txt`'s
`scene` lines; `docs/architecture/story-audit.md`, finding 4).

- **The class rule's reach** (`engine/scenes.cpp` `Classify`: a private
  actor and two actors at most, never a main quest's): of the scenes a
  quest starts (`tools/archive/storyaudit.py`), it misses every night but
  the joytoys': `sq027_06_panzer.scene` casts 13 (the Basilisk's crew,
  Johnny, V's third-person stand-ins, the tank), `sq029_06a_sex.scene` 7,
  `mq055`'s four dates the four partners at once, `q003_08_stout.scene` is
  a main quest's. Counting people does not mend it: an actor has no type
  (Johnny, a vehicle, a stand-in of V are `scnActorDef`s like the
  others; only some carry a character record), and the Basilisk scene is
  a conversation of nine before its night. [2.5-static]
- **The signal**: the quest event `UndressPlayer` (class at final.reds
  2.51:511440, `isCensored`), sent to the scene's `InvisibleSceneStash`
  (:511356 `OnQuestUndressPlayer`: unequips V's clothes into the stash's
  persistent state; `OnQuestDressPlayer` :511379 puts them back). 15
  scenes hold one: the three nights above, the four dates, Meredith's,
  the seven homes' interaction scenes (the shower) and
  `mq300_safehouse_interactions.scene`. None is a false one: each
  undresses V for a night or a shower. [2.5-static; the callbacks'
  thread 2.5-untested: a device's `cb func`, taken as a job thread's]
- **What it misses, and why no signal finds them** (the exception rule's
  failed attempt): `sq028_05_sex.scene` (Kerry: cast `kerry`, `johnny`,
  `sq028yacht`; no `UndressPlayer`, no `DressPlayer`, no fade, tiers 1
  and 4, 2 hubs) and `sq030_09_pier.scene` (Judy: cast `Judy`, `Johnny`,
  `EVELYN`; it plays `sq030_10_sex__player.anims` itself, the scene
  `sq030_10_sex.scene` is started by no phase; no undress event either:
  V is in a diving suit). Tried on both: the undress event (none), the
  actor count (3: over the rule's 2), the category (sideQuests, as
  every scene of their quests), the tier (4, as 847 scenes), the
  animation file's name (a name, not a signal). Listed private as
  `scene` lines. [2.5-static]
- To check in game: the host plays `sq027_06_panzer` to its end with a
  guest beside it (`story: our private scene` from the undress to the
  dress, the conversation before it shared); `sq028_05_sex` and
  `sq030_09_pier` private from their start.

### 13.348 What the quest conditions take for "the player": an area, the wheel, the inventory; a remote V's puppet on the host (2026-12-14, 2.51's exe read in Ghidra, `rtti.json` of 2.51; not run)

For decision 4 of `story-coop.md` and `story-audit.md`, finding 8. Hashes by
`tools/re/addr.py` on 2.51. All [2.51-offline].

- **`questTriggerCondition`** (0x88: `type` +0x38, `triggerAreaRef` +0x40,
  `activatorRef` +0x48, `isPlayerActivator` +0x80; vtable `0x1448bb390`):
  its instance (ctor `0x142b85990`, 2296724970) registers a listener per
  area with the system registered as `gameIStreamingMonitorSystem`
  (slot 0x1b0 `0x142030aa0`, 1484734708), whose enter and exit (slots
  0x1c0 `0x142030e90`, 1600269171; 0x1c8 `0x142030f60`, 830089999) call
  every listener with the activator's entity, unfiltered. The notifier
  (`questTriggerNotifier_QuestInstance`, enter `0x142b84690`, 2716282546)
  filters by channels only (`includeChannels`/`excludeChannels` against
  the activator component's: `TC_Player`, `TC_Human`, `TC_Vehicle`…), no
  class: NPCs and vehicles reach quest conditions where the area's
  channels take them.
- **The decision** (`0x142b83800`, 736895286): with `isPlayerActivator`,
  the entity is a `gameObject` with the player-controlled bit
  (`gameObject+0x1fc & 4`, §13.121; `IsPlayerControlled` `0x141bb1f40`, 2080251669) set; no `PlayerPuppet` test, no `IsPlayer()`, no
  `GetPlayer(0)`. Without it, the entity `activatorRef` resolves to,
  by identity. The level check (`0x142b86b50`, 1805197244) asks the player
  system's controlled objects (slot 0x1d0 `0x1433b8ee0`, 1738747318: the
  peers' table, V alone in single player; else slot 0x1e0, the local
  controlled object). `AllInsideMP` and `AllOutsideMP` are read as
  `IsInside` and `IsOutside` (`0x142b85da0`, 2139889693).
- **A remote V on the host**: a tandem puppet is an `NPCPuppet` with that
  bit clear (§13.123) and not in the peers' table: it fires no
  `isPlayerActivator` area by event or by the level check, and no
  `activatorRef` area (never the referenced entity). Decision 4 holds by
  the engine itself. Setting bit 4 on puppets (the multiplayer leftovers'
  row 3) would make every such area fire for a guest: never.
- **`questCharacterMount_ConditionType`** (118 waits for V at the wheel:
  `childIsPlayer` +0x70, `parentRef` +0x78, `role` +0xb4; vtable
  `0x1448e8cc8`, `0x142ca8550`, 1871783119): the child is the host's local
  controlled object (player system slot 0x1e0), the parent the referenced
  vehicle; the mounting system answers. The host's own V only: a guest's
  puppet at that wheel never satisfies it, and holds the seat until it
  leaves.
- **A vehicle in an area** (128: `activatorRef` a vehicle,
  `isPlayerActivator` false): identity of the host's entity with the one
  whose activator component crossed the area; the driver is not read. The
  host's own body of that car counts whoever drives it (a host car handed
  to a guest, moved by its states: `traffic.md`); a guest's own car is a
  copy on the host and never does.
- **`questInventory_ConditionType`** (693 waits: `isPlayer` +0x70,
  `itemID` +0x74, `itemTag` +0x80, `quantity` +0x88; vtable
  `0x1448c4888`, `0x142bb7b50`, 1841963711): the owner is resolved to the
  host's local controlled object (`0x142d2d600`, 1962356991), then
  `gameTransactionSystem`'s `GetItemQuantity` (`0x141f5d5a0`, 3190495549),
  by tag or in all. The host's V's inventory alone.
- **What follows** (`story-audit.md`, finding 8): the areas need no rule;
  an item tagged `Quest` or a keycard already goes to the host's V
  whoever looted it (`SharedItem`, `loot.md`), 279 of the 694 waits; the
  other 415, the wheel and a guest's own car are limits.
- Not read: `questGatherTriggerCondition`'s own filter (`0x142cf4dc0`),
  the quest notifiers' channel masks in the sectors.
- To check in game: a guest's puppet alone in an objective's area,
  `quest trace on` on the host: nothing moves until the host's V walks
  in; a guest at the wheel of q304's getaway car before the host: the
  wait holds until the host's V drives; a guest driving a host car handed
  over into an area that waits on it: the host's phase moves, with its
  own car not; a guest looting a body's item tagged `Quest` and one that
  is not: the first moves the host's wait, the second does not.

### 13.388 The endings' credits and the point of no return, as the quest data plays them (2026-12-14, the 2.50 and 2.51 archives read with `tools/archive/cr2w.py`; the 2.51 scripts; not run)

For `story-audit.md`, finding 6 (review pass 4). All [2.5-static], the
same nodes in 2.51's files.

- **Credits that end the game**: the base game's endings
  (`base\quest\main_quests\epilogue\final_boards.questphase`, five
  `questSwitchToScenario_NodeType` nodes) and the Tower's
  (`ep1\…\q307\phases\q307_ending_board.questphase`) switch to
  `MenuScenario_FinalBoards` (final.reds 2.51:335557).
- **Credits the game goes on after**: Phantom Liberty's two endings,
  `q305_08_border_crossing` and `q306_05_launchpad`, switch to
  `MenuScenario_FinalBoardsEp1` (:335682) with a
  `questFinalBoardsLoadPonRSave_NodeType` whose `loadPointOfNoReturnSave`
  is false; `q305_10_reed_finale` and `q306_06_epilogues` follow (each
  with its `point_of_no_return_out`). No other phase switches to either
  scenario (every phase and quest file scanned).
- **The point of no return in q115** (`q115_00_hanako.questphase`): V in
  `#q115_tr_point_of_no_return` shows a quest tutorial popup
  (`questShowPopup_NodeSubType`: `pauseGame`, full screen, the journal
  onscreen `onscreens/point_of_no_return/q115_point_of_no_return`), its
  close sets `q115_ponr_pop_up_closed`, then the checkpoint
  `pointOfNoReturn` (`q115_point_of_no_return`) saves. The popup's text
  reaches the UI as a `PopupData` (title, message) on
  `UIGameData.Popup_Data` (:318281), nothing that tells it from another
  tutorial but the journal path.
- **`questShowPointOfNoReturnPrompt_NodeType`** (the same phase) is the
  rewards screen: reached only through the condition on
  `added_ponr_rewards`, which the game sets when it loads the save before
  the point of no return after an ending; `PopupsManager.OnSpawnPonRRewardsScreen`
  (:362994) opens `ponr_rewards.inkwidget`, whose controller draws the
  ending's art from `q201_done` … `q204_done` (:393106). Not a warning
  before the ending.

### 13.389 The point of no return's own signal: the checkpoint's `pointOfNoReturn` flag, against the quest popups (2026-12-15, every quest phase, quest and scene of the 2.50 archives read with `tools/archive/cr2w.py`; the RTTI dump; final.reds 2.51; not run)

For `story-audit.md`, finding 6 (review #740). Every `questQuestPhaseResource`,
`questQuestResource` and `scnSceneResource` of `~/.cache/tandem/archive-2.50`
(2.51 changed only mq058 … mq062's quest files). All [2.5-static] but the
last point.

- **`questCheckpointNodeDefinition.pointOfNoReturn`** (a `Bool` at +0x4A in
  the RTTI dump, beside `saveLock`, `ignoreSaveLocks`, `endGameSave`,
  `retryOnFailure`, `additionalEndGameRewardsTweak`; the save it makes is
  the `inkSaveType.PointOfNoReturn` the game loads after an ending): set on
  **2 of the 4360 checkpoint nodes** (1870 files), both a point of no
  return: `q115_00_hanako.questphase` node 131 (`q115_point_of_no_return`,
  after its popup's close) and `q307_01_pickup.scene` node 617 (a
  `scnQuestNode`, after the choice at node 1981). Both lead to endings
  whose credits open `MenuScenario_FinalBoards` (§13.388). The 94
  `endGameSave` checkpoints are all `final_boards.questphase`'s
  (`after_credits`, `q307_ending`): past the credits.
- **The node types named for it**: `questShowPointOfNoReturnPrompt_NodeType`
  (1 node, q115's rewards screen, §13.388) and
  `questFinalBoardsLoadPonRSave_NodeType` (2, Phantom Liberty's endings).
  Neither is the passing.
- **Quest popups** (`questTutorial_NodeType`, subtype
  `questShowPopup_NodeSubType`: 739 nodes in 130 files, 438 opening one):
  124 opening ones pause the game (122 full screen, 2 a popup) in 51
  files: the prologue's and the gameplay tutorials (q000 51, tutorials 23,
  q001 14, q005 8, open world 8, bugfixing 7, mq000 3, others 1 each),
  q115's and q307's point-of-no-return warnings among them (q307's in the
  same scene as its checkpoint). Nothing but the journal path
  (`onscreens/point_of_no_return/…`) tells the two warnings from the
  tutorials. The scripts see each as `PopupsManager.OnUpdateData`
  (`UIGameData.Popup_Data`, a `PopupData`: title, message, icon, video;
  `Popup_Settings`: `pauseGame`, `fullscreen`; final.reds 2.51:362456),
  written natively only. Relaying them all would show guests every
  tutorial of the host's prologue; told apart, a path: rejected.
- **A fact set does not always show its popup** [2.51-offline]
  (`tutorials.questphase` of the 2.51 archives, its links walked from the
  input node, 2026-12-24): of its 11 popups that pause the game 8 are
  reached; the other 3 (`vehicle_buying`, `police_introduction` twice) are
  not. `vehicle_buying`'s wait node (47, `vehicles_buying_tutorial >= 1`)
  has nothing linked to its input; the wait the input does start on that
  fact (196) leads nowhere. Seen: the fact set in a session, no popup
  (`time-tutorial`, 2026-12-24).
- **Seen at run time** [2.5-untested]: a checkpoint in a phase runs
  through `QuestPhaseInstance::ExecuteNode` (§13.15), the quest node hook
  every game installs when `quest_freeze`, `scene_privacy` or
  `scene_replay` is on; `engine/quests.cpp` `ObserveNoReturn` reads the
  node's class and the flag by RTTI and the host tells its guests
  (`proto::NoReturn`, `how` `kNoReturnCheckpoint`, protocol 51). A scene's
  own quest nodes never reach that hook (§13.240): q307's checkpoint is
  seen by the scene node hook on `scnQuestNode`'s slot +0x148 instead
  (§13.405; the one address story-coop.md's principle 6 lets in without
  retiring one), and told the same way.

### 13.390 The quest context's teardown: every `CreateContext` is paired with `0x142c42cc0`, which frees what it and the run allocated (2026-12-16, the 2.51 exe: `tools/re/asm.py`, `xref.py`, Ghidra; not run)

- `QuestsSystem::CreateContext` (3144298192, `0x142c474b0`) [2.51-offline]
  fills the 0x340-byte context: empty arrays at +0x58, +0xB0, +0xE0 and
  +0xF8 (their buffer the static `0x1446f10b8`), the phase context at
  +0x110 (vtable `0x1449035c0`), the back pointer at +0x330; then, its
  phase stack (+0xF8, capacity +0x100) under 16, grows it to 16 entries of
  8 bytes (`red::DynamicBuffer::ResizeBuffer`, `0x14029a500`, at
  `0x142c47604`): a heap block on every call.
- Its teardown is `0x142c42cc0` (3669494853) [2.51-offline]: it frees the
  phase stack (+0xF8), the 0x18-byte array at +0xE0 (each element's +8
  released first), what sits at +0xC0, the map at +0x80…+0xB0 and the one
  at +0x30…+0x58, each through its allocator (the vtable at +0x58, +0xB0,
  slot +0x20). The engine's 15 callers of `CreateContext` (`xref.py`) are
  exactly its 15 callers, the same count in each (two in `0x142c434f0` and
  in `0x142c45ab0`): every context the engine makes, it tears down.
- Codeware's `QuestPhaseExecutor` frees only the phase stack (its
  `QuestContext`'s `DynArray` member). The quest freeze's replay
  (`engine/quests.cpp` `Replay`) built the context on its own stack and
  never released it: each signal given back leaked the phase stack and
  whatever its run had put in the others, up to 4096 signals per freeze's
  end. It calls `0x142c42cc0` on it after `ExecutePath` now (a hash, found
  with `CreateContext`; missing: the freeze stays off).

### 13.393 Blackwall, Songbird's cyberspace and Mikoshi: what tells another world there (2026-12-20, every cached quest phase and scene of q110, q113 to q116, q201, q303 to q307 in the 2.51 archive cache, read with `tools/archive/cr2w.py`, their status effects and restrictions resolved in the 2.51 TweakDB, `tools/archive/tweakdb.py`; final.reds 2.51; not run)

For `elsewhere.md`'s open line (inventory 80). Other worlds are told by the
`Braindance` blackboard, a status effect tagged `Cyberspace` or
`CyberspacePresence`, a `*Cyberspace` district, a replacer record
(`Elsewhere.reds`). All [2.5-static].

- **The tagged restriction is the base game's alone**:
  `GameplayRestriction.Cyberspace` (tags `Cyberspace`, `CyberspacePresence`,
  `Tier2Locomotion`, `BlockAllHubMenu`, `NoScanning`, `NoRadialMenus`,
  `NoZooming`, `NoPhone`, `ForceStand`…) is set by
  `q110_cyberspace_manager.questphase` only, beside
  `questSetCyberspacePostFX_NodeType` (the datamosh) and a player status
  effect. The districts `Coastview_q110Cyberspace`,
  `CorpoPlaza_q201Cyberspace` and `LittleChina_Q101Cyberspace`
  (`gamedataDistrict`) are the other base-game ones; none is Mikoshi's or
  Phantom Liberty's.
- **Mikoshi** (q116): `q116_cyberspace.questphase` swaps V for Johnny
  (`questReplacer_NodeType`, `#johnny_replacer`: the replacer test already
  holds) and adds `GameplayRestriction.NoPhone`; `q116_04_mikoshi_intro`
  and `q116_05_mikoshi.scene` add `ForceStand`, `NoJump`, `NoScanning`,
  nothing tagged as another world, no district. Their moment is told by
  the scene tier (the posture rule: watched).
- **Phantom Liberty** (q303 to q307, the cached files): no status effect
  or restriction tagged `Cyberspace` or `CyberspacePresence`, no
  `questSetCyberspacePostFX`, no district, no replacer. Songbird's
  Blackwall channeling (`q306_04b_blackwallchanneling.questphase`) runs
  `questTimeDilation_World` and fact checks; its other cyberspace moments
  (`q305_07_brain_hack.scene` and the like) add only breathing camera
  effects (`BreathingHeavy`, tag `CameraAnimation`) and generic
  restrictions. The concert's braindance (`q303_06d_concert_braindance`)
  is a braindance (the blackboard). The `BlackwallMark` and
  `BlackwallBrainMeltDeathAnimation` tags are on NPCs (the Blackwall
  gateway's power, final.reds 2.51:427630, :462480), not on V.
- **What follows**: no generic signal marks these three as another world;
  each plays as a scene, which the moment rule already reads (scene tier,
  the `CameraAnimation` tag, restrictions), so a guest beside the host
  watches them as any moment. What another world adds beyond that (the
  body kept where it was, the others' puppets hidden from a V away) does
  not apply: V's entity is the scene's camera there, not flown away from a
  body. Not added to the detector; no exception entry (no moment needs
  one). To confirm on two games: `story-probe-moment-cutscene` on a save
  at q116 or q306.

### 13.395 A gig's graph position at home: no setter; the freeze's own two levers would stand in, unmeasured (2026-12-20, the 2.51 RTTI dump, `plugin/src/engine/quests.cpp`'s measured layouts, Codeware's `QuestsSystem.hpp`; offline, not run)

For `progression.md`'s "not its quest graph's position" (inventory 61).

- **No setter.** `questQuestsSystem`'s script functions are `GetFact`,
  `GetFactStr`, `SetFact`, `SetFactStr`, `RegisterListener`,
  `UnregisterListener`, `RegisterEntity`, `UnregisterEntity`,
  `GetGameplayTimerData` (2.51 RTTI): nothing moves a phase. Codeware's
  `StopPhase`/`RestartPhase` vfuncs stay commented out ("Open-world
  completion state", above). [2.51-verified offline: RTTI dump]
- **What the freeze already reaches** (`engine/quests.cpp`, §13.15,
  §13.256): every node a phase runs passes `QuestPhaseInstance::ExecuteNode`
  (refused by returning 1), and the root phase's `ExecutePath` (vfunc
  +0x120) runs a node of a phase as if its signal had just come. So a gig
  the ledger says was done apart could, at home, have its phase's nodes
  refused (its scene never set again) and its output node run on its
  success socket (the fixer's graph told it ended). Which output socket a
  gig's success is, and whether a fixer's loop waits on it or on the
  `*_done` facts already set, is in each gig's phase data and was never
  measured: an output run on the wrong socket would end a gig as failed for
  good in that save. Not built offline (`progression.md`). [2.51-static]
  Read since (§13.420): no output is needed, the refusal alone is built.

### 13.420 A gig's own phases in the cooked graphs: one phase node holds all its scenes, its output is no one's signal (2026-12-21, every quest phase under the two gig roots of the 2.51 archive cache read with `tools/archive/cr2w.py`, `tools/archive/owncontent.py`; offline, not run)

For `progression.md`'s "The graph position" (inventory 61).

- **The tree.** Under each gig root (`street_stories.questphase`,
  `ep1_street_stories.questphase`: the exception file's `phase … gig`
  lines) the phase nodes go district, sub-district, gig: 1,487 phase
  nodes and 508 scene nodes under the base game's. A phase node names its
  resource (`phaseResource`) and, cooked, often holds its graph inline
  (`phaseGraph`; a bare input and output beside a resource is a stub);
  the inline graphs of a district hold whole sub-phases of its gigs.
  [2.51-static]
- **One phase node per gig holds its scenes.** For 76 of the catalogue's
  77 gigs, every scene of the gig's folder is under a phase node starting
  a phase of that folder (`sts_wat_kab_02_phase.questphase` at node path
  7.2.7 under the base game's root; Phantom Liberty's at 50.N); one gig
  has two such nodes (the same resource started from two districts), one
  (`sts_wbr_jpn_09`) none in its folder. A gig's bugfixing, cleanup and
  prestate phases (the district's bugfixing phase, the new fixer loop's
  prestate control, Phantom Liberty's cleanup) hold none of its scenes.
  Outside them: one ripperdoc scene in a district's inline graph after a
  gig (a shop, not the gig). [2.51-static]
- **No success socket to choose.** Every gig phase file has at most one
  output node at its top (named `Out1`, `Out`, `OUT` or `Success`; some
  `NonTerminating`), and the district's phase node mostly leaves it
  unconnected; where it is connected (a gig's `_openworld` sub-phase)
  it starts the gig's next part. The fixers' loops read the `*_done`
  facts, which the trip home sets (`own_catalog.inc`). So a gig done
  apart needs no output run at home: refusing its own phase node's
  subtree (its scenes, spawns, debrief, rewards) stops it, and its
  bugfixing phase runs on the facts set. [2.51-static]
- **At run time** a phase instance's node path is the chain of phase
  node ids from the root (`questPhaseInstance` +0x70, Codeware's
  `NodePath`, §13.15): a gig's phase is its root's path plus the ids read
  here, and its resource (+0x30) is checked against the one read before
  anything is refused (`engine/quests.cpp` `ApartRefuses`; a different
  resource leaves it running and registers `own content partly done`).
  Whether the cooked inline graph's instance reports the node's
  `phaseResource` there is the in-game check (`own-gig-home`: the hook's
  `quest: gig … refused from path …` line, else its mismatch line;
  a resource beside a bare inline graph is there: §13.422).
  [2.51-static]

### 13.422 The running phases' tree: a phase's children, a phase's resource 0 when its graph is inline (2026-12-21, `own-gig-home` on main 471d42cd, instance a, its quest trace; the 2.51 exe disassembled at 0x142c42bc1; the 2.51 archive cache)

For `progression.md`'s "The graph position" (inventory 61; §13.420).

- **Resource 0 is an inline phase, not a failed read.** Each traced
  phase's chain matched the cooked files id for id and resource for
  resource: `0.2.82.3.19.17.8.9.24.40.2` is `cyberpunk2077.quest` (@1),
  `cyberpunk2077.questphase` (2), an inline phase (82),
  `additional_game_elements` (3), `open_world_content` (19),
  `open_world_dynamic_events` (17), `de_wat_kab_phase` (8), then four
  inline phases (`phaseResource` empty, 0 in the trace). A phase node
  naming a resource beside a bare inline graph runs as an instance with
  that resource at +0x30. [2.51-tested]
- **The base game's gig root** is at node path 0.2.82.3.19.2 (node 2 of
  `open_world_content`, read from the files). In 60 s at the test save's
  spot no node under it ran: a gig root and its phases are not met by
  waiting for their nodes. [2.51-tested]
- **A phase's children**: the quests system's root (+0x68) keeps the
  phases it started at +0x88, a DynArray of `Handle<questPhaseInstance>`
  (16 bytes an entry, its size at +0x94): 0x142c42bc1 walks them
  (`shl rdi, 4`) under the system's lock. `questPhaseInstance`'s
  constructor (0x142c6eb30) clears its own DynArray at +0x88 (Codeware's
  children). Each child's node path is its parent's and one id, which
  checks the read. `engine/quests.cpp` `RunningPhases` walks the tree
  when the gigs done apart are told, so a gig root and a gig phase
  already running are known at once (`own::ApartGigs::Learn`). Its
  startup check reads those two instructions' bytes (0x142c42ae0+0xEA,
  0x142c6eb30+0x64; feature `quest phase tree`). [2.51-offline]

### 13.396 A quest's "unseen" condition: what it reads, against a guest's detection (2026-12-19, every quest phase and scene of the 2.51 archive cache read with `tools/archive/cr2w.py`, 7299 of 11830 files; not run)

- **No quest condition reads detection.** Of the condition classes whose
  name speaks of combat, detection, security, alert or stealth, the quest
  phases use `questCharacterCombat_ConditionType` (1565 in phases, 1948
  with scenes), `questCharacterTriggeredCombatInSecuritySystem_ConditionType`
  (11, open-world street violence scenes) and one `CombatPSMPrereq`
  (mq058); the scenes `scnCheckPlayerCombatInterruptCondition` (139) and
  `…ReturnCondition` (127). A stealth objective ("don't get spotted")
  fails on a combat state. [2.51-static]
- **Whose combat state.** 997 of the phases' combat conditions keep every
  property at its default (`isPlayer`, written false where it is not:
  the default is the player, the host's V on the host); the rest name an
  NPC or a community by `objectRef` (q301's crash site, q305's bunker
  robots, a cyberpsycho…). [2.51-static]
- **So, for a guest**: its detection counts when it puts a named NPC
  into combat (the quest's NPCs are the host's, their AI the host's: a
  guest's V is their native target, `combat.md`), or the host's V into
  combat; a guest seen by an NPC the condition does not name, with the
  host's V calm, fails nothing. Whether the host's V enters combat when an
  NPC near it fights a guest is the probe `story-probe-unseen` (test
  queries `combat`, `npc N combat`). No rule in core until it answers.
- **The other probes of plan 11** have no static answer: a braindance's
  layers on a watcher (the editor's effects are the host's own render, the
  watcher's picture a camera of its game), the host's reload after the
  credits (§13.349 kept the session for a reload in play), the game's own
  fade (no script lever, §13.160): each needs the game.

### 13.397 A quest phase's class from its node classes: no signature holds (2026-12-19, the 3430 quest phases of the 2.51 archive cache read with `tools/archive/signals.py phases`; not run)

Each phase's set of node and data classes, against the exception file's
53 `phase` verdicts (43 world, 6 activity, 2 gig, 2 story), for each
verdict the single class held or lacked that best tells its phases from
every other phase [2.51-static]:

| Verdict  | Listed | Best class                       | Listed hit | Others hit | Unlisted with a listed one's exact class set |
| -------- | ------ | -------------------------------- | ---------- | ---------- | -------------------------------------------- |
| world    | 43     | `SetControllerLightColorRequest` | 1          | 0          | 22                                           |
| activity | 6      | `questTutorial_NodeType`         | 1          | 41         | 1                                            |
| gig      | 2      | `questTickDelay_ConditionType`   | 1          | 211        | 0                                            |
| story    | 2      | `SetPoliceSearchArea`            | 1          | 2          | 0                                            |

No class common to all 43 world phases but the four every phase holds;
22 unlisted phases have exactly a world phase's classes, so no rule on
node classes (any combination) can tell them. As §13.250 by the journal's
types: the `phase` lines stay. [2.51-static]

### 13.398 A romance partner's contact, from the journal's own data: no field says so (2026-12-19, every `gameJournalContact` of the 2.51 journals read with `tools/archive/signals.py contacts`; not run)

The 207 contacts carry `id`, `name`, `avatarID`, `entries`, and, set on
some, `type` (65, all `Texter`) and `isCallableDefault` (64). The four
`contact … host` partners (Judy, Panam, River, Kerry) keep both at their
defaults, as 130 other contacts do (Jackie, Takemura, Rogue, Misty…): no
field of the journal tells a romance partner's phone. With §13.23 and
§13.347 (scenes): the `actor` and `contact` lines stay. [2.51-static]

### 13.403 A V's line's own clip without a scene: what the facial mixer slot reads, where the set and the names are, and the set's attach (2026-12-20, the 2.51 exe: `tools/re`, Ghidra; the cooked `q105_00_holocall_judy.scene` read with `tools/archive/cr2w.py`; not run)

Continues §13.331; what `engine/lipsync.cpp` is built on. [2.51-offline]
unless tagged otherwise.

- **The slot's fields** (`0x1407ce090`, 3272485395, the fill): from an
  `animMixerSlotParams` entry (0x58) the slot takes the clip by the name
  at +0x00, else +0x08 (`0x1409a0410`, name lookup in the listener's set
  context), then slot +0x1C ← entry +0x14, +0x18 ← +0x10, +0x20 ← +0x1C,
  +0x24 ← +0x20, +0x28 ← +0x24 (0 when byte +0x48 is set), +0x2C the
  clip's `duration` (`animAnimation` +0x98).
- **How the lipsync slot plays** (the facial node's sample,
  `0x1407d2780`, 1243097888, vtable slot 37 of `0x1444ac120`): only on a
  frame whose node byte +0x200 is set (the listener sets it when the
  params had entries; the sample clears it after each frame), with slot
  +0x28 > 0 as its weight, sampling the clip at slot +0x1C
  (`0x1409a10f0`). Slot +0x18…+0x24 feed the clip's events
  (`0x1407cdfc0`, only when +0x24 > 0). The lipsync slot is not advanced
  by the node (`0x1407cde70` runs on the looped slots only): **the time
  comes with each batch, so params are pushed every frame of the line**,
  as the scene's dialog event does while it runs; a frame without one
  leaves the mouth to the rest of the graph.
- **The scene's entry** (`0x142f208d0`, 2980327566): a copy of the
  command's +0x20…+0x78, then the names (the scene's `scnAnimName`
  first, swapped by the performer's byte +9), +0x38 the facial byte,
  +0x24 the 0xB0 entry's +0x18 (the weight), +0x48/+0x50 the name's type;
  for a lipsync entry with a time, +0x10 and +0x14 both set to it plus an
  audio latency term (`fRam0x144d325f0` × a constant).
- **`entSceneAnimSetEvent`'s handler** (`0x1418b2ea0`, 3789299141) is two
  tail calls: +0x50 set: `0x1418b2c70(controller, &event+0x40, target 0)`;
  clear: `0x1418b2dd0` (the remove list, controller +0xE8). The sets'
  element (0x18): a `Handle<animAnimSet>` (instance, ref count) and a
  byte, matched together on remove; what the byte means: not traced (0
  used). The controller's flush `0x1418b23d0` (1129126086) hands each list
  to every component of its entity that is an animated one, through its
  animation object (component +0x40/+0x48): `0x14183bde0` adds each set
  (a count per set and byte; a target that is neither null nor that
  component skips it), `0x14183c320` removes. **A null target: every
  animated component of the entity takes the set**, the face's among them.
- **`entAnimGraphCustomDataEvent`'s handler** (`0x1418b2c30`, 2286886888)
  passes its +0x40/+0x48 handle to `0x1418ae8f0` with the bool 0. Both
  events reach the controller queued on the entity, as `AnimExternalEvent`
  does (`Entity.QueueEvent`, vanilla `final.reds`).
- **The set and the clip names are in the scene** (the cooked
  `base\quest\main_quests\part1\q105\scenes\q105_00_holocall_judy.scene`,
  read offline) [2.5-static]: `screenplayStore.lines[]`
  (`scnscreenplayDialogLine`, 0x28) names each line's clips,
  `maleLipsyncAnimationName` `m_14CAC22F732B6000` and
  `femaleLipsyncAnimationName` `f_14CAC22F732B6000` for `locstringId`
  1498223335105585152 (0x14CAC22F732B6000: `<m|f>_` and the locstring
  id in 16 hex digits), its `speaker` an actor id; `playerActors[]`
  (`scnPlayerActorDef`, 0x100: `actorId` 1, `voicetagId`
  1103967280742240864, `lipsyncAnimSet` +0xD8 id 1) indexes
  `resouresReferences.lipsyncAnimSets[]` (`scnLipsyncAnimSetSRRef`,
  0x20: `asyncRefLipsyncAnimSet` +0x18), here
  `…\q105\scenes\lipsync\en\q105_00_holocall_judy\v.anims` (and
  `judy.anims` for the NPC): the scene names its English sets.
- **Not every V line has a clip** (2026-12-20, `lipsync-host-line` in
  game, then the set read with `tools/archive/rdar.py`) [2.51-tested]: the
  set the guest loaded for q105's V, `0x230be3d426920e87` =
  `base\localization\en-us\lipsync\base\quest\main_quests\part1\q105\scenes\q105_00_holocall_judy\v.anims`
  (`lang_en_voice.archive`), holds 12 clips, the m_/f_ of
  14CAC8407C2B6000, 14CACE50BC2B6000, 17341E3E8F2B6000, 1734364ABC2B6000,
  17343A300E2B600C, and m_17342C0F4B2B6000, f_17342C0F4A2B6018,
  m_17343A300E2B6000; V's screenplay lines 14CAC22F732B6000 and
  14CACA48532B6000 have none (`its clip … is not in its lipsync set`).
- **The lipmap's path** (`0x142f12e00`, 1488657506, 2.51's
  `Localization_LoadLipsyncs`; `0x140356ae4` on 2.50, called once from
  `0x1402c92f4`): `base\localization\` + the language string at the
  localization settings' +0x198 + `.` + `lipmap`, loaded into the
  manager's +0x180/+0x188; the voice-over setting's values are codes such
  as `ru-ru` (vanilla `final.reds`, `/language VoiceOver`). That the
  lipmap's `scenePaths` are the scenes' path hashes (the key the per-actor
  load binary searches, `instance+0xB8`): not traced, [unverified]; an
  English voice does not need it.
- Not seen in a running game: any of it played. What `lipsync-host-line`
  shows first: the set's rig against the puppet's face component's
  (`entAnimatedComponent.rig`; the code refuses a set on another rig),
  then the mouth on screen.

### 13.404 A dialog line the scene system voices is an event queued on its speaker (2026-12-20, the 2.51 exe: `tools/re/xref.py`, Ghidra; not run)

For NPC lines the engine starts (`npcs.md`, "Voices", `kVoiceLine`).
[2.51-offline]

- `gameaudioeventsDialogLine` (0x68, `redEvent`, vtable `0x14475e638`,
  `data` an `audioDialogLineEventData` at +0x40: `stringId`, `context`,
  `expression`, `isPlayer`, `isRewind`, `isHolocall`, `customVoEvent`,
  `seekTime`, `playbackSpeedParameter`) is built in three places: its
  RTTI constructor, `0x142eebc50` (2891796383) and code at `0x142f7bcd2`,
  both in the scene system. `gameaudioeventsStopDialogLine` (0x50,
  vtable `0x14475efc8`) likewise (`0x142eebed0`, `0x142f7c7cb`).
- `0x142eebc50` fills the data (the string id at +0x40, context and
  expression +0x48/+0x49, `isPlayer` +0x50 from the speaker against the
  player, the seek and speed +0x60/+0x64) and, unless its last argument is
  set, **appends the event to the speaker entity's event queue** (entity
  +0xD8, under the spin lock at +0x133, skipped while the entity's status
  +0x156 is 6 or 7: detached): the same queue `Entity.QueueEvent` fills,
  so a `cb func` on the speaker's class with that event hears every line
  the scene system voices on it, a voiceset's bark and a community chat's
  as a story scene's. With the last argument set, the event goes to the
  audio system directly (`0x140a0abc0` on a global's +0x140 +0x230; which
  lines: not traced, the holocall path [unverified]).

### 13.405 Where a scene runs its own quest nodes: scnQuestNode's slot +0x148, the scene node hook (2026-12-20, the 2.51 exe: `tools/re/asm.py`, Ghidra, the RTTI dump, `task engine:check`; q307_01_pickup.scene read with `tools/archive/cr2w.py`; not run)

For Phantom Liberty's point of no return (§13.389), which the quest node
hook never sees (§13.240). All [2.51-offline] but the last point.

- **The function**: `scnQuestNode` (0x78 bytes, `questNode` a
  `Handle<questNodeDefinition>` at +0x48), instance vtable `0x144919028`;
  its slot +0x148 holds `0x142e24ba0` (hash 3646963829, the body: no jump
  stub; 2.50's `0x1402b3ccc`, §13.240), the exe's only pointer to it, no
  direct call. `(scnQuestNode *self, work list *work, a3, a4, u32 a5, a6,
a7, a8, a9) -> void`: nine integer arguments (a4 and the float
  registers unread, nothing past the ninth); it loads `self+0x48` and calls
  that node's vfunc +0x168 untested (`rcx, work, a3, a5, a9, &{self+0x40
u32, 0, 0}`), then walks the work list's entries (0x1F0 bytes, count u32
  at +0xC) the node added, stamping each with `self+0x40`. A checkpoint's
  +0x168 is the signal-stopping nodes' `0x142b7f150` (hash 2256484101).
- **What the hook reads** (`engine/quests.cpp` `SceneNodeDetour`, hooked
  after its first 0x63 bytes, to that call, compare equal): `self`'s RTTI
  class is `scnQuestNode`, the node at +0x48 a
  `questCheckpointNodeDefinition` with `pointOfNoReturn` set (§13.389,
  `ObserveNoReturn`, the phase hook's 30 s repeat rule); the original
  always runs. `task engine:check`: the bytes, the slot, the field, the
  hash.
- **q307's checkpoint in its scene** [2.5-static]: `q307_01_pickup.scene`
  (528 nodes, 10 entry points) node 617 (`ignoreSaveLocks`,
  `pointOfNoReturn`); every path from an entry point to it crosses the
  choices 3474 and 1981 and the journal nodes 1712 and 1714: no test
  starts it short of the quest. `q101_07c_johnny_triggers.scene`'s entry
  `johnny_triggers` reaches a quest node (a world data manager) in one
  step: `story-noreturn-pl` counts the hook's nodes as it plays.
- **Run in game** [unverified]: not yet (`story-noreturn-pl`; the real one:
  the host playing q307 with a guest).

### 13.415 A scene's sections, its fades, a held prop's grip and the watch camera's look, from outside the scene (2026-12-20, the 2.51 exe 3.0.88.65183: `tools/re/asm.py`, `addr.py`, Ghidra, the live RTTI dump; final.reds 2.51; offline, not run)

For `scene-replay.md` §12 (inventory 78). All [2.51-offline].

- **The scene system's listeners.** `scnSceneSystem` (RTTI size 0x10D0,
  vtable 0x144914108) holds at +0x50 a registry: {listener, scene resource
  path} pairs (entries +0x50, u32 capacity +0x58, count +0x5C, 0x10 each),
  its running instances (+0x60, count +0x6C) and {listener, instance}
  pairs (+0x70, count +0x7C), under the spin lock at +0xA0. Vtable +0x268
  (address library 919149358, 0x142de54e0) registers: `(system, path,
listener)`, the lock taken, then 0x142efde80 appends the pair and gives
  the listener to every running instance whose path (+0xB8) is that one
  (0x142ebbc30: into the instance's set +0x10, count +0x20, under its lock
  +0xA0; not when its state +0x78 is 8). Vtable +0x288 (1463425954,
  0x142de5540) takes the pair out (0x142efe060): from each instance's set,
  then from the registry, whose count it lowers by one **even when the
  pair is not there** (its move of the tail then runs `(count − index − 1)
× 0x10` with index = count: over the array): a pair is removed only
  while it is seen in the registry.
- **Delivery.** The instance's update (2380012562, 0x142ebb0b0) takes the
  instance's lock shared and, at +0x4C7 (`mov rbx,[r14+0x10]; mov
eax,[r14+0x20]`), walks its set and calls each listener's vtable slot 1
  with the instance (+0x4E0: `mov rcx,[rbx]; mov rdx,r14; mov rax,[rcx];
call [rax+8]`). The instance starts with the DynArray of its events
  (entries, u32 capacity, u32 size). Its thread is the update's (not
  proven to be the game thread): a listener only copies.
- **An event** is 0x50 bytes, as the game's own listener reads them
  (`questSectionNode_ConditionType`'s, OnEvents 732375914, 0x142eaa870:
  `lea rdx,[rdx+rdx*4]; shl rdx,4` at +0x0D): +0x00 the instance id
  (scene, owner, a byte, hash: the scene field is the resource path
  `CreateSceneInstance`, 171003153, was given), +0x20 the scene's path
  (`cmp r10,[rax+0x20]` at +0x25), +0x28 a version (compared with the
  listener's range), +0x30 the kind (`cmp dword [rax+0x30],0x10` at +0x3A:
  0x10 a section; 1 to 0xD the instance's state outputs, posted by
  0x142de8010; 0xF a labelled event), +0x40 the section's CName, +0x48 0
  entered, 1 left (`movups xmm0,[rax+0x40]` at +0x40, then `cmp dword
[rsp+0x28],1` at +0x6C and `,0` at +0x73). The condition's types
  (`questSceneConditionType`): IsInside 1, IsOutside 2, Entered 3, Exited 4. The game's listener object: vtable 0x144929520, slot 0 a thunk to its
  owner's type (`sub rcx,0x38`), slot 1 OnEvents, slot 2 the destructor's
  thunk; delivery calls slot 1 only.
- **Fades.** `questRenderFxManagerNodeDefinition` (0x58: `type`, a handle,
  +0x48) of type `questSetFadeInOut_NodeType` (0x48: `fadeColor` Color
  +0x38, RGBA bytes; `duration` Float +0x3C; `fadeIn` Bool +0x40), all
  reflected: a quest phase's fade is read as the quest hook runs it.
- **The watch camera's depth of field.** `scneventsCameraParamsEvent`
  (`fovValue` +0x60, `dofIntensity` +0x68, `dofNearBlur` +0x6C,
  `dofNearFocus` +0x70, `dofFarBlur` +0x74, `dofFarFocus` +0x78,
  `cameraOverrideSettings` +0x91: override and reset bits for FOV and DoF)
  is compiled into the scene's tracks (0x142e9eb70 copies the five to a
  track entry at +0x84..+0x94). `gameCameraSystem.GetActiveCameraData`
  (native 0x1423eb4a0) copies 0x90 bytes from the camera system's +0x500
  (`entCameraData`: +0x10 rotation, +0x20 the FOV `GetActiveCameraFOV`
  reads at +0x520; +0x24..+0x8C unreflected floats and a bool). A
  `gameCameraComponent` takes depth of field from animation parameters
  (`animParamdof*`) only; `simple_free_camera.ent` has no animation graph.
  Neither side is reachable without raw offsets of unknown meaning.
- **Letterbox.** No scene event draws bars: the 25 `scnevents*` classes
  that are scene events (`AttachPropTo*`, `Camera*`, `PlayRidCameraAnim`,
  `UIAnimation*`, `VFX*`, …) have none. The game's black bars are its
  UI's against the screen's aspect (`gameuiGameSystemUI.GetBlackBarsSizes`,
  final.reds 2.51:43104) and photo mode's (`gameuiSetBlackBarsEvent`,
  `OnSetBlackBars` :360015): each player's own screen.
- **A held prop's grip.** `IPlacedComponent.GetLocalToWorld`,
  `GetLocalPosition`, `GetLocalOrientation`, `SetLocalTransform(pos,
rot)` are vanilla script natives (final.reds 2.51:19991-20011);
  Codeware reflects `IPlacedComponent.parentTransform`
  (`entITransformBinding`: `entIBinding.bindName`,
  `entHardTransformBinding.slotName`) and `localTransform`.
  `SlotComponent.GetSlotTransform` reads a hand's slot (`RightHand`,
  `LeftHand`). So a guest can set where its copy of an item sits against
  its holder's hand; that the item's root component is what places it
  under the attachment is not proven (the guest checks it the next tick).

### 13.430 The quest trace's journal nodes: each journal kind names its path in a field of its own class (2026-12-21, the RTTI dump (2.50) and the 2.51 exe's class registrations read with tools/re; the 2.51 trace's warning in `own-gig-home`; not run since)

Why `quest trace on` said "journal node layout not found by RTTI: phases
only" on 2.51 (`own-gig-home`, 2026-12-21), and never named a journal
node on 2.50 either: the trace looked for `path` on
`questIJournal_NodeType`, which declares no field.

- **The journal kinds' path** (RTTI dump): `questJournalNodeDefinition`
  (0x58) holds its kind at `type` (+0x48, handle:questIJournal_NodeType);
  the base `questIJournal_NodeType` (0x50) has no property; ten kinds
  declare their own `path` (handle:gameJournalPath): at +0x38
  `questJournalEntry_NodeType`, `questJournalQuestEntry_NodeType`,
  `questJournalChangeMappinPhase_NodeType`, `questJournalContact_NodeType`,
  `questJournalPushPopQuestObjective_NodeType`,
  `questJournalQuestObjectiveCounter_NodeType`,
  `questJournalQuestSetObjectiveOptional_NodeType`,
  `questJournalSetLockQuestObjective_NodeType`,
  `questJournalTrackQuest_NodeType`; at +0x50
  `questJournalBulkUpdate_NodeType`. `gameJournalPath` (0x90): `realPath`
  +0x40 (String), `className` +0x80. [2.5-untested]
- **2.51**: `questJournalEntry_NodeType` registered with size 0x58
  (`0x142cd8150`), `gameJournalPath` with 0x90 (`0x1428097a0`), as the
  dump. The plugin reads each offset from RTTI at the startup checks, so
  a moved field follows. [2.51-offline]
- **Built** (`engine/quests.cpp` `CheckJournalTrace`, `JournalPathOf`):
  each kind's `path` by its own class (or its nearest listed ancestor's);
  a kind not listed names no journal line. Logged at startup when absent
  (a developer's tool: no degradation). To see in game: `quest-trace`
  with a gig, a `quest trace: phase … node N journal …` line.

### 13.434 sq026_07_judys' "inspect" choices: a world object's choice node, given back to a guest as its session ends (2026-12-21: the 2.50 archive's scene read with `tools/archive/cr2w.py`; a partner's log, sweep t3-r27b)

- **The scene** `base\quest\side_quests\sq026\scenes\sq026_07_judys.scene`
  (path hash `0x0203bf5ff892ed90`, category sideQuests): 116 nodes, 8
  `scnChoiceNode`s. Nodes 1219-1222 each hold one option, caption
  `inspect`, choice group `inspect`, mode `attachToGameObject` on
  `#sq026_judys_poster`, `#sq026_judys_diving_gear`, `#sq026_judys_tech`,
  `#sq026_judys_bot` (visualizer `onScreen`), shape preset `small`
  (`activationYawLimit` 360), look-at slot `(Root)`, an interaction map
  pin. No character speaks in them: the hub is an object's, drawn on
  the dialogue board (`UIInteractions.DialogChoiceHubs`) as a talk's
  is. [2.5-static]
- **On a guest** (instance c, 2026-12-21): at every join near the test
  field the story choices pass (§13.252) met the four nodes and closed
  their option while the quests waited; the session's end gave them back,
  and 14 s later a hub stood on the board with V at the field, still
  there 10 s after the test reset's walk-out to the field (the
  same spot). Before the join, at the field, no hub. Which of the four
  was not logged (the reset named no hub then). The game ends such a hub
  on a pick or as V leaves its shape. [unverified]

### 13.435 Wilson's and the melee trainer's default dialogues at H10's mall: what gates each, and a scene's own story beat behind a pause for a quest's fact (2026-12-21: the 2.51 archive's `default_dialogs.questphase` and scenes read with `tools/archive/cr2w.py`, `task re:sectors`; a partner's log, pair-listen-vendor round 30)

- **One subphase each, siblings**: Little China's group (phase node 33,
  path `[7, 33]` under the game's `[46715, 24310]`: the hook's phase hash
  of `[46715, 24310, 7, 33, 2, 14]` is the melee vendor's `0xce32b9a`, of
  `…3, 40` Viktor's `0x889d6bcd`, as logged) sets
  `wat_lch_melee_01_default_on`, `wat_lch_gunsmith_01_default_on`,
  `victor_vector_default_on` and pauses on each being over 0 before its
  vendor's phase (2, 4, 3). Wilson's phase 4 (hash `0xcae2e2b2`): its
  service point's map pin on, then V within 80 m of
  `#loading_conditions_ent_wat_lch_gunsmith_01` (-1450.37 1318.44 119.06);
  inside (phase 11, `0x928d27e1`): spawn `#wilson` (community entry
  `wilson`, phase `q001_give_weapon`, or `q001_attention`/`q101_greet`
  by `q001_spawn_wilson_attention`/`q101_spawn_wilson_attention`), then
  by the journal (`sq_q001_wilson/wilson/meet_wilson` or
  `02_talk_to_wilson` active: their map pins, mappin manager nodes) to a
  hub, then V within 30 m of `#wilson`, not wanted, before his scene
  node 4. Several quests turn him off for a while
  (`wat_lch_gunsmith_01_default_on` = 0: q101's `q101_p2_v_room`,
  `q101_p2_meet_takemura`, `q101_cleanup`, `mq011`, their bugfix phases;
  set back after). The melee vendor's (phase 2 then 14): within 100 m of
  his loading entity (-1430.00 1338.38), his spawn, within 50 m of
  `#wat_lch_melee_01`: his scene node 3. `wilson-counter` (Wilson's
  static marker) stands 8.3 m from Wilson's loading entity and 7.7 m from
  his map pin, 30 m from the melee vendor's loading entity. [2.5-static]
- **On a guest apart there** (instance c's own save, 2026-12-21
  21:09:14-21:10:04, 40 s): the melee vendor's scene node was met and
  refused (a quest's); no node of Wilson's two phases was refused or held
  in the whole session (no line names `0xcae2e2b2` or `0x928d27e1`: a held
  mappin node would have logged its phase's freeze, his scene node its
  refusal). So his dialogue stopped at a gate that runs on a guest as on
  a solo game: his `default_on` off in that save, `#wilson` not spawned,
  or not within 30 m of V. Which one is not read (no fact or journal
  query in that run). Not our freeze. [unverified]
- **The melee trainer's scene** (`wat_lch_melee_01.scene`): its one
  scene-level story write, `mq025_trainer_tease_done`, is the tease of
  mq025's fights: start node 1 → pause 63 (until
  `mq025_fist_fight_quest_start`) → condition 81 (`mq025_trainer_skipped`
  not set) → a distance pause → condition 528 (the tease not done) → the
  tease's section and the write (526). The shop ("What've you got on
  sale?", the vendor panel node 6), "You go in the ring yourself?" and
  his seat run on other branches; his fights' options 3.1, 3.2, 66.0,
  66.1 write mq025's facts. Pause 63 set to never (the option's way,
  §13.249), the tease never plays and the scene writes nothing of the
  story outside those options: mixed (`conversations.py`'s gates: the
  fewest pauses on a quest's fact that leave no scene-level write; none
  of the other 11 a quest's has such pauses). [2.5-static] That a pause
  node in a scene reads its condition from the resource the loader's
  token holds, as an option does, is not read. [inferred]

### 13.436 Three shops a guest could not use apart: Zane's, the Kabuki bar's barman, the Japantown junk shop; what each scene writes, who reads it, and how each is opened (2026-12-21: the 2.51 archive cache's scenes and quest phases read with `tools/archive/cr2w.py`, `conversations.py`; the game's scripts and TweakDB searched for the facts; no game run)

- **What a scene write does on a guest**: the fact goes into the guest's
  own FactsDB, never to the host (no fact travels from a guest). The
  guest's quest phases are frozen while it is in a session (§13.15), and
  with the host's world on every way out loads the guest's own save
  (`progression.md`, "The trip home"), so the write is thrown away there.
  With `host_world = off` (registered, `host world`) the leave saves the
  guest's own world, the write in it, and its frozen quest reads it once
  the freeze ends. [inferred]
- **`wbr_jpn_junk_01`** (Japantown, `Vendors.wbr_jpn_junkshop_01`): its
  one story write, `q105_04c_shop_visited` (node 17, set to 1), runs from
  choice node 5's exit socket, as V leaves his hub. His two options and
  the shop (vendor panel node 7) write nothing. No cached quest, phase or
  scene file reads the fact (`q105_04c_braindance_dealer.scene` writes
  it too), nor do the game's scripts or TweakDB. [2.5-static]
- **`cct_dtn_cloth_01`** (Zane, `Vendors.cct_dtn_cloth_01`): two writes.
  `mq030_zane_met` (node 43, an increment) runs from hub 6's exit socket
  (the hub of a V whose mq030 has not made him grateful). mq030's phase
  43 (it sets `cct_dtn_cloth_01_default_on` itself) waits on it at pause
  12, then on V leaving Jinguji, then sets `mq030_active` and moves the
  quest on: meeting Zane advances mq030. mq030's community scene
  `mq030_02_jinguji_community` waits on it too, and mq303 (Phantom
  Liberty) reads it in two condition nodes. `mq030_zane_discount` (node 163) runs through start 4, section 68, condition 19
  (`mq030_zane_grateful` set by mq030's end) and condition 162 (no
  discount yet), then event node 160 sends the MarketSystem
  `SetVendorPriceMultiplierRequest` (0.7) for his shop. Only node 162
  reads that fact. His options (6.x, 22.x: the shop, the wardrobe, small
  talk) write nothing. [2.5-static]
- **`wat_kab_foodshop_02`** (Lizzie's bar barman, `Vendors.wat_kab_foodshop_02`,
  q004's search for Evelyn): scene-level writes are the map pin node 249
  (entry `Start 1` → section 47 → condition 248, the bartender pin of
  `q004_braindance/evelyn/find_evelyn` active → the barstool pin) and
  `q004_judy_prop_setup_done` (node 436, behind Judy spawned, `q004_start`
  and `q004_done`). "[Sit] Hey." (3.0, the only way into his hub and the
  shop's option 21.3) writes `q004_start` = 0 (node 495), sets and clears
  `q004_barman_question_available` (126, 128: behind q004's finale
  objective `exit_judy_workshop` succeeded and the nightclub trigger),
  and moves the pin to the bartender (246, behind condition 244, the
  barstool pin active). q004's nightclub phase sets `q004_start`, and
  only this scene reads it (pauses 202, 391, 392); only this scene reads
  the two other facts. "Looking for Evelyn." (21.0,
  `q004_meet_evelyn_scene`), "Know Evelyn well?" (21.1, its way in) and
  the bribe (76.0, a reward) are q004's. [2.5-static]
- **Opened** (`conversations.py` `OPENED`): the three are mixed.
  Zane's and the junk shop's fact writes, and the bar's four, are muted
  on a guest (`kMute`: the fact node's `type` set to a
  `questSetVar_NodeType` of ours writing `tandem_guest_unwritten`; the
  node runs, the scene goes on). The bar's conditions 244 and 248 are
  closed (`kGate`: never true; no false branch is wired, so the pin
  nodes never run). Its 21.0, 21.1 and 76.0 stay closed. Nothing else
  changes in the other 58 scenes. Facts read only by their own scene
  could have been let through, but the cache lacks 363 of the index's
  quest, phase and scene files (`q004.quest`, `q105_main.quest`,
  `mq030.quest`, two of Lizzie's club scenes among them), so that is not
  proven: muted instead. With no write, Zane's discount is sent again at
  each visit by a grateful V (the price event alone): it sets the price,
  never multiplies it (`MarketSystem.OnSetPriceModifierRequest` calls
  `Vendor.SetPriceMultiplier`, which assigns the persistent
  `m_priceMultiplier`; the game's 2.51 scripts), so a visit again gives
  0.7 again, nothing stacks. [2.5-static] That
  a scene's fact node reads its `type` from the resource the loader's
  token holds when it runs, as an option's condition is read, is not
  read in game (`pair-vendors-apart` checks it: `tandem_guest_unwritten`
  1 after the barman's "[Sit] Hey.", the facts as before). [inferred]
- **The two shops still refused** (a quest's): Wilson's
  (`wat_lch_gunsmith_01`) is sq_q001_wilson's own flow: a V that has not
  met him gets the meeting's journal entries (`meet_wilson`, `desc`, the
  service point, quest tracking) on the false branch of condition 169
  (`wilson_met`); his shooting range's start (entry 568) writes
  `03_enter_range` and `q001_wilson_shooting_range`; his shop's option
  (177.0) passes a journal condition (365) to the `sq_q001_wilson` entry
  (363), and 42.0, 145.x and 255.x are the q001/q101 tutorial's. The
  journal writes cannot be muted as a fact is, and keeping a met V's path
  would take a condition forced true (169, 352), which our closings do
  not do. The Kabuki netrunner (`wat_kab_netrunner_01`, Yoko, Phantom
  Liberty) is q305's: from her three entry points, q305's journal
  entries, its codex (`codex_yoko`), an item given or taken and q305's
  facts, before her hubs. Both stay refused; beside either, a guest's V
  is told so once per visit (`Vendor-StoryHeld`, `progression.md`,
  Vendors). [2.5-static]

### 13.438 A latent quest node's finish reads its instance unchecked: a held wake given back after the engine's own crashed a guest (2026-12-22: the crash's minidump and the 2.51 exe 3.0.88.65183 read with capstone, offline; not run)

Guest c of the sweep on 2bfae258 crashed as its session ended
(`story-dial-guest`, 00:08:30.85): ACCESS_VIOLATION reading 0x28 at
`0x142d30f3c`, thread 388, the game thread. Its log's last lines are the
freeze's end (`SetQuestFreeze(false)`): conversations and story choices
given back, then the held signals' replay. [2.51-offline]

- **Where**: our `Replay` → the root's `ExecutePath` → `ExecuteNode`
  (`0x142c75160`, 3227858325) → our `Detour` (`t_replaying`) → the
  original → the node's vfunc +0x158. The context (0x323cdac0) is
  `Replay`'s own on the stack; its +0x330 points to itself, its phase
  stack (+0xF8) 10 deep. The other tandem frames the trace names
  (`ObserveSceneNode`, `ReadFade`, `FlagsNoReturn`) are stale stack
  slots. [2.51-offline]
- **The node**: `questSpawnManagerNodeDefinition` (vtable `0x1448c9320`,
  named by its type's registration; +0x158 is `0x142bd1780`). On socket
  `Nothing` (CName 0x41d0639ac24cbb6a) with the context's state not 6 it
  finishes: `0x142b7f060` → the context's +0x110 vfunc +0x68
  (`0x142d30ef0`) looks the node's instance up by node id (node +0x40, 2
  here) in the top phase (`0x142c74790`, 607920519: a map at +0x98,
  buckets +0xA4, entries +0xA8 of stride +0xB4, null when none), reads its
  +0x28 unchecked, then removes it (`0x142c74580`); then fires `Out`. Any
  other socket makes the instance if there is none (`0x142b7efb0`).
  [2.51-offline]
- **The class**: of the functions that call `0x142b7f060`, those in vtables
  named by their types' registrations are latent nodes' (each finish
  through it): the spawn, game, scene, world data, character, UI and
  behaviour managers, vehicle, rotate-to, clear forced behaviours, pause
  condition, minigame state listener, deletion marker, audio focus and
  misc AI command nodes. Their inputs (+0x158) read: all but the spawn
  manager's look the instance up first (the context's +0x80) and finish
  only with one; only the spawn manager's compares its socket with a
  `Nothing` static (52 such statics, one per translation unit, searched)
  and finishes without looking. [2.51-offline]
- **Likely order** (not seen): the engine wakes a waiting node again and
  again (one wake held, `g_heldKeys`); once `g_active` flips off, its next
  wake runs first and finishes the node; the held wake given back then
  finds no instance. Between the flip and the replay the conversations'
  and story choices' give-backs run (#960, #966), which widens that
  window; gig and activity give-backs and the retried conversations
  (#968) replay through the same `GiveBack`. [2.51-offline]
- **Built** (`engine/quests.cpp` `NodeInstanceOf`, `GivenBackHere`; core
  `story::GiveBackStill`): a held signal keeps its node's instance as it
  was held (the context's top phase, the lookup above); given back, its
  node, as the run reaches it, runs only on that same instance (none
  included), else it is counted as run since. A spawn manager's `Nothing`
  never runs without an instance, whatever was read as held (the top
  phase read as held is assumed the node's own; a debug line counts the
  held signals read on an instance, on none, unread, to see it). Not read either time: given
  back as before and the freeze turned off. The lookup is checked at load
  with the freeze's other functions. To see in game: `story-dial-guest`
  and the guests' session ends, the log's `held signal(s) not given back:
their node ran since`. [2.51-offline]

### 13.445 The vendors' service point pins in `default_dialogs.questphase`: all 43 journal nodes, some between a vendor's gate and his conversation; held on a frozen guest, the Japantown junk shop never started (2026-12-22: the 2.51 archive cache's `default_dialogs.questphase` read with `tools/archive/cr2w.py`, `conversations.py`; pair-vendors-apart 123549's log; no game run)

- **What they are**: the file's 43 `questJournalNodeDefinition`s each hold
  a `questJournalEntry_NodeType` on its `Active` socket naming a
  `gameJournalPointOfInterestMappin` under
  `points_of_interest/service_points/` (a named vendor's shop icon:
  `wbr_jpn_junk_01`, `cct_dtn_cloth_01`, `wat_kab_foodshop_02`…). None is
  a contact's or a quest's entry (§13.245's count named those among its
  journal nodes: they are the file's 14 journal conditions' paths).
  [2.5-static]
- **Where they stand**: mostly in a vendor's outer phase, once, before his
  loading entity's distance gate (the barman's node 12 before pause 14,
  80 m; the melee trainer's 8 before pause 17, 100 m; Zane's 6 before
  pause 4, 80 m, run as phase 25 starts): a save past it has its phase
  waiting at the gate already. Some run at each visit, inside the
  subphase the gate opens, just before the scene: the Japantown junk
  shop's (phase 9: input → journal 6 → scene 3 `wbr_jpn_junk_01_start`)
  and Christine Markov's (`wbr_jpn_tech_01`: phase 9, journal 9, then
  12 m of her, scene 2), read by hand; a walk back from each scene up to
  its loading gate also meets one for the other Japantown junk shop
  (`wbr_jpn_junk_02`, 9), Fingers (`wbr_jpn_ripdoc_02`, 22) and El
  Coyote's barman (`hey_rey_foodshop_01`, 9), not read by hand.
  [2.5-static]
- **Held, the junk shop never started**: the freeze held its side
  characters' journal nodes as the story's (§13.245, Built), so on a
  frozen guest node 6 refused its signal and scene 3 was never reached:
  pair-vendors-apart 123549, nothing for `wbr_jpn_junk_01` within 40 s
  beside him, while the barman (his journal behind him in the save)
  started. Zane's would have waited the same way on a save that had not
  run his phase 25. [inferred]
- **Built** (`story::CharacterJournal`, `quests.cpp` `CharacterNodeOf`):
  a journal node of the side characters' phase naming a
  `points_of_interest/service_points/` path is Plain and runs on a frozen
  guest, as `conversations.py` already counts it (no story write); any
  other path, or none read, is held. The guest's journal mirror puts back
  at the leave an entry it touched; one it did not and new since the join
  is the guest's own game's, kept (`Story.reds` `CheckBaseline`). Without
  the journal's layout every one is held (`vendor pins`). [unverified]

### 13.496 How many of V's lines have a lipsync clip (2026-12-24, 2.51's archives read with `tools/archive`: every scene, the English lipmap and sets; not run)

[2.51-offline]. A line counts once (by its locstring id), when a player
actor speaks it in a scene outside `…\scenes\versions\` (kept for old
saves) and the English voice-over maps (`voiceovermap*.json`, base and
ep1) hold a recording of it; its set is the one `en-us.lipmap` gives for
the scene and the speaker's voicetag.

- **19,216 voiced lines of V's: 5,051 have a clip** (2,593 both voices',
  2,073 `f_` only, 385 `m_` only), **14,165 none**: 7,817 in scenes the
  lipmap has no set of V's for, 6,290 not in their set, 58 in a set no
  archive holds. With a clip, by path: main quests 1,422 of 6,180, side
  and minor 1,018 of 5,751, ep1 1,941 of 5,131. V is in first person
  there: a clip exists where V is seen [inferred].
- The set a scene names itself (`…\lipsync\en\<scene>\v.anims`,
  `lipsyncAnimSets`, §13.184's second choice) is in no archive, for any of
  the unmapped scenes: no lipmap entry, no clip.
- V's voicetag is 1103967280742240864 in nearly every scene (names
  `Player`, `V`, `v`); 1851716938809483264 (`V`, `V_Posessed`) and
  1103967280742240508 (`Player`) in a few. `en-us.lipmap` lists 489 sets of
  the first; the first of them has 28 clips, the longest 8.1 s.
- **A thought is marked**: the scene's `scnDialogLineEvent` has
  `visualStyle` `innerDialog` or `voParams.voExpression`
  `Vo_Expression_InnerDialog` for about 1,880 of the 21,000 events that say
  a voiced line of V's; the rest are spoken, on the phone (259), in
  cyberspace, or barks.
- Other voice languages: their packs were not on the machine read; their
  lipmaps not counted. No lipmap lies in the text archives.
