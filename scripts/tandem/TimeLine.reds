// A downed player's time on the HUD, one look for both: over our own downed
// view how long before we get up by ourselves (PartyHud.reds DownNote), and
// in a downed partner's entry of the party list what is left of our revive.
// A few words, then the seconds, larger: the game's own font and its light
// text colour on its dark one, readable on the red downed effect and before
// a bright sky (thin red text was neither, 2026-12-24, revive-countdown).

public class TandemTimeLine {
  public let root: ref<inkFlex>;
  private let m_words: ref<inkText>;
  private let m_seconds: ref<inkText>;
  private let m_more: ref<inkText>;

  // `size`: the words' height, in the HUD's units; the seconds' is twice it.
  public static func Make(name: CName, size: Int32) -> ref<TandemTimeLine> {
    let line = new TandemTimeLine();
    let root = new inkFlex();
    root.SetName(name);
    root.SetFitToContent(true);
    root.SetInteractive(false);
    root.SetVisible(false);
    line.root = root;
    // Behind the words, as large as they are.
    let back = new inkRectangle();
    back.SetName(n"back");
    back.SetSize(Vector2(1.0, 1.0));
    back.SetHAlign(inkEHorizontalAlign.Fill);
    back.SetVAlign(inkEVerticalAlign.Fill);
    // (The colour first: a style's name not found leaves a widget white.)
    back.SetTintColor(HDRColor(0.0, 0.0, 0.0, 1.0));
    TandemPartyHud.Tint(back, n"MainColors.Black", 0u);
    back.SetOpacity(0.8);
    back.SetInteractive(false);
    back.Reparent(root);
    let side = Cast<Float>(size) * 0.7;
    let box = new inkVerticalPanel();
    box.SetName(n"box");
    box.SetFitToContent(true);
    box.SetMargin(inkMargin(side, side * 0.2, side, side * 0.3));
    box.SetInteractive(false);
    box.Reparent(root);
    let row = new inkHorizontalPanel();
    row.SetName(n"row");
    row.SetFitToContent(true);
    row.SetHAlign(inkEHorizontalAlign.Center);
    row.SetInteractive(false);
    row.Reparent(box);
    line.m_words = TandemPartyHud.Text(n"words", size, n"Medium", n"MainColors.White", 0u);
    line.m_words.SetVAlign(inkEVerticalAlign.Center);
    line.m_words.Reparent(row);
    line.m_seconds = TandemPartyHud.Text(n"seconds", size * 2, n"Semi-Bold", n"MainColors.White", 0u);
    line.m_seconds.SetVAlign(inkEVerticalAlign.Center);
    line.m_seconds.SetMargin(inkMargin(side * 0.6, 0.0, 0.0, 0.0));
    line.m_seconds.Reparent(row);
    line.m_more = TandemPartyHud.Text(n"more", size * 3 / 4, n"Medium", n"MainColors.White", 0u);
    line.m_more.SetHAlign(inkEHorizontalAlign.Center);
    line.m_more.SetVisible(false);
    line.m_more.Reparent(box);
    return line;
  }

  // "": nothing to say, the whole line gone.
  public func Say(words: String, seconds: String, opt more: String) -> Void {
    this.m_words.SetText(words);
    this.m_seconds.SetText(seconds);
    this.m_more.SetText(more);
    this.m_more.SetVisible(StrLen(more) > 0);
    this.root.SetVisible(StrLen(words) > 0);
  }

  // As it reads on screen, the smaller line left out ("none": not shown).
  public func Read() -> String {
    return this.root.IsVisible() ? s"\(this.m_words.GetText()) \(this.m_seconds.GetText())" : "none";
  }
}
