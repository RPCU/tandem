// Friendly fire, on by default (docs/architecture/combat.md, "A partner's
// hit"): our gun stays up on a partner, what another V's hit may take from
// ours, and what it leaves burning. Whose hit goes where: Outcomes.reds
// (HurtsPartner, SendAreaHit, TakeAreaHit).

public abstract class TandemPartnerFire {
  // ---- the attacker's game ----

  // When this attack was made, by the game's own mark of it, the same for
  // each pellet of a shot (its police tell one attack by it:
  // ShouldPreventionSystemReactToAttack); none: now.
  public static func ShotTime(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Float {
    let at = hitEvent.attackData.GetAttackTime();
    return at > 0.0 ? at : EngineTime.ToFloat(GameInstance.GetSimTime(game));
  }

  // What our V looks at is a partner we may shoot: no friend to lower the
  // gun for.
  public static func IsTarget(game: GameInstance, target: wref<GameObject>) -> Bool {
    return TandemCombat.PuppetPlayer(game, target) != 0u && TandemFight.FriendlyFire();
  }

  // Our V's own attack finds a partner, friend as they are.
  public static func Finds(by: wref<GameObject>, target: wref<GameObject>) -> Bool {
    return IsDefined(by) && by.IsPlayer() && TandemPartnerFire.IsTarget(by.GetGame(), target);
  }

  // A V has to aim to hurt a partner (the user, 2026-12-27): a hit the game
  // aimed by itself does not. A quickhack's: none can be cast on a partner,
  // so one there spread to them (its blast's radius is no choice: as any
  // blast). An arc of chain lightning on its way to an enemy behind them.
  public static func AimedByGame(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let data = hitEvent.attackData;
    if AttackData.IsAreaOfEffect(data.GetAttackType()) {
      return false;
    }
    if AttackData.IsHack(data.GetAttackType()) || data.HasFlag(hitFlag.QuickHack) {
      return true;
    }
    let player = GetPlayer(game) as PlayerPuppet;
    let definition = data.GetAttackDefinition();
    return IsDefined(player) && TDBID.IsValid(player.tandemChainAttack) && IsDefined(definition) && IsDefined(definition.GetRecord()) && definition.GetRecord().GetID() == player.tandemChainAttack;
  }

  // Those of `found` that are no partner's puppet: whom the game may pick.
  public static func NoPartners(game: GameInstance, found: array<wref<Entity>>) -> array<wref<Entity>> {
    let out: array<wref<Entity>>;
    for one in found {
      if TandemCombat.PuppetPlayer(game, one as GameObject) == 0u {
        ArrayPush(out, one);
      }
    }
    return out;
  }

  // The NPCs `found` around a body: all, but while an effector picks among
  // them (tandemPicking) no partner's puppet.
  public static func Around(body: ref<GameObject>, found: array<ref<NPCPuppet>>) -> array<ref<NPCPuppet>> {
    if !body.tandemPicking {
      return found;
    }
    let out: array<ref<NPCPuppet>>;
    for one in found {
      if TandemCombat.PuppetPlayer(body.GetGame(), one) == 0u {
        ArrayPush(out, one);
      }
    }
    return out;
  }

  // Who takes the Relic's blow the game aims at `target` (null: nobody): a
  // partner only when our V looks at them, else the one it leapt at.
  public static func RelicTakes(game: GameInstance, player: wref<GameObject>, target: ref<NPCPuppet>) -> ref<NPCPuppet> {
    let system = TandemCombat.System(game);
    let partner = TandemCombat.PuppetPlayer(game, target);
    if partner == 0u || GameInstance.GetTargetingSystem(game).GetLookAtObject(player, true) == target {
      TandemNative.LogDebug(s"partner fire: the Relic's blow at \(partner != 0u ? s"player \(partner), looked at" : IsDefined(system) && IsDefined(target) ? s"npc \(system.SharedNpcOf(target.GetEntityID()))" : "nobody")");
      return target;
    }
    let perks = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().PlayerPerkData);
    let leapt = GameInstance.FindEntityByID(game, perks.GetEntityID(GetAllBlackboardDefs().PlayerPerkData.LeapTarget)) as NPCPuppet;
    if TandemCombat.PuppetPlayer(game, leapt) != 0u {
      leapt = null;
    }
    TandemNative.LogDebug(s"partner fire: the Relic's blow turned from player \(partner) back to \(IsDefined(leapt) ? s"npc \(system.SharedNpcOf(leapt.GetEntityID()))" : "nobody")");
    return leapt;
  }

  // The tick: the rule changed (the host's page) while our V looks at a
  // partner. Vanilla asks only as the target changes.
  public static func Follow(game: GameInstance, before: Bool) -> Bool {
    let now = TandemFight.FriendlyFire();
    let player = GetPlayer(game);
    if NotEquals(now, before) && IsDefined(player) {
      player.ReevaluateLookAtTarget();
    }
    return now;
  }

  // ---- the victim's game ----

  // A tick of damage over time on our V from what a partner's hit put on it
  // (its attack's own burning, poison, shock: put here, by our game, as
  // that hit ran here). Only our game has it: the attacker's game puts no
  // effect on our puppet and sends no tick. With that partner gone, nobody
  // is its source and vanilla drops the ticks.
  public static func TickOnUs(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    let player = GetPlayer(game);
    return IsDefined(player) && IsDefined(hitEvent.target) && hitEvent.target.GetEntityID() == player.GetEntityID() && AttackData.IsDoT(hitEvent.attackData) && TandemPartnerFire.IsTarget(game, hitEvent.attackData.GetInstigator());
  }

  // The most a partner's hit takes: the game's own share of a V's health
  // for one hit (TandemCombat.OneShotCap), which it keeps for an NPC's with
  // a weapon; the pellets of one shot share it, and all that attack leaves
  // burning, poisoned, shocked or bleeding (combat::PartnerShots). An
  // explosion whose damage the game sets itself for a V stands.
  // job thread safe: it writes only the hit's own damage; the count is the plugin's, under its lock
  public static func Cap(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    if TandemCombat.PuppetPlayer(game, hitEvent.attackData.GetInstigator()) == 0u && !TandemPartnerFire.HasShot(hitEvent) {
      return;
    }
    let had = hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if had <= 0.0 {
      return;
    }
    let definition = hitEvent.attackData.GetAttackDefinition();
    let whole = IsDefined(definition) && TandemCombat.SetsPlayerDamage(definition.GetRecord());
    let player = TandemCombat.PuppetPlayer(game, hitEvent.attackData.GetInstigator());
    let shot = TandemPartnerFire.HasShot(hitEvent) ? hitEvent.tandemForwarded.shot : 0u;
    let cap = TandemCombat.OneShotCap(game, hitEvent.target);
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
    let lands = 0.0;
    if shot == 0u {
      lands = TandemFight.PartnerTicks(player, TandemPartnerFire.KindOfTick(hitEvent.attackComputed), had, cap, now);
      TandemNative.LogDebug(s"combat: player \(player)'s effect on our V ticks: \(lands) damage, health \(TandemCombat.Health(game, hitEvent.target)) (\(had) by itself; its attack may take \(cap) in all)");
    } else {
      lands = TandemFight.PartnerLands(shot, had, cap, whole);
      TandemPartnerFire.Leaves(shot, player, definition, lands, now);
    }
    if lands < had {
      hitEvent.attackComputed.MultAttackValue(lands / had);
      TandemNative.LogDebug(s"combat: a partner's hit on our V held at the one-shot share: \(had) -> \(lands) (shot \(shot))");
    }
  }

  // Our V's hit on a partner that takes nothing itself and leaves what does (an
  // incendiary's: all of it is its fire). The game marks it as dealing no
  // damage and never gets to DealDamages, where the others are sent. One that
  // leaves none of that (a flashbang, smoke) stays unsent.
  // job thread safe: it only reads
  public static func OnlyLeaves(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hitEvent.attackData) || !TandemPartnerFire.NoBlow(hitEvent) || TandemCombat.PuppetPlayer(game, hitEvent.target) == 0u {
      return false;
    }
    return TandemOutcomes.HurtsPartner(game, hitEvent) && TandemPartnerFire.LeavesHarm(hitEvent.attackData.GetAttackDefinition());
  }

  private static func NoBlow(hitEvent: ref<gameHitEvent>) -> Bool {
    return IsDefined(hitEvent.attackComputed) && hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health) <= 0.0;
  }

  private static func LeavesHarm(definition: ref<IAttack>) -> Bool {
    let effects: array<wref<StatusEffectAttackData_Record>>;
    if IsDefined(definition) && IsDefined(definition.GetRecord()) {
      definition.GetRecord().StatusEffects(effects);
    }
    for effect in effects {
      if TandemPartnerFire.KindOfEffect(effect.StatusEffect().StatusEffectType().Type()) != 0 {
        return true;
      }
    }
    return false;
  }

  // A hit's pipeline is over: one with no blow, told or noted.
  // job thread safe: it reads the hit; the message and the count are the plugin's, under its lock
  public static func Ended(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    if TandemPartnerFire.OnlyLeaves(game, hitEvent) {
      TandemOutcomes.SendAreaHit(game, TandemCombat.PuppetPlayer(game, hitEvent.target), hitEvent);
    }
    TandemPartnerFire.Landed(game, hitEvent);
  }

  // The victim's game: such a hit has run here on our V. What it leaves is that
  // shot's all the same, one hit's share in all (Cap notes a hit with a blow).
  // job thread safe: the count is the plugin's, under its lock
  public static func Landed(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    if TandemPartnerFire.HasShot(hitEvent) && TandemPartnerFire.NoBlow(hitEvent) {
      TandemPartnerFire.Leaves(hitEvent.tandemForwarded.shot, TandemCombat.PuppetPlayer(game, hitEvent.attackData.GetInstigator()), hitEvent.attackData.GetAttackDefinition(), 0.0, EngineTime.ToFloat(GameInstance.GetSimTime(game)));
    }
  }

  // The effects this attack puts on our V, said to be this shot's: those its
  // record names, the only ones a partner's hit brings here (one its weapon's
  // mods or ammunition add stays on its game). The game's grenades name theirs
  // (2.51's TweakDB: incendiary, biohazard, EMP), and an incendiary's fire is
  // no ground that burns by itself: its cloud strikes a body once, the rest is
  // that effect.
  private static func Leaves(shot: Uint32, player: Uint32, definition: ref<IAttack>, lands: Float, now: Float) -> Void {
    let effects: array<wref<StatusEffectAttackData_Record>>;
    if IsDefined(definition) && IsDefined(definition.GetRecord()) {
      definition.GetRecord().StatusEffects(effects);
    }
    for effect in effects {
      TandemFight.PartnerLeft(shot, player, TandemPartnerFire.KindOfEffect(effect.StatusEffect().StatusEffectType().Type()), lands, now);
    }
  }

  // combat::PartnerShots::Leaves, by the effect's type and by its ticks'
  // damage (a tick names no effect).
  public static func KindOfEffect(type: gamedataStatusEffectType) -> Int32 {
    switch type {
      case gamedataStatusEffectType.Burning:
        return 1;
      case gamedataStatusEffectType.Poisoned:
        return 2;
      case gamedataStatusEffectType.Electrocuted:
      case gamedataStatusEffectType.EMP:
        return 3;
      case gamedataStatusEffectType.Bleeding:
        return 4;
      default:
        return 0;
    }
  }

  public static func KindOfTick(damage: ref<gameAttackComputed>) -> Int32 {
    let types = [gamedataDamageType.Thermal, gamedataDamageType.Chemical, gamedataDamageType.Electric, gamedataDamageType.Physical];
    let most = 0.0;
    let kind = 0;
    let i = 0;
    while i < 4 {
      let value = damage.GetAttackValue(types[i]);
      if value > most {
        most = value;
        kind = i + 1;
      }
      i += 1;
    }
    return kind;
  }

  private static func HasShot(hitEvent: ref<gameHitEvent>) -> Bool {
    return IsDefined(hitEvent.tandemForwarded) && hitEvent.tandemForwarded.shot != 0u;
  }
}

// Out of combat the game lowers V's weapon, or will not fire it, while V
// aims at a friend (IsAimingAtFriendly: DefaultTransition.ShouldEnterSafe,
// the launcher, thrown bodies, melee, a mounted gun, the crosshair), and a
// partner is one (Attitudes.reds). With friendly fire on this one answer is
// no: the attitude stays friendly, so nothing aims at a partner for V, and
// a launcher's tracking round (IsTargetFriendlyNPC, not wrapped) does not
// turn to one.
// job thread safe: it reads the session's puppets and its rule, and writes our own V's flag, which this method sets
@wrapMethod(PlayerPuppet)
private final func UpdateLookAtObject(target: ref<GameObject>) -> Void {
  wrappedMethod(target);
  if this.m_isAimingAtFriendly && TandemPartnerFire.IsTarget(this.GetGame(), target) {
    this.m_isAimingAtFriendly = false;
  }
}

// What V's own attack struck is sifted before a hit is made of it, and its
// friends left out: by the engine for its guns and most of its blows (the
// plugin lets a partner through: engine/guards.cpp, "partner hits"; research
// engine/combat.md §13.562), by this filter of the game's scripts for the
// rest (melee.es' swings, the monowire, an explosive round's blast).
// job thread safe: it only reads
@wrapMethod(IgnoreFriendlyTargets)
public final func Process(ctx: EffectScriptContext, filterCtx: EffectSingleFilterScriptContext) -> Bool {
  if wrappedMethod(ctx, filterCtx) {
    return true;
  }
  return TandemPartnerFire.Finds(EffectScriptContext.GetInstigator(ctx) as GameObject, EffectSingleFilterScriptContext.GetEntity(filterCtx) as GameObject);
}

// ---- what the game aims by itself: never at a partner, whatever the rule ----
// Asked in the game's scripts (2.51), every search that picks a target. Those
// below ask no attitude. The rest leave a friend out themselves: a melee leap
// or dash (DefaultTransition.GetTargetObject), a homing, sticky or cutting
// grenade (EffectExecutor_GrenadeTargetTracker), a quickhack's jumps
// (EffectExecutor_Spread), a launcher's round, a thrown blade and a deflected
// bullet (TSQ_EnemyNPC). A smart gun's lock and a ricochet are the engine's.

// The attack chain lightning last used (each of its perks and mods its own).
@addField(PlayerPuppet)
public let tandemChainAttack: TweakDBID;

// Set while an effector looks for whom to act on around this body.
@addField(GameObject)
public let tandemPicking: Bool;

// Chain lightning's next targets, the nearest to the one struck.
// job thread safe: the effector's task; it reads the puppets and writes our own V's field alone
@wrapMethod(TriggerAttackOnNearbyEnemiesEffector)
public final const func GetClosestEnemies(hitevent: ref<gameHitEvent>, threats: array<wref<Entity>>, out closestEnemies: array<ref<ScriptedPuppet>>) -> Void {
  let player = this.m_owner as PlayerPuppet;
  if IsDefined(player) && IsDefined(this.m_attackRecord) {
    player.tandemChainAttack = this.m_attackRecord.GetID();
  }
  let others = TandemPartnerFire.NoPartners(this.m_gameInstance, threats);
  wrappedMethod(hitevent, others, closestEnemies);
  TandemNative.LogDebug(s"partner fire: chain lightning goes on to \(ArraySize(closestEnemies)) enemy(ies), \(ArraySize(threats) - ArraySize(others)) partner(s) in its reach left out");
}

// A quickhack put on everyone around (SpreadAreaEffector), or put on again
// (RefreshQhWithTagInAreaEffector): both ask GetNPCsAroundObject.
// job thread safe: the effector's own call, start to end; the field is its owner's
@wrapMethod(SpreadAreaEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  if !IsDefined(owner) {
    return;
  }
  owner.tandemPicking = true;
  wrappedMethod(owner);
  owner.tandemPicking = false;
}

// job thread safe: as SpreadAreaEffector's above
@wrapMethod(RefreshQhWithTagInAreaEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  if !IsDefined(owner) {
    return;
  }
  owner.tandemPicking = true;
  wrappedMethod(owner);
  owner.tandemPicking = false;
}

@wrapMethod(GameObject)
public final func GetNPCsAroundObject(opt range: Float) -> array<ref<NPCPuppet>> {
  return TandemPartnerFire.Around(this, wrappedMethod(range));
}

// The Relic's blow of the arms: with Mantis Blades, after a leap at an enemy
// the game turns it to whoever is nearest the crosshair there. Not to a
// partner our V does not look at: the one it leapt at takes it.
// job thread safe: our V's melee state; it reads the look and the perks' blackboard
@wrapMethod(MeleeStrongAttackEvents)
public final func ApplyRelicMeleewareDamageToTarget(scriptInterface: ref<StateGameScriptInterface>, playerPuppet: wref<GameObject>, target: ref<NPCPuppet>) -> Void {
  let takes = TandemPartnerFire.RelicTakes(GetGameInstance(), playerPuppet, target);
  if IsDefined(takes) {
    wrappedMethod(scriptInterface, playerPuppet, takes);
  }
}

// (debug, pair-friendly-fire-rest) Why a charged blow of our V's leapt at
// nobody: whom the game found, and what of it a leap asks.
// job thread safe: our V's melee state; it only reads and logs
@wrapMethod(MeleeLeapDecisions)
protected final const func EnterCondition(stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  let leaps = wrappedMethod(stateContext, scriptInterface);
  if this.IsInMeleeState(stateContext, n"meleeChargedHold") && MeleeTransition.MeleeAttackReleased(scriptInterface) {
    let owner = scriptInterface.executionOwner;
    let weapon = MeleeTransition.GetWeaponObject(scriptInterface);
    let angle: EulerAngles; // assigned on every path: the search fills it
    let near = GameInstance.GetTargetingSystem(owner.GetGame()).GetObjectClosestToCrosshair(owner, angle, TSQ_NPC()) as ScriptedPuppet;
    TandemNative.LogDebug(s"partner fire: our V's charged blow \(leaps ? "leaps" : "does not leap"): the nearest the crosshair \(IsDefined(near) ? s"\(TandemNames.Of(near.GetRecordID())) \(FloatToStringPrec(Vector4.Distance(near.GetWorldPosition(), owner.GetWorldPosition()), 1)) m off, player \(TandemCombat.PuppetPlayer(owner.GetGame(), near)), civilian \(near.IsCivilian()), attitude \(EnumInt(GameObject.GetAttitudeTowards(near, owner)))" : "nobody"); on the ground \(scriptInterface.IsOnGround()), may leap \(scriptInterface.HasStatFlag(gamedataStatType.CanMeleeLeap)), a blade \(IsDefined(weapon) && WeaponObject.IsBlade(weapon.GetItemID())), charged \(IsDefined(weapon) && weapon.IsCharged()) of \(IsDefined(weapon) ? GameInstance.GetStatsSystem(owner.GetGame()).GetStatValue(Cast<StatsObjectID>(weapon.GetEntityID()), gamedataStatType.ChargeTime) : 0.0) s");
  }
  return leaps;
}
