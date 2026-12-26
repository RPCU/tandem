// What a join says of two games' mods (scripts/tandem/Mods.reds): that they
// differ and where the list is, and nothing for what no partner would notice.

public class TandemVmTestModsSaid {
  public static func TestWhatMatters() -> Void {
    // items, vehicles, characters, looks, gameplay, unknown, local, their sum
    TandemVmAssert(!TandemMods.Matters([0, 0, 0, 0, 0, 0, 3, 3]), "their own looks and sounds alone");
    TandemVmAssert(TandemMods.Matters([1, 0, 0, 0, 0, 0, 3, 4]), "new items too");
    TandemVmAssert(TandemMods.Matters([0, 0, 0, 0, 0, 2, 0, 2]), "mods we cannot sort");
    TandemVmAssert(!TandemMods.Matters([0, 0, 0, 0, 0, 0, 0, 0]), "none");
    let empty: array<Int32>;
    TandemVmAssert(!TandemMods.Matters(empty), "not compared");
  }
}
