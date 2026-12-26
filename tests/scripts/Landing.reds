// scripts/tandem/Landing.reds outside the game: what it says when core's
// guard (landing::Guard) puts our V back for want of ground.

public abstract class VmStubsLanding {
  public static func TandemStory_LandingStart(x: Float, y: Float, z: Float, hold: Bool, partner: Bool, px: Float, py: Float, pz: Float, now: Float, fx: Float, fy: Float, fz: Float, fromFlags: Int32) -> Void {}

  // 6: no ground in 60 s, put back, said once (landing::Guard); then what
  // "landingThen" says.
  public static func TandemStory_LandingStep(x: Float, y: Float, z: Float, partner: Bool, px: Float, py: Float, pz: Float, placement: Int32, now: Float, flags: Int32, below: Float, water: Bool) -> Int32 {
    if TandemVmGetInt("landingSaid") == 1 {
      return TandemVmGetInt("landingThen");
    }
    TandemVmSetInt("landingSaid", 1);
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

  private static func Screen(up: Bool) -> Void {
    GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().UI_System).SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, up);
  }

  // Core says a put-back once: one a screen kept waiting was never made, and
  // our V fell on under the street.
  public static func TestAPutBackWaitsForTheScreen() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let landing = new TandemLanding();
    landing.GuardSpot(GetGameInstance(), new Vector4(0.0, 0.0, 40.0, 1.0), "a teleport", 0.0, true, 0u);
    TandemVmTestLanding.Screen(true);
    landing.CheckFall(GetGameInstance(), 61.0);
    landing.CheckFall(GetGameInstance(), 61.1);
    TandemVmAssert(player.GetWorldPosition().X == 0.0, "a screen is up: waits");
    TandemVmTestLanding.Screen(false);
    landing.CheckFall(GetGameInstance(), 61.2);
    TandemVmAssert(player.GetWorldPosition().X == 1.0, "the screen gone: put back");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said as it is made");
    GameInstance.GetTeleportationFacility(GetGameInstance()).Teleport(player, new Vector4(5.0, 0.0, 0.0, 1.0), new EulerAngles());
    landing.CheckFall(GetGameInstance(), 61.3);
    TandemVmAssert(player.GetWorldPosition().X == 5.0, "once");
  }

  // Its ground came, or it was sent elsewhere, while it waited: not made.
  public static func TestAWaitingPutBackIsDropped() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let landing = new TandemLanding();
    landing.GuardSpot(GetGameInstance(), new Vector4(0.0, 0.0, 40.0, 1.0), "a teleport", 0.0, true, 0u);
    TandemVmTestLanding.Screen(true);
    landing.CheckFall(GetGameInstance(), 61.0);
    TandemVmTestLanding.Screen(false);
    landing.GuardSpot(GetGameInstance(), new Vector4(9.0, 0.0, 40.0, 1.0), "another", 61.1, true, 0u);
    landing.CheckFall(GetGameInstance(), 61.2);
    TandemVmAssert(player.GetWorldPosition().X == 0.0, "another teleport since: not made");
  }
}
