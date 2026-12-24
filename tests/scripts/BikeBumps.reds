// A partner's bike here touches a vehicle of our world (scripts/tandem/
// Wheels.reds, HandleBikeCollisionReaction): the game's own knock-off runs
// over a real call of it, its delayed throw counted, for each kind of rider.

public class VmBumpedBike extends BikeObject {
  public func GetRecordID() -> TweakDBID {
    return t"Vehicle.v_sportbike1_yaiba_kusanagi_player";
  }

  public func EnableAirControl(enable: Bool) -> Void {}

  public func GetLinearVelocity() -> Vector4 {
    return new Vector4(0.0, 22.0, 0.0, 0.0);
  }
}

public class VmBumpedComponent extends VehicleComponent {
  public let vmBike: ref<VmBumpedBike>;

  protected func GetVehicle() -> wref<VehicleObject> {
    return this.vmBike;
  }
}

public class VmBumpedRecord extends Vehicle_Record {
  public func VehDataPackage() -> wref<VehicleDataPackage_Record> {
    let data: wref<VehicleDataPackage_Record> = TweakDBInterface.GetVehicleDataPackageRecord(t"Vehicle.VmBumped");
    return data;
  }
}

public class VmBumpedData extends VehicleDataPackage_Record {
  public func KnockOffForce() -> Float {
    return 13.0;
  }
}

public class VmInView extends CameraSystem {
  public func IsInCameraFrustum(targetObject: ref<GameObject>, objectHeight: Float, objectRadius: Float) -> Bool {
    return true;
  }
}

// The throw's two halves: the ragdoll after 0.3 s, out of the seat after 0.4.
public class VmThrows extends DelaySystem {
  public let vmAsked: Int32;

  public func DelayEvent(entity: wref<Entity>, eventToDelay: ref<Event>, timeToDelay: Float, opt isAffectedByTimeDilation: Bool) -> DelayID {
    let id: DelayID;
    this.vmAsked += 1;
    return id;
  }
}

public class VmBumpedSeat extends IMountingFacility {
  public let vmRider: EntityID;

  public func GetMountingInfoMultipleWithIds(opt child: EntityID, opt parent: EntityID, opt slotId: MountingSlotId) -> array<MountingInfo> {
    let found: array<MountingInfo>;
    ArrayPush(found, this.Info());
    return found;
  }

  public func GetMountingInfoSingleWithIds(opt child: EntityID, opt parent: EntityID, opt slotId: MountingSlotId) -> MountingInfo {
    return this.Info();
  }

  private func Info() -> MountingInfo {
    let info: MountingInfo;
    info.childId = this.vmRider;
    info.parentId = EntityID.FromHash(8820ul);
    info.slotId.id = n"seat_front_left";
    return info;
  }
}

public abstract class VmStubsBikeBumps {
  // As core's vehiclecombat::CollisionOurs answers.
  public static func TandemWheels_CollisionOurs(copy: Bool, weDrive: Bool, partnerDrives: Bool) -> Bool {
    return weDrive || !copy && !partnerDrives;
  }

  public static func GameObject_ReplicateAnimFeature(obj: ref<GameObject>, inputName: CName, value: ref<AnimFeature>) -> Void {}

  public static func GameObject_ReplicateAnimEvent(obj: ref<GameObject>, eventName: CName) -> Void {}
}

public class TandemVmTestBikeBumps {
  // The bike 8820 at 22 m/s, `rider` at its handlebars, player 1's puppet
  // (7001) said to hold them when `partners`; it touches a car. How much of
  // the game's throw was asked for.
  private static func Bump(rider: Uint64, partners: Bool) -> Int32 {
    VmScene.Reset();
    let throws = new VmThrows();
    TandemVmSet("GetDelaySystem", throws);
    TandemVmSet("GetCameraSystem", new VmInView());
    TandemVmSet("record:Vehicle.v_sportbike1_yaiba_kusanagi_player", new VmBumpedRecord());
    TandemVmSet("record:Vehicle.VmBumped", new VmBumpedData());
    let seat = new VmBumpedSeat();
    seat.vmRider = EntityID.FromHash(rider);
    TandemVmSet("GetMountingFacility", seat);
    VmScene.Player(9001ul, new Vector4(0.0, -1.0, 0.0, 1.0));
    VmScene.Npc(7001ul, t"Character.Puppet", new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(7777ul, t"Character.Rider", new Vector4(0.0, 0.0, 0.0, 1.0));
    let bike = new VmBumpedBike();
    TandemVmPlace(bike, EntityID.FromHash(8820ul), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    let system = VmTandemSystem.Register();
    let puppet = new TandemPuppet();
    puppet.player = 1u;
    puppet.id = EntityID.FromHash(7001ul);
    if partners {
      puppet.seatedIn = EntityID.FromHash(8820ul);
      puppet.seatedSlot = n"seat_front_left";
    }
    ArrayPush(system.m_puppets, puppet);
    system.VmTestSession(true, 4u, false);
    let component = new VmBumpedComponent();
    component.vmBike = bike;
    component.HandleBikeCollisionReaction(20.0, new Vector4(0.0, -1.0, 0.0, 0.0));
    return throws.vmAsked;
  }

  // pillion-140605 and pillion-151110, 2026-12-24: the passenger's game threw
  // the driver's puppet off, its player riding on in its own.
  public static func TestAPartnersRiderIsNotThrownHere() -> Void {
    TandemVmEqualInt(TandemVmTestBikeBumps.Bump(7001ul, true), 0, "its own game's to throw");
  }

  public static func TestAStreetsRiderIsThrownAsEver() -> Void {
    TandemVmEqualInt(TandemVmTestBikeBumps.Bump(7777ul, false), 2, "the ragdoll and the way out of the seat");
  }

  // Our V took the handlebars its rider is out of for a moment: ours again.
  public static func TestOurOwnVIsThrownAsEver() -> Void {
    TandemVmEqualInt(TandemVmTestBikeBumps.Bump(9001ul, true), 1, "the game's own fall of a V");
  }
}
