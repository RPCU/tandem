// scripts/tandem/Combat.reds outside the game: a hit another game computed,
// on our V (TandemCombat.CapForwarded): what it reads of the hit (the sent
// values, the record, a stand-in, the weapon) and what core's rule
// (TandemCombatRules, core/src/combat.cpp) makes of it; and which weak spot
// another V's fire takes (TandemWeakSpots.Pick).

public abstract class VmStubsCombat {
  // scaling::IsEnemyHit as core has it.
  public static func TandemCombatRules_IsEnemyHit(by: Int32, hostile: Bool, scripted: Bool) -> Bool {
    return hostile && !scripted && by >= 2 && by <= 4;
  }

  // scaling::EnemyHitTimes as core has it.
  public static func TandemCombatRules_EnemyHitTimes(times: Float, damage: Float, weapon: Bool, oneShot: Float) -> Float {
    TandemVmSetStr("times", s"\(times) \(damage) \(weapon) \(oneShot)");
    return weapon || times <= 1.0 || damage <= 0.0 ? times : MaxF(1.0, MinF(times, oneShot / damage));
  }

  // combat::Allowance, CapForwarded and PickSpot as core has them.
  public static func TandemCombatRules_Allowance(prevention: Float, recordMultiplier: Float) -> Float {
    return MaxF(prevention, 1.0) * MaxF(recordMultiplier, 1.0);
  }

  public static func TandemCombatRules_CapForwarded(values: array<Float>, sent: array<Float>, standIn: Bool, allowance: Float, oneShotCap: Float) -> array<Float> {
    TandemVmSetStr("cap", s"standIn \(standIn) allowance \(allowance) oneShot \(oneShotCap)");
    let out: array<Float>;
    let total = 0.0;
    let i = 0;
    while i < ArraySize(values) {
      let said = i < ArraySize(sent) ? sent[i] : 0.0;
      let most = said > 0.0 ? MaxF(said * allowance * 1.01, 1.0) : 0.0;
      let value = standIn ? said : MinF(values[i], most);
      ArrayPush(out, value);
      total += value;
      i += 1;
    }
    if oneShotCap > 0.0 && total > oneShotCap {
      let share = oneShotCap / total;
      i = 0;
      while i < ArraySize(out) {
        out[i] *= share;
        i += 1;
      }
    }
    return out;
  }

  public static func TandemCombatRules_StartForwarded(values: array<Float>, sent: array<Float>) -> array<Float> {
    let ours = 0.0;
    let theirs = 0.0;
    for value in values {
      ours += value;
    }
    for value in sent {
      theirs += value;
    }
    if ours > 0.0 || theirs <= 0.0 {
      return values;
    }
    let out: array<Float>;
    let i = 0;
    while i < Max(ArraySize(values), ArraySize(sent)) {
      ArrayPush(out, i < ArraySize(sent) ? sent[i] : 0.0);
      i += 1;
    }
    return out;
  }

  public static func TandemCombatRules_PickSpot(index: Int32, matches: array<Bool>, dead: array<Bool>) -> Int32 {
    TandemVmSetStr("pick", s"\(index) \(ArraySize(matches))");
    if index >= 0 && index < ArraySize(matches) && matches[index] {
      return index;
    }
    let i = 0;
    while i < ArraySize(matches) {
      if matches[i] && !dead[i] {
        return i;
      }
      i += 1;
    }
    return -1;
  }

  public static func TandemCombatRules_ShotAim(named: Bool, combatTarget: Bool, point: Bool, distance: Float) -> Int32 {
    if named {
      return 1;
    }
    return combatTarget && point && distance >= 0.0 && distance <= 3.0 ? 2 : 0;
  }

  // A float constant of TweakDB: its default (the scene's stats are 0, so
  // the one-shot cap, a share of the max health, is none). Of the package
  // "Vm" (Shots.reds' target): its two cover multipliers.
  public static func TweakDBInterface_GetFloat(path: TweakDBID, defaultValue: Float) -> Float {
    if path == TDBID.Create("Vm.coverVsSmartWeaponsMultiplier") {
      return 0.5;
    }
    if path == TDBID.Create("Vm.coverVsNormalWeaponsMultiplier") {
      return 0.25;
    }
    // The game's one-shot share for a Hard session: TandemVmSetInt("oneShot", percent).
    if path == t"Constants.DamageSystem.maxPercentDamagePerHitHard" {
      return Cast<Float>(TandemVmGetInt("oneShot"));
    }
    return defaultValue;
  }

  // TandemVmSetInt("difficulty", N): the session's gameDifficulty.
  public static func StatsDataSystem_GetDifficulty() -> gameDifficulty {
    return IntEnum<gameDifficulty>(TandemVmGetInt("difficulty"));
  }
}

// What the hit computed, per damage type (gameAttackComputed's natives).
public class VmAttackComputed extends gameAttackComputed {
  public let vmValues: array<Float>;

  public func GetAttackValues() -> array<Float> {
    return this.vmValues;
  }

  public func SetAttackValues(attackValues: array<Float>) -> Void {
    this.vmValues = attackValues;
  }

  public func MultAttackValue(val: Float, opt damageType: gamedataDamageType) -> Void {
    let i = 0;
    while i < ArraySize(this.vmValues) {
      this.vmValues[i] *= val;
      i += 1;
    }
  }

  // All of it physical.
  public func GetAttackValue(damageType: gamedataDamageType) -> Float {
    return Equals(damageType, gamedataDamageType.Physical) ? this.GetTotalAttackValue(gamedataStatPoolType.Health) : 0.0;
  }

  public func GetTotalAttackValue(statPoolType: gamedataStatPoolType) -> Float {
    let total = 0.0;
    for value in this.vmValues {
      total += value;
    }
    return total;
  }

  public func Said() -> String {
    let out = "";
    for value in this.vmValues {
      out += s"\(value) ";
    }
    return out;
  }
}

public class VmAttackRecord extends Attack_Record {
  public let vmId: TweakDBID;
  public let vmPlayerMultiplier: Float;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }

  public func PlayerIncomingDamageMultiplier() -> Float {
    return this.vmPlayerMultiplier;
  }

  // It leaves nothing.
  public func StatusEffects(out outList: array<wref<StatusEffectAttackData_Record>>) -> Void {}
}

public class VmAttack extends IAttack {
  public let vmRecord: ref<Attack_Record>;

  public func GetRecord() -> wref<Attack_Record> {
    return this.vmRecord;
  }
}

// The host's NPC hits our V: the values it sent (TandemNpcs.ForwardedSent).
public class VmForwarding extends VmTandemSystem {
  public let vmSent: array<Float>;

  public func ForwardedSent(hit: ref<gameHitEvent>, out sent: array<Float>) -> Bool {
    sent = this.vmSent;
    return ArraySize(this.vmSent) > 0;
  }
}

public abstract class VmCombat {
  // A forwarded hit on our V of `values` per type, by an attack of `record`
  // (its multiplier for players), the host having sent `sent`.
  public static func Hit(record: TweakDBID, multiplier: Float, values: array<Float>, sent: array<Float>) -> ref<gameHitEvent> {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = new VmForwarding();
    system.vmSent = sent;
    TandemVmSet("system:TandemSystem", system);
    let attack = new VmAttackRecord();
    attack.vmId = record;
    attack.vmPlayerMultiplier = multiplier;
    let definition = new VmAttack();
    definition.vmRecord = attack;
    let hit = new gameHitEvent();
    hit.target = player;
    hit.attackData = new AttackData();
    hit.attackData.SetAttackDefinition(definition);
    let computed = new VmAttackComputed();
    computed.vmValues = values;
    hit.attackComputed = computed;
    return hit;
  }

  public static func Said(hit: ref<gameHitEvent>) -> String {
    return (hit.attackComputed as VmAttackComputed).Said();
  }
}

public class TandemVmTestCombatCap {
  // The attack's own record: each type at most what was sent, 1 % over;
  // our armour's lower value kept. Normal difficulty: no one-shot cap.
  public static func TestOwnRecord() -> Void {
    let hit = VmCombat.Hit(t"Attacks.Test", 1.0, [8.0, 30.0], [10.0, 20.0]);
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(TandemVmGetStr("cap"), "standIn false allowance 1 oneShot 0", "what the rule was asked");
    TandemVmEqualStr(VmCombat.Said(hit), "8 20.2 ", "capped per type");
  }

  // A stand-in record (Attacks.ForwardPush): the sender's values are the
  // hit, its own multiplier for players never read.
  public static func TestStandIn() -> Void {
    let hit = VmCombat.Hit(t"Attacks.ForwardPush", 3.0, [392.96], [10.0]);
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(TandemVmGetStr("cap"), "standIn true allowance 1 oneShot 0", "a stand-in: no multiplier");
    TandemVmEqualStr(VmCombat.Said(hit), "10 ", "the sender's word");
  }

  // The record's multiplier for players lets more through.
  public static func TestRecordMultiplier() -> Void {
    let hit = VmCombat.Hit(t"Attacks.Test", 2.0, [30.0], [10.0]);
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(TandemVmGetStr("cap"), "standIn false allowance 2 oneShot 0", "the record's multiplier");
    TandemVmEqualStr(VmCombat.Said(hit), "20.2 ", "twice what was sent, 1 % over");
  }

  // Nothing sent (not a forwarded hit): left as our game computed it.
  public static func TestNotForwarded() -> Void {
    let hit = VmCombat.Hit(t"Attacks.Test", 1.0, [30.0], []);
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(TandemVmGetStr("cap"), "", "the rule not asked");
    TandemVmEqualStr(VmCombat.Said(hit), "30 ", "unchanged");
  }
}

@addMethod(TandemOutcomes)
public func VmTestFollowDamage(now: Float) -> Float {
  this.FollowEnemyDamage(now);
  return this.EnemyDamage();
}

// Enemy damage (scripts/tandem/EnemyDamage.reds): the number the hits read,
// through a session's life, and the cap of a hit another game sent.
public class TandemVmTestEnemyDamage {
  private static func Players(count: Int32) -> Void {
    let session = VmSession.Get();
    session.status.players = count;
  }

  // The host's rule once somebody is with us; its change during a fight,
  // from the next look; the others gone (the connection lost), or the
  // session over: a solo game's.
  public static func TestFollows() -> Void {
    TandemVmSetStr("enemyDamage", "2.00");
    let outcomes = new TandemOutcomes();
    TandemVmAssert(AbsF(outcomes.EnemyDamage() - 1.0) < 0.001, "before anything is known");
    TandemVmTestEnemyDamage.Players(1);
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(10.0) - 1.0) < 0.001, "alone");
    TandemVmTestEnemyDamage.Players(2);
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(10.1) - 1.0) < 0.001, "looked at four times a second");
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(10.3) - 2.0) < 0.001, "with a partner");
    TandemVmSetStr("enemyDamage", "1.50");
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(10.6) - 1.5) < 0.001, "the host changed it");
    TandemVmTestEnemyDamage.Players(1);
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(10.9) - 1.0) < 0.001, "the partner lost");
    TandemVmTestEnemyDamage.Players(2);
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(11.2) - 1.5) < 0.001, "back");
    // A save loaded in the session: the world's clock behind.
    TandemVmSetStr("enemyDamage", "2.00");
    TandemVmAssert(AbsF(outcomes.VmTestFollowDamage(3.0) - 2.0) < 0.001, "the clock went back: looked at");
    outcomes.End();
    TandemVmAssert(AbsF(outcomes.EnemyDamage() - 1.0) < 0.001, "the session over");
  }

  // The cap of a sent hit is multiplied as the hit was: neither cut back to
  // what was sent, nor multiplied twice. One not multiplied: as it was.
  public static func TestSentCap() -> Void {
    let hit = VmCombat.Hit(t"Attacks.Test", 1.0, [16.0], [10.0]);
    hit.tandemDamage = 2.0;
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(VmCombat.Said(hit), "16 ", "8 left of 10 by our armour, twice");
    hit = VmCombat.Hit(t"Attacks.Test", 1.0, [60.0], [10.0]);
    hit.tandemDamage = 2.0;
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(VmCombat.Said(hit), "20.2 ", "at most twice what was sent");
    hit = VmCombat.Hit(t"Attacks.Test", 1.0, [60.0], [10.0]);
    TandemCombat.CapForwarded(GetGameInstance(), hit);
    TandemVmEqualStr(VmCombat.Said(hit), "10.1 ", "not multiplied: what was sent");
  }

  // Who struck, a row of the table each (docs/architecture/combat.md,
  // "Enemy damage"): `towards` is the attacker's attitude to the V.
  private static func Struck(from: ref<GameObject>, source: ref<GameObject>, weapon: ref<WeaponObject>, scripted: Bool) -> Bool {
    let hit = VmCombat.Hit(t"Attacks.Test", 1.0, [10.0], []);
    hit.attackData.SetInstigator(from);
    hit.attackData.SetSource(source);
    hit.attackData.SetWeapon(weapon);
    return TandemEnemyDamage.Struck(GetGameInstance(), hit, scripted);
  }

  private static func Npc(towards: EAIAttitude) -> ref<VmNpc> {
    let npc = new VmNpc();
    npc.vmAttitude = new VmAttitude();
    npc.vmAttitude.vmTowards = towards;
    return npc;
  }

  // An NPC's shot: an enemy's when it is hostile to that V; a neutral's and
  // a friend's are not; nothing within a scripted scene is.
  public static func TestNpcStrikes() -> Void {
    let gun = new WeaponObject();
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, enemy, gun, false), "an enemy's shot");
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(enemy, enemy, gun, true), "the story's");
    let neutral = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Neutral);
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(neutral, neutral, gun, false), "a neutral's");
    let friend = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Friendly);
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(friend, friend, gun, false), "a friend's");
  }

  // An enemy's grenade names no weapon: its thrower or itself is its source.
  public static func TestGrenade() -> Void {
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, enemy, null, false), "its thrower as the source");
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, new ItemObject(), null, false), "itself as the source");
  }

  public static func TestRocket() -> Void {
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, new ItemObject(), new WeaponObject(), false), "with its launcher");
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, new ItemObject(), null, false), "with no weapon named");
  }

  // The gun of an enemy's car names its weapon, the car its source.
  public static func TestMountedGun() -> Void {
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(TandemVmTestEnemyDamage.Struck(enemy, new VmCar(), new WeaponObject(), false), "an enemy's");
    let neutral = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Neutral);
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(neutral, new VmCar(), new WeaponObject(), false), "a neutral's");
  }

  // A barrel or a car an enemy blew up is nobody's.
  public static func TestBarrel() -> Void {
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(enemy, new VmDevice(), null, false), "a barrel an enemy shot");
  }

  public static func TestCarBlownUp() -> Void {
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(enemy, new VmCar(), null, false), "a car an enemy blew up");
    let car = new VmCar();
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(car, car, null, false), "one with no known culprit names itself");
  }

  // Our own V's (a car that runs it over names it too), nobody's (a fall).
  public static func TestOwnAndNobody() -> Void {
    TandemVmAssert(!TandemVmTestEnemyDamage.Struck(null, null, null, false), "a fall");
    let hit = VmCombat.Hit(t"Attacks.CarHitPlayer", 1.0, [10.0], []);
    hit.attackData.SetInstigator(hit.target);
    hit.attackData.SetSource(hit.target);
    TandemVmAssert(!TandemEnemyDamage.Struck(GetGameInstance(), hit, false), "a car running V over, our own blast");
    let enemy = TandemVmTestEnemyDamage.Npc(EAIAttitude.AIA_Hostile);
    hit = VmCombat.Hit(t"Attacks.VehicleCollision", 1.0, [10.0], []);
    hit.attackData.SetInstigator(enemy);
    hit.attackData.SetSource(enemy);
    TandemVmAssert(!TandemEnemyDamage.Struck(GetGameInstance(), hit, false), "a car's knock, whoever drives");
    hit = VmCombat.Hit(t"Attacks.Test", 1.0, [10.0], []);
    hit.attackData.SetInstigator(new VmPlayer());
    TandemVmAssert(!TandemEnemyDamage.Struck(GetGameInstance(), hit, false), "a V's");
  }
}

public class TandemVmTestWeakSpotStand {
  // npcs-weakspot's stand: 3 m off, on the side asked for, facing the boss.
  public static func TestSides() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    let boss = VmScene.Npc(2ul, t"Character.Test", new Vector4(0.0, 0.0, 5.0, 1.0));
    TandemWeakSpots.Test(GetGameInstance(), boss, 40.0, "behind");
    let at = player.GetWorldPosition();
    TandemVmAssert(AbsF(at.X) < 0.01 && AbsF(at.Y + 3.0) < 0.01 && AbsF(at.Z - 5.0) < 0.01, s"behind: \(at.X) \(at.Y) \(at.Z)");
    TandemWeakSpots.Test(GetGameInstance(), boss, 40.0, "front");
    at = player.GetWorldPosition();
    TandemVmAssert(AbsF(at.X) < 0.01 && AbsF(at.Y - 3.0) < 0.01, s"front: \(at.X) \(at.Y)");
  }
}

// A boss's stats: invulnerable while TandemVmSetInt("immune", 1).
public class VmImmuneStats extends StatsSystem {
  public func GetStatValue(objID: StatsObjectID, type: gamedataStatType) -> Float {
    return Equals(type, gamedataStatType.IsInvulnerable) ? Cast<Float>(TandemVmGetInt("immune")) : 100.0;
  }
}

// Our V's hit on a boss's proxy between two of its phases (boss-220905,
// 2026-12-23: 11.8 shown and paid on the partner's screen, "deals no damage
// here" on the owner's).
public class TandemVmTestImmuneBoss {
  public static func TestNothingShown() -> Void {
    let scene = VmAnger.Scene();
    TandemVmSet("GetStatsSystem", new VmImmuneStats());
    let system = TandemSystem.Of(GetGameInstance());
    system.m_you = 1u;
    system.m_npcs = new TandemNpcs();
    let proxy = system.m_npcs.VmTestProxy(30u, scene.gang[0].GetEntityID());
    let damage = new DamageSystem();
    let hit = VmAnger.Hit(scene.bodies[0], scene.gang[0]);
    // Its phase over there before our copy's (or a copy alone invulnerable):
    // shown.
    TandemVmSetInt("immune", 1);
    TandemVmTestImmuneBoss.Deal(damage, hit, 1, "our copy's own word is not its owner's");
    // Immortal only: it loses health, shown.
    proxy.protect = true;
    TandemVmSetInt("immune", 0);
    TandemVmTestImmuneBoss.Deal(damage, hit, 1, "immortal: its health falls");
    TandemVmSetInt("immune", 1);
    TandemVmTestImmuneBoss.Deal(damage, hit, 0, "invulnerable: no damage number, no hit marker");
  }

  private static func Deal(damage: ref<DamageSystem>, hit: ref<gameHitEvent>, shown: Int32, what: String) -> Void {
    let ours = hit.attackData.GetInstigator();
    let before = ArraySize(TandemVmQueued(ours));
    damage.VmTestDeal(hit);
    TandemVmEqualInt(ArraySize(TandemVmQueued(ours)) - before, shown, what);
  }
}

public class VmActingEffect extends StatusEffect_Record {
  public let vmId: TweakDBID;
  public let vmActs: ref<StatusEffectAIData_Record>;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }

  public func AIData() -> wref<StatusEffectAIData_Record> {
    return this.vmActs;
  }
}

// What of our effects on a proxy its owner is told (TandemCombat
// .ForwardsEffect).
public class TandemVmTestEffectsAgain {
  private static func Told(body: ref<NPCPuppet>, effect: TweakDBID, acts: Bool, fresh: Bool, now: Float) -> Bool {
    TandemVmSetTime(now);
    let record = new VmActingEffect();
    record.vmId = effect;
    record.vmActs = acts ? new StatusEffectAIData_Record() : null;
    let evt = new ApplyStatusEffectEvent();
    evt.staticData = record;
    evt.isNewApplication = fresh;
    return TandemCombat.ForwardsEffect(body, evt);
  }

  public static func TestSecondStun() -> Void {
    VmScene.Reset();
    let body = VmScene.Npc(9701ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    let stun = t"BaseStatusEffect.VmStun";
    TandemVmAssert(TandemVmTestEffectsAgain.Told(body, stun, true, true, 10.0), "the first");
    TandemVmAssert(!TandemVmTestEffectsAgain.Told(body, stun, true, false, 10.2), "a burst's next bullet");
    TandemVmAssert(TandemVmTestEffectsAgain.Told(body, stun, true, false, 13.0), "a second grenade: its time starts again");
    TandemVmAssert(!TandemVmTestEffectsAgain.Told(body, stun, true, false, 13.4), "and its burst");
    TandemVmAssert(!TandemVmTestEffectsAgain.Told(body, t"BaseStatusEffect.VmMark", false, false, 20.0), "a mark that changes nothing it does");
    TandemVmAssert(TandemVmTestEffectsAgain.Told(body, stun, true, true, 20.1), "a new one");
  }
}
