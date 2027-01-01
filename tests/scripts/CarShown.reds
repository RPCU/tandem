// scripts/tandem/CarShown.reds outside the game: whose doing a change of a
// car's word is.
public abstract class TandemVmTestCarShown {
  public static func TestWhoSaysWhat() -> Void {
    TandemVmEqualInt(TandemCarShown.Says(1, 0, 0, 3), 1, "our V opens a trunk");
    TandemVmEqualInt(TandemCarShown.Says(0, 1, 5, 3), 4, "it shuts it, the driver's lights stay");
    TandemVmEqualInt(TandemCarShown.Says(4, 0, 0, 3), 0, "lights of a car we do not drive: not ours to say");
    TandemVmEqualInt(TandemCarShown.Says(68, 4, 5, 2303), 69, "we drive and honk, the trunk somebody opened stays open");
    TandemVmEqualInt(TandemCarShown.Says(4, 4, 6, 2303), 6, "nothing changed here");
    TandemVmEqualInt(TandemCarShown.Says(256, 0, 4, 259), 260, "our V leans out: its window");
    TandemVmEqualInt(TandemCarShown.Says(512, 0, 4, 259), 4, "another seat's: its own V's to say");
  }
}
