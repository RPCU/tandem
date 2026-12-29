// `test reset` and what a scenario left open over the world
// (scripts/tandem/TestScreens.reds).

public class VmScreenToken extends inkGameNotificationToken {
  public let vmClosed: Int32;

  public func TriggerCallback(data: ref<inkGameNotificationData>) -> Void {
    this.vmClosed += 1;
  }
}

public class VmScreensUi extends UISystem {
  public let vmAsked: array<ref<Event>>;

  public func QueueEvent(evt: ref<Event>) -> Void {
    ArrayPush(this.vmAsked, evt);
  }

  // The last question, answered as the popups' manager does.
  public func Answer(open: String) -> Void {
    let asked = this.vmAsked[ArraySize(this.vmAsked) - 1] as TandemCloseScreens;
    asked.open = open;
    asked.answered = true;
  }
}

@addMethod(PopupsManager)
public func VmLeaveOpen(shard: ref<inkGameNotificationToken>, codex: ref<inkGameNotificationToken>) -> Void {
  this.m_shardToken = shard;
  this.m_codexToken = codex;
}

public class TandemVmTestTestScreens {
  private static func Begin() -> ref<VmScreensUi> {
    VmScene.Reset();
    TandemVmSet("GetTimeSystem", new VmTimes());
    let ui = new VmScreensUi();
    TandemVmSet("GetUISystem", ui);
    return ui;
  }

  // The game's manager closes what it has open, and names it.
  public static func TestTheManagerClosesThem() -> Void {
    TandemVmTestTestScreens.Begin();
    let manager = new PopupsManager();
    let shard = new VmScreenToken();
    let codex = new VmScreenToken();
    manager.VmLeaveOpen(shard, codex);
    let asked = new TandemCloseScreens();
    manager.OnTandemCloseScreens(asked);
    TandemVmAssert(asked.answered, "answered");
    TandemVmEqualStr(asked.open, "shard codex", "both named");
    TandemVmAssert(shard.vmClosed == 1 && codex.vmClosed == 1, "both closed");
    manager.VmLeaveOpen(null, null);
    asked = new TandemCloseScreens();
    manager.OnTandemCloseScreens(asked);
    TandemVmAssert(asked.answered && Equals(asked.open, ""), "none left");
  }

  // No "ready" over an open one: asked again until an answer finds none.
  public static func TestAskedUntilNoneIsOpen() -> Void {
    let ui = TandemVmTestTestScreens.Begin();
    let game = GetGameInstance();
    let screens = new TandemTestScreens();
    screens.Begin(game, 10.0);
    TandemVmAssert(!screens.Shut(10.1), "not known yet");
    ui.Answer("smart-frame");
    screens.Tick(game, 10.1);
    TandemVmAssert(!screens.Shut(10.1), "one was open");
    TandemVmEqualStr(screens.Open(), "smart-frame", "said by name");
    TandemVmEqualInt(ArraySize(ui.vmAsked), 1, "not asked again at once");
    screens.Tick(game, 10.6);
    TandemVmEqualInt(ArraySize(ui.vmAsked), 2, "asked again");
    ui.Answer("");
    screens.Tick(game, 10.7);
    TandemVmAssert(screens.Shut(10.7) && Equals(screens.Open(), ""), "none open");
    // One that comes up while the reset still runs.
    screens.Tick(game, 11.2);
    ui.Answer("tutorial");
    screens.Tick(game, 11.3);
    TandemVmAssert(!screens.Shut(11.3), "a late tutorial holds it");
  }

  // A tutorial that opens after the reset's first look is closed too.
  public static func TestALateTutorialIsClosed() -> Void {
    TandemVmTestTestScreens.Begin();
    let game = GetGameInstance();
    let screens = new TandemTestScreens();
    screens.Begin(game, 10.0);
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIGameData);
    ui.SetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown, true);
    screens.Tick(game, 10.6);
    TandemVmAssert(!ui.GetBool(GetAllBlackboardDefs().UIGameData.Popup_IsShown), "closed on a later tick");
  }

  // A manager that never answers holds no reset for long, and is told.
  public static func TestNoAnswer() -> Void {
    TandemVmTestTestScreens.Begin();
    let screens = new TandemTestScreens();
    screens.Begin(GetGameInstance(), 10.0);
    TandemVmAssert(!screens.Shut(10.9) && screens.Shut(11.1), "a second at most");
    TandemVmAssert(screens.Unanswered(), "told");
  }
}
