// scripts/tandem/Story.reds outside the game: what a guest says of the
// host's story flags, and what of the host's story is left in our game,
// against core's story rules (TandemStory, core/src/story.cpp).

// The rules as core/src/story.cpp answers them (flags: 1 braindance, 2
// Johnny, 128 no fast travel; left over: 1 the story, 16 the holds).
public abstract class VmStubsStory {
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

public class TandemVmTestStory {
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
