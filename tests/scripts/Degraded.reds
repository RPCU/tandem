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

  // What holds now: each other player's state said and not over, until
  // VmDegraded.Forget.
  public static func TandemDegraded_Entries() -> array<TandemDegradedEntry> {
    let held = TandemVmGet("degradedHeld") as VmDegraded;
    let none: array<TandemDegradedEntry>;
    return IsDefined(held) ? held.entries : none;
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
    if player == 0u || over {
      return;
    }
    let held = TandemVmGet("degradedHeld") as VmDegraded;
    if !IsDefined(held) {
      held = new VmDegraded();
      TandemVmSet("degradedHeld", held);
    }
    ArrayPush(held.entries, entry);
  }

  // The players left, or their lines went: the plugin forgets what they said.
  public static func Forget() -> Void {
    TandemVmSet("degradedHeld", new VmDegraded());
  }

  // The news handed out: none until more comes.
  public static func Taken() -> Void {
    TandemVmSet("degradedNews", new VmDegraded());
  }

  // A bad day's count (degraded::Pacer): the whole batch says so.
  public static func Many() -> Void {
    let news = TandemVmGet("degradedNews") as VmDegraded;
    let i = 0;
    while i < ArraySize(news.entries) {
      news.entries[i].many = true;
      i += 1;
    }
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

  private static func Fresh() -> ref<VmDegradedSystem> {
    VmScene.Reset();
    TandemVmSetStr("notice", "");
    TandemVmSetInt("notices", 0);
    TandemVmSetTime(100.0);
    VmDegraded.Forget();
    VmDegraded.Taken();
    return new VmDegradedSystem();
  }

  // What Judy turned off is a setting, no fault: neutral, in words that say
  // so and speak of her world, not ours. A fault stays red.
  public static func TestTheirSettingIsNoFault() -> Void {
    let system = TandemVmTestDegraded.Fresh();
    VmSession.Join(2u, "Judy");
    VmDegraded.News(2u, "host world", false, false, false, true);
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.0), "Degraded-OtherChosen: Judy plays with this off, by their settings: the host's world in place of theirs (they see their own story's areas and people)", "a setting");
    TandemVmEqualInt(TandemVmGetInt("noticeKind"), EnumInt(SimpleMessageType.Neutral), "no red");
    let lines = TandemDegradedSay.StatusLines(true);
    TandemVmEqualInt(ArraySize(lines), 1, "the status panel's line");
    TandemVmEqualStr(lines[0], "Judy plays with this off, by their settings: the host's world in place of theirs (they see their own story's areas and people)", "in the same words");
    VmDegraded.Taken();
    VmDegraded.News(2u, "vehicle move", false, false, false, false);
    TandemVmAssert(StrBeginsWith(TandemVmTestDegraded.TickAt(system, 106.0), "Degraded-Other: Judy's game runs without: "), "a fault");
    TandemVmEqualInt(TandemVmGetInt("noticeKind"), EnumInt(SimpleMessageType.Negative), "in red");
  }

  // The entry comes before the join's name: told with the name, once; with
  // none after five seconds, by the number.
  public static func TestTheNameIsWaitedFor() -> Void {
    let system = TandemVmTestDegraded.Fresh();
    VmDegraded.News(2u, "vehicle move", false, false, false, false);
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.0), "", "no name yet");
    VmDegraded.Taken();
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 101.0), "", "still none");
    VmSession.Join(2u, "Judy");
    TandemVmAssert(StrBeginsWith(TandemVmTestDegraded.TickAt(system, 101.1), "Degraded-Other: Judy's game runs without: "), "named");
    TandemVmTestDegraded.TickAt(system, 101.2);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "once");
    VmDegraded.News(3u, "vehicle move", false, false, false, false);
    TandemVmTestDegraded.TickAt(system, 102.0);
    VmDegraded.Taken();
    TandemVmTestDegraded.TickAt(system, 106.9);
    TandemVmEqualInt(TandemVmGetInt("notices"), 1, "waited for");
    TandemVmAssert(StrBeginsWith(TandemVmTestDegraded.TickAt(system, 107.1), "Degraded-Other: Player 3's game runs without: "), "no name came");
  }

  // Judy left before it was told: dropped, waiting for her name or still in the
  // plugin's queue.
  public static func TestALeftPlayersEntryIsDropped() -> Void {
    let system = TandemVmTestDegraded.Fresh();
    VmDegraded.News(2u, "vehicle move", false, false, false, false);
    TandemVmTestDegraded.TickAt(system, 100.0);
    VmDegraded.Taken();
    VmDegraded.Forget();
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 101.0), "", "left, unnamed");
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 105.1), "", "nor later");
    system = TandemVmTestDegraded.Fresh();
    VmSession.Join(2u, "Judy");
    VmDegraded.News(2u, "vehicle move", false, false, false, false);
    VmDegraded.Forget();
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.0), "", "left while it was queued");
  }

  // Several limits at once: what is over is none, nor what a player who left
  // ran without; with none left, nothing is said.
  public static func TestTheCountOfSeveral() -> Void {
    let system = TandemVmTestDegraded.Fresh();
    VmDegraded.News(3u, "vehicle move", false, false, false, false);
    VmDegraded.Forget();
    VmDegraded.News(2u, "vehicle move", false, false, false, false);
    VmDegraded.News(2u, "host world", false, true, false, true);
    VmDegraded.News(0u, "looks", false, false, false, false);
    VmDegraded.Many();
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.0), "Degraded-Many: Co-op runs with 2 more limits or hiccups: pause menu, Co-op lists them", "Judy's and ours");
    system = TandemVmTestDegraded.Fresh();
    VmDegraded.News(2u, "vehicle move", false, true, false, false);
    VmDegraded.Many();
    TandemVmEqualStr(TandemVmTestDegraded.TickAt(system, 100.0), "", "all over: nothing");
  }
}
