// Trade between two players (docs/architecture/trade.md): give, swap or
// sell items and eddies to the player standing beside us.
//
// Beside another player's puppet, out of combat, the game's interaction
// prompt offers "Trade" (and the player's entry in the phone, at any
// distance: PhoneContacts.reds); the other player gets a request to accept (the
// phone key, as a regroup offer) within 15 s. The table is the game's own
// stash screen (FullscreenVendorGameController in storage mode), opened on
// the other player's puppet: our inventory on one side, the table on the
// other. A click puts an item on the table or takes ours back; eddies and
// an asked price (a sale) are typed into the game's input popup; both
// agree, the host commits, and only then does anything change hands.
//
// Nothing moves while the table is open: the screen's own transfer
// (VendorDataManager.TransferItem) is taken over, our side of the table is
// a list here, and the table's side of the screen shows copies. So closing
// the screen, walking away, a fight, a crash or a lost connection leave
// both inventories as they were, with nothing to give back. When we agree,
// our side leaves our inventory and is held (the seat's escrow, core
// trade.hpp) until the host's word: the commit (TandemTrade event 8) gives
// it and gives us what we took, once; anything else gives it back (event
// 9). Held, nothing of it can be sold, dropped or used before the commit.
//
// Which items: the game's own "can be sold" rule, minus what is every
// player's already (quest items, keycards, iconics: Loot.reds Important),
// what is equipped, and what the game uses up the moment it is given.
//
// The steps and their guarantees are core/trade.hpp's (tested there); the
// plugin holds our seat (TandemTrade natives). On unless tandem.ini says
// `trade = off`.

// One stack of ours on the table.
public class TandemTradeStack {
  public let id: ItemID;
  public let quantity: Int32;
}

public class TandemTradeTable {
  private let m_game: GameInstance;
  private let m_system: wref<TandemSystem>;
  private let m_you: Uint32;
  private let m_now: Float;
  // The interaction prompt: the player it offers to trade with (0: none).
  private let m_target: Uint32;
  private let m_savedVisualizers: VisualizersInfo;
  private let m_listening: Bool;
  // A request we are asked to answer: by whom, and the phone key's state.
  private let m_askedBy: Uint32;
  private let m_held: Bool;
  // The table: with whom, our side, their side as the screen shows it.
  private let m_with: Uint32;
  // Opened beside them: walking apart ends it. Opened apart (asked from the
  // phone: PhoneContacts.reds), distance does not count.
  private let m_near: Bool;
  private let m_stacks: array<ref<TandemTradeStack>>;
  private let m_money: Int32;
  private let m_asks: Int32;
  private let m_mineShown: array<ref<gameItemData>>;
  private let m_theirs: array<ref<gameItemData>>;
  // Items of their side our game lacks (a mod): the trade is never agreed.
  private let m_unknownTheirs: Int32;
  // Those of a quest, or that cannot leave a V: their game should not have
  // put them there (TandemTradeTable.WhyNot, judged by their game alone).
  private let m_questTheirs: Int32;
  // The screen, once it is up; whether it is to be drawn again; when we
  // asked the game for it.
  private let m_screen: wref<FullscreenVendorGameController>;
  private let m_dirty: Bool;
  // The body the last table's screen was asked on, and such a screen that came
  // up once its trade was over (Late).
  private let m_tableOn: EntityID;
  private let m_late: wref<FullscreenVendorGameController>;
  private let m_opening: Bool;
  private let m_openAt: Float;
  // Items we took whose stats are stamped again once the game's own
  // handling of a new item has run (PlayerPuppet.OnItemAddedToInventory).
  private let m_fixIds: array<ItemID>;
  private let m_fixStats: array<Int32>;
  private let m_fixValues: array<Float>;
  private let m_fixAt: Float;
  private let m_trades: Int32;
  // Hosting: a trade no save of our game holds yet; when its autosave was
  // last asked for (AskSave; negative: not yet).
  private let m_saveOwed: Bool;
  // A save of the game was written since (OnSaved). One that began before
  // the trade may end just after it and holds nothing of it: none counts, and
  // none is asked for, until then.
  // What we hold is for a trade that was cut off (HoldAgain).
  private let m_again: Bool;
  private let m_savedSince: Bool;
  private let m_saveFrom: Float;
  private let m_saveAskedAt: Float;
  // Nothing came of the last; from when the first unsaved trade asks.
  private let m_saveFailed: Bool;
  private let m_saveAskFrom: Float;
  // One was asked for and the game has not said it is written: 1 as its
  // shops ask, 2 as its quests do (AwaitSave), and since when.
  private let m_saveStep: Int32;
  private let m_saveStepAt: Float;
  // The game's word on a save since: it failed (OnSaved).
  private let m_saveNo: Bool;
  // Why none was asked for yet is in the log, once a trade.
  private let m_saveWhySaid: Bool;
  private let m_saveLookAt: Float;
  // Our agreement waits for our V's record to be written (as last shown).
  private let m_agreeing: Bool;
  // Our save lock while our side is held (SaveLock).
  private let m_saveLocked: Bool;

  public static func Of(game: GameInstance) -> ref<TandemTradeTable> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Trade() : null;
  }

  public static func HubId() -> Int32 {
    return -7702;
  }

  // How close two players stand to start a trade, and how far apart ends it.
  public static func StartRange() -> Float {
    return 2.0;
  }

  public static func EndRange() -> Float {
    return 5.0;
  }

  public func Start(game: GameInstance, system: ref<TandemSystem>) -> Void {
    this.m_game = game;
    this.m_system = system;
    this.m_saveAskedAt = -1.0;
    GameInstance.GetSystemRequestsHandler().RegisterToCallback(n"OnSavingComplete", this, n"OnSaved");
    // A world's first table. A save loaded inside the session left our
    // seat as the old world had it (the old scripts never heard their end):
    // a trade still open closes, and what we held for it stays with the V
    // that held it, never given into this world's V (trade.md).
    if TandemTrade.TradeWorldGone() {
      TandemNative.Log("trade: a world loaded inside the session: the old world's trade is closed, what we held for it stays with the V that held it");
    }
  }

  // ---- every frame in a session (TandemSystem.OnTick) ----

  public func Tick(now: Float, you: Uint32) -> Void {
    this.m_now = now;
    this.m_you = you;
    let player = GetPlayer(this.m_game);
    // The host's words wait for a V to apply them to: a commit or a give
    // back taken with none was gone (Apply and GiveBack had nowhere to put
    // what came, pass 6).
    if IsDefined(player) {
      this.SettleLeft();
      for event in TandemTrade.TradeTakeEvents() {
        this.On(event);
      }
    }
    this.SaveLock(this.HeldOut());
    this.CloseLate();
    // (One we asked for since the last trade began after it, whenever it ends.)
    if now < this.m_saveFrom && this.m_saveStep == 0 {
      this.m_savedSince = false;
    }
    if this.m_saveOwed && this.m_savedSince {
      this.m_saveOwed = false;
      this.m_saveStep = 0;
      this.m_saveFailed = false;
      TandemNative.Log("trade: a save of the game holds the trade");
    }
    if this.m_saveOwed && now >= this.m_saveAskFrom && now >= this.m_saveLookAt && ArraySize(this.m_fixIds) == 0 {
      this.m_saveLookAt = now + 2.0;
      this.AskSave(now);
    }
    let agreeing = TandemTrade.TradeAgreeing();
    if NotEquals(agreeing, this.m_agreeing) {
      this.m_agreeing = agreeing;
      this.m_dirty = true;
    }
    this.Restamp();
    if you == 0u || !IsDefined(player) {
      // Out of the session: whatever was open went with it.
      this.HidePrompt();
      this.HideAsk();
      if this.m_with != 0u {
        this.CloseTable();
      }
      return;
    }
    if !this.m_listening {
      player.RegisterInputListener(this, n"Choice1");
      player.RegisterInputListener(this, n"PhoneInteract");
      this.m_listening = true;
    }
    let state = TandemTrade.TradeState();
    if state == 3 {
      this.HidePrompt();
      this.Watch(player);
      if this.m_dirty && IsDefined(this.m_screen) {
        this.m_dirty = false;
        this.m_screen.TandemTradeRefresh();
      }
      if this.m_opening && now - this.m_openAt > 5.0 {
        this.m_opening = false;
        TandemNative.Log("trade: the table's screen did not open (the trade goes on: tools/game.sh cmd trade ...)");
      }
    } else if state == 0 {
      this.Prompt(player);
    } else {
      this.HidePrompt();
    }
  }

  // The session is over, or the world goes away (`worldStays` false: what
  // we held for the table went with our V, which its record keeps; nothing
  // is given back into the next world's V).
  // Our world staying (the co-op menu's Leave, another session), what we
  // held comes back now: this table, which would read it at the next tick,
  // ends here, and the V plays on (and saves) without it until another
  // session (pass 5, 2026-12-15).
  public func End(worldStays: Bool) -> Void {
    this.HidePrompt();
    this.HideAsk();
    if worldStays {
      this.Settle();
    }
    this.CloseTable();
    this.m_saveOwed = false;
    this.m_saveStep = 0;
    GameInstance.GetSystemRequestsHandler().UnregisterFromCallback(n"OnSavingComplete", this, n"OnSaved");
    if worldStays {
      if TandemTrade.TradeSessionOver() {
        this.GiveBack();
        TandemNative.Log("trade: the session ends: what we held for the table is ours again");
      }
    } else if TandemTrade.TradeWorldGone() {
      TandemNative.Log("trade: our world goes away: the trade is closed, what we held for it stays with the V that held it");
    }
    this.SaveLock(false);
    if this.m_listening {
      let player = GetPlayer(this.m_game);
      if IsDefined(player) {
        player.UnregisterInputListener(this, n"Choice1");
        player.UnregisterInputListener(this, n"PhoneInteract");
      }
      this.m_listening = false;
    }
  }

  // The host's words already here that move items (a commit, a give-back),
  // applied before the session ends; the rest (a request, a screen to
  // open) no longer matters.
  private func Settle() -> Void {
    let rounds = 0;
    let events = TandemTrade.TradeTakeEvents();
    while ArraySize(events) > 0 && rounds < 32 {
      for event in events {
        if event.kind == 8 {
          this.Apply(event.player);
        } else if event.kind == 9 {
          this.GiveBack();
        }
      }
      events = TandemTrade.TradeTakeEvents();
      rounds += 1;
    }
  }

  // Our side is out of our inventory (side 4: items or eddies held for the
  // table). The save lock follows it, read again each tick: whatever path
  // ends a hold, no lock outlives it.
  private func HeldOut() -> Bool {
    return TandemTrade.TradeItemCount(4) > 0 || TandemTrade.TradeMoney(4) > 0;
  }

  // ---- the prompt, the request ----

  // Our V may trade now: up, not fighting, not in a scene that holds it,
  // on foot (in a seat the prompt's key is the car's Exit).
  private func Free(player: ref<PlayerPuppet>) -> Bool {
    if !TandemTrade.TradeEnabled() || player.IsInCombat() || PlayerPuppet.GetSceneTier(player) > 2 {
      return false;
    }
    if GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(player.GetEntityID()) {
      return false;
    }
    let revive = this.m_system.Revive();
    return !IsDefined(revive) || (!revive.IsDown() && !revive.Prompting());
  }

  // Up and on its feet here. Not in a vehicle: the Trade on a rider took the
  // key of its bike's own prompt, the seat behind it (2026-12-31).
  private func OnFoot(puppet: ref<GameObject>, player: Uint32) -> Bool {
    return IsDefined(puppet) && !TandemElsewhere.IsElsewhere(this.m_game, player) && TandemNative.RemoteLife(player) == 0
      && !GameInstance.GetMountingFacility(this.m_game).IsMountedToAnything(puppet.GetEntityID());
  }

  // Every player here who is up gets the game's own prompt on its body
  // (Prompts.reds: the game's range and look-at). Of those whose body does
  // not take it, the nearest within reach that our V faces (70 degrees each
  // side: as the game's own prompts, none for someone behind us), 0 if none:
  // the prompt we draw. One who is down gets neither: its body carries
  // Revive (the game's, which Revive.Prompting does not count), and a
  // Trade drawn over it would hide it and take its key.
  private func Nearest(player: ref<PlayerPuppet>) -> Uint32 {
    let best = 0u;
    let bestAt = TandemTradeTable.StartRange();
    let at = player.GetWorldPosition();
    let ahead = player.GetWorldForward();
    let prompts = this.m_system.Prompts();
    let text = TandemText.Get("Trade-Prompt");
    for other in this.m_system.PuppetPlayers() {
      let puppet = this.m_system.PuppetOf(other);
      if !this.OnFoot(puppet, other) {
        // Not here, not up, or in a seat.
      } else if IsDefined(prompts) && prompts.OfferOn(TandemPromptKind.Trade(), other, puppet, true, this.NameOf(other), text) {
        // The game's own interaction shows it.
      } else {
        let there = puppet.GetWorldPosition();
        let far = Vector4.Distance(at, there);
        let flat = SqrtF((there.X - at.X) * (there.X - at.X) + (there.Y - at.Y) * (there.Y - at.Y));
        let facing = flat < 0.3 || ((there.X - at.X) * ahead.X + (there.Y - at.Y) * ahead.Y) / flat >= 0.34;
        if facing && far <= bestAt {
          best = other;
          bestAt = far;
        }
      }
    }
    return best;
  }

  // The game's interaction prompt on the player beside us: [F] Trade. A
  // downed player's revive prompt comes first (Revive.reds).
  private func Prompt(player: ref<PlayerPuppet>) -> Void {
    let free = this.Free(player);
    let target = free ? this.Nearest(player) : 0u;
    // The key on the game's own prompt (Prompts.reds).
    let prompts = this.m_system.Prompts();
    let pressed = IsDefined(prompts) ? prompts.TakePress(TandemPromptKind.Trade()) : 0u;
    if pressed != 0u && free {
      this.Ask(pressed);
      return;
    }
    if target == 0u {
      this.HidePrompt();
      return;
    }
    if target == this.m_target {
      return;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return;
    }
    if this.m_target == 0u {
      this.m_savedVisualizers = FromVariant<VisualizersInfo>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo));
    }
    let choice: InteractionChoiceData;
    choice.inputAction = n"Choice1";
    choice.isHoldAction = false;
    choice.localizedName = TandemText.Get("Trade-Prompt");
    let hub: InteractionChoiceHubData;
    hub.id = TandemTradeTable.HubId();
    hub.active = true;
    hub.title = this.NameOf(target);
    ArrayPush(hub.choices, choice);
    board.SetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub, ToVariant(hub), true);
    let visualizers: VisualizersInfo;
    visualizers.activeVisId = TandemTradeTable.HubId();
    ArrayPush(visualizers.visIds, TandemTradeTable.HubId());
    board.SetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo, ToVariant(visualizers), true);
    this.m_target = target;
    TandemNative.Log(s"trade: \(this.NameOf(target)) is beside us: trade prompt shown");
  }

  // Our prompt is up (Vendors.reds gives way to it).
  public func Prompting() -> Bool {
    return this.m_target != 0u;
  }

  private func HidePrompt() -> Void {
    if this.m_target == 0u {
      return;
    }
    this.m_target = 0u;
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return;
    }
    // Only ours: the game may have put its own up since.
    let shown = FromVariant<InteractionChoiceHubData>(board.GetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub));
    if shown.id == TandemTradeTable.HubId() {
      let none: InteractionChoiceHubData;
      none.id = TandemTradeTable.HubId();
      none.active = false;
      board.SetVariant(GetAllBlackboardDefs().UIInteractions.InteractionChoiceHub, ToVariant(none), true);
      board.SetVariant(GetAllBlackboardDefs().UIInteractions.VisualizersInfo, ToVariant(this.m_savedVisualizers), true);
    }
  }

  // The interaction key on the prompt asks; the phone key answers a
  // request (a press: released before the phone's own hold).
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Trade.TandemTradeTable.OnAction");
    let name = ListenerAction.GetName(action);
    if Equals(name, n"Choice1") {
      if ListenerAction.IsButtonJustPressed(action) && this.m_target != 0u && TandemTrade.TradeState() == 0 {
        this.Ask(this.m_target);
      }
      return false;
    }
    if !Equals(name, n"PhoneInteract") || this.m_askedBy == 0u {
      return false;
    }
    let kind = ListenerAction.GetType(action);
    if Equals(kind, gameinputActionType.BUTTON_HOLD_COMPLETE) {
      this.m_held = true; // the phone opens: not for us
    } else if Equals(kind, gameinputActionType.BUTTON_RELEASED) {
      if this.m_held {
        this.m_held = false;
      } else {
        this.Accept();
      }
    }
    return false;
  }

  public func Ask(player: Uint32) -> Bool {
    if !TandemTrade.TradeEnabled() {
      TandemNative.Log("trade: off (tandem.ini trade = off)");
      return false;
    }
    if !TandemTrade.TradeAsk(player) {
      TandemNative.Log(s"trade: cannot ask \(this.NameOf(player)) now");
      return false;
    }
    this.HidePrompt();
    this.Notice("Trade-Asked", 5.0, this.NameOf(player));
    TandemNative.Log(s"trade: asked \(this.NameOf(player)) (player \(player)) to trade");
    return true;
  }

  // From the phone (PhoneContacts.reds): the same request at any distance.
  // The host arbitrates and each inventory stays its player's own, so
  // nothing of the trade depends on where the two stand; the table needs
  // their puppet in our world (it is the storage screen's object), and our
  // V free to trade, as for the prompt.
  public func AskFromPhone(player: Uint32) -> Bool {
    let local = GetPlayer(this.m_game);
    if !TandemTrade.TradeEnabled() {
      TandemNative.Log("trade: off (tandem.ini trade = off)");
      return false;
    }
    if !IsDefined(local) || !this.Free(local) || TandemTrade.TradeState() != 0 {
      this.Notice("Trade-NotNow", 4.0);
      TandemNative.Log(s"trade: cannot ask \(this.NameOf(player)) from the phone now");
      return false;
    }
    if !IsDefined(this.m_system.PuppetOf(player)) || TandemElsewhere.IsElsewhere(this.m_game, player) {
      this.Notice("Phone-Unreachable", 4.0, this.NameOf(player));
      TandemNative.Log(s"trade: \(this.NameOf(player)) is not in our world: not asked");
      return false;
    }
    TandemNative.Log(s"trade: asking \(this.NameOf(player)) from the phone");
    return this.Ask(player);
  }

  public func Accept() -> Bool {
    let by = this.m_askedBy;
    if by == 0u || !TandemTrade.TradeAnswer(true) {
      TandemNative.Log("trade: no request to accept");
      return false;
    }
    this.HideAsk();
    TandemNative.Log(s"trade: accepted \(this.NameOf(by))'s request");
    this.OpenTable(by);
    return true;
  }

  public func Decline() -> Bool {
    let by = this.m_askedBy;
    if by == 0u || !TandemTrade.TradeAnswer(false) {
      return false;
    }
    this.HideAsk();
    TandemNative.Log(s"trade: declined \(this.NameOf(by))'s request");
    return true;
  }

  private func HideAsk() -> Void {
    if this.m_askedBy != 0u {
      this.Hint(false, "");
      TandemNoticeLine.End("trade");
    }
    this.m_askedBy = 0u;
    this.m_held = false;
  }

  // ---- what the host says ----

  private func On(event: TandemTradeEvent) -> Void {
    let name = this.NameOf(event.player);
    switch event.kind {
      case 1:
        // Asked. A game that does not trade says so.
        if !TandemTrade.TradeEnabled() {
          TandemTrade.TradeClose(12);
          TandemNative.Log(s"trade: \(name) asked: refused, trade is off here");
          break;
        }
        this.m_askedBy = event.player;
        this.m_held = false;
        this.Notice("Trade-Asks", 15.0, name);
        this.Hint(true, TandemText.F("Trade-HintWith", name));
        TandemNative.Log(s"trade: \(name) (player \(event.player)) asks us to trade");
        TandemHolocall.TheirPick(this.m_game, event.player, "a trade");
        break;
      case 2:
        TandemNative.Log(s"trade: \(name) accepted");
        this.OpenTable(event.player);
        break;
      case 3:
        this.ShowTheirs();
        this.m_dirty = true;
        TandemNative.Log(s"trade: \(name)'s side: \(TandemTrade.TradeItemCount(1)) stacks, \(TandemTrade.TradeMoney(1)) eddies, asks \(TandemTrade.TradeAsks(1))");
        break;
      case 4:
        this.m_dirty = true;
        TandemNative.Log(s"trade: \(name) agrees to the table");
        break;
      case 5:
        this.m_dirty = true;
        TandemNative.Log(s"trade: \(name) no longer agrees");
        break;
      case 6:
        this.m_dirty = true;
        if event.reason == 9 {
          this.Notice("Trade-PriceMissing", 4.0);
        } else if event.reason == 7 {
          // Their link went silent as we agreed: not committed, both agree
          // again once it is back (trade.md, "A party gone").
          this.Notice("Phone-Unreachable", 4.0, name);
        }
        TandemNative.Log(s"trade: our agreement did not count (reason \(event.reason))");
        break;
      case 7:
        TandemNative.Log(s"trade: closed with \(name) (reason \(event.reason)): nothing changed hands");
        this.HideAsk();
        this.CloseTable();
        this.Notice(TandemTradeTable.WhyClosed(event.reason), 4.0, name);
        break;
      case 8:
        let late = this.m_again || TandemTrade.TradeSettled();
        this.m_again = false;
        this.Apply(event.player);
        if late {
          // (Not the table we may be at now.) What left our V just now is said.
          this.Notice("Trade-DoneLate", 8.0, name);
          break;
        }
        this.CloseTable();
        this.Notice("Trade-Done", 4.0, name);
        break;
      case 9:
        this.GiveBack();
        break;
      case 10:
        this.m_dirty = true;
        this.Notice("Trade-NotKept", 5.0);
        TandemNative.Log("trade: our V's record could not be written: our agreement is taken back, nobody heard it");
        break;
      case 11:
        this.HoldAgain(name);
        break;
      case 12:
        this.Notice("Trade-TheyShort", 8.0, name);
        TandemNative.Log(s"trade: \(name) no longer has its side of a trade that was cut off: nothing more changes hands");
        break;
      default:
        break;
    }
  }

  // The key of why a trade closed (its {1}: the other player's name).
  public static func WhyClosed(reason: Int32) -> String {
    return TandemTradeRules.WhyClosed(reason);
  }


  // ---- the table ----

  private func OpenTable(with: Uint32) -> Void {
    this.m_with = with;
    ArrayClear(this.m_stacks);
    ArrayClear(this.m_mineShown);
    ArrayClear(this.m_theirs);
    this.m_money = 0;
    this.m_asks = 0;
    this.m_dirty = false;
    let puppet = this.m_system.PuppetOf(with);
    if !IsDefined(puppet) {
      TandemNative.Log(s"trade: no body of \(this.NameOf(with)) here: closed");
      this.Close(4);
      return;
    }
    // The game's storage screen, on their puppet (Stash.OnOpenStash's way:
    // final.reds:132193). What it lists and moves is ours to say (the wraps
    // at the end of this file).
    let storage = new StorageUserData();
    storage.storageObject = puppet;
    this.m_tableOn = puppet.GetEntityID();
    this.m_opening = true;
    this.m_openAt = this.m_now;
    let local = GetPlayer(this.m_game);
    this.m_near = IsDefined(local) && Vector4.Distance(local.GetWorldPosition(), puppet.GetWorldPosition()) <= TandemTradeTable.EndRange();
    GameInstance
      .GetBlackboardSystem(this.m_game)
      .Get(GetAllBlackboardDefs().StorageBlackboard)
      .SetVariant(GetAllBlackboardDefs().StorageBlackboard.StorageData, ToVariant(storage), true);
    TandemNative.Log(s"trade: table open with \(this.NameOf(with)) (player \(with)), \(this.m_near ? "beside us" : "apart: walking does not end it")");
  }

  // The table is gone: the screen with it. Nothing was moved, so there is
  // nothing to give back.
  private func CloseTable() -> Void {
    let screen = this.m_screen;
    this.m_screen = null;
    this.m_opening = false;
    this.m_with = 0u;
    ArrayClear(this.m_stacks);
    ArrayClear(this.m_mineShown);
    ArrayClear(this.m_theirs);
    this.m_money = 0;
    this.m_asks = 0;
    if IsDefined(screen) {
      screen.TandemTradeClose();
    }
  }

  // We end the trade (reason: proto::TradeReason).
  public func Close(reason: Int32) -> Void {
    let with = this.m_with;
    if TandemTrade.TradeClose(reason) {
      TandemNative.Log(s"trade: we closed the trade (reason \(reason))");
      if with != 0u {
        this.Notice(TandemTradeTable.WhyClosed(reason), 4.0, this.NameOf(with));
      }
    }
    this.HideAsk();
    this.CloseTable();
  }

  // At the table: over when the two walk apart (a table opened beside
  // them), one fights, or ours is down (the host closes it for a player
  // that is down or gone).
  private func Watch(player: ref<PlayerPuppet>) -> Void {
    let puppet = this.m_system.PuppetOf(this.m_with);
    if this.m_with == 0u {
      // Opened without us knowing with whom (a script reload): closed.
      this.Close(2);
    } else if !IsDefined(puppet) || (this.m_near && Vector4.Distance(player.GetWorldPosition(), puppet.GetWorldPosition()) > TandemTradeTable.EndRange()) {
      this.Close(4);
    } else if player.IsInCombat() {
      this.Close(5);
    } else if IsDefined(this.m_system.Revive()) && this.m_system.Revive().IsDown() {
      this.Close(6);
    }
  }

  // The screen's own questions (the wraps below).

  // `object` is the table of the trade that is open now.
  public func IsTable(object: wref<GameObject>) -> Bool {
    if this.m_with == 0u || !IsDefined(object) || TandemTrade.TradeState() != 3 {
      return false;
    }
    let puppet = this.m_system.PuppetOf(this.m_with);
    return IsDefined(puppet) && puppet.GetEntityID() == object.GetEntityID();
  }

  // `object` is a partner's body and no table (any more): the trade ended
  // while its screen was up, or before the game drew it (a fight as they
  // accept). A storage on that body would take our items for good, or hand out
  // what the body wears.
  public func WasTable(object: wref<GameObject>) -> Bool {
    if !IsDefined(object) || this.IsTable(object) {
      return false;
    }
    let id = object.GetEntityID();
    return (EntityID.IsDefined(this.m_tableOn) && id == this.m_tableOn) || (IsDefined(this.m_system) && this.m_system.PlayerOfPuppet(id) != 0u);
  }

  // That screen came up all the same: closed on the next tick (its own set-up
  // runs on after OnSetUserData).
  public func Late(screen: ref<FullscreenVendorGameController>) -> Void {
    this.m_late = screen;
    TandemNative.Log("trade: the table's screen came up after the trade was over: closed");
  }

  public func CloseLate() -> Void {
    let screen = this.m_late;
    this.m_late = null;
    if IsDefined(screen) {
      screen.TandemTradeClose();
    }
  }

  // The screen we asked for is on its way up (it must not stop time).
  public func IsOpening() -> Bool {
    return this.m_opening && TandemTrade.TradeState() == 3;
  }

  public func Bind(screen: ref<FullscreenVendorGameController>) -> Void {
    this.m_screen = screen;
    this.m_opening = false;
    this.m_dirty = true;
    TandemNative.Log("trade: the table's screen is up");
  }

  // The screen closed: by the player (the trade is cancelled), or by us.
  public func Unbind(screen: ref<FullscreenVendorGameController>) -> Void {
    if !IsDefined(this.m_screen) {
      return;
    }
    this.m_screen = null;
    if TandemTrade.TradeState() == 3 {
      this.Close(2);
    }
  }

  // What the table's side of the screen lists: our stacks, then theirs.
  public func Shown() -> array<ref<gameItemData>> {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let out: array<ref<gameItemData>>;
    ArrayClear(this.m_mineShown);
    for stack in this.m_stacks {
      let data: ref<gameItemData> = ts.GetItemData(player, stack.id);
      // (Held out of our inventory since we agreed: a copy too.)
      if !IsDefined(data) || data.GetQuantity() != stack.quantity {
        // Part of a stack: a copy with what is on the table.
        let params: ItemModParams;
        params.itemID = stack.id;
        params.quantity = stack.quantity;
        data = Inventory.CreateItemData(params, player);
      }
      if IsDefined(data) {
        ArrayPush(this.m_mineShown, data);
        ArrayPush(out, data);
      }
    }
    for theirs in this.m_theirs {
      ArrayPush(out, theirs);
    }
    return out;
  }

  // A click on the screen: from our inventory onto the table, or from the
  // table back (ours only: theirs is theirs until both agree).
  public func Move(source: wref<GameObject>, data: wref<gameItemData>, amount: Int32) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(data) || !IsDefined(player) || amount <= 0 {
      return;
    }
    if IsDefined(source) && source.GetEntityID() == player.GetEntityID() {
      this.Put(data.GetID(), amount);
      return;
    }
    for theirs in this.m_theirs {
      if theirs == data {
        this.Notice("Trade-Theirs", 3.0, this.NameOf(this.m_with));
        return;
      }
    }
    this.TakeBack(data.GetID(), amount);
  }

  // How much of an item of ours is on the table (0: none).
  public func OnTable(id: ItemID) -> Int32 {
    let stack = this.FindStack(id);
    return IsDefined(stack) ? stack.quantity : 0;
  }

  private func FindStack(id: ItemID) -> ref<TandemTradeStack> {
    for stack in this.m_stacks {
      if stack.id == id {
        return stack;
      }
    }
    return null;
  }

  // An item of ours onto the table. False: it is not one to trade, or
  // there is no more of it.
  public func Put(id: ItemID, amount: Int32) -> Bool {
    if this.Frozen() {
      return false;
    }
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let data = ts.GetItemData(player, id);
    let why = TandemTradeTable.WhyNot(player, data);
    if StrLen(why) > 0 {
      this.Notice("Trade-NotForTrade", 3.0, TandemText.Get(why));
      TandemNative.Log(s"trade: \(TandemNames.Of(ItemID.GetTDBID(id))) not put on the table: \(TandemText.English(why))");
      return false;
    }
    let stack = this.FindStack(id);
    let on = IsDefined(stack) ? stack.quantity : 0;
    let put = Min(amount, ts.GetItemQuantity(player, id) - on);
    if put <= 0 {
      this.Notice("Trade-OnTable", 3.0);
      return false;
    }
    if !IsDefined(stack) {
      if ArraySize(this.m_stacks) >= 12 {
        this.Notice("Trade-TableFull", 3.0);
        return false;
      }
      stack = new TandemTradeStack();
      stack.id = id;
      ArrayPush(this.m_stacks, stack);
    }
    stack.quantity = on + put;
    TandemNative.Log(s"trade: \(TandemNames.Of(ItemID.GetTDBID(id))) x\(stack.quantity) on the table");
    this.SendOffer();
    return true;
  }

  public func TakeBack(id: ItemID, amount: Int32) -> Bool {
    if this.Frozen() {
      return false;
    }
    let stack = this.FindStack(id);
    if !IsDefined(stack) {
      return false;
    }
    stack.quantity -= amount;
    if stack.quantity <= 0 {
      ArrayRemove(this.m_stacks, stack);
    }
    TandemNative.Log(s"trade: \(TandemNames.Of(ItemID.GetTDBID(id))) x\(amount) taken back");
    this.SendOffer();
    return true;
  }

  // The eddies we give, and the eddies we ask for in return (a sale).
  public func SetMoney(money: Int32) -> Void {
    if this.Frozen() {
      return;
    }
    let player = GetPlayer(this.m_game);
    let have = GameInstance.GetTransactionSystem(this.m_game).GetItemQuantity(player, MarketSystem.Money());
    // (The protocol carries at most 99,999,999: proto::kMaxTradeMoney.)
    this.m_money = Max(Min(Min(money, have), 99999999), 0);
    if money > have {
      this.Notice("Trade-YouHave", 3.0, s"\(have)");
    }
    this.SendOffer();
  }

  public func SetAsks(asks: Int32) -> Void {
    if this.Frozen() {
      return;
    }
    this.m_asks = Max(Min(asks, 99999999), 0);
    this.SendOffer();
  }

  // Their side holds what cannot come here: we never agree, and nothing
  // changes hands. An item our game lacks (a mod); one of a quest, which our
  // own quests ask for and our V loses again as it leaves the session.
  private func TheirsCannotCome() -> Bool {
    if this.m_unknownTheirs > 0 {
      this.Notice("Trade-Unknown", 5.0, TandemCoop.NameOf(TandemTrade.TradeWith()));
      TandemNative.Log(s"trade: their side has \(this.m_unknownTheirs) item(s) our game lacks: not agreed");
      TandemDegraded.Fallback("record substituted", s"a trade's other side has \(this.m_unknownTheirs) item(s) our game lacks: not agreed");
      return true;
    }
    if this.m_questTheirs > 0 {
      this.Notice("Trade-NotForTrade", 5.0, TandemText.Get("Trade-Not-Quest"));
      TandemNative.Log(s"trade: their side has \(this.m_questTheirs) item(s) of a quest: not agreed");
      return true;
    }
    return false;
  }

  public func ToggleAgree() -> Void {
    if !TandemTrade.TradeWeConfirmed() && this.TheirsCannotCome() {
      return;
    }
    if TandemTrade.TradeWeConfirmed() {
      TandemTrade.TradeWithdraw();
      TandemNative.Log("trade: we no longer agree (what we hold for the table comes back at the host's word)");
    } else if TandemTrade.TradeHolding() {
      this.Notice("Trade-Agreed", 3.0);
    } else if this.StillHeld() && TandemTrade.TradeConfirm() {
      this.Hold();
      if TandemTrade.TradeAgreeing() {
        this.KeepAgreement();
      }
      TandemNative.Log(s"trade: we agree to the table: our side is held out of our inventory until the host's word\(TandemTrade.TradeAgreeing() ? " (said once our V's record is written)" : "")");
    }
    this.m_dirty = true;
  }

  // A guest in the host's world: our agreement goes into our V's record
  // first (core trade::Keeper), so that a crash after the host's commit
  // finds it at our return. Not waited for here: said once it is on disk.
  private func KeepAgreement() -> Void {
    let record = this.Record();
    if !IsDefined(record) || !record.PostNow() {
      TandemTrade.TradeNotWritten();
    }
  }

  private func Record() -> ref<TandemVRecord> {
    return TandemTradeTable.RecordOf(this.m_game);
  }

  public static func RecordOf(game: GameInstance) -> ref<TandemVRecord> {
    let story = TandemStorySystem.Get(game);
    let world = IsDefined(story) ? story.HostWorld() : null;
    return IsDefined(world) ? world.Record() : null;
  }

  // A commit we hold nothing for: a trade our game left (a crash, a lost
  // link) before it was applied and answered. Once our V is the one its
  // record says, it is judged by that record (core trade::Keeper), and
  // applied if it is ours (its event 8 comes next).
  private func SettleLeft() -> Void {
    if !TandemTrade.TradeSettling() {
      return;
    }
    let ready = TandemWorldOverlay.Overlay() || !TandemWorldOverlay.Enabled() || TandemNative.IsHost();
    let step = TandemTrade.TradeSettle(ready, ready && this.Covers(7), ready && this.Unchanged(7));
    if step == 4 {
      this.Notice("Trade-LeftShort", 6.0);
    }
    // (5 is said again each second until that write.)
    if step != 0 && step != 5 {
      let said = ["", "ours, applied now", "applied before: only answered", "not our V's: nothing moves", "ours, but we no longer have our side of it: nothing moves", "applied: answered once our V's record is written", "it was cut off and goes on: our side is held for it again"];
      TandemNative.Log(s"trade: a trade left before its end: \(said[step])");
    }
  }

  // All that a side lists is in our inventory now.
  private func Covers(side: Int32) -> Bool {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let count = TandemTrade.TradeItemCount(side);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(side, i);
      if ts.GetItemQuantity(player, this.Ours(side, i, false)) < item.quantity {
        return false;
      }
      i += 1;
    }
    return ts.GetItemQuantity(player, MarketSystem.Money()) >= TandemTrade.TradeMoney(side);
  }

  // Nothing of a side was worked on since the trade: our own went back to us
  // as it was cut off, and one we upgraded or fitted since is not taken for
  // what we agreed to give.
  // script logic: engine reads, one item's stats and parts against its line.
  private func Unchanged(side: Int32) -> Bool {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let count = TandemTrade.TradeItemCount(side);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(side, i);
      let data: wref<gameItemData> = null;
      if item.seed != 0u {
        data = ts.GetItemData(player, this.Ours(side, i, false));
      }
      if IsDefined(data) {
        for stat in [gamedataStatType.WasItemUpgraded, gamedataStatType.Quality, gamedataStatType.IsItemPlus] {
          let has = data.HasStatData(stat) ? data.GetStatValueByType(stat) : 0.0;
          if AbsF(has - this.Said(side, i, item, stat)) > 0.01 {
            TandemNative.Log(s"trade: \(TandemNames.Of(item.record)) was changed since that trade (stat \(EnumInt(stat)): \(has))");
            return false;
          }
        }
        let parts = TandemTradeTable.PartsOf(data);
        if ArraySize(parts) != item.parts {
          TandemNative.Log(s"trade: \(TandemNames.Of(item.record)) was changed since that trade (\(ArraySize(parts)) parts, it had \(item.parts))");
          return false;
        }
      }
      i += 1;
    }
    return true;
  }

  // A trade cut off goes on: its other party is back, and our side, given back
  // to us meanwhile, leaves our V again (side 4) until the host's word.
  private func HoldAgain(name: String) -> Void {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let count = TandemTrade.TradeItemCount(4);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(4, i);
      ts.RemoveItem(player, this.Ours(4, i, true), item.quantity);
      i += 1;
    }
    let money = TandemTrade.TradeMoney(4);
    if money > 0 {
      ts.RemoveItem(player, MarketSystem.Money(), money);
    }
    this.m_again = true;
    this.SaveLock(this.HeldOut());
    TandemNative.Log(s"trade: the trade with \(name) that was cut off goes on: \(count) stacks and \(money) eddies of ours held for it again");
    this.Durable();
  }

  // Hosting: a trade waits for a guest that left, our side is ours again: our
  // save is to know it.
  public func KeptForReturn() -> Void {
    this.OweSave();
  }

  // Our side is held for the table, or our withdrawal waits for the host's
  // word: it cannot change now.
  private func Frozen() -> Bool {
    if TandemTrade.TradeHolding() {
      this.Notice("Trade-Agreed", 3.0);
      return true;
    }
    return false;
  }

  // Everything on our side is still ours to give, as it was put up (not
  // sold, dropped, used or equipped since). What is not comes off the table
  // and our side is sent again: nobody agrees to a table we cannot give.
  // script logic: engine reads per stack (quantity, the tradable rule); the
  // rule is core's (trade::WhyNot).
  private func StillHeld() -> Bool {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    let short = 0;
    let i = ArraySize(this.m_stacks) - 1;
    while i >= 0 {
      let stack = this.m_stacks[i];
      let have = ts.GetItemQuantity(player, stack.id);
      let why = TandemTradeTable.WhyNot(player, ts.GetItemData(player, stack.id));
      if have < stack.quantity || StrLen(why) > 0 {
        TandemNative.Log(s"trade: \(TandemNames.Of(ItemID.GetTDBID(stack.id))): we have \(have) of the \(stack.quantity) on the table\(StrLen(why) > 0 ? s" (\(TandemText.English(why)))" : ""): off the table");
        ArrayErase(this.m_stacks, i);
        short += 1;
      }
      i -= 1;
    }
    let money = ts.GetItemQuantity(player, MarketSystem.Money());
    if this.m_money > money {
      this.m_money = money;
      short += 1;
    }
    if short > 0 {
      this.Notice("Trade-NoLonger", 4.0);
      this.SendOffer();
      return false;
    }
    return true;
  }

  // We agreed: our side leaves our inventory now, all of it (StillHeld read
  // it in this same frame), held by the seat (side 4) until the host's word.
  // Exactly what the seat holds leaves, never our own list's figures: a give
  // back or a commit counts side 4 (the seat clamps eddies to the protocol's
  // most; removed beyond it, the rest was gone for good, pass 6).
  private func Hold() -> Void {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    for stack in this.m_stacks {
      let held = this.HeldOf(stack.id);
      if held > 0 {
        ts.RemoveItem(player, stack.id, held);
      }
    }
    let money = TandemTrade.TradeMoney(4);
    if money > 0 {
      ts.RemoveItem(player, MarketSystem.Money(), money);
    }
    this.SaveLock(this.HeldOut());
  }

  // How many of that item the seat holds for the table (side 4, by record
  // and seed as SendOffer wrote it).
  private func HeldOf(id: ItemID) -> Int32 {
    let seed = Equals(ItemID.GetStructure(id), gamedataItemStructure.Unique) ? ItemID.GetRngSeed(id) : 0u;
    let record = ItemID.GetTDBID(id);
    let count = TandemTrade.TradeItemCount(4);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(4, i);
      if item.record == record && item.seed == seed {
        return item.quantity;
      }
      i += 1;
    }
    return 0;
  }

  // No save of our game while our side is held out of it: a save then would
  // keep the items neither here nor given.
  private func SaveLock(on: Bool) -> Void {
    if Equals(on, this.m_saveLocked) {
      return;
    }
    this.m_saveLocked = on;
    if on {
      SaveLocksManager.RequestSaveLockAdd(this.m_game, n"tandem-trade");
    } else {
      SaveLocksManager.RequestSaveLockRemove(this.m_game, n"tandem-trade");
    }
  }

  // The host's word on our agreement, other than a commit: what we held
  // comes back into our inventory, each item whole (side 5).
  private func GiveBack() -> Void {
    this.m_again = false;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      TandemNative.Log("trade: what we held for the table has no V to come back to");
      this.SaveLock(this.HeldOut());
      return;
    }
    let stacks = this.Receive(5);
    let money = TandemTrade.TradeMoney(5);
    if money > 0 {
      GameInstance.GetTransactionSystem(this.m_game).GiveItem(player, MarketSystem.Money(), money);
    }
    this.SaveLock(this.HeldOut());
    this.m_dirty = true;
    TandemNative.Log(s"trade: what we held for the table is ours again: \(stacks) stacks and \(money) eddies");
    this.Durable();
  }

  // A trade was applied, of eddies alone too: hosting, a save of the game is
  // to hold it (a guest's V has its record: Durable).
  // Asked for 3 s after the first trade no save holds, whatever trades follow
  // it. One under way as another trade is made holds nothing of that one: its
  // word is not waited for, the next save (a minute after it at most) is.
  private func OweSave() -> Void {
    if !this.m_saveOwed {
      this.m_saveAskFrom = this.m_now + 3.0;
    }
    this.m_saveStep = 0;
    this.m_saveOwed = TandemNative.IsHost() && TandemWorldOverlay.SavesOn();
    this.m_saveWhySaid = false;
    this.m_savedSince = false;
    this.m_saveFrom = this.m_now + 10.0;
    if TandemNative.IsHost() && !this.m_saveOwed {
      TandemNative.Log("trade: no autosave asked for: a test game never saves (saves = off)");
    }
  }

  // Hosting: the game's own autosave, in its own slots, so
  // that a crash of our game does not bring a trade back (core
  // trade::AsksForSave). Any save of the game written since the trade will do.
  // As its shops ask for theirs as they close (RequestForcedCheckpoint): that
  // one was written, twice the plain one was not in 20 s (2026-12-24). A
  // "true" says that the request is queued, not that a save comes of it
  // (research progression.md): the game's own word is waited for (AwaitSave).
  private func AskSave(now: Float) -> Void {
    let locks: array<gameSaveLock>;
    let locked = GameInstance.IsSavingLocked(this.m_game, locks);
    if this.m_saveStep > 0 {
      this.AwaitSave(now, locked);
      return;
    }
    let since = this.m_saveAskedAt < 0.0 ? -1.0 : now - this.m_saveAskedAt;
    let ask = TandemTradeRules.AsksForSave(this.m_saveOwed, locked, since, this.m_saveFailed);
    if ask == 1 && (this.Requested(1, now) || this.Requested(2, now)) {
      this.m_saveAskedAt = now;
      TandemNative.Log(s"trade: the game's own autosave asked for\(this.m_saveStep == 2 ? " (the plain one: the forced one was refused)" : ""), so that a crash does not undo the trade");
      return;
    }
    if ask != 0 && !this.m_saveWhySaid {
      this.m_saveWhySaid = true;
      let why = ["", "the game took no request for one", s"saving is locked (\(this.m_system.SaveLockNames()))", s"the last was asked for \(RoundF(since)) s ago\(this.m_saveFailed ? " and came to nothing, again five minutes on" : ", one a minute at most")"];
      TandemNative.Log(s"trade: no autosave yet: \(why[ask]); asked for once it may be");
    }
  }

  // 1 the forced checkpoint, 2 the plain one. False: refused.
  private func Requested(step: Int32, now: Float) -> Bool {
    let saves = GameInstance.GetAutoSaveSystem(this.m_game);
    let taken = step == 1 ? saves.RequestForcedCheckpoint() : saves.RequestCheckpoint();
    if taken {
      this.SaveStep(step, now);
    }
    return taken;
  }

  private func SaveStep(step: Int32, now: Float) -> Void {
    this.m_saveStep = step;
    this.m_saveStepAt = now;
    this.m_saveNo = false;
  }

  // How long the game has to say that the save we asked for is written.
  public static func SaveWait() -> Float {
    return 20.0;
  }

  // No word of a save written, or that it failed: asked for as the game's
  // quests do (RequestCheckpoint, an autosave too: never
  // one of the player's own saves nor the quick save). Nothing of that
  // either: the player is told, and it is asked for again five minutes on.
  private func AwaitSave(now: Float, locked: Bool) -> Void {
    if locked {
      // (a fight, a scene since: the wait begins anew once it is over)
      this.m_saveStepAt = now;
      return;
    }
    if !this.m_saveNo && now - this.m_saveStepAt < TandemTradeTable.SaveWait() {
      return;
    }
    let word = this.m_saveNo ? "the game says it failed" : s"no word of it in \(RoundF(now - this.m_saveStepAt)) s";
    if this.m_saveStep == 1 && this.Requested(2, now) {
      TandemNative.Log(s"trade: no autosave written (\(word)): asked for the plain way");
      return;
    }
    this.SaveStep(0, now);
    this.m_saveAskedAt = now;
    this.m_saveWhySaid = false;
    this.m_saveFailed = true;
    TandemDegraded.Fallback("v record failed", s"the host's V keeps a trade in no save yet: the game wrote no autosave (\(word)); asked for again in five minutes");
    TandemCoop.Notice(this.m_game, "HostWorld-SaveNow");
  }

  // job thread safe: one Bool set, which the tick alone reads and clears.
  protected cb func OnSaved(success: Bool, locks: array<gameSaveLock>) -> Bool {
    if success {
      this.m_savedSince = true;
    } else {
      this.m_saveNo = true;
    }
    return false;
  }

  // A guest in the host's world: our V's record written now, so what a
  // trade moved is on disk at once, not up to 5 s later (VRecord.reds).
  private func Durable() -> Void {
    if TandemNative.IsHost() {
      return;
    }
    let record = this.Record();
    if IsDefined(record) && TandemWorldOverlay.Overlay() && !record.SaveNow() {
      TandemNative.Log("trade: our V's record could not be written after the trade (written again within 5 s)");
    }
  }

  // Our side, whole, to the host: each stack with what makes it that item.
  private func SendOffer() -> Void {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    TandemTrade.TradeOfferBegin(this.m_money, this.m_asks);
    for stack in this.m_stacks {
      let seed = Equals(ItemID.GetStructure(stack.id), gamedataItemStructure.Unique) ? ItemID.GetRngSeed(stack.id) : 0u;
      TandemTrade.TradeOfferItem(ItemID.GetTDBID(stack.id), seed, stack.quantity);
      let data = ts.GetItemData(player, stack.id);
      if seed != 0u && IsDefined(data) {
        for stat in TandemTradeTable.Stats() {
          if data.HasStatData(stat) {
            TandemTrade.TradeOfferStat(EnumInt(stat), data.GetStatValueByType(stat));
          }
        }
        let parts = TandemTradeTable.PartsOf(data);
        for part in parts {
          let partId = InnerItemData.GetItemID(part);
          TandemTrade.TradeOfferPart(InnerItemData.GetSlotID(part), ItemID.GetTDBID(partId), ItemID.GetRngSeed(partId));
        }
      }
    }
    if !TandemTrade.TradeOfferSend() {
      TandemNative.Log("trade: our side was not sent (no open trade, or too much on it)");
    }
    this.m_dirty = true;
  }

  // What its game saved on an item beyond its record and seed: quality,
  // tier, upgrades, level (docs/research/engine/progression.md).
  public static func Stats() -> array<gamedataStatType> {
    return [gamedataStatType.WasItemUpgraded, gamedataStatType.Quality, gamedataStatType.IsItemPlus, gamedataStatType.PowerLevel, gamedataStatType.ItemLevel, gamedataStatType.LootLevel, gamedataStatType.IsItemCrafted, gamedataStatType.ItemPurchasedAtVendor];
  }

  // The parts put in an item, without those it is made with: they come with
  // its record.
  public static func PartsOf(data: wref<gameItemData>) -> array<InnerItemData> {
    let all: array<InnerItemData>;
    let put: array<InnerItemData>;
    data.GetItemParts(all);
    for part in all {
      let record = InnerItemData.GetStaticData(part);
      if ItemID.IsValid(InnerItemData.GetItemID(part)) && IsDefined(record) && !record.TagsContains(n"parentPart") && !record.TagsContains(n"DummyPart") {
        ArrayPush(put, part);
      }
    }
    return put;
  }

  // Why an item cannot be traded ("" if it can). The game's own "can be
  // sold" tags first (UIInventoryItemsManager.IsSellableStatic), then: never
  // what is every player's already (quest items, keycards, iconics), never
  // what is equipped or installed, never what the game uses up or changes
  // the moment it is given (PlayerPuppet.OnItemAddedToInventory).
  // Why an item cannot be traded: a Text.reds key ("" when it can).
  public static func WhyNot(player: ref<GameObject>, data: wref<gameItemData>) -> String {
    if !IsDefined(data) || !IsDefined(player) {
      return "Trade-Not-Inventory";
    }
    // What the game says of it, each read on its own; the rule is core's
    // (trade::WhyNot: the order, the plain stacks of crafting components
    // and ammunition, the types used up or counted in charges). (Single
    // instance, the record's flag, is any stackable item, one instance with
    // a quantity: not a reason. It refused every stack, trade-peer
    // 2026-11-21.) Permanent food is eaten the moment it arrives (the
    // game's rule for it).
    let id = data.GetID();
    let strong: ref<gameItemData> = data;
    let type = EnumValueToString("gamedataItemType", Cast<Int64>(EnumInt(data.GetItemType())));
    let hidden: array<CName> = [n"HideInBackpackUI", n"HideInUI", n"TppHead", n"Currency", n"base_fists", n"Recipe"];
    let equipment = EquipmentSystem.GetInstance(player);
    return TandemTradeRules.WhyNot(ItemID.IsValid(id), ItemID.HasFlag(id, gameEItemIDFlag.Preview), id == MarketSystem.Money(), data.HasTag(n"Quest"), data.HasTag(n"UnequipBlocked"), TandemLoot.Important(data), RPGManager.IsItemIconic(data), data.HasTag(n"IconicWeapon"), type, data.HasAnyOfTags(hidden), UIInventoryItemsManager.IsSellableStatic(strong), equipment.IsEquipped(player, id), RPGManager.IsItemBroken(strong), data.HasTag(n"PermanentFood"));
  }

  // ---- their side ----

  // An id to make an item with, never to look one up: a unique item's gets a
  // new running number every time one is made, which the game's == and its
  // inventory compare, so it is no item we hold (docs/research/engine/loot.md
  // §13.482; Ours finds that one).
  public static func IdOf(record: TweakDBID, seed: Uint32) -> ItemID {
    return seed != 0u ? ItemID.CreateFromSeedWithOffset(record, seed, 0) : ItemID.FromTDBID(record);
  }

  // The item of our V's that a line of `side` speaks of, by its own id (none:
  // our V has it no more). Of several with one record and seed (co-op gives
  // each player its copy), the one least unlike the line; of two just as like
  // it, one our V does not wear, then the first: nothing the trade knows
  // tells them apart.
  private func Ours(side: Int32, index: Int32, say: Bool) -> ItemID {
    let item = TandemTrade.TradeItemAt(side, index);
    if item.seed == 0u {
      return ItemID.FromTDBID(item.record);
    }
    let player = GetPlayer(this.m_game);
    let same = TandemTradeTable.Same(player, item.record, item.seed);
    let equipment = EquipmentSystem.GetInstance(player);
    let best = ItemID.None();
    let least = 0;
    for data in same {
      let id = data.GetID();
      let unlike = 2 * this.Unlike(data, side, index, item) + (IsDefined(equipment) && equipment.IsEquipped(player, id) ? 1 : 0);
      if !ItemID.IsValid(best) || unlike < least {
        best = id;
        least = unlike;
      }
    }
    if say && (ArraySize(same) > 1 || least > 1) {
      TandemNative.Log(s"trade: \(TandemNames.Of(item.record)) seed \(item.seed): \(ArraySize(same)) held, the one taken differs in \(least / 2) of its stats and parts from the table's");
    }
    return best;
  }

  // All that our V holds of one record and seed.
  private static func Same(player: ref<GameObject>, record: TweakDBID, seed: Uint32) -> array<wref<gameItemData>> {
    let items: array<wref<gameItemData>>;
    let same: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(player.GetGame()).GetItemList(player, items);
    for data in items {
      if IsDefined(data) {
        let id = data.GetID();
        if ItemID.GetTDBID(id) == record && ItemID.GetRngSeed(id) == seed {
          ArrayPush(same, data);
        }
      }
    }
    return same;
  }

  private func Holds(player: ref<GameObject>, record: TweakDBID, seed: Uint32) -> Bool {
    let same = TandemTradeTable.Same(player, record, seed);
    return ArraySize(same) > 0;
  }

  // In how many stats (Stats) and parts an item differs from a line of the
  // table: a part missing, or one too many, each counts one.
  private func Unlike(data: wref<gameItemData>, side: Int32, index: Int32, item: TandemTradeItem) -> Int32 {
    let stats = TandemTradeTable.Stats();
    let unlike = 0;
    for stat in stats {
      let has = data.HasStatData(stat) ? data.GetStatValueByType(stat) : 0.0;
      unlike += AbsF(has - this.Said(side, index, item, stat)) > 0.01 ? 1 : 0;
    }
    let parts = TandemTradeTable.PartsOf(data);
    let matched = 0;
    let p = 0;
    while p < item.parts {
      let said = TandemTrade.TradePartAt(side, index, p);
      for part in parts {
        matched += InnerItemData.GetSlotID(part) == said.slot && ItemID.GetTDBID(InnerItemData.GetItemID(part)) == said.record ? 1 : 0;
      }
      p += 1;
    }
    return unlike + item.parts + ArraySize(parts) - 2 * matched;
  }

  // What a line of the table says of a stat (0: nothing).
  private func Said(side: Int32, index: Int32, item: TandemTradeItem, type: gamedataStatType) -> Float {
    let s = 0;
    while s < item.stats {
      let stat = TandemTrade.TradeStatAt(side, index, s);
      if stat.stat == EnumInt(type) {
        return stat.value;
      }
      s += 1;
    }
    return 0.0;
  }

  // The id a traded item comes in with: its own seed, or the next one free
  // when our V holds that very item too (co-op gave every player one). Our
  // V's record and the table know an item by its record and seed alone
  // (vrecord.hpp, trade::Valid): two of one seed would be kept as one.
  private func NewId(player: ref<GameObject>, item: TandemTradeItem) -> ItemID {
    let id = TandemTradeTable.IdOf(item.record, item.seed);
    let offset = 1;
    while item.seed != 0u && offset < 32 && this.Holds(player, item.record, ItemID.GetRngSeed(id)) {
      id = ItemID.CreateFromSeedWithOffset(item.record, item.seed, offset);
      offset += 1;
    }
    if offset > 1 {
      TandemNative.Log(s"trade: \(TandemNames.Of(item.record)) seed \(item.seed) is ours already: taken under seed \(ItemID.GetRngSeed(id))");
    }
    return id;
  }

  // Their side as items the screen can show: made here from what they
  // sent, in no inventory.
  private func ShowTheirs() -> Void {
    let player = GetPlayer(this.m_game);
    ArrayClear(this.m_theirs);
    this.m_unknownTheirs = 0;
    this.m_questTheirs = 0;
    let count = TandemTrade.TradeItemCount(1);
    let i = 0;
    while i < count {
      let item = TandemTrade.TradeItemAt(1, i);
      if !TDBID.IsValid(item.record) {
        // From a mod our game lacks: not shown, and the trade not agreed.
        this.m_unknownTheirs += 1;
      } else {
        this.ShowTheir(player, i, item);
      }
      i += 1;
    }
  }

  private func ShowTheir(player: ref<PlayerPuppet>, i: Int32, item: TandemTradeItem) -> Void {
    let params: ItemModParams;
    params.itemID = TandemTradeTable.IdOf(item.record, item.seed);
    params.quantity = item.quantity;
    let p = 0;
    while p < item.parts {
      let part = TandemTrade.TradePartAt(1, i, p);
      ArrayPush(params.customPartsToInstall, TandemTradeTable.IdOf(part.record, part.seed));
      p += 1;
    }
    let data = Inventory.CreateItemData(params, player);
    if IsDefined(data) {
      this.Stamp(data, 1, i, item);
      this.TakeTheir(data);
    }
  }

  private func TakeTheir(data: ref<gameItemData>) -> Void {
    ArrayPush(this.m_theirs, data);
    if data.HasTag(n"Quest") || data.HasTag(n"UnequipBlocked") || Equals(data.GetItemType(), gamedataItemType.Gen_Keycard) {
      this.m_questTheirs += 1;
    }
  }

  // The stats its game saved on an item, on ours (the game's own way to
  // set them: final.reds:35861, :41636, :71000).
  private func Stamp(data: wref<gameItemData>, side: Int32, index: Int32, item: TandemTradeItem) -> Void {
    if !IsDefined(data) || item.seed == 0u {
      return;
    }
    let s = 0;
    while s < item.stats {
      let stat = TandemTrade.TradeStatAt(side, index, s);
      this.SetStat(data, stat.stat, stat.value);
      s += 1;
    }
    // As its owner had it: our game does not scale it to our V's level.
    // (Not ours coming back from the table: as it was.)
    if side != 5 {
      this.SetStat(data, EnumInt(gamedataStatType.ScalingBlocked), 1.0);
    }
  }

  // Set for good, in our V's save: whatever the partner's game says of its
  // item, no stat but those a trade carries, and none past MostStat.
  private func SetStat(data: wref<gameItemData>, stat: Int32, value: Float) -> Void {
    if !TandemTradeTable.Carries(stat) {
      TandemNative.Log(s"trade: stat \(stat) (\(value)) said of an item: no trade carries it, not set");
      return;
    }
    let stats = GameInstance.GetStatsSystem(this.m_game);
    let type = IntEnum<gamedataStatType>(stat);
    let held = ClampF(value, -TandemTradeTable.MostStat(), TandemTradeTable.MostStat());
    stats.RemoveAllModifiers(data.GetStatsObjectID(), type, true);
    stats.AddSavedModifier(data.GetStatsObjectID(), RPGManager.CreateStatModifier(type, gameStatModifierType.Additive, held));
  }

  public static func Carries(stat: Int32) -> Bool {
    if stat == EnumInt(gamedataStatType.ScalingBlocked) {
      return true;
    }
    let carried = TandemTradeTable.Stats();
    for known in carried {
      if stat == EnumInt(known) {
        return true;
      }
    }
    return false;
  }

  // Past any level, tier or count the game gives an item.
  public static func MostStat() -> Float {
    return 10000.0;
  }

  // ---- the commit ----

  // Decided by the host, once: what we held for it is given (it left our
  // inventory as we agreed), what theirs says comes in. Side 6 is what the
  // commit gives beyond what we held: nothing, by the seat's rules (a
  // commit whose agreement our seat no longer held, our session gone
  // between, takes its side out now, as much as there is).
  private func Apply(with: Uint32) -> Void {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    this.SaveLock(this.HeldOut());
    if !IsDefined(player) {
      TandemNative.Log("trade: a commit with no V to apply it to");
      return;
    }
    let short = 0;
    let removed = TandemTrade.TradeItemCount(6);
    let i = 0;
    while i < removed {
      let item = TandemTrade.TradeItemAt(6, i);
      let id = this.Ours(6, i, true);
      let have = ts.GetItemQuantity(player, id);
      if have < item.quantity {
        short += 1;
        TandemNative.Log(s"trade: \(TandemNames.Of(item.record)): we have \(have) of the \(item.quantity) the commit gives beyond what we held");
      }
      if have > 0 {
        ts.RemoveItem(player, id, Min(have, item.quantity));
      }
      i += 1;
    }
    let pay = TandemTrade.TradeMoney(6);
    if pay > 0 {
      ts.RemoveItem(player, MarketSystem.Money(), Min(pay, ts.GetItemQuantity(player, MarketSystem.Money())));
    }
    if TandemTrade.TradeSettled() {
      // (Nothing was held: our game had left before the commit reached it.)
      TandemNative.Log(s"trade: settled at our return: \(removed) stacks and \(pay) eddies given now (\(short) short)");
    } else if removed > 0 || pay > 0 {
      TandemDegraded.Fallback("trade unheld", s"a commit gave \(removed) stacks and \(pay) eddies we did not hold for it (\(short) short)");
    }
    let taken = this.Receive(3);
    let got = TandemTrade.TradeMoney(3);
    if got > 0 {
      ts.GiveItem(player, MarketSystem.Money(), got);
    }
    this.m_trades += 1;
    TandemTrade.TradeApplied();
    this.OweSave();
    TandemNative.Log(s"trade: applied with \(this.NameOf(with)): gave \(TandemTrade.TradeItemCount(2)) stacks and \(TandemTrade.TradeMoney(2)) eddies, took \(taken) stacks and \(got) eddies");
    this.Durable();
  }

  // The items of a side into our inventory, each whole: its record and
  // seed, its saved stats (stamped now and again once the game has handled
  // the new item) and its parts. Side 3 what a commit gives us, 5 what we
  // held coming back. Answers how many stacks.
  // script logic: engine glue, moved out of Apply (each item given, stamped
  // and its parts installed the game's own way; its tests are whether the
  // game holds or has a thing, no rule).
  private func Receive(side: Int32) -> Int32 {
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let count = TandemTrade.TradeItemCount(side);
    let i = 0;
    while i < count {
      // (Never one our game lacks: ToggleAgree refuses such a table, and a
      // commit is only of offers both confirmed.)
      let item = TandemTrade.TradeItemAt(side, i);
      let id = side == 5 ? TandemTradeTable.IdOf(item.record, item.seed) : this.NewId(player, item);
      let ok = ts.GiveItem(player, id, item.quantity);
      if item.seed != 0u {
        let data = ts.GetItemData(player, id);
        this.Stamp(data, side, i, item);
        // Again once the game has handled the new item (it scales and
        // tiers what comes into V's inventory).
        let s = 0;
        while s < item.stats {
          let stat = TandemTrade.TradeStatAt(side, i, s);
          ArrayPush(this.m_fixIds, id);
          ArrayPush(this.m_fixStats, stat.stat);
          ArrayPush(this.m_fixValues, stat.value);
          s += 1;
        }
        if side != 5 {
          ArrayPush(this.m_fixIds, id);
          ArrayPush(this.m_fixStats, EnumInt(gamedataStatType.ScalingBlocked));
          ArrayPush(this.m_fixValues, 1.0);
        }
        this.m_fixAt = this.m_now + 0.5;
        let p = 0;
        while p < item.parts {
          let part = TandemTrade.TradePartAt(side, i, p);
          let partId = TandemTradeTable.IdOf(part.record, part.seed);
          // A part is an item first, then goes into its slot (as
          // ItemModificationSystem installs one: final.reds:67214).
          ts.GiveItem(player, partId, 1);
          if IsDefined(data) && data.HasPartInSlot(part.slot) {
            let old = ts.RemovePart(player, id, part.slot);
            if ItemID.IsValid(old) {
              ts.RemoveItem(player, old, 1);
            }
          }
          if !ts.AddPart(player, id, partId, part.slot) {
            ts.ForcePartInSlot(player, id, partId, part.slot);
          }
          p += 1;
        }
      }
      TandemNative.Log(s"trade: \(side == 5 ? "back" : "took") \(TandemNames.Of(item.record)) x\(item.quantity) (\(ok)), \(item.stats) stats, \(item.parts) parts");
      i += 1;
    }
    return count;
  }

  private func Restamp() -> Void {
    if ArraySize(this.m_fixIds) == 0 || this.m_now < this.m_fixAt {
      return;
    }
    let player = GetPlayer(this.m_game);
    let ts = GameInstance.GetTransactionSystem(this.m_game);
    let i = 0;
    while i < ArraySize(this.m_fixIds) {
      let data = ts.GetItemData(player, this.m_fixIds[i]);
      if IsDefined(data) {
        this.SetStat(data, this.m_fixStats[i], this.m_fixValues[i]);
      }
      i += 1;
    }
    ArrayClear(this.m_fixIds);
    ArrayClear(this.m_fixStats);
    ArrayClear(this.m_fixValues);
  }

  // ---- the screen's words ----

  // One line: what each side gives and asks, and who agrees.
  public func Title() -> String {
    let name = this.NameOf(this.m_with);
    let theirs = TandemText.F("Trade-SideHolds", s"\(TandemTrade.TradeItemCount(1))", s"\(TandemTrade.TradeMoney(1))");
    if TandemTrade.TradeAsks(1) > 0 {
      theirs = TandemText.F("Trade-SideAsks", theirs, s"\(TandemTrade.TradeAsks(1))");
    }
    if TandemTrade.TradeTheyConfirmed() {
      theirs = TandemText.F("Trade-SideAgreed", theirs);
    }
    let ours = TandemText.F("Trade-SideHolds", s"\(ArraySize(this.m_stacks))", s"\(this.m_money)");
    if this.m_asks > 0 {
      ours = TandemText.F("Trade-SideAsks", ours, s"\(this.m_asks)");
    }
    if TandemTrade.TradeWeConfirmed() {
      ours = TandemText.F("Trade-SideAgreed", ours);
    }
    let left = TandemText.F("Trade-SideOf", name, theirs);
    let right = TandemText.F("Trade-SideYou", ours);
    return s"\(left)   |   \(right)";
  }

  public func AgreeLabel() -> String {
    if TandemTrade.TradeAgreeing() {
      return TandemText.Get("Trade-Agreeing");
    }
    return TandemText.Get(TandemTrade.TradeWeConfirmed() ? "Trade-AgreeBack" : "Trade-Agree");
  }

  public func Money() -> Int32 {
    return this.m_money;
  }

  public func Asks() -> Int32 {
    return this.m_asks;
  }

  private func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : TandemText.Unnamed(player);
  }

  // As Travel.reds: the HUD's on-screen message, and the phone key's hint.
  // A notice by its key (Text.reds).
  private func Notice(key: String, seconds: Float, opt a: String, opt b: String) -> Void {
    TandemText.NoticeAs(this.m_game, SimpleMessageType.Neutral, seconds, key, a, b);
  }


  private func Hint(show: Bool, label: String) -> Void {
    let data: InputHintData;
    data.action = n"PhoneInteract";
    data.source = n"TandemTrade";
    data.localizedLabel = label;
    data.queuePriority = 10;
    data.sortingPriority = 10;
    data.holdIndicationType = inkInputHintHoldIndicationType.Press;
    let evt = new UpdateInputHintEvent();
    evt.data = data;
    evt.show = show;
    evt.targetHintContainer = n"GameplayInputHelper";
    GameInstance.GetUISystem(this.m_game).QueueEvent(evt);
  }

  // ---- tools/game.sh cmd trade ... (the scenarios: no screen needed) ----
  // trade | trade ask [PLAYER] | trade accept | trade decline |
  // trade give RECORD [N] | trade back RECORD [N] | trade money N |
  // trade asks N | trade agree | trade cancel
  public func Command(command: String) -> Void {
    let words = StrSplit(command, " ");
    let verb = ArraySize(words) > 1 ? words[1] : "status";
    let arg = ArraySize(words) > 2 ? words[2] : "";
    let count = ArraySize(words) > 3 ? StringToInt(words[3], 1) : 1;
    if Equals(verb, "ask") {
      let to = Cast<Uint32>(StringToInt(arg, 0));
      if to == 0u {
        for other in this.m_system.PuppetPlayers() {
          if to == 0u {
            to = other;
          }
        }
      }
      this.Ask(to);
    } else if Equals(verb, "accept") {
      this.Accept();
    } else if Equals(verb, "decline") {
      this.Decline();
    } else if Equals(verb, "give") || Equals(verb, "back") {
      let id = this.Owned(TDBID.Create(arg));
      if !ItemID.IsValid(id) {
        TandemNative.Log(s"trade: no \(arg) in our inventory");
      } else if Equals(verb, "give") {
        TandemNative.Log(s"trade: give \(arg) x\(count): \(this.Put(id, count))");
      } else {
        TandemNative.Log(s"trade: back \(arg) x\(count): \(this.TakeBack(id, count))");
      }
    } else if Equals(verb, "own") {
      // (test) A unique item of that record and seed into our inventory.
      let made = TandemTradeTable.IdOf(TDBID.Create(arg), Cast<Uint32>(count));
      let given = GameInstance.GetTransactionSystem(this.m_game).GiveItem(GetPlayer(this.m_game), made, 1);
      TandemNative.Log(s"trade: own \(arg) seed \(count): \(given)");
    } else if Equals(verb, "money") {
      this.SetMoney(StringToInt(arg, 0));
    } else if Equals(verb, "asks") {
      this.SetAsks(StringToInt(arg, 0));
    } else if Equals(verb, "agree") {
      this.ToggleAgree();
    } else if Equals(verb, "still") {
      // (test) our V's record written no more but for an agreement.
      let record = this.Record();
      if IsDefined(record) {
        record.m_testStill = true;
        TandemNative.Log("trade: our V's record is written no more (test)");
      }
    } else if Equals(verb, "cancel") {
      this.Close(2);
    }
    let state = TandemTrade.TradeState();
    let names: array<String> = ["none", "asking", "asked", "open"];
    TandemNative.Log(s"trade: \(TandemTrade.TradeEnabled() ? "on" : "off"), \(names[state]) with player \(TandemTrade.TradeWith()); ours \(ArraySize(this.m_stacks)) stacks, \(this.m_money) eddies, asks \(this.m_asks), agreed \(TandemTrade.TradeWeConfirmed()); theirs \(TandemTrade.TradeItemCount(1)) stacks, \(TandemTrade.TradeMoney(1)) eddies, asks \(TandemTrade.TradeAsks(1)), agreed \(TandemTrade.TradeTheyConfirmed()); screen \(IsDefined(this.m_screen)); \(this.m_trades) trades done");
  }

  // The first item of that record in our inventory.
  private func Owned(record: TweakDBID) -> ItemID {
    let items: array<wref<gameItemData>>;
    GameInstance.GetTransactionSystem(this.m_game).GetItemList(GetPlayer(this.m_game), items);
    for data in items {
      if IsDefined(data) && ItemID.GetTDBID(data.GetID()) == record {
        return data.GetID();
      }
    }
    return ItemID.None();
  }
}

// ---- the storage screen as a trade table ----

// What the table's side lists: not the puppet's own inventory (its clothes
// and weapons) but the two sides of the trade.
@wrapMethod(VendorDataManager)
public final func GetStorageItems() -> array<ref<gameItemData>> {
  let table = TandemTradeTable.Of(GetGameInstance());
  if IsDefined(table) && table.IsTable(this.m_VendorObject) {
    return table.Shown();
  }
  if IsDefined(table) && table.WasTable(this.m_VendorObject) {
    let none: array<ref<gameItemData>>;
    return none;
  }
  return wrappedMethod();
}

// Every move on the storage screen ends here (a click, the quantity
// picker, the equipped-item confirmation). At a trade table nothing moves:
// the table takes note. At a storage of our own world (the stash, a car's
// trunk) while our V's record is in force (progress::Home::StorageLocked):
// what our V puts in is kept its own in the record, and only that comes out
// again (Stored.reds, VRecord.reds StoreMove).
@wrapMethod(VendorDataManager)
public final func TransferItem(source: wref<GameObject>, target: wref<GameObject>, itemData: wref<gameItemData>, amount: Int32) -> Void {
  let game = GetGameInstance();
  let table = TandemTradeTable.Of(game);
  if IsDefined(table) && table.IsTable(this.m_VendorObject) {
    table.Move(source, itemData, amount);
    return;
  }
  if IsDefined(table) && table.WasTable(this.m_VendorObject) {
    TandemNative.Log("trade: a move on the table's screen refused: the trade is over: nothing moves");
    return;
  }
  // (TripHome: the session over, our own save not loaded yet: a thing put in
  // between would be in neither.)
  if TandemWorldOverlay.StorageLocked() || TandemWorldOverlay.TripHome() {
    TandemStorageMove(this, source, target, itemData, amount);
    return;
  }
  let player = GetPlayer(game);
  if IsDefined(target) && IsDefined(player) && target.GetEntityID() == player.GetEntityID() {
    TandemLoot.Back(itemData);
  }
  wrappedMethod(source, target, itemData, amount);
}

// A storage's move in the host's world: as much of it as our V's record can
// answer for, through the game's own transfer.
public static func TandemStorageMove(screen: ref<VendorDataManager>, source: wref<GameObject>, target: wref<GameObject>, itemData: wref<gameItemData>, amount: Int32) -> Void {
  let game = GetGameInstance();
  let player = GetPlayer(game);
  let record = TandemTradeTable.RecordOf(game);
  let taking = IsDefined(target) && IsDefined(player) && target.GetEntityID() == player.GetEntityID();
  let may = IsDefined(record) ? record.StoreMove(itemData, amount, taking) : 0;
  if may <= 0 {
    TandemNative.Log("v record: a storage move refused (the host's world: not in our V's record)");
    TandemText.NoticeAs(game, SimpleMessageType.Neutral, 6.0, taking ? "HostWorld-StorageBefore" : "HostWorld-StorageLocked");
    return;
  }
  if taking {
    TandemLoot.Back(itemData);
  }
  let id = itemData.GetID();
  GameInstance.GetTransactionSystem(game).TransferItem(source, target, id, may);
  record.StoreMoved(id, taking ? source : target);
}

// The screen is up: if it is ours, its title is the trade and its hints
// are the table's moves.
@wrapMethod(FullscreenVendorGameController)
protected cb func OnSetUserData(userData: ref<IScriptable>) -> Bool {
  TandemNative.HookRan(n"Trade.FullscreenVendorGameController.OnSetUserData");
  let result = wrappedMethod(userData);
  let table = TandemTradeTable.Of(GetGameInstance());
  if IsDefined(table) && IsDefined(this.m_storageUserData) && table.IsTable(this.m_storageUserData.storageObject) {
    table.Bind(this);
    this.TandemTradeRefresh();
  } else if IsDefined(table) && IsDefined(this.m_storageUserData) && table.WasTable(this.m_storageUserData.storageObject) {
    table.Late(this);
  } else if IsDefined(this.m_storageUserData) && (TandemWorldOverlay.StorageLocked() || TandemWorldOverlay.TripHome()) {
    // Our own stash or a car's trunk in the host's world (Stored.reds).
    TandemText.NoticeAs(GetGameInstance(), SimpleMessageType.Neutral, 8.0, TandemWorldOverlay.Overlay() ? "HostWorld-Storage" : "HostWorld-StorageLocked");
  }
  return result;
}

// A trade does not stop the world (ours runs on while we look at the
// table: a fight that starts ends the trade).
@wrapMethod(FullscreenVendorGameController)
private final func SetTimeDilatation(enable: Bool) -> Void {
  let table = TandemTradeTable.Of(GetGameInstance());
  if enable && IsDefined(table) && table.IsOpening() {
    return;
  }
  wrappedMethod(enable);
}

@wrapMethod(FullscreenVendorGameController)
protected cb func OnUninitialize() -> Bool {
  TandemNative.HookRan(n"Trade.FullscreenVendorGameController.OnUninitialize");
  let table = TandemTradeTable.Of(GetGameInstance());
  if IsDefined(table) && this.m_tandemTrade {
    table.Unbind(this);
  }
  return wrappedMethod();
}

@addField(FullscreenVendorGameController)
private let m_tandemTrade: Bool;

@addField(FullscreenVendorGameController)
private let m_tandemInput: ref<inkGameNotificationToken>;

@addField(FullscreenVendorGameController)
private let m_tandemAsking: Bool;

// The table's keys: agree (the vendor screen's "sell junk" key, unused in
// storage mode), the eddies we give, the eddies we ask for.
@wrapMethod(FullscreenVendorGameController)
protected cb func OnHandleGlobalRelease(evt: ref<inkPointerEvent>) -> Bool {
  TandemNative.HookRan(n"Trade.FullscreenVendorGameController.OnHandleGlobalRelease");
  let table = TandemTradeTable.Of(GetGameInstance());
  if this.m_tandemTrade && IsDefined(table) && !IsDefined(this.m_tandemInput) {
    if evt.IsAction(n"sell_junk") {
      table.ToggleAgree();
      this.TandemTradeRefresh();
    } else if evt.IsAction(n"drop_item") {
      this.m_tandemAsking = false;
      this.m_tandemInput = GenericMessageNotification.ShowInput(this, TandemText.Get("Trade-Prompt"), TandemText.F("Trade-InputGive", s"\(table.Money())"), GenericMessageNotificationType.ConfirmCancel);
      this.m_tandemInput.RegisterListener(this, n"OnTandemTradeInput");
    } else if evt.IsAction(n"disassemble_item") {
      this.m_tandemAsking = true;
      this.m_tandemInput = GenericMessageNotification.ShowInput(this, TandemText.Get("Trade-Prompt"), TandemText.F("Trade-InputAsk", s"\(table.Asks())"), GenericMessageNotificationType.ConfirmCancel);
      this.m_tandemInput.RegisterListener(this, n"OnTandemTradeInput");
    }
  }
  return wrappedMethod(evt);
}

@addMethod(FullscreenVendorGameController)
protected cb func OnTandemTradeInput(data: ref<inkGameNotificationData>) -> Bool {
  this.m_tandemInput = null;
  let close = data as GenericMessageNotificationCloseData;
  let table = TandemTradeTable.Of(GetGameInstance());
  if !IsDefined(close) || !IsDefined(table) || NotEquals(close.result, GenericMessageNotificationResult.Confirm) {
    return false;
  }
  let amount = StringToInt(close.input, -1);
  if amount < 0 {
    return false;
  }
  if this.m_tandemAsking {
    table.SetAsks(amount);
  } else {
    table.SetMoney(amount);
  }
  this.TandemTradeRefresh();
  return true;
}

// Drawn again: the table's side, the title line, the hints.
@addMethod(FullscreenVendorGameController)
public func TandemTradeRefresh() -> Void {
  let table = TandemTradeTable.Of(GetGameInstance());
  if !IsDefined(table) {
    return;
  }
  this.m_tandemTrade = true;
  this.PopulateVendorInventory();
  this.PopulatePlayerInventory();
  inkTextRef.SetText(this.m_vendorName, table.Title());
  this.m_buttonHintsController.AddButtonHint(n"sell_junk", table.AgreeLabel());
  this.m_buttonHintsController.AddButtonHint(n"drop_item", TandemText.Get("Trade-HintGive"));
  this.m_buttonHintsController.AddButtonHint(n"disassemble_item", TandemText.Get("Trade-HintAsk"));
}

// Our side of the screen at a trade table (trade.md, "The table"): what is
// on the table is not listed again, a stack partly there shows what is
// left (the list's own quantity override), and our ammunition, which the
// storage screen leaves out, gets its line like any stack (a click puts it
// up; trade::WhyNot takes it). Elsewhere the screen's own list.
@wrapMethod(FullscreenVendorGameController)
private final func PopulatePlayerInventory() -> Void {
  wrappedMethod();
  let table = TandemTradeTable.Of(GetGameInstance());
  if !this.m_tandemTrade || !IsDefined(table) || !IsDefined(this.m_storageUserData) {
    return;
  }
  let shown: array<ref<IScriptable>>;
  let ids: array<ItemID>;
  let entries = this.m_playerDataSource.GetArray();
  for entry in entries {
    let wrapped = entry as VendorUIInventoryItemData;
    if IsDefined(wrapped) && IsDefined(wrapped.Item) {
      ArrayPush(ids, wrapped.Item.GetID());
      if this.TandemTradeLeft(table, wrapped) {
        ArrayPush(shown, wrapped);
      }
    }
  }
  let kept = ArraySize(shown);
  this.TandemTradeAmmo(table, ids, shown);
  this.m_playerDataSource.Reset(shown);
  TandemNative.Log(s"trade: our side of the screen lists \(ArraySize(shown)) (\(ArraySize(ids) - kept) all on the table left out, \(ArraySize(shown) - kept) ammunition)");
}

// False: all of it is on the table. Else what is left is what it shows.
@addMethod(FullscreenVendorGameController)
private func TandemTradeLeft(table: ref<TandemTradeTable>, wrapped: ref<VendorUIInventoryItemData>) -> Bool {
  let on = table.OnTable(wrapped.Item.GetID());
  if on <= 0 {
    return true;
  }
  let left = wrapped.Item.GetQuantity() - on;
  wrapped.OverrideQuantity = left;
  return left > 0;
}

// Our ammunition not listed yet, a line each, less what is on the table.
@addMethod(FullscreenVendorGameController)
private func TandemTradeAmmo(table: ref<TandemTradeTable>, ids: array<ItemID>, out shown: array<ref<IScriptable>>) -> Void {
  let items: array<wref<gameItemData>>;
  GameInstance.GetTransactionSystem(this.m_player.GetGame()).GetItemList(this.m_player, items);
  for data in items {
    if IsDefined(data) && Equals(RPGManager.GetItemType(data.GetID()), gamedataItemType.Con_Ammo) && !ArrayContains(ids, data.GetID()) {
      let wrapped = new VendorUIInventoryItemData();
      wrapped.Item = UIInventoryItem.Make(this.m_player, data, this.m_uiInventorySystem.GetInventoryItemsManager());
      wrapped.IsVendorItem = false;
      wrapped.DisplayContextData = this.m_playerItemDisplayContext;
      if this.TandemTradeLeft(table, wrapped) {
        ArrayPush(shown, wrapped);
      }
    }
  }
}

// Closed by the trade (done, or over): as the player's own Close.
@addMethod(FullscreenVendorGameController)
public func TandemTradeClose() -> Void {
  this.m_tandemTrade = false;
  this.m_menuEventDispatcher.SpawnEvent(n"OnVendorClose");
}
