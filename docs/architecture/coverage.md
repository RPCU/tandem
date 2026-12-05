# Coverage: each feature and the scenarios that guard it

One row per feature of the mod: each subsystem's features (its
`docs/architecture/<topic>.md`), each row of
[combat-coverage.md](combat-coverage.md) (its cells together) and each row
of [parity.md](parity.md) (the world, then the mod). What runs without a
game is not listed: core, the relay and the simulated games are `task
test`, `task relay:test` and `task sim:fuzz` ([testing.md](testing.md)).

- **Scenarios**: the `tools/scenarios/*.sh` that check it in game, or
  `uncovered`.
- **Kind**: `mock` (against the mock player, `tandem-peer`), `pair` (two
  real games, `# needs two games`: [two-instances.md](two-instances.md),
  "Scenarios on two games"), `solo` (no other player).
- **Last in game**: the last result known, as of 2026-11-29: the sweep of
  2026-11-22 (`.cache/sweeps/` of the `sweep` worktree), then the in-game
  notes of the pull requests merged since (`#N`). `run, no verdict`: run,
  no pass recorded. A row whose scenarios differ lists each.
- **Regression**: its scenarios in the regression set (below).
- **Desk**: the offline desk-check of 2026-11-29 (anya off: our scripts
  read against the game's decompiled ones, the natives and engine access,
  the scenarios' checks against what the code logs and queries): `ok`, `fixed
(#PR): what`, or `risk: what only the game can tell`; `–` for a row
  passed in game or blocked. The simulated games (`task sim:fuzz`) send the
  protocol 27 messages too since 8ad0739f (OwnCar, OpenWorldDone,
  PropStates, PropRest, PropPush, HostCard, BossState, ScriptedKill,
  NpcVoice, TurretHands), refereed, beside their unit and referee tests.
- **Game-only**: what of the row only the game can prove, the part its
  scenarios' in-game checks are for: the engine's behaviour, a native
  call's real effect, a look, a timing (`–` for an uncovered row). The
  rest is proven offline: the rules by core's doctests, what the scripts
  read and do with a rule's answer by the VM tests (`task scripts:test`),
  the messages and their authority by the referee and the simulated games
  (`task sim:fuzz`). A change to that offline part alone does not re-run
  the row's scenarios (The regression set, below).

`task coverage:check` (`tools/coverage-check.py`, pure text, under a
second; in `task check` and CI's docs job) fails when a row names a
scenario that does not exist, a scenario covers no row, a row's Kind is not
its scenarios' kinds, or its Regression is not exactly its scenarios
marked `# regression`, or its Desk is none of `ok`, `fixed (#N)`, `risk: …`, `–`,
or its Game-only is empty, or `–` on a covered row or not on an uncovered one.

**Counts** (2026-11-29): 312 features, 303 covered, 9 uncovered (each
blocked or not built, the row says why); 190 whose every scenario passed
in game, 219 with at least one, 214 with one in the regression set. 345
scenarios, 255 passed in game, 250 in the regression set (26 marked after the in-game sweeps of the 29th) (before listening in's four rows: 308, 299 and 341).

## The regression set

- **What joins it**: a scenario that passed in game whose checks did not
  change since; it says so under its header,
  `# regression: passed in game DATE (SOURCE)`. Add that line and its
  row's Regression once a scenario passes in game. Left out: every
  scenario that failed or never ran, `regions-overlap` and `names-prompt`
  (checks added after their pass), `settings-page` (a row added
  2026-11-29, after its pass), `soak-guest` (a 10 min soak) and
  `fixtures-survey` (a survey of the fixtures, no feature's guard).
- **Running it**: `task sweep -- regression` (`tools/sweep.sh regression`):
  two games, `TANDEM_INSTANCE` (`a`) and `TANDEM_PARTNER` (`c`): the mock
  and solo ones split between them and run side by side (whole `ensure`
  groups each, one game start per group; ports 27550 and 27650), then the
  13 pairs on both (ours hosts). `--instances 1`: all on ours, the pairs
  last, as before. `--list` shows which game runs what.
- **Re-run only when what it proves in game could have changed**
  (`tools/scenario-inputs.py`): every pass is noted in
  `~/.cache/tandem/passes.txt` (`TANDEM_PASSES`; every worktree's) with
  the fingerprint of the scenario's inputs, committed or not: its own files
  (`tools/scenarios/NAME.*`);
  the parts of `tools/scenario.sh` it runs (the harness's own run and the
  helpers it calls, function by function), `game.sh`, `instance.sh`, the
  fixtures; the shared game-facing build (the plugin's frame, net thread,
  most called natives and engine access with the engine files they
  include, `System.reds`, the test reset and queries, tweaks, the SDK, the
  build files); the files that write the lines its checks read and those
  that take its commands (its words in a literal, or a `StrBeginsWith(command,
"…")` they start with: the domain command files, `RideCommands.reds`,
  `WorldCommands.reds`…, out of `System.reds`), the natives those scripts
  call, the engine files those natives include; and what it declares
  (`# touches: GLOB…`; `# touches: all`: the canaries `smoke`, `solo`,
  `front`, re-run after any game-facing change). `tools/scenario-inputs.py
--why NAME` lists them with why, `--since REV` which scenarios a change
  re-runs, `--replay DATE[..REV]` each commit since DATE replayed on
  today's inputs (a script's change counted for the files that hold its
  lines now) and the share that re-run every scenario. Not inputs:
  `core/` (its logic is proven by its doctests, the referee and the
  simulated games: a pass on another core counts when CI passed on this
  commit, `gh run list`, and `core/` has no change not committed) and the
  mock player (`peer/`: the instrument, not the game). The regression group
  skips a scenario whose last pass has today's fingerprint, and one a
  golden pass proves on this tree (testing.md, "Replay-proven": only core
  or scripts changed and its traces replay the same); `--no-skip` runs it
  anyway, and so does a run with no full one (an `@full` line in the
  passes file) in `SWEEP_FULL_DAYS` (7) days. A DLL deployed as is
  (`TANDEM_PREBUILT=1`) is taken to be this tree's.
- **Where the time went** (the sweeps of 2026-11-22 and 11-28/29, 215 of
  the 224 timed, 232 min): game starts, 86 s each (the median gap between
  a scenario's runs with and without one), 19 groups and 5 more for the
  scenarios that stop the game in mid-group (`coop-arrive`,
  `coop-arrive-load`, `exit-host`, `revive-lost`, `vanish-down` in `host`;
  `coop-join-errors`, `coop-remembered-v` in `off`): about 35 min; the
  harness around each scenario, about 16 s (the shortest pass; the test
  reset alone took 8.7 s median from its command to the scenario's first,
  15 s at p90, 183 evidence logs), 60 min in all; fixed `pause`/`sleep` in
  the scenarios, 16 min; the 30 slowest scenarios, 83 min (`pair-police`
  396 s, `pair-phone-call` 311 s, `pair-turret` 298 s, `desync-npcs` 243 s);
  the 13 pairs, 36 min. Every check polled the game machine through a new
  ssh connection each second (now one shared connection, polls every
  0.5 s: testing.md, "Sweeps"). Two games side by side ran each scenario
  1.09 times as long (median of 28, 2026-11-29).
- **Its length**: from cold, about 2.6 h, was 4.3 h on one game (the
  2026-11-22 sweep timed 193 of its mock ones at 171 min; 18 more untimed,
  about 20 min, the 13 pairs about 3 min each, each of the 19 game starts
  about 90 s): the 211 mock and
  solo ones (about 205 min one after the other) on two games, about
  120 min, then the pairs, about 36 min; the shared ssh connection's
  saving is not counted (not yet measured). After one change, measured on
  the 367 commits of 2026-11-22 to 11-29 against today's inputs: the
  median commit re-runs 26 min of scenarios (about 17 min on two games),
  18% re-run none (core, the mock player, docs), 36% every one (a change
  to `System.reds`, 45 commits, or to the plugin's shared files); a day's
  commits re-ran every one each day. `System.reds` was the largest shared
  input; its test commands (`RideCommands`, `ServiceCommands`,
  `ProbeCommands`, `WorldCommands`, `PartyCommands.reds`), the vehicles'
  moves (`VehicleMoves.reds`), each puppet's tick (`PuppetDriving.reds`),
  the seats (`Seats.reds`) and the campaigns (`Campaigns.reds`) are files
  of their own since, and the natives only they call left the shared set
  (`wheels_natives.cpp`, `story_natives.cpp`, `campaign_natives.cpp`,
  `remote_view_natives.cpp` and the engine files they include).
  `--replay "2026-11-22 00:00..b9a7edba"` (514 commits): 149 (29%)
  re-ran every scenario on the old layout, 130 (25%) on the new; a commit
  re-ran 112 scenarios on average, now 104. What still re-runs everything:
  the session's core left in `System.reds` (its fields, the tick, the
  session's start and end, the harness's commands) and the plugin's
  shared files (runtime, net thread, main, engine access, the build).

## New scenarios, not yet run in game

Written 2026-11-29 for the gaps: `pair-world` (time, weather, rain, wet
ground and the city's lights read off both games, at the join and after a
time skip), `combat-throw-kinds` (eight grenade kinds from the puppet,
our V's health unchanged), `presence-consumable` (an inhaler in the
puppet's left hand, read from its slots), `presence-berserk` (Berserk's
look on the puppet), `time-mod-slowmo` (a dilation of no reason we follow,
`time other SCALE SECONDS`, shared as a bubble: our time system dilated,
the guest told), `levels-gap` (the session's level capped at the weaker
V's plus 5, the plain mean with the gap off), and arm cyberware (`arms-host`,
`arms-guest`, `pair-arms`: the arm held by the puppet and struck with on
the NPC's owner, real swings by the pilot, `test arms RECORD`). Written 2026-11-29 for the
blocked rows, on new mock abilities: `combat-throw-knife` and
`combat-throw-launcher` (`--throw-kind`), `wheels-run-over`
(`--drive-through`), `companions-guest` (`test follower`, `--hit-record`),
`npcs-blast-guest` (`--hit-you-kind`), `release-protocol-host` and
`release-protocol-guest` (`--protocol`, `--hello-layout old`),
`devices-vending`, `devices-billboard` and their pairs (device kinds
`vending`, `billboard`; `device break|mend`; query `device E state`),
`pair-traffic-lights` (`compare street`), `hacks-ultimate` (records as
vanilla's scripts name them). Written 2026-11-29 for listening in
(`scene-replay.md` §14): `pair-listen-vendor`, `pair-listen-host`,
`pair-listen-romance`, `pair-listen-far`.

## The map

<!-- prettier-ignore -->
| Subsystem | Feature | Doc | Scenarios | Kind | Last in game | Regression | Desk | Game-only |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Session and the co-op menu | Solo is vanilla: no session, no socket, no co-op line | [session](session.md) | `solo` | solo | pass 11-22 | `solo` | fixed (#234): on an instance the nothing-listens check read the main game's port (27450, not its own) | the real process: no UDP port open, no hook acting, 20 s of play |
| Session and the co-op menu | The game loads, plays, answers commands and stays up | [testing](testing.md) | `smoke` | solo | pass 11-22 | `smoke` | ok | the DLL and scripts load in 2.50, the save plays |
| Session and the co-op menu | A player joins and leaves: handshake, slot, marker | [session](session.md) | `front`, `markers` | mock | pass 11-22 | `front`, `markers` | ok | the puppet entity spawned and removed, the marker on the HUD |
| Session and the co-op menu | Three players: each hears the others through the host | [session](session.md) | `three-players` | mock | pass 11-22 | `three-players` | ok | two puppets spawned and moving in one world |
| Session and the co-op menu | Names unique in a session, "V (2)" | [session](session.md) | `names-duplicate` | mock | pass 11-22 | `names-duplicate` | ok | the name on the nameplate and the party HUD |
| Session and the co-op menu | The pseudo asked at the first co-op use | [presence](presence.md) | `names-prompt` | solo | pass 11-22 | – | ok | the popup with its text field at the first co-op use |
| Session and the co-op menu | The co-op menu's runtime switches: leave, join, host, no restart | [coop-menu](coop-menu.md) | `coop` | mock | pass 11-22 | `coop` | ok: core's menu entries (#217) match the script's old branches | the socket and session torn down and started in the running game |
| Session and the co-op menu | Join by address, refusals in words | [coop-menu](coop-menu.md) | `join-address` | mock | pass 11-22 | `join-address` | ok | the notice on screen; a real join over UDP |
| Session and the co-op menu | A join that cannot work says why and leaves the player at home | [coop-menu](coop-menu.md) | `coop-join-errors` | solo | pass 11-28 #165 | `coop-join-errors` | ok: its rules in core (#237), glue tested | the player left in its own world, the popup shown |
| Session and the co-op menu | Hosting through a relay: the join code on screen | [coop-menu](coop-menu.md) | `coop-code` | mock | fail 11-22 | – | risk: until rerun: the sweeps' `RELAY` named the laptop, where no relay ran (b29-b32); the scenario now starts its own (`relay_here`) | the code on the menu; the relay's answer over the network |
| Session and the co-op menu | One-click rejoin by host ID, the online badge | [coop-menu](coop-menu.md) | `coop-host-id` | mock | fail 11-28 #167 | – | fixed (#190): a late relay answer could be taken for the next host's state; risk: the online badge since the menu-race fix | the badge on the menu; the relay's answer |
| Session and the co-op menu | Continue co-op campaign | [coop-menu](coop-menu.md) | `coop-continue-campaign` | mock | pass 11-28 #165 | `coop-continue-campaign` | ok | the campaign's save loaded by the engine |
| Session and the co-op menu | A campaign continued alone opens to friends as it loads | [coop-menu](coop-menu.md) | `coop-campaign-open` | mock | pass 11-28 #165 | `coop-campaign-open` | ok | the session opened while the engine loads the save |
| Session and the co-op menu | A guest's V remembered per host | [coop-menu](coop-menu.md) | `coop-remembered-v` | mock | pass 11-28 #165 | `coop-remembered-v` | ok | the V's save loaded for that host |
| Session and the co-op menu | Start a new co-op game (host) | [coop-menu](coop-menu.md) | `coop-new-host` | mock | not run | – | risk: run by hand (character creation) | character creation, the new game's first world |
| Session and the co-op menu | Join, then create a new V (guest), its prologue | [coop-menu](coop-menu.md) | `coop-new-guest` | mock | not run | – | risk: run by hand (character creation) | character creation, the prologue streamed beside the host |
| Session and the co-op menu | The arrival: beside the host at its first welcome, behind the loading screen | [travel](travel.md) | `coop-arrive`, `coop-arrive-load` | mock | pass 11-22 | `coop-arrive`, `coop-arrive-load` | ok | the fast travel's loading screen, V placed beside the puppet |
| Session and the co-op menu | Settings keys: changed at once, saved to tandem.ini | [coop-menu](coop-menu.md) | `settings` | solo | pass 11-22 | `settings` | ok | tandem.ini written on the game machine, the change felt in game |
| Session and the co-op menu | The settings page on screen; the host's rules reach the guests at once | [coop-menu](coop-menu.md) | `settings-page` | mock | pass 11-28 #157 | – | ok | the page drawn by the game's settings UI |
| Session and the co-op menu | Release: startup check, the install compared at a join, PL required, a bug report | [release](release.md) | `release` | mock | pass 11-22 | `release` | ok | the install's files and the DLC read on the game machine |
| Session and the co-op menu | A Hello of another protocol refused in words | [release](release.md) | `release-protocol-host`, `release-protocol-guest` | mock | not run | `release-protocol-host`, `release-protocol-guest` | ok: unit tests (`PeekHelloVersion`; compat_test: `Identity::protocol` both ways, protocol 6's layout) | the notice on screen (the refusal itself: unit tests) |
| Session and the co-op menu | News as the game's side notification, questions as the warning line | [strings](strings.md) | `notices-news` | mock | pass 11-27 #137 | `notices-news` | ok | the game's own notification and warning widgets |
| Session and the co-op menu | French texts on a French game | [strings](strings.md) | `proof-french` | pair | not run | – | fixed (#198): one probe key reads the same in English and French | the game's French localisation reading our keys |
| Players and their puppets | The puppet spawned, dressed, moving, posed | [players](players.md) | `front` | mock | pass 11-22 | `front` | ok | the NPC body's appearance, items and animation graph |
| Players and their puppets | Runs, jumps, climbs: placements reached | [players](players.md) | `movement-course` | mock | pass 11-22 | `movement-course` | – | the puppet's animation and placement in the world |
| Players and their puppets | Smooth through a bad link (loss, jitter, reordering) | [smoothing](smoothing.md) | `front-badlink`, `proof-loss-cover` | mock, pair | front-badlink: pass 11-22; proof-loss-cover: not run | `front-badlink` | fixed (#198): proof-loss-cover counted the join's and the jump's teleports against the walk's limit | the puppet's motion on screen under loss |
| Players and their puppets | The pose stream's rate by distance | [netcode](netcode.md) | `proof-pose-distance` | pair | not run | – | risk: 15 fps or more at 40 m on a loaded instance | the frames the puppet gets at 40 m on a loaded game |
| Players and their puppets | Weapons in the puppet's hands; dual wielding, each hand its own | [players](players.md) | `presence-akimbo` | mock | pass 11-22 | `presence-akimbo` | ok | the items in the puppet's slots, drawn |
| Players and their puppets | A look sent again after the mirror, the ripperdoc, the wardrobe | [players](players.md) | `look-mirror` | mock | not run | – | ok | the game's look events and the puppet re-dressed |
| Players and their puppets | Player markers: world, minimap, map | [players](players.md) | `markers` | mock | pass 11-22 | `markers` | ok | the mappins on each display |
| Players and their puppets | One distance to another V on every display | [players](players.md) | `markers-distance`, `pair-marker-distance` | mock, pair | not run | – | fixed (#198): its claim was read only from screenshots; `markers distance` now checks each display; risk: its world-label half passes if no label updates in its 1.5 s | each display's own distance read |
| Players and their puppets | Identity colour on the marker, the party entry, pings | [players](players.md) | `three-players`, `hud-linked` | mock | pass 11-22 | `three-players`, `hud-linked` | ok | the colour on the game's widgets |
| Players and their puppets | The puppet's own 3D audio: steps, shots, holsters, pain | [presence](presence.md) | `presence-audio` | mock | pass 11-22 | `presence-audio` | – | the audio events played on the puppet |
| Players and their puppets | Moves heard: foot plants, landings, ladders, swings | [presence](presence.md) | `presence-moves` | mock | pass 11-22 | `presence-moves` | – | the audio and animation events on the puppet |
| Players and their puppets | Swimming on the puppet | [presence](presence.md) | `presence-swim` | mock | pass 11-22 | `presence-swim` | – | the swim animation in water |
| Players and their puppets | A hit a V took shown on its puppet (HitTaken) | [presence](presence.md) | `presence-hit-taken` | mock | pass 11-22 | `presence-hit-taken` | ok | the hit reaction played on the puppet |
| Players and their puppets | An NPC's hit reactions on its proxies, both ways | [presence](presence.md) | `presence-reactions`, `presence-reactions-host` | mock | pass 11-22 | `presence-reactions`, `presence-reactions-host` | ok | the hit reaction animations on the proxy |
| Players and their puppets | Tracers and ricochets from the puppet's muzzle | [presence](presence.md) | `presence-ricochet` | mock | pass 11-22 | `presence-ricochet` | ok | the effects spawned at the muzzle |
| Players and their puppets | A tech weapon's charge on the puppet | [presence](presence.md) | `presence-charge` | mock | pass 11-22 | `presence-charge` | ok | the charge effect on the puppet's weapon |
| Players and their puppets | Status effects' visuals on the puppet (burn, camo, heal) | [presence](presence.md) | `presence-status` | mock | pass 11-22 | `presence-status` | ok | the status effects' visuals applied |
| Players and their puppets | The party HUD: name, health, menu, down, distance, arrow | [presence](presence.md) | `presence-hud`, `hud-linked` | mock | pass 11-22 | `presence-hud`, `hud-linked` | ok | the ink widgets drawn and updated |
| Players and their puppets | The party list's place and what it yields to | [presence](presence.md) | `hud-layout` | mock | pass 11-22 | `hud-layout` | ok | the HUD layout beside the game's modules |
| Players and their puppets | The nameplate by the engine's projection | [presence](presence.md) | `nameplate-projection` | mock | pass 11-22 | `nameplate-projection` | ok | the engine's world-to-screen projection |
| Players and their puppets | A partner arriving from afar fades in | [travel](travel.md) | `arrival-fade` | mock | pass 11-27 #136 | `arrival-fade` | ok | the puppet hidden and faded in on screen |
| Players and their puppets | A busy partner: held in its workspot, photo mode said | [activities](activities.md) | `busy-puppet` | mock | pass 11-22 | `busy-puppet` | ok | the workspot played on the puppet |
| Players and their puppets | First-person-only poses: watched or hidden (wheelchair, floor) | [fpp-poses](fpp-poses.md) | `fpp-pose-wheelchair`, `fpp-pose-floor`, `pair-fpp-pose` | mock, pair | fpp-pose-wheelchair: pass 11-28 #171; fpp-pose-floor: pass 11-28 #171; pair-fpp-pose: not run | `fpp-pose-wheelchair`, `fpp-pose-floor` | fixed (#234): a workspot read before the puppet's rig was found registered the pose data unread fallback; fixed (#190): a pose read before the puppet's rig was known stayed unread, the puppet hidden; risk: the wheelchair and floor resources as the data says (§13.183) | the workspot resources played on the puppet's rig |
| Players and their puppets | A conversation at tier 4 leaves the puppet free | [fpp-poses](fpp-poses.md) | `fpp-pose-conversation` | mock | pass 11-28 #171 | `fpp-pose-conversation` | ok | the scene system's tier and the puppet's state |
| Players and their puppets | A shot's end on an NPC, measured on both games | [presence](presence.md) | `pair-shot-shape` | pair | not run | – | fixed (#399): the partner in god mode (b32: downed 7 s in, before its first shot) | where the shot lands on each game |
| Players and their puppets | The puppet's mouth on V's lines | [fpp-poses](fpp-poses.md) | uncovered | – | not built (fpp-poses.md, "V's face", 2026-11-28) | – | – | – |
| Vehicles, garage, transit, traffic | A partner drives: car copy, seat, parked when it gets out | [vehicles](vehicles.md) | `drive` | mock | pass 11-22 | `drive` | ok | the car copy's physics, the puppet mounted and unmounted |
| Vehicles, garage, transit, traffic | Driving through a bad link | [vehicles](vehicles.md) | `drive-badlink` | mock | pass 11-22 | `drive-badlink` | risk: the smoothed render clock (5d18b8a2) against the scenario's 150 to 400 ms window | the copy's motion under loss |
| Vehicles, garage, transit, traffic | Riding in a partner's car, the host's street around | [vehicles](vehicles.md) | `ride-traffic` | mock | pass 11-22 | `ride-traffic` | risk: on the kinematic default since 0f038bf2: the scenario refuses a body that does not follow | our V mounted in the copy, the street streamed |
| Vehicles, garage, transit, traffic | The riders seated the same on both games | [vehicles](vehicles.md) | `proof-seated` | pair | not run | – | risk: NPC riders copied seated into the other game's car copy | the seats as each game's mounting reads them |
| Vehicles, garage, transit, traffic | Kinematic copies (vehicle_move = kinematic) | [vehicles](vehicles.md) | `ride-kinematic` | mock | not run | – | risk: the bodies' physics back is not asserted; the proxy count from `--traffic 4` | the bodies moved by the engine's kinematic move |
| Vehicles, garage, transit, traffic | Radio: the driver's station, the pocket radio quiet | [vehicles](vehicles.md) | `radio` | mock | pass 11-22 | `radio` | ok | the radio station played in the car |
| Vehicles, garage, transit, traffic | Custom paint (CrystalCoat) on every copy | [vehicles](vehicles.md) | `paint` | mock | pass 11-22 | `paint` | risk: since 8b34dbc1 our summoned car's paint is said with our V on foot: a CrystalCoat car out in the save trips the scenario's reject | the paint on the copy's appearance |
| Vehicles, garage, transit, traffic | A car our game lacks: a vanilla stand-in | [mod-compat](mod-compat.md) | `mods-unknown-vehicle` | mock | pass 11-22 | `mods-unknown-vehicle` | ok | the stand-in record spawned |
| Vehicles, garage, transit, traffic | Getting in and out every way (bail out, thrown out, entering as a passenger) | [vehicles](vehicles.md) | `wheels-bike` | mock | pass 11-22 (the rest not covered (vehicles.md Open problems)) | `wheels-bike` | ok | the mounting and unmounting events |
| Vehicles, garage, transit, traffic | Our garage is ours in the host's world; vehicle rewards credited | [garage](garage.md) | `garage-guest` | mock | pass 11-22 | `garage-guest` | ok | the garage's vehicles in the host's world |
| Vehicles, garage, transit, traffic | Driving a partner's car by its owner's word (lend) | [garage](garage.md) | `garage-lend` | mock | pass 11-22 | `garage-lend` | fixed (#242): our summoned car was noted as ours on every tick: a partner boarding the car our V drove since sat in the summoned one | the copy driven by our V |
| Vehicles, garage, transit, traffic | A partner's summoned car seen from its arrival | [garage](garage.md) | `garage-summon`, `garage-summon-host`, `garage-summon-other` | mock | garage-summon: pass 11-28 #144; garage-summon-host: fail 11-28 #144; garage-summon-other: pass 11-29 (fail 11-28 #154) | `garage-summon`, `garage-summon-host`, `garage-summon-other` | fixed (#190): `garage summon other` could pick a car that cannot be the active vehicle; risk: another active car's summon as a real arrival, the mock's boarding copy; risk: garage-summon-host needs two cars that can be the active vehicle, `garage summon other` leaves the active vehicle switched | the summoned car's arrival on our game |
| Vehicles, garage, transit, traffic | A ride its game runs (a cab, a quest car an NPC drives) | [transit](transit.md) | `ride` | mock | pass 11-27 #135 | `ride` | ok | the ride's car and seats from the game's system |
| Vehicles, garage, transit, traffic | The NCART metro | [transit](transit.md) | `metro` | mock | pass 11-22 | `metro` | ok | the metro's train and stations |
| Vehicles, garage, transit, traffic | The host's quest car: a seat for the guest | [transit](transit.md) | `scene-ride` | mock | pass 11-22 | `scene-ride` | ok | the quest car's seats and our V mounted |
| Vehicles, garage, transit, traffic | A full quest car: the guest follows | [transit](transit.md) | `scene-ride-full`, `scene-ride-follow` | mock | pass 11-27 #135 | `scene-ride-full`, `scene-ride-follow` | ok | our V following the full car |
| Vehicles, garage, transit, traffic | The host's traffic and parked cars as proxies on a guest | [traffic](traffic.md) | `traffic-guest` | mock | pass 11-22 | `traffic-guest` | risk: not run on a guest since 11-23 (proxies immortal until their owner's word, our own crowd removed); the share and the checks glue-tested (#232) | the proxy cars spawned, the guest's own traffic off |
| Vehicles, garage, transit, traffic | The host shares its traffic; a guest's rams applied; a car it takes | [traffic](traffic.md) | `traffic-host` | mock | pass 11-27 #141 | `traffic-host` | ok: the share and the checks glue-tested (#232) | the host's traffic read, the rams' damage |
| Vehicles, garage, transit, traffic | Our traffic stops for a partner on foot | [traffic](traffic.md) | `traffic-yield` | mock | pass 11-29 | `traffic-yield` | fixed (#202): the mock stood 10 m off the lanes, no car came within the lane check | the traffic AI stopping for the puppet |
| Vehicles, garage, transit, traffic | A guest that owns its area runs its world vehicles | [traffic](traffic.md) | `wheels-guest-area` | mock | pass 11-22 | `wheels-guest-area` | ok | the guest's vehicles simulated there |
| Vehicles, garage, transit, traffic | A wreck where it burned, on both games and for a rejoin | [traffic](traffic.md) | `proof-wreck` | pair | not run | – | fixed (#242): its note read "at" as a coordinate; risk: the wreck flag reaching the copy and a rejoining partner | the wreck's look on the copy |
| Vehicles, garage, transit, traffic | Traffic lights in step | [traffic](traffic.md) | `pair-traffic-lights` | pair | not run | – | fixed (#242): a guest's lights stayed on the host's colours after the session (none let go: Lights.End, the hook's list cleared); risk: a light is known once it changed in the session; drake-ave's crossing unverified | the lights' state on each game |
| Vehicles, garage, transit, traffic | A car's damage the same on every copy (dents, tyres, fire, one explosion) | [vehicle-combat](vehicle-combat.md) | `wheels-guest` | mock | pass 11-22 | `wheels-guest` | ok | the damage on each copy's model |
| Vehicles, garage, transit, traffic | A guest's shots on the host's car applied by its owner | [vehicle-combat](vehicle-combat.md) | `wheels-host` | mock | not run | – | risk: the vehicle damage path in game (wheels-host) | the damage applied on the host's car |
| Vehicles, garage, transit, traffic | A bike knocked off: it goes on riderless | [vehicle-combat](vehicle-combat.md) | `wheels-bike` | mock | pass 11-22 | `wheels-bike` | ok | the bike's physics without a rider |
| Vehicles, garage, transit, traffic | A guest on the host's mounted gun | [vehicle-combat](vehicle-combat.md) | `gunner-turret` | mock | not run | – | risk: the shot counter starting again each session | the turret mounted and its shots |
| Vehicles, garage, transit, traffic | A passenger fights from a partner's car | [vehicle-combat](vehicle-combat.md) | `passenger-combat` | mock | pass 11-22 | `passenger-combat` | ok | the passenger's combat state in the copy |
| Vehicles, garage, transit, traffic | A quickhack on a car another player drives goes to the driver | [combat](combat.md) | `hacks-car` | mock | pass 11-22 | `hacks-car` | ok | the quickhack's effect on the driver's car |
| Vehicles, garage, transit, traffic | A quickhack on a shared traffic car, marked "Hacked by" | [devices](devices.md) | `traffic-hack` | mock | pass 11-22 | `traffic-hack` | ok | the quickhack applied, the mark shown |
| Vehicles, garage, transit, traffic | A car copy into the other V hurts nobody | [vehicle-combat](vehicle-combat.md) | `wheels-run-over` | mock | pass 11-29 | `wheels-run-over` | risk: whether the copy's body, put where it is told, reaches our V on foot | the copy's collision with our V on foot |
| NPCs and regions | The host shares its NPCs: spawns and states | [npcs](npcs.md) | `npcs-host` | mock | pass 11-22 | `npcs-host` | ok | the NPCs read from the game's crowd and AI |
| NPCs and regions | A guest's proxies follow, its own crowd hidden, gone with the host | [npcs](npcs.md) | `npcs-guest`, `session-guest` | mock | pass 11-22 | `npcs-guest`, `session-guest` | ok | the proxies spawned, the crowd hidden and back |
| NPCs and regions | Proxies over a bad link | [npcs](npcs.md) | `npcs-guest-badlink` | mock | pass 11-22 | `npcs-guest-badlink` | ok | the proxies' motion under loss |
| NPCs and regions | Convergence over a lossy link | [consistency](consistency.md) | `desync-npcs` | mock | pass 11-22 | `desync-npcs` | ok | the world back in step on the game's own state |
| NPCs and regions | The host comes back with new ids: the guest resyncs | [consistency](consistency.md) | `desync-rejoin` | mock | pass 11-22 | `desync-rejoin` | ok | the proxies replaced in the game |
| NPCs and regions | NPCs near a V at 30 Hz, the rest at 10 | [netcode](netcode.md) | `npcs-near-host` | mock | pass 11-29 | `npcs-near-host` | risk: the 20-39 Hz rate at kabuki-market | the rate on a crowded street |
| NPCs and regions | NPC animation states, weapons and workspots on proxies | [npcs](npcs.md) | `npcs-anims`, `npcs-anims-host`, `npcs-anims-events` | mock | pass 11-22 | `npcs-anims`, `npcs-anims-host`, `npcs-anims-events` | fixed (#238): an NPC's first state sent fields the script VM never cleared (an AI event among them) | the animation graph, items and workspots on proxies |
| NPCs and regions | A kill seen first; NPCs the owner cannot kill | [npcs](npcs.md) | `npcs-protected` | mock | pass 11-22 | `npcs-protected` | ok | the death and the protected NPCs' state |
| NPCs and regions | How NPCs see a remote V (attitude groups) | [npcs](npcs.md) | `puppet-attitude`, `puppet-attitude-fresh` | mock | pass 11-22 | `puppet-attitude`, `puppet-attitude-fresh` | ok | the attitude system towards the puppet |
| NPCs and regions | Whom NPCs attack: a guest weighed as a player | [npcs](npcs.md) | `npcs-target-guest`, `pair-combat-target` | mock, pair | npcs-target-guest: pass 11-22; pair-combat-target: run, no verdict 11-28 #174 | `npcs-target-guest` | risk: the hits landing in game (pair-combat-target) | the targeting AI picking the puppet |
| NPCs and regions | A neutral NPC the guest shoots turns on the guest | [npcs](npcs.md) | `pair-aggro` | pair | run, no verdict 11-28 #174 | – | fixed (#399): two still Vs keep their first target (§13.202): our V fires at one hostile; risk: the hooligan dying before `npc threats` reads it | the NPC's AI turning hostile |
| NPCs and regions | Enemies scaled for each extra player near them | [npcs](npcs.md) | `enemy-scaling` | mock | pass 11-22 | `enemy-scaling` | ok | the stat pools of the NPCs |
| NPCs and regions | Enemy level the players' mean | [npcs](npcs.md) | `levels-host`, `levels-guest` | mock | levels-host: pass 11-22; levels-guest: not run | `levels-host`, `levels-guest` | fixed (#238): an NPC handed over kept the last owner's level modifier and was shifted again; risk: levels-guest expects exactly `31.000000`, a float sum may log 30.999998 | the NPCs' level from the game's power level |
| NPCs and regions | NPC voices said by every proxy's own voice | [npcs](npcs.md) | `presence-npc-voices`, `presence-npc-voices-host` | mock | presence-npc-voices: fail 11-28 #152; presence-npc-voices-host: pass 11-28 #152 | `presence-npc-voices-host` | ok: presence-npc-voices passed 11-28 (sw-chain1); later fails were the harness | the voice lines played by the proxy |
| NPCs and regions | A vendor the host runs: our own vendor of that NPC opens | [progression](progression.md) | `vendor-guest` | mock | pass 11-22 | `vendor-guest` | – | the vendor screen opened on our game |
| NPCs and regions | A placed NPC killed far away is gone here too (death ledger) | [regions](regions.md) | `ledger-guest` | mock | not run | – | risk: a placed NPC found at the fixtures | the placed NPC's spawn suppressed |
| NPCs and regions | Corpses lie where and as the owner's lie | [regions](regions.md) | `pair-corpse-pose`, `corpse-rest` | mock, pair | pair-corpse-pose: pass 11-28 #148; corpse-rest: fail 11-27 #134 | `pair-corpse-pose` | risk: corpse-rest's checks were set from the 11-28 run (a487d6ec); not rerun | the ragdolls' rest on each game |
| NPCs and regions | Apart: our own city alive, nothing hidden | [regions](regions.md) | `regions-apart` | mock | pass 11-22 | `regions-apart` | ok | our crowd and traffic running apart |
| NPCs and regions | Two regions meet: proxies of each other's NPCs, hits to the owner | [regions](regions.md) | `regions-meet` | mock | pass 11-22 | `regions-meet` | ok | the proxies and hits across two regions |
| NPCs and regions | Crowd density in an overlap | [regions](regions.md) | `regions-overlap` | mock | pass 11-22 | – | ok | the crowd's density in game |
| NPCs and regions | Our crowd held deep in another game's region for minutes and across crossings: no body freed behind its crowd manager | [traffic](traffic.md) | `pair-crowd-crossings` | pair | not run | – | ok | the crowd's walk over its agents after teleports (the 11-29 crash, `../research/engine/vehicles.md` §13.192) |
| NPCs and regions | An owner that vanishes: its NPCs inherited | [regions](regions.md) | `regions-vanish` | mock | pass 11-22 | `regions-vanish` | fixed (#238): an inherited NPC's level was shifted twice | the NPCs simulated again here |
| NPCs and regions | Companions see a guest as an ally, rally against its attackers | [combat-coverage](combat-coverage.md) | `companions-guest` | mock | not run | – | risk: a spawned NPC made follower reads as a companion (`IsPlayerCompanion`) | the companion AI towards the puppet |
| Bosses | One boss on every game: phase, bar, attacks on the partner, weak spots, death | [bosses](bosses.md) | `boss-animals`, `boss-cerberus`, `boss-chimera`, `boss-cyberpsycho`, `boss-darius`, `boss-kurt`, `boss-oda`, `boss-pl-droid`, `boss-pl-miniboss`, `boss-placide`, `boss-royce`, `boss-sasquatch`, `boss-smasher`, `boss-smasher-tower` | pair | fail 11-29 #176 | – | fixed (#193): a dead boss was dropped as gone (no death seen), Cerberus' AI events played twice, a BossState past 24 effects or 16 spots cut silently; risk: a proxy's weak spots in the owner's order, its own boss component's phases at a health jump | the boss's components, its bar on each HUD, its attacks landing |
| Bosses | A partner joins a boss fight under way | [bosses](bosses.md) | `boss-late-join` | pair | fail 11-29 #176 | – | fixed (#193): the death check; (b32) its weak spot broken before the join is checked as broken, not broken again; risk: the proxy's Smasher component reacting to its 45 % health before the owner's phase arrives | the proxy's components at a health jump |
| Bosses | Every boss record of the game's data found | [bosses](bosses.md) | `boss-catalogue` | solo | pass 11-29 | `boss-catalogue` | risk: `name:kurt`, `name:woodman`, `name:placide` fall back to any record of that name (a replacer) | the TweakDB records of the game |
| Combat (combat-coverage.md: a row each, its cells) | Power weapons, ricochets | [combat-coverage](combat-coverage.md) | `npcs-hit`, `presence-ricochet`, `pair-combat-target` | mock, pair | npcs-hit: pass 11-27 #141; presence-ricochet: pass 11-22; pair-combat-target: run, no verdict 11-28 #174 | `npcs-hit`, `presence-ricochet` | risk: pair-combat-target's hits landing in game | the hits landing on proxies and the ricochet effects |
| Combat (combat-coverage.md: a row each, its cells) | Tech weapons: charge, piercing | [combat-coverage](combat-coverage.md) | `presence-charge` | mock | pass 11-22 | `presence-charge` | ok | the charge on the puppet, the piercing hits |
| Combat (combat-coverage.md: a row each, its cells) | Smart weapons: lock-on, guided rounds | [combat-coverage](combat-coverage.md) | `combat-throw-guest` | mock | pass 11-22 | `combat-throw-guest` | ok | the smart rounds' targets in game |
| Combat (combat-coverage.md: a row each, its cells) | Dual wielding: off-hand hits | [combat-coverage](combat-coverage.md) | `outcomes-offhand`, `presence-akimbo` | mock | pass 11-22 | `outcomes-offhand`, `presence-akimbo` | ok | the off-hand's hits landing |
| Combat (combat-coverage.md: a row each, its cells) | Melee: blades, blunt, fists; wounds, knock-outs, poise | [combat-coverage](combat-coverage.md) | `npcs-punch`, `outcomes-blade`, `outcomes-knockout`, `outcomes-poise` | mock | pass 11-22 | `npcs-punch`, `outcomes-blade`, `outcomes-knockout`, `outcomes-poise` | ok | the melee hits and their reactions on the owner |
| Combat (combat-coverage.md: a row each, its cells) | Arm cyberware: mantis blades, gorilla arms, monowire | [combat-coverage](combat-coverage.md) | `relic-guest` | mock | pass 11-22 (gorilla arms' slow motion and monowire's upload not covered) | `relic-guest` | fixed (#187): a guest's strike on the torso played a head reaction on the host (`ProcessHitReactionZone`) | the arm's strikes landing and reacting |
| Combat (combat-coverage.md: a row each, its cells) | Arm cyberware on the NPC's owner: the arm in the puppet's hand, each strike made with it, a mantis kill's clean cut, the one-punch mark and its slow motion kept off the owner's V | [combat-coverage](combat-coverage.md) | `arms-host`, `arms-guest` | mock | not run | `arms-host` | risk: V's arm items (`Items.MantisBlades`, `Items.StrongArms`, `Items.NanoWires`) on the puppet's NPC body; the strike landing before the one-punch mark | the arm items on the puppet's body, the dismemberment |
| Combat (combat-coverage.md: a row each, its cells) | Arm cyberware between two games: its look holstered and drawn, real swings and charged attacks, a takedown with the arms out, an NPC's mantis blades on the partner, blocked | [combat-coverage](combat-coverage.md) | `pair-arms` | pair | not run | – | risk: the arms' holstered look (the puppet gets only `holstered_default`, engine/look.cpp); real charged attacks through the pilot | the arms' look and real attacks on both games |
| Combat (combat-coverage.md: a row each, its cells) | Thrown knives and axes | [combat-coverage](combat-coverage.md) | `combat-throw-knife` | mock | pass 11-29 | `combat-throw-knife` | fixed (#196): a stuck copy was dropped before its owner's pickup; risk: `Items.Base_Knife`, `Items.Base_Axe` held by the puppet | the thrown item's copy and its hit |
| Combat (combat-coverage.md: a row each, its cells) | Grenades: a copy from the puppet, its path, its explosion | [combat-coverage](combat-coverage.md) | `combat-throw-host`, `combat-throw-guest`, `combat-throw-bounce`, `combat-throw-kinds` | mock | combat-throw-host: pass 11-22; combat-throw-guest: pass 11-22; combat-throw-bounce: pass 11-22; combat-throw-kinds: not run | `combat-throw-host`, `combat-throw-guest`, `combat-throw-bounce`, `combat-throw-kinds` | risk: a copy can still explode on its own (on impact, `m_forceExplosion`, sinking) where it is, the real one's end then a no-op | the grenade's flight and explosion |
| Combat (combat-coverage.md: a row each, its cells) | Flash and smoke grenades | [combat-coverage](combat-coverage.md) | `combat-throw-kinds` | mock | pass 11-29 | `combat-throw-kinds` | ok | the blind effect on proxies |
| Combat (combat-coverage.md: a row each, its cells) | Recon grenade | [combat-coverage](combat-coverage.md) | `combat-throw-kinds` | mock | pass 11-29 | `combat-throw-kinds` | ok | the reveal on each game |
| Combat (combat-coverage.md: a row each, its cells) | Cutting and piercing grenades | [combat-coverage](combat-coverage.md) | `combat-throw-kinds` | mock | pass 11-29 | `combat-throw-kinds` | risk: a cutting grenade's copy asks its own delayed detonation (RequestGrenadeDetonation) | the explosion's damage on proxies |
| Combat (combat-coverage.md: a row each, its cells) | Sticky and homing grenades | [combat-coverage](combat-coverage.md) | `combat-throw-kinds` | mock | pass 11-29 | `combat-throw-kinds` | risk: a copy may detonate on its own target hit (`m_additionalAttackOnCollision`) | the stuck grenade's explosion |
| Combat (combat-coverage.md: a row each, its cells) | Arm projectile launcher | [combat-coverage](combat-coverage.md) | `combat-throw-launcher` | mock | not run | – | risk: `Items.ProjectileLauncher` held left and its projectile template standing for a round's | the projectile's template and its explosion |
| Combat (combat-coverage.md: a row each, its cells) | Sandevistan, Kerenzikov: time bubbles | [combat-coverage](combat-coverage.md) | `time` | mock | pass 11-22 | `time` | – | the time dilation around one V |
| Combat (combat-coverage.md: a row each, its cells) | Berserk, ground slam, superhero landing | [combat-coverage](combat-coverage.md) | `presence-berserk` | mock | pass 11-29 | `presence-berserk` | ok | Berserk's look on the puppet |
| Combat (combat-coverage.md: a row each, its cells) | Optical camo | [combat-coverage](combat-coverage.md) | `stealth-host`, `presence-status` | mock | pass 11-22 | `stealth-host`, `presence-status` | risk: OpticalCamoSlideCoolPerk and OpticalCamoGrapple show on the puppet only if they carry `CamoActiveOnPlayer` | the camo's look and stealth state |
| Combat (combat-coverage.md: a row each, its cells) | Chain lightning, cyberware explosion | [combat-coverage](combat-coverage.md) | uncovered | – | blocked: no way to start one on demand | – | – | – |
| Combat (combat-coverage.md: a row each, its cells) | Combat quickhacks: upload and effect to the owner | [combat-coverage](combat-coverage.md) | `hacks-upload`, `hacks-guest` | mock | pass 11-22 | `hacks-upload`, `hacks-guest` | fixed (#238): another V's effect was put on our proxy twice | the upload bar and the effect on the owner's NPC |
| Combat (combat-coverage.md: a row each, its cells) | Covert quickhacks: Ping, Whistle, Memory Wipe | [combat-coverage](combat-coverage.md) | `comms-network`, `relic-host` | mock | comms-network: fail 11-22; relic-host: pass 11-22 (Whistle and Memory Wipe on a host NPC not covered) | `relic-host` | ok: comms-network passed 11-29 | the effects on the owner's NPC |
| Combat (combat-coverage.md: a row each, its cells) | Control quickhacks: Cripple Movement, Weapon Glitch | [combat-coverage](combat-coverage.md) | uncovered | – | blocked: the records are not in the scripts (`--hack-action` needs one checked in game) | – | – | – |
| Combat (combat-coverage.md: a row each, its cells) | Ultimate quickhacks: Suicide, Cyberpsychosis, System Collapse | [combat-coverage](combat-coverage.md) | `hacks-ultimate` | mock | not run (Cyberpsychosis not covered: its effect's record is not in the scripts) | – | risk: `QuickHack.SuicideHackBase` is a base record | the effects on the owner's NPC |
| Combat (combat-coverage.md: a row each, its cells) | Breach Protocol | [combat-coverage](combat-coverage.md) | `breach-guest`, `breach-host` | mock | pass 11-22 | `breach-guest`, `breach-host` | ok | the breach minigame and its daemons |
| Combat (combat-coverage.md: a row each, its cells) | Operating systems: RAM, queue, Overclock | [combat-coverage](combat-coverage.md) | uncovered | – | the caster's own game, vanilla (W) | – | – | – |
| Combat (combat-coverage.md: a row each, its cells) | Vehicle combat | [combat-coverage](combat-coverage.md) | `wheels-guest`, `wheels-host`, `gunner-turret`, `passenger-combat` | mock | wheels-guest: pass 11-22; wheels-host: not run; gunner-turret: not run; passenger-combat: pass 11-22 | `wheels-guest`, `passenger-combat` | risk: wheels-host and gunner-turret's damage path in game | the damage on the cars and the gunner's shots |
| Combat (combat-coverage.md: a row each, its cells) | Environment: barrels, devices, turrets | [combat-coverage](combat-coverage.md) | `devices-barrel`, `pair-devices-barrel`, `turret-host`, `turret-guest` | mock, pair | pass 11-28 #153 | `devices-barrel`, `pair-devices-barrel`, `turret-host`, `turret-guest` | ok | the explosions and devices' states in game |
| Combat (combat-coverage.md: a row each, its cells) | Weak spots | [combat-coverage](combat-coverage.md) | `npcs-weakspot`, `boss-smasher` | mock, pair | npcs-weakspot: not run; boss-smasher: fail 11-29 #176 | – | fixed (#193): see the boss row; risk: a proxy's weak spots in the owner's order | the weak spots' components broken |
| Combat (combat-coverage.md: a row each, its cells) | Falls, drowning, fire on the V, shown on its puppet | [combat-coverage](combat-coverage.md) | `presence-status`, `revive-water` | mock | pass 11-22 | `presence-status`, `revive-water` | ok | the status effects on the puppet |
| Combat (combat-coverage.md: a row each, its cells) | Finishers and takedowns | [combat-coverage](combat-coverage.md) | `takedowns-host`, `takedowns-guest` | mock | pass 11-22 | `takedowns-host`, `takedowns-guest` | ok | the takedown animations on the owner's NPC |
| Combat (combat-coverage.md: a row each, its cells) | Friendly fire: off by default, the host's rule | [combat-coverage](combat-coverage.md) | `combat-friendly-fire`, `combat-friendly-fire-off`, `outcomes-guest` | mock | pass 11-22 | `combat-friendly-fire`, `combat-friendly-fire-off`, `outcomes-guest` | ok | the hits on the other V landing or not |
| Combat (combat-coverage.md: a row each, its cells) | A V never loses a limb or limps | [combat](combat.md) | `outcomes-limbs` | mock | pass 11-22 | `outcomes-limbs` | ok | our V's body and movement after the hits |
| Combat (combat-coverage.md: a row each, its cells) | The host's difficulty for a guest | [combat](combat.md) | `outcomes-guest` | mock | pass 11-22 | `outcomes-guest` | ok | the damage our V takes |
| Combat (combat-coverage.md: a row each, its cells) | Relic: a mark with no instigator; Sensory Protocol's wipe asked of the host | [combat](combat.md) | `relic-guest`, `relic-host` | mock | pass 11-22 | `relic-guest`, `relic-host` | ok | the relic's effects in game |
| Combat (combat-coverage.md: a row each, its cells) | NPC gunfire at a guest: fired from the proxy, landed by the guest's rules | [combat-coverage](combat-coverage.md) | `npcs-shoot-guest`, `npcs-hurt-guest`, `npcs-shoot-puppet` | mock | npcs-shoot-guest: fail 11-22; npcs-hurt-guest: pass 11-22; npcs-shoot-puppet: pass 11-22 | `npcs-hurt-guest`, `npcs-shoot-puppet` | fixed (#238): the NPC's own vanilla shot reset the puppet's time between hits, so a shot by a player's rules (several shooters, cover) never landed; risk: npcs-shoot-guest not rerun | the shots fired from the proxy, our V's health |
| Combat (combat-coverage.md: a row each, its cells) | NPC smart guns at a guest | [combat-coverage](combat-coverage.md) | `npcs-shoot-guest-smart` | mock | fail 11-22 | – | fixed (#238): as NPC gunfire; risk: as npcs-shoot-guest | the smart rounds' hits on our V |
| Combat (combat-coverage.md: a row each, its cells) | NPC melee at a guest, timed to its proxy's swing | [combat-coverage](combat-coverage.md) | `combat-melee-guest`, `pair-combat-target` | mock, pair | combat-melee-guest: pass 11-22; pair-combat-target: run, no verdict 11-28 #174 | `combat-melee-guest` | risk: pair-combat-target's hits landing in game | the proxy's swing and our V's health |
| Combat (combat-coverage.md: a row each, its cells) | Blocking and parrying an NPC: it recoils on its owner | [combat-coverage](combat-coverage.md) | `combat-defend` | mock | pass 11-22 | `combat-defend` | ok | the recoil animation on the owner's NPC |
| Combat (combat-coverage.md: a row each, its cells) | A blade against bullets: block, deflect | [combat-coverage](combat-coverage.md) | `pair-blade-deflect` | pair | not run | – | risk: a real block, deflect or parry in game | a real block and deflect |
| Combat (combat-coverage.md: a row each, its cells) | NPC grenades at a guest | [combat-coverage](combat-coverage.md) | `combat-throw-guest` | mock | pass 11-22 | `combat-throw-guest` | ok | the grenade's explosion and our V's health |
| Combat (combat-coverage.md: a row each, its cells) | NPC thrown knives and launchers | [combat-coverage](combat-coverage.md) | uncovered | – | not shown on guests (D) | – | – | – |
| Combat (combat-coverage.md: a row each, its cells) | NPC netrunner hacks: traced, interrupted, the squad told | [combat-coverage](combat-coverage.md) | `hacks-guest`, `hacks-interrupt`, `hacks-trace-squad` | mock | pass 11-22 | `hacks-guest`, `hacks-interrupt`, `hacks-trace-squad` | ok | the trace UI and the hack's effect |
| Combat (combat-coverage.md: a row each, its cells) | NPC area attacks and explosions at a guest | [combat-coverage](combat-coverage.md) | `npcs-blast-guest` | mock | not run | – | ok: `Attacks.FragGrenade`, `Attacks.PressureWave` named by vanilla's scripts | the blast's damage on our V |
| Combat (combat-coverage.md: a row each, its cells) | A consumable in the puppet's hand | [combat-coverage](combat-coverage.md) | `presence-consumable` | mock | pass 11-29 | `presence-consumable` | risk: which hand vanilla holds an inhaler in (ConsumableTransitions GetSlotTDBID); the mock says the left | the item in the puppet's hand |
| Combat (combat-coverage.md: a row each, its cells) | A fist fight with one of the host's NPCs | [activities](activities.md) | `contest-duel` | mock | pass 11-22 | `contest-duel` | ok | the contest's AI and outcome |
| Stealth and takedowns | Each player detected on their own: stealth meter, combat | [stealth](stealth.md) | `stealth-guest`, `stealth-host` | mock | stealth-guest: pass 11-27 #141; stealth-host: pass 11-22 | `stealth-guest`, `stealth-host` | ok | the detection meter and combat state |
| Stealth and takedowns | Movement noise from the puppet | [stealth](stealth.md) | `stealth-footsteps` | mock | pass 11-22 | `stealth-footsteps` | ok | the stimuli the NPCs hear |
| Stealth and takedowns | Takedowns, carries, throws validated by the host | [stealth](stealth.md) | `takedowns-host`, `takedowns-guest` | mock | pass 11-22 | `takedowns-host`, `takedowns-guest` | ok | the takedown and carry animations |
| Stealth and takedowns | The grapple as the game's own mount | [stealth](stealth.md) | `takedowns-mount` | mock | pass 11-22 | `takedowns-mount` | ok | the grapple's mount in game |
| Devices, glass, props | Doors: the host's word, a guest's copy first | [devices](devices.md) | `devices-door`, `devices-guest`, `pair-devices-door` | mock, pair | devices-door: fail 11-22; devices-guest: pass 11-22; pair-devices-door: pass 11-28 #148 | `devices-guest`, `pair-devices-door` | ok: devices-door passed 11-29; risk: pair-devices-autodoor needs a door unlocked in both saves | the door's device state and animation |
| Devices, glass, props | Automatic doors open for the partner's V | [devices](devices.md) | `pair-devices-autodoor` | pair | pass 11-29 | `pair-devices-autodoor` | risk: the door found is locked in the partner's save (its quest state); needs `DEVICES_AT`; risk: its locked-door message never shows (a locked door is never picked: IsKind) | the door's sensors seeing the puppet |
| Devices, glass, props | Elevators: each V carried by its own cabin | [devices](devices.md) | `devices-lift`, `pair-devices-lift` | mock, pair | devices-lift: pass 11-22; pair-devices-lift: pass 11-28 #148 | `devices-lift`, `pair-devices-lift` | ok | the lift's cabin moving our V |
| Devices, glass, props | Cameras turned friendly, switched off | [devices](devices.md) | `devices-camera`, `devices-camera-friendly`, `pair-devices-camera` | mock, pair | devices-camera: pass 11-22; devices-camera-friendly: pass 11-22; pair-devices-camera: pass 11-28 #148 | `devices-camera`, `devices-camera-friendly`, `pair-devices-camera` | ok | the camera's state and attitude |
| Devices, glass, props | Turrets: the host's aim and shots on every copy | [devices](devices.md) | `turret-host`, `turret-guest`, `pair-turret` | mock, pair | pass 11-28 #153 | `turret-host`, `turret-guest`, `pair-turret` | risk: the hands rework (e756b029, 9fb29f4f) not run since it merged | the turret's aim and shots |
| Devices, glass, props | A turret turned friendly spares both Vs | [devices](devices.md) | `turret-friendly` | mock | pass 11-22 | `turret-friendly` | risk: as the turrets' hands rework | the turret's attitude |
| Devices, glass, props | A turret in a player's hands, one at a time | [devices](devices.md) | `turret-hands`, `turret-hands-busy` | mock | pass 11-22 | `turret-hands`, `turret-hands-busy` | risk: the hands rework (any SensorDevice, flag bits) not run since it merged | the turret's control and its remote view |
| Devices, glass, props | Explosive barrels: once, for everyone | [devices](devices.md) | `devices-barrel`, `pair-devices-barrel` | mock, pair | pass 11-28 #153 | `devices-barrel`, `pair-devices-barrel` | ok | the barrel's explosion once on each game |
| Devices, glass, props | A barrel blown up before the join is a wreck | [devices](devices.md) | `devices-barrel-record`, `pair-devices-barrel-late` | mock, pair | pass 11-28 #153 | `devices-barrel-record`, `pair-devices-barrel-late` | ok | the wreck's state at the join |
| Devices, glass, props | Mines and traps | [devices](devices.md) | `pair-devices-mine` | pair | fail 11-28 #153 | – | risk: no mine found near any fixture; needs a known mine spot | the mine's state and explosion |
| Devices, glass, props | Radios and TVs: the host's station | [devices](devices.md) | `devices-media`, `pair-devices-media` | mock, pair | pass 11-28 #148 | `devices-media`, `pair-devices-media` | ok | the device's station played |
| Devices, glass, props | Glass and breakable scenery | [devices](devices.md) | `glass-guest`, `glass-latecomer`, `pair-glass` | mock, pair | glass-guest: pass 11-22; glass-latecomer: pass 11-22; pair-glass: pass 11-28 #148 | `glass-guest`, `glass-latecomer`, `pair-glass` | ok | the glass broken on each game |
| Devices, glass, props | Vending machines, ATMs, billboards: on, off, broken | [devices](devices.md) | `devices-vending`, `devices-billboard` | mock | not run (ATMs: no device class of their own in 2.50's scripts) | `devices-vending`, `devices-billboard` | risk: a machine or screen broken, then on again | the devices' states and looks |
| Devices, glass, props | A distraction (TVs, radios, speakers, vending and arcade machines, lights, billboards…) glitches on both and pulls the NPCs of whichever game runs them; ends together, never doubled | [devices](devices.md) | `pair-device-distract`, `pair-device-distract-guest` | pair | not run | – | risk: not run in game: the replayed action's look and stimulus on a copy, the NPCs of both crowds walking over on both screens; the partner's crowd spawned with our V away (b30: a guest's new NPCs near the host's V are held back) | the glitch's look and sound on each copy, its stimulus reaching that game's NPCs, the copies of the NPCs walking over, the mark on the minimap |
| Devices, glass, props | A screen's subliminal message (GlitchScreen) on both | [devices](devices.md) | `pair-device-glitch` | pair | pass 11-29 | `pair-device-glitch` | risk: not run in game: a TV within 30 m of a fixture | the screen's distortion on each copy, the program on who looks |
| Devices, glass, props | A generator's overload (a short circuit: its EMP, its wreck) on both | [devices](devices.md) | `pair-device-shortcircuit` | pair | not run | – | risk: not run in game: a generator within 30 m of a fixture; the EMP's effect on the partner's proxies | the overload's sparks, smoke and wreck on each copy |
| Devices, glass, props | A trap set off (steam, an industrial arm) on both | [devices](devices.md) | `pair-device-steam` | pair | not run | – | risk: not run in game: which devices are steam pipes and water heaters (an ActivatedDevice is assumed) | the trap's animation, steam and hits on each copy |
| Devices, glass, props | A device glitching when a V streams it in shows it, marked | [devices](devices.md) | `pair-device-distract-streamed` | pair | not run | – | risk: not run in game: the look restored on a streamed-in copy (QuestStartGlitch) | the glitch's look on a copy that streamed in |
| Devices, glass, props | A guest's world put back as it was when it leaves | [devices](devices.md) | `devices-guest` | mock | pass 11-22 | `devices-guest` | fixed (#242): a device streamed in again read the host's state as the guest's own: nothing was put back | the devices back in their own state |
| Devices, glass, props | Physics props: the area owner's motion and rest | [props](props.md) | `props-host`, `props-guest`, `props-latecomer` | mock | fail 11-28 #149 | `props-host` | fixed (#242): touches were counted after the filters, none from our own push (props-host could not pass); fixed (#190): a record's re-check took the first 32 rests in reach; risk: whether `PhysicalCollisionEvent` reaches placed props at all | the props' physics and rest |
| Devices, glass, props | Street clutter (world nodes, not shared): what lies differently after a car, a V, a blast | [props](props.md) | `pair-clutter` | pair | not run (a measurement, by hand) | – | ok | the world nodes' state on each game |
| Remote views | A camera taken: the bubble on the view, the partner's copy turns | [remote-views](remote-views.md) | `pair-remote-camera` | pair | pass 11-29 | `pair-remote-camera` | risk: whether the partner's copy of a held camera turns; the scanner's slow motion through a camera | the remote view and the camera's turn |
| Remote views | A turret taken: the copy follows, one player's hands | [remote-views](remote-views.md) | `pair-remote-turret` | pair | not run | – | fixed (#193): `remote turret` took the nearest turret of any kind (a police one), not the sentry the scenario names; risk: no `TURRET_AT` fixture yet | the remote view and the turret's aim |
| Remote views | A sniper nest taken | [remote-views](remote-views.md) | `pair-remote-nest` | pair | not run | – | risk: no `NEST_AT` fixture yet; found from find-dogtown's spot (`SPOT_FROM`) | the nest's remote view |
| Remote views | A shared car driven remotely: handed to the hacker's game | [remote-views](remote-views.md) | `pair-remote-car` | pair | not run | – | risk: the car handed over at once to the hacker's game; the `remote push` impulse moving it | the car's physics on the hacker's game |
| Remote views | A player's own car driven remotely seen moving | [remote-views](remote-views.md) | `pair-remote-own-car` | pair | not run | – | risk: the partner's parked or summoned copy taken over and moved by its state with nobody in it | the copy moved with nobody in it |
| Story | The guest's story frozen; the host's journal, calls, lines, hub, rewards mirrored | [story](story.md) | `story-guest`, `story-host`, `story-probe-pair` | mock, pair | story-guest: pass 11-22; story-host: pass 11-22; story-probe-pair: pass 11-28 #158 | `story-guest`, `story-host`, `story-probe-pair` | ok: Story.reds on core's rules (a7a30a40) answers as before, its log lines byte-identical | the journal, the quest system's freeze, the hub and the rewards |
| Story | The quest trace (phases, journal nodes) | [quest-carryover](quest-carryover.md) | `quest-trace` | solo | pass 11-22 | `quest-trace` | ok | the quest system's phases and nodes |
| Story | Story gates told in words | [story](story.md) | `gates-guest` | mock | pass 11-22 | `gates-guest` | ok | the gate's notice on screen |
| Story | Quest prefabs loaded while grouped | [story](story.md) | `prefabs-guest`, `prefabs-host` | mock | pass 11-22 | `prefabs-guest`, `prefabs-host` | ok | the prefabs streamed in |
| Story | Quest interactions asked of the host; apart, our own | [story](story.md) | `interact-guest-pickup`, `interact-guest-hostonly`, `interact-apart-own-gig` | mock | interact-guest-pickup: pass 11-28 #153; interact-guest-hostonly: pass 11-22; interact-apart-own-gig: pass 11-22 | `interact-guest-pickup`, `interact-guest-hostonly`, `interact-apart-own-gig` | ok | the interaction prompts and their outcome |
| Story | Story restrictions onto the guest's V and off | [story](story.md) | `story-restrict-guest`, `story-restrict-host` | mock | pass 11-22 | `story-restrict-guest`, `story-restrict-host` | ok | the restrictions on our V |
| Story | Private scenes: neither held nor pulled in; romance calls refused | [story](story.md) | `story-private`, `story-private-host`, `story-private-calls` | mock | pass 11-22 | `story-private`, `story-private-host`, `story-private-calls` | ok | the scene system's privacy |
| Story | Johnny, the relic's glitch | [story](story.md) | `story-johnny` | mock | pass 11-22 | `story-johnny` | ok | Johnny's scene and the glitch effects |
| Story | "Join NAME": the guest brought to the host's cinematic | [story](story.md) | `story-join` | mock | pass 11-22 | `story-join` | risk: at tier 4 with the host 100-150 m away the join offer and the host's-eyes offer share Choice1 | our V brought into the scene |
| Story | Quest items as session items, taken back out | [story](story.md) | `story-session-items` | mock | pass 11-22 | `story-session-items` | ok | the items in our inventory and out |
| Story | Gigs apart are the guest's own | [quest-carryover](quest-carryover.md) | `story-gigs-apart` | mock | pass 11-22 | `story-gigs-apart` | ok | the gig's quest state on our game |
| Story | Open-world activities: the leader's world decides | [story](story.md) | `openworld-guest`, `openworld-host`, `openworld-track` | mock | openworld-guest: fail 11-28 #146; openworld-host: pass 11-28 #146; openworld-track: fail 11-28 #151 | `openworld-guest`, `openworld-host`, `openworld-track` | risk: whether the phase setter takes a pin done here back to open (openworld-guest); openworld-track's fix not re-run | the activity's pins and state |
| Story | The host's world on a guest: its world-visible facts, story entries, world nodes and prefab variants, home by the guest's own save | [story](story.md) | `hostworld-gates`, `hostworld-leave`, `hostworld-crash`, `hostworld-crash-facts`, `pair-hostworld-nodes` | mock, pair | not run | — | risk: whether the guest's open world rebuilds the host's from the facts (the roadblocks, Dogtown), Codeware's entry phases, the world nodes' refs resolved and switched through the freeze, the trip home's load and save | the gates' facts on both games, the world nodes left to switch, the save after the trip home |
| Story | Stranded at the leave without the trip home: back where it joined from, else its nearest fast-travel point on its open side | [story](story.md) | `strand-dogtown` | mock | not run | — | risk: the fast travel's loading screen from a gate our story keeps shut | where our V stands after the leave |
| Story | A standing spot inside Dogtown for strand-dogtown (`DOGTOWN_AT`), found by dropping our V on a grid south-west of Pacifica | [story](story.md) | `find-dogtown` | solo | not run | — | risk: a drop that never settles, a spot outside the district | the spot kept in the spots file |
| Story | Dialogue choices: each player's cursor marked | [story](story.md) | `dialogue-marks-guest`, `dialogue-marks-host` | mock | pass 11-22 | `dialogue-marks-guest`, `dialogue-marks-host` | risk: the hold and marks were reworked since the pass (`TandemRootVisible`, `Listen`); they read right against vanilla's dialog widget | the dialogue hub's marks |
| Story | The host vanishes mid-story | [consistency](consistency.md) | `vanish-story` | mock | pass 11-22 | `vanish-story` | ok | our world back after the host's loss |
| Story | Spectating: walk and talk from our V, cutscenes watched | [story](story.md) | `spectate-guest`, `spectate-host` | mock | pass 11-22 | `spectate-guest`, `spectate-host` | fixed (#234): the session's end or the host vanishing left the host's-eyes offer and its Choice1 listener up | the camera on the host's scene |
| Story | Stop watching; a moment without us; interiors we cannot load | [scripted-moments](scripted-moments.md) | `spectate-leave`, `spectate-ride`, `spectate-missing` | mock | pass 11-22 | `spectate-leave`, `spectate-ride`, `spectate-missing` | ok | the camera given back, the missing interior |
| Story | Free roam under a restriction alone | [scripted-moments](scripted-moments.md) | `spectate-freeroam` | mock | pass 11-22 | `spectate-freeroam` | ok | our V free under the restriction |
| Story | Scene replay: actors posed, lines voiced | [scene-replay](scene-replay.md) | `scene-replay`, `scene-replay-host` | mock | pass 11-22 | `scene-replay`, `scene-replay-host` | ok | the actors' poses and voices |
| Story | The cutscene's camera; face rigs | [scene-replay](scene-replay.md) | `scene-camera`, `scene-face` | mock | pass 11-22 | `scene-camera`, `scene-face` | ok | the camera and the faces' rigs |
| Story | A real scene on two games, screenshot pairs | [scene-replay](scene-replay.md) | `pair-scene-look`, `proof-cutscene-stream` | pair | pair-scene-look: run, no verdict 11-28 #174; proof-cutscene-stream: not run | – | risk: the guest auto-watching the test moment; a vanilla scene refused | the scene's look on both games |
| Story | Listening in on a guest's conversation: its vendor heard, read and posed on the host near, its picks read | [scene-replay](scene-replay.md) | `pair-listen-vendor` | pair | not run | – | risk: a vendor's bark scene holds no V (drink_generic_store, b29); Misty's default dialogue (misty_default, its tier events) played at the test field found her gone and never held V (b30): played by Viktor's clinic, next to her shop (SCENE_AT), not run there yet (SCENE, ENTRY, HAND); the scenario fails at once when V has no part | the line voiced on our copy of the vendor, the board's line under its real id, the vendor posed by the partner's scene, the partner's pick read on our board once |
| Story | Listening in on the host's conversation: heard by a guest near, nothing of its story | [scene-replay](scene-replay.md) | `pair-listen-host` | pair | not run | – | risk: as pair-listen-vendor | the line voiced on the guest's copy, its board, the vendor posed; no hold on the guest |
| Story | Romance and listed scenes stay private while listening in | [scene-replay](scene-replay.md) | `pair-listen-romance` | pair | not run | – | risk: Judy's scene refused outside its quest | the romance scene's class from its resource, the partner's busy view, nothing heard |
| Story | Listening in reaches 40 m, no further | [scene-replay](scene-replay.md) | `pair-listen-far` | pair | not run | – | risk: as pair-listen-vendor | nothing on the far game's board or pose stream, the scene heard once near |
| Story | A scene started by the scene system's own entry (§13.180) | [story](story.md) | `story-scene-play` | pair | run, no verdict 11-28 #174 | – | risk: `CreateSceneInstance` playing the scene (§13.180) | the scene played by CreateSceneInstance |
| Progression, saves, loot, trade | Saving locked in a session; the guest's world back when the host goes | [progression](progression.md) | `saves-leave` | mock | pass 11-22 | `saves-leave` | ok: its rules in core (#230), glue tested | the save system locked and our world back |
| Progression, saves, loot, trade | The pause menu's Exit saves a guest first | [progression](progression.md) | `exit-guest`, `exit-owed` | mock | pass 11-22 | `exit-guest`, `exit-owed` | ok | the save written before the exit |
| Progression, saves, loot, trade | The host's Exit: its guest told | [progression](progression.md) | `exit-host` | mock | pass 11-22 | `exit-host` | ok | the host's exit to the main menu |
| Progression, saves, loot, trade | A guest's checkpoint mid-session | [progression](progression.md) | `saves-checkpoint` | mock | pass 11-22 | `saves-checkpoint` | ok | the checkpoint save |
| Progression, saves, loot, trade | The level gap (host's rule) | [progression](progression.md) | `levels-gap` | mock | pass 11-29 | `levels-gap` | ok | the levels applied in game |
| Progression, saves, loot, trade | Per-player loot from a proxy's corpse | [loot](loot.md) | `loot-corpse` | mock | pass 11-22 | `loot-corpse` | ok | the loot rolled on the corpse |
| Progression, saves, loot, trade | Dropped items shared | [loot](loot.md) | `loot-drop` | mock | pass 11-22 | `loot-drop` | fixed (#238): a drop of more than 16 stacks at once kept the rest in the inventory, nothing dropped | the dropped item's entity |
| Progression, saves, loot, trade | Quest items every player's | [loot](loot.md) | `loot-quest` | mock | pass 11-22 | `loot-quest` | ok | the quest item in each inventory |
| Progression, saves, loot, trade | Trade: the stash screen as the table | [trade](trade.md) | `trade-peer` | mock | pass 11-22 | `trade-peer` | ok: what may be traded in core (#233), glue tested | the stash screen and the items moved |
| Progression, saves, loot, trade | Trade, Revive and the vendor as the game's own prompts | [prompts](prompts.md) | `prompts-game`, `prompts-revive` | mock | pass 11-22 | `prompts-game`, `prompts-revive` | risk: the revive hold on the game's own prompt has not run in game; a missed release would keep it held | the interaction prompts on the puppet |
| Progression, saves, loot, trade | Drawn prompts (native_prompts = off) | [prompts](prompts.md) | `prompts-drawn` | mock | pass 11-22 | `prompts-drawn` | ok | our prompts drawn on screen |
| Comms and the phone | Pings: spot, danger, withdrawal | [comms](comms.md) | `comms-pings` | mock | pass 11-22 | `comms-pings` | ok | the pings' mappins and sounds |
| Comms and the phone | The link: consent, tags both ways | [comms](comms.md) | `comms-link`, `hud-linked` | mock | comms-link: fail 11-22; hud-linked: pass 11-22 | `hud-linked` | ok: comms-link passed 11-29 (main-pass worktree); attitude relations handled in Attitudes.reds | the tags on each display |
| Comms and the phone | Waypoints shared | [comms](comms.md) | `comms-waypoint` | mock | pass 11-22 | `comms-waypoint` | ok | the waypoint on the map |
| Comms and the phone | The tracked objective as a waypoint | [comms](comms.md) | `comms-objective` | mock | pass 11-22 | `comms-objective` | ok | the objective's mappin |
| Comms and the phone | The team target ("Mark target") | [comms](comms.md) | `comms-target` | mock | pass 11-29 | `comms-target` | fixed (#199): a session's link consent kept the names of an ended session's players (the next mock host is player 1 again) | the target's mark |
| Comms and the phone | A partner's quickhacks in their colour; its enemy ping | [comms](comms.md) | `comms-hacks`, `comms-enemy` | mock | pass 11-22 | `comms-hacks`, `comms-enemy` | ok | the colours on the game's widgets |
| Comms and the phone | The Ping's network on a device | [comms](comms.md) | `comms-network` | mock | fail 11-22 | – | ok: passed 11-29 (main-pass worktree) | the network's highlight |
| Comms and the phone | The phone's contact list with partners first | [comms](comms.md) | `phone-link` | mock | pass 11-29 | `phone-link` | ok | the phone's contact list |
| Comms and the phone | A partner's call as the game's own call | [comms](comms.md) | `phone-ring`, `phone-holocall-ring`, `phone-holocall-call`, `pair-phone-call` | mock, pair | phone-ring: fail 11-22; phone-holocall-ring: pass 11-28 #159; phone-holocall-call: pass 11-28 #159; pair-phone-call: pass 11-28 #159 | `phone-holocall-ring`, `phone-holocall-call`, `pair-phone-call` | fixed (#234): phone-holocall-ring waited 15 s for a close that comes after 30 s with the call's choices up; risk: phone-ring not rerun | the holocall UI and ring |
| Comms and the phone | A call's outcomes: busy, declined, no answer, unavailable | [comms](comms.md) | `phone-call-outcomes` | mock | pass 11-28 #159 | `phone-call-outcomes` | ok | the call's end on the phone |
| Comms and the phone | Regroup and trade from the phone | [comms](comms.md) | `phone-regroup`, `phone-trade` | mock | phone-regroup: pass 11-29; phone-trade: fail 11-22 | `phone-regroup` | fixed (#203): `phone open` says whether the phone is enabled; risk: the game drops an open while the phone is disabled (combat, a scene) | the phone's actions |
| Comms and the phone | A call's choices: the phone row's actions on the call, picked on either game, the call over on both | [comms](comms.md) | `pair-phone-choices` | pair | run, no verdict 11-28 #163 (choices on screen, the probe read "drawn false": fixed 11-29) | – | fixed (#163): the phone row's actions on the call; risk: a "Join NAME" pick leaves the partner's call up to its 30 s (Travel.reds' answer ends no call) | the choices on screen |
| Time and pause | The pause menu pauses everyone | [time](time.md) | `pause`, `pause-own` | mock | pause: pass 11-22; pause-own: pass 11-23 observer.md | `pause`, `pause-own` | ok | the world paused on each game |
| Time and pause | Time bubbles: a Sandevistan slows the NPCs around its V only | [time](time.md) | `time` | mock | pass 11-22 | `time` | ok | the time dilation on those NPCs |
| Time and pause | The scanner's slow motion is a bubble | [time](time.md) | `time-scan` | mock | pass 11-22 | `time-scan` | ok | the scanner's dilation |
| Time and pause | The host's menus slow nothing while others play | [time](time.md) | `time-menus` | mock | pass 11-22 | `time-menus` | ok | time running under the host's menus |
| Time and pause | A mod's slow motion shared as a bubble | [time](time.md) | `time-mod-slowmo` | mock | pass 11-29 | `time-mod-slowmo` | fixed (#242): its first check expected 0.5, the script prints 0.500000 | the time system's dilation |
| Travel | Fast travel together: offers both ways | [travel](travel.md) | `travel` | mock | fail 11-27 #139 | – | fixed (#203): a refused join names the engine's locks; risk: travel's street-body and workspot fixes not rerun | the fast travel and its loading screen |
| Travel | Regroup with a partner far away, behind the loading screen | [travel](travel.md) | `regroup`, `regroup-hidden` | mock | regroup: fail 11-27 #139; regroup-hidden: pass 11-27 #139 | `regroup`, `regroup-hidden` | risk: "fast travel is locked here" once (the lock now named, #203) | the jump behind the loading screen |
| Travel | The host taken far by a quest: the guest offered to join | [travel](travel.md) | `regroup-jump` | mock | pass 11-27 #139 | `regroup-jump` | – | the offer after the host's jump |
| Down, revive, respawn | Down, revived by a partner, up | [revive](revive.md) | `revive-peer`, `revive-game`, `prompts-revive` | mock | revive-peer: pass 11-28 #133; revive-game: pass 11-28 #133; prompts-revive: pass 11-22 | `revive-peer`, `revive-game`, `prompts-revive` | ok | the downed state and the revive |
| Down, revive, respawn | Out after a second down | [revive](revive.md) | `revive-out` | mock | pass 11-28 #133 | `revive-out` | ok | the out state |
| Down, revive, respawn | Nobody up: the session lost | [revive](revive.md) | `revive-lost` | mock | pass 11-22 | `revive-lost` | ok | the death screen |
| Down, revive, respawn | Down in a car, or in a wreck | [revive](revive.md) | `revive-car`, `revive-wreck` | mock | revive-car: pass 11-28 #133; revive-wreck: pass 11-22 | `revive-car`, `revive-wreck` | ok | the downed state in a car |
| Down, revive, respawn | Down in deep water | [revive](revive.md) | `revive-water` | mock | pass 11-22 | `revive-water` | ok | the downed state in water |
| Down, revive, respawn | Where a respawn puts you: on foot, a free seat, a point, Viktor's | [revive](revive.md) | `respawn-foot`, `respawn-car`, `respawn-point`, `respawn-viktor` | mock | respawn-foot: pass 11-22; respawn-car: pass 11-22; respawn-point: fail 11-22; respawn-viktor: pass 11-22 | `respawn-foot`, `respawn-car`, `respawn-viktor` | risk: respawn-point likely fixed by 6833f42a (a world rebuild no longer a respawn); not rerun | our V placed at the respawn |
| Down, revive, respawn | No far respawn out of a locked quest area | [revive](revive.md) | `respawn-locked` | mock | pass 11-22 | `respawn-locked` | ok | our V kept in the quest area |
| Down, revive, respawn | The reviver vanishes mid-revive | [revive](revive.md) | `vanish-down` | mock | pass 11-22 | `vanish-down` | ok | the revive ended |
| Police | Heat per player: a guest's own stars | [police](police.md) | `police-guest` | mock | pass 11-22 | `police-guest` | ok | the police system's heat |
| Police | The area owner chases a wanted guest, never the host's V | [police](police.md) | `police-host`, `police-spare-host`, `pair-police` | mock, pair | police-host: pass 11-22; police-spare-host: pass 11-22; pair-police: pass 11-28 #148 | `police-host`, `police-spare-host`, `pair-police` | fixed (#238): an officer our V attacked stayed off it when another V's hit landed in a later frame | the police AI's targets |
| Police | Cars and the MaxTac AV | [police](police.md) | `police-host-cars` | mock | pass 11-22 | `police-host-cars` | ok | the police vehicles spawned |
| Police | The partner's stars, the game's way | [police](police.md) | `police-partner-stars`, `pair-police-area` | mock, pair | police-partner-stars: pass 11-27 #141; pair-police-area: pass 11-28 #148 | `police-partner-stars`, `pair-police-area` | ok | the stars on our HUD |
| World, other worlds, activities | Time of day, weather, rain, the city's lights: the host's on both games | [world](world.md) | `pair-world` | pair | not run (by hand against a mock host, 2026-11-18 (world.md)) | – | fixed (#242): world-compare let a clock gap past a day pass; risk: puddles and wetness build up over time, so a fresh guest's may differ; the clock check's margin | the time, weather and lights on each game |
| World, other worlds, activities | A V in another world: its body kept, the others hidden | [elsewhere](elsewhere.md) | `elsewhere-dive`, `story-worlds` | mock | pass 11-22 | `elsewhere-dive`, `story-worlds` | ok | the body kept and the world hidden |
| World, other worlds, activities | V's bed: everyone asked, the clock moved | [activities](activities.md) | `apartment-bed` | mock | not run | – | risk: needs a person in game | the bed's workspot and the clock |
| World, other worlds, activities | V's shower, traced end to end | [activities](activities.md) | `apartment-shower` | mock | not run | – | risk: needs a person in game | the shower's scene |
| World, other worlds, activities | V's apartment: mirror, wardrobe, stash, computer, a seat | [activities](activities.md) | `apartment-tour` | mock | not run | – | risk: needs a person in game | the apartment's devices |
| World, other worlds, activities | The time skip: asked, agreed, declined | [activities](activities.md) | `skip-wheel`, `skip-asked` | mock | pass 11-22 | `skip-wheel`, `skip-asked` | ok | the time skip's wheel and clock |
| World, other worlds, activities | A race watched | [activities](activities.md) | `race-watch` | mock | pass 11-22 | `race-watch` | ok: our race's tick and a starter's word glue-tested (#232) | the race's cars and standings |
| Other mods | A weapon, clothes or car a partner's game lacks: stand-ins, said once | [mod-compat](mod-compat.md) | `mods-unknown-held`, `mods-unknown-look`, `mods-unknown-vehicle` | mock | pass 11-22 | `mods-unknown-held`, `mods-unknown-look`, `mods-unknown-vehicle` | ok | the stand-in records spawned |
| Other mods | Weather kept against other mods | [mod-compat](mod-compat.md) | uncovered | – | blocked: needs another mod's weather change | – | – | – |
| Session health | A player who vanishes (no goodbye): in a car, mid-revive, mid-story | [consistency](consistency.md) | `vanish-drive`, `vanish-down`, `vanish-story` | mock | pass 11-22 | `vanish-drive`, `vanish-down`, `vanish-story` | ok | the world back after the loss |
| Session health | Soak against the simulated second game | [sim](sim.md) | `soak-guest`, `soak-host` | mock | soak-guest: pass 11-22; soak-host: fail 11-22 | – | risk: each soak-host fail was one referee violation, each fixed since (41cab0bd, b83210dd, 99bc1372); not rerun | the game up and in step for 10 min |
| Session health | The observer's trail and captures | [observer](observer.md) | `observer` | mock | not run | – | risk: "files only in observer/" not checked | the files written on the game machine |
| Session health | The recorder: segments written, no co-op side effect | [recordings](recordings.md) | `recorder` | solo | pass 11-22 | `recorder` | fixed (#234): on an instance the nothing-listens check read the main game's port | the segments written on the game machine |
| The harness | Every fixture visited | [testing](testing.md) | `fixtures-survey` | solo | pass 11-22 | – | – | what stands at each spot in the world |
| The harness | The pilot plays our real V: street, fight, takedown | [autopilot](autopilot.md) | `pilot-street`, `pilot-fight`, `pilot-takedown` | mock | not run | – | ok | our real V driven by the pad |
| Parity: the world (parity.md, a row each) | 1 NPC voices | [parity](parity.md) | `presence-npc-voices`, `presence-npc-voices-host` | mock | presence-npc-voices: fail 11-28 #152; presence-npc-voices-host: pass 11-28 #152 | `presence-npc-voices-host` | ok: presence-npc-voices passed 11-28 | the voice lines on the proxies |
| Parity: the world (parity.md, a row each) | 2 Traffic, parked cars, lights | [parity](parity.md) | `traffic-guest`, `traffic-host`, `proof-seated` | mock, pair | traffic-guest: pass 11-22; traffic-host: pass 11-27 #141; proof-seated: not run | `traffic-guest`, `traffic-host` | risk: NPC riders seated in the copy (proof-seated) | the traffic and lights on each game |
| Parity: the world (parity.md, a row each) | 3 Corpses where they lie | [parity](parity.md) | `pair-corpse-pose` | pair | pass 11-28 #148 | `pair-corpse-pose` | ok | the ragdolls' rest |
| Parity: the world (parity.md, a row each) | 4 Physics props | [parity](parity.md) | `props-host`, `props-guest`, `props-latecomer`, `pair-clutter` | mock, pair | props-host: fail 11-28 #149; props-guest: fail 11-28 #149; props-latecomer: fail 11-28 #149; pair-clutter: not run | `props-host` | fixed (#242): see Physics props; risk: collisions on placed props | the props' physics |
| Parity: the world (parity.md, a row each) | 5 A player's summoned car | [parity](parity.md) | `garage-summon`, `garage-summon-host`, `garage-summon-other` | mock | garage-summon: pass 11-28 #144; garage-summon-host: fail 11-28 #144; garage-summon-other: pass 11-29 (fail 11-28 #154) | `garage-summon`, `garage-summon-host`, `garage-summon-other` | fixed (#190): see the summoned car row | the summoned car's arrival |
| Parity: the world (parity.md, a row each) | 6 Decals | [parity](parity.md) | uncovered | – | not readable (parity.md) | – | – | – |
| Parity: the world (parity.md, a row each) | 7 Police units, cars, AVs | [parity](parity.md) | `pair-police`, `police-host-cars` | mock, pair | pair-police: pass 11-28 #148; police-host-cars: pass 11-22 | `pair-police`, `police-host-cars` | ok | the police units on each game |
| Parity: the world (parity.md, a row each) | 8 The wanted level shown | [parity](parity.md) | `police-partner-stars`, `pair-police-area` | mock, pair | police-partner-stars: pass 11-27 #141; pair-police-area: pass 11-28 #148 | `police-partner-stars`, `pair-police-area` | ok | the stars on the HUD |
| Parity: the world (parity.md, a row each) | 9 Ambient trains, NCART | [parity](parity.md) | `metro` | mock | pass 11-22 | `metro` | ok | the trains in game |
| Parity: the world (parity.md, a row each) | 10 Gangs, quest NPCs, crowds | [parity](parity.md) | `regions-meet`, `pair-combat-target` | mock, pair | regions-meet: pass 11-22; pair-combat-target: run, no verdict 11-28 #174 | `regions-meet` | risk: pair-combat-target's hits landing in game | the NPCs on each game |
| Parity: the world (parity.md, a row each) | 11 Doors, gates, automatic doors | [parity](parity.md) | `pair-devices-door`, `pair-devices-autodoor` | pair | pair-devices-door: pass 11-28 #148; pair-devices-autodoor: fail 11-28 #153 | `pair-devices-door`, `pair-devices-autodoor` | risk: pair-devices-autodoor needs a door unlocked in both saves | the doors' states on each game |
| Parity: the world (parity.md, a row each) | 12 Elevators | [parity](parity.md) | `pair-devices-lift` | pair | pass 11-28 #148 | `pair-devices-lift` | ok | the cabins on each game |
| Parity: the world (parity.md, a row each) | 13 Cameras, turrets | [parity](parity.md) | `pair-devices-camera`, `pair-turret` | pair | pair-devices-camera: pass 11-28 #148; pair-turret: pass 11-28 #153 | `pair-devices-camera`, `pair-turret` | risk: the turrets' hands rework not run since it merged | the devices' states on each game |
| Parity: the world (parity.md, a row each) | 14 Barrels, mines | [parity](parity.md) | `pair-devices-barrel`, `pair-devices-mine` | pair | pair-devices-barrel: pass 11-28 #153; pair-devices-mine: fail 11-28 #153 | `pair-devices-barrel` | risk: no mine spot known (pair-devices-mine) | the explosions on each game |
| Parity: the world (parity.md, a row each) | 15 Explosions and fires | [parity](parity.md) | `pair-devices-barrel`, `proof-wreck` | pair | pair-devices-barrel: pass 11-28 #153; proof-wreck: not run | `pair-devices-barrel` | risk: the wreck flag on the copy (proof-wreck) | the explosions and wrecks |
| Parity: the world (parity.md, a row each) | 16 Glass, signs | [parity](parity.md) | `pair-glass` | pair | pass 11-28 #148 | `pair-glass` | ok | the glass on each game |
| Parity: the world (parity.md, a row each) | 17 Lightning, rain's build-up, puddles | [parity](parity.md) | `pair-world` | pair | not run (lightning strikes are each game's (not readable)) | – | fixed (#242): see Time of day; risk: wetness builds up on each game (pair-world) | the wetness on each game |
| Parity: the world (parity.md, a row each) | 18 Time of day | [parity](parity.md) | `pair-world` | pair | not run | – | fixed (#242): world-compare's clock gap past a day; risk: the clock check's margin (pair-world) | the clock on each game |
| Parity: the world (parity.md, a row each) | 19 Weather | [parity](parity.md) | `pair-world` | pair | not run | – | risk: as time of day (pair-world) | the weather on each game |
| Parity: the world (parity.md, a row each) | 20 NCPD activities | [parity](parity.md) | `openworld-guest`, `openworld-host` | mock | openworld-guest: fail 11-28 #146; openworld-host: pass 11-28 #146 | `openworld-guest`, `openworld-host` | risk: the phase setter on a done pin (openworld-guest) | the activities' pins and state |
| Parity: the world (parity.md, a row each) | 26b areas and gates the story opens | [parity](parity.md) | `hostworld-gates`, `hostworld-leave` | mock, pair | not run | — | risk: the open world's reaction to the host's facts | the gates' facts on both games |
| Parity: the world (parity.md, a row each) | 21 Radio in a car | [parity](parity.md) | `radio` | mock | pass 11-22 | `radio` | ok | the station played |
| Parity: the world (parity.md, a row each) | 22 Billboards, holograms | [parity](parity.md) | `pair-devices-billboard` | pair | pass 11-29 | `pair-devices-billboard` | risk: as vending machines | the billboards' states |
| Parity: the world (parity.md, a row each) | 23 Screens, TVs, radios in rooms | [parity](parity.md) | `pair-devices-media` | pair | pass 11-28 #148 | `pair-devices-media` | ok | the devices' stations |
| Parity: the world (parity.md, a row each) | 24 Wildlife: the cat | [parity](parity.md) | uncovered | – | blocked: no fixture with the apartment's cat | – | – | – |
| Parity: the world (parity.md, a row each) | 25 Vending machines, ATMs | [parity](parity.md) | `pair-devices-vending` | pair | pass 11-29 | `pair-devices-vending` | risk: as above | the machines' states |
| Parity: the world (parity.md, a row each) | 26 Quest objects, scene props, interiors | [parity](parity.md) | `prefabs-guest`, `interact-guest-pickup` | mock | prefabs-guest: pass 11-22; interact-guest-pickup: pass 11-28 #153 | `prefabs-guest`, `interact-guest-pickup` | ok | the prefabs and the pickups |
| Parity: the world (parity.md, a row each) | 27 Loot glow, containers | [parity](parity.md) | `loot-corpse` | mock | pass 11-22 | `loot-corpse` | ok | the loot on the corpse |
| Parity: the world (parity.md, a row each) | 28 Vendors' stock | [parity](parity.md) | `vendor-guest` | mock | pass 11-22 | `vendor-guest` | – | the vendor screen |
| Parity: the world (parity.md, a row each) | 29 Apartments | [parity](parity.md) | `apartment-tour` | mock | not run | – | risk: needs a person in game | the apartment's devices |
| Parity: the world (parity.md, a row each) | 30 Fans, signs, idle loops | [parity](parity.md) | uncovered | – | each game's own (not readable) | – | – | – |
| Parity: the mod (parity.md, a row each) | 1 Scenes, spectating | [parity](parity.md) | `spectate-guest`, `scene-replay`, `pair-scene-look` | mock, pair | spectate-guest: pass 11-22; scene-replay: pass 11-22; pair-scene-look: run, no verdict 11-28 #174 | `spectate-guest`, `scene-replay` | risk: a vanilla scene refused (pair-scene-look) | the scenes on each game |
| Parity: the mod (parity.md, a row each) | 2 Riding along, no free seat | [parity](parity.md) | `scene-ride-full`, `scene-ride-follow` | mock | pass 11-27 #135 | `scene-ride-full`, `scene-ride-follow` | ok | the guest following the car |
| Parity: the mod (parity.md, a row each) | 3 Dialogue choices | [parity](parity.md) | `dialogue-marks-guest`, `dialogue-marks-host` | mock | pass 11-22 | `dialogue-marks-guest`, `dialogue-marks-host` | – | the hub's marks |
| Parity: the mod (parity.md, a row each) | 4 Down and revive | [parity](parity.md) | `revive-game`, `prompts-revive` | mock | revive-game: pass 11-28 #133; prompts-revive: pass 11-22 | `revive-game`, `prompts-revive` | ok | the downed state and the revive |
| Parity: the mod (parity.md, a row each) | 5 Joining, arrival | [parity](parity.md) | `coop-arrive`, `arrival-fade` | mock | coop-arrive: pass 11-22; arrival-fade: pass 11-27 #136 | `coop-arrive`, `arrival-fade` | – | the arrival behind the loading screen |
| Parity: the mod (parity.md, a row each) | 6 Party HUD, nameplates | [parity](parity.md) | `presence-hud`, `nameplate-projection` | mock | pass 11-22 | `presence-hud`, `nameplate-projection` | – | the widgets drawn |
| Parity: the mod (parity.md, a row each) | 7 Hits on puppets and proxies | [parity](parity.md) | `npcs-hit`, `presence-reactions`, `presence-reactions-host`, `presence-hit-taken` | mock | npcs-hit: pass 11-27 #141; presence-reactions: pass 11-22; presence-reactions-host: pass 11-22; presence-hit-taken: pass 11-22 | `npcs-hit`, `presence-reactions`, `presence-reactions-host`, `presence-hit-taken` | ok | the hit reactions |
| Parity: the mod (parity.md, a row each) | 8 Trade | [parity](parity.md) | `trade-peer`, `prompts-game` | mock | pass 11-22 | `trade-peer`, `prompts-game` | – | the stash screen |
| Parity: the mod (parity.md, a row each) | 9 Phone, holocalls | [parity](parity.md) | `phone-holocall-ring`, `phone-holocall-call` | mock | pass 11-28 #159 | `phone-holocall-ring`, `phone-holocall-call` | – | the holocall UI |
| Parity: the mod (parity.md, a row each) | 10 Regroup, fast travel together | [parity](parity.md) | `travel`, `regroup` | mock | fail 11-27 #139 | `regroup` | fixed (#242): an answer picked on our call (Join NAME) left the call up for 30 s; risk: the 11-27 failure (fast travel locked there): 5e3b3bf7 names the lock's reason, nothing lifts it | the jump and loading screen |
| Parity: the mod (parity.md, a row each) | 11 Vendors | [parity](parity.md) | `vendor-guest` | mock | pass 11-22 | `vendor-guest` | – | the vendor screen |
| Parity: the mod (parity.md, a row each) | 12 Notices, degraded | [parity](parity.md) | `notices-news` | mock | pass 11-27 #137 | `notices-news` | – | the notifications on screen |
| Parity: the mod (parity.md, a row each) | 13 Police | [parity](parity.md) | `police-host-cars` | mock | pass 11-22 | `police-host-cars` | fixed (#238): as the area owner's chase | the police units |
| Parity: the mod (parity.md, a row each) | 14 Stealth, takedowns | [parity](parity.md) | `stealth-guest`, `takedowns-host` | mock | stealth-guest: pass 11-27 #141; takedowns-host: pass 11-22 | `stealth-guest`, `takedowns-host` | ok | the detection and takedowns |
| Parity: the mod (parity.md, a row each) | 15 Quickhacks, devices | [parity](parity.md) | `hacks-upload`, `devices-camera` | mock | pass 11-22 | `hacks-upload`, `devices-camera` | fixed (#238): as combat quickhacks | the hacks' effects and devices' states |
| Parity: the mod (parity.md, a row each) | 16 Story sync, gates | [parity](parity.md) | `story-guest`, `gates-guest` | mock | pass 11-22 | `story-guest`, `gates-guest` | – | the journal and gates |
| Parity: the mod (parity.md, a row each) | 17 Saves on leave | [parity](parity.md) | `saves-leave`, `exit-guest` | mock | pass 11-22 | `saves-leave`, `exit-guest` | – | the saves written |
| Parity: the mod (parity.md, a row each) | 18 Loot | [parity](parity.md) | `loot-corpse`, `loot-quest` | mock | pass 11-22 | `loot-corpse`, `loot-quest` | fixed (#238): as dropped items | the loot rolled |
| Parity: the mod (parity.md, a row each) | 19 Apartments | [parity](parity.md) | `apartment-bed` | mock | not run | – | risk: needs a person in game | the bed's workspot |
| Parity: the mod (parity.md, a row each) | 20 Co-op menus | [parity](parity.md) | `coop` | mock | pass 11-22 | `coop` | – | the menu in the running game |
