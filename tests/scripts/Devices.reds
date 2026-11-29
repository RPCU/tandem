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

public class TandemVmTestDevices {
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
}
