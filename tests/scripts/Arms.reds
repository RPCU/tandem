// scripts/tandem/Arms.reds outside the game: the arms group our V's look is
// sent with, from the arm cyberware it wears (TandemArms.GroupOf), against
// core's rule (puppets::ArmsGroup, core/src/puppet_rules.cpp).

// The rules as core/src/puppet_rules.cpp answers them; the records each
// test sets (TandemVmSet "weapon:<record>").
public abstract class VmStubsArms {
  public static func TandemPuppetRules_ArmsGroup(holstered: String) -> String {
    if Equals(holstered, "holstered_mantis") || Equals(holstered, "holstered_strong") || Equals(holstered, "holstered_nanowire") || Equals(holstered, "holstered_launcher") {
      return holstered;
    }
    return "holstered_default";
  }

  public static func TandemPuppetRules_ArmsPart(component: String) -> Bool {
    return StrBeginsWith(component, "a0_") || StrContains(component, "nail") || Equals(component, "right_arm") || Equals(component, "left_arm");
  }

  public static func TandemPuppetRules_ArmsStep(hide: Bool, hidden: Bool, armsCheckAt: Float, now: Float) -> Int32 {
    if !hide {
      return hidden ? 2 : 0;
    }
    return !hidden || now >= armsCheckAt ? 1 : 0;
  }

  public static func TweakDBInterface_GetWeaponItemRecord(path: TweakDBID) -> ref<WeaponItem_Record> {
    return TandemVmGet("weapon:" + TDBID.ToStringDEBUG(path)) as WeaponItem_Record;
  }
}

// An arm cyberware's record: its holstered item.
public class VmArmsRecord extends WeaponItem_Record {
  public let vmHolstered: ref<Item_Record>;

  public func HolsteredItem() -> wref<Item_Record> {
    return this.vmHolstered;
  }
}

// A holstered arms item's record: its appearance (the arms group).
public class VmHolsteredRecord extends Item_Record {
  public let vmAppearance: CName;

  public func AppearanceName() -> CName {
    return this.vmAppearance;
  }
}

public class TandemVmTestArms {
  // Installed under `record`, its holstered item showing `appearance`
  // (n"None": a record with no holstered item).
  private static func Install(record: TweakDBID, appearance: CName) -> Void {
    let arms = new VmArmsRecord();
    if NotEquals(appearance, n"None") {
      let holstered = new VmHolsteredRecord();
      holstered.vmAppearance = appearance;
      arms.vmHolstered = holstered;
    }
    TandemVmSet("weapon:" + TDBID.ToStringDEBUG(record), arms);
  }

  // Each of the game's four arm cyberware sends its own arms; none worn, one
  // with no holstered item and a mod's unknown arms send the plain ones.
  public static func TestGroupOfTheArmsWorn() -> Void {
    TandemVmTestArms.Install(t"Items.MantisBlades", n"holstered_mantis");
    TandemVmTestArms.Install(t"Items.StrongArms", n"holstered_strong");
    TandemVmTestArms.Install(t"Items.NanoWires", n"holstered_nanowire");
    TandemVmTestArms.Install(t"Items.ProjectileLauncher", n"holstered_launcher");
    TandemVmTestArms.Install(t"Items.VmBareArms", n"None");
    TandemVmTestArms.Install(t"Items.VmModClaws", n"holstered_mod_claws");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.MantisBlades"), "holstered_mantis", "mantis blades");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.StrongArms"), "holstered_strong", "gorilla arms");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.NanoWires"), "holstered_nanowire", "monowire");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.ProjectileLauncher"), "holstered_launcher", "launcher");
    TandemVmEqualStr(TandemArms.GroupOf(TDBID.None()), "holstered_default", "none worn");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.VmBareArms"), "holstered_default", "no holstered item");
    TandemVmEqualStr(TandemArms.GroupOf(t"Items.VmModClaws"), "holstered_default", "a mod's arms");
  }
}
