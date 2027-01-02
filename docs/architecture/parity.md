# Parity: the same world on both screens, the game's own way

The bar (the user, 2026-11-23): both players feel they are in the same
world, and nothing feels hacky, in every part of the game and the mod.
Two audits: what two players can both look at (the world), and how each
feature presents itself (the mod). Then the checker that reads the first
one off two running games. Audited 2026-11-23 from code and docs at
`1ce3d6a6`; nothing in this file has been measured in game yet.

Status words: **same** (one owner, the others show its word), **partly**
(the state is shared, its look is each game's own, or some states
diverge), **different** (each game its own), _by design_ (decided so, the
row says where). "Checker" names the `tools/world-compare.py` category
that reads it, or why nothing can.

## The world: what both players see

Ranked by how much a player would notice (first: seen or heard every
minute; last: only side by side).

<!-- prettier-ignore -->
| # | What | Status | Owner, mechanism (evidence) | What a player notices | Checker |
| --- | --- | --- | --- | --- | --- |
| 1 | NPC voices: combat barks, pain, civilians' chatter and screams | partly (not run in game) | the owner's word on each line its NPC's script starts (`NpcVoice`, `npcs.md` "Voices"), said by every proxy's own voice, its subtitle the game's own by its overheard-conversations setting (`npcs.md`, "Their subtitles"); its audio's triggers and the dialog lines the engine starts (a chat's, a voiceset scene's: `kVoiceLine`) the same way, once a line; scene lines are replayed, a minor conversation's listened in by the players near (`scene-replay.md` §14) | — once heard | not readable (audio) |
| 2 | Traffic, parked cars, car colours and lights, traffic and walk lights, pop-in, one-sided collisions | partly (dents built 2026-12-11, not run in game) | area owner's (`traffic.md`): a traffic, parked or police car within 120 m of a V is its owner's, a proxy elsewhere on its owner's stream (kinematic: a V's car hitting it is a contact on that V's game, the push and the reaction its owner's, `TrafficHit`); its record and appearance (the colour), health, wreck and headlights its owner's; a crash's dents and parts off its owner's on every proxy (`traffic.md`, "Dents"; a dent our contact made on a proxy alone put back to its owner's); traffic lights and the crossings' walk markings the area owner's colours (`Lights.reds`, `TrafficLights`, run in game 2026-11-22; the looks, headlights and lights merged from branch `rides-b`); brake, reverse and indicator lamps each game's (§13.330: no per-frame brake lever found); a proxy appears where its owner's car is the moment it is shared, never held back out of sight (a car missing on one screen is a crash on one screen), drawn in by the game's dissolve when in sight within 50 m | brake lamps and indicators lit on one screen only; until run: dents, a street's cars dissolving in as a link forms | `street-compare.py` (look, lamps, wreck, dents), spawned, street (traffic lights) |
| 3 | Corpses: where they lie and their pose | same (run in game 2026-11-28: copies within 0.01–0.03 m) | a death is the owner's word; every game ragdolls its own proxy, then sets its ragdoll's bodies where the owner's lie, the cut multiplayer's replicated ragdoll state (`CorpsePose`, `regions.md` §5, "Corpses"); a late linker lays a placed NPC's ledger body (no death played) as the owner's lies (`DeathPose`, `regions.md` §14); another NPC's death leaves it no body | the same body sprawled another way, metres apart after a blast, a fall or a car; a body that slid down stairs on one screen only | placed, spawned (position) |
| 4 | Physics props and debris: bins, crates, cones, cans, car parts, limbs | same for placed props and world-node props (run in game 2026-12-05/06, fixed since, not run again); debris each game's own (by design) | a placed prop entity or a world node's body (instanced destructible meshes, about 9 in 10 of a street's movable bodies, §13.171; dynamic mesh and physical destruction nodes too) something moved near a V: its area owner's motion and rest, the others' instance held to it, a touch on another game's prop a push to it, a node instance's break told and broken the engine's way, the rest in the session's record (`props.md`, "World nodes"); off only on a layout mismatch (`node props`); debris with no shared name (car parts, limbs, shards) each game's own effect of a shared cause, by design (`props.md`, "Which ones") | debris falls each game's way; a tumbling prop drawn between poses (no rotation speed sent) | `test query prop ID/PART` on each game; `pair-clutter` by eye |
| 5 | A player's summoned car (driving in, parked) | same (not run in game) | its owner's game's: said from its arrival (`OwnCar`), its moves that player's car stream, shown as its owner's car copy, the one its `Seat` later sits in (`garage.md` row 1a) | — once run; the old car after another summon stays parked on the others' screens | spawned |
| 6 | Decals: blood, bullet holes, scorch | partly | a puppet's shot is a real NPC shot on the partner's game, with its impact and decal (`presence.md` §3); a copy's blood pool is the game's own (`BloodPuddleEvent` under its Chest slot) spread once the copy is laid where the owner's body lies (`regions.md`, "Corpses"; built 2026-12-11, not run in game); a proxy's hit reactions are its owner's word, their blood spray each game's; scorch follows the explosion each game runs | holes roughly where the shots went; a long fight's walls differ in detail; a pool on a copy comes once it is laid (3 to 20 s after the death), no pool on a body seen by a game that linked later | not readable (decals); `corpse: proxy N bleeds` lines |
| 7 | Police: units, cars, AVs, MaxTac | same (not run in game) | area owner's NPCs and world vehicles (`police.md`, The rule) | — once run | spawned, `npc-compare.py` |
| 8 | The wanted level shown | different (by design: heat per player) | each V's own prevention system (`police.md`); the partner's stars on its marker (police colours) and in its party entry (the game's star art), not run in game (`police.md`, "The partner's stars") | — once seen | heat (each its own) |
| 9 | Ambient trains, NCART | different (by design for a ride) | a rider's own train; elsewhere its puppet sits in a train of that world or is hidden (`transit.md`, The NCART metro) | the partner's train is another train; ambient trains pass at other moments | spawned |
| 10 | Gangs, quest NPCs, crowds | same when linked (150 m), else each its own | per NPC, by its owner (`regions.md` §1–6); the placed dead stay dead everywhere (§14); quest NPCs: host | same people within the link; far apart each its own game's people, in the host's world: the story's community entries are the host's on every guest (`story.md`, "The host's world"; built, not run) | `npc-compare.py`, placed, spawned; `cmd world entries` |
| 11 | Doors, gates, shutters; automatic doors | same (not run in game) | host's word, a guest's own copy first (`devices.md`); an automatic door opens per local V, as a request each time | — once run; a door that opens for the partner's puppet only by the host's word | devices |
| 12 | Elevators | same (not run in game) | host's floor; each V carried by its own game's cabin (`devices.md`) | — | devices (value: the floor) |
| 13 | Cameras, turrets | same (not run in game) | host's state; each copy senses its own V; a turret's aim and shots are the host's turret's, drawn on every copy (`devices.md`, "A device's fire") | — | devices |
| 14 | Explosive barrels, mines | same (not run in game) | host's word (exploded); the blast is each game's copy, hurting its own V (`devices.md`) | — | devices (exploded) |
| 15 | Explosions and fires: grenades, cars, barrels; burning cars | same moment, each game's own effect | a throw's copy ends where the real one ended (`combat-coverage.md`, Throws); a car's health and burning flag are state, its explosion runs once on every game (`traffic.md`); a grenade's ground fire is the copy's, hurting nobody | flames and smoke drawn per game: same place, not the same particles | spawned (wrecks: dead) |
| 16 | Glass, signs, breakable covers | same (`pair-glass` passed in game 2026-11-28) | a break is told once, replayed by trigger or impulse (`devices.md`, Glass); a named part or node instance in our world breaks at once whatever its distance (built 2026-12-11, not run in game: `pair-glass-far`), a nameless piece once our V is within 120 m; the session's record for who was not there | the pieces fall differently; a nameless piece (the world's own geometry) whole until the partner's V comes within 120 m | glass |
| 17 | Lightning and thunder; rain's build-up and puddles | same (built, not run in game) | the weather state is the host's (`world.md`); the wetness its rain built up too: the host's moisture and puddles in `World`, a guest's set to them when 0.02 off, its weather system carrying on from there (`world.md`, "Rain", research §13.341); no open-world weather state strikes lightning (§13.342) | nothing once set; between two words (10 s) both games wet and dry with the same rain | world (rain, puddles, moisture) |
| 18 | Time of day, sun, shadows | same | the host's clock; a guest set back only when more than 60 game seconds off (`World.reds`) | nothing; timetables (city lights, shop shutters) switch up to ~7 s apart | world (time, lights) |
| 19 | Weather, fog, rain | same | the host's weather state by name, kept against other mods (`World.reds`) | nothing once blended | world |
| 20 | NCPD scanner crimes, hustles, open-world activities, Dogtown's too | same while grouped (not run in game) | the world of the group's leader: the host's while grouped (its game runs the activity, its done set `OpenWorldDone`), a guest's own apart; a grouped guest's own activity phases wait, its pins show the host's state the engine's way for the session only, a finish seen with the host is credited in its ledger (`story.md`, "Open-world activities"); the NPCs on site follow row 10; Dogtown's by the same rules (its sandbox activities and world encounters as the NCPD scanner's, its open world running on a guest as the city's, Mr. Hands' gigs as the city's gigs; its airdrops' and car deliveries' pins are never done, so not mirrored) | — once run; an activity community already active in a guest's save still spawns its people (shown per row 10) | not readable (quest state); the pins: `cmd story activity MARKER` on each game |
| 21 | Radio in a car; music | partly | the driver's station (`vehicles.md`, Radio); the song asked for best effort; its playback position read and set through the sound engine (2026-12-20, not run in game: `radio song position`, research §13.409); combat music each game's own by its own detection | the same station and moment of the song; off (`radio song position`, `radio song unmatched`): another moment unless it just began | spawned (radio) |
| 22 | Billboards, holograms, ad screens | partly | on, off, broken: host's word like any device; which ad and when it cycles: the native ad widget's (`AdvertisementWidgetComponent`, `worldAdvertisementNode`: an ad group's record, no script lever; whether its pick is the same on two games is not measured) | maybe another ad on the same screen | devices (status) |
| 23 | Screens, TVs, radios in rooms | same (not run in game) | host's station (`devices.md`, `MediaDeviceControllerPS`) | — | devices (value: station) |
| 24 | Wildlife: the cat | same (the animals there are) | an animal that is an NPC is shared as one (the apartment's cat: `activities.md`); the game has no bird flocks (no class, no entity: research §13.342) | — | spawned (NPCs) |
| 25 | Vending machines, ATMs | same (built, not run in game) | on, off, broken: host's; a sale is the buyer's (`devices.md`); what it drops is a shared world item, dropped by every game's copy of the machine, kept by the first V to pick it up (`loot.md`, "A vending machine's sale", research §13.343); free drops (a hack's, an ice machine's) each game's | — once run | devices; `cmd loot` on each game |
| 26 | Quest objects, scene props, interiors | same while grouped | host's quest prefabs loaded in a grouped guest's world (`story.md`, Quest prefabs); a guest's use of the host's objects asked of the host (Quest interactions) | — | placed, devices |
| 26b | Areas and gates the story opens: the Watson lockdown, Dogtown's gate, the city the story's progress builds (vendors, characters, roadblocks, the metro) | same in the session (built, not run in game) | the host's world-visible facts (376, classified from the game data) set on every guest, whose own open world rebuilds the host's (`story.md`, "The host's world"); the story's own world nodes and variants not yet (`host world nodes`); the guest's save never holds it: every way out loads its own save (`progression.md`, "The trip home") | — once run; a node or variant only the story toggles stays the guest's | `cmd world facts` on each game |
| 27 | Loot glow, containers, dropped weapons | same (built 2027-01-02, not run in game) | one list for every player, the first taker has it (`loot.md`, "Shared loot") | quest items stay in each copy until looted there | not compared |
| 28 | Vendors' stock | different (by design) | each player's own shop (`progression.md`, Vendors) | — | not compared |
| 29 | Apartments: decorations, the gun wall | different (by design) | each player's own, from its own save (`activities.md`, V's homes) | a guest in the host's flat sees its own posters | not compared |
| 30 | Fans, signs, idle animations, steam | different | each game's loops (animated meshes, effects, workspot idles: the engine's, no shared clock) | nothing (a loop's phase) | not readable |

| 31 | A car's trunk and hood; a player's car's headlights, siren, horn | same (built 2027-01-01, not run in game) | the last who changed it, by the host's record (`vehicles.md`, "What a car shows"); a car's storage in use holds its trunk up | a horn starts up to 0.3 s late | not compared |
| 32 | A car's windows rolled down, a crystal dome | same (built 2027-01-01, not run in game) | each seat's window its V's, the dome the driver's, the same word as row 31 | — | not compared |
| 33 | A body put in a car's trunk | partly (built 2027-01-01, not run in game) | who lies there is told (`TandemCarTrunk`), out of sight on the other games | the trunk opened by a partner looks empty, and only the game that put the body in may take it out | not compared |

What is left out on purpose: each V's own HUD and menus, the scanner's
view, time bubbles (`time.md`), a V's own body (`players.md`).

### The gaps, in order

1. **Proxies are mute** (row 1): built (`NpcVoice`, protocol 23, not run
   in game): the owner's script-started lines on every proxy's own voice;
   its audio's triggers (protocol 27) and the dialog lines the engine
   starts (a chat's, a voiceset scene's: `kVoiceLine`, protocol 55; not
   run in game), once a line (`npcs.md`, "Voices"). Left: hearing it.
2. **Traffic and the street** (row 2): shared by its area owner since
   2026-11-22 (cars, looks, headlights, wrecks, traffic and walk lights);
   a crash's dents and parts off built (`traffic.md`, "Dents", not run in
   game: `traffic-dents-guest`, `pair-devices-mine`). Left: brake, reverse and
   indicator lamps (no engine lever found, §13.330). A street's cars
   coming in as a link forms dissolve in where in sight (`traffic.md`,
   "Coming into sight", not run in game).
3. **Corpse poses** (row 3): done (`CorpsePose`, protocol 24: the
   owner's settled ragdoll's bodies set on every copy's ragdoll, research
   §13.162; `tools/scenarios/pair-corpse-pose.sh`); a game that links later
   lays a placed NPC's ledger body as the owner's lies (`DeathPose`,
   protocol 55, `regions.md` "Corpses"; not run in game: `ledger-guest`).
4. **Physics props, blood pools, far glass** (rows 4, 6, 16): props built
   (`props.md`, protocols 27 and 40–44): placed prop entities and
   world-node bodies something moved, by their area owner; run in game
   2026-12-05/06 and fixed after each run. Left: running `props-host`,
   `props-guest`, `props-latecomer`, `props-node-break` and `pair-clutter`
   again; debris stays each game's. Built 2026-12-11, not run in game: a
   copy's blood pool waits for its lay (`corpse-rest`; by eye in
   `pair-corpse-pose`'s screenshots);
   a named part breaks in a far game's world at once (`pair-glass-far`).
5. **The summoned car** (row 5): built (`OwnCar`, protocol 27, not run
   in game): seen from its arrival, driving in and parked, as its owner's
   car copy (`garage.md` 1a); an old one goes out of sight as the garage
   takes its own. Left: run `garage-summon`, `garage-summon-host` and
   `garage-summon-other`.
6. **The partner's stars** (row 8): built (its marker in the police's
   colours, its stars in its party entry; `police.md`, "The partner's stars"), not seen yet.
7. **Devices, glass, police** (rows 7, 11–16, 23): built, never run in
   game; the checker reads every one of them. Scenarios on two real games
   (`pair-devices-*`, `pair-glass`, `pair-turret`, `pair-police`:
   `two-instances.md`, "Scenarios on two games") act on one game and read
   the other, each ending with both games' dumps of that device compared;
   not yet run. Row 15's flames are not readable: looked at in
   `pair-devices-barrel`; automatic doors (`pair-devices-autodoor`) and
   mines (`pair-devices-mine`, Dogtown's of `tools/scenarios/placed.txt`)
   have theirs; the apartment's cat (row 24) `pair-cat`, not run.
8. **Open-world activities** (row 20): built (`OpenWorldDone`, protocol
   28, not run in game): the leader's world decides, a grouped guest's
   pins show it and its own activities wait; nothing reaches its save.
   Dogtown's (2026-12-06) by the same classes as the city's. Left: running
   `openworld-guest`, `openworld-host` and `openworld-dogtown`. The host's
   running airdrops and car deliveries on a grouped guest's map
   (`OpenWorldDone.active`, protocol 55; `story.md`, "Open-world
   activities"; not run in game).
9. **Ambient** (rows 17, 21, 22, 24, 25, 30; 2026-12-11): built (protocol
   47, not run in game): the host's rain wetness on every guest
   (`rain-wetness`, `pair-world`) and a vending machine's can dropped by
   every game's machine (`vending-can`, `pair-vending-can`). Found: no
   lightning and no bird flocks in the game (§13.342). A car radio's playback
   position: built 2026-12-20 (row 21). Left: the ad screens' pick and their
   loops' phase (native: a world ad node and a device's
   `AdvertisementWidgetComponent` name a group, the chosen ad and the
   video's time are not exposed, research `devices.md` §13.394; a device's
   override could be written, but the host's own pick cannot be read to
   say): each game's own, decided 2026-12-20 (inventory 68).
10. **The host's world** (rows 10, 26b): built (`HostWorld`, protocol 31;
    `HostWorldNodes`, protocol 33; not run in game): the world-visible facts,
    the story's community entries, world nodes and prefab variants,
    everywhere in the session; home by the guest's own save. Left: the run
    (`hostworld-gates`, `hostworld-leave`, `hostworld-crash`,
    `pair-hostworld-nodes`).

## The mod: every feature, the game's own way

The bar (the user, 2026-11-23): each feature up to the standard of other
co-op games, and built-in to the eye. One row per player-facing feature:
what it is today, its stand-ins (a blackboard written to fake a state, a
teleport for motion, a poll or timer for an event, a body deleted and
spawned again, a widget of ours where the game has one, a hidden or held
V), how comparable co-op games present the same thing (what a player sees
there, no code), and the engine's own way. Ranked by how hacky it feels
to a player, worst first. Run in game: the topic file's word, as of
2026-11-23; rows 2 to 4, 10 to 12 and 14 to 17 read again from the code
2026-12-13 ("against the mock": `coverage.md`'s last result, one game and
the mock player).

<!-- prettier-ignore -->
| # | Feature | Today | Stand-ins (evidence) | Other co-op games | The engine's own way |
| --- | --- | --- | --- | --- | --- |
| 1 | Scenes, spectating (`story.md` Spectating, `scene-replay.md`) | near the host's scene a guest wears its restrictions and sees the cast posed and voiced; in a cutscene or another world it watches through the host's camera, its own V parked. Any player's minor conversation (a vendor, a fixer, a passer-by) is heard, read and seen by the players within 40 m, its owner's V and NPC posed, romance and listed scenes private (`scene-replay.md` §14, protocol 29). Not run in game | a watch camera spawned and placed every frame; V `SetInvisible`, faded, held by restrictions and carried 4×/s (trunk mount or navmesh placement); the watch spot a teleport, `KeepOut` steps of 12 cm 5×/s; our black curtain over each switch; restrictions re-applied by a 4×/s poll; lines under stand-in subtitle ids | GTA Online heists and BG3 play a cutscene for every player at once, each from their own client, the players' own characters in it; Elden Ring sends a summoned player home before the host's cutscenes | the scene system plays a scene for the local V with its own camera; a scene's camera is a baked animation of its resource (no event takes a streamed track, research §13.164), so the guest's own scene cannot play the host's track: the watch camera stays; the engine's own path is the cut multiplayer's, every game running the scene (its client played the server's `scnSceneSharedState` with CreateSceneInstance, which a native can call too, §13.180), the players cast by network id (`scnFindNetworkPlayerParams`), not built. For co-op (§13.180): the shared scene is native on the guest but has one player actor (the guest's V stays parked, a first-person scene is seen from the guest's own V), each copy takes its own branches (randomizers, conditions on the guest's frozen facts, no seek, nothing forces a choice) and runs quest nodes and events on the guest (only out sockets proven harmless); the stream is one authority and runs nothing on the guest. The stream stays the general path, the watch camera its fallback; a shared scene only for non-interactive cinematic scenes, after the in-game tests; a fade is the game's `FadeOut` |
| 2 | Riding along, no free seat (`transit.md`) | a guest near the host's scene ride is asked "Ride with NAME / Follow" only when the car has a free seat; a full car tells it to follow (`Transit-Full`, the game's side notification; no hidden carry since 2026-11-27) and the ride's end offers a regroup. Car rides with a seat seen in game 2026-11-22; `scene-ride-full`, `scene-ride-follow` passed against the mock 2026-11-27 | car copies moved by the engine's own kinematic move by default (`vehicle_move = kinematic`, `vehicles.md`, 2026-11-23), teleported only at spawn, beyond 8 m, on a stall or with its layout check failed; copies not deleted in a session (a crash workaround; after it removed once settled, `traffic.md` "Left over"); the question our warning-line notice and input hints, checked every 0.5 s; a partner's metro ride with no train near is its puppet teleported every 0.5 s; a seated puppet checked every 2 s | GTA Online and Far Cry: a car's seats are its seats, a full car cannot be entered; nobody rides unseen | a seat or nothing, as built: the game has no way to ride without a seat. The follower could follow the host's car on its route (the scene's own follower logic, as the game's companions do; none built, `FollowerTest.reds` is a companion test only), today the regroup at the ride's end |
| 3 | Dialogue choices (`story.md` Choices together) | the host's hub shown on a guest within 25 m, each player's cursor as the game's own `[NAME]` tag on the others' options, suggestions; only the host picks. A listened-in conversation's hub is its owner's alone: the listeners read its lines and its picks, not its options (`listen hub`). Two games 2026-11-21: no hub on either screen (the held hub's root hidden by the widget's own redraw: fixed); `dialogue-marks-guest` and `dialogue-marks-host` passed against the mock 2026-11-22, two games not run since | the guest's hub a stand-in written to the `UIInteractions` board (`DialogChoiceHubs`, `ActiveChoiceHubID`, `SelectedIndex`) and held there, checked 10×/s, kept on the game's choice widget by two wraps (`UpdateDialogsData`, `OnInteractionsChanged`: the game takes a hub it did not make off the board); the guest's cursor our input listener writing `SelectedIndex`; suggestions as notices when no hub shows (the guest: always); a listener's lines under stand-in subtitle ids | BG3: others "listen in" (a bubble over the speaker), see the options and the choice live, and any party member can start their own dialogue; Divinity: the same, persuasion rolled by the speaker | the game's own choice widget draws the hub, its own selection the player's cursor, its own option tag the others' (no panel of ours since 2026-11-27): built. The hub itself from the guest's own interaction system would need a dialog visualizer of the game's (`gameinteractionsvisDialogVisualizerLogic`) fed the host's hub: not built |
| 4 | Down and revive (`revive.md`) | down at zero health in the game's own death state (its animation, camera, sounds), no bleed-out; on a body in the open the game's own interaction, "[Hold F] Revive" with its hold ring (`prompts.md`), then 10 s on the game's HUD progress bar on both screens; up by the game's Second Heart stand-up; out: respawn beside a partner or at Viktor's. The first two-game session (2026-11-21) saw a black screen while down: fixed, not run since; the hold ring not run; the `revive-*`, `respawn-*` scenarios pass against the mock | the Immortal override asked for is refused by the engine (it does nothing; health runs to the floor and the death state's entry is wrapped); `PlayerInvulnerable` put back and the `dying` effect broken once a second; the death menu and the resurrection decision wrapped; V turned off to NPC senses (`SetInvisible`, a dead body's sense type, threats within 60 m dropped once a second); the 10 s bar fed by us through `UI_HUDProgressBar` (the game's hold is 0.3 s); in a seat, on a body that does not take the interaction, or with `native_prompts = off`, a hub drawn by us; the near respawn a visible teleport, the far one behind the fast travel's loading screen; no animation on the reviver's puppet; the downed puppet shows what the pose stream carries (to check) | Borderlands: "Fight For Your Life" (crawl, shoot, a kill gives a second wind), the partner holds interact with a ring; Far Cry 5: a downed partner crawls and calls for help, revive by holding; Dying Light: the same | built: the game's death state, its Second Heart stand-up, the interaction choice on the body with the game's hold ring. Left, each needing the game: the cut multiplayer's `Revive` layer (`PlayerPuppet.OnIncapacitated` turns it on; `prompts layer Revive` tries it), a kneel on the reviver (a workspot), the NPCs' `Defeated` mechanic for the puppet's pose |
| 5 | Joining, arrival (`coop-menu.md`, `travel.md`) | a Co-op entry in the main and pause menus; the guest arrives 2 m behind the host behind the fast travel's loading screen, "Joined NAME's session" (`coop-arrive` passed 2026-11-22). Seen from the other game, a partner's puppet put more than 25 m from where it was (a join, a fast travel, a regroup, a respawn) is hidden for the jump and fades in at its new place over 0.8 s; a new body fades in once it is dressed (`arrival-fade` passed 2026-11-27). Audited 2026-12-13 | the arrival a teleport behind a fast-travel loading screen (`TeleportHidden`); every restriction stripped then put back; the join code a HUD message; on a rejoin puppets and proxies deleted and spawned again | GTA Online: the sky-camera switch into the session; Borderlands, Far Cry: the partner spawns beside the host with a short intro; Elden Ring: the phantom materialises with its summoning effect and sound | as built: the fast travel's own loading screen for our V, the animation system's fade (`ToggleForcedVisibilityInAnimSystemEvent`) for the puppet, the way the game's phantoms come in after their effect. The spawn effect itself (`spawnEffect`, `teleportEndEffect`) is a field of the phantom entity component, which Johnny's and Songbird's entities carry and a V's body does not (`travel.md`, Seen arriving): the game has no appearance effect for a plain character, and one of ours would be a stand-in |
| 6 | Party HUD, nameplates (`presence.md` §4, §5, §7) | a list under V's health bar (name, health, the wanted stars, down, distance, arrow), a name over each partner, drawn at the window's scale (three times too large on 2026-11-21, rescaled; `presence-hud`, `hud-linked`, `hud-layout`, `nameplate-projection` passed 2026-11-22). Audited 2026-12-13 | the list drawn by us from ink widgets on the HUD layer, its layout recomputed every frame plus a 2 s scan of hidden modules; plates through `DamageDigitsGameController`'s projection, else ours; a world point moved each tick for a body without a head slot | Borderlands: partners' portraits and bars at the screen's edge, names and levels over heads; Elden Ring: summoned players' bars top-left; GTA Online: names over heads, blips on the minimap | the minimap's and world map's own mappins, as built (`CPO_RemotePlayerVariant`, `Markers.reds`). The game has no widget for several partners: its nameplate (`NpcNameplateGameController`, `NameplateVisualsLogicController`; no `NameplateVisualsController` exists) draws one NPC at a time, the one looked at (`UI_NameplateData`), with that NPC's record name; its companion bar (`CompanionHealthBarGameController`) is Flathead's alone (`UI_Companion.flatHeadSpawned`, `SubCharacterSystem.GetFlathead`), one bar and no name (read 2026-11-27). So the list and the plates stay ours, drawn in the game's font, styles and projection |
| 7 | Hits on puppets and proxies (`combat.md`, `presence.md` §2–3) | a guest's hit is its own game's, applied by the NPC's owner with its whole outcome (`NpcStrike`); a proxy plays the reaction its owner's NPC plays, by the game's own animation action (`NpcReaction`); a hit a V took is queued on its puppet through the game's damage pipeline, dealing nothing, so the hit reaction component picks direction, part and variation (`HitTaken`); a partner's shot is a real NPC shot of the puppet's weapon and the weapon's own hitscan trail from its muzzle, with its ricochets and a tech weapon's charge. Who left an NPC defeated, alive, is its owner's word, paid on that player's game (`NpcDefeat`, 2026-12-13, not run). `npcs-hit` passed 2026-11-27; `presence-reactions`, `presence-reactions-host`, `presence-hit-taken`, `presence-ricochet`, `presence-charge` 2026-11-22. Audited 2026-12-13 | the body's own twitch, with the pipeline's direction and part, when the reaction it chose is a task of the AI (impact, stagger: a puppet runs none) or the hit has no source both games know (`hit shown by twitch`, registered); a lean laid over the streamed pose (`presence::Flinch`); attack records our game lacks replaced (`Attacks.ForwardPush`); `proxy respawned`, `npc state polled` (2 s) fallbacks | every co-op shooter shows the partner's shots with their tracers and the target's reaction from the shooter's report | as built: the hit reaction component's own reactions on the puppet and the proxy, the weapon's own trail. What stays a twitch: a reaction the AI would play (impact, stagger) on a puppet. V's own stagger or knockdown is its body's, in the pose stream; the NPC animation of one on the puppet would move a body its player owns (the authority table) |
| 8 | Trade (`trade.md`, `prompts.md`) | "[F] Trade" or the phone, the stash screen as the table, eddies in a popup, the host commits. On by default since 0.2.1 (`trade-peer` passed in game); the prompt seen on instance b 2026-11-22 | the storage screen opened by writing `StorageBlackboard.StorageData`, its transfer taken over; the partner's items made-up copies (`CreateItemData`); the commit resent every second; a drawn prompt when the game's does not take | Borderlands 3, Diablo: a trade window, both lock, both confirm; Elden Ring: drop the item on the ground | the storage screen is the game's own (right); dropping items is the game's too (`loot.md`'s shared bags) |
| 9 | Phone, holocalls (`comms.md`, `story.md` calls) | partners first in the contact list (call, trade, join, invite); a call is the game's own (`PhoneSystem`, its widgets, sounds, timeout), with its outcomes (declined, busy, no answer, unavailable, missed). Run against the mock (to run in game) | the partner a journal contact made at run time (`gameJournalContact`), the call UI's look-up wrapped to find it; the avatar the unknown one; rows injected by wraps | GTA Online: other players in the phone's contacts, a call rings as any NPC's | as built; left: the partner's portrait, call choices |
| 10 | Regroup, fast travel together (`travel.md`) | one player's fast travel offers the others "Join NAME" (15 s); a yes is our own fast travel to the same point (`PerformFastTravelRequest`) or a hop beside; the phone's "Join NAME" row and the world map's player marker join too. Offers both ways seen 2026-11-19; `regroup`, `regroup-hidden`, `regroup-jump`, `phone-regroup` against the mock, `travel` failed 2026-11-27 (fast travel locked there) | the offer a warning-line message and an input hint on the phone key (`PhoneInteract`, the one that answers a holocall), answered through our input listener; the host's jumps found by comparing its position each tick (> 50 m); a point we do not know: a teleport behind the fast travel's loading screen (`TeleportHidden`, 2026-11-27, not run); under 40 m a visible hop. No curtain of ours (`Curtain.reds` is `Spectate.reds`' alone) | BG3: grouped characters travel together, an unchained one stays; Dying Light 2 and Far Cry: a partner far from the host's mission is brought to it after a countdown | built: the fast travel itself for a known point, its loading screen for every hidden move, the game's phone and map as ways in. Left: the offer as the game's own phone message (a journal message made at run time, as the partner's contact is) or a choice on the fast travel screen |
| 11 | Vendors (`progression.md` Vendors) | "Trade" on the proxy of the host's vendor is the game's own interaction (`Interactions.TandemVendor`, `prompts.md`); it opens our own game's vendor (`UISystem.RequestVendorMenu`), our stock and money. `vendor-guest` passed against the mock 2026-11-22; two games not run | our own vendor hidden behind the proxy, the shop opened on it (the proxy itself would be restocked and kept in our save at every spawn: `progression.md`); a vendor a scene holds lent out within 6 m (our copy shown, the proxy faded; 2026-12-06, not run); a 0.1 s scan for the nearest; the prompt drawn only when the game's does not take or with `native_prompts = off` | Borderlands, GTA: shops per player, the same counter | built: the vendor's own interaction on the proxy opening the game's vendor screen on our own vendor. The hidden body stays: the market keeps a vendor per entity in the save |
| 12 | Notices, degraded (`degradations.md`, `strings.md`) | news (a join, a leave, loot) is the game's own side notification; a question, something gone wrong or a life is the HUD's warning line by its kind, one at a time: one said while another is read waits its turn (`TandemNoticeLine`, 2026-12-13, `notices-line` not run); a status panel in the co-op menu of what a game runs without. `notices-news` passed against the mock 2026-11-27 | none on the HUD: the warning line is `UI_Notifications.WarningMessage`, which the game writes the same way (`PreventionSystem.ShowMessage`), the news `UIInGameNotificationEvent`. The status panel is ours (ten text lines on the menu, a looping ink animation as its clock); degraded news 6 s apart | GTA Online: the feed ticker for joins and leaves; Borderlands: a chat line | built: the game's onscreen messages by kind, the warning for warnings, the side notification for news. `OnscreenMessage` and the journal notification are not used |
| 13 | Police (`police.md`) | heat per player; the area owner's units for a wanted guest. A car chase seen 2026-11-21 | the follower's spawns wrapped off; chase cars put at a found spot; every tick units set neutral to the owner's V (`TandemPolice.Spare`); unearned heat refused; units on foot when no car comes | GTA Online: a wanted player's blip flashes red and blue on everyone's map; police chase that player | the prevention system's own spawn and attitude per target; the partner's level on its map marker (police colours) and its party entry (the game's star art), built (`police.md`, "The partner's stars") |
| 14 | Stealth, takedowns (`stealth.md`) | takedowns played locally, validated by the host; detection per player. `stealth-guest` passed against the mock 2026-11-27, `takedowns-host`, `takedowns-guest`, `takedowns-mount` 2026-11-22 (either slot result accepted); the mount and the workspot's end (2026-11-22) not seen on two games | a grappled NPC mounted on the puppet's `grapple` slot, else the game's workspot, and only with both failed, on the host, held by a per-tick teleport 0.6 m in front; takedown holds end as the body leaves the workspot, timers only as limits (4 to 6 s); the stealth meter a write to `UI_Stealth` every 0.1 s from the host's awareness (5 Hz); our V lent as instigator for player-only stimuli (`ShouldStimBeProcessed`); the visibility multiplier queued again 4×/s | Far Cry, Splinter Cell co-op: each player's own detection meter; the partner's takedown animation seen whole | the grapple's own mount: built. The meter fed by the senses themselves cannot be on a guest: the NPCs that see it sense on their owner's game, a proxy's brain is off; the game's senses write the same `UI_Stealth` fields (whether they write over ours: untested) |
| 15 | Quickhacks, devices (`devices.md`, `combat.md`) | hacks run locally, forwarded to the owner; the host owns devices; "Hacked by NAME" marks; a partner's upload on the game's own quickhack indicator. `hacks-upload`, `devices-camera` passed against the mock 2026-11-22, turrets 2026-11-28; two games not run | the mark a mappin of ours on the device (`Mappins.TandemPingMappin`, the `Use` icon in the hacker's colour), registered once per hack and checked twice a second; the indicator's bar driven by our tick; a guest's turret copy held, aimed by the host's word and firing drawn bullets (a real shot at our own V), on its own after 1.5 s of silence; turret targets forced as a quest does | Watch Dogs 2: a partner's hacks act on the one shared world, seen at once | device state as the host's word is right; the mark as the device's own highlight in the hacker's colour: not built (no vision-mode highlight touches a device; its look needs the game) |
| 16 | Story sync, gates (`story.md`) | the guest's story frozen, the host's journal, calls, rewards and interiors mirrored; with the host's world on (the default) the host's facts open the gates in the guest's game the engine's way, so nothing is said; gates are said (the side notification) only with it off. `story-guest`, `gates-guest`, `prefabs-guest`, `prefabs-host` passed against the mock 2026-11-22; `hostworld-gates` not run | a node hook refuses the guest's nodes (`QuestPhaseInstance::ExecuteNode`); prefabs polled once a second; quest interactions done again by the host's V (`Interact.PerformDevice`, `PerformLoot`) | Far Cry 5 and 6, Borderlands: only the host's story moves; the guest keeps gear, XP and money, and is credited a mission it is at in its own story | the quest system's own phases and the host's facts, as built: an open gate needs no message. The game's own blocked-area message for a gate kept closed (the host's world off): not built |
| 17 | Saves on leave (`story.md` Saves, `progression.md`) | a guest never saves its game in a session, its save keys save its V alone (`progression.md`, "A guest's save in a session"); on leave its journal is restored and checked. `saves-leave`, `exit-guest`, `exit-owed`, `exit-host`, `saves-checkpoint` passed against the mock 2026-11-22; the guest's own save (2026-12-06) not run | none for the lock: the game's own three (`ScriptableSystem.IsSavingLocked` of two systems, `SaveLocksManager.RequestSaveLockAdd`); autosave requests dropped on a poll; the save keys and the pause menu's Exit wrapped and held (our notice in place of the game's "can't save" for a guest) | Elden Ring: the phantom goes home with its runes; Borderlands: XP and loot kept | built: the game's own save locks. Whether the game's own "saving disabled" message shows for a host that is down: not seen |
| 18 | Loot (`loot.md`) | one list for every player, the first taker has it (2027-01-02, not run in game); quest items and iconics to every V; dropped bags shared | a proxy's loot rolled again the save-load way when its death rolled none; bag copies spawned from the dropper's puppet | Borderlands 3, Diablo: instanced loot, each player's own drops | shared, as the user decided (2027-01-02) |
| 19 | Apartments (`activities.md` V's homes) | each player uses its own game's apartment; a bed asks everyone. Mostly built, to verify | the host's clock put back and moved again on a yes; a guest who owns the cat sees two | GTA Online: a guest invited in sees the owner's apartment | the host's apartment as the host's save has it would need its decorations' phase state; today the guest's own |
| 20 | Co-op menus (`coop-menu.md`) | the game's main and pause menus with a Co-op entry; a name popup. Not run in game | the pages are wraps of `SingleplayerMenuGameController`; their own clock is a looping ink animation | every co-op game: a multiplayer entry in its own menus | as built: the game's own menu pages |

### The top rows, next

1. **Spectating** (row 1): researched 2026-11-28 (§13.164, §13.180): no
   scene of the guest's can play a streamed camera track; the same scene
   on every game is reachable (CreateSceneInstance from a native, as the
   cut multiplayer's client did; one actor dispatcher to hook for the
   cast) but takes its own branches and runs quest nodes on the guest.
   Decided from the comparison in §13.180: the stream and watch camera
   stay. Next: §13.180's in-game tests 1 to 3 (start, outputs, casting);
   if all pass, a shared scene for non-interactive cinematic scenes only,
   the watch camera as fallback.
2. **No free seat** (row 2): `scene-ride-full` and `scene-ride-follow`
   on two games (the carry is gone, a full car says follow).
3. **Dialogue** (row 3): `dialogue-marks-guest` and `dialogue-marks-host`
   on two games with the fixed hold (the 2026-11-21 run showed no hub: the
   redraw hid it).
4. **Down and revive** (row 4): on two games, the downed view (the black
   screen's fix) and the hold ring (`prompts.md`, To see 3 and 6); then
   `prompts layer Revive`, the reviver's kneel and the puppet's pose.
5. **Arrival** (row 5): done (`arrival-fade` passed 2026-11-27).
6. **A V's lips** (`fpp-poses.md`, V's face; not a row): done for a line
   with its own clip (`lipsync-host-line` passed 2026-12-21; research
   §13.184, §13.331, read on 2.51); the plain movement of the others and
   a woman's V: `lipsync-woman`.

## The checker

`tools/game.sh cmd parity [M]` (default 100 m; `tools/instance.sh cmd
NAME parity`): each game writes what it shows around every V it draws, its
own and each puppet, read from the game's own systems
(`scripts/tandem/Parity.reds`, routed through `TandemTestQuery.Run` so
`RunCommand` does not grow): the world line (clock, weather, rain,
puddles, the city's lights), our V's heat, every entity the targeting
system finds within M m (its static or dynamic id, class, record, look,
position, dead or alive, a vehicle's radio station, our ledger bodies),
every device the session follows (`TandemDevices.ParityList`: status,
state bits, value), the traffic lights it knows (`TandemLights.ParityList`:
its own or its area owner's, the colour shown), the glass record, then
`street list` and `npc list`.

`tools/world-compare.py A.log B.log`, or `--instances a c` (asks both at
once, `--shots NAME` takes a screenshot of each at that moment), sets the
last dump of each side by side and prints one line per difference, by
category: world, placed (static ids: one side only, dead on one, apart
more than `--apart`, another look or station), spawned (dynamic ids paired
by class and record within 5 m: those with no twin), devices (bits named;
the scanner's "exposed" left out: each V's own), street (each traffic
light both know: another colour), glass; then runs
`street-compare.py` and `npc-compare.py` on the same dumps. It exits 1 on
any difference; `--only CATEGORY[,…]` counts only those (and skips the
street and NPC comparisons), `--entity HEX` keeps one device: a two-game
scenario's `compare` (`tools/scenario.sh`). What it cannot read (audio, decals, particles, physics
props without a targeting component, flocks, quest state) is marked "not
readable" above.

## Open

- Not yet run in game: the targeting query's reach (which classes it
  returns at 100 m; item drops and props are expected to be missing).
  Ready (2026-12-20): scenario `parity-reach` dumps at two spots on foot
  and `tools/world-compare.py --reach LOG` lists each class's count by
  distance band and the farthest seen, and names the classes cut short.
  Left: the other two situations (riding, fighting near devices), by the
  same tool on a dump taken there.
