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
  public static native func Entries(page: Int32, problems: Bool, inGame: Bool, inSession: Bool, hosting: Bool, code: Bool, campaign: Bool, fromMenu: Bool, hostKey: Bool, lastV: Bool, saves: Int32) -> array<Int32>
  // The session's status line: 0 HostAtLoad, 1 HostFailed, 2 Hosting, 3
  // JoinAtLoad, 4 in the session, 5 Retrying, 6 JoinFailed, 7 Connecting,
  // 8 none.
  public static native func StatusLine(role: Int32, state: Int32) -> Int32
}
