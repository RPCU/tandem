// No silent fallback (docs/architecture/degradations.md): what this game
// and the other players' games run without, told to the player and kept in
// the co-op menu's status panel. The registry is the plugin's
// (TandemDegraded, DegradedNatives.reds); whatever takes a lesser path
// registers there, by an id of core/src/degraded.cpp's catalogue:
//
//   TandemDegraded.State("vehicle move", "why");     // holds until Over
//   TandemDegraded.Chosen("vehicle move", "tandem.ini kinematic_ride = off");
//   TandemDegraded.Fallback("prompt drawn", "why");  // one body, once
//
// Each id has its words in Text.reds (`Degraded-Id-<id with dashes>`,
// English and French: `task degraded:check`).

// Another player's game back to normal: told once that player has stayed a
// moment. What a game ran without is forgotten as it leaves, crashes or loses its
// line, which reads the same here, and "NAME's game is back to normal" came up
// beside "NAME left the session" (2026-12-27).
public class TandemDegradedBack {
  public let player: Uint32;
  public let at: Float; // real time
  public let what: String;
  public let english: String;
}

public class TandemDegradedSay {
  // How long that player must have stayed.
  public static func BackAfter() -> Float {
    return 2.0;
  }

  private static func Stays(system: ref<TandemSystem>, player: Uint32) -> Bool {
    for away in system.m_away {
      if away.player == player {
        return false;
      }
    }
    return TandemSync.InSession(player);
  }

  // The games back to normal whose player is still here after that moment;
  // one who left meanwhile is forgotten at once. (Ten seconds on: another
  // session's.)
  private static func TellBack(game: GameInstance, system: ref<TandemSystem>) -> Void {
    if ArraySize(system.m_degradedBack) == 0 {
      return;
    }
    let now = TandemClock.Real(game);
    let waits: array<ref<TandemDegradedBack>>;
    for back in system.m_degradedBack {
      let since = now - back.at;
      if !TandemDegradedSay.Stays(system, back.player) || since < 0.0 || since > 10.0 {
        TandemNative.LogDebug(s"degraded: player \(back.player) left: its game's end of \(back.english) is not told");
      } else if since < TandemDegradedSay.BackAfter() {
        ArrayPush(waits, back);
      } else {
        let who = TandemCoop.NameOf(back.player);
        TandemText.Say(game, SimpleMessageType.Neutral, 6.0, "Degraded-OtherBack", TandemText.F("Degraded-OtherBack", who, back.what), TandemText.FE(true, "Degraded-OtherBack", who, back.english));
      }
    }
    system.m_degradedBack = waits;
  }

  // What an id means, for the player; the id itself when a newer build's
  // game said one we have no words for.
  public static func Name(id: String, opt english: Bool) -> String {
    let key = "Degraded-Id-" + StrReplaceAll(id, " ", "-");
    let words = TandemText.T(english, key);
    return Equals(words, key) ? id : words;
  }

  // Every tick of a session: what started, ended or was taken since the
  // last one, on screen. A core feature that goes off while we play ends the
  // session, with the reason (co-op cannot be right without it).
  public static func Tick(game: GameInstance, system: ref<TandemSystem>) -> Void {
    TandemDegradedSay.TellBack(game, system);
    // One notice's worth: entries of one kind about one game (the plugin
    // hands out the next ones a few seconds later: the HUD's line shows one
    // message at a time).
    let news = TandemDegraded.TakeNews();
    if ArraySize(news) == 0 {
      return;
    }
    let first = news[0];
    let what = "";
    let english = "";
    let leave = "";
    for entry in news {
      if StrLen(what) > 0 {
        what += "; ";
        english += "; ";
      }
      what += TandemDegradedSay.Name(entry.id);
      english += TandemDegradedSay.Name(entry.id, true);
      if TandemDegradedRules.EndsSession(entry.core, entry.chosen, entry.over, entry.fallback, entry.player != 0u) {
        leave = entry.id;
      }
    }
    // (degraded::NoticeOf: 0 another player's, 1 theirs back, 2 ours back,
    // 3 a fallback, 4 a switch chosen, 5 off.)
    let notice = TandemDegradedRules.NoticeOf(first.player != 0u, first.over, first.fallback, first.chosen);
    if first.many {
      // A bad day (degraded::Pacer): the rest at once, as a count; the
      // status panel lists them. (What is over is no limit.)
      let count = TandemDegradedSay.StillOff(news);
      if count > 0 {
        TandemText.Say(game, SimpleMessageType.Negative, 10.0, "Degraded-Many", TandemText.F("Degraded-Many", s"\(count)"), TandemText.FE(true, "Degraded-Many", s"\(count)"));
      }
    } else if notice == 1 {
      let back = new TandemDegradedBack();
      back.player = first.player;
      back.at = TandemClock.Real(game);
      back.what = what;
      back.english = english;
      ArrayPush(system.m_degradedBack, back);
    } else if notice == 0 {
      let who = TandemCoop.NameOf(first.player);
      TandemText.Say(game, SimpleMessageType.Negative, 10.0, "Degraded-Other", TandemText.F("Degraded-Other", who, what), TandemText.FE(true, "Degraded-Other", who, english));
    } else if notice == 2 {
      TandemText.Say(game, SimpleMessageType.Neutral, 6.0, "Degraded-Back", TandemText.F("Degraded-Back", what), TandemText.FE(true, "Degraded-Back", english));
    } else if notice == 3 {
      TandemText.Say(game, SimpleMessageType.Negative, 10.0, "Degraded-Fallback", TandemText.F("Degraded-Fallback", what), TandemText.FE(true, "Degraded-Fallback", english));
    } else if notice == 4 {
      TandemText.Say(game, SimpleMessageType.Neutral, 8.0, "Degraded-Chosen", TandemText.F("Degraded-Chosen", what), TandemText.FE(true, "Degraded-Chosen", english));
    } else {
      TandemText.Say(game, SimpleMessageType.Negative, 12.0, "Degraded-Off", TandemText.F("Degraded-Off", what), TandemText.FE(true, "Degraded-Off", english));
    }
    // (Not with compat = off: a developer's game runs on, and says so to
    // the others.)
    let problems = TandemNative.CompatProblems();
    if StrLen(leave) > 0 && ArraySize(problems) > 0 {
      TandemNative.Log(s"degraded: \(leave) went off in a session: leaving it (co-op cannot run without it)");
      system.CoopLeaveSaying("Degraded-CoreEnded");
    }
  }

  private static func StillOff(news: array<TandemDegradedEntry>) -> Int32 {
    let count = 0;
    for entry in news {
      count += entry.over ? 0 : 1;
    }
    return count;
  }

  // A session tandem.ini or the menu chose was dropped because a core
  // feature is off: said once, when a V is in the game.
  public static func SayRefused(game: GameInstance) -> Void {
    if !TandemDegraded.TakeRefused() {
      return;
    }
    let off = TandemDegraded.CoreOff();
    if ArraySize(off) == 0 {
      return;
    }
    let first = off[0];
    TandemText.Say(game, SimpleMessageType.Negative, 15.0, "Session-CoreOff", TandemText.F("Session-CoreOff", TandemDegradedSay.Name(first.id)), TandemText.FE(true, "Session-CoreOff", TandemDegradedSay.Name(first.id, true)));
  }

  // Why nothing can be hosted or joined, for the co-op menu's popup: one
  // paragraph per core feature that is off ("" when none).
  public static func CoreText() -> String {
    let text = "";
    for entry in TandemDegraded.CoreOff() {
      if StrLen(text) > 0 {
        text += "\n\n";
      }
      text += TandemText.F("Degraded-CoreOff", TandemDegradedSay.Name(entry.id), entry.reason);
    }
    return text;
  }

  // The status panel's lines (Coop.reds), in a session or not: what this
  // game runs without, the fallbacks it took, and what each other player's
  // game said.
  public static func StatusLines(english: Bool) -> array<String> {
    let lines: array<String>;
    for entry in TandemDegraded.Entries() {
      let what = TandemDegradedSay.Name(entry.id, english);
      if entry.player != 0u {
        ArrayPush(lines, TandemText.FE(english, "Degraded-Other", TandemCoop.NameOf(entry.player), what));
      } else if entry.fallback {
        ArrayPush(lines, TandemText.FE(english, "Degraded-StatusFallback", what, s"\(entry.count)"));
      } else if entry.chosen {
        ArrayPush(lines, TandemText.FE(english, "Degraded-StatusChosen", what));
      } else {
        ArrayPush(lines, TandemText.FE(english, "Degraded-StatusOff", what));
      }
    }
    return lines;
  }
}
