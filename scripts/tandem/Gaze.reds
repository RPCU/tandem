// Through another's eyes (docs/architecture/remote-views.md, "Our own look
// through their eyes"): what the host's eyes (Spectate.reds) and a partner's
// optics (Optics.reds) share once the picture is theirs:
// - the frame on our screen that says whose eyes these are, and the key back;
// - our own look: the camera axes turn the picture, not our parked V, whose
//   camera NoCameraControl holds still (the camera takeover's way, research
//   devices.md §13.414), and not their head. How it turns, holds and eases back:
//   core tandem/gaze.hpp, through GazeNatives.reds.

import Codeware.UI.ButtonHintsEx
import Codeware.UI.ButtonHintsManager

public class TandemGaze {
  private let m_game: GameInstance;
  private let m_frame: ref<TandemGazeFrame>;
  private let m_on: Bool;
  // Who hears the camera axes for us (our V, until End).
  private let m_listening: wref<PlayerPuppet>;
  private let m_tunedAt: Float;
  // The last picture: 0 theirs, 1 our own look, 2 on its way back; how far off.
  private let m_state: Int32;
  private let m_yaw: Float;
  private let m_pitch: Float;

  public static func New(game: GameInstance) -> ref<TandemGaze> {
    let gaze = new TandemGaze();
    gaze.m_game = game;
    gaze.m_frame = new TandemGazeFrame();
    return gaze;
  }

  public func On() -> Bool {
    return this.m_on;
  }

  // The picture is theirs from now on. `source`: the leave key's line in the
  // game's hint bar, taken off when our frame carries the key itself; `leave`:
  // its text's key.
  public func Begin(name: String, source: CName, leave: String) -> Void {
    if this.m_on {
      return;
    }
    this.m_on = true;
    this.m_state = 0;
    this.m_yaw = 0.0;
    this.m_pitch = 0.0;
    TandemGazeRules.Clear();
    this.Tune();
    let player = GetPlayer(this.m_game);
    if IsDefined(player) {
      this.m_listening = player;
      for axis in TandemGaze.Axes() {
        player.RegisterInputListener(this, axis);
      }
    }
    if this.m_frame.Show(name, TandemText.Get(leave)) {
      TandemText.Hint(this.m_game, source, TandemOfferKey.Name(), false, "", inkInputHintHoldIndicationType.Press);
    }
  }

  // Our own eyes again, or the world goes: the frame off at once.
  public func End() -> Void {
    this.m_frame.Hide();
    if !this.m_on {
      return;
    }
    this.m_on = false;
    this.m_state = 0;
    if IsDefined(this.m_listening) {
      for axis in TandemGaze.Axes() {
        this.m_listening.UnregisterInputListener(this, axis);
      }
    }
    this.m_listening = null;
    TandemGazeRules.Clear();
  }

  private static func Axes() -> array<CName> {
    return [n"CameraMouseX", n"CameraMouseY", n"CameraX", n"CameraY"];
  }

  // job thread safe: says it to the plugin, which keeps it under its own lock.
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    let axis = ListenerAction.GetName(action);
    let mouse = Equals(axis, n"CameraMouseX") || Equals(axis, n"CameraMouseY");
    TandemGazeRules.Input(Equals(axis, n"CameraMouseY") || Equals(axis, n"CameraY"), mouse, ListenerAction.GetValue(action));
    return false;
  }

  // Each frame the picture is drawn: from their view, `ahead` metres before
  // their eyes. `car`: what they sit in (none: on foot). `allowed`: the picture
  // is not the scene's.
  public func Step(at: Vector4, turn: Quaternion, car: wref<GameObject>, allowed: Bool, ahead: Float) -> TandemGazeView {
    let now = TandemClock.Real(this.m_game);
    if AbsF(now - this.m_tunedAt) >= 1.0 {
      this.Tune();
    }
    if IsDefined(car) {
      let q = car.GetWorldOrientation();
      TandemGazeRules.Ride(q.i, q.j, q.k, q.r);
    }
    let view = TandemGazeRules.Step(at.X, at.Y, at.Z, turn.i, turn.j, turn.k, turn.r, allowed, TandemGaze.Scans(GetPlayer(this.m_game)), ahead);
    this.m_yaw = view.yaw;
    this.m_pitch = view.pitch;
    let state = view.turned ? 1 : view.theirs ? 0 : 2;
    if state != this.m_state {
      this.m_state = state;
      TandemNative.LogDebug(s"gaze: \(this.Query())");
    }
    return view;
  }

  // Our V's scanner or its quickhack panel is up.
  public static func Scans(v: ref<PlayerPuppet>) -> Bool {
    let hud = IsDefined(v) ? v.GetHudManager() : null;
    if IsDefined(hud) && hud.IsQuickHackPanelOpened() {
      return true;
    }
    let psm = IsDefined(v) ? v.GetPlayerStateMachineBlackboard() : null;
    return IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision) == 1;
  }

  // The player's own sensitivity and inversion, and the game's scales: the
  // values of an input listener are raw, V's own camera applies these itself
  // (research devices.md §13.670).
  private func Tune() -> Void {
    this.m_tunedAt = TandemClock.Real(this.m_game);
    let settings = GameInstance.GetSettingsSystem(this.m_game);
    if !IsDefined(settings) {
      return;
    }
    let mouse = n"/controls/fppcameramouse";
    let pad = n"/controls/fppcamerapad";
    TandemGazeRules.Tune(
      TandemGaze.Number(settings, mouse, n"FPP_MouseX"), TandemGaze.Number(settings, mouse, n"FPP_MouseY"),
      TandemGaze.Flag(settings, mouse, n"FPP_MouseInvertX"), TandemGaze.Flag(settings, mouse, n"FPP_MouseInvertY"),
      TandemGaze.Number(settings, pad, n"FPP_PadX"), TandemGaze.Number(settings, pad, n"FPP_PadY"),
      TandemGaze.Flag(settings, pad, n"FPP_PadInvertX"), TandemGaze.Flag(settings, pad, n"FPP_PadInvertY"),
      TweakDBInterface.GetFloat(t"SensitivityConfig.Base.mouse", 0.0), TweakDBInterface.GetFloat(t"SensitivityConfig.Base.pad", 0.0),
      GameInstance.GetCameraSystem(this.m_game).GetActiveCameraFOV());
  }

  private static func Number(settings: ref<UserSettings>, group: CName, name: CName) -> Float {
    if !settings.HasVar(group, name) {
      return 0.0;
    }
    let held = settings.GetVar(group, name);
    let real = held as ConfigVarFloat;
    if IsDefined(real) {
      return real.GetValue();
    }
    let listed = held as ConfigVarListFloat;
    if IsDefined(listed) {
      return listed.GetValue();
    }
    let whole = held as ConfigVarInt;
    return IsDefined(whole) ? Cast<Float>(whole.GetValue()) : 0.0;
  }

  private static func Flag(settings: ref<UserSettings>, group: CName, name: CName) -> Bool {
    let held = settings.HasVar(group, name) ? settings.GetVar(group, name) as ConfigVarBool : null;
    return IsDefined(held) && held.GetValue();
  }

  // (test) `test query gaze`: "off", else whose look the picture is and how far
  // it is turned off theirs, left and up; the frame's words.
  public func Query() -> String {
    if !this.m_on {
      return "off";
    }
    let whose = this.m_state == 1 ? "our own" : this.m_state == 2 ? "going back" : "theirs";
    return s"\(whose) \(FloatToStringPrec(this.m_yaw, 1)) \(FloatToStringPrec(this.m_pitch, 1)), frame \(this.m_frame.Query())";
  }

  // (test) Turned as by the mouse, so many degrees left and up of where it is.
  public func Turn(words: String) -> Void {
    let parts = StrSplit(words, " ");
    if ArraySize(parts) >= 2 {
      TandemGazeRules.Turn(StringToFloat(parts[0]), StringToFloat(parts[1]));
      TandemNative.Log(s"gaze: turned by \(parts[0]) \(parts[1]) (\(this.Query()))");
    }
  }
}

// The frame on the picture: a mark in each corner, whose eyes at the top and the
// player's own key back under it. Out of the way of what the game draws: the
// subtitles and choices at the bottom, the objectives and the map at the right,
// the crosshair.
public class TandemGazeFrame {
  private let m_root: ref<inkCompoundWidget>;
  private let m_name: ref<inkText>;
  private let m_keys: ref<inkHorizontalPanel>;
  private let m_shown: Bool;
  private let m_key: Bool;

  private static func Window() -> wref<inkVirtualWindow> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    return window;
  }

  // A frame another world left on the HUD's window (a load mid-look), off.
  public static func Sweep() -> Void {
    let window = TandemGazeFrame.Window();
    if IsDefined(window) && IsDefined(window.GetWidgetByPathName(n"tandem_gaze")) {
      window.RemoveChildByName(n"tandem_gaze");
    }
  }

  private static func Bar(root: ref<inkCompoundWidget>, corner: inkEAnchor, size: Vector2) -> Void {
    let right = Equals(corner, inkEAnchor.TopRight) || Equals(corner, inkEAnchor.BottomRight);
    let bottom = Equals(corner, inkEAnchor.BottomLeft) || Equals(corner, inkEAnchor.BottomRight);
    let bar = new inkRectangle();
    bar.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    bar.BindProperty(n"tintColor", n"MainColors.Blue");
    bar.SetAnchor(corner);
    bar.SetAnchorPoint(Vector2(right ? 1.0 : 0.0, bottom ? 1.0 : 0.0));
    bar.SetMargin(inkMargin(right ? 0.0 : 40.0, bottom ? 0.0 : 40.0, right ? 40.0 : 0.0, bottom ? 40.0 : 0.0));
    bar.SetSize(size);
    bar.SetOpacity(0.5);
    bar.Reparent(root);
  }

  private func Build() -> Bool {
    let window = TandemGazeFrame.Window();
    if !IsDefined(window) {
      return false;
    }
    // (Built anew each time: a load makes the HUD anew under it.)
    TandemGazeFrame.Sweep();
    let root = new inkCanvas();
    root.SetName(n"tandem_gaze");
    root.SetAnchor(inkEAnchor.Fill);
    root.SetInteractive(false);
    for corner in [inkEAnchor.TopLeft, inkEAnchor.TopRight, inkEAnchor.BottomLeft, inkEAnchor.BottomRight] {
      TandemGazeFrame.Bar(root, corner, Vector2(110.0, 4.0));
      TandemGazeFrame.Bar(root, corner, Vector2(4.0, 110.0));
    }
    let label = new inkVerticalPanel();
    label.SetAnchor(inkEAnchor.TopCenter);
    label.SetAnchorPoint(Vector2(0.5, 0.0));
    label.SetMargin(inkMargin(0.0, 48.0, 0.0, 0.0));
    label.SetFitToContent(true);
    label.Reparent(root);
    let name = new inkText();
    name.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    name.SetFontStyle(n"Medium");
    name.SetFontSize(40);
    name.SetLetterCase(textLetterCase.UpperCase);
    name.SetTracking(4);
    name.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    name.BindProperty(n"tintColor", n"MainColors.Blue");
    name.SetFitToContent(true);
    name.SetHAlign(inkEHorizontalAlign.Center);
    name.SetOpacity(0.85);
    name.Reparent(label);
    let keys = new inkHorizontalPanel();
    keys.SetFitToContent(true);
    keys.SetHAlign(inkEHorizontalAlign.Center);
    keys.SetOpacity(0.85);
    keys.Reparent(label);
    root.Reparent(window);
    this.m_root = root;
    this.m_name = name;
    this.m_keys = keys;
    return true;
  }

  // Whether the frame carries the key itself (`leave`: what it does).
  public func Show(name: String, leave: String) -> Bool {
    this.m_key = false;
    if !this.Build() {
      return false;
    }
    this.m_shown = true;
    this.m_name.SetText(TandemText.F("Eyes-Whose", name));
    this.m_key = this.Key(leave);
    TandemNative.Log(s"gaze: frame up: \(TandemText.FE(true, "Eyes-Whose", name, "")), the key back \(this.m_key ? "in it" : "in the hint bar")");
    return this.m_key;
  }

  // The player's own binding, asked of the game's own key hint (Codeware keeps
  // one). None to ask, or no key of the keyboard's: the hint bar's line stays, a
  // player must see the way out.
  private func Key(leave: String) -> Bool {
    let hints = ButtonHintsManager.GetInstance();
    if !IsDefined(hints) || !hints.IsInitialized() {
      return false;
    }
    // (The key's picture by its name, `kb_t`. The hint widget itself came out
    // huge and red over the health bar, 2027-01-02: a small line of ours.)
    let drawn = hints.GetActionKey(TandemOfferKey.Name());
    if !StrBeginsWith(drawn, "kb_") || StrLen(drawn) > 8 {
      return false;
    }
    let line = new inkText();
    line.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    line.SetFontStyle(n"Medium");
    line.SetFontSize(28);
    line.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    line.BindProperty(n"tintColor", n"MainColors.Blue");
    line.SetFitToContent(true);
    let key = StrUpper(StrAfterFirst(drawn, "_"));
    line.SetText(TandemText.F("Eyes-Key", key, leave));
    line.Reparent(this.m_keys);
    return true;
  }

  public func Hide() -> Void {
    if !this.m_shown {
      return;
    }
    this.m_shown = false;
    if IsDefined(this.m_root) {
      this.m_root.SetVisible(false);
      let window = TandemGazeFrame.Window();
      if IsDefined(window) {
        window.RemoveChild(this.m_root);
      }
    }
    this.m_root = null;
    TandemNative.Log("gaze: frame gone");
  }

  public func Query() -> String {
    return !this.m_shown ? "none" : s"\"\(this.m_name.GetText())\" key \(this.m_key ? "in it" : "in the hint bar")";
  }
}
