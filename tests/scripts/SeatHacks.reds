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

// The engine's look along one ray: the first body on it that is not left out
// for our V.
public class VmLookRay extends TargetingSystem {
  public let onRay: array<EntityID>;
  public let leftOut: array<EntityID>;

  public func GetLookAtObject(instigator: wref<GameObject>, opt withLOS: Bool, opt ignoreTranparent: Bool) -> ref<GameObject> {
    for id in this.onRay {
      if !ArrayContains(this.leftOut, id) {
        return GameInstance.FindEntityByID(GetGameInstance(), id) as GameObject;
      }
    }
    return null;
  }

  public func AddIgnoredLookAtEntity(instigator: wref<GameObject>, ignoredEntityId: EntityID) -> Void {
    ArrayPush(this.leftOut, ignoredEntityId);
  }

  public func RemoveIgnoredLookAtEntity(instigator: wref<GameObject>, ignoredEntityId: EntityID) -> Void {
    ArrayRemove(this.leftOut, ignoredEntityId);
  }

  // What the ray finds now, said to the HUD as the game's blackboard does.
  public func Say(hud: ref<VmHud>) -> EntityID {
    let found = this.GetLookAtObject(null, true, true);
    let id = IsDefined(found) ? found.GetEntityID() : EntityID.FromHash(0ul);
    hud.TandemVmLook(id, id);
    return hud.TandemTarget();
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

  public func TandemVmNoPuppets() -> Void {
    ArrayClear(this.vmPlayers);
    ArrayClear(this.vmPuppets);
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

  // (No view heard: the last picture stays. "viewAge": seconds since the last.)
  public static func TandemOpticsRules_View(player: Uint32) -> TandemOpticsView {
    let none: TandemOpticsView;
    none.age = Cast<Float>(TandemVmGetInt("viewAge"));
    none.on = TandemVmGetInt("viewOn") == 1;
    return none;
  }

  public static func TandemOpticsRules_EyeOf(x: Float, y: Float, z: Float, i: Float, j: Float, k: Float, r: Float, yaw: Float, pitch: Float) -> TandemOpticsEye {
    let eye: TandemOpticsEye;
    eye.x = x;
    eye.y = y;
    eye.z = z;
    eye.r = 1.0;
    return eye;
  }

  // Core's (core/src/optics.cpp KeepLooking, MayLook): 0 yes, else Why.
  public static func TandemOpticsRules_KeepLooking(session: Bool, linked: Bool, elsewhere: Bool, theyLook: Bool, distance: Float, down: Bool, mounted: Bool, scene: Bool, remote: Bool, silent: Float) -> Int32 {
    if !session {
      return 1;
    }
    if !linked {
      return 2;
    }
    if elsewhere {
      return 3;
    }
    if down || mounted || scene || remote {
      return 5;
    }
    if theyLook {
      return 6;
    }
    if distance < 0.0 || distance > 220.0 {
      return 4;
    }
    return silent >= 3.0 ? 7 : 0;
  }

  public static func TandemOpticsRules_KeyOf(why: Int32) -> String {
    let keys = ["Optics-Looking", "Optics-Gone", "Optics-NotLinked", "Optics-Elsewhere", "Optics-Far", "Optics-Busy", "Optics-Chained", "Optics-Silent"];
    return keys[why];
  }

  public static func TandemOpticsRules_TargetOf(player: Uint32) -> Uint32 {
    return 0u;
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
public func TandemVmOf(system: ref<TandemSystem>) -> Void {
  this.m_system = system;
}

// The look alone moved, the scanner's word as it was: the game does not
// choose again.
@addMethod(HUDManager)
public final func TandemVmLookOnly(lookAt: EntityID) -> Void {
  this.m_lookAtTarget = lookAt;
}

// The leave key pressed and let go; whether it asks to leave.
@addMethod(TandemOptics)
public func TandemVmPress() -> Bool {
  let consumer: ListenerActionConsumer;
  this.m_leaveAsked = false;
  this.OnAction(TandemVmAction(n"Choice1", gameinputActionType.BUTTON_PRESSED, 1.0), consumer);
  this.OnAction(TandemVmAction(n"Choice1", gameinputActionType.BUTTON_RELEASED, 0.0), consumer);
  let asked = this.m_leaveAsked;
  this.m_leaveAsked = false;
  return asked;
}

@addMethod(TandemOptics)
public func TandemVmRules(player: Uint32) -> Int32 {
  return this.RulesSay(player, false);
}

@addMethod(TandemOptics)
public func TandemVmSince(at: Float) -> Void {
  this.m_since = at;
}

// Whether a frame of the look asks for its camera, at the partner's view.
@addMethod(TandemOptics)
public func TandemVmPictured() -> Bool {
  this.Frame();
  return this.m_cameraAsked;
}

@addMethod(TandemOptics)
public func TandemVmSee(now: Float) -> Void {
  this.See(now);
}

// A frame of the look, its picture the partner's eyes' (`live`) or not yet;
// the rules and the aim not asked again.
@addMethod(TandemOptics)
public func TandemVmFrame(live: Bool, now: Float) -> Void {
  this.m_cameraLive = live;
  this.m_checkedAt = now;
  this.m_aimedAt = now;
  this.Watch(now);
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

  // What the seat is for, on the hint bar while we ride and can hack: off
  // while we scan, out of the seat, and as the session ends.
  public static func TestThePassengerIsToldOfTheScanner() -> Void {
    TandemVmTestSeatHacks.Ride(n"seat_front_right");
    let v = GetPlayer(GetGameInstance());
    let system = TandemVmTestSeatHacks.System();
    TandemVmAssert(!v.m_tandemSeatHint, "no cyberdeck: nothing to say");
    v.m_tandemSeatDeck = true;
    v.m_tandemSeatDeckAt = 10.0;
    TandemSeatHacks.Tick(system, 10.1, true);
    TandemVmAssert(v.m_tandemSeatHint, "a cyberdeck: said");
    let psm = v.GetPlayerStateMachineBlackboard();
    psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 1);
    TandemSeatHacks.Tick(system, 10.2, true);
    TandemVmAssert(!v.m_tandemSeatHint, "scanning: the scanner's own hints");
    psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 0);
    TandemSeatHacks.Tick(system, 10.3, true);
    TandemVmAssert(v.m_tandemSeatHint, "the scanner closed: back");
    TandemSeatHacks.Tick(system, 10.4, false);
    TandemVmAssert(!v.m_tandemSeatHint, "a loading screen, or out of the seat: gone");
    TandemSeatHacks.Hint(v, true);
    TandemSeatHacks.End(GetGameInstance(), true);
    TandemVmAssert(!v.m_tandemSeatHint, "the session over: gone");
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

  // A second look at the same partner: the last view of the first one, long
  // ago, does not end it; no view for 3 s of this look does.
  public static func TestOpticsLooksAgain() -> Void {
    TandemVmTestSeatHacks.BehindBody();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    system.m_inGame = true;
    TandemVmSetInt("link:1", 3);
    VmSession.Join(1u, "Judy");
    VmSession.At(1u, new Vector4(100.0, 0.0, 0.0, 1.0));
    TandemVmSetTime(100.0);
    TandemVmSetInt("viewAge", 15);
    system.vmOptics.TandemVmSince(99.7);
    TandemVmEqualInt(system.vmOptics.TandemVmRules(1u), 0, "just begun: goes on");
    system.vmOptics.TandemVmSince(96.0);
    TandemVmEqualInt(system.vmOptics.TandemVmRules(1u), 7, "4 s and no view: silent");
    TandemVmSetInt("viewAge", 1);
    system.vmOptics.TandemVmSince(10.0);
    TandemVmEqualInt(system.vmOptics.TandemVmRules(1u), 0, "a view a second ago: goes on");
    // What is drawn meanwhile: never the look before's last view.
    TandemVmSetInt("viewOn", 1);
    TandemVmSetInt("viewAge", 1);
    system.vmOptics.TandemVmSince(99.7);
    TandemVmAssert(!system.vmOptics.TandemVmPictured(), "a view from before: our own eyes");
    TandemVmSetInt("viewAge", 0);
    TandemVmAssert(system.vmOptics.TandemVmPictured(), "a view of this look: theirs");
    TandemVmSetInt("viewOn", 0);
    TandemVmSetInt("viewAge", -1);
    system.vmOptics.TandemVmSince(10.0);
    TandemVmEqualInt(system.vmOptics.TandemVmRules(1u), 7, "none ever: silent");
    system.vmOptics.TandemVmSince(98.0);
    TandemVmEqualInt(system.vmOptics.TandemVmRules(1u), 0, "none yet, 2 s: goes on");
    TandemVmSetInt("viewAge", 0);
    TandemVmSetInt("link:1", 0);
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

  // Through player 1's eyes: its own body (7002) first on the look's ray, an
  // enemy (7004) behind it, player 3's puppet (7006) known too.
  private static func BehindBody() -> ref<VmHud> {
    let hud = TandemVmTestSeatHacks.Through();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    system.TandemVmNoPuppets();
    system.Puppet(1u, VmScene.Npc(7002ul, t"Character.Test", new Vector4(300.0, 0.0, 0.0, 1.0)));
    system.Puppet(3u, VmScene.Npc(7006ul, t"Character.Test", new Vector4(310.0, 0.0, 0.0, 1.0)));
    system.vmOptics.TandemVmOf(system);
    hud.Know(TandemVmTestSeatHacks.Id(7002ul));
    hud.Know(TandemVmTestSeatHacks.Id(7006ul));
    let ray = new VmLookRay();
    TandemVmSet("GetTargetingSystem", ray);
    TandemVmTestSeatHacks.Ray(7002ul, 7004ul);
    return hud;
  }

  private static func HacksOn(body: ref<Entity>) -> Int32 {
    let count = 0;
    let events = TandemVmQueued(body);
    for event in events {
      if IsDefined(event as ExecutePuppetActionEvent) {
        count += 1;
      }
    }
    return count;
  }

  private static func Ray(first: Uint64, second: Uint64) -> ref<VmLookRay> {
    let ray = GameInstance.GetTargetingSystem(GetGameInstance()) as VmLookRay;
    ArrayClear(ray.onRay);
    ArrayPush(ray.onRay, TandemVmTestSeatHacks.Id(first));
    ArrayPush(ray.onRay, TandemVmTestSeatHacks.Id(second));
    return ray;
  }

  // The partner's own body is in no way of its eyes: the enemy behind it is
  // found, a third player's puppet still is, and the partner again as soon
  // as the eyes are our own or another's.
  public static func TestOpticsPassTheirBody() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let optics = (TandemVmTestSeatHacks.System() as VmRideSystem).vmOptics;
    let partner = TandemVmTestSeatHacks.Id(7002ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    let third = TandemVmTestSeatHacks.Id(7006ul);
    let ray = TandemVmTestSeatHacks.Ray(7002ul, 7004ul);
    optics.TandemVmFrame(false, 5.0);
    TandemVmAssert(ray.Say(hud) == partner, "no picture yet: our own eyes find the partner");
    optics.TandemVmFrame(true, 5.1);
    TandemVmAssert(ray.Say(hud) == near, "the enemy behind the partner's body");
    optics.TandemVmFrame(true, 5.2);
    ray = TandemVmTestSeatHacks.Ray(7006ul, 7004ul);
    TandemVmAssert(ray.Say(hud) == third, "a third player's puppet");
    ray = TandemVmTestSeatHacks.Ray(7002ul, 7006ul);
    optics.Leave("");
    TandemVmAssert(ArraySize(ray.leftOut) == 0, "the view over: nobody left out");
    TandemVmAssert(ray.Say(hud) == partner, "our own eyes find the partner");
    // Another player's eyes: that one's body, no longer the first's.
    optics.TandemVmThrough(3u, new Vector4(310.0, 0.0, 0.0, 1.0));
    optics.TandemVmFrame(true, 5.3);
    TandemVmAssert(ray.Say(hud) == partner, "player 1 through player 3's eyes");
    ray = TandemVmTestSeatHacks.Ray(7006ul, 7004ul);
    TandemVmAssert(ray.Say(hud) == near, "past player 3's body");
  }

  // The partner gets into its car, drives, gets out: its car is no target of
  // ours and in no way of the look, the scanner's own word for it included; the
  // panel's target stays; out of it, its car is one again.
  public static func TestOpticsPassTheirCar() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let optics = (TandemVmTestSeatHacks.System() as VmRideSystem).vmOptics;
    let partner = TandemVmTestSeatHacks.Id(7002ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    let car = TandemVmTestSeatHacks.Id(7010ul);
    let none = TandemVmTestSeatHacks.Id(0ul);
    VmScene.Car(7010ul, t"Vehicle.Test", new Vector4(300.0, 0.0, 0.0, 1.0));
    hud.Know(car);
    let body = GameInstance.FindEntityByID(GetGameInstance(), car) as VehicleObject;
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    let ray = TandemVmTestSeatHacks.Ray(7010ul, 7004ul);
    optics.TandemVmFrame(true, 5.0);
    TandemVmAssert(ray.Say(hud) == car, "on foot beside its car: the car is seen");
    TandemVmAssert(TandemOptics.TheirRide(GetGameInstance()) == none, "no ride");
    mounting.Sit(partner, car, n"seat_front_left");
    optics.TandemVmFrame(true, 5.1);
    TandemVmAssert(ray.Say(hud) == near, "at its wheel: the enemy beyond the glass");
    TandemVmAssert(!body.CanRevealRemoteActionsWheel(), "no panel on the car they sit in");
    hud.vmOpen = true;
    hud.TandemVmLook(car, near);
    TandemVmAssert(hud.TandemTarget() == near, "the scanner's own word for the car passed over");
    hud.TandemVmLook(car, car);
    TandemVmAssert(hud.TandemTarget() == near, "the panel's target kept over it");
    ArrayClear(mounting.mounts);
    optics.TandemVmFrame(true, 5.2);
    TandemVmAssert(ray.Say(hud) == car, "out of it: a car as any");
    mounting.Sit(partner, car, n"seat_front_left");
    optics.TandemVmFrame(true, 5.3);
    optics.Leave("");
    TandemVmAssert(ArraySize(ray.leftOut) == 0, "the look over at its wheel: nothing left out");
    TandemVmAssert(TandemOptics.TheirRide(GetGameInstance()) == none, "nor kept");
  }

  // The leave key is F, which runs the hack chosen in the panel and opens it
  // from the scanner: neither leaves. With both down, it does.
  public static func TestTheHackKeyIsNoLeave() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let optics = (TandemVmTestSeatHacks.System() as VmRideSystem).vmOptics;
    let psm = GetPlayer(GetGameInstance()).GetPlayerStateMachineBlackboard();
    hud.vmOpen = true;
    optics.TandemVmFrame(true, 5.0);
    TandemVmAssert(!optics.TandemVmPress(), "the panel open: the hack runs, the look goes on");
    hud.vmOpen = false;
    psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 1);
    optics.TandemVmFrame(true, 5.1);
    TandemVmAssert(!optics.TandemVmPress(), "the scanner up: the panel opens");
    psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision, 0);
    optics.TandemVmFrame(true, 5.2);
    TandemVmAssert(optics.TandemVmPress(), "neither: our own eyes");
  }

  // The rules on a partner that moves: at the wheel and down the look goes on;
  // past 220 m, silent for 3 s, gone from the session, it ends; its body made
  // anew does not end it.
  public static func TestOpticsGoOnAsTheyMove() -> Void {
    TandemVmTestSeatHacks.BehindBody();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    let optics = system.vmOptics;
    optics.TandemVmSince(-100.0); // (looking for a while)
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    system.m_inGame = true;
    TandemVmSetInt("viewAge", 0);
    TandemVmSetInt("link:1", 3);
    VmSession.Join(1u, "Judy");
    VmSession.At(1u, new Vector4(100.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "walking 100 m off");
    VmScene.Car(7010ul, t"Vehicle.Test", new Vector4(100.0, 0.0, 0.0, 1.0));
    mounting.Sit(TandemVmTestSeatHacks.Id(7002ul), TandemVmTestSeatHacks.Id(7010ul), n"seat_front_left");
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "in a car");
    VmSession.At(1u, new Vector4(219.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "driving off, 219 m");
    VmSession.At(1u, new Vector4(221.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(optics.TandemVmRules(1u), 4, "too far: said so");
    VmSession.At(1u, new Vector4(50.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("life:1", 1);
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "down: we see what it sees");
    TandemVmSetInt("life:1", 0);
    TandemVmSetInt("viewAge", 2);
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "a loading screen, 2 s");
    TandemVmSetInt("viewAge", 3);
    TandemVmEqualInt(optics.TandemVmRules(1u), 7, "3 s without a view");
    TandemVmSetInt("viewAge", 0);
    let i = ArrayFindFirst(system.vmPlayers, 1u);
    system.vmPuppets[i] = null;
    TandemVmEqualInt(optics.TandemVmRules(1u), 0, "its body made anew: it goes on");
    system.TandemVmNoPuppets();
    TandemVmEqualInt(optics.TandemVmRules(1u), 1, "gone from the session");
    TandemVmSetInt("link:1", 0);
  }

  // The partner's puppet made anew, then gone, while we look: the new body
  // left out, never the old; the look over: nothing left.
  public static func TestOpticsBodyAnew() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let system = TandemVmTestSeatHacks.System() as VmRideSystem;
    let ray = TandemVmTestSeatHacks.Ray(7002ul, 7004ul);
    system.vmOptics.TandemVmFrame(true, 5.0);
    TandemVmAssert(ray.Say(hud) == TandemVmTestSeatHacks.Id(7004ul), "past its body");
    system.TandemVmNoPuppets();
    system.vmOptics.TandemVmFrame(true, 5.1);
    TandemVmAssert(ArraySize(ray.leftOut) == 0, "no body: nobody left out");
    system.Puppet(1u, VmScene.Npc(7007ul, t"Character.Test", new Vector4(300.0, 0.0, 0.0, 1.0)));
    ray = TandemVmTestSeatHacks.Ray(7007ul, 7004ul);
    system.vmOptics.TandemVmFrame(true, 5.2);
    TandemVmAssert(ray.Say(hud) == TandemVmTestSeatHacks.Id(7004ul), "past its new body");
    system.TandemVmNoPuppets();
    system.vmOptics.Stop();
    TandemVmAssert(ArraySize(ray.leftOut) == 0, "it left: nobody left out");
  }

  // The scanner's own word on the partner's body (should its engine side not
  // pass it): what the look finds beyond, asked by the tick; no target else.
  public static func TestOpticsScannerOnTheirBody() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let optics = (TandemVmTestSeatHacks.System() as VmRideSystem).vmOptics;
    let none = TandemVmTestSeatHacks.Id(0ul);
    let partner = TandemVmTestSeatHacks.Id(7002ul);
    let near = TandemVmTestSeatHacks.Id(7004ul);
    hud.TandemVmLook(partner, partner);
    TandemVmAssert(hud.TandemTarget() == partner, "before the picture: the partner");
    hud.vmOpen = true;
    optics.TandemVmFrame(true, 5.0);
    TandemVmAssert(!hud.HasCurrentTarget(), "its eyes now: let go at once, panel open or not");
    hud.TandemVmLook(partner, near);
    TandemVmAssert(hud.TandemTarget() == near, "the look beyond it");
    hud.TandemVmLook(partner, none);
    hud.TandemVmLookOnly(TandemVmTestSeatHacks.Id(7005ul));
    optics.TandemVmFrame(true, 5.1);
    TandemVmAssert(hud.TandemTarget() == TandemVmTestSeatHacks.Id(7005ul), "the look moved on, the scanner's word still its body");
  }

  // `optics hack` never keeps the partner's own body, nor a target of a view
  // that is over.
  public static func TestOpticsHackNotTheirBody() -> Void {
    let hud = TandemVmTestSeatHacks.BehindBody();
    let optics = (TandemVmTestSeatHacks.System() as VmRideSystem).vmOptics;
    // (Our V near them too: no distance is why nothing is kept.)
    let v = VmScene.Player(7001ul, new Vector4(290.0, 0.0, 0.0, 1.0));
    let partner = TandemVmTestSeatHacks.Id(7002ul);
    hud.TandemVmLook(partner, partner);
    optics.TandemVmFrame(true, 5.0);
    TandemVmSetTime(5.1);
    TandemVmAssert(!IsDefined(optics.Kept(v)), "its own body: never kept");
    let near = TandemVmTestSeatHacks.Id(7004ul);
    optics.Command("optics hack QuickHack.OverheatLvl1Hack");
    let body = GameInstance.FindEntityByID(GetGameInstance(), partner);
    let enemy = GameInstance.FindEntityByID(GetGameInstance(), near);
    TandemVmAssert(TandemVmTestSeatHacks.HacksOn(body) == 0 && TandemVmTestSeatHacks.HacksOn(enemy) == 1, "the hack: on the enemy behind, not on its body");
    hud.TandemVmLook(near, near);
    optics.TandemVmFrame(true, 5.2);
    TandemVmAssert(IsDefined(optics.Kept(v)), "the enemy: kept");
    optics.Leave("");
    TandemVmAssert(!IsDefined(optics.Kept(v)), "the view over: not kept");
  }
}

// The test pilot's vehicle to scan from a seat (Pilot.reds `act target
// vehicle M ahead`): one the windscreen shows, never one beside or behind.
public class TandemVmTestPilotAhead {
  private static func At(x: Float, y: Float) -> Bool {
    return TandemPilot.Ahead(new Vector4(10.0, 5.0, 1.0, 1.0), new Vector4(0.0, 1.0, 0.0, 0.0), new Vector4(10.0 + x, 5.0 + y, 0.0, 1.0));
  }

  public static func TestOnlyWhatTheWindscreenShows() -> Void {
    TandemVmAssert(TandemVmTestPilotAhead.At(0.0, 20.0), "straight ahead");
    TandemVmAssert(TandemVmTestPilotAhead.At(4.0, 20.0), "a little to the side");
    TandemVmAssert(!TandemVmTestPilotAhead.At(12.0, 2.0), "beside: our own door");
    TandemVmAssert(!TandemVmTestPilotAhead.At(0.0, -20.0), "behind");
    TandemVmAssert(!TandemVmTestPilotAhead.At(0.0, 5.0), "under the dashboard");
  }
}

// ---- one dead in its seat (HitReactions.reds, OutOfSeats) ----

public class VmDeadRider extends VmNpc {
  public let vmHeld: Bool;
  public let vmFalls: Bool;

  public func IsRagdolling() -> Bool {
    return this.vmFalls;
  }

  public func SetDisableRagdoll(disableRagdoll: Bool, opt force: Bool, opt leaveRagdollEnabled: Bool) -> Void {
    this.vmHeld = disableRagdoll;
  }
}

@addMethod(TandemReactionsSync)
public func VmSeated(game: GameInstance, body: EntityID) -> Void {
  this.m_game = game;
  ArrayPush(this.m_seated, body);
}

@addMethod(TandemReactionsSync)
public func VmOutOfSeats() -> Int32 {
  this.OutOfSeats();
  return ArraySize(this.m_seated);
}

public class TandemVmTestDeadRider {
  // Kept as it sits while it does; out of it by the engine's own hand, it falls.
  public static func TestOutOfItsSeatItFalls() -> Void {
    VmScene.Reset();
    let mounting = new VmHackMounting();
    TandemVmSet("GetMountingFacility", mounting);
    let id = EntityID.FromHash(7410ul);
    mounting.Sit(id, EntityID.FromHash(9410ul), n"seat_front_left");
    let rider = new VmDeadRider();
    rider.vmHeld = true;
    TandemVmPlace(rider, id, new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
    let sync = new TandemReactionsSync();
    sync.VmSeated(GetGameInstance(), id);
    TandemVmEqualInt(sync.VmOutOfSeats(), 1, "in its seat: watched");
    TandemVmAssert(rider.vmHeld, "no ragdoll in a seat");
    ArrayClear(mounting.mounts);
    TandemVmEqualInt(sync.VmOutOfSeats(), 0, "out of it: done");
    TandemVmAssert(!rider.vmHeld, "its ragdoll given back");
    TandemVmEqualInt(ArraySize(TandemVmQueued(rider)), 1, "and asked for");
  }
}
