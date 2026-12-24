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
    TandemVmEqualInt(system.VmTestRefused(), 1, "kept for the tick");
    TandemVmAssert(!TandemEntities.DeleteNow(body), "refused again");
    TandemVmEqualInt(system.VmTestRefused(), 1, "kept once");
    TandemAboard.Tick(system);
    TandemVmEqualInt(system.VmTestRefused(), 0, "asked again by the tick");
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

  // A mount of a partner's puppet on its way into it: the vehicle waits, our
  // V left where it is.
  public static func TestNoVehicleIsDeletedUnderAPuppet() -> Void {
    let system = TandemVmTestAboard.Scene();
    let mounting = TandemVmTestAboard.Mounting();
    mounting.vmOurs = EntityID.FromHash(0ul);
    TandemVmTestAboard.State(0);
    let car = EntityID.FromHash(8804ul);
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    puppet.id = EntityID.FromHash(7302ul);
    puppet.mountedCar = car;
    puppet.seatFlight = 1;
    ArrayPush(system.m_puppets, puppet);
    TandemEntities.Delete(car);
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated") + TandemVmGetInt("deleted"), 0, "a mount on its way: not deleted");
    TandemVmAssert(!TandemEntities.DeleteNow(GameInstance.GetDynamicEntitySystem().GetEntity(car)), "nor at the last moment");
    let waiting = TandemVmTestAboard.Waiting();
    TandemVmAssert(!TandemAboard.MayGo(system, waiting), "it waits");
    puppet.seatFlight = 0;
    TandemVmAssert(TandemAboard.MayGo(system, waiting), "the puppet out: it goes");
    TandemVmEqualInt(mounting.vmUnmounts, 0, "our V was asked nothing");
  }

  // Its player still sits there by its word: everything a tick does, turn
  // after turn, the engine a turn behind. Seated again after each time it was
  // taken out, it kept the car for good, its wait begun anew each time.
  public static func TestAVehicleGoesFromUnderASeatedPuppet() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let mounting = VmLateMounting.Late();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmTestAboard.State(0);
    VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(10.0, 5.0, 0.0, 1.0));
    VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    let car = EntityID.FromHash(9300ul);
    TandemVmSetInt("vehiclesGated", 0);
    TandemVmSetInt("deleted", 0);
    TandemVmSetInt("fallbacks", 0);
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    puppet.id = EntityID.FromHash(7300ul);
    puppet.car = car;
    puppet.seatedSlot = n"seat_front_left";
    puppet.seatedIn = car;
    puppet.mountedCar = car;
    mounting.vmIn = car;
    ArrayPush(system.m_puppets, puppet);
    let at = 100.0;
    TandemVmSetTime(at);
    TandemEntities.Delete(car);
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 0, "somebody in it: not yet");
    let turns = 0;
    let gated = 0;
    while turns < 60 && TandemVmGetInt("deleted") == 0 {
      at += 0.1;
      TandemVmSetTime(at);
      mounting.Land();
      TandemAboard.Tick(system);
      system.VmTestTickDeleting();
      TandemSeats.Settle(system, puppet);
      if puppet.wantsSeat && at >= puppet.seatRetryAt {
        TandemSeats.TrySeat(system, puppet);
      }
      // The plugin's frame after, for what the tick handed it.
      if TandemVmGetInt("vehiclesGated") > gated {
        gated = TandemVmGetInt("vehiclesGated");
        TandemEntities.DeleteNow(GameInstance.GetDynamicEntitySystem().GetEntity(car));
      }
      turns += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "the car goes");
    TandemVmAssert(turns < 30, "within three seconds");
    TandemVmEqualInt(mounting.vmMounts, 0, "nobody was seated in it again");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing to say");
    TandemVmAssert(puppet.wantsSeat, "its player waits for the next copy");
  }

  // Handed to the plugin, which gave it up: it is there still, and no longer
  // marked as going; one that still waits is, however long.
  public static func TestAVehicleGivenUpMayBeSatInAgain() -> Void {
    let system = TandemVmTestAboard.Scene();
    let car = EntityID.FromHash(8804ul);
    TandemVmTestAboard.Mounting().vmOurs = EntityID.FromHash(0ul);
    TandemVmTestAboard.State(0);
    TandemEntities.Delete(car);
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 1, "handed over");
    TandemVmSetTime(140.0);
    TandemAboard.Tick(system);
    TandemVmAssert(IsDefined(system.Going(car)), "the plugin may still try");
    TandemVmSetTime(161.0);
    TandemAboard.Tick(system);
    TandemVmAssert(!IsDefined(system.Going(car)), "given up: a car like another");
    TandemVmTestAboard.Mounting().vmOurs = car;
    TandemEntities.Delete(car);
    TandemVmSetTime(300.0);
    TandemAboard.Tick(system);
    TandemVmAssert(IsDefined(system.Going(car)), "our V in it: it waits, and is going");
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
public func VmTestRefused() -> Int32 {
  let count = 0;
  let i = 0;
  while i < 4 {
    if EntityID.IsDefined(this.m_aboardGoes[i]) {
      count += 1;
    }
    i += 1;
  }
  return count;
}

@addMethod(TandemSystem)
public func VmTestTickDeleting() -> Void {
  this.TickDeleting();
}
