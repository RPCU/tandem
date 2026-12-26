// Menus and the world's time (scripts/tandem/Time.reds, "our menus"): with
// another player in the session none slows or stops our world, whoever hosts.

public abstract class VmStubsTimeMenus {
  // The wheels' and the phone's reason; no other profile has one here.
  public static func TweakDBInterface_GetCName(path: TweakDBID, defaultValue: CName) -> CName {
    return path == t"timeSystem.radialMenu.reason" ? n"vmWheel" : defaultValue;
  }
}

// The dilations on now, by reason, each at a factor.
public class VmTimes extends TimeSystem {
  public let vmReasons: array<CName>;
  public let vmFactors: array<Float>;
  // Our V's own factor given back, by reason.
  public let vmFreed: array<CName>;

  public func Put(reason: CName, factor: Float) -> Void {
    ArrayPush(this.vmReasons, reason);
    ArrayPush(this.vmFactors, factor);
  }

  public func IsTimeDilationActive(opt reason: CName) -> Bool {
    return IsNameValid(reason) ? ArrayContains(this.vmReasons, reason) : ArraySize(this.vmReasons) > 0;
  }

  public func IsPausedState() -> Bool {
    return false;
  }

  public func GetActiveTimeDilation(opt reason: CName, opt ignoreCurves: Bool) -> Float {
    let factor = 1.0;
    let i = 0;
    while i < ArraySize(this.vmReasons) {
      if !IsNameValid(reason) || Equals(this.vmReasons[i], reason) {
        factor = MinF(factor, this.vmFactors[i]);
      }
      i += 1;
    }
    return factor;
  }

  public func UnsetTimeDilation(reason: CName, opt easeOutCurve: CName) -> Void {
    let i = ArrayFindFirst(this.vmReasons, reason);
    if i >= 0 {
      ArrayErase(this.vmReasons, i);
      ArrayErase(this.vmFactors, i);
    }
  }

  public func UnsetTimeDilationOnLocalPlayerZero(reason: CName, opt easeOutCurve: CName) -> Void {
    ArrayPush(this.vmFreed, reason);
  }
}

@addMethod(TandemTime)
public func VmTestMenus(game: GameInstance, times: ref<TimeSystem>) -> Void {
  this.m_game = game;
  if TandemTime.SharedWorld() {
    this.DropMenus(times);
  }
}

@addMethod(TandemTime)
public func VmTestActive(times: ref<TimeSystem>) -> String {
  return this.Active(times);
}

public class TandemVmTestTimeMenus {
  private static func Begin(host: Bool, others: Int32) -> ref<VmTimes> {
    VmScene.Reset();
    TandemVmSetInt("started", 1);
    TandemVmSetInt("host", host ? 1 : 0);
    let i = 0;
    while i < others {
      VmSession.Join(Cast<Uint32>(i + 5), "Rook");
      i += 1;
    }
    let times = new VmTimes();
    TandemVmSet("GetTimeSystem", times);
    return times;
  }

  // Whoever hosts, as soon as another player is in; alone, never.
  public static func TestOneRule() -> Void {
    TandemVmTestTimeMenus.Begin(false, 1);
    TandemVmAssert(TandemTime.SharedWorld() && TandemTime.WheelsKeepWorld(), "a guest's world is shared");
    TandemVmSetInt("host", 1);
    TandemVmAssert(TandemTime.SharedWorld() && TandemTime.WheelsKeepWorld(), "a host's too");
    TandemVmSetInt("started", 0);
    TandemVmAssert(!TandemTime.SharedWorld(), "no session: single player's menus");
  }

  public static func TestAlone() -> Void {
    let times = TandemVmTestTimeMenus.Begin(true, 0);
    times.Put(n"WorldMap", 0.0);
    let time = new TandemTime();
    time.VmTestMenus(GetGameInstance(), times);
    TandemVmAssert(times.IsTimeDilationActive(n"WorldMap"), "alone, the map stops our world");
  }

  // A guest's map, shop, popup and breach screen: its world runs on (the
  // partner in its car, the people it runs). A time ability is no menu.
  public static func TestAGuestsStopsGo() -> Void {
    let times = TandemVmTestTimeMenus.Begin(false, 1);
    times.Put(n"WorldMap", 0.0);
    times.Put(n"VendorStash", 0.0);
    times.Put(n"UI_TutorialPopup", 0.0);
    times.Put(n"minigame", 0.0);
    times.Put(n"vmWheel", 0.1);
    times.Put(n"focusMode", 0.2);
    let time = new TandemTime();
    time.VmTestMenus(GetGameInstance(), times);
    TandemVmEqualInt(ArraySize(times.vmReasons), 1, "one left");
    TandemVmAssert(times.IsTimeDilationActive(n"focusMode"), "the scanner's");
    TandemVmAssert(ArraySize(times.vmFreed) == 2 && ArrayContains(times.vmFreed, n"VendorStash") && ArrayContains(times.vmFreed, n"vmWheel"), "our V's own speed back from the shop's screen and a wheel opened before the session");
  }

  // The phone, the wheels, the hub menu: refused as they open.
  public static func TestAGuestsPhoneIsRefused() -> Void {
    TandemVmTestTimeMenus.Begin(false, 1);
    TandemVmAssert(!TimeDilationHelper.SetTimeDilationWithProfile(null, "radialMenu", true, true), "refused");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "the radialMenu menu would slow the shared world: refused"), "said");
  }

  // What `time speed` says of a world: the menus' slow motions by name, one
  // no script can name as such.
  public static func TestWhatSlowsAWorld() -> Void {
    let times = TandemVmTestTimeMenus.Begin(false, 1);
    let time = new TandemTime();
    TandemVmEqualStr(time.VmTestActive(times), "no slow motion on", "none");
    times.Put(n"engineOwn", 0.05);
    TandemVmAssert(StrContains(time.VmTestActive(times), "no reason scripts know"), "the engine's own");
    times.Put(n"VendorStash", 0.0);
    TandemVmAssert(StrContains(time.VmTestActive(times), "VendorStash 0"), "a shop's");
  }

  // The game's tutorial popup an earlier scenario left open (gunner-turret,
  // 2026-12-25): the test reset closes it, its stop with it, and a stop left
  // on by anything else fails the reset.
  public static func TestResetClosesATutorial() -> Void {
    let times = TandemVmTestTimeMenus.Begin(true, 0);
    let game = GetGameInstance();
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, true);
    times.Put(n"UI_TutorialPopup", 0.0);
    TandemVmEqualStr(TandemTestReset.WorldStill(game), "the world's time stopped", "it stands still");
    TandemTestReset.CloseTutorial(game);
    TandemVmAssert(!ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown), "closed as the game closes it");
    TandemVmEqualStr(TandemTestReset.WorldStill(game), "", "the world runs");
    times.Put(n"minigame", 0.00001);
    TandemVmEqualStr(TandemTestReset.WorldStill(game), "the world's time stopped", "another's stop fails it");
    times.UnsetTimeDilation(n"minigame");
    times.Put(n"slow", 0.05);
    TandemVmEqualStr(TandemTestReset.WorldStill(game), "", "slow is not still");
  }
}
