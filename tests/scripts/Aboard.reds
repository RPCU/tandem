// Our own V in a vehicle that goes (scripts/tandem/Aboard.reds): red with
// the deletion as it was, V falling to the world's origin with its state
// machine still seated (2026-12-24). The rules: tests/puppet_rules_test.cpp.
public abstract class VmStubsAboard {
  // As core/src/puppet_rules.cpp answers.
  public static func TandemPuppetRules_VehicleGoStep(holds: Bool, mounted: Bool, waited: Float, sinceOut: Float) -> Int32 {
    if !holds {
      return 0;
    }
    if sinceOut < 0.0 {
      return 1;
    }
    if (!mounted && waited < 5.0) || sinceOut < 1.0 {
      return 2;
    }
    return waited < 5.0 ? 1 : 3;
  }

  public static func TandemPuppetRules_LostSeatStep(state: Int32, gone: Bool, seconds: Float, done: Int32) -> Int32 {
    if state == 0 || done >= 3 {
      return 0;
    }
    if state == 7 {
      return gone && seconds >= 10.0 ? 4 : 0;
    }
    let first = gone && state != 4 ? 2.0 : 10.0;
    return seconds >= first + 3.0 * Cast<Float>(done) ? done + 1 : 0;
  }
}

public class TandemVmTestAboard {
  // Our V in the back of a partner's car, 8804, a copy we spawned.
  private static func Scene() -> ref<TandemSystem> {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    mounting.vmOurs = EntityID.FromHash(8804ul);
    mounting.vmOurSlot = n"seat_back_left";
    VmScene.Car(8804ul, t"Vehicle.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmTestAboard.State(3);
    TandemVmSetInt("vehiclesGated", 0);
    TandemVmSetInt("deleted", 0);
    TandemVmSetTime(100.0);
    TandemAboard.Tick(system);
    return system;
  }

  private static func State(state: Int32) -> Void {
    VmScene.StateMachine().SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle, state);
  }

  private static func Mounting() -> ref<VmMounting> {
    return TandemVmGet("GetMountingFacility") as VmMounting;
  }

  private static func Waiting() -> ref<TandemDeleting> {
    let waiting = new TandemDeleting();
    waiting.id = EntityID.FromHash(8804ul);
    waiting.since = 100.0;
    return waiting;
  }

  public static func TestNoVehicleIsDeletedUnderOurV() -> Void {
    let system = TandemVmTestAboard.Scene();
    let car = EntityID.FromHash(8804ul);
    TandemEntities.Delete(car);
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated") + TandemVmGetInt("deleted"), 0, "asked: not while our V is in it");
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(car);
    TandemVmAssert(!TandemEntities.DeleteNow(body), "nor at the last moment, our V in it since");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 0, "not deleted");
    TandemVmAssert(system.m_aboardGoes == car, "asked again by the tick");
    TandemEntities.Delete(EntityID.FromHash(8804ul));
  }

  public static func TestOurVIsLetOutThenItGoes() -> Void {
    let system = TandemVmTestAboard.Scene();
    let mounting = TandemVmTestAboard.Mounting();
    let waiting = TandemVmTestAboard.Waiting();
    TandemVmAssert(!TandemAboard.MayGo(system, waiting), "our V in it");
    TandemVmEqualInt(mounting.vmUnmounts, 1, "let out, the game's own way");
    TandemVmAssert(!TandemAboard.MayGo(system, waiting), "on its way");
    TandemVmEqualInt(mounting.vmUnmounts, 1, "asked once");
    mounting.vmOurs = EntityID.FromHash(0ul);
    TandemVmAssert(!TandemAboard.MayGo(system, waiting), "out, its state machine not yet");
    TandemVmTestAboard.State(0);
    TandemVmAssert(TandemAboard.MayGo(system, waiting), "on foot: the vehicle goes");
  }

  public static func TestAVehicleNobodyOfOursIsInGoesAtOnce() -> Void {
    let system = TandemVmTestAboard.Scene();
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(9999ul);
    TandemVmAssert(TandemAboard.MayGo(system, TandemVmTestAboard.Waiting()), "our V in another vehicle");
    TandemEntities.Delete(EntityID.FromHash(8804ul));
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 1, "handed to the plugin as before");
  }

  // A car with our V in it and an armed body are both asked to go: the car
  // waits for our V, the body for its scene, neither the other's way; and the
  // body, still there, fires nothing (Leftovers.reds has it alone).
  public static func TestACarAndABodyEachWaitTheirOwnWay() -> Void {
    let system = TandemVmTestAboard.Scene();
    let car = EntityID.FromHash(8804ul);
    TandemVmSet("GetStatsSystem", new VmAskedStats());
    let npc = VmScene.Npc(8811ul, t"Character.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    let gun = new WeaponObject();
    TandemVmPlace(gun, EntityID.FromHash(8812ul), new Vector4(0.0, -20.0, 1.0, 1.0), 0.0);
    TandemVmSetInt("bodiesGated", 0);
    TandemVmSetInt("sceneBusy", 1);
    TandemEntities.Delete(car);
    TandemEntities.Delete(npc.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 0, "the car waits: our V is in it");
    TandemVmEqualInt(system.VmTestStillWaiting(), 1, "on the tick's list");
    TandemVmEqualInt(TandemVmGetInt("bodiesGated"), 1, "the body is handed over");
    TandemVmAssert(TandemWheels.BodyLeaving(npc.GetEntityID()) && !TandemWheels.BodyLeaving(car), "it alone waits for its scene");
    TandemVmSetInt("statsAsked", 0);
    AIWeapon.Fire(npc, gun, 0.0, 0.0, gamedataTriggerMode.SemiAuto);
    TandemVmEqualInt(TandemVmGetInt("statsAsked"), 0, "it fires nothing");
    TandemVmAssert(!TandemEntities.DeleteNow(GameInstance.GetDynamicEntitySystem().GetEntity(car)), "the car is refused at its last moment");
    TandemVmSetInt("deleted", 0);
    TandemEntities.DeleteNow(npc);
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "the body is not");
    TandemVmSetInt("sceneBusy", 0);
    TandemVmSetStr("leaving", "");
    // The tick asks for the car again: not before our V is out of it.
    system.VmTestTickDeleting();
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 0, "our V in it: the tick keeps it");
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(0ul);
    TandemVmTestAboard.State(0);
    system.VmTestTickDeleting();
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 1, "our V on foot: it goes");
    TandemVmEqualInt(system.VmTestStillWaiting(), 0, "nothing is left to delete");
  }

  // Its vehicle gone all the same (the engine's own doing): back on foot.
  public static func TestASeatInNothingIsLeft() -> Void {
    let system = TandemVmTestAboard.Scene();
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(0ul);
    system.m_aboardIn = EntityID.FromHash(8899ul);
    TandemAboard.Tick(system);
    TandemVmSetTime(101.0);
    TandemAboard.Tick(system);
    TandemVmEqualInt(system.m_aboardLostSteps, 0, "a moment is no fault");
    TandemVmSetTime(102.5);
    TandemAboard.Tick(system);
    TandemVmEqualInt(system.m_aboardLostSteps, 1, "the unmounting event");
    TandemVmTestAboard.State(0);
    TandemAboard.Tick(system);
    TandemVmEqualInt(system.m_aboardLostSteps, 0, "on foot: over");
  }

  // A save loading in a car, a scene's seat: a vehicle state before our V was
  // ever seen mounted in this world is no lost seat.
  public static func TestASeatNeverSeenIsNotLost() -> Void {
    let system = TandemVmTestAboard.Scene();
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(0ul);
    TandemVmSetInt("fallbacks", 0);
    TandemAboard.Forget(system);
    let states: array<Int32> = [7, 3];
    let at = 100.0;
    for state in states {
      TandemVmTestAboard.State(state);
      at += 1.0;
      TandemVmSetTime(at);
      TandemAboard.Tick(system);
      at += 60.0;
      TandemVmSetTime(at);
      TandemAboard.Tick(system);
      TandemVmEqualInt(system.m_aboardLostSteps, 0, "nothing is done");
      TandemVmEqualInt(TandemAboard.State(GetGameInstance(), GetPlayer(GetGameInstance())), state, "its state is left");
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing is said");
  }

  // Neither of the game's ways out took: the state itself, and said. A
  // scene's seat is only said.
  public static func TestAStateThatStaysIsPutBackAndSaid() -> Void {
    let system = TandemVmTestAboard.Scene();
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(0ul);
    system.m_aboardIn = EntityID.FromHash(8899ul);
    TandemVmSetInt("fallbacks", 0);
    TandemVmTestAboard.State(2);
    TandemAboard.Tick(system);
    let at = 100.0;
    while at < 109.0 {
      at += 1.0;
      TandemVmSetTime(at);
      TandemAboard.Tick(system);
    }
    TandemVmEqualInt(TandemAboard.State(GetGameInstance(), GetPlayer(GetGameInstance())), 0, "put back to on foot");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    TandemVmTestAboard.State(7);
    TandemVmSetTime(200.0);
    TandemAboard.Tick(system);
    TandemVmSetTime(211.0);
    TandemAboard.Tick(system);
    TandemVmSetTime(230.0);
    TandemAboard.Tick(system);
    TandemVmEqualInt(TandemAboard.State(GetGameInstance(), GetPlayer(GetGameInstance())), 7, "a scene's state is left to it");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 2, "and said once");
  }

  // Our V on its feet driving a car from afar has a vehicle state: the car
  // it last sat in goes at once, and it is taken out of nothing.
  public static func TestACarDrivenFromAfarHoldsNoOther() -> Void {
    let system = TandemVmTestAboard.Scene();
    let mounting = TandemVmTestAboard.Mounting();
    mounting.vmOurs = EntityID.FromHash(0ul);
    TandemVmTestAboard.State(1);
    VmScene.StateMachine().SetEntityID(GetAllBlackboardDefs().PlayerStateMachine.EntityIDVehicleRemoteControlled, EntityID.FromHash(8810ul));
    TandemVmAssert(!TandemAboard.Holds(system, EntityID.FromHash(8804ul)), "the car it last sat in is not held");
    TandemVmAssert(TandemAboard.MayGo(system, TandemVmTestAboard.Waiting()), "and goes");
    TandemVmEqualInt(mounting.vmUnmounts, 0, "nobody is let out");
    TandemVmSetTime(130.0);
    TandemAboard.Tick(system);
    TandemVmEqualInt(system.m_aboardLostSteps, 0, "no seat is lost");
    // In that car itself, it is held whatever it drives from there.
    mounting.vmOurs = EntityID.FromHash(8804ul);
    TandemVmAssert(TandemAboard.Holds(system, EntityID.FromHash(8804ul)), "a car it sits in is held");
  }
}

@addMethod(TandemSystem)
public func VmTestTickDeleting() -> Void {
  this.TickDeleting();
}
