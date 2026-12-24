// Quickhacks from a partner's passenger seat (scripts/tandem/SeatHacks.reds):
// what the tick says of our V's ride, and the hooks that read it.

// Who sits where: one mount per entity.
public class VmHackMounting extends IMountingFacility {
  public let mounts: array<MountingInfo>;

  public func Sit(who: EntityID, car: EntityID, slot: CName) -> Void {
    let info: MountingInfo;
    info.childId = who;
    info.parentId = car;
    info.slotId.id = slot;
    ArrayPush(this.mounts, info);
  }

  public func GetMountingInfoSingleWithIds(opt child: EntityID, opt parent: EntityID, opt slotId: MountingSlotId) -> MountingInfo {
    let none: MountingInfo;
    for info in this.mounts {
      let byChild = EntityID.IsDefined(child) && info.childId == child;
      let bySlot = !EntityID.IsDefined(child) && info.parentId == parent && Equals(info.slotId.id, slotId.id);
      if byChild || bySlot {
        return info;
      }
    }
    return none;
  }

  // (The game asks with the vehicle's id first, VehicleComponent.GetDriverMounted.)
  public func GetMountingInfoMultipleWithIds(opt child: EntityID, opt parent: EntityID, opt slotId: MountingSlotId) -> array<MountingInfo> {
    let found: array<MountingInfo>;
    for info in this.mounts {
      if info.parentId == child || info.parentId == parent {
        ArrayPush(found, info);
      }
    }
    return found;
  }
}

// The HUD manager with its natives answered: the panel, its actors.
public class VmHud extends HUDManager {
  public let vmOpen: Bool;
  public let vmActors: array<ref<HUDActor>>;

  public func IsQuickHackPanelOpened() -> Bool {
    return this.vmOpen;
  }

  public func GetActor(actorId: EntityID) -> ref<HUDActor> {
    for actor in this.vmActors {
      if actor.GetEntityID() == actorId {
        return actor;
      }
    }
    return null;
  }

  // (The game's calls a method on no target when there is none, which the
  // game's script VM lets pass and this one does not.)
  public func SetNewTarget(newTarget: ref<HUDActor>) -> Bool {
    return this.TandemVmTake(newTarget);
  }

  public func Know(id: EntityID) -> Void {
    let actor = new HUDActor();
    HUDActor.Construct(actor, id, HUDActorType.PUPPET, HUDActorStatus.REGISTERED, ActorVisibilityStatus.VISIBLE);
    ArrayPush(this.vmActors, actor);
  }
}

// The session's system, our player id the test's.
public class VmRideSystem extends VmTandemSystem {
  public let vmOptics: ref<TandemOptics>;

  public func Optics() -> ref<TandemOptics> {
    return this.vmOptics;
  }

  public func You() -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("you"));
  }
}

// Core's answers (core/src/vehicle_combat.cpp).
public abstract class VmStubsSeatHacks {
  // The game's own build (no debug overlay).
  public static func IsFinal() -> Bool {
    return true;
  }

  public static func TandemWheels_RidesWithPartner(session: Bool, seated: Bool, driving: Bool, driver: Uint32, owner: Uint32) -> Bool {
    return session && seated && !driving && (driver != 0u || owner != 0u);
  }

  public static func TandemWheels_SeatTargetOf(found: Bool, panel: Bool, there: Bool, metres: Float, lost: Float) -> Int32 {
    if found {
      return 0;
    }
    return panel && there && metres <= 100.0 && lost <= 1.5 ? 1 : 2;
  }
}

// Our V looks through a player's optics, its eyes there (0: its own again).
@addMethod(TandemOptics)
public func TandemVmThrough(player: Uint32, eyes: Vector4) -> Void {
  this.m_game = GetGameInstance();
  this.m_target = player;
  this.m_place = eyes;
}

@addMethod(TandemOptics)
public func TandemVmSee(now: Float) -> Void {
  this.See(now);
}

@addMethod(HUDManager)
public final func TandemVmTake(actor: ref<HUDActor>) -> Bool {
  if this.m_currentTarget == actor {
    return false;
  }
  this.m_lastTarget = this.m_currentTarget;
  this.m_currentTarget = actor;
  return true;
}

@addMethod(HUDManager)
public final func TandemVmLook(scanner: EntityID, lookAt: EntityID) -> Bool {
  this.m_scannerTarget = scanner;
  this.m_lookAtTarget = lookAt;
  return this.ResolveCurrentTarget();
}

public class TandemVmTestSeatHacks {
  private static func Id(hash: Uint64) -> EntityID {
    return EntityID.FromHash(hash);
  }

  // Our V (7001) beside player 1 (7002) in player 1's car (7003), two
  // enemies (7004 at 20 m, 7005 at 40 m) the HUD knows, as the car.
  private static func Ride(slot: CName) -> ref<VmHud> {
    VmScene.Reset();
    TandemVmSetInt("you", 2);
    let at = new Vector4(0.0, 0.0, 0.0, 1.0);
    VmScene.Player(7001ul, at);
    let partner = VmScene.Npc(7002ul, t"Character.Test", at);
    VmScene.Car(7003ul, t"Vehicle.Test", at);
    VmScene.Npc(7004ul, t"Character.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    VmScene.Npc(7005ul, t"Character.Test", new Vector4(40.0, 0.0, 0.0, 1.0));
    let system = new VmRideSystem();
    TandemVmSet("system:TandemSystem", system);
    system.Puppet(1u, partner);
    system.vmCopyOwner = 1u;
    let mounting = new VmHackMounting();
    mounting.Sit(TandemVmTestSeatHacks.Id(7001ul), TandemVmTestSeatHacks.Id(7003ul), slot);
    TandemVmSet("GetMountingFacility", mounting);
    let hud = new VmHud();
    hud.Know(TandemVmTestSeatHacks.Id(7003ul));
    hud.Know(TandemVmTestSeatHacks.Id(7004ul));
    hud.Know(TandemVmTestSeatHacks.Id(7005ul));
    TandemVmSet("system:HUDManager", hud);
    TandemSeatHacks.Tick(system, 10.0, true);
    return hud;
  }

  private static func System() -> ref<TandemSystem> {
    return TandemVmGet("system:TandemSystem") as TandemSystem;
  }

  // Beside the driver: a ride. At the wheel, on foot, in a car no partner
  // has, on a loading screen or out of the session: the game's own.
  public static func TestRideEnds() -> Void {
    TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let v = GetPlayer(GetGameInstance());
    let system = TandemVmTestSeatHacks.System() as VmTandemSystem;
    TandemVmAssert(TandemSeatHacks.Rides(v), "beside player 1");
    TandemSeatHacks.Tick(system, 10.1, false);
    TandemVmAssert(!TandemSeatHacks.Rides(v), "a loading screen");
    TandemSeatHacks.Tick(system, 10.2, true);
    TandemVmAssert(TandemSeatHacks.Rides(v), "our world plays again");
    TandemVmSetInt("you", 0);
    TandemVmAssert(!TandemSeatHacks.Rides(v), "the session over, no tick since");
    TandemVmSetInt("you", 2);
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    ArrayClear(mounting.mounts);
    TandemSeatHacks.Tick(system, 10.3, true);
    TandemVmAssert(!TandemSeatHacks.Rides(v), "out of the seat");
    mounting.Sit(TandemVmTestSeatHacks.Id(7001ul), TandemVmTestSeatHacks.Id(7003ul), n"seat_front_left");
    TandemSeatHacks.Tick(system, 10.4, true);
    TandemVmAssert(!TandemSeatHacks.Rides(v), "at the wheel of their car");
    ArrayClear(mounting.mounts);
    mounting.Sit(TandemVmTestSeatHacks.Id(7001ul), TandemVmTestSeatHacks.Id(7003ul), n"seat_back_left");
    system.vmCopyOwner = 0u;
    TandemSeatHacks.Tick(system, 10.5, true);
    TandemVmAssert(!TandemSeatHacks.Rides(v), "a car no partner has");
  }

  // The look on our own car: no target, and never in the way of what the
  // look finds beyond it.
  public static func TestRideIsNoTarget() -> Void {
    let hud = TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let none = TandemVmTestSeatHacks.Id(0ul);
    let car = TandemVmTestSeatHacks.Id(7003ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    let ride = GameInstance.FindEntityByID(GetGameInstance(), car) as VehicleObject;
    TandemVmAssert(!ride.CanRevealRemoteActionsWheel(), "no panel on our ride");
    hud.TandemVmLook(car, car);
    TandemVmAssert(!hud.HasCurrentTarget(), "our ride is no target");
    hud.TandemVmLook(car, near);
    TandemVmAssert(hud.TandemTarget() == near, "the look beyond our ride");
    hud.TandemVmLook(none, near);
    TandemVmAssert(hud.TandemTarget() == near, "the look alone");
    TandemVmSetInt("you", 0);
    hud.TandemVmLook(car, near);
    TandemVmAssert(hud.TandemTarget() == car, "out of a session: the scanner's word, vanilla");
  }

  // The panel's target over a gap in the look: kept 1.5 s, gone after (the
  // tick asks), replaced at once by another; no panel, no hold.
  public static func TestPanelKeepsTarget() -> Void {
    let hud = TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let system = TandemVmTestSeatHacks.System();
    let none = TandemVmTestSeatHacks.Id(0ul);
    let car = TandemVmTestSeatHacks.Id(7003ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    let far = TandemVmTestSeatHacks.Id(7005ul);
    hud.TandemVmLook(near, near);
    hud.TandemVmLook(none, none);
    TandemVmAssert(!hud.HasCurrentTarget(), "no panel: let go at once");
    hud.TandemVmLook(near, near);
    hud.vmOpen = true;
    TandemVmAssert(!hud.TandemVmLook(car, car), "behind our pillar: nothing changed");
    TandemVmAssert(hud.TandemTarget() == near, "behind our pillar: kept");
    TandemSeatHacks.Tick(system, 11.0, true);
    TandemVmAssert(hud.TandemTarget() == near, "1 s later: kept");
    hud.TandemVmLook(far, far);
    TandemVmAssert(hud.TandemTarget() == far, "another one looked at: taken");
    hud.TandemVmLook(none, none);
    TandemSeatHacks.Tick(system, 12.0, true);
    TandemVmAssert(hud.TandemTarget() == far, "a new gap has its own time");
    TandemSeatHacks.Tick(system, 12.6, true);
    TandemVmAssert(!hud.HasCurrentTarget(), "1.6 s: let go by the tick");
  }

  // At the wheel: the scanner slows no time while a partner sits in our
  // vehicle; the partner out, in another car, or the session over: ours.
  public static func TestDriverWithPartner() -> Void {
    TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let v = GetPlayer(GetGameInstance());
    let system = TandemVmTestSeatHacks.System() as VmTandemSystem;
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    TandemVmAssert(TandemSeatHacks.AtFullSpeed(v) && !v.m_tandemDrives, "a passenger: full speed");
    let us = TandemVmTestSeatHacks.Id(7001ul);
    let them = TandemVmTestSeatHacks.Id(7002ul);
    let car = TandemVmTestSeatHacks.Id(7003ul);
    system.vmCopyOwner = 0u;
    ArrayClear(mounting.mounts);
    mounting.Sit(us, car, n"seat_front_left");
    TandemSeatHacks.Tick(system, 10.1, true);
    TandemVmAssert(!TandemSeatHacks.AtFullSpeed(v), "driving alone: the game's own");
    mounting.Sit(them, car, n"seat_front_right");
    TandemSeatHacks.Tick(system, 10.2, true);
    TandemVmAssert(TandemSeatHacks.AtFullSpeed(v), "a partner aboard: full speed");
    TandemVmAssert(!TandemSeatHacks.Rides(v), "but no passenger: our car stays a target as in the game");
    TandemVmSetInt("you", 0);
    TandemVmAssert(!TandemSeatHacks.AtFullSpeed(v), "the session over, no tick since");
    TandemVmSetInt("you", 2);
    VmScene.Car(7006ul, t"Vehicle.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    ArrayClear(mounting.mounts);
    mounting.Sit(us, car, n"seat_front_left");
    mounting.Sit(them, TandemVmTestSeatHacks.Id(7006ul), n"seat_front_left");
    TandemSeatHacks.Tick(system, 10.3, true);
    TandemVmAssert(!TandemSeatHacks.AtFullSpeed(v), "the partner in a car of its own: the game's own");
  }

  // Our V on foot at 0, looking through player 1's optics 300 m off, an
  // enemy (7004) 7 m ahead of those eyes, another (7005) 40 m.
  private static func Through() -> ref<VmHud> {
    let hud = TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    ArrayClear(mounting.mounts);
    VmScene.Npc(7004ul, t"Character.Test", new Vector4(307.0, 0.0, 0.0, 1.0));
    VmScene.Npc(7005ul, t"Character.Test", new Vector4(340.0, 0.0, 0.0, 1.0));
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    system.vmOptics = new TandemOptics();
    system.vmOptics.TandemVmThrough(1u, new Vector4(300.0, 0.0, 0.0, 1.0));
    TandemSeatHacks.Tick(system, 20.0, true);
    return hud;
  }

  // Through a partner's optics: the panel's target over a gap in the look
  // (the partner's head moved), measured from its eyes, not from our V;
  // another at once; our own eyes again: the game's own.
  public static func TestOpticsKeepTarget() -> Void {
    let hud = TandemVmTestSeatHacks.Through();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    let none = TandemVmTestSeatHacks.Id(0ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    let far = TandemVmTestSeatHacks.Id(7005ul);
    TandemVmAssert(!TandemSeatHacks.Rides(GetPlayer(GetGameInstance())), "no ride: the scanner's slow motion stays");
    hud.TandemVmLook(near, near);
    hud.TandemVmLook(none, none);
    TandemVmAssert(!hud.HasCurrentTarget(), "no panel: let go at once");
    hud.TandemVmLook(near, near);
    hud.vmOpen = true;
    hud.TandemVmLook(none, none);
    TandemSeatHacks.Tick(system, 21.0, true);
    TandemVmAssert(hud.TandemTarget() == near, "1 s: kept, 7 m from those eyes");
    hud.TandemVmLook(far, far);
    TandemVmAssert(hud.TandemTarget() == far, "another one looked at: taken");
    hud.TandemVmLook(none, none);
    TandemSeatHacks.Tick(system, 22.6, true);
    TandemVmAssert(!hud.HasCurrentTarget(), "1.6 s: let go by the tick");
    hud.TandemVmLook(near, near);
    hud.TandemVmLook(none, none);
    TandemVmAssert(hud.TandemTarget() == near, "a new gap: kept");
    system.vmOptics.TandemVmThrough(0u, new Vector4(0.0, 0.0, 0.0, 0.0));
    TandemSeatHacks.Tick(system, 22.7, true);
    TandemVmAssert(!hud.HasCurrentTarget(), "our own eyes again: nothing kept");
    TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let seat = GetPlayer(GetGameInstance()).GetHudManager() as VmHud;
    seat.TandemVmLook(near, near);
    seat.vmOpen = true;
    seat.TandemVmLook(none, none);
    TandemVmAssert(seat.TandemTarget() == near, "held from a seat");
    TandemVmSetInt("you", 0);
    TandemSeatHacks.End(GetGameInstance(), true);
    TandemVmAssert(!seat.HasCurrentTarget(), "the session over, no tick after: nothing kept");
  }

  // `optics hack` between two hits of the look: what it found last, 1.5 s.
  public static func TestOpticsHackKeeps() -> Void {
    let hud = TandemVmTestSeatHacks.Through();
    let game = GetGameInstance();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    let v = GetPlayer(game);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    TandemVmAssert(!IsDefined(system.vmOptics.Kept(v)), "nothing seen yet");
    hud.TandemVmLook(near, near);
    system.vmOptics.TandemVmSee(5.0);
    hud.TandemVmLook(TandemVmTestSeatHacks.Id(0ul), TandemVmTestSeatHacks.Id(0ul));
    system.vmOptics.TandemVmSee(5.2);
    TandemVmSetTime(6.0);
    let kept = system.vmOptics.Kept(v);
    TandemVmAssert(IsDefined(kept) && kept.GetEntityID() == near, "1 s later: kept");
    TandemVmSetTime(6.7);
    TandemVmAssert(!IsDefined(system.vmOptics.Kept(v)), "1.7 s: gone");
  }
}
