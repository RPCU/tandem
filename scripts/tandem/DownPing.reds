// Something to do on the ground (docs/architecture/revive.md, "Down and out"):
// our downed V sees the fight and cannot say what it sees. A tap of the
// phone's key marks what it looks at, as the ping key does standing: the ping
// key itself is not heard there (the input context "Dead": the camera and the
// chat box alone), the phone's action is (DownHold.reds, whose hold of it gets
// V up sooner), and the phone hears no press begun while V is down.

public class TandemDownPing {
  private let m_player: wref<GameObject>;
  // The key as the listener heard it: held past a tap, tapped.
  private let m_held: Bool;
  private let m_tapped: Bool;

  // Every tick. `can`: down or out with a partner up, pings on, and no call or
  // regroup offer on the key.
  public func Tick(game: GameInstance, can: Bool) -> Void {
    let player = GetPlayer(game);
    if !can || !IsDefined(player) {
      this.End();
      return;
    }
    if !IsDefined(this.m_player) {
      this.Begin(player);
    }
    if this.m_tapped {
      this.m_tapped = false;
      let comms = TandemComms.Of(game);
      if IsDefined(comms) {
        comms.PingLookAt(true);
      }
    }
  }

  private func Begin(player: ref<GameObject>) -> Void {
    this.m_player = player;
    this.m_held = false;
    this.m_tapped = false;
    player.RegisterInputListener(this, n"PhoneInteract");
    TandemText.Hint(player.GetGame(), n"TandemDownPing", n"PhoneInteract", true, TandemText.Get("Tip-Ping"), inkInputHintHoldIndicationType.Press);
    TandemNative.Log("revive: a tap of the phone's key marks what our downed V looks at: offered");
  }

  public func End() -> Void {
    if !IsDefined(this.m_player) {
      return;
    }
    this.m_player.UnregisterInputListener(this, n"PhoneInteract");
    TandemText.Hint(this.m_player.GetGame(), n"TandemDownPing", n"PhoneInteract", false, "", inkInputHintHoldIndicationType.Press);
    TandemNative.Log("revive: the tap marks nothing any more");
    this.m_player = null;
    this.m_tapped = false;
  }

  // Only marks the key; the tick acts.
  // job thread safe: writes two Bools of its own, which only the tick reads (a tick late at worst)
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    let kind = ListenerAction.GetType(action);
    if Equals(kind, gameinputActionType.BUTTON_PRESSED) {
      this.m_held = false;
    } else if Equals(kind, gameinputActionType.BUTTON_HOLD_COMPLETE) {
      this.m_held = true;
    } else if Equals(kind, gameinputActionType.BUTTON_RELEASED) {
      this.m_tapped = !this.m_held;
      this.m_held = false;
    }
    return false;
  }
}
