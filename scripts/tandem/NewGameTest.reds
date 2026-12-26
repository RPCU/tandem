// tools/game.sh cmd coop newv next [WHICH]: the game's own New Game pages
// (main menu Co-op, "Start a new co-op game" or "Create a new V"), each
// taken with the game's defaults, unattended: no key or click, whose
// letters land elsewhere on an AZERTY keyboard (scenarios coop-new-host,
// coop-new-guest). Each page does what its own button does (2.51's scripts,
// research ui.md §13.130 and §13.446):
// - Phantom Liberty's start choice (ExpansionNewGame): the base game, from
//   the lifepath (SetIsExpansionStandalone(false), as OnPressBaseGame), or
//   WHICH expansion: straight to Phantom Liberty (true, as OnPressExpansion),
//   the story up to it done (tools/saves/make-base.sh);
// - difficulty (DifficultySelectionMenu): its second of four, gameDifficulty
//   .Easy, the game's "Normal" (WHICH: story, normal, hard, veryhard);
// - lifepath (CharacterCreationBackstorySelectionMenu): Nomad (WHICH:
//   nomad, street, corpo), as OnReleaseNomad;
// - body (CharacterCreationGenderSelectionMenu): male (WHICH: male,
//   female), as OnReleaseMale; its page set the lifepath's attributes;
// - appearance (characterCreationBodyMorphMenu): the preset shown,
//   ConfirmCustomizedCharacter as its Next does;
// - attributes (CharacterCreationStatsMenu): the lifepath's, its 7 points
//   unspent, NextMenu as its confirmation does;
// - summary (characterCreationSummaryMenu): NextMenu, whose outro starts
//   the new game (FinalizeState, StartNewGame); while the game still
//   installs, taken again each half second.
// Only on a test game (tandem.ini's `saves = off`, which the test roles
// write): a player's New Game pages get no tick of ours. A page takes a
// command only once it has stood 2 s (its intro played) and only before
// the game (IsPreGame): the mirror's appearance page in game is
// the same class and leaves the commands to TandemSystem. The main menu's
// own controller is closed on these pages (MenuScenario_SingleplayerMenu
// closes it as it leaves), so nothing else takes them.

@addField(BaseCharacterCreationController)
private let m_tandemTicker: ref<inkAnimProxy>;

@addField(BaseCharacterCreationController)
private let m_tandemTicks: Int32;

@addField(BaseCharacterCreationController)
private let m_tandemPending: Bool;

// job thread safe: a menu controller's own fields and a widget of its own
// (no entity, no queue of the tick's), set up as the main menu's ticker is
// (Coop.reds, SingleplayerMenuGameController.OnInitialize).
@wrapMethod(BaseCharacterCreationController)
protected cb func OnInitialize() -> Bool {
  let result = wrappedMethod();
  // A test game only (the test roles' `test = on`, kept when a scenario
  // turns saves on): a player's pages get nothing of ours.
  if Equals(TandemNative.Setting("test"), "on") && this.GetSystemRequestsHandler().IsPreGame() {
    this.TandemNewVTicker();
  }
  return result;
}

// job thread safe: stops this controller's own animation.
@wrapMethod(BaseCharacterCreationController)
protected cb func OnUninitialize() -> Bool {
  if IsDefined(this.m_tandemTicker) {
    this.m_tandemTicker.Stop(true);
    this.m_tandemTicker = null;
  }
  return wrappedMethod();
}

@addMethod(BaseCharacterCreationController)
private func TandemNewVTicker() -> Void {
  let root = this.GetRootCompoundWidget();
  if !IsDefined(root) || IsDefined(this.m_tandemTicker) {
    return;
  }
  let clock = new inkCanvas();
  clock.SetName(n"tandem_newv_clock");
  clock.SetSize(Vector2(0.0, 0.0));
  clock.SetInteractive(false);
  clock.Reparent(root);
  let tick = new inkAnimTransparency();
  tick.SetStartTransparency(1.0);
  tick.SetEndTransparency(1.0);
  tick.SetDuration(0.5);
  let def = new inkAnimDef();
  def.AddInterpolator(tick);
  let options: inkAnimOptions; // assigned on every path: a plain struct, its two fields set below
  options.loopInfinite = true;
  options.loopType = inkanimLoopType.Cycle;
  this.m_tandemTicker = clock.PlayAnimationWithOptions(def, options);
  this.m_tandemTicker.RegisterToCallback(inkanimEventType.OnStartLoop, this, n"OnTandemNewVTick");
  this.m_tandemTicks = 0;
  TandemNative.Log(s"newv: page \(this.TandemNewVPage()) up");
}

// The page's name in the commands and the log.
@addMethod(BaseCharacterCreationController)
public func TandemNewVPage() -> String {
  if IsDefined(this as ExpansionNewGame) {
    return "start";
  }
  if IsDefined(this as DifficultySelectionMenu) {
    return "difficulty";
  }
  if IsDefined(this as CharacterCreationBackstorySelectionMenu) {
    return "lifepath";
  }
  if IsDefined(this as CharacterCreationGenderSelectionMenu) {
    return "body";
  }
  if IsDefined(this as characterCreationBodyMorphMenu) {
    return "appearance";
  }
  if IsDefined(this as CharacterCreationStatsMenu) {
    return "attributes";
  }
  if IsDefined(this as characterCreationSummaryMenu) {
    return "summary";
  }
  return "unknown";
}

@addMethod(BaseCharacterCreationController)
protected cb func OnTandemNewVTick(proxy: ref<inkAnimProxy>) -> Bool {
  this.m_tandemTicks += 1;
  if this.m_tandemTicks == 4 {
    TandemNative.Log(s"newv: page \(this.TandemNewVPage()) ready");
  }
  if this.m_tandemTicks < 4 {
    return true;
  }
  if this.m_tandemPending {
    this.TandemNewVNext("");
    return true;
  }
  let command = TandemNative.TakeCommand();
  if StrBeginsWith(command, "coop newv next") {
    this.TandemNewVNext(StrLen(command) > 15 ? StrMid(command, 15) : "");
  } else if StrLen(command) > 0 {
    TandemNative.Log(s"newv: page \(this.TandemNewVPage()): not a command of its own: \(command)");
  }
  return true;
}

// script logic: a test command's dispatch over the game's own pages, each
// doing what its own button does; no rule of co-op.
@addMethod(BaseCharacterCreationController)
private func TandemNewVNext(which: String) -> Void {
  let page = this.TandemNewVPage();
  let taken = "";
  let start = this as ExpansionNewGame;
  let difficulty = this as DifficultySelectionMenu;
  let lifepath = this as CharacterCreationBackstorySelectionMenu;
  let body = this as CharacterCreationGenderSelectionMenu;
  let appearance = this as characterCreationBodyMorphMenu;
  let summary = this as characterCreationSummaryMenu;
  if IsDefined(start) {
    taken = start.TandemTake(which);
  } else if IsDefined(difficulty) {
    taken = difficulty.TandemTake(which);
  } else if IsDefined(lifepath) {
    taken = lifepath.TandemTake(which);
  } else if IsDefined(body) {
    taken = body.TandemTake(which);
  } else if IsDefined(appearance) {
    appearance.ConfirmCustomizedCharacter();
    taken = "the preset shown";
  } else if IsDefined(summary) {
    if this.WaitForRunningInstalations() {
      if !this.m_tandemPending {
        TandemNative.Log("newv: summary: the game still installs: taken once it is done");
      }
      this.m_tandemPending = true;
      return;
    }
    this.m_tandemPending = false;
    this.NextMenu();
    taken = "the new game started";
  } else if IsDefined(this as CharacterCreationStatsMenu) {
    this.NextMenu();
    taken = "the lifepath's attributes";
  } else {
    taken = "nothing (not a page of the New Game)";
  }
  TandemNative.Log(s"newv: \(page): \(taken)");
}

@addMethod(ExpansionNewGame)
public func TandemTake(which: String) -> String {
  let expansion = Equals(which, "expansion");
  this.m_characterCustomizationState.SetIsExpansionStandalone(expansion);
  this.NextMenu();
  return expansion ? "straight to Phantom Liberty" : "the base game, from the lifepath";
}

// tools/game.sh cmd coop newgame (the main menu): the game's own New Game with
// no session chosen, for a save of a V that never met co-op.
@addMethod(SingleplayerMenuGameController)
private func TandemPlainNewGame() -> Void {
  if !Equals(TandemNative.Setting("test"), "on") {
    TandemNative.Log("coop: main menu: a plain new game: a test game's only");
    return;
  }
  TandemNative.Log("coop: main menu: a plain new game, no session");
  TandemCampaignNative.Loading(-1);
  this.m_menuEventDispatcher.SpawnEvent(n"OnNewGame");
}

@addMethod(DifficultySelectionMenu)
public func TandemTake(which: String) -> String {
  let level = gameDifficulty.Easy;
  let name = "normal";
  if Equals(which, "story") {
    level = gameDifficulty.Story;
    name = "story";
  } else if Equals(which, "hard") {
    level = gameDifficulty.Hard;
    name = "hard";
  } else if Equals(which, "veryhard") {
    level = gameDifficulty.VeryHard;
    name = "very hard";
  }
  this.SetDifficulty(level);
  return name;
}

@addMethod(CharacterCreationBackstorySelectionMenu)
public func TandemTake(which: String) -> String {
  let lifePath = t"LifePaths.Nomad";
  let name = "nomad";
  if Equals(which, "street") {
    lifePath = t"LifePaths.StreetKid";
    name = "street kid";
  } else if Equals(which, "corpo") {
    lifePath = t"LifePaths.Corporate";
    name = "corpo";
  }
  this.m_characterCustomizationState.SetLifePath(lifePath);
  this.m_eventDispatcher.SpawnEvent(n"OnAccept");
  return name;
}

@addMethod(CharacterCreationGenderSelectionMenu)
public func TandemTake(which: String) -> String {
  let male = !Equals(which, "female");
  this.m_characterCustomizationState.SetIsBodyGenderMale(male);
  this.m_characterCustomizationState.SetIsBrainGenderMale(male);
  this.m_eventDispatcher.SpawnEvent(n"OnAccept");
  return male ? "male" : "female";
}
