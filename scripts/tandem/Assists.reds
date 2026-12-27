// Who else is paid for an enemy a player brought down (docs/architecture
// /progression.md, "XP rules"): each game asks for its own V, by what that V
// did to the enemy and in the fight, core's combat::TookPartIn, and pays it
// the level XP and street cred the game pays a killer, whole and once per NPC
// (the game's own guard, m_awarded, and ours: that one is set by a queued
// event). A bounty's eddies stay the killer's.
//
// Its notes are scalars on the body and on our V, written where the hit or
// the effect runs (job threads: a hit lost to a race is one hit), read on the
// tick that hears of the fall.

// Our V's part in this body: the share of its health our hits took (percent),
// when they last did, when a harmful effect of ours came on it (engine time,
// 0 never), when it last had our V for an enemy it detected, and whether our V
// was paid for it.
@addField(NPCPuppet)
public let tandemHurt: Float;

@addField(NPCPuppet)
public let tandemHurtAt: Float;

@addField(NPCPuppet)
public let tandemEffectAt: Float;

@addField(NPCPuppet)
public let tandemFoughtAt: Float;

@addField(NPCPuppet)
public let tandemPartPaid: Bool;

// The player the game last killed this body for (Kill, SoftKill: a V, or its
// puppet), and when (engine time, 0 never).
@addField(NPCPuppet)
public let tandemKilledBy: EntityID;

@addField(NPCPuppet)
public let tandemKilledAt: Float;

// The player whose takedown or finisher our game plays on this body: its
// puppet, until the hold is over (Taken).
@addField(NPCPuppet)
public let tandemTakenBy: EntityID;

// Our V: when and where it last did its part in an enemy (its body), and when
// it was last reviving somebody or down (engine time, 0 never).
@addField(PlayerPuppet)
public let tandemDeedAt: Float;

@addField(PlayerPuppet)
public let tandemDeedOn: EntityID;

@addField(PlayerPuppet)
public let tandemHelpAt: Float;

public abstract class TandemAssists {
  private static func Now(game: GameInstance) -> Float {
    return EngineTime.ToFloat(GameInstance.GetEngineTime(game));
  }

  // Seconds since, -1 never.
  private static func Ago(now: Float, at: Float) -> Float {
    return at > 0.0 && now >= at ? now - at : -1.0;
  }

  private static func Deed(body: ref<NPCPuppet>, now: Float) -> Void {
    let v = GetPlayer(body.GetGame());
    if IsDefined(v) {
      v.tandemDeedAt = now;
      v.tandemDeedOn = body.GetEntityID();
    }
  }

  // Our V's hit took `percent` of the body's health.
  // job thread safe: it writes scalars of the hit's own target and of our V
  public static func Hurt(body: ref<NPCPuppet>, percent: Float) -> Void {
    if IsDefined(body) && percent > 0.0 {
      let now = TandemAssists.Now(body.GetGame());
      body.tandemHurt += percent;
      body.tandemHurtAt = now;
      if body.tandemHurt >= TandemCombatRules.PartShare(body.IsBoss()) {
        TandemAssists.Deed(body, now);
      }
    }
  }

  // An NPC (one our game runs, or a proxy: its owner's word) has detected our
  // V, hostile (the tick).
  public static func Fights(body: ref<NPCPuppet>) -> Void {
    body.tandemFoughtAt = TandemAssists.Now(body.GetGame());
  }

  // Our V's hit on an NPC our game runs, about to be dealt (DealDamages).
  // job thread safe: as Hurt
  public static func OwnHit(game: GameInstance, hitEvent: ref<gameHitEvent>) -> Void {
    let by = hitEvent.attackData.GetInstigator();
    let body = hitEvent.target as NPCPuppet;
    if IsDefined(body) && IsDefined(by) && by.IsPlayer() && TandemNative.IsStarted() {
      TandemAssists.Hurt(body, TandemCombat.ShareTaken(game, body, hitEvent.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health)));
    }
  }

  // An effect came on an NPC: our V's, and harmful (no ping, no whistle:
  // npcs::EffectIsHit).
  // job thread safe: as Hurt
  public static func Put(body: ref<NPCPuppet>, evt: ref<ApplyStatusEffectEvent>) -> Void {
    let v = GetPlayer(body.GetGame());
    if !IsDefined(v) || evt.instigatorEntityID != v.GetEntityID() || !IsDefined(evt.staticData) || !TandemNative.IsStarted() {
      return;
    }
    if TandemNpcRules.EffectIsHit(evt.staticData.GameplayTagsContains(n"Debuff"), evt.staticData.GameplayTagsContains(n"CovertQuickhacked")) {
      let now = TandemAssists.Now(body.GetGame());
      body.tandemEffectAt = now;
      TandemAssists.Deed(body, now);
    }
  }

  // A partner's takedown or finisher plays on this body, with its puppet
  // (null: over).
  public static func Taken(body: ref<NPCPuppet>, puppet: ref<GameObject>) -> Void {
    if IsDefined(body) {
      body.tandemTakenBy = IsDefined(puppet) ? puppet.GetEntityID() : EntityID.FromHash(0ul);
    }
  }

  // Whose kill one the game gives our V is: the partner's whose takedown plays
  // on the body, the effect killing in the local V's name (takedowns-host,
  // 2026-12-27).
  private static func Whose(body: ref<NPCPuppet>, by: wref<GameObject>) -> wref<GameObject> {
    if !by.IsPlayer() || !EntityID.IsDefined(body.tandemTakenBy) {
      return by;
    }
    let taker = GameInstance.FindEntityByID(body.GetGame(), body.tandemTakenBy) as GameObject;
    if !IsDefined(taker) {
      return by;
    }
    TandemNative.LogDebug("assists: the game kills in our V's name a body a partner takes down: the partner's");
    return taker;
  }

  // `by` kills this body outright, a hit or none (a takedown, a thrown body, a
  // kill effect). Our V's counts as its hit: a partner's shot just before is
  // not the kill (npcs::KillerOf). Answers whom to tell the game.
  // job thread safe: it writes scalars of the body killed, and NoteOwnHit's
  public static func Kills(body: ref<NPCPuppet>, by: wref<GameObject>) -> wref<GameObject> {
    if !IsDefined(body) || !IsDefined(by) || !TandemNative.IsStarted() || body.IsDead() {
      return by;
    }
    by = TandemAssists.Whose(body, by);
    let ours = by.IsPlayer();
    if !ours && TandemCombat.PuppetPlayer(body.GetGame(), by) == 0u {
      return by;
    }
    body.tandemKilledBy = by.GetEntityID();
    body.tandemKilledAt = TandemAssists.Now(body.GetGame());
    let system = TandemCombat.System(body.GetGame());
    if ours && IsDefined(system) && IsDefined(system.Npcs()) {
      system.Npcs().NoteOwnHit(body.GetEntityID());
    }
    return by;
  }

  // Whom the game pays for this body, `named` by the last damage it took: the
  // player that killed it outright just now, when one did.
  public static func Killer(body: ref<NPCPuppet>, named: wref<GameObject>) -> wref<GameObject> {
    if !IsDefined(body) || !TandemNative.IsStarted() {
      return named;
    }
    let ago = TandemAssists.Ago(TandemAssists.Now(body.GetGame()), body.tandemKilledAt);
    if ago < 0.0 || ago > 2.0 {
      return named;
    }
    let by = GameInstance.FindEntityByID(body.GetGame(), body.tandemKilledBy) as GameObject;
    if !IsDefined(by) {
      return named;
    }
    return by;
  }

  // Every frame of the session (TandemNpcs.Tick).
  public static func Tick(game: GameInstance) -> Void {
    let v = GetPlayer(game);
    let revive = TandemRevive.Of(game);
    if IsDefined(v) && IsDefined(revive) && (revive.IsDown() || revive.Kneeling()) {
      v.tandemHelpAt = TandemAssists.Now(game);
    }
  }

  // How far from this body the last enemy our V did its part in is (-1: gone).
  private static func DeedMetres(game: GameInstance, v: ref<PlayerPuppet>, body: ref<NPCPuppet>) -> Float {
    let other = EntityID.IsDefined(v.tandemDeedOn) ? GameInstance.FindEntityByID(game, v.tandemDeedOn) as GameObject : null;
    return IsDefined(other) ? Vector4.Distance(other.GetWorldPosition(), body.GetWorldPosition()) : -1.0;
  }

  // What BountyManager.CompleteBounty pays our V for this body (final-2.51.reds
  // 199048), but the bounty's eddies: its street cred, and the reward of its
  // rarity, worked out from the body's own level as for its killer.
  // script logic: vanilla's own table of rewards by rarity, as it is
  private static func Pay(game: GameInstance, v: ref<PlayerPuppet>, body: ref<NPCPuppet>) -> Void {
    let bounty = body.GetBounty();
    if ArraySize(bounty.m_transgressions) <= 0 {
      bounty = BountyManager.GenerateBounty(body);
    }
    if GameInstance.GetStatsSystem(game).GetStatValue(Cast<StatsObjectID>(v.GetEntityID()), gamedataStatType.HasLinkToBountySystem) > 0.0 && bounty.m_streetCredAmount > 0 {
      let cred = new ExperiencePointsEvent();
      cred.amount = bounty.m_streetCredAmount;
      cred.type = gamedataProficiencyType.StreetCred;
      cred.isDebug = false;
      v.QueueEvent(cred);
    }
    body.SetBountyAwarded(true);
    if !body.AwardsExperience() {
      return;
    }
    let reward = TDBID.None();
    switch body.GetNPCRarity() {
      case gamedataNPCRarity.Trash:
        reward = t"RPGActionRewards.NeutralizeTrashEnemy";
        break;
      case gamedataNPCRarity.Weak:
        reward = t"RPGActionRewards.NeutralizeWeakEnemy";
        break;
      case gamedataNPCRarity.Normal:
        reward = t"RPGActionRewards.NeutralizeNormalEnemy";
        break;
      case gamedataNPCRarity.Rare:
      case gamedataNPCRarity.Officer:
        reward = t"RPGActionRewards.NeutralizeRareEnemy";
        break;
      case gamedataNPCRarity.Elite:
        reward = t"RPGActionRewards.NeutralizeEliteEnemy";
        break;
      case gamedataNPCRarity.Boss:
        reward = t"RPGActionRewards.NeutralizeBossEnemy";
        break;
      default:
        return;
    }
    RPGManager.GiveReward(game, reward, Cast<StatsObjectID>(body.GetEntityID()));
  }

  // Our V sits in the car `player`'s does.
  private static func SameCar(game: GameInstance, v: ref<PlayerPuppet>, player: Uint32) -> Bool {
    let system = TandemCombat.System(game);
    let car: wref<VehicleObject>;
    if !IsDefined(system) || !VehicleComponent.GetVehicle(game, v, car) || !IsDefined(car) {
      return false;
    }
    let theirs = system.SeatedIn(player);
    return EntityID.IsDefined(theirs) && theirs == car.GetEntityID();
  }

  // `by` (0: no player) brought this body down, and the game did not pay our
  // V for it. True: our V is paid now.
  public static func Fell(game: GameInstance, body: ref<NPCPuppet>, npc: Uint32, by: Uint32, paid: Bool) -> Bool {
    let v = GetPlayer(game);
    if !IsDefined(v) || !IsDefined(body) {
      return false;
    }
    let bounty = body.GetBounty();
    let now = TandemAssists.Now(game);
    let part = TandemCombatRules.TookPart(by != 0u, paid || body.tandemPartPaid || bounty.m_awarded, TandemElsewhere.Inside(game), Vector4.Distance(v.GetWorldPosition(), body.GetWorldPosition()), body.IsBoss(), !body.IsCharacterCivilian(), body.tandemHurt, TandemAssists.Ago(now, body.tandemHurtAt), TandemAssists.Ago(now, body.tandemEffectAt), TandemAssists.SameCar(game, v, by), TandemAssists.Ago(now, body.tandemFoughtAt), TandemAssists.Ago(now, v.tandemDeedAt), TandemAssists.DeedMetres(game, v, body), TandemAssists.Ago(now, v.tandemHelpAt));
    if part == 0 {
      return false;
    }
    body.tandemPartPaid = true;
    TandemAssists.Pay(game, v, body);
    let whys = ["", s"it took \(FloatToStringPrec(body.tandemHurt, 0)) % of its health", "its effect was on it", "in the same car", "it fought beside"];
    TandemNative.Log(s"npcs: npc \(npc) brought down by player \(by): our V paid its level XP and street cred (\(whys[part]))");
    return true;
  }
}

// A kill with no hit names its killer, but the game pays it to whoever did
// the last damage the body took, seconds before as well (GameObject
// .FindAndRewardKiller reads the history of that frame first, the instigator
// only when there is none): alone that is always V. Here a takedown, a thrown
// body, a body disposed of or a kill effect of our V's just after a partner's
// shot was paid to the partner, and a partner's after ours to us (research
// combat.md §13.563).
// job thread safe: it writes scalars of the body killed (Kills)
@wrapMethod(NPCPuppet)
public func Kill(opt instigator: wref<GameObject>, opt skipNPCDeathAnim: Bool, opt disableNPCRagdoll: Bool) -> Void {
  wrappedMethod(TandemAssists.Kills(this, instigator), skipNPCDeathAnim, disableNPCRagdoll);
}

// job thread safe: as Kill
@wrapMethod(ScriptedPuppet)
public func SoftKill(opt instigator: wref<GameObject>, opt skipNPCDeathAnim: Bool, opt disableNPCRagdoll: Bool) -> Void {
  wrappedMethod(TandemAssists.Kills(this as NPCPuppet, instigator), skipNPCDeathAnim, disableNPCRagdoll);
}

// job thread safe: it only reads
@wrapMethod(ScriptedPuppet)
protected func RewardKiller(killer: wref<GameObject>, killType: gameKillType, isAnyDamageNonlethal: Bool) -> Void {
  wrappedMethod(TandemAssists.Killer(this as NPCPuppet, killer), killType, isAnyDamageNonlethal);
}
