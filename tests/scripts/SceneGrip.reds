// A prop in a hand as the host's holds it (Scenes.reds ApplyGrip), before
// anything is set: the item put there this tick is not read at the hand yet.

public class TandemVmTestSceneGrip {
  public static func TestAnUnreadItemWaits() -> Void {
    TandemVmSetStr("fallback", "");
    let scenes = new TandemScenes();
    let held = new TandemSceneHeld();
    held.prop = 1u;
    held.GripAnew();
    TandemVmAssert(scenes.GripWaits(held, -1.0), "not read: nothing to set it from");
    TandemVmAssert(scenes.GripWaits(held, -1.0), "nor the next tick");
    TandemVmAssert(!held.gripSet && !held.gripChecked && held.gripTries > 0, "asked again");
    TandemVmAssert(!scenes.GripWaits(held, 0.13), "read: set now");
    held.gripSet = true;
    TandemVmAssert(!scenes.GripWaits(held, -1.0), "once set, the check's own to judge");
  }

  // Never read (a body with no such slot): given up, and said.
  public static func TestGivenUpIsSaid() -> Void {
    TandemVmSetStr("fallback", "");
    let scenes = new TandemScenes();
    let held = new TandemSceneHeld();
    held.prop = 1u;
    held.GripAnew();
    let ticks = 0;
    while held.gripTries > 0 && ticks < 50 {
      scenes.GripWaits(held, -1.0);
      ticks += 1;
    }
    TandemVmEqualInt(ticks, 8, "about two seconds");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "scene grip"), "said");
  }
}
