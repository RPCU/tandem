// What a scenario leaves open over the world and `test reset` closes
// (TestReset.reds): the game's own popups and its hub menu.
//
// The popups are the game's PopupsManager's, one token each. The reset asks
// it by an event (the way a shard's text is shown), it closes them as the
// game does (a token's callback; HideExclusivePopUps, its own for a menu or
// photo mode opening) and says in the event which were open: asked again
// every half second until an answer finds none. A SmartFrame's gallery left
// open took the keys of two scenarios after a "ready" (2026-12-26), and a
// tutorial can come up after the reset's first look.

public class TandemCloseScreens extends Event {
  public let answered: Bool;
  public let open: String;
}

@addMethod(PopupsManager)
public final func TandemOpenScreens() -> String {
  let open = IsDefined(this.m_tutorialToken) ? " tutorial" : "";
  open += IsDefined(this.m_shardToken) ? " shard" : "";
  open += IsDefined(this.m_codexToken) ? " codex" : "";
  open += IsDefined(this.m_ponrToken) ? " rewards" : "";
  open += IsDefined(this.m_vehicleRadioToken) ? " radio" : "";
  open += IsDefined(this.m_vehiclesManagerToken) ? " vehicles" : "";
  open += IsDefined(this.m_vehicleVisualCustomizationSelectorToken) ? " car-colour" : "";
  open += IsDefined(this.m_twintoneOverride) ? " twintone" : "";
  open += IsDefined(this.m_frameSwitcherToken) ? " smart-frame" : "";
  return StrLen(open) > 0 ? StrAfterFirst(open, " ") : "";
}

// job thread safe: it writes the event it is given, read by the reset that made it, and the popups' own manager.
@addMethod(PopupsManager)
protected cb func OnTandemCloseScreens(evt: ref<TandemCloseScreens>) -> Bool {
  evt.open = this.TandemOpenScreens();
  if IsDefined(this.m_tutorialToken) {
    this.m_tutorialToken.TriggerCallback(null);
  }
  if IsDefined(this.m_shardToken) {
    this.m_shardToken.TriggerCallback(null);
  }
  if IsDefined(this.m_codexToken) {
    this.m_codexToken.TriggerCallback(null);
  }
  if IsDefined(this.m_ponrToken) {
    this.m_ponrToken.TriggerCallback(null);
  }
  if this.m_isBlockingPopupOpened {
    this.HideExclusivePopUps();
  }
  evt.answered = true;
  return false;
}

public class TandemTestScreens {
  private let m_asked: ref<TandemCloseScreens>;
  private let m_askedAt: Float;
  private let m_from: Float;
  private let m_answers: Int32;
  private let m_open: String;

  // A reset begins: nothing known yet of what is open.
  public func Begin(game: GameInstance, now: Float) -> Void {
    this.m_from = now;
    this.m_answers = 0;
    this.m_open = "";
    this.Ask(game, now);
  }

  private func Ask(game: GameInstance, now: Float) -> Void {
    TandemTestReset.CloseTutorial(game);
    let ui = GameInstance.GetUISystem(game);
    if TandemDialogue.MenuOpen(game) {
      ui.QueueEvent(new ForceCloseHubMenuEvent());
    }
    this.m_asked = new TandemCloseScreens();
    this.m_askedAt = now;
    ui.QueueEvent(this.m_asked);
  }

  // Each tick of a running reset.
  public func Tick(game: GameInstance, now: Float) -> Void {
    if IsDefined(this.m_asked) && this.m_asked.answered {
      this.m_open = this.m_asked.open;
      this.m_answers += 1;
      this.m_asked = null;
      if NotEquals(this.m_open, "") {
        TandemNative.Log(s"test reset: a game screen left open is closed (\(this.m_open))");
      }
    }
    if now - this.m_askedAt >= 0.5 {
      this.Ask(game, now);
    }
  }

  // The last answer found one open: "" when none (or none came: Unanswered).
  public func Open() -> String {
    return this.m_open;
  }

  // The reset may end: an answer found none, or none came in a second.
  public func Shut(now: Float) -> Bool {
    return this.m_answers > 0 ? Equals(this.m_open, "") : now - this.m_from >= 1.0;
  }

  public func Unanswered() -> Bool {
    return this.m_answers == 0;
  }
}
