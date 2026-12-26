// The seat behind a bike's rider (scripts/tandem/PillionSeat.reds) outside
// the game: who the game's own prompt leads there, and which seat a body
// that asks for one gets. The rules are core's (tests/pillion_test.cpp);
// here, that the script reads the bike and its rider into them rightly.

public class VmBike extends BikeObject {
  public let vmRecord: TweakDBID;

  public func GetRecordID() -> TweakDBID {
    return this.vmRecord;
  }

  public func GetLinearVelocity() -> Vector4 {
    return Vector4(Cast<Float>(TandemVmGetInt("bikeSpeed")), 0.0, 0.0, 0.0);
  }
}

// Who sits where on the bike 8810: "rider" and "behind" are the ids of the
// bodies in its two seats (0: nobody).
public class VmBikeSeats extends IMountingFacility {
  public func GetMountingInfoSingleWithIds(opt childId: EntityID, opt parentId: EntityID, opt slotId: MountingSlotId) -> MountingInfo {
    let info: MountingInfo;
    let who = Equals(slotId.id, n"seat_front_left") ? TandemVmGetInt("rider") : Equals(slotId.id, n"seat_back_left") ? TandemVmGetInt("behind") : 0;
    if who > 0 && parentId == EntityID.FromHash(8810ul) {
      info.childId = EntityID.FromHash(Cast<Uint64>(who));
      info.parentId = parentId;
      info.slotId = slotId;
    }
    return info;
  }
}

public class VmBikeOccupantSlots extends ScriptableComponent {}

public abstract class VmStubsPillion {
  // The bike has the back seat ("hasBack").
  public static func VehicleObject_HasOccupantSlot(slotName: CName) -> Bool {
    return TandemVmGetInt("hasBack") == 1 && Equals(slotName, n"seat_back_left");
  }

  public static func VehicleObject_GetAIComponent() -> ref<AIVehicleAgent> {
    return null;
  }

  // TandemNative_EngineOn: ReviveDown.reds (the bike seat on).

  public static func VehicleObject_GetRecord() -> wref<Vehicle_Record> {
    return null;
  }

  public static func Entity_FindComponentByName(name: CName) -> ref<IComponent> {
    return new VmBikeOccupantSlots();
  }

  // The plugin's, on the one bike: "refuses" 1, not given.
  public static func TandemBody_GiveSeat(component: ref<IComponent>, name: CName, like: CName, offset: Vector4) -> String {
    if TandemVmGetInt("refuses") == 1 {
      TandemVmSetInt("asked", TandemVmGetInt("asked") + 1);
      return "refused";
    }
    TandemVmSetInt("hasBack", 1);
    return "";
  }

  public static func TandemBody_TakeSeat(component: ref<IComponent>, name: CName) -> String {
    if TandemVmGetInt("stays") == 1 {
      return "another slot was added after it";
    }
    TandemVmSetInt("hasBack", 0);
    return "";
  }

  // As core/src/pillion.cpp answers.
  public static func TandemBody_PillionOffer(bike: Bool, partnerRides: Bool, hasBack: Bool, backFree: Bool, speed: Float) -> Int32 {
    if !bike || !partnerRides {
      return 0;
    }
    return hasBack && backFree && speed < 1.0 ? 1 : 2;
  }

  public static func TandemBody_PillionHolds(sitsBehind: Bool, gettingOff: Bool, left: Float) -> Bool {
    return sitsBehind && !gettingOff && left < 0.6;
  }

  public static func TandemBody_PillionOffset(family: CName) -> Vector4 {
    return Vector4(0.0, -0.4, 0.1, 1.0);
  }

  public static func TandemBody_PoseBehindRider(player: Uint32, holds: Bool, rider: Bool, seat: Vector4) -> Void {
    TandemVmSetInt("posed", TandemVmGetInt("posed") + 1);
  }

  public static func TandemBody_PoseOwnBehindRider(entity: ref<Entity>, holds: Bool, rider: Bool, seat: Vector4, look: Float) -> Void {
    TandemVmSetInt("ownPosed", TandemVmGetInt("ownPosed") + 1);
  }

  public static func TandemBody_MayTakeInstead(bike: Bool, driverSeat: Bool, askedDriverSeat: Bool) -> Bool {
    return !bike || !driverSeat || askedDriverSeat;
  }
}

public class TandemVmTestPillion {
  // Player 1's puppet (7001) on its bike at a stand, our V (9001) beside it.
  private static func Scene() -> ref<VmBike> {
    VmScene.Reset();
    TandemVmSet("GetMountingFacility", new VmBikeSeats());
    TandemVmSetInt("you", 2);
    TandemVmSetInt("hasBack", 1);
    TandemVmSetInt("bikeSpeed", 0);
    TandemVmSetInt("rider", 7001);
    TandemVmSetInt("behind", 0);
    VmScene.Player(9001ul, new Vector4(1.5, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let puppet = new TandemPuppet();
    puppet.player = 1u;
    puppet.id = EntityID.FromHash(7001ul);
    ArrayPush(system.m_puppets, puppet);
    let bike = new VmBike();
    bike.vmRecord = t"Vehicle.v_sportbike2_arch_player";
    TandemVmPlace(bike, EntityID.FromHash(8810ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    return bike;
  }

  private static func Asked(bike: ref<VmBike>, prompt: Bool) -> Int32 {
    return TandemPillion.Asks(GetGameInstance(), bike, n"seat_front_left", prompt);
  }

  public static func TestThePromptLeadsBehindAPartner() -> Void {
    let bike = TandemVmTestPillion.Scene();
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 1, "the seat behind the partner");
    TandemVmSetInt("rider", 7777);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 0, "an NPC rides it: the game's own answer");
    TandemVmSetInt("rider", 0);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 0, "nobody rides it: the game's own answer");
    TandemVmSetInt("rider", 7001);
    TandemVmSetInt("you", 0);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 0, "no session: the game's own answer");
  }

  public static func TestAPartnerIsNeverThrownOff() -> Void {
    let bike = TandemVmTestPillion.Scene();
    TandemVmSetInt("behind", 7002);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 2, "a third player sits behind: nothing");
    TandemVmSetInt("behind", 0);
    TandemVmSetInt("hasBack", 0);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 2, "a bike with no back seat: nothing");
    TandemVmSetInt("hasBack", 1);
    TandemVmSetInt("bikeSpeed", 9);
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, false), 2, "it rides past: not used");
    TandemVmEqualInt(TandemVmTestPillion.Asked(bike, true), 1, "and still shown: the game keeps that answer when it stops");
  }

  public static func TestTheSeatABodyGets() -> Void {
    let bike = TandemVmTestPillion.Scene();
    let game = GetGameInstance();
    let me = EntityID.FromHash(9001ul);
    TandemVmAssert(Equals(TandemPillion.SeatFor(game, bike, n"seat_back_left", me), n"seat_back_left"), "a passenger: behind the rider");
    TandemVmAssert(Equals(TandemPillion.SeatFor(game, bike, n"seat_front_left", me), n"None"), "the rider's own seat is not a passenger's");
    TandemVmSetInt("behind", 7002);
    TandemVmAssert(Equals(TandemPillion.SeatFor(game, bike, n"seat_back_left", me), n"None"), "taken");
    TandemVmAssert(Equals(TandemPillion.OrHandlebars(bike, n"seat_back_left", n"seat_front_left"), n"None"), "never the handlebars instead");
    TandemVmAssert(Equals(TandemPillion.OrHandlebars(bike, n"seat_front_left", n"seat_front_left"), n"seat_front_left"), "the rider's, when it is the rider");
  }

  // A bike loaded before the session, or a street's: nothing of ours until a
  // player rides it, and nothing after the session.
  public static func TestTheSeatIsTheSessionsAlone() -> Void {
    let bike = TandemVmTestPillion.Scene();
    let system = TandemSystem.Of(GetGameInstance());
    let me = EntityID.FromHash(9001ul);
    TandemVmSetInt("hasBack", 0);
    system.VmTestSession(false, 0u, false);
    TandemVmAssert(!TandemPillion.Give(system, bike), "no session: no seat");
    system.VmTestSession(true, 2u, false);
    TandemPillion.DriveSeats(system);
    TandemVmEqualInt(TandemVmGetInt("hasBack"), 0, "nobody we know rides it: the game's own");
    system.m_puppets[0].seatedIn = bike.GetEntityID();
    system.m_puppets[0].seatedSlot = n"seat_front_left";
    TandemPillion.DriveSeats(system);
    TandemVmEqualInt(TandemVmGetInt("hasBack"), 1, "a partner rides it: the seat is there");
    TandemVmEqualInt(ArraySize(system.m_pillionBikes), 1, "and remembered");
    system.VmTestSession(false, 0u, false);
    TandemVmSetInt("behind", 7002);
    TandemPillion.TakeBack(system, true);
    TandemVmEqualInt(TandemVmGetInt("hasBack"), 1, "someone still sits there: a moment later");
    TandemVmSetInt("behind", 0);
    TandemPillion.TakeBack(system, true);
    TandemVmEqualInt(TandemVmGetInt("hasBack"), 0, "the session over: the game's own again");
    TandemVmEqualInt(ArraySize(system.m_pillionBikes), 0, "and forgotten");
  }

  public static func TestNoNpcGetsTheSeat() -> Void {
    let bike = TandemVmTestPillion.Scene();
    let game = GetGameInstance();
    let npc = EntityID.FromHash(7777ul);
    TandemVmAssert(Equals(TandemPillion.SeatFor(game, bike, n"seat_back_left", npc), n"None"), "an NPC's copy: not our seat");
    TandemVmAssert(!TandemPillion.HasSeat(game, bike, n"seat_back_left", npc), "nor by its name");
  }

  public static func TestABikeThatCannotIsAskedOnce() -> Void {
    let bike = TandemVmTestPillion.Scene();
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmSetInt("hasBack", 0);
    TandemVmSetInt("refuses", 1);
    TandemVmSetInt("asked", 0);
    system.VmTestSession(true, 2u, false);
    // (with a second such bike: neither puts the other out of mind)
    let other = new VmBike();
    other.vmRecord = t"Vehicle.v_sportbike2_arch_player";
    TandemVmPlace(other, EntityID.FromHash(8811ul), new Vector4(5.0, 0.0, 0.0, 1.0), 0.0);
    let i = 0;
    while i < 3 {
      TandemPillion.Give(system, bike);
      TandemPillion.Give(system, other);
      i += 1;
    }
    TandemVmSetInt("refuses", 0);
    TandemVmEqualInt(TandemVmGetInt("asked"), 2, "each asked once");
  }

  // Off the bike, the tick that gives its weapons back still to come: a save
  // in between held a V with no weapons for good.
  public static func TestNoSaveKeepsItUnarmed() -> Void {
    TandemVmTestPillion.Scene();
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmAssert(!TandemPillion.LocksSaves(GetGameInstance()), "on foot: saves as ever");
    system.m_pillionUnarmed = true;
    TandemVmAssert(TandemPillion.LocksSaves(GetGameInstance()), "off the bike, unarmed still: no save yet");
    system.m_pillionUnarmed = false;
    TandemVmAssert(!TandemPillion.LocksSaves(GetGameInstance()), "its weapons back: saves again");
  }

  public static func TestASeatThatStaysIsSaid() -> Void {
    let bike = TandemVmTestPillion.Scene();
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmSetInt("hasBack", 0);
    TandemVmSetInt("fallbacks", 0);
    system.VmTestSession(true, 2u, false);
    TandemPillion.Give(system, bike);
    system.VmTestSession(false, 0u, false);
    TandemVmSetInt("stays", 1);
    let i = 0;
    while i < 9 {
      TandemPillion.TakeBack(system, true);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "asked again first");
    TandemPillion.TakeBack(system, true);
    TandemVmSetInt("stays", 0);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "then a fallback, that a scenario fails on");
  }
}
