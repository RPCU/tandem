// scripts/tandem/Radio.reds outside the game: one radio in a car, its driver's
// (vehicles.md, "Radio"); a passenger's pick made the car's.

public class VmRadioCar extends VmCar {
  public let vmOn: Bool;
  public let vmStation: Uint32;

  public func IsRadioReceiverActive() -> Bool {
    return this.vmOn;
  }

  public func GetCurrentRadioIndex() -> Uint32 {
    return this.vmStation;
  }

  public func GetRadioReceiverTrackName() -> CName {
    return n"None";
  }

  public func ToggleRadioReceiver(toggle: Bool) -> Void {
    this.vmOn = toggle;
  }

  public func SetRadioReceiverStation(stationIndex: Uint32) -> Void {
    this.vmStation = stationIndex;
  }

  private let m_ranTo: Int32;

  // The radio events queued since the last run, as the game's own
  // VehicleComponent.OnVehicleRadioEvent runs them: how many.
  public func Run() -> Int32 {
    let ran = 0;
    let events = TandemVmQueued(this);
    while this.m_ranTo < ArraySize(events) {
      let event = events[this.m_ranTo] as VehicleRadioEvent;
      this.m_ranTo += 1;
      if IsDefined(event) {
        this.vmOn = event.toggle;
        if event.setStation {
          this.vmStation = Cast<Uint32>(event.station);
        }
        ran += 1;
      }
    }
    return ran;
  }
}

public class VmRadioSystem extends VmTandemSystem {
  public let vmCopies: array<EntityID>;

  public func You() -> Uint32 {
    return 1u;
  }

  public func PlayerOfPuppet(id: EntityID) -> Uint32 {
    let i = 0;
    while i < ArraySize(this.vmPuppets) {
      if this.vmPuppets[i].GetEntityID() == id {
        return this.vmPlayers[i];
      }
      i += 1;
    }
    return 0u;
  }

  public func CarCopies() -> array<EntityID> {
    return this.vmCopies;
  }
}

public abstract class VmStubsRadio {
  // A player's radio as heard: "radio:N" the times it changed, "radioOn:N",
  // "radioStation:N".
  public static func TandemNative_RemoteRadioChanges(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"radio:\(player)");
  }

  public static func TandemNative_RemoteRadioOn(player: Uint32) -> Bool {
    return TandemVmGetInt(s"radioOn:\(player)") != 0;
  }

  public static func TandemNative_RemoteRadioStation(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"radioStation:\(player)");
  }

  public static func TandemNative_RemoteRadioTrack(player: Uint32) -> CName {
    return n"None";
  }

  public static func TandemNative_RemoteRadioTrackAge(player: Uint32) -> Float {
    return -1.0;
  }

  public static func TandemNative_RadioSongMs(car: ref<Entity>) -> Int32 {
    return -1;
  }

  public static func TandemNative_RadioSongWhy(car: ref<Entity>) -> String {
    return "a test";
  }

  public static func TandemNative_SendVehicleRadio(on: Bool, station: Int32, track: CName, trackStarted: Bool, songMs: Int32) -> Void {
    TandemVmSetInt("radioSent", TandemVmGetInt("radioSent") + 1);
    TandemVmSetStr("radioSaid", s"\(on) \(station)");
  }
}

@addMethod(TandemRadio)
public func VmTestRide(car: wref<VehicleObject>, driver: Uint32, now: Float, picked: Bool) -> Void {
  this.Ride(car, driver, now, picked);
}

@addMethod(TandemRadio)
public func VmTestPicks(car: wref<VehicleObject>, riders: array<Uint32>) -> Void {
  this.TakePicks(car, riders);
}

@addMethod(TandemRadio)
public func VmTestSilence(copies: array<EntityID>, ours: EntityID) -> Void {
  this.SilenceCopies(copies, ours);
}

@addMethod(TandemRadio)
public func VmTestDriver(car: ref<VehicleObject>, system: ref<TandemSystem>) -> Uint32 {
  return this.DriverOf(car, system);
}

public class TandemVmTestRadio {
  private static func Car() -> ref<VmRadioCar> {
    VmScene.Reset();
    TandemVmSetInt("radioSent", 0);
    TandemVmSetStr("radioSaid", "");
    let p = 2;
    while p <= 3 {
      TandemVmSetInt(s"radio:\(p)", 0);
      TandemVmSetInt(s"radioOn:\(p)", 0);
      TandemVmSetInt(s"radioStation:\(p)", 0);
      p += 1;
    }
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let car = new VmRadioCar();
    TandemVmPlace(car, EntityID.FromHash(8100ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    return car;
  }

  private static func Radio() -> ref<TandemRadio> {
    let radio = new TandemRadio();
    radio.Start(GetGameInstance());
    return radio;
  }

  private static func Says(player: Int32, on: Bool, station: Int32) -> Void {
    TandemVmSetInt(s"radio:\(player)", TandemVmGetInt(s"radio:\(player)") + 1);
    TandemVmSetInt(s"radioOn:\(player)", on ? 1 : 0);
    TandemVmSetInt(s"radioStation:\(player)", station);
  }

  // The passenger's game: its pick told once, 0.5 s on, as the car plays it
  // then; the last of two picks alone; none when it is the driver's already.
  public static func TestAPassengersPickIsTold() -> Void {
    let car = TandemVmTestRadio.Car();
    let radio = TandemVmTestRadio.Radio();
    TandemVmTestRadio.Says(2, true, 4);
    radio.VmTestRide(car, 2u, 10.0, false);
    car.Run();
    TandemVmAssert(car.vmOn && car.vmStation == 4u, "the driver's station");
    TandemVmEqualInt(TandemVmGetInt("radioSent"), 0, "nothing of ours to say");
    car.vmStation = 7u;
    radio.VmTestRide(car, 2u, 20.0, true);
    TandemVmEqualInt(TandemVmGetInt("radioSent"), 0, "not at once");
    car.vmStation = 8u;
    radio.VmTestRide(car, 2u, 20.25, true);
    radio.VmTestRide(car, 2u, 20.5, false);
    TandemVmEqualInt(TandemVmGetInt("radioSent"), 0, "picked again: from that one");
    radio.VmTestRide(car, 2u, 20.75, false);
    TandemVmEqualStr(TandemVmGetStr("radioSaid"), "true 8", "the last pick");
    radio.VmTestRide(car, 2u, 21.0, false);
    radio.VmTestRide(car, 2u, 30.0, false);
    TandemVmEqualInt(TandemVmGetInt("radioSent"), 1, "said once");
    TandemVmAssert(car.vmStation == 8u, "kept until the driver's word");
    TandemVmTestRadio.Says(2, true, 8);
    radio.VmTestRide(car, 2u, 31.0, false);
    TandemVmEqualInt(car.Run(), 0, "the driver's word is our pick: nothing to set");
    radio.VmTestRide(car, 2u, 40.0, true);
    radio.VmTestRide(car, 2u, 40.5, false);
    TandemVmEqualInt(TandemVmGetInt("radioSent"), 1, "the driver's own station picked: nothing to say");
    car.vmOn = false;
    radio.VmTestRide(car, 2u, 50.0, true);
    radio.VmTestRide(car, 2u, 50.5, false);
    TandemVmEqualStr(TandemVmGetStr("radioSaid"), "false -1", "turned off");
  }

  // The driver's game: what a rider said before it got in is no pick, its
  // word after that is; not of who got out.
  public static func TestTheDriversCarTakesAPick() -> Void {
    let car = TandemVmTestRadio.Car();
    let radio = TandemVmTestRadio.Radio();
    car.vmOn = true;
    car.vmStation = 4u;
    TandemVmTestRadio.Says(2, true, 9);
    radio.VmTestPicks(car, [2u]);
    TandemVmEqualInt(car.Run(), 0, "its own car's radio, before it got in");
    TandemVmTestRadio.Says(2, true, 7);
    radio.VmTestPicks(car, [2u]);
    TandemVmEqualInt(car.Run(), 1, "its pick");
    TandemVmAssert(car.vmStation == 7u, "the car's now");
    radio.VmTestPicks(car, [2u]);
    TandemVmEqualInt(car.Run(), 0, "once");
    let nobody: array<Uint32>;
    radio.VmTestPicks(car, nobody);
    TandemVmTestRadio.Says(2, true, 3);
    radio.VmTestPicks(car, [2u]);
    TandemVmEqualInt(car.Run(), 0, "out and in again: said outside");
    TandemVmTestRadio.Says(2, true, 500);
    radio.VmTestPicks(car, [2u]);
    TandemVmEqualInt(car.Run(), 0, "a station our game lacks");
    TandemVmTestRadio.Says(2, false, -1);
    radio.VmTestPicks(car, [2u]);
    car.Run();
    TandemVmAssert(!car.vmOn, "turned off by the passenger");
  }

  // A partner's car: whoever is at the wheel, not whose car it is; nobody
  // there: its owner.
  public static func TestTheRadioIsTheWheels() -> Void {
    let car = TandemVmTestRadio.Car();
    let radio = TandemVmTestRadio.Radio();
    let system = new VmRadioSystem();
    let judy = VmScene.Npc(8102ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    system.Puppet(3u, judy);
    let mounting = new VmHackMounting();
    TandemVmSet("GetMountingFacility", mounting);
    system.vmCarOwner = 2u;
    TandemVmEqualInt(Cast<Int32>(radio.VmTestDriver(car, system)), 2, "nobody at the wheel: the owner's");
    mounting.Sit(EntityID.FromHash(8102ul), EntityID.FromHash(8100ul), n"seat_front_left");
    TandemVmEqualInt(Cast<Int32>(radio.VmTestDriver(car, system)), 3, "another partner drives it");
    system.vmCarOwner = 0u;
    TandemVmEqualInt(Cast<Int32>(radio.VmTestDriver(car, system)), 3, "our own car, a partner at its wheel");
  }

  // A copy lent to us keeps its radio while we sit in it, at the wheel too.
  public static func TestALentCarIsNotSilenced() -> Void {
    let car = TandemVmTestRadio.Car();
    let radio = TandemVmTestRadio.Radio();
    let id = EntityID.FromHash(8100ul);
    car.vmOn = true;
    radio.VmTestSilence([id], id);
    TandemVmAssert(car.vmOn, "ours to hear");
    radio.VmTestSilence([id], EntityID.FromHash(0ul));
    TandemVmAssert(!car.vmOn, "nobody of ours aboard: quiet");
  }
}
