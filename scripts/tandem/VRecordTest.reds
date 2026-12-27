// (test) Items as the trip home must carry them (progression.md, "The trip
// home"; scenario hostworld-leave), through tools/game.sh cmd test query:
//
//   test query vitem change   in the host's world: a weapon our V owned
//                             before the session upgraded once (the
//                             crafting system's UpgradeItemRequest); a
//                             handgun given, upgraded twice, a scope
//                             installed on it (ItemModificationSystem) and
//                             equipped in the second weapon slot; a
//                             crafting spec learnt. Answers "OLD_RECORD
//                             OLD_SEED NEW_RECORD NEW_SEED SPEC" (the
//                             requests are handled on the next frames;
//                             records by number, TDBID.ToNumber);
//                             none: no weapon of our own to upgrade
//   test query vitem state NUMBER SEED   that item as the game holds it:
//                             "quality Q plus P upgraded U level L parts
//                             SLOT=PART ... slot AREA:INDEX" (2 decimals;
//                             parts none, slot none); none: not held
//   test query vitem spec NUMBER   known or unknown
//   test query vitem kinds    up to three proficiencies our V can still
//                             gain XP in (not at their top level), of
//                             Level, StreetCred and the five skills, by
//                             name: "StreetCred CoolSkill ..."; none: all top
//   test query vitem xp [KIND...]   our V's XP of each as the record
//                             reads it (TandemVRecord.XpOf; default
//                             "Level StreetCred CoolSkill")
//   test query vitem earn N [KIND...]   N XP of each earned (AddExperience):
//                             queued
//   test query vitem buy      a perk and an attribute point given and
//                             spent (BuyNewPerk on the first open perk,
//                             BuyAttribute Strength): the perk's number
//   test query vitem dev      "perks N attributes M points P A"
//   test query vitem cash N   N eddies given: given
//   test query vitem capacity   our V's cyberware capacity as the record
//                             reads it (the Humanity stat, 2 decimals)
//   test query vitem shard N  N of cyberware capacity added for good, as
//                             the game's own shards add theirs (a saved
//                             modifier on V): given
//   test query vitem carry    our V's carry capacity (2 decimals), what is
//                             counted as used for good aside
//   test query vitem use KIND   something used for good the game's own way:
//                             `carry` (a carry shard's own effect on V),
//                             `health`, `stamina`, `memory` (a permanent
//                             food picked up, which V eats at once): used;
//                             `booster`: a carry booster's effect, which
//                             must count for nothing; none: no such effect
//   test query vitem foods    the save's counters of the three foods, then
//                             the health V has at most: "H S M MAX"
//   test query vitem stamps   what our save says of the records: "OWED
//                             TOOK" (TandemStorySystem's saved fields)
//   test query vitem took N   our save says it took session N's record
//                             (as the save written after the gains says),
//                             and the records are read again: how many wait
//   test query vitem storage [in|out|old|gun|held]   a storage screen's
//                             move between our V and the first remote player's
//                             puppet (any object with an inventory: the move's
//                             wrap asks only whether our world's storage is
//                             locked, Trade.reds): one crafting component
//                             given to our V and stored (in), taken back
//                             (out), one the storage had before asked for
//                             (old), our first weapon not equipped stored
//                             (gun): kept or moved; held: how many of the
//                             component our V has; none: no puppet
//   test query vitem locker   our V uses the nearest security locker
//                             within 10 m as its interaction would (the
//                             locker's own action, queued to its device
//                             state): deposit or retrieve; none: no locker
//   test query vitem weapons  how many weapons our V carries (equipped or
//                             not)
//   test query vitem waiting  how many records wait (this session's aside)
//   test query vitem aside    the co-op menu's "set aside" without its
//                             popup: how many records were renamed aside
//
// Nothing here is saved (a test game never saves); the trip home loads the
// test save, so what was done is gone with it unless the record brings it.

public abstract class TandemVRecordTest {
  // True: the command was one of ours.
  public static func Command(game: GameInstance, command: String) -> Bool {
    if !StrBeginsWith(command, "test query vitem ") {
      return false;
    }
    let asked = StrAfterFirst(command, "test query ");
    let words = StrSplit(asked, " ");
    let count = ArraySize(words);
    let player = GetPlayer(game);
    let value = "none";
    if IsDefined(player) && count >= 2 {
      let verb = words[1];
      if Equals(verb, "change") {
        value = TandemVRecordTest.Change(game, player);
      } else if Equals(verb, "state") && count >= 4 {
        value = TandemVRecordTest.State(game, player, words[2], words[3]);
      } else if Equals(verb, "spec") && count >= 3 {
        value = TandemVRecordTest.Spec(game, words[2]);
      } else if Equals(verb, "kinds") {
        value = TandemVRecordTest.Kinds(player);
      } else if Equals(verb, "xp") {
        let kinds = TandemVRecordTest.KindsNamed(words, 2);
        value = "";
        for kind in kinds {
          value += s"\(StrLen(value) > 0 ? " " : "")\(TandemVRecord.XpOf(player, kind))";
        }
      } else if Equals(verb, "earn") && count >= 3 {
        value = TandemVRecordTest.Earn(game, player, StringToInt(words[2]), TandemVRecordTest.KindsNamed(words, 3));
      } else if Equals(verb, "buy") {
        value = TandemVRecordTest.Buy(game, player);
      } else if Equals(verb, "dev") {
        value = TandemVRecordTest.Development(player);
      } else if Equals(verb, "cash") && count >= 3 {
        GameInstance.GetTransactionSystem(game).GiveItem(player, MarketSystem.Money(), StringToInt(words[2]));
        value = "given";
      } else {
        value = TandemVRecordTest.Own(game, player, words);
      }
    }
    TandemNative.Log(s"test query: \(asked) = \(value)");
    return true;
  }

  // Something used for good, the game's own way (the header's `use`).
  // script logic: a test command's table of names.
  private static func Use(game: GameInstance, player: ref<PlayerPuppet>, kind: String) -> String {
    if Equals(kind, "booster") {
      StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.CarryCapacityBooster");
      return "used";
    }
    if Equals(kind, "carry") {
      // The shard's effect, by its tag (its record has no name we know).
      let records = TweakDBInterface.GetRecords(n"StatusEffect");
      for record in records {
        let effect = record as StatusEffect_Record;
        if IsDefined(effect) && effect.GameplayTagsContains(n"CarryShard") {
          StatusEffectHelper.ApplyStatusEffect(player, effect.GetID());
          return "used";
        }
      }
      return "none";
    }
    let food = t"Items.PermanentHealthFood";
    if Equals(kind, "stamina") {
      food = t"Items.PermanentStaminaRegenFood";
    } else if Equals(kind, "memory") {
      food = t"Items.PermanentMemoryRegenFood";
    } else if !Equals(kind, "health") {
      return "none";
    }
    GameInstance.GetTransactionSystem(game).GiveItem(player, ItemID.FromTDBID(food), 1);
    return "used";
  }

  // capacity, shard N, stamps, took N (the header); none: no such verb.
  private static func Own(game: GameInstance, player: ref<PlayerPuppet>, words: array<String>) -> String {
    let verb = words[1];
    let stats = GameInstance.GetStatsSystem(game);
    let id = Cast<StatsObjectID>(player.GetEntityID());
    let story = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemStorySystem") as TandemStorySystem;
    if Equals(verb, "capacity") {
      return FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Humanity), 2);
    }
    if Equals(verb, "carry") {
      return FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.CarryCapacity), 2);
    }
    if Equals(verb, "foods") {
      let health = Cast<Int32>(player.GetPermanentFoodBonus(gamedataStatType.HealthBonusBlackmarket));
      let stamina = Cast<Int32>(player.GetPermanentFoodBonus(gamedataStatType.StaminaRegenBonusBlackmarket));
      let memory = Cast<Int32>(player.GetPermanentFoodBonus(gamedataStatType.MemoryRegenBonusBlackmarket));
      return s"\(health) \(stamina) \(memory) \(FloatToStringPrec(stats.GetStatValue(id, gamedataStatType.Health), 1))";
    }
    if Equals(verb, "use") && ArraySize(words) >= 3 {
      return TandemVRecordTest.Use(game, player, words[2]);
    }
    if Equals(verb, "shard") && ArraySize(words) >= 3 {
      stats.AddSavedModifier(id, RPGManager.CreateStatModifier(gamedataStatType.Humanity, gameStatModifierType.Additive, StringToFloat(words[2])));
      return "given";
    }
    if Equals(verb, "storage") {
      return TandemVRecordTest.Storage(game, player, ArraySize(words) >= 3 ? words[2] : "in");
    }
    if Equals(verb, "locker") {
      return TandemVRecordTest.Locker(game, player);
    }
    if Equals(verb, "weapons") {
      return s"\(TandemVRecordTest.Weapons(game, player))";
    }
    if !IsDefined(story) {
      return "none";
    }
    if Equals(verb, "stamps") {
      return s"\(story.RecordOwed()) \(story.RecordTook())";
    }
    if Equals(verb, "waiting") {
      return s"\(TandemWorldOverlay.RecordsWaiting())";
    }
    // The co-op menu's "set aside", without its popup: how many.
    if Equals(verb, "aside") {
      return s"\(TandemWorldOverlay.RecordsSetAside())";
    }
    if Equals(verb, "took") && ArraySize(words) >= 3 {
      // As the load of such a save tells it: a record's file goes by the
      // loaded save's word, not the running game's (vrecord::Taken).
      TandemWorldOverlay.HomeLoaded(EngineTime.ToFloat(GameInstance.GetSimTime(game)), true);
      story.RecordStamps(story.RecordOwed(), StringToUint64(words[2]));
      TandemWorldOverlay.RecordLoad();
      return s"\(TandemWorldOverlay.RecordsWaiting())";
    }
    return "none";
  }

  // As SecurityLockerControllerPS.ActionUseSecurityLocker (final.reds
  // (2.51):510766) builds the interaction's action: its state says which.
  private static func Locker(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let devices = TandemDevices.Get(game);
    let locker = IsDefined(devices) ? devices.NearestOf("locker", 10.0) as Device : null;
    let ps = IsDefined(locker) ? locker.GetDevicePS() as SecurityLockerControllerPS : null;
    if !IsDefined(ps) {
      return "none";
    }
    let action = new UseSecurityLocker();
    action.clearanceLevel = 2;
    action.SetProperties(ps.GetIsStoringPlayerEquipement());
    action.SetExecutor(player);
    action.SetUp(ps);
    action.AddDeviceName(ps.GetDeviceName());
    GameInstance.GetPersistencySystem(game).QueuePSDeviceEvent(action);
    return ps.GetIsStoringPlayerEquipement() ? "retrieve" : "deposit";
  }

  private static func Weapons(game: GameInstance, player: ref<PlayerPuppet>) -> Int32 {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(player, items);
    let count = 0;
    for data in items {
      if IsDefined(data) && RPGManager.IsItemWeapon(data.GetID()) {
        count += 1;
      }
    }
    return count;
  }

  private static func Storage(game: GameInstance, player: ref<PlayerPuppet>, what: String) -> String {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) {
      return "none";
    }
    let players = system.PuppetPlayers();
    if ArraySize(players) == 0 {
      return "none";
    }
    let puppet = system.PuppetOf(players[0]);
    if !IsDefined(puppet) {
      return "none";
    }
    let ts = GameInstance.GetTransactionSystem(game);
    let item = ItemID.FromTDBID(Equals(what, "old") ? t"Items.UncommonMaterial1" : t"Items.CommonMaterial1");
    if Equals(what, "held") {
      return s"\(ts.GetItemQuantity(player, item))";
    }
    if Equals(what, "gun") {
      item = TandemVRecordTest.SpareWeapon(game, player);
    } else if Equals(what, "in") {
      ts.GiveItem(player, item, 1);
    } else if Equals(what, "old") {
      ts.GiveItem(puppet, item, 1);
    }
    let taking = Equals(what, "out") || Equals(what, "old");
    let before = ts.GetItemQuantity(player, item);
    let screen = new VendorDataManager();
    if taking {
      screen.TransferItem(puppet, player, ts.GetItemData(puppet, item), 1);
    } else {
      screen.TransferItem(player, puppet, ts.GetItemData(player, item), 1);
    }
    return ts.GetItemQuantity(player, item) == before ? "kept" : "moved";
  }

  private static func SpareWeapon(game: GameInstance, player: ref<PlayerPuppet>) -> ItemID {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(game).GetItemList(player, items);
    let equipment = EquipmentSystem.GetInstance(player);
    for data in items {
      if IsDefined(data) && RPGManager.IsItemWeapon(data.GetID()) && !data.HasTag(n"Quest") && IsDefined(equipment) && !equipment.IsEquipped(player, data.GetID()) {
        return data.GetID();
      }
    }
    return ItemID.None();
  }

  // The proficiencies a V gains XP in, in the order `vitem kinds` picks them.
  private static func Candidates() -> array<gamedataProficiencyType> {
    return [gamedataProficiencyType.Level, gamedataProficiencyType.StreetCred, gamedataProficiencyType.StrengthSkill, gamedataProficiencyType.ReflexesSkill, gamedataProficiencyType.TechnicalAbilitySkill, gamedataProficiencyType.IntelligenceSkill, gamedataProficiencyType.CoolSkill];
  }

  private static func NameOf(kind: gamedataProficiencyType) -> String {
    return EnumValueToString("gamedataProficiencyType", Cast<Int64>(EnumInt(kind)));
  }

  // Up to three our V is not at the top of (the test save's V may be at the
  // level cap, 2026-11-29: its Level XP never rose).
  private static func Kinds(player: ref<PlayerPuppet>) -> String {
    let dev = PlayerDevelopmentSystem.GetInstance(player);
    let candidates = TandemVRecordTest.Candidates();
    let out = "";
    let picked = 0;
    for kind in candidates {
      if picked < 3 && !dev.IsProficiencyMaxLvl(player, kind) {
        out += s"\(picked > 0 ? " " : "")\(TandemVRecordTest.NameOf(kind))";
        picked += 1;
      }
    }
    return picked > 0 ? out : "none";
  }

  // The kinds named from words[from] on (none named: Level, StreetCred and
  // the Cool skill).
  private static func KindsNamed(words: array<String>, from: Int32) -> array<gamedataProficiencyType> {
    let out: array<gamedataProficiencyType>;
    let candidates = TandemVRecordTest.Candidates();
    let i = from;
    while i < ArraySize(words) {
      for kind in candidates {
        if Equals(TandemVRecordTest.NameOf(kind), words[i]) {
          ArrayPush(out, kind);
        }
      }
      i += 1;
    }
    if ArraySize(out) == 0 {
      out = [gamedataProficiencyType.Level, gamedataProficiencyType.StreetCred, gamedataProficiencyType.CoolSkill];
    }
    return out;
  }

  // N XP of each kind, the game's own way (the development system's
  // requests).
  private static func Earn(game: GameInstance, player: ref<PlayerPuppet>, amount: Int32, kinds: array<gamedataProficiencyType>) -> String {
    let dev = GameInstance.GetScriptableSystemsContainer(game).Get(n"PlayerDevelopmentSystem");
    for kind in kinds {
      let earn = new AddExperience();
      earn.Set(player, amount, kind, false);
      dev.QueueRequest(earn);
    }
    return "queued";
  }

  // A perk point and an attribute point as a reward gives them
  // (AddDevelopmentPoints), spent at once the way the perk screen does
  // (BuyNewPerk, BuyAttribute): the first perk open to our V that it has
  // not bought, and Strength. Answers "PERK" (its gamedataNewPerkType
  // number; none: no perk open).
  private static func Buy(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let data = PlayerDevelopmentSystem.GetData(player);
    let dev = GameInstance.GetScriptableSystemsContainer(game).Get(n"PlayerDevelopmentSystem");
    if !IsDefined(data) || !IsDefined(dev) {
      return "none";
    }
    data.AddDevelopmentPoints(1, gamedataDevelopmentPointType.Primary);
    data.AddDevelopmentPoints(1, gamedataDevelopmentPointType.Attribute);
    let attribute = new BuyAttribute();
    attribute.Set(player, gamedataStatType.Strength);
    dev.QueueRequest(attribute);
    let i = 0;
    let perks = EnumInt(gamedataNewPerkType.Count);
    while i < perks {
      let perk = IntEnum<gamedataNewPerkType>(i);
      if data.IsNewPerkUnlocked(perk) && data.IsNewPerkBought(perk) == 0 {
        let buy = new BuyNewPerk();
        buy.Set(player, perk);
        dev.QueueRequest(buy);
        return s"\(i)";
      }
      i += 1;
    }
    return "none";
  }

  // "perks N attributes M points P A": the perk levels bought, the
  // attribute points, the unspent perk and attribute points.
  private static func Development(player: ref<PlayerPuppet>) -> String {
    let data = PlayerDevelopmentSystem.GetData(player);
    if !IsDefined(data) {
      return "none";
    }
    let levels = 0;
    let i = 0;
    let perks = EnumInt(gamedataNewPerkType.Count);
    while i < perks {
      levels += data.IsNewPerkBought(IntEnum<gamedataNewPerkType>(i));
      i += 1;
    }
    let points = 0;
    let attributes = data.GetAttributes();
    for attribute in attributes {
      points += attribute.value;
    }
    return s"perks \(levels) attributes \(points) points \(data.GetDevPoints(gamedataDevelopmentPointType.Primary)) \(data.GetDevPoints(gamedataDevelopmentPointType.Attribute))";
  }

  private static func Change(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let transactions = GameInstance.GetTransactionSystem(game);
    let crafting = CraftingSystem.GetInstance(game);
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    let old = ItemID.None();
    for item in items {
      if IsDefined(item) {
        let id = item.GetID();
        if RPGManager.IsItemWeapon(id) && Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) && !RPGManager.IsItemIconic(item) {
          old = id;
          break;
        }
      }
    }
    if !ItemID.IsValid(old) {
      return "none";
    }
    let upgrade = new UpgradeItemRequest();
    upgrade.owner = player;
    upgrade.itemID = old;
    crafting.QueueRequest(upgrade);
    // The new handgun, a seed of its own.
    let record = t"Items.Preset_Lexington_Default";
    let seed = Cast<Uint32>(RandRange(1000, 900000));
    let gun = ItemID.CreateFromSeedWithOffset(record, seed, 0);
    transactions.GiveItem(player, gun, 1);
    let times = 0;
    while times < 2 {
      let again = new UpgradeItemRequest();
      again.owner = player;
      again.itemID = gun;
      crafting.QueueRequest(again);
      times += 1;
    }
    // A scope, installed in the first of the gun's slots that takes it; when
    // none takes it (2026-11-29: "fitted no slot" on the Lexington, five runs
    // of five), the first part our V holds that one of its slots takes.
    let scope = ItemID.FromTDBID(t"Items.w_att_scope_short_01");
    transactions.GiveItem(player, scope, 1);
    let slots: array<TweakDBID>;
    transactions.GetAvailableSlotsOnItem(player, gun, slots);
    let part = ItemID.None();
    let partSlot = TDBID.None();
    let slotNames = "";
    for slot in slots {
      slotNames += s" \(TandemNames.Of(slot))";
      let fits: array<ItemID>;
      transactions.GetItemsInstallableInSlot(player, gun, slot, fits);
      for fit in fits {
        let isScope = ItemID.GetTDBID(fit) == t"Items.w_att_scope_short_01";
        let partIsScope = ItemID.IsValid(part) && ItemID.GetTDBID(part) == t"Items.w_att_scope_short_01";
        if !partIsScope && (isScope || !ItemID.IsValid(part)) {
          part = fit;
          partSlot = slot;
        }
      }
    }
    let installed = ItemID.IsValid(part);
    if installed {
      let install = new InstallItemPart();
      install.Set(player, gun, part, partSlot);
      GameInstance.GetScriptableSystemsContainer(game).Get(n"ItemModificationSystem").QueueRequest(install);
    }
    let equip = new EquipRequest();
    equip.owner = player;
    equip.itemID = gun;
    equip.slotIndex = 1;
    equip.addToInventory = false;
    EquipmentSystem.GetInstance(player).QueueRequest(equip);
    // A crafting spec our V does not know yet.
    let spec = TDBID.None();
    let book = crafting.GetPlayerCraftBook();
    let candidates = [t"Items.Preset_Unity_Default", t"Items.Preset_Nue_Default", t"Items.Preset_Kenshin_Default", t"Items.Preset_Liberty_Default"];
    for candidate in candidates {
      if !TDBID.IsValid(spec) && IsDefined(book) && !book.KnowsRecipe(candidate) {
        spec = candidate;
      }
    }
    if TDBID.IsValid(spec) {
      let learn = new AddRecipeRequest();
      learn.owner = player;
      learn.amount = 1;
      learn.recipe = spec;
      crafting.QueueRequest(learn);
    }
    if !installed {
      TandemNative.Log(s"test vitem: the scope fitted no slot, nor any part of ours (the gun's slots:\(slotNames))");
    } else if ItemID.GetTDBID(part) == t"Items.w_att_scope_short_01" {
      TandemNative.Log("test vitem: the scope installed");
    } else {
      TandemNative.Log(s"test vitem: a part installed (\(TandemNames.Of(ItemID.GetTDBID(part))) in \(TandemNames.Of(partSlot)); the scope fitted no slot)");
    }
    return s"\(TandemVRecordTest.Number(ItemID.GetTDBID(old))) \(ItemID.GetRngSeed(old)) \(TandemVRecordTest.Number(record)) \(seed) \(TDBID.IsValid(spec) ? TandemVRecordTest.Number(spec) : "none")";
  }

  // A record as the answers give it: its number (TDBID.ToNumber).
  private static func Number(record: TweakDBID) -> String {
    return s"\(TDBID.ToNumber(record))";
  }

  // Our item of that record number and seed.
  private static func Is(id: ItemID, record: String, seed: String) -> Bool {
    return Equals(TandemVRecordTest.Number(ItemID.GetTDBID(id)), record) && Equals(s"\(ItemID.GetRngSeed(id))", seed);
  }

  private static func Spec(game: GameInstance, record: String) -> String {
    let crafting = CraftingSystem.GetInstance(game);
    let book = IsDefined(crafting) ? crafting.GetPlayerCraftBook() : null;
    if IsDefined(book) {
      let recipes = book.TandemKnownRecipes();
      for recipe in recipes {
        if Equals(TandemVRecordTest.Number(recipe), record) {
          return "known";
        }
      }
    }
    return "unknown";
  }

  private static func State(game: GameInstance, player: ref<PlayerPuppet>, record: String, seed: String) -> String {
    let transactions = GameInstance.GetTransactionSystem(game);
    let items: array<wref<gameItemData>>;
    transactions.GetItemList(player, items);
    let data: wref<gameItemData>;
    for item in items {
      if IsDefined(item) && !IsDefined(data) {
        let id = item.GetID();
        if TandemVRecordTest.Is(id, record, seed) {
          data = item;
        }
      }
    }
    if !IsDefined(data) {
      return "none";
    }
    let value = s"quality \(FloatToStringPrec(data.GetStatValueByType(gamedataStatType.Quality), 2)) plus \(FloatToStringPrec(data.GetStatValueByType(gamedataStatType.IsItemPlus), 2)) upgraded \(FloatToStringPrec(data.GetStatValueByType(gamedataStatType.WasItemUpgraded), 2)) level \(FloatToStringPrec(data.GetStatValueByType(gamedataStatType.ItemLevel), 2)) parts";
    let slots: array<TweakDBID>;
    data.GetUsedSlotsOnItem(slots);
    let parts = 0;
    for slot in slots {
      if data.HasPartInSlot(slot) {
        let part: InnerItemData; // assigned on every path
        data.GetItemPart(part, slot);
        let partId = InnerItemData.GetItemID(part);
        value += s" \(TandemNames.Of(slot))=\(TandemNames.Of(ItemID.GetTDBID(partId)))";
        parts += 1;
      }
    }
    if parts == 0 {
      value += " none";
    }
    let where = "none";
    let system = EquipmentSystem.GetInstance(player);
    let equipment = IsDefined(system) ? system.GetPlayerData(player) : null;
    if IsDefined(equipment) {
      let areas = equipment.TandemEquipAreas();
      for area in areas {
        let equipSlots = area.equipSlots;
        let index = 0;
        let size = ArraySize(equipSlots);
        while index < size {
          let id = equipSlots[index].itemID;
          if ItemID.IsValid(id) && TandemVRecordTest.Is(id, record, seed) {
            where = s"\(EnumInt(area.areaType)):\(index)";
          }
          index += 1;
        }
      }
    }
    return value + s" slot \(where)";
  }
}
