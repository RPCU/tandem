// A V's remote view (docs/architecture/remote-views.md; engine facts:
// docs/research/engine/devices.md §13.182): its camera leaves its body for
// something it controls, the body standing where it was.
//
// - What: the takeover system's controlled object (a security camera, a
//   chain of them, a turret, a sniper nest or another device the takeover
//   holds: TakeOverControlSystem.GetControlledObject), or the car the
//   player state machine says it drives remotely (EntityIDVehicleRemote-
//   Controlled, the take control quickhack). Read on the game thread.
// - Said: as our Activity (kind 9, Activities.reds SampleOurs): its sort,
//   the object, where the view is (again each 8 m a car drives), the shared
//   vehicle it drives. The host links us where we look from too, and gives
//   us a shared car we drive (regions.md, traffic.md); time bubbles centre
//   on the view (Time.reds); the partners' party HUD says it (PartyHud.reds).
// - A car another V drives or drives remotely, or a partner's car, is
//   refused at the takeover (Hacks.reds, read and queue only): told here,
//   on the tick, with who drives it.
// - A car of our own driven remotely (our garage's, one our V took) is our
//   car to the others: its Seat says so with no seat of ours in it
//   (`tandemRemote`, Seats.reds SendSeat), its VehicleState streams, their
//   copy follows it and our puppet stays on foot.
// - A held sensor device (a camera, a turret, a sniper nest) turns on the
//   others' copies (Turrets.reds), a spawned one named by its place; another
//   device held is registered (held device unshared).
//
// tools/game.sh cmd remote (ours, and the others') | remote camera (our V
// takes the nearest camera, as its control gives it) | remote turret (the
// nearest turret not the police's) |
// remote nest (a sniper nest) | remote car (the take control quickhack's
// own event on the nearest vehicle another game runs, else the nearest) |
// remote car theirs (only one another game runs, within 120 m, else none) | remote own (our summoned car) | remote push SPEED (our remote car pushed ahead, or back when something stands ahead and nothing behind, m/s) | remote
// off (back to our V).

// Our V's remote view as read now.
public class TandemRemoteRead {
  public let on: Bool;
  // RemoteSort: 0 other, 1 camera, 2 turret, 3 vehicle, 4 another device.
  public let sort: Int32;
  public let object: wref<GameObject>;
  public let view: Vector4;
  // The shared vehicle it drives (0: none, or not shared).
  public let traffic: Uint32;
  // The quest holds the takeover (TakeOverControlSystem.IsInputLockedFromQuest).
  public let quest: Bool;
  // Through a partner's optics (sort 5, Optics.reds): whose (0: none).
  public let player: Uint32;
}

public class TandemRemoteView {
  private let m_game: GameInstance;
  // What we last read: its sort, the object, and the fallbacks said.
  private let m_sort: Int32;
  private let m_object: EntityID;
  private let m_unshared: EntityID;
  private let m_refusals: Int32;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_sort = -1;
  }

  public static func Of(game: GameInstance) -> ref<TandemRemoteView> {
    let activities = TandemActivities.Of(game);
    return IsDefined(activities) ? activities.Remote() : null;
  }

  // ---- ours ----

  public static func Ours(game: GameInstance) -> ref<TandemRemoteRead> {
    let out = new TandemRemoteRead();
    out.sort = -1;
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return out;
    }
    let control = GameInstance.GetScriptableSystemsContainer(game).Get(n"TakeOverControlSystem") as TakeOverControlSystem;
    let held = IsDefined(control) ? control.GetControlledObject() : null;
    // The takeover's object first; a car driven remotely only without one; a
    // partner's eyes (Optics.reds) only without either.
    let car = !IsDefined(held) ? TandemRemoteView.OurCar(game, player) : null;
    let looking = !IsDefined(held) && !IsDefined(car) ? TandemOptics.Looking(game) : 0u;
    out.sort = TandemRemoteRules.Sort(IsDefined(held), IsDefined(held as SurveillanceCamera), IsDefined(held as SecurityTurret), IsDefined(car), looking != 0u);
    out.on = out.sort >= 0;
    if looking != 0u {
      out.player = looking;
      out.view = TandemOptics.ViewPlace(game);
      return out;
    }
    if IsDefined(held) {
      out.object = held;
      out.view = held.GetWorldPosition();
      out.quest = control.IsInputLockedFromQuest();
      return out;
    }
    if IsDefined(car) {
      out.object = car;
      out.view = car.GetWorldPosition();
      let traffic = TandemTraffic.Of(game);
      out.traffic = IsDefined(traffic) ? traffic.IdOfBody(car.GetEntityID()) : 0u;
    }
    return out;
  }

  // The car our V drives remotely (none: none).
  public static func OurCar(game: GameInstance, player: ref<PlayerPuppet>) -> ref<VehicleObject> {
    let psm = IsDefined(player) ? player.GetPlayerStateMachineBlackboard() : null;
    if !IsDefined(psm) {
      return null;
    }
    let id = psm.GetEntityID(GetAllBlackboardDefs().PlayerStateMachine.EntityIDVehicleRemoteControlled);
    if !EntityID.IsDefined(id) {
      return null;
    }
    let car: wref<VehicleObject>;
    if !VehicleComponent.GetVehicleFromID(game, id, car) || !IsDefined(car) || !car.IsVehicleRemoteControlled() {
      return null;
    }
    return car;
  }

  // (test, remote push) What stands in a car's way, ahead (way 1) or behind
  // (-1): a box 1.8 m wide from 3.2 to 7.8 m of its centre (past its own
  // bumpers), 0.6 to 1.4 m up (over a kerb), overlapped as the game's own
  // probes do (NPCBase.IsUnderneathVehicle): "a vehicle", "a wall", "nothing".
  public static func InTheWay(game: GameInstance, car: ref<VehicleObject>, way: Float) -> String {
    let queries = GameInstance.GetSpatialQueriesSystem(game);
    let centre = car.GetWorldPosition() + car.GetWorldForward() * (5.5 * way);
    centre.Z += 1.0;
    let extents = new Vector4(0.9, 2.3, 0.4, 0.0);
    let turn = Quaternion.ToEulerAngles(car.GetWorldOrientation());
    let hit: TraceResult; // assigned on every path
    if queries.Overlap(extents, centre, turn, n"Vehicle", hit) {
      return "a vehicle";
    }
    if queries.Overlap(extents, centre, turn, n"Static", hit) {
      return "a wall";
    }
    return "nothing";
  }

  // Where our V's time bubble is (Time.reds): its remote view while it has
  // one (what it sees and acts on), else its body.
  public static func OurCentre(game: GameInstance, body: Vector4) -> Vector4 {
    let ours = TandemRemoteView.Ours(game);
    return TandemRemoteRules.Centre(ours.on, ours.view, body);
  }

  // The takeover's own NoCameraControl is our V's remote view, not the
  // story's body mode (Spectate.reds: no scripted moment of it), unless a
  // quest holds the takeover.
  // Through a partner's optics, the NoMovement that holds our V still is
  // ours too (Optics.reds).
  public static func IsOwnRestriction(game: GameInstance, record: wref<StatusEffect_Record>) -> Bool {
    let id = IsDefined(record) ? record.GetID() : TDBID.None();
    let ours = TandemRemoteView.Ours(game);
    return TandemRemoteRules.IsOwnRestriction(id == t"GameplayRestriction.NoCameraControl", id == t"GameplayRestriction.NoMovement", ours.on, ours.sort, ours.quest);
  }

  // ---- the others' ----

  // Another player's remote view: its sort (-1: none).
  public static func SortOf(player: Uint32) -> Int32 {
    return TandemRemoteRules.SortOf(player);
  }

  // Where it is (W 0: none, or not said).
  public static func ViewOf(player: Uint32) -> Vector4 {
    return TandemRemoteRules.ViewOf(player);
  }

  // Where another V's time bubble is: its view while it has one, else
  // `body` (its V's place).
  public static func CentreOf(player: Uint32, body: Vector4) -> Vector4 {
    return TandemRemoteRules.CentreOf(player, body);
  }

  // Another player sits in a vehicle (its Seat), not one it drives remotely
  // (the slot `tandemRemote`: its body is on foot).
  public static func Seated(player: Uint32) -> Bool {
    return TandemRemoteRules.Seated(TDBID.IsValid(TandemNative.RemoteSeatVehicle(player)), TandemNative.RemoteSeatSlot(player));
  }

  // Who else drives this shared vehicle remotely (0: nobody).
  public static func RemoteDriverOf(traffic: Uint32) -> Uint32 {
    return TandemRemoteRules.RemoteDriverOf(traffic);
  }

  // The player whose car this is, or who drives it, remotely or at its
  // wheel (0: ours to take). From the takeover's hook: read only.
  public static func TakenBy(game: GameInstance, car: ref<VehicleObject>) -> Uint32 {
    let system = TandemSystem.Of(game);
    if !IsDefined(car) || !IsDefined(system) {
      return 0u;
    }
    let id = car.GetEntityID();
    let traffic = TandemTraffic.Of(game);
    let shared = IsDefined(traffic) ? traffic.IdOfBody(id) : 0u;
    return TandemRemoteRules.CarHolder(system.You(), system.CopyOwnerOf(id), shared);
  }

  // (test) TestQuery.reds "remote [player N]": "SORT X Y Z TRAFFIC", none.
  public static func Query(game: GameInstance, player: Uint32) -> String {
    let sort = -1;
    let at = new Vector4(0.0, 0.0, 0.0, 0.0);
    let traffic = 0u;
    if player == 0u {
      let ours = TandemRemoteView.Ours(game);
      if ours.on {
        sort = ours.sort;
        at = ours.view;
        traffic = ours.traffic;
      }
    } else {
      for busy in TandemActivity.Others() {
        if busy.player == player && busy.kind == 9 {
          sort = busy.entry;
          at = new Vector4(busy.viewX, busy.viewY, busy.viewZ, 1.0);
          traffic = busy.traffic;
        }
      }
    }
    if sort < 0 {
      return "none";
    }
    let names = ["other", "camera", "turret", "vehicle", "device", "optics"];
    let name = sort < ArraySize(names) ? names[sort] : "other";
    return s"\(name) \(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2)) \(traffic)";
  }

  // ---- the tick (Activities.reds, four times a second) ----

  // What our V looks through now, logged as it changes; what cannot be
  // shared registered; refused takeovers told.
  public func Sample() -> ref<TandemRemoteRead> {
    let ours = TandemRemoteView.Ours(this.m_game);
    let id = ours.on && IsDefined(ours.object) ? ours.object.GetEntityID() : EntityID.FromHash(0ul);
    let change = TandemRemoteRules.Changed(this.m_sort, id == this.m_object, ours.on, ours.sort);
    if change == 2 {
      let player = GetPlayer(this.m_game);
      let body = IsDefined(player) ? player.GetWorldPosition() : ours.view;
      TandemNative.Log(s"remote: our V \(TandemRemoteView.SortName(ours.sort)) \(TandemNative.EntityHex(id)), \(Vector4.Distance(body, ours.view)) m from its body\(ours.traffic != 0u ? s", shared vehicle \(ours.traffic)" : "")\(ours.quest ? ", the quest's" : "")");
    } else if change == 3 {
      TandemNative.Log("remote: our V is back in its body");
    }
    if change != 0 {
      this.m_sort = ours.sort;
      this.m_object = id;
    }
    // A sensor device's aim travels (Turrets.reds, TurretHands: by its static
    // id, a spawned one by its place); another device's has nothing to turn.
    if TandemRemoteRules.SayUnshared(ours.on, ours.sort, IsDefined(ours.object as SensorDevice), id == this.m_unshared) {
      this.m_unshared = id;
      TandemDegraded.Fallback("held device unshared", s"our V holds a device that is no sensor device (\(TandemNative.EntityHex(id))): its copies do not turn with it");
    }
    for refused in TandemStreaming.TakePoints(TandemPointKind.RemoteRefused()) {
      this.m_refusals += 1;
      let player = Cast<Uint32>(refused.value);
      TandemNative.Log(s"remote: our V's takeover of \(TandemNative.EntityHex(refused.entity)) refused: player \(player) drives it, or it is their car");
      let system = TandemSystem.Of(this.m_game);
      let theirs = IsDefined(system) && TandemRemoteRules.RefusedTheirs(player, system.CopyOwnerOf(refused.entity), system.CarOwnerOf(refused.entity));
      TandemText.Notice(this.m_game, theirs ? "Remote-CarTheirs" : "Remote-CarBusy", TandemCoop.NameOf(player));
    }
    return ours;
  }

  // The car our V drives remotely when it is a car of ours, not a shared
  // world vehicle (our garage's, one our V took): our car to the others,
  // with no seat of ours in it (Seats.reds SendSeat, System.reds SampleLocal).
  public static func OurOwnCar(game: GameInstance) -> ref<VehicleObject> {
    let car = TandemRemoteView.OurCar(game, GetPlayer(game));
    let system = TandemSystem.Of(game);
    let traffic = TandemTraffic.Of(game);
    if !IsDefined(car) || !IsDefined(system) {
      return null;
    }
    let id = car.GetEntityID();
    let shared = IsDefined(traffic) ? traffic.IdOfBody(id) : 0u;
    let taken = IsDefined(traffic) && traffic.Taken(id);
    return TandemRemoteRules.OurOwnCar(system.CopyOwnerOf(id), shared, car.IsPlayerVehicle(), taken) ? car : null;
  }

  public static func SortName(sort: Int32) -> String {
    switch sort {
      case 1:
        return "looks through camera";
      case 2:
        return "holds turret";
      case 3:
        return "drives remotely";
      case 4:
        return "holds device";
      case 5:
        return "looks through a partner's optics";
      default:
        return "looks through";
    }
  }

  // The party HUD's words for a partner's remote view (PartyHud.reds).
  public static func PartyKey(sort: Int32) -> String {
    switch sort {
      case 1:
        return "Party-Camera";
      case 2:
        return "Party-Turret";
      case 3:
        return "Party-RemoteCar";
      case 5:
        return "Party-Optics";
      default:
        return "Party-Remote";
    }
  }

  // ---- commands (tools/game.sh cmd remote ...) ----

  public func Command(command: String) -> Void {
    let game = this.m_game;
    let words = StrSplit(command, " ");
    let verb = ArraySize(words) > 1 ? words[1] : "";
    let player = GetPlayer(game);
    if !IsDefined(player) {
      TandemNative.Log("remote: no V");
      return;
    }
    if Equals(verb, "") {
      let ours = TandemRemoteView.Ours(game);
      let id = ours.on && IsDefined(ours.object) ? ours.object.GetEntityID() : EntityID.FromHash(0ul);
      let body = player.GetWorldPosition();
      let line = ours.on ? s"\(TandemRemoteView.SortName(ours.sort)) \(TandemNative.EntityHex(id)) at \(ours.view.X) \(ours.view.Y) \(ours.view.Z), \(Vector4.Distance(body, ours.view)) m from its body, shared vehicle \(ours.traffic)" : "none";
      let others = "";
      for busy in TandemActivity.Others() {
        if busy.kind == 9 {
          others += s" player \(busy.player): sort \(busy.entry) at \(busy.viewX) \(busy.viewY) \(busy.viewZ), vehicle \(busy.traffic);";
        }
      }
      TandemNative.Log(s"remote: ours \(line); others:\(StrLen(others) > 0 ? others : " none"); takeovers refused \(this.m_refusals)");
    } else if Equals(verb, "camera") || Equals(verb, "turret") || Equals(verb, "nest") {
      // A turret is one the session follows (Devices.reds kind "sentry", as
      // the scenarios' "device near sentry" names it), not the police's at a
      // street corner, which may stand nearer and has no copy that turns.
      let kind = Equals(verb, "turret") ? "sentry" : verb;
      let devices = TandemDevices.Get(game);
      let device = IsDefined(devices) ? devices.NearestOf(kind, 60.0) : null;
      if !IsDefined(device) {
        TandemNative.Log(s"remote: no \(verb) within 60 m");
        return;
      }
      // As its control panel gives it (TakeOverControlSystem.RequestTakeControl).
      let take = new ToggleTakeOverControl();
      take.SetProperties(false, false);
      TakeOverControlSystem.RequestTakeControl(device, take);
      TandemNative.Log(s"remote: our V takes control of \(verb) \(TandemNative.EntityHex(device.GetEntityID()))");
    } else if Equals(verb, "car") {
      let traffic = TandemTraffic.Of(game);
      // One another game runs first, the quickhack's case worth testing (the
      // nearest was the partner's own traffic: pair-remote-car, 2026-12-01).
      // "theirs": no other (a guest just joined has its proxies' bodies yet
      // to come, two a second, and took its own crowd car: 2026-12-05).
      // Within 120 m (the street's share radius), not 40: the other game's
      // cars within 40 m of the test field were two crowd cars driving off
      // and Judy's van, a quest car (pair-remote-car, 2026-12-05).
      let theirs = ArraySize(words) > 2 && Equals(words[2], "theirs");
      let reach = theirs ? 120.0 : 40.0;
      let car = IsDefined(traffic) ? traffic.NearestProxyBody(player.GetWorldPosition(), reach) : null;
      if !IsDefined(car) && IsDefined(traffic) && !theirs {
        car = traffic.NearestBody(player.GetWorldPosition(), 40.0);
      }
      let ps = IsDefined(car) ? car.GetVehiclePS() : null;
      if !IsDefined(ps) {
        TandemNative.Log(theirs ? "remote: no vehicle another game runs within 120 m" : "remote: no vehicle within 40 m");
        return;
      }
      // The quickhack's own action, to the car's state (its takeover hook
      // runs: VehicleComponentPS.OnToggleTakeOverControl).
      let take = new ToggleTakeOverControl();
      take.SetProperties(false, true);
      take.SetExecutor(player);
      GameInstance.GetPersistencySystem(game).QueuePSEvent(ps.GetID(), ps.GetClassName(), take);
      let id = IsDefined(traffic) ? traffic.IdOfBody(car.GetEntityID()) : 0u;
      TandemNative.Log(s"remote: our V takes control of vehicle \(TandemNative.EntityHex(car.GetEntityID())) (shared vehicle \(id))");
    } else if Equals(verb, "own") {
      // Our summoned car (the garage's): the take control quickhack's event.
      let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().VehicleSummonData);
      let summoned = IsDefined(board) ? board.GetEntityID(GetAllBlackboardDefs().VehicleSummonData.SummonedVehicleEntityID) : EntityID.FromHash(0ul);
      let car = GameInstance.FindEntityByID(game, summoned) as VehicleObject;
      let ps = IsDefined(car) ? car.GetVehiclePS() : null;
      if !IsDefined(ps) {
        TandemNative.Log("remote: no summoned car of ours here");
        return;
      }
      let take = new ToggleTakeOverControl();
      take.SetProperties(false, true);
      take.SetExecutor(player);
      GameInstance.GetPersistencySystem(game).QueuePSEvent(ps.GetID(), ps.GetClassName(), take);
      TandemNative.Log(s"remote: our V takes control of our own car \(TandemNative.EntityHex(car.GetEntityID())) (\(TandemNames.Of(car.GetRecordID())))");
    } else if Equals(verb, "push") {
      let car = TandemRemoteView.OurCar(game, player);
      if !IsDefined(car) {
        TandemNative.Log("remote: our V drives no car remotely");
        return;
      }
      let speed = ArraySize(words) > 2 ? StringToFloat(words[2]) : 8.0;
      let at = car.GetWorldPosition();
      // Pushed where it has room: ahead, else back when something stands
      // ahead and nothing behind. The partner's car summoned beside another
      // of its own an earlier scenario left at the summon spot was pushed
      // 1.5 m into it and stopped (pair-remote-own-car, 2026-12-06 11:27).
      let ahead = TandemRemoteView.InTheWay(game, car, 1.0);
      let behind = TandemRemoteView.InTheWay(game, car, -1.0);
      let back = !Equals(ahead, "nothing") && Equals(behind, "nothing");
      let forward = car.GetWorldForward() * (back ? -1.0 : 1.0);
      let mass = car.GetTotalMass();
      car.PhysicsWakeUp();
      let impulse = new PhysicalImpulseEvent();
      impulse.radius = 1.0;
      impulse.worldPosition.X = at.X;
      impulse.worldPosition.Y = at.Y;
      impulse.worldPosition.Z = at.Z + 0.5;
      impulse.worldImpulse.X = forward.X * speed * mass;
      impulse.worldImpulse.Y = forward.Y * speed * mass;
      impulse.worldImpulse.Z = 0.0;
      car.QueueEvent(impulse);
      TandemNative.Log(s"remote: our remote car pushed \(back ? "back" : "ahead") at \(speed) m/s from \(at.X) \(at.Y) \(at.Z) (ahead: \(ahead), behind: \(behind))");
    } else if Equals(verb, "off") {
      TakeOverControlSystem.ReleaseControlOfRemoteControlledVehicle(game, player.GetEntityID());
      TakeOverControlSystem.ReleaseControl(game);
      TandemNative.Log("remote: our V lets go (back to its body)");
    } else {
      TandemNative.Log(s"remote: unknown command \(command)");
    }
  }
}
