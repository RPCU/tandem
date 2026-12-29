// A tick of the fire or the poison another game's enemy left on our V
// (scripts/tandem/Outcomes.reds TicksOnUs, Combat.reds DealDamages): dealt
// here, by our game, once; what that enemy's copy does by itself stays
// dropped. Its scene: PartnerFire.reds'.

public abstract class VmStubsEnemyBurns {
  // No grab in this scene: a proxy's own hit is none of a pair's.
  public static func TandemCombatRules_InPairedGrab() -> Bool {
    return false;
  }

  public static func TandemCombatRules_KeepsPairBlow() -> Bool {
    return false;
  }

  public static func TandemCombatRules_KeepsProxyHit() -> Bool {
    return false;
  }
}

public class TandemVmTestEnemyBurns {
  // `target` hit by the copy of another game's NPC (30), of `type`.
  private static func Hit(target: ref<GameObject>, enemy: ref<GameObject>, type: gamedataAttackType) -> ref<gameHitEvent> {
    return TandemVmTestPartnerFire.Hit(target, enemy, type, 14.0, 0u, TandemVmTestPartnerFire.Record());
  }

  private static func Scene(out player: ref<PlayerPuppet>, out enemy: ref<GameObject>, out other: ref<GameObject>) -> Void {
    let partner: ref<GameObject>;
    TandemVmTestPartnerFire.Scene(player, partner, other);
    enemy = VmScene.Npc(9930ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    // (No shield over our V's health: a pool not set is full.)
    VmScene.Pools().Set(player.GetEntityID(), gamedataStatPoolType.Overshield, 0.0);
    VmScene.Pools().Set(player.GetEntityID(), gamedataStatPoolType.CPO_Armor, 0.0);
    TandemSystem.Of(GetGameInstance()).m_npcs.VmTestProxy(30u, enemy.GetEntityID());
  }

  public static func TestTheFireGoesOn() -> Void {
    let player: ref<PlayerPuppet>;
    let enemy: ref<GameObject>;
    let other: ref<GameObject>;
    TandemVmTestEnemyBurns.Scene(player, enemy, other);
    let game = GetGameInstance();
    let tick = TandemVmTestEnemyBurns.Hit(player, enemy, gamedataAttackType.Effect);
    TandemVmAssert(!TandemOutcomes.IsProxyComputed(game, tick), "a tick on our V: ours to deal");
    TandemVmEqualInt(Cast<Int32>(TandemCombat.ProxyTick(game, tick)), 30, "from that enemy");
    // Our copy a friend for a moment: it hurts all the same.
    (enemy as VmNpc).vmAttitude.vmTowards = EAIAttitude.AIA_Friendly;
    TandemVmAssert(!new DamageSystem().VmTestQuickExit(tick), "no friend's to drop");
    TandemVmSetInt("changed", 0);
    TandemVmEqualStr(TandemVmTestPartnerFire.Dealt(tick), "14 ", "as our game has it, no share of a partner's");
    TandemVmEqualInt(TandemVmGetInt("changed"), 1, "taken once");
    // The friendly fire rule is the Vs': an enemy's fire burns either way.
    TandemVmSetInt("hostsFire", 0);
    TandemVmAssert(!TandemOutcomes.IsProxyComputed(game, TandemVmTestEnemyBurns.Hit(player, enemy, gamedataAttackType.Effect)), "friendly fire off: the same");
  }

  // Its own blow or blast, and a tick on anyone else: the owner's.
  public static func TestTheRestIsTheOwners() -> Void {
    let player: ref<PlayerPuppet>;
    let enemy: ref<GameObject>;
    let other: ref<GameObject>;
    TandemVmTestEnemyBurns.Scene(player, enemy, other);
    let game = GetGameInstance();
    TandemVmSetInt("changed", 0);
    for type in [gamedataAttackType.Melee, gamedataAttackType.Explosion] {
      let hit = TandemVmTestEnemyBurns.Hit(player, enemy, type);
      TandemVmAssert(TandemOutcomes.IsProxyComputed(game, hit), "its copy's own hit");
      new DamageSystem().VmTestDeal(hit);
    }
    TandemVmAssert(TandemOutcomes.IsProxyComputed(game, TandemVmTestEnemyBurns.Hit(other, enemy, gamedataAttackType.Effect)), "a tick on another NPC");
    TandemVmEqualInt(TandemVmGetInt("changed"), 0, "nothing dealt");
  }
}
