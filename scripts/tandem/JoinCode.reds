// A join by code the pause menu asked, between the relay's word on it and
// the join itself (docs/architecture/coop-menu.md, "Joining by code"). The
// menu may close before that word comes: TandemSystem keeps the join, and
// its tick goes on with it and says how it ended.

public class TandemPendingJoin {
  // The code, "" none waits.
  private let m_code: String;
  // Seconds since it was asked, and since the open menu last looked at it.
  private let m_waited: Float;
  private let m_sinceMenu: Float;

  // Asked by the pause menu (another code replaces the last).
  public func Start(code: String) -> Void {
    this.m_code = code;
    this.m_waited = 0.0;
    this.m_sinceMenu = 0.0;
  }

  // Hosting, another join, a leave: the player chose something else.
  public func Drop() -> Void {
    this.m_code = "";
  }

  public func Waits() -> Bool {
    return StrLen(this.m_code) > 0;
  }

  // The menu's tick, while it is open: it asks the player again itself.
  public func SeenByMenu(waited: Float) -> Void {
    this.m_waited = waited;
    this.m_sinceMenu = 0.0;
  }

  // The system's tick, `seconds` since its last: 0 nothing (no join waits,
  // the menu has it, no word yet), 1 join it now, 2 no game has it. Told
  // once: Take first gives the code.
  public func Step(seconds: Float) -> Int32 {
    if !this.Waits() {
      return 0;
    }
    // (A pause between two ticks is not a relay that says nothing.)
    let passed = MinF(seconds, 0.5);
    this.m_waited += passed;
    this.m_sinceMenu += passed;
    if this.m_sinceMenu < 1.0 {
      return 0;
    }
    return TandemCoopRules.JoinStep(TandemNative.CodeState(this.m_code), this.m_waited);
  }

  public func Take() -> String {
    let code = this.m_code;
    this.m_code = "";
    return code;
  }
}
