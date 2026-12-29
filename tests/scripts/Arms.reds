// scripts/tandem/Arms.reds outside the game: the arms group our V's look is
// sent with, from the arm cyberware it wears (TandemArms.GroupOf), against
// core's rule (puppets::ArmsGroup, core/src/puppet_rules.cpp).

// The rules as core/src/puppet_rules.cpp answers them. The records each test
// sets are what TweakDBInterface.Get*Record finds ("record:<id>").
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

// Our V's equipment with `item` in its arms area (the game's own data).
@addMethod(EquipmentSystemPlayerData)
public func VmWearArms(item: ItemID) -> Void {
  let slot: SEquipSlot;
  slot.itemID = item;
  let area: SEquipArea;
  area.areaType = gamedataEquipmentArea.ArmsCW;
  ArrayPush(area.equipSlots, slot);
  ArrayClear(this.m_equipment.equipAreas);
  ArrayPush(this.m_equipment.equipAreas, area);
  ArrayResize(this.m_equipAreaIndexCache, 60);
  this.m_equipAreaIndexCache[EnumInt(gamedataEquipmentArea.ArmsCW)] = 0;
}

// (IComponent.IsEnabled is the engine's: every part of the VM's is drawn.)
@replaceMethod(TandemArms)
private static func Shows(component: ref<IComponent>) -> Bool {
  return true;
}

// Our look, counted as it goes to the plugin.
public abstract class VmStubsArmsSent {
  public static func TandemNative_SubmitAppearance(state: ref<gameuiICharacterCustomizationState>, male: Bool, voiceMale: Bool, arms: String, element: String, firstColour: Int32, secondColour: Int32, items: array<TweakDBID>, hints: array<TandemRecordHint>) -> Int32 {
    TandemVmSetInt("looks sent", TandemVmGetInt("looks sent") + 1);
    return 15;
  }
}

// What the plugin is asked to put on a body (VmStubsArmsDrawn answers
// "drawAnswer").
public abstract class VmStubsArmsDrawn {
  public static func TandemNative_HasOwnLook(entity: ref<Entity>) -> Bool {
    return TandemVmGetInt("arms loud") == 0;
  }

  public static func TandemNative_DrawArms(entity: ref<Entity>, player: Uint32, arms: Int32, male: Bool) -> Int32 {
    TandemVmSetStr("drawn", TandemVmGetStr("drawn") + s"\(arms)\(male ? "m" : "f") ");
    return TandemVmGetInt("drawAnswer");
  }
}

@addMethod(TandemArms)
public static func VmTestOther(puppet: ref<TandemPuppet>, body: ref<ScriptedPuppet>, drawn: TweakDBID) -> Void {
  TandemArms.Other(puppet, body, drawn);
}

// The parts Hide takes for its own (the VM has no Toggle).
@addMethod(TandemArms)
public static func VmTestOwn(puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Int32 {
  let own = 0;
  let components = body.GetComponents();
  for component in components {
    own += TandemArms.KindOn(component, true, puppet.armsOwn) == 1 ? 1 : 0;
  }
  return own;
}

// How often the count of sets speaks up on this body: 0 or 1.
@addMethod(TandemArms)
public static func VmTestSets(puppet: ref<TandemPuppet>, body: ref<GameObject>) -> Int32 {
  let names: array<String>;
  let components = body.GetComponents();
  for component in components {
    if TandemArms.KindOn(component, true, puppet.armsOwn) >= 2 {
      ArrayPush(names, NameToString(component.GetName()));
    }
  }
  return TandemArms.TwoSets(names, 3, true) ? 1 : 0;
}

@replaceMethod(TandemArms)
public static func Number(drawn: TweakDBID) -> Int32 {
  return drawn == t"Items.NanoWires" ? 3 : drawn == t"Items.MantisBlades" ? 1 : drawn == t"Items.ProjectileLauncher" ? 4 : drawn == t"Items.StrongArms" ? 2 : 0;
}

@replaceMethod(TandemArms)
public static func Drawn(body: ref<GameObject>) -> TweakDBID {
  return TandemVmGetInt("monowire") == 1 ? t"Items.NanoWires" : TandemVmGetInt("fists") == 1 ? t"Items.StrongArms" : TDBID.None();
}

public class TandemVmTestArms {
  // Her plain arms are a0_001_, not a0_000_ as a man's: they were taken for
  // the item's and stayed on under every drawn arm; and her monowire's hands,
  // a holstered one's by name, for her own (arms-woman, 2026-12-26: these are
  // its log's names).
  public static func TestAWomansOwnArmsAndHerMonowire() -> Void {
    let her = new VmMeshedPuppet();
    let none: array<wref<IComponent>>;
    her.VmWear(["a0_001_pwa_base_hq__full", "a0_001_pwa_base_hq__full8640", "a0_001__personal_link_tpp4537", "a0_000_pwa_base_nails_l", "a0_000_pwa_base_nails_r"], false);
    for name in ["a0_001_pwa_base_hq__full", "a0_001_pwa_base_hq__full8640"] {
      TandemVmEqualInt(TandemArms.Kind(name, false), 1, name + ": her own");
    }
    TandemVmSetInt("monowire", 1);
    TandemVmEqualInt(TandemArms.ItemHands(her, none), 0, "drawn, its meshes not there yet");
    her.VmWear(["a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless"], false);
    TandemVmEqualInt(TandemArms.ItemHands(her, none), 2, "her monowire's two hands");
    TandemVmSetInt("monowire", 0);
    TandemVmEqualInt(TandemArms.ItemHands(her, none), 0, "holstered: her own");
    // A man's plain one, a holstered monowire in his look.
    let him = new VmMeshedPuppet();
    him.VmWear(["a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless", "a0_002_ma__monowire_whip_l", "a0_002_ma__monowire_whip_r"], false);
    TandemVmSetInt("monowire", 1);
    TandemVmEqualInt(TandemArms.ItemHands(him, none), 2, "the two with their cable, not the holstered ones");
    TandemVmSetInt("monowire", 0);
  }

  // The engine's own drawn arms are our V's, on a body of our V's sex alone:
  // a partner's are asked for by us, once, and taken off again (arms-host,
  // combat-throw-launcher, 2026-12-25), of either sex.
  public static func TestAPartnersDrawnArmsAreAskedFor() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let her = VmScene.Npc(5001ul, t"Character.TandemPuppetWa", new Vector4(0.0, 5.0, 0.0, 1.0));
    her.vmWoman = true;
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    TandemVmSetStr("drawn", "");
    TandemVmSetInt("drawAnswer", 3);
    TandemArms.VmTestOther(puppet, her, t"Items.MantisBlades");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "", "no look on yet: not asked");
    puppet.bodyOn = true;
    TandemArms.VmTestOther(puppet, her, t"Items.MantisBlades");
    TandemArms.VmTestOther(puppet, her, t"Items.MantisBlades");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "1f ", "hers, asked once");
    TandemVmSetInt("drawAnswer", -2);
    TandemArms.VmTestOther(puppet, her, TDBID.None());
    TandemVmSetInt("drawAnswer", 0);
    TandemArms.VmTestOther(puppet, her, TDBID.None());
    TandemArms.VmTestOther(puppet, her, TDBID.None());
    TandemVmEqualStr(TandemVmGetStr("drawn"), "1f 0f 0f ", "busy: asked again, then off");
    let him = VmScene.Npc(5002ul, t"Character.TandemPuppetMa", new Vector4(0.0, 6.0, 0.0, 1.0));
    let same = new TandemPuppet();
    same.bodyOn = true;
    TandemVmSetStr("drawn", "");
    TandemVmSetInt("arms loud", 1);
    TandemArms.VmTestOther(same, him, t"Items.ProjectileLauncher");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "", "it took our V's look: left to the engine");
    TandemVmSetInt("arms loud", 0);
    TandemVmSetInt("drawAnswer", 3);
    TandemArms.VmTestOther(same, him, t"Items.ProjectileLauncher");
    TandemArms.VmTestOther(same, him, t"Items.ProjectileLauncher");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "4m ", "our own V's sex: his, asked once");
    TandemArms.VmTestOther(same, him, TDBID.None());
    TandemVmEqualStr(TandemVmGetStr("drawn"), "4m 0m ", "put away");
  }

  // A test's style waits until our V's arms have been away for 3 s: changed
  // sooner, the engine left their parts on V (a reset killed the game,
  // 2026-12-28 09:24).
  public static func TestAStyleWaitsForTheArms() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let wait = new TandemStyleWait();
    wait.m_player = player;
    wait.m_next = "test style off#1";
    player.tandemStyleNext = wait.m_next;
    TandemVmSetInt("fists", 1);
    let i = 0;
    while i < 20 {
      wait.Call();
      i += 1;
    }
    TandemVmEqualInt(TandemStyleTest.Waits(player), 1, "its arms are out");
    TandemVmSetInt("fists", 0);
    i = 0;
    while i < 11 {
      wait.Call();
      i += 1;
    }
    TandemVmEqualInt(TandemStyleTest.Waits(player), 1, "not away long enough");
    wait.Call();
    TandemVmEqualInt(TandemStyleTest.Waits(player), 0, "away for 3 s: changed");
    // Out for good: given up, and never changed under them.
    TandemVmSetInt("fists", 1);
    wait.m_looks = 0;
    player.tandemStyleNext = wait.m_next;
    i = 0;
    while i < 80 {
      wait.Call();
      i += 1;
    }
    TandemVmEqualStr(TandemVmGetStr("log"), "test style: our V's arms are still out after 20 s: its style is not changed", "said");
    TandemVmSetInt("fists", 0);
  }

  // The game's own style changes wait for our V's arms too (a jacket put on
  // with them out).
  public static func TestTheGamesStyleWaitsForTheArms() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetTime(10.0);
    TandemVmSetInt("fists", 0);
    TandemVmAssert(!TandemArmStyleWait.Busy(player), "never out: at once");
    TandemVmSetInt("fists", 1);
    TandemVmAssert(TandemArmStyleWait.Busy(player), "out: it waits");
    TandemVmSetInt("fists", 0);
    player.tandemArmsAwayAt = TandemArmStyleWait.Now(player) - 1.0;
    TandemVmAssert(TandemArmStyleWait.Busy(player), "just away: it waits");
    player.tandemArmsAwayAt = TandemArmStyleWait.Now(player) - 3.5;
    TandemVmAssert(!TandemArmStyleWait.Busy(player), "away for 3 s: now");
    TandemVmAssert(!TandemArmStyleWait.Busy(null), "no V yet (a load): at once");
  }

  // Its look's arms alone are others (a glamdoc's style), its drawn ones out:
  // those go first, nothing is drawn meanwhile, and they come back over the new
  // ones, whose names are read then.
  public static func TestDrawnArmsMakeRoomForTheLooks() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let him = VmScene.Npc(5003ul, t"Character.TandemPuppetMa", new Vector4(0.0, 6.0, 0.0, 1.0));
    let puppet = new TandemPuppet();
    puppet.bodyOn = true;
    TandemVmSetStr("drawn", "");
    TandemVmSetInt("drawAnswer", 3);
    TandemArms.VmTestOther(puppet, him, t"Items.MantisBlades");
    puppet.armsSeen = 3;
    puppet.armsPainted = true;
    ArrayPush(puppet.armsUnpainted, null);
    TandemVmSetInt("drawAnswer", -2);
    TandemArms.MakeRoom(puppet, him);
    TandemVmEqualInt(puppet.armsPut, 1, "busy: still on it");
    TandemVmSetInt("drawAnswer", 0);
    TandemArms.MakeRoom(puppet, him);
    TandemVmEqualInt(puppet.armsPut, 0, "off it");
    TandemVmEqualInt(puppet.armsSeen, 0, "its own arms are seen again");
    TandemVmEqualInt(ArraySize(puppet.armsUnpainted), 0, "no part of it stays held back");
    TandemVmAssert(!puppet.armsPainted, "the next ones wait for their colours again");
    TandemVmSetInt("drawAnswer", 3);
    TandemArms.VmTestOther(puppet, him, t"Items.MantisBlades");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "1m 0m 0m ", "not drawn again before the look has its arms");
    puppet.armsWait = false;
    TandemArms.VmTestOther(puppet, him, t"Items.MantisBlades");
    TandemVmEqualStr(TandemVmGetStr("drawn"), "1m 0m 0m 1m ", "in the new style");
  }

  // The meshes the engine puts on a partner's body for the cyberware in its
  // hand are not its own: switched off with them, its sleeves were empty
  // (pair-arms' log, 2026-12-24: these are its names).
  public static func TestTheDrawnArmsAreNotItsOwn() -> Void {
    for name in ["a0_003_ma__mantisblade_left", "a0_003_wa__mantisblade_right", "a0_005_ma__strongarms_l", "a0_005_wa__strongarms_r", "a0_002_ma__monowire_whip_l", "a0_002_wa__monowire_whip_r", "a0_006_ma__launcher_shells1525", "a0_006_wa__launcher_shells8722"] {
      TandemVmEqualInt(TandemArms.Kind(name, false), 2, name + ": a hand of the item's");
    }
    for name in ["a0_003_wa__mantisblade_left_blade", "a0_003_wa__mantisblade_right_mechanisms2035", "a0_003_wa__mantisblade_nails_l", "a0_003_ma__mantisblade_upperarm_left", "a0_005_ma__strongarms_int_l", "a0_005_ma__strongarms_cyberware_r", "a0_002_wa__monowire_whip_whip1_l", "a0_006_ma__launcher_upperarm_right", "a0_006_ma__launcher_nails_l"] {
      TandemVmEqualInt(TandemArms.Kind(name, false), 3, name + ": another part of it");
    }
    for name in ["a0_000_ma_base__full_ag_hq1491", "a0_000_pma_base__nails_l", "a0_000_pwa_fpp__nails_r", "a0_001__personal_link_default_holstered", "a0_001__personal_link_tpp4537", "a0_003_ma__mantisblade_holstered_left6562", "a0_003_ma__mantisblade_holstered_upperarm_right", "a0_003_wa__mantisblade_photomode_right", "a0_005_ma__strongarms_holstered_cyberware_l", "a0_005_wa__strongarms_photo_mode_l", "a0_002_wa__monowire_whip_l_cableless4788", "a0_002_wa__monowire_whip_r_cableless", "a0_006_ma__launcher_holstered1283", "right_arm", "left_arm", "n0_000_pwa_base__nails"] {
      TandemVmEqualInt(TandemArms.Kind(name, false), 1, name + ": its own");
    }
    for name in ["a0_003_ma__mantisblade_holstered_left4371", "a0_006_wa__launcher_holstered_right", "t0_000_pwa_base__full", ""] {
      TandemVmEqualInt(TandemArms.Kind(name, false), 0, name + ": left as it is");
    }
    TandemVmEqualInt(TandemArms.Kind("a0_002_wa__monowire_whip_l_cableless", true), 2, "a drawn monowire's hand without its cable");
    TandemVmEqualInt(TandemArms.Kind("a0_002_wa__monowire_whip_l_cableless3142", true), 1, "the holstered one beside it");
  }

  // Our V's drawn arms over a partner's, by the names on a man's body on a
  // man's game (arms-man's parts, 2026-12-27) and on a woman's, who had one set.
  public static func TestTwoSetsOfDrawnArmsAreCounted() -> Void {
    let mantis = ["a0_003_ma__mantisblade_upperarm_left", "a0_003_ma__mantisblade_upperarm_right", "a0_003_ma__mantisblade_right", "a0_003_ma__mantisblade_left", "a0_003_wa__mantisblade_nails_l", "a0_003_wa__mantisblade_nails_r", "a0_003_wa__mantisblade_right_blade", "a0_003_wa__mantisblade_left_blade", "a0_003_wa__mantisblade_right_mechanisms", "a0_003_wa__mantisblade_left_mechanisms"];
    let brand = ["a0_003_ma__mantisblade_upperarm_left", "a0_003_ma__mantisblade_upperarm_right", "a0_003_ma__mantisblade_right", "a0_003_ma__mantisblade_left", "a0_003_wa__mantisblade_right_blade", "a0_003_wa__mantisblade_left_blade", "a0_003_wa__mantisblade_right_mechanisms", "a0_003_wa__mantisblade_left_mechanisms", "a0_003_ma__mantisblade_holstered_left4371", "a0_003_ma__mantisblade_holstered_right4021", "a0_003_ma__mantisblade_nails_l"];
    let gorilla = ["a0_005_ma__strongarms_r", "a0_005_ma__strongarms_l", "a0_005_ma__strongarms_int_r", "a0_005_ma__strongarms_int_l", "a0_005_ma__strongarms_l", "a0_005_ma__strongarms_r", "a0_005_ma__strongarms_cyberware_l", "a0_005_ma__strongarms_cyberware_r"];
    let launcher = ["a0_006_ma__launcher_upperarm", "a0_006_ma__launcher_upperarm_right", "a0_006_ma__launcher_shells1525", "a0_006_ma__launcher_shells2411", "a0_006_ma__launcher_nails_l", "a0_006_ma__launcher_nails_r", "a0_006_ma__launcher_fragment_fire4806"];
    let plain = ["a0_006_ma__launcher_upperarm", "a0_006_ma__launcher_upperarm_right", "a0_006_ma__launcher_shells1525", "a0_006_ma__launcher_nails_l", "a0_006_ma__launcher_nails_r", "a0_006_ma__launcher_fragment_fire4806"];
    TandemVmAssert(!TandemArms.TwoSets(mantis, 1, false), "our V's plain blades alone");
    TandemVmAssert(!TandemArms.TwoSets(brand, 1, false), "a brand's");
    TandemVmAssert(TandemArms.TwoSets(TandemVmTestArms.Both(mantis, brand), 1, false), "ours and theirs");
    TandemVmAssert(!TandemArms.TwoSets(gorilla, 2, false), "gorilla arms");
    TandemVmAssert(TandemArms.TwoSets(TandemVmTestArms.Both(gorilla, gorilla), 2, false), "twice");
    TandemVmAssert(!TandemArms.TwoSets(launcher, 4, false), "a brand's launcher");
    TandemVmAssert(TandemArms.TwoSets(TandemVmTestArms.Both(launcher, plain), 4, false), "and ours");
    // The monowire's hands were two, ours: his brand's are named as holstered
    // ones, and were hidden with his own. Its cables were twice there.
    let wire = ["a0_002_ma__monowire_whip_l", "a0_002_ma__monowire_whip_r", "a0_002_wa__monowire_whip_whip1_l", "a0_002_wa__monowire_whip_whip1_r"];
    let his = ["a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless", "a0_002_wa__monowire_whip_whip1_l", "a0_002_wa__monowire_whip_whip1_r"];
    TandemVmAssert(!TandemArms.TwoSets(wire, 3, false), "a plain wire");
    TandemVmAssert(!TandemArms.TwoSets(his, 3, true), "a brand's, or a woman's");
    TandemVmAssert(TandemArms.TwoSets(TandemVmTestArms.Both(his, wire), 3, false), "ours over his");
    TandemVmAssert(!TandemArms.TwoSets(["a0_003_wa__mantisblade_upperarm_left", "a0_003_wa__mantisblade_right", "a0_003_wa__mantisblade_left", "a0_003_wa__mantisblade_right_blade", "a0_003_wa__mantisblade_left_blade"], 1, false), "a woman's blades");
  }

  // One brand's holstered gorilla arms (Barghest's) are named as drawn ones
  // are: his own stayed on under the drawn pair, and "two sets" was said, as
  // he changed his style (pair-arms-colours, 2026-12-27: its log's names).
  public static func TestHisOwnHolsteredFistsNamedAsDrawn() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let him = new VmMeshedPuppet();
    let puppet = new TandemPuppet();
    puppet.bodyOn = true;
    him.VmWear(["a0_000_pma_base__nails_l", "a0_005_ma__strongarms_r", "a0_005_ma__strongarms_cyberware_r", "a0_005_ma__strongarms_cyberware_l", "a0_005_ma__strongarms_l"], false);
    TandemVmSetInt("drawAnswer", 3);
    TandemVmSetInt("fists", 1);
    TandemArms.VmTestOther(puppet, him, t"Items.StrongArms");
    TandemVmEqualInt(ArraySize(puppet.armsOwn), 4, "his own four, before the drawn ones came");
    TandemVmEqualInt(TandemArms.ItemHands(him, puppet.armsOwn), 0, "none of the item's yet: his own stay");
    him.VmWear(["a0_005_ma__strongarms_int_r", "a0_005_ma__strongarms_r", "a0_005_ma__strongarms_cyberware_r", "a0_005_ma__strongarms_cyberware_l", "a0_005_ma__strongarms_int_l", "a0_005_ma__strongarms_l", "a0_005_ma__strongarms_l", "a0_005_ma__strongarms_r"], false);
    TandemVmEqualInt(TandemArms.ItemHands(him, puppet.armsOwn), 4, "the drawn ones alone");
    TandemVmEqualInt(TandemArms.VmTestOwn(puppet, him), 5, "his own five go (Hide takes these)");
    // Blades drawn straight from the fists: those there now are no part of his look.
    TandemArms.VmTestOther(puppet, him, t"Items.MantisBlades");
    TandemVmEqualInt(ArraySize(puppet.armsOwn), 4, "the drawn fists are not taken for his own");
    TandemVmSetInt("fists", 0);
  }

  // His own holstered monowire has the very names of a brand's drawn one
  // (arms-respawn, 2026-12-27: these are its log's): told apart by which were
  // there first, his own go, the drawn pair alone is seen and counted.
  public static func TestHisOwnHolsteredWireUnderABrands() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let him = new VmMeshedPuppet();
    let puppet = new TandemPuppet();
    puppet.bodyOn = true;
    him.VmWear(["a0_000_pma_base__nails_l", "a0_000_pma_base__nails_r", "a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless", "a0_002_wa__monowire_whip_l_cableless4788", "a0_001__personal_link_default_holstered"], false);
    TandemVmSetInt("drawAnswer", 2);
    TandemVmSetInt("monowire", 1);
    TandemArms.VmTestOther(puppet, him, t"Items.NanoWires");
    TandemVmEqualInt(ArraySize(puppet.armsOwn), 2, "his own two, before the drawn ones came");
    TandemVmEqualInt(TandemArms.ItemHands(him, puppet.armsOwn), 0, "none of the item's yet: his own stay");
    him.VmWear(["a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless", "a0_002_wa__monowire_whip_whip1_l", "a0_002_wa__monowire_whip_whip1_r"], false);
    TandemArms.VmTestOther(puppet, him, t"Items.NanoWires");
    TandemVmEqualInt(ArraySize(puppet.armsOwn), 2, "kept while it is drawn");
    TandemVmEqualInt(TandemArms.ItemHands(him, puppet.armsOwn), 2, "the drawn pair alone");
    TandemVmEqualInt(TandemArms.VmTestOwn(puppet, him), 6, "his own six go (Hide takes these)");
    TandemVmEqualInt(TandemArms.VmTestSets(puppet, him), 0, "one set: nothing said");
    // A second pair that is not his own is still said.
    him.VmWear(["a0_002_wa__monowire_whip_l_cableless", "a0_002_wa__monowire_whip_r_cableless"], false);
    TandemVmEqualInt(TandemArms.VmTestSets(puppet, him), 1, "another pair over the drawn one");
    TandemVmSetInt("monowire", 0);
  }

  private static func Both(a: array<String>, b: array<String>) -> array<String> {
    let all = a;
    for name in b {
      ArrayPush(all, name);
    }
    return all;
  }

  // Its own arms stay until the item's hands were seen twice, and come back
  // at the first look that misses one.
  public static func TestItsOwnArmsStayUntilTheOthersAreSeen() -> Void {
    TandemVmEqualInt(TandemArms.Looks(0, 0, 2), 0, "none on the body yet");
    TandemVmEqualInt(TandemArms.Looks(0, 1, 2), 0, "one of two");
    TandemVmEqualInt(TandemArms.Looks(0, 2, 2), 1, "seen once");
    TandemVmEqualInt(TandemArms.Looks(1, 2, 2), 2, "seen twice: its own go");
    TandemVmEqualInt(TandemArms.Looks(7, 1, 2), 0, "one gone: its own back");
    TandemVmEqualInt(TandemArms.Looks(1, 1, 1), 2, "the launcher's one");
  }

  // What the fallback says of an item whose hands are not seen.
  public static func TestTheItemsPartsAreSaid() -> Void {
    let body = new VmMeshedPuppet();
    let none: array<wref<IComponent>>;
    body.VmWear(["a0_000_pwa_base__nails_l", "t0_000_pwa_base__full"], false);
    TandemVmEqualStr(TandemArms.ItemParts(body, none), "none of its parts on the body", "its own arms alone");
    body.VmWear(["a0_006_wa__launcher_shells8722"], false);
    TandemVmEqualStr(TandemArms.ItemParts(body, none), "its parts: a0_006_wa__launcher_shells8722", "the launcher's hand");
  }

  // Whatever its item category: the launcher's is Cyberware, not Weapon, and
  // the game's GetActiveMeleeWare does not know it (its arm never sent,
  // pair-arms 2026-12-24).
  public static func TestTheLauncherIsWornToo() -> Void {
    let data = new EquipmentSystemPlayerData();
    for record in [t"Items.ProjectileLauncher", t"Items.MantisBlades"] {
      data.VmWearArms(ItemID.FromTDBID(record));
      TandemVmEqualStr(TDBID.ToStringDEBUG(ItemID.GetTDBID(TandemArms.Worn(data))), TDBID.ToStringDEBUG(record), "the arms worn");
    }
    data.VmWearArms(ItemID.None());
    TandemVmAssert(!ItemID.IsValid(TandemArms.Worn(data)), "none worn");
  }

  // Its blades' look is its damage's.
  public static func TestWhatTheArmsStrikeWith() -> Void {
    TandemVmEqualStr(TandemArms.ElementOf(t"DamageTypes.Thermal"), "thermal", "hot blades");
    TandemVmEqualStr(TandemArms.ElementOf(t"DamageTypes.Chemical"), "chemical", "toxic");
    TandemVmEqualStr(TandemArms.ElementOf(t"DamageTypes.Electric"), "electric", "electric");
    TandemVmEqualStr(TandemArms.ElementOf(t"DamageTypes.Physical"), "base", "plain");
    TandemVmEqualStr(TandemArms.ElementOf(TDBID.None()), "base", "none said");
  }

  // Installed under `record`, its holstered item showing `appearance`
  // (n"None": a record with no holstered item).
  private static func Install(record: TweakDBID, appearance: CName) -> Void {
    let arms = new VmArmsRecord();
    if NotEquals(appearance, n"None") {
      let holstered = new VmHolsteredRecord();
      holstered.vmAppearance = appearance;
      arms.vmHolstered = holstered;
    }
    TandemVmSet("record:" + TDBID.ToStringDEBUG(record), arms);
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

  // A long-sleeved jacket put on: the clothes change first, the game swaps
  // the style once the jacket is on, after our look went. Our look goes again
  // then, once.
  public static func TestAStyleThatChangesAfterTheClothesIsSent() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let styles = new CyberwareCustomizationSystem();
    TandemVmSet("system:CyberwareCustomizationSystem", styles);
    TandemVmSet("system:EquipmentSystem", new EquipmentSystem());
    TandemVmSet("GetCharacterCustomizationSystem", new VmCustomization());
    TandemVmSetInt("looks sent", 0);
    let system = new VmTandemSystem();
    styles.VmStyle(true, n"mantis", 2u);
    TandemVmTestArms.LookAt(system, 10.0);
    TandemVmEqualInt(TandemVmGetInt("looks sent"), 1, "our look");
    TandemVmTestArms.LookAt(system, 12.5);
    TandemVmEqualInt(TandemVmGetInt("looks sent"), 1, "nothing changed");
    styles.VmStyle(true, n"mantis", 14u);
    TandemVmTestArms.LookAt(system, 13.0);
    TandemVmEqualInt(TandemVmGetInt("looks sent"), 1, "looked at every two seconds");
    TandemVmTestArms.LookAt(system, 15.0);
    TandemVmTestArms.LookAt(system, 17.5);
    TandemVmEqualInt(TandemVmGetInt("looks sent"), 2, "the style for long sleeves, once");
    styles.VmStyle(false, n"mantis", 0u);
    TandemVmTestArms.LookAt(system, 20.0);
    TandemVmEqualInt(TandemVmGetInt("looks sent"), 3, "the style taken off");
  }

  private static func LookAt(system: ref<TandemSystem>, now: Float) -> Void {
    TandemVmSetTime(now);
    system.VmSendAppearance();
  }
}

// The equipment system, what it is asked kept: its requests in a word each.
public class VmArmsEquipment extends EquipmentSystem {
  public let vmData: ref<EquipmentSystemPlayerData>;
  public let vmAsked: String;

  public final func QueueRequest(request: ref<ScriptableSystemRequest>) -> Void {
    let equip = request as EquipRequest;
    let unequip = request as UnequipRequest;
    let button = request as HotkeyAssignmentRequest;
    if IsDefined(equip) {
      this.vmAsked += s"equip \(TDBID.ToStringDEBUG(ItemID.GetTDBID(equip.itemID))); ";
    } else if IsDefined(unequip) {
      this.vmAsked += s"take off \(EnumValueToString("gamedataEquipmentArea", Cast<Int64>(EnumInt(unequip.areaType)))) slot \(unequip.slotIndex); ";
    } else if IsDefined(button) {
      this.vmAsked += s"button \(TDBID.ToStringDEBUG(ItemID.GetTDBID(button.ItemID()))); ";
    } else {
      this.vmAsked += "put away; ";
    }
  }
}

@addMethod(EquipmentSystemPlayerData)
public func VmButton(item: ItemID) -> Void {
  let key = Hotkey.Construct(EHotkey.RB, item);
  while ArraySize(this.m_hotkeys) <= EnumInt(EHotkey.RB) {
    ArrayPush(this.m_hotkeys, new Hotkey());
  }
  this.m_hotkeys[EnumInt(EHotkey.RB)] = key;
}

// What the tests put on our V's arms comes off with the test reset: the next
// scenario played with the last one's mantis blades (2026-12-26).
public class TandemVmTestArmsReset {
  private static func Worn(before: ItemID) -> ref<VmArmsEquipment> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let equipment = new VmArmsEquipment();
    equipment.vmData = new EquipmentSystemPlayerData();
    equipment.vmData.VmWearArms(before);
    equipment.vmData.VmButton(ItemID.FromTDBID(t"Items.GrenadeFragRegular"));
    TandemVmSet("system:EquipmentSystem", equipment);
    return equipment;
  }

  private static func V() -> ref<PlayerPuppet> {
    return GetPlayer(GetGameInstance());
  }

  // None before: the area is emptied, after what is drawn is put away; once.
  public static func TestNoneBefore() -> Void {
    let equipment = TandemVmTestArmsReset.Worn(ItemID.None());
    TandemBladeTest.NoteArms(TandemVmTestArmsReset.V(), equipment.vmData);
    equipment.vmData.VmWearArms(ItemID.FromTDBID(t"Items.MantisBlades"));
    TandemBladeTest.NoteArms(TandemVmTestArmsReset.V(), equipment.vmData);
    TandemBladeTest.ArmsBack(TandemVmTestArmsReset.V(), equipment, equipment.vmData);
    TandemVmEqualStr(equipment.vmAsked, "put away; put away; take off ArmsCW slot 0; ", "the tests' arms off");
    equipment.vmAsked = "";
    TandemBladeTest.ArmsBack(TandemVmTestArmsReset.V(), equipment, equipment.vmData);
    TandemVmEqualStr(equipment.vmAsked, "", "once");
  }

  // The save's own come back, whatever the tests put on after the first.
  public static func TestTheSavesOwn() -> Void {
    let equipment = TandemVmTestArmsReset.Worn(ItemID.FromTDBID(t"Items.StrongArms"));
    TandemBladeTest.NoteArms(TandemVmTestArmsReset.V(), equipment.vmData);
    equipment.vmData.VmWearArms(ItemID.FromTDBID(t"Items.MantisBlades"));
    TandemBladeTest.NoteArms(TandemVmTestArmsReset.V(), equipment.vmData);
    equipment.vmData.VmWearArms(ItemID.FromTDBID(t"Items.ProjectileLauncher"));
    equipment.vmData.VmButton(ItemID.FromTDBID(t"Items.ProjectileLauncher"));
    TandemBladeTest.ArmsBack(TandemVmTestArmsReset.V(), equipment, equipment.vmData);
    TandemVmEqualStr(equipment.vmAsked, "put away; put away; equip Items.StrongArms; button Items.GrenadeFragRegular; ", "its own arms back, its grenade on the button");
  }

  // No test touched them: the reset leaves V's arms alone.
  public static func TestAnUntouchedV() -> Void {
    let equipment = TandemVmTestArmsReset.Worn(ItemID.FromTDBID(t"Items.StrongArms"));
    TandemBladeTest.ArmsBack(TandemVmTestArmsReset.V(), equipment, equipment.vmData);
    TandemVmEqualStr(equipment.vmAsked, "", "nothing asked");
  }
}

// The mirror's system, no look in it (SubmitAppearance is stubbed).
public class VmCustomization extends gameuiICharacterCustomizationSystem {
  public func GetState() -> ref<gameuiICharacterCustomizationState> {
    return null;
  }

  public func IsNudityAllowed() -> Bool {
    return true;
  }
}

// The game's own record of the style worn.
@addMethod(CyberwareCustomizationSystem)
public func VmStyle(enabled: Bool, name: CName, index: Uint32) -> Void {
  this.savedData.enabled = enabled;
  this.savedData.switcherName = name;
  this.savedData.switcherIndex = index;
}

@addMethod(TandemSystem)
public func VmSendAppearance() -> Void {
  this.SendAppearance();
}
