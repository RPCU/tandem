// The two colours of a glamdoc's style (docs/architecture/players.md, "Arm
// cyberware"): the renderer has one pair for the whole scene, our own V's, and
// only a style's plates read it. A partner's plates have a picture of their own
// in its colours (Paint). Where the plugin cannot make one ("arm tint"), the
// scene's pair is a partner's while our V has no style: whose is core's rule
// (puppets::SceneArmColours), handed to the renderer alone, as the game hands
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
        let body = system.PuppetOf(puppet.player);
        if IsDefined(body) {
          TandemArmColours.Paint(puppet, body, false);
        }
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

  // The styled plates on a partner's body in its own two colours (the plugin's
  // engine/armtint.hpp): each part that has some, as it comes. True: all are,
  // and were before this look. The parts of a drawn arm are off until then
  // (`hold`, which looks at those alone), so that none is seen in our V's
  // colours first; its own arms stay on meanwhile.
  public static func Paint(puppet: ref<TandemPuppet>, body: ref<GameObject>, hold: Bool) -> Bool {
    let settled = true;
    let components = body.GetComponents();
    let wires = hold && TandemArms.HasWires(body, components);
    for component in components {
      if StrBeginsWith(NameToString(component.GetName()), "a0_") && (!hold || TandemArms.KindOn(component, wires, puppet.armsOwn) >= 2) {
        let look = TandemNative.ArmTint(component, puppet.player);
        if IsNameValid(look) {
          settled = false;
          if hold && component.IsEnabled() {
            component.Toggle(false);
            ArrayPush(puppet.armsUnpainted, component);
          }
          if NotEquals(look, n"tandem_tint_waits") {
            component.ChangeAppearance(look);
          }
        }
      }
    }
    return settled;
  }

  // A drawn arm's parts held back (Paint) are seen again.
  public static func Show(puppet: ref<TandemPuppet>) -> Void {
    for component in puppet.armsUnpainted {
      if IsDefined(component) {
        component.Toggle(true);
      }
    }
    ArrayClear(puppet.armsUnpainted);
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

// A style changes only while our V's arms are away, and have been for 3 s (solo
// too). The engine takes a drawn arm's parts off by the style of that moment:
// one changed before leaves the old ones on V, more at each change, until a list
// of the engine's runs over and the game dies (research appearance.md §13.533).
// The game asks for one wherever V is: a jacket put on or off with the arms out
// (PlayerPuppet.OnItemAddedToSlot, its version for long sleeves). What is asked
// is in the game's own saved data at once, so the last one asked is put on.
public class TandemArmStyleWait extends DelayCallback {
  public let m_system: wref<CyberwareCustomizationSystem>;
  public let m_force: Bool;

  public func Call() -> Void {
    let system = this.m_system;
    if !IsDefined(system) {
      return;
    }
    let player = GetPlayer(system.GetGameInstance());
    if TandemArmStyleWait.Busy(player) {
      GameInstance.GetDelaySystem(system.GetGameInstance()).DelayCallback(this, 0.5, false);
      return;
    }
    system.tandemStyleWait = null;
    TandemNative.Log("arm style: put on, our V's arms are away");
    system.RestoreCyberwareCustomization(this.m_force);
  }

  public static func Busy(player: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(player) {
      return false;
    }
    return TDBID.IsValid(TandemArms.Drawn(player)) || player.tandemArmsAwayAt > 0.0 && TandemArmStyleWait.Now(player) - player.tandemArmsAwayAt < 3.0;
  }

  public static func Now(player: ref<PlayerPuppet>) -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(player.GetGame()));
  }
}

// When arm cyberware last left our V's hand (0: not yet).
@addField(PlayerPuppet)
public let tandemArmsAwayAt: Float;

@wrapMethod(PlayerPuppet)
protected cb func OnItemRemovedFromSlot(evt: ref<ItemRemovedFromSlot>) -> Bool {
  if (evt.GetSlotID() == t"AttachmentSlots.WeaponRight" || evt.GetSlotID() == t"AttachmentSlots.WeaponLeft") && TandemArms.IsArms(ItemID.GetTDBID(evt.GetItemID())) {
    this.tandemArmsAwayAt = TandemArmStyleWait.Now(this);
  }
  return wrappedMethod(evt);
}

@addField(CyberwareCustomizationSystem)
public let tandemStyleWait: ref<TandemArmStyleWait>;

// A style put on or off, a garment's other version of it, a load.
@wrapMethod(CyberwareCustomizationSystem)
public final func RestoreCyberwareCustomization(forcePlayerCustomization: Bool) -> Void {
  if IsDefined(this.tandemStyleWait) {
    this.tandemStyleWait.m_force = this.tandemStyleWait.m_force || forcePlayerCustomization;
    return;
  }
  if TandemArmStyleWait.Busy(GetPlayer(this.GetGameInstance())) {
    let wait = new TandemArmStyleWait();
    wait.m_system = this;
    wait.m_force = forcePlayerCustomization;
    this.tandemStyleWait = wait;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(wait, 0.5, false);
    TandemNative.Log("arm style: waits until our V's arms are away");
    return;
  }
  wrappedMethod(forcePlayerCustomization);
  this.tandemSetOurs = true;
}

// Other colours of the style worn.
@wrapMethod(CyberwareCustomizationSystem)
private final func OnSaveAndApplyCyberwareCustomizationColorRequest(request: ref<SaveAndApplyCyberWareCustomColorRequest>) -> Void {
  wrappedMethod(request);
  this.tandemSetOurs = true;
}
