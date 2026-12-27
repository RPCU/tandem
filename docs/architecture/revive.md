# Down, revive, respawn

## Inside the plugin

- **Where the rules live** (2026-11-29): in core, `tandem/revive.hpp`
  (`core/src/revive.cpp`, doctests `tests/revive_test.cpp`): what a death
  becomes (`FallOf`: the host's V dies with nobody up, a guest's is out;
  killed outright, the host's V dies the game's way and a guest's is out;
  out within the 5-minute cooldown, else down; `GivesUp`: down 120 s
  with nobody reviving it, out),
  the floor's way down (`AtFloor`: health at 1.1 % or less, never where
  the game itself keeps V alive there, a quest's Immortal god mode or a
  fist fight's last point, `hitFlag.CannotKillPlayer`: our own override
  being refused, §13.224, a V at the floor is only ever one of those, and
  going down laid it in the death state under the quest's own ending;
  2026-12-13, by reading; scenario `revive-kept`, a fist fight's floor by
  `cmd revive kept fight` and `revive floor`, not run),
  the holds on the state machine (`Held`, `KeepsWorld`), the hold of a
  revive (`HoldOf`: 10 s, let go past 2.5 m or 3 m seated, hit, paused
  while the car moves; `KeyOf`, `Closer`, `PressStarts`), a done's check
  (`DoneOf`: 4 m, a moving car waits; `WaitingOf`: 30 s), the alone and
  lost waits (`AloneDies`: 3 s, 20 s), the respawn's when and where
  (`RespawnWhy`: 3 s calm or 30 s out, `NearestUp`, `SpotOf`, `NoSpotOf`:
  10 s, `FootFit`, `CarOut`, `HeadUnder`/`FloorDeep`, `FarRipperdoc`, `FarUp`),
  what is sent (`VitalsFlags`, `SendVitals`) and every timer and range.
  `Revive.reds` reads the game into values, asks `TandemReviveRules`
  (`ReviveNatives.reds`, `plugin/src/revive_natives.cpp`) and acts; its
  log lines are unchanged.

- **Down, revive, respawn** (`scripts/tandem/Revive.reds`, milestone 8;
  the rules are under Open problems, "Down and out"). Each game owns its
  own V's life and sends it as `Vitals` (up, down, out, and whether it
  fights; reliable, stamped and kept by the host for late joiners). In a
  session with another player our V asks for an Immortal god-mode
  override of its own, the way vanilla keeps a V with Second Heart alive
  (`SecondHeartStatListener`, `EnableOverride`); the engine takes one only
  under the source `SecondHeart` (research §13.224), so V's health runs to
  the floor or its minimum, and the player state machine enters its death
  state there
  (`DeathDecisions.EnterCondition` wrap, as for Second Heart at 1.1 %): V
  collapses with the game's own death animation, camera and sounds, its
  weapons away. Where vanilla picks resurrection or the death screen
  (`HighLevelTransition.SetIsResurrectionAllowedBasedOnState` wrap),
  Second Heart keeps its own rule (it revives at 20 % in a session, the
  vanilla multiplayer branch's amount); failing it, V goes down (or out),
  resurrection allowed but held (`DeathDecisionsWithResurrection.ToResurrect`
  wrap) and no death screen. While down it is invulnerable
  (`BaseStatusEffect.PlayerInvulnerable`), invisible to NPC senses (its
  visible object off, a dead body to their senses) and dropped from their
  trackers. The game's interaction prompts ("[F] Talk"), whose keys it does
  not hear, are not drawn until it has stood up (`DownPrompts.reds`; scenario
  `revive-prompts`, not yet run). Getting up is the game's Second Heart stand-up
  (`ResurrectEvents`), then `PlayerPuppet.OnResurrected` (wrapped) sets 40 %
  health, with 3 s of invulnerability. On the others' screens a downed
  puppet is outlined through walls (vanilla multiplayer's look,
  `ForceVisionAppearance`) with a notice; its body carries "Revive" as
  the game's own interaction ([`prompts.md`](prompts.md): the game's range
  and look-at, "[Hold F] Revive" with its hold ring, the choice event the
  completed hold), or, on a body
  that does not take it, in a seat, or with `native_prompts = off`,
  within 2 m the prompt we draw (`UIInteractions.InteractionChoiceHub`,
  "[Hold F] Revive"); holding `Choice1` for 10 s with the HUD progress bar
  (`UI_HUDProgressBar`) sends `Revive` (start, cancel, done) to the downed
  V's game through the host, which drops it unless the target is down; the
  downed game shows "NAME is reviving you" on the same bar and accepts a
  done from a reviver within 4 m (a done refused, or one waiting on a
  moving car dropped after 30 s, ends that reviver's revive: the bar goes
  to the next, and the 120 s below start again). Moving past 2.5 m, letting go, being hit
  or getting in a car cancels. Out: it gets up with the nearest V that is
  up (where: below) once that V has been out of combat for 3 s, or after
  30 s.
  The host arbitrates the shared game over (`GameOver` when no V in the
  session is up; once per loss): the host's V dies the game's way (death
  screen, checkpoint reload); a guest's lies waiting and gets up beside the
  host's V once back in the host's session: joined again, or, the reload
  keeping the session (research §13.349), the host's V seen down then up
  again (`TandemRevive.AfterLoss`, read offline 2026-12-14, not run),
  where it stands in its new world: its last spot on foot before the loss
  is where it died, so the respawn waits for one seen after its V is up,
  at most 5 s (`revive::AfterLossWaits`; the old spot after that, its new
  one beyond our navmesh; pass 4, read offline). **Killed outright** (`BaseStatusEffect.ForceKill`: a quest's
  `questCharacterManagerCombat_Kill`, q305's Cerberus grab, a car blown up
  with V inside, a kill trigger): vanilla allows no Second Heart then and
  shows the death screen after its kill-trigger delay; a quest that kills
  V to end a run waits for that screen and its reload. So the **host's V
  dies the game's way** (death screen, the last save) even with a partner
  up, who stays up and follows the host's world as it loads (a host's load
  inside the session: `story.md`); a **guest's V is out** (no quest of its
  own runs; up beside the host's V by the respawn's rules). This changes
  the 2026-11-19 choice "out also when killed outright" for the host's V
  only (pass 2, 2026-12-14, by reading: the quest's kill node and vanilla's
  death flow; not run in game). A host already down when a quest kills it
  stays down (the death state is not entered again; the quest's own wait,
  if any, is left: not seen in the scripts). **Down with nobody reviving
  it for 120 s** (since it went down or the last revive stopped: a partner
  who cannot reach it, a scene, away from the keyboard) our V is out and
  gets up beside a partner by the respawn's rules, "You are out" and in how
  long at most (scenario
  `revive-giveup`). Until then the game's own warning bar counts
  them, "You are down. Up beside NAME in 112 s" ("a partner" when several
  are up), after "You are down. NAME can revive you" had its 5 s
  (`TandemRevive.CountDown`, core `revive::DownLeft`, `DownBar.reds`: raised
  once, then only its text changed, for the bar plays its sound and unfolds
  at every message; another message there keeps its time, ours comes back; the
  game holds back its item and XP toasts while the bar is up). Scenario
  `revive-countdown`: the rule, and the line by day, at night and with a name
  of 16 W (two lines), seen in game 2026-12-24; its French not yet. A revive clears it, and the
  120 s start again when it stops; with nobody up there is nothing to count.
  Nor do they, a hold or the 5-minute cooldown run while a pause menu, ours
  or a partner's, holds the world (`Follow`); a hold of ours over 2 s of
  pause is given up: its key was let go under the menu, unheard. Our own menu, the
  pause or the hub, ends our hold as it opens, however short.
  Not the game's HUD bar: it writes a percentage and plays its loading sound
  (`HUDProgressBarController`), for two minutes here. **Out is explained** (2026-12-26, not
  run in game): the revive says the 5 minutes, and down again within them
  says so to its player (`Revive-OutAgain`); the partners are told that it needs
  no help (`Revive-PlayerOutUp`: its body has no prompt), of the host's V only
  that it is out (a quest's kill ends in its reload), and nothing when nobody
  is up ("Everyone is down" says it: `OutKey`). **Marking what it sees** (`DownPing.reds`,
  2026-12-26, not run in game; `revive-ping`): down or out with a partner up,
  a tap of the phone's key pings what our V looks at, as the ping key does
  standing (`comms.md`, decision 1), the hint bar says so; off with pings off
  or a call or regroup offer on the key. **Getting up sooner**
  (`DownHold.reds`; scenario `revive-hold-up`: passed in
  game 2026-12-24, the longest name in English and French whole in the bar):
  from 20 s after the fall, a partner up and nobody reviving it, our V holds
  the phone's key 2 s and the 120 s are over at once, all else as when they
  run out. The game's hint names the key and the bar says it too, only while the hold
  would work; a
  revive begun, the last partner down or gone, a call or a regroup offer
  takes it off and forgets a hold under way. The phone's action because a
  downed V's input context (`Dead`, `r6/config/inputContexts.xml`: the camera
  and the chat box) hears no other of F, Space, R (probe `revive-keys-down`);
  the phone hears no press begun while V is down, but for a call that rings.
  **Leaving is no way out of
  being down** (decided 2026-11-18): leaving is never refused (a player can
  always kill the game), but a V that is down or out when it leaves (the
  menu's Leave, hosting or joining elsewhere) or when its session ends (the
  host quit or vanished, we were cut off) dies the game's normal way: death
  screen, the last save. With nobody else left in the session a downed V
  dies after 3 s (no V is up); after a lost session a guest gives the
  host 20 s (25 with the silence that ends the session; 120 s until
  2026-12-27), none to a host that said goodbye (`SaidGoodbye`): a host that reloads
  keeps its line, and a crash is not told from a line lost for a moment. In the
  host's world the wait for its line is as short (`ComeBack::Lies`). No save is made while our V is down or out
  (`TandemSystem.IsSavingLocked`), so a game killed there reloads from
  before the fight like any death; nor while our V kneels at a revive or is
  kept from the car a downed partner sits in (`HoldsOurV`: a save keeps a V's
  restrictions, and nothing takes ours off at a load). Several players may revive one V at
  once: its bar shows the first, then the next when that one stops. A
  reviver that vanishes takes its revive with it (the bar goes to the next,
  or away); a downed player that vanishes is removed with the
  usual "NAME left the session". **Up is one state** (fixed 2026-11-19,
  after a run left the screen dark): getting up (a revive, a respawn, the
  game's stand-up after Second Heart) clears in one place everything of
  being down, out or dying: the life sent to the others, the hold on the
  state machine, a pending death after leaving (`TandemSystem.LeftDown`,
  which also locks saving), the HUD bar, NPC senses, the death state's
  `dying` screen effect, and what the game's death put on V
  (`PlayerPuppet.OnDeath`, wrapped: `BlockAllMenu`, `NoPhone`, the phone
  forced hidden; the stacks V held before the death are noted and kept,
  `revive::StacksOff`, `PhoneViewBack`; each death notes anew, one before
  getting up keeps the first note, `revive::RecordsDeath`, and any
  resurrection drops a note left); 2 s later the state machine must be past its
  death state (`Vitals` 0), else its death effects are ended by hand. The
  leave-while-down death looks at the state at that moment and does
  nothing for a V that is up or being stood up; the god-mode floor stays
  on while V is being stood up, so a partner leaving then takes nothing
  from under it. Loopback test: down, out, up, the partner leaves (no
  loss), a partner joins (finds it up). `tools/game.sh cmd
revive down|hold|fresh|report` (`fresh` forgets the 5-minute cooldown of
  an earlier test and stands a downed V up); scenarios `revive-peer`,
  `revive-game`, `revive-out` (also: the mock player leaving an up V
  changes nothing), `revive-lost`. **Not yet verified in game.**
- **What a downed V sees** (2026-11-21, after the first session between
  two games: the guest's screen was black from its fall to its revive, HUD
  aside). Suspected cause, read in the scripts (engine facts §13.20): the
  death screen's fade, the `dying` screen effect, which a death state
  starts when it is entered with the vitals already dead and the death
  menu not blocked, and which only that state's exit stops; vanilla holds
  it 3 s, our hold on the resurrection kept it for good. Fix: while our V
  is down or out and not dying for real, `HighLevelTransition.
IsDeathMenuBlocked` (wrapped, `TandemRevive.KeepsWorld`) says blocked, so
  no state starts the fade, and `dying` is broken once a second while down
  should one start it all the same; a real death from down (`RealDeath`)
  starts it itself. The downed V then sees the world through the game's
  death camera, on the ground where it fell, with the low-health look of
  health at the floor and the "You are down. NAME can revive you" notice;
  1 s in, the log says `revive: downed view: the world stays on screen
(the death screen's fade held off), the camera N m over where V lies`
  (scenario `revive-peer`, with a screenshot). **Not yet run in game**: to
  see there, that the black was that effect and not the death animation's
  own camera, and whether the death camera lets the player look around
  (if not: a camera of ours).
- **Down in a car** (2026-11-21; engine facts §13.20). Vanilla's V dies in
  its seat (the death state runs beside the vehicle state machine, with a
  vehicle death camera; the one death exit is a bike's, for a V that is
  dead, which a downed V is not), so a downed V, driver or passenger,
  **stays seated** in the game's own death pose; its `Seat` is unchanged,
  so the others' puppet stays in the seat, outlined as downed. At the
  wheel the car is braked to a stop (`ForceBrakesUntilStoppedOrFor`, 20 s).
  The reviver revives **from beside the car**, on foot, with the drawn
  prompt (never the game's interaction: [`prompts.md`](prompts.md)):
  within 2.5 m of the seated body (2 m on foot) and facing it
  (the camera within 60°, the door one faces), the car's own door prompt
  on the same key held off meanwhile (`GameplayRestriction.
VehicleNoInteraction`); it lets go past 3 m. **While the car moves**
  (the downed V's speed over 1 m/s, from its position, on both games) the
  prompt does not show and a hold already running waits, its bar saying
  so; the downed V's bar waits with it, by the same rule read from its
  own seat and speed (`revive::CarHolds`, `Revive.reds`
  `FollowReviverPause`: no word on the wire), so it no longer fills
  while the reviver's hold is paused; the downed V's game, which decides, keeps a done that comes while
  its car moves and takes it once the car has stopped (the reviver still
  within 4 m, no cancel since, 30 s at most). The stand-up is the game's
  in the seat. **A wrecked, upside-down or sunken car** (`IsDestroyed`,
  `IsVehicleUpsideDown`, water over the car), once below 2 m/s: the
  downed V is put out the game's way (the forced exit's instant unmount,
  `TandemVehicles.PutOut`) and placed where the game would set it down
  (`CanUnmount`; else the navmesh beside the car), lying there. A V in its
  death state never runs the vehicle states' forced exit
  (`VehicleEventsTransition.OnForcedExit`), so `PutOut` does its part (and lifts passenger combat's `Firearms`, research §13.432):
  out of the seat's workspot (`UnmountFromVehicle`) and the seat's
  restriction off (`GameplayRestriction.DriverCombatFirearms`, the bike's,
  or one stack of `NoWeapons`; it outlived revive-wreck and no arm
  cyberware could be drawn on foot, 2026-12-06).
  Not on the NCART, nor carried along (`transit.md`).
- **Down in deep water** (2026-11-21; the user's call the same day: no
  lift to a shore or the surface). A V whose head is under water, or whose
  water has its floor more than 1.8 m under the surface (a static
  raycast), or that is down in a sunken car, is **out at once** (no revive
  there) and gets up **at a ripperdoc** (below), while another V is up
  and leaving is allowed (else near: "No far respawn", below); with none
  up the session's loss decides. A V at its floor while swimming
  enters the death state as on land (`SwimmingDecisions.ToDeath` wrapped:
  vanilla leaves swimming for death only at the health minimum).
- **At a ripperdoc** (2026-12-18, replacing Viktor's coordinate and
  story facts: `story-coop.md`, inventory 9; not run in game): the
  ripperdoc our map shows nearest to where V lay, by the pin's type
  (`MappinSystem.GetMappins(Map)`, variant `ServicePointRipperdocVariant`,
  any phase but undiscovered: core `revive::FarRipperdoc`), "Patched up at
  a ripperdoc". `IMappin.IsActive` is not read: the world map hides by it
  only a `QuestMappin` (`BaseWorldMapMappinController.UpdateVisibility`,
  2.51). On a level 27 save all 13 ripperdoc pins were active and none
  was undiscovered, yet phases 0 to 2 took none (`revive-water`,
  2026-12-21): every pin's own phase (`IMappin.GetPhase`) was 5 Invalid.
  So a pin's phase is its point-of-interest saved state's
  (`MappinSystem.GetPointOfInterestMappinSavedState` by
  `PointOfInterestMappin.GetJournalPathHash`, as the phone's message
  popup reads it) when that is 0 to 3, undiscovered when saved inactive
  or when the pin's journal entry is `Inactive`
  (`JournalManager.GetEntryState`), else its own
  (`revive::RipperdocPhase`); a phase past undiscovered (4 Count, 5
  Invalid, a pin no phase applies to) is shown
  (`revive::RipperdocLeftOut`). In game (2026-12-21) no ripperdoc pin
  had a saved state (a `gamemappinsPointOfInterestMappin` whose journal
  hash has no record in the system's saved point-of-interest table,
  research `story.md` §13.167) and one read entry state 2 (`Active`); no vanilla
  script decides a service point's discovery (the engine registers the
  map's pins), so an `Inactive` entry is the one sign left (unverified:
  an undiscovered ripperdoc's state). A debug line per pin gives its
  class, journal hash and entry state, saved phase and active, own
  phase, `IsVisible`, `IsVisited`, place, distance and reason; the
  summary line counts the undiscovered and active pins. What our story has not opened our map does not show
  (to check in game: an Act 1 map outside Watson; no vanilla script calls
  `GetMappins`). The jump is a fast travel's (Travel.reds
  `TravelToMarker`'s steps: the fast travel's loading screen asked for, the
  teleport, `NotifyFastTravelStart`, the epoch moved on), out of a seat
  first; once there V is put on the navmesh's nearest point within 3 m of
  the pin (the pin is where the map draws it: to measure), and stood up
  once that loading screen has ended and the world has run 1.5 s (30 s at
  most). No ripperdoc on our map: our fast travel point nearest to where V
  lay (its marker, as the fast travel does), "Patched up, back on your
  feet at POINT"; none found: near where V lies, as where leaving is refused
  (a V drowned or in a sunken car first looks for a spot beside a partner).
  The partners' party HUD and markers follow the V's new position.
- **Where a respawn puts you** (2026-11-21; was 1.5 m behind the partner's
  position of the moment, its yaw, wherever that was: in a car, in a wall,
  mid-air). The out V's game decides, from what it sees of the partner:
  (1) the partner sits in a vehicle here (driving or riding, its copy, a
  third player's, ours): a free seat of it, never the driver's
  (`TandemVehicles.FreeSlot`): our V gets up where it lies and is seated
  0.5 s after (the ride's own seating; already in that car: up in its
  seat); (2) else the partner's **last spot on foot** fit to get up at,
  kept twice a second: up, on the ground (`RemotePlacement` 0: no swim,
  climb, ladder or air), no seat, no ride, in our city
  (`TandemElsewhere`), on our navmesh within 0.5 m (an interior our world
  lacks has none here) and dry; there, 1.5 m behind its facing when that
  is on the navmesh, dry and with no static wall between, else its right,
  left or front, else the spot itself; (3) a partner in a car with no free
  seat and no spot on foot: beside the car once it is below 2 m/s, when
  that is dry navmesh and the car is not under water; a moving car gets
  10 s to stop; (4) else (no navmesh at its spot, elsewhere, a sunken car,
  no ground beside it, still moving) **at a ripperdoc**, not waiting. A V
  seated elsewhere is put out of its seat first. `tools/game.sh cmd revive
out` (out at once), `revive water N|off` (as if N m under water),
  `revive wreck` (its car taken as wrecked), `revive unseat`, `revive
nospot [off]` (no spot beside a partner fits), `revive nodoc [off]`
  (no ripperdoc on our map; until 2026-12-18 `revive novik [off]` and
  core `VikReach`); scenarios `revive-car`,
  `revive-wreck`, `revive-water` (up at a ripperdoc), `respawn-car`,
  `respawn-foot`, `respawn-ripperdoc` (no fit spot), `respawn-point` (no
  ripperdoc). **None of this has run in game**; `revive-water` uses a
  pretend depth (no real water spot is known to the scenarios).
- **No far respawn out of a locked quest area** (2026-11-21, the user's
  call: a jump to a ripperdoc from Konpeki Plaza or a Phantom Liberty
  mission would leave no way back). A far respawn (a ripperdoc, a fast
  travel point) only when the game itself would let that V fast travel
  now. Our own game's test (`TandemRevive.TravelLock`): no
  `BlockFastTravel` status effect on V
  (`FastTravelSystem.RegisterFastTravelPoint`) and no fast travel lock
  (`IsFastTravelEnabled`) other than `InCombat`, `InVehicle` and
  `PreventionSystem`, which pass with the moment
  (`FastTravelSystem.TandemQuestLock`, ours). Not
  `IsFastTravelEnabledOnMap`: its flag is the fast travel menu open at a
  terminal (engine facts §13.132). The host and a player alone use their own game's; a guest's
  own story is frozen (`story.md`), so the quest is the host's: the host
  sends `kStoryNoFastTravel` (128) in its `StoryState` while its own test
  says blocked, and the guest honours that and its own game's locks.
  Refused, the V never leaves the area: (1)-(3) above as usual, with 10 s
  for a fit spot beside the partner (as for a moving car), then up **where
  it lies** (out of its seat beside the car; under water, at the surface
  over it), with "No way out of here: back on your feet where you fell".
  Deep water or a sunken car: out at once as usual, then up beside a
  partner (MaybeRespawn), else at the water's surface over where it lay
  (beside the sunken car). The log says `revive: far respawn refused: fast
travel blocked (host's quest|ours)`; `revive report` says whether
  leaving is allowed. `tools/game.sh cmd revive locked [off]`: our game's
  fast travel taken as blocked. Scenario `respawn-locked` (as a guest:
  the mock host's `--no-fast-travel`, `revive nospot`). **Not yet run in
  game.**

## Open problems

- **Down and out** (decided by the user, 2026-11-18; milestone 8). (1) A V
  that would die while another V is up (not down) goes **down** instead:
  on the ground in the game's own downed or dying look and sound, unable
  to fight; death prevention (Second Heart, Bloodswell, health floors)
  resolves first by its own rules. There is **no bleed-out**: a downed V
  waits for a revive, and only after 120 s with nobody reviving it is it
  out (pass 2, 2026-12-14: a partner who cannot reach it never leaves it
  on the ground for good). (2) Another player **revives** it through
  the game's interaction prompt on the downed V's puppet, held for **10 s**
  within **2 m**; moving away or being interrupted cancels; the revived V
  gets up with 40 % health. (3) **Cooldown, per player: 5 minutes.** A V
  that goes down again within 5 minutes of being revived cannot be
  revived: it is out. (A pause menu holds these minutes; the time between
  two sessions of one world counts.) (4) A V that is out while another is up **respawns
  beside the living partner** once out of combat (or after a short timer
  if the fight drags on), with no death screen, no reload and no death
  penalty; until then it watches from where it lies. (5) The session is
  **lost only when every V is down or out at once**: then the normal death
  runs (the host's game shows the death screen and reloads its
  checkpoint; guests follow the host's reload). Done (2026-11-18, not yet
  verified in game; see Inside the plugin, authority included): all five,
  with loopback tests (`tests/endpoint_test.cpp`) and scenarios. Choices
  made for the user's open points (accepted 2026-11-19): 40 % on a revive
  or respawn; Second Heart at 20 % in a session (research/coop-perks.md §5.5); out also when
  killed outright (`BaseStatusEffect.ForceKill`; the host's V dies the
  game's way since 2026-12-14, above); respawn 3 s after the
  partner leaves combat, or after 30 s out; the last V up leaving the
  session loses it for whoever is left down (host) or leaves the guest's
  V down until it is alone for 30 s. The puppet of a downed V shows what
  the owner's third-person body does in its death state (pose stream: the
  hips at 0.13 of standing once it lies, under 0.25 0.9 to 1.4 s after the
  fall began, a crouch's at 0.37 and more; golden traces, 2026-12-24). When none shows it lying (the stream
  off here; no pose for 0.5 s; upright ones for 2 s), its
  stream is paused, its hands are emptied (its gun fell there, a copy anyone
  could take) and it lies in
  `generic__lie_ground_lean_right__knockdown__01.workspot` (no death status on
  who enters it, unlike its `lean_back` sibling: research 13.492; whole lying
  and after, `revive-lies`, 2026-12-24; core
  `revive::DownedPose`, on foot only; `Revive.reds` `DownedPoses`). The
  reviver kneels: its V takes the game's own crouch
  (`GameplayRestriction.ForceCrouch`, a sniper nest's) while it holds,
  seen by every game in its poses, no save meanwhile (`revive-game`, not
  run). Open: in a car (built 2026-11-21, above): whether the stand-up and
  the forced exit play right from the death state in a seat; whether the
  fast travel's jump and loading screen play right from the death state
  (a ripperdoc); whether `BaseStatusEffect.SecondHeart` (applied
  by the stand-up we reuse) starts the Second Heart cooldown of a V that
  has the cyberware.
