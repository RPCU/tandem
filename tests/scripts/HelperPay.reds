// What a helper is given of a reward (HelperPay.reds). Records are the
// game's: which have items, and whether a copy takes, are the test's words.

@replaceMethod(TandemHelperPay)
private static func HasNoItems(reward: TweakDBID) -> Bool {
  return reward == t"QuestRewards.VmMoney" || (reward == t"QuestRewards.VmGun.tandemHelper" && TandemVmGetInt("copied") == 1);
}

@replaceMethod(TandemHelperPay)
private static func Copy(reward: TweakDBID, copy: TweakDBID) -> Void {
  TandemVmSetInt("copied", TandemVmGetInt("copy takes"));
}

public abstract class VmStubsHelperPay {
  public static func TweakDBInterface_GetRewardBaseRecord(path: TweakDBID) -> ref<RewardBase_Record> {
    return null;
  }
}

public class TandemVmTestHelperPay {
  public static func TestItemsAreNeverGiven() -> Void {
    VmScene.Reset();
    TandemVmSetInt("copied", 0);
    TandemVmSetInt("copy takes", 1);
    TandemVmAssert(TandemHelperPay.Of(t"QuestRewards.VmMoney") == t"QuestRewards.VmMoney", "no items: the reward itself");
    TandemVmAssert(TandemHelperPay.Of(t"QuestRewards.VmGun") == t"QuestRewards.VmGun.tandemHelper", "items: its copy without them");
    TandemVmSetInt("copied", 0);
    TandemVmSetInt("copy takes", 0);
    TandemVmAssert(!TDBID.IsValid(TandemHelperPay.Of(t"QuestRewards.VmGun")), "no copy: nothing, never the items");
  }
}
