// Getting up sooner (docs/architecture/revive.md, "Down and out"): our downed
// V, 20 s down with a partner up and nobody reviving it, holds the phone's
// key for 2 s and its 120 s are over at once: out, and up beside a partner,
// as when they run out. The phone's action, for it is the one a downed V's
// game still hears (its input context "Dead" has the camera and the chat box
// alone; probe revive-keys-down, 2026-12-24). The offers of ours on that key
// take a tap and leave a hold alone.

public abstract class TandemDownHoldRules {
  // How long after the fall it is offered, how long the key is held.
  public static func From() -> Float {
    return 20.0;
  }

  public static func For() -> Float {
    return 2.0;
  }

  // `left`: what is left of the 120 s (below 0: they do not run, for V is up
  // or out, somebody revives it, or nobody is up). `taken`: a call rings or a
  // regroup offer is up.
  // script logic: two limits on what the caller read, script-only on purpose (it can be taken out alone)
  public static func Offered(downFor: Float, left: Int32, taken: Bool) -> Bool {
    return left > 0 && downFor >= TandemDownHoldRules.From() && !taken;
  }

  // Whether the phone does not hear this event of its key: no press begun
  // while V is down, to its release, so that a hold never opens the phone nor
  // answers a call that came in under it. A call that rings has its key: a
  // press begun then is the phone's.
  public static func KeepsFromPhone(kind: gameinputActionType, down: Bool, ringing: Bool, kept: Bool) -> Bool {
    if Equals(kind, gameinputActionType.BUTTON_PRESSED) {
      return down && !ringing;
    }
    return kept || (down && !ringing);
  }
}

public class TandemDownHold {
  private let m_player: wref<GameObject>;
  private let m_label: String;
  // The key is down, as the listener heard it; since when, by our tick (-1:
  // it is not).
  private let m_key: Bool;
  private let m_since: Float;

  // Each tick our V is down: true once, the key held long enough.
  public func Tick(player: ref<GameObject>, offered: Bool, label: String, now: Float) -> Bool {
    if !offered || !IsDefined(player) {
      this.End();
      return false;
    }
    if !IsDefined(this.m_player) {
      this.m_player = player;
      this.m_key = false;
      this.m_since = -1.0;
      player.RegisterInputListener(this, n"PhoneInteract");
      TandemNative.Log("revive: a hold of the phone's key gets our V up sooner: offered");
    }
    if NotEquals(label, this.m_label) {
      this.m_label = label;
      this.Hint(true);
    }
    if !this.m_key {
      this.m_since = -1.0;
      return false;
    }
    if this.m_since < 0.0 {
      this.m_since = now;
    }
    if now - this.m_since < TandemDownHoldRules.For() {
      return false;
    }
    this.End();
    return true;
  }

  public func IsOffered() -> Bool {
    return IsDefined(this.m_player);
  }

  // Not offered any more: the hint gone, a hold under way forgotten.
  public func End() -> Void {
    if !IsDefined(this.m_player) {
      return;
    }
    this.Hint(false);
    this.m_player.UnregisterInputListener(this, n"PhoneInteract");
    TandemNative.Log(s"revive: the hold is no longer offered\(this.m_since >= 0.0 ? " (one was under way)" : "")");
    this.m_player = null;
    this.m_label = "";
    this.m_key = false;
    this.m_since = -1.0;
  }

  private func Hint(show: Bool) -> Void {
    TandemText.Hint(this.m_player.GetGame(), n"TandemDownHold", n"PhoneInteract", show, show ? this.m_label : "", inkInputHintHoldIndicationType.Hold);
  }

  // Only marks the key; the tick decides.
  // job thread safe: writes one Bool of its own, which only the tick reads (a tick late at worst)
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if Equals(ListenerAction.GetName(action), n"PhoneInteract") {
      let kind = ListenerAction.GetType(action);
      if Equals(kind, gameinputActionType.BUTTON_PRESSED) {
        this.m_key = true;
      } else if Equals(kind, gameinputActionType.BUTTON_RELEASED) {
        this.m_key = false;
      }
    }
    return false;
  }
}

// The press the phone does not hear, to its release.
@addField(NewHudPhoneGameController)
private let m_tandemPressKept: Bool;

@wrapMethod(NewHudPhoneGameController)
protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
  if Equals(ListenerAction.GetName(action), n"PhoneInteract") {
    let kind = ListenerAction.GetType(action);
    let ringing = Equals(this.m_CurrentCallInformation.callPhase, questPhoneCallPhase.IncomingCall);
    let keeps = TandemDownHoldRules.KeepsFromPhone(kind, TandemRevive.HoldsPhone(GetGameInstance()), ringing, this.m_tandemPressKept);
    this.m_tandemPressKept = keeps && !Equals(kind, gameinputActionType.BUTTON_RELEASED);
    if keeps {
      return false;
    }
  }
  return wrappedMethod(action, consumer);
}
