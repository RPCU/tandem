// While our V is down the game hears none of its interaction keys (its input
// context "Dead"), but goes on offering what V looks at: "[F] Talk" of a
// passer-by over a V on the ground (revive-hold-up, 2026-12-24). Not drawn
// then; the interactions themselves are left alone.

public class TandemDownPrompts {
  private let m_held: Bool;

  // Each tick, and as the session ends. A change draws the prompt anew.
  public func Tick(game: GameInstance, down: Bool) -> Void {
    if Equals(down, this.m_held) {
      return;
    }
    this.m_held = down;
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
    if IsDefined(board) {
      board.SignalVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub);
    }
    TandemNative.Log(s"revive: the game's prompts \(down ? "not drawn while our V is down" : "drawn again")");
  }

  // (test, revive prompt) whether the game offers one, drawn or not.
  public static func Say(game: GameInstance) -> Void {
    let defs = GetAllBlackboardDefs().UIInteractions;
    let hub = FromVariant<InteractionChoiceHubData>(GameInstance.GetBlackboardSystem(game).Get(defs).GetVariant(defs.InteractionChoiceHub));
    let revive = TandemRevive.Of(game);
    TandemNative.Log(s"revive prompt: offered \(hub.active), our V down \(IsDefined(revive) && revive.IsDown())");
  }

  // (test, revive fresh) an earlier test's prompt, still up, is taken off.
  public static func Clear(game: GameInstance) -> Void {
    let defs = GetAllBlackboardDefs().UIInteractions;
    let hub = FromVariant<InteractionChoiceHubData>(GameInstance.GetBlackboardSystem(game).Get(defs).GetVariant(defs.InteractionChoiceHub));
    if hub.active && hub.id == 731499 {
      TandemDownPrompts.Test(game, false);
    }
  }

  // (test, revive prompt on|off) a prompt that stays, as a passer-by's "Talk":
  // ours are withdrawn by themselves from a V that is down.
  public static func Test(game: GameInstance, on: Bool) -> Void {
    let defs = GetAllBlackboardDefs().UIInteractions;
    let board = GameInstance.GetBlackboardSystem(game).Get(defs);
    let choice: InteractionChoiceData;
    choice.inputAction = n"Choice1";
    choice.localizedName = TandemText.Get("Revive-Prompt");
    let hub: InteractionChoiceHubData;
    hub.id = 731499;
    hub.active = on;
    ArrayPush(hub.choices, choice);
    board.SetVariant(defs.InteractionChoiceHub, ToVariant(hub), true);
    let visualizers: VisualizersInfo;
    visualizers.activeVisId = on ? hub.id : -1;
    ArrayPush(visualizers.visIds, hub.id);
    board.SetVariant(defs.VisualizersInfo, ToVariant(visualizers), true);
    TandemNative.Log(s"revive prompt: (test) a prompt \(on ? "on screen" : "taken off")");
  }
}

@wrapMethod(interactionWidgetGameController)
private final func ResolveRootVisibility() -> Void {
  wrappedMethod();
  let revive = TandemRevive.Of(GetGameInstance());
  if this.m_dataActive && IsDefined(revive) && revive.HearsNoKeys() {
    this.m_root.SetVisible(false);
    TandemNative.LogDebug("revive: a prompt of the game's kept off the screen, our V is down");
  }
}
