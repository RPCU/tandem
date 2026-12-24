// Enemy damage (docs/architecture/combat.md, "Enemy damage"; the rule:
// core's tandem/scaling.hpp, EnemyDamageFor and IsEnemyHit). The host's rule,
// its tandem.ini `enemy_damage`, x1.0 by default: with two players or more
// an enemy's hit on any V is multiplied by it, on top of the game's own
// difficulty.
//
// Once, and in one place: the game of the V that is hit, in its own damage
// pipeline, on the last stage before its one-shot protection
// (ProcessOneShotProtection, final.reds (2.51):175991), which so still holds
// at any multiplier. Every hit on our V passes there: shots, blades, blasts,
// turrets, cars, ticks of an effect an enemy put on it, and a hit another
// game's NPC made (PlayerHit), sent as that game computed it. What that game
// sent caps such a hit (Combat.reds CapForwarded): the cap is multiplied
// too. Only the hit changes: no stat, no effect, nothing a save could hold;
// out of a session TandemOutcomes.Of is null and nothing runs.

// What this hit was multiplied by (0: not). On the hit itself: the hit
// queue's pipelines run in a parallel job, each hit on one thread.
@addField(gameHitEvent)
public let tandemDamage: Float;

public abstract class TandemEnemyDamage {
  // job thread safe: it reads the session's scalar and writes only the hit's own fields
  public static func Apply(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let player = hitEvent.target as PlayerPuppet;
    let outcomes = TandemOutcomes.Of(game);
    if !IsDefined(player) || !IsDefined(outcomes) || hitEvent.projectionPipeline || hitEvent.tandemDamage > 0.0 {
      return;
    }
    let times = outcomes.EnemyDamage();
    if times == 1.0 || !TandemEnemyDamage.ByEnemy(game, player, hitEvent) {
      return;
    }
    let had = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    hitEvent.tandemDamage = times;
    hitEvent.attackComputed.MultAttackValue(times);
    let now = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    TandemNative.LogDebug(s"combat: enemy damage x\(FloatToStringPrec(times, 2)): \(had) -> \(now) on our V (type \(EnumInt(hitEvent.attackData.GetAttackType())))");
  }

  // Who dealt it, asked of core's rule.
  private static func ByEnemy(game: GameInstance, player: ref<PlayerPuppet>, hitEvent: ref<gameHitEvent>) -> Bool {
    let scripted = PlayerPuppet.GetSceneTier(player) >= 3;
    let sent = hitEvent.tandemForwarded;
    if IsDefined(sent) {
      // Another game's word: its NPC's hit, whatever body it has here, or a
      // partner's under friendly fire.
      return TandemCombatRules.IsEnemyHit(sent.byV ? 1 : 2, true, false, scripted);
    }
    let from = hitEvent.attackData.GetInstigator();
    // A device that goes up is itself, whoever shot it: a barrel is no
    // enemy, an enemy's turret or mine is.
    let device = hitEvent.attackData.GetSource() as Device;
    if IsDefined(device) {
      from = device;
    }
    let vehicle = from as VehicleObject;
    let by = TandemEnemyDamage.KindOf(game, from);
    if IsDefined(vehicle) {
      from = VehicleComponent.GetDriver(game, vehicle, vehicle.GetEntityID());
    }
    if !IsDefined(from) || from == player || TandemCombat.PuppetPlayer(game, from) != 0u {
      return false;
    }
    let attitude = GameObject.GetAttitudeTowards(from, player);
    return TandemCombatRules.IsEnemyHit(by, Equals(attitude, EAIAttitude.AIA_Hostile), Equals(attitude, EAIAttitude.AIA_Friendly), scripted);
  }

  private static func KindOf(game: GameInstance, from: wref<GameObject>) -> Int32 {
    if IsDefined(from as VehicleObject) {
      return 4;
    }
    if IsDefined(from as Device) {
      return 3;
    }
    return IsDefined(from as NPCPuppet) ? 2 : 0;
  }

  // What another game sent of a hit, multiplied as the hit was.
  public static func Sent(hitEvent: ref<gameHitEvent>, sent: array<Float>) -> array<Float> {
    let out: array<Float>;
    for value in sent {
      ArrayPush(out, hitEvent.tandemDamage > 0.0 ? value * hitEvent.tandemDamage : value);
    }
    return out;
  }
}

@wrapMethod(DamageSystem)
private final func ProcessOneShotProtection(hitEvent: ref<gameHitEvent>) -> Void {
  TandemEnemyDamage.Apply(GetGameInstance(), hitEvent);
  wrappedMethod(hitEvent);
}
