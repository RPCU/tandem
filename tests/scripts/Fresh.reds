// Every test starts on a VM no test has touched (redscript-sh builds it once
// and gives each test's process its copy). Two tests that each look for what
// the other leaves, so one of them comes second in any order: a clock moved,
// the stubs' cells, our system, an object.
// (Seen to fail with every test in one process, 2026-12-24.)

public class TandemVmTestFresh {
  private static func CleanThenDirty() -> Void {
    let game = GetGameInstance();
    TandemVmEqualInt(TandemVmGetInt("fresh.left"), 0, "a cell left over");
    TandemVmEqualStr(TandemVmGetStr("fresh.said"), "", "a text left over");
    TandemVmAssert(!IsDefined(TandemVmGet("system:TandemSystem")), "our system left over");
    TandemVmAssert(TandemClock.World(game) < 70000.0, "the clock left where a test put it");
    TandemVmAssert(!IsDefined(TandemVmGet("fresh.object")), "an object left over");
    TandemVmSetInt("fresh.left", 1);
    TandemVmSetStr("fresh.said", "left");
    VmTandemSystem.Register();
    TandemVmSetTime(75000.0);
    TandemVmSet("fresh.object", new TandemHarshCount());
  }

  public static func TestOnAFreshVm() -> Void {
    TandemVmTestFresh.CleanThenDirty();
  }

  public static func TestOnAFreshVmToo() -> Void {
    TandemVmTestFresh.CleanThenDirty();
  }
}
