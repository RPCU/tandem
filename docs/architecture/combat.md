# Fights and quickhacks

## Inside the plugin

- **Fights** (`scripts/tandem/Combat.reds`, milestone 5): a guest's hit on
  a proxy runs the game's damage pipeline as usual (aim, weapon, perks,
  the proxy's armour) up to `DamageSystem.DealDamages`, where the damage
  is computed without being applied (`StatPoolsManager.ApplyDamage` with
  `forReal` false) and sent as `NpcHit`. Instant kills
  (`ProcessInstantKill`, the `Kill` flag) go as lethal hits. The hit
  marker and damage numbers still show at once (none, nor skill XP, on one
  invulnerable now by its owner's word and here, a boss between two phases:
  `TandemCombat.ImmuneNow`). The host lowers the real
  NPC's health (`RequestChangingStatPoolValue`, the guest's puppet as
  instigator) or kills it, and sends its health (`NpcHealth`, on every 1 %
  change, kept for late joiners) and its death (`NpcGone` reason 1). The
  guests set the proxy's health and `Kill` it, so it dies the game's way
  (a proxy whose body is still spawning dies when it comes, `Npcs.reds`
  `LiesDown`; no controller of ours goes on a corpse);
  the corpse stays until the host's goes. Verified 2026-11-18 (scenarios
  `npcs-hit`, `npcs-punch`): 40 physical damage became 9.7 after the
  proxy's armour; three hits of 35 killed an NPC on the host.
  **Game rules hold for every hit**: the attacker's game applies the
  attacker's side (weapon, perks, crits, weak spots, its own status
  effect chances), the target owner's game the target's side, and the
  killer's game gets the kill (on-kill perks, XP). Status effects a
  guest's hit applies to a proxy go to the host (`NpcEffect`), which puts
  them on the real NPC for their behaviour (stun, panic, blind, burning; one
  put on again starts its time again there too, `TandemCombat.AgainDue`);
  their damage ticks stay the guest's (they reach the host as hits), and
  the host's own ticks for them deal nothing. Stealth bonuses depend on
  the attacker's combat state, so they follow per-player detection
  (`stealth.md`). The guest also queues the skill XP of each hit on a proxy, as
  the game does when it drains health (`RPGManager.AwardExperienceFromDamage`
  with the share of the proxy's health pool the hit takes, which mirrors the
  host's); the queue is paid when the proxy dies: by the game's own
  neutralize event when the kill is ours (`Kill` with our V), by a
  `ProcessQueuedCombatExperience` request when another player landed it
  (assists pay too).
  **A hit carries its whole outcome** (`scripts/tandem/Outcomes.reds`,
  `core/src/combat.cpp`): the guest's measured hit on a proxy waits for the
  end of its pipeline (`DamageSystem.PostProcess` drains the proxy's poise
  for player attackers) and goes as `NpcStrike` (it supersedes `NpcHit`,
  which the host still takes): health and poise lost, the attack's
  minimum health (`GetMinimumHealthPercent`), flags (weak spot, critical,
  melee, instant kill, non-lethal, "leave 1 HP" when the proxy's game
  capped it for finisher grace or the bleeding perk, killing blow,
  headshot, forced dismemberment), the attack type and record, and the hit
  shape it landed on (reaction zone, dismemberable part, flesh/metal). The
  host turns it into a hit of the guest's puppet on the real NPC (the
  puppet holds the guest's weapon) with a hit shape built from those
  fields, queued in its damage system, which skips the damage-computing
  stages for it (`ConvertDPSToHitDamage`, `ModifyHitData`, `PostProcess`);
  `Process` applies the guest's numbers instead (`StrikeLoss`: instant
  kill, 1 HP left of the host's health, the minimum health, 1 % for an
  immortal; the poise as vanilla's `PostProcess` does) and sends the
  game's `gameDamageReceivedEvent`. The host's invulnerability and death
  checks still run. A lethal strike kills the NPC (`Kill`, the guest's
  puppet as killer: the health pool alone stops at the defeat mechanic's
  0.1 %, and the strike's hit reaction did not finish it off, 2026-11-19),
  and its limb is cut by the hit reaction's own rules (a forced
  dismemberment, an explosion, or a blade's melee kill on the part it
  landed on; clean for blades). **A V keeps its limbs**: vanilla's V has
  no hit reaction or dismemberment component, but a puppet is an NPC body
  with both and no record field or stat to turn them off, so on every
  game a V (ours, a puppet) refuses the hit reaction's wounds and
  dismemberment, every dismemberment request and event (explosion, guts)
  and the crippled and dismembered status effects
  (`TandemOutcomes.KeepsLimbs`; scenario `outcomes-limbs`,
  `tools/game.sh cmd puppet limbs [NAME]`). **The Relic tree**
  (`research/coop-perks.md` §4, Relic tree) runs on its owner's game
  through these same paths, with these additions: the marks a guest's arm
  attacks put on a proxy with no instigator (the Mantis leap's
  dismemberment, the Gorilla Arms' and grand finale's marks) are forwarded
  like its hit's other effects and put on the host's NPC even dead (they
  act on the dead); the host keeps the one-punch slow motion of a guest's
  mark off its own V and a guest's instant dismemberment's blood off its
  screen; an instant dismemberment never takes a V; scenario `relic-guest`,
  `tools/game.sh cmd relic mark`. So the real NPC plays its own hit
  reaction by body part, weak spot and strength (frame damage from the
  puppet's weapon's factors; the zone it landed on kept, where vanilla
  turns another NPC's melee hit on the torso into a head reaction:
  `ProcessHitReactionZone`, Outcomes.reds), its wounds and dismemberment; its damage
  history names the guest's puppet (kill credit) and holds the non-lethal
  flag, so the defeat mechanic knocks it out
  (`BaseStatusEffect.Unconscious`) instead of killing it. Back to the
  guests: poise like health (`NpcPoise`, on 5 % steps: the proxy's guard is
  the host's; the finisher a broken guard opens is offered by the host's
  `PoiseBroken` cue to whoever broke it, Reactions.reds), each
  dismemberment the host's NPC gets (`DismembermentComponent
.RequestDismemberment`, wrapped: `NpcWound`, one per whole limb, part of
  a limb a `limb cut unshared` fallback; a proxy's own are suppressed,
  so only the owner cuts. The owner cuts in the frame it kills, before its
  death animation or ragdoll, and says the death on its next sweep: a
  proxy keeps each cut (`TandemNpcProxy.wounds`, a limb said twice once)
  and puts it on once its body ragdolls (`TandemOutcomes.ShowWounds`,
  `npcs::WoundDue`: a cut on a copy not yet ragdolling took none of its
  bodies, pair-arms 2026-12-21): a live body waits for its death 0.5 s at
  most, a dead or down one for its ragdoll 10 s at most (a corpse told
  forces one); a body made later (a late one, `Rebody`) gets them all. A
  copy then laid with more bodies than its owner told is cut again once,
  then laid (`npcs::RecutDue`, `Corpses.reds` `Recuts`); the engine picks
  the joint of a limb's cut on each game, research `combat.md` §13.431),
  and a knock-out (`NpcGone` reason 3: the
  proxy is made unconscious and ragdolls, still a target; its XP queue is
  paid; a takedown still playing on it lays it down itself; its later
  death, disposal, a defeat that is no knock-out: npcs.md, "Outcomes").
  **One game computes each hit**: an area effect (explosion,
  grenade, ground slam, chain lightning) runs on the attacker's game, each
  proxy's share sent as a strike; on the host, any hit whose instigator is
  a guest's puppet or a guest's car copy and is not a strike (the guest's
  effects, explosions, collisions, computed there already) is dropped
  before its pipeline; on a guest, a proxy's own hit on our V (a death
  explosion) is dropped (the host's NPC attacks, as `PlayerHit`), but for
  a paired grab's hits on our V (`combat::InPairedGrab`: a workspot tagged
  `Grab`, the grab attack itself, an effect with gameplay its grab put on
  our V)
  (`TandemCombat.PairedBlow`, `combat::KeepsProxyHit`: the owner's game
  holds no pair with the puppet, research §13.206); such a dropped hit
  puts no status effect nor returned damage on anything (`PostProcess`)
  and plays no hit reaction on our V but our V's own block or parry
  (`ProcessHitReaction`; `combat::RunsProxyHitStage`, research §13.201);
  on every
  game, a remote V's puppet deals no damage but through a strike or an
  `AreaHit` (`TandemOutcomes.IsRemoteComputed`: the copies of its thrown
  objects too), and on a guest a proxy deals none but the shots the host
  asked it to fire at our V (`IsProxyComputed`, `TandemShots.IsSimulatedHit`;
  until 2026-11-19 those were dropped too); a proxy's own `AIWeapon.Fire`
  (those go through `AI_ShootAt`) is dropped at its shot, brain on (the
  proxy pacified again, research §13.207) or off: an NPC gun's shot is
  hitscan and a hit names no shot, so the shot is the only place the two
  are told apart (`TandemShots.ProxyFires`, research §13.230; own ranged
  hits on our V once no handed shot can still fly, 3 s, a guided one's
  blast 10 s (`InFlight`): degradation `shot rounds`). Our V's
  explosion or pressure wave on another V's puppet (on any game) runs the
  attacker's side only and goes as `AreaHit`, through the host, to that
  V's game, which runs it on its V from our puppet by its own rules; so do
  its shots and blades, all of it only while the session's rules allow
  friendly fire (`Rules`, the host's `friendly_fire`, on by default: "A partner's hit" below; `Rules`
  also carries enemy scaling, `npcs.md`:
  combat-coverage.md). It is one rule for every hit and every game: the
  host's settings page changes it live, a guest's has no row for it and
  reads the host's in its status ("Host's rules: …", `coop-menu.md`) (the
  per-player setting the `polish` branch had, decided by the target's own
  game, is gone). Every way of fighting, by attacker and target, with
  its state: [combat-coverage.md](combat-coverage.md); thrown objects
  (`Throw`, `ThrowEnd`) are there too.
  **Difficulty**: the host sends its `gameDifficulty` (`Difficulty`, kept
  for late joiners); a guest switches to it
  (`StatsDataSystem.SetDifficulty`) and back when the session ends. NPC
  damage is scaled on the host (the attacker's side); the target-side
  stages that read the difficulty on a guest (one-shot protection,
  explosions' fixed share, grenades) then read the host's; `PlayerHit`
  also carries the attack's `IgnoreDifficulty` and `CannotKillPlayer`
  flags. Not yet verified in game (scenarios `outcomes-knockout`,
  `outcomes-blade`, `outcomes-poise`, `outcomes-guest`). A guest's hit
  never kills or downs a proxy there: its owner's word does (on-kill perks
  then, coop-perks.md §2.3; npcs.md, "A guest's last blow"). Open: the
  finisher offered to the host's V for a guard a guest broke
  (`NPCPoiseListener` reads the local player), NPCs beyond the guest's 60 m
  out of its area effects. A guest's save is never made at the host's
  difficulty: its save keys write its V's record, or a checkpoint once the
  leave gave its own back (progression.md, "A guest's save in a session").
  **Enemy damage** (the host's rule, `enemy_damage`, `Rules.enemyDamage` in
  percent, protocol 57; the co-op settings' row, x1.0 by default, x0.5 to
  x3.0; `scripts/tandem/EnemyDamage.reds`, core `scaling::EnemyDamageFor`,
  `IsEnemyHit`; **not yet run in game**): with two players or more an
  enemy's hit on any V is multiplied by it, on top of the difficulty.
  **Once, by the game of the V that is hit**, at its pipeline's last stage
  before the game's one-shot protection (`ProcessOneShotProtection`). That
  protection covers a hit with a weapon alone (at the difficulty's share of
  the V's health); for one without (a grenade, a tick, a hack) what the
  multiplier adds stops at the same share, and the hit is never less than
  unmultiplied (`scaling::EnemyHitTimes`): a blast a V in full health
  survives at x1.0 is survived at any setting. An attacker's game sends its hit unmultiplied, with
  whether an enemy of that V struck (`kHitByEnemy`: the game that runs the
  attacker knows it, `TandemEnemyDamage.Struck`); what it sent caps
  the hit here (`CapForwarded`), and that cap is multiplied as the hit was
  (`gameHitEvent.tandemDamage`).

  | A hit on our V                                                                                                    | Multiplied          |
  | ----------------------------------------------------------------------------------------------------------------- | ------------------- |
  | a shot, a blade or a grab of an NPC hostile to that V, on our game or sent by its owner                           | yes                 |
  | such an NPC's grenade (no weapon named; its source is no device nor vehicle)                                      | yes                 |
  | its rocket                                                                                                        | yes                 |
  | the mounted gun of an enemy's car (it names its weapon; its driver's attitude, with none the car's own)           | yes                 |
  | an enemy turret's shot, an enemy's mine                                                                           | yes                 |
  | a tick of an effect such an NPC put on our V (its fire, its quickhack), while the NPC is there                    | yes, each tick once |
  | the same tick, the NPC already gone                                                                               | no                  |
  | a barrel or another device blown up, even by an enemy (the source is the device, not the attacker, and no weapon) | no                  |
  | a car blown up, even by an enemy (the same)                                                                       | no                  |
  | a car running V over or knocking into it, an enemy's too                                                          | no                  |
  | a fall, fire on the ground, our own blast                                                                         | no                  |
  | a neutral NPC's, a friend's; a partner's, under friendly fire                                                     | no                  |
  | anything in a scripted scene (tier 3 and up)                                                                      | no                  |

  The multiplier is one number the tick keeps (`TandemOutcomes`
  `FollowEnemyDamage`, four times a second: the host's change counts from
  the next hit, x1.0 once the others are gone) and `End` puts back. No stat
  and no effect carries it: nothing of it reaches a save, and out of a
  session the hook does nothing.
  **A partner's hit** (`Outcomes.reds`, `PartnerFire.reds`; built 2026-12-27:
  `pair-friendly-fire`). Friendly fire on:
  - _The gun stays up._ Out of a fight the game lowers V's weapon, or will
    not fire it, while V aims at a friend (`PlayerPuppet.IsAimingAtFriendly`:
    `ShouldEnterSafe`, the launcher, thrown bodies, melee, a mounted gun, the
    crosshair), and a partner's puppet is one. The flag is set in
    `UpdateLookAtObject`: there, and there alone, a partner is no friend. The
    attitude stays friendly: a launcher's tracking round does not turn to a
    partner (`IsTargetFriendlyNPC`), and a smart gun's lock is the engine's
    (nothing in the scripts; not proven).
  - _It is found at all._ The game leaves a living friend out of what V's own
    attack struck, before a hit is made: V's fire went through a partner
    (`pair-friendly-fire`, 2026-12-27, both ways). The engine's filter for
    guns and most blows is told a partner is none (`engine/guards.cpp`,
    `partner hits`), the scripts' for the rest (`IgnoreFriendlyTargets`,
    `PartnerFire.reds`); any other friend is passed by as alone. Research
    `combat.md` §13.562. Mended: a pistol, a
    shotgun, a smart gun, a blade and a thrown knife all land (2026-12-27,
    host to guest, `pair-friendly-fire-kinds`). Grenades, burns, chain
    lightning and the blades' leap: `pair-friendly-fire-rest`, not run yet.
  - _Only what V aims._ A search of the game's own never picks a partner,
    whatever the rule: chain lightning's next targets
    (`TriggerAttackOnNearbyEnemiesEffector.GetClosestEnemies`, which asks no
    attitude), a quickhack put on everyone around (`SpreadAreaEffector`), the
    Relic's Mantis Blades blow turned to whoever is nearest the crosshair;
    a hack's hit and a chain's arc that crosses a partner are not sent
    (`TandemPartnerFire.AimedByGame`). The other searches in the scripts
    leave a friend out themselves (listed in `PartnerFire.reds`); a
    ricochet's bounce is the engine's. A blast's radius hurts all in it.
  - _What it takes._ The attacker's side is computed against the puppet, the
    target's by that V's game. One hit takes at most the share of V's health
    the game keeps for an NPC's (`TandemCombat.OneShotCap`: 25 %, 40 %, 60 %
    or 75 % by difficulty, story to very hard), and the pellets of one shot
    that much together (`combat::PartnerShots`: the same weapon at the same
    `AttackData.GetAttackTime`, which the attacker's game says with
    `kHitSameShot`). An enemy's shotgun is the game's: each pellet a hit. An
    explosion whose damage the game sets for a V (a grenade's) stands. It
    downs a V as any hit does (`revive.md`).
  - _What it leaves burning._ The attack's own effect (burn, poison, shock)
    is put on V by its own game, and ticks there alone, by its own rules, until
    the effect ends; the partner gone from that game, vanilla drops the ticks
    (no source). The attack, its hits and all its ticks take one hit's share
    together (`combat::PartnerShots` `Left`, `Ticks`: a tick is the last attack
    of that player that left such an effect, until none has come for 3 s, or our V
    went down or got up; then each tick alone); a second attack has a share of its
    own, and so has another partner. The game itself has no such limit: a fire
    blast takes 83 % of a V alone, and took 84 % of a partner (2026-12-27). An
    enemy's fire is the game's. An attack that takes nothing itself (an
    incendiary grenade: all of it is its fire) is one the game marks as no
    damage before `DealDamages`: sent as its pipeline ends
    (`TandemPartnerFire.OnlyLeaves`), and its fire held to the same share. One
    that leaves nothing that hurts (a flashbang, smoke) is not sent. An effect the weapon's mods add is not sent, and a gun's own
    burn or poison rate takes on no V, whoever fires (vanilla
    `ApplyStatusEffectByApplicationRate` returns at a player): only an attack
    that carries its effect burns one (a grenade, Johnny's pistol's quick
    melee).
  - _The one who shot_ gets no XP, no loot, no crime (`OnPreventionDamage`
    leaves a partner out: nor is it an act that makes the chase after them
    ours); no NPC turns on anyone for it, the attitudes unchanged.
  - _Before the host's `Rules` came_ a guest plays by the default
    (`proto::kRulesUnsaid`): a host whose rule is off passes no such hit on
    and lands none.
    **NPCs hitting guests**: on the host, a hit of one of its NPCs (or a
    device, a car) on a guest's puppet runs the attacker's side only: the
    target's stages are skipped for puppets (`ProcessDamageReduction`, dodge,
    evasion, mitigation, the player incoming multiplier,
    `CalculateTargetModifiers` with armour, `ProcessBlockAndDeflect`). At
    `DealDamages` what is left goes as `PlayerHit` (the NPC's session id, the
    damage per type, attack type, flags, armour penetration, where and which
    way, the attack and weapon records) to that guest alone; instant kills
    too. Damage ticks of effects on the puppet are not sent: the hit's own
    effects (fire, poison) are put on V by its game, from the NPC's proxy,
    and tick there, once each (`TandemOutcomes.TicksOnUs`; until 2026-12-27
    that game dropped them as the proxy's own hits: a guest burned unhurt;
    `npcs-burn-guest`, run both ways 2026-12-27). The guest builds a hit on its own V from
    the NPC's proxy (instigator and source; none when it has no proxy) with
    the host's numbers and queues it in its damage system, which skips the
    attacker's stages (`ConvertDPSToHitDamage`, `CalculateSourceModifiers`,
    `ProcessEffectiveRange`; armour penetration is the host's) and runs the
    rest by its own rules: armour, resistances, dodge, block and deflect,
    perks, difficulty, god mode, death, the attack record's status effects,
    hit reaction, direction indicator and sounds. A melee hit waits until the
    NPC's proxy is drawn landing it (`TandemFight.MeleeHold`,
    `combat::MeleeHoldUs`), so a block or parry is timed to the swing on the
    guest's screen; one blocked or parried there makes the host's NPC recoil
    (`Defended`). **Never more than the host computed**: a forwarded hit
    (`PlayerHit`, `AreaHit`) takes at most the damage its sender sent, per
    type (1 % margin, the 1 point vanilla leaves of each type), at
    `DealDamages` (`TandemCombat.CapForwarded`): our rules may lower it and
    raise it only where vanilla means to for a V as target (a known record's
    `PlayerIncomingDamageMultiplier`, the police's, an explosion's or
    grenade's fixed share of V's health); with no weapon on either side the
    one-shot cap our game skips is applied there. A record our game lacks (a
    mod's; none from the mock player) is stood in by `Attacks.ForwardPush`
    (melee) or `Attacks.REMOVE_BulletWithDamage` (`TandemCombat.AttackRecord`,
    logged once a session per record), whose own multiplier for a V is not
    applied: a 10-physical melee hit through the shove took 392.96. Not yet
    run in game
    (scenarios `npcs-hurt-guest`, `combat-melee-guest`: one hit, in health
    points, at most the 10 sent; `combat-defend`). A hostile NPC a guest hits turns on that
    guest's puppet (`TargetTrackingExtension.InjectThreat`,
    `scripts/tandem/Reactions.reds`). A proxy whose owner's NPC fights our V
    (its combat target our V's puppet there, in combat) is hostile to our V
    here too (`NpcAnims.reds` `HostileIfTargetsUs`; a shot already did it in
    `Shots.reds`): a knife fighter stayed neutral to the V it stabbed
    (`pair-combat-target`, 2026-11-28). A proxy's shot our V blocks,
    deflects or parries with a blade is the game's own
    `ProcessBulletBlockAndDeflect` on our V (its perks, its stamina); its
    owner hears it as `Defended`, and a deflected bullet that hits the copy
    is our strike (`pair-blade-deflect`; test commands `test give`, `test
perk`, `test stamina full`, `test blade report`, `BladeTest.reds`; arm
    cyberware: `test arms RECORD|holster|report` (the test reset puts back what V wore before), scenarios `arms-host`,
    `arms-guest`, `pair-arms`). Open: aggro of NPCs not yet hostile to
    them, loot, the proxy's own weapon (armour needs an attacking weapon
    object: the proxy's if it holds one, else the guest's own stands in; with
    neither, no armour), a stand-in melee record cannot be blocked (only an
    `Attack_Melee` record can, `ProcessDefensiveState`),
    status effects on the host's puppet (they stay there, unsynced).

- **Hits between NPCs** (protocol 52; `Combat.reds` `StrikerOf`,
  `ReportOf`, `NpcStrikes`; `Outcomes.reds` `TakeNpcStrike`; rules in
  `combat.hpp`): NPCs owned by different games fight each other (a
  companion pinned to the host against gangers a guest's game runs at a
  region's edge, two gangs of two games). One game computes each hit, the
  attacker's, and the target's owner applies it to its own NPC, as for a
  V's: our NPC's hit (its gun, blade, grenade, explosion: the hit's
  instigator is the NPC) on a proxy is measured at `DealDamages` like our
  V's and sent to that NPC's owner as an NPC's strike (`NpcStrike` with
  `kStrikeByNpc`, `attacker` our NPC's session id, 0 for one with none),
  never on a friend (`combat::ReportOf`: vanilla's own quick exit drops a
  hit whose target is friendly to its instigator, unless it may shoot
  through friends), with no XP, no last blow and no kill of ours (no V of
  ours struck). Automatic fire goes merged, one strike per attacker and
  target each 200 ms (`combat::NpcStrikeMerger`, in the plugin's outbound
  queue: health and poise summed into the last hit's shape; a lethal or
  special hit at once with what waited; budget_test's gang war of eight
  pairs). The endpoint sends one only by an NPC it speaks for, on one it
  does not run (a hit whose attacker was handed over in between is
  dropped: its new owner's world fights now); the host routes it to the
  target's current owner (an owner that changed in flight gets it), whose
  game makes it a hit of its body of the attacker (its proxy there, or its
  own if it came to it since) through its damage pipeline as a V's strike
  goes (`IsStrike`; a strike is no proxy's own hit, `IsProxyComputed`): the
  NPC's hit reaction, its threat turned on that NPC (`InjectThreat`), its
  damage history and `Kill` naming that NPC, so `KillerOf` names no player
  (`NoteHitBy` 0: no player's kill, no reward; `NpcGone` and the death
  ledger's killer `kNoPlayer`). With no body of the attacker there, the
  pools alone; a fist fight's opponent takes none; a scene's actor is
  refused as for a V. On the attacker's game a proxy's own hits stay
  dropped (`IsProxyComputed`), so each hit lands once. Referee: the
  attacker is an NPC its striker's game runs (or ran a moment ago),
  never the target, named with the flag only; the simulated games' gangs
  fight across games (`HostWorld::CrossFire`). Scenario
  `regions-npc-fight` (not run; test command `npc punch N by npc`).
  **Their status effects** (protocol 53): one our NPC puts on a proxy
  (its grenade's burning, a blade's bleed, a shock) goes to the owner as
  a V's does (`TandemCombat.ForwardEffect`, `NpcEffect`), naming who put
  it (`by`, `attacker`, `source`: as a strike names its striker,
  `combat::StrikerFits`; `combat::ForwardsEffectOf`); the owner puts it on
  its NPC from its body of that striker (`Npcs.reds`
  `ApplyStrikersEffect`; a vehicle's from its copy of the vehicle; from
  nobody when it has none), its damage ticks the striker's game's (they
  come as its strikes; the owner's own, from a proxy, deal nothing), so an
  NPC's damage over time (tag `DoT`) with no body of that NPC at the owner
  is not put on (`combat::PutsStrikersEffect`: from nobody its ticks would
  hurt it twice). **Devices and vehicles** (protocol 53): a
  turret's shot is real on the game that runs the turret only (the host's;
  a guest's copy draws it, or fires alone where the host runs none:
  devices.md, "A device's fire"), so that game reports its hit on a proxy
  as a device's strike (`kStrikeByDevice`, `source` the placed device's
  entity, the same on every game; no player's, but a turret a V controls,
  whose shots are that V's strike); a blast, a trap and a device's
  effect ticking are played by every game on its own copy, each hurting
  its own NPCs (a V's barrel from its puppet everywhere: `Devices.reds`
  `TandemDetonate`), and never reported (`everyCopy`,
  `TandemCombat.EveryCopy`); so is a vehicle's explosion (every game blows
  up its own copy of the wreck, `Attacks.CarMediumKill` with the vehicle as
  source: `TandemCombat.IsVehicleExplosion`, kept by
  `TandemWheelsSync.CausedElsewhere`, which drops the rest a copy causes;
  between protocol 53's change and pass 6 a street proxy's blast hurt our
  NPCs nowhere). A world vehicle's collision is its owner's
  game's (`vehiclecombat::CollisionOurs`: a copy of another game's world
  vehicle is a copy, its collisions with our NPCs dropped,
  `TandemWheelsSync.CollisionOurs`; with a V the V's game decides, as
  before, traffic.md): a car of our world (driven by our NPC or nobody)
  running into a proxy sends a vehicle's strike (`kStrikeByVehicle`,
  `source` its TrafficId, its driver as `attacker`) and its ram (`NpcRam`,
  the knock-down); a V's car stays its driver's strike. The owner applies
  a device's or a vehicle's strike from its copy of it (`StrikerBody`,
  `SourceBody`: the device by its entity, the car by its TrafficId, its
  proxy of the driver as instigator), its killer no player's; merged per
  striker and target like an NPC's (a turret's burst). The simulated host
  runs a sentry by its V (`HostWorld::SentryFire`).
- **Quickhacks** (`scripts/tandem/Hacks.reds`, milestone 5): a guest's
  quickhack on a proxy runs in its own game as in solo (panel, RAM, its
  cooldown and queue, upload bar, the effect on the proxy, whose effects
  reach the host as `NpcEffect` like a hit's). When its upload starts
  (`ScriptedPuppet.OnUploadProgressStateChanged`, `STARTED`) it sends
  `NpcHack` (action record, NPC, the upload time its perks give, whether
  it is traceable); the host keeps the real NPC being hacked for that long
  (`AIQuickHackStatusEffect.BeingHacked`, `…WithTraceableHack`), uploads
  from several players at once, ended in arrival order. A request older
  than its upload time is dropped unanswered (the plugin's queue), and the
  owner's endpoint says a guest's upload started only as the answer to a
  request of that guest's game now in the session (a game thread stalled
  across the guest's rejoin answered its old game's: soak-host 2026-12-05,
  `reply.unasked`). A guest's
  non-stealth quickhack effect makes the host's NPC do what the game does
  for the host's V (`NonStealthQuickHackVictimEvent`): alert
  (`NPCStatesComponent.AlertPuppet`), turn on the guest's puppet
  (`AIActionHelper.TryChangingAttitudeToHostile`) and trace that V
  (`PlayerHack` with `AIQuickHack.HackRevealPosition`). The host sends
  everyone every upload on its NPCs (`NpcHackState`, the host's V's too)
  and every `Quickhack`-tagged effect that comes and goes (`NpcStatus`);
  guests put them on their proxies, so the proxy looks hacked and the
  menu's "already affected" lockouts (the action's target-active prereqs,
  checked on the proxy) are the host's. **NPC netrunners**: a host NPC's
  hack on a puppet (`ScriptedPuppet.OnHackTargetEvent`) is not run there
  but sent to that guest (`PlayerHack`), whose game runs it on its own V
  through the same event, with its proxy as the netrunner: its ICE, the
  upload bar, the effect; an ICE counterhack lands on the proxy and goes
  back as an effect. One that comes before the guest's proxy of the
  netrunner waits for it up to 3 s (`TandemHacks.NpcHackWait`), then is
  given up (fallback `npc hack lost`). **Spreading** runs on the caster's game only, over
  its proxies (the vanilla spread takes the local player's stats, spread
  map and executor: on the host it would be the host's V's); each copy it
  lands is forwarded like any effect, and the host never runs a guest's
  completion effects, so it does not spread them again. **Cars**: the
  brake, accelerate and explode hacks on the copy of a car another V
  drives (`VehicleComponentPS.OnVehicleOverride…`) are not applied to the
  copy but sent (`VehicleHack`, through the host) to the driver's game,
  which applies them to its car as the police netrunner's hack on V's car
  (brakes: `ForceBrakesUntilStoppedOrFor` for the hack's length) or as the
  quickhack itself (accelerate: `ActivateNetrunnerQuickhack`, which the
  engine ends after its length, research §13.238); the wheel is the
  driver's again when it lets go (`hacks: the car we drive is ours
again`, with how long it held; one still on 15 s past its length is
  said too); taking control of such a car (or of one
  another V drives remotely, or of a partner's own car) is refused, the
  hacker told who drives it; a shared one is handed to the hacker's game
  while it drives it ([`remote-views.md`](remote-views.md)). One on a shared
  vehicle no V drives goes to every game (`TrafficHack`): its owner applies
  it, the others mark it (`devices.md`, "A partner's hack, marked"). Not
  yet verified in game (scenarios `hacks-upload`, `hacks-guest`,
  `hacks-car`, `pair-car-hack`, `traffic-hack`).
  **Breach Protocol** (`scripts/tandem/Breach.reds`, devices.md "Breach
  Protocol"; built as planned, `Breach{access point, programs}` to the
  host, not yet run in game): the minigame is the breacher's, with its
  rewards (the loot stays the guest's, paid once the host grants the
  breach); its outcome (`AccessPointMiniGameStatus`
  and the `HackingMinigame` blackboard, so a mod that skips the minigame is
  covered) goes to the host, which breaches the network once for everyone
  and refuses a second breach; the host runs the daemons on the network's
  devices and its NPCs with the breacher's puppet as executor
  (`ProcessMinigameNetworkActions`, `ScriptedPuppetPS.OnSetExposeQuickHacks`,
  the game's own program actions), every other game on the NPCs of it that
  it runs, and the Breach Protocol quickhack on an NPC goes to that NPC's
  owner (`Breach` with its NPC). The daemons' effects come back as
  `NpcStatus` (Hacks.reds forwards them with the quickhack ones), so
  proxies look weakened and linked partners see them tinted (comms.md).
  Open: an upload of the same hack by another
  player shown as locked in the menu while it runs, the host NPC
  netrunner's own AI not told how its forwarded hack ended, take control.

## Open problems

- **Quickhacks from two players on one target.** Both Vs can hack the same
  NPC, device, camera, turret or car at once, as two netrunners would:
  uploads in progress at the same time, effects stacking or not by the
  game's rules (two Short Circuits damage twice, two Overheats refresh one
  burn, Reboot Optics while blinded), the target's queue of uploads and its
  per-target cooldowns (a quickhack already running on it, the "already
  affected" lockouts), RAM costs paid by each V on their own, and the
  target's trace (an NPC tracing back to one netrunner, not to both). The
  owner of the target (host for NPCs and devices, the driver for a car)
  applies the uploads in the order they land and tells both players what
  is running on it, so each one's scanner shows the true state.
  Done (2026-11-18, not yet verified in game): what Inside the plugin
  lists under **Quickhacks**.
  A V can also quickhack the car another V is driving (vehicle quickhacks:
  forced acceleration, sudden brake, loss of control, overheat). The
  driver's game owns that car, so the hack is a request to that game: the
  driver feels it exactly as from an NPC netrunner (the car fights their
  input), and every other game sees the result through the car's usual
  sync.
