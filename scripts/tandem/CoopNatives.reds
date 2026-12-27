// The co-op menu's rules, asked of the plugin (plugin/src/coop_natives.cpp,
// tandem/coop_menu.hpp, its doctests; docs/architecture/coop-menu.md). Keep
// the two in sync: tools/check-natives.py checks them with Natives.reds.
// Pure: any thread. Pages are TandemCoopPage's numbers, actions
// TandemCoopAction's.

public native class TandemCoopRules extends IScriptable {
  // Where Back (and Esc) leads.
  public static native func Up(page: Int32) -> Int32
  // The page's fixed entries in order (after the Join list's hosts and the
  // Settings page's rows).
  public static native func Entries(page: Int32, problems: Bool, inGame: Bool, inSession: Bool, hosting: Bool, code: Bool, campaign: Bool, fromMenu: Bool, hostKey: Bool, lastV: Bool, saves: Int32, waiting: Bool, done: Bool) -> array<Int32>
  // The session's status line: 0 HostAtLoad, 1 HostFailed, 2 Hosting, 3
  // JoinAtLoad, 4 in the session, 5 Retrying, 6 JoinFailed, 7 Connecting,
  // 8 none.
  public static native func StatusLine(role: Int32, state: Int32) -> Int32
  // A recent host's Join row: 0 plain, 1 joinable, 2 online not open, 3
  // offline, 4 online by its address's probe.
  public static native func RecentRow(presence: Int32, reach: Int32) -> Int32
  // A join by code, by what the relay said of it (TandemNative.CodeState) and
  // the seconds since it was asked: 0 wait, 1 go on, 2 no game has it.
  public static native func JoinStep(state: Int32, waited: Float) -> Int32
  // A setting's next choice, up or down; round: past the last, the first.
  public static native func ChoiceStep(index: Int32, count: Int32, up: Bool, round: Bool) -> Int32
  // The settings page's multipliers: 0 enemy health, 1 detection (value: per
  // extra player; off: x1.0), 2 enemy damage (value: the multiplier). For
  // this many players, "x1.6"; one step up or down as tandem.ini writes it
  // ("off": x1.0 of the first two), round: past the top, the lowest again.
  public static native func Times(which: Int32, on: Bool, value: Float, players: Int32) -> String
  public static native func TimesStep(which: Int32, on: Bool, value: Float, up: Bool, round: Bool) -> String
}

// The session as our game lives it (core/session_rules.hpp, its doctests in
// tests/session_rules_test.cpp; plugin/src/coop_natives.cpp). Pure.
public native class TandemSessionRules extends IScriptable {
  // A reason no retry changes (a refusal, a code the relay does not know).
  public static native func JoinRefused(detail: String) -> Bool
  // How our last session as a guest ended, kept while the game runs (our
  // scripts are made anew by the load that takes us home): NoteEnd its
  // reason ("": we left, or a new one began), LastEnd as sessionrules::EndOf
  // (0 we left, 1 the connection was lost, 2 the host ended it).
  public static native func NoteEnd(reason: String)
  public static native func LastEnd() -> Int32
  // The join's watch, as bits: 1 the host could not open, 2 give up (the
  // reason given), 4 a retry said, 8 the reason noted, 16 no answer for a
  // minute: give up.
  public static native func WatchJoin(role: Int32, state: Int32, arriving: Bool, hostFailSaid: Bool, detail: String, said: String, sinceLoad: Float) -> Int32
  // The host's join code on screen: 0 nothing, 1 the code, 2 the relay's problem.
  public static native func CodeNotice(you: Uint32, host: Bool, code: String, shownCode: String, relay: String, shownRelay: String) -> Int32
  // A player who joins is news (after our first 3 s in the session; a
  // host's after its first half second: not the welcome told again).
  public static native func JoinNews(you: Uint32, host: Bool, now: Float, sessionAt: Float) -> Bool
  // Our world standing still while we tick (not behind a loading screen or
  // a menu: `held`): how long it has stood, in real seconds, after a tick
  // whose clocks went `realStep` and `worldStep`; what the step from
  // `before` to `after` says, as bits: 1 log it, 2 tell the player, 4 it
  // runs again.
  public static native func StillFor(before: Float, realStep: Float, worldStep: Float, held: Bool) -> Float
  public static native func StillNews(before: Float, after: Float) -> Int32
  // A sentence the plugin built in English (why a join was refused, how two
  // installations differ, why co-op is off): its key in Text.reds ("": not
  // one we know), and the parts its translation shows (0, 1).
  public static native func SaidKey(sentence: String) -> String
  public static native func SaidPart(sentence: String, index: Int32) -> String
}
