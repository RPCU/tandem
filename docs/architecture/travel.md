# Fast travel together and regions

## Inside the plugin

- **Fast travel together** (`scripts/tandem/Travel.reds`, milestone 4):
  no tether. When our V arrives from a fast travel (seen where vanilla
  performs it, a wrap of `FastTravelSystem.PerformFastTravel`; arrived
  once V has jumped, the fast travel's loading screen has ended
  (`FastTRavelSystem.FastTravelLoadingScreenFinished`, the signal vanilla's
  own autosave waits for; 30 s at most) and the world has run 1.5 s after
  it), the others get `Regroup` (reason fast travel, the point's record and
  marker node, where we stand; the host stamps the sender and delivers it
  to whom it is for). An offer shows the game's way: the HUD's on-screen
  message ("NAME fast travelled to POINT") and an input hint on the phone
  key, the one that answers a holocall ("Join NAME"); a press joins, it
  lapses after 15 s, and the sender is told of an answer (`RegroupAnswer`:
  "NAME is on the way" / "NAME stays where they are"); one who asked a player
  from the phone and heard nothing 2 s past that is told so (`TellNoAnswer`,
  "NAME didn't answer"). One that comes under a full screen of ours (a shop,
  the map) is shown once that closes, its 15 s from then, for two minutes
  (`ShowOnceFree`; 2026-12-26, not run in game). Not shown to a
  player already within 60 m. Joining goes the game's way: our own fast
  travel to the same point when we know it (`PerformFastTravelRequest`: its
  loading screen and streaming); else vanilla's steps to that point's
  marker (`TeleportToNode`, `NotifyFastTravelStart`) without adding the
  point to our map; else (2026-11-27, not yet run in game), more than
  40 m away, straight to 2 m behind them, facing their way, **behind the
  fast travel's loading screen** (`HiddenJoin`: the arrival's
  `TeleportHidden`, one move; before, a fast travel to our point nearest
  to them within 1.5 km, then a visible hop of up to 150 m); within 40 m
  the hop alone. The last metres after a loading screen are a hop too,
  behind another loading screen when they walked on more than 40 m
  (scenario `regroup-hidden`). The game's fast travel locks block joining
  too: a moment's (`InCombat`, `InVehicle`, `PreventionSystem`, the
  phone's `PhoneCall_Restriction`) always, a quest's unless it is a frozen
  guest's own, which no quest of its runs to lift in the session
  (`story::JoinHeldBy`, `FastTravelSystem.TandemJoinLock`; 2026-12-14, not
  run in game; scenario `regroup-own-lock`). A press under such a lock says
  which ("Get out of the vehicle first, then join NAME", a fight, the police:
  `HeldKey`), answers nothing and leaves the offer up for the rest of its 15 s
  (2026-12-26, not run in game). A V held by a workspot (a
  stool, a bench, a bed; not a vehicle's seat) waits to get up: the join
  is answered, `Travel-GetUp` said, and it goes once V is up, within two
  minutes (`WaitedOut`; its player still in the session)
  (`TandemTravel.Seated`, `JoinWhenFree`; the arrival waits too, `in a
workspot`). Teleported from the seat, V landed still in its workspot
  and could not walk (a test teleport off the barman's stool,
  pair-vendors-apart 2026-12-22). An accepted offer's case passed in game
  (`pair-regroup-seated`, 2026-12-23); being taken along seated goes the
  same way (`pair-along-seated`, not run). The regroup action: a player's marker
  on the world map, held like a fast travel point ("Join NAME"), joins them
  the same way, within the limits of a chosen join (below); so does the player's "Join NAME" row in the game's phone,
  and its "Ask NAME to join you" is an offer of reason 1 (asked) to that
  player alone ([`comms.md`](comms.md), "The phone"; scenario
  `phone-regroup`, not run in game yet). API for the story work:
  `TandemTravel.OfferRegroup(game, player, reason, label)` (reason 2: a
  story scene; `label` its title) and
  `TandemTravel.RegroupTo(game, player)` (the story's join offer takes it:
  `story.md`, _Scenes_). Every fast travel tandem starts
  asks for the fast travel loading screen first, as the world map does
  (`inkSetNextLoadingScreenEvent`, type `FastTravel`), and nothing moves V
  (no hop) before that loading screen has ended: in game (2026-11-19) a
  travel started from gameplay without it left the screen black for good
  after its loading screen, the game running on behind it. The log says
  `travel: screen restored` on arrival (`still black?` when no end of the
  loading screen came). The host's world stays coherent when the host
  travels away from a guest: the guest keeps playing; the host's NPCs
  around the old place go (`NpcGone`, out of range) and new ones are shared
  around the host. In game (2026-11-19): offers both ways and declines
  work; the black screen above is fixed in the scripts, to run again
  (scenarios `travel`, `regroup`; `tools/game.sh cmd travel`,
  `regroup [PLAYER]`, `regroup accept|decline|offer`).
- **A hidden travel of 120 m or less** (`LoadedMetres`) goes behind our own
  black (`MoveInTheDark`, 0.5.7, not run in game; "The glitch", below): a guest's Join 49 m off got
  no loading screen and the fast travel's black stayed (2027-01-01).
- **A join has no limits** (the user, 2027-01-01: "too useful"; those of
  2026-12-26, a fight, guards, the police, 3 minutes, are gone; core's
  `travel::HowToJoin` is asked no more; not run in game; scenario
  `pair-join-limits`): the phone's row, the map's marker, an offer accepted go
  to them at once, whatever either V is in. Two things wait, being our V's body:
  a seat (it goes once out of it, 2 minutes at most) and a screen over our world.
  Out of a vehicle V is put at once (`OutOfVehicle`, 2027-01-02, for the arrival
  too, a second after the world is up; not run in game); one that keeps it is left
  to the player, in words. Under a lock of the game's fast travel the join goes by our own
  hidden travel, never by `PerformFastTravelRequest`.
- **A door the host's story shuts by us** (`TandemDevices.ShutIn`: locked by its
  word within 40 m, unlocked in our own save), the host 15 m off: its Join is
  offered on the key, once a lock (`WatchDoors`, reason 4, ours alone; 0.5.7,
  not run in game).
- **Taken somewhere else** (`Travel.reds` `WatchJump`, 2026-11-21, not yet
  run in game; scenario `regroup-jump`): the host's V moved more than 50 m
  in a moment (beyond 100 m a second of the world's time) with nothing to
  explain it is a quest's teleport or fade. Explained: a fast travel or a
  regroup of ours, a move we expect (a test's teleport, a race's grid, the
  test commands': `TandemTravel.ExpectMove`), a vehicle or a ride, our V
  down or just up (a respawn), the host's moment (the guests beside it
  watch it, `story.md`), an offer of ours in the last 15 s. A far
  move brings a loading screen, behind which our scripts stand still (16 s,
  `pair-along-line` 2026-12-24, the guest beside a body "Loading" all that
  time): the net thread offers it as that screen shows (`travel::TakenFar`,
  core `jump.hpp`), 1 to 2 s after the move. With no loading screen, or our V
  standing 100 m and more from what was said, once V has
  stood there a second of the world's time, the others get `Regroup`
  reason 3 ("NAME was taken somewhere else"), shown to the far ones only
  (`tools/game.sh cmd regroup jump X Y Z`: such a teleport). **A guest that
  stood beside the host** (grouped, within 40 m in the last 8 s:
  `NoteBeside`) is not asked: it goes along at once (`TakenAlong`, the
  user's rule of 2026-11-21: shared play resumes with no prompt; once
  there, one line says why, "The story took NAME elsewhere, and you with
  them", 2026-12-24, not run: scenario `pair-along-line`), the
  join's usual way with every move behind the fast travel's loading
  screen, any hop over 4 m too (2026-11-27: no black of our own,
  `Curtain.reds`, before it any more); the game's fast
  travel locks, or a story gate between the two (`StoryWorld.reds`), keep
  the offer as before. The rule: `travel::GoesAlong`. While the host loads, its
  game does not know its side of a gate yet: with one our story keeps closed
  and the host's does not, the guest waits for its screen's end (`HeldAlong`;
  still loading after 60 s: offered, not followed). Taken on meanwhile: the
  guest goes to the second place, asked nothing; with such a gate perhaps
  between while it is already on its way, it ends the first way and is offered
  the second there. Our line (`Travel-Along`) comes 1.5 s after the last
  loading screen. The host gone meanwhile: all of it forgotten, our V home by
  the leave's own rules (`StoryWorld.reds` `Leave`). Not yet run in game (by hand: the mock player sends
  no reason 3).

- **The arrival** (`Travel.reds` `ArriveBeside`, 2026-11-21, not yet run
  in game; scenarios `coop-arrive`, `coop-arrive-load`): a join the co-op
  menu chose (`coop-menu.md`, New co-op game) was the player's yes. At its
  first welcome our V waits until it is free to go (not in a scene of tier
  3 and up, a vehicle, or down; after 3 s the player is told what for,
  `TellArrivalWait`; 90 s at most, then "Joined NAME's session. To go to
  them: your phone, NAME, Join"), then goes 2 m behind the host **behind the fast
  travel's loading screen** (`TeleportHidden`: what `PerformFastTravel`
  does, gameplay restrictions off and `NotifyFastTravelStart`, around a
  plain teleport to the spot: no fast travel point needed), whatever the
  distance; within 60 m it stays. Our own fast travel locks do not hold it
  (our story's, held in the session). After the loading screen, within
  30 m of the host it stays where it landed (no visible hop), else the last
  metres as a regroup's. One notice: "Joined NAME's session". No
  `RegroupAnswer`: the host already hears "NAME joined the session".
  Into the host's moment (`story::Arrival`, story-coop.md decision 6,
  2026-12-19, not run; scenarios `coop-arrive-moment`,
  `coop-arrive-cutscene`): the spot is decided before the jump; a scene
  of tier 2 and up staged within 20 m of the host puts our V at its edge
  (`scene::WatchSpot` from the spot behind the host: beside it, out of its
  line of sight, facing the actors), in the moment from its own eyes; a
  moment only the host's view shows (tier 5, `kStoryWatch`, with
  `spectate` on) closes the curtain on the first tick after the loading
  screen's end, and the watch (`Spectate.reds`) starts behind it.
- **Seen arriving** (`PuppetDriving.reds` `SnapPuppet`, 2026-11-27, not yet run
  in game; scenario `arrival-fade`): a partner's puppet whose body is put
  more than 25 m from where it was (a join's arrival, a fast travel, a
  regroup, a respawn) is hidden for the jump (`TandemVisibility` reason
  `arrival`) and fades in at its new place 0.4 s later over 0.8 s, with
  the animation system's fade, both under the glitch below.
  Not while we watch the host's view (`Spectate.reds`). Log: `player N:
arriving from M m away: hidden for the jump`, then `arrived, faded in`.
- **The glitch** (`Glitch.reds`; the user, 2027-01-02: "a little animation
  glitch maybe like Johnny appear"; not run in game; scenario
  `travel-glitch`): a player that goes to another (a join, an arrival,
  brought along, a regroup, a respawn) is seen to go and to come as Johnny
  Silverhand does. Only the game's own effects (research `presence.md`
  §13.665); nothing is sent, a jump is read from the player's own place.
  - **The others**, in the tick of the jump: Johnny's teleport effect
    (`johnny_teleport_start.effect`, 0.17 s, with its sound) where the body
    stood, the body hidden. 0.4 s later, where it came:
    `johnny_teleport_end.effect` and `johnny_appear_glitch` on the body
    (its loop broken after 0.5 s, off after 1 s), the body shown 0.06 s
    into it. A body built there later (its old one streamed out, a joiner's
    first) is shown with the same.
  - **The one who goes**: `fast_travel_glitch` on its own screen, the one the
    game's scenes lay over their cuts, as it goes and again once the
    loading screen is over; it ends by itself (1.3 s), never cut: cut while the
    world hitched, its last strength stayed on the picture for a whole ride
    (2027-01-02). None as we go to a host in its quest, whose eyes may be ours the
    next second: our black alone. Within the loaded world once, over
    our own black (`MoveInTheDark`), which lifts once the landing's guard
    is over: 0.3 s at least, 1 s at most (was 1 s, then 0.5 s to lift).
    No status effect, no camera, no control taken.
  - **When** (core `puppets::PutThere`, `JumpOf`,
    `GlitchOnScreen`): the player's own word jumped 8 m and more, faster
    than 60 m/s. Else as before (hidden and faded in past 25 m, nothing
    within): our own correction of a body, our V in a cinematic (tier 3 and
    up), a body hidden here. A guest its quest's people do not see
    shows to the players all the same. None while we watch another's view, nor on our screen
    as an arrival lands in a moment only the host's view shows.
  - To look at it: `tools/game.sh cmd glitch partner` (gone, then back) and
    `glitch ours`; with an effect's name after either, that one
    (`johnny_sickness_teleport`, `teleport`); `glitch off NAME`.
- **Landing** (`Landing.reds`, the rule core's `landing::Guard`; the hold
  until the ground is there 2026-12-23, not run in game): a teleport
  of ours, behind the fast travel's loading screen or not, puts V on the
  spot before what it stands on is there, and that loading screen does not
  wait for it. From far off V fell through the world until the game's
  rescue put it back where it had last stood: the arrival 100 m under the
  host (coop-arrive-load 2026-11-21), the way back from Cerberus's
  killroom to -101 (boss-cerberus 2026-12-21), the test teleport command
  at 1080p with the crowd at High (call 2026-12-23: put back once 6.7 s
  after the teleport, fell again; every `landing lost` since 0.4.0 was
  that command's, which had no hold). What it stands on can also
  be a body of our world not there yet: a lift's cabin our copy has at
  another floor or has not placed, a platform or a train that moved on
  (pair-devices-lift-paused 2026-12-22: the partner sent beside our V in a
  cabin 26.7 m up fell 44 m down its shaft, "very hard landing").
  - **The hold**, every guarded teleport: until the spot's ground is
    there, V dropped more than 2.5 m under it (falling, within 10 m of it)
    is put back at once, never falling far enough to hurt, as often as it
    takes. Beside a partner, the spot moves with that partner (its cabin,
    its platform). First line: `landing: nothing under the spot of WHY yet
(our V dropped to Z): held there until its ground comes`.
  - **The ground is there** when a trace down the static collision under
    the spot (`TandemLanding.Ground`, from 0.5 m over it to 500 m under
    it, once a tick and only while `LandingWantsGround`) finds: for a spot
    that stands on something (a floor of ours; a partner on the ground,
    carried or down, `landing::StandsOn`), a floor within 3 m under it;
    for a spot that may be in the air (the test teleport command, a
    partner in the air), any ground within 500 m, and V falls to it, its
    own fall; either, water on the way down (`AIScriptUtils.GetWaterLevel`
    over the floor found), and V falls in. The trace sees the world's
    static collision (streets, terrain, buildings' floors, the water's
    bed), not a lift's cabin, a moving platform, a vehicle (its roof, a
    boat) or the water's surface, and nothing where the collision is not
    streamed yet; a spot on those is proven by V itself: stood still on
    something within 10 m of the spot for 1 s at any height, or 0.25 s at
    the spot's height, or swimming, the guard is over (`landing: our V
stands under the spot of WHY after N hold(s) and M put-back(s): its
ground came (health H % then, H % now)`, health read at the first
    put-back).
  - **Found once fallen through** (V fell before the collision came: more
    than 2.5 m under the spot, or 0.1 m under the ground found, a floor at
    the spot's level found while V was 0.1 to 2.5 m under it having ended
    the guard with V falling on under it, the C++ review 2026-12-23; falling
    less than 0.1 m under it, traced again the next tick, CI 2026-12-24): put
    back on the spot once (`landing: our V fell to Z under the spot of WHY
before the ground streamed in: put back on it`), over once it is seen
    there, above that ground; a fall of more than 45 m again is `landing lost`.
  - **The arrival**: the teleport lands a few ticks later (until then V is
    read where it was): nothing is judged until V is seen within 10 m of
    the spot, or 3 s. Seen there once, V gone more than 10 m from it (its
    own way, a quest's or the game's teleport) ends the guard; never seen
    there in 3 s, likewise.
  - **The partner's feet** (the feet 2026-12-22, not run in game; scenario
    `pair-regroup-lift`): 2 m behind a partner is often off a ledge, a
    balcony, a bridge or outside a small lift cabin. Put back 2 times there
    and dropping still, the spot is the partner's own place, which stands
    on something, held as before (`landing: still no
ground behind the partner for WHY after N hold(s): our V put at its
feet`); none there either is `landing lost` as before. Before the teleport
    (a regroup's hop, a hidden join, `TandemLanding.Beside`), a trace down
    the static collision under the spot behind, from 0.5 m over it to 3 m
    under it: nothing within 40 m of V (`landing::ToFeet`; farther, the
    collision may not be streamed and its absence proves nothing), V goes
    to the partner's feet at once (`landing: no ground traced behind the
partner for WHY: to its feet`). A lift's cabin is no static collision:
    beside a partner in one, the trace finds the shaft. Not a fallback:
    the partner's place is as good a spot beside it.
  - **Only a fall** (2026-12-22, not run in game; scenarios
    `pair-devices-lift`, `pair-devices-lift-paused`, `pair-regroup-lift`):
    V is fallen only in the air by its state machine (or with no state
    machine read), or dropping faster than 4 m/s; carried (a moving lift,
    a workspot, a scene: `movement::Placement` Platform), standing,
    climbing or swimming, never, whatever its height. Stood still on
    something within 10 m of the spot for 1 s, at any height, the guard is
    over. pair-devices-lift 2026-12-22: V stood in a lift's cabin at the
    top of its shaft, rode it 45 m down 20 s after the teleport, and the
    long fall put it back up five times on five ticks (the teleport not
    landed yet), into the empty shaft: dead. A V that jumps off right
    after a good landing is not held: the guard is over once it stood
    0.25 s at the spot's height, or once the trace found its floor.
  - Not proven in 60 s (a world that never streams the spot, a body that
    never comes, a hole in the collision: optics 42 2026-12-23, the
    teleport command's spot on a road with nothing under it, traced from
    13.7 m and 16.7 m), V falling still (its next fall, within 5 s, if it
    was just put back) goes to ground it knows, the `landing returned`
    fallback: where it stood on the ground before the teleport
    (`landing::StoodOnGround`, read as the guard starts, the teleport not
    landed yet), else its partner's present place (not when that is where
    it waited), each guarded as a new spot (`degraded: fallback landing
returned`, its why: `no ground under the spot of WHY in 60 s …`). None left (a join's
    arrival beside a partner already tried, no partner): the `landing
lost` fallback, left to the game's own rescue: about 100 m under the
    street, a loading screen, then V where it last stood. The hold lines
    say what the trace saw (`nothing traced within 500 m`, `static
collision N m under it`; each hold a debug line); the end lines give
    V's health at the first put-back and then. Times count the ticks the
    game runs (each at most 0.1 s): a loading screen does not eat them.
  - Held: the hidden travel (the arrival, a far regroup) and a regroup's
    hop, a respawn's placing (beside a partner, near, out of a car), a far
    respawn's teleport to a ripperdoc's pin, a scripted kill (Cerberus's),
    the test teleport command, and the test commands that move V far:
    the test reset to its field, `ledger goto` (V fell under the street,
    ledger-guest 2026-12-21), `vendor goto`, `device goto`/`find`,
    `npc seek`, `strand dogtown X Y Z`, `regroup jump`, `revive hold`.
    A search's guess (`device find`, `device goto KIND M try`: beside a
    billboard or a machine, perhaps in the air) put back is a log line,
    not the fallback (`TandemLanding.GuardGuess`).
    A put-back while a screen is up over our world waits for it to close
    (at most 3 s in a session) and is then made (`m_owed`).
    Each put-back is told to the travel watch as a move of ours, except
    under `regroup jump`, which stands in for a quest's teleport
    (`TandemLanding.GuardNotOurs`): told, they explained the jump itself
    and no regroup was offered (regroup-jump 2026-12-22).
  - Left to the game: vanilla's own fast travel (`PerformFastTravelRequest`,
    `TeleportToNode` to a point's marker).
  - Not held: moves onto navmesh found near V (a scene's watching spot,
    its keep-out step, the watch's carry, a ripperdoc's floor), and seat
    and car placements, where the ground is already streamed.
- **Screens over the world** (`Screens.reds` `TandemScreens.FreeToMove`,
  the choice core's `story::MoveOverScreen`; 2026-12-22, not run in game;
  scenario `pair-vendor-travel`): no move of our V we make goes under a
  full screen (`UI_System.IsInMenu`: a shop, a ripperdoc, a stash, the hub
  menu, the map, the pause menu). A far move's loading screen hides such a
  screen without its close, and a shop's stop of our world's time
  (`VendorStash`) stays behind it: a guest's world froze for minutes under
  a ripperdoc (pair-listen-guest; research time.md §13.442).
  - Waits until the screen is gone (asked again each tick, said once:
    `screens: WHY waits for the screen over our world to close`): the
    arrival (a wait reason whose time is not counted), every join (the
    regroup's hop, its hidden join, an offer accepted, being taken along
    by the host's fast travel, the map marker's, the phone's: its answer
    sent at once, `JoinWhenFree` goes from where the player is then), a
    join's last metres after its loading screen, the strand's way back,
    a race's grid (within its 20 s), the watch spot, a keep-out step,
    spectating's follow, a far respawn's step onto the ripperdoc's floor
    (skipped).
  - Cannot wait (a downed V, a story step): a respawn's placing and its
    seat, a far respawn's jump, a scripted kill (Cerberus's), a landing's
    put-back. The screen is closed first through its own close: a shop's
    (`TandemVendors.CloseScreen`), else the hub menu's close request
    (`ForceCloseHubMenuEvent` through the UI system, which
    `gameuiInGameMenuGameController` turns into `OnCloseHubMenuRequest`;
    tandem gives the wardrobe, the mirror, Delamain's taxi and the fast
    travel map that request, each running its own close). The move goes
    once the screen is gone; still up 3 s later (a breach, an arcade, the
    pause menu and a time skip refuse it) it goes over it, `screen not
closed` said.
  - A shop's stop left with no screen up: given back first (`menu stop
left`, `TandemTime.GiveBackMenuStop`), then the move goes.
  - Out of a session (the strand's way back after a leave, a landing's
    put-back): every move waits, nothing is closed.

## Open problems

None of this page's own. Region authority once players spread out is
built: an owner per NPC and per street ([`regions.md`](regions.md),
[`traffic.md`](traffic.md)); what is left of it is in those pages.
