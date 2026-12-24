// (test) "npc walkpast": an NPC of ours walks a path straight through
// another player's body (docs/architecture/scripted-moments.md, "An NPC's
// path through another V"). The first "npc spawn" NPC (tag Tandem.Test) is
// sent walking (AIHumanComponent.SendCommand, an AIMoveToCommand: the
// game's own move, navigation and influence map) to a spot 3 m beyond the
// nearest puppet, on the line from the NPC through it; its distance to the
// puppet is sampled four times a second for 12 s and the closest logged.
// With the puppet an obstacle (Body.reds MakeObstacle) the NPC goes around
// it as around our own V; without, it walks through it (0 m).
// "npc walkpast N": NPC N we run instead, one handed to us too
// (pair-guest-menus: a walker the partner's game runs).
public class TandemPathTest extends DelayCallback {
  private let m_game: GameInstance;
  private let m_npc: wref<ScriptedPuppet>;
  private let m_body: wref<GameObject>;
  private let m_player: Uint32;
  private let m_closest: Float;
  private let m_left: Int32;

  public static func Command(game: GameInstance, command: String) -> Bool {
    if !StrBeginsWith(command, "npc walkpast") {
      return false;
    }
    let system = TandemSystem.Of(game);
    let npc: wref<ScriptedPuppet>;
    for id in GameInstance.GetDynamicEntitySystem().GetTaggedIDs(n"Tandem.Test") {
      let candidate = GameInstance.GetDynamicEntitySystem().GetEntity(id) as ScriptedPuppet;
      if !IsDefined(npc) && IsDefined(candidate) && !candidate.IsDead() {
        npc = candidate;
      }
    }
    let named = Cast<Uint32>(StringToInt(StrAfterFirst(command, "walkpast "), 0));
    if named != 0u {
      let npcs = IsDefined(system) ? system.NpcsSync() : null;
      npc = IsDefined(npcs) && npcs.Owns(named) ? GameInstance.FindEntityByID(game, npcs.EntityOfNpc(named)) as ScriptedPuppet : null;
    }
    if !IsDefined(system) || !IsDefined(npc) {
      TandemNative.Log("npc walkpast: no test NPC (npc spawn) or no session");
      return true;
    }
    let from = npc.GetWorldPosition();
    let nearest: wref<GameObject>;
    let nearestPlayer = 0u;
    let nearestDistance = 1000.0;
    let players = system.PuppetPlayers();
    for player in players {
      let body = system.PuppetOf(player);
      if IsDefined(body) && Vector4.Distance2D(body.GetWorldPosition(), from) < nearestDistance {
        nearest = body;
        nearestPlayer = player;
        nearestDistance = Vector4.Distance2D(body.GetWorldPosition(), from);
      }
    }
    if !IsDefined(nearest) {
      TandemNative.Log("npc walkpast: no puppet to walk past");
      return true;
    }
    let through = nearest.GetWorldPosition();
    let direction = Vector4.Normalize(Vector4(through.X - from.X, through.Y - from.Y, 0.0, 0.0));
    let to = Vector4(through.X + direction.X * 3.0, through.Y + direction.Y * 3.0, through.Z, 1.0);
    let target = WorldPosition();
    WorldPosition.SetVector4(target, to);
    let spec = AIPositionSpec();
    AIPositionSpec.SetWorldPosition(spec, target);
    let move = new AIMoveToCommand();
    move.movementTarget = spec;
    move.movementType = moveMovementType.Walk;
    move.desiredDistanceFromTarget = 0.5;
    AIHumanComponent.SendCommand(npc, move);
    let sampler = new TandemPathTest();
    sampler.m_game = game;
    sampler.m_npc = npc;
    sampler.m_body = nearest;
    sampler.m_player = nearestPlayer;
    sampler.m_closest = nearestDistance;
    sampler.m_left = 48;
    GameInstance.GetDelaySystem(game).DelayCallback(sampler, 0.25, false);
    TandemNative.Log(s"npc walkpast: our NPC sent \(nearestDistance) m through player \(nearestPlayer)'s body to 3 m beyond it");
    return true;
  }

  public func Call() -> Void {
    if !IsDefined(this.m_npc) || !IsDefined(this.m_body) {
      TandemNative.Log("npc walkpast: the NPC or the body went");
      return;
    }
    let distance = Vector4.Distance2D(this.m_npc.GetWorldPosition(), this.m_body.GetWorldPosition());
    if distance < this.m_closest {
      this.m_closest = distance;
    }
    this.m_left -= 1;
    if this.m_left > 0 {
      GameInstance.GetDelaySystem(this.m_game).DelayCallback(this, 0.25, false);
      return;
    }
    TandemNative.Log(s"npc walkpast: closest \(this.m_closest) m to player \(this.m_player)'s body");
  }
}
