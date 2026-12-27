// The two colours of a glamdoc's style (docs/architecture/players.md, "Arm
// cyberware"): the renderer has one pair for the whole scene, our own V's, and
// only a style's plates read it. While our V has no style, a partner's styled
// arms are in their own colours; whose they are is core's rule
// (puppets::SceneArmColours). Handed to the renderer alone, as the game hands
// ours: nothing of it is in a save.

public abstract class TandemArmColours {
  // One of our V's, as its look says it (0xRRGGBB, linear), -1: no style.
  public static func Ours(game: GameInstance, second: Bool) -> Int32 {
    let system = TandemArmColours.System(game);
    if !IsDefined(system) {
      return -1;
    }
    let saved = system.GetSavedData();
    if !saved.enabled {
      return -1;
    }
    return TandemArmColours.Packed(TandemArmColours.Saved(saved, second));
  }

  // As the game hands it over; black with no brand saved (no style yet).
  private static func Saved(saved: CyberwareCustomizationPersistentData, second: Bool) -> Color {
    if !IsDefined(CyberwareCustomizationPersistentData.GetBrandDataID(saved)) {
      return TandemArmColours.Unpacked(0);
    }
    return Color.ToLinear(second ? CyberwareCustomizationPersistentData.GetSecondaryColor(saved) : CyberwareCustomizationPersistentData.GetPrimaryColor(saved));
  }

  public static func Packed(color: Color) -> Int32 {
    return Cast<Int32>(color.Red) * 65536 + Cast<Int32>(color.Green) * 256 + Cast<Int32>(color.Blue);
  }

  public static func Unpacked(rgb: Int32) -> Color {
    let color: Color; // assigned on every path
    color.Red = Cast<Uint8>(rgb / 65536 % 256);
    color.Green = Cast<Uint8>(rgb / 256 % 256);
    color.Blue = Cast<Uint8>(rgb % 256);
    color.Alpha = Cast<Uint8>(255);
    return color;
  }

  // In a session, once a second.
  public static func Tick(system: ref<TandemSystem>, puppets: array<ref<TandemPuppet>>) -> Void {
    if system.Now() < system.armColoursAt {
      return;
    }
    system.armColoursAt = system.Now() + 1.0;
    let there: array<Uint32>;
    for puppet in puppets {
      if puppet.bodyOn {
        ArrayPush(there, puppet.player);
      }
    }
    TandemArmColours.Drive(system.GetGameInstance(), there);
  }

  // The session is over, or the world goes: ours, at once.
  public static func End(game: GameInstance) -> Void {
    let nobody: array<Uint32>;
    TandemArmColours.Drive(game, nobody);
  }

  public static func Drive(game: GameInstance, there: array<Uint32>) -> Void {
    let system = TandemArmColours.System(game);
    if !IsDefined(system) {
      return;
    }
    let saved = system.GetSavedData();
    let step = TandemNative.ArmColoursStep(saved.enabled, system.tandemSetOurs, there);
    system.tandemSetOurs = false;
    if step == 1 {
      system.TandemColours(true, TandemArmColours.Unpacked(TandemNative.ArmColour(false)), TandemArmColours.Unpacked(TandemNative.ArmColour(true)));
      TandemNative.Log(s"arm colours: player \(TandemNative.ArmColoursWhose())'s, our V has no style");
    } else if step == 2 {
      system.TandemColours(saved.enabled, TandemArmColours.Saved(saved, false), TandemArmColours.Saved(saved, true));
      TandemNative.Log("arm colours: our own V's again");
    }
  }

  // (test) The first partner's plates in two colours of their own, whatever
  // the scene's pair is (engine/armtint.hpp): FIRST SECOND, 0xRRGGBB in decimal.
  public static func Tint(system: ref<TandemSystem>, colours: String) -> Void {
    let bodies = system.PuppetPlayers();
    let first = StringToInt(StrBeforeFirst(colours, " "), 0);
    let second = StringToInt(StrAfterFirst(colours, " "), 0);
    let asked = 0;
    let done = 0;
    if ArraySize(bodies) > 0 {
      let body = system.PuppetOf(bodies[0]);
      if IsDefined(body) {
        for component in body.GetComponents() {
          let look = TandemNative.ArmTint(component, first, second);
          if IsNameValid(look) {
            asked += 1;
            if component.ChangeAppearance(look) {
              done += 1;
            }
          }
        }
      }
    }
    TandemNative.Log(s"test tint: \(asked) parts with a brand's plates, \(done) shown in the two colours");
  }

  private static func System(game: GameInstance) -> ref<CyberwareCustomizationSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"CyberwareCustomizationSystem") as CyberwareCustomizationSystem;
  }
}

// The game handed our own V's colours to the renderer since the last look
// (TandemArmColours.Drive).
@addField(CyberwareCustomizationSystem)
public let tandemSetOurs: Bool;

@addMethod(CyberwareCustomizationSystem)
public func TandemColours(enabled: Bool, first: Color, second: Color) -> Void {
  this.SetCustomizationParameters(enabled, first, second);
}

// A style put on or off, a garment's other version of it, a load.
@wrapMethod(CyberwareCustomizationSystem)
public final func RestoreCyberwareCustomization(forcePlayerCustomization: Bool) -> Void {
  wrappedMethod(forcePlayerCustomization);
  this.tandemSetOurs = true;
}

// Other colours of the style worn.
@wrapMethod(CyberwareCustomizationSystem)
private final func OnSaveAndApplyCyberwareCustomizationColorRequest(request: ref<SaveAndApplyCyberWareCustomColorRequest>) -> Void {
  wrappedMethod(request);
  this.tandemSetOurs = true;
}
