// Calls and texts in co-op (docs/research/coop-quests-design.md §3): both
// phones ring in sync from the host's PhoneSystem, either player answers for
// the crew (the first answer wins: plugin core/story CallArbiter) and the
// answer goes to the host's phone; texts come through the journal mirror
// (Story.reds) and the first reply wins. A guest presents the host's call on
// its own HUD through its own PhoneSystem's TriggerCall (final.reds:240618),
// with its phone facts held back, so nothing it shows can wake its own
// quests: every call shown as an audio call with the caller's portrait.
//
// A guest's seat in the host's call is its own (core story::GuestCall; the
// user, 2027-01-02: "guests can hangup whenever and come back whenever"): it
// takes the call from its phone, hangs up on the game's own key or its phone,
// and comes back as often as it wants, to what is being said then. None of it
// reaches the host. Here: what the seat says, shown (Follow).

public class TandemPhone {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // Guest: the host's call our phone shows (phase 0: none, 1 rings, 2 on).
  private let m_contact: CName;
  private let m_phase: Int32;
  // The host's call as last told; said once a session that one is on, and that
  // hanging up is no end of it.
  private let m_told: TandemStoryEvent;
  private let m_said: Bool;
  private let m_leftSaid: Bool;
  // The game's own hang-up key: its hint and our ear on it, a hold of it heard.
  private let m_keyOn: Bool;
  private let m_key: Bool;

  // Every call of the host's comes to our phone, for the session (its row in
  // our phone, PhoneContacts.reds; the user, 2027-01-01).
  public func Listens() -> Bool {
    return (TandemStory.CallSeat() & 2) != 0;
  }

  public func Listen(on: Bool) -> Void {
    if Equals(on, this.Listens()) {
      return;
    }
    TandemNative.Log(s"phone: the host's calls \(on ? "listened to" : "left to the host")");
    TandemStory.CallListen(on);
    this.m_said = true;
    this.Follow();
  }

  // ---- guest: our seat in the host's call ----

  // The host is on one, or it rings.
  public func HostCalls() -> Bool {
    return (TandemStory.CallSeat() & 1) != 0;
  }

  // We are in it, whatever keeps our phone from showing it.
  public func In() -> Bool {
    return (TandemStory.CallSeat() & 4) != 0;
  }

  // We hung up on it: nothing of it is ours, in the host's eyes neither.
  public func Left() -> Bool {
    return (TandemStory.CallSeat() & 8) != 0;
  }

  // We hear it: in it, or in the host's eyes without having hung up.
  public func Hears() -> Bool {
    return this.In() || this.HostCalls() && !this.Left() && this.m_story.WatchesHost();
  }

  // Taken, or hung up (the phone's row; the phone key where the phone does not
  // open). The host hears of neither. False: the host has none any more.
  public func Choose(take: Bool) -> Bool {
    if !this.HostCalls() {
      TandemNative.Log("phone: the host's call is over");
      return false;
    }
    let shown = this.m_phase != 0;
    TandemStory.CallTake(take);
    TandemNative.Log(s"phone: the host's call \(take ? "taken" : "hung up") here (the host's goes on)");
    this.m_said = true;
    if !take && !this.m_leftSaid {
      this.m_leftSaid = true;
      this.m_story.Notice("Phone-CallLeft", this.m_story.NameOf(this.m_story.HostPlayer()));
    }
    this.Follow();
    if !take && !shown {
      this.m_story.CallTurned(false); // heard through the host's eyes alone
    }
    return true;
  }

  // The phone key where the phone does not open (a fight, a scene of ours): it
  // takes or leaves the host's call itself. Not while our V is down.
  public func TakesKey(phone: ref<PhoneSystem>) -> Bool {
    if !this.m_story.IsGuest() || !this.HostCalls() || phone.IsPhoneEnabled() || this.Down() {
      return false;
    }
    return this.Choose(!this.Hears());
  }

  // The caller, as the call's row shows it (null: not in our journal).
  public func Caller() -> wref<JournalContact> {
    return TandemPhone.ContactNamed(this.m_game, NameToString(this.m_told.contact));
  }

  private func Down() -> Bool {
    let revive = TandemRevive.Of(this.m_game);
    return IsDefined(revive) && revive.IsDown();
  }

  // One phone, one call: a call of our own world's while it runs (our own
  // fixer, apart). Grouped, our quests wait: one left up by them never ends.
  private func Busy(phone: ref<PhoneSystem>) -> Bool {
    let own = phone.TandemQuestCallUp();
    if own && this.m_story.Mirroring() && this.m_story.Grouped() {
      phone.TandemCloseOwn();
      own = false;
    }
    return own || this.Down();
  }

  // Ten times a second, and as anything changes: our phone shows what our seat
  // says. Asked anew each time, so nothing that ends a call here is ever missed.
  private func Follow() -> Void {
    let phone = TandemPhone.Phone(this.m_game);
    if !IsDefined(phone) || !this.m_story.IsGuest() {
      return;
    }
    let shown = TandemStory.CallShown(this.Busy(phone), TandemStorySystem.NowOf(this.m_game));
    if shown == 0 {
      this.Close();
    } else if this.m_told.state == 0 {
      return; // a world just loaded: the host's call is told it again first
    } else if shown != this.m_phase || NotEquals(this.m_contact, this.m_told.contact) {
      this.Show(phone, shown);
    }
    this.HangUpKey(this.m_phase == 2);
  }

  private func Show(phone: ref<PhoneSystem>, shown: Int32) -> Void {
    let was = this.m_phase;
    let told = this.m_told;
    let outgoing = (told.flags & 4) != 0;
    this.m_contact = told.contact;
    this.m_phase = shown;
    if shown == 1 {
      // Ringing, as the host's PhoneSystem does (OnTriggerCall, final.reds
      // 2.51:230243): the incoming ringtone for a caller's call, the dialling
      // tone for the host's own (kCallPlayerCalling, 4).
      GameInstance.GetAudioSystem(this.m_game).Play(outgoing ? n"ui_phone_initiation_call" : n"ui_phone_incoming_call");
      TandemNative.Log(s"phone: \(outgoing ? "the host calls" : "incoming call from") \(NameToString(told.contact))");
    } else {
      this.StopTones();
      TandemNative.Log(s"phone: call with \(NameToString(told.contact)) started");
    }
    phone.TandemPresent(told.contact, shown, outgoing, (told.flags & 1) != 0, told.extra);
    if shown == 2 || was == 2 {
      this.m_story.CallTurned(shown == 2);
    }
  }

  // Off our phone: over, hung up, or the phone taken from it.
  private func Close() -> Void {
    if this.m_phase == 0 {
      return;
    }
    let on = this.m_phase == 2;
    this.m_phase = 0;
    let phone = TandemPhone.Phone(this.m_game);
    if IsDefined(phone) {
      phone.TandemPresent(this.m_contact, 3, false, false, 0);
      phone.m_tandemMirror = false;
    }
    this.StopTones();
    // (Its "no answer" timer would end the call taken again meanwhile.)
    TandemHolocall.StopTimeout();
    TandemNative.Log(s"phone: call with \(NameToString(this.m_contact)) \(this.HostCalls() ? "off our phone" : "ended")");
    if on {
      this.m_story.CallTurned(false);
    }
  }

  private func StopTones() -> Void {
    let audio = GameInstance.GetAudioSystem(this.m_game);
    audio.Play(n"ui_phone_incoming_call_stop");
    audio.Play(n"ui_phone_initiation_call_stop");
  }

  // The game's own hang-up, as on a call between players: PhoneReject held.
  private func HangUpKey(want: Bool) -> Void {
    if this.m_key {
      this.m_key = false;
      if this.In() && !TandemTransit.Asks(this.m_game) {
        this.Choose(false);
        return;
      }
    }
    let player = GetPlayer(this.m_game);
    if Equals(want, this.m_keyOn) || !IsDefined(player) {
      return;
    }
    this.m_keyOn = want;
    if want {
      player.RegisterInputListener(this, n"PhoneReject");
    } else {
      player.UnregisterInputListener(this, n"PhoneReject");
    }
    TandemText.Hint(this.m_game, n"TandemCallHangUp", n"PhoneReject", want, want ? TandemText.Get("Phone-HangUp") : "", inkInputHintHoldIndicationType.Hold);
  }

  // Only marks the key; the tick hangs up.
  // job thread safe: writes one Bool of its own, which only the tick reads (a tick late at worst)
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    if Equals(ListenerAction.GetName(action), n"PhoneReject") && Equals(ListenerAction.GetType(action), gameinputActionType.BUTTON_HOLD_COMPLETE) {
      this.m_key = true;
    }
    return false;
  }

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
  }

  public func Stop() -> Void {
    this.HangUpKey(false);
    this.m_phase = 0;
    TandemStory.CallClear(false);
  }

  // Host: our world anew (Story.reds HostTick): a call the world before had
  // up ended with it.
  public func HostAnew() -> Void {
    let phone = TandemPhone.Phone(this.m_game);
    if IsDefined(phone) {
      phone.TandemSayIdle();
    }
  }

  public static func Phone(game: GameInstance) -> ref<PhoneSystem> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PhoneSystem") as PhoneSystem;
  }

  public func OnEvent(event: TandemStoryEvent) -> Void {
    switch event.kind {
      case 20:
        this.OnHostCall(event);
        break;
      case 21:
        this.OnGuestAction(event);
        break;
      case 22:
        this.OnGuestReply(event);
        break;
      default:
        break;
    }
  }

  // ---- guest: the host's call on our phone ----

  private func OnHostCall(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsGuest() {
      return;
    }
    TandemStory.CallTold(event.contact, event.state);
    let answered = event.state == 1 && event.player != 0u;
    // Rung again (an answer the host refused): as a new ring.
    let again = event.state == 1 && !answered && this.m_told.state == 1 && this.m_told.player != 0u;
    this.m_told = event;
    if !this.In() && event.state == 2 && !this.m_said {
      this.m_said = true;
      this.m_story.Notice("Phone-HostOnCall", this.m_story.NameOf(this.m_story.HostPlayer()));
    }
    if answered && this.m_phase == 1 {
      // The widget stays until the host's call starts or ends.
      this.StopTones();
      this.SayAnswered(event);
      return;
    }
    if again && this.m_phase == 1 {
      this.m_phase = 0;
    }
    this.Follow();
  }

  private func SayAnswered(event: TandemStoryEvent) -> Void {
    let rejected = (event.flags & 16) != 0;
    TandemNative.Log(s"phone: call \(rejected ? "rejected" : "answered") by player \(event.player)");
    if event.player != this.m_story.You() {
      this.m_story.Notice(rejected ? "Phone-Declined" : "Phone-Answered", this.m_story.NameOf(event.player));
    }
  }

  public func GuestTick() -> Void {
    this.Follow();
  }

  // Leaving (`all`), or our line lost: no call stays up, no ringtone goes on.
  public func Leave(all: Bool) -> Void {
    TandemStory.CallClear(all);
    this.Close();
    this.HangUpKey(false);
    this.StopTones();
    if all {
      this.m_said = false;
      this.m_leftSaid = false;
    }
  }

  public func Presenting() -> Bool {
    return this.m_phase == 1 || this.m_phase == 2;
  }

  // ---- who may answer or reply for the host (docs/architecture/story.md,
  // "Calls and texts") ----

  // A contact whose calls and texts are the host's alone: romance is
  // private (story.md, story decisions). The game marks none (no contact
  // type, record or fact says romance or lifepath: research/engine/story.md
  // §13.23), so they are lines of the exception file (dist/exceptions.txt,
  // `contact NAME host`): a contact id (a journal contact's last path
  // segment, as calls name it) matched on its start, by the plugin.
  // Lifepath contacts: none named yet (each call's contact is in the log).
  public static func HostOnly(contact: String) -> Bool {
    return TandemStory.HostOnlyContact(contact);
  }

  // The contact a text's reply belongs to (its conversation's contact; ""
  // when none is found).
  public static func ContactOf(journal: wref<JournalManager>, entry: wref<JournalEntry>) -> String {
    let at = entry;
    let steps = 0;
    while IsDefined(at) && steps < 6 {
      if IsDefined(at as JournalContact) {
        return at.GetId();
      }
      at = journal.GetParentEntry(at);
      steps += 1;
    }
    return "";
  }

  // Guest: why we may not answer, reject or reply for the host ("": we
  // may). Its contact is the host's alone; or we are apart from the host
  // and the act is a choice (a call that may be declined, a text's reply):
  // apart, not grouped for quests (Story.reds SetApart) or not linked with
  // the host (regions.md: beyond 150 m, 190 m to leave).
  public static func Refusal(story: ref<TandemStorySystem>, contact: String, choice: Bool) -> String {
    if TandemPhone.HostOnly(contact) {
      return "Phone-HostOnly";
    }
    if choice && (!story.Grouped() || !TandemRegions.IsLinked(TandemStory.HostId())) {
      return "Phone-Away";
    }
    return "";
  }

  // Our V dials a contact (the dialer's CallSelectedContact and the
  // messenger's call, final.reds 2.51:413207, :349237, :357589, :392665:
  // caller "Player", ringing, a contact named). Not the HUD's own call put
  // back at its OnInitialize (CreateTriggerCallRequestFromPhoneCallInformation,
  // :396011, :412781: caller "player"), which on a guest is the host's call
  // it presents.
  public static func IsDial(request: ref<questTriggerCallRequest>) -> Bool {
    return Equals(request.caller, n"Player")
      && Equals(request.callPhase, questPhoneCallPhase.IncomingCall)
      && IsNameValid(request.addressee)
      && NotEquals(request.addressee, n"Player") && NotEquals(request.addressee, n"player");
  }

  // Guest, frozen and grouped: our V dials one of the host's contacts (the
  // dialer lists the mirrored journal's): the host's phone makes the call
  // (OnGuestAction, Dialled), which comes back to every phone as the host's.
  // Placed on our phone, it was a call of our own world's whose
  // phonecall_player_* fact our frozen quests got back at the resume. True:
  // taken (sent or refused), not for our phone.
  public static func TakeDial(phone: ref<PhoneSystem>, request: ref<questTriggerCallRequest>) -> Bool {
    if !TandemPhone.IsDial(request) {
      return false;
    }
    let story = TandemStorySystem.Get(phone.GetGameInstance());
    if !IsDefined(story) || !story.Mirroring() || !story.Grouped() {
      return false;
    }
    // The contact list closes as for a call placed (OnTriggerCall's own).
    phone.TandemCloseContacts();
    TandemPhone.GuestDial(story, request.addressee);
    return true;
  }

  // Guest: our dial goes to the host's phone, unless it is not ours to make
  // (a contact of the host's alone; apart from the host) or a call of the
  // host's is on our phone (one phone, one call): said, nothing dialled.
  public static func GuestDial(story: ref<TandemStorySystem>, contact: CName) -> Void {
    let host = story.NameOf(TandemStory.HostId());
    let why = TandemPhone.Refusal(story, NameToString(contact), true);
    if StrLen(why) == 0 && story.PhoneOf().HostCalls() {
      why = "Phone-Busy";
    }
    if StrLen(why) > 0 {
      let key = why;
      if Equals(why, "Phone-HostOnly") {
        key = "Phone-HostOnlyDial";
      } else if Equals(why, "Phone-Away") {
        key = "Phone-AwayDial";
      }
      story.Notice(key, host);
      TandemNative.Log(s"phone: our call to \(NameToString(contact)) not sent (\(why))");
      return;
    }
    TandemStory.SendPhoneAction(3, contact);
    TandemNative.Log(s"phone: our call to \(NameToString(contact)) sent to the host's phone");
  }

  // Host: a guest dialled one of our contacts: our phone makes the call, as
  // our own dialer would (NewHudPhoneGameController.CallSelectedContact,
  // final.reds 2.51:413207); our quests decide whether it is answered, and
  // its phases go to every phone (OnTriggerCall, below). Not while a call is
  // up, nor when our own phone could not call now (combat, a scene).
  private func Dialled(player: Uint32, contact: CName, phone: ref<PhoneSystem>) -> Void {
    let name = NameToString(contact);
    let why = this.RefusedFor(player, name, true);
    if StrLen(why) == 0 && (!IsDefined(phone) || phone.TandemOwnCallUp()) {
      why = "our phone has a call";
    }
    if StrLen(why) == 0 && !phone.IsCallingEnabled() {
      why = "our phone cannot call now";
    }
    if StrLen(why) == 0 && !TandemPhone.IsContact(this.m_game, name) {
      why = "not a contact of ours";
    }
    if StrLen(why) > 0 {
      TandemNative.Log(s"phone: player \(player)'s call to \(name) refused (\(why))");
      return;
    }
    let request = new questTriggerCallRequest();
    request.addressee = contact;
    request.caller = n"Player";
    request.callPhase = questPhoneCallPhase.IncomingCall;
    request.callMode = questPhoneCallMode.Video;
    GameInstance.QueueScriptableSystemRequest(this.m_game, n"PhoneSystem", request);
    TandemNative.Log(s"phone: player \(player) calls \(name) on our phone");
  }

  // A journal contact of ours by its id (the call UI's own look-up,
  // NewHudPhoneGameController.GetIncomingContact).
  public static func IsContact(game: GameInstance, id: String) -> Bool {
    return IsDefined(TandemPhone.ContactNamed(game, id));
  }

  private static func ContactNamed(game: GameInstance, id: String) -> wref<JournalContact> {
    let journal = GameInstance.GetJournalManager(game);
    let context: JournalRequestContext;
    context.stateFilter.active = true;
    context.stateFilter.inactive = true;
    let contacts: array<wref<JournalEntry>>;
    journal.GetContacts(context, contacts);
    for entry in contacts {
      if IsDefined(entry) && Equals(entry.GetId(), id) {
        return entry as JournalContact;
      }
    }
    return null;
  }

  // Host: the same rule for a guest's act that reached us (a guest's game
  // refuses it first, with the reason on its screen; this is the host's
  // word). Linked with us is the host's view of "not apart".
  private func RefusedFor(player: Uint32, contact: String, choice: Bool) -> String {
    if TandemPhone.HostOnly(contact) {
      return "the host's alone";
    }
    if choice && !TandemRegions.IsLinked(player) {
      return "a choice, and they are apart from us";
    }
    return "";
  }

  // ---- host: a guest's answer, dial or reply ----

  private func OnGuestAction(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsHostInSession() {
      return;
    }
    let phone = TandemPhone.Phone(this.m_game);
    if event.index == 3 {
      this.Dialled(event.player, event.contact, phone);
      return;
    }
    let reject = event.index == 2;
    let why = this.RefusedFor(event.player, NameToString(event.contact), IsDefined(phone) && phone.TandemCallHasChoice());
    if StrLen(why) > 0 {
      // Our endpoint already told every phone it was answered: it rings on.
      if IsDefined(phone) {
        phone.TandemRing();
      }
      TandemNative.Log(s"phone: player \(event.player)'s \(reject ? "reject" : "answer") refused (\(NameToString(event.contact)): \(why)), it rings on");
      return;
    }
    if IsDefined(phone) && phone.TandemAnswerFor(event.contact, reject) {
      TandemNative.Log(s"phone: \(reject ? "rejected" : "answered") by player \(event.player)");
      this.m_story.Notice(reject ? "Phone-Declined" : "Phone-Answered", this.m_story.NameOf(event.player));

    } else {
      TandemNative.Log(s"phone: player \(event.player)'s answer came too late");
    }
  }

  // A guest's text reply: applied as our messenger would (ActivateReply,
  // final.reds:348893), if it is still an open option.
  private func OnGuestReply(event: TandemStoryEvent) -> Void {
    if !this.m_story.IsHostInSession() {
      return;
    }
    let journal = GameInstance.GetJournalManager(this.m_game);
    let entry = journal.GetEntry(event.hash);
    // A reply only: no other entry of our journal is a guest's to end.
    if !IsDefined(entry as JournalPhoneChoiceEntry) || !Equals(journal.GetEntryState(entry), gameJournalEntryState.Active) {
      TandemNative.Log(s"phone: reply \(event.hash) from player \(event.player) dropped (no longer open)");
      return;
    }
    let contact = TandemPhone.ContactOf(journal, entry);
    let why = this.RefusedFor(event.player, contact, true);
    if StrLen(why) > 0 {
      TandemNative.Log(s"phone: reply \(event.hash) from player \(event.player) refused (\(contact): \(why))");
      return;
    }
    let group = journal.GetParentEntry(entry);
    let filter: JournalRequestStateFilter;
    filter.active = true;
    filter.inactive = true;
    let options: array<wref<JournalEntry>>;
    journal.GetChildren(group, filter, options);
    for option in options {
      if IsDefined(option as JournalPhoneChoiceEntry) && NotEquals(option.GetId(), entry.GetId()) {
        journal.SetEntryVisited(option, true);
        journal.ChangeEntryStateByHash(Cast<Uint32>(journal.GetEntryHash(option)), gameJournalEntryState.Inactive, JournalNotifyOption.Notify);
      }
    }
    journal.SetEntryVisited(entry, true);
    journal.ChangeEntryStateByHash(event.hash, gameJournalEntryState.Succeeded, JournalNotifyOption.Notify);
    TandemNative.Log(s"phone: reply from player \(event.player) applied");
  }

  // ---- test commands (story-host.sh) ----

  // story call CONTACT | story call end CONTACT: our quests would.
  // story call dial CONTACT: our V's dialer would (CallSelectedContact).
  public func Command(command: String) -> Void {
    if StrBeginsWith(command, "story call dial ") {
      let dialled = new questTriggerCallRequest();
      dialled.addressee = StringToName(StrAfterFirst(command, "story call dial "));
      dialled.caller = n"Player";
      dialled.callPhase = questPhoneCallPhase.IncomingCall;
      dialled.callMode = questPhoneCallMode.Video;
      GameInstance.QueueScriptableSystemRequest(this.m_game, n"PhoneSystem", dialled);
      TandemNative.Log(s"story: our call to \(NameToString(dialled.addressee)) queued");
      return;
    }
    let ending = StrBeginsWith(command, "story call end ");
    let contact = StringToName(ending ? StrAfterFirst(command, "story call end ") : StrAfterFirst(command, "story call "));
    let request = new questTriggerCallRequest();
    request.caller = contact;
    request.addressee = n"Player";
    request.callPhase = ending ? questPhoneCallPhase.EndCall : questPhoneCallPhase.IncomingCall;
    request.callMode = questPhoneCallMode.Audio;
    request.isPlayerTriggered = false;
    request.isRejectable = true;
    request.showAvatar = true;
    request.visuals = questPhoneCallVisuals.Default;
    GameInstance.QueueScriptableSystemRequest(this.m_game, n"PhoneSystem", request);
    TandemNative.Log(s"story: call \(ending ? "end" : "from") \(NameToString(contact)) queued");
  }
}

// ---- the PhoneSystem (final.reds:240531) ----

// Guest: a mirrored call is up; its phone facts are not ours to write.
@addField(PhoneSystem)
public let m_tandemMirror: Bool;

// Guest: the mirrored call that just ended, and when (real seconds): the
// HUD answers its end with a request of its own a frame later
// (NewHudPhoneGameController.OnPhoneCall, SetTalkingTrigger(Ended)), whose
// phonecall_* fact is not ours to write either.
@addField(PhoneSystem)
public let m_tandemEnded: CName;

@addField(PhoneSystem)
public let m_tandemEndedAt: Float;

// Host: a pickup tandem makes for a guest (not sent as ours).
@addField(PhoneSystem)
public let m_tandemAnswering: Bool;

// Host: the ringing call this phone picked up (our own answer or reject,
// or a guest's applied): a guest's answer heard after it is too late. Our
// pickup and a guest's crossed: the endpoint's arbiter had the guest's
// first, our own call's word then reset it, and the guest's reject, read
// on the next tick, ended the call we had answered (read offline,
// 2026-12-15). None again at the next call's ring.
@addField(PhoneSystem)
public let m_tandemPicked: CName;

// Guest: the host's call on our HUD (blackboard, widget, portrait).
@addMethod(PhoneSystem)
public final func TandemPresent(contact: CName, phase: Int32, playerCalling: Bool, rejectable: Bool, visuals: Int32) -> Void {
  this.m_tandemMirror = true;
  this.TriggerCall(questPhoneCallMode.Audio, true, contact, playerCalling, IntEnum<questPhoneCallPhase>(phase), false, rejectable, true, IntEnum<questPhoneCallVisuals>(visuals));
  // The call is over: our own calls are ours again.
  if phase == 3 || phase == 0 {
    this.m_tandemMirror = false;
    this.m_tandemEnded = contact;
    this.m_tandemEndedAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance()));
  }
}

// The contact list closed, as a call placed closes it.
@addMethod(PhoneSystem)
public final func TandemCloseContacts() -> Void {
  this.ToggleContacts(false);
}

// Host: a guest answered first: the pickup our HUD would make (:408455).
@addMethod(PhoneSystem)
public final func TandemAnswerFor(contact: CName, reject: Bool) -> Bool {
  if NotEquals(this.m_LastCallInformation.callPhase, questPhoneCallPhase.IncomingCall)
    || NotEquals(this.m_LastCallInformation.contactName, contact)
    || Equals(this.m_tandemPicked, contact) {
    return false;
  }
  let request = new PickupPhoneRequest();
  request.CallInformation = this.m_LastCallInformation;
  request.shouldBeRejected = reject;
  this.m_tandemAnswering = true;
  this.OnPickupPhone(request);
  this.m_tandemAnswering = false;
  return true;
}

// Host: the ringing call may be declined (a choice: answer or decline).
@addMethod(PhoneSystem)
public final func TandemCallHasChoice() -> Bool {
  return this.m_LastCallInformation.isRejectable;
}

// Host: a guest's answer we refused: every phone shows our call ringing
// again, answered by nobody (our endpoint had marked it answered).
@addMethod(PhoneSystem)
public final func TandemRing() -> Void {
  let info = this.m_LastCallInformation;
  if NotEquals(info.callPhase, questPhoneCallPhase.IncomingCall) {
    return;
  }
  let flags = 0;
  if info.isRejectable {
    flags += 1;
  }
  if info.showAvatar {
    flags += 2;
  }
  if info.isPlayerCalling {
    flags += 4;
  }
  if info.isPlayerTriggered {
    flags += 8;
  }
  TandemStory.SendCall(info.contactName, EnumInt(info.callPhase), EnumInt(info.callMode), EnumInt(info.visuals), flags, 0u);
}

// Host: no call is up on our phone (a world just loaded): said, so a call
// the world before had up ends on every guest's phone.
@addMethod(PhoneSystem)
public final func TandemSayIdle() -> Void {
  let info = this.m_LastCallInformation;
  if Equals(info.callPhase, questPhoneCallPhase.IncomingCall) || Equals(info.callPhase, questPhoneCallPhase.StartCall) {
    return;
  }
  TandemStory.SendCall(info.contactName, 3, 0, 0, 0, 0u);
}

// A call of our own (not the host's mirrored one) is ringing or talking.
@addMethod(PhoneSystem)
public final func TandemOwnCallUp() -> Bool {
  return !this.m_tandemMirror
    && (Equals(this.m_LastCallInformation.callPhase, questPhoneCallPhase.IncomingCall)
      || Equals(this.m_LastCallInformation.callPhase, questPhoneCallPhase.StartCall));
}

// A call of our own world's (no partner's): what a guest's phone is taken by.
@addMethod(PhoneSystem)
public final func TandemQuestCallUp() -> Bool {
  return this.TandemOwnCallUp() && !TandemHolocall.IsPartner(this.m_LastCallInformation.contactName);
}

// Guest: our own story's call it joined in the middle of: its quest waits
// frozen and would never end it, and it kept our phone, our fast travel and our
// hands for the session. Off, with no word to that quest.
@addMethod(PhoneSystem)
public final func TandemCloseOwn() -> Void {
  let contact = this.m_LastCallInformation.contactName;
  this.TandemPresent(contact, 3, false, false, 0);
  GameInstance.GetPhoneManager(this.GetGameInstance()).ApplyPhoneCallRestriction(false, false);
  TandemNative.Log(s"phone: our own call with \(NameToString(contact)) closed: our story waits in the session");
}

// Host: every phase of our call goes to the guests.
// Guest apart from the host (Story.reds SetApart): a call of our own that
// starts while the host's is on our phone waits five seconds and tries
// again (one phone, one call). Grouped, as before.
@wrapMethod(PhoneSystem)
private final func OnTriggerCall(request: ref<questTriggerCallRequest>) {
  // A partner's call (Holocall.reds): no story call, nothing sent.
  if TandemHolocall.IsPartner(request.caller) || TandemHolocall.IsPartner(request.addressee) {
    wrappedMethod(request);
    return;
  }
  // Guest, frozen and grouped: our V's dial is the host's phone's call.
  if TandemPhone.TakeDial(this, request) {
    return;
  }
  // Guest: the host's call we present (1: put back by the HUD, shown again;
  // 2: a call of our own while apart, waits).
  let held = this.TandemMirrorHolds(request);
  if held == 1 {
    wrappedMethod(request);
    return;
  }
  if held == 2 {
    return;
  }
  this.TandemNoteRing(request);
  let before = this.m_LastCallInformation;
  wrappedMethod(request);
  this.TandemSendIfChanged(before);
}

// Guest, while the host's call is on our phone: 1 the request is that call,
// put back by the HUD at its OnInitialize (shown again as it is, never
// taken for a call of our own: delayed, it rang as ours once the host's had
// ended, its phone facts ours); 2 a call of our own, apart from the host:
// it waits five seconds and tries again (one phone, one call; grouped, our
// quests are frozen); 0 neither.
@addMethod(PhoneSystem)
private final func TandemMirrorHolds(request: ref<questTriggerCallRequest>) -> Int32 {
  if !this.m_tandemMirror {
    return 0;
  }
  if this.TandemSameCall(request) {
    return 1;
  }
  let guest = TandemStorySystem.Get(this.GetGameInstance());
  if Equals(request.callPhase, questPhoneCallPhase.IncomingCall) && IsDefined(guest) && guest.IsGuest() && guest.Apart() {
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayScriptableSystemRequest(n"PhoneSystem", request, 5.0);
    TandemNative.Log("phone: our own call waits for the host's call to end");
    return 2;
  }
  return 0;
}

// A new ring: nobody picked it up yet. The same ring put back by the HUD's
// OnInitialize keeps its pickup (a guest's answer after ours stays late).
@addMethod(PhoneSystem)
private final func TandemNoteRing(request: ref<questTriggerCallRequest>) -> Void {
  if Equals(request.callPhase, questPhoneCallPhase.IncomingCall) && !this.TandemSameCall(request) {
    this.m_tandemPicked = n"None";
  }
}

// The request is the call the phone holds now, phase and contact (the HUD
// puts its call back so at its OnInitialize, final.reds 2.51:396011).
@addMethod(PhoneSystem)
private final func TandemSameCall(request: ref<questTriggerCallRequest>) -> Bool {
  let player = Equals(request.caller, n"Player") || Equals(request.caller, n"player");
  let contact = player ? request.addressee : request.caller;
  return Equals(request.callPhase, this.m_LastCallInformation.callPhase)
    && Equals(contact, this.m_LastCallInformation.contactName);
}

// Host: our call as it stands now goes to the guests, when it changed since
// `before` (a request without a contact changes nothing).
@addMethod(PhoneSystem)
private final func TandemSendIfChanged(before: PhoneCallInformation) -> Void {
  let story = TandemStorySystem.Get(this.GetGameInstance());
  let changed = NotEquals(before.callPhase, this.m_LastCallInformation.callPhase)
    || NotEquals(before.contactName, this.m_LastCallInformation.contactName);
  if IsDefined(story) && story.SendsStory() && changed {
    let info = this.m_LastCallInformation;
    let flags = 0;
    if info.isRejectable {
      flags += 1;
    }
    if info.showAvatar {
      flags += 2;
    }
    if info.isPlayerCalling {
      flags += 4;
    }
    if info.isPlayerTriggered {
      flags += 8;
    }
    TandemStory.SendCall(info.contactName, EnumInt(info.callPhase), EnumInt(info.callMode), EnumInt(info.visuals), flags, 0u);
    TandemNative.Log(s"phone: our call with \(NameToString(info.contactName)), phase \(EnumInt(info.callPhase)), sent");
  }
}

// Host: a ringing call the phone ends by itself never passes OnTriggerCall:
// nobody answered (the HUD's timeout, final.reds 2.51:230297) or our own
// call was cancelled on the phone key (:230311) end it through TriggerCall.
// Unsaid, every guest's phone kept the host's call ringing: the host's lines
// and hubs shown as a call's wherever the guest stood, its own calls put
// off, until the host's next call ended (read offline, 2026-12-13).
@wrapMethod(PhoneSystem)
private final func OnPhoneTimeoutRequest(request: ref<PhoneTimeoutRequest>) {
  let before = this.m_LastCallInformation;
  wrappedMethod(request);
  if !TandemHolocall.IsPartner(before.contactName) {
    this.TandemSendIfChanged(before);
  }
}

// Host: the phone key on a ringing call. Our own call: cancelled (said as
// above). A caller's: answered without OnPickupPhone (:230316), said so
// every phone shows it picked up and no guest answers it after us.
@wrapMethod(PhoneSystem)
private final func OnUsePhone(request: ref<UsePhoneRequest>) {
  let before = this.m_LastCallInformation;
  let ringing = Equals(before.callPhase, questPhoneCallPhase.IncomingCall) && !this.IsPhoneOpened();
  let seat = TandemStorySystem.Get(this.GetGameInstance());
  if !ringing && IsDefined(seat) && IsDefined(seat.PhoneOf()) && seat.PhoneOf().TakesKey(this) {
    return;
  }
  wrappedMethod(request);
  if ringing && !TandemHolocall.IsPartner(before.contactName) {
    this.TandemSayKeyed(before);
  }
}

// The phone key on our ringing call, said.
@addMethod(PhoneSystem)
private final func TandemSayKeyed(before: PhoneCallInformation) -> Void {
  if !before.isPlayerCalling {
    this.m_tandemPicked = before.contactName;
  }
  this.TandemSendIfChanged(before);
  let story = TandemStorySystem.Get(this.GetGameInstance());
  if !before.isPlayerCalling && IsDefined(story) && story.SendsStory() {
    TandemStory.SendCall(before.contactName, EnumInt(before.callPhase), EnumInt(before.callMode), EnumInt(before.visuals), 0, story.SenderId());
  }
}

// Guest: our answer goes to the host's phone instead of our own quests.
// Host: our own answer is sent so every phone shows it picked up.
@wrapMethod(PhoneSystem)
private final func OnPickupPhone(request: ref<PickupPhoneRequest>) {
  // A partner's call: the game's own pickup (its ringtone stops); the link's
  // answer is Comms.reds' (the same keys).
  if TandemHolocall.IsPartner(request.CallInformation.contactName) {
    wrappedMethod(request);
    return;
  }
  let story = TandemStorySystem.Get(this.GetGameInstance());
  if IsDefined(story) && story.IsGuest() && this.m_tandemMirror {
    // Declined: ours alone, the host's rings on.
    if request.shouldBeRejected {
      story.PhoneOf().Choose(false);
      return;
    }
    // Not ours to answer: the call rings on, the reason on our screen.
    let why = TandemPhone.Refusal(story, NameToString(request.CallInformation.contactName), request.CallInformation.isRejectable);
    if StrLen(why) > 0 {
      story.Notice(why, story.NameOf(TandemStory.HostId()));
      TandemNative.Log(s"phone: our answer not sent (\(why))");
      return;
    }
    let audio = GameInstance.GetAudioSystem(this.GetGameInstance());
    audio.Play(n"ui_phone_initiation_call_stop");
    audio.Play(n"ui_phone_incoming_call_stop");
    TandemStory.SendPhoneAction(1, request.CallInformation.contactName);
    TandemNative.Log("phone: our answer sent to the host");
    return;
  }
  let ringing = Equals(this.m_LastCallInformation.callPhase, questPhoneCallPhase.IncomingCall)
    && Equals(request.CallInformation.contactName, this.m_LastCallInformation.contactName);
  wrappedMethod(request);
  if ringing {
    this.m_tandemPicked = request.CallInformation.contactName;
  }
  if IsDefined(story) && story.SendsStory() && ringing && !this.m_tandemAnswering {
    let info = this.m_LastCallInformation;
    TandemStory.SendCall(info.contactName, EnumInt(info.callPhase), EnumInt(info.callMode), EnumInt(info.visuals), request.shouldBeRejected ? 16 : 0, story.SenderId());
  }
}

// Guest: no phonecall_* fact while a mirrored call is up (they would wake
// our own quests when they resume).
@wrapMethod(PhoneSystem)
private final func SetPhoneFact(isPlayerCalling: Bool, contactName: CName, state: questPhoneTalkingState) {
  // A partner's call wakes no quest.
  if TandemHolocall.IsPartner(contactName) {
    return;
  }
  // (Only a guest's phone mirrors; its end as the session ends, too.)
  if this.m_tandemMirror {
    return;
  }
  // The HUD's own word on the mirrored call's end, once, within two seconds
  // of it (TandemPresent): the host's call, no fact of ours.
  if Equals(state, questPhoneTalkingState.Ended) && IsNameValid(this.m_tandemEnded) && Equals(contactName, this.m_tandemEnded) {
    let since = EngineTime.ToFloat(GameInstance.GetEngineTime(this.GetGameInstance())) - this.m_tandemEndedAt;
    this.m_tandemEnded = n"None";
    if since >= 0.0 && since < 2.0 {
      return;
    }
  }
  wrappedMethod(isPlayerCalling, contactName, state);
}

// Guest: a text reply goes to the host; the journal mirror brings back what
// the host applied (the first reply wins there).
@wrapMethod(MessengerDialogViewController)
private final func ActivateReply(target: ref<ListItemController>) {
  let story: ref<TandemStorySystem>;
  if IsDefined(this.m_playerObject) {
    story = TandemStorySystem.Get(this.m_playerObject.GetGame());
  }
  if IsDefined(story) && story.Mirroring() {
    let data = target.GetData() as JournalEntryListItemData;
    if IsDefined(data) && IsDefined(data.m_entry) {
      let why = TandemPhone.Refusal(story, TandemPhone.ContactOf(this.m_journalManager, data.m_entry), true);
      if StrLen(why) > 0 {
        story.Notice(Equals(why, "Phone-Away") ? "Phone-AwayReply" : why, story.NameOf(TandemStory.HostId()));
        TandemNative.Log(s"phone: our reply not sent (\(why))");
        return;
      }
      TandemStory.SendReply(Cast<Uint32>(this.m_journalManager.GetEntryHash(data.m_entry)));
      TandemNative.Log("phone: our reply sent to the host");
      return;
    }
  }
  wrappedMethod(target);
}
