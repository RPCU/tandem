// scripts/tandem/Story.reds outside the game: what a guest says of the
// host's story flags, and what of the host's story is left in our game,
// against core's story rules (TandemStory, core/src/story.cpp).

// The rules as core/src/story.cpp answers them (flags: 1 braindance, 2
// Johnny, 128 no fast travel; left over: 1 the story, 16 the holds).
public abstract class VmStubsStory {
  // Out of a session (the story's tick alone).
  public static func TandemStory_Playing(was: Bool, now: Float, attachedAt: Float) -> Bool {
    return true;
  }

  public static func TandemStory_Solo(you: Uint32, playing: Bool) -> Bool {
    return you == 0u && playing;
  }

  public static func TandemStory_Live(you: Uint32, playing: Bool) -> Bool {
    return you != 0u && playing;
  }

  public static func TandemStory_CarryLoad(words: array<Uint64>) -> Void {}

  // What the net thread made of the trades our save keeps.
  public static func TandemTrade_LeftOverSeq() -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt("tradesLeftSeq"));
  }

  public static func TandemTrade_LeftOver() -> array<Uint64> {
    let words: array<Uint64>;
    let i = 0;
    while i < TandemVmGetInt("tradesLeft") {
      ArrayPush(words, Cast<Uint64>(i));
      i += 1;
    }
    TandemVmSetInt("tradesLeftTaken", TandemVmGetInt("tradesLeftTaken") + 1);
    return words;
  }

  // 0 Johnny, 1 V again, 2 a braindance, 3 no fast travel, 4 free again.
  public static func TandemStory_HostFlagNews(before: Int32, flags: Int32) -> array<Int32> {
    let news: array<Int32>;
    if (flags & 2) != 0 && (before & 2) == 0 {
      ArrayPush(news, 0);
    } else if (flags & 2) == 0 && (before & 2) != 0 {
      ArrayPush(news, 1);
    }
    if (flags & 1) != 0 && (before & 1) == 0 {
      ArrayPush(news, 2);
    }
    if (flags & 128) != 0 && (before & 128) == 0 {
      ArrayPush(news, 3);
    } else if (flags & 128) == 0 && (before & 128) != 0 {
      ArrayPush(news, 4);
    }
    return news;
  }

  public static func TandemStory_LeftOver(saveLocked: Bool, frozen: Bool, touched: Int32, ownTracked: Bool, items: Int32, holdCombat: Bool, holdGod: Bool, effects: Int32) -> Int32 {
    TandemVmSetStr("leftOver", s"\(saveLocked) \(frozen) \(touched) \(ownTracked) \(items) \(holdCombat) \(holdGod) \(effects)");
    let left = 0;
    if saveLocked || frozen || touched > 0 || ownTracked || items > 0 {
      left += 1;
    }
    if holdCombat || holdGod || effects > 0 {
      left += 16;
    }
    return left;
  }
}

@addMethod(TandemStorySystem)
public func VmTestHostFlags(flags: Int32) -> Void {
  this.OnHostFlags(flags);
}

@addMethod(TandemStorySystem)
public func VmTestHolds(saveLocked: Bool, frozen: Bool, holdCombat: Bool, holdGod: Bool) -> Void {
  this.m_saveLocked = saveLocked;
  this.m_frozen = frozen;
  this.m_holdCombat = holdCombat;
  this.m_holdGod = holdGod;
}

@addMethod(TandemStorySystem)
public func VmTestTiers(step: Int32) -> Void {
  if step == 0 {
    this.NoteTier(1u, 5, 16 | 64);
    this.NoteTier(3u, 2, 16);
  } else if step == 1 {
    this.ForgetTier(3u);
  } else {
    this.ForgetTiers();
  }
}

// The story's real tick on the bench: the session's events are what a test
// says (a chain begun `storyBegins` times in the next tick, as End and Begin
// do), and nothing is recorded.
@wrapMethod(TandemStorySystem)
private func HandleEvents() -> Void {
  if TandemVmGetInt("storyTicks") == 0 {
    wrappedMethod();
    return;
  }
  TandemVmSetInt("storyTicks", TandemVmGetInt("storyTicks") + 1);
  let begins = TandemVmGetInt("storyBegins");
  TandemVmSetInt("storyBegins", 0);
  while begins > 0 {
    this.m_tickGen += 1;
    this.Schedule();
    begins -= 1;
  }
}

@wrapMethod(TandemStorySystem)
private func RecordStory() -> Void {
  if TandemVmGetInt("storyTicks") == 0 {
    wrappedMethod();
  }
}

@addMethod(TandemStorySystem)
public func VmTestBeginTicks() -> Void {
  this.m_inGame = true;
  this.m_tickGen += 1;
  this.Schedule();
}

@addMethod(TandemStorySystem)
public func VmTestTradesLeft() -> Int32 {
  this.KeepTradesLeft();
  return ArraySize(this.m_tradesLeft);
}

@addMethod(TandemStorySystem)
public func VmBeginOwnAtHome() -> Void {
  this.BeginOwnAtHome();
}

@addMethod(TandemStorySystem)
public func VmOwnAtHome() -> Bool {
  return this.m_ownAtHome;
}

public class TandemVmTestLiveStoryTick {
  // A load with no session: our own content done in co-op put right, by a
  // tick of its own, nothing else of the story side begun; then no more tick.
  public static func TestOwnContentIsPutRightWithNoSession() -> Void {
    let story = TandemVmTestOwnContent.AtHome(1, 8);
    TandemVmSetInt("tripHome", 0);
    story.VmBeginOwnAtHome();
    TandemVmFrame(0.6);
    TandemVmFrame(0.6);
    TandemVmEqualInt(TandemVmTestOwnContent.ThePin().vmPhase, 0, "open in this world: done now");
    TandemVmAssert(!story.VmOwnAtHome(), "at rest: its tick ends");
    // None: no tick at all.
    TandemVmSetInt("own piece", 0);
    story = new VmOwnStory();
    story.VmBeginOwnAtHome();
    TandemVmAssert(!story.VmOwnAtHome(), "nothing done in co-op: nothing begun");
  }

  // The story's ticks in the next second, `begins` new chains begun in the
  // first of them: ten a second, by whole frames. (One story a test: its
  // chain goes on after it.)
  private static func OneChain(begins: Int32, what: String) -> Void {
    VmScene.Reset();
    TandemVmSetInt("storyTicks", 1);
    let story = new TandemStorySystem();
    story.VmTestBeginTicks();
    TandemVmSetInt("storyBegins", begins);
    let i = 0;
    while i < 40 {
      TandemVmFrame(0.025);
      i += 1;
    }
    TandemVmEqualInt(TandemVmGetInt("storyTicks") - 1, 10, what);
  }

  public static func TestTheStorysChainGoesOn() -> Void {
    TandemVmTestLiveStoryTick.OneChain(0, "ten ticks a second");
  }

  // A session begun, or ended and begun again, inside a story tick: that
  // tick schedules nothing more, one chain goes on (two ran before
  // e09c7c247).
  public static func TestASessionBegunInAStoryTickLeavesOneChain() -> Void {
    TandemVmTestLiveStoryTick.OneChain(1, "begun in a tick: still ten");
  }

  public static func TestAnEndAndABeginInOneStoryTick() -> Void {
    TandemVmTestLiveStoryTick.OneChain(2, "ended and begun in a tick: still ten");
  }
}

public class TandemVmTestStory {
  // The trades a guest has yet to answer go into our save's field as the
  // session's change, and leave it once answered; taken only then.
  public static func TestTradesLeftFollowTheSession() -> Void {
    TandemVmSetInt("tradesLeftSeq", 0);
    TandemVmSetInt("tradesLeft", 3);
    TandemVmSetInt("tradesLeftTaken", 0);
    let story = new TandemStorySystem();
    TandemVmEqualInt(story.VmTestTradesLeft(), 0, "nothing said: the save's own stay");
    TandemVmSetInt("tradesLeftSeq", 1);
    TandemVmEqualInt(story.VmTestTradesLeft(), 3, "kept");
    TandemVmEqualInt(story.VmTestTradesLeft(), 3, "still");
    TandemVmEqualInt(TandemVmGetInt("tradesLeftTaken"), 1, "taken once");
    TandemVmSetInt("tradesLeft", 0);
    TandemVmSetInt("tradesLeftSeq", 2);
    TandemVmEqualInt(story.VmTestTradesLeft(), 0, "answered: gone");
  }

  // A player's tier and flags go with it, and every one with the session:
  // the next session's player 1 is not the last one's (a cutscene watched
  // from the old host's word, spectate-missing).
  public static func TestTiersForgotten() -> Void {
    VmScene.Reset();
    let story = new TandemStorySystem();
    story.VmTestTiers(0);
    TandemVmEqualInt(story.TierOf(1u), 5, "the host's tier");
    TandemVmEqualInt(story.StoryFlagsOf(3u), 16, "a guest's flags");
    story.VmTestTiers(1);
    TandemVmEqualInt(story.StoryFlagsOf(3u), 0, "a player that left: never heard of");
    TandemVmEqualInt(story.TierOf(1u), 5, "the others kept");
    story.VmTestTiers(2);
    TandemVmEqualInt(story.TierOf(1u), 0, "the session's end: nobody heard of");
    TandemVmEqualInt(story.StoryFlagsOf(1u), 0, "nor its flags");
  }

  // Each change of the host's flags is said once: Johnny and back, a
  // braindance, fast travel blocked and free again.
  public static func TestHostFlagNews() -> Void {
    VmScene.Reset();
    let story = new TandemStorySystem();
    story.VmTestHostFlags(2 | 128);
    TandemVmEqualStr(TandemVmGetStr("logAll"), "story: the host plays as Johnny | story: the host's quest blocks fast travel (no far respawn)", "Johnny, no fast travel");
    TandemVmSetStr("logAll", "");
    story.VmTestHostFlags(2 | 128);
    TandemVmEqualStr(TandemVmGetStr("logAll"), "", "the same: nothing");
    story.VmTestHostFlags(1);
    TandemVmEqualStr(TandemVmGetStr("logAll"), "story: the host is V again | story: the host is in a braindance | story: the host's fast travel is free again", "back, a braindance, free");
  }

  // What of the host's story is left: 1 the story (our save lock, our story
  // on hold), 16 what we hold for its scenes.
  public static func TestLeftOver() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let story = new TandemStorySystem();
    TandemVmEqualInt(story.LeftOver(), 0, "nothing left");
    story.VmTestHolds(true, false, false, false);
    TandemVmEqualInt(story.LeftOver(), 1, "our save lock: the story's");
    story.VmTestHolds(false, false, true, false);
    TandemVmEqualInt(story.LeftOver(), 16, "combat held for its scene");
    story.VmTestHolds(false, true, false, true);
    TandemVmEqualInt(story.LeftOver(), 17, "both");
    TandemVmEqualStr(TandemVmGetStr("leftOver"), "false true 0 false 0 false true 0", "what the rule is asked");
  }
}
