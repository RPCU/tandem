# V's first-person-only poses

Many of V's scene and workspot poses are authored for the first-person body
only: there is no third-person animation of V in them, or only of some of
them. A player's puppet on another game is V's third-person body
(`player_{wa,ma}_tpp.ent`), so it has nothing to play there. Seen on two
instances in q101_07c_johnny_triggers (2026-11-28): the host's V sat in the
wheelchair; on the guest the host's puppet lay on the ground, no chair, and
`workspot not entered: puppet 1 has no workspot component`.

The rule, as other co-op games keep it (GTA Online and BG3 show a body only
where one is authored): **never a body posed by an animation made for
another rig**. Decided at run time from the game's own data (the user,
2026-11-28: "from the scene's own data rather than hardcoding a list, in case
there are updates or DLC"); the audit of the 2.50 data (research
[`engine/story.md`](../research/engine/story.md) §13.183,
[`data/v-poses-2.50.tsv`](../research/data/v-poses-2.50.tsv)) is the
tests' input, never the plugin's.

**State (2026-11-28)**: built (core, plugin, scripts, mock player,
scenarios); C++ through CI; **nothing run in game**.

## What the data says

- **Two bodies, two rigs.** First person: `player_{wa,ma}_fpp.ent` animate
  `base\characters\entities\player\player_{woman,man}_skeleton.rig` (with
  a shadow rig and deformations, and no head). Third person:
  `player_{wa,ma}_tpp.ent` animate the humanoid base rigs
  (`woman_base.rig`, `man_base.rig`), the NPCs' rigs.
- **A workspot names the rig of each of its anim sets**:
  `workWorkspotTree.finalAnimsets[].rig`. q101's wheelchair
  (`player__sit_wheelchair__sit_around__01.workspot`) has sets for the two
  first-person skeletons only; the floor of the same scene
  (`q101_07c__player_lying_on_ground.workspot`) has them for the base rigs
  too (the generic NPC lie-on-ground animations).
- **A scene's player actor names its body sets**
  (`playerActors[].bodyCinematicAnimSets`, indices into
  `resouresReferences.cinematicAnimSets`), and each `.anims` names its rig
  (`animAnimSet.rig`). A third-person V in a scene's shots is a separate
  actor the scene spawns (q101_07c: `V_tpp_female`, `V_tpp_male`), not the
  player.
- **Each animation event on the player says its tier**
  (`scnPlaySkAnimEvent.playerData.tierData`): the player's scene
  animations run at `Tier4_FPPCinematic` (the engine's own name),
  workspots at tier 3 or 4 (`questUseWorkspotPlayerParams.tier`).

The counts (§13.183, per body, woman / man): of 3540 scenes with a player
actor, 1751 animate it, **all with first-person sets only** (none has a
body set of its player on a base rig); of the workspots scenes put the
player in, 440 / 489 are first person only, 32 / 30 have a third-person
set, 10 / 8 a partial one; of every workspot with a set for V, 727 / 685
have one for the base rig, 125 / 104 partly, 476 / 538 none.

## The rule, per class

<!-- prettier-ignore -->
| The other player's V | What its puppet shows | A guest in the host's moment |
| --- | --- | --- |
| in a workspot with a set for the puppet's rig (a bench, the q101 floor) | plays it on its own graph (`Activities.reds`, `TandemSpot`) | plays on from its own V |
| in a workspot whose sets are for other rigs only (the wheelchair, a ripperdoc's chair, q101's bed, shower, crawl) | hidden (`TandemVisibility` reason `pose`, the game's fade) | watches through the host's eyes: spectating (f), the curtain |
| in a tier 4 scene, no such workspot (a first-person cinematic: pushed, carried, grabbed, getting up) | hidden | watches (f) |
| ... and the scene's player actor has a set for the puppet's rig | hidden, `pose not playable` (nothing plays a scene's animation outside its scene) | watches (f) |
| a tier 5 cutscene | as before | watches (a), as before |
| a vehicle seat | the seat path (`NpcSeat`; the templates carry their vehicle sets) | rides along, as before |
| data that does not load or read, or a puppet whose rig is not read | hidden, `pose data unread` | watches (f) |

- **Watch or hide**: the host's V locked in a first-person pose is the
  scene's subject, authored for its camera: a guest that shares the moment
  sees it as the host does (BG3's listener sees the dialogue's camera).
  Outside a moment it shares (the host on its own bed at home, a guest far
  away, `spectate = off`, "Stop watching"), the puppet is only hidden: the
  guest plays on. A guest's own V in such a pose is hidden on the host's
  screen the same way (nobody watches a guest).
- **Held** `poses::kPoseHoldUs` (3 s) after the pose ends: a scene's
  sections, a workspot's exit into the next, a few seconds of an authored
  pose between two that are not, do not each switch the picture (q101_07c
  goes wheelchair, floor, crawl, bed in a minute).
- While watched (f) the puppet stays hidden: from the host's eyes the
  first-person body's arms are the first-person animation's, which the
  puppet's third-person arms would not match.

## How the plugin knows, at run time

On the game that shows the puppet (`scripts/tandem/Poses.reds`, four times a
second, before `Activities.reds`):

1. **The puppet's rig**: its root animated component's
   (`ResourceRef.GetHash(root.rig)`).
2. **A workspot** (the player's `Activity`: kinds 1, 2, 4, 5): the resource
   its path hash names is loaded through Codeware's depot
   (`ResourceDepot.LoadResource`); once loaded, `TandemPoses.WorkspotPose`
   reads its final anim sets' rigs (`engine/poses.cpp`, fields by RTTI
   name) and `poses::ForRig` matches them against the puppet's rig.
   `Activities.reds` plays a workspot only when `Plays` says it is
   authored for the puppet (`TandemFppPoses.Plays`).
3. **The host's tier 4** (its `StoryState`): the scene the replay names
   (`TandemPoses.HostScene`, `SceneState.scene`) is loaded,
   `TandemPoses.SceneBodySets` lists its player actors' body sets, each is
   loaded and `TandemPoses.AnimSetRig` reads its rig; `RigsPose` matches.
   Once per scene, then the tokens go.
4. `poses::PoseRule` (`core/include/tandem/poses.hpp`) decides what the
   puppet shows; the host's (`HostFirstPerson`) is the spectator's
   `hostPose` (`story::Spectator`, reason (f), `Why::Pose`).

No new message: the workspot's hash is in `Activity`, the tier in
`StoryState`, the scene in `SceneState`. The data is the guest's own copy of
the game's, read where it is.

Engine access: RTTI by name only (`engine-access.md`, `pose data`); a class
or property missing turns it off (every pose read as unread: hidden).

## V's face

- **The host's V has no face to stream.** The first-person template has no
  head and no face rig (§13.183): the host's game animates no face for its
  V, so the `RigPose` path that copies an NPC's face (`scene-replay.md` §5)
  has no source. Photo mode and mirrors show a third-person V, which the
  game builds for them.
- **V has lipsync, as data**: the voice archives hold sets on the player
  head skeletons (`h0_001_ma_c__player_skeleton.rig`: 729 sets,
  `h0_000_pwa_c__basehead_skeleton.rig`: 227, in `lang_en_voice`), clips
  named `m_`/`f_<string id>` per voice, as NPCs' are; the female head has
  its `animFacialSetup`. (The modding wiki's "V has no lipsync" is about
  its generator, not the game's data.)
- **Recommendation: generate it on the guest from the line**, as the game
  does for NPCs: the guest already plays the host V's line on its puppet
  (`DialogLineEvent`, `isPlayer`, `scene-replay.md` §5); the clip of that
  line for the host V's voice, in the guest's own language, is in the
  guest's archives. First in-game check: does that event move the puppet's
  mouth by itself (the engine's lipmap, by voicetag)? If not, the lever is
  the scene system's lipsync attachment (`entSceneAnimSetEvent`,
  `Localization_LoadLipsyncs`, address hash 1488657506), to find with
  `tools/re`. Not built: no lever is known yet.

## The other branch (seated pose, V face stream)

The in-game agent's "seated pose for scene workspots" gives a puppet a
workspot component, so that `TandemSpot` can play a workspot on it: still
needed, for the workspots authored for the puppet's rig. What this replaces:
trying every workspot on the puppet (a first-person-only one is never tried,
so never a T-pose or a body on the floor), and the "workspot not entered"
fallback for those. Its "V face stream" has no source (above): replaced by
the recommendation to generate the face on the guest.

## The audit tool (`tools/archive/`)

The game's archives read where they are (a local directory, or the game
machine over one ssh session, by byte ranges; nothing is written there);
indexes and decompressed files cached in `~/.cache/tandem/archive`.

- `rdar.py`: archives (RDAR v12: index, segments, dependencies), FNV-1a 64
  path hashes; Kraken through the game's own `oo2ext_7_win64.dll`, copied
  once, run by `oodle.c` under Wine (`build-oodle.sh` in devenv; Wine from
  nixpkgs, `TANDEM_WINE`). Nothing of Oodle is in the repository.
- `cr2w.py`: CR2W files (names, imports, exports' properties by the RTTI
  dump's types: `tools/re/rtti_dump.py`).
- `scan.py`: every file of the game data archives by root class (scenes,
  workspots, phases, by what they are, not by a path list).
- `names.py`, `crawl.py`: names for path hashes, from the files' imports.
- `poses.py`: the audit, written to `v-poses.tsv` (copied as
  `docs/research/data/v-poses-2.50.tsv`).

## Built, and tested

- Core: `tandem/poses.hpp` (`ForRig`, `PoseRule`), `Spectator` reason (f);
  `tests/poses_test.cpp` (the rule against every workspot row of the
  audit, the puppet's verdicts and the hold, a first-person cinematic,
  unreadable data, the spectator's (f)).
- Plugin: `engine/poses.cpp` (RTTI reads, `CheckPoseData`),
  `pose_natives.cpp` (`TandemPoses`).
- Scripts: `Poses.reds`, `Activities.reds` (`Plays`; test `busy workspot
HASH`), `Spectate.reds` (`hostPose`).
- Mock player: `--activity-workspot PATH`, the story's `activity workspot
PATH.workspot`.
- Degradations: `pose data` (state), `pose data unread`, `pose not
playable` (fallbacks).
- Scenarios: `fpp-pose-wheelchair` (hidden), `fpp-pose-floor` (played),
  `fpp-pose-cinematic` (a vanilla scene at tier 4: watched (f)), and on two
  games `pair-fpp-pose` (`TANDEM_PARTNER`, screenshot pairs).

## In-game checks

1. `fpp-pose-wheelchair`: `poses: player N's puppet animates rig R` (R the
   base rig's hash: 10037276762472186253 for the woman's), the workspot
   first person only, the puppet faded out, back after.
2. `fpp-pose-cinematic`: the scene and its four body sets load on the guest
   (`poses: scene …: 4 body set(s) …, 4 read: first person only`), (f)
   watched.
3. `pair-fpp-pose` on two instances: the screenshot pairs.
4. A real q101_07c on two games: the guest watches the wheelchair, the
   floor and the bed through the host's eyes, never a body on the floor.
5. The face: a line of the host's V, `scene_rigs = on`: does the puppet's
   mouth move.

## Open

- Workspots of the base game outside `ep1_2_gamedata.archive`: the scan
  reads the game data archives; a workspot elsewhere is read at run time
  all the same, only the audit misses it.
- A scene's tier-3 animation of the player outside a workspot (47 scenes,
  q105's dollhouse among them, §13.183): read as V's own body, so the pose
  stream shows it. Telling it needs the animation playing on the host's V
  (a flag the host would send): not built.
- The puppet hidden while watched: whether showing its body in the host's
  view reads better for some poses is to see in game.
