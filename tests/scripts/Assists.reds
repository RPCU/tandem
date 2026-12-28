// scripts/tandem/Assists.reds outside the game: who else is paid for an
// enemy a player brought down, on a guest's game (npc 30 a proxy) and for the
// NPCs our game runs; core's rule (combat::TookPartIn) as core has it.

public abstract class VmStubsAssists {
  // A body of 100 points of health.
  public static func StatPoolsSystem_ToPoints(objID: StatsObjectID, type: gamedataStatPoolType, perc: Float) -> Float {
    return perc;
  }

  public static func TandemCombatRules_TookPart(byPlayer: Bool, paid: Bool, elsewhere: Bool, metres: Float, boss: Bool, fighter: Bool, share: Float, hurtAgo: Float, effectAgo: Float, sameCar: Bool, foughtAgo: Float, deedAgo: Float, deedMetres: Float, helpAgo: Float) -> Int32 {
    if !byPlayer || paid || elsewhere || metres > 100.0 {
      return 0;
    }
    if share >= (boss ? 5.0 : 10.0) && hurtAgo >= 0.0 && hurtAgo <= 120.0 {
      return 1;
    }
    if effectAgo >= 0.0 && effectAgo <= 60.0 {
      return 2;
    }
    if sameCar {
      return 3;
    }
    if !fighter || metres > 50.0 {
      return 0;
    }
    if helpAgo >= 0.0 && helpAgo <= 10.0 && foughtAgo >= 0.0 && foughtAgo <= 120.0 {
      return 4;
    }
    return foughtAgo >= 0.0 && foughtAgo <= 10.0 && deedAgo >= 0.0 && deedAgo <= 20.0 && deedMetres >= 0.0 && deedMetres <= 30.0 ? 4 : 0;
  }

  public static func TandemCombatRules_PartShare(boss: Bool) -> Float {
    return boss ? 5.0 : 10.0;
  }

  public static func TandemNpcRules_EffectIsHit(debuff: Bool, covert: Bool) -> Bool {
    return debuff && !covert;
  }
}

// The game's reward for a kill: which, and whose level it is worth (the
// enemy's own stats, as for its killer).
@replaceMethod(RPGManager)
public final static func GiveReward(gi: GameInstance, rewardID: TweakDBID, opt target: StatsObjectID, opt moneyMultiplier: Float) -> Void {
  TandemVmSetInt("rewards", TandemVmGetInt("rewards") + 1);
  TandemVmSetInt("reward unscaled", StrLen(TandemVmGetStr("forgotScale")));
  TandemVmSetStr("reward", s"\(rewardID == t"RPGActionRewards.NeutralizeNormalEnemy") \(Equals(target, Cast<StatsObjectID>(EntityID.FromHash(9511ul))))");
}

@replaceMethod(BountyManager)
public final static func GenerateBounty(target: wref<NPCPuppet>) -> Bounty {
  let bounty: Bounty;
  bounty.m_streetCredAmount = 7;
  bounty.m_moneyAmount = 500;
  return bounty;
}

public class VmTagged extends StatusEffect_Record {
  public let vmTags: array<CName>;

  public func GameplayTagsContains(item: CName) -> Bool {
    return ArrayContains(this.vmTags, item);
  }
}

@addMethod(TandemNpcs)
public func VmTestDies(npc: Uint32) -> Void {
  let known = this.FindNpc(npc);
  this.Died(known, GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet, GetPlayer(this.m_game));
  this.PayFallen();
}

// Whose kill the NPC our game runs under this number is, as it says it.
@addMethod(TandemNpcs)
public func VmTestWhose(npc: Uint32) -> Uint32 {
  let known = this.FindNpc(npc);
  return this.KillerOf(GameInstance.FindEntityByID(this.m_game, known.id) as ScriptedPuppet, known, GetPlayer(this.m_game));
}

@addMethod(TandemNpcs)
public func VmTestAt(now: Float) -> Void {
  this.m_now = now;
  this.m_you = 1u;
}

public class TandemVmTestAssists {
  private static func Scene() -> ref<VmAnger> {
    let scene = VmAnger.Scene();
    TandemVmSetInt("started", 1);
    TandemVmSetInt("rewards", 0);
    let system = TandemSystem.Of(GetGameInstance());
    system.m_you = 1u;
    system.m_npcs = new TandemNpcs();
    system.m_npcs.Start(GetGameInstance());
    TandemVmSet("system:PlayerDevelopmentSystem", new VmPaysNothing());
    system.m_npcs.VmTestProxy(30u, scene.gang[0].GetEntityID());
    for body in scene.gang {
      (body as VmNpc).vmRarity = gamedataNPCRarity.Normal;
    }
    TandemVmSet("GetStatsSystem", new VmOnes());
    TandemVmSetTime(100.0);
    return scene;
  }

  private static func Fell(body: ref<NPCPuppet>, by: Uint32) -> Bool {
    return TandemAssists.Fell(GetGameInstance(), body, 30u, by, false);
  }

  // Our hits took enough of it: paid, once; a stray bullet, or nobody's
  // kill: not.
  public static func TestHurt() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let enemy = scene.gang[0];
    TandemAssists.Hurt(enemy, 4.0);
    TandemVmAssert(!TandemVmTestAssists.Fell(enemy, 2u), "a stray bullet");
    TandemAssists.Hurt(enemy, 6.0);
    TandemVmAssert(!TandemVmTestAssists.Fell(enemy, 0u), "no player's kill");
    TandemVmAssert(TandemVmTestAssists.Fell(enemy, 2u), "a tenth of its health");
    TandemVmAssert(!TandemVmTestAssists.Fell(enemy, 2u), "a defeat, then a kill: once");
    TandemVmEqualInt(TandemVmGetInt("rewards"), 1, "paid once");
    TandemVmEqualStr(TandemVmGetStr("reward"), "true true", "its rarity's, by its own level");
    let cred = 0;
    for evt in TandemVmQueued(scene.bodies[0]) {
      let points = evt as ExperiencePointsEvent;
      cred += IsDefined(points) ? points.amount : 0;
    }
    TandemVmEqualInt(cred, 7, "and its street cred");
    TandemVmSetInt("started", 0);
  }

  // A burst on one of ours before its health falls: no more than it has.
  public static func TestShareOfABurst() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let enemy = scene.gang[1];
    let taken = 0.0;
    let i = 0;
    while i < 8 {
      taken += TandemCombat.ShareTaken(GetGameInstance(), enemy, 1000000.0);
      i += 1;
    }
    TandemVmAssert(taken > 0.0 && taken <= 100.0, s"\(taken) %");
    TandemVmSetInt("started", 0);
  }

  // A netrunner's hack is a part, a ping is none.
  public static func TestHacked() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let evt = new ApplyStatusEffectEvent();
    let record = new VmTagged();
    record.vmTags = [n"Debuff", n"CovertQuickhacked"];
    evt.staticData = record;
    evt.instigatorEntityID = scene.bodies[0].GetEntityID();
    TandemAssists.Put(scene.gang[0], evt);
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "a ping");
    record.vmTags = [n"Debuff"];
    evt.instigatorEntityID = scene.bodies[1].GetEntityID();
    TandemAssists.Put(scene.gang[0], evt);
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "a partner's hack");
    evt.instigatorEntityID = scene.bodies[0].GetEntityID();
    TandemAssists.Put(scene.gang[0], evt);
    TandemVmAssert(TandemVmTestAssists.Fell(scene.gang[0], 2u), "ours");
    TandemVmSetInt("started", 0);
  }

  // Beside: it fought our V too, which did its part in another one close to
  // it; not idle, nor by a stray bullet, nor far off.
  public static func TestBeside() -> Void {
    let scene = TandemVmTestAssists.Scene();
    TandemAssists.Fights(scene.gang[0]);
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "standing by");
    TandemAssists.Hurt(scene.gang[1], 9.0);
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "a stray bullet at another");
    TandemAssists.Hurt(scene.gang[1], 1.0);
    TandemVmPlace(scene.gang[1], scene.gang[1].GetEntityID(), new Vector4(60.0, 0.0, 0.0, 1.0), 0.0);
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "another fight");
    TandemVmPlace(scene.gang[1], scene.gang[1].GetEntityID(), new Vector4(14.0, 0.0, 0.0, 1.0), 0.0);
    scene.gang[0].tandemFoughtAt = 0.0;
    TandemVmAssert(!TandemVmTestAssists.Fell(scene.gang[0], 2u), "one that never fought us");
    TandemAssists.Fights(scene.gang[0]);
    TandemVmAssert(TandemVmTestAssists.Fell(scene.gang[0], 2u), "the same fight");
    TandemVmSetInt("started", 0);
  }

  // The partner defeats the proxy, says it twice.
  public static func TestDefeatSaidTwice() -> Void {
    let scene = TandemVmTestAssists.Scene();
    TandemAssists.Hurt(scene.gang[0], 50.0);
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    npcs.DefeatCredit(30u, 2u);
    npcs.DefeatCredit(30u, 2u);
    TandemVmEqualInt(TandemVmGetInt("rewards"), 1, "once");
    TandemVmAssert(npcs.ProxyOf(30u).rewarded, "none for its next end");
    TandemVmSetInt("started", 0);
  }

  // The game keeps the damage of the last frame it took any, and pays the kill
  // to whose that was: a kill with no hit (a takedown, a thrown body, a kill
  // effect) went to whoever had shot it last, whenever that was
  // (combat-shared-xp, 2026-12-27: our V's to the partner, unpaid). (The
  // game's own Kill and RewardKiller call their super, which the VM sends back
  // to the wrap: what the wraps call is run here.)
  public static func TestAKillWithNoHit() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    npcs.VmTestAt(100.0);
    npcs.NoteActor(31u, 2u);
    npcs.VmTestAt(100.3);
    TandemAssists.Kills(enemy, scene.bodies[0]);
    // The game would name the partner, by its shot.
    let named = TandemAssists.Killer(enemy, scene.bodies[1]);
    TandemVmAssert(named == scene.bodies[0], "the game pays our V, who killed it");
    enemy.SetKiller(named);
    TandemVmEqualInt(Cast<Int32>(npcs.VmTestWhose(31u)), 1, "and so do we");
    TandemVmSetInt("started", 0);
  }

  // The same the other way: a partner's takedown just after our V's shot.
  public static func TestAPartnersKillWithNoHit() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    npcs.VmTestAt(100.0);
    npcs.NoteOwnHit(enemy.GetEntityID());
    npcs.VmTestAt(100.3);
    npcs.NoteActor(31u, 2u);
    TandemAssists.Kills(enemy, scene.bodies[1]);
    let named = TandemAssists.Killer(enemy, scene.bodies[0]);
    TandemVmAssert(named == scene.bodies[1], "the game pays our V nothing");
    enemy.SetKiller(named);
    TandemVmEqualInt(Cast<Int32>(npcs.VmTestWhose(31u)), 2, "theirs");
    TandemVmSetInt("started", 0);
  }

  // A partner's takedown, run here with its puppet: the game's effect kills in
  // our V's name, in the frame the partner was noted (takedowns-host,
  // 2026-12-27: "killer: player 1", and our V the crime). It is theirs, for
  // the game too; let go, a kill of ours is ours again.
  public static func TestAPartnersTakedownTheGameGivesOurV() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    npcs.VmTestAt(100.0);
    npcs.NoteActor(31u, 2u);
    TandemAssists.Taken(enemy, scene.bodies[1]);
    TandemVmAssert(TandemAssists.Kills(enemy, scene.bodies[0]) == scene.bodies[1], "the game is told the partner");
    TandemVmAssert(TandemAssists.Killer(enemy, scene.bodies[0]) == scene.bodies[1], "and pays our V nothing");
    // Even named our V, it is no hit of ours.
    enemy.SetKiller(scene.bodies[0]);
    TandemVmEqualInt(Cast<Int32>(npcs.VmTestWhose(31u)), 2, "the partner's kill");
    TandemAssists.Taken(enemy, null);
    TandemVmAssert(TandemAssists.Kills(enemy, scene.bodies[0]) == scene.bodies[0], "let go: ours");
    TandemVmEqualInt(Cast<Int32>(npcs.VmTestWhose(31u)), 1, "ours, said too");
    TandemVmSetInt("started", 0);
  }

  // A death by a hit is its hit's, as the game has it, whoever is named: our
  // hit then the partner's killing one is the partner's. Nor does a kill that
  // did not take (a second heart), a kill by nobody or by another NPC say
  // whose the death is later on.
  public static func TestAHitThatKills() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    TandemAssists.Kills(enemy, null);
    TandemAssists.Kills(enemy, scene.gang[0]);
    TandemVmAssert(TandemAssists.Killer(enemy, scene.bodies[1]) == scene.bodies[1], "nobody's kill, an NPC's");
    TandemAssists.Kills(enemy, scene.bodies[0]);
    TandemVmSetTime(110.0);
    npcs.VmTestAt(110.0);
    npcs.NoteActor(31u, 2u);
    let named = TandemAssists.Killer(enemy, scene.bodies[1]);
    TandemVmAssert(named == scene.bodies[1], "whose hit it was");
    // The strike's death the game names our V for.
    enemy.SetKiller(scene.bodies[0]);
    TandemVmEqualInt(Cast<Int32>(npcs.VmTestWhose(31u)), 2, "the partner's");
    TandemVmSetInt("started", 0);
  }

  // Our tick can see the death before the game has named and paid its killer
  // (combat-shared-xp, 2026-12-28: npc 715, our V's own kill, paid 14 and 12):
  // we wait for the game, the enemy scaled until it has paid.
  public static func TestTheGamePaysItsKillerFirst() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    npcs.VmTestAt(100.0);
    npcs.NoteOwnHit(enemy.GetEntityID());
    TandemAssists.Hurt(enemy, 53.0);
    TandemVmSetStr("forgotScale", "");
    npcs.VmTestDies(31u);
    TandemVmEqualInt(TandemVmGetInt("rewards"), 0, "nobody named yet: not paid as a helper");
    TandemVmEqualStr(TandemVmGetStr("forgotScale"), "", "nor its scaling taken off");
    enemy.SetKiller(scene.bodies[0]);
    npcs.VmTestAt(100.1);
    npcs.PayFallen();
    TandemVmEqualInt(TandemVmGetInt("rewards"), 0, "the game named our V: it paid");
    TandemVmEqualStr(TandemVmGetStr("forgotScale"), "31", "now it is");
    // One the game names nobody for (a kill of ours it saw no hit of).
    let other = scene.gang[0];
    npcs.VmTestKnown(32u, other.GetEntityID());
    npcs.NoteOwnHit(other.GetEntityID());
    TandemAssists.Hurt(other, 53.0);
    npcs.VmTestDies(32u);
    npcs.VmTestAt(101.0);
    npcs.PayFallen();
    npcs.PayFallen();
    TandemVmEqualInt(TandemVmGetInt("rewards"), 1, "paid by us, once");
    TandemVmSetInt("started", 0);
  }

  // The reward grows with the enemy's health (9 and a hundredth of it), scaled
  // for the players here: the killer is paid while it is, so is who helped
  // (combat-shared-xp 2026-12-27: 12 XP against the killer's 14).
  public static func TestAHelperIsPaidForTheEnemyAsItWas() -> Void {
    let scene = TandemVmTestAssists.Scene();
    let npcs = TandemSystem.Of(GetGameInstance()).m_npcs;
    let enemy = scene.gang[1];
    npcs.VmTestKnown(31u, enemy.GetEntityID());
    npcs.VmTestAt(100.0);
    npcs.NoteActor(31u, 2u);
    enemy.SetKiller(scene.bodies[1]);
    TandemAssists.Hurt(enemy, 20.0);
    TandemVmSetStr("forgotScale", "");
    npcs.VmTestDies(31u);
    TandemVmEqualInt(TandemVmGetInt("rewards"), 1, "paid");
    TandemVmEqualInt(TandemVmGetInt("reward unscaled"), 0, "before its scaling is taken off");
    TandemVmEqualStr(TandemVmGetStr("forgotScale"), "31", "which it then is");
    TandemVmSetInt("started", 0);
  }
}
