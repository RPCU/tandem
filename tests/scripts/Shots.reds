// scripts/tandem/Shots.reds outside the game: a proxy's rounds told apart
// at their shot (Fire's mark against a proxy's own), and which collision is
// stopped (TandemShots.RoundKind, StopsRound; combat.md §13.230).

public class TandemVmTestShots {
  // Fire's mark makes a proxy's round one of the shots handed to us; any
  // other spread is the proxy's own; a round no proxy shot is neither.
  public static func TestRoundKind() -> Void {
    TandemVmEqualInt(TandemShots.RoundKind(true, TandemShots.RoundMark()), 1, "marked: handed to us");
    TandemVmEqualInt(TandemShots.RoundKind(true, 0.0), 2, "unmarked: the proxy's own");
    TandemVmEqualInt(TandemShots.RoundKind(true, TandemShots.RoundMark() * 2.0), 2, "another spread: the proxy's own");
    TandemVmEqualInt(TandemShots.RoundKind(false, TandemShots.RoundMark()), 0, "no proxy's: not ours to judge");
  }

  // Only a proxy's own round at our V is stopped, and only once a marked
  // round showed the mark reaches the rounds this session.
  public static func TestStopsRound() -> Void {
    TandemVmAssert(TandemShots.StopsRound(2, 1, true), "the proxy's own at our V, marks seen: stopped");
    TandemVmAssert(!TandemShots.StopsRound(2, 0, true), "no marked round seen yet: the window decides");
    TandemVmAssert(!TandemShots.StopsRound(2, 3, false), "not at our V: left as it was");
    TandemVmAssert(!TandemShots.StopsRound(1, 3, true), "a shot handed to us lands");
    TandemVmAssert(!TandemShots.StopsRound(0, 3, true), "no proxy's: left as it was");
  }

  // Our V's own round (its shooter no proxy, whatever its spread) at a
  // proxy: kind 0, its collision never stopped, before or after marked
  // rounds are seen (BaseBullet.OnCollision calls the game's own).
  public static func TestOurRoundAtAProxy() -> Void {
    let kinds: array<Int32>;
    ArrayPush(kinds, TandemShots.RoundKind(false, 0.0));
    ArrayPush(kinds, TandemShots.RoundKind(false, TandemShots.RoundMark()));
    ArrayPush(kinds, TandemShots.RoundKind(false, 0.5));
    for kind in kinds {
      TandemVmEqualInt(kind, 0, "our V's round: no proxy's");
      TandemVmAssert(!TandemShots.StopsRound(kind, 0, false), "at a proxy, no mark seen: it lands");
      TandemVmAssert(!TandemShots.StopsRound(kind, 5, false), "at a proxy, marks seen: it lands");
      TandemVmAssert(!TandemShots.StopsRound(kind, 5, true), "even at our V: left as it was");
    }
  }
}
