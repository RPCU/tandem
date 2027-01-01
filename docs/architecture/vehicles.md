# Vehicles and radio

## Inside the plugin

- **Vehicles** (`scripts/tandem/Vehicles.reds`, `core/src/vehicle.cpp`):
  where a V sits travels as `Seat` (vehicle record, seat, whose car;
  reliable, cached for late joiners), the car a V drives as `VehicleState`
  (30 Hz). Other games spawn a copy of the driver's car, move it every
  frame to the interpolated state (drawn as far back as the car's own
  stream needs, its driver's body's delay its floor: below; on for a usual
  gap, then easing down), and mount the
  driver's and passengers' puppets in its seats with the mounting facility
  (no AI). A player riding in someone else's car sits in that game's copy;
  a puppet riding in ours sits in our real car. The puppet's movement
  controller keeps still while seated and is re-attached when the player
  gets out (how the copy is moved: "How a copy is moved" below). Copies
  are not deleted in a session (deleting one that
  had someone seated in it froze the game): a car someone got out of stays
  parked (engine-knowledge §13.101). The exceptions: a partner's old
  summoned car, once out of sight and free for 5 s (`garage.md` 1a,
  "Old"), and, once the session is over, every copy left parked, removed
  once settled and out of sight on the game thread's frame through the
  dispose gate (`traffic.md`, "Left over"; the freeze explained: §13.416). Puppets leave in steps over several frames (out of the seat, then
  the body). A V downed in a seat stays in it, is revived from beside the
  car, and an out V may respawn into a partner's free seat
  ([`revive.md`](revive.md)). A passenger stays a passenger when the
  driver steps out: the vehicle state machine's switch to a free driver's
  seat (`PassangerSwitchSeatsCondition`, vanilla's unasked 0.2 s after the
  seat frees) is refused in a session in a car a player's puppet drove
  (`TandemSeats.PassengerSlides`, `NoteDriver`); a quest's forced switch,
  an exit through the far door and the way in by the passenger's door to a
  free wheel (the game's Entering state, no puppet at the wheel since it
  began: `WayIn`, `HoldWheel`) stay (gunfight2-223349 2026-12-23: the
  partner slid to the host's wheel and the host found its seat taken;
  scenario `pair-driver-steps-out`).
- **How a copy is moved** (`TandemVehicleMoves.MoveBody`, `scripts/tandem/VehicleMoves.reds`;
  `TandemWheels.Move`, `Hold`, `plugin/src/engine/vehiclemove.cpp`; engine
  facts §13.141, §13.155). Every vehicle another game runs (a player's car copy, a lent or
  rolling car, a proxy of its traffic) goes through one function, every
  frame. Its rules (the path, the 8 m snap, stalls woken at 3 and given up
  at 15, a body at rest, why a teleport) are `tandem/moves.hpp`
  (`core/src/moves.cpp`, `tests/moves_test.cpp`), asked through
  `TandemMoveRules` (`wheels_natives.cpp`, `WheelsNatives.reds`); what a
  partner's puppet is due each tick (its seat tried and checked, its car's
  copy followed, its controller back on foot) is `tandem/puppet_rules.hpp`
  (`TandemPuppetRules`).
  **In game, two instances, 2026-11-22** (a guest riding in the
  host's car, the host on autodrive for 150 s, both Vs checked alive):

  <!-- prettier-ignore -->
  | | teleports (`vehicle_move = teleport`, the default then) | velocity move (`velocity`, then `kinematic_ride = on`) |
  | --- | --- | --- |
  | the ride | whole, the two together at the end (27 proxies on the guest) | one of two rides whole; in the other the guest's V slid to the copy's wheel after 2 min 12 s (the driver's puppet out of its seat here, cause not found), its game drove the copy and the host left it 1 km behind |
  | `body was gone` | 0 and 0 | 0 and 0 |
  | vehicles with a body on both games, mid-ride | 45 of 51, median 0.04 m apart | 39 of 54, median 13 m (the ride above); 13 of 18, median 0.007 m (the whole one) |
  | frames our seat's car was held for a spawn | 127 in 150 s | none |
  | error of a moved body | none (put where told) | 0.35 m (host), 2.9 to 3.8 m (guest, at speed) |
  | frames a second while driving, host / guest | 28 to 30 / 19 to 22 | 20 to 23 / 10 to 17 |
  | script tick, mean, host / guest | 2.7 / 3.2 ms | 5.9 / 6.2 ms at worst |

  **Again 2026-11-22 evening** (instances a and c, the host on AutoDrive
  150 s from the street by the test field, the guest riding; our own
  vehicles in another game's area removed, `traffic.md`; `street list` on
  both games at once and `tools/street-compare.py`):

  <!-- prettier-ignore -->
  | | teleports | kinematic body |
  | --- | --- | --- |
  | the ride, both Vs | whole, health 100 and 100 | whole, health 100 and 100, three rides (after the readiness guard below; the first try died on both games, and a proxy seated just after the guest got out killed it once: `npcs.md` §13.154) |
  | vehicles within 100 m of either V on both games | 12 of 12, 14 of 14, 6 of 6 | 12 of 12, 15 of 15, 1 of 1 |
  | shared ones with a body on both, apart (median) | 2.1 to 2.3 m | 0.004 to 0.04 m, 1.8 to 2.2 m in a third ride (lists 0.2 s apart: mostly the traffic's own 200 ms of delay) |
  | frames our seat's car was held for a spawn | 2637 | none |
  | error of a moved body | none | 0.000004 m |
  | script tick a second, host / guest | 19 to 30 / 24 to 30 | 20 to 30 / 23 to 30 |
  | script tick, mean, host / guest | 1.7 to 4.7 / 1.6 to 4.1 ms | 2.3 to 3.7 / 1.8 to 3.6 ms |

  Screenshot pairs: `kinematic-mid1-a.png` / `-c.png` and the teleport
  ones, scratch only. Wheels and sound not judged (no proxy close in the
  shots). Before any car existed on one game only (the riding guest's own
  traffic, 19 to 36 within 100 m) both paths had cars crash into copies on
  the guest: the guest's copy of the host's car burnt out and the guest's
  V lost health, the host's car intact.
  - **Readiness**: a body is held and moved by the engine only once its
    physics object has its `+0x60`, `+0x68` and `+0xD0` (the setter reads
    `+0x68` without a check: on a copy just spawned both games died,
    `0xC0000005` at `+0x53A742`); until then it is teleported, counted as
    not held yet in the report, and tried again the next frame. The
    engine's teleport goes through the same setter: a body whose physics
    are not ready is not teleported either (`TandemVehicles.Teleport`,
    `TandemWheels.PhysicsReady`; it waits where it spawned), and a body
    with a teleport of ours queued is deleted only once it has run
    (`TandemWheels.TeleportPending`); the vehicle teleport guard
    (`engine/guards.cpp`, `../research/engine/puppets.md` §13.198) is the
    net for anything else.

  **2026-11-23, three rides of 5 min with the kinematic body** (instances a
  and c with the player's mods, a on AutoDrive through Kabuki from the test
  field, c riding, out and back in at half time; the NPCs shared to 100 m,
  their drivers seated with the slide guard): every ride whole, both Vs at
  100, no seat lost (the riding V's origin within 0.1 mm of its seat, no
  wheel taken), NPCs within 100 m on both games 27 of 27 to 32 of 33,
  vehicles 13 of 13 to 21 of 22; the passenger's car: acceleration rms 3 to
  6 m/s², 0 to 2 frames over 200 m/s² in 10 000 (with teleports 565 m/s²
  and 78 % of frames over 200, the every-other-frame hold needed for
  spawns). **So the default is the kinematic body** (`vehicle_move =
kinematic`); teleports remain by `vehicle_move = teleport`, and are what
  a game without the setter or the layout falls back to (`vehicle move`
  degraded). With teleports, the rule that fixed the missing traffic
  stays: the car our own V is mounted to is not teleported two frames
  running while a body of ours waits to spawn (`RideTeleportAllowed`;
  `TandemEntities.Create` keeps the list), and a body whose owner says the
  same transform twice is left alone. Three paths, by `tandem.ini`
  `vehicle_move` (`kinematic_ride = on`, its older form, reads as
  `velocity`): `kinematic` (the default), `teleport`, `velocity`.
  - **The kinematic body** (`vehicle_move = kinematic`): what today's netcode does with a physics
    object another machine owns. The copy is not simulated here: it is
    put in the engine's own physics state for a vehicle driven
    kinematically (bit `0x100` of `vehicleBaseObject`'s physics state, set
    with the engine's setter, 2592348558, the way a quest's DriveToPoint
    sets it before moving a car every frame: §13.155), which makes its
    physics proxy kinematic, then moved every frame by the engine's move
    (2933986803). On a kinematic proxy that move puts the body exactly
    where told (the proxy's transform set outright, the rigid body's
    too), gives the rigid body the velocity of the motion (what
    `GetLinearVelocity`, the speed fields and the copy's presentation
    read: a teleported copy reads 0, §13.6) and is no teleport (our V in
    the seat is not teleported: spawns go on; no hold rule needed).
    Collisions: a kinematic body is not pushed by our world (static
    objects, our traffic, props) and neither gravity nor suspension act
    on it, so it ends where its owner says; dynamic things of ours (our
    car, our traffic in full physics, props, a V) meet it as a moving
    obstacle and are pushed by it; damage and hits on it stay its owner's
    (`vehicle-combat.md`). The velocity is the motion's, from the owner's
    interpolated transforms (`sync::VehicleTrack`: drawn with the driver's
    delay, a cubic through states and velocities, the orientation on a
    cubic through the states with their neighbours' slopes (Catmull-Rom by
    time, normalised; slerped over 0.3 s or 0.5 rad between states); past
    the newest state on at its speed for 1.5 usual gaps between states, its
    path turning as it turned, then easing down at 8 m/s² until it stands
    (never 500 ms on at full speed and held, as before 0.4.1). The copy
    follows that reference with its position and velocity continuous: what
    the states' velocities show (braking, turning, a wall's stop, taken at
    once from a guess past 30 m/s²; leaving a guess, the change counted from
    the guess's state, over every state heard since: late states arrive
    together) it does as shown, at the states' own pace; what that pace
    held back in a frame, from 0.5 m/s (`kOwedMs`; less goes to the
    correction), is owed and taken in the frames after at the pace the
    states showed it (`m_owedAccel`; dropped, a wall's stop with states on
    time went 3.5 m through the wall; paced by the frame's pair alone, it
    went 3.8 m in once that pair had passed; a car scraping on or rolling
    back is never braked past what its states show; a frozen driver's chord, which no state shows, is
    owed back as it ends: none taken; a pair no frame of ours fell into,
    stepped over whole, counts as shown too: a scan's end, 0.5 to 17 m/s
    within 34 ms, was taken for a correction on a passenger at 28 fps, its
    copy 6.75 m behind and 2.5 s in coming back (`pair-scan-bubble-driver`,
    2026-12-26; 16.9 m at most over simulated scans at 20 and 28 fps); a frame the engine moved 2 ms or
    more less than its real time owes nothing, its rest goes to the
    correction); the rest (leaving a
    guess, a hitch of the driver's game that froze its car while the clock
    ran, a hitch of ours: a frame moves the copy by the engine's own
    undilated step, `FrameInfo.details->deltaTime` in our PreBuckets
    update, `engine::EngineStep`: the world's step on a normal frame, with
    none of our clock read's spread; the real time in our slow motion, the
    driver's car not being slowed; held at the engine's 66 ms in a hitch
    (`../research/engine/time.md` §13.452); the clock, `FrameUs`, places
    the reference. The feature `engine time` is on from the first valid
    frame; a frame with no details, or a step not finite, below 0 or past
    `kResetS`, is skipped (said: the first, then every 600th); off when no
    frame of a running world was valid in its first 600, none in 300 in a
    row, or our update never ran in 600 engine frames. Off, or a frame
    skipped or not run: the render step, `kMaxFrameS` at most) at
    8 m/s² (4 rad/s²) at most over that step, never backwards while the car moves; 20 m or
    turned over (its up axis 1 rad off, or 2.4 rad round): put there (`VehicleTrack::kCorrectAccel`, `kSnapM`), with
    the states' own velocity, never the chord's. A jump of the car (from
    one state to the next faster than both their speeds by more than the
    cubic allows, over one capped engine step at least: a stamp and its
    world differ by up to one step, most around a driver's stall;
    `VehicleTrack::Jumped`: a quest's placing, a teleport; at 20 m/s, from
    2.24 m) is put there as the moment passes it, never eased: only a
    freeze is. A
    state later than the newest one's guess lasts (1.5 gaps on, then eased
    down to a stand, `GuessLastsS`: the driver stopped sending) and not
    where that guess holds the car (off by more than `kOwedMs` covers in a
    usual gap) starts a new stream, the copy put on it at rest (a car parked and driven again
    elsewhere: no slide, no lurch; before its first state's moment the copy
    is on its path into it); a car heard again where it stood (its driver's
    long frame at a wall), or within 2 s (`kHeardAgainS`) no farther than a
    car gets to meanwhile (`Reached`: at the states' speed, sped up at
    10 m/s²; its driver's game froze, or its states were lost while it
    braked, turned or drove on), upright as it was
    (`kTurnSnapRad`) and its driver still in it (`SeatChanged`, from the
    `Seat` on the wire), or later but less than 5 m off its guess
    (`kMaxBlendM`: a game frozen for seconds),
    goes on settling, never put.
    **Heard again on its own way** (`OnItsWay`, 2026-12-26: "a partner's car
    can jump up to about 30 m"): silent for up to 5 s (`kLineS`), driving
    before and after with the same heading, within 3 m of its line and 45 m
    of its guess (`kLineSideM`, `kLineM`), it is eased too, at 10 m/s more or
    less than its car: over the road that car drove, so through nothing. Its
    car turning off meanwhile, the copy 3 m to its side, it is put, from
    nearer. Else (a corner taken unheard, a stop, over 5 s) it is put as before:
    the way between is not known.
    It eases straight back: through a wall or a parked car between, as
    before 0.4.1 (a limit). Scenario `ride-lossy`.
    A state with a velocity of 1000 m/s or more is dropped (`Sane`). Each start over (a
    stamp not past the newest, a new stream), put (first drawn, a frame
    over `kResetS`, before the first state, a jump, past `kSnapM`), moment
    taken at once (`RenderClock::kSnapUs`) and refused early move logs one
    info line with its reason and size (`car of player N: …`,
    `ride early: …`; `VehicleTrack::Pushed`, `Trace::put`). A jump heard after its moment is put there as
    it comes (each state checked once, by sequence). **A freeze and a
    loss are told apart** with no message of their own: while the driver's
    script ticks stop for 0.3 s or more (`FrozenWatch::kAfterUs`) and its car was
    moving, its net thread says the car's last state again, its number and
    all, 20 times a second (`Endpoint::RepeatLocalVehicle`; a game that does
    not know drops a repeat), until 2 s after its last tick (`kForUs`): heard
    once is enough, however long the freeze, the rest are for links that lose
    some. Only of a car our V is in, said since it sat down there, and not
    once the loading screen shows: a driver that loads a save is seen braking
    and standing in its car until the loaded world says its seat. (Said for
    the whole of a load, the last came 13 s behind the clock:
    `session-load-busy`, 2026-12-24.) Heard so, the copy brakes at 18 m/s²
    (`kFrozenAccel`), waits for its car up to 80 m ahead of it
    (`kFrozenSnapM`) and gets going as hard once the states are back; nothing
    heard, the states are lost and the copy drives on for up to 1 s
    (`kLostCarryS`), then eases down at 8 m/s². A driver that leaves the car
    at speed is neither (`SeatChanged`): eased down at 8 m/s² from there.
    One that takes another car starts a new stream at once (`AnotherCar`:
    the car it left may still roll as the same one). A pause menu stops
    every game: a stop of our own world with nothing heard meanwhile is no
    time for the copy, on from where it was at its speed (`kStoodS`,
    `m_heldUs`), and after one that ended later than the driver's it is
    eased, under 5 m, not put.
    Over 528 freezes and losses of 0.3 to 3 s on recorded drives, those with
    a jump over 0.25 m: 0.4.0 253 (up to 60 m), untold 110 (38 m), told 34
    (32 m), every one a loss, 31 of them of 1.5 s or more at 10 m/s and over;
    hitches of up to 0.3 s ride as untold (0.3 m/s a frame at 30 fps). Scenario `ride-frozen`. Street cars (`TrafficOf`) are drawn as before 0.4.1
    (`SetAsBefore`): the follower is proven on player cars only. Before
    0.4.1 a fade started at 6 m/s (a 389 m/s² jolt) and a driver's 486 ms
    hitch ran the copy 6.4 m on and snapped it back (ride passes,
    2026-12-23); traffic 200 ms behind, `netcode.md`). A driver's state is stamped when the game read
    the car (`Runtime::SubmitLocalVehicle`), not at the net thread's pass;
    one view per player per engine frame (`Runtime::VehicleOf`, keyed on
    `EngineFrame`: the ride's early move and the position's and
    orientation's natives read the same).
    `tests/vehicle_drive_test.cpp` replays a drive (30 and 60 fps uneven
    frames, hitches of either game as the engine has them (a long frame
    whose world moves 33 ms), late states, bursts, 10–60 ms of delay with
    jitter, the compact wire form) and measures the copy's own
    accelerations against the car's physics both ways: no frame more than
    1.6 g off on a weaving drive, under 1 g through the ride pass's hitch
    (486 ms, its world 31 ms; and the passenger's 377 ms), a wall's stop
    kept. A held car in the crowd's traffic state (bit `0x1`: a
    crowd car of ours handed to another game) leaves it, by the same
    setter, at its hold and at any move that finds it back: the lane drive
    would place it on its lane every frame (§13.239,
    `moves::LeavesTraffic`); it is never put back (its lane spot is stale).
    The hold is asked again at every move (`moves::MayHold`): the engine
    may clear it and put the car back in traffic (a crowd car re-adopted
    after its hand-over); `moves::HoldLost` says it once per body
    (`lost its kinematic hold (physics state N, …): held again`), the move
    report counts them, the stall line gives the raw `physics state`.
    A body comes out of that state (its physics its own)
    once nothing moved it for half a second of world time (a car taken,
    handed over, lent back, a session over: `TandemVehicleMoves.TickHeld`, in
    and out of a session), at
    once when a proxy becomes our car (`TandemDriveOn`, `ReleaseBody`),
    and before a copy or proxy blows up, never held again (`Unhold`: the
    game's explosion on a simulated car; PhysX faulted after one on a held
    proxy, research §13.233). Teleports remain for a first placement and a jump over 8 m. Without
    the setter or the layout (the setter's read of `+0x260` checked at
    startup): teleports, `vehicle move` degraded. Scenario
    `ride-kinematic`; `vehicle probe [RECORD] [teleport|kinematic|velocity|still]`
    and `vehicle probe ride` compare the paths on one game.
  - **The velocity move** (`vehicle_move = velocity`): the body is
    given the transform its owner says and the linear and angular velocity
    that take it there in the frame's world time (clamped to 5..200 ms).
    It is the engine's own call for a vehicle driven kinematically (five
    callers in the exe), not a teleport: our V in the car is not teleported
    with it, so the population system keeps spawning (a teleport of our V's
    mount every frame stopped every spawn: no traffic, no pedestrians from
    the seat), and the body has a real velocity (what the game reads for
    the wheels, the engine's sound and a hit on a V; whether each follows
    is to see and hear). All classes (cars, bikes, AVs: one function of
    `vehicleBaseObject`); no class is known to need the teleport, a body
    that does not follow falls back by itself (below).
  - **A teleport** only for a discontinuity: the first placement of a body
    (a spawn, a reused proxy), a body more than 8 m from where its owner
    says (`TandemVehicleMoves.SnapDistance`: a resync after a loading screen or
    a pause, its owner's own jump; at 60 m/s a frame is 2 m), and a body
    that does not follow the move. Never per frame, and on the car our own
    V is mounted to only every other frame while a body of ours waits to
    spawn (`RideTeleportAllowed`; `TandemEntities.Create` keeps the list).
  - **Error against the owner** cannot accumulate: the target is the
    owner's interpolated transform itself, fed whole every frame (not a
    velocity integrated here), so a frame's error is at most what that
    frame left. `MoveBody` measures it (the body against where the last
    move sent it) and the report gives the largest of the last 10 to 20 s.
  - **Our world's obstacles** do not stop or deflect a copy: each call
    writes the body's transform, whatever it touched the frame before. It
    ends where its owner says. What it pushes on the way (our own traffic,
    props, a V on foot) is pushed by a body that now has its speed: the
    game's own hit on a V (a knockdown, thrown aside), where a teleported
    body had none and carried a V on its hood. Decided so: the owner's car
    is the truth, our V is hit as by any car and never moved with it. To
    check in game.
  - **At rest**: the same transform twice: sent there once more (no
    velocity left), then left alone where its own suspension puts it (a
    parked proxy rests 0.1 to 0.2 m from its owner's transform, measured:
    moved every frame it never came nearer), until the owner's transform
    changes or the body is 1 m off.
    Nothing said of where it is (a stream that stopped): it is settled
    where it was last sent (`SettleBody`), never left rolling. A wreck and
    a parked car are at rest.
  - **A pause** (no world time passed): nothing is moved; over 8 m off
    afterwards, a teleport. **Slow motion** of our own: the step is the
    world's time, as the physics' own; a partner's car moves by real time,
    so the engine read it 1/dilation times as fast until the states said how
    fast its world runs (`worldRate`, `vehicle-combat.md`; still so when that is
    not known), and a move it would
    read at 100 m/s or more puts the body at rest there (research
    §13.155): past 20 m/s at 0.2, every frame. The step is lengthened to
    keep the move at 95 m/s (`moves::MoveSeconds`, in `MoveVehicle`, from
    where the rigid body is) when only the world's slow step reads it over
    (over the engine's undilated step, `engine::EngineStep`, it is under);
    unchanged otherwise: below (the slow-motion ride of 2026-12-23 17:10
    peaked at 92.9 m/s), and a jump in normal time, put at rest as before.
    The body is put at its target whatever the step (the transform is
    written in both branches, research §13.155): only its velocity changes.
  - **A body that does not follow** (asked 5 cm or more and not a fifth of
    the way there a frame later, while more than 0.3 m from its place:
    `moves::kStallGap`; nearer, it follows, a body 0.06 m off was given up
    on, 2026-11-29; the log line says its crowd pattern, whether a
    driver sits in it and whether it is in the crowd's traffic state, the
    cause of every stall seen 2026-11-29 to 12-06, §13.239): its physics are woken at the third frame
    (`PhysicsWakeUp`), and at the fifteenth it is teleported for good, with
    a log line (the first five). Five such bodies and none that followed:
    the whole path goes back to teleports, with a line. One whose physics
    the engine has off at that fifteenth frame (physics state `0x20` or
    `0x40`, as on its parked cars: `PhysicsOff`; a proxy held by us 150 m
    from our V, state `0x160`, pair-glass-far 2026-12-22) is teleported
    only until they are back, then moved again (`OffByEngine`, a line for
    the first five): no fallback, nothing given up.
  - **Not the default** (decided 2026-11-23: the kinematic body above is,
    on three 5 min rides). What kept the velocity move from it is answered
    there: a kinematic copy is not pushed by our world, so it ends where
    its owner says and our world's contacts with it stay contacts (damage
    and hits its owner's, `vehicle-combat.md`); the driver's puppet is
    checked in its seat and seated again (the 2026-11-22 ride that put the
    riding V at the wheel, the seat check below); its frame cost was
    measured with the others (the tables above). Left for both: the
    wheels' turning and the engine's sound on a copy, which no script reads
    (no wheel getter on `WheeledObject`; the externally driven step that
    turns them, §13.155, is not the move a copy gets): to judge by eye and
    ear in game, a copy driven past our V (`ride-kinematic`, `drive`).
  - **Teleports** (`vehicle_move = teleport`, or a `vehicleBaseObject` that
    is not the 0xBC0 bytes measured on 2.50, or a game without the
    function: the plugin logs which once): every body that moves is teleported every
    frame, the car our V rides in every other frame while a body spawns.
  - **In the log**: once a run, `vehicles: the vehicles other games run
are kinematic bodies …`, `… are moved by the engine's velocity move …`
    or `… are teleported every frame (vehicle_move = teleport
| the vehicle layout check failed)`; `tools/game.sh cmd vehicle moves`
    (and the end of `street count`): `moves: path kinematic|velocity|teleport,
N moved by the engine, N held kinematic now, N given their physics
back, N teleports (N first placements,
N over 8 m, N of bodies that do not follow, N with the path off), N
body(ies) that do not follow, N refused, N frame(s) our seat's car was
not teleported, largest error E m in the last 10 to 20 s` (the body
    against the last move's target; a car this frame's early move moved,
    against that move's target). Scenarios
    `ride-traffic`, `ride-kinematic`.

- **A copy beside us** (`tandem::beside`, `TandemVehicleMoves.Beside`): the
  engine pushes what a kinematic body touches by the way it is moved over the
  step. A bike's copy put 23.77 m on from our standing car's bonnet hit it at
  433 m/s (`wheels-shove-bike` with the ramming off, 2026-12-27; the cause is
  inferred: that way over the 55 ms frame is that speed). So a copy that
  jumps (over the 8 m snap) **leaves what it touches first**
  (`TandemVehicleMoves.Leaves`, `beside::Leave`): the engine takes the body from
  where it stood some 55 ms after the jump is asked for, and hits what touches it
  there by the whole way (every jump begun against our car threw it, 40 to 50
  m/s; one through it from 6 m off did nothing; letting its hold go alone did
  not help, 2026-12-28). So it is moved straight off, `beside::kOver` faster
  than our car and its owner go, until it is `beside::kApart` and `kLag` of our
  car's way clear; then it jumps. A copy the ramming puts back goes the same way.
  Were our car thrown all the same, what is over two vehicles' meeting, or
  faster than either came, is taken back the next frame, to what a fair hit
  leaves (`beside::Over`,
  `TakeBack`: 6.5 m/s given, 4.4 taken, once in game, 2026-12-29). The jump has its hold let go for that tick (not a crowd car
  of our own: its lane would take it back); one put down (a first placement, a
  jump) lands `beside::kClear` beside what is ours there, never inside, and
  stays out of it until its place is clear: our V's vehicle, our V on foot, the
  last vehicle our V left within 15 m, and, for a partner's car, the street cars
  our game runs there. Within `beside::kNear` of these vehicles it goes at its
  owner's speed and `beside::kOver` at most, up to
  contact by the bodies' length (`beside::BoxOf`, measured: a car's 2.9 m each way, a
  truck's own is not read), over the time it had (`moves::MoveSeconds`: in our slow
  motion its own world's). A jump of the word is no speed (`beside::Told`).
  Within 6 m of one it turns at `beside::kTurn` at most. Our V on foot is run
  over as before. The cost: each partner's car goes through the street's list
  five times a second (`NearStreet`), and each frame asks for the 6 nearest at
  most; a street proxy asks for our V's vehicles alone, within 25 m of our V.
  **The engine's bump figure is no speed of ours** (`impactVelocityChange`:
  what a free body of its mass would have taken): 32.5 m/s was said for a
  touch that changed our car by 6.6. What we tell the other game
  (`VehicleBump`) is capped by `beside::Push`; our car itself is watched
  (`WatchOurs`: `our car was pushed`, `our car was thrown`).
  Scenario `wheels-copy-jumps`.
- **A puppet in its seat** (`TandemSeats.CheckSeat`, `Remount`). Measured on two games (`vehicle ride watch`,
  `scripts/tandem/RideWatch.reds`: a seated puppet's origin and hips in its
  car's frame): on the driver's game the rider's puppet, in the real car,
  stayed within 4 mm of where it sat at rest up to 16 m/s; on the rider's
  game the driver's puppet, mounted into the copy of its car, sat 2.5 m
  behind the copy in one session and 9.3 m ahead of it (3.5 m to the side)
  in another, a fixed offset, the same at rest: the car's place when it was
  mounted, not where it is (a puppet drawn ahead of the windscreen). So a
  seated puppet is checked 0.3 s after each seat and every 2 s after:
  farther than 0.5 m from its seat (the car's own slot, from whichever slot
  component has it; out of the car's box when no slot reads), it is seated
  again, five times at most in a row (`player N: … m off its seat …: seated
again`): out and in. The driver of the car our V rides in too: its empty
  seat put our riding V at the copy's wheel once (2026-11-22), the game's
  own switch, which `PassengerSlides` refuses in a car a player drove; only
  a driver not noted there (`NoteDriver`) is mounted again in place. While it
  is out, the car stays its driver's (`WheelOf`): followed by their word, its
  wheel given to no other puppet. In place mostly changes nothing:
  4 drivers of 7 stayed 0.5 to 13 m off until they got out, 6 passengers of 6
  put out and in sat right (logs of 2026-12-20 to 23; until then every
  driver was mounted in place). The cause: a copy just spawned reads at the
  world's origin until its place is applied, and a puppet mounted into it
  then stays where it stood (13 of 69 first seats, none of 71 into a copy
  already standing), so `TrySeat` waits until the copy is in its place
  (`TandemSeats.Placed`), 2 s at most, then seats it all the same; a copy
  we spawned, deleted before its driver sat in it, is spawned again after 2 s
  (a car taken from the street never: it streams back). A partner who gets
  out while its puppet waits to be seated again has its movement controller
  back as from the seat (`OutToWait`, `LeaveSeat`): it stood frozen on foot.
  A body built again keeps its car's copy (`SpawnPuppet`), but seats are not
  read until it is dressed: its player in another vehicle of its own by then,
  that copy stays where it stands and is parked at the next seat read
  (`CarOfSeat`: the record its seat said then and now). Putting a
  driver out and in is this game's alone: only our own V's seat is ever sent
  (`SendSeat`), so no other game hears of it, and a V of ours beside it does
  not slide to the wheel meanwhile (`NoteDriver`, below). Scenarios (not yet run):
  `seat-new-copy`, and `ride-reseat`, the driver of our ride put out and in.
  **One seat request at a time** (`TandemSeats.Mount`, `Dismount`, `Settle`;
  core `puppets::SettleSeat`). The engine does a mount or an unmount 30 to
  90 ms after it is asked, does nothing for an unmount asked before its mount
  landed, and may land a mount after its body was taken out: a partner who got
  out in that moment stood in the car by the engine and on foot by our word,
  and driven by our controller too the body flew 16 km off
  (seat-exit-in-wait, 2026-12-24; #1188 mended the script's word alone). So a
  request is waited for (1 s, then lost) before the next, our controller never
  goes on a mounted body, and each tick the body is set right against its
  player's word: taken out of a car it has no seat in, its seat asked for anew
  when the engine let go of it. The vehicle the engine shows counts, whichever
  it is (a mount in the car before may land after the next was asked for). Five
  tries, then its body is built again, once until it has stayed right
  (`seat stuck`), and it is asked for every 5 s. A body that leaves is taken out
  by the engine's word too, its last mount waited for (`LeavesSeat`). Mount and
  unmount a partner's puppet through these only, never `TandemVehicles.Seat`; a
  train's seat is `Transit.reds`' own. Run in game on round-2 (2026-12-24): the
  body of 8 partners of 11 was back in the seat every 0.27 s after they got
  out, put there by its own mind (its behaviour tree's `MountRequest`, engine
  §13.491). So `TandemVehicles.Unseat` takes that request off
  (`ForgetMount`), `Settle` again each tick its player's word is on foot; and
  whatever puts it back, the second mount nobody asked for within a second of
  standing on foot ends it: its body is built again (`seat stuck`,
  `puppets::kSeatBack`). The clearing ran in game: 0 of 10 bodies put back, 2
  of 5 without (seat-exit-ways, 2026-12-24).
  **On its feet** (`TandemPuppetDriving.OnFoot`, core `puppets::FootStep`):
  after a seat the game's own movement controller may stay on the body, and
  the engine drops ours without a word: 5 partners of those 15 stood frozen
  until they left, while the log said "movement controller back (true)". So
  the body's one slot is read (`TandemNative.BodyDriver`): not ours 1 s after
  it stood up, ours is handed over once more; then a new body (`seat stuck`)
  from 1.5 s on out of our V's view, by 2.5 s in it. "stands on foot, our
  controller on its body" is the line to wait for. Its stance, left a
  vehicle's by its mind, is set right meanwhile. Not yet run in game.
  **Out at once** (`Dismount`: a car still rolling, a change of seat, a hard way
  out): out of the seat's workspot first (`TandemVehicles.LeaveSeatSpot`), then
  its mount let go. By the mount alone the game's controller stayed on the body,
  with a priority ours has not: three partners of three out of a rolling car stood
  frozen until built again (`seat stuck`, 2026-12-26; none of eight the engine's
  way out). That it is the workspot's controller is deduced; not yet run in game.
  **Lost with no seat in it** (`WatchLost`, core `puppets::LostController`): a
  hit's reaction can take the slot from ours too, by its priority; the script
  went on taking the body for ours and refused the engine's offer: a partner
  back from death stood frozen 115 s, then 39 s, of its time on foot (soak-guest
  2026-12-26). Looked at twice a second. While the reaction's controller is on
  the body the engine refuses ours: waited for, 8 s at most (a summoned car's
  touch: under 4.9 s, garage-summon 2026-12-26), just out of a seat too, once
  the seat's was off (police-host-roadblock, wheels-guest). Then the idle one is left there,
  of no priority: ours is handed over at once, the engine's offer or not. Lost
  for good (3 s with none or the idle one, or those 8), the watch above starts; the
  idle one alone on it as a new body is due, ours is handed over instead (`TakesIdle`).
  **What took it was the engine's ragdoll** in both runs read for it (soak-host, traffic-hack
  2026-12-27: vanilla's ragdoll damage, its `StartRagdollDamageEvent` 0.30 s after an impact,
  followed the loss, by 0.33 to 0.53 s in most, our log's `another V's own hit … (type 0)`): on our
  game alone, by a car it touches (`pair-car-partner`), and nothing gets it up with its brain
  off. So a partner's body has its ragdoll component off (`NoRagdoll`, looked at each
  tick): its falls are its player's poses (`puppet-no-ragdoll`). One our boss's finisher
  downs is dead to our game too (deduced), and vanilla's death turns the component on and arms
  a ragdoll at the next collision (`HandleRagdollOnDeath`): it began 5.7, 12.5 or
  30.1 s after the pair, as its player got up or its body moved, and was built again (boss-cerberus,
  2026-12-29). None is armed on a partner's body, dead or not; `its body starts to
ragdoll` dates one that begins all the same. Not yet run in game.
  **Seated from afar** (`HideLate`): a player respawning into a partner's
  car, or taking a scene ride's seat, from more than 25 m away gets a loading
  screen; its game says no pose meanwhile, and the last one, standing, stuck
  through the roof (the test command `vehicle ride` from 233 m, 6 s,
  gunprobe 75, 2026-12-23). Its puppet is hidden until a pose newer than the
  seat comes, shown whatever happens after 20 s (`puppets::SeatPoseLate`);
  its marker on the car's roof and its party entry stay meanwhile. Not yet run in game. A seat the record lists and the
  body has no slot for (the back seats of a two-seater) is never given
  (`FreeSlot`): a V seated there sat at the car's origin. Two rides after
  it (2026-11-22, teleports, up to 38 m/s, a forced reseat at speed): both
  puppets' origins within 0.1 mm of their seat, hips within 0.15 m, no
  wheel taken, both Vs at 100.
- **The moment a copy is drawn at** (`sync::RenderClock`, `Runtime::VehicleOf`,
  `TrafficOf`; not yet run in game): it runs with our own clock and moves
  toward the host clock less the delay by at most a tenth of the time
  passed, so a step of the clock estimate or of the delay is spread
  over frames (at 20 m/s a 10 ms step was a 20 cm jolt under a passenger's
  camera); a gap over 250 ms is taken at once.
- **A car's own delay** (`Runtime::VehicleOf`, `m_vehiclePace`; not yet
  run in game): a `sync::Track` fed with the car's states (as a street
  car's, `TrafficOf`) measures its transit, their interval and jitter; the
  copy is drawn that far back (twice the jitter, an interval more on loss,
  at most `Track::kMaxDelayUs`), its driver's body's delay the floor it
  moves toward (`Track::FloorDelay`), the delay moving by at most 3 % of
  the time passing either way, whichever of the two leads (`kDelaySlew`; a
  body's grows at 10 %, a car 10 % slow is seen). Car states come 33 to 85 ms
  apart (riderec-61; a body's 33): drawn with the body's 66 ms, 2063 of
  2230 frames were guesses past the newest state; `tests/vehicle_test.cpp`
  draws 2 to 3 % past it at 20 to 30 fps (the lost states), 29 to 49 % at 66
  ms. The cost: about 115 ms at 23 fps, at 14 m/s the copy 0.7 m further
  back than at 66. Who reads the copy's place: the puppets mounted in it
  (they ride with it); a passenger getting in (its own body, at the copy
  it sees); shots at it (the shooter's hit on the copy it sees; no rewind
  for player cars, `VehicleDamage` is the owner's state); a street car
  beside it (its own delay, about 100 ms near a V).
- **The every-other-frame hold stays** (teleport path), measured on the
  riding guest 2026-11-22: the copy's acceleration rms 565 m/s² with it
  (78 % of frames over 200), 305 without it, the host's own car 75 to 116;
  the smoothed moment changed nothing measurable (686); but without the
  hold 260 proxy bodies in 50 s never came (cars missing from the
  passenger's street). The jolts go only with the kinematic path.
- **The ride's frame** (`plugin/src/engine/ride_frame.cpp`, `TandemVehicleMoves.AskEarly`,
  `TickCamera`; engine facts §13.451, §13.229; the early move is a switch,
  on or off from a game's start by one line, `kRideEarly` in
  `ride_frame.cpp`, on: measured 2026-12-23 on two games, the passenger's
  camera in the car 3.98 mm rms with it against a vanilla passenger's 3.49
  and 15.74 without it, the copy's acceleration 8.2 m/s² rms against 124). A frame's update groups run one after another:
  PreBuckets, the buckets (vehicles, then characters, then attached
  objects), PostBuckets (our script tick), CameraUpdate … PreRenderUpdate.
  The engine moves what it drives kinematically in PreBuckets
  (`vehicleMoveSystem/Update`, `TransformAnimator/OnTick`), so what is
  mounted to it (V, the driver, the camera on V's head) is placed after it
  in the same frame. MoveBody runs in PostBuckets, after the buckets placed
  our V against the copy's last frame: the car is drawn this frame, V and
  the camera a frame behind it. The early move (`vehicle ride early on|off`)
  moves the one car our V rides in that another game drives, held and moved
  kinematic by the script's last tick (at rest too: MoveBody's rest, the
  same transform within 2 mm, is judged per frame, and a copy crawling
  through 0.1 m/s was handed back and taken over again, take 86), in the
  next PreBuckets, from an
  update of ours (`[U]/TandemRideFrame/EarlyMove`, registered by our game
  system `TandemRideFrame` through the engine's registrar, hash
  4259268103); MoveBody then skips its move of that car
  (`TandemWheels.RideMovedEarly`) and keeps its bookkeeping. The
  early move and the script's tick later in the frame draw the same moment
  (`Runtime::FrameUs`, read as the engine's frame begins, before
  PreBuckets; `smoothing.md`); `vehicle ride early` counts, with the camera
  watch on, a tick in another engine frame than PreBuckets ran in, moved or
  not. The copy it draws moves by the engine's step (`engine::EngineStep`,
  `FrameInfo.details->deltaTime`, read first in the same update);
  `FrameInfo.deltaTime`, the step the world moves by, is in normal time the
  engine's `GetEngineTime` step to the microsecond on every frame
  (riderec-61), in slow motion world time (7.5 ms per 37 ms frame at 0.2,
  riderec-62). Its riders
  (mounted), wheels, lamps, sound and marker are the engine's, placed after
  it. A car not asked in the tick just before (left, deleted, released,
  a tick skipped), not attached, whose physics are not ready, with a
  teleport queued or no longer held is not moved early (counted:
  `vehicle ride early`); nor a view farther than a snap (`moves::kSnap`)
  from where the car was last sent (by the early move or MoveBody), or with
  none known: that frame is MoveBody's, so a jump (a snap of the copy, a
  driver's hitch, a quest moving the driver's car) is teleported under its
  rules (`RideTeleportAllowed`), never carried as a kinematic move
  (`jumped`). A car running an engine command (`IsExecutingAnyCommand`:
  `vehicleMoveSystem` runs in PreBuckets beside our update, on another
  worker) is not asked: MoveBody moves it in PostBuckets. Which frame was
  moved early is keyed on the engine frame (`Runtime::EngineFrame`). One
  mover a frame: PreBuckets decides first, MoveBody moves the car in any
  frame it did not. MoveBody's move is drawn the next frame, the early
  move's the same frame (early off, seen = the previous frame's draw on
  every frame; on, seen = draw: riderec-61/62). So a takeover from MoveBody
  starts a frame behind, at MoveBody's last target (kept for the car the
  early move last sent while it is not asked too: from the exit's last
  early target, a re-entry put a car that had rolled on 4.16 m back for two
  frames, take 92), and sheds that frame
  over `moves::kCatchUpS` (1 s, smoothstep: `moves::CatchUp`; 3.6 m/s² at
  most at 18 m/s and 30 fps); over frames in which neither moved the car (a
  pause menu: 311, 2026-12-24) the early move goes on, no takeover
  (`moves::LastSent::Continues`); a hand-back (a frame declined after one moved
  early: getting out, the driver leaving, a refusal) stands one frame and
  is logged (`ride early: engine frame N: WHY: the car handed back to
MoveBody`, the first 10 at info) and counted (`taken over`, `handed
back`). A driver getting
  out at speed (over 2 m/s) no longer hands the car back: it rolls on by its
  driver's word (`vehicle-combat.md`, "The car rolls on, still ours"), and
  `FollowRollers` asks the early move on the exit's tick and each after it
  (`tests/scripts/Rolls.reds`, `TestTheEarlyMoveIsAskedAcrossTheExit`;
  in game: the `pair-driver-jumps-out` scenarios refuse a hand-back, not run
  yet). Until 2026-12-24 its stream ended there and the car stood (a142, frame
  18159, 2026-12-23: `not asked the tick before`, after `car left parked`).
  Left: under 2 m/s (a few cm), and our own V getting out, the camera no
  longer in the car. `vehicle ride early on` while on keeps the ask: clearing it
  declined the next frame, drawn as both steps in one (36.7 m/s, ride 71 at
  18 m/s, 2026-12-23). The
  cars' weak handles are let go at the world's detach and at
  `Runtime::Stop` (`ForgetRideCars`). The camera watch (`vehicle camera watch on|off`)
  reads, in PreRenderUpdate (`[U]/TandemRideFrame/CameraWatch`), the active
  camera and the car our V is mounted to (any car, ours too), and logs every
  10 s of real time (in slow motion too; after its frames, the frame's mean
  on our clock and the world's step, mean and max) `ride camera: N frames …; dashboard X px rms, Y max, frames over
0.5/1/2/4 px …; camera in the car … mm rms …; car step change … mm rms …;
fov …; early move on|off`, then per drawn frame the script ticks, our
  PreBuckets runs and the car's moves by the script and early (each with
  the frames that had none, two or more): the dashboard is where a point of
  the car a metre ahead of last frame's camera lands on this frame's screen
  (1080 rows, the FOV as vertical). The line also gives the car's speed change frame to frame (its step over
  the frame's own dt: m/s rms, max) and the acceleration it makes (m/s²),
  which uneven frames leave alone, unlike the step change; it splits the
  camera's motion
  in the car along, across and up (mm rms, max) and gives its place in the
  car against the car's speed along it and its acceleration along, across
  and up (Pearson's r). `vehicle camera watch dump [N]` logs the next N drawn
  frames (60), `ride dump: …` each: the camera and our V in the car, the
  car's speed and acceleration, where it is drawn less the last move's
  target (and whose: script or early, its PreBuckets frame), and its rigid
  body (`+0x2D8`, `+0x150`) and runtime data (`+0x5F0`, `+0x10`) less where
  it is drawn (`VehicleInnerPositions`): a second writer after the move
  shows there. Registrar missing, or our updates never run
  once asked for: `ride frame` (`degradations.md`), MoveBody moves the car.
- **Ride tests**: `vehicle ride watch` (said and started over: our car's
  acceleration and jerk frame by frame, rms, largest, frames over 10, 50
  and 200 m/s², and each seated puppet in its car's frame, once an engine
  frame: its origin against its seat at speed, the frames and seconds over
  0.1 m and the longest run, its hips against their rest, taken only while
  slow with the origin on its seat; scenario `seat-moves` reads it; a rest
  taken mid-entry, on a guest's doubled tick, read 0.95 m off, 2026-12-23),
  `vehicle camera
fpp|close|medium|far`, `vehicle camera watch on|off|dump [N]`, `vehicle ride record SECONDS`
  (every remote car's drawing frame by frame with what it drew from:
  engine frame, the frame's beginning on our clock (`frame_start_us`) and
  its step beside the world's (`frame_step_ms`, `world_step_ms`, on every
  row of a frame), the clock read, the step and dilation `FrameInfo.details`
  gives in PreBuckets (`details_step_ms`, `details_dilation`: RED4ext's
  `FrameDetailedInfo`, the undilated step the copies move by and the
  dilation, `../research/engine/time.md` §13.452), the host clock,
  the delay and the delay it moves toward, the drawn moment, the newest state's stamp and age, the states
  past the moment, the branch and the correction; each remote state as it
  came; our own car's states as stamped; with the camera watch on, each
  drawn frame's car and camera, and the car's forward speed and share of
  top speed in its runtime data, `+0xC8`/`+0xCC` (assumed: read in the
  exe, not yet checked against a car the game drives):
  `recordings/ride-HHMMSS.csv`, written by the file thread (`file_work.hpp`), each draw noted outside the tracks' lock, `plugin/src/ride_record.cpp`; off unless
  asked, nothing read or kept then) and `vehicle ride
early on|off` (the ride's frame, above), `vehicle move teleport|kinematic|velocity` (this
  run's path), `vehicle smooth on|off`, `vehicle ride hold on|off` (the
  every-other-frame hold of our seat's car), `vehicle reseat`, `pose hips
seat|stream` (a seated puppet's hips: their height only, or its
  player's), and `pose stream` (now with the hips farthest off the root).
- **A partner's car** ([`garage.md`](garage.md), not run in game yet): a
  parked copy remembers whose car it was; a V that takes the wheel of a
  copy is checked against its owner's word (`CarLend`, `tandem.ini`
  `lend`) and, allowed, its game drives the copy and sends its
  `VehicleState`, its `Seat` naming the owner. The other games move their
  copy of that car to the driver's state (`FollowLentCars`), the owner's
  game its real car (the last own car its V drove, or its summoned car),
  and stop following the owner's state for it. An owner riding in its own
  car with nobody at the wheel sends its car's state, so a car a partner
  parked stays where it stopped. A player's summoned car is its car copy
  from its arrival (`garage.md` 1a, `Summons.reds`): a parked copy of that
  player's; an owner getting back into a car it left takes that parked
  copy (within 30 m) rather than spawning a second one.
- **Radio** (`scripts/tandem/Radio.reds`, engine-knowledge §13.43): the
  driver owns the car's radio: who sits at the wheel, a partner's lent car
  too (until 2026-12-26 that copy's radio was switched off under its driver
  four times a second, read in the code). While our V drives, our game
  reads the car's receiver four times a second (on, station as an
  `ERadioStationList` index, song name) and sends `VehicleRadio`
  (reliable, kept by the host for late joiners) when it changes and when
  a remote player gets in; the song's start on the host clock goes with
  it: from its point read from the sound engine (`TandemNative.RadioSongMs`,
  `engine/radio_song.cpp`, research `vehicles.md` §13.409; the song's
  playing id also read from its station's own sounds, §13.418; sent again
  within 10 s once the new song plays, else the why logged, `radio: our
song's point still unread after 10 s: …`), else the moment a song
  changed on a station we have been on for a while. The game posts its
  radio's songs asking the sound engine for no point (§13.418): the hook
  on Wwise's `PostEvent` adds that request (no callback) to each post of
  one of the radio's songs, named by the audio metadata
  `radio_tracks_metadata` (read once loaded, §13.426); a song unread is
  that song's `radio song unmatched` fallback, said with why, never a
  state. A passenger
  in a remote player's car (our copy of it) sets the copy to the driver's
  radio the game's way (a `VehicleRadioEvent` on the car, as the radio
  popup does), checks a second later and falls back to the receiver
  natives (twice at most; a station the passenger picked on its own radio
  wheel since, `QuickSlotsManager.SendRadioEvent` wrapped and queued,
  `TandemStreamKind.RadioPick`, is told to the driver's game 0.5 s later, as a
  `VehicleRadio` of the passenger's, and becomes the car's for all aboard
  (`TakePicks`; what a rider said before it got in is no pick; `pair-radio-pick`,
  not run); until the driver's next word it is kept here, scenario
  `radio-wheel`; any other change is set back as before), and asks its own copy of the station for the
  driver's song when another plays
  (`AudioSystem.RequestSongOnRadioStation`). The track a car's radio names
  is its song's key (`primaryLocKey`, what `GetRadioReceiverTrackName`
  answers, sent and compared as is); the station is asked for the song's
  event, the key's song in the audio metadata's `radio_tracks_metadata`
  (core `radio::SongForKey`, `TandemNative.RadioSongEvent`; research
  §13.441): asked with the key, it never took (pair-radio-point,
  2026-12-22). Both games read the same table (Phantom Liberty is
  required; a mod's station is sent as off); a key no song here has, or
  two songs share, is not asked for: `radio song unmatched`, with the key. Once its copy plays the
  driver's song, it moves it to the driver's point (`FollowPoint`:
  `TandemNative.SeekRadioSong`, Wwise's `SeekOnEvent` on our playing
  sound), once per song, when it is 1.5 s off or more; a point it cannot
  read or set is the `radio song unmatched` fallback; the engine's code
  not the one measured (a startup check) is `radio song position`. While riding, the passenger's pocket radio is held
  off with the game's own `VehicleBlockPocketRadio` restriction; getting
  out lifts it and the pocket radio comes back with its station after
  vanilla's short unlock delay. No remote player's radio plays anywhere
  else: a puppet is an NPC (no pocket radio) and a car copy nobody of
  ours rides in is switched off. Volumes stay each player's own
  settings. Not yet verified in game (scenario `radio`). A station a mod
  added (radioExt numbers its own after the game's,
  `RadioStationDataProvider.GetStationsCount`) is sent as off by the driver
  and taken as off by a passenger, with a notice (`TandemRadio.IsVanilla`,
  [`mod-compat.md`](mod-compat.md)).
- **Paint** (`scripts/tandem/Paint.reds`, engine-knowledge §13.150; not run
  in game yet): a car's custom paint (CrystalCoat / TwinTone: two colours
  and a lights' hue, or a unique pattern scanned from another vehicle) is
  its owner's game's to say. Four times a second our game reads the paint
  its own car shows (the car our V sits in, or last sat in, that is no
  partner's copy: `VehicleComponentPS`' template while it is active and no
  damage blocks it) and says it when it changes: `CarPaint` (appended,
  protocol 15; the car's record, flags, two RGB colours, the hue, or the
  unique template's record and model; flags 0: stock). It travels as
  `CarLend` does (`Endpoint::SendCombat`): the host stamps who, tells every
  other game and keeps each painted car's for late joiners and resyncs; a
  repeat is applied nowhere; stock paint is kept nowhere; it goes with its
  player. Every other game paints its copy of that car (the copy the
  owner's puppet sits in, by the record its `Seat` names; it stays that
  car's when parked) when the paint changes and when the copy spawns:
  the template into the copy's own state, then
  `VehicleComponent.ApplyVehicleVisualCustomizationTemplate` and the
  lights' own event, never the game's request events (they refuse on a game
  that has not unlocked CrystalCoat, start a cooldown on our V and store
  the template in our garage). A first paint on a copy is instant; a
  change takes the old one off and puts the next on 0.6 s later with the
  game's transition, as the game does. Our own game takes a paint off a
  copy our V rode in and walked away from (5.7 m), or one that lost a part
  here, and writes our garage's template into a copy our V mounts: every
  2 s the copy's state is compared with its owner's word and put back
  (`paint: … put back`, debug). Limits: the paint follows the owner, so a
  partner at the wheel of a lent car cannot repaint it for the others; a
  unique template a game's TweakDB lacks (a mod's) leaves stock paint
  there, said in the log; a stand-in copy of a modded car
  ([`mod-compat.md`](mod-compat.md)) is not painted; the game switches
  CrystalCoat off when its owner walks away from the car, so a car left
  parked turns stock everywhere, as in its owner's game. Mock player:
  `--paint RRGGBB[,RRGGBB][@HUE]`, `--paint-off-at S`; scenario `paint`;
  `test query paint [puppet]`; `cmd paint` (what we say and show),
  `cmd paint car R,G,B [R,G,B] | off` (a test's paint on our own car: it
  is written into the car's saved state).
- **A car our game lacks** ([`mod-compat.md`](mod-compat.md), not run in
  game yet): `Seat::hint` carries the vehicle's type and seats
  (`TandemMods.VehicleHint`); a record our TweakDB does not have is
  resolved once in `RemoteSeatVehicle` to a vanilla one of the same type
  and size (a bike, an AV, a two-seater, a car, a van), so the copy spawns
  and the ride works; a shared world vehicle (`TrafficSpawn`, no hint) is
  the default car. The player is told once per partner.

## What a car shows

Its trunk and hood, on any car, are whoever's opened them; the headlights,
siren and horn of a car a player drives are its driver's (a street car's are
its owner's stream, `traffic.md`). One word a car (`CarShown.reds`,
`TandemCarShown`: 1 trunk, 2 hood, 4 headlights, 8 high beams, 16 siren's
lights, 32 its sound, 64 horn, 128 to 1024 its windows down, 2048 its crystal dome: a seat's window
is its V's, the dome the driver's), kept by the host in the devices' record: the
device is `0x7A00…` with the vehicle's name (`TandemWheelsSync.RefOf`) in its
low half, its class `TandemCarShown`, its value the word, so late joiners and
the digest have it (protocol 57, no new message; a release before 0.5.5 finds no such device). Looked at four times a second,
the cars within 8 m and the one our V drives; a body that streams in later
gets the word then. The entry's doors are not in it: every game opens them
for the body it sees get in. Who lies in the trunk is told beside it (class
`TandemCarTrunk`, the NPC): out of sight on the other games until it is taken
out. Not run in game (2027-01-01).

## A car's back seats

The game shuts every car's back doors to V, a taxi's aside, though its record
lists their entries; in a car a partner sits in they are open to our V
(`TandemPillion.DriveDoors`: the door's own interaction state, put back once
nobody of the session is in it), only at a seat its body has and nobody
holds, looked at every tenth tick; a full car takes nobody (`Seats-Full`). The game shows no prompt at a seat someone
holds either. In a car a partner sits in, a front door whose
seat is taken (by a player or an NPC) shows its prompt all the same and leads
to a free seat: the back one on that side, the other back one, or from the
driver's door the front passenger's (`TandemPillion.CarSeat`,
`PillionSeat.reds`; standing under 1 m/s). Not run in game (2026-12-31).

## On the back of a bike

A partner sits on its bike, our V gets on behind it with the game's own
prompt, rides, and gets off. Built 2026-12-24.

- **The seat** (`PillionSeat.reds`, `engine::GiveSeat`, `TakeSeat`; engine
  facts §13.469). The game's bikes have their rider's seat only. In a
  session, a bike a player rides (our V, a partner's puppet) is given a
  second one on the script tick (`TandemPillion.DriveSeats`), however long
  it was there before the session: a slot `seat_back_left` on the rider's
  bone, `pillion::SeatOffset` behind it by the bike's kind; the engine's
  lookup of a seat's data by name is hooked and answers for it with the
  rider's own, as a passenger's (a pass-through for every other seat). At
  the session's end our V gets off the back seat and every bike given one is
  the game's own again (`TakeBack`; one still sat on, once it is empty; one that
  refuses ten times is the fallback `bike seat kept`).
  With no session no bike, record or seat is touched, and in one no street
  bike is: only a bike a player rides. Memory only: its record, its
  persistent state and a save hold nothing of it (no save is made while our V
  sits there: `TandemPillionSaves`). Only our V and players' puppets are put
  there (`SeatFor`, `HasSeat`); whatever else looks for a seat goes by the
  record (the list: §13.469), and a body there that is no player's is
  logged. `tandem.ini` `pillion = off`, or the feature `bike seat` off, leaves
  bikes as the game made them.
- **Who gets it** (`pillion::OfferFor`, through `TandemPillion.Asks`): our
  V asking for the rider's seat of a bike a partner's puppet rides gets the
  back seat when it is free and the bike stands (under 1 m/s), else
  nothing: a partner is never thrown off its bike. The prompt shows
  whatever the bike's speed: the game keeps that answer from the moment V
  comes near. All else is the game's
  answer. Two wraps carry it: the prompt's condition
  (`IsNpcMountedInSlotPrereq`) and the mount its use asks for. `Seat` says
  the slot: no message of its own. A passenger whose seat this game's bike
  lacks is hidden, never put at the handlebars (`MayTakeInstead`).
- **What it plays.** The game has no passenger's animation for a bike. V
  gets on and off with the rider's clips one seat back, switched on by the
  rider's animation variable (`SetAnimsetOverrideForPassenger`), and in
  between is held on the last frame of getting on, crouched to the
  handlebars (the sitting and riding clips are the driver's alone: §13.469).
  So the body behind a rider has a posture of ours, whatever is under it
  (`pillion::SitBehind`, in `engine/posestream.cpp`): hips 0.10 m over its
  seat, the trunk up and 11.5 degrees ahead, its bones at their own lengths,
  the head level and turned aside as V's, the hands on the rider's waist
  (higher where the seat is), the knees outside its hips, both feet up on
  the rider's pegs' height, under its own hips (one seat back on the
  Kusanagi's tail the clip has them level with the seat: it knelt); on its own thighs once the rider got off. One rule for
  every puppet and for our own V, in first person too (`PoseOwnBehindRider`;
  `vehicle pillion arms hold|clip|hide` to compare), so our V's head is where
  the others see it.
- **Its first-person eyes** go to that head (`pillion::EyesToHead`): the
  joint the camera hangs on, beside V's spine, is put where the rig's
  reference pose has it from the head bone (0.04 m ahead, 0.04 m under), in
  the same pose, so the game's own look and shake go on from there: 0.67 m
  (a woman) or 0.74 m (a man) over its own seat on every bike, the rider's
  head at least 0.43 m ahead of them, nothing of it aside. `EyesFault` says
  what is wrong with the picture (off V's head, lower than anyone sits, the
  rider's body ahead or aside; `vehicle pillion eyes`).
- **Its look**: the game turns the first-person camera alone, V's head and
  trunk face ahead (pose read at every look to 129 degrees, 2026-12-24). So
  the script gives the look (`TandemPillion.Look`: 0 from the outside camera)
  to our V's pose, and to the head bone of the pose it sends
  (`pillion::LookAside`): no message of its own. The head turns 69 degrees
  at most, the trunk after it (`TrunkTurn`: nothing under 17 degrees, then
  softly to 20) about its own line, so the neck, the head and the eyes stay
  where they are, and the hands on the rider: a shoulder taken back comes
  forward by what its arm lacks (`BringShoulder`). `vehicle pillion look
DEGREES|free` gives a look for a still from outside.
- **When**: from the moment its leg is over the bike (`LegOver`: a foot on
  each side, 0.4 s into the clip's 1.4) until it gets off (`Holds`), blended
  over 0.35 s: it sits up before that clip bends it down, whose chest would
  go 0.2 m into the rider's back on the Arch. Off the bike (a fall, put out),
  let go at once. Set right twice, a pose is the same. Nothing of it travels.
- **A fall** (`TandemPillion.RiderOff`, `pillion::FallsWith`): the rider
  thrown, knocked off or blown up takes our V with it; one that jumped off
  or died does when the bike goes 3 m/s or more. Our V then leaves as the
  game takes a rider off its bike: unmounted at once, `BikeKnockdown`,
  thrown with the bike's speed (`Throw`), and says its own `VehicleExit`.
- **No weapon there**: `GameplayRestriction.NoWeapons`, put on and taken
  off by the tick alone (`DriveOwn`): an instant unmount runs none of the
  seat's own exits.
- **The rest is a car's**: a passenger stays when the rider steps off
  (`PassengerSlides`); a rider who disconnects leaves the bike parked with
  its passenger on it; the copy is never removed under a player
  (`SeatedInBy`).
- **Scenarios**: `pair-pillion-seat` (the seat itself), `pair-pillion-ride`
  (a minute, turns, braking, the rider off first), `pillion-look` (first person, every way), `pillion-crash` (the
  mock host knocked off), `pair-pillion-save` (the seat is in no save, one
  made after the session either),
  `bike-alone` (without a session, in one, without again: a bike as the game
  made it to ride, to crash and to every search for a seat, before and
  after; streamed out and in with the seat on it), `pillion-bike-gone` (the
  bike removed with our V on it, its next copy ridden), `pillion-host-lost` (the session ended by its
  connection).
- **Seen in game** (2026-12-24, 2.51): the engine takes the seat on the
  Arch and the Kusanagi; the ride on two games, the pose from outside; the
  fall with the rider. **Not yet**: the look aside in first person since its
  mend; the seat given to a bike in the world and taken back (it was built
  in until 84b97c026); the Apollo; the leg as it gets on (reckoned from the entry's clip:
  clear of a man, 3 to 6 cm into a woman on the Arch and the Apollo; if it
  shows there, those two bikes take the instant mount, faded, instead of the
  clip); a bike with no session; the save proof.
- **No third person there**: the game's camera request
  (`vehicleRequestCameraPerspectiveEvent`) is without effect on the back
  seat (asked every 0.5 s, 2026-12-24), and no script refuses it.

## A vehicle that goes with our V in it

The engine deletes a vehicle without a word to who sits in it: V falls to the
world's origin, its vehicle state stays seated, and the game dies at the next
change to or from seated combat (a weapon drawn is enough; research
[vehicles](../research/engine/vehicles.md) §13.474). Three layers, session or
not (`Aboard.reds`, rules `puppets::VehicleGoStep`, `LostSeatStep`):

- **Out first.** Every deletion of a body of ours goes through
  `TandemEntities.Delete` and, for a vehicle, `DeleteNow` at its last moment:
  with our V in it, or V's vehicle state still that seat's, it waits
  (`TickDeleting`), our V is let out the game's own way (`PutOut`), and it
  goes once V's state is 0. The same for a partner's puppet, or a mount of it
  on its way (`TandemSeats.PuppetIn`). Asked again each second; after 5 s it
  is said (`car left behind`) and the vehicle stays until they are out: a car
  deleted with a body in it froze the game.
  Nobody is seated in a vehicle asked to go (`TandemSystem.Going`), for as
  long as we or the plugin (`TandemWheels.VehicleWaits`) mean to delete it; 30
  ticks after both let go of it (its scene refused it 600 times) it is a car
  like another.
- **A seat in nothing.** V's state seated with V in no vehicle for 2 s (10 s
  when its vehicle is still there, or as it gets in or out; a car driven from
  afar aside, and a V not seen mounted since its world loaded): the unmounting event the mounting facility
  sends, 3 s later the `Vehicle` state machine ended, 3 s later the state put
  back to 0 and `seat lost` said (a scene's seat, state 7, is only said).
- **The guard** (`vehicle camera guard`, `engine/guards.cpp`): the engine
  function that reads V's vehicle there is skipped when there is none.

| What happens to a partner's vehicle                                                                                                  | Our V in it                                                                                                                                         |
| ------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| its player leaves, its game crashes, the session ends                                                                                | `Leave` lets our V out at once; the copy stays, parked, and goes later out of sight with nobody in it (`Leftovers.reds`)                            |
| its player loads or teleports                                                                                                        | the copy stays while our V is in it; a deletion asked meanwhile waits                                                                               |
| it is destroyed                                                                                                                      | our V stays in the wreck, which is still a vehicle, and gets out by the game's prompt (seen 60 s, 2026-12-24); a wreck removed later waits for that |
| a street proxy's body is replaced, taken back or asked for again (`Traffic.reds` `TakesOver`, `Reclaim`, `CheckBody`)                | not while our V has it, or only once that body is gone; asked again at the deletion                                                                 |
| our V gets in between the deletion's decision and the deletion itself (a frame; up to 600 while the scene is busy: the dispose gate) | unguarded until 2026-12-24: now out first                                                                                                           |
| the engine streams it out or removes it                                                                                              | not ours to stop: the second and third layers                                                                                                       |

`vehicle-gone-aboard`: both ways, by `vehicle gone` and `vehicle gone raw`.
For partners' puppets: `Seats.reds`.

## Open problems

- **Radio: each V's own on foot, the driver's in a car.** On foot every
  player listens to their own pocket radio, which nobody else hears. In a
  car everyone aboard hears the car's radio, owned by the driver: their
  station, volume and track position, in sync, changing when the driver
  changes station; a passenger's own radio goes quiet while they ride and
  comes back as it was on getting out. To sync: the driver's station and
  the track's start time (host clock). Done (2026-11-18, to verify in game
  with scenario `radio`; see Inside the plugin): the driver's on/off,
  station and song reach the passengers; the song's point through the
  sound engine (2026-12-20, offline: `radio_song.cpp`; its songs asked
  for their point 2026-12-21, to verify with scenario `pair-radio-point`;
  research `vehicles.md` §13.402, §13.409, §13.418, §13.426). The driver's
  volume stays a per-player setting.
- **Getting in and out of a car, every way.** (The hard exits and the car
  rolling on with nobody at the wheel: `vehicle-combat.md`.) Built
  (2026-12-20; scenario `seat-moves`, passed 2026-12-22): a puppet that
  walked to a car standing still (within 6 m, slower than 1 m/s) is
  mounted in its seat as before, then plays the car's own entry, the
  vehicle's `OccupantSlots` workspot as V's vehicle state machine plays it
  (`WorkspotGameSystem.MountToVehicle(car, body, 0, 0, n"OccupantSlots",
slot, [], n"default", …)`, `EnteringEvents.OnEnter`, final-2.51.reds
  547557), its door opened (`VehicleExternalDoorRequestEvent`, as an NPC's
  exit asks it); out by the door onto its feet, the car's exit
  (`UnmountFromVehicle(car, body, false, …, n"default")`, as an NPC's exit,
  476305), the seat's mount let go and our controller back once it is
  over (none attached while a move plays: `puppets::ControllerDue`). A
  seat is no workspot activity (`activity::WorkspotActivity`,
  `PlacedByActivity`, `activities.md`): said as one, its end stopped the
  exit 0.2 s in (seat-moves, 2026-12-21). Meanwhile its pose stream is off (`Runtime::SeatMoving`: its
  player's carries the first-person entry), for the vehicle's authored
  entry time (data package `Entering + SlideDuration`, held between 1 and
  3 s). No slide: the AI's slide to a seat is what crashed a riding guest
  (research `npcs.md` §13.154), and no AI action runs; only with the slide
  guard on (`TandemNative.EngineOn("slide guard")`). After the entry the
  body must sit mounted in the seat's workspot
  (`WorkspotGameSystem.IsInVehicleWorkspot`) or, 1 s on, mounted in that
  seat's slot of the car (the mounting facility's info: where the
  fallback's instant mount puts it, its pose stream drawing it seated;
  every entry of the 2026-12-21 sweep ended out of the workspot), else it
  is seated again at once (fallback `seat move`). Instantly as before: an arrival in a seat,
  a change of seat, a moving car, the guard off, and a hard way out (a
  `VehicleExit` of that player within 3 s): the bail roll, the throw, the
  fall off a bike are its player's own body in the pose stream, and our
  controller goes back on 0.1 s after (0.5 s otherwise). A bike is a
  vehicle like any other: its mount and dismount are its own workspot's.
  Rules: core `puppets::EnterMove`, `ExitMove`, `SeatMoveSeconds`,
  `SeatMoveEnd`, `ReattachDelay` (`puppet_rules.hpp`); scripts
  `Seats.reds` (`LeaveSeat`, `SitDown`, `StartEntry`, `StartExit`,
  `EndMove`), `Vehicles.reds` (`EnterSeat`, `ExitSeat`). Still to see in
  game: that the entry plays on a body mounted instantly (else the
  fallback says so), and how it reads beside the remote V's own timing
  (its seat is sent at the start of its entry). Other ways out: blown out
  of an exploding car is a hard way out (`vehicle-combat.md`); a car
  taken by another player is a lend by its owner's word (`garage.md`); a
  driver who vanishes leaves its car parked as it stood
  (`vehicle-combat.md`, Consistency).

  The driver's game owns the car while it is driven. Once nobody drives
  it, the car (still moving) belongs to the host, which simulates it to a
  stop and syncs it like a parked car.

- **Combat in and around vehicles.** Built (2026-11-19, not yet run in
  game): [`vehicle-combat.md`](vehicle-combat.md), with the hard ways out
  (bail, thrown, knocked off a bike, dead, blown out) and the car rolling
  on. The problem as it was stated: everything that happens in a car must
  work with several players, seen and heard by all: shooting from a seat
  (driver combat with a one-handed weapon, passengers leaning out, aiming
  and the seat's own animations), weaponized vehicles (mounted guns and
  missiles: `vehicleBaseObject.NPCShoot`, `vehicleMountedWeaponShootEvent`),
  quickhacks on vehicles, ramming and running people over, vehicle damage,
  destruction and explosions, tyres shot out, being thrown out on a crash,
  car chases with enemies (and NCPD). Direction: the driver's game owns the
  car's movement and its damage; a passenger's shots are that passenger's
  like any other shot (a `Shot` from the seat, hits to the host); damage
  done _to_ a player's car by NPCs goes through the host to the driver's
  game, like damage to a V; destruction and explosions are events from the
  car's owner so every copy breaks the same way. Facts:
  `research/coop-player-vehicles.md` §8.6–8.8, `research/coop-npcs-combat.md`.
