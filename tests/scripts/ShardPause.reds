// A shard's text read with another player in the session (scripts/tandem/
// Pause.reds, LiftShard): our world goes on under it, and nothing but that
// popup's own pause is ever lifted.

public abstract class VmStubsShardPause {
  public static func TandemNative_PausedChanges() -> Int32 {
    return TandemVmGetInt("pausedChanges");
  }

  // TandemVmSetInt("partnerPaused", PLAYER): in their pause menu.
  public static func TandemNative_PausedPlayers() -> array<Uint32> {
    let out: array<Uint32>;
    if TandemVmGetInt("partnerPaused") != 0 {
      ArrayPush(out, Cast<Uint32>(TandemVmGetInt("partnerPaused")));
    }
    return out;
  }

  public static func TandemNative_PhysicsBacklog() -> Int32 {
    return -1;
  }
}

// The game's pause: asked for, it is in a frame later, and an unpause asked
// for before that does nothing (2.51, pair-menu-texts 2026-12-24).
public class VmPauseHandler extends inkISystemRequestsHandler {
  public let vmPaused: Bool;
  public let vmAsked: Bool;
  public let vmLifts: Int32;

  public func PauseGame() -> Void {
    this.vmAsked = true;
  }

  public func UnpauseGame() -> Void {
    if this.vmPaused {
      this.vmPaused = false;
      this.vmLifts += 1;
    }
  }

  public func IsGamePaused() -> Bool {
    return this.vmPaused;
  }

  public func VmFrame() -> Void {
    this.vmPaused = this.vmPaused || this.vmAsked;
    this.vmAsked = false;
  }
}

public class VmPauseHud extends TandemPartyHud {
  public func PausedBy(text: String) -> Bool {
    TandemVmSetStr("pausedNote", text);
    return StrLen(text) > 0;
  }
}

public class VmPausePresence extends TandemPresenceSync {
  public func Hud() -> ref<TandemPartyHud> {
    return new VmPauseHud();
  }
}

public class VmPauseSystem extends TandemSystem {
  public let vmPresence: ref<TandemPresenceSync>;
  public let vmPause: ref<TandemPause>;
  public let vmLeft: Int32;

  public func EndForCredits() -> Void {}

  public func Presence() -> ref<TandemPresenceSync> {
    return this.vmPresence;
  }

  public func CoopLeaveSaying(notice: String) -> Void {
    this.vmLeft += 1;
  }

  public func PauseSync() -> ref<TandemPause> {
    return this.vmPause;
  }
}

@addMethod(TandemPause)
public func VmHandler(handler: ref<VmPauseHandler>) -> Void {
  this.m_handler = handler;
}

// The popup's pause, as its PauseGameState has it (Time.reds' wrap first; the
// handler it asks is a native no stub answers here).
public abstract class VmShard {
  public static func Popup(handler: ref<VmPauseHandler>, up: Bool) -> Void {
    TandemPause.ShardUp(up);
    if up {
      handler.PauseGame();
    } else {
      handler.UnpauseGame();
    }
  }
}

public class TandemVmTestShardPause {
  private static func Begin(others: Int32) -> ref<VmPauseHandler> {
    VmScene.Reset();
    TandemVmSetInt("started", 1);
    TandemVmSetInt("pausedChanges", 0);
    TandemVmSetInt("partnerPaused", 0);
    if others > 0 {
      VmSession.Join(5u, "Rook");
    }
    let handler = new VmPauseHandler();
    TandemVmSet("pauseHandler", handler); // (kept: the pause holds it weakly)
    let system = new VmPauseSystem();
    system.vmPause = new TandemPause();
    system.vmPause.Start(GetGameInstance());
    system.vmPause.SetReady();
    system.vmPause.VmHandler(handler);
    TandemVmSet("system:TandemSystem", system);
    return handler;
  }

  // The engine's frame, then ours: is the world paused after it?
  private static func Frame(handler: ref<VmPauseHandler>) -> Bool {
    handler.VmFrame();
    (TandemVmGet("system:TandemSystem") as VmPauseSystem).vmPause.Update();
    return handler.vmPaused;
  }

  public static func TestOurWorldGoesOnUnderAShard() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    VmShard.Popup(handler, true);
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "read: our world runs");
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "and goes on");
    // Asked for again under it: lifted again.
    handler.PauseGame();
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "for as long as it is up");
    TandemVmEqualInt(handler.vmLifts, 2, "each pause lifted once");
    VmShard.Popup(handler, false);
    handler.PauseGame();
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "closed: a pause is nobody's to lift");
  }

  public static func TestAloneAShardPauses() -> Void {
    let handler = TandemVmTestShardPause.Begin(0);
    VmShard.Popup(handler, true);
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "alone: single player's");
    // A partner comes in while it is read.
    VmSession.Join(5u, "Rook");
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "our world runs from then on");
  }

  // The pause menu's pause, ours or the death screen's, stands whatever a
  // shard's popup has said.
  public static func TestThePauseMenuStaysPaused() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    VmShard.Popup(handler, true);
    TandemVmTestShardPause.Frame(handler);
    TandemPause.Background(true);
    handler.PauseGame();
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "its pause stands");
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "and goes on standing");
    TandemPause.Background(false);
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "gone, the shard still up: the world runs");
  }

  // A partner's pause menu stops us too, shard or not; over, our world runs
  // though the shard is up still.
  public static func TestAPartnersPauseHoldsUnderAShard() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    VmShard.Popup(handler, true);
    TandemVmSetInt("partnerPaused", 5);
    TandemVmSetInt("pausedChanges", 1);
    TandemVmTestShardPause.Frame(handler);
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "paused with them");
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "for as long as they are");
    TandemVmSetInt("partnerPaused", 0);
    TandemVmSetInt("pausedChanges", 2);
    TandemVmAssert(!TandemVmTestShardPause.Frame(handler), "they are back: our world runs");
  }

  // Who paused is said by the note, while it lasts; the notification queue
  // waits for the world, so its notice came up once they were back. It is left
  // for a HUD that cannot draw the note.
  public static func TestWhoPausedIsSaidOnce() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    TandemVmSetStr("notice", "");
    TandemVmSetInt("partnerPaused", 5);
    TandemVmSetInt("pausedChanges", 1);
    TandemVmTestShardPause.Frame(handler);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Pause-By: Rook paused the game", "no HUD: the notice");

    handler = TandemVmTestShardPause.Begin(1);
    let system = TandemVmGet("system:TandemSystem") as VmPauseSystem;
    system.vmPresence = new VmPausePresence();
    TandemVmSetStr("notice", "");
    TandemVmSetInt("partnerPaused", 5);
    TandemVmSetInt("pausedChanges", 1);
    TandemVmTestShardPause.Frame(handler);
    TandemVmEqualStr(TandemVmGetStr("pausedNote"), "Rook paused the game", "the note");
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "and no notice after it");
    TandemVmSetInt("partnerPaused", 0);
    TandemVmSetInt("pausedChanges", 2);
    TandemVmTestShardPause.Frame(handler);
    TandemVmEqualStr(TandemVmGetStr("pausedNote"), "", "gone with the pause");
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "nothing said once they are back");
  }

  // Our pause menu's Exit while a partner is in theirs: its close leaves our
  // world paused, and our tick, which made the exit, with it. A player could not
  // quit until the partner came back.
  public static func TestOurExitWhileAPartnerIsPaused() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    let system = TandemVmGet("system:TandemSystem") as VmPauseSystem;
    system.m_you = 2u;
    system.m_pause = system.vmPause;
    system.m_saves = new TandemSaves();
    system.m_saves.VmTestStart(system);
    TandemVmSetInt("leaveStep", 1);
    TandemVmSetInt("partnerPaused", 5);
    TandemVmSetInt("pausedChanges", 1);
    TandemVmTestShardPause.Frame(handler);
    TandemVmAssert(TandemVmTestShardPause.Frame(handler), "paused with them");
    TandemPause.Frame(GetGameInstance());
    TandemVmEqualInt(system.vmLeft, 0, "no exit asked: nothing");
    TandemVmSetInt("exitAsked", 1);
    TandemPause.Frame(GetGameInstance());
    TandemVmEqualInt(system.vmLeft, 1, "the exit begins: out of the session, our V saved first");
    TandemPause.Frame(GetGameInstance());
    TandemVmEqualInt(system.vmLeft, 1, "once");
  }

  // Our Save, a guest's, while a partner is paused: made then, not when they
  // come back.
  public static func TestOurSaveWhileAPartnerIsPaused() -> Void {
    let handler = TandemVmTestShardPause.Begin(1);
    let system = TandemVmGet("system:TandemSystem") as VmPauseSystem;
    system.m_you = 2u;
    system.m_pause = system.vmPause;
    system.m_saves = new TandemSaves();
    system.m_saves.VmTestStart(system);
    TandemVmSetInt("partnerPaused", 5);
    TandemVmSetInt("pausedChanges", 1);
    TandemVmTestShardPause.Frame(handler);
    TandemVmTestShardPause.Frame(handler);
    TandemPause.Frame(GetGameInstance());
    TandemVmAssert(!StrContains(TandemVmGetStr("logAll"), "save: asked as a guest"), "none asked: nothing");
    TandemVmSetInt("saveAsked", 1);
    TandemPause.Frame(GetGameInstance());
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "save: asked as a guest"), "taken under their pause");
  }
}
