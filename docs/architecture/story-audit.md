# Story audit: every quest on paper

Every quest phase and scene of the base game and Phantom Liberty, walked
from the game's data with tandem's story rules evaluated on each as the
code does at run time (2026-12-14, 2.51's archives and TweakDB; **nothing
run in game**). The design it audits: [`story-coop.md`](story-coop.md). The
per-quest map, generated: [`story-audit-quests.md`](story-audit-quests.md)
(the playthrough's checklist: each quest's moments by kind and its flagged
instances). [`scripted-moments.md`](scripted-moments.md) is the older
reading of the scripts; where both speak, this one counts the data.

## The tool

`task story:audit` (`tools/archive/storyaudit.py`, in `task check`):

- reads the archive cache (`~/.cache/tandem/archive`: 4,643 phase and
  quest files, 7,639 scenes) and the TweakDB (`tools/archive/tweakdb.py`:
  a record's gameplay tags);
- reads each rule **from the sources**, never a copy: the exception
  file (`dist/exceptions.txt`: the phase lists, the private actors and
  scenes), `kGatingNodes` (`story.hpp`), the record kinds (`records.cpp`),
  `kCharacters` and `kStoryWriters` (`engine/quests.cpp`), `conversations.inc`,
  `host_world_catalog.inc`. A rule that moves stops the tool by name;
- builds every phase instance from the game's two roots
  (`base\quest\cyberpunk2077.quest`, `ep1\quest\ep1.quest`; 3,367 files
  reached) with what it is to a frozen guest (`quests.cpp` `OwnerOf`,
  `story::Router`, `RouterNode`, `StartedPhase`), and classes each scene
  (`engine/scenes.cpp` `Classify`), each restriction (`Restrictions.reds`
  `IsShared`, `IsRide`, `Spectate.reds` `IsMode`, `IsCamera`) and each
  node a rule reads;
- compares every quest's verdicts with `tools/archive/storyaudit.baseline.json`
  and fails on a difference, naming the quests: after a rule change or a
  game patch, read them, then `task story:audit -- write`.
  `-- quest q101`, `-- flag teleport` list instances. CI has no archives:
  there it checks that every rule is still read (`-- rules`).

## The moments, counted

Story, side and minor quests, gigs and activities as the host plays them
(633 entries). "Rule" is the answer the code gives today.

<!-- prettier-ignore -->
| Moment (`story-coop.md`) | In the data | Rule's answer | Open |
| --- | --- | --- | --- |
| A quest objective in the open world | 19,721 area conditions on V, 2,950 on an NPC or a vehicle; 3,452 waits on an interaction or a device | the host's V alone fires an area (decision 4, by the engine itself: §13.348); a guest's use is asked of the host; a `Quest` item or a keycard a guest loots goes to the host's V | limits (finding 8): 128 areas fire for a vehicle (`trigger-vehicle`); 118 waits for V at the wheel (`mount-driver`); 415 of 694 waits on V's inventory are on no session item (`inventory-gate`) |
| A dialogue hub | 6,767 hubs in 914 of 1,507 scenes; 545 timed | mirrored within 25 m, the host picks | a timed hub's timer on a guest (plan 2) |
| A choice gated on V | hub options on V's lifepath 238, attributes 249, money 78, inventory 14; quest conditions on lifepath 902, build 624, equipped item 451, body 203, gender 92 | the host's V's (decision 1) | none |
| A cinematic (tier 5) | 21 scenes, 9 phase nodes | watched | none found |
| A scene of tier 2 to 4 | 847 scenes (612 more never leave tier 1) | in the moment within 40 m | 127 teleport V inside the scene (`teleport-scene`) |
| A ride | 66 scene seats, 2,041 mount conditions, 436 seat restrictions in 82 quests | a seat or follow | finding 1 (fixed); seats per car: not in the data read |
| A stealth section | 1,351 conditions on detection or combat | the host's quest reads its own game | plan 11 |
| A private scene | 27 scenes; 15 undress V | private; V undressed by the quest: private while it lasts | findings 2, 3, 4 (fixed; two by exception) |
| A braindance, cyberspace, Johnny | 11 braindance scenes, 73 cyberspace effects, 61 replacer nodes | watched | none found |
| A call or a message | 813 calls, 517 messages | rings for all, first answer | none |
| A reward | 744 reward nodes; 426 items given to V, 330 taken | each game pays its own V; an item node gives the host's V only | whether a quest's item (an iconic weapon) should reach a guest: not designed |
| A point of no return, an ending | 2 points of no return (q115, q307), 94 end-game saves, the base game's credits (and the Tower's), Phantom Liberty's credits in q305 and q306 (the game goes on after them) | the base game's credits end the session, guests home; Phantom Liberty's do not | finding 6: both points of no return told (Phantom Liberty's, a scene's node, by the scene node hook; not run) |
| A quest teleport | 692 in phases, 244 in scenes; 1,414 fades, 1,512 time sets | within 40 m in the last 8 s: along; else one offer, which a guest's own quest locks do not hold | finding 7 (fixed) |

## Findings

Ranked by what a player would meet. "Fixed": built since the audit, each with
its doctest.

1. **A guest following the host's ride in a car of its own could not drive
   it** (fixed). The quests put a seat restriction on V 436 times in 82
   quests (`GameplayRestriction.VehicleScene` 80, `NoDriving` 69,
   `VehicleBlockExit` 64, `VehicleNoInteraction` 50, `VehicleNoSummoning`
   106: the Restrictions table of the generated file). None was a kind
   `records::KindsOf` knew, so each was shared: a guest within 40 m wore
   it. The game answers `NoDriving` on a driver with the no-drive input
   context (`VehicleNoDriveContextDecisions`, final.reds 2.51:546177),
   `VehicleBlockExit` by refusing the exit (:235555),
   `VehicleNoInteraction` by turning the vehicle interactions off
   (:316129): the guest's car stopped until it fell 50 m behind, and it
   could not leave it; on foot it could enter no car. Against
   `transit.md`'s "Follow: nothing is done to the guest's V". Now
   `records::kRide` (by tag): the host's moment as before, worn by nobody
   (`Restrictions.reds` `IsRide`). A guest seated in the host's car is not
   locked in either: it leaves by its own act. In game: `story-probe-ride`
   with the guest following by car (step 1 of the plan).
2. **Two scenes with two drivers were a romance's** (fixed). An actor named
   a private one by substring: `driver_01` holds `river`.
   `mq057_voicelines.scene` and the gig's `sts_wat_nid_12_car_segment.scene`
   were private: no line, no hub, the host "busy". Now a word of the name
   (`listen::NamesActor`).
3. **A joytoy's scene was not private** (fixed). The four joytoy scenes
   (`hey_gle_prostitute_female`, `_male`, `wbr_jpn_prostitute_female`,
   `_male`: vendorsOpenWorld, they undress V) cast one actor named
   `Prostitute`; the exception file's `actor joytoy` named none: the line is now
   `actor prostitute`.
4. **The romances' sex scenes were played to guests** (fixed). The class
   rule wants a partner and two actors at most, in a side or minor quest's
   scene; the nights cast more: `sq027_06_panzer.scene` (Panam: 13 actors,
   the whole Basilisk scene), `sq029_06a_sex.scene` (River: 7), the four
   dates of `mq055`, and Meredith's `q003_08_stout.scene` is a main
   quest's. Counting actors fails (Johnny, a vehicle and V's stand-ins are
   actors like the others). Now the signal: **V undressed by the quest**
   (`UndressPlayer`, `InvisibleSceneStash.OnQuestUndressPlayer`, final.reds
   2.51:511356, until `OnQuestDressPlayer`) makes the scene private while it
   lasts (`story::PrivateUndressed`): 15 scenes, none a false one (the
   nights above, the dates, the seven homes' showers, `mq300`'s
   safehouse); the conversation before stays shared. Kerry's
   `sq028_05_sex.scene` and Judy's `sq030_09_pier.scene` undress nobody:
   two `scene … private` exception lines, the failed attempt in §13.347.
   The audit counts these as moments now (`scene: private while V is
undressed`, `a partner among others`), no longer as the flags
   `undress-not-private`, `undress-main`, `partner-crowded`.
   In game: the host plays `sq027_06_panzer` to its end with a guest
   beside it.
5. **A guest's own game played `mq059` and part of `mq044`** (fixed).
   They hang under `base\quest\bugfixing\open_world_bugfixing.questphase`,
   an open-world phase: `mq059` whole (78 journal nodes, El Capitan's
   messages, a chase, its reward), `mq044_main` through
   `sts_glen_bugfixing`. Now `story::OwnerBelow`: a phase's owner is the
   deepest listed phase above it, and a `phase … story` line makes a
   quest's phase and all under it the story's again under the open world.
   No signal tells a quest's phase from the open world's own (§13.346:
   a journal node, the journal's folder, a second parent): two exception
   lines. Before and after over the 633 quests: `mq059` and `mq044` change
   verdict, nothing else; `ma_hey_spr_06` and the open world lose a
   `guest-runs-quest` flag by the tool's count alone (a fixes phase mending
   one journal entry of `mq043` or an NCPD activity is counted, not
   flagged), not by the rule. In game: a guest whose save has `mq059` not
   started, `quest trace on`, grouped with a host.
6. **The endings** (the credits built; both points of no return told, not run).
   The base game's endings and the Tower's (`q307_ending_board`) open
   `MenuScenario_FinalBoards` (not `…Ep1`, below): it ends the host's session as an exit does
   (`story::CreditsEndSession`, asked each tick and each frame:
   `TandemPause.Frame`, should the world stand still under their menu):
   every guest goes home by the trip home, before the game loads the save
   before the point of no return. Phantom Liberty's two endings
   (`q305_08_border_crossing`, `q306_05_launchpad`) open
   `MenuScenario_FinalBoardsEp1` and go on playing: their
   `questFinalBoardsLoadPonRSave` says `loadPointOfNoReturnSave` false, then
   `q305_10_reed_finale` or `q306_06_epilogues` run and the campaign goes
   on; the session goes on too (until pass 4 their credits ended it and
   sent every guest home mid-campaign; research §13.388). The point of no
   return is the checkpoint flagged `pointOfNoReturn` (2 of 4360
   checkpoints: q115's after its warning popup, q307's inside
   `q307_01_pickup.scene`; research §13.389): the host's quest node hook
   sees q115's run and tells its guests (`proto::NoReturn`
   `kNoReturnCheckpoint`, protocol 51, `story::TellNoReturn`); q307's is a
   scene's own node, which that hook never sees: the scene node hook on
   `scnQuestNode`'s run of its quest node reads the same flag and tells
   it the same way (research §13.405; story-coop.md, principle 6's one
   exception). The warning popups, tutorial popups told apart only by a
   journal path, are not used. `ShowPointOfNoReturnPrompt`
   (`ShowPointOfNoReturnPromptEvent`, the message's other `how`) is the
   rewards screen shown when the save before it is loaded after an ending,
   past the session's end. In game: `story-noreturn`,
   `story-noreturn-host` (their test commands), `story-noreturn-pl` (the
   scene node hook reads a playing scene's quest nodes); the host plays an
   ending's credits with a guest, and one of Phantom Liberty's, past q307's
   point of no return (the guest told).
7. **A far guest after a quest teleport could not take its offer**
   (fixed). The guest joins by its own game's fast travel (`Travel.reds`
   `Join`), which refused while its own save held a quest's fast travel
   lock, one no node of its frozen story runs to lift. Now
   `story::JoinHeldBy`: a moment's lock (`InCombat`, `InVehicle`,
   `PreventionSystem`, a call's) holds a join, a quest's only on a game
   whose story runs. In game: `regroup-own-lock`.
8. **What the quest conditions read** (settled offline, §13.348). An
   area's `isPlayerActivator` is the engine's player-controlled bit,
   which a guest's puppet never has: it fires no area of V's (decision 4,
   no rule needed). Per class:
   - **V at the wheel of a named car** (118, `mount-driver`): the host's
     own V only. A limit: a guest at that wheel holds the quest until it
     leaves the seat (the host's scene vehicle already refuses it the
     wheel, `transit.md`). In game: a guest at the wheel of q304's
     getaway car before the host.
   - **A vehicle in an area** (128, `trigger-vehicle`): the host's own body
     of that car crossing it, whoever drives. A host car a guest drives
     by hand-over counts; a guest's own car is a copy on the host and does
     not (a limit). In game: both, into an area that waits on the car.
   - **An item in V's inventory** (694): the host's V's alone. An item
     tagged `Quest` or a keycard goes to the host's V whoever looted it
     (`SharedItem`, `loot.md`): 279 waits. The 415 others
     (`inventory-gate`) are a limit: a guest's pickup of it counts only
     as a quest interaction done by the host's V (`Interact.reds`). In
     game: a guest looting a `Quest` item and another from a body.
9. **What a frozen guest runs, checked sound**: the root graphs hold flow
   nodes only, but `ep1.quest`'s, which sets `ep1_installed` and a prefab
   variant (its own install's); 7 router phases (`ep1_open_world`,
   `open_world_content`, `mq000`, `bugfixing`, `ep1_bugfixing`,
   `additional_content_bugfixing`, `additional_game_elements`), each with
   gating nodes only; 60 phases are met under both the open world and the
   story (`class-by-parent`: the same resource, classed by its parent, as
   the code does); 54 teleports by open-world phases are the metro's
   arrivals and one-time moves of the fixes phases (a guest's own).

## The company rule, step by step

2027-01-02, offline: the graphs of the 53 main, side (`sq`) and Phantom Liberty
(`q3`, `mq3`) quests of 2.51 walked from their first phase along the longest way
to each node, and the signals the host's game would give kept from one objective
to the next: 1,669 steps. An approximation: every branch is taken, and a scene
counts whole at its highest tier, so the steps without a signal are at least
these. What `story::Company` (`story.md`, "In the host's company") got wrong, and
its answer now:

<!-- prettier-ignore -->
| Class | Steps | Examples | Before | Now |
| --- | --- | --- | --- | --- |
| No signal at all, or none until a scene later in the step | 130 and 104 | q105 Clouds (`level_01`, `room_6`, `office`), q301 `roof`, `reach_crane`, q113 `03_elevator`, q116 `00_access_mikoshi`, sq006 `03_take_elevator`, sq012 `go_with_river` | on its own: seen, free to shoot, left behind | with it within 40 m of the objective |
| Only what a quest keeps for hours (`NoTimeSkip` on in 554 steps, `VehicleNoSummoning` in 497) | 45 and 13 | q305's bunker (`05a_find_thermal`, `09b_find_victor`), q005 `00a_escape_penthouse`; in the city, q101 `sleep` | in its quest anywhere, free roam too | the same, the objective within 250 m |
| A door the story locked or sealed, somewhere | 984 (182 shut one) | all of q005, q113, q305 | any one within 40 m of the guest and the host 8 m away: brought along in an open room, every 15 s | the door is between and hides the host, or by us and the host 30 m off |
| The quest takes the host's V far (a teleport, a ride) | 274 and 283 | q000, q101 `enter_av`, q104 `chase_av`, epilogue | let go past 400 m, whoever went | kept, if it stayed where it was left |
| A lift | 67 | q005 `take_elevator_to_42_floor`, q003, sq012 | as stairs: fetched in 8 s from the foot of any stairs | a lift 8 s, stairs 20 s, never one that comes |
| The host held by a workspot or a scene's animation | not counted | any meeting the host sits down at | "in a lift": nobody fetched while it sat | still |
| Somebody's death is waited on | 223 | q003 `10_kill_deal`, sq012 `question_boss`, q112 `4f_use_nomad` | in the host's fight a guest could kill the quest's people | never |
| The host's fist fight | 9, and mq025, mq040 | q306 `01_defeat_reed`, mq301, sq026 | a guest could finish the opponent | refused |
| A private scene | 3 | sq028, sq030 | the peace over it was off | on; nobody brought there |

Right as it was: a quest's combat in a scene of tier 3 on (the guest unseen, the
host's enemies still its to shoot); the steps that wait
on detection (26) or on an NPC's fight (33): the guest is unseen, and a detection
that fails an objective outright is in three places only (q003
`04b_sneak_past_royce`, q005 `11_take_care_of_guards`, q304 `08_play_along`).
A limit: a guest's loud shot at the host's enemy while it sneaks still starts the
fight. A host that drives a car itself leaves a guest on foot where it stands, and
it is brought along on arrival; it does not ride along.

## What the data cannot tell

- **Scripts and natives.** A moment made by a script (a `ScriptableSystem`,
  a device's own logic) or inside a native node is not in a graph. The
  conditions' natives were read in the exe (§13.348, finding 8); the
  enum's `AllInsideMP` and `AllOutsideMP` (the cut multiplayer's) are
  read as `IsInside`/`IsOutside` and used by no phase.
- **Order and time.** Counts are per file, not per run: a branch never
  taken counts, a loop counts once. A scene's tiers are the set it can
  reach; when it holds each is not read.
- **Places.** A teleport's distance, an area's shape and a ride's seats
  need the streaming sectors (`tools/archive/sectors.py`, the game
  machine). A ride with fewer seats than players is not counted.
- **Defaults.** A property the file omits has its class's default; where
  that default was not checked in the exe (`questTriggerCondition.type`
  absent in 55% of 21,883), the tool keeps it apart (`default`).
- **The version.** The archives cached are 2.51's (2026-12-14), and so
  is the baseline (written on the game machine's full cache, 2026-12-16;
  every catalogue `exceptions:check --strict` regenerates matched). Against
  2.50's baseline, 2.51 moved seven: mq058 (one more mount), mq059 (other
  instances), mq060 (one more area trigger), mq061 (mounts 26 to 11, area
  triggers 122 to 97, calls 48 to 45, combat conditions 68 to 40), mq062
  (hub nodes 84 to 93, two triggers), the open world (36 more messages,
  equipped-item conditions 21 to 27, two items given, a reward, a phone
  restriction) and one area trigger elsewhere (the open world and the
  rest together: area triggers 4830 to 4833); the 2.50 cache gives the
  2.50 baseline exactly, so each is the game's data, not a rule.
- **Unstarted scenes.** 1,992 scenes are started by a phase; the rest
  (voicesets, rids, `sq030_10_sex.scene`) by something the graphs do not
  show, or by nothing.

## In-game checklist

One line per finding above that a game settles; the per-quest file lists
where. None run.

- [ ] 1: the host in a quest ride with `NoDriving` on (q103 with Panam),
      the guest following in its own car within 40 m: it drives, and may
      leave it.
- [ ] 2, 3: `mq057`'s drivers heard by a guest; a joytoy's scene: the host
      "busy".
- [ ] 4: `sq027_06_panzer`, `sq029_06a_sex`, `q003_08_stout` with a guest
      beside the host: what it sees.
- [ ] 5: `quest trace on` on a guest: `mq059`'s phases run.
- [ ] 6: the host plays an ending's credits with a guest: home at the
      credits (`story-noreturn-host`); Phantom Liberty's credits (q305 or
      q306) with a guest: the session goes on after them.
- [ ] 7: a far guest with its own fast travel locked, after a quest
      teleport of the host (`regroup-own-lock`).
- [ ] 8: a guest at the wheel of q304's getaway car before the host; a
      guest driving a host car (hand-over) and its own into an area that
      waits on the car; a guest looting a body's `Quest` item and another.
- [ ] The company rule: q105 `level_01` (no signal: the guest's tag "unseen", a
      shot at a guest of Clouds refused); q005's lobby and suite (no pull in an open
      room; the lift to floor 42: brought along); q305's bunker (the objective's
      mappin read on the guest); q112 `00a_meet_takemura` (the host sits down at
      once: brought along); q103 `go_afterlife` (the guest stays, the host drives
      there: brought along; walks off: let go); mq025 (the ring).
- [ ] A guest's puppet alone in a quest area: the host's objective does
      not move.
