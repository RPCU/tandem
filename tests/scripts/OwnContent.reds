// scripts/tandem/OwnContent.reds outside the game: a guest's own content
// noted in a session (the open world's check, the journal's queue), and the
// reward guard at home. The rules answer as core/src/owncontent.cpp does;
// the ledger's natives record what they were told.

public abstract class VmStubsOwnContent {
  // A quest's facts by their text.
  public static func QuestsSystem_GetFactStr(factName: String) -> Int32 {
    return TandemVmGetInt("fact " + factName);
  }

  public static func QuestsSystem_SetFactStr(factName: String, value: Int32) -> Void {
    TandemVmSetInt("fact " + factName, value);
  }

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
    // One activity done in co-op (OwnStateOf: "own state").
    if TandemVmGetInt("own piece") > 0 {
      ArrayPush(keys, 31u);
    }
    return keys;
  }

  public static func TandemStory_OwnApplied(key: Uint32) -> Void {
    TandemVmSetInt("own state", TandemVmGetInt("own state") | 8);
  }

  public static func TandemStory_OwnKnown(id: String) -> Bool {
    return true;
  }

  public static func TandemStory_OwnFacts(id: String) -> array<String> {
    let facts: array<String>;
    if Equals(id, "ma_vm_31") && TandemVmGetInt("own no facts") == 0 {
      ArrayPush(facts, "ma_vm_31_finished");
    }
    return facts;
  }

  // own::StepAtHome.
  public static func TandemStory_OwnHomeStep(applied: Bool, pinFound: Bool, tries: Int32) -> Int32 {
    if !pinFound && tries < 12 {
      return 0;
    }
    return applied ? 1 : 2;
  }

  public static func TandemStory_OwnStateOf(key: Uint32) -> Int32 {
    if key == 31u {
      return 1 | TandemVmGetInt("own state");
    }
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
public func VmSolo() -> Bool {
  this.m_playing = true;
  return this.Solo();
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

  // Our own world: the piece's pin (its phase: 1 open), its fact, a story
  // that reads the journal; `state` as the ledger has it.
  public static func AtHome(phase: Int32, state: Int32) -> ref<VmOwnStory> {
    VmScene.Reset();
    let mappins = new VmMappins();
    TandemVmSet("GetMappinSystem", mappins);
    mappins.Pin(31u, gamedataMappinVariant.MinorActivityVariant, phase);
    GameInstance.GetQuestsSystem(GetGameInstance()).SetFactStr("ma_vm_31_finished", 0);
    TandemVmSetInt("own piece", 1);
    TandemVmSetInt("own state", state);
    TandemVmSetInt("own people", 0);
    let story = new VmOwnStory();
    story.VmJournal();
    let entry = new VmJournalEntry();
    TandemVmSetNative(entry, "hash", ToVariant(31));
    TandemVmSetNative(entry, "id", ToVariant("ma_vm_31"));
    TandemVmSet("journal:31", entry);
    return story;
  }

  public static func ThePin() -> ref<VmPin> {
    let mappins = TandemVmGet("GetMappinSystem") as VmMappins;
    return mappins.vmPins[0] as VmPin;
  }

  private static func Fact() -> Int32 {
    return GameInstance.GetQuestsSystem(GetGameInstance()).GetFactStr("ma_vm_31_finished");
  }

  // The leave, a pass, then the load of our own save (own-hustle-saved,
  // 2026-12-27 13:58): nothing is counted in the host's world, whose pin reads
  // done; our own world gets it.
  public static func TestStandsOnlyInOurOwnWorld() -> Void {
    let story = TandemVmTestOwnContent.AtHome(0, 0);
    TandemVmSetInt("tripHome", 1);
    TandemVmAssert(!story.VmSolo(), "the host's world still in memory: not at home");
    let theirs = new TandemOwnContent();
    theirs.Start(GetGameInstance(), story);
    theirs.StoryTick(1.0, story.VmSolo(), false, false);
    TandemVmEqualInt(TandemVmGetInt("own state"), 0, "not counted there");
    // Our own save loaded: open in it.
    story = TandemVmTestOwnContent.AtHome(1, TandemVmGetInt("own state"));
    TandemVmSetInt("tripHome", 0);
    TandemVmAssert(story.VmSolo(), "our own world: at home");
    let ours = new TandemOwnContent();
    ours.Start(GetGameInstance(), story);
    ours.StoryTick(1.0, story.VmSolo(), false, false);
    TandemVmEqualInt(TandemVmTestOwnContent.ThePin().vmPhase, 0, "its pin done");
    TandemVmEqualInt(TandemVmTestOwnContent.Fact(), 1, "its fact set");
    TandemVmEqualInt(TandemVmGetInt("own state"), 8, "counted");
    TandemVmEqualInt(story.vmPersisted, 1, "in the save");
    TandemVmAssert(ours.AtRest(), "nothing left to do");
    TandemVmSetInt("own piece", 0);
  }

  // Counted by a save, open in its world (the fault's own saves): put right.
  public static func TestCountedButOpenIsPutRight() -> Void {
    let story = TandemVmTestOwnContent.AtHome(1, 8);
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    own.StoryTick(1.0, true, false, false);
    TandemVmEqualInt(TandemVmTestOwnContent.ThePin().vmPhase, 0, "its pin done");
    TandemVmEqualInt(TandemVmTestOwnContent.Fact(), 1, "its fact set");
    // One that stands is left alone.
    story = TandemVmTestOwnContent.AtHome(0, 8);
    own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    own.StoryTick(1.0, true, false, false);
    TandemVmEqualInt(TandemVmTestOwnContent.Fact(), 0, "nothing set again");
    TandemVmEqualInt(story.vmPersisted, 0, "nor counted again");
    TandemVmSetInt("own piece", 0);
  }

  // No pin of it on our map (a gig's our world does not show): its facts and
  // its journal quest decide, in the pass that gives the pin up, the last one
  // of the load. With nothing to read it stays uncounted.
  public static func TestNoPinItsFactsDecide() -> Void {
    let story = TandemVmTestOwnContent.AtHome(1, 0);
    ArrayClear((TandemVmGet("GetMappinSystem") as VmMappins).vmPins);
    TandemVmSetInt("own people", 1);
    TandemVmSetInt("people", 5);
    TandemVmSetInt("bodies", 0);
    TandemVmSetStr("sent away", "");
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    let i = 0;
    while i < 11 {
      own.StoryTick(1.0 + Cast<Float>(i) * 5.5, true, false, false);
      i += 1;
    }
    TandemVmEqualInt(TandemVmTestOwnContent.Fact(), 0, "its pin waited for");
    own.StoryTick(61.5, true, false, false);
    TandemVmEqualInt(TandemVmTestOwnContent.Fact(), 1, "given up: its fact set");
    TandemVmEqualInt(TandemVmGetInt("own state"), 8, "counted by its fact");
    TandemVmEqualInt(story.vmPersisted, 1, "in the save");
    TandemVmEqualStr(TandemVmGetStr("sent away"), "s #vm_car; c #vm_com; ", "its people sent away");
    // Nothing of it can be read here: no fact known, no quest, no pin.
    story = TandemVmTestOwnContent.AtHome(1, 0);
    ArrayClear((TandemVmGet("GetMappinSystem") as VmMappins).vmPins);
    TandemVmSetInt("own no facts", 1);
    own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    i = 0;
    while i < 13 {
      own.StoryTick(1.0 + Cast<Float>(i) * 5.5, true, false, false);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("own state"), 0, "nothing to read: not counted");
    TandemVmSetInt("own no facts", 0);
    TandemVmSetInt("own piece", 0);
    TandemVmSetInt("own people", 0);
  }

  // A pin that would not take done: not counted, its people left, tried again
  // in this load for a minute and at the next.
  public static func TestNotCountedUntilItReadsDone() -> Void {
    let story = TandemVmTestOwnContent.AtHome(1, 0);
    TandemVmTestOwnContent.ThePin().vmRefuses = true;
    TandemVmSetInt("own people", 1);
    TandemVmSetInt("people", 5);
    TandemVmSetInt("bodies", 0);
    TandemVmSetStr("sent away", "");
    let own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    own.StoryTick(1.0, true, false, false);
    TandemVmEqualInt(TandemVmGetInt("own state"), 0, "not counted");
    TandemVmEqualStr(TandemVmGetStr("sent away"), "", "the place is not emptied");
    TandemVmAssert(!own.AtRest(), "asked again");
    TandemVmTestOwnContent.ThePin().vmRefuses = false;
    own.StoryTick(6.5, true, false, false);
    TandemVmEqualInt(TandemVmGetInt("own state"), 8, "counted once it reads done");
    TandemVmEqualStr(TandemVmGetStr("sent away"), "s #vm_car; c #vm_com; ", "and its people sent away");
    let i = 0;
    story = TandemVmTestOwnContent.AtHome(1, 0);
    TandemVmTestOwnContent.ThePin().vmRefuses = true;
    own = new TandemOwnContent();
    own.Start(GetGameInstance(), story);
    while i < 13 {
      own.StoryTick(1.0 + Cast<Float>(i) * 5.5, true, false, false);
      i += 1;
    }
    TandemVmAssert(own.AtRest(), "a minute at most in one load");
    TandemVmEqualInt(TandemVmGetInt("own state"), 0, "left for the next");
    TandemVmSetInt("own piece", 0);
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
