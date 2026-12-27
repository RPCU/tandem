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
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "laid, and it stays: left alone");
    TandemVmSetInt("apartCm", 30);
    corpses.VmTestShow(shown, body, 105.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "slid on: laid again");
    TandemVmSetInt("apartCm", 2);
    corpses.VmTestShow(shown, body, 106.5);
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "it stays: left alone");
    TandemVmSetInt("apartCm", 30);
    now = 107.0;
    while now < 115.0 {
      corpses.VmTestShow(shown, body, now);
      now += 1.0;
    }
    TandemVmEqualInt(TandemVmGetInt("lays"), 4, "three times at most");
    shown.keeps = 0;
    corpses.VmTestShow(shown, body, 130.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 4, "watched no more");
  }

  // Our V looks at it, 5 m off: slid 0.3 m or told again, it does not jump
  // under its eyes (pair-corpse-pose 2026-12-27: laid again every 1 to 2 s);
  // it is put right once our V looks away.
  public static func TestNoneJumpsWhileWeLook() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(4001ul, t"Character.Dead", new Vector4(0.0, 5.0, 0.0, 1.0));
    let corpses = new TandemCorpses();
    corpses.Start(GetGameInstance());
    let shown = new TandemCorpseShown();
    shown.npc = 9u;
    TandemVmSetInt("lays", 0);
    TandemVmSetInt("apartCm", 5);
    TandemVmSetInt("corpse in view", 1);
    let now = 100.0;
    while now < 104.0 {
      corpses.VmTestShow(shown, body, now);
      now += 0.5;
    }
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "its first lay is made, seen or not");
    TandemVmSetInt("apartCm", 30);
    while now < 140.0 {
      corpses.VmTestShow(shown, body, now);
      now += 0.5;
    }
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "it slid on: not while we look");
    TandemVmSetInt("corpse in view", 0);
    corpses.VmTestShow(shown, body, now + 1.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "but once we look away");
    // Told again, its owner's having slid on.
    shown.lays = 0;
    shown.measured = false;
    TandemVmSetInt("corpse in view", 1);
    corpses.VmTestShow(shown, body, now + 3.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "told again: not while we look");
    TandemVmSetInt("apartCm", 130);
    corpses.VmTestShow(shown, body, now + 4.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 3, "1.3 m off: at once");
    TandemVmSetInt("corpse in view", 0);
    TandemVmSetInt("apartCm", 0);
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
