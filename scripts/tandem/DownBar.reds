// The line of a downed V, "You are down. Up beside NAME in N s", on the game's
// own warning bar (WarningMessageGameController), which is readable on the
// red downed effect and before a bright sky, and wraps a long text. The game
// plays the bar's sound and its unfolding at every message written, so ours
// is written as any message the first time, and each second after that only
// its text is changed. It stays up until taken off. What else is said on the
// bar meanwhile (the game's or ours) keeps its own time; ours comes back
// after it. While the bar is up the game holds back its item and XP toasts.

public abstract class TandemDownBar {
  // Ours by its duration, which no message of the game has: below 0, the bar
  // sets no timeout.
  public static func Mark() -> Float {
    return -1.0;
  }

  public static func IsOurs(message: SimpleScreenMessage) -> Bool {
    return message.isShown && message.duration == TandemDownBar.Mark();
  }

  private static func Board(game: GameInstance) -> ref<IBlackboard> {
    return GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_Notifications);
  }

  private static func Now(board: ref<IBlackboard>) -> SimpleScreenMessage {
    let message = NoScreenMessage();
    let held = board.GetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage);
    if IsDefined(held) {
      message = FromVariant<SimpleScreenMessage>(held);
    }
    return message;
  }

  // Another message is on the bar.
  public static func Taken(game: GameInstance) -> Bool {
    let message = TandemDownBar.Now(TandemDownBar.Board(game));
    return message.isShown && !TandemDownBar.IsOurs(message);
  }

  public static func Say(game: GameInstance, text: String) -> Void {
    let message = NoScreenMessage();
    message.isShown = true;
    message.duration = TandemDownBar.Mark();
    message.message = text;
    message.type = SimpleMessageType.Negative;
    TandemDownBar.Board(game).SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(message), true);
  }

  // Ours taken off; another's is left.
  public static func Clear(game: GameInstance) -> Void {
    let board = TandemDownBar.Board(game);
    if TandemDownBar.IsOurs(TandemDownBar.Now(board)) {
      board.SetVariant(GetAllBlackboardDefs().UI_Notifications.WarningMessage, ToVariant(NoScreenMessage()), true);
    }
  }

  private static func Bar() -> ref<WarningMessageGameController> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if IsDefined(layer) {
      for controller in layer.GetGameControllers() {
        let bar = controller as WarningMessageGameController;
        if IsDefined(bar) {
          return bar;
        }
      }
    }
    return null;
  }

  // (test query revive note) Our line as the bar holds it now ("none": the
  // bar is not up, or holds another message).
  public static func Read() -> String {
    let bar = TandemDownBar.Bar();
    return IsDefined(bar) ? bar.TandemRead() : "none";
  }

  // (test query hud rects) The bar's text and where it is drawn.
  public static func Rect() -> String {
    let bar = TandemDownBar.Bar();
    return IsDefined(bar) ? bar.TandemRect() : "";
  }
}

// The bar holds our line: the next one changes its text alone.
@addField(WarningMessageGameController)
private let m_tandemOurs: Bool;

@wrapMethod(WarningMessageGameController)
protected cb func OnWarningMessageUpdate(value: Variant) -> Bool {
  let message = FromVariant<SimpleScreenMessage>(value);
  let ours = TandemDownBar.IsOurs(message);
  if ours && this.m_tandemOurs {
    inkTextRef.SetText(this.m_mainTextWidget, message.message);
    return true;
  }
  this.m_tandemOurs = ours;
  if ours {
    TandemNative.Log("down bar: raised");
  }
  return wrappedMethod(value);
}

// The end of a fold hides the bar, whatever was written on it meanwhile: not
// ours any more, so that the next second raises it again.
@wrapMethod(WarningMessageGameController)
protected cb func OnHidden(anim: ref<inkAnimProxy>) -> Bool {
  let result = wrappedMethod(anim);
  this.m_tandemOurs = false;
  return result;
}

@addMethod(WarningMessageGameController)
public func TandemRead() -> String {
  return this.m_tandemOurs && this.m_root.IsVisible() ? inkTextRef.GetText(this.m_mainTextWidget) : "none";
}

@addMethod(WarningMessageGameController)
public func TandemRect() -> String {
  return this.m_root.IsVisible() ? TandemPartyHud.RectOf("bar", inkWidgetRef.Get(this.m_mainTextWidget), 1.0) : "";
}
