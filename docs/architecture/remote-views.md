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

tandem adds one: **a partner's optics** (sort 5, below), a linked V's
eyes on a camera of ours.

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
shows its third-person body). On the others' games its puppet idles meanwhile
(`Poses.reds`, 0.5.7, not run in game): by the pose stream it was gone from
sight (2027-01-01, the cause likely, not measured).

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

## Through a partner's optics

A linked V looks through another player's eyes (players.md, "Players
linking up"): its view and what its scanner tags there, and quickhacks on
what it sees, with its own deck. Engine facts: research `devices.md`
§13.414. Code: `scripts/tandem/Optics.reds`, core `tandem/optics.hpp`
(doctests `tests/optics_test.cpp`), `plugin/src/optics.hpp`.

- **Asked**: the phone's "See through NAME's optics" (`PhoneContacts.reds`,
  action 5; the phone is the game's, closed in combat) or `tools/game.sh
cmd optics look NAME`. `optics::MayLook`: in a session, the partner a
  puppet here, our link with it held (both consent, `comms.md`), it in the
  city (no braindance, cyberspace, Johnny) and not looking through
  another's, its V within 200 m of ours (`optics::kReach`, as a view links:
  `regions::kViewReach`), our V up, on foot, in no scene tier 2 to 5 and
  no remote view of its own. A no is told in words (`Optics-*`).
- **Said** as our Activity: `ActivityKind::Remote`, `RemoteSort::Optics`
  (protocol 56), `device` the partner's player id (never ourselves:
  `activity::Sanitized`), `anchor` where its view is. So everything above
  holds for it: the host links us where the view is, our time bubble
  centres there, the partners' party entry says "Through optics"
  (`Party-Optics`), and its hold is our own (`IsOwnRestriction`), never a
  scripted moment.
- **Held as the takeover holds V** (`TakeOverControlSystem`, §13.414):
  `NoMovement` and `NoCameraControl` on our V, its third-person body drawn
  (`ActivateTPPRepresentationEvent`), the audio listener on the camera
  (`SetBDCameraListenerOverride`). No save meanwhile, a host's neither
  (`TandemSystem.HoldsOurV`): loaded, it would hold V for good. A save loaded
  mid-look gives the listener back (`WorldGoes`). A camera body of ours
  (`simple_free_camera.ent`, as the watch camera's) sits 0.3 m ahead of the
  partner's eyes (its puppet's head and hit shapes
  behind it), its puppet's head hidden (`TandemSpectate.HeadParts`, and
  `TandemSpectate.HideHeadOf` for the watch camera: every
  morph target mesh that is not the body's, hair and headgear by name,
  research `appearance.md` §13.516; again 4 times a second, for clothes, a
  look or a body that came since; on this game's picture alone).
  `test query optics head`: `hidden N still shown M NAMES`, M the meshes
  drawn that are neither hidden nor the body's by name. Our own look on it and
  the frame: below. A tap of the phone key, or
  F's release, leaves (`TandemLeaveKey`; "Back to your own eyes").
- **The view**: the watched game sends `OpticsView` (protocol 56: the
  active camera as `SceneCamera`, at most 44 bytes, State channel) only while a
  linked player's Activity looks through it: its script offers the active
  camera each frame (`TandemOpticsRules.Submit`: never from a private
  scene nor another world, `optics::Shares`), the endpoint paces it to 30
  a second (`optics::kViewEveryUs`), numbers its streams (a stream starts
  anew after 1 s without a view, its first view a cut) and sends it (stamped with the frame it was seen in, as that V's body and its
  car: sent some milliseconds later) to the
  host, which stamps it and passes it to each player whose Activity names
  the sender and whose link holds (`Endpoint::DeliverOptics`, a guest's
  rate held to 40 a second). The watcher draws it through
  `scene::CameraTrack`, at the moment the partner's body, or the car it sits
  in, is drawn at here (`Runtime::DrawnMomentUs`, `CameraTrack::AtMoment`):
  the delay of those holds the line's transit and jitter, the camera track's
  own (70 ms) did not, so from about 40 ms on the way the picture went on in
  steps, and in a car at speed the eyes and the seat were drawn at two moments
  (`tests/optics_test.cpp`; 2026-12-27, not run in game). A jump of the eyes is
  `optics::EyesJump`'s (a teleport, a car's other camera), no longer a scene's
  cut, which a car over 37 m/s was at every frame; its log has a line as each
  stream begins and one as it ends, with its count
  (`optics: player N's views begin` / `end`; `Optics::Quiet`), never one a
  view. A view lost or late: the eyes go on as they went for 250 ms
  (`optics::kCarryUs`), as the body does, where they look held. The line at the
  end says how smooth the look was (`optics::LookStats`): views lost and late,
  the longest wait, frames past the newest view, frames held, the largest jolt.
  Over a shaped line without the game: "the eyes stay in their head…"
  (`optics_test.cpp`); in game: `pair-optics-line` (2026-12-27: no frame held, jolts of
  20 cm at most on foot and 33 cm in the car). The watched player reads "NAME sees through your optics"
  (`Optics-Watched`) and its end.
- **Ends**: Choice1, `optics::KeepLooking` four times a second (the same
  rules, the partner let go past 220 m, `kLeaveReach`; no view for 3 s,
  `kSilentSeconds`), the session's end, a test reset.
- **Scans and quickhacks**: our scanner and quickhacks are our game's own,
  on the proxies our game shows; their effects go to each NPC's owner
  (`Hacks.reds`, `combat.md`), costs and cooldowns our deck's. No script
  redirects the targeting look-at in a takeover: the engine casts it from
  the active camera, we expect (§13.414). Measured each second while
  looking (`CheckAim`: `optics::FollowsOf`, the look-at against the view's
  ray and our V's eyes'); our V's eyes twice in a row registers `optics own
eyes`. So turned, it finds what we turned to, the partner's head where it was.
  What the game's scripts judge from our V's body is judged from those eyes
  (`Optics.reds`, end; §13.670): the 100 m of a car's four quickhacks, the 25 m of a
  scan of someone in a car. The panel's next target (left, right, the nearest
  as it opens) turns the picture (`gaze::Look::Toward`), not our V's camera.
  The look is a thin ray: 2 cm over a head it finds nothing, as on
  foot, but here the partner turns the head. So the open panel's target
  stays chosen over a gap of 1.5 s (`SeatHacks.reds`
  `ResolveCurrentTarget`, `vehiclecombat::SeatTargetOf`, metres from the
  partner's eyes; not run in game yet), as in its car
  ([`vehicle-combat.md`](vehicle-combat.md), "Quickhacks from the
  passenger's seat"). The quickhack's own range and line of sight are native and
  unmeasured.
- **The partner's own body is no target** while the picture is its eyes':
  the camera stands just ahead of its eyes, yet its puppet came first on the
  look's ray (`GetLookAtObject`, seen in two takes; why was not measured). `Optics.reds` `LeaveOut` takes that puppet alone out of our V's
  look, as the game does a camera's own body (`AddIgnoredLookAtEntity`,
  §13.414), each frame by its entity (a puppet made anew too), from the
  camera live to the look's end; `ResolveCurrentTarget` keeps the scanner's
  word off it as off our ride (`TandemOptics.BodyOf`). Our own eyes find the
  partner, a third player's puppet is found as ever. **Nor is the vehicle it
  sits in** (`LeftOut`, `TheirRide`): the game leaves a driver's car out of the
  driver's look alone, so the glass before those eyes was what our scanner
  found; no panel opens on it. A body made anew under the look (a stuck seat)
  does not end it. Not run in game yet (`pair-optics-move`).
- **The leave key is theirs while our scanner or its panel is up**: F opens the
  panel and runs the chosen hack, a pad's X too (`m_keyTheirs`).
- Not shared: the partner's HUD (its scanner's panels, its mappins): what
  we see tagged is what our own scanner tags in the picture, and the
  partner's tags that reach us anyway over the link (`comms.md`).

## Our own look through their eyes

The user, 2027-01-02: "when seeing through host eyes or other player eyes make
sure to add UI element that shows it, also if guest turn his vision somewhere he
should be allowed to (easier to quick hack through partner eyes)". One way for
both: a partner's optics, and the host's eyes ([`story.md`](story.md),
"Spectating"). Code: `scripts/tandem/Gaze.reds`, core `tandem/gaze.hpp`
(doctests `tests/gaze_test.cpp`). Not run in game.

- **The frame** (`TandemGazeFrame`), from the picture live to its end, a load or
  the session's end: a mark in each corner, "NAME's eyes" at the top
  (`Eyes-Whose`), under it the player's own key back, drawn by the game's own
  key hint (Codeware's `ButtonHintsManager`). None to copy, or one that draws no
  key: its line stays in the hint bar instead. The log: `gaze: frame up: …`
  (the key `in it` or `in the hint bar`), `gaze: frame gone`. The watched player's
  sign is as before (`Optics-Watched`, the story tag).
- **The look** (`gaze::Look`). The picture stays at their head, at their moment.
  Theirs, lean too, until the mouse or the stick turns it; then ours: held in the
  world while they turn, in a vehicle held to the vehicle; all the way round, 80
  degrees up or down (V's own first person's). Left alone 3 s (`kHoldSeconds`) it
  eases back to where they look by then, in 0.7 s (`kBackSeconds`); never while the
  scanner or the quickhack panel is up (the 3 s count from their end), and a turn
  on the way back is ours again. By time, whatever the frame rate.
- **The input**: a listener of our V's on `CameraMouseX`, `CameraMouseY`,
  `CameraX`, `CameraY`, as the camera takeover's. Its values are raw: the
  player's sensitivity and inversion (`/controls/fppcameramouse`,
  `fppcamerapad`, read each second) and the game's scales are applied as V's own
  camera applies them (`gaze::TuneOf`, §13.670); slower through the partner's
  scope. The stick's response curve is not. Our V's own camera is held by
  `NoCameraControl` in both ways, so it does not turn.
- **Said to nobody**: our Activity is where their eyes are, as before.
- **Not in the scene's picture** (`gaze::Allowed`): a cutscene (tier 5), or from
  tier 3 a camera out of the host's head. Theirs at once as one begins.
- Seen with `test query gaze` (`theirs`, `our own YAW PITCH`, `going back`, `off`);
  turned with `optics turn YAW PITCH` and `story spectate turn YAW PITCH`, degrees
  left and up of where it is. Scenarios: `pair-eyes-optics`, `pair-eyes-host`,
  `optics-look`.

## Where the rules live

Every decision above is a function of core `tandem/remote_views.hpp`
(doctests: `tests/remote_views_test.cpp`), asked through
`TandemRemoteRules` (`plugin/src/remote_view_natives.cpp`,
`RemoteViewNatives.reds`; pure, any thread): the script reads the game and
acts. `SortOf` (what our V controls; another player's sort), `ViewOf`,
`Centre` / `CentreOf` (a bubble's centre), `IsOwnRestriction`, `Seated` and
`kRemoteSlot`, `RemoteDriverOf`, `TakenBy`, `RefusedTheirs` (CarTheirs or
CarBusy), `OurOwnCar`, `Changed` (Sample's log lines), `SayUnshared`,
`SayView` (said again each 8 m, `kResendMetres`). Our V is not slowed in a
view (`TimeBubbles::SlowFor`, `apart`). A partner's optics: `tandem/optics.hpp` (`MayLook`,
`KeepLooking`, `KeyOf`, `WatchersOf`, `TargetOf`, `Shares`,
`FollowsOf`) through `TandemOpticsRules`
(`plugin/src/optics_natives.cpp`, `OpticsNatives.reds`). The others' views are read from the plugin's copy of
their activities. Script only: the game's reads, the log and HUD words
(`SortName`, `PartyKey`), the test commands.

## Registered when lesser ([`degradations.md`](degradations.md))

- `held device unshared`: a device the takeover holds that is no sensor
  device (a quest's own device): it has no aim to share.
- `optics own eyes`: through a partner's optics, the targeting look-at
  follows our own V's eyes, not the view: scans and quickhacks reach what
  our V sees.

## Tests

- Core: `tests/remote_views_test.cpp` (every rule above),
  `tests/activity_test.cpp` (what a remote view may say),
  `tests/regions_test.cpp` (links through a view),
  `tests/traffic_regions_test.cpp` (a car driven remotely is its driver's
  game's and stays so), `tests/presence_test.cpp` (the status),
  `tests/protocol_test.cpp`, `tests/referee_test.cpp` (`value.range`:
  a remote view as its game leaves it).
- Core: `tests/devices_test.cpp` (a held device no id names, by its place).
- Core: `tests/optics_test.cpp` (the optics rules; a view to those who look
  alone, paced, through the host, stopped with the look or the link),
  `tests/referee_test.cpp` (`optics.unwatched`, `authority.not-linked`),
  `tests/budget_test.cpp` ("through the host's optics").
- Scripts: `tests/scripts/SeatHacks.reds` `TestOptics*` (the panel's target
  kept, the partner's own body passed, `optics hack`'s target at most 1.5 s
  old and of this view).
- The mock player: `--activity remote` (a camera's view 20 m off its V);
  `--optics-look N` (through player N's eyes; its own view to whoever
  looks; with no state of its own, `--mode idle`, its eyes 2 m from the
  watcher's V, turned to the nearest live NPC it replays within 60 m). The simulated games look through their partner's (`Goal::Optics`).
- Scenarios against the mock player: `optics-look` (both ways),
  `optics-hack` (a quickhack on what the view looks at),
  `optics-walk` (the partner changes clothes and walks); on two games
  `pair-optics-move` (it walks past an enemy we hack by the keys, sprints,
  drives off past 220 m; `test query optics eyes`: the picture's distance from
  its head). In game: `optics
look [NAME]`, `optics off`, `optics report`, `optics turn YAW PITCH`,
  `optics hack [RECORD]`.
- In game: `tools/game.sh cmd remote` (ours and the others'), `remote
camera`, `remote turret` (a sentry, not the police's), `remote car` (`theirs`: only a car another game runs, within 120 m), `remote own` (our summoned car), `remote push SPEED` (ahead, or back when a vehicle or a wall stands ahead and nothing behind), `remote
off`; queries `remote [player N]`, `traffic ID position`.
- Scenarios on two games (`TANDEM_PARTNER`), in this order:
  `pair-remote-camera` (a camera's takeover while scanning),
  `pair-remote-car` (a car driven remotely), `pair-remote-own-car` (a car
  of the partner's own driven remotely), `pair-remote-turret` (a turret's
  takeover), `pair-remote-nest` (a sniper nest's).

## Open

- Through a partner's optics, the look-at was seen on the view's ray (2.51,
  2026-12-21 and 12-23). Measured in no game yet: the scanner and panel
  opened with the keys while looking, the
  quickhack's reach from a far V, the third-person
  body and listener without a takeover object; a key to look in combat
  (the phone is closed then).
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
