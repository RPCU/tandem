// A copy of a body lying dead on another game (scripts/tandem/Corpses.reds):
// when the `corpse pose` fallback is said of one that went unlaid.

@addMethod(TandemCorpses)
public func VmTestWent(tries: Int32) -> Void {
  let shown = new TandemCorpseShown();
  shown.npc = 8u;
  shown.firstTry = 100.0;
  shown.triedAt = tries > 0 ? 99.0 + Cast<Float>(tries) : -1.0;
  shown.lastWhy = tries > 0 ? "none of its 1 ragdoll component(s) has a physics body" : "";
  this.GiveUp(shown, "its copy went");
  this.GiveUp(shown, "its copy went");
}

public class TandemVmTestCorpses {
  public static func TestOneGoneAfterItsFirstTryIsNoFallback() -> Void {
    TandemVmSetInt("fallbacks", 0);
    let corpses = new TandemCorpses();
    corpses.VmTestWent(0);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "never tried");
    corpses.VmTestWent(1);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "gone before its second try");
    corpses.VmTestWent(2);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "tried again and unlaid: said once");
  }
}
