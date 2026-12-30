// (test) What the engine's AIVehicleJoinTrafficCommand does to a standing car:
// "street join on|off X Y Z YAW" puts a car there, with the command's
// useKinematic on or off, sends it into the traffic as a car handed over
// goes (TandemDriveOn), and says its longest step in one frame and how far it
// went in 8 s (scenario lane-join; traffic.md, "A standing one waits").
public class TandemJoinProbe extends DelayCallback {
  private let m_game: GameInstance;
  private let m_kinematic: Bool;
  private let m_body: EntityID;
  private let m_askedAt: Float;
  // When it was sent into the traffic (0.0: not yet), from where.
  private let m_sentAt: Float;
  private let m_from: Vector4;
  private let m_last: Vector4;
  private let m_lastExact: Double;
  // The longest step of a frame past what its speed gives, and when.
  private let m_hop: Float;
  private let m_hopAt: Float;
  private let m_movedAt: Float;
  private let m_way: Float;

  public static func Command(game: GameInstance, command: String) -> Void {
    let words = StrSplit(command, " ");
    if ArraySize(words) < 7 {
      TandemNative.Log("street join: on|off X Y Z YAW");
      return;
    }
    let probe = new TandemJoinProbe();
    probe.m_game = game;
    probe.m_kinematic = Equals(words[2], "on");
    let turn: EulerAngles; // assigned on every path
    turn.Roll = 0.0;
    turn.Pitch = 0.0;
    turn.Yaw = StringToFloat(words[6]);
    let at = Vector4(StringToFloat(words[3]), StringToFloat(words[4]), StringToFloat(words[5]), 1.0);
    probe.m_body = TandemVehicles.SpawnCopy(t"Vehicle.v_standard2_archer_hella", at, EulerAngles.ToQuat(turn));
    probe.m_askedAt = TandemJoinProbe.Now(game);
    probe.Again();
  }

  private static func Now(game: GameInstance) -> Float {
    return TandemClock.World(game);
  }

  private func Again() -> Void {
    GameInstance.GetDelaySystem(this.m_game).DelayCallback(this, 0.0, false);
  }

  // script logic: a test's own measure, no rule of the co-op.
  public func Call() -> Void {
    let now = TandemJoinProbe.Now(this.m_game);
    let car = GameInstance.FindEntityByID(this.m_game, this.m_body) as VehicleObject;
    if !IsDefined(car) || !car.IsAttached() || !TandemWheels.PhysicsReady(car) {
      if this.m_sentAt > 0.0 || now - this.m_askedAt > 10.0 {
        TandemNative.Log(s"street join probe: the car is gone or never came (\(this.m_sentAt > 0.0 ? "after" : "before") the command)");
        return;
      }
      this.Again();
      return;
    }
    let at = car.GetWorldPosition();
    if this.m_sentAt == 0.0 {
      // Settled on its wheels first.
      if now - this.m_askedAt > 3.0 {
        this.m_sentAt = now;
        this.m_from = at;
        this.m_last = at;
        this.m_lastExact = TandemClock.WorldSeconds(this.m_game);
        car.PhysicsWakeUp();
        let ai = car.GetAIComponent();
        if IsDefined(ai) {
          let command = new AIVehicleJoinTrafficCommand();
          command.needDriver = false;
          command.useKinematic = this.m_kinematic;
          ai.SendCommand(command);
        }
        TandemNative.Log(s"street join probe: useKinematic \(this.m_kinematic), sent from \(at.X) \(at.Y) \(at.Z), an AI component \(IsDefined(ai))");
      }
      this.Again();
      return;
    }
    let went = Vector4.Distance(at, this.m_last);
    this.m_way += went;
    let exact = TandemClock.WorldSeconds(this.m_game);
    let hop = went - Vector4.Length(car.GetLinearVelocity()) * TandemClock.Between(this.m_lastExact, exact);
    if hop > this.m_hop {
      this.m_hop = hop;
      this.m_hopAt = now - this.m_sentAt;
    }
    if this.m_movedAt == 0.0 && Vector4.Distance(at, this.m_from) > 0.5 {
      this.m_movedAt = now - this.m_sentAt;
    }
    this.m_last = at;
    this.m_lastExact = exact;
    if now - this.m_sentAt < 8.0 {
      this.Again();
      return;
    }
    TandemNative.Log(s"street join probe: useKinematic \(this.m_kinematic): longest hop \(this.m_hop) m in a frame, \(this.m_hopAt) s after the command; first moved after \(this.m_movedAt) s; \(this.m_way) m gone in 8 s, \(Vector4.Distance(at, this.m_from)) m off, \(Vector4.Length(car.GetLinearVelocity())) m/s, in traffic \(car.IsCrowdVehicle())");
    TandemEntities.Delete(this.m_body);
  }
}
