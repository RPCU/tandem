// What the host's story just did with a guest, on its HUD
// (docs/architecture/story.md, "In the host's company"; the user, 2027-01-02:
// "some visual effect, to make it known to the guest what happened"):
// - a card across the picture for three seconds, with a flicker as it comes and
//   goes: brought beside the host, in the host's eyes;
// - a small tag at the top for as long as nobody sees our V; on the host's, who
//   sees through its eyes.
// The game's own font and colours, on the HUD's window, over the curtain: the
// card is read on the black, then over the picture. Made once a game.
public class TandemStoryCard {
  private let m_card: ref<inkVerticalPanel>;
  private let m_title: ref<inkText>;
  private let m_about: ref<inkText>;
  private let m_tag: ref<inkText>;
  private let m_motion: ref<inkAnimProxy>;
  private let m_tagged: String;

  private static func Window() -> wref<inkVirtualWindow> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    let window: wref<inkVirtualWindow> = null;
    if IsDefined(layer) {
      window = layer.GetVirtualWindow();
    }
    return window;
  }

  private static func Line(size: Int32, colour: CName, letters: textLetterCase) -> ref<inkText> {
    let text = new inkText();
    text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
    text.SetFontStyle(n"Medium");
    text.SetFontSize(size);
    text.SetLetterCase(letters);
    text.SetTracking(4);
    text.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    text.BindProperty(n"tintColor", colour);
    text.SetFitToContent(true);
    text.SetHAlign(inkEHorizontalAlign.Center);
    text.SetHorizontalAlignment(textHorizontalAlignment.Center);
    return text;
  }

  private static func Rule(colour: CName) -> ref<inkRectangle> {
    let rule = new inkRectangle();
    rule.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle");
    rule.BindProperty(n"tintColor", colour);
    rule.SetSize(Vector2(1100.0, 3.0));
    rule.SetHAlign(inkEHorizontalAlign.Center);
    rule.SetMargin(inkMargin(0.0, 18.0, 0.0, 18.0));
    return rule;
  }

  // What the world before a load left on the HUD's window: its tag stayed up
  // (nothing of ours knew it any more), as the curtain's (Curtain.reds Sweep).
  public static func Sweep() -> Void {
    let window = TandemStoryCard.Window();
    if !IsDefined(window) {
      return;
    }
    for name in [n"tandem_story_card", n"tandem_story_tag"] {
      let old = window.GetWidgetByPathName(name);
      if IsDefined(old) {
        window.RemoveChild(old);
      }
    }
  }

  // (A save loaded makes the HUD anew: built again when its own is gone.)
  private func Build() -> Bool {
    if IsDefined(this.m_card) && IsDefined(this.m_tag) {
      return true;
    }
    let window = TandemStoryCard.Window();
    if !IsDefined(window) {
      return false;
    }
    TandemStoryCard.Sweep();
    let card = new inkVerticalPanel();
    card.SetName(n"tandem_story_card");
    card.SetAnchor(inkEAnchor.Centered);
    card.SetAnchorPoint(Vector2(0.5, 0.5));
    card.SetFitToContent(true);
    card.SetMargin(inkMargin(0.0, 0.0, 0.0, 620.0));
    card.SetInteractive(false);
    card.SetVisible(false);
    TandemStoryCard.Rule(n"MainColors.Red").Reparent(card);
    this.m_title = TandemStoryCard.Line(78, n"MainColors.Blue", textLetterCase.UpperCase);
    this.m_title.Reparent(card);
    this.m_about = TandemStoryCard.Line(44, n"MainColors.Red", textLetterCase.OriginalCase);
    this.m_about.Reparent(card);
    TandemStoryCard.Rule(n"MainColors.Red").Reparent(card);
    card.Reparent(window);
    this.m_card = card;
    let tag = TandemStoryCard.Line(34, n"MainColors.Blue", textLetterCase.UpperCase);
    tag.SetName(n"tandem_story_tag");
    tag.SetAnchor(inkEAnchor.TopCenter);
    tag.SetAnchorPoint(Vector2(0.5, 0.0));
    tag.SetMargin(inkMargin(0.0, 70.0, 0.0, 0.0));
    tag.SetOpacity(0.7);
    tag.SetInteractive(false);
    tag.SetVisible(false);
    tag.Reparent(window);
    this.m_tag = tag;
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

  // `title`, `about`: keys of Text.reds, {1} the host's name.
  public func Show(title: String, about: String, name: String) -> Void {
    if !this.Build() {
      return;
    }
    if IsDefined(this.m_motion) {
      this.m_motion.Stop();
    }
    this.m_title.SetText(TandemText.F(title, name));
    this.m_about.SetText(TandemText.F(about, name));
    this.m_card.SetOpacity(1.0);
    this.m_card.SetVisible(true);
    // In with a flicker, held, out with another.
    let def = new inkAnimDef();
    TandemStoryCard.Step(def, 0.0, 1.0, 0.0, 0.08);
    TandemStoryCard.Step(def, 0.2, 0.9, 0.08, 0.07);
    TandemStoryCard.Step(def, 0.1, 1.0, 0.18, 0.10);
    TandemStoryCard.Step(def, 1.0, 1.0, 0.28, 2.60);
    TandemStoryCard.Step(def, 1.0, 0.2, 2.88, 0.08);
    TandemStoryCard.Step(def, 0.8, 0.0, 2.96, 0.35);
    this.m_motion = this.m_card.PlayAnimation(def);
    TandemNative.Log(s"story card: \(TandemText.FE(true, title, name, "")) / \(TandemText.FE(true, about, name, ""))");
  }

  // `key` of Text.reds ({1}: `name`) at the top while it holds; "": nothing.
  public func Tag(key: String, name: String) -> Void {
    let on = StrLen(key) > 0;
    let text = on ? TandemText.F(key, name) : "";
    if Equals(text, this.m_tagged) && (!on || IsDefined(this.m_tag)) {
      return;
    }
    this.m_tagged = text;
    if !this.Build() {
      return;
    }
    if on {
      this.m_tag.SetText(text);
      TandemNative.Log(s"story tag: \(TandemText.FE(true, key, name, ""))");
    }
    this.m_tag.SetVisible(on);
  }

  // The session is over.
  public func Clear() -> Void {
    this.m_tagged = "";
    if IsDefined(this.m_motion) {
      this.m_motion.Stop();
    }
    if IsDefined(this.m_card) {
      this.m_card.SetVisible(false);
    }
    if IsDefined(this.m_tag) {
      this.m_tag.SetVisible(false);
    }
  }
}
