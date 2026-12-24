// scripts/tandem/TestQuery.reds, `test query popup`, outside the game: no
// widget is no popup. (The walk through the widgets is the game's to prove:
// a stub of a widget's native method does not know which widget it is.)
public class TandemVmTestTutorialPopup {
  public static func TestNoWidgetIsNoPopup() -> Void {
    TandemVmAssert(!IsDefined(TandemTestPopup.Drawn(null, 8)), "no widget");
  }
}
