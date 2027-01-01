// Our own NPCs held back (Npcs.reds SuppressSoon, HoldBackDue).
public abstract class VmStubsHeldBack {
  // (A test's own: VmScenes, tests/scripts/Ledger.reds.)
  public static func SceneSystem_GetScriptInterface() -> ref<SceneSystemInterface> {
    return TandemVmGet("scenes") as SceneSystemInterface;
  }

  // NPC 77 is another game's of the placed entity below.
  public static func TandemRegions_PlacedOf(npc: Uint32) -> EntityID {
    if npc >= 80u && npc < 83u && TandemVmGetInt("a corner") == 1 {
      return EntityID.FromHash(4294977999ul);
    }
    if npc >= 5000u && TandemVmGetInt("cost stand-ins") == 1 {
      return EntityID.FromHash(4294980000ul + Cast<Uint64>(npc));
    }
    return EntityID.FromHash(npc == 77u ? 4294977097ul : 0ul);
  }

  public static func TandemRegions_PlacedFree(npc: Uint32, entry: EntityID, ours: array<EntityID>, alone: Bool) -> EntityID {
    return entry;
  }

  public static func TandemRegions_Placed(npc: Uint32, entity: EntityID) -> Void {}

  // twins::StandsFor, those of `self`'s entry: the nearest posts first, one
  // for one.
  public static func TandemRegions_StandsFor(theirEntities: array<EntityID>, theirPosts: array<Vector4>, theirPlaces: array<Vector4>, theirHere: array<Bool>, ourEntries: array<EntityID>, ourPosts: array<Vector4>, ourOut: array<Bool>, self: Int32, ourPlace: Vector4) -> Int32 {
    if TandemVmGetInt("cost stand-ins") == 1 {
      return VmStubsHeldBack.OneStandsFor(theirEntities, theirHere, ourEntries[self]);
    }
    let theirs: array<Int32>;
    let ours: array<Int32>;
    let found = true;
    while found {
      let best = 1000000.0;
      let by = -1;
      let one = -1;
      let t = 0;
      while t < ArraySize(theirPosts) {
        let o = 0;
        while o < ArraySize(ourPosts) && theirEntities[t] == ourEntries[self] && !ArrayContains(theirs, t) {
          let far = Vector4.Distance(theirPosts[t], ourPosts[o]);
          if ourEntries[o] == ourEntries[self] && !ourOut[o] && !ArrayContains(ours, o) && far < best {
            best = far;
            by = t;
            one = o;
          }
          o += 1;
        }
        t += 1;
      }
      if by >= 0 && one == self {
        if !theirHere[by] {
          return 1;
        }
        return Vector4.Distance(theirPlaces[by], ourPlace) < 2.5 ? 3 : 2;
      }
      found = by >= 0;
      ArrayPush(theirs, by);
      ArrayPush(ours, one);
    }
    return 0;
  }

  // Each alone in its entry, its stand-in beside it: the plugin's work is no
  // script's (Cost.reds counts scripts).
  private static func OneStandsFor(theirEntities: array<EntityID>, theirHere: array<Bool>, entry: EntityID) -> Int32 {
    let i = ArrayFindFirst(theirEntities, entry);
    return i < 0 ? 0 : theirHere[i] ? 3 : 1;
  }

  // core/src/npcs.cpp as is (kStandInWait 1.5, kHoldFresh 1, kHoldInSight 20,
  // kEmptyWait 1).
  public static func TandemNpcRules_AdmitPlaced(stands: Int32, unplaced: Bool, assumeTogether: Bool, covered: Bool, theirWorld: Bool, ridesUnshared: Bool, engaged: Bool, vendorBuried: Bool, alone: Float) -> Int32 {
    if unplaced && !assumeTogether {
      return 0;
    }
    if covered && ridesUnshared {
      return 1;
    }
    if vendorBuried {
      return 3;
    }
    if stands >= 2 {
      return 4;
    }
    if stands == 1 || (covered && !engaged && alone < 1.5) {
      return 0;
    }
    if covered && !engaged && theirWorld {
      return 2;
    }
    return 5;
  }

  public static func TandemNpcRules_HoldsNow(waited: Float, seen: Bool, beside: Bool) -> Bool {
    return waited >= 1.0 && (!seen || beside || waited >= 20.0);
  }

  public static func TandemNpcRules_StandInWaits(ours: Float) -> Bool {
    return ours >= 0.0 && ours < 1.0;
  }

  public static func TandemNpcRules_StandInHere(since: Float) -> Bool {
    return since >= 0.6;
  }

  public static func TandemNpcRules_TwinCandidate(dead: Bool, down: Bool, managed: Bool) -> Bool {
    return !dead && !down && !managed;
  }

  public static func TandemNpcRules_OneTooMany(standIns: Int32, ours: Int32) -> Bool {
    return ours > 0 && standIns > ours;
  }

  public static func TandemNative_TakeNpcEvents() -> array<TandemNpcEvent> {
    let none: array<TandemNpcEvent>;
    return none;
  }

  public static func TandemNpcRules_Released(stands: Int32, empty: Float, theirWorld: Bool) -> Bool {
    return stands < 2 && empty >= 1.0 && !(theirWorld && stands == 0);
  }

  public static func TandemNpcRules_TheirPeople() -> Float {
    return 80.0;
  }

  public static func TandemNpcRules_TheirWorld(covered: Bool, near: Bool, story: Bool) -> Bool {
    return covered && (near || story);
  }

  public static func TandemNpcRules_TakeWaits(body: Bool, coming: Bool, waited: Float) -> Bool {
    return !body && coming && waited < 1.5;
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
  if ArrayContains(this.m_hiddenIds, id) {
    return;
  }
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
    TandemVmSetInt("cover far", 0);
    TandemVmSetInt("note held", 1);
    TandemVmSetInt("note follow", 0);
    TandemVmSetInt("one entry", 0);
    TandemVmSetInt("deaths", 0);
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
    // Its body is here (a proxy the session shares: StandIns.reds).
    VmShared.Add(77u, 60.0);
    VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul)).seenAt = 0.1;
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

  // Its stand-in is shared with us and its body is not here (late, or it
  // never comes): ours stays where it stands, never announced beside it, and
  // goes as that body is there.
  // The game gives a known id to another body (StandIns.Index): its entry
  // and its post are the new one's, not the old body's.
  public static func TestAnIdOnAnotherBodyStartsAnew() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let first = VmScene.Npc(9870ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestStandsFor(first, EntityID.FromHash(4294977097ul));
    let second = VmScene.Npc(9870ul, t"Character.Test", new Vector4(-40.0, 30.0, 0.0, 1.0));
    npcs.VmTestStandsFor(second, EntityID.FromHash(4294988888ul));
    TandemVmAssert(npcs.VmTestStandsEntry(second.GetEntityID()) == EntityID.FromHash(4294988888ul), "the new body's entry");
    TandemVmAssert(Vector4.Distance(npcs.VmTestStandsPost(second.GetEntityID()), new Vector4(-40.0, 30.0, 0.0, 1.0)) < 0.1, "and its post");
    npcs.VmTestStandsFor(second, EntityID.FromHash(4294988888ul));
    TandemVmAssert(npcs.VmTestStandsEntry(second.GetEntityID()) == EntityID.FromHash(4294988888ul), "the same body again: kept");
  }

  public static func TestNeverAnEmptyPost() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul)).seenAt = 0.1;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.5);
    npcs.VmTestShare(9.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "nobody stands there: ours stays");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "not announced as another");
    VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestShare(9.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "its stand-in is here: held back at once");
  }

  // Covered by the host's region, and that game has nobody at the post (90 m
  // from its V, its people streamed in to 85): ours to share after a moment.
  public static func TestCoveredWithNobody() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(2, 1);
    TandemVmSetInt("cover far", 90);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.2);
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "a moment for that game's own to come");
    npcs.VmTestShare(2.6);
    TandemVmAssert(StrContains(TandemVmGetStr("spawn"), "Character.Test at 60 0 0"), "announced: nobody else has it");
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "never hidden");
  }

  // Our own copy just streamed in where another game's is announced: that
  // one is asked for once ours may go, so the two never stand there
  // together; what comes about it meanwhile keeps its place behind it. None
  // of ours there: at once.
  public static func TestItsStandInWaitsForOurs() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    TandemVmSetInt("note follow", 1);
    TandemVmSetStr("followed", "");
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    npcs.VmTestAbout(77u, 1, 60.5);
    npcs.VmTestAbout(78u, 1, 80.0);
    npcs.VmTestAbout(77u, 4, 60.5);
    npcs.VmTestFollow(1.5);
    TandemVmEqualStr(TandemVmGetStr("followed"), "78:1;", "the one with nobody of ours there");
    npcs.VmTestFollow(2.1);
    TandemVmEqualStr(TandemVmGetStr("followed"), "78:1;77:1;77:4;", "then the other, and its health");
  }

  // Two of a corner taken over from a player that left are two people: none
  // is the other's twin while there are two of ours to stand in for. A third
  // stand-in for the two: one is.
  public static func TestTwoTakenOverAreTwo() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let i = 0;
    TandemVmSetInt("one entry", 1);
    while i < 2 {
      let own = VmScene.Npc(9821ul + Cast<Uint64>(i), t"Character.Test", new Vector4(60.0 + Cast<Float>(i), 0.0, 0.0, 1.0));
      own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
      let taken = VmScene.Npc(9831ul + Cast<Uint64>(i), t"Character.Test", new Vector4(60.0 + Cast<Float>(i), 0.0, 0.0, 1.0));
      npcs.VmTestTakenOver(taken, 31u + Cast<Uint32>(i));
      i += 1;
    }
    npcs.VmTestShare(1.0);
    TandemVmAssert(npcs.VmTestRuns(31u) && npcs.VmTestRuns(32u), "both ours to run");
    TandemVmAssert(!npcs.VmTestMayGiveWay(31u), "two for two");
    let third = VmScene.Npc(9833ul, t"Character.Test", new Vector4(61.0, 0.0, 0.0, 1.0));
    npcs.VmTestTakenOver(third, 33u);
    npcs.VmTestShare(1.1);
    TandemVmAssert(npcs.VmTestMayGiveWay(31u), "three for two");
    TandemVmSetInt("one entry", 0);
  }

  // The host's V near: its world has nobody at that post (a camp it cleared,
  // a place a quest emptied). Ours goes, is not shared and does not come back
  // while it is there; past its people it is ours to share.
  public static func TestTheirWorldHasNobody() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(2, 1);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "that player may have just come: a moment");
    npcs.VmTestShare(2.6);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "empty there: empty here");
    npcs.VmTestFaded(own.GetEntityID());
    npcs.VmTestRelease(3.0);
    npcs.VmTestRelease(9.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "and stays so");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "never shared");
    TandemVmSetInt("cover far", 90);
    npcs.VmTestRelease(10.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "that game may not have its own loaded: back");
  }

  // One of the story's (a guest's own Judy): never shared in the host's
  // region, however far its V.
  public static func TestStoryPeopleStayTheirWorlds() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(2, 1);
    TandemVmSetInt("cover far", 90);
    TandemVmSetInt("story people", 1);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.6);
    // (Held back at once, a story's: in sight or in a fight too.)
    npcs.VmTestRelease(4.0);
    npcs.VmTestRelease(9.0);
    npcs.VmTestShare(9.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "held back");
    TandemVmEqualStr(TandemVmGetStr("spawn"), "", "never shown to the host");
    TandemVmSetInt("story people", 0);
  }

  // Knocked out by a partner: its proxy lies there, off the session's record.
  // Ours stays out (it stood up again beside its own body).
  public static func TestKnockedOutStandsIn() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    let proxy = npcs.VmTestProxy(77u, EntityID.FromHash(9802ul));
    proxy.seenAt = 0.1;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.1);
    npcs.VmTestFaded(own.GetEntityID());
    proxy.down = true;
    ArrayClear(VmShared.Get().npcs);
    npcs.VmTestRelease(3.0);
    npcs.VmTestRelease(9.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "it lies there: ours stays out");
  }

  // Handed to us before its body is here: taken once it is, not refused.
  public static func TestTakenOnceItsBodyIsHere() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    TandemVmSetInt("note take", 1);
    TandemVmSetStr("takes", "");
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul)).seenAt = 0.1;
    npcs.VmTestHand(77u, 1.0);
    npcs.VmTestHandLate(1.5);
    TandemVmEqualStr(TandemVmGetStr("takes"), "", "its body is on its way");
    VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestHandLate(1.9);
    TandemVmEqualStr(TandemVmGetStr("takes"), "77;", "taken");
    npcs.VmTestHand(78u, 2.0);
    TandemVmEqualStr(TandemVmGetStr("takes"), "77;78;", "nothing of it here or coming: answered at once");
    // One that goes to another player while it waits is not ours to take.
    npcs.VmTestProxy(79u, EntityID.FromHash(9803ul));
    npcs.VmTestHand(79u, 3.0);
    TandemVmSetInt("npc owner", 3);
    VmScene.Npc(9803ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestHandLate(3.2);
    TandemVmSetInt("npc owner", 0);
    npcs.VmTestHandLate(3.4);
    TandemVmEqualStr(TandemVmGetStr("takes"), "77;78;", "handed on meanwhile: dropped");
    TandemVmSetInt("note take", 0);
  }

  // Three of a corner, two of them ours to run, the third held back: its
  // stand-in, looked for, takes neither of the two.
  public static func TestTheTwoWeRunStay() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    TandemVmSetInt("one entry", 1);
    let first = VmScene.Npc(9841ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    let second = VmScene.Npc(9842ul, t"Character.Test", new Vector4(61.0, 0.0, 0.0, 1.0));
    let third = VmScene.Npc(9843ul, t"Character.Test", new Vector4(62.0, 0.0, 0.0, 1.0));
    first.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    second.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    third.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    npcs.VmTestShare(1.0);
    npcs.VmTestUnshare(third);
    let taken = VmScene.Npc(9844ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestTakenOver(taken, 41u);
    npcs.VmTestPost(41u, 62.0);
    npcs.VmTestStandsRound(1.2);
    TandemVmAssert(!npcs.VmTestStoodIn(first), "the first stays");
    TandemVmAssert(!npcs.VmTestStoodIn(second), "the second too");
    let other = VmScene.Npc(9845ul, t"Character.Test", new Vector4(61.0, 0.0, 0.0, 1.0));
    npcs.VmTestTakenOver(other, 42u);
    npcs.VmTestStandsRound(1.3);
    TandemVmAssert(npcs.VmTestStoodIn(first) || npcs.VmTestStoodIn(second), "a second stand-in: one of the two is it");
  }

  // The test reset deletes one we announced that came back from another
  // player on a body we spawned, never one of our own world.
  public static func TestTheResetDeletesOneHandedBack() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    npcs.VmTestYou(1u);
    let own = VmScene.Npc(9846ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    npcs.VmTestOurs(own, 912u, false);
    TandemVmEqualInt(npcs.DeleteInheritedForTests(), 0, "our own world's stays");
    let back = VmScene.Npc(9847ul, t"Character.Test", new Vector4(6.0, 0.0, 0.0, 1.0));
    npcs.VmTestTakenOver(back, 913u);
    TandemVmEqualInt(npcs.DeleteInheritedForTests(), 1, "the one handed back goes");
  }

  // Its stand-in died here and its body is gone: ours is that person, kept
  // out for the ledger, never shown again.
  public static func TestTheDeadStayOut() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    npcs.VmTestLedger();
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    let body = VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul)).seenAt = 0.1;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.1);
    npcs.VmTestFaded(own.GetEntityID());
    TandemVmSetInt("deaths", 1);
    TandemVmRemove(body);
    ArrayClear(VmShared.Get().npcs);
    npcs.VmTestRelease(3.0);
    npcs.VmTestRelease(9.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "kept out");
    TandemVmSetInt("deaths", 0);
  }

  // Three of a corner held back for a partner's three; one of theirs is
  // killed and its body goes. The other two are alive: once that partner
  // leaves, two of ours are back, one stays out for the dead.
  public static func TestOneDeadOfThree() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    npcs.VmTestLedger();
    TandemVmSetInt("one entry", 1);
    TandemVmSetInt("a corner", 1);
    let theirs: array<ref<VmNpc>>;
    let i = 0;
    while i < 3 {
      let at = new Vector4(60.0 + Cast<Float>(i), 0.0, 0.0, 1.0);
      let own = VmScene.Npc(9851ul + Cast<Uint64>(i), t"Character.Test", at);
      own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
      let body = VmScene.Npc(9861ul + Cast<Uint64>(i), t"Character.Test", at);
      body.vmUnlisted = true;
      ArrayPush(theirs, body);
      let proxy = npcs.VmTestProxy(80u + Cast<Uint32>(i), body.GetEntityID());
      proxy.seenAt = 0.1;
      proxy.post = at;
      i += 1;
    }
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 3, "three for three");
    npcs.VmTestFadeHeld();
    TandemVmSetInt("deaths", 1);
    // The last of them, so that the living ones' copies are looked at first.
    TandemVmRemove(theirs[2]);
    npcs.VmTestRelease(3.0);
    npcs.VmTestRelease(3.5);
    npcs.VmTestRelease(4.5);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 3, "two stand there, one is dead");
    TandemVmRemove(theirs[0]);
    TandemVmRemove(theirs[1]);
    npcs.VmTestRelease(5.0);
    npcs.VmTestRelease(6.1);
    npcs.VmTestRelease(7.2);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "two are back, one stays out");
    TandemVmSetInt("deaths", 0);
    TandemVmSetInt("a corner", 0);
  }

  // Held back for its stand-in, then that one goes (its game left): ours is
  // back a second later, and shared.
  public static func TestBackWhenItsStandInGoes() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    let body = VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul)).seenAt = 0.1;
    npcs.VmTestShare(1.0);
    npcs.VmTestShare(2.1);
    npcs.VmTestFaded(own.GetEntityID());
    npcs.VmTestRelease(3.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "held while it stands there");
    TandemVmRemove(body);
    ArrayClear(VmShared.Get().npcs);
    npcs.VmTestRelease(4.0);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 1, "not at once: its body may only be renewed");
    npcs.VmTestRelease(5.1);
    TandemVmEqualInt(npcs.VmTestHeldBack(), 0, "back");
    npcs.VmTestShare(5.2);
    TandemVmAssert(StrContains(TandemVmGetStr("spawn"), "Character.Test at 60 0 0"), "and shared");
  }
}

// Its brain and body back (the engine's), as Suppress above.
@wrapMethod(TandemNpcs)
private func ShowOwn(body: ref<ScriptedPuppet>) -> Void {
  if TandemVmGetInt("note held") == 0 {
    wrappedMethod(body);
  }
}

@addMethod(TandemNpcs)
public func VmTestFaded(id: EntityID) -> Void {
  ArrayPush(this.m_fadedIds, id);
}

@addMethod(TandemNpcs)
public func VmTestRelease(now: Float) -> Void {
  this.m_now = now;
  this.m_stands.Round(now);
  this.ReleaseHeld(0, 1);
}

// Those followed, in order ("note follow").
@wrapMethod(TandemNpcs)
private func FollowEvent(event: TandemNpcEvent, now: Float) -> Void {
  if TandemVmGetInt("note follow") == 0 {
    wrappedMethod(event, now);
    return;
  }
  TandemVmSetStr("followed", TandemVmGetStr("followed") + s"\(event.npc):\(event.kind);");
}

@addMethod(TandemNpcs)
public func VmTestAbout(npc: Uint32, kind: Int32, x: Float) -> Void {
  let event: TandemNpcEvent;
  event.npc = npc;
  event.kind = kind;
  event.record = t"Character.Test";
  event.x = x;
  ArrayPush(this.m_waiting, event);
}

@addMethod(TandemNpcs)
public func VmTestFollow(now: Float) -> Void {
  this.m_now = now;
  this.m_stands.Round(now);
  this.FollowEvents(now);
}

@addMethod(TandemNpcs)
public func VmTestYou(you: Uint32) -> Void {
  this.m_you = you;
}

@addMethod(TandemNpcs)
public func VmTestTakenOver(npc: ref<NPCPuppet>, id: Uint32) -> Void {
  this.VmTestOurs(npc, id, false);
  ArrayLast(this.m_known).managed = true;
  ArrayLast(this.m_known).post = npc.GetWorldPosition();
}

@addMethod(TandemNpcs)
public func VmTestMayGiveWay(npc: Uint32) -> Bool {
  let none: array<ref<TandemTwinPending>>;
  return this.MayGiveWay(this.FindNpc(npc), none);
}

@addMethod(TandemNpcs)
public func VmTestRuns(npc: Uint32) -> Bool {
  return IsDefined(this.FindNpc(npc));
}

@wrapMethod(TandemLedger)
public static func QuestNpc(npc: ref<ScriptedPuppet>) -> Bool {
  return TandemVmGetInt("story people") == 1 || wrappedMethod(npc);
}

// Those taken, in order ("note take").
@wrapMethod(TandemNpcs)
private func Take(event: TandemRegionEvent) -> Void {
  if TandemVmGetInt("note take") == 0 {
    wrappedMethod(event);
    return;
  }
  TandemVmSetStr("takes", TandemVmGetStr("takes") + s"\(event.npc);");
}

@addMethod(TandemNpcs)
public func VmTestHand(npc: Uint32, now: Float) -> Void {
  let event: TandemRegionEvent;
  event.kind = 2;
  event.npc = npc;
  this.m_now = now;
  this.TakeOrWait(event, now);
}

@addMethod(TandemNpcs)
public func VmTestHandLate(now: Float) -> Void {
  this.m_now = now;
  this.TakeLate();
}

@addMethod(TandemNpcs)
public func VmTestStandsRound(now: Float) -> Void {
  this.m_now = now;
  this.m_stands.Round(now);
}

// Ours no more, held back.
@addMethod(TandemNpcs)
public func VmTestUnshare(npc: ref<NPCPuppet>) -> Void {
  let known = this.Find(npc.GetEntityID());
  if IsDefined(known) {
    this.ForgetKnown(known.npc);
  }
  ArrayPush(this.m_hiddenIds, npc.GetEntityID());
}

@addMethod(TandemNpcs)
public func VmTestStoodIn(npc: ref<NPCPuppet>) -> Bool {
  let known = this.Find(npc.GetEntityID());
  return IsDefined(known) && this.StoodInHere(known, npc);
}

@addMethod(TandemNpcs)
public func VmTestPost(npc: Uint32, x: Float) -> Void {
  this.FindNpc(npc).post = new Vector4(x, 0.0, 0.0, 1.0);
}

@addMethod(TandemNpcs)
public func VmTestFadeHeld() -> Void {
  for id in this.m_hiddenIds {
    ArrayPush(this.m_fadedIds, id);
  }
}

@addMethod(TandemNpcs)
public func VmTestStandsFor(npc: ref<NPCPuppet>, entry: EntityID) -> Int32 {
  return this.m_stands.For(npc, entry);
}

@addMethod(TandemNpcs)
public func VmTestStandsEntry(id: EntityID) -> EntityID {
  return this.m_stands.EntryOf(id);
}

@addMethod(TandemNpcs)
public func VmTestStandsPost(id: EntityID) -> Vector4 {
  return this.m_stands.VmPost(id);
}

@addMethod(TandemStandIns)
public func VmPost(id: EntityID) -> Vector4 {
  let i = ArrayFindFirst(this.m_ids, id);
  return i >= 0 ? this.m_posts[i] : new Vector4(0.0, 0.0, 0.0, 0.0);
}
