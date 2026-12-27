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

@replaceMethod(TandemHelperPay)
public static func Pays(player: ref<PlayerPuppet>, reward: TweakDBID) -> Bool {
  return TandemVmGetInt("worth") == 1;
}

public class VmHelperStory extends TandemStorySystem {
  public func Notice(key: String, opt a: String, opt b: String) -> Void {
    TandemVmSetStr("told", TandemVmGetStr("told") + key + " ");
  }
}

@addMethod(TandemStorySystem)
public func VmTestHelped(reward: TweakDBID) -> Void {
  this.OnReward(reward, 0u);
}

public abstract class VmStubsHelperPay {
  // carry::Pay::Helper: a quest our V had done.
  public static func TandemStory_CarryPay(questHash: Uint32, reward: TweakDBID) -> Int32 {
    return 2;
  }

  public static func TandemStory_OwnHostGave(reward: TweakDBID, now: Float) -> Void {}

  public static func RPGManager_GiveReward(gi: GameInstance, rewardID: TweakDBID, opt target: StatsObjectID, opt moneyMultiplier: Float) -> Void {}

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

  // A reward worth nothing (q001's, zero of each) is given without a word;
  // one that pays is told.
  public static func TestOnlyAPayIsTold() -> Void {
    VmScene.Reset();
    TandemVmSetStr("told", "");
    let story = new VmHelperStory();
    TandemVmSetInt("worth", 0);
    story.VmTestHelped(t"QuestRewards.VmMoney");
    TandemVmEqualStr(TandemVmGetStr("told"), "", "worth nothing: no word");
    TandemVmSetInt("worth", 1);
    story.VmTestHelped(t"QuestRewards.VmMoney");
    TandemVmEqualStr(TandemVmGetStr("told"), "Reward-Helped ", "a pay: told");
  }
}
