// scripts/tandem/Tips.reds outside the game: the ping key's hint, shown once
// in a quiet moment beside a partner (core/src/comms_rules.cpp TipStep).

public abstract class VmStubsTips {
  // As comms::TipStep: 3 s of calm, 12 s on screen.
  public static func TandemCommsRules_TipStep(owed: Bool, shown: Bool, calm: Bool, pressed: Bool, now: Float, since: Float) -> Int32 {
    if !owed {
      return shown ? 2 : 0;
    }
    if pressed {
      return 3;
    }
    if !calm {
      return shown ? 2 : 0;
    }
    if shown {
      return now - since >= 12.0 ? 3 : 0;
    }
    return now - since >= 3.0 ? 1 : 0;
  }

  public static func TandemCommsRules_TipReach() -> Float {
    return 30.0;
  }

  public static func TandemCommsNative_PingsOn() -> Bool {
    return TandemVmGetInt("pingsOff") == 0;
  }

  // The same as CoopMenu.reds's (the VM takes one of the two, either).
  public static func TandemNative_SetSetting(key: String, value: String) -> Bool {
    TandemVmSetStr("setting:" + key, value);
    TandemVmSetInt("settingsWritten", TandemVmGetInt("settingsWritten") + 1);
    return true;
  }
}

@addMethod(TandemPingTip)
public func VmTestShown() -> Bool {
  return this.m_shown;
}

public class TandemVmTestTips {
  private static func Tip() -> ref<TandemPingTip> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmSession.Join(2u, "Judy");
    VmSession.At(2u, new Vector4(5.0, 0.0, 0.0, 1.0));
    TandemVmSetStr("setting:ping_tip", "on");
    let tip = new TandemPingTip();
    tip.Start(GetGameInstance());
    return tip;
  }

  // Ticks of half a second from `from` to `to`.
  private static func Run(tip: ref<TandemPingTip>, from: Float, to: Float, busy: Bool) -> Void {
    let now = from;
    while now <= to {
      tip.Tick(now, [2u], busy);
      now += 0.5;
    }
  }

  // Shown after 3 s of calm, gone after 12 s, seen for good.
  public static func TestShownOnce() -> Void {
    let tip = TandemVmTestTips.Tip();
    TandemVmTestTips.Run(tip, 100.0, 102.5, false);
    TandemVmAssert(!tip.VmTestShown(), "not at once");
    TandemVmTestTips.Run(tip, 103.0, 114.5, false);
    TandemVmAssert(tip.VmTestShown(), "shown");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "on", "not over yet");
    TandemVmTestTips.Run(tip, 115.0, 115.0, false);
    TandemVmAssert(!tip.VmTestShown(), "gone after its 12 s");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "off", "kept in tandem.ini");
    TandemVmTestTips.Run(tip, 115.5, 150.0, false);
    TandemVmAssert(!tip.VmTestShown(), "never again");
  }

  // Taken off twice by a call: its 12 s are all it gets, all together.
  public static func TestInterruptionsDoNotRestartIt() -> Void {
    let tip = TandemVmTestTips.Tip();
    TandemVmTestTips.Run(tip, 100.0, 108.0, false); // on from 103: 5 s
    TandemVmTestTips.Run(tip, 108.5, 109.0, true);  // off at 108.5: 5.5 s
    TandemVmAssert(!tip.VmTestShown(), "a call: off");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "on", "still owed");
    TandemVmTestTips.Run(tip, 109.5, 114.0, false); // on from 112: 2 s more
    TandemVmAssert(tip.VmTestShown(), "back");
    TandemVmTestTips.Run(tip, 114.5, 115.0, true);  // off at 114.5: 8 s in all
    TandemVmTestTips.Run(tip, 115.5, 121.5, false); // on from 118: 11.5 s
    TandemVmAssert(tip.VmTestShown(), "back again");
    TandemVmTestTips.Run(tip, 122.0, 122.0, false);
    TandemVmAssert(!tip.VmTestShown(), "12 s in all: over");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "off", "seen");
  }

  // The key pressed: known, shown or not.
  public static func TestPressedIsKnown() -> Void {
    let tip = TandemVmTestTips.Tip();
    TandemVmTestTips.Run(tip, 100.0, 105.0, false);
    TandemVmAssert(tip.VmTestShown(), "shown");
    tip.Pressed();
    TandemVmTestTips.Run(tip, 105.5, 105.5, false);
    TandemVmAssert(!tip.VmTestShown(), "gone");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "off", "known");
  }

  // Nobody near, or pings off: nothing.
  public static func TestNotOwed() -> Void {
    let tip = TandemVmTestTips.Tip();
    VmSession.At(2u, new Vector4(80.0, 0.0, 0.0, 1.0));
    TandemVmTestTips.Run(tip, 100.0, 110.0, false);
    TandemVmAssert(!tip.VmTestShown(), "nobody near");
    let off = TandemVmTestTips.Tip();
    TandemVmSetInt("pingsOff", 1);
    TandemVmTestTips.Run(off, 100.0, 110.0, false);
    TandemVmSetInt("pingsOff", 0);
    TandemVmAssert(!off.VmTestShown(), "pings off");
  }
}
