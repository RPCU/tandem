// scripts/tandem/Listen.reds outside the game: a conversation of another
// player's we listen in on (docs/architecture/scene-replay.md §14), its
// cues as the plugin gives them (core/src/listen.cpp) applied here: who is
// voiced, which subtitle is shown, what a held hub or the end does.

// The natives the listener asks, as core answers them (listen::Hears: the
// voice within 40 m, the subtitle within 20 m).
public abstract class VmStubsListen {
  // A V's voice tone as its look says it ("voice tone", 0: no look heard),
  // else its body in the session (lipsync::SpeakingVoice).
  public static func TandemNative_RemoteVoice(player: Uint32, body: Int32) -> Int32 {
    let tone = TandemVmGetInt("voice tone");
    return tone == 1 || tone == 2 ? tone : (body == 1 || body == 2 ? body : 0);
  }

  public static func TandemStory_ListenHears(metres: Float) -> Int32 {
    if metres < 0.0 {
      return 0;
    }
    return (metres <= 40.0 ? 1 : 0) | (metres <= 20.0 ? 2 : 0);
  }

  public static func TandemStory_LineId(line: Uint64) -> CRUID {
    let id: CRUID;
    return id;
  }

  // The recording a V's line plays in: the voice it was given.
  public static func TandemStory_VoiceGender(event: ref<IScriptable>, body: Int32) -> Bool {
    TandemVmSetInt("voice gender", body);
    return false;
  }

  // A V's line on its puppet's face: the plugin's (engine/lipsync.cpp), and
  // the voice whose clip it tries first.
  public static func TandemStory_LipsyncSpeak(speaker: ref<Entity>, line: Uint64, player: Uint32, listen: Bool, ownClip: Bool, voice: Int32, seek: Float, length: Float, voiceLanguage: String) -> Void {
    TandemVmSetInt("lipsyncs", TandemVmGetInt("lipsyncs") + 1);
    TandemVmSetInt("lipsync voice", voice);
  }

  public static func TandemStory_LipsyncStop(speaker: EntityID, line: Uint64) -> Void {
    TandemVmSetInt("lipsync stops", TandemVmGetInt("lipsync stops") + 1);
  }

  // The voice language: not read here (the plugin's stub takes "").
  public static func UserSettings_GetVar(groupPath: CName, varName: CName) -> ref<ConfigVar> {
    return null;
  }

  // Each line heard for the first time (presence::HeardLines).
  public static func TandemPresence_FirstVoicing(line: Uint64) -> Bool {
    return true;
  }

  public static func TandemSync_Players() -> array<TandemSyncPlayer> {
    // (TandemVmSetInt("a player in it", N): one player besides us, none until set)
    let players: array<TandemSyncPlayer>;
    if TandemVmGetInt("a player in it") != 0 {
      let info: TandemSyncPlayer;
      info.player = Cast<Uint32>(TandemVmGetInt("a player in it"));
      info.name = "Rook";
      info.body = 1;
      ArrayPush(players, info);
    }
    return players;
  }
}

// The story system as the listener asks it: player 2's puppet, its name.
public class VmListenStory extends TandemStorySystem {
  public let vmPuppet: ref<GameObject>;
  public let vmDialogue: ref<VmListenDialogue>;

  public func PuppetOf(player: Uint32) -> ref<GameObject> {
    return player == 2u ? this.vmPuppet : null;
  }

  public func NameOf(player: Uint32) -> String {
    return player == 2u ? "Rook" : "?";
  }

  public func Dialogue() -> ref<TandemDialogue> {
    return this.vmDialogue;
  }
}

// The subtitles the listener shows and hides.
public class VmListenDialogue extends TandemDialogue {
  // Our hub as the choice widget draws it (none: no option in it).
  public let vmDrawn: ListChoiceHubData;

  public func DrawnHub(out hub: ListChoiceHubData) -> Bool {
    hub = this.vmDrawn;
    return ArraySize(this.vmDrawn.choices) > 0;
  }

  public let vmShown: array<String>;
  public let vmHidden: array<Uint64>;

  public func ShowListened(line: Uint64, type: Int32, length: Float, name: String, text: String, speaker: ref<GameObject>) -> Void {
    ArrayPush(this.vmShown, s"\(line) \(name): \(text) (type \(type))");
  }

  public func HideListened(line: Uint64) -> Void {
    ArrayPush(this.vmHidden, line);
  }
}

// The hub's wait alone (Tick also draws the actors).
@addMethod(TandemListen)
public func VmTestHubTick(now: Float) -> Void {
  this.HubTick(now);
}

@addMethod(TandemListen)
public func VmTestStart(story: ref<TandemStorySystem>) -> Void {
  this.m_game = GetGameInstance();
  this.m_story = story;
  this.m_mode = 1;
}

public class TandemVmTestListen {
  private static func Event(kind: Int32, flags: Int32, line: Uint64, duration: Float, text: String) -> TandemStoryEvent {
    let event: TandemStoryEvent;
    event.kind = kind;
    event.player = 2u;
    event.hash = 1u;
    event.flags = flags;
    event.line = line;
    event.duration = duration;
    event.index = 3000;
    event.state = 1;
    event.name = "V";
    event.text = text;
    return event;
  }

  // Rook's V talks to a vendor 10 m from ours, then 30 m, then 60 m: heard
  // and read, heard only, nothing. Its hub holds the scene: a fallback, once.
  // The end stops its voice and hides its subtitle.
  public static func TestHeardByDistance() -> Void {
    VmScene.Reset();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("lipsyncs", 0);
    TandemVmSetInt("lipsync stops", 0);
    TandemVmSetInt("voice tone", 0);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let puppet = VmScene.Npc(7002ul, t"Character.Puppet", new Vector4(0.0, 10.0, 0.0, 1.0));
    let story = new VmListenStory();
    story.vmPuppet = puppet;
    story.vmDialogue = new VmListenDialogue();
    let listen = new TandemListen();
    listen.VmTestStart(story);

    listen.OnEvent(TandemVmTestListen.Event(70, 8, 81ul, 0.0, ""));
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "listen: Rook's conversation 81 begins (play 1,"), "it begins");
    listen.OnEvent(TandemVmTestListen.Event(73, 4, 0ul, 0.0, ""));
    TandemVmEqualStr(listen.Report(), "listen: ours play 0 (0 bodies, 0 faces read); listening to 1 conversation(s), 1 actor(s), 0 voice(s)", "its actor");

    // Rook's V speaks (flags 8), 10 m off: its voice on its puppet, its subtitle.
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 97ul, 0.5, "A beer."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 1, "voiced on its puppet");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "its subtitle shown");
    TandemVmEqualStr(story.vmDialogue.vmShown[0], "97 V: A beer. (type 1)", "the owner's text");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "): voiced, subtitle shown"), "said");

    // 18 m: heard, not read.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 18.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 98ul, 0.0, "Thanks."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "voiced at 18 m");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "no subtitle at 18 m");
    // 60 m: nothing.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 60.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 99ul, 0.0, "Bye."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "not voiced at 60 m");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "no subtitle at 60 m");

    // Its silent pick, 10 m off: read under its name, never voiced.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 10.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8 | 16, 100ul, 0.0, "Leave it."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "a pick is not voiced");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 2, "a pick is read");
    TandemVmEqualStr(story.vmDialogue.vmShown[1], "100 Rook: Leave it. (type 1)", "under its picker's name");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "listen: Rook picked \"Leave it.\""), "said");

    // Its hub holds it: read, not chosen here; said once, after 2 s without
    // the host's hub shown here (HubTick, on the story's tick, at any
    // distance).
    listen.OnEvent(TandemVmTestListen.Event(71, 2, 81ul, 0.0, ""));
    listen.OnEvent(TandemVmTestListen.Event(71, 2, 81ul, 0.0, ""));
    listen.VmTestHubTick(1.0);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "the host's hub may still show");
    listen.VmTestHubTick(2.5);
    listen.VmTestHubTick(3.0);
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "listen hub once");
    TandemVmEqualInt(TandemVmGetInt("lipsyncs"), 2, "each line of its V on its puppet's face");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "listen hub: Rook's conversation"), "the hub's fallback");

    // Over: its voices stop, its subtitles go, nothing of it stays.
    listen.OnEvent(TandemVmTestListen.Event(72, 0, 0ul, 0.0, ""));
    TandemVmEqualStr(listen.Report(), "listen: ours play 0 (0 bodies, 0 faces read); listening to 0 conversation(s), 0 actor(s), 0 voice(s)", "nothing stays");
    TandemVmAssert(ArraySize(story.vmDialogue.vmHidden) >= 2, "its subtitles hidden");
    TandemVmAssert(TandemVmGetInt("lipsync stops") >= 2, "its lines' clips stopped with their voices");
  }
  // Rook's V has a male body and speaks with the female voice (its look's
  // voice tone, protocol 55): its line plays in her recording and its
  // mouth tries her clip first, not its body's.
  public static func TestVoiceToneNotBody() -> Void {
    VmScene.Reset();
    TandemVmSetInt("lipsyncs", 0);
    TandemVmSetInt("voice gender", 0);
    TandemVmSetInt("lipsync voice", 0);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let puppet = VmScene.Npc(7002ul, t"Character.Puppet", new Vector4(0.0, 5.0, 0.0, 1.0));
    let story = new VmListenStory();
    story.vmPuppet = puppet;
    story.vmDialogue = new VmListenDialogue();
    let listen = new TandemListen();
    listen.VmTestStart(story);
    listen.OnEvent(TandemVmTestListen.Event(70, 8, 81ul, 0.0, ""));

    // No look heard (and no body known here): neither voice forced.
    TandemVmSetInt("voice tone", 0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 97ul, 0.0, "A beer."));
    TandemVmEqualInt(TandemVmGetInt("lipsyncs"), 1, "its line on its face");
    TandemVmEqualInt(TandemVmGetInt("lipsync voice"), 0, "no voice known: the plugin's own pick");

    // Its look says the female voice: her recording, her clip.
    TandemVmSetInt("voice tone", 1);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 98ul, 0.0, "Thanks."));
    TandemVmEqualInt(TandemVmGetInt("lipsyncs"), 2, "its second line on its face");
    TandemVmEqualInt(TandemVmGetInt("voice gender"), 1, "its line in the female recording");
    TandemVmEqualInt(TandemVmGetInt("lipsync voice"), 1, "its mouth follows the female clip");

    listen.OnEvent(TandemVmTestListen.Event(72, 0, 0ul, 0.0, ""));
    TandemVmSetInt("voice tone", 0);
  }

  // The host's hub, off the board and drawn by the choice widget
  // (pair-listen-host, 2026-12-25: "0 option(s)" with five on the screen):
  // counted once, on the board too or not.
  public static func TestChoicesCountsOurHeldHub() -> Void {
    VmScene.Reset();
    let story = new VmListenStory();
    story.vmDialogue = new VmListenDialogue();
    TandemVmSet("system:TandemStorySystem", story);
    let game = GetGameInstance();
    let hubs: DialogChoiceHubs;
    let defs = GetAllBlackboardDefs().UIInteractions;
    GameInstance.GetBlackboardSystem(game).Get(defs).SetVariant(defs.DialogChoiceHubs, ToVariant(hubs), true);
    TandemListen.Choices(game);
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "choices = 0 option(s) in 0 hub(s), 0 repeated"), "none");
    let first: ListChoiceData;
    first.localizedName = "How's biz?";
    let second: ListChoiceData;
    second.localizedName = "Later.";
    story.vmDialogue.vmDrawn.id = 7700020;
    ArrayPush(story.vmDialogue.vmDrawn.choices, first);
    ArrayPush(story.vmDialogue.vmDrawn.choices, second);
    TandemListen.Choices(game);
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "choices = 2 option(s) in 1 hub(s), 0 repeated: 7700020 2"), "ours, drawn");
    ArrayPush(hubs.choiceHubs, story.vmDialogue.vmDrawn);
    GameInstance.GetBlackboardSystem(game).Get(defs).SetVariant(defs.DialogChoiceHubs, ToVariant(hubs), true);
    TandemVmSetStr("log", "");
    TandemListen.Choices(game);
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "choices = 2 option(s) in 1 hub(s), 0 repeated: 7700020 2"), "once, on the board too");
  }
}
