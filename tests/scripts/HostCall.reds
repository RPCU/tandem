// A guest and the host's story call (Phone.reds): taken, hung up, taken again,
// and every way it ends; its lines and voice where they are, never again.

// story::GuestCall, as core has it (tests/guest_call_test.cpp).
public class VmSeat {
  public let contact: CName;
  public let phase: Int32;
  public let listens: Bool;
  public let taken: Bool;
  public let left: Bool;
  public let shown: Int32;
  public let closedAt: Float;

  public static func Get() -> ref<VmSeat> {
    let seat = TandemVmGet("seat") as VmSeat;
    if !IsDefined(seat) {
      seat = new VmSeat();
      seat.closedAt = -1.0;
      TandemVmSet("seat", seat);
    }
    return seat;
  }

  public func In() -> Bool {
    return this.phase != 0 && !this.left && (this.listens || this.taken);
  }
}

public abstract class VmStubsHostCall {
  public static func TandemStory_CallTold(contact: CName, phase: Int32) -> Void {
    let seat = VmSeat.Get();
    let live = phase == 1 || phase == 2;
    if !live || seat.phase == 0 || NotEquals(contact, seat.contact) {
      seat.taken = false;
      seat.left = false;
    }
    seat.contact = contact;
    seat.phase = live ? phase : 0;
  }

  public static func TandemStory_CallListen(on: Bool) -> Void {
    let seat = VmSeat.Get();
    seat.listens = on;
    seat.taken = false;
    seat.left = false;
  }

  public static func TandemStory_CallTake(inIt: Bool) -> Void {
    let seat = VmSeat.Get();
    seat.taken = inIt && seat.phase != 0;
    seat.left = !inIt && seat.phase != 0;
  }

  public static func TandemStory_CallClear(all: Bool) -> Void {
    VmStubsHostCall.TandemStory_CallTold(n"", 0);
    if all {
      VmSeat.Get().listens = false;
    }
  }

  public static func TandemStory_CallShown(busy: Bool, now: Float) -> Int32 {
    let seat = VmSeat.Get();
    let want = seat.In() && !busy ? seat.phase : 0;
    if want == 0 {
      if seat.shown != 0 {
        seat.closedAt = now;
      }
    } else if seat.shown == 0 && seat.closedAt >= 0.0 && now >= seat.closedAt && now - seat.closedAt < 1.0 {
      return 0;
    }
    seat.shown = want;
    return want;
  }

  public static func TandemStory_CallSeat() -> Int32 {
    let seat = VmSeat.Get();
    return (seat.phase != 0 ? 1 : 0) + (seat.listens ? 2 : 0) + (seat.In() ? 4 : 0) + (seat.phase != 0 && seat.left ? 8 : 0);
  }

  public static func TandemStory_SendPhoneAction(action: Int32, contact: CName) -> Void {
    TandemVmSetInt("phone action", action);
  }
}

// Our phone: what it was given to show, in order.
public class VmGuestPhone extends PhoneSystem {
  public let vmShown: String;
  public let vmOwnCall: Bool;
  public let vmShut: Bool;

  public func TandemPresent(contact: CName, phase: Int32, playerCalling: Bool, rejectable: Bool, visuals: Int32) -> Void {
    this.vmShown += s"\(NameToString(contact)) \(phase); ";
  }

  public func TandemQuestCallUp() -> Bool {
    return this.vmOwnCall;
  }

  public func TandemCloseOwn() -> Void {
    this.vmOwnCall = false;
    this.vmShown += "own closed; ";
  }

  public func IsPhoneEnabled() -> Bool {
    return !this.vmShut;
  }

  public func GetGameInstance() -> GameInstance {
    return GetGameInstance();
  }
}

@addMethod(PhoneSystem)
public func VmDecline(contact: CName) -> Void {
  this.m_tandemMirror = true;
  let request = new PickupPhoneRequest();
  request.CallInformation.contactName = contact;
  request.shouldBeRejected = true;
  this.OnPickupPhone(request);
}

public class VmQuietAudio extends AudioSystem {
  public func Play(eventName: CName, opt entityID: EntityID, opt emitterName: CName) -> Void {
    TandemVmSetStr("audio", TandemVmGetStr("audio") + NameToString(eventName) + "; ");
  }
}

public class VmCallPhone extends TandemPhone {
  private func Down() -> Bool {
    return TandemVmGetInt("we are down") == 1;
  }
}

public class VmCallScenes extends TandemScenes {
  private func OnVoice(event: TandemStoryEvent) -> Void {
    TandemVmSetStr("voiced", TandemVmGetStr("voiced") + s"\(event.line) from \(RoundF(event.duration)); ");
  }
}

@addMethod(TandemScenes)
public func VmCallVoice(line: Uint64, ms: Int32, at: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_callVoice.line = line;
  this.m_callVoice.index = ms;
  this.m_callVoice.duration = 0.0;
  this.m_callVoiceAt = at;
}

@addMethod(TandemStorySystem)
public func VmCalls(phone: ref<TandemPhone>, dialogue: ref<TandemDialogue>, scenes: ref<TandemScenes>) -> Void {
  this.m_phone = phone;
  this.m_dialogue = dialogue;
  this.m_scenes = scenes;
}

public class VmCallStory extends TandemStorySystem {
  public let vmApart: Bool;
  public let vmWatches: Bool;
  public let vmMetres: Float;
  public let vmSaid: String;

  public func IsGuest() -> Bool {
    return true;
  }

  public func Mirroring() -> Bool {
    return true;
  }

  public func Apart() -> Bool {
    return this.vmApart;
  }

  public func Grouped() -> Bool {
    return !this.vmApart;
  }

  public func HostPlayer() -> Uint32 {
    return 1u;
  }

  public func You() -> Uint32 {
    return 2u;
  }

  public func HostBusy() -> Bool {
    return false;
  }

  public func WatchesHost() -> Bool {
    return this.vmWatches;
  }

  public func DistanceToHost() -> Float {
    return this.vmMetres;
  }

  public func NameOf(player: Uint32) -> String {
    return "Rook";
  }

  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    return null;
  }

  public func Notice(key: String, opt a: String, opt b: String) -> Void {
    this.vmSaid += key + "; ";
  }
}

public class VmCallGame {
  public let story: ref<VmCallStory>;
  public let phone: ref<VmGuestPhone>;
  public let calls: ref<VmCallPhone>;
  public let dialogue: ref<TandemDialogue>;
  public let scenes: ref<VmCallScenes>;
  public let now: Float;

  // A guest 300 m from the host.
  public static func New() -> ref<VmCallGame> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("no choice widget", 1);
    TandemVmSet("seat", null);
    TandemVmSet("GetAudioSystem", new VmQuietAudio());
    TandemVmSet("hudLayer", new VmHudLayer());
    TandemVmSet("GetInkSystem", new VmInk());
    let game = new VmCallGame();
    game.story = new VmCallStory();
    game.story.vmMetres = 300.0;
    TandemVmSet("system:TandemStorySystem", game.story);
    game.phone = new VmGuestPhone();
    TandemVmSet("system:PhoneSystem", game.phone);
    game.dialogue = new TandemDialogue();
    game.dialogue.VmTestGuest(game.story);
    game.scenes = new VmCallScenes();
    game.calls = new VmCallPhone();
    game.calls.Start(GetGameInstance(), game.story);
    game.story.VmCalls(game.calls, game.dialogue, game.scenes);
    game.At(100.0);
    return game;
  }

  public func At(now: Float) -> Void {
    this.now = now;
    TandemVmSetTime(now);
    this.dialogue.Tick(now);
    this.calls.GuestTick();
  }

  public func Host(contact: CName, phase: Int32) -> Void {
    let event: TandemStoryEvent;
    event.kind = 20;
    event.contact = contact;
    event.state = phase;
    this.calls.OnEvent(event);
  }

  public func Line(line: Uint64, seconds: Float, ends: Bool) -> Void {
    let event: TandemStoryEvent;
    event.kind = 30;
    event.line = line;
    event.index = 2;
    event.flags = ends ? 1 : 0;
    event.duration = seconds;
    event.name = "Judy";
    event.text = "Hey.";
    this.dialogue.OnEvent(event);
  }

  public func Hub(options: Int32) -> Void {
    let event: TandemStoryEvent;
    event.kind = 31;
    event.extra = 77;
    event.flags = 1;
    event.index = options;
    this.dialogue.OnEvent(event);
    let i = 0;
    while i < options {
      let option: TandemStoryEvent;
      option.kind = 32;
      option.extra = 77;
      option.index = i;
      option.text = s"option \(i)";
      this.dialogue.OnEvent(option);
      i += 1;
    }
  }

  public func Shown(what: String, why: String) -> Void {
    TandemVmEqualStr(this.phone.vmShown, what, why);
    this.phone.vmShown = "";
  }
}

public abstract class TandemVmTestHostCall {
  // In, out and back, as often as we want; the host hears of none of it.
  public static func TestInOutAndBack() -> Void {
    let game = VmCallGame.New();
    game.Host(n"judy", 1);
    game.Host(n"judy", 2);
    game.At(101.0);
    game.Shown("", "the host's alone until we take it");
    TandemVmEqualStr(game.story.vmSaid, "Phone-HostOnCall; ", "said once");
    TandemVmAssert(game.calls.Choose(true), "taken");
    game.Shown("judy 2; ", "on our phone");
    TandemVmAssert(game.story.InHostCall(), "in it");
    let at = 102.0;
    while at < 110.0 {
      game.At(at);
      game.calls.Choose(false);
      game.Shown("judy 3; ", "hung up");
      TandemVmAssert(!game.story.InHostCall() && game.calls.HostCalls(), "the host's goes on");
      game.calls.Choose(true);
      game.Shown("", "the view closes first");
      game.At(at + 1.1);
      game.Shown("judy 2; ", "back");
      at += 3.0;
    }
    TandemVmEqualStr(game.story.vmSaid, "Phone-HostOnCall; Phone-CallLeft; ", "the way back said once");
    TandemVmEqualInt(TandemVmGetInt("phone action"), 0, "the host was told nothing");
    game.Host(n"judy", 3);
    game.Shown("judy 3; ", "over with the host's");
    TandemVmAssert(!game.calls.Choose(true), "nothing to join");
  }

  // What is being said now, for what is left of it: nothing said before.
  public static func TestBackToWhatIsSaidNow() -> Void {
    let game = VmCallGame.New();
    game.Host(n"judy", 2);
    game.Line(501ul, 2.0, false);
    game.At(103.0);
    game.Line(501ul, 0.0, true);
    game.Line(502ul, 6.0, false);
    game.Hub(2);
    TandemVmAssert(!game.dialogue.VmShows(502ul) && !game.dialogue.HostHubShown(), "out of it: no text, no choice");
    game.scenes.VmCallVoice(502ul, 6000, 103.0);
    game.At(105.0);
    game.calls.Choose(true);
    game.At(105.1);
    TandemVmAssert(game.dialogue.VmShows(502ul) && !game.dialogue.VmShows(501ul), "the line under way, not the one before");
    TandemVmAssert(game.dialogue.HostHubShown(), "the choice that is open");
    TandemVmEqualStr(TandemVmGetStr("voiced"), "502 from 2; ", "its voice from where it is");
    game.calls.Choose(false);
    TandemVmAssert(!game.dialogue.VmShows(502ul) && !game.dialogue.HostHubShown(), "hung up: both gone");
    // The host picked and the line ended while we were out.
    game.Hub(0);
    game.Line(502ul, 0.0, true);
    game.At(107.0);
    game.calls.Choose(true);
    game.At(107.2);
    TandemVmAssert(!game.dialogue.VmShows(502ul) && !game.dialogue.HostHubShown(), "nothing stale");
    game.Line(503ul, 4.0, false);
    TandemVmAssert(game.dialogue.VmShows(503ul), "the next one is ours");
  }

  // Beside the host on its call and not in it: nothing of who calls.
  public static func TestBesideTheHostButOut() -> Void {
    let game = VmCallGame.New();
    game.story.vmMetres = 3.0;
    game.Host(n"judy", 2);
    game.Line(501ul, 9.0, false);
    game.Hub(2);
    game.At(101.0);
    TandemVmAssert(!game.dialogue.VmShows(501ul) && !game.dialogue.HostHubShown(), "its phone is its own");
    // In the host's eyes: what it hears, until we hang up on it.
    game.story.vmWatches = true;
    game.Line(502ul, 9.0, false);
    game.At(102.0);
    TandemVmAssert(game.dialogue.VmShows(502ul) && game.dialogue.HostHubShown(), "in its eyes: as it");
    TandemVmAssert(game.calls.Hears(), "heard");
    game.calls.Choose(false);
    TandemVmAssert(!game.dialogue.VmShows(502ul) && !game.dialogue.HostHubShown(), "hung up, looking on");
  }

  // It ends, or another comes, while we are out or on our way back.
  public static func TestOverWhileOutAndASecondCall() -> Void {
    let game = VmCallGame.New();
    game.Host(n"judy", 2);
    game.calls.Choose(true);
    game.calls.Choose(false);
    game.calls.Choose(true);
    game.Host(n"judy", 3);
    game.At(105.0);
    game.Shown("judy 2; judy 3; ", "over before we were back");
    game.calls.Listen(true);
    game.Host(n"panam", 1);
    game.Shown("panam 1; ", "every call of the host's rings");
    game.Host(n"panam", 2);
    game.calls.Choose(false);
    game.Shown("panam 2; panam 3; ", "this one hung up");
    game.Host(n"judy", 1);
    game.At(107.0);
    game.Shown("judy 1; ", "the next is a new one, no end said of the last");
  }

  // Ours rings: declined, it is off our phone alone.
  public static func TestDeclinedHereRingsOnThere() -> Void {
    let game = VmCallGame.New();
    game.calls.Listen(true);
    game.Host(n"judy", 1);
    game.phone.VmDecline(n"judy");
    game.Shown("judy 1; judy 3; ", "quiet here");
    TandemVmEqualInt(TandemVmGetInt("phone action"), 0, "the host's rings on");
    TandemVmAssert(StrContains(TandemVmGetStr("audio"), "ui_phone_incoming_call_stop"), "no tone goes on");
    game.Host(n"judy", 2);
    game.At(105.0);
    game.Shown("", "the host picked up: still not ours");
  }

  // Down, or on a call of our own: aside, and back by itself. Our own story's
  // call left up by a story that waits: closed.
  public static func TestAsideAndBack() -> Void {
    let game = VmCallGame.New();
    game.Host(n"judy", 2);
    game.calls.Choose(true);
    TandemVmSetInt("we are down", 1);
    game.At(101.0);
    game.Shown("judy 2; judy 3; ", "down: off");
    TandemVmSetInt("we are down", 0);
    game.At(103.0);
    game.Shown("judy 2; ", "up: back");
    game.story.vmApart = true;
    game.phone.vmOwnCall = true;
    game.At(104.0);
    game.Shown("judy 3; ", "our own fixer, apart: one phone, one call");
    game.story.vmApart = false;
    game.At(106.0);
    game.Shown("own closed; judy 2; ", "grouped: our own never ends by itself");
  }

  // The keys: the reject key held hangs up; where the phone does not open (a
  // fight) the phone key does both.
  public static func TestTheKeys() -> Void {
    let game = VmCallGame.New();
    game.Host(n"judy", 2);
    TandemVmAssert(!game.calls.TakesKey(game.phone), "the phone opens: its row");
    game.phone.vmShut = true;
    TandemVmAssert(game.calls.TakesKey(game.phone), "a fight: the key joins");
    game.Shown("judy 2; ", "in");
    game.calls.VmHoldReject();
    game.At(102.0);
    game.Shown("judy 3; ", "the game's own hang-up");
    game.At(104.0);
    TandemVmAssert(game.calls.TakesKey(game.phone), "and back");
    game.Shown("judy 2; ", "in again");
    TandemVmSetInt("we are down", 1);
    TandemVmAssert(!game.calls.TakesKey(game.phone), "down: the key is the way up");
    game.Host(n"judy", 3);
    TandemVmSetInt("we are down", 0);
    TandemVmAssert(!game.calls.TakesKey(game.phone), "no call: the key is the phone's");
  }

  // Our line lost, the session over, the world gone: nothing of it stays.
  public static func TestTheSessionsEnds() -> Void {
    let game = VmCallGame.New();
    game.calls.Listen(true);
    game.Host(n"judy", 2);
    game.Line(501ul, 9.0, false);
    game.calls.Leave(false);
    game.Shown("judy 2; judy 3; ", "the line lost");
    TandemVmAssert(!game.dialogue.VmShows(501ul) && !game.story.InHostCall(), "its text with it");
    TandemVmAssert(game.calls.Listens(), "our choice waits");
    game.At(103.0);
    game.Host(n"judy", 2);
    game.At(105.0);
    game.Shown("judy 2; ", "back in the session, mid-call");
    game.calls.Leave(true);
    game.Shown("judy 3; ", "left");
    TandemVmAssert(!game.calls.Listens(), "the next session asks anew");
    game.At(110.0);
    game.Shown("", "nothing comes back");
  }

  // The phone's rows, by what the host is doing.
  public static func TestTheRows() -> Void {
    let game = VmCallGame.New();
    let rows = new VmCallRows();
    TandemVmEqualStr(rows.Label(1u, 7, true), "Join Rook's call", "out");
    game.Host(n"judy", 2);
    game.calls.Choose(true);
    TandemVmEqualStr(rows.Label(1u, 7, true), "Hang up Rook's call", "in");
    TandemVmAssert(rows.Do(1u, 7), "the row hangs up");
    TandemVmEqualStr(rows.Label(1u, 7, true), "Join Rook's call", "and takes us back");
  }
}

public class VmCallRows extends TandemPhoneContacts {
  public func NameOf(player: Uint32) -> String {
    return "Rook";
  }

  public func Do(player: Uint32, action: Int32) -> Bool {
    return this.VmDoMore(player, action);
  }
}

@addMethod(TandemPhoneContacts)
public func VmDoMore(player: Uint32, action: Int32) -> Bool {
  return this.DoMore(player, action, "Rook");
}

@addMethod(TandemPhone)
public func VmHoldReject() -> Void {
  this.m_key = true;
}
