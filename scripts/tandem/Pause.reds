// The pause menu pauses everyone; nothing else does (docs/architecture/time.md,
// open problems). Our pause menu opening and closing goes to the others;
// while any other player is in theirs, our world is paused the way the pause
// menu pauses it (PauseMenuBackgroundGameController: the system requests
// handler's PauseGame / UnpauseGame), without opening our menu. A shard's
// popup asks for the same pause: lifted while another player is here
// (LiftShard).
//
// Our own delayed tick (TandemSystem.Tick) stands still while the world is
// paused, so the plugin calls TandemPause.Frame every frame instead
// (plugin/src/main.cpp, the running game state).

public class TandemPause {
  private let m_game: GameInstance;
  // The world has loaded (TandemSystem: "playing"): a pause before that
  // would hold up the load.
  private let m_ready: Bool;
  // Our pause menu is open.
  private let m_menuOpen: Bool;
  // Our pause menu was open already when the session began (Host this game
  // is picked in it): taken as opened on the first frame of the session.
  // Unknown, its commands went to the still-world path (names-prompt
  // 2026-12-22: `coop menu root` found no menu) and the others were never
  // told our world stood paused.
  private let m_menuUpAtStart: Bool;
  // We asked for a pause for the others, not given back yet.
  private let m_holding: Bool;
  // The world was paused already when we held it, by a menu of our own
  // player's (our V's death screen, a vendor): that pause is the menu's, our
  // release leaves it. Unpaused under the death screen, the host's world ran
  // on with its V dead after a guest's pause menu (soak-host, 2026-12-05:
  // the death screen 78 to 315 s, then a guest's pause and resume).
  private let m_borrowed: Bool;
  // The plugin's per-frame call has reached us (logged once).
  private let m_framesSeen: Bool;
  // The system's tick count last seen here, and the frames since it moved:
  // a world paused by a menu (the trade table, a vendor) takes the test
  // commands here, as the pause menu does (Coop.reds).
  private let m_tickSeen: Int32;
  private let m_stillFrames: Int32;
  // The other players in their pause menu, as of PausedChanges() m_seen.
  private let m_paused: array<Uint32>;
  private let m_seen: Int32;
  private let m_handler: wref<inkISystemRequestsHandler>;
  // The physics watch (research/engine/time.md §13.100): while the world is
  // paused, writes to physics bodies queue up undrained, and past the queue's
  // room the engine overwrites its own heap. The backlog is logged as it
  // grows; near the limit the pause is lifted for a frame or a few so the
  // physics update drains it. Frames paused, the backlog's peak, the last
  // 4096-entry step logged, frames left lifted (0: not lifting), lifts.
  private let m_pausedFrames: Int32;
  private let m_backlogPeak: Int32;
  private let m_backlogLogged: Int32;
  private let m_lifting: Int32;
  private let m_lifts: Int32;
  // A shard's popup is up (Time.reds, Activities.reds: its own calls), and
  // its pause was lifted (said once a popup).
  private let m_shard: Bool;
  private let m_shardSaid: Bool;
  // The pause menu's background is up, the death screen's too (it pauses the
  // game itself): its pause is never lifted.
  private let m_background: Bool;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    // Said, as Activities.reds Start: a save loaded from the pause menu.
    TandemNative.SendPaused(false);
  }

  public func SetReady() -> Void {
    this.m_ready = true;
  }

  // Our pause menu is up as the session begins (TandemSystem.BeginSession).
  public func MenuUpAtStart() -> Void {
    this.m_menuUpAtStart = true;
    this.m_background = true;
  }

  // The world goes away (another save, the main menu): give our pause back.
  public func Stop() -> Void {
    this.Release();
    this.m_ready = false;
    ArrayClear(this.m_paused);
    this.ShowNote();
    this.m_lifting = 0;
    this.m_pausedFrames = 0;
    this.m_backlogPeak = 0;
    this.m_backlogLogged = 0;
    this.m_lifts = 0;
  }

  public static func Of(game: GameInstance) -> ref<TandemPause> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) {
      return null;
    }
    return system.PauseSync();
  }

  // Every frame, from the plugin, paused or not.
  // No return type: RedLib's CallStatic counts one as an extra argument and
  // refuses the call when the plugin passes only the game.
  public static func Frame(game: GameInstance) {
    // The plugin has no game instance to hand: an empty one comes in, which
    // finds no system. The game's own global is the right one.
    let pause = TandemPause.Of(GetGameInstance());
    if IsDefined(pause) {
      if !pause.m_framesSeen {
        pause.m_framesSeen = true;
        TandemNative.Log("pause: following the other players' pause menus every frame");
      }
      pause.Update();
      pause.WatchTestReset();
      pause.TakeCommandWhilePaused();
      pause.EndForCredits();
      pause.AskedWhileHeld();
    }
  }

  // The ending's credits end the session (TandemSystem.EndForCredits) even
  // when our tick stands still under their menu.
  private func EndForCredits() -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    if IsDefined(system) {
      system.EndForCredits();
    }
  }

  // Our pause menu's Exit, and a guest's Save, close it for our tick to make
  // them (Coop.reds TandemHoldExit, HandlePressToSaveGame); a partner still in theirs holds our world, and our tick
  // with it: made here, or a player could not quit until they came back.
  private func AskedWhileHeld() -> Void {
    if !this.m_holding || this.m_menuOpen {
      return;
    }
    let system = TandemSystem.Of(GetGameInstance());
    if IsDefined(system) {
      system.TakeAsked();
    }
  }

  // (test) A running test reset sees every frame, the world paused too:
  // a pause it cannot end (a death screen, our menu) fails it at once.
  private func WatchTestReset() -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    let reset = IsDefined(system) ? system.TestReset() : null;
    if IsDefined(reset) {
      reset.Frame(this.m_menuOpen);
    }
  }

  // (test, tools/game.sh cmd) commands while the tick stands still.
  private func TakeCommandWhilePaused() -> Void {
    // Our pause menu's own clock takes them (Coop.reds: coop menu and coop
    // pick drive it; taken here first they found no menu, 2026-11-23).
    if this.m_menuOpen {
      return;
    }
    let system = GameInstance.GetScriptableSystemsContainer(GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
    if !IsDefined(system) {
      return;
    }
    let ticks = system.Ticks();
    if ticks != this.m_tickSeen {
      this.m_tickSeen = ticks;
      this.m_stillFrames = 0;
      return;
    }
    this.m_stillFrames += 1;
    if this.m_stillFrames < 30 {
      return;
    }
    let command = TandemNative.TakeCommand();
    if StrLen(command) > 0 {
      TandemNative.Log(s"command (world paused): \(command)");
      system.RunCommandStill(command);
    }
  }

  // The pause menu's background (it pauses the game) came up or went away.
  // The death menu uses the same background: a V's death pauses nobody else.
  // IsDead says no for a V killed in its car (its wreck blew up under it:
  // our pause "opened" for everyone, wheels-host, 2026-12-06): the death
  // state's DisplayDeathMenu says it, and the log line tells
  // tools/scenario.sh (repair) the game needs a new load.
  public static func MenuOpened(owner: ref<GameObject>) -> Void {
    if !IsDefined(owner) {
      return;
    }
    if TandemRevive.DeathScreen(owner) {
      TandemNative.Log("revive: our V dies: death screen up (its menu opened)");
      return;
    }
    if owner.IsDead() {
      return;
    }
    let system = TandemSystem.Of(owner.GetGame());
    if IsDefined(system) {
      system.NotePauseMenu(true);
    }
    let pause = TandemPause.Of(owner.GetGame());
    if IsDefined(pause) {
      pause.OpenMenu();
    }
  }

  public static func MenuClosed(owner: ref<GameObject>) -> Void {
    if !IsDefined(owner) {
      return;
    }
    let system = TandemSystem.Of(owner.GetGame());
    if IsDefined(system) {
      system.NotePauseMenu(false);
    }
    let pause = TandemPause.Of(owner.GetGame());
    if IsDefined(pause) {
      pause.CloseMenu();
    }
  }

  public func OpenMenu() -> Void {
    if this.m_menuOpen || !TandemNative.IsStarted() {
      return;
    }
    this.m_menuOpen = true;
    TandemNative.SendPaused(true);
    TandemNative.Log("pause: our pause menu opened, pausing everyone");
  }

  public func CloseMenu() -> Void {
    this.m_menuUpAtStart = false;
    if !this.m_menuOpen {
      return;
    }
    this.m_menuOpen = false;
    TandemNative.SendPaused(false);
    TandemNative.Log("pause: our pause menu closed");
    // At once: if someone else is still paused, the world must not run for
    // a frame (the menu's close has just unpaused it).
    this.Update();
  }

  private func Handler() -> wref<inkISystemRequestsHandler> {
    if !IsDefined(this.m_handler) {
      this.m_handler = GameInstance.GetSystemRequestsHandler();
    }
    return this.m_handler;
  }

  public func Update() -> Void {
    if this.m_menuUpAtStart && TandemNative.IsStarted() {
      this.m_menuUpAtStart = false;
      TandemNative.Log("pause: our pause menu open as the session began");
      this.OpenMenu();
    }
    let changes = TandemNative.PausedChanges();
    if changes != this.m_seen {
      this.m_seen = changes;
      this.Report(TandemNative.PausedPlayers());
    }
    if !this.m_ready {
      return;
    }
    let handler = this.Handler();
    if !IsDefined(handler) {
      return;
    }
    if this.m_lifting > 0 {
      this.Lifting(handler);
      return;
    }
    let wanted = ArraySize(this.m_paused) > 0;
    if wanted && !this.m_holding {
      this.m_borrowed = handler.IsGamePaused();
      handler.PauseGame();
      this.m_holding = true;
      let how = this.m_borrowed ? ", already paused by a menu of ours: left to it" : "";
      TandemNative.Log(s"pause: world paused (\(ArraySize(this.m_paused)) player(s) in the pause menu\(how))");
    } else if wanted && !handler.IsGamePaused() {
      // Our own pause menu (or the menu we borrowed the pause from) closed
      // and unpaused it: hold it again, ours now.
      handler.PauseGame();
      this.m_borrowed = false;
    } else if !wanted && this.m_holding && !this.m_menuOpen {
      // With our menu open, its close gives the world back instead.
      this.Release();
      TandemNative.Log("pause: world resumed");
    }
    this.LiftShard(handler);
    if handler.IsGamePaused() && (this.m_holding || this.m_menuOpen) {
      this.Watch(handler);
    } else if this.m_pausedFrames > 0 {
      this.WatchOver();
    }
  }

  // A shard's popup is up, or closed.
  public static func ShardUp(up: Bool) -> Void {
    let pause = TandemPause.Of(GetGameInstance());
    if IsDefined(pause) {
      pause.m_shard = up;
      pause.m_shardSaid = false;
    }
  }

  // The pause menu's background, or the death screen's, comes up or goes.
  public static func Background(up: Bool) -> Void {
    let pause = TandemPause.Of(GetGameInstance());
    if IsDefined(pause) {
      pause.m_background = up;
    }
  }

  // Our V reads a shard with another player in the session: the pause its
  // popup asks for is lifted, on every frame while the popup is up, for the
  // people and cars our game runs stand still for everyone in it. (Unpaused
  // in the popup's own call, before the pause was in, the world stopped all
  // the same: pair-menu-texts, 2026-12-24.) Here, not in our tick, which
  // stands still with the world. Never the pause menu's nor a partner's.
  private func LiftShard(handler: wref<inkISystemRequestsHandler>) -> Void {
    if !this.m_shard || this.m_background || this.m_menuOpen || this.m_holding || !handler.IsGamePaused() || !TandemTime.SharedWorld() {
      return;
    }
    handler.UnpauseGame();
    if !this.m_shardSaid {
      this.m_shardSaid = true;
      TandemNative.Log("time: a shard's popup paused the shared world: unpaused while it is read, only the pause menu stops it");
    }
  }

  // Every frame of a co-op pause (ours to hold, or our menu's in a session).
  private func Watch(handler: wref<inkISystemRequestsHandler>) -> Void {
    this.m_pausedFrames += 1;
    let backlog = TandemNative.PhysicsBacklog();
    if backlog < 0 {
      return; // the watch is off (the plugin logged why)
    }
    if backlog > this.m_backlogPeak {
      this.m_backlogPeak = backlog;
    }
    let limit = TandemNative.PhysicsBacklogLimit();
    let step = backlog / 4096;
    if step > this.m_backlogLogged {
      this.m_backlogLogged = step;
      TandemNative.Log(s"pause: physics backlog \(backlog) of \(limit) entries after \(this.m_pausedFrames) paused frames");
    }
    if backlog >= limit / 4 * 3 {
      handler.UnpauseGame();
      this.m_lifting = 10;
      this.m_lifts += 1;
      TandemNative.Log(s"pause: physics backlog \(backlog) of \(limit): the pause lifted for the physics to drain");
    }
  }

  // The world runs for the physics to drain its queue; paused again once it
  // has (or after 10 frames), if still wanted.
  private func Lifting(handler: wref<inkISystemRequestsHandler>) -> Void {
    this.m_lifting -= 1;
    let backlog = TandemNative.PhysicsBacklog();
    if backlog >= 1024 && this.m_lifting > 0 {
      return;
    }
    this.m_lifting = 0;
    let again = (this.m_holding && ArraySize(this.m_paused) > 0) || this.m_menuOpen || this.m_borrowed;
    if again && !handler.IsGamePaused() {
      handler.PauseGame();
    }
    this.m_backlogLogged = backlog / 4096;
    let what = again ? "paused again" : "not paused any more";
    TandemNative.Log(s"pause: physics backlog \(backlog) after the lift, \(what)");
  }

  // A co-op pause is over: what the physics queue did during it.
  private func WatchOver() -> Void {
    TandemNative.Log(s"pause: over after \(this.m_pausedFrames) frames, physics backlog peaked at \(this.m_backlogPeak), \(this.m_lifts) lift(s)");
    this.m_pausedFrames = 0;
    this.m_backlogPeak = 0;
    this.m_backlogLogged = 0;
    this.m_lifts = 0;
  }

  private func Release() -> Void {
    if !this.m_holding {
      return;
    }
    this.m_holding = false;
    let borrowed = this.m_borrowed;
    this.m_borrowed = false;
    let handler = this.Handler();
    // Only if still paused (our menu's close may have unpaused it already),
    // and only our own pause: a borrowed one stays with its menu.
    if IsDefined(handler) && handler.IsGamePaused() && !borrowed {
      handler.UnpauseGame();
    }
  }

  // Who paused or resumed since the last look, in the log; on screen the
  // paused note, for as long as it lasts. A notice only where the note has no
  // HUD to stand on: the notification queue waits for the world, so its
  // "NAME paused the game" would come up once NAME is back.
  private func Report(now: array<Uint32>) -> Void {
    let news = "";
    for player in now {
      if !ArrayContains(this.m_paused, player) {
        let name = this.NameOf(player);
        TandemNative.Log(s"pause: \(name) paused the game");
        news = name;
      }
    }
    for player in this.m_paused {
      if !ArrayContains(now, player) {
        TandemNative.Log(s"pause: \(this.NameOf(player)) resumed");
      }
    }
    this.m_paused = now;
    if ArraySize(now) == 0 {
      TandemNoticeLine.End("pause");
    }
    if !this.ShowNote() && StrLen(news) > 0 {
      TandemText.Notice(this.m_game, "Pause-By", news);
    }
  }

  // Who holds our world paused, on screen while it stands still, drawn by the
  // frame call (PartyHud.reds PausedBy). True: it is on screen.
  private func ShowNote() -> Bool {
    let names = "";
    for player in this.m_paused {
      names += StrLen(names) > 0 ? s", \(this.NameOf(player))" : this.NameOf(player);
    }
    let text = StrLen(names) > 0 ? TandemText.F("Pause-By", names) : "";
    let presence = TandemPresenceSync.Of(this.m_game);
    let hud = IsDefined(presence) ? presence.Hud() : null;
    return IsDefined(hud) && hud.PausedBy(text);
  }

  private func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : s"player \(player)";
  }

}

// Where vanilla pauses for the pause menu (final.reds,
// PauseMenuBackgroundGameController): our menu's state goes to the others.
@wrapMethod(PauseMenuBackgroundGameController)
protected cb func OnInitialize() -> Bool {
  TandemNative.HookRan(n"Pause.PauseMenuBackgroundGameController.OnInitialize");
  TandemPause.Background(true);
  let result = wrappedMethod();
  TandemPause.MenuOpened(this.GetPlayerControlledObject());
  return result;
}

@wrapMethod(PauseMenuBackgroundGameController)
protected cb func OnUninitialize() -> Bool {
  TandemNative.HookRan(n"Pause.PauseMenuBackgroundGameController.OnUninitialize");
  let result = wrappedMethod();
  TandemPause.Background(false);
  TandemPause.MenuClosed(this.GetPlayerControlledObject());
  return result;
}
