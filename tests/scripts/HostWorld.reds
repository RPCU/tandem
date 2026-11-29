// scripts/tandem/HostWorld.reds outside the game: what the host's tick
// reads of its facts and says, what a guest's tick sets of the host's (the
// overlay's natives, tandem/hostworld.hpp, answer what the test set), and
// nothing without the overlay. The community entries are Codeware's (none
// in the VM: the catalogue's entries are 0 here).

public abstract class VmStubsHostWorld {
  public static func TandemWorldOverlay_Enabled() -> Bool {
    return TandemVmGetInt("hwOff") == 0;
  }

  public static func TandemWorldOverlay_SavesOn() -> Bool {
    return false;
  }

  public static func TandemWorldOverlay_FactCount() -> Int32 {
    return 2;
  }

  public static func TandemWorldOverlay_FactName(index: Int32) -> String {
    return index == 0 ? "vm_gate" : "vm_lock";
  }

  public static func TandemWorldOverlay_EntryCount() -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_EntryRef(index: Int32) -> String {
    return "";
  }

  public static func TandemWorldOverlay_EntryName(index: Int32) -> String {
    return "";
  }

  public static func TandemWorldOverlay_HostFact(index: Int32, value: Int32) -> Void {
    TandemVmSetStr("hostFacts", TandemVmGetStr("hostFacts") + s"\(index)=\(value) ");
  }

  public static func TandemWorldOverlay_HostEntry(index: Int32, active: Bool, phase: String) -> Void {}

  public static func TandemWorldOverlay_HostSend(first: Bool) -> Int32 {
    TandemVmSetInt("sends", TandemVmGetInt("sends") + 1);
    TandemVmSetStr("firstSend", s"\(first)");
    return 0;
  }

  public static func TandemWorldOverlay_Overlay() -> Bool {
    return TandemVmGetInt("hwOverlay") != 0;
  }

  public static func TandemWorldOverlay_Usable() -> Bool {
    return true;
  }

  // The host's values: vm_gate 1, vm_lock 0.
  public static func TandemWorldOverlay_WantFact(index: Int32, ours: Int32) -> Int32 {
    return index == 0 ? 1 : 0;
  }

  public static func TandemWorldOverlay_WantEntry(index: Int32, ours: Bool) -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_WantPhase(index: Int32) -> String {
    return "";
  }

  public static func TandemWorldOverlay_OverlayEnd() -> Void {
    TandemVmSetInt("ends", TandemVmGetInt("ends") + 1);
  }

  // The trip home's rules answer what the test set; every call recorded.
  public static func TandemWorldOverlay_HomeTick(now: Float, session: Bool, loadedForJoin: Bool, playing: Bool, blocked: Bool, saved: Int32, given: Bool) -> Int32 {
    TandemVmSetStr("home", s"\(session) \(loadedForJoin) \(playing)");
    return TandemVmGetInt("homeAction");
  }

  public static func TandemWorldOverlay_HomeStep() -> Int32 {
    return 2;
  }

  public static func TandemWorldOverlay_RecordPending() -> Bool {
    return false;
  }

  public static func TandemWorldOverlay_RecordBegin(session: Uint64) -> Void {
    TandemVmSetInt("begins", TandemVmGetInt("begins") + 1);
  }

  public static func TandemWorldOverlay_RecordWrite() -> Bool {
    TandemVmSetInt("writes", TandemVmGetInt("writes") + 1);
    return true;
  }

  public static func TandemWorldOverlay_SnapClear(which: Int32) -> Void {}

  // Codeware's world state system: not ready in the VM (no communities).
  public static func WorldStateSystem_IsReady() -> Bool {
    return false;
  }

}

@addMethod(TandemHostWorld)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_record = new TandemVRecord();
  this.m_record.VmTestStart();
}

@addMethod(TandemVRecord)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_listening = true;
}

public class TandemVmTestHostWorld {
  // The host reads the catalogue's facts from its world and says them.
  public static func TestHostReadsAndSays() -> Void {
    let quests = GameInstance.GetQuestsSystem(GetGameInstance());
    quests.SetFact(n"vm_gate", 1);
    quests.SetFact(n"vm_lock", 0);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, true, true, true);
    TandemVmEqualStr(TandemVmGetStr("hostFacts"), "0=1 1=0 ", "each fact read once a pass, a few a tick");
    TandemVmEqualInt(TandemVmGetInt("sends"), 1, "said once its pass is read");
    TandemVmEqualStr(TandemVmGetStr("firstSend"), "true", "the first word of the session, said whole");
  }

  // A guest under the overlay takes the host's values; its own game is read
  // each pass, and set again only when it differs.
  public static func TestGuestTakesTheHostsFacts() -> Void {
    let quests = GameInstance.GetQuestsSystem(GetGameInstance());
    quests.SetFact(n"vm_gate", 0);
    quests.SetFact(n"vm_lock", 1);
    TandemVmSetInt("hwOverlay", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(quests.GetFact(n"vm_gate"), 1, "Dogtown open as the host's");
    TandemVmEqualInt(quests.GetFact(n"vm_lock"), 0, "the lockdown lifted as the host's");
    TandemVmEqualStr(TandemVmGetStr("log"), "host world: the host's world applies here now (its facts and story entries)", "said once");
  }

  // Without the overlay (the join's save failed, or not yet), nothing is set.
  public static func TestNothingWithoutTheOverlay() -> Void {
    let quests = GameInstance.GetQuestsSystem(GetGameInstance());
    quests.SetFact(n"vm_gate", 0);
    TandemVmSetInt("hwOverlay", 0);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(quests.GetFact(n"vm_gate"), 0, "our own world's value");
    // Switched off: not even the record's rules are in a session.
    TandemVmSetInt("hwOff", 1);
    world.Tick(11.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("home"), "false true true", "host_world off: no session for the trip home");
  }

  // The host's world may apply: the record begins and is written; the
  // player is told.
  public static func TestTheRecordBegins() -> Void {
    TandemVmSetInt("homeAction", 2);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("begins"), 1, "the record begins");
    TandemVmEqualInt(TandemVmGetInt("writes"), 1, "written at once");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "home: in the host's world; our V's record begins"), "said");
    TandemVmEqualStr(TandemVmGetStr("home"), "true true true", "a test game (saves = off) needs no join's save");
  }
}
