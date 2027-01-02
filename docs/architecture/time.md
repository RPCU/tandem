# Pause, slowed and stopped time

## Inside the plugin

- **Pause** (`scripts/tandem/Pause.reds`): the pause menu pauses everyone.
  Our menu opening and closing is caught where vanilla pauses for it (wraps of
  `PauseMenuBackgroundGameController.OnInitialize/OnUninitialize`; the
  death menu shares that background and is skipped) and sent as `Pause`
  (reliable). A menu open as the session begins (Host this game is picked
  in it) is sent on the session's first frame; unknown, it went unsent and
  its test commands went to the still-world path (names-prompt
  2026-12-22). The host stamps the sender, keeps who is paused (late joiners
  get it; a player who leaves is no longer paused) and relays it. While any
  other player is in their pause menu, a game pauses its world as the pause
  menu does (the system requests handler's `PauseGame`, Codeware's
  `GameInstance.GetSystemRequestsHandler`) without opening its own menu,
  shows "NAME paused the game" on screen while the world stands still (a
  note of the party HUD's on the HUD layer, set from `TandemPause.Frame`:
  the notification queue and our tick wait for the world; log `hud: paused
note shown [...]`, to verify in game: `pause`; a notice only with no HUD
  layer to draw on, for it would come up once the world runs again),
  and resumes when nobody is paused. A world already paused by a menu of
  its own player's (V's death screen, a vendor) is left paused at the
  resume: the pause is that menu's (a guest's pause and resume unpaused a
  host's death screen, its world running on with V dead: soak-host,
  2026-12-05). Scripts' delayed tick stands still
  while paused, so the plugin calls `TandemPause.Frame` every frame from
  RED4ext's running game state (`plugin/src/main.cpp`). Not yet verified in
  game (scenario `pause`). A co-op pause has no time limit; while it lasts
  the physics system's command queue is watched (it is not drained while
  the world is paused and overflows past 0xFFFF entries): its growth is
  logged, and near the limit the pause is lifted for a few frames so the
  physics drains it (`plugin/src/engine/physics.cpp`, behind a byte check
  of the 2.50 code; engine facts `research/engine/time.md` §13.100).
- **Slowed time** (`scripts/tandem/Time.reds`, `core/src/timebubble.cpp`):
  each game sends its V's time abilities when they change (`TimeEffect`:
  Sandevistan, Kerenzikov, slow-motion perks, scanning, and the world speed
  the implant asks for; reliable, kept by the host for late joiners, ended
  when a player leaves). Every V with a Sandevistan or Kerenzikov on (or a
  slow-motion perk or implant, or its scanner: below) has a
  **time bubble**: the NPCs within 150 m of it are slowed by its factor, for
  everyone. The host slows its real NPCs with the per-entity dilation
  (`SetIndividualTimeDilation`, the local global factor ignored); guests
  see it through their proxies' motion (same bubbles computed there, same
  core code, but entities tandem's own movement controller drives, proxies
  and puppets, get no per-entity dilation). Membership is sticky until the
  bubble ends; an NPC in several takes the smallest factor; when a bubble
  ends its NPCs go back together. The owner keeps its own single-player
  slow motion, except the host, whose global factor is taken back within
  the frame (re-set at normal speed under the same reason, so the state
  machine carries on) unless `time_host = full`, where the host exempts the
  NPCs it shares instead. It runs from `TandemSystem.Tick` once the world
  plays, never from the plugin's per-frame call: there it crashed the game
  loading a save and froze it right after "playing" (2026-11-18; suspects
  in engine-knowledge §13.42). Scenario `time`.
- **A bubble is centred on what its V sees and acts on**
  ([`remote-views.md`](remote-views.md), 2026-11-28, not run in game): its
  remote view while it has one (a camera's takeover, a turret's, a car
  driven remotely: the view's place in its `Activity`), else its V. A V
  scanning through a camera slows the NPCs around the camera, for
  everyone, and none around its standing body; a partner near its body
  and far from the camera keeps its speed. A V in a remote view is not
  slowed by another V's bubble (what it acts through has no time of its
  own). `time: bubble of player P: N NPC(s), centred
on its remote view|V at X Y Z`.
- **A mod's slow motion is a bubble too** (`Time.reds` `Unexplained`,
  core `TimeBubbles::UnexplainedSlow`, 2026-11-19, not yet run in game;
  scenario `time-mod-slowmo`, through `time other SCALE SECONDS`: a
  dilation under a reason none of ours follows):
  any global slow motion on our V's game that none of the reasons above
  explains (the whole factor clearly below the smallest of theirs) is sent
  as a slow-motion ability (`kTimeSlowMo`) with that factor, so the others
  see a bubble, and our player reads once "A mod slowed time: shared as a
  time bubble around you". The reason cannot be named: the time system's
  natives cannot be wrapped and no script lists the active reasons, so the
  rule needs no list of mods (OverclockOverheat's optional
  `OverclockDilation` asked for it, [`mod-compat.md`](mod-compat.md)). The
  exceptions stay as they were: melee hit stop (`meleeHit`,
  `meleeHitStrong`) and deflect local, menus (`WorldMap`, `VendorStash`,
  `UI_TutorialPopup`, `minigame`, `TimeSkip`, `NetworkBreach`, the TweakDB
  profiles' reasons of `radialMenu`, `hubMenu`, `vehicleRadioMenu`,
  `nanoWireBreach`, `settings`; a shop's or the stash's screen, the
  vendor hub menu, whose 0.05 has no reason scripts can name: while
  `TandemVendors.ScreenUp`, seen in game 2026-11-21), the game's own 0.05
  while it hides its HUD (`TandemPartyHud.GameCovers`: its damage numbers'
  widget hidden; a loading screen's or a fade to black's end, two seconds
  after the HUD hides until it is back, a frame after a save's load or a
  teleport, 3 s at a fast travel's end, no reason scripts can name; all 40
  of a guest's on 2026-12-22 were told as a mod's and shared as a bubble;
  `pair-world` refuses it; a mod's slow motion shared before the HUD hid,
  still at that factor, stays shared through it, core
  `TimeBubbles::CoveredSlow`, `time-mod-slowmo`; a local one over it
  meanwhile ends the share until the HUD is back), the same with a menu
  open (`UI_System.IsInMenu`: character, inventory), in a braindance, on a
  fast travel's trip, and from a skip that moved our clock until that slow
  motion ends (`GamesOwn`: 1 to 8 s with the HUD shown, told as a mod's on
  both games of `pair-seated-handover`, 2026-12-26), photo mode (`PhotoMode`:
  its stop is no bubble, and ends a mod's one while it is on; seen as a
  mod's 2026-12-26: its 0.05 begins a tick before the game says photo mode
  is on, so a slow motion is shared only once it has lasted 0.25 s,
  `Lasting`; script tests, not yet run in game), a ride's skip (`customFFTimeDilation`, a
  speed-up) and our V slowed by another V's bubble (`tandemBubble`) are
  never taken for one. A host cannot take it back (no reason to hold): its
  world stays slowed and the NPCs it shares are exempted, as with
  `time_host = full`. Tests: `tests/timebubble_test.cpp`.
- **Menus** (`Time.reds`; the host's since 2026-11-21, scenario
  `time-menus`; a guest's since 2026-12-24, scenario `pair-guest-menus`, not
  yet run in game). While another player is in the session
  (`TandemTime.SharedWorld`: `OtherPlayers` not empty), no menu, popup or
  screen slows or stops our world, host or guest; alone, they are single
  player's. Every game runs part of the shared world: the people, cars and
  turrets around its V, and its car with whoever rides in it. (A guest's
  menus were left to it while the host ran everyone. Since regions, its map
  stopped the people and cars it ran for everyone, and the partner in its
  car stood on the road; the phone slowed its cars and its own.) What it
  costs: the weapon wheel and the phone give no slow time in a fight, and V
  can be hurt while it reads its map.
  - through a `TimeDilationHelper` profile (the weapon and vehicle wheels,
    the phone and its message popup, the hub menu: inventory, perks,
    crafting, journal; the radio, list popups): the wrap of
    `SetTimeDilationWithProfile` refuses to start it, and its close, as
    vanilla's own `IsMultiplayer()` branch does (the close would restore
    our V's exemption from the global factor to what the refused start
    never saved: our V slowed by its own Sandevistan after the
    weapon wheel); other mods' wraps of it are skipped with it;
  - set by name (`TandemTime.MenuReasons`: the map's `WorldMap`, a shop's,
    the stash's, the ripperdoc's and the wardrobe's `VendorStash`, the
    world's and V's, a tutorial popup's `UI_TutorialPopup`, the breach
    screen's `minigame`, research `coop-time.md` §3.4; and the profiles'
    reasons, for a menu opened before a player joined): unset on the next
    script tick, which runs on real time (`DropMenus`; a frame of it at
    most, logged once a session each). A shop's or the stash's screen
    showed a 0.05 under no reason scripts could name (2026-11-21): if it is
    not one of these, `time: a shop's screen still slows the shared world`
    says so once a screen, and the NPCs shared stay exempted as before. `pair-menu-screens` opens a trunk's
    storage and a shop on each side and measures both worlds (`time speed`,
    which names what slows one): all at full speed, no slow motion on
    (2026-12-24). `pair-menu-texts` does the same with the phone, a shard's
    text and the guest's map (`time screen map|shard|close` opens and closes
    the game's own; `phone open|close`): not yet run in game;
  - a shard's popup (`ShardNotificationController.PauseGameState`, the
    handler's `PauseGame`): lifted for as long as the popup is up, on every
    frame, the world paused too (`TandemPause.LiftShard`), never while the
    pause menu, the death screen or a co-op pause stands. (Unpaused in the
    popup's own call it stopped the reader's world all the same:
    `pair-menu-texts`, 2026-12-24.) In 2.51's scripts only it and the pause
    menu's background call `PauseGame`; photo mode's stop is the engine's
    and stays (`activities.md`).

  A scan is no menu: the scanner sets `focusMode` by itself, not through a
  profile, and the wheels' and the hub's reasons are others (`radial`,
  `hubMenu`, `vehicleRadioMenu` in 2.51's TweakDB), so its bubble holds while
  one of them opens.

  Kept: the time-skip wheel (`TimeSkip`: a skip is asked of
  everyone, `activities.md`) and the breach's dive (`NetworkBreach`: a
  listener waits for its end, `research/coop-time.md` §8 question 6). A
  player in a menu stays in the world and can be hurt; the others see it
  "In a menu" in the party HUD (`Tandem-Party-Menu`) and busy, idling. A
  tutorial popup that stops the game (its settings' `pauseGame`, on the
  game's `UIGameData` blackboard with `Popup_IsShown`, or its stop
  `UI_TutorialPopup` on: `TandemSystem.PopupPauses`) counts as a menu for
  that sign (presence bit `kPresenceMenu`, `Presence.reds`), its stop
  unset as the other menus'; 0.4.0 said none (scenario `time-popup`,
  passed 2026-12-23, the popup faked). Each change says which: `presence: our V in a menu for the
others, by a menu|the popup's stop (UI_TutorialPopup)|the popup's
blackboard (Popup_IsShown, pauseGame)`, `… out of any menu for the
others`. A real popup's close clears both (`OnPopupCloseRequest` sets
  `Popup_IsShown` false, its controller's `OnUninitialize` unsets the stop).
  Tests: `tools/game.sh cmd time menu NAME SECONDS` (`wheel`, `hub`, `map`,
  `stash`, `tutorial`, `breach`: the menu's own slow motion set as the game
  sets it, without the menu; `popup`: a stopping tutorial popup up on the
  blackboard, without its stop; the world speed logged a second in);
  `tools/game.sh cmd time tutorial PATH`: a real one, the game's own
  popup and stop, up until the player's key (`close_tutorial`: C, Escape),
  refused unless `test = on`: the command writes the onscreen `PATH` to
  `Popup_Data` as the quest node does (no video; not by the quest's fact,
  which reaches no popup: `research/engine/story.md` §13.389);
  `test query popup` reads the popup's widget; scenario `time-tutorial`
  (`onscreens/tutorials_new/vehicle_buying`: on screen, the world's speed
  and the host's clock under it, C closes it; passed 2026-12-24); scenario
  `time-menus` (each menu at full speed with the mock player in, and the
  host's clock as the mock player hears it at 8 game seconds a second
  while the map is held; if the clock does not follow the world's slow
  motion, `coop-time.md` §8 question 9, that part proves nothing).

- **No slow time in a session's scanner** (the user, 2027-01-02, against the
  bubble below): the game's state for it never begins
  (`TimeDilationFocusModeDecisions.EnterCondition`, not run in game). What
  follows of a scanner's bubble is for a release before it.
- **The scanner's slow time is a bubble too** (`scripts/tandem/Time.reds`,
  2026-11-19, not yet run in game; the user: "the scanner has a bubble
  slow time too so it's standard"). It was switched off while another V
  was in the session before; now the scanner's own dilation (reason
  `focusMode`) makes a bubble exactly as a Sandevistan's does, through the
  same path: `TimeEffect` with `kTimeScanning`, a bubble ability since
  protocol 7 (`proto::kTimeBubbleAbilities`; `kTimeHacking` beside them, a
  quickhack that uploads, makes none: presence.md, "Eyes"); the same reach
  (`TimeBubbles::kRadius`, 150 m: in single player the scanner slows the
  whole world, as the Sandevistan does, and one reach for every bubble
  keeps the rules one), the same sticky membership, the same slowing of
  the other Vs inside it (`PlayerFactor`).
  - _Its factor_ is the one the game sets, read as it sets it
    (`GetActiveTimeDilation(n"focusMode", true)`) and never changed.
    Nothing in a build changes it: the scanner's slow motion is one
    TweakDB profile, the same for every V, in combat or not, with no stat,
    perk or implant on it (`research/engine/time.md` §13.40). So there is
    no build to scale anything by, and nothing to keep: what the scanner
    gives in single player it gives here.
  - _When_: whenever the game's scanner state slows time, which is only
    while an enemy or a sensor (camera, turret) is in view (its TweakDB
    flag), never while getting in or out of a vehicle nor in a takedown,
    and only while no other dilation is on (another V's bubble on our world
    counts as none: the wrap of `IsTimeDilationActive`). The quickhack panel adds no slow motion of its own:
    picking a quickhack is the same one.
  - _The scanning V_ keeps the scanner's slow motion on its own screen, as
    in single player: a guest always; the host with `time_host = full`
    (the default), its shared NPCs set to the bubble's speed whatever its
    own factor; with `time_host = bubble` the host holds it at normal
    speed under its own reason, as the other abilities, and the bubble
    alone slows the NPCs around it.
  - _The others_ (the user, 2026-12-24: "like other"): everybody in the
    bubble is slowed alike, on foot or in a vehicle, the driver or the
    passenger beside the scanning V too. The NPCs slow, for everyone; the
    other V's own game slows its whole world (`Slowed`, `SlowWorld`: a
    global dilation under our reason `tandemWorld`, as the scanner's own):
    a vehicle has no time of its own (`VehicleObject` is not
    `TimeDilatable`), so its car, its V and the street's cars it runs slow
    together, and the scanning V's game shows them by their own stream. It
    sees the scanning V at that V's own speed. How slow: the scanner's
    world is at 0.03 and its V at 0.1 (`timeSystem.focusModeTimeDilation`,
    2.51), and so are the others' worlds (0.03): a car at 25 m/s goes on at
    0.75 m/s while a V in reach scans. Another speed for them is one
    constant, `TimeBubbles::kOthersInScan`.
    - Never slowed by another's bubble (`Apart`): a V dead or downed, in a
      remote view, in a scene (its lines are the same for all who hear it),
      in another world, on a fast travel or a jump, behind a loading screen
      (`Frame`). A pause menu stops every game and ends no bubble.
    - An ability of our own on: our world has its own slow time, never both;
      two who scan are on an equal footing, a Sandevistan's V is slowed by
      the ratio alone (below).
    - _Its end_: the ability's end is said once, and a game that crashed,
      hung, loads or lost its link says none. A bubble holds only while new
      states of its V keep coming and its game says every 2 s that it is
      still on (`TimeEffect::beat`, read from that game's time system):
      1 s of our running world without the first, or 5 s without the second
      (`sync::BubbleWatch`), and it is off on our game, said in the log
      (`time: player N's bubble ended here: …`). A scan has no longest time:
      the game's scanner sets none while it is held. The session's end,
      our world's end and each tick our world does not play free it too.
    - _Limits_: a game whose own time system stays slow by a fault says that
      it goes on, and its partners stay slowed with it;
      the cars a slowed game runs more than 150 m from the
      scanning V slow as well (its whole world does); the partner's game
      follows the news, about 0.1 s late at each end (25 m/s: 2.5 m); a host
      with `time_host = bubble` slows its V alone, and nothing in a vehicle.
    - _The game's own answers to slow time_, on a slowed game as on the
      scanner's (they ask the time system itself): V's aimed shots use the
      slow-time attack (final.reds 285497), the perk Reflexes_Right_Perk_2_3
      counts it while V blocks (177821), NPC guns fire projectiles.
    - _On world time meanwhile_ (`WorldNow`, `GetSimTime`): what follows the
      world's own events (takedowns, ragdolls, police, loot, shots) and the
      story's systems, 33 times slower as on the scanning V's game: their
      waits end later, never early. On real time, unslowed: the link's
      watches and timeouts, revive's countdown, comms, trade, travel's
      offers. A world at 3 % is not a world that stands still
      (`TandemTime.ScanSlows` in `WorldHeld`).
  - _Slow time cancels slow time, by strength_ (the user, 2026-11-19: "the
    slow time bubble still should be cancelled out by other slow time
    (depending on slowtime power), for example sandevistan or if the other
    player scan too"). A V's scanner is its own ability like a
    Sandevistan, on the host and on a guest alike: each game computes its
    V's `own` and the others' bubbles through one core rule
    (`TimeBubbles::BubbleScale`, native `TimeBubbleScale`), and a V is
    slowed by the strongest other bubble around it divided by its own
    ability's factor, never below that and never sped up
    (`TimeBubbles::PlayerFactor`). The slow is that ratio alone, not the
    product: the scanner and the Sandevistan exempt their own V from their
    global dilation, and ours goes on the player's own factor under its
    own reason (`tandemBubble`), which their states never set or unset.
    The NPCs between two bubbles take the stronger one. With a scanner at
    0.2 (its real factor is not read yet):

    <!-- prettier-ignore -->
    | A | B | A slowed to | B slowed to | NPCs near both |
    | --- | --- | --- | --- | --- |
    | scans (0.2) | nothing | 1 | 0.2 | 0.2 |
    | scans (0.2) | Sandevistan 0.1 | 0.1 / 0.2 = 0.5 | 1 | 0.1 |
    | scans (0.2) | Sandevistan 0.5 | 1 | 0.2 / 0.5 = 0.4 | 0.2 |
    | scans (0.2) | Kerenzikov 0.4 | 1 | 0.2 / 0.4 = 0.5 | 0.2 |
    | scans (0.2) | scans (0.2) | 1 | 1 | 0.2 |

    Locked by `tests/timebubble_test.cpp` (the table) and
    `tests/endpoint_test.cpp` (a host and a guest both scanning, each
    weighing the others' `TimeEffect`s against its own), in game by
    scenario `time-scan`. To read in game: whether a scanner profile that
    slows the player too (`applyTimeDilationToPlayer`) adds its own player
    factor to ours, and how the two combine (`time report` logs what our
    V's speed reads, `GetTimeDilationValue`); and a vanilla clean-up 1 s
    after the scanner closes (`CleanUpTimeDilationEvent`, final.reds
    43307-43318) that sets a player factor of 1 for 0.1 s under no reason,
    which could cut into ours for that long.

  - _Measured for the partner's side_: the log lines
    `time: our scanner's bubble ran N s` (when one ends) and
    `time: our V back to its own speed after N s`; `time report` gives
    this session's scanner bubbles and how long our V was slowed by the
    others' bubbles (by a scanner's alone, too), and the same tally is
    logged when the session ends.
  - _A cue while slowed_ (the user's decision, 2026-11-19: mitigation 6
    below). While another V's bubble slows ours (a scanner's or a
    Sandevistan's, any ability that makes one), our game plays the game's
    own soft slow motion on our V: the Focus perk's full-screen effect
    (`cool_perk_focused_state_fullscreen`) and its enter sound
    (`time_dilation_focused_enter`), and its exit sound
    (`time_dilation_focused_exit`) when we are free again, as the perk
    plays them when it slows time a little (final.reds 542843-542849,
    44513-44514; engine facts `engine/combat.md` §13.75). It starts and
    ends with the factors `TimeSlowing` gives going under 1 and back
    (`Slowed`), so nothing plays when our own ability matches or beats the
    bubble (both scanning), nor dead or downed. Our own Focus or Deadeye reload holding the same effect keeps
    it (never started nor broken by us then). Once a session, a notice
    names whose it is (`TimeBubbles::SlowedBy`: the
    strongest other bubble around us, the nearest of equals): "NAME's
    scanner slows you." (`Time-SlowedScanner`), "NAME's Sandevistan slows
    you." (`Time-SlowedSandevistan`), "NAME's slow motion reaches you."
    (`Time-SlowedOther`), English and French in `Text.reds`. Logged:
    `time: slowed by player P's bubble (abilities A): the game's
slow-motion cue on (…)`, `time: the slow-motion cue off`. Tested in
    `tests/timebubble_test.cpp` (whose bubble; nobody when our own matches)
    and scenario `time-scan` (the cue and notice on a partner's scan, none
    while both scan, one notice a session). To hear and see: that the
    effect is subtle at the scanner's rate of opening.
  - _Tests_: `tools/game.sh cmd time scan SCALE SECONDS` (a dilation as
    the scanner's state sets it, without opening it); the mock player's
    `--scan-at N` (its scanner on for `--sandevistan-for` seconds at
    `--sandevistan-scale`); scenario `time-scan`; the endpoint test keeps
    a scanning scale (`tests/endpoint_test.cpp`).

- **Timers** (`TandemClock`, `System.reds`, 2026-11-21, not yet run in
  game). Two clocks: real time (engine time), what a player waits through,
  and the world's (sim time), which slow motion stretches (a menu, the
  scanner's bubble, a time bubble: a shop's screen made commands 20× slow)
  and a loading screen stops. `TandemSystem`'s `Now()` is real time and
  feeds the ticks: revive (the 300 s cooldown, the 120 s wait for a lost
  host), trade's lapses, comms (the 15 s link request, a partner's upload
  bar), activities (the skip-time prompt, as core's `kSkipAnswerUs`),
  travel's 15 s offer (as its notice), hacks' uploads, breaches, stealth's
  samples, the street, vehicles, the radio, presence, the test reset; and
  `Interact.reds`'s 3 s wait for the host's answer. On the world's time
  (`WorldNow()`): the "playing" check (two seconds of the world running
  after the loading screen), takedowns (their waits are the animations'),
  the police's dispatch, the world's clock and weather (`World.reds`: 8
  game seconds a world second), a fast travel's waits (`Travel.reds`: 60 s
  to land, 30 s for the loading screen's end, 1.5 s after it). With clocks
  of their own on world time: a stealth noise's rate, a turret's shot
  (`TandemFireAt`: `AIWeapon.Fire` takes sim time), the ragdoll delays
  (the delay system's), the story's systems (scenes, restrictions,
  spectating), loot's bag binding, markers, the bodies' donors. A field is
  only compared with the clock that set it (the metro's reattach time,
  `Transit.reds`, was sim time against `TandemSystem`'s).
  A step between two moments (a velocity, a frame's move) is never a
  difference of `Now()` or `WorldNow()`: they are floats, and at 74 000 s
  of a save's world time a float steps by 1/128 s (1/64 past 131 072 s),
  so a frame at 30 fps read 0.031 or 0.039 s in turn and a car copy's
  velocity came out 12 % off every other frame (2026-12-23). The exact
  clocks: `TandemClock.WorldSeconds` and `RealSeconds` (doubles, from
  `EngineTime.ToDouble`), a step `TandemClock.Between(then, now)`, and
  `TandemSystem.FrameSeconds()` / `RealFrameSeconds()`, the steps since the
  last tick, read once as it starts. MoveBody (`TandemMoved.atExact`) and
  the ride watch take their steps from them, and every other step, speed
  and cadence under a second: our V's velocity sent (`SampleLocal`), the
  partners' steps heard (`Presence.reds`), props' and throws' velocities,
  the curtain's fade, revive's speeds, the street's car speeds, the 30 and
  20 a second sends (`Summons`, `Wheels`, `Time`'s bubbles), the pilot's
  speed, the world-still watch (`WatchStill`: a float world clock past
  262 144 s read still one tick in five). `clocks:check` refuses a new
  float step (below); `tests/scripts/Clocks.reds` runs the steps and our V's
  velocity at 75 000 and 300 000 s. Timers of a second or more, and a
  difference that only feeds a coarse bar (a game-clock jump of 300 s, a
  weather's blend), stay on the floats with a `// steps:` reason.
- **A world that stands still** (`System.reds` `WatchStill`, core's
  `sessionrules::StillFor` and `StillNews`; 2026-12-22, not run in game):
  in a session, our tick running (40 a second) while the world's time does
  not move, with no menu over it (the pause menu, ours or a partner's,
  `IsGamePaused`; any other, `UI_System.IsInMenu`; a tutorial popup,
  `UIGameData.Popup_IsShown` or its own stop `UI_TutorialPopup`: the
  player's own pause, said as a fault after 15 s in a new V's first
  minute, coop-new-guest 2026-12-23; still once it is gone, a fault
  again). The others are not paused by a popup (the pause menu's
  `SendPaused` pauses everyone, not only shows it). A loading screen or a
  pause stops our tick as well: its gap counts 0.5 s at most. A world
  slowed under 5% of real time counts as standing. pair-listen-host and
  pair-listen-npc, 2026-12-22: a guest joined while its world's time stood,
  "playing" (two seconds of world time) never came, and its arrival said
  `to Nova once our V is free to go`, then nothing for 90 s. Each step
  is compared only with its own clock (real with real, world with world).
  - After 5 s it is logged: `world: our world's time stands still for 5 s
while we tick, no loading screen or menu over it (WHY; time paused …,
dilation …, scene tier …): what waits for it waits[, playing not
reached]`.
  - After 15 s every player is told through the registry: `world stopped`
    (the time system paused or slowed to nothing, not by a menu) or `world
still` (the game says nothing of why). Before "playing" the registry's
    notices are shown too (`TandemDegradedSay.Tick`, otherwise once
    playing).
  - The arrival waits in words: `arrival: waiting (our world stands still:
WHY)`, said before "playing" too (`Travel.StillTick`). Its 90 s give-up
    does not count meanwhile, as behind a loading screen.
  - At 5 s, stopped, a shop's screen's stop still on (`VendorStash`: a
    screen taken from view without its close, a ripperdoc's in
    pair-listen-guest 2026-12-22, research time.md §13.442): the screen's
    close asked if one is bound and the stop unset by hand, `menu stop
left` said (`Time.reds` `GiveBackMenuStop`). Before it, no move of ours
    goes under such a screen ([`travel.md`](travel.md), "Screens over the
    world").
  - Once the world's time moves: `world: our world runs again after N s
standing still`, the registry's entry over ("Back to normal"), and what
    waited goes on by itself: "playing", then the arrival as usual.
  - What waits for "playing" (`m_playing`), each silent before this watch:
    the arrival, offers, regroups and fast travel (`Travel`); NPCs and
    their proxies, stealth, hacks and breaches (shared hacks only queued),
    takedowns, revive, devices (their ticks get no player), the street
    (traffic, lights, police, trespass, wheels), puppet checks, presence,
    summons, transit, elsewhere (no player), the radio, paint, poses,
    activities, comms, optics, slowed time, other mods' reports, trade,
    the phone's rows, vendors, prompts, the shared pause menu's readiness
    (`TandemPause.SetReady`), the join code on screen and the join's watch
    (`ShowCode`, `WatchJoin`), checkpoints (`CheckpointBlocker`: "not
    playing yet"), the registry's notices, and the story's own systems
    (`Story.reds`, its own `TandemStory.Playing` on world time).

## Open problems

- **What the partner lives with when a V scans.** The scanner is opened
  far more often than a Sandevistan: every quickhack, every look at an
  enemy's weak points, every camera spotted. A partner within 150 m with
  no ability of their own is slowed with the NPCs each time, for as long
  as the scanner shows an enemy or a sensor. Against the enemies nothing
  changes (both slow together), but in real time the partner's own V
  feels sluggish while the netrunner moves at full speed, and the fight
  takes longer for them.
  Estimate, to replace by the logs' tallies: a quickhacking V keeps the
  scanner open about 1 to 3 s per quickhack and 5 to 15 quickhacks per
  fight, so 10 to 40 s of a 60 to 120 s fight, roughly 15 to 40 % of it.
  A partner in the same fight spends that share at the scanner's factor
  (not read yet: the first scan logs it). At a factor of 0.1 and 30 %
  that is about 27 % of the partner's real time lost to slow motion; a
  partner out of the 150 m or scanning too loses none.
  **Decided by the user 2026-11-19: the bubble as built, plus the cue
  (6, built)**; if a partner finds it intrusive, 1 comes before any
  mitigation that hands out free slow motion (2, 3, 4). The mitigations
  weighed:
  1. a smaller reach for the scanner's bubble only (say 40 m): a partner
     fighting the same group still shares it, one elsewhere is untouched;
     NPCs beyond it keep their speed on the host;
  2. the scanner's bubble slows the NPCs only, never another V: the
     partner keeps full speed, but gets the scanner's slow motion on the
     enemies for free, which single player never gives them;
  3. a V in combat (or aiming, or shooting) is not slowed by a scanner's
     bubble: the same as 2 in a fight;
  4. a softer factor for the other Vs than for the NPCs (half as slow,
     say): less sluggish, and a smaller edge on the enemies than 2;
  5. a time limit per opening (say 3 s): after it the scanner works in
     real time for its owner, as with the bubble off; the netrunner loses
     some of single player's comfort;
  6. a cue on the partner's screen while a scanner slows them (a sound, a
     screen effect), so being slowed reads as "my partner is scanning";
     polish whatever else is chosen (no native one exists, below).
     **Built** (2026-11-19): the Focus perk's own screen effect and sounds,
     and one notice a session (_A cue while slowed_, above).

- **The pause menu pauses everyone; nothing else does.** The pause menu
  (settings, save/load, quit) stops the world, the NPCs and every V
  together for every player, each seeing who paused it, until nobody is in
  it. Every other menu that stops time in solo play (inventory, perks and
  attributes, cyberware, crafting, map, journal, messages, shards,
  wardrobe, vendors) does **not** pause in co-op: the others keep playing
  while one levels perks or changes weapons, as in other co-op games. The
  player in such a menu stays in the world, vulnerable, and the others see
  them standing there ("In a menu" in the party HUD, and the same words
  under their nameplate up close, whatever `nameplates` says: core
  `presence::StandingSignOpacity`, for a remote view too; log `hud: player
N's sign shown [In a menu]`).
  Scanning slow-motion, braindances and the like follow their own notes.
  Done (2026-11-18, to verify in game with scenario `pause`): the pause
  menu, see Inside the plugin. (`World.timePaused` still carries only the
  host's own time-system state.) Done (2026-11-21, not yet run in game,
  scenario `time-menus`): the host's menus slow nothing while another
  player is in the session; since 2026-12-24 a guest's neither (Inside the
  plugin, Menus).
- **Slowed and stopped time.** The single-player game bends time for one V,
  who in a shared world is not alone. Everything that does it needs a
  deliberate co-op rule:
  - _time dilation_: Sandevistan, Kerenzikov, scanning with the Kiroshi
    optics (and perks that slow time while scanning or aiming), slow-motion
    finishers, quickhack breach timers, dodge/slide slow-mo;
  - _another timeline_: braindances (the player is in a recording, not in the
    world), Johnny flashbacks, the Relic sequences;
  - _skipped time_: sleeping, waiting, fast travel, phone-call time skips
    (done for the wheel, beds and the host's story: asked of everyone,
    `activities.md`);
  - _stopped time_: the pause menu, inventory, map, character and perk
    screens, crafting, the wardrobe, photo mode, tutorials and popups —
    single-player pauses the whole world for all of them.

  Done (2026-11-18; unit tests in `tests/timebubble_test.cpp`): the rule per
  mechanism, in `scripts/tandem/Time.reds`. In game: the Sandevistan's
  bubble (scenario `time`, passed 2026-12-22); the other mechanisms have
  not run unless `coverage.md` says so.
  - _Sandevistan, Kerenzikov_: a **time bubble** around the V using it
    (Inside the plugin). The shared world slows only where it matters, the
    enemies around that V, really and for everyone, so the ability keeps
    both its purposes: more actions per enemy action, and more real time
    to aim. Its hits go to the host at real time, as always. The host
    cannot slow only its view of its own NPCs (the time system has global,
    local-player and per-entity scopes, no render-only one:
    `research/engine-knowledge.md` §13.42), so as the user it keeps its
    world at normal speed and its bubble does the slowing (default), or
    with `time_host = full` keeps the whole slow motion and exempts what
    it shares (experimental: its projectiles, physics and clock still
    slow). Kerenzikov is the same, shorter; its V keeps its own player
    factor.
  - _What the others see_: the NPCs around that V slow down; the V itself
    moves at its normal speed among them (never slowed, nor sped up), with
    the implant's effect played on its puppet (effect name to confirm in
    game). Two Vs in a Sandevistan at once: one bubble each, an NPC in
    both takes the stronger factor; each sees the NPCs slowed and the
    other V at normal speed; when one ends, its NPCs go back unless the
    other's bubble holds them.
  - _Scanner and quickhack panel, Focus, Deadeye's reload, Berserk, melee
    hit stop, deflect_: local only, no bubble (Focus and Deadeye's reload
    since made bubbles, below; the scanner on 2026-11-19, Inside the
    plugin). A guest keeps them on its
    screen; the host drops their world part. Others see the V as it is
    (standing, scanning). The Relic's Gorilla Arms one-punch slow motion
    is a deflect: the puncher's alone (a guest's mark on the host's NPC
    would slow the host's V; the host drops it, `research/coop-perks.md`
    §4).
  - _Second chance_ (its dilation is in TweakDB, reason unknown): any
    other dilation left on the host is logged to find it.
  - Breach timers and network dive (2026-12-20, read in the 2.51 scripts):
    the breach screen's `minigame` dilation (0) is a menu's (below,
    "Menus"): dropped while another player is in the session,
    so its timer runs on real time and the world on. The dive's `NetworkBreach` (set
    natively when V jacks in, unset with its ease-out at the minigame's end,
    `ScriptedPuppet.OnAccessPointMiniGameStatus`; a `BreachViewTimeListener`
    waits for it to end, `coop-time.md` §8 question 6) is kept, never held
    or unset, and the NPCs the host shares are exempted from it meanwhile
    (`TandemTime.Apply`, as with `time_host = full`): the others see them at
    full speed.

  Since then (2026-11-18, same state: not yet run in game):
  - _Perks and implants that slow time_ (Focus, Deadeye's reload, and
    every `SetTimeDilationEffector`: Reflex Tuner, Synaptic Accelerator,
    second chance) make a bubble with their own factor too, so they keep
    their purpose; only the scanner, hit stop and deflect stay local (the
    scanner: a bubble since 2026-11-19).
    Everything tied to slowed time was read for what still holds for its
    user (`research/coop-perks.md` §5.1a): nothing of the game's is
    changed, the user's own checks see what single player shows.
  - _A bubble slows the other Vs in it_: each game slows its own V (the
    player's own time factor, as Kerenzikov gives it; the per-entity
    dilation if that one counts as an active dilation) by the strongest
    bubble around it that is not its own, divided by its own ability's
    factor. No ability: as slow as the NPCs, the owner looks very fast.
    The same or a stronger ability: not slowed, in the bubble on an equal
    footing. A weaker one: slowed by the ratio. Eased in and out with
    Kerenzikov's curves. Nothing new on the wire: every game has the
    `TimeEffect`s and where each V is. Decided: a slowed V's shots and
    hits need nothing more (its game slows them); a V dead
    or downed is not slowed; three bubbles: the strongest; host in a
    guest's bubble and the reverse are the same rule; the factor is
    always given back when the session or the world ends. Vanilla never
    slows V from outside, so no cue of its own exists: the game's soft
    slow motion is played while slowed (_A cue while slowed_, above). Not
    sticky, with a margin: a V already slowed stays in the bubble
    `TimeBubbles::kMargin` (15 m) past its edge (`PlayerFactor`'s
    `inside`), so one walking along it does not flicker between speeds.

  And then (2026-11-18, the user: unchanged for the ability's user):
  - the host keeps the game's own global dilation too (`time_host = full`
    is the default), so its fire rate, duration, effects and sound are
    single player's; the NPCs it shares get their bubble's speed whatever
    its own factor, and its NPC updates go out on real time;
  - a bubble reaches 150 m (every NPC a game shows), a V leaves it 15 m
    farther out than it enters;
  - the scanner's slow motion is off while another V is in the session
    (until 2026-11-19: since then a bubble, Inside the plugin);
  - a slowed NPC's bullets fly at its speed (per-entity dilation on the
    projectile, and the game's own projectile attack chosen for it where
    no dilation is active);
  - **NPC shots at a guest are simulated by that guest's game**
    (`scripts/tandem/Shots.reds`, authority row "NPC shots at a V"),
    because dodging bullets under slow motion only feels like single
    player if the game that draws the bullet decides the hit. The host's
    NPC still decides to fire (when, at whom, weapon, attack, its
    time-between-hits coefficient) and sends `NpcShotAt` to that guest
    only, from the one `AIWeapon.Fire` wrap that also sends the cosmetic
    `NpcShot` (`NpcAnims.reds`) to every other guest: the target guest is
    left out of the cosmetic one (its proxy fires for real, the endpoint
    pairs the two). The host still fires for its own view, but its hit on
    the puppet is dropped. The guest's game fires the shot from its proxy
    of the NPC at its own V (the player-side miss rules, the weapon's
    spread, a slow projectile under a bubble or its own Sandevistan),
    decides the hit and applies it through its own pipeline (attacker
    side from the proxy, which has the NPC's record and weapon and plays
    at the host's difficulty; the proxy turns hostile to our V when it
    fires at it, so the hit is not dropped as friendly fire); a hit is
    told to everyone as any hit our V takes (`HitTaken`, `presence.md`)
    and every game plays the hit reaction on the puppet. The shot reaches the guest about RTT/2 late: its projectile
    runs faster for 0.25 s to catch up (`TimeBubbles::ShotCatchUp`), so
    the guest dodges against the host's timeline. Melee, explosions and
    NPCs the guest has no proxy of stay the host's (`PlayerHit`). Cheating
    is out of scope (co-op among friends: a guest's game could ignore
    hits). Whether a shot may land is the host's: the game's own time
    between hits, run on the host on the guest's puppet from the NPC's
    real line of sight, sent as `tbh` 0 (v8; any other value: aimed to
    miss). The guest's proxy has its senses off, its line of sight reads 0
    and the guest's own decision missed every shot (2026-11-21: 0 of 10).
    The host decides it by a player's rules (`TandemShouldHitAsPlayer`,
    `ShouldBeHit`'s terms): a puppet is no player to the game, which gave
    it no group coefficient (several shooters hit one V less often each),
    no cover coefficient and an NPC record's base coefficient and
    difficulty package; here they are the host's V's, logged once. Its
    line of sight: the engine keeps none to a puppet shot from the open
    (its senses' trace is for a player-controlled target only), so the
    NPC's own sight of the puppet stands in, counted as the engine counts
    V's (`TandemShots.SightOf`, research §13.440). A
    smart gun's round the host's AI tracks (`shouldTrackTarget`, v13
    `kShotAtTracked`) is fired guided from the proxy, homing on one of the
    guest's V's targeting components. Scenarios `npcs-shoot-guest` (the
    mock host lets every other one land), `npcs-shoot-guest-smart` and
    `npcs-shoot-puppet`, all passed 2026-12-22;
  - a guest's lethal hit kills the proxy at once, so kill extensions fire
    as in single player; the host's word reconciles;
  - an enemy answering with its own Sandevistan is left out of bubbles
    while its AI does so.

  To verify in game: the bubble NPCs slow on host and guest alike, that a
  factor of 1.0 keeps Sandevistan going on the host (else 0.999 is used),
  the effect on the puppet, the projectile bullets of NPCs while a held
  dilation is active, and how a guest's proxies look under its own slow
  motion.

  Direction to start from: the world (host) never slows or stops for one
  player. A V's own time effects are local to that player's game and seen by
  the others as what they are (that V moving very fast, or scanning); the
  rest of the world keeps running on the host's clock, with a co-op stand-in
  for what the effect gives the player (for example, Sandevistan speeds that
  V up for everyone instead of slowing everyone else). Menus don't pause a
  co-op world. Story moments that move everyone (braindances, flashbacks,
  time skips) follow the host, with the guests brought along. Every effect
  must be listed, decided and tested; the authority table gets a row for
  each.
