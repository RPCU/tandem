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

public class TandemIntroTick extends DelayCallback {
  public let intro: wref<TandemIntro>;

  public func Call() -> Void {
    if IsDefined(this.intro) {
      this.intro.Tick();
    }
  }
}

// A V made for a join plays its whole intro first (the user, 2026-12-31),
// alone, in its own world, and joins as it ends: joined in the middle, its
// frozen intro stood half done beside the host's, its people twice where both
// began the same way. The join chosen in the main menu stays chosen, not
// begun: from q000_done on (the lifepaths' end, before The Rescue) our V is
// saved once it is free, then the session begins, as a join from in game.
// (Before, it joined as its opening first let it go: Story.reds WatchOpening.)
public class TandemIntro {
  private let m_system: wref<TandemSystem>;
  private let m_save: ref<TandemNewVSave>;
  private let m_told: Bool;
  private let m_freeFor: Float;
  private let m_on: Bool;

  // This world's V has its intro to finish before the join chosen for it.
  // Not one past the prologue (a Phantom Liberty start skips the lifepaths).
  public static func Holds(game: GameInstance) -> Bool {
    let status = TandemNative.SessionStatus();
    let quests = GameInstance.GetQuestsSystem(game);
    return status.role == 2 && status.fromMenu && TandemNative.You() == 0u
      && TandemIntro.Plays(quests.GetFact(n"q000_done"), quests.GetFact(n"q001_done"), quests.GetFact(n"q101_done"));
  }

  public static func Plays(introDone: Int32, rescueDone: Int32, actOneDone: Int32) -> Bool {
    return introDone <= 0 && rescueDone <= 0 && actOneDone <= 0;
  }

  public func Start(system: ref<TandemSystem>) -> Void {
    this.m_system = system;
    this.m_on = true;
    TandemNative.Log("intro: our V's own intro first: the join waits for its end (q000_done)");
    this.Next();
  }

  private func Next() -> Void {
    let tick = new TandemIntroTick();
    tick.intro = this;
    GameInstance.GetDelaySystem(this.m_system.GetGameInstance()).DelayCallback(tick, 1.0, false);
  }

  // Once a second. The player chose something else meanwhile (the pause menu:
  // joined now, hosts, or no co-op): over.
  // script logic: engine glue, the waits in a row
  public func Tick() -> Void {
    let system = this.m_system;
    if !this.m_on || !IsDefined(system) {
      return;
    }
    let status = TandemNative.SessionStatus();
    if status.role != 2 || !system.AloneInWorld() {
      this.m_on = false;
      TandemNative.Log("intro: the join is another way now: waited for no more");
      return;
    }
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    let covered = TandemPartyHud.GameCovers(game);
    if !this.m_told && IsDefined(player) && !covered {
      this.m_told = true;
      TandemText.NoticeAs(game, SimpleMessageType.Neutral, 10.0, "Session-IntroFirst");
    }
    if GameInstance.GetQuestsSystem(game).GetFact(n"q000_done") <= 0 {
      this.Next();
      return;
    }
    let now = EngineTime.ToFloat(GameInstance.GetSimTime(game));
    if !IsDefined(this.m_save) {
      let held = TandemStory.OpeningHolds(IsDefined(player) ? PlayerPuppet.GetSceneTier(player) : 5, IsDefined(player), IsDefined(player) && TandemTravel.Seated(game, player), IsDefined(player) && VehicleComponent.IsMountedToVehicle(game, player), covered);
      this.m_freeFor = held ? 0.0 : this.m_freeFor + 1.0;
      if this.m_freeFor >= 3.0 {
        this.m_save = new TandemNewVSave();
        // (Its own story plays on meanwhile: a fight or a scene is no hurry.)
        this.m_save.Begin(game, TandemStorySystem.Get(game), now, 1800.0);
      }
      this.Next();
      return;
    }
    let done = TandemWorldOverlay.SavesOn() ? this.m_save.Step(now) : 1;
    if done == 0 {
      this.Next();
      return;
    }
    this.m_on = false;
    this.m_save.Stop();
    if done < 0 {
      TandemText.Notice(game, "HostWorld-NewVUnsaved");
    }
    TandemNative.Log(s"intro: over, our V \(done > 0 ? "saved" : "not saved"): the join chosen begins");
    system.JoinAfterIntro(done > 0);
  }
}
