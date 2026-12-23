// The seats (scripts/tandem/Seats.reds): a passenger's switch to the free
// driver's seat (TandemSeats.PassengerSlides, read by our wrap of
// VehicleTransition.PassangerSwitchSeatsCondition).
public class TandemVmTestSeats {
  // gunfight2-223349: the driver's puppet stepped out of her car and the
  // game moved our V, her passenger, to her wheel. A car a player drove
  // keeps its driver's seat for them; a quest's switch, our exit through
  // the far door and a car no player drove are the game's; out of a
  // session, vanilla.
  public static func TestPassengerStays() -> Void {
    VmScene.Reset();
    TandemVmSetInt("you", 2);
    let car = VmScene.Car(8901ul, t"Vehicle.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false, false), "no player drove it: the game's switch");
    TandemSeats.NoteDriver(car, n"seat_front_right", 1u);
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false, false), "a player beside us, not at the wheel: the game's switch");
    TandemSeats.NoteDriver(car, n"seat_front_left", 1u);
    TandemVmAssert(!TandemSeats.PassengerSlides(car, false, false, false), "player 1 drove it and stepped out: we stay a passenger");
    TandemVmAssert(TandemSeats.PassengerSlides(car, true, false, false), "a quest's switch");
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, true, false), "our exit through the far door");
    TandemVmSetInt("you", 0);
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false, false), "out of a session: vanilla");
  }

  // Our V's way in by the passenger's door, at `now`, begun `seconds` ago.
  private static func In(car: ref<VehicleObject>, seconds: Float, now: Float) -> Bool {
    return TandemSeats.PassengerSlides(car, false, false, TandemSeats.WayIn(new EnteringDecisions(), car, seconds, now));
  }

  // A partner drove our car, parked it and left: our V in by the
  // passenger's door goes over to the wheel; seated beside it, it stays.
  // With the partner at the wheel as our V gets in, getting out of it or
  // about to take it, our V stays a passenger.
  public static func TestWayInReachesAFreeWheel() -> Void {
    VmScene.Reset();
    TandemVmSetInt("you", 1);
    let system = VmTandemSystem.Register();
    let car = VmScene.Car(8902ul, t"Vehicle.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(8903ul, t"Character.TandemPuppet", new Vector4(0.0, 0.0, 0.0, 1.0));
    let partner = system.VmTestPuppet(2u, body);
    TandemVmAssert(TandemVmTestSeats.In(car, 0.25, 10.0), "no player drove it: over to the wheel");
    // At the wheel.
    partner.seatedIn = car.GetEntityID();
    partner.seatedSlot = n"seat_front_left";
    TandemVmSetTime(20.0);
    TandemSeats.HoldWheel(system, partner);
    TandemVmAssert(car.tandemPuppetDrove == 2u && !TandemVmTestSeats.In(car, 0.25, 20.0), "the partner at the wheel: beside it");
    // On its way out: the seat said empty, its exit still playing.
    partner.seatedIn = EntityID.FromHash(0ul);
    partner.seatMoveOut = true;
    partner.seatMoveUntil = 22.0;
    partner.seatMoveCar = car.GetEntityID();
    partner.seatMoveSlot = n"seat_front_left";
    TandemVmSetTime(22.0);
    TandemSeats.HoldWheel(system, partner);
    TandemVmAssert(!TandemVmTestSeats.In(car, 0.25, 22.0), "getting out");
    // Out since 1 s: our V began before that, then after.
    partner.seatMoveUntil = 0.0;
    partner.seatedSlot = n"None";
    TandemVmSetTime(23.0);
    TandemSeats.HoldWheel(system, partner);
    TandemVmAssert(!TandemVmTestSeats.In(car, 1.5, 23.0), "our V began while the partner was getting out: beside");
    TandemVmAssert(TandemVmTestSeats.In(car, 0.25, 23.0), "begun once the wheel was free: over to it");
    TandemVmAssert(!TandemSeats.PassengerSlides(car, false, false, TandemSeats.WayIn(new PassengerDecisions(), car, 0.25, 60.0)), "seated, not on its way in: stays");
    // Back for the wheel of its car, not in it yet.
    partner.car = car.GetEntityID();
    partner.wantsSeat = true;
    partner.seatedSlot = n"seat_front_left";
    TandemVmSetTime(30.0);
    TandemSeats.HoldWheel(system, partner);
    TandemVmAssert(!TandemVmTestSeats.In(car, 0.25, 30.0), "about to take the wheel: beside");
    // A passenger holds no wheel.
    partner.wantsSeat = false;
    partner.seatedIn = car.GetEntityID();
    partner.seatedSlot = n"seat_front_right";
    TandemVmSetTime(40.0);
    TandemSeats.HoldWheel(system, partner);
    TandemVmAssert(TandemVmTestSeats.In(car, 0.25, 40.0), "a partner in another seat: the wheel is free");
  }
}
