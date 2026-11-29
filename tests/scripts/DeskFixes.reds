// The desk-check's fixes of 2026-11-29 (coverage.md, Desk): a level
// modifier handed over with its body, our V's hit on an officer kept past a
// later frame's damage, a drop of more stacks than a bag shares.

// (TandemDegraded.Fallback records "fallback": tests/scripts/Bosses.reds.)

@addMethod(TandemNpcs)
public func VmTestProxyLevel(npc: Uint32) -> String {
  let proxy = this.FindProxy(npc);
  return IsDefined(proxy) ? s"shift \(proxy.levelShift) modifier \(IsDefined(proxy.levelMod))" : "none";
}

@addMethod(TandemLoot)
public func VmTestDrop(player: ref<GameObject>, queue: array<ItemModParams>) -> Bool {
  return this.Drop(player, queue);
}

public class TandemVmTestDeskFixes {
  // Given: the level modifier our session level put on its body goes to the
  // proxy with it (the new owner's word moves it, never a second shift).
  public static func TestLevelHandedOver() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let body = VmScene.Npc(9301ul, t"Character.Test", new Vector4(1.0, 2.0, 3.0, 1.0));
    let known = npcs.VmTestKnow(31u, body.GetEntityID());
    known.levelShift = 4.0;
    known.levelMod = RPGManager.CreateStatModifier(gamedataStatType.PowerLevel, gameStatModifierType.Additive, 4.0);
    npcs.VmTestGive(31u, 2u);
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "a proxy of theirs now");
    TandemVmEqualStr(npcs.VmTestProxyLevel(31u), "shift 4 modifier true", "our modifier went with the body");
  }

  // Our V's hit on an NPC is stamped on the engine clock, whatever damage
  // comes in later frames (vanilla's stamp is lost to it).
  public static func TestOwnHitStamped() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let officer = VmScene.Npc(9302ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    TandemVmAssert(TandemPolice.OwnHitAt(officer) == 0.0, "never hit");
    TandemVmSetTime(12.0);
    npcs.NoteOwnHit(officer.GetEntityID());
    TandemVmSetTime(14.0);
    TandemVmEqualStr(s"\(TandemPolice.OwnHitAt(officer))", "12", "our V's hit, on the engine clock");
  }

  // More stacks at once than a bag shares (16): nothing shared, the game's
  // own drop of them all, a fallback said.
  public static func TestDropTooMany() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let loot = new TandemLoot();
    let queue: array<ItemModParams>;
    let i = 0;
    while i < 17 {
      let entry: ItemModParams;
      entry.itemID = ItemID.FromTDBID(t"Items.Test");
      entry.quantity = 1;
      ArrayPush(queue, entry);
      i += 1;
    }
    TandemVmAssert(!loot.VmTestDrop(player, queue), "left to the game");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "loot not shared: 17 stacks dropped at once (a bag shares 16): dropped the usual way", "said");
  }
}
