// scripts/tandem/DownPing.reds: a tap of the phone's key while our V is down
// marks what it looks at.

@addMethod(TandemDownPing)
public func VmTestKey(kind: gameinputActionType) -> Void {
  let consumer: ListenerActionConsumer;
  this.OnAction(TandemVmAction(n"PhoneInteract", kind, 1.0), consumer);
}

@addMethod(TandemDownPing)
public func VmTestOn() -> Bool {
  return IsDefined(this.m_player);
}

@addMethod(TandemDownPing)
public func VmTestTapped() -> Bool {
  return this.m_tapped;
}

@addMethod(TandemRevive)
public func VmTestDownPing() -> Bool {
  this.DownPing();
  return this.m_downPing.VmTestOn();
}

@addMethod(TandemRevive)
public func VmTestEndDownPing() -> Bool {
  this.EndDownPing();
  return this.m_downPing.VmTestOn();
}

public abstract class VmStubsDownPing {
  // As core/src/revive.cpp Held.
  public static func TandemReviveRules_Held(life: Int32, release: Bool) -> Bool {
    return life != 0 && !release;
  }
}

public class TandemVmTestDownPing {
  // A tap marks; the hold that gets V up does not, nor its release.
  public static func TestATapIsNoHold() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let ping = new TandemDownPing();
    ping.Tick(GetGameInstance(), true);
    TandemVmAssert(ping.VmTestOn(), "offered");
    ping.VmTestKey(gameinputActionType.BUTTON_PRESSED);
    TandemVmAssert(!ping.VmTestTapped(), "at its release");
    ping.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    TandemVmAssert(ping.VmTestTapped(), "a tap");
    ping.Tick(GetGameInstance(), true);
    TandemVmAssert(!ping.VmTestTapped(), "once");
    ping.VmTestKey(gameinputActionType.BUTTON_PRESSED);
    ping.VmTestKey(gameinputActionType.BUTTON_HOLD_COMPLETE);
    ping.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    TandemVmAssert(!ping.VmTestTapped(), "a hold");
    ping.VmTestKey(gameinputActionType.BUTTON_PRESSED);
    ping.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    ping.Tick(GetGameInstance(), false);
    TandemVmAssert(!ping.VmTestOn() && !ping.VmTestTapped(), "up meanwhile: nothing marked, the hint gone");
  }

  // Offered while down with a partner up, and only then.
  public static func TestWhenItIsOffered() -> Void {
    let revive = VmRevive.Scene(0);
    TandemVmSetInt("pingsOff", 0);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    TandemVmAssert(!revive.VmTestDownPing(), "up: the ping key's own");
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    TandemVmAssert(revive.VmTestDownPing(), "down");
    revive.VmTestState(true, 2, -1000.0, 1u, 100.0);
    TandemVmAssert(revive.VmTestDownPing(), "out: still there to see");
    TandemVmSetInt("life:2", 1);
    TandemVmAssert(!revive.VmTestDownPing(), "nobody up to tell");
    TandemVmSetInt("life:2", 0);
    TandemVmSetInt("pingsOff", 1);
    TandemVmAssert(!revive.VmTestDownPing(), "pings off");
    TandemVmSetInt("pingsOff", 0);
    TandemVmAssert(revive.VmTestDownPing(), "on again");
    TandemVmAssert(!revive.VmTestEndDownPing(), "a real death, or the session over");
  }
}
