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
  players, falling when the V is in the air; 500 ms for vehicles; an NPC
  along the velocity of its last two states), then held; the correction
  when states come back fades out over ~0.1 s. Cars follow a cubic through
  their states and velocities. Numbers and tests: `netcode.md`.
- **Teleports are put, not flown.** Two states further apart than 20 m and
  faster than 150 m/s (a fast travel, a quest teleport, a regroup) are not
  interpolated: the body stays until the moment of the jump and is then
  drawn there, and a velocity that fast (the sender's own jump over one
  sample) is not extrapolated (`sync::Track`, tested).
- **The clock offset follows the best ping.** Until 2026-11-18 the
  best-RTT filter started from `UINT64_MAX`, its slow forgetting wrapped it
  to 199 µs, and no pong over a real link ever counted: a guest's host
  clock stayed the `Welcome`'s, off by the one-way latency. Found by the
  shaped-link test (60 ms off at 40 ms each way; now within 7 ms).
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
  (NpcStates, TrafficStates, NpcShotAt, QuestInteract, ListenLine) that is
  more than 1 s before its session's clock began or ahead of it
  (`clock::Stale`, `Endpoint::Restamped`). Until 2026-12-22 the copy was
  0 before the net pass after the `Welcome` and never reset: what the game
  queued in that pass left on its own clock (hostworld-crash: TrafficStates
  7854 s behind the host's; each of those cars' tracks took it as a 2-hour
  transit, its delay pushed to the 400 ms cap for some 20 s), and a radio
  song's start carried an earlier host's clock into the next session
  (`tests/host_clock_test.cpp`).
- **A frame's moment** (`clock::FrameMoment`, `Runtime::NoteFrame`;
  2026-12-23, not yet run in game). Read at the call, our clock is late
  by however long the frame had run (0 to 8 ms), while the bodies moved by
  the engine's step: at 14 m/s a car's copy changed speed by 1.5 to 3 m/s
  from frame to frame at steady 33.3 ms frames (ride passes on anya), a
  shake along the car, each side's half of it (the driver's stamps, the
  passenger's moment drawn). Our tick gives each frame's own step
  (`TandemSystem.RealFrameSeconds`, the engine's real time) as it begins
  (`TandemNative.NoteFrame`, once per engine frame); the frame's moment is
  the last one plus it, steered toward the clock read now by 2 % of the
  difference (`kSteer`), at most 1.5 % of the step (`kMostSteer`: a car's
  speed 1.5 % off while a true offset goes, 0.5 ms a frame at 30 fps, 40
  ms in about 6 s), the clock's at once past 250 ms (`kJumpUs`: a pause
  in which the engine's time stood, a game's first frame). Our car is
  stamped with it (`SubmitLocalVehicle`; the endpoint keeps a game's
  stamp unless `clock::Stale`), and so are the street's and our NPCs'
  states; remote cars and the street are drawn for it (`VehicleOf`,
  `TrafficOf`, `TrafficLampsOf`). A partner on 0.4.0 still stamps on its
  net thread: half the cure, no worse. `tests/vehicle_test.cpp` draws a
  car with clocks read 0 to 8 ms late on both sides: at most 0.19 m/s
  from frame to frame at the frame's moment, 8.5 (4 ms late) and 16.8 (8 ms) read at the call.
  People too (2026-12-23, not yet run in game): our V's state and pose
  are stamped with the frame's moment as they are read (`SubmitLocal`,
  `SubmitLocalPose`; 0.4.0's net thread stamped them as it sent, 2 to 12 ms
  later), and puppets and NPC proxies are drawn for it (`ViewOf`, `PoseOf`,
  the controller's step). The movement controller and the pose reads and
  writes run before our tick in their frame (Buckets, the tick in
  PostBuckets: research `re.md` §13.229), when only the last frame's
  moment is known: `clock::AheadMoment` guesses this one's, once a frame
  for every call (`Runtime::FrameUs`, under a lock of its own), from the
  last step (right on a frame cap's even frames) and from our clock read
  at the frame's first call less how far such reads run ahead (right while
  they keep their place in the frame), each graded at the tick and mixed
  by the other's mean square error (`kLearn`; a guess off by over 50 ms, a
  hitch, is not graded). The same guess serves cars read before our tick
  (the PreBuckets ride). A walker's delay goes to its target by a share of
  the gap (`Track::kDelaySettleUs`, netcode.md), and `RenderClock` slews a
  clock estimate's step at 2 % of the time passed (vehicles.md).
  `tests/interpolation_test.cpp` walks a V at 6 m/s and an NPC at 1.5,
  owner at 30 fps, ours at 60, clocks read 0 to 8 ms late: on even frames
  (2 %) the drawn speed changes from frame to frame by at most 0.84 m/s
  (rms 0.31) at 6 m/s, 0.21 (0.08) at 1.5, against 0.4.0's 10.4 (2.4) and
  2.6 (0.6); on frames 20 % uneven read 8 ms late neither guess is good,
  rms 1.85 against 2.25. The log says the mix every 1800 frames
  (`frame moment: before our tick`).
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
