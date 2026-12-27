// A partner's body shown again after our own save's load (Npcs.reds
// NoteRetold), outside the game: what is taken off it (Loot.reds Empty), and
// the death ledger's body of the same placed NPC (Ledger.reds).

public abstract class VmStubsBodies {
  // Its marker's quality, worked out later by the game: nothing here.
  public static func DelaySystem_QueueTask(obj: ref<IScriptable>, taskData: ref<ScriptTaskData>, functionName: CName, stage: gameScriptTaskExecutionStage) -> Void {}

  public static func RagdollActivationRequestEvent_DebugSetSourceName(sourceName: CName) -> Void {}

  public static func GameObject_GetOwner() -> ref<GameObject> {
    return null;
  }

  // core/src/ledger.cpp as is.
  public static func TandemRegions_LootTaken(before: Int32, now: Int32, laidFor: Float) -> Bool {
    return before < 0 || now < 0 ? laidFor > 2.5 : laidFor >= 2.0 && now < before;
  }

  public static func TandemRegions_NoteLooted(entity: EntityID) -> Void {
    TandemVmSetInt("looted", TandemVmGetInt("looted") + 1);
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
  // One our V may have looted (TandemDeath.empty: ledger::Looted) is emptied
  // as it is laid; one of a death it never saw keeps what it rolled.
  public static func TestTheLedgersBodyMayBeLooted() -> Void {
    let ledger = TandemVmTestBodies.Ledger();
    ledger.VmTestLaid(11ul, true, false);
    TandemVmEqualInt(TandemVmGetInt("to empty"), 1, "laid, then emptied");
    ledger.VmTestLaid(12ul, false, false);
    TandemVmEqualInt(TandemVmGetInt("to empty"), 1, "never seen: left as it rolled");
  }

  // Once our V takes something of it, the session's book knows (its next body
  // is empty). Its weapon falling as it lies down is nobody's looting.
  public static func TestLootedIsNoted() -> Void {
    let ledger = TandemVmTestBodies.Ledger();
    ledger.VmTestLaid(11ul, false, false);
    TandemVmSetInt("held", 5);
    ledger.VmTestWatch(11.0);
    TandemVmSetInt("held", 4);
    ledger.VmTestWatch(11.9);
    ledger.VmTestWatch(13.0);
    TandemVmEqualInt(TandemVmGetInt("looted"), 0, "nothing taken");
    TandemVmSetInt("held", 3);
    ledger.VmTestWatch(14.0);
    ledger.VmTestWatch(15.0);
    TandemVmEqualInt(TandemVmGetInt("looted"), 1, "one thing taken, said once");
  }

  // Knocked out, looted, then killed where it lies: what that death rolls is
  // taken off it. Not looted: it keeps it, and its fall is no looting.
  public static func TestLootedThenKilledWhereItLies() -> Void {
    let ledger = TandemVmTestBodies.Ledger();
    ledger.VmTestLaid(11ul, false, true);
    TandemVmSetInt("held", 4);
    ledger.VmTestWatch(12.0);
    TandemVmSetInt("held", 2);
    ledger.VmTestWatch(13.0);
    ledger.VmTestKilled();
    TandemVmEqualInt(TandemVmGetInt("to empty"), 1, "emptied once more");
    let other = TandemVmTestBodies.Ledger();
    other.VmTestLaid(11ul, false, true);
    TandemVmSetInt("held", 4);
    other.VmTestWatch(12.0);
    other.VmTestKilled();
    TandemVmSetInt("held", 3);
    other.VmTestWatch(13.0);
    other.VmTestWatch(14.0);
    TandemVmEqualInt(TandemVmGetInt("to empty"), 0, "its loot stays");
    TandemVmEqualInt(TandemVmGetInt("looted"), 0, "its weapon fell, nothing taken");
  }

  private static func Ledger() -> ref<TandemLedger> {
    VmScene.Reset();
    TandemVmSetInt("bodies' loot", 1);
    TandemVmSetInt("held", -1);
    TandemVmSetInt("looted", 0);
    TandemVmSetInt("to empty", 0);
    VmLaidNpc.Place(11ul);
    VmLaidNpc.Place(12ul);
    let ledger = new TandemLedger();
    ledger.Start(GetGameInstance());
    return ledger;
  }
}

// One of our bodies, spawned and laid at 10 s.
@addMethod(TandemLedger)
public func VmTestLaid(id: Uint64, empty: Bool, knockedOut: Bool) -> Void {
  this.Stands(EntityID.FromHash(330712481792ul), EntityID.FromHash(id), knockedOut, empty);
  this.Lay(9.0);
  this.Lay(10.0);
}

// The session says each of them dead now, not knocked out.
@addMethod(TandemLedger)
public func VmTestKilled() -> Void {
  for body in this.m_bodies {
    this.Upgrade(body, false);
  }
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

// V's cutscene body copies our V's slots (Body.reds CopyNothing).
public class VmOurSlot extends AttachmentSlot_Record {
  public let vmId: TweakDBID;

  public func GetID() -> TweakDBID {
    return this.vmId;
  }
}

public class VmOurRecord extends VmCharacterRecord {
  public let vmSlots: array<TweakDBID>;

  public func AttachmentSlots(out outList: array<wref<AttachmentSlot_Record>>) -> Void {
    for id in this.vmSlots {
      let slot = new VmOurSlot();
      slot.vmId = id;
      ArrayPush(outList, slot);
    }
  }
}

public class TandemVmTestOurSlots {
  // Our V's record (Character.Player_Puppet_Base), some of its 23 slots and
  // one of a mod's; the component as the game's template has it, once the
  // body is built.
  private static func Omitted() -> array<TweakDBID> {
    VmScene.Reset();
    let record = new VmOurRecord();
    record.vmSlots = [
      t"AttachmentSlots.WeaponRight", t"AttachmentSlots.WeaponLeft", t"AttachmentSlots.RightArm",
      t"AttachmentSlots.Torso", t"AttachmentSlots.TppHead", t"AttachmentSlots.TandemTestSlot"
    ];
    TandemVmSet("record:" + TDBID.ToStringDEBUG(t"Character.Player_Puppet_Base"), record);
    let impostor = new gameImpostorComponent();
    ArrayPush(impostor.slotIDsToOmit, t"AttachmentSlots.Torso");
    let parts: array<ref<IComponent>>;
    ArrayPush(parts, new AnimationControllerComponent());
    ArrayPush(parts, impostor);
    TandemBodies.CopyNothing("male", parts, TandemBodies.OurSlots());
    return impostor.slotIDsToOmit;
  }

  // Our V draws, puts away, has other arms put in, changes its coat: none of
  // it on a puppet.
  public static func TestAPuppetCopiesNothing() -> Void {
    let omitted = TandemVmTestOurSlots.Omitted();
    TandemVmAssert(ArrayContains(omitted, t"AttachmentSlots.WeaponRight"), "our right hand");
    TandemVmAssert(ArrayContains(omitted, t"AttachmentSlots.WeaponLeft"), "our left (a second gun, a launcher)");
    TandemVmAssert(ArrayContains(omitted, t"AttachmentSlots.RightArm"), "our holstered arms: going, they took the puppet's own");
    TandemVmAssert(ArrayContains(omitted, t"AttachmentSlots.TppHead"), "our head");
    TandemVmAssert(ArrayContains(omitted, t"AttachmentSlots.TandemTestSlot"), "a slot of a mod's");
    TandemVmAssert(ArraySize(omitted) == 6, "our clothes, left out already: not twice");
  }

  // A body without the component (another template): nothing to do.
  public static func TestABodyWithoutIt() -> Void {
    TandemVmTestOurSlots.Omitted();
    let parts: array<ref<IComponent>>;
    ArrayPush(parts, new AnimationControllerComponent());
    TandemBodies.CopyNothing("female", parts, TandemBodies.OurSlots());
    TandemVmAssert(ArraySize(parts) == 1, "left as it is");
  }
}

// ---- the donor (Body.reds Capture) ----

public abstract class VmStubsDonor {
  // A copy: another object, of the same kind.
  public static func IScriptable_Clone() -> ref<IScriptable> {
    TandemVmSetInt("cloned", TandemVmGetInt("cloned") + 1);
    return TandemVmGetInt("cloned") == 1 ? new InteractionComponent() : new ColliderComponent();
  }
}

@addMethod(TandemBodies)
public func VmTestCapture(donor: ref<TandemDonor>, parts: array<ref<IComponent>>) -> Void {
  this.Capture(donor, parts);
}

public class TandemVmTestDonor {
  // The engine goes on building the donor on other threads while a puppet is
  // made: nothing the puppet copies is one of its live components.
  public static func TestNothingLiveIsKept() -> Void {
    VmScene.Reset();
    TandemVmSetInt("cloned", 0);
    let root = new AnimatedComponent();
    TandemVmSetNative(root, "name", ToVariant(n"root"));
    let talk = new InteractionComponent();
    TandemVmSetNative(talk, "name", ToVariant(n"Interaction"));
    let hit = new ColliderComponent();
    TandemVmSetNative(hit, "name", ToVariant(n"HitPhysicalQueryMesh"));
    let parts: array<ref<IComponent>>;
    ArrayPush(parts, root);
    ArrayPush(parts, talk);
    ArrayPush(parts, hit);
    let donor = new TandemDonor();
    donor.record = "Character.Test";
    let bodies = new TandemBodies();
    bodies.VmTestCapture(donor, parts);
    TandemVmAssert(donor.ready, "captured");
    TandemVmAssert(IsDefined(donor.interaction) && donor.interaction != talk, "its interaction: a copy");
    TandemVmAssert(IsDefined(donor.hitMesh) && donor.hitMesh != hit, "its hit mesh: a copy");
    TandemVmEqualInt(TandemVmGetInt("cloned"), 2, "each once");
    // The donor built again: a puppet's job may be reading what is there.
    let first = donor.hitMesh;
    bodies.VmTestCapture(donor, parts);
    TandemVmAssert(donor.hitMesh == first, "written once");
  }
}
