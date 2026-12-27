// scripts/tandem/Degraded.reds outside the game: a batch of degradation
// news on screen (TandemDegradedSay.Tick) against core's rules
// (TandemDegradedRules, core/src/degraded_rules.cpp): its notice by its
// first entry, and a core feature of ours gone off ending the session.

public abstract class VmStubsDegraded {
  public static func TandemDegradedRules_NoticeOf(other: Bool, over: Bool, fallback: Bool, chosen: Bool) -> Int32 {
    if other {
      return over ? 1 : 0;
    }
    if over {
      return 2;
    }
    if fallback {
      return 3;
    }
    return chosen ? 4 : 5;
  }

  public static func TandemDegradedRules_EndsSession(core: Bool, chosen: Bool, over: Bool, fallback: Bool, other: Bool) -> Bool {
    return core && !chosen && !over && !fallback && !other;
  }

  // The news the plugin hands out (VmDegraded.News).
  public static func TandemDegraded_TakeNews() -> array<TandemDegradedEntry> {
    let news = TandemVmGet("degradedNews") as VmDegraded;
    let none: array<TandemDegradedEntry>;
    return IsDefined(news) ? news.entries : none;
  }
}

public class VmDegraded {
  public let entries: array<TandemDegradedEntry>;

  public static func News(player: Uint32, id: String, core: Bool, over: Bool, fallback: Bool, chosen: Bool) -> Void {
    let news = TandemVmGet("degradedNews") as VmDegraded;
    if !IsDefined(news) {
      news = new VmDegraded();
      TandemVmSet("degradedNews", news);
    }
    let entry: TandemDegradedEntry;
    entry.player = player;
    entry.id = id;
    entry.core = core;
    entry.over = over;
    entry.fallback = fallback;
    entry.chosen = chosen;
    ArrayPush(news.entries, entry);
  }
}

// The leave a core feature's end asks of our system.
public class VmDegradedSystem extends TandemSystem {
  public let vmLeft: String;

  public func CoopLeaveSaying(notice: String) -> Void {
    this.vmLeft = notice;
  }
}

public class TandemVmTestDegraded {
  // Ours off: "Co-op runs without"; a core one, with the startup checks on,
  // ends the session.
  public static func TestOffAndCore() -> Void {
    VmScene.Reset();
    let system = new VmDegradedSystem();
    VmDegraded.News(0u, "vehicle move", true, false, false, false);
    TandemVmSetStr("problem", "a startup check");
    TandemDegradedSay.Tick(GetGameInstance(), system);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Degraded-Off: Co-op runs without: smooth movement of other players' vehicles (they are teleported)", "said");
    TandemVmEqualStr(system.vmLeft, "Degraded-CoreEnded", "the session left");
    TandemVmEqualStr(TandemVmGetStr("log"), "degraded: vehicle move went off in a session: leaving it (co-op cannot run without it)", "logged");
  }

  // A fallback of ours: said as one, never a leave; another player's: named.
  public static func TestFallbackAndOther() -> Void {
    VmScene.Reset();
    let system = new VmDegradedSystem();
    VmDegraded.News(0u, "vehicle move", true, false, true, false);
    TandemVmSetStr("problem", "a startup check");
    TandemDegradedSay.Tick(GetGameInstance(), system);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Degraded-Fallback: Co-op hiccup: "), "a fallback");
    TandemVmEqualStr(system.vmLeft, "", "no leave");
    let other = new VmDegradedSystem();
    TandemVmSet("degradedNews", new VmDegraded());
    VmSession.Join(2u, "Judy");
    VmDegraded.News(2u, "vehicle move", true, false, false, false);
    TandemDegradedSay.Tick(GetGameInstance(), other);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Degraded-Other: Judy's game runs without: smooth movement of other players' vehicles (they are teleported)", "theirs, named");
    TandemVmEqualStr(other.vmLeft, "", "another player's: no leave of ours");
  }

  private static func Back(at: Float) -> ref<VmDegradedSystem> {
    VmScene.Reset();
    TandemVmSetInt("gone:2", 0);
    TandemVmSetStr("notice", "");
    TandemVmSetTime(at);
    VmSession.Join(2u, "Judy");
    let system = new VmDegradedSystem();
    TandemVmSet("degradedNews", new VmDegraded());
    VmDegraded.News(2u, "vehicle move", false, true, false, false);
    TandemDegradedSay.Tick(GetGameInstance(), system);
    TandemVmSet("degradedNews", new VmDegraded());
    return system;
  }

  private static func TickAt(system: ref<VmDegradedSystem>, at: Float) -> String {
    TandemVmSetTime(at);
    TandemDegradedSay.Tick(GetGameInstance(), system);
    return TandemVmGetStr("notice");
  }

  // Judy's game is back to normal in the middle of a session: said, once,
  // and as no alarm.
  public static func TestAnotherGameIsBack() -> Void {
    let system = TandemVmTestDegraded.Back(100.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "not at once: Judy may be leaving");
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 101.5), "", "a moment more");
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 102.1), "Degraded-OtherBack: Judy's game is back to normal: smooth movement of other players' vehicles (they are teleported)", "still here: said");
    TandemVmEqualInt(TandemVmGetInt("noticeKind"), EnumInt(SimpleMessageType.Neutral), "no red");
    TandemVmSetStr("notice", "");
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 103.0), "", "once");
  }

  // Judy leaves, or loses her line: her game's states go with her, untold.
  public static func TestALeavingGameIsNotBack() -> Void {
    let system = TandemVmTestDegraded.Back(100.0);
    TandemVmSetInt("gone:2", 1);
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.1), "", "she left");
    TandemVmSetInt("gone:2", 0);
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 102.5), "", "nor later, back in the session");
    system = TandemVmTestDegraded.Back(100.0);
    let away = new TandemJoin();
    away.player = 2u;
    ArrayPush(system.m_away, away);
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 102.5), "", "away, its place kept");
  }
}
