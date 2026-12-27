// scripts/tandem/Comms.reds outside the game: the phone's call to a partner
// (PhoneCall) and what a link's change says (LinkChanged), against core's
// comms rules (TandemCommsRules, core/src/comms_rules.cpp). The link's
// state is the plugin's (TandemCommsNative): here what the test sets.

public abstract class VmStubsComms {
  // The linked, and what is said to them ("tags": "kind on seconds device;").
  public static func TandemCommsNative_AnyLinked() -> Bool {
    return TandemVmGetInt("alone") == 0;
  }

  public static func TandemCommsNative_Tag(type: Int32, on: Bool, seconds: Int32, npc: Uint32, entity: EntityID) -> Void {
    TandemVmSetStr("tags", TandemVmGetStr("tags") + s"\(type) \(on) \(seconds) \(npc) \(EntityID.ToHash(entity));");
  }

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

  public static func TandemCommsRules_PressOnPartner(setting: Int32, state: Int32, ringing: Bool) -> Int32 {
    if setting == 2 {
      return 2;
    }
    if state == 3 {
      return 0;
    }
    return state == 1 && ringing ? 3 : 1;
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

  public static func TandemCommsRules_CallLapsed(mode: Int32, now: Float, since: Float, choices: Bool) -> Bool {
    let limit = 0.0;
    if mode == 2 {
      limit = 20.0;
    } else if mode == 3 {
      limit = choices ? 30.0 : 8.0;
    } else if mode == 4 {
      limit = 2.0;
    } else {
      return false;
    }
    return now - since > limit || now < since;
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
  public static func TandemCommsNative_PartnerContact(player: Uint32, name: String, avatar: TweakDBID) -> ref<JournalContact> {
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
public func VmTestLinkChanged(player: Uint32, now: Int32, before: Int32, opt over: Bool) -> Void {
  this.LinkChanged(player, now, before, over);
}

@addMethod(TandemComms)
public func VmTestPress(player: Uint32) -> Bool {
  return this.PressOnPartner(player);
}

@addMethod(TandemComms)
public func VmTestRinging(player: Uint32) -> Bool {
  return this.m_holocall.IsCalling(player);
}

@addMethod(TandemComms)
public func VmTestYou(you: Uint32) -> Void {
  this.m_you = you;
}

@addMethod(TandemHolocall)
public func VmTestSet(player: Uint32, name: String, mode: Int32, since: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_player = player;
  this.m_name = name;
  this.m_mode = mode;
  this.m_since = since;
  this.m_placed = 0;
}

@addMethod(TandemHolocall)
public func VmTestMode() -> Int32 {
  return this.m_mode;
}

// The HUD phone's "no answer" timer, stopped.
@replaceMethod(NewHudPhoneGameController)
public final func CancelTimeoutFailsafe() -> Void {
  TandemVmSetInt("timeouts stopped", TandemVmGetInt("timeouts stopped") + 1);
}

public class TandemVmTestComms {
  private static func Hud() -> Void {
    TandemVmSet("hudPhone", new NewHudPhoneGameController());
    TandemVmSet("hudLayer", new VmHudLayer());
    TandemVmSet("GetInkSystem", new VmInk());
  }

  private static func Comms() -> ref<TandemComms> {
    VmScene.Reset();
    TandemVmTestComms.Hud();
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

  // The ping key on a partner: linked, a ping and no consent touched (it
  // ended the link for both until 2026-12-23); not linked, the call.
  public static func TestPingKeyNeverUnlinks() -> Void {
    let setting = 0;
    while setting < 2 {
      let comms = TandemVmTestComms.Comms();
      TandemVmSetInt("linkSetting", setting);
      TandemVmSetInt("link:2", 3);
      TandemVmAssert(comms.VmTestPress(2u), "linked: the press pings");
      TandemVmAssert(comms.VmTestPress(2u), "and again");
      TandemVmEqualStr(TandemVmGetStr("links"), "", "no consent changed: linked on both sides");
      TandemVmEqualInt(TandemVmGetInt("notices"), 0, "nothing said of the link");
      setting += 1;
    }
    let asks = TandemVmTestComms.Comms();
    TandemVmSetStr("links", "");
    TandemVmSetInt("link:2", 0);
    TandemVmSetInt("linkSetting", 1);
    TandemVmAssert(!asks.VmTestPress(2u), "not linked: no ping");
    TandemVmEqualStr(TandemVmGetStr("links"), "2 true", "asked");
    TandemVmAssert(asks.VmTestRinging(2u), "it rings");
    // Pressed again while it rings: said, not taken back.
    TandemVmSetInt("link:2", 1);
    TandemVmAssert(!asks.VmTestPress(2u), "still asking: no ping");
    TandemVmEqualStr(TandemVmGetStr("links"), "2 true", "the request stands");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-LinkSent: "), "said");
    // Their request: accepted.
    let theirs = TandemVmTestComms.Comms();
    TandemVmSetStr("links", "");
    TandemVmSetInt("linkSetting", 1);
    TandemVmSetInt("link:2", 2);
    TandemVmAssert(!theirs.VmTestPress(2u), "their request: no ping");
    TandemVmEqualStr(TandemVmGetStr("links"), "2 true", "accepted");
    // Links off: said, nothing changed.
    let off = TandemVmTestComms.Comms();
    TandemVmSetStr("links", "");
    TandemVmSetInt("linkSetting", 2);
    TandemVmAssert(!off.VmTestPress(2u), "links off: no ping");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-LinksOff: "), "said");
    TandemVmEqualStr(TandemVmGetStr("links"), "", "no consent changed");
  }

  // The phone hangs up whatever began the link: automatic, or asked.
  public static func TestPhoneEndsEveryLink() -> Void {
    let setting = 0;
    while setting < 2 {
      let comms = TandemVmTestComms.Comms();
      TandemVmSetStr("links", "");
      TandemVmSetInt("linkSetting", setting);
      TandemVmSetInt("link:2", 3);
      TandemVmAssert(comms.PhoneCall(2u), "hung up");
      TandemVmEqualStr(TandemVmGetStr("links"), "2 false", "our consent taken back");
      setting += 1;
    }
  }

  // Links off: refused in words, nothing changed.
  public static func TestLinksOff() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 2);
    TandemVmAssert(!comms.PhoneCall(2u), "refused");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-LinksOff: "), "said");
    TandemVmEqualStr(TandemVmGetStr("links"), "", "no consent changed");
  }

  // The call view's time (comms::CallLapsed): our call unanswered after
  // 20 s; a call not taken shown 2 s; a clock gone back ends it.
  public static func TestCallLapses() -> Void {
    VmScene.Reset();
    TandemVmTestComms.Hud();
    let calling = new TandemHolocall();
    calling.VmTestSet(2u, "Judy", 2, 10.0);
    calling.Tick(31.0, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "holocall: Judy did not answer: the call ended", "unanswered");
    TandemVmEqualInt(calling.VmTestMode(), 0, "over");
    TandemVmEqualInt(TandemVmGetInt("requests"), 1, "the phone's call view ended");
    let refused = new TandemHolocall();
    refused.VmTestSet(2u, "Judy", 4, 10.0);
    refused.Tick(11.5, false);
    TandemVmEqualInt(refused.VmTestMode(), 4, "its status still shown");
    refused.Tick(12.5, false);
    TandemVmEqualInt(refused.VmTestMode(), 0, "then the phone's own end");
    let back = new TandemHolocall();
    back.VmTestSet(2u, "Judy", 4, 10.0);
    back.Tick(5.0, false);
    TandemVmEqualInt(back.VmTestMode(), 0, "a clock gone back: over");
  }

  // Their ring taken back: the phone's own end, and its "no answer" timer with
  // it, or it ended their next ring (pair-phone-call, 2026-12-27). One never
  // placed ends nothing of the phone's.
  public static func TestARingTakenBackLeavesNoTimer() -> Void {
    VmScene.Reset();
    TandemVmTestComms.Hud();
    TandemVmSetInt("timeouts stopped", 0);
    let call = new TandemHolocall();
    call.VmTestSet(2u, "Judy", 1, 10.0);
    call.RingStopped(2u);
    TandemVmEqualInt(TandemVmGetInt("requests"), 1, "the phone's own end");
    TandemVmEqualInt(TandemVmGetInt("timeouts stopped"), 1, "its timer stopped");
    call.Stop();
    TandemVmEqualInt(TandemVmGetInt("timeouts stopped"), 1, "nothing placed: nothing stopped");
  }

  // A ping answered (comms::Board): what its mark says.
  public static func TestAnsweredLabel() -> Void {
    let comms = TandemVmTestComms.Comms();
    comms.VmTestYou(1u);
    TandemVmEqualStr(comms.AnsweredLabel("Enemy", 0u), "Enemy", "nobody");
    TandemVmEqualStr(comms.AnsweredLabel("Enemy", 2u), "Enemy (Judy is on it)", "a partner");
    TandemVmEqualStr(comms.AnsweredLabel("Judy: Enemy", 1u), "Judy: Enemy (you are on it)", "our V");
  }

  // link = auto: a partner who joins is linked with no word of it; one who
  // called, or whom we called, is.
  public static func TestALinkNobodyAskedForSaysNothing() -> Void {
    let comms = TandemVmTestComms.Comms();
    TandemVmSetInt("linkSetting", 0);
    let notices = TandemVmGetInt("notices");
    comms.VmTestLinkChanged(2u, 3, 0);
    TandemVmEqualInt(TandemVmGetInt("notices"), notices, "at the join: the party list shows it");
    comms.VmTestCalling(2u, "Judy");
    comms.VmTestLinkChanged(2u, 3, 1);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Comms-Linked: "), "called and answered: said");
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
    // The last session's link, heard of after a join: not a link broken.
    comms.VmTestLinkChanged(2u, 0, 3, true);
    TandemVmEqualInt(TandemVmGetInt("notices"), notices + 1, "an ended session's link: nothing said");
    comms.VmTestCalling(2u, "Judy");
    TandemVmSetInt("gone:2", 1);
    comms.VmTestLinkChanged(2u, 0, 1);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "comms: Judy left while we called"), "gone while we called");
    TandemVmEqualStr(TandemVmGetStr("log"), "holocall: Judy: Judy is unavailable", "the call view says why");
  }
}

public class TandemVmTestNetworkPulse {
  private static func Session() -> ref<TandemComms> {
    VmScene.Reset();
    let comms = new TandemComms();
    comms.VmTestStart();
    comms.VmTestYou(1u);
    return comms;
  }

  // Our scan of an NPC gone since says nothing; a pulse is a reveal of the
  // device it comes from, for as long as the game's own. (The access point of
  // a live one is the game's to read: in game only.)
  public static func TestScanOfAnNpc() -> Void {
    let comms = TandemVmTestNetworkPulse.Session();
    comms.NetworkScanned(EntityID.FromHash(9402ul));
    TandemVmEqualStr(TandemVmGetStr("tags"), "", "gone since: nothing");
    comms.VmTestPulse(EntityID.FromHash(4294977098ul));
    TandemVmEqualStr(TandemVmGetStr("tags"), "1 true 10 0 4294977098;", "the access point revealed for the linked");
  }
}

@addMethod(TandemComms)
public func VmTestPulse(device: EntityID) -> Void {
  this.SayPulse(device, "test");
}
