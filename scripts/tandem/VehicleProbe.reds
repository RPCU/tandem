// (experiment) Can a vehicle we do not simulate be moved where another game
// says it is? Spawns a car ahead of V and moves it every frame along a
// circle, logging how far it is from where it was told to be and the speed
// the game reads on it. The path: teleport (the teleportation facility),
// kinematic (the engine's kinematic state and move: TandemWheels.Hold, Move)
// or velocity (the move alone, on a simulated body); still: kept where it
// spawned by the kinematic path (V can sit in it: vehicle probe ride). The
// kinematic and still paths need tandem.ini vehicle_move = kinematic.
// tools/game.sh cmd vehicle probe [record] [teleport|kinematic|velocity|still] | vehicle probe ride | vehicle probe stop

public class TandemVehicleProbe {
  private let m_game: GameInstance;
  private let m_id: EntityID;
  private let m_center: Vector4;
  // Exact (TandemClock.WorldSeconds): the car's spot on its circle is read
  // from the time since; m_lastLog in seconds since it.
  private let m_start: Double;
  private let m_lastLog: Float;
  private let m_last: Vector4;
  private let m_haveLast: Bool;
  private let m_frames: Int32;
  private let m_maxError: Float;
  private let m_path: String;
  private let m_prev: Float;
  private let m_speedSum: Float;

  public static func Radius() -> Float {
    return 6.0;
  }

  public static func Speed() -> Float {
    return 5.0;
  }

  public func Start(game: GameInstance, record: String, path: String) -> Void {
    this.m_game = game;
    this.m_path = path;
    let player = GetPlayer(game);
    let forward = player.GetWorldForward();
    this.m_center = player.GetWorldPosition();
    this.m_center.X += forward.X * 10.0;
    this.m_center.Y += forward.Y * 10.0;
    let spec = new DynamicEntitySpec();
    spec.recordID = TDBID.Create(record);
    spec.position = this.Target(0.0);
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Probe");
    this.m_id = TandemEntities.Create(spec);
    this.m_start = TandemClock.WorldSeconds(this.m_game);
    this.m_lastLog = 0.0;
    TandemNative.Log(s"vehicle probe: \(record) spawning (\(EntityID.IsDefined(this.m_id))), path \(path)");
  }

  public func Stop() -> Void {
    if EntityID.IsDefined(this.m_id) {
      let vehicle = GameInstance.GetDynamicEntitySystem().GetEntity(this.m_id) as VehicleObject;
      if IsDefined(vehicle) {
        TandemWheels.Hold(vehicle, false);
      }
      TandemEntities.Delete(this.m_id);
    }
    TandemNative.Log("vehicle probe: stopped");
  }

  public func Body() -> ref<VehicleObject> {
    return GameInstance.GetDynamicEntitySystem().GetEntity(this.m_id) as VehicleObject;
  }

  private func Now() -> Float {
    return EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
  }

  private func Target(t: Float) -> Vector4 {
    let angle = Equals(this.m_path, "still") ? 0.0 : t * TandemVehicleProbe.Speed() / TandemVehicleProbe.Radius();
    let p = this.m_center;
    p.X += TandemVehicleProbe.Radius() * CosF(angle);
    p.Y += TandemVehicleProbe.Radius() * SinF(angle);
    p.W = 1.0;
    return p;
  }

  public func Tick() -> Void {
    let vehicle = GameInstance.GetDynamicEntitySystem().GetEntity(this.m_id) as VehicleObject;
    if !IsDefined(vehicle) {
      return;
    }
    let t = TandemClock.Between(this.m_start, TandemClock.WorldSeconds(this.m_game));
    let step = t - this.m_prev;
    if this.m_haveLast && step <= 0.0 {
      return;
    }
    this.m_prev = t;
    // Where the car was put last frame against where it is now: how much
    // its own physics moved it in between.
    if this.m_haveLast {
      let actual = vehicle.GetWorldPosition();
      let dx = actual.X - this.m_last.X;
      let dy = actual.Y - this.m_last.Y;
      let error = SqrtF(dx * dx + dy * dy);
      if error > this.m_maxError {
        this.m_maxError = error;
      }
      this.m_speedSum += Vector4.Length(vehicle.GetLinearVelocity());
    }
    let target = this.Target(t);
    let angle = Equals(this.m_path, "still") ? 0.0 : t * TandemVehicleProbe.Speed() / TandemVehicleProbe.Radius();
    // Facing along the circle: yaw in degrees, 0 = +Y.
    let heading = Rad2Deg(angle) + 180.0;
    let moved = false;
    if this.m_haveLast && !Equals(this.m_path, "teleport") {
      if !Equals(this.m_path, "velocity") {
        TandemWheels.Hold(vehicle, true);
      }
      moved = TandemWheels.Move(vehicle, target, EulerAngles.ToQuat(TandemYawAngles(heading)), ClampF(step, 0.005, 0.2), 0.0);
    }
    if !moved {
      TandemVehicles.Teleport(this.m_game, vehicle, target, TandemYawAngles(heading));
    }
    this.m_last = target;
    this.m_haveLast = true;
    this.m_frames += 1;
    if t - this.m_lastLog > 2.0 {
      this.m_lastLog = t;
      let at = vehicle.GetWorldPosition();
      let speed = this.m_speedSum / Cast<Float>(Max(this.m_frames, 1));
      TandemNative.Log(s"vehicle probe: \(this.m_frames) frames, path \(this.m_path) (moved by the engine \(moved), held \(TandemWheels.Held(vehicle))), drift between frames up to \(this.m_maxError) m, at (\(at.X), \(at.Y), \(at.Z)), speed \(Vector4.Length(vehicle.GetLinearVelocity())) m/s (mean \(speed), asked \(Equals(this.m_path, "still") ? 0.0 : TandemVehicleProbe.Speed()))");
      this.m_frames = 0;
      this.m_maxError = 0.0;
      this.m_speedSum = 0.0;
    }
  }
}

// (test) Cars spawned, teleported every tick from the tick they exist and
// deleted in the tick of their last teleport, round after round: our
// teleports wait for a body's physics and our deletions for a queued
// teleport (TandemVehicles.Teleport, TandemEntities.Delete), so the vehicle
// teleport guard has nothing of ours to skip (engine/puppets.md §13.198).
// tools/game.sh cmd vehicle churn [ROUNDS] | vehicle churn stop
public class TandemVehicleChurn {
  private let m_game: GameInstance;
  private let m_ids: array<EntityID>;
  private let m_round: Int32;
  private let m_rounds: Int32;
  private let m_ticks: Int32;
  private let m_teleports: Int32;
  private let m_deleted: Int32;
  // Teleports not asked: the body's physics not ready yet.
  private let m_waited: Int32;
  private let m_done: Bool;

  public static func Cars() -> Int32 {
    return 4;
  }

  // Ticks a round lasts once asked for: its cars teleported every tick they
  // exist, then deleted.
  public static func RoundTicks() -> Int32 {
    return 45;
  }

  public func Start(game: GameInstance, rounds: Int32) -> Void {
    this.m_game = game;
    this.m_rounds = Max(rounds, 1);
    TandemNative.Log(s"vehicle churn: \(this.m_rounds) rounds of \(TandemVehicleChurn.Cars()) cars");
    this.Spawn();
  }

  public func Done() -> Bool {
    return this.m_done;
  }

  private func Spawn() -> Void {
    let player = GetPlayer(this.m_game);
    let forward = player.GetWorldForward();
    let center = player.GetWorldPosition();
    let i = 0;
    while i < TandemVehicleChurn.Cars() {
      let ahead = 12.0 + 6.0 * Cast<Float>(i);
      let spec = new DynamicEntitySpec();
      spec.recordID = TDBID.Create("Vehicle.v_standard2_archer_hella_player");
      spec.position = Vector4(center.X + forward.X * ahead, center.Y + forward.Y * ahead, center.Z, 1.0);
      spec.alwaysSpawned = true;
      spec.persistState = false;
      spec.persistSpawn = false;
      spec.spawnInView = true;
      spec.active = true;
      ArrayPush(spec.tags, n"Tandem.Probe");
      ArrayPush(this.m_ids, TandemEntities.Create(spec));
      i += 1;
    }
    this.m_round += 1;
    this.m_ticks = 0;
  }

  // Every car that exists, a little aside from where it is.
  private func TeleportAll() -> Int32 {
    let teleported = 0;
    let side = this.m_ticks % 2 == 0 ? 0.3 : -0.3;
    for id in this.m_ids {
      let car = GameInstance.GetDynamicEntitySystem().GetEntity(id) as VehicleObject;
      if IsDefined(car) {
        let at = car.GetWorldPosition();
        at.X += side;
        at.W = 1.0;
        if TandemVehicles.Teleport(this.m_game, car, at, TandemYawAngles(car.GetWorldYaw())) {
          teleported += 1;
        } else {
          this.m_waited += 1;
        }
      }
    }
    this.m_teleports += teleported;
    return teleported;
  }

  public func Tick() -> Void {
    if this.m_done {
      return;
    }
    this.m_ticks += 1;
    let present = this.TeleportAll();
    if this.m_ticks < TandemVehicleChurn.RoundTicks() {
      return;
    }
    // Deleted in the tick of their last teleport: TandemEntities.Delete waits
    // for it.
    for id in this.m_ids {
      TandemEntities.Delete(id);
    }
    this.m_deleted += present;
    ArrayClear(this.m_ids);
    TandemNative.Log(s"vehicle churn: round \(this.m_round): \(present) of \(TandemVehicleChurn.Cars()) cars teleported this tick, deleted in it; \(this.m_teleports) teleports so far, \(this.m_waited) waited for physics");
    if this.m_round >= this.m_rounds {
      this.m_done = true;
      TandemNative.Log(s"vehicle churn: done, \(this.m_round) rounds, \(this.m_teleports) teleports, \(this.m_waited) waited for physics, \(this.m_deleted) cars deleted in the tick of a teleport");
      return;
    }
    this.Spawn();
  }

  public func Stop() -> Void {
    for id in this.m_ids {
      TandemEntities.Delete(id);
    }
    ArrayClear(this.m_ids);
    this.m_done = true;
    TandemNative.Log("vehicle churn: stopped");
  }
}
