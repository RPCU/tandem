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
  // The settings page's Difficulty row (0 relaxed, 1 normal, 2 hard, 3 the
  // player's own mix) and Enemies row (0 as in solo, 1 a little tougher, 2
  // tougher, 3 much tougher, 4 another value), from the rules they stand for;
  // what one of tandem.ini's keys becomes when a step is picked ("": it stays).
  public static native func DifficultyOf(enemyScaling: Bool, enemyHealth: Float, stealth: Bool, levelGap: Int32) -> Int32
  public static native func DifficultyValue(preset: Int32, key: String) -> String
  public static native func EnemiesOf(enemyScaling: Bool, enemyHealth: Float) -> Int32
  public static native func EnemiesValue(enemies: Int32, key: String) -> String
}

// The session as our game lives it (core/session_rules.hpp, its doctests in
// tests/session_rules_test.cpp; plugin/src/coop_natives.cpp). Pure.
public native class TandemSessionRules extends IScriptable {
  // A reason no retry changes (a refusal, a code the relay does not know).
  public static native func JoinRefused(detail: String) -> Bool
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
