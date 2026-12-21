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
// For 30 s after such a teleport, our V fallen more than 45 m under the
// spot, within 10 m of it, is put back on it, 5 times at most. 45 m is
// more than any drop to a landing below (tools/scenario.sh takes 40 m).
// Vanilla's own fast travel (PerformFastTravelRequest, TeleportToNode to
// a point's marker) is left to the game.
// It can run out: each put-back that falls again takes about 3 s of free
// fall, so 5 cover about 15 s of ground that does not come (a slow disk,
// a world that does not stream the spot at all), and the window is 30 s.
// Our V still fallen once the guard has given up is the `landing lost`
// fallback. V is left to the game's own rescue, which runs about 100 m
// under the street (a loading screen, then V where it last stood:
// boss-cerberus 2026-12-21, twice). Scripts have no call for that rescue.

public class TandemLanding {
  private let m_to: Vector4;
  private let m_until: Float;
  private let m_tries: Int32;
  private let m_why: String;
  // A guard runs (GuardSpot until it lets go).
  private let m_active: Bool;

  // Our V just sent to `to` by a teleport of ours (`why` names it in the log).
  public static func Guard(game: GameInstance, to: Vector4, why: String) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.Landing().GuardSpot(to, why, TandemClock.Real(game));
    }
  }

  public func GuardSpot(to: Vector4, why: String, now: Float) -> Void {
    this.m_to = Vector4(to.X, to.Y, to.Z, 1.0);
    this.m_until = now + 30.0;
    this.m_tries = 0;
    this.m_why = why;
    this.m_active = true;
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
    let dx = at.X - this.m_to.X;
    let dy = at.Y - this.m_to.Y;
    let fallen = at.Z <= this.m_to.Z - 45.0 && dx * dx + dy * dy <= 100.0;
    let over = now > this.m_until || this.m_tries >= 5;
    if !fallen {
      if over {
        this.m_active = false;
      }
      return;
    }
    if over {
      this.m_active = false;
      TandemDegraded.Fallback("landing lost", s"our V fell under the spot of \(this.m_why) again after \(this.m_tries) put-back(s), at \(FloatToStringPrec(at.Z, 1)): left to the game's own rescue");
      return;
    }
    this.m_tries += 1;
    TandemTravel.ExpectMove(game);
    GameInstance.GetTeleportationFacility(game).Teleport(player, this.m_to, TandemYawAngles(player.GetWorldYaw()));
    TandemNative.Log(s"landing: our V fell to \(FloatToStringPrec(at.Z, 1)) under the spot of \(this.m_why) before the ground streamed in: put back (\(this.m_tries) of 5)");
  }
}
