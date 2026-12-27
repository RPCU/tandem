// scripts/tandem/Npcs.reds outside the game: a copy of an NPC is asked for in
// the variant of its look its owner's game draws (engine/variants.hpp), each
// body of it, until its owner changes its look.

public abstract class VmStubsLookVariants {
  public static func TandemNative_WantVariant(entity: EntityID, variant: Uint64) -> Void {
    TandemVmSetStr("wanted", TandemVmGetStr("wanted") + s"\(variant);");
  }
}

@addMethod(TandemNpcs)
public func VmTestCopy(npc: Uint32, variant: Uint64) -> ref<TandemNpcProxy> {
  this.SpawnProxy(npc, t"Character.Test", n"caribbean_29", new Vector4(0.0, 5.0, 0.0, 1.0), new Quaternion(0.0, 0.0, 0.0, 1.0), variant);
  return this.FindProxy(npc);
}

@addMethod(TandemNpcs)
public func VmTestAnew(proxy: ref<TandemNpcProxy>) -> Void {
  this.Rebody(proxy, false, "got up on its owner's game");
}

public class TandemVmTestLookVariants {
  private static func Begin() -> ref<TandemNpcs> {
    VmScene.Reset();
    TandemVmSetStr("wanted", "");
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestLedger();
    return npcs;
  }

  public static func TestACopyIsAskedForAsItsOwnerDrawsIt() -> Void {
    let npcs = TandemVmTestLookVariants.Begin();
    let copy = npcs.VmTestCopy(1u, 77ul);
    TandemVmAssert(Equals(TandemVmGetStr("wanted"), "77;"), s"its first body: \(TandemVmGetStr("wanted"))");
    npcs.VmTestAnew(copy);
    TandemVmAssert(Equals(TandemVmGetStr("wanted"), "77;77;"), s"a new body of it: \(TandemVmGetStr("wanted"))");
  }

  public static func TestOneNobodyKnowsTheVariantOf() -> Void {
    let npcs = TandemVmTestLookVariants.Begin();
    npcs.VmTestCopy(1u, 0ul);
    TandemVmAssert(Equals(TandemVmGetStr("wanted"), "0;"), "left to the engine");
  }
}
