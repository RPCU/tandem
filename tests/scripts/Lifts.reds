// scripts/tandem/Lifts.reds outside the game: what the host tells of a lift
// a quest put at a floor, and who takes its words.
public abstract class VmStubsLifts {
  public static func TandemLiftNative_Jumped(movement: Int32, last: Int32, floor: Int32) -> Bool {
    return movement == 0 && last >= 0 && floor >= 0 && last != floor;
  }

  public static func TandemLiftNative_OnItsWay(movement: Int32) -> Bool {
    return movement >= 2;
  }

  public static func TandemLiftNative_Forget(lift: EntityID) -> Void {}

  public static func TandemLiftNative_Clear() -> Void {}
}

public abstract class TandemVmTestLifts {
  public static func TestTheHostTellsAJumpNotARide() -> Void {
    TandemVmSetStr("fxTold", "");
    let lifts = TandemLifts.New(GetGameInstance());
    let ps = new LiftControllerPS();
    let lift = EntityID.FromHash(7601ul);
    lifts.TellJump(lift, ps, 0, 1, 1u);
    TandemVmEqualStr(TandemVmGetStr("fxTold"), "TandemLiftJump 1 false; ", "put at a floor: told");
    lifts.TellJump(lift, ps, 1, 1, 1u);
    ps.SetMovementState(gamePlatformMovementState.MovingUp);
    lifts.TellJump(lift, ps, 0, 1, 1u);
    lifts.TellJump(lift, new DoorControllerPS(), 0, 1, 1u);
    TandemVmEqualStr(TandemVmGetStr("fxTold"), "TandemLiftJump 1 false; ", "the same floor, a ride, another device: not");
  }

  public static func TestOnItsWayIsNoFailure() -> Void {
    let ps = new LiftControllerPS();
    TandemVmAssert(!TandemLifts.OnItsWay(ps), "it stands");
    ps.SetMovementState(gamePlatformMovementState.MovingDown);
    TandemVmAssert(TandemLifts.OnItsWay(ps), "it moves");
    ps.SetMovementState(gamePlatformMovementState.Paused);
    TandemVmAssert(!TandemLifts.OnItsWay(ps), "a quest holds it: put as the word has it");
    TandemVmAssert(!TandemLifts.OnItsWay(new DoorControllerPS()), "a door");
  }

  public static func TestWhoseWords() -> Void {
    let lifts = TandemLifts.New(GetGameInstance());
    let event: TandemDeviceEvent;
    event.kind = 1;
    event.entity = EntityID.FromHash(7601ul);
    event.cls = TandemLifts.JumpName();
    event.value = 1;
    TandemVmAssert(lifts.Takes(event, false), "a jump, its lift not in our world: taken, nothing done");
    event.cls = TandemLifts.PaceName();
    event.value = 2500;
    TandemVmAssert(lifts.Takes(event, false) && lifts.Takes(event, true), "a pace");
    event.cls = n"LiftControllerPS";
    TandemVmAssert(!lifts.Takes(event, false), "the lift's own state is the devices'");
  }
}
