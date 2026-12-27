// A partner's car, or bike, our car runs into (scripts/tandem/VehicleMoves.reds,
// Ramming; vehicle-combat.md, "Two players' cars"). When and for how long:
// core/include/tandem/ramming.hpp, its doctests; here, what is done with it.
public abstract class VmStubsRamming {
  public static func TandemWheels_Hold(vehicle: ref<Entity>, on: Bool) -> Bool {
    TandemVmSetInt("vmHolds", TandemVmGetInt("vmHolds") + (on ? 1 : 100));
    return true;
  }

  public static func TandemWheels_Move(vehicle: ref<Entity>, position: Vector4, orientation: Quaternion, seconds: Float, worldRate: Float) -> Bool {
    TandemVmSetInt("vmMoves", TandemVmGetInt("vmMoves") + 1);
    TandemVmSetInt("vmMovedX", RoundF(position.X * 100.0));
    return true;
  }

  public static func TandemWheels_SendBump(other: Uint32, impulse: Vector4, position: Vector4) -> Void {
    TandemVmSetInt("vmBumps", TandemVmGetInt("vmBumps") + 1);
    TandemVmSetInt("vmBumpX", RoundF(impulse.X * 100.0));
  }

  public static func TandemMoveRules_MoveStep(step: Float) -> Float {
    return step;
  }

  // As told by the test: a hit coming.
  public static func TandemRamRules_Rams(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float) -> Bool {
    return TandemVmGetInt("vmRams") == 1;
  }

  // As core's (tests/ramming_test.cpp), its times cut to one of each.
  public static func TandemRamRules_Next(phase: Int32, rams: Bool, hit: Bool, bike: Bool, since: Float, off: Float) -> Int32 {
    if off > 12.0 {
      return 0;
    }
    switch phase {
      case 0:
        return rams ? 1 : 0;
      case 1:
        return hit ? 2 : (rams || since < 0.25 ? 1 : 0);
      case 2:
        return since < 0.6 ? 2 : 3;
    }
    return hit ? 2 : (since < 0.7 ? 3 : 0);
  }

  public static func TandemRamRules_Hit(given: Vector4, has: Vector4) -> Bool {
    return AbsF(has.X - given.X) >= 1.5;
  }

  public static func TandemRamRules_Left(since: Float, off: Float) -> Float {
    return 1.0 - MinF(since / 0.7, 1.0);
  }

  public static func TandemRamRules_Off(is: Quaternion, said: Quaternion) -> Quaternion {
    return is;
  }

  public static func TandemRamRules_Led(off: Quaternion, said: Quaternion, left: Float) -> Quaternion {
    return said;
  }
}

public class VmRamMoves extends TandemVehicleMoves {
  public func RideParent(now: Float) -> EntityID {
    return EntityID.FromHash(Cast<Uint64>(TandemVmGetInt("vmRidden")));
  }
}

@addMethod(TandemVehicleMoves)
public func VmRam(car: ref<VehicleObject>, said: Vector4, now: Float) -> Bool {
  return this.Ramming(this.m_movers[0], car, car.GetWorldPosition(), said, new Quaternion(0.0, 0.0, 0.0, 1.0), now, Cast<Double>(now), 0.1);
}

@addMethod(TandemSystem)
public func VmParks(player: Uint32, car: EntityID) -> Void {
  ArrayPush(this.m_parked, car);
  ArrayPush(this.m_parkedOwners, player);
}

// Our car, or none (we drive nothing, or ride).
@addMethod(TandemVehicleMoves)
public func VmDrives(car: ref<VehicleObject>, now: Float) -> Void {
  this.m_wheels = car;
  this.m_wheelsAt = now;
}

public class TandemVmTestRamming {
  private static func Moves() -> ref<TandemVehicleMoves> {
    VmScene.Reset();
    for name in ["vmHolds", "vmMoves", "vmBumps", "vmBumpX", "vmRidden", "vmRams"] {
      TandemVmSetInt(name, 0);
    }
    let moves = new VmRamMoves();
    let system = VmTandemSystem.Register();
    // (Player 5's car.)
    system.VmParks(5u, EntityID.FromHash(9600ul));
    moves.system = system;
    moves.m_moveHold = true;
    let moved = moves.MoverOf(EntityID.FromHash(9600ul));
    moved.held = true;
    moved.placed = true;
    moved.said = new Vector4(10.0, 5.0, 0.0, 1.0);
    ArrayPush(moves.m_held, moved);
    VmScene.Car(9600ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    VmScene.Car(9601ul, t"Vehicle.Car", new Vector4(4.0, 5.0, 0.0, 1.0));
    return moves;
  }

  private static func Car(hash: Uint64) -> ref<VmCar> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(hash)) as VmCar;
  }

  private static func Round(moves: ref<TandemVehicleMoves>, now: Float) -> Bool {
    moves.VmDrives(TandemVmTestRamming.Car(9601ul), now);
    return moves.VmRam(TandemVmTestRamming.Car(9600ul), new Vector4(10.0, 5.0, 0.0, 1.0), now);
  }

  // Its weight back before the touch, its driver's word still followed; hit,
  // its physics' own, the push told once; led back; held again.
  public static func TestAPartnersCarGivesWay() -> Void {
    let moves = TandemVmTestRamming.Moves();
    let moved = moves.m_movers[0];
    let car = TandemVmTestRamming.Car(9600ul);
    TandemVmAssert(!TandemVmTestRamming.Round(moves, 10.0), "no hit coming: MoveBody's, a wall for a graze");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "held still");
    TandemVmSetInt("vmRams", 1);
    TandemVmAssert(TandemVmTestRamming.Round(moves, 10.1), "a hit coming");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 100, "its weight back");
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "moved by its driver's word still");
    TandemVmAssert(moves.HasWeight(moved.body), "said so");
    TandemVmEqualInt(TandemVmGetInt("vmBumps"), 0, "not hit yet");
    // Hit: 4 m/s its last move did not give it.
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(4.0, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(moved.ram, 2, "free");
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "its physics' own");
    TandemVmTestRamming.Round(moves, 10.3);
    TandemVmTestRamming.Round(moves, 10.4);
    TandemVmEqualInt(TandemVmGetInt("vmBumps"), 1, "one hit, told once");
    TandemVmEqualInt(TandemVmGetInt("vmBumpX"), 400, "as hard as it took it");
    // 1.4 m on: led back from there.
    TandemVmSetInt("vmRams", 0);
    TandemVmSetNative(car, "position", ToVariant(new Vector4(11.4, 5.0, 0.0, 1.0)));
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(0.0, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.85);
    TandemVmEqualInt(moved.ram, 3, "led back");
    TandemVmEqualInt(TandemVmGetInt("vmMovedX"), 1140, "from where the hit left it");
    moved.ramGiven = new Vector4(0.0, 0.0, 0.0, 1.0);
    TandemVmTestRamming.Round(moves, 11.2);
    TandemVmEqualInt(TandemVmGetInt("vmMovedX"), 1070, "half the way");
    moved.ramGiven = new Vector4(0.0, 0.0, 0.0, 1.0);
    TandemVmAssert(!TandemVmTestRamming.Round(moves, 11.6), "there: MoveBody holds it again");
    TandemVmEqualInt(moved.ram, 0, "a copy as any");
    TandemVmEqualInt(TandemVmGetInt("vmBumps"), 1, "nothing more told");
  }

  // The car our V rides in, or a hit by a car our V does not drive: never.
  public static func TestTheCarWeRideInIsNeverLetGo() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    TandemVmSetInt("vmRidden", 9600);
    TandemVmAssert(!TandemVmTestRamming.Round(moves, 10.0), "our V rides in it");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "held");
    // Our V gets in as it is loose: held again at once.
    TandemVmSetInt("vmRidden", 0);
    TandemVmTestRamming.Round(moves, 10.1);
    TandemVmEqualInt(moves.m_movers[0].ram, 1, "loose");
    TandemVmSetInt("vmRidden", 9600);
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(moves.m_movers[0].ram, 0, "our V in it now: held");
    // Something else stops it, our car far off: no hit of ours.
    moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    TandemVmTestRamming.Round(moves, 10.1);
    TandemVmSetNative(TandemVmTestRamming.Car(9601ul), "position", ToVariant(new Vector4(-20.0, 5.0, 0.0, 1.0)));
    TandemVmSetNative(TandemVmTestRamming.Car(9600ul), "velocity", ToVariant(new Vector4(4.0, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(moves.m_movers[0].ram, 1, "not hit by us");
    TandemVmEqualInt(TandemVmGetInt("vmBumps"), 0, "nothing told");
    moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    moves.VmDrives(null, 10.0);
    TandemVmAssert(!moves.VmRam(TandemVmTestRamming.Car(9600ul), new Vector4(10.0, 5.0, 0.0, 1.0), 10.0), "our V drives nothing");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "held");
  }
}
