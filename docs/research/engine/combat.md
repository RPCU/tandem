# Combat, NPC damage and quickhacks

Index, sources and tags: [`../engine-knowledge.md`](../engine-knowledge.md). Paths (`data/…`, `nco-commits.md`) are relative to `docs/research/`.

## 8. Combat / NPC / damage

- **Detect, don't simulate**: wrap `ScriptedPuppet.OnHit(gameHitEvent)`, always chain
  `wrappedMethod`; report only when the target is one of our puppets **and** the instigator is the local
  player (else every observer reports the same shot) (`code/assets/redscript/Combat.reds:29-168`).
  Damage = `evt.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)` (armour/resists
  already applied), type `GetDominatingDamageType()`, hit zone = `hitRepresentationResult.hitShapes[0]
.hitShapeName` (CName; vocabulary only readable from live hits — the `gameHitShapeBVH` is not in the
  .ent), weapon `attackData.GetWeapon().GetWeaponRecord().GetID()` (GetWeaponRecord is on WeaponObject,
  not AttackData). Compile-checked on 2.31. [2.31; script API, likely fine on 2.5]
- The hit hook runs on job threads → no ECS/world queries in it (§2 threading).
- Server owns health, magazine, RAM; client sends what the engine computed; server bounds it.
  **Quickhack damage must be 0 in the server rule table** — it already flows through the hit pipeline
  (double-count bug v0.3.104). Quickhack cost (`GetCost()`) includes perks and a random modifier
  (`MAP:2403`).
- Quickhack effects: wrap `OnStatusEffectApplied(ApplyStatusEffectEvent)`, report when
  `instigatorEntityID == player`; victim applies via `StatusEffectHelper.ApplyStatusEffect(player,
tdbid)`; upload telegraph via `OnUploadProgressStateChanged` filtered to
  `EProgressBarContext.QuickHack`/`UPLOAD`, replaying `AIQuickHackStatusEffect.BeingHacked`
  (`Combat.reds:180-340`). Quickhack id from `ScriptableDeviceAction.GetObjectActionID()`
  (`MAP:759-773`). Base vs leveled record ids on the wire: unproven.
- **No flatline**: `GodModeSystem.AddGodMode(player, gameGodModeType.Immortal, n"<source>")` — engine-level,
  damage still lands, dead state never entered; god mode is ref-counted per source CName; remove on
  disconnect. Script-level `OnDeath` wraps and stat-pool floors were bypassed by scripted kills,
  falls, drowning (`code/assets/redscript/Death.reds:52-80`). Revive grace = separate source with
  `Invulnerable` (no TTL; revoke by delayed callback) (`Death.reds:100-133`).
- Downed = `StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.Defeated")`, deliberately
  without `BlockAllMenu` (`Combat.reds:660-701`).
- Inbound effects drained by a 0.25 s `DelayCallback` chain armed per body (network thread → native
  queue → script poll) (`Combat.reds:229-309`). `DelayCallback(cb, t, false)` = real time, ticks while
  paused (`MAP:719-728`).
- **Time dilation must be blocked** (weapon wheel, phone, Sandevistan, Kerenzikov): wrap
  `TimeDilationHelper.SetTimeDilation/SetTimeDilationOnPlayer`; `IsMultiplayer()` gates 17 other files
  (damage etc.) so don't flip it. Suspected in a passenger + weapon-wheel crash
  (`code/assets/redscript/TimeDilation.reds`).
- Difficulty pinned to Very Hard for everyone, read by name not index (`MAP:2402`).
- Server combat (`4e16bb91`, `48d9d109`): any living player to any living target within 250 m, damage
  clamped to 100 per hit; apply server health by SET, not subtract, only on the target's machine
  (`4d8c279d`); LifeState 0 alive / 1 downed / 2 dead / 3 reviving; bleedout is a `DownedAt` deadline;
  stabilise 8 s, revive 12 s, revived at 15 %. Ammo: client polls `GetActiveWeapon` +
  `GetMagazineAmmoCount` (Uint32) — there is no script "weapon fired" event; reload ≥500 ms
  (`88d0a7f3`). Quickhack cooldown: `ObjectAction_Record.Cooldown()` → `Cooldown_Record{Duration(),
Modifiable()}` (`506ac5f1`).
- Clear wanted level on revive: `PreventionBlinkingStatusRequest` with telemetry string
  `'ResetOnPlayerChoice'` → Heat_0, police despawned (`f76877ea`).
- Scanner name: hook `CompileScannerChunks` (GetDisplayName is a native import, can't wrap)
  (`392b28f2`).
- Inbound-effect poll must be armed per body on player attach, not in OnConnected (menu connect means no
  body yet) (`92230cf6`). [2.5-verified]
- Death loop: immortality blocks death not damage → naked level-1 respawned into a fight gets farmed in
  20-30 s loops; add an Invulnerable window post-revive (`MAP:1379-1386`).
- No world-object sync at all (doors, containers, elevators) (`MAP:391-393`).

**CAMP's PvE model** (`CampaignCombat.reds`, `CampaignCombat.cs`, `3fc8462`, `7c6570f`; 2.31, untested)

- Every game has its own copy of each enemy (spawn nodes mirrored) with its own AI; only health and death
  sync. Host every 0.5 s (full list every 3 s, NPCs within 150 m of any player): `key;static;record;x;y;z;
health‰;state;hostile` — key `EntityID.ToHash`, `EntityID.IsStatic`, record `TDBID.ToNumber`, health
  `GetStatPoolValue(id, Health, perc=true)×10`, state alive / `IsDead()` / `IsDefeated`. Registry from
  wrapped `NPCPuppet.OnGameAttached/OnDetach` (skip crowd and our puppets).
- Guest binding: **static EntityIDs are identical in every game** (placed/community NPCs); else nearest
  unbound same-record alive NPC ≤12 m; hostile unmatched ≤80 m for ≥5 s → stand-in spawned, removed after
  15 s unreported. Health goes down immediately, up only 3 s after the guest's own hit; copies >30 m off
  are teleported. Host death → `Kill(localV)`, defeat → `SoftKill`.
- Guest hits: wrap `NPCPuppet.OnHit`, instigator == local V, damage as ‰ of max health (levels differ),
  batched every 0.5 s → host `RequestChangingStatPoolValue(-damage)` or `Kill`.
- Players: with ≥2 in world `GodMode Immortal`; ≤1 % health → downed (Invulnerable + NoWeapons/ForceCrouch/
  NoJump/NoMovement); others see `BaseStatusEffect.FollowerDefeatedStory` on the puppet; revive = stand
  ≤2.5 m for 4 s → 35 %; 45 s bleed-out.
- Money is an inventory item (`MarketSystem.Money()` ItemID; vendors move it client-side,
  vendor.script:1180); 17 vanilla paths change it; inventory is `(TweakDBID, qty)` so a restore loses
  mods/tier/attachments (`NEW-SERVER-AUTHORITY-HANDOFF.md:21-102`). Reconcile by difference, never add
  totals; protect `RightArm`, `LeftArm`, `BaseFists` slots.

### 13.10 Damage to an NPC another game owns (2026-11-18)

- `DamageSystem.DealDamages(hitEvent)` is where a hit takes health away:
  `StatPoolsManager.ApplyDamage(hitEvent, forReal, out lost)` with
  `forReal = !IsClient()`. With `forReal` false it measures the loss (the
  `SDamageDealt` list, per stat pool) without applying it: vanilla's own
  client path. A wrap (`@wrapMethod`, private is fine) catches every
  ordinary hit after armour, mitigation and the ±10 % variance: 40
  physical became 9.65 on a ganger proxy. [2.5-verified]
- Hits with `hitFlag.Kill` never reach `DealDamages`:
  `ProcessInstantKill` sets `DealNoDamage` and calls
  `RequestSettingStatPoolMinValue(target, Health, instigator)`, so they
  need their own wrap. [2.5-verified]
- A scripted hit for tests: a `gameHitEvent` with a new `AttackData`
  (`SetSource`, `SetInstigator`, `SetAttackDefinition(IAttack.Create(ctx))`
  with `ctx.record = TweakDBInterface.GetAttackRecord(t"Attacks.VehicleImpact")`),
  `attackComputed.SetAttackValue(N, Physical)` on a new
  `gameAttackComputed` (kept by the pipeline), queued with
  `DamageSystem.QueueHitEvent(hit, target)`. [2.5-verified]
- On the host, `RequestChangingStatPoolValue(id, Health, -damage,
instigator, false, false)` kills an NPC at 0 like any death: the next
  `NpcStates` round sees `IsDead()`. No hit reaction plays (no hit event
  reached it). [2.5-verified]
- `ScriptedPuppet.Kill(instigator, skipAnim, noRagdoll)` sets health with
  `RequestSettingStatPoolValueIgnoreChangeMode`, outside the damage
  pipeline: safe on a proxy from inside a damage hook. [2.5-tested]
- Status effects a hit carries (`AttackData.GetStatusEffects()`, the
  attack record's `ApplyImmediately` effects) are queued by
  `DamageSystem.ProcessStatusEffects` and applied **a frame later**: not
  in `StatusEffectHelper.GetAppliedEffects` right after the call.
  The target's `NPCPuppet.OnStatusEffectApplied(ApplyStatusEffectEvent)`
  sees each one (`isNewApplication`, `instigatorEntityID`, `staticData`),
  whatever applied it (hits, buildup, quickhacks). [2.5-verified]
- A status effect's damage ticks are DoT hits (`AttackData.IsDoT`, attack
  type 2) through the whole pipeline, with the effect's instigator as
  instigator and source. Applied with no instigator
  (`ApplyStatusEffect(target, id, EntityID())`), the ticks name the
  target itself. Burning on a ganger: about 5 health a tick, ~20 ticks.
  [2.5-verified]
- `AttackData.AddStatusEffect(id, stacks)` on a scripted hit applies
  that effect through the normal rules (immunity checks): a test hit can
  set an NPC on fire. [2.5-verified]

### 13.11 Host NPCs against a guest's puppet (2026-11-18, first look)

`tools/game.sh cmd npc hostile [puppets]` spawns a Tyger Claws ranged
ganger 12 m ahead with its brain on, made hostile to the puppets (and to V
unless `puppets`), and reports every 5 s; `puppet group NAME` sets the
puppets' attitude group. With the mock player in front mode:

- The puppet's attitude group is `panam` (inherited from its Panam-based
  record). `AttitudeAgent.SetAttitudeTowards(puppetAgent, AIA_Hostile)`
  reads back as hostile (`GameObject.GetAttitudeBetween` = 2). In the
  `player` group, hostility to the puppet made the NPC hostile to V as
  well (it shot V although set neutral to it): never put puppets in the
  `player` group. [2.5-verified] Puppets now get groups of their own
  (§13.17).
- **The NPC's senses never detect the puppet**
  (`SenseComponent.GetDetection(puppetId)` stays 0 at 3–12 m in plain
  view), and `TargetTrackingExtension.InjectThreat(npc, puppet)` puts it
  in combat (high-level state 2) without adding a threat
  (`TargetTrackerComponent.GetThreats(false)` empty). It then attacks
  (seen in game: it closes in and swings at the puppet) but **no hit on
  the puppet ever reaches the damage system**, not even with the puppet's
  invulnerability check skipped (`InvulnerabilityCheck` wrap, needed
  anyway: the puppet record is invulnerable, so every hit on it would end
  as "no damage" before `DealDamages`). And it still hurts V, even set
  neutral to V. Likely cause: the puppet's entity (V's TPP cutscene
  template) lacks what NPC senses and hits need (visible object,
  targeting, hit representation shapes). Next: compare a puppet's
  components with an NPC's (`tools/game.sh cmd inspect`), then spawn
  puppets from a template that has them, or add them at assembly
  (Codeware). [2.5-verified]
- Injected into combat while hostile to V, the ganger shot V: ranged
  hits of type 10, 29.6 physical each. [2.5-verified]
- `GodModeSystem.AddGodMode(V, Invulnerable|Immortal, n"Default")`
  returns true but `HasGodMode` is false right after and V still died:
  script god mode does not protect V this way: the test saves' V carries
  quest `Mortal` overrides, which hide it (§13.224). [2.5-verified]
- V's death screen ("Flatlined") stops the game thread: the watchdog
  reports it as silent (no crash frames in `tools/game.sh bt`). [2.5-verified]
- **Fixed: the puppet is seen.** A puppet built from V's TPP cutscene
  template lacks the components NPC senses work with. Grafting the donor
  NPC's `senseVisibleObjectComponent` **and** `senseComponent` into the
  puppet as it is built (Codeware `Entity/Extract` callback,
  `EntityBuilderTemplateWrapper.AddComponent(component.Clone())`) makes a
  hostile NPC detect it (`GetDetection` 100, `IsAgentVisible` true when in
  sight) and keep it as its `CombatTarget`. The visible object alone was
  not enough (an NPC is seen through its senses' own visible object; its
  separate `VisibleObject` component is the dead-body one, off while it
  lives). [2.5-verified]
- **Fixed: the puppet is hit.** NPCs have an `entColliderComponent`
  named `HitPhysicalQueryMesh`, the shape bullets and blows are tested
  against; V's TPP template has none, so the ganger's shots and swings
  passed through. Grafted from the donor too, its shots land: hits of
  type 10, 31.9 physical each, reach `DamageSystem.ProcessPipeline` for
  the puppet (measured, never applied there). [2.5-verified]
- Vanilla's inject-combat-target pattern: `GameObject.ChangeAttitudeToHostile`,
  `TargetTrackingExtension.InjectThreat`, then `SetThreatPersistence`
  with `AIThreatPersistenceSource.CommandInjectCombatTarget` (final.reds
  169949). `GetThreats(false)` still read 0 while the NPC fought the
  puppet: not a usable measure of who it fights; its `CombatTarget`
  behaviour argument is. [2.5-verified]

### 13.12 Splitting a hit between the attacker's game and the target's (2026-11-18)

Read in the 2.50 scripts (`final.reds`), for NPC hits on a guest's puppet
(the host runs the attacker's side, the guest's game the target's) and
guests' skill XP. None of it run in game yet.

- The pipeline (`ProcessPipeline` 84290): `PreProcess` 84558
  (`ConvertDPSToHitDamage`, `CalculateDamageVariants`, quick exit,
  invulnerability, immortality, death check, `ModifyHitData`), then
  `Process` 84914 (returns at once on `DealNoDamage`, else the modifier
  stages and `DealDamages` 85771), `ProcessHitReaction`, `PostProcess`
  85801 (`ProcessStatusEffects` 85883). [2.5-untested]
- Attacker's side, for an NPC instigator: `ConvertDPSToHitDamage` 84575
  (divides by the weapon's `ProjectilesPerShot`; needs a weapon),
  `CalculateSourceModifiers` 86219 (bonus vs. target type, charge, pierce,
  ricochet, crit, damage multipliers, cyberware, stealth, spreading),
  `ProcessEffectiveRange` 86554 (weapon range falloff, explosion distance).
  `CalculateDamageVariants`, `ProcessLocalizedDamage`, `ProcessCriticalHit`
  and `ProcessQuickHackModifiers` only act for a player instigator.
  [2.5-untested]
- Target's side: `ProcessDamageReduction` 84618 (resistances per damage
  type, explosion/melee/DoT/boss/mech resistances), `ProcessDodge` 84781
  (`IsDodging` stat → no damage), `ProcessEvasion` 84795, `ProcessMitigation`
  84808, `ProcessPlayerIncomingDamageMultiplier` 84831 (target a
  `PlayerPuppet`), `ProcessPlayerFixedPercentageOverride` 85107 and
  `ProcessGrenadeExplosionDamageToPlayer` 85250 (difficulty),
  `CalculateTargetModifiers` 86213 (damage reductions, `ProcessArmor` 86621,
  on-vehicle mitigation), `ProcessBlockAndDeflect` 87114,
  `ProcessOneShotProtection` 85069 (per-hit cap by difficulty), and in
  `StatPoolsManager` overshield, armour pool, `CannotKillPlayer`, god-mode
  immortality and minimum health (`ApplyDamageSingle` 219067,
  `DrainStatPool` 219283). [2.5-untested]
- **No flag skips the attacker's side.** `DeterministicDamage` is read only
  by `ProcessCriticalHit` (86769), which already returns for a player
  target; `CannotModifyDamage` by `ProcessCriticalHit`,
  `ProcessOnVehicleMitigation` (86704: a target-side stage, wrongly skipped
  for a forwarded hit) and the no-op `ClearDamage` (52652). So tandem wraps
  the stages instead: on the host the target's stages return for a hit on a
  puppet; on the guest the three attacker stages return for a forwarded
  hit (`scripts/tandem/Combat.reds`). [2.5-untested]
- `ProcessArmor`, `ProcessOneShotProtection`, `ConvertDPSToHitDamage` and
  the melee block all need `attackData.GetWeapon()`; armour penetration
  comes from `GetArmorPenetrationValue(weapon, hitEvent)` 87006 (protected,
  wrappable). A forwarded hit carries the host's value. [2.5-untested]
- Where the target's side reads the **attack record** for a V as target:
  `ProcessPlayerIncomingDamageMultiplier` 84831 (the record's
  `PlayerIncomingDamageMultiplier` times
  `PreventionSystem.GetDamageToPlayerMultiplier`, any attack type),
  `ProcessPlayerFixedPercentageOverride` 85107 (explosion or pressure
  wave with the `OverridePlayerDamageWithFixedPercentage` hit flag) and
  `ProcessGrenadeExplosionDamageToPlayer` 85250
  (`PlayerGrenadeDamageOverride`), both setting damage from V's health;
  `ProcessDefensiveState` 218586 blocks only an `Attack_Melee_Record`
  (`CanSkipBlock`). No stage reads the record's stat modifiers (they feed
  the effect's own attack, `attackStatModList` 87452), and there is no
  push or knockdown damage type (`gamedataDamageType`: physical, thermal,
  electric, chemical). So a 10-physical melee hit rebuilt from
  `Attacks.ForwardPush` (the player's shove, `Attack_GameEffect`, 537376)
  that took 392.96 (2026-11-21) is most likely its player multiplier; the
  value is TweakDB, not read here. [R]
- `CheckForQuickExit` 86416 drops a hit with no source, and turns a hit
  from an attacker friendly to the target into no damage unless the hit has
  `hitFlag.FriendlyFire` (86453; the flag is read nowhere else, and only
  removed for player instigators, 86413). [2.5-untested]
- The attack record's status effects are applied by `ProcessStatusEffects`
  from `GetAttackDefinition().GetRecord().StatusEffects()` (85930), and the
  target's application-rate rolls (`ProcessStatusEffectApplicationStats` 85983) use the instigator's stats: a hit rebuilt from the same record and
  the proxy as instigator brings them along. [2.5-untested]
- Skill XP: `DrainStatPool` (219283-219327) calls
  `RPGManager.AwardExperienceFromDamage(hitEvent, percentDrained)` 36969;
  it requires an active, XP-awarding (`AwardsExperience`: not crowd, not
  police) puppet target, a player instigator, and reads the weapon's item
  type for the skill. The request is queued per target entity and paid by
  `ProcessQueuedCombatExperience(entity)` (80726) when the player gets
  `TargetNeutraliziedEvent` (45336), sent by `ScriptedPuppet.RewardKiller`
  (21851) only to a `PlayerPuppet` killer; `FindAndRewardKiller` (12550)
  uses the damage history, else the `Kill` instigator. No other kill XP is
  given in scripts. [2.5-untested]

### 13.14 Quickhacks between games (2026-11-18, scripts only)

Read in `final.reds`; none of it seen in a session yet.

- An NPC's upload is a `QuickHackUpload` stat pool **on the target**
  (`ScriptableDeviceAction.StartUpload` 28078, `QuickHackUploadListener`
  194694): its `OnStatPoolAdded` queues `UploadProgramProgressEvent`
  (`STARTED`, `EProgressBarType.UPLOAD`, `duration` = the action's
  activation time) on the target, and at 100 % `CompleteAction` then
  `COMPLETED`. `ScriptedPuppet.OnUploadProgressStateChanged` (24388) puts
  `AIQuickHackStatusEffect.BeingHacked` (and `BeingHackedWithTraceableHack`
  when `QuickHackableHelper.WillHackRevealPlayer`, 123133) on the target at
  `STARTED` and removes both at `COMPLETED`. One pool per target: two
  uploads by the vanilla path on one NPC would share it. [2.5-untested]
- The queue (`QuickHackableQueueHelper.PutActionInQuickhackQueue` 122261)
  and cost skipping (`CanSkipPayCost` 26943) work only for a `PlayerPuppet`
  executor; a puppet executor on the host gets none of it.
  `GetActivationTime` (26793) takes the executor's stats. [2.5-untested]
- A quickhack effect on an NPC (gameplay tag `Quickhack`,
  `NPCPuppet.OnStatusEffectApplied` 126476 → `OnQuickHackEffectApplied` 126593) alerts and traces only when `instigatorEntityID ==
GetPlayerID()` and the effect lacks the `Stealth` tag:
  `NonStealthQuickHackVictimEvent` (126787) → `RevealPlayerPositionIfNeeded`
  (126798: a `HackTargetEvent` with `AIQuickHack.HackRevealPosition`
  queued on the player, unless in combat or already revealed) or
  `NPCStatesComponent.AlertPuppet` (168014), then
  `AIActionHelper.TryChangingAttitudeToHostile` (169916). [2.5-untested]
- NPC hacks: `AISubActionQuickHack.Hack` (493744) queues a `HackTargetEvent`
  (195237: netrunner, target, action record, settings) on the target;
  `ScriptedPuppet.OnHackTargetEvent` (22119) runs it as an
  `AIQuickHackAction` with the netrunner as executor; `PlayerPuppet`
  (45832) adds the reveal state. Queued on our V with a proxy as
  `netrunnerID`, it should run the hack from the proxy. [2.5-untested]
- `OnHackTargetEvent` returns without a word when the target already has
  `AIQuickHackStatusEffect.BeingHacked` (a trace is then dropped, any other
  hack retried 2 s later) or the record's `TargetPrereqs` refuse it. A
  trace's upload (`UploadFromNPCToPlayerListener.OnStatPoolValueChanged`, 195063) stops at any tick when the V is in combat, inactive, farther than
  its `RevealPositionMaxDistance` stat from the `HackingMinigame`
  blackboard's `LastPlayerHackPosition`, in a scene tier that forbids it,
  has `BaseStatusEffect.RevealInterrupted`, or the netrunner and its squad
  are inactive; a record with `InterruptionPrereqs` is stopped by those
  alone. `RevealPlayerPositionIfNeeded` (126798) sets
  `LastPlayerHackPosition` to the V's position when it queues the trace: a
  trace queued another way must set it too. [2.5-untested]
- `ExecutePuppetActionEvent{actionID}` (201075) queued on an NPC runs a
  quickhack from the local player on it, by the normal path (22452). [2.5-untested]
- Spread (`SpreadInitEffector` 316185, `SpreadEffector` 316386) reads
  `GetPlayer(game)` at initialisation for stats, spread map
  (`HackingDataDef.AddItemToSpreadMap`) and the spread effect's
  instigator; a `SpreadEffector` with no map entry for its action does not
  spread. [2.5-untested]
- Vehicle quickhacks reach `VehicleComponentPS.OnVehicleOverrideForceBrakes`
  / `…Explode` / `…Accelerate` (96426-96451) and call
  `VehicleObject.ActivateNetrunnerQuickhack` (87829); the police hacker
  loop stops a player's car with `ForceBrakesUntilStoppedOrFor` (87873,
  194573). Whether `ActivateNetrunnerQuickhack(Accelerate)` acts on a car a
  player drives is not known; how the engine ends it: §13.238. [2.5-untested]

### 13.24 A hit's whole outcome (2026-11-18, read in final.reds, not run)

Line numbers are the 2.50 `final.reds` dump's. All [2.5-untested].

- In game (2026-11-19, scenario `outcomes-blade`, host): a strike's hit of
  the guest's puppet (attack type Melee, a built hit shape on the left
  arm, the puppet holding `Items.Preset_Katana_Default`,
  `hitFlag.ForceDismember`) taking the last health left the NPC at
  0.078 of 78 (the 0.1 % custom limit) instead of killing it, and never
  reached `RequestDismemberment`; the next strike killed it. So a lethal
  strike now calls `Kill` and cuts the limb itself. [2.5-verified]
- What keeps V whole: `PlayerPuppet` has no `HitReactionComponent` (it
  extends `AIMandatoryComponents`, NPC-only) and no
  `DismembermentComponent` (`ScriptedPuppet` requests `Dismemberment0701`,
  `:19751`, found only on NPC bodies). No record field or stat turns
  dismemberment off (none in the 2.50 scripts). Ways a limb goes:
  `HitReactionComponent.ProcessWoundsAndDismemberment` (`:185481`: crippled
  `BaseStatusEffect.Crippled<zone>`, `Dismembered*`, the requests below),
  `DismembermentComponent.RequestDismemberment` (static, `:188532`),
  `RequestDismembermentEvent` → `ScriptedPuppet.OnRequestDismemberment`
  (`:21481`), and the component's own `OnDismemberment`,
  `OnDismembermentExplosion`, `OnDismembermentDebris` callbacks (`:188580`).
  [2.5-untested]
- The pipeline (`DamageSystem.ProcessPipeline` `:84290`): `PreProcess`
  (`ConvertDPSToHitDamage`, `CheckForQuickExit`, invulnerability,
  immortality, death checks, `ModifyHitData`: resistances, localized
  damage, `ProcessInstantKill`, dodge, evasion, mitigation), `Process`
  (returns at once on `DealNoDamage`; source, target, global modifiers,
  one-shot protection, then `DealDamages` → `SendDamageEvents`:
  `gameTargetDamageEvent` to the instigator, `gameDamageReceivedEvent` to
  the target), `ProcessHitReaction` (`ReactToHitProcess`), `PostProcess`
  (status effects, returned damage, and **poise**). [2.5-untested]
- Poise is drained in `PostProcess` (`:85800`) only for a player
  instigator with a finisher available: the health attack value times
  `NewPerks.Reflexes_Right_Milestone_3.poise*Multiplier`s, by
  `RequestChangingStatPoolValue(target, Poise, -x, instigator, false,
false)`. It is not gated by `forReal`, so a guest's hit drains its
  proxy's poise. `NPCPoiseListener.OnStatPoolMinValueReached` (`:203306`)
  applies `FinisherActiveStatusEffect` for the local player.
  [2.5-untested]
- `ApplyDamageSingle` (`:219072`) caps a hit at health − 1 for finisher
  grace (`IsFinisherGrace`, player instigator, melee/throwable) and for
  bleeding ticks with `Reflexes_Master_Perk_5`, and zeroes a boss's poise
  then; otherwise a hit taking all health gets `hitFlag.WasKillingBlow`,
  also with `forReal` false. `DrainStatPool` (`:219283`, real damage only)
  keeps health above `AttackData.GetMinimumHealthPercent()` and above
  1 % for god mode `Immortal`. [2.5-untested]
- Non-lethal: `hitFlag.Nonlethal` (22) comes from native code (blunt
  weapons, non-lethal mods); scripts only read it. Human NPCs have the
  defeat mechanic (`SetIsDefeatMechanicActive(Human)`, `:125575`):
  `NPCDeathListener` puts a 0.1 % custom limit on health; reaching it
  marks the NPC for defeat and queues `gamePotentialDeathEvent`;
  `OnPotentialDeath` (`:128692`) applies `BaseStatusEffect.Unconscious`
  when the damage history (`m_receivedDamageHistory`, filled by
  `ProcessDamageReceived` from `gameDamageReceivedEvent`, cleared on a new
  frame's damage) holds a non-lethal hit, then `Defeated`.
  `HitReactionComponent.CanDieCondition` (`:185838`) refuses the kill on a
  non-lethal hit. `ScriptedPuppet.IsUnconscious` / `IsDefeated` read the
  status effects. [2.5-untested]
- Hit reactions: `HitReactionComponent.EvaluateHit` (`:184600`) returns at
  once without a hit shape (`GetBodyPart`: `hitRepresentationResult
.hitShapes[0]`), so a scripted hit with none plays no reaction. The
  shape's `userData` is a `HitShapeUserDataBase` (`m_hitReactionZone`,
  `m_dismembermentPart`, `m_hitShapeType`, `m_hitShapeTag`). The strength
  is the frame damage `NPCPuppet.SetHitEventData` (`:128363`) takes from
  `attackComputed`'s health total times the attack weapon's
  `HitReactionFactor` / `HitWoundsFactor` / `HitDismembermentFactor`
  stats, and zero for a live target with `DealNoDamage`. Dismemberment
  goes through the static script function
  `DismembermentComponent.RequestDismemberment` (`:188532`, a
  `DismembermentEvent` and an audio event; it also buffs the local player
  with `Reflexes_Master_Perk_5`). [2.5-untested]
- Difficulty: `StatsDataSystem.GetDifficulty()` / `SetDifficulty`
  (`:73092`, `gameDifficulty` Easy 0, Hard 1, VeryHard 2, Story 3). On the
  target's side it scales one-shot protection (`ProcessOneShotProtection`
  `:85069`), the fixed share of explosions
  (`ProcessPlayerFixedPercentageOverride` `:85107`) and grenade damage to
  players (`:85250`); story mode (the `story_mode` fact) cuts damage to a
  player to 0.1 % unless `hitFlag.IgnoreDifficulty` (`ScalePlayerDamage`
  `:87494`). NPC damage itself is the attacker's side. [2.5-untested]
- Friendly fire: `CheckForQuickExit` (`:86416`) marks a hit on a friendly
  target `DealNoDamage` + `FriendlyFireIgnored` unless the hit has
  `hitFlag.FriendlyFire`. [2.5-untested]
- `gameDismBodyPart`'s native values are not the scripts' 0..5: `EnumInt`
  of `LEFT_ARM` logged 14, and a thrown body's own dismemberment 7168
  (several parts at once), 2026-11-19. Map by name
  (`TandemOutcomes.PartIndex` / `PartOf`), never `IntEnum` from 0..5.
  [2.5-verified]
- A strike on an NPC the host's damage system flags `DealNoDamage`
  (invulnerable, or friendly-fire ignored) changes nothing: the first
  NPC near the test field (488.85 health) took one strike and then none
  (2026-11-19); the log line now says which check refused. [2.5-untested]

### 13.28 Firing an NPC's shot from a proxy (2026-11-18, scripts only)

Used by `scripts/tandem/Shots.reds` (NPC shots at a guest's V, simulated
by the guest's game); none of it run in game yet.

- `AIWeapon.Fire` (final.reds 173136-173364) is the script entry of every
  NPC shot: it aims (the target's `Head` slot or best targeting component,
  15 cm lower for a player), asks the target's `TargetShootComponent.
HandleBeingShot` (173757) for the miss offset (the player-side "time
  between hits" rules, `coefficientMultiplier` = the AI's tbh), picks the
  attack (`SetAttackBasedOnTimeDilation`, 173366) and calls a native
  `WeaponObject.AI_ShootAt(positionProvider, target, instigator, ammoCost:
Uint16, params, projectilesPerShot: Uint8, charge, opt maxSpread, opt
muzzleOffset)` (54056), then the weapon effects. Its aiming needs the
  owner's senses (`IsAgentVisible`, 173210), which a proxy has off: the
  guest calls `AI_ShootAt` itself, with a static position provider at
  the aim plus the offset, `hitPlaneOffset` = the offset, ammo cost 0.
  [2.5-untested]
- A proxy has no weapon in hand by default; `TandemWeapons.Hold` (the
  transaction system) puts the NPC's weapon record in `WeaponRight`; the
  shot waits up to 0.5 s for `IsAttached()`. [2.5-untested]
- A hit whose instigator is the proxy reaches the guest's own pipeline
  (`DealDamages`) like any NPC hit on V. `CheckForQuickExit` drops it if
  the proxy's attitude to V is friendly (86453). [2.5-untested]

### 13.36 The Relic tree's levers (2026-11-19, read in final.reds, not run)

- The tree is nine `Espionage_*` perks (`gamedataNewPerkType` 71-79,
  `:4056-4064`); only six script sites name one (`:45572`, `:59798`,
  `:204522`, `:219870`, `:224165`, `:250322`). The rest are stat flags set
  by the perks' TweakDB records: `CanUseNewMeleewareAttackSpyTree`
  (`:54661`, `:248568`, `:420484`), `CanPlayerExitCombatWithOpticalCamo` /
  `BlockOpticalCamoRelicPerk` (`:44019-44025`), `CanPlayerDodgeOnDetection`
  (`:39706`). [2.5-untested]
- Three Relic arm-attack effects reach their target with **no
  instigator**: `MantisBladesRelicDismemberment` after a leap
  (`DamageSystem`, `:85964`: target not a player, instigator a player with
  the perk, `JustLeaped`), `GorillaArmsOnePunchNPCMark` and
  `MantisBladesGrandFinaleNPCMark` (`NPCPuppet
.OnApplyRelicMeleewareDamageOnNPCEvent`, `:128082-128103`; the decompiler
  nests the Mantis branch inside the Gorilla one). An
  `ApplyStatusEffectEvent` for them has no `instigatorEntityID`.
  [2.5-untested]
- The Gorilla Arms and Mantis Blades charged attacks queue a new hit of the
  player on their target after a delay
  (`ApplyRelicMeleewareDamageToTarget`, `:552771`, flags `OnePunch` or
  `GrandFinale` and `RelicGoldenNumbers`; `IsCloseEnoughForGrandFinale`
  1.25 m and 3.5 m from the local player): ordinary hits. [2.5-untested]
- The marks act only on a dead, defeated or about-to-be NPC
  (`NPCPuppet.OnStatusEffectApplied`, `:126464-126476`): `OnePunchedMark`
  ragdolls it (`HitReactionComponent.ProcessOnePunchAttackHitImpact`,
  `:186189`, damage history from the last hit's instigator) and sends
  `SetSlowMoForOnePunchAttackEvent` to `GetPlayer` after
  `Items.StrongArms.slowMoDelay`, which sets the `deflect` time dilation
  (`:39668-39679`); `GrandFinaleMark` applies
  `MantisBladesInstantDismembermentSpyBuff` (`:186228`). [2.5-untested]
- Any status effect tagged `Dismember` makes
  `StatusEffectManagerComponent` (an NPC component) queue a
  `ForcedDeathEvent`, cut the head (coarse) and start `blood_onscreen` on
  the **local player** (`:321244-321266`). [2.5-untested]
- Breaches (Vulnerability Analytics): `BreachFinderComponent` is a native
  component **of the player** (`:204383`); it tracks one `BreachComponent`
  on one NPC (`GetTrackedBreachComponent`, `GetTrackedBreachPuppet`). The
  roll, the duration and the cooldown are the player's
  (`NewPerks.CyberwareBreachParams.*`). `TryProcessBreachHit` (`:204452`)
  takes ranged or melee hits, not headshots, needs a weapon and a
  `PlayerPuppet` instigator, and adds `CriticalHit`, `WeakspotHit` and
  `BreachHit`. The breach wears down from the `gameTargetDamageEvent` the
  instigator gets (`OnDamageDealt`, `:204502`: `damage > 0` and the
  `BreachHit` flag). Destroyed, it fires `Attacks.BreachEMPExplosion`
  with the player as instigator and source, electric damage a share of
  the breach's health (`SpawnFinalAttack`, `:204533`), or, with
  `Espionage_Right_Perk_1_1`, `CyberwareBreachStreak` (`:204522`).
  [2.5-untested]
- An NPC's dismemberment tells its attacker with a `DismembermentInstigated`
  event (`HitReactionComponent.NotifyAboutDismembermentInstigated`,
  `:184341`), called right after `DismembermentComponent
.RequestDismemberment` and **whatever that request did**
  (`:185423-185437`, `:185548-185595`, `:185647`, `:185683`): a request we
  refuse still tells. `PlayerPuppet.OnDismembermentInstigated` (`:45544`)
  writes `PlayerPerkData.DismembermentInstigated` and gives the Relic's
  Mantis Blades buff when the weapon is `Cyb_MantisBlades` and the target
  was not dead yet. A request made outside the hit reaction (the
  `Dismember` effects above) tells nobody. [2.5-untested]
- Emergency Cloaking's exit (`:44019-44048`, `:39724-39733`): only while
  `m_inCombat`; `PromoteOpticalCamoEffectorToCompletelyBlocking`,
  `SetInvisible(true)`, `DeactivateThreat(player)` on the hostile NPCs of
  the player's own tracker, then after
  `Items.AdvancedOpticalCamoCommon.exitCombatDelay` (1.5 s)
  `BaseStatusEffect.MemoryWipeExitCombat` on each (no instigator) and the
  sound `ui_gmpl_stealth_avoid_combat`. [2.5-untested]
- An effect tagged `ClearThreats` empties the NPC's whole target tracker
  (`TargetTrackerComponent.ClearThreats`, `NPCPuppet.OnStatusEffectApplied`
  `:126486-126489`), every V in it; `ExitCombatWithPerk` passes
  `MemoryWipeExitCombat` on to its squadmates with the same instigator
  (`:126490-126503`). Which wipes carry which tag is TweakDB. [I]
- The second chance (Sensory Protocol): `CanAvoidCombatWithDodge`
  (`:39705`) is the stat flag, crouching, and not in combat or within
  `AIGeneralSettings.avoidCombatBuffer` of its start. An NPC entering
  combat gives `SecondChancePerkTimeDilation` and queues three
  `DodgeToAvoidCombatEvent`s at 1, 2 and 3 s (`NPCStatesComponent.OnCombat`,
  `:168333-168349`); each succeeds if V just dodged
  (`JustDodgedActiveBuffer`), the NPC's senses do not see V
  (`IsAgentVisible`) and no cooldown runs: `MemoryWipeOnDodge` on the NPC,
  the sound, the dilation removed, `DodgeOutOfSightCooldown` and
  `SecondChancePerkCooldown` on V (`:39682-39696`). [2.5-untested]

### 13.50 Enemy scaling: the stats and how modifiers stack (2026-11-19, read in final.reds, not run)

What `scripts/tandem/Scaling.reds` relies on (`architecture/npcs.md`,
"Enemy scaling").

- **Modifier types** (`gameStatModifierType`, `:510`): `Additive` 0,
  `AdditiveMultiplier` 1, `Multiplier` 2. The game's scripts use a
  `Multiplier` of 0 to switch a stat off whatever else it has
  (`StunApplicationRate`, `:556144`; `RollForPlusOnMaxQuality` on an item,
  `:131085-131092`) and one of `1 / x` to undo a perk's factor
  (`Deceleration`, `:553270-553285`): a `Multiplier` multiplies the stat's
  final value. [R] The whole formula, (Σ additive) × (1 + Σ additive
  multipliers) × Π multipliers, is native. [I]
- **Where the difficulty, the level and the rarity come in**: an NPC's
  stats come from its record's modifiers, mostly curves of its
  `PowerLevel` (`puppet_powerLevelToHealth`; the rarity presets
  `puppet_preset_*_mods` read with its `PowerLevel`,
  `RPGManager.GetRarityMultiplier`, `:35335-35360`); a curve takes an
  optional `gameDifficulty` (`StatsDataSystem.GetValueFromCurve`,
  `:73095-73101`). Our `PowerLevel` modifier (§13.38.1) moves that base;
  a `Multiplier` of ours multiplies the result once. [R] Which NPC stat
  reads the difficulty is TweakDB. [I]
- **The stats** (`gamedataStatType`): `Health` 787 (`:2159`: an NPC's
  maximum health, read as such by `SendDamageRequestToPreventionSystem`,
  `:85856`), `Armor` 33 (`:1405`), `Poise` 1139 (`:2511`),
  `StaggerDamageThreshold` 1480 and `…InCover` 1482 (`:2852`, `:2854`),
  `KnockdownDamageThreshold` 938 and `…InCover` 940 (`:2310`, `:2312`),
  `HitShapeArmor` 820 (`:2192`). Stat pools (`gamedataStatPoolType`,
  `:3602`): `Health` 17, `Poise` 27. [R] That the `Poise` stat is the poise
  pool's maximum is TweakDB (`BaseStatPools.Poise`): `tools/game.sh cmd npc
scale` logs the stat and the pool's maximum side by side. [I]
- **Armour** (`DamageSystem.ProcessArmor`, `:86621`): the target's `Armor`
  (or its `HitShapeArmor`, when a player's hit lands on an armoured hit
  shape and that is more), less the weapon's armour penetration, times
  `StatsDataSystem.GetArmorEffectivenessValue`, divides each damage value
  (never below 1); it runs on the game that computes the target's side of
  the hit: for a guest's hit on a proxy, the guest's, against the proxy's
  stats. [R]
- **Poise** is drained by a player's hit in `DamageSystem` (`:85845`,
  `RequestChangingStatPoolValue` on `Poise`, an amount the attack decides,
  never a share of the maximum): a larger pool takes more hits to break.
  [R]
- **Hit reaction thresholds** (`HitReactionComponent`, `:183465`): the
  component reads the NPC's `Health` **once**, as `m_totalHealth`
  (`GetDBParameters`, `:183600-183603`, a task queued when it is attached,
  `:184409`); the impact, stagger and knockdown thresholds are
  `m_totalHealth × stat / 100` (`SetHitReactionThresholds`,
  `:185085-185110`), the stats followed through a stats listener
  (`:187866-187876`). A health change later reaches only its current health
  (`NPCHealthListener`, `:187800-187805`). So a `Health` modifier added
  after the attach leaves the thresholds in points as they were; ours on the
  threshold stats is ×poise × unscaled health ÷ `m_totalHealth`, read
  through an added method (`TandemTotalHealth`). [R] The wound,
  dismemberment and defeat thresholds are shares of the same total (`:183629-183750`):
  unscaled, as vanilla's. [R]
- **Pools** (`StatPoolsSystem`, `:83541-83577`): `GetStatPoolValue(…,
perc)` and `RequestSettingStatPoolValue(…, perc)` read and set a share;
  `GetStatPoolMaxPointValue` the maximum; `IsStatPoolAdded`. A pool's own
  answer to its maximum changing is native: we set the share back. [R] / [I]
- **Bosses and named enemies**: `ScriptedPuppet.GetNPCRarity()` (native,
  `:19424`), `gamedataNPCRarity` (`:4950`: Boss 0, Elite 1, MaxTac 2,
  Normal 3, Officer 4, Rare 5, Trash 6, Weak 7), `IsBoss` (`:20825`). No
  separate "named" flag in the scripts: a named enemy is a record of its
  own, usually Elite, Officer or Boss. [R]

### 13.60 Breach Protocol: where a breach's outcome becomes effects (2026-11-19, read in final.reds, not run)

What tandem's Breach Protocol between players (`architecture/devices.md`,
"Breach Protocol") rests on. Line numbers are `final.reds` of 2.50.

- **Every breach ends in one event.** The minigame's end queues
  `AccessPointMiniGameStatus{minigameState}` (a native event, `:215004`)
  for the entity named by `NetworkBlackboard.DeviceID`
  (`NetworkInkGameController.CloseGame`, `:481325-481336`; the shipped
  screen is native, `gameuiHackingMinigame*`, inferred to do the same).
  The won programs are on the `HackingMinigame` blackboard,
  `ActivePrograms` and `ActiveTraps` (`array<TweakDBID>` variants,
  `:47186`), written before the event. A mod that skips the minigame
  (AccessPointSkip: `Device.PerformDive` wrapped) sets that blackboard and
  queues the same event: hooking the event covers it. [2.5-static]
- **Its handlers.** `Device.OnAccessPointMiniGameStatus` (`:100932`; the
  access point's override calls super, `:316738`) →
  `ScriptableDeviceComponentPS.HackingMinigameEnded` (`:32864`) →
  `SetMinigameState` (persistent `m_hackingMinigameState`, `:29208`) and
  `FinalizeNetrunnerDive` (`:32888`) → `ResolveDive` (`:32822`):
  `SetExposeQuickHacks` (with `isRemote` from
  `NetworkBlackboard.RemoteBreach`) to the device's backdoor access point,
  or, a remote breach of a device with no backdoor, to every one of its
  access points (`GetAccessPoints`, `:29104`). A failure raises the
  security system's alarm with the local player as culprit (`:100941`).
  The NPC's handler, `ScriptedPuppet.OnAccessPointMiniGameStatus`
  (`:23041`), asks its `PuppetDeviceLinkPS` (`AcquirePuppetDeviceLink`
  by entity id) for `PerformNPCBreach` (`:113261`): an `NPCBreachEvent` to
  its parent link, passed on to the access points
  (`CommunityProxyPS.OnNPCBreachEvent`, `:208784`), whose
  `OnNPCBreachEvent` (`:119726`) breaches and refreshes the network, or
  counts a failed attempt and alerts its NPCs. An NPC with no link (a
  spawned one, a proxy) does nothing there. [2.5-static]
- **Programs become effects in `AccessPointControllerPS.RefreshSlaves`**
  (`:119138`), reached from `OnSetExposeQuickHacks` (`:119753`) and
  `OnNPCBreachEvent` through `RefreshSlaves_Event` (`:113014`, the lazy
  children). It reads the blackboard **of the game it runs on**: loot
  (`NetworkDataMineLootAll*`, `NetworkLootQ003`, `minigame_v2.FindAnna`'s
  fact), then `ProcessMinigameNetworkActions` (`:119626`) for the access
  point and each child, and `SetExposeQuickHacks` to each child;
  `RewardMoney` (`:119451`, once per network: `m_moneyAwarded`, from the
  local player's cyberdeck quality) and `RPGActionRewards.Hacking`. The
  money and the XP go to `GetPlayerMainObject`. [2.5-static]
- `ProcessMinigameNetworkActions`: traps first (`MinigameTraps.MaterialBonus`:
  a material to the local player; `IncreaseAwareness`: a
  `SetDetectionMultiplier` of 10 to the device's `SensorDevice`), then each
  program whose `<record>.targetClass` CName is the device's class or
  `None`: the device's own minigame action of that name
  (`GetMinigameActionByName`, `:30113`), else a bare `PuppetAction` set up
  on it, `RegisterAsRequester(device)`, `SetExecutor(GetPlayer)`,
  `SetObjectActionID(program)`, `ProcessRPGAction`.
  `FilterRedundantPrograms` keeps `NetworkTurretFriendly` over
  `NetworkTurretShutdown`. [2.5-static]
- **NPCs' daemons**: `ScriptedPuppetPS.OnSetExposeQuickHacks` (`:25602`)
  reads the same blackboard and runs each program its character record
  lists (`ObjectActions`) as a `PuppetAction` from `GetPlayerMainObject`;
  `MinigameTraps.SquadBuff` puts `MinigameAction.BuffDamageReductionMinigame`
  on it; `NetworkLootShard`, `NetworkLootMaterials`, `NetworkLootMoney`
  pay the local player; perks of the local player read the program count
  (`ThreeOrMoreProgramsMemoryRegPerk`, `MinigameNextInstanceBufferExtensionPerk`).
  Daemon effects seen in scripts: `MinigameAction.ICEBrokenMinigameMinor`,
  `…Medium`, `…Major`, `…Placide` (`:12254`), `VulnerabilityMinigame`
  (`:85452`). Whether any of them carries the `Quickhack` gameplay tag is
  TweakDB. [2.5-static]
- **Running a daemon from someone else**: `BaseScriptableAction
.ProcessRPGAction` (`:26605`) pays the executor's cost unless
  `SetCanSkipPayCost(true)` (`:27838`, `CanSkipPayCost` `:26943` reads the
  executor as a `PlayerPuppet`); `CompleteAction` gives the record's
  `Rewards` (to the requester's stats) and quickhack XP to the executor as
  a `PlayerPuppet` (none for a puppet). [2.5-static]
- **A second breach is the game's to refuse**: the jack-in is offered while
  `!WasHackingMinigameSucceeded()` (`:29580`, `:98834`, `:32689`), which
  reads `m_hackingMinigameState`, not the network's `m_isBreached`;
  `IsBreached` prereqs (`:310042`) and the device's `IsBreached`
  (`:29052`: any of its access points `IsNetworkBreached`) lock the
  quickhack. `BreachAccessPointEvent` (`:119812`) sets `m_isBreached` and
  exposes the access point's quickhacks, nothing else;
  `ResetNetworkBreachState` undoes it. An `@addMethod` on
  `ScriptableDeviceComponentPS` can set `m_hackingMinigameState`
  (protected). [2.5-static]
- **Trap: `SetExposeQuickHacks` on an access point runs `RefreshSlaves`**
  (`OnSetExposeQuickHacks` → `RefreshSlaves_Event`): the daemons of
  whatever the local blackboard last held, and `RewardMoney` to the local
  V if the network never paid. Never send it to an access point to say
  "exposed"; `BreachAccessPointEvent` does that. [2.5-static]

To verify in game (none has run):

1. The shipped breach screen queues `AccessPointMiniGameStatus` with the
   blackboard written first (the hook reads it in the event's handler).
2. A daemon run on the host from a guest's puppet (`SetExecutor(puppet)`,
   `SetCanSkipPayCost`): a camera shuts down, a turret turns friendly to
   the players, an NPC gets its ICE broken; nothing is paid by the host's V.
3. Whether the Breach Protocol quickhack is offered on a proxy (it has no
   device link: `SQUAD_NETWORK`), and which effects it leaves there.
4. The daemon effects' tags, so the list in `Breach.reds`
   (`IsDaemonEffect`) can be the record's instead.
5. The held outcome (`Breach.reds`, the host's grant decides the payout):
   - `Device.OnAccessPointMiniGameStatus` (`:100932`) is all of the game's
     handling: `HackingMinigameEnded` (`:32864`: `SetMinigameState`, then
     `FinalizeNetrunnerDive`, `:32888`, which runs `ResolveDive` on a win
     and always `ActionToggleNetrunnerDive(true)`, the dive's end). The
     rewards are paid from `ResolveDive` → `SetExposeQuickHacks` →
     `AccessPointControllerPS.RefreshSlaves` (`:119138`). An NPC's
     (`ScriptedPuppet`, `:23041`): `PerformNPCBreach` (`:113261`) to its
     access points, then the `NetworkBreach` time dilation is unset.
     [2.5-untested]
   - Handled with `HackingMinigameState.Unknown`, neither branch runs: the
     dive ends, nothing is breached, alerted or paid _(inferred from the
     code above; to verify: V leaves the personal link's workspot)_. Nor
     does anything a quest reads of a win (the device's
     `WasHackingMinigameSucceeded`, `SucceedGameplayObjective`, the quest
     daemons of `RefreshSlaves`): a refusal is no longer handled so
     (devices.md, "Breach Protocol").
   - To verify: holding the handler one ping (the wrap returns without
     calling it, the tick calls the entity's handler directly) leaves no
     visible stall after the minigame's own end screen; the direct call of a
     `cb` from an added method reaches `AccessPoint`'s override
     (`:316738`, the lights).

### 13.75 A status effect's look, without its gameplay (2026-11-19, read in final.reds, not run)

- **Where a status effect names its look.** `StatusEffect_Record` has
  three lists for it (`:18188-18271`): `VFX()` and `SFX()`, each of
  `StatusEffectFX_Record` (`Name()`, `ShouldReapply()`, `:203977`), and
  `Packages()` of `GameplayLogicPackage_Record`, whose `Effectors()` are
  `Effector_Record`s naming their script class (`EffectorClassName()`,
  `:17453`); each effector reads its own fields from TweakDB in its
  `Initialize` (`record + t".field"`). `UiData()` is the buff bar's icon
  and text, no look. [2.5-untested]
- **How the game plays it on any character.** `GameObject
.OnStatusEffectApplied` (`:12246`) runs `StartStatusEffectVFX`
  (`:12262`: `GameObjectEffectHelper.StartEffectEvent(this, name)` for each
  VFX, on a new application or when `ShouldReapply`) and
  `StartStatusEffectSFX` (`:12274`: `GameObject.PlaySound`);
  `OnStatusEffectRemoved` breaks the loops (`BreakEffectLoopEvent`,
  `:12291`) and stops the sounds on the final removal. A defeated NPC
  keeps them (`CacheFXOnDefeated`, `:465043`, then
  `RemoveCachedStatusEffectFXEvent`). The names resolve in the entity's own
  effect lists (`entEffectSpawnerComponent`s; V's `fx_status_effects`), so
  one name can be a body effect on an NPC and a screen effect on V
  (`BaseStatusEffect.Burning`'s `status_burning`: the modding wiki's
  "creating custom FX" guide). [2.5-untested]
- **The visual effectors.** `PlayVFXEffector` (`:307141`): `vfxName`
  started on `ActionOn`, broken on `ActionOff`/`Uninitialize`, or started
  only then with `startOnUninitialize`; `fireAndForget` starts it again on
  each repeat. `ApplyShaderEffector` (`:299449`: `overrideMaterialName`,
  `overrideMaterialTag`, `applyToOwner`, `applyToWeapon`) and
  `ApplyShaderOnObjectEffector` (`:299350`: the same on its
  `applicationTarget`, `overrideMaterialClearOnDetach`) both create a
  static game effect (`GameEffectSystem.CreateEffectStatic(name, tag,
owner)`, `:53063`), set `EffectSharedData.enable` and `.entity`, and
  `Run()` it; off is the same with `enable` false. Every other effector is
  gameplay (stats, damage, AI, vision blockers such as
  `AttachOpticalCamoVisionBlockerEffector`, `:249803`). [2.5-untested]
- **The player's own records.** Effects on V are often separate records
  from an NPC's for the same thing: a hit's status effects on a player are
  `PlayerBleeding`, `PlayerBurning`, `PlayerPoisoned`,
  `PlayerElectrocuted`, on an NPC `Bleeding`, `Burning`… (`:85994-86038`);
  an NPC's burning spreads to V as `PlayerBurning` (`:21039`). A puppet
  (`player_*_tpp.ent`, `tweaks/tandem/puppet.tweak`) is V's own template,
  so V's records' names are the likeliest to resolve on it; whether they
  give a body effect there is to see. [to-see]
- **Camo is tagged** `CamoActiveOnPlayer` on a V (`:269230`) and `Cloak`
  on an NPC (`NPCPuppet.OnStatusEffectApplied`, `:126484`: removes its
  sense mappin; `:127055` puts it back). [2.5-untested]
- Tandem (presence.md, "Status effects"): a V's records that show (VFX, or
  a visual effector) travel as `StatusVisuals`; the partner's game plays
  them on the puppet by these same calls, never applying the effect.
  [2.5-untested]
- **The game's soft slow-motion cue** (for a V another V's bubble slows,
  time.md): the Focus perk, when it slows time a little, starts
  `cool_perk_focused_state_fullscreen` on V with
  `time_dilation_focused_enter` (`AimingStateEvents`, `:542843-542849`;
  Deadeye's reload the same, `ReloadEvents`, `:547592-547596`) and ends
  with `BreakEffectLoopEvent` and `time_dilation_focused_exit`
  (`PlayerPuppet`, `:44513-44514`; `:547671-547673`). A Sandevistan's own enter has no screen effect in the
  scripts (its camera curve `Sandevistan` and a Razer Chroma animation,
  `:524139-524146`; its look is `SandevistanPlayerBuff`'s, applied by the
  cyberware); Berserk plays `slow` (`:224030`). [2.5-untested]

### 13.151 Dual wielding (akimbo): two weapons, two state machines, what tells them apart (2026-11-22, 2.50 scripts read, not run in game)

Source: the game's own 2.50 bundle decompiled (`tools/scripts-decompile.sh`,
`~/.cache/tandem/ref/gamescripts/game/final.reds`; lines below are that
file's, `:N`). The public dump (`vanilla/final.reds`) predates patch 2.4
and has none of it but the NPC record field `DualWieldShootingStyle`.
Everything here is [2.5-untested]: read, compiled against (`task
scripts:check`), never run.

- **What can be paired.** `gameItemData.CanDualWield(owner)` (`:38607`):
  the item has the tag `DualWield` and the owner bought the perk
  `gamedataNewPerkType.Cool_Central_Milestone_2`; an item also tagged
  `QuestPreventDualWield` needs its record's `QuestFactPreventDualWield`
  fact above 0. The tags have names in scripts
  (`RPGManager.GetDualWieldWeaponTag`, `GetQuestPreventDualWieldWeaponTag`,
  `:59435`); `WeaponObject.WeaponHasTag` reads the weapon record's tags
  (`:59084`). Which records carry `DualWield` is TweakDB's (not read here:
  the patch notes say pistols and revolvers).
- **Where the second weapon lives.** The weapon equipment area has six
  slots: 0-2 the right hand's, 3-5 the left's, paired by
  `EquipmentSystemPlayerData.GetOppositeWeaponSlotIndex` (0↔3, 1↔4, 2↔5;
  `IsLeftWeaponSlotIndex`, `:87204-87229`). `EquipWeapon` puts a pairable
  weapon in the slot opposite an active pairable one (`:84646`). In the
  hands: `AttachmentSlots.WeaponRight` and `AttachmentSlots.WeaponLeft`
  (`GameObject.GetRightActiveWeapon`, `GetLeftActiveWeapon`, `:12210`); the
  left placement is the item record's second `PlacementSlots` entry
  (`EquipmentSystem.GetPlacementSlot(item, isLeftHandWeapon)`, `:55756`).
  The arm launcher also sits in `WeaponLeft` (`LeftHandCyberware`
  transitions' `GetLeftHandWeaponObject`, `:282676`): a left item is not
  always a second gun.
- **The game's own test of "two weapons in hand".**
  `GameObject.GetDualWieldWeaponNames` (`:12217`, telemetry): both slots
  hold a `WeaponObject`, not the same one, both `WeaponHasTag(n"DualWield")`.
  `DefaultTransition.HasDualWeaponEquipped` (`:235131`): right and left both
  equipped. `GameObject.IsDualWielding(object)` (`:12230`) reads the
  `PlayerStateMachine` blackboard's `IsDualWielding` (a Bool, 2.50 only),
  which the left hand's equipment states write (`EquipCycleInitEvents`,
  `:539003`; `UnequippedEvents`, `:537813`, `:537825`): a player's state machine only, nothing a
  puppet NPC has.
- **Equipping.** `EquipmentSystemPlayerData.RefreshCurrentItems`
  (`:84919`) sends the equipment state machine a request per hand
  (`SendPSMWeaponManipulationRequest`, instances `RightHand` and
  `LeftHand`, `:87484`), of type `EquipmentManipulationRequestType.DualEquip`
  (3) when both are valid. The upper body state machine has a `dualWield`
  state (`DualWieldDecisions` / `DualWieldEvents`, `:542103-542161`:
  `PlayerStateMachine.UpperBody` = 7, `gamePSMUpperBodyStates.DualWield`).
- **Animation switches.** On the body: the animation wrapper `dual_wield`
  (`AnimationControllerComponent.SetAnimWrapperWeight(owner, n"dual_wield",
1.0)`, with the blackboard flag, `:539004`; 0 on unequip, `:537814`), the
  equip event's `weaponEquipAnimFeature.dualWield` and
  `AnimFeature_LeftHandAnimation.lockLeftHandAnimation = true` (`:528411-528425`).
  On the weapons: `AnimationControllerComponent.RefreshDualWieldAnimWrapperWeight(owner)`
  (`:57750`) sets `RightHand` 1 / `LeftHand` 0 / `dualWield` 1 on the right
  weapon and `LeftHand` 1 / `RightHand` 0 / `dualWield` 1 on the left when
  both are held, all 0 otherwise; **`ScriptedPuppet` calls it from
  `OnItemAddedToSlot`, `OnItemRemovedFromSlot` and
  `OnItemVisualsAddedToSlot`** (`:23422-23464`), so an NPC body given two
  weapons gets the weapons' wrappers without us. While dual wielding the
  aim feature is not pushed to the weapon (`:543920`) and the zoom is the
  stat `DualWieldZoomLevel` (`:50191`).
- **One weapon state machine per weapon.** A `WeaponTransition`'s
  `scriptInterface.owner` is its weapon (`GetWeaponObject`, `:285729`); its
  instance is named `WeaponRight` or `WeaponLeft`
  (`IsRightWeaponLogic` / `IsLeftWeaponLogic`:
  `stateMachineInstanceData.referenceName`, `:285910`). So
  `ShootEvents.OnEnter`, `ReloadEvents.OnEnter/OnExit`, `QuickMeleeEvents`,
  the charge states and their parameters (`RightShootingSequence.*` /
  `LeftShootingSequence.*`, `:285429`…) all run per hand, and each weapon
  has its own shared blackboard (`ChargeStep`). The animation events are
  the hand's: `RightShoot` / `LeftShoot` (`:549525`), `RightReload` /
  `LeftReload`, `EndRightReload` / `EndLeftReload`, `reload_mask` 0 / 1
  (`:548804-548809`), `RightCycleRound` / `LeftCycleRound`.
- **Which hand fires.** A `Shoot` state machine writes
  `PlayerStateMachine.ShootState` (`gamePSMShootStates`: Idle 0,
  RightWeapon 1, LeftWeapon 2, BothWeapons 3, the Valentinos' frenzy 4-6;
  `RightWeaponEvents`, `LeftWeaponEvents`, `:522592`, `:522720`); a weapon's
  machine fires only when the state names it (`WeaponTransition.ShouldShoot`,
  `:285644`). Both read the one `RangedAttack` input.
- **Per-hand events elsewhere.** `ForceResetAmmoEvent.SetIsLeftHandWeapon`
  (`ReloadWeaponEffector` queues one per hand, `:305051`);
  `WeaponEquipEvent.isLeftWeapon` (`:528420`); telemetry's
  `LogWeaponAttackPerformed(weapon, leftHandWeapon, rightHandWeapon)`.
- **NPCs had two weapons before.** `AISubActionShootWithWeapon_Record.DualWieldShootingStyle`
  (`Sequence`: the weapons fire in turn, `:417661`) is in the older dump
  too; `ScriptedPuppet.GetWeaponLeft` exists for it.

What tandem does with it: `docs/architecture/players.md`, "Dual wielding".
To check in game: that `AddItemToSlot(puppet, WeaponLeft, …)` takes a
pistol on the puppet's body (its record's slots are Panam's), that the left
weapon sits right in the hand, that the `dual_wield` wrapper changes
anything on a body whose pose is streamed, and which records carry
`DualWield`.

### 13.195 The arm Projectile Launch System: its item, its rounds, how a round is fired (2026-11-30, 2.50 scripts and tweakdb read, not run)

Source: `final.reds (2.50)` (`tools/scripts-decompile.sh`) and the game's
`r6/cache/tweakdb_ep1.bin` read offline (flats by TweakDBID). [2.5-untested].

- **The arm** is `Items.ProjectileLauncher` (`Cyberware`, equip area
  `ArmsCW`, `placementSlots` `WeaponLeft`, `RightArm`; entity
  `a0_006__launcher_ent_ep1`; tag `DoNotRegenerateOnPartChange`). V draws it
  into `WeaponLeft` (`EquipmentManipulationAction.RequestLeftHandCyberware`;
  `GetRequestSlotFromItemID`, `:88168`: a `Cyb_Launcher` goes left). It has
  **no `projectileTemplateName`**: naming it as the round spawns nothing.
- **The round is a part** of the arm, in `AttachmentSlots.ProjectileLauncherRound`:
  the arm's `slotPartListPreset` installs `Items.ExplosiveDamageRound`; its
  `slotPartList` offers `Items.ExplosiveDamageRound`, `ThermalDamageRound`,
  `ChemicalDamageRound`, `ElectricDamageRound` and two unnamed here. Each
  round: `projectileTemplateName` `launcher_round`, `attack` /
  `secondaryAttack` / `relicAttack` (`Attacks.MissileProjectile`,
  `…Charged`, `…GigaChadRelicCharged` for the explosive), `startVelocity`
  (80 explosive, 60 others), `startVelocityCharged`, `lifetime`,
  `quickActionlaunchMode` / `chargeActionlaunchMode` (`Tracking`),
  `collisionAction(Charged)`, `detonationDelay`, `maxBounceCount`.
- **Firing** (`LeftHandCyberwareHelper.DetachProjectile`, `:282740`): reads the
  arm's installed round (`ItemModificationSystem.GetAllSlots`, slot
  `ProjectileLauncherRound`), its `projectileTemplateName`, and queues a
  `gameprojectileSpawnerLaunchEvent` (that template) **on the arm's item in
  `WeaponLeft`** (`ProjectileLaunchHelper.SpawnArmsLauncherProjectileWithRotation`,
  `:180036`, or `SpawnProjectileFromScreenCenter`).
- **The projectile** (`ProjectileLauncherRound`, `:179365`) reads every
  parameter from the round installed on its weapon **on its owner**
  (`SetCurrentlyInstalledRound`: `GetAllSlots(m_user, m_weapon)`), so a
  copy launched from a puppet's arm flies as the round installed on the
  puppet's arm. Changing that part is `TransactionSystem.ForcePartInSlot(obj,
arm, round, ProjectileLauncherRound)` (what `ItemModificationSystem.InstallItemPart`
  does, `:83581`).
- **Trap for copies**: its action (quick / charged), hence its attack record,
  speed, launch mode and collision, comes from the **local player's** PSM
  blackboard (`ProjectileHelper.GetPSMBlackboardIntVariable`:
  `GetLocalPlayerMainGameObject`, `LeftHandCyberware` 8 quick, 9 charged),
  read in `OnProjectileInitialize` (`SetProjectileLauncherAction`) and
  `GeneralLaunchSetup`. On another game the copy gets `None`: speed −1, no
  attack record. A copy must have `m_actionType` set from the thrower's word
  (`proto::kThrowQuick` / `kThrowCharged`, unused by the scripts so far) before
  its `OnShoot` runs, then `SetCollisionAction` again.

- `ELauncherActionType` is `QuickAction` 0, `ChargeAction` 1, `None` 2
  (`:10937`); `SetCollisionAction` (`:179460`) reads it, so it is called
  again after the action is set. A copy's `OnCollision` still reads the
  local player's PSM for the charged knockdown (`:179618`).
  `ForcePartInSlot(obj, itemID, partItemID, slotID) -> Bool` (`:58717`),
  `HasItem`, `IsSlotSpawningItem` (`:58625`, `:58677`) as named.

tandem (`Throws.reds`): our V's round says its action
(`TandemActionFlags`: `kThrowQuick` / `kThrowCharged`); a copy waits for
the arm in the puppet's `WeaponLeft` to finish spawning, gives the puppet
the thrower's round and forces it into the arm's slot unless installed
(`LauncherArm`, `InstalledRound`), spawns the round's template, and its
`OnShoot` / `OnShootTarget` take the thrower's action first
(`TandemCopyAction`).

To check in game: whether `GiveItem(ItemID.FromTDBID(Items.ProjectileLauncher))`
on a puppet installs the preset round, and that `ForcePartInSlot` takes the
round given to the puppet (`combat-throw-launcher`).

### 13.197 An NPC's shot at a point; melee NPCs that taunt at a puppet (2026-12-01, 2.50 scripts and the b29 two-game logs read, not run)

Source: `final.reds (2.50)`; the logs of boss-placide, boss-pl-droid,
boss-sasquatch, boss-animals, boss-oda and pair-combat-target (b29, host
instance a, partner c).

- **A shot with no target.** `AIWeapon.Fire` (`:157787`) with `target`
  unset aims at `targetPosition` through a static position provider
  (`:157868`): no `HandleBeingShot`, so no time between hits. The AI's
  shooting action fills `target` from its target record
  (`AISubActionShootWithWeapon` `Update`, `:417686`, `AIActionTarget.Get`):
  a position-type record (`AIActionTarget.GetPosition`, `:116478`) gives a
  point and no object. Placide's Tactician shotgun and the Defender droid
  fire so: the host announced nothing (`Shots.Announce` needed a target),
  none of its rounds reached the puppet (no `enters the pipeline`), and the
  partner's cosmetic copy of the shot, at the same point, hit the partner's
  V as the proxy's own hit (type 10, dropped). Such a point is the combat
  target's position (the `CombatTarget` behaviour argument, read as
  `Reactions.reds` does): `combat::AimOf` takes the shot as at it within
  3 m (`TandemShots.AimOf`). [2.5-untested]
- **Melee NPCs that stand and taunt.** On the game that runs them, the
  sixth-street knife hooligan
  (`Character.rcr_sixthstreet_hooligan_melee1_knife_wa`), Sasquatch and the
  animals' boss hold the partner's puppet as their combat target (high
  level Combat) and cycle their upper body between Normal (6) and Taunt
  (10) about every 1.5 s; the hooligans never move (their distance to the
  host's V the same to 1e-6 for 30 s, 4–5 m from the puppet). Sasquatch
  and the animals' boss attack once on arrival (Attack, 2: a grab, which
  puts the partner's V in workspot 0x511d8ea2cd40c016 on its own game), then
  taunt: the same on 2026-11-29, before the puppet had a workspot
  component. Oda (a katana, dashes) 3 m from the puppet attacks every
  second or two and lands (type 12 `enters the pipeline`). The hooligans'
  senses read the puppet at detection 0, `IsAgentVisible` false, while
  facing it 4–5 m off (the partner's V had been downed and revived in the
  scenario's guns phase); the bosses' read 100 and true. On 2026-11-29
  10:25 the same hooligans reached the partner's V and downed it. No script
  decides a melee NPC's approach or its taunt (behaviour trees); what a
  script can read is the navigation's answer (its path from the NPC to the
  body, `AINavigationSystem.CalculatePathForCharacter`; the navmesh under
  the body, `FindPointInSphereForCharacter`; the body's last navmesh point,
  `gamePuppet.GetLastValidNavmeshPoint`) and the NPC's movement policies
  (`MovePoliciesComponent.IsPathfindingFailed`, `HasLineOfSightFailed`,
  `IsConstrainedByRestrictedArea`, `IsPausedByDynamicCollision`,
  `GetDistanceToDestination`, `:181090`). The owner's `npc hostile`
  report now says them for each V (`npc hostile: reach player N, …`,
  `TandemThreats.ReachLine`). To learn: whether the path to the puppet
  fails (vanilla's melee NPCs taunt at a V they cannot reach) or the
  approach waits on something else (the unseen puppet's tracked position,
  a ticket). [native]
- **Not the approach (b30, the reach lines).** Every report of every melee
  NPC held a path to the puppet (3 to 11 points, on its navmesh, the
  body's last navmesh point within 1 m) and no movement policy failing,
  0 m left to its destination: it stands where its navigation sent it,
  the knife gangers 10 m from the puppet, Sasquatch and the animals' boss
  1.25 m from it, and taunts there. What holds the blow back is the
  attack's choice, not the walk. The gangers again read the puppet at
  detection 0, not visible (its V down and up in the guns phase, the
  blocking camo flag sent and cleared, 0.9 visibility both times);
  Sasquatch at 100, visible. Sasquatch's one attack is its grab, a scene
  (`scene: actor 217 joins` on the partner, the partner's V in workspot
  0x511d8ea2cd40c016 for 12.8 s while the puppet plays it on the host):
  its blows landed on the partner as the proxy's own (types 2, 3, 12,
  dropped) and none entered the pipeline on the host's puppet. The
  report now says whether the puppet's grafted visible object is on
  (`its visible object on`). [2.5-verified] for the reach and the grab
  scene, the cause of the taunt open
- **Settled (2026-12-05 and 12-06, in game, main of those days).** The
  taunt was the puppet unseen: vanilla switches its grafted visible
  object off (§13.206, now held on: `combat::PuppetSeen`), the AI's
  player-only conditions refused it (§13.208) and our NPCs' senses did
  not trace it past their tick distance from our V (§13.232). With
  those, pair-combat-target (the knife gangers' blows on the partner's
  V), boss-sasquatch and boss-animals passed (`~/.cache/tandem/passes.txt`,
  2026-12-06). [2.5-verified] on 2.50, not run on 2.51
- **Placide's and the droid's rounds (b30).** Still announced neither
  way: no `shots:` line on the host after #387, and 44 (Placide) and 112
  (droid) of the proxy's own type-10 hits dropped on the partner. Shots at
  a point that is at nobody now say why once (`shots: a shot of ours at a
point is at nobody`: no combat target, no point, or how far).
  [2.5-untested]

### 13.199 Bosses against a puppet, read off the b32 logs (2026-12-05, 2.50 scripts and the b32 two-game logs read, not run)

Source: `final.reds (2.50)`; boss-placide, boss-pl-droid, boss-chimera,
boss-sasquatch, boss-animals and pair-combat-target of b32 (main
fa57d25d, host instance a, partner c).

- **Placide's and the droid's shots name a target that is no puppet.**
  The host's NPC fires (its cosmetic `NpcShot` reached the partner: the
  proxy's pellets, 3 to 5 type-10 hits every ~6 s, dropped there), so
  `AIWeapon.Fire` ran on the host and `TandemShots.AimOf` with it; yet
  neither `announce`, `not announced` nor `at nobody` was said. The one
  silent path: `target` set (`combat::AimOf` Named) to an object that
  `PlayerOfPuppet` does not know. The AI fills `target` natively
  (`AISubActionShootWithWeapon.Update`, `:417686`, `AIActionTarget.Get` →
  `TweakActionSystem.EvaluateActionTargetAll`); one of its target kinds is
  `gamedataAIActionTarget.Player` (26, `:5154`), the local V. Which object
  it was is now said once (`shots: a shot of ours names …`, our V or the
  object's class and id, its distance from the puppet).
  [2.5-untested]
- **Chimera's every shot at the partner aimed to miss.** 3 shots fired
  from the proxy, `0 let land`, the host's decision tbh 1 each time; the
  host's senses read the puppet at detection 100 but `visible false`.
  `TargetShootComponent.GetVisibilityCoefficient` (`:158474`) is 0
  without continuous line of sight (`GetContinuousLineOfSightToTarget`,
  native), and `TandemShouldHitAsPlayer` then refuses every hit, as
  vanilla does for an unseen V. The gate that refused is now said once
  (`shots: npc N's shots at player P aimed to miss by …`). [2.5-untested]
- **Sasquatch repeats its grab without one landing.** On the host its
  upper body goes Normal → Taunt every 1.4 s with the voice `Grab` and
  `BaseStatusEffect.Invulnerable` for 1 s (its grab wind-up), 1.27 m from
  the puppet, detection 100, visible, for 40 s; one scene cast took it in
  for 10 s (`scene: play 14 has 2 actor(s)`: the host's V's own
  background scene, the host sample counts only our V's play), and the
  partner saw no hit at all, not even the proxy's own. The animals' boss
  taunts (6 ↔ 10 every ~1 s) while its proxy's type-12 blows land on the
  partner's V and are dropped. [2.5-untested]
- **What may hold such attacks back.** Behaviour-tree conditions read the
  target's class: `IsTargetObjectPlayer` (`:463435`) answers
  `targetObject.IsPlayer()`, false for a puppet (an `NPCPuppet`); the
  sense component starts detecting a non-player target unless it is the
  player's companion (`SenseComponent.ShouldStartDetecting`,
  `ShouldIgnoreIfPlayerCompanion`, `:139271`, `:139478`: a puppet is no
  follower). Whether the taunting NPCs' trees ask `IsTargetObjectPlayer`
  about the puppet is now said once per condition node (`threats: npc N's
behaviour asks whether its target is the player`). [2.5-untested]
- **pair-combat-target's b32 failure was the partner's health.** The
  partner's V read 0 health points before the guns phase (and in
  pair-blade-deflect), standing: an earlier `god on` kept it up at 0, and
  a partner's test reset is solo, which healed nothing. The solo reset now
  takes the god mode off and heals. [2.5-verified] for the readings

### 13.201 A non-lethal last blow is a knock-out; arm strikes on proxies (2026-12-02, 2.50 scripts and the b32 logs read, not run)

Source: `final.reds (2.50)`; the logs of pair-arms, arms-guest and
pair-blade-deflect (b32, host instance a, partner c; arms-guest also b30).

- **The bleed tick is non-lethal.** The mantis blades' bleed ticks on a
  proxy (`Attacks.PhysicalDamageOverTime`, type 2, zone 255) carry
  `hitFlag.Nonlethal` on the striker's own game (strike flags 16). Its
  last one took a ganger's last 9.8 points: the partner's game showed a
  kill (`died by our hit (ahead of the host)`), the host's NPC went
  unconscious (`knocked out (by player 5)`), and the partner, holding the
  proxy for dead, brought it back standing 1.5 s on. [2.5-verified]
- **Why: the defeat mechanic.** `NPCPuppet.OnPotentialDeath` (`:109543`):
  with `IsDefeatMechanicActive` (`:107145`, off when the record's
  `DisableDefeatedState`), an NPC not `IsAboutToDie` gets
  `BaseStatusEffect.Unconscious` when any hit in its damage history is
  non-lethal (`SearchForNonlethalFlag`, `:109599`; a fist fight gives
  `DefeatedWithRecover`), else `Defeated`; `CanDieCondition` (`:172829`)
  keeps such a hit from killing. The guest then predicted a kill only for
  a lethal last blow (`combat::LastBlowOf`; since 2026-12-05 none at all,
  the last item), and a knock-out the owner said of a kill shown first got
  a new body lying unconscious (npcs.md,
  "Outcomes"). With `UnconsciousImmunity` above 0 a non-lethal last blow
  gives `Defeated`, not `Unconscious` (`OnPotentialDeath`, `:109543`):
  alive, its proxies lie limp (`NpcHealth` `kNpcDefeated`). Applying
  `Defeated` sends `DefeatedEvent` (`HandleDefeated`: the killer's reward,
  `OnIncapacitated`); `Unconscious` and `DefeatedWithRecover` only mark
  the puppet (`OnStatusEffectApplied`). [2.5-untested]
- **The blade's deflected bullet is named.** The deflect's strike reaches
  the host's NPC with `Attacks.Reflexes_Right_Milestone_2_Deflect`
  (`ParryDeflect` after a parry, `:177891`): logged as
  `<TDBID:B9A3B53E:2A>` until our names table had it. [2.5-verified]
- **The mantis blades' charged swing is named.** Its strike carries
  `MantisBladesAttacks.MantisBladesStrongAttack1` (the partner, with CET's
  names, logged it; its CRC-32 and length are the host's
  `<TDBID:E760339E:2D>`, pair-arms 2026-12-05), now in our table.
  pair-arms takes any record there (`$RECORD`). [2.5-verified]
- **Gorilla arms' charged blows send nothing.** Three charged swings (the
  trigger held 1.4 s, 1.65 m from the proxy, facing it) gave no strike in
  arms-guest b30 and b32; only light swings landed (2 of 6), each
  `Attacks` record `0x1932cc33fc`, type 7, non-lethal. The mantis blades'
  charged leap lands (type 12). A previous arm's kill lay 2 m from the
  target. Our V's hit on a proxy that ends with no strike now says why
  (`outcomes: our hit on proxy N sent nothing: type, attack, damage left,
dead, blocked, deflected, dodged, no damage, immortal`). On 2026-12-05
  (arms-guest, instance c) the three charged blows ran (the host heard
  each swing, weapon event 200; 1.64 to 1.77 m off, facing within 4°) and
  that line never came: no hit reached the proxy's pipeline. Light swings
  landed (2 of 6, `Items.StrongArms_inline24` by CET's names, type 7).
  [2.5-verified]
- **Why: out of reach, on any NPC.** The gorilla arms' `Range` is 1.5
  (`Items.Strong_Arms_Handling_Stats`; mantis blades 2.0, monowire 10).
  Their charged attack (`StrongArmsAttacks.StrongArmsStrongAttack1`-`3`,
  StrongMelee, effect `melee`/`impact`) is a sideways sweep (start
  (0.5, 0, 0), end (-0.5, 0, 0)), so `CreateMeleeAttack` (`:287560`) moves
  it `Range / 2` ahead of the camera with a box `Range` deep: it ends at
  1.5 m. The light jab is a thrust (`isThrust`, its end at `Range`, its
  0.25 m box beyond). Nothing brings V closer: `enableAdjustingPlayerPositionToTarget`
  is true only on mounted attacks (the move-to-target in
  `MeleeAttackGenericEvents.OnEnter`), and `AddAttackImpulse` gives no
  step when `GetTargetObject` finds a target within 5 m (the 4 m/s
  `cameraSpaceImpulse` needs forward input too). Only the Relic's charged
  one-punch slides V to its target (`LeapToTarget`, its hit queued when V
  is within 1.25 m). The mantis blades' charged attack lands from a leap.
  So from 1.64-1.78 m (b30, b32, 2026-12-05: twelve blows) the sweep
  falls short of any NPC, proxy or not; light jabs landed up to 1.76 m and
  missed from 1.70 m. arms.pilot now charges from 1.2 m and arms-guest
  asserts the gorilla arms' strong melee again. **Reach is not all of it:**
  on main 6855c0cf (2026-12-05 16:44, instance c) the three charged blows
  came from 1.15, 0.70 and 1.15 m, facing within 7°, and none reached the
  pipeline either; a light jab from 1.73 m landed. The same `melee`/
  `impact` effect as the jab, so what differs is the strong state:
  `meleeCleave` set (`SpawnAttackGameEffect`), the sideways box, or the
  Relic's one-punch (attack number `specialAttackNumber` 8, its hit only
  the queued `OnePunchAttackTargetDamage`). The mantis blades' charged
  attack uses `strongmelee`/`swing_MantisBlades`. A probe names, for each
  strong attack of our V, the record, number, charge, Relic flag, box and
  aimed proxy (`weapons: our V's melee attack …`, `… Relic charged hit
queued on …`). **What the probe saw** (bd65121a, 2026-12-05 19:07,
  instance c): each charged blow spawned
  (`StrongArmsAttacks.StrongArmsStrongAttack1`, number 1, charged false,
  Relic perk false, box 0.25 × 1.5 × 0.25, the proxy aimed at), so the
  attack and its target are vanilla's. But the proxy was 5.17, 3.03 and
  3.08 m from V when it spawned, 1.6-2 s after the pilot stood 0.95-1.20 m
  from it: the blow swings at an empty place. That proxy (126) does not
  hold its owner's place: a put-back (`consistency: proxy 126 was 4.1 m
from its owner's NPC`) gives its movement controller back and the engine
  detaches it one frame later (`controller detached`), and the body moves
  off by itself, 8.35 m from its owner 13 s later. Its neighbour (125)
  kept its controller (150 frames, 0.00 m). The jabs land because they
  strike 0.35 s after the approach. Cause: the proxy's movement, not its
  hit detection: its own behaviour tree, in combat with our V, takes the
  move component's one controller slot from ours and walks the body
  (§13.211). [2.5-verified] the distances and the detach; the cause
  [inferred], its fix untested
  The first blow of 2026-12-05 was also cut short: a proxy's own quick
  melee on our V (dropped at `DealDamages`) still put
  `BaseStatusEffect.QuickMeleeStun` on it (3 times in that run, each
  right after a dropped type 9 hit). [2.5-verified]
- **Why: the pipeline goes on past `DealDamages`.** `ProcessPipeline`
  (`:175300`) runs `Process` (whose last step is `DealDamages`),
  `ProcessHitReaction` (`ReactToHitProcess`: on V `OnHitAnimation`'s
  shake, rumble, `TakeOverControlSystem.ReleaseControlOnHit`, a
  remote-controlled car let go; skipped while invulnerable), then
  `PostProcess` (`:176600`): `ProcessStatusEffects` (`:176640`) applies
  the attack's instant effects and its record's `StatusEffects`, unless
  blocked or deflected. So a proxy's own hit now skips both
  (`combat::RunsProxyHitStage`), but for a paired grab's blow and, on
  our V, the reaction to our V's own block or parry. [2.5-untested]
- **A proxy's health in points is not its owner's.** pair-arms
  (ebf4ce61, 2026-12-05 23:41, host a, partner c, both V level 27, the NPC
  neither level-shifted nor scaled): the partner's
  `MantisBladesAttacks.MantisBladesComboAttack1` on a `Character.HomelessMan`
  proxy measured 47.97 points, all of the proxy's health (its skill XP
  100 %), and the partner showed a kill; the host applied the same 47.97
  to its NPC's 78 points (flags 68, zone 5), which lived. `NpcHealth`
  carries a fraction, so each game's own maximum gives the points. The
  guest no longer acts on its own last blow (npcs.md, "A guest's last
  blow"); `npcs: proxy N takes our lethal hit of D at H of M health here
(its owner's at P %)` now gives both sides of the next case. Why the
  maxima differ: each body's own rarity (§13.223). [2.5-verified] the
  numbers

### 13.223 A body's own rarity scales its health; a proxy's is not its owner's NPC's (2026-12-06, TweakDB, curves, exe and the b32 logs read, not run)

Source: 2.50's `r6/cache/tweakdb_ep1.bin` with CET's names
(`tweakdbstr.kark`), `base\gameplay\curves\statcurves\puppet\*.curveset`
and `base\gameplay\curves\difficulty_curves_mapping.csv`
(`basegame_1_engine.archive`), the exe; pair-arms (2026-12-05 12:23 and
23:41, ebf4ce61, host instance a, partner c) and the b32 `scaling:` lines.

- **A maximum is its level's and its rarity's.** `Character.HomelessMan`
  (record rarity `NPCRarity.Trash`, `isCrowd`, no content assignment) has
  one group, `Character.Crowd_Primary_Stat_ModGroup`: Health is curve
  `puppet_powerLevelToHealth`, column `puppet_powerLevelToHealth_base`, of
  its PowerLevel (130 up to level 1, 160 at 6, 301 at 25, 419 at 30, 839 at
  60), then ×0.6 (a Multiplier). The rarity's own `statModifiers` add a
  Health Multiplier by PowerLevel (`puppet_powerLevelToRarityHealthMultiplier_*`:
  Trash 0.615 down to 0.575 at 50, Weak 0.846 to 0.75, Rare 1.5, Elite 3,
  Boss 9.5; Normal none), `HitShapeArmor` (Armor ×1.0 Trash, ×1.1 Normal),
  DPS, accuracy and loot level. A difficulty reads its own health curve
  (`difficulty_curves_mapping.csv`: `_easy`, the plain one for Hard, `_hard`
  for Very Hard, `_story`). [2.5-verified] the data
- **The rarity is the body's, not the record's.** `gamePuppet.GetNPCRarity`
  (`0x140d5e2a4`) returns `+0x588` (`gamedataNPCRarity`; the constructor
  sets 9, `Invalid`), `GetNPCRarityRecord` the handle at `+0x268`. One
  record logs several: `Character.kab_tyger_claws_biker1_ranged1_saratoga_ma`
  (record Normal) at rarity 3, 5 (Rare) and 9 on different bodies (one of 9
  at level 20 had 259.2, the bare curve), `Character.main_boss_oda` (record
  Boss) at 0 on one body, 9 on another (not `IsBoss` there). [2.5-verified]
  the field and the values
- **Who sets it (the exe, read 2026-12-06 with tools/re, not run).**
  `gamePuppet` (0x618): +0x568 the stats system's handle, +0x578 a DynArray
  of the rarity modifiers put on the body (size +0x584), +0x588 the rarity,
  +0x58C its `NPCRarity` record's TweakDBID (the record read, hash
  3567983931, `0x14078d464`, checks +0x58C and its length +0x590). The
  rarity is worked out by `0x14078d6a8` (hash 23989545) from the body's
  `NPCRarity` stat (type 1040) and its record's rarity's `rarityValue`
  (`0x14078da58`: the stats data's table of {threshold, rarity}, the first
  threshold under the stat; the record's own rarity when its value lies
  between that threshold and the stat), its record found by type (+0x78)
  among the NPCRarity records. Its modifiers (`NPCRarity.X.statModifiers`)
  go on by `0x14078d4e8` (hash 1543507853): each by its record through the
  stats system, listed at +0x578. Callers: the attach (gamePuppet vtable
  slot 0x2C, `0x1407c6a1c`) both, only for a dynamic entity id whose
  population entry (`gamePopulationSystem` slot +0x218, its byte +0x4D
  > > 4) is 2; once per entity on first sight (`0x142ae4a70`, when it is
  > > still 9) both; the puppet updater (`gamePuppetUpdaterSystem` slot 0x30,
  > > `0x142ae50a0`) the rarity alone, no modifiers. Nothing removes them. So a
  > > crowd body keeps 9 and no modifiers, and a body spawned by Codeware's
  > > DynamicEntitySystem gets its record's. [2.5-untested] the code; the
  > > population entry's meaning and the updater's timing [open]
- **The damage a hit computes reads it.** `ScalePlayerDamage`
  (`final.reds (2.50):177992`: base health × `GetRarityMultiplier` but for
  a boss), `CalculateTargetModifiers`' bonus against bosses, elites, rares
  (`:178276`), the share of health a tiered blast takes by rarity
  (`:176111`), quickhacks' `NonEliteDamageBonus` (`:176327`), `IsBoss`
  (`:21186`). The defences a rarity scales that a hit reads:
  `HitShapeArmor` (Armor × 1.0 Trash, 1.05 Weak, 1.1 Normal, 1.15 Rare and
  Officer, 1.2 Elite, 1.25 Boss and MaxTac; `ProcessArmor` takes the larger
  of Armor and it on an armoured hit shape, `:177304`) and
  `DamageReductionExplosion` (0.35 Elite and Boss, 0.6 MaxTac); Elite and
  above also add HackingResistance, knockdown and wound immunities (Boss:
  no dismemberment). [2.5-verified] the data; [2.5-untested] the reads
- **So a proxy's maximum was not its owner's.** In both pair-arms runs the
  owner's `Character.HomelessMan` had 78 = 130 × 0.6 (no rarity multiplier)
  and its proxy 47.97 = 130 × 0.6 × 0.615 (Trash), at the same level (≤ 1:
  no level change logged on either game): the partner's mantis combo
  measured 47.97 there, all of the proxy's health, 61.5 % of the owner's.
  [2.5-verified] the numbers; the owner's body's rarity (Normal or Invalid)
  [inferred]
- **What tandem does.** The owner says its NPC's maximum health before
  enemy scaling with its level (`NpcLevel.health`, protocol 38), both read
  again every second; each proxy carries one Health Multiplier
  (`progress::ProxyHealthFit`), its share kept (progression.md, "A proxy's
  health"). The owner says its rarity, HitShapeArmor ÷ Armor and
  DamageReductionExplosion (`NpcRarity`, protocol 39); the proxy's body is
  given the rarity and record (+0x588, +0x58C) and, when it had none, the
  rarity's modifiers by the engine's own apply; one modifier per defence
  fits the rest (`progress::ProxyStatFit`), every second again
  (progression.md, "A proxy's rarity"). A boss proxy whose body got 9 is a
  boss (`IsBoss`, its immunities). [2.5-untested]
- **2.51** (exe 3.0.88.65183): `gamePuppet` still 0x618; the native
  (hash 2703957113, `0x14217c7e0`) reads +0x588 at +0x08; the record read
  (hash 3567983931, its checks at +0x06 and +0x12 on 2.50) is gone,
  inlined into the apply (hash 1543507853,
  `0x142177740`, `void (gamePuppet *)`, no jump stub): its checks of +0x58C
  (+0x13) and +0x590 (+0x23), the id's read (+0x30), the list +0x578
  (+0xB2, its capacity +0x580 and size +0x584 compared before growing it)
  and the stats system +0x568 (+0x215). `engine/rarity.cpp` checks those
  bytes. [2.51-offline] (capstone of both exes)

### 13.202 Whom an NPC fights among two Vs; a turret's take; Woodman (2026-12-05, 2.50 scripts and the b32 two-game logs read, not run)

Source: `final.reds (2.50)`; the b32 logs of pair-aggro, pair-turret,
boss-woodman (host instance a, partner c).

- **The threat sum.** `AIActionTarget.RegularThreatCalculation` adds, for
  every threat, the same terms after its base (1.0 a player, 0.01 an NPC;
  a puppet gets the player's, `Threats.reds`): height floors
  (`GetThreatZDiffModifier`, 1.5 down to 0 over five 3.7 m floors), the
  distance curve, the hysteresis curve (only for the current target:
  `GetThreatHisteresisModifier`), the damage it dealt lately (doubled for
  melee, gone past 20 m, `GetThreatDamageModifier`), a bonus for the squad
  member nearest a threat several attack (`GetThreatAttackersModifier`; its
  curve is read with a count left 0), the last time it was seen, cover.
  Nothing spreads a squad between two Vs: two Vs that stand still keep the
  first target taken. In pair-aggro three hostiles held the partner's
  puppet (6.99 against our V's 6.85, the hysteresis) for 48 reports of 48;
  `npc hostile` injects the puppets (`InjectThreat`), not our V, so the
  puppet is always first. Only a V's fire (the damage term), moving closer
  or out of sight turns them. [2.5-verified] the terms and the b32 values
- **A turret's take.** `SensorDevice.RecognizeTarget` (`:135342`) returns
  before following anyone when the device cannot detect intruders, is in
  the player's hands, the target has no attitude agent, its health is
  ≤ 1, it is defeated, or the device is in follow mode with no forced
  target followed; a quest-forced target is added interesting and followed
  as `GetFirstInterestingTargetObject`. The partner's copy of sentry
  17d93f9464117cb6 refused its V (`follows a target false`, security SAFE,
  sensor IDLE, detects intruders) in b29 and b32 and took it in b28 and
  b30; `turret provoke` now names each gate (`gates: …`). [2.5-untested]
- **Woodman is no boss.** `Character.sq026_woodman` is rarity Normal
  (`scaling: npc … rarity 3`; `gamedataNPCRarity` Normal = 3, Boss = 0) and
  `ScriptedPuppet.IsBoss` is rarity Boss: vanilla gives him no boss bar, and
  co-op shares him as any NPC. [2.5-verified]

### 13.200 A forwarded area attack with no damage; shots stopped by a landing's edge (2026-12-02, 2.50 scripts and the b32 logs read, not run)

Source: `final.reds (2.50)`; npcs-blast-guest and npcs-shoot-guest(-smart)
(b32, the game a guest of the mock host on instance a).

- **A blast queued from a script loses its damage before the pipeline's
  scripts.** The guest builds the host NPC's hit on its V as a
  `gameHitEvent` (`TandemCombat.PlayerHitEvent`: the record
  `Attacks.FragGrenade`, type 3 Explosion, 30 physical in
  `attackComputed`, attack position at our V) and queues it
  (`DamageSystem.QueueHitEvent`). At `PreProcess`'s first step
  (`ConvertDPSToHitDamage`, `:175560`, after only the native PreProcess
  stage callbacks, `:175302`) its total was already 0, at 0 m from our V,
  so `ModifyHitData` (`:175589`) flagged it `DealNoDamage` by
  `no_valid_damage` (`:175592`) and our V took nothing, 3 hits of 3. The
  same path keeps the damage of ranged and melee hits (npcs-hurt-guest,
  combat-melee-guest pass): what zeroes an Explosion's is native and not
  read (likely its falloff from a game effect our script-made attack never
  ran). The attacker's side of a forwarded hit is the sender's: when our
  engine left none and the sender's had some, `combat::StartForwarded`
  gives the sender's values back at that step, and our rules for a V as
  target run from there (`ProcessGrenadeExplosionDamageToPlayer`'s share
  for `PlayerGrenadeDamageOverride` records, then `CapForwarded`).
  [2.5-verified] for the zero at the first step, [2.5-untested] for the
  restore
- **The world between a proxy and our V.** The mock arms the replayed
  NPC nearest our V. With our V on the landing at -912.86 1868.53 38.36
  that was npc 125, one of three gangers standing at -915..-911 1885.5
  36.2 on the open ground 17 m north and 2.2 m lower: every round from its
  proxy (the muzzle 1.04 m over its feet, a Lexington or a Yukimura)
  stopped in Static geometry 12 to 16 m out, on `concrete.physmat`,
  `metal_painted.physmat` or `default_material.physmat`: the landing's
  edge, between the muzzle and our V's head. Those are misses as
  vanilla's (the host's NPC would not fire unseen); the scenarios now
  keep our V at the test field, 6 m from the trio on open ground.
  [2.5-verified] for the geometry, the test-field run not yet done

### 13.206 Melee NPCs against a puppet: an unseen body, and a boss's grab that only the victim's game plays (2026-12-05, 2.50 scripts and the boss-animals, boss-cerberus and pair-combat-target logs of 2026-12-02 and 12-05 read, not run)

Source: `final.reds (2.50)`; boss-animals and boss-cerberus (main
5c6c4550, 2026-12-05, host instance a, partner c), boss-sasquatch
(2026-12-01, 12-02), pair-combat-target (2026-12-02).

- **The knife gangers' puppet was unseen.** In every report of the
  melee phase the owner's `npc hostile` line read the puppet at detection
  0, not visible, `its visible object on false`, from the gangers' spawn
  on; the bosses that read it at 100 had it on. `NPCPuppet.OnPostInitialize`
  (`:106819`) switches off the component it resolves as `VisibleObject`
  (`OnRequestComponents`, `:106795`): a living NPC is seen as an agent, its
  visible object is for its body (`ReactionManagerComponent
.SetDownedBodyVisibleComponent`, `:72078`, from the unconscious and dead
  body tasks, `:467133`, `:468196`). A puppet is an `NPCPuppet`, its
  visible object grafted (Body.reds); only a stealth change of its V
  turned it on again (Stealth.reds `Apply`), so a body built after it, or
  switched by those tasks, stayed unseen. The script's melee conditions
  read the senses (`AICondition.Check(AITargetCond_Record)`, `:114411`:
  `MinDetectionValue` against `GetDetection`, `IsVisible` against
  `IsAgentVisible`). The puppet's visible object is now held each second
  as its V's camo and spectating say (`combat::PuppetSeen`). [2.5-verified]
  the readings, [2.5-untested] the fix
- **A boss's grab at a puppet.** On the owner, Sasquatch and the animals'
  boss (1.25 m from the puppet, detection 100, visible) turn their upper
  body Normal → Taunt with the voice `Grab` and 1 s of
  `BaseStatusEffect.Invulnerable` every 1.4 s for the whole fight; Cerberus
  every 1.07 s, its Taunt held 0.13 to 0.27 s. No other attack, no
  `IsTargetObjectPlayer` asked, no hit on the puppet. The first grab put
  the animals' boss in a scene on the owner for 10 s
  (`ScriptInterface.IsEntityInScene`), and on the partner its V entered
  workspot 0x511d8ea2cd40c016 with `BaseStatusEffect.Knockdown` for 12.8 s
  (entries 8, 13, 21) while the proxy replayed the owner's pose: the
  pair's blows, type 2 (Effect), landed on the partner's V as the proxy's
  own and were dropped; then 12 more of the proxy's (types 3 and 12) over
  23 s. Vanilla marks a V held in a grab by the workspot tag `Grab`
  (`TemporaryUnequipDecisions`, `:545452`). The pair is played on the
  victim's game only: its blows are now dealt there
  (`combat::KeepsProxyHit`, `TandemCombat.PairedBlow`). [2.5-verified] the
  readings, [2.5-untested] the fix
- **Why the owner's grab fails, open.** The AI's actions, conditions and
  targets are TweakDB data evaluated natively
  (`TweakActionSystem.ActivationCheck`, `EvaluateActionTargetObject`); the
  script side shows the sub actions a native action calls by record class
  (`AISubActionAttackWithWeapon_Record_Implementation.AttackWithWeapon`,
  `:411882`; `AISubActionConditionalFailure_Record_Implementation.Update`,
  `:466454`, which fails an action on a condition and starts its
  cooldowns; `AISubActionStartCooldown` skips them when the action ends
  before `MinActionDuration`, a failure loop's mark). A grab that fails
  before its cooldown is chosen again. The owner now logs each weapon
  attack started at a puppet (record, distance, facing, reach) and each
  action failed on its condition at one (the conditions' records). The
  target kind `Player` (`gamedataAIActionTarget.Player`) is the local V
  (`AIActionTarget.GetObjectLegacy`, `:116469`). [native]

### 13.207 Placide and the Defender droid at a puppet: the owner never fires, the proxy does (2026-12-05, 2.50 scripts and the b33 two-game logs read, not run)

Source: `final.reds (2.50)`; boss-pl-droid and boss-placide (main
5c6c4550, 2026-12-05 12:07 and 12:11, host instance a, partner c, both
`log = debug`), their whole logs on anya.

- **The owner fires nothing.** On the host neither boss reached
  `AIWeapon.Fire`: no `shots:` line of any kind (named, at a point, at
  nobody, announced), and the 60 s traffic table over the fight lists
  neither `NpcShot` nor `NpcShotAt` (every shot of a shared NPC sends one
  of the two). Placide's upper body went to Shoot (9) at 12:11:49.5 and
  stayed there 41 s, to the fight's end; the droid's from 12:10:23.8 on.
  Detection 100, visible, 4.3 to 4.9 m from the puppet. The shooting
  sub action (`AISubActionShootWithWeapon` `Update`, `:417618`) returns
  `IN_PROGRESS` before its shot on: no weapon in its slots, its delay,
  a pause condition (TweakDB `AIActionCondition` records, evaluated
  natively), the weapon not attached, its shots done, the next shot not
  due, a charge. Which one holds is now said once per NPC after 3 s of
  shooting at a puppet with no shot (`shots: npc N (…) shoots at a puppet
for … s with no shot fired: …`). This corrects §13.197 and §13.199: the
  shot was neither at a point nor at another target. [2.5-verified] the
  readings
- **The proxy fires its own rounds.** On the partner the proxy's type-10
  (Ranged) hits on the partner's V, instigator the proxy, came every 0.4 s
  (the droid, 112) and in pellet groups of 3 to 5 every second
  (Placide, 46), from 0.9 s after the owner's Shoot state reached the
  partner; they broke glass and a pole beside the partner's V. With no
  `NpcShot` sent, these are not the cosmetic shot: a guest fires the
  host's shots only through `AI_ShootAt` (`Shots.reds`), never
  `AIWeapon.Fire`, so a proxy's `AIWeapon.Fire` is its own behaviour. Only
  these two bosses' proxies did so among the b33 runs (the type-10 own
  hits of the other boss and pair scenarios: 3 in all). Whether the
  proxy's brain was back on (`AIControllerComponent.IsEnabled`) is now said
  once; on, its shot is dropped and it is pacified again on the tick.
  [2.5-verified] the readings, [2.5-untested] the cause
- **The droid's shot is held by its pause (b34, main 6855c0cf, 16:41,
  with #428's puppet mark loaded).** The probe said `its pause condition
ShootActions.SubActionShootWithWeaponFromHip_inline0 (1 of 1) holds`
  3 s into the fight. That record (CET's TweakDB names) is
  `Condition.ShootingPauseCondition` (on the host's screen with the right
  arm's aim not on, friendly fire, a `DontShootAtMe` or `NoCombat`
  target, an aim command) or `Condition.NotValidVisibilityToTargetDistanceFromHip`
  (no view: from the chest within 3 m for a player or a target in cover,
  or from the hip within 1.5 m; #428 made the player test take a marked
  puppet). The default action's pause is the same with the chest view.
  How the view is read (`AICondition.Check` of `AITargetCond_Record`,
  `:114475`): a humanoid's from its chest or hip to its senses' main
  tracked object (`GetDistToTraceEndFromPosToMainTrackedObject`), any
  other's to the target (`GetVisibilityTraceEndToAgentDist`); 1e9 or more
  counts as seen. The right arm's aim is the shooting blackboard's
  `rightArmLookAtLimitReached`, 2 when the anim's look-at is active
  (`OnAnimParamsEvent`, `:111897`). Which part holds is now said with the
  probe's line, each part wrapped as an action condition
  (`tweaks/tandem/shots.tweak`), with those readings. [2.5-verified] the
  records, the part open

### 13.208 The AI's player-only conditions in TweakDB: the boss grab's mark, `Condition.TargetIsPlayer` (2026-12-05, 2.50 `tweakdb_ep1.bin` read offline with CET's `tweakdbstr.kark` names, and the 2.50 scripts; not run)

Source: anya's `r6/cache/tweakdb_ep1.bin` (blob 8: 22 flat types, each
`(type FNV-1a 64, value count, key count, offset)`, its values then
`(TweakDBID, index)` keys; arrays count with Red's packed int) and
`bin/x64/plugins/cyber_engine_tweaks/tweakdb/tweakdbstr.kark` (Kraken,
then the record, flat and query names); `final.reds (2.50)`.

- **The Sasquatch archetype's grab loops at a puppet.**
  `Character.q110_animals_boss` (and `Character.main_boss_sasquatch` it
  derives from) has `actionMap` `AnimalsBoss.Map`; with fists,
  `AnimalsBoss_Fists.PatternSequence01` (`SequenceWithSmartMemory`) starts
  with `AnimalsBoss_Fists.MeleeGrabSequence` (move, `SpecialGrab`, remove
  the invulnerability), active while
  `Condition.NotStatusEffectTargetNetwatcherGeneral` (the combat target
  lacks `BaseStatusEffect.NetwatcherGeneral`) and the boss is not blinded.
  `AnimalsBoss_Fists.SpecialGrab` is 1 s of upper body Taunt, the voice
  `Grab`, `BaseStatusEffect.Invulnerable` on itself and the weapon attack
  `NPCAttacks.SpecialGrabAttackNetwatcher` (an `Attack_GameEffect`,
  effect `melee`, tag `grab`, box 15×10×15, range 5) whose hit puts on
  the victim `BaseStatusEffect.Knockdown`, `NetwatcherGeneral` (infinite,
  only VFX effectors) and `SasquatchGrabAttackEffect` (10 s, whose
  `TriggerContinuousAttackEffector`s deal `SasquatchGrabAttackDamage`: the
  grab's blows are this effect's, dealt on the victim's game). So a V is
  grabbed once a fight; a target the grab never reaches (the puppet, on
  the owner) never gets the mark and the sequence starts over: the
  Taunt-and-`Grab` loop every 1.4 s. The partner's V got the three effects
  on its own game (boss-animals, 11:59:29). The fix: a V's mark is worn
  by its puppet (`combat::WornForReal`: no stats, pools, items, gameplay
  effectors or AI data). [2.5-verified] the records, [2.5-untested] the fix
- **The grab's own hit was dropped (boss-animals, 2026-12-05 16:31, main
  19b9df33).** On the owner `NPCAttacks.SpecialGrabAttackNetwatcher`
  started at the puppet every 1.4 s (1.25 m, facing it, reach 5, the
  `AttackWithWeapon` probe) and never hit it; on the partner the proxy's
  grab hit (type 2) had its status effects dropped as a proxy's own
  (`RunsProxyHitStage`: our V was not yet in the `Grab` workspot), so the
  partner's V got no `NetwatcherGeneral`, its puppet no mark, and the grab
  looped. A hit whose attack is named `NPCGrabAttack`, and later hits of
  that proxy while our V wears an effect with gameplay its grab put on it,
  are now the pair's (`combat::InPairedGrab`). [2.5-verified] the
  readings, [2.5-untested] the fix
- **Cerberus's grab** (`NPCAttacks.CerberusGrabSelector`:
  `SpecialGrabCerberus`, `CerberusGrabAttack01`, effect tag
  `cerberus_grab_01`, puts `CerberusGrabAttackEffect01`, which deals
  `Effectors.CerberusAttackDamage` and can `ForceKill`) is named by no
  TweakDB list: its behaviour tree chooses it (§13.209). [2.5-verified]
  the records
- **`Condition.TargetIsPlayer`** is an `AINPCTypeCond` (`allowedNPCTypes`
  `NPCType.AAny`, `invert`, target `CombatTarget`): true only for a
  `PlayerPuppet` (`AICondition.Check`, `:115006`; evaluated natively,
  `AIScriptUtils.CheckActionCondition`). 19 lists name it: the shooting
  pause's `Condition.ValidVisibilityToTargetDistance(FromChest|FromHip)_inline1`
  (a line of sight ending within 3 m of the target counts only for a
  player or a target in cover; else within 1.5 m from the hip, in
  `ShootActions.DefaultSubActionShootWithWeapon`'s pause), the catch-up
  accuracy, the hack selectors (6), the hard grenade selectors (4), a
  squad's attack request, `DontShootCombatTarget` (a player tagged
  `NoCombat`) and the Sandevistan answer. `tweaks/tandem/threats.tweak`
  points each at `Condition.TandemTargetIsPlayer` (an `AIActionOR` of it
  and `Condition.TandemTargetIsPlayersPuppet`, an `AIStatusEffectCond`
  on the combat target's gameplay tag `TandemPlayer`, which
  `BaseStatusEffect.TandemPlayerPuppet` gives every puppet). Whether the
  shooting pause is what holds Placide and the droid (§13.207) is for the
  #424 probe to say. [2.5-verified] the records, [2.5-untested] the fix

### 13.209 Cerberus's behaviour tree: it turns and runs to the local V, grabs its combat target (2026-12-05, 2.50 `ep1_cerberus_combat.behavior` and the Cerberus workspots read offline, `tweakdb_ep1.bin`, the 2.50 scripts and the boss-cerberus logs of 2026-12-05; not run)

Source: `ep1\gameplay\ai\behaviors\combat\ep1_cerberus_combat.behavior`
(under `cerberus_root.behavior`) and the two workspots tagged
`cerberus_grab_01`, from `ep1_2_gamedata.archive` (`tools/archive/rdar.py`,
`cr2w.py`; the tree's `TweakAIAction` records named by
`tweakdb_ep1.bin`); `final.reds (2.50)`; boss-cerberus (main 5c6c4550,
12:00, host instance a, partner c).

- **The tree.** A sequence: `CerberusAbsoluteSensePresetChange`,
  `CerberusBoss.EquipCerberusBaseWeaponInstantly`, `CerberusBoss.RotateToPlayer`,
  then a selector of repeat nodes (`repeatChildOnFailure`) running beside
  `CerberusBoss.CerberusSprintToTarget`: the grab selector
  `NPCAttacks.CerberusGrabSelector` (front `SpecialGrabCerberus`, back
  `SpecialGrabCerberusBack`) while the target is reachable, a
  `FindTeleportPositionForTakedown` finds room and three
  `HorizontalLineTrace`s find no wall; `SpecialGrabCerberusWhenCannotReach1`
  within 8 m; the back grabs when out of the target's view;
  `CerberusBoss.NoEnoughSpaceForTakedown`; walking around the player
  (`FindNavmeshPointAroundThePlayer`) while `CombatTargetNotReachable`.
  No other attack: its fight is the grab, and `CerberusRangedKillTask`
  (bosses.md). [2.5-verified]
- **Player and combat target split.** The grab's conditions and attack
  read `AIActionTarget.CombatTarget`; the turn (`RotateToPlayer`:
  `Condition.PlayerAbove15deg`, `PlayerBelow15deg`, strafing target
  Player), the sprint's move policy (`CerberusSprintToTarget_inline7`:
  target and strafing target Player), the reachability's
  `Condition.NotIsPlayerOnNavmesh`, the stand, crouch and dodge states and
  `FindNavmeshPointAroundThePlayer` (`GetLocalPlayerControlledGameObject`,
  `:467973`) read the local V (§13.206). [2.5-verified]
- **The grab sweeps along the boss's facing.** `SpecialGrabCerberus`
  turns nothing; its attack `NPCAttacks.CerberusGrabAttack01` (an
  `Attack_Melee` record) is placed by the AI's `FillEffectData`
  (`:411961`): a box 0.5 × 0.3 × 1.5 m swept from 0.25 to 5.85 m ahead of
  the boss's forward, 1.5 m up; the back grab's box is 10 × 5 × 10 m, range 3. In boss-cerberus the puppet stood 3 m east of the boss and the host's
  V 30 m south: the boss faced the host's V and swept past the puppet, its
  `Grab` and Taunt every 1.07 s for the whole fight, the repeat node
  starting it again. `tweaks/tandem/threats.tweak` points the turn, the
  sprint and the navmesh test at the combat target (the player in single
  player). [2.5-verified] the records, [2.5-untested] the fix
- **A grab that lands is a finisher pair.** The workspots tagged
  `cerberus_grab_01` (status `WorkspotStatus.SyncAnimation`) play
  `finisher_01` in slot `ground_and_pound_sync_start`, the victim 2.3 m in
  front; the victim's half has animations for
  `player_man_skeleton.rig` and `player_woman_skeleton.rig` only
  (`pma`/`pwa_005__militech_cerberus_takedown_sync.anims`), none for the
  NPC rigs a puppet's body uses (`man_base`, `woman_base`, `man_big`,
  `man_fat` listed empty). The executor is native
  (`gameEffectExecutor_Finisher`, `gameRegular1v1FinisherScenario`); the
  effect set naming it was not read. The grab's
  `BaseStatusEffect.CerberusGrabAttackEffect01` deals
  `Effectors.CerberusAttackDamage` at 0.3 s, then
  `CerberusFinalKillAttackDamage` and `ForceKill` at 8.05 s, with
  `ForcePreventResurrect`; with `TakedownsUnequipWeapons`, which only
  Cerberus's two grabs apply. Whether a grab that reaches a puppet hits it
  (and its V's game gets the hit) with no half to play: open. [native]
- **With the turn fixed** (boss-cerberus, main 19b9df33, 16:32): the
  owner's back grab started at the puppet 3.0 m off, 0 degrees off its
  facing, then its front grab 1.96 m off, 20 degrees off (`threats: …
starts at puppet`): both missed (the front sweep is 0.25 m either side);
  once the partner cloaked, the boss took another target. On the partner,
  the proxy's own grab caught the partner's V at 16:33:04: its V entered
  the finisher's victim workspot (0x8055a033756aed9, the 6-rig one above,
  which the puppet then played on the host from its V's stream), but the
  hit's effects (`CerberusGrabAttackEffect01`) were dropped as a proxy's
  own hit (no `Grab` workspot tag: the finisher's is `cerberus_grab_01`),
  and 4 s in the proxy, 13 m from its owner, was put back out of its
  workspot. The grab's hit (its attack named `NPCGrabAttack`) and that
  proxy's blows while its effect holds our V are the pair's
  (`combat::InPairedGrab`, §13.208), and a copy in one sync animation with
  our V (`npcs::PairedWithOurV`, vanilla's own pair test, `:72529`) is no
  stray (`npcs::Stray`). [2.5-verified] the readings, [2.5-untested] the
  fix
- **Aim is not what fails on the owner.** The back grab started at the
  puppet 3.0 m off and 0 degrees off the boss's facing, its box 10 × 5 × 10
  m, and landed nothing on it either: on the owner's game the grab does
  not take a puppet whatever its aim (its victim half has no animation for
  the puppet's rig, above). It lands on the victim's game: the brain-off
  proxy, replaying its owner's grab, swept from the owner's facing and
  caught the live V (16:33:04), so the engine decides it there against
  the V's own position, as vanilla does; the puppet's 65 ms lag only bends
  the facing the owner turned to. Out of reach, Cerberus now looks for its
  navmesh point around its combat target (a wrap of
  `FindNavmeshPointAroundThePlayer`, vanilla's steps with the puppet's
  position). [2.5-verified] the readings, [2.5-untested] the wrap

### 13.214 A proxy's stopped shots came after our V was down; what failed pair-blade-deflect (2026-12-05, the pair-blade-deflect, pair-shot-shape, pair-arms, boss-woodman and soak logs of 2026-12-01 to 12-05 read, not run)

Source: pair-blade-deflect (main bfe012b9, 22:32, host on instance a,
partner on c, the partner's whole log on c read), its 17:22 run,
pair-shot-shape (15:28, 16:30, 20:29), pair-arms and boss-woodman
(2026-12-01), soak-guest; `final.reds (2.50)`.

- **The probe's stopped shots came while our V lay down.** Shots.reds
  says per shot when a Static ray from the proxy's muzzle to the point it
  aims at on our V meets the world. In pair-blade-deflect all its lines
  came after `revive: our V is down` (4 of 4 at 22:33, 22 of 22 at
  17:24), as in pair-shot-shape (51 to 67 of 53 to 72), pair-arms (5 of 5)
  and boss-woodman (2 of 2). While the partner's V stood and blocked, the
  gangers' rounds met its blade: one parried and 12 deflected in 3 s
  (stamina 100 → 46.4 %), and the hits on it were those the time between
  hits lets land (18 of 140 shots, `TargetShootComponent.HandleBeingShot`);
  the others miss by design. The 22:33 lines (the muzzle 1.16 m over the
  proxy's feet, the ray stopped 2.1 to 3.4 m out on `metal.physmat`, the
  walkway's plate, our V 6.2 to 7.9 m away and 7 m on the HUD) fit an
  aimed point, our downed V's `Head` slot, about 2.5 m under the floor.
  The lines while V stands are the world beside the shooter: within 1 m
  indoors in npcs-shoot-guest (cardboard, plastic, linoleum), glass
  (`metal_transparent`, which the bullet breaks) and `metal_techpiercable`
  at 0.5 m in soak. The ray is Static only; the bullet itself also passes
  the Vs' puppets (`AddObjectToIgnoreCollisionWith`). The probe now starts
  at the muzzle slot (`GetMuzzleSlotWorldTransform`, where the bullet
  leaves) and names the struck object's class (Codeware's
  `TraceResult.GetHitObject`: a world node or an entity), the hit's height
  over the proxy's feet, the aim's over our V's and `down` while our V is.
  [2.5-verified] the counts and their order; [2.5-untested] the head
  slot's depth
- **What failed pair-blade-deflect.** The partner's V, under `god
immortal` (`immortal true` at 22:32:55, our Immortal override on since
  22:32:50), took eight hits of 12 to 16 % from 22:33:01 and went down on
  the last (22:33:10.936, `down (revivable)`) while it blocked: its block
  ended, its stamina refilled while it lay (100 at 22:33:20, its health
  0), and the scenario read 100 → 100. `TandemRevive.TestKeepsUp`
  (f643d625) lets `DeathDecisions` in only on `GetIsDead`; vanilla's
  Immortal floor is 1 % of health (`DamageSystem`, `:179301`). The floor
  did not hold: the host's HUD showed the partner at 25 % (22:33:04.6),
  12 % (05.5), then 0 % standing from 22:33:06.27 to the down (a 1 %
  floor reads 1 %: presence code 3 of 255), so the hits took it under
  1 %; the 22:33:10.903 hit, the next to take health, emptied it (a
  killing blow, `ApplyDamageSingle` `:179171`) and V was down 33 ms later.
  A quest's `Mortal` overrides hide V's god modes from `HasGodMode`
  (`god on` read `has false`; §13.224), which `DrainStatPool` asks; an
  empty health pool then took V
  into the death state, likely by `GetIsDead` (a `gameDeathEvent`) since
  `TestKeepsUp` lets only that in. Fixed in `Revive.reds`: under a test's
  god mode a hit on our V carries `CannotKillPlayer` (`:179156`: a point
  left) and a 1 % minimum health; an instant kill of it is refused.
  Not enough: two hits in a frame each reckon their floor from the same
  health (§13.224, pair-arms 2026-12-06). [2.5-verified] the sequence and
  the HUD readings; [2.5-untested] the death event

### 13.218 The shooting pause's two gates at a puppet: the right arm's aim on the host's screen, and the view traces (2026-12-05, the b35 boss-placide and boss-pl-droid logs of main ebf4ce61, the 2.50 exe read, instance a's memory read; not run)

Source: boss-placide (23:36), boss-pl-droid (23:35), soak-host and
soak-guest (15:49 to 21:54) logs; `final.reds (2.50)`; the 2.50 exe
(`tools/re/decompile`); instance a's memory (`tools/re/live.py`), 23:0x
to 23:35.

- **What holds Placide and the droid: the arm, on screen.** Both probes
  (§13.207) read the same parts true: `Condition.ShootingPauseCondition_inline0`
  (`Condition.IsInCameraFrustrum` of the owner, radius 0.75, height 2,
  and `Condition.NotRightArmLookAtActive`), the view parts within reach
  (chest and hip traces 0 m: seen) and the player tests (the mark works).
  The right arm's aim read 1 (`rightArmLookAtLimitReached`): the value
  `AIActionLookat`'s caller writes when it adds the action's `RightHand`
  look-at (`:300315`), never moved to 2 (`Active`) by the animation's
  `rightArmLookAtStatus` (`OnAnimParamsEvent`, `:111897`). The boss stood
  on the host's camera frustum (the host's V 30 m back, facing it behind a
  wall: occlusion is not read), so the pause held for the whole fight.
  The default and hip shoot actions' look-at is
  `LookatPreset.Gang_Rifle_Arms_LootAt` (soft limit 150°, hard 360°, no
  distance limit) at the combat target's `Chest` slot by its shared belief
  position, the slot itself while the tracker sees it (`failIfVisible`).
  A puppet resolves `Chest` (`Item_Attachment_Slot`, bone `Spine3`; the
  engine takes the first slot component naming the slot, `0x140200BAC`).
  A ganger's arm reached 2 at a puppet once (pair-blade-deflect, 22:38,
  our V down); the holds of pair-arms and the soaks read 1. [2.5-verified]
  the readings and records
- **Not the facing, not the tracker (b36, main ae40ed10, 00:44 and
  00:45).** With the probe's new readings: Placide faced the puppet's
  `Chest` slot 25.3° off, the droid 3.1° off; both trackers saw the puppet
  (`visible`), belief and shared belief 1.35 m from the slot (its root,
  accuracy 1); the arm's aim still 1. The look-at's target is valid and
  in front; why the animation never reports `Active`: its graph out of
  the host's sight does not run (§13.228). #519's
  `Condition.TandemTargetNotPlayersPuppet` (an inverted `AIActionOR` of
  the puppet mark, the arm wait skipped at a puppet) is gone with that
  fix: the pause is vanilla's again. [2.5-verified] the readings
- **A guest's strike on a protected boss.** boss-cerberus and
  boss-late-join (b35, b36) failed on `outcomes: N struck by player 2`:
  the partner's three blows on the proxy logged `sent nothing … no damage
true` (DamageSystem's `InvulnerabilityCheck`, `:175783`; Cerberus's also
  `ImmortalTarget`, its record tagged `Immortal`) while the host's boss
  said `cannot die now (immortal or invulnerable)`. `DealOnProxy` measured
  0 and sent nothing, so the owner never judged the hit. Wrong: it never
  ran. `InvulnerabilityCheck` flags `DealNoDamage` in `PreProcess`, and
  `Process` returns at once on that flag, before `DealDamages` (vanilla
  `final.reds` 84914): the first fix (main 845083e5,
  `TandemCombat.ForOwnerToJudge`, a zero measure sent with what it would
  take) was never reached (boss-cerberus on it: the same three lines).
  Cerberus's both flags: immortal god mode and the `IsInvulnerable` stat
  (the check's second branch). Our V's hit on a proxy now skips the proxy's
  invulnerability check (`TandemCombat.OwnerJudgesProtection`): measured,
  never applied, it goes to the owner, whose pipeline applies its own
  immortality (floor) or invulnerability (`deals no damage here`).
  `sent nothing` names the source of `DealNoDamage`. [2.5-verified] the
  readings; [2.5-verified] the skip (boss-cerberus 2026-12-06: the
  partner's blows reached `DealDamages`, no `DealNoDamage`)
- **A body with no health.** Past the skip, boss-cerberus (main 85bb1377)
  still logged `sent nothing … no damage false … immortal true` and no
  `hit on proxy` line: Cerberus's `Health` stat is 0 on both games (the
  host's `levels: … health 0.000000`, `scaling: … max 0.000000`; its pool
  reads 100 %). `StatPoolsManager.ApplyDamage` with `forReal` false takes
  only from a health pool above 0 (`ApplyDamageSingle`, final.reds
  219085): the proxy measured 0, and `DealOnProxy` sends only a damage
  above 0. `ImmortalTarget` stops nothing on that path. Our V's hit on a
  protected proxy that measured nothing now sends what the hit would take
  (`TandemCombat.ForOwnerToJudge`: the attack's health total after
  `ApplyDamage`'s per-hit ceiling); XP, the last-blow note and the damage
  number keep the measured 0. The owner's `ApplyPools` takes nothing from
  a 0 pool (`struck by player N: 0 of 0 health`). [2.5-verified] the
  readings; [2.5-untested] the send
- **Cerberus's AI events.** Its behaviour sends `stop_eye_flare_yellow`,
  `eye_flare_red` and `CerberusStopScan` to its components together every
  ~130 ms while it does not scan (boss-cerberus host: 158 of each in
  25 s, one `CerberusScan`): the owner's own repeats, each forwarded once
  (`TandemFight.TakeBossAiEvents`). `NpcAnim` carries one AI event and is
  coalesced per tick, so the proxy heard only the burst's last
  (`CerberusStopScan`, its sequence up by 3 each time: 140 of it, 3
  `eye_flare_red`, 5 `stop_eye_flare_yellow`). Every count reached the
  guest; its script kept the tick's last (`TandemNpcAnims.Follow`). The
  proxy now keeps each new count and plays them all in order, and the
  owner's queue keeps a repeat within a tick (`bosses::NewAiEvent`: a
  component's n-th hearing is the n-th event). [2.5-verified] the counts;
  [2.5-untested] the fix
- **The view traces.** `GetDistToTraceEndFromPosToMainTrackedObject`
  (`0x1410E5F04` → `0x1405C8B54`) reads the senses' sensor object
  (`senseComponent+0x120`): its main tracked object (`+0xD0`, the combat
  target: `SetCombatTarget` calls `SetMainTrackedObject`, `:461520`), a
  cache per trace type (`+0xE8`, FLT_MAX until traced: seen) refreshed
  once a frame when the target's `gameObject+0x1FC` bit 0 is set (the
  player 0x05, NPCs 0x01). The trace (`0x1405C9948`, `0x1405C969C`) runs
  from the owner's root plus the type's height (`+0xF4`, set by no script)
  to the world position of the target's first enabled visible object in
  the senses system's list (`+0xA8`, its component's, `0x1405CAEDC`),
  ignoring one physics proxy of the owner and of the target, a sphere of
  the entry's radius (0.1) when the system sweeps; the answer is the hit's
  distance to that end, 0 with no hit (`0x14061803C`). [2.5-static]
- **A body that does not follow.** Live, a mock player's puppet in soak
  (entity 0x9d2e08) had its root, meshes and `Collider` at its body
  (-915.0, 1877.5) while its grafted `VisibleObject`, `Senses` and
  `HitPhysicalQueryMesh`, its `NameplateCollider`, `npcTraceObstacle` and
  stub proxy stayed 278 m away where it was spawned: the soak runs' holds
  read the view traces 3.4 to 9.0 m from their end. The pair puppets of
  b35 (0x9d16f7, 0x9d174a, 0x9d179a: transform component an
  `entPlaceholderComponent`) had every component at the body. What
  leaves a mock's behind (its first placement, a snap): open.
  [2.5-verified] the positions

### 13.224 V's god modes: a quest's Mortal overrides hide them; a script's override only as SecondHeart (2026-12-06, Ghidra and disassembly of the 2.50 exe, live reads of instances a and c with `tools/re`, read-only; the pair-arms logs of main 27768759)

Source: `tools/re/decompile` of the `gameGodModeSystem` natives (their
handlers in `../coop-npcs-combat.md`), `tools/re/live.py instances
gameGodModeSystem` and its map read on instances a and c (02:1x); the
pair-arms run of 02:04 (guest on c).

- **Overrides hide god modes.** Per entity (map at system `+0x58`, nodes of
  0x30: `+0x08` the `EntityID`, `+0x10` the overrides, `+0x20` the god
  modes, both arrays of 16-byte `{type, source CName}`), `HasGodMode`
  (`0x140990a5c`) answers from the overrides when there is any (true if
  one has the type), from the god modes only when there is none.
  `AddGodMode` (`0x1409a4138`) adds to the god modes. [2.5-verified]
- **V in the test saves carries three `Mortal` overrides**, on instances
  a and c alike: sources `q005_escape_konpeki_garage`, `Quest node set
mortality (no source given)` and an unnamed one (`0xdef9909ff7290c42`),
  left by The Heist's quest. So `HasGodMode(V, Invulnerable | Immortal)`
  is false whatever `AddGodMode` added (`god on` read `has false`, V
  took every hit; §13.11's death under script god mode, likely the same).
  Other entities: quest overrides (`q105`, `mq050`, `sq018_storage`…),
  native ones with source `None` (all three types). [2.5-verified]
- **`EnableOverride` / `DisableOverride` act only under the source
  `SecondHeart`** (the natives compare it with the name
  `0x142b1cd70` registers): any other source is refused (false), so the
  revive's `tandem_revive` override never applied (Revive.reds); V's down
  comes from its health at the floor or the minimum. An enabled override
  replaces the type of one of the same source, else is appended; the
  effective type is the lowest present (Invulnerable 0, Immortal 1,
  Mortal 2; `0x1409a5174`). Tandem's test god mode (`GodMode.reds`) is
  that override; `god off` puts back vanilla's Immortal for a V with
  Second Heart. [2.5-verified] the natives; [2.5-untested] in game
- **Stat pool changes land after the hit**: a forwarded hit's `health
before -> after` around `DealDamages` read the same value (pair-arms,
  252.2 -> 252.2), and two shots 1 ms apart at 10 % health took V from up
  to down (each hit's floor, `DrainStatPool`'s and `CannotKillPlayer`'s,
  reckoned from the health before the other). The health pool's custom
  limit (`RequestSettingStatPoolValueCustomLimit`, NPCs' defeat floor,
  Bloodswell's on V) is the floor `GodMode.reds` sets at 1 %.
  [2.5-verified] the readings; [2.5-untested] the custom limit holding
  two hits in a frame
- `ProcessInstantKill` runs for every hit (`ModifyHitData`); it acts only
  on `hitFlag.Kill`. [2.5-verified]

### 13.226 A script array erased from two threads at once; AIWeapon.Fire and the AI's sub-actions run on job threads (2026-12-06, the soak-guest crash of main 27768759 on instance a: its minidump in the instance's `ReportQueue`, read offline; the 2.50 exe read; not run)

- **The crash.** `EXCEPTION_ACCESS_VIOLATION` reading `0x0` at
  `0x1407BB8A0`: `mov rax, [r8]; mov [rdx], rax`, the `Assign` of
  `entEntityID`'s type (`rcx` `0x144C4AEE8`), its source null. The caller
  `0x1407BB664` (an array's erase at an index, under the script opcode
  handler `0x1407BB560`: the array, then an `Int32` index, bounds checked,
  so `ArrayErase`) shifts each element down: for `i` from the index + 1
  while `i < size` (re-read at `+0xC` each pass), `Assign(element(i - 1),
element(i))`, then sets the size to one less (`0x1407BB740`). The element
  getter `0x14027C530` returns null for `i >= size`. A null source there
  means the array shrank between the loop's test and the getter: another
  thread erased or cleared it. A push cannot do it (it only grows the size;
  its new buffer is still read through the header). [2.5-static]
- **Where.** The faulting thread was a job worker (thread proc
  `0x140AE31CC`) deep in the script VM (interpreter frames `0x1402789A2`,
  `0x140278F82`, `0x1401B8FDF` about a dozen times over), with no tandem.dll
  frame; the heap is not in the dump, so the script function's name is
  not readable. Last lines: our NPCs 6 and 9 had the partner's puppet as
  combat target ("npc 6's shots at player 1 are fired and decided on their
  game") and both had just entered Shoot (`upper 6 -> 9`).
  [2.5-verified] the dump and log
- **The suspect it fits.** `TandemShots.Fired` (from the `AIWeapon.Fire`
  wrap) erased an NPC from `m_holdBy` (`array<EntityID>`) and
  `TandemShots.Shooting` (the `AISubActionShootWithWeapon.Update` wrap)
  pushed and erased there. Both run inside each NPC's behaviour, on the
  AI's job threads, several NPCs at once: two of our NPCs shooting at a
  puppet erase from one array at once. The thread check
  (`tools/scripts-threads.py`) looked only at per-entity classes and
  `cb func`s; a static of `AIWeapon` or an `AISubAction..._Record_Implementation`
  passed it. Now every AI class's wrap is checked, and what they keep is in
  fixed slots never resized (Shots.reds, Time.reds' `m_counters`).
  [2.5-static]
- **Reading such a dump.** The minidump (`Cyberpunk2077.dmp`, about 300 KB)
  holds the stacks and contexts only: the exception stream's context gives
  the faulting `rip`, `rsp` and registers; scanning that thread's stack
  from its `rsp` for addresses inside the exe and tandem.dll (the module
  list) gives the return addresses; `tools/re/asm.py` names the functions.
  [2.5-verified]

### 13.227 The hit queue's pipelines run in a parallel job, several hits at once (2026-12-06, the 2.50 exe read; not run)

- **Where DamageSystem runs.** Its `OnRegisterUpdates` (`0x140DABC88`)
  registers `[U]/DamageSystem` (tick group `FrameBegin`),
  `DamageSystem/ProcessHitEventQueue` (bucket mask `Character`, stage
  `PhysicsFlushBufferedState`), `DamageSystem/ProcessHitEventQueueFinish`
  (`Character`, `PhysicsExecuteAsyncQueries`) and
  `[U]/DamageSystem/CallbackUpdate` (`PostBuckets`): the registrar's
  arguments as RED4ext.SDK's `UpdateRegistrar` names them. [2.5-static]
- **The queue's job.** `0x14098C838` (the queue's update) swaps the queued
  hits out under a lock and hands them to a parallel for
  (`0x142195020`, its job named `DamageSystem/ProcessHitEventQueueJob`;
  `0x140274208`: as many jobs as the workers plus one, at most one per
  hit): each job (`0x142195C40`) runs its range of hits, one
  `0x14098BEC0` per hit, which calls the script `ProcessPipeline`
  (`0x14098B09C`, the name `ProcessPipeline;gameHitEventCacheData`) and
  then appends the hit's result to an array under a spin lock of its own.
  So every stage `ProcessPipeline` calls (`PreProcess`, `Process` and its
  `DealDamages`, `ProcessHitReaction`, `PostProcess`, and each wrap of
  them) runs on a job worker, two hits of one frame on two threads at
  once. They never overlap our script tick (a `DelaySystem` callback):
  §13.229. [2.5-static]
- **What follows.** A wrap of a DamageSystem method may change only the
  hit it runs (each hit is one job's) and queue the rest for the tick: the
  strike, forwarded hit and shown hit of ours are fields added to
  `gameHitEvent` (`tandemStrike`, `tandemForwarded`, `tandemShown`), set by
  the tick before it queues a hit (the queue's lock publishes them) or in
  the hit's own pipeline; what the tick must learn goes through
  `TandemStreaming`'s queues (a native hit on a puppet, a dropped fist
  fight hit's notice). `tools/scripts-threads.py` checks every DamageSystem
  wrap as a job-thread hook. [2.5-static]

### 13.228 An NPC's animation graph runs only while the local camera sees it: the right arm's look-at at a puppet out of sight (2026-12-06, live reads of instance a with `tools/re` during main 97d51c85's pair-arms, boss-placide and boss-pl-droid, read-only; the 2.50 exe read)

Source: instance a's memory (`tools/re/live.py`, `mem.py`), 02:05 to
03:32; the 2.50 exe (`tools/re/decompile`); `final.reds (2.50)`.

- **How the arm's status reaches the script.** `rightArmLookAtStatus` is
  a float variable of the NPC's animation graph (no such name in the exe).
  The root `entAnimatedComponent` keeps a watch list of graph variables
  (`animParameters`, +0x278: 0x30 each, the name at +0, the last value at
  +0x14, FLT_MAX until first read); `0x14053C978` reads each one after the
  graph runs and queues one `AnimParamsEvent` to the entity with every
  value, only when one changed (by more than an epsilon). The value is
  `animLookAtStatus` bits: `Active` 2, `LimitReached` 4,
  `TransitionInProgress` 8 (RTTI; the decompiled script's 0, 1, 2 are the
  declaration order). `GetLookAtStatus` is `(int)value & status`
  (`0x140E734D8`); `OnAnimParamsEvent` writes the shooting blackboard 0 on
  `LimitReached`, else 1 on `TransitionInProgress`, else 2 on `Active`,
  else 0. So the blackboard's 1, which `AIActionLookat`'s caller writes
  when it adds the `RightHand` look-at, stays while the graph's value does
  not move. [2.5-verified] the layout and the values read; [2.5-static]
  the functions
- **The look-at requests.** `LookAtAddEvent` is handled by the entity's
  `AnimationControllerComponent` (`0x140F05E10`, registered with that
  class): its look-at manager at +0x120 keeps the requests at +0x130
  (count +0x13C, 0x28 each: id, body part, the position provider's handle
  at +0x10, priority at +0x20; `0x1403A50D8` adds one) and sends every
  provider's position to the graph each frame (`0x14053D5E8`, vtable slot
  0x108). The shoot actions' `AIThreatSharedBeliefPositionProvider` (target
  at +0x50, tracker +0x60, offset +0x40) answers its fail-safe provider
  (+0x88) while the tracker sees the target: an `entSlotPositionProvider`
  on the puppet's `Item_Attachment_Slot` `Chest` (bone `Spine3`), its last
  answer at +0x90. Read live on pair-arms' gangers: 1.34 m above the
  puppet's root when it stood, 5 cm when the partner's V lay down. The
  target is right. [2.5-verified]
- **The graph out of sight does not run.** The root graph instance's
  update count (+0x2540): an idle game's crowd, 0 updates in 5 s for
  every NPC out of the camera's view; a puppet and a pair-arms ganger in
  view, about 3000 since they spawned. The Defender droid fighting the
  partner's puppet 3 m away, our V 30 m back behind a wall: 72 updates in
  the whole fight, its arm's value held at 10 (`Active` and
  `TransitionInProgress`) for 20 s, with and without a `RightHand` request
  (sampled every 0.1 s); Placide's read 0. Neither moves, so no
  `AnimParamsEvent` comes and the blackboard keeps its 1, while
  `Condition.IsInCameraFrustrum` (the frustum alone, no occlusion) is true:
  vanilla's pause held their fire for whole fights. The pair-arms gangers,
  seen, read 2 at 4 to 5 m. Our V never meets this: an NPC its camera does
  not see does not see V either. [2.5-verified]
- **The fix: the game's own forced visibility.** `GameObject.ToggleForcedVisibilityInAnimSystemEvent`
  (`:14229`) asks the `AnimationSystemForcedVisibilityManager` (`:127293`)
  to have `AnimationSystem.SetForcedVisible` animate the entity as seen,
  per source name; vanilla does it for an NPC's continuous attack
  (`:411952`) and a body clears its own when detached (`:11999`). An NPC
  we run whose combat target is a puppet is forced so, source
  `tandem_puppet_target` (`scripts/tandem/AnimFocus.reds`, each sharing
  round), and released when it turns away, dies, is no longer ours or the
  session ends; `tweaks/tandem/threats.tweak` no longer touches the pause.
  [2.5-untested]
- **What else a frozen graph held.** Anim events, the muzzle's and the
  weapon's slots, a melee box placed at bones: every behaviour of an NPC
  that reads its animation, out of the host's sight, at a puppet. Whether
  Sasquatch's grab (§13.199, its `Attack_GameEffect` box never meeting
  the puppet on the owner) was one of them is what its next run says.
  [2.5-untested]

### 13.230 A proxy's own shots against the shots handed to it: a hit names no shot, an NPC gun's shot is hitscan (2026-12-06, boss-placide's logs of main 97d51c85, the pair runs of d84e2489 and 7187afb5, and `final.reds (2.50)`; not run)

- **Both kinds land inside the 3 s window.** On the partner (boss-placide,
  03:29:46-03:30:24) the proxy fired 20 of the host's shots through
  `AI_ShootAt` (`TandemShots.Fire`), and also its own, through
  `AIWeapon.Fire` with its brain off (`left to fire`, said at 03:29:46):
  11 of those own type-10 hits on the partner's V were dropped as a
  proxy's own (`combat: a proxy's own hit's reaction/status effects
dropped`) only because no handed shot was younger than 3 s.
  `IsSimulatedHit` keys on the shooter and the time alone, so an own hit
  inside the window counts as a handed shot's: damage the owner never
  decided. [2.5-verified] the log readings; [2.5-static] the window's flaw
- **A hit names no round.** `gameHitEvent` holds `attackData`, `target`,
  the hit's position, component and computed values (`final.reds:53942`);
  `AttackData`'s `instigator` and `source` are the shooter for a bullet
  (the hit reaction reads `ScriptedPuppet.GetWeaponRight(source)`,
  `:184051`; `source` is the projectile only for grenades and launcher
  rounds, `:37103`). `attackTime` is no shot identity: the effect's
  pre-action `EffectPreAction_PreAttack` sets it to the sim time when the
  hit is processed (`:464368`). [2.5-static]
- **The round knows its shot's params.** `BaseBullet` (`:281758`) gets
  `OnShoot(gameprojectileShootEvent)` or `OnShootTarget` (its subclass)
  per shot, before any `OnCollision`; the event extends
  `gameprojectileSetUpEvent` (`owner`, `weapon`) with
  `params: gameprojectileWeaponParams` (`:177605`), the struct a caller
  hands `AI_ShootAt`. `OnCollision(gameprojectileHitEvent)` deals the
  round's damage through `DealDamage` (the projectile component's game
  effect, run with the hit instances), so a collision skipped there deals
  nothing. Vanilla's `AIWeapon.Fire` never sets
  `smartGunSpreadOnHitPlane` (`:173136-173330`). [2.5-static]
- **An NPC gun's shot has no round: it is hitscan.** `AIWeapon.Fire`
  calls `AIWeapon.SetAttackBasedOnTimeDilation` before `AI_ShootAt`
  (`final.reds (2.50):157878`); that sets the weapon's attack to its
  ranged attack's `NPCAttack()` (hitscan), and to `NPCTimeDilated()` (a
  projectile) only while `TimeSystem.IsTimeDilationActive()`
  (`:157936-157979`; `time.md`). `Shots.reds`' `Fire` takes the same path
  (Time.reds switches a slowed handed shot to the projectile). So at
  normal speed neither a handed shot nor a proxy's own spawns a
  `BaseBullet`, and no round event (`OnShoot`, `OnShootTarget`,
  `OnCollision`) runs for either. [2.5-static]; the runs agree: #546's
  guard (`Fire` marked its rounds' `smartGunSpreadOnHitPlane.Z`,
  `TandemShots.RoundMark`; wraps of `BaseBullet.OnShoot`, `OnShootTarget`
  and `OnCollision` read it, `TandemShots.RoundShot`) never saw a round in
  pair-shot-shape, pair-aggro, pair-combat-target and pair-blade-deflect
  at main d84e2489 and 7187afb5 (every `fired from its proxy` line: `0
marked, 0 a proxy's own, 0 of those stopped`), and is gone.
  [2.5-verified]
- **Used by `Shots.reds`:** the shot is the only place a proxy's own is
  told from a handed one: every `AIWeapon.Fire` of a proxy is dropped at
  its call (`TandemShots.ProxyFires`, from NpcAnims.reds' wrap), its brain
  on or off; the handed shots never go through it (`AI_ShootAt` from
  `Fire`), and the owner's shots at others are drawn from `NpcShot`, not by
  the proxy's AI. A proxy's own ranged hit on our V outside the window
  then came by another path: 3 of them register the state `shot rounds`
  (`SayRounds`; within the window such hits count as a handed shot's).
  Untested in game. [2.5-untested]
- **A boss's missile outlives a 3 s window.** Smasher's guided rounds are
  `rain_missile` (`RainMissileProjectile`, `final.reds (2.51):527768`): it
  climbs for `p1DurationMin`..`Max` (1.0 to 1.25 s; the 16 such records:
  0 to 4.25 s, the Chimera's the longest), then curves in at
  `p2StartVelocity` (20 m/s), and its blast (`royce_explosions`
  `default_explosion`) is of attack type Ranged, its owner the instigator.
  boss-late-join (2026-12-26 14:37): from 26 m the first blast came 3.04 s
  after the first shot; the blasts of 36.19 to 36.56 s, past the window on
  both games, were sent by the owner as its hits, and the V's game dropped 3
  as a proxy's own, `shot rounds` said while Smasher was alive (his
  periodic hits after his death are of type 2, Effect, and never counted).
  A guided shot stands 10 s for a blast on both games (`TandemShots.InFlight`).
  [2.5-verified] the log readings and the records; [2.5-untested] the 10 s

### 13.232 Which targets an NPC's senses trace: every one only near the local V, the local V alone farther (2026-12-06, Ghidra and disassembly of the 2.50 exe, `senses_tracing.csv` read from the archives; the pair-blade-deflect, pair-combat-target and pair-aggro logs of 2026-12-04 to 12-06 read, not run)

Source: `tools/re/decompile` of `0x1401F9C78` (the sense manager's
update), `0x140281CA0`, `0x1402819BC`, `0x14026837C`, `0x140268234`,
`0x140267AAC` (a sensor's traces), `0x14071D884` (`IsAgentVisible`),
`0x1409B47A0` (`senseVisibleObject`'s constructor), `0x140F06660`; the
archive file `base\gameplay\ai\senses_tracing.csv` (`tools/archive`);
`.cache/scenarios/pair-blade-deflect-{234255,020820,040216,053341}-on-a`,
`pair-combat-target-041130-on-a`, `pair-aggro-052847-on-a` (instance a's
host logs).

- **The ganger farther from the host's V is the blind one.** The two
  gangers spawn 4.47 m from the puppet, mirrored, facing the same way
  (`TandemThreats.SpawnByPuppet`): the one 6.4 m from the host's V read
  the puppet at 100, visible, even while neutral (020820), and struck;
  the one 9.8 to 15 m off read 0, not visible, for the whole fight in
  every run, and taunted. In 040216 the near one saw the puppet only once
  it stood 2.9 m from our V. NPCs hostile to our V too (pair-aggro) saw
  it at once. [2.5-verified]
- **The update (`0x1401F9C78`), every frame.** It lists the visible
  objects whose type is not `Undefined` (6), and apart the indices of
  those typed `Player` (4) and enabled. Per sensor (not `Undefined`): its
  NPC is near when its distance to the local player is within
  `max(sensor+0x144, sensor+0x140)` (the tick distance override that
  `SetTickDistanceOverride` writes, `0x14190FFF4`, default -1; and the
  sensor's own). Near, or its main tracked object is the player
  (`gameObject+0x1FC` bit 2, §13.218), it runs in full (flags bit 0);
  else it runs with flag 4 when it tracks or detects the player, or
  else not at all. With flag 4 the sensor's trace loop (`0x140281CA0`)
  goes through the `Player` indices alone. [2.5-static]
- **Which pairs are traced (`0x1402819BC` → `0x14026837C`).** A sensor
  traces a target by `senses_tracing.csv` (source type, target type,
  attitude: Never … Highest): Npc → Player hostile High, neutral Low,
  friendly Lowest; Npc → Npc any attitude Lowest, hostile High; Npc →
  Follower hostile High, neutral Low; Camera → Npc no row (vanilla's
  camera forces it, `SetForcedSensesTracing(Npc, …)`, and raises its tick
  distance to 100, `final.reds:148040`). A forced pair gets Lowest. The
  attitude is the attitude system's between the two (default neutral).
  Each sensor traces at most a budget of pairs an update. A new pair is
  traced only within the sensor's tick distance of the target, unless
  the sensor runs with flag 4. [2.5-static]
- **A visible object's type** is `Undefined` until a script sets it
  (`0x1409B47A0`; Panam's template sets none): `NPCPuppet.OnGameAttached`
  types an NPC's senses and visible object `Npc` (`:106870`), `Follower`
  by role (`:111367`); V is `Player` (`:45118`). A puppet's grafted
  `Senses` and `VisibleObject` keep their names, so the puppet is typed
  `Npc` like any NPC (the neutral NPCs that saw it, §13.154). Typed
  `Player`, it would join the `Player` indices, but the engine reads a
  `Player` target as the local player in places (`playerInPerception`, a
  `PlayerPuppet` handle). [2.5-static]
- **`IsAgentVisible(target)`** (`0x14071D884`) looks the target's entity
  up in the sensor's map (`+0x200`) and answers true if one of its
  visible objects is marked seen and is enabled (`+0x60` bits 0 and 1).
  [2.5-static]
- **LOD.** The senses component's slot `0x198` (`0x140F06660`) switches
  the component off on a LOD change carrying 0x10 unless
  `IgnoreLODChange(true)` was set (`+0x192`): vanilla sets it on a crowd
  NPC that turns aggressive (`:70008`). Not what the gangers met: the
  blind ganger saw our V at 14.7 m (053341). [2.5-static]
- **So:** an NPC farther than its tick distance from the host's V never
  traces a remote V's puppet, whatever its attitude, its squad (§13.205)
  or the puppet's visible object (§13.206). Our NPCs that are hostile to a
  puppet or within 50 m of one get the tick distance override past our
  V's distance (`combat::PuppetSightTick`, `Npcs.reds` `KeepSight`; a
  debug line `senses: our npc N … traces every target to D m`).
  [2.5-static] the mechanism; [2.5-untested] the fix
- **Still blind with the override, on a guest that owns the gangers**
  (pair-combat-target 13:29 and 06:34, 08:46, 07:06; main 4d80d2dc,
  partner c the owner). The override was set (50 m), the gangers 12 to
  15 m from the puppet, one facing it 0° (08:46) or 19° (13:29): detection
  0, not visible for 5 s to the whole 25 s (07:06: one saw it 11 s after
  it came). Not a height: the puppet stood at its V's height on the
  partner (z 36.2 both). Every shot read visibility 0 there
  (`TandemShouldHitAsPlayer` why 2), so the partner sent each one aimed
  to miss (`0 let land`), and our game's vanilla miss offset
  (`HandleMissed`, the shooter in low cover: muzzle 1.02 m over its
  feet) aimed 3.9 to 4.3 m under our V: the bullet struck the pavement
  5 m from the muzzle. The test's threat, injected while the puppet stood
  80 m off unseen, kept that spot (`InjectThreat` skips a known threat):
  the gangers ran back toward it, 73 m off, and stopped firing. The test
  NPCs' report now tells their tracker where each puppet is
  (`AddThreat`, every 5 s). The pair's trace (`0x1402819BC` → `0x14026837C`
  → `0x140268234`): a new pair within `max(+0x140, +0x144)` of the
  target, at an interval interpolated by distance per priority, the
  priority from the types and an attitude read through the context's
  vtable `+0x210` between the two entities; whether that reads the
  agents' overrides or the groups' relation (the puppet's
  `tandem_player_N` relations did not take: `engine alone: differs`) is
  open. [2.5-verified] the readings; [2.5-static] the trace;
  [2.5-untested] the test's fix
- **The pair's attitude is the agents' own, not the groups'.** The
  context `0x14026837C` calls through `+0x210` is the
  `gameIAttitudeManager` system (`0x140FF87D0` asks the game instance for
  the type at `0x143BC49B0`, which held `0x144D4EFF8`, that class's type,
  in instance a, read live 2026-12-06). Its slot `+0x210` of
  `gameCAttitudeManager`'s vtable (`0x143136860`) is `0x140268F64`: both
  entities' agents from its map at `+0x158`, then `0x1402694B8` (agent
  `+0xB8` → the manager's slot `+0x230`, `0x1402694DC`): the pair's
  per-agent attitude (map at `+0x190`) when set, else the groups' relation
  (`0x140269584`); neutral when either entity has no agent there. The
  native `AttitudeAgent.GetAttitudeTowards` (`0x1401993C4`) calls the same
  `0x1402694B8`: the senses read what `GetAttitudeTowards` answers, so
  `SetAttitudeTowards`/`ChangeAttitudeToHostile` on a puppet do reach the
  trace priority. In pair-combat-target 13:29 the partner's gangers read
  the puppet at attitude 2 (hostile, High) every report while blind, and
  the group relations had taken (259 of 270; `engine alone: differs` is
  a group the save changed at run time, or a proxy, which the per-agent
  copy covers on the first tick): the attitude is not why they were
  blind. Those gangers did not see the partner's own V either (12 m, in
  front, neutral, `V … visible false`), which a sensor at work does
  (053341): the sensor itself did not run. [2.5-verified] the system's
  type and the readings; [2.5-static] the calls
- **Live, instance c (2026-12-06, `senseComponent` instances).** The
  component's sensor is at `+0x120` (`IsAgentVisible` and
  `SetTickDistanceOverride` answer false without one); the sensor's own
  tick distance `+0x140` read 30.27 m on enabled NPCs, 150.08 m on one
  alerted, and 0 on every NPC whose component was off (`+0x8B`; held back
  or proxies, `TandemProxies.Pacify`); the override `+0x144` -1 or ours
  (50, 75: set on such NPCs too). The `npc hostile` report now says
  whether the NPC's senses are on and the `senses:` line whether the
  override reached a sensor, to settle the gangers' case on the next run.
  [2.5-verified] the readings
- **Senses off on an NPC we run is vanilla's (pair-car-gunfight-guest
  15:19 and boss-cerberus 15:17, instance a, main 3c490b35).** The test
  ganger read `its senses on true`, our V and the puppet at 100, visible,
  its combat target one then the other, from 2 s after its spawn until
  it lay defeated (15:20:40: `npcs: 92 lies defeated`); from then on
  `senses on false`, 0 threats. Cerberus read `senses on true` until
  `boss kill`, then `false`, `dead true`. Vanilla switches the component
  off on a death and a defeat (`SenseComponent.OnDeath`/`OnDefeated`,
  `ToggleComponent(false)`, `final.reds:155860`), on an incapacitated
  puppet (`ScriptedPuppet.OnIncapacitated`, `:21818`) and on a crowd NPC
  (`UnregisterAggressiveNPC`, `:130178`; on only while it is aggressive,
  `TriggerAggressiveCrowdBehavior`, `:146386`): the ambient NPCs' lines
  `senses: our npc … senses on false` (records our table does not name)
  are those. Nothing of ours turns an NPC's senses off but
  `TandemProxies.Pacify` (proxies, held-back NPCs), and an override of 0
  in that line means none (`SetTickDistanceOverride(-1)`). The report
  now adds `defeated`, the `senses:` line `crowd`. [2.5-verified] the
  readings; [2.5-static] the vanilla calls
- **Both gangers blind, the near one too (pair-blade-deflect
  2026-12-22 07:59:35, main 9cf16f2c, instance a; and 06:04:22, the
  tyger bikers of its gunfire step).** From their spawn 4.47 m from the
  puppet (6.4 and 9.8 m from the host's V) to the end, 12 reports: the
  puppet at detection 0, not visible, its visible object on, the sensor
  on with our override (50 m), while the near one saw the host's V
  (`V … visible true`). The test's injection made the puppet their
  hostile threat (status 3, seen false, believed 0 m off, its combat
  target, attitude 2); the knife ganger stopped 9 to 10.5 m off with its
  path done and struck nothing. Before (12-22 02:42, 12-21 07:36) the
  near ganger read the puppet at 100, visible, within 5 s, and in every
  sweep from 12-21 00:37 to 12-22 02:43 the knife's blows came from 1 m.
  No change in between touches the senses: `IsAgentVisible` is a lookup
  under the sensor's shared lock (2.50 `0x14071D9FC` → `0x1401FA8A4`, a
  find; `0x1422CA420` the lock),
  `TandemShots.Look` and the threat renewal only read. Why the senses
  never trace the puppet in such a run is open; the report now says
  where their visibility trace to it ends, when they last saw it and its
  angle from the NPC's facing (`TandemThreats.SightLine`).
  [2.5-verified] the readings; [2.5-static] the lookup
- **A just-spawned ganger's trace ends short, the same every time
  (pair-blade-deflect ×3, 2026-12-22 08:38 to 08:49, main 9c4aee8a,
  instances a and c).** The first report, 1 to 4 s after the spawn,
  read the puppet (not yet hostile, attitude 1) as `trace end 3.665669`
  and `3.494021 m short`, `last seen` never (3.4e38), the puppet
  4.472 m off and 26.565° off the NPC's facing (the spawn's offset of
  4 m and 2 m: √20 m, atan ½). Run 1's knife gangers, spawned there
  27 s later, read the same two values to the micrometre; runs 2 and 3
  read `3.285317` each. A pair never traced reads 3.4e38 there (same logs), so a finite
  value is a trace that ended, 0.8 to 1.2 m out from the NPC (vanilla
  reads the value as the blocker's distance from the target,
  `AITargetCond`, `:114482`). Within 5 s they read 0 and seen. What
  stood there is not said: the report now adds our own head-to-head ray
  by vanilla's `Sight Blocker` query when the trace fell short
  (`TandemThreats.SightRay`). None of the three runs stayed blind.
  [2.5-verified] the readings; [2.5-untested] the blocker

### 13.235 A boss's grab finds the Player collision layer alone: no puppet is on it (2026-12-06, `base\gameplay\game_effects\melee.es` read offline with `tools/archive/cr2w.py` from the archive cache, the boss-sasquatch logs of main d84e2489 and earlier, `final.reds (2.50)`; not run)

Source: `melee.es` (path hash `ecfcd0d6152cee6b`, root `gameEffectSet`);
boss-sasquatch 07:25 (main d84e2489, host instance a, partner c) and
04:47; `AISubActionAttackWithWeapon_Record_Implementation`
(`final.reds:411882`, `:411961`, `:412058`), `AIHumanComponent.GetScriptContext`
(`:111693`).

- **The grabs' sweeps.** The effect set `melee` has twelve tags. `swing`,
  `impact`, `forwardPush` and `stomp` query the collision layers Player,
  AI, Static, Dynamic and more; `grab`, `cerberus_grab_01`,
  `cerberus_grab_back`, `kurt_takedown_01`, `kurt_takedown_02` and
  `kurt_takedown_far_02` each have one `gameEffectObjectProvider_SweepMelee_Box`
  whose `physicsCustomFilterData.queryDetect` is `['Player']` (query
  mask 1), the filters `NoInstigator`, `IsNotInstigatorWeakspotFilter`,
  `OnlyNearestMelee` and `NoDuplicates`, and the executors
  `gameEffectExecutor_HitReaction` and `gameEffectExecutor_Finisher`
  (`gameRegular1v1FinisherScenario`: `grab` pairs
  `takedowns\animal_boss_grab_enemy.workspot` with
  `animal_boss_grab_player.workspot`, sync slot `ground_and_pound_sync_start`,
  `AttackerStandsStill_TargetSlidesAndRotates`). A game's own V is the only
  body on the Player layer; a remote V's puppet is an `NPCPuppet` (AI). So
  on its owner a grab at a puppet finds nothing, whatever its aim, reach or
  the puppet's animation (§13.228's forced visibility changed nothing:
  26 grabs in 40 s at 1.27 m, 0.7 degrees off the boss's facing, none
  entered the pipeline). The archive cache's other Player-only queries
  are two `plasmaShot` rays, a smoke grenade's and a `minor_flash`; a
  second melee set (with `swing_MantisBlades` and `bodyslam`, V's own) has
  a `stomp` sphere of Player, Vehicle, Destructible and Debris.
  [2.5-verified] the resource and the readings
- **Where it lands.** On the victim's game the proxy's own grab, when its
  replayed animation made one, swept that game's V: boss-sasquatch 04:47
  (the partner's V in workspot `0x511d8ea2cd40c016` 12.8 s, its puppet
  wearing `NetwatcherGeneral` on the host, which then went on to its
  hammer and its blows landed on the puppet) and boss-animals (§13.208).
  With the proxy held by our controller (07:25) it made none: the boss
  grabbed for 40 s. [2.5-verified]
- **The hand-over.** The owner's wrap of `AttackWithWeapon` queues an
  attack it started at a puppet whose effect only finds a player
  (`combat::OnlyTargetsGameLands`: effect `melee` and one of the six tags;
  natives on the AI's job thread); its tick sends it to that V's game as an
  `NpcShotAt` with `kShotAtMelee`, `attack` the
  `AISubActionAttackWithWeapon` record (protocol 42). That game's proxy
  makes it with vanilla's own `AttackWithWeapon` in its behaviour context
  (`AIHumanComponent.GetScriptContext`): the weapon from the record's
  slots, `PrepareAttack`, `FillEffectData` (an `Attack_Melee` record's box
  along the proxy's facing), `StartAttack`. Its sweep meets that game's V;
  the hit (`NPCGrabAttack`, kept as the pair's: `combat::InPairedGrab`)
  puts the grab's effects on it and the finisher plays the pair. Logs:
  `shots: npc N's … at player P handed to their game` (owner), `shots: npc
N's … at us made by its proxy` (victim). [2.5-untested]

### 13.238 How a vehicle quickhack ends (2026-12-06, the 2.50 exe disassembled and decompiled, `final.reds (2.50)`; not run)

- `VehicleObject.ActivateNetrunnerQuickhack` (native `0x142B9828C`) sets
  its flag on the vehicle (ForceBrakes: byte +0x6F0, read by
  `IsVehicleForceBrakesQuickhackActive`; Accelerate: +0x6F1, read by
  `IsVehicleAccelerateQuickhackActive` `0x1414B4DDC`), reads a duration
  from a TweakDB flat and queues a delayed event of its own with the
  type at +0x40. Its handler on the vehicle, `0x142B95930` (registered with
  the vehicle's events at `0x140B4D13C`, its only reference), clears the
  flag (type 0: +0x6F0, type 2: +0x6F1) and sends the quickhack event with
  `active` false (`VehicleForceBrakesQuickhackEvent`,
  `VehicleAccelerateQuickhackEvent`). So the engine ends each hack after
  its length, whoever drives. A scan of `.text` for byte stores at +0x6F1
  finds only these two.
  [2.5-untested]
- A V's car hacked by police netrunners is stopped by
  `ForceBrakesUntilStoppedOrFor(HackLoopDurationInGoodSpot)` alone
  (`PreventionSystemHackerLoop.StopVehicle`, final.reds (2.50):184704);
  its end event only stops the `immobilized` effect: the wheel comes back
  when the brakes let go. `ForceBrakesUntilStoppedOrFor`'s optional
  `vehicleForceBrakesCallbackListener` hears that end
  (`OnForceBrakeComplete(wasInterrupted)`, final.reds (2.50):215075).
  Tandem applies a partner's brakes hack this way and logs the end
  (`hacks: the car we drive is ours again`, scenario `pair-car-hack`).
  [2.5-untested]

### 13.241 Vanilla Cerberus: a hunt with no ordinary attack, a body nothing hurts; what boss-cerberus checks (2026-12-06, `final.reds (2.50)`, q305's quest phases read offline with `tools/archive/rdar.py`, the boss-cerberus logs of 2026-12-06 00:13 to 11:28; not run)

Source: `final.reds (2.50)`; `ep1\quest\main_quests\q305\phases\`
`q305_06_outer_bunker.questphase`, `combat\q305_06_outer_bunker_combat.questphase`,
`q305_06_ob_killrooms.questphase` (their name tables); boss-cerberus
evidence 00:13, 00:23, 04:48, 09:40, 11:28 (host instance a, partner c);
§13.209, §13.218.

- **No ordinary attack.** Its behaviour (§13.209) holds only the grab
  (front `CerberusGrabAttack01`, back) and, out of reach,
  `CerberusRangedKillTask` (`:459761`: its `CombatTarget` teleported to
  (−2174.81, −2376.33, −192.68)). The grab's effects
  (`BaseStatusEffect.CerberusGrabAttackEffect01`, `…Back`) end in
  `ForceKill`; `DeathEvents.OnEnter` (`:530848`) skips the `dying` effect
  for a V wearing either. q305's outer bunker phases wait on those effects
  on the player (`questCharacterStatusEffect_CondtionType`, the nodes
  `cerberus_attacks`) and kill V (`questCharacterManagerCombat_Kill`); the
  killrooms (`cerberus_cannot_reach`, `cerberus_instant_kill_from_behind`,
  scene `q305_08h_outer_bunker_killroom`) are its kill where it cannot
  reach. So a V it grabs is dead, never hurt. [2.5-verified] the scripts
  and the phases' names
- **Nothing hurts it.** The record (`Character.Cerberus_NPC_Base`, what
  `kind:cerberus` spawns) gives immortal god mode, the `IsInvulnerable`
  stat and a `Health` stat of 0 (§13.218; the host logs `cannot die now
(immortal or invulnerable)` at its spawn), the same on every game: our
  test spawn carries it, no quest adds it. Its behaviour adds
  `BaseStatusEffect.Invulnerable` at a grab (11:28:34.51 `Grab`, the
  effect 30 ms on, mirrored in its `BossState`). No knockdown and no
  hit reaction (`:172242`, `:173261`), never tagged (`CanBeTagged`,
  `:21563`), no highlight (`:253981`); a hit only skips its pre-alert
  (`CerberusComponent.OnHit`, `:290251`). The partner's punches on its
  proxy: `strike on N deals no damage here` on the host (09:40).
  [2.5-verified]
- **Its detection.** `CerberusDetectionCombat` (`:291259`) is true while
  the local player's detection is at most 99.9 (not yet seen);
  `CerberusDetectionOpticalCamo` (`:291958`) true once a cloaked player is
  detected at 1 or more, which runs `CerberusOpticalCamoVisibilityChange`
  (`:292161`: removes `Ability.CanSeeThroughOpticalCamos`): until then it
  sees through a cloak. 11:28: both Vs at 100 within 4 s of the spawn, the
  partner 3 m off, ours 30 m: it targeted the partner, then ours 13 s on
  (no path to it). [2.5-verified]
- **In co-op.** Every grab of the partner's V in these runs landed on the
  partner's game (`npc hit applied to our V: 261538 … a paired grab's
blow`), which put it out (`killed outright`, god mode or not) and up
  beside the host's V 5 s later (revive.md): vanilla's death, the
  session's out. The owner hands its grab at the puppet over
  (§13.235, 09:40 and 11:28). Nothing breaks a vanilla mechanic; the
  scenario's generic hit check failed only because its marks cut the grab
  that came in the first 5 s (11:28), and it awaited ordinary blows.
  boss-cerberus now checks the grab and the out from the fight's start
  (`BOSS_GRAB`), its health unchanged on both games (`BOSS_INVULNERABLE`)
  and the cloak seen (`a cloaked V seen true`). [2.5-verified] the logs

### 13.246 What takes a thrown blade's copy: only a release to the projectile pool; vanilla's releases ask before the tick binds the copy (2026-12-06, the 2.50 exe decompiled with `tools/re/decompile`, `final.reds (2.50)`, combat-throw-knife's logs of 16:37 and 18:24 on instance c; not run)

- **The pool destroys only what is free.** A projectile entity comes from
  `gameObjectPoolSystem` (vtable `0x1431A6E80`). Its update (`0x140F38308`,
  registered by slot 0x108 `0x140DAB38C`) walks each template's entry: a
  reservation count (+0x14), a linger timer (+0x4C, reset to +0x50 while
  reserved), the in-use list (+0x30, count +0x3C). It removes an entry, or
  shrinks its free list on a timer (+0x40), only while the in-use count is 0. `Release` (script native `0x1406416AC` → slot 0x1D0 `0x14064175C`)
  moves an entity from the in-use list to the free list (+0x20). So an
  in-use projectile is never destroyed by the pool: it leaves the world
  only once something released it. [native]
- **A spawner's detach.** `gameprojectileSpawnComponent` (vtable
  `0x14308BF98`) reserves 3 of each of its `projectileTemplates` at attach
  (slot 48 `0x140E463AC` → pool slot 0x1B0) and at detach (slot 50
  `0x140A84618`) releases the projectile attached to it (its handle at
  +0x180, a `SpawnerAttachEvent`'s) and drops its reservations (pool slot
  0x1B8 `0x140642060`: the count only, nothing destroyed). A launched
  projectile is not the spawner's: its weapon going does not take it.
  [native]
- **Who releases a thrown blade.** `MeleeProjectile` releases only through
  `TryToReleaseProjectile` (`final.reds (2.50):520968`): its touch pickup
  (`OnInteractionActivationEvent`, any activation, no layer check), its
  lifetime (`OnMaxLifetimeReached`), and its weapon's `ThrowRecovery` pool
  reaching its maximum (`ThrowingMeleeReloadListener`, registered in
  `OnProjectileInitialize` on the thrower's weapon and never unregistered:
  a pooled blade reused later still hears the earlier weapon's refill).
  [2.5-untested]
- **combat-throw-knife on instance c.** The host's copy of a guest's stuck
  knife was gone 1.6 s after its stuck end at most (18:27:17.556, found
  at the tick's 2 s check, 19.122; at 16:39 both throws' copies were gone
  before the pickup), no prompt mark on it in the screenshot; on instance a
  (09:09, 10:15) it stayed. Our wrap refused a copy's release only once
  the tick had bound it (`TandemThrows.Bind`, entity id in `m_copyIds`), a
  frame after its shot since the hooks only queue (main 42f7ab39); a
  release asked by one of the three above in between went through, and
  the pool later destroyed the freed knife. Which of the three asked was
  not read. [unverified] Tandem now knows a copy at its set-up (its owner
  a puppet: `MeleeProjectile.m_tandemCopy`, cleared with
  `m_tandemRelease` for a reused projectile) and refuses all three until
  its owner's word (`combat::BladeGoes`; combat-coverage.md, "Throws").
  [2.5-untested]

### 13.412 A boss's grab of V is a finisher pair whose V half has no third-person animation (2026-12-20, `melee.es` and the six pairs' workspots and anim sets read offline from the 2.50 archive cache with `tools/archive/cr2w.py`, the 2.51 scripts and RTTI; not run)

Source: `base\gameplay\game_effects\melee.es` (`ecfcd0d6152cee6b`), the
workspots it imports and their anim sets, in `~/.cache/tandem/archive-2.50`;
`final-2.51.reds` (`WorkspotGameSystem`, `ExtendedWorkspotInfo`); `rtti.json`
of 2.51 (`workWorkspotAnimsetEntry`, `animAnimSetup`,
`gameRegular1v1FinisherScenario`).

- **The pairs.** Each grab tag of `melee` (§13.235) has a
  `gameEffectExecutor_Finisher` (`alwaysUseEntryAnims`) with one
  `gameRegular1v1FinisherScenario`: `attackerWorkspot`, `targetWorkspot`,
  `syncData[].syncAnimSlotName`, pivot
  `AttackerStandsStill_TargetSlidesAndRotates`. Six: `grab`
  (`takedowns\animal_boss_grab_enemy.workspot` /
  `animal_boss_grab_player.workspot` = `0x511d8ea2cd40c016`, slot
  `ground_and_pound_sync_start`), `cerberus_grab_01`
  (`enemy_cerberus_takedown` / `player_cerberus_takedown`, the same slot,
  clip `finisher_01`), `cerberus_grab_back` (`…_back`, `0x08055a033756aed9`,
  clip `finisher_back`), `kurt_takedown_01`, `_02`, `_far_02`
  (`kurtz_{far,close}_takedown_{enemy,player}[_02]`, slots
  `kurtz_far_takedown_01`, `kurtz_close_takedown_01`,
  `kurtz_far_takedown_02`; two attach Kurt's knife, `KurtKnife`).
  [2.5-verified]
- **V's half is the first person's alone.** Every target workspot has
  anim sets for `player_man_skeleton.rig` and `player_woman_skeleton.rig`
  only (`pma_male_ground_and_pound_sync`, `pma_ground_and_pound_sync`,
  `pma`/`pwa_005__militech_cerberus_takedown_sync`, `pma`/`pwa_kurtz_takedown`);
  `man_base`, `man_big`, `man_fat`, `woman_base` are listed with no anim set
  (`animations` empty, its `hash` the FNV offset basis), and the pair plays
  the target workspot, so nothing plays V's half on a base rig (the named
  paths hold `mm_`, `pma_` and `mch_` sets of these clips only; the
  animation archive was not read whole). The attacker workspots have the
  boss's rig (`man_massive`, `mch_005__militech_cerberus`, `man_big`).
  So no third-person body can play V's half. [2.5-verified]
- **An empty set was read as authored.** `engine/poses.cpp` and
  `tools/archive/poses.py` took every listed rig: the grab's workspot read
  as authored for the puppet (`v-poses-2.50.tsv`: "tpp"), and the owner's
  puppet tried to play it (§13.209: "which the puppet then played"). Both
  now skip a set with no cinematic, gameplay or loading anim set; the audit
  rerun offline from the cache. [2.5-verified] the data, [2.5-untested] the
  fix
- **V's game knows it is in a pair.** `WorkspotGameSystem.GetExtendedInfo(V)`
  gives `ExtendedWorkspotInfo.playingSyncAnim` (vanilla reads `isActive` of
  it for the player, `GrappleMountDecisions`); whether it is true through
  a finisher's clips is for the game to show (`activities: our V plays its
half of a pair with an NPC`). The pose stream already carries V's whole
  body (`pose-streaming.md`): Tandem shows the pair that way
  (`fpp-poses.md`, "A pair with an NPC"). [2.5-untested]

### 13.413 The finisher plays an NPC target as one; V's hit capsule is the one shape a grab's sweep finds (2026-12-20, the 2.50 exe decompiled with `tools/re/decompile`, `melee.es`, `collision_presets.json` and `player_wa_fpp.ent` read offline from the 2.50 archive cache; not run)

Source: the 2.50 exe (`.cache/re/Cyberpunk2077.exe`, `rtti.json`'s vtables);
`melee.es` (§13.235), `engine\physics\collision_presets.json`
(`0b2a5c0b960e447b`), `base\characters\entities\player\player_wa_fpp.ent`
(its compiled components' names and types); `final-2.51.reds`.

- **The executor checks no target.** `gameEffectExecutor_Finisher`'s
  process (vtable `0x14310a008` slot 37, `0x142ae352c`) takes the effect's
  instigator and its shared target entity, both non-null; an instigator
  that is the player (`0x142ae4a04`: the player system's player) with
  `InfluencedByPlayerCostBlock` runs a stat cost check (`0x142ae1e64`);
  then each `finisherScenarios` entry's slot 27. No class, tag or
  player test of the target. [2.5-verified] (decompiled)
- **The scenario queues it on the attacker.**
  `gameRegular1v1FinisherScenario` slot 27 (`0x142ae3794`) packs both
  workspot resources, the attacker, the target and the two flags into a
  job (`0x142ae1178`, callback `0x142ae3afc` → `0x142ae16f4`), which stores
  the request on the attacker's `gamePuppet` (`+0x610`, under the lock at
  `+0x608`: `0x142ae3e90`). The attacker's update takes it
  (`0x1401f8664`) and plays it (`0x142ae2188`). [2.5-verified]
  (decompiled)
- **The pair plays an NPC target.** `0x142ae2188` refuses only a target
  already in a workspot (`0x1405dbb98` on the workspot system: nothing
  played) and a pair whose sync slot neither workspot holds
  (`0x142a844dc`); it stops the attacker's own workspot, then starts each
  half by the entity's kind: `IsPlayerControlled` (`gameObject+0x1fc &
4`, `0x142604f6c`, §13.121) takes the player's path (`0x1407e5744`),
  any other entity the NPC's (`0x142a84760`). So a puppet (an `NPCPuppet`,
  not player-controlled) is played the target workspot as an NPC; its
  workspot has no anim set for the base rigs (§13.412): what that plays on
  the puppet's rig (nothing, the entry, a refusal) is for the game to
  show. The boss's half does not depend on it. [2.5-verified] the paths,
  [2.5-untested] the puppet's half
- **V's hit capsule.** `player_wa_fpp.ent` has an `entColliderComponent`
  named `HitPhysicalQueryMesh` with a `physicsColliderCapsule` whose
  `physicsFilterData` is the preset `Player Hitbox` (QueryDetect `Player`
  and `Shooting`, no collision type: query only, "Reserved for Player's
  HitSphere"), beside its `gameHitRepresentationComponent`. The grabs'
  sweeps query `Player` alone (§13.235) through the filters
  `NoInstigator`, `IsNotInstigatorWeakspotFilter`, `OnlyNearestMelee`,
  `NoDuplicates`: none asks for the player. So a body carrying a copy of
  that capsule is found by them as V is. Tandem clones the live V's
  component into each puppet (`Body.reds` `GiveCapsule`, named
  `TandemGrabCapsule`), off but while a boss its game runs grabs at that
  puppet (`Grabs.reds`); `IComponent.Toggle` turns it on and off, as
  `PuppetDriving.reds` does the Player Blocker. Whether a clone of a live
  component carries its filter, and whether the sweep then finds it, is
  for the game to show (`grabs: npc N's grab landed on player P's puppet
here`, scenario `boss-grab-owner`). [2.5-verified] the data,
  [2.5-untested] the clone
- **Seen in game** (2.51, `boss-grab-owner`, 2026-12-21): a Cerberus's
  grab at a puppet 3.0 m off, its capsule on: the boss's `MyAttackHit` AI
  event 68 ms later and `WorkspotStatus.SyncAnimation` on the boss 30 ms
  after that (its finisher pair started, which only the sweep's find
  queues); on the puppet only `damage_over_time` hits reached the damage
  pipeline, none of the grab's `melee` effect. So the clone is found and
  the pair plays, and a landed grab is told by the boss's pair, not by a
  hit. [2.51-tested] the pair started, [unverified] the puppet's half
- **V's half needs V's game.** The player's path is reached only from a
  finisher on V's own game (no script entry point starts it: `StartFinisherEvent`
  is V's own finisher on an NPC). So V's half is that game's proxy making
  the grab as told; the owner's decision is that it landed
  (`kShotAtLanded`). [2.5-verified] (no other caller found in the scripts)

### 13.424 Cerberus's grab sets its victim's maximum health to 0 for as long as its effect lasts (2026-12-21, TweakDB read with tools/archive/tweakdb.py; seen in game)

- `BaseStatusEffect.CerberusGrabAttackEffect01` and
  `CerberusGrabAttackEffectBack` have no duration record; their package's
  effectors: two `TriggerContinuousAttackEffector`s (the pair's blows), an
  `ApplyStatusEffectEffector` of `BaseStatusEffect.ForceKill`, and an
  `ApplyStatGroupEffector` whose group holds `BaseStats.Health`
  Multiplier 0.0 (and an Additive 1.0 of another stat). Vanilla's V dies
  under it. A co-op V that went out and got up kept it: 0 points under a
  full bar, `test query: health = 100` and `health points = 0` (boss-cerberus
  and every pair after it on the partner, 2026-12-21; its HUD showed a full
  bar reading 0). `SasquatchGrabAttackEffect` holds only its three
  continuous attacks. Taken off our V as a pair lets it go, as it gets up
  and at a test reset (`TandemGrabs.ShedVictimEffects`). [2.51-offline] the
  records, [2.5-verified] the 0 points

### 13.427 Cerberus's grabs all start in AISubActionAttackWithWeapon; a proxy's own tree grabbed its V before the owner did (2026-12-21, 2.51 `tweakdb_ep1.bin` read with tools/archive/tweakdb.py; the boss-cerberus logs of 2026-12-21 07:22 and 10:02 read, not run)

Source: TweakDB (2.51), each record's type from the records table;
boss-cerberus 07:22 and 10:02 (host instance a, its partner's log
beside it); `final-2.51.reds` (`AISubActionCreateGameEffect`).

- **One way in.** `NPCAttacks.SpecialGrabCerberus`, `…Back` and
  `…WhenCannotReach1` hold the same ten inline records; `_inline5` is the
  one `AISubActionAttackWithWeapon` (the type of the record the owner
  queued in boss-grab-owner) and names the attack
  (`NPCAttacks.CerberusGrabAttack01`, or `CerberusGrabAttackBack` for the
  back grab). None of the others has an `effectName` or `effectTag`
  (`AISubActionCreateGameEffect`'s fields): no grab starts its game effect
  outside AttackWithWeapon, on the owner's game or a proxy's.
  [2.51-offline]
- **The owner sees it there.** At 07:22 the owner's back grab started at
  the puppet 1.5 s after the boss picked the partner (`threats: … starts
at puppet`, 1.3 m off), landed on its capsule and was handed
  (`kShotAtLanded`). [2.5-verified]
- **The proxy grabbed first.** At 10:02 the partner's V was teleported
  beside the boss on its own game about 1 s before its puppet reached the
  boss on the owner's (the puppet's first placement there, 26.54); the
  partner's proxy, its tree running with its brain off (§13.211), grabbed
  its V at 26.42, 1.9 s after the owner's boss picked the partner, and the
  owner never started a grab (no `threats:` line) while that pair held
  the partner. Its blows were kept as a pair's no owner decided. Since:
  a proxy's own grab is refused before it starts; it makes only the grabs
  its owner hands it (`combat::RefusesProxyGrab`, `Shots.reds` `Grab`).
  [2.5-verified] the readings, [2.5-untested] the refusal

### 13.429 Cerberus's grab also puts `TakedownsUnequipWeapons` (9999 s) on its victim: in any workspot, a seat included, it keeps hands empty (`TemporaryUnequipDecisions`); a V that got up drew nothing from a seat (2026-12-21, 2.51 `tweakdb_ep1.bin` read with tools/archive/tweakdb.py; `final-2.50.reds`; pair-car-gunfight 14:12 after boss-grab-owner 14:10, logs read, not run)

- `NPCAttacks.CerberusGrabAttack01`'s `statusEffects`: its
  `CerberusGrabAttackEffect01` and `BaseStatusEffect.TakedownsUnequipWeapons`
  (tag `Debuff`, no package, duration 9999 s). Its only script reader is
  `TemporaryUnequipDecisions.IsTemporaryUnequipRequested` (final.reds
  2.50:545455): in the Locomotion state `workspot`, the effect asks for
  empty hands. A vehicle seat is a workspot, so the passenger's draw
  (the driver combat weapon request) never left empty hands and the seat
  never entered combat (`CombatDecisions`, `CanTransitionToCombat`):
  mode 0, while on foot a draw still worked. Vanilla's V dies under the
  grab; a co-op V that got up kept it (pair-car-gunfight and its guest
  failed on that partner until it restarted). Its other source is
  `ForceKurtStatusEffect` (Kurt's behaviour, his scene). Taken off with
  the grab's other effects (`TandemGrabs.ShedVictimEffects`); a reset
  with it still on fails. [2.51-offline] the records, [2.5-untested] the
  workspot rule

### 13.431 A dismemberment request names ragdoll bodies, and the engine picks the wound that cuts them (2026-12-21, the 2.50 exe decompiled with `tools/re/decompile`, RED4ext.SDK `DismBodyPart.hpp`, the RTTI dump; pair-arms' logs of 2026-12-21 13:31; not run)

- `gameDismBodyPart` is a mask of `physicsRagdollBodyPartE` bits: `HEAD`
  1, `LEFT_ARM` 14 (upper arm 2, forearm 4, hand 8), `RIGHT_ARM` 112,
  `LEFT_LEG` 896, `RIGHT_LEG` 7168, `BODY` 8192; `gameDismWoundType`
  `CLEAN` 1, `COARSE` 2, `HOLE` 64. The thrown body's 7168 above is
  `RIGHT_LEG`, one limb. [2.5-untested]
- `DismembermentComponent.DoDismemberment` (native `0x14183eef0`,
  registered at `0x14141d5c0`; the RTTI dump shows no handler for it)
  makes a request {wound -1, part, wound type, strength, critical, debris
  path, debris strength} and queues it on the entity's dismemberment
  state (`0x14260d6f4`, `0x14164d9e4`): 4 pending at most, a part already
  pending dropped, a wound type outside the three dropped. Wound -1 leaves
  the wound to the engine: an appearance's wounds
  (`entdismembermentWoundResource`: name, wound type, `BodyPart` a
  `physicsRagdollBodyPartE` mask, a cull object naming a ragdoll body
  index) may cut a limb at more than one joint, and which one a request
  gets is decided where the queue is processed (not found). No script
  call names a wound. [native]
- `GetDismemberedLimbCount` (`0x141301ca0`) counts the bits of the
  entity's dismembered mask (its state's +0x378, read by `0x141301da0`)
  in its flesh and cyber masks: ragdoll bodies, not limbs. [2.5-untested]
- For co-op: `NpcWound` carries the limb and the wound type, and a copy
  asks for the same; that both engines cut it at the same joint is
  unproven. pair-arms' partner (2026-12-21 13:31) laid a ganger's copy of
  20 bodies against its owner's 22, the kill before its logs began. Both
  games now log the bodies a cut took (`outcomes: proxy N's body cut as
its owner's`, `corpse: npc N at rest`, the `corpse pose` fallback).
  [2.5-untested]
- pair-arms on `794f004c` (2026-12-21, instances a and c): npc 19's and
  npc 30's owners read 3 flesh bodies cut at rest (npc 30: 20 bodies told);
  their copies, cut in the frame of their `Kill`, alive and not
  ragdolling, laid a ragdoll of 21 (npc 30) or none. A count read in the
  frame of the request reads 0 whatever the cut does (the request is
  queued, above): only the counts at rest compare. So a copy is now cut on
  its ragdoll, and cut again when it keeps more bodies than told
  (`npcs::WoundDue`, `RecutDue`). [2.5-verified] the counts,
  [2.5-untested] that a cut on the ragdoll takes them
- **Which of a ganger's 22 ragdoll bodies a clean cut takes** (corpse-limbs,
  instance a, 2026-12-27, each cut asked on the ragdoll): the left arm 16 and
  20, the right 17 and 21, the left leg 7 and 18, the right 8 and 19, 3 flesh
  bits each; the head none (22 told, 1 flesh and 1 cyber bit). A coarse cut of
  the right leg took 19 alone (2 flesh bits, 2026-12-26). Read by matching each
  to whole corpses of other gangers. [2.51-verified]

### 13.439 A target tracker's threat status: set once when the threat is made, an unknown one settled only while seen (2026-12-22, Ghidra of the 2.50 exe; boss-grab-owner's logs of 2026-12-22 and 12-21 read, not run)

Source: `tools/re/decompile` of `0x140259fd8` (`AddThreat`),
`0x140749e4c` (a threat made), `0x1401c18e8` (its status updated),
`0x14021a164` (the tracker's update), `0x1404cbfcc` (`GetHostileThreats`),
`0x140c094fc` (`RemoveThreat`), `0x14021d9d4` (a threat by entity),
`0x14021d560` (a threat into `TrackedLocation`), `0x140259a18`,
`0x140259a78`; `.cache/scenarios/boss-grab-owner-{022625,011519,020112,072516,100342,114528,141053}-on-a`
(instance a, the host).

- **Status and seen.** A threat's status (`AITrackedStatusType`: 0
  unknown, 1 friendly, 2 neutral, 3 hostile) is its `+0x2b4`, what
  `TrackedLocation.status` reads; `visible` is bit 8 of its `+0x2b8`, bit
  0x10 a forced detection. `GetHostileThreats` lists the status-3 ones.
  [2.5-static]
- **Made once.** `AddThreat(et, isHostile, …)` looks the entity's threat
  up (`0x14021d9d4`); only when there is none does it make one
  (`0x140749e4c`), status 3 if `isHostile`, else 0. A threat that exists
  gets its place and accuracy, never a status. Vanilla's
  `TargetTrackingExtension.InjectThreat` adds only when the entity is not
  already a hostile threat, so it cannot change an unknown one either.
  [2.5-static]
- **Settled only while seen.** Each update (`0x14021a164` → `0x1401c18e8`)
  sets a threat's status from the pair's attitude (hostile 3, neutral 2,
  friendly 1), but skips a threat of status 0 that is neither seen nor
  force-detected. An unknown threat never seen stays unknown, whatever the
  attitude. [2.5-static]
- **Who makes an unknown one.** A listener's `0x140259a18(entity, true)`
  makes a status-0 threat when there is none (`0x140259a78`), `false`
  drops it (`0x140259d68`): the senses' tracking, read from what it does,
  its caller (a vtable slot) not found. [2.5-static]
- **Removal waits for the update.** `RemoveThreat` marks the threat
  (`+0x2b8 |= 0x800`); the next update calls its listeners and erases it.
  Until then the lookup finds it, so an `AddThreat` right after the
  removal changes the marked threat and makes none. [2.5-static]
- **boss-grab-owner 2026-12-22 02:26 (main 2bfae258).** The Cerberus's
  first report, 2.1 s after its spawn, read `1 threat(s) in all`, player
  7 at attitude 2, detection 84.3, not visible, `0 hostile threat(s)`,
  state Relaxed; the partner's V had moved 3 m from it 0.6 s before (the
  puppet moved by its controller, no snap, no arrival hide). Detection
  fell to 0 by 02:26:51; the threat stayed (the test makes it persistent
  each report); the Cerberus never took the puppet. In the six runs of
  12-21 and 12-22 that passed the step, the first report read `0
threat(s)`, detection 0: the report's injection made the threat,
  hostile, the detected mask followed in 0.1 to 0.2 s and the target in
  0.5 s. Every run read the puppet not visible at 3 m, before and in
  combat (detection climbing to 94 to 97 with it), so the Cerberus did
  not see the puppet in any; why it saw it enough to reach 84 in one, and
  what its senses read the puppet by, are open. [2.5-verified] the
  readings; [2.5-static] the mechanism
- **2.51.** The same functions by their address-library hashes (2.51
  addresses: `AddThreat` `0x141fca4f0`, a threat made `0x141fc3b60`, its
  status `0x141fc3040`, the update `0x141fc5f90`, `RemoveThreat`
  `0x141fcac50`, the lookup `0x141fc2810`, the listener `0x141fc1150` →
  `0x141fc5080`), decompiled from the 2.51 exe: recompiled (no byte
  match, callees inlined), the same logic at the same offsets: the
  status passed (`-(isHostile) & 3`) only to a new threat, an unknown one
  skipped unless `+0x2b8 & 0x18`, removal by `0x800` and erased in the
  update (`+0x2ec`), the listener's new threat status 0. Vanilla's
  `TargetTrackingExtension` scripts are the same in 2.50 and 2.51.
  [2.5-static]
- **For co-op.** An NPC asked to fight a puppet it holds as an unknown,
  unseen threat takes it off and injects it again once the tracker has
  dropped it (`TandemThreats.Renew`, its wrap of `InjectThreat`, a hack's
  trace; `TandemThreats.Renewed` on the tick, which logs
  `threats: npc N held puppet M as an unknown threat, unseen: injected anew`),
  with the accuracy and cooldown asked and the threat's
  persistence: read per source (the nine `AIThreatPersistenceSource`
  records vanilla's scripts set) from the removed threat while the tracker
  holds it, and what `TargetTrackingExtension.SetThreatPersistence` asked
  after the last read (wrapped: `SetCommandCombatTarget` asks it right
  after its injection). A source outside the nine, or one a native call
  (`InjectCombatThreatCommandTask`'s direct `SetThreatPersistence`) sets
  between the tick's read and the erase, is not put back (logged). Direct
  `AddThreat` callers are not renewed (below). The test report reads each threat's status, seen,
  believed place and persistence, the visible object's place and reach,
  and the seconds since the puppet appeared and was last snapped.
  [2.5-untested]
- **Where real fights start (2.51 scripts).** Through `InjectThreat`, so
  renewed: a detection (`ReactionManagerComponent.OnDetectedEvent` →
  `AIActionHelper.TryStartCombatWithTarget`, `:68068`-`:68100`); a gunshot
  or other hostile stimulus heard (`TryTriggerCombatOrAlertedFromHostileStim`,
  `:69382`; a delayed one, `:69739`); an alarm (`OnSecuritySystemOutput` →
  `ReactToSecurityOutput` → `TriggerCombat(trespasser)` for a local
  breach, `:68465`; the other agents only turn alerted); a squad mate's
  call (`HelpAlly`, `:68343`; `JoinSearchWithAlert` injects a place, not
  the entity, `:68318`); `OnEnemyThreatDetected` (`:151304`); a reprimand
  (`:68249`); a behaviour's `SetNewCombatTarget`, `TriggerCombatAgainstStimTarget`,
  `InjectAttackInstigatorAsThreat`; a guest's hit on our NPC
  (`TandemReactions.OnGuestHit`, `TandemOutcomes`). A body found raises
  an alert and a search, no threat on its killer. The direct `AddThreat`
  callers start nothing for a puppet: the stimulus's (`:69002`) only
  moves the place of the NPC's current combat target, unseen; `OnHit`
  (`:150975`) is followed by our `InjectThreat` for a guest's hit;
  `TargetAllSquadMembers` aims at squad mates; a boss takedown
  (`:284363`) and the Ping effect (`:21893`) are V's own; the hack
  listener's (`:184928`) is renewed by its rewrite (`Hacks.reds`
  `StartCombat`); `InjectCombatThreatCommandTask` (`:461282`) is a
  quest's command at an entity reference (the player), never a puppet.
  Each leaves an unknown threat until the NPC sees the puppet, as the
  tracker treats V. [2.5-static]

### 13.440 The continuous line of sight a shot reads: the senses' trace for a player-controlled target only, the cover trace only from a cover (2026-12-22, Ghidra of the 2.50 exe, its 2.51 twins disassembled; npcs-shoot-puppet's log of 2026-12-21 read, not run)

Source: `tools/re/decompile` of `0x140708ee4`
(`gameSourceShootComponent.GetContinuousLineOfSightToTarget`),
`0x1401f757c` (its component's tick), `0x1401f76ac` (the accumulation),
`0x140708238` (the cover trace), `0x140708698` (`AISmartCoverManager`'s
vtable `+0x268`), `0x14065aa34` (a cover by id), `0x14074a340` (a
`senseVisibilityPartsEvent` handled), `0x140c30480` and `0x140c3060c`
(that event sent and built), `0x140edb114` (an entry made), `0x140b771b0`
(lost entries removed); 2.51 by capstone on the exe (Ghidra's 2.51
projects decompile garbage): `0x1420d3900` (the native), `0x1420d2880`
(the tick), `0x1420d3130` (the cover trace), `0x1420d2cb0` (the event
handled), `0x1423f24a0` (the event sent);
`.cache/scenarios/npcs-shoot-puppet-232631-on-a` (instance a, info level).

- **The entries.** The shooter's source shoot component keeps one entry
  per target (array `+0xc8`, count `+0xd4`, stride `0x38`; target handle
  `+0x8`): `+0x0` its sources (2 the senses' trace, 4 the cover trace),
  `+0x18` seen since, `+0x20` lost at, `+0x28` the source counting,
  `+0x2c` the value. The native answers false with no entry, else the
  value when the entry is seen and the value is above 0, else 0 (true).
  Vanilla's `TargetShootComponent.GetVisibilityCoefficient`
  (`:158504`) is 0 for 0 and `ShouldBeHit` then refuses every hit.
  [2.5-static]
- **Counting.** An entry starts at `-TBHsMinimumLineOfSightTime` (stat
  1551, the shooter's); each 0.1 s tick adds `dt` times
  `TBHsSensesTraceLoSIncreaseSpeed` (1553) for the senses' source or
  `TBHsCoverTraceLoSIncreaseSpeed` (1550) for the cover's, 1.0 when the
  stat is not above 0. A lost entry seen less than the minimum goes back
  to the start; it is removed after `TBHsVisibilityCooldown` (1554).
  [2.5-static]
- **The senses' trace: a player-controlled target alone.**
  `senseVisibilityPartsEvent` (target `+0x40`, primary seen `+0x50`,
  secondary `+0x51`) makes or feeds an entry with source 2; the senses
  build and send it only when the target object has `+0x1fc & 4`, the
  player-controlled flag (§13.121). A puppet never gets one. In 2.51 the
  same test (`test byte ptr [rdx+0x1fc], 4` at `0x1423f260b`) guards the
  same 0x60-byte event. [2.5-static]
- **The cover trace: from a cover, at a hostile threat.** When the
  component's cover id (`+0xd8`) is set and the owner's state (`+0x4d8`)
  is not 6, the tick walks the owner's threats of status 3 (§13.439) and
  asks the AI smart cover manager (`GameInstance.GetCoverManager`'s
  system, vtable `+0x268`) for a line of sight from that cover to each:
  seen makes or feeds an entry with source 4, unseen marks it lost.
  Without a cover id every entry's cover source is cleared and marked
  lost. 2.51: the same branch (`cmp [r14+0xd8], 0`, `cmp [rax+0x4d8], 6`)
  and the same loop (`cmp [r14+0x2b4], 3`, the manager's `+0x268`).
  [2.5-static]
- **So:** for a target no player controls, the line of sight exists only
  while the shooter holds a cover and the target is its hostile threat.
  An NPC firing at a puppet from the open reads none, and the host's gate
  (`TandemShouldHitAsPlayer`, vanilla's terms) aimed every such shot to
  miss. npcs-shoot-puppet 2026-12-21 23:26: npc 280
  (`Character.kab_tyger_claws_biker1_ranged1_saratoga_ma`) detected the
  puppet at 100, held it as a hostile threat, visible, its combat target,
  4.6 to 8.4 m off, and every shot was aimed to miss by `no line of
sight`; the run logged at info, so the per-shot `read` was not written.
  The shots that did land on puppets in other runs came from NPCs in
  cover or with a coefficient of 0 (which skips the gate). Not tied to how
  the threat was made, beyond the cover trace's status 3. [2.5-static]
  the mechanism; [2.5-untested] npc 280's cause
- **For co-op.** The gate reads the engine's value, or the NPC's own
  sight of the puppet where it is larger: `IsAgentVisible` (a trace, a
  wall blocks it; §13.232), sampled each round we share the NPC
  (`TandemShots.Look`, 10 a second) into a seen-since per player, counted
  as the engine counts V's (`combat::PuppetLineOfSight`,
  `PuppetSeenSince`: from the minimum, at the senses' rate, kept through
  a loss shorter than the cooldown or 0.5 s), then vanilla's curve by
  weapon type. Nothing while the NPC does not see the puppet at the shot,
  so no shot lands through a wall. Each shot aimed to miss logs at debug
  `shots: npc N's shot at player P aimed to miss by …: continuous line of
sight X s (read B, times C), the gate's G s, …, its senses see it S`:
  `read false` with `its senses see it true` is the case above.
  [2.5-untested]

### 13.443 A drawn melee weapon left idle out of combat is put away 22 s later, the count held through a block only (2026-12-22, `final.reds (2.50)` and 2.50 `tweakdb_ep1.bin` read offline; pair-blade-deflect ×3's logs, instances a and c)

Source: `MeleeIdleDecisions.ToMeleePublicSafe` (`final.reds:549728`),
`MeleePublicSafeEvents` (`:549990`), `MeleePublicSafeDecisions`
(`:549956`); the flats `playerStateMachineMelee.meleeIdle.safeTransition`
= 7.0, `playerStateMachineMelee.meleePublicSafe.timeToAutoUnequipWeapon`
= 15.0 (`timeToUnequipMeleeware` 60.0; `meleeSafe` and
`playerStateMachineUpperBody.forceSafe` -1, `playerStateMachineWeapon.publicSafe`
60.0 after `idleTimeToEnter` 15.0); blade-run1 to 3 (`a.log`, `c.log`).

- **The rule.** From the melee machine's idle (or equipping, which
  inherits its decisions) a blade goes to public safe (`MeleeWeapon` 4,
  the weapon lowered) after more than 7 s there while the PSM's
  `Combat` is not 1, `Zones` not 4 (dangerous), no `Fists` tag, no
  vehicle machine and the context's `InPublicZone` is set. Public safe
  sends `UnequipWeapon` after 15 s in it. It leaves to idle only on a
  sprint, a reload or a `Fists` tag: combat beginning meanwhile does
  not stop the count, a block or an attack does (another state). Both
  counts are the state machine's in-state time: world time, stopped
  with the game.
- **It is the 27.8 s.** pair-blade-deflect's host katana went away
  27.8 s after `test give` drew it (runs 2 and 3, the partner's
  `player 1: holds none / none`), and the partner's 27.7 s after its
  last block (run 1). Each span held a teleport whose stall stopped
  every script for 4.7 to 4.8 s (`elsewhere: a teleport` … `back with
our body`, no line between): about 1 s of draw or recovery, 7 s, 15 s
  and the stall. The host's `combat state 1` came after public safe
  began (run 2: 18.6 s after the draw; run 3: 9.6 s, flickering 1, 2,
  1); run 1's host entered public safe too and began its block 22.4 s
  after the draw, inside the 15 s, so kept its blade. No restriction,
  grab or command of ours was logged in between; the instances run no
  other mod's scripts.
- **For a player.** Vanilla's own: a blade lowered while no one fought
  V goes away 15 s later even if a fight begins meanwhile, unless V
  blocks, strikes, sprints or reloads. Our V reads in combat when the
  host's NPCs hunt it (`TandemSetHostTracked`, stealth.md §13.44); a V
  whose only enemies fight another V's puppet reads out of combat, as
  in single player beside a fight not its own. The hands probe
  (`hands: our V holds …`, debug, Presence.reds) says each change with
  the melee, ranged, upper body, combat and zone states.
  [2.5-static] the rule and its times; [2.5-verified] the timings, the
  public safe state itself not yet read in game

### 13.444 A puppet spawned where its V stands can sit a few millimetres under the floor, and the senses, tracing an NPC body at its feet, never see it (2026-12-22, pair-blade-deflect's logs on instances a and c, `final.reds (2.50)`; not run since the fix)

Source: `step4-round1` `a.log` (host) and `c.log` (partner), pair-aggro
then pair-blade-deflect 09:38 to 09:51; blade-run1 to 3 and gun-run1 to 8
(`a.log`, `a-full.log`) to compare; `ReactionComponent.SetDownedBodyVisibleComponent`
(`final.reds:72078`), `PlayerPuppet.UpdateSecondaryVisibilityOffset`
(`:48076`), `EnableCombatVisibilityDistances` (`:48084`).

- **The readings.** From 09:47:59 to 09:48:54 every `npc hostile` report
  (the ranged gangers of step a, then the knife gangers of step d) read
  the puppet at detection 0, not visible, `last seen` never, its visible
  object on and `0.000000 m from the body`, the senses' trace ending
  0.0077 to 0.0254 m short, our head-to-head `Sight Blocker` ray clear.
  The shortfall grows with distance: 0.0077 m at 4.5 m, 0.017 at 10 m,
  0.025 at 14.6 m. Times the sine of the trace's slope from the NPC's
  eyes (taken at 1.7 m) to the puppet's feet, it is 2.6 to 3.1 mm at
  every distance (15 readings): a trace aimed at the feet, stopped by a
  floor that far above them. In the clean runs every NPC read `trace end
0.000000` and seen within 5 s. [2.5-verified] the readings;
  [2.5-untested] the depth (inferred from them)
- **At the feet: the visible object's own point.** A puppet's visible
  object is the NPC donor's, grafted (Body.reds), at the body's origin.
  The senses trace a target's second point (V's chest, 1.3 m; 0.6 m
  crouched: `UpdateSecondaryVisibilityOffset`) only for a
  player-controlled target (§13.235, `senseVisibilityPartsEvent`), so
  the `VisibleObjectSecondaryPositionEvent` tandem queued on puppets
  never counted. Vanilla moves a downed NPC's visible object up 1 m with
  `SetLocalPosition` (once, `m_visibleObjectPositionUpdated`) so that a
  body on the floor stays visible. [2.5-static]
- **Spawned in place, not teleported.** In the blind run the partner's
  V already stood at the test field + 7 m when it joined, because its
  `test reset` solo puts nothing back (`solo: nothing to reset`) and
  pair-aggro had left it there. Its puppet was spawned there
  (`puppet 2: 1 frames, body (-908.0, 1879.5, 36.2)`, 0 teleports). In
  every clean blade run, and in that session's pair-aggro, the puppet
  reached its V's spot by a teleport (blade-run1 and pair-aggro: 7 m
  from the test field, `+0.01 m up`; runs 2 and 3: 80 m, then 15 to
  21 m). A teleport puts the body exactly at its V's height; our ground
  controller's height delta of a few mm did not lift the spawned one. Not every spot
  sinks: gun-run2's puppet spawned in place at (-924.1, 1839.0, 37.3)
  was seen. In the same log, the car fight's puppet (spawned in place at
  the same spot, then seated in a car) was seen from 09:49:34.
  [2.5-verified] the sequence; [2.5-untested] how a spawn places a body
- **The fix.** Each puppet's visible object is lifted to vanilla V's
  chest point (`combat::PuppetSightHeight`: 1.3 m, 0.6 crouched;
  Stealth.reds `Lift`, every second and on a stance change), and marked
  as lifted so that the downed-body lift does not add to it. The probe's
  `m from the body` reads that height (`pair-seen-in-place`).
  [2.5-untested]
- **For a player.** Enemies ignore a partner whose V was already
  standing near the host's when it joined or rejoined (after a dropped
  session, a game restarted, a body built again), where the spot's floor
  sits above where a spawn puts a body, until its puppet is teleported:
  a jump far enough to snap, a fast travel, a car seat. Detection,
  combat targets, NPC melee (they taunt and never swing) and the
  shooting pause all read the senses. [2.5-untested]

### 13.562 V's own attacks drop every living friend from what they struck before a hit is made: two filters (2026-12-27, pair-friendly-fire's logs of 29ebcd645, 2.51's effect files read with `tools/archive/cr2w.py`, the 2.50 and 2.51 exes read offline)

Source: `weaponShoot` (`96f7411ac281ec5f`), `strongmelee` (`0b79fe7c94dcfda4`),
`quickmelee` (`a8406969262fab96`), `melee` (`ecfcd0d6152cee6b`), `monowire`
(`72051923e7dcc01f`), the explosions' (`f89edb1c7b9aab26`) and the
projectile `bullet` (`57b463d5fad1e4c7`), all root `gameEffectSet`;
`final-2.51.reds`.

- **Seen.** Out of any fight, each V fired at the other's puppet, 5.2 m off
  and 0.0 degrees off its chest, the gun up, the rounds gone from the
  magazine and drawn ending in the chest: no hit reached the pipeline, on
  either game. NPCs' shots at the same puppets do. [2.51-tested]
- **The engine's filter.** `gameEffectObjectFilter_PlayerIgnoreFriendlyAndAlive`
  (0x48 bytes, `ignoreCharacterRecord` +0x40: Silverhand) stands in every
  gun's effect (`weaponShoot` `player_ray`, the attack record's for V and for
  NPCs), in the projectile `bullet`, in `strongmelee`'s and `quickmelee`'s
  swings and impacts, Mantis Blades and the body slam, and in a thrown body's
  impact. When the instigator is the player, its slot 40 (3128048814) erases
  from the targets (0xB0 bytes each, 128 at most, their count at +0x5800)
  those its predicate (2574981144: 0x141E4E620 on 2.51, 0x1402D4DF4 on 2.50)
  answers true for: a target whose record is not the one named, friendly to
  the player, with health above 0. The predicate reads the filter at +0x40
  alone. [2.51-offline]
- **The scripts' filter.** `IgnoreFriendlyTargets` (attitude alone) stands in
  `melee`'s `swing` and `impact`, the monowire's `lash` and `grapple`,
  `bullet_explosion` and `toxic_blood_explosion`. [2.51-offline]
- **None of the two**: grenades and other explosions, a thrown blade
  (`melee` `throwImpact`), a ground slam's stomp, the launcher's rounds.
  [2.51-offline]
- Used: the predicate hooked: a target it drops is asked about again with a
  stand-in of the filter that names each record of a player's body
  (`Character.TandemPuppet…`); false then keeps it, friendly fire on.
  `IgnoreFriendlyTargets` wrapped. [2.51-tested] the hook, a Lexington's four
  rounds (`pair-friendly-fire`, 2026-12-27 16:20); [2.51-tested] a
  shotgun's, a smart gun's, a katana's and a thrown knife's hits the same way
  (`pair-friendly-fire-kinds`, 16:26). A blast's ten pellets carry one
  `GetAttackTime`: held together at one hit's share

### 13.563 A kill with no hit is paid to whoever did the body its last damage, not to the V `Kill` names (2026-12-27, combat-shared-xp's first run, 2.51's scripts read)

- `GameObject.FindAndRewardKiller(type, instigator)` reads
  `m_receivedDamageHistory` first, and `instigator` only when it is empty.
  The history is that of the last frame the body took damage: emptied by the
  next frame's damage alone, whatever its age. [2.51-offline]
- So `Kill(V)` 0.34 s after a partner's strike named and paid the partner's
  puppet (`RewardKiller`: no `PlayerPuppet`, no `CompleteBounty`): our V got
  neither XP nor street cred. The same after our V's shot and a partner's
  takedown: our V was paid. [2.51-tested] the first, [2.51-offline] the second
- With no hit of their own: a kill effect (`OnStatusEffectApplied`, `Kill`
  and `SoftKill`), the blunt hold finisher, a body put in a container, a
  thrown body (`ThrowEvents`). Not: the hit reaction's kills
  (`ProcessDefeated`, `ProcessMechDeath`, dismemberment), which come with
  the hit, and most say so with `Record1DamageInHistory` before. [2.51-offline]
- Used: `Kill` and `SoftKill` wrapped note the player they name (a V or its
  puppet); `RewardKiller` within 2 s pays that one (`Assists.reds`).
- The `takedowns` game effect's `kill`, run with a partner's puppet as its
  activator, kills in the local V's name some 1 s later: our V got
  `KillCivilian` heat for a guest's takedown, its own last hit 703 s before,
  and the kill was said to be the host's (`takedowns-host`, 2026-12-27). So a
  body a partner's takedown or finisher plays on is marked with its puppet
  (`TandemAssists.Taken`), which `Kill` and `SoftKill` then name in our V's
  place. [2.51-tested] the heat and the wrong killer, read from the logs; the
  mend not yet run in game
