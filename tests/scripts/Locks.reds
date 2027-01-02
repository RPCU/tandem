// What keeps a guest's V from acting (Restrictions.reds, Story.reds): each way
// the host's moment ends here, our own story's locks, and the net under them.

// story::Restrictions and story::Posture's word, as the script asks them
// (tests/restrictions_test.cpp, tests/locks_test.cpp).
public class VmLedger {
  public let host: array<TweakDBID>;
  public let inMoment: Bool;
  public let held: array<TweakDBID>;
  public let ours: array<Bool>;
  public let removals: array<TweakDBID>;
  public let stray: array<TweakDBID>;
  public let strayAt: array<Float>;
  public let facts: Int32;

  public static func Get() -> ref<VmLedger> {
    let ledger = TandemVmGet("ledger") as VmLedger;
    if !IsDefined(ledger) {
      ledger = new VmLedger();
      TandemVmSet("ledger", ledger);
    }
    return ledger;
  }

  public func Drop(i: Int32) -> Void {
    if this.ours[i] {
      ArrayPush(this.removals, this.held[i]);
    }
    ArrayErase(this.held, i);
    ArrayErase(this.ours, i);
  }
}

public abstract class VmStubsLocks {
  public static func TandemStory_RestrictUpdate(holds: array<TweakDBID>) -> array<TweakDBID> {
    let ledger = VmLedger.Get();
    let wanted = holds;
    if ledger.inMoment {
      for effect in ledger.host {
        ArrayPush(wanted, effect);
      }
    }
    let i = ArraySize(ledger.held) - 1;
    while i >= 0 {
      if !ArrayContains(wanted, ledger.held[i]) {
        ledger.Drop(i);
      }
      i -= 1;
    }
    let apply: array<TweakDBID>;
    for effect in wanted {
      if !ArrayContains(ledger.held, effect) {
        ArrayPush(ledger.held, effect);
        ArrayPush(ledger.ours, true);
        ArrayPush(apply, effect);
      }
    }
    return apply;
  }

  public static func TandemStory_RestrictRemovals() -> array<TweakDBID> {
    let ledger = VmLedger.Get();
    let out = ledger.removals;
    ArrayClear(ledger.removals);
    return out;
  }

  public static func TandemStory_RestrictLift() -> Void {
    let ledger = VmLedger.Get();
    while ArraySize(ledger.held) > 0 {
      ledger.Drop(0);
    }
    ledger.inMoment = false;
    ArrayClear(ledger.host);
  }

  public static func TandemStory_RestrictTheirs(effect: TweakDBID) -> Void {
    let ledger = VmLedger.Get();
    let i = ArrayFindFirst(ledger.held, effect);
    if i >= 0 {
      ledger.ours[i] = false;
    }
  }

  public static func TandemStory_RestrictGone(effect: TweakDBID) -> Void {
    let ledger = VmLedger.Get();
    let i = ArrayFindFirst(ledger.held, effect);
    if i >= 0 {
      ArrayErase(ledger.held, i);
      ArrayErase(ledger.ours, i);
    }
  }

  public static func TandemStory_RestrictHolds(effect: TweakDBID) -> Bool {
    return ArrayContains(VmLedger.Get().held, effect);
  }

  public static func TandemStory_RestrictOurs(effect: TweakDBID) -> Bool {
    let ledger = VmLedger.Get();
    let i = ArrayFindFirst(ledger.held, effect);
    return i >= 0 && ledger.ours[i];
  }

  public static func TandemStory_RestrictInMoment() -> Bool {
    return VmLedger.Get().inMoment;
  }

  public static func TandemStory_RestrictHostSet() -> array<TweakDBID> {
    return VmLedger.Get().host;
  }

  // story::Locks, its plain case: our story waits, our V free, 3 s.
  public static func TandemStory_LocksStray(on: array<TweakDBID>, travel: CName, facts: Int32, now: Float) -> array<Int32> {
    let ledger = VmLedger.Get();
    ledger.facts = facts;
    let all = on;
    if IsNameValid(travel) {
      ArrayPush(all, t"Vm.travel");
    }
    let stray: array<TweakDBID>;
    let strayAt: array<Float>;
    let lift: array<Int32>;
    let i = 0;
    while i < ArraySize(all) {
      if facts == 1 && !ArrayContains(ledger.held, all[i]) {
        let was = ArrayFindFirst(ledger.stray, all[i]);
        let since = was >= 0 ? ledger.strayAt[was] : now;
        if now - since >= 3.0 {
          ArrayPush(lift, i);
        } else {
          ArrayPush(stray, all[i]);
          ArrayPush(strayAt, since);
        }
      }
      i += 1;
    }
    ledger.stray = stray;
    ledger.strayAt = strayAt;
    return lift;
  }

  // story::NearHost: 30 m.
  public static func TandemStory_NearHost(distance: Float) -> Bool {
    return distance >= 0.0 && distance <= 30.0;
  }
}

public class VmLockStory extends TandemStorySystem {
  public let vmApart: Bool;
  public let vmMetres: Float;

  public func IsGuest() -> Bool {
    return true;
  }

  public func Mirroring() -> Bool {
    return true;
  }

  public func Apart() -> Bool {
    return this.vmApart;
  }

  public func WatchesHost() -> Bool {
    return false;
  }

  public func InHostCall() -> Bool {
    return false;
  }

  public func HostPlayer() -> Uint32 {
    return 1u;
  }

  public func DistanceToHost() -> Float {
    return this.vmMetres;
  }

  public func NameOf(player: Uint32) -> String {
    return "Rook";
  }

  public func Notice(key: String, opt a: String, opt b: String) -> Void {}
}

@addMethod(TandemStorySystem)
public func VmEffect(effect: TweakDBID, applied: Bool) -> Void {
  this.OnHostEffect(effect, applied);
}

@addMethod(TandemStorySystem)
public func VmEffectTick() -> Void {
  this.FollowEffects();
}

public class VmLockGame {
  public let story: ref<VmLockStory>;
  public let locks: ref<TandemRestrictions>;
  public let player: ref<PlayerPuppet>;
  public let now: Float;

  public static func New() -> ref<VmLockGame> {
    VmScene.Reset();
    TandemVmSet("ledger", null);
    TandemVmSetInt("fallbacks", 0);
    let game = new VmLockGame();
    game.player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    game.story = new VmLockStory();
    TandemVmSet("system:TandemStorySystem", game.story);
    VmLockGame.Effect(t"GameplayRestriction.NoCombat");
    VmLockGame.Effect(t"GameplayRestriction.NoJump");
    VmLockGame.Effect(t"GameplayRestriction.NoPhone");
    VmLockGame.Effect(t"GameplayRestriction.NoMovement");
    game.locks = new TandemRestrictions();
    game.locks.Start(GetGameInstance(), game.story);
    game.now = 100.0;
    return game;
  }

  private static func Effect(id: TweakDBID) -> Void {
    VmScene.Record(id, gamedataStatusEffectType.Misc, [n"GameplayRestriction"]);
  }

  public func Wears(id: TweakDBID) -> Bool {
    return StatusEffectSystem.ObjectHasStatusEffect(this.player, id);
  }

  public func Free(why: String) -> Void {
    let any = this.Wears(t"GameplayRestriction.NoCombat") || this.Wears(t"GameplayRestriction.NoJump") || this.Wears(t"GameplayRestriction.NoPhone") || this.Wears(t"GameplayRestriction.NoMovement");
    TandemVmAssert(!any, why);
  }

  // Four times a second for `seconds`, the host's scene asking for `holds`.
  public func Run(seconds: Float, holds: array<TweakDBID>) -> Void {
    let until = this.now + seconds;
    while this.now < until {
      this.now += 0.25;
      TandemVmSetTime(this.now);
      this.locks.GuestTick(this.now, holds);
    }
  }

  // In the host's moment: no weapons, no jump.
  public func Moment() -> ref<VmLedger> {
    let ledger = VmLedger.Get();
    ledger.host = [t"GameplayRestriction.NoCombat", t"GameplayRestriction.NoJump"];
    ledger.inMoment = true;
    let none: array<TweakDBID>;
    this.Run(1.0, none);
    TandemVmAssert(this.Wears(t"GameplayRestriction.NoCombat") && this.Wears(t"GameplayRestriction.NoJump"), "in the moment: worn");
    return ledger;
  }
}

public abstract class TandemVmTestLocks {
  // Each way the host's moment ends for us: everything back within a check.
  public static func TestEachEndOfTheMoment() -> Void {
    let none: array<TweakDBID>;
    let game = VmLockGame.New();
    let ledger = game.Moment();
    ledger.inMoment = false; // walked off, taken away, the host's V gone, apart
    game.Run(0.25, none);
    game.Free("walked off");
    ledger = game.Moment();
    ArrayClear(ledger.host);
    game.Run(0.25, none);
    game.Free("the host's quest lifted them");
    game.Moment();
    game.locks.Leave(); // the session over, our line lost, the host left
    game.Free("the session over");
    game.Run(5.0, none);
    game.Free("nothing comes back");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no stray: each was lifted by its own end");
  }

  // Two reasons for one lock: it goes with the last, once.
  public static func TestTwoReasonsLeaveNothingBehind() -> Void {
    let none: array<TweakDBID>;
    let game = VmLockGame.New();
    let ledger = game.Moment();
    game.Run(0.5, [t"GameplayRestriction.NoCombat"]); // the scene's own hold too
    ledger.inMoment = false;
    game.Run(0.5, [t"GameplayRestriction.NoCombat"]);
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoCombat") && !game.Wears(t"GameplayRestriction.NoJump"), "the hold's alone");
    // Parked in the host's eyes, then out.
    game.Run(0.5, [t"GameplayRestriction.NoCombat", t"GameplayRestriction.NoMovement"]);
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoMovement"), "parked");
    game.Run(0.25, none);
    game.Free("both over");
  }

  // A fast travel's sweep or a death takes them while the moment lasts: the
  // ledger follows what our V wears, and its end still leaves nothing.
  public static func TestSweptAndPutOnAgain() -> Void {
    let none: array<TweakDBID>;
    let game = VmLockGame.New();
    let ledger = game.Moment();
    StatusEffectHelper.RemoveStatusEffect(game.player, t"GameplayRestriction.NoCombat");
    StatusEffectHelper.RemoveStatusEffect(game.player, t"GameplayRestriction.NoJump");
    game.Run(0.5, none);
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoCombat"), "the moment's again");
    ledger.inMoment = false;
    game.Run(0.25, none);
    game.Free("and off");
  }

  // Our own story's, which waits: there as the moment came, so never ours to
  // take off; the net does once the moment is over.
  public static func TestOurOwnStorysGoes() -> Void {
    let none: array<TweakDBID>;
    let game = VmLockGame.New();
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoCombat");
    let ledger = game.Moment();
    TandemVmAssert(!TandemStory.RestrictOurs(t"GameplayRestriction.NoCombat"), "theirs");
    ledger.inMoment = false;
    game.Run(1.0, none);
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoCombat"), "not at once: it may be another's");
    game.Run(5.0, none);
    game.Free("no reason left: lifted");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "registered");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "stray lock: "), "as what it is");
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoCombat");
    game.Run(6.0, none);
    game.Free("again");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
  }

  // Arrived: at once, without a word. A V that does something keeps what the
  // game gave it for that, but its weapons.
  public static func TestTheArrivalFreesOurV() -> Void {
    let game = VmLockGame.New();
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoCombat");
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoPhone");
    TandemVmEqualInt(game.locks.LiftOwn(game.player, false, true), 2, "both");
    game.Free("arrived");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "expected, not registered");
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoCombat");
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoJump");
    game.player.GetPlayerStateMachineBlackboard().SetBool(GetAllBlackboardDefs().PlayerStateMachine.Carrying, true);
    TandemVmEqualInt(game.locks.LiftOwn(game.player, false, false), 1, "NoCombat alone");
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoJump"), "a body in its arms: no jump");
  }

  // What the rule is told: our V busy is judged later; apart, a gig of ours
  // runs and keeps its own.
  public static func TestWhatTheNetLeaves() -> Void {
    let none: array<TweakDBID>;
    let game = VmLockGame.New();
    StatusEffectHelper.ApplyStatusEffect(game.player, t"GameplayRestriction.NoJump");
    let board = game.player.GetPlayerStateMachineBlackboard();
    board.SetBool(GetAllBlackboardDefs().PlayerStateMachine.Carrying, true);
    game.Run(8.0, none);
    TandemVmEqualInt(VmLedger.Get().facts, 5, "our story waits, our V carries a body");
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoJump"), "its own doing");
    board.SetBool(GetAllBlackboardDefs().PlayerStateMachine.Carrying, false);
    game.story.vmApart = true;
    game.Run(8.0, none);
    TandemVmEqualInt(VmLedger.Get().facts, 3, "apart");
    TandemVmAssert(game.Wears(t"GameplayRestriction.NoJump"), "a gig of ours has it");
    game.story.vmApart = false;
    game.Run(6.0, none);
    game.Free("grouped, free: lifted");
  }

  // The host's glitches on our V: beside it alone.
  public static func TestTheHostsGlitchesStayBesideIt() -> Void {
    let game = VmLockGame.New();
    let sick = t"BaseStatusEffect.JohnnySicknessHeavy";
    VmScene.Record(sick, gamedataStatusEffectType.Misc, []);
    game.story.vmMetres = 10.0;
    game.story.VmEffect(sick, true);
    TandemVmAssert(game.Wears(sick), "beside it");
    game.story.vmMetres = 33.0;
    game.story.VmEffectTick();
    TandemVmAssert(game.Wears(sick), "a step past the line changes nothing");
    game.story.vmMetres = 200.0;
    game.story.VmEffectTick();
    TandemVmAssert(!game.Wears(sick), "walked off");
    game.story.vmMetres = 5.0;
    game.story.VmEffectTick();
    TandemVmAssert(game.Wears(sick), "back");
    game.story.VmEffect(sick, false);
    TandemVmAssert(!game.Wears(sick), "over");
  }
}
