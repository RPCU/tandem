// A device's quickhack, on every copy (docs/architecture/devices.md),
// asked of the plugin (plugin/src/device_natives.cpp, tandem/devices.hpp,
// its doctests). Keep the two in sync: tools/check-natives.py checks them.
// Kinds: 0 distraction, 1 a screen's glitch, 2 overload, 3 activate, 4 a
// radio's blast, 5 its noise (proto::DeviceHackKind).

// One hack: ours (player 0, left its length) or another player's (left:
// what is left of it now; 0, at once).
public native struct TandemDeviceHack {
  native let player: Uint32;
  native let entity: EntityID;
  native let cls: CName;
  native let kind: Int32;
  native let action: TweakDBID;
  native let program: TweakDBID;
  native let seconds: Float;
  native let left: Float;
}

public native class TandemDeviceNative extends IScriptable {
  // Any thread (the Notify wrap): our V's quickhack on a device, as its
  // state just started it. Only queued.
  public static native func QueueOurHack(entity: EntityID, cls: CName, kind: Int32, action: TweakDBID, program: TweakDBID, seconds: Float) -> Void
  // What our V hacked since the last call.
  public static native func TakeOurHacks() -> array<TandemDeviceHack>
  // Our V's hack, to the session.
  public static native func SendHack(entity: EntityID, cls: CName, kind: Int32, action: TweakDBID, program: TweakDBID, seconds: Float) -> Void
  // The other players' hacks heard since the last call, with what is left.
  public static native func TakeHacks() -> array<TandemDeviceHack>
  // Whether our copy plays one: 0 play, 1 not in our world, 2 playing one
  // still (playingLeft: seconds left of it).
  public static native func ReplayOf(loaded: Bool, playingLeft: Float) -> Int32
  // A camera or turret turned (devices::Turned): held by a player, or its
  // attitude changed by a player's turn, or by a quest's to a group friendly
  // to the player's.
  public static native func Turned(controlled: Bool, attitudeChanged: Bool, questForced: Bool, questFriendly: Bool) -> Bool
  // The flags our look takes our copy to have: glitching still for a
  // moment after the hack it played ended (endedAgo seconds ago, < 0: none),
  // while the session's word (known, wanted) glitches or says nothing.
  public static native func SeenFlags(flags: Int32, known: Bool, wanted: Int32, endedAgo: Float) -> Int32
  // The flags a guest tells the host of its copy's change: without the
  // glitch of a hack its copy played that ended (endedAgo, as SeenFlags).
  public static native func ToldFlags(flags: Int32, endedAgo: Float) -> Int32
  // Whether our copy's flags are the session's word (wanted); with every
  // device exposed by default, the exposed bit is not compared, nor the
  // paused bit of a lift ours has at rest (canPause false).
  public static native func Matches(flags: Int32, wanted: Int32, exposedByDefault: Bool, canPause: Bool) -> Bool
  // An automatic door our copy closed by itself while the word says open:
  // neither asked of the host nor put back (devices::ClosesItself).
  public static native func ClosesItself(automaticDoor: Bool, flags: Int32, wanted: Int32) -> Bool
  // A guest's own state of a device, kept for the session's end: an
  // automatic door's never open (devices::OwnFlags).
  public static native func OwnFlags(automaticDoor: Bool, flags: Int32) -> Int32
  // Host: our camera feeds our security system a guest's V's puppet now
  // (devices::CameraFeeds; sinceFed: seconds since the last).
  public static native func CameraFeeds(combat: Bool, on: Bool, turned: Bool, sinceFed: Float) -> Bool
  // A lift's pause as the session says it (movement: our copy's
  // gamePlatformMovementState): 1 hold it, -1 let it go, 0 nothing.
  public static native func LiftPause(movement: Int32, paused: Bool) -> Int32
  // Whether our game tells the session of an action its state just started
  // (kind: HackKindOf, -1 none; byOurV: its executor is our V).
  public static native func TellsHack(kind: Int32, started: Bool, byOurV: Bool) -> Bool
  // Whether our V's action just queued (seconds long) is the end of our V's
  // hack of that device, held until `until` (0: none of ours; script
  // seconds, as now), not another (devices::OurHackEnds).
  public static native func OurHackEnds(seconds: Float, until: Float, now: Float) -> Bool
  // Another player's hack marked "Hacked by NAME": while a hack of theirs
  // our copy plays holds (playing) or it glitches, on any device (unless
  // kind, that hack's, lures nobody: a trap's glitch once set off; -1 none
  // known); a turn or a shutdown on an enemy's.
  public static native func Marked(status: Int32, flags: Int32, enemy: Bool, playing: Bool, kind: Int32) -> Bool
  // How long a hack of theirs is marked at least (one at once: a trap).
  public static native func HackMarkLeast() -> Float
  // How long a hack's action waits for the device's willing investigators
  // to be listed (left: seconds of it left; 0: run at once).
  public static native func PrimeSeconds(kind: Int32, left: Float) -> Float
  // The least of a hack a copy plays (seconds).
  public static native func HackLeast() -> Float
  // Which NPCs a lure played without the wheel lists (groups: each one's
  // squad, from 1, 0 none; distances from the device): indices, every NPC
  // of no squad and each squad's nearest.
  public static native func ListedInvestigators(groups: array<Int32>, distances: array<Float>) -> array<Int32>
  // Whether our copy, told to glitch, leaves it to another player's hack of
  // that kind it plays (playingLeft: seconds left of it): one that lures.
  public static native func GlitchIsTheHacks(kind: Int32, playingLeft: Float) -> Bool
  // A lift on its ride: moving, or paused on the way (a quest's hold),
  // by its movement state (gamePlatformMovementState as a number).
  public static native func LiftRides(movement: Int32) -> Bool
  // The floor its record names: its target while it moves, its own at
  // rest; paused, what the record named before (last, < 0: never read).
  public static native func LiftFloor(movement: Int32, target: Int32, active: Int32, last: Int32) -> Int32
}
