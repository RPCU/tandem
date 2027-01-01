// scripts/tandem/Devices.reds outside the game: a device's quickhack, on
// every copy (docs/architecture/devices.md). Our V's hack told once, its
// end not again; another player's not played on a copy that is not in our
// world; each of the game's action classes known by its kind.

public abstract class VmStubsDevices {
  // Our V's hacks queued since the last call (the Notify wrap's queue).
  public static func TandemDeviceNative_TakeOurHacks() -> array<TandemDeviceHack> {
    let session = TandemVmGet("deviceHacks") as VmDeviceHacks;
    let none: array<TandemDeviceHack>;
    if !IsDefined(session) {
      return none;
    }
    let taken = session.ours;
    session.ours = none;
    return taken;
  }

  // devices::OurHackEnds, as core has it.
  public static func TandemDeviceNative_OurHackEnds(seconds: Float, until: Float, now: Float) -> Bool {
    if !(until > 0.0) {
      return false;
    }
    if !(seconds > 0.0) {
      return now < until + 1.0;
    }
    return AbsF(now - until) <= 0.5;
  }

  public static func TandemDeviceNative_TakeHacks() -> array<TandemDeviceHack> {
    let session = TandemVmGet("deviceHacks") as VmDeviceHacks;
    let none: array<TandemDeviceHack>;
    if !IsDefined(session) {
      return none;
    }
    let taken = session.theirs;
    session.theirs = none;
    return taken;
  }

  // What was told: how many, the last one's kind and length.
  public static func TandemDeviceNative_SendHack(entity: EntityID, cls: CName, kind: Int32, action: TweakDBID, program: TweakDBID, seconds: Float) -> Void {
    TandemVmSetInt("hacksSent", TandemVmGetInt("hacksSent") + 1);
    TandemVmSetStr("hackSent", s"\(EntityID.GetHash(entity)) \(NameToString(cls)) kind \(kind) \(seconds) s");
  }

  // As core devices::Turned.
  public static func TandemDeviceNative_Turned(controlled: Bool, attitudeChanged: Bool, questForced: Bool, questFriendly: Bool) -> Bool {
    return controlled || (attitudeChanged && (!questForced || questFriendly));
  }

  // As core devices::ReplayOf.
  public static func TandemDeviceNative_ReplayOf(loaded: Bool, playingLeft: Float) -> Int32 {
    if !loaded {
      return 1;
    }
    return playingLeft > 0.0 ? 2 : 0;
  }

  // As core devices::Matches (nothing exposed or paused here), ClosesItself,
  // OwnFlags, ToldFlags (no hack here).
  public static func TandemDeviceNative_Matches(flags: Int32, wanted: Int32, exposedByDefault: Bool, canPause: Bool) -> Bool {
    return flags == wanted;
  }

  public static func TandemDeviceNative_ClosesItself(automaticDoor: Bool, flags: Int32, wanted: Int32) -> Bool {
    return automaticDoor && (flags & 1) == 0 && (wanted & 1) != 0 && (flags | 1) == wanted;
  }

  public static func TandemDeviceNative_OwnFlags(automaticDoor: Bool, flags: Int32) -> Int32 {
    return automaticDoor ? flags - (flags & 1) : flags;
  }

  public static func TandemDeviceNative_ToldFlags(flags: Int32, ended: Float) -> Int32 {
    return flags;
  }

  public static func TandemNative_UseDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32) -> Void {
    TandemVmSetStr("device", TandemVmGetStr("device") + s"use \(flags); ");
  }

  public static func TandemNative_AskDevice(entity: EntityID, cls: CName, status: Int32, flags: Int32, value: Int32) -> Void {
    TandemVmSetStr("device", TandemVmGetStr("device") + s"ask \(flags); ");
  }
}

// The states a test put here, in place of the persistency system's.
@wrapMethod(TandemDevices)
private func StateOf(device: ref<TandemDevice>) -> ref<ScriptableDeviceComponentPS> {
  let door = TandemVmGet("door") as DoorControllerPS;
  return IsDefined(door) ? door : wrappedMethod(device);
}

// (Its blackboard is not the VM's.)
@wrapMethod(NetworkSystem)
public final static func QuickHacksExposedByDefault(gameInstance: GameInstance) -> Bool {
  return false;
}

// Its bits that are a door's own (the rest asks its network).
@wrapMethod(TandemDevices)
private static func FlagsOf(ps: ref<ScriptableDeviceComponentPS>) -> Int32 {
  let door = TandemVmGet("door") as DoorControllerPS;
  if IsDefined(door) {
    return (door.IsOpen() ? 1 : 0) + (door.IsLocked() ? 2 : 0);
  }
  return wrappedMethod(ps);
}

// What our copy is made, in place of its quest actions.
@wrapMethod(TandemDevices)
private func Apply(device: ref<TandemDevice>, ps: ref<ScriptableDeviceComponentPS>, status: Int32, flags: Int32, value: Int32, quiet: Bool, by: Uint32) -> Void {
  let door = TandemVmGet("door") as DoorControllerPS;
  if IsDefined(door) {
    TandemVmSetStr("device", TandemVmGetStr("device") + s"made \(flags); ");
    door.SetIsLocked((flags & 2) != 0);
    return;
  }
  wrappedMethod(device, ps, status, flags, value, quiet, by);
}

@addMethod(DoorControllerPS)
public func VmDoor(lift: Bool, open: Bool, locked: Bool) -> Void {
  this.m_isLiftDoor = lift;
  this.m_isOpened = open;
  this.m_isLocked = locked;
}

// A look at the test's door; `word`: the host's word on it (-1: none).
@addMethod(TandemDevices)
public func VmTestLook(now: Float, word: Int32) -> Void {
  let device = this.Track(EntityID.FromHash(7601ul), n"DoorControllerPS");
  device.known = word >= 0;
  device.wantStatus = TandemDevices.StatusOf(TandemVmGet("door") as DoorControllerPS);
  device.wantFlags = Max(word, 0);
  device.wantValue = -1;
  this.Look(device, now, false);
}

public class VmDeviceHacks {
  public let ours: array<TandemDeviceHack>;
  public let theirs: array<TandemDeviceHack>;

  public static func Register() -> ref<VmDeviceHacks> {
    let session = new VmDeviceHacks();
    TandemVmSet("deviceHacks", session);
    return session;
  }

  public static func Hack(entity: Uint64, kind: Int32, seconds: Float, player: Uint32) -> TandemDeviceHack {
    let hack: TandemDeviceHack;
    hack.player = player;
    hack.entity = EntityID.FromHash(entity);
    hack.cls = n"TVControllerPS";
    hack.kind = kind;
    hack.action = t"DeviceAction.MalfunctionClassHack";
    hack.program = TDBID.None();
    hack.seconds = seconds;
    hack.left = seconds;
    return hack;
  }
}

@addMethod(TandemDevices)
public func VmTestSession(you: Uint32, host: Bool) -> Void {
  this.m_you = you;
  this.m_host = host;
}

@addMethod(TandemDevices)
public func VmTestHacks(now: Float) -> Void {
  this.Hacks(now);
}

@addMethod(TandemDevices)
public func VmTestFollowed() -> Int32 {
  return ArraySize(this.m_devices);
}

@addMethod(TandemDevices)
public func VmTestHackUntil(entity: Uint64) -> Float {
  let device = this.Find(EntityID.FromHash(entity), n"TVControllerPS");
  return IsDefined(device) ? device.hackUntil : -1.0;
}

@addMethod(TandemDevices)
public func VmTestRole() -> String {
  return s"\(this.m_you) \(this.m_host)";
}

public class TandemVmTestDevices {
  // The recorder, solo (recorder_full): our game looks at its devices as
  // the host, player 1, and hears no hack (dropped, as out of a session);
  // its end leaves no role for the session's first tick to find.
  public static func TestRecordingSoloLooksAsTheHost() -> Void {
    VmScene.Reset();
    let hacks = VmDeviceHacks.Register();
    let devices = new TandemDevices();
    devices.RecordTick(10.0);
    TandemVmEqualStr(devices.VmTestRole(), "1 true", "player 1, the host");
    ArrayPush(hacks.ours, VmDeviceHacks.Hack(7501ul, 0, 5.0, 0u));
    devices.Drain();
    TandemVmEqualInt(TandemVmGetInt("hacksSent"), 0, "no hack told");
    TandemVmEqualInt(ArraySize(hacks.ours), 0, "dropped, not kept for later");
    devices.RecordEnd();
    TandemVmEqualStr(devices.VmTestRole(), "0 false", "no role once it ends");
  }

  // Our V's distraction: told once, with its kind and length, and our copy
  // plays it until then; an overload's end (the same action again, at no
  // length, within a second of its end) is not told as another.
  public static func TestOurHackTold() -> Void {
    VmScene.Reset();
    let hacks = VmDeviceHacks.Register();
    let devices = new TandemDevices();
    devices.VmTestSession(2u, false);
    ArrayPush(hacks.ours, VmDeviceHacks.Hack(7301ul, 0, 12.0, 0u));
    devices.VmTestHacks(100.0);
    TandemVmEqualInt(TandemVmGetInt("hacksSent"), 1, "told once");
    TandemVmEqualStr(TandemVmGetStr("hackSent"), "7301 TVControllerPS kind 0 12 s", "its device, kind and length");
    TandemVmAssert(devices.VmTestHackUntil(7301ul) == 112.0, "our copy plays it for its length");
    devices.VmTestHacks(101.0);
    TandemVmEqualInt(TandemVmGetInt("hacksSent"), 1, "nothing more to tell");
    ArrayPush(hacks.ours, VmDeviceHacks.Hack(7302ul, 2, 6.0, 0u));
    devices.VmTestHacks(200.0);
    ArrayPush(hacks.ours, VmDeviceHacks.Hack(7302ul, 2, 0.0, 0u));
    devices.VmTestHacks(206.5);
    TandemVmEqualInt(TandemVmGetInt("hacksSent"), 2, "an overload's end is not another overload");
    ArrayPush(hacks.ours, VmDeviceHacks.Hack(7302ul, 2, 0.0, 0u));
    devices.VmTestHacks(230.0);
    TandemVmEqualInt(TandemVmGetInt("hacksSent"), 3, "a later one is");
  }

  // Another player's hack of a device not in our world: not played (its
  // state follows the session's word), nothing kept of it, no lesser path.
  public static func TestTheirHackNotHere() -> Void {
    VmScene.Reset();
    let hacks = VmDeviceHacks.Register();
    let devices = new TandemDevices();
    devices.VmTestSession(2u, false);
    ArrayPush(hacks.theirs, VmDeviceHacks.Hack(7401ul, 0, 10.0, 3u));
    devices.VmTestHacks(50.0);
    TandemVmEqualInt(devices.VmTestFollowed(), 0, "not followed");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }

  // Each of the game's actions a copy plays, by its kind; the rest none.
  public static func TestHackKinds() -> Void {
    TandemVmEqualInt(TandemDevices.HackKindOf(new QuickHackDistraction()), 0, "a distraction");
    TandemVmEqualInt(TandemDevices.HackKindOf(new GlitchScreen()), 1, "a screen's glitch");
    TandemVmEqualInt(TandemDevices.HackKindOf(new OverloadDevice()), 2, "an overload");
    TandemVmEqualInt(TandemDevices.HackKindOf(new ActivateDevice()), 3, "an activation");
    TandemVmEqualInt(TandemDevices.HackKindOf(new QuickHackAoeDamage()), 4, "a radio's blast");
    TandemVmEqualInt(TandemDevices.HackKindOf(new QuickHackHighPitchNoise()), 5, "its noise");
    TandemVmEqualInt(TandemDevices.HackKindOf(new QuickHackToggleON()), -1, "a switch is its state's");
    TandemVmEqualInt(TandemDevices.HackKindOf(null), -1, "none");
  }

  // A camera or turret turned: the player's Friendly Mode (the game's
  // SetDeviceFriendly sets IsAttitudeChanged) is a turn; a quest's force of
  // the same flag to "hostile" or "neutral" is none (q112, q115, q301,
  // mq015), to "friendly" or "player" one; a player's turn after a quest's
  // is a turn again (pass 5, 2026-12-15).
  public static func TestTurnedByAPlayerOrAQuest() -> Void {
    let turret = new SecurityTurretControllerPS();
    TandemVmAssert(!TandemDevices.Turned(turret), "untouched: not turned");
    // Friendly Mode: the PS's SetDeviceAttitude (our wrap), then the flag.
    TandemDevices.PlayerTurned(turret);
    turret.SetIsAttitudeChanged(true);
    TandemVmAssert(TandemDevices.Turned(turret), "Friendly Mode turns it");
    let camera = new SurveillanceCameraControllerPS();
    // A quest forces a hostile group: the same flag, no turn.
    TandemDevices.QuestForced(camera, false);
    camera.SetIsAttitudeChanged(true);
    TandemVmAssert(!TandemDevices.Turned(camera), "a quest's hostile force is no turn");
    // A quest forces the player's group: a turn.
    TandemDevices.QuestForced(camera, true);
    TandemVmAssert(TandemDevices.Turned(camera), "a quest's force to a friendly group is");
    // A quest's hostile force, then a player's Friendly Mode: turned.
    TandemDevices.QuestForced(camera, false);
    TandemDevices.PlayerTurned(camera);
    TandemVmAssert(TandemDevices.Turned(camera), "a player's turn after a quest's");
    // The vanilla flag cleared (its security system on again): not turned.
    camera.SetIsAttitudeChanged(false);
    TandemVmAssert(!TandemDevices.Turned(camera), "the flag cleared");
  }

  // A lift's door our own lift locks is not our V's doing: the host is not told,
  // and ours goes back to its word if it stays so. What our V does to it is,
  // the lock as the host's. Any other door's lock is told as ever.
  public static func TestALiftsDoorIsItsOwnLiftsToLock() -> Void {
    VmScene.Reset();
    let door = new DoorControllerPS();
    TandemVmSet("door", door);
    let devices = new TandemDevices();
    devices.VmTestSession(2u, false);
    door.VmDoor(true, false, false);
    devices.VmTestLook(10.0, 0);
    TandemVmSetStr("device", "");
    door.VmDoor(true, false, true);
    devices.VmTestLook(20.0, 0);
    TandemVmEqualStr(TandemVmGetStr("device"), "", "locked by our lift: not told");
    devices.VmTestLook(21.0, 0);
    TandemVmEqualStr(TandemVmGetStr("device"), "", "not put back at once: our lift may be first");
    devices.VmTestLook(22.5, 0);
    TandemVmEqualStr(TandemVmGetStr("device"), "made 0; ", "still so: the host's word");
    devices.VmTestLook(30.0, 0);
    TandemVmEqualStr(TandemVmGetStr("device"), "made 0; ", "as the host's: no more");
    // Our V opens it, the host's locked.
    TandemVmSetStr("device", "");
    door.VmDoor(true, false, true);
    devices.VmTestLook(40.0, 2);
    door.VmDoor(true, true, false);
    devices.VmTestLook(41.0, 2);
    TandemVmEqualStr(TandemVmGetStr("device"), "use 3; ", "opened: told, its lock the host's");
  }

  // No word of the host's yet: it is asked, and answers when its own differs.
  public static func TestALiftsDoorWithNoWordIsAskedAbout() -> Void {
    VmScene.Reset();
    let door = new DoorControllerPS();
    TandemVmSet("door", door);
    let devices = new TandemDevices();
    devices.VmTestSession(2u, false);
    door.VmDoor(true, false, false);
    devices.VmTestLook(10.0, -1);
    TandemVmSetStr("device", "");
    door.VmDoor(true, false, true);
    devices.VmTestLook(20.0, -1);
    TandemVmEqualStr(TandemVmGetStr("device"), "ask 2; ", "asked, not made so");
  }

  public static func TestAnotherDoorsLockIsTold() -> Void {
    VmScene.Reset();
    let door = new DoorControllerPS();
    TandemVmSet("door", door);
    let devices = new TandemDevices();
    devices.VmTestSession(2u, false);
    door.VmDoor(false, false, true);
    devices.VmTestLook(10.0, 2);
    TandemVmSetStr("device", "");
    door.VmDoor(false, false, false);
    devices.VmTestLook(20.0, 2);
    TandemVmEqualStr(TandemVmGetStr("device"), "use 0; ", "our V unlocked it");
  }
}
