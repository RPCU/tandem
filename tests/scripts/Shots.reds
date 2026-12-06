// scripts/tandem/Shots.reds outside the game: a proxy's own shots are
// dropped at AIWeapon.Fire, and the `shot rounds` state holds once its own
// ranged hits reach our V all the same (TandemShots.OwnHitsUnseenBy;
// combat.md §13.230).

public class TandemVmTestShots {
  // Fewer than OwnHitsUnseen() own hits: no state; that many or more: held.
  public static func TestOwnHitsUnseen() -> Void {
    TandemVmAssert(!TandemShots.OwnHitsUnseenBy(0), "none: no state");
    TandemVmAssert(!TandemShots.OwnHitsUnseenBy(TandemShots.OwnHitsUnseen() - 1), "fewer: no state");
    TandemVmAssert(TandemShots.OwnHitsUnseenBy(TandemShots.OwnHitsUnseen()), "that many: the state");
    TandemVmAssert(TandemShots.OwnHitsUnseenBy(40), "more: the state");
  }
}
