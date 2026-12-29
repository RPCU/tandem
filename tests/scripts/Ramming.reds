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

  // Our ground, "vmGround" cm over what is asked about (Ramming's InGround asks
  // from 1.5 m above it).
  public static func SpatialQueriesSystem_SyncRaycastByCollisionGroup(start: Vector4, end: Vector4, collisionGroup: CName, out result: TraceResult, opt staticOnly: Bool, opt dynamicOnly: Bool) -> Bool {
    result.position = Vector4.Vector4To3(new Vector4(start.X, start.Y, start.Z - 1.5 + Cast<Float>(TandemVmGetInt("vmGround")) / 100.0, 1.0));
    return true;
  }

  public static func TraceResult_IsValid(self: TraceResult) -> Bool {
    return true;
  }

  public static func TandemMoveRules_GivesNoWay(state: Int32) -> Bool {
    return TandemVmGetInt("vmStuck") > 0;
  }

  public static func TandemWheels_TakeIntoPhysics(vehicle: ref<Entity>) -> Bool {
    TandemVmSetInt("vmStuck", 0);
    TandemVmSetInt("vmTaken", TandemVmGetInt("vmTaken") + 1);
    return true;
  }

  public static func TandemMoveRules_MoveStep(step: Float) -> Float {
    return step;
  }

  // As told by the test: a hit coming.
  public static func TandemRamRules_Rams(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool {
    return TandemVmGetInt("vmRams") == 1;
  }

  public static func TandemRamRules_Soon(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool {
    return TandemVmGetInt("vmSoon") == 1;
  }

  public static func TandemRamRules_Jolt(before: Float, now: Float, seconds: Float) -> Float {
    return AbsF(before - now) >= MaxF(1.0, 25.0 * seconds) ? AbsF(before - now) : 0.0;
  }

  // As core's (tests/ramming_test.cpp).
  public static func TandemRamRules_Next(phase: Int32, rams: Bool, soon: Bool, comes: Bool, hit: Bool, touch: Float, bike: Bool, since: Float, gap: Float, turned: Float, speed: Float, clear: Bool, seen: Bool, presses: Bool) -> Int32 {
    if phase == 0 {
      return rams || comes ? 1 : 0;
    }
    if speed > 60.0 {
      return 5;
    }
    if gap > 12.0 && clear {
      return 4;
    }
    switch phase {
      case 1:
        return touch >= 1.5 || soon || comes || rams && touch > 0.0 ? 2 : (rams || since < 0.25 ? 1 : (gap <= 0.2 ? 0 : 3));
      case 2:
        return touch > 0.0 || presses || since < (hit ? 0.6 : 0.3) ? 2 : 3;
    }
    if touch > 0.0 || soon || presses {
      return 2;
    }
    return gap <= 0.2 ? 0 : (clear && since >= 15.0 ? 4 : 3);
  }

  public static func TandemRamRules_Comes(ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, theirs: Vector4, theirsVelocity: Vector4, theirsYaw: Float, bike: Bool) -> Bool {
    return TandemVmGetInt("vmComes") == 1;
  }

  public static func TandemRamRules_Presses(is: Vector4, yaw: Float, bike: Bool, said: Vector4, their: Vector4, ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, seconds: Float) -> Bool {
    return TandemVmGetInt("vmPresses") == 1;
  }

  // A tenth of a metre a round toward its place.
  public static func TandemRamRules_Toward(is: Vector4, yaw: Float, bike: Bool, said: Vector4, their: Vector4, ours: Vector4, oursVelocity: Vector4, oursYaw: Float, ourBike: Bool, back: Bool, seconds: Float) -> Vector4 {
    return new Vector4(is.X + ClampF(said.X - is.X, -0.1, 0.1), is.Y, is.Z, 1.0);
  }

  public static func TandemRamRules_Angle(is: Quaternion, said: Quaternion) -> Float {
    return 0.0;
  }

  public static func TandemRamRules_Turned(is: Quaternion, said: Quaternion, seconds: Float) -> Quaternion {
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
    for name in ["vmHolds", "vmMoves", "vmRidden", "vmRams"] {
      TandemVmSetInt(name, 0);
    }
    let moves = new VmRamMoves();
    let system = VmTandemSystem.Register();
    // (Player 5's car.)
    system.VmParks(5u, EntityID.FromHash(9600ul));
    moves.system = system;
    moves.m_moveHold = true;
    ArrayResize(moves.m_touchBodies, 8);
    ArrayResize(moves.m_touches, 8);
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

  // Its weight back before the touch, its driver's word still followed; free
  // after our car's touch alone; led back a little a frame; held again.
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
    // It slows by itself, nobody at its wheel here: no hit (nine of a bike's,
    // wheels-shove-bike 2026-12-27).
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(4.0, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(moved.ram, 1, "not touched: not free");
    moves.Touched(moved.body, 4.9);
    TandemVmTestRamming.Round(moves, 10.3);
    TandemVmEqualInt(moved.ram, 2, "touched by our car: free");
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 2, "its physics' own");
    // Against our car still, its driver's word in it: not led into it.
    TandemVmSetInt("vmRams", 0);
    TandemVmSetInt("vmPresses", 1);
    TandemVmTestRamming.Round(moves, 10.92);
    TandemVmEqualInt(moved.ram, 2, "free until they part");
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 2, "not moved");
    TandemVmSetInt("vmPresses", 0);
    // 1.4 m on: led back from there, a step a frame.
    TandemVmSetNative(car, "position", ToVariant(new Vector4(11.4, 5.0, 0.0, 1.0)));
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(0.0, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.95);
    TandemVmEqualInt(moved.ram, 3, "led back");
    TandemVmAssert(Abs(TandemVmGetInt("vmMovedX") - 1130) <= 1, "from where it is, not the whole way");
    TandemVmSetNative(car, "position", ToVariant(new Vector4(10.1, 5.0, 0.0, 1.0)));
    TandemVmAssert(!TandemVmTestRamming.Round(moves, 11.6), "there: MoveBody holds it again");
    TandemVmEqualInt(moved.ram, 0, "a copy as any");
  }

  // Not back in time: put there by a teleport, never into our car standing in
  // its place. Faster than any car: held again, said as degraded.
  public static func TestItIsPutBackOrHeldAgain() -> Void {
    let moves = TandemVmTestRamming.Back(new Vector4(13.0, 5.0, 0.0, 1.0));
    let moved = moves.m_movers[0];
    TandemVmSetNative(TandemVmTestRamming.Car(9601ul), "position", ToVariant(new Vector4(8.0, 5.0, 0.0, 1.0)));
    TandemVmTestRamming.Round(moves, 40.0);
    TandemVmAssert(moved.placed && moved.ram == 3, "our car in its place: it waits");
    TandemVmSetNative(TandemVmTestRamming.Car(9601ul), "position", ToVariant(new Vector4(-20.0, 5.0, 0.0, 1.0)));
    TandemVmAssert(TandemVmTestRamming.Round(moves, 40.1), "taken here");
    TandemVmAssert(moved.placed && moved.ram == 0, "MoveBody's again: off our car, then there");
    moves = TandemVmTestRamming.Back(new Vector4(13.0, 5.0, 0.0, 1.0));
    moved = moves.m_movers[0];
    TandemVmSetNative(TandemVmTestRamming.Car(9600ul), "velocity", ToVariant(new Vector4(1698.9, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 11.0);
    TandemVmAssert(moved.placed && moved.ram == 0, "1699 m/s: no car's, held again");
  }

  // One the engine has not taken into its physics yet (state 32): it is, as it
  // gets its weight, once.
  public static func TestOneNotInPhysicsIsTaken() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmTaken", 0);
    TandemVmSetInt("vmStuck", 1);
    TandemVmTestRamming.Round(moves, 10.0);
    TandemVmEqualInt(TandemVmGetInt("vmTaken"), 0, "no hit coming: as it is");
    TandemVmSetInt("vmRams", 1);
    TandemVmTestRamming.Round(moves, 10.1);
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(TandemVmGetInt("vmTaken"), 1, "taken into the physics");
  }

  // A slow one that comes at ours: its weight back, then left to itself, no ram told.
  public static func TestASlowOneIsLetGoToo() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmComes", 1);
    TandemVmAssert(TandemVmTestRamming.Round(moves, 10.0), "taken here");
    TandemVmEqualInt(moves.m_movers[0].ram, 1, "its weight back");
    TandemVmTestRamming.Round(moves, 10.03);
    TandemVmEqualInt(moves.m_movers[0].ram, 2, "free before the touch");
    TandemVmSetInt("vmComes", 0);
  }

  // The engine tells no touch: our car's own jolt says the hit; its brakes do not.
  public static func TestAnUntoldHitIsNoMiss() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    TandemVmTestRamming.Round(moves, 10.0);
    TandemVmSetInt("vmSoon", 1);
    TandemVmTestRamming.Round(moves, 10.1);
    let ours = TandemVmTestRamming.Car(9601ul);
    moves.m_oursSpeedOf = ours.GetEntityID();
    moves.m_oursLast2 = 8.3;
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(7.5, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmAssert(!moves.m_movers[0].ramHit, "it brakes");
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(5.4, 0.0, 0.0, 0.0)));
    TandemVmTestRamming.Round(moves, 10.25);
    TandemVmAssert(moves.m_movers[0].ramHit, "2.9 m/s in a frame: hit");
    TandemVmSetInt("vmSoon", 0);
  }

  // Just before the touch it is left alone, not put back on its driver's place
  // until the engine tells the touch, frames later (a wall: 9.9 m/s to 0.9).
  public static func TestItIsLeftAloneBeforeTheTouch() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    TandemVmTestRamming.Round(moves, 10.0);
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "loose: moved by its driver's word");
    TandemVmSetInt("vmSoon", 1);
    TandemVmTestRamming.Round(moves, 10.1);
    TandemVmTestRamming.Round(moves, 10.2);
    TandemVmEqualInt(moves.m_movers[0].ram, 2, "free, no touch told yet");
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "left alone");
    TandemVmAssert(!moves.m_movers[0].ramHit, "not hit yet");
    moves.Touched(EntityID.FromHash(9600ul), 0.94);
    TandemVmTestRamming.Round(moves, 10.3);
    TandemVmAssert(moves.m_movers[0].ramHit, "hit, however weak the engine says it was");
    TandemVmSetInt("vmSoon", 0);
  }

  // Its driver's word 0.8 m in our ground: it keeps its hold, our car about to
  // hit it or not; on it, it gives way.
  public static func TestOneInTheGroundIsNotLetLoose() -> Void {
    let moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    TandemVmSetInt("vmGround", 80);
    TandemVmAssert(!TandemVmTestRamming.Round(moves, 10.0), "MoveBody's: a wall");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "held");
    TandemVmSetInt("vmGround", -30);
    TandemVmAssert(TandemVmTestRamming.Round(moves, 10.3), "on the ground: loose");
    TandemVmSetInt("vmGround", 0);
  }

  // One on its way back since 10 s, where it is.
  private static func Back(at: Vector4) -> ref<TandemVehicleMoves> {
    let moves = TandemVmTestRamming.Moves();
    moves.m_movers[0].ram = 3;
    moves.m_movers[0].ramAt = 10.0;
    TandemVmSetNative(TandemVmTestRamming.Car(9600ul), "position", ToVariant(at));
    return moves;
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
    moves = TandemVmTestRamming.Moves();
    TandemVmSetInt("vmRams", 1);
    moves.VmDrives(null, 10.0);
    TandemVmAssert(!moves.VmRam(TandemVmTestRamming.Car(9600ul), new Vector4(10.0, 5.0, 0.0, 1.0), 10.0), "our V drives nothing");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "held");
  }
}
