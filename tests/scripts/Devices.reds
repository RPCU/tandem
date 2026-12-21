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
}
