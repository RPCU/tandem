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

  public static func TandemNative_SetSetting(key: String, value: String) -> Bool {
    TandemVmSetStr("setting:" + key, value);
    return true;
  }

  // The hint bar: what it shows.
  public static func TandemText_Hint(game: GameInstance, source: CName, action: CName, show: Bool, label: String, hold: inkInputHintHoldIndicationType) -> Void {
    TandemVmSetStr("hint", show ? NameToString(action) + ": " + label : "");
  }
}

public class TandemVmTestTips {
  private static func Tip() -> ref<TandemPingTip> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmSession.Join(2u, "Judy");
    VmSession.At(2u, new Vector4(5.0, 0.0, 0.0, 1.0));
    TandemVmSetStr("setting:ping_tip", "on");
    TandemVmSetStr("hint", "");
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

  // Shown with the key's own action, gone after 12 s, seen for good.
  public static func TestShownOnce() -> Void {
    let tip = TandemVmTestTips.Tip();
    TandemVmTestTips.Run(tip, 100.0, 102.5, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "not at once");
    TandemVmTestTips.Run(tip, 103.0, 105.0, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "TagButton: Mark what you look at for your partners", "shown");
    TandemVmTestTips.Run(tip, 105.5, 120.0, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "gone");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "off", "kept in tandem.ini");
    TandemVmTestTips.Run(tip, 120.5, 150.0, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "never again");
  }

  // A call takes it off, still owed; the key pressed, it is known.
  public static func TestHiddenThenKnown() -> Void {
    let tip = TandemVmTestTips.Tip();
    TandemVmTestTips.Run(tip, 100.0, 105.0, false);
    TandemVmTestTips.Run(tip, 105.5, 106.0, true);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "a call: off");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "on", "still owed");
    TandemVmTestTips.Run(tip, 106.5, 112.0, false);
    TandemVmAssert(StrLen(TandemVmGetStr("hint")) > 0, "back");
    tip.Pressed();
    TandemVmTestTips.Run(tip, 112.5, 112.5, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "pressed: gone");
    TandemVmEqualStr(TandemVmGetStr("setting:ping_tip"), "off", "known");
  }

  // Nobody near, or pings off: nothing.
  public static func TestNotOwed() -> Void {
    let tip = TandemVmTestTips.Tip();
    VmSession.At(2u, new Vector4(80.0, 0.0, 0.0, 1.0));
    TandemVmTestTips.Run(tip, 100.0, 110.0, false);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "nobody near");
    let off = TandemVmTestTips.Tip();
    TandemVmSetInt("pingsOff", 1);
    TandemVmTestTips.Run(off, 100.0, 110.0, false);
    TandemVmSetInt("pingsOff", 0);
    TandemVmEqualStr(TandemVmGetStr("hint"), "", "pings off");
  }
}
