// Our own NPCs held back (Npcs.reds SuppressSoon, HoldBackDue).
public abstract class VmStubsHeldBack {
  public static func SceneSystem_GetScriptInterface() -> ref<SceneSystemInterface> {
    return null;
  }

  // NPC 77 is another game's of the placed entity below.
  public static func TandemRegions_PlacedOf(npc: Uint32) -> EntityID {
    return EntityID.FromHash(npc == 77u ? 4294977097ul : 0ul);
  }

  public static func TandemRegions_PlacedFree(npc: Uint32, entry: EntityID, ours: array<EntityID>, alone: Bool) -> EntityID {
    return entry;
  }

  public static func TandemRegions_Placed(npc: Uint32, entity: EntityID) -> Void {}

  // twins::StandsFor, for one of ours alone in its entry: nearest first.
  public static func TandemRegions_StandsFor(theirEntities: array<EntityID>, theirPlaces: array<Vector4>, theirHere: array<Bool>, entry: EntityID, ourPlaces: array<Vector4>, self: Int32) -> Int32 {
    let i = 0;
    let n = 0;
    while i < ArraySize(theirEntities) {
      if theirEntities[i] == entry {
        if n == self {
          if !theirHere[i] {
            return 1;
          }
          return Vector4.Distance(theirPlaces[i], ourPlaces[self]) < 2.5 ? 3 : 2;
        }
        n += 1;
      }
      i += 1;
    }
    return 0;
  }

  // core/src/npcs.cpp as is (kStandInWait 1.5, kHoldFresh 1, kHoldInSight 20,
  // kEmptyWait 1).
  public static func TandemNpcRules_AdmitPlaced(stands: Int32, unplaced: Bool, assumeTogether: Bool, covered: Bool, ridesUnshared: Bool, engaged: Bool, vendorBuried: Bool, alone: Float) -> Int32 {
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
    return 5;
  }

  public static func TandemNpcRules_HoldsNow(waited: Float, seen: Bool, beside: Bool) -> Bool {
    return waited >= 1.0 && (!seen || beside || waited >= 20.0);
  }

  public static func TandemNpcRules_StandInWaits(ours: Float) -> Bool {
    return ours >= 0.0 && ours < 1.0;
  }

  public static func TandemNpcRules_StandInHere(since: Float) -> Bool {
    return since >= 0.3;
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

  public static func TandemNpcRules_Released(stands: Int32, empty: Float) -> Bool {
    return stands < 2 && empty >= 1.0;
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
    // Its body is here (a proxy the session shares: StandIns.reds).
    VmShared.Add(77u, 60.0);
    VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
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

  // Its stand-in is shared with us and its body is not here (late, or it
  // never comes): ours stays where it stands, never announced beside it, and
  // goes as that body is there.
  public static func TestNeverAnEmptyPost() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul));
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

  // Held back for its stand-in, then that one goes (its game left): ours is
  // back a second later, and shared.
  public static func TestBackWhenItsStandInGoes() -> Void {
    let npcs = TandemVmTestHeldBack.Begin(1, 0);
    let own = VmScene.Npc(4294977097ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    own.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    VmShared.Add(77u, 60.0);
    let body = VmScene.Npc(9802ul, t"Character.Test", new Vector4(60.0, 0.0, 0.0, 1.0));
    npcs.VmTestProxy(77u, EntityID.FromHash(9802ul));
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
  this.ReleaseHeld();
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
public func VmTestTakenOver(npc: ref<NPCPuppet>, id: Uint32) -> Void {
  this.VmTestOurs(npc, id, false);
  ArrayLast(this.m_known).managed = true;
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
