// A player that goes to another, seen from our game (scripts/tandem/Glitch.reds):
// gone and back with the glitch, shown under it; our own correction without.

@addMethod(TandemSystem)
public func VmTravels() -> ref<TandemGlitch> {
  this.m_travel = new TandemTravel();
  this.m_travel.VmGlitch();
  return this.m_travel.Glitch();
}

@addMethod(TandemTravel)
public func VmGlitch() -> Void {
  this.m_game = GetGameInstance();
  this.m_glitch = TandemGlitch.New(this.m_game);
}

@replaceMethod(TandemGlitch)
public static func At(game: GameInstance, feet: Vector4, path: ResRef) -> Bool {
  TandemVmSetStr("fx", TandemVmGetStr("fx") + s"\(RoundF(feet.Y)) ");
  return true;
}

public class TandemVmTestGlitch {
  private static func Scene() -> ref<TandemSystem> {
    VmScene.Reset();
    TandemVmSetStr("fx", "");
    let system = VmTandemSystem.Register();
    system.Visibility();
    system.VmTravels();
    VmScene.Player(9104ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    return system;
  }

  private static func Last(system: ref<TandemSystem>) -> String {
    let log = (system.Visibility() as VmVisibility).vmLog;
    return ArraySize(log) > 0 ? log[ArraySize(log) - 1] : "";
  }

  public static func TestGoesAndComes() -> Void {
    let system = TandemVmTestGlitch.Scene();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    puppet.controlled = true;
    ArrayPush((system as VmTandemSystem).vmPlayers, 5u);
    ArrayPush((system as VmTandemSystem).vmPuppets, body);
    TandemVmSetNative(body, "teleports", ToVariant(0));
    TandemVmSetTime(1.0);
    VmSession.At(5u, new Vector4(0.0, 5.0, 0.0, 1.0));
    TandemGlitch.Follow(system, puppet);
    TandemVmSetTime(1.1);
    VmSession.At(5u, new Vector4(0.0, 25.0, 0.0, 1.0));
    TandemGlitch.Follow(system, puppet);
    TandemPuppetDriving.SnapPuppet(system, puppet);
    TandemVmEqualStr(TandemVmGetStr("fx"), "5 ", "the glitch where it stood");
    TandemVmEqualStr(TandemVmTestGlitch.Last(system), "+5 arrival", "hidden in the same tick");
    TandemVmAssert(puppet.arrivalAt > 1.1, "to come");
    TandemVmAssert(TandemGlitch.Comes(system, puppet), "its glitch first");
    TandemVmAssert(!TandemGlitch.Comes(system, puppet), "once");
  }

  // Our body left behind, its player where it was: put right as before.
  public static func TestOurCorrectionHasNone() -> Void {
    let system = TandemVmTestGlitch.Scene();
    let body = VmScene.Npc(9101ul, t"Character.TandemPuppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let puppet = system.VmTestPuppet(5u, body);
    TandemVmSetNative(body, "teleports", ToVariant(0));
    VmSession.At(5u, new Vector4(0.0, 17.0, 0.0, 1.0));
    TandemVmSetTime(1.0);
    TandemGlitch.Follow(system, puppet);
    TandemVmSetTime(1.1);
    TandemGlitch.Follow(system, puppet);
    TandemPuppetDriving.SnapPuppet(system, puppet);
    TandemVmEqualStr(TandemVmGetStr("fx"), "", "no glitch");
    TandemVmEqualStr(TandemVmTestGlitch.Last(system), "", "not hidden");
    TandemVmAssert(FromVariant<Int32>(TandemVmNative(body, "teleports")) == 1, "put there");
  }
}
