// scripts/tandem/Listen.reds outside the game: a conversation of another
// player's we listen in on (docs/architecture/scene-replay.md §14), its
// cues as the plugin gives them (core/src/listen.cpp) applied here: who is
// voiced, which subtitle is shown, what a held hub or the end does.

// The natives the listener asks, as core answers them (listen::Hears: the
// voice within 40 m, the subtitle within 20 m).
public abstract class VmStubsListen {
  // No voice tone said: each V's line in its body's recording.
  public static func TandemNative_RemoteVoice(player: Uint32) -> Int32 {
    return 0;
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

  public static func TandemStory_VoiceGender(event: ref<IScriptable>, body: Int32) -> Bool {
    return false;
  }

  // A V's line on its puppet's face: the plugin's (engine/lipsync.cpp).
  public static func TandemStory_LipsyncSpeak(speaker: ref<Entity>, line: Uint64, player: Uint32, listen: Bool, body: Int32, seek: Float, voiceLanguage: String) -> Void {
    TandemVmSetInt("lipsyncs", TandemVmGetInt("lipsyncs") + 1);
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
    let none: array<TandemSyncPlayer>;
    return none;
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
    return player == 2u ? "Alan" : "?";
  }

  public func Dialogue() -> ref<TandemDialogue> {
    return this.vmDialogue;
  }
}

// The subtitles the listener shows and hides.
public class VmListenDialogue extends TandemDialogue {
  public let vmShown: array<String>;
  public let vmHidden: array<Uint64>;

  public func ShowListened(line: Uint64, type: Int32, length: Float, name: String, text: String, speaker: ref<GameObject>) -> Void {
    ArrayPush(this.vmShown, s"\(line) \(name): \(text) (type \(type))");
  }

  public func HideListened(line: Uint64) -> Void {
    ArrayPush(this.vmHidden, line);
  }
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

  // Alan's V talks to a vendor 10 m from ours, then 30 m, then 60 m: heard
  // and read, heard only, nothing. Its hub holds the scene: a fallback, once.
  // The end stops its voice and hides its subtitle.
  public static func TestHeardByDistance() -> Void {
    VmScene.Reset();
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("lipsyncs", 0);
    TandemVmSetInt("lipsync stops", 0);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let puppet = VmScene.Npc(7002ul, t"Character.Puppet", new Vector4(0.0, 10.0, 0.0, 1.0));
    let story = new VmListenStory();
    story.vmPuppet = puppet;
    story.vmDialogue = new VmListenDialogue();
    let listen = new TandemListen();
    listen.VmTestStart(story);

    listen.OnEvent(TandemVmTestListen.Event(70, 8, 81ul, 0.0, ""));
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "listen: Alan's conversation 81 begins (play 1,"), "it begins");
    listen.OnEvent(TandemVmTestListen.Event(73, 4, 0ul, 0.0, ""));
    TandemVmEqualStr(listen.Report(), "listen: ours play 0 (0 bodies, 0 faces read); listening to 1 conversation(s), 1 actor(s), 0 voice(s)", "its actor");

    // Alan's V speaks (flags 8), 10 m off: its voice on its puppet, its subtitle.
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 97ul, 0.5, "A beer."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 1, "voiced on its puppet");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "its subtitle shown");
    TandemVmEqualStr(story.vmDialogue.vmShown[0], "97 V: A beer. (type 1)", "the owner's text");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "): voiced, subtitle shown"), "said");

    // 30 m: heard, not read.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 30.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 98ul, 0.0, "Thanks."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "voiced at 30 m");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "no subtitle at 30 m");
    // 60 m: nothing.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 60.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8, 99ul, 0.0, "Bye."));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "not voiced at 60 m");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 1, "no subtitle at 60 m");

    // Its silent pick, 10 m off: read under its name, never voiced.
    TandemVmPlace(puppet, EntityID.FromHash(7002ul), new Vector4(0.0, 10.0, 0.0, 1.0), 0.0);
    listen.OnEvent(TandemVmTestListen.Event(75, 8 | 16, 100ul, 0.0, "[Leave]"));
    TandemVmEqualInt(ArraySize(TandemVmQueued(puppet)), 2, "a pick is not voiced");
    TandemVmEqualInt(ArraySize(story.vmDialogue.vmShown), 2, "a pick is read");
    TandemVmEqualStr(story.vmDialogue.vmShown[1], "100 Alan: [Leave] (type 1)", "under its picker's name");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "listen: Alan picked \"[Leave]\""), "said");

    // Its hub holds it: read, not chosen here; said once.
    listen.OnEvent(TandemVmTestListen.Event(71, 2, 81ul, 0.0, ""));
    listen.OnEvent(TandemVmTestListen.Event(71, 2, 81ul, 0.0, ""));
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "listen hub once");
    TandemVmEqualInt(TandemVmGetInt("lipsyncs"), 2, "each line of its V on its puppet's face");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "listen hub: Alan's conversation"), "the hub's fallback");

    // Over: its voices stop, its subtitles go, nothing of it stays.
    listen.OnEvent(TandemVmTestListen.Event(72, 0, 0ul, 0.0, ""));
    TandemVmEqualStr(listen.Report(), "listen: ours play 0 (0 bodies, 0 faces read); listening to 0 conversation(s), 0 actor(s), 0 voice(s)", "nothing stays");
    TandemVmAssert(ArraySize(story.vmDialogue.vmHidden) >= 2, "its subtitles hidden");
    TandemVmAssert(TandemVmGetInt("lipsync stops") >= 2, "its lines' clips stopped with their voices");
  }
}
