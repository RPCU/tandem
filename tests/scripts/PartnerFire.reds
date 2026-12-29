// scripts/tandem/PartnerFire.reds outside the game: with friendly fire on,
// our gun stays up on a partner (theirs alone, and no friend otherwise),
// their hit takes the game's one-shot share at most, a shotgun's pellets
// together, what it left burning ticks, and the shot is no crime.

public abstract class VmStubsPartnerFire {
  public static func TweakDBInterface_GetFloatDefault(path: TweakDBID) -> Float {
    return 0.0;
  }

  public static func RuntimeInfo_IsClient() -> Bool {
    return false;
  }

  public static func GameObject_GetBasePS() -> ref<GameObjectPS> {
    return new ScriptedPuppetPS();
  }

  public static func SpawnableObject_Record_Tags() -> array<CName> {
    let none: array<CName>;
    return none;
  }

  public static func CachedBoolValue_GetIfNotDirty(out value: Bool) -> Bool {
    value = false;
    return true;
  }

  // Health changed for real, counted ("changed").
  public static func StatPoolsSystem_RequestChangingStatPoolValue(objID: StatsObjectID, type: gamedataStatPoolType, diff: Float, instigator: wref<GameObject>, forceChunkTransfering: Bool, perc: Bool, ignoreCustomLimit: Bool) -> Void {
    if Equals(type, gamedataStatPoolType.Health) && diff != 0.0 {
      TandemVmSetInt("changed", TandemVmGetInt("changed") + 1);
    }
  }

  public static func Attack_Record_AttackName() -> CName {
    return n"None";
  }

  // (Core's own tests have the sums: here, which shot and which kind.)
  public static func TandemFight_PartnerLeft(shot: Uint32, player: Uint32, kind: Int32, lands: Float, now: Float) -> Void {
    if kind != 0 {
      TandemVmSetInt(s"left:\(player):\(kind)", RoundF(lands));
      TandemVmSetStr("left", TandemVmGetStr("left") + s"shot \(shot) of \(player) kind \(kind);");
    }
  }

  public static func TandemFight_PartnerForget() -> Void {
    TandemVmSetInt("burns forgotten", TandemVmGetInt("burns forgotten") + 1);
  }

  public static func TandemFight_PartnerTicks(player: Uint32, kind: Int32, damage: Float, cap: Float, now: Float) -> Float {
    let key = s"left:\(player):\(kind)";
    let taken = Cast<Float>(TandemVmGetInt(key));
    let lands = MinF(damage, MaxF(cap - taken, 0.0));
    TandemVmSetInt(key, RoundF(taken + lands));
    return lands;
  }

  // combat::PartnerShots as core has it (its counts: "taken:SHOT").
  public static func TandemFight_PartnerLands(shot: Uint32, damage: Float, cap: Float, whole: Bool) -> Float {
    if cap <= 0.0 || damage <= 0.0 {
      return damage;
    }
    let most = whole ? MaxF(cap, damage) : cap;
    if shot == 0u {
      return MinF(damage, most);
    }
    let key = s"taken:\(shot)";
    let taken = Cast<Float>(TandemVmGetInt(key));
    let lands = MinF(damage, MaxF(most - taken, 0.0));
    TandemVmSetInt(key, RoundF(taken + lands));
    return lands;
  }
}

// An attack that sets on fire, and a tick of its fire.
public class VmFireRecord extends VmAttackRecord {
  public let vmLeaves: array<ref<VmLeaves>>;

  public func StatusEffects(out outList: array<wref<StatusEffectAttackData_Record>>) -> Void {
    for leaves in this.vmLeaves {
      ArrayPush(outList, leaves);
    }
  }
}

public class VmLeaves extends StatusEffectAttackData_Record {
  public let vmEffect: ref<StatusEffect_Record>;

  public func StatusEffect() -> wref<StatusEffect_Record> {
    return this.vmEffect;
  }
}

public class VmFireComputed extends VmAttackComputed {
  public let vmType: gamedataDamageType;

  public func GetAttackValue(damageType: gamedataDamageType) -> Float {
    return Equals(damageType, this.vmType) ? this.vmValues[0] : 0.0;
  }
}

public class VmPartnerSystem extends VmTandemSystem {
  public func PlayerOfPuppet(id: EntityID) -> Uint32 {
    let i = 0;
    while i < ArraySize(this.vmPuppets) {
      if this.vmPuppets[i].GetEntityID() == id {
        return this.vmPlayers[i];
      }
      i += 1;
    }
    return 0u;
  }

  public func IsForwardedHit(hit: ref<gameHitEvent>) -> Bool {
    return IsDefined(hit.tandemForwarded);
  }

  public func ForwardedSent(hit: ref<gameHitEvent>, out sent: array<Float>) -> Bool {
    if !IsDefined(hit.tandemForwarded) {
      return false;
    }
    sent = hit.tandemForwarded.values;
    return true;
  }
}

// A V of 1000 points of health.
public class VmPartnerStats extends StatsSystem {
  public func GetStatValue(objID: StatsObjectID, type: gamedataStatType) -> Float {
    return Equals(type, gamedataStatType.Health) ? 1000.0 : 0.0;
  }
}

public class VmFixedShare extends Attack_GameEffect_Record {
  public func StatusEffects(out outList: array<wref<StatusEffectAttackData_Record>>) -> Void {}

  public func HitFlags() -> array<String> {
    return ["PlayerGrenadeDamageOverride"];
  }

  public func PlayerIncomingDamageMultiplier() -> Float {
    return 1.0;
  }
}

@addMethod(PlayerPuppet)
public func VmTestLookAt(target: ref<GameObject>) -> Bool {
  this.UpdateLookAtObject(target);
  return this.IsAimingAtFriendly();
}

@addMethod(DamageSystem)
public func VmTestQuickExit(hit: ref<gameHitEvent>) -> Bool {
  this.CheckForQuickExit(hit, new CacheData());
  return hit.attackData.HasFlag(hitFlag.DealNoDamage);
}

@addMethod(PreventionSystem)
public func VmTestDamaged(target: ref<GameObject>) -> Bool {
  let damage = new PreventionDamage();
  damage.target = target;
  damage.attackTime = -1.0;
  damage.damageDealtPercent = 0.5;
  this.OnPreventionDamage(damage);
  return this.TandemActed();
}

@addMethod(TandemOutcomes)
public static func VmTestHurts(from: ref<GameObject>, target: ref<GameObject>, type: gamedataAttackType, record: ref<Attack_Record>, hack: Bool) -> Bool {
  let hit = TandemVmTestPartnerFire.Hit(target, from, type, 50.0, 0u, record);
  if hack {
    hit.attackData.AddFlag(hitFlag.QuickHack, n"test");
  }
  return TandemOutcomes.HurtsPartner(GetGameInstance(), hit);
}

public class TandemVmTestPartnerFire {
  // Our V (player 1), a partner's puppet (player 2) and a friend of the
  // game's, all friends of ours; a Hard session, one hit at most 60 %.
  public static func Scene(out player: ref<PlayerPuppet>, out partner: ref<GameObject>, out friend: ref<GameObject>) -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmPartnerStats());
    TandemVmSetInt("difficulty", EnumInt(gameDifficulty.Hard));
    TandemVmSetInt("oneShot", 60);
    TandemVmSetInt("hostsFire", 1);
    let v = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let theirs = VmScene.Npc(9902ul, t"Character.Test", new Vector4(3.0, 0.0, 0.0, 1.0));
    let ally = VmScene.Npc(9903ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    v.vmAttitude.vmTowards = EAIAttitude.AIA_Friendly;
    theirs.vmAttitude.vmTowards = EAIAttitude.AIA_Friendly;
    ally.vmAttitude.vmTowards = EAIAttitude.AIA_Friendly;
    let system = new VmPartnerSystem();
    system.m_you = 1u;
    system.m_npcs = new TandemNpcs();
    system.Puppet(2u, theirs);
    TandemVmSet("system:TandemSystem", system);
    TandemVmSet("system:PlayerDevelopmentSystem", new VmPaysNothing());
    player = v;
    partner = theirs;
    friend = ally;
  }

  // A hit on `target` from `from` of `damage`; `shot`: another V's, sent here.
  public static func Hit(target: ref<GameObject>, from: ref<GameObject>, type: gamedataAttackType, damage: Float, shot: Uint32, record: ref<Attack_Record>) -> ref<gameHitEvent> {
    let definition = new VmAttack();
    definition.vmRecord = record;
    let hit = new gameHitEvent();
    hit.target = target;
    hit.attackData = new AttackData();
    hit.attackData.SetAttackDefinition(definition);
    hit.attackData.SetInstigator(from);
    hit.attackData.SetSource(from);
    hit.attackData.SetAttackType(type);
    if Equals(type, gamedataAttackType.Effect) {
      hit.attackData.AddFlag(hitFlag.DamageOverTime, n"test");
    }
    let computed = new VmAttackComputed();
    computed.vmValues = [damage];
    hit.attackComputed = computed;
    if shot != 0u {
      hit.tandemForwarded = new TandemSentDamage();
      hit.tandemForwarded.values = [damage];
      hit.tandemForwarded.shot = shot;
    }
    return hit;
  }

  public static func Record() -> ref<VmAttackRecord> {
    let record = new VmAttackRecord();
    record.vmId = t"Attacks.Test";
    record.vmPlayerMultiplier = 1.0;
    return record;
  }

  // What of a partner's hit is left as it is dealt to our V.
  public static func Dealt(hit: ref<gameHitEvent>) -> String {
    new DamageSystem().VmTestDeal(hit);
    return VmCombat.Said(hit);
  }

  // The gun is lowered for a friend, not for a partner we may shoot; the
  // rule off, for a partner too, and at once when it changes.
  public static func TestTheGunStaysUp() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    TandemVmAssert(player.VmTestLookAt(friend), "a friend of the game's: lowered, as alone");
    TandemVmAssert(!player.VmTestLookAt(partner), "a partner: up");
    TandemVmAssert(PlayerPuppet.IsTargetFriendlyNPC(player, partner), "and a friend still: no round turns to them");
    TandemVmSetInt("hostsFire", 0);
    TandemVmAssert(player.VmTestLookAt(partner), "the host's rule off: lowered");
  }

  // Our V's swing finds a partner, no other friend; nobody else's does, and
  // none with the rule off (pair-friendly-fire, 2026-12-27: the bullets of
  // both Vs went through the partner, no hit made).
  public static func TestTheBlowFindsThem() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    TandemVmAssert(TandemPartnerFire.Finds(player, partner), "our V's on a partner");
    TandemVmAssert(!TandemPartnerFire.Finds(player, friend), "on another friend: passed by, as alone");
    TandemVmAssert(!TandemPartnerFire.Finds(partner, partner), "a partner's own copy here: its game's");
    TandemVmAssert(!TandemPartnerFire.Finds(friend, partner), "a companion's: not our V's");
    TandemVmSetInt("hostsFire", 0);
    TandemVmAssert(!TandemPartnerFire.Finds(player, partner), "the rule off");
  }

  // One hit of a late game's gun: the game's own share, never the whole V.
  public static func TestOneHit() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let record = TandemVmTestPartnerFire.Record();
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Ranged, 5000.0, 1u, record)), "600 ", "60 % of 1000");
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Ranged, 80.0, 2u, record)), "80 ", "a small one: as sent");
    // A grenade's share is the game's own for a V.
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Explosion, 700.0, 3u, new VmFixedShare())), "700 ", "a grenade: the game's own number");
  }

  // Our car runs into the one a partner rides in: the game takes its V for an
  // NPC aboard and hits it, and the car, for thousands. Told to nobody.
  public static func TestACrashIsNotOurHitOnAPartner() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let crash = TandemVmTestPartnerFire.Record();
    crash.vmId = t"Attacks.NPCCarInCollision";
    let hit = TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.ChargedWhipAttack, 6410.0, 0u, crash);
    TandemVmAssert(!TandemOutcomes.HurtsPartner(GetGameInstance(), hit), "not our V's hit on theirs");
    TandemVmAssert(TandemWheelsSync.ByCollision(hit), "nor one on their car");
    TandemVmAssert(!TandemCombat.ForwardsToPlayer(TandemVmTestPartnerFire.Hit(partner, friend, gamedataAttackType.ChargedWhipAttack, 6410.0, 0u, crash), GetGameInstance()), "an NPC's car that ran into theirs: neither");
    let shot = TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.Ranged, 80.0, 0u, TandemVmTestPartnerFire.Record());
    TandemVmAssert(TandemOutcomes.HurtsPartner(GetGameInstance(), shot) && !TandemWheelsSync.ByCollision(shot), "a shot: ours, on both");
  }

  // A shotgun's pellets take one hit's share together; the next shot its own.
  public static func TestPellets() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let record = TandemVmTestPartnerFire.Record();
    let said = "";
    for shot in [1u, 1u, 1u, 1u, 2u] {
      said += TandemVmTestPartnerFire.Dealt(TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Ranged, 250.0, shot, record));
    }
    TandemVmEqualStr(said, "250 250 100 0 250 ", "600 for the first shot, then the second's first pellet");
  }

  // What their hit left burning on our V ticks here, once: not dropped as
  // another game's, nor as a friend's. Off, or on anyone else: dropped.
  public static func TestTheBurnTicks() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let game = GetGameInstance();
    let record = TandemVmTestPartnerFire.Record();
    let damage = new DamageSystem();
    let tick = TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Effect, 12.0, 0u, record);
    TandemVmAssert(!TandemOutcomes.IsRemoteComputed(game, tick), "ours to play");
    TandemVmAssert(!damage.VmTestQuickExit(tick), "it hurts");
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(tick), "12 ", "as our game has it");
    // Our V's own burn on the partner's puppet is that V's game's.
    TandemVmAssert(!TandemOutcomes.HurtsPartner(game, TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.Effect, 12.0, 0u, record)), "none sent");
    // Another effect of theirs on ours, no tick: their game's, as before.
    TandemVmAssert(TandemOutcomes.IsRemoteComputed(game, TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Explosion, 12.0, 0u, record)), "their copy's blast");
    TandemVmSetInt("hostsFire", 0);
    TandemVmAssert(TandemOutcomes.IsRemoteComputed(game, TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Effect, 12.0, 0u, record)), "the rule off");
  }

  // A fire blast and its fire take one hit's share together (600 of 1000): on
  // 2026-12-27 one took 84 % of a healthy partner.
  public static func TestTheFireIsItsAttacks() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    TandemVmSetStr("left", "");
    let fire = new VmLeaves();
    fire.vmEffect = VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []);
    let record = new VmFireRecord();
    record.vmId = t"Attacks.Test";
    record.vmPlayerMultiplier = 1.0;
    record.vmLeaves = [fire];
    TandemVmSetInt("taken:1", 0);
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.QuickMelee, 500.0, 1u, record)), "500 ", "the blast itself");
    TandemVmEqualStr(TandemVmGetStr("left"), "shot 1 of 2 kind 1;", "its fire is that shot's");
    let said = "";
    let i = 0;
    while i < 4 {
      let tick = TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Effect, 40.0, 0u, TandemVmTestPartnerFire.Record());
      let computed = new VmFireComputed();
      computed.vmValues = [40.0];
      computed.vmType = gamedataDamageType.Thermal;
      tick.attackComputed = computed;
      said += TandemVmTestPartnerFire.Dealt(tick);
      i += 1;
    }
    TandemVmEqualStr(said, "40 40 20 0 ", "100 more for all its ticks");
    TandemVmEqualInt(TandemPartnerFire.KindOfEffect(gamedataStatusEffectType.Poisoned), 2, "poison");
    TandemVmEqualInt(TandemPartnerFire.KindOfEffect(gamedataStatusEffectType.EMP), 3, "an EMP grenade's shocks");
    TandemVmEqualInt(TandemPartnerFire.KindOfEffect(gamedataStatusEffectType.Knockdown), 0, "no damage of its own");
  }

  // An incendiary grenade's own hit takes nothing, all of it is the fire it
  // leaves: the game deals no such hit (pair-friendly-fire-rest, 2026-12-28:
  // the enemy beside the partner burnt, nothing reached the partner). Theirs
  // all the same; the fire counts as that shot's on their game.
  public static func TestAFireThatHasNoBlow() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let game = GetGameInstance();
    let fire = new VmLeaves();
    fire.vmEffect = VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []);
    let record = new VmFireRecord();
    record.vmId = t"Attacks.Test";
    record.vmPlayerMultiplier = 1.0;
    record.vmLeaves = [fire];
    let thrown = TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.Explosion, 0.0, 0u, record);
    TandemVmAssert(TandemPartnerFire.OnlyLeaves(game, thrown), "sent for its fire");
    TandemVmAssert(!TandemPartnerFire.OnlyLeaves(game, TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.Explosion, 50.0, 0u, record)), "one with a blow: dealt, sent there");
    TandemVmAssert(!TandemPartnerFire.OnlyLeaves(game, TandemVmTestPartnerFire.Hit(partner, player, gamedataAttackType.Explosion, 0.0, 0u, TandemVmTestPartnerFire.Record())), "one that leaves nothing: not sent");
    TandemVmAssert(!TandemPartnerFire.OnlyLeaves(game, TandemVmTestPartnerFire.Hit(friend, player, gamedataAttackType.Explosion, 0.0, 0u, record)), "on anyone else: the game's");
    TandemVmSetStr("left", "");
    TandemPartnerFire.Landed(game, TandemVmTestPartnerFire.Hit(player, partner, gamedataAttackType.Explosion, 0.0, 3u, record));
    TandemVmEqualStr(TandemVmGetStr("left"), "shot 3 of 2 kind 1;", "on their game: that shot's fire, under its cap");
    TandemVmSetInt("hostsFire", 0);
    TandemVmAssert(!TandemPartnerFire.OnlyLeaves(game, thrown), "the rule off");
  }

  // Shooting a partner is no act of ours the police go by; anyone else is.
  public static func TestNoCrime() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    TandemVmSetTime(100.0);
    let police = new PreventionSystem();
    TandemVmAssert(!police.VmTestDamaged(partner), "a partner");
    TandemVmAssert(police.VmTestDamaged(friend), "anyone else: our act");
  }

  // Chain lightning struck an enemy beside a partner: its next is another
  // enemy, never the partner, however near; and an arc of it that crosses
  // them on its way does nothing.
  public static func TestTheChainSkipsThem() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let threats: array<wref<Entity>> = [partner, friend];
    let left = TandemPartnerFire.NoPartners(GetGameInstance(), threats);
    TandemVmEqualInt(ArraySize(left), 1, "one left to pick");
    TandemVmAssert(left[0] == friend, "not the partner");
    let chain = new TriggerAttackOnNearbyEnemiesEffector();
    let arc = new VmAttackRecord();
    arc.vmId = t"Attacks.ChainLightning";
    chain.m_owner = player;
    chain.m_attackRecord = arc;
    chain.m_targetMaxDistance = 10.0;
    chain.m_targetHowManyEnemies = 3;
    let struck = TandemVmTestPartnerFire.Hit(friend, player, gamedataAttackType.Ranged, 50.0, 0u, TandemVmTestPartnerFire.Record());
    let next: array<ref<ScriptedPuppet>>;
    let only: array<wref<Entity>> = [partner];
    chain.GetClosestEnemies(struck, only, next);
    TandemVmEqualInt(ArraySize(next), 0, "nobody but the partner: nowhere to jump");
    TandemVmAssert(!TandemOutcomes.VmTestHurts(player, partner, gamedataAttackType.Direct, arc, false), "an arc in passing");
    TandemVmAssert(TandemOutcomes.VmTestHurts(player, partner, gamedataAttackType.Ranged, TandemVmTestPartnerFire.Record(), false), "our V's own shot: as ever");
  }

  // A quickhack that spread to a partner takes nothing of theirs; a blast,
  // whoever set it off, still reaches them.
  public static func TestNoHackSpreads() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let record = TandemVmTestPartnerFire.Record();
    TandemVmAssert(!TandemOutcomes.VmTestHurts(player, partner, gamedataAttackType.Hack, record, false), "a hack");
    TandemVmAssert(!TandemOutcomes.VmTestHurts(player, partner, gamedataAttackType.Direct, record, true), "what a hack deals");
    TandemVmAssert(TandemOutcomes.VmTestHurts(player, partner, gamedataAttackType.Explosion, record, true), "a hacked barrel's blast");
    // Those an area hack looks for around it: not the partner, then or after.
    let around: array<ref<NPCPuppet>> = [partner as NPCPuppet, friend as NPCPuppet];
    let all = TandemPartnerFire.Around(friend, around);
    TandemVmEqualInt(ArraySize(all), 2, "any other search: both");
    friend.tandemPicking = true;
    let picked = TandemPartnerFire.Around(friend, around);
    friend.tandemPicking = false;
    TandemVmEqualInt(ArraySize(picked), 1, "the partner left out");
    TandemVmAssert(picked[0] == friend, "the other one kept");
    new SpreadAreaEffector().VmTestActs(friend);
    TandemVmAssert(!friend.tandemPicking, "and the search over");
  }

  // Mantis Blades: our V leapt at an enemy and a partner stands nearest the
  // crosshair there, as the game asks for the Relic's blow at them: the enemy
  // takes it. At the partner when our V looks at them; at any other as asked.
  public static func TestTheRelicsBlowStaysOnTheEnemy() -> Void {
    let player: ref<PlayerPuppet>;
    let partner: ref<GameObject>;
    let friend: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, friend);
    let enemy = VmScene.Npc(9904ul, t"Character.Test", new Vector4(4.0, 1.0, 0.0, 1.0));
    let look = new VmLook();
    TandemVmSet("GetTargetingSystem", look);
    TandemVmSet("GetDelaySystem", new VmRelicDelay());
    let perks = GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().PlayerPerkData);
    perks.SetEntityID(GetAllBlackboardDefs().PlayerPerkData.LeapTarget, enemy.GetEntityID());
    TandemVmTestPartnerFire.Blow(player, partner as NPCPuppet, enemy, "a partner beside it: the one leapt at");
    TandemVmTestPartnerFire.Blow(player, friend as NPCPuppet, friend, "another in the way: as the game asks");
    TandemVmTestPartnerFire.Blow(player, enemy, enemy, "the enemy itself");
    look.vmSeen = partner;
    TandemVmTestPartnerFire.Blow(player, partner as NPCPuppet, partner, "looked at: aimed at");
    // Nobody leapt at: the partner is still not hit.
    look.vmSeen = null;
    perks.SetEntityID(GetAllBlackboardDefs().PlayerPerkData.LeapTarget, EntityID.FromHash(0ul));
    TandemVmTestPartnerFire.Blow(player, partner as NPCPuppet, null, "no leap to go back to: nobody");
  }

  // The game's own method asked at `asked`: whom its blow is sent to.
  private static func Blow(player: ref<PlayerPuppet>, asked: ref<NPCPuppet>, takes: ref<GameObject>, what: String) -> Void {
    TandemVmSet("relicAt", null);
    let interface = new StateGameScriptInterface();
    interface.executionOwner = player;
    let blades = new WeaponObject();
    let record = new VmBladesRecord();
    record.vmType = new VmBladesType();
    blades.VmTestIs(record);
    TandemVmSetNative(blades, "item", ToVariant(ItemID.FromTDBID(t"Items.MantisBlades")));
    interface.owner = blades;
    new MeleeStrongAttackEvents().ApplyRelicMeleewareDamageToTarget(interface, player, asked);
    TandemVmAssert(TandemVmGet("relicAt") == takes, what);
  }
}

public class VmLook extends TargetingSystem {
  public let vmSeen: ref<GameObject>;

  public func GetLookAtObject(instigator: wref<GameObject>, opt withLineOfSight: Bool, opt ignoreTransparentGeometry: Bool) -> ref<GameObject> {
    return this.vmSeen;
  }
}

// (The game's returns an assignment, which the VM does not run.)
@replaceMethod(MeleeTransition)
protected final static func GetWeaponType(const scriptInterface: ref<StateGameScriptInterface>) -> gamedataItemType {
  return gamedataItemType.Cyb_MantisBlades;
}

@addMethod(WeaponObject)
public func VmTestIs(record: ref<WeaponItem_Record>) -> Void {
  this.m_weaponRecord = record;
}

// Mantis Blades, as the game reads what is in V's hands.
public class VmBladesRecord extends WeaponItem_Record {
  public let vmType: ref<VmBladesType>;

  public func ItemType() -> wref<ItemType_Record> {
    return this.vmType;
  }
}

public class VmBladesType extends ItemType_Record {
  public func Type() -> gamedataItemType {
    return gamedataItemType.Cyb_MantisBlades;
  }
}

// Whom an event is sent to later ("relicAt").
public class VmRelicDelay extends DelaySystem {
  public func DelayEvent(entity: wref<Entity>, eventToDelay: ref<Event>, timeToDelay: Float, opt isAffectedByTimeDilation: Bool) -> DelayID {
    let none: DelayID;
    TandemVmSet("relicAt", entity);
    return none;
  }
}

@addMethod(SpreadAreaEffector)
public func VmTestActs(owner: ref<GameObject>) -> Void {
  this.ActionOn(owner);
}
