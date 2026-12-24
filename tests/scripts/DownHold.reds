// scripts/tandem/DownHold.reds: the phone's key held while our V is down.

// The bar's time at `now` with that key's state heard before it: what the
// hold is ("offered" or not) and what is left of the 120 s.
@addMethod(TandemRevive)
public func VmTestHold(now: Float) -> String {
  this.m_now = now;
  this.CountDown();
  let left = TandemReviveRules.DownLeft(this.m_life, this.BeingRevived(), this.UpOthers(), this.m_now, this.m_quietSince);
  return s"\(this.m_downHold.VmTestOn() ? "offered" : "no hold") \(left)";
}

@addMethod(TandemRevive)
public func VmTestHoldKey(kind: gameinputActionType) -> Void {
  let consumer: ListenerActionConsumer;
  this.m_downHold.OnAction(TandemVmAction(n"PhoneInteract", kind, 1.0), consumer);
}

@addMethod(TandemRevive)
public func VmTestStopCount() -> Void {
  this.StopCount();
}

@addMethod(TandemRevive)
public func VmTestDownAt(at: Float) -> Void {
  this.m_downAt = at;
  this.m_quietSince = at;
}

@addMethod(TandemDownHold)
public func VmTestOn() -> Bool {
  return IsDefined(this.m_player);
}

public class TandemVmTestDownHold {
  // Down since 100 s beside Judy, who is up.
  private static func Down() -> ref<TandemRevive> {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestDownAt(100.0);
    return revive;
  }

  public static func TestHeldGetsUpSooner() -> Void {
    let revive = TandemVmTestDownHold.Down();
    TandemVmEqualStr(revive.VmTestHold(119.0), "no hold 101", "19 s down: not yet");
    TandemVmEqualStr(revive.VmTestHold(120.0), "offered 100", "20 s down");
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    TandemVmEqualStr(revive.VmTestHold(121.0), "offered 99", "the hold begins");
    TandemVmEqualStr(revive.VmTestHold(122.9), "offered 98", "not 2 s yet");
    TandemVmEqualStr(revive.VmTestHold(123.0), "no hold 0", "2 s: the time is over");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "revive: the key held: up beside Judy now, "), "said");
  }

  public static func TestLetGoStartsAgain() -> Void {
    let revive = TandemVmTestDownHold.Down();
    revive.VmTestHold(120.0);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    revive.VmTestHold(120.5);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_RELEASED);
    revive.VmTestHold(122.0);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    TandemVmEqualStr(revive.VmTestHold(122.5), "offered 98", "a new hold");
    TandemVmEqualStr(revive.VmTestHold(124.4), "offered 96", "counted from its own start");
    TandemVmEqualStr(revive.VmTestHold(124.5), "no hold 0", "2 s of it");
  }

  // Everybody down: nothing to hold for, the session's end as it was.
  public static func TestEverybodyDown() -> Void {
    let revive = VmRevive.Scene(1);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestDownAt(100.0);
    TandemVmEqualStr(revive.VmTestHold(130.0), "no hold -1", "nobody up");
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    TandemVmEqualStr(revive.VmTestHold(140.0), "no hold -1", "the key does nothing");
  }

  // Judy begins to revive us under the hold: hers wins; she lets go, and the
  // key must be pressed anew.
  public static func TestAReviveWins() -> Void {
    let revive = TandemVmTestDownHold.Down();
    revive.VmTestHold(120.0);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    revive.VmTestHold(121.0);
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(revive.VmTestHold(122.0), "no hold -1", "she revives us: cancelled");
    TandemVmEqualStr(revive.VmTestHold(125.0), "no hold -1", "still hers");
    TandemVmTestDownHold.NotTaken("the hold got nothing");
    revive.VmTestRevivedBy(2u, 1);
    TandemVmEqualStr(revive.VmTestHold(126.0), "offered 119", "she let go: offered anew");
    TandemVmEqualStr(revive.VmTestHold(129.0), "offered 116", "the old press is forgotten");
  }

  private static func NotTaken(what: String) -> Void {
    TandemVmAssert(!StrContains(TandemVmGetStr("log"), "the key held"), what);
  }

  // The last partner up goes down, or leaves, under the hold: cancelled at
  // once, not at the end of the 2 s.
  public static func TestTheLastPartnerFalls() -> Void {
    let revive = TandemVmTestDownHold.Down();
    revive.VmTestHold(120.0);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    revive.VmTestHold(121.0);
    TandemVmSetInt("life:2", 1);
    TandemVmEqualStr(revive.VmTestHold(122.0), "no hold -1", "she falls: cancelled, the hint gone");
    revive.VmTestHold(123.5);
    TandemVmTestDownHold.NotTaken("and it stays so");
  }

  public static func TestTheLastPartnerLeaves() -> Void {
    let revive = TandemVmTestDownHold.Down();
    revive.VmTestHold(120.0);
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    revive.VmTestHold(121.0);
    let session = VmSession.Get();
    ArrayClear(session.players);
    TandemVmEqualStr(revive.VmTestHold(122.0), "no hold -1", "she leaves: cancelled, the hint gone");
    revive.VmTestHold(123.5);
    TandemVmTestDownHold.NotTaken("and it stays so");
  }

  // Every end of being down goes through StopCount (revived, up, dying, the
  // session over, Stop): the listener and the hint go with it.
  public static func TestGivenBack() -> Void {
    let revive = TandemVmTestDownHold.Down();
    revive.VmTestHold(120.0);
    TandemVmAssert(revive.IsDown(), "down: the phone does not hear it");
    revive.VmTestHoldKey(gameinputActionType.BUTTON_PRESSED);
    revive.VmTestStopCount();
    revive.VmTestState(true, 0, -1000.0, 1u, 121.0);
    TandemVmEqualStr(revive.VmTestHold(123.0), "no hold -1", "up: not offered");
    TandemVmAssert(!revive.IsDown(), "the phone's key is the phone's");
  }

  // A call or a regroup offer has the key: not offered, a hold under way
  // forgotten.
  public static func TestTheKeyIsTaken() -> Void {
    TandemVmAssert(TandemDownHoldRules.Offered(20.0, 100, false), "free");
    TandemVmAssert(!TandemDownHoldRules.Offered(20.0, 100, true), "taken");
    TandemVmAssert(!TandemDownHoldRules.Offered(19.9, 101, false), "too soon");
    TandemVmAssert(!TandemDownHoldRules.Offered(60.0, -1, false), "the time does not run");
  }

  // What the phone hears of its key. A press begun while V is down is never
  // its own, to the release: not the hold that opens it, nor the release
  // that would answer a call come in under it. A call that rings is answered
  // by a press of its own.
  public static func TestThePhoneStaysShut() -> Void {
    let press = gameinputActionType.BUTTON_PRESSED;
    let held = gameinputActionType.BUTTON_HOLD_COMPLETE;
    let release = gameinputActionType.BUTTON_RELEASED;
    TandemVmAssert(TandemDownHoldRules.KeepsFromPhone(press, true, false, false), "down: the press is kept");
    TandemVmAssert(TandemDownHoldRules.KeepsFromPhone(held, true, false, true), "the hold opens nothing");
    TandemVmAssert(TandemDownHoldRules.KeepsFromPhone(release, true, true, true), "a call came in under it: not answered by the release");
    TandemVmAssert(TandemDownHoldRules.KeepsFromPhone(release, false, false, true), "up meanwhile: its release is still kept");
    TandemVmAssert(!TandemDownHoldRules.KeepsFromPhone(press, true, true, false), "a call rings: a press is the phone's");
    TandemVmAssert(!TandemDownHoldRules.KeepsFromPhone(release, true, true, false), "and its release answers");
    TandemVmAssert(!TandemDownHoldRules.KeepsFromPhone(press, false, false, true), "up: the phone's again");
    TandemVmAssert(!TandemDownHoldRules.KeepsFromPhone(held, false, false, false), "and its hold opens it");
    TandemVmAssert(TandemDownHoldRules.KeepsFromPhone(held, true, false, false), "a press from before the fall opens nothing either");
  }
}
