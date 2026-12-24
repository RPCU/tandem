# Story co-op: the experience

The design of the main story and side quests played together (the user,
2026-12-13): it must read as the game's own, and cost little at a game
patch. What is built is in [`story.md`](story.md) and the files it names;
this file says what the experience is, which general mechanisms carry it,
what they cost, and what changes. A design: nothing here is built by this
file.

Engine facts: research [`engine/story.md`](../research/engine/story.md)
(§13.x, each with its tag there; cited here with the tag of the claim).

## The rule

The user's, 2026-12-13: nothing of the story is hardcoded; a mechanism
applies by itself to every situation; a hardcoded story moment is an
exception, only when necessary.

**Every mechanism applies to any quest, scene or moment from what the
engine says at run time**: scene tiers, the quest system's states (a
phase running, a node's class, a fact's value, a journal entry's type),
interaction and restriction signals (`IsQuest`, `IsEntityInScene`,
`GameplayRestriction` effects, the vehicle state), record types and tags.
**Never from a named quest, scene, node, path, coordinate or id.** What is
hardcoded today, and what becomes of each: [The inventory](#the-inventory);
when an entry is allowed: [The exception rule](#the-exception-rule).

## Where it stands (2026-12-21, `main`)

- **Built, on by default** (`dist/tandem.ini`): the freeze, the journal,
  calls and texts, the hub with every player's cursor, restrictions,
  spectating, scene replay, quest interactions, quest prefabs, the host's
  world and the trip home, side characters' conversations, listening in.
- **Run in game on patch 2.51 against the mock player** (the sweeps of
  2026-12-14 and 12-16 and the runs to 12-21, [`coverage.md`](coverage.md),
  its Story rows): `story-*`, `dialogue-marks-*`, `spectate-*`,
  `scene-replay*`, `scene-camera`, `scene-face`, `interact-*`,
  `prefabs-*`, `gates-guest`, `session-load-*`, `openworld-*`, most
  `hostworld-*`: pass. The story's engine access was ported to 2.51
  offline (§13.256, §13.270 [2.51-offline]); these runs are its verdict
  there.
- **Run on two real games**: `story-probe-pair` (a call, a line, a hub, a
  reward driven by test command), `pair-scene-look`, `pair-hostworld-nodes`,
  `pair-listen-guest`, `-romance`, `-far`: pass on 2.51;
  `story-scene-play`: run, no verdict.
- **Not run** (`coverage.md`): `hostworld-gates`, `strand-dogtown`,
  `find-dogtown`, `proof-cutscene-stream`, `pair-listen-vendor`, `-host`,
  `-npc`, `story-noreturn-pl`, `scene-section`, `scene-fade`,
  `spectate-ride-av`, `story-restrict-ride-host`, `story-exception-stale`.
- **No quest has been played by two games with a verdict.** Every row of
  [`scripted-moments.md`](scripted-moments.md) is still a reading of the
  scripts.
- Where the docs disagreed (settled 2026-12-18): `coverage.md` is the
  record of every scenario's result (`story.md` points at it); the
  `hostworld-*` runs `story.md`'s Safety note counts were on 2.50
  (2026-11-30), none on 2.51 then (on 2.51 since 2026-12-20); `scene_replay` is on by default
  (`scene-replay.md`); a watcher is still carried with the host
  (`transit.md`, `Spectate.reds` `Follow`), the ride's own carry gone.

## The model

One story, the host's, cast with the host's V. The host plays as solo. A
guest is, at any time, in one of three **postures** towards it:

| Posture       | The guest's V                           | Its picture       | When                                                                                         |
| ------------- | --------------------------------------- | ----------------- | -------------------------------------------------------------------------------------------- |
| Free          | its own, anywhere                       | its own eyes      | no moment of the host's near it                                                              |
| In the moment | its own, wearing the host's restraints  | its own eyes      | grouped and within the host's moment (a scene of tier 2 to 4, a restricted area, its ride)   |
| Watching      | parked, unseen, carried with the host's | the host's camera | only while the picture is not in the world around its V (below), or it asked to in a tier 2+ |

The moment is read from the host's V, never from a list (`story.md`,
"Spectating": scene tier, `GameplayRestriction` effects, the vehicle state
Scene, the CameraAnimation tag, another world; §13.96 [2.5-untested],
§13.45 [2.5-untested]). The posture is one core rule, `story::Posture`
(`core/include/tandem/story.hpp`, `tests/posture_test.cpp`; Mechanisms, 3):
the scripts gather, ask it once a check (`TandemStory.PostureUpdate`,
`Spectate.reds`) and act on its answer; `InMoment`, `Spectator`,
`HoldsFor` and `JoinOffer` are its parts, asked by nothing else (built
2026-12-13, not run in game).

## The experience, moment by moment

Host: "solo" means its game shows and asks nothing more than alone. Each
row's "Today" is built unless said; its in-game state is the list above.

<!-- prettier-ignore -->
| Moment | The host | A guest | Decides | Carried by (the game's own) | Today | The design changes |
| --- | --- | --- | --- | --- | --- | --- |
| Free roam between quests | solo | Free: anywhere on the map, its own crowd, traffic, police, gigs and activities apart; the host's journal and tracked quest in its own journal | each its V; the host the story | journal, tracker, map pins, the fast travel offers (`travel.md`) | built | nothing |
| A quest objective in the open world | solo | reads it in its tracker with the game's toast; its kills count (one set of enemies); its use of a quest object is done by the host's V on the host's copy; an area's trigger fires for the host's V alone | the host's quest; an object: first come | tracker and toasts; the device prompt, greyed with its reason "NAME must do this" (`SetInactiveWithReason`) | built; counters and the host's entity pin built 2026-12-19, not run (`story.md`, "Journal, tracker, markers") | triggers stay the host's (decision 4) |
| A dialogue hub (tier 2, 3) | picks as solo; each guest's cursor is a name in the option's own tag | In the moment within 25 m: the same hub in the game's choice widget, its own cursor, a suggestion; the cast voiced and posed around it; weapons lowered | the host picks, nothing waits | `dialogWidgetGameController`, the option tag, subtitles, the dialog line event on each proxy | built; a timed hub's timer on a guest as the host's, the hub's failure the fallback `choice widget` (2026-12-19, not run) | nothing |
| A cinematic with a locked camera (tier 5) | solo | in the moment: Watching, behind a short black, back on its V as it ends; far away: one offer, "Join NAME" | the host's scene | the scene's own camera track on a camera of the guest's game, the game's subtitles, the regroup's loading screen | built (stream: place, direction, field of view; no depth of field, letterbox or fades: `scene-replay.md` §12) | stays the stream; the shared scene of `parity.md` is not built (decision 2) |
| A ride or set piece on rails | solo | a free seat: "Ride with NAME", seated, fights from the seat; none: it follows in a car of its own, or stands and watches, carried; "Join NAME" at the end if left behind | the host's scene owns the car and its seats; the guest picks by what it does | the game's mount, seats and passenger combat; the loading screen | built; a ride with a seat seen in game 2026-11-22 | the choice is by act alone (a car of its own: follow; on foot: watch), one notice |
| A combat encounter | solo, enemies scaled to the players near | Free: its own weapons; hits go to each NPC's owner; companions are the host's NPCs and target any V; down, revive | each NPC's owner; the host the quest NPCs and the shared game over | the game's combat, the boss bar, the death screen and checkpoint reload on the host | built (`combat.md`, `bosses.md`, `revive.md`) | nothing |
| A stealth section | solo | Free: detection per player, faster per extra V; takedowns, carried bodies | each NPC's owner; the alarm: the host | the game's detection UI, the alarm (`devices.md`) | built (`stealth.md`) | whether a quest's "unseen" condition reads a guest's detection: to measure, then a rule in core |
| A private or romance scene | solo, alone: the others' puppets fade out near it | sees the host "busy", standing where it began; no hold, no offer, no lines | the scene's class (category, actors, `private_actors`); V undressed by the quest, while it lasts (`story::PrivateUndressed`, §13.347) | the party entry | built (the undress signal 2026-12-14, not run) | nothing (the user: private stays private) |
| A braindance, cyberspace, Johnny | solo | in the moment: Watching (the host's view), "Stop watching" frees it; else Free; the host's body sits or is hidden | the host | the watch camera; the notice "NAME is in a braindance" | built (`elsewhere.md`); the editor's layers and UI on a watcher: to measure | a watcher sees the picture only; if the layers do not show, a braindance is offered, not forced |
| A call or a message | solo; a guest may pick up for it | rings on every phone with the caller's portrait; first answer wins; a romance partner's is the host's alone; apart, only calls with no choice | the host's arbiter (`story::CallArbiter`) | `PhoneSystem`: ringtone, the incoming widget, the messenger | built | nothing |
| A choice with consequences | picks; its V's lifepath and attributes gate the options | sees the option taken, lives the consequence for the session (the host's world), keeps none at home | the host | the hub; the host's world on the guest (`HostWorld`) | built | nothing (decision 1) |
| A quest reward | solo | paid by its own game, once, if it took part (within 150 m as the quest moved or ended) | the host's reward event; each game pays its own V | the game's reward (`RPGManager.GiveReward`) and its toasts | built | nothing |
| A point of no return, an ending | the game's own warning, its own save | told once in the warning line; plays the ending as any moment; at the credits it goes home | the host | the host's popup; the trip home's loading screen | built 2026-12-14, not run: the base game's credits end the session (`story::CreditsEndSession`), Phantom Liberty's (q305, q306: the game goes on after them) do not; the base game's point of no return told when the host's quest system runs the checkpoint flagged `pointOfNoReturn` (2 of 4360 checkpoints, q115's and q307's: the quest node hook sees q115's, a phase's; `proto::NoReturn` `kNoReturnCheckpoint`, protocol 51; the rewards screen after an ending the other way, §13.388), Phantom Liberty's (q307's, a scene's own node the quest node hook never sees) by the scene node hook, the same message (§13.405; principle 6's exception; the 124 pausing quest popups told apart only by a journal path were rejected: §13.389); the host's reload keeps the session, every script told it again (research §13.349, `session.md`) | decision 5, plan 7 |
| Joining or leaving mid-quest | told "NAME is on the way"; a leaver's puppet fades | arrives beside the host behind the loading screen, already in the right posture; leaves by its own save, its V's gains with it | the guest | the loading screen; the arrival's fade (`travel.md`) | built (`ArriveBeside`, not run); the posture decided under the loading screen built 2026-12-19, not run (`story::Arrival`, `travel.md`) | nothing |
| The host away (a menu, idle, gone) | pause menu: every game pauses; another menu: its V stays in the world | Free; the story waits; its quest interactions still move an objective while the object is loaded in the host's game; the host gone: home | the host | "NAME paused the game" (`time.md`); the trip home | built | nothing (decision 4) |

## Principles

Beside [`ARCHITECTURE.md`](../ARCHITECTURE.md)'s (1 one decider, 6 feels
native, 7 testable alone), for the story:

1. **Nothing of the story runs on a guest.** One quest system and one
   scene system play it, the host's. Why: a copy takes its own branches
   and runs the scene's quest nodes and events on the guest (§13.180
   [2.5-untested], test 2 [2.5-static]). Forbids: a scene instance on a
   guest, replayed quest nodes, a guest's facts advanced.
2. **The host plays vanilla.** Why: the story's pace is the game's.
   Forbids: votes, ready checks, a prompt or a wait on the host for a
   story moment.
3. **A guest is itself, where it stands.** Its own V and eyes whenever
   the picture is in the world around it; its camera is taken only when
   it is not; it is moved only behind a black or a loading screen. Why:
   principle 2 of the core ("your own V is yours"). Forbids: a tether,
   forced watching of a tier 2 to 4 scene, a visible teleport.
4. **[The rule](#the-rule)**: signals, never lists. Why: a hand entry
   per moment is redone at every patch and never complete (the apartment
   scenes' list already misses four homes). Forbids: a name, path,
   coordinate or id in a rule, in code or in a script.
5. **The game's own surface.** A moment reaches a guest through the
   widget that shows it solo. At most one line of ours per moment, in the
   game's warning line, none where the picture explains itself. Forbids:
   a panel, a story HUD of ours, a log of events.
6. **Script API first; addresses on a budget.** The story holds 13
   hashes, 3 of them hooks (Maintenance budget). A new story mechanism
   brings no address unless it retires one. Why: patch 2.51
   ([`deps.md`](deps.md), "Game patch 2.51"). Forbids: growth like the
   shared scene (8 hashes, a hook inside actor acquisition, a params
   struct built by hand). One exception (the user, 2026-12-20): the scene
   node hook (`scnQuestNode`'s run of its quest node, research §13.405),
   which tells Phantom Liberty's point of no return, a scene's own
   checkpoint the quest node hook never sees; passive, its code compared
   with 2.51's before it goes in.
7. **Rules in core.** Posture, offers, who may answer, who is paid: plain
   functions with doctests; a script gathers, asks, acts (`AGENTS.md`,
   "Decision logic in core").
8. **A lesser path is said** ([`degradations.md`](degradations.md)): each
   mechanism below names its ids; the freeze is core, no session without
   it.
9. **Home is untouched.** Nothing of the host's story enters a guest's
   save; what its V earned does (`quest-carryover.md`, tier 1).

## The mechanisms

General ones only. "Hashes": address-library hashes
([`engine-access.md`](engine-access.md)), hooked ones counted in brackets;
0 means script API, RTTI names and Codeware alone.

<!-- prettier-ignore -->
| # | Mechanism | Rides on | Hashes | Owner | When unavailable |
| --- | --- | --- | --- | --- | --- |
| 1 | **The freeze**: a guest's own story waits, per phase | the quest phase executor (`ExecuteNode` answers as for a disabled node, §13.15 [2.51-offline]) | 4 [1] | each game for its own phases; the story's are the host's | `quest nodes`, `quest freeze`: core, no session |
| 2 | **The mirror**: journal, tracker, pins, calls, texts, lines, rewards | `JournalManager`, `PhoneSystem`, the subtitle and UI boards, `RPGManager.GiveReward` | 0 | host | `quest_freeze = off`: calls, lines, hubs and rewards only |
| 3 | **The posture**: the host's moment said in `StoryState`'s flags, the guest's posture and its one offer from one core function; restrictions worn by the same records | scene tier, `GameplayRestriction` status effects (§13.45), the vehicle state | 0 | the host its moment; each guest its posture | script only; `spectate = off` (chosen) |
| 4 | **The scene stream**: the cast's poses, voiced lines, props, the camera track | the pose stream (the players' own: 2 hooks, not counted here), the dialog line event, a camera entity; the scene's class from its resource (1 hash, the loader's request) | 1 | host (`scene-replay.md`) | `pose stream`: core; `scene privacy`; fallbacks `scene camera missing`, `v lipsync`, `scene voice` |
| 5 | **The hub**: the host's choice hub on the game's widget, cursors as option tags | `dialogWidgetGameController` (two wraps), `UIInteractions` | 0 | host picks | fallback `choice widget` (the hub or its marks undrawn, `story::ChoiceDrawFailed`) |
| 6 | **Quest interactions**: a guest's use asked of the host | `Device.ExecuteAction`, `Inventory.OnInteractionUsed`, `IsQuest`, `IsEntityInScene`; what casts the doer read from bytecode by RTTI (§13.65 [2.5-untested]) | 0 | host judges, first come | `interaction casts`: every use counts as casting, the host does it |
| 7 | **The host's world**: facts, the story's community entries, world nodes, quest prefabs on a guest | `SetFact`, Codeware's community calls, the prefab handler's `SetMode` (§13.111), `questWorldStateSystem`'s setters (§13.193 [2.51-offline]) | 4 | host | `host world`, `host entries`, `quest prefabs`, `world nodes`, their fallbacks |
| 8 | **Whose content**: open world, gigs, activities and side characters by the leader and by class | phase classes and the router rule (RTTI graphs), the conversations table (§13.249 [2.5-static]), a talk choice's condition (the loader's hash, shared with 4), the running choice node's options pass (§13.252 [2.51-offline]), the pin's phase and track (§13.167) | 3 [1] | the leader's world; the story's: host | `conversation options`, `story choices`, `activity marks`, their fallbacks |
| 9 | **Rides**: a seat or follow | the game's mount and seats (`transit.md`) | 0 | the host's scene; the guest's act | a full car says follow |
| 10 | **The trip home**: no save in a session, the guest's own save on every way out, its V's record applied | save locks, `LoadLastCheckpoint`, the game's own XP, item and perk calls | 0 | the guest's game | `v record held`, `v record failed`, `stranded` |

The story's hashes: 3227858325 (hooked), 3144298192, 2987275044,
3749393265, 660547284, 3068201805, 3226605178, 1577588875, 2365013187,
0xD34E2E8C (hooked), 803085170, 3769177737. Outside the count: the pose
stream's two hooks (every puppet needs them) and `scene test` (8 hashes,
one shared, 2 hooked; off by default, a test driver only).

What the design changes in them:

- **3, one function** (built, plan 4). `story::Posture` takes the host's
  flags and tier, the distances, grouped, the ride, the worlds, the staged
  scene and the player's presses, and answers the stance (free, in the
  moment, watching), the reason, the holds and **the one offer** on the
  key: stop watching, leave the scene's camera (Choice1), join, a place to
  watch from, the host's eyes (the phone key, `TandemOfferKey`: never the
  interaction's), the first that holds; one that waits behind
  another is not counted as shown. It replaces the scripts' separate
  decisions (one press took two offers at tier 4, 2026-11-29) and is the
  only place the moment table's "A guest" column is written. The ride's
  offer ("Ride with NAME") stays `Transit.reds`'s (`transit.md`), on the
  phone key too.
- **4, the stream is the only scene path.** No scene instance on a guest
  (principle 1). A skip by the host needs nothing: a guest shows what the
  host's game shows.
- **5, the hub's failure is registered**, not logged (built 2026-12-19:
  `choice widget`).
- **10, one way home.** With the host's world on, every way out loads the
  guest's save and nothing is put back in place (built 2026-12-18); the
  in-place put-backs (journal `RestoreEntries`, activity pins, prefabs,
  the `leave` steps, the gate notices and the stranded step) are a second
  path kept for `host_world = off` and the test roles until `hostworld-*`
  pass, registered as `host world` (decision 7).

## The inventory

Everything hardcoded in the story's handling on `main` (grep of
`scripts/tandem/*.reds`, `core/`, `plugin/src/`, `dist/`, 2026-12-13).
Not counted, being signals: record ids of the game's generic effects and
slots (`GameplayRestriction.*`, `AttachmentSlots.*`), tags (`Cyberspace`,
`Quest`), RTTI class names. `record_names.inc` only names records in logs.

<!-- prettier-ignore -->
| # | Hardcoded | Where | For | Becomes | Why, and what to measure |
| --- | --- | --- | --- | --- | --- |
| 1 | the moment list: scene and phase paths, journal ids (no entry) | `dist/exceptions.txt`, `moment` lines (once `dist/moments.txt`, ini `moment_watch`, `moment_play`) | a moment the posture rule gets wrong | **the exception file** itself (done, plan 3) | already data, already empty |
| 2 | 53 quest phase paths (43 world, 6 activity, 2 gig, 2 story: `mq059`, `mq044_main` under the open world's fixes phase, §13.346), once three hand lists of `core/include/tandem/openworld.hpp` and ini `quest_freeze_allow`, `quest_freeze_gigs` | `dist/exceptions.txt`, `phase` lines | whose content a phase is (the world's, the leader's, a gig, the story's) | **exception, moved out of code** into the exception file (done, plan 3) | a general rule was tried and failed: by the journal's quest types it differs from these verdicts on 823 of 3413 phases; what tells World from Activity is in no type (§13.250 [2.5-static]). The router rule (`story::Router`, node classes read by RTTI) already replaced one list |
| 3 | the side characters' phase path; 61 scenes by path hash with their kind and closed options | `plugin/src/engine/quests.cpp` (`kCharacters`), `core/src/conversations.inc` (`tools/archive/conversations.py`, from `default_dialogs.questphase` and its scenes) | which conversations a guest may hold | **exception, generated** | a run-time classifier was built and taken back: 12 of 61 verdicts changed, a fact's owner is not in the data (§13.250, #652) |
| 4 | 376 world-visible facts, 4,296 community entries, 2,852 world nodes and variants; three install facts left out by name | `core/src/host_world_catalog.inc` (`tools/archive/worldstate.py`, from every quest phase), `core/src/hostworld.cpp` | the host's world on a guest | **generated index, stays** | no moment named: the game's whole data, classed by one rule (written by a story phase, read by a running one, §13.191 [2.5-verified]); two games compare its hash. To measure: whether the facts can be listed at run time, which would leave the graph reading alone offline |
| 5 | each gig's and activity's done facts and pins; each gig's own phase (node path, resource) | `core/src/own_catalog.inc`, `own_gig_phases.inc` (`tools/archive/owncontent.py`) | a guest's own content set done at home; a gig done apart refused there (`progression.md`, "The graph position") | **generated index, stays** | as 4 (§13.248) |
| 6 | 10 quest node class names (`kGatingNodes`), mirrored in `worldstate.py` (`task exceptions:check` compares them) | `core/include/tandem/story.hpp` | what a router's graph may hold | **stays, a signal's definition** | types, not content; each class is looked up in RTTI at startup, a missing one turns the router rule off by its own id, `quest routers` (done, plan 3; the freeze stays) |
| 7 | the gates: facts `q101_done`, `ep1_side_content`, the Watson and Dogtown districts, a notice per gate | `scripts/tandem/StoryWorld.reds`, `core/include/tandem/prefabs.hpp` (`Gate`) | the gate notices, the ride across, the stranded step | **retired** | the host's world (4) opens every gate by the catalogue, no gate named; these speak only with `host_world = off` (decision 7) |
| 8 | romance partners by name: `judy, panam, river, kerry, meredith, prostitute` (scenes), `judy, panam, river, kerry` (contacts); once ini `private_actors`' default, `private_scenes` (empty) and a list in `TandemPhone.HostOnly` | `dist/exceptions.txt`, `actor`, `contact` and `scene` lines | private scenes, calls only the host answers | **exception, moved** into the exception file (done, plan 3) | the game marks no contact or scene as romance (§13.23 [2.5-untested]). A night is told by V undressed by the quest (15 scenes, §13.347 [2.5-static]); Kerry's and Judy's undress nobody: two `scene` lines |
| 9 | Viktor's clinic: a coordinate, facts `q001_ripperdoc_done` and `q101_done` (until 2026-12-18) | `scripts/tandem/Revive.reds` (`NearestRipperdoc`; once `VikSpot`, `VikReach`) | the far respawn | **replaced** (2026-12-18, not run) | the nearest ripperdoc our map shows by its pin's type (core `revive::FarRipperdoc`), else the nearest fast travel point; V put on the navmesh within 3 m of the pin; to measure: the pin's place, an Act 1 map outside Watson (`revive.md`) |
| 10 | 13 scene paths of V's homes (the four bought apartments in since 2026-11-28) | `dist/exceptions.txt`, `scene … home` lines (once `plugin/src/activity_natives.cpp`'s `kApartmentScenes`) | a home's interactions (`activities.md`) | **exception, moved** into the exception file (2026-12-18) | no signal tells them: by category, actors or the facts read none holds; the game's own `apartment_on` is read by 9 of them and nothing else, a fact the run time does not read (§13.392 [2.51-static], `tools/archive/homes.py`) |
| 11 | quest objects by record (empty), once ini `quest_interact_hostonly`, `quest_interact_allow` | `dist/exceptions.txt`, `interact` lines | an object the casting rule gets wrong | **the exception file** (done, plan 3) | one place for exceptions |
| 12 | per boss: NPC types (`Chimera`, `Cerberus`), the bosses' own component classes, Smasher's view angle, a coordinate in Cerberus's scripted kill | `scripts/tandem/Bosses.reds`, `core/include/tandem/bosses.hpp` | boss fights (`bosses.md`) | **stays, outside this design** | the game itself is one class per boss; keyed on type and component, never on a quest. The coordinate: to confirm as the wrapped task's own |

Outside the story: `Races.reds` reads `sq024`'s checkpoint fact
(`activities.md`, Races).

## The exception rule

A hardcoded entry is allowed only when **no signal tells the moment
apart, proven by a general attempt that failed and is recorded** (a
research section with what was tried and how it differed: §13.250 is the
model). Then:

- **Where**: one data file, `dist/exceptions.txt` (shipped beside
  `tandem.ini`; it took in `moments.txt`, the phase lists, the private
  actors and the ini's list keys), never code or a script. A line:
  `KIND KEY VERDICT  # why; date; §section` (the section that records the
  failed attempt); kinds `moment`, `phase`, `actor`, `contact`, `scene`,
  `interact` (`core/include/tandem/exceptions.hpp`,
  `tests/exceptions_test.cpp`). The player's `tandem.ini` may add lines
  (`exception = …`; the older list keys still read), never needed.
- **Generated indexes** (rows 3 to 5) are the other allowed form: written
  by a tool in `tools/archive/` from the game's archives, never by hand,
  their rule in the tool.
- **At a game patch**: `task exceptions:check` (`tools/exceptions.py`, in
  `task check` and CI) fails on an entry that no longer resolves or an
  index that differs unreviewed. What it checks depends on where it runs:
  - **anywhere, CI too**: each line's form, kind, verdict, date and
    research section (a §13.x heading of `docs/research/engine/`), no
    duplicate, no phase path back in `openworld.hpp`, the tools' mirrors
    (`worldstate.py` `GATING_NODES` against `kGatingNodes`, its
    `RUNNING_ROOTS` against the file's phases);
  - **with the archive cache** (`~/.cache/tandem/archive`, a developer's
    machine): a path is a resource of the game (`paths.txt`), a contact
    the start of a journal contact's id (`ownership.json`), an actor
    named by a `.scene` path (else said not checked: actor names are
    inside the scenes); `conversations.inc` regenerated from the cached
    scenes, `host_world_catalog.inc` from the cached scan and
    `own_gig_phases.inc` from the cached phases, each compared with the
    committed one;
  - **with the game's archives** (`-- --host anya`): `own_catalog.inc`
    regenerated, the host's world rescanned.
    What is skipped is printed (`not checked: …`; `-- --strict` fails on
    it). The cache is 2.51's (crawled 2026-12-14, on the game machine
    itself: tools/archive with `--host ''` and TANDEM_RTTI, 2.51's RTTI
    dump): 61 of 61 entries resolve, the three indexes regenerate. A TweakDB record and a
    moment's `quest:TEXT` are resolved by the running game alone.
- What the check reads of the archive cache is kept
  (`~/.cache/tandem/exceptions`): read again where a cached file, a tool of
  `tools/archive`, the RTTI dump or a gig line changed, all of it with
  `TANDEM_CHECKS=always` (`tests/tools_exceptions_kept.sh`).
- **At run time** (`plugin/src/exceptions.cpp`, the first frame): a path
  the game's resource depot does not have, a record its TweakDB lacks, is
  not applied and registers the fallback `story exception stale` with its
  key (a depot that knows none of the paths is not believed); an actor, a
  contact and a `quest:TEXT` are not resolved there; an index of another
  build applies nothing (`host world`, as today). No `exceptions.txt`
  beside the DLL, or one that gives no `phase … world` line (emptied, saved
  as UTF-16; a UTF-8 byte order mark is skipped), turns `quest freeze` off
  (core: no session). Not run in
  game.
- **It only shrinks**: an entry added carries its issue; a signal found
  later removes it.

## Maintenance budget

**At a game patch**, for the story:

1. The `engine:` line: the 12 story features on (`quest nodes`, `quest
freeze`, `quest routers`, `vendor pins`, `story no return`, `quest prefabs`, `world nodes`, `activity marks`, `conversation
options`, `story choices`, `scene privacy`, `interaction casts`). On
   2.51 the 12 hashes then held kept their ids (the 13th, the scene node
   hook's, measured on 2.51: §13.405); what moved was code a check reads
   (the options pass's two instructions) and a helper inlined (the load by
   path): §13.256, §13.270 [2.51-offline]. The two objects with no RTTI
   (the quest context's 0x340 bytes, the running choice node) are the
   fragile ones.
2. The generated tables, by their tools on the new archives:
   `host_world_catalog.inc` (`tools/archive/worldstate.py`), the
   `conversations.inc` (`conversations.py`), `own_catalog.inc`
   (`owncontent.py`), the record names; the exception file's
   entries: `task exceptions:check` does both (The exception rule).
3. `task scripts:check` on the new scripts: every wrap named above.
4. The story's regression scenarios on two instances (plan 1).

**Patch-proof**: core's rules, the protocol, the referee; mechanisms 2, 3,
5, 6, 9, 10 as long as the script names stand (item 3 tells).

**What today's implementation carries that the design retires**:

- the shared scene as a player feature (decision 2): not to build; `scene test` stays the test driver of plan 1;
- every name, path and coordinate in code (The inventory): 2, 8 and 11
  into the exception file, 7, 9 and 10 gone;
- three offers and four script deciders, for one core function (done, plan 4);
- the second way home (decision 7): `RestoreEntries` and its checks, the
  pin and prefab put-backs at the leave, `leave`, `StoryGates`' notices,
  `StrandTick`;
- the audit's guesses: [`scripted-moments.md`](scripted-moments.md)'s rows
  become the probes' results, the "verify" rows closed or filed.

## Decided (the user, 2026-12-13)

Each as recommended, with what was weighed against it; the plan is built
on them.

1. **The host picks a dialogue's option, guests suggest** (as since
   2026-11-18). Not a vote (the host would wait, principle 2; a panel of
   ours, principle 5; no answer for a timed hub), not the player whose V
   speaks (a scene has one player actor, the host's V: §13.180
   [2.5-untested]).
2. **A cutscene reaches guests by the camera stream only; the native
   shared scene is dropped** (`parity.md`, "The top rows, next", 1). It
   cost 8 hashes, a hook in actor acquisition and a per-scene test of what
   may branch, redone at each patch (four of its helpers were inlined by
   2.51, §13.270), needed the stream as its fallback, and what stops a
   running copy is not found (§13.180, test 1 [2.5-verified]).
3. **Nothing is applied to a guest's own story** (tier 1, as since
   2026-11-21); it gets a "done in co-op with NAME" list in the co-op
   menu and a spoiler notice at a join when the host is ahead (stages
   A1's rest and A2 of `quest-carryover.md`): text from the ledger, no
   world change. No skip offers.
4. **The host's V alone fires the story's areas and scenes**; a guest
   moves objectives by its kills and its uses. Not any grouped V (the
   host's V would be in scenes it is not at), not a lead handed over
   (another host). The cost: guests wait for an idle host.
5. **Guests play through the point of no return and the ending as any
   moment, and go home at the credits.** Whether the host's reload after
   the credits can keep the session: to measure (plan 11).
6. **A guest joining while the host is in a moment arrives at once**, its
   posture decided under the loading screen: into a tier 5, Watching;
   into a tier 2 to 4, at the scene's edge, in the moment. Nobody is held
   on a loading screen for a scene of unknown length.
7. **One way home**: the trip home only, the test roles on it too, once
   `hostworld-*` pass on two games; the in-place put-backs go. The cost:
   a loading screen at every leave, as players have today.

## The plan

Committed (the user, 2026-12-13), in order of player value over
cost. Each step ends with scenarios in the
regression set and its rows in `coverage.md`.

<!-- prettier-ignore -->
| # | Step | In-game test (scenarios to write, but those that exist) | Replaces |
| --- | --- | --- | --- |
| 1 | **The moments on real content, two games, 2.51.** The host starts real scenes by test command (`story scene play`, the engine's own create: §13.180 test 1 [2.5-verified] on 2.50), a real guest beside it: a tier 3 conversation with a hub, a tier 5 cutscene, a vehicle scene with and without a seat, a braindance, a private scene. Fix what fails in the rule, never by an entry. | `story-probe-moment-hub`, `-cutscene`, `-ride`, `-ride-full`, `-braindance`, `-private`: both logs' posture lines and a screenshot pair each | the mock-only verdicts; the audit's guesses |
| 2 | **The hub, finished.** The marks on two games, a timed hub, a phone hub; its failure a registered fallback. | **the timer and the fallback built 2026-12-19, not run in game**: doctests (`story_rules_test.cpp`); `story-probe-moment-timed` (mock), not run; `dialogue-marks-*` on a pair still to run | the "marks not drawn" log line |
| 3 | **The exception file and its check** (no game needed). `dist/exceptions.txt` takes in `moments.txt`, the three phase lists of `openworld.hpp`, `private_actors` and the ini's list keys (inventory 1, 2, 8, 11); `task exceptions:check` resolves every entry and regenerates the indexes; `story exception stale` registered; `kGatingNodes` looked up at startup (6). Verdicts unchanged. | **built 2026-12-13, not run in game**: doctests on the same verdicts (`exceptions_test.cpp`, `openworld_test.cpp`, `moments_test.cpp`); `openworld-*`, `story-private*`, `story-gigs-apart` unchanged, to run; `story-exception-stale` (a line naming nothing: not applied, the fallback said), not run | names and paths in `openworld.hpp` and the ini; a patch's silent drift |
| 4 | **`story::Posture`.** One core function and one offer; the scripts ask it. No change a player sees but the offers never colliding. | **built 2026-12-13, not run in game**: doctests (`posture_test.cpp`; its parts' in `restrictions_test.cpp`, `poses_test.cpp`, `story_rules_test.cpp`, unchanged); step 1's scenarios unchanged; `spectate-*`, `story-join`, `story-restrict-*`, `scene-replay*`, `fpp-pose-conversation` to run again (their log lines are the same) | `InMoment`, `Spectator`, `HoldsFor`, `JoinOffer` as separate rules, the scripts' offer logic |
| 5 | **Objectives a guest can read.** Entity-bound pins and objective counters through the journal mirror. | **built 2026-12-19, not run in game**: `proto::QuestObjectives` (protocol 55), doctests (`story_rules_test.cpp`, `prefabs_test.cpp`, `protocol_test.cpp`, `referee_test.cpp`); `story-probe-objective` (the host's counter on the partner's tracker, by test), not run; a pin on a proxy has no test save: a probe on real content | — |
| 6 | **Arriving in a moment** (decision 6). The posture decided under the loading screen; the scene's edge from the staged scene. | **built 2026-12-19, not run in game**: `story::Arrival` (doctest in `story_rules_test.cpp`); `coop-arrive-moment`, `coop-arrive-cutscene`, not run | the arrival beside the host whatever it does |
| 7 | **The endings and the join notes** (decisions 5, 3). The point of no return told once; the credits send guests home; "done in co-op with NAME" in the co-op menu, the spoiler notice at a join. | **the point of no return and the credits built 2026-12-14, not run in game**: doctests (`story_rules_test.cpp`, `protocol_test.cpp`, `referee_test.cpp`); `story-noreturn`, `story-noreturn-host` (the command half of `story-probe-ending`; the guest's record applied at home still to write); the base game's point of no return told by its checkpoint's `pointOfNoReturn` flag; Phantom Liberty's (a scene's node, §13.389) by the scene node hook, built 2026-12-20, not run (§13.405, principle 6's exception; `story-noreturn-pl`, the hook reading a playing scene's quest nodes; the real one needs the host in q307 with a guest); Phantom Liberty's credits leave the session going; **the join notes and "Done in co-op" built 2026-12-19, not run**: `proto::StoryProgress` (protocol 55), `carry::NoteFor`, `carry::DoneInCoop` (doctests `carryover_test.cpp`, `coop_menu_test.cpp`, `protocol_test.cpp`, `referee_test.cpp`); `story-join-notes` (mock), not run | — |
| 8 | **One way home** (decision 7): the gates go (inventory 7). | **built 2026-12-18 as far as the game allows, not run in game**: with the trip home the leave puts nothing back in place (`story.md`, "Going home"); the in-place way kept for a guest whose world stayed its own, registered (`host world`: chosen by `host_world = off`, the test roles' and allowed by `tools/scenario.sh`; state without a join's save). To run: `hostworld-*` on a pair, then the whole regression set with the host's world on (the roles' `host_world = off` dropped); then the in-place code, `leave` and the gates go | the named gates and their facts, the in-place put-backs, `leave`, `StrandTick` |
| 9 | **The last names in code** (inventory 9, 10): the far respawn by the ripperdoc pin's type; a home's scene by what the scene says. Each measured first; one that no signal finds becomes an exception line with its section. **Built 2026-12-18, not run in game**: the far respawn by the pin (`revive.md`, "At a ripperdoc"; doctest `revive_test.cpp`; scenarios `respawn-ripperdoc`, `revive-water`, `respawn-point`); the homes' scenes found by no signal, 13 `scene … home` lines (§13.392; `exceptions_test.cpp`). | the far respawn on a save before and after Act 1; a home's interactions in a bought apartment | Viktor's coordinate and facts; the five apartment scene paths |
| 10 | **Signals for the exceptions left** (inventory 2, 3, 8), one research spike each, recorded whether it holds or fails: romance from the scenes' own data; a phase's class from its node classes. | the tool's verdicts against the file's, 0 differing, before any entry goes; **2026-12-19, offline**: each spike failed and is recorded: a phase's class by node classes (§13.397), a romance contact by the journal's fields (§13.398), a home's scene (§13.392); romance scenes as §13.347 left them (two `scene` lines). The entries stay (`tools/archive/signals.py`) | entries of the exception file |
| 11 | **To measure, then a rule or nothing**: a quest's "unseen" condition and a guest's detection; a braindance's layers on a watcher; the host's reload after the credits; the game's own fade in place of our black (no script lever found, §13.160). | a probe each; **2026-12-19**: "unseen" read offline (§13.396: a combat state, the host's V's by default or a named NPC's, never detection), its probe `story-probe-unseen` (not run); the other three have no static answer (§13.396) and need the game | the black of `Curtain.reds`, if a lever is found |

Not in the plan, by principle: a scene instance on a guest, a vote, a
name in code, a guest's story advanced.
