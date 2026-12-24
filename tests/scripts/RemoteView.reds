// scripts/tandem/RemoteView.reds outside the game: what our V's remote view
// reads (the takeover's controlled object), what it asks the rules
// (TandemRemoteRules, core/include/tandem/remote_views.hpp) and what it does
// with their answers, in a fake world (World.reds).

// The rules, as core/src/remote_views.cpp answers them.
public abstract class VmStubsRemote {
  // RemoteSort: 1 camera, 2 turret, 4 another device held, 3 a car; -1 none.
  public static func TandemRemoteRules_Sort(held: Bool, camera: Bool, turret: Bool, car: Bool, optics: Bool) -> Int32 {
    TandemVmSetStr("sort", s"\(held) \(camera) \(turret) \(car)");
    if held {
      return camera ? 1 : (turret ? 2 : 4);
    }
    if car {
      return 3;
    }
    return optics ? 5 : -1;
  }

  public static func TandemRemoteRules_IsOwnRestriction(noCameraControl: Bool, noMovement: Bool, on: Bool, sort: Int32, questHeld: Bool) -> Bool {
    if !on || questHeld || sort == 3 {
      return false;
    }
    return noCameraControl || (noMovement && sort == 5);
  }

  public static func TandemRemoteRules_Centre(on: Bool, view: Vector4, body: Vector4) -> Vector4 {
    return on ? view : body;
  }

  // 0 the same, 1 changed (nothing to say), 2 a new view, 3 back in its body.
  public static func TandemRemoteRules_Changed(lastSort: Int32, sameObject: Bool, on: Bool, sort: Int32) -> Int32 {
    if sort == lastSort && sameObject {
      return 0;
    }
    if on {
      return 2;
    }
    return lastSort >= 0 ? 3 : 1;
  }

  public static func TandemRemoteRules_SayUnshared(on: Bool, sort: Int32, sensor: Bool, said: Bool) -> Bool {
    return on && sort == 4 && !said && !sensor;
  }

  public static func TandemRemoteRules_RefusedTheirs(player: Uint32, copyOwner: Uint32, carOwner: Uint32) -> Bool {
    return copyOwner == player && carOwner == 0u;
  }

  public static func TandemRemoteRules_OurOwnCar(copyOwner: Uint32, shared: Uint32, playerVehicle: Bool, taken: Bool) -> Bool {
    return copyOwner == 0u && shared == 0u && (playerVehicle || taken);
  }
}

// The takeover system, holding what a test gives it.
public class VmTakeOver extends TakeOverControlSystem {
  public let vmHeld: ref<GameObject>;
  public let vmQuest: Bool;

  public func GetControlledObject() -> ref<GameObject> {
    return this.vmHeld;
  }

  public func IsInputLockedFromQuest() -> Bool {
    return this.vmQuest;
  }
}

public class VmCamera extends SurveillanceCamera {}

public class VmTurret extends SecurityTurret {}

// A held device that is no sensor device.
public class VmDevice extends InteractiveDevice {}

public abstract class VmRemote {
  public static func TakeOver() -> ref<VmTakeOver> {
    let control = new VmTakeOver();
    TandemVmSet("system:TakeOverControlSystem", control);
    return control;
  }

  public static func Hold(control: ref<VmTakeOver>, held: ref<GameObject>, hash: Uint64, at: Vector4) -> Void {
    TandemVmPlace(held, EntityID.FromHash(hash), at, 0.0);
    control.vmHeld = held;
  }
}

public class TandemVmTestRemoteCar {
  // A car driven remotely is read from our V's player state machine
  // (EntityIDVehicleRemoteControlled) and counts only while the car says it
  // is driven remotely; the takeover's object comes first.
  public static func TestOursReadsTheRemoteCar() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let car = VmScene.Car(5000ul, t"Vehicle.v_standard2_archer_hella_player", new Vector4(0.0, 40.0, 0.0, 1.0));
    car.vmRemote = true;
    VmScene.StateMachine().SetEntityID(GetAllBlackboardDefs().PlayerStateMachine.EntityIDVehicleRemoteControlled, car.GetEntityID());

    let ours = TandemRemoteView.Ours(game);
    TandemVmEqualStr(TandemVmGetStr("sort"), "false false false true", "no takeover, a car");
    TandemVmAssert(ours.on && ours.sort == 3, "a car driven remotely");
    TandemVmAssert(ours.object == car && ours.view.Y == 40.0, "the car, where it is");
    TandemVmAssert(ours.traffic == 0u, "no shared vehicle (no traffic system)");

    car.vmRemote = false;
    TandemVmAssert(TandemRemoteView.Ours(game).sort == -1, "the id stays but the car is not driven remotely: none");

    car.vmRemote = true;
    let control = VmRemote.TakeOver();
    VmRemote.Hold(control, new VmCamera(), 4096ul, new Vector4(10.0, 0.0, 0.0, 1.0));
    TandemVmAssert(TandemRemoteView.Ours(game).sort == 1, "the takeover's camera first");
    TandemVmEqualStr(TandemVmGetStr("sort"), "true true false false", "the car not read then");
  }

  // Our own car driven remotely: no copy owner, not a shared vehicle, a
  // player's car (or one our V took).
  public static func TestOurOwnCar() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let car = VmScene.Car(5001ul, t"Vehicle.v_sport1_quadra_turbo_player", new Vector4(0.0, 10.0, 0.0, 1.0));
    car.vmRemote = true;
    car.vmPlayers = true;
    VmScene.StateMachine().SetEntityID(GetAllBlackboardDefs().PlayerStateMachine.EntityIDVehicleRemoteControlled, car.GetEntityID());
    TandemVmAssert(!IsDefined(TandemRemoteView.OurOwnCar(game)), "no system: none");
    let system = VmTandemSystem.Register();
    TandemVmAssert(TandemRemoteView.OurOwnCar(game) == car, "our garage's car");
    system.vmCopyOwner = 3u;
    TandemVmAssert(!IsDefined(TandemRemoteView.OurOwnCar(game)), "another player's copy: not ours");
    system.vmCopyOwner = 0u;
    car.vmPlayers = false;
    TandemVmAssert(!IsDefined(TandemRemoteView.OurOwnCar(game)), "a world car: not ours");
  }

  // A refused takeover (Hacks.reds queues it): logged, counted, and told
  // in words: the car of the player who refused, else a car someone drives.
  public static func TestRefusedTakeoverNotice() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmSession.Join(2u, "Judy");
    let system = VmTandemSystem.Register();
    system.vmCopyOwner = 2u;
    let view = new TandemRemoteView();
    view.Start(game);
    let refused: TandemStreamedPoint;
    refused.entity = EntityID.FromHash(5002ul);
    refused.value = 2;
    VmSession.Queue(TandemPointKind.RemoteRefused(), refused);

    view.Sample();
    TandemVmEqualStr(TandemVmGetStr("log"), "remote: our V's takeover of 138A refused: player 2 drives it, or it is their car", "logged");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "one notice");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Remote-CarTheirs: ") && StrContains(TandemVmGetStr("notice"), "Judy"), "their car, by name: " + TandemVmGetStr("notice"));

    system.vmCopyOwner = 0u;
    VmSession.Queue(TandemPointKind.RemoteRefused(), refused);
    view.Sample();
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Remote-CarBusy: ") && StrContains(TandemVmGetStr("notice"), "Judy"), "a car they drive: " + TandemVmGetStr("notice"));
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("notices"), 2, "each refusal told once");
  }
}

public class TandemVmTestRemoteView {
  // Ours passes the rule what the takeover holds (a camera, a turret, another
  // device) and reads the view from it.
  public static func TestOursReadsTheTakeover() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    let none = TandemRemoteView.Ours(game);
    TandemVmAssert(!none.on && none.sort == -1, "no V: no view");

    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let control = VmRemote.TakeOver();
    VmRemote.Hold(control, new VmCamera(), 4096ul, new Vector4(10.0, 20.0, 5.0, 1.0));
    let camera = TandemRemoteView.Ours(game);
    TandemVmEqualStr(TandemVmGetStr("sort"), "true true false false", "held, a camera");
    TandemVmAssert(camera.on && camera.sort == 1, "a camera view");
    TandemVmAssert(camera.view.X == 10.0 && camera.view.Y == 20.0 && camera.view.Z == 5.0, "where the camera is");
    TandemVmAssert(camera.object == control.vmHeld, "the object");
    TandemVmAssert(!camera.quest, "not the quest's");

    VmRemote.Hold(control, new VmTurret(), 4097ul, new Vector4(1.0, 1.0, 1.0, 1.0));
    control.vmQuest = true;
    let turret = TandemRemoteView.Ours(game);
    TandemVmEqualStr(TandemVmGetStr("sort"), "true false true false", "held, a turret");
    TandemVmAssert(turret.sort == 2 && turret.quest, "a turret the quest holds");

    VmRemote.Hold(control, new VmDevice(), 4098ul, new Vector4(1.0, 1.0, 1.0, 1.0));
    TandemVmAssert(TandemRemoteView.Ours(game).sort == 4, "another device");
  }

  // The time bubble's centre is the view while there is one.
  public static func TestCentreAndRestriction() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let body = new Vector4(5.0, 5.0, 0.0, 1.0);
    let read16 = TandemRemoteView.OurCentre(game, body);
    TandemVmAssert(read16.X == 5.0, "no view: our body");
    let control = VmRemote.TakeOver();
    VmRemote.Hold(control, new VmCamera(), 4096ul, new Vector4(10.0, 20.0, 5.0, 1.0));
    let read15 = TandemRemoteView.OurCentre(game, body);
    TandemVmAssert(read15.X == 10.0, "a camera view: the camera");

    let restriction = VmScene.Record(t"GameplayRestriction.NoCameraControl", gamedataStatusEffectType.Misc, []);
    TandemVmAssert(TandemRemoteView.IsOwnRestriction(game, restriction), "the takeover's own NoCameraControl is our remote view's");
    let other = VmScene.Record(t"GameplayRestriction.NoMovement", gamedataStatusEffectType.Misc, []);
    TandemVmAssert(!TandemRemoteView.IsOwnRestriction(game, other), "another restriction is not");
    control.vmQuest = true;
    TandemVmAssert(!TandemRemoteView.IsOwnRestriction(game, restriction), "a quest's takeover: the story's");
  }

  // Sample logs a new view and the return to the body once each, and
  // registers a held device that cannot be shared once.
  public static func TestSampleSaysChangesOnce() -> Void {
    VmScene.Reset();
    let game = GetGameInstance();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let control = VmRemote.TakeOver();
    let view = new TandemRemoteView();
    view.Start(game);

    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("logs"), 0, "no view, none before: nothing said");

    VmRemote.Hold(control, new VmCamera(), 4096ul, new Vector4(0.0, 30.0, 0.0, 1.0));
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("logs"), 1, "a new view: said");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "remote: our V looks through camera 1000, 30"), "what, which (its id) and how far from its body: " + TandemVmGetStr("log"));
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("logs"), 1, "the same view: not said again");

    control.vmHeld = null;
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("logs"), 2, "let go: said");
    TandemVmEqualStr(TandemVmGetStr("log"), "remote: our V is back in its body", "back in its body");

    VmRemote.Hold(control, new VmDevice(), 4098ul, new Vector4(0.0, 5.0, 0.0, 1.0));
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "a device that is no sensor device: registered");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "held device unshared: our V holds a device that is no sensor device (1002): its copies do not turn with it", "which");
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "once for that device");
    VmRemote.Hold(control, new VmCamera(), 4096ul, new Vector4(0.0, 30.0, 0.0, 1.0));
    view.Sample();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "a camera: none");
  }
}
