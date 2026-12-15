// Calls and texts in co-op (docs/research/coop-quests-design.md §3): both
// phones ring in sync from the host's PhoneSystem, either player answers for
// the crew (the first answer wins: plugin core/story CallArbiter) and the
// answer goes to the host's phone; texts come through the journal mirror
// (Story.reds) and the first reply wins. A guest presents the host's call on
// its own HUD through its own PhoneSystem's TriggerCall (final.reds:240618),
// with its phone facts held back, so nothing it shows can wake its own
// quests: every call shown as an audio call with the caller's portrait.

public class TandemPhone {
  private let m_game: GameInstance;
  private let m_story: wref<TandemStorySystem>;
  // Guest: the host's call we present (none: phase 0 or 3).
  private let m_contact: CName;
  private let m_phase: Int32;
  // The host's call that waits for our own call to end (one phone, one call).
  private let m_pending: TandemStoryEvent;
  private let m_havePending: Bool;

  public func Start(game: GameInstance, story: ref<TandemStorySystem>) -> Void {
    this.m_game = game;
    this.m_story = story;
  }

  public func Stop() -> Void {
    this.m_phase = 0;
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
    let phone = TandemPhone.Phone(this.m_game);
    if !IsDefined(phone) {
      return;
    }
    // Our own call is up (our own fixer, while we run our own world apart:
    // Story.reds SetApart): the host's waits its turn, and is dropped if it
    // ends meanwhile. Grouped, as before: the host's call is shown.
    if this.m_story.Apart() && phone.TandemOwnCallUp() {
      this.m_havePending = event.state == 1 || event.state == 2;
      this.m_pending = event;
      TandemNative.Log(s"phone: the host's call (\(NameToString(event.contact)), phase \(event.state)) waits for our own call");
      return;
    }
    this.m_havePending = false;
    // An end of a call we do not show (the host's world anew says "no
    // call" each time): nothing of the host's to end on our phone, and a
    // call of our own is not its to end.
    if (event.state == 3 || event.state == 0) && !this.Presenting() {
      return;
    }
    let audio = GameInstance.GetAudioSystem(this.m_game);
    let phase = event.state;
    let answered = event.player != 0u;
    if phase == 1 && !answered {
      if NotEquals(this.m_contact, event.contact) || this.m_phase != 1 {
        // Ringing, as the host's PhoneSystem does (OnTriggerCall, final.reds
        // 2.51:230243): the incoming ringtone for a caller's call, the
        // dialling tone for the host's own (kCallPlayerCalling, 4).
        let outgoing = (event.flags & 4) != 0;
        audio.Play(outgoing ? n"ui_phone_initiation_call" : n"ui_phone_incoming_call");
        TandemNative.Log(s"phone: \(outgoing ? "the host calls" : "incoming call from") \(NameToString(event.contact))");
      }
    } else {
      audio.Play(n"ui_phone_incoming_call_stop");
      audio.Play(n"ui_phone_initiation_call_stop");
    }
    if phase == 1 && answered {
      let who = this.m_story.NameOf(event.player);
      if (event.flags & 16) != 0 {
        TandemNative.Log(s"phone: call rejected by player \(event.player)");
        if event.player != this.m_story.You() {
          this.m_story.Notice("Phone-Declined", who);
        }
      } else {
        TandemNative.Log(s"phone: call answered by player \(event.player)");
        if event.player != this.m_story.You() {
          this.m_story.Notice("Phone-Answered", who);
        }
      }
      // The widget stays until the host's call starts or ends.
      this.m_contact = event.contact;
      this.m_phase = phase;
      return;
    }
    this.m_contact = event.contact;
    this.m_phase = phase;
    phone.TandemPresent(event.contact, phase, (event.flags & 4) != 0, (event.flags & 1) != 0, event.extra);
    if phase == 2 {
      TandemNative.Log(s"phone: call with \(NameToString(event.contact)) started");
    } else if phase == 3 {
      TandemNative.Log(s"phone: call with \(NameToString(event.contact)) ended");
    }
  }

  // The host's call that waited: shown once our own call is over.
  public func GuestTick() -> Void {
    if !this.m_havePending {
      return;
    }
    let phone = TandemPhone.Phone(this.m_game);
    if IsDefined(phone) && !phone.TandemOwnCallUp() {
      this.m_havePending = false;
      this.OnHostCall(this.m_pending);
    }
  }

  // Leaving: no call stays up, no ringtone goes on (NCO: on every exit).
  public func Close() -> Void {
    let phone = TandemPhone.Phone(this.m_game);
    if this.m_phase == 1 || this.m_phase == 2 {
      if IsDefined(phone) {
        phone.TandemPresent(this.m_contact, 3, false, false, 0);
      }
      TandemNative.Log("phone: mirrored call closed");
    }
    let audio = GameInstance.GetAudioSystem(this.m_game);
    audio.Play(n"ui_phone_incoming_call_stop");
    audio.Play(n"ui_phone_initiation_call_stop");
    if IsDefined(phone) {
      phone.m_tandemMirror = false;
    }
    this.m_phase = 0;
    this.m_havePending = false;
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
      // TODO: queue questTriggerCallRequest{caller = Player} for the contact.
      TandemNative.Log(s"phone: player \(event.player) dials \(NameToString(event.contact)) (not yet)");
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
  public func Command(command: String) -> Void {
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
  if this.m_tandemMirror && Equals(request.callPhase, questPhoneCallPhase.IncomingCall) {
    let guest = TandemStorySystem.Get(this.GetGameInstance());
    if IsDefined(guest) && guest.IsGuest() && guest.Apart() {
      GameInstance.GetDelaySystem(this.GetGameInstance()).DelayScriptableSystemRequest(n"PhoneSystem", request, 5.0);
      TandemNative.Log("phone: our own call waits for the host's call to end");
      return;
    }
  }
  if Equals(request.callPhase, questPhoneCallPhase.IncomingCall) {
    this.m_tandemPicked = n"None";
  }
  let before = this.m_LastCallInformation;
  wrappedMethod(request);
  this.TandemSendIfChanged(before);
}

// Host: our call as it stands now goes to the guests, when it changed since
// `before` (a request without a contact changes nothing).
@addMethod(PhoneSystem)
private final func TandemSendIfChanged(before: PhoneCallInformation) -> Void {
  let story = TandemStorySystem.Get(this.GetGameInstance());
  let changed = NotEquals(before.callPhase, this.m_LastCallInformation.callPhase)
    || NotEquals(before.contactName, this.m_LastCallInformation.contactName);
  if IsDefined(story) && story.IsHostInSession() && changed {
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
  wrappedMethod(request);
  if !ringing || TandemHolocall.IsPartner(before.contactName) {
    return;
  }
  if !before.isPlayerCalling {
    this.m_tandemPicked = before.contactName;
  }
  this.TandemSendIfChanged(before);
  let story = TandemStorySystem.Get(this.GetGameInstance());
  if !before.isPlayerCalling && IsDefined(story) && story.IsHostInSession() {
    TandemStory.SendCall(before.contactName, EnumInt(before.callPhase), EnumInt(before.callMode), EnumInt(before.visuals), 0, story.You());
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
    // Not ours to answer: the call rings on, the reason on our screen.
    let why = TandemPhone.Refusal(story, NameToString(request.CallInformation.contactName), request.CallInformation.isRejectable);
    if StrLen(why) > 0 {
      story.Notice(why, story.NameOf(TandemStory.HostId()));
      TandemNative.Log(s"phone: our \(request.shouldBeRejected ? "reject" : "answer") not sent (\(why))");
      return;
    }
    let audio = GameInstance.GetAudioSystem(this.GetGameInstance());
    audio.Play(n"ui_phone_initiation_call_stop");
    audio.Play(n"ui_phone_incoming_call_stop");
    TandemStory.SendPhoneAction(request.shouldBeRejected ? 2 : 1, request.CallInformation.contactName);
    TandemNative.Log(s"phone: our \(request.shouldBeRejected ? "reject" : "answer") sent to the host");
    return;
  }
  let ringing = Equals(this.m_LastCallInformation.callPhase, questPhoneCallPhase.IncomingCall)
    && Equals(request.CallInformation.contactName, this.m_LastCallInformation.contactName);
  wrappedMethod(request);
  if ringing {
    this.m_tandemPicked = request.CallInformation.contactName;
  }
  if IsDefined(story) && story.IsHostInSession() && ringing && !this.m_tandemAnswering {
    let info = this.m_LastCallInformation;
    TandemStory.SendCall(info.contactName, EnumInt(info.callPhase), EnumInt(info.callMode), EnumInt(info.visuals), request.shouldBeRejected ? 16 : 0, story.You());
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
  if this.m_tandemMirror {
    let story = TandemStorySystem.Get(this.GetGameInstance());
    if IsDefined(story) && story.IsGuest() {
      return;
    }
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
