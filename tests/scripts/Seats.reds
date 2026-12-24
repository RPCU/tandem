// The seats (scripts/tandem/Seats.reds): a passenger's switch to the free
// driver's seat (TandemSeats.PassengerSlides, read by our wrap of
// VehicleTransition.PassangerSwitchSeatsCondition).
// The mounting facility: what it was asked, and the one body mounted here.
public class VmMounting extends IMountingFacility {
  public let vmMounts: Int32;
  public let vmUnmounts: Int32;
  public let vmOurs: EntityID;
  public let vmOurSlot: CName;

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
    info.slotId.id = this.vmOurSlot;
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

  // Its player gets out while the puppet is out of its seat to be seated
  // again: the controller the seat had detached is put back (the partner
  // stood frozen on foot until its next seat).
  public static func TestGettingOutWhileOutOfTheSeatGivesTheControllerBack() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(true);
    // As it was on foot before the seat: nothing told the script otherwise.
    puppet.controlled = true;
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmAssert(!puppet.controlled, "the seat had detached it");
    // Its Seat "on foot" lands in the gap.
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(!puppet.wantsSeat && !puppet.seatFromFoot, "on foot, no seat waited for");
    TandemVmAssert(puppet.reattachAt > 100.0, "its controller is put back");
    TandemVmEqualInt(mounting.vmMounts, 0, "never mounted again");
  }

  // Gone, or its body built again, in the middle of either wait: nothing of
  // the old body is seated later, and the new one starts afresh.
  public static func TestLeavingWhileOutOfTheSeat() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    let puppet = TandemVmTestSeats.Driver(true);
    system.VmHold(puppet);
    TandemSeats.Remount(system, puppet, body, car);
    system.VmLeave(2u);
    TandemVmEqualInt(system.VmHeld(), 0, "no puppet of theirs left to seat");
    TandemVmEqualInt(mounting.vmMounts, 0, "never mounted again");
    TandemVmEqualInt(mounting.vmUnmounts, 1, "unmounted once");
  }

  // Its player gets out while its car's copy has no place yet: it was never
  // mounted, its controller never left it.
  public static func TestGettingOutWhileTheCopyIsWaitedFor() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    let mounting = VmMounting.Register();
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 2);
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    puppet.controlled = true;
    TandemSeats.TrySeat(system, puppet);
    TandemVmAssert(puppet.copyWaitAt > 0.0, "waited for");
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(!puppet.wantsSeat && puppet.copyWaitAt == 0.0, "the wait ends with the seat");
    TandemVmAssert(puppet.controlled && puppet.reattachAt == 0.0, "its controller stays");
    TandemVmEqualInt(mounting.vmMounts, 0, "never mounted");
  }

  // A car taken from the street is the world's: streamed out, no copy of it
  // is spawned where it will stand again.
  public static func TestACarOfTheWorldIsNotSpawnedAgain() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmMounting.Register();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    puppet.carOurs = false;
    TandemSeats.CopyReady(system, puppet, body, null, 2u);
    TandemVmSetTime(105.0);
    TandemSeats.CopyReady(system, puppet, body, null, 2u);
    TandemVmAssert(puppet.car == EntityID.FromHash(9300ul), "its body is waited for, 5 s in");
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

  // Out of the wheel for a moment, the car is still its driver's: followed
  // by their word, and its wheel given to nobody else. Not once they got out.
  public static func TestTheWheelStaysTheirsWhileOutOfIt() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmMounting.Register();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    let id = EntityID.FromHash(9300ul);
    let puppet = TandemVmTestSeats.Driver(true);
    system.VmHold(puppet);
    TandemVmAssert(system.DrivenByOther(id, 3u), "driven");
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmAssert(!EntityID.IsDefined(puppet.seatedIn) && system.DrivenByOther(id, 3u), "out of it for a moment: still theirs");
    TandemVmAssert(!system.DrivenByOther(id, 2u), "no other than its driver");
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(!system.DrivenByOther(id, 3u), "they got out: nobody's");
    TandemVmAssert(!system.DrivenByOther(EntityID.FromHash(0ul), 3u), "no car: nobody's");
  }

  // Out of a lent car for a moment: the wheel is still held against our way
  // in by the passenger's door (WayIn), and the car is theirs to move, unless
  // our own V took the wheel meanwhile.
  public static func TestALentCarWhileItsDriverIsOutOfIt() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let lent = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    let puppet = TandemVmTestSeats.Driver(true);
    // A car that is not their own.
    puppet.car = EntityID.FromHash(0ul);
    TandemSeats.Remount(system, puppet, body, lent);
    TandemVmAssert(TandemSeats.HeldCar(puppet) == EntityID.FromHash(9300ul), "its wheel still held");
    mounting.vmOurs = EntityID.FromHash(9300ul);
    mounting.vmOurSlot = n"seat_front_right";
    TandemVmAssert(!TandemSeats.WeDrive(GetGameInstance(), puppet, lent), "we ride beside: theirs to move");
    mounting.vmOurSlot = n"seat_front_left";
    TandemVmAssert(TandemSeats.WeDrive(GetGameInstance(), puppet, lent), "we took the wheel: ours");
    puppet.seatedIn = EntityID.FromHash(9300ul);
    TandemVmAssert(!TandemSeats.WeDrive(GetGameInstance(), puppet, lent), "seated at it: theirs");
  }

  // The driver of the car our own V rides in: put out and in too, the
  // game's switch to its empty seat refused (PassengerSlides). Not noted at
  // that wheel, the switch would put our V there: mounted in place.
  public static func TestTheDriverOfOurRideIsPutOutAndIn() -> Void {
    VmScene.Reset();
    TandemVmSetInt("you", 1);
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    mounting.vmOurs = EntityID.FromHash(9300ul);
    let puppet = TandemVmTestSeats.Driver(true);
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmEqualInt(mounting.vmUnmounts, 0, "not noted at the wheel: its seat never empty");
    TandemVmEqualInt(mounting.vmMounts, 1, "mounted in place");
    TandemSeats.NoteDriver(car, n"seat_front_left", 2u);
    TandemSeats.Remount(system, puppet, body, car);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "noted: out of the seat");
    TandemVmAssert(puppet.wantsSeat && !EntityID.IsDefined(puppet.seatedIn), "seated on a later frame");
    TandemVmAssert(!TandemSeats.PassengerSlides(car, false, false, false), "our V stays a passenger meanwhile");
    TandemVmSetInt("you", 0);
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

  // Player 2 at the wheel of the copy 9300 of its car, its body built again,
  // its seat then said in `vehicle` (1: that car, 2: a bike of its own).
  private static func BuiltAgainIn(vehicle: Int32, out system: ref<VmTandemSystem>) -> ref<TandemPuppet> {
    VmScene.Reset();
    system = VmTandemSystem.Register();
    system.Visibility();
    VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(9.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 2);
    TandemVmSetInt("seatVehicle", 1);
    TandemVmSetTime(100.0);
    let old = TandemVmTestSeats.Driver(true);
    old.carOurs = true;
    old.carRecord = t"Vehicle.Car";
    system.VmHold(old);
    TandemVmSetInt("seatVehicle", vehicle);
    system.VmSpawn(2u);
    let puppet = system.VmFirst();
    TandemVmAssert(puppet.car == EntityID.FromHash(9300ul), "the new body has the copy for now");
    return puppet;
  }

  // Out of its car and into another vehicle of its own while its body was
  // built again: the getting out was never read. That car is left where it
  // stands, and the other gets its own copy.
  public static func TestAnotherVehicleWhileItsBodyIsBuiltAgain() -> Void {
    let system: ref<VmTandemSystem>;
    let puppet = TandemVmTestSeats.BuiltAgainIn(2, system);
    let car = GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(9300ul)) as GameObject;
    TandemVmSetInt("placeAsked", 0);
    TandemSeats.FollowCar(system, puppet, car);
    TandemVmEqualInt(TandemVmGetInt("placeAsked"), 0, "the car does not go where the bike is");
    TandemVmSetInt("creates", 1);
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(EntityID.IsDefined(puppet.car) && puppet.car != EntityID.FromHash(9300ul), "a copy of its bike, not the car it left");
    TandemVmAssert(puppet.carRecord == t"Vehicle.Bike", "and known as such");
    TandemVmAssert(system.VmLeft(EntityID.FromHash(9300ul)), "the car is parked, as when it gets out of it");
    TandemVmAssert(puppet.wantsSeat, "seated in the bike once it is there");
    TandemVmSetInt("seatVehicle", 0);
    TandemVmSetInt("seatOwner", 0);
  }

  // Still in the same car: its copy is kept (another beside it made two cars
  // in one place).
  public static func TestTheSameCarWhileItsBodyIsBuiltAgain() -> Void {
    let system: ref<VmTandemSystem>;
    let puppet = TandemVmTestSeats.BuiltAgainIn(1, system);
    TandemVmSetInt("placeAsked", 0);
    TandemSeats.FollowCar(system, puppet, GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(9300ul)) as GameObject);
    TandemVmEqualInt(TandemVmGetInt("placeAsked"), 1, "it goes where its player drives it");
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(puppet.car == EntityID.FromHash(9300ul), "the same copy");
    TandemVmAssert(!system.VmLeft(EntityID.FromHash(9300ul)), "not parked");
    TandemVmAssert(puppet.wantsSeat, "the new body seated in it");
    TandemVmSetInt("seatVehicle", 0);
    TandemVmSetInt("seatOwner", 0);
  }
}

@addMethod(TandemSystem)
public func VmSpawn(player: Uint32) -> Void {
  this.SpawnPuppet(player, "Rook", 2);
}

@addMethod(TandemSystem)
public func VmFirst() -> ref<TandemPuppet> {
  return ArraySize(this.m_puppets) > 0 ? this.m_puppets[0] : null;
}

@addMethod(TandemSystem)
public func VmLeft(car: EntityID) -> Bool {
  for leaving in this.m_leaving {
    if leaving.car == car {
      return true;
    }
  }
  return false;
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

@addMethod(TandemSystem)
public func VmHold(puppet: ref<TandemPuppet>) -> Void {
  ArrayPush(this.m_puppets, puppet);
}

@addMethod(TandemSystem)
public func VmHeld() -> Int32 {
  return ArraySize(this.m_puppets);
}

@addMethod(TandemSystem)
public func VmLeave(player: Uint32) -> Void {
  this.RemovePuppet(player);
}

public abstract class VmStubsSeatGap {
  public static func TandemPuppetRules_ReattachDelay(sinceHardExit: Float) -> Float {
    return sinceHardExit >= 0.0 && sinceHardExit < 2.0 ? 0.1 : 0.5;
  }

  public static func TandemNative_ClearMirrors() -> Void {}

  public static func TandemNative_PoseBind(player: Uint32, entity: ref<Entity>) -> Void {}

  public static func TandemNative_SeatMoving(player: Uint32, moving: Bool) -> Void {}

  public static func TandemNative_PuppetRecord(body: Int32) -> String {
    return "Character.Puppet";
  }

  public static func TandemNative_RegisterPuppet(player: Uint32, id: EntityID) -> Void {}

  public static func TandemRemoteRules_IsRemoteSlot(slot: CName) -> Bool {
    return Equals(slot, n"tandemRemote");
  }

  // Where a partner's vehicle is: not said yet, the asking counted.
  public static func TandemNative_RemoteVehiclePosition(player: Uint32) -> Vector4 {
    TandemVmSetInt("placeAsked", TandemVmGetInt("placeAsked") + 1);
    return Vector4(0.0, 0.0, 0.0, 0.0);
  }

  public static func TandemNative_RemoteVehicleOrientation(player: Uint32) -> Quaternion {
    return Quaternion(0.0, 0.0, 0.0, 1.0);
  }
}
