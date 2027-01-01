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
    return TandemVmGetInt("savesOn") != 0;
  }

  public static func TandemWorldOverlay_EntriesOn() -> Bool {
    return TandemVmGetInt("entriesOff") == 0;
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

  // The 5 s write; put off while the pack has just changed (core
// progress::WritesNow).
public static func TandemProgress_RecordWritesNow(since: Float, sinceMoved: Float, sinceGain: Float) -> Bool {
    TandemVmSetInt("gainAsked", sinceGain < since ? 1 : 0);
    if sinceGain < since && since >= 2.0 && sinceMoved >= 0.5 {
      return true;
    }
    return since >= 5.0 && (sinceMoved >= 0.5 || since >= 7.0);
}

public static func TandemWorldOverlay_Overlay() -> Bool {
    return TandemVmGetInt("hwOverlay") != 0;
  }

  public static func TandemWorldOverlay_StorageLocked() -> Bool {
    return TandemVmGetInt("storageLocked") != 0;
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
  // progress::OwnSaveOnDisk (its doctest: tests/saving_test.cpp).
  public static func TandemSaveRules_OwnSaveOnDisk(savesOn: Bool, joinSaved: Int32, heldEarly: Bool, loadedInSession: Bool, checkpoint: Bool) -> Bool {
    return !savesOn || joinSaved > 0 || ((heldEarly || loadedInSession) && checkpoint);
  }

  public static func TandemWorldOverlay_HomeTick(now: Float, session: Bool, loadedForJoin: Bool, playing: Bool, blocked: Bool, saved: Int32, given: Bool) -> Int32 {
    TandemVmSetStr("home", s"\(session) \(loadedForJoin) \(playing)");
    return TandemVmGetInt("homeAction");
  }

  // (2, in the host's world, unless a test says otherwise: "homeStep" + 1.)
  public static func TandemWorldOverlay_HomeStep() -> Int32 {
    return TandemVmGetInt("homeStep") > 0 ? TandemVmGetInt("homeStep") - 1 : 2;
  }

  public static func TandemWorldOverlay_RecordPending() -> Bool {
    return TandemVmGetInt("recordPending") != 0;
  }

  // A record given, in no save yet ("owing"); applied at a save's word.
  public static func TandemWorldOverlay_RecordOwing() -> Bool {
    return TandemVmGetInt("owing") != 0;
  }

  public static func TandemWorldOverlay_RecordApplied() -> Bool {
    TandemVmSetInt("applied", TandemVmGetInt("applied") + 1);
    TandemVmSetInt("owing", 0);
    return true;
  }

  public static func TandemWorldOverlay_RecordMismatch() -> String {
    return "money 7 (the record's 100)";
  }

  public static func TandemWorldOverlay_HeldNews() -> Bool {
    TandemVmSetInt("heldAsked", TandemVmGetInt("heldAsked") + 1);
    return TandemVmGetInt("heldAsked") == 1;
  }

  public static func TandemWorldOverlay_RecordContinues() -> Bool {
    return TandemVmGetInt("continues") != 0;
  }

  public static func TandemWorldOverlay_RecordBegin() -> Void {
    TandemVmSetInt("begins", TandemVmGetInt("begins") + 1);
  }

  public static func TandemWorldOverlay_RecordsWaiting() -> Int32 {
    return TandemVmGetInt("waiting");
  }

  // Whose our bags of the world before a load are (Endpoint::OurBagsAnew):
  // asked once a load, the session's.
  public static func TandemWorldOverlay_OwnBagsAnew() -> Bool {
    TandemVmSetInt("bags", TandemVmGetInt("bags") + 1);
    return false;
  }

  public static func TandemWorldOverlay_RecordWrite() -> Bool {
    TandemVmSetInt("writes", TandemVmGetInt("writes") + 1);
    return true;
  }

  // The write waited for (a leave, a guest's save: VRecord.WriteWhole):
  // counted as made, like the posted one.
  public static func TandemWorldOverlay_RecordWriteNow() -> Bool {
    TandemVmSetInt("writes", TandemVmGetInt("writes") + 1);
    return true;
  }

  public static func TandemWorldOverlay_SnapClear(which: Int32) -> Void {}

  // Codeware's world state system: not ready in the VM (no communities)
  // unless a test says so ("wsReady").
  public static func WorldStateSystem_IsReady() -> Bool {
    return TandemVmGetInt("wsReady") != 0;
  }

  // World nodes and variants: two nodes, one prefab with one variant. Our
  // world's state is read whenever asked ("stateReads"); the host's word
  // answers what the test set ("want0": node 0's, "wantV": the variant's).
  public static func TandemWorldOverlay_NodeCount() -> Int32 {
    return 2;
  }

  public static func TandemWorldOverlay_NodeRef(index: Int32) -> String {
    return s"#vm_node_\(index)";
  }

  public static func TandemWorldOverlay_PrefabCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_PrefabRef(index: Int32) -> String {
    return "#vm_prefab";
  }

  public static func TandemWorldOverlay_VariantCount() -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_VariantPrefab(index: Int32) -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_VariantName(index: Int32) -> String {
    return "vm_var";
  }

  public static func TandemWorldOverlay_NodeKey(index: Int32, hash: Uint64) -> Void {
    TandemVmSetStr("keys", TandemVmGetStr("keys") + s"n\(index) ");
  }

  public static func TandemWorldOverlay_PrefabKey(index: Int32, hash: Uint64) -> Void {
    TandemVmSetStr("keys", TandemVmGetStr("keys") + s"p\(index) ");
  }

  public static func TandemWorldOverlay_KeysResolved() -> Int32 {
    return 3;
  }

  public static func TandemWorldOverlay_NodeResolved(index: Int32) -> Bool {
    return TandemVmGetInt("unresolved") == 0;
  }

  public static func TandemWorldOverlay_VariantResolved(index: Int32) -> Bool {
    return true;
  }

  public static func TandemWorldOverlay_StateRead() -> Bool {
    TandemVmSetInt("stateReads", TandemVmGetInt("stateReads") + 1);
    return TandemVmGetInt("stateOff") == 0;
  }

  public static func TandemWorldOverlay_NodeNow(index: Int32) -> Int32 {
    return 0;
  }

  public static func TandemWorldOverlay_VariantNow(index: Int32) -> Int32 {
    return 1;
  }

  public static func TandemWorldOverlay_HostNodesSend(first: Bool) -> Int32 {
    TandemVmSetInt("nodeSends", TandemVmGetInt("nodeSends") + 1);
    TandemVmSetStr("firstNodes", s"\(first)");
    return 0;
  }

  public static func TandemWorldOverlay_NodesUsable() -> Bool {
    return TandemVmGetInt("nodesUsable") != 0;
  }

  // Node 0: shown by the host, until it is switched; node 1: nothing.
  public static func TandemWorldOverlay_WantNode(index: Int32, ours: Int32) -> Int32 {
    return index == 0 && StrLen(TandemVmGetStr("switched")) == 0 ? 1 : -1;
  }

  // The variant: hidden by the host, once node 0 is switched.
  // ("hostUnset": the host's story never set it.)
  public static func TandemWorldOverlay_WantVariant(index: Int32, ours: Int32) -> Int32 {
    if TandemVmGetInt("hostUnset") != 0 {
      return -1;
    }
    return StrLen(TandemVmGetStr("switched")) > 0 && !StrContains(TandemVmGetStr("switched"), "vm_var") ? 0 : -1;
  }

  public static func TandemWorldOverlay_OursOnly() -> Int32 {
    return TandemVmGetInt("oursOnly");
  }

  public static func TandemWorldOverlay_TogglePass(on: Bool) -> Bool {
    TandemVmSetInt("pass", on ? 1 : 0);
    TandemVmSetStr("passes", TandemVmGetStr("passes") + (on ? "on " : "off "));
    return true;
  }

}

// The engine's node refs and Codeware's switches are the game's: here a
// ref resolves to its length, a node is near when the test says ("near"),
// and a switch records what it was asked, inside the freeze's pass or not.
@replaceMethod(TandemHostWorld)
private func GlobalHash(ref: String) -> Uint64 {
  return Cast<Uint64>(StrLen(ref));
}

@replaceMethod(TandemHostWorld)
private func NodeNear(ref: String) -> Bool {
  return TandemVmGetInt("near") != 0;
}

// The world data's state of the VM's variant ("default": that plus 2; 0: not
// known).
@replaceMethod(TandemHostWorld)
private func DefaultOf(ref: String, name: String) -> Int32 {
  return Max(TandemVmGetInt("default") - 2, -1);
}

@replaceMethod(TandemHostWorld)
private func Switch(world: ref<WorldStateSystem>, isNode: Bool, ref: String, variant: String, show: Bool) -> Void {
  TandemVmSetStr("switched", TandemVmGetStr("switched") + s"\(isNode ? ref : ref + " " + variant) \(show) pass:\(TandemVmGetInt("pass")); ");
}

@addMethod(TandemHostWorld)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_record = new TandemVRecord();
  this.m_record.VmTestStart();
}

@addMethod(TandemVRecord)
public func VmTestSaved(success: Bool) -> Void {
  this.OnSaved(success, []);
}

@addMethod(TandemVRecord)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_listening = true;
}

public class TandemVmTestHostWorld {
  // `story world variant`: one variant's state said, switched as our story
  // would on the host, never on a guest under the overlay nor by a name the
  // catalogue does not have.
  public static func TestOneVariantStaged() -> Void {
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Variant("#vm_prefab vm_var");
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "asked, not switched");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "#vm_prefab vm_var: shown here"), "its state said: " + TandemVmGetStr("log"));
    world.Variant("#vm_prefab other hide");
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "none of the catalogue's");
    world.Variant("#vm_prefab vm_var hide");
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "not in a player's game");
    TandemVmSetStr("setting:test", "on");
    world.Variant("#vm_prefab vm_var hide");
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_prefab vm_var false pass:0; ", "switched on the host");
    // The test reset puts it back as it was (shown), once.
    TandemVmSetStr("switched", "");
    world.ClearTest();
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_prefab vm_var true pass:0; ", "put back by the reset");
    TandemVmSetStr("switched", "");
    world.ClearTest();
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "nothing left to put back");
    TandemVmSetInt("hwOverlay", 1);
    world.Tick(10.0, false, true, true);
    TandemVmSetStr("switched", "");
    world.Variant("#vm_prefab vm_var show");
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "not on a guest");
  }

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

  // The host reads its world nodes and variants once the catalogue's refs
  // are resolved, and says them: once a second, the first said whole.
  public static func TestHostSaysItsWorldNodes() -> Void {
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, true, true, true);
    TandemVmEqualStr(TandemVmGetStr("keys"), "n0 n1 p0 ", "each node and prefab resolved once");
    TandemVmEqualInt(TandemVmGetInt("nodeSends"), 1, "said once resolved");
    TandemVmEqualStr(TandemVmGetStr("firstNodes"), "true", "the first word of the session, said whole");
    world.Tick(10.5, true, true, true);
    TandemVmEqualInt(TandemVmGetInt("nodeSends"), 1, "not again within the second");
    world.Tick(11.1, true, true, true);
    TandemVmEqualInt(TandemVmGetInt("nodeSends"), 2, "read and said again a second later");
    TandemVmEqualStr(TandemVmGetStr("firstNodes"), "false", "then only when changed (core decides)");
    TandemVmEqualStr(TandemVmGetStr("keys"), "n0 n1 p0 ", "resolved once only");
  }

  // A guest switches what the host's word asks, one each 0.1 s, each inside
  // the freeze's pass; a pass done is said.
  public static func TestGuestSwitchesTheHostsNodes() -> Void {
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetInt("wsReady", 1);
    TandemVmSetInt("nodesUsable", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_node_0 true pass:1; ", "node 0 shown, inside the pass");
    TandemVmEqualStr(TandemVmGetStr("passes"), "on off ", "the pass closed after it");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "host world: the host's world nodes and variants here: 1 switched, 0 waiting near us, 0 not in our world"), "a pass said: " + TandemVmGetStr("log"));
    world.Tick(10.05, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_node_0 true pass:1; ", "nothing within 0.1 s");
    world.Tick(10.2, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_node_0 true pass:1; #vm_prefab vm_var false pass:1; ", "then the variant hidden");
  }

  // A variant our own save's story had set and the host's never did: back to
  // the world data's state, once; one already so, or not known, is left.
  public static func TestGuestPutsItsOwnStorysBack() -> Void {
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetInt("wsReady", 1);
    TandemVmSetInt("nodesUsable", 1);
    TandemVmSetInt("hostUnset", 1);
    TandemVmSetInt("oursOnly", 1);
    TandemVmSetStr("switched", "- ");
    TandemVmSetInt("default", 2);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "- #vm_prefab vm_var false pass:1; ", "hidden, as the world has it");
    world.Tick(10.2, false, true, true);
    world.Tick(20.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "- #vm_prefab vm_var false pass:1; ", "once: what our own gig sets later stays");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing of our story left");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "1 of our own story's put back"), TandemVmGetStr("log"));
    for known in [3, 0] {
      TandemVmSetStr("switched", "- ");
      TandemVmSetInt("default", known);
      let other = new TandemHostWorld();
      other.VmTestStart();
      other.Tick(10.0, false, true, true);
      TandemVmEqualStr(TandemVmGetStr("switched"), "- ", known == 3 ? "already as the world has it" : "not known: left");
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 2, "left as ours: said");
  }

  // The table: Konpeki Plaza's lights, normal before The Heist's lockdown.
  public static func TestTheWorldsOwnVariants() -> Void {
    let shown: array<CName>;
    let unknown: array<CName>;
    TandemWorldDefaults.Shown(shown);
    TandemWorldDefaults.Unknown(unknown);
    TandemVmAssert(ArrayContains(shown, StringToName("#arasaka_hotel_floor_lobby floor_lobby_normal")), "normal lights shown");
    TandemVmAssert(!ArrayContains(shown, n"#arasaka_hotel_floor_lobby floor_lobby_lockdown"), "the lockdown's not shown");
    TandemVmAssert(!ArrayContains(unknown, n"#arasaka_hotel_floor_lobby floor_lobby_lockdown"), "but known: hidden");
  }

  // Near our V: it waits, said once (the fallback), and is switched once we
  // are farther. Not in our world: never asked again.
  public static func TestGuestWaitsNearUs() -> Void {
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetInt("wsReady", 1);
    TandemVmSetInt("nodesUsable", 1);
    TandemVmSetInt("near", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "not under the world using it");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "host world node: #vm_node_0 and others: near us"), TandemVmGetStr("fallback"));
    world.Tick(15.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once a session");
    TandemVmSetInt("near", 0);
    world.Tick(20.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "#vm_node_0 true pass:1; ", "switched once we are farther");
  }

  // Without the host's word, or without our world's state, nothing; one
  // that names nothing here is refused once; ours alone is said once.
  public static func TestGuestNodesNeedTheirWord() -> Void {
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetInt("wsReady", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("stateReads"), 0, "no word: our state not even read");
    TandemVmSetInt("nodesUsable", 1);
    TandemVmSetInt("stateOff", 1);
    world.Tick(11.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "our state unread: nothing switched");
    TandemVmSetInt("stateOff", 0);
    TandemVmSetInt("unresolved", 1);
    TandemVmSetInt("oursOnly", 4);
    world.Tick(12.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("switched"), "", "no such node here");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 2, "refused and ours alone, each said");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "4 world nodes or prefab variants our own story set"), TandemVmGetStr("fallback"));
    world.Tick(13.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 2, "once a session each");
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
    world.Tick(11.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("bags"), 1, "our bags' verdict asked once this load");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "home: in the host's world; our V's record begins"), "said");
    TandemVmEqualStr(TandemVmGetStr("home"), "true true true", "a test game (saves = off) needs no join's save");
    TandemVmAssert(!StrContains(TandemVmGetStr("logAll"), "still wait"), "none waits: not said");
    TandemVmAssert(StrContains(TandemVmGetStr("degradedOver"), "host world; "), "an earlier session's `host world` over");
  }

  // A guest's save writes the record whole; the 5 s writes go on from it on
  // the tick's clock, world time. Real time, ten minutes past the world's
  // clock here (a new V: the menus, its character creation), put them off
  // for those ten minutes after each save, a crash's loss.
  public static func TestTheWritesGoOnAfterAGuestsSave() -> Void {
    TandemVmSetInt("homeAction", 2);
    TandemVmSetInt("hwOverlay", 1);
    TandemVmSetTime(700.0);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(100.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("writes"), 1, "the record begins, written");
    TandemVmSetInt("homeAction", 0);
    world.Tick(105.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("writes"), 2, "5 s on");
    world.Tick(106.0, false, true, true);
    TandemVmAssert(world.Record().SaveNow(), "the guest's save written");
    TandemVmEqualInt(TandemVmGetInt("writes"), 3, "whole, at the save");
    world.Tick(110.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("writes"), 3, "not again within 5 s of the save");
    world.Tick(111.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("writes"), 4, "5 s after the save, world time");
  }

  // An earlier session's record waits for its save: this session's is
  // begun beside it, and the player is told the gains are kept.
  public static func TestAnEarlierRecordWaits() -> Void {
    TandemVmSetInt("homeAction", 2);
    TandemVmSetInt("waiting", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("begins"), 1, "this session's record begins");
    TandemVmEqualInt(TandemVmGetInt("writes"), 1, "written at once");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "home: 1 earlier co-op record(s) still wait for the save each came from"), "said");
  }

  // A record given at this load, in no save yet: the session goes on with
  // it (no new baseline), and the player is told its V has those gains.
  public static func TestTheRecordGoesOn() -> Void {
    TandemVmSetInt("homeAction", 2);
    TandemVmSetInt("continues", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, true, true);
    TandemVmEqualInt(TandemVmGetInt("begins"), 1, "the record in hand goes on");
    TandemVmEqualInt(TandemVmGetInt("writes"), 1, "written at once");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "our V's record goes on from the last session's"), "said");
    TandemVmAssert(!StrContains(TandemVmGetStr("logAll"), "our V's record begins"), "not a new one");
  }

  // The record is applied by a save's word, never before: any save
  // written once the gains are given (ours, the player's, an autosave).
  public static func TestTheRecordIsAppliedAtASavesWord() -> Void {
    TandemVmSetInt("homeAction", 0);
    TandemVmSetInt("owing", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, false, true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 0, "given, no save yet: it waits");
    world.Record().VmTestSaved(false);
    world.Tick(11.0, false, false, true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 0, "a save that failed applies nothing");
    world.Record().VmTestSaved(true);
    world.Tick(12.0, false, false, true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 1, "a save written: applied");
    world.Record().VmTestSaved(true);
    world.Tick(13.0, false, false, true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 1, "once");
  }

  // Gains given with no save since, and the join's save just written: it
  // holds them, whoever listened to its word (the story side was off).
  public static func TestTheJoinsSaveHoldsTheGains() -> Void {
    TandemVmSetInt("owing", 1);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Record().JoinSaved(false);
    TandemVmEqualInt(TandemVmGetInt("applied"), 0, "refused: the record waits on disk");
    world.Record().JoinSaved(true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 1, "written: applied");
    world.Record().JoinSaved(true);
    TandemVmEqualInt(TandemVmGetInt("applied"), 1, "once");
  }

  // A record of another V: the fallback at each load, the notice once a
  // game run.
  public static func TestAHeldRecordIsSaidOnce() -> Void {
    TandemVmSetInt("homeAction", 7);
    let world = new TandemHostWorld();
    world.VmTestStart();
    world.Tick(10.0, false, false, true);
    world.Tick(11.0, false, false, true);
    TandemVmEqualInt(TandemVmGetInt("heldAsked"), 2, "asked at each");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "v record held"), TandemVmGetStr("fallback"));
  }
}
