// The host taken far by its story, the guest beside it (scripts/tandem/
// Travel.reds): along at once, behind the host's loading screen, never after
// it. The rules are core's (tests/jump_test.cpp).

public abstract class VmStubsTakenAlong {
  // travel::GoesAlong, as the test says it ("along"); what it was asked.
  public static func TandemNative_GoesAlong(taken: Bool, grouped: Bool, beside: Float, gateBetween: Bool, gateMayLie: Bool, hostLoads: Bool, locked: Bool) -> Int32 {
    TandemVmSetStr("asked", s"taken \(taken), loads \(hostLoads)");
    return TandemVmGetInt("along");
  }

  // kPresenceLoading: TandemVmSetInt("loading", 8).
  public static func TandemPresence_Flags(player: Uint32) -> Int32 {
    return TandemVmGetInt("loading");
  }

  // The plugin offered it behind the loading screen already ("offered").
  public static func TandemNative_TakenFarStands(position: Vector4) -> Bool {
    return TandemVmGetInt("offered") == 0;
  }

  public static func TandemNative_TakenFarClear() -> Void {
    TandemVmSetInt("cleared", TandemVmGetInt("cleared") + 1);
  }

  public static func TandemNative_SendRegroup(player: Uint32, reason: Int32, point: TweakDBID, marker: NodeRef, position: Vector4, orientation: Quaternion, label: String) -> Uint32 {
    TandemVmSetInt("sent", TandemVmGetInt("sent") + 1);
    return 1u;
  }

  public static func TandemNative_NodeRefOf(hash: Uint64) -> NodeRef {
    let none: NodeRef; // assigned on every path: an empty one is asked for
    return none;
  }
}

// Our story's gates, as the test says them.
public class VmTakenWorld extends TandemStoryWorld {
  public func GateMayLie() -> Bool {
    return TandemVmGetInt("mayLie") == 1;
  }

  public func GateBetween() -> Bool {
    return false;
  }

  public static func Between(mayLie: Int32) -> Void {
    TandemVmSetInt("mayLie", mayLie);
    TandemVmSet("system:TandemStorySystem", new VmTakenStory());
  }
}

public class VmTakenStory extends TandemStorySystem {
  public func World() -> ref<TandemStoryWorld> {
    return new VmTakenWorld();
  }
}

@addMethod(TandemTravel)
public func VmTaken(game: GameInstance, now: Float) -> Bool {
  this.m_game = game;
  this.m_now = now;
  this.m_you = 2u;
  let e: TandemRegroup;
  e.kind = 1;
  e.player = 1u;
  e.offer = 4u;
  e.reason = 3;
  let offer = new TandemTravelOffer();
  offer.player = 1u;
  offer.offer = 4u;
  return this.TakenAlong(e, offer);
}

// Whether we go now (0), wait for the host's screen (1), or neither (2).
@addMethod(TandemTravel)
public func VmGoes(now: Float) -> Int32 {
  this.m_now = now;
  this.HeldAlong();
  return IsDefined(this.m_along) ? 0 : (IsDefined(this.m_alongHeld) ? 1 : 2);
}

@addMethod(TandemTravel)
public func VmStood(game: GameInstance) -> Void {
  this.m_game = game;
  this.m_you = 1u;
  this.JumpStood(new Vector4(0.0, 0.0, 0.0, 1.0));
}

// The host moved on while we go along; where we are bound then.
@addMethod(TandemTravel)
public func VmMovedOn(reason: Int32) -> Float {
  this.m_trip = true;
  this.m_tripAlong = true;
  this.m_joining = 1u;
  this.m_joinAt = new Vector4(5.0, 0.0, 0.0, 1.0);
  let offer = new TandemTravelOffer();
  offer.player = 1u;
  offer.reason = reason;
  offer.position = new Vector4(900.0, 0.0, 0.0, 1.0);
  this.OfferedOnTheWay(offer);
  return this.m_joinAt.X;
}

@addMethod(TandemTravel)
public func VmLater() -> Bool {
  return IsDefined(this.m_alongLater);
}

// A second word of the host's story; the place we wait for then.
@addMethod(TandemTravel)
public func VmTakenOn(player: Uint32, x: Float) -> Float {
  let offer = new TandemTravelOffer();
  offer.player = player;
  offer.reason = 3;
  offer.position = new Vector4(x, 0.0, 0.0, 1.0);
  return this.TakenOn(offer) ? this.m_alongHeld.position.X : -1.0;
}

// Said, or kept for the last hop's own loading screen (its end: `ended`).
@addMethod(TandemTravel)
public func VmSay(hidden: Bool) -> Bool {
  this.m_tripAlong = true;
  this.m_world = 100.0;
  this.SayAlong(1u, hidden);
  return this.m_alongSay == 0u;
}

@addMethod(TandemTravel)
public func VmSaidBy(world: Float, ended: Float) -> Bool {
  this.m_world = world;
  this.m_loadingEnded = ended > 0.0;
  this.m_loadingEndedAt = ended;
  this.SayAlongAfter();
  return this.m_alongSay == 0u;
}

public class TandemVmTestTakenAlong {
  private static func Travel() -> ref<TandemTravel> {
    VmScene.Reset();
    VmScene.Player(7001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    TandemVmSetInt("started", 1);
    return new TandemTravel();
  }

  public static func TestAtOnce() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmSetInt("loading", 8);
    TandemVmSetInt("along", 1);
    TandemVmAssert(travel.VmTaken(GetGameInstance(), 10.0), "along");
    TandemVmAssert(Equals(TandemVmGetStr("asked"), "taken true, loads true"), "the host still behind its loading screen");
    TandemVmEqualInt(travel.VmGoes(10.0), 0, "at once");
  }

  // A gate may lie between: once the host's screen is over and its side said.
  public static func TestWaitsForItsScreen() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmSetInt("loading", 8);
    TandemVmSetInt("along", 2);
    TandemVmAssert(travel.VmTaken(GetGameInstance(), 10.0), "ours: no offer shown");
    TandemVmEqualInt(travel.VmGoes(20.0), 1, "10 s on, still loading: we wait");
    TandemVmSetInt("loading", 0);
    TandemVmEqualInt(travel.VmGoes(20.5), 1, "its side not said yet");
    VmTakenWorld.Between(0);
    TandemVmEqualInt(travel.VmGoes(22.6), 0, "no gate between: along");
  }

  // A minute on and it still loads: its side of our gates is not known.
  public static func TestStillLoadsAfterAMinute() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    VmTakenWorld.Between(0);
    TandemVmSetInt("loading", 8);
    TandemVmSetInt("along", 2);
    travel.VmTaken(GetGameInstance(), 10.0);
    TandemVmEqualInt(travel.VmGoes(69.0), 1, "we wait");
    TandemVmEqualInt(travel.VmGoes(71.0), 2, "not along");
    TandemVmAssert(travel.ShowingOffer(), "offered");
  }

  // Taken on while we wait: the later place, no question.
  public static func TestTakenOnWhileWeWait() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmAssert(travel.VmTakenOn(1u, 300.0) == -1.0, "nobody waited for");
    TandemVmSetInt("loading", 8);
    TandemVmSetInt("along", 2);
    travel.VmTaken(GetGameInstance(), 10.0);
    TandemVmAssert(travel.VmTakenOn(1u, 300.0) == 300.0, "there, then");
    TandemVmAssert(travel.VmTakenOn(3u, 500.0) == -1.0, "another player's: offered as any");
    TandemVmEqualInt(travel.VmGoes(20.0), 1, "still waiting");
  }

  // The session over (the host's game gone) while we wait or are on our way:
  // nobody to go to, nothing said of it; our V home by the leave's own rules
  // (StoryWorld.reds, Leave).
  public static func TestTheHostGone() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmSetInt("loading", 8);
    TandemVmSetInt("along", 2);
    travel.VmTaken(GetGameInstance(), 10.0);
    travel.Stop();
    TandemVmSetInt("loading", 0);
    TandemVmEqualInt(travel.VmGoes(80.0), 2, "the wait forgotten");
    TandemVmSetInt("along", 1);
    travel.VmTaken(GetGameInstance(), 90.0);
    travel.Stop();
    TandemVmEqualInt(travel.VmGoes(91.0), 2, "nor along");
    travel.VmSay(true);
    travel.Stop();
    TandemVmAssert(travel.VmSaidBy(200.0, 150.0), "nothing left to say");
    TandemVmEqualInt(TandemVmGetInt("cleared"), 3, "a jump of ours not offered from a world that is gone");
  }

  // The line comes after the last loading screen, never under it.
  public static func TestSaidAfterTheLastScreen() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    travel.VmGoes(10.0);
    TandemVmAssert(travel.VmSay(false), "beside the host: said");
    TandemVmAssert(!travel.VmSay(true), "one more loading screen first");
    TandemVmAssert(!travel.VmSaidBy(110.0, 0.0), "it still shows");
    TandemVmAssert(!travel.VmSaidBy(112.0, 111.0), "a moment on");
    TandemVmAssert(travel.VmSaidBy(112.6, 111.0), "over: said");
  }

  public static func TestOffered() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmSetInt("along", 0);
    TandemVmAssert(!travel.VmTaken(GetGameInstance(), 10.0), "offered as any");
    TandemVmEqualInt(travel.VmGoes(10.0), 2, "nothing goes");
  }

  // The host: offered behind its loading screen, not a second time after it.
  public static func TestSaidOnce() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    VmSession.Join(2u, "Rook");
    TandemVmSetInt("sent", 0);
    TandemVmSetInt("offered", 1);
    travel.VmStood(GetGameInstance());
    TandemVmEqualInt(TandemVmGetInt("sent"), 0, "said already");
    TandemVmSetInt("offered", 0);
    travel.VmStood(GetGameInstance());
    TandemVmEqualInt(TandemVmGetInt("sent"), 1, "no loading screen: said as it stands");
  }

  public static func TestMovedOnMeanwhile() -> Void {
    let travel = TandemVmTestTakenAlong.Travel();
    TandemVmAssert(travel.VmMovedOn(3) == 900.0, "there, then");
    TandemVmAssert(travel.VmMovedOn(0) == 5.0, "its own fast travel changes nothing");
    // A gate of ours perhaps between: the first place, the other offered there.
    VmTakenWorld.Between(1);
    TandemVmAssert(travel.VmMovedOn(3) == 5.0, "not across a gate");
    TandemVmAssert(travel.VmLater(), "offered on arrival");
  }
}
