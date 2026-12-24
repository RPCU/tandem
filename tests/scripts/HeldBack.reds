// Our own NPCs held back (Npcs.reds SuppressSoon, HoldBackDue).
public abstract class VmStubsHeldBack {
  // (A test's own: VmScenes, tests/scripts/Ledger.reds.)
  public static func SceneSystem_GetScriptInterface() -> ref<SceneSystemInterface> {
    return TandemVmGet("scenes") as SceneSystemInterface;
  }

  // NPC 77 is another game's of the placed entity below.
  public static func TandemRegions_PlacedOf(npc: Uint32) -> EntityID {
    return EntityID.FromHash(npc == 77u ? 4294977097ul : 0ul);
  }

  public static func TandemRegions_OfEntry(member: EntityID, entry: EntityID) -> Bool {
    return member == entry;
  }
}

// The one held back, however it is hidden: SuppressSoon let it go to
// Suppress (what that does to the body is the engine's).
@wrapMethod(TandemNpcs)
private func Suppress(npc: ref<ScriptedPuppet>) -> Void {
  if TandemVmGetInt("note held") == 0 {
    wrappedMethod(npc);
    return;
  }
  let id = npc.GetEntityID();
  ArrayPush(this.m_hiddenIds, id);
}

@addMethod(TandemNpcs)
public func VmTestHeldBack() -> Int32 {
  return ArraySize(this.m_hiddenIds);
}

public class TandemVmTestHeldBack {
  private static func Begin(you: Int32, covered: Int32) -> ref<TandemNpcs> {
    VmScene.Reset();
    TandemVmSetInt("you", you);
    TandemVmSetInt("covered", covered);
    TandemVmSetInt("note held", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    return npcs;
  }

  // The host (no region covers it) comes to a placed NPC a guest runs: its
  // own copy gives way to the proxy, though uncovered. (60 m off: out of our
  // V's sight, TandemSight.)
  public static func TestTwinUncovered() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul));
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(1.5);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "not in its first second");
    npcs.VmTestShare(2.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "held back");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "never announced");
  }

  // Covered, off the lists after its first look: held back all the same
  // (pair-crowd-same). One in a fight by then: not.
  public static func TestCoveredUnlisted() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(2, 1);
    let calm = VmScene.Npc(9811ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    let fights = VmScene.Npc(9812ul, t"Character.Test", new Vector4(61.0, 0.0, 0.0, 1.0));
    calm.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    fights.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    calm.vmUnlisted = true;
    fights.vmUnlisted = true;
    fights.vmHighLevel = gamedataNPCHighLevelState.Combat;
    npcs.VmTestShare(1.5);
    npcs.VmTestShare(2.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "the calm one alone");
    fights.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(2.2);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 2, "the other once its fight is over");
  }
}
