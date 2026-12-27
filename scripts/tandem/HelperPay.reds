// What a quest's reward pays a guest who had done that quest at home: its XP
// and eddies, by the game's own rules, and none of its items
// (docs/architecture/quest-carryover.md, "Helping with a quest done").

public abstract class TandemHelperPay {
  // The reward to give: `reward` itself when it holds no item, else a copy of
  // its record without them, made once a game run. None when that copy did
  // not take: an item twice is worse than no pay.
  public static func Of(reward: TweakDBID) -> TweakDBID {
    if TandemHelperPay.HasNoItems(reward) {
      return reward;
    }
    let copy = reward + t".tandemHelper";
    if !IsDefined(TweakDBInterface.GetRewardBaseRecord(copy)) {
      TandemHelperPay.Copy(reward, copy);
    }
    return TandemHelperPay.HasNoItems(copy) ? copy : TDBID.None();
  }

  // An unknown record is not one without items.
  private static func HasNoItems(reward: TweakDBID) -> Bool {
    let record = TweakDBInterface.GetRewardBaseRecord(reward);
    return IsDefined(record) && record.GetItemsCount() == 0 && record.GetRecipesCount() == 0;
  }

  private static func Copy(reward: TweakDBID, copy: TweakDBID) -> Void {
    let none: array<TweakDBID>;
    TweakDBManager.CloneRecord(copy, reward);
    TweakDBManager.SetFlat(copy + t".items", ToVariant(none));
    TweakDBManager.SetFlat(copy + t".recipes", ToVariant(none));
    TweakDBManager.UpdateRecord(copy);
  }

  // Whether it is worth any XP or eddies to our V, counted as the game's own
  // GiveReward counts it: 175 of the game's 1208 rewards are not (q001's,
  // zero of each), and a helper is not told of a pay that is none.
  public static func Pays(player: ref<PlayerPuppet>, reward: TweakDBID) -> Bool {
    let record = TweakDBInterface.GetRewardBaseRecord(reward);
    if !IsDefined(record) || !IsDefined(player) {
      return false;
    }
    let points: array<wref<XPPoints_Record>>;
    record.Experience(points);
    for each in points {
      let mods: array<wref<StatModifier_Record>>;
      ArrayClear(mods);
      each.QuantityModifiers(mods);
      if TandemHelperPay.Worth(player, mods) >= 1.0 {
        return true;
      }
    }
    let currencies: array<wref<CurrencyReward_Record>>;
    record.CurrencyPackage(currencies);
    for each in currencies {
      let mods: array<wref<StatModifier_Record>>;
      ArrayClear(mods);
      each.QuantityModifiers(mods);
      if TandemHelperPay.Worth(player, mods) >= 1.0 {
        return true;
      }
    }
    return false;
  }

  private static func Worth(player: ref<PlayerPuppet>, mods: array<wref<StatModifier_Record>>) -> Float {
    return RPGManager.CalculateStatModifiers(mods, player.GetGame(), player, Cast<StatsObjectID>(player.GetEntityID()));
  }

  // ---- test commands (story helper …) ----

  // "": every reward of the game with items (three, 2.51): its copy has none,
  // the same XP and eddies, and the original has its items still. "own R":
  // R given as a helper's. "copy R": a copy of R given, whatever it holds.
  // "item copy|itself|held": the first with an item, given as a helper's or
  // as it is; how many of the item our V holds.
  public static func Command(game: GameInstance, what: String) -> Void {
    if StrLen(what) == 0 {
      TandemHelperPay.Report();
    } else if StrBeginsWith(what, "item ") {
      TandemHelperPay.Item(game, StrAfterFirst(what, " "));
    } else {
      let name = StrAfterFirst(what, " ");
      let reward = TDBID.Create(name);
      let given = TandemHelperPay.Of(reward);
      if Equals(StrBeforeFirst(what, " "), "copy") {
        given = reward + t".tandemHelperTest";
        TandemHelperPay.Copy(reward, given);
      }
      let pays = TandemHelperPay.Pays(GetPlayer(game), given);
      RPGManager.GiveReward(game, given);
      TandemNative.Log(s"helper pay: gave \(name), \(given == reward ? "itself" : "a copy"), \(pays ? "worth something" : "worth nothing")");
    }
  }

  private static func Report() -> Void {
    let items = 0;
    let right = 0;
    let all = TweakDBInterface.GetRecords(n"RewardBase");
    for each in all {
      if !TandemHelperPay.HasNoItems(each.GetID()) {
        items += 1;
        right += TandemHelperPay.CopyRight(each as RewardBase_Record) ? 1 : 0;
      }
    }
    TandemNative.Log(s"helper pay: \(ArraySize(all)) rewards, \(items) with items: \(right) copied without them, XP and eddies kept, the originals whole");
  }

  private static func CopyRight(record: ref<RewardBase_Record>) -> Bool {
    let copy = TweakDBInterface.GetRewardBaseRecord(TandemHelperPay.Of(record.GetID()));
    return IsDefined(copy) && copy.GetExperienceCount() == record.GetExperienceCount() && copy.GetCurrencyPackageCount() == record.GetCurrencyPackageCount() && Equals(copy.Name(), record.Name())
      && !TandemHelperPay.HasNoItems(record.GetID());
  }

  private static func Item(game: GameInstance, how: String) -> Void {
    for each in TweakDBInterface.GetRecords(n"RewardBase") {
      let record = each as RewardBase_Record;
      if IsDefined(record) && record.GetItemsCount() > 0 {
        let item = ItemID.FromTDBID(record.GetItemsItem(0).Item().GetID());
        if Equals(how, "copy") {
          RPGManager.GiveReward(game, TandemHelperPay.Of(record.GetID()));
        } else if Equals(how, "itself") {
          RPGManager.GiveReward(game, record.GetID());
        }
        TandemNative.Log(s"helper pay: \(record.Name()) \(how): \(GameInstance.GetTransactionSystem(game).GetItemQuantity(GetPlayer(game), item)) of its item held");
        return;
      }
    }
    TandemNative.Log("helper pay: no reward with an item");
  }
}
