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
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false), "no player drove it: the game's switch");
    TandemSeats.NoteDriver(car, n"seat_front_right", 1u);
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false), "a player beside us, not at the wheel: the game's switch");
    TandemSeats.NoteDriver(car, n"seat_front_left", 1u);
    TandemVmAssert(!TandemSeats.PassengerSlides(car, false, false), "player 1 drove it and stepped out: we stay a passenger");
    TandemVmAssert(TandemSeats.PassengerSlides(car, true, false), "a quest's switch");
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, true), "our exit through the far door");
    TandemVmSetInt("you", 0);
    TandemVmAssert(TandemSeats.PassengerSlides(car, false, false), "out of a session: vanilla");
  }
}
