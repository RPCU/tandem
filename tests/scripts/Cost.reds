// What a busy street costs our scripts, counted (docs/architecture/
// script-bench.md, "The cost of a tick"): tools/scripts-cost.py runs these
// and compares each section's count with tests/scripts/cost.tsv. A TestCost*
// test is counted from its start; TandemVmCostStep ends a step (a round).

native func TandemVmCostStep() -> Void

public abstract class VmStubsCost {
  public static func TandemNative_PerfMark(section: Int32) -> Void {}
  public static func TandemNative_PerfNote(note: Int32, value: Int32) -> Void {}
}

public class TandemVmTestCost {
  // The host's NPC share: 150 NPCs within 100 m, spread over the street, a
  // partner's V 20 m off; 40 rounds (4 s), the first ones admitting them.
  // The rounds before the count: everyone admitted, their looks said.
  public static func TestCostNpcShare() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("scaling", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let i = 0;
    while i < 150 {
      let ring = Cast<Float>(i % 15) * 6.0 + 4.0;
      let along = Cast<Float>(i / 15) * 8.0 - 36.0;
      VmScene.Npc(20000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(ring, along, 0.0, 1.0));
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let now = 1.0;
    let round = 0;
    while round < 40 {
      npcs.VmTestShare(now);
      TandemVmCostStep();
      now += 0.1;
      round += 1;
    }
  }
}
