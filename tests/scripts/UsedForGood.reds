// What our V uses for good (scripts/tandem/UsedForGood.reds): counted where
// the game adds it, kept by a record that goes on, used once more at home as
// the game does.

public abstract class VmStubsUsedForGood {
  public static func TandemWorldOverlay_SnapUsed(which: Int32, kind: Int32, count: Int32) -> Void {
    if count > 0 {
      TandemVmSetStr("used", TandemVmGetStr("used") + s"\(which): \(kind) x\(count); ");
    }
  }

  public static func TandemWorldOverlay_FixUsed(kind: Int32) -> Int32 {
    return TandemVmGetInt(s"fixUsed:\(kind)");
  }

  // Core's answers (vrecord::EatFood).
  public static func TandemWorldOverlay_FoodIndex(counter: Int32, steps: Int32) -> Int32 {
    return Clamp(counter, 0, Max(steps - 1, 0));
  }

  public static func TandemWorldOverlay_FoodCounter(counter: Int32, steps: Int32) -> Int32 {
    return Min(Clamp(counter, 0, Max(steps - 1, 0)) + 1, Max(steps - 1, 0));
  }

  public static func StatsSystem_RemoveAllModifiers(objID: StatsObjectID, statType: gamedataStatType, opt removeSavedModifiers: Bool) -> Bool {
    TandemVmSetStr("saved", TandemVmGetStr("saved") + s"\(EnumInt(statType)) cleared; ");
    TandemVmSetInt("power", 0); // (VRecord.reds: the gun's PowerLevel)
    return true;
  }

  // The health food's list (final-2.51: 2, 3, 5, 7, 9).
  public static func TweakDBInterface_GetFloatArrayDefault(path: TweakDBID) -> array<Float> {
    return [2.0, 3.0, 5.0, 7.0, 9.0];
  }
}

// Our V with the save's own counter of the health food.
public class VmEater extends VmPlayer {
  public let vmHealthFoods: Float;

  public func GetPermanentFoodBonus(type: gamedataStatType) -> Float {
    return this.vmHealthFoods;
  }

  public func SetPermanentFoodBonus(type: gamedataStatType, value: Float) -> Void {
    this.vmHealthFoods = value;
  }
}

public class TandemVmTestUsedForGood {
  private static func Eater(foods: Float) -> ref<VmEater> {
    VmScene.Reset();
    let v = new VmEater();
    v.vmHealthFoods = foods;
    TandemVmPlace(v, EntityID.FromHash(9001ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    TandemVmSet("player", v);
    TandemVmSetStr("saved", "");
    TandemVmSetStr("used", "");
    return v;
  }

  // The hooks' notes reach the count once; a record's beginning starts it
  // again, a snapshot takes what was noted since the tick.
  public static func TestCountedOnce() -> Void {
    let v = TandemVmTestUsedForGood.Eater(0.0);
    let used = TandemUsedForGood.New();
    v.m_tandemUsedCarry = 1;
    used.Restart(v);
    used.Snap(1, v);
    TandemVmEqualStr(TandemVmGetStr("used"), "", "used before the record: its save holds it");
    v.m_tandemUsedCarry = 2;
    used.Take(v);
    used.Take(v);
    v.m_tandemUsedMemory = 1;
    used.Snap(1, v);
    TandemVmEqualStr(TandemVmGetStr("used"), "1: 0 x2; 1: 3 x1; ", "each once, the last one noted too");
    TandemVmEqualInt(v.m_tandemUsedCarry, 0, "nothing left on V");
  }

  // Two shards of the session at home: +2 each, and the next round reads
  // both as given.
  public static func TestShardsGivenOnce() -> Void {
    let v = TandemVmTestUsedForGood.Eater(0.0);
    let used = TandemUsedForGood.New();
    TandemVmSetInt("fixUsed:0", 2);
    used.Give(GetGameInstance(), v);
    let carry = EnumInt(gamedataStatType.CarryCapacity);
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(carry) +2; \(carry) +2; ", "as the game adds a shard's");
    used.Snap(3, v);
    TandemVmEqualStr(TandemVmGetStr("used"), "3: 0 x2; ", "read back as given");
    TandemVmSetInt("fixUsed:0", 0);
    used.Give(GetGameInstance(), v);
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(carry) +2; \(carry) +2; ", "nothing more once core asks for none");
  }

  // Three health foods of the session on a save that ate three: +7, then +9
  // with the counter at its last, then +9 again as the game does.
  public static func TestFoodsAreTheGamesNextSteps() -> Void {
    let v = TandemVmTestUsedForGood.Eater(3.0);
    let used = TandemUsedForGood.New();
    TandemVmSetInt("fixUsed:1", 3);
    used.Give(GetGameInstance(), v);
    let health = EnumInt(gamedataStatType.Health);
    let shown = EnumInt(gamedataStatType.HealthBonusBlackmarket);
    TandemVmEqualStr(TandemVmGetStr("saved"), s"\(health) +7; \(shown) cleared; \(shown) +9; \(health) +9; \(health) +9; ", "the fourth, the fifth and a sixth food");
    TandemVmEqualInt(Cast<Int32>(v.vmHealthFoods), 4, "the save's counter at its last");
    used.Snap(3, v);
    TandemVmEqualStr(TandemVmGetStr("used"), "3: 1 x3; ", "three given");
  }

  // The hook counts a carry shard's effect by its tag, and no other.
  public static func TestTheTagAlone() -> Void {
    let v = TandemVmTestUsedForGood.Eater(0.0);
    let type = gamedataStatusEffectType.Misc;
    let shard = new ApplyStatusEffectEvent();
    shard.staticData = VmScene.Record(t"Test.CarryShard", type, [n"CarryShard"]);
    let booster = new ApplyStatusEffectEvent();
    booster.staticData = VmScene.Record(t"Test.Booster", type, [n"CarryCapacityBooster"]);
    TandemUsedForGood.Note(v, booster);
    TandemVmEqualInt(v.m_tandemUsedCarry, 0, "a booster is no shard");
    TandemUsedForGood.Note(v, shard);
    TandemVmEqualInt(v.m_tandemUsedCarry, 1, "a shard");
  }
}
