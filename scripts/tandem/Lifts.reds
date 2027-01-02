// Lifts, the same ride for everyone in them (docs/architecture/devices.md,
// "Riding a lift"). Where a lift goes is a device's state (Devices.reds: its
// floor, a quest's hold). Here, what its ride needs besides:
//
// - who rides it: the others' Vs and the NPCs they run stand in OUR cabin,
//   at their own height over its floor (TandemLiftNative, core
//   tandem/lifts.hpp), an NPC out of its workspot, which would keep it on the
//   floor it left;
// - how fast it goes: the game halves the speed of a cabin our V is in
//   (LiftSetup's empty multiplier), and a quest sets its own on the host's
//   alone: each cabin goes as the host's, slowed by any V inside;
// - where a quest puts it (a teleport, no ride): the others' are put there
//   too, our V with its cabin;
// - its doors wait a moment for a V beside it.
//
// The pace and the jumps travel as a device's state does (one arbiter, in
// order), under names no device has.
public class TandemLiftRider {
  public let id: Uint32;
  public let since: Float;
  public let at: Float;
  // Its height over our cabin's floor since it stood in it, for the log.
  public let low: Float;
  public let high: Float;
}

public class TandemLift {
  public let entity: EntityID;
  public let device: wref<LiftDevice>;
  public let lookedAt: Float;
  public let pacedAt: Float;
  public let busy: Bool;
  public let movement: Int32;
  public let floor: Int32;
  // Put at that floor by the host's word, until then no ride there.
  public let putAt: Int32;
  public let putUntil: Float;
  public let riders: array<ref<TandemLiftRider>>;
  // Its pace as last told (host) or as our world had it (guest, `ownKept`).
  public let paceTold: Bool;
  public let timed: Bool;
  public let pace: Int32;
  public let ownKept: Bool;
  // Our V put with its cabin (Jump): from where, over what floor.
  public let takesAt: Float;
  public let takesFrom: Vector4;
  public let takesOver: Float;
}

// The host's word on a lift's pace, kept for the lifts not in our world yet.
public class TandemLiftPace {
  public let entity: EntityID;
  public let timed: Bool;
  public let pace: Int32;
}

public class TandemLifts {
  private let m_game: GameInstance;
  private let m_lifts: array<ref<TandemLift>>;
  private let m_paces: array<ref<TandemLiftPace>>;
  private let m_jumps: Int32;
  private let m_now: Float;

  public static func New(game: GameInstance) -> ref<TandemLifts> {
    let lifts = new TandemLifts();
    lifts.m_game = game;
    return lifts;
  }

  public static func PaceName() -> CName {
    return n"TandemLiftPace";
  }

  public static func JumpName() -> CName {
    return n"TandemLiftJump";
  }

  // An action of ours that follows another game's lift never waits.
  public static func NeverWaits() -> Int32 {
    return 1000;
  }

  // Our copy is on its way: no failure to become what the host has.
  public static func OnItsWay(ps: ref<ScriptableDeviceComponentPS>) -> Bool {
    let lift = ps as LiftControllerPS;
    return IsDefined(lift) && TandemLiftNative.OnItsWay(EnumInt(lift.GetMovementState()));
  }

  private func Find(entity: EntityID) -> ref<TandemLift> {
    for lift in this.m_lifts {
      if lift.entity == entity {
        return lift;
      }
    }
    return null;
  }

  // ---- our world ----

  public func Came(owner: ref<Device>) -> Void {
    let device = owner as LiftDevice;
    if !IsDefined(device) {
      return;
    }
    let lift = this.Find(owner.GetEntityID());
    if !IsDefined(lift) {
      lift = new TandemLift();
      lift.entity = owner.GetEntityID();
      ArrayPush(this.m_lifts, lift);
    }
    lift.device = device;
    lift.movement = device.TandemMovement();
    lift.floor = device.TandemFloor();
  }

  public func Went(entity: EntityID) -> Void {
    let i = ArraySize(this.m_lifts) - 1;
    while i >= 0 {
      if this.m_lifts[i].entity == entity {
        ArrayErase(this.m_lifts, i);
        TandemLiftNative.Forget(entity);
      }
      i -= 1;
    }
  }

  // ---- the session ----

  public func Tick(now: Float, you: Uint32, host: Bool) -> Void {
    this.m_now = now;
    for lift in this.m_lifts {
      let device = lift.device;
      if IsDefined(device) {
        let movement = device.TandemMovement();
        let floor = device.TandemFloor();
        if movement != lift.movement || floor != lift.floor {
          // Told now, not at its turn among the devices around us (up to a
          // second later): every cabin leaves at once.
          lift.movement = movement;
          lift.floor = floor;
          TandemDevices.Get(this.m_game).LookSoon(lift.entity, n"LiftControllerPS");
        }
        if movement != 0 || lift.busy || now - lift.lookedAt >= 0.25 || now < lift.lookedAt {
          lift.lookedAt = now;
          this.Look(lift, device, movement, now);
        }
        if now - lift.pacedAt >= 1.0 || now < lift.pacedAt {
          lift.pacedAt = now;
          this.Pace(lift, device, you, host);
        }
        this.TakeOurV(lift, device, now);
      }
    }
    let awaited = TandemLiftNative.TakeAwaited();
    if awaited != 0u {
      TandemText.Notice(this.m_game, "Lift-Waits", TandemNative.PlayerName(awaited));
      TandemNative.Log(s"lifts: a lift waits for player \(awaited), beside it");
    }
  }

  public func End(worldStays: Bool) -> Void {
    TandemLiftNative.Clear();
    for lift in this.m_lifts {
      let device = lift.device;
      if worldStays && lift.ownKept && IsDefined(device) {
        device.TandemSetPace(lift.timed, lift.pace);
      }
      lift.ownKept = false;
      lift.paceTold = false;
      lift.busy = false;
      lift.takesAt = 0.0;
      lift.putUntil = 0.0;
      ArrayClear(lift.riders);
    }
    ArrayClear(this.m_paces);
  }

  // ---- who rides ----

  private func Look(lift: ref<TandemLift>, device: ref<LiftDevice>, movement: Int32, now: Float) -> Void {
    let cabin = device.TandemCabin();
    let riders = TandemLiftNative.Seen(lift.entity, cabin.X, cabin.Y, cabin.Z, movement);
    lift.busy = TandemLiftNative.Carries(lift.entity);
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      for id in riders {
        this.Rides(lift, system, id, cabin, now);
      }
    }
    let i = ArraySize(lift.riders) - 1;
    while i >= 0 {
      if !ArrayContains(riders, lift.riders[i].id) {
        this.Rode(lift, lift.riders[i]);
        ArrayErase(lift.riders, i);
      }
      i -= 1;
    }
  }

  private func Rides(lift: ref<TandemLift>, system: ref<TandemSystem>, id: Uint32, cabin: Vector4, now: Float) -> Void {
    let npcs = TandemNative.NpcPuppetId(0u);
    let body: ref<GameObject>;
    if id < npcs {
      body = system.PuppetOf(id);
    } else if IsDefined(system.Npcs()) {
      body = system.Npcs().RidesLift(id - npcs, now);
    }
    let rider: ref<TandemLiftRider>;
    for known in lift.riders {
      if known.id == id {
        rider = known;
      }
    }
    if !IsDefined(rider) {
      rider = new TandemLiftRider();
      rider.id = id;
      rider.since = now;
      rider.low = 1000.0;
      rider.high = -1000.0;
      ArrayPush(lift.riders, rider);
      TandemNative.Log(s"lifts: \(this.Who(id)) rides \(TandemNative.EntityHex(lift.entity)) with us");
    }
    rider.at = now;
    // (half a second to come onto our cabin)
    if IsDefined(body) && now - rider.since > 0.5 {
      let stands = body.GetWorldPosition();
      let over = stands.Z - cabin.Z;
      rider.low = MinF(rider.low, over);
      rider.high = MaxF(rider.high, over);
    }
  }

  private func Who(id: Uint32) -> String {
    let npcs = TandemNative.NpcPuppetId(0u);
    return id < npcs ? s"player \(id)" : s"proxy \(id - npcs)";
  }

  private func Rode(lift: ref<TandemLift>, rider: ref<TandemLiftRider>) -> Void {
    let stood = rider.high >= rider.low ? s"\(rider.low) to \(rider.high) m over its floor" : "too short to measure";
    TandemNative.Log(s"lifts: \(this.Who(rider.id)) rode \(TandemNative.EntityHex(lift.entity)) for \(rider.at - rider.since) s, \(stood)");
  }

  // ---- how fast ----

  // Host: told when it is not what was told. Guest: the host's word on ours.
  private func Pace(lift: ref<TandemLift>, device: ref<LiftDevice>, you: Uint32, host: Bool) -> Void {
    let timed = device.TandemTimed();
    let pace = device.TandemPace();
    if host {
      if !lift.paceTold || NotEquals(timed, lift.timed) || pace != lift.pace {
        lift.paceTold = true;
        lift.timed = timed;
        lift.pace = pace;
        TandemNative.ReportDevice(lift.entity, TandemLifts.PaceName(), timed ? 1 : 0, 0, pace, you);
      }
      return;
    }
    for word in this.m_paces {
      if word.entity == lift.entity && (NotEquals(word.timed, timed) || word.pace != pace) {
        if !lift.ownKept {
          lift.ownKept = true;
          lift.timed = timed;
          lift.pace = pace;
        }
        device.TandemSetPace(word.timed, word.pace);
        TandemNative.Log(s"lifts: \(TandemNative.EntityHex(lift.entity)) goes as the host's: \(word.pace) \(word.timed ? "ms a ride" : "mm/s") (ours \(pace))");
      }
    }
  }

  // ---- what the host says (Devices.reds HandleEvents) ----

  public func Takes(event: TandemDeviceEvent, host: Bool) -> Bool {
    if Equals(event.cls, TandemLifts.PaceName()) {
      if !host && event.kind == 1 {
        this.OnPace(event.entity, event.status == 1, event.value);
      }
      return true;
    }
    if Equals(event.cls, TandemLifts.JumpName()) {
      // (A record's jump is over: the lift's own floor says where it is.)
      if !host && event.kind == 1 && !event.quiet {
        this.OnJump(event.entity, event.value % 256);
      }
      return true;
    }
    return false;
  }

  private func OnPace(entity: EntityID, timed: Bool, pace: Int32) -> Void {
    let word: ref<TandemLiftPace>;
    for known in this.m_paces {
      if known.entity == entity {
        word = known;
      }
    }
    if !IsDefined(word) {
      word = new TandemLiftPace();
      word.entity = entity;
      ArrayPush(this.m_paces, word);
    }
    word.timed = timed;
    word.pace = pace;
    let lift = this.Find(entity);
    if IsDefined(lift) {
      lift.pacedAt = 0.0; // (now: it may leave next)
    }
  }

  // ---- put there ----

  // Host: its floor is not the one last seen, and it rode nowhere.
  public func TellJump(entity: EntityID, ps: ref<ScriptableDeviceComponentPS>, last: Int32, floor: Int32, you: Uint32) -> Void {
    let lift = ps as LiftControllerPS;
    if !IsDefined(lift) || !TandemLiftNative.Jumped(EnumInt(lift.GetMovementState()), last, floor) {
      return;
    }
    this.m_jumps += 1;
    TandemNative.ReportDevice(entity, TandemLifts.JumpName(), 1, 0, floor + 256 * (this.m_jumps % 65536), you);
    TandemNative.Log(s"lifts: \(TandemNative.EntityHex(entity)) was put at floor \(floor), from \(last): told");
  }

  private func OnJump(entity: EntityID, floor: Int32) -> Void {
    let lift = this.Find(entity);
    let device: wref<LiftDevice> = null;
    if IsDefined(lift) {
      device = lift.device;
    }
    if !IsDefined(device) {
      return;
    }
    let aboard = this.PutAt(lift, device, floor);
    TandemNative.Log(s"lifts: \(TandemNative.EntityHex(entity)) put at floor \(floor), as the host's\(aboard ? ", our V with it" : "")");
  }

  // Whether our V stood in it, and goes with it.
  private func PutAt(lift: ref<TandemLift>, device: ref<LiftDevice>, floor: Int32) -> Bool {
    let v = GetPlayer(this.m_game);
    let cabin = device.TandemCabin();
    // (A seat holds our V, a car's too: never teleported out of it.)
    let held = IsDefined(v) && (VehicleComponent.IsMountedToVehicle(this.m_game, v) || TandemTravel.Seated(this.m_game, v));
    let aboard = IsDefined(v) && !held && TandemLiftNative.Inside(cabin, v.GetWorldPosition());
    if aboard {
      lift.takesAt = this.m_now;
      lift.takesFrom = v.GetWorldPosition();
      lift.takesOver = cabin.Z;
    }
    lift.putAt = floor;
    lift.putUntil = this.m_now + 2.0;
    device.TandemPutAt(floor);
    return aboard;
  }

  // On its way to that floor already, put there: no ride to it.
  public func JustPut(entity: EntityID, floor: Int32) -> Bool {
    let lift = this.Find(entity);
    return IsDefined(lift) && lift.putAt == floor && this.m_now < lift.putUntil;
  }

  // Our V stood in a cabin that was put elsewhere: with it, once it is there.
  private func TakeOurV(lift: ref<TandemLift>, device: ref<LiftDevice>, now: Float) -> Void {
    if lift.takesAt <= 0.0 {
      return;
    }
    let cabin = device.TandemCabin();
    if AbsF(cabin.Z - lift.takesOver) > 0.5 {
      lift.takesAt = 0.0;
      let v = GetPlayer(this.m_game);
      // (Gone from it meanwhile, brought beside the host: not back into it.)
      if IsDefined(v) && Vector4.Distance(v.GetWorldPosition(), lift.takesFrom) < 3.0 {
        let to = lift.takesFrom;
        to.Z += cabin.Z - lift.takesOver + 0.05;
        GameInstance.GetTeleportationFacility(this.m_game).Teleport(v, to, TandemYawAngles(v.GetWorldYaw()));
      }
    } else if now - lift.takesAt > 2.0 || now < lift.takesAt {
      lift.takesAt = 0.0;
    }
  }

  // ---- tests ----

  // (test) The nearest lift: device lift put N (at floor N, as a quest's
  // teleport), pace MMS (its speed, as a quest sets it), npc (a passer-by beside
  // our V, in its cabin), spot HASH (a guest: the proxy nearest our V put in
  // that workspot where it stands, as Jackie leant in All Foods' lift).
  // script logic: a test command's verbs
  public func Command(entity: EntityID, verb: String, arg: String) -> Void {
    let lift = this.Find(entity);
    let device: wref<LiftDevice> = null;
    if IsDefined(lift) {
      device = lift.device;
    }
    let v = GetPlayer(this.m_game);
    if !IsDefined(device) || !IsDefined(v) {
      TandemNative.Log("lifts: no lift in our world within 200 m");
      return;
    }
    let name = TandemNative.EntityHex(entity);
    if Equals(verb, "put") {
      // (our V with it, as the quest teleports it)
      this.PutAt(lift, device, StringToInt(arg, 0));
      TandemNative.Log(s"lifts: \(name) put at floor \(arg) as a quest does");
    } else if Equals(verb, "pace") {
      device.TandemSetPace(false, StringToInt(arg, 2500));
      TandemNative.Log(s"lifts: \(name) now goes \(arg) mm/s as a quest sets it");
    } else if Equals(verb, "npc") {
      let spec = new DynamicEntitySpec();
      spec.recordID = t"Character.Judy";
      spec.position = v.GetWorldPosition() + v.GetWorldForward() * 0.9;
      spec.orientation = v.GetWorldOrientation();
      spec.alwaysSpawned = true;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Test");
      TandemEntities.Create(spec);
      TandemNative.Log(s"lifts: an NPC beside our V in \(name)");
    } else if Equals(verb, "spot") {
      let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
      TandemNative.Log(s"lifts: the nearest proxy put in workspot \(arg): \(system.Npcs().TestSpot(StringToUint64(arg)))");
    } else {
      TandemNative.Log(s"lifts: \(name) pace \(device.TandemPace()) timed \(device.TandemTimed()), movement \(device.TandemMovement()), cabin \(device.TandemCabin().ToString()), \(ArraySize(lift.riders)) riding");
    }
  }
}

// ---- the game's lift ----

@addMethod(LiftDevice)
public func TandemCabin() -> Vector4 {
  if !IsDefined(this.m_movingPlatform) {
    return this.GetWorldPosition();
  }
  let place = this.m_movingPlatform.GetLocalToWorld();
  return Matrix.GetTranslation(place);
}

@addMethod(LiftDevice)
public func TandemMovement() -> Int32 {
  let ps = this.GetDevicePS();
  return IsDefined(ps) ? EnumInt(ps.GetMovementState()) : 0;
}

@addMethod(LiftDevice)
public func TandemFloor() -> Int32 {
  let ps = this.GetDevicePS();
  return IsDefined(ps) ? ps.GetActiveFloor() : -1;
}

@addMethod(LiftDevice)
public func TandemTimed() -> Bool {
  let ps = this.GetDevicePS();
  return IsDefined(ps) && ps.IsLiftTravelTimeOverride();
}

// Milliseconds a ride when timed, else mm/s with a V inside.
@addMethod(LiftDevice)
public func TandemPace() -> Int32 {
  let ps = this.GetDevicePS();
  return IsDefined(ps) ? ps.TandemPace() : 0;
}

@addMethod(LiftDevice)
public func TandemSetPace(timed: Bool, pace: Int32) -> Void {
  let ps = this.GetDevicePS();
  if IsDefined(ps) {
    ps.TandemSetPace(timed, pace);
  }
}

// As a quest puts it there (QuestForceTeleportToFloor).
@addMethod(LiftDevice)
public func TandemPutAt(floor: Int32) -> Void {
  let ps = this.GetDevicePS();
  if !IsDefined(ps) {
    return;
  }
  let put = new QuestForceTeleportToFloor();
  put.clearanceLevel = 99;
  put.SetUp(ps);
  put.SetProperties(floor);
  GameInstance.GetPersistencySystem(this.GetGame()).QueuePSDeviceEvent(put);
}

@addMethod(LiftControllerPS)
public func TandemPace() -> Int32 {
  let pace = this.m_liftSetup.m_isLiftTravelTimeOverride ? this.m_liftSetup.m_liftTravelTimeOverride : this.m_liftSetup.m_liftSpeed;
  return RoundF(pace * 1000.0);
}

@addMethod(LiftControllerPS)
public func TandemSetPace(timed: Bool, pace: Int32) -> Void {
  this.m_liftSetup.m_isLiftTravelTimeOverride = timed;
  if timed {
    this.m_liftSetup.m_liftTravelTimeOverride = Cast<Float>(pace) / 1000.0;
  } else {
    this.m_liftSetup.m_liftSpeed = Cast<Float>(pace) / 1000.0;
  }
}

// An empty cabin goes at twice the speed of one our V is in: with another V
// in it, its own game's went at half ours.
// job thread safe: it reads its own fields and what the tick last said of the
// riders, under that one's lock.
@wrapMethod(LiftControllerPS)
public final const func GetLiftSpeed() -> Float {
  let speed = wrappedMethod();
  if TandemNative.IsStarted() && TandemLiftNative.Aboard(PersistentID.ExtractEntityID(this.GetID())) {
    return this.m_liftSetup.m_liftSpeed;
  }
  return speed;
}

// ---- its doors wait for a V beside it ----

// How often it waited already (a quarter of a second each).
@addField(GoToFloor)
public let tandemWaits: Int32;

@addField(QuestGoToFloor)
public let tandemWaits: Int32;

@addField(QuestForceGoToFloor)
public let tandemWaits: Int32;

// Whether the lift waits still: it stands, or a quest holds it since.
// `waits`: how often it waited. Its own copy alone asks: a ride another game
// told of (NeverWaits) left there already.
@addMethod(LiftDevice)
private func TandemWaits(waits: Int32, floor: Int32, quests: Bool) -> Bool {
  if waits >= TandemLifts.NeverWaits() || !TandemNative.IsStarted() || quests && !TandemNative.IsHost() {
    return false;
  }
  let movement = this.TandemMovement();
  if movement == 1 && waits > 0 {
    return true;
  }
  return movement == 0 && floor != this.GetDevicePS().GetActiveFloor() && TandemLiftNative.Waits(this.GetEntityID(), Cast<Float>(waits) * 0.25);
}

// job thread safe: it reads the lift's own state and what the tick last said
// of who is beside it, and has the engine send the same event to it again.
@wrapMethod(LiftDevice)
protected cb func OnGoToFloor(evt: ref<GoToFloor>) -> Bool {
  let floor = FromVariant<Int32>(evt.prop.first);
  if this.TandemWaits(evt.tandemWaits, floor, false) {
    evt.tandemWaits += 1;
    GameInstance.GetDelaySystem(this.GetGame()).DelayEvent(this, evt, 0.25);
    return false;
  }
  // Another floor was asked meanwhile: that one's ride.
  if evt.tandemWaits > 0 && floor != this.GetDevicePS().GetTargetFloor() {
    return false;
  }
  return wrappedMethod(evt);
}

// job thread safe: as OnGoToFloor
@wrapMethod(LiftDevice)
protected cb func OnQuestGoToFloor(evt: ref<QuestGoToFloor>) -> Bool {
  if this.TandemWaits(evt.tandemWaits, FromVariant<Int32>(evt.prop.first), true) {
    evt.tandemWaits += 1;
    GameInstance.GetDelaySystem(this.GetGame()).DelayEvent(this, evt, 0.25);
    return false;
  }
  return wrappedMethod(evt);
}

// job thread safe: as OnGoToFloor
@wrapMethod(LiftDevice)
protected cb func OnQuestForceGoToFloor(evt: ref<QuestForceGoToFloor>) -> Bool {
  if this.TandemWaits(evt.tandemWaits, FromVariant<Int32>(evt.prop.first), true) {
    evt.tandemWaits += 1;
    GameInstance.GetDelaySystem(this.GetGame()).DelayEvent(this, evt, 0.25);
    return false;
  }
  return wrappedMethod(evt);
}
