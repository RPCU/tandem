// scripts/tandem/OwnContent.reds outside the game: a guest's own content
// noted in a session (the open world's check, the journal's queue), and the
// reward guard at home. The rules answer as core/src/owncontent.cpp does;
// the ledger's natives record what they were told.

public abstract class VmStubsOwnContent {
  // The pins the test says our own game just completed.
  public static func TandemStory_OwnWatch(ours: Bool, markers: array<Uint32>, phases: array<Int32>) -> array<Uint32> {
    TandemVmSetStr("ownwatch", s"\(ours) \(ArraySize(markers))");
    let done: array<Uint32>;
    if ours {
      let world = VmOwn.Get();
      done = world.done;
      ArrayClear(world.done);
    }
    return done;
  }

  public static func TandemStory_OwnDone(key: Uint32, gig: Bool, questDone: Bool, now: Float) -> Void {
    ArrayPush(VmOwn.Get().noted, s"\(key):\(gig):\(questDone)");
  }

  public static func TandemStory_OwnQuestPath(id: String) -> String {
    return "";
  }

  public static func TandemStory_OwnJournalTake() -> array<Uint32> {
    let none: array<Uint32>;
    return none;
  }

  public static func TandemStory_OwnTick(now: Float) -> Int32 {
    return VmOwn.Get().rewards;
  }

  public static func TandemStory_OwnClear() -> Void {
    TandemVmSetInt("ownclear", TandemVmGetInt("ownclear") + 1);
  }

  public static func TandemStory_OwnPaidFor(reward: TweakDBID) -> array<Uint32> {
    let keys: array<Uint32>;
    if reward == t"QuestRewards.vm_own" {
      ArrayPush(keys, 12u);
    }
    return keys;
  }

  // own::HomeHolds.
  public static func TandemStory_OwnHomeHolds(sinceApplied: Float, distance: Float) -> Bool {
    if sinceApplied >= 0.0 && sinceApplied <= 120.0 {
      return true;
    }
    return distance >= 0.0 && distance <= 150.0;
  }
}

public class VmOwn {
  public let done: array<Uint32>;
  public let noted: array<String>;
  public let rewards: Int32;

  public static func Get() -> ref<VmOwn> {
    let own = TandemVmGet("own") as VmOwn;
    if !IsDefined(own) {
      own = new VmOwn();
      TandemVmSet("own", own);
    }
    return own;
  }
}

// The story system as our own content reads it: its ledger persisted.
public class VmOwnStory extends TandemStorySystem {
  public let vmPersisted: Int32;

  public func PersistLedger() -> Void {
    this.vmPersisted += 1;
  }
}

@addMethod(TandemOwnContent)
public func VmPin(key: Uint32, at: Vector4) -> Void {
  ArrayPush(this.m_pinKeys, key);
  ArrayPush(this.m_pinAt, at);
}

@addMethod(TandemOwnContent)
public func VmApplied(key: Uint32, at: Float) -> Void {
  ArrayPush(this.m_appliedKeys, key);
  ArrayPush(this.m_appliedAt, at);
}

public class TandemVmTestOwnContent {
  // What our own game completed while ours led is noted once, as an
  // activity (no journal quest known), and the ledger persisted.
  public static func TestWatchNotesOurOwn() -> Void {
    VmScene.Reset();
    let story = new VmOwnStory();
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    let markers: array<Uint32>;
    ArrayPush(markers, 12u);
    let phases: array<Int32>;
    ArrayPush(phases, 0);
    ArrayPush(VmOwn.Get().done, 12u);
    own.Watch(10.0, false, markers, phases);
    TandemVmEqualInt(ArraySize(VmOwn.Get().noted), 0, "another's world led: nothing asked of ours");
    own.Watch(13.0, true, markers, phases);
    TandemVmEqualStr(VmOwn.Get().noted[0], "12:false:false", "noted: an activity, no quest of its own");
    TandemVmEqualInt(story.vmPersisted, 1, "the ledger persisted");
    TandemVmEqualStr(TandemVmGetStr("log"), "own: activity 12 done by our own game apart from the host", "said");
  }

  // The rewards our own world paid, matched: persisted; the leave settles
  // what waits and clears the session's.
  public static func TestTickAndLeave() -> Void {
    VmScene.Reset();
    let story = new VmOwnStory();
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    own.StoryTick(10.0, false, true, true);
    TandemVmEqualInt(story.vmPersisted, 0, "nothing matched: nothing persisted");
    VmOwn.Get().rewards = 1;
    own.StoryTick(11.0, false, true, true);
    TandemVmEqualInt(story.vmPersisted, 1, "a reward matched: persisted");
    own.Leave(12.0);
    TandemVmEqualInt(TandemVmGetInt("ownclear"), 1, "the session's own state cleared");
  }

  // At home a reward our own world paid for a piece is held back a moment
  // after it was made to stand, or at its pin; elsewhere, later, it pays.
  public static func TestHoldsAtItsPin() -> Void {
    VmScene.Reset();
    let story = new VmOwnStory();
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmAssert(!own.Holds(t"QuestRewards.vm_other", 10.0), "a reward of no content of ours pays");
    TandemVmAssert(!own.Holds(t"QuestRewards.vm_own", 10.0), "no pin known, not applied here: it pays");
    own.VmApplied(12u, 100.0);
    TandemVmAssert(own.Holds(t"QuestRewards.vm_own", 150.0), "50 s after it was made to stand: held");
    TandemVmAssert(!own.Holds(t"QuestRewards.vm_own", 300.0), "minutes later, far from its pin: pays");
    own.VmPin(12u, new Vector4(100.0, 0.0, 0.0, 1.0));
    TandemVmAssert(own.Holds(t"QuestRewards.vm_own", 300.0), "100 m from its pin: held");
  }
}
