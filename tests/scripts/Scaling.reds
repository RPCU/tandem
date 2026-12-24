// scripts/tandem/Scaling.reds outside the game: when the notice that enemies
// are tougher together may come.
public class TandemVmTestScalingNotice {
  public static func TestNeverInABossFight() -> Void {
    TandemVmAssert(TandemScaling.Tells(2, false, false, false), "an ordinary enemy near two");
    TandemVmAssert(!TandemScaling.Tells(2, false, true, false), "a boss, its bar not up yet");
    TandemVmAssert(!TandemScaling.Tells(2, false, false, true), "one beside a boss, its bar up");
    TandemVmAssert(!TandemScaling.Tells(2, true, false, false), "said before");
    TandemVmAssert(!TandemScaling.Tells(1, false, false, false), "near one of us alone");
  }
}
