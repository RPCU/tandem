# Story co-op: the experience

The design of the main story and side quests played together (the user,
2026-12-13): it must read as the game's own, and cost little at a game
patch. What is built is in [`story.md`](story.md) and the files it names;
this file says what the experience is, which general mechanisms carry it,
what they cost, and what changes. A design: nothing here is built by this
file.

Engine facts: research [`engine/story.md`](../research/engine/story.md)
(§13.x, each with its tag there; cited here with the tag of the claim).

## Where it stands (2026-12-13, `main`)

- **Built, on by default** (`dist/tandem.ini`): the freeze, the journal,
  calls and texts, the hub with every player's cursor, restrictions,
  spectating, scene replay, quest interactions, quest prefabs, the host's
  world and the trip home, side characters' conversations, listening in.
- **Run in game against the mock player** (the sweep of 2026-11-22,
  [`coverage.md`](coverage.md)): `story-*`, `dialogue-marks-*`,
  `spectate-*`, `scene-replay*`, `scene-camera`, `scene-face`,
  `interact-*`, `prefabs-*`, `gates-guest`: pass.
- **Run on two real games**: `story-probe-pair` (a call, a line, a hub, a
  reward driven by test command: pass 2026-11-28), `interact-guest-pickup`
  (pass); `pair-scene-look` and `story-scene-play`: run, no verdict.
- **Not run** (`coverage.md`): `hostworld-*`, `pair-listen-*`,
  `openworld-dogtown-host`, `strand-dogtown`, `proof-cutscene-stream`.
  Nothing of the story has a verdict on patch 2.51: its engine access was
  ported offline (§13.256, §13.270 [2.51-offline]).
- **No quest has been played by two games with a verdict.** Every row of
  [`scripted-moments.md`](scripted-moments.md) is still a reading of the
  scripts.
- Where the docs disagree, by the code and the newer record:
  `story.md`'s "Not yet verified in game" list names scenarios
  `coverage.md` records as passed against the mock player (coverage is the
  record); its Safety note counts 26 runs of `hostworld-leave` and
  `hostworld-crash` where `coverage.md` says not run (to settle by a run);
  `scene-replay.md`'s header says off unless asked, `dist/tandem.ini` has
  `scene_replay = on` (the ini wins); `transit.md`'s "no hidden carry"
  ended the ride-along's own carry, while a watcher is still carried with
  the host (`Spectate.reds` `Follow`, on `main`).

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
§13.45 [2.5-untested]). Today the posture is spread over `story::InMoment`,
`Spectator`, `HoldsFor`, `JoinOffer` and the scripts' three offers; the
design makes it one core function (Mechanisms, 3).

## The experience, moment by moment

Host: "solo" means its game shows and asks nothing more than alone. Each
row's "Today" is built unless said; its in-game state is the list above.

<!-- prettier-ignore -->
| Moment | The host | A guest | Decides | Carried by (the game's own) | Today | The design changes |
| --- | --- | --- | --- | --- | --- | --- |
| Free roam between quests | solo | Free: anywhere on the map, its own crowd, traffic, police, gigs and activities apart; the host's journal and tracked quest in its own journal | each its V; the host the story | journal, tracker, map pins, the fast travel offers (`travel.md`) | built | nothing |
| A quest objective in the open world | solo | reads it in its tracker with the game's toast; its kills count (one set of enemies); its use of a quest object is done by the host's V on the host's copy; an area's trigger fires for the host's V alone | the host's quest; an object: first come | tracker and toasts; the device prompt, greyed with its reason "NAME must do this" (`SetInactiveWithReason`) | built; entity-bound pins and objective counters not built (`story.md`, step 2) | pins and counters through the journal mirror (plan 4); triggers stay the host's (decision 4) |
| A dialogue hub (tier 2, 3) | picks as solo; each guest's cursor is a name in the option's own tag | In the moment within 25 m: the same hub in the game's choice widget, its own cursor, a suggestion; the cast voiced and posed around it; weapons lowered | the host picks, nothing waits | `dialogWidgetGameController`, the option tag, subtitles, the dialog line event on each proxy | built; a timed hub's timer on a guest not seen | the timer shown as the host's (to measure); the "marks not drawn" log becomes a registered fallback |
| A cinematic with a locked camera (tier 5) | solo | in the moment: Watching, behind a short black, back on its V as it ends; far away: one offer, "Join NAME" | the host's scene | the scene's own camera track on a camera of the guest's game, the game's subtitles, the regroup's loading screen | built (stream: place, direction, field of view; no depth of field, letterbox or fades: `scene-replay.md` §12) | stays the stream; the shared scene of `parity.md` is not built (decision 2) |
| A ride or set piece on rails | solo | a free seat: "Ride with NAME", seated, fights from the seat; none: it follows in a car of its own, or stands and watches, carried; "Join NAME" at the end if left behind | the host's scene owns the car and its seats; the guest picks by what it does | the game's mount, seats and passenger combat; the loading screen | built; a ride with a seat seen in game 2026-11-22 | the choice is by act alone (a car of its own: follow; on foot: watch), one notice |
| A combat encounter | solo, enemies scaled to the players near | Free: its own weapons; hits go to each NPC's owner; companions are the host's NPCs and target any V; down, revive | each NPC's owner; the host the quest NPCs and the shared game over | the game's combat, the boss bar, the death screen and checkpoint reload on the host | built (`combat.md`, `bosses.md`, `revive.md`) | nothing |
| A stealth section | solo | Free: detection per player, faster per extra V; takedowns, carried bodies | each NPC's owner; the alarm: the host | the game's detection UI, the alarm (`devices.md`) | built (`stealth.md`) | whether a quest's "unseen" condition reads a guest's detection: to measure, then a rule in core |
| A private or romance scene | solo, alone: the others' puppets fade out near it | sees the host "busy", standing where it began; no hold, no offer, no lines | the scene's class (category, actors, `private_actors`) | the party entry | built | nothing (the user: private stays private) |
| A braindance, cyberspace, Johnny | solo | in the moment: Watching (the host's view), "Stop watching" frees it; else Free; the host's body sits or is hidden | the host | the watch camera; the notice "NAME is in a braindance" | built (`elsewhere.md`); the editor's layers and UI on a watcher: to measure | a watcher sees the picture only; if the layers do not show, a braindance is offered, not forced |
| A call or a message | solo; a guest may pick up for it | rings on every phone with the caller's portrait; first answer wins; a romance partner's is the host's alone; apart, only calls with no choice | the host's arbiter (`story::CallArbiter`) | `PhoneSystem`: ringtone, the incoming widget, the messenger | built | nothing |
| A choice with consequences | picks; its V's lifepath and attributes gate the options | sees the option taken, lives the consequence for the session (the host's world), keeps none at home | the host | the hub; the host's world on the guest (`HostWorld`) | built | nothing (decision 1) |
| A quest reward | solo | paid by its own game, once, if it took part (within 150 m as the quest moved or ended) | the host's reward event; each game pays its own V | the game's reward (`RPGManager.GiveReward`) and its toasts | built | nothing |
| A point of no return, an ending | the game's own warning, its own save | told once in the warning line; plays the ending as any moment; at the credits it goes home | the host | the host's popup; the trip home's loading screen | nothing specific; what the host's reload does to a session: to measure | decision 5, plan 6 |
| Joining or leaving mid-quest | told "NAME is on the way"; a leaver's puppet fades | arrives beside the host behind the loading screen, already in the right posture; leaves by its own save, its V's gains with it | the guest | the loading screen; the arrival's fade (`travel.md`) | built (`ArriveBeside`, not run); into a tier 5: not designed | the posture is decided under the loading screen (decision 6, plan 5) |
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
4. **Signals, never lists.** A rule reads what the running game says:
   tier, tags, facts, `IsQuest`, the journal's quest type. A table is
   allowed only when a tool in `tools/archive/` generates it from the
   game's archives, hashed and regenerated at a patch (the user,
   2026-12-06). Why: a hand entry per moment is redone at every patch and
   never complete. Forbids: a quest id, scene path or boss name in a
   rule; a shipped entry in `moments.txt` or the `quest_interact_*` keys
   (an entry is a bug against the rule, with its issue).
5. **The game's own surface.** A moment reaches a guest through the
   widget that shows it solo. At most one line of ours per moment, in the
   game's warning line, none where the picture explains itself. Forbids:
   a panel, a story HUD of ours, a log of events.
6. **Script API first; addresses on a budget.** The story holds 12
   hashes, 2 of them hooks (Maintenance budget). A new story mechanism
   brings no address unless it retires one. Why: patch 2.51
   ([`deps.md`](deps.md), "Game patch 2.51"). Forbids: growth like the
   shared scene (8 hashes, a hook inside actor acquisition, a params
   struct built by hand).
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
| 5 | **The hub**: the host's choice hub on the game's widget, cursors as option tags | `dialogWidgetGameController` (two wraps), `UIInteractions` | 0 | host picks | today a log line: to register as a fallback |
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

- **3, one function.** `story::Posture(host's flags, tier, distances,
grouped, ride, worlds, the player's ask)` answers the posture, the
  reason and **the one offer** on the key (join, ride, watch, stop
  watching). It replaces the scripts' separate decisions (one press took
  two offers at tier 4, 2026-11-29) and is the only place the moment
  table's "A guest" column is written.
- **4, the stream is the only scene path.** No scene instance on a guest
  (principle 1). A skip by the host needs nothing: a guest shows what the
  host's game shows.
- **5, the hub's failure is registered**, not logged.
- **10, one way home.** With the host's world on, every way out loads the
  guest's save: the in-place put-backs (journal `RestoreEntries`, activity
  pins, prefabs, the `leave` steps, the gate notices and the stranded
  step) are a second path kept for `host_world = off` and the test roles
  (decision 7).

## Maintenance budget

**At a game patch**, for the story:

1. The `engine:` line: the 9 story features on (`quest nodes`, `quest
freeze`, `quest prefabs`, `world nodes`, `activity marks`, `conversation
options`, `story choices`, `scene privacy`, `interaction casts`). On
   2.51 the 12 hashes kept their ids; what moved was code a check reads
   (the options pass's two instructions) and a helper inlined (the load by
   path): §13.256, §13.270 [2.51-offline]. The two objects with no RTTI
   (the quest context's 0x340 bytes, the running choice node) are the
   fragile ones.
2. The generated tables, by their tools on the new archives:
   `host_world_catalog.inc` (`tools/archive/worldstate.py`), the
   `conversations.inc` (`conversations.py`), `own_catalog.inc`
   (`owncontent.py`), the record names. The phase lists of
   `openworld.hpp` change only if resource paths do (an expansion).
3. `task scripts:check` on the new scripts: every wrap named above.
4. The story's regression scenarios on two instances (plan 1).

**Patch-proof**: core's rules, the protocol, the referee; mechanisms 2, 3,
5, 6, 9, 10 as long as the script names stand (item 3 tells).

**What today's implementation carries that the design retires**:

- the shared scene as a player feature (`parity.md`, "The top rows, next",
  1): not to build; `scene test` stays the test driver of plan 1;
- `moments.txt` as a table that grows: shipped empty, kept empty;
- three offers and four script deciders, for one core function;
- the second way home (decision 7): `RestoreEntries` and its checks, the
  pin and prefab put-backs at the leave, `leave`, `StoryGates`' notices,
  `StrandTick`;
- the audit's guesses: [`scripted-moments.md`](scripted-moments.md)'s rows
  become the probes' results, the "verify" rows closed or filed.

## Open decisions for the user

1. **Who answers a dialogue.** (a) the host, guests suggest (decided
   2026-11-18, built); (b) a vote; (c) the player whose V speaks.
   Recommended: **(a)**. A scene has one player actor, the host's V
   (§13.180 [2.5-untested]): (c) needs a guest's V cast into the host's
   scene; (b) makes the host wait (principle 2), needs a panel of ours
   (principle 5) and has no answer for a timed hub.
2. **Guests in a cutscene.** (a) watch through the host's camera, the
   stream (built); (b) the same scene played natively on each game for
   scenes with no choice (`parity.md`'s plan: the game's lipsync, cuts and
   depth of field); (c) stay on their own V as extras (`spectate = off`).
   Recommended: **(a) only, (b) dropped**. (b) costs 8 hashes, a hook in
   actor acquisition and a per-scene test of what may branch, redone at
   each patch (four of its helpers were inlined by 2.51, §13.270), needs
   (a) as its fallback anyway, and what stops a running copy is not found
   (§13.180, test 1 [2.5-verified]). Revisit only if (a) looks wrong in
   plan 1.
3. **A guest's own story after quests played as a guest.** (a) nothing
   applied (tier 1, decided 2026-11-21); (b) plus a "done in co-op with
   NAME" list in the co-op menu and a spoiler notice at a join when the
   host is ahead (stages A1's rest and A2 of `quest-carryover.md`); (c)
   skip offers at home (dropped). Recommended: **(b)**: text only, from
   the ledger, no world change.
4. **Who moves the story.** (a) the host's V alone fires its areas and
   scenes; a guest moves objectives by its kills and its uses (built);
   (b) any grouped V counts for an area; (c) the lead handed to a guest
   while the host is away. Recommended: **(a)**. Whether a puppet can
   fire a quest's trigger is to measure, (b) would put the host's V in
   scenes it is not at, (c) is another host. The cost: guests wait for an
   idle host.
5. **The endings.** (a) guests play through the point of no return and
   the ending as any moment and go home at the credits; (b) guests are
   sent home at the point of no return; (c) the session goes on through
   the host's reload after the credits. Recommended: **(a)**, (c) if the
   reload keeps the session (to measure).
6. **Joining while the host is in a moment.** (a) arrive at once: into a
   tier 5 straight to Watching under the loading screen, into a tier 2 to
   4 at the scene's edge, in the moment; (b) hold the joiner on the
   loading screen until the moment ends. Recommended: **(a)**: nobody
   waits on a scene of unknown length.
7. **One way home.** (a) keep both (the trip home, and staying in place
   with the put-backs when `host_world = off`); (b) the trip home only,
   the test roles on it too. Recommended: **(b)** once `hostworld-*` pass
   on two games: half the leave code, one path tested by every scenario;
   the cost is a loading screen at every leave, as players have today.

## The plan

In order of player value over cost. Each step ends with scenarios in the
regression set and its rows in `coverage.md`.

<!-- prettier-ignore -->
| # | Step | In-game test (scenarios to write, but those that exist) | Replaces |
| --- | --- | --- | --- |
| 1 | **The moments on real content, two games, 2.51.** The host starts real scenes by test command (`story scene play`, the engine's own create: §13.180 test 1 [2.5-verified] on 2.50), a real guest beside it: a tier 3 conversation with a hub, a tier 5 cutscene, a vehicle scene with and without a seat, a braindance, a private scene. Fix what fails in the rule, never by an entry. | `story-probe-moment-hub`, `-cutscene`, `-ride`, `-ride-full`, `-braindance`, `-private`: both logs' posture lines and a screenshot pair each | the mock-only verdicts; the audit's guesses |
| 2 | **The hub, finished.** The marks on two games, a timed hub, a phone hub; its failure a registered fallback. | `dialogue-marks-*` on a pair, `story-probe-moment-timed` | the "marks not drawn" log line |
| 3 | **`story::Posture`.** One core function and one offer; the scripts ask it. No change a player sees but the offers never colliding. | doctests; step 1's scenarios unchanged; `spectate-*`, `story-join` | `InMoment`, `Spectator`, `HoldsFor`, `JoinOffer` as separate rules, the scripts' offer logic |
| 4 | **Objectives a guest can read.** Entity-bound pins and objective counters through the journal mirror. | `story-probe-objective` (a counter and a pin on the partner's tracker) | — |
| 5 | **Arriving in a moment.** The posture decided under the loading screen; the scene's edge from the staged scene. | `coop-arrive-moment`, `coop-arrive-cutscene` | the arrival beside the host whatever it does |
| 6 | **The endings.** The point of no return told once; the credits send guests home (decision 5). | `story-probe-ending` (the host's facts and save lock by command; the guest home, its record applied) | — |
| 7 | **One way home** (decision 7). | `hostworld-*` on a pair, then the whole regression set with the host's world on | the in-place put-backs, `leave`, the gate notices, `StrandTick` |
| 8 | **To measure, then a rule or nothing**: a quest's "unseen" condition and a guest's detection; a braindance's layers on a watcher; the host's reload after the credits; the game's own fade in place of our black (no script lever found, §13.160). | a probe each | the black of `Curtain.reds`, if a lever is found |

Not in the plan, by principle: a scene instance on a guest, a vote, a
moment list with entries, a guest's story advanced.
