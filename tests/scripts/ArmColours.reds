// scripts/tandem/ArmColours.reds outside the game: what is handed to the
// game's renderer, and when (whose: core's puppets::SceneArmColours, its own
// doctest; answered here as each test says).

public abstract class VmStubsArmColours {
  public static func TandemNative_ArmColoursStep(ours: Bool, gameSet: Bool, there: array<Uint32>) -> Int32 {
    TandemVmSetStr("asked", s"\(ours) \(gameSet) \(ArraySize(there))");
    return TandemVmGetInt("colour step");
  }

  public static func TandemNative_ArmColour(second: Bool) -> Int32 {
    return second ? 258 : 16711680;
  }

  public static func TandemNative_ArmColoursWhose() -> Uint32 {
    return 2u;
  }
}

@replaceMethod(CyberwareCustomizationSystem)
public func TandemColours(enabled: Bool, first: Color, second: Color) -> Void {
  TandemVmSetStr("handed", TandemVmGetStr("handed") + s"\(enabled) \(TandemArmColours.Packed(first)) \(TandemArmColours.Packed(second));");
}

@addMethod(CyberwareCustomizationSystem)
public func VmStyled(enabled: Bool) -> Void {
  this.savedData.enabled = enabled;
}

public class TandemVmTestArmColours {
  private static func Fresh(step: Int32) -> ref<CyberwareCustomizationSystem> {
    VmScene.Reset();
    let system = new CyberwareCustomizationSystem();
    TandemVmSet("system:CyberwareCustomizationSystem", system);
    system.VmStyled(false);
    TandemVmSetStr("handed", "");
    TandemVmSetStr("asked", "");
    TandemVmSetInt("colour step", step);
    return system;
  }

  // Alone, or with no styled arms about: core keeps, the renderer hears nothing.
  public static func TestNothingIsHandedWithNoStyledPartner() -> Void {
    let game = GetGameInstance();
    TandemVmTestArmColours.Fresh(0);
    TandemArmColours.End(game);
    TandemArmColours.Drive(game, [2u]);
    TandemVmEqualStr(TandemVmGetStr("handed"), "", "nothing");
    TandemVmEqualInt(TandemArmColours.Ours(game, false), -1, "no style of ours to say");
  }

  // Theirs on, then ours back as the game has them: no style, no colours.
  public static func TestTheirsThenOurs() -> Void {
    let game = GetGameInstance();
    let system = TandemVmTestArmColours.Fresh(1);
    TandemArmColours.Drive(game, [2u, 3u]);
    TandemVmEqualStr(TandemVmGetStr("asked"), "false false 2", "our V has no style, two partners there");
    TandemVmEqualStr(TandemVmGetStr("handed"), "true 16711680 258;", "red, and theirs");
    TandemVmSetInt("colour step", 2);
    TandemArmColours.End(game);
    TandemVmEqualStr(TandemVmGetStr("asked"), "false false 0", "nobody there any more");
    TandemVmEqualStr(TandemVmGetStr("handed"), "true 16711680 258;false 0 0;", "ours again");
    system.VmStyled(true);
    TandemVmEqualInt(TandemArmColours.Ours(game, true), 0, "a style of ours is said");
  }

  // The game's own word is told to core once.
  public static func TestWhatTheGameSetIsToldOnce() -> Void {
    let game = GetGameInstance();
    let system = TandemVmTestArmColours.Fresh(0);
    system.tandemSetOurs = true;
    TandemArmColours.Drive(game, [2u]);
    TandemVmEqualStr(TandemVmGetStr("asked"), "false true 1", "the game set ours");
    TandemArmColours.Drive(game, [2u]);
    TandemVmEqualStr(TandemVmGetStr("asked"), "false false 1", "once");
  }

  public static func TestColoursGoAndComeWhole() -> Void {
    for rgb in [0, 255, 65280, 16711680, 16777215, 1193046] {
      TandemVmEqualInt(TandemArmColours.Packed(TandemArmColours.Unpacked(rgb)), rgb, "the same colour");
    }
  }
}
