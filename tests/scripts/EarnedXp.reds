// `test query xp` (scripts/tandem/TestQuery.reds TandemEarned): all our V ever
// earned, across a level-up, which starts the level's own count again at 0.

public abstract class VmStubsEarnedXp {
  // What level N takes: 100 times N.
  public static func StatsDataSystem_GetValueFromCurve(curveSetName: CName, value: Float, column: CName, difficulty: gameDifficulty) -> Float {
    return value * 100.0;
  }
}

@replaceMethod(PlayerDevelopmentData)
private final const func GetProficiencyExpCurveNames(type: gamedataProficiencyType, out curvName: CName, out colName: CName) -> Void {
  curvName = n"curves";
  colName = n"column";
}

@addMethod(PlayerDevelopmentData)
public func VmTestAt(level: Int32, exp: Int32) -> Int32 {
  this.m_owner = GetPlayer(GetGameInstance());
  ArrayClear(this.m_proficiencies);
  let growth: SProficiency;
  growth.type = gamedataProficiencyType.Level;
  growth.currentLevel = level;
  growth.currentExp = exp;
  ArrayPush(this.m_proficiencies, growth);
  return this.TandemEarned(gamedataProficiencyType.Level);
}

public class TandemVmTestEarnedXp {
  public static func TestAcrossALevel() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let growth = new PlayerDevelopmentData();
    TandemVmEqualInt(growth.VmTestAt(1, 30), 30, "in the first level");
    // Level 2 takes 200, level 3 300: 50 short of level 3, then 60 more.
    TandemVmEqualInt(growth.VmTestAt(2, 250), 450, "just before a level");
    TandemVmEqualInt(growth.VmTestAt(3, 10), 510, "60 more: past it");
  }
}
