// The death ledger: which of our own placed NPCs are kept out for the
// session's dead (Ledger.reds Buries, Npcs.reds Buried).
public abstract class VmStubsLedger {
  // One community entry's deaths ("deaths"), each in the host's game.
  public static func TandemRegions_EntryDeaths(entry: EntityID) -> Int32 {
    return TandemVmGetInt("deaths");
  }

  // (The one that fell, by its member id.)
  public static func TandemRegions_DiedBy(entity: EntityID) -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt(s"died:\(EntityID.GetHash(entity))"));
  }

  // core/src/npcs.cpp as is.
  public static func TandemNpcRules_MayBury(dead: Bool, unconscious: Bool, defeated: Bool, known: Bool, inCombat: Bool) -> Bool {
    return !dead && !unconscious && !defeated && (!known || !inCombat);
  }

  // core/src/npcs.cpp as is.
  // (Nothing changes hands, 0, unless a test sets "lends".)
  public static func TandemNpcRules_Lend(lent: Bool, inScene: Bool, metres: Float, held: Bool, ownerTalks: Bool) -> Int32 {
    if TandemVmGetInt("lends") == 0 {
      return 0;
    }
    if !lent {
      return !ownerTalks && inScene && metres >= 0.0 && metres <= 6.0 ? 1 : 0;
    }
    if held && metres >= 0.0 {
      return 0;
    }
    return ownerTalks || metres < 0.0 || metres > 10.0 ? 2 : 0;
  }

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

// The session's end for our own held back (End: the ledger's, ShowHeldBack's lists).
@addMethod(TandemNpcs)
public func VmTestSessionOver() -> Void {
  this.m_ledger.End();
  ArrayClear(this.m_hiddenIds);
  ArrayClear(this.m_fadedIds);
}

@addMethod(TandemNpcs)
public func VmTestFell(npc: ref<NPCPuppet>) -> Void {
  this.m_ledger.NoteFell(npc, npc.GetEntityID());
}

// The ledger's once a second.
@addMethod(TandemNpcs)
public func VmTestForgetFallen(now: Float) -> Void {
  this.m_ledger.m_last = now;
  this.m_ledger.ForgetFallen(now);
}

@addMethod(TandemNpcs)
public func VmTestLedgerAt(now: Float) -> Void {
  this.m_ledger.m_last = now;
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

  private static func State(npc: ref<VmNpc>, state: gamedataNPCHighLevelState) -> Void {
    npc.vmHighLevel = state;
    npc.GetPuppetStateBlackboard().SetInt(GetAllBlackboardDefs().PuppetState.HighLevel, EnumInt(state));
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

  // The one killed here is the one kept out when the three are posted anew,
  // not the first looked at (ledger-group, 2026-12-25): the others wait for
  // it, 3 s at most; it comes under its id, another body.
  public static func TestTheOneThatFellIsKeptOut() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("note held", 0);
    TandemVmSetInt("a hiding", 1);
    npcs.VmTestFell(TandemVmTestLedger.Ganger(9942ul, 62.0));
    TandemVmSetInt("deaths", 1);
    TandemVmRemove(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9942ul)));
    npcs.VmTestLedgerAt(100.0);
    let first = TandemVmTestLedger.Ganger(9941ul, 60.0);
    TandemVmAssert(!npcs.VmTestBuries(first), "the first of them: the dead one is waited for");
    let fell = TandemVmTestLedger.Ganger(9942ul, 62.0);
    npcs.VmTestLedgerAt(101.0);
    TandemVmAssert(!npcs.VmTestBuries(first), "the first of them lives on");
    TandemVmAssert(npcs.VmTestBuries(fell), "the one that fell is kept out");
    TandemVmAssert(!npcs.VmTestBuries(first), "and nobody else");
    // The place left and entered again: the same once more.
    TandemVmRemove(fell);
    npcs.VmTestLedgerAt(200.0);
    TandemVmAssert(!npcs.VmTestBuries(first), "waited for anew");
    TandemVmSetInt("a hiding", 0);
  }

  // Its death forgotten (the host's save load): alive again, it is waited for
  // no more, nor kept out for another's death since; a death that stands
  // keeps it, one whose word is on its way too.
  public static func TestOneWhoseDeathIsForgotten() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("note held", 0);
    TandemVmSetInt("a hiding", 1);
    npcs.VmTestLedgerAt(100.0);
    let fell = TandemVmTestLedger.Ganger(9962ul, 62.0);
    npcs.VmTestFell(fell);
    npcs.VmTestForgetFallen(101.0);
    TandemVmSetInt("deaths", 1);
    let other = TandemVmTestLedger.Ganger(9963ul, 60.0);
    TandemVmAssert(!npcs.VmTestBuries(other), "its word on its way: the other lives on");
    TandemVmSetInt("died:9962", 1);
    npcs.VmTestForgetFallen(102.0);
    npcs.VmTestForgetFallen(120.0);
    TandemVmAssert(!npcs.VmTestBuries(other), "its death stands: the other lives on");
    TandemVmSetInt("died:9962", 0);
    npcs.VmTestForgetFallen(121.0);
    TandemVmAssert(npcs.VmTestBuries(other), "forgotten, then a death nobody saw: whoever is looked at first");
    TandemVmAssert(!npcs.VmTestBuries(fell), "the one that fell before lives");
    TandemVmSetInt("a hiding", 0);
  }

  // Up again and fallen again before its first death was let go: known by the
  // second.
  public static func TestOneThatFellTwice() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    npcs.VmTestLedgerAt(100.0);
    let fell = TandemVmTestLedger.Ganger(9964ul, 62.0);
    npcs.VmTestFell(fell);
    TandemVmSetInt("died:9964", 1);
    npcs.VmTestForgetFallen(101.0);
    TandemVmSetInt("died:9964", 0);
    npcs.VmTestFell(fell);
    npcs.VmTestForgetFallen(102.0);
    TandemVmSetInt("deaths", 1);
    let other = TandemVmTestLedger.Ganger(9965ul, 60.0);
    TandemVmAssert(!npcs.VmTestBuries(other), "the second death's word on its way: it is that one");
    TandemVmSetInt("a hiding", 0);
  }

  // Posted under an id nobody knows: one of them goes for it, 3 s after.
  public static func TestOneThatFellAndIsNotBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let fell = TandemVmTestLedger.Ganger(9952ul, 62.0);
    npcs.VmTestFell(fell);
    TandemVmSetInt("deaths", 1);
    TandemVmRemove(fell);
    let first = TandemVmTestLedger.Ganger(9953ul, 60.0);
    npcs.VmTestLedgerAt(100.0);
    TandemVmAssert(!npcs.VmTestBuries(first), "waited for");
    npcs.VmTestLedgerAt(102.0);
    TandemVmAssert(!npcs.VmTestBuries(first), "still");
    npcs.VmTestLedgerAt(103.5);
    TandemVmAssert(npcs.VmTestBuries(first), "no more: one of ours goes for it");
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

  // The session lost, and joined again in the same world (a line cut): our own
  // copies kept out were shown at its end, and the host's dead are told anew.
  // The same one, the same body, was taken for kept out already: it stood there
  // alive for the rest of the evening.
  public static func TestKeptOutAgainInTheNextSession() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let one = TandemVmTestLedger.Ganger(9901ul, 5.0);
    TandemVmSetInt("deaths", 1);
    TandemVmAssert(npcs.VmTestBuries(one), "kept out for the death");
    npcs.VmTestSessionOver();
    TandemVmAssert(npcs.VmTestBuries(one), "the session again: kept out again");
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
    TandemVmAssert(IsDefined(GameInstance.FindEntityByID(GetGameInstance(), first.GetEntityID())), "in the world still");
    TandemVmAssert(!npcs.VmTestBuries(second), "the second lives");
    TandemVmAssert(!npcs.VmTestBuries(third), "the third too");
    TandemVmSetInt("a hiding", 0);
  }

  // The one kept out is nowhere for our V: no collision, nothing for the aim
  // and the scanner, no meshes, those hidden again in turn; a mesh put on later
  // too. The same one ours again: all of it back.
  public static func TestTheOneKeptOutIsNowhere() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let game = GetGameInstance();
    TandemVmSetInt("note held", 0);
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("deaths", 1);
    let first = TandemVmTestLedger.Ganger(9921ul, 60.0);
    TandemVmAssert(!first.VmTestNoCollision(), "it stands there");
    TandemVmAssert(npcs.VmTestBuries(first), "kept out");
    TandemVmAssert(first.VmTestNoCollision(), "none walks into it");
    TandemVmEqualInt(TandemVmGetInt("no target"), 1, "no target for the aim or the scanner");
    TandemVmEqualInt(TandemVmGetInt("absent hides"), 1, "its meshes hidden");
    let visibility = new TandemVisibility();
    visibility.Start(game);
    visibility.VmTestAbsent(first, true);
    let second = TandemVmTestLedger.Ganger(9922ul, 62.0);
    visibility.VmTestAbsent(second, true);
    // (Past their first turns, as just hidden.)
    let at = 1.0;
    while at < 10.0 {
      visibility.VmTestAgain(at);
      at += 1.0;
    }
    TandemVmSetInt("absent hides", 0);
    visibility.VmTestAgain(20.0);
    visibility.VmTestAgain(20.1);
    TandemVmEqualInt(TandemVmGetInt("absent hides"), 1, "two take a second for both");
    visibility.VmTestAgain(20.5);
    TandemVmEqualInt(TandemVmGetInt("absent hides"), 2, "then the other");
    TandemVmRemove(first);
    visibility.VmTestAgain(21.1);
    visibility.VmTestAgain(22.2);
    TandemVmEqualInt(visibility.VmTestAbsentCount(), 1, "one gone from the world is let go");
    TandemVisibility.Absent(game, second, true);
    TandemVmAssert(second.VmTestNoCollision(), "the other as well");
    TandemVmEqualInt(TandemVmGetInt("frozen:9922"), 1, "its own time stopped");
    TandemVisibility.Absent(game, second, false);
    TandemVmAssert(!second.VmTestNoCollision(), "ours again: it stands in the way");
    TandemVmEqualInt(TandemVmGetInt("frozen:9922"), 0, "its time runs again");
    TandemVisibility.Absent(game, second, true, true);
    TandemVmEqualInt(TandemVmGetInt("frozen:9922"), 0, "one a scene holds goes on");
    TandemVisibility.Absent(game, second, false);
    visibility.VmTestAbsent(second, false);
    TandemVmEqualInt(visibility.VmTestAbsentCount(), 0, "and is hidden no more");
    TandemVmSetInt("a hiding", 0);
  }

  // One in a fight is not taken out of it for a death: once it is over; and
  // one that fights though held back, its time running, is put at rest
  // again, said once.
  public static func TestNoneOutOfAFight() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("note held", 0);
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("deaths", 1);
    let fights = TandemVmTestLedger.Ganger(9951ul, 60.0);
    TandemVmTestLedger.State(fights, gamedataNPCHighLevelState.Combat);
    TandemVmAssert(!npcs.VmTestBuries(fights), "it fights on");
    TandemVmTestLedger.State(fights, gamedataNPCHighLevelState.Relaxed);
    TandemVmAssert(npcs.VmTestBuries(fights), "kept out once calm");
    TandemVmEqualInt(npcs.VmTestActs(), 0, "calm");
    TandemVmTestLedger.State(fights, gamedataNPCHighLevelState.Combat);
    TandemVmSetInt("frozen:9951", 0);
    npcs.VmTestCheckHeld();
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(npcs.VmTestActs(), 1, "it fights though held back: said once");
    TandemVmSetInt("a hiding", 0);
  }

  // Ours, handed over mid-fight, its body then put out of the way for one of
  // our own spawning: it fights no more by its state, and is not taken for
  // one that acts though held back (pair-shared-anger-handover, 2026-12-24).
  // Nor is one whose state says combat again, its time stopped: calm again,
  // nothing said (garage-summon-other, 2026-12-25). Its time running, it is.
  public static func TestHandedOverMidFightIsCalm() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("fallbacks", 0);
    let body = TandemVmTestLedger.Ganger(4294977097ul, 60.0);
    body.VmStands();
    TandemVmSet("follows", body);
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    npcs.VmTestDispose(169u, body.GetEntityID());
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(npcs.VmTestActs(), 0, "out of its fight");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing to say");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(npcs.VmTestActs(), 0, "by its state alone: not said");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no notice");
    TandemVmAssert(!NPCPuppet.IsInCombat(body), "calm again");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    TandemVmSetInt(s"frozen:\(EntityID.GetHash(body.GetEntityID()))", 0);
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(npcs.VmTestActs(), 1, "it fights again, its time running: said");
    TandemVmAssert(!NPCPuppet.IsInCombat(body), "and out of its fight again");
    TandemVmSet("follows", null);
    TandemVmSetInt("a hiding", 0);
  }

  // Its time let run for a scene (a bark is one), it fights: stopped again,
  // no fallback, and no scene lets it run any more. In combat after that,
  // its time running all the same: the fallback.
  public static func TestOneThatFightsInItsSceneIsStopped() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("fallbacks", 0);
    let visibility = VmTandemSystem.Register().Visibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(4294977097ul, 60.0);
    body.VmStands();
    TandemVmSet("follows", body);
    npcs.VmTestDispose(65u, body.GetEntityID());
    let time = s"frozen:\(EntityID.GetHash(body.GetEntityID()))";
    TandemVmEqualInt(TandemVmGetInt(time), 1, "put away: its time stopped");
    TandemVmSet("scenes", new VmScenes());
    visibility.VmTestAgain(1.0);
    TandemVmEqualInt(TandemVmGetInt(time), 0, "the scene's: its time runs");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "it fights in its scene: no fallback");
    TandemVmAssert(!NPCPuppet.IsInCombat(body), "out of its fight");
    TandemVmEqualInt(TandemVmGetInt(time), 1, "its time stopped");
    visibility.VmTestAgain(3.0);
    TandemVmEqualInt(TandemVmGetInt(time), 1, "and let run for no scene");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    TandemVmSetInt(time, 0);
    npcs.VmTestCheckHeld();
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "in combat all the same: said");
    TandemVmSet("scenes", null);
    TandemVmSet("follows", null);
    TandemVmSetInt("a hiding", 0);
  }

  // One held back with its time stopped that a scene of ours takes: its time
  // runs as long as the scene does, and it is unseen still, never lent.
  public static func TestASceneTakesOneHeldBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let system = VmTandemSystem.Register();
    let visibility = system.Visibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9961ul, 60.0);
    TandemVisibility.Absent(GetGameInstance(), body, true);
    visibility.VmTestAgain(1.0);
    TandemVmEqualInt(TandemVmGetInt("frozen:9961"), 1, "its time stopped");
    TandemVmSet("scenes", new VmScenes());
    visibility.VmTestAgain(3.0);
    TandemVmEqualInt(TandemVmGetInt("frozen:9961"), 0, "the scene's: its time runs");
    visibility.VmTestAgain(5.0);
    TandemVmEqualInt(TandemVmGetInt("frozen:9961"), 0, "and is not stopped in it");
    TandemVmAssert(visibility.IsAbsent(body), "unseen still");
    TandemVmSet("scenes", null);
    visibility.VmTestAgain(7.0);
    TandemVmEqualInt(TandemVmGetInt("frozen:9961"), 1, "the scene over: stopped again");
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // A quest's NPC out of the way that a scene of ours plays: seen while it
  // lasts when no copy of a partner's stands in for it, not for a bark, nor
  // beside such a copy, nor in a fight; out of the way again after.
  public static func TestItsPartIsPlayed() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("a copy stands in", 0);
    let system = VmTandemSystem.Register();
    let visibility = system.Visibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9981ul, 60.0);
    TandemVisibility.Absent(GetGameInstance(), body, true);
    TandemVmSet("scenes", new VmScenes());
    visibility.VmTestAgain(10.0);
    visibility.VmTestAgain(16.0);
    TandemVmAssert(visibility.IsAbsent(body), "no quest's: unseen in its scene");
    TandemVmSet("scenes", null);
    visibility.VmTestAgain(18.0);
    body.vmQuest = true;
    TandemVmSet("scenes", new VmScenes());
    visibility.VmTestAgain(20.0);
    visibility.VmTestAgain(23.0);
    TandemVmAssert(visibility.IsAbsent(body), "a bark's length: unseen");
    TandemVmSetInt("a copy stands in", 1);
    visibility.VmTestAgain(26.0);
    TandemVmAssert(visibility.IsAbsent(body), "a copy plays it there: unseen");
    TandemVmSetInt("a copy stands in", 0);
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    visibility.VmTestAgain(28.0);
    TandemVmAssert(visibility.IsAbsent(body), "in a fight: unseen");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Relaxed);
    visibility.VmTestAgain(30.0);
    TandemVmAssert(!visibility.IsAbsent(body), "nobody else plays it: seen");
    TandemVmEqualInt(TandemVmGetInt("frozen:9981"), 0, "its time runs");
    visibility.VmTestAgain(32.0);
    TandemVmAssert(!visibility.IsAbsent(body), "to the end of its scene");
    TandemVmEqualInt(visibility.VmTestAbsentCount(), 1, "kept in mind");
    TandemVmSetInt("a copy stands in", 1);
    visibility.VmTestAgain(34.0);
    TandemVmAssert(visibility.IsAbsent(body), "shown, then a copy comes: away");
    TandemVmSetInt("a copy stands in", 0);
    visibility.VmTestAgain(36.0);
    TandemVmAssert(!visibility.IsAbsent(body), "the copy gone: seen again");
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Combat);
    TandemVmSetInt("a copy stands in", 1);
    visibility.VmTestAgain(38.0);
    TandemVmAssert(!visibility.IsAbsent(body), "it fights, seen: not taken out of it");
    TandemVmSetInt("a copy stands in", 0);
    TandemVmTestLedger.State(body, gamedataNPCHighLevelState.Relaxed);
    TandemVmSet("scenes", null);
    visibility.VmTestAgain(40.0);
    TandemVmAssert(visibility.IsAbsent(body), "the scene over: out of the way again");
    visibility.VmTestAgain(42.0);
    TandemVmEqualInt(TandemVmGetInt("frozen:9981"), 1, "its time stopped again");
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // Seen in a scene that holds our V too, it stays though a copy comes; dead,
  // it lies there for good.
  public static func TestItsPartWithOurV() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("a copy stands in", 0);
    let visibility = VmTandemSystem.Register().Visibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9982ul, 60.0);
    body.vmQuest = true;
    TandemVisibility.Absent(GetGameInstance(), body, true);
    TandemVmSet("scenes", new VmScenes());
    TandemVmSetInt("our tier", 3);
    visibility.VmTestAgain(10.0);
    TandemVmAssert(!visibility.IsAbsent(body), "our V's own scene: seen at once");
    TandemVmSetInt("a copy stands in", 1);
    visibility.VmTestAgain(12.0);
    TandemVmAssert(!visibility.IsAbsent(body), "our V held in it: it stays");
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    TandemVmAssert(body.IsDead(), "it died");
    TandemVmSet("scenes", null);
    visibility.VmTestAgain(14.0);
    TandemVmAssert(!visibility.IsAbsent(body), "dead: its body stays");
    TandemVmEqualInt(visibility.VmTestAbsentCount(), 0, "for good");
    TandemVmSetInt("our tier", 0);
    TandemVmSetInt("a copy stands in", 0);
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // `riders` waiting for their seats and `own` of ours, all out of the way.
  private static func Crowd(visibility: ref<TandemVisibility>, riders: Int32, own: Int32) -> Void {
    let i = 0;
    while i < riders + own {
      visibility.VmTestAway(TandemVmTestLedger.Ganger(50000ul + Cast<Uint64>(i), 60.0 + Cast<Float>(i)), i < riders);
      i += 1;
    }
  }

  // The frames of `seconds`, at 60 a second, from the last one on.
  private static func Frames(visibility: ref<TandemVisibility>, seconds: Float) -> Void {
    let end = TandemVmGetInt("frame") + RoundMath(seconds * 60.0);
    while TandemVmGetInt("frame") < end {
      TandemVmSetInt("frame", TandemVmGetInt("frame") + 1);
      visibility.VmTestAgain(Cast<Float>(TandemVmGetInt("frame")) / 60.0);
    }
  }

  private static func Hidden() -> ref<TandemVisibility> {
    TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("a copy stands in", 0);
    TandemVmSetInt("frame", 60);
    let visibility = VmTandemSystem.Register().Visibility();
    visibility.Start(GetGameInstance());
    visibility.VmTestAgain(1.0);
    return visibility;
  }

  // A quest's NPC of ours, out of the way, that the scene our V is held in
  // needs: seen within the second, whoever else is out of sight.
  public static func TestItsPartAmongMany() -> Void {
    let visibility = TandemVmTestLedger.Hidden();
    TandemVmTestLedger.Crowd(visibility, 100, 49);
    let body = TandemVmTestLedger.Ganger(9983ul, 60.0);
    body.vmQuest = true;
    visibility.VmTestAway(body, false);
    TandemVmTestLedger.Frames(visibility, 6.0);
    TandemVmAssert(visibility.IsAbsent(body), "no scene: out of the way");
    TandemVmSet("scenes", new VmScenes());
    TandemVmSetInt("our tier", 3);
    TandemVmTestLedger.Frames(visibility, 1.1);
    TandemVmAssert(!visibility.IsAbsent(body), "seen within a second or so, 149 others out of the way");
    TandemVmEqualInt(TandemVmGetInt("frozen:9983"), 0, "its time runs");
    TandemVmSet("scenes", null);
    TandemVmSetInt("our tier", 0);
    TandemVmSetInt("a hiding", 0);
  }

  // What comes on one just hidden (its clothes, its weapon) is hidden a second
  // later, however many are out of the way already; one shown again meanwhile
  // is left alone.
  public static func TestOneJustHiddenGoesFirst() -> Void {
    let visibility = TandemVmTestLedger.Hidden();
    TandemVmTestLedger.Crowd(visibility, 100, 50);
    TandemVmTestLedger.Frames(visibility, 20.0);
    let rider = TandemVmTestLedger.Ganger(9984ul, 60.0);
    let back = TandemVmTestLedger.Ganger(9985ul, 60.0);
    visibility.VmTestAway(rider, true);
    visibility.VmTestAway(back, true);
    visibility.VmTestAbsent(back, false);
    let at = TandemVmGetInt("frame");
    TandemVmTestLedger.Frames(visibility, 1.1);
    TandemVmAssert(TandemVmGetInt("hidden:9984") > at, "hidden again within a second or so");
    TandemVmTestLedger.Frames(visibility, 3.0);
    TandemVmEqualInt(TandemVmGetInt("hidden:9985"), 0, "the one seen again: not hidden");
    TandemVmSetInt("a hiding", 0);
  }

  // Hidden before the engine finds it (a body still short of its attach), so out
  // of the list and into it again: shown then, it stays shown. What was still to be
  // hidden "3 s on" for its first time in the list hid it for good, 0.4 s after a
  // street rider was drawn (street-rider-probe, 2026-12-27).
  public static func TestOneHiddenBeforeItIsFoundStaysShown() -> Void {
    let visibility = TandemVmTestLedger.Hidden();
    let rider = TandemVmTestLedger.Ganger(9986ul, 60.0);
    TandemVmSetInt("hidden:9986", 0);
    let id = rider.GetEntityID();
    let at = rider.GetWorldPosition();
    visibility.VmTestAway(rider, true);
    TandemVmRemove(rider);
    TandemVmTestLedger.Frames(visibility, 0.5);
    TandemVmPlace(rider, id, at, 0.0);
    TandemVmAssert(!visibility.IsAbsent(rider), "not found: out of the list");
    visibility.VmTestAway(rider, true);
    TandemVmTestLedger.Frames(visibility, 2.1);
    TandemVmAssert(TandemVmGetInt("hidden:9986") > 0, "hidden again while it is away");
    visibility.VmTestAbsent(rider, false);
    let last = TandemVmGetInt("hidden:9986");
    TandemVmTestLedger.Frames(visibility, 5.0);
    TandemVmEqualInt(TandemVmGetInt("hidden:9986"), last, "shown: never hidden again");
    TandemVmSetInt("a hiding", 0);
  }

  // What we switched off of one that left the list unfound is switched on again
  // as it is shown, hidden a second time meanwhile or not. (Its parts read as off
  // already then: none was ours any more, and nobody could aim at it for good.)
  public static func TestOneHiddenBeforeItIsFoundHasItsPartsBack() -> Void {
    for again in [true, false] {
      let visibility = TandemVmTestLedger.Hidden();
      let rider = TandemVmTestLedger.Ganger(again ? 9987ul : 9988ul, 60.0);
      let id = rider.GetEntityID();
      let at = rider.GetWorldPosition();
      visibility.VmTestAway(rider, true);
      visibility.VmTestPartOff(rider);
      TandemVmRemove(rider);
      TandemVmTestLedger.Frames(visibility, 0.5);
      TandemVmPlace(rider, id, at, 0.0);
      TandemVmAssert(!visibility.IsAbsent(rider), "out of the list");
      if again {
        visibility.VmTestAway(rider, true);
      }
      TandemVmSetInt("parts back", 0);
      visibility.VmTestPartsBack(rider);
      TandemVmEqualInt(TandemVmGetInt("parts back"), 1, again ? "hidden again, then shown: aimed at" : "shown: aimed at");
      visibility.VmTestPartsBack(rider);
      TandemVmEqualInt(TandemVmGetInt("parts back"), 1, "once");
    }
    TandemVmSetInt("a hiding", 0);
  }

  // One shown again in a seat, its targeting parts off: the game keeps a
  // passenger's off (the host's Johnny in a player's car, 2026-12-27). Not
  // asked for, not reported; once it is out, left off all the same, it is.
  public static func TestAPassengersAimPartsAreTheGames() -> Void {
    let visibility = TandemVmTestLedger.Back(9989ul);
    TandemVmSetInt("a seat", 1);
    let at = TandemVmTestLedger.LooksBack(visibility, 10.0, 6);
    TandemVmEqualInt(TandemVmGetInt("parts back"), 0, "never asked for in its seat: no friend for our aim help");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "and no notice");
    TandemVmSetInt("a seat", 0);
    at = TandemVmTestLedger.LooksBack(visibility, at, 1);
    TandemVmEqualInt(TandemVmGetInt("parts back"), 1, "out, still off: asked for");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "once more first");
    at = TandemVmTestLedger.LooksBack(visibility, at, 1);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "off for good: reported");
    TandemVmTestLedger.LooksBack(visibility, at, 3);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "once");
    TandemVmTestLedger.BackOver();
  }

  // The game gives them back as it gets out: nothing asked, nothing said.
  public static func TestAPassengerOutOfItsSeatIsLeftAlone() -> Void {
    let visibility = TandemVmTestLedger.Back(9990ul);
    TandemVmSetInt("a seat", 1);
    let at = TandemVmTestLedger.LooksBack(visibility, 10.0, 3);
    TandemVmSetInt("a seat", 0);
    TandemVmSetInt("part on", 1);
    TandemVmTestLedger.LooksBack(visibility, at, 3);
    TandemVmEqualInt(TandemVmGetInt("parts back"), 0, "its own");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no notice");
    TandemVmTestLedger.BackOver();
  }

  // On foot, one we left off is still found, asked twice and reported.
  public static func TestOneLeftOffOnFootIsReported() -> Void {
    let visibility = TandemVmTestLedger.Back(9994ul);
    let at = TandemVmTestLedger.LooksBack(visibility, 10.0, 1);
    TandemVmEqualInt(TandemVmGetInt("parts back"), 1, "asked for again");
    TandemVmTestLedger.LooksBack(visibility, at, 1);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "reported");
    TandemVmTestLedger.BackOver();
  }

  // An NPC just shown again, one targeting part of it that was on and is off.
  private static func Back(id: Uint64) -> ref<TandemVisibility> {
    let visibility = TandemVmTestLedger.Hidden();
    let body = TandemVmTestLedger.Ganger(id, 60.0);
    visibility.VmTestAway(body, true);
    visibility.VmTestPartOff(body);
    visibility.VmTestPartsBack(body);
    visibility.VmTestAbsent(body, false);
    TandemVmSetInt("a part off", 1);
    TandemVmSetInt("part on", 0);
    TandemVmSetInt("parts back", 0);
    TandemVmSetInt("fallbacks", 0);
    return visibility;
  }

  private static func BackOver() -> Void {
    TandemVmSetInt("a part off", 0);
    TandemVmSetInt("a seat", 0);
    TandemVmSetInt("a hiding", 0);
  }

  private static func LooksBack(visibility: ref<TandemVisibility>, at: Float, times: Int32) -> Float {
    let i = 0;
    while i < times {
      at += 1.1;
      visibility.VmTestCheckBack(at);
      i += 1;
    }
    return at;
  }

  // The longest any waits for its turn, in frames, once all are hidden: ours
  // for a scene, all for their meshes; what one frame does at most.
  public static func TestTheLongestWaitOf75() -> Void {
    TandemVmTestLedger.Waits(75, 62, 152);
  }

  public static func TestTheLongestWaitOf150() -> Void {
    TandemVmTestLedger.Waits(150, 62, 302);
  }

  private static func Waits(count: Int32, looked: Int32, hidden: Int32) -> Void {
    let visibility = TandemVmTestLedger.Hidden();
    TandemVmSet("scenes", new VmScenesAsked());
    TandemVmTestLedger.Crowd(visibility, count / 3, count - count / 3);
    TandemVmTestLedger.Frames(visibility, 20.0);
    TandemVmSetInt("from", TandemVmGetInt("frame"));
    for kind in ["looked", "hidden"] {
      TandemVmSetInt("longest " + kind, 0);
      TandemVmSetInt("most " + kind, 0);
    }
    TandemVmTestLedger.Frames(visibility, 40.0);
    let said = s"\(count) out of the way: ours looked at every \(TandemVmGetInt("longest looked")) frames at the latest, \(TandemVmGetInt("most looked")) in one; meshes \(TandemVmGetInt("longest hidden")), \(TandemVmGetInt("most hidden")) in one";
    TandemNative.Log(said);
    TandemVmAssert(TandemVmGetInt("longest looked") <= looked && TandemVmGetInt("longest hidden") <= hidden && TandemVmGetInt("most looked") <= 7 && TandemVmGetInt("most hidden") <= 1, said);
    TandemVmSet("scenes", null);
    TandemVmSetInt("a hiding", 0);
  }

  // One a scene moves aside and that sinks meanwhile is put back up, there.
  public static func TestASceneSinksOneHeldBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let visibility = VmTandemSystem.Register().Visibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9991ul, 60.0);
    TandemVmSetNative(body, "teleports", ToVariant(0));
    TandemVisibility.Absent(GetGameInstance(), body, true);
    TandemVmSet("scenes", new VmScenes());
    TandemVmPlace(body, body.GetEntityID(), new Vector4(64.0, 0.0, -4.0, 1.0), 0.0);
    visibility.VmTestAgain(1.0);
    TandemVmEqualInt(VmLedgerTeleports.Of(body), 1, "put back up");
    let at = body.GetWorldPosition();
    TandemVmAssert(at.Z > -0.1 && at.X > 63.0, "where its scene has it");
    TandemVmSet("scenes", null);
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // Our V's car over one out of the way: no hit asked of the game (a crime,
  // a fright), as with one that is there.
  public static func TestACarOverOneOutOfTheWay() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let system = VmTandemSystem.Register();
    system.Visibility().Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9971ul, 60.0);
    TandemVmAssert(!TandemVisibility.IsAway(body), "it is there");
    TandemVisibility.Absent(GetGameInstance(), body, true);
    TandemVmAssert(!body.VmCarHits(new gameVehicleHitEvent()), "the car's hit ends at once");
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // One that sinks with its collision off is put back where it stood first,
  // asked again or not.
  public static func TestOneThatSinksIsPutBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let visibility = new TandemVisibility();
    visibility.Start(GetGameInstance());
    let body = TandemVmTestLedger.Ganger(9931ul, 60.0);
    TandemVmSetNative(body, "teleports", ToVariant(0));
    visibility.VmTestAbsent(body, true);
    visibility.VmTestAgain(1.0);
    TandemVmEqualInt(VmLedgerTeleports.Of(body), 0, "it stands where it stood");
    TandemVmPlace(body, body.GetEntityID(), new Vector4(60.0, 0.0, -4.0, 1.0), 0.0);
    visibility.VmTestAbsent(body, true);
    TandemVmEqualInt(VmLedgerTeleports.Of(body), 1, "put back as it is asked again");
    TandemVmPlace(body, body.GetEntityID(), new Vector4(60.0, 0.0, -4.0, 1.0), 0.0);
    visibility.VmTestAgain(3.0);
    TandemVmEqualInt(VmLedgerTeleports.Of(body), 2, "and on its turn, to its first place");
    let at = body.GetWorldPosition();
    TandemVmAssert(at.Z > -0.1, "back up");
    TandemVmSetInt("a hiding", 0);
    TandemVmAssert(IsDefined(npcs), "set up");
  }

  // A copy out of the way until it has its seat is there again whatever ends
  // the wait.
  public static func TestSeatlessCopy() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let waits = TandemVmTestLedger.Ganger(9941ul, 60.0);
    npcs.VmTestSeatless(waits);
    TandemVmAssert(!waits.VmTestNoCollision(), "shown once its wait is over");
    TandemVmSetInt("a hiding", 0);
  }

  // The copy ours stands in for, lent to our V, made anew meanwhile: out of
  // the way as the first was.
  public static func TestALentCopyMadeAnew() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    TandemVmSetInt("a hiding", 1);
    let visibility = VmTandemSystem.Register().Visibility();
    visibility.Start(GetGameInstance());
    let own = TandemVmTestLedger.Ganger(9942ul, 62.0);
    let anew = TandemVmTestLedger.Ganger(9943ul, 62.5);
    npcs.VmTestProxy(77u, anew.GetEntityID());
    npcs.VmTestLent(own, 77u);
    TandemVmAssert(visibility.IsAbsent(anew), "the copy made anew is out of the way");
    TandemVmAssert(!visibility.IsAbsent(own), "ours is not");
    TandemVmSetInt("a hiding", 0);
  }

  private static func Seen() -> ref<TandemVisibility> {
    return (TandemVmGet("system:TandemSystem") as VmTandemSystem).Visibility();
  }

  private static func Vendor(npcs: ref<TandemNpcs>, tier: Int32) -> ref<VmNpc> {
    TandemVmSetInt("a hiding", 1);
    TandemVmSetInt("lends", 1);
    TandemVmSetInt("vendors all", 1);
    TandemVmSetInt("note held", 0);
    TandemVmSet("scenes", new VmScenes());
    VmTandemSystem.Register().Visibility().Start(GetGameInstance());
    VmScene.StateMachine().SetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel, tier);
    let own = TandemVmTestLedger.Ganger(9951ul, 1.5);
    npcs.VmTestProxy(78u, TandemVmTestLedger.Ganger(9952ul, 1.5).GetEntityID()).record = t"Character.Test";
    return own;
  }

  // Our V in the middle of a talk with our own vendor as its owner's comes
  // (a join beside Viktor): ours stays, its choices and its shop with it,
  // the proxy out of the way; the other way round once the talk is over.
  public static func TestAVendorOurVTalksWithStays() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let own = TandemVmTestLedger.Vendor(npcs, 2);
    let visibility = TandemVmTestLedger.Seen();
    let proxy = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9952ul)) as NPCPuppet;
    npcs.VmTestSuppress(own);
    npcs.VmTestLendNear();
    TandemVmAssert(!visibility.IsAbsent(own), "ours goes on talking");
    TandemVmAssert(visibility.IsAbsent(proxy), "its owner's is out of the way");
    VmScene.StateMachine().SetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel, 1);
    npcs.VmTestLendNear();
    TandemVmAssert(visibility.IsAbsent(own), "the talk over: ours is held back");
    TandemVmAssert(!visibility.IsAbsent(proxy), "its owner's trades with us");
    npcs.VmTestLendNear();
    TandemVmAssert(visibility.IsAbsent(own), "and stays so, near as our V is");
  }

  // Its owner's V in a talk with it as we come (a join beside the host at
  // Viktor's, from our own talk with him): ours waits, out of the way, and is
  // lent once that talk is over.
  public static func TestAVendorBothVsTalkWithIsLentAfter() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let own = TandemVmTestLedger.Vendor(npcs, 2);
    let visibility = TandemVmTestLedger.Seen();
    TandemVmSetInt("owner talks", 1);
    npcs.VmTestSuppress(own);
    npcs.VmTestLendNear();
    TandemVmAssert(visibility.IsAbsent(own), "the owner's talk is on: ours waits");
    TandemVmSetInt("owner talks", 0);
    npcs.VmTestLendNear();
    TandemVmAssert(!visibility.IsAbsent(own), "over: ours is lent");
  }

  // Its owner's dies during the talk: that body is shown.
  public static func TestATalkingVendorDiesAtItsOwners() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let own = TandemVmTestLedger.Vendor(npcs, 2);
    let visibility = TandemVmTestLedger.Seen();
    npcs.VmTestSuppress(own);
    npcs.VmTestProxyDies(78u);
    npcs.VmTestLendNear();
    TandemVmAssert(visibility.IsAbsent(own), "ours is held back");
  }

  // No talk: a vendor in its own scene beside our V is held back at once.
  public static func TestAVendorNobodyTalksWithIsHeldBack() -> Void {
    let npcs = TandemVmTestLedger.Begin();
    let own = TandemVmTestLedger.Vendor(npcs, 1);
    npcs.VmTestSuppress(own);
    TandemVmAssert(TandemVmTestLedger.Seen().IsAbsent(own), "held back");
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

// A vendor as a test says it (what the game's market knows is the game's).
@wrapMethod(TandemVendors)
public static func IdsOf(body: ref<ScriptedPuppet>) -> array<EntityID> {
  if TandemVmGetInt("vendors all") == 0 {
    return wrappedMethod(body);
  }
  let ids: array<EntityID>;
  ArrayPush(ids, body.GetEntityID());
  return ids;
}

@wrapMethod(TandemNpcs)
private func OwnerTalks(npc: Uint32) -> Bool {
  return TandemVmGetInt("owner talks") == 1 || wrappedMethod(npc);
}

@addMethod(TandemNpcs)
public func VmTestSuppress(npc: ref<NPCPuppet>) -> Void {
  this.Suppress(npc);
}

@addMethod(TandemNpcs)
public func VmTestLendNear() -> Void {
  this.LendNear();
}

@addMethod(TandemNpcs)
public func VmTestProxyDies(npc: Uint32) -> Void {
  this.FindProxy(npc).dead = true;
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

// What a body's meshes do and what its brain does as it goes off is the
// engine's.
@wrapMethod(TandemElsewhere)
public static func HideBody(game: GameInstance, body: ref<GameObject>, hide: Bool) -> Void {
  if TandemVmGetInt("a hiding") == 0 {
    wrappedMethod(game, body, hide);
  } else if hide {
    TandemVmSetInt("absent hides", TandemVmGetInt("absent hides") + 1);
    VmWaits.Turn(s"hidden:\(EntityID.GetHash(body.GetEntityID()))");
  }
}

@addMethod(TandemNpcs)
public func VmTestSeatless(body: ref<NPCPuppet>) -> Void {
  let proxy = new TandemNpcProxy();
  proxy.seatWaits = true;
  TandemVisibility.Absent(GetGameInstance(), body, true, false, true);
  TandemVmAssert(body.VmTestNoCollision(), "out of the way while it waits");
  this.ShowSeatless(proxy, body);
  TandemVmAssert(!proxy.seatWaits, "it waits no more");
}

@addMethod(TandemNpcs)
public func VmTestLent(own: ref<NPCPuppet>, npc: Uint32) -> Void {
  ArrayPush(this.m_lendable, own.GetEntityID());
  ArrayPush(this.m_lentIds, own.GetEntityID());
  ArrayPush(this.m_lentProxies, npc);
  this.LendNear();
}

@addMethod(TandemNpcs)
public func VmTestCheckHeld() -> Void {
  this.ForgetGoneIds();
}

// The states a body is shown, as told: its high level on its blackboard.
@wrapMethod(NPCStatesComponent)
public final func TandemFollow(high: gamedataNPCHighLevelState, upper: gamedataNPCUpperBodyState, stance: gamedataNPCStanceState) -> Void {
  let body = TandemVmGet("follows") as VmNpc;
  if !IsDefined(body) {
    wrappedMethod(high, upper, stance);
    return;
  }
  body.GetPuppetStateBlackboard().SetInt(GetAllBlackboardDefs().PuppetState.HighLevel, EnumInt(high));
}

// A proxy whose body is the game's own goes (Rebody, CheckProxies).
@addMethod(TandemNpcs)
public func VmTestDispose(npc: Uint32, id: EntityID) -> Void {
  let proxy = new TandemNpcProxy();
  proxy.npc = npc;
  proxy.id = id;
  proxy.native = true;
  this.Dispose(proxy);
}

@addMethod(TandemNpcs)
public func VmTestActs() -> Int32 {
  return ArraySize(this.m_heldActs);
}

// (Past the wrap, the game's own reads the hit's attack: none here, it would
// fail the test.)
@addMethod(NPCPuppet)
public func VmCarHits(evt: ref<gameVehicleHitEvent>) -> Bool {
  return this.OnVehicleHit(evt);
}

@addMethod(NPCPuppet)
public func VmTestNoCollision() -> Bool {
  return this.m_disableCollisionRequested;
}

// Its own time and its shapes, the engine's: whether it is stopped.
@wrapMethod(TandemVisibility)
private static func Freeze(npc: ref<NPCPuppet>) -> Void {
  TandemVmSetInt(s"frozen:\(EntityID.GetHash(npc.GetEntityID()))", 1);
}

@wrapMethod(TandemVisibility)
private static func IsFrozen(npc: ref<NPCPuppet>) -> Bool {
  return TandemVmGetInt(s"frozen:\(EntityID.GetHash(npc.GetEntityID()))") == 1;
}

@wrapMethod(TandemVisibility)
private static func Thaw(npc: ref<NPCPuppet>) -> Void {
  TandemVmSetInt(s"frozen:\(EntityID.GetHash(npc.GetEntityID()))", 0);
}

// Its targeting components as last switched (their Toggle is the engine's).
@wrapMethod(TandemVisibility)
private static func PartsOff(npc: ref<NPCPuppet>) -> array<ref<IComponent>> {
  if TandemVmGetInt("a hiding") == 0 {
    return wrappedMethod(npc);
  }
  TandemVmSetInt("no target", TandemVmGetInt("no target") + 1);
  return [];
}

@addMethod(TandemVisibility)
public func VmTestAbsent(body: ref<GameObject>, gone: Bool) -> Void {
  this.NoteAbsent(body, gone, false);
}

// One part of it we switched off (a component of the engine's: counted as it
// is switched on again).
@addMethod(TandemVisibility)
public func VmTestPartOff(body: ref<GameObject>) -> Void {
  let off: array<ref<IComponent>>;
  ArrayPush(off, new TargetingComponent());
  this.KeepParts(body, off, false, false);
}

@addMethod(TandemVisibility)
public func VmTestPartsBack(body: ref<GameObject>) -> Void {
  this.PartsBack(body);
}

@replaceMethod(TandemVisibility)
private static func PartOn(part: ref<IComponent>) -> Void {
  TandemVmSetInt("parts back", TandemVmGetInt("parts back") + 1);
}

@wrapMethod(TandemVisibility)
private static func PartIsOn(part: ref<IComponent>) -> Bool {
  return TandemVmGetInt("a part off") == 0 ? wrappedMethod(part) : TandemVmGetInt("part on") == 1;
}

@wrapMethod(TandemVisibility)
private static func Sits(npc: ref<NPCPuppet>) -> Bool {
  return TandemVmGetInt("a part off") == 0 ? wrappedMethod(npc) : TandemVmGetInt("a seat") == 1;
}

@addMethod(TandemVisibility)
public func VmTestCheckBack(now: Float) -> Void {
  this.CheckBack(now);
}

@addMethod(TandemVisibility)
public func VmTestAgain(now: Float) -> Void {
  this.m_now = now;
  this.HideAbsentAgain(now);
}

@addMethod(TandemVisibility)
public func VmTestAbsentCount() -> Int32 {
  return ArraySize(this.m_absent);
}

@wrapMethod(TandemProxies)
public static func Pacify(npc: ref<ScriptedPuppet>) -> String {
  return TandemVmGetInt("a hiding") == 0 ? wrappedMethod(npc) : "";
}

@wrapMethod(TandemProxies)
public static func Wake(npc: ref<ScriptedPuppet>) -> String {
  return TandemVmGetInt("a hiding") == 0 ? wrappedMethod(npc) : "";
}

@wrapMethod(PlayerPuppet)
public final static func GetSceneTier(playerPuppet: wref<PlayerPuppet>) -> Int32 {
  return TandemVmGetInt("our tier") != 0 ? TandemVmGetInt("our tier") : wrappedMethod(playerPuppet);
}

@wrapMethod(TandemNpcs)
public static func StoodInFor(game: GameInstance, body: ref<ScriptedPuppet>) -> Bool {
  return TandemVmGetInt("a copy stands in") != 0 || wrappedMethod(game, body);
}

// One out of the way, as Absent has it: a rider's (`moves`), or ours with its
// time stopped.
@addMethod(TandemVisibility)
public func VmTestAway(body: ref<GameObject>, moves: Bool) -> Void {
  this.NoteAbsent(body, true, moves);
  this.KeepParts(body, [], false, !moves);
}

// How long each waited for its turn at most (in frames), between "from" and
// the end; how many had theirs in one frame.
public abstract class VmWaits {
  public static func Turn(name: String) -> Void {
    let frame = TandemVmGetInt("frame");
    let before = Max(TandemVmGetInt(name), TandemVmGetInt("from"));
    let kind = StrBeforeFirst(name, ":");
    TandemVmSetInt("longest " + kind, Max(TandemVmGetInt("longest " + kind), frame - before));
    TandemVmSetInt(name, frame);
    let now = s"\(kind) in \(frame)";
    TandemVmSetInt(now, TandemVmGetInt(now) + 1);
    TandemVmSetInt("most " + kind, Max(TandemVmGetInt("most " + kind), TandemVmGetInt(now)));
  }
}

// None in a scene, each asked about once a look.
public class VmScenesAsked extends SceneSystemInterface {
  public func IsEntityInScene(entityId: EntityID) -> Bool {
    let name = s"looked:\(EntityID.GetHash(entityId))";
    if TandemVmGetInt(name) != TandemVmGetInt("frame") {
      VmWaits.Turn(name);
    }
    return false;
  }
}

// Every entity in a scene.
public class VmScenes extends SceneSystemInterface {
  public func IsEntityInScene(entityId: EntityID) -> Bool {
    return true;
  }
}

public abstract class VmLedgerTeleports {
  public static func Of(body: ref<GameObject>) -> Int32 {
    return FromVariant<Int32>(TandemVmNative(body, "teleports"));
  }
}
