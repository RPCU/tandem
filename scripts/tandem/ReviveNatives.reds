// Down, revive, respawn's rules, asked of the plugin
// (plugin/src/revive_natives.cpp, tandem/revive.hpp, its doctests;
// docs/architecture/revive.md). Keep the two in sync: tools/check-natives.py
// checks them with Natives.reds. Pure: any thread. Lives: 0 up, 1 down, 2
// out; times the session's seconds, healths percents.

public native class TandemReviveRules extends IScriptable {
  // ---- clocks ----
  // Our Vitals looked at (0.5 s); down: threats dropped, invulnerable again
  // (1 s); speeds (0.25 s); partners' spots on foot (0.5 s); downed puppets
  // outlined again (2 s).
  public static native func SampleDue(now: Float, last: Float) -> Bool
  public static native func DropDue(now: Float, last: Float) -> Bool
  public static native func SpeedDue(now: Float, last: Float) -> Bool
  public static native func FootDue(now: Float, last: Float) -> Bool
  public static native func MarkDue(now: Float, last: Float) -> Bool
  // A timer set for `at` is due (0: none set).
  public static native func Due(at: Float, now: Float) -> Bool
  // A timer started at `since` (< 0: not running): started now if not.
  public static native func Started(since: Float, now: Float) -> Float
  // Seconds since the last tick (0: none yet).
  public static native func Dt(now: Float, last: Float) -> Float

  // ---- our V ----
  // At the health floor of our Immortal god mode; never where the game
  // itself keeps V alive there (`kept`: a quest's Immortal, a fist fight).
  public static native func AtFloor(health: Float, kept: Bool) -> Bool
  // Our V is kept from dying.
  public static native func Protect(others: Int32, life: Int32, release: Bool) -> Bool
  // Down or out and not let go.
  public static native func Held(life: Int32, release: Bool) -> Bool
  // Down or out and not dying for real: the death screen's fade held off.
  public static native func KeepsWorld(life: Int32, dying: Bool) -> Bool
  // Something of being down, out or dying to clear when up.
  public static native func WasDown(life: Int32, release: Bool, dying: Bool, lost: Bool) -> Bool
  // Respawned into a partner's car: seated once up.
  public static native func SeatsWhenUp(car: Bool, life: Int32, release: Bool) -> Bool
  // Seconds: invulnerable after getting up, the state machine looked at
  // after, the seat taken after, out of a seat before being placed.
  public static native func Grace() -> Float
  public static native func UpCheck() -> Float
  public static native func SeatAfter() -> Float
  public static native func Unmount() -> Float
  public static native func GraceOver(invulnerable: Bool, life: Int32, graceUntil: Float, now: Float) -> Bool
  // Health on getting up (-1: the game's own).
  public static native func UpHealth(ours: Bool, protect: Bool) -> Float
  // Getting up: the stacks of a restriction the death put on, to take off;
  // the phone's visibility to put back (-1: leave it).
  public static native func StacksOff(seen: Bool, before: Uint32, now: Uint32) -> Uint32
  public static native func PhoneViewBack(seen: Bool, before: Int32, now: Int32) -> Int32
  // A death notes what V held before it, unless one noted is not given back yet.
  public static native func RecordsDeath(held: Bool) -> Bool
  // What our V's death becomes: 0 not ours, 1 the host dies, 2 out alone, 3
  // out (test), 4 out (killed outright), 5 out (again), 6 down.
  public static native func Fall(protect: Bool, life: Int32, upOthers: Int32, host: Bool, testOut: Bool, forceKilled: Bool, now: Float, revivedAt: Float) -> Int32
  public static native func LifeAfter(fall: Int32) -> Int32
  // The notice on going down: 0 down, 1 down alone, 2 out, 3 all down.
  public static native func DownNotice(life: Int32, upOthers: Int32) -> Int32
  public static native func ViewDue(said: Bool, now: Float, downAt: Float) -> Bool
  public static native func WaterDue(placeAt: Float, now: Float, last: Float) -> Bool
  // Alone and down: our V dies after this.
  public static native func AloneFor(lost: Bool) -> Float
  public static native func AloneDies(lost: Bool, now: Float, since: Float) -> Bool
  // Down 120 s with nobody reviving it: out (up beside a partner).
  public static native func GivesUp(life: Int32, reviving: Bool, now: Float, since: Float) -> Bool
  // The seconds left of those 120, told our downed V (-1: none to count).
  public static native func DownLeft(life: Int32, reviving: Bool, upOthers: Int32, now: Float, since: Float) -> Int32
  public static native func BackAfterLoss(back: Bool, hostLife: Int32, hostW: Float) -> Bool
  // ...up beside it once its spot in its new world is known (or 5 s).
  public static native func AfterLossWaits(fresh: Bool, now: Float, upSince: Float) -> Bool

  // ---- someone reviving our V ----
  public static native func ShowsStart(shown: Uint32, reviver: Uint32) -> Bool
  public static native func Progress(now: Float, since: Float) -> Float
  // A seated downed V's revive waits while its car moves: the reviver's
  // hold pauses, and the downed V's bar with it (its own seat and speed).
  public static native func CarHolds(seated: Bool, speed: Float) -> Bool
  // A position's distance, -1 when not known (W 0).
  public static native func SeenDistance(w: Float, distance: Float) -> Float
  // A reviver's done: 0 refused, 1 waits, 2 revived.
  public static native func DoneOf(distance: Float, speed: Float, seated: Bool) -> Int32
  // A waiting done: 0 keep, 1 drop, 2 go.
  public static native func WaitingOf(present: Bool, now: Float, since: Float, speed: Float) -> Int32
  // A reviver silent 40 s after its start (its game's scripts began anew).
  public static native func ReviverStale(now: Float, since: Float) -> Bool

  // ---- out: the respawn ----
  public static native func Calm(flags: Int32) -> Bool
  public static native func CalmSince(calm: Bool, since: Float, now: Float) -> Float
  // 0 not yet, 1 out of combat, 2 30 s out.
  public static native func RespawnWhy(calm: Bool, now: Float, calmSince: Float, downAt: Float) -> Int32
  // Down while a lost line is waited for: when we went down, moved on.
  public static native func DownAtWaiting(downAt: Float, dt: Float, now: Float) -> Float
  // The nearest partner up and seen (distance < 0: not seen): its index, -1 none.
  public static native func NearestUp(lives: array<Int32>, distances: array<Float>) -> Int32
  public static native func SeatFits(valid: Bool, driver: Bool) -> Bool
  // Where beside the partner: 0 none, 1 its spot on foot, 2 beside its car.
  public static native func SpotOf(foot: Bool, testNoSpot: Bool, car: Bool, partnerSpeed: Float, sunken: Bool) -> Int32
  public static native func Moving(car: Bool, sunken: Bool, testNoSpot: Bool, partnerSpeed: Float) -> Bool
  // No spot: 0 wait, 1 near, 2 far.
  public static native func NoSpotOf(moving: Bool, refused: Bool, now: Float, since: Float) -> Int32
  // Why no spot: 0 a test, 1 sunken, 2 moving, 3 no ground beside, 4 never on foot.
  public static native func NoSpotWhy(testNoSpot: Bool, sunken: Bool, moving: Bool, car: Bool) -> Int32
  public static native func FootFit(seen: Bool, life: Int32, seated: Bool, transit: Int32, placement: Int32, elsewhere: Bool, hidden: Bool) -> Bool
  public static native func Speed(distance: Float, dt: Float, known: Bool, knownBefore: Bool) -> Float
  // Down in a seat: 0 stay, 1 wrecked, 2 upside down, 3 under water.
  public static native func CarOut(wrecked: Bool, upsideDown: Bool, underWater: Bool, speed: Float) -> Int32
  public static native func HeadUnder(depth: Float) -> Bool
  public static native func FloorDeep(floor: Float) -> Bool
  // The nearest ripperdoc pin our map shows (any phase but undiscovered,
  // -1 unknown): its index, -1 none or a test.
  public static native func FarRipperdoc(phases: array<Int32>, distances: array<Float>, test: Bool) -> Int32
  // Why one pin is left out of it: 0 shown, 1 undiscovered, 2 no phase, 3 no distance.
  public static native func RipperdocLeftOut(phase: Int32, distance: Float) -> Int32
  // A pin's phase: its saved point-of-interest phase (0..3; -1 none),
  // undiscovered when saved inactive or its journal entry is Inactive (1;
  // -1 not read), else its own.
  public static native func RipperdocPhase(pinPhase: Int32, savedPhase: Int32, savedActive: Bool, entryState: Int32) -> Int32
  // The far respawn's loading screen: 0 wait, 1 ended, 2 none seen in 30 s.
  public static native func FarUp(endedAt: Float, now: Float, farAt: Float) -> Int32

  // ---- reviving a partner ----
  public static native func Able(life: Int32, you: Uint32, seated: Bool, inside: Bool) -> Bool
  public static native func Revivable(life: Int32, body: Bool, hidden: Bool) -> Bool
  public static native func GamePrompt(seated: Bool, holding: Uint32, prompts: Bool) -> Bool
  // Within reach and nearer than `best` (< 0: none yet).
  public static native func Closer(distance: Float, best: Float, seated: Bool, facing: Bool, speed: Float) -> Bool
  public static native func Faces(dot: Float) -> Bool
  public static native func PressStarts(pressed: Uint32, able: Bool, holding: Uint32, life: Int32) -> Bool
  public static native func PromptAgain(nearest: Uint32, target: Uint32, now: Float, promptAt: Float) -> Bool
  // Seconds left of our hold on `player` (-1: not ours).
  public static native func HoldLeft(holding: Uint32, player: Uint32, now: Float, holdAt: Float) -> Float
  // Our hold: 0 gone, 1 away, 2 hit, 3 paused, 4 runs, 5 done (distance < 0: no puppet).
  public static native func HoldOf(able: Bool, life: Int32, distance: Float, seated: Bool, testHold: Bool, now: Float, holdAt: Float, health: Float, holdHealth: Float, partnerSpeed: Float) -> Int32
  // The interaction key: 0 nothing, 1 a hold starts, 2 our hold is let go.
  public static native func KeyOf(pressed: Bool, released: Bool, holding: Uint32, target: Uint32, testHold: Bool) -> Int32

  // ---- what is sent, what is shown ----
  public static native func VitalsFlags(inCombat: Bool, life: Int32) -> Int32
  public static native func SendVitals(sent: Bool, life: Int32, flags: Int32, sentLife: Int32, sentFlags: Int32) -> Bool
  // A partner's life changed: 0 no notice, 1 down, 2 out, 3 up.
  public static native func LifeNotice(was: Int32, life: Int32) -> Int32
  public static native func Outline(life: Int32) -> Int32
  // A downed or out partner's puppet on foot, the workspot it lies in when no
  // pose shows it lying: down for `downFor` seconds, `lying` in it already
  // (0: none).
  public static native func DownedPose(player: Uint32, life: Int32, seated: Bool, downFor: Float, lying: Bool) -> Uint64
}
