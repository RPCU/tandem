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
scenarios); C++ through CI; **nothing run in game**. Conversations: the
user's rule of 2026-11-28 (free, V shown idle).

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
set, 10 / 8 a partial one; of every workspot with a set for V, 593 / 565
have one for the base rig, 125 / 104 partly, 551 / 612 none (727 / 685 and
476 / 538 before 2026-12-20, when a base rig listed with no anim set still
counted: 134 / 120 workspots, the boss grabs among them, §13.394).

## The rule, per class

The user, 2026-11-28, for conversations: "free, V shown idle".

<!-- prettier-ignore -->
| The other player's V | What its puppet shows | A guest in the host's moment |
| --- | --- | --- |
| in a workspot with a set for the puppet's rig (a bench, the q101 floor) | plays it on its own graph (`Activities.reds`, `TandemSpot`): seated, lying | plays on from its own V |
| in a workspot whose sets are for other rigs only (the wheelchair, a ripperdoc's chair, q101's bed, shower, crawl, a scene's grab) | hidden (`TandemVisibility` reason `pose`, the game's fade) | watches through the host's eyes: spectating (f), the curtain, held 3 s |
| in its half of a pair with an NPC outside a scene (a boss's grab of it, a takedown: its Activity's `kActivityPaired`) | the pose stream, V's own body in the pair; never hidden, no hold | plays on from its own V |
| in a tier 2 to 4 conversation, no such workspot (tier 4: the scene animates its first-person body) | its own idle, standing (`TandemStory.PausePose`: its graph, not the pose stream); its lines voiced on it | plays on from its own V; a hint (the game's own, the player's binding for `Choice1`) offers the host's eyes for the moment (g), pressed again: back |
| ... and the scene's player actor has a set for the puppet's rig (none in 2.50) | idle, `pose not playable` (nothing plays a scene's animation outside its scene) | as above |
| a tier 5 cutscene | as before | watches (a), as before |
| a vehicle seat | the seat path (`NpcSeat`; the templates carry their vehicle sets) | rides along, as before |
| data that does not load or read, or a puppet whose rig is not read | hidden, `pose data unread` | watches (f) |

- **Watch or hide** (first-person-only workspots): the host's V locked in
  such a pose is the scene's subject, authored for its camera: a guest that
  shares the moment sees it as the host does (BG3's listener sees the
  dialogue's camera). Outside a moment it shares (the host on its own bed at
  home, a guest far away, `spectate = off`, "Stop watching"), the puppet is
  only hidden: the guest plays on. A guest's own V in such a pose is hidden
  on the host's screen the same way (nobody watches a guest).
- **Conversations stay free**: a tier 2 to 4 scene never takes the guest's
  V; the host's body is shown in a natural third-person idle, never posed
  by the first-person animation, never hidden. Watching is the player's
  choice (g): offered while it shares the moment and the place-to-watch
  offer of `scene-replay.md` §6 is not up (both on `Choice1`); kept until it
  presses "Stop watching" or the moment ends.
- **Held** `poses::kPoseHoldUs` (3 s) after a first-person-only pose ends: a
  scene's sections, a workspot's exit into the next, a few seconds of an
  authored pose between two that are not, do not each switch the picture
  (q101_07c goes wheelchair, floor, crawl, bed in a minute).
- While watched (f) the puppet stays hidden: from the host's eyes the
  first-person body's arms are the first-person animation's, which the
  puppet's third-person arms would not match.

## A pair with an NPC

A boss's grab of a V is a pair (`gameRegular1v1FinisherScenario` in
`melee.es`: the boss's workspot and V's, one sync slot); V's half of every
one in the game's data (the animals' boss and Sasquatch, Cerberus front and
back, Kurt's three) has sets for the first-person skeletons only, the base
rigs listed with no anim set (research [`engine/combat.md`](../research/engine/combat.md)
§13.394): no third-person animation of it exists, so the puppet cannot
play it. The pose stream already carries it: V's game reads its V's
full-body pose and retargets it onto the puppet's rig, as for every move
(`players.md`, "Body poses"). So a V in a pair shows by its stream, never
hidden: a gameplay move of V's whole body beside an NPC every game sees,
unlike a camera-authored seat.

- **Its game says it** (`Activities.reds`, `activity::Paired`): our V in
  a workspot whose animation the game says is synchronized
  (`ExtendedWorkspotInfo.playingSyncAnim`), at tier 2 or under, held until
  it leaves that workspot; `kActivityPaired` on its `Activity` (protocol
  55; `activity::Sanitized` keeps it only on a workspot it names).
- **The others show the stream** (`Poses.reds`, `poses::PoseRule`): a
  workspot with the flag is `Body` whatever its sets, never `Workspot` (a
  synchronized half played alone on the puppet would not meet its NPC),
  no first-person verdict, no watch, no hold.
- A scene's pair (q000's corpo grabbing V, tier 3) keeps the rule above:
  the scene's subject, watched or hidden.
- The boss's half on the game that owns the boss: its own grab decided
  there on the puppet's copy of V's hit capsule, the engine's finisher
  playing the boss's half against the puppet (`bosses.md`, "A boss's
  grab"; §13.398); the stream shows V's body in it. Not decided there (no
  capsule, `owner_grab = off`), the grab never meets the puppet (§13.235;
  the victim's game plays both halves with its proxy): the puppet is
  pounded where the victim's game puts it, beside the owner's boss.
- An empty set is no set (`engine/poses.cpp`, `tools/archive/poses.py`):
  until 2026-12-20 both read a rig listed with no anim set as authored,
  so a grab's workspot read as "authored for this body" and the puppet
  tried to play it with nothing for its rig.

## How the plugin knows, at run time

On the game that shows the puppet (`scripts/tandem/Poses.reds`, four times a
second, before `Activities.reds`):

1. **The puppet's rig**: its root animated component's
   (`ResourceRef.GetHash(root.rig)`), looked for on 20 ticks; until it is
   found (or given up) no workspot is read and the rule hears "not read
   yet": read against no rig it would be unreadable (hidden, a fallback).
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
   puppet shows (its body, the workspot, hidden, its own idle); the host's
   first-person-only pose (`HostFirstPerson`) is the spectator's `hostPose`
   (`story::Spectator`, reason (f), `Why::Pose`); the player's choice its
   `chosen` (reason (g), `Why::Chosen`, `Spectate.reds` `Offer`).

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
- **Only a running scene plays a line's lipsync**, an NPC's bark too:
  the game's 1,058 voiceset files are scenes (`base\open_world\voicesets\…\*.scene`,
  a voicetag's `voicesetScenePath`), and the clip reaches a face through
  the scene's per-actor set and its `scnDialogLineEvent`'s animation
  command (§13.184). The guest plays the host V's line on its puppet with
  `DialogLineEvent` (`isPlayer`, the host V's voice: `scene-replay.md`
  §5), the audio system's `gameaudioeventsDialogLine`: sound, no clip.
  Nothing reflected plays a facial clip by name (scripts reach faces only
  through reaction presets). A scene of our own cast with the puppet would
  run the host's scene a second time on the guest, against the authority
  table: not done.
- **The named lever is not an attach**: `Localization_LoadLipsyncs`
  (address hash 1488657506, `0x140356ae4` on 2.50) loads the language's
  lipmap resource into the localization's manager (`+0x180`, `+0x188`),
  called once from `0x1402c92f4`; it puts no clip on an entity (§13.183).
  The scene system's own per-actor attachment is still to find with
  `tools/re`, in game: calling an engine function whose arguments were not
  seen run would risk the player's game.
- **The way a line's clip reaches a face is read on 2.51, not run**
  (§13.331): the scene pushes an `animMixerSlotParams` to the entity's
  animation controller, heard by the face graph's
  `animAnimNode_FacialMixerSlot`, which finds the clip by name in the
  sets attached to it; `entAnimGraphCustomDataEvent` and
  `entSceneAnimSetEvent` reach both steps without a scene. Three layouts
  none of which is reflected, and the set's attach target, are unproven:
  §13.331 lists what a running game must show first (whether the puppet
  has a `faceEnvelope` face component with that node at all). Not built.
- So each V line voiced on a puppet registers `v lipsync` (a fallback,
  an engine limit: its mouth does not follow the line); the scenarios
  where a V speaks declare it (`story-probe-pair`, `soak-host`,
  `soak-guest`, the `pair-listen-*` ones).

## The other branch (seated pose, V face stream)

The in-game agent's "seated pose for scene workspots" gives a puppet a
workspot component, so that `TandemSpot` can play a workspot on it: still
needed, for the workspots authored for the puppet's rig. What this replaces:
trying every workspot on the puppet (a first-person-only one is never tried,
so never a T-pose or a body on the floor), and the "workspot not entered"
fallback for those. Its "V face stream" has no source (above): replaced by
the face generated on the guest from the line.

## The audit tool (`tools/archive/`)

The game's archives read where they are (a local directory, or the game
machine over one ssh session, by byte ranges; nothing is written there);
indexes and decompressed files cached in `~/.cache/tandem/archive`.

- `rdar.py`: archives (RDAR v12: index, segments, dependencies), FNV-1a 64
  path hashes; Kraken through the game's own `oo2ext_7_win64.dll`, copied
  once, run by `oodle.c` under Wine (both from nixpkgs, opt-in:
  `tools/archive/with-oodle.sh` sets `TANDEM_WINE`, `task re:archive`;
  `tools/re/README.md`; until 2026-12-05 `build-oodle.sh` built it with
  the devenv's clang-cl).
  Nothing of Oodle is in the repository.
- `cr2w.py`: CR2W files (names, imports, exports' properties by the RTTI
  dump's types: `tools/re/rtti_dump.py`).
- `scan.py`: every file of the game data archives by root class (scenes,
  workspots, phases, by what they are, not by a path list).
- `names.py`, `crawl.py`: names for path hashes, from the files' imports.
- `sectors.py`: the streaming sectors' placed nodes (class, position;
  `task re:sectors`).
- `poses.py`: the audit, written to `v-poses.tsv` (copied as
  `docs/research/data/v-poses-2.50.tsv`).

## Built, and tested

- Core: `tandem/poses.hpp` (`ForRig`, `PoseRule`), `Spectator` reasons (f)
  and (g); `tests/poses_test.cpp` (the rule against every workspot row of
  the audit, the puppet's verdicts and the hold, a conversation's idle,
  unreadable data, the spectator's (f) and (g)).
- Plugin: `engine/poses.cpp` (RTTI reads, `CheckPoseData`),
  `pose_natives.cpp` (`TandemPoses`).
- Scripts: `Poses.reds`, `Activities.reds` (`Plays`; test `busy workspot
HASH`), `Spectate.reds` (`hostPose`, the offer, test `story
spectate choose`), `Scenes.reds` (the place offer, `v lipsync`).
- Mock player: `--activity-workspot PATH` (`--activity-paired yes`: in a
  pair), the story's `activity workspot
PATH.workspot`.
- Degradations: `pose data` (state), `pose data unread`, `pose not
playable`, `v lipsync` (fallbacks).
- Scenarios: `fpp-pose-wheelchair` (hidden), `fpp-pose-floor` (played), `fpp-pose-grab` (a pair: the stream, not run),
  `fpp-pose-conversation` (a vanilla scene at tier 4: idle, free, the
  offer, (g) chosen and left, a V line; it was `fpp-pose-cinematic`, a
  forced watch, before the conversation rule), and on two games `pair-fpp-pose`
  (`TANDEM_PARTNER`, screenshot pairs).

## In-game checks

1. `fpp-pose-wheelchair`: `poses: player N's puppet animates rig R` (R the
   base rig's hash: 10037276762472186253 for the woman's), the workspot
   first person only, the puppet faded out, back after.
2. `fpp-pose-conversation`: the scene and its four body sets load on the
   guest (`poses: scene …: 4 body set(s) …, 4 read: first person only`),
   the puppet idles standing, the hint shows the player's binding, (g)
   watched and left.
3. `pair-fpp-pose` on two instances: the screenshot pairs.
4. A real q101_07c on two games: the guest watches the wheelchair and the
   bed through the host's eyes, sees the host lie on the floor, never a
   body posed wrong; in its talks the host stands idle and the guest walks.
5. The face: a line of the host's V (`fpp-pose-conversation`): the
   puppet's mouth is expected still (above). If it moves, `v lipsync`
   goes: remove its fallback.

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
