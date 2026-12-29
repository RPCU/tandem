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

  // The sides of a trade as the test wrote them (TandemVmTestTradeBag.Say).
  public static func TandemTrade_TradeItemCount(side: Int32) -> Int32 {
    return TandemVmGetInt(s"trade\(side)");
  }

  public static func TandemTrade_TradeMoney(side: Int32) -> Int32 {
    return 0;
  }

  public static func TandemTrade_TradeItemAt(side: Int32, index: Int32) -> TandemTradeItem {
    let line = TandemVmTestTradeBag.Line(side, index);
    let item: TandemTradeItem;
    item.record = line.record;
    item.seed = line.seed;
    item.quantity = line.count;
    item.stats = line.tier > 0.0 ? 1 : 0;
    item.parts = TDBID.IsValid(line.part) ? 1 : 0;
    return item;
  }

  public static func TandemTrade_TradeStatAt(side: Int32, index: Int32, stat: Int32) -> TandemTradeStat {
    let line = TandemVmTestTradeBag.Line(side, index);
    let said: TandemTradeStat;
    let odd = TandemVmGetInt("oddStat");
    said.stat = odd > 0 ? odd : EnumInt(gamedataStatType.Quality);
    said.value = line.tier;
    return said;
  }

  public static func TandemTrade_TradePartAt(side: Int32, index: Int32, part: Int32) -> TandemTradePart {
    let line = TandemVmTestTradeBag.Line(side, index);
    let said: TandemTradePart;
    said.slot = t"AttachmentSlots.Scope";
    said.record = line.part;
    said.seed = 5u;
    return said;
  }

  // A part of an item (its id: VRecord.reds, the old scope).
  public static func InnerItemData_GetSlotID(itemData: InnerItemData) -> TweakDBID {
    return t"AttachmentSlots.Scope";
  }

  public static func InnerItemData_GetStaticData(itemData: InnerItemData) -> wref<Item_Record> {
    let record = TandemVmGet("part") as VmItemRecord;
    if !IsDefined(record) {
      record = new VmItemRecord();
      TandemVmSet("part", record);
    }
    return record;
  }

  public static func TandemTrade_TradeSettled() -> Bool {
    return true;
  }

  public static func TandemTrade_TradeHolding() -> Bool {
    return false;
  }

  public static func TandemTrade_TradeApplied() -> Void {}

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

  public func DisplayName() -> CName {
    return n"VmImplant";
  }

  public func ItemCategory() -> wref<ItemCategory_Record> {
    let none: wref<ItemCategory_Record>;
    return none;
  }

  public func TagsContains(item: CName) -> Bool {
    return false;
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

  // Their game put a quest item, a keycard or something that cannot leave a V
  // on the table (it alone judged it): shown, and never agreed to.
  public static func TestAQuestItemOfTheirsIsNotAgreedTo() -> Void {
    VmScene.Reset();
    let none: array<CName>;
    let jacket = TandemVmTestTrade.Item(t"Items.Jacket_01_basic_01", gamedataItemType.Clo_OuterChest, none);
    let quest = TandemVmTestTrade.Item(t"Items.Quest_01", gamedataItemType.Gen_Misc, [n"Quest"]);
    let card = TandemVmTestTrade.Item(t"Items.Keycard_01", gamedataItemType.Gen_Keycard, none);
    let table = new TandemTradeTable();
    TandemVmAssert(!table.VmTestTheirs(jacket), "a jacket: agreed to");
    TandemVmAssert(table.VmTestTheirs(quest), "a quest item: not");
    TandemVmEqualStr(TandemVmGetStr("notice"), "Trade-NotForTrade: Not for trade: a quest item", "said");
    table = new TandemTradeTable();
    TandemVmAssert(table.VmTestTheirs(card), "a keycard: not");
  }

  public static func TestWhyClosed() -> Void {
    TandemVmEqualStr(TandemTradeTable.WhyClosed(1), "Trade-Declined", "declined");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(7), "Trade-Left", "gone");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(12), "Trade-Refuses", "off");
    TandemVmEqualStr(TandemTradeTable.WhyClosed(10), "Trade-Cancelled", "idle");
  }

  // The storage screen at our own stash or a car's trunk while our V's
  // record is in force and cannot answer for the item (no record here;
  // what it can: tests/scripts/Stored.reds): the move never reaches the transaction system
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

  // The trade ended and its screen is still up, or comes up only then (a fight
  // as they accept: closed before the game drew it): it is no storage on the
  // partner's body. Nothing moves there, its body's own things are not listed,
  // and the screen is closed.
  public static func TestScreenAfterTheTrade() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let body = VmScene.Car(603ul, t"Vehicle.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    let table = new TandemTradeTable();
    table.VmTestOver(system, body.GetEntityID());
    system.m_trade = table;
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let gun = ItemID.FromTDBID(t"Items.VmGun");
    items.GiveItem(player, gun, 1);
    let screen = new VendorDataManager();
    screen.m_VendorObject = body;
    screen.TransferItem(player, body, items.GetItemData(player, gun), 1);
    TandemVmAssert(items.HasItem(player, gun), "the gun still on our V");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "the trade is over: nothing moves"), "the refusal logged");
    TandemVmEqualInt(ArraySize(screen.GetStorageItems()), 0, "nothing of the partner's body listed");
    let late = new VmLateScreen();
    table.Late(late);
    table.CloseLate();
    TandemVmEqualInt(late.vmClosed, 1, "the late screen closed");
    table.CloseLate();
    TandemVmEqualInt(late.vmClosed, 1, "once");
  }
}

@addMethod(TandemTradeTable)
public func VmTestOver(system: ref<TandemSystem>, on: EntityID) -> Void {
  this.m_system = system;
  this.m_tableOn = on;
}

public class VmLateScreen extends FullscreenVendorGameController {
  public let vmClosed: Int32;

  public func TandemTradeClose() -> Void {
    this.vmClosed += 1;
  }
}

// One line of a trade's side, or one item V holds.
public class VmTradeLine {
  public let record: TweakDBID;
  public let seed: Uint32;
  public let count: Int32;
  public let tier: Float;
  public let part: TweakDBID;
}

// An item in V's inventory with a tier, and a part or none.
public class VmTradeGear extends gameItemData {
  public let vmTier: Float;
  public let vmPart: TweakDBID;

  public func HasStatData(type: gamedataStatType) -> Bool {
    return Equals(type, gamedataStatType.Quality);
  }

  public func GetStatValueByType(type: gamedataStatType) -> Float {
    return Equals(type, gamedataStatType.Quality) ? this.vmTier : 0.0;
  }

  public func GetUsedSlotsOnItem(out usedSlots: array<TweakDBID>) -> Void {
    if TDBID.IsValid(this.vmPart) {
      ArrayPush(usedSlots, t"AttachmentSlots.Scope");
    }
  }

  public func HasPartInSlot(slotID: TweakDBID) -> Bool {
    return TDBID.IsValid(this.vmPart);
  }

  public func GetItemParts(out parts: array<InnerItemData>) -> Bool {
    let none: InnerItemData;
    if TDBID.IsValid(this.vmPart) {
      ArrayPush(parts, none);
    }
    return true;
  }
}

@addMethod(TandemTradeTable)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_saveAskedAt = -1.0;
}

@addMethod(TandemTradeTable)
public func VmTestApply() -> Void {
  this.Apply(2u);
}

@addMethod(TandemTradeTable)
public func VmTestCovers(side: Int32) -> Bool {
  return this.Covers(side);
}

@addMethod(TandemTradeTable)
public func VmTestUnchanged(side: Int32) -> Bool {
  return this.Unchanged(side);
}

@addMethod(TandemTradeTable)
public func VmTestHoldAgain() -> Void {
  this.HoldAgain("Rook");
}

@addMethod(TandemTradeTable)
public func VmTestReceive(side: Int32) -> Int32 {
  return this.Receive(side);
}

public abstract class TandemVmTestTradeBag {
  public static func IsUnique(record: TweakDBID) -> Bool {
    return record == t"Items.VmPistol" || record == t"Items.VmJacket" || record == t"Items.VmSight";
  }

  public static func Line(side: Int32, index: Int32) -> ref<VmTradeLine> {
    return TandemVmGet(s"trade\(side) \(index)") as VmTradeLine;
  }

  public static func Say(side: Int32, record: TweakDBID, seed: Uint32, count: Int32, tier: Float, part: TweakDBID) -> Void {
    let line = new VmTradeLine();
    line.record = record;
    line.seed = seed;
    line.count = count;
    line.tier = tier;
    line.part = part;
    let index = TandemVmGetInt(s"trade\(side)");
    TandemVmSet(s"trade\(side) \(index)", line);
    TandemVmSetInt(s"trade\(side)", index + 1);
  }

  // An item into V's inventory, its id the game's own way.
  public static func Hold(player: ref<GameObject>, record: TweakDBID, seed: Uint32, tier: Float, part: TweakDBID) -> ItemID {
    let id = ItemID.CreateFromSeedWithOffset(record, seed, 0);
    let gear = new VmTradeGear();
    gear.vmTier = tier;
    gear.vmPart = part;
    TandemVmSetNative(gear, "id", ToVariant(id));
    TandemVmSetNative(gear, "quantity", ToVariant(1));
    let items: array<wref<gameItemData>>;
    let all: array<ref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, items);
    for item in items {
      ArrayPush(all, item);
    }
    ArrayPush(all, gear);
    TandemVmSetNative(player, "inventory", ToVariant(all));
    return id;
  }

  // How many of one record and seed V holds.
  public static func Count(player: ref<GameObject>, record: TweakDBID, seed: Uint32) -> Int32 {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, items);
    let count = 0;
    for item in items {
      let id = item.GetID();
      if ItemID.GetTDBID(id) == record && ItemID.GetRngSeed(id) == seed {
        count += item.GetQuantity();
      }
    }
    return count;
  }
}

// A trade settled at our return, and what a commit brings in, with unique
// items: their ids carry a running number, so none made again from record
// and seed is the one V holds (docs/research/engine/loot.md §13.482).
public class TandemVmTestTradeUnique {
  private static func Table() -> ref<TandemTradeTable> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSet("system:EquipmentSystem", new VmEquipment());
    TandemVmSetInt("host", 1);
    let table = new TandemTradeTable();
    table.VmTestStart();
    return table;
  }

  // Our game died with our side agreed: back, our V holds it all, and the
  // commit takes it out. A weapon, a garment, and a stack beside them.
  public static func TestASideOfWeaponAndGarmentIsFoundAndGiven() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 3.0, TDBID.None());
    TandemVmTestTradeBag.Hold(player, t"Items.VmJacket", 72u, 2.0, TDBID.None());
    items.GiveItem(player, ItemID.FromTDBID(t"Items.VmJunk"), 5);
    for side in [6, 7] {
      TandemVmTestTradeBag.Say(side, t"Items.VmPistol", 71u, 1, 3.0, TDBID.None());
      TandemVmTestTradeBag.Say(side, t"Items.VmJacket", 72u, 1, 2.0, TDBID.None());
      TandemVmTestTradeBag.Say(side, t"Items.VmJunk", 0u, 2, 0.0, TDBID.None());
    }
    TandemVmAssert(table.VmTestCovers(7), "our V holds its side");
    table.VmTestApply();
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 71u), 0, "the pistol given");
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmJacket", 72u), 0, "the jacket given");
    TandemVmEqualInt(items.GetItemQuantity(player, ItemID.FromTDBID(t"Items.VmJunk")), 3, "two of the five");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "given now (0 short)"), "nothing short");
    TandemVmAssert(!table.VmTestCovers(7), "and no more once given");
  }

  // Cut off, our side given back to us, and its other party back: all of it is
  // taken out again; a pistol upgraded or fitted since is not what we agreed to.
  public static func TestASideHeldAgain() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 3.0, TDBID.None());
    items.GiveItem(player, ItemID.FromTDBID(t"Items.VmJunk"), 5);
    TandemVmTestTradeBag.Say(4, t"Items.VmPistol", 71u, 1, 3.0, TDBID.None());
    TandemVmTestTradeBag.Say(4, t"Items.VmJunk", 0u, 2, 0.0, TDBID.None());
    TandemVmTestTradeBag.Say(7, t"Items.VmPistol", 71u, 1, 2.0, TDBID.None());
    TandemVmAssert(table.VmTestUnchanged(4), "as it was");
    TandemVmAssert(!table.VmTestUnchanged(7), "upgraded since: not it");
    table.VmTestHoldAgain();
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 71u), 0, "the pistol held");
    TandemVmEqualInt(items.GetItemQuantity(player, ItemID.FromTDBID(t"Items.VmJunk")), 3, "two of the five");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "that was cut off goes on: 2 stacks and 0 eddies of ours held for it again"), "said");
  }

  // The pistol sold since: our V does not hold its side, and a commit takes
  // nothing for it (another pistol stays) and says so.
  public static func TestNoneLeftIsShort() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 99u, 3.0, TDBID.None());
    TandemVmTestTradeBag.Say(6, t"Items.VmPistol", 71u, 1, 3.0, TDBID.None());
    TandemVmAssert(!table.VmTestCovers(6), "not our side whole");
    table.VmTestApply();
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 99u), 1, "the other pistol stays");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "given now (1 short)"), "one short, said");
  }

  // Two pistols of one record and seed: the one as the table says, whatever
  // their order.
  public static func TestOfTwoAlikeTheTablesOne() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let plain = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 1.0, TDBID.None());
    let better = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 4.0, TDBID.None());
    TandemVmTestTradeBag.Say(6, t"Items.VmPistol", 71u, 1, 4.0, TDBID.None());
    table.VmTestApply();
    TandemVmAssert(items.HasItem(player, plain) && !items.HasItem(player, better), "the upgraded one, second in the bag");
  }

  // As one of them has the scope the table's had, and the other none.
  public static func TestOfTwoAlikeTheOneWithItsParts() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let bare = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 4.0, TDBID.None());
    let scoped = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 4.0, t"Items.VmOldScope");
    TandemVmTestTradeBag.Say(6, t"Items.VmPistol", 71u, 1, 4.0, t"Items.VmOldScope");
    table.VmTestApply();
    TandemVmAssert(items.HasItem(player, bare) && !items.HasItem(player, scoped), "the one with the scope");
  }

  // As like each other: the one our V does not wear.
  public static func TestOfTwoTheSameTheOneNotWorn() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    let worn = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 4.0, TDBID.None());
    let spare = TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 4.0, TDBID.None());
    let equipment = new VmEquipment();
    ArrayPush(equipment.vmEquipped, worn);
    TandemVmSet("system:EquipmentSystem", equipment);
    TandemVmTestTradeBag.Say(6, t"Items.VmPistol", 71u, 1, 4.0, TDBID.None());
    table.VmTestApply();
    TandemVmAssert(items.HasItem(player, worn) && !items.HasItem(player, spare), "the one not worn");
  }

  // What theirs says of its item is set for good and saved with our V: only
  // the stats a trade carries, no value past any the game gives.
  public static func TestAStatNoTradeCarriesIsNeverSet() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let quality = EnumInt(gamedataStatType.Quality);
    let blocked = EnumInt(gamedataStatType.ScalingBlocked);
    TandemVmTestTradeBag.Say(3, t"Items.VmPistol", 71u, 1, 4.0, TDBID.None());
    TandemVmSetStr("saved", "");
    table.VmTestReceive(3);
    TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(quality) +4"), "its tier: " + TandemVmGetStr("saved"));
    TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(blocked) +1"), "not scaled to our V");
    for odd in [60000, EnumInt(gamedataStatType.Health)] {
      let other = TandemVmTestTradeUnique.Table();
      TandemVmTestTradeBag.Say(3, t"Items.VmPistol", 71u, 1, 4.0, TDBID.None());
      TandemVmSetInt("oddStat", odd);
      TandemVmSetStr("saved", "");
      other.VmTestReceive(3);
      TandemVmAssert(!StrContains(TandemVmGetStr("saved"), s"\(odd) +"), s"stat \(odd) set: " + TandemVmGetStr("saved"));
      TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(blocked) +1"), "the item comes all the same");
    }
    let last = TandemVmTestTradeUnique.Table();
    TandemVmTestTradeBag.Say(3, t"Items.VmPistol", 71u, 1, 5000000.0, TDBID.None());
    TandemVmSetInt("oddStat", 0);
    TandemVmSetStr("saved", "");
    last.VmTestReceive(3);
    TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(quality) +10000"), "held to a bound: " + TandemVmGetStr("saved"));
  }

  // A pistol of a seed our V holds already (co-op gave both a copy) comes in
  // under the next free one: two items to our V's record. Our own coming back
  // keeps its seed.
  public static func TestASecondOfOneSeedIsAnItemOfItsOwn() -> Void {
    let table = TandemVmTestTradeUnique.Table();
    let player = GetPlayer(GetGameInstance());
    TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 71u, 1.0, TDBID.None());
    TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", 72u, 1.0, TDBID.None());
    TandemVmTestTradeBag.Say(3, t"Items.VmPistol", 71u, 1, 0.0, TDBID.None());
    TandemVmTestTradeBag.Say(5, t"Items.VmPistol", 71u, 1, 0.0, TDBID.None());
    table.VmTestReceive(3);
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 71u), 1, "ours as it was");
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 72u), 1, "the other too");
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 73u), 1, "theirs, under a seed of its own");
    table.VmTestReceive(5);
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmPistol", 71u), 2, "what we held comes back as it was");
  }
}

// The game's autosave system: each request "taken" and counted, a word of the
// game's coming only when a test says it (OnSaved).
public class VmAutoSaves extends gameAutoSaveSystem {
  public let vmPlain: Int32;
  public let vmForced: Int32;
  public let vmRefusesForced: Bool;

  public final func RequestCheckpoint() -> Bool {
    this.vmPlain += 1;
    return true;
  }

  public final func RequestForcedCheckpoint() -> Bool {
    if this.vmRefusesForced {
      return false;
    }
    this.vmForced += 1;
    return true;
  }
}

public abstract class VmStubsTradeSave {
  public static func TandemTrade_TradeAgreeing() -> Bool {
    return false;
  }

  // As core/src/trade.cpp (0 nothing owed, 1 ask, 2 locked, 3 too soon).
  public static func TandemTradeRules_AsksForSave(owed: Bool, locked: Bool, since: Float, failed: Bool) -> Int32 {
    return !owed ? 0 : locked ? 2 : since >= 0.0 && since < (failed ? 300.0 : 60.0) ? 3 : 1;
  }
}

@addMethod(TandemTradeTable)
public func VmOweSave(system: ref<TandemSystem>, now: Float) -> Void {
  this.m_system = system;
  this.m_now = now;
  this.OweSave();
}

@addMethod(TandemTradeTable)
public func VmSaved(success: Bool) -> Void {
  let none: array<gameSaveLock>;
  this.OnSaved(success, none);
}

@addMethod(TandemTradeTable)
public func VmOwes() -> Bool {
  return this.m_saveOwed;
}

// The host's autosave after a trade: the game's "true" is a request taken, no
// save (2026-12-24: none came of one in 20 s).
public class TandemVmTestTradeSave {
  // A trade of ours just applied while we host, at 100 s.
  private static func Traded(out saves: ref<VmAutoSaves>) -> ref<TandemTradeTable> {
    // (No V: the tick's save alone.)
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let table = new TandemTradeTable();
    table.VmTestStart();
    saves = new VmAutoSaves();
    TandemVmSet("GetAutoSaveSystem", saves);
    TandemVmSetInt("host", 1);
    TandemVmSetInt("savesOn", 1);
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("notices", 0);
    table.VmOweSave(system, 100.0);
    return table;
  }

  // From `from` to `to`, twice a second.
  private static func Run(table: ref<TandemTradeTable>, from: Float, to: Float) -> Void {
    while from <= to {
      table.Tick(from, 0u);
      from += 0.5;
    }
  }

  // Written at the first: one request, nothing to say.
  public static func TestAnAutosaveWrittenHoldsTheTrade() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    TandemVmTestTradeSave.Run(table, 100.0, 115.0);
    TandemVmEqualInt(saves.vmForced, 1, "asked for once, the way that writes");
    TandemVmAssert(table.VmOwes(), "asked for is not written");
    table.VmSaved(true);
    TandemVmTestTradeSave.Run(table, 115.5, 500.0);
    TandemVmAssert(!table.VmOwes(), "written: nothing owed");
    TandemVmEqualInt(saves.vmPlain + saves.vmForced, 1, "never again");
    TandemVmEqualInt(TandemVmGetInt("fallbacks") + TandemVmGetInt("notices"), 0, "nothing to say");
  }

  // No word of the first: the plain one, whose save holds it.
  public static func TestARequestNoSaveComesOfIsAskedTheOtherWay() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    TandemVmTestTradeSave.Run(table, 100.0, 120.0);
    TandemVmEqualInt(saves.vmPlain, 0, "its time first");
    TandemVmTestTradeSave.Run(table, 120.5, 135.0);
    TandemVmEqualInt(saves.vmPlain, 1, "then the plain one");
    table.VmSaved(true);
    TandemVmTestTradeSave.Run(table, 135.5, 500.0);
    TandemVmAssert(!table.VmOwes(), "that one holds it");
    TandemVmEqualInt(saves.vmPlain + saves.vmForced, 2, "one each");
    TandemVmEqualInt(TandemVmGetInt("fallbacks") + TandemVmGetInt("notices"), 0, "nothing to say");
  }

  // Refused at once: the plain one at once, not 20 s on.
  public static func TestARefusedRequestIsAskedTheOtherWayAtOnce() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    saves.vmRefusesForced = true;
    TandemVmTestTradeSave.Run(table, 100.0, 111.0);
    TandemVmEqualInt(saves.vmPlain, 1, "in the same moment");
    table.VmSaved(true);
    TandemVmTestTradeSave.Run(table, 111.5, 140.0);
    TandemVmAssert(!table.VmOwes(), "held");
  }

  // Trades one after another, each 8 s: they do not put it off, share one a
  // minute, and none waits longer than that for the save that holds it.
  public static func TestTradesOneAfterAnotherShareASaveAMinute() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    let system = TandemSystem.Of(GetGameInstance());
    let at = 100.0;
    let oldest = 100.0;
    let asked = 0;
    let longest = 0.0;
    while at < 700.0 {
      at += 0.5;
      if at < 500.0 && Cast<Int32>(at * 2.0) % 16 == 0 {
        table.VmOweSave(system, at);
        oldest = oldest < 0.0 ? at : oldest;
      }
      table.Tick(at, 0u);
      if saves.vmForced > asked {
        // Written at once, and said so on the next tick.
        asked = saves.vmForced;
        longest = MaxF(longest, at - oldest);
        oldest = -1.0;
        table.VmSaved(true);
      }
    }
    TandemVmAssert(!table.VmOwes(), "the last one held too");
    TandemVmAssert(longest > 40.0 && longest <= 63.0, s"none unsaved for longer than a minute: \(longest)");
    TandemVmAssert(asked >= 6 && asked <= 8, s"one a minute at most: \(asked) in 400 s");
    TandemVmEqualInt(saves.vmPlain + TandemVmGetInt("fallbacks") + TandemVmGetInt("notices"), 0, "nothing amiss");
  }

  // A trade made while a save is on its way: that save's word is not its own.
  public static func TestATradeMadeWhileASaveIsOnItsWay() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    TandemVmTestTradeSave.Run(table, 100.0, 105.0);
    TandemVmEqualInt(saves.vmForced, 1, "seconds after the first");
    table.VmOweSave(TandemSystem.Of(GetGameInstance()), 106.0);
    table.VmSaved(true);
    TandemVmTestTradeSave.Run(table, 106.0, 160.0);
    TandemVmAssert(table.VmOwes(), "the second is in no save yet");
    TandemVmEqualInt(saves.vmForced + saves.vmPlain, 1, "nor taken for a silent game");
    TandemVmTestTradeSave.Run(table, 160.5, 167.0);
    TandemVmEqualInt(saves.vmForced, 2, "a minute after the one before");
    table.VmSaved(true);
    TandemVmTestTradeSave.Run(table, 167.5, 300.0);
    TandemVmAssert(!table.VmOwes(), "held");
    TandemVmEqualInt(saves.vmForced, 2, "no more");
  }

  // Said to have failed, both: told at once, and again five minutes on.
  public static func TestNoSaveAtAllIsTold() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    TandemVmTestTradeSave.Run(table, 100.0, 111.0);
    table.VmSaved(false);
    TandemVmTestTradeSave.Run(table, 111.5, 114.0);
    TandemVmEqualInt(saves.vmPlain, 1, "failed: not waited for");
    TandemVmTestTradeSave.Run(table, 114.5, 140.0);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "an entry");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "the player told to save");
    TandemVmAssert(table.VmOwes(), "still owed");
    TandemVmTestTradeSave.Run(table, 140.5, 420.0);
    TandemVmEqualInt(saves.vmForced, 1, "not before five minutes");
    TandemVmTestTradeSave.Run(table, 420.5, 440.0);
    TandemVmEqualInt(saves.vmForced, 2, "asked for again");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "told once so far");
  }

  // A fight begun just after it was asked for: waited out, not told.
  public static func TestALockWhileWaitingIsNoFailure() -> Void {
    let saves: ref<VmAutoSaves>;
    let table = TandemVmTestTradeSave.Traded(saves);
    TandemVmTestTradeSave.Run(table, 100.0, 111.0);
    VmSaves.Lock(gameSaveLockReason.Combat);
    TandemVmTestTradeSave.Run(table, 111.5, 300.0);
    TandemVmEqualInt(saves.vmPlain, 0, "locked: nothing asked for");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "nothing told");
    ArrayClear(VmSaves.Get().locks);
    TandemVmTestTradeSave.Run(table, 300.5, 330.0);
    TandemVmEqualInt(saves.vmPlain, 1, "after it");
  }
}

// One more item of theirs; whether their side cannot come here.
@addMethod(TandemTradeTable)
public func VmTestTheirs(data: ref<gameItemData>) -> Bool {
  this.m_game = GetGameInstance();
  this.TakeTheir(data);
  return this.TheirsCannotCome();
}
