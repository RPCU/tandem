// scripts/tandem/Summons.reds outside the game: what our summoned car's
// tick reads (the summon's board, the car's speed, its still time) and
// says by the rule's step (TandemSummonRules, tandem/summons.hpp): driving
// in, streamed, an arrival at speed said once the car stands, stuck en
// route.

// The rules as core/src/summons.cpp answers them (kMoveSpeed 0.5,
// kRestSpeed 0.3, kStillSeconds 1, kStuckSeconds 3, kRestCheck 0.5,
// kMovedFar 1).
public abstract class VmStubsSummons {
  public static func TandemSummonRules_MoveSpeed() -> Float {
    return 0.5;
  }

  public static func TandemSummonRules_RestSpeed() -> Float {
    return 0.3;
  }

  public static func TandemSummonRules_OursStep(saidMoving: Bool, enRoute: Bool, arrival: Bool, speed: Float, still: Float, checkDue: Bool, fromSaid: Float) -> Int32 {
    let rolling = speed > 0.5;
    if arrival {
      if !rolling {
        return 5;
      }
      if !saidMoving && fromSaid <= 1.0 {
        return 0;
      }
      return saidMoving ? 1 : 2;
    }
    let driving = (enRoute && still < 3.0) || rolling;
    if !saidMoving {
      if driving && fromSaid > 1.0 {
        return 2;
      }
      return checkDue && still >= 0.5 && fromSaid > 1.0 ? 3 : 0;
    }
    if still >= (enRoute ? 3.0 : 1.0) {
      return enRoute ? 4 : 3;
    }
    return 1;
  }

  public static func TandemSummonRules_ArrivalPending(arrival: Bool, step: Int32) -> Bool {
    return arrival && step != 5;
  }

  // Each word on our car: "flags@y" appended; each transform counted, the
  // last one's y and speed kept.
  public static func TandemNative_SendOwnCar(vehicle: TweakDBID, flags: Int32, position: Vector4, orientation: Quaternion, hint: TandemRecordHint) -> Void {
    let all = TandemVmGetStr("ownCar");
    TandemVmSetStr("ownCar", all + (StrLen(all) > 0 ? " " : "") + s"\(flags)@\(RoundF(position.Y))");
  }

  public static func TandemNative_SendVehicle(position: Vector4, orientation: Quaternion, velocity: Vector4) -> Void {
    TandemVmSetInt("vehicles", TandemVmGetInt("vehicles") + 1);
    TandemVmSetInt("vehicleY", RoundF(position.Y));
    TandemVmSetInt("vehicleSpeed", RoundF(Vector4.Length(velocity)));
  }

  // ("theirs": player 2 has a car out, parked beside our V.)
  public static func TandemNative_RemoteOwnCarVehicle(player: Uint32) -> TweakDBID {
    return TandemVmGetInt("theirs") == 1 && player == 2u ? t"Vehicle.v_standard2_archer_hella_player" : TDBID.None();
  }

  public static func TandemNative_RemoteOwnCarChanges(player: Uint32) -> Int32 {
    return 1;
  }

  public static func TandemNative_RemoteOwnCarFlags(player: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemNative_RemoteOwnCarPosition(player: Uint32) -> Vector4 {
    return new Vector4(0.0, 12.0, 0.0, 1.0);
  }

  public static func TandemNative_RemoteOwnCarOrientation(player: Uint32) -> Quaternion {
    return new Quaternion(0.0, 0.0, 0.0, 1.0);
  }
}

public class TandemVmTestSummons {
  private static func Board() -> ref<IBlackboard> {
    return GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().VehicleSummonData);
  }

  // Our V at the origin, our summoned car `hash` 40 m off, en route at 8 m/s.
  private static func Start(hash: Uint64) -> ref<VmCar> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let car = VmScene.Car(hash, t"Vehicle.v_standard2_archer_hella_player", new Vector4(0.0, 40.0, 0.0, 1.0));
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(0.0, -8.0, 0.0, 0.0)));
    let board = TandemVmTestSummons.Board();
    board.SetEntityID(GetAllBlackboardDefs().VehicleSummonData.SummonedVehicleEntityID, car.GetEntityID());
    board.SetUint(GetAllBlackboardDefs().VehicleSummonData.SummonState, 1u);
    return car;
  }

  private static func Speed(car: ref<VmCar>, y: Float, speed: Float) -> Void {
    TandemVmPlace(car, car.GetEntityID(), new Vector4(0.0, y, 0.0, 1.0), 0.0);
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(0.0, -speed, 0.0, 0.0)));
  }

  // garage-summon-host, 2026-11-29: the engine's Arrived came while the car
  // still rolled, and the copies stood 6.5 m short of where it stopped. The
  // arrival is said once the car stands, where it stands.
  public static func TestArrivalAtSpeedSaidWhereItStops() -> Void {
    let car = TandemVmTestSummons.Start(7001ul);
    let system = VmTandemSystem.Register();
    let summons = new TandemSummons();
    summons.Start(GetGameInstance());
    // The tick's time on the VM's clock too: the sends' cadence reads it
    // exactly (TandemClock.RealSeconds).
    TandemVmSetTime(1.0);
    summons.Tick(1.0, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40", "newly summoned, en route: driving in");
    TandemVmTestSummons.Speed(car, 36.0, 8.0);
    TandemVmSetTime(1.1);
    summons.Tick(1.1, 1u, system);
    TandemVmEqualInt(TandemVmGetInt("vehicles"), 1, "driving in: streamed");
    TandemVmEqualInt(TandemVmGetInt("vehicleSpeed"), 8, "with its velocity");

    // The summon ends at 6 m/s: not said yet, streamed still.
    TandemVmTestSummons.Board().SetUint(GetAllBlackboardDefs().VehicleSummonData.SummonState, 4u);
    TandemVmTestSummons.Speed(car, 33.0, 6.0);
    TandemVmSetTime(1.2);
    summons.Tick(1.2, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40", "arrived at speed: not said yet");
    TandemVmEqualInt(TandemVmGetInt("vehicles"), 2, "streamed on");
    TandemVmTestSummons.Speed(car, 29.0, 3.0);
    TandemVmSetTime(1.3);
    summons.Tick(1.3, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40", "still rolling: not said");

    // It stands: the arrival, there, its last transform at rest first.
    TandemVmTestSummons.Speed(car, 27.0, 0.0);
    TandemVmSetTime(1.4);
    summons.Tick(1.4, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@27", "arrived (flags 2) where it stopped");
    TandemVmEqualInt(TandemVmGetInt("vehicleY"), 27, "its last transform there");
    TandemVmEqualInt(TandemVmGetInt("vehicleSpeed"), 0, "at rest");
    let vehicles = TandemVmGetInt("vehicles");
    TandemVmSetTime(2.0);
    summons.Tick(2.0, 1u, system);
    TandemVmSetTime(3.0);
    summons.Tick(3.0, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@27", "said once");
    TandemVmEqualInt(TandemVmGetInt("vehicles"), vehicles, "nothing more streamed");
  }

  // garage-summon-host, 2026-11-29: the car that just arrived jolted as it
  // settled (a speed, no distance) and was said driving in 65 ms on, so the
  // report read it driving in. Said parked, it is said driving in again
  // only once it has left where it was said.
  public static func TestArrivedCarJoltsInPlace() -> Void {
    let car = TandemVmTestSummons.Start(7003ul);
    let system = VmTandemSystem.Register();
    let summons = new TandemSummons();
    summons.Start(GetGameInstance());
    summons.Tick(1.0, 1u, system);
    TandemVmTestSummons.Board().SetUint(GetAllBlackboardDefs().VehicleSummonData.SummonState, 4u);
    TandemVmTestSummons.Speed(car, 30.0, 0.0);
    summons.Tick(1.1, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@30", "arrived where it stands");
    TandemVmTestSummons.Speed(car, 30.0, 0.9);
    summons.Tick(1.2, 1u, system);
    TandemVmTestSummons.Speed(car, 30.0, 0.0);
    summons.Tick(1.3, 1u, system);
    summons.Tick(2.5, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@30", "a jolt in place: still parked");
    // Pushed off for real: driving in, then parked where it stops.
    TandemVmTestSummons.Speed(car, 26.0, 3.0);
    summons.Tick(3.0, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@30 1@26", "moved away: driving in");
    TandemVmTestSummons.Speed(car, 25.0, 0.0);
    summons.Tick(3.1, 1u, system);
    summons.Tick(4.2, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 2@30 1@26 0@25", "parked where it stopped");
  }

  // An arrival at rest (AlreadySummoned: it honks where it stands) is said
  // at once; a car stuck en route is parked where it stands after 3 s.
  public static func TestArrivalAtRestAndStuck() -> Void {
    let car = TandemVmTestSummons.Start(7002ul);
    let system = VmTandemSystem.Register();
    let summons = new TandemSummons();
    summons.Start(GetGameInstance());
    summons.Tick(1.0, 1u, system);
    TandemVmTestSummons.Speed(car, 30.0, 0.0);
    summons.Tick(1.5, 1u, system);
    summons.Tick(3.9, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40", "en route, still under 3 s: driving in");
    summons.Tick(4.6, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 0@30", "stuck: parked where it stands");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "stopped on its way"), "said stuck");

    TandemVmTestSummons.Board().SetUint(GetAllBlackboardDefs().VehicleSummonData.SummonState, 2u);
    summons.Tick(5.0, 1u, system);
    TandemVmEqualStr(TandemVmGetStr("ownCar"), "1@40 0@30 2@30", "AlreadySummoned at rest: arrived at once");
  }

  // A partner's summoned car our game never makes a body of (its record is
  // there, its asset is not): asked for later each time, the one before taken
  // back. Every 5 s, for as long as it stood there, one more was asked for.
  public static func TestACarThatNeverComes() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(2u, VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0)));
    let summons = new TandemSummons();
    summons.Start(GetGameInstance());
    TandemVmSetInt("theirs", 1);
    TandemVmSetInt("copies asked", 0);
    TandemVmSetInt("copies back", 0);
    let now = 1.0;
    while now < 601.0 {
      summons.Tick(now, 1u, system);
      now += 0.5;
    }
    TandemVmSetInt("theirs", 0);
    TandemVmAssert(TandemVmGetInt("copies asked") >= 5, "asked for again");
    TandemVmAssert(TandemVmGetInt("copies asked") <= 16, s"not 120 times in ten minutes: \(TandemVmGetInt("copies asked"))");
    TandemVmEqualInt(TandemVmGetInt("copies back"), TandemVmGetInt("copies asked") - 1, "each one before taken back");
    TandemVmEqualInt(ArraySize(system.m_parked), 1, "one parked copy known");
  }
}

// ("theirs") No body ever comes of a copy asked for: counted.
@wrapMethod(TandemVehicles)
public static func SpawnCopy(record: TweakDBID, position: Vector4, orientation: Quaternion) -> EntityID {
  if TandemVmGetInt("theirs") == 0 {
    return wrappedMethod(record, position, orientation);
  }
  TandemVmSetInt("copies asked", TandemVmGetInt("copies asked") + 1);
  return EntityID.FromHash(990000ul + Cast<Uint64>(TandemVmGetInt("copies asked")));
}

@wrapMethod(TandemEntities)
public static func Delete(id: EntityID) -> Void {
  if TandemVmGetInt("theirs") == 1 {
    TandemVmSetInt("copies back", TandemVmGetInt("copies back") + 1);
    return;
  }
  wrappedMethod(id);
}
