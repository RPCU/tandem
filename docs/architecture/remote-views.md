# Remote views

The user's words: "about slow time effect etc, you also need to take into
account when user 'camera' move to a hacked vehicle or camera". A **remote
view** is any time a player's camera leaves its V's body for something it
controls; its body stays where it stood. Engine facts:
[`../research/engine/devices.md`](../research/engine/devices.md) §13.182.
Code: `scripts/tandem/RemoteView.reds`, its uses below, core
`activity::ViewOf`, `regions::Apart`, `Endpoint::ArbitrateTraffic`.

**State: built and tested without the game** (core, loopback tests, the
referee, `task scripts:check`). Nothing here has run in game: the
scenarios at the end are the checks.

## The remote views of 2.50

<!-- prettier-ignore -->
| View | How the game holds it | Read by tandem from |
| --- | --- | --- |
| a security camera, and jumping along its chain | `TakeOverControlSystem` (the quickhack, a computer's camera list, a quest) | `GetControlledObject()` is a `SurveillanceCamera` (sort 1) |
| a turret | the same (the quickhack, its control panel) | a `SecurityTurret` (sort 2) |
| a sniper nest (Phantom Liberty), another device | the same | any other device (sort 4) |
| a car or a bike driven remotely | the take control quickhack (`TakeControlVehicleClassHack`), a quest node | the state machine's `EntityIDVehicleRemoteControlled`, the car `IsVehicleRemoteControlled` (sort 3) |

Not remote views: Flathead has no player view in 2.50; photo mode is an
activity, braindances and Johnny are other worlds
([`elsewhere.md`](elsewhere.md)); a quest's camera animation is the
story's ([`story.md`](story.md)).

## What each game does

Our V's remote view is read four times a second on the game thread
(`TandemRemoteView.Sample`, from `Activities.reds`) and said as our
**Activity** (`ActivityKind::Remote`, protocol 27): its sort in `entry`,
the object's `EntityID` hash in `device`, where the view is in `anchor`
(said again each 8 m a car drives), the shared vehicle it drives in
`traffic`. The host stamps, keeps it for late joiners and relays it, as
any activity (players domain of the digests). It holds no body: the V
stands where its `PlayerState` says, in the game's own pose (the takeover
shows its third-person body).

- **Time** ([`time.md`](time.md)): a V's time bubble (the scanner's
  through a camera, a Sandevistan's) is centred on its remote view while
  it has one: the NPCs around what it sees and acts on slow, for everyone;
  those around its standing body do not. A V in a remote view is never
  slowed by another's bubble (the camera, turret or car it acts through
  has no time of its own). Logged: `time: bubble of player P: N NPC(s),
centred on its remote view at X Y Z`.
- **Links** ([`regions.md`](regions.md) §2): the host links a player where
  it looks from too (`regions::Apart`, the nearest of its V's and its
  view's places, the same 150/190 m): a V looking through a camera beside
  a partner far from its body sees the partner's NPCs there. A view more
  than 200 m (`regions::kViewReach`) from its V counts for nothing.
  Ownership is unchanged: an NPC is its owner's; a quickhack cast from a
  camera on another game's NPC goes to that owner as any
  ([`combat.md`](combat.md)).
- **A shared car driven remotely** ([`traffic.md`](traffic.md)): its
  driver's game runs it. The host hands it to that game at once
  (`TrafficHandover`, no distance rule) and to nobody else while its view
  names it; the driver's game stops moving its proxy to the owner's states
  the frame its V takes the car, keeps it where it drives it when it
  becomes its own (no teleport, no traffic drive on), and says it driven
  (a remote-controlled car with no driver is not parked: its states
  stream). Every other game's copy follows it. Out of the car, it is a
  car like any other. A world car not shared yet is announced wherever it
  drives (as a racer's: `Traffic.reds` `Share`), never held back or
  removed for standing in another game's area.
- **A car of our own driven remotely** (our garage's, one our V took;
  protocol 27): our car to the others, with no seat of ours in it. Our
  `Seat` names it with the slot `tandemRemote` (`Seats.reds` `SendSeat`)
  and its `VehicleState` streams as when we drive it (`SampleLocal`); every
  other game takes the copy of it we left parked there (`UnparkCopyOf`,
  30 m) or spawns one, moves it by our states and leaves our puppet on
  foot (`Reseat`). Out of it, the copy is parked where it stopped. A
  partner that sits in a vehicle and one that drives its car remotely are
  told apart where it matters (`TandemRemoteView.Seated`: revive's spots
  and seats, a lent car's "owner aboard", the watch camera's "the host
  rides").
- **Refused** (the takeover's hook, `Hacks.reds`): a car another V drives
  at its wheel, one another V drives remotely, a partner's own car
  (`TandemRemoteView.TakenBy`). The takeover does nothing and our V reads
  "NAME is driving this car" (`Remote-CarBusy`) or "NAME's car: only they
  can take control of it" (`Remote-CarTheirs`).
- **A held sensor device: a camera, a turret, a sniper nest**
  ([`devices.md`](devices.md), "A turret in a player's hands"): where it
  points travels (`TurretHands`), every copy turns there, and a turret's or
  a sniper nest's fire is drawn from the copy's own weapon; one player's
  hands at a time (first come, the host's), the second let go with "NAME is
  looking through this camera" (`Turrets-BusyCamera`) or the turret's
  words. A placed device goes by its static id. A spawned one (a dynamic
  id, no id every game knows: protocol 27's `kHandsByPlace`) goes by its
  place: `devices::PlaceKey`, 21 bits a coordinate in quarter metres, and
  each game takes its own spawned sensor device within 1.5 m of it
  (`TandemDevices.SpawnedSensorNear`); a game that has none there has
  nothing to turn.
- **The partner's HUD** ([`presence.md`](presence.md)): its party entry
  says "In a camera", "At a turret", "Driving remotely" or "Remote control"
  (`presence::Status::Remote`, after down, out, elsewhere, a scene and a
  menu); its nameplate stays over its standing body.
- **The watch camera** ([`story.md`](story.md), "Spectating"): the
  takeover's own `NoCameraControl` on the host's V is its remote view, not
  the story's body mode, so a host in a camera is no scripted moment and
  its camera is not streamed; a quest that holds the takeover
  (`IsInputLockedFromQuest`) is, as before.

## Where the rules live

Every decision above is a function of core `tandem/remote_views.hpp`
(doctests: `tests/remote_views_test.cpp`), asked through
`TandemRemoteRules` (`plugin/src/remote_view_natives.cpp`,
`RemoteViewNatives.reds`; pure, any thread): the script reads the game and
acts. `SortOf` (what our V controls; another player's sort), `ViewOf`,
`Centre` / `CentreOf` (a bubble's centre), `IsOwnRestriction`, `Seated` and
`kRemoteSlot`, `RemoteDriverOf`, `TakenBy`, `RefusedTheirs` (CarTheirs or
CarBusy), `OurOwnCar`, `Changed` (Sample's log lines), `SayUnshared`,
`SayView` (said again each 8 m, `kResendMetres`), `SelfFactor` (our V not
slowed in a view). The others' views are read from the plugin's copy of
their activities. Script only: the game's reads, the log and HUD words
(`SortName`, `PartyKey`), the test commands.

## Registered when lesser ([`degradations.md`](degradations.md))

- `held device unshared`: a device the takeover holds that is no sensor
  device (a quest's own device): it has no aim to share.

## Tests

- Core: `tests/remote_views_test.cpp` (every rule above),
  `tests/activity_test.cpp` (what a remote view may say),
  `tests/regions_test.cpp` (links through a view),
  `tests/traffic_regions_test.cpp` (a car driven remotely is its driver's
  game's and stays so), `tests/presence_test.cpp` (the status),
  `tests/protocol_test.cpp`, `tests/referee_test.cpp` (`value.range`:
  a remote view as its game leaves it).
- Core: `tests/devices_test.cpp` (a held device no id names, by its place).
- The mock player: `--activity remote` (a camera's view 20 m off its V).
- In game: `tools/game.sh cmd remote` (ours and the others'), `remote
camera`, `remote turret` (a sentry, not the police's), `remote car` (`theirs`: only a car another game runs, within 120 m), `remote own` (our summoned car), `remote push SPEED` (ahead, or back when a vehicle or a wall stands ahead and nothing behind), `remote
off`; queries `remote [player N]`, `traffic ID position`.
- Scenarios on two games (`TANDEM_PARTNER`), in this order:
  `pair-remote-camera` (a camera's takeover while scanning),
  `pair-remote-car` (a car driven remotely), `pair-remote-own-car` (a car
  of the partner's own driven remotely), `pair-remote-turret` (a turret's
  takeover), `pair-remote-nest` (a sniper nest's).

## Open

- Measured in no game yet: the remote range (`player.vehicleQuickHacks.
maxRange`), whether `focusMode` slows time through a camera, the
  partner's copy of a held camera turning (`CreateLookAt` on a
  `SurveillanceCamera`), V's pose stream while its third-person body
  shows.
- A spawned sensor device held is turned on another game only when that
  game spawned one at the same place: the path is tested in core only, as
  no spawner of one is known. Looked for offline (2026-12-18): no 2.51
  script spawns a `SecurityTurret`, `SurveillanceCamera` or `SniperNest`
  (`final-2.51.reds`: no spawn call names one); the 2.50 sectors place
  every one found as an entity node of their own (static ids: SecurityTurret
  within 600 m of the test field, the SniperNest of Phantom Liberty's
  sectors, research §13.210). In game: no
  scenario until one is met (`turrets: our V holds ID: … (a spawned
device, by its place)` in a log).
- Spots: a sniper nest and a sentry have the game's own stands
  (`tools/scenarios/placed.txt`, tried before any search: the nest q303's
  atop its tower, the sentry the ceiling turret of Northside's gang ground
  `ma_wat_nid_11`, 5 m from it), else `NEST_AT`, `TURRET_AT`, else found in
  game (`at_device`, testing.md "Spots found in game").
