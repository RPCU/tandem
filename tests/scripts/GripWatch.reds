// scripts/tandem/GripWatch.reds outside the game: how far a gun's muzzle may
// be from the hand that holds it, against the readings of 2026-12-23 and 24.
public class TandemVmTestGripWatch {
  // Held right: Lexington 0.255 m, Overture 0.357 m (over the old 0.35 m for
  // both), another long pistol 0.383 m at most. Off: the Lexington leaning
  // out of a car, 0.44 m.
  public static func TestEachGunHasItsOwnReach() -> Void {
    let watch = new TandemGripWatch();
    let most = 0.45;
    let lexington = TandemGripWatch.Limit(watch.LengthOf(t"Items.Preset_Lexington_Default", 0.178), most);
    let overture = TandemGripWatch.Limit(watch.LengthOf(t"Items.Preset_Overture_Default", 0.282), most);
    TandemVmAssert(lexington > 0.275 && lexington < 0.44, s"a Lexington's reach, \(lexington) m");
    TandemVmAssert(overture > 0.383 && overture <= most, s"an Overture's reach, \(overture) m");
  }

  // The mesh moved off the root: the length read then is not the gun's.
  public static func TestTheShortestLengthIsTheGuns() -> Void {
    let watch = new TandemGripWatch();
    watch.LengthOf(t"Items.Preset_Lexington_Default", 0.178);
    let moved = watch.LengthOf(t"Items.Preset_Lexington_Default", 0.42);
    TandemVmAssert(moved < 0.2, s"its length stays, \(moved) m");
    // Read moved first: its kind's most still catches 0.46 m.
    let first = TandemGripWatch.Limit(watch.LengthOf(t"Items.Preset_Unity_Default", 0.42), 0.45);
    TandemVmAssert(first <= 0.45, s"never over its kind's most, \(first) m");
    // A muzzle not placed yet (at the root) is no length.
    TandemVmAssert(watch.LengthOf(t"Items.Preset_Ajax_Default", 0.0) == 0.0, "no length from an unplaced muzzle");
    TandemVmAssert(TandemGripWatch.Limit(0.0, 1.0) == 1.0, "its kind's most until its length is known");
  }
}
