// The ping key while our V is parked and the host's picture is ours
// (Spectate.reds; docs/architecture/comms.md, decision 1): it marks what the
// picture shows, never what our unseen V stands in front of. Its hint is up
// as long as it does. Not in a cutscene: nothing there is to be found, and
// the marks would be drawn over the scene.

public class TandemWatchPing {
  private let m_game: GameInstance;
  private let m_on: Bool;
  // The host's body, its eyes the picture: the look goes through it.
  private let m_body: EntityID;

  public static func New(game: GameInstance) -> ref<TandemWatchPing> {
    let ping = new TandemWatchPing();
    ping.m_game = game;
    ping.m_body = EntityID.FromHash(0ul);
    return ping;
  }

  public func On() -> Bool {
    return this.m_on;
  }

  // Four times a second while we watch: `why` as Spectator::Why (1 a
  // cutscene); `through`: the host's body when the picture is its eyes'.
  public func Keep(why: Int32, host: String, through: EntityID) -> Void {
    this.Set(why != 1 && TandemCommsNative.PingsOn(), host);
    this.LookThrough(this.m_on ? through : EntityID.FromHash(0ul));
  }

  // Our own eyes again.
  public func End() -> Void {
    this.Set(false, "");
    this.LookThrough(EntityID.FromHash(0ul));
  }

  private func Set(on: Bool, host: String) -> Void {
    if Equals(on, this.m_on) {
      return;
    }
    this.m_on = on;
    TandemText.Hint(this.m_game, n"TandemWatchPing", n"TagButton", on, on ? TandemText.F("Spectate-Mark", host) : "", inkInputHintHoldIndicationType.Press);
    TandemNative.Log(s"spectate: the ping key marks \(on ? "what the host's picture shows" : "nothing of the host's picture any more")");
  }

  // As a partner's optics do (Optics.reds LeaveOut): our V's look alone.
  private func LookThrough(body: EntityID) -> Void {
    if body == this.m_body {
      return;
    }
    let player = GetPlayer(this.m_game);
    let targeting = GameInstance.GetTargetingSystem(this.m_game);
    if IsDefined(player) && IsDefined(targeting) {
      if EntityID.IsDefined(this.m_body) {
        targeting.RemoveIgnoredLookAtEntity(player, this.m_body);
      }
      if EntityID.IsDefined(body) {
        targeting.AddIgnoredLookAtEntity(player, body);
      }
    }
    this.m_body = body;
  }

  // Whether the game's look-at lies on the picture's ray (it did through a
  // partner's optics, the same camera body). Off it, it is our parked V's.
  public static func OnTheRay(eye: Vector4, forward: Vector4, at: Vector4) -> Bool {
    let to = at - eye;
    let along = Vector4.Dot(to, forward);
    return along > 0.0 && Vector4.Length(to - forward * along) <= 0.5 + along * 0.02;
  }

  // The first wall or ground of the picture, else 50 m ahead.
  public static func Ahead(game: GameInstance, eye: Vector4, forward: Vector4) -> Vector4 {
    let hit: TraceResult; // assigned on every path: read only when the ray found something
    let far = eye + forward * 200.0;
    if GameInstance.GetSpatialQueriesSystem(game).SyncRaycastByCollisionGroup(eye, far, n"Static", hit, true, false) && TraceResult.IsValid(hit) {
      return Cast<Vector4>(hit.position);
    }
    return eye + forward * 50.0;
  }
}
