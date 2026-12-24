// The seats (scripts/tandem/Seats.reds): a passenger's switch to the free
// driver's seat (TandemSeats.PassengerSlides, read by our wrap of
// VehicleTransition.PassangerSwitchSeatsCondition).
// The mounting facility: what it was asked, and the one body mounted here.
public class VmMounting extends IMountingFacility {
  public let vmMounts: Int32;
  public let vmUnmounts: Int32;
  public let vmOurs: EntityID;

  public final func Mount(mountEvent: ref<MountingRequest>) -> Void {
    this.vmMounts += 1;
  }

  public final func Unmount(unmountEvent: ref<UnmountingRequest>) -> Void {
    this.vmUnmounts += 1;
  }

  // The car our V rides in.
  public final func GetMountingInfoSingleWithObjects(opt child: ref<GameObject>, opt parent: ref<GameObject>, opt slotId: MountingSlotId) -> MountingInfo {
    let info: MountingInfo;
    info.parentId = this.vmOurs;
    return info;
  }

  public static func Register() -> ref<VmMounting> {
    let mounting = new VmMounting();
    mounting.vmOurs = EntityID.FromHash(0ul);
    TandemVmSet("GetMountingFacility", mounting);
    return mounting;
  }
}

public class TandemVmTestSeats {
  // Player 2's puppet at the wheel of the copy 9300.
  private static func Driver(seated: Bool) -> ref<TandemPuppet> {
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    puppet.id = EntityID.FromHash(7300ul);
    puppet.car = EntityID.FromHash(9300ul);
    puppet.seatedSlot = n"seat_front_left";
    puppet.seatedIn = EntityID.FromHash(seated ? 9300ul : 0ul);
    puppet.wantsSeat = !seated;
    return puppet;
  }

  // A copy just spawned reads at the world's origin: nobody is mounted in it
  // (the puppet would keep the place it stood at, beside its car).
  public static func TestACopyNotYetInItsPlaceIsWaitedFor() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 2);
    let puppet = TandemVmTestSeats.Driver(false);
    system.Visibility();
    TandemSeats.TrySeat(system, puppet);
    TandemVmEqualInt(mounting.vmMounts, 0, "nobody mounted in a copy at the world's origin");
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 0, "its seats not looked at yet");
    TandemVmAssert(puppet.wantsSeat && puppet.seatRetryAt > system.Now(), "asked again soon");
    // In its place: its seats are looked at (this scene's car has none: the
    // puppet hidden until one frees).
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(-1055.6, 2070.1, 13.3, 1.0));
    TandemSeats.TrySeat(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 1, "its seats looked at once it stands in its place");
  }

  // A driver off its seat is put out and in, as a passenger is: mounted
  // again in place it stayed beside its car.
  public static func TestADriverOffItsSeatIsPutOutAndIn() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    let puppet = TandemVmTestSeats.Driver(true);
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "out of the seat");
    TandemVmEqualInt(mounting.vmMounts, 0, "not mounted in place");
    TandemVmAssert(puppet.wantsSeat && !EntityID.IsDefined(puppet.seatedIn), "seated on a later frame");
  }

  // In the car our own V rides in no seat is left empty: its driver's would
  // put our V at the wheel.
  public static func TestTheDriverOfOurRideIsNeverPutOut() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    mounting.vmOurs = EntityID.FromHash(9300ul);
    let puppet = TandemVmTestSeats.Driver(true);
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmEqualInt(mounting.vmUnmounts, 0, "the seat never empty");
    TandemVmEqualInt(mounting.vmMounts, 1, "mounted in place");
    TandemVmAssert(puppet.seatedIn == EntityID.FromHash(9300ul), "still seated");
  }

  // A copy that never gets its place ends the wait: seated all the same (the
  // seat's check puts it right), never standing beside its car for good.
  public static func TestTheWaitForAPlaceEnds() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    VmMounting.Register();
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 2);
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    TandemSeats.TrySeat(system, puppet);
    TandemVmSetTime(101.0);
    TandemSeats.TrySeat(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 0, "waited for, a second in");
    TandemVmSetTime(102.5);
    TandemSeats.TrySeat(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 1, "its seats looked at after 2 s, placed or not");
  }

  // A copy deleted before its driver sat in it: another one after 2 s; one
  // still spawning, or streamed out, is waited for.
  public static func TestACopyGoneWhileWaitedForIsSpawnedAgain() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmMounting.Register();
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 2);
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    TandemVmAssert(!TandemSeats.CopyGone(system, puppet, true), "spawning: waited for");
    TandemVmAssert(!TandemSeats.CopyGone(system, puppet, false), "gone: not at once");
    TandemVmSetTime(101.0);
    TandemVmAssert(!TandemSeats.CopyGone(system, puppet, false), "a second in: not yet");
    TandemVmSetTime(102.5);
    TandemVmAssert(TandemSeats.CopyGone(system, puppet, false), "gone for 2 s: another one");
    TandemVmAssert(!TandemSeats.CopyGone(system, puppet, false), "and the new one's own time");
  }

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

  // gunprobe 75: seated from 233 m away, its game loading, the puppet stood
  // through the roof for 6 s, drawn in the last pose heard. Hidden until a
  // newer one; from beside the car, never.
  public static func TestSeatedFromAfarWaitsForItsPose() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let far = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(233.0, 5.0, 0.0, 1.0));
    let near = VmScene.Car(9301ul, t"Vehicle.Car", new Vector4(5.0, 5.0, 0.0, 1.0));
    let puppet = TandemVmTestSeats.Driver(false);
    TandemVmSetTime(100.0);
    TandemVmSetInt("posed", 5000000);
    TandemSeats.HideLate(system, puppet, body, near);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 0, "from beside the car: shown");
    TandemSeats.HideLate(system, puppet, body, far);
    TandemVmEqualStr(system.vmVisibility.vmLog[0], "+2 latepose", "from afar: hidden");
    TandemVmSetTime(106.0);
    TandemSeats.LatePose(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 1, "its game loading: still hidden");
    TandemVmSetInt("posed", 11000000);
    TandemSeats.LatePose(system, puppet);
    TandemVmEqualStr(system.vmVisibility.vmLog[1], "-2 latepose", "its pose of the seat: shown");
    TandemSeats.LatePose(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 2, "once");
    // No newer pose ever comes: shown all the same after 20 s.
    TandemVmSetTime(200.0);
    TandemSeats.HideLate(system, puppet, body, far);
    TandemVmSetTime(219.0);
    TandemSeats.LatePose(system, puppet);
    TandemVmEqualInt(ArraySize(system.vmVisibility.vmLog), 3, "19 s in: hidden");
    TandemVmSetTime(220.5);
    TandemSeats.LatePose(system, puppet);
    TandemVmEqualStr(system.vmVisibility.vmLog[3], "-2 latepose", "20 s: shown whatever happens");
  }

  // Hidden for its pose of the seat, and in the middle of it: its body built
  // again (a stand-in, a respawn), its player out of the car, dead there
  // (it stays seated, its game says no pose). Never hidden for good.
  public static func TestHiddenLateThenBuiltAgainOutOrDead() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    VmMounting.Register();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let far = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(233.0, 5.0, 0.0, 1.0));
    TandemVmSetInt("posed", 5000000);
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    TandemSeats.HideLate(system, puppet, body, far);
    // (No V of ours in this scene: SpawnPuppet stops once the old body went.)
    system.VmSpawn(2u);
    TandemVmAssert(ArrayContains(system.vmVisibility.vmLog, "-2 latepose"), "built again: the new body is shown");
    ArrayClear(system.vmVisibility.vmLog);
    puppet = TandemVmTestSeats.Driver(false);
    TandemSeats.HideLate(system, puppet, body, far);
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(ArrayContains(system.vmVisibility.vmLog, "-2 latepose"), "out of the car: shown");
    TandemVmAssert(puppet.latePoseAt == 0.0, "waited for no more");
    ArrayClear(system.vmVisibility.vmLog);
    puppet = TandemVmTestSeats.Driver(false);
    TandemSeats.HideLate(system, puppet, body, far);
    TandemVmSetTime(121.0);
    TandemSeats.LatePose(system, puppet);
    TandemVmAssert(ArrayContains(system.vmVisibility.vmLog, "-2 latepose"), "dead in its seat, no pose: shown after 20 s");
  }
}

@addMethod(TandemSystem)
public func VmSpawn(player: Uint32) -> Void {
  this.SpawnPuppet(player, "Rook", 2);
}

// core/src/puppet_rules.cpp SeatPoseLate (kSeatPoseUs, kSeatPoseWait).
public abstract class VmStubsSeats {
  public static func TandemPuppetRules_SeatPoseLate(posed: Uint64, seatPosed: Uint64, since: Float) -> Bool {
    return seatPosed != 0ul && posed <= seatPosed + 300000ul && since < 20.0;
  }

  public static func TandemNative_RemotePoseUs(player: Uint32) -> Uint64 {
    return Cast<Uint64>(TandemVmGetInt("posed"));
  }
}
