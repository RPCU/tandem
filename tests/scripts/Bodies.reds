// A partner's body shown again after our own save's load (Npcs.reds
// NoteRetold), outside the game: what is taken off it (Loot.reds Empty), and
// the death ledger's body of the same placed NPC (Ledger.reds).

public abstract class VmStubsBodies {
  public static func TandemEntities_Delete(id: EntityID) -> Void {
    TandemVmSetInt("bodies deleted", TandemVmGetInt("bodies deleted") + 1);
  }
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
    let ledger = new TandemLedger();
    let entity = EntityID.FromHash(330712481792ul);
    let other = EntityID.FromHash(330712481793ul);
    ledger.Stands(entity, EntityID.FromHash(11ul), false);
    ledger.Stands(other, EntityID.FromHash(12ul), true);
    ledger.Witness(entity);
    TandemVmEqualInt(ledger.BodiesFor(entity), 0, "the proxy's own body stays alone");
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "another's is left");
    TandemVmEqualInt(TandemVmGetInt("bodies deleted"), 1, "one deleted");
    // Told first, then the ledger's turn: Tick spawns none it witnessed.
    ledger.Witness(EntityID.FromHash(0ul));
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "an NPC that is not placed takes nothing");
  }
}
