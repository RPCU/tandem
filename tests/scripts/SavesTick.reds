// scripts/tandem/Saves.reds outside the game: a guest's way out of a
// session tick by tick (TandemSaves.Tick, CheckpointTick, ExitOwes) against
// core's saves rules (TandemSaveRules, core/src/progress.cpp). The leave
// steps themselves (progress::Leave, state over time) answer what the test
// sets: "leaveStep", "leaveAction"; what LeaveTick was asked is kept
// ("leaveTick").

public abstract class VmStubsSavesTick {
  // As core/src/progress.cpp (LeaveStep: 0 solo, 1 session, 2 cleaning,
  // 3 waiting, 4 saving, 5 loading, 6 dirty).
  public static func TandemSaveRules_ExitOwes(guest: Bool, step: Int32, owed: Bool) -> Bool {
    return guest || step == 2 || step == 3 || step == 4 || step == 6 || owed;
  }

  public static func TandemSaveRules_OfferEnds(offering: Bool, guest: Bool, now: Float, until: Float) -> Bool {
    return offering && (guest || now > until);
  }

  public static func TandemSaveRules_SessionAgain(guest: Bool, step: Int32) -> Bool {
    return guest && step != 1;
  }

  public static func TandemSaveRules_SavesIdle(guest: Bool, step: Int32, exit: Int32) -> Bool {
    return !guest && (step == 0 || step == 5 || step == 6) && exit == 0;
  }

  public static func TandemSaveRules_SayLeft(left: Int32, before: Int32, said: Bool) -> Bool {
    return left != before || !said;
  }

  public static func TandemSaveRules_AsksGameLocks(guest: Bool, step: Int32) -> Bool {
    return !guest && step == 3;
  }

  public static func TandemSaveRules_OffersSave(wanted: Bool, mode: Int32) -> Bool {
    return !wanted && mode == 0;
  }

  // LeaveAction: 5 save failed, 6 gave up, 7 dirty; kLeftStory 1.
  public static func TandemSaveRules_NoticeOf(action: Int32, wanted: Bool, left: Int32) -> Int32 {
    if action == 5 {
      return wanted ? 0 : 1;
    }
    if action == 6 {
      return wanted ? 0 : 2;
    }
    if action == 7 {
      return left != 1 ? 3 : 0;
    }
    return 0;
  }

  public static func TandemSaveRules_CheckpointDue(minutes: Int32, underway: Bool, step: Int32, guest: Bool, now: Float, at: Float) -> Bool {
    if minutes <= 0 || underway || step != 1 || !guest {
      return false;
    }
    return !(now - at < Cast<Float>(minutes) * 60.0);
  }

  public static func TandemProgress_LeaveTick(now: Float, session: Bool, chosen: Bool, left: Int32, blocked: Bool, saved: Int32, save: Bool, settling: Bool, joining: Bool, hosting: Bool) -> Int32 {
    TandemVmSetStr("leaveAgain", s"\(joining) \(hosting)");
    TandemVmSetStr("leaveTick", s"\(session) \(chosen) \(left) \(blocked) \(saved) \(save)");
    return TandemVmGetInt("leaveAction");
  }

  // The host's world stands on this one ("tripHome"), and the session chosen.
  public static func TandemWorldOverlay_TripHome() -> Bool {
    return TandemVmGetInt("tripHome") != 0;
  }

  public static func TandemNative_StartHost(port: Int32) -> Bool {
    TandemVmSetStr("chose", TandemVmGetStr("chose") + s"host \(port);");
    return true;
  }

  public static func TandemNative_Join(address: String, port: Int32) -> Bool {
    TandemVmSetStr("chose", TandemVmGetStr("chose") + s"join \(address);");
    return true;
  }

  public static func TandemNative_JoinByCode(code: String) -> Bool {
    TandemVmSetStr("chose", TandemVmGetStr("chose") + s"code \(code);");
    return TandemVmGetInt("noRelay") == 0;
  }

  public static func TandemNative_JoinByHost(id: String) -> Bool {
    TandemVmSetStr("chose", TandemVmGetStr("chose") + s"id \(id);");
    return TandemVmGetInt("noRelay") == 0;
  }

  public static func TandemNative_ChooseArrival() -> Void {
    TandemVmSetStr("chose", TandemVmGetStr("chose") + "arrive;");
  }

  public static func TandemProgress_LeaveLocked() -> Bool {
    return TandemVmGetInt("leaveLocked") != 0;
  }

  public static func TandemProgress_LeaveMode() -> Int32 {
    return TandemVmGetInt("leaveMode");
  }

  public static func TandemProgress_LeaveOwed() -> Bool {
    return TandemVmGetInt("leaveOwed") != 0;
  }

  public static func TandemProgress_LeaveReset() -> Void {}

  // The pause menu's Exit (AskExit; 1 the main menu, 2 the desktop): taken once.
  public static func TandemProgress_TakeExit() -> Int32 {
    let asked = TandemVmGetInt("exitAsked");
    TandemVmSetInt("exitAsked", 0);
    return asked;
  }

  // The save keys' ask (AskSave), held for the tick: taken once.
  public static func TandemProgress_TakeSave() -> Bool {
    let asked = TandemVmGetInt("saveAsked") != 0;
    TandemVmSetInt("saveAsked", 0);
    return asked;
  }

  public static func TandemProgress_CanRejoin() -> Bool {
    return TandemVmGetInt("keepRejoin") != 0;
  }

  // As core/src/progress.cpp GuestSaveOf (HomeStep 1: the join's save).
  public static func TandemSaveRules_GuestSaveOf(guest: Bool, overlay: Bool, home: Int32, underway: Bool, rejoinable: Bool, blocked: Bool) -> Int32 {
    if !guest {
      return 0;
    }
    if underway {
      return 4;
    }
    if overlay {
      return 1;
    }
    if home == 1 {
      return 3;
    }
    if !rejoinable {
      return 5;
    }
    return blocked ? 6 : 2;
  }

  public static func TandemSaveRules_GuestSaveName(save: Int32) -> String {
    let names = ["game", "character", "checkpoint", "join saving", "underway", "no rejoin", "blocked"];
    return save >= 0 && save < 7 ? names[save] : "?";
  }

  public static func TandemProgress_CheckpointMinutes() -> Int32 {
    return TandemVmGetInt("checkpointMinutes");
  }

  public static func TandemProgress_KeepRejoin() -> Bool {
    return TandemVmGetInt("keepRejoin") != 0;
  }

  public static func TandemProgress_LeftNames(left: Int32) -> String {
    return s"left \(left)";
  }
}

// Our system as the saves see it: who we are, what the session left, what
// blocks a checkpoint, the leaves and rejoins asked.
public class VmSavesSystem extends TandemSystem {
  public let vmYou: Uint32;
  public let vmLeft: Int32;
  public let vmBlocker: String;
  public let vmAsked: array<String>;

  public func You() -> Uint32 {
    return this.vmYou;
  }

  public func LeftOver() -> Int32 {
    return this.vmLeft;
  }

  public func CheckpointBlocker() -> String {
    return this.vmBlocker;
  }

  public func SaveBlocker() -> String {
    return this.vmBlocker;
  }

  public func CoopLeaveSaying(notice: String) -> Void {
    ArrayPush(this.vmAsked, "leave " + notice);
  }

  public func CoopRejoin() -> Bool {
    ArrayPush(this.vmAsked, "rejoin");
    return true;
  }
}

@addMethod(TandemSaves)
public func VmTestStart(system: ref<TandemSystem>) -> Void {
  this.m_listening = true;
  this.Start(GetGameInstance(), system);
}

@addMethod(TandemSaves)
public func VmTestExit(exit: Int32, checkpoint: Bool) -> Void {
  this.m_exit = exit;
  this.m_checkpoint = checkpoint;
}

@addMethod(TandemSaves)
public func VmTestUnderway() -> String {
  return s"exit \(this.m_exit) checkpoint \(this.m_checkpoint) offering \(this.m_offering)";
}

public class TandemVmTestSavesTick {
  private static func Saves(you: Uint32) -> ref<TandemSaves> {
    VmScene.Reset();
    let system = new VmSavesSystem();
    system.vmYou = you;
    TandemVmSet("vmSavesSystem", system);
    let saves = new TandemSaves();
    saves.VmTestStart(system);
    return saves;
  }

  // The clock moves past the tick's quarter second each call.
  private static func Tick(saves: ref<TandemSaves>, now: Float) -> Void {
    TandemVmSetTime(now);
    saves.Tick();
  }

  // Out of a session, nothing under way: the tick asks nothing of the steps.
  public static func TestIdle() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    TandemVmSetInt("leaveStep", 0);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "", "solo: the steps not asked");
    TandemVmSetInt("leaveStep", 6);
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "", "dirty: the steps not asked");
    // An exit waiting: asked, out of a session.
    saves.VmTestExit(1, false);
    TandemVmTestSavesTick.Tick(saves, 3.0);
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "false false 0 false 0 true", "an exit waits: asked, a save wanted");
  }

  // Cleaning: what the session left is said once, then on each change;
  // clean, saving unlocks and (leave = stay) the save is offered.
  public static func TestCleanOffers() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("leaveStep", 2);
    system.vmLeft = 4;
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "save: left of the session: left 4", "what is left, said");
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "false false 4 false 0 false", "the steps asked with it");
    let logs = TandemVmGetInt("logs");
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmEqualInt(TandemVmGetInt("logs"), logs, "the same: not said again");
    system.vmLeft = 0;
    TandemVmSetInt("leaveAction", 1);
    TandemVmTestSavesTick.Tick(saves, 3.0);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: left of the session: nothing"), "nothing left, said");
    TandemVmEqualStr(TandemVmGetStr("log"), "save: back from co-op: our own world is back, saving unlocked (leave = stay)", "clean");
    TandemVmEqualStr(TandemVmGetStr("notice"), "Saves-OfferAlone: Back in your own world. Your V keeps all it earned in co-op: save to keep it for good", "the save offered");
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint false offering true", "offering");
    // The offer lapses after 30 s.
    TandemVmSetInt("leaveAction", 0);
    TandemVmTestSavesTick.Tick(saves, 20.0);
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint false offering true", "still offered at 20 s");
    TandemVmTestSavesTick.Tick(saves, 33.5);
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint false offering false", "lapsed");
  }

  // leave = save: no offer; a save wanted (an exit): no offer either.
  public static func TestCleanNoOffer() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    TandemVmSetInt("leaveStep", 2);
    TandemVmSetInt("leaveMode", 1);
    TandemVmSetInt("leaveAction", 1);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "save: back from co-op: our own world is back, saving unlocked (leave = save)", "clean");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "no offer");
  }

  // The game's own save locks are read once clean (waiting), not before.
  public static func TestGameLocks() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    VmSaves.Lock(gameSaveLockReason.Combat);
    TandemVmSetInt("leaveStep", 2);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "false false 0 false 0 false", "cleaning: not read");
    TandemVmSetInt("leaveStep", 3);
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "false false 0 true 0 false", "waiting: blocked by combat");
  }

  // Each way a save does not happen, and what the player is told.
  public static func TestNotices() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    TandemVmSetInt("leaveStep", 4);
    TandemVmSetInt("leaveAction", 5);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "save: back from co-op: the save was not confirmed: nothing is loaded", "failed");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Saves-Failed: "), "Saves-Failed said");
    TandemVmSetInt("leaveAction", 6);
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "save: back from co-op: the game allowed no save for two minutes: left to the player", "gave up");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Saves-WhenYouCan: "), "Saves-WhenYouCan said");
    let notices = TandemVmGetInt("notices");
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    system.vmLeft = 1;
    TandemVmSetInt("leaveAction", 7);
    TandemVmTestSavesTick.Tick(saves, 3.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "save: stays locked: left 1 left of the session: load your last save", "dirty, the story");
    TandemVmEqualInt(TandemVmGetInt("notices"), notices, "the story alone: its own notice (Story.reds)");
    system.vmLeft = 5;
    TandemVmTestSavesTick.Tick(saves, 4.0);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Saves-NotRestored: "), "Saves-NotRestored said");
    // An exit waited for the save: no notice of the failure (the exit says its own).
    saves.VmTestExit(1, false);
    let before = TandemVmGetInt("notices");
    TandemVmSetInt("leaveAction", 6);
    TandemVmTestSavesTick.Tick(saves, 5.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "exit: the main menu: our V could not be saved: not exiting (exit again to quit without it)", "the exit not made");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "the game allowed no save for 15 seconds"), "wanted: 15 seconds");
    TandemVmEqualInt(TandemVmGetInt("notices"), before + 1, "only the exit's notice");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Exit-NotSaved: "), "Exit-NotSaved");
  }

  // A guest in a session again: what was under way of an exit is dropped.
  public static func TestSessionAgain() -> Void {
    let saves = TandemVmTestSavesTick.Saves(2u);
    TandemVmSetInt("leaveStep", 2);
    saves.VmTestExit(1, false);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: in a session again: the exit or checkpoint under way is dropped"), "dropped");
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint false offering false", "nothing under way");
    TandemVmEqualStr(TandemVmGetStr("leaveTick"), "true false 0 false 0 false", "the steps asked as a guest, nothing left read");
  }

  // Every `checkpoint` minutes in a session, a guest leaves to save and
  // joins again; not before the period, not for the host.
  public static func TestCheckpoint() -> Void {
    let saves = TandemVmTestSavesTick.Saves(2u);
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    // The first tick as a guest: the step is not Session yet (the steps
    // learn of the session from this tick's LeaveTick).
    TandemVmSetInt("leaveStep", 0);
    TandemVmSetInt("checkpointMinutes", 5);
    TandemVmSetInt("keepRejoin", 1);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualInt(ArraySize(system.vmAsked), 0, "the period starts");
    TandemVmSetInt("leaveStep", 1);
    TandemVmTestSavesTick.Tick(saves, 300.0);
    TandemVmEqualInt(ArraySize(system.vmAsked), 0, "299 s: not yet");
    system.vmBlocker = "Exit-Why-Combat";
    TandemVmTestSavesTick.Tick(saves, 301.5);
    TandemVmEqualInt(ArraySize(system.vmAsked), 0, "in combat: not now");
    system.vmBlocker = "";
    TandemVmTestSavesTick.Tick(saves, 302.0);
    TandemVmEqualInt(ArraySize(system.vmAsked), 1, "the period passed");
    TandemVmEqualStr(system.vmAsked[0], "leave Checkpoint-Saving", "leaves to save");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "checkpoint: leaving to save our V, then joining again"), "said");
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint true offering false", "under way");
    // The host: never.
    let host = TandemVmTestSavesTick.Saves(1u);
    let hostSystem = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("host", 1);
    TandemVmSetInt("leaveStep", 1);
    TandemVmSetInt("checkpointMinutes", 5);
    TandemVmTestSavesTick.Tick(host, 1000.0);
    TandemVmEqualInt(ArraySize(hostSystem.vmAsked), 0, "the host makes none");
  }

  // A guest's save (the save keys, held for the tick): in its own world a
  // checkpoint, said when it cannot leave or join again; in the host's
  // world its V's record (none in the VM: said as not written); the host's
  // is not ours.
  public static func TestGuestSave() -> Void {
    let saves = TandemVmTestSavesTick.Saves(2u);
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("leaveStep", 1);
    TandemVmSetInt("hwOverlay", 0);
    TandemVmSetInt("keepRejoin", 1);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualInt(ArraySize(system.vmAsked), 0, "nothing asked: nothing done");
    TandemVmSetInt("saveAsked", 1);
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: asked as a guest: checkpoint"), "our own world: a checkpoint");
    TandemVmEqualInt(ArraySize(system.vmAsked), 1, "it leaves");
    TandemVmEqualStr(system.vmAsked[0], "leave Checkpoint-Saving", "to save and join again");
    TandemVmEqualStr(saves.VmTestUnderway(), "exit 0 checkpoint true offering false", "under way");
    // Asked again while it is under way: it saves already.
    TandemVmSetInt("saveAsked", 1);
    TandemVmTestSavesTick.Tick(saves, 3.0);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: asked as a guest: underway"), "under way");
    TandemVmEqualInt(ArraySize(system.vmAsked), 1, "no second leave");
    // In combat: said why, no leave.
    let blocked = TandemVmTestSavesTick.Saves(2u);
    let blockedSystem = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    blockedSystem.vmBlocker = "Exit-Why-Combat";
    TandemVmSetInt("saveAsked", 1);
    TandemVmTestSavesTick.Tick(blocked, 10.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Saves-GuestBlocked: Co-op: your V cannot be saved right now (you are in combat)", "why, said");
    TandemVmEqualInt(ArraySize(blockedSystem.vmAsked), 0, "no leave");
    // A session it cannot join again by itself: said.
    let alone = TandemVmTestSavesTick.Saves(2u);
    TandemVmSetInt("keepRejoin", 0);
    TandemVmSetInt("saveAsked", 1);
    TandemVmTestSavesTick.Tick(alone, 20.0);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Saves-GuestNoRejoin: "), "no rejoin, said");
    // The host's world: the record (no story system in the VM: not written, said).
    let character = TandemVmTestSavesTick.Saves(2u);
    let characterSystem = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetInt("keepRejoin", 1);
    TandemVmSetInt("saveAsked", 1);
    TandemVmTestSavesTick.Tick(character, 30.0);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: asked as a guest: character"), "the host's world: our V alone");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Saves-GuestFailed: "), "not written in the VM: said");
    TandemVmEqualInt(ArraySize(characterSystem.vmAsked), 0, "never a leave");
    TandemVmSetInt("hwOverlay", 0);
  }

  // The pause menu's Exit saves first while a session owes our V.
  public static func TestExitOwes() -> Void {
    let saves = TandemVmTestSavesTick.Saves(2u);
    TandemVmSetInt("leaveStep", 1);
    TandemVmAssert(saves.ExitOwes(), "a guest in a session");
    let solo = TandemVmTestSavesTick.Saves(0u);
    TandemVmSetInt("leaveStep", 0);
    TandemVmAssert(!solo.ExitOwes(), "solo, nothing owed");
    TandemVmSetInt("leaveStep", 3);
    TandemVmAssert(solo.ExitOwes(), "the leave steps under way");
    TandemVmSetInt("leaveStep", 5);
    TandemVmAssert(!solo.ExitOwes(), "loading: nothing owed");
    TandemVmSetInt("leaveOwed", 1);
    TandemVmAssert(solo.ExitOwes(), "a session's save owed");
  }

  // Hosting begun before our world is back, or another join tried: the steps
  // know, and no offer to save comes over a session.
  public static func TestASessionAtOnce() -> Void {
    let saves = TandemVmTestSavesTick.Saves(0u);
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("leaveStep", 2);
    TandemVmTestSavesTick.Tick(saves, 1.0);
    TandemVmEqualStr(TandemVmGetStr("leaveAgain"), "false false", "no session");
    system.m_inGame = true;
    TandemVmTestSavesTick.Tick(saves, 2.0);
    TandemVmEqualStr(TandemVmGetStr("leaveAgain"), "true false", "a join not in yet");
    TandemVmSetInt("host", 1);
    TandemVmSetInt("leaveAction", 1);
    TandemVmTestSavesTick.Tick(saves, 3.0);
    TandemVmEqualStr(TandemVmGetStr("leaveAgain"), "false true", "hosting");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "clean, no offer");
    TandemVmSetInt("host", 0);
  }

  // A guest of a world the host's stands on, who hosts or joins at once: out of
  // it, and nothing begins before our own save is asked to load.
  public static func TestHomeFirst() -> Void {
    let saves = TandemVmTestSavesTick.Saves(2u);
    let system = TandemVmGet("vmSavesSystem") as VmSavesSystem;
    TandemVmSetInt("tripHome", 1);
    TandemVmSetInt("leaveStep", 1);
    TandemVmSetInt("noRelay", 0);
    TandemVmSetStr("chose", "");
    TandemVmAssert(system.CoopHost(27550), "taken");
    TandemVmEqualInt(ArraySize(system.vmAsked), 1, "one leave");
    TandemVmEqualStr(system.vmAsked[0], "leave Session-HomeFirst", "out of the session, said");
    TandemVmEqualStr(TandemVmGetStr("chose"), "", "nothing chosen in the host's world");
    system.HomeLoads();
    TandemVmEqualStr(TandemVmGetStr("chose"), "host 27550;", "chosen with the load");
    system.HomeLoads();
    TandemVmEqualStr(TandemVmGetStr("chose"), "host 27550;", "once");
    // The load on its way already (left, then hosting in the same menu).
    TandemVmSetInt("leaveStep", 5);
    TandemVmSetStr("chose", "");
    TandemVmAssert(system.CoopJoinHost("abc"), "taken");
    TandemVmEqualStr(TandemVmGetStr("chose"), "id abc;arrive;", "chosen at once, begun by the load");
    TandemVmSetInt("tripHome", 0);
    TandemVmSetInt("leaveStep", 0);
  }
}
