// scripts/tandem/PuppetDriving.reds' DrivePuppets outside the game: what a remote
// player's puppet is due each tick, against core's rules (TandemPuppetRules,
// core/src/puppet_rules.cpp).

// The rules as core/src/puppet_rules.cpp answers them; the session's word
// on the puppet's player ("seatChanges", "mirror", "snap").
public abstract class VmStubsPuppets {
  // The plugin's AttachController refusal (hooks.cpp): nothing to keep here.
  public static func TandemNative_KeepPuppetController(player: Uint32, keep: Bool) -> Void {}

  public static func TandemPuppetRules_KeepsBody(mirror: Bool, controlled: Bool, mounted: Bool, inWorkspot: Bool, busy: Bool) -> Bool {
    return !mirror && controlled && !mounted && !inWorkspot && !busy;
  }

  public static func TandemPuppetRules_LookStep(dressed: Bool, lookChanged: Bool, bodyOn: Bool, lookRetryAt: Float, now: Float) -> Int32 {
    if !dressed {
      return 1;
    }
    if lookChanged {
      return 2;
    }
    return !bodyOn && now >= lookRetryAt ? 3 : 0;
  }

  public static func TandemPuppetRules_StandsIn(record: String) -> Bool {
    return StrBeginsWith(record, "Character.TandemPuppet") && NotEquals(record, "Character.TandemPuppetTest");
  }

  public static func TandemPuppetRules_ArmStep(dressed: Bool, heldChanged: Bool, armCheckAt: Float, now: Float) -> Int32 {
    if !dressed {
      return 0;
    }
    if heldChanged {
      return 1;
    }
    return armCheckAt > 0.0 && now >= armCheckAt ? 2 : 0;
  }

  public static func TandemPuppetRules_Reseats(dressed: Bool, seatChanged: Bool) -> Bool {
    return dressed && seatChanged;
  }

  public static func TandemPuppetRules_SeatStep(wantsSeat: Bool, seatRetryAt: Float, seated: Bool, seatCheckAt: Float, now: Float) -> Int32 {
    if wantsSeat && now >= seatRetryAt {
      return 1;
    }
    return seated && seatCheckAt > 0.0 && now >= seatCheckAt ? 2 : 0;
  }

  public static func TandemPuppetRules_FollowsCar(car: Bool, ourWheel: Bool) -> Bool {
    return car && !ourWheel;
  }

  public static func TandemPuppetRules_Posed(dressed: Bool, mirror: Bool) -> Bool {
    return dressed && !mirror;
  }

  public static func TandemPuppetRules_ReattachDue(controlled: Bool, reattachAt: Float, now: Float) -> Bool {
    return !controlled && reattachAt > 0.0 && now > reattachAt;
  }

  public static func TandemPuppetRules_ControllerDue(mirror: Bool, controlled: Bool, wants: Bool) -> Bool {
    return !mirror && !controlled && wants;
  }

  public static func TandemPuppetRules_ArrivalDue(arrivalAt: Float, now: Float) -> Bool {
    return arrivalAt > 0.0 && now >= arrivalAt;
  }

  public static func TandemPuppetRules_ColliderOff(off: Bool, flat: Float, rise: Float) -> Bool {
    if flat < 0.0 || AbsF(rise) > (off ? 3.2 : 2.2) {
      return false;
    }
    return flat <= (off ? 2.5 : 1.5);
  }

  public static func TandemNative_RemoteAppearanceChanges(player: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemNative_RemoteHeldChanges(player: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemNative_RemoteSeatChanges(player: Uint32) -> Int32 {
    return TandemVmGetInt("seatChanges");
  }

  public static func TandemNative_RemoteSeatOwner(player: Uint32) -> Uint32 {
    return 0u;
  }

  // The mirror experiment on: no pose (Pose needs the whole rig).
  public static func TandemNative_IsMirror() -> Bool {
    return true;
  }

  public static func TandemNative_WantsController(player: Uint32) -> Bool {
    return true;
  }

  public static func TandemNative_AttachController(player: Uint32, entity: ref<Entity>) -> Bool {
    TandemVmSetInt("attached", TandemVmGetInt("attached") + 1);
    return true;
  }

  public static func TandemNative_TakeSnap(player: Uint32) -> Bool {
    TandemVmSetInt("snapsAsked", TandemVmGetInt("snapsAsked") + 1);
    return false;
  }
}

// The switch itself is the game's (its components, its AI, vanilla's
// incapacitated state): recorded here, what DriveContact asks of it tested.
@replaceMethod(TandemPuppetDriving)
public static func SetCollider(body: ref<NPCPuppet>, on: Bool) -> String {
  TandemVmSetStr("collider", on ? "on" : "off");
  return " AI collider";
}

@addMethod(TandemSystem)
public func VmTestPuppet(player: Uint32, body: ref<Entity>) -> ref<TandemPuppet> {
  let puppet = new TandemPuppet();
  puppet.player = player;
  puppet.id = body.GetEntityID();
  puppet.dressed = true;
  puppet.bodyOn = true;
  puppet.grouped = true;
  ArrayPush(this.m_puppets, puppet);
  return puppet;
}

@addMethod(TandemSystem)
public func VmTestDrive() -> Void {
  TandemPuppetDriving.DrivePuppets(this);
}

public class TandemVmTestPuppets {
  // Off a seat: its movement controller back once on foot, half a second
  // on; its arrival faded in when due; a snap asked of a controlled body
  // only.
  public static func TestControllerBackAndArrival() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.reattachAt = 1.0;
    puppet.arrivalAt = 2.0;
    TandemVmSetTime(0.5);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("attached"), 0, "not yet: not on foot long enough");
    TandemVmEqualInt(TandemVmGetInt("snapsAsked"), 0, "no snap asked of a body not controlled");
    TandemVmSetTime(1.5);
    system.VmTestDrive();
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "back on foot: its controller back");
    TandemVmAssert(puppet.controlled && puppet.reattachAt == 0.0, "controlled, once");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: on foot again, movement controller back (true)", "said");
    TandemVmEqualInt(TandemVmGetInt("snapsAsked"), 1, "a snap asked now it is controlled");
    TandemVmSetTime(2.5);
    system.VmTestDrive();
    TandemVmAssert(puppet.arrivalAt == 0.0, "arrived");
    TandemVmEqualStr(TandemVmGetStr("log"), "player 5: arrived, faded in", "faded in, said");
    let shown = (system.Visibility() as VmVisibility).vmLog;
    TandemVmEqualStr(shown[ArraySize(shown) - 1], "-5 arrival", "its arrival's hide lifted");
  }

  // Our V on the puppet's spot: its collider off, said once; on again once
  // our V is 2.5 m away (players.md, "Two Vs on one spot").
  public static func TestColliderOffWhileTouching() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9103ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let ours = VmScene.Player(9104ul, new Vector4(0.0, 4.5, 0.2, 1.0));
    let puppet = system.VmTestPuppet(7u, body);
    TandemVmSetTime(1.0);
    system.VmTestDrive();
    TandemVmAssert(puppet.colliderOff, "touching: off");
    TandemVmEqualStr(TandemVmGetStr("collider"), "off", "switched off");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "player 7: its collider off (our V 0.5"), "said");
    TandemVmSetStr("log", "");
    TandemVmPlace(ours, EntityID.FromHash(9104ul), new Vector4(0.0, 3.0, 0.0, 1.0), 0.0);
    system.VmTestDrive();
    TandemVmAssert(puppet.colliderOff, "2 m apart: still off");
    TandemVmEqualStr(TandemVmGetStr("log"), "", "nothing said");
    TandemVmPlace(ours, EntityID.FromHash(9104ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    system.VmTestDrive();
    TandemVmAssert(!puppet.colliderOff, "5 m apart: on again");
    TandemVmEqualStr(TandemVmGetStr("collider"), "on", "switched on");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "player 7: its collider on again (our V 5"), "said");
  }

  // Its player's seat changed, to none: on foot, the no-seat hide lifted.
  public static func TestReseatOnFoot() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(9102ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(6u, body);
    TandemVmSetTime(1.0);
    system.VmTestDrive();
    TandemVmEqualInt(puppet.seatChanges, 0, "no change: no reseat");
    TandemVmSetInt("seatChanges", 1);
    system.VmTestDrive();
    TandemVmEqualInt(puppet.seatChanges, 1, "the change taken");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "player 6: on foot"), "on foot, said");
    TandemVmAssert(!puppet.wantsSeat, "no seat wanted");
    let shown = (system.Visibility() as VmVisibility).vmLog;
    TandemVmAssert(ArrayContains(shown, "-6 noseat"), "the no-seat hide lifted");
  }
}
