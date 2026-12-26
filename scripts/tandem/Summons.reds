// A player's summoned car between players (docs/architecture/garage.md,
// row 1a). The game that summoned it owns it: its car drives in on its own
// (the garage's own autodrive), stops by its V and stands there, and every
// other game shows it as that player's car copy from the moment it comes,
// the copy its owner's Seat later seats the puppet in (one body: no copy
// spawned on top, none deleted).
//
// - Ours: the summoned car (VehicleSummonData.SummonedVehicleEntityID) is
//   said (OwnCar: its record, where it stands) when it is another car,
//   when it starts to move with our V on foot (kOwnCarMoving: our
//   VehicleState stream is it while it moves, the stream a car we drive
//   uses, so no new rate), and when it stops (where it stands now). Never
//   while our V sits in a car (then the stream is that car's), nor while a
//   car we bailed from rolls on (Wheels.reds says that one), nor while a
//   partner drives it (lent: the driver's game says where it is).
// - Theirs: each partner's car out gets its copy: the copy of that car we
//   have already (the one its owner drove and left, or this one), else one
//   spawned where its owner says, within kRange of our V. It is that
//   player's parked copy (TandemSystem.ParkCopy): their Seat takes it as
//   their car (Reseat), a partner may drive it by its owner's word, the
//   paint goes on it (Paint.reds). While its owner's stream is it, the copy
//   follows that stream (TandemVehicles.Follow, the kinematic move); when it
//   stops, it is put where its owner says it stands, then left to rest.
// - A car summoned again elsewhere is the same car (the game moves it): the
//   same copy follows, a jump over 8 m a teleport (MoveBody). Another car
//   of theirs (or none out): a copy of that one, and the old copy goes the
//   way the garage takes a summoned car it no longer needs (research
//   §13.166): once it is beyond GoneDistance of our V, out of our camera's
//   view, and nobody has sat in it for FreeSeconds; until then it stands
//   where it was, and a summon of that car again takes it back.
//
// Runs on the game thread (TandemSystem.OnTick). tools/game.sh cmd garage
// cars: what we say and what we show.

public class TandemSummoned {
  // When its copy was asked of the dynamic entity system (0: none waits):
  // the body is there only once the entity spawns, a few frames later.
  public let spawnedAt: Float;
  public let player: Uint32;
  public let record: TweakDBID;
  public let body: EntityID;
  // The OwnCar change last acted on (RemoteOwnCarChanges).
  public let changes: Int32;
  // Its owner's stream has reached this car (it moves where the stream says).
  public let following: Bool;
  // Put where its owner says it stands until then.
  public let placeUntil: Float;
  // Where its owner's stream was drawn when it last said (W 0: none).
  public let mark: Vector4;
  // A copy could not be spawned, or never came: said once.
  public let unseen: Bool;
  // How many asked for in a row never came (Awaits).
  public let tries: Int32;
}

// The copy of a partner's car its garage no longer has out (another car
// summoned, or none): it goes once out of our sight (TandemSummons.Sweep).
public class TandemSummonedOld {
  public let player: Uint32;
  public let record: TweakDBID;
  public let body: EntityID;
  // Since when nobody has sat in it (our clock).
  public let freeSince: Float;
  // The sweep's last word on why it stays (said when it changes).
  public let why: String;
}

public class TandemSummons {
  private let m_game: GameInstance;
  private let m_you: Uint32;
  private let m_now: Float;
  // Ours as last said.
  private let m_said: Bool;
  private let m_saidCar: EntityID;
  private let m_saidRecord: TweakDBID;
  private let m_saidMoving: Bool;
  private let m_saidAt: Vector4;
  private let m_lastCheck: Float;
  // Exact (TandemClock.RealSeconds): a float clock past 262 144 s moves by
  // 1/32 s, and a 30 a second cadence read from it halves.
  private let m_lastSent: Double;
  private let m_stillSince: Float;
  private let m_lastState: Uint32;
  // Its summon ended while it still rolled: said arrived once it stands.
  private let m_arrival: Bool;
  // Theirs.
  private let m_cars: array<ref<TandemSummoned>>;
  private let m_spawned: Int32;
  private let m_adopted: Int32;
  private let m_honked: Int32;
  // Theirs no longer out, until they go.
  private let m_old: array<ref<TandemSummonedOld>>;
  private let m_removed: Int32;
  private let m_swept: Float;
  // The record of the last copy retired (test query summons oldcopies).
  private let m_lastOld: TweakDBID;

  // An old copy goes beyond this distance of our V, out of view (the
  // garage's own sweep has a distance of its own, not read yet: §13.166).
  public static func GoneDistance() -> Float {
    return 60.0;
  }

  // ... and once nobody has sat in it for this long: a car copy freed 0.3 s
  // after an unmount froze the game (research §13.6, §13.101).
  public static func FreeSeconds() -> Float {
    return 5.0;
  }

  // A copy is spawned for a partner's car this near our V (as traffic,
  // traffic.md "Budget": shared within 120 m, dropped beyond 150 m).
  public static func Range() -> Float {
    return 150.0;
  }

  // (test reset) the counters the scenarios read start at 0: an earlier
  // scenario's arrivals counted in the next (garage-summon read 5).
  public func ClearTest() -> Void {
    this.m_spawned = 0;
    this.m_adopted = 0;
    this.m_honked = 0;
    // The old copies an earlier scenario left: out of the world and off the
    // list, and the removed count from zero (garage-summon-other read 3
    // removed for its 1: two earlier runs' copies went with it).
    // Never one anyone sits in or holds (TandemSystem.RemoveOldCopy: a car
    // deleted with someone seated froze the game, research §13.101): it
    // stays parked, nobody's.
    let system = TandemSystem.Of(this.m_game);
    for old in this.m_old {
      if EntityID.IsDefined(old.body) && IsDefined(system) && !system.RemoveOldCopy(old.body) {
        TandemNative.Log(s"summons: player \(old.player)'s old \(TandemNames.Of(old.record)) kept at the test reset: \(system.OldCopyHeld(old.body))");
      }
    }
    ArrayClear(this.m_old);
    this.m_removed = 0;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_saidAt = Vector4(0.0, 0.0, 0.0, 0.0);
    this.m_lastOld = TDBID.None();
  }

  // The car our garage summoned, when our game has it (null: none, or
  // streamed out).
  public static func OurCar(game: GameInstance) -> ref<VehicleObject> {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().VehicleSummonData);
    if !IsDefined(board) {
      return null;
    }
    let id = board.GetEntityID(GetAllBlackboardDefs().VehicleSummonData.SummonedVehicleEntityID);
    if !EntityID.IsDefined(id) {
      return null;
    }
    return GameInstance.FindEntityByID(game, id) as VehicleObject;
  }

  public func Tick(now: Float, you: Uint32, system: ref<TandemSystem>) -> Void {
    this.m_now = now;
    if you != this.m_you {
      // A new session, or its end: nothing said, nothing shown (the copies
      // stay parked, nobody's: TandemSystem.ForgetCarOwners).
      this.m_you = you;
      this.m_said = false;
      this.m_saidMoving = false;
      this.m_arrival = false;
      this.m_saidRecord = TDBID.None();
      this.m_saidCar = EntityID.FromHash(0ul);
      ArrayClear(this.m_cars);
      ArrayClear(this.m_old);
    }
    if you == 0u || !IsDefined(system) {
      return;
    }
    this.SayOurs(system);
    this.ShowTheirs(system);
    if this.m_now - this.m_swept >= 0.5 {
      this.m_swept = this.m_now;
      this.Sweep(system);
    }
  }

  // ---- ours ----

  private func Say(car: ref<VehicleObject>, moving: Bool) -> Void {
    this.SayAs(car, moving, false);
  }

  // arrived: the game's summon ended by it (Arrived, AlreadySummoned): it
  // honked and flashed here, the copies do the same (research §13.165).
  private func SayAs(car: ref<VehicleObject>, moving: Bool, arrived: Bool) -> Void {
    let none = TDBID.None();
    let record = IsDefined(car) ? car.GetRecordID() : none;
    let at = IsDefined(car) ? car.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 0.0);
    let facing = IsDefined(car) ? car.GetWorldOrientation() : Quaternion(0.0, 0.0, 0.0, 1.0);
    TandemNative.SendOwnCar(record, (moving ? 1 : 0) + (arrived ? 2 : 0), at, facing, TandemMods.VehicleHint(record));
    this.m_said = true;
    this.m_saidCar = IsDefined(car) ? car.GetEntityID() : EntityID.FromHash(0ul);
    this.m_saidRecord = record;
    this.m_saidMoving = moving;
    this.m_saidAt = at;
    let player = GetPlayer(this.m_game);
    let from = IsDefined(player) ? player.GetWorldPosition() : at;
    if IsDefined(car) {
      TandemNative.Log(s"summons: our \(TandemNames.Of(record)) is out, \(moving ? "driving in" : "parked")\(arrived ? ", arrived" : "") \(Vector4.Distance(at, from)) m from our V");
    } else {
      TandemNative.Log("summons: no car of ours out");
    }
  }

  private func SayOurs(system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().VehicleSummonData);
    let id = IsDefined(board) ? board.GetEntityID(GetAllBlackboardDefs().VehicleSummonData.SummonedVehicleEntityID) : EntityID.FromHash(0ul);
    // The game's own summon state (vehicleSummonState: 1 EnRoute, 2
    // AlreadySummoned, 4 Arrived; research §13.165).
    let state = IsDefined(board) ? board.GetUint(GetAllBlackboardDefs().VehicleSummonData.SummonState) : 0u;
    let enRoute = state == 1u;
    let ended = (state == 2u || state == 4u) && state != this.m_lastState;
    if ended {
      TandemNative.Log(s"summons: our summon ended (state \(state), \(this.m_lastState) before)");
    }
    this.m_lastState = state;
    if !EntityID.IsDefined(id) {
      if !this.m_said || TDBID.IsValid(this.m_saidRecord) {
        this.Say(null, false);
      }
      return;
    }
    let car = GameInstance.FindEntityByID(this.m_game, id) as VehicleObject;
    if !IsDefined(car) {
      // Streamed out of our world (our V walked away): the last word stands.
      return;
    }
    let mounted: wref<VehicleObject>;
    let seated = VehicleComponent.GetVehicle(this.m_game, player, mounted) && IsDefined(mounted);
    let wheels = system.Wheels();
    // Its stream is another's now: our seat's car, a car of ours rolling
    // on, a partner at its wheel (lent).
    let busy = seated || (IsDefined(wheels) && wheels.Rolls()) || system.PartnerAtWheel(id);
    let velocity = car.GetLinearVelocity();
    let speed = Vector4.Length(velocity);
    let at = car.GetWorldPosition();
    if id != this.m_saidCar || car.GetRecordID() != this.m_saidRecord {
      // A car newly summoned is our car (a partner boarding ours sits in
      // it), once: noted on every tick, it took the place of a car our V
      // drove since (SampleLocal), and a partner boarding that one was
      // seated in the summoned one.
      system.NoteOwnCar(id);
      this.Say(car, !busy && (enRoute || speed > TandemSummonRules.MoveSpeed()));
      this.m_stillSince = this.m_now;
      this.m_arrival = false;
      return;
    }
    if busy {
      if this.m_saidMoving {
        // (our V got in while it drove in: its Seat and stream take over)
        this.Say(car, false);
      }
      this.m_stillSince = this.m_now;
      this.m_arrival = false;
      return;
    }
    if speed > TandemSummonRules.RestSpeed() {
      this.m_stillSince = this.m_now;
    }
    let still = this.m_now - this.m_stillSince;
    let due = this.m_now - this.m_lastCheck >= 0.5;
    if due && !this.m_saidMoving {
      this.m_lastCheck = this.m_now;
    }
    // The rule: driving in, parked, stuck, arrived (an arrival while it
    // still rolls waits until it stands: tandem/summons.hpp).
    let arrival = ended || this.m_arrival;
    let step = TandemSummonRules.OursStep(this.m_saidMoving, enRoute, arrival, speed, still, due, Vector4.Distance(at, this.m_saidAt));
    this.m_arrival = TandemSummonRules.ArrivalPending(arrival, step);
    this.Act(car, step, still, velocity);
  }

  // What the rule said of our car this tick (TandemSummonRules.OursStep).
  public func Act(car: ref<VehicleObject>, step: Int32, still: Float, velocity: Vector4) -> Void {
    let at = car.GetWorldPosition();
    let rest = Vector4(0.0, 0.0, 0.0, 0.0);
    let exact = TandemClock.RealSeconds(this.m_game);
    switch step {
      case 1:
        // Moving on its own: its transform for the copies, as a driven car's.
        if TandemClock.Between(this.m_lastSent, exact) >= 0.0333 {
          this.m_lastSent = exact;
          TandemNative.SendVehicle(at, car.GetWorldOrientation(), TandemClock.RealVelocity(this.m_game, velocity));
        }
        break;
      case 2:
        this.Say(car, true);
        break;
      case 3:
      case 4:
      case 5:
        // Where it stopped (parked; stuck on its way; arrived: honked and
        // flashed on every copy), its last transform first if it drove in.
        if this.m_saidMoving {
          TandemNative.SendVehicle(at, car.GetWorldOrientation(), rest);
        }
        if step == 4 {
          TandemNative.Log(s"summons: our \(TandemNames.Of(car.GetRecordID())) stopped on its way (\(FloatToStringPrec(still, 1)) s still, the summon still en route): parked where it stands");
        }
        this.SayAs(car, false, step == 5);
        break;
      default:
        break;
    }
  }

  // ---- theirs ----

  private func Find(player: Uint32) -> ref<TandemSummoned> {
    for car in this.m_cars {
      if car.player == player {
        return car;
      }
    }
    return null;
  }

  private func Forget(player: Uint32) -> Void {
    let kept: array<ref<TandemSummoned>>;
    for car in this.m_cars {
      if car.player != player {
        ArrayPush(kept, car);
      }
    }
    this.m_cars = kept;
  }

  // Its garage no longer has that car out: its copy goes once out of sight.
  private func Retire(entry: ref<TandemSummoned>) -> Void {
    if !EntityID.IsDefined(entry.body) {
      return;
    }
    let old = new TandemSummonedOld();
    old.player = entry.player;
    old.record = entry.record;
    old.body = entry.body;
    old.freeSince = this.m_now;
    ArrayPush(this.m_old, old);
    this.m_lastOld = entry.record;
  }

  // The old copy of that player's car of that record, out of the old ones
  // (none: no such copy here).
  private func TakeOld(player: Uint32, record: TweakDBID) -> EntityID {
    let none = EntityID.FromHash(0ul);
    let i = 0;
    while i < ArraySize(this.m_old) {
      let old = this.m_old[i];
      if old.player == player && old.record == record {
        ArrayErase(this.m_old, i);
        if IsDefined(TandemTraffic.Body(this.m_game, old.body)) {
          return old.body;
        }
      } else {
        i += 1;
      }
    }
    return none;
  }

  // The old copies go as the garage takes a summoned car it no longer needs
  // (its sweep, research §13.166): far from our V (GoneDistance), outside
  // our camera's view, nobody in it; a copy nobody has sat in for
  // FreeSeconds, the car of no one here (TandemSystem.RemoveOldCopy).
  private func Sweep(system: ref<TandemSystem>) -> Void {
    if ArraySize(this.m_old) == 0 {
      return;
    }
    let game = this.m_game;
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let here = player.GetWorldPosition();
    let camera = GameInstance.GetCameraSystem(game);
    let kept: array<ref<TandemSummonedOld>>;
    for old in this.m_old {
      let body = TandemTraffic.Body(game, old.body);
      if IsDefined(body) {
        let taken = system.SeatedInBy(old.body) || VehicleComponent.IsVehicleOccupied(game, body);
        if taken {
          old.freeSince = this.m_now;
        }
        let far = Vector4.Distance(body.GetWorldPosition(), here);
        let seen = TandemSummons.InView(this.m_game, body);
        let why = TandemSummons.Why(taken, this.m_now - old.freeSince, far, seen, system.OldCopyHeld(old.body));
        if seen {
          why += TandemSummons.ViewWords(this.m_game, body);
        }
        if Equals(why, "") && system.RemoveOldCopy(old.body) {
          this.m_removed += 1;
          TandemNative.Log(s"summons: player \(old.player)'s old \(TandemNames.Of(old.record)) removed out of sight, \(far) m from our V");
        } else {
          if NotEquals(why, old.why) {
            old.why = why;
            TandemNative.LogDebug(s"summons: player \(old.player)'s old \(TandemNames.Of(old.record)) stays: \(why)");
          }
          ArrayPush(kept, old);
        }
      }
    }
    this.m_old = kept;
  }

  // In our camera's view: the engine's frustum test (its own arguments for
  // a vehicle, final.reds (2.50):64502: 2.0, 0.75) and the copy within the
  // view's cone (the active camera's forward, its field of view taken as
  // vertical at 16:9, as PartyHud projects). The frustum test alone read
  // a copy behind our V in view, the view turned to a wall
  // (garage-summon-other, 2026-11-28).
  public static func InView(game: GameInstance, body: ref<GameObject>) -> Bool {
    if !IsDefined(body) {
      return false;
    }
    let cameras = GameInstance.GetCameraSystem(game);
    return cameras.IsInCameraFrustum(body, 2.0, 0.75) && TandemSummons.OffView(game, body) <= TandemSummons.HalfView(game);
  }

  // Degrees between the active camera's forward and the way to the body.
  private static func OffView(game: GameInstance, body: ref<GameObject>) -> Float {
    let cameras = GameInstance.GetCameraSystem(game);
    let player = GetPlayer(game);
    let eyes = IsDefined(player) ? player.GetWorldPosition() : body.GetWorldPosition();
    eyes.Z += 1.7;
    let frame = Transform.Create(eyes);
    if cameras.GetActiveCameraWorldTransform(frame) {
      eyes = Transform.GetPosition(frame);
    }
    let way = Vector4.Normalize(body.GetWorldPosition() - eyes);
    let forward = Vector4.Normalize(cameras.GetActiveCameraForward());
    let dot = ClampF(Vector4.Dot(way, forward), -1.0, 1.0);
    return Rad2Deg(AcosF(dot));
  }

  // Half the view's width in degrees, from its field of view.
  private static func HalfView(game: GameInstance) -> Float {
    let half = Deg2Rad(GameInstance.GetCameraSystem(game).GetActiveCameraFOV()) * 0.5;
    return Rad2Deg(AtanF(TanF(half) * 16.0 / 9.0, 1.0));
  }

  // The view test's numbers, for the log and oldwhy.
  private static func ViewWords(game: GameInstance, body: ref<GameObject>) -> String {
    let cameras = GameInstance.GetCameraSystem(game);
    return s"(frustum \(cameras.IsInCameraFrustum(body, 2.0, 0.75)), \(FloatToStringPrec(TandemSummons.OffView(game, body), 0))° off the view's middle, half width \(FloatToStringPrec(TandemSummons.HalfView(game), 0))°); ";
  }

  // What keeps an old copy, in words (empty: nothing, it goes).
  private static func Why(taken: Bool, free: Float, far: Float, seen: Bool, held: String) -> String {
    let why = "";
    if taken {
      why += "someone in it; ";
    } else if free < TandemSummons.FreeSeconds() {
      why += s"free for \(FloatToStringPrec(free, 1)) s only; ";
    }
    if far <= TandemSummons.GoneDistance() {
      why += s"\(FloatToStringPrec(far, 1)) m from our V, not beyond \(FloatToStringPrec(TandemSummons.GoneDistance(), 0)); ";
    }
    if seen {
      why += "in our camera's view; ";
    }
    if NotEquals(held, "") {
      why += s"\(held); ";
    }
    return why;
  }

  private func FirstOld() -> ref<TandemSummonedOld> {
    for old in this.m_old {
      return old;
    }
    return null;
  }

  // Car copies of that record in our world.
  private func CopiesOf(record: TweakDBID) -> Int32 {
    let n = 0;
    let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Vehicle");
    for id in ids {
      let copy = TandemTraffic.Body(this.m_game, id);
      if IsDefined(copy) && copy.GetRecordID() == record {
        n += 1;
      }
    }
    return n;
  }

  // (garage cars face old|away) our V turned where it stands, toward the
  // first old copy or away from it.
  private func Face(toward: Bool) -> Void {
    let game = this.m_game;
    let player = GetPlayer(game);
    let first = this.FirstOld();
    let body = IsDefined(first) ? TandemTraffic.Body(game, first.body) : null;
    if !IsDefined(player) || !IsDefined(body) {
      TandemNative.Log("garage cars: no old copy to face");
      return;
    }
    let at = player.GetWorldPosition();
    let there = body.GetWorldPosition();
    let direction = Vector4.Normalize2D(there - at);
    if !toward {
      direction = Vector4(-direction.X, -direction.Y, 0.0, 0.0);
    }
    // Half a metre along the new heading: a teleport onto the very spot
    // turned nothing (still "in our camera's view" facing away, 2026-11-28).
    let to = Vector4(at.X + direction.X * 0.5, at.Y + direction.Y * 0.5, at.Z, 1.0);
    TandemTravel.ExpectMove(game, to);
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, Vector4.ToRotation(direction));
    // And the view itself, the targeting system's way (as the pilot's look).
    let request: AimRequest;
    request.duration = 1.0;
    request.adjustPitch = true;
    request.adjustYaw = true;
    request.endOnAimingStopped = false;
    request.endOnCameraInputApplied = false;
    request.precision = 0.01;
    request.easeIn = false;
    request.easeOut = false;
    request.checkRange = false;
    request.processAsInput = true;
    request.bodyPartsTracking = false;
    request.endOnTargetReached = false;
    request.endOnTimeExceeded = true;
    request.maxDuration = 1.2;
    request.cameraInputMagToBreak = 0.0;
    request.cameraMouseInputMagToBreak = 0.0;
    request.bptMaxDot = 0.0;
    request.bptMaxSwitches = 0.0;
    request.bptMinInputMag = 0.0;
    request.bptMinResetInputMag = 0.0;
    request.lookAtTarget = Vector4(to.X + direction.X * 20.0, to.Y + direction.Y * 20.0, to.Z + 1.6, 1.0);
    let targeting = GameInstance.GetTargetingSystem(game);
    targeting.BreakAimSnap(player);
    targeting.LookAt(player, request);
    TandemNative.Log(s"garage cars: our V faces \(toward ? "toward" : "away from") the old copy");
  }

  // The copy of a partner's summoned car here (none: no copy).
  public func CopyOf(player: Uint32) -> EntityID {
    let car = this.Find(player);
    return IsDefined(car) ? car.body : EntityID.FromHash(0ul);
  }

  public func RecordOf(player: Uint32) -> TweakDBID {
    let car = this.Find(player);
    return IsDefined(car) ? car.record : TDBID.None();
  }

  private func ShowTheirs(system: ref<TandemSystem>) -> Void {
    let game = this.m_game;
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let here = player.GetWorldPosition();
    let players = system.PuppetPlayers();
    // Gone from the session: no one's car now (its copy stays parked).
    let kept: array<ref<TandemSummoned>>;
    for car in this.m_cars {
      if ArrayContains(players, car.player) {
        ArrayPush(kept, car);
      }
    }
    this.m_cars = kept;
    for other in players {
      let record = TandemNative.RemoteOwnCarVehicle(other);
      let entry = this.Find(other);
      if !TDBID.IsValid(record) {
        if IsDefined(entry) {
          TandemNative.Log(s"summons: player \(other) has no car out: its copy goes once out of sight");
          this.Retire(entry);
          this.Forget(other);
        }
      } else {
        if IsDefined(entry) && entry.record != record {
          TandemNative.Log(s"summons: player \(other) summoned another car (\(TandemNames.Of(record))): the old copy goes once out of sight");
          this.Retire(entry);
          this.Forget(other);
          entry = null;
        }
        if !IsDefined(entry) {
          entry = new TandemSummoned();
          entry.player = other;
          entry.record = record;
          entry.body = EntityID.FromHash(0ul);
          entry.changes = -1;
          entry.mark = Vector4(0.0, 0.0, 0.0, 0.0);
          ArrayPush(this.m_cars, entry);
        }
        this.Show(entry, system, here);
      }
    }
  }

  private func Show(entry: ref<TandemSummoned>, system: ref<TandemSystem>, here: Vector4) -> Void {
    let game = this.m_game;
    let other = entry.player;
    let changes = TandemNative.RemoteOwnCarChanges(other);
    let moving = (TandemNative.RemoteOwnCarFlags(other) % 2) == 1;
    let said = TandemNative.RemoteOwnCarPosition(other);
    said.W = 1.0;
    let facing = TandemNative.RemoteOwnCarOrientation(other);
    let stream = TandemNative.RemoteVehiclePosition(other);
    if changes != entry.changes {
      entry.changes = changes;
      entry.following = false;
      // Where the stream was drawn when its owner said: a stream that is
      // still another car's (its last car, at rest) does not move from there.
      entry.mark = stream;
      let copy = TandemTraffic.Body(game, entry.body);
      if !moving && IsDefined(copy) {
        entry.placeUntil = this.m_now + 1.0;
        TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)) parked here, \(Vector4.Distance(said, here)) m from our V");
        // Its summon ended on its owner's game: the game's own arrival on
        // our copy (VehicleComponent.HonkAndFlash, a bike on its stand).
        if (TandemNative.RemoteOwnCarFlags(other) / 2) % 2 == 1 {
          TandemSummons.Arrive(game, copy);
          this.m_honked += 1;
          TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)) arrived: honked and flashed here");
        }
      }
      if moving && IsDefined(copy) && IsDefined(copy as BikeObject) {
        let unpark = new VehicleParkedEvent();
        unpark.park = false;
        copy.QueueEvent(unpark);
      }
    }
    // Its owner's stream is this car once it moves, or is drawn where the
    // car started.
    if moving && !entry.following && stream.W > 0.0
      && (Vector4.Distance(stream, said) < 25.0 || entry.mark.W == 0.0 || Vector4.Distance(stream, entry.mark) > 0.5) {
      entry.following = true;
      TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)) follows its owner's stream, driving in");
    }
    let at = said;
    if moving && entry.following {
      at = stream;
      at.W = 1.0;
    }
    let body = TandemTraffic.Body(game, entry.body);
    if this.Awaits(entry, IsDefined(body), system) {
      return;
    }
    if !IsDefined(body) {
      entry.body = EntityID.FromHash(0ul);
      entry.spawnedAt = 0.0;
      // That car summoned again before its old copy went: that copy (one
      // body per garage car, as the garage's own, §13.165).
      let back = this.TakeOld(other, entry.record);
      if EntityID.IsDefined(back) {
        entry.body = back;
        this.m_adopted += 1;
        TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)): its old copy is out again");
        return;
      }
      // The copy of that car we have: the one its owner drove (and left),
      // or drives now.
      let last = TandemTraffic.Body(game, system.LastCarOf(other));
      if IsDefined(last) && last.GetRecordID() == entry.record {
        entry.body = last.GetEntityID();
        this.m_adopted += 1;
        TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)): its copy is the one we have, \(Vector4.Distance(last.GetWorldPosition(), here)) m from our V");
        return;
      }
      if Vector4.Distance(at, here) > TandemSummons.Range() {
        return;
      }
      let id = TandemVehicles.SpawnCopy(entry.record, at, facing);
      if !EntityID.IsDefined(id) {
        if !entry.unseen {
          entry.unseen = true;
          TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)): no copy could be spawned");
          TandemDegraded.Fallback("summoned car unseen", s"player \(other)'s summoned \(TandemNames.Of(entry.record)): no copy could be spawned");
        }
        return;
      }
      entry.body = id;
      entry.spawnedAt = this.m_now;
      system.ParkCopy(id, other);
      this.m_spawned += 1;
      entry.placeUntil = this.m_now + 1.0;
      TandemNative.Log(s"summons: player \(other)'s \(TandemNames.Of(entry.record)): copy spawned, \(moving ? "driving in" : "parked"), \(Vector4.Distance(at, here)) m from our V");
      return;
    }
    // Its owner drives it, a partner (or our V) sits at its wheel, it rolls
    // on with nobody at the wheel: moved by that (Seat, lent, rollers).
    let wheels = system.Wheels();
    let me = GetPlayer(game);
    if system.CarOf(other) == entry.body || system.PartnerAtWheel(entry.body)
      || (IsDefined(me) && VehicleComponent.IsMountedToProvidedVehicle(game, me.GetEntityID(), body))
      || (IsDefined(wheels) && wheels.RollsByWord(entry.body)) {
      entry.placeUntil = 0.0;
      return;
    }
    if moving {
      if entry.following {
        TandemVehicles.Follow(game, body, other);
      } else {
        system.Moves().MoveBody(system.Moves().MoverOf(entry.body), body, said, facing);
      }
      return;
    }
    if this.m_now < entry.placeUntil {
      system.Moves().MoveBody(system.Moves().MoverOf(entry.body), body, said, facing);
    }
  }

  // Its copy is on its way: asked again each tick until it came, one car's
  // copies were spawned thirty times a second (garage-summon, 2026-11-28).
  // One that never comes (an asset our game lacks) is taken back and asked for
  // later each time (traffic::RespawnWait), as a street car's body is: one more
  // every 5 s was, for as long as the car stood there.
  private func Awaits(entry: ref<TandemSummoned>, here: Bool, system: ref<TandemSystem>) -> Bool {
    if here {
      entry.spawnedAt = 0.0;
      entry.tries = 0;
      return false;
    }
    if !EntityID.IsDefined(entry.body) || entry.spawnedAt <= 0.0 || this.m_now < entry.spawnedAt {
      return false;
    }
    if this.m_now - entry.spawnedAt < MaxF(5.0, TandemTrafficRules.RespawnWait(entry.tries)) {
      return true;
    }
    entry.tries += 1;
    system.ForgetParked(entry.body);
    TandemEntities.Delete(entry.body);
    if !entry.unseen {
      entry.unseen = true;
      TandemDegraded.Fallback("summoned car unseen", s"player \(entry.player)'s summoned \(TandemNames.Of(entry.record)): its copy did not come");
    }
    return false;
  }

  // A summoned car's arrival, the game's way (VehicleComponent.HonkAndFlash
  // and SendParkEvent, final.reds (2.50):64354, 64997): its default lights
  // toggled and back 0.33 s later, a 2 s horn, a bike put on its stand.
  public static func Arrive(game: GameInstance, car: ref<VehicleObject>) -> Void {
    let controller = car.GetVehicleComponent().GetVehicleController();
    let toggle = IsDefined(controller) ? !controller.AreDefaultLightsToggled() : true;
    let lights = new VehicleLightQuestToggleEvent();
    lights.toggle = toggle;
    lights.lightType = vehicleELightType.Default;
    car.QueueEvent(lights);
    let back = new VehicleLightQuestToggleEvent();
    back.toggle = !toggle;
    back.lightType = vehicleELightType.Default;
    GameInstance.GetDelaySystem(game).DelayEvent(car, back, 0.33);
    let horn = new VehicleQuestHornEvent();
    horn.honkTime = 2.0;
    car.QueueEvent(horn);
    if IsDefined(car as BikeObject) {
      let park = new VehicleParkedEvent();
      park.park = true;
      car.QueueEvent(park);
    }
  }

  // tools/game.sh cmd garage cars [face old|away]
  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    if StrBeginsWith(command, "garage cars face") {
      this.Face(Equals(command, "garage cars face old"));
      return;
    }
    let game = this.m_game;
    let player = GetPlayer(game);
    let here = IsDefined(player) ? player.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 0.0);
    let ours = TandemSummons.OurCar(game);
    let line = s"garage cars: ours \(IsDefined(ours) ? TandemNames.Of(ours.GetRecordID()) : "none")";
    if IsDefined(ours) {
      line += s" \(Vector4.Distance(ours.GetWorldPosition(), here)) m from our V, said \(this.m_saidMoving ? "driving in" : "parked")";
    }
    line += s"; copies spawned \(this.m_spawned), adopted \(this.m_adopted), arrivals \(this.m_honked), old \(ArraySize(this.m_old)), removed \(this.m_removed)";
    for car in this.m_cars {
      let body = TandemTraffic.Body(game, car.body);
      let place = IsDefined(body) ? s"\(Vector4.Distance(body.GetWorldPosition(), here)) m" : "no copy";
      line += s"; player \(car.player)'s \(TandemNames.Of(car.record)) \(place)\(car.following ? ", following" : "")";
    }
    TandemNative.Log(line);
  }

  // (test query summons WHAT) the game's own state of the first partner's
  // summoned car here: copies (car copies of its record in our world),
  // at (its copy's place, "x y z"), off (metres from where its owner says
  // it stands), lag (metres from where its owner's stream is drawn),
  // seated (its owner's puppet sits in that copy: yes or no), arrivals
  // (arrivals honked and flashed here so far); ours (our
  // own summoned car's place, "x y z"); old (old copies still here), removed
  // (old copies removed so far), oldcopies (car copies of the first old
  // copy's record in our world), oldseen (that copy in our camera's view:
  // yes or no). "none": no such car.
  public func Query(system: ref<TandemSystem>, what: String) -> String {
    let game = this.m_game;
    if Equals(what, "old") {
      return IntToString(ArraySize(this.m_old));
    }
    if Equals(what, "removed") {
      return IntToString(this.m_removed);
    }
    if Equals(what, "oldwhy") {
      let first = this.FirstOld();
      return IsDefined(first) ? (Equals(first.why, "") ? "nothing" : first.why) : "none";
    }
    if Equals(what, "oldcopies") || Equals(what, "oldseen") {
      if ArraySize(this.m_old) == 0 && this.m_removed == 0 {
        return "none";
      }
      let first = this.FirstOld();
      if Equals(what, "oldseen") {
        let seen = IsDefined(first) ? TandemTraffic.Body(game, first.body) : null;
        if !IsDefined(seen) {
          return "none";
        }
        return TandemSummons.InView(game, seen) ? "yes" : "no";
      }
      let record = this.m_lastOld;
      if IsDefined(first) {
        record = first.record;
      }
      return IntToString(this.CopiesOf(record));
    }
    if Equals(what, "ours") {
      let ours = TandemSummons.OurCar(game);
      if !IsDefined(ours) {
        return "none";
      }
      let place = ours.GetWorldPosition();
      return s"\(FloatToStringPrec(place.X, 2)) \(FloatToStringPrec(place.Y, 2)) \(FloatToStringPrec(place.Z, 2))";
    }
    if ArraySize(this.m_cars) == 0 {
      return "none";
    }
    let car = this.m_cars[0];
    if Equals(what, "arrivals") {
      return IntToString(this.m_honked);
    }
    if Equals(what, "copies") {
      return IntToString(this.CopiesOf(car.record));
    }
    let body = TandemTraffic.Body(game, car.body);
    if !IsDefined(body) {
      return "none";
    }
    let at = body.GetWorldPosition();
    if Equals(what, "at") {
      return s"\(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2))";
    }
    if Equals(what, "off") {
      let said = TandemNative.RemoteOwnCarPosition(car.player);
      said.W = at.W;
      return FloatToStringPrec(Vector4.Distance(at, said), 2);
    }
    if Equals(what, "lag") {
      let drawn = TandemNative.RemoteVehiclePosition(car.player);
      if drawn.W == 0.0 {
        return "none";
      }
      drawn.W = at.W;
      return FloatToStringPrec(Vector4.Distance(at, drawn), 2);
    }
    if Equals(what, "seated") {
      let puppet = system.PuppetOf(car.player);
      if !IsDefined(puppet) {
        return "none";
      }
      let mount = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(puppet.GetEntityID());
      let parent = mount.parentId;
      return parent == car.body ? "yes" : "no";
    }
    return "unknown";
  }
}
