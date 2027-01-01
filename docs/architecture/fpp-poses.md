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
counted: 134 / 120 workspots, the boss grabs among them, §13.412).

## The rule, per class

The user, 2026-11-28, for conversations: "free, V shown idle".

<!-- prettier-ignore -->
| The other player's V | What its puppet shows | A guest in the host's moment |
| --- | --- | --- |
| in a workspot with a set for the puppet's rig (a bench, the q101 floor) | plays it on its own graph (`Activities.reds`, `TandemSpot`): seated, lying | plays on from its own V |
| in a workspot whose sets are for other rigs only (the wheelchair, a ripperdoc's chair, q101's bed, shower, crawl, a scene's grab) | hidden (`TandemVisibility` reason `pose`, the game's fade) | watches through the host's eyes: spectating (f), the curtain, held 3 s |
| in its half of a pair with an NPC outside a scene (a boss's grab of it, a takedown: its Activity's `kActivityPaired`) | the pose stream, V's own body in the pair; never hidden, no hold | plays on from its own V |
| in a tier 2 to 4 conversation, no such workspot (tier 4: the scene animates its first-person body), or a scene's animation on it at any tier (its game's flag: 47 scenes at tier 3, q105's dollhouse) | its own idle, standing (`TandemStory.PausePose`: its graph, not the pose stream); its lines voiced on it | plays on from its own V; a hint (the game's own, the player's binding for `Choice1`) offers the host's eyes for the moment (g), pressed again: back |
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
- **Hidden only while watched** (the user, 2026-12-31; not run in game):
  whoever does not look through its eyes ("Stop watching", far away, a
  guest's own pose) sees the puppet in the pose stream, V's own body retargeted,
  lying or sitting as V does. Idle there (0.5.2 to 0.5.6), the host stood up
  through Judy's chair (the user, 2027-01-01). The table's "hidden" and the
  line above read so.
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
§13.412): no third-person animation of it exists, so the puppet cannot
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
  grab"; §13.413); the stream shows V's body in it. Not decided there (no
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
4. **A scene's animation on that V outside a workspot**, at any tier (47
   scenes animate the player at tier 3, q105's dollhouse among them,
   §13.183): its own game says so, `PlayerState::flags` bit 10
   (`movement::kMoveSceneAnim`, protocol 55). There only the player state
   machine knows it (`StateGameScriptInterface.IsSceneAnimationActive`,
   which vanilla asks in its ForceIdle state's checks: wrapped in
   `Movement.reds`, the time stored by `TandemNative.SceneAnimationSeen`,
   sent while said within 0.3 s, so a forced way out ends it too).
   `TandemPoses.PoseUpdate` reads it from the drawn state (bit 64 of its
   answer, the log's `a scene's animation plays on its V`): the puppet idles
   as at tier 4, its body placed freely (`Platform`: the scene places V).
5. `poses::PoseRule` (`core/include/tandem/poses.hpp`) decides what the
   puppet shows (its body, the workspot, hidden, its own idle); the host's
   first-person-only pose (`HostFirstPerson`) is the spectator's `hostPose`
   (`story::Spectator`, reason (f), `Why::Pose`); the player's choice its
   `chosen` (reason (g), `Why::Chosen`, `Spectate.reds` `Offer`).

No new message: the workspot's hash is in `Activity`, the tier in
`StoryState`, the scene in `SceneState`, a scene's animation in
`PlayerState`'s flags. The data is the guest's own copy of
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
- **A running scene plays a line's lipsync**, an NPC's bark too (the
  game's 1,058 voiceset files are scenes, `base\open_world\voicesets\…\*.scene`,
  a voicetag's `voicesetScenePath`), through its per-actor set and its
  `scnDialogLineEvent`'s animation command (§13.184, §13.331);
  the guest voices the host V's line on its puppet with
  `DialogLineEvent` (`isPlayer`, the host V's voice: `scene-replay.md`
  §5), the audio system's: sound, no clip. A scene of our own cast with
  the puppet would run the host's scene a second time on the guest,
  against the authority table: not done.
- **Built: the line's own clip, without a scene** (`engine/lipsync.cpp`,
  core `tandem/lipsync.hpp`, feature `lipsync`; research §13.331,
  §13.403; seen on a man's V in `lipsync-host-line`'s stills of
  2026-12-21: mouth shut, open, shut; a woman's V not looked at yet).
  Where a V's line is voiced on its puppet
  (`Scenes.reds` `OnVoice`, `Listen.reds` `Voice`), the script calls
  `TandemStory.LipsyncSpeak` (the puppet, the line's string id, its
  owner, its voice tone, how far into the line, the voice-over
  language, whether it has a clip to look for, its length); the
  plugin, on the game thread, each frame:
  1. loads the line's scene (the host's `SceneState.scene`, or the
     owner's `ListenScene`: `listen::Board::SceneOf`) and reads, by RTTI
     name, the line in its screenplay (`screenplayStore.lines`: its
     speaker, `maleLipsyncAnimationName`, `femaleLipsyncAnimationName`,
     `m_`/`f_<locstring id in hex>`), the speaker's player actor
     (`voicetagId`);
  2. takes the voice language's set from its lipmap
     (`base\localization\<code>.lipmap`: scene, voicetag); the English
     set the scene itself names is in no archive;
  3. loads the set, finds the clip in it (the speaker's voice tone's
     first, not its body's: `lipsync::SpeakingVoice`, `lipsync::FemaleFirst`)
     and its length, and checks that the puppet
     has a face: an animated component on the set's rig, else its
     `face_rig` (the engine's scenes take the face by its rig's first
     track, never the set's rig; V's male sets are on
     `h0_001_ma_c__player_skeleton.rig`, the cutscene body's face rig in
     V's look on another, `09794359893873af`, listed twice:
     `lipsync-host-line`, 2026-12-21; whether the clip moves that face is
     the in-game check, its screenshot);
  4. attaches the set (`entSceneAnimSetEvent`, add: every animated
     component of the puppet takes it), then each frame queues an
     `entAnimGraphCustomDataEvent` whose `animMixerSlotParams` names the
     clip at the line's time (`lipsync::ClipTime`), which the face
     graph's `animAnimNode_FacialMixerSlot` plays in its lipsync slot for
     that frame; at the clip's end (`lipsync::Plays`), the line's voice
     stopped (`LipsyncStop`) or the puppet gone, the set is detached (the
     same event, remove) and the mouth is the face graph's again.
- **A line without its own clip moves the mouth plainly** (`Step::Plain`,
  `Move`; core `lipsync::PlainPlays`, `PlainClipTime`; 2026-12-24, not run
  in game: `lipsync-woman`): another clip of V's, there and back between a
  tenth and nine tenths of it, for the line's own length and stopped with
  its voice. The clip is the longest of the first of V's sets (at most 8,
  by V's voicetag, in the voice language's lipmap, else the English one)
  that has one of 2 s, begun at the line's own place in it
  (`PlainStart`). Not these words, only a mouth that talks. **The most
  common case**: of V's 19,216 voiced lines 5,051 have a clip in the
  English sets, 14,165 none (§13.496). For: V's
  barks (`lipsync::HasClip`: no scene is said with them), a line the game
  made no clip for, and a line whose clip could not be had.
- **No movement for a line only heard**: a thought, a radio's or a
  screen's, as its scene marks it (`lipsync::SaidAloud`); a bark's scene is
  not known, so it moves.
- Of these only the last registers `v lipsync` with its reason
  (the scene not known or not loaded, the voice language's lipmap or set
  not loaded: `lipsync::SaysPlain`, `NoSet`), as does a line that moves nothing (the feature
  off, no face, no clip to stand in):
  the scenarios whose mock lines are not a scene's (`scene-replay`,
  `story-probe-pair`, `soak-host`, `soak-guest`, the `pair-listen-*`
  ones) declare it; `lipsync-host-line` plays a real one and refuses it.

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
spectate choose`), `Scenes.reds` (the place offer, `LipsyncSpeak`).
- V's face: `engine/lipsync.cpp`, core `tandem/lipsync.hpp`,
  `TandemStory.LipsyncSpeak`/`LipsyncStop` (`story_natives.cpp`).
- Mock player: `--activity-workspot PATH` (`--activity-paired yes`: in a
  pair), the story's `activity workspot
PATH.workspot`, `--scene-anim FROM-TO` (the flag in its states).
- Degradations: `pose data` (state), `pose data unread`, `pose not
playable`, `v lipsync` (fallbacks); `lipsync` (state, the engine feature).
- Scenarios: `fpp-pose-wheelchair` (hidden), `fpp-pose-floor` (played), `fpp-pose-grab` (a pair: the stream, not run),
  `fpp-pose-conversation` (a vanilla scene at tier 4: idle, free, the
  offer, (g) chosen and left, a V line; it was `fpp-pose-cinematic`, a
  forced watch, before the conversation rule), `fpp-pose-scene-anim` (the
  host's flag: idle, then its own body), `lipsync-host-line` (a real V
  line of q105's holocall, its clip played),
  `lipsync-woman` (the same on a woman's V, then two barks moved plainly,
  the second cut, and a thought, which moves nothing), and on two games
  `pair-fpp-pose` (`TANDEM_PARTNER`, screenshot pairs).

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
5. The face: `lipsync-host-line` (`lipsync: line 14CAC22F732B6000 plays
on …`, no `v lipsync`); on two games, the puppet's mouth moves with the
   host V's line, and stops at its end. Not yet seen: whether the set's
   rig is the puppet's face's for both bodies (a woman's V), and a voice
   language other than English (its lipmap's key, research §13.403).

## Open

- Workspots of the base game outside `ep1_2_gamedata.archive`: the scan
  reads the game data archives; a workspot elsewhere is read at run time
  all the same, only the audit misses it.
- A scene's animation on V outside a workspot (step 4): built
  (2026-12-20), not run in game (`fpp-pose-scene-anim` against the mock;
  a real tier-3 scene, q105's dollhouse, on two games). That the ForceIdle
  checks run while a scene animates V is read from the scripts, not seen.
- The puppet hidden while watched: whether showing its body in the host's
  view reads better for some poses is to see in game.
