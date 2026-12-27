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

  // The ledger's own content: a gig made to stand here (21), a gig not yet
  // (22), an activity made to stand (23).
  public static func TandemStory_OwnKeys() -> array<Uint32> {
    let keys: array<Uint32>;
    if TandemVmGetInt("own keys") > 0 {
      ArrayPush(keys, 21u);
      ArrayPush(keys, 22u);
      ArrayPush(keys, 23u);
    }
    return keys;
  }

  public static func TandemStory_OwnStateOf(key: Uint32) -> Int32 {
    if key == 21u {
      return 1 | 2 | 4 | 8;
    }
    return key == 22u ? 1 | 2 | 4 : (key == 23u ? 1 | 8 : 0);
  }

  // The hook told: the ids, how many times.
  public static func TandemStory_OwnGigsApart(ids: array<String>) -> Int32 {
    let text = "";
    for id in ids {
      text += StrLen(text) > 0 ? s",\(id)" : id;
    }
    TandemVmSetStr("gigs apart", text);
    TandemVmSetInt("gigs apart told", TandemVmGetInt("gigs apart told") + 1);
    return ArraySize(ids);
  }

  // own::GigHold (tests/owncontent_test.cpp): the gig the test has under way
  // ("own gig"), held while the test says so ("own gig holds").
  public static func TandemStory_OwnGigUnderWay() -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("own gig"));
  }

  public static func TandemStory_OwnGigHolds(x: Float, y: Float, z: Float, active: Bool, hostScene: Bool, now: Float) -> Bool {
    return TandemVmGetInt("own gig holds") == 1;
  }

  public static func TandemRegions_Hold(held: Bool) -> Void {
    TandemVmSetStr("region held", TandemVmGetStr("region held") + (held ? "on " : "off "));
  }

  public static func TandemStory_OwnPeople(id: String) -> array<String> {
    let people: array<String>;
    if StrLen(id) > 0 && TandemVmGetInt("own people") == 1 {
      ArrayPush(people, "c #vm_com");
      ArrayPush(people, "s #vm_car");
    }
    return people;
  }

  // own::PeopleGo.
  public static func TandemStory_OwnPeopleGo(bodies: Int32, nearest: Float, seen: Bool) -> Bool {
    return bodies <= 0 || !seen && nearest >= 40.0;
  }

  // own::HomeHolds.
  public static func TandemStory_OwnHomeHolds(sinceApplied: Float, distance: Float) -> Bool {
    if sinceApplied >= 0.0 && sinceApplied <= 120.0 {
      return true;
    }
    return distance >= 0.0 && distance <= 150.0;
  }
}

// How they stand as the test says ("people": entries on, "bodies", how near
// and seen), and who was asked off.
@replaceMethod(TandemOwnContent)
private func LookAt(people: String) -> ref<TandemPeopleLook> {
  let look = new TandemPeopleLook();
  look.on = TandemVmGetInt("people");
  look.ids = 5;
  look.bodies = TandemVmGetInt("bodies");
  look.nearest = Cast<Float>(TandemVmGetInt("nearest"));
  look.seen = TandemVmGetInt("seen") == 1;
  return look;
}

@replaceMethod(TandemOwnContent)
private func SwitchOff(people: String) -> Bool {
  TandemVmSetStr("sent away", TandemVmGetStr("sent away") + people + "; ");
  return TandemVmGetInt("switch off") == 0;
}

@addMethod(TandemOwnContent)
public func VmPeople(id: String, now: Float) -> Void {
  this.NotePeople(id);
  this.SendAway(now);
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
  public let vmHostDid: Bool;

  public func HostDid(questHash: Uint32) -> Bool {
    return this.vmHostDid;
  }

  public func DistanceToHost() -> Float {
    return -1.0;
  }

  public func PersistLedger() -> Void {
    this.vmPersisted += 1;
  }
}

@addMethod(TandemStorySystem)
public func VmJournal() -> Void {
  this.m_journal = GameInstance.GetJournalManager(GetGameInstance());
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
  // A gig of ours under way: the region held once, let go once, and let go
  // with the session.
  public static func TestAGigUnderWayHoldsTheRegion() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetStr("region held", "");
    let own = new TandemOwnContent();
    let story = new VmOwnStory();
    own.Start(GetGameInstance(), story);
    own.StoryTick(1.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("region held"), "", "no gig: nothing said");
    // One the host has too, not done: it waits (the host's own copy would
    // start over ours, seen in game 2026-12-26).
    TandemVmSetInt("own gig", 7);
    TandemVmSetInt("own gig holds", 1);
    story.vmHostDid = false;
    own.StoryTick(1.5, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("region held"), "", "not done by the host: never held");
    story.vmHostDid = true;
    TandemVmSetInt("own gig", 7);
    TandemVmSetInt("own gig holds", 1);
    own.StoryTick(2.0, false, true, true);
    own.StoryTick(3.0, false, true, false);
    TandemVmEqualStr(TandemVmGetStr("region held"), "on ", "held, once, the host near or not");
    TandemVmSetInt("own gig holds", 0);
    own.StoryTick(4.0, false, true, true);
    TandemVmEqualStr(TandemVmGetStr("region held"), "on off ", "over");
    TandemVmSetInt("own gig holds", 1);
    own.StoryTick(5.0, false, true, true);
    own.Leave(6.0);
    TandemVmEqualStr(TandemVmGetStr("region held"), "on off on off ", "let go with the session");
    TandemVmSetInt("own gig", 0);
    TandemVmSetInt("own gig holds", 0);
  }

  // An activity done in co-op stands at home: its people are asked off while
  // our V cannot see them vanish, whatever the engine's ids say, and until
  // they are off.
  public static func TestItsPeopleAreSentAwayUnseen() -> Void {
    VmScene.Reset();
    TandemVmSetStr("sent away", "");
    TandemVmSetInt("own people", 1);
    TandemVmSetInt("people", 5);
    TandemVmSetInt("bodies", 5);
    TandemVmSetInt("nearest", 74);
    TandemVmSetInt("seen", 1);
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), new VmOwnStory());
    own.VmPeople("ma_vm", 1.0);
    TandemVmEqualStr(TandemVmGetStr("sent away"), "", "in the picture: left");
    TandemVmSetInt("seen", 0);
    own.VmPeople("ma_vm", 2.0);
    TandemVmEqualStr(TandemVmGetStr("sent away"), "", "looked at every 2 s");
    own.VmPeople("ma_vm", 3.5);
    TandemVmEqualStr(TandemVmGetStr("sent away"), "s #vm_car; c #vm_com; ", "our V turned its back: asked off");
    // The engine's ids stay 5 with no body here (own-hustle-gone 2026-12-27):
    // no sign, so still asked while it is on.
    TandemVmSetInt("bodies", 0);
    own.VmPeople("ma_vm", 6.0);
    TandemVmEqualStr(TandemVmGetStr("sent away"), "s #vm_car; c #vm_com; s #vm_car; c #vm_com; ", "still on: asked again");
    TandemVmSetInt("people", 0);
    own.VmPeople("ma_vm", 8.5);
    own.VmPeople("ma_vm", 11.0);
    TandemVmEqualStr(TandemVmGetStr("sent away"), "s #vm_car; c #vm_com; s #vm_car; c #vm_com; ", "off: nothing more");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "2 community(ies) and spawner(s) switched off, 0 still to see to"), "said: " + TandemVmGetStr("log"));
    TandemVmSetInt("own people", 0);
  }

  // One the engine never lets go is left, said, not asked for ever.
  public static func TestOneThatStaysIsSaid() -> Void {
    VmScene.Reset();
    TandemVmSetStr("sent away", "");
    TandemVmSetStr("fallback", "");
    TandemVmSetInt("own people", 1);
    TandemVmSetInt("people", 1);
    TandemVmSetInt("bodies", 0);
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), new VmOwnStory());
    let i = 0;
    while i < 20 {
      own.VmPeople("ma_vm", Cast<Float>(i) * 2.5 + 1.0);
      i += 1;
    }
    TandemVmEqualInt(StrLen(TandemVmGetStr("sent away")), 15 * StrLen("s #vm_car; c #vm_com; "), "asked 15 times each");
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "asked off 15 times"), TandemVmGetStr("fallback"));
    TandemVmSetInt("own people", 0);
  }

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
  // The gigs done apart that stand here (the ledger's, made to stand) go to
  // the quest node hook by their journal id when the record's ledger came
  // (the attach told the save's own), once the journal answers, once. A
  // gig not yet standing, an activity, are not among them.
  public static func TestGigsDoneApartToldOnce() -> Void {
    VmScene.Reset();
    TandemVmSetInt("own keys", 1);
    TandemVmSetInt("gigs apart told", 0);
    TandemVmSetStr("gigs apart", "");
    let story = new VmOwnStory();
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    own.StoryTick(1.0, false, false, false);
    TandemVmEqualInt(TandemVmGetInt("gigs apart told"), 0, "the attach told them: nothing due");
    own.Again();
    own.StoryTick(1.5, false, false, false);
    TandemVmEqualInt(TandemVmGetInt("gigs apart told"), 0, "no journal yet: not told");
    story.VmJournal();
    let gig = new VmJournalEntry();
    TandemVmSetNative(gig, "hash", ToVariant(21));
    TandemVmSetNative(gig, "id", ToVariant("sts_vm_01"));
    TandemVmSet("journal:21", gig);
    own.StoryTick(2.0, false, false, false);
    TandemVmEqualInt(TandemVmGetInt("gigs apart told"), 1, "the ledger came: told once the journal answers");
    TandemVmEqualStr(TandemVmGetStr("gigs apart"), "sts_vm_01", "the gig that stands, by its journal id");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "own: 1 gig(s) done apart stand here: 1 with their quest phases refused"), "said");
    own.StoryTick(3.0, false, false, false);
    TandemVmEqualInt(TandemVmGetInt("gigs apart told"), 1, "once");
    own.Again();
    own.StoryTick(4.0, false, false, false);
    TandemVmEqualInt(TandemVmGetInt("gigs apart told"), 2, "the ledger came again: told again");
    TandemVmSetInt("own keys", 0);
  }
}
