// scripts/tandem/Landing.reds outside the game: what it says when core's
// guard (landing::Guard) puts our V back for want of ground.

public abstract class VmStubsLanding {
  public static func TandemStory_LandingStart(x: Float, y: Float, z: Float, hold: Bool, partner: Bool, px: Float, py: Float, pz: Float, now: Float, fx: Float, fy: Float, fz: Float, fromFlags: Int32) -> Void {}

  // 6: no ground in 60 s, put back.
  public static func TandemStory_LandingStep(x: Float, y: Float, z: Float, partner: Bool, px: Float, py: Float, pz: Float, placement: Int32, now: Float, flags: Int32, below: Float, water: Bool) -> Int32 {
    return 6;
  }

  public static func TandemStory_LandingWantsGround() -> Bool {
    return false;
  }

  public static func TandemStory_LandingTarget() -> Vector4 {
    return new Vector4(1.0, 2.0, 3.0, 1.0);
  }

  public static func TandemStory_LandingReturned() -> Int32 {
    return 1;
  }
}

public class TandemVmTestLanding {
  private static func Return(guess: Bool) -> ref<VmPlayer> {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let landing = new TandemLanding();
    landing.GuardSpot(GetGameInstance(), new Vector4(0.0, 0.0, 40.0, 1.0), "a teleport", 0.0, true, 0u);
    if guess {
      landing.Guessed();
    }
    landing.CheckFall(GetGameInstance(), 61.0);
    return player;
  }

  public static func TestReturnIsAFallback() -> Void {
    let player = TandemVmTestLanding.Return(false);
    TandemVmAssert(player.GetWorldPosition().X == 1.0, "put back");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "a teleport of ours: registered");
  }

  // devices-billboard 2026-12-25: find_spot's place beside a billboard 43 m
  // over the street.
  public static func TestASearchsGuessIsNone() -> Void {
    let player = TandemVmTestLanding.Return(true);
    TandemVmAssert(player.GetWorldPosition().X == 1.0, "put back all the same");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "a search's guess: no fallback");
    TandemVmEqualStr(TandemVmGetStr("log"), "landing: a teleport guessed a spot with no ground (not traced): put back at 1.0 2.0 3.0", "said in the log");
  }
}
