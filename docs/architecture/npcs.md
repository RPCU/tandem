# NPCs

## Authority: enemy level

**Enemy level** (decided 2026-11-18): enemies the host spawns and runs are
scaled to the **mean of the character levels of the players in the
session**, not to the host's level. Each game reports its V's level to the
host when it changes (a field of a reliable message, alongside the look);
the host applies the mean where the game scales an NPC to the player's
level, and recomputes it when someone joins, leaves or levels up. In the
game an NPC's level is its `PowerLevel` stat (`gamedataStatType.PowerLevel`,
set from its record's `PowerLevelMod`; scripts compare it with the
target's, e.g. `GetPowerLevelDiff`): the likely lever is a stat modifier on
each NPC the host runs, moving its `PowerLevel` to the mean. To confirm in
game (whether health, damage and loot follow the stat). Built 2026-11-19:
`progression.md` ("Levels").

## Enemy scaling

**Enemies are tougher for each extra player near them** (asked
2026-11-19: "add multiplier to enemies stats based on how many players
joined"). Built and tested without the game (`core/include/tandem/scaling.hpp`,
`scripts/tandem/Scaling.reds`); **not yet run in game**. The engine facts:
`research/engine/combat.md` §13.50.

| Players near the NPC | Health | Poise, stagger and knockdown thresholds | Armour |
| -------------------- | ------ | --------------------------------------- | ------ |
| 1                    | ×1     | ×1                                      | ×1     |
| 2                    | ×1.6   | ×1.25                                   | ×1.1   |
| 3                    | ×2.2   | ×1.5                                    | ×1.2   |
| 4                    | ×2.8   | ×1.75                                   | ×1.2   |

Health ×(1 + h·(n−1)) with h = 0.6 (`enemy_scaling_health`), poise and the
hit reaction thresholds ×(1 + 0.25·(n−1)), armour +10 % per extra player
up to +20 % (`scaling::For`; the constants are in
`core/include/tandem/scaling.hpp`). Less than ×n health on purpose:
players share targets and revive each other, and a fight with three should
last about as long as one alone, not three times longer. Armour is capped
low because it divides every hit on top of the health. **The damage an
NPC deals does not follow the players' number**: it is a rule of its own,
×1 by default (`combat.md`, "Enemy damage").

**Where it applies.** On the game that runs the NPC (the host, or the
NPC's owner under regions, `regions.md`), to hostile NPCs only: an NPC in
combat or hostile to any V, once seen so (sticky until it goes).
Civilians, vendors, companions and allies are never scaled. Bosses
(`NPCRarity` Boss: `ScriptedPuppet.IsBoss`), MaxTac, elites, officers and
named enemies follow the same rule (decided: one rule, no exceptions);
bosses and quest NPCs are pinned to their game (`TandemRegionRules.Pinned`),
and the boss health bar shows the pool's share, which the scaling keeps.
It is a runtime stat modifier on each NPC, the way the game's own
difficulty, level and rarity scaling put theirs: one `Multiplier` modifier
per stat (`Health`, `Poise`, `Armor`, `StaggerDamageThreshold`,
`StaggerDamageThresholdInCover`, `KnockdownDamageThreshold`,
`KnockdownDamageThresholdInCover`), which multiplies the stat's final value
after every additive term, so the difficulty's and the level's count once
and ours once on top. Never a record edit. A plain `AddModifier`: never
saved; taken off when the NPC is no longer shared and when the session
ends. The thresholds are percentages of the total health the NPC's
`HitReactionComponent` read when it was attached, so their modifier is
×poise × unscaled health ÷ that total (`scaling::ThresholdFactor`): in
points, one hit must take a quarter more per extra player to stagger it,
whatever that component read.

**Who counts** (`scaling::Counter`, run on the owner for each NPC on its
own turn of the share rounds, one in `npcs::kScaleRounds` (5: about twice
a second), and at once for one new to us or a new body, one that has just
detected a V or gone into combat with one, or one hit since (`npcs::ScaleDue`;
before 2026-12-23 every NPC on one round twice a second, a spike of 35 to
109 ms with 125 shared, pair-crowd-crossings), `TandemProgress.ScaleCount`). A V counts for an NPC from within 100 m of it,
and stops beyond 130 m; or while it fights it (in combat with it, its top
hostile threat, or it hit the NPC in the last 5 s), from anywhere, and for
5 s after. 100 m: past the range most fights are fought at, inside the
150 m at which players are linked (a counted V always sees the NPC as a
proxy) and beyond the 90 m to which an owner keeps sharing it; 130 m: the
hysteresis, still inside the link, so a V at the edge does not make the
count flicker; the engagement rule keeps a sniper beyond it counted while it
shoots. Only players of the session count (a player that left or vanished
stops counting at once); the owner's V is always one. Positions are each V's
here (ours, the puppets).

**When the count changes** mid-fight, the stats follow at the next pass
(within half a second) and the NPC keeps its share of health and poise: no
instant heal, no drop (`scaling::KeepFraction`; the plugin reads and sets
the pools in percent). An NPC that dies keeps nothing (its count, its word).

**The other games.** The owner says the count (`NpcScale`, to everyone who
sees the NPC, kept for late joiners until it goes, in the NPC digest when
it is more than one). Every proxy of it carries the same modifiers: a
guest's hit is computed against the proxy's armour (the attacker's game
runs the target's armour, `combat.md`), and its last blow (logged, never
acted on: "A guest's last blow", below) against the proxy's health. The
health bar would be right without it (`NpcHealth` and
`NpcPoise` carry fractions; a strike carries points, which the owner takes
from its own scaled pool).

**The host's rule.** `tandem.ini` `enemy_scaling = on|off` (on by default)
and `enemy_scaling_health = 0.6` (0 to 2.5; the settings page's Enemy health, `coop-menu.md`), the host's
for the whole session: `Rules` carries them (`kRuleEnemyScaling`,
`enemyHealth` in whole percent; added before `Rules` was released, so no
protocol bump), kept for late joiners and in the world digest. The settings
page has both as a host setting (Enemy health, x1.0 when off), changed at once (the
host sends `Rules` again; every owner puts the modifiers on or off within a
second); a guest's page shows the host's.
A notice says it once a session, at the first NPC made tougher
(`TandemScaling.Tells`): never a boss nor under a boss's bar, the game's
side notification lies over V's health; bosses alone: only the page tells.

**Hand-overs** (`regions.md`): the modifiers stay on the body. The count the
old owner said stays the NPC's word until the new owner counts; the new
owner puts its own count on from the share of health that came with the
NPC (`Restore`), which the modifiers' change keeps.

**Not scaled: XP, loot and rewards.** Each player already gets their own
(`progression.md`): loot is rolled per player, kill XP is the killer's,
quest rewards each V's. Skill XP for damage is a share of the NPC's health
pool, so a scaled NPC pays the same total as alone, split by who did the
damage: in a group each V earns less per enemy than alone. **The user may
want to revisit this** (e.g. an XP bonus per extra player near).

Tests and tools: `tests/scaling_test.cpp` (the formula, the rule, the share
kept, the thresholds, who counts and the hysteresis, the digest),
`tests/endpoint_test.cpp` and `tests/regions_endpoint_test.cpp` (`Rules`
carried to late joiners; `NpcScale` from an owner to everyone, said once,
kept, gone, early before its spawn, the heir's word after a hand-over),
`tests/protocol_test.cpp`; `tandem-peer --near-npc` (stand 4 m from a host
NPC), `host --enemy-scaling on|off --enemy-scaling-health F`; scenario
`enemy-scaling`; `tools/game.sh cmd npc scale` (the rule, each NPC's count,
health, poise, armour and thresholds).

To check in game: that the `Poise` stat is the poise pool's maximum (`npc
scale` shows both); the boss bar and the NPC health bar after a count
change; that the hit reaction component's total health is the unscaled one
(`npc scale` shows it); how a 3-player fight feels with the defaults.

Decided by the user 2026-11-19: the numbers as built (above; damage, XP
and loot unscaled); one rule for bosses (a lighter boss curve is the alternative if
bosses become sponges; checked 2026-11-28, `bosses.md`, "Health scaled,
not a sponge": not needed); the count radius 100/130 m (moved to
`enemy_scaling` keys only if a quest's arena is larger); XP revisited after
the first group session.

## Inside the plugin

**Where the rules live:** what `Npcs.reds` decides about the NPCs it runs
and the proxies it shows (our crowd under a cover, which NPC is announced
or held back, what is said again, a hand-over's refusals and what goes
with it, a proxy's spawn and seat gates, the consistency checks' timers)
is `tandem/npcs.hpp` (`core/src/npcs.cpp`, `tests/npcs_test.cpp`), asked
through `TandemNpcRules` (`plugin/src/npc_natives.cpp`,
`scripts/tandem/NpcNatives.reds`); the script reads the game and acts.

- **NPCs** (`scripts/tandem/Npcs.reds`, milestone 5): once the world
  plays, the host lists the NPCs within 60 m of its V ten times a second
  (`GetNPCsAroundObject`, skipping our own puppets, copies and the dead;
  with the NPCs that came into its world that the targeting system does
  not list, looked at once a second: `RefreshUnlisted`, from
  `TandemAttitudes.TakeAttached`, one it runs within 60 m or a candidate
  within 12 m of any V, and up to 8 more within 60 m of
  either (`npcs::kUnlistedFar`: a test body 15.9 m off, 2 m from one the
  list had, was never listed nor looked at, pair-device-distract
  2026-12-21), `npcs::Unlisted`, crowd as any other (two passers-by of a
  community entry 18 m from the Vs, never listed on either game, were each
  game's own and unshared for the whole run, pair-crowd-same 2026-12-23;
  the budget keeps the puppet slots); Misty at her counter was never
  shared, and a guest held its own back, 2026-12-05; all within 60 m took
  every puppet slot, pair-glass 2026-12-06; a MaxTac trooper 4 m from the
  partner's V and 31 m from the host's was never listed, its blows on the
  partner from no proxy, pair-arms 2026-12-06; one held between refreshes,
  or a seated rider, once detached is the body its id has now, `Live`: the
  street spawned npc 260 again under its id and both bodies were sampled
  as one, its phone flickering, optics-46 2026-12-23; one of ours the
  list drops between two refreshes is kept by `Sweep` the same way until
  the next refresh holds it, never dropped and announced again under a new
  number: Sasquatch killed by the test, unlisted 0.5 s at its phase's floor,
  was npc 323 then 331, a second copy on the partner's game and its weak
  spot scaled on the dying body, boss-220905 2026-12-23), announces each new one (`NpcSpawn`: a session id, record, appearance,
  transform), sends where all of them are (`NpcStates`) and which left
  (`NpcGone`). Its game changing one's look (Adam Smasher's stage, a look
  its behaviour sets) announces it again with the new look (`SayLook`):
  the endpoints keep it for later joiners and links, and a proxy shown
  already changes to it (`Relook`). **The same clothes**: many looks are a
  family's first, and each game rolls one of the family as it builds the
  body, still answering the first's name (research `appearance.md` §13.530):
  the spawn says which was drawn (`NpcSpawn.variant`, read by
  `engine/variants.*` as the body is built), and the copy's body, a new one
  of it too, is built in that one (`TandemNative.WantVariant`, before it
  exists: no change in view). A number given again to
  another thing asks for nothing (`variants::Book::Wanted`). A name that look lacks here, or none, is the
  engine's own roll. After a change of look (`SayLook`) none is said, and a
  corpse kept for a late joiner says none. The same record in another look is
  the same NPC (the referee's `ids.reused`). A guest spawns a proxy of each with the dynamic entity
  system, switches its brain off at once (`TandemProxies.Pacify`), and two
  seconds later, once its rig has loaded, hands it to tandem's movement
  controller as puppet `0x10000 + id`, drawn like a remote player.
  Brain off is the AI component, senses, bump and the target tracker
  (cleared and off, as vanilla quiets an aggressive crowd NPC): the
  behaviour tree runs on without the AI component, and a threat learnt
  again took it into combat, whose moves take the body from our
  controller. The move component holds one controller: whenever the
  engine's idle one has the body again (the idle hook asks, as for a
  player's puppet), ours goes back on (`npcs::ControllerBack`, every
  0.5 s at most; research §13.211). And while ours has a standing,
  unmounted proxy outside a workspot that nothing holds, seats or carries,
  the plugin's `AttachController` hook refuses the game's controllers of
  no priority for it (`npcs::KeepsController`, `TandemNpcs.HoldBody`): its behaviour's
  combat moves had walked a knife fighter's copy 7 m off, so a guest's
  block met a swing from elsewhere (§13.219). A remote V's puppet is kept
  the same way (`puppets::KeepsBody`, `TandemPuppetDriving.KeepBody`): the
  host's copy of a guest's V, its controller taken at a knife's first
  blow, was pushed 7 m off its V, the NPC and its proxy with it (§13.225).
  Verified 2026-11-18 with the game as a guest of a replayed recording: 10
  proxies, 0.00–0.03 m from their tracks, walking when the host's NPC
  walks. A guest's own NPCs are never the world's: in a session its
  crowd density is 0 (`CommunitySystem.ChangeDensityModifier`) and what
  still spawns within 60 m (encounters, communities) has its brain off and
  is hidden for good (`TandemWheels.HideForGood`: on the game thread, a
  crowd passer-by by its own manager, `vehicles.md` §13.194); one a scene
  holds that is no crowd and no stall's vendor (`npcs::Lendable`: an NPC
  in a conversation of our V's own, its talk choice on that body; a side
  character's conversation starts for a frozen guest's V only apart from
  the host and when it is no quest's: `story::RunsFrozen`,
  `conversations::KindOf`, `story.md`) is
  kept in the world unseen instead (`TandemVisibility.Absent`), and lent to our V within 6 m (`npcs::Lend`, `LendNear`:
  moved to where the proxy of the same record within 3 m stands unless in
  a workspot, shown, brain on, that proxy out of the way (`Absent`),
  its lines under that proxy's NPC), given back beyond 10 m unless a scene
  holds our V (scene-replay.md §14); one within 6 m already is lent at once,
  its brain, reactions and body untouched (`Suppress`: held back first, the
  talk choice on Misty went, research §13.240). A vendor is lent only out of
  a talk under way (`NoteTalkVendor`: a scene holds our V within 6 m of it as
  it is to be held back, a join beside Viktor), for that talk alone
  (`TalkVendorVerdict`: back as no scene holds our V, or its owner's is
  dead; its owner's V in a talk with it too: once that one is over): held
  back at once, its choices never came and, no trade prompt
  showing beside a scene, its shop was out of reach (vendor-guest,
  2026-12-25). When the session ends the
  proxies are deleted and the density reset. Verified 2026-11-18: 9–12 own
  NPCs hidden, 9–13 proxies shown, all proxies gone when the host left.
  **Per-player regions replace the host-only half of this**
  (`regions.md`): every game runs and announces the NPCs around its own V,
  shows the NPCs of the players linked with it as proxies, keeps its crowd
  on unless its V is deep in a higher-ranked linked player's region, and
  hides only new spawns in that overlap. Built and tested without the
  game; the verified runs above are of the host-only build.
  Open: police (`PreventionSpawnSystem`), quest NPCs the guest needs to
  talk to (milestone 6). Hit reactions and ragdolls from other players'
  hits: built, untested in game (`presence.md`, `combat.md`).
- **The same people on both screens** (`tools/npc-compare.py A.log B.log`,
  `npc list` on both games at once: each NPC we run, each proxy with or
  without a body, what a linked game shares that we show no proxy of, and
  our own unshared ones with why, whether they are drawn and their
  entity, those the targeting query lacks among them; `--persist S` fails
  on an NPC one-sided in lists S seconds apart, `tools/street-compare.py`
  the same for cars: `pair-crowd-same`; lists with the Vs over 150 m
  apart, not linked, are not compared, `--link`: a night variant counted
  its first 8 lists, the Vs 227 m apart, as 11 people one-sided, then 191
  of 191 on both, 2026-12-23). Two
  instances at a Kabuki crossing, 2026-11-23: with the 60 m share, 14 to
  25 of 34 to 45 NPCs within 100 m of either V were on one screen only
  (each game's own crowd 60 to 100 m out, and the drivers below); with
  `regions::kShare` 100 m, on foot 84 of 85 and 88 of 98 (the 10: the 64
  of one message, now the nearest first); the drivers and passengers of the
  others' cars were the rest (42 of 52) until the slide guard let them be
  seated again: 57 of 57, 46 of 46, 49 of 49 without the player's mods and
  53 of 53, 59 of 59, 61 of 61 with them, on foot in traffic. At the
  Kabuki market (2026-11-23, both Vs 3 m apart): with 64 shared at most,
  67 to 73 of 93 to 104 (318 of 434 over 8 lists; the rest the host's own,
  past the cap); with 160 in several messages (`netcode.md`, NPC motion),
  119 to 121 of 120 to 121 (504 of 506), for 2.7 to 3.4 ms of script tick
  in `npcs` (1.7 before) and 13 to 27 ticks a second on the guest instance
  (22 to 29 before; two games on one machine, capped at 30).
- **The budget** (`npcs::Shares`, `Npcs.reds` `Budget`): a proxy's body
  holds one of the receiver's 128 puppet slots (`npcs::kPuppetSlots`,
  `Runtime::kMaxPuppets`), the other Vs' puppets among them, so an owner
  shares at most `npcs::kMaxShared` (125) at once: the kept ones
  (`KeepsShared`: a quest NPC, a police unit, one in a fight, a proxy
  taken over; a candidate such as these comes in whatever the budget),
  then the nearest to any V (ours or the nearest other's, whichever is
  nearer: riders 70 m from the host's V and 10 m from the partner's had
  ranked with the street 70 m from its own, pair-partner-riders
  2026-12-06), one already shared counted `kStickMetres` (10 m)
  nearer. Past it a candidate waits and one shared leaves the shared world
  (`NpcGone` 0), on its owner's screen only, said when the counts change
  (`npcs: the budget of 125 …`). Sharing up to 160 at the Kabuki market
  took every slot of a guest: its last proxies stood without our
  controller (`no room`, proof-seated 2026-12-06). A receiver with no
  free slot (owners of a session of more than two, together past it) takes
  the farthest idle proxy's (`npcs::SlotFrom`: not seated, in a workspot
  or standing), which waits for one in turn; a newcomer farther than every
  idle one waits (`SlotFor`, `FreeSlot`, asked again each second); only
  with none idle does `RegisterPuppet` say `no room`. A session's stop
  frees every proxy's slot (`Runtime::ForgetNpcPuppets`: a world that goes
  away freed none).
- **An id on another body** (`npcs::Reborn`, `Npcs.reds` `DropReborn`):
  the engine gives an entity id to another body, so one we run whose
  body's record changed, or that moved more than `npcs::kRebornJump`
  (200 m) in a round with no placed id, pin or body of ours to fix it,
  leaves the shared world (`NpcGone` 0) and is a candidate again. After
  the partner's teleport back from 510 m off, two crowd NPCs at the Kabuki
  market wore the ids of two it had announced at the far end (other
  records and looks); the host's copies, asked 500 m off (`npcs::SpawnFor`
  Far), never came and its checks spawned them as a fallback
  (pair-crowd-crossings, 2026-12-06).
- **Far ones** (`npcs::SpawnFor` Far, `npcs::MissingFor`, `Npcs.reds`
  `PutOff`, `Check`): a shared NPC beyond `npcs::kSpawnRange` (250 m) of
  our V gets no proxy: its spawn is put off and the checks leave it
  unshown however long; within range, it is spawned at once from the
  session's record, no fallback. Only one missing within range for
  `npcs::kMissing` (2 s) is the `proxy respawned` fallback. Before, the
  checks spawned the put-off ones 2 s on, as fallbacks: six crowd NPCs the
  host's V drove past, 253 to 257 m from the partner's V before the link
  broke (pair-car-hack, 2026-12-06).
- **A guest's last blow, and NPCs that cannot die** (`Npcs.reds`
  `LastOfHealth`): a guest's hit that takes the last of a proxy's health
  here kills nothing there. The proxy stands, as an immortal NPC at its
  floor, until its owner's word: the owner applies the strike's damage (the
  striker's game measured it, with its V's stats and perks) to its own
  NPC's health and says the outcome, a death (`NpcGone` 1, our kill: the
  on-kill perks, the loot, the skill XP then), a knock-out (`NpcGone` 3) or
  its health, alive. Until 2026-12-05 the guest showed the kill at once
  (`PredictKill`) and undid it 1.5 s on without the owner's death
  (`Reconcile`): a proxy with less health
  here than its owner's NPC died on one game only (pair-arms: a 48-point
  mantis blades combo took all of a civilian proxy's health, its owner's
  NPC had 78; research §13.201). The
  owner says with the NPC's health whether its game can kill it now
  (`NpcHealth` `kNpcProtected`, protocol 11: god mode Immortal or
  Invulnerable, `GetImmortality`, or its `IsInvulnerable` stat;
  `TandemNpcs.Protected`, read every round), logged with the last blow (a
  quest's immortal, a boss between phases). A non-lethal last blow
  (gorilla arms, a bleed tick) on an NPC that can be defeated is logged as
  a knock-out (`combat::LastBlowOf`, research §13.201). Scenarios
  `npcs-protected`, `outcomes-kill-knockout`. The owner kills its NPC
  outright for a lethal strike that took all it had only where vanilla's
  own killing hit would (`combat::StrikeKills`, `TandemOutcomes.DefeatFirst`;
  `HitReactionComponent.CanDieCondition`): a boss or a MaxTac unit not
  defeated yet, and a fist fight's opponent, are laid down alive by their
  health's own limit, and their quest decides (2026-12-13, by reading, not
  run: a guest's last bullet killed a cyberpsycho the host's would have
  left defeated). A child of the crowd is hurt by nothing another game says
  (`TandemOutcomes.IsChild`: a strike, a harmful effect, a grab; research
  §13.526): the game has no death for one. With no puppet of the striker here the strike goes to
  the pools alone, and not at all on an invulnerable NPC
  (`TandemOutcomes.Invulnerable`); one that kills there plays the death a
  killing hit plays (from the front), on the owner's body and told to every
  copy (`TandemReactionsSync.DiesUnhit`): told nothing, the copies ragdolled
  where it died while a crowd NPC's body never did on its owner's game
  (soak-guest 2026-12-22, `corpse pose`). Scenario `outcomes-pools-kill`
  (the mock's `--strike device`: a device of its own, no body here; not
  run yet).
- **Outcomes** (`npcs::Outcome`, `BodyTakes`, `ShowOutcome`, `DownHere`;
  `Npcs.reds` `KnockedOut`, `Died`, `SayHealth`, `FollowDefeat`, `Rebody`):
  an NPC is up, down alive (knocked out, or defeated) or dead, and its
  owner's game alone decides which, by its engine's own state
  (`IsUnconscious`, `IsDefeated`, `IsDead`), whatever put it there: every
  way of fighting a guest's game computes reaches the owner as a strike,
  effect, hack or action (`combat.md`, `combat-coverage.md`), another
  game's NPC's hit as an NPC's strike (its killer no player: `combat.md`,
  "Hits between NPCs"), and the owner says the result, never the cause. A knock-out is `NpcGone` 3 (the body
  stays, a target: a strike, hit or pick up of it goes to its owner's game,
  a guest's as the host's, `Endpoint::BodyOwner`; until 2026-12-14 a body a
  guest ran heard none, and one handed over was asked of its announcer), a death `NpcGone` 1, a disposal `NpcGone` 2; a body's
  later word moves it on and never back (knocked out, then killed where it
  lies, then disposed of or gone), said once: the owner's endpoint drops a
  repeat or a knock-out after a death, every other keeps each body's
  reason and takes only what moves it on (`npcs::BodyTakes`; until
  protocol 34 a game that showed the knock-out dropped the death after it,
  and a dead body's disposal). A defeat that is no knock-out (a non-lethal
  blow on an NPC with `UnconsciousImmunity`, a fist fight's
  `DefeatedWithRecover`, a quest's) is `NpcHealth` `kNpcDefeated`
  (protocol 34): state, in the digests and a late joiner's records; each
  proxy lies limp with it (a ragdoll, no status of the game's own: a
  `Defeated` status rewards its killer, `HandleDefeated`) and stands again
  as a new body when it gets up. The owner says the player whose hit of the
  last 8 s left it defeated (`npcs: N lies defeated (by player P)`,
  `DefeatedBy`: vanilla names a killer only on a death; a death naming no
  V is the same latest hit's, ours too, `npcs::KillerOf`: pair-car-gunfight's
  ganger died in the street naming none, 2026-12-21) to the games that
  show it (`NpcDefeat`, protocol 46, a one-shot, never kept): vanilla pays
  a defeat only to the game's own V (`RewardKiller`), so that player's
  game pays it as its own (the neutralize event: the crosshair's mark and
  the skill XP its hits queued; `BountyManager.CompleteBounty`: level XP,
  street cred, bounty; once per NPC, `TandemNpcProxy.rewarded`: the game's
  own guard is its body's, set by a queued event and gone with a new body:
  `npcs: proxy N defeated by us:
paid as the game pays its own`), every other its assist (`Npcs.reds`
  `CreditDefeat`, `DefeatCredit`; scenarios `outcomes-defeat-credit`,
  `outcomes-defeat-credit-host`, not run in game); a proxy already
  down logs the defeat all the same (`… (down here already)`). A proxy only converges to its owner's
  outcome: one its own game put further down (an effect or takedown that
  ran here with no word from the owner within `kDownAlone`, 5 s, unless our
  takedown still holds it) gets a new body where it lay (`Rebody`: a dead
  or limp body cannot get up), down or standing as its owner says. A
  placed NPC's knock-out in the death ledger becomes its death when it is
  killed where it lay (`ledger::Deaths::Takes`; a body shown for it dies),
  never back. Dismemberment (`NpcWound`), the body's rest (`CorpsePose`),
  its hold (`NpcHold`: carried, dropped, thrown) and disposal are the
  owner's word too (`combat.md`, `stealth.md`). `PairCheck` (`sim.md`)
  holds each NPC's outcome on the game that shows it to its owner's, and
  the referee refuses a knock-out after a death (`authority.outcome-back`)
  or twice. Scenarios `outcomes-knockout-kill`, `outcomes-defeat-said`
  (the owner's defeat said), `outcomes-defeat-limp`,
  `outcomes-kill-knockout`, `outcomes-down-here` (a proxy converging; the
  body each game shows: `test query npc N outcome`); not yet run in game.
- **What a proxy cannot do, its owner does** (`WeakSpotHit`, `HackTraced`,
  protocol 11; combat path, to the NPC's owner as `NpcStrike`, one-shots): a
  proxy's brain, senses and squad are off (`TandemProxies.Pacify` takes it
  out of its combat squad as vanilla does a defeated NPC, `Wake` puts it
  back: `TandemSquads`), so what the game runs on them
  happens on the owner's game. A boss's weak spot (`WeakspotObject`) a
  guest's fire damages breaks on its screen as alone, and the share of its
  health each hit took drains the owner's real one (`TandemWeakSpots`:
  its index and record), whose destruction sets its fact and moves the
  boss on (`npcs-weakspot`). The share is the `WeakspotHealth` pool's: read
  before and after the hit, else measured (`TandemWeakSpots.Measure`:
  what `StatPoolsManager.ApplyDamage` would drain of that pool through the
  hit's shapes; the spot's `Health` pool gave 0, 2026-11-21). An NPC netrunner's trace that runs to its end
  on the traced V's game sets the netrunner and its squad on that V's
  puppet on the owner's game, as the game does for its own V (the guest's
  wrap of `UploadFromNPCToPlayerListener.OnStatPoolMaxValueReached` skips
  the squad part: `hacks-trace-squad`). The guest sets where the trace
  began (`LastPlayerHackPosition`, as `RevealPlayerPositionIfNeeded` does):
  unset, the upload stopped at its first tick; the reasons the game stops
  one silently are logged (`hacks: npc N's trace of our V stops at …`), and
  the scenario reads the upload's pool fill (`query upload`). What stops a netrunner's upload
  (`HackingInterrupted`, `HackRevealInterrupted`, a `CyberwareMalfunction`
  effect, which its behaviour puts on it) goes as `NpcStatus`, and the
  proxy wears it where the upload runs (`hacks-interrupt`). Not yet run in
  game. Open: the stimuli a guest's V gives a proxy (aimed at, a weapon
  drawn, an illegal act: `NPCPuppet.OnAimedAt`, `OnDetectedEvent`) never
  reach its owner; only `TriggerSingleBroadcast` does (`Noise`).
- **NPC animation** (`scripts/tandem/NpcAnims.reds`, engine-knowledge
  §13.21): the pose stream is too heavy for dozens of NPCs, so the host
  sends what an NPC's animation graph reads and the proxy's own graph
  plays it. The owner reads (when: "When an NPC's animation is read",
  below) each shared NPC's
  high-level, upper-body and stance states (the `PuppetState` blackboard
  NPCStatesComponent fills), the item in its right hand, whom it is after
  (its top hostile threat: a player, or another shared NPC) and the
  workspot it plays in (`TandemActivity.Workspot`, the game's own instance
  map, engine-knowledge §13.134: the workspot resource's path hash, its tree
  entry, the animation; Codeware's `GetWorkspotInstance` finds none on
  2.50, so every NPC went with workspot 0 until 2026-11-21; not yet run in
  game), and sends the NPCs
  whose state changed as `NpcAnims` (reliable; the host keeps each NPC's
  latest for late joiners). Every NPC shot passes `AIWeapon.Fire` and goes
  as `NpcShot` (unreliable). A guest applies a state once the proxy is
  ready: the states as NPCStatesComponent applies its own (anim features
  under the component's own names, the `combatLocomotion`/`inCrouch`/
  `inCover` wrappers the controller unlocks, the blackboard, combat mode;
  not the brain's side effects: senses, squads, the local V's combat
  state; its barks come as the owner's word, Voices), the weapon in the proxy's hand (what it
  puts away leaves its inventory at a later change, as a puppet's does, but
  never the last of its record: our game may run that NPC next, and its AI
  draws its guns by record; `TandemWeapons.Shed`), a look-at of head and
  chest at the target, the reload sounds when the upper body enters and
  leaves `Reload`, and a shot as the weapon's own effects (flash, report,
  shells). A workspot is played from a `WorkspotResourceComponent` every
  proxy gets while it is assembled (its record watched at `Entity/Extract`
  before each body of ours is spawned: `SpawnProxy`, and `Rebody`, whose
  new body starts out of any workspot; a hand-over's body of the game's own
  has none, and stands until it is rebodied, pair-world 2026-12-05; one
  already seated in the game's own workspot stays in it as the game plays
  it, never jumped to its owner's entry, which took it out within a tick,
  ride 27 2026-12-23; one the game lets go follows its owner, no fallback,
  `TandemSpot.own`, `pair-seated-handover`): the host's resource is written into
  it (by RTTI name), it is placed where the proxy stands, the proxy is put
  in it (`PlayNpcInWorkspot`) and jumped to the host's entry; meanwhile
  the controller keeps still (`HoldPuppet`). It goes in only once the
  owner's NPC has stood still 1 s and the controller has brought the copy
  within 0.5 m of it (5 s at most): a brain-off copy takes no teleport, and
  entered at once it sat 6 to 40 m from its owner. When the host's NPC
  gets up the proxy plays the slow exit, its controller is attached again
  (the workspot takes it off: copies stayed 15 to 31 m behind) and takes
  over. A copy over 3 m from its owner for 2 s, its owner in no workspot,
  is put back, out of any workspot (over 20 m: at once). Measured at
  kabuki-market on instances a and c (2026-11-28, `npc list` at the same
  moment): within 30 m of a V, the worst 26 m before, 1.7 m after (a
  pacing workspot's phase; walkers 0.5 to 0.9 m, the lists 0.1 to 0.3 s
  apart).
  Played once from its start, the copy's tree runs to its exit while the
  host's NPC stays (its spot keeps it there): a copy out of its workspot
  by itself goes back in at the host's entry (`TandemSpot` `replays`), once
  it held 3 s. Out sooner after its first jump (an entry's sequence of
  1.7 s ran to its exit in every copy jumped to it, pair-corpse-pose
  2026-11-28) it goes back in once, jumped sooner (below); out within 3 s
  again is a `workspot not entered` fallback, never a loop (a seated NPC
  seen sitting, standing, sitting again, 2026-11-23). The copy is jumped
  to its entry again every 6 s; one whose tree ran to its exit sooner (an
  entry's sequence under 6 s) is jumped at 0.6 of the time it ran from
  then on, not under 1 s, until its resource changes (`TandemSpot.period`). And a
  proxy takes no stimulus of its own game (`ShouldEventBeProcessed`,
  `Stealth.reds`): a fear or a flinch in its workspot played the
  workspot's reaction and its exit while its owner sat on. Those two were
  what the code left for the 1 in 90 copies that still stood up or
  flickered (kabuki-market, PR #118); not yet run in game. A
  workspot the host cannot read (`workspot unread`) is a fallback too.
  A vehicle's seat is a workspot whose instance holds no resource
  (§13.134): never read or sent as a workspot, it goes by the seat path
  (`NpcSeat`, `Npcs.ShareSeat`) once its vehicle is shared or carries our
  V (a driver sampled before its car was announced said `workspot
unread`, 2026-11-26). One whose vehicle is not shared is not shared
  either (`npcs::RideOf`; traffic.md, "Occupants"); one that must stay
  shared (a quest NPC, a police unit, one in a fight, down or taken over),
  still unsent 3 s after it sat down, says `workspot unread` (a police
  car with its crew aboard is shared anywhere: `traffic::UnitAboard`).
  `npc list` gives each NPC's activity (`spot P|unread|none`, and `spot seat`; a proxy's
  `said` and `replays`; `waits`: a rider out of sight until its seat); `npc-compare` counts those not the same on both
  games and, over several lists, those that flickered.
  Scenarios `npcs-anims` (guest of a replay with `--anims`),
  `npcs-anims-host` and `npcs-anims-events`. **Not yet verified in game**; open: tracers (the
  shot's target is sent, not drawn), cover poses beyond the stance, hit
  reactions, ragdolls.
- **How NPCs see a remote V** (`scripts/tandem/Attitudes.reds`,
  `tweaks/tandem/attitudes.tweak`, `tweaks/tandem/puppet.tweak`): every
  puppet is in an attitude group of its own, `tandem_player_1` to `_3`
  (one per puppet at a time; `tandem_player`, the records' own, beyond
  that), declared as copies of the `Attitudes.Group_Player` record. A
  group's relations are not in its record: they are `Attitude` records
  (`group1`, `group2`, `value`). `scripts/tandem/AttitudeTweak.reds`, a
  scripted tweak (TweakXL's `ScriptableTweak`, run as the `.tweak` files
  load), clones every `Attitude` record that names
  `Attitudes.Group_Player` once per group of ours, the group in the
  player's place (`Attitudes.TandemRelation<N>_<other group>`): the list
  is the running game's, a patch's or a mod's changes included. Whether
  the engine's relation table takes records TweakXL adds is **not yet
  known**: each start logs
  `attitudes: declared relations took|took in part|did NOT take: A of B
groups player is not friendly with read the same for tandem_player_1 …
(tweak: R Attitude records read, P with player, C cloned)`, read back
  through `GetAttitudeRelation` (`cmd puppet relations` logs it again).
  The runtime copy stays under it, for what the records cannot give and
  as the net if they do not take; the only non-saved setter,
  `SetAttitudeRelation`, sets attitudes between the agents in the two
  groups at that moment, not the group relation (engine-knowledge
  §13.17), so it works agent by agent: `SetAttitudeRelation` between a
  puppet's group and a group seen on an NPC near V or a puppet, when the
  declared relation is not V's (V's changed by a quest, or the records
  did not take); and each NPC gets the attitudes it and V have to each
  other on the puppet's agent where they differ, on the tick after it
  came into the world (`NPCPuppet.OnGameAttached`, queued:
  `TandemStreamKind.Npc`, attached; `attitudes: fresh npc … engine alone:
same|differs, on its first tick: same`, debug) and every 2 s within
  60 m of V or a puppet for what changed since (a quest), forgotten 30 s
  after it leaves range. What changed between an NPC and a puppet alone
  stays its own (that V provoked it). The police are left to `Police.reds`
  by the runtime copy; their declared relation is `player`'s base one.
  The persistent setter would set the real group relations but writes the
  host's save: not used.
  Vs are friends to each other. Companions (the host's V's followers:
  Jackie, Panam, Judy, Takemura) see a guest as V does, and on the host
  take on whoever fights a guest (`TandemReactions.RallyCompanions`: an
  NPC hitting a guest's puppet or hit by a guest becomes a threat to every
  companion hostile to it); they follow the host's V only
  (combat-coverage.md "Companions and allies"). The puppet record drops what made it Panam:
  her group and faction (Aldecaldos: anim wrappers, the scan's faction),
  her voice, her burning immunity and damage presets, and shows no NPC UI
  (`hideUIElements`, `hideUIDetection`): no detection indicator from the
  senses Body.reds grafts. `tools/game.sh cmd puppet attitude` logs each
  puppet's group and how the NPCs around V see it next to V; scenario
  `puppet-attitude` (it spawns a ganger near V so there is always an NPC
  to compare); `puppet-attitude-fresh` fails when an NPC new to the world
  does not see the puppet as it sees V on our first tick with it. Queries
  (`testing.md`): `attitude group NAME`, `attitude npc ID|fresh|nearest`,
  `attitude fresh`. Verified in game: the groups are accepted. Failed
  twice: civilians friendly to the puppet, neutral to V, and no NPC near V
  (fixed since, to run again; engine-knowledge §13.17). Not yet run: the
  declared relations, the copy at the spawn.

- **Whom NPCs attack** (`scripts/tandem/Threats.reds`, engine-knowledge
  §13.123): an NPC weighs each hostile threat in `AIActionTarget`, and only
  the engine's player-controlled flag gives a threat a player's weight; a
  puppet has it off, so the game that runs an NPC weighed a guest's V as
  one more NPC. On that game (the host, or a guest owning NPCs under
  regions: a proxy's brain is off, and the `Tandem.Proxy` tag is checked
  too) a puppet gets the player's treatment: `RegularThreatCalculation`
  adds the 0.99 between an NPC's base (0.01) and a player's (1.0), scaled
  as vanilla scales the whole (×0.1 grappled, ×0.5 unarmed);
  `BossThreatCalculation` the 1.99 between 0.01 and 2.0 (not for a
  companion dropped after 3 s as its target, as vanilla);
  `MadnessThreatCalculation` has no player term. `BlockTargetingPlayer` (a
  quest's "do not target the player") is honoured for a puppet: after
  `UpdateThreatsValue` a blocked puppet's threat base is -1, and
  `SetTopThreatToCombatTarget.SetCombatTarget` refuses it, as vanilla does
  for a player; blocked means the effect on the puppet, on the NPC, or on
  our V (a quest that spares the player on this game spares every V). These
  run on the AI's job threads: they read, call the wrapped method and change
  only their out value or, as the wrapped method does, the NPC's own target
  tracker. A puppet is known by its spawn tag (`Tandem.Puppet`, read from
  Codeware's `DynamicEntitySystem` under its lock), never from
  `TandemSystem`'s puppet list, which the game thread changes. Tools:
  `tools/game.sh cmd npc threats` (each NPC we run with hostile threats: its
  top one, what it holds on our V and on each puppet), `npc threats npc` /
  `npc threats player` (vanilla's weights or the player's, to compare;
  `test reset` puts the player's back), `npc threats spawn` (two hostile
  gangers 4 m beyond the first puppet; `npc threats spawn [puppets] [side]
[one] [RECORD]`: hostile to the puppets only, to the puppet's side, one
  alone, that character), `test query threat puppet`;
  scenario `npcs-target-guest`. Not yet run in game.

  The AI's own test "the combat target is the player"
  (`Condition.TargetIsPlayer`, an `AINPCTypeCond` true only for a
  `PlayerPuppet`) gates the shooting pause's line-of-sight distance, the
  catch-up accuracy, netrunners' hacks, hard grenades, a squad's attack
  request and the Sandevistan answer: `tweaks/tandem/threats.tweak` points
  each list that named it at `Condition.TandemTargetIsPlayer` (it, or a
  target wearing `BaseStatusEffect.TandemPlayerPuppet`), which every puppet
  wears (`TandemThreats.KeepPlayerMark`, off under `npc threats npc`;
  research §13.208). Cerberus's turn, sprint and navmesh test at
  `AIActionTarget.Player` (the local V) point at its combat target there
  too (§13.209). The shooting pause's on-screen part (the shooter in our
  camera's frustum with its right arm's look-at not yet `Active`) is
  vanilla's. The engine animates an NPC only while our camera sees it: one
  fighting a puppet behind a wall from our V kept its arm's status frozen
  and held its fire (Placide, the Defender droid: §13.218, §13.228). So an
  NPC we run whose combat target is a puppet is animated as seen
  (`scripts/tandem/AnimFocus.reds`: the game's own forced visibility in the
  animation system, source `tandem_puppet_target`, checked each sharing
  round, released when it turns away, dies or leaves us). Not yet run in
  game.

  The other readers of the flag (§13.123), not given to puppets: security
  areas (`SecurityAreaControllerPS.AreaEntered`/`AreaExited`: one
  `m_isPlayerInside` per area in a persistent state, which a puppet leaving
  would clear while V is inside) and the senses' breach detection
  (`OnSecurityAreaCrossingPerimeter`, "breacher is not player"): a
  puppet's crossing is told to the area's security system by the game
  that runs the area instead (`police.md`, "Security areas").
  `NPCPuppet.CheckNPCKilledThrowingGrenade`: the local player's "Denied"
  achievement, never a guest's kill. `MechanicalImpactComponent
.FilterOutVehicleImpact`: a car's hit on an NPC is its driver's game's
  (Wheels.reds), so a puppet's car copy must not knock it down twice.
  Proficiency level-up (`PlayerDevelopmentData`): telemetry only. The
  native `gameEffectObjectFilter_NoInstigatorIfPlayerControlled`: out of
  scripts' reach (the flag itself, row 2 of the research's ranked table).

- **Vendors** (`scripts/tandem/Vendors.reds`, `progression.md` "Vendors"):
  a vendor placed in the world is named by its owner with its static
  entity (`NpcVendor`, with the NPC's records). A player whose game shows
  it as a proxy gets the game's "Trade" prompt beside it, which opens its
  own game's vendor of that entity: its own copy, hidden behind the proxy
  as a twin, keeps its own stock and prices. A proxy never gets a vendor
  of its own in the save; a vendor that dies in the session is hidden in
  every game until it ends. Built and tested without the game; scenario
  `vendor-guest`.

- **Placed NPCs** (`regions.md` §3, §14): an owner names the static
  entity of each placed NPC it announces (`NpcPlaced`); the other games
  find their own copy by it (twins), and its death goes into the session's
  ledger: dead in every game until the session ends.

## The round in slices

The share round (10 Hz) asked the engine about each NPC it lists in one
frame: 125 listed took a median 26.5 ms in `npc listed` (max 60.8) on
the host's slow ticks, pair-crowd-crossings 2026-12-24. The round now
keeps only what the states and stealth need at once (`ShareListed`:
place, orientation, detection, the near list, awareness, its sight of
the puppets for its shots (a look older than `combat::kPuppetLookGap`,
0.5 s, is no sight: two slices may be that far apart), a settling NPC's
animation sample); the rest (`ShareSlow`: how far its senses trace the
puppets, attitudes, health and god mode, level, seat, poise, knock-out,
look, the animation sample and scaling on their turns) runs in slices
(`TandemNpcs.Slice`, rules `npcs::SliceTakes`, `SliceNewPass`,
`SliceUrgent`):

- A pass over the NPCs we run every `kSlicePassS` (0.25 s), each frame
  taking them while its slices took under `kSliceBudgetUs` (2.5 ms,
  `TandemNative.PerfTickUs`), none on the round's own frame. Behind its
  pace (done of the pass under its share of 0.25 s: at 30 fps a pass has
  about five frames between rounds) a frame takes the due ones whatever
  the budget: the budget stretches, nobody waits past the pass.
- One gone, handed over, not listed in the last round, dead, detached or
  whose id is another NPC's body (its record) since the pass began is
  skipped (looked up by its id, `ArrayContains`
  in `m_known`); one done this pass already is not done again.
- Never waits (done in the round, as before): one hit since its last
  slice (a guest's hit or our V's; a hit in its slice's frame too), one
  whose detection changed this round, and one new to us while fewer than
  `kSliceFreshPerRound` (12) new ones went first this round (a partner
  who joins makes every NPC new at once).
- Turns in the slices count passes (`m_slicePasses`, `npcs::SampleDue`,
  `ScaleDue` with `sliced`): sampled every pass (`kSamplePasses` 1, about
  4 Hz), read whole one pass in `kFullReadPasses` (8, 2 s), scaled one in
  `kScalePasses` (2, 0.5 s); an event never waits for a turn. The
  recorder's share (outside a session) does it every round, on round turns
  (`kSampleRounds`, `kFullReadRounds`, `kScaleRounds`).
- The perf line counts both (`sliced`, `urgent`) and marks the engine
  questions wherever they run (netcode.md, Frame cost).

The round itself runs over frames (`TandemNpcs.TickRound`, rule
`npcs::RoundTakes`; the recorder and the tests run it whole, `Share`): in
one frame, `npc share` alone took a median 6.6 ms on the host's slow ticks
(pair-crowd-crossings 2026-12-24).

- Its first frame: `DropReborn`, `Around`, `Budget` (who is around, who is
  shared; the NPCs looked up once, `npcs::IndexIn`, `LookUp`), kept for
  the next ones; no slices on it. What it knew of each NPC reaches the
  later frames only through the checks below; the slices never read it.
- Its NPCs (`RoundStep`, `RoundOne`, `ShareListed`) on the next frames,
  while that frame spent under `kRoundBudgetUs` (2.5 ms), all of them by
  `kRoundPassS` (0.045 s) after its first whatever the budget: at 60 fps
  three frames, at 30 fps two (the second, at 0.033 s, owes 93 of 125), at
  20 fps and below all on the second. The pace wins over the budget: a
  round never lasts past its 0.045 s and the next frame, and the next
  round begins on the frame after its end (0.06 s let a 20 fps host's
  round end at 0.1 s and the next begin at 0.15 s: under 7 whole lists a
  second). At 10 fps and below a round takes two frames where it took one.
- Its end, on the frame its last NPC is done: `HoldBackDue`, `SayBudget`,
  `Sweep`, then one whole `NpcStates`, every listed NPC's place read on
  that frame, one time (a list of several frames' places would teach the
  receivers a wrong pace; groups of a partial list, `NpcCoder::Encode`,
  were not taken: one time a message feeds `NpcVelocities`, and a guest
  linked with nobody takes whole lists only). The near list between two
  ends is the last whole round's, its next one interval after the end
  (never on the end's frame: the same places twice).
- Gone between its first frame and its end (deleted, streamed out,
  detached, dead, handed over, its id on another NPC's body): left out
  where it is met (its body attached, ours in `m_known`, its record), and
  again at the end (the states name no NPC dead, gone or no longer ours);
  `NearForget` takes it off the near list at once (`ForgetKnown`, `Gone`).
  One a candidate on its first frame and ours since (handed to us) is
  never admitted again (`Find`), nor one held back since.
- A round that cannot finish is dropped, nothing of it said, the next
  begun afresh (`RoundDue`, `RoundDrop`): the clock gone back (a load), a
  round older than 1 s (a pause, a long frame), the session's end
  (`End`, `Clear`).
- Hand-overs never wait for the round: region events and hits are taken
  each frame before it, as before; the checks above keep a handed NPC out
  of the round's later frames and its states, so both games never run, or
  both drop, one NPC. A hit is taken the frame it lands.
- The perf line's `round` names the frame (1 its first, 2 one of its
  NPCs', 3 that and its end), beside the parts (`npc around`,
  `npc budget`, `npc listed`, `npc sweep`, `npc send`, `npc slices`): a
  slow tick says which part of which frame it was.

## Attitudes

An NPC's attitude to each V is its owner's: a proxy takes the same towards
every V of its game, so crosshair colour, smart weapons, auto-aim,
quickhack hostility and the combat state read on a guest what they read on
the owner (`scripts/tandem/Attitudes.reds`, `proto::NpcAttitude`,
protocol 37).

- **The owner** reads each NPC it shares in its slice (four times a
  second; once a round, 0.1 s, at most: `TandemAttitudes.Say`, from
  `ShareSlow`): `GetAttitudeTowards` to its
  own V and to each puppet (index i: player i + 1), packed two bits per
  player, 3 for a V not there (`npcs::AttitudeMask`), told when the word
  changes. Whatever turned it (a provoked civilian, a gang on whoever hit
  its member, police, a fight's end, a quest) is the owner's AI's; that a
  gang turns on every V close by is ours (below).
- **The endpoint** keeps it like `BossState`: once per change, through the
  host to the games that show the NPC, kept for late joiners, in the NPC
  digest and records, gone with the NPC; one said before its spawn left
  the game is said right after it.
- **Every other game** (`TandemAttitudes.Mirror`, four times a second)
  gives each proxy the owner's word towards each V there, its own and the
  puppets, when that word changed since the one it applied
  (`npcs::MirrorAttitude`, `MirrorApplied`: a puppet that comes later still
  gets it). One `SetAttitudeTowards` sets the pair both ways, so the V's
  side follows (research `engine/npcs.md` §13.17). What the game changed
  since the owner's last word stays: a proxy that shoots at our V or
  targets it is hostile at once (`Shots.reds`, `NpcAnims.HostileIfTargetsUs`),
  before the word comes. The 2 s copy of V's attitudes onto the puppets
  (`CopyAgents`) skips proxies.
- **A puppet hostile back** (audit 2026-12-21, after npcs-shoot-puppet):
  every way an NPC turns on a puppet uses the call vanilla uses for V,
  and none sets V's side by script (research `engine/npcs.md` §13.17): the
  copy of V's attitudes (`CopyAgents`, both directions written from V's;
  `CopyRelation`, groups both ways), a partner's hit (queued on the host with
  the puppet as instigator, `Outcomes.reds`: the game's own hit reaction,
  `TryChangingAttitudeToHostile`; a quickhack's victim, `Hacks.Victim`,
  the same call),
  police heat (`Police.reds`, both ways explicitly), alarms and squads (the
  game's, on the puppet's group as on V's), a partner who arrives during a
  fight (`Put`, then `CopyAgents` from V's hostile pair) and a new body
  (`Put` again, its pairs copied afresh). So the puppet ends as V would,
  hostile back by the engine's per-pair setter, and nothing is to be set
  apart: a reverse set of our own would make a puppet hostile where V is
  not. Only what a partner provoked alone (V neutral) does not move to a
  new body.
- **A puppet the senses noticed and lost.** The senses make a threat of
  unknown status the moment they begin to notice a body, and the tracker
  settles it from the attitude only while it is seen; an injected or added
  threat that exists keeps its status (research `engine/combat.md`
  §13.439). A puppet an NPC glimpsed, then lost, was never fought, however
  hostile (boss-grab-owner 2026-12-22). Every injection (vanilla's
  `InjectThreat`, wrapped, and a hack's trace) takes such a threat off
  (`TandemThreats.Renew`) and injects it again on the tick once the tracker
  has dropped it (`Renewed`): new, hostile, with the accuracy, cooldown and
  persistence it had or was asked meanwhile (a quest's aim at a V,
  `SetCommandCombatTarget`, is persistent: kept). Our V's threats stay as
  vanilla keeps them. The test NPCs' report reads each threat's status, seen, place
  and persistence, the puppet's visible object (on, its place against the
  body, its reach) and the seconds since the puppet appeared and jumped.
- Test: `npc attitude hostile|neutral [N]` (ours, towards the first
  puppet, the game's own provoke; no N: the test NPC we run nearest the
  puppet, within 30 m, read from the NPCs we run: the targeting system
  asked around a puppet lists none), `npc attitude provoke N` (ours, by our
  own V, which it then fights), `npc attitude target` (the one it
  would pick), `npc attitude report` (each proxy within 30 m); scenario
  `pair-npc-attitude`.

## Whom a provoked gang fights

When one V angers a neutral gang, it turns on every V close to that fight,
whoever did it and whichever game runs the gang; a V far away is never
drawn in (the user, 2026-12-24). Until then the host's anger went to every
puppet wherever it was, a guest's to nobody else. `scripts/tandem/Anger.reds`
on the game that runs the NPC; the rule `npcs::AngerFor`; its word travels as
any attitude (`NpcAttitude`): no message of its own.

- **A deed** is what the game takes for one:
  `AIActionHelper.TryChangingAttitudeToHostile` (a hit, a shot heard, a body
  found, a squad mate's fight) and a security zone turned on who crossed it
  (`SecuritySystemControllerPS.SetSecuritySystemAttitude`), noted by hooks as
  "this group, by this player".
- **Close**: a V within 40 m (`kAngerIn`) of the NPC or of the V that did
  it is drawn in, while the NPC fights; let go of once it is over 60 m
  (`kAngerOut`) from both, or the NPC has not fought for 5 s (`kAngerCalm`).
  An NPC sees a puppet up to 50 m (`combat::kPuppetSightRange`): 40 keeps to
  those it could fight, 60 keeps one at the edge from flickering. Read every
  2 s, so one who comes near later joins a fight that still goes on.
- **Hostile, not seen**: no threat is given. The NPC has to find that V
  itself, so a partner sneaking nearby stays hidden.
- **Each V gets away alone**, and the fight's end lets go of all we drew in
  (the partner who did it gone since, too; a lost session lets go at once);
  the one who did it stays as the game leaves it. One drawn in who hits the
  gang has a deed of its own from then on.
- **Quests are left out.** What a quest set, and all that a quest's NPC does
  (`TandemLedger.QuestNpc`), goes to every V as before (`CopyAgents`),
  wherever it is: a guest is never ignored in a quest's fight. Fist fights
  stay their two fighters', the police each V's own heat.
- **Handed over** (players moving in a fight), the anger goes along: its old
  owner says who was only drawn in (`NpcHandoverState.drawnIn`, protocol 57),
  the new one lets go of them by the same rule and takes the rest for the
  ones who did it (`npcs::AngerHanded`). When its owner left, nobody can say:
  all are let go of once it calms, but for one whose deed this game saw, and
  a gang that is V's enemy by its group. (That deed may be an old one,
  against others of the gang: that V stays fought.)
- **Only the game that runs an NPC** turns it on a V: a copy's own reaction is
  refused (`CopysOwn`: the game's call would turn its whole group, unless our V
  hit that copy: `NoteOwnHit`, before `DealOnProxy`) and is no deed
  (`Heard`), nor are the police's. One who got away is let go of though no
  V is near the gang any more (`AddFar`), and our V's neutral word, copied
  onto the puppets, never calms the gang for the one who did it (`Keeps`;
  a quest's NPC has its own word, for every V).
- **Known limits.** Cameras and turrets of an angered zone
  are not covered. A quest's behaviour that uses the first call on an NPC
  no quest marks counts as a deed; and a deed lasts the session, so a later
  quest that turns an unmarked NPC of that group is told to a V far off only
  once it comes near.
- Tests: `tests/npcs_test.cpp`, VM `TandemVmTestAnger`
  (`TestQuestWordCopied`: a quest's fight reaches everyone); scenarios
  `pair-shared-anger`, `pair-shared-anger-guest` (far, near, away; the host
  and the guest as the culprit, each on its own game),
  `pair-shared-anger-car` (the partner in our moving car),
  `pair-shared-anger-handover` (its owner changes mid-fight), `pair-npc-attitude`
  (the guest as the culprit on the host's game).

## Voices

`scripts/tandem/NpcVoices.reds`, `proto::NpcVoice` (protocol 23; voice
triggers protocol 27; not yet run in game). An NPC's barks start in the game's scripts through
`GameObject.PlayVoiceOver` (70 callers in 2.50: `OnHit`'s
`vo_any_damage_hit`, the hit reaction component's pain by zone, death
(`stlh_death`, `start_dead`), combat start, the squad's warnings, fear,
grenade throws, grapples, curious grunts): a voice context, asked of the
NPC's own voice. A proxy has no brain to start them.

- **The owner**: every line asked of an NPC's voice reaches the NPC as
  one event, `SoundPlayVo` (the engine's `entGameplayVOEvent`), whoever
  started it: `PlayVoiceOver` (at once or through the delay system), the
  scripts that queue their own (a battle cry on impact, a fleeing
  civilian's fear), and the engine's own voice paths, which queue it on
  the entity too (research §13.159). A handler of ours on `ScriptedPuppet`
  (`OnTandemGameplayVo`) queues each one (a native that only queues: an
  entity's events may run on a job thread); the tick sends those of our
  shared NPCs (`SharedNpcOf`, `TandemOwn.Entity`) as `NpcVoice`: the
  context's CName hash, no delay (the event comes when the line plays),
  playable in a vehicle (it played in one if the NPC sits in one). Event channel, after the NPC's spawn; to
  the games linked with the owner, as `NpcReaction`. At most one line an
  NPC in 0.3 s and 10 a second in all (`kNpcVoiceGapUs`,
  `kNpcVoicesPerSecond`: a crowd's panic asks for dozens).
- **Every other game**: its proxy asks its own voice for the same context
  (`PlayVoiceOver`, `Scripts:TandemNpcVoice`, the owner's delay): the
  proxy's record's voice set, in that player's language, placed in 3D by
  the audio system. A line older than 1 s on arrival is dropped
  (`kNpcVoiceMaxAgeUs`, `consistency::DropStale`).
- **One voice an NPC**: on a proxy, a line its own game's scripts start
  (its local hit, a replayed reaction: `PlayVoiceOver`) is left unsaid
  (`TandemPresence.IsNpcProxy`, lock-free): the owner's line says it; one
  the engine itself starts on a proxy (its brain is off: rare) cannot be
  held back from the event (a handler cannot cancel it) and is heard.
- **Voice triggers** (protocol 27): the lines the audio system picks for
  an NPC itself, its combat and idle chatter (the combat VO manager's
  triggers, each with its variations: research §13.172), reach the NPC as
  another event, `entTriggerVOEvent`: a base name, the variation picked
  and their number, the VO context it overrides with. A second handler
  (`OnTandemTriggerVo`) queues each (`QueueNpcTriggerVoice`, queue only);
  the tick sends ours as `NpcVoice` with `kVoiceTrigger` (`context` the
  base name; `variation`, `variations`, `voContext`), under the same
  limits. Every proxy queues the same event, that very variation, the
  way the engine's voice interface queues it (`TandemNpcVoices.Trigger`,
  tagged `Scripts:TandemNpcVoice`, which our handler lets by). A trigger
  our own game's audio picks for a proxy cannot be held back (an event)
  and is heard beside the owner's: counted (`a proxy's own` in the
  report; the first logged) to learn whether it happens.
- **Dialog lines the engine starts** (protocol 55, not run in game): a
  line of a scene the owner's game runs on its NPC (a community chat, a
  voiceset's or a street story's scene, a quest scene no player is in)
  reaches the NPC as a third event, the audio's `DialogLineEvent`
  (`gameaudioeventsDialogLine`, queued on the speaker by the scene
  system's line handler: research `story.md` §13.404). A third handler
  (`OnTandemDialogLine`) queues each (`QueueNpcLine`, queue only; a V's
  line, `isPlayer`, is left out); the tick sends one of our shared NPCs'
  as `NpcVoice` with `kVoiceLine` (`context` the line's string id,
  `voContext` and `expression` its own), under the same limits; every
  proxy queues the same `DialogLineEvent` on itself, so its own voice
  says it in its game's language and the game's chatter widget shows it.
- **One voice a line**: a line can reach a body by several paths (scene
  replay's `SceneLine` and the owner's `NpcVoice` line for the host's
  scenes, a listen-in's `ListenLine`, the engine's own scene on a proxy).
  Each game keeps the lines voiced in the last 30 s
  (`presence::HeardLines`, `TandemPresence.FirstVoicing`): the first path
  voices it, the others leave it (`Scenes.reds` `OnVoice`, `Listen.reds`
  `Voice`, `NpcVoices.reds` `SaySpoken`); a line we voiced from another
  game's word is never sent back (`SendSpoken`).
- **Not covered**: `answeringEntityID` (a squad's reply to another NPC:
  sent with none) and the trigger event's 20 unnamed bytes (`+0x50`, from
  the audio system's request: left zero, §13.172). Scene lines are also
  scene replay's (`SceneLine`, the dialog line event queued on the
  speaker's proxy: `scene-replay.md`), with their subtitles and timing.
- **Their subtitles** are each game's own: the chatter widget
  (`ChattersGameController`) shows an overheard line from the same
  `UIGameData.ShowDialogLine` board the game fills when a voice plays, by
  the game's overheard-conversations setting (`/accessibility/subtitles`
  `Overheads`; vanilla scripts, 2.50; read as `/audio/subtitles`, a group
  the config system lacks, it ended both games, 2026-11-29). A proxy's line is the game's own
  that way, nothing of ours drawn; `Dialogue.reds` `ProbeOverheard` logs
  each one with the setting (`log = debug`: `subtitle: an overheard line
of npc N's proxy, the game's own`), from the session's start. The host's
  shared subtitles of a bark (its `Subtitle`, a stand-in on a guest within
  25 m) go when the game shows the line itself. Not yet seen in game.
- To hear in game: the proxy says the line the owner's NPC said, once, in
  the guest's language; nothing doubled when the guest shoots a proxy
  (`presence-npc-voices` checks the path, the triggers' too;
  `presence-npc-voices-host` the owner's handler and send of a trigger;
  ears check the rest, and a fight with the host's NPCs names the real
  triggers: `voice: npc N says trigger NAME`).

## When an NPC's animation is read

`scripts/tandem/NpcAnims.reds`, the owner's side (2026-11-22; before: every
shared NPC whole, four times a second). On the game's own change: wraps
queue the NPC (`TandemStreamKind.Npc`, not attached, `cls` what changed;
one taker, `TandemAttitudes.Drain`) and `TandemNpcAnims.Events` reads it
whole and sends it on the next frame's tick, at most one message per NPC
and frame. Same message and wire form; the receiving side is unchanged.

<!-- prettier-ignore -->
| What | The game's event (wrapped: reads, calls, queues) | Under it |
| --- | --- | --- |
| high-level, upper-body, stance | `NPCStatesComponent.ChangeHighLevelState`, `ChangeUpperBodyState`, `ChangeStanceState`: every script path ends there (engine-knowledge §13.21, the states' entry points) | the 2 s poll |
| item in the right hand | `NPCPuppet.OnItemAddedToSlot`, `OnItemRemovedFromSlot` (slot `WeaponRight`); an item can leave with no slot event (a crowd's prop, a ganger's pistol: traffic-host 2026-12-21), so a held one's slot is read 4 Hz until it leaves (`by the hand read`) | the 2 s poll |
| workspot (resource) | `ScriptedPuppet.OnWorkspotStartedEvent`, `OnWorkspotFinishedEvent`; read again 0.25 s later (the instance map may fill after the event) | the 2 s poll |
| what a body comes into the world with (an attach writes the blackboard's states, no state event; a pooled rider attached again comes as Stand) | `NPCPuppet.OnGameAttached` (`Attitudes.reds`: the same queue, attached, `cls` `attach`) | the 2 s poll |
| workspot entry | none (the workspot's own sequence) | the 2 s poll only |
| whom it is after | none: `NewThreat`, `HostileThreatDetected`, `ThreatRemoved` say who is in the threat list, not which is on top (the tracker's own weighing, each AI update); read with every event of the NPC | 4 Hz, only for an NPC out of `Relaxed` |

- Gain: a state leaves on the frame after the change, not up to 250 ms
  later, and a state held for less than 250 ms is no longer skipped.
- Work left per shared NPC, on its own turn of the share rounds
  (`npcs::SampleDue`: one round in `kSampleRounds`, 3, about every 0.3 s,
  each NPC on another, so the rounds share the work evenly): the lookup of
  what was sent and, out of `Relaxed`, one `GetTopHostileThreat`; one round
  in `kFullReadRounds` (18, about every 2 s) the whole read (three
  blackboard reads, the hand's slot, `IsActorInWorkspot`). Its first sample
  and a settling one (`Settling`: read on an event, every round until
  settled) never wait for the turn. Before: the whole read four times a
  second; until 2026-12-23 every NPC on the same rounds (a spike).
- The 2 s poll sends what it finds and logs what an event should have told
  (info, the first 10 then every 25th):
  `npc anims: poll caught a change the events missed: npc N stance 3 -> 1 (K missed so far)`.
  It is the `npc state polled` fallback except for a crowd prop, a
  workspot and the stance of an NPC whose seat is sent (its proxies take
  the seat's, `Vehicle`, unless it is `VehicleWindow`; a shared car's
  riders attached again read Stand and Vehicle in turn for a moment,
  pair-glass-far 2026-12-22).
- The command `npc anims` counts the changes sent by what found them:
  `first`, `by events` (with the events taken per kind), `settled`,
  `by the target read`, `by the hand read`, `polled`, `missed M (S of them states)`. Each
  event's change is a debug line:
  `npc anims: event (stance): npc N stance 3 -> 1`.
- Scenario `npcs-anims-events` (a fighting ganger: an event line for the
  upper body or the stance, no missed state). Not yet run in game: which
  thread the three wraps run on, and whether native code sets a state past
  them (the missed line says).

## Where a copy is shown against its owner

From a session of 2027-01-01 (0.5.6, scripts tested, not yet run in game):

- **On a lift**: it stands in our own cabin, out of its workspot until the ride is over
  (`TandemNpcs.RidesLift`, `TandemNpcAnims.Rides`; `devices.md`, "Riding a lift"), in place of
  0.5.7's `CheckLift`, which waited for a gap of 0.6 m and took seated ones for riders.
- **Mounted where no seat is** (`q003_jackie_outside_maelstrom`: a slot not named `seat_…`): shown on
  foot where its owner's stands (`OnlySeats`), never kept out of sight waiting for that seat.
- **A guest's own story's people** where the host's world has nobody: out at once after 1.5 s,
  hostile, fighting or in sight too (`OurStorysAlone`).

## Bodies taken away

A character's body of ours (a proxy, a player's puppet, the death ledger's,
one we took over; `TandemEntities.Delete`) is deleted on the game thread's
frame once the dispose gate lets it, as our vehicles are (`traffic.md`,
"Left over"; research `vehicles.md` §13.157, §13.416): its scene not
detaching, no scene request pending on it, no teleport of ours queued. Until
2026-12-24 the script tick deleted it at once, beside the scene's detach.
Usually a frame later (sixteen a frame).

- **While it waits** it is off our lists and no NPC to share
  (`TandemWheels.BodyLeaving`, in `IsProxyEntity`; `LeavingBodies`, in the
  look-ups that collect the proxies once). Its brain goes off as it is asked
  for (`Pacify`); one in a fight fires on all the same, so its shots are
  dropped from then on, in a session or not (the `AIWeapon.Fire` wrap), and a
  hit on it does nothing.
- **Never left standing** (`npcs::RemovalStep`): still there after 0.25 s, it
  is hidden with its gun, once (meshes and collision, no more: its scene is
  busy with it; on the script tick, `TandemHiding`; never while the scene
  detaches it); after 2 s it is deleted all the same (`body deleted late`), 4 s
  if the scene is detaching just then.
- **The gate off, or 512 waiting:** at once, as before.
- **The log** counts them (`bodies: N of ours deleted so far, …`), at most
  every 10 s; in debug, a line as one is hidden and one once it is gone.
  (test) `npc bodies hold S` makes every body wait S seconds, for a picture; a
  test reset lets go of it.

It closes that hole; it is not shown to cure the crash of 2026-12-24 05:34
(research `re.md` §13.472). Not run in game.

## Open problems

- **Suppressing guests' own world simulation** (crowds, traffic, encounters,
  quest phases) without breaking systems that expect them. With regions
  only the overlap of two regions is suppressed (`regions.md` §6: the
  crowd's density or a null area, new spawns hidden, own traffic held
  back); traffic follows `Endpoint::AreaOwner`; a car of ours already in
  the overlap is taken out of our world with its riders
  (`overlap_despawn = remove`, regions.md §6).
- **A second V is welcome wherever the first is.** In co-op every V
  starts with the attitudes the player has: friendly to friendly NPCs
  (fixers, allies, quest characters, vendors), neutral to the neutral,
  hostile to the hostile, so a quest never breaks because an ally sees a
  stranger. Puppets get an attitude group of their own that copies the
  `player` group's relations (a TweakXL record), not `player` itself: in
  `player`, hostility to one V spreads to every V (§13.11). What a single
  V does (provoking a gang) reaches the Vs close to it only
  ([Whom a provoked gang fights](#whom-a-provoked-gang-fights)); its crimes
  are its own. Done (2026-11-18,
  to verify in game with scenario `puppet-attitude`): see Inside the
  plugin. A group seen only on devices (a turret's security system with no NPC
  of its faction near) is followed too: every 2 s the groups of the
  cameras and turrets within 60 m of V or a puppet, and of their security
  systems, join those seen on NPCs (`TandemDevices.SensorGroupsNear`);
  per-NPC attitudes a quest sets towards V are copied onto each puppet
  (`CopyAgents`) and from there to the proxies (`NpcAttitude`). A
  group relation a security zone changed for good by V's own deed is not
  copied (`TandemAnger.Relation`).
