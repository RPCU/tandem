// A teleport of ours held while the ground streams in under it
// (docs/architecture/travel.md, "Landing").
//
// TeleportationFacility.Teleport puts our V on the spot at once, and a
// loading screen, the fast travel's included, does not wait for the
// ground under it. From far off, V can land before the collision is
// there and fall through the world, until the game's rescue puts it back
// where it last stood:
//   - the arrival beside the host fell 100 m under the host
//     (coop-arrive-load 2026-11-21);
//   - the way back from Cerberus's killroom fell to -101 (boss-cerberus
//     2026-12-21).
// What our V stands on may also be a body of our world that is not there
// yet: a lift's cabin our copy has at another floor, a platform or a train
// that moved on (pair-devices-lift-paused 2026-12-22). The rule is core's
// (landing::Guard, its header and doctests): our V fallen under the spot
// is put back on it until the spot's ground is there, which Ground traces
// once a tick while core asks (LandingWantsGround), or until our V stood
// or swam near the spot; 60 s without it is the `landing lost` fallback.
// Times count the ticks the game runs: a loading screen does not eat them.
// Before a teleport beside a partner, Beside traces down under the spot
// behind it: nothing there, within 40 m of our V (farther, the collision
// may not be streamed and the trace proves nothing), our V goes to the
// partner's feet at once (landing::ToFeet). A lift's cabin is no static
// collision: beside a partner in one, the trace finds its shaft.
// Vanilla's own fast travel (PerformFastTravelRequest, TeleportToNode to
// a point's marker) is left to the game.
// Once lost, V is left to the game's own rescue, which runs about 100 m
// under the street (a loading screen, then V where it last stood:
// boss-cerberus 2026-12-21, twice). Scripts have no call for that rescue.

public class TandemLanding {
  private let m_why: String;
  private let m_partner: Uint32;
  // A guard runs (GuardSpot until it lets go).
  private let m_active: Bool;
  // The teleport it guards stands in for one not ours (a test's regroup
  // jump: a quest's teleport): its put-backs are not told to the travel
  // watch as moves of ours. Told, they explained the jump itself, and the
  // host never offered a regroup (regroup-jump 2026-12-22, its first
  // put-back in the command's own frame).
  private let m_notOurs: Bool;
  // The spot is a test's guess, perhaps in the air (GuardGuess).
  private let m_guess: Bool;
  // Our V's health at the first put-back (the log's: a put-back must not
  // hurt).
  private let m_health: Float;
  // The last trace under the spot (TandemLanding.Ground: X, Y), for the log.
  private let m_below: Float;
  private let m_water: Bool;
  // A put-back core said once (2, 5 or 6) that a screen over our world kept
  // waiting: made at the first tick it may be (0: none).
  private let m_owed: Int32;

  // Our V just sent to `to` by a teleport of ours (`why` names it in the
  // log). `hold`: the spot stands on something (a floor; beside a partner,
  // TandemLanding.Stands). `partner`: the player it was sent beside (0:
  // none), whose spot it follows.
  public static func Guard(game: GameInstance, to: Vector4, why: String, hold: Bool, partner: Uint32) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.Landing().GuardSpot(game, to, why, TandemClock.Real(game), hold, partner);
    }
  }

  // As Guard, for a teleport that stands in for one not ours (NotOurs).
  public static func GuardNotOurs(game: GameInstance, to: Vector4, why: String) -> Void {
    TandemLanding.Guard(game, to, why, true, 0u);
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.Landing().NotOurs();
    }
  }

  // As Guard, for a spot a test's search guesses at a device's height, on
  // our V's side of it: a billboard over a street, a machine behind a
  // tower's wall (devices-billboard, pair-device-distract-streamed
  // 2026-12-25: 43 and 82 m over the street). Our V put back from there is
  // the search's miss, said in the log, no fallback of the mod's.
  public static func GuardGuess(game: GameInstance, to: Vector4, why: String) -> Void {
    TandemLanding.Guard(game, to, why, true, 0u);
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.Landing().Guessed();
    }
  }

  // A teleport of ours is still held: its ground is not there yet.
  public static func Holds(game: GameInstance) -> Bool {
    let system = TandemSystem.Of(game);
    return IsDefined(system) && system.Landing().m_active;
  }

  public func Guessed() -> Void {
    this.m_guess = true;
  }

  public func NotOurs() -> Void {
    this.m_notOurs = true;
  }

  // Whether `player` stands on something our V can stand on beside it (on
  // the ground, carried by a lift or a platform, lying down).
  public static func Stands(player: Uint32) -> Bool {
    return TandemStory.LandingStands(TandemNative.RemotePlacement(player));
  }

  // Where to put our V, now at `from`, beside `partner` standing at `at`:
  // `behind` it, or its own place when nothing is traced under `behind`
  // (landing::ToFeet; `why` names the teleport in the log).
  public static func Beside(game: GameInstance, from: Vector4, behind: Vector4, at: Vector4, partner: Uint32, why: String) -> Vector4 {
    let hit: TraceResult;
    let top = Vector4(behind.X, behind.Y, behind.Z + 0.5, 1.0);
    let below = Vector4(behind.X, behind.Y, behind.Z - 3.0, 1.0);
    let ground = GameInstance.GetSpatialQueriesSystem(game).SyncRaycastByCollisionGroup(top, below, n"Static", hit, true, false) && TraceResult.IsValid(hit);
    if !TandemStory.LandingToFeet(Vector4.Distance(from, behind), ground, TandemLanding.Stands(partner)) {
      return behind;
    }
    TandemNative.Log(s"landing: no ground traced behind the partner for \(why): to its feet");
    // (Half a step behind it: on its very spot, a lift's cabin, each body filled the
    // other's picture, 2027-01-02.)
    return Vector4(at.X + (behind.X - at.X) * 0.35, at.Y + (behind.Y - at.Y) * 0.35, at.Z, 1.0);
  }

  // Right after the teleport's call: our V is still read where it stood
  // before (the teleport lands a few ticks later), the first place a
  // guard that never finds its ground puts it back on (core's
  // StoodOnGround says whether it stood on the ground there).
  public func GuardSpot(game: GameInstance, to: Vector4, why: String, now: Float, hold: Bool, partner: Uint32) -> Void {
    let at = partner != 0u ? TandemNative.RemotePosition(partner) : Vector4(0.0, 0.0, 0.0, 0.0);
    this.m_partner = at.W != 0.0 ? partner : 0u;
    this.m_why = why;
    this.m_active = true;
    this.m_notOurs = false;
    this.m_guess = false;
    this.m_owed = 0;
    this.m_health = -1.0;
    this.m_below = -2.0;
    this.m_water = false;
    let from = Vector4(0.0, 0.0, 0.0, 0.0);
    let flags = 0;
    let player = GetPlayer(game);
    if IsDefined(player) {
      from = player.GetWorldPosition();
      let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
      flags = TandemMovement.Flags(psm);
    }
    TandemStory.LandingStart(to.X, to.Y, to.Z, hold, this.m_partner != 0u, at.X, at.Y, at.Z, now, from.X, from.Y, from.Z, flags);
  }

  // Every tick, from TandemSystem's, in a session and out of one.
  public func CheckFall(game: GameInstance, now: Float) -> Void {
    if !this.m_active {
      return;
    }
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let partner = this.m_partner != 0u ? TandemNative.RemotePosition(this.m_partner) : Vector4(0.0, 0.0, 0.0, 0.0);
    let heard = partner.W != 0.0;
    let placement = heard ? TandemNative.RemotePlacement(this.m_partner) : 0;
    // How our V stands: carried (a moving lift), on the ground, in the air.
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let ground = TandemLanding.Ground(game);
    if ground.X != -2.0 {
      this.m_below = ground.X;
      this.m_water = ground.Y > 0.0;
    }
    let act = TandemStory.LandingStep(at.X, at.Y, at.Z, heard, partner.X, partner.Y, partner.Z, placement, now, TandemMovement.Flags(psm), ground.X, ground.Y > 0.0);
    if act == 0 {
      if this.m_owed != 0 {
        this.PutBack(game, player, this.m_owed, at);
      }
      return;
    }
    this.m_owed = 0;
    if act == 4 {
      this.m_active = false;
      TandemNative.Log(s"landing: our V stands under the spot of \(this.m_why) after \(TandemStory.LandingHolds()) hold(s) and \(TandemStory.LandingBacks()) put-back(s): its ground came (health \(FloatToStringPrec(this.m_health, 1)) % then, \(FloatToStringPrec(TandemLanding.Health(game), 1)) % now)");
      return;
    }
    if act == 3 {
      this.m_active = false;
      TandemDegraded.Fallback("landing lost", s"our V fell under the spot of \(this.m_why) after \(TandemStory.LandingHolds()) hold(s) and \(TandemStory.LandingBacks()) put-back(s) with no ground under it (\(this.Traced())), at \(FloatToStringPrec(at.Z, 1)), nowhere known left to put it: left to the game's own rescue (health \(FloatToStringPrec(this.m_health, 1)) % then, \(FloatToStringPrec(TandemLanding.Health(game), 1)) % now)");
      return;
    }
    this.PutBack(game, player, act, at);
  }

  // The static collision under the guarded spot, once a tick while its
  // ground is not found (landing::Guard::WantsGround): X the metres down to
  // it (-1 none within 500 m, -2 not traced), Y 1 when water lies on the
  // way down. The trace sees the world's static collision (streets,
  // terrain, buildings' floors), not a lift's cabin, a moving platform, a
  // vehicle or the water's surface: core proves those by our V standing
  // or swimming there.
  public static func Ground(game: GameInstance) -> Vector4 {
    if !TandemStory.LandingWantsGround() {
      return Vector4(-2.0, 0.0, 0.0, 0.0);
    }
    let to = TandemStory.LandingTarget();
    let hit: TraceResult;
    let top = Vector4(to.X, to.Y, to.Z + 0.5, 1.0);
    let bottom = Vector4(to.X, to.Y, to.Z - 500.0, 1.0);
    let below = -1.0;
    let probe = Vector4(to.X, to.Y, to.Z - 3.0, 1.0);
    if GameInstance.GetSpatialQueriesSystem(game).SyncRaycastByCollisionGroup(top, bottom, n"Static", hit, true, false) && TraceResult.IsValid(hit) {
      below = to.Z - hit.position.Z;
      probe = Vector4(to.X, to.Y, hit.position.Z + 0.5, 1.0);
    }
    // AIScriptUtils.GetWaterLevel answers for a point under water only.
    let level = 0.0;
    let water = AIScriptUtils.GetWaterLevel(game, Vector4.Vector4To3(probe), level) && level > probe.Z;
    return Vector4(below, water ? 1.0 : 0.0, 0.0, 0.0);
  }

  // Our V waiting for a lost line, put out of a car at speed or off a bridge:
  // on the ground under it before it falls deep (landing::SetDown).
  public static func SetDown(game: GameInstance) -> Void {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let at = player.GetWorldPosition();
    let hit: TraceResult;
    let below = -1.0;
    if GameInstance.GetSpatialQueriesSystem(game).SyncRaycastByCollisionGroup(at, Vector4(at.X, at.Y, at.Z - 500.0, 1.0), n"Static", hit, true, false) && TraceResult.IsValid(hit) {
      below = at.Z - hit.position.Z;
    }
    if !TandemStory.LandingSetDown(TandemMovement.Flags(psm), VehicleComponent.IsMountedToVehicle(game, player), below) {
      return;
    }
    let to = Vector4(at.X, at.Y, at.Z - below + 0.1, 1.0);
    TandemNative.Log(s"landing: our V falls as its line is lost: set on the ground \(FloatToStringPrec(below, 1)) m under it");
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, TandemYawAngles(player.GetWorldYaw()));
  }

  // Our V's health (percent), for the log: a put-back must not hurt.
  public static func Health(game: GameInstance) -> Float {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return -1.0;
    }
    return GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
  }

  // The last trace under the spot, for the log.
  private func Traced() -> String {
    if this.m_below == -2.0 {
      return "not traced";
    }
    let water = this.m_water ? ", water on the way" : "";
    if this.m_below == -1.0 {
      return s"nothing traced within 500 m\(water)";
    }
    return s"static collision \(FloatToStringPrec(this.m_below, 1)) m under it\(water)";
  }

  // Our V on LandingTarget (act: LandingStep's 1, 2, 5 or 6), from `at`. A
  // screen over our world is closed first (Screens.reds): the put-back at
  // a later tick, a hold's asked again by core, any other kept here (core
  // says it once: our V fell on, never put back).
  private func PutBack(game: GameInstance, player: ref<PlayerPuppet>, act: Int32, at: Vector4) -> Void {
    if !TandemScreens.FreeToMove(game, true, s"the landing's put-back (\(this.m_why))") {
      this.m_owed = act == 1 ? 0 : act;
      return;
    }
    this.m_owed = 0;
    let to = TandemStory.LandingTarget();
    if !this.m_notOurs {
      TandemTravel.ExpectMove(game, to);
    }
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, TandemYawAngles(player.GetWorldYaw()));
    if act == 1 {
      if TandemStory.LandingHolds() == 1 {
        this.m_health = TandemLanding.Health(game);
        TandemNative.Log(s"landing: nothing under the spot of \(this.m_why) yet (our V dropped to \(FloatToStringPrec(at.Z, 1)); \(this.Traced())): held there until its ground comes");
      } else {
        TandemNative.LogDebug(s"landing: held at the spot of \(this.m_why) (\(TandemStory.LandingHolds()); \(this.Traced()))");
      }
      return;
    }
    if act == 6 {
      if this.m_guess {
        TandemNative.Log(s"landing: \(this.m_why) guessed a spot with no ground (\(this.Traced())): put back at \(FloatToStringPrec(to.X, 1)) \(FloatToStringPrec(to.Y, 1)) \(FloatToStringPrec(to.Z, 1))");
        return;
      }
      let place = TandemStory.LandingReturned() == 1 ? "where it stood before the teleport" : "beside its partner";
      TandemDegraded.Fallback("landing returned", s"no ground under the spot of \(this.m_why) in 60 s (\(this.Traced()); our V at \(FloatToStringPrec(at.Z, 1))): put back \(place), at \(FloatToStringPrec(to.X, 1)) \(FloatToStringPrec(to.Y, 1)) \(FloatToStringPrec(to.Z, 1)), and held there (health \(FloatToStringPrec(this.m_health, 1)) % then, \(FloatToStringPrec(TandemLanding.Health(game), 1)) % now)");
      return;
    }
    if act == 5 {
      TandemNative.Log(s"landing: still no ground behind the partner for \(this.m_why) after \(TandemStory.LandingHolds() - 1) hold(s): our V put at its feet");
      return;
    }
    this.m_health = TandemLanding.Health(game);
    TandemNative.Log(s"landing: our V fell to \(FloatToStringPrec(at.Z, 1)) under the spot of \(this.m_why) before the ground streamed in: put back on it");
  }
}
