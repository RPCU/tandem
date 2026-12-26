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

  // ---- test command (story helper [give]) ----

  // Every reward record of the game that has items: its copy has none, and
  // the same XP and eddies.
  public static func Report() -> Void {
    let items = 0;
    let right = 0;
    let all = TweakDBInterface.GetRecords(n"RewardBase");
    for each in all {
      if !TandemHelperPay.HasNoItems(each.GetID()) {
        items += 1;
        right += TandemHelperPay.CopyRight(each as RewardBase_Record) ? 1 : 0;
      }
    }
    TandemNative.Log(s"helper pay: \(ArraySize(all)) rewards, \(items) with items: \(right) copied without them, XP and eddies kept");
  }

  private static func CopyRight(record: ref<RewardBase_Record>) -> Bool {
    let copy = TweakDBInterface.GetRewardBaseRecord(TandemHelperPay.Of(record.GetID()));
    return IsDefined(copy) && copy.GetExperienceCount() == record.GetExperienceCount() && copy.GetCurrencyPackageCount() == record.GetCurrencyPackageCount() && Equals(copy.Name(), record.Name());
  }

  // The first with items and eddies, given as a helper's; `give` false: how
  // many of its first item our V holds.
  public static func Try(game: GameInstance, give: Bool) -> Void {
    for each in TweakDBInterface.GetRecords(n"RewardBase") {
      let record = each as RewardBase_Record;
      if IsDefined(record) && record.GetItemsCount() > 0 && record.GetCurrencyPackageCount() > 0 && record.GetExperienceCount() > 0 {
        let item = ItemID.FromTDBID(record.GetItemsItem(0).Item().GetID());
        let held = GameInstance.GetTransactionSystem(game).GetItemQuantity(GetPlayer(game), item);
        if give {
          RPGManager.GiveReward(game, TandemHelperPay.Of(record.GetID()));
        }
        TandemNative.Log(s"helper pay: \(give ? "gave" : "looked at") \(record.Name()): \(held) of its item held");
        return;
      }
    }
    TandemNative.Log("helper pay: no reward with items, XP and eddies");
  }
}
