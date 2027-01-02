# Bosses

Every boss and mini-boss fight of the base game and Phantom Liberty in
co-op: what each is made of, the co-op design for each part, what is
built, the scenarios and the known limits. Built 2026-11-28; what has
run in game is in `coverage.md`, Bosses (`boss-*`). Every row is read from the 2.50 scripts (engine facts
§13.181, `research/engine/npcs.md`) and the quests' known structure; its
in-game half is the scenarios below and the checklist. Records the scripts
do not name are found in game with `boss catalogue` and `boss find`
(scenario `boss-catalogue`).

## The catalogue

A boss is an NPC of rarity Boss (`ScriptedPuppet.IsBoss`; the boss bar,
`BossThreatCalculation`, pinning), or of NPC type Chimera or Cerberus
(Phantom Liberty's). Its phases are status effects its own component puts
on it, from its health (a listener on the Health pool) and from tags of
effects the quest, its AI or a hack apply; its weak spots are entities of
their own (`ScriptedWeakspotObject`). The rarity is each body's own (a
proxy's could be none while its owner's NPC is a boss): a proxy takes its
owner's (`NpcRarity`; progression.md, "A proxy's rarity"), so a boss's
proxy is a boss too. **Tandem before 2026-11-28**: the
boss pinned to its game, scaled, its threat of a guest's puppet a
player's (`Threats.reds`), a guest's fire on its weak spots taken by its
owner (`WeakSpotHit`), its proxy's health and death the owner's.

<!-- prettier-ignore -->
| Fight | Record (type) | Component, weak spots | Phases: what moves them | Scripted attacks, arena, cutscenes | Boss bar | Gaps before (closed here: ✓) |
| --- | --- | --- | --- | --- | --- | --- |
| Royce, The Pickup (q003) | `q003_royce_boss`, `main_boss_royce` (Human, an exo) | `RoyceComponent`; a weak spot (the exo's back) | `Royce.Phase1` at attach; suicide on `BossSuicide` or a lost `Madness`; death: the head explodes on a head hit | the Maelstrom den's arena; his talks before (S: own) | yes | ✓ phase effects on the proxy; ✓ a weak spot the host broke |
| Sasquatch, Pyramid Song area (q114) | `q114_main_boss_sasquatch`, `main_boss_sasquatch` (Human) | `SasquatchComponent`; a weak spot | `Phase1`, `PainInhibitors`, `Healing` at attach; `WeakspotDestruction`: drops her hammer, fights the local V | the Netwatch effect on V (`NetwatcherGeneral`, removed at her defeat) | yes | ✓ her weak spot broken on both; ✓ the V who broke it is the one she turns on |
| Oda, Play It Safe (q112) | `main_boss_oda`, `Cyberninja_Oda` (Human) | `OdaComponent`; a weak spot (his mask) | `Oda.Masked` at attach, its removal the fact `q112_oda_mask_destroyed`; `Oda.Emergency` at 70/55/40/25/10 %; cloak and heal by tags | his blades and cloak (AI events); the fight's end: C (watch a) | yes | ✓ mask, cloak, emergency on the proxy; ✓ the AI events' blade light |
| Adam Smasher, the endings (q113, q116) | `main_boss_adam_smasher`, `q113_boss_smasher`, `q116_boss_smasher` (Human) | `AdamSmasherComponent`; plate, torso, launcher and head weak spots (hit shapes switched per phase) | health 80 % plate off, 50 % phase 2 (arm off, every weak spot broken), 30 % `Invulnerable` emergency, 5 % phase 3; hacks jump phases (`Overload`, `SmasherCustomHack`) | teleports around his target (`SmasherFindTeleportPositionAroundTarget`); the rip finisher (`AdamSmasherRipInteraction`); the tower's cutscenes C | yes, dividers from his record | ✓ hack-driven phases on the proxy; ✓ his teleport in the targeted V's view |
| The Animals' boss, Grand Imperial Mall (q110) | `q110_animals_boss` (Human) | none of its own; a weak spot (her back); a boss takedown (Sasquatch's) | its health | free fight | yes | ✓ the bar on both |
| Placide, the Voodoo Boys' line (q110: a fight if V turns on them) | `name:placide` (not read) | not read | its health | scenes around it (S, own) | if rarity Boss | to read: `boss find name:placide` |
| Woodman, Automatic Love (q105: a fight if V picks one) | `sq026_woodman` (`boss find name:woodman`, 2026-11-29): rarity Normal (b32, `scaling: … rarity 3`) | none | its health | the Clouds' back rooms | no: an ordinary NPC (`IsBoss` is rarity Boss), not shared as a boss, no scenario | none |
| An exo boss of a side job (mq062) | `mq062_boss_darius` (Human, a Royce takedown) | not read | its health | | yes | ✓ the bar on both |
| Cyberpsychos (open world) | `ma_*_cyberpsycho*` and the rest (Human) | none; a Royce takedown for two of them | their health | MaxTac at some (`q305_maxtac`: the bar, MaxTac counts) | yes | ✓ the bar on both |
| The Chimera (q302) | `kind:chimera` (Chimera) | `ChimeraComponent`; heat sinks and plates (blocked while `ChimeraWeakSpotToggle`) | Immortal; health 70 % phase 2 (repair, healing), 40 % gas cloud, 1 % phase 3 (`InvulnerablePhase3`, weak spots broken); quest and AI tags (`ChimeraArenaMode`, `ChimeraForcePhase2/3`, `ChimeraSuicide`); `chimera_defeated` | Metalstorm (a shot at its combat target); `questUseWeapon_ChimeraMetalstorm_NodeType` (the quest's own target); stomps (camera shake on the V near); C at its phases | yes; hidden while `Chimera.HideBossHealthBar` | ✓ phase effects and blocked weak spots on the proxy; ✓ bar on both, hidden on both |
| Cerberus, Somewhat Damaged (q305) | `kind:cerberus` (Cerberus, `Character.Cerberus_NPC_Base`: immortal, `IsInvulnerable`, no health: nothing hurts it, on every game) | `CerberusComponent`, `ScannerControlComponent` | its detection of the player (`CerberusDetectionCombat`); scans and eye flares by AI events | a stealth hunt, no ordinary attack (§13.241): its grab, a finisher that kills (`ForceKill`; q305 is lost), out of reach its scripted kill (`CerberusRangedKillTask`: its target teleported to a killroom); the chase: R (own); it is escaped, never killed | if rarity Boss | ✓ combat on any V's full detection; ✓ its grab of a guest on the guest's game (out, up beside the host); ✓ its scripted kill on the guest's game; ✓ a cloaked guest; ✓ its scans and eye flares; ✓ unhurt on both |
| Kurt Hansen, Firestarter (Kurt's stronghold) | `name:kurt` (not read; `kurt_replacer` is a replacer, not him) | `KurtzBossComponent` | `BossNoTakeDownInfinite`; knife and pistol looks by AI events | the stronghold assault; C in its cutscenes | yes | ✓ the looks the AI events switch |
| Phantom Liberty's exo mini-boss (world encounter) | `we_ep1_01_mini_boss_2nd_phase` (a Royce takedown) | not read | its health | | yes | ✓ the bar on both |
| Phantom Liberty's droid mini-boss (`sts_ep1_12`) | `sts_ep1_12_droid_miniboss` | not read | its health; a quickhack only while its scene is cinematic | | yes | ✓ the bar on both |
| Minotaur mechs (Militech, Dogtown) | Mech, not a boss | `MinotaurMechComponent` | `JamWeapon`, `SystemCollapse` (quickhacks: `NpcStatus` mirrors them) | its death blast | no | none new |
| MaxTac | rarity MaxTac | none | its health | | yes | ✓ the bar on both |

Every fight's quest side (its doors, its arena's walls, its phase
cutscenes, its fail state) is the host's quest, read in game with `quest
trace` (`scripted-moments.md`).

## The co-op design

The references: Destiny and Diablo run one boss on the server and every
client draws it; Elden Ring's co-op gives one host's boss with more health
for each phantom; Borderlands scales a boss's health with the players
present and lets any player draw its fire. Tandem's rule for every part:
the game that runs the boss decides, every other game draws its own copy
of the boss's own machinery from that word.

- **One authority.** A boss is pinned to its game
  (`TandemRegionRules.Pinned`: never handed over); the story's are the
  host's. Every other game shows its proxy.
- **The same phase, attack and telegraph at the same moment.** A proxy's
  own copy of the boss's component still runs (§13.181), so the boss's own
  code switches hit shapes, plates, appearances and blocked weak spots on
  it, if it gets the same input as the owner's: the owner's health
  (`NpcHealth`, its listener crosses the same thresholds) and the owner's
  effects (`BossState`, below). The attacks and their telegraphs are the
  owner's NPC's: its animation states (`npcs.md`, NPC animation), its shots
  (`NpcShot`), its hits on each V (`PlayerHit`). The proxy is one network
  trip behind; a phase effect waits for the proxy's health to reach the
  health it was said at (0.5 s at most), so the proxy's listener crosses
  the phase first, as the owner's did.
- **Either V is its target.** Its threats weigh a guest's puppet as a
  player (`Threats.reds`, `BossThreatCalculation`'s 2.0); what the bosses'
  own scripts give the local V goes to the V concerned (below, "Whom the
  boss's scripts take"). Every boss scenario counts which V the boss fought
  over the fight (`boss targets`).
- **Health scaled, not a sponge.** The scaling of `npcs.md` (×1.6 for two,
  ×2.2 for three) is checked for bosses: their phases are percentages of
  health, so each phase stretches by the same factor; two players of equal
  damage take 1.6 ÷ 2 = 0.8 of the solo fight's damage time, and the
  windows a timer holds (Smasher's emergency, the Chimera's repair, an
  invulnerable phase) do not scale. So a two-player boss lasts a little
  less than alone, never longer: no lighter boss curve is needed. Its
  weak spots are scaled by the same factor (`Scaling.reds` `ScaleSpots`: a
  Multiplier on the stat the `WeakspotHealth` pool's record,
  `BaseStatPools.WeakspotHealth`, names, each spot's share kept, a spot
  spawned late scaled on the next round, on the owner and every proxy;
  shares travel in percent), so a plate takes two players the solo
  fight's time too; a spot whose maximum does not move registers `weak
spot scaling`. The factor follows `enemy_scaling_health`, the host's.
- **Weak spots break on both.** A guest's fire: its proxy's breaks on its
  screen and its share goes to the owner (`WeakSpotHit`); the owner's
  break (its own V's fire, a hack, a phase) reaches every proxy as the
  weak spot's health in `BossState`, the game's own way of breaking one
  (`DestroyWeakspot`, `Kill`). A proxy's weak spots attach after its body
  (Oda's mask 1 s, 2026-12-25): the word waits for them up to 5 s
  (`LateSpots`), then the `boss state` fallback.
- **One boss bar, the game's own, on both games.** Vanilla shows it for a
  boss whose threats hold the local player; each game queues the game's
  own `BossCombatNotifier` on its V for a boss in combat within 100 m of
  it and hostile to a V of the session (its own, or a partner's puppet:
  the party's fight; vanilla drops only a boss friendly to the player),
  whoever it fights, and lets it go when the boss is out of the fight (a
  boss fighting only the partner's V, neutral to the host's, asked no bar
  on the host: boss-late-join 2026-12-06). A boss that dies, or leaves our lists (handed over,
  out of range), ends the bar we asked as vanilla ends it on a boss's
  death (`NPCPuppet.OnIncapacitated`, `OnDetach`: the same notifier with
  `combatEnded` on the local player), on the owner's game and on each
  proxy's, and so does a bar our HUD holds for it that we did not ask
  (vanilla's own, which our V's damage on it asks: the proxy's bar stayed
  up after its death, boss-oda 2026-12-01), or held at its last sample
  alive (vanilla drops a dead boss from its bar before our death notice
  reads it, and a `combatEnded` notifier leaves a live hostile boss on it:
  boss-late-join 2026-12-05). A bar still wanted and hidden is asked again
  every 0.5 s; one the HUD holds for that boss though hidden is unfolded again
  (`TandemReshow`), vanilla's `AddBoss` doing nothing for the boss it already
  shows (the partner had no bar against Smasher and the Animals' boss,
  2026-12-25; run in no game since), of several at once the one it last
  showed (`AnothersBar`). Its dividers are the record's, its health the pool's
  share (which scaling keeps), `Chimera.HideBossHealthBar` (mirrored)
  hides it on both. A boss the game gives no bar (vanilla's `AddBoss` takes
  rarity Boss or MaxTac only) gets none asked (`no boss bar in the game`):
  a barless Cerberus record was asked again every 0.5 s, never shown
  (boss-cerberus 2026-12-01); `kind:K` picks a record of rarity Boss first.
- **A phase cutscene for both.** A phase's scene is the host's quest's:
  a cinematic one (tier 5) is watched through the host's camera (`story.md`,
  "Spectating"; `scripted-moments.md` rows: Oda's end, the tower, the
  Chimera's phases, Kurt's stronghold), a tier 2-4 scene played from the
  guest's own V.
- **Arena doors and locks hold both.** Doors and gates are devices, the
  host's word (`devices.md`); a quest's lock of the area holds every V
  (`revive.md`, "No far respawn out of a locked quest area"; the fast
  travel lock); a quest teleport into the arena takes the guest along
  (`scripted-moments.md`, T).
- **Down in a boss fight.** `revive.md`: a V in a session goes down, not
  dead, and is dropped from the boss's threats while down; the fight is
  lost only when every V is down or out; a partner revives it.
- **Death, loot, credit.** The killer's game gets the kill (on-kill perks,
  XP); loot is one list, the first taker's, quest items everyone's (`loot.md`); a boss's
  defeat and its quest outcome (spare, kill, the finisher) are the host's
  quest's; the boss finisher on a defeated proxy goes to the host
  (`Takedowns.reds`, kind Animate).
- **A guest who joins mid-fight.** The owner's `BossState` is kept for
  late joiners with the NPC's other records; the first word on a proxy
  takes off what its own component put on at its attach and the owner does
  not have (a latecomer's proxy starts in phase 1 whatever the fight's).
  Scenario `boss-late-join`.

## Inside the plugin

- **The behaviour's AI events** (protocol 27: `NpcAnim.aiEvent`,
  `aiSeq`): the events a boss's behaviour sends its own components (Oda's
  `BladesOn`/`BladesOff`/`StealthMode`, Kurt's `KnifeOn`/`KnifeOff` and
  `ScannerOn`/`ScannerOff`, Cerberus's `CerberusScan`, eye flares, a
  scanner's `ScanShort`/`ScanLong`/`ScanDanger`/`StopScanning`; a drone's
  `CombatPose`/`RelaxedPose`, any drone's) are heard on
  the owner (a wrap of each component's `OnAIEvent` queues the name:
  `TandemFight.QueueBossAiEvent` with the component's class), sent with
  the NPC's animation states once however many of its components heard it
  and again each time the behaviour repeats it (`bosses::NewAiEvent`), a
  count with each (`TandemNpcAnims.AiEvent`), and queued as the same
  `AIEvent` on the proxy, whose own components play it: every count in
  order, several in one tick included (the proxy keeps them until it
  plays, the latest 32 while its body is not ready), the last one for a
  latecomer unless it is a pulse: an event the behaviour sent again
  within a second (Cerberus's eye flares and scan stops every ~130 ms,
  research §13.218), where a state's event (Oda's blades, Kurt's knife, a
  scanner's scan) is sent once as it changes; the owner flags it
  (`bosses::PulseBook` in `Combat::QueueBossAiEvent`, protocol 52:
  `NpcAnim` `kNpcAnimAiPulse`) and a proxy's first word plays no pulse
  (`bosses::PlaysAiEvent`): a flare played late is one that never was,
  and the next comes by itself.
- **A scripted kill of a V** (`ScriptedKill`, protocol 27): Cerberus's
  `CerberusRangedKillTask` on a guest's puppet is not run on the puppet
  (its V's stream would put it back) but queued
  (`TandemFight.QueueBossKill`) and sent to that V's game, which sends its
  own V where the task sends its target (the teleportation facility, as the
  task does): what follows there (the drop, the death or the down,
  `revive.md`) is that game's own.
- **Cerberus and a cloaked guest**: `CerberusDetectionOpticalCamo` also
  answers true for a puppet it detects that wears its V's `Cloak`-tagged
  camo record (Stealth.reds puts it on the puppet).
- **`BossState`** (protocol 27, `core/include/tandem/protocol.hpp`): the
  boss's health at the change, the status effects its scripts read
  (sorted, at most 24) and each weak spot's health (percent, at most 32
  since protocol 35, the Chimera having 17,
  255 unread), as the cut multiplayer replicated a `gameWeakspotComponent`
  (§13.174). Its owner's word, once per change (the endpoint drops a
  repeat), kept for late joiners and in the NPC digest, gone with the NPC.
  `TandemFight.SendBossState`, `BossEffects`, `BossSpots` (event kind 16).
- **`scripts/tandem/Bosses.reds`** (`TandemBosses`, ticked by
  `TandemNpcs`): the bosses our game runs and shows, found once a second;
  the owner reads each boss's effects every tick (`Mirrors`: all but what
  `NpcStatus` and the hits carry: quickhacks, a breach's daemons, upload
  interrupts, damage ticks, a death) and its weak spots, and says them on
  change; a proxy wears them as above; both ask the bar; the owner counts
  whom each boss fights.
- **The rules are core's** (`core/include/tandem/bosses.hpp`, doctests in
  `tests/bosses_test.cpp`; `TandemBossRules`, `BossNatives.reds`
  `boss_natives.cpp`): the kind (type first, then rarity), `Mirrors`, when
  the owner says (`SayState`: on change, every 2 s), when a proxy wears
  (`WearReady`: within 0.015 of the word's health, or 0.5 s on), each weak
  spot (`SpotFor`: broken, lowered past half a point, kept), the bar
  (`BarWanted`: fighting within 100 m, hostile to a V, not hidden; `BarFor`: ask
  it, keep it or end it, also for a boss dead or gone; kept, it is asked
  again when the game took it down, `KeepBar`: vanilla's bar goes when the
  boss leaves our V's threats, a boss fighting the other V, 2026-11-29),
  our V hurt
  near the nearest fight (`Hurt`, `NearestFighting`: within 60 m), whom it
  fought most (`MainTarget`), the weak spot's credit (`SpotCredit`: 10 s),
  the phase (`PhaseOf`), the paired grab's 3 m, Smasher's 30° view,
  Cerberus's 99.9 detection and a cloak seen at 1. The script reads the
  game into values and acts on the answers.
- **Whom the boss's scripts take** (§13.181, "What reads the local
  player"):

<!-- prettier-ignore -->
| Script | Vanilla takes | Here |
| --- | --- | --- |
| `BossStealthComponent`, a quickhack | combat with the local V | the hacker's puppet joins its threats (`TandemBosses.Reacted`) |
| `SasquatchComponent`, `WeakspotDestruction` | combat with the local V | the V whose fire last took a share of its weak spots, within 10 s |
| `CerberusDetectionCombat` | the local V's detection | any V fully detected (a wrap: every puppet's detection, read only) |
| `SmasherFindTeleportPositionAroundTarget.IsInPlayersFOV` | the active camera | the targeted puppet's view (a wrap) |
| `CerberusDetectionOpticalCamo` | the local V's cloak | any V detected and cloaked (a wrap) |
| `CerberusRangedKillTask` | its combat target teleported | a puppet's on its V's own game (`ScriptedKill`) |
| footsteps, stomp shake, scan's full-screen effect | the local V | right on every game: each copy's component shakes its own V |
| Metalstorm, the boss's AI attacks | its combat target | either V (`Threats.reds`) |

- **Degradation** `boss state` (fallback, per boss): a proxy whose weak
  spots are not its owner's count, or an owner's effect record our game
  lacks: it shows its own for what differs; an owner's boss wearing more
  than a `BossState` carries (24 effects, 32 weak spots): its proxies miss
  the rest.
- **Tests**: `tests/bosses_test.cpp` (the rules), `tests/protocol_test.cpp`, `tests/referee_test.cpp` (the
  referee's rules for `BossState`: an NPC shown, values in range, never
  ours back), `tests/endpoint_test.cpp` (once per change, the late joiner,
  gone with the NPC). Commands (`tools/game.sh cmd`): `boss catalogue`,
  `boss find kind:K|name:S`, `boss spawn RECORD|kind:K|name:S [puppets]` (`puppets`: hostile
  to the puppets only, for `BOSS_LATE`), `boss
kill` (followed 0.5 s on: a boss its phase scripts stood up again, Chimera
  from Phase1 to Phase2 at 70 %, is killed again without its phase effects,
  up to 3 times), `boss health P`, `boss effect RECORD`, `boss spot N`, `boss ai
NAME`, `boss scripted-kill`, `boss camo`, `boss cloak` (the camo a plain Optical Camo cyberware starts, read from
  `Items.AdvancedOpticalCamoCommon`'s action: `OpticalCamoPlayerBuffCommon`,
  research §13.433; not `OpticalCamoCoolPerkShort`, the slide perk's, which
  a standing V loses at once), `boss report`; queries `boss bar|effects|spots|target|targets|phase|hits|health|state`.

## Scenarios

`tools/scenario.sh`'s `boss_fight RECORD NAME` (two games, `TANDEM_PARTNER`,
`two-instances.md`): our game hosts and spawns the boss hostile 15 m
ahead, the partner 3 m from it (`BOSS_NEAR`: 12 m from the Chimera,
whose body threw a V sent 3 m from its middle 13 m off), our V 30 m back, god mode on ours, `god immortal` on the partner's (its hits taken, never down: under `god on` none reaches `DealDamages`); checks
the proxy on the partner, the same phase on both, the game's boss bar on
both HUDs, the boss targeting the partner and its hits reaching the
partner's V, the partner's hits struck on the host's boss, a weak spot the
host breaks broken on the partner's proxy, the death on both, each game
ending the bar it asked (`let go (died)`) and both bars gone, with screenshot pairs (`NAME-bar`, `NAME-fight`, `NAME-dead`, ours
and `-partner`). Each scenario spawns the record its quest's fight uses
(`q110_animals_boss`, `q003_royce_boss`, `q113_boss_smasher`,
`Cyberninja_Oda`): the `main_boss_*` bases have no name in TweakDB, and
the boss bar, which shows the record's `fullDisplayName`, fell back to the
entity's own name ("NC RESIDENT"; boss-sasquatch 2026-12-22). A record
that misbehaves out of its quest goes back to its base, saying so.
`BOSS_RECORD` overrides each scenario's record;
`BOSS_AI_EVENT` (Oda, Kurt, Cerberus) checks an AI event heard by the
partner's proxy, `BOSS_CAMO` (Cerberus) a cloaked partner seen cloaked,
`BOSS_SCRIPTED_KILL` (Cerberus) its scripted kill done to the partner's V
on its own game (the partner's V settled in the killroom before it is sent
back, and the teleport holds the return spot while the street streams in:
either way it fell under the street and the game put it back in the
killroom or where it had stood). Cerberus is not fought (§13.241): `BOSS_GRAB` replaces
the ordinary hits with its grab, whose blow lands on the partner's game
and puts that V out and up (read from the fight's start: it grabs in the
first seconds), before the AI event and the cloak; `BOSS_CAMO` also waits
for the cloaked puppet seen (`a cloaked V seen true`): vanilla's
`CerberusDetectionOpticalCamo` counts a cloaked V seen only while a
detection begun before the cloak lasts (camo hides V, the puppet too, and
Cerberus's scan reveals nothing; the puppet keeps its visible object under
a plain camo, as V does, so that detection lasts: `combat::PuppetSeen`), so after a grab the partner goes back
`BOSS_CAMO_NEAR` m (6) from the boss (`boss at`) and is detected first; `BOSS_INVULNERABLE`
expects the partner's hits to leave its health unchanged on both games.
Its death is the scenario's cleanup: q305 is escaped, never won. In this
order:

1. `boss-catalogue` (one game): the game's boss records, and those of the
   Chimera, Cerberus, Kurt, Woodman and Placide; fills the rows above.
2. `boss-smasher`, then `boss-late-join` (the partner joins at 45 %).
3. `boss-oda`, `boss-royce`, `boss-sasquatch`.
4. `boss-animals`, `boss-cyberpsycho`, `boss-darius`, `boss-smasher-tower`.
5. `boss-chimera`, `boss-cerberus`, `boss-pl-miniboss`, `boss-pl-droid`,
   `boss-kurt`.
6. `boss-placide`.
7. `npcs-weakspot` (our V's bullets at a proxy's weak spot, from 3 m on its side).

## Known limits

1. **A boss's grab of another game's V.** The grab is a finisher pair
   in the game's data (`melee.es`' `gameEffectExecutor_Finisher`, a
   `gameRegular1v1FinisherScenario`: the boss's workspot, V's, one sync
   slot; research §13.412), not a script's (`PlayInDevice`,
   `PlayNpcInWorkspot(npc, master = V, reference, npcWorkspot, syncName,
duration)`, `final.reds (2.50):208539`, `:64190`, and
   `SendDynamicSyncBindSignal` start only V's own pairs; a behaviour
   tree's `AIUseWorkspotCommand` is data). V's half of all six (the
   animals' boss and Sasquatch, Cerberus front and back, Kurt's three) is
   authored for the first-person skeletons only, the base rigs listed
   empty: no puppet can play it. **V's half is shown by the pose stream**:
   the victim's game says its V is in a pair (`kActivityPaired`,
   `activity::Paired`) and every other game shows that V's body in the
   pair, posed by its stream (`fpp-poses.md`, "A pair with an NPC";
   scenario `fpp-pose-grab`). **The boss's half plays on the
   owner too** (protocol 56; `owner_grab = on`, the default; research
   §13.413, scenario `boss-grab-owner`, passed 2026-12-22): each puppet carries a
   copy of V's own hit capsule (V's `HitPhysicalQueryMesh`, preset
   `Player Hitbox`: `Body.reds` `GiveCapsule`), off but while a boss of
   the owner's grabs at it (`Grabs.reds`). The owner's sweep decides
   (`combat::OwnersGrab`): within 3 s it finds the capsule or misses as at
   the owner's V. Found, it is the boss in its finisher pair
   (`WorkspotStatus.SyncAnimation`, `TandemGrabs.Paired`): the finisher
   executor queues the pair and no hit of the grab's effect reaches the
   damage pipeline (`boss-grab-owner`, 2026-12-21: the clone was found,
   the boss paired 0.1 s after the capsule went on, and the grab was judged
   missed for want of that hit); the engine's finisher plays an NPC target as one, so the
   boss plays its half against the puppet, which shows V's body by the
   stream. A grab that landed is handed to that V's game
   (`kShotAtMelee | kShotAtLanded`), whose proxy makes it at its V: only a
   finisher on V's own game plays V's half; one its proxy misses there is
   registered (`boss grab missed`). A missed grab is made on no game: one
   grab, the boss's owner's. A proxy makes only the grabs handed to it: its own
   behaviour tree's grab at its V is refused before it starts
   (`combat::RefusesProxyGrab`, `threats: proxy N's own … refused`;
   boss-cerberus 2026-12-21 10:02: the partner's proxy grabbed its V
   before the owner's boss, its puppet not there yet, started one; every
   Cerberus grab starts in AttackWithWeapon, research §13.427). **The owner decides the pair's blows**: the
   ticks of the grab's effect on the puppet are sent to V's game as hits
   (`TandemGrabs.PairHit`, once `TandemGrabs.OwnsHit`, which kept them;
   `combat::OwnersPairHit`, damage over time included), and V's game drops its proxy's own blows of a grab its owner
   decided, keeping the grab itself (`combat::KeepsPairBlow`;
   `boss-grab-owner` 2026-12-21: the owner kept both blows, none came on
   V's game). The owner's blows land on V's game while the pair holds its
   V, never more than its health left (`combat::PairBlow`,
   `TandemCombat.CapPairBlow`: Cerberus's last blow came as 261538 points,
   `boss-grab-owner` 2026-12-21), so V's end in the pair is its game's
   death, down or out by the revive rules (the pair's own `ForceKill`
   makes it out); while the owner's NPC is still in its pair with the
   puppet and the pair does not hold V there (the grab missed it, or V
   left the pair), none lands. V's game takes its V out of the pair's workspot
   (`StopInDevice`, `combat::LeavesPair`) once the owner's NPC is out of
   its workspot (its `NpcAnim`, after 1 s), past 20 s, or once its V is no
   longer up (Cerberus's ForceKill: the V lay out in the pair's workspot
   and never got up, `boss-cerberus` 2026-12-21); `grabs: … let our V
go` says how. Its twin on the owner (`combat::OwnersPairEnd`,
   `TandemGrabs.EndPairs`) takes the boss out of its half
   (`StopNpcInWorkspot`), and the puppet out of its own first, once that V's
   game is done with it: its V down
   or out (`RemoteLife`), out of its half after it was in it (its
   activity, after 1 s), its half never begun (4 s), or past 20 s; `grabs:
our npc's pair with player N's puppet is over …` says how. Left there,
   Cerberus stood 28-37 s in its finisher after the partner's V was out,
   its senses off and every V's detection at 0, so the partner put back
   by it was never seen (`boss-cerberus` 2026-12-21 13:31). A partner up
   elsewhere after it gets a new body there (`TandemPuppet.wasPaired`,
   `SnapPuppet`): teleported, the old one was taken by a controller of the
   game's and stood frozen for 10 s, twice of twice (2026-12-27; what starts
   it is not known; not yet run in game). The
   victim's proxy plays the pair with its V (`NpcAnim.workspot` replays the
   owner's workspots, not this one, which the proxy starts itself; a proxy
   in a pair of its game's own is never entered in the owner's half alone).
   Without the capsule deciding (`owner_grab = off`, a puppet built
   without it, three misses in a row: `combat::OwnerDecidesGrab`, state
   `boss grab handed`) the grab is handed at once as before, and the owner
   sees the V pounded beside its boss, not under it. To show in game: the
   clone's filter found by the sweep, what the puppet's rig does with V's
   half (none authored for it), the owner's boss and the victim's proxy
   near enough for the proxy's sweep. The owner registers a boss in a
   workspot with a puppet within 3 m that no grab of its own holds
   (`boss state` fallback), for the in-game runs to name the record. In game (§13.206) the owner's boss
   (Sasquatch, the animals' boss, Cerberus) starts its grab at the puppet
   every 1 to 1.4 s and nothing of it reaches the puppet, while the
   victim's game plays the pair with its own V and the proxy: that game
   deals the pair's blows to its V (`TandemCombat.PairedBlow`). The
   grab marks its victim (`BaseStatusEffect.NetwatcherGeneral`) and the
   Sasquatch archetype grabs again while its target lacks it (§13.208):
   the V's mark is worn by its puppet (`combat::WornForReal`), so the boss
   goes on to its other attacks once its V was grabbed. Cerberus turned and
   ran to the local V and swept its grab along its facing, past the puppet
   (§13.209): `tweaks/tandem/threats.tweak` turns and runs it to its combat
   target. Its grab is a finisher pair whose victim half only V's
   first-person body has: on the owner its grabs at the puppet missed
   (boss-cerberus 2026-12-05 16:32), while the victim's proxy played the
   pair with its V; that game keeps the pair's hits while its V is held
   (`combat::InPairedGrab`) and leaves the proxy in it
   (`npcs::PairedWithOurV`, `npcs::Stray`). Why nothing reached the
   puppet: these grabs (`melee.es` tags `grab`, `cerberus_grab_*`,
   `kurt_takedown_*`) sweep the Player collision layer alone, which a
   game's own V is on and a puppet only by its capsule (§13.235). The
   owner hands each one it starts at a puppet to that V's game, once
   landed or at once (`combat::OnlyTargetsGameLands`; `NpcShotAt` with
   `kShotAtMelee`, `Shots.reds` `HandAttacks`), whose proxy makes it
   with the AI's own sub action (`Grab`): the hit, its mark and the pair
   are that game's, as vanilla's at its V. The owner's probes (`threats: npc N's
attack … starts at puppet`, `… action fails on its condition`) say what
   its AI tries. Out of reach, it walks around its combat
   target (`FindNavmeshPointAroundThePlayer`, a wrap in `Bosses.reds`).
2. **A quest's own target**: quest nodes that aim an attack at "the
   player" (`questUseWeapon_ChimeraMetalstorm_NodeType`) aim at the host's
   V, the quest's player; both games see it, and its blasts hurt a guest
   standing in them (`PlayerHit`). The node names no target (2.51 RTTI:
   size 96, no property of its own beyond `questUseWeapon_NodeType`'s
   `usageType`, `objectRef`, `overrideShootEffect`, `weaponSlotName`,
   `attackTDBID`; unlike `questUseWeapon_MissileRainGrid_NodeType`'s
   `targetRefs`): the item manager's native code picks the player, with no
   script between to redirect it.
3. **Facts a proxy's component writes** (Oda's `q112_*`) land on the
   guest's game too; its own story is frozen in the host's (`story.md`), so
   they move nothing there. A proxy's weak spot writes none, nor fires its
   blast (`TandemDisarmOnProxy`, `Combat.reds`): the owner's real one does.
4. **`boss hits`** counts our V's health drops near a fighting boss, not
   the boss's attacks one by one; `boss targets` is the owner's top threat,
   sampled twice a second.
5. **Weak spots scaled** (above) on the stat of `BaseStatPools.WeakspotHealth`,
   read from the game at run time; not run in game (`enemy-scaling` does not
   break a spot): `weak spot scaling` says a spot it could not scale.
6. **AI events of other components**: the five boss components' and a
   drone's poses (`DroneComponent`'s `CombatPose`, `RelaxedPose`, its pose
   animation feature; final.reds 2.51:290603) go to the proxies of any NPC
   we own, boss or not (not run in game: no drone record is checked for a
   scenario yet). The only other vanilla handler,
   `ReactionManagerComponent`'s (a reprimand, a pending reaction), is the
   owner's: not forwarded, on purpose.

## In-game checklist

- [ ] `boss-catalogue`: the records of the rows marked "not read".
- [ ] Each `boss-*` scenario passes on two instances; its screenshots
      show the same plates, phase and bar on both.
- [ ] A defeated boss (`BaseStatusEffect.Defeated`, mirrored): the guest
      gets the boss finisher on its proxy and the host's quest takes it.
- [ ] The Chimera's and Smasher's phase changes look the same moment on
      both screens (one network trip).
- [ ] A real fight through the quests (q003, q112, q113/q116, q302,
      q305): `quest trace` on the host, the guest's view of each phase
      cutscene.
