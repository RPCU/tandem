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
}

@wrapMethod(interactionWidgetGameController)
private final func ResolveRootVisibility() -> Void {
  wrappedMethod();
  let revive = TandemRevive.Of(GetGameInstance());
  if this.m_dataActive && IsDefined(revive) && revive.IsDown() {
    this.m_root.SetVisible(false);
    TandemNative.LogDebug("revive: a prompt of the game's kept off the screen, our V is down");
  }
}
