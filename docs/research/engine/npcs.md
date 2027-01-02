# NPCs: identity, proxies, attitudes, animation state

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

### 13.7 Naming NPCs across games (2026-11-18)

`tools/game.sh cmd npcs [range]` (`GameObject.GetNPCsAroundObject`, the
targeting system's search) on two loads of the same save:

- Crowd members (`Character.HomelessMan`, community spawns) have
  **dynamic** ids, small sequential numbers (10002155, 10002156, 10002957)
  that come back on the next load **for other NPCs**: the same id named an
  NPC with appearance `…_ma_18` at (-903.1, 1895.0) the first time and one
  with `…_ma_11` at (-906.4, 1894.6) the second. Spawn spots repeat (the
  same position under another id), appearances are random. Never match
  dynamic NPCs across games by id or by "nearest of the same record": the
  host announces them (record, appearance, transform, a session id) and
  guests spawn proxies, with their own community spawning off. [2.5-verified]
- Encounter spawns are different: a Tyger Claws group nearby (six NPCs,
  dynamic ids 9002400–9002405, plus a municipal worker) came back on the
  second load with **the same ids, records, appearances and positions**.
  So an encounter's members are deterministic per spawner while crowds are
  random. Still not a safe match across games (spawn order follows each
  player's approach and streaming): the host-announces rule stands, but an
  encounter member's (spawner id, record) is a useful cross-check. No placed
  (static-id) NPC was in range: to measure where a quest NPC stands (Judy,
  a vendor). [2.5-verified]
- In one loaded world a community's people come back under the ids they
  had: at (-212, 352) left 1.9 km and entered again 90 s later, 37 of 40
  ids of the range 9009737 to 9009783 the same, each of the same attitude
  group; three others new, near in number (`ledger-group`, 2026-12-25).
  That an id is the same post, record and look is not logged there.
  [2.51-tested]

### 13.9 A guest's own NPCs off (2026-11-18)

- `GameInstance.GetCommunitySystem(game).ChangeDensityModifier(0.0)` stops
  the ambient crowd from spawning more; `ResetDensityModifier()` brings it
  back. NPCs already there stay. [2.5-verified]
- `gamePuppet.HideIrreversibly()` (vanilla uses it for disposed puppets)
  hides an NPC for good; with `TandemProxies.Pacify` first it neither acts
  nor shows. Our dynamic-entity-system spawns (puppets, proxies) are told
  apart with `DynamicEntitySystem.IsManaged(id)`. [2.5-verified]
- Deleting NPC proxies (`DynamicEntitySystem.DeleteEntity`) after
  `UnregisterPuppet` is safe: 13 at once, no freeze (unlike car copies that
  had an occupant, §13.6). [2.5-verified]

### 13.17 Attitude groups and a puppet's record traits (2026-11-18, scripts, then one run)

Read from the 2.50 scripts (`final.reds` line numbers) and the RTTI dump;
none of it run in game yet.

- **Groups are TweakDB records, relations are not part of them.**
  `AttitudeGroup_Record` (final.reds 174676) has `name` (CName, what
  `AttitudeAgent.GetAttitudeGroup` returns), `defaultAttitude`,
  `attitudeToSelf` (strings), `parent`, `isState`. Relations are separate
  `Attitude_Record`s (515340: `group1`, `group2`, `value`). V's group is
  `Attitudes.Group_Player`, name `player` (116087). A record copied with
  TweakXL (`Attitudes.Group_TandemPlayer1 : Attitudes.Group_Player`) gets
  the group's own fields only, none of its relations; whether the engine
  falls back to `parent`'s relations is unknown (not tried: a parent might
  also share hostility). [2.5-untested]
- **Relations at runtime**: `GameInstance.GetAttitudeSystem(game)`
  (14160) → `AttitudeSystem.GetAttitudeRelation(a, b)` /
  `SetAttitudeRelation(a, b, attitude)` by group name, with `Persistent`
  variants that are saved (174691–174704; RTTI `gameCAttitudeManager`).
  Quests and prevention change V's group relations with the persistent
  setter (141857–141868, police and gangs towards V's current group); a
  security system breached by someone turns its group hostile to the
  intruder's group (114508–114537). [2.5-untested]
- **A group added by TweakXL is accepted**: `SetAttitudeGroup(n"tandem_player_1")`
  reads back as `tandem_player_1` (scenario `puppet-attitude`, first run).
  But 10 s later `GetAttitudeRelation(n"civilian", n"tandem_player_1")`
  was friendly (0) while `civilian` to `player` was neutral (1): the
  relation copy had not taken, or not run, and civilians saw the puppet as
  friendly where they see V as neutral. A fresh group's relations with no
  copy read friendly. [2.5-verified] Second run: every copy logged
  `tandem_player_1 / civilian (puppet put in): V's 1/1, read back 0/0 (not
taken)`, and no NPC was within 60 m of V when the command ran (the
  scenario failed on `0 NPCs`). [2.5-verified]
- **Why the copy never shows: the setter and the getter use different
  tables** (Ghidra on the 2.50 exe, `tools/re/decompile`, 2026-11-18):
  - `GetAttitudeRelation` (native 0x140fcc234 → 0x14026981c) looks both
    names up in the manager's group table (manager +0x48; a name not
    found gives neutral, 1), then in an override map at +0xC8 keyed by a
    symmetric hash of the two names (0x14026a3f8), else the base relation
    from a packed 2-bit triangular matrix (0x14026a438): relations are
    **symmetric**. `tandem_player_1` is in the table (it read 0, not the
    unknown-name 1): TweakXL's groups exist before the world loads.
  - `SetAttitudeRelation` (native 0x140ca8650 → 0x140ca8730) **does not
    write either**: it walks the registered attitude agents (manager
    +0x158), matches each agent's group name (its PS's current group,
    else `baseAttitudeGroup` at +0xC8 of the agent), and for every agent
    of the first group and every agent of the second sets a per-agent-pair
    attitude both ways (0x14048b73c → 0x14048ac70, map at manager +0x190)
    and sends them an event. Agents that join either group later get
    nothing, and the group table is untouched. tandem copied while no
    agent was in `tandem_player_1` yet (before `SetAttitudeGroup`), so it
    did nothing.
  - `SetAttitudeGroupRelationPersistent` (native 0x14141b41c →
    0x14141b4fc) is the one that writes the group override map at +0xC8
    (for two names in the table), then updates agents. It is what quests
    use, and it is saved with the game.
    Read from the decompiled code, not run. [2.5-untested]
- **A per-agent attitude is set both ways** (Ghidra on the 2.50 exe,
  `tools/re/decompile`, 2026-12-06): `AttitudeAgent.SetAttitudeTowards`
  (native 0x142b4a948) calls the attitude manager (agent +0xB8) at vtable
  slot +0x228 (0x14048b73c, `gameCAttitudeManager` vtable 0x143136860):
  for two different agents it writes the per-pair map at manager +0x190
  as map[a][b] and map[b][a] (0x14048ac70), then sends each agent its
  change event. `GetAttitudeTowards` (0x1401993c4 → slot +0x230,
  0x1402694dc) reads that map first, else the group relation. So one call
  on a proxy's agent towards our V also sets our V's towards the proxy.
  Read from the decompiled code, not run. [2.5-untested]
- **Vanilla never sets V's side back by script** (2.51 scripts,
  2026-12-21): a hit reaction (`TryChangingAttitudeToHostile(ownerPuppet,
instigator)`, `final-2.51.reds:150967`, its group set `:154907`; a
  device-controlled V, `ChangeAttitudeToHostile`, `:150972`) and a
  behaviour's provoke (`:154932`, `:461856`) each make one call from the
  NPC's side; no script calls the reverse. V
  ends hostile back only through the per-pair setter above. Whether it
  does (the two readings of a pair after one call) is said by each shot at
  a puppet aimed to miss (`TandemShots.MissLine`: its attitude to the
  puppet, the puppet's to it). [2.5-untested]
- Since then: a puppet is put in its group first, then gets
  `SetAttitudeRelation` from it to every group seen (reaching the agents
  around), and every 2 s each NPC within 60 m of V or a puppet gets its
  and V's attitudes on the puppet's agent (`AttitudeAgent.SetAttitudeTowards`,
  which reads back: §13.11). The persistent setter would give the real
  group copy (every NPC of the group, now and later) but writes the host's
  save; not used. [2.5-untested]
- **Relations declared as records (2026-11-22, written, not run).**
  `Attitude_Record.Group1()` / `Group2()` return `AttitudeGroup_Record`s
  (flats `group1`, `group2`: foreign keys), `Value()` a String
  (final.reds 515340). No dump of the game's TweakDB is in the repository
  or the caches, so the player's records are read from the running game:
  TweakXL 1.12.2's script API (`red4ext/plugins/TweakXL/Scripts/TweakXL.Global.reds`:
  `TweakDBInterface.GetRecords(type: CName)`, `TweakDBManager.CloneRecord`,
  `SetFlat`, `UpdateRecord`, class `ScriptableTweak` with `OnApply`)
  clones each one that names `Attitudes.Group_Player` for our groups
  (`scripts/tandem/AttitudeTweak.reds`). Unknown, each settled by one
  start's `attitudes: declared relations …` line: the type name
  `GetRecords` wants (`Attitude`, `Attitude_Record` and
  `gamedataAttitude_Record` are tried: `R Attitude records read` is 0 if
  none is right); whether the packed matrix is built from every `Attitude`
  record in TweakDB when the attitude manager starts, TweakXL's included
  (`took`), or from a list baked before (`did NOT take`: the records
  exist, `C cloned` > 0, and the table still reads friendly). [2.5-untested]
- **Why one group per V**: vanilla turns an NPC hostile to its target's
  whole group, `AttitudeAgent.SetAttitudeTowardsAgentGroup(target, owner,
hostile)` (`TryChangingAttitudeToHostile` 169933, companions 152568);
  `GameObject.ChangeAttitudeToHostile` is per agent (11816).
  `GameObject.GetAttitudeBetween` asks the first object's agent
  (`GetAttitudeTowards`, 11750). [2.5-untested]
- **A record's group**: `Character_Record.baseAttitudeGroup` (CName,
  19232); Panam's is `panam`. Her 2.02 record (moddocs,
  `changing-npcs-tweak-edit-redmod.md`): base
  `aldecaldos_grunt2_sniper2_sor22_wa_elite`, tag `Invulnerable`,
  `voiceTag` `panam`, `statModifiers` = burning immunity,
  `statModifierGroups` += VeryHighHealth, PanamSniperDamage,
  FollowerDamageAgainstBosses, a Grad sniper as primary equipment, a
  bounty draw table, `skipDisplayArchetype`. Her faction (`affiliation`,
  from the Aldecaldos base) gives the body and its items the faction's
  anim wrappers (24607, 126116) and is the scan's faction line (129227).
  [2.5-untested]
- **Companions**: `ScriptedPuppet.IsPlayerCompanion` needs the AI role
  `Follower` and the player as `FriendlyTarget` (160150), which quests
  give, not the record: a puppet is no companion, so
  `SenseComponent.ShouldIgnoreIfPlayerCompanion` (156168) does not make
  NPCs ignore it. [2.5-untested]
- **NPC UI**: `hideUIElements` is read as a character flat
  (`GetBoolFromCharacterTweak("hideUIElements")`): no sense mappin (the
  detection indicator) is created (155737) and no object marker drawn
  (406516, 406724). The stealth mappin's `HideUIDetection()` (398508,
  native) hides the detection meter; `Character_Record.hideUIDetection`
  exists (19260), presumably its source. [2.5-untested]
- Left on the puppet for now: Panam's primary equipment (an NPC brain
  entering combat could draw her Grad), her bounty draw table (a scan may
  show her bounty; a null foreign key's `.tweak` syntax is unchecked),
  `VeryHighHealth` (wanted: our game must not kill a remote V).

### 13.21 An NPC's animation state, for a brain-off proxy (2026-11-18, scripts only)

What tandem's NPC animation sync (`scripts/tandem/NpcAnims.reds`) relies
on. Read in `final.reds` (2.50) and Codeware's scripts; none of it run yet:
all [2.5-untested].

- **The states an NPC's graph reads** live in `NPCStatesComponent`
  (`final.reds:167844`) as the native replicated integers (§3.1 of
  coop-npcs-combat.md) and in the `PuppetState` blackboard, read with
  `ScriptedPuppet.GetHighLevelStateFromBlackboard`,
  `GetUpperBodyStateFromBlackboard`, `GetStanceStateFromBlackboard`
  (`:20698-20722`). Applying one (`ChangeHighLevelState` `:168077`,
  `UpdateHighLevelState` `:168168`, `UpdateUpperBodyState` `:168454`,
  `UpdateStanceState` `:168839`) is: an `AnimFeature_NPCState {state}`
  under the component's private feature names
  (`m_highLevelAnimFeatureName`, `m_upperBodyAnimFeatureName`,
  `m_stanceAnimFeatureName`), anim wrappers by state
  (`GetAnimWrapperNameBasedOnHighLevelState` `:167984`:
  `alertedLocomotion`, `combatLocomotion`, `stealthLocomotion`; by stance
  `:167998`: `inCrouch`, `inCover`, `inSwim`, `inVehicle`), the blackboard,
  and `AnimationSystem.EnterCombatMode/ExitCombatMode`
  (`HandleCombatStateAnimHint` `:168190`). The upper body's graph value is
  its own numbering (`GetUpperBodyStateForAnimGraph` `:168491`: Aim 1 …
  Shoot 9). The public path (`NPCPuppet.ChangeHighLevelState` `:126331`)
  goes through the AI signal table, and its high-level change also plays
  combat VO, changes senses presets and queues a
  `gameHighLevelStateDataEvent` **on the local player** (`:168088`): a
  proxy must not take that path. An `@addMethod(NPCStatesComponent)`
  reaches the private names and helpers.
- **The states' entry points** (2026-11-22; lines of
  `~/.cache/tandem/ref/gamescripts/game/final.reds`, the 2.50 dump of
  `tools/scripts-decompile.sh`). The three natives
  `AINetStateComponent.SetReplicatedHighLevelState`, `…UpperBodyState`,
  `…StanceState` (153534–153542) have one script caller each
  (`SetCurrent…State`, 153645–153690), called only by the private
  `NPCStatesComponent.ChangeHighLevelState` (153825),
  `ChangeUpperBodyState` (153858) and `ChangeStanceState` (153866), which
  also fill the blackboard (`Update…State`). Those run from
  `OnNPCStateChangeSignalReceived` (153795; `OnDead` 154125 calls the
  upper body's itself), reached from
  `ScriptedPuppet.OnSignalNPCStateChangeSignal` (23478). Every script
  that changes a state raises that signal (`NPCStateChangeSignal`, 10
  makers): the statics `NPCPuppet.ChangeHighLevelState` (107579; 31
  callers: status effects, reactions, death and defeat, the security
  system, quests' AI commands), `ChangeUpperBodyState` (107600; 3),
  `ChangeStanceState` (107621; 2), and the AI actions'
  `ChangeNPCState` / `ResetNPCState` (300361, 300400: a tweak action
  phase's states, most aim, shoot, reload, crouch and cover changes).
  Past them in scripts: `OnGameAttach` writes the blackboard from the
  replicated values (153635: the state an NPC spawns with, set by no
  script), and tandem's own `TandemFollow` on a proxy. Whether native
  code calls the three natives itself (a spawn's initial state, a mount)
  cannot be read from scripts: tandem's 2 s poll logs it
  (`poll caught a change the events missed`). The signal table holds one
  payload per signal: two changes raised before the handler runs keep
  the last one's. [2.5-untested] Seen in game (pair-glass, 2026-12-07,
  game log): a crowd car's driver near the partner, attached again by the
  population pool every 0.5–0.8 s (`NPCPuppet.OnGameAttached` each time),
  read Stand on the blackboard after each attach and Vehicle a moment
  later by `ChangeStanceState`: the attach's own write is a change no
  state event tells, so tandem reads a shared NPC again as it attaches
  (`attach`, `NpcAnims.reds`). [2.5-verified] the log
- **Other events of what the poll read** (same dump). The right hand:
  `NPCPuppet.OnItemAddedToSlot(ItemAddedToSlot)` (107242) and
  `OnItemRemovedFromSlot(ItemRemovedFromSlot)` (107340), `GetSlotID()`
  on both. A workspot: `ScriptedPuppet.OnWorkspotStartedEvent` (22803)
  and `OnWorkspotFinishedEvent` (22816); `PlayerPuppet` overrides both
  without calling them (49175). The top threat: none. The tracker's
  events (`NewThreat`, `HostileThreatDetected`, `EnemyThreatDetected`,
  `ThreatRemoved`, 182729–183323; handled by `TargetTrackingExtension`
  151104–151263 and `AIHumanComponent` 111881–111893) say an entity
  entered or left the threat list, not that the top one changed.
  [2.5-untested]
- **Shots**: every NPC (and turret) shot is `AIWeapon.Fire` (static,
  `:173136`; callers `:155212`, `:171583`); `OnStopShooting` plays
  `gamedataFxAction.ExitShoot` (`:173113`). A guest plays a shot with
  `WeaponObject.TriggerWeaponEffects(weapon, Shoot)` as for players
  ([2.5-verified] on player puppets, §Weapons in ../../architecture/players.md).
- **Target**: `TargetTrackerComponent.GetTopHostileThreat(onlyVisible, out
TrackedLocation) -> Bool` (`:156469`), `TrackedLocation.entity`.
  An NPC turns its head and chest with a `LookAtAddEvent` (`:172727`;
  `SetEntityTarget(entity, n"pla_default_tgt", offset)`, `bodyPart
n"Eyes"`, extra parts Head/Chest, as `ReactionComponent` does at
  `:147434`), removed with `LookAtRemoveEvent.QueueRemoveLookatEvent`
  (`:174614`). No AI needed: it is an animation request.
- **Workspots**: `WorkspotGameSystem` (`:53211`): `IsActorInWorkspot`,
  `PlayNpcInWorkspot(npc, master, referenceEntity, actorDataCompName, opt
syncSlotName, opt slideTime)` (`:53330`; vanilla plays it on a dead or
  unconscious body for body disposal, `:92662`, `:210081`: no brain
  needed), `SendJumpCommandEnt(actor, entryId, instant)`,
  `SendJumpToAnimEnt`, `SendSlowExitSignal`, `StopNpcInWorkspot`.
  `ExtendedWorkspotInfo` (`:319157`) has only flags. Codeware adds
  `WorkspotGameSystem.GetWorkspotInstance(actorID) ->
workWorkspotInstance {resource, animName, idleAnim, entryId}`
  (`scripts/World/WorkspotSystem.reds`), which finds no instance on 2.50
  (§13.134); tandem reads the game's map itself
  (`TandemActivity.Workspot`). In scripts, `CResource.path`,
  `ResRef.resource` with `ResourceAsyncRef.GetHash` give a resource's
  depot path hash, the same in every copy of the game. `WorkspotStartedEvent.nodeId: GlobalNodeID`
  (`:250074`) names the workspot's world node, unused so far.
- **A workspot to play from**: `WorkspotResourceComponent` (`:105125`, an
  `IPlacedComponent`; Codeware exposes `workspotResource: ResourceAsyncRef`).
  Codeware's `Entity.AddComponent` only appends to the components array, so
  it must run before the entity initializes. Added in the `Entity/Assemble`
  callback (targets: the tag `Tandem.Proxy`, then each proxy's record) it
  never reached a proxy: 79 and 188 "has no workspot component" at
  kabuki-market, 84 NPCs in workspots and none shown in one on the guest
  (2026-11-23) [2.5-verified]. tandem now adds it to the template the
  entity is built from, in `Entity/Extract` by record
  (`EntityBuilderTemplateWrapper.AddComponent`, `TandemNpcAnims.WatchRecord`):
  0 missing then, 264 entered. Its local transform is in the entity's
  frame, not the world's: the body's world position given as local played
  the workspot 2.3 km away (the offset as long as the world position,
  rotated about the entity); tandem gives it the entity's origin.
  [2.5-verified]
  Redscript
  cannot build a `ResourceAsyncRef` from a hash: the plugin writes it
  (`TandemNative.SetResourcePath`, by RTTI property name and type
  `ResourceAsyncReference`). To check in game: that the component added at
  assembly is initialized, that an unparented placed component's local
  transform is its world transform, that `PlayNpcInWorkspot` takes the
  proxy as its own master and reference entity, and that the movement
  controller (kept still meanwhile) does not fight the workspot.

### 13.134 Which workspot an actor plays: the game's instance map (2026-11-21, decompiled 2.50 exe, one run)

- `gameWorkspotGameSystem.IsActorInWorkspot` (native `0x1409ef4ac`) takes
  the `workWorkspotSystem` (runtime system 31: game instance `+0x40` →
  `+0x78` → `+0x1f0`), its shared spin lock at `+0x50`, and looks the
  actor's EntityID hash up with `0x1405dbbec` (address-library hash
  `2234523611`, `(system, uint64 entity) -> workWorkspotInstance*`; inlined
  in 2.51, §13.271): a
  `HashMap<uint64, instance*>` at `+0x70` whose hashed key is the low 32
  bits of the EntityID (`0x14022c920`: bucket `(uint32)key % capacity`,
  node key compared whole). True when the instance's `+0x60`, `+0x30` and
  `+0x90` are set (`0x140228508`). [2.5-verified]
- Codeware 1.21.5's `GetWorkspotInstance` reads the same map through
  RED4ext's `HashMap::Get`, which hashes a `uint64` key with FNV-1a: it
  never finds the instance. In game: 48 NPCs in workspots at
  kabuki-market, `IsActorInWorkspot` true, "no instance" for every one
  (npcs-anims-host, 2026-11-21). [2.5-verified]
- `workWorkspotInstance` (0x2E0 bytes) holds handles at `+0x60`
  (`workWorkspotTree`), `+0x70` (`workWorkspotResource`), `+0x80`, `+0x90`
  (its destructor releases those four), and, per Codeware, `animName`
  `+0x110`, `idleAnim` `+0x118`, `entryId` `+0x120`. `CResource.path` (the
  depot path hash) is at `+0x30`. Whether a community or crowd workspot's
  instance holds its resource is not yet seen (`npc seek: its workspot:`
  says). [2.5-untested]

### 13.154 Two crashes of a guest riding with the host, and the senses' meter on an NPC body (2026-11-22, game 2.50, two instances, exe read)

With spawns working from a seat (§13.141) a riding guest's game went down
within 20 s of every ride, five rides in five, at one of two places.

- **Mounting an NPC while our own V is mounted** (`MountingFacility.Mount`,
  instant, an NPC proxy into a proxy vehicle: a driver of the other game's
  traffic): `0xC0000005` at `+0x2AE4A10` on a job thread, 0.2 to 0.3 s
  after the mount, five times; never in the ten mounts of the night before
  made while V was on foot, never with the mounts switched off (one ride
  of 150 s). The stack: `0x1401F8210`, `0x14082355C` (a list of handlers
  run), `0x142C46940`, `0x142AE4A04`. `0x142C46940` is a virtual in a
  vtable at `0x143774898`, between `gameActionEquipItemState`'s and
  `gameActionRotateToObjectState`'s (not an RTTI class): its base
  (`0x1408AAD70`) stores the entity id of a weak object handle, null or
  not, and it then asks `0x142AE4A04` whether that object is the local
  player's, which dereferences it (`object + 0xC0`). Which action it is
  and why its object is null were not found then. A wait of 1 s after the
  body came, and the controller not held, changed nothing. **The action**
  (2026-11-23, exe read): **SlideToSimple** (factory type 13,
  `gameCActionsFactory` `0x140905000`; `0xC0` bytes, vtable `0x143774798`,
  constructor `0x142C46528`), whose move controller
  "CActionSlideToSimpleController" sits at `+0x58` (vtable `0x143774820`,
  base "Transition Controller" `0x143665AB8`); `0x142C46940` is that
  controller's slot 15. Only the behaviour-tree node
  `AIbehaviorActionSlideToWorldPositionNodeDefinition` with `useMovePlanner`
  false creates it (`0x142C36B18`, `0x142C36268`; setup `0x142C46BA8`, host
  the puppet's `moveComponent` at `+0x440`): a proxy's tree still runs a
  slide with its brain off. Its start (slot 6, `0x142C469C4`) adds the
  controller to the move component (`0x14022ED40`, `0x14022EDC4`), which
  hands it the entity in its weak handle `+0x270`, non-null (checked at
  `0x14022EE98`). Slot 15 casts that entity to `gamePuppet` (`0x1401BCA1C`)
  and, unlike the motion-table controller's override (`0x141932FF0`, a
  `gameObject` cast with a null test), sends the result unchecked to
  `0x142AE4A04` (is it the local player, through `gameIPlayerManager`): an
  entity that is not a puppet makes the cast null and the read of `+0xC0`
  faults. Who sets `moveComponent+0x270` was not found (the mount's vehicle
  is the guess). [2.5-static] The **slide guard** (`engine/guards.cpp`,
  feature `slide guard`) hooks `0x142C46940` (hash 2938119384) behind its
  first `0x36` bytes (its two first calls checked against hashes 1165500739,
  the base, and 2632196524, the cast) and answers through the base alone
  when the entity is null or not a `gamePuppet`, which is what the original
  returns for "not the local player". With our V on foot the same crash
  came twice on 2026-11-23, 3 to 13 s after drivers were seated in street
  cars (with the 100 m share, about ten a minute). tandem seats no
  proxy while our own V is mounted (`TandemNpcs.FollowSeat`: it waits out
  of sight). A proxy seated 1.5 s after our V got out of a seat died the
  same way (instance c, 20:41:31, a street car's driver): it now waits 5 s
  after our V was last mounted. [2.5-verified]
- **`gamePuppet.HideIrreversibly` on an NPC that holds a weapon**:
  `0xC0000005` at `+0x253048` (a read of `0x68`), game thread or a job,
  within a tick or two of the call, three times (a quest's armed "freaks",
  Tyger Claws), and the crash of the first two-game session; never on the
  unarmed crowd hidden the same way in the same rides (hundreds), never
  with the hide switched off. The stack: `0x141085E34` (hash 3584363503),
  `0x1408234A4`, `0x140823F24` (an entity's flags at `+0x158`, bit `0x20`
  of `+0x15C`), `0x1403D1BF8` (every component's slot `+0x198`),
  `0x14025302C`: a component whose `+0xA8` is null. A wait of 1 s after
  the NPC was first seen changed nothing. tandem fades such an NPC out the
  animation system's way, its weapon with it (`TandemVisibility.Fade`),
  and hides the unarmed irreversibly as before: one ride of 150 s through
  the same places, 279 NPCs held back, no crash. That the weapon is the
  cause is the pattern, not a reading of the component. [2.5-verified]
- **The senses fill their meter for any NPC body, whatever the attitude**:
  a neutral `Character.HomelessMan` had a guest's puppet at
  `GetDetection` 100 and the host's V at 0, both standing beside him on
  foot, his attitude to both neutral (1). For a V the meter counts for
  the hostile alone. tandem's "this NPC has detected that V" (and the
  guest's meter) now asks for a hostile attitude as well
  (`TandemNpcs.Detected`, `Notice`): a riding guest's combat that came
  and went was this. Changed after the measure, not yet run. [2.5-verified]
- **What seats an NPC's body, beside the mount**: the vehicle's
  `VehicleComponent.OnMountingEvent` pushes `VehicleNPCData` (side,
  driver) to any NPC mounted; the seat's own animations come from
  `VehicleComponent.SetAnimsetOverrideForPassenger(npc, vehicle, slot, 1.0)`
  (two `AnimWrapperWeightSetter`s: the vehicle's animset override for the
  seat's bone, and the bone), which only the NPC's AI sets when it mounts
  (`SetAnimsetOverrideForPassengerNPC`, final.reds :322965; the unmount sets
  0); and an NPC in a seat has the stance `Vehicle` (or `VehicleWindow`).
  A proxy mounted by a bare `MountingRequest`, its brain off, got none of
  the last two; and tandem then gave it its owner's stance and workspot (a
  crowd driver's: `Stand`, its own car's seat workspot, whose failed entry
  let go of the seated body's controller). Seen as drivers standing
  upright through their seat or put out of it on one game. tandem sets the
  override on seating (`TandemNpcs.FollowSeat`), the stance `Vehicle` and
  no workspot while seated (`TandemNpcAnims`). [2.5-static]
  **That was not enough: a rider's pose is its seat's workspot**
  (2026-12-26, two games through Watson, hips' height over the body's root).
  Mounted with the override and the stance, 28 of 31 riders in view stood;
  no woman of 60 sat, one men's record (`<TDBID:A6737424:1B>`) in half its
  cases. The game's own riders, on the host, are each in a workspot
  (`IsActorInWorkspot`; `IsInVehicleWorkspot` false), hips at 0.04 to 0.16 m.
  Told to sit again each second, mounted a second time or animated out of
  view (`ToggleForcedVisibilityInAnimSystemEvent`): no change. Put in the
  seat's workspot once mounted (`WorkspotGameSystem.MountToVehicle(car, npc,
0, 0, n"OccupantSlots", slot)`), 3 of 3 in view sat (0.07 to 0.09 m, a woman
  too), of the others 0 of 3 in the same run; no crash in 47. A body no camera
  has seen is not animated, and its hips read upright. [2.5-verified], few in
  view
- **A seated body the engine does not animate is lost** (logs of 2026-12-30 and
  2027-01-01, 2.51): in its seat's workspot, forced awake
  (`ToggleForcedVisibilityInAnimSystemEvent`), a rider read right in its seat;
  let go of, its `GetWorldPosition` was 16 to 29 km off within a second when out
  of view (348 of 348 losses of one drive came 1.06 s or more after the release, the
  check's own second included; 34 more were never awake), a saturated fixed-point
  position ((-16351, -14557, -16348) once). By the same rule no camera sees it there, so
  it does not come back. What writes the position is not read.
  [2.51-verified, logs; the cure not yet run]

### 13.159 Where an NPC's voice line starts: one event on the entity, whoever asks (2026-11-27, 2.50 exe read and scripts)

- Script `SoundPlayVo` is the engine's **`entGameplayVOEvent`** (`0x68`
  bytes, vtable `0x1430a5800`, type `0x144c51158`; fields `voContext`
  `+0x40`, `isQuest` `+0x48`, `ignoreFrustumCheck`, `ignoreDistanceCheck`,
  `ignoreGlobalVoLimitCheck` `+0x4c`, `debugInitialContext` `+0x50`,
  `answeringEntityId` `+0x58`, `overridingVoiceoverContext` `+0x60`; the
  rest Codeware's `Base/Addons/SoundPlayVo.reds`). `GameObject.PlayVoiceOver`
  (`final.reds (2.50)`, the 70 callers) builds one and queues it on the
  entity, or through the delay system when it waits; `PlayImpactSound`
  (`:109870`, `battlecry_01`) and `TriggerFearRunningVO` (`:484975`,
  `fear_run`, `pedestrian_hit`) queue their own without it.
  [2.5-verified, scripts]
- The engine's own starts: three virtual functions side by side in one
  vtable (`0x143040808`, slots 5 to 7; set at `0x1402bec9b`, no RTTI name)
  build a VO event and hand it to `0x1401a6790`, which queues it on the
  entity of the component at their `+0x20` (`component +0x50`, then
  `0x1401a67b0`, the same call `entEntity.QueueEvent` (`0x1401a671c`)
  makes): slot 5 (`0x14099f618` → `0x14099f67c`) and slot 6
  (`0x142d076ec` → `0x142b427b8`) an `entGameplayVOEvent`, slot 7
  (`0x140503458` → `0x140503538`) an **`entTriggerVOEvent`** (`0x80`
  bytes, vtable `0x14305d210`: `triggerBaseName` `+0x40`,
  `triggerVariationIndex`, `triggerVariationNumber`, `debugInitialContext`
  `+0x68`, `answeringEntityIDHash` `+0x70`; imported by Codeware). Other
  builders of `entGameplayVOEvent`: `0x142486b48`, `0x1425ddece`,
  `0x142b42aec` (callers not named). [2.5-verified, exe read; which
  engine paths reach the three slots (behaviour, animation `animAnimEvent_GameplayVo`,
  reactions) is not named]
- So a script event handler on the NPC's class (`cb func` taking
  `ref<SoundPlayVo>`) sees every gameplay line asked of the NPC's voice,
  at the moment it is asked, whoever started it; the voice itself is the
  NPC's `scnVoicesetComponent` (`0x2f8` bytes, vtable `0x143041ee0`).
  Not seen in game yet. [2.5-untested]
- Not through these events: scene lines (`scnDialogLine`, scene-replay's)
  and the quest node `questPlayVoiceset_NodeType` (whether it queues an
  `entGameplayVOEvent`, its `isQuest`, is not read). [unverified]

### 13.172 Voice triggers: the audio system's own lines for an NPC, its combat and idle chatter (2026-11-28, 2.50 exe read and RTTI)

- The voice interface of §13.159 (`0x38` bytes, vtable `0x143040808`) is
  built when an NPC's voice set attaches (`0x1402beb4c`: it reads the
  entity at `component +0x50`, picks the voice set's variation, then hands
  the interface to the audio system, `*(0x143bbfb38 +0xc8) +0x140`, list
  `+0xa0`). Its slots 5 to 7 are how **the audio system** starts a line on
  that NPC. [2.5-verified, exe read]
- Slot 7 (`0x140503458`) reads a request from the audio side (`+0x00`
  base name, `+0x08` variation index, `+0x0c` variation number, `+0x10`
  the overriding VO context when set, `+0x29`/`+0x2a` the expression and
  `+0x2b`/`+0x2c` the visual style (value, set), `+0x18` debug context, `+0x20` answering entity hash,
  `+0x28` ignore the global VO limit, `+0x30` 20 bytes copied unnamed to
  the event's `+0x50`) and builds an **`entTriggerVOEvent`**
  (`0x140503538`): `triggerBaseName` `+0x40`, `triggerVariationIndex`
  `+0x48`, `triggerVariationNumber` `+0x4c`, `debugInitialContext`
  `+0x68`, `answeringEntityIDHash` `+0x70`, `ignoreGlobalVoLimitCheck`
  `+0x78`, `overridingVoContext` `+0x79` (**5, `Default_Vo_Context`, when
  none**), the expression and visual style overrides `+0x7a` to `+0x7d`
  (off when none); queued on the entity as slots 5 and 6 queue theirs
  (`0x1401a6790`). [2.5-verified, exe read]
- What picks them: the audio metadata names a trigger with its variations
  (`audioCombatVoTriggerVariationsMap`: items of a name,
  `numberOfVariations`, `shuffle`) and the combat VO manager
  (`audioCombatVoManagerSettings`: `triggerVoEventBufferTime`,
  `triggerIdleChattersTime`, the generic relaxed, fear, alerted and combat
  contexts, hearable and visible distances). So triggers are the audio
  side's own picks, combat and idle chatter, not a script's. No script
  builds one (`final.reds (2.50)`: no use; Codeware only imports the
  class). [2.5-verified, RTTI and scripts; which lines and how often is
  not heard yet: 2.5-untested]
- A script handler on the NPC's class (`cb func` taking
  `ref<entTriggerVOEvent>`) sees each (the event is queued on the
  entity); one queued by a script with the same fields (the unnamed
  `+0x50` bytes left zero) is the engine's way to have a voice set say a
  given variation. Not seen in game yet. [2.5-untested]
- Whether the audio system picks triggers for an NPC whose brain is off
  (a proxy) is not read: `NpcVoices.reds` counts any it sees.
  [unverified]

## 13.181 Bosses' own scripts: phases, weak spots, the boss bar, and what reads the local player (2026-11-28, game 2.50, final.reds (2.50) read)

Each boss's behaviour beyond its behaviour tree is a `ScriptableComponent`
of its entity, so it runs on every copy of the entity (a proxy's too: its
AI, senses and target tracker are off, its components are not).
[2.5-untested] (scripts)

- **Phases are status effects, moved by health listeners and by tags.**
  `AdamSmasherHealthChangeListener` (`:293716`) on the Health pool: ≤80 %
  `AdamSmasher.Smashed`, the `FrontPlate` hit shape off and `TorsoWeakspot`
  on; ≤50 % `Phase1` → `Phase2` (every weak spot destroyed, the right arm
  dismembered, the launcher's hit shape on); ≤30 % `AdamSmasher.Invulnerable`
  and `Emergency`; ≤5 % `Phase3` (`HeadReinforced` off, `Head` on,
  `BossNoTakeDown`). `AdamSmasherComponent.OnStatusEffectApplied`
  (`:295470`) jumps phases on tags: `Overload` with 4 `CyberwareMalfunction`
  stacks, `ChimeraSuicide`/`ChimeraBlackWall`, `SmasherCustomHack`,
  `SmasherCustomHackTakedown`, `BossGrenadeHackEffect` (→
  `WeakspotDestructionStatusEffect`). `ChimeraHealthChangeListener`
  (`:293615`): ≤70 % phase 2 (a delayed event; `Chimera.Phase2`,
  `ChimeraRepairing`, `ChimeraHealing`, health set to 70), ≤40 % the gas
  cloud, ≤1 % phase 3 (`InvulnerablePhase3`, every weak spot destroyed);
  `ChimeraComponent` (`:294648`) puts `Chimera.Phase1` and god mode Immortal
  on at attach, reads `chimera_defeated` (fact), and reacts to
  `ChimeraArenaMode` (health 90), `ChimeraWeakSpotDestroyed` (−2 % / −5 %),
  `ChimeraWeakSpotToggle` (its weak spots' `blockDamage` and `blockHighlight`,
  `WeakspotRequestAttributeChangeEvent`), `ChimeraForcePhase2/3`,
  `ChimeraSuicide`, `MemoryWipe`, `Blind`, `ChimeraCameraHeavyShake`.
  `OdaEmergencyListener` (`:292329`): `Oda.Emergency` at 70/55/40/25/10 %;
  `OdaComponent` (`:292397`): `Oda.Masked` at attach, its removal sets
  `q112_oda_mask_destroyed`; `WeakspotDestruction` takes his cloak off;
  `q112_oda_mask_deflected_bullet`, `q112_oda_dealt_damage_with_mantis`
  facts. `RoyceComponent` (`:292187`): `Royce.Phase1`; `BossSuicide`,
  `Madness` → suicide; his listener (`:293673`) is empty.
  `SasquatchComponent` (`:291282`): `Phase1`, `PainInhibitors`, `Healing`.
  `KurtzBossComponent` (`:289281`): `BossNoTakeDownInfinite`, his
  appearance switched by the AI events `KnifeOn`/`KnifeOff`.
  `MinotaurMechComponent` (`:290746`): `JamWeapon`, `SystemCollapse`.
  [2.5-untested] (scripts)
- **Weak spots** are entities of their own (`ScriptedWeakspotObject`,
  `:291366`), health in their `WeakspotHealth` pool. Destroyed
  (`DestroyWeakspot`): its record's fact added (`m_addFact`, on the game
  that runs the copy), a status effect on its owner
  (`m_StatusEffectOnDestroyID`, e.g. the `WeakspotDestruction` tag the
  components read), its attack fired, its mesh and collider off; the delayed
  destroy names the local V as instigator (`:291529`). The bosses' own
  components break theirs with `DestroyWeakspot(owner)` then
  `ScriptedWeakspotObject.Kill`. [2.5-untested] (scripts)
- **The boss bar** (`BossHealthBarGameController`, `:182057`) shows a boss
  or MaxTac NPC when a `BossCombatNotifier` is queued on the player
  (`ReevaluateBossHealthBar`, `:182265`/`:182276`: only for a target that
  `IsPlayer()`, or a boss whose hostile threats hold one), when the player
  damages it (`gameTargetDamageEvent`), or from its nameplate (`:415485`).
  Its dividers are the record's `BossHealthBarThresholds`; the effect
  `Chimera.HideBossHealthBar` keeps it hidden; it goes on the threat's
  defeat, death or removal. [2.5-untested] (scripts)
- **What reads the local player** (`GetLocalPlayerControlledGameObject`,
  `GetPlayer`): `BossStealthComponent` (`:289114`) starts combat with it on
  any `Quickhack` effect; `SasquatchComponent` on `WeakspotDestruction`
  (she drops her hammer); `CerberusDetectionCombat` (`:291259`) and
  `CerberusDetectionOpticalCamo` (`:291958`), behaviour conditions on its
  detection; `CerberusRangedKillTask` (`:459761`) teleports its
  `CombatTarget` to (−2174.81, −2376.33, −192.68);
  `SmasherFindTeleportPositionAroundTarget` (`:457920`) takes "the player's
  FOV" from the active camera; `ScannerControlComponent`'s full-screen scan
  effect, the heavy footstep events (Smasher, Royce, the Minotaur, the
  Chimera) and the Chimera's stomp shake go to the local V (right on every
  game: each V feels its own). The Chimera's Metalstorm
  (`AISubActionChimeraMetalstorm_Record_Implementation`, `:418746`) is a
  `ShootWithWeapon` on the combat target. [2.5-untested] (scripts)
- **Paired animations with V are workspot pairs**: the V's half
  `WorkspotGameSystem.PlayInDevice(device, V, camera, playerWorkspot,
deviceWorkspot, syncName, duration)`, the NPC's `PlayNpcInWorkspot(npc,
master, reference, npcWorkspot, syncName, duration)` (the disposal device,
  `:208539`; a trunk, `:64190`), or `SendDynamicSyncBindSignal(actor,
master)`; the RTTI has `workDynamicSyncBindCommandData`,
  `workSyncAnimClip`, `workSyncMasterEntryAnim`, `workIsSyncMasterCondition`,
  and the AI's `AIUseWorkspotCommand`. Every pair a script starts with V is
  V's own (takedowns, disposals, the trunk); none in a boss's component or
  AI script. [2.5-untested] (scripts, RTTI)
- **AI events reach a component as an `AIEvent` queued on its entity**
  (`new AIEvent()`, `name`; `OnAIEvent(aiEvent: ref<AIEvent>)` in
  `OdaComponent`, `KurtzBossComponent`, `KurtzComponent`,
  `CerberusComponent`, `ScannerControlComponent`, `DroneComponent`,
  `ReactionManagerComponent`). [2.5-untested] (scripts)
- **Boss takedowns** read the target's phase effects
  (`GetBossNameBasedOnRecord`, `:284115`: Smasher's three records, Oda's
  two, Royce's exos, Sasquatch's three; `GetCurrentBossPhase`), offered on
  the `BossTakedownLayer`. [2.5-untested] (scripts)

### 13.196 What puts a follower in combat: the player's combat or a combat command, never a threat alone (2026-12-01, 2.50 scripts read, not run)

Source: `final.reds (2.50)` (`tools/scripts-decompile.sh`). [2.5-untested].

- **The combat condition** (`AIAutonomousConditions.CombatCondition`,
  `:457773`, behind `PassiveCombatConditions`, `:461780`): true on a combat
  command (`HasCombatAICommand`: the `CommandCombatTarget` argument set to
  an active target, or any `AICombatRelatedCommand` running); for a player
  companion (`ScriptedPuppet.IsPlayerCompanion`) otherwise only on an
  `AIFollowerCombatCommand` or while **the local player** is in combat
  (`IsPlayerInCombat`, its PSM `Combat` = `InCombat`), and then only with a
  hostile threat. So a threat injected into a follower
  (`TargetTrackingExtension.InjectThreat`) leaves it out of combat, its
  `CombatTarget` none, while our V is in no fight (companions-guest,
  2026-12-01).
- **Re-asked** on the behavior callbacks `OnCombatCommandChanged` (a combat
  command's state, `AIHumanComponent.OnCommandStateChanged`, `:111799`),
  `OnThreatsChanged`, `OnPlayerCombatChanged` (the follower role's listener
  on its player's PSM, `AIFollowerRole.RegisterToPlayerCombat`, `:170050`)
  and `OnDelayPassiveConditionEvaluation`
  (`AIAutonomousConditions.SchedulePassiveConditionEvaluation(puppet, delay)`,
  `:457711`). `InjectThreat` returns early on a threat already listed: no
  callback then.
- **The target** (`SelectCombatTarget.Update`, `:461277`): the
  `CommandCombatTarget` argument first (dropped when inactive or friendly,
  `GetCommandCombatTarget`, `:461337`), else the top hostile threat.
- **A combat command's own task** (`InjectCombatTargetCommandTask`,
  `:461664`; `AIActionHelper.SetCommandCombatTarget`, `:154894`): hostile,
  `InjectThreat`, persistence if timed, then
  `SetArgumentObject(CommandCombatTarget)`; it clears the argument at its
  end. `AIInjectCombatTargetCommand` and `AIInjectCombatThreatCommand` name
  their target by `EntityReference` or `NodeRef` only (no object field).
  tandem sets the argument itself (`AIComponent.SetBehaviorArgument`, as
  `AIFollowerRole.OnRoleSet` sets `FriendlyTarget`,
  `TandemReactions.TakeOn`): nothing clears it before the enemy dies or
  turns friendly.

### 13.271 Which workspot an actor plays on 2.51: the instance map read in place (2026-12-09, the 2.51 exe read with tools/re and Ghidra, its RTTI dump)

- 2.50's instance lookup (2234523611, §13.134) is gone from 2.51's
  address list, inlined into every caller. 2.51's
  `IsActorInWorkspot` native (`0x141e7aba0`) calls 138155917
  (`0x141d31810`, `(system, entity) -> bool`; 2.50 `0x1405dbb98`), which
  takes the shared lock at +0x50 and walks the map itself: index table
  +0x70, size +0x78, bucket count +0x7C, nodes +0x80, node stride +0x8C;
  bucket `(uint32)entity % count`, a node `{u32 next, u32 hashed key = the
id's low 32 bits, u64 key, instance +0x10}`; true when the instance's
  +0x60, +0x30 and +0x90 are set. `workspots.cpp` reads the map the same
  way, after comparing that function's first 0x7F bytes (its lock call's
  rel32 aside) with 2.51's. [2.51-offline]
- `workWorkspotInstance` is still 0x2E0 bytes, but 2.51's RTTI no longer
  describes `tree`, `resource`, `animName`, `idleAnim`, `entryId`; its two
  constructors (568663548 `0x141d365a0`, 3473017818 `0x141d36940`)
  initialize the same fields as on 2.50, and +0x110 (q), +0x118 (q),
  +0x120 (d), +0x124 (b) after them. `workWorkspotSystem` 0xAE0.
  [2.51-offline]

### 13.423 A character's navigation query on a body not yet set up crashes 2.51 (2026-12-21, a crash's stack read on the 2.51 exe with tools/re and Ghidra)

- boss-chimera (host, instance a): 0.5 s after `boss spawn kind:chimera`,
  the `npc hostile` report read the Chimera 2090 m from V (still at the
  origin, not where it was spawned) and asked `TandemThreats.ReachLine`;
  the game died reading 0x0 at `0x1421ac1e7`. The stack:
  `native_AINavigationSystem_CalculatePathForCharacter` (`0x142967e40`, 2691507411) → 1523785596 (`0x14247fca0`, `(query, owner entity)`: the
  owner's class checked, its handle at +0x260 and its component at
  +0x2F0, whose +0xD8 holds the character's navigation filter) → when that
  filter is marked stale (+0x58), 2019235106 (`0x1421ac1b0`) rebuilds it
  through the object at its +0x18 (vtable +8), with no null check: that
  object was null on the body not yet set up. The other frames the report
  listed (`+0x2976b7`, the script VM's `+0x315e7e`, `+0x30cb3c`,
  `+0x30c85b`…) are stale return addresses in that function's 0x278 byte
  frame. Not the stat modifiers (`Scaling.Forget`) suspected first.
- Rule: a `…ForCharacter` query (`CalculatePathForCharacter`,
  `FindPointInSphereForCharacter`, `FindPointInBoxForCharacter`) only for
  an owner that is attached (`Entity.IsAttached`) and, for a probe near
  a body, within 150 m of it: `TandemThreats.NavReady`. Which of the two
  the Chimera failed (attached and not placed, or not attached) is not
  measured: both are checked. Owners that are our V, or an NPC running its
  behaviour tree (a task's `Activate`), are set up by then. [2.51-offline]

### 13.492 A workspot can put a status effect on who enters it: 27 of the game's lay down the dead (2026-12-24, the cached 2.51 workspots)

- `workWorkspotTree.statusEffectID` (a TweakDBID). Of the 2427 cached
  `.workspot` files, 67 have one; the commonest, on 27, is
  `WorkspotStatus.Death`: `base\workspots\common\ground\
generic__lie_ground_lean_*__dead__*` and
  `generic__lie_ground_lean_back__knockdown__01`. The game marks an NPC
  with it for death (`coop-npcs-combat.md`, `MarkForDeath`). A partner's
  puppet that entered the last one lost its gun, clothes, head and arms, and
  did not get them back (two runs of revive-game).
  Entering is enough, the lying pose not even drawn (the mock player's poses
  over it): 56 meshes and 8 worn items became 22 and 0; in the sibling below,
  the same way, nothing changed. Drawn lying (hips 0.14 and 0.15 m over the
  feet, 0.95 standing), the same: 52 and 7 became 22 and 0, the sibling's
  whole there and once up (`puppet-whole`, 2026-12-24). [2.51-verified]
  That it is the effect which does it is by reading. [2.51-offline]
- `generic__lie_ground_lean_right__knockdown__01` (hash
  0x9621e024c14d2ddd) lies the same way (`lie_ground_90__dead__01`, sets for
  man_base, man_big and woman_base) with none, and no item action in its
  tree. `q101_07c__player_lying_on_ground` has none either. [2.51-offline]
- All 67, and the 56 nobody has read: `data/workspot-effects-2.51.tsv`;
  `task workspots:check` refuses one named in our code (2026-12-24: of ours,
  the idle tablet's and the downed pose's, only the latter was one). None is a
  player's, a vehicle's or a takedown's. Before a puppet is put in a new one,
  count the puppet's parts in game
  (`body_whole`, `body_kept`).

### 13.526 A child of the crowd has no hit, death or ragdoll of its own (2026-12-27, final.reds and TweakDB of 2.51, two entity templates read from the archives, every log kept in the worktrees; not run)

- 16 of the 17 records with the attitude group `child_ow` or the reaction
  preset `ReactionPresets.Child` have `isChild` set
  (`Character_Record.IsChild`); 40 more records have it. The one the soak met
  each time is `D49C9BFC:15`. [2.51-offline]
- Its template (hash `0xbae278c372fd78d2`: the look
  `citizen__children_mc.app`) names locomotion and crowd reaction
  animations alone (flee, fear, panic, disturbed). `Character.HomelessMan`'s
  names the reactions as well: impact, stagger, knockdown, death, defeated,
  ragdoll recovery. [2.51-offline]
- V's gun lowers at one (`PlayerPuppet.IsTargetChildNPC`,
  `m_isAimingAtChild`, `final.reds (2.51)`:44743), and a record flag takes
  them away while V drives (`DespawnChildCommunityWhenPlayerInVehicle`; the
  engine reads it, no script). No script drops a hit on one. [2.51-offline]
- In all the logs kept, three were ever struck, each by the mock player's own
  strikes (two NPC's bullets, a device); all three died. None fell, none got
  a physics body in 10 s of asking, and they are every body a game of ours
  could not read. One told a death reaction (whose
  animation that template does not name), the two others none; for one killed in a
  workspot the game asks for a ragdoll instead of the animation
  (`AIDeathReactionsTask.ShouldUseRagdoll`). [2.51-verified] the logs; that
  the missing ragdoll is the rig's, not the engine's refusal: by these three
- **So** a dead one stays in the pose it died in, on its feet or on its seat,
  on every game. Tandem hurts none from another game's word:
  `TandemOutcomes.IsChild`.
