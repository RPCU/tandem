// tools/game.sh cmd comms aim [NAME]: our V's view turned to a partner's
// chest, by the game's own look-at (Pilot.reds), for the ping key's
// scenarios (`aim_at_partner`, tools/scenario.sh). It says how far off the
// view is as asked, before that turn moves it, and what the game says V
// looks at (the ping key's own question): asked again until it is on.

public abstract class TandemPingCommands {
  public static func Aim(game: GameInstance, system: ref<TandemSystem>, player: Uint32, name: String) -> Void {
    let v = GetPlayer(game);
    let body = IsDefined(system) ? system.PuppetOf(player) : null;
    if !IsDefined(v) || !IsDefined(body) {
      TandemNative.Log(s"comms aim: no body of a partner here (asked: \"\(name)\")");
      return;
    }
    let chest = body.GetWorldPosition();
    // (Lying, its hips are near the ground.)
    let puppet = body as ScriptedPuppet;
    let hips = IsDefined(puppet) ? TandemPuppetParts.Height(puppet, n"Hips") : -1.0;
    chest.Z += hips > -0.5 && hips <= 0.3 ? 0.4 : 1.3;
    chest.W = 1.0;
    let cameras = GameInstance.GetCameraSystem(game);
    let eye: Transform; // assigned on every path
    cameras.GetActiveCameraWorldTransform(eye);
    let way = chest - Transform.GetPosition(eye);
    way.W = 0.0;
    let view = cameras.GetActiveCameraForward();
    view.W = 0.0;
    let targeting = GameInstance.GetTargetingSystem(game);
    let seen = targeting.GetLookAtObject(v, true, true);
    let what = "nothing";
    if IsDefined(seen) {
      let same = Equals(seen.GetEntityID(), body.GetEntityID());
      what = same ? "that body" : NameToString(seen.GetClassName());
    }
    TandemNative.Log(s"comms aim: player \(player)'s chest \(FloatToStringPrec(Vector4.GetAngleBetween(view, way), 1)) degrees off, \(FloatToStringPrec(Vector4.Length(way), 1)) m; the game looks at \(what)");
    TandemPilot.Turn(targeting, v, chest, 0.3);
  }
}
