# Every way of fighting, between two players

What each way of fighting does in a session, by who attacks and what is
hit, and the rules that make it so. The mechanisms are in
[Fights and quickhacks](combat.md); NPCs in [NPCs](npcs.md); detection,
takedowns and finishers in [Stealth](stealth.md); time bending in
[Time](time.md); what each message guards against in
[Consistency](consistency.md). Perks are read in
[research/coop-perks.md](../research/coop-perks.md); the Relic tree
(Phantom Liberty's Espionage perks: breaches, relic camo, the arm
cyberware's relic attacks) is audited on its own, from
[coop-perks.md §4](../research/coop-perks.md#4-relic-tree-espionage). Phantom
Liberty is required: its weapons, cyberware, the Relic and its ultimate
quickhack (Blackwall Gateway) are rows here like the base game's.

**Rules this matrix holds to.** Perks and records are never modified. Each
player perceives single-player mechanics: whatever the attacker's game
decides (aim, lock-on, the projectile's flight, the explosion's reach, its
own perks) and whatever the target's game decides (armour, block, parry,
dodge, perks, death) runs as in solo, each side once, on the game that owns
it. A V never loses a limb (`TandemOutcomes.KeepsLimbs`).

## Legend

Columns: the attacker (the host's V, a guest's V) against a host NPC, the
other player's V, or its own V (self damage), and what the other game shows
of it.

- **W** works: seen in game, or the owner's game runs vanilla untouched.
- **D** degraded: works, with the loss named.
- **B** broken: does not work.
- **U** untested: built, holds by construction, not run in game yet.
- **–** not a thing (no such attack in the game).

Friendly fire between the Vs is the session's rule (`friendly_fire = on` in the
host's `tandem.ini`, `proto::Rules`, every game plays by the host's): **on by
default**, so every V hit on the other V's puppet runs the attacker's side
and goes as `AreaHit` to that V's game (U; what it takes, the gun that stays
up, burns: `combat.md`, "A partner's hit"). Off, every "other V" cell is "no
damage" (W: vanilla drops a hit on a friend,
`DamageSystem.CheckForQuickExit`, and tandem drops the rest before
`DealDamages`). Why: [Decisions](#decisions).

## The Vs attacking

Counts at the end. Evidence names a scenario, a code path or a dated check.

<!-- prettier-ignore -->
| Way of fighting | Host V → host NPC | Host V → guest V | Host V → own V | Guest V → host NPC | Guest V → host V | Guest V → own V | Seen on the other game |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Power weapons (pistols, revolvers, rifles, SMGs, shotguns, LMG/HMG, precision, snipers; ricochets) | W vanilla | W off / U on (`AreaHit`) | W vanilla (ricochets) | W gun hits and deaths (`npcs-hit`, 2026-11-18); U the whole outcome (`outcomes-*`) | W off / U on | W vanilla | W muzzle flash, shells, report, reload (28 shots, 2026-11-18); U the tracer: the weapon's hitscan trail from the puppet's muzzle to where the shot ended, beside the drawn bullet (impact, decal), and a ricochet's leg on to what it hit (`Cue` Trace and Ricochet, `presence-ricochet`; not yet run in game; **was D**: no tracer or bullet) |
| Tech weapons (charge, piercing walls and cover) | W vanilla | W off / U on | – | U the charged shot pierces on the guest's own copy of the static geometry and strikes the proxy behind it (`WeaponFullyCharged` set in its pipeline); D a door open on one game and shut on the other (devices) | W off / U on | – | U the shot, and the charge on the puppet's copy of the weapon: its glow at the shooter's charge, the NPC charge effects and sound, released or discharged (`Cue` Charge, `presence-charge`; not yet run in game; **was D**: the shot, not the charge glow) |
| Smart weapons (lock-on, guided rounds) | W vanilla | W off / U on | – | U locks on proxies (the host's record, its targeting components, the host's attitudes copied), the rounds home on the guest's game | W off / U on | – | U the round homes on its lock from the puppet (`Throw` Smart, scenario `combat-throw-guest`); U with no lock the others know, a plain round to where it was aimed (`Cue` Trace) |
| Dual wielding (akimbo: a pistol or revolver in each hand, patch 2.4) | W vanilla | W off / U on | – | U each hand's hit is a strike like any other, the off hand's with `kStrikeLeftHand` (the host's hit is the puppet's left weapon's; `outcomes-offhand`) | W off / U on | – | U both weapons in the puppet's hands, each hand's flash, shells, bullet, ricochet, charge, smart round and reload from its own weapon (`players.md`, "Dual wielding"; `presence-akimbo`) |
| Melee weapons: blades, blunt, fists | W vanilla | W off / U on | – | W punch (`npcs-punch`, 2026-11-18); U blade wounds and the limb cut by the host's hit reaction (`outcomes-blade`), U non-lethal knock-out (`outcomes-knockout`), U poise and the finisher it opens (`outcomes-poise`) | W off / U on | – | U swing sound (`AI_PlayMeleeAttackSound`), the swing in the pose stream |
| Arm cyberware: mantis blades, gorilla arms, monowire | W vanilla | W off / U on | – | U as melee: the arm in the puppet's hand on the NPC's owner, each strike made with it (its wound by the arm's type, its hit reaction on the zone it landed on), charged attacks strong melee (`arms-host`, `arms-guest`, `pair-arms`); U gorilla arms' one-punch slow motion kept off the host's V (`OnSetSlowMoForOnePunchAttackEvent`, was D: coop-perks §5.3; `arms-host`); U monowire's upload through the quickhack path (its strong attack runs the selected quickhack as the panel would, `TriggerSpecialQuickHackAttack`) | W off / U on | – | U the arm held by the puppet (`query held puppet`); W the arms' look: holstered, the arms group of the cyberware worn (was always `holstered_default`, engine/look.cpp); drawn, the puppet's own arms hidden while the item is in its hand (two hands, not four; players.md, "Arm cyberware"; `pair-arms` close-ups, not yet passed in game) |
| Thrown knives and axes | W vanilla | W off / U on | – | U the projectile's hit is a strike | W off / U on | – | U a copy flies from the puppet, sticks where the real one stuck and goes when its owner picks the real one up (`Throw` Knife); the copy refuses every pickup |
| Grenades: frag, incendiary, EMP, biohazard, sonic (damage, status effects) | W vanilla | W off / U on | W vanilla | U the explosion runs on the guest's game, each proxy's share a strike, its status effects `NpcEffect`; D NPCs beyond the guest's 60 m proxy range are out of its reach | W off / U on | W vanilla | U a copy flies from the puppet, its fuse held, and explodes where and when the real one did (`combat-throw-host`, `combat-throw-guest`), kept on the real one's path meanwhile (`ThrowPath`, `combat-throw-bounce`); its hits are dropped |
| Flash and smoke grenades (perception) | W vanilla | – | W vanilla | U flash: the blind status effect goes as `NpcEffect`; U smoke: the copy's vision blocker stands on the host, so its NPCs lose sight as vanilla's do | – | W vanilla | U as above |
| Recon grenade (reveal) | W vanilla | – | – | U on the guest's own proxies | – | – | U the shared NPCs in its radius revealed for the linked players (comms.md, `TandemComms.ReconRevealed`; not run) |
| Cutting (laser) and piercing grenades | W vanilla | W off / U on | W vanilla | U as grenades (lasers on the guest's game) | W off / U on | W vanilla | U the copy cuts its own harmless lasers |
| Sticky and homing delivery | W vanilla | W off / U on | W vanilla | U | W off / U on | W vanilla | U the copy sticks or homes by itself, then is put where the real one ended |
| Mines | – (no player mine in 2.50: `MineDispenser` is an empty stub) | – | – | – | – | – | – |
| Arm projectile launch system (rounds, charged, tracking) | W vanilla | W off / U on | W vanilla | U the explosion on the guest's game, strikes | W off / U on | W vanilla | U a copy from the puppet's left-hand launcher (`Throw` Launcher: the round, a part of the arm, installed on the puppet's arm; quick or charged, `kThrowQuick` / `kThrowCharged`, set on the copy: engine/combat.md §13.195); D none when the puppet does not hold the launcher (`Held`) |
| Sandevistan, Kerenzikov, slowed time | W vanilla on its own game | – | – | U bubbles (time.md, scenario `time`) | – | – | U the bubble on the others (time.md), and the game's soft slow-motion cue on a V it slows (`time-scan`); U the ability's status effect seen on the puppet (presence.md, "Status effects") |
| Berserk, ground slam, superhero landing | W vanilla | W off / U on | – | U the area attacks on the guest's game, strikes; U the slam's noise relayed (`Noise`) | W off / U on | – | U the slam's two waves (`Attacks.GroundSlamFar`, `GroundSlamNear`) started from the puppet where the V's started, at its reach (`Cue` Slam, `AbilityCues.reds`, `presence-abilities`; **was D**: no slam effect), their hits dropped; U Berserk's own status effect look on it (`StatusVisuals`) |
| Optical camo | W vanilla | – | – | U the host's NPCs lose the puppet (`Stealth`, `stealth-guest`) | – | – | U the puppet wears the camo record itself, as transparent as the V (`Stealth`, `presence-status`) |
| Chain lightning, cyberware explosion | W vanilla | W off (puppet hits dropped) / U on | – | U strikes on proxies; the chain picks proxies with no attitude check, a partner's puppet left out (`PartnerFire.reds`) | W off / U on | – | U the chain's arcs (`Attacks.ChainLightning`) from the struck NPC to each it jumps on to, the explosion's blast (`Attacks.CyberwareExplosion`), shockwave and body effect, from the puppet (`Cue` ChainLightning, CyberwareExplosion; `presence-abilities`; **was D**: no effect), their hits dropped; D the struck NPCs' own electric flash is not played on the other game |
| Combat quickhacks: Short Circuit, Overheat, Synapse Burnout, Contagion, Detonate Grenade | W vanilla | – (no hack on a friend) | – | U the upload and effect run on the guest's game, effects to the host (`hacks-upload`, `hacks-guest`); U spread on the caster's game only; U refused whole (upload, effects, ticks) on an actor of the host's scene while it lasts (story.md, the host's backstop); U Detonate Grenade's grenade (`GrenadeLvl4HackEffector`) is the NPC's, on its owner's game as in solo: its blast's instigator the NPC (`BaseGrenade.m_user`), so the neighbours it kills are nobody's kill, as in solo; the NPC's own death is the caster's (the hack's `Debuff` effect applied on the owner sets its last hit: `npcs::EffectIsHit`, `KillerOf`; **was D**: nobody's kill) | – | – | U upload bar and status on the proxy (`NpcHackState`, `NpcStatus`) |
| Covert quickhacks: Ping, Sonic Shock, Reboot Optics, Memory Wipe, Request Backup, Whistle | W vanilla | – | – | U as above; U Whistle walks the NPC to the guest, facing it, its legendary turn-away the guest's (Reactions.reds); U a take-over (`SetFriendlyEffector`) makes the NPC the guest's ally; U Ping's squad reveal and network pulse go to the linked players (comms.md) | – | – | U |
| Control quickhacks: Cripple Movement, Weapon Glitch, Cyberware Malfunction | W vanilla | – | – | U; refused on a host scene's actors as every quickhack | – | – | U |
| Ultimate quickhacks: Suicide, Cyberpsychosis, System Collapse, Blackwall Gateway | W vanilla | – | – | U the kill or madness on the host's NPC; U System Collapse's trace and cost buffs (`SystemCollapseModifyRevealBarEffector`) are the caster's, given by its own game where the effect runs on its proxy; the forwarded effect, its instigator the caster's puppet, gives none to the host's V (was D: coop-perks §6.2; `TandemHacks.ByAnotherV`) | – | – | U |
| Breach Protocol | W vanilla | – | – | U the minigame on the guest's game, its rewards paid there once the host grants the breach (a refused one pays nothing and names who was first); its outcome a `Breach` to the host: the network breached once for everyone (the access point's record), its daemons run by the host on the network's devices and its NPCs from the guest's puppet, by every other game on the NPCs it runs (`breach-guest`, devices.md); U the quickhack on a host NPC: that NPC by its owner, its network by the host; U a mod that skips the minigame (AccessPointSkip) through the same outcome | – | – | U the puppet busy in its minigame (activities.md); the daemons' effects on proxies (`NpcStatus`), the devices through their state (`breach-host`) |
| Operating systems: cyberdeck (RAM, queue, Overclock), Sandevistan, Berserk | W vanilla | – | – | W the caster's own game (RAM, cooldowns, queue on the proxy: coop-perks §6.1) | – | – | – |
| Vehicle combat (mounted guns, missiles, rams) | W vanilla | U the copy of the driver's car running over the other V knocks and hurts it on that V's game as any car there, friendly fire on or off (the user, 2026-12-07), once: the driver's game sends nothing of its collision (`TandemCombat.IsVehicleCollision`; `wheels-run-over`), nor does a host whose traffic runs into a puppet (`ForwardsToPlayer`, pass 5: hit twice) | – | U hits from the driver's game on proxies; D missiles not shown (vehicles.md) | U the same, either rule | – | D |
| Environment: explosive barrels and devices, turrets, electrified floors | W vanilla | W off / U on | W vanilla | U the guest's copy goes off on its game, and the host's from the guest's puppet (`ExplosiveDevice.TandemDetonate`, `devices-barrel`; not yet run in game): the host's NPCs it kills are the guest's kills, its crime the guest's (**was D**: no instigator, nobody's kill); U the host's copy's blast never hurts the host's V (`IsRemoteComputed`): the guest's own copy hit the host's puppet and says so (`AreaHit`, friendly fire on), or nothing (off); was D: spared or not by the friend rule, so hurt twice or against the rule | W off / U on | W vanilla | D; turrets: the host's turret's aim and shots drawn on every copy, a shot at a V fired by that V's game (devices.md, "A device's fire"; built, not run) |
| Weak spots (a boss's plates and heat sinks: `WeakspotObject`) | W vanilla | – | – | U the guest's fire breaks the proxy's on its screen (its look only: its fact and its blast are the owner's, `TandemDisarmOnProxy`, pass 5), and the share of its health each hit took goes to the NPC's owner (`WeakSpotHit`), whose real one takes it: its fact and the boss's next phase on the game that runs it (`npcs-weakspot`; not yet run in game; **was B**: the guest's `AddFact` landed on its own game) | – | – | U the owner's break reaches every proxy (`BossState`: each weak spot's health, a broken one broken the game's way; `bosses.md`) |
| Environment: falls, drowning, fire, own crashes | – | – | W vanilla | – | – | W vanilla | U a burn, shock, poison or bleed on the V shows on its puppet, its look and sound only (`StatusVisuals`, `presence-status`) |
| Finishers and takedowns | W vanilla | – | – | U a request to the host, played on the real NPC (`takedowns-host`); U the finisher a broken guard offers goes to whoever broke it (`PoiseBroken`) | – | – | U the workspot on the puppet |

## The host's NPCs attacking

<!-- prettier-ignore -->
| Attack | On the host's V | On a guest's V | Seen on the other game |
| --- | --- | --- | --- |
| Choosing whom to attack (threat weights) | W vanilla | U the guest's puppet weighed as a player (the player's base and terms, `BlockTargetingPlayer` honoured: `Threats.reds`, `npcs-target-guest`; not yet run in game; **was D**: weighed as an NPC, 0.01 against V's 1.0) | U the proxy's target (`NpcAnims`) |
| Gunfire | W vanilla | W fired from the proxy and applied on the guest's game (seen 2026-11-22: 5 % of V's health a hit, the world between muzzle and V stops it as in solo, said per shot), whether it may land the host's time between hits on the puppet (`npcs-shoot-guest`; **was B** too: every shot missed, the proxy's line of sight reads 0), by a player's rules: the group and cover coefficients and a V's base, which the game gives no NPC target (`TandemShouldHitAsPlayer`, `npcs-shoot-puppet`; not yet run in game); a puppet that came after its NPC was made hostile, left to the 5 s reports (`npcs-shoot-puppet-late`, which was `npcs-shoot-puppet-one-way`, not yet run: in that order, the NPC seeing and targeting the puppet, none of 154 shots might land, npcs-shoot-puppet 2026-12-21; each shot aimed to miss says its gate and what the gates read at debug, `TandemShots.MissLine`); **was B**: those hits were dropped as a proxy's own (`IsProxyComputed`), fixed here (`TandemShots.IsSimulatedHit`); a shot at a point with no target named (Placide's shotgun, the Defender droid: an AI action aimed at a position) is at the NPC's combat target when the point is within 3 m of it (`combat::AimOf`, `TandemShots.AimOf`, research §13.197; `boss-placide`, `boss-pl-droid`, not yet run; **was B**: never announced, it hit nobody on the host) | U the shot on the proxy (`NpcShot`) |
| Smart weapons | W vanilla | W the proxy fires the guided round the host's AI tracks (`NpcShotAt` `kShotAtTracked`: its smart weapon locked on the puppet), homing on the guest's V; a round its time between hits says misses flies past; the hit is still the guest's (`npcs-shoot-guest-smart`, passed 2026-11-22; **was D**: plain rounds, no lock) | U |
| Melee | W vanilla | U the host's hit is held until the proxy's swing lands on the guest's screen, then run on its V (`TandemFight.MeleeHold`, `combat-melee-guest`); W on two games (`pair-combat-target`'s knife gangers, `boss-sasquatch`, `boss-animals`: passed 2026-12-06 on 2.50, not yet run on 2.51): the puppet held seen (its visible object, `combat::PuppetSeen`, §13.206), the AI's player-only conditions taking a puppet (§13.208), our NPCs' senses tracing it past our V's tick distance (§13.232), a boss's grab blows dealt on the held V's game (`combat::KeepsProxyHit`); **was B**: they held the guest's puppet as their target and stood taunting (research §13.197) | U the NPC's animation (`NpcAnims`) |
| Blocking an NPC's melee | W vanilla | U on the guest's game (`ProcessDefensiveState`, which defends only from more than 135 degrees of the attacker's facing: the proxy's, kept on its owner's track by our controller, research §13.219), and the host's NPC recoils (`Defended`, `combat-defend`); **was B**: the proxy's own behaviour walked it 7 m off, no block or parry in 24 blows (pair-blade-deflect 2026-12-05) | U |
| Deflect and parry | W vanilla | U as blocking; the parry's stagger on the host's NPC (scenario `pair-blade-deflect`, knife part: a tap every 0.7 s, block or parry asserted, a timed parry noted) | U |
| Bullet block, deflect and parry with a blade | W vanilla | U the shot is the target's game's (`Shots.reds`), so the game's own `ProcessBulletBlockAndDeflect` runs there with its perks and stamina; a blocked or deflected shot tells the NPC's owner (`Defended`, recoil there); a deflected bullet strikes the proxy (a strike, `Attacks.Reflexes_Right_Milestone_2_Deflect`); scenario `pair-blade-deflect` (both ways; the blocking V immortal, its health noted: the second ganger's shots, about 50° off the blade's facing, hit through the block, 2026-12-05) | U |
| Grenades | W vanilla | U damage as `PlayerHit`; U seen: a copy from the proxy (`kThrowByNpc`); **was B** (nothing flew) | U |
| Thrown knives, launchers | W vanilla | U damage as `PlayerHit` | U a knife (`ThrowableKnifeNPC`, Kurt Hansen's) flies from the proxy's hand (`Throw` Knife, `kThrowByNpc`), stops where the real one stuck, goes with it (in a V: at once); a launcher fires through its weapon (`AIWeapon.Fire`): its round is the proxy's shot (`NpcShot`, `NpcShotAt`); `combat-throw-npc-knife` passed 2026-12-21, `boss-kurt`'s knives and a launcher not run |
| Netrunner hacks | W vanilla | U on the guest's V (`PlayerHack`, `hacks-guest`); U cut short when its owner's netrunner is interrupted (`HackingInterrupted`, `HackRevealInterrupted`, a cyberware malfunction on it: `NpcStatus` puts it on the proxy, which the upload reads; `hacks-interrupt`); U a trace's end sets the netrunner's squad on the guest's puppet on the owner's game (`HackTraced`, `hacks-trace-squad`); U any hack's end on the guest's V ends the netrunner's hack action on its owner (`HackDone`: the game's `HackingCompleted` signal, which `AISubActionQuickHack` waits for; was: it stood hacking), `hacks-guest`; not yet run in game | U |
| Area attacks, explosions, fire | W vanilla | U `PlayerHit`, the target's side on the guest | U |

## Companions and allies

Jackie, Panam, Judy, Takemura and every other follower (`AIFollowerRole`,
`ScriptedPuppet.IsPlayerCompanion`) are the host's NPCs: the guest sees
proxies of them.

<!-- prettier-ignore -->
| What | State |
| --- | --- |
| They see the guest as an ally | U: a puppet gets V's attitudes per agent (Attitudes.reds), so they never target it, and their stray hits on it are dropped as vanilla drops a friend's |
| The guest cannot hurt them | W: friendly to the guest's V on its game (the proxies' attitudes), vanilla's friend rule |
| They fight whoever fights the guest | U: on the host, an NPC hitting a guest's puppet or hit by a guest becomes the combat target of every companion hostile to it, as a combat command makes it (a threat alone leaves a companion out of combat while our V is in none: `TandemReactions.TakeOn`, engine/npcs.md §13.196; `TandemReactions.RallyCompanions`, said in the debug log: `reactions: companion … takes on …`); scenario `companions-guest` (`test follower [foe|report]`, `FollowerTest.reds`: a test NPC made our V's follower the game's way, `AIFollowerRole`), not yet run |
| They follow the guest | W by decision ([Decisions](#decisions)): a follower follows the V its quest gives it to, the host's, as the game does; the guest's game shows the proxy doing so |
| They revive a downed guest | – (vanilla companions revive nobody) |

## Healing and consumables

<!-- prettier-ignore -->
| What | State |
| --- | --- |
| The heal, its charges, its perks (Blood Pump, overshield) | W: the V's own game, vanilla |
| The inhaler, injector, food or drink in the puppet's hand | U: the item is in the V's left hand for the animation (`ConsumableUseEvents`), so `Held` puts it in the puppet's; D it appears when the puppet's copy has spawned, a moment late |
| The animation | U: the pose stream moves the puppet's arms |
| The heal's screen effect | – (first person only) |
| The heal's own status effect (its glow, its sound) | U: seen on the puppet, never applied to it (`StatusVisuals`, `presence-status`) |

## Counts

Each cell counted once, by the worst state it names (B, then D, then U,
then W; "W off / U on" counts as the default, W; "was B" is history),
2026-11-22 (the melee cell on a guest's V B since 2026-12-01; the slam,
Detonate Grenade and followers' cells out of D 2026-12-20):

<!-- prettier-ignore -->
| Table | Cells | W | D | B | U | – |
| --- | --- | --- | --- | --- | --- | --- |
| The Vs attacking (29 rows × 7) | 203 | 72 | 13 | 1 | 40 | 77 |
| The host's NPCs attacking (11 × 3) | 33 | 11 | 1 | 1 | 20 | 0 |
| Companions and allies | 5 | 2 | 0 | 0 | 2 | 1 |
| Healing and consumables | 5 | 1 | 1 | 0 | 2 | 1 |
| All | 246 | 86 | 15 | 2 | 64 | 79 |

Before this change three of today's U were B (NPC gunfire on a guest, NPC
grenades and every V's thrown object unseen on the other game) and the
"Seen on the other game" column had no U for throws at all.

## Throws

`scripts/tandem/Throws.reds`, `proto::Throw` and `proto::ThrowEnd`.

- **The thrower's game owns the object.** Its grenade, knife or launcher
  round is the real one (vanilla's flight, bounces, hits, explosion). When
  it leaves the hand (`BaseGrenade.OnShoot`, `MeleeProjectile.OnShoot` and
  `OnShootTarget`, `ProjectileLauncherRound.OnShoot` and `OnShootTarget`,
  our V the owner) it sends `Throw`: a number, the kind, the item (the
  grenade, the knife whose `projectileTemplateName` the copies spawn, the
  launcher's round), where it left and its velocity (the event's
  `startVelocity`, else measured over 50 ms), sticky or homing, and what a
  homing one flies at (a session NPC or a V). Its end (`Detonate`, a knife
  stuck in `OnCollision`, `TryToReleaseProjectile` when its owner picks it
  up, `Release`, `ExecuteGameEffect`) goes as `ThrowEnd`.
- **The others launch a copy from the thrower's puppet.** A grenade the
  AI's way (`AISubActionThrowItem.ThrowItem`): in the puppet's left hand
  (the one it shows from `Held`, else given), once the slot's spawn of it
  is done (`IsSlotSpawningItem` false: taken from a slot still spawning
  it, an item is destroyed, engine/presence.md §13.97), then a
  `gameprojectileSetUpAndLaunchEvent` with the thrower's origin and
  direction and a parabola of its speed and the grenade's gravity
  (`ParabolicTrajectoryParams.GetAccelVelParabolicParams`). The hands wait
  for it (`puppets::ArmStep`'s busy hand) and are checked against `Held`
  half a second after it flies (a dual wielder's second pistol back:
  `combat-throw-akimbo`, not run). The grenade items a puppet is given for
  its copies leave its inventory 10 s after its last copy of that grenade
  is over (none waiting, flying or lying, none in a hand: the copy is that
  item's entity, and a detonated one is released after its blast;
  `TandemThrows.PutSpentAway`, 2026-12-14, not run). A knife or a
  round the player's way: a `gameprojectileSpawnerLaunchEvent` on the
  puppet's knife or launcher, from the thrower's origin and direction (a
  round: the thrower's round installed on the puppet's arm first, its
  action set on the copy before its `OnShoot`). The
  copy's fuse is held (`m_detonationTimerActive` off); at `ThrowEnd` it is
  put where the real one ended and detonated, stuck or released there (the
  newest copy of that number: a thrower's world built again, a save
  loaded, numbers from 1 while an old stuck knife may wait). An end that
  came before the copy's launch event set it up (`m_isAlive` comes with its
  `Reset`: a short throw, or the end in the launch's frame) is played once
  it is, tried each frame for 3 s (`BaseGrenade.TandemEnd` answers false
  before; ended then, the launch held its fuse and it lay armed). No
  end in 15 s: released quietly; its thrower leaving releases it at once
  (`TandemThrows.Left`: left in flight without it, a cutting grenade's own
  homing ended its copy 8.6 s in, combat-throw-kinds 2026-12-07). A throw that waited more
  than 1 s in the queue (`combat::kThrowStaleUs`, a stall) is not launched.
- **A grenade's copy follows the real one's path.** The thrower's game
  says where its grenade is and how it moves (`ThrowPath`, State channel:
  4 times a second in flight; at each bounce of the thrower's own (its
  `BaseGrenade.OnCollision` only queues the place and moment, it may run
  on a job thread; the tick says the bounce's place with the speed it left
  at, measured 40 ms later, at most every 0.15 s an object: a rolling
  grenade touches the ground every frame); once more when it lies still;
  the same for an owner's NPC's grenade, bounces aside). A copy within 1.5 m of it (0.4 m lying still) flies on
  untouched: the same arc on the same geometry. One that strayed (it
  bounced off a car one game alone has) is put on the real one's path
  (`combat::FollowPath`, `BaseGrenade.TandemFollow`: its trajectories
  cleared, placed there, a parabola of the real one's speed and the
  grenade's gravity), or laid where the real one lies. A sample that waited
  0.3 s is dropped (`kThrowPathStaleUs`). Knives and launcher rounds fly
  straight for well under a second: their end places them.
- **A copy deals no damage**: its hits come from a remote V's puppet, and a
  puppet never deals damage on our game but through `AreaHit` (on our V) or
  a strike (the host, on its NPCs): `TandemOutcomes.IsRemoteComputed`, on
  every game now. What it does besides damage stays: its look and sound,
  the grenade marker on the HUD, smoke's vision blocker and the explosion's
  stimuli on the host, which are its NPCs' senses of a guest's grenade.
  Vanilla also sets the quest fact `player_threw_a_grenade` (a tutorial's)
  for a copy on the host.
- **A thrown knife is its owner's.** The real one lies in the owner's world
  and is picked up there as in solo (`Cool_Right_Perk_3_1` with it). A copy
  refuses every interaction (`OnInteractionActivationEvent`) and hides its
  prompt, and goes when the owner picks the real one up: a stuck copy is
  kept until that end (`ThrowEnd` Gone; 2 min without it, its owner
  leaving or the session's end, released quietly). A copy is known from its set-up
  (`MeleeProjectile.OnProjectileInitialize`: its owner is a puppet), before
  any of vanilla's releases can ask (its weapon's `ThrowRecovery` refill, a
  pickup on touch, its lifetime, a listener an earlier throw of the pooled
  projectile left), and every one of them is refused until its owner's
  word (`combat::BladeGoes`): the pool destroys only what was released to
  it (research engine/combat.md §13.246). Until 2026-11-29 the copy was
  dropped at its stuck end, so the pickup found nothing and the copy
  stayed in the world; until 2026-12-06 it was known only once the tick
  had bound it, a frame after its shot, and a release asked before that
  took it.
- **Smart rounds** (`ThrowKind::Smart`, State channel, one per shot): our V's
  smart weapon fired (`ShootEvents.OnEnter`) with a lock (the HUD's
  `UI_ActiveWeaponData.SmartGunParams`, the locked target first): the
  others' puppet fires a guided round at it as an NPC's smart gun does
  (`AIWeapon.Fire`: `smartGunIsProjectileGuided`, `trackedTargetComponent`).
  With no lock the others know (nothing locked, or an NPC they do not
  share) the round is drawn as a plain one to where it was aimed
  (`Cue` Trace, presence.md).
- **The host's NPCs' grenades and knives** (`kThrowByNpc`, the thrower in
  `npc`; their owner's, a guest's own NPC too): the guests launch a copy
  from the NPC's proxy; its damage is the host's (`PlayerHit`), the copy's
  hits are a proxy's own (dropped, `IsProxyComputed`, on every target
  now). An NPC's knife is an item thrown from its hand as a grenade is
  (`AISubActionThrowItem.ThrowItem`): its copy is given to the proxy's left
  hand and launched along the real one's measured course, ignoring every
  V here (its hit on our V would play the knife's hit animation for a
  throw that may have missed); it stops where the real one stuck
  (`Stuck`), goes when that one is released or stuck in a V (`Gone`).

## NPC melee at a guest

**Decision: the host's NPC decides to attack; the guest's game decides how
the hit lands, timed to its own screen.** Moving the whole melee attack to
the guest's game, as shots were (time.md), was weighed and not done:

- A shot is a projectile the guest's game can fire from the proxy on its
  own (`AI_ShootAt`); a melee attack is an animation-driven hit window on
  the NPC's own state machine, which a proxy (AI off, its animation the
  host's) does not run. The guest would have to rebuild the attack from the
  animation it is shown, and its timing from the network.
- What single player gives the target is block, parry and dodge **against
  the swing it sees**. The host's `PlayerHit` arrives one way-trip after the
  host's hit frame, while the proxy shows that frame an interpolation delay
  after it: the hit came ~100 ms **before** the swing on the guest's screen,
  so a parry timed to the swing was too late. Holding the hit for the
  difference (`combat::MeleeHoldUs`: the proxy's track delay minus the
  transit, at most 300 ms) lands it when the swing does. The target's whole
  side then runs on the guest's game as before: `ProcessDefensiveState`
  (block, parry with its timing window, Kerenzikov), armour, perks,
  dodge invulnerability.
- The attacker's side of a defended hit is the host's NPC's, so the guest
  tells the host (`Defended`): the host plays what vanilla plays on an
  attacker whose attack was blocked or parried (`myAttackBlocked` /
  `myAttackParried`, the `MyAttackBlocked` / `MyAttackParried` AI event,
  `BlockSignal`), so it recoils and staggers. Bullets blocked or parried
  with a blade report the same.
- What it leaves: whether the swing connects at all is still decided on the
  host against the puppet, which trails the guest by a way-trip and its own
  delay: a guest that dodged out of reach on its screen can still be hit
  (then its dodge invulnerability may still save it). A range check on the
  guest's side (the proxy to our V against the attack's reach) is the next
  step if it shows in play.

## Decisions

- **Friendly fire: on by default, `friendly_fire = off` in the host's
  `tandem.ini` or on its settings page.** The user, 2026-12-27: "friendly
  fire should always be enabled by default, i mean partner just need to
  target correctly". It replaces the default of 2026-11-19 (off); a host
  rule covering every hit, as decided then. Off, no V's hit reaches another
  V, explosions included. The pellets of one shot take one hit's share of a
  V's health together (decided for the polish of 0.5.0, the same day).
- **Melee at a guest stays decided by the host, landed by the guest**
  (above).
- **Copies, corrected, not streams.** A thrown object's flight is not
  replayed sample by sample: the copy flies the same arc on the same
  geometry by itself, and is touched only when it strayed from the real
  one's path (a grenade, `ThrowPath`) and at its end.
- **Mines**: there are none for players in 2.50; placed mines and
  explosive devices are the host's devices (the devices work).
- **Followers follow the quest's V** (2026-12-20): Jackie, Panam and the
  rest are given to the host's V by the host's story (`AIFollowerRole`'s
  leader); none follows a guest. They take the guest as an ally and fight
  its attackers (above); following two Vs would be a follower AI of ours.
- **A take-over's perk is nobody's** (2026-12-20): `SetFriendlyEffector`
  reads `CanBuffMechanicalsOnTakeControl` from the host's V, but 2.51
  grants that stat to nobody and its buff is no record (research
  coop-perks.md, §6.2): reading the caster's V would give nothing more.

## Open

- Everything U above: the scenarios to run are `combat-throw-host`,
  `combat-throw-guest`, `combat-throw-bounce`, `combat-friendly-fire`, `combat-friendly-fire-off`,
  `combat-defend`, `combat-melee-guest` and the `outcomes-*` ones.
- Arm cyberware in game (`arms-host`, `arms-guest`, `pair-arms`): the
  arm on the puppet (an NPC body given V's arm item), its look holstered,
  the one-punch slow motion kept off the host's V; System Collapse's buffs
  seen on the guest who cast it and not on the host (coop-perks §6.2;
  built, `hacks-ultimate` checks the effect on the NPC only);
  NPC knives shown on guests by Kurt himself (`boss-kurt`, two games; the
  mock player's NPC throws Kurt's knife in `combat-throw-npc-knife`, passed
  2026-12-21), and an NPC's launcher (no scenario fires one). Run
  `presence-ricochet` and `presence-charge` (built 2026-11-21).
- A grenade's copy put back on its path: whether the new parabola starts
  from the place given (engine/presence.md §13.93), to see in
  `combat-throw-bounce`.
- A bounce said at its place (no scenario: the game must throw): as a host
  with a mock guest (`task peer -- join … --mode idle`), throw a grenade
  at a wall by hand; the mock player logs `player N's throw M is at …` at
  the wall a moment after the bounce, and `tools/game.sh cmd throws report`
  counts `(K at a bounce)`; a rolling grenade says at most 7 a second.
