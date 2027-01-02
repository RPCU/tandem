// The host's open choice on a guest's screen as the guest comes and goes
// (Dialogue.reds, FollowHub).

public class VmHubStory extends TandemStorySystem {
  public let vmMetres: Float;
  public let vmPrivate: Bool;

  public func IsGuest() -> Bool {
    return true;
  }

  public func IsHostInSession() -> Bool {
    return false;
  }

  public func InHostCall() -> Bool {
    return false;
  }

  public func HostBusy() -> Bool {
    return this.vmPrivate;
  }

  public func HostPlayer() -> Uint32 {
    return 1u;
  }

  public func DistanceToHost() -> Float {
    return this.vmMetres;
  }
}

// The game's choice widget is not here: whether ours is up is asked of the
// dialogue itself.
@wrapMethod(TandemDialogue)
private func Widget() -> wref<dialogWidgetGameController> {
  if TandemVmGetInt("no choice widget") == 1 {
    return null;
  }
  return wrappedMethod();
}

@addMethod(TandemDialogue)
public func VmTestGuest(story: ref<TandemStorySystem>) -> Void {
  this.m_game = GetGameInstance();
  this.m_story = story;
  this.m_ownListening = true;
}

@addMethod(TandemDialogue)
public func VmShows(line: Uint64) -> Bool {
  return ArrayContains(this.m_lines, line);
}

public class TandemVmTestHostHub {
  private static func Event(kind: Int32, index: Int32, state: Int32) -> TandemStoryEvent {
    let event: TandemStoryEvent;
    event.kind = kind;
    event.player = 1u;
    event.extra = 77;
    event.index = index;
    event.state = state;
    event.text = s"option \(index)";
    return event;
  }

  // The host's choice of two options opens with our V `metres` off.
  private static func Open(story: ref<VmHubStory>, metres: Float) -> ref<TandemDialogue> {
    VmScene.Reset();
    TandemVmSetInt("no choice widget", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    story.vmMetres = metres;
    let dialogue = new TandemDialogue();
    dialogue.VmTestGuest(story);
    dialogue.OnEvent(TandemVmTestHostHub.Event(31, 2, 0));
    dialogue.OnEvent(TandemVmTestHostHub.Event(32, 0, 0));
    dialogue.OnEvent(TandemVmTestHostHub.Event(32, 1, 0));
    return dialogue;
  }

  // The host waits at a choice for a partner on the way (or that has just
  // joined): it is on the partner's screen once there, and goes as it leaves.
  public static func TestTheChoiceWaitsForUs() -> Void {
    let story = new VmHubStory();
    let dialogue = TandemVmTestHostHub.Open(story, 200.0);
    TandemVmAssert(!dialogue.HostHubShown(), "too far");
    story.vmMetres = 7.0;
    dialogue.Tick(1.0);
    TandemVmAssert(dialogue.HostHubShown(), "there: the choice is up");
    story.vmMetres = 11.0;
    dialogue.Tick(2.0);
    TandemVmAssert(dialogue.HostHubShown(), "a step back changes nothing");
    story.vmMetres = -1.0;
    dialogue.Tick(3.0);
    TandemVmAssert(dialogue.HostHubShown(), "nor the host's body gone for a moment");
    story.vmMetres = 13.0;
    dialogue.Tick(4.0);
    TandemVmAssert(!dialogue.HostHubShown(), "walked off");
    story.vmMetres = 5.0;
    dialogue.Tick(5.0);
    TandemVmAssert(dialogue.HostHubShown(), "and back");
  }

  // A silent pick has no end of its own: it goes by itself.
  public static func TestASilentPickGoes() -> Void {
    let story = new VmHubStory();
    let dialogue = TandemVmTestHostHub.Open(story, 5.0);
    dialogue.Tick(10.0);
    dialogue.ShowListened(501ul, 1, 2.5, "V", "[Smile.]", null);
    TandemVmAssert(dialogue.VmShows(501ul), "read");
    dialogue.Tick(12.0);
    TandemVmAssert(dialogue.VmShows(501ul), "its time");
    dialogue.Tick(13.6);
    TandemVmAssert(!dialogue.VmShows(501ul), "gone");
  }

  // The host at a mirror: its own business.
  public static func TestAMirrorIsTheHosts() -> Void {
    let story = new VmHubStory();
    let dialogue = TandemVmTestHostHub.Open(story, 200.0);
    let event = TandemVmTestHostHub.Event(32, 1, 0);
    dialogue.OnEvent(TandemVmTestHostHub.Event(31, 2, 0));
    event.text = "[Smile.]";
    dialogue.OnEvent(event);
    event.text = "[Stop looking.]";
    dialogue.OnEvent(event);
    story.vmMetres = 3.0;
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "not ours");
  }

  // Nobody in talk with the host (kHubAlone): not ours, whatever its words.
  public static func TestNobodyToTalkTo() -> Void {
    let story = new VmHubStory();
    let dialogue = TandemVmTestHostHub.Open(story, 200.0);
    let open = TandemVmTestHostHub.Event(31, 2, 0);
    open.flags = 2;
    dialogue.OnEvent(open);
    dialogue.OnEvent(TandemVmTestHostHub.Event(32, 0, 0));
    dialogue.OnEvent(TandemVmTestHostHub.Event(32, 1, 0));
    story.vmMetres = 3.0;
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "not ours");
    TandemVmAssert(!TandemDialogue.InTalk(50.0, 0.0), "nobody spoke yet");
    TandemVmAssert(TandemDialogue.InTalk(50.0, 25.0), "in talk");
    TandemVmAssert(!TandemDialogue.InTalk(50.0, 15.0), "long over");
  }

  // Picked, or closed: it never comes back.
  public static func TestAPickedOneIsOver() -> Void {
    let story = new VmHubStory();
    let dialogue = TandemVmTestHostHub.Open(story, 5.0);
    TandemVmAssert(dialogue.HostHubShown(), "up");
    dialogue.OnEvent(TandemVmTestHostHub.Event(33, 0, 2));
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "the host picked");
    dialogue = TandemVmTestHostHub.Open(story, 200.0);
    dialogue.OnEvent(TandemVmTestHostHub.Event(31, 0, 0));
    story.vmMetres = 5.0;
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "closed before we came");
    dialogue = TandemVmTestHostHub.Open(story, 200.0);
    dialogue.Close();
    story.vmMetres = 5.0;
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "the session left");
  }

  // The host's private scene is nobody else's, however near.
  public static func TestAPrivateOneStaysHid() -> Void {
    let story = new VmHubStory();
    story.vmPrivate = true;
    let dialogue = TandemVmTestHostHub.Open(story, 5.0);
    dialogue.Tick(1.0);
    TandemVmAssert(!dialogue.HostHubShown(), "private");
  }
}

public abstract class VmStubsHostHub {
  public static func TandemStory_StandInLine(line: Uint64) -> Uint64 {
    return line + 1000ul;
  }

  public static func TandemStory_SpectateWatching() -> Bool {
    return false;
  }

  public static func TandemStory_SendCursor(hub: Int32, index: Int32, kind: Int32) -> Void {}

  public static func TandemStory_ChoiceDrawFailed(why: Int32, since: Float) -> Bool {
    return false;
  }
}
