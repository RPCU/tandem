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

// The engine as the logs show it: what it is asked takes effect only when it
// lands (Land); an unmount of a body not mounted does nothing.
public class VmLateMounting extends VmMounting {
  // Each: the car mounted in, none: taken out.
  public let vmAsked: array<EntityID>;
  public let vmIn: EntityID;

  public final func Mount(mountEvent: ref<MountingRequest>) -> Void {
    this.vmMounts += 1;
    ArrayPush(this.vmAsked, mountEvent.lowLevelMountingInfo.parentId);
  }

  public final func Unmount(unmountEvent: ref<UnmountingRequest>) -> Void {
    this.vmUnmounts += 1;
    ArrayPush(this.vmAsked, EntityID.FromHash(0ul));
  }

  // Everything asked so far lands, in its order.
  public func Land() -> Void {
    for asked in this.vmAsked {
      this.vmIn = asked;
    }
    ArrayClear(this.vmAsked);
  }

  public final func GetMountingInfoSingleWithIds(opt child: EntityID, opt parent: EntityID, opt slotId: MountingSlotId) -> MountingInfo {
    let info: MountingInfo;
    info.childId = child;
    info.parentId = this.vmIn;
    info.slotId.id = n"seat_front_left";
    return info;
  }

  public final func IsMountedToAnything(child: EntityID) -> Bool {
    return EntityID.IsDefined(this.vmIn);
  }

  public static func Late() -> ref<VmLateMounting> {
    let mounting = new VmLateMounting();
    mounting.vmOurs = EntityID.FromHash(0ul);
    mounting.vmIn = EntityID.FromHash(0ul);
    TandemVmSet("GetMountingFacility", mounting);
    return mounting;
  }
}

// An NPC's behaviour tree, as far as it keeps the mount it was last asked for
// (`deaf`: whatever it is told). (The game declares the argument an
// ISerializable; the VM gives none back out of a variant.)
public class VmSeatMind extends AIHumanComponent {
  public let vmRequest: ref<MountEventData>;
  public let vmDeaf: Bool;

  public final func SetBehaviorArgument(n: CName, nv: Variant) -> Void {
    if Equals(n, n"MountRequest") && !this.vmDeaf {
      this.vmRequest = FromVariant<ref<MountEventData>>(nv);
    }
  }

  public final const func GetBehaviorArgument(n: CName) -> Variant {
    return ToVariant(this.vmRequest);
  }

  public final const func InvokeBehaviorCallback(cbName: CName) -> Void {
    TandemVmSetInt("mindAsked", TandemVmGetInt("mindAsked") + 1);
  }
}

@addMethod(ScriptedPuppet)
public func VmMinds(deaf: Bool) -> ref<VmSeatMind> {
  let mind = new VmSeatMind();
  mind.vmRequest = new MountEventData();
  mind.vmDeaf = deaf;
  this.m_aiController = mind;
  return mind;
}

public class TandemVmTestSeats {
  // seat-exit-in-wait on round-2 (2026-12-24): taken out before its mind had
  // let go of the mount, it was put back in the car every 0.27 s. Its request
  // is taken off as it is taken out, and again when it comes after that; none
  // while its seat is its own.
  public static func TestTakenOutItsMindForgetsTheMount() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    let body = GameInstance.FindEntityByID(GetGameInstance(), puppet.id) as ScriptedPuppet;
    let mind = body.VmMinds(false);
    mounting.Land();
    TandemVmSetTime(100.1);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(IsDefined(mind.vmRequest), "in its seat: left alone");
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(!IsDefined(mind.vmRequest), "out: forgotten");
    mind.vmRequest = new MountEventData();
    mounting.Land();
    TandemVmSetTime(100.2);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(!IsDefined(mind.vmRequest), "come late: forgotten too");
    TandemVmAssert(TandemVmGetInt("mindAsked") >= 2, "its conditions asked again");
  }

  // On foot and back in the car by itself, whatever it was told: taken out the
  // first time, a new body the second, said, even one that was given one.
  public static func TestBackInTheCarTwiceGetsANewBody() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    mounting.Land();
    TandemVmSetTime(100.1);
    TandemSeats.Settle(system, puppet);
    ArrayPush(system.m_seatRebuilt, 2u);
    TandemSeats.Reseat(system, puppet);
    mounting.Land();
    TandemVmSetTime(100.2);
    TandemSeats.Settle(system, puppet);
    let i = 1;
    while i <= 2 {
      mounting.vmIn = EntityID.FromHash(9300ul);
      TandemVmSetTime(100.1 + 0.27 * Cast<Float>(i));
      TandemSeats.Settle(system, puppet);
      TandemVmAssert(Equals(ArrayContains(system.VmTestRebuilds(), 2u), i == 2), "a new body at the second");
      mounting.Land();
      TandemVmSetTime(100.13 + 0.27 * Cast<Float>(i));
      TandemSeats.Settle(system, puppet);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    let kept = 0;
    for player in system.m_seatRebuilt {
      kept += player == 2u ? 1 : 0;
    }
    TandemVmEqualInt(kept, 1, "noted once");
  }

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

  // Player 2's puppet, its mount in the car 9300 just asked for.
  private static func JustSeated(out system: ref<VmTandemSystem>, out mounting: ref<VmLateMounting>) -> ref<TandemPuppet> {
    VmScene.Reset();
    system = VmTandemSystem.Register();
    mounting = VmLateMounting.Late();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(9.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    TandemVmSetInt("fallbacks", 0);
    let puppet = TandemVmTestSeats.Driver(true);
    system.VmHold(puppet);
    TandemSeats.Mount(system, puppet, body, car, n"seat_front_left");
    return puppet;
  }

  // seat-exit-in-wait, 2026-12-24: put out to be seated again before its
  // mount had landed, then on foot: the mount lands, and it is taken out. It
  // sat in the car for good, our controller driving it away.
  public static func TestAMountThatLandsAfterItGotOutIsUndone() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    let body = GameInstance.FindEntityByID(GetGameInstance(), puppet.id) as GameObject;
    TandemSeats.OutToWait(system, puppet, body);
    TandemVmEqualInt(mounting.vmUnmounts, 0, "nothing to take it out of yet: not asked");
    TandemSeats.Reseat(system, puppet);
    TandemVmSetTime(100.1);
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 0, "its mount still on its way");
    mounting.Land();
    TandemVmSetTime(100.15);
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "landed: taken out");
    TandemVmAssert(!puppet.controlled && puppet.reattachAt > 100.15, "its controller comes back after");
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "asked once while that is on its way");
    mounting.Land();
    TandemVmSetTime(100.2);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(TandemSeats.Seen(system, puppet) == 0 && puppet.seatFlight == 0, "out by the engine too");
  }

  // The same mount, long after, with nothing on its way: undone too.
  public static func TestAMountThatLandsLongAfterIsUndone() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    TandemSeats.Reseat(system, puppet);
    TandemVmSetTime(103.0);
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(puppet.seatFlight, 0, "its mount counted as lost");
    mounting.Land();
    TandemVmSetTime(110.0);
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "taken out all the same");
  }

  // Seated by our word, never by the engine: its seat asked for anew. A car
  // that goes with it in it is the same.
  public static func TestASeatTheEngineDoesNotGiveIsAskedForAnew() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    TandemVmSetTime(100.5);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(EntityID.IsDefined(puppet.seatedIn), "half a second: waited for");
    TandemVmSetTime(101.1);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(puppet.wantsSeat && !EntityID.IsDefined(puppet.seatedIn), "a second: anew");
    TandemVmEqualInt(puppet.settleTries, 1, "counted");
  }

  // Not mounted again while it is still in the seat it was taken out of: that
  // mount would land after it is out.
  public static func TestNoMountWhileStillInTheCar() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    let body = GameInstance.FindEntityByID(GetGameInstance(), puppet.id) as GameObject;
    let car = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9300ul)) as GameObject;
    mounting.Land();
    TandemSeats.OutToWait(system, puppet, body);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "asked out");
    TandemVmAssert(!IsDefined(TandemSeats.CopyReady(system, puppet, body, car, 2u)), "not out yet: waited for");
    mounting.Land();
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(IsDefined(TandemSeats.CopyReady(system, puppet, body, car, 2u)), "out: its seat");
  }

  // An engine that never lets go of it: five tries, then a new body, once.
  public static func TestAStuckBodyIsBuiltAgainOnce() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    mounting.Land();
    TandemSeats.Reseat(system, puppet);
    let i = 0;
    while i < 40 {
      TandemVmSetTime(101.0 + 0.5 * Cast<Float>(i));
      TandemSeats.Settle(system, puppet);
      ArrayClear(mounting.vmAsked);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once as a fallback");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "seat stuck: "), "by its id");
    TandemVmEqualInt(system.VmRebuilds(), 1, "a new body asked for once");
    TandemVmAssert(mounting.vmUnmounts > 6, "asked on and on all the same");
  }

  // Its player changed cars before the first mount had landed: no second mount
  // is asked meanwhile, and the first, landing after all, is undone though it
  // is not the car we last mounted it in.
  public static func TestAMountInTheCarBefore() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    let body = GameInstance.FindEntityByID(GetGameInstance(), puppet.id) as GameObject;
    let other = VmScene.Car(9400ul, t"Vehicle.Other", new Vector4(12.0, 5.0, 0.0, 1.0));
    TandemSeats.OutToWait(system, puppet, body);
    TandemVmAssert(!IsDefined(TandemSeats.CopyReady(system, puppet, body, other, 2u)), "the first on its way: waited for");
    TandemVmSetTime(101.1);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(IsDefined(TandemSeats.CopyReady(system, puppet, body, other, 2u)), "lost: the other car's");
    TandemSeats.Mount(system, puppet, body, other, n"seat_front_left");
    puppet.seatedIn = EntityID.FromHash(9400ul);
    puppet.wantsSeat = false;
    // The other car's never lands, the first car's does.
    mounting.vmIn = EntityID.FromHash(9300ul);
    TandemVmEqualInt(TandemSeats.Seen(system, puppet), 2, "in another car");
    TandemVmSetTime(102.2);
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "taken out of it");
    TandemVmAssert(puppet.wantsSeat && !EntityID.IsDefined(puppet.seatedIn), "its own seat asked for after");
  }

  // Mounted in its seat but drawn beside it whatever is tried: a new body
  // once; stuck again, left there, until it has sat right.
  public static func TestABodyDrawnBesideItsSeatIsBuiltAgainOnce() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    TandemSeats.OffForGood(system, puppet);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "a new body");
    mounting.Land();
    TandemVmSetTime(105.0);
    TandemSeats.Settle(system, puppet);
    TandemVmSetTime(107.0);
    TandemSeats.Settle(system, puppet);
    TandemSeats.OffForGood(system, puppet);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "not again: a mount that lands is not a body drawn right");
  }

  // The new body stands there, not dressed nor seated yet: it has proved
  // nothing, the mark stays (else built again without end).
  public static func TestANewBodyKeepsTheMark() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmLateMounting.Late();
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(9.0, 5.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    ArrayPush(system.m_seatRebuilt, 2u);
    let puppet = TandemVmTestSeats.Driver(false);
    puppet.wantsSeat = false;
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(ArraySize(system.m_seatRebuilt), 1, "never in a seat of ours: the mark stays");
    puppet.mountedCar = EntityID.FromHash(9300ul);
    puppet.seatFlightAt = 98.0;
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(ArraySize(system.m_seatRebuilt), 0, "out of one and on foot for a second: gone");
  }

  // Out of a train by our word, still in it by the engine's (its unmount
  // lost), never in a car of ours: taken out, then its car's seat. It was
  // waited for for good.
  public static func TestStillInTheTrainAfterTheRide() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmLateMounting.Late();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(9.0, 5.0, 0.0, 1.0));
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    VmScene.Car(9500ul, t"Vehicle.Train", new Vector4(8.0, 5.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    let puppet = TandemVmTestSeats.Driver(false);
    mounting.vmIn = EntityID.FromHash(9500ul);
    puppet.transitMode = 1;
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 0, "during the ride: the train's");
    puppet.transitMode = 0;
    TandemVmAssert(!IsDefined(TandemSeats.CopyReady(system, puppet, body, car, 2u)), "not mounted while in the train");
    TandemSeats.Settle(system, puppet);
    TandemVmEqualInt(mounting.vmUnmounts, 1, "taken out of it");
    mounting.Land();
    TandemVmSetTime(100.1);
    TandemSeats.Settle(system, puppet);
    TandemVmAssert(IsDefined(TandemSeats.CopyReady(system, puppet, body, car, 2u)), "then its car's seat");
  }

  // Leaving with its mount on its way: not deleted under it, taken out once it
  // lands; no vehicle may go under it meanwhile.
  public static func TestALeavingBodyWaitsForItsMount() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    // A passenger: the car is not its own.
    puppet.car = EntityID.FromHash(0ul);
    let car = EntityID.FromHash(9300ul);
    TandemVmAssert(TandemSeats.PuppetIn(system, car), "its mount on its way");
    TandemVmAssert(!TandemSeats.PuppetIn(system, EntityID.FromHash(9999ul)), "in no other");
    system.VmLeave(2u);
    let leaving = system.m_leaving[0];
    TandemVmAssert(TandemSeats.LeavesSeat(GetGameInstance(), leaving, 100.2), "waited for");
    TandemVmAssert(TandemSeats.PuppetIn(system, car), "nor its car deleted");
    mounting.Land();
    TandemVmAssert(TandemSeats.LeavesSeat(GetGameInstance(), leaving, 100.3), "landed: taken out first");
    TandemVmEqualInt(mounting.vmUnmounts, 1, "once");
    mounting.Land();
    TandemVmAssert(!TandemSeats.LeavesSeat(GetGameInstance(), leaving, 100.4), "out: it may go");
    TandemVmAssert(!TandemSeats.PuppetIn(system, car), "and its car");
  }

  // Its player leaves, or the session ends, with a request on its way: no
  // puppet is left for it to be set right on, and nothing is asked for.
  public static func TestTheEndWithARequestOnItsWay() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    TandemVmTestSeats.JustSeated(system, mounting);
    ArrayPush(system.m_seatRebuilt, 2u);
    system.RemoveAllPuppets();
    TandemVmEqualInt(system.VmHeld(), 0, "none left");
    TandemVmEqualInt(ArraySize(system.m_seatRebuilt), 0, "the next session starts afresh");
    TandemVmEqualInt(mounting.vmMounts, 1, "no mount asked for");
  }

  // Its player leaves, or the session ends, with its mantis blades drawn: the
  // plugin holds them by their address no longer, once for its puppet.
  public static func TestAPuppetThatGoesLetsItsBladesGo() -> Void {
    let system: ref<VmTandemSystem>;
    let mounting: ref<VmLateMounting>;
    let puppet = TandemVmTestSeats.JustSeated(system, mounting);
    puppet.armsBlades = true;
    TandemVmSetStr("blades let go", "");
    system.VmLeave(2u);
    TandemVmEqualStr(TandemVmGetStr("blades let go"), "2 ", "it left");
    puppet = TandemVmTestSeats.JustSeated(system, mounting);
    puppet.armsBlades = true;
    TandemVmSetStr("blades let go", "");
    system.RemoveAllPuppets();
    TandemVmEqualStr(TandemVmGetStr("blades let go"), "2 ", "the session ended");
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
    // (Seen done by the engine: Settle.)
    puppet.seatFlight = 0;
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

  // Its summoned car parked, its body built again on foot, then it gets in:
  // that copy, never a second one in it (garage-summon, 2026-12-26). Once
  // its player left, a parked car is no one's.
  public static func TestParkedCarKeptWhileItsBodyIsBuiltAgain() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.Visibility();
    VmMounting.Register();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(9.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    TandemVmSetInt("seatOwner", 0);
    TandemVmSetInt("seatVehicle", 0);
    TandemVmSetTime(100.0);
    let old = TandemVmTestSeats.Driver(true);
    old.car = EntityID.FromHash(0ul);
    system.VmHold(old);
    system.ParkCopy(EntityID.FromHash(9300ul), 2u);
    system.VmSpawn(2u);
    TandemVmAssert(system.CopyOwner(EntityID.FromHash(9300ul)) == 2u, "still its car");
    let puppet = system.VmFirst();
    TandemVmSetInt("seatOwner", 2);
    TandemVmSetInt("seatVehicle", 1);
    TandemVmSetInt("creates", 1);
    TandemSeats.Reseat(system, puppet);
    TandemVmAssert(puppet.car == EntityID.FromHash(9300ul), "it gets into its parked copy");
    TandemVmEqualInt(ArraySize(system.CarCopies()), 1, "one copy");
    system.ParkCopy(EntityID.FromHash(9301ul), 2u);
    system.VmForget(2u);
    TandemVmAssert(system.CopyOwner(EntityID.FromHash(9301ul)) == 0u, "its player left: no one's");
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
  // core/src/puppet_rules.cpp FootStep (kFootSeen, kFootSoon, kFootMost,
  // kFootAgain).
  public static func TandemPuppetRules_FootStep(ours: Bool, since: Float, again: Float, inView: Bool) -> Int32 {
    let waits = again >= 0.0 && again < 0.5;
    if ours {
      return since >= 2.5 && !waits ? 3 : 0;
    }
    if since < 1.0 {
      return 0;
    }
    if again < 0.0 {
      return 1;
    }
    return waits || since < 1.5 || inView && since < 2.5 ? 0 : 2;
  }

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
public func VmRebuilds() -> Int32 {
  return ArraySize(this.m_rebuild);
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

  // Whose mantis blades were let go.
  public static func TandemNative_PoseSleeves(player: Uint32, entity: ref<Entity>, body: ref<Entity>, male: Bool) -> Bool {
    return true;
  }

  public static func TandemNative_PoseBlades(player: Uint32, entity: ref<Entity>) -> Bool {
    if !IsDefined(entity) {
      TandemVmSetStr("blades let go", TandemVmGetStr("blades let go") + s"\(player) ");
    }
    return IsDefined(entity);
  }

  public static func TandemNative_SeatMoving(player: Uint32, moving: Bool) -> Void {}

  public static func TandemNative_PuppetRecord(body: Int32) -> String {
    return "Character.Puppet";
  }

  public static func TandemNative_RegisterPuppet(player: Uint32, id: EntityID) -> Void {}

  public static func TandemRemoteRules_IsRemoteSlot(slot: CName) -> Bool {
    return Equals(slot, n"tandemRemote");
  }

  // Where a partner's vehicle is: not said yet (unless "placeSaid"), the
  // asking counted.
  public static func TandemNative_RemoteVehiclePosition(player: Uint32) -> Vector4 {
    TandemVmSetInt("placeAsked", TandemVmGetInt("placeAsked") + 1);
    return Vector4(0.0, 0.0, 0.0, Cast<Float>(TandemVmGetInt("placeSaid")));
  }

  public static func TandemNative_RemoteVehicleOrientation(player: Uint32) -> Quaternion {
    return Quaternion(0.0, 0.0, 0.0, 1.0);
  }
}

// core/src/puppet_rules.cpp SettleSeat (kSeatRequest 1, kSeatTries 5), in the
// native's one number.
public abstract class VmStubsSettle {
  // TandemNative_EngineOn: ReviveDown.reds ("slide guard" off: the engine's
  // own way out of a seat is not played here, out at once).

  public static func TandemPuppetRules_ExitMove(sinceHardExit: Float, speed: Float, slideGuard: Bool) -> Bool {
    return false;
  }

  public static func TandemPuppetRules_SettleSeat(want: Int32, seen: Int32, flight: Int32, since: Float, tries: Int32, rebuilt: Bool) -> Int32 {
    let landed = flight == 0 || seen == (flight == 1 ? 1 : 0);
    if !landed && since < (rebuilt && tries > 5 ? 5.0 : 1.0) {
      return flight + 32 * tries;
    }
    if want == 3 {
      return 32 * tries;
    }
    if seen == (want == 1 ? 1 : 0) {
      return want != 2 && flight == 0 && since >= 1.0 ? 16 : 32 * tries;
    }
    if seen == 0 && flight == 0 {
      return 1 + 32 * tries;
    }
    // (kSeatBack: a mount nobody asked for, on foot)
    let back = landed && flight == 0 && want == 0;
    let lost = back ? tries + 3 : !landed || flight == 0 && want != 2 ? tries + 1 : tries;
    if lost > 5 && (back || !rebuilt) {
      return 12;
    }
    return (seen != 0 ? 6 : 8) + 32 * Min(lost, 6);
  }
}

@addMethod(TandemSystem)
public func VmForget(player: Uint32) -> Void {
  this.ForgetPlayer(player);
}
