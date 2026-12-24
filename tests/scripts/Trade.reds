// scripts/tandem/Trade.reds outside the game: what the game says of an
// item, passed to core's trade rule in its order (TandemTradeTable.WhyNot),
// and why a trade closed (WhyClosed), against core's answers
// (TandemTradeRules, core/src/trade_rules.cpp).

public abstract class VmStubsTrade {
  // As core/src/trade_rules.cpp WhyNot; what it was asked is kept ("whyNot").
  public static func TandemTradeRules_WhyNot(valid: Bool, preview: Bool, money: Bool, questTag: Bool, unequipBlocked: Bool, important: Bool, iconic: Bool, iconicTag: Bool, type: String, hiddenTag: Bool, sellable: Bool, equipped: Bool, broken: Bool, permanentFood: Bool) -> String {
    TandemVmSetStr("whyNot", s"\(valid) \(preview) \(money) \(questTag) \(unequipBlocked) \(important) \(iconic) \(iconicTag) \(type) \(hiddenTag) \(sellable) \(equipped) \(broken) \(permanentFood)");
    if !valid || preview {
      return "Trade-Not-Item";
    }
    if money {
      return "Trade-Not-Eddies";
    }
    if questTag || unequipBlocked {
      return "Trade-Not-Quest";
    }
    if important || iconic || iconicTag {
      return "Trade-Not-Iconic";
    }
    let plain = Equals(type, "Gen_CraftingMaterial") || Equals(type, "Con_Ammo");
    if !plain && hiddenTag {
      return "Trade-Not-Hidden";
    }
    if !plain && !sellable {
      return "Trade-Not-Unsellable";
    }
    if equipped {
      return "Trade-Not-Equipped";
    }
    if broken || permanentFood {
      return "Trade-Not-Single";
    }
    if Equals(type, "Con_Skillbook") || Equals(type, "Gen_Readable") || Equals(type, "Gen_MoneyShard") || Equals(type, "Gen_Keycard") {
      return "Trade-Not-UsedUp";
    }
    if Equals(type, "Gad_Grenade") || Equals(type, "Con_Inhaler") || Equals(type, "Con_Injector") {
      return "Trade-Not-Charges";
    }
    return "";
  }

  // proto::TradeReason: 1 declined, 3 lapsed, 4 away, 5 combat, 6 down,
  // 7 gone, 8 busy, 12 off.
  public static func TandemTradeRules_WhyClosed(reason: Int32) -> String {
    switch reason {
      case 1:
        return "Trade-Declined";
      case 3:
        return "Trade-NoAnswer";
      case 4:
        return "Trade-TooFar";
      case 5:
        return "Trade-Combat";
      case 6:
        return "Trade-Down";
      case 7:
        return "Trade-Left";
      case 8:
        return "Trade-Busy";
      case 12:
        return "Trade-Refuses";
      default:
        return "Trade-Cancelled";
    }
  }

  // Preview items (a screen's stand-ins, a puppet's clothes) are those of a
  // seed from 9000 on here (Weapons.reds VmHands makes them).
  public static func ItemID_HasFlag(itemID: ItemID, flag: gameEItemIDFlag) -> Bool {
    return Equals(flag, gameEItemIDFlag.Preview) && ItemID.GetRngSeed(itemID) >= 9000u;
  }

  // The vendors' customer filter tags (RTDB.Vendor.customerFilterTags):
  // what no vendor buys ("unsellable" items carry one).
  public static func TweakDBInterface_GetCNameArray(path: TweakDBID) -> array<CName> {
    return [n"Cyberware", n"Unsellable"];
  }

  public static func RPGManager_IsItemBroken(itemData: ref<gameItemData>) -> Bool {
    return TandemVmGetInt("broken") != 0;
  }
}

// An item as the game would hold it: its id, type, tags and stats.
public class VmItemData extends gameItemData {
  public let vmId: ItemID;
  public let vmType: gamedataItemType;
  public let vmTags: array<CName>;
  public let vmIconic: Float;

  public func GetID() -> ItemID {
    return this.vmId;
  }

  public func GetItemType() -> gamedataItemType {
    return this.vmType;
  }

  public func HasTag(tag: CName) -> Bool {
    return ArrayContains(this.vmTags, tag);
  }

  public func HasAnyOfTags(tags: array<CName>) -> Bool {
    for tag in tags {
      if ArrayContains(this.vmTags, tag) {
        return true;
      }
    }
    return false;
  }

  public func GetStatValueByType(type: gamedataStatType) -> Float {
    return Equals(type, gamedataStatType.IsItemIconic) ? this.vmIconic : 0.0;
  }

  public func HasStatData(type: gamedataStatType) -> Bool {
    return false;
  }
}

// The item's record and its type (TandemLoot.Important reads them).
public class VmItemType extends ItemType_Record {
  public let vmType: gamedataItemType;

  public func Type() -> gamedataItemType {
    return this.vmType;
  }
}

public class VmItemRecord extends Item_Record {
  public let vmType: ref<VmItemType>;

  public func ItemType() -> wref<ItemType_Record> {
    return this.vmType;
  }
}

// What our V wears: the ids it says are equipped.
public class VmEquipment extends EquipmentSystem {
  public let vmEquipped: array<ItemID>;

  public func IsEquipped(owner: ref<GameObject>, item: ItemID) -> Bool {
    return ArrayContains(this.vmEquipped, item);
  }
}

public class TandemVmTestTrade {
  private static func Item(record: TweakDBID, type: gamedataItemType, tags: array<CName>) -> ref<VmItemData> {
    let data = new VmItemData();
    data.vmId = ItemID.FromTDBID(record);
    data.vmType = type;
    data.vmTags = tags;
    let typed = new VmItemType();
    typed.vmType = type;
    let item = new VmItemRecord();
    item.vmType = typed;
    TandemVmSet("record:" + TDBID.ToStringDEBUG(record), item);
    return data;
  }

  // Each read in its place: a jacket, then the same jacket worn, a quest
  // item, an iconic weapon, a broken one, a grenade.
  public static func TestWhyNot() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let equipment = new VmEquipment();
    TandemVmSet("system:EquipmentSystem", equipment);
    let none: array<CName>;
    let jacket = TandemVmTestTrade.Item(t"Items.Jacket_01_basic_01", gamedataItemType.Clo_OuterChest, none);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, jacket), "", "a jacket in the backpack");
    TandemVmEqualStr(TandemVmGetStr("whyNot"), "true false false false false false false false Clo_OuterChest false true false false false", "what the rule is asked, in its order");
    ArrayPush(equipment.vmEquipped, jacket.vmId);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, jacket), "Trade-Not-Equipped", "worn");
    let quest = TandemVmTestTrade.Item(t"Items.Quest_01", gamedataItemType.Gen_Misc, [n"Quest"]);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, quest), "Trade-Not-Quest", "a quest item");
    TandemVmEqualStr(TandemVmGetStr("whyNot"), "true false false true false true false false Gen_Misc false true false false false", "the Quest tag: a quest item and important");
    let iconic = TandemVmTestTrade.Item(t"Items.Iconic_01", gamedataItemType.Wea_Handgun, [n"IconicWeapon"]);
    iconic.vmIconic = 1.0;
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, iconic), "Trade-Not-Iconic", "an iconic weapon");
    TandemVmEqualStr(TandemVmGetStr("whyNot"), "true false false false false true true true Wea_Handgun false true false false false", "important, iconic, its tag");
    let broken = TandemVmTestTrade.Item(t"Items.Broken_01", gamedataItemType.Wea_Rifle, none);
    TandemVmSetInt("broken", 1);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, broken), "Trade-Not-Single", "broken");
    TandemVmSetInt("broken", 0);
    let grenade = TandemVmTestTrade.Item(t"Items.GrenadeFragRegular", gamedataItemType.Gad_Grenade, none);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, grenade), "Trade-Not-Charges", "counted in charges");
    let hidden = TandemVmTestTrade.Item(t"Items.Recipe_01", gamedataItemType.Gen_Misc, [n"Recipe"]);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, hidden), "Trade-Not-Hidden", "a recipe: not an item to trade");
    let junk = TandemVmTestTrade.Item(t"Items.Junk_01", gamedataItemType.Gen_Junk, [n"Unsellable"]);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, junk), "Trade-Not-Unsellable", "no vendor buys it");
    let parts = TandemVmTestTrade.Item(t"Items.CommonMaterial1", gamedataItemType.Gen_CraftingMaterial, [n"Unsellable", n"HideInBackpackUI"]);
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, parts), "", "crafting components: a plain stack, whatever the vendors say");
    TandemVmEqualStr(TandemTradeTable.WhyNot(player, null), "Trade-Not-Inventory", "no item data");
  }

  public static func TestWhyClosed() -> Void {
    TandemVmEqualStr(TandemTradeTable.WhyClosed(1), "Trade-Declined", "declined");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(7), "Trade-Left", "gone");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(12), "Trade-Refuses", "off");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(10), "Trade-Cancelled", "idle");
  }

  // The storage screen at our own stash or a car's trunk while our V's
  // record is in force (progress::Home::StorageLocked, its doctest in
  // tests/vrecord_test.cpp): the move never reaches the transaction system
  // (none in the VM: a call would fail the test), the gun stays on our V,
  // and the refusal is logged (the notice beside it: Text.reds' key).
  public static func TestStorageLocked() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let trunk = VmScene.Car(602ul, t"Vehicle.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let gun = ItemID.FromTDBID(t"Items.VmGun");
    items.GiveItem(player, gun, 1);
    TandemVmSetInt("storageLocked", 1);
    let screen = new VendorDataManager();
    screen.TransferItem(player, trunk, items.GetItemData(player, gun), 1);
    TandemVmAssert(items.HasItem(player, gun), "the gun still on our V");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "a storage move refused"), "the refusal logged");
    TandemVmSetInt("storageLocked", 0);
  }
}
