// The co-op menu's Public sessions, asked of the plugin
// (plugin/src/lobby_natives.cpp, tandem/lobby.hpp, its doctests;
// docs/architecture/coop-menu.md, "Public sessions"). Keep the two in sync:
// tools/check-natives.py checks them. Refresh walks the relays' lobby list
// on a thread of the plugin's; the rest read its last walk: any thread.

public native class TandemLobby extends IScriptable {
  // A relay is set (tandem.ini's relay).
  public static native func HasRelay() -> Bool
  // Walk the list again (false: no relay, a walk under way, or one began
  // under 3 s ago).
  public static native func Refresh() -> Bool
  public static native func Busy() -> Bool
  // Walks finished: the page is built again when it changes.
  public static native func Generation() -> Int32
  // The last walk stopped short (no answer, refused; the log says why).
  public static native func Failed() -> Bool
  public static native func Count() -> Int32
  // Row `index`, in the order to show: its join code ("K7Q-2M9"), its
  // host's name, players and most, region.
  public static native func Code(index: Int32) -> String
  public static native func Name(index: Int32) -> String
  public static native func Players(index: Int32) -> Int32
  public static native func Most(index: Int32) -> Int32
  public static native func Region(index: Int32) -> String
  // Whether it can be joined from here: 0 joinable, 1 full, 2 another
  // tandem version, 3 another game patch, 4 no Phantom Liberty; and
  // theirs for 2 and 3 ("0.3.1", "2.50").
  public static native func Fit(index: Int32) -> Int32
  public static native func Theirs(index: Int32) -> String
  // Our own session in the list (lobby = public, hosting on a relay): 0
  // not listed, 1 waiting for the relay, 2 listed, 3 refused.
  public static native func Listed() -> Int32
}
