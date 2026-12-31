// scripts/tandem/HostWorld.reds' TandemJoinSave outside the game: a join
// from in game held until our own world can be saved (progress::JoinHoldOf,
// its doctest in tests/saving_test.cpp), then made once, whatever is asked
// again or dropped meanwhile. A join 0.9 s after a load went on at once, the
// whole session without the host's world (instance c, 2026-12-27).

public abstract class VmStubsJoinSave {
  // As core/src/progress.cpp; the locks of a kind that lasts: Combat, Scene.
  public static func TandemSaveRules_JoinHoldOf(waited: Float, sinceLoad: Float, home: Int32, pending: Bool, session: Bool, locks: array<String>) -> Int32 {
    let blocked = ArraySize(locks) > 0;
    let lasting = session || (sinceLoad >= 15.0 && (ArrayContains(locks, "Combat") || ArrayContains(locks, "Scene")));
    let way = home == 4 || home == 5 || (home == 3 && pending);
    if way && waited < 30.0 && !(lasting && home == 5) {
      return 0;
    }
    if !blocked && !way {
      return 1;
    }
    if !way && !lasting && waited < 30.0 && (waited < 10.0 || sinceLoad < 15.0) {
      return 0;
    }
    return 2;
  }

  public static func TandemWorldOverlay_JoinStamp() -> Uint64 {
    return 77ul;
  }

  public static func TandemWorldOverlay_JoinStampDrop() -> Void {
    TandemVmSetInt("stampDrops", TandemVmGetInt("stampDrops") + 1);
  }
}

public class VmJoinSave extends TandemJoinSave {
  public let vmAsked: Int32;

  protected func AskSave() -> Void {
    this.vmAsked += 1;
  }

  public func VmWord(success: Bool) -> Void {
    let locks: array<gameSaveLock>;
    this.OnJoinSaved(success, locks);
  }
}

public class VmJoinSystem extends TandemSystem {
  public let vmLocks: array<String>;
  public let vmSince: Float;
  public let vmJoined: String;

  public func SaveLockReasons() -> array<String> {
    return this.vmLocks;
  }

  public func SaveLockNames() -> String {
    return ArraySize(this.vmLocks) > 0 ? this.vmLocks[0] : "none";
  }

  public func SinceAttach() -> Float {
    return this.vmSince;
  }

  public func JoinAfterSave(kind: Int32, target: String, saved: Bool) -> Void {
    this.vmJoined += s"\(kind) \(target) \(saved);";
  }
}

public abstract class TandemVmTestJoinSave {
  private static func Join(system: ref<VmJoinSystem>, lock: String, since: Float) -> ref<VmJoinSave> {
    TandemVmSetInt("savesOn", 1);
    TandemVmSetInt("homeStep", 1);
    ArrayClear(system.vmLocks);
    if StrLen(lock) > 0 {
      ArrayPush(system.vmLocks, lock);
    }
    system.vmSince = since;
    let join = new VmJoinSave();
    join.Start(GetGameInstance());
    TandemVmAssert(join.SaveThenJoin(system, 1, "192.0.2.1", 100.0), "held for the save");
    return join;
  }

  // `after` s from the join's asking.
  private static func Tick(join: ref<VmJoinSave>, system: ref<VmJoinSystem>, after: Float) -> Void {
    system.vmSince += after;
    join.Tick(system, 100.0 + after);
  }

  // 0.9 s after the load, the game's lock still on.
  public static func TestJustAfterALoad() -> Void {
    let system = new VmJoinSystem();
    let join = TandemVmTestJoinSave.Join(system, "Scene", 0.9);
    TandemVmTestJoinSave.Tick(join, system, 0.1);
    TandemVmEqualInt(join.vmAsked, 0, "no save asked under a lock");
    TandemVmEqualStr(system.vmJoined, "", "the join waits");
    ArrayClear(system.vmLocks);
    TandemVmTestJoinSave.Tick(join, system, 4.0);
    TandemVmEqualInt(join.vmAsked, 1, "the lock gone: saved");
    TandemVmEqualStr(system.vmJoined, "", "not before its word");
    join.VmWord(true);
    TandemVmTestJoinSave.Tick(join, system, 4.3);
    TandemVmEqualStr(system.vmJoined, "1 192.0.2.1 true;", "joined, our own world saved");
    TandemVmTestJoinSave.Tick(join, system, 5.0);
    TandemVmEqualStr(system.vmJoined, "1 192.0.2.1 true;", "once");
  }

  // The last session's gains: given and saved before our own world is.
  public static func TestTheGainsFirst() -> Void {
    let system = new VmJoinSystem();
    let join = TandemVmTestJoinSave.Join(system, "LoadingScreen", 0.9);
    ArrayClear(system.vmLocks);
    TandemVmSetInt("recordPending", 1);
    TandemVmSetInt("homeStep", 4);
    TandemVmTestJoinSave.Tick(join, system, 1.0);
    TandemVmEqualInt(join.vmAsked, 0, "settling: the gains are still to give");
    TandemVmSetInt("homeStep", 5);
    TandemVmTestJoinSave.Tick(join, system, 3.0);
    TandemVmSetInt("homeStep", 6);
    TandemVmSetInt("recordPending", 0);
    TandemVmTestJoinSave.Tick(join, system, 6.0);
    TandemVmEqualInt(join.vmAsked, 0, "given, their save on its way");
    TandemVmSetInt("homeStep", 1);
    TandemVmTestJoinSave.Tick(join, system, 7.0);
    TandemVmEqualInt(join.vmAsked, 1, "saved: our own world now");
  }

  // In a fight long after the load: the join goes on at once, as it did.
  public static func TestAFightIsNotWaitedFor() -> Void {
    let system = new VmJoinSystem();
    let join = TandemVmTestJoinSave.Join(system, "Combat", 300.0);
    TandemVmTestJoinSave.Tick(join, system, 0.1);
    TandemVmEqualStr(system.vmJoined, "1 192.0.2.1 false;", "joined, not saved");
    TandemVmEqualInt(join.vmAsked, 0, "no save asked");
  }

  // Join pressed again in the wait and under the save: the last one is made, once.
  public static func TestAskedAgain() -> Void {
    let system = new VmJoinSystem();
    let join = TandemVmTestJoinSave.Join(system, "LoadingScreen", 0.9);
    TandemVmAssert(join.SaveThenJoin(system, 1, "192.0.2.2", 101.0), "held too, no join past the save");
    ArrayClear(system.vmLocks);
    TandemVmTestJoinSave.Tick(join, system, 2.0);
    TandemVmAssert(join.SaveThenJoin(system, 2, "abc", 102.1), "held under the save");
    TandemVmEqualInt(join.vmAsked, 1, "one save");
    join.VmWord(true);
    TandemVmTestJoinSave.Tick(join, system, 2.3);
    TandemVmEqualStr(system.vmJoined, "2 abc true;", "the last asked, once");
  }

  // A leave, or hosting, in the wait and under the save.
  public static func TestDropped() -> Void {
    let system = new VmJoinSystem();
    let join = TandemVmTestJoinSave.Join(system, "LoadingScreen", 0.9);
    join.Drop();
    ArrayClear(system.vmLocks);
    TandemVmTestJoinSave.Tick(join, system, 2.0);
    TandemVmEqualInt(join.vmAsked, 0, "dropped in the wait: no save");
    let saving = TandemVmTestJoinSave.Join(system, "", 300.0);
    TandemVmEqualInt(saving.vmAsked, 1, "saved at once");
    saving.Drop();
    saving.VmWord(true);
    TandemVmTestJoinSave.Tick(saving, system, 0.3);
    TandemVmEqualStr(system.vmJoined, "", "neither joins");
    TandemVmEqualInt(TandemVmGetInt("stampDrops"), 1, "that save is no session's");
    // And a join after it is one like any other.
    TandemVmAssert(saving.SaveThenJoin(system, 1, "192.0.2.3", 101.0), "held");
    saving.VmWord(true);
    TandemVmTestJoinSave.Tick(saving, system, 1.5);
    TandemVmEqualStr(system.vmJoined, "1 192.0.2.3 true;", "made");
  }
}

public class VmNewVSave extends TandemNewVSave {
  public let vmAsked: Int32;
  public let vmLocks: String;

  protected func AskSave() -> Void {
    this.vmAsked += 1;
  }

  protected func Locks() -> String {
    return this.vmLocks;
  }

  public func VmWord(success: Bool) -> Void {
    let locks: array<gameSaveLock>;
    this.OnNewVSaved(success, locks);
  }
}

// A new V made for the join: on disk before it joins (HostWorld.reds
// TandemNewVSave). One had no save: its way home loaded another V (2026-12-31).
public abstract class TandemVmTestNewVSave {
  private static func Begin(locks: String) -> ref<VmNewVSave> {
    VmScene.Reset();
    TandemVmSetInt("homeStep", 0);
    TandemVmSetInt("recordPending", 0);
    let save = new VmNewVSave();
    save.vmLocks = locks;
    save.Begin(GetGameInstance(), new TandemStorySystem(), 100.0, 180.0);
    return save;
  }

  public static func TestSavedBeforeItJoins() -> Void {
    let save = TandemVmTestNewVSave.Begin("Tier");
    TandemVmEqualInt(save.Step(101.0), 0, "a scene holds saving: waited out");
    TandemVmEqualInt(save.vmAsked, 0, "no save under a lock");
    save.vmLocks = "none";
    TandemVmEqualInt(save.Step(120.0), 0, "asked");
    TandemVmEqualInt(save.Step(121.0), 0, "no word yet");
    save.VmWord(true);
    TandemVmEqualInt(save.Step(122.0), 1, "saved");
    TandemVmEqualInt(save.vmAsked, 1, "once");
  }

  public static func TestNeverHeldForGood() -> Void {
    let locked = TandemVmTestNewVSave.Begin("Tier");
    TandemVmEqualInt(locked.Step(279.0), 0, "under 3 minutes");
    TandemVmEqualInt(locked.Step(281.0), -1, "3 minutes locked: it joins unsaved");
    let silent = TandemVmTestNewVSave.Begin("none");
    TandemVmEqualInt(silent.Step(101.0), 0, "asked");
    TandemVmEqualInt(silent.Step(132.0), -1, "no word in 30 s");
    let failed = TandemVmTestNewVSave.Begin("none");
    failed.Step(101.0);
    failed.VmWord(false);
    TandemVmEqualInt(failed.Step(102.0), -1, "refused by the game");
  }
}

// A V made for a join plays its intro first (JoinCode.reds TandemIntro).
public abstract class TandemVmTestIntro {
  public static func TestWhoseIntroIsNotOver() -> Void {
    TandemVmAssert(TandemIntro.Plays(0, 0, 0), "a new game");
    TandemVmAssert(!TandemIntro.Plays(1, 0, 0), "its lifepath over");
    TandemVmAssert(!TandemIntro.Plays(0, 1, 0), "a save past The Rescue");
    TandemVmAssert(!TandemIntro.Plays(0, 0, 1), "a start that skips the prologue");
  }
}
