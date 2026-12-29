// A copy put far off by its owner's word, or beside our vehicle or our V
// (scripts/tandem/VehicleMoves.reds MoveBody, Beside). The places:
// core/include/tandem/beside.hpp, its doctests; here, what is done with them.
public abstract class VmStubsJumps {
  // Beside: 5 m east of what was asked; a step: half the way.
  public static func TandemBesideRules_Landing(ourKind: Int32, ours: Vector4, ourYaw: Float, kind: Int32, it: Vector4, yaw: Float) -> Vector4 {
    TandemVmSetInt("ourKind", ourKind);
    return Vector4.Distance(ours, it) < 3.0 ? it + new Vector4(5.0, 0.0, 0.0, 0.0) : it;
  }

  public static func TandemBesideRules_Step(ourKind: Int32, ours: Vector4, ourYaw: Float, is: Vector4, kind: Int32, it: Vector4, yaw: Float, told: Float, seconds: Float) -> Vector4 {
    TandemVmSetInt("steps", TandemVmGetInt("steps") + 1);
    TandemVmSetInt("told", RoundF(told));
    return is + (it - is) * 0.5;
  }

  public static func TandemBesideRules_Told(before: Float, known: Bool, went: Float, seconds: Float) -> Float {
    return known ? MinF(went / seconds, before + 3.0) : went / seconds;
  }

  public static func TandemBesideRules_Turned(is: Quaternion, said: Quaternion, seconds: Float) -> Quaternion {
    TandemVmSetInt("turns", TandemVmGetInt("turns") + 1);
    return is;
  }

  public static func TandemWheels_NoteContact(player: Uint32, strength: Float) -> Void {}

  public static func TandemWheels_NoteJolt(player: Uint32, change: Float) -> Void {
    TandemVmSetInt("vmJolted", Cast<Int32>(player) * 1000 + RoundF(change * 10.0));
  }

  // Clear of us from 5 m on; else a metre further.
  public static func TandemBesideRules_Leave(ourKind: Int32, ours: Vector4, ourYaw: Float, going: Float, kind: Int32, is: Vector4, yaw: Float, told: Float, seconds: Float) -> Vector4 {
    if Vector4.Distance(ours, is) >= 5.0 {
      return new Vector4(is.X, is.Y, is.Z, 1.0);
    }
    return new Vector4(is.X + 1.0, is.Y, is.Z, 0.0);
  }

  public static func TandemBesideRules_Push(impact: Float, ours: Float, told: Float) -> Float {
    return MinF(impact, (ours + told) * 1.2);
  }

  public static func TandemBesideRules_Over(change: Float, before: Float, after: Float, told: Float, bike: Bool) -> Float {
    return after > MaxF(before, told) + 3.0 ? after - MaxF(before, told) : 0.0;
  }

  public static func TandemWheels_MoveSeconds(seconds: Float, worldRate: Float) -> Float {
    return worldRate > 0.0 ? MaxF(seconds, 0.1) : seconds;
  }

  // The engine's calls and the rules MoveBody asks (core's doctests have them).
  public static func TandemWheels_PhysicsState(vehicle: ref<Entity>) -> Int32 {
    return 0;
  }

  public static func TandemWheels_RideMovedEarly(vehicle: ref<Entity>) -> Bool {
    return false;
  }

  public static func TandemWheels_RideEarlyMiss(vehicle: ref<Entity>, at: Vector4) -> Float {
    return -1.0;
  }

  public static func TandemMoveRules_StallStep(asked: Float, went: Float, gap: Float, stalls: Int32, woken: Bool) -> Int32 {
    return 4;
  }

  public static func TandemMoveRules_ErrorWindow(errorAt: Float, now: Float) -> Bool {
    return false;
  }

  public static func TandemMoveRules_SameTransform(first: Bool, dx: Float, dy: Float, dz: Float, dot: Float) -> Bool {
    return false;
  }

  public static func TandemMoveRules_StaysAtRest(same: Bool, rested: Bool, gap: Float) -> Bool {
    return false;
  }

  public static func TandemMoveRules_MayHold(hold: Bool, teleportOnly: Bool) -> Bool {
    return hold && !teleportOnly;
  }

  public static func TandemMoveRules_HoldLost(held: Bool, state: Int32) -> Bool {
    return false;
  }

  public static func TandemMoveRules_MovesKinematic(kinematic: Bool, hold: Bool, held: Bool, teleportOnly: Bool, first: Bool, gap: Float) -> Bool {
    return kinematic && held && !first && gap <= 8.0;
  }

  public static func TandemMoveRules_SnapReason(first: Bool, kinematic: Bool, teleportOnly: Bool, hold: Bool, held: Bool) -> Int32 {
    return first ? 0 : (held ? 4 : 3);
  }
}

@addMethod(TandemVehicleMoves)
public func VmBeside(car: ref<GameObject>, to: Vector4, lands: Bool, now: Float) -> Vector4 {
  return this.Beside(this.MoverOf(car.GetEntityID()), car, car.GetWorldPosition(), to, new Quaternion(0.0, 0.0, 0.0, 1.0), lands, 0.1, now);
}

@addMethod(TandemVehicleMoves)
public func VmBy(car: ref<GameObject>, now: Float) -> Void {
  this.NoteBy(this.MoverOf(car.GetEntityID()), car.GetWorldPosition(), now);
}

public class TandemVmTestJumps {
  // Player 5's car (9600) at `x`, our V at 0; `ridden`: in our car (9601) there.
  private static func Moves(x: Float, ridden: Bool) -> ref<TandemVehicleMoves> {
    VmScene.Reset();
    TandemVmSetInt("vmRidden", ridden ? 9601 : 0);
    TandemVmSetInt("steps", 0);
    let moves = new VmRamMoves();
    moves.system = VmTandemSystem.Register();
    moves.m_moveHold = true;
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Car(9600ul, t"Vehicle.Car", new Vector4(x, 0.0, 0.0, 1.0));
    VmScene.Car(9601ul, t"Vehicle.Car", new Vector4(0.0, 0.0, 0.0, 1.0));
    return moves;
  }

  private static func Copy() -> ref<GameObject> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9600ul)) as GameObject;
  }

  // Put there: beside our car; moved: by the rule's step. Far off, or the
  // car our V rides in itself: as its owner says.
  public static func TestBesideOurCar() -> Void {
    let moves = TandemVmTestJumps.Moves(8.0, true);
    let copy = TandemVmTestJumps.Copy();
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(1.0, 0.0, 0.0, 1.0), true, 10.0).X), 6, "put beside us");
    TandemVmEqualInt(TandemVmGetInt("ourKind"), 0, "by our car, not our V");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(2.0, 0.0, 0.0, 1.0), false, 10.1).X), 5, "moved: the rule's step");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(40.0, 0.0, 0.0, 1.0), true, 10.2).X), 40, "clear of us: there");
    let far = TandemVmTestJumps.Moves(80.0, true);
    TandemVmEqualInt(RoundF(far.VmBeside(TandemVmTestJumps.Copy(), new Vector4(81.0, 0.0, 0.0, 1.0), false, 10.0).X), 81, "far from us");
    TandemVmEqualInt(TandemVmGetInt("steps"), 0, "nothing asked");
    let ours = TandemVmTestJumps.Moves(8.0, true);
    TandemVmSetInt("vmRidden", 9600);
    TandemVmEqualInt(RoundF(ours.VmBeside(TandemVmTestJumps.Copy(), new Vector4(9.0, 0.0, 0.0, 1.0), false, 10.0).X), 9, "the one our V rides in");
  }

  // Our V on foot is run over as before; a copy put beside it waits there
  // until its place is clear.
  public static func TestBesideOurVOnFoot() -> Void {
    let moves = TandemVmTestJumps.Moves(4.0, false);
    let copy = TandemVmTestJumps.Copy();
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(1.0, 0.0, 0.0, 1.0), false, 10.0).X), 1, "driven at our V: as its owner says");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(1.0, 0.0, 0.0, 1.0), true, 10.1).X), 6, "put on our V: beside");
    TandemVmEqualInt(TandemVmGetInt("ourKind"), 2, "by our V");
    moves.VmBeside(copy, new Vector4(1.0, 0.0, 0.0, 1.0), false, 10.2);
    TandemVmEqualInt(TandemVmGetInt("steps"), 1, "and stays out of it");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(4.0, 0.0, 0.0, 1.0), false, 10.3).X), 4, "clear: there");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(1.0, 0.0, 0.0, 1.0), false, 10.4).X), 1, "and a car like any again");
  }

  // Our car left standing near, nobody in it: a copy is not put into it, nor
  // moved into it at more than its owner's speed. Not one a partner's game moves,
  // nor one far from our V.
  public static func TestBesideOurParkedCar() -> Void {
    let moves = TandemVmTestJumps.Moves(8.0, false);
    let copy = TandemVmTestJumps.Copy();
    let parked = VmScene.Car(9602ul, t"Vehicle.Car", new Vector4(10.0, 0.0, 0.0, 1.0));
    moves.system.m_wheels = new TandemWheelsSync();
    moves.system.m_wheels.VmTestOwn(parked);
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(11.0, 0.0, 0.0, 1.0), true, 10.0).X), 16, "put beside it");
    TandemVmEqualInt(TandemVmGetInt("ourKind"), 0, "a car");
    moves.VmBeside(copy, new Vector4(11.0, 0.0, 0.0, 1.0), false, 10.1);
    TandemVmEqualInt(TandemVmGetInt("steps"), 1, "moved by the rule's step");
    let far = TandemVmTestJumps.Moves(20.0, false);
    far.system.m_wheels = new TandemWheelsSync();
    far.system.m_wheels.VmTestOwn(VmScene.Car(9602ul, t"Vehicle.Car", new Vector4(18.0, 0.0, 0.0, 1.0)));
    TandemVmEqualInt(RoundF(far.VmBeside(TandemVmTestJumps.Copy(), new Vector4(18.0, 0.0, 0.0, 1.0), true, 11.0).X), 18, "18 m from our V: as its owner says");
  }

  // A street car of ours: a partner's car is put beside it, and rides into it
  // at its owner's speed at most; the street is looked through five times a second.
  public static func TestBesideAStreetCar() -> Void {
    let moves = TandemVmTestJumps.Moves(108.0, false);
    let copy = TandemVmTestJumps.Copy();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = VmTraffic.Ours(71u, 9603ul, new Vector4(112.0, 0.0, 0.0, 1.0));
    car.x = 112.0;
    traffic.VmTestAdd(car);
    moves.system.m_traffic = traffic;
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(112.0, 0.0, 0.0, 1.0), false, 10.0).X), 110, "ridden at it: the rule's step, far from our V too");
    TandemVmEqualInt(RoundF(moves.VmBeside(copy, new Vector4(112.0, 0.0, 0.0, 1.0), true, 10.1).X), 117, "put there: beside it");
    car.x = 300.0;
    moves.VmBeside(copy, new Vector4(112.0, 0.0, 0.0, 1.0), false, 10.2);
    TandemVmEqualInt(TandemVmGetInt("steps"), 2, "the same look still");
    moves.VmBeside(copy, new Vector4(112.0, 0.0, 0.0, 1.0), false, 10.4);
    TandemVmEqualInt(TandemVmGetInt("steps"), 2, "looked again: gone");
  }

  // Its owner's word jumps while it touches our car: off us first, held, step
  // by step, and there only once it is clear.
  public static func TestItLeavesUsBeforeItJumps() -> Void {
    let moves = TandemVmTestJumps.Moves(3.5, true);
    moves.m_moveKinematic = true;
    moves.m_moveRead = true;
    TandemVmSetTime(10.0);
    let copy = TandemVmTestJumps.Copy();
    let moved = moves.MoverOf(copy.GetEntityID());
    moved.placed = true;
    moved.x = 3.5;
    moved.word = new Vector4(3.5, 0.0, 0.0, 1.0);
    TandemVmSetInt("vmMoves", 0);
    moves.MoveBody(moved, copy, new Vector4(28.0, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "moved, not teleported");
    TandemVmEqualInt(TandemVmGetInt("vmMovedX"), 450, "a step off us");
    TandemVmAssert(moved.held, "held for it");
    TandemVmPlace(copy, copy.GetEntityID(), new Vector4(5.5, 0.0, 0.0, 1.0), 0.0);
    TandemVmSetTime(10.1);
    moves.MoveBody(moved, copy, new Vector4(28.0, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(TandemVmGetInt("vmMoves"), 1, "clear: no more steps");
    TandemVmAssert(!moved.held && moved.x == 28.0, "there by the jump");
  }

  // One not placed any more, its owner's word 5 m off: not held as it is put there, its owner's speed
  // still known.
  public static func TestPutBackIsNoSpeed() -> Void {
    let moves = TandemVmTestJumps.Moves(6.0, true);
    moves.m_moveKinematic = true;
    moves.m_moveRead = true;
    TandemVmSetTime(10.0);
    TandemVmSetInt("vmHolds", 0);
    let copy = TandemVmTestJumps.Copy();
    let moved = moves.MoverOf(copy.GetEntityID());
    moved.placed = false;
    moved.told = 12.0;
    moved.toldKnown = true;
    moves.MoveBody(moved, copy, new Vector4(11.0, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 0, "not held as it is put there");
    TandemVmAssert(moved.toldKnown && moved.told == 12.0, "its owner's speed kept");
    TandemVmSetTime(10.1);
    moves.MoveBody(moved, copy, new Vector4(11.0, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmAssert(moved.held, "held again after");
  }

  // Our car at 20 m/s hits a partner's standing one and is at 6 as the bump is
  // told, a frame's watch in between or not: the push told is by the 20.
  public static func TestAHardRamIsToldWhole() -> Void {
    for watched in [false, true] {
      let moves = TandemVmTestJumps.Moves(4.0, true);
      let system = moves.system as VmTandemSystem;
      system.m_moves = moves;
      system.VmParks(5u, EntityID.FromHash(9600ul));
      let copy = TandemVmTestJumps.Copy() as VehicleObject;
      let ours = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9601ul)) as VehicleObject;
      let wheels = new TandemWheelsSync();
      wheels.m_you = 1u;
      wheels.m_now = 10.0;
      wheels.m_bumpPlayers = [0u];
      wheels.m_bumpAt = [0.0];
      wheels.VmTestOwn(ours);
      TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(20.0, 0.0, 0.0, 0.0)));
      moves.VmBy(copy, 10.0);
      TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(6.0, 0.0, 0.0, 0.0)));
      if watched {
        moves.VmBy(copy, 10.1);
      }
      TandemVmSetInt("vmBumpX", 0);
      wheels.Bumped(ours, copy, 18.0, system);
      TandemVmEqualInt(TandemVmGetInt("vmBumpX"), 1800, watched ? "a frame after the hit" : "read once it had slowed us");
    }
  }

  // Our car's own speed, beside a partner's copy: a push, or thrown.
  public static func TestOurCarIsWatched() -> Void {
    let moves = TandemVmTestJumps.Moves(4.0, true);
    let copy = TandemVmTestJumps.Copy();
    let ours = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9601ul));
    moves.MoverOf(copy.GetEntityID()).told = 12.0;
    moves.VmBy(copy, 10.0);
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(6.6, 0.0, 0.0, 0.0)));
    moves.VmBy(copy, 10.1);
    TandemVmAssert(!StrContains(TandemVmGetStr("log"), "our car was thrown"), "a push of the bike's");
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(54.0, 0.0, 0.0, 0.0)));
    moves.VmBy(copy, 10.2);
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "our car was thrown"), "thrown, as at the jump");
  }

  // Our car stands, a partner's came at 9.4 m/s and has slowed since: 4.4 m/s of
  // ours is that partner's push, told to the ledger; at 14.7 it is faster than
  // anything that came, and the rest is taken back (pair-cars-ram, 2026-12-29).
  public static func TestWhatOurCarTookIsToldAndBounded() -> Void {
    let moves = TandemVmTestJumps.Moves(4.0, true);
    let copy = TandemVmTestJumps.Copy();
    let ours = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9601ul));
    let moved = moves.MoverOf(copy.GetEntityID());
    TandemVmSetInt("vmJolted", 0);
    moves.system.VmParks(5u, copy.GetEntityID());
    moved.told = 9.4;
    moves.VmBy(copy, 10.0);
    moved.told = 4.5;
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(-4.4, 0.0, 0.0, 0.0)));
    moves.VmBy(copy, 10.03);
    TandemVmEqualInt(TandemVmGetInt("vmJolted"), 5044, "player 5's push, by our own car's speed");
    TandemVmEqualInt(ArraySize(TandemVmQueued(ours)), 0, "a hit as any");
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(-14.7, 0.0, 0.0, 0.0)));
    moves.VmBy(copy, 10.06);
    TandemVmEqualInt(ArraySize(TandemVmQueued(ours)), 1, "5.3 m/s taken back");
  }

  // Its owner's word 23.77 m on: its hold let go before it is put there, or
  // the engine takes the way for its speed (433 m/s on our standing car,
  // wheels-shove-bike 2026-12-27); held again on the next move.
  public static func TestAJumpIsNoSpeed() -> Void {
    let moves = TandemVmTestJumps.Moves(6.0, true);
    moves.m_moveKinematic = true;
    moves.m_moveRead = true;
    TandemVmSetTime(10.0);
    TandemVmSetInt("vmHolds", 0);
    let copy = TandemVmTestJumps.Copy();
    let moved = moves.MoverOf(copy.GetEntityID());
    moved.placed = true;
    moved.held = true;
    moved.kinematic = true;
    moved.x = 6.0;
    moved.word = new Vector4(6.0, 0.0, 0.0, 1.0);
    ArrayPush(moves.m_held, moved);
    moves.MoveBody(moved, copy, new Vector4(28.0, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 100, "let go, and not held again this tick");
    TandemVmAssert(!moved.held, "not held as it is put there");
    TandemVmAssert(!moved.kinematic, "teleported, not moved");
    TandemVmEqualInt(RoundF(moved.x), 28, "where its owner says");
    TandemVmSetTime(10.1);
    moves.MoveBody(moved, copy, new Vector4(28.5, 0.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0));
    TandemVmAssert(moved.held && moved.kinematic, "held and moved again");
  }
}

@addMethod(TandemWheelsSync)
public func VmTestOwn(car: ref<VehicleObject>) -> Void {
  this.m_own = car;
}
