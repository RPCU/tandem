// A partner's body shown again after our own save's load (Npcs.reds
// NoteRetold), outside the game: what is taken off it (Loot.reds Empty), and
// the death ledger's body of the same placed NPC (Ledger.reds).

public abstract class VmStubsBodies {
  // Its marker's quality, worked out later by the game: nothing here.
  public static func DelaySystem_QueueTask(obj: ref<IScriptable>, taskData: ref<ScriptTaskData>, functionName: CName, stage: gameScriptTaskExecutionStage) -> Void {}

  public static func GameObject_GetOwner() -> ref<GameObject> {
    return null;
  }

  // core/src/ledger.cpp as is.
  public static func TandemRegions_LootTaken(before: Int32, now: Int32, laidFor: Float) -> Bool {
    return before < 0 || now < 0 ? laidFor > 2.5 : now < before;
  }

  public static func TandemRegions_LootedBefore(age: Float, lootedAgo: Float) -> Bool {
    return lootedAgo >= 0.0 && age > lootedAgo;
  }
}

// Counts what is emptied, and whose pack.
public class VmBodyPack extends TransactionSystem {
  public func RemoveAllItems(obj: ref<GameObject>) -> Bool {
    TandemVmSetInt("emptied", TandemVmGetInt("emptied") + 1);
    return true;
  }
}

// A body whose fall is the game's own work.
public class VmLaidNpc extends VmNpc {
  public func Kill(opt instigator: wref<GameObject>, opt skipNPCDeathAnim: Bool, opt disableNPCRagdoll: Bool) -> Void {
    TandemVmSetInt("fell", TandemVmGetInt("fell") + 1);
  }

  public static func Place(hash: Uint64) -> Void {
    let npc = new VmLaidNpc();
    npc.vmRecord = t"Character.Test";
    VmScene.Character(npc.vmRecord);
    TandemVmPlace(npc, EntityID.FromHash(hash), new Vector4(0.0, 0.0, 0.0, 1.0), 0.0);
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
    ledger.Stands(entity, EntityID.FromHash(11ul), false, false);
    ledger.Stands(other, EntityID.FromHash(12ul), true, false);
    ledger.Witness(entity);
    TandemVmEqualInt(ledger.BodiesFor(entity), 0, "the proxy's own body stays alone");
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "another's is left");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "one deleted (the count: Leftovers.reds)");
    // Told first, then the ledger's turn: Tick spawns none it witnessed.
    ledger.Witness(EntityID.FromHash(0ul));
    TandemVmEqualInt(ledger.BodiesFor(other), 1, "an NPC that is not placed takes nothing");
  }
  private static func Death(empty: Bool, age: Float) -> TandemDeath {
    let death: TandemDeath;
    death.entity = EntityID.FromHash(330712481792ul);
    death.record = t"Character.Test";
    death.age = age;
    death.empty = empty;
    return death;
  }

  // A death from before our own save's load (its body beyond the retold
  // ones': none is told again): the ledger's own body is laid empty, or what
  // our V looted before the load would be rolled and looted again. One of a
  // death we never saw keeps what it rolled.
  public static func TestTheLedgersBodyFromBeforeOurLoad() -> Void {
    let ledger = TandemVmTestBodies.Ledger();
    let before = TandemVmTestBodies.Death(true, 300.0);
    TandemVmAssert(ledger.Empties(before), "it fell before our load");
    ledger.VmTestLaid(11ul, ledger.Empties(before));
    TandemVmEqualInt(TandemVmGetInt("to empty"), 1, "laid, then emptied");
    let unseen = TandemVmTestBodies.Death(false, 300.0);
    TandemVmAssert(!ledger.Empties(unseen), "never seen: its loot is ours to find");
    ledger.VmTestLaid(12ul, ledger.Empties(unseen));
    TandemVmEqualInt(TandemVmGetInt("to empty"), 1, "left as it rolled");
  }

  // Our V takes something, walks off until the body goes, and comes back:
  // laid again, empty. Nothing taken: laid again with its loot; and so is
  // the body of a later death of that NPC.
  public static func TestLootedThenBack() -> Void {
    let ledger = TandemVmTestBodies.Ledger();
    let death = TandemVmTestBodies.Death(false, 60.0);
    ledger.VmTestLaid(11ul, false);
    TandemVmSetInt("held", 4);
    ledger.VmTestWatch(11.0);
    ledger.VmTestWatch(12.0);
    TandemVmAssert(!ledger.Empties(death), "nothing taken");
    TandemVmSetInt("held", 3);
    ledger.VmTestWatch(14.0);
    TandemVmAssert(ledger.Empties(death), "one thing taken: no second roll");
    ledger.VmTestWatch(30.0);
    TandemVmAssert(!ledger.Empties(TandemVmTestBodies.Death(false, 5.0)), "it died again since");
  }

  private static func Ledger() -> ref<TandemLedger> {
    VmScene.Reset();
    TandemVmSetInt("bodies' loot", 1);
    TandemVmSetInt("held", -1);
    VmLaidNpc.Place(11ul);
    VmLaidNpc.Place(12ul);
    let ledger = new TandemLedger();
    ledger.Start(GetGameInstance());
    return ledger;
  }
}

// One of our bodies, spawned and laid at 10 s.
@addMethod(TandemLedger)
public func VmTestLaid(id: Uint64, empty: Bool) -> Void {
  this.Stands(EntityID.FromHash(330712481792ul), EntityID.FromHash(id), false, empty);
  this.Lay(9.0);
  this.Lay(10.0);
}

// Its once-a-second look at what they hold.
@addMethod(TandemLedger)
public func VmTestWatch(now: Float) -> Void {
  this.m_last = now;
  this.WatchLoot(now);
}

@wrapMethod(TandemLoot)
public static func Held(game: GameInstance, id: EntityID) -> Int32 {
  return TandemVmGetInt("bodies' loot") == 1 ? TandemVmGetInt("held") : wrappedMethod(game, id);
}

@wrapMethod(TandemLoot)
public static func Emptied(game: GameInstance, id: EntityID) -> Void {
  if TandemVmGetInt("bodies' loot") == 1 {
    TandemVmSetInt("to empty", TandemVmGetInt("to empty") + 1);
    return;
  }
  wrappedMethod(game, id);
}
