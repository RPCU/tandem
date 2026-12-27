// A partner's standing car pushed by ours (scripts/tandem/VehicleMoves.reds,
// Shove and Nudged; vehicle-combat.md, "Two players' cars").
public abstract class VmStubsShoves {
  public static func TandemWheels_Hold(vehicle: ref<Entity>, on: Bool) -> Bool {
    TandemVmSetInt("vmHolds", TandemVmGetInt("vmHolds") + (on ? 1 : 100));
    return true;
  }
}

public class VmShoveMoves extends TandemVehicleMoves {
  public func RideParent(now: Float) -> EntityID {
    return EntityID.FromHash(Cast<Uint64>(TandemVmGetInt("vmRidden")));
  }
}

public class TandemVmTestShoves {
  private static func Standing() -> ref<TandemVehicleMoves> {
    VmScene.Reset();
    TandemVmSetInt("vmHolds", 0);
    TandemVmSetInt("vmRidden", 0);
    let moves = new VmShoveMoves();
    moves.system = VmTandemSystem.Register();
    let moved = new TandemMoved();
    moved.body = EntityID.FromHash(9600ul);
    moved.held = true;
    moved.rested = true;
    ArrayPush(moves.m_movers, moved);
    ArrayPush(moves.m_held, moved);
    VmScene.Car(9600ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    return moves;
  }

  private static func Car() -> ref<VmCar> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9600ul)) as VmCar;
  }

  // One that stands is let out of our hold and pushed, once; one that drives,
  // or that our V rides in, is not.
  public static func TestAStandingCarIsLetGoAndPushed() -> Void {
    let push = new Vector4(3.0, 0.0, 0.0, 1.0);
    let moves = TandemVmTestShoves.Standing();
    moves.Shove(TandemVmTestShoves.Car(), push);
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 100, "out of our hold");
    TandemVmEqualInt(TandemVmTestShoves.Car().vmWoken, 1, "awake for the push");
    TandemVmAssert(moves.m_movers[0].shovedAt > 0.0 && !moves.m_movers[0].held, "noted");
    moves.Shove(TandemVmTestShoves.Car(), push);
    TandemVmEqualInt(TandemVmTestShoves.Car().vmWoken, 1, "once");
    moves = TandemVmTestShoves.Standing();
    moves.m_movers[0].rested = false;
    moves.Shove(TandemVmTestShoves.Car(), push);
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "one that drives: its stream's");
    moves = TandemVmTestShoves.Standing();
    TandemVmSetInt("vmRidden", 9600);
    moves.Shove(TandemVmTestShoves.Car(), push);
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "our V rides in it: not");
  }

  // Its own physics' for 0.8 s, then from where the push left it to its
  // owner's word, never faster than it was pushed, and its owner's from then on.
  public static func TestAPushedCarIsLedBack() -> Void {
    let moves = TandemVmTestShoves.Standing();
    let moved = moves.m_movers[0];
    let said = new Vector4(10.0, 5.0, 0.0, 1.0);
    let pushed = new Vector4(11.5, 5.0, 0.0, 1.0);
    let at = moves.Nudged(moved, pushed, said, 100.0);
    TandemVmAssert(at.X == 10.0 && at.W == 1.0, "never pushed: its owner's word");
    moved.shovedAt = 100.0;
    at = moves.Nudged(moved, pushed, said, 100.5);
    TandemVmAssert(at.W == 0.0, "its physics' own");
    at = moves.Nudged(moved, pushed, said, 100.81);
    TandemVmAssert(AbsF(at.X - 11.5) < 0.01, "led back from where the push left it");
    let last = at.X;
    let worst = 0.0;
    let now = 100.84;
    while now < 101.5 {
      at = moves.Nudged(moved, new Vector4(last, 5.0, 0.0, 1.0), said, now);
      TandemVmAssert(at.X <= last + 0.001, "toward it, never away");
      worst = MaxF(worst, (last - at.X) / 0.03);
      last = at.X;
      now += 0.03;
    }
    TandemVmAssert(worst < 3.5, "1.5 m gently");
    at = moves.Nudged(moved, new Vector4(last, 5.0, 0.0, 1.0), said, 101.6);
    TandemVmAssert(at.X == 10.0 && moved.shovedAt == 0.0, "there, and done");
    // Its owner's game moved it as far by then: nothing to lead back.
    moved.shovedAt = 200.0;
    moved.shovedOff = new Vector4(0.0, 0.0, 0.0, 0.0);
    at = moves.Nudged(moved, pushed, pushed, 201.0);
    TandemVmAssert(at.X == 11.5, "both pushed alike: no way back");
  }
}
