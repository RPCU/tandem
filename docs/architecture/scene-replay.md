# Scene replay: a guest watches the host's story scenes

A guest standing next to the host in a story scene should see and hear it
as if it were there: the actors move as the scene moves them, speak with
their voices in the guest's language, Johnny comes and goes with his
glitch. Before this, a guest got the journal, calls, subtitles and choice
hubs, and saw the scene's NPCs as proxies that walk and idle.

Engine facts and their sources: [`research/scene-replay.md`](../research/scene-replay.md)
(read offline on 2.50; tags there). Earlier notes: `research/coop-scenes.md`,
`research/coop-quests-design.md` §2.5, `research/pose-streaming.md`.

**State (2026-11-20)**: designed, built through the protocol, the core
logic, the plugin, the scripts and the mock player; tested without the
game (loopback). **Nothing is verified in game.** It is on by default
(`dist/tandem.ini` `scene_replay = on`; faces and other rigs: `scene_rigs`);
`scene_replay = off` turns it off. The second part (props, the watch
camera, the budget, faces and other rigs) was merged without waiting for
CI: its C++ has not been compiled by its author.

## Contents

1. [The decision](#1-the-decision)
2. [What travels](#2-what-travels)
3. [The host's side](#3-the-hosts-side)
4. [The guest's side](#4-the-guests-side)
5. [Voice and subtitles](#5-voice-and-subtitles)
6. [The guest's own V](#6-the-guests-own-v)
7. [Johnny](#7-johnny)
8. [When things go wrong](#8-when-things-go-wrong)
9. [What is built, and where](#9-what-is-built-and-where)
10. [Tests](#10-tests)
11. [In-game checks, and the scenarios](#11-in-game-checks-and-the-scenarios)
12. [Not built, and what would unblock it](#12-not-built-and-what-would-unblock-it)
13. [Risks](#13-risks)
14. [Listen in when near](#14-listen-in-when-near)

## 1. The decision

Two ways were weighed.

**(a) The guest's game plays the same scene resource, as a spectator**,
driven by the host's scene state, its actors bound to the proxies, the
host's V played by the host's puppet, with no quest effect.

**(b) The host says what its scene shows** (who acts, each actor's pose,
each voiced line, where it is staged) **and the guest shows it on its
proxies.**

(a) would be the more native one: everything a scene does, for free. The
evidence is against building it (research file §8):

- a scene resource carries the story's logic, not only its picture: quest
  nodes embedded in the graph (`scnQuestNode`), sockets fired from the
  timeline, mounts, equipment, spawns. Playing it plays them, on a guest
  whose story is frozen so that this never happens;
- the scene's V is the local player (`scnPlayerActorDef`): the guest's own
  V would be seated, animated and camera-locked as the host's. The one
  alternative in the data, "network player N", is a leftover of CDPR's
  cancelled multiplayer with no proof it runs;
- the scene finds or spawns its own actors; no plan accepts "this proxy".
  Found actors are the guest's own hidden copies, spawned ones a second
  set: two copies of one scene, the failure principle 1 exists to prevent;
- nothing reflected starts a scene outside a quest phase (Codeware's
  `QuestsSystem.ExecuteNode` on a built scene node is the only lead,
  unproven), and nothing sets a running scene's section or time: joining
  mid-scene or following a skip would need the scene system's insides
  (0x10d0 bytes the SDK knows nothing of);
- none of it can be tried without the game.

Four unknowns, each enough to sink it, and a failure mode that breaks the
guest's own story. **(b) is built.** Each of its parts exists by name or is
a hook tandem already has and has verified:

- bodies: the pose stream that already draws a remote V on its puppet,
  from an NPC of the host's game to its proxy (the same rig on both sides,
  no retargeting);
- voice: the game's own dialog line event, queued on the proxy with the
  line's string id (the same id in every copy of the game, each with its
  own language's recording);
- the rest is bookkeeping the session already does for the story.

Faces (the face rig's pose, streamed: §5, "Faces, and bodies on other
rigs") and props (§3, §4) were added on 2026-11-20; what is still missing
is in §12. (a) stays a research spike (research
file §9, last item), worth a look only for scenes with no V in them.

The authority table's row is unchanged: _quests: facts, journal, phases,
scenes — host; followed, never run on their own_.

## 2. What travels

Four messages, appended to the protocol (no version bump); all host to
guests. The first three are story messages (`proto::IsStory`): one path
through `Endpoint::SendStory`, kept by `story::Record` for late joiners,
reliable and ordered.

<!-- prettier-ignore -->
| Message | Channel | When | Carries |
| --- | --- | --- | --- |
| `SceneState` | Event | on every change | the scene's resource path hash (0: none), its `play` number, host clock at its time 0, rate (fast-forward), the host's tier, flags, the staging area |
| `SceneCast` | Event | whole, on every change | `play`, the actors: `NpcId` and flags (ghost, hidden, posed) |
| `SceneLine` | Event | a line begins, or is cut | `play`, the line's string id, the speaker (`NpcId` or `PlayerId`), host clock when it began, its length, flags (cut, holocall, bark) |
| `ActorPose` | State | ≤ 30 Hz per actor, unreliable | `NpcId`, seq, host-clock time, the body pose (a `PoseState`: 68 rotations of 6 bytes and the hips, 431 bytes) |
| `SceneCamera` | State | every frame of a cutscene, paced | `play`, seq, host-clock time, the active camera's position, orientation (5 bytes), field of view, a cut flag; 39 bytes, never kept |
| `SceneProp` | Event | a prop is held, changes hands, goes | `play`, the prop's number in the play, the item's TweakDB id, its holder (`NpcId` or `PlayerId`), flags (gone, left hand); a story message, 26 bytes |
| `ScenePlace` | Event | a prop is set down, moves, goes | `play`, the prop's number, its entity template's path hash, its appearance, position, orientation, flags (gone); a story message, 53 bytes |
| `RigTracks` | State | with a face's `RigPose`, paced | `NpcId`, rig part, seq, host-clock time, the hash and count of the rig's float tracks, the tracks that moved (4 bytes each) |
| `SceneSection` | Event | the host's scene entered a section | `play`, the section's CName hash, host clock when it entered; a story message, kept (the latest) |
| `SceneGrip` | Event | after a held prop's `SceneProp`, again when it moved 1 cm or 0.05 rad in the hand | `play`, the prop's number, the item's position and orientation against the hand's slot (within 0.5 m); a story message, kept with its prop |
| `SceneLook` | Event | the host's quest began a fade | `play`, host clock when it began, out or in, its RGBA, its seconds (at most 30); a story message, kept (the latest); never in a private scene |

- `play` counts the host's scenes in a session. A scene played again is
  another play; a cast or a line names its play, so what belongs to a scene
  that is over is void wherever it arrives.
- A scene's line the host shows while no scene is announced waits for the
  next sample (4 a second, `scene::kLineHoldUs` at most): the scene it opens
  is announced first and the line carries its play. With no scene holding
  the host's V, a V's line is its bark (`kVoiceOverhead`): no scene is
  said with it, so its guest looks for no lipsync clip (`lipsync::HasClip`)
  and moves the mouth plainly (`fpp-poses.md`, "V's face"). Sent at once, a V's line before its scene's
  announcement went outside any scene (pair-same-spot 2026-12-21: `v
lipsync`, "its scene is not known here").
- Times are host-clock microseconds (`uint64_t`): a guest that hears of a
  scene or a line late knows how far in it is.
- `SceneState.section` stays 0: the section travels in `SceneSection`
  (protocol 56), a message of its own, so that recorded sessions (golden
  traces) still decode. The last three rows are protocol 56.
- The staging area is the middle of the host's V and the actors that show,
  the distance of the farthest from it, and the way the host's V faces it.
- Cost: bounded. The scene's streams (each actor's body, the camera)
  share **80 kbit/s** on a guest's link (`scene::kSceneBytesPerSecond`,
  10000 bytes a second with 12 a message, 22 kbit/s before the 256 budget;
  `scene_kbps` in `tandem.ini`
  raises it on a good link), split by `scene::Pacer` in the host's
  `Endpoint`: every stream it can serve gets a frame at least every 0.5 s,
  the rest of the budget goes by weight (camera 3; a body 1 within 15 m of
  the nearest other V, 0.5 to 40 m, 0.25 beyond), none faster than 30 a
  second. A stream that would not get its 0.5 s is not sent at all, the
  least weighted first: its actor keeps its own animation. On the wire a
  body is an `ActorFrame` (the `PoseFrame` coding, a key every 2 s, bones
  within 0.006 rad of the key's kept: about 110 bytes against 431); the
  guest's game hears whole `ActorPose`s. With three actors near and a
  camera: about 4 poses a second each and 14 views (computed; the budget
  test's row measures the link). A guest draws a body one pose interval
  in the past, between two poses. `scene_replay = noposes` leaves the
  poses out.

## 3. The host's side

`scripts/tandem/Scenes.reds` (`HostTick`, four times a second) and
`scene::Stage` (`core/src/scene.cpp`):

- **A scene plays** when the host's V is in one (`IsEntityInScene` on V,
  or tier 3 and up) and it holds V (tier 2 and up) or has an actor: at
  tier 1 (free play) the scene system counts V in many a quest's
  background scene (the test save's field: for minutes), with nobody to
  replay (`scene::Stage`; the test scene too needs an actor at tier 1).
  Which one: the scene whose quest node ran in the last 3 s (the hook
  scene privacy already uses, `engine/scenes.cpp`); a scene with no node
  seen is announced all the same, with no name (`kUnnamedScene`, 0x1).
  The name stays the play's: a sample with none goes on with it, a play
  with none takes the first one seen (a change, same play); only another
  name is another play.
  A scene whose class is not known yet (`HostSample::classPending`,
  `Scenes.reds`: the classifier names no scene, a conversation's first
  node can come seconds after it holds V) is held off up to 2.5 s
  (`scene::kClassWaitUs`), its lines held with it, then announced as
  begun at its first sample: the guest starts it that many seconds in and
  seeks into a line still running. A scene classified before in the
  game's run is known at once. Viktor's conversation was staged to a guest
  as the host's story scene for its first 2.4 s (pair-listen-host
  2026-12-22).
- **Private scenes are never announced**: when the story script holds the
  scene private (`kStoryPrivate`), or its class says so at any tier
  (`TandemStory.SceneClass() >= 2`), the stage gets `isPrivate`: no state,
  no cast, no pose (the net thread drops actor poses while private), no
  line. A scene that turns private while watched ends for the guests. A
  minor one (class 2) is not the story stage's either: the players near
  listen in on it, the host's as any game's (§14).
- **Its actors** are the NPCs the host shares that the scene system says
  are in a scene, within 100 m of V (16 at most; the far ones' poses come
  less often: §2, cost). One with a `gamePhantomEntityComponent`
  is a ghost (Johnny), hidden unless a workspot holds it.
- **Their bodies**: each actor is bound as a pose source
  (`engine/posestream.cpp`): read after its entity's animation job, 30
  times a second, sent as `ActorPose`.
- **Lines**: the host's subtitle listener (`Dialogue.reds`) already sees
  every line shown. It now also says whose voice it is: the speaker's
  `NpcId` or the host's own `PlayerId`, when it began, how long it is. A
  subtitle hidden before its end is a cut. A line whose speaker is an NPC
  the host does not share is not voiced (nobody a guest could hear it
  from), unless it is a holocall.
- **Props** (`HostProps`): what the actors hold. Two sources, both by name:
  an item in an actor's `AttachmentSlots.WeaponLeft` (the right hand
  already travels with `NpcAnims`); and an item entity (`gameItemObject`)
  that attached while the scene plays (Codeware's `Entity/Attach`, queued
  only: `TandemStreamKind.Prop`), that the scene system says is in a scene,
  within 1.5 m of an actor or of our V and not already in that body's hand
  slots: held by the nearest, right hand unless only the right is taken.
  When that body's hand slots can be read (`SlotComponent.GetSlotTransform`,
  `RightHand` / `LeftHand`), the item must also be within 0.35 m of one.
  `scene::Stage` numbers each (the same number while it changes hands) and
  says what changed; a prop no longer seen is gone.
- **Props nobody holds** (a glass set on a table, a dropped gun): such an
  item entity of the scene at no hand is announced where it is
  (`ScenePlace`: its template, `Entity.GetTemplatePath` of Codeware, as a
  path hash; its appearance; its transform), said again when it moved 3 cm
  or 0.05 rad (at most twice a second), gone when it is no longer seen or
  someone holds it (then it is a `SceneProp`, another number).
- **Grip** (`HostGrip`): where a prop held at a hand sits against that
  hand's slot (`SlotComponent.GetSlotTransform`, `RightHand` or
  `LeftHand` as the prop is said to be in; the item entity's world
  transform), `scene::GripOf` in the plugin; said after the prop
  (`SceneGrip`), again once it moved 1 cm or 0.05 rad in the hand; farther
  than 0.5 m is no grip. An item in an actor's `WeaponLeft` slot has none
  (the game's attachment puts it there on both games).
- **Sections** (`engine/scenelook.cpp`): a listener of ours is registered
  with the scene system for the scene playing (by its resource path, the
  one the quest node named; an unnamed scene has none) and let go when it
  ends or another plays. The scene system hands it the instance's section
  events (entered, left: research `story.md` §13.415); each is queued, and
  the next sample takes the last section entered with its time (`SceneSection`,
  once per section). A section entered before the listener was there (the
  node seen a sample late) is not heard: the next one is.
- **Fades** (`engine/scenelook.cpp`): the quest hook sees a quest phase's
  `questSetFadeInOut_NodeType` run (by RTTI: colour, seconds, in or out),
  queued; a sample within 2 s says it (`SceneLook`, the latest fade with
  its host time) while a scene is announced. A scene's own embedded quest
  nodes are not seen by the hook (§13.164).
- **Changes only**: the stage says a staging area again only when it moved
  0.75 m and at most twice a second; the cast when it differs; the rest at
  once (fast-forward, a hub holding the scene's time, the tier).
- **The end**: no scene any more. It is an interruption when someone was
  still speaking.

## 4. The guest's side

The plugin turns the host's messages into cues (`scene::Replay`, tested
without the game); the script applies them (`Scenes.reds`):

<!-- prettier-ignore -->
| Cue | The guest's game |
| --- | --- |
| a scene begins | notes it (and how long it has played); the watch offer is armed |
| it changed | staging, tier, flags; a fast-forward stops the voices |
| an NPC acts | once its proxy is ready, binds the proxy's root graph instance to that NPC's pose stream; a ghost is shown or hidden with its effect |
| it no longer does | unbinds it: the proxy's own animation again |
| a line begins | queues the dialog line event on the speaker (the proxy, the host's puppet, or our own V for a holocall), from the right second |
| a line stops | queues the stop event |
| a prop is held | once the holder's body is there (an actor's proxy, a player's puppet), the item goes in its hand slot (`TandemWeapons.Hold`) |
| a prop's grip is said | once the item is in the hand: its root component (the placed component bound to none of its own, Codeware's `parentTransform`) gets the local transform that puts the item where the host's sits against the same hand slot (`scene::GripLocal`: local · now⁻¹ · wanted), checked on the ticks after (2 cm, `scene::GripCheck`): undone since (another item of the record in the hand, the holder's own weapon back; its local transform no longer the one set, `scene::GripKept`) set again, 3 sets at most; ours in place but the item read elsewhere (its world transform a frame behind a moving hand) read again, 4 reads, never set on top of a stale reading (soak-guest 2026-12-21: 0.133029 m off before and after a set, and 0.0898 then 0.1568 on a holder of its own animation); not taken then: `scene grip` (a fallback) |
| a prop is gone | out of that hand, if it is still what the hand holds; every prop goes before the scene's end releases the actors. On the tick, not at the event (`Scenes.reds` `LetGo`): a scene that hands over to the next ends and begins in one batch, and an actor, a held or a set-down prop in both stays as it is |
| a prop is set down | spawned from the same template and appearance where the host says (Codeware's dynamic entities); moved there when it moves |
| it is taken away | that entity deleted; the scene's end deletes every one |
| a section is entered | logged with how long ago (`cmd story scene report`: the section and its seconds) |
| a fade begins | while the watch camera is live, a full-screen rectangle of its colour on the HUD layer (`SceneLook.reds`), its opacity from `scene::LookAt` each frame: a fade-out from clear to its colour over its seconds, held at most 10 s after (no fade-in came), a fade-in back; taken off with the camera |
| the scene is over | every actor released, the offer closed |

- A proxy keeps everything it had: its place still comes from the host's
  NPC states, its animation graph still runs with the host's states and
  workspot (`NpcAnims.reds`: footsteps, its sounds). The pose is written
  over the graph's result where the engine commits it, so the proxy's own
  deformation and face graphs follow, exactly as for a remote V.
- The pose is drawn as far in the past as the proxy's position (the same
  track delay), so body and place stay in step.
- **A stream that stops is not a frozen actor**: with no pose for 1 s
  (the scene is over, the host is gone, the actor's body is not one the
  stream knows) the write does nothing and the proxy shows its own
  animation, whether or not the script has unbound it yet.
- A proxy whose body is rebuilt (streamed out and back, a fast travel) is
  bound again on the next tick: the cast names NPCs, not entities.
- The host's V is not in the cast: its puppet already shows its pose, or
  is hidden in a pose with no animation for its rig (a first-person
  cinematic, a first-person-only workspot: [`fpp-poses.md`](fpp-poses.md)).
- While a prop is in a proxy's hands `NpcAnims` leaves its right hand alone
  (`TandemStory.SceneHolds`): the host's animation state says "no weapon".

## 5. Voice and subtitles

- **The voice is the guest's own**: `DialogLineEvent` (Codeware's name for
  `gameaudioeventsDialogLine`) with the line's string id, queued on the
  speaker's entity. The guest's game looks the id up in its own language's
  voice-over map: the guest hears the line in its language, from the
  proxy's place. Expression: spoken; phone for a holocall (queued on our
  own V); inner dialog for a ghost (Johnny is heard in the head, as the
  host hears him).
- **In sync with the subtitle**: the host sends the subtitle, then the
  voice, in one tick on one ordered channel; the guest shows one and plays
  the other in the same frame.
- **A guest arriving mid-line** hears it from where it is: `seekTime` is
  host clock minus the line's start. Less than 0.25 s in: from the start
  (the network's delay is not worth a seek). Less than 0.35 s left: not
  played.
- **One voice per speaker**: a speaker's new line stops its earlier one.
- **The story's scene keeps its class** while it holds the host's V
  (`listen::ClassHold`): a street vendor's talk driven past in the Delamain took
  it over, the moment ended and the guest stood on the road (3 rides of 3,
  2027-01-02; mended, not run in game since).
- **Eyes that ride** (`kCameraRides`): in a vehicle the host's view is said in that
  vehicle's axes and put in the guest's copy of it, at the place that copy is put
  this frame (`Runtime::CarNow`; one with no stream of its own: `scene::RideLens`,
  ahead by the frames the last picture shows it trailing). The log says every 300
  frames how far it sat (`RideFit`). The host's body is out of the picture there
  (`HideHost`): its back filled it in one picture of three (The Heist, 2027-01-02).
- **Out of earshot** (12 m from the speaker, 40 m until 2027-01-01; a holocall:
  who listens to the host's calls): not played, as its subtitle is not shown
  (8 m from the host, 15 and 25 m before).
- **Mutes let go** (`SoundMix.reds`, research presence.md §13.643): the sound
  bank silences every voice and effect under a loading screen. The engine's
  own release is posted again after a travel of ours, as the host's camera is
  taken and with a line at most once a minute, never under a menu or a travel
  of ours [unverified: a guest heard neither, 2027-01-01]. Each line logs
  `sound: the line's speaker is …` (its distance from our V and from the
  view) and, at its end, `sound: the sound engine ended the line after N s`:
  played, heard or not.
- **No double subtitles.** Today's subtitle is the host's text, written on
  the guest's subtitle board. If the voice event makes the guest's game
  show the line itself (unknown until tested), there would be two. So the
  mirrored line is shown under a stand-in id (`TandemStory.StandInLine`),
  and the guest listens to its own board: a line arriving there under the
  real id of one we mirrored is the game's own, in the guest's language;
  ours is hidden at once, and a mirrored line the game already showed is
  not shown. Whichever way the engine behaves, a line is on screen once,
  and the guest's own language wins when the game provides it.
- A V's line (`speakerPlayer`) is queued on that player's puppet with
  `isPlayer`, in the recording of that V's voice tone, chosen at its
  creation apart from its body (`IsBrainGenderMale`, sent in its look:
  `Appearance.voice`, protocol 55). `TandemNative.RemoteVoice` answers it
  (`lipsync::SpeakingVoice`: the look's voice tone, else the look's body,
  else the session roster's body; 1 female, 2 male), written into the
  event's `audioDialogLineEventData.gender` (`TandemStory.VoiceGender`: the
  Int32 Codeware adds to the RTTI, found by name and type; absent, the
  game picks, logged once) and given to its puppet's lipsync (its clip of
  that voice first: `fpp-poses.md`, "V's face"). Its values are taken to
  be `locVoiceTagGender`'s (male 1, female 2) [inferred];
  `scene_voice_gender = swapped` flips them, `off` leaves the game's
  pick.

### Faces, and bodies on other rigs

`scene_rigs = on`, the default (not yet run in game; it adds work on the
animation job threads; `off` turns it off, and a layout or rig mismatch
turns it off by itself, logged).

- **What is copied**: the pose a graph instance hands over at its commit,
  whole rig, local space, by bone index. For a face that is the entity's
  `face_rig` animated component, whose graph turns the facial tracks
  (lipsync, expressions) into its joints (about 290); for an actor whose
  skeleton lacks the humanoid body's bones (a drone, a robot) it is the
  `root` component. The host's NPC and its proxy are the same record and
  appearance, so the same rig resource: the stream names the rig (the hash
  of its bone names, and their count) and a proxy on another rig takes
  nothing.
- **Host**: the faces of the actors that speak a line of the scene now
  (`scene::Stage::Speakers`, half a second past the line, three at most),
  and the root rig of every actor whose body the humanoid stream could not
  map, are read at that instance's commit, 25 times a second at most
  (`engine/posestream.cpp`, `ReadRig`). `Root` and `Trajectory` are never
  said.
- **On the wire** (`rig::Encoder` inside `Endpoint::SendRigPose`): each
  bone against the rig's reference pose. A frame says the bones furthest
  from what was last said of them (over 0.4 mm or 0.01 rad), the largest
  first, within a tenth of a second of the stream's share (40 to 240
  bytes), then three bones in turn whatever they do, so a lost frame heals
  (a 290-joint face: within 10 s at 10 frames a second). No keys, no
  acknowledgements. A face weighs 2 in the scene's budget.
- **Guest**: every actor's proxy has its face bound (and its root, for a
  body on another rig); at that instance's commit the bones the host moved
  are written over the rig's own (`rig::Track`: each goes to where the
  host put it with a 60 ms time constant; a bone the host put back at rest
  blends back to the rig's own animation and is let go). No frame for 2 s:
  nothing is written.
- **Not the host's V**: its first-person body has no head and no face
  rig, so its game animates no face to copy; V's face is made on the
  guest from the line's own lipsync clip ([`fpp-poses.md`](fpp-poses.md),
  "V's face").
- **What it costs in fidelity**: within the 22 kbit/s of before a face got 5
  to 10 small frames a second (the jaw and the widest lip moves followed, fine
  shapes lagged); the default is 80 since 2026-11-23. `scene_kbps` raises it.
- **Float tracks** (wrinkle maps, pupils, blinks, the lipsync envelope: a
  face rig's `trackNames`, about 427 on an NPC): read and written at the
  same commit, beside the bones, from the sampled pose's track pointer
  (`[sampled+0x38]`, count at `+0x0C`, read from the code:
  `engine/animation.md` §13.3). **Layout
  check**: the first full sampled face decides for the session: its track
  count is its rig's, the pointer is one, every value a finite number
  under 64; anything else turns face tracks off, logged
  (`pose stream: a sampled face has N float tracks …`). On the wire
  (`RigTracks`, `rig::TrackEncoder`): each track that moved over 0.004
  since last said, the largest first, as an index and an int16 of 1/4096,
  within a tenth of a second of the stream's share, and three in turn; its
  own stream in the budget, weight 1. Guest (`rig::TrackSet`): the same
  60 ms blend; a track said at its reference value goes back to the rig's
  own and is let go. Written before the bones: a face that solves its
  joints from the tracks after the commit follows them.

## 6. The guest's own V

It is not an actor. It stands free, weapons lowered near a tier 3+ scene
and invulnerable near a tier 4+ one, as before (`Story.reds`,
`UpdateHolds`).

- **A place to watch from.** A staged scene the host cannot walk away from
  (tier 3 and up), our V within 60 m but not at it (more than 4 m beyond
  its actors): a notice, once per scene, "NAME is in a scene", and a
  "Watch the scene" hint on the phone key (the player's own binding,
  `strings.md`). On accept (`Scenes.reds`, `Watch`; `scene::WatchSpot`):
  a spot on a ring 1.6 m beyond the actors (2.2 to 7 m from the middle),
  on the host's side of the scene but at least 25° off its line of sight
  to the actors, first within 80° of it, at least 1.1 m from every actor,
  the host and the other players' puppets, the nearest such spot to where
  our V stands. It must be ground a character can stand on (the
  navigation system's query within 0.75 m), or nothing happens: never into
  a wall. Our V is put there facing the scene. No spot: it stays where it
  is. Far away (over 100 m) the existing offer to join still applies. Not
  offered to a V in a vehicle, nor taken by one seated in a vehicle or a
  workspot (`TandemScenes.Seated`): a seat holds against the teleport
  (2026-12-15, read offline).
- **Never through an actor.** The actors go where the host's scene puts
  them, and may walk into where our V stands. While a scene is on, five
  times a second: if our V is within 0.45 m of an actor's proxy, it takes
  a step of at most 12 cm out, the short way (`scene::KeepOut`), until
  clear. Below the distance at which the game's own collision already
  keeps a walking V out, so it never fights the player's own steps. The
  step lands on ground a character stands on (the navigation system's
  query within 0.3 m) or is not taken: never into a wall (2026-12-16,
  read offline). Never
  a seated V (a car, a ride along beside an NPC driver, a workspot): the
  step fought the mount every check before 2026-12-15.
- **The watch camera.** A full cutscene (tier 5) is a scene camera's
  picture, not V's eyes. While the host's V is in tier 5 in a scene it
  announces, its script samples the game's active camera every frame
  (`GetActiveCameraWorldTransform`, `GetActiveCameraFOV`); a view far from
  the last one (`scene::IsCut`: over 0.4 m + 12 m/s, 0.2 rad + 4.2 rad/s
  or 6° + 60°/s of zoom) is flagged a cut. `Endpoint::SendSceneCamera`
  paces it (`scene::Pacer`, at most 30 a second; a cut that is not sent is
  carried by the next view). A guest in the host's story moment
  (`RestrictInMoment`), while the host's tier is 5 and views of this play
  come: spawns a camera body (`base\entities\cameras\simple_free_camera.ent`,
  Codeware's dynamic entities), places it each frame at the view
  `scene::CameraTrack` gives (drawn 1.5 view intervals + 20 ms in the past,
  between the two views around that moment; a cut is not blended), sets
  its field of view and activates its `gameCameraComponent` with a 0.4 s
  blend. It is released, with the same blend, when the views stop for 1 s
  (the cutscene or the scene is over, the host is gone), when our V leaves
  the moment, or when the player presses the "Leave the camera" hint
  (`TandemLeaveKey`, not in the camera's first 0.6 s: the same key's dialogue
  pick as the cutscene began left it at once; not
  offered again in that scene); its body is deleted once that blend is
  over (0.5 s), not under it (2026-12-15, read offline); one still
  blending when the next is let go is deleted then (it leaked before
  2026-12-16). Its frames run on
  a chain of callbacks that starts anew when none came for a second, as
  the curtain's. Never for a private scene:
  it is not announced, so nothing is sampled, and the net thread drops
  views while private. `scene_camera = off` keeps a guest's own eyes.
  A guest spectating the host's scripted moment (`story.md`, "Spectating")
  follows the same track with a camera of its own; this one then stands
  aside (`RestrictInMoment` is false while it watches).

## 7. Johnny

Johnny is an NPC of the host's world; a guest has his proxy when the host
shares him. What was open: he is there through the Relic only.

- His entity hides itself unless it plays a workspot (the phantom entity
  component, research file §7), and plays its own glitch when it appears.
  The proxy is the same entity, and tandem already plays the host NPC's
  workspot on the proxy. So the expectation, to verify, is that he appears
  on the guest when he does on the host, by the game's own means.
- On top of it, in case that does not hold, the cast carries it: an actor
  with the phantom component is a **ghost**; **hidden** when no workspot
  holds it on the host. The guest shows or hides the proxy to match, with
  the component's own effects (`teleportEndEffect` or `spawnEffect` to
  appear, `teleportStartEffect` to go: `johnny_teleport_start` is the
  effect scenes use for his exit), its body out of the way
  (`TandemVisibility.Absent`). A ghost
  that leaves the cast goes the same way: he is not there for the host
  either.
- His lines are voiced as inner dialog.
- Songbird and any other phantom entity follow the same rule: it is the
  component that decides, not a list of names.
- The relic glitches on the host's V (`StoryEffect`) are unchanged.

Limit: outside a scene (Johnny leaning on a wall as a quest phase puts
him, no scene running) only the first point applies.

## 8. When things go wrong

<!-- prettier-ignore -->
| Case | What happens | Tested |
| --- | --- | --- |
| the host skips (fast-forward) | `SceneState` with the skipping flag and the rate: voices stop, lines begun while it lasts are not played; the poses keep coming and move as fast as the host's | `scene_test` (replay) |
| a choice is made | nothing special: the hub closes as before; while it is up the scene's time is held (flag); what follows arrives as cast, poses and lines | `scene_test` (stage, replay) |
| the scene is interrupted | the end comes with the interrupted flag (someone was speaking): voices cut, actors released | `scene_test` |
| one scene straight into another | another play: the guest ends the first (voices, actors) before the second begins, even if the first's end never came | `scene_test` |
| a guest arrives mid-scene | the record gives it the state, the cast and the lines being spoken, in that order; it joins at host clock − start, and each line from where it is now | `scene_test` (endpoints: joins 2 s in) |
| the host vanishes | 5 s of silence end the session; before the script hears of the end it gets the cues: voices stopped, every actor released, the scene over (interrupted); the plugin forgets every actor pose. Even before that, a pose stream silent for 1 s lets go | `scene_test` (endpoints: host destroyed mid-line) |
| a private scene | never announced: no state, cast, pose or line (§3); one that turns private ends for the guests | `scene_test` (stage) |
| the scene's end is lost (a bug) | the story digest hashes the scene and its cast: host and guest differ, the guest asks for the story again, and a resync says "no scene plays" explicitly | `scene_test` (endpoints with a dropped end; ≈ 8 s) |
| repeats (a resync, a duplicate) | the record and the replay drop what they have: a line already playing is not played again | `scene_test` |
| the host's world is rebuilt (an epoch) | actor poses are numbered with the NPC states: the same fence voids the old world's; a pose for an NPC the guest does not know (it overtook its `NpcGone`) is dropped | `scene_test` (unknown NPC); fence shared with NPCs |
| an actor's proxy is not there yet | bound when it is ready; its lines are not voiced until then (logged) | in game |
| a body the stream does not know | not read on the host (logged once per skeleton); the proxy keeps its own animation | in game |
| poses lost or late (unreliable) | the track interpolates between the two around the drawn time and holds past the newest, as for players; older sequence numbers are dropped | `pose_test` (the track) |
| the camera's views stop, or are lost | unreliable: a lost view is skipped (the track blends over it); none for 1 s: the guest's own camera, whether or not the scene's end was heard | `scene_test` (camera track, endpoints) |
| the camera body does not spawn | nothing is activated: the guest keeps its own eyes (logged once if the body has no camera component) | in game |
| a fade-out with no fade-in heard | held at its colour 10 s after its end, then let go: a guest never stays dark | `scene_test` (replay) |
| a prop's grip does not take (the root component is not what places the item, or it was undone more than 3 times, or read off 4 ticks running with ours in place) | logged (`did not take`, `another item in the hand` when the item is not the one set), `scene grip` registered; the item keeps its own grip | in game |
| a prop's item is in the hand but not read there yet (put in that very tick: no place in the world) | nothing is set from it: read again on the next ticks (`GripWaits`), eight at most, then `scene grip`. Until 2026-12-26 its own grip was set as the host's and kept for the whole hold (soak-guest: 13 cm off for 2.5 s) | script test `SceneGrip` |
| scene replay off on one side | a guest with it off ignores the scene messages; a host with it off announces nothing. Both keep today's behaviour | by construction |

Digests: only what lasts and changes rarely is hashed (which scene, which
play, the cast and props of the NPCs that guest shows). The staging area, the rate and the lines are left out:
they change too often, and a wrong one heals with the next change.

## 9. What is built, and where

- **Protocol** (`core/include/tandem/protocol.hpp`): `SceneState`,
  `SceneCast`, `SceneLine`, `ActorPose`, appended; bounds checked in
  `Decode` (32 actors, a rate between 0 and 16). Second part, appended
  (2026-11-20): `SceneProp` (built: props),
  `SceneCamera` (the watch camera), `ActorFrame` (bodies on the wire),
  `RigPose` (faces, other rigs).
- **Core** (`core/include/tandem/scene.hpp`, `core/src/scene.cpp`):
  `scene::Stage` (host), `scene::Replay` (guest), `scene::WatchSpot`,
  `scene::KeepOut`. `story::Record` keeps the scene, its cast and the
  lines being spoken for joiners (not those over: a bark of minutes ago
  named an NPC a joiner was never told of, the referee's `ids.unknown-npc`,
  2026-11-21) and hashes scene and cast. `Endpoint`:
  the three story messages through the story path, `SendActorPose` /
  `events::HostActorPose`, the explicit "no scene" in a story resync. Each
  guest's `SceneCast`, `SceneLine` and `SceneProp` name only the NPCs it
  is shown (`Endpoint::SceneFor`: an actor out of its view or never shared
  is left out of its cast, a line's speaker blanked, a prop in its hand not
  sent; a joiner's cast named npc 186, never announced to it, 2026-11-22),
  sent again when its view changes (a link, a hand-over, an actor gone);
  its story digest counts the same NPCs.
- **Plugin**: `engine/posestream.cpp` (actor sources and actor bindings on
  the two existing hooks; the write side is one function for players and
  actors), `runtime.cpp` (actor pose queues and tracks),
  `story_natives.cpp` (the stage and the replay on the game thread; cues
  as story events 50 to 56; the natives in `StoryNatives.reds`),
  `engine/scenes.cpp` (`ScenePlaying`), `config.cpp` (`scene_replay`).
- **Scripts**: `Scenes.reds` (new), `Dialogue.reds` (the voice of each
  line, the stand-in subtitle ids and the dedupe), `Story.reds` (wiring).
- **Faces and other rigs**: `core/src/rigpose.cpp` (`rig::Encoder`,
  `rig::Track`), `Endpoint::SendRigPose` (heard as `events::Story`, put
  straight in `Runtime`'s tracks by the net thread), `engine/posestream.cpp`
  ("Other rigs": `BindPoseRig`, `ReadRig`, `WriteRig` on the commit hook,
  behind the same layout checks plus the rig's bone count),
  `TandemStory.FaceSource` / `FaceBind` / `SceneSpeakers`, `scene_rigs`.
  A face's float tracks: `RigTracks` (appended), `rig::TrackEncoder`,
  `rig::TrackSet`, `Endpoint::SendRigTracks`, `FaceTracks` in
  `engine/posestream.cpp` (behind `FaceTracksOk`).
- **The watch camera**: `scene::CameraTrack`, `IsCut`, `PackCamera`,
  `scene::Pacer` (`core/src/scene.cpp`), `Endpoint::SendSceneCamera` (a
  guest hears it as `events::Story`; the plugin's net thread puts it
  straight in `Story`'s track, not through the script's queue),
  `TandemStory.SceneCameraSample` / `SceneView`, `Scenes.reds` (`Frame`,
  a per-frame tick only while a cutscene lasts).
- **Props set down**: `ScenePlace` (appended), `scene::PlaceSample`, the
  stage's and the replay's `m_placed`, `story::Record` (kept for joiners;
  the digest hashes which, not where), `TandemStory.ScenePlaced` /
  `ScenePlaceOf` / `PathHash` / `PathOf`, `Scenes.reds` (`HostPlaced`,
  `OnPlaced`, `MoveProps`); story events 62 and 63.
- **Sections, grips, fades** (protocol 56): `SceneSection`, `SceneGrip`,
  `SceneLook` (story messages, kept by `story::Record` for joiners, the
  grips also with the cast, `SceneCastNow`; none hashed: they move too
  often), `scene::GripOf` / `GripLocal` / `LookAt`, the stage's and the
  replay's state, `engine/scenelook.cpp` (features `scene sections`,
  `scene fades`), `TandemStory.ScenePropGrip` / `SceneGripLocal` /
  `SceneLookNow` / `SceneSection` / `SceneSectionSeconds` /
  `SceneLookReport`, story events 64 to 66, `Scenes.reds` (`HostGrip`,
  `GripProps`, `ApplyGrip`), `SceneLook.reds`.
- **Mock player** (`peer/src/main.cpp`): story verbs `scene`, `cast`,
  `prop`, `grip`, `section`, `fade`, `face`, `camera`, `skip`, `voice`, `cut`; its scene's actors take the pose it sends; as a
  guest it logs what it hears.
- **Config** (`tandem.ini`): `scene_replay = on | noposes | off` (on by default);
  `scene_camera = on | off` (the watch camera); `scene_rigs = off | on`
  (faces, bodies on other rigs); `scene_kbps` (host: what a
  scene's streams may take on a guest's link, 22 by default, 8 to 2000);
  `scene_voice_gender = on | swapped | off` (guest: a V's line in its
  voice tone, §5).

Engine access, by the rules: scripts and RTTI names (Codeware's imports);
the two functions by address-library hash that the pose stream already
hooks, behind its existing layout checks (`entAnimatedComponent` and
`animRig` sizes; the source skeleton has every body bone; the target rig
maps all 71; the first sampled pose has the rig's bone count and is in
local space). **No new hook**; one raw offset pair (a sampled
pose's float tracks, +0x0C and +0x38), behind its own check (§5, float
tracks). The sections call the scene system's own registration by two
hashes, through its vtable, behind byte checks of the code that reads the
events (`engine-access.md`, scene sections).

## 10. Tests

`task test` (Linux, no game), in `tests/scene_test.cpp` and
`tests/protocol_test.cpp`:

- the messages survive encoding, travel on the right channels, are story
  messages (but the pose), stay small, and refuse out-of-range values;
- the stage: begin with cast and staging, says only what changes, skip and
  hold flags, the end, plays counted, lines with their start, cuts,
  interruptions, private scenes;
- the replay: begin, cast changes, voices from their start or seeked,
  stale lines dropped, one voice per speaker, a skip, another play, the
  end, a reset;
- the watch spot (beside the host, clear, facing the scene, on the host's
  floor, another one when taken) and the step out of an actor;
- the record: what a joiner gets, the digest, repeats;
- rig poses: the smallest form of each move, the cap and its priority,
  malformed frames; a proxy's rig follows, lets go at rest, takes nothing
  of another rig, heals a lost frame; through endpoints (the host's only,
  known NPCs only, paced);
- the actors' bodies: paced and delta coded on the wire, whole for the
  guest's game (`scene_test`); the link with three actors and a camera
  within 256 kbit/s (`budget_test`, the scene row);
- the camera: a view through the wire, cuts told from moves, the track
  (blend, a cut, old views, silence, another play), the pacer (five
  streams within the budget and none under two a second, twenty bodies on a
  small budget, an ended stream), through endpoints (paced, the host's
  only, the cut flag never lost);
- props: taken, handed over (the same number), put away, gone with the
  scene, never in a private one; set down, moved (paced), taken, kept for
  a joiner and hashed by which, not where; the guest's cues in order; the record and
  its digest; through endpoints (only the host's word, a late joiner gets
  them); the referee (an unknown holder);
- grips, sections, fades: the grip's math (a turned slot, the local
  transform under a binding the guest cannot read), the stage (after the
  prop, a tremble not said, a move said, too far, unmeasured), the section
  with its time (one to come is now), a fade said once, two in a sample,
  forgotten with the play, none in a private scene; the replay (a grip of
  a prop not held, gone with it; the section's clock; a fade-out over its
  time, held, let go; a fade-in; nothing after the end); the record (for
  a joiner, with the cast, not hashed, gone with the play); through
  endpoints (the host's only, a joiner gets them); the referee (out of
  range, not finite);
- through real endpoints over loopback UDP: a guest watches; a guest
  cannot speak for the scene; poses only for known NPCs and only from the
  host; a second guest joins 2 s in and seeks; the end; the host destroyed
  mid-line; a lost end healed by the digests.

`task scripts:check` compiles the scripts against the game's and
Codeware's (0 errors, 0 warnings); `tools/check-natives.py` matches the
natives.

## 11. In-game checks, and the scenarios

Not run yet (the game machine was not available to this work). In order;
the first three decide how good the feature is (research file §9 has the
detail of each):

1. `tools/game.sh cmd story scene voice STRINGID` next to an NPC: is the
   line heard, from it, in the game's language; does a subtitle appear by
   itself; whose voice with `isPlayer`.
2. As host in a real scene: the id of `subtitle: sent` lines against the
   lines' string ids.
3. **`task scenario -- scene-replay`** (the game as a guest of a scripted
   host): the scene begins, weapons lowered, the actor's proxy follows the
   host's pose (the mock player sends our own V's pose back for it: crouch
   and the Tyger Claw crouches), lines voiced and cut, a skip, the end
   releases the actor; a second scene in which the host vanishes mid-line
   is stopped and nothing stays held. With real string ids in
   `tools/scenarios/scene-replay.story`, someone listening confirms the
   voices and the single subtitle.
4. **`task scenario -- scene-replay-host`** (the game as host, a test
   scene with spawned gangers): announced with cast and staging, the
   actors' bodies read and sent (`actor N's skeleton … mapped`), a line of
   ours voiced for the guest, the end said.
5. Two games, a real story scene (the first with Jackie is enough), a
   guest beside the host: bodies, voices, one subtitle per line, the watch
   offer and the spot, an actor walking into the guest's V.
6. Johnny (the first scene after the heist where he appears): his proxy
   on the guest, visible when he is on the host, his glitch both ways.
7. Props. `scene-replay` (guest): `scene: prop 1 … in the hand of npc
50000`, then handed to the host's puppet, then gone; someone looking
   confirms the inhaler in the Tyger Claw's right hand, then in the host
   puppet's left. `scene-replay-host`: `cmd story scene prop
Items.FirstAidWhiffV0` says `scene prop: 1 … held by npc N`. In a real
   scene with a glass or a shard (the first drink with Jackie): does
   `scene: prop` appear in the host's log at all (is a scene prop a
   `gameItemObject`, does `IsEntityInScene` say yes for it), with the right
   holder and hand; and does the guest's proxy hold it the right way round.
   A prop set down (the glass back on the bar): the host's log says
   `scene: prop N (…) set down at (…)` (`log = debug`), the guest's
   `scene: prop N set down (template …)`; to see: the glass on the guest's
   bar where it is on the host's, moved when the host's moves, gone with
   the scene. Decides it: does a `gameItemObject` template spawn through
   the dynamic entity system without its item data (nothing shown, a
   warning, a crash), and does a spawned prop fall or stay where it is put.
8. The watch camera. **`task scenario -- scene-camera`** (guest of a
   scripted cutscene): `scene: watching through the host's camera`, then
   `our own camera again`. To see: the picture is the view behind the
   host's puppet, jumps at the cut, blends back. Decides the feature: does
   `simple_free_camera.ent` spawn through the dynamic entity system, is it
   a `GameObject` (teleported) or placed with `SetWorldTransform`, does
   `Activate` take the picture from V's first-person camera and
   `Deactivate` give it back; is our V headless in the picture (its
   first-person body). As host (`scene-replay-host`: `cmd story scene
camera on`), and in a real tier 5 cutscene: does
   `GetActiveCameraWorldTransform` follow the scene camera, and the cuts.
9. Faces (`scene_rigs = on` on both games). **`task scenario --
scene-face`**: the proxy's face rig is found and bound (`face rig
0x…: N bones, mapped`: note N), rig poses are heard, the face is let
   go; nothing moves (the mock's face is not the proxy's rig). Two games,
   a real scene: the host's log says `npc N's face is read while it
speaks` and `face rig …: N bones, mapped`; `cmd story scene report` on
   the guest says `writes of B bones` with B > 0 while a line is spoken.
   To see: does the proxy's mouth move with the line, and is anything
   wrong with the face (a twisted jaw would mean the sampled pose of the
   face rig is not what the proxy's graph hands over in the same order).
   The host's and the guest's logs say `face tracks on` once (`cmd story
scene report`: `face tracks on (R reads, W writes)`, R > 0 on the host,
   W > 0 on the guest while a line is spoken); `face tracks off` means the
   sampled pose's track pointer is not as read from the code: note the
   counts in the log line. To see: blinks and brows on the proxy as on the
   host's NPC, eyes not rolled. If B > 0 and nothing moved before the
   tracks, the face is solved from them after the commit. A drone or a robot in a scene:
   `not a body the stream knows` then `body rig …: mapped` on the host,
   `writes` on the guest, and the proxy moves as the host's.
10. V's voice: `tools/game.sh cmd story scene voice STRINGID female`, then
    `… male`, with the string id of a V line: the log says `body 1` /
    `body 2`, and one listening hears the female then the male V. The other
    way round: `scene_voice_gender = swapped` in `tandem.ini`, and the tag
    in research file §3 becomes `[verified-2.5]` with the right values;
    the same recording both times: the field does nothing outside a scene
    (`off`).
11. Sections. **`task scenario -- scene-section`** (guest of a scripted
    host): `scene: the host's scene is in section …`, the report's section
    and seconds. As host in a real scene (`story-scene-play`, or the first
    with Jackie): `scene sections: listening to 0x…`, then `scene: section
0x… entered`, and `scene: play N is in section 0x… (said)`. Decides
    it: does the scene system call our listener (a crash in the instance
    update names it), are the sections the scene's own names.
12. Grip. **`task scenario -- scene-grip`**: `scene: prop 1 set to the
host's grip`, then `sits in its hand as the host's`, or `did not take`
    with `scene grip`. To see: the inhaler turned as the host's grip says.
    As host in a real scene with a held glass: `scene: prop N sits at (…)
in its hand`.
13. Fades. **`task scenario -- scene-fade`** (a scripted cutscene with a
    fade out and in): `scene: the host's fade drawn over our picture`,
    then `taken off`. To see: the picture darkens and comes back. As host:
    `scene: a fade out over … begins` in a real quest fade (a quest's
    black screen before a scene); is the HUD layer drawn over a cutscene's
    picture at all.
14. The earlier story scenarios still pass (`story-guest`, `story-host`,
    `story-johnny`, `story-private`): the subtitle path changed (stand-in
    ids).

## 12. Not built, and what would unblock it

- **Lipsync from the line's own animation** (`m_/f_<string id>` in the
  language's lipsync sets) is built for a V's line on its puppet
  ([`fpp-poses.md`](fpp-poses.md), "V's face"; research file §4,
  `engine/story.md` §13.184, §13.403); an NPC's face is still copied from
  the host's (§5), whose game plays its clip.
- **A held prop's grip**: built (§3, §4, protocol 56). What stays: the
  host measures the item entity against the hand's slot, the guest sets
  the item's root component; on an item whose root component is not what
  places it the grip does not take (`scene grip`, a fallback). The scene's
  own attachment (`scneventsAttachPropToPerformer`: a slot of the
  performer and an offset) is not read: it is compiled into the running
  scene's tracks, and the measured grip says the same thing.
- **The watch camera's depth of field**: not built. The scene's
  `scneventsCameraParamsEvent` (`dofIntensity`, `dofNearBlur`,
  `dofNearFocus`, `dofFarBlur`, `dofFarFocus`) is compiled into the
  scene's tracks (0x142e9eb70 copies them to a track entry at
  +0x84..+0x94); the host's camera system keeps the active camera's data
  (`gameCameraSystem.GetActiveCameraData`, 0x90 bytes from +0x500) with
  only `rotation` and the field of view reflected; and a camera of ours
  takes depth of field only from animation parameters (`animParamdof*`),
  which the spawned `simple_free_camera.ent` has no graph to feed. Both
  sides would need raw offsets nothing checks (research `story.md`
  §13.415).
- **Letterbox**: nothing to replicate. No scene event draws bars (the 2.51
  RTTI's 25 scene events, `scnevents*`: none); the game's only black bars are
  its UI's against the screen's aspect (`gameuiGameSystemUI.GetBlackBarsSizes`,
  each player's own screen) and photo mode's (`gameuiSetBlackBarsEvent`)
  (§13.415).
- **Fades the hook does not see**: a fade node inside a scene's own quest
  graph runs another way than a quest phase's (§13.164): not seen, not
  drawn (the scene node hook, §13.405, reaches those nodes; not wired for
  fades). Fades: built for a quest phase's (§3).
- **The scene's section**: built (§3, protocol 56), for watchers (the
  report, the log) and for (a) one day. The guest's replay does not use
  it: (b) follows the host by what the host shows.
- **A V's voice tone apart from its body**: built 2026-12-19 (protocol
  55, not run in game). The creation state the game keeps in play
  (`GetCharacterCustomizationSystem().GetState()`, which the mirror reads,
  final.reds 378326) answers `IsBrainGenderMale`; each game sends its V's
  in its look (`Appearance.voice`), and a V's line plays the recording of
  that tone and its puppet's mouth follows that tone's clip
  (`TandemNative.RemoteVoice`, else its body: §5; the lipsync's voice
  since 2026-12-21, `lipsync-voice-tone`: a mock of a male body with the
  female voice, `--voice female`, its line's clip `f_…`). To check:
  `our look sent: … voice …` on a V of one body with the other voice, and
  its line heard in that voice on the partner.
- **Approach (a)** (a guest plays its own copy of a scene with no V in
  it): not built; the spike (`scenetest.cpp`, `story scene play`) stays a
  test. Proven on 2.5 (research `story.md` §13.180, in game 2026-11-28):
  the scene system's own entry plays a quest scene outside its quest; but
  request 6 does not end a running scene [2.5-verified], so a copy the
  host's scene left (a skip, an interruption, the host gone) cannot be
  stopped; a scene's own quest nodes run beside the freeze and are never
  refused (§13.164 [2.5-static]): a copy would play its facts, journal and
  rewards on the guest's frozen story; and handing a copy's actor to a
  proxy (the dispatcher hook sees every actor, §13.270) was never tried.
  What a copy would need first is a way to stop it; the section listener
  (§3) is the drift detector it would then use (the host's section and
  clock against the copy's own).

## 13. Risks

- **Everything engine-side is unverified.** The voice event may do
  nothing outside a scene, or play without position; the subtitle id may
  not be the string id; an NPC's pose may not read or write as V's does;
  the phantom system may hide Johnny's proxy whatever we do. Each has a
  check in §11 and a fallback in the design: no voice (today's subtitles
  stay), no pose (the proxy's own animation), the cast's ghost flags. That
  is why each part can be turned off (`scene_replay = noposes | off`,
  `scene_rigs = off`, `scene_camera = off`); it ships on so the first
  test sessions exercise it (2026-11-21).
- **The pose hooks run for more entities.** They were bound to the local
  V and up to 64 puppets; a host now reads up to 16 NPCs and a guest
  writes up to 16 proxies, on animation job threads. The reads are guarded
  and throttled (30 Hz each) and the code paths are the verified ones, but
  the load and the timing on NPCs are new. `scene_replay = noposes` keeps
  the rest of the feature without them.
- **A proxy posed in the wrong place**: the pose is relative to the
  entity's root, which a guest places from the host's NPC states (10 Hz,
  interpolated). In a scene with root motion the two must stay in step;
  they share a clock and a delay, but a visible slide is possible and
  would call for a higher state rate for actors.
- **Staging from positions only**: the watch spot knows the actors, the
  host and the ground, not the furniture. The navigation check keeps V
  out of walls; a spot behind a pillar is possible. It is offered, never
  forced.
- **Voices and the guest's own game**: a line voiced on a proxy while the
  guest's own (frozen) story would voice nothing is fine; a guest far from
  its frozen story but near the host's scene hears only the host's. A
  guest whose own open-world scenes still run (they are not frozen) can
  hear both at once; nothing new, but more audible now.
- **Few poses a second.** Within the 256 kbit/s of a link a scene's bodies
  come 3 to 6 times a second, drawn between: slow acting reads well, a
  sharp gesture is softened, and a body is up to 0.3 s behind its voice.
  `scene_kbps` is the lever where the link allows.
- **The subtitle path changed** for every mirrored line (stand-in ids):
  the story scenarios must be run again.

## 14. Listen in when near

The user's decision (2026-11-29), as in Baldur's Gate 3: a one-to-one or
minor conversation (a vendor, a fixer's chat, a passer-by, a side
character: the classifier's minor scenes, `story.md`, "Private scenes") is
the game's that plays it, **host or guest**: the scene's owner. The players
near it listen in. Romance and intimate scenes, and those the player's
`tandem.ini` lists private, stay private. Nothing of it touches a
listener's story: no journal, fact, hold, restriction, watch offer or
camera; the story stage above stays the host's for the story's scenes.
Built 2026-11-29 (core, protocol 29, plugin, scripts, VM and doctests);
**not run in game**.

- **Which scenes** (`listen::ShareOf`, `core/src/listen.cpp`): a scene that
  holds our V (tier 2 and up) of class Minor (2) is listened in; Romance
  (3: an `actor … private` partner of `exceptions.txt`: `judy, panam,
river, kerry, meredith, prostitute`, a word of the actor's name
  (`listen::NamesActor`), alone with V in a side, minor or other
  quest's scene, or in an open-world one) and Marked (4: a `scene … private`
  line) are
  private, as `story::PrivateScene` says (busy for the others, our puppets
  near faded); `story private on` forces private. A class not known yet
  keeps what the scene was. `scene_replay = off`: nobody listens in.
- **What travels** (appended, protocol 29, the faces 36; all stamped with
  their owner by the host):

<!-- prettier-ignore -->
| Message | Channel | When | Carries |
| --- | --- | --- | --- |
| `ListenScene` | Event | on every change and every 2 s (`listen::kResayUs`); `scene` 0: over | owner, `play` (the owner's count), the scene's path hash, flags (held by its hub, staged), anchor and radius, its actors (8 at most: `SceneActor`, posed) |
| `ListenLine` | Event | a line of it shows on the owner's game, or is cut; the owner's silent pick of its hub (`kListenPicked`, protocol 30) | owner, `play`, string id (a pick's: `listen::PickLine`, its high bit set), speaker (an actor, or the owner's V; a pick: its V), host clock at its start, length, `scnDialogLineType`, the speaker's name and the subtitle in the owner's language (64 and 512 bytes at most) |
| `ListenPose` | State | an actor's body, paced on the owner's link (`listen::kPoseBytesPerSecond`, 4000 B/s), only while another V is within 50 m | owner, the NPC, its pose as an `ActorFrame`'s (`PoseFrame`, a key every 2 s) |
| `ListenRig`, `ListenTracks` | State | an actor's face (its bones; its float tracks), on the same budget and terms (a face weighs 2) | owner, a `RigPose`, a `RigTracks` (§5, "Faces") |

- **The owner** (`Listen.reds`, four times a second, and at once when its
  V's scene becomes listened in: `listen::SampleDue`; `Story.reds` looks at
  the scene on the tick that sees it take our V, and each tick until its
  class is known, `story::PrivateDue`, so a first line that comes at once
  already goes this way): the NPCs the scene
  system holds (ours and the proxies of the others' NPCs alike: whoever
  runs the vendor, our scene plays the body our game has; and our own copy
  of an NPC another game runs, held back behind its proxy, which our scene
  casts as its performer: under that proxy's NPC, `TandemNpcs.NpcOfTwin`,
  its lines too, read before the proxies), handed to
  `listen::Stage`, which keeps those within 12 m of our V
  (`listen::kActorMetres`), stages it and says what changed. Its name is
  kept as the story stage's is (§3): a conversation waiting on its hub
  runs no node, and 3 s on was another play, unnamed, then itself again
  (pair-listen-host, 2026-12-22). Each line our
  own subtitle board shows while it is on (types 1, 4, 8, 9), by our V or
  an actor of it, becomes a `ListenLine` (`Stage::Line`); its hide before
  its end a cut. A line by an NPC the scene system holds within 40 m
  (`kSpeakerMetres`) but beyond the 12 m (a shopkeeper at her door) makes
  it an actor for the rest of the play: the scene is said again first
  (`TakeRecast`; `listen: npc N speaks: of our conversation`). A line of
  nobody of it is not said, logged once a play and speaker (`listen: a
line … not said for the players near: why`). The actors' bodies are read by the pose stream's actor
  sources and sent as `ListenPose` (`Endpoint::SendActorPose` routes an
  actor of our listen-in scene there). On the host, the conversation's
  lines (`listen::Stage::Takes`: our V's, an actor's or one that joins, an
  NPC we do not share held by a scene within 40 m) are not also sent as the
  story's `Subtitle` (`Dialogue.reds`); another NPC's line meanwhile (a
  bark) is.
- **The host passes it on** (`listen::Audience`, `endpoint_listen.cpp`):
  to the games linked with the owner (regions' links) whose V is within
  40 m of the scene's middle plus its radius (`kReachMetres`; kept until
  50 m, `kLeaveMetres`), its own game too. A game that comes within reach
  hears the scene at once; one that leaves it hears its end; an owner that
  leaves ends it for its audience. Each game's cast names only the NPCs it
  was told of (`Endpoint::ShowsNpc`: its own, or shared with it), a line's
  speaker it does not show is blanked (its subtitle only), a body of one
  is not sent; nor of one shown to it since its cast was said (the cast
  that game was told, `m_listenCast`, until the owner's next word: its
  body named nobody there, sim-fuzz 2026-11-29). The owner's word only: a line of another play, for another
  V, or by an NPC not of its cast, is dropped; so is a body of an NPC not
  of it.
- **A listener** (`listen::Board`: one `scene::Replay` per owner, so the
  voices' seek, lateness and one-voice-per-speaker rules are §5's): each
  actor's copy (its proxy, or its own NPC when its game runs it) is bound
  to the owner's pose stream (`TandemStory.ActorBind`); each line is voiced
  on its speaker's body (the owner's puppet for its V's lines, with that
  V's body's recording, §5) and its subtitle shown once on our own board
  under a stand-in id, by its distance to the speaker (`listen::Hears`:
  the voice within 40 m, the subtitle within 20 m). A line our game then
  shows itself under its real id (its voice played here, in our language)
  hides ours, as §5's dedupe does; the stand-in ids are never sent on as
  our own lines. The owner's V is drawn by its own pose stream
  ([`fpp-poses.md`](fpp-poses.md)): a listen-in scene is not private, so
  its puppet is neither busy nor paused.
- **Choices stay the owner's, and are read** (the user, 2026-11-29: "read
  as subtitles the partner's choices and what they say"). When the owner
  picks an option (`UIInteractions.LastAttemptedChoice`, a dialogue hub's),
  `Listen.reds` names it by its active hub's text as last read and hands it
  to `listen::Stage::Pick`. A line of the owner's V within 1.5 s
  (`kPickWaitUs`) is that pick spoken: it goes as that line, once. Else
  (`[Leave]`, `[Take the money]`, `[Attack]`, a skill check: no line)
  `Stage::Due` says it as the owner's V's line (`kListenPicked`): its
  option's text under the owner's name, through the same subtitle path and
  dedupe, never voiced, once a pick (`listen::Board`). Logs: `listen: our
pick … said for the players near (a silent option)` / `was spoken` on the
  owner, `listen: NAME picked "TEXT"` on a listener.
- **The options themselves are not shown** to a listener, but for the
  host's hub on a guest within 25 m of the host (`Dialogue.reds`, story.md
  "Choices together": its cursor, suggestions, the host's pick). The game draws
  them with one choice widget per screen, and tandem holds at most one hub
  of its own on it (`Dialogue.reds`: the host's hub on a guest, a call's
  choices); a listener's hub would take that slot from them, show the
  listener's own choice key on options it cannot pick, and be hidden by any
  prompt of the listener's own world (the widget draws the game's hubs
  first). It would fight the listener's own widgets, so only the picks are
  read. A held scene whose options are not shown here within 2 s (the
  host's hub not on our screen: `TandemDialogue.HostHubShown`,
  `Listen.reds` `HubTick`) registers `listen hub` once a play
  (`TandemDegraded.Fallback`): an engine limit (the game's one choice
  widget, research `engine/story.md` §13.160), declared by the scenarios
  that listen in (`pair-listen-*`, `soak-host`, `soak-guest`).
- **Faces** (`scene_rigs`, §5's): the owner reads the faces of the first
  three actors of its cast (`TandemStory.FaceSource`), and
  `Endpoint::SendRigPose` / `SendRigTracks` route an actor of its listen-in
  scene as a `ListenRig` / `ListenTracks` to that scene's audience (any
  game: a guest's through the host). A listener binds each actor's copy's
  face with its body (`FaceBind`) and hears them as the story stage's
  (`events::Story`, written by `engine/posestream.cpp`). `scene_rigs = off`
  on the listener: the copy's face is its own, `listen face` once an
  actor. A V's mouth: its line's own clip, as in §5 (`v lipsync` when not).
- **A guest talks to an NPC another game runs** as that game's V does:
  its own copy, held back (Misty, whom the host runs: a proxy stood at her
  counter and the guest's own Misty, hidden for good with its brain off,
  carried her dialogue's talk choice, which never came up, pair-listen-vendor
  2026-12-06), is kept in the world unseen rather than hidden for good when a scene holds it
  (`npcs::Lendable`) and lent to our V within 6 m (`npcs::Lend`): put
  where the proxy stands, shown, brain on, the proxy out of the way (`TandemVisibility.Absent`); its lines
  go under that proxy's NPC. Lent but not moved, Misty stood 3.9 m from
  the counter fixture: she meditates there on both games (her workspot,
  research `engine/story.md` §13.240), and the host's choice came up from
  there all the same. Given back beyond 10 m unless a scene holds our V
  (`npcs.md`). One a scene holds within 6 m of our V when it is to be held
  back is lent at once, never pacified or faded first: the guest's Misty
  hub, up as its scene began, was gone 27 s on, after she was held back
  and lent (2026-12-06, research §13.240; not yet run in game). Never
  while its owner's V talks with it (it acts in a conversation we listen
  in on, `TandemListen.Acts`; `npcs::Lend`'s `ownerTalks`), and given back
  if lent then, unless our V's own talk with it goes on: lent beside the
  host's talk with Viktor, our copy's own talk choices stood on our choice
  widget with the host's hub shown here, nine options, four of them twice
  (the listen showcase's takes 1 and 2, 2026-12-23: a guest 2.6 m from
  him; the same in any talk, not the test's way of starting it). Nine
  options again on the host's own hub (sent so, shown so here: listen-26,
  2026-12-23) was the test's: Viktor's talk had started itself for the host
  at vik-garage and `story scene play` played it a second time, each
  play's choices joined in one hub. A scene that plays already is refused
  since (`scenetest.cpp`, its node run within 10 s: `scene play: refused:
it plays already`), and a hub that holds an option twice is said
  (`choice: … repeats an option`, `Dialogue.reds` SayRepeat), which
  pair-listen-host rejects on both games.
  `listen: our conversation's hub up|gone` logs the owner's hub. The
  scene playing is the one whose node the quest hook let run: a node the
  freeze refuses is none (a guest near the host, Viktor's refused
  dialogue said to be its conversation, 0 actors: pair-listen-guest and
  pair-listen-host, 2026-12-06). A
  frozen guest runs the side characters' phase
  (`default_dialogs.questphase`) as its own surroundings, but for its
  journal, phone and map pin nodes and the conversations that are a
  quest's (`story::RunsFrozen`, `story.md`): its spawn sets put the
  guest's own copy there (Viktor, spawned only as V comes within 25 m of
  his clinic); a repeatable conversation of theirs (or a mixed one, its
  quest options closed: research `engine/story.md` §13.249) starts for the
  guest's V where its world leads, apart from the host, and is heard by
  the players near as any conversation of the guest's own; near the host
  none does (the character is the host's). Frozen with
  the story, a guest had no Viktor of its own: its scene cast none, and
  its conversation went out with 0 actors (2026-12-06; research
  `engine/story.md` §13.245); running whole, his dialogue started for the
  guest's V beside the host's (#627; §13.247; not yet run in game). A
  guest hears the host's conversations with them (`pair-listen-host`); a
  conversation of the guest's own, with an NPC of its world that is no
  side character, is heard by the host (`pair-listen-guest`: Viktor's, which the
  guest's game starts at his stool 9 m from the host, its quest options
  closed; the scene system's entry plays it only when it does not).
- **Barks and chatter** (`npcs.md`, "Voices") are not a listen-in scene's:
  each proxy says the owner's line with its own voice, and the game shows
  that line's subtitle itself, where its overheard-conversations setting
  (`/accessibility/subtitles` (not `/audio/subtitles`) `Overheads`) is on: the chatter widget
  (`ChattersGameController`) reads the same `UIGameData.ShowDialogLine`
  board and applies the setting. `Dialogue.reds` `ProbeOverheard` logs each
  such line of a proxy with the setting (`log = debug`), from the session's
  start.
- **Tests**: `tests/listen_test.cpp` (the rules, the stage, the audience,
  the board, the wire, two loopback sessions: a guest's vendor, its body
  and its face heard by the host near and not by a guest 1 km off, then by it once near; the
  host's own heard by a guest until it walks off); `protocol_test.cpp`
  (round trips); `referee_test.cpp` (`listen.no-scene`, `listen.not-owner`,
  `listen.not-cast`, a pick naming no V of its owner's); `tests/scripts/Listen.reds`
  (a listener's voice and subtitle by distance, a silent pick read and not
  voiced, the hub's fallback, the end). In game:
  `pair-listen-guest`, `pair-listen-host`, `pair-listen-romance`,
  `pair-listen-far`, `pair-listen-npc` (a real scene: Viktor's clinic
  dialogue, an NPC's line) ([`coverage.md`](coverage.md)); `test query subtitles`
  reads the board (each line's id, own or stand-in, type, name, text),
  `cmd story listen` the stage, the board and the pose stream's writes.
  A default dialogue's talk choice is a pie on its actor's front (research
  `engine/story.md` §13.243): Misty's (2.8 m, 82°) is out of reach from
  her counter while she meditates for mq033, her back to it (its hub gone
  0.3 s after it came up, on the host as on a guest); Viktor's reaches all
  round. The scenarios play Viktor's: the owner's V at his stool
  (`vik-stool`), takes the choice with the game's key: the line checked is
  his (an NPC's), never one of a V's. A host's game starts his dialogue
  itself for its V within 8 m: `pair-listen-guest`'s host listens from
  `vik-garage`, 9 m off; a guest's game does only apart from the host
  (`pair-listen-vendor`: none for the guest at his stool beside the host,
  its shop opened through the host's proxy; with the host far off, his
  dialogue for the guest's V, his ripperdoc offered, his debt and the
  chip's talk closed; Wilson's, a quest's, refused).
- **Known limits**: a scene played outside its quest (`story scene play`)
  is classified from its resource (`engine::NoteTestScene`), not proven to
  hold V at tier 2 as a real vendor's does. The loader's token for a
  playing scene's path is not always there: neither a scene the scene
  system's own entry played (b29-b32) nor a real one (Viktor's clinic,
  tier 2, 2026-12-05) was ever found, so nothing was listened in outside
  the tests. The classifier now asks the loader for a scene it does not
  find, by path (`scenes.cpp`, feature `scene privacy`; `scenes: 0x… has
no token: its resource asked for by path`), and classifies it once
  loaded; a real scene so classified is not yet seen in a log. A conversation listened in is
  no spectating moment (`Story.reds` passes it as private to
  `Spectate.HostTick`): a listener who walks off is not taken back to
  watch it; a tier-2 place itself (Viktor's clinic: the host's
  restrictions for the guests) still is one. The hub's options are not shown
  to listeners (its picks are); a pick's text is the option's as the hub
  shows it (a skill check's attribute tag, a caption part, is not in it);
  no faces; an NPC owned by the listener is posed over its own
  animation while its place stays its owner's (a root-motion slide is
  possible); a holocall in a listen-in scene stays the story's path.
