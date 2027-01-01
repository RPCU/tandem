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

  // (A trade's sides: Trade.reds, nothing on them unless its test says so.)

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
    return record == t"Items.VmGun" || record == t"Items.VmRifle" || TandemVmTestTradeBag.IsUnique(record) ? gamedataItemStructure.Unique : gamedataItemStructure.Stackable;
  }

  // The gun as the game holds it: upgraded once, Rare (3), an old scope;
  // a modifier that is not saved (the round's probe) read while it is on,
  // unless the test says the game refuses that stat ("refuse"). Saved ones
  // are only noted ("saved").
  public static func gameItemData_GetStatValueByType(type: gamedataStatType) -> Float {
    // ("held": the game counts more on the Quality than it lets show, here 2
    // under the least it reads: an iconic's tier over its upgrades.)
    if TandemVmGetInt("held") == 1 && Equals(type, gamedataStatType.Quality) {
      let more = TandemVmGetInt("probing") == 1 && TandemVmGetInt("probeStat") == EnumInt(type) ? Cast<Float>(TandemVmGetInt("probeValue")) : 0.0;
      return MaxF(1.0 + more, 3.0);
    }
    let value = Equals(type, gamedataStatType.WasItemUpgraded) ? 1.0 : 0.0;
    if Equals(type, gamedataStatType.Quality) {
      value = 3.0;
    }
    if TandemVmGetInt("probing") == 1 && TandemVmGetInt("probeStat") == EnumInt(type) && TandemVmGetInt("refuse") != EnumInt(type) + 1 {
      // ("share": the item counts only half of what it is given, as a LootLevel.)
      value += Cast<Float>(TandemVmGetInt("probeValue")) * (TandemVmGetInt("share") == 1 ? 0.5 : 1.0);
    }
    if Equals(type, gamedataStatType.PowerLevel) && TandemVmGetInt("power") == 1 {
      return 1.0;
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
  public static func gameItemData_GetItemType() -> gamedataItemType {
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
    // ("built": the scope wanted, as the game built the gun with it.)
    return ItemID.CreateFromSeedWithOffset(TandemVmGetInt("built") > 0 ? t"Items.VmScope" : t"Items.VmOldScope", 5u, 0);
  }

  public static func TandemWorldOverlay_HomeLoaded(now: Float, loaded: Bool) -> Void {
    TandemVmSetStr("told", TandemVmGetStr("told") + (loaded ? "loaded; " : "again; "));
  }

  public static func TandemWorldOverlay_SaveStamps(owed: Uint64, took: Uint64) -> Void {
    TandemVmSetStr("told", TandemVmGetStr("told") + s"stamps \(owed) \(took); ");
  }

  public static func TandemWorldOverlay_SaveTrades(words: array<Uint64>) -> Void {}

  public static func TandemTrade_LeftOverLoaded(words: array<Uint64>) -> Void {}

  public static func TandemStory_OwnStandingGigs(words: array<Uint64>) -> array<Uint32> {
    let none: array<Uint32>;
    return none;
  }

  public static func TandemNative_RecorderStreams() -> Uint32 {
    return 0u;
  }

  public static func TandemWorldOverlay_RecordLoad() -> Bool {
    TandemVmSetStr("told", TandemVmGetStr("told") + "read; ");
    return false;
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
    // ("built": the scope to install is the one given.)
    return index == 0 ? (TandemVmGetInt("built") > 0 ? t"Items.VmScope" : t"Items.VmRifle") : t"Items.VmJunk";
  }

  public static func TandemWorldOverlay_FixItemSeed(index: Int32) -> Uint32 {
    return index == 0 ? (TandemVmGetInt("built") > 0 ? 3u : 42u) : 2u;
  }

  public static func TandemWorldOverlay_FixItemQuantity(index: Int32) -> Int32 {
    // (The rifle: as the test says, one by default.)
    let rifles = TandemVmGetInt("rifles");
    return index != 0 ? -2 : rifles != 0 ? rifles : 1;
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
      if TandemVmGetInt("powerWanted") == 1 {
        return EnumInt(gamedataStatType.PowerLevel);
      }
      return EnumInt(gamedataStatType.WasItemUpgraded);
    }
    return index == 1 ? EnumInt(gamedataStatType.Quality) : EnumInt(gamedataStatType.WasItemUpgraded);
  }

  public static func TandemWorldOverlay_FixStatValue(index: Int32) -> Float {
    if index == 0 {
      return TandemVmGetInt("powerWanted") == 1 ? 0.0 : 2.0;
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
    // (The test says "booster": the capacity booster's slot.)
    if TandemVmGetInt("booster") == 1 {
      return "37 0";
    }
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

// What the game builds the gun with (TweakDB is not the VM's): the scope.
@wrapMethod(TandemVRecord)
public static func BuiltWith(item: TweakDBID, slot: TweakDBID, part: TweakDBID) -> Bool {
  return TandemVmGetInt("built") == 1 && item == t"Items.VmGun" && slot == t"AttachmentSlots.Scope" && part == t"Items.VmScope";
}

// The garage's unlock is Codeware's (its TweakDB reads are not the VM's).
@wrapMethod(TandemVRecord)
private func Unlock(vehicle: TweakDBID) -> Void {
  TandemVmSetStr("garage", TandemVmGetStr("garage") + s"\(TDBID.ToStringDEBUG(vehicle)); ");
}

// The development reads are not this file's (no PlayerDevelopmentSystem here).
@wrapMethod(TandemVRecord)
private func SnapshotDevelopment(which: Int32, player: ref<PlayerPuppet>) -> Void {}

@wrapMethod(TandemUsedForGood)
private func TakeLevels(player: ref<PlayerPuppet>, now: Float) -> Void {}

// The save's persistent stamps, as the load brings them.
@addMethod(TandemStorySystem)
public func VmStamps(owed: Uint64, took: Uint64) -> Void {
  this.m_vOwed = owed;
  this.m_vTook = took;
}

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
    TandemVmEqualInt(ArraySize(order), 17, "every stat the game keeps on an item, once");
    TandemVmEqualStr(order[1], s"\(EnumInt(gamedataStatType.LootLevel))", "the loot's level before its roll");
    TandemVmEqualStr(order[11], s"\(EnumInt(gamedataStatType.WasItemUpgraded))", "the upgrades before the tier");
    TandemVmEqualStr(order[12], s"\(EnumInt(gamedataStatType.Quality))", "the tier");
    // The V now's items: their state read a few a tick, not in the snapshot.
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(!StrContains(TandemVmGetStr("snap"), "data "), "the V now: no item's state in the 5 s snapshot");
  }

  // A gun our V just gained: its state goes with the write that first has it
  // (a crash before the next brought a plain one home); the old one's, after.
  public static func TestANewGunsStateGoesWithIt() -> Void {
    let player = TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestSnapshot(0);
    let items = GameInstance.GetTransactionSystem(GetGameInstance());
    items.GiveItem(player, ItemID.CreateFromSeedWithOffset(t"Items.VmRifle", 42u, 0), 1);
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(StrContains(TandemVmGetStr("snap"), "data Items.VmRifle 42;"), "the new one's, now");
    TandemVmAssert(!StrContains(TandemVmGetStr("snap"), "data Items.VmGun"), "not the old one's");
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    TandemVmAssert(!StrContains(TandemVmGetStr("snap"), "data "), "once");
  }

  // What came into the pack is a gain the record is written for; what left it
  // is none.
  public static func TestAGainIsNoted() -> Void {
    let player = TandemVmTestVRecord.Scene() as PlayerPuppet;
    let used = TandemUsedForGood.New();
    TandemVmSetTime(50.0);
    used.Take(player);
    TandemVmAssert(used.SinceGain(GetGameInstance()) > 100.0, "nothing yet");
    player.m_tandemPackMoved = true;
    used.Take(player);
    TandemVmAssert(used.SinceMoved(GetGameInstance()) < 0.1, "something left the pack");
    TandemVmAssert(used.SinceGain(GetGameInstance()) > 100.0, "no gain");
    player.TandemPackCame(null);
    used.Take(player);
    TandemVmAssert(used.SinceGain(GetGameInstance()) < 0.1, "a gain");
    TandemVmSetTime(53.0);
    used.Take(player);
    TandemVmEqualInt(RoundF(used.SinceGain(GetGameInstance())), 3, "once");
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
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmRifle", 42u), 1, "the rifle given by its record and seed");
    TandemVmEqualInt(items.GetItemQuantity(player, ItemID.CreateFromSeedWithOffset(t"Items.VmRifle", 42u, 0)), 0, "an id made again is not that rifle's, as in the game");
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

  // The slot core waits for before it counts a boost: the number is the
  // game's, and moves with its versions.
  public static func TestTheCapacityBoostersSlotIsCores() -> Void {
    TandemVmEqualInt(EnumInt(gamedataEquipmentArea.SystemReplacementCW), 37, "vrecord::kBoosterArea");
    TandemVmAssert(TandemVRecord.KeptArea(gamedataEquipmentArea.SystemReplacementCW), "in the record's loadout");
    let stats = TandemVRecord.OwnStats();
    TandemVmAssert(ArraySize(stats) == 1 && Equals(stats[0], gamedataStatType.Humanity), "the one boosted stat its reason was read for");
  }

  // One id is one item: two asked of one seed are two items.
  public static func TestTwoOfOneSeedAreGivenAsTwoItems() -> Void {
    let player = TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmSetInt("rifles", 2);
    record.VmTestRound(10.0);
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, items);
    let rifles = 0;
    for item in items {
      rifles += ItemID.GetTDBID(item.GetID()) == t"Items.VmRifle" ? 1 : 0;
    }
    TandemVmEqualInt(rifles, 2, "two items, not one of two");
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

  // A weapon given back comes with its factory parts, their seeds its own: the
  // session's is neither given, fitted nor counted as lost (a Lexington's
  // receiver and magazine, a katana's grip, 2027-01-01). One that is no factory
  // part is fitted as ever.
  public static func TestAFactoryPartIsNotLost() -> Void {
    let player = TandemVmTestVRecord.Scene();
    TandemVmSetInt("built", 1);
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    TandemVmAssert(!StrContains(TandemVmGetStr("queued"), "install"), "left as built");
    TandemVmEqualInt(TandemVmTestTradeBag.Count(player, t"Items.VmScope", 3u), 1, "no second scope in the pack");
    // Left: the part and its quantity.
    TandemVmSetInt("left", 2);
    record.VmTestRound(11.0);
    TandemVmAssert(record.VmTestGiven(), "nothing lost");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing lesser");
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("built", 2);
    let other = new TandemVRecord();
    other.VmTestStart();
    other.VmTestRound(10.0);
    TandemVmAssert(StrContains(TandemVmGetStr("queued"), "install Items.VmGun AttachmentSlots.Scope Items.VmScope 3; "), "a mod of the same record, another seed: fitted");
    TandemVmSetInt("left", 2);
    other.VmTestRound(11.0);
    TandemVmAssert(!other.VmTestGiven(), "and counted until it is");
  }

  // A stat that counts a share of what it is given (a katana's LootLevel: 11.9633
  // more moved it 4.6168, 2027-01-01) gets what makes it read as it did.
  public static func TestAStatThatCountsAShareIsReached() -> Void {
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("share", 1);
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.WasItemUpgraded)) +2; "), TandemVmGetStr("saved"));
    TandemVmEqualInt(TandemVmGetInt("probing"), 0, "no probe left on");
  }

  // A PowerLevel of 0: its modifiers off, as the game does; none saved.
  public static func TestNoPowerLevelIsNoModifier() -> Void {
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("power", 1);
    TandemVmSetInt("powerWanted", 1);
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.PowerLevel)) cleared; \(EnumInt(gamedataStatType.Quality)) +1; "), TandemVmGetStr("saved"));
  }

  // An iconic that went out of the pack and came back in the session (a
  // security locker): at home one step more moved its tier by nothing, the
  // game's sum being past what it shows (hostworld-locker, 2026-12-27). The
  // step that makes it read as it did is found, and that one saved.
  public static func TestATierPastWhatItShowsIsReached() -> Void {
    TandemVmTestVRecord.Scene();
    TandemVmSetInt("held", 1);
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    TandemVmAssert(StrContains(TandemVmGetStr("saved"), s"\(EnumInt(gamedataStatType.Quality)) +3; "), TandemVmGetStr("saved"));
    TandemVmEqualInt(TandemVmGetInt("probing"), 0, "no probe left on");
  }

  // Our save said to have taken a record (`vitem took`, hostworld-record-taken):
  // told as a load tells it, the only word a record's file goes by.
  public static func TestTookIsToldAsALoadDoes() -> Void {
    TandemVmTestVRecord.Scene();
    let story = new VmStory();
    TandemVmSet("system:TandemStorySystem", story);
    TandemVmSetStr("told", "");
    TandemVRecordTest.Command(GetGameInstance(), "test query vitem took 4242");
    TandemVmEqualStr(TandemVmGetStr("told"), "loaded; stamps 0 4242; read; ", "a load's order");
    TandemVmSet("system:TandemStorySystem", null);
  }

  // A world loaded: its save's own stamps are told before any record is read,
  // whatever the world before ended with (an older save, loaded after one with
  // the gains: its record's file went by the later one's word otherwise).
  public static func TestALoadTellsItsOwnStampsFirst() -> Void {
    TandemVmTestVRecord.Scene();
    let story = new VmStory();
    story.VmStamps(1000ul, 0ul);
    TandemVmSetInt("storyOff", 1);
    TandemVmSetInt("thawed", 1);
    TandemVmSetStr("told", "");
    story.Begin();
    TandemVmEqualStr(TandemVmGetStr("told"), "loaded; stamps 1000 0; read; ", "the load, its stamps, then the records");
    // Begun again in this world: no load told.
    TandemVmSetStr("told", "");
    story.Begin();
    TandemVmAssert(!StrContains(TandemVmGetStr("told"), "loaded; "), TandemVmGetStr("told"));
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
    // And the player told, once, at home, where the registry draws nothing.
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "one notice");
    TandemVmEqualStr(TandemVmGetStr("notice"), "HostWorld-HomePart: Back in your own world. Some of what your V brought from co-op could not be given back", "that something is left out");
  }

  // The capacity booster's slot among what is left: core gave no boost, and
  // the player reads that it is the capacity.
  public static func TestTheBoostersSlotLeftIsSaidAsCapacity() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmSetInt("left", 1);
    TandemVmSetInt("booster", 1);
    TandemVmSet("record:Items.CapacityBoosterUncommon", new VmItemRecord());
    let i = 0;
    while i < 8 {
      record.VmTestRound(10.0 + Cast<Float>(i));
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "one notice");
    TandemVmEqualStr(TandemVmGetStr("notice"), s"HostWorld-HomeBooster: Back in your own world. The implant \(GetLocalizedTextByKey(n"VmImplant")) could not be put back as it was in co-op: any cyberware capacity earned there was not given back", "the implant by the game's name, and the capacity");
  }

  // All given: nothing left out is said.
  // Home with all of it: the way back to that host (what ended the session
  // was said a tenth of a second before the loading screen).
  public static func TestHomeSaysTheWayBack() -> Void {
    VmScene.Reset();
    let recent: array<TandemHost>;
    VmCoop.Get().recent = recent;
    TandemVRecord.SayHome(GetGameInstance());
    TandemVmEqualStr(TandemVmGetStr("notice"), "HostWorld-Home: Back in your own world. Your V keeps what it earned in co-op: saved", "a host with no name");
    let host: TandemHost;
    host.name = "Rook";
    ArrayPush(recent, host);
    VmCoop.Get().recent = recent;
    TandemVRecord.SayHome(GetGameInstance());
    TandemVmEqualStr(TandemVmGetStr("notice"), "HostWorld-HomeFrom: Back in your own world. Your V keeps what it earned in co-op: saved. To go back to Rook: pause menu, Co-op, Join a game", "the last host joined");
    TandemSessionRules.NoteEnd("the host is gone");
    TandemVRecord.SayHome(GetGameInstance());
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "HostWorld-HomeLost: The connection to Rook was lost. "), "why, where it can be read: " + TandemVmGetStr("notice"));
    TandemSessionRules.NoteEnd("Rook stopped");
    TandemVRecord.SayHome(GetGameInstance());
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "HostWorld-HomeEnded: Rook ended the session. "), "the host's own end: " + TandemVmGetStr("notice"));
  }

  public static func TestAllGivenSaysNothingLeft() -> Void {
    TandemVmTestVRecord.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    record.VmTestRound(10.0);
    record.VmTestRound(11.0);
    TandemVmAssert(record.VmTestGiven(), "given");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "no such notice");
  }
}

// Our V's own item and the partner's copy of it: one record and seed (co-op
// gives every player the same seed of a shared item), two items. What our V
// had comes home as it had it, what it gained beside it, whatever order the
// game lists them in: each has its own state under a seed of its own.
public class TandemVmTestVRecordTwins {
  private static func Scene() -> ref<GameObject> {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSet("system:EquipmentSystem", new VmEquipment());
    return player;
  }

  private static func Own(player: ref<GameObject>, seed: Uint32, tier: Float, part: TweakDBID) -> ItemID {
    return TandemVmTestTradeBag.Hold(player, t"Items.VmPistol", seed, tier, part);
  }

  private static func Items(player: ref<GameObject>) -> array<ref<gameItemData>> {
    let items: array<wref<gameItemData>>;
    let all: array<ref<gameItemData>>;
    GameInstance.GetTransactionSystem(GetGameInstance()).GetItemList(player, items);
    for item in items {
      ArrayPush(all, item);
    }
    return all;
  }

  // The game lists them the other way round.
  private static func Turn(player: ref<GameObject>) -> Void {
    let items = TandemVmTestVRecordTwins.Items(player);
    let turned: array<ref<gameItemData>>;
    let i = ArraySize(items) - 1;
    while i >= 0 {
      ArrayPush(turned, items[i]);
      i -= 1;
    }
    TandemVmSetNative(player, "inventory", ToVariant(turned));
  }

  private static func Gear(player: ref<GameObject>, id: ItemID) -> ref<VmTradeGear> {
    let data: ref<gameItemData> = GameInstance.GetTransactionSystem(GetGameInstance()).GetItemData(player, id);
    return data as VmTradeGear;
  }

  // What the record is told of the pistol named `seed`.
  private static func Said(seed: Uint32, tier: Int32, scoped: Bool) -> String {
    let part = scoped ? "part AttachmentSlots.Scope Items.VmOldScope 5; " : "";
    return s"3 item Items.VmPistol \(seed) x1; data Items.VmPistol \(seed); stat \(EnumInt(gamedataStatType.Quality))=\(tier); \(part)";
  }

  private static func Snap(record: ref<TandemVRecord>) -> String {
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(3);
    return TandemVmGetStr("snap");
  }

  private static func Check(record: ref<TandemVRecord>, player: ref<GameObject>, one: String, two: String, what: String) -> Void {
    let turns = 0;
    while turns < 2 {
      let snap = TandemVmTestVRecordTwins.Snap(record);
      TandemVmAssert(StrContains(snap, one), what + ": ours, in " + snap);
      TandemVmAssert(StrContains(snap, two), what + ": the other, in " + snap);
      TandemVmTestVRecordTwins.Turn(player);
      turns += 1;
    }
  }

  // Our gun, tier 4 with a scope; the partner's plain copy picked up.
  public static func TestOursWithAScopeAndAPlainCopy() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestVRecordTwins.Own(player, 71u, 4.0, t"Items.VmOldScope");
    TandemVmAssert(StrContains(TandemVmTestVRecordTwins.Snap(record), TandemVmTestVRecordTwins.Said(71u, 4, true)), "ours alone");
    TandemVmTestVRecordTwins.Own(player, 71u, 1.0, TDBID.None());
    TandemVmTestVRecordTwins.Turn(player); // the copy listed first
    TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 4, true), TandemVmTestVRecordTwins.Said(72u, 1, false), "a plain copy");
  }

  public static func TestOursPlainAndACopyWithAScope() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestVRecordTwins.Own(player, 71u, 1.0, TDBID.None());
    TandemVmTestVRecordTwins.Snap(record);
    TandemVmTestVRecordTwins.Own(player, 71u, 4.0, t"Items.VmOldScope");
    TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 1, false), TandemVmTestVRecordTwins.Said(72u, 4, true), "a better copy");
  }

  // Both gained: each its own tier and scope.
  public static func TestTwoGainedOfDifferentTiers() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestVRecordTwins.Snap(record);
    TandemVmTestVRecordTwins.Own(player, 71u, 2.0, TDBID.None());
    TandemVmTestVRecordTwins.Own(player, 71u, 4.0, t"Items.VmOldScope");
    TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 2, false), TandemVmTestVRecordTwins.Said(72u, 4, true), "two gained");
  }

  // Ours upgraded, then its scope taken out, with the copy beside it; then
  // sold: the copy keeps its name, ours is no more.
  public static func TestOursChangedAndSoldBesideACopy() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    let ours = TandemVmTestVRecordTwins.Own(player, 71u, 3.0, t"Items.VmOldScope");
    TandemVmTestVRecordTwins.Snap(record);
    TandemVmTestVRecordTwins.Own(player, 71u, 1.0, TDBID.None());
    let copy = TandemVmTestVRecordTwins.Said(72u, 1, false);
    TandemVmTestVRecordTwins.Gear(player, ours).vmTier = 5.0;
    TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 5, true), copy, "upgraded");
    TandemVmTestVRecordTwins.Gear(player, ours).vmPart = TDBID.None();
    TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 5, false), copy, "its scope out");
    GameInstance.GetTransactionSystem(GetGameInstance()).RemoveItem(player, ours, 1);
    let snap = TandemVmTestVRecordTwins.Snap(record);
    TandemVmAssert(StrContains(snap, copy) && !StrContains(snap, "Items.VmPistol 71"), "sold: the copy alone, in " + snap);
  }

  // At home, given as 71 and 72 (GiveItems) and loaded again and again: the
  // same two each time, nothing new to give or take.
  public static func TestHomeAgainAndAgain() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    TandemVmTestVRecordTwins.Own(player, 71u, 4.0, t"Items.VmOldScope");
    TandemVmTestVRecordTwins.Own(player, 72u, 1.0, TDBID.None());
    let loads = 0;
    while loads < 3 {
      let record = new TandemVRecord();
      record.VmTestStart();
      TandemVmTestVRecordTwins.Check(record, player, TandemVmTestVRecordTwins.Said(71u, 4, true), TandemVmTestVRecordTwins.Said(72u, 1, false), "loaded again");
      TandemVmTestVRecordTwins.Turn(player);
      loads += 1;
    }
  }

  // Two equal scopes in the pack (no category in the game's data, their type
  // says it): one to the record, which counts those on guns with them.
  public static func TestEqualModsAreCountedTogether() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let sight = new VmItemRecord();
    sight.vmType = new VmItemType();
    sight.vmType.vmType = gamedataItemType.Prt_ShortScope;
    TandemVmSet("record:Items.VmSight", sight);
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestTradeBag.Hold(player, t"Items.VmSight", 5u, 0.0, TDBID.None());
    TandemVmTestTradeBag.Hold(player, t"Items.VmSight", 5u, 0.0, TDBID.None());
    let snap = TandemVmTestVRecordTwins.Snap(record);
    TandemVmAssert(StrContains(snap, "3 item Items.VmSight 5 x1; ") && !StrContains(snap, "Items.VmSight 6"), "both under their one seed, in " + snap);
  }

  // Our gun held for a trade's table, its twin in the pack: two items still.
  public static func TestOneOnTheTableOneInThePack() -> Void {
    let player = TandemVmTestVRecordTwins.Scene();
    let record = new TandemVRecord();
    record.VmTestStart();
    TandemVmTestVRecordTwins.Own(player, 71u, 1.0, TDBID.None());
    TandemVmTestTradeBag.Say(4, t"Items.VmPistol", 71u, 1, 4.0, t"Items.VmOldScope");
    TandemVmSetStr("snap", "");
    record.VmTestSnapshot(1);
    let snap = TandemVmGetStr("snap");
    TandemVmAssert(StrContains(snap, "1 item Items.VmPistol 71 x1; "), "the pack's, in " + snap);
    TandemVmAssert(StrContains(snap, s"1 item Items.VmPistol 72 x1; data Items.VmPistol 72; stat \(EnumInt(gamedataStatType.Quality))=4; part AttachmentSlots.Scope Items.VmOldScope 5; "), "the table's, in " + snap);
  }
}
