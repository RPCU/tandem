// scripts/tandem/Comms.reds outside the game: the phone's call to a partner
// (PhoneCall) and what a link's change says (LinkChanged), against core's
// comms rules (TandemCommsRules, core/src/comms_rules.cpp). The link's
// state is the plugin's (TandemCommsNative): here what the test sets.

public abstract class VmStubsComms {
  // As core/src/comms_rules.cpp (setting 0 auto, 1 ask, 2 off).
  public static func TandemCommsRules_PhoneCall(setting: Int32, state: Int32, offeredThem: Bool, ringing: Bool) -> Int32 {
    if setting == 2 {
      return -1;
    }
    if state == 2 && offeredThem {
      return -2;
    }
    if state == 1 && !ringing {
      return 4;
    }
    return state;
  }

  public static func TandemCommsRules_CallsOn(state: Int32) -> Bool {
    return state == 0 || state == 2;
  }

  public static func TandemCommsRules_CallWhat(state: Int32) -> String {
    if state == 0 {
      return "calling";
    }
    if state == 1 {
      return "cancelling our call to";
    }
    if state == 2 {
      return "answering";
    }
    return "hanging up on";
  }

  public static func TandemCommsRules_CallNotice(done: Bool, state: Int32, setting: Int32) -> Int32 {
    if done && state == 1 {
      return 1;
    }
    return done && state == 0 && setting == 0 ? 2 : 0;
  }

  public static func TandemCommsRules_NewsOf(inSession: Bool, now: Int32, before: Int32, setting: Int32) -> Int32 {
    if !inSession {
      return 1;
    }
    if now == 3 {
      return 2;
    }
    if before == 3 {
      return 3;
    }
    if now == 2 && before == 0 {
      return 4;
    }
    return now == 1 && setting != 0 ? 5 : 0;
  }

  public static func TandemCommsRules_CallEnds(now: Int32, before: Int32, justCalled: Bool) -> Bool {
    return now == 0 && !(before == 1 && justCalled);
  }

  // TandemVmSetInt("linkSetting", N), ("link:P", state); SetLink records
  // each change ("links": "P on, ...").
  public static func TandemCommsNative_LinkSetting() -> Int32 {
    return TandemVmGetInt("linkSetting");
  }

  public static func TandemCommsNative_LinkState(player: Uint32) -> Int32 {
    return TandemVmGetInt(s"link:\(player)");
  }

  public static func TandemCommsNative_SetLink(player: Uint32, on: Bool) -> Bool {
    let links = TandemVmGetStr("links");
    TandemVmSetStr("links", links + (StrLen(links) > 0 ? ", " : "") + s"\(player) \(on)");
    return true;
  }

  // The partner's contact the phone shows (the plugin makes it): none here.
  public static func TandemCommsNative_PartnerContact(player: Uint32, name: String) -> ref<JournalContact> {
    return null;
  }

  // The phone's own requests (the call view's): counted, not run.
  public static func GameInstance_QueueScriptableSystemRequest(self: GameInstance, scriptableSystemName: CName, request: ref<ScriptableSystemRequest>) -> Bool {
    TandemVmSetInt("requests", TandemVmGetInt("requests") + 1);
    return true;
  }

  public static func TandemSync_InSession(player: Uint32) -> Bool {
    return TandemVmGetInt(s"gone:\(player)") == 0;
  }
}

@addMethod(TandemComms)
public func VmTestStart() -> Void {
  this.m_game = GetGameInstance();
  this.m_holocall = new TandemHolocall();
}

@addMethod(TandemComms)
public func VmTestCalling(player: Uint32, name: String) -> Void {
  this.m_holocall.Calling(player, name, this.m_now);
}

@addMethod(TandemComms)
public func VmTestLinkChanged(player: Uint32, now: Int32, before: Int32) -> Void {
  this.LinkChanged(player, now, before);
}

@addMethod(TandemComms)
public func VmTestRinging(player: Uint32) -> Bool {
  return this.m_holocall.IsCalling(player);
}

public class TandemVmTestComms {
  private static func Comms() -> ref<TandemComms> {
    VmScene.Reset();
    VmSession.Join(2u, "Judy");
    let comms = new TandemComms();
    comms.VmTestStart();
    return comms;
  }

  // Nothing between us: a call, which rings; with link = auto our request
  // is said by the call; with link = ask by the change it makes.
  public static func TestCall() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 1);
    TandemVmAssert(comms.PhoneCall(2u), "called");
    TandemVmEqualStr(TandemVmGetStr("log"), "comms: calling Judy (link was 0)", "said");
    TandemVmEqualStr(TandemVmGetStr("links"), "2 true", "our consent given");
    TandemVmAssert(comms.VmTestRinging(2u), "it rings");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "link = ask: the change says it");
    let auto = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 0);
    auto.PhoneCall(2u);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Comms-LinkSent: Link request sent to Judy", "link = auto: said by the call");
  }

  // Ours, ringing: cancelled. Ours with no call on (not taken, or from
  // before they joined again): withdrawn, then a new call.
  public static func TestCancelAndStale() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 1);
    TandemVmSetInt("link:2", 1);
    comms.VmTestCalling(2u, "Judy");
    comms.PhoneCall(2u);
    TandemVmEqualStr(TandemVmGetStr("log"), "comms: cancelling our call to Judy (link was 1)", "cancelled");
    TandemVmEqualStr(TandemVmGetStr("links"), "2 false", "our consent taken back");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Phone-Cancelled: "), "said");
    let stale = TandemVmTestComms.Comms();
    TandemVmSetStr("links", "");
    stale.PhoneCall(2u);
    TandemVmEqualStr(TandemVmGetStr("links"), "2 false, 2 true", "the stale request withdrawn, then a new one");
    TandemVmEqualStr(TandemVmGetStr("log"), "comms: calling Judy (link was 0)", "a new call");
    TandemVmAssert(stale.VmTestRinging(2u), "it rings again");
  }

  // Links off: refused in words, nothing changed.
  public static func TestLinksOff() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 2);
    TandemVmAssert(!comms.PhoneCall(2u), "refused");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-LinksOff: "), "said");
    TandemVmEqualStr(TandemVmGetStr("links"), "", "no consent changed");
  }

  // Linked, broken, gone while we called.
  public static func TestLinkChanged() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 1);
    comms.VmTestCalling(2u, "Judy");
    comms.VmTestLinkChanged(2u, 3, 1);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-Linked: "), "linked, said");
    comms.VmTestLinkChanged(2u, 0, 3);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-LinkBroken: "), "broken, said");
    TandemVmAssert(!comms.VmTestRinging(2u), "the call over");
    let notices = TandemVmGetInt("notices");
    comms.VmTestLinkChanged(2u, 1, 0);
    TandemVmEqualInt(TandemVmGetInt("notices"), notices + 1, "link = ask: our request out, said");
    comms.VmTestCalling(2u, "Judy");
    TandemVmSetInt("gone:2", 1);
    comms.VmTestLinkChanged(2u, 0, 1);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "comms: Judy left while we called"), "gone while we called");
    TandemVmEqualStr(TandemVmGetStr("log"), "holocall: Judy: Judy is unavailable", "the call view says why");
  }
}
