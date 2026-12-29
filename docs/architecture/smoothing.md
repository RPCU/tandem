# Time and smoothing

- **One clock: the host's.** Guests estimate the offset from pings, keeping
  the lowest round trip (`Endpoint::HostNowUs`). Every state carries
  host-clock microseconds.
- **Absolute times are integers.** A float can't hold an epoch timestamp
  (one earlier project froze every remote player that way); only
  differences become float.
- **Remote things are drawn slightly in the past**, interpolated between
  the two samples around that time: 65 ms behind at 30 Hz, widened per
  player by measured jitter and transit, capped at 400 ms (measured on 2.5
  by NCO, see the research file), and moved there at a bounded pace (the
  drawn timeline never skips back). Short gaps are extrapolated (250 ms for
  players, falling when the V is in the air; an NPC along the velocity of
  its last two states), then held; the correction when states come back
  fades out over ~0.1 s. Cars follow a cubic through their states and
  velocities; past the newest state they go on for a usual gap, then ease
  down, and their copy takes any correction at under 1 g
  (`vehicles.md`, `VehicleTrack`). Numbers and tests: `netcode.md`.
- **Over a home connection** a partner's car is drawn as its own drive
  (`tests/vehicle_drive_test.cpp`, the whole of `Runtime::VehicleOf`'s way,
  4 to 20 m/s weaving, 60 fps, three seeds of 2 minutes each, 2026-12-26):

  <!-- prettier-ignore -->
  | Link (one way; held at times, as Wi-Fi does) | copy's acceleration off the car's, rms / worst (m/s²) | off its place, most | behind, mean |
  | --- | --- | --- | --- |
  | cable: 12 ms and a 1.5 ms tail, 0.1 % lost | 0.63 to 0.67 / 8.3 | 11 cm | 72 ms |
  | Wi-Fi: 20 ms and 4 ms, 0.5 %, held 40 to 90 ms every 2 to 6 s | 0.67 to 0.72 / 10.0 | 14 cm | 86 ms |
  | busy Wi-Fi: 30 ms and 10 ms, 1 %, held 60 to 160 ms every 1 to 4 s | 0.80 to 0.85 / 8.7 | 15 cm | 122 ms |

  400 ms behind, where nothing comes late, the same drive reads 0.39 (the
  rounding of the wire and of floats): a longer delay would take 0.25 to
  0.45 m/s² off for some 300 ms more of lag, so the delay stays. The car's
  pace told of a lost state put back (as a V's is, `Track::Push`'s
  `recovered`) changed nothing (0.64 to 0.86): its driver's body's delay, the
  floor, has it already.

- **Teleports are put, not flown.** Two states further apart than 20 m and
  faster than 150 m/s (a fast travel, a quest teleport, a regroup), or 20 m
  more than their velocities carry the body over the time between them (a
  respawn or a fast travel after a silence: 200 m after 5 s was drawn as a
  40 m/s glide with a sprint's animation), are not
  interpolated: the body stays until the moment of the jump and is then
  drawn there, and a velocity that fast (the sender's own jump over one
  sample) is not extrapolated (`sync::Track`, tested).
- **The clock offset follows the best ping.** Until 2026-11-18 the
  best-RTT filter started from `UINT64_MAX`, its slow forgetting wrapped it
  to 199 µs, and no pong over a real link ever counted: a guest's host
  clock stayed the `Welcome`'s, off by the one-way latency. Found by the
  shaped-link test (60 ms off at 40 ms each way; now within 7 ms).
- **The first ping's answer is not the best for being the first.** A
  `Welcome` is off by its way here, at most our `Hello`'s round trip `T`; an
  answer counts when its round trip is under `2 T` (250 ms at least). One a
  cut link held for 5.3 s set a guest's clock 2.5 s back, and its V stood
  still for all for 1.2 s (`sim-fuzz --mix`, seed 30781, 2026-12-24).
- **A `Welcome` long under way does not tell the clock.** One that came
  more than 0.5 s after our `Hello` (resent on a lossy link) is kept, and so
  is everything after it, until a ping answered within 0.5 s has told the
  host's time (asked at once, then every 0.5 s as always; after 1 s the best answer so far, after
  3 s with none the `Welcome`, registered as `host clock` until a ping is
  answered): only then are we in the session, so nothing
  is stamped or drawn on a wrong clock and nothing jumps after. A quicker
  `Welcome` is taken at once, as ever. Until 0.5.0 (every release before it)
  the guest's clock was behind by the `Welcome`'s whole way until the first
  pong: 3.2 s for 2 s at 15 % loss (`sim-fuzz --players 4`, seed 7019, on
  the machine's clock).
- **A game stamps only with its session's clock**
  (`core/include/tandem/host_clock.hpp`). The plugin's copy of the offset
  (`Runtime::FollowClock`, each net pass, before the game's queues are
  taken) is unknown until the endpoint's session clock is (a host: from its
  start; a guest: from its `Welcome`) and forgotten when a session ends or a
  try fails. A "now" stamp made while it is unknown is 0
  (`Runtime::StampUs`), stamped by the endpoint as it sends (a
  `VehicleDamage`'s `explodedUs` stays 0: a wreck, not a fresh explosion);
  a moment kept or measured back (a song's start, a race's times) is on the
  game's own clock and put on the session's by the net thread
  (`Runtime::HostOf`). The endpoint stamps again a game's "now" stamp
  (NpcStates, TrafficStates, VehicleState, NpcShotAt, QuestInteract, ListenLine) that is
  more than 1 s before its session's clock began or ahead of it
  (`clock::Stale`, `Endpoint::Restamped`). Until 2026-12-22 the copy was
  0 before the net pass after the `Welcome` and never reset: what the game
  queued in that pass left on its own clock (hostworld-crash: TrafficStates
  7854 s behind the host's; each of those cars' tracks took it as a 2-hour
  transit, its delay pushed to the 400 ms cap for some 20 s), and a radio
  song's start carried an earlier host's clock into the next session
  (`tests/host_clock_test.cpp`).
- **A frame's moment** (`Runtime::FrameUs`; 2026-12-23, not yet run in
  game): our clock as read when the engine's frame begins
  (`Runtime::NoteEngineFrame`, RED4ext's Running update: after the game's
  own frame, between its `PreRenderUpdate` and the next one's `PreBuckets`,
  measured over 1091 frames; pauses and loading screens included), one
  value for every read of the frame. Read at the call, our clock was late
  by however long the frame had run (0 to 24 ms on a loaded game,
  riderec-61), while the bodies moved by the engine's step: at 14 m/s a
  car's copy changed speed by 1.5 to 3 m/s from frame to frame (ride passes
  on anya), each side's half of it (the driver's stamps, the passenger's
  moment drawn). The engine's step is no measure of real time: in slow
  motion `GetEngineTime` was dilated in one run and not in the other
  (riderec-62), and it is held to 66 ms in a hitch. A moment built from it
  and steered to the clock (first try, 56d28a0fc) fell 115 ms behind on a
  loaded driver and, in slow motion, 250 ms behind every 8 frames, then
  jumped: the copy moved 4.4 m in a frame. Our car is stamped with it
  (`SubmitLocalVehicle`; the endpoint keeps a game's stamp unless
  `clock::Stale`), and so are the street's and our NPCs' states; remote
  cars and the street are drawn for it (`VehicleOf`, `TrafficOf`,
  `TrafficLampsOf`). A partner on 0.4.0 still stamps on its net thread:
  half the cure, no worse. `tests/vehicle_test.cpp` drives cars at 5 to 30
  m/s, 20 to 120 fps, random frames, transit and loss: 0.4.0's drawing
  changes speed by at most 0.02 m/s from frame to frame at the frames'
  beginnings, 5 to 90 read at the call. What runs between our read and the
  engine's own timer (the other plugins' updates, the loop's) gives each
  moment a spread: 1 ms of it is 2.5 m/s rms at 120 fps with 0.4.0's
  drawing, 0.6 at 0.25 ms. The ride record's `frame_start_us` column,
  beside `world_step_ms`, measures it; #1071's copy moves by our world's
  step and takes a moment's error at 8 m/s² at most. After our own hitch
  the moment is the true time: 0.4.0's drawing puts the car where the
  driver's was (5.3 m in a frame after 587 ms at 9 m/s); #1071's copy
  moves by our world's step and closes the rest as a car can.
  People too (not yet run in game): our V's state and pose are stamped
  with the frame's moment as they are read (`SubmitLocal`,
  `SubmitLocalPose`; 0.4.0's net thread stamped them as it sent, 2 to 12 ms
  later), and puppets and NPC proxies are drawn for it (`ViewOf`, `PoseOf`,
  the movement controller's step). A walker's delay goes to its target by
  a share of the gap (`Track::kDelaySettleUs`, netcode.md): without it the
  delay's own changes left 5 % of the speed (rms) from frame to frame
  whatever the spread. `tests/interpolation_test.cpp` walks a V at 6 m/s
  and an NPC at 1.5, ours at 20 to 120 fps, the owner's at 30 and 60,
  frames 2 and 20 % uneven, each read's place in its frame spread evenly
  over 0.1, 0.25 or 1 ms: the drawn speed changes from frame to frame by
  at most 0.9, 2.3 and 9 % of the speed (rms; worst 3.2, 6.9 and 27 %),
  the most at 120 fps; 0.4.0's stamps and reads 17 to 79 % (rms). At a
  walk, 1 ms is 0.13 m/s rms at 120 fps; at a sprint, 0.5. Should the
  measured spread be 1 ms, moving a puppet by our world's step with the
  clock only placing its target (#1071's remedy for the car) would serve
  people too.
- **How a V moves** (`core/include/tandem/movement.hpp`,
  `scripts/tandem/Movement.reds`): beyond walking, a V's game packs its
  player state machine into `PlayerState::flags`, a field that was always
  sent as 0 (no wire change): `LocomotionDetailed` (bits 0–4), `Swimming`
  (5–6), in a moving elevator (7), in a workspot (8), felled (9), a scene's
  animation on it (10, protocol 55: `fpp-poses.md`), filled (15; NPC states and older senders leave it clear: placed as walking).
  The puppet's controller turns it into a placement (ground, air, climb,
  ladder, swim, platform, down) and asks `movement::Placer` each frame how
  far to move the body: everywhere but on the ground, exactly where the
  stream says; on landing the height left is eased back; a body left
  behind (≥ 0.75 m for 0.2 s off the ground, a ledge ≥ 0.6 m above for
  0.3 s, ≥ 2.5 m for 0.5 s, ≥ 8 m at once; one per second) is teleported
  by the game thread (`TandemNative.TakeSnap`, the teleportation
  facility). A held puppet (`HoldPuppet`: a grapple, a carrier, an NPC
  proxy's workspot) is its holder's: no placement and no teleport while
  held (a pending one is dropped), placement afresh once let go.
- Rates: players and vehicles 30 Hz, fewer when far from every other V or
  standing still; poses 30 Hz within 80 m, fewer beyond (`netcode.md`,
  Relevance); NPC proxies 30 Hz within 35 m of a V, 10 Hz beyond, only
  those that changed (`NpcMotion`), with their owner's velocity.
  The clock offset is slewed in (`Endpoint::kClockSlew`), not jumped.
