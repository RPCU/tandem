// What the host's story just did with a guest, on its HUD
// (docs/architecture/story.md, "In the host's company"; the user, 2027-01-02:
// "some visual effect, to make it known to the guest what happened", and
// "less invasive, the coop still need to feel like part of the game"):
// - one line that comes and goes softly at the top: brought beside the host, in
//   the host's eyes. Not again within 45 s (core notices::Cards);
// - a small faint sign under it: nobody sees our V, a few seconds as that
//   begins; on the host's, who sees through its eyes, for as long as they do
//   (core notices::Sign: steady, whatever a quest's tier does).
// The game's own font and colours, on the HUD's window, over the curtain: the
// line is read on the black, then over the picture. Made once a game.
public class TandemStoryCard {
  private let m_panel: ref<inkVerticalPanel>;
  private let m_line: ref<inkText>;
  private let m_tag: ref<inkText>;
  private let m_motion: ref<inkAnimProxy>;
  private let m_fade: ref<inkAnimProxy>;
  private let m_tagged: String;

  private static func Window() -> wref<inkVirtualWindow> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    return window;
  }

  private static func Line(size: Int32) -> ref<inkText> {
    let text = new inkText();
    text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    text.SetFontStyle(n"Medium");
    text.SetFontSize(size);
    text.SetLetterCase(textLetterCase.OriginalCase);
    text.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    text.BindProperty(n"tintColor", n"MainColors.Blue");
    text.SetFitToContent(true);
    text.SetHAlign(inkEHorizontalAlign.Center);
    text.SetHorizontalAlignment(textHorizontalAlignment.Center);
    text.SetOpacity(0.0);
    return text;
  }

  // What the world before a load left on the HUD's window (nothing of ours knew
  // it any more), as the curtain's (Curtain.reds Sweep).
  public static func Sweep() -> Void {
    let window = TandemStoryCard.Window();
    if !IsDefined(window) {
      return;
    }
    let old = window.GetWidgetByPathName(n"tandem_story");
    if IsDefined(old) {
      window.RemoveChild(old);
    }
  }

  // (A save loaded makes the HUD anew: built again when its own is gone.)
  private func Build() -> Bool {
    if IsDefined(this.m_panel) {
      return true;
    }
    let window = TandemStoryCard.Window();
    if !IsDefined(window) {
      return false;
    }
    TandemStoryCard.Sweep();
    let panel = new inkVerticalPanel();
    panel.SetName(n"tandem_story");
    panel.SetAnchor(inkEAnchor.TopCenter);
    panel.SetAnchorPoint(Vector2(0.5, 0.0));
    panel.SetMargin(inkMargin(0.0, 60.0, 0.0, 0.0));
    panel.SetFitToContent(true);
    panel.SetInteractive(false);
    this.m_line = TandemStoryCard.Line(40);
    this.m_line.Reparent(panel);
    this.m_tag = TandemStoryCard.Line(28);
    this.m_tag.Reparent(panel);
    panel.Reparent(window);
    this.m_panel = panel;
    return true;
  }

  private static func Step(def: ref<inkAnimDef>, from: Float, to: Float, start: Float, seconds: Float) -> Void {
    let step = new inkAnimTransparency();
    step.SetStartTransparency(from);
    step.SetEndTransparency(to);
    step.SetStartDelay(start);
    step.SetDuration(seconds);
    def.AddInterpolator(step);
  }

  // `key` of Text.reds, {1} the host's name.
  public func Show(key: String, name: String) -> Void {
    let due = TandemNoticeLine.CardDue(key);
    TandemNative.Log(s"story card: \(TandemText.FE(true, key, name, ""))\(due ? "" : " (not shown: just said)")");
    if !due || !this.Build() {
      return;
    }
    if IsDefined(this.m_motion) {
      this.m_motion.Stop();
    }
    this.m_line.SetText(TandemText.F(key, name));
    let def = new inkAnimDef();
    TandemStoryCard.Step(def, 0.0, 0.85, 0.0, 0.5);
    TandemStoryCard.Step(def, 0.85, 0.85, 0.5, 1.6);
    TandemStoryCard.Step(def, 0.85, 0.0, 2.1, 0.7);
    this.m_motion = this.m_line.PlayAnimation(def);
  }

  // `key` of Text.reds ({1}: `name`) under it while it holds; "": nothing.
  public func Tag(key: String, name: String) -> Void {
    let on = StrLen(key) > 0;
    let text = on ? TandemText.F(key, name) : "";
    if Equals(text, this.m_tagged) && (!on || IsDefined(this.m_tag)) {
      return;
    }
    let was = StrLen(this.m_tagged) > 0;
    this.m_tagged = text;
    if !this.Build() {
      return;
    }
    if on {
      this.m_tag.SetText(text);
      TandemNative.Log(s"story tag: \(TandemText.FE(true, key, name, ""))");
    }
    if NotEquals(on, was) {
      if IsDefined(this.m_fade) {
        this.m_fade.Stop();
      }
      let def = new inkAnimDef();
      TandemStoryCard.Step(def, on ? 0.0 : 0.5, on ? 0.5 : 0.0, 0.0, 0.6);
      this.m_fade = this.m_tag.PlayAnimation(def);
      this.m_tag.SetOpacity(on ? 0.5 : 0.0);
    }
  }

  // The session is over.
  public func Clear() -> Void {
    this.m_tagged = "";
    TandemNoticeLine.EndSigns();
    if IsDefined(this.m_motion) {
      this.m_motion.Stop();
    }
    if IsDefined(this.m_fade) {
      this.m_fade.Stop();
    }
    if IsDefined(this.m_line) {
      this.m_line.SetOpacity(0.0);
    }
    if IsDefined(this.m_tag) {
      this.m_tag.SetOpacity(0.0);
    }
  }
}
