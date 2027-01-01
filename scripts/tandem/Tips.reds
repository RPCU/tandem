// The ping key's hint (docs/architecture/comms.md, decision 1): the game's
// own input hint, with the player's binding, shown once: the first quiet
// moment beside a partner. When is core's (comms::TipStep); that it was seen
// is tandem.ini's `ping_tip`, never the save's.

public class TandemPingTip {
  private let m_game: GameInstance;
  private let m_shown: Bool;
  private let m_pressed: Bool;
  // When it showed, or when the calm began.
  private let m_since: Float;
  private let m_lastAsk: Float;
  // How long it was on screen before something took it off, all together.
  private let m_seenFor: Float;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_shown = false;
    this.m_pressed = false;
    this.m_since = -1.0;
    this.m_lastAsk = 0.0;
    this.m_seenFor = 0.0;
  }

  public func Stop() -> Void {
    if this.m_shown {
      this.Show(false);
    }
  }

  // The key, outside the scanner.
  public func Pressed() -> Void {
    this.m_pressed = true;
  }

  // Twice a second. `partners`: the other players with a body here; `busy`:
  // an offer or a call holds the hints. When: core's (TipStep).
  public func Tick(now: Float, partners: array<Uint32>, busy: Bool) -> Void {
    if now - this.m_lastAsk < 0.5 && now >= this.m_lastAsk {
      return;
    }
    this.m_lastAsk = now;
    let owed = TandemCommsNative.PingsOn() && Equals(TandemNative.Setting("ping_tip"), "on");
    let calm = owed && !busy && this.Quiet() && this.Near(partners);
    // (The first tick begins the calm, never ends it.)
    if !this.m_shown && (!calm || this.m_since < 0.0) {
      this.m_since = now;
    }
    this.Act(TandemCommsRules.TipStep(owed, this.m_shown, calm, this.m_pressed, now, this.m_since), now);
    this.m_pressed = false;
  }

  // 1 show it, 2 take it off, 3 off and seen for good.
  private func Act(step: Int32, now: Float) -> Void {
    if step == 0 {
      return;
    }
    if this.m_shown {
      this.m_seenFor = now - this.m_since;
    }
    // (Shown again, its 12 s go on from there.)
    this.m_since = step == 1 ? now - this.m_seenFor : now;
    if this.m_shown || step == 1 {
      this.Show(step == 1);
    }
    if step == 3 {
      TandemNative.SetSetting("ping_tip", "off");
      TandemNative.Log("tips: the ping key is known (ping_tip = off)");
    }
  }

  private func Show(show: Bool) -> Void {
    this.m_shown = show;
    let player = GetPlayer(this.m_game);
    let pad = IsDefined(player) && player.PlayerLastUsedPad();
    TandemText.Hint(this.m_game, n"TandemPingTip", n"TagButton", show, show ? TandemText.Get(pad ? "Tip-PingPad" : "Tip-Ping") : "", inkInputHintHoldIndicationType.Press);
    TandemNative.Log(show ? "tips: the ping key's hint shown" : "tips: the ping key's hint gone");
  }

  // Our V up, no fight, no scene, no screen over the world.
  private func Quiet() -> Bool {
    let player = GetPlayer(this.m_game);
    let ui = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_System);
    if !IsDefined(player) || player.IsDead() || (IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu)) {
      return false;
    }
    let revive = TandemRevive.Of(this.m_game);
    if IsDefined(revive) && revive.IsDown() {
      return false;
    }
    let psm = player.GetPlayerStateMachineBlackboard();
    return IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Combat) != EnumInt(gamePSMCombat.InCombat) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) <= 1;
  }

  private func Near(partners: array<Uint32>) -> Bool {
    for partner in partners {
      let distance = TandemMarkers.DistanceTo(this.m_game, partner);
      if distance >= 0.0 && distance <= TandemCommsRules.TipReach() && TandemNative.RemoteLife(partner) == 0 {
        return true;
      }
    }
    return false;
  }
}
