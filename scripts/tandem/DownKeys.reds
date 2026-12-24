// Test only: which input actions still reach a script listener while our V is
// down (tools/game.sh cmd revive keys on|off; scenario revive-keys-down). The
// death state blocks most of the game's own input; whether a hold to get up
// sooner can be heard there is what this answers (docs/architecture/revive.md).

public class TandemDownKeys {
  private let m_on: Bool;

  private static func Actions() -> array<CName> {
    return [n"Choice1", n"Choice1_Hold", n"PhoneInteract", n"PhoneReject", n"Jump", n"Reload", n"UseConsumable", n"DropCarriedObject"];
  }

  public func Set(player: ref<GameObject>, on: Bool) -> Void {
    if !IsDefined(player) || Equals(this.m_on, on) {
      return;
    }
    this.m_on = on;
    let actions = TandemDownKeys.Actions();
    for action in actions {
      if on {
        player.RegisterInputListener(this, action);
      } else {
        player.UnregisterInputListener(this, action);
      }
    }
    TandemNative.Log(s"down keys: \(on ? "listening to" : "no longer listening to") \(ArraySize(actions)) actions");
  }

  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if ListenerAction.IsButtonJustPressed(action) {
      TandemNative.Log(s"down keys: \(NameToString(ListenerAction.GetName(action))) pressed");
    } else if ListenerAction.IsButtonJustReleased(action) {
      TandemNative.Log(s"down keys: \(NameToString(ListenerAction.GetName(action))) released");
    }
    return false;
  }
}
