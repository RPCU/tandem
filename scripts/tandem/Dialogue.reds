// Dialogue in co-op (docs/research/coop-quests-design.md §2.2, §2.4): the
// host's subtitles and choice hubs on the guests' screens, through their own
// vanilla widgets (the subtitle controller listens to UIGameData, final.reds
// :268284; the dialogue hub to UIInteractions, :399949). Face-to-face lines
// and hubs reach guests within HeardMetres of the host's V; a call's, who listens
// to the host's calls. The host's V decides: a guest moves its own cursor on
// the hub and can mark a suggestion; every player's cursor is marked on the
// others' hubs (their name on the option they lean to, in the game's own
// option tag: docs/architecture/story.md,
// "Choices together"); the host's pick closes every hub.

public class TandemDialogue {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;

  // Host: our blackboards and what we last sent.
  private let m_hostListening: Bool;
  private let m_cbShow: ref<CallbackHandle>;
  private let m_cbHide: ref<CallbackHandle>;
  private let m_cbHubs: ref<CallbackHandle>;
  private let m_cbActive: ref<CallbackHandle>;
  private let m_cbSelected: ref<CallbackHandle>;
  private let m_cbAttempt: ref<CallbackHandle>;
  private let m_hubs: DialogChoiceHubs;
  private let m_activeHub: Int32;
  private let m_sentOpen: Bool;
  private let m_sentHub: Int32;
  private let m_sentKey: String;
  private let m_sentTexts: array<String>;
  private let m_testLine: Uint64;
  // When somebody last spoke to our V, near it (InTalk; 0: nobody yet).
  private let m_talkAt: Float;
  // (test) `story hub` holds its hub up until `story hub close`.
  private let m_testHub: Bool;
  // Either: a hub of ours (a guest's stand-in, the host's test hub) held on
  // the game's choice widget itself. The game takes a hub it did not make
  // off the board a frame later (13 ms, dialogue-marks-host 2026-11-21) and
  // the widget hears the board a frame late: a hub only written to the board
  // was never drawn (dialogue-marks-guest's screen, 2026-11-21).
  private let m_holds: Bool;
  private let m_held: ListChoiceHubData;
  private let m_holdDirty: Bool;
  // A call between players (Holocall.reds): what can be done with them, on
  // the game's own choice widget as a holocall's choices; our cursor on it
  // and the option picked (-1: none yet). A story hub comes first.
  private let m_call: Bool;
  private let m_callTexts: array<String>;
  private let m_callCursor: Int32;
  private let m_callPick: Int32;
  // Our listeners on the choice keys (a stand-in hub or a call's).
  private let m_listening: Bool;
  private let m_holdSaid: Int32;
  private let m_marksWhy: String;
  // Either: why the choice widget does not draw our held hub (0: it does;
  // the codes of TandemWhy), and how long our hub or its marks have stayed
  // undrawn for a reason of ours (-1: drawn), the hub whose failure was
  // registered (story::ChoiceDrawFailed, fallback `choice widget`).
  private let m_holdWhy: Int32;
  private let m_drawFailSince: Float;
  private let m_drawFailSaid: Int32;

  // Guest: the host's hub as it arrives, and what we show.
  private let m_pendingHub: Int32;
  private let m_pendingCount: Int32;
  private let m_pendingFlags: Int32;
  private let m_pendingTitle: String;
  private let m_pendingTexts: array<String>;
  private let m_pendingTypes: array<Int32>;
  // A timed hub's timer as the host's runs (0: not timed): its seconds, the
  // share run when it came; shown, its seconds and when it runs out here.
  private let m_pendingTimed: Float;
  private let m_pendingProgress: Float;
  private let m_pendingAt: Float;
  private let m_timedSeconds: Float;
  private let m_timedEndsAt: Float;
  private let m_shown: Bool;
  private let m_shownHub: Int32;
  private let m_cursor: Int32;
  private let m_lines: array<Uint64>;
  // When each goes by itself: the subtitle widget waits for a line's end, and a
  // silent pick has none ("[Sourire.]" stayed for good, 2027-01-01).
  private let m_endIds: array<Uint64>;
  private let m_endAt: array<Float>;
  // Guest: our own subtitle board, to never show a line twice (the game may
  // show a line itself when its voice plays here: scene replay), and the
  // lines it showed.
  private let m_ownListening: Bool;
  // What is being said on the host's call: its lines not over, when each began
  // here. For a guest that comes back to it.
  private let m_callLines: array<TandemStoryEvent>;
  private let m_callAt: array<Float>;
  private let m_cbOwn: ref<CallbackHandle>;
  private let m_native: array<Uint64>;
  // Either: the stand-in ids we wrote (a line of the host's, or of a
  // conversation we listen in on: Listen.reds), never sent on as our own.
  private let m_standIns: array<Uint64>;

  // Either: the other players' cursors on our hub (the host's: its guests';
  // a guest's: the host's and the other guests'), each one's option and kind
  // (0 hover, 1 suggestion), drawn on our hub by the game's choice widget
  // (dialogWidgetGameController, found on the HUD layer) as its own option
  // tag; what was drawn last, and whether our hub was on screen then.
  private let m_markPlayers: array<Uint32>;
  private let m_markIndexes: array<Int32>;
  private let m_markKinds: array<Int32>;
  private let m_marksKey: String;
  private let m_marksOnScreen: Bool;
  // The choice widget's last answer (TandemMarks, WhyNot; -1: no widget).
  private let m_marksCode: Int32;
  // A suggestion that came while our hub's options were not spawned yet
  // (the frame after it was sent): marked once they are, its notice only if
  // they never come (story-host: the notice shown 0.1 s before the marks,
  // 2026-11-29). Player 0: none.
  private let m_suggestPlayer: Uint32;
  private let m_suggestIndex: Int32;
  private let m_suggestSince: Float;
  private let m_widget: wref<dialogWidgetGameController>;
  private let m_widgetScannedAt: Float;
  private let m_now: Float;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
    this.m_drawFailSince = -1.0;
    this.m_drawFailSaid = -1;
    // Our own board from the start: the overheard lines of proxies are
    // logged (OnOwnLine), and a line another game sends is shown once.
    if !this.m_ownListening {
      this.m_cbOwn = this.Board(true).RegisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this, n"OnOwnLine");
      this.m_ownListening = true;
    }
  }

  public func Stop() -> Void {
    if this.m_hostListening {
      let game = GetAllBlackboardDefs().UIGameData;
      let interactions = GetAllBlackboardDefs().UIInteractions;
      let gameBoard = this.Board(true);
      let interactionsBoard = this.Board(false);
      gameBoard.UnregisterListenerVariant(game.ShowDialogLine, this.m_cbShow);
      gameBoard.UnregisterListenerVariant(game.HideDialogLine, this.m_cbHide);
      interactionsBoard.UnregisterListenerVariant(interactions.DialogChoiceHubs, this.m_cbHubs);
      interactionsBoard.UnregisterListenerInt(interactions.ActiveChoiceHubID, this.m_cbActive);
      interactionsBoard.UnregisterListenerInt(interactions.SelectedIndex, this.m_cbSelected);
      interactionsBoard.UnregisterListenerVariant(interactions.LastAttemptedChoice, this.m_cbAttempt);
      this.m_hostListening = false;
    }
    this.ClearMarks();
    if this.m_ownListening {
      this.Board(true).UnregisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this.m_cbOwn);
      this.m_ownListening = false;
    }
    this.Close();
  }

  // Host: our world anew (Story.reds HostTick): no hub of ours is up unless
  // this world's own was sent already; said, so one the world before had
  // up closes on the guests.
  public func HostAnew() -> Void {
    // What the board has now: the listeners only hear changes, so a hub
    // already open as we begin to host reached the guests at its next
    // change only.
    let board = this.Board(false);
    let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
    if IsDefined(value) {
      this.m_hubs = FromVariant<DialogChoiceHubs>(value);
    }
    this.m_activeHub = board.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    this.SendActiveHub();
    if this.m_sentOpen {
      return;
    }
    let none: array<String>;
    let noTypes: array<Int32>;
    TandemStory.SendHub(0, 0, "", none, noTypes, 0.0, 0.0);
  }

  // The host's hub is up: its scene waits for the choice (Scenes.reds).
  public func HubOpen() -> Bool {
    return this.m_sentOpen;
  }

  // Guest: the host's hub is shown on our screen now (PresentHub).
  public func HostHubShown() -> Bool {
    return this.m_shown;
  }

  // UIGameData (true) or UIInteractions (false).
  private func Board(game: Bool) -> ref<IBlackboard> {
    let system = GameInstance.GetBlackboardSystem(this.m_game);
    return game ? system.Get(GetAllBlackboardDefs().UIGameData) : system.Get(GetAllBlackboardDefs().UIInteractions);
  }

  public func OnEvent(event: TandemStoryEvent) -> Void {
    switch event.kind {
      case 30:
        this.OnHostLine(event);
        break;
      case 31:
        this.OnHostHub(event);
        break;
      case 32:
        this.OnHostOption(event);
        break;
      case 33:
        this.OnCursor(event);
        break;
      default:
        break;
    }
  }

  // ---- host ----

  public func HostStart() -> Void {
    if this.m_hostListening {
      return;
    }
    let game = GetAllBlackboardDefs().UIGameData;
    let interactions = GetAllBlackboardDefs().UIInteractions;
    let gameBoard = this.Board(true);
    let interactionsBoard = this.Board(false);
    this.m_cbShow = gameBoard.RegisterListenerVariant(game.ShowDialogLine, this, n"OnShowLine");
    this.m_cbHide = gameBoard.RegisterListenerVariant(game.HideDialogLine, this, n"OnHideLine");
    this.m_cbHubs = interactionsBoard.RegisterListenerVariant(interactions.DialogChoiceHubs, this, n"OnHubs");
    this.m_cbActive = interactionsBoard.RegisterListenerInt(interactions.ActiveChoiceHubID, this, n"OnActiveHub");
    this.m_cbSelected = interactionsBoard.RegisterListenerInt(interactions.SelectedIndex, this, n"OnSelected");
    this.m_cbAttempt = interactionsBoard.RegisterListenerVariant(interactions.LastAttemptedChoice, this, n"OnAttempted");
    this.m_hostListening = true;
  }

  // Our V is in a conversation: somebody else spoke near it half a minute ago
  // at most. What it says or may pick with nobody there (a mirror, a shower,
  // a door, a thought aloud) is its own business: marked so, and shown only to
  // who looks through its eyes (the user, 2027-01-02: "only real conversation").
  public static func InTalk(now: Float, spokenAt: Float) -> Bool {
    return spokenAt > 0.0 && now - spokenAt <= 30.0;
  }

  // Another's line of a conversation: said aloud (regular, ownerless,
  // cinematic), not over a passer-by's head, and within earshot.
  private func NoteTalk(line: scnDialogLineData, kind: Int32, speaker: Uint32, player: ref<GameObject>) -> Void {
    if speaker != 0u || !(kind == 1 || kind == 2 || kind == 9 || kind == 10) {
      return;
    }
    // (On its phone, 2: with nobody near.)
    if kind != 2 && IsDefined(line.speaker) && IsDefined(player)
      && Vector4.Distance(line.speaker.GetWorldPosition(), player.GetWorldPosition()) > 15.0 {
      return;
    }
    this.m_talkAt = MaxF(this.m_now, 0.001);
  }

  // job thread safe: it writes one float (m_talkAt, NoteTalk), whole; nothing is resized.
  protected cb func OnShowLine(value: Variant) -> Bool {
    if !this.m_story.SendsStory() {
      return false;
    }
    let lines = FromVariant<array<scnDialogLineData>>(value);
    let player = GetPlayer(this.m_game);
    // Our conversation's lines go to the players near as its own
    // (Listen.reds, scene-replay.md §14), not as the story's; another NPC's
    // line meanwhile (a bark) is shared as ever.
    let listened = TandemStory.ListenOwns();
    let listen = this.m_story.ListenIn();
    for line in lines {
      let kind: Int32 = EnumInt(line.type);
      // Radio and TV are each game's own; scene comments and invisible
      // lines are not for players; a line we show for another player's
      // conversation is theirs.
      let shared = !(kind == 3 || kind == 5 || kind == 6 || kind == 7 || kind == 11)
        && !(listened && (kind == 1 || kind == 4 || kind == 8 || kind == 9) && IsDefined(listen) && listen.Takes(line))
        && !this.IsStandIn(TandemStory.LineValue(line.id));
      let speaker = 0u;
      if shared {
        if IsDefined(line.speaker) && IsDefined(player) && line.speaker.GetEntityID() == player.GetEntityID() {
          speaker = this.m_story.SenderId();
        }
        this.NoteTalk(line, kind, speaker, player);
        let alone = speaker != 0u && kind != 2 && !TandemDialogue.InTalk(this.m_now, this.m_talkAt);
        TandemStory.SendLine(TandemStory.LineValue(line.id), kind, (line.isPersistent ? 2 : 0) + (alone ? 4 : 0), line.duration, speaker, line.speakerName, line.text);
        TandemNative.Log(s"subtitle: sent (type \(kind)\(alone ? ", our V alone" : ""))");
        // Its voice (scene replay): after the subtitle, so a guest has the
        // text when the voice starts. (Not the solo recorder's: no replay.)
        if this.m_story.IsHostInSession() && !alone {
          this.m_story.Scenes().HostLine(TandemStory.LineValue(line.id), kind, line.speaker, speaker, line.duration);
        }
      }
    }
  }

  protected cb func OnHideLine(value: Variant) -> Bool {
    if !this.m_story.SendsStory() {
      return false;
    }
    let ids = FromVariant<array<CRUID>>(value);
    let replay = this.m_story.IsHostInSession();
    for id in ids {
      TandemStory.SendLine(TandemStory.LineValue(id), 0, 1, 0.0, 0u, "", "");
      if replay {
        this.m_story.Scenes().HostLineHidden(TandemStory.LineValue(id));
      }
    }
  }

  protected cb func OnHubs(value: Variant) -> Bool {
    TandemNative.HookRan(n"Dialogue.TandemDialogue.OnHubs");
    this.m_hubs = FromVariant<DialogChoiceHubs>(value);
    this.SendActiveHub();
  }

  protected cb func OnActiveHub(id: Int32) -> Bool {
    TandemNative.HookRan(n"Dialogue.TandemDialogue.OnActiveHub");
    this.m_activeHub = id;
    this.SendActiveHub();
  }

  protected cb func OnSelected(index: Int32) -> Bool {
    if this.m_story.SendsStory() && this.m_sentOpen {
      TandemStory.SendCursor(this.m_sentHub, index, 0);
    }
  }

  protected cb func OnAttempted(value: Variant) -> Bool {
    let choice = FromVariant<InteractionAttemptedChoice>(value);
    if this.m_story.SendsStory() && this.m_sentOpen && choice.isSuccess
      && Equals(choice.visualizerType, EVisualizerType.Dialog) {
      TandemStory.SendCursor(this.m_sentHub, choice.choiceIdx, 2);
      TandemNative.Log(s"choice: we picked \(choice.choiceIdx)");
    }
  }

  // Only the active hub counts (not hubs of NPCs we walk past).
  private func SendActiveHub() -> Void {
    if !this.m_story.SendsStory() {
      return;
    }
    for hub in this.m_hubs.choiceHubs {
      if hub.id == this.m_activeHub && ArraySize(hub.choices) > 0 {
        let texts: array<String>;
        let types: array<Int32>;
        // A timed hub (the game's own timer): its length and the share run,
        // for the guests' timer to run with ours.
        let timed = 0.0;
        let progress = 0.0;
        if IsDefined(hub.timeProvider) {
          timed = hub.timeProvider.GetDuration();
          progress = hub.timeProvider.GetCurrentProgress();
        }
        let alone = !hub.isPhoneLockActive && !TandemDialogue.InTalk(this.m_now, this.m_talkAt);
        let key = s"\(hub.id) \(hub.title) \(timed > 0.0) \(alone)";
        for choice in hub.choices {
          let bits = 0;
          let t = 0;
          let bit = 1;
          while t < 16 {
            if ChoiceTypeWrapper.IsType(choice.type, IntEnum<gameinteractionsChoiceType>(t)) {
              bits += bit;
            }
            bit *= 2;
            t += 1;
          }
          ArrayPush(texts, choice.localizedName);
          ArrayPush(types, bits);
          key += s"|\(choice.localizedName)/\(bits)";
        }
        if this.m_sentOpen && Equals(key, this.m_sentKey) {
          return;
        }
        TandemStory.SendHub(hub.id, (hub.isPhoneLockActive ? 1 : 0) + (alone ? 2 : 0), hub.title, texts, types, timed, progress);
        TandemNative.Log(s"choice: our hub \(hub.id) sent (\(ArraySize(texts)) options\(timed > 0.0 ? s", timed \(timed) s" : "")\(alone ? ", our V alone" : ""))");
        TandemDialogue.SayRepeat(s"our hub \(hub.id)", texts);
        this.m_sentOpen = true;
        this.m_sentHub = hub.id;
        this.m_sentKey = key;
        this.m_sentTexts = texts;
        // The guests' cursors were on the hub before; ours goes on theirs.
        this.ClearMarks();
        TandemStory.SendCursor(hub.id, this.Board(false).GetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex), 0);
        return;
      }
    }
    if this.m_sentOpen {
      if this.m_testHub && this.m_sentHub == 4242 {
        return; // (test) held: off the board, the choice widget still draws it
      }
      let none: array<String>;
      let noTypes: array<Int32>;
      TandemStory.SendHub(this.m_sentHub, 0, "", none, noTypes, 0.0, 0.0);
      TandemNative.Log("choice: our hub closed");
      this.m_sentOpen = false;
      this.m_sentKey = "";
      this.ClearMarks();
    }
  }

  // ---- either: cursors ----

  // A cursor moved (0), a suggestion (1), the host's pick (2). Another
  // player's cursor on our hub is marked there at once; a suggestion the
  // host cannot see on its hub (not on screen: a menu, the HUD hidden) is
  // its on-screen notice.
  private func OnCursor(event: TandemStoryEvent) -> Void {
    if this.m_story.IsHostInSession() {
      if !this.m_sentOpen || event.extra != this.m_sentHub || event.index < 0 || event.index >= ArraySize(this.m_sentTexts) || event.state > 1 {
        return;
      }
      this.SetMark(event.player, event.index, event.state);
      let marked = this.DrawMarks();
      if event.state == 1 {
        if !marked && this.m_marksCode == 2 {
          this.m_suggestPlayer = event.player;
          this.m_suggestIndex = event.index;
          this.m_suggestSince = this.m_now;
          return;
        }
        this.Suggested(event.player, event.index, marked);
      }
      return;
    }
    if event.player == this.m_story.HostPlayer() && event.state == 2 {
      TandemNative.Log(s"choice: the host picked \(event.index)");
      this.m_pendingCount = 0;
      this.CloseHub();
      return;
    }
    if event.player != this.m_story.You() && event.state <= 1 && event.extra == this.m_pendingHub && event.index >= 0 {
      this.SetMark(event.player, event.index, event.state);
      this.DrawMarks();
    }
  }

  // A suggestion said: marked on our hub, else its notice.
  private func Suggested(player: Uint32, index: Int32, marked: Bool) -> Void {
    if !marked && index >= 0 && index < ArraySize(this.m_sentTexts) {
      this.m_story.Notice("Dialogue-Suggests", this.m_story.NameOf(player), this.m_sentTexts[index]);
    }
    TandemNative.Log(s"choice: player \(player) suggests \(index)\(marked ? " (marked on the hub)" : " (the notice: our hub is not on screen)")");
  }

  // A suggestion waiting for our hub's options (ten times a second): marked
  // once they are drawn; the notice if the hub went off screen or they did
  // not come within a second.
  private func SuggestWaits() -> Void {
    if this.m_suggestPlayer == 0u {
      return;
    }
    let player = this.m_suggestPlayer;
    if this.m_marksOnScreen {
      this.m_suggestPlayer = 0u;
      this.Suggested(player, this.m_suggestIndex, true);
    } else if this.m_marksCode != 2 || this.m_now - this.m_suggestSince > 1.0 {
      this.m_suggestPlayer = 0u;
      this.Suggested(player, this.m_suggestIndex, false);
    }
  }

  // ---- either: the others' markers on our hub ----

  private func SetMark(player: Uint32, index: Int32, kind: Int32) -> Void {
    let i = ArrayFindFirst(this.m_markPlayers, player);
    if i < 0 {
      ArrayPush(this.m_markPlayers, player);
      ArrayPush(this.m_markIndexes, index);
      ArrayPush(this.m_markKinds, kind);
      return;
    }
    // A hover after a suggestion on the same option keeps the suggestion.
    if kind == 0 && this.m_markIndexes[i] == index && this.m_markKinds[i] == 1 {
      return;
    }
    this.m_markIndexes[i] = index;
    this.m_markKinds[i] = kind;
  }

  private func ClearMarks() -> Void {
    ArrayClear(this.m_markPlayers);
    ArrayClear(this.m_markIndexes);
    ArrayClear(this.m_markKinds);
    this.m_suggestPlayer = 0u;
    this.DrawMarks();
  }

  // Ten times a second (Story.reds Tick): the markers follow the choice
  // widgets (a hub redrawn spawns new option widgets, without ours).
  public func Tick(now: Float) -> Void {
    this.m_now = now;
    this.LeaveLines();
    this.EndLines();
    this.FollowHub();
    this.ApplyHold();
    if ArraySize(this.m_markPlayers) > 0 || StrLen(this.m_marksKey) > 0 {
      this.DrawMarks();
    }
    this.SuggestWaits();
    // Our held hub, else the marks wanted on our hub: what keeps them off.
    let why = 0;
    if this.m_holds {
      why = this.m_holdWhy;
    } else {
      if ArraySize(this.m_markPlayers) > 0 && this.OurHub() >= 0 {
        why = this.m_marksCode;
      }
    }
    this.DrawWatch(why);
  }

  // script logic: the clock of one widget answer; the verdict is core's
  // (story::ChoiceDrawFailed).
  // A hub of ours or its marks the game's choice widget leaves undrawn past
  // the grace, for a reason of ours: registered once per hub (fallback
  // `choice widget`), its reason said in the log as before.
  private func DrawWatch(why: Int32) -> Void {
    if why == 0 {
      this.m_drawFailSince = -1.0;
      return;
    }
    if this.m_drawFailSince < 0.0 || this.m_now < this.m_drawFailSince {
      this.m_drawFailSince = this.m_now;
      return;
    }
    let hub = this.m_holds ? this.m_held.id : this.OurHub();
    if hub != this.m_drawFailSaid && TandemStory.ChoiceDrawFailed(why, this.m_now - this.m_drawFailSince) {
      this.m_drawFailSaid = hub;
      TandemDegraded.Fallback("choice widget", s"hub \(hub): \(why < 0 ? "no choice widget on the HUD layer" : TandemDialogue.WhyNot(why))");
    }
  }

  // A hub of ours on the game's choice widget until Unhold: the widget
  // draws it whatever the board says (dialogWidgetGameController.TandemHold).
  private func Hold(data: ListChoiceHubData) -> Void {
    this.m_held = data;
    this.m_holds = true;
    this.m_holdDirty = true;
    this.m_holdSaid = 0;
    this.ApplyHold();
  }

  private func Unhold() -> Void {
    if !this.m_holds {
      return;
    }
    this.m_holds = false;
    if IsDefined(this.m_widget) {
      this.m_widget.TandemRelease();
    }
  }

  // The choice widget draws a hub of ours (a host's hub on a guest, a call's
  // choices, the test's): the board does not say it, the game takes a hub it
  // did not make off it a frame later.
  public func HoldsHub() -> Bool {
    return this.m_holds;
  }

  // (test) That hub, as the choice widget draws it now, every option with it
  // (`test query choices`): false when it does not.
  public func DrawnHub(out hub: ListChoiceHubData) -> Bool {
    if !this.m_holds || !IsDefined(this.m_widget) || !this.m_widget.TandemHeldDrawn(this.m_held.id, -1) {
      return false;
    }
    hub = this.m_held;
    return true;
  }

  // On the tick: again when the widget is a new one (the HUD built again),
  // lost our hub, lacks an option of it (the game spawns one per update) or
  // has another cursor than ours.
  // script logic: each test reads the game's choice widget (held, shown, its
  // cursor, its spawned options): engine state, nothing for core to decide.
  private func ApplyHold() -> Void {
    if !this.m_holds {
      return;
    }
    let widget = this.Widget();
    if !IsDefined(widget) {
      this.m_holdWhy = -1;
      if this.m_holdSaid != 1 {
        this.m_holdSaid = 1;
        TandemNative.Log(s"choice: hub \(this.m_held.id) not drawn yet: no choice widget on the HUD layer");
      }
      return;
    }
    // The widget has one cursor, the active hub's: while the game's own hub
    // is active (our V's own conversation, a vendor's talk) it is that hub's,
    // and ours forced on it moved the highlight off the option the game
    // would pick (read offline 2026-12-15). Ours is drawn inactive then.
    let selected = this.GameHubActive() ? -1 : (this.m_shown ? this.m_cursor : (this.m_call ? this.m_callCursor : -1));
    // A call's (phone-style) hub: held and shown is drawn (TandemHolding);
    // a stand-in's: every option spawned too.
    let call = this.m_call && !this.m_shown;
    let drawn = call ? widget.TandemHolding(this.m_held.id, selected) : widget.TandemHeldDrawn(this.m_held.id, selected);
    if this.m_holdDirty || !drawn {
      widget.TandemHold(this.m_held, selected);
      this.m_holdDirty = false;
      drawn = call ? widget.TandemHolding(this.m_held.id, selected) : widget.TandemHeldDrawn(this.m_held.id, selected);
    }
    this.m_holdWhy = drawn ? 0 : widget.TandemWhy(this.m_held.id);
    // The host's timer on our stand-in, on the game's own bar (once per
    // drawn hub: a redrawn hub widget gets it again).
    if drawn && !call && this.m_timedSeconds > 0.0 && this.m_now < this.m_timedEndsAt {
      // steps: a bar's share of a timer of seconds
      widget.TandemTimer(this.m_held.id, this.m_timedSeconds, 1.0 - (this.m_timedEndsAt - this.m_now) / this.m_timedSeconds);
    }
    if drawn && this.m_holdSaid != 2 {
      this.m_holdSaid = 2;
      TandemNative.Log(s"choice: hub \(this.m_held.id) drawn by the game's choice widget (\(ArraySize(this.m_held.choices)) options)");
    }
  }

  // Our hub, by the id the choice widget knows it by (-1: none shown).
  private func OurHub() -> Int32 {
    if this.m_story.IsHostInSession() {
      return this.m_sentOpen ? this.m_sentHub : -1;
    }
    return this.m_shown ? this.StandIn(this.m_shownHub) : -1;
  }

  // True: drawn on our hub, on screen.
  private func DrawMarks() -> Bool {
    let hub = this.OurHub();
    let indexes: array<Int32>;
    let labels: array<String>;
    let key = "";
    let i = 0;
    while hub >= 0 && i < ArraySize(this.m_markPlayers) {
      let player = this.m_markPlayers[i];
      if TandemSync.InSession(player) {
        let name = this.m_story.NameOf(player);
        let suggests = this.m_markKinds[i] == 1;
        ArrayPush(indexes, this.m_markIndexes[i]);
        ArrayPush(labels, suggests ? TandemText.F("Dialogue-MarkSuggests", name) : name);
        if StrLen(key) > 0 {
          key += ", ";
        }
        key += s"\(name) on \(this.m_markIndexes[i])\(suggests ? " (suggests)" : "")";
      }
      i += 1;
    }
    if StrLen(key) > 0 {
      key = s"hub \(hub): \(key)";
    }
    let widget = this.Widget();
    if !IsDefined(widget) {
      this.m_marksCode = -1;
      this.m_marksOnScreen = false;
      this.MarksWhy(key, "no choice widget on the HUD layer");
      return false;
    }
    let why = widget.TandemMarks(hub, indexes, labels);
    this.m_marksCode = why;
    let shown = why == 0;
    if !Equals(key, this.m_marksKey) && (shown || StrLen(key) == 0) {
      TandemNative.Log(StrLen(key) > 0 ? s"choice: marks on \(key)" : "choice: marks cleared");
      this.m_marksKey = key;
    }
    if shown {
      this.m_marksWhy = "";
    } else {
      this.MarksWhy(key, TandemDialogue.WhyNot(why));
    }
    this.m_marksOnScreen = shown && StrLen(key) > 0;
    return this.m_marksOnScreen;
  }

  // Marks that wait (asked again ten times a second): why, said once per
  // reason.
  private func MarksWhy(key: String, why: String) -> Void {
    if StrLen(key) == 0 || Equals(why, this.m_marksWhy) {
      return;
    }
    this.m_marksWhy = why;
    TandemNative.Log(s"choice: marks not drawn on \(key): \(why)");
  }

  // dialogWidgetGameController.TandemMarks' answers.
  private static func WhyNot(why: Int32) -> String {
    switch why {
      case 1:
        return "the choice widget draws no hub of that id";
      case 2:
        return "the hub's options are not spawned yet";
      case 3:
        return "the hub's own widget is hidden";
      case 4:
        return "the choice widget is hidden";
      default:
        return "drawn";
    }
  }

  // The game's choice widget on the HUD layer (Codeware's controllers),
  // looked for again at most once a second while it is missing.
  private func Widget() -> wref<dialogWidgetGameController> {
    if IsDefined(this.m_widget) {
      return this.m_widget;
    }
    let now = this.m_now;
    if this.m_widgetScannedAt > 0.0 && now >= this.m_widgetScannedAt && now - this.m_widgetScannedAt < 1.0 {
      return null;
    }
    this.m_widgetScannedAt = now;
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if !IsDefined(layer) {
      return null;
    }
    for controller in layer.GetGameControllers() {
      let widget = controller as dialogWidgetGameController;
      if IsDefined(widget) {
        this.m_widget = widget;
        TandemNative.Log("choice: the game's choice widget found");
        return widget;
      }
    }
    return null;
  }

  // ---- guest ----

  private func OnHostLine(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsGuest() {
      return;
    }
    let board = this.Board(true);
    if !this.m_ownListening {
      this.m_cbOwn = board.RegisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this, n"OnOwnLine");
      this.m_ownListening = true;
    }
    this.NoteCallLine(event);
    if (event.flags & 1) != 0 {
      if ArrayContains(this.m_lines, event.line) {
        ArrayRemove(this.m_lines, event.line);
        let ids: array<CRUID>;
        ArrayPush(ids, TandemStory.LineId(TandemStory.StandInLine(event.line)));
        board.SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant(ids), true);
      }
      return;
    }
    // Our game shows this line itself (its voice plays here): once is enough.
    if ArrayContains(this.m_native, event.line) {
      TandemNative.Log("subtitle: not shown twice (the game shows it itself)");
      return;
    }
    // A call's lines: to who is in the host's call (Phone.reds Listens),
    // or beside it. The rest as alone: whoever stands by, whatever the host is
    // on (the user, 2027-01-01), never from the host's private scene.
    if event.index != 2 && this.m_story.HostBusy() {
      return;
    }
    // The host's V by itself: for who looks through its eyes.
    if (event.flags & 4) != 0 && !this.m_story.WatchesHost() {
      return;
    }
    if !this.Heard(event.index == 2, event.player != 0u) {
      return;
    }
    let line: scnDialogLineData;
    // Under an id of our own: a line our game shows itself has the real one.
    let standIn = TandemStory.StandInLine(event.line);
    line.id = TandemStory.LineId(standIn);
    ArrayPush(this.m_standIns, standIn);
    if ArraySize(this.m_standIns) > 64 {
      ArrayErase(this.m_standIns, 0);
    }
    line.text = event.text;
    line.speakerName = event.name;
    line.duration = event.duration;
    line.isPersistent = (event.flags & 2) != 0;
    line.type = IntEnum<scnDialogLineType>(event.index);
    if event.player != 0u {
      line.speaker = this.m_story.PuppetOf(event.player);
    }
    if !IsDefined(line.speaker) && event.index == 1 {
      line.type = scnDialogLineType.OwnerlessRegular;
    }
    let lines: array<scnDialogLineData>;
    ArrayPush(lines, line);
    board.SetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, ToVariant(lines), true);
    ArrayPush(this.m_lines, event.line);
    if !line.isPersistent {
      this.EndsIn(event.line, event.duration > 0.0 ? event.duration + 3.0 : 12.0);
    }
    if ArraySize(this.m_lines) > 64 {
      ArrayErase(this.m_lines, 0);
    }
    TandemNative.Log("subtitle: shown");
  }

  // Whether a line of the host's story is for us. Watching the host's moment, we
  // are where its camera is. On a call we listen to, the host's V's own lines are
  // part of it; on one we do not, what a V says in it is heard beside that V.
  private func Heard(ofCall: Bool, ofV: Bool) -> Bool {
    if this.m_story.WatchesHost() && !(ofCall && this.m_story.LeftHostCall()) || (ofCall || ofV) && this.m_story.InHostCall() {
      return true;
    }
    let metres = this.m_story.DistanceToHost();
    return (!ofCall || ofV) && metres >= 0.0 && metres <= TandemDialogue.HeardMetres();
  }

  // Said again, over, or its time run out.
  private func DropCallLines(line: Uint64) -> Void {
    let i = ArraySize(this.m_callLines) - 1;
    while i >= 0 {
      if this.m_callLines[i].line == line || this.m_now - this.m_callAt[i] > this.m_callLines[i].duration {
        ArrayErase(this.m_callLines, i);
        ArrayErase(this.m_callAt, i);
      }
      i -= 1;
    }
  }

  private func NoteCallLine(event: TandemStoryEvent) -> Void {
    this.DropCallLines(event.line);
    if (event.flags & 1) == 0 && (event.index == 2 || event.player != 0u) && ArraySize(this.m_callLines) < 8 {
      let line = event;
      if (event.flags & 2) != 0 {
        line.duration = 3600.0; // it stays until the host's goes
      }
      ArrayPush(this.m_callLines, line);
      ArrayPush(this.m_callAt, this.m_now);
    }
  }

  // We came into the host's call, or went out of it. In: the lines being said
  // now, for what is left of them, nothing said before; its open choice comes by
  // itself (HubStep). Out: its lines go (not what the host's V says beside us),
  // and its choice.
  public func CallTurned(on: Bool) -> Void {
    if on {
      let lines = this.m_callLines;
      let at = this.m_callAt;
      let i = 0;
      while i < ArraySize(lines) {
        let line = lines[i];
        line.duration -= this.m_now - at[i];
        if line.duration > 0.3 && !ArrayContains(this.m_lines, line.line) {
          this.OnHostLine(line);
        }
        i += 1;
      }
      return;
    }
    for line in this.m_callLines {
      if !this.Heard(line.index == 2, line.player != 0u) {
        this.HideListened(line.line);
      }
    }
    if this.HubStep() == 2 {
      this.CloseHub();
    }
  }

  // How far a talk is read, and its choices seen, from who speaks: one that
  // stands with them (the user, 2027-01-02: less invasive; 15 m before, 25 m
  // first). Gone, its voice too, 4 m further.
  public static func HeardMetres() -> Float {
    return 8.0;
  }

  private func EndsIn(line: Uint64, seconds: Float) -> Void {
    ArrayPush(this.m_endIds, line);
    ArrayPush(this.m_endAt, this.m_now + seconds);
  }

  // Lines whose end never came. (Ended already: HideListened does nothing.)
  private func EndLines() -> Void {
    let i = ArraySize(this.m_endIds) - 1;
    while i >= 0 {
      if this.m_now >= this.m_endAt[i] {
        let line = this.m_endIds[i];
        ArrayErase(this.m_endIds, i);
        ArrayErase(this.m_endAt, i);
        this.HideListened(line);
      }
      i -= 1;
    }
  }

  // Walked off in the middle of a line: it goes, as the talk does.
  private func LeaveLines() -> Void {
    if ArraySize(this.m_lines) == 0 || !IsDefined(this.m_story) || this.m_story.InHostCall() || this.m_story.WatchesHost() || this.m_story.DistanceToHost() <= TandemDialogue.HeardMetres() + 4.0 {
      return;
    }
    let ids: array<CRUID>;
    for line in this.m_lines {
      ArrayPush(ids, TandemStory.LineId(TandemStory.StandInLine(line)));
    }
    ArrayClear(this.m_lines);
    this.Board(true).SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant(ids), true);
    TandemNative.Log("subtitle: we walked off: gone");
  }

  // A stand-in id of ours (a line another game sent us).
  public func IsStandIn(id: Uint64) -> Bool {
    return ArrayContains(this.m_standIns, id);
  }

  // Listen in (Listen.reds, scene-replay.md §14): a line of another
  // player's conversation, shown once under a stand-in id: a line our game
  // shows itself under its real id (its voice plays here) wins, as for the
  // host's lines. `length`: its seconds; `speaker`: our copy of who says it.
  public func ShowListened(line: Uint64, type: Int32, length: Float, name: String, text: String, speaker: ref<GameObject>) -> Void {
    let board = this.Board(true);
    if !this.m_ownListening {
      this.m_cbOwn = board.RegisterListenerVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, this, n"OnOwnLine");
      this.m_ownListening = true;
    }
    if ArrayContains(this.m_native, line) || ArrayContains(this.m_lines, line) {
      TandemNative.Log("subtitle: not shown twice (the game shows it itself)");
      return;
    }
    let data: scnDialogLineData;
    let standIn = TandemStory.StandInLine(line);
    data.id = TandemStory.LineId(standIn);
    data.text = text;
    data.speakerName = name;
    data.duration = length;
    data.type = IntEnum<scnDialogLineType>(type);
    data.speaker = speaker;
    if !IsDefined(speaker) && type == 1 {
      data.type = scnDialogLineType.OwnerlessRegular;
    }
    ArrayPush(this.m_standIns, standIn);
    if ArraySize(this.m_standIns) > 64 {
      ArrayErase(this.m_standIns, 0);
    }
    ArrayPush(this.m_lines, line);
    this.EndsIn(line, MaxF(length, 2.0) + 1.0);
    if ArraySize(this.m_lines) > 64 {
      ArrayErase(this.m_lines, 0);
    }
    let lines: array<scnDialogLineData>;
    ArrayPush(lines, data);
    board.SetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, ToVariant(lines), true);
    TandemNative.Log("subtitle: shown (listening in)");
  }

  public func HideListened(line: Uint64) -> Void {
    if !ArrayContains(this.m_lines, line) {
      return;
    }
    ArrayRemove(this.m_lines, line);
    let ids: array<CRUID>;
    ArrayPush(ids, TandemStory.LineId(TandemStory.StandInLine(line)));
    this.Board(true).SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant(ids), true);
  }

  // An overheard line (a bark, a chatter) on our board said by a proxy: the
  // game's own, by that proxy's voice playing here (npcs.md, "Voices"),
  // logged with the game's setting for such subtitles. Only reads.
  private func ProbeOverheard(line: scnDialogLineData) -> Void {
    let kind: Int32 = EnumInt(line.type);
    if !(kind == 4 || kind == 8) || !IsDefined(line.speaker) {
      return;
    }
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let npc = IsDefined(npcs) ? npcs.NpcOfProxy(line.speaker.GetEntityID()) : 0u;
    if npc == 0u {
      return;
    }
    let setting = GameInstance.GetSettingsSystem(this.m_game).GetVar(n"/accessibility/subtitles", n"Overheads") as ConfigVarBool;
    let on = IsDefined(setting) ? (setting.GetValue() ? "on" : "off") : "unknown";
    TandemNative.LogDebug(s"subtitle: an overheard line of npc \(npc)'s proxy, the game's own (type \(kind), overheard subtitles \(on))");
  }

  // Our own subtitle board: a line another game sent us (the host's, or a
  // conversation's we listen in on) that our game now shows itself, under
  // its real id (in our language: the better one). Ours goes; no line is
  // ever on screen twice. An overheard line (a bark, a chatter) of a proxy
  // is the game's own, by its voice playing here (npcs.md, "Voices"):
  // logged, with the game's setting for them.
  protected cb func OnOwnLine(value: Variant) -> Bool {
    TandemNative.HookRan(n"Dialogue.TandemDialogue.OnOwnLine");
    if !this.m_story.InSession() {
      return false;
    }
    let lines = FromVariant<array<scnDialogLineData>>(value);
    for line in lines {
      let id = TandemStory.LineValue(line.id);
      this.ProbeOverheard(line);
      if ArrayContains(this.m_lines, id) {
        ArrayRemove(this.m_lines, id);
        let ids: array<CRUID>;
        ArrayPush(ids, TandemStory.LineId(TandemStory.StandInLine(id)));
        this.Board(true).SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant(ids), true);
        ArrayPush(this.m_native, id);
        if ArraySize(this.m_native) > 64 {
          ArrayErase(this.m_native, 0);
        }
        TandemNative.Log("subtitle: the game shows it itself: ours hidden");
      }
    }
  }

  private func OnHostHub(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsGuest() {
      return;
    }
    if event.extra != this.m_pendingHub || event.index == 0 {
      this.ClearMarks();
    }
    this.m_pendingHub = event.extra;
    this.m_pendingCount = event.index;
    this.m_pendingFlags = event.flags;
    this.m_pendingTitle = event.name;
    this.m_pendingTimed = event.duration;
    this.m_pendingProgress = event.x;
    this.m_pendingAt = this.m_now;
    ArrayClear(this.m_pendingTexts);
    ArrayClear(this.m_pendingTypes);
    if event.index == 0 {
      this.CloseHub();
    }
  }

  private func OnHostOption(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsGuest() || event.extra != this.m_pendingHub {
      return;
    }
    ArrayPush(this.m_pendingTexts, event.text);
    ArrayPush(this.m_pendingTypes, event.flags);
    if ArraySize(this.m_pendingTexts) == this.m_pendingCount {
      this.PresentHub();
    }
  }

  // A stand-in hub of our own (the fork's idea, with an id no game uses).
  private func StandIn(hub: Int32) -> Int32 {
    return 7700000 + (hub % 100000);
  }

  // A call's hub (the game's phone lock) is for who listens to the host's calls;
  // the rest, within earshot.
  // In the host's eyes, all but the choice of a call we hung up on (1: a call's).
  private func HubOfACall() -> Bool {
    return this.m_story.InHostCall() || this.m_story.WatchesHost() && !((this.m_pendingFlags & 1) != 0 && this.m_story.LeftHostCall());
  }

  // The host's open hub is ours to see where our V stands now: within 8 m of
  // the host (12 to leave; its body gone for a moment changes nothing), and
  // no private scene of its.
  private func HubHere() -> Bool {
    if this.HubOfACall() {
      return true;
    }
    if this.m_story.HostBusy() || (this.m_pendingFlags & 3) != 0 || this.OfAnObject() {
      return false;
    }
    let distance = this.m_story.DistanceToHost();
    if distance < 0.0 {
      return this.m_shown;
    }
    return distance <= TandemDialogue.HeardMetres() + (this.m_shown ? 4.0 : 0.0);
  }

  // What the host's open hub waits for as our V moves (ten times a second):
  // 1 shown, we came to it (the host waits at a choice for whoever is on the
  // way, or our join found it open); 2 closed, we walked off; 0 nothing.
  // Until 2026-12-26 it was asked once, as the hub opened.
  public func HubStep() -> Int32 {
    if !this.m_story.IsGuest() || this.m_pendingCount == 0 || ArraySize(this.m_pendingTexts) != this.m_pendingCount {
      return 0;
    }
    let here = this.HubHere();
    if Equals(here, this.m_shown) {
      return 0;
    }
    return here ? 1 : 2;
  }

  // A mirror's, a shower's: every option an act in brackets, nobody to talk to.
  // The host's own business, as what it picks there (the user, 2027-01-01).
  private func OfAnObject() -> Bool {
    for text in this.m_pendingTexts {
      if !TandemDialogue.IsAct(text) {
        return false;
      }
    }
    return ArraySize(this.m_pendingTexts) > 0;
  }

  // "[Smile.]": something done, not said.
  public static func IsAct(text: String) -> Bool {
    return StrBeginsWith(text, "[") && StrEndsWith(text, "]");
  }

  private func FollowHub() -> Void {
    let step = this.HubStep();
    if step == 1 {
      this.PresentHub();
    } else if step == 2 {
      TandemNative.Log("choice: we left the host's choice");
      this.CloseHub();
    }
  }

  // script logic: builds the game's hub data from the host's (option types
  // bit by bit) and writes it where the game reads it; no rule of its own.
  private func PresentHub() -> Void {
    let phoneLock = this.HubOfACall();
    if !this.HubHere() {
      TandemNative.Log(s"choice: hub not shown (\(this.m_story.HostBusy() ? "the host's private scene" : "too far from the host"))");
      // The host's hub before this one, still held, is not the host's any
      // more: its options stayed up until the host picked or closed.
      this.CloseHub();
      return;
    }
    let data: ListChoiceHubData;
    data.id = this.StandIn(this.m_pendingHub);
    data.activityState = EVisualizerActivityState.Active;
    data.isPhoneLockActive = phoneLock;
    data.title = this.m_pendingTitle;
    let i = 0;
    while i < ArraySize(this.m_pendingTexts) {
      let choice: ListChoiceData;
      choice.localizedName = this.m_pendingTexts[i];
      choice.inputActionName = n"ChoiceApply";
      let t = 0;
      let bits = this.m_pendingTypes[i];
      while t < 16 {
        if (bits & 1) != 0 {
          ChoiceTypeWrapper.SetType(choice.type, IntEnum<gameinteractionsChoiceType>(t));
        }
        bits = bits / 2;
        t += 1;
      }
      ArrayPush(data.choices, choice);
      i += 1;
    }
    this.m_cursor = 0;
    // The host's timer, run here from the share it had run (the game's own
    // timer bar, drawn on the tick once the hub is: TandemTimer).
    this.m_timedSeconds = this.m_pendingTimed > 0.0 && this.m_pendingProgress < 1.0 ? this.m_pendingTimed : 0.0;
    this.m_timedEndsAt = this.m_pendingAt + (1.0 - this.m_pendingProgress) * this.m_timedSeconds;
    // The board is the game's own while one of its hubs is active (our V's
    // own conversation, a vendor's talk): ours written over it took the
    // game's options off and made ours the active one, for a frame at least.
    // Then ours is on the widget alone (the hold, drawn inactive).
    if !this.GameHubActive() {
      let hubs: DialogChoiceHubs;
      ArrayPush(hubs.choiceHubs, data);
      let board = this.Board(false);
      let defs = GetAllBlackboardDefs().UIInteractions;
      board.SetVariant(defs.DialogChoiceHubs, ToVariant(hubs), true);
      board.SetInt(defs.ActiveChoiceHubID, data.id, true);
      board.SetInt(defs.SelectedIndex, 0, true);
    }
    // (A call's choices give way to the story's.)
    this.m_call = false;
    this.Listen(true);
    this.m_shown = true;
    this.m_shownHub = this.m_pendingHub;
    this.Hold(data);
    // (Our cursor is marked on the host's hub once we move it: where it starts
    // says nothing, and put our name on every first option, 2027-01-02.)
    TandemNative.Log(s"choice: hub shown (\(ArraySize(this.m_pendingTexts)) options)");
    TandemDialogue.SayRepeat("the hub shown", this.m_pendingTexts);
    let notes = this.m_story.GuestNotes();
    if IsDefined(notes) {
      notes.HostPicks();
    }
  }

  // A hub that holds one option twice is two plays of one conversation on
  // the talker's game (each play's choices joined in its hub: nine options
  // for five, listen-26 2026-12-23); said, for the listen scenarios.
  public static func SayRepeat(what: String, texts: array<String>) -> Void {
    let seen: array<String>;
    for text in texts {
      if ArrayContains(seen, text) {
        TandemNative.Log(s"choice: \(what) repeats an option (\(ArraySize(texts)) options): two plays of one conversation?");
        return;
      }
      ArrayPush(seen, text);
    }
  }

  private func CloseHub() -> Void {
    if !this.m_shown {
      return;
    }
    this.m_shown = false;
    // The board's hubs are the game's own while one of its hubs is active
    // (our V's own conversation, a vendor's talk): emptied, its options went
    // for a frame or more. Then ours is only on the widget (the hold).
    let gameHub = this.GameHubActive();
    this.ClearMarks();
    this.Unhold();
    if !gameHub {
      let hubs: DialogChoiceHubs;
      let board = this.Board(false);
      board.SetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs, ToVariant(hubs), true);
    }
    this.Listen(false);
    TandemNative.Log(s"choice: hub closed\(gameHub ? " (the board left to the game's own hub)" : "")");
  }

  private func Listen(on: Bool) -> Void {
    if Equals(on, this.m_listening) {
      return;
    }
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    this.m_listening = on;
    if on {
      player.RegisterInputListener(this, n"ChoiceScrollUp");
      player.RegisterInputListener(this, n"ChoiceScrollDown");
      player.RegisterInputListener(this, n"ChoiceApply");
    } else {
      player.UnregisterInputListener(this, n"ChoiceScrollUp");
      player.UnregisterInputListener(this, n"ChoiceScrollDown");
      player.UnregisterInputListener(this, n"ChoiceApply");
    }
  }

  // ---- a call's choices (Holocall.reds) ----

  // The options of a call with another player, on the game's own widget as
  // a holocall's (the phone's style), titled with their name; again with
  // other texts when what can be done changes. False: a story hub is up.
  public func ShowCallHub(id: Int32, title: String, texts: array<String>) -> Bool {
    if this.m_shown || this.m_testHub {
      return false;
    }
    let data: ListChoiceHubData;
    data.id = id;
    data.activityState = EVisualizerActivityState.Active;
    data.isPhoneLockActive = true;
    data.title = title;
    for text in texts {
      let choice: ListChoiceData;
      choice.localizedName = text;
      choice.inputActionName = n"ChoiceApply";
      ArrayPush(data.choices, choice);
    }
    if !this.m_call {
      this.m_callCursor = 0;
      this.m_callPick = -1;
      TandemNative.Log(s"choice: a call's choices shown (\(ArraySize(texts)) options)");
    }
    this.m_call = true;
    this.m_callTexts = texts;
    if this.m_callCursor >= ArraySize(texts) {
      this.m_callCursor = 0;
    }
    this.Listen(true);
    this.Hold(data);
    return true;
  }

  public func CloseCallHub() -> Void {
    if !this.m_call {
      return;
    }
    this.m_call = false;
    this.m_callPick = -1;
    if !this.m_shown {
      this.Unhold();
      this.Listen(false);
    }
    TandemNative.Log("choice: a call's choices closed");
  }

  public func CallHubShown() -> Bool {
    return this.m_call;
  }

  // A hub of the game's own is the active one, as the choice widget reads
  // it (TandemDecorate: a hub on the board, not ours, whose id is the
  // active hub's). Reads only (the input listener asks).
  private func GameHubActive() -> Bool {
    let board = this.Board(false);
    let active = board.GetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID);
    // Ours, whichever: the one held, a stand-in written before it
    // (StandIn: 7700000 on), a call's (TandemHolocall.HubId: 7790000 on).
    if active < 0 || active == this.m_held.id || (active >= 7700000 && active < 7800000) {
      return false;
    }
    let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
    if !IsDefined(value) {
      return false;
    }
    let hubs = FromVariant<DialogChoiceHubs>(value);
    let i = 0;
    while i < ArraySize(hubs.choiceHubs) {
      let hub = hubs.choiceHubs[i];
      if hub.id == active {
        return true;
      }
      i += 1;
    }
    return false;
  }

  // The option picked on the call's hub since the last ask (-1: none).
  public func TakeCallPick() -> Int32 {
    let pick = this.m_callPick;
    this.m_callPick = -1;
    return pick;
  }

  // (test) the call's hub drawn by the game's widget, our cursor on it.
  public func CallHubDrawn() -> Bool {
    let widget = this.Widget();
    return this.m_call && IsDefined(widget) && widget.TandemHolding(this.m_held.id, this.m_callCursor);
  }

  // (test) as the key on that option.
  public func PickCall(index: Int32) -> Void {
    if this.m_call && index >= 0 && index < ArraySize(this.m_callTexts) {
      this.m_callCursor = index;
      this.m_callPick = index;
    }
  }

  // Our own cursor on the stand-in hub; apply marks a suggestion.
  // script logic: the game's input listener read key by key (its names and
  // press types) onto the cursor of a hub we draw; no rule beyond that.
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Dialogue.TandemDialogue.OnAction");
    if this.m_call && !this.m_shown {
      // A call's choices: the cursor drawn on the next tick (ApplyHold), the
      // option picked acted on there (Holocall.reds).
      let options = ArraySize(this.m_callTexts);
      let key = ListenerAction.GetName(action);
      // The game's own hub is the active one (a story choice, a vendor's
      // talk): its keys are its own. The widget draws ours inactive then
      // (TandemDecorate); the key picked both, a trade asked or our V sent
      // to the partner in the middle of a dialogue (read offline, 2026-12-13).
      if options == 0 || this.GameHubActive() {
        return false;
      }
      if ListenerAction.IsButtonJustPressed(action) && (Equals(key, n"ChoiceScrollUp") || Equals(key, n"ChoiceScrollDown")) {
        this.m_callCursor = Equals(key, n"ChoiceScrollUp") ? (this.m_callCursor + options - 1) % options : (this.m_callCursor + 1) % options;
      } else if Equals(key, n"ChoiceApply") && Equals(ListenerAction.GetType(action), gameinputActionType.BUTTON_RELEASED) {
        this.m_callPick = this.m_callCursor;
      }
      return false;
    }
    if !this.m_shown {
      return false;
    }
    let name = ListenerAction.GetName(action);
    let count = ArraySize(this.m_pendingTexts);
    // The game's own hub active: its keys and the board's cursor are its own
    // (as for a call's choices above): ours moved the game's selection and
    // its apply sent the host a suggestion of ours.
    if count == 0 || this.GameHubActive() {
      return false;
    }
    if ListenerAction.IsButtonJustPressed(action) && (Equals(name, n"ChoiceScrollUp") || Equals(name, n"ChoiceScrollDown")) {
      this.m_cursor = Equals(name, n"ChoiceScrollUp") ? (this.m_cursor + count - 1) % count : (this.m_cursor + 1) % count;
      this.Board(false).SetInt(GetAllBlackboardDefs().UIInteractions.SelectedIndex, this.m_cursor, true);
      TandemStory.SendCursor(this.m_shownHub, this.m_cursor, 0);
    } else if Equals(name, n"ChoiceApply") && Equals(ListenerAction.GetType(action), gameinputActionType.BUTTON_RELEASED)
      && this.m_cursor >= 0 && this.m_cursor < count {
      TandemStory.SendCursor(this.m_shownHub, this.m_cursor, 1);
      this.m_story.Notice("Dialogue-Suggested", this.m_pendingTexts[this.m_cursor], this.m_story.NameOf(this.m_story.HostPlayer()));
      TandemNative.Log(s"choice: suggested \(this.m_cursor)");
    }
  }

  // Leaving: no hub or line of the host's stays on screen.
  public func Close() -> Void {
    this.m_pendingCount = 0;
    this.CloseCallHub();
    this.CloseHub();
    this.Unhold();
    if ArraySize(this.m_lines) > 0 {
      let ids: array<CRUID>;
      for line in this.m_lines {
        ArrayPush(ids, TandemStory.LineId(TandemStory.StandInLine(line)));
      }
      this.Board(true).SetVariant(GetAllBlackboardDefs().UIGameData.HideDialogLine, ToVariant(ids), true);
      ArrayClear(this.m_lines);
    }
  }

  // ---- test commands (story-host.sh): our own vanilla paths fire ----

  // (test) "test choice": the dialogue hubs on our board and a call up (its
  // quest holds the save until it ends: tools/game.sh test-reset presses
  // ChoiceApply until none), a menu open, each hub's options as the game
  // shows them (a scenario reads whether an option is offered:
  // pair-listen-vendor).
  public static func TestChoice(game: GameInstance) -> String {
    let count = 0;
    let texts = "";
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
    if IsDefined(board) {
      let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
      if IsDefined(value) {
        let hubs = FromVariant<DialogChoiceHubs>(value);
        count = ArraySize(hubs.choiceHubs);
        let i = 0;
        while i < count {
          let hub = hubs.choiceHubs[i];
          let j = 0;
          while j < ArraySize(hub.choices) {
            let choice = hub.choices[j];
            texts += s"\(StrLen(texts) > 0 ? " | " : ": ")\"\(choice.localizedName)\"";
            j += 1;
          }
          i += 1;
        }
      }
    }
    let call = false;
    let phone = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if IsDefined(phone) {
      let info = phone.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneCallInformation);
      if IsDefined(info) {
        let phase = FromVariant<PhoneCallInformation>(info);
        call = Equals(phase.callPhase, questPhoneCallPhase.IncomingCall) || Equals(phase.callPhase, questPhoneCallPhase.StartCall);
      }
    }
    // A menu over the game (a vendor's or a ripperdoc's an option opened):
    // the hubs stay on the board under it, and no pick reaches them.
    let menu = TandemDialogue.MenuOpen(game) ? ", a menu open" : "";
    return s"test choice: \(count) hub(s) up, \(call ? "a call up" : "no call")\(menu)\(texts)";
  }

  // A menu over the game (UI_System.IsInMenu): a vendor's, a ripperdoc's,
  // the pause menu. The world stands still under it.
  public static func MenuOpen(game: GameInstance) -> Bool {
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_System);
    return IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu);
  }

  // The dialogue hubs on our board as the game shows them, each one's title
  // and options (` "Poster": "Inspect"; …`, "" for none): a log line names
  // what holds our V (TestReset.Talk).
  public static func HubsText(game: GameInstance) -> String {
    let texts = "";
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return texts;
    }
    let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
    if !IsDefined(value) {
      return texts;
    }
    let hubs = FromVariant<DialogChoiceHubs>(value);
    let i = 0;
    while i < ArraySize(hubs.choiceHubs) {
      let hub = hubs.choiceHubs[i];
      texts += s"\(i > 0 ? ";" : "") \"\(hub.title)\"";
      let j = 0;
      while j < ArraySize(hub.choices) {
        let choice = hub.choices[j];
        texts += s"\(j > 0 ? " |" : ":") \"\(choice.localizedName)\"";
        j += 1;
      }
      i += 1;
    }
    return texts;
  }

  // How many dialogue hubs are on our board (UIInteractions.DialogChoiceHubs).
  public static func HubsUp(game: GameInstance) -> Int32 {
    let board = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UIInteractions);
    if !IsDefined(board) {
      return 0;
    }
    let value = board.GetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs);
    if !IsDefined(value) {
      return 0;
    }
    let hubs = FromVariant<DialogChoiceHubs>(value);
    return ArraySize(hubs.choiceHubs);
  }

  public func Command(command: String) -> Void {
    let player = GetPlayer(this.m_game);
    this.m_talkAt = MaxF(this.m_now, 0.001); // (test) what it shows is a conversation's
    if StrBeginsWith(command, "story line") {
      let line: scnDialogLineData;
      this.m_testLine += Cast<Uint64>(1);
      line.id = TandemStory.LineId(Cast<Uint64>(990000) + this.m_testLine);
      line.text = StrLen(command) > 11 ? StrAfterFirst(command, "story line ") : "Test line."; // text: test only
      line.type = scnDialogLineType.Regular;
      line.speaker = player;
      line.speakerName = "V"; // text: test only
      line.duration = 3.0;
      let lines: array<scnDialogLineData>;
      ArrayPush(lines, line);
      this.Board(true).SetVariant(GetAllBlackboardDefs().UIGameData.ShowDialogLine, ToVariant(lines), true);
      TandemNative.Log("story: test line shown");
    } else if Equals(command, "story hub off") {
      // (test reset) only a hub a test still holds.
      if this.m_testHub {
        this.Command("story hub close");
      }
    } else if Equals(command, "story hub close") {
      this.m_testHub = false;
      let gameHub = this.GameHubActive();
      this.Unhold();
      if !gameHub {
        let hubs: DialogChoiceHubs;
        let board = this.Board(false);
        board.SetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs, ToVariant(hubs), true);
        board.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, -1, true);
      }
      TandemNative.Log("story: test hub closed");
    } else if StrBeginsWith(command, "story hub") {
      this.m_testHub = true;
      this.ShowTestHub();
      TandemNative.Log("story: test hub shown");
    }
  }

  private func ShowTestHub() -> Void {
    let data: ListChoiceHubData;
    data.id = 4242;
    data.activityState = EVisualizerActivityState.Active;
    data.title = "Test"; // text: test only
    let yes: ListChoiceData;
    yes.localizedName = TandemText.Vanilla("UI-UserActions-Yes");
    yes.inputActionName = n"ChoiceApply";
    let no: ListChoiceData;
    no.localizedName = TandemText.Vanilla("UI-UserActions-No");
    no.inputActionName = n"ChoiceApply";
    ArrayPush(data.choices, yes);
    ArrayPush(data.choices, no);
    let hubs: DialogChoiceHubs;
    ArrayPush(hubs.choiceHubs, data);
    let board = this.Board(false);
    board.SetVariant(GetAllBlackboardDefs().UIInteractions.DialogChoiceHubs, ToVariant(hubs), true);
    board.SetInt(GetAllBlackboardDefs().UIInteractions.ActiveChoiceHubID, 4242, true);
    this.Hold(data);
  }
}

// ---- the game's choice widget draws our hub and the others' cursors ----
//
// (final.reds dialogWidgetGameController, :405469.) The widget draws m_data,
// its copy of the UIInteractions board's hubs, and shows its root only while
// that copy has a hub (InteractionUIBase.OnDialogsData sets m_AreDialogsOpen,
// OnInteractionsChanged ends in m_root.SetVisible(m_AreDialogsOpen)). Two of
// ours go into what it draws, never into the board:
// - a hub of ours (a guest's stand-in for the host's hub, the host's test
//   hub): the game's interaction system takes a hub it did not make off the
//   board a frame later (13 ms, dialogue-marks-host 2026-11-21), so the
//   widget keeps it itself, open and active (unless a hub of the game's is),
//   our cursor its own selection. The hold of 2026-11-21 put it among the
//   hubs but left m_AreDialogsOpen false: the redraw hid the root it had
//   just drawn our hub into (why no hub showed on either screen).
// - the other players' cursors: the game's own option tag (the box before
//   an option's text, as its lifepath and attribute tags: "[NAME] text",
//   DialogHubLogicController.UpdateDialogHubData splits it), "NAME suggests"
//   once they suggest it.
// Every redraw rebuilds what it draws from the board's copy (m_tandemRaw)
// and ours, so every draw path (a board update, a cursor move, the options'
// async spawn) draws them.

@addField(dialogWidgetGameController)
private let m_tandemRaw: DialogChoiceHubs;

@addField(dialogWidgetGameController)
private let m_tandemHolds: Bool;

@addField(dialogWidgetGameController)
private let m_tandemHeld: ListChoiceHubData;

@addField(dialogWidgetGameController)
private let m_tandemMarkHub: Int32;

@addField(dialogWidgetGameController)
private let m_tandemMarkIndexes: array<Int32>;

@addField(dialogWidgetGameController)
private let m_tandemMarkLabels: array<String>;

@addField(dialogWidgetGameController)
private let m_tandemMarksKey: String;

@addField(dialogWidgetGameController)
private let m_tandemDecorated: Bool;

// job thread safe: keeps the board's hubs in this widget's own field (after
// the wrapped copy), nothing else.
@wrapMethod(dialogWidgetGameController)
protected func UpdateDialogsData(const data: script_ref<DialogChoiceHubs>) -> Void {
  wrappedMethod(data);
  this.m_tandemRaw = this.m_data;
}

// job thread safe: reads and writes this widget's own fields only (what it
// draws: its hubs, its active hub, whether it is open), then the
// wrapped redraw; ours are given and taken back on the story tick
// (TandemHold, TandemRelease, TandemMarks).
@wrapMethod(dialogWidgetGameController)
protected func OnInteractionsChanged() -> Void {
  if this.m_tandemHolds || ArraySize(this.m_tandemMarkIndexes) > 0 || this.m_tandemDecorated {
    this.TandemDecorate();
  }
  wrappedMethod();
}

// What the widget draws: the board's hubs, ours held among them, the others'
// cursors as tags on the marked hub's options.
@addMethod(dialogWidgetGameController)
private final func TandemDecorate() -> Void {
  let hubs = this.m_tandemRaw;
  let other = false;
  let found = false;
  let i = 0;
  while i < ArraySize(hubs.choiceHubs) {
    let id = hubs.choiceHubs[i].id;
    if this.m_tandemHolds && id == this.m_tandemHeld.id {
      found = true;
    } else if id == this.m_activeHubID && id >= 0 {
      other = true;
    }
    i += 1;
  }
  if this.m_tandemHolds {
    if !found {
      ArrayPush(hubs.choiceHubs, this.m_tandemHeld);
    }
    if !other {
      this.m_activeHubID = this.m_tandemHeld.id;
    }
    this.m_AreDialogsOpen = true;
  } else {
    this.m_AreDialogsOpen = ArraySize(hubs.choiceHubs) > 0;
  }
  i = 0;
  while i < ArraySize(hubs.choiceHubs) && ArraySize(this.m_tandemMarkIndexes) > 0 {
    let hub = hubs.choiceHubs[i];
    if hub.id == this.m_tandemMarkHub {
      let choices: array<ListChoiceData>;
      let c = 0;
      for choice in hub.choices {
        let names = "";
        let k = 0;
        while k < ArraySize(this.m_tandemMarkIndexes) {
          if this.m_tandemMarkIndexes[k] == c {
            names += StrLen(names) > 0 ? " · " + this.m_tandemMarkLabels[k] : this.m_tandemMarkLabels[k];
          }
          k += 1;
        }
        let option = choice;
        if StrLen(names) > 0 {
          option.localizedName = TandemDialogueTag(choice, names);
        }
        ArrayPush(choices, option);
        c += 1;
      }
      hub.choices = choices;
      hubs.choiceHubs[i] = hub;
    }
    i += 1;
  }
  this.m_data = hubs;
  this.m_tandemDecorated = this.m_tandemHolds || ArraySize(this.m_tandemMarkIndexes) > 0;
}

// An option's text with `names` in the game's own tag before it (the tag it
// already has, a lifepath's or an attribute's, kept beside ours). A caption
// of tag parts leaves no "[" tag to the text: then after it.
public static func TandemDialogueTag(choice: ListChoiceData, names: String) -> String {
  let text = choice.localizedName;
  let tags = GetCaptionTagsFromArray(choice.captionParts.parts);
  if StrLen(tags) > 0 {
    return text + " · " + names;
  }
  if StrBeginsWith(text, "[") && StrContains(text, "]") {
    return "[" + names + " · " + StrAfterFirst(text, "[");
  }
  return "[" + names + "] " + text;
}

// Holds `data` (story tick only), our cursor on `selected` (-1: the
// board's), and draws it.
@addMethod(dialogWidgetGameController)
public final func TandemHold(data: ListChoiceHubData, selected: Int32) -> Void {
  this.m_tandemHeld = data;
  this.m_tandemHolds = true;
  if selected >= 0 {
    this.m_selectedIndex = selected;
  }
  this.OnInteractionsChanged();
}

// True: our hub `id` is drawn, open, with every option, our cursor on
// `selected`.
@addMethod(dialogWidgetGameController)
public final func TandemHeldDrawn(id: Int32, selected: Int32) -> Bool {
  if !this.m_tandemHolds || this.m_tandemHeld.id != id || (selected >= 0 && this.m_selectedIndex != selected) {
    return false;
  }
  if !this.TandemRootVisible() {
    return false;
  }
  for controller in this.m_hubControllers {
    if IsDefined(controller) && controller.GetId() == id {
      return controller.TandemOptions() == ArraySize(this.m_tandemHeld.choices);
    }
  }
  return false;
}

// True: the widget holds our hub `id` among what it draws, open, its root
// shown, our cursor on `selected` (-1: any). A call's phone-style hub is
// asked this, not TandemHeldDrawn's option count. (Its "drawn false" of
// 2026-11-28, the choices on screen, was m_root: TandemRootVisible.)
@addMethod(dialogWidgetGameController)
public final func TandemHolding(id: Int32, selected: Int32) -> Bool {
  return this.m_tandemHolds && this.m_tandemHeld.id == id && (selected < 0 || this.m_selectedIndex == selected) && this.m_AreDialogsOpen && this.TandemRootVisible();
}

// Our hub goes (story tick only): the board's hubs, active hub and cursor
// again.
@addMethod(dialogWidgetGameController)
public final func TandemRelease() -> Void {
  if !this.m_tandemHolds {
    return;
  }
  this.m_tandemHolds = false;
  if this.m_activeHubID == this.m_tandemHeld.id && IsDefined(this.m_InteractionsBlackboard) {
    this.m_activeHubID = this.m_InteractionsBlackboard.GetInt(this.m_InteractionsBBDefinition.ActiveChoiceHubID);
    this.m_selectedIndex = this.m_InteractionsBlackboard.GetInt(this.m_InteractionsBBDefinition.SelectedIndex);
  }
  this.OnInteractionsChanged();
}

// The others' cursors on hub `hub` (an id this widget draws), none on the
// others (story tick only; redrawn only when they change). 0: that hub is
// drawn with its options and visible; else why not (1 no hub of that id,
// 2 its options not spawned, 3 it is hidden, 4 this widget is hidden).
@addMethod(dialogWidgetGameController)
public final func TandemMarks(hub: Int32, indexes: array<Int32>, labels: array<String>) -> Int32 {
  let key = s"\(hub)";
  let k = 0;
  while k < ArraySize(indexes) {
    key += s"|\(indexes[k]) \(labels[k])";
    k += 1;
  }
  if !Equals(key, this.m_tandemMarksKey) {
    this.m_tandemMarksKey = key;
    this.m_tandemMarkHub = hub;
    this.m_tandemMarkIndexes = indexes;
    this.m_tandemMarkLabels = labels;
    this.OnInteractionsChanged();
  }
  return this.TandemWhy(hub);
}

// 0: hub `hub` is drawn with its options and visible; else why not (1 no
// hub of that id, 2 its options not spawned, 3 it is hidden, 4 this widget
// is hidden).
@addMethod(dialogWidgetGameController)
public final func TandemWhy(hub: Int32) -> Int32 {
  if hub < 0 {
    return 1;
  }
  for controller in this.m_hubControllers {
    if IsDefined(controller) && controller.GetId() == hub {
      let why = controller.TandemShown();
      if why == 0 && !this.TandemRootVisible() {
        why = 4;
      }
      return why;
    }
  }
  return 1;
}

// The host's timer on our hub `id` (story tick only): the game's own timer
// bar, `seconds` long, `progress` (0 to 1) run. False: no such hub drawn.
@addMethod(dialogWidgetGameController)
public final func TandemTimer(id: Int32, seconds: Float, progress: Float) -> Bool {
  for controller in this.m_hubControllers {
    if IsDefined(controller) && controller.GetId() == id {
      return controller.TandemTimer(seconds, progress);
    }
  }
  return false;
}

// Whether this widget's root is on screen: the root the controller draws in
// (GetRootWidget), shown and not faded out. Not m_root: that is the root cast
// to inkCanvas, null when the root is another panel; it read "hidden" while
// the hub and its marks were on screen (dialogue-marks-host, phone-holocall
// choices, 2026-11-28).
@addMethod(dialogWidgetGameController)
public final func TandemRootVisible() -> Bool {
  let root = this.GetRootWidget();
  return IsDefined(root) && root.IsVisible() && root.GetOpacity() > 0.0;
}

// Our timer bar (a stand-in hub has no time provider: the game draws none).
@addField(DialogHubLogicController)
private let m_tandemBar: wref<DialogChoiceTimerController>;

@addField(DialogHubLogicController)
private let m_tandemBarHub: Int32;

// The game's timer bar in this hub's holder, as UpdateDialogHubData's
// SetupTimeBar spawns it for a timed hub (final.reds 2.51:405558), started
// at `progress`; once per hub. True: a bar is up (the game's own or ours).
@addMethod(DialogHubLogicController)
public final func TandemTimer(seconds: Float, progress: Float) -> Bool {
  if this.m_hasProgressBar {
    return true;
  }
  if IsDefined(this.m_tandemBar) && this.m_tandemBarHub == this.m_data.id {
    return true;
  }
  this.TandemTimerOff();
  let holder = inkWidgetRef.Get(this.m_progressBarHolder) as inkCompoundWidget;
  if !IsDefined(holder) {
    return false;
  }
  let bar = this.SpawnFromLocal(holder, n"progress_bar");
  this.m_tandemBar = null;
  if IsDefined(bar) {
    this.m_tandemBar = bar.GetController() as DialogChoiceTimerController;
  }
  if !IsDefined(this.m_tandemBar) {
    return false;
  }
  this.m_tandemBarHub = this.m_data.id;
  this.m_tandemBar.StartProgressBarAnim(seconds, ClampF(progress, 0.0, 1.0));
  return true;
}

@addMethod(DialogHubLogicController)
public final func TandemTimerOff() -> Void {
  if !IsDefined(this.m_tandemBar) {
    return;
  }
  let holder = inkWidgetRef.Get(this.m_progressBarHolder) as inkCompoundWidget;
  if IsDefined(holder) {
    holder.RemoveChild(this.m_tandemBar.GetRootWidget());
  }
  this.m_tandemBar = null;
}

// job thread safe: this hub widget's own fields and children only. A hub
// widget the choice widget reuses for another hub drops our bar.
@wrapMethod(DialogHubLogicController)
public final func SetData(const value: script_ref<ListChoiceHubData>, isSelected: Bool, selectedInd: Int32, hasAboveElements: Bool, hasBelowElements: Bool, currentNum: Int32, argTotalCountAcrossHubs: Int32) -> Void {
  wrappedMethod(value, isSelected, selectedInd, hasAboveElements, hasBelowElements, currentNum, argTotalCountAcrossHubs);
  if IsDefined(this.m_tandemBar) && this.m_tandemBarHub != this.m_data.id {
    this.TandemTimerOff();
  }
}

@addMethod(DialogHubLogicController)
public final func TandemOptions() -> Int32 {
  return ArraySize(this.m_itemControllers);
}

// 0: the hub has its options and is visible (else 2: no option spawned yet,
// 3: hidden).
@addMethod(DialogHubLogicController)
public final func TandemShown() -> Int32 {
  if ArraySize(this.m_itemControllers) == 0 {
    return 2;
  }
  return IsDefined(this.m_rootWidget) && this.m_rootWidget.IsVisible() ? 0 : 3;
}
