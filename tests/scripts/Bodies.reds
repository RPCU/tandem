// A partner's body shown again after our own save's load (Npcs.reds
// NoteRetold), outside the game: what is taken off it (Loot.reds Empty), and
// the death ledger's body of the same placed NPC (Ledger.reds).

public abstract class VmStubsBodies {
  // Its marker's quality, worked out later by the game: nothing here.
  public static func DelaySystem_QueueTask(obj: ref<IScriptable>, taskData: ref<ScriptTaskData>, functionName: CName, stage: gameScriptTaskExecutionStage) -> Void {}
}

// Counts what is emptied, and whose pack.
public class VmBodyPack extends TransactionSystem {
  public func RemoveAllItems(obj: ref<GameObject>) -> Bool {
    TandemVmSetInt("emptied", TandemVmGetInt("emptied") + 1);
    return true;
  }
}

public class TandemVmTestBodies {
  // Nothing of it is kept, an iconic of our V's own looting or a quest's
  // prop least of all: looted once more, it would be doubled at every load.
  public static func TestShownEmpty() -> Void {
    VmScene.Reset();
    TandemVmSet("GetTransactionSystem", new VmBodyPack());
    let body = VmScene.Npc(77ul, t"Character.Panam", Vector4(1.0, 2.0, 3.0, 1.0));
    TandemLoot.Empty(GetGameInstance(), body.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("emptied"), 1, "its whole pack goes");
    TandemLoot.Empty(GetGameInstance(), EntityID.FromHash(78ul));
    TandemVmEqualInt(TandemVmGetInt("emptied"), 1, "a body gone meanwhile: nothing");
  }

  // The ledger laid the body first, then its proxy is told: the proxy alone.
  public static func TestTheLedgersBodyGoesForTheProxy() -> Void {
    VmScene.Reset();
    VmScene.Npc(11ul, t"Character.Test", new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(12ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    let ledger = new TandemLedger();
    let entity = EntityID.FromHash(330712481792ul);
    let other = EntityID.FromHash(330712481793ul);
    ledger.Stands(entity, EntityID.FromHash(11ul), false);
    ledger.Stands(other, EntityID.FromHash(12ul), true);
    ledger.Witness(entity);
    TandemVmEqualInt(ledger.BodiesFor(entity), 0, "the proxy's own body stays alone");
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "another's is left");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "one deleted (the count: Leftovers.reds)");
    // Told first, then the ledger's turn: Tick spawns none it witnessed.
    ledger.Witness(EntityID.FromHash(0ul));
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "an NPC that is not placed takes nothing");
  }
}
