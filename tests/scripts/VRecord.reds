// scripts/tandem/VRecord.reds' items on the trip home, outside the game:
// what a snapshot reads of an item's own state (its stats, its parts) and
// the crafting book, and what a round of the items' restore does with
// core's answer (vrecord::Restore, stubbed): each quantity given or taken,
// each part, stat, slot and spec through the game's own systems, then the
// save once nothing is left, or the rest said after the last round.

public abstract class VmStubsVRecord {
  // What the snapshot passes to core, in order.
  public static func TandemWorldOverlay_SnapMoney(which: Int32, money: Int32) -> Void {}

  public static func TandemWorldOverlay_RecordLedgerClear() -> Void {}

  // The lockers' items the record says our save's lockers still hold.
  public static func TandemWorldOverlay_RecordLockerClear() -> Void {
    TandemVmSetStr("lockers", "");
  }

  public static func TandemWorldOverlay_RecordLocker(locker: Uint64, record: TweakDBID, seed: Uint32, count: Int32) -> Void {
    TandemVmSetStr("lockers", TandemVmGetStr("lockers") + s"\(locker) \(TDBID.ToStringDEBUG(record)) \(seed) x\(count); ");
  }

  // Nothing held for a trade's table.
  public static func TandemTrade_TradeItemCount(side: Int32) -> Int32 {
    return 0;
  }

  public static func TandemTrade_TradeMoney(side: Int32) -> Int32 {
    return 0;
  }

  public static func TandemStory_CarryWords() -> array<Uint64> {
    let none: array<Uint64>;
    return none;
  }

  public static func TandemWorldOverlay_SnapItem(which: Int32, record: TweakDBID, seed: Uint32, quantity: Int32) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"\(which) item \(TDBID.ToStringDEBUG(record)) \(seed) x\(quantity); ");
  }

  public static func TandemWorldOverlay_SnapItemData(which: Int32, record: TweakDBID, seed: Uint32) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"data \(TDBID.ToStringDEBUG(record)) \(seed); ");
  }

  // The stats our fake says are set (the rest read 0).
  public static func TandemWorldOverlay_SnapItemStat(which: Int32, record: TweakDBID, seed: Uint32, stat: Int32, value: Float) -> Void {
    TandemVmSetStr("order", TandemVmGetStr("order") + s"\(stat) ");
    if value != 0.0 {
      TandemVmSetStr("snap", TandemVmGetStr("snap") + s"stat \(stat)=\(Cast<Int32>(value)); ");
    }
  }

  public static func TandemWorldOverlay_SnapItemPart(which: Int32, record: TweakDBID, seed: Uint32, slot: TweakDBID, part: TweakDBID, partSeed: Uint32) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"part \(TDBID.ToStringDEBUG(slot)) \(TDBID.ToStringDEBUG(part)) \(partSeed); ");
  }

  public static func TandemWorldOverlay_SnapRecipe(which: Int32, recipe: TweakDBID) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"spec \(TDBID.ToStringDEBUG(recipe)); ");
  }

  // Only the gun and the rifle are unique items (their own state); the
  // rest are stacks.
  public static func ItemID_GetStructure(itemID: ItemID) -> gamedataItemStructure {
    let record = ItemID.GetTDBID(itemID);
    return record == t"Items.VmGun" || record == t"Items.VmRifle" ? gamedataItemStructure.Unique : gamedataItemStructure.Stackable;
  }

  // The gun as the game holds it: upgraded once, Rare (3), an old scope;
  // a modifier that is not saved (the round's probe) read while it is on,
  // unless the test says the game refuses that stat ("refuse"). Saved ones
  // are only noted ("saved").
  public static func gameItemData_GetStatValueByType(type: gamedataStatType) -> Float {
    let value = Equals(type, gamedataStatType.WasItemUpgraded) ? 1.0 : 0.0;
    if Equals(type, gamedataStatType.Quality) {
      value = 3.0;
    }
    if TandemVmGetInt("probing") == 1 && TandemVmGetInt("probeStat") == EnumInt(type) && TandemVmGetInt("refuse") != EnumInt(type) + 1 {
      value += Cast<Float>(TandemVmGetInt("probeValue"));
    }
    return value;
  }

  public static func StatsSystem_AddModifier(objID: StatsObjectID, modifierData: ref<gameStatModifierData>) -> Bool {
    let constant = modifierData as gameConstantStatModifierData;
    if IsDefined(constant) {
      TandemVmSetInt("probing", 1);
      TandemVmSetInt("probeStat", EnumInt(constant.statType));
      TandemVmSetInt("probeValue", Cast<Int32>(constant.value));
    }
    return true;
  }

  public static func StatsSystem_RemoveModifier(objID: StatsObjectID, modifierData: ref<gameStatModifierData>) -> Bool {
    TandemVmSetInt("probing", 0);
    return true;
  }

  // The gun's type: a weapon, or (the test says "misc") a Gen_Misc item.
  // ("itemType": every item's, by number.)
  public static func gameItemData_GetItemType() -> gamedataItemType {
    if TandemVmGetInt("itemType") != 0 {
      return IntEnum<gamedataItemType>(TandemVmGetInt("itemType"));
    }
    return TandemVmGetInt("misc") == 1 ? gamedataItemType.Gen_Misc : gamedataItemType.Wea_Handgun;
  }

  public static func gameItemData_GetStatsObjectID() -> StatsObjectID {
    let id: StatsObjectID;
    return id;
  }

  public static func gameItemData_GetUsedSlotsOnItem(out usedSlots: array<TweakDBID>) -> Void {
    ArrayPush(usedSlots, t"AttachmentSlots.Scope");
  }

  public static func gameItemData_HasPartInSlot(slotID: TweakDBID) -> Bool {
    return true;
  }

  public static func gameItemData_GetItemPart(out part: InnerItemData, slotId: TweakDBID) -> Void {}

  public static func InnerItemData_GetItemID(itemData: InnerItemData) -> ItemID {
    return ItemID.CreateFromSeedWithOffset(t"Items.VmOldScope", 5u, 0);
  }

  public static func StatsSystem_AddSavedModifier(objID: StatsObjectID, modifierData: ref<gameStatModifierData>) -> Bool {
    let constant = modifierData as gameConstantStatModifierData;
    if IsDefined(constant) {
      TandemVmSetStr("saved", TandemVmGetStr("saved") + s"\(EnumInt(constant.statType)) \(Equals(constant.modifierType, gameStatModifierType.Additive) ? "+" : "?")\(Cast<Int32>(constant.value)); ");
    }
    return true;
  }

  // Core's answer: round 1 has six steps left, later rounds as the test
  // says ("left").
  public static func TandemWorldOverlay_FixTake(first: Bool) -> Int32 {
    TandemVmSetInt("takes", TandemVmGetInt("takes") + 1);
    TandemVmSetStr("firsts", TandemVmGetStr("firsts") + (first ? "first " : "on "));
    return TandemVmGetInt("takes") == 1 ? 8 : TandemVmGetInt("left");
  }

  public static func TandemWorldOverlay_FixAgain() -> Int32 {
    return TandemVmGetInt("again");
  }

  // No development left here (no PlayerDevelopmentSystem in the VM); 250
  // eddies more than at home.
  public static func TandemWorldOverlay_FixCount(list: Int32) -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_FixName(list: Int32, index: Int32) -> String {
    return "";
  }

  public static func TandemWorldOverlay_FixAmount(list: Int32, index: Int32) -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_FixMoney() -> Int32 {
    return 250;
  }

  // The rifle looted in the session (given), two of the five junk sold
  // (a stack: the seed FromTDBID gives, 2).
  public static func TandemWorldOverlay_FixItemCount() -> Int32 {
    return 2;
  }

  public static func TandemWorldOverlay_FixItemRecord(index: Int32) -> TweakDBID {
    return index == 0 ? t"Items.VmRifle" : t"Items.VmJunk";
  }

  public static func TandemWorldOverlay_FixItemSeed(index: Int32) -> Uint32 {
    return index == 0 ? 42u : 2u;
  }

  public static func TandemWorldOverlay_FixItemQuantity(index: Int32) -> Int32 {
    return index == 0 ? 1 : -2;
  }

  // The new scope installed on the gun.
  public static func TandemWorldOverlay_FixPartCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_FixPartItem(index: Int32) -> TweakDBID {
    return t"Items.VmGun";
  }

  public static func TandemWorldOverlay_FixPartItemSeed(index: Int32) -> Uint32 {
    return 7u;
  }

  public static func TandemWorldOverlay_FixPartSlot(index: Int32) -> TweakDBID {
    return t"AttachmentSlots.Scope";
  }

  public static func TandemWorldOverlay_FixPartRecord(index: Int32) -> TweakDBID {
    return t"Items.VmScope";
  }

  public static func TandemWorldOverlay_FixPartSeed(index: Int32) -> Uint32 {
    return 3u;
  }

  // The gun upgraded again: Epic (4) and two upgrades; one is already so.
  public static func TandemWorldOverlay_FixStatCount() -> Int32 {
    return 3;
  }

  public static func TandemWorldOverlay_FixStatItem(index: Int32) -> TweakDBID {
    return t"Items.VmGun";
  }

  public static func TandemWorldOverlay_FixStatItemSeed(index: Int32) -> Uint32 {
    return 7u;
  }

  public static func TandemWorldOverlay_FixStatType(index: Int32) -> Int32 {
    if index == 0 {
      return EnumInt(gamedataStatType.WasItemUpgraded);
    }
    return index == 1 ? EnumInt(gamedataStatType.Quality) : EnumInt(gamedataStatType.WasItemUpgraded);
  }

  public static func TandemWorldOverlay_FixStatValue(index: Int32) -> Float {
    if index == 0 {
      return 2.0;
    }
    return index == 1 ? 4.0 : 1.0;
  }

  public static func TandemWorldOverlay_FixRecipeCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_FixRecipe(index: Int32) -> TweakDBID {
    return t"Items.VmRecipe";
  }

  // A vehicle to unlock in the garage, a boost of the V's own capacity.
  public static func TandemWorldOverlay_FixVehicleCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_FixVehicle(index: Int32) -> TweakDBID {
    return t"Vehicle.VmCar";
  }

  public static func TandemWorldOverlay_FixBoostCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_FixBoostStat(index: Int32) -> Int32 {
    return EnumInt(gamedataStatType.Humanity);
  }

  public static func TandemWorldOverlay_FixBoostValue(index: Int32) -> Float {
    return 6.0;
  }

  // The giving over: the stamp the next save carries.
  public static func TandemWorldOverlay_RecordGiven() -> Uint64 {
    TandemVmSetInt("given", TandemVmGetInt("given") + 1);
    return 0ul;
  }

  public static func TandemWorldOverlay_SnapVehicle(which: Int32, vehicle: TweakDBID) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"vehicle \(TDBID.ToStringDEBUG(vehicle)); ");
  }

  public static func TandemWorldOverlay_SnapBoost(which: Int32, stat: Int32, value: Float) -> Void {
    TandemVmSetStr("snap", TandemVmGetStr("snap") + s"boost \(stat); ");
  }

  // The garage as the game holds it: one car of ours.
  public static func VehicleSystem_GetPlayerUnlockedVehicles(out unlockedVehicles: array<PlayerVehicle>) -> Void {
    let car: PlayerVehicle;
    car.recordID = t"Vehicle.VmOwned";
    ArrayPush(unlockedVehicles, car);
  }

  // The face slot emptied, then the rifle (given this round) in the
  // second weapon slot.
  public static func TandemWorldOverlay_FixSlotCount() -> Int32 {
    return 2;
  }

  public static func TandemWorldOverlay_FixSlotName(index: Int32) -> String {
    return index == 0 ? s"\(EnumInt(gamedataEquipmentArea.Face)) 0" : s"\(EnumInt(gamedataEquipmentArea.Weapon)) 1";
  }

  public static func TandemWorldOverlay_FixSlotRecord(index: Int32) -> TweakDBID {
    return index == 0 ? TDBID.None() : t"Items.VmRifle";
  }

  public static func TandemWorldOverlay_FixSlotSeed(index: Int32) -> Uint32 {
    return index == 0 ? 0u : 42u;
  }
}

// What each request to the game's systems carried.
@wrapMethod(TandemVRecord)
private func Queue(system: ref<ScriptableSystem>, request: ref<ScriptableSystemRequest>) -> Void {
  let said = "";
  let install = request as InstallItemPart;
  let remove = request as RemoveItemPart;
  let equip = request as EquipRequest;
  let unequip = request as UnequipRequest;
  let learn = request as AddRecipeRequest;
  if IsDefined(install) {
    said = s"install \(TDBID.ToStringDEBUG(ItemID.GetTDBID(install.baseItem))) \(TDBID.ToStringDEBUG(install.slotID)) \(TDBID.ToStringDEBUG(ItemID.GetTDBID(install.partToInstall))) \(ItemID.GetRngSeed(install.partToInstall))";
  } else if IsDefined(remove) {
    said = s"remove \(TDBID.ToStringDEBUG(remove.slotToEmpty))";
  } else if IsDefined(equip) {
    said = s"equip \(TDBID.ToStringDEBUG(ItemID.GetTDBID(equip.itemID))) \(ItemID.GetRngSeed(equip.itemID)) slot \(equip.slotIndex)";
  } else if IsDefined(unequip) {
    said = s"unequip \(EnumInt(unequip.areaType)) \(unequip.slotIndex)";
  } else if IsDefined(learn) {
    said = s"learn \(TDBID.ToStringDEBUG(learn.recipe)) x\(learn.amount)";
  }
  TandemVmSetStr("queued", TandemVmGetStr("queued") + said + "; ");
  wrappedMethod(system, request);
}

// The garage's unlock is Codeware's (its TweakDB reads are not the VM's).
@wrapMethod(TandemVRecord)
private func Unlock(vehicle: TweakDBID) -> Void {
  TandemVmSetStr("garage", TandemVmGetStr("garage") + s"\(TDBID.ToStringDEBUG(vehicle)); ");
}

// The development reads are not this file's (no PlayerDevelopmentSystem here).
@wrapMethod(TandemVRecord)
private func SnapshotDevelopment(which: Int32, player: ref<PlayerPuppet>) -> Void {}

@addMethod(TandemVRecord)
public func VmTestRound(now: Float) -> Void {
  if this.m_fixRound == 0 {
    this.m_fixRound = 1;
  }
  this.FixRound(now);
}

@addMethod(TandemVRecord)
public func VmTestGiven() -> Bool {
  return this.m_given;
}

@addMethod(TandemVRecord)
public func VmTestSnapshot(which: Int32) -> Void {
  this.Snapshot(which);
}

@addMethod(TandemVRecord)
public func VmTestCountOut(record: TweakDBID, seed: Uint32, count: Int32) -> Void {
  this.CountOut(77ul, record, seed, count);
}

@addMethod(CraftingSystem)
public func VmTestBook(book: ref<CraftBook>) -> Void {
  this.m_playerCraftBook = book;
}

@addMethod(CraftBook)
public func VmTestKnow(target: TweakDBID) -> Void {
  let recipe: ItemRecipe;
  recipe.targetItem = target;
  ArrayPush(this.m_knownRecipes, recipe);
}

public class TandemVmTestVRecord {
  // Our V: the gun (seed 7) and five junk; the systems the restore asks.
  private static func Scene() -> ref<GameObject> {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    items.GiveItem(player, ItemID.CreateFromSeedWithOffset(t"Items.VmGun", 7u, 0), 1);
    items.GiveItem(player, ItemID.FromTDBID(t"Items.VmJunk"), 5);
    items.GiveItem(player, ItemID.CreateFromSeedWithOffset(t"Items.VmScope", 3u, 0), 1);
    let crafting = new CraftingSystem();
    let book = new CraftBook();
    book.VmTestKnow(t"Items.VmKnown");
    crafting.VmTestBook(book);
    TandemVmSet("system:CraftingSystem", crafting);
    TandemVmSet("system:EquipmentSystem", new VmEquipment());
    TandemVmSet("system:ItemModificationSystem", new ItemModificationSystem());
    return player;
  }

  // A snapshot reads each unique item's own state (every stat the game
  // keeps on it, inputs first; its parts by slot) and the specs known.
  public static func TestTheSnapshotReadsAnItemsOwnState() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestSnapshot(3);
    TandemVmEqualStr(TandemVmGetStr("snap"), s"3 item Items.VmGun 7 x1; data Items.VmGun 7; stat \(EnumInt(gamedataStatType.WasItemUpgraded))=1; stat \(EnumInt(gamedataStatType.Quality))=3; part AttachmentSlots.Scope Items.VmOldScope 5; 3 item Items.VmJunk 2 x5; 3 item Items.VmScope 3 x1; vehicle Vehicle.VmOwned; boost \(EnumInt(gamedataStatType.Humanity)); spec Items.VmKnown; ", "the gun's stats and scope, the stacks by quantity alone, the garage, the V's own capacity, the spec");
    let order = StrSplit(TandemVmGetStr("order"), " ");
    TandemVmEqualInt(ArraySize(order), 18, "every stat the game keeps on an item (17), once");
    TandemVmEqualStr(order[1], s"\(EnumInt(gamedataStatType.LootLevel))", "the loot's level before its roll");
    TandemVmEqualStr(order[11], s"\(EnumInt(gamedataStatType.WasItemUpgraded))", "the upgrades before the tier");
    TandemVmEqualStr(order[12], s"\(EnumInt(gamedataStatType.Quality))", "the tier");
    // The V now's items: their state read a few a tick, not in the snapshot.
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(!StrContains(TandemVmGetStr("snap"), "data "), "the V now: no item's state in the 5 s snapshot");
  }

  // A round: the rifle given and the junk sold first, then the scope
  // installed, the gun's stats set by saved modifiers (only those that
  // differ), the face slot emptied and the rifle equipped, the spec learnt.
  public static func TestARoundSetsEachStepTheGamesWay() -> Void {
    let player = TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    TandemVmEqualInt(items.GetItemQuantity(player, ItemID.CreateFromSeedWithOffset(t"Items.VmRifle", 42u, 0)), 1, "the rifle given by its record and seed");
    TandemVmEqualInt(items.GetItemQuantity(player, ItemID.FromTDBID(t"Items.VmJunk")), 3, "two junk taken");
    TandemVmEqualInt(items.GetItemQuantity(player, MarketSystem.Money()), 250, "the eddies given");
    TandemVmEqualStr(TandemVmGetStr("queued"), s"install Items.VmGun AttachmentSlots.Scope Items.VmScope 3; unequip \(EnumInt(gamedataEquipmentArea.Face)) 0; equip Items.VmRifle 42 slot 1; learn Items.VmRecipe x1; ", "the item modification, equipment and crafting systems' own requests, the rifle found once given");
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.WasItemUpgraded)) +1; \(EnumInt(gamedataStatType.Quality)) +1; \(EnumInt(gamedataStatType.Humanity)) +6; ", "each stat by what it lacks, in core's order; one already so is left; then the V's own boost");
    TandemVmEqualStr(TandemVmGetStr("garage"), "Vehicle.VmCar; ", "the vehicle unlocked in the garage");
    TandemVmEqualInt(TandemVmGetInt("given"), 0, "not given yet");
    TandemVmAssert(!record.VmTestGiven(), "not done: the next round reads it back");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "home: our V's gains, round 1:"), "the round said");
    // The next round finds nothing left: the giving is over, the save next.
    TandemVmSetInt("left", 0);
    record.VmTestRound(11.0);
    TandemVmAssert(record.VmTestGiven(), "given");
    TandemVmEqualInt(TandemVmGetInt("given"), 1, "the record is owing: applied at a save's word");
    TandemVmEqualStr(TandemVmGetStr("log"), "home: our V's gains and items are as the session left them (after 1 round(s))", "said");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
  }

  // What the game uses the moment it comes (a skill or capacity shard, a
  // permanent food, a readable, a money shard) is no item of the record's in
  // any snapshot: given at home it would be used again. An edible of any
  // other kind is.
  public static func TestWhatIsUsedAsItComesIsNoItem() -> Void {
    let player = TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let types = [gamedataItemType.Con_Skillbook, gamedataItemType.Gen_Readable, gamedataItemType.Gen_MoneyShard];
    for type in types {
      TandemVmSetInt("itemType", EnumInt(type));
      let which = 0;
      while which < 4 {
        TandemVmSetStr("snap", "");
        record.VmTestSnapshot(which);
        TandemVmAssert(!StrContains(TandemVmGetStr("snap"), " item "), s"type \(EnumInt(type)), snapshot \(which): none");
        which += 1;
      }
    }
    TandemVmSetInt("itemType", EnumInt(gamedataItemType.Con_Edible));
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(StrContains(TandemVmGetStr("snap"), "1 item Items.VmJunk 2 x5; "), "food eaten at will is an item");
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, items);
    let tags = [n"PermanentFood"];
    for item in items {
      let object: ref<gameItemData> = item;
      TandemVmSetNative(object, "tags", ToVariant(tags));
    }
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(!StrContains(TandemVmGetStr("snap"), " item "), "a permanent food is not");
  }

  // Core counts what a giving gave from its first round on (GiveOnce): told
  // which round is the first, once a giving; what it left out is said, and is
  // no failure.
  public static func TestAGivingBeginsOnce() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmSetInt("left", 3);
    record.VmTestRound(10.0);
    record.VmTestRound(11.0);
    TandemVmSetInt("left", 0);
    TandemVmSetInt("again", 1);
    record.VmTestRound(12.0);
    TandemVmEqualStr(TandemVmGetStr("firsts"), "first on on ", "one first round");
    TandemVmAssert(record.VmTestGiven(), "given");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "an item used as it came is no failure");
  }

  // The gun and two junk our V took back in the host's world from a
  // security locker it filled before the session: counted out of the V now
  // (our save's locker still holds them at home; given too, they were there
  // twice), the rest as it is, at every snapshot.
  public static func TestALockerFilledBeforeIsCountedOut() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestCountOut(t"Items.VmGun", 7u, 1);
    record.VmTestCountOut(t"Items.VmJunk", 2u, 1);
    record.VmTestCountOut(t"Items.VmJunk", 2u, 1);
    // Taken back, then sold: our V no longer has it, the locker of our save
    // still does (taken out of it at home).
    record.VmTestCountOut(t"Items.VmSold", 4u, 1);
    let i = 0;
    while i < 2 {
      TandemVmSetStr("snap", "");
      record.VmTestSnapshot(1);
      let snap = TandemVmGetStr("snap");
      TandemVmAssert(!StrContains(snap, "Items.VmGun"), "the gun counted out");
      TandemVmAssert(StrContains(snap, "1 item Items.VmJunk 2 x3; "), "two of the five junk counted out");
      TandemVmAssert(StrContains(snap, "1 item Items.VmScope 3 x1; "), "the scope as it is");
      TandemVmEqualStr(TandemVmGetStr("lockers"), "77 Items.VmSold 4 x1; ", "what our V no longer has is the locker's to give up at home, alone");
      i += 1;
    }
    // The baseline (the join's save's V) counts nothing out.
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(0);
    TandemVmAssert(StrContains(TandemVmGetStr("snap"), "0 item Items.VmJunk 2 x5; "), "the baseline whole");
  }

  // A stat the game does not let a modifier move (the gun's Quality here):
  // never saved, on a weapon left (the fallback at the end), on a Gen_Misc
  // item set aside and not counted as left (a worn Gen_Misc item's
  // Quality, hostworld-leave 2026-12-23: seven saved +1 piled on it); any
  // other stat refused on it stays left.
  public static func TestAStatTheGameRefusesIsNeverSaved() -> Void {
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("refuse", EnumInt(gamedataStatType.Quality) + 1);
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.WasItemUpgraded)) +1; \(EnumInt(gamedataStatType.Humanity)) +6; ", "the refused Quality never saved, the rest as before");
    // Left: that one step, every round. On a weapon it stays left.
    TandemVmSetInt("left", 1);
    record.VmTestRound(11.0);
    TandemVmAssert(!record.VmTestGiven(), "a weapon's refused stat stays left");
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.WasItemUpgraded)) +1; \(EnumInt(gamedataStatType.Humanity)) +6; \(EnumInt(gamedataStatType.WasItemUpgraded)) +1; \(EnumInt(gamedataStatType.Humanity)) +6; ", "asked again, still never saved");
    // The same on a Gen_Misc item: set aside once refused, then not left.
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("refuse", EnumInt(gamedataStatType.Quality) + 1);
    TandemVmSetInt("misc", 1);
    let other = new TandemVRecord();
    other.VmTestStart();
    other.VmTestRound(10.0);
    TandemVmSetInt("left", 1);
    other.VmTestRound(11.0);
    TandemVmAssert(other.VmTestGiven(), "given: the set-aside step is not left");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
    // Another stat refused on a Gen_Misc item stays left: only Quality is
    // set aside.
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("refuse", EnumInt(gamedataStatType.WasItemUpgraded) + 1);
    TandemVmSetInt("misc", 1);
    let upgrades = new TandemVRecord();
    upgrades.VmTestStart();
    upgrades.VmTestRound(10.0);
    TandemVmSetInt("left", 1);
    upgrades.VmTestRound(11.0);
    TandemVmAssert(!upgrades.VmTestGiven(), "a Gen_Misc item's refused upgrades stay left");
  }

  // Steps that never take (7 rounds): the rest is said, the save comes.
  public static func TestWhatNeverTakesIsSaid() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmSetInt("left", 3);
    let i = 0;
    while i < 8 {
      record.VmTestRound(10.0 + Cast<Float>(i));
      i += 1;
    }
    TandemVmAssert(record.VmTestGiven(), "over after its last round");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "v record failed: 3 step(s) of the session's gains could not be made", "the fallback, with what is left");
  }
}
