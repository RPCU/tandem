// scripts/tandem/Follow.reds outside the game: a passenger's waypoint offered to
// our V at the wheel, and tracked when it takes it (comms.md, decision 4).

@addMethod(TandemFollow)
public func VmTestKey(kind: gameinputActionType) -> Void {
  let consumer: ListenerActionConsumer;
  this.OnAction(TandemVmAction(n"PhoneInteract", kind, 1.0), consumer);
}

@addMethod(TandemFollow)
public func VmTestSince() -> Float {
  return this.m_at;
}

public abstract class VmStubsFollow {
  // As core/src/comms_rules.cpp FollowStep.
  public static func TandemCommsRules_FollowStep(taken: Bool, stands: Bool, busy: Bool, now: Float, since: Float) -> Int32 {
    if !stands || busy {
      return 1;
    }
    if taken {
      return 2;
    }
    return now - since >= 15.0 || now < since ? 1 : 0;
  }
}

public class TandemVmTestFollow {
  // Our V (8201) at the wheel of its car (8200), Judy (2, 8202) beside it.
  private static func System() -> ref<VmTandemSystem> {
    VmScene.Reset();
    let at = new Vector4(0.0, 0.0, 0.0, 1.0);
    VmScene.Player(8201ul, at);
    VmScene.Car(8200ul, t"Vehicle.Test", at);
    VmSession.Join(2u, "Judy");
    let system = new VmTandemSystem();
    system.Puppet(2u, VmScene.Npc(8202ul, t"Character.Test", at));
    let mounting = new VmHackMounting();
    mounting.Sit(EntityID.FromHash(8201ul), EntityID.FromHash(8200ul), n"seat_front_left");
    mounting.Sit(EntityID.FromHash(8202ul), EntityID.FromHash(8200ul), n"seat_front_right");
    TandemVmSet("GetMountingFacility", mounting);
    TandemVmSet("GetMappinSystem", new VmMappins());
    TandemVmSetInt("marksOff", 0);
    return system;
  }

  private static func Follow() -> ref<TandemFollow> {
    let follow = new TandemFollow();
    follow.Start(GetGameInstance());
    return follow;
  }

  private static func Waypoint(pin: Uint64, kind: Int32) -> array<ref<TandemCommsWaypoint>> {
    let waypoint = new TandemCommsWaypoint();
    waypoint.player = 2u;
    waypoint.kind = kind;
    waypoint.mappin.value = pin;
    let mappins = GameInstance.GetMappinSystem(GetGameInstance()) as VmMappins;
    mappins.Pin(Cast<Uint32>(pin - 1000ul), gamedataMappinVariant.CustomPositionVariant, 1);
    return [waypoint];
  }

  private static func Tracked() -> Uint64 {
    let mappins = GameInstance.GetMappinSystem(GetGameInstance()) as VmMappins;
    return mappins.vmTracked;
  }

  // Offered once; a press tracks it, a hold (the phone) does not.
  public static func TestADriverTakesIt() -> Void {
    let system = TandemVmTestFollow.System();
    let follow = TandemVmTestFollow.Follow();
    let pins = TandemVmTestFollow.Waypoint(1077ul, 1);
    follow.Tick(10.0, system, pins, false);
    TandemVmAssert(follow.Offering(), "offered");
    follow.VmTestKey(gameinputActionType.BUTTON_HOLD_COMPLETE);
    follow.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    follow.Tick(10.1, system, pins, false);
    TandemVmAssert(follow.Offering() && TandemVmTestFollow.Tracked() == 0ul, "held: the phone's, still offered");
    follow.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    TandemVmAssert(TandemVmTestFollow.Tracked() == 0ul, "the key only marks it");
    follow.Tick(10.2, system, pins, false);
    TandemVmAssert(!follow.Offering() && TandemVmTestFollow.Tracked() == 1077ul, "the route goes there");
    follow.Tick(20.0, system, pins, false);
    TandemVmAssert(!follow.Offering(), "not offered again");
    let moved = TandemVmTestFollow.Waypoint(1078ul, 1);
    follow.Tick(21.0, system, moved, false);
    TandemVmAssert(follow.Offering(), "another pin: asked again");
  }

  // Nobody answers for 15 s, a call comes, it is taken away, they get out:
  // over, and nothing was tracked.
  public static func TestAnOfferEnds() -> Void {
    let system = TandemVmTestFollow.System();
    let none: array<ref<TandemCommsWaypoint>>;
    let follow = TandemVmTestFollow.Follow();
    follow.Tick(10.0, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    follow.Tick(24.9, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    TandemVmAssert(follow.Offering(), "15 s of it");
    follow.Tick(25.0, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    TandemVmAssert(!follow.Offering(), "over");
    follow.Tick(30.0, system, TandemVmTestFollow.Waypoint(1078ul, 1), false);
    TandemVmAssert(follow.Offering(), "another");
    follow.Tick(30.1, system, TandemVmTestFollow.Waypoint(1078ul, 1), true);
    TandemVmAssert(!follow.Offering(), "a call has the key");
    follow.Tick(40.0, system, TandemVmTestFollow.Waypoint(1079ul, 1), true);
    TandemVmAssert(!follow.Offering(), "not begun under a call");
    follow.Tick(41.0, system, TandemVmTestFollow.Waypoint(1079ul, 1), false);
    TandemVmAssert(follow.Offering(), "after it");
    follow.Tick(42.0, system, none, false);
    follow.Tick(42.1, system, none, false);
    TandemVmAssert(!follow.Offering(), "the pin taken away");
    follow.Tick(43.0, system, TandemVmTestFollow.Waypoint(1080ul, 2), false);
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    ArrayErase(mounting.mounts, 1);
    follow.Tick(44.0, system, TandemVmTestFollow.Waypoint(1080ul, 2), false);
    follow.Tick(44.1, system, TandemVmTestFollow.Waypoint(1080ul, 2), false);
    TandemVmAssert(!follow.Offering(), "they got out");
    TandemVmAssert(TandemVmTestFollow.Tracked() == 0ul, "never tracked unasked");
  }

  // Moved while it is offered: one offer, 15 s in all, for where it is now.
  public static func TestAWaypointMovedIsOneOffer() -> Void {
    let system = TandemVmTestFollow.System();
    let follow = TandemVmTestFollow.Follow();
    let pin = 1077ul;
    let now = 10.0;
    while now < 24.5 {
      follow.Tick(now, system, TandemVmTestFollow.Waypoint(pin, 1), false);
      TandemVmAssert(follow.Offering() && follow.VmTestSince() == 10.0, s"the one offer at \(now), since \(follow.VmTestSince())");
      pin += 1ul;
      now += 0.5;
    }
    pin -= 1ul;
    follow.VmTestKey(gameinputActionType.BUTTON_RELEASED);
    follow.Tick(24.6, system, TandemVmTestFollow.Waypoint(pin, 1), false);
    TandemVmAssert(TandemVmTestFollow.Tracked() == pin, "the route goes where it is now");
    follow.Tick(30.0, system, TandemVmTestFollow.Waypoint(pin, 1), false);
    TandemVmAssert(!follow.Offering(), "asked and answered");
  }

  // An objective, somebody not aboard, no tracker, the pin tracked already.
  public static func TestNotOffered() -> Void {
    let system = TandemVmTestFollow.System();
    let follow = TandemVmTestFollow.Follow();
    follow.Tick(10.0, system, TandemVmTestFollow.Waypoint(1077ul, 3), false);
    TandemVmAssert(!follow.Offering(), "their quest's objective");
    let mappins = GameInstance.GetMappinSystem(GetGameInstance()) as VmMappins;
    mappins.vmTracked = 1077ul;
    follow.Tick(11.0, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    TandemVmAssert(!follow.Offering(), "tracked on the map already");
    mappins.vmTracked = 0ul;
    TandemVmSetInt("marksOff", 1);
    follow.Tick(12.0, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    TandemVmAssert(!follow.Offering(), "no tracker in this game");
    TandemVmSetInt("marksOff", 0);
    let mounting = GameInstance.GetMountingFacility(GetGameInstance()) as VmHackMounting;
    ArrayErase(mounting.mounts, 1);
    follow.Tick(13.0, system, TandemVmTestFollow.Waypoint(1077ul, 1), false);
    TandemVmAssert(!follow.Offering(), "on foot beside the car");
  }
}
