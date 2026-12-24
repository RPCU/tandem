// Enemy damage (docs/architecture/combat.md, "Enemy damage"; the rule:
// core's tandem/scaling.hpp, EnemyDamageFor and IsEnemyHit). The host's rule,
// its tandem.ini `enemy_damage`, x1.0 by default: with two players or more
// an enemy's hit on any V is multiplied by it, on top of the game's own
// difficulty.
//
// Once, and in one place: the game of the V that is hit, in its own damage
// pipeline, on the last stage before its one-shot protection
// (ProcessOneShotProtection, final.reds (2.51):175991). That protection is
// for a hit with a weapon alone: for one without (a grenade, a tick, a hack)
// what the multiplier adds is held at the same share (EnemyHitTimes). Every hit on our V passes there: shots,
// blades, blasts, turrets, ticks of an effect an enemy put on it, and a hit
// another game's NPC made (PlayerHit), sent as that game computed it, with
// its word on whether an enemy struck. What that game
// sent caps such a hit (Combat.reds CapForwarded): the cap is multiplied
// too. Only the hit changes: no stat, no effect, nothing a save could hold;
// out of a session TandemOutcomes.Of is null and nothing runs.

// What this hit was multiplied by (0: not). On the hit itself: the hit
// queue's pipelines run in a parallel job, each hit on one thread.
@addField(gameHitEvent)
public let tandemDamage: Float;

// A hit another game sent: its attacker is an enemy of our V there
// (Combat.reds PlayerHitEvent, before the hit is queued).
@addField(gameHitEvent)
public let tandemByEnemy: Bool;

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
    let weapon = IsDefined(hitEvent.attackData.GetWeapon());
    let by = TandemCombatRules.EnemyHitTimes(times, had, weapon, TandemCombat.OneShotCap(game, player));
    hitEvent.tandemDamage = by;
    hitEvent.attackComputed.MultAttackValue(by);
    let now = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    TandemNative.LogDebug(s"combat: enemy damage x\(FloatToStringPrec(times, 2)): \(had) -> \(now) on our V (type \(EnumInt(hitEvent.attackData.GetAttackType())))\(by < times ? ", held at the one-shot share" : "")");
  }

  // Whether it is an enemy's, asked of core's rule: here, or by the game
  // that knows who struck (PlayerHit's flag, kHitByEnemy). A scripted
  // scene is the hit V's own game's to know.
  private static func ByEnemy(game: GameInstance, player: ref<PlayerPuppet>, hitEvent: ref<gameHitEvent>) -> Bool {
    let scripted = PlayerPuppet.GetSceneTier(player) >= 3;
    if IsDefined(hitEvent.tandemForwarded) {
      return hitEvent.tandemByEnemy && !scripted;
    }
    return TandemEnemyDamage.Struck(game, hitEvent, scripted);
  }

  // The same for a hit on any V, ours or a partner's puppet, by its own
  // attacker: who that is, and whether it is hostile to that V.
  public static func Struck(game: GameInstance, hitEvent: ref<gameHitEvent>, scripted: Bool) -> Bool {
    let from = hitEvent.attackData.GetInstigator();
    let source = hitEvent.attackData.GetSource();
    if !IsDefined(from) && TandemEnemyDamage.IsThing(source) {
      from = source;
    }
    let kind = TandemEnemyDamage.KindOf(from);
    // A barrel or a car that goes up is nobody's hit, whoever shot it: the
    // game names the shooter as its instigator and the thing as its source,
    // and no weapon (a grenade names none either: its source is its thrower
    // or itself, no device). A car nobody is known to have blown up names
    // itself as both. A car's guns name their weapon.
    if TandemEnemyDamage.IsThing(source) && (source != from || IsDefined(source as VehicleObject)) && !IsDefined(hitEvent.attackData.GetWeapon()) {
      kind = 0;
    }
    if TandemCombat.IsVehicleCollision(hitEvent) || from == hitEvent.target || TandemCombat.PuppetPlayer(game, from) != 0u {
      kind = 0;
    }
    if kind == 0 {
      return false;
    }
    let vehicle = from as VehicleObject;
    if IsDefined(vehicle) {
      // Its driver's side; none (an AV's guns): its own.
      let driver = VehicleComponent.GetDriver(game, vehicle, vehicle.GetEntityID());
      if IsDefined(driver) {
        from = driver;
      }
    }
    return TandemCombatRules.IsEnemyHit(kind, Equals(GameObject.GetAttitudeTowards(from, hitEvent.target), EAIAttitude.AIA_Hostile), scripted);
  }

  private static func IsThing(source: wref<GameObject>) -> Bool {
    return IsDefined(source as Device) || IsDefined(source as VehicleObject);
  }

  // scaling::Attacker.
  private static func KindOf(from: wref<GameObject>) -> Int32 {
    if IsDefined(from as VehicleObject) {
      return 4;
    }
    if IsDefined(from as Device) {
      return 3;
    }
    if IsDefined(from as PlayerPuppet) {
      return 1;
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
