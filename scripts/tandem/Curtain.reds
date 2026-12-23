// A black screen of our own over a switch the player must not see happen
// (docs/architecture/scripted-moments.md, "Seamless"): into and out of
// watching the host's eyes, our V carried to or put back beside the host,
// a quest taking the host away from beside us (Spectate.reds alone since
// 2026-11-27: Travel.reds' moves go behind the fast travel's loading
// screen). A plain black
// rectangle on the HUD layer, built in script from the game's own widgets
// (the party HUD's way), its opacity stepped each frame while it moves, in
// real time (no slow motion stretches it). Never black for good: closed
// MaxClosed seconds, it lifts whatever its owner does (a travel left the
// screen black once, 2026-11-19, Travel.reds).
// Owned by TandemStorySystem (Curtain()); every switch asks it.

public class TandemCurtainFrame extends DelayCallback {
  public let curtain: wref<TandemCurtain>;
  public let chain: Int32;

  public func Call() -> Void {
    if IsDefined(this.curtain) {
      this.curtain.Frame(this.chain);
    }
  }
}

public class TandemCurtain {
  private let m_game: GameInstance;
  private let m_widget: ref<inkRectangle>;
  private let m_opacity: Float;
  private let m_target: Float;
  // Opacity per second, toward the target.
  private let m_speed: Float;
  // When the opening asked for starts (real time; 0: none waits), and how
  // fast it goes.
  private let m_openAt: Float;
  private let m_openSpeed: Float;
  private let m_closedSince: Float;
  private let m_last: Float;
  private let m_lastExact: Double;
  private let m_lastRead: Bool;
  private let m_running: Bool;
  // Which chain of frames is ours (Run starts one anew when it stopped).
  private let m_chain: Int32;
  // It went black since it last lifted ("curtain: black", then "lifted":
  // one pair per switch, what a scenario reads; "built" comes once a game).
  private let m_shown: Bool;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    if IsDefined(window) {
      TandemCurtain.Sweep(window);
    }
  }

  // A curtain a system of the world before left on the HUD's window (a load
  // during its black: its frames went with that system, nothing lifted it;
  // whether the window outlives a world is not known): taken off.
  private static func Sweep(window: wref<inkVirtualWindow>) -> Void {
    let stale = 0;
    while stale < 4 && IsDefined(window.GetWidgetByPathName(n"tandem_curtain")) {
      window.RemoveChildByName(n"tandem_curtain");
      stale += 1;
    }
    if stale > 0 {
      TandemNative.Log(s"curtain: \(stale) left on the HUD layer by the world before, taken off");
    }
  }

  public static func MaxClosed() -> Float {
    return 2.5;
  }

  // Darken over `seconds`. Without a HUD to draw on, nothing shows and
  // IsClosed answers true at once: the switch happens as before.
  public func Close(seconds: Float) -> Void {
    if !this.Build() {
      return;
    }
    this.m_target = 1.0;
    this.m_openAt = 0.0;
    this.m_speed = 1.0 / MaxF(seconds, 0.05);
    this.Run();
  }

  // Lift over `seconds`, once `hold` more seconds of black have passed.
  public func Open(seconds: Float, hold: Float) -> Void {
    if !IsDefined(this.m_widget) || (this.m_opacity <= 0.0 && this.m_target <= 0.0) {
      return;
    }
    this.m_openSpeed = 1.0 / MaxF(seconds, 0.05);
    this.m_openAt = MaxF(TandemClock.Real(this.m_game) + hold, 0.001);
    this.Run();
  }

  // Going black, or black (a Close not yet lifted).
  public func Closing() -> Bool {
    return this.m_target >= 1.0;
  }

  // Four times a second from its owner's check (Spectate.reds GuestTick):
  // a chain of frames that stopped while the curtain is up or moving is
  // started anew. Run alone restarted it, only on the next Close or Open:
  // one dropped while black (a regroup's loading screen right after the
  // lift was asked, Spectate.reds FinishNow) left the screen black, and a
  // switch waiting for IsClosed waited, until the next watch (read offline,
  // 2026-12-16).
  public func Keep() -> Void {
    if this.m_running || this.m_target > 0.0 || this.m_opacity > 0.0 || this.m_openAt > 0.0 {
      this.Run();
    }
  }

  // Black from now on for the limit (MaxClosed): what was black before
  // was not seen (the arrival's, behind the loading screen's tail).
  public func FromNow() -> Void {
    if this.m_closedSince > 0.0 {
      this.m_closedSince = MaxF(TandemClock.Real(this.m_game), 0.001);
    }
  }

  // Fully black now (or nothing to draw on): the switch may happen.
  public func IsClosed() -> Bool {
    return !IsDefined(this.m_widget) || this.m_opacity >= 0.99;
  }

  // Gone at once (the session's end, a switch called off).
  public func Clear() -> Void {
    this.m_target = 0.0;
    this.m_opacity = 0.0;
    this.m_openAt = 0.0;
    this.m_closedSince = 0.0;
    this.m_shown = false;
    if IsDefined(this.m_widget) {
      this.m_widget.SetOpacity(0.0);
      this.m_widget.SetVisible(false);
    }
  }

  private func Build() -> Bool {
    if IsDefined(this.m_widget) {
      return true;
    }
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    if !IsDefined(window) {
      return false;
    }
    TandemCurtain.Sweep(window);
    let black = new inkRectangle();
    black.SetName(n"tandem_curtain");
    black.SetAnchor(inkEAnchor.Fill);
    black.SetSize(Vector2(3840.0, 2160.0));
    black.SetTintColor(HDRColor(0.0, 0.0, 0.0, 1.0));
    black.SetOpacity(0.0);
    black.SetVisible(false);
    black.SetInteractive(false);
    // Last on the HUD's window: over every widget on it.
    black.Reparent(window);
    this.m_widget = black;
    TandemNative.Log("curtain: built on the HUD layer");
    return true;
  }

  private func Run() -> Void {
    let now = TandemClock.Real(this.m_game);
    // The frames stopped coming while we thought them running (their
    // callback dropped): a Close would never darken, IsClosed never answer
    // true, and the switch waiting for it never happen. A chain of frames
    // anew; the old one, should it come back, is not ours any more.
    if this.m_running && now - this.m_last > 1.0 {
      this.m_running = false;
      TandemNative.Log("curtain: its frames had stopped: started again");
    }
    if !this.m_running {
      this.m_running = true;
      this.m_last = now;
      this.m_lastExact = TandemClock.RealSeconds(this.m_game);
      this.m_lastRead = true;
      this.m_chain += 1;
      this.Schedule();
    }
  }

  private func Schedule() -> Void {
    let frame = new TandemCurtainFrame();
    frame.curtain = this;
    frame.chain = this.m_chain;
    // 0 s: the next frame; real time (not slowed by time dilation).
    GameInstance.GetDelaySystem(this.m_game).DelayCallback(frame, 0.0, false);
  }

  public func Frame(chain: Int32) -> Void {
    if chain != this.m_chain {
      return;
    }
    let now = TandemClock.Real(this.m_game);
    // The fade's step, exact (a float clock moves by 1/128 s past 65 536 s).
    let exact = TandemClock.RealSeconds(this.m_game);
    let step = this.m_lastRead ? ClampF(TandemClock.Between(this.m_lastExact, exact), 0.0, 0.1) : 0.0;
    this.m_last = now;
    this.m_lastExact = exact;
    this.m_lastRead = true;
    if this.m_openAt > 0.0 && now >= this.m_openAt {
      this.m_openAt = 0.0;
      this.m_target = 0.0;
      this.m_speed = this.m_openSpeed;
    }
    if this.m_opacity >= 0.99 && this.m_target >= 1.0 {
      if this.m_closedSince <= 0.0 {
        this.m_closedSince = MaxF(now, 0.001);
      } else if now - this.m_closedSince > TandemCurtain.MaxClosed() {
        TandemNative.Log("curtain: black too long, lifted");
        this.m_target = 0.0;
        this.m_speed = 3.0;
      }
    } else {
      this.m_closedSince = 0.0;
    }
    if this.m_opacity < this.m_target {
      let was = this.m_opacity;
      this.m_opacity = MinF(this.m_target, this.m_opacity + this.m_speed * step);
      if was < 0.99 && this.m_opacity >= 0.99 {
        this.m_shown = true;
        TandemNative.Log("curtain: black");
      }
    } else if this.m_opacity > this.m_target {
      this.m_opacity = MaxF(this.m_target, this.m_opacity - this.m_speed * step);
    }
    if IsDefined(this.m_widget) {
      this.m_widget.SetOpacity(this.m_opacity);
      this.m_widget.SetVisible(this.m_opacity > 0.0);
    }
    // Clear and nothing asked: stop. Black: go on, to lift it in time.
    if this.m_opacity <= 0.0 && this.m_target <= 0.0 && this.m_openAt <= 0.0 {
      this.m_running = false;
      if this.m_shown {
        this.m_shown = false;
        TandemNative.Log("curtain: lifted");
      }
      return;
    }
    this.Schedule();
  }
}
