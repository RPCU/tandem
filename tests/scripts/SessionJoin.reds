// scripts/tandem/System.reds' session feedback outside the game: a join the
// co-op menu chose, watched until welcomed or given up (WatchJoin), the
// host's join code on screen (ShowCode), against core's session rules
// (TandemSessionRules, core/src/session_rules.cpp).

public abstract class VmStubsSessionJoin {
  // As core/src/session_rules.cpp.
  public static func TandemSessionRules_JoinRefused(detail: String) -> Bool {
    return StrBeginsWith(detail, "refused") || StrBeginsWith(detail, "protocol version") || StrBeginsWith(detail, "the session is full") || Equals(detail, "no session has this join code (wrong, or expired)") || StrBeginsWith(detail, "the host is not");
  }

  public static func TandemSessionRules_NoteEnd(reason: String) -> Void {
    TandemVmSetInt("lastEnd", StrLen(reason) == 0 ? 0 : (Equals(reason, "the host is gone") ? 1 : 2));
  }

  public static func TandemSessionRules_LastEnd() -> Int32 {
    return TandemVmGetInt("lastEnd");
  }

  public static func TandemSessionRules_WatchJoin(role: Int32, state: Int32, arriving: Bool, hostFailSaid: Bool, detail: String, said: String, sinceLoad: Float) -> Int32 {
    TandemVmSetStr("watchJoin", s"\(role) \(state) \(arriving) \(hostFailSaid) \(detail) [\(said)]");
    if role == 1 {
      return state == 5 && !hostFailSaid ? 1 : 0;
    }
    if role != 2 || state == 3 || !arriving {
      return 0;
    }
    if state == 5 {
      return 2;
    }
    let out = 0;
    if state == 4 && StrLen(detail) > 0 && NotEquals(detail, said) {
      if VmStubsSessionJoin.TandemSessionRules_JoinRefused(detail) {
        return 8 | 2;
      }
      out = 8 | 4;
    }
    if sinceLoad > 60.0 {
      out = out | 16;
    }
    return out;
  }

  public static func TandemSessionRules_CodeNotice(you: Uint32, host: Bool, code: String, shownCode: String, relay: String, shownRelay: String) -> Int32 {
    if you == 0u || !host {
      return 0;
    }
    if StrLen(code) > 0 {
      return NotEquals(code, shownCode) ? 1 : 0;
    }
    if StrLen(relay) > 0 && NotEquals(relay, "connecting") && NotEquals(relay, "ready") && NotEquals(relay, shownRelay) {
      return 2;
    }
    return 0;
  }

  public static func TandemSessionRules_JoinNews(you: Uint32, host: Bool, now: Float, sessionAt: Float) -> Bool {
    return you != 0u && now - sessionAt > (host ? 0.5 : 3.0);
  }

  // wording::Of (core/src/wording.cpp, its doctests): no sentence known
  // here, a text is shown as it came.
  public static func TandemSessionRules_SaidKey(sentence: String) -> String {
    return "";
  }

  public static func TandemSessionRules_SaidPart(sentence: String, index: Int32) -> String {
    return "";
  }

  public static func TandemNative_Arriving() -> Bool {
    return TandemVmGetInt("arriving") != 0;
  }

  public static func TandemNative_Leave() -> Void {
    TandemVmSetInt("left", TandemVmGetInt("left") + 1);
  }

  public static func TandemNative_RelayStatus() -> String {
    return TandemVmGetStr("relayStatus");
  }
}

@addMethod(TandemSystem)
public func VmTestWatchJoin(you: Uint32, attachedAt: Float) -> Void {
  this.m_you = you;
  this.m_attachedAt = attachedAt;
  this.WatchJoin();
}

@addMethod(TandemSystem)
public func VmTestShowCode(you: Uint32) -> Void {
  this.m_you = you;
  this.ShowCode();
}

public class TandemVmTestSessionJoin {
  private static func Join(state: Int32, detail: String) -> Void {
    let session = VmSession.Get();
    session.status.role = 2;
    session.status.state = state;
    session.status.address = "192.0.2.10";
    session.status.port = 7777;
    session.status.detail = detail;
  }

  // The host could not open: said once.
  public static func TestHostFailedOnce() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    VmSession.Status(1, 5);
    VmSession.Get().status.detail = "the port is in use";
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "session: could not host: the port is in use", "said");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "a notice");
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "once");
  }

  // Retrying: said once per reason; a refusal gives up at once, the player
  // out of the session in its own world.
  public static func TestRetryThenRefused() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmSetInt("arriving", 1);
    TandemVmTestSessionJoin.Join(4, "no answer from the host");
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Session-JoinRetrying: Can't reach 192.0.2.10:7777 yet (no answer from the host): retrying"), "the retry said");
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "once for that reason");
    TandemVmEqualStr(TandemVmGetStr("watchJoin"), "2 4 true false no answer from the host [no answer from the host]", "the reason noted");
    TandemVmTestSessionJoin.Join(4, "the session is full (4 players)");
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "join: given up on 192.0.2.10:7777: the session is full (4 players)", "given up");
    TandemVmEqualInt(TandemVmGetInt("left"), 1, "out of the session");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Session-JoinGaveUp: Couldn't join 192.0.2.10:7777: "), "the player told");
  }

  // A minute of the world's time with no answer: given up; a join not
  // chosen in the menu (or welcomed) is never watched.
  public static func TestNoAnswer() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmTestSessionJoin.Join(2, "");
    TandemVmSetTime(70.0);
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualInt(TandemVmGetInt("left"), 0, "not arriving: not watched");
    TandemVmSetInt("arriving", 1);
    TandemVmSetTime(50.0);
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualInt(TandemVmGetInt("left"), 0, "50 s: still waiting");
    TandemVmSetTime(61.0);
    system.VmTestWatchJoin(0u, 0.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "join: given up on 192.0.2.10:7777: no answer for a minute: their game may be closed, or not open to you", "given up after a minute");
    TandemVmEqualInt(TandemVmGetInt("left"), 1, "out of the session");
    TandemVmTestSessionJoin.Join(3, "");
    TandemVmSetTime(200.0);
    system.VmTestWatchJoin(2u, 0.0);
    TandemVmEqualInt(TandemVmGetInt("left"), 1, "in the session: not watched");
  }

  // The host's join code: on screen once, again when it changes; without
  // one, the relay's problem once.
  public static func TestShowCode() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmSetInt("host", 1);
    TandemVmSetStr("relayCode", "ABC123");
    system.VmTestShowCode(1u);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Session-Code: Co-op join code: ABC123", "the code");
    system.VmTestShowCode(1u);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "once");
    TandemVmSetStr("relayCode", "");
    // Hosting just chosen: the code copied first, said once that is known.
    TandemVmSetStr("relayCode", "K7Q-2M9");
    system.m_copyCode = true;
    system.VmTestShowCode(1u);
    TandemVmEqualStr(TandemVmGetStr("copied"), "K7Q-2M9", "asked for");
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "nothing said yet");
    TandemVmSetStr("codeCopied", "1");
    system.VmTestShowCode(1u);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Session-CodeCopied: Co-op join code: K7Q-2M9, copied: paste it to your friends", "copied: said so");
    TandemVmAssert(!system.m_copyCode, "once: a campaign's next code is not");
    // Another program holds the clipboard: the code alone.
    TandemVmSetStr("relayCode", "P4N-4M7");
    TandemVmSetStr("codeCopied", "0");
    system.m_copyCode = true;
    system.VmTestShowCode(1u);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Session-Code: Co-op join code: P4N-4M7", "not copied: not said");
    TandemVmSetInt("notices", 1);
    TandemVmSetStr("relayCode", "");
    TandemVmSetStr("relayStatus", "connecting");
    system.VmTestShowCode(1u);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "connecting: nothing");
    TandemVmSetStr("relayStatus", "unreachable");
    system.VmTestShowCode(1u);
    system.VmTestShowCode(1u);
    TandemVmEqualInt(TandemVmGetInt("notices"), 2, "the relay's problem, once");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Session-NoCode: No join code yet: "), "in words");
    TandemVmSetStr("relayCode", "XYZ789");
    system.VmTestShowCode(0u);
    TandemVmEqualInt(TandemVmGetInt("notices"), 2, "out of a session: nothing");
  }
}
