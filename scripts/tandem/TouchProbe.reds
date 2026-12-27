// (test: pair-car-partner, pair-blast-partner) What a car's touch or a blast does
// to a partner's body here, or to our own V on its game, measured each frame:
// "touch probe SECONDS puppet|v CARPLAYER" (CARPLAYER: whose car runs into it, 0
// none), one line at the end. "touch probe off" ends it at once.

public class TandemTouchProbe {
  private let m_system: ref<TandemSystem>;
  private let m_own: Bool;
  private let m_player: Uint32;
  private let m_car: Uint32;
  private let m_startAt: Float;
  private let m_endAt: Float;
  // Each look: when, the car's speed (m/s, -1: no car), how far the body is ahead
  // of its middle and to its side, how far the body is from where it stood.
  private let m_at: array<Float>;
  private let m_speed: array<Float>;
  private let m_ahead: array<Float>;
  private let m_side: array<Float>;
  private let m_moved: array<Float>;
  private let m_from: Vector4;
  private let m_rose: Float;
  private let m_lowest: Float;
  private let m_ours: Int32;
  private let m_ragdolling: Int32;

  public static func Command(system: ref<TandemSystem>, command: String) -> Void {
    if IsDefined(system.m_touchProbe) {
      system.m_touchProbe.End();
      system.m_touchProbe = null;
    }
    let words = StrSplit(command, " ");
    if ArraySize(words) < 5 {
      return;
    }
    let probe = new TandemTouchProbe();
    probe.m_system = system;
    probe.m_own = Equals(words[3], "v");
    probe.m_car = Cast<Uint32>(StringToInt(words[4], 0));
    let players = system.PuppetPlayers();
    probe.m_player = !probe.m_own && ArraySize(players) > 0 ? players[0] : 0u;
    let body = probe.Body();
    if !IsDefined(body) {
      TandemNative.Log("touch probe: nobody to watch");
      return;
    }
    let game = system.GetGameInstance();
    probe.m_startAt = TandemClock.Real(game);
    probe.m_endAt = probe.m_startAt + StringToFloat(words[2]);
    probe.m_from = body.GetWorldPosition();
    probe.m_lowest = 9.0;
    system.m_touchProbe = probe;
    TandemNative.Log(s"touch probe: watching \(probe.Who()) for \(words[2]) s");
  }

  private func Who() -> String {
    return this.m_own ? "our V" : s"player \(this.m_player)'s body";
  }

  private func Body() -> ref<ScriptedPuppet> {
    let game = this.m_system.GetGameInstance();
    return this.m_own ? GetPlayer(game) : this.m_system.PuppetOf(this.m_player) as ScriptedPuppet;
  }

  // True: over.
  public func Tick() -> Bool {
    let now = TandemClock.Real(this.m_system.GetGameInstance());
    let body = this.Body();
    if IsDefined(body) {
      this.Look(now, body);
    }
    if now < this.m_endAt {
      return false;
    }
    this.End();
    return true;
  }

  // script logic: a test's reading of two bodies, no rule of play
  private func Look(now: Float, body: ref<ScriptedPuppet>) -> Void {
    let at = body.GetWorldPosition();
    let wheels = this.m_system.Wheels();
    let car: ref<VehicleObject> = this.m_car != 0u && IsDefined(wheels) ? wheels.BodyOf(TandemWheels.CarOf(this.m_car), this.m_system) : null;
    let gap = IsDefined(car) ? at - car.GetWorldPosition() : Vector4(99.0, 99.0, 0.0, 0.0);
    ArrayPush(this.m_at, now);
    ArrayPush(this.m_speed, IsDefined(car) ? Vector4.Length(car.GetLinearVelocity()) : -1.0);
    ArrayPush(this.m_ahead, IsDefined(car) ? Vector4.Dot(gap, car.GetWorldForward()) : 99.0);
    ArrayPush(this.m_side, IsDefined(car) ? Vector4.Dot(gap, car.GetWorldRight()) : 99.0);
    ArrayPush(this.m_moved, Vector4.Distance2D(at, this.m_from));
    this.m_rose = MaxF(this.m_rose, at.Z - this.m_from.Z);
    let bones = TandemNpcs.Bones(body);
    this.m_lowest = MinF(this.m_lowest, bones.X);
    this.m_ours += this.m_own || TandemNative.BodyDriver(body) == 1 ? 1 : 0;
    let npc = body as NPCPuppet;
    this.m_ragdolling += IsDefined(npc) && npc.IsRagdolling() ? 1 : 0;
  }

  // The first look with the body within a car's nose of its middle (3.2 m) and in
  // its width (-1: never; no car asked for: the first look).
  private func Touch() -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_at) {
      if this.m_car == 0u || this.m_ahead[i] < 3.2 && this.m_ahead[i] > -2.5 && AbsF(this.m_side[i]) < 1.6 {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  // The car's speed at a time after or before a look, the slowest between them.
  private func Between(from: Float, to: Float, slowest: Bool) -> Float {
    let low = 999.0;
    let last = -1.0;
    let i = 0;
    while i < ArraySize(this.m_at) {
      if this.m_at[i] >= from && this.m_at[i] <= to {
        low = MinF(low, this.m_speed[i]);
        last = this.m_speed[i];
      }
      i += 1;
    }
    return slowest && low < 999.0 ? low : last;
  }

  public func End() -> Void {
    let looks = ArraySize(this.m_at);
    let touch = this.Touch();
    if looks == 0 || touch < 0 {
      TandemNative.Log(s"touch probe: \(this.Who()): never touched in \(looks) looks");
      return;
    }
    let far = 0.0;
    let passed = false;
    let i = touch;
    while i < looks {
      far = MaxF(far, this.m_moved[i]);
      passed = passed || this.m_ahead[i] < -2.5;
      i += 1;
    }
    let t = this.m_at[touch];
    let car = this.m_car == 0u ? "no car" : s"car \(FloatToStringPrec(this.Between(t - 0.5, t - 0.2, false), 2)) m/s before, \(FloatToStringPrec(this.m_speed[touch], 2)) at the touch, slowest \(FloatToStringPrec(this.Between(t, t + 1.0, true), 2)) within 1 s, \(FloatToStringPrec(this.Between(t, t + 1.0, false), 2)) after 1 s, went past \(passed)";
    let health = this.m_own ? GameInstance.GetStatPoolsSystem(this.m_system.GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(GetPlayer(this.m_system.GetGameInstance()).GetEntityID()), gamedataStatPoolType.Health, true) : TandemPresence.Health(this.m_player) * 100.0;
    TandemNative.Log(s"touch probe: \(this.Who()): \(car); body moved \(FloatToStringPrec(far, 2)) m at most, \(FloatToStringPrec(this.m_moved[looks - 1], 2)) at the end, rose \(FloatToStringPrec(this.m_rose, 2)), hips lowest \(FloatToStringPrec(this.m_lowest, 2)); ours in \(this.m_ours) of \(looks) looks, ragdolling in \(this.m_ragdolling); health \(FloatToStringPrec(health, 1))");
  }
}
