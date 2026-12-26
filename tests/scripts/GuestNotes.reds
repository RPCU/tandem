// What a guest is told once a session (GuestNotes.reds), and when.

public class VmNotesStory extends TandemStorySystem {
  public let vmApart: Bool;

  public func Grouped() -> Bool {
    return !this.vmApart;
  }

  public func Mirroring() -> Bool {
    return true;
  }

  public func HostPlayer() -> Uint32 {
    return 1u;
  }

  public func NameOf(player: Uint32) -> String {
    return "Judy";
  }
}

// The notes' own way out: what is said, in order.
@replaceMethod(TandemGuestNotes)
private func Say(key: String) -> Void {
  TandemVmSetStr("notes", TandemVmGetStr("notes") + key + " ");
}

public class TandemVmTestGuestNotes {
  private static func New(story: ref<VmNotesStory>) -> ref<TandemGuestNotes> {
    VmScene.Reset();
    TandemVmSetStr("notes", "");
    return TandemGuestNotes.New(story);
  }

  private static func Said(what: String, why: String) -> Void {
    TandemVmEqualStr(TandemVmGetStr("notes"), what, why);
  }

  // The world's note waits for the arrival's loading screen.
  public static func TestTheWorldIsToldOnceBesideTheHost() -> Void {
    let notes = TandemVmTestGuestNotes.New(new VmNotesStory());
    notes.World("HostWorld-In");
    notes.Tick(1.0, false);
    notes.Tick(1.1, true);
    notes.Tick(30.0, true);
    TandemVmTestGuestNotes.Said("", "on our way");
    notes.Tick(31.0, false);
    notes.Tick(31.5, false);
    TandemVmTestGuestNotes.Said("", "the arrival's own word first");
    notes.Tick(32.0, false);
    notes.Tick(40.0, false);
    TandemVmTestGuestNotes.Said("HostWorld-In ", "there: once");
  }

  // The session over before we were there: nothing said of it later.
  public static func TestASessionOverSaysNothing() -> Void {
    let story = new VmNotesStory();
    let notes = TandemVmTestGuestNotes.New(story);
    notes.World("HostWorld-In");
    notes.Forget();
    notes.Tick(2.0, false);
    notes.Tick(9.0, false);
    TandemVmTestGuestNotes.Said("", "forgotten");
  }

  // Apart for a while, once a session; a short drive away is none.
  public static func TestApartIsToldOnce() -> Void {
    let story = new VmNotesStory();
    let notes = TandemVmTestGuestNotes.New(story);
    story.vmApart = true;
    notes.Tick(1.0, false);
    notes.Tick(15.0, false);
    story.vmApart = false;
    notes.Tick(18.0, false);
    story.vmApart = true;
    notes.Tick(20.0, false);
    notes.Tick(39.0, false);
    TandemVmTestGuestNotes.Said("", "not 20 s in a row yet");
    notes.Tick(40.0, false);
    notes.Tick(41.0, false);
    TandemVmTestGuestNotes.Said("Story-OnYourOwn ", "once");
    notes.Forget();
    notes.Tick(60.0, false);
    notes.Tick(80.0, false);
    TandemVmTestGuestNotes.Said("Story-OnYourOwn Story-OnYourOwn ", "and in the next session");
  }

  // Who picks, and our own gig's wait: once each.
  public static func TestTheOthersAreToldOnce() -> Void {
    let notes = TandemVmTestGuestNotes.New(new VmNotesStory());
    notes.HostPicks();
    notes.HostPicks();
    notes.OwnGigWaits();
    notes.OwnGigWaits();
    TandemVmTestGuestNotes.Said("Dialogue-HostPicks Story-OwnGigWaits ", "once each");
  }
}

// What our ledger answers: co-op paid it already, or not ("paid in co-op").
public abstract class VmStubsPaidTwice {
  public static func TandemStory_StoryOn() -> Bool {
    return true;
  }

  public static func TandemStory_OwnRewardKnown(storyOn: Bool, inSession: Bool, lastQuest: Uint32, now: Float, questAt: Float) -> Bool {
    return true;
  }

  public static func TandemStory_CarryOwnPays(lastQuest: Uint32, reward: TweakDBID) -> Bool {
    return TandemVmGetInt("paid in co-op") == 0;
  }
}

public class VmPaidStory extends TandemStorySystem {
  public func Notice(key: String, opt a: String, opt b: String) -> Void {
    TandemVmSetStr("notes", TandemVmGetStr("notes") + key + " ");
  }
}

public class TandemVmTestPaidTwice {
  // A reward of our own story held back says why; one that is paid, nothing.
  public static func TestAHeldBackRewardIsSaid() -> Void {
    VmScene.Reset();
    TandemVmSetStr("notes", "");
    let story = new VmPaidStory();
    TandemVmSetInt("paid in co-op", 0);
    TandemVmAssert(!story.AlreadyRewarded(t"QuestRewards.VmReward"), "ours to have");
    TandemVmEqualStr(TandemVmGetStr("notes"), "", "nothing to say");
    TandemVmSetInt("paid in co-op", 1);
    TandemVmAssert(story.AlreadyRewarded(t"QuestRewards.VmReward"), "had in co-op");
    TandemVmEqualStr(TandemVmGetStr("notes"), "Reward-PaidInCoop ", "said why");
  }
}
