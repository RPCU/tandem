// The death ledger: which of our own placed NPCs are kept out for the
// session's dead (Ledger.reds Buries, Npcs.reds Buried).
public abstract class VmStubsLedger {
  // One community entry's deaths ("deaths"), each in the host's game.
  public static func TandemRegions_EntryDeaths(entry: EntityID) -> Int32 {
    return TandemVmGetInt("deaths");
  }

  // core/src/npcs.cpp as is.
  public static func TandemNpcRules_MayBury(dead: Bool, unconscious: Bool, defeated: Bool, known: Bool, inCombat: Bool) -> Bool {
    return !dead && !unconscious && !defeated && (!known || !inCombat);
  }

  // core/src/npcs.cpp as is.
  public static func TandemNpcRules_Lendable(inScene: Bool, crowd: Bool, vendor: Bool) -> Bool {
    return inScene && !crowd && !vendor;
  }

  // HideIrreversibly: the scene detaches it.
  public static func TandemWheels_HideForGood(entity: ref<Entity>) -> Bool {
    TandemVmRemove(entity);
    return true;
  }

  public static func TandemRegions_EntryDiedBy(entry: EntityID) -> Uint32 {
    return TandemVmGetInt("deaths") > 0 ? 1u : 0u;
  }
}

// The three of one entry: their community entry's id, whatever theirs.
@wrapMethod(TandemPlaced)
public static func IdOf(npc: ref<ScriptedPuppet>) -> EntityID {
  if TandemVmGetInt("one entry") == 1 && IsDefined(npc) {
    return EntityID.FromHash(4294977999ul);
  }
  return wrappedMethod(npc);
}

@addMethod(TandemNpcs)
public func VmTestLedger() -> Void {
  this.m_ledger.Start(GetGameInstance());
}

// One we run, alive or lying there, under a member id of its own.
@addMethod(TandemNpcs)
public func VmTestOurs(npc: ref<NPCPuppet>, id: Uint32, dead: Bool) -> Void {
  let known = new TandemNpcKnown();
  known.id = npc.GetEntityID();
  known.npc = id;
  known.placed = EntityID.FromHash(4294977999ul);
  known.record = npc.GetRecordID();
  known.dead = dead;
  known.health = 1.0;
  ArrayPush(this.m_known, known);
}

public class TandemVmTestLedger {
  private static func Begin() -> ref<TandemNpcs> {
    VmScene.Reset();
    TandemVmSetInt("you", 1);
    TandemVmSetInt("host", 1);
    TandemVmSetInt("note held", 1);
    TandemVmSetInt("one entry", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestLedger();
    return npcs;
  }

  private static func Ganger(hash: Uint64, x: Float) -> ref<VmNpc> {
    let npc = VmScene.Npc(hash, t"Character.Test", new Vector4(x, 0.0, 0.0, 1.0));
    npc.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    return npc;
  }

  // One of three alike killed here: its body lies here, the two living stay
  // (one of them was kept out for it: the block, 2026-12-24).
  public static func TestTheOthersStay() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let dead = TandemVmTestLedger.Ganger(9901ul, 5.0);
    let second = TandemVmTestLedger.Ganger(9902ul, 7.0);
    let third = TandemVmTestLedger.Ganger(9903ul, 9.0);
    npcs.VmTestOurs(dead, 1u, true);
    npcs.VmTestOurs(second, 2u, false);
    npcs.VmTestOurs(third, 3u, false);
    VmScene.Pools().Set(dead.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    TandemVmSetInt("deaths", 1);
    TandemVmAssert(!npcs.VmTestBuries(second), "the second lives on");
    TandemVmAssert(!npcs.VmTestBuries(third), "the third too");
  }

  // One of them died in another game, no body of it here: one of ours is
  // kept out, and one alone.
  public static func TestOneIsKeptOut() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let first = TandemVmTestLedger.Ganger(9901ul, 5.0);
    let second = TandemVmTestLedger.Ganger(9902ul, 7.0);
    TandemVmSetInt("deaths", 1);
    TandemVmAssert(npcs.VmTestBuries(first), "one of ours goes for it");
    TandemVmAssert(!npcs.VmTestBuries(second), "the other lives on");
  }

  // The place entered again: its three stream in one round after another, one
  // of them dead since. The first is kept out, the others stay. (Hidden for
  // good, the scene took it out of the world, its id was not found any more,
  // and the next round kept the next one out, then the last.)
  public static func TestOnlyOneAsTheyStreamInAgain() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("note held", 0);
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("deaths", 1);
    let first = TandemVmTestLedger.Ganger(9911ul, 60.0);
    let second = TandemVmTestLedger.Ganger(9912ul, 62.0);
    let third = TandemVmTestLedger.Ganger(9913ul, 64.0);
    TandemVmAssert(npcs.VmTestBuries(first), "one of them for the death");
    TandemVmAssert(IsDefined(GameInstance.FindEntityByID(GetGameInstance(), first.GetEntityID())), "faded, in the world still");
    TandemVmAssert(!npcs.VmTestBuries(second), "the second lives");
    TandemVmAssert(!npcs.VmTestBuries(third), "the third too");
    TandemVmSetInt("a hiding", 0);
  }

  // One already held back for its twin is not the one kept out for a death
  // elsewhere: the one that stands here is.
  public static func TestNotOneHeldBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let held = TandemVmTestLedger.Ganger(9901ul, 5.0);
    let stands = TandemVmTestLedger.Ganger(9902ul, 7.0);
    npcs.VmTestHide(held);
    TandemVmSetInt("deaths", 1);
    TandemVmAssert(!npcs.VmTestBuries(held), "out already");
    TandemVmAssert(npcs.VmTestBuries(stands), "the one that stands here");
  }

  // One kept out that streamed out and in again under its id before the
  // checks forgot it is a new body: kept out again.
  public static func TestKeptOutStreamedInAgain() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let first = TandemVmTestLedger.Ganger(9901ul, 5.0);
    TandemVmSetInt("deaths", 1);
    TandemVmAssert(npcs.VmTestBuries(first), "kept out");
    TandemVmAssert(!npcs.VmTestBuries(first), "the same body once");
    TandemVmRemove(first);
    let again = TandemVmTestLedger.Ganger(9901ul, 5.0);
    TandemVmSetStr("log", "");
    npcs.VmTestBuries(again);
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "our copy is kept out of our world"), "the new body kept out");
  }
}

@addMethod(TandemNpcs)
public func VmTestHide(npc: ref<NPCPuppet>) -> Void {
  ArrayPush(this.m_hiddenIds, npc.GetEntityID());
}

// Asked as Share asks it, a round's ledger on: true when it was kept out.
@addMethod(TandemNpcs)
public func VmTestBuries(npc: ref<NPCPuppet>) -> Bool {
  let out = ArraySize(this.m_hiddenIds);
  let known = this.Find(npc.GetEntityID());
  this.Buried(npc, npc.GetEntityID(), known, true);
  return ArraySize(this.m_hiddenIds) > out;
}

// What a body does as it is faded or its brain goes off is the engine's.
@wrapMethod(TandemVisibility)
public static func Fade(game: GameInstance, body: ref<GameObject>, visible: Bool, time: Float) -> Void {
  if TandemVmGetInt("a hiding") == 0 {
    wrappedMethod(game, body, visible, time);
  }
}

@wrapMethod(TandemProxies)
public static func Pacify(npc: ref<ScriptedPuppet>) -> String {
  return TandemVmGetInt("a hiding") == 0 ? wrappedMethod(npc) : "";
}
