// A save loaded inside the session makes every script system anew: each
// starts from "nothing on" and says only a change, while the session still
// has what the old one said last. So each says that nothing is on as it
// starts (session.md, "A save loaded inside the session"). Before, a V
// loaded out of a seat, a Sandevistan or a gunfight in a car stayed so on
// the others' screens.

public abstract class VmStubsLoadedAnew {
  public static func TandemActivity_SetOurs(kind: Int32, flags: Int32, device: Uint64, workspot: Uint64, entry: Int32, anim: CName, position: Vector4, orientation: Quaternion) -> Void {
    TandemVmSetStr("said:activity", s"\(kind) \(flags)");
  }

  public static func TandemNative_SendTimeEffect(abilities: Int32, scale: Float) -> Void {
    TandemVmSetStr("said:time", s"\(abilities) \(RoundF(scale * 100.0))");
    TandemVmSetInt("said:times", TandemVmGetInt("said:times") + 1);
  }

  public static func TandemNative_SendPaused(paused: Bool) -> Void {
    TandemVmSetStr("said:paused", s"\(paused)");
  }

  public static func TandemWheels_SendCombat(mode: Int32, vehicle: Uint32, weapon: TweakDBID) -> Void {
    TandemVmSetStr("said:wheels", s"\(mode) \(vehicle)");
  }
}

public class TandemVmTestLoadedAnew {
  public static func TestOurVIsBusyWithNothing() -> Void {
    let activities = new TandemActivities();
    activities.Start(GetGameInstance(), null);
    TandemVmAssert(Equals(TandemVmGetStr("said:activity"), "0 0"), "no activity said as it starts");
  }

  public static func TestOurVBendsNoTime() -> Void {
    let time = new TandemTime();
    time.Start(GetGameInstance());
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "0 100"), "no slow motion said as it starts");
  }

  public static func TestOurVPausesNobody() -> Void {
    let pause = new TandemPause();
    pause.Start(GetGameInstance());
    TandemVmAssert(Equals(TandemVmGetStr("said:paused"), "false"), "no pause menu said as it starts");
  }

  public static func TestOurVFightsFromNoSeat() -> Void {
    let wheels = new TandemWheelsSync();
    wheels.Start(GetGameInstance());
    TandemVmAssert(Equals(TandemVmGetStr("said:wheels"), "0 0"), "no weapons in a vehicle said as it starts");
  }
}
