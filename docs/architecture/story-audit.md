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
| A quest objective in the open world | 19,721 area conditions on V, 2,950 on an NPC or a vehicle; 3,452 waits on an interaction or a device | the host's V alone fires an area (decision 4); a guest's use is asked of the host | 128 areas fire for a vehicle (`trigger-vehicle`); 118 waits for V at the wheel (`mount-driver`); 693 waits on V's inventory (`inventory-gate`) |
| A dialogue hub | 6,767 hubs in 914 of 1,507 scenes; 545 timed | mirrored within 25 m, the host picks | a timed hub's timer on a guest (plan 2) |
| A choice gated on V | hub options on V's lifepath 238, attributes 249, money 78, inventory 14; quest conditions on lifepath 902, build 624, equipped item 451, body 203, gender 92 | the host's V's (decision 1) | none |
| A cinematic (tier 5) | 21 scenes, 9 phase nodes | watched | none found |
| A scene of tier 2 to 4 | 847 scenes (612 more never leave tier 1) | in the moment within 40 m | 127 teleport V inside the scene (`teleport-scene`) |
| A ride | 66 scene seats, 2,041 mount conditions, 436 seat restrictions in 82 quests | a seat or follow | finding 1 (fixed); seats per car: not in the data read |
| A stealth section | 1,351 conditions on detection or combat | the host's quest reads its own game | plan 11 |
| A private scene | 27 scenes | private | findings 2, 3 (fixed), 4 (open) |
| A braindance, cyberspace, Johnny | 11 braindance scenes, 73 cyberspace effects, 61 replacer nodes | watched | none found |
| A call or a message | 813 calls, 517 messages | rings for all, first answer | none |
| A reward | 744 reward nodes; 426 items given to V, 330 taken | each game pays its own V; an item node gives the host's V only | whether a quest's item (an iconic weapon) should reach a guest: not designed |
| A point of no return, an ending | 2 points of no return (q115, q307), 94 end-game saves, 2 loads of the save before it, the credits | none specific | finding 6 |
| A quest teleport | 692 in phases, 244 in scenes; 1,414 fades, 1,512 time sets | within 40 m in the last 8 s: along; else one offer | finding 7 |

## Findings

Ranked by what a player would meet. "Fixed" is in this change, each with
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
4. **The romances' sex scenes are played to guests** (open). The rule wants
   a partner and two actors at most, in a side or minor quest's scene. The
   scenes cast more: `sq027_06_panzer.scene` (Panam: 13 actors, the whole
   Basilisk scene), `sq029_06a_sex.scene` (River: 7, V's stand-ins and a
   crowd), `sq028_05_sex.scene` (Kerry: Johnny and the yacht),
   `sq030_09_pier.scene` (Judy: Johnny and Evelyn), the four dates of
   `mq055` (one scene casts the four partners), and Meredith's
   `q003_08_stout.scene` is a main quest's, never private. Flags
   `undress-not-private`, `undress-main`, `partner-crowded` (75 scenes).
   No fix by counting holds: Johnny, a vehicle and V's third-person
   stand-ins are actors like the others, and a scene-wide verdict would
   close the Basilisk's conversation with the rest. The signal to build:
   **V undressed by the quest** (`UndressPlayer`, handled by
   `InvisibleSceneStash.OnQuestUndressPlayer`, final.reds 2.51:511356, put
   back by `OnQuestDressPlayer`): private while it lasts, whatever the
   scene, no list; it finds Panam's, River's, Meredith's, the dates and the
   homes' showers, not Kerry's nor Judy's (no undress event: those two
   stay to the two-actor rule or a `private_scenes` line). In game: the
   host plays `sq027_06_panzer` to its end with a guest beside it.
5. **A guest's own game plays `mq059` and part of `mq044`** (open). They
   hang under `base\quest\bugfixing\open_world_bugfixing.questphase`, an
   open-world phase of the exception file (a `phase … world` line, Codeware's list): every phase under
   it runs on a frozen guest. `mq059` whole: 78 journal nodes, El
   Capitan's messages, a chase, its reward; `mq044_main` through
   `sts_glen_bugfixing` (8); `regina_bugfixing` writes `mq043`'s journal
   (2). Two games then play one quest (flag `guest-runs-quest`). The rule
   to write: under an open-world phase, a phase node starting a quest's
   phase is the story's, as `story::StartedPhase` does the other way; what
   tells a quest's phase without its path is its journal quest entry
   (§13.250's attempt, by another door). In game: a guest whose save has
   `mq059` not started, `quest trace on`, grouped with a host.
6. **The endings have no rule** (open, plan 7 and 11). The point of no
   return is one checkpoint in q115 and one in q307; the epilogues hold 94
   end-game saves; `questFinalBoardsLoadPonRSave` (2) makes the host's game
   load the save before it, under the session. A guest is told nothing at
   the point of no return and is Free while the credits roll.
7. **A quest teleport leaves a far guest one offer** (to check). 692
   teleports of V in phases and 244 in scenes. The guest joins by its own
   game's fast travel (`Travel.reds`): a guest whose own save holds a fast
   travel lock cannot, and its own story is frozen, so the lock stays.
   In game: a guest saved inside a mission with fast travel off, the host
   teleported 200 m away.
8. **A quest that waits for V at the wheel, a vehicle in an area, an item
   in V's inventory** (to check). 118 waits for V as the driver of a named
   car (q304's `#q304_com_get_away_car`...): a guest in that seat first blocks the
   quest unless the car is the host's scene vehicle (`transit.md`). 128
   areas fire for a vehicle: driven by a guest it is a copy on the host's
   game. 693 waits on V's inventory: a guest's pickup satisfies it only as
   a quest interaction done by the host's V (`Interact.reds`); from a body
   or a container a guest looted, it does not.
9. **What a frozen guest runs, checked sound**: the root graphs hold flow
   nodes only, but `ep1.quest`'s, which sets `ep1_installed` and a prefab
   variant (its own install's); 7 router phases (`ep1_open_world`,
   `open_world_content`, `mq000`, `bugfixing`, `ep1_bugfixing`,
   `additional_content_bugfixing`, `additional_game_elements`), each with
   gating nodes only; 60 phases are met under both the open world and the
   story (`class-by-parent`: the same resource, classed by its parent, as
   the code does); 54 teleports by open-world phases are the metro's
   arrivals and one-time moves of the fixes phases (a guest's own).

## What the data cannot tell

- **Scripts and natives.** A moment made by a script (a `ScriptableSystem`,
  a device's own logic) or inside a native node is not in a graph. Not
  decompiled: whether `questTriggerCondition` (its `isPlayerActivator`,
  19,721 uses) fires for a remote V's puppet on the host. Decision 4 says
  it must not; the enum's `AllInsideMP` and `AllOutsideMP` (the cut
  multiplayer's) are used by no phase.
- **Order and time.** Counts are per file, not per run: a branch never
  taken counts, a loop counts once. A scene's tiers are the set it can
  reach; when it holds each is not read.
- **Places.** A teleport's distance, an area's shape and a ride's seats
  need the streaming sectors (`tools/archive/sectors.py`, the game
  machine). A ride with fewer seats than players is not counted.
- **Defaults.** A property the file omits has its class's default; where
  that default was not checked in the exe (`questTriggerCondition.type`
  absent in 55% of 21,883), the tool keeps it apart (`default`).
- **The version.** The archives cached are 2.51's (2026-12-14). Against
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
- [ ] 6: the host passes q115's point of no return and an ending's credits
      with a guest: the session after `FinalBoardsLoadPonRSave`.
- [ ] 7: a far guest with its own fast travel locked, after a quest
      teleport of the host.
- [ ] 8: a guest at the wheel of q304's getaway car before the host; a guest
      looting a body that holds a quest item.
- [ ] A guest's puppet alone in a quest area: the host's objective does
      not move.
