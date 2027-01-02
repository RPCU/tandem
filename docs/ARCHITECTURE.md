# tandem — architecture

tandem is a co-op multiplayer mod for Cyberpunk 2077 (patch 2.50, PC, Windows
or Proton), written from scratch. Two to four players share **one Night
City**: same story, same enemies, same time and weather, each with their own
V. The goal is not "see each other in your own games" but **one world that
several games render**; every design choice follows from that.

This file is the core. Each subsystem has its own file: read only those your
task touches ([Topic files](#topic-files)).

## Principles

1. **One world, one decider per thing.** Every piece of shared state has
   exactly one owner at a time. The others display it; they never simulate a
   competing copy. (The campaign fork let every game run its own copy of each
   enemy and synced only health: enemies stood in different places on each
   screen. That is the failure tandem is designed against.)
2. **Your own V is yours.** Movement, aiming, shooting and menus never wait
   for the network. Responsiveness of your own character beats strict
   consistency; corrections arrive as gentle blends, never snaps.
3. **The host's game runs the shared rules; each game runs the city
   around its V.** Quests, time, weather and the session are the host's.
   NPCs are owned per NPC by the game that runs them: each game keeps the
   crowd around its own V, and players near each other see each other's
   NPCs as proxies (`architecture/regions.md`).
   The traffic and the police around a V are its area owner's; a V's own
   heat stays its own game's.
4. **Facts over guesses.** Engine access goes by name (RTTI, scripts,
   Codeware) or by address-library hash. A hand-measured offset or vtable
   slot is used only behind a layout check
   ([Talking to the engine safely](#talking-to-the-engine-safely)).
5. **Seen and heard.** Everything a puppet shows comes with the game's own
   feedback for it: an animation with its sounds (footsteps, landing,
   reload, holster), a shot with its muzzle flash, shells and report, an
   impact with its decal and hit sound, a vehicle with its engine and tyres.
   A remote action that is only animated, or only heard, is a bug. A
   feature is done when both are there, and the test checks both (a sound
   needs a person listening: note it in the test plan).
6. **Feels native.** Co-op must feel like part of the game, not a mod on
   top of it: smooth motion with no pops or snaps, the game's own
   animations, sounds, UI style and prompts, no debug-looking stand-ins in
   front of the player (a puppet that is invisible, naked, frozen or
   sliding is a bug, not a phase). When a feature works, polish it before
   calling it done: transitions (getting in a car, someone joining,
   someone leaving), edge cases, and how it looks from the other player's
   side.
7. **Testable alone.** Everything that is not engine glue lives in `core/`,
   runs on Linux, and is tested without the game. The mock player
   (`tandem-peer`) stands in for a second game.

## Components

- **Game PC** (Windows or Proton): `Cyberpunk2077.exe` loads, through
  RED4ext, `tandem.dll` (`plugin/`) with a game thread (sample V, apply the
  world) and a net thread (`core/`'s `Endpoint` over ENet); and, through
  redscript, its `scripts/` (UI, events).
- **Linux**: `tandem-peer` (`peer/`), the mock player, on the same `core/`.
- **Kubernetes**: `tandem-relay` (`relay/`, Go), which forwards opaque
  datagrams: a share-nothing fleet of replicas, each owning its sessions
  and its shard of join codes.
- Games and mock players talk UDP, direct or through the relay.

<!-- prettier-ignore -->
| Path | What | Built or checked by |
| --- | --- | --- |
| `core/` | protocol, transport (ENet), session (`Endpoint`); platform-independent C++23 | both CMake presets |
| `plugin/` | the RED4ext plugin (`tandem.dll`, Windows x64): entry points, config, net thread; `report/`: `tandem-report.exe`, the bug report without the game | `windows` preset (clang-cl) |
| `peer/` | `tandem-peer`, the mock player (Linux); `peer/sim/`: the simulated second game (`tandem_sim`: referee, world, story, V, personas, coverage) | `linux` preset |
| `tests/` | doctest unit and loopback tests of `core/` (Linux) | `linux` preset |
| `relay/` | `tandem-relay`, NAT fallback (Go, stdlib only): `cmd/tandem-relay`, `internal/relay`; `Dockerfile`: the image without Nix | Go / `nix/relay.nix` / `docker build relay/` |
| `nix/`, `default.nix` | relay package and OCI image (and its arm64 twin, `relayImageArm64`); redscript (the game's scc, built for Linux); redscript-vm, patched to run our scripts outside the game | `nix-build -A relayImage` |
| `deploy/kubernetes/base` | kustomize base for the relay; `kgateway/`: the base with kgateway in front of its HTTP side; `playit/`: reached through playit.gg tunnels (the agent as a sidecar, PROXY v2); `edge/`: a component putting each replica on its own edge node, UDP by hostPort (no UDP load balancer); `kgateway-edge/`: both | `task k8s:check` |
| `deploy/systemd` | `tandem-relay.service`, the relay on a plain server (`docs/relay.md`) | — |
| `scripts/` | redscript, installed to `red4ext/plugins/tandem/scripts/tandem` (named to RED4ext by the DLL, `release.md`). Each natives file mirrors one of `plugin/src/`: `Natives.reds` `natives.cpp`, `StoryNatives.reds` `story_natives.cpp`, `CombatNatives.reds` `combat_natives.cpp`, `SyncNatives.reds` `sync_natives.cpp`, `ElsewhereNatives.reds` `elsewhere_natives.cpp`, `RegionNatives.reds` `region_natives.cpp`, `StreetNatives.reds` `street_natives.cpp`, `PresenceNatives.reds` `presence_natives.cpp`, `ActivityNatives.reds` `activity_natives.cpp`, `ProgressNatives.reds` `progress_natives.cpp`, `TradeNatives.reds` `trade_natives.cpp`, `CommsNatives.reds` `comms_natives.cpp`, `ModsNatives.reds` `mods_natives.cpp`, `WheelsNatives.reds` `wheels_natives.cpp`, `PilotNatives.reds` `pilot_natives.cpp`, `StreamingNatives.reds` `streaming_natives.cpp`, `ObjectsNatives.reds` `objects_natives.cpp`, `DegradedNatives.reds` `degraded_natives.cpp`, `CampaignNatives.reds` `campaign_natives.cpp`, `BossNatives.reds` `boss_natives.cpp`, `RemoteViewNatives.reds` `remote_view_natives.cpp`, `OpticsNatives.reds` `optics_natives.cpp`, `GazeNatives.reds` `gaze_natives.cpp`, `NpcNatives.reds` `npc_natives.cpp`, `ReviveNatives.reds` `revive_natives.cpp`, `CoopNatives.reds` `coop_natives.cpp`, `DeviceNatives.reds` `device_natives.cpp`, `RecordNatives.reds` `record_natives.cpp`, `HostWorldNatives.reds` `hostworld_natives.cpp`, `SummonsNatives.reds` `summons_natives.cpp`, `LobbyNatives.reds` `lobby_natives.cpp` | `task scripts:check`, `task natives:check` |
| `tweaks/` | TweakXL records, installed to `r6/tweaks/tandem` (the puppet records, their attitude groups, the player marker, the ping marker, the prompts' choices, the AI's player test that takes a puppet) | — |
| `dist/` | files installed next to the DLL (`tandem.ini`, shipped as `tandem.default.ini`; `exceptions.txt`, what of the story is told by name: `architecture/story-coop.md`, "The exception rule"); the players' guide is `docs/INSTALL.md` and `docs/INSTALL.fr.md`, shipped beside them | `task package` |
| `deps/` | the mods tandem ships (RED4ext, Codeware, TweakXL, redscript): their official release zips pinned (`npins/`); their sources (ArchiveXL's too), our patches, our CMake builds of the xmake ones (`architecture/deps.md`) | `task deps:fetch`, `task deps:build` |
| `cmake/` | `clang-cl-msvc.cmake`: the Windows cross toolchain | — |
| `docs/` | this core; `architecture/`: one file per subsystem; `relay.md` (operating a relay), `playtest.md` (the first two-machine session); `research/`: engine facts with sources, design research, `data/` (RTTI and skeleton dumps) | `task docs:check` |
| `tools/` | `game.sh` (drive the game), `scenario.sh` + `scenarios/` (in-game tests), `build.sh`, `build-slot.sh` and `remote.sh` (build here or on the game machine, in build slots), `instance.sh` (more games on the game machine: `architecture/two-instances.md`), `check-natives.py`, `check-strings.py`, `scripts-duplicates.py` and `scripts-uninitialized.py` (run by `scripts:check`), `scripts-logic.py` (decision logic in core: `task logic:check`), `scripts-test.sh` (our scripts run in redscript-vm: `task scripts:test`), `mods-check.py` (other mods' script hooks against ours: `task mods:check DIR=…`), `scripts-check.sh`, `docs-check.py`, `docs-tables.py`, `package.py` (`task package`), `deps.sh` (the shipped mods: `architecture/deps.md`), `re/` (read-only reverse engineering, see its README), `archive/` (the game's archives read in place, read only: scenes, workspots, anim sets; `architecture/fpp-poses.md`, "The audit tool"), `pilot/` (the test pilot that plays our V: `architecture/autopilot.md`) | — |
| `vendor/` | git submodules: RED4ext.SDK, RedLib, ENet, zpp_bits, doctest | — |
| `.github/workflows/` | CI on GitHub, on every push and pull request: `ci.yaml` (Go vet, race tests and builds of `relay/` and `tools/pilot/`; `k8s:check`; `core build (Linux)` with GCC 16, then the `core tests` in two jobs on its binaries, on simulated time (on `rc-*` and by hand on the machine's clock too); `plugin (Windows, clang-cl)`, the DLL, `tandem-report.exe` and their `.pdb` as the run's artifact; docs links, natives, strings; gofumpt, golines; a job already proven on the same inputs ends at once), `fuzz.yaml` (simulated games: `sim.md`), `nix-build.yaml` (the Nix relay and image), `image.yaml` (pushes `zot.rpcu.io/public/tandem-relay`, tagged with the commit's first 8 hex). Not in CI: `scripts:check` (needs the game's scripts) and in-game tests | GitHub Actions |
| `LICENSE`, `NOTICE` | tandem's licence (MIT) and the third-party code and credits | `task package` ships both |

The build is Linux-only: the plugin is cross-compiled with clang-cl and
lld-link against the MSVC CRT and Windows SDK that `xwin` downloads. No
Visual Studio, no Windows machine. `direnv allow` loads devenv
(`devenv.nix`): CMake, Ninja, clang-cl/lld-link (unwrapped LLVM 20, through
`TANDEM_*` variables), xwin, Go, go-task, kustomize, kubeconform. nixbook's
shared hooks (treefmt with clang-format, nixfmt, prettier, gofumpt, shfmt;
shellcheck) come from `npins` → `nixbook/devenvModules/devenv.nix`. The
Windows sysroot (MSVC CRT + Windows SDK 10.0.22621) lives in `$TANDEM_XWIN`
(default `~/.cache/tandem/xwin`); `task sysroot` fetches it. SDK 10.0.26100
does not work with xwin. ccache sits in front of every compile, one cache
per machine for all worktrees (`architecture/testing.md`, "The compiler
cache").

## Session and transport

More (handshake, liveness, slots, reaching each other): `architecture/session.md`.

**Topology: a star.** One host, up to three guests. Guests talk only to the
host; the host relays what one guest sends to the others. The host is a
player's game, not a server: there is no dedicated game server.

**Transport: ENet over UDP** (`core/src/session.cpp`), three channels:

| Channel | Delivery                | Carries                                                     |
| ------- | ----------------------- | ----------------------------------------------------------- |
| State   | unreliable, newest wins | high-rate snapshots: player and NPC transforms, body poses  |
| Event   | reliable, ordered       | everything that changes state: looks, hits, deaths, facts…  |
| Bulk    | reliable, ordered       | large one-offs (join snapshot) so they never hold up events |

**Protocol** (`core/include/tandem/protocol.hpp`): every message is one
alternative of a `std::variant`, serialized with zpp_bits (its variant
form, written out in `protocol.cpp`: the index in one byte, then the
message). The variant index is the message id, so **messages are only ever appended**, and changing an
existing message bumps `kProtocolVersion`; a mismatched guest is refused with
a reason. Decoding is strict: trailing or missing bytes reject the packet.

**Time**: one clock, the host's; every state carries host-clock
microseconds, and absolute times are integers, never floats
(`architecture/smoothing.md`). Shared state stays the same in every game
through digests, resyncs, idempotent application and epochs
(`architecture/consistency.md`).

## Authority: who decides what

The owner simulates; everyone else displays.

<!-- prettier-ignore -->
| State | Owner | Others |
| --- | --- | --- |
| a V: transform, stance, aim, animation | that player's game | puppet, interpolated |
| a V: appearance, equipment, cyberware | that player's game | applied on the puppet when it changes |
| a V: health, death, downed | that player's game | shown; revives are requests to the owner |
| a V: level, XP, perks, inventory, money | that player's game (save) | not shared: each player keeps their own level |
| a shop: a vendor's stock, prices, sold items (vendors, ripperdocs, vending machines) | each player's game (save) | the vendor NPC is the world's; beside a partner's vendor, our own game's vendor of the same placed NPC opens; one killed in the session is hidden everywhere (`architecture/progression.md`) |
| a vehicle someone drives | the driver's game | puppet vehicle, passengers mounted |
| a car's custom paint (CrystalCoat, TwinTone) | the car's owner's game | every copy of that car painted as said, late joiners too (`architecture/vehicles.md`, Paint) |
| a player's garage (owned cars, unlocks) | that player's game (save) | a partner may drive one by its owner's word (`lend`); the garage stays the owner's; its summoned car is shown as its car copy from its arrival (`architecture/garage.md`) |
| a vehicle a V rides that its game moves (cab, quest car, AV) | that player's game | copy, riders and NPCs seated; host's scene: a seat or a ride along |
| an NCART train (scripted transit) | each rider's own game | never shared: puppet in a train of ours, else hidden |
| a world vehicle: traffic, parked, police, a wreck, a chase car | the game that runs it: the owner of its area (`Endpoint::AreaOwner`) that announced it, until it is handed over as an NPC is (its riders with it) | proxy, or their own instance of a placed vehicle; the first player to get in has it (`architecture/traffic.md`) |
| NPCs: AI, position, health, death | the game that runs it (spawned it, or took it over; quest NPCs: host) | **proxy with its AI off** in the linked games, driven by its owner (`architecture/regions.md`) |
| the session's dead: placed NPCs killed or knocked out (the ledger) | recorded by the NPC's owner, kept by the host for the session | every game keeps its own copy out of its world (hidden, never killed: no save changes), with a body where a recent one fell (`architecture/regions.md` §14) |
| spawns: crowds, encounters | each game around its own V | held back only where a higher-ranked linked player's region covers it |
| quests: facts, journal, phases, scenes | host | followed, never run on their own |
| a minor conversation (a vendor, a fixer's chat, a passer-by: the classifier's minor scenes) | the game that plays it | listened in by the linked games within 40 m: lines voiced and subtitled there, its NPCs posed as its owner's scene plays them, nothing of it in their story; romance and listed scenes private (`architecture/scene-replay.md` §14) |
| an NCPD activity (hustle, reported crime, gang watch, outpost, stash): its scene, done | the world of the group's leader: the host's while grouped, a player's own apart | a grouped guest's own activities wait, its map shows the host's done state for the session only, a finish seen with the host credited once (`architecture/story.md`, "Open-world activities") |
| the story's gameplay restrictions (no weapons, no sprint… during the host's scene) | host (its V's, reported) | worn on its own V by a guest in the host's story moment, taken off when it leaves it (`architecture/story.md`) |
| the host's scripted moment (a scene, a quest ride, a set piece, another world) | host (read from its V, reported) | a guest in it plays it from its own V; it watches through the host's camera, its own V parked and unseen, only while it cannot take part (a cutscene, another world, the host's V beyond its reach, the quest's camera), back at once after (`architecture/story.md`, "Spectating") |
| time of day, weather | host | applied |
| a V's police heat: score, wanted level, stars | that player's game | told; the owner of the area sends police after that V alone (`architecture/police.md`) |
| the clock: time skips (wheel, bed) | host's clock, asked of every other player | each agrees or not; applied in every game; the host's story only says so (`architecture/activities.md`) |
| a V busy: workspot, menu, minigame, photo mode | that player's game | puppet held where it sits, same workspot; a guest's photo mode stands only its own game still, the host's stands the world still for everyone, with a notice (`architecture/activities.md`) |
| a contest: a fist fight, a street race, a shooting competition | the player who starts it (read from its V: the fight's restriction, the racing system) | watch; a hit on a fist fight's opponent counts only from a V in a fist fight itself (`architecture/activities.md`, "Contests"); a street race: join on its grid as a racer in their own game, its order and rewards the starter's game's ("Races") |
| a V's home: its interactions (shower, bed, coffee…), decorations, buffs | that player's game (its save's apartment quest) | busy, its look as rendered; a bed's hours asked as a time skip; buffs never sent (`architecture/activities.md`) |
| a V's time abilities (Sandevistan, the scanner…) | that player's game | shown on the puppet; their slow motion is a time bubble: the NPCs and the other Vs within 150 m slowed, never a whole world (`architecture/time.md`) |
| a V's status effects that show (burning, shock, camo, a heal…) | that player's game | their look and sound played on the puppet, never their gameplay (`architecture/presence.md`) |
| an NPC's speed in a time bubble | the NPC's owner | proxies animated at the same speed |
| NPC shots at a V | the V's game | host's NPC decides to fire; `architecture/time.md` |
| NPC melee at a V: whether it is blocked, parried, dodged | the V's game, at its proxy's swing | host's NPC decides to attack and recoils; `architecture/combat-coverage.md` |
| a thrown object (grenade, knife, launcher round, smart round) | the thrower's game | a copy from the puppet that hurts nobody, ended where the real one ended |
| the session's rules (friendly fire, enemy scaling) | host (`tandem.ini`) | followed |
| an NPC's scaling for the players near it (health, poise, armour) | the NPC's owner, by the host's rule | proxies carry the same modifiers (`NpcScale`; `architecture/npcs.md`) |
| a boss's scripted state: its phase effects, invulnerable windows, weak spots | the boss's game (pinned: the host for the story's) | every proxy wears the same effects and weak spots, its own copy of the boss's component reacting to them; the game's own boss bar on every HUD near the fight (`BossState`; `architecture/bosses.md`) |
| an NPC's attitude to each V (hostile, neutral, friendly) | the NPC's owner (its AI: provoked, a gang's, police, calmed) | every proxy takes the same towards every V, both ways, when the owner's word changes (`NpcAttitude`; `architecture/npcs.md`, "Attitudes") |
| loot: containers, loose items; corpses and what they drop | host; the NPC's owner | one list, every copy holds it; the first taker has it (`LootList`, `LootTaken`; `architecture/loot.md`) |
| items a V drops on purpose | host | lie in every game; the first pickup keeps it |
| a V's pings, tags, link consent, waypoint | that player's game | shown; tags only to players linked with it (`architecture/comms.md`) |
| quest and important items, rewards | every player's own V | whoever gets one, every V gets it; a guest gives the host's quest props (tag `Quest`, keycards) back when it leaves, and keeps iconics and rewards |
| devices: doors, lifts, cameras, turrets, barrels, the alarm | host | own copy first, then the host's word; `architecture/devices.md` |
| a placed physics prop something moved (a bin, a crate, a chair): its motion and its rest | the game that runs the area round it (`AreaOwner`), one at a time while it moves; its rest kept by the host for the session | their own instance held to its word, put at its rest; a V's touch on another game's prop is a push to it (`architecture/props.md`); debris with no shared name (car parts, limbs) each game's own |
| quest prefabs: the interiors and props the host's quests streamed in | host (its quests' prefab handler) | loaded in a grouped guest's world while the host has them, put back apart and on leave (`architecture/story.md`, "Quest prefabs") |
| the host's world on a guest: the areas, gates and story NPCs its story's progress sets (world-visible facts, the story's community entries) | host | set on every guest for the session, grouped or apart, its own open world rebuilding it; never saved: every way out loads the guest's own save, its V's gains given back (`architecture/story.md`, "The host's world") |
| a V's remote view: a camera's takeover, a turret's, a car driven remotely | that player's game (its V stays where it stands) | its body standing, its party entry says it; a held camera or turret turns on every copy, one player's hands at a time; a shared car it drives is handed to its game and pinned there; its time bubble and its links where it looks from (`architecture/remote-views.md`) |
| a V's eyes seen through by a linked partner (a partner's optics) | the watched player's game: its view; the watcher's game: the look, its scans and quickhacks | its view streams to the linked players looking alone (`OpticsView`), never from a private scene; a quickhack cast through it goes to the NPC's owner, paid by the watcher's deck (`architecture/remote-views.md`, "Through a partner's optics") |
| a turret's aim and shots | host (its turret); a shot at a V is decided by that V's game | their copy never fires on its own: it draws the host's turret's shots, and fires for real at its own V on the host's word; each game's copy senses its own V and says so |
| a guest's use of the host's objects while grouped (a quest switch, an objective item, a quest container, a terminal) | host's game: judged from its own data, done by its V on its own copy, first come first served | asks; its own copy does it at once for feel (not what would cast its V); a choice that casts the doer is host-only, greyed "NAME must do this"; apart, or on its own things: its own, as solo (`architecture/story.md`, "Quest interactions") |
| what a guest did in co-op (the ledger) | the guest's game (save) | never shared: quests taken part in, rewards paid once, vehicles earned |

Enemy level (the mean of the players' levels, at most `level_gap` above the lowest) and enemy scaling (tougher
for each extra player near, its damage never): `architecture/npcs.md`.

Vehicle combat follows the same rule, the game that simulates a vehicle owns it, its damage included (a car its driver left is still that driver's; a gunner seat is given by the vehicle's owner): [`architecture/vehicle-combat.md`](architecture/vehicle-combat.md).

**Combat** follows from the table. A shot is decided by the shooter's game,
on what that player sees, so aiming feels local. A guest hitting an NPC sends
a hit event to the NPC's owner (through the host); the owner applies it to
the real NPC and the result (health, death, stagger) comes back to everyone.
An NPC firing at a player's puppet on its owner's game sends that player a
damage event, applied to its own V. Kills are final in every game because
only the owner's NPC is real.

**Region limits: players anywhere on the map, one world.** Each player
must be free to play on their own anywhere in Night City: one at a gig in
Watson while the other drives the Badlands, or both together. It stays one
coherent world: the same time and weather, the same quest state, the
same dead stay dead, and what one player changes somewhere (a gang wiped
out, a car destroyed, a shop looted, police heat) is what the other finds
there later. Each sees the other on the map and minimap.

A game only simulates what is streamed in around its own V, so the host
cannot run NPCs a kilometre away from it. Hence **authority by
proximity**: the world around each V is run by that V's game (its NPCs,
fights, traffic, police), under the host's rules for what is shared. When
players come together, one game (the host's, or the nearest player's)
owns the region's NPCs and the others show proxies, as now. When they
move apart, ownership hands over cleanly (an NPC in a fight keeps its
health, its target and its status effects). What outlives a region (deaths,
loot taken, destroyed objects, quest facts, heat) goes to the host's record
of the world (the host's save), so it is still true when anyone comes back.

Nobody is tethered: a player who fast travels offers the others to join
(accepted or not, each stays free), and anyone can regroup with another
player at any time (`architecture/travel.md`). **Per-player regions**
(`architecture/regions.md`; research: `research/coop-regions.md`; built and
tested without the game, not yet run in it): each game runs the NPCs
around its own V, players closer than 150 m are linked (190 m to unlink)
and show each other's NPCs as proxies, an NPC is handed over with its state
when its owner walks away from it with another player near, and the NPCs
of a player who vanishes go to the players near them. Apart, a guest's city
is alive; before regions its crowd was off and the host's NPCs were shared
only around the host.

## Identity: naming the same thing in every game

Two games must agree on which NPC, car or object a message is about.

- **Placed entities** (from world sectors, communities, quest prefabs) have
  the same static `EntityID` hash in every game: that hash is their name.
- **Spawned entities** (crowds, traffic, encounter waves, quest spawns) get
  a `NetId` from the game that announces them when they appear (its
  player id minus one in the top 8 bits: `regions::MakeNpcId`). The other
  games do not spawn these themselves: they create a proxy from the
  owner's announcement. Matching by
  "nearest NPC of the same record" is never used: it mismatches waves.
- **Players**: `PlayerId` from the session (host is 1).

## Inside the plugin

Two threads. Each frame tick the game thread samples the local V into an
outbox and applies the snapshots of an inbox; redscript natives (UI, events)
run on its side. The net thread (`NetThread`) runs `Endpoint::Update()`:
the ENet socket, decoding, the interpolation buffers.

- The **net thread** owns the `Endpoint` and never touches the engine.
- The **game thread** never touches the socket. The two exchange plain
  structs through lock-free or mutex-guarded queues, drained once per frame.
- **Engine callbacks may run on job threads** (hit, mount, vehicle events
  reached from redscript): they only enqueue; state changes happen on the
  game thread's frame tick. This race was a main crash source in NCO.
- Redscript is for what scripts do best: UI, player-facing events, reading
  the player state machine. A single broken `.reds` file disables every
  script in the mod: scripts are checked before shipping.

Each subsystem as built: its topic file.

## Talking to the engine safely

In order of preference:

1. **By name**: RTTI classes, properties and script functions
   (`CRTTISystem`, `ExecuteFunction` — with an out slot when the function
   returns something, or it silently does nothing), Codeware's APIs.
2. **By address-library hash**, through `engine::Find`
   (`plugin/src/engine/access.hpp`), never `RED4ext::UniversalRelocFunc` or
   `UniversalRelocBase::Resolve`: those end the process on a hash the game's
   library lacks, ours answers null and turns the one feature off. Hashes
   survived the 2.31 → 2.5 patch; all the ones earlier projects used are in
   the 2.50 list.
3. **Raw offsets and vtable slots**: only behind a **layout fingerprint**
   checked once at startup (the class size and property offsets from RTTI;
   a vtable slot against the function it holds, named by its hash). On a
   mismatch the feature turns itself off and logs why; it never guesses.
   Every hand-measured layout records the game version it was measured on.

Each such piece of access is a named feature, checked at the first frame
and listed in one log line, `engine: N features on, M off: …`
(`tools/game.sh engine`): the features, their checks and what each turns
off are in [`architecture/engine-access.md`](architecture/engine-access.md).
A feature that is off is never only a log line: it is registered with what
the game runs without, told to every player, and a core one means no
session ([`architecture/degradations.md`](architecture/degradations.md), the
rule for every fallback, the scripts' too).

Before relying on any engine fact from `docs/research/`, check its tag:
`[2.5-verified]` can be used, `[2.31-only]` and `[unverified]` need checking
in game, `[broken-on-2.5]` must not be used.

## Roadmap

Each milestone ends with something visible in game. Milestones 0 to 8
shipped in 0.2.0, 9 is that release, 10 and 11 shipped in 0.3.0; 0.5.0
(protocol 57, patch 2.51) is prepared, not published (`release.md`); each feature's last in-game result is its row in
[`architecture/coverage.md`](architecture/coverage.md), what is left in
each subsystem its topic file's open problems.

<!-- prettier-ignore -->
| # | Milestone | Done when |
| --- | --- | --- |
| 0 | Toolchain | DLL built on Linux loads in the game and logs; mock player; relay image ✓ |
| 1 | A second V | a puppet follows the other player smoothly (✓ 2026-11-17: engine controller, 0.01 m, walk animation, NPC rig) |
| 2 | Player presence | appearance, equipment, locomotion and aim animations, weapons drawn (pose, look, clothes, held weapon, shot effects ✓ 2026-11-18; the rest ✓ 0.2.0) |
| 3 | Vehicles | drive together, ride as a passenger (copy, seated driver, get out, leave: ✓ 2026-11-18; passengers, rides, quest vehicles, NCART ✓ 0.2.0) |
| 4 | Shared world basics | time, weather follow the host; police heat per player; traffic shared by the owner of its area; fast travel together, no tether (time, weather ✓ 2026-11-18; regroup, traffic, police heat ✓ 0.2.0) |
| 5 | One set of enemies | NPC proxies with AI off on guests; hits, damage, deaths, loot (proxies follow the host's NPCs, hits and deaths ✓ 2026-11-18; loot, an owner per NPC (`regions.md`) ✓ 0.2.0) |
| 6 | Story | quest facts and journal follow the host; dialogue choices; scenes for guests (freeze, saves, journal, calls, texts, lines, hubs, rewards, choices, scenes ✓ 0.2.0; open: `story.md`) |
| 7 | Anywhere | relay fallback in the plugin, invites (join codes), co-op in the main menu: host or pick whom to join (relay and codes ✓ 2026-11-18, loopback; the public relay `relay.rpcu.io` up in open mode; main and pause menu, runtime start/stop, campaigns ✓ 0.2.0) |
| 8 | Co-op features | revive, pings and shared markers, and what we add as we play (down, revive, respawn, shared game over, pings, the link with shared tags and Ping reveals, waypoints ✓ 0.2.0) |
| 9 | First release | a zip two friends install and play from (✓ 0.2.0, 2026-12-07: patch 2.50, protocol 45; 0.2.1 the same day, trade on by default; `release.md`) |
| 10 | Patch 2.51 | tandem plays on 2.51 (exe 3.0.88.65183, out 2026-12-08) (✓ 0.3.0, 2026-12-11: engine access ported offline, reviewed against the exe and live memory; RED4ext.SDK's address table ported (25 hashes, `plugin/sdk-patches`), Codeware ported by us; regression sweeps on 2.51: 241 of 254 on 2026-12-14, 238 of 250 on 2026-12-16, `coverage.md`) |
| 11 | One install | the release zip installs tandem and the mods it needs in one extraction: RED4ext, Codeware, TweakXL and redscript (✓ 0.3.0: the zip ships them, built here from pinned sources with our patches; the 2.51 sweeps ran on the shipped RED4ext, Codeware 1.22.0, TweakXL 1.13.0; since 2026-12-20 their authors' official 2.51 releases, pinned: RED4ext 1.32.3, Codeware 1.22.3, TweakXL 1.13.1, `deps.md`) |
| 12 | Update resistance | a game patch costs a check, not a port: the exact version gate relaxed behind startup self-checks (a newer game runs as the `game version` state, `release.md`), offsets derived at startup where the engine's code reads them (`npc rarity`; `engine-access.md`, "Derived offsets"), a tool that diffs two patches (`task patch:diff`, "A new patch") (built 2026-12-19, offline; not run on a real newer patch) |

Alongside every milestone from 2 on: the simulated second game (record,
replay, scripted players, network shaping) covers what that milestone
syncs, so it can be tested without a second PC.

## Topic files

In `docs/architecture/`. Each holds the subsystem as built ("Inside the
plugin") and its open problems.

- `session.md`: handshake, liveness, slots and returning players, reaching each other (direct, relay fallback), solo is vanilla (nothing acts without a session), `tandem.ini` keys. For connection and session code.
- `smoothing.md`: the host clock, interpolation delay, extrapolation, teleports, movement flags and puppet placement, rates. For anything that draws a remote V, NPC or vehicle.
- `netcode.md`: bandwidth (traffic counters, the 256 kbit/s budget and its table, compact wire forms, relevance and still rates, coalescing), smoothness metrics on shaped links, lag-compensated reach, frame-cost profiling (`cmd perf`), log levels, large reliable messages and outages. For anything that sends at a rate, draws remote motion, or logs.
- `consistency.md`: digests, resync, idempotent application, epochs, the audit of every synced state with its guard, unplanned disconnects. For any new or changed state message.
- `players.md`: body poses, weapons, dual wielding, looks, player markers; open: linking up, every way a V moves, cyberware and perks.
- `vehicles.md`: driven vehicles, seats, the radio, a car's custom paint; open: getting in and out, combat in vehicles.
- `transit.md`: rides a game runs (cabs, AVs, quest vehicles), the NCART metro.
- `traffic.md`: traffic, parked cars and wrecks shared by the owner of their area (untested in game): the budget, collisions, a car a player takes, occupants, explosions; who owns an area (`AreaOwner`); several owners (a guest's street), hand-overs when players meet and part.
- `police.md`: police heat per player (untested in game): how a crime finds its V, a wanted V in an area another game owns, what a follower no longer spawns.
- `vehicle-combat.md`: vehicle damage and destruction, shooting from vehicles and mounted weapons, a guest on another player's gun (the owner's real guns fire for it), passenger combat in a partner's car copy, collisions (players' cars, rams on NPCs), NPC vehicle chases, bikes, bailing out and being thrown out.
- `world.md`: time of day and weather; open: the guest acting on the world, NCPD chases, saves.
- `time.md`: the pause menu, slowed time (time bubbles, the scanner's bubble); what the partner lives with when a V scans (decided: as built, plus a cue); open: every time dilation, other timeline and menu, NPC shots simulated by the target's game.
- `npcs.md`: enemy level, enemy scaling (the count of players near, the multipliers, the host's rule), NPC proxies, NPC animation, attitudes towards a remote V; open: suppressing a guest's own simulation.
- `regions.md`: per-player regions: links and their hysteresis, who owns an NPC, hand-over without a pop, what travels where, crowd density in the overlap, late joiners and vanishing owners, grouped or apart and holding a region for gigs, the area owner (traffic), twins, the death ledger. For anything about an NPC's owner.
- `combat.md`: hits, outcomes, game rules for every hit, quickhacks.
- `combat-coverage.md`: every way of fighting (weapon classes, melee, block and parry, throwables, grenades, launchers, cyberware, quickhacks, environment, finishers) by attacker and target, with its state and evidence; thrown objects' copies, friendly fire, NPC melee at a guest, companions.
- `stealth.md`: takedowns, finishers, carried bodies, "the player" reactions, per-player detection.
- `loot.md`: one loot for every player, dropped items, quest items.
- `props.md`: physics props: which ones are shared (placed props something moved, near a V; debris with no shared name is not) and why, the area owner's motion and rest, a push asked of the owner, the session's record of rests, budget, consistency.
- `devices.md`: doors, lifts, cameras, turrets, the alarm, access points, computers, barrels, media and other devices: the host's word, a guest's own copy first, revisions, digest, a guest's world put back after; glass and breakable scenery (a break told and replayed), a turret's fire (the host's turret's aim and shots drawn on every copy).
- `revive.md`: down, revive, respawn, shared game over.
- `story.md`: quest freeze, journal, calls, texts, dialogue, scenes, the story's restrictions on a guest in the host's moment, rewards; open: scenes for guests, story decisions, quests together.
- `story-coop.md`: the story played together as a design: the experience moment by moment (who does, sees and decides what, by which of the game's own UI), its principles, the general mechanisms with their engine cost, the rule (nothing of the story hardcoded), the inventory of what is today and the exception rule, the maintenance budget at a game patch, the user's decisions (2026-12-13), the staged plan. For any change to how a guest lives the host's story.
- `bosses.md`: every boss and mini-boss fight of the base game and Phantom Liberty (records, components, weak spots, phases and what drives them, scripted attacks, the boss bar), the co-op design for each part (one boss, the same phase on both games, either V its target, one bar, weak spots, cutscenes, arenas, downs, loot, a latecomer), what is built, the scenarios and known limits.
- `scripted-moments.md`: the audit of the host's scripted moments (`story.md`, "Spectating"): each base-game and Phantom Liberty moment, played from the guest's own V or watched through the host's camera and why, the gaps and the in-game checklist.
- `guest-locks.md`: every lock on a guest's V (weapons, movement, phone, scenes), its reason, what lifts it, the net under them.
- `story-audit.md`: every quest on paper: the story rules evaluated on every quest phase and scene from the game's data (`task story:audit`, its baseline), the moments counted by kind, the findings ranked, what the data cannot tell, the in-game checklist.
- `story-audit-quests.md`: the audit's generated per-quest map (do not edit): each quest's moments by kind, its flagged instances, and every restriction the quests put on V with what the rule makes of it.
- `scene-replay.md`: a guest watches the host's scenes: the stage, the cast, lines and actor poses (`scene_replay`, on by default); any game's minor conversations listened in by the players near (§14).
- `fpp-poses.md`: V's poses with no third-person animation (a wheelchair, a ripperdoc's chair), told from the game's own data at run time: a puppet plays a pose authored for its rig, idles in a conversation (the guest free, the host's eyes on a hint: reason g), is hidden in a first-person-only workspot, watched by a guest in its moment (reason f); V's face; the audit tool (`tools/archive/`).
- `progression.md`: levels (enemies scaled to the mean of the players' levels), XP rules, economy (vendors, crafting, stash, garage, apartments), a guest's saves (the leave steps, crashes, what is never saved), decisions.
- `garage.md`: owned vehicles: each player's garage, driving a partner's car, vehicles earned together (credited, or kept with `vehicle_rewards = keep`), purchases, PL deliveries, decisions.
- `trade.md`: trade between two players: the prompt and the table, what may be traded, the host's two-phase arbitration, the protocol, what is not verified.
- `prompts.md` (`scripts/tandem/Prompts.reds`): the prompts on another player (Trade, Revive) and on a partner's vendor as the game's own interactions (the body's interaction component, the `GenericTalk` layer, the choice event), the drawn prompt each body falls back to, `native_prompts`, the lines and the order to check it in.
- `quest-carryover.md`: what a guest brings home (stage A1 built: the ledger in the save, rewards through it, quest props given back on leave): the three tiers, the ledger in the guest's save, edge cases (host ahead or behind, quest props, duplicates), stages and decisions.
- `presence.md` (`scripts/tandem/Presence.reds`, `PartyHud.reds`, `HitReactions.reds`, `StatusVisuals.reds`, `Tracers.reds`): the partner seen and heard: a puppet's sounds, hit reactions on puppets and proxies, drawn bullets with their tracers and ricochets, a tech weapon's charge, its V's status effects on it (`StatusVisuals`), the party HUD (linked partners) and nameplates (`nameplates = near|always|off`), names (the pseudo prompt, unique names: `core/include/tandem/names.hpp`), small details (flashlight, look-at, stances, holstering); the audit, what needs eyes and ears in game.
- `elsewhere.md`: cyberspace, braindances, replacers: a V outside the city.
- `remote-views.md` (`scripts/tandem/RemoteView.reds`, `Optics.reds`): a V's camera on something it controls (a security camera, a turret, a car driven remotely) or a linked partner's eyes: what each game shows, time bubbles and links where it looks from, a shared car handed to its driver, the watch camera, what is refused and registered.
- `activities.md`: the rule table for activities outside combat and quests (time skips asked of everyone, workspots on puppets, minigames and screens, shops, mirror and wardrobe looks, photo mode, contests, clubs and joytoys), V's homes (the audit of every apartment interaction: shower, bed and two beds at once, coffee, stash, the cat…), its decisions and what is built.
- `coop-menu.md`: the co-op menu, its Settings page (saved to `tandem.ini`), invites and join codes in game.
- `strings.md`: every player-facing text (the inventory), the keyed table in English and French (`Text.reds`, Codeware's localization; ArchiveXL weighed), notices, input hints through the game's own bindings, the lint (`task strings:check`).
- `travel.md`: fast travel together, regroup; region authority: `regions.md`.
- `comms.md`: pings (the tag key outside the scanner), the link and what it shares (scanner tags, Ping reveals; `link = auto|ask|off`), waypoints, the danger callout; why no emotes, and no text chat (not wanted, the user's decision); the consistency of each.
- `relay.md`: the relay's sessions, join codes, abuse limits, replicas (sharding, redirects, the entrance, drain, restarts), the packet path, wire format, deployment, the game side (a relay that goes silent is held through).
- `engine-access.md`: the checked address lookup (`engine::Find`), every feature that goes by a hash, an offset or a vtable slot with its startup check and what it turns off, the `engine:` startup line. For any new hook or call by hash.
- `degradations.md`: no silent fallback: the registry of what a game runs without (states, fallbacks, core or degraded, chosen), every id and who registers it, what the player and the other players are shown (`proto::Degraded`), core off means no session, how a scenario declares an expected one. For any new fallback or lesser path.
- `parity.md`: the same world on both screens and every feature the game's own way: the audit of what two players both see (synced or not, by whom, what diverges), the audit of each feature's stand-ins against other co-op games and the engine's own way, both ranked; the checker (`cmd parity`, `tools/world-compare.py`).
- `testing.md`: test levels, scenarios, every `tandem-peer` mode and flag.
- `script-bench.md`: where the script tests are kinder than the game (each way, its source, what answers it), the living world they can run in, what a tick of a busy street costs, counted.
- `coverage.md`: every feature (each subsystem's, combat-coverage.md's and parity.md's rows) with the scenarios that guard it, their kind, their last in-game result and the regression set (`task sweep -- regression`); `task coverage:check`.
- `recordings.md`: NPC record and replay, gameplay recordings (`.tplay`), recorded host sessions (`.tsession`), the recorder (`recorder = on`: play recorded as it happens, solo or in a session), the planned simulated second game.
- `observer.md`: the observer (`observer = on`): each play session's story trail, automatic captures of the last 30 s of the detailed log on a trigger (degraded, respawn, one-sided copy, drift, long frame, stall, error), summaries, `tools/game.sh fetch-observer` and `tools/observer-report.py`.
- `two-instances.md`: two real games on the game machine (tried 2026-11-19: they play a session over loopback; a guest froze once, starts under load trip the engine's watchdog): results and measurements, findings, the setup (`tools/instance.sh`: a game folder and a prefix per instance, outside Steam, sandboxed off the player's files), the first-try checklist; the plugin's `TANDEM_CONFIG`, `TANDEM_CMD`, `TANDEM_PORT`, `TANDEM_LOG` (`core/include/tandem/instance.hpp`).
- `deps.md`: the mods tandem ships: the official releases pinned (`tools/deps.sh fetch`), which patches of ours each still needs, redscript 0.5 and 1.0; their sources built here: pins and patches (`tools/deps.sh` edit, save, bump, build), RED4ext's CMake offline, the xmake builds translated to CMake, the staged layout, what differs from the official builds. For any change to a shipped mod.
- `release.md`: packaging (`task package`, the release and symbols zips), the startup check (game version, dependencies, Phantom Liberty, required on every game), what a join compares (protocol and Phantom Liberty refuse; build, files and mod lists warn), bug reports (`tandem-report`), what the game has not run yet. For release, compatibility and report code.
- `mod-compat.md`: other mods: what each adds (local, items, vehicles, characters, looks, gameplay), the comparison at a join (`ModList`: hashes and categories, names on request), the one resolver for records another game names (a vanilla stand-in by the sender's hint, or nothing, always told), what is not covered, `tools/mods-check.py` and the kinds of mods that conflict, a sample install's mods tested against. For any record that crosses games.
- `autopilot.md`: the test pilot that plays our real V without a human (recordings, scenarios): script-level actions, a virtual pad, the plugin's state stream, routines with checks, its safety, two-instance runs, the first-run checklist.
- `sim.md`: the simulated second game: the referee on every peer's wire, the host world, story director, simulated V and personas, `tandem-peer sim`, `sim-fuzz`, coverage.

Beside them, for people rather than code: [`INSTALL.md`](INSTALL.md) and [`INSTALL.fr.md`](INSTALL.fr.md) (the players' guide, English and French, shipped in the zip), [`relay.md`](relay.md) (operating a relay: tokens, systemd, firewall, the image), [`playtest.md`](playtest.md) (the first two-machine session, a checklist).

## Research

In `docs/research/`. Engine facts, each with a source and a tag:
[`engine-knowledge.md`](research/engine-knowledge.md) is the index (sources,
tags, top traps, section number to file) of `engine/<topic>.md`.

Research for the open problems, gathered from the 2.50 game's scripts and
live RTTI (facts with line references, a proposed co-op rule per case, and
the in-game tests still owed; none of it tested in a session yet):

<!-- prettier-ignore -->
| File | Covers |
| --- | --- |
| `pose-streaming.md` | the remote V's body: pose read/write points, retargeting, measured stream sizes |
| `coop-player-vehicles.md` | player state fields, weapons and shots, death/downed, mounting, vehicles, HUD |
| `coop-npcs-combat.md` | NPC proxies, hit/damage/death pipeline, identity, loot, takedowns, quickhacks |
| `coop-scenes.md` | scene tiers, cutscenes, dialogue choices, braindance, Johnny, restrictions |
| `coop-time.md` | every time dilation, pause and time skip, and the game clock |
| `coop-quests-world.md` | facts, journal, persistent state, weather, police, crowds, saves, rewards |
| `coop-quests-design.md` | the story design (milestone 6): what the two files above left open, in steps |
| `coop-perks.md` | every perk tree, relic, cyberware ability and quickhack, by co-op risk |
| `coop-regions.md` | players apart: per-player regions, NPC hand-over, world ledger, staged plan |
| `campaign-fork.md`, `nco-commits.md` | facts from the campaign fork and from NCO's commit bodies (cited by the engine files) |
| `third-person-overhaul.md` | what the Complete Third-person Overhaul mod teaches about drawing a V |
