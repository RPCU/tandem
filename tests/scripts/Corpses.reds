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

// The copy's ragdoll: how far off it is read (cm), and each lay counted.
public abstract class VmStubsCorpses {
  public static func TandemPresence_CorpseApart(npc: Uint32, entity: ref<Entity>, limbs: Int32) -> Float {
    return Cast<Float>(TandemVmGetInt("apartCm")) / 100.0;
  }

  public static func TandemPresence_LayCorpse(npc: Uint32, entity: ref<Entity>, limbs: Int32) -> String {
    TandemVmSetInt("lays", TandemVmGetInt("lays") + 1);
    return "";
  }
}

// One second and a little of a copy told and laid at `now`.
@addMethod(TandemCorpses)
public func VmTestShow(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, now: Float) -> Void {
  this.Show(shown, body, body.GetEntityID(), now, null);
}

@replaceMethod(TandemCorpses)
private func Recuts(shown: ref<TandemCorpseShown>, body: ref<ScriptedPuppet>, npcs: ref<TandemNpcs>) -> Bool {
  return false;
}

public class TandemVmTestCorpses {
  // The limbs a copy lost, told to the match: a left arm, cut by our own hit
  // (64) and coarsely (8), and a right leg.
  public static func TestTheLimbsCut() -> Void {
    TandemVmEqualInt(TandemCorpses.LimbsOf([]), 0, "none");
    TandemVmEqualInt(TandemCorpses.LimbsOf([64]), 1, "the left arm");
    TandemVmEqualInt(TandemCorpses.LimbsOf([72, 3]), 9, "and the right leg");
  }

  // Laid twice and measured 0.10 m off, a copy slid on to 0.51 m and nothing
  // looked at it any more (pair-corpse-pose, 2026-12-25).
  public static func TestACopyThatSlidesOnIsLaidAgain() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(4001ul, t"Character.Dead", new Vector4(0.0, 5.0, 0.0, 1.0));
    let corpses = new TandemCorpses();
    corpses.Start(GetGameInstance());
    let shown = new TandemCorpseShown();
    shown.npc = 9u;
    TandemVmSetInt("lays", 0);
    TandemVmSetInt("apartCm", 5);
    let now = 100.0;
    while now < 104.0 {
      corpses.VmTestShow(shown, body, now);
      now += 0.5;
    }
    TandemVmAssert(shown.measured, "measured");
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "laid twice, at rest: no more");
    TandemVmSetInt("apartCm", 30);
    corpses.VmTestShow(shown, body, 105.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 3, "slid on: laid again");
    TandemVmSetInt("apartCm", 2);
    corpses.VmTestShow(shown, body, 106.5);
    TandemVmEqualInt(TandemVmGetInt("lays"), 3, "it stays: left alone");
    TandemVmSetInt("apartCm", 30);
    now = 107.0;
    while now < 115.0 {
      corpses.VmTestShow(shown, body, now);
      now += 1.0;
    }
    TandemVmEqualInt(TandemVmGetInt("lays"), 5, "three times at most");
    shown.keeps = 0;
    corpses.VmTestShow(shown, body, 130.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 5, "watched no more");
  }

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
