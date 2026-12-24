// The exact clocks (TandemClock.WorldSeconds, RealSeconds, Between) at a
// save's world time, outside the game: at 75 000 s a float clock moves by
// 1/128 s, past 262 144 s by 1/32 s, as much as a frame. A step between two
// frames read exactly; our V's velocity sent from them (System.reds
// SampleLocal) right at 30 states a second.

public abstract class VmStubsClocks {
  // Our V's state as sent: its velocity along x, each.
  public static func TandemNative_SendLocalState(position: Vector4, orientation: Quaternion, velocity: Vector4, locomotion: Int32, flags: Int32) -> Void {
    TandemVmSetStr("sent", TandemVmGetStr("sent") + s"\(velocity.X) ");
  }

  public static func TandemNative_SceneAnimation() -> Bool {
    return false;
  }
}

@addMethod(TandemSystem)
public func VmTestSample() -> Void {
  this.SampleLocal();
}

// Our world slowed to vmFactor (1.0: no dilation).
public class VmClockTimes extends TimeSystem {
  public let vmFactor: Float;

  public func IsTimeDilationActive(opt reason: CName) -> Bool {
    return this.vmFactor != 1.0;
  }

  public func GetActiveTimeDilation(opt reason: CName, opt ignoreCurves: Bool) -> Float {
    return this.vmFactor;
  }
}

public class TandemVmTestClocks {
  // Frames at 60 a second from `from` seconds: each step read exactly; the
  // float clock's (TandemClock.World) is off by up to its own step.
  private static func Steps(from: Double) -> Int32 {
    let game = GetGameInstance();
    TandemVmSetTimeExact(from);
    let last = TandemClock.WorldSeconds(game);
    let lastFloat = TandemClock.World(game);
    let worstFloat = 0.0;
    let k = 1;
    while k <= 120 {
      TandemVmSetTimeExact(from + Cast<Double>(k) / 60.0d);
      let now = TandemClock.WorldSeconds(game);
      let step = TandemClock.Between(last, now);
      TandemVmAssert(AbsF(step - 1.0 / 60.0) < 0.00001, s"frame \(k) at \(from) s: step \(step)");
      TandemVmAssert(AbsF(TandemClock.Between(TandemClock.RealSeconds(game), now)) < 0.00001, "real and world read the same VM clock");
      let floatNow = TandemClock.World(game);
      worstFloat = MaxF(worstFloat, AbsF(floatNow - lastFloat - 1.0 / 60.0));
      last = now;
      lastFloat = floatNow;
      k += 1;
    }
    return Cast<Int32>(worstFloat * 1000.0);
  }

  public static func TestAFramesStepIsExactAt75000s() -> Void {
    let worst = TandemVmTestClocks.Steps(75000.0d);
    TandemVmAssert(worst >= 3, s"the float clock's step off by \(worst) ms (1/128 s apart)");
  }

  public static func TestAFramesStepIsExactAt300000s() -> Void {
    let worst = TandemVmTestClocks.Steps(300000.0d);
    TandemVmAssert(worst >= 14, s"the float clock's step off by \(worst) ms (1/32 s apart)");
  }

  // Our V walks 10 m/s along x, our game at 60 frames a second: each state
  // sent (30 a second) carries 10 m/s, at either world time.
  private static func Walk(from: Double) -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = new TandemSystem();
    TandemVmSetStr("sent", "");
    let k = 0;
    while k <= 60 {
      let t = Cast<Double>(k) / 60.0d;
      TandemVmSetTimeExact(from + t);
      TandemVmPlace(player, EntityID.FromHash(1ul), new Vector4(10.0 * Cast<Float>(t), 0.0, 0.0, 1.0), 0.0);
      system.VmTestSample();
      k += 1;
    }
    let sent = StrSplit(TandemVmGetStr("sent"), " ");
    // The first state has no velocity yet; the split's last entry is empty.
    TandemVmAssert(ArraySize(sent) >= 30, s"\(ArraySize(sent) - 1) states sent at \(from) s");
    let i = 1;
    while i < ArraySize(sent) - 1 {
      let speed = StringToFloat(sent[i]);
      TandemVmAssert(AbsF(speed - 10.0) < 0.1, s"state \(i) at \(from) s: \(speed) m/s");
      i += 1;
    }
  }

  public static func TestOurVelocityIsRightAt75000s() -> Void {
    TandemVmTestClocks.Walk(75000.0d);
  }

  public static func TestOurVelocityIsRightAt300000s() -> Void {
    TandemVmTestClocks.Walk(300000.0d);
  }

  // A car's velocity for the others' games: what it moves by in real time.
  public static func TestACarsRealVelocity() -> Void {
    let times = new VmClockTimes();
    TandemVmSet("GetTimeSystem", times);
    let physics = new Vector4(25.0, -4.0, 0.0, 0.0);
    times.vmFactor = 1.0;
    let said = TandemClock.RealVelocity(GetGameInstance(), physics);
    TandemVmAssert(said.X == 25.0 && said.Y == -4.0, "no slow motion: as it reads");
    times.vmFactor = 0.03;
    said = TandemClock.RealVelocity(GetGameInstance(), physics);
    TandemVmAssert(AbsF(said.X - 0.75) < 0.001 && AbsF(said.Y + 0.12) < 0.001, "a scan's: it crawls, and is said to");
    times.vmFactor = 0.0;
    said = TandemClock.RealVelocity(GetGameInstance(), physics);
    TandemVmAssert(said.X == 0.0, "stopped");
  }
}
