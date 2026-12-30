# Recordings and the simulated second game

## tandem-peer: recordings

- **NPC record and replay** (first piece of the simulated second game):
  `join --record FILE` saves the host's `NpcSpawn`/`NpcStates`/`NpcGone`
  with their times; `host --replay FILE [--offset X,Y,Z]` sends them again
  at the recorded pace once a player joins. Record with the game as host,
  then let it join as a guest of the replay (`role = join`). Recordings
  carry the NPCs' animation states and shots too; `host --replay FILE
--anims SCRIPT` scripts them instead (the recording's own are then left
  out; a text file: time, NPC or `*`, the three states by name, optional
  weapon, target, shots, workspot; e.g. `tools/scenarios/npcs-anims.anims`).
  `tools/game.sh cmd npc seek [RANGE]` finds the nearest NPC sitting,
  leaning or smoking (in a workspot) within RANGE m of V and moves V within
  sharing range of it (scenario `npcs-anims-host`). A recording with no
  `NpcSpawn` (an empty street: rain or night) is not saved and the previous
  file stays, since its replay gives a guest no proxies (on 2026-11-18 that
  broke every guest scenario); a replay without spawns says so in its log.
  Recordings are not in git: a scenario's `--replay FILE` or
  `--play-session FILE` missing from the worktree is linked from the
  machine's shared copy, `~/.cache/tandem/recordings/NAME`
  (`tools/scenario.sh` `recordings_here`), else the scenario fails; a
  scenario's `play NAME` takes `NAME.tplay` from there too, and plays
  synthetic motion when neither has it.
  **A recording of another build**: a message that changed since decodes no
  more. The mock does not play such a file (`replay: FILE is of another build: N
of M NpcSpawn not readable; record it anew`, exit 3: any lost of a kind the
  replay needs, `play::NeededBy`, or a whole kind). `tandem-peer
recording-check FILE…` says it without playing, `tools/scenario.sh` asks it
  before a scenario's replay and fails there, and `tools/sweep.sh` asks for all
  its scenarios (`tools/recordings.py NAME…`) and first plays what records
  them anew (`tools/scenarios/recordings.txt`). It is made anew in this tree
  alone: the shared copy stays, for trees of its build, until copied over.
  The `npcs-host` scenario spawns its own gangers first
  (`tools/game.sh cmd npc spawn [N]`). Tested on Linux by
  `tests/peer_replay.sh` (part of `task test`).
- **Gameplay recordings** (`core/include/tandem/play.hpp`): so the second
  player in a scenario is real play, not a figure circling and floating
  with no idea of the ground. The game records its own V: `tools/game.sh
cmd record start NAME` … `record stop` (a session is needed: `role =
host` records alone). Everything the game asks its `Endpoint` to send
  about its own V (`Endpoint::SetTap`: states with the movement flags,
  the pose stream, look, held items, shots, seats and cars, its
  summoned car (`OwnCar`), radio,
  stealth, time abilities, life, revives, and its actions: strikes and
  effects on NPCs, quickhacks, takedown requests, area hits, noises) is
  written by the net thread, with its time, as real protocol messages, to
  `red4ext/plugins/tandem/recordings/NAME.tplay`; it begins with what the
  others already know (look, held items, seat, its car out). Off, it costs one empty
  check per call. `tools/game.sh fetch-play NAME` copies it to
  `recordings/play/NAME.tplay` (not in git: a few MB a minute).
  `tandem-peer --play` hands the same messages to its own endpoint's same
  calls at their recorded pace: the endpoint numbers and stamps them on
  this session's clock (absolute times in them move with the replay),
  our car stays ours (`Seat::owner`), a recorded other player becomes the
  game's V, and a recorded NPC becomes the live one nearest where its hit
  landed (else nearest the replayed V, within 30 m), kept for the rest;
  what has no counterpart is dropped and counted. Hits on NPCs exist only
  in a guest's recording (a host's V hits its own NPCs without a
  message): record fights with the game as a guest of `tandem-peer host
--replay recordings/npcs.rec`. Tested by `tests/play_test.cpp`
  (a stream recorded through one session, replayed through another, seen
  the same by a guest). In scenarios, `play NAME ARGS…` teleports our V
  beside where the recording starts and replays it, or runs the synthetic
  ARGS when the file is missing (`front`: `street`, `drive`: `drive`,
  `movement-course`: `movement`, `npcs-hit`: `fight`). The body pose
  recorder of `tools/re/record_pose.py` (`.tpose`, `--pose`) stays for
  pose codec work; a `.tplay` carries the pose stream itself.

  **A recording session** (5–10 min, by whoever plays; the game as host
  with `tandem.ini` `role = host`, `name = Nova`; `tools/game.sh cmd …`
  from this machine, or the co-op menu's console later):
  1. `teleport home`, then `record start street`: walk 30 s through the
     streets around, sprint 20 s, walk back; climb and go down a flight of
     stairs; crouch-walk a bit; `record stop`.
  2. `record start movement`: jump, double jump if V has the legs, vault
     a low wall, mantle a ledge (a dumpster, a container), drop from a
     2–3 m ledge, slide, dodge; a ladder if one is near; into water and a
     dive if near (the docks); `record stop`.
  3. `record start drive`: call a car, get in, drive a few blocks on the
     roads (turns, a stop at a light), park, get out, walk 10 s;
     `record stop`. Unattended, by the pilot: `task scenario --
record-drive` (a walk to the called car, AutoDrive, out by the door;
     fetched at its end).
  4. A fight as a guest: `tools/game.sh role join`, `tandem-peer host
--replay recordings/npcs.rec` here, then in game `record start fight`:
     draw a gun, shoot two or three of the gangers, a quickhack (Short
     Circuit, Blind), a takedown from behind, a melee hit; `record stop`.
  5. `tools/game.sh fetch-play street` (and `movement`, `drive`, `fight`).
     Without a player, the same can be driven with `tools/game.sh cmd`
     (`teleport`, `vehicle …`, `npc punch`, `takedown …`, `hack npc`) and
     `tools/game.sh key`/`hold` (AZERTY), less naturally.

- **Recorded host sessions** (`.tsession`, `play::Kind::Session`): the
  real game as a guest facing a real host's recording instead of a
  scripted mock host, in end-user conditions with one copy of the game.
  `tandem-peer join ADDRESS --mode watch --record-session FILE` is a guest
  that records every message the real host sends it, with its time (the
  endpoint's `SetReceivedTap`; welcome, roster, pings and the consistency
  checks are left out): the host's V and pose, look, held items, shots and
  car; its NPCs' spawns, states, animations, shots, health, deaths, holds
  and seats; hits and hacks on us; the world (time, weather), the story
  (journal, tracked quest, calls, lines, hubs, scene tiers, story effects,
  rewards), time abilities, stealth, awareness, fast travel and regroup
  offers, loot, life and revives, rides, epochs, devices (the host's word
  on each; replayed by whoever of this session did it). `watch` keeps the
  recording guest 30 m under the host's V (or `--offset`): out of sight, out
  of every NPC's reach, in nobody's way (the host shares the NPCs around
  its own V, wherever its guests are). No plugin change: exactly what a
  real host sends. `tandem-peer host --play-session FILE [--play-loop]`
  then is that host for the guest that joins: its V on its body, its NPCs,
  its story, at the recorded pace; the recorded guest's messages (a hit, a
  hack, detection bits, a reward) go to the real guest, other players'
  are dropped; the endpoint numbers and stamps everything on this
  session's clock (absolute times inside move with it), its epochs and
  digests are its own (the recorded epochs are bumped again); the NPC
  world goes through the replay's path (an NPC the guest killed stays
  dead), and what a guest asks (strikes, takedowns, hacks, revives) is
  answered as the mock host always did, with `--npc`, `--detect-at`,
  `--hit-you`, `--hold-npcs` … on top. Positions stay absolute:
  `play-info` gives the teleport beside the host's start. Tests:
  `tests/play_test.cpp` (a session recorded through one guest replays the
  same to another), `tests/peer_play.sh` (record, `play-info`, replay,
  record again). Files go to `recordings/session/` (not in git; about
  25 KB/s, 20 MB for 15 minutes, uncompressed like a `.tplay`). In
  scenarios, `host_world REPLAY ARGS…` hosts
  `recordings/session/${SESSION:-city}.tsession` when it exists (V first
  teleported beside it) and the NPC recording REPLAY otherwise:
  `npcs-guest`, `npcs-hurt-guest`, `npcs-shoot-guest`, `npcs-punch`,
  `hacks-guest`, `takedowns-guest`, `stealth-guest`, `desync-npcs`,
  `desync-rejoin`; `session-guest` replays a whole session and checks
  proxies come, the story is mirrored, at most 3 resyncs, no orphaned
  proxy, no stall beyond loading screens, and the cleanup at its end. The
  `story-*` scenarios keep their scripted stories (a session's story is
  `session-guest`'s).

  **A recorded host session** (about 15 minutes, by whoever plays; the game
  as host; the commands are run here):
  1. `tools/game.sh ensure host`, then `tools/game.sh test-reset` and
     `tools/game.sh cmd ride hide` (no marker or puppet of the recording
     guest on the player's screen).
  2. `build/linux/peer/tandem-peer join "$(getent ahostsv4 anya | awk 'NR==1{print $1}')":27450
--mode watch --name watcher --record-session recordings/session/city.tsession`
     here (it logs `recording the session to …`).
  3. Then play, in this order: walk 2 minutes through a crowded street
     (Kabuki, Jig-Jig Street); take a gig or side job with a fight: shoot,
     quickhack (Short Circuit, Blind), a melee hit, a takedown; the
     Sandevistan if V has one; call a car, drive a few blocks, get out;
     fast travel once (a loading screen is fine); answer a phone call;
     talk to an NPC with dialogue choices (pick one); walk a minute more.
  4. Ctrl-C the recording guest (`session saved: N messages, S s`), then
     `tools/game.sh cmd ride show`.
  5. `build/linux/peer/tandem-peer play-info recordings/session/city.tsession`
     says what it holds; `tools/scenario.sh session-guest` replays it.

- **The whole simulated second game** (built: `sim.md`, `tandem-peer sim`:
  a host world, a story, a simulated V whose moves are stitched from the
  `.tplay` recordings, personas, a referee) — the plan it grew from, so everything can be
  tested with one PC and one copy of the game. Built up as the protocol
  matures (each milestone adds what its messages need):
  - **record**: save everything a real game sends in a session (its V, and
    as host its world: NPCs, events, quest facts) to a file (NPCs: done;
    its V: done, gameplay recordings above);
  - **replay**: play a recording back as that game — as host, so the one
    real game is tested as a guest against a real host's world; or as a
    guest, so it is tested as host against a real player's V (NPCs: done;
    a V: done, `--play`);
  - **scripted players**: recordings edited or generated (walk a path, get
    in a car, shoot an NPC, join late, disconnect mid-fight) as repeatable
    regression scenarios, with checks on what the real game reports back;
  - **network shaping** in the peer (latency, jitter, loss, reordering):
    done (`testing.md`, "A bad network").

## Golden traces

A golden trace (`.ttrace`, `tandem/trace.hpp`) is one endpoint's whole
conversation in a session, with its time: each `Update()` (when it began,
when its `Poll()` returned, the net events it was handed, what it sent, the
events it reported; one with nothing of these is a small `Idle` entry, its
timers having run), each call of the game's that says something (the
record tap's messages, `Endpoint::Record`) or nothing of its own (`PinNpc`,
`BumpEpoch`, `SetLevelGap`…: an `Invoke`, its name and arguments; a
face's `SendRigPose`/`SendRigTracks` carry their bones and floats as bytes,
each float's bits little-endian, `Endpoint::TraceBones`/`TraceFloats`), the
leave. Taken by the endpoint's `Tracer` (null: off, one check per call); a
new public call that changes what the endpoint keeps or says traces itself
(`Record`, `m_tracer->Call` or `Invoke`, and its line in `trace::ApplyCall`
or `ApplyInvoke`), else its replay differs. Written as it happens, flushed
every second, at most 256 MB; about 25 KB/s an endpoint in a simulated pair.

- **Recording**: `tandem-peer … --trace FILE` (the mock player), `tandem-peer
sim|sim-fuzz --trace-dir DIR` (`sim.ttrace`; `seed-N/host.ttrace` and
  `guest.ttrace`, `guest-2.ttrace` for a rejoin), the plugin with
  `tandem.ini` `golden = on` (`recordings/golden/TIME-ROLE.ttrace` a
  session; testing.md, "Replay-proven").
- **The replay** (`trace::Replayer`): an offline endpoint of today's core
  (`Endpoint::Offline`: `net::Session::Offline`, no socket) on a clock of
  the recording's (`net::SetThreadClock`): each step at its recorded time,
  each clock reading the endpoint made in an Update handed back in order
  (the recorder keeps them, `net::SetThreadReadings`; watchers read
  `net::PeekNowUs`, so a referee takes none, nor the tracer's
  `UpdateBegin`; an Update that read the clock more or fewer times than
  recorded is counted, `Report::clockOff`, none in a replay through the
  core that recorded it), what the network handed the
  game injected, each call made again. What it sends is
  compared with what the game sent, step by step: the same encoding, but
  for clock readings within 2 ms (an 8-byte stamp near the replay's clock
  or the host's; a message's `timeUs`, a pose frame's low bits, a state's
  step back; a pose frame's hips a step, a few rotation bytes off, up to 4
  bones coded otherwise and their bytes a few more or fewer, libm's last
  bit differing between CPUs: traces recorded before the pose codec
  computed its `acos`, `atan2`, `sin` and `cos` in double, rounded once to
  float, 2026-12-06); and the events by name. A difference is a diff line (`12.345
s: update: sent X to player 2 where the recording has Y`). A call the
  game made inside another is the outer one's (the replay makes it again).
- **Checked** (`sim::ReplayGolden`, `sim/golden.hpp`; `tandem-peer
trace-replay FILE…`, exit 1 when not clean): every trace of a session
  replayed under the referee (shown the recorded sends the replay's stand
  for), and a host's with its first guest's in step, digest by digest
  (the guest stepped, the host brought to the round it heard), compared as
  the simulated pairs are (`sim::EndpointRecords`: PairCheck's endpoint records): a record
  differing 12 s on end, once the session had 12 s, is a `pair:` finding.
  `tandem-peer trace-info FILE…` says what each holds.
- **Digests compared** (`tandem-peer trace-digests HOST GUEST…`): each
  digest a guest heard whose NPC domain differs from its own, where the two
  part: the values each side hashed (`consistency::Trail`,
  `Endpoint::NpcDomainTrail`), from the host's replay at that digest and
  the guest's as it heard it. For a `digest.resync-loop`.
- **Scrubbed** (`tandem-peer trace-scrub OUT-DIR [--keep SECONDS] FILE…`,
  `trace::Scrub`): one session's traces together, players' names to
  `Player N` (a `V (2)` suffix kept), other mods' names to their hash, the
  note to its first word, cut after SECONDS at a step; the host's digests
  (they hash the names) computed again by its replay, where it sent them and
  where its guests heard them. Traces carry no address.
- **The suite** (`tests/trace_test.cpp`): the file, a simulated pair
  replayed clean through the core that recorded it (and the referee, the
  pair checks), a digest changed by hand seen as a diff, a scrubbed pair the
  same, and every session in `tests/data/traces/NAME/` replayed clean:
  `sim-seed-2` (chaos against chaos) and `sim-seed-12` (chaos host, partner
  guest), 7 s each, by `tandem-peer sim-fuzz --seeds 1 --first N --seconds 7`
  with `--trace-dir DIR`; recorded 2026-11-29, again 2026-12-06 for
  protocol 38 (`NpcLevel` grew: the old ones no longer decode), again
  2026-12-13 for protocol 47 (`World` and `WorldItem` grew), again
  2026-12-14 for protocol 49 (`NpcGone` grew), again 2026-12-14 for
  protocol 50 (`Welcome` grew), again 2026-12-15 (pass 5: a device a
  guest asks about recorded only when the host's differs), again
  2026-12-19 for protocol 54 (the players digest's car words), again
  2026-12-20 for protocol 55 (the train: `TrafficEntry`, `PropEntry` and
  others grew), again 2026-12-20 for protocol 56 (the second train:
  `Activity`, `Cue`, `Throw` and others grew), again 2026-12-21 (a
  resync says each shown vehicle's status, as announced too), again
  2026-12-24 for protocol 57 (`Rules`, `PlayerHit`'s enemy flag,
  `NpcHandoverState` grew, then `Appearance`), `sim-seed-2` again that day
  (the first ping's slow answer no longer moves the guest's clock), both a
  last time that day (`Hello.seat`, the one-shots' `timeUs`), and
  2026-12-26 (`Appearance` grew again, then `VehicleMotion`: `worldRate`),
  and 2026-12-27 (`Appearance.armColours`, then `NpcSpawn.variant`, then `World`: where its change of weather is). Real games'
  join them
  (`tools/golden.py collect NAME`, testing.md). A diff there is a change of
  what a recorded session does: intended, the trace is recorded again (in
  game for a real one); else a bug.
- **Not yet run in game** (2026-11-29): 12 simulated pairs of every
  persona pairing, 20 s at pace 4 each: 11 replayed clean, one a traffic
  hand-over an Update late (2 ms) at 16 s: the replay's `UpdateBegin` took
  a reading the recorder did not keep, so each Update's readings went one
  read late (a digest an Update late on CI now and then, 2026-12-06:
  fixed, and `clockOff` says so). A call's readings are kept too (`Clock` entries, right after the call and
  before its sends: counted from the last send they came back later than they
  were on a busy machine; handed out across a call
  inside it).
- **The real games' passes replayed** (2026-12-13, main 2820b186, protocol
  46; `tandem-peer trace-replay` on each folder of `~/.cache/tandem/golden`):
  363 passes of 2026-12-02 to 2026-12-06, recorded on protocols 33 (235),
  35 (23), 36 (3), 42 (4), 43 (7) and 44 (90): none on 45 or 46. 18 replay
  clean (join errors, exits, `npcs-shoot-guest`, `trade-peer`,
  `turret-guest`, `props-latecomer`, `strand-dogtown`, `openworld-dogtown`,
  `solo`…); 227 hold messages laid out as their protocol had them
  (undecodable now: recorded again in game, as above); 3 have a file that
  is no trace (`coop-arrive`, `coop-arrive-load`, `coop-host-id`). The 115
  others decode whole and differ only in the bytes of float streams, never
  in what is sent, to whom, or in an event: `PoseFrame` in 112 (with
  `ActorFrame` in 3, `ListenPose` in 2: the pose codec's libm, above),
  `NpcMotion` in 35 (which NPCs a frame carries) and `TrafficSpawn` in 34
  (a byte of its orientation), plus `release-protocol-guest`'s refusal
  text and `scene-ride-full` (a `PlayerMotion` the recording's still gate
  held back). No reliable message, receiver or event of those sessions
  changed. Scenarios with
  no pass at all: `apartment-bed`, `apartment-shower`, `apartment-tour`,
  `coop-new-guest`, `coop-new-host`, `find-dogtown`, `look-mirror`,
  `notices-line`, `npcs-weakspot`, `outcomes-defeat-credit`,
  `outcomes-defeat-credit-host`, `own-hustle-home`, `pair-clutter`,
  `pair-glass-far`, `pair-listen-guest`, `pair-listen-vendor`,
  `pilot-fight`, `pilot-street`, `stealth-scaling`,
  `trade-off`, `traffic-dents-guest`; and nothing recorded since
  2026-12-06 (protocols 45 and 46, patch 2.51).
- **The engine side** (what the engine answered our scripts, `.tbound`,
  re-run in the redscript VM) and the sweep's skip: testing.md,
  "Replay-proven".

## The recorder: play recorded as it happens

The recorder (`tandem.ini` `recorder = on`; `plugin/src/recording.*`,
`core/src/recorder.cpp`): what this game plays, recorded for later
replays and tests, solo or in a session, without changing anything.
Solo, `TandemSystem.RecordTick` runs a host's senders as if a guest were
there (our V sampled as in a session, its look, held items, seat, car,
shots, pose stream; the world's time and weather; the NPCs around V
with `TandemNpcs.Share`; V's death) and a writer thread of the
recorder's own takes Runtime's outboxes, as the net thread would; in a
session the net thread's Endpoint hands it everything it says
(`Endpoint::SetRecordTap`). Segments of 10 minutes
(`recorder_segment_minutes`) in `recordings/auto/`, named by local time,
in the recordings' format (`tandem/play.hpp` version 2): solo or as
host a `.tsession` (`Kind::Session`, host 1, no guest), as a guest a
`.tplay` of its own V. Flushed every second, so a crash leaves at most
one segment, readable up to its last whole entry and indexed at the next
start. `recordings/auto/index.jsonl`: one line per segment, with where
(first and last position, metres moved), what happened (tags combat,
driving, scene, call, fast travel, death, loot, quest, and counts) and
the cost (the scripts' recording work per frame, average and maximum;
the writing time). Over `recorder_max_mb` (2048) the oldest go. Any
file error turns it off for the run (logged once), nothing else; it
writes only in its folder and never touches saves. The co-op menu shows
its state and switches it until the game closes. `tools/game.sh
fetch-recordings [--since YYYYMMDD]` brings segments and the index
here; `tools/game.sh cmd recorder status|cut|on|off`; scenario
`recorder`. Not yet run in game.

**Solo, the rest** (`tandem.ini` `recorder_full = on`, off by default):
the story, time effects, travel, loot and devices recorded too, by their
own senders run as a host's (`RecordSolo.reds`; which ones run is core's
`record::SoloStreams`, and the solo writer keeps a message only of a
stream that runs, `record::SoloStreamOf`). The story (`Story.reds`
`RecordStory`; its system begun solo once the recorder records,
`TandemSystem.RecordTick`, as no session begins it): the journal whole at the start, then its changes, the
tracked quest, our scene tier and flags, our subtitles, choice hubs and
cursors, our calls (`SendsStory`; player 1 where our id goes). Time
(`Time.reds` `RecordTick`): our V's time abilities (`TimeEffect`), no
notice. Travel (`Travel.reds` `RecordTick`): our fast travel followed
from the vanilla wrap, its arrival's offer (`Regroup`, reason 0)
recorded. Loot (`Loot.reds`, its system begun solo while the recorder
is on): our drops (`WorldItem` with a token, no number: vanilla drops
them as solo does), a machine's drop for our V, each important item that
comes into our V's inventory (`SharedItem`). Devices (`Devices.reds`
`RecordTick`): the devices around our V looked at as a host's game does,
each change a `DeviceState` by player 1; no camera turned, no hack heard.
Reads only, nothing changes in game; the startup line says `recorder on
(full)`, and the solo commands `device`, `loot`, `travel` and `time`
work while it records. Not recorded solo: the scene replay (its stage's
casts and samples), restrictions, moments to watch, listen-in and the
open world's pins, which run for guests beside our V (their senders
manage the guests' side as they sample), a regroup after a quest's
teleport (offered to other players only), and the effectors' own time
reasons (their slow motion is recorded as an unexplained one's, ability
4). Scenario `recorder-full` (not run in game).

## Ride moments

Real rides replayed through today's drawing of a partner's car, on Linux
(`tests/ride_replay_test.cpp`; `tests/data/rides/*.ride`): the driver's
submissions with their stamps, which came and when, the passenger's frames
(their moment, the host clock then, the engine's own step, the driver's
body's delay), fed to `sync::RemoteCar`, the class the plugin draws with
(`Runtime::PushRemoteVehicle`, `VehicleOf`). Judged as the passenger's
world shows it, the camera aside: the speed never changes by over 1.5 m/s
from one frame to the next by the engine's step, but at a hit, and there by
no more than the car's own change; no put without a cause (first drawn, a
second not drawn, a second's silence); how far in the past, and how far off
the driver's own path.

- **The library** (rides: 2026-12-23, two games on one machine; 510 kB with
  the people below): `normal`,
  `stalls` (15 of the driver's game: 190, 330 and 630 ms), `slow-motion`,
  `wall`, `stop-and-go`, `get-in`; two joined of real pieces, never seen
  whole: `out-and-in`, `driven-elsewhere`. Of the ride of
  2026-12-24 (round-1, limits set before it, all met): `process-stopped` (the
  driver's whole game, net thread too, for 1 s), `pause-menu` (every game
  stopped 10 s at 23 m/s), `slow-over-20` (22 to 25 m/s in the passenger's
  slow motion at 0.2); replayed within 4 mm, 5 cm and 22 cm of what the game
  drew. Drawn as before 0.4.1, `normal`
  changes speed by 14 m/s in a frame and `stalls` by 312; as now, 0.27 and
  0.90.
- **As the game drew it**: a replay of a whole record of that evening is
  within 1 to 6 mm of what the game drew on straight roads (`normal`:
  4 mm), and its worst speed change within 0.1 m/s; 0.97 m off at most
  while a 630 ms stall is guessed through in a turn: those records have no
  orientation (`ride::HeadAlong` heads the car where it goes).
- **A new one**: `vehicle ride record SECONDS` on both games
  (`vehicles.md`, "The ride's frame"), then `tools/ride-case.py --driver
A.csv --passenger C.csv --list`, and with `--out NAME.ride --what TEXT
--cut FROM:TO`; `--drawn` keeps what the game drew, for the comparison
  above (the test says it; not for git). Times start at 0 and places at
  each cut's first submission: no date, address, name or place in town.
  Its test case names it.
- **To look at**: `TANDEM_RIDE_DUMP=DIR tandem-tests -tc="a real ride*"`
  writes each cut's frames to `DIR/NAME-CUT.csv`, one row a frame of the
  passenger's: the host clock and the moment drawn (us from the cut's
  start; their difference is the lag), the engine's step, the copy's place,
  turn and speed, the driver's own place at that moment, a put
  (`VehicleTrack::Put`, 0: none).

- **People and street cars** (`tests/walk_replay_test.cpp`,
  `tests/walk_judge.hpp`), through `sync::Track` and the street's
  `VehicleTrack`: `walk` and `street` (two games, 2026-12-24, with the
  guest's or the host's own frames), `fight-run` (an enemy running from
  place to place), `v-few-steps`, `put-7m` (a V put 7 m off), these three
  from December's wire traces, their frames made up. From a second after
  the first frame: never over 5 % faster than told, 0.1 m off its path at
  most, under 0.2 s in the past. No recorded V on foot for longer than a
  few steps yet.

### Mixed machines

`tests/ride_mix_test.cpp` replays the same rides on machines and links drawn
from a seed (`tests/ride_mix.hpp`): the driver's own submissions, but the
passenger's frames at 20 to 144 a second and up to 40 % uneven, 5 to 120 ms
of transit and up to 40 of jitter, none or up to 5 % of the states lost, each
frame's moment read up to 0.5 ms late, and in half of them the passenger's
own stalls of 100 to 600 ms. Judged as the recorded rides are
(`tests/ride_judge.hpp`). CI runs the same 40 seeds of each ride every time;
a failure prints its seed and what it drew: `TANDEM_RIDE_SEED=N` runs that
one alone, `TANDEM_RIDE_SEEDS=2000` more of them (a minute). And two made-up
faults on the recorded drives, 0.3 to 1.2 s at 2 to 8 m/s: the driver's game
frozen (`ride::Frozen`), its states lost while it drives on (`ride::Lost`).

## The run record

What each test game said, heard and drew, kept from every scenario run, so
that a question asked after it needs no new run (2026-12-23; not yet run in
game). On in a test game (`tandem.ini` `test = on`, what the test roles
write, unless `run_record = off`), never in a player's (`runs::Records`: a
`tandem.ini` that names neither key records nothing, host or guest). A
scenario that measures the game itself switches it off on both games
(`ensure host run_record=off`, `PARTNER_KEYS=run_record=off`:
`pair-crowd-crossings`, `record-drain`).

- **Two files a session**, `recordings/runs/TIME-ROLE`: the wire trace
  (`.ttrace`, "Golden traces": every message heard and sent with its time,
  every call of the game's) and the frames (`.tframes`,
  `core/include/tandem/run_frames.hpp`, `plugin/src/run_record.*`). The
  wire already holds who owns which NPC, hand-overs, seats, our V's and our
  car's own states with their stamps and orientations. The frames add the
  rest of what a `sync::Track` or `VehicleTrack` is given: each frame's
  moment on our clock and the host's, the engine's own step, the world's
  and its dilation (`F`); where a partner's car was drawn and its driver's
  body's delay (`C`); each puppet's place against where the stream has it,
  with its placement (ground, air, climb…: a landing), every frame for a
  player, every 200 ms for an NPC (`B`); and what else holds it, on a
  change (seat, ride, grapple or workspot: `P`).
- **Cost**: some 25 KB/s of wire (more with poses) and 5 to 10 of frames,
  written by the net and file threads; a session's frames stop at 64 MB, its
  wire at 256; the folder keeps 1 GB and 200 files, the oldest go.
  `golden = on` keeps the same files in `recordings/golden/` with the engine
  boundary's.
- **Kept here**: at each scenario's end, pass or fail, `tools/scenario.sh`
  adds what is new of them to `~/.cache/tandem/runs/sessions/GAME/`
  (`tools/game.sh fetch-runs`: rsync, only the bytes added since; a host's
  session goes on through many scenarios) and `tools/run-record.py note`
  writes `runs/NAME/pass|fail/run.txt`: the commit, the scenario's start and
  end on the game machine's clock, its sessions (both games' of a pair),
  the mock players' own traces. In the background once the verdict is said
  (`.cache/…/run-record.log`: its seconds, any trouble), so no copy changes
  a verdict. The sessions here keep 3 GB; under 15 GB
  free nothing is copied. `TANDEM_RUNS=0`: not
  copied. `tools/run-record.py list` says what there is. They hold players'
  names and mods: not for git as they are.
- **Stops**: `tools/run-stops.py FILE.tframes PLAYER` says of each time a
  partner's V stopped on foot how far past the place its stream and its body
  went: right for a V that goes straight from stop to stop (`movement-stops`).

### A run as a case

`tools/run-record.py case NAME` says what moved in each game of a scenario's
last pass (`NAME/fail`: its last failure), over the scenario's own seconds;
`tools/run-record.py case NAME car:1 tests/data/rides/X.ride --from 12 --to 30
--what TEXT` writes one of them as a ride moment. Kinds: `player`, `npc`,
`car` (a partner's), `street`. `tandem-peer run-case` does it
(`peer/sim/src/run_case.cpp`): the wire trace replayed through this build's
core, what its endpoint reports taken as the plugin hands it to its tracks,
with that game's own frames; a trace with no frame file (a mock player's, an
older one) gets even ones (`--fps`, 60). Read back by `tests/ride_replay.hpp`
(`Replay`, `ReplayBody`, `ReplayStreet`). The file holds no name, address,
date or place in town; its `--what` is yours. Tested on the simulated
sessions (`tests/run_case_test.cpp`), and used on the first runs recorded
in game (`walk`, `street`, above).
