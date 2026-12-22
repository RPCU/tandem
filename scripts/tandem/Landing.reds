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
// that moved on (pair-devices-lift-paused 2026-12-22: the partner sent
// beside our V in a cabin 26.7 m up fell 44 m down its shaft, under the
// long fall's 45). The rule is core's (landing::Guard, its doctests):
// - a spot that stands on something (a floor, a partner on the ground or
//   carried) holds our V: dropped 2.5 m under it, put back at once, until
//   it stood at the spot's height for a second or 15 s went by; beside a
//   partner, the spot moves with that partner (its cabin, its platform),
//   and after 2 holds there with no ground yet, it is the partner's own
//   place, its feet (2 m behind it is often off a ledge, a balcony, a
//   bridge or outside a small lift cabin), held 15 s more;
// - for 30 s, our V fallen more than 45 m under the spot, within 10 m of
//   it, is put back on it once (a spot in the air: a test's teleport up, a
//   partner in the air); a fall again once it was seen back there is the
//   `landing lost` fallback (put back into nothing, it would only fall
//   again). 45 m is more than any drop to a landing below
//   (tools/scenario.sh takes 40 m);
// - only a fall is put back: our V in the air by its state machine, or
//   dropping faster than 4 m/s. Carried (a moving lift, a workspot, a
//   scene), standing, climbing or swimming, it is never fallen, whatever
//   its height; and once it has stood still on something near the spot
//   for a second, at any height, the guard is over (pair-devices-lift
//   2026-12-22: our V stood in a lift's cabin at the top of its shaft,
//   rode it 45 m down 20 s after the teleport, and was put back up five
//   times into the empty shaft: dead).
// Times count the ticks the game runs: a loading screen does not eat them.
// Before a teleport beside a partner, Beside traces down under the spot
// behind it: nothing there, within 40 m of our V (farther, the collision
// may not be streamed and the trace proves nothing), our V goes to the
// partner's feet at once (landing::ToFeet). A lift's cabin is no static
// collision: beside a partner in one, the trace finds its shaft.
// Vanilla's own fast travel (PerformFastTravelRequest, TeleportToNode to
// a point's marker) is left to the game.
// It can run out: ground that does not come in 15 s of holding (a slow
// disk, a world that does not stream the spot at all), or a second long
// fall in 30 s. Our V still fallen once the guard has given up is the `landing
// lost` fallback. V is left to the game's own rescue, which runs about 100 m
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

  // Our V just sent to `to` by a teleport of ours (`why` names it in the
  // log). `hold`: the spot stands on something (a floor; beside a partner,
  // TandemLanding.Stands). `partner`: the player it was sent beside (0:
  // none), whose spot it follows.
  public static func Guard(game: GameInstance, to: Vector4, why: String, hold: Bool, partner: Uint32) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.Landing().GuardSpot(to, why, TandemClock.Real(game), hold, partner);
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
    return Vector4(at.X, at.Y, at.Z, 1.0);
  }

  public func GuardSpot(to: Vector4, why: String, now: Float, hold: Bool, partner: Uint32) -> Void {
    let at = partner != 0u ? TandemNative.RemotePosition(partner) : Vector4(0.0, 0.0, 0.0, 0.0);
    this.m_partner = at.W != 0.0 ? partner : 0u;
    this.m_why = why;
    this.m_active = true;
    this.m_notOurs = false;
    TandemStory.LandingStart(to.X, to.Y, to.Z, hold, this.m_partner != 0u, at.X, at.Y, at.Z, now);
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
    let act = TandemStory.LandingStep(at.X, at.Y, at.Z, heard, partner.X, partner.Y, partner.Z, placement, now, TandemMovement.Flags(psm));
    if act == 0 {
      return;
    }
    if act == 4 {
      TandemNative.Log(s"landing: our V stands under the spot of \(this.m_why) after \(TandemStory.LandingHolds()) hold(s): its ground came");
      return;
    }
    if act == 3 {
      this.m_active = false;
      TandemDegraded.Fallback("landing lost", s"our V fell under the spot of \(this.m_why) again after \(TandemStory.LandingHolds()) hold(s) and \(TandemStory.LandingBacks()) put-back(s), at \(FloatToStringPrec(at.Z, 1)): left to the game's own rescue");
      return;
    }
    this.PutBack(game, player, act, at);
  }

  // Our V on LandingTarget (act: LandingStep's 1, 2 or 5), from `at`. A
  // screen over our world is closed first (Screens.reds): the put-back at
  // a later tick.
  private func PutBack(game: GameInstance, player: ref<PlayerPuppet>, act: Int32, at: Vector4) -> Void {
    if !TandemScreens.FreeToMove(game, true, s"the landing's put-back (\(this.m_why))") {
      return;
    }
    let to = TandemStory.LandingTarget();
    if !this.m_notOurs {
      TandemTravel.ExpectMove(game, to);
    }
    GameInstance.GetTeleportationFacility(game).Teleport(player, to, TandemYawAngles(player.GetWorldYaw()));
    if act == 1 {
      if TandemStory.LandingHolds() == 1 {
        TandemNative.Log(s"landing: nothing under the spot of \(this.m_why) yet (our V dropped to \(FloatToStringPrec(at.Z, 1))): held there until its ground comes");
      } else {
        TandemNative.LogDebug(s"landing: held at the spot of \(this.m_why) (\(TandemStory.LandingHolds()))");
      }
      return;
    }
    if act == 5 {
      TandemNative.Log(s"landing: still no ground behind the partner for \(this.m_why) after \(TandemStory.LandingHolds() - 1) hold(s): our V put at its feet");
      return;
    }
    TandemNative.Log(s"landing: our V fell to \(FloatToStringPrec(at.Z, 1)) under the spot of \(this.m_why) before the ground streamed in: put back (once: a fall again is left to the game)");
  }
}
