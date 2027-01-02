# No silent fallback

The rule (the user, 2026-11-22: "we shouldn't have silent failure"; the sync
must be reliably the intended one): whatever runs on a lesser path than the
intended one **registers it**, and the registry is what the player, the
other players, the log and the tests read. A session that runs degraded
without both players knowing, or a test that passes on a fallback path, is a
failure.

Code: the catalogue and the registry `core/include/tandem/degraded.hpp`
(`core/src/degraded.cpp`, `tests/degraded_test.cpp`); the game's one registry
`plugin/src/degradations.{hpp,cpp}`; the scripts' natives
`plugin/src/degraded_natives.cpp` (`DegradedNatives.reds`); what the player
sees `scripts/tandem/Degraded.reds`; the tools `tools/degraded.py`.

## What registers

- A **state** holds for a while: an engine feature this game version turned
  off (`engine-access.md`: `engine::FeatureOff` registers the feature under
  its own name), a path `tandem.ini` switched off, a path the scripts found
  not to work. Listed while it holds, with its first reason.
- A **fallback** is taken for one body, once (a prompt drawn instead of the
  game's own, a vehicle teleported instead of moved): counted, with its last
  reason.
- **Core**: co-op cannot be right without it. **Degraded**: it works, not as
  intended. A fallback is never core.
- **Chosen**: the state is the player's own `tandem.ini` switch (`pose`,
  `quest_freeze`, `native_prompts`). No failure, still
  listed and told, and never hiding a real one: a state that is off for a
  reason nobody chose replaces a chosen one, not the other way round.

One call each, from any thread (they take one lock of their own and write a
log line; a hook on a job thread may call them):

```swift
TandemDegraded.State("vehicle move", "the vehicle layout check failed");  // until Over
TandemDegraded.Chosen("quest freeze", "tandem.ini quest_freeze = off");
TandemDegraded.Over("vehicle move");
TandemDegraded.Fallback("prompt drawn", s"\(label): no prompt for 3 s"); // one body, once
```

```cpp
Degradations::Get().Start("scene privacy", reason);   // End(id)
Degradations::Get().Fallback("no room", reason);
```

A new id is a row of the catalogue (`core/src/degraded.cpp`, appended), a
text in `Text.reds` in English and French (`Tandem-Degraded-Id-<id with
dashes>`) and a row of the table below: `task degraded:check`
(`tools/degraded.py lint`, in CI) refuses an id used and not in the
catalogue, one registered as the other kind, one without its texts or its
row, and one nothing registers. An id the catalogue lacks at run time is
still listed, as `unknown id` (and fails every scenario).

## What follows from an entry

<!-- prettier-ignore -->
| | Core state | Degraded state | Chosen state | Fallback |
| --- | --- | --- | --- | --- |
| Session | **none**: nothing is hosted or joined | runs | runs | runs |
| Log | error when it starts | warning when it starts | warning | warning the first time of an id, debug after |
| This player | the Co-op page's popup and the notice `Session-CoreOff`; in a session: it is left, with the notice `Degraded-CoreEnded` | nothing over the game (the user, 2027-01-02); logged as `Degraded-Off` at its start and at each session's start | logged as `Degraded-Chosen` | logged as `Degraded-Fallback`, the first time of an id (a passing look: not) |
| Kept visible | the Co-op page lists only "Write a bug report" | the status panel: "Runs without: …" | "Runs without (your setting): …" | "Hiccup, N time(s): …" |
| Other players | (no session) | logged as `Degraded-Other` ("NAME's game runs without: …"), a status line while it holds, `Degraded-OtherBack` (neutral) when it ends and that player is still here 2 s on | logged as `Degraded-OtherChosen` (neutral: "NAME plays with this off, by their settings: …"), its status line too | not told |
| A scenario | fails | fails unless `expect_degraded ID` / `allow_fallback ID` | the same | fails unless `allow_fallback ID` |

- **The log**: `degraded: ID is off: REASON` (`is OFF, co-op cannot run
without it` for a core one, `is off by choice`), `degraded: ID is back`,
  `degraded: fallback ID: REASON`, `degraded: player N's game runs without:
A, B (chosen)`; one line when a session is entered and one when it ends,
  `session start: degraded: none` or `session end: degraded: looks, vehicle
move (chosen); fallbacks: prompt drawn x3` (a warning unless `none`; kept
  in `last-session.txt` for the bug report).
- **Core off, no session**: `Runtime::Problems` gets a sentence per core
  state that holds and nobody chose (`degraded::CoreProblem`), so
  `Runtime::Blocked` is true by the same path as a game without Phantom
  Liberty (`release.md`, "Co-op off"): `Runtime::Choose` refuses, the Co-op
  page shows its popup (`TandemDegradedSay.CoreText`, in the player's
  language: `Degraded-CoreOff`, naming the feature and the reason) and only
  "Write a bug report". A session `tandem.ini` chose is dropped at the first
  frame's check (`Runtime::RecheckChoice`) and the player reads
  `Session-CoreOff` when their V is in the game. A core feature found off
  while a session runs (the quest freeze at its first use) is said and the
  session left (`TandemDegradedSay.Tick`, `CoopLeaveSaying`). The process
  never ends for it. `compat = off` (developers) ignores the block as it
  does the others: the game then hosts or joins, and tells everyone.
- **The other players**: `proto::Degraded` (appended, protocol 19, Event
  channel, the combat path as `CarPaint`): a player and the states that hold
  in its game, each an id and two flags (`kDegradedChosen`,
  `kDegradedCore`), sorted by id, 32 at most. Each game says its own from
  its join and at every change (`NetThread`: `Registry::Wire`, sent when it
  differs from what was last said); the host stamps who, tells every other
  game (never back) and keeps everyone's for late joiners and resyncs
  (`Endpoint::Degradations`, `SendDomainsTo`); a repeat is applied nowhere;
  an empty list is kept nowhere; forgotten when the player goes. Not kept in
  a session recording (`play::KeepsSession`). The version was bumped though
  the message is appended: a game of 18 would stay silent about what it
  runs without. Tests: "what a game runs without survives encoding…"
  (`protocol_test.cpp`), "…reaches everyone once, late joiners too, and goes
  with it" (`progress_test.cpp`), "referee: what a game runs without is its
  own word, passed on, never back" (`referee_test.cpp`).
- **On screen**: only what ends or refuses the session (`Session-CoreOff`,
  `Degraded-CoreEnded`: class `Now`, `strings.md`, "Notices"). The rest never
  pops up during play: the status panel keeps it, for both players, and the log
  says it in the notice's words, `(log only)`.
- **Told** (`Degraded.reds`; its words and the session's end core's,
  `degraded::NoticeOf`, `EndsSession`): `TandemDegradedSay.Tick` every tick of a
  session says what `TandemDegraded.TakeNews` queued (a state that started
  or ended, the first fallback of an id, another player's game), one
  notice at a time: entries of one kind about one game in one sentence, the
  next 6 s later. A passing look, over
  before its notice would be read or worth less than it, has no notice
  (`degraded::Notices`; the rest as any fallback: log, status panel, tests):
  `arms look`, `clothes late`, `corpse pose` (a dead body's pose stays, but
  a player can do nothing about it), `face shape`, `game key`, `seat stuck`,
  `rider upright`. **Notices** on a bad
  day (`degraded::Pacer`, its doctest in `tests/degraded_rules_test.cpp`):
  at most 3 such notices within 60 s; past them, everything queued is told
  once as a count (`Degraded-Many`, the entries' `many`), then nothing new
  until 60 s have passed (it stays queued); a batch that ends the session
  is never held back and is told first. **Another game's state over**
  waits 2 s (`TandemDegradedSay.TellBack`): what a game ran without is forgotten
  as its player leaves, crashes or loses its line (`net_thread.cpp`, and the
  host's word to the other guests), and that is not told: "NAME left" says
  it. **What another game runs without** waits up to 5 s for its player's
  name (`TellTheirs`; it can come before the join's), and is dropped, from the
  count too, once `TandemDegraded.Entries` no longer has it (it ended, or
  that player left). Where an id's words say "you", another player's game has
  its own (`Degraded-Theirs-…`). The states
  that hold are queued again when a session is entered. The
  status panel (`TandemCoop.StatusLines`, the pause menu's Co-op page and
  `cmd coop status`) keeps a line per entry, solo too.

## Why these are core

A feature is core when a session without it shows the other player
something that is not what happens, with nothing the player can do about it:

- **puppet movement**: remote players and NPC proxies stand where they
  spawned. Nothing of a shared world is left.
- **pose stream** (when `pose = on`): no body pose is read or shown; every
  puppet slides in its stock stance. `pose = off` is the documented lesser
  mode (stock animations), a choice.
- **quest nodes** (when `quest_freeze`, `scene_privacy` or `scene_replay`
  asks for the hook): no quest node is seen, so no freeze, no private
  scene, no replay, no phase notes: the story sync has nothing to stand on.
- **quest freeze** (when `quest_freeze = on`): a guest's own quests run
  beside the host's, which changes its own save's story. A host needs no
  freeze, but a game whose quest layouts differ needs another tandem either
  way, and one rule for both roles is the one the player can read.
- **The protocol** is core by the handshake: a guest of another version is
  refused in words (`release.md`, "At a join"). **The natives** are checked
  before a build leaves (`task natives:check`, CI) and the scripts' and
  build's fingerprints are compared at a join (`Install`, a warning); at
  run time, the installed scripts' native declarations are compared with
  the RTTI the DLL registered once at the first frame (`scripts natives`,
  degraded: a type the check cannot name is compared by count only).

Degraded, not core: **vehicle move** (teleports still show the car where it
is), **looks** and **look keys** (stand-in bodies), **quest prefabs** (the
guest is told `Prefabs-Missing` and watches from outside), the rest of the
table.

## The ids

`tools/degraded.py ids` prints the catalogue. Engine features keep their
names of `engine-access.md`.

<!-- prettier-ignore -->
| Id | Class | Kind | Registered by | The lesser path |
| --- | --- | --- | --- | --- |
| `puppet movement` | core | state | `engine/hooks.cpp` (layout, hashes) | remote players and NPC proxies do not move |
| `pose stream` | core | state | `engine/posestream.cpp`; chosen: `pose = off` | no body pose read or shown |
| `quest nodes` | core | state | `engine/quests.cpp` | no quest node seen: no freeze, no scene privacy or replay |
| `quest freeze` | core | state | `engine/quests.cpp`; `exceptions.cpp` (no `exceptions.txt` beside the DLL, or one with no `phase … world` line: the freeze's phase lines); chosen: `quest_freeze = off` | a guest's own quests run beside the host's |
| `clip lengths` | degraded | state | `engine/animation.cpp` | a puppet's gait keeps its default pace |
| `looks` | degraded | state | `engine/look.cpp` | nobody is dressed: stand-in bodies |
| `look keys` | degraded | state | `engine/look.cpp` | our own look is not read or sent |
| `own look` | degraded | state | `engine/ownlook.cpp` `InstallOwnLook`, `CheckOwnLook` (the hooks on the game's customization controllers) | a partner of our V's own sex wears our V's hair, face and body under its own, and draws our arm cyberware |
| `look variants` | degraded | state | `engine/variants.cpp` `InstallLookVariants` (the hook on what builds a body's appearance) | a copy of an NPC rolls its own variant of its look: other colours or clothes than on its owner's game (../research/engine/appearance.md §13.530) |
| `arm tint` | degraded | state | `engine/armtint.cpp` `CheckArmTint` (a mesh's and a material's layout, the loader) | a partner's styled arms are drawn in our own V's two colours while ours are styled too (../research/engine/appearance.md §13.462) |
| `look shape` | degraded | state | `engine/look.cpp` `CheckLookShape` | the shape of our V's face and its breast size are not sent: the others see the default ones |
| `third-person mark` | degraded | state | `engine/access.cpp` | a puppet's clothes may stay first-person ones |
| `quest prefabs` | degraded | state | `engine/prefabs.cpp` | a guest does not see the host's quest interiors |
| `community switch` | degraded | state | `engine/communities.cpp` | people the story has moved on are not switched: an activity our own game finished in a session stands there again at home under a done pin (`quest-carryover.md`), a guest's own story people stay in the host's world (`story.md`) |
| `world nodes` | degraded | state | `engine/worldstate.cpp` | a guest in the host's world keeps its own story's world nodes and prefab variants (a quest's barricades, set dressing) |
| `workspots` | degraded | state | `engine/workspots.cpp` | an NPC's workspot is not read |
| `physics watch` | degraded | state | `engine/physics.cpp` | a long physics pause is not watched |
| `transform guard` | degraded | state | `engine/guards.cpp` (Wine) | the engine's own crash on an expired entity is not guarded |
| `dismemberment guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on an NPC detached in the middle of an action is not guarded (`../research/engine/re.md` §13.142) |
| `slide guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on an NPC proxy seated in a vehicle is not guarded (`../research/engine/npcs.md` §13.154) |
| `vehicle teleport guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on a vehicle teleported while its physics are not ready (a car just spawned or being removed) is not guarded (`../research/engine/puppets.md` §13.198) |
| `vehicle camera guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on V's vehicle camera when the vehicle under V is gone is not guarded (`../research/engine/vehicles.md` §13.474) |
| `root owner guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on an attached entity whose root has no owner, seen as a vehicle's part came off, is not guarded (`../research/engine/vehicles.md` §13.651) |
| `parts guard` | degraded | state | `engine/partsguard.cpp` | the engine's own crash on a body with more than 192 parts that hang from no other is not guarded (`../research/engine/appearance.md` §13.533) |
| `kinematic force guard` | degraded | state | `engine/forceguard.cpp` (PhysX3_x64.dll's code) | a force on a body held kinematic (another game's car, a prop another game moves) is not stopped: the physics step can crash (`../research/engine/vehicles.md` §13.237) |
| `scripts natives` | degraded | state | `scripts_check.cpp` | the installed `*Natives.reds` declare natives this DLL does not register as they say (another release's scripts): each difference logged (`scripts natives: …`), checked once at the first frame (`natives::Compare`, `tests/natives_contract_test.cpp`) |
| `hunter count` | degraded | state | `engine/guards.cpp` (code) | after our V went down, the engine no longer says who hunts it: tandem looks for its hunters around it (200 m) instead (`Hunted.reds`, `../research/engine/stealth.md` §13.527) |
| `partner hits` | degraded | state | `engine/guards.cpp` (code) | with friendly fire on, our V's guns and most of its blows pass a partner by as they do any friend; grenades, explosions, thrown blades and the swings the scripts sift still hurt them (`combat.md`, "A partner's hit"; `../research/engine/combat.md` §13.562) |
| `targeting guard` | degraded | state | `engine/guards.cpp` | the engine's own crash on V taking control before the targeting system is attached to the world (at a load) is not guarded (`../research/engine/re.md` §13.244) |
| `partner riders` | degraded | state | `engine/riders.cpp` (code, classes) | a crowd car of ours near another V and far from ours has nobody at its wheel on either game (`../research/engine/traffic-police.md` §13.221) |
| `npc rarity` | degraded | state | `engine/rarity.cpp` (code, class size) | an NPC's copy keeps the rarity its own body got: boss bars, boss rules and the damage a rarity scales can differ from its owner's (`../research/engine/combat.md` §13.223) |
| `lipsync` | degraded | state | `engine/lipsync.cpp` (code, class sizes, RTTI layouts) | every V line voiced on a puppet leaves its mouth still (each also a `v lipsync`; `fpp-poses.md`, "V's face"; `../research/engine/story.md` §13.331) |
| `weather change` | degraded | state | `engine/weather.cpp` (code, class sizes) | a guest whose own weather was changing as it joined may see another sky than the host's for a minute, and blends into the host's changes over 10 s (`world.md`, "Weather"; `../research/engine/time.md` §13.541) |
| `rain wetness` | degraded | state | `engine/weather.cpp` (code, class sizes) | a guest's streets are as wet, its puddles as big, as its own rain made them since it joined (`world.md`, "Rain"; `../research/engine/time.md` §13.341) |
| `ride frame` | degraded | state | `engine/ride_frame.cpp` (hash; our updates never run once asked for) | the car our V rides in that another game drives keeps being moved by the script tick, after the game placed V in it: one frame late against the camera (`vehicles.md`, "The ride's frame"; `../research/engine/vehicles.md` §13.451) |
| `engine time` | degraded | state | `engine/ride_frame.cpp` (`FrameInfo.details` absent, or a step not finite, below 0 or past `VehicleTrack::kResetS`, on every one of a running world's first 600 frames or 300 in a row; our PreBuckets update never run in 600 engine frames; read in that update, so `ride frame` off turns it off) | a car another game drives moves by our frame's render step (`VehicleTrack::kMaxFrameS` at most), our clock read's spread drawn as unevenness at speed, not by the engine's own time (`vehicles.md`) |
| `vehicle lamps` | degraded | state | `engine/lamps.cpp` (code, class sizes) | the brake and reverse lamps and the indicators of a vehicle another game runs stay dark here, and ours are not said; its horn and doors still are (`traffic.md`, "Lamps, horn and doors"; `../research/engine/vehicles.md` §13.400) |
| `dissolve` | degraded | state | `engine/dissolve.cpp` (class size, parent) | a proxy car that comes into our sight within 50 m appears at once instead of dissolving in (`traffic.md`, "Coming into sight"; `../research/engine/story.md` §13.23) |
| `vehicle turret aim` | degraded | state | `engine/turret.cpp` (code, class size) | a vehicle's own guns turn to a remote gunner's aim only when they fire; between shots they follow their driver's camera (`vehicle-combat.md`, "A guest on someone else's gun"; `../research/engine/vehicles.md` §13.407) |
| `radio song position` | degraded | state | `engine/radio_song.cpp` (startup: code, call target, class sizes, the radio tracks' metadata layout; held for the run, nothing at run time) | a passenger hears the driver's song from where its own game starts it, not at the driver's point (`vehicles.md`, "Radio"; `../research/engine/vehicles.md` §13.409) |
| `stealth scaling` | degraded | state | `StealthScaling.reds` `KeepOurs` (our V without a visible object to carry Visibility × the session's multiplier four checks in a row) | the NPCs our game runs notice our V at single-player speed; over once it holds (`stealth.md`, "Stealth scaling") |
| `shot rounds` | degraded | state | `Shots.reds` `SayRounds` (3 of a proxy's own ranged hits reached our V though every proxy's `AIWeapon.Fire` is dropped: another path) | a proxy's own shots at our V within 3 s of a shot handed to us count as that shot's (`../research/engine/combat.md` §13.230) |
| `dispose gate` | degraded | state | `engine/guards.cpp` | the engine's own crash on a car removed while the world detaches is not guarded (`../research/engine/vehicles.md` §13.157) |
| `anim trace` | degraded | state | `engine/trace.cpp` (asked for and off) | no animation trace, no mirror |
| `vehicle move` | degraded | state | `engine/vehiclemove.cpp` (layout, hash); `System.reds` `MovePath` (5 bodies and none followed); when asked for (`vehicle_move = kinematic`, the default, or `velocity`) | the engine's move asked for, unavailable: vehicles are teleported every frame |
| `crowd spawners` | degraded | state | `engine/crowd.cpp` (code, vtable) | where another game runs the street, our own traffic and parked cars still spawn there and are removed out of sight (`../research/engine/traffic-police.md` §13.158) |
| `crowd agents` | degraded | state | `engine/crowd.cpp` (code digests) | where another game runs the street, our own crowd's cars and passers-by already there stay: removed behind the crowd's back, the game crashes (`../research/engine/vehicles.md` §13.192) |
| `node props` | degraded | state | `engine/nodeprops.cpp` (code, RTTI sizes and offsets) | props that are world nodes (most of a street's clutter) are not shared: each game moves its own (`props.md`, "World nodes"; `../research/engine/devices.md` §13.212) |
| `prop filters` | degraded | state | `engine/nodeprops.cpp` (code by digest and bytes: the body property read, its proxies' and actor's reads, `IsQueryable`'s calls; off with `node props`) | a held world node body's own filter is not read: only one whose node names it is zeroed, any other held colliding (`prop held colliding`; `props.md`, "World nodes"; `../research/engine/devices.md` §13.421) |
| `journal set alone` | degraded | state | `engine/journal.cpp` (code bytes of the one-entry setter) | a guest's leave puts its journal back through `ChangeEntryState`'s rules: an Active entry under a finished one cannot come back, the leave says its story was not put back and saving stays locked until a save is loaded (`story.md`, "Saves"; `../research/engine/story.md` §13.99) |
| `ragdoll state` | degraded | state | `engine/ragdoll.cpp` (code, each component's vtable slot) | bodies are neither read nor laid as their owner's lie: each copy lies as its own fall left it (`../research/engine/presence.md` §13.162) |
| `activity marks` | degraded | state | `engine/mappins.cpp` (layout, hash; a fault of the setter) | a grouped guest's map shows its own NCPD activities, not the host's world's (`story.md`, "Open-world activities") |
| `host entries` | degraded | state | `HostWorld.reds` (tandem.ini `host_entries = off`, chosen) | a guest in the host's world has the host's facts (areas, gates) and its own story's people |
| `host world` | degraded | state | `VRecord.reds` (no save of our own world before the join, or it failed; over when a later session's host's world applies); chosen: `HostWorld.reds` (a guest in a session with `tandem.ini` `host_world = off`, the test roles' until `hostworld-*` pass) | a guest's world is its own story's: its gates, areas and story people; the gates' notices and the ride in the host's car are the way across; its leave is the second way home, in place (`story.md`, "Going home") |
| `pose data` | degraded | state | `engine/poses.cpp` (RTTI: a class or property not in this game) | every workspot and scene reads as unread: a puppet in a workspot or a first-person cinematic is hidden (`fpp-poses.md`) |
| `scene test` | degraded | state | `engine/scenetest.cpp` (hash, layout; asked for by `scene_test = on` only) | the test commands `story scene play …` start no scene; nothing of a session uses them |
| `bike seat` | degraded | state | `engine/slots.cpp` (layout); chosen: `pillion = off` | bikes are left as the game made them: nobody can ride on the back of a partner's bike (`vehicles.md`, "On the back of a bike") |
| `body slots` | degraded | state | `engine/slots.cpp` (layout) | a puppet's body gets no grapple slot: a grappled NPC is held in front of it, teleported each tick (`grapple held`) |
| `drawn prompts` | degraded | state | `Prompts.reds` (`prompts.tweak` not loaded; the test command `prompts off`); chosen: `native_prompts = off` | prompts on players and vendors drawn by tandem |
| `attitude relations` | degraded | state | `Attitudes.reds` `Declared` (did NOT take; "in part" is the save's run-time changes, carried by the runtime copy) | attitudes copied agent by agent (`npcs.md`) |
| `scene privacy` | degraded | state | `engine/scenes.cpp` | every scene counts as important |
| `conversation options` | degraded | state | `engine/conversations.cpp` (layout, hash) | a side character's conversation with a quest's talk choice is refused whole on a guest (`story.md`, "A guest's own story waits") |
| `story choices` | degraded | state | `engine/storychoices.cpp` (hook: the running choice node's options pass; layout: its code, the node and its manager, RTTI, the scene system's scene list) | a quest's scene already under way on a guest keeps its talk choices (`story.md`, "A guest's own story waits") |
| `quest routers` | degraded | state | `engine/quests.cpp` `CheckQuests` (RTTI: one of `story::kGatingNodes`' classes, or `graphGraphResource.graph`, `graphGraphDefinition.nodes`, `questPhaseNodeDefinition.phaseGraph`, not in this game) | no phase is read as a router (`story::Router`): what one starts waits on a frozen guest as the story's (Phantom Liberty's `ep1_open_world`: Dogtown's vendors, encounters, sandbox activities and Mr. Hands' gigs); the freeze itself stays |
| `quest phase tree` | degraded | state | `engine/quests.cpp` `CheckPhaseTree` (no quest node hook layouts, a hash missing, or the bytes at 0x142c42ae0+0xEA or 0x142c6eb30+0x64 not 2.51's), `LearnRunning` (a running phase's child not one node id deeper) | the gigs done apart are learnt as their nodes run, not from the running phases when told: a gig phase already running is refused at its next node (`progression.md`, "The graph position") |
| `vendor pins` | degraded | state | `engine/quests.cpp` `CheckQuests` (RTTI: `questJournalNodeDefinition.type`, `gameJournalPath.realPath` and `className`, or no journal kind's `path`, not in this game) | a side character's journal node is not read by its path (`story::CharacterJournal`): a named vendor's service point pin waits on a frozen guest as the story's, and the conversations behind one (the Japantown junk shops', Christine Markov's, Fingers': research `engine/story.md` §13.445) never start for its V; the freeze itself stays |
| `story no return` | degraded | state | `engine/quests.cpp` `CheckNoReturn` (RTTI: `questCheckpointNodeDefinition.pointOfNoReturn`, a `Bool`, not in this game; or the quest node hook's layouts off; or `scnQuestNode.questNode` not at +0x48), `InstallSceneNoReturn` (the scene node hook's hash missing, its code not 2.51's, or not hooked); `main.cpp`, switched off with the hook (`quest_freeze`, `scene_privacy`, `scene_replay` all off) | the host's point of no return is told to its guests only by the rewards prompt after an ending (`story-coop.md`): in a campaign they hear of the ending at its credits; the scene node hook alone off: Phantom Liberty's only |
| `game version` | degraded | state | `main.cpp` `CheckInstallation` (`compat::Check`: the game's file version newer than `compat::kGame`, same major) | the game runs a patch tandem was not checked against: every engine feature whose startup check found it changed is off (its own entry), the rest runs unproven (`release.md`, "At startup") |
| `interaction casts` | degraded | state | `engine/casts.cpp` | every interaction counts as casting its doer |
| `scene voice` | degraded | state | `story_natives.cpp` | V's voice in a replayed scene is the game's pick |
| `nameplate projection` | degraded | state | `PartyHud.reds` (no carrier on the HUD, no slot; `presence hud projection script`) | nameplates placed by our own projection, not the engine's (`presence.md`) |
| `prop velocity` | degraded | fallback | `Props.reds` `Give` (the body's native `SetLinearVelocity` not there) | another V's push on that body given as an impulse of a nominal 10 kg (`props.md`) |
| `prompt drawn` | degraded | fallback | `Prompts.reds` (`Adopt`, `Fallback`), `Body.reds` | one body's prompt is drawn |
| `vehicle teleported` | degraded | fallback | `VehicleMoves.reds` `MoveBody` (a body that does not follow with its physics on, a move refused; one whose physics the engine has off is teleported only until they are back, not a fallback), `Vehicles.reds` | one vehicle teleported, not moved |
| `ram too fast` | degraded | fallback | `VehicleMoves.reds` `PutBack` (`ramming::kTooFast`, 60 m/s) | a partner's car our car ran into, let loose, read faster than any car: put back and held, a wall for that hit |
| `street body respawned` | degraded | fallback | `Traffic.reds` `Check` | a street vehicle's body was gone, spawned again |
| `optics own eyes` | degraded | state | `Optics.reds` `CheckAim` (through a partner's optics, the targeting look-at lies on our own V's eyes' ray, not the view's, twice in a row; over once it lies on the view's) | scans and quickhacks reach what our V sees, not what the view shows: the look stays a view ([`remote-views.md`](remote-views.md), "Through a partner's optics") |
| `scene sections` | degraded | state | `engine/scenelook.cpp` (hashes, the scene system's vtable and listener registry, the code that reads its events; research `story.md` §13.415) | a watching guest is not told which section of the host's scene plays, nor since when (`scene-replay.md`, "Sections") |
| `scene fades` | degraded | state | `engine/scenelook.cpp` (RTTI: `questRenderFxManagerNodeDefinition.type`, `questSetFadeInOut_NodeType`'s fields) | a watching guest does not see the host's scene fade (`scene-replay.md`, "Look") |
| `scene grip` | degraded | fallback | `Scenes.reds` `CheckGrip` (the item's root component set from the host's grip, not where it was wanted a tick later) | one prop sits in a proxy's hand as the item's own grip puts it (`scene-replay.md`, "Grip") |
| `gunner guns idle` | degraded | fallback | `Wheels.reds` `WatchGuns` (our car with mounted guns, a remote gunner aiming, `TandemWheels.GunAims` still for 3 s once its weapons are in their slots, or its weapons not slotted 15 s after the gunner began to aim; the reason says which, and whether a burst's shots are pending, `GunsState`) | our guns neither turn to the gunner's aim nor, while its weapons are not in their slots, fire for it (`vehicle-combat.md`, "A guest on someone else's gun"; research `vehicles.md` §13.407) |
| `taken car copied` | degraded | fallback | `Seats.reds` `OwnCar` (a partner sits in a street car of that record within 8 m whose `TrafficGone{taken}` did not come in 3 s) | a copy of the partner's car spawned where the street car stands: two bodies in one place (`traffic.md`, "A car a player takes") |
| `choice widget` | degraded | fallback | `Dialogue.reds` `DrawMarks`, `ApplyHold` (the game's choice widget missing, without a hub of ours' id, or its options never spawned, for `story::kChoiceDrawGrace` 3 s; a hidden widget or hub is the game's, never one), once per hub | the options or the other players' cursors missing on screen; the choice itself still goes through the host (`story.md`, "Dialogue choices") |
| `proxy respawned` | degraded | fallback | `Npcs.reds` (`Check`, `Respawn`) | a proxy lost its body or did not wake up |
| `npc state polled` | degraded | fallback | `NpcAnims.reds` `Sample` | a change the events missed, caught by the 2 s poll |
| `loot not shared` | degraded | fallback | `Loot.reds` `Drop`, `SpawnCopies` (our copy of a bag the game would not drop); `net_thread.cpp` (the host's record of dropped bags full, 256: `Endpoint::WorldItemsRefused`); `SharedLoot.reds` `Look` (no list of a thing 10 s after it was asked for), `Alone` (a container the game spawned in one world, our V beside it) | items dropped the game's usual way; a copy not made, what its holder was given taken back; a bag past the full record left in its dropper's world alone (kept there at the session's end); a thing's loot our own game's roll, no other player's |
| `bike seat kept` | degraded | fallback | `PillionSeat.reds` `Take` (ten refusals, 0.2 s apart, after the session) | one bike keeps the seat a session gave it until it goes; nothing leads there (`vehicles.md`, "On the back of a bike") |
| `vending can` | degraded | fallback | `Loot.reds` `SpawnCopies` (no copy of the machine within 30 m of our V, 5 s after its can was said) | another V's can lies in a bag where it fell, not dropped by the machine (`loot.md`) |
| `record substituted` | degraded | fallback | `plugin/src/mods.cpp` (every substitute the resolver decides), `Npcs.reds` (an attack), `Loot.reds`, `Paint.reds`, `StatusVisuals.reds`, `Trade.reds` | another game's record unknown here (`mod-compat.md`) |
| `trade unheld` | degraded | fallback | `Trade.reds` (`Apply`) | a commit giving items the seat did not hold for it: never by the seat's rules (`trade::Settle`, [`trade.md`](trade.md)) |
| `look not received` | degraded | fallback | `System.reds` `StandIn` ("no look received") | a stand-in body; the mock player's case (allowed in every scenario) |
| `stand-in look` | degraded | fallback | `System.reds` `StandIn` (a look that has no body, still no look) | a stand-in body, or hidden |
| `face shape` | degraded | fallback | `Outfit.reds` `Shape` (Codeware's `ApplyMorphTarget` found no morph target manager on the body) | the player's face and body keep the default shape |
| `clothes late` | degraded | fallback | `Dressing.reds` `Drive` (not all on 3 s of running world after a new body's look, 1.5 s for a body built again: `puppets::DressStep`) | the player is shown as it is, a garment missing until it comes |
| `look twice` | degraded | fallback | `Dressing.reds` `CheckHead` (a second after a partner's body is shown: `TandemPuppetParts.TwoHeads`) | a partner's body has two heads one in the other, our own V's look under theirs: every scenario with a partner fails on it |
| `arms look` | degraded | fallback | `plugin/src/engine/look.cpp` `CollectKeys` (the arms group of our V's arm cyberware, `puppets::ArmsGroup`, gives no keys); `Arms.reds` `See` (the arm cyberware in a puppet's hand shows none of its hands for 5 s) | the others see our V's plain arms, not its cyberware's, while holstered; or we see a partner's own arms while its cyberware is drawn |
| `johnny look` | degraded | fallback | `System.reds` `SpawnPuppet` (`Character.TandemJohnny` missing from TweakDB) | the player as Johnny shows its V |
| `partner call` | degraded | fallback | `Holocall.reds` (`PartnerContact` null: `gameJournalContact` not as measured) | a partner's link request rings as a notice and hints, not as the phone's own call (`comms.md`, "The call on screen") |
| `wanted stars` | degraded | fallback | `PartyHud.reds` `Wanted` (the game's wanted bar not found on the HUD) | a wanted partner's level written in its party entry, not drawn as the game's stars (`police.md`) |
| `placed entry shared` | degraded | fallback | `Npcs.reds` `Admitted` (every member id of its community entry taken: `regions::kEntryMembers` NPCs of it still shared, or dead in the session; `TandemRegions.PlacedFree`) | shared as an ordinary NPC: no twin in the other games, its death not kept by the ledger (`regions.md` §13, 3) |
| `corpse pose` | degraded | fallback | `Corpses.reds` (a body that lies on this game as on no other, our V within 70 m: neither laid as told nor read in ten tries, `presence::SettleBody`; the owner: one held, never read; a copy given up unlaid after its second try: gone, the session over); no notice (`degraded::Notices`) | the body lies as its own ragdoll left it (`regions.md`, "Corpses") |
| `held back acts` | degraded | fallback | `Npcs.reds` `CheckCalm` (one of our own held back in the world is in combat since it was put out of its fight, `TandemProxies.OutOfFight`, its time running outside a scene, or its brain or threats on; by its state alone, `TandemVisibility.OnlyItsState`, it is calmed with a debug line) | put at rest again; it stays unseen, its shots dropped (`regions.md`) |
| `held back stays away` | degraded | fallback | `PuppetVisibility.reds` `CheckBack` (one shown again, ours or a proxy: a part of it still off two seconds later, asked twice; its targeting parts and its ragdoll in a vehicle only once it is out, the game keeps a passenger's off) | that NPC may not be hit, or stands still, until it streams in anew |
| `rider upright` | degraded | fallback | `Npcs.reds` `ShowSitting` (core `npcs::DrawsRider`: its hips read upright, or not at all, 5 s after it sat), once a session | that rider and any like it stay out of sight, their car looks driverless; on a bike they are shown as they are, standing maybe (`traffic.md`, "Occupants") |
| `downed pose` | degraded | fallback | `Revive.reds` `StandsDown` (a downed partner's puppet that is to lie in a workspot, core `revive::DownedPose`, and has not for 8 s) | its puppet stands (`revive.md`). Lying there because no pose of theirs shows it is the intended way, no fallback |
| `limb cut unshared` | degraded | fallback | `Outcomes.reds` `SendCut` (the owner's cut is part of a limb, no whole one: vanilla never asks for one) | the copies keep those bodies (`combat.md`, wounds) |
| `body incomplete` | degraded | fallback | `Body.reds` (no donor, no visible object, no Character extension, no influence obstacle to copy) | the puppet glides, NPCs do not see it, or our NPCs walk through it |
| `workspot not entered` | degraded | fallback | `NpcAnims.reds` `Step`, `Enter` (no component: a hand-over's body of the game's own until `Rebody`; the resource refused); `Npcs.reds` `WaitUnseen` (a rider not seated 20 s after its vehicle came, or no vehicle of its for 60 s) | the proxy stands; a street car's rider stays out of sight |
| `workspot unread` | degraded | fallback | `NpcAnims.reds` `NoteUnread` (owner: in a workspot whose instance has no resource, §13.134; or seated 3 s in a vehicle not shared, its seat unsent: a quest NPC, a police unit, one in a fight, down or taken over; any other leaves the share with its vehicle, `npcs::RideOf`) | its copies stand where it sits |
| `pose data unread` | degraded | fallback | `Poses.reds` `Step` (a workspot or scene that did not load or read, a puppet whose rig was not read) | that puppet hidden while it is there (`fpp-poses.md`) |
| `v lipsync` | degraded | fallback | `engine/lipsync.cpp` (a V line voiced on a puppet, from `Scenes.reds` `OnVoice`, `Listen.reds` `Voice`) | its mouth does not follow the line's words. It moves plainly when the line's scene is not known or not loaded, its screenplay lacks it, or the voice language's lipmap or set did not load; not at all when the feature is off, the puppet has no face or no clip of V's stands in (the reason says which; a bark, or a line the game made no clip for, is no entry; `fpp-poses.md`, "V's face") |
| `pose not playable` | degraded | fallback | `Poses.reds` `Step` (the host's tier 4 scene has a body set for the puppet's rig) | the puppet idles: nothing plays a scene's animation on a puppet outside the scene (`fpp-poses.md`) |
| `seat move` | degraded | fallback | `Seats.reds` `EndMove` (the engine's entry over, the body not mounted in the seat's workspot: at once unmounted, 1 s after the entry's time mounted out of that seat's slot; mounted in the slot is in its seat, `puppets::SeatMoveEnd`) | the puppet seated again at once, popping into its seat (`vehicles.md`, "Getting in and out") |
| `game key` | degraded | fallback | `runtime.cpp` `HostKey` (`host.key` there and not read, or not written; `session.key` not written), at each join and hosting; no notice (`degraded::Notices`), nothing in the session is wrong | a random seat token for that run (`session.md`): back after a crash, this game is a new player; hosting on a relay, no host ID |
| `seat stuck` | degraded | fallback | `Seats.reds` `Settle` (core `puppets::SettleSeat`: a mount or an unmount the engine did not do in 5 tries of 1 s), `CheckSeat` (mounted, drawn beside its seat after 5 tries); `PuppetDriving.reds` `OnFoot` (core `puppets::FootStep`: out of its seat, or ours lost to the game's on foot for 3 s, 8 s under a reaction, the game's own controller on its body for 2.5 s) | the puppet's body built again, once until it sits right (`vehicles.md`, "One seat request at a time") |
| `scene camera missing` | degraded | fallback | `Scenes.reds`, `Spectate.reds` | our own eyes stay |
| `scene prop not held` | degraded | fallback | `Scenes.reds` `PlaceProps` (the hand's slot refused the item: not in its `placementSlots`) | the prop not shown in that hand |
| `carried by placement` | degraded | fallback | `Spectate.reds` (the copy has no free trunk body slot: an AV, a bike, the Basilisk, most cars; or our mount did not hold) | our V placed at the car's seat slot four times a second |
| `revive ended by hand` | degraded | fallback | `Revive.reds` `CheckUp` | the death effects ended by hand |
| `race watched` | degraded | fallback | `Races.reds` `Place` | not in the race car in time: we watch |
| `v slowed as entity` | degraded | fallback | `Time.reds` `SlowV` | our V slowed as an entity |
| `radio not matched` | degraded | fallback | `Radio.reds` | a car's radio stays on another station |
| `radio song unmatched` | degraded | fallback | `Radio.reds` `FollowPoint`, `Drive` (with a passenger: our song's point unread after 40 looks, 10 s, `RadioSongWhy` says why: the radio's songs not known yet, a song none of them, Wwise holding no point), `FollowSong` (the driver's song key names no song here, or more than one: `RadioSongName` says which) | a car's song plays from another point than its driver's |
| `device not matched` | degraded | fallback | `Devices.reds` `Look` | a device stays as ours has it |
| `device not recorded` | degraded | fallback | `net_thread.cpp` (`devices::Ledger` full, 4096) | a device new to the session is each game's own |
| `device hack not played` | degraded | fallback | `Devices.reds` `PlayHack` | a partner's device quickhack not played on our copy (an action this version cannot build): its state follows, no look, no stimulus |
| `device hack unattributed` | degraded | fallback | `Devices.reds` `PlayHack` | a partner's device quickhack played with no executor (its puppet not in our world): its NPCs react, the crime names nobody |
| `npc hack lost` | degraded | fallback | `Hacks.reds` `RetryNpcHacks` (a host NPC's hack on our V came before our proxy of the NPC; held until the proxy is here, `TandemHacks.NpcHackWait` 3 s) | the hack not played on our V |
| `landing lost` | degraded | fallback | `Landing.reds` `CheckFall` (our V still fallen under a guarded teleport's spot 60 s after it with its ground never traced nor stood on and no known ground left to go back to, or fallen more than 45 m again after its put-back on ground found late; travel.md, "Landing") | left to the game's own rescue: a loading screen about 100 m under the street, then V where it last stood |
| `landing returned` | degraded | fallback | `Landing.reds` `PutBack` (our V still fallen under a guarded teleport's spot 60 s after it, its ground never traced nor stood on: optics 42 2026-12-23, a hole in the road's collision; travel.md, "Landing") | V put back where it stood on the ground before the teleport, else beside its partner where it stands now, each guarded as a new spot; none left: `landing lost` |
| `police not spawned` | degraded | fallback | `Police.reds` `TakeSpawn` | units on foot fill in |
| `quest signals dropped` | degraded | fallback | `engine/quests.cpp` | signals held for a frozen story are lost (more than 4096 held, or a give-back that could not run them): the guest's saving stays locked at its leave (`Story.reds` `EndFreeze`, `ReleaseEarly`) |
| `no room` | degraded | fallback | `runtime.cpp`, `engine/posestream.cpp` | no slot for another puppet, pose or rig (an NPC proxy first takes an idle one's or waits: `npcs.md`, "The budget") |
| `events dropped` | degraded | fallback | `net_thread.cpp` (`Runtime`, `Combat`, `Regions` and `Activities` queues, their outboxes too; each named with its count; the device words' inbox has its own, `device not matched`) | a queue between the net thread and the game was full and the game was not taking them (no script tick in 2 s and not held behind a loading screen or a pause menu, or 16 times its cap: `consistency::Admit`; consistency.md): its events were dropped; a guest whose inbound combat queue overflowed asks the host's NPCs, world and players again (`Endpoint::AskResync`) |
| `puppet not driven` | degraded | fallback | `engine/hooks.cpp` | a puppet without a move component |
| `activity not marked` | degraded | fallback | `OpenWorld.reds` `Apply` (the pin's phase read back is not the one set) | one NCPD activity's pin shows our own state |
| `glitch missing` | degraded | fallback | `Glitch.reds` `At` (the FX system gave no instance of Johnny's teleport effect for the place a player left or came to) | the body is hidden and comes as before, with the glitch on the body alone |
| `stranded` | degraded | fallback | `StoryWorld.reds` `StrandTick` (a leave without the trip home, our V past a gate its story keeps shut or in a dropped host's prefab, no join spot and no fast-travel point of ours on its open side) | it stays where it stands |
| `host entry` | degraded | fallback | `HostWorld.reds` `ApplyEntry` (no such community in our world; one the host's world had, its people near our V or in its picture, once a session: it waits) | a story community entry stands as the guest's own story has it, for now or for good |
| `host prefabs cut` | degraded | fallback | `plugin/src/story_natives.cpp` `PrefabsTick` (host: more quest prefabs on than `kMaxWorldPrefabs`, 4096; every quest phase of 2.51 together names 3230) | a guest lacks some of the host's quest interiors and props |
| `host world node` | degraded | fallback | `HostWorld.reds` `ApplyNode` (no such node in our world), `NodesPassDone` (ones our story set that the host's never did and whose default is not known, left as ours) | a story world node or prefab variant stands as the guest's own story has it, for now or for good |
| `v record held` | degraded | fallback | `VRecord.reds` (the record is not the loaded V's: its save is not owed it and the V is not its baseline, or it was written on another game patch: `vrecord::Judge`) | the co-op gains wait on disk for the save the guest joined from, its notice once a game run (`progression.md`, "The trip home", "Save progression") |
| `v record failed` | degraded | fallback | `Trade.reds` `AwaitSave` (hosting: no autosave written after a trade), `VRecord.reds` `Give`, `FixDone` (a step not made after 7 rounds, no V), the save after the gains not written | some co-op gains missing, or given but not saved: the player is told to save, and the record waits until a save holds them (no V: it waits for the next load); steps not made are told at home by a notice of their own (`HostWorld-HomePart`, `HostWorld-HomeBooster`): this registry's is drawn in a session only |
| `v record unwritten` | degraded | state | `hostworld_natives.cpp` `WriteVRecordFile` (a step of the record's write failed: its copy, its write beside the file or the rename; each failure logged with the step and the system's word; or a waited write, `WriteVRecordFileNow`, not made within 3 s) | the record on disk stays the last write that was made, a crash would lose what came since; over at the next write made |
| `world stopped` | degraded | state | `System.reds` `WatchStill` (our world's time not moving for 15 s of our tick, no loading screen, menu or tutorial popup over it, and the time system paused or slowed under 5%: `sessionrules::StillFor`; time.md, "A world that stands still") | nothing that waits for the world runs ("playing", the arrival, every system ticked once playing): each waits, the arrival in words, and goes on once it runs |
| `world still` | degraded | state | `System.reds` `WatchStill` (the same, the game saying nothing of why) | the same |
| `host clock` | degraded | state | `net_thread.cpp` (`Endpoint::ClockUnsure`: a guest whose `Welcome` came over 0.5 s late, in after 3 s without one ping answered; over at the first answer, or with the session) | the guest's clock is behind by the `Welcome`'s way: it shows the others, and they it, up to seconds out of time (`smoothing.md`) |
| `menu stop left` | degraded | fallback | `Time.reds` `GiveBackMenuStop`, from `Screens.reds` before a move of our V (the stop on, no menu up) or from `WatchStill` once our world stood still 5 s (stopped, no menu over it) with a shop's screen's stop on (`VendorStash`: the screen left our view without its close; research time.md §13.442) | the screen's close asked if it is still bound, the stop unset by hand: the world runs again |
| `screen not closed` | degraded | fallback | `Screens.reds` `Free`: a move of our V that cannot wait (a respawn, a far respawn, a scripted kill, a landing's put-back) asked the screen over our world to close (`TandemVendors.CloseScreen`, else `ForceCloseHubMenuEvent`) and it was still up `kScreenCloseSeconds` later (a breach, an arcade, the pause menu refuse the close) | the move goes over the screen; a far one's loading screen may hide it without its close (`menu stop left` then) |
| `conversation not judged` | degraded | fallback | `engine/quests.cpp` `Detour`: a side character's conversation whose node is met while our V is on its way to a place not said (a fast travel to a point's node, before the sample that shows the jump), so where it stands is not known (`openworld::ConversationLeadOf`, `NotKnown`) | that conversation does not start; its gate wakes again only when its condition changes (our V leaving and coming back) |
| `tick twice` | degraded | fallback | `natives.cpp` `ScriptTickBegin`: `TandemSystem`'s script tick twice in one engine frame, `observer::kTwiceFrames` (5) ticked frames in a row (`observer::TickTwice`), said once a game | none: a second chain of the tick, a bug (a session begun inside a tick scheduled the old tick's next on the new chain, a guest's 578 ticks for 289 frames, 2026-12-23; `System.reds` `Next`); every scenario fails on it |
| `activity untracked` | degraded | fallback | `OpenWorld.reds` `TrackAgain` (the pin not on our map at its put-back, or its track read back is off) | an NCPD activity the player tracked, shown done during the session, is not tracked again |
| `own content partly done` | degraded | fallback | `OwnContent.reds` `Stand` (its pin's journal id not in the catalogue), `SetPin` (the pin read back is not done); `story_natives.cpp` `OwnGigsApart` (a gig with no phase in the catalogue, the quest node hook not in), `engine/quests.cpp` `ApartRefuses` (the phase at a gig's path is another resource) | a gig or activity the guest finished apart, done at home with its facts and quest but its pin, or its pin alone, or a gig whose quest phase still runs at home (its scene may play again: `progression.md`, "The graph position"; `quest-carryover.md`, "A guest's own content at home") |
| `helper pay` | degraded | fallback | `Story.reds` `OnReward` (`HelperPay.reds` `Of`: the copy of a reward record still has items, or is none) | a guest who had done the quest at home gets nothing of that reward for the help (`quest-carryover.md`, "Edge cases, ruled") |
| `hit shown by twitch` | degraded | fallback | `HitsTaken.reds` (the pipeline played nothing, or chose an AI task) | a hit a V took shown as the body's twitch (a hit by nobody the games know twitches by design, one within the component's own pacing shows no reaction, as an NPC's, and a seated puppet's twitch is the component's own: none registered) |
| `summoned car unseen` | degraded | fallback | `Summons.reds` (no copy could be spawned of a partner's summoned car, or none came) | the car appears only when its owner gets in (its `Seat` spawns a copy) |
| `prop not held` | degraded | fallback | `Props.reds` `Hold` (the entity here has no physical body of that index, nor a break of ours that let its pieces go) | another game's moving prop not shown moving here (`props.md`) |
| `prop put back` | degraded | fallback | `Props.reds` `Answer` (no word in 2 s from the game that runs our area) | our instance of a prop we touched put back where it stood |
| `prop not recorded` | degraded | fallback | `net_thread.cpp` (`props::Record` full, 1024: the oldest forgotten) | a prop moved long before stands unmoved for a player who comes later |
| `break not relayed` | degraded | fallback | `net_thread.cpp` (the host's `FracturesDropped`: a guest's breaks past `kHostFracturesPerSecond`, 24 a second, burst 48) | those pieces stay whole in the other games (`devices.md`, "Glass and breakable scenery") |
| `prop held colliding` | degraded | fallback | `Props.reds` `Freeze` (a world node's body whose filter is not known: its shapes' read off (`prop filters`) or failed (its shape count or a shape's filter unread, no shape or over 64, every shape zero, shapes that differ with the shape write not measured), and its node names no `filterData` (a dynamic mesh node, a node whose filter source is its colliders, a physical destruction node whose levels name different filters), `engine/nodeprops.cpp` `NodeHold`; once a node, the first of its pieces and the step that failed named (`NodeHoldWhy`), the latest 64 nodes remembered) | held or put somewhere kinematic with its collisions: it may shove its neighbours; never zeroed for good (it fell through everything once given back) |
| `prop awake` | degraded | fallback | `Props.reds` `Quieten` (one of ours settled or followed 20 s, told at rest, and its body kinematic or its native `SetIsSleeping` not there) | told at rest where it stood but left awake: it may move on from the other games' copy until it is touched again (`props.md`) |
| `boss state` | degraded | fallback | `Bosses.reds` (a proxy whose weak spots are not its owner's count 5 s after its body, or an owner's effect record our game lacks; the owner: a boss in a paired animation with a puppet, or wearing more effects or weak spots than a `BossState` carries, 24 and 32) | the boss proxy shows its own phase effects or plates for what differs; a paired grab plays on the owner's game only (`bosses.md`, Known limits) |
| `weak spot scaling` | degraded | fallback | `Scaling.reds` `ScaleSpots` (no stat for the `WeakspotHealth` pool, or a spot's maximum unmoved by our modifier) | that NPC's weak spots keep their solo health while its health is scaled: they break sooner than the rest of it (`bosses.md`, "Health scaled") |
| `boss state` | degraded | fallback | `Bosses.reds` (a proxy whose weak spots are not its owner's count 5 s after its body, or an owner's effect record our game lacks; the owner: a boss in a paired animation with a puppet that no grab of its own holds, or wearing more effects or weak spots than a `BossState` carries, 24 and 32) | the boss proxy shows its own phase effects or plates for what differs; a paired grab plays on the owner's game only (`bosses.md`, Known limits) |
| `boss grab handed` | degraded | state | `Shots.reds` `HandAttacks` (the owner: a puppet without V's capsule, `Body.reds` `Shape`; 3 of its grabs in a row missed, the capsule never found); chosen: `owner_grab = off` | a boss's grab of another player handed to their game at once: played there only, our boss swings at their body (`bosses.md`, "A boss's grab") |
| `boss grab missed` | degraded | fallback | `Shots.reds` `WatchGrab` (a grab its owner decided, `kShotAtLanded`, made by our proxy: our V in no workspot 2.5 s later) | the owner's screen shows our V held, ours does not |
| `held device unshared` | degraded | fallback | `RemoteView.reds` `Sample` (a device the takeover holds that is no sensor device: no aim to share) | its copies do not turn with our V's hands ([`remote-views.md`](remote-views.md)) |
| `stray lock` | degraded | fallback | `Restrictions.reds` `LiftStray` (once a second on a guest: a restriction, or a quest's own lock on fast travel, for 3 s with none of the reasons of `story::LockLives`; once an effect a session), `Story.reds` `KeepTierFreed` (a scene of its own frozen story that still holds its V after three tries) | the restriction is lifted (the scene's hold is not); what should have lifted it did not ([`story.md`](story.md), "A guest's locks") |
| `listen hub` | degraded | fallback | `Listen.reds` `HubTick`, from `OnScene` (a listened-in scene held by its owner's choice hub whose options are not on our screen within 2 s: not the host's hub on a guest near it; once a play) | the listener reads the lines and the owner's picks, not its options: an engine limit, the game's one choice widget is the listener's own world's (research `engine/story.md` §13.160; [`scene-replay.md`](scene-replay.md) §14) |
| `listen face` | degraded | fallback | `Listen.reds` `Tick` (each actor bound to an owner's listen-in scene while our `scene_rigs = off`, once an actor) | the NPC's body follows the owner's scene, its face its own (§14) |
| `own crowd kept` | degraded | state | `Npcs.reds` `UpdateQuiet`, `KeepCrowd`; chosen: `own_crowd = keep` (the default while the crash in the crowd's walk was fixed, `vehicles.md` §13.194) | inside a higher-ranked player's region our own crowd and traffic are neither turned off, thinned, hidden nor removed: a passer-by or a car may be seen twice |
| `body not removed` | degraded | fallback | `wheels_natives.cpp` `Dispose`, `DisposeBySystem` (256 disposals waiting: one more refused, the caller asks the game's own despawn), `RunDisposals` (a body the dispose gate or a queued teleport of ours put off 600 times while in its scene; one out of it then, pooled or streamed out, is on no screen: watched by a weak handle and queued again if attached; a vehicle someone of ours got into since it was queued, asked as it is finally removed: `TandemTraffic.DisposalHeld`, never removed with our V, a partner's puppet or a pinned NPC in it, engine `vehicles.md` §13.101) | that vehicle or rider of our own crowd stays in our world where another game runs the street: on our screen only (`traffic.md`, one street) |
| `body not hidden` | degraded | fallback | `wheels_natives.cpp` `RunDisposals` (a body `TandemWheels.HideForGood` was asked to hide, no crowd manager's agent, a scene request pending on it for 10 s; or `HideForGood` with 512 bodies waiting) | that body of ours is not hidden for good: it may show again (`vehicles.md` §13.194) |
| `seat lost` | degraded | fallback | `Aboard.reds` `Tick` (V's vehicle state seated with no vehicle, after both of the game's ways out) | our V stays in its seat's state on foot: no weapon, no ride until a load |
| `car left behind` | degraded | fallback | `Leftovers.reds` `Sweep` (a body someone sat in, left over by a session, settled and out of sight while the dispose gate is off: once a body), `wheels_natives.cpp` `RunGatedDeletes` (a gated deletion of a vehicle of ours, a left-over or any other, `TandemEntities.Delete`, refused by its scene 600 frames running; a left-over's sweep queues it again later) | that car stays where it stood, driverless, until a save loads (`traffic.md`, "Left over"; engine `vehicles.md` §13.416) |
| `body deleted late` | degraded | fallback | `wheels_natives.cpp` `RunBodyDeletes` (a character's body of ours, `TandemEntities.Delete`, its scene refusing it for 2 s, `npcs::RemovalStep`) | the body, hidden since 0.25 s, is deleted without the dispose gate's leave, as every body was until 2026-12-24 (`npcs.md`, "Bodies taken away") |
| `saves unread` | degraded | fallback | `campaign_natives.cpp` `SavesCheck` (the main menu's saves asked for their metadata, some unanswered 20 s later, `campaigns::kReadFor`) | the co-op campaign and a host's V from last time are offered from the saves that answered (`coop-menu.md`, "How the menu knows a save's playthrough") |
| `story exception stale` | degraded | fallback | `exceptions.cpp` `ResolveExceptions` (the first frame: a `phase`, `scene` or `moment` path of `exceptions.txt` or of `tandem.ini`'s `exception =` that is no resource of this game's depot, an `interact` record its TweakDB lacks; never when the depot knows none of the paths) | the entry is not applied: its moment goes by the general rule (a phase waits as the story's, a scene is classed by its data); `task exceptions:check` finds it before a release (`story-coop.md`, "The exception rule") |

Looked at and left out, each for its reason: a rule that drops a message (a
hit with friendly fire off, a stale or repeated message, an authority
refusal) is the design, not a fallback; a seat taken or a fast travel point
missing picks another legitimate place (`Revive.reds` "beside it instead",
`Travel.reds` "teleporting"); what already has its own notice and status
line and no lesser path (`Story-NotRestored`, `Prefabs-Missing`); display
defaults of the party HUD (a field of view of 0, a health below 0).

## Tests

- **Every scenario** (`tools/scenario.sh`, `no_silent_fallback` at its end):
  `tools/game.sh degraded` asks the game (`cmd degraded`) for its registry,
  which must hold no state and no fallback the scenario did not declare, and
  the mock player's log must hold no `degraded: player N's game runs
without: ID` for an undeclared id. `test reset` forgets the fallbacks
  counted before the scenario (`TandemDegraded.ResetFallbacks`); states
  hold. A failure reads `degraded: unexpected: ID (…)` and is classed
  `degraded` by `tools/sweep.sh`.
- **Declaring**: `expect_degraded ID` (the scenario runs without ID on
  purpose: it must be in the registry at the end) and `allow_fallback ID`
  (it may be), anywhere in the scenario, ids of the catalogue
  (`task degraded:check`). Allowed everywhere: `look not received` (the mock
  player sends no look unless `--look`).
- Declared today: `prompts-drawn` (`expect_degraded "drawn prompts"`);
  `prompts-game` (drawn for a while),
  `regions-meet` (`proxy respawned`), `scene-ride-full` (`carried by
placement`), `puppet-attitude-fresh` (`attitude relations`),
  `nameplate-projection` (`nameplate projection`, asked for by command),
  `combat-melee-guest`, `npcs-hurt-guest`, `mods-unknown-held`,
  `mods-unknown-look`, `mods-unknown-vehicle`, `presence-status` (`record
substituted`).
- `tools/game.sh degraded [--expect ID]… [--allow ID]…`: the registry of a
  running game, printed; exit 1 on an entry that is neither, or on an
  expected one that is missing. `tools/game.sh engine` stays (the engine
  features alone, from the startup line).
- The mock player logs what each game tells it
  (`degraded: player N's game runs without: …`); the referee checks the
  message (`Fits`, never our own back, a known player).

## Open problems

- Not yet run in game: none of it. First: a normal start on 2.50 must say
  `session start: degraded: none`; then `task sweep`, whose `degraded`
  failures are the list of fallbacks the scenarios took without anyone
  knowing (expected candidates: `attitude relations` if the declared
  relations do not take on 2.50, `npc state polled`, `body incomplete` at a
  first spawn, `vehicle teleported` for a body the move refuses). Each is
  either fixed, or declared in its scenario with the reason.
- The texts of the ids were not read in game (lengths in the status panel,
  the French).
