// A join that cannot go yet says what holds it (scripts/tandem/Travel.reds
// JoinHeld, TellArrivalWait), and an offer nobody answered is said to who
// asked (TellNoAnswer).

public abstract class VmStubsJoinHeld {
  // story::JoinHeldBy with our story frozen: a moment's locks alone.
  // travel::HowToJoin, as the test says it ("how"); what it was asked.
  public static func TandemNative_HowToJoin(fights: Bool, hunted: Bool, guarded: Bool, lockedIn: Bool, since: Float, pointToThem: Float, usToThem: Float) -> Int32 {
    TandemVmSetStr("howAsked", s"\(fights) \(hunted) \(guarded) \(lockedIn) \(RoundF(since)) \(RoundF(pointToThem))");
    return TandemVmGetInt("how");
  }

  public static func TandemNative_JoinAgainIn(since: Float) -> Int32 {
    return RoundF(180.0 - since);
  }

  public static func TandemStory_JoinHeldBy(reason: String, frozen: Bool) -> Bool {
    return Equals(reason, "InCombat") || Equals(reason, "InVehicle") || Equals(reason, "PreventionSystem") || Equals(reason, "PhoneCall_Restriction");
  }

  public static func TandemNative_RemoteYaw(player: Uint32) -> Float {
    return 0.0;
  }

  public static func TandemNative_SendRegroupAnswer(player: Uint32, offer: Uint32, accepted: Bool) -> Void {
    TandemVmSetInt("answered", TandemVmGetInt("answered") + 1);
    TandemVmSetStr("answer", s"\(player) \(offer) \(accepted)");
  }
}

public class VmFastTravel extends FastTravelSystem {}

@addMethod(FastTravelSystem)
public func VmLock(reason: CName) -> Void {
  ArrayClear(this.m_fastTravelLocks);
  if IsNameValid(reason) {
    let lock: FastTravelSystemLock;
    lock.lockReason = reason;
    ArrayPush(this.m_fastTravelLocks, lock);
  }
}

@addMethod(TandemTravel)
public func VmReason(reason: Int32) -> Void {
  this.m_offer.reason = reason;
}

@addMethod(TandemTravel)
public func VmChosenAt(at: Float) -> Void {
  this.m_chosenAt = at;
}

@addMethod(TandemTravel)
public func VmHeld(chosen: Bool) -> Bool {
  return this.JoinHeld(5u, chosen);
}

@addMethod(TandemTravel)
public func VmOffered(now: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = 2u;
  let offer = new TandemTravelOffer();
  offer.player = 5u;
  offer.offer = 4u;
  offer.shownAt = now;
  this.m_offer = offer;
}

// An offer of player 5's, heard at `now`; the ticks after it.
@addMethod(TandemTravel)
public func VmHear(now: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = 2u;
  let e: TandemRegroup;
  e.kind = 1;
  e.player = 5u;
  e.offer = 7u;
  e.x = 900.0;
  this.Offered(e);
}

@addMethod(TandemTravel)
public func VmFree(now: Float) -> Bool {
  this.m_now = now;
  this.ShowOnceFree();
  return this.Showing();
}

@addMethod(TandemTravel)
public func VmArrivalWait(wait: String, since: Float, now: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_arrivalSince = since;
  this.m_now = now;
  this.TellArrivalWait(wait, "Rook");
}

@addMethod(TandemTravel)
public func VmAsked(player: Uint32, at: Float) -> Void {
  this.m_game = GetGameInstance();
  this.m_asked = player;
  this.m_askedAt = at;
}

@addMethod(TandemTravel)
public func VmNoAnswer(now: Float) -> Void {
  this.m_now = now;
  this.TellNoAnswer();
}

@addMethod(TandemTravel)
public func VmAnswer(player: Uint32) -> Void {
  let e: TandemRegroup;
  e.kind = 2;
  e.player = player;
  e.accepted = false;
  this.Answered(e);
}

// Our tick at `now`, its clock alone.
@addMethod(TandemTravel)
public func VmStoodStill(now: Float) -> Void {
  this.Follow(now);
}

@addMethod(TandemTravel)
public func VmOfferAge() -> Float {
  return this.m_now - this.m_offer.shownAt;
}

// A join of player 5's accepted under a screen of ours; the ticks after it.
@addMethod(TandemTravel)
public func VmWaits(now: Float, along: Bool, opt chosen: Bool) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = 2u;
  this.WaitToJoin(5u, 7u, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, TDBID.None(), 0ul, along, chosen);
}

@addMethod(TandemTravel)
public func VmStillWaits(now: Float) -> Bool {
  this.m_now = now;
  this.JoinWhenFree();
  return IsDefined(this.m_waitingJoin);
}

// Our yes to their offer 4 waits for our screen to close; then it closes.
@addMethod(TandemTravel)
public func VmWaitThenFree(now: Float) -> Bool {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = 2u;
  this.WaitToJoin(5u, 4u, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, TDBID.None(), 0ul, false, false);
  this.JoinWhenFree();
  return IsDefined(this.m_waitingJoin);
}

@addMethod(TandemTravel)
public func VmUnderWay() -> Bool {
  return this.m_trip || this.m_arriving || this.m_chosenAt > 0.0;
}

public class TandemVmTestJoinHeld {
  private static func Scene() -> ref<TandemTravel> {
    VmScene.Reset();
    VmScene.Player(7001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    VmSession.Join(5u, "Rook");
    TandemVmSetInt("answered", 0);
    TandemVmSetStr("notice", "");
    TandemVmSet("system:FastTravelSystem", new VmFastTravel());
    return new TandemTravel();
  }

  private static func Press(lock: CName) -> String {
    let travel = TandemVmTestJoinHeld.Scene();
    (TandemVmGet("system:FastTravelSystem") as VmFastTravel).VmLock(lock);
    travel.VmOffered(100.0);
    TandemVmAssert(!travel.Accept(), "not now");
    TandemVmAssert(travel.Showing(), "the offer stays for the rest of its time");
    TandemVmEqualInt(TandemVmGetInt("answered"), 0, "their screen does not say that we stay");
    return TandemVmGetStr("notice");
  }

  public static func TestAPressSaysWhatHoldsUs() -> Void {
    TandemVmEqualStr(TandemVmTestJoinHeld.Press(n"InVehicle"), "Travel-InVehicle: Get out of the vehicle first, then join Rook", "a vehicle");
    TandemVmEqualStr(TandemVmTestJoinHeld.Press(n"InCombat"), "Travel-InFight: You're in a fight: once it's over, join Rook from your phone", "a fight");
    TandemVmEqualStr(TandemVmTestJoinHeld.Press(n"PreventionSystem"), "Travel-Hunted: The police are after you: lose them, then join Rook from your phone", "the police");
    TandemVmEqualStr(TandemVmTestJoinHeld.Press(n"PhoneCall_Restriction"), "Travel-Blocked: You can't fast travel right now", "any other");
  }

  private static func Chosen(how: Int32) -> String {
    let travel = TandemVmTestJoinHeld.Scene();
    VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("how", how);
    TandemVmSetInt("loading", 4 + 32);
    travel.VmOffered(200.0);
    travel.VmReason(1);
    travel.VmChosenAt(150.0);
    TandemVmAssert(!travel.Accept(), "held");
    TandemVmAssert(travel.Showing(), "the offer stays");
    TandemVmEqualInt(TandemVmGetInt("answered"), 0, "no word of it to them");
    return TandemVmGetStr("notice");
  }

  public static func TestAChosenJoinHasItsLimits() -> Void {
    TandemVmEqualStr(TandemVmTestJoinHeld.Chosen(1), "Travel-TheyFight: Rook is in a fight: join them once it's over", "they fight");
    TandemVmEqualStr(TandemVmGetStr("howAsked"), "true false true false 50 -1", "what their game says of them, our last join, no point of ours");
    TandemVmEqualStr(TandemVmTestJoinHeld.Chosen(2), "Travel-TheyHunted: The police are after Rook: join them once they are safe", "hunted");
    TandemVmEqualStr(TandemVmTestJoinHeld.Chosen(3), "Travel-Again: You joined someone a moment ago. You can again in 130 s", "again");
    TandemVmEqualStr(TandemVmTestJoinHeld.Chosen(5), "Travel-OnFoot: Rook is in a guarded place: go to them yourself", "past guards, no point near");
  }

  // Being noticed (16) is no guarded place (32): the two once shared a bit.
  public static func TestNoticedIsNotGuarded() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmOffered(200.0);
    TandemVmSetInt("how", 1);
    TandemVmSetInt("loading", 16);
    travel.VmHeld(true);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("howAsked"), "false false false false "), "noticed alone: " + TandemVmGetStr("howAsked"));
    TandemVmSetInt("loading", 32);
    travel.VmHeld(true);
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("howAsked"), "false false true false "), "guarded: " + TandemVmGetStr("howAsked"));
  }

  // The story's, a fast travel's offer: never asked.
  public static func TestAJoinNobodyChoseHasNone() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmOffered(200.0);
    TandemVmSetInt("how", 1);
    TandemVmSetStr("howAsked", "");
    TandemVmAssert(!travel.VmHeld(false), "goes");
    TandemVmEqualStr(TandemVmGetStr("howAsked"), "", "not asked");
    TandemVmAssert(travel.VmHeld(true), "chosen: held");
    travel.ForgetChosen();
    travel.VmHeld(true);
    TandemVmAssert(StrContains(TandemVmGetStr("howAsked"), " -1 -1"), "a respawn, a session anew: no wait " + TandemVmGetStr("howAsked"));
  }

  public static func TestTheArrivalSaysWhatItWaitsFor() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmArrivalWait("in a vehicle", 10.0, 12.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "a moment is no wait");
    travel.VmArrivalWait("the host is nowhere yet", 10.0, 14.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "nothing they can do about it");
    travel.VmArrivalWait("in a vehicle", 10.0, 14.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Travel-WaitVehicle: In Rook's session: get out of the vehicle to go to them", "said");
    TandemVmSetStr("notice", "");
    travel.VmArrivalWait("in a vehicle", 10.0, 40.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "once");
    travel.ArriveBeside(5u);
    travel.VmArrivalWait("in a scene", 50.0, 54.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Travel-WaitScene: In Rook's session: you go to them once this scene lets you go", "the next join says its own");
  }

  private static func Screen(up: Bool) -> Void {
    GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().UI_System).SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, up);
  }

  // Under a shop's screen it ran out unseen: shown once the screen is gone.
  public static func TestAnOfferWaitsForOurScreen() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
    TandemVmTestJoinHeld.Screen(true);
    travel.VmHear(100.0);
    TandemVmAssert(!travel.Showing(), "not under it");
    TandemVmAssert(!travel.VmFree(130.0), "still up");
    TandemVmTestJoinHeld.Screen(false);
    TandemVmAssert(travel.VmFree(140.0), "closed: asked now");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Travel-FastTravelled: "), TandemVmGetStr("notice"));

    // Two minutes on, or together by then: past.
    travel = TandemVmTestJoinHeld.Scene();
    VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
    TandemVmTestJoinHeld.Screen(true);
    travel.VmHear(100.0);
    TandemVmTestJoinHeld.Screen(false);
    TandemVmAssert(!travel.VmFree(221.0), "past");
    TandemVmTestJoinHeld.Screen(true);
    travel.VmHear(300.0);
    TandemVmTestJoinHeld.Screen(false);
    VmSession.At(5u, new Vector4(20.0, 0.0, 0.0, 1.0));
    TandemVmAssert(!travel.VmFree(310.0), "beside us already");
  }

  // A pause menu holds both worlds and their ticks: the offer's 15 s and the
  // wait for its answer stand still with them.
  public static func TestAPauseTakesNoTimeOfAnOffer() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmStoodStill(100.0);
    travel.VmOffered(100.0);
    travel.VmAsked(5u, 100.0);
    travel.VmStoodStill(100.25);
    travel.VmStoodStill(160.25);
    travel.VmNoAnswer(160.25);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "a minute's pause: still asked");
    TandemVmEqualInt(RoundF(travel.VmOfferAge() * 100.0), 25, "the offer a quarter of a second old");
    travel.VmStoodStill(160.5);
    TandemVmEqualInt(RoundF(travel.VmOfferAge() * 100.0), 50, "and it runs again");
  }

  // We said yes under a shop's screen, and a fight held us as it closed: they
  // waited for a V that never came.
  public static func TestAYesThatIsHeldIsTakenBack() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
    (TandemVmGet("system:FastTravelSystem") as VmFastTravel).VmLock(n"InCombat");
    TandemVmAssert(!travel.VmWaitThenFree(100.0), "waits no more");
    TandemVmEqualInt(TandemVmGetInt("answered"), 2, "yes, then no");
    TandemVmEqualStr(TandemVmGetStr("answer"), "5 4 false", "to them, of that offer");
  }

  public static func TestNoAnswerIsSaid() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmAsked(5u, 100.0);
    travel.VmNoAnswer(116.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "their offer may still be up");
    travel.VmNoAnswer(117.5);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Phone-NoAnswer: Rook didn't answer", "said");
    TandemVmSetStr("notice", "");
    travel.VmNoAnswer(130.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "once");
    // Answered: that alone is said.
    travel.VmAsked(5u, 200.0);
    travel.VmAnswer(5u);
    TandemVmSetStr("notice", "");
    travel.VmNoAnswer(220.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "answered");
    // Gone meanwhile: "left the session" is said already.
    travel.VmAsked(9u, 300.0);
    travel.VmNoAnswer(320.0);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "gone");
  }

  // Accepted from a stool or under a screen, it waits for our V: not for ever.
  // Up twenty minutes later, V was taken across the city, or to where a partner
  // had stood before they left the session.
  public static func TestAWaitingJoinEnds() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
    TandemVmTestJoinHeld.Screen(true);
    travel.VmWaits(100.0, false);
    TandemVmAssert(travel.VmStillWaits(219.0), "two minutes to get up");
    TandemVmAssert(!travel.VmStillWaits(221.0), "past");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Travel-WaitedOut: "), "said: " + TandemVmGetStr("notice"));
    // Where the story took the host, we follow however long the screen is up.
    travel.VmWaits(300.0, true);
    TandemVmAssert(travel.VmStillWaits(900.0), "taken along");
    // The partner left the session.
    travel.VmWaits(1000.0, false);
    TandemVmSetStr("name:5", "");
    TandemVmAssert(!travel.VmStillWaits(1001.0), "nobody to go to");
  }

  // Their offer still up as they leave: the key takes our V nowhere.
  public static func TestAnOfferOfOneWhoLeft() -> Void {
    let travel = TandemVmTestJoinHeld.Scene();
    travel.VmOffered(100.0);
    TandemVmSetStr("name:5", "");
    TandemVmAssert(!travel.Accept(), "not joined");
    TandemVmAssert(!travel.Showing(), "gone from the screen");
  }

  // A choice waited for our screen: what holds one is asked anew as it goes, and
  // the story's is not. Held: said, and over (it says when to join again).
  public static func TestAWaitingChoiceIsHeldAnew() -> Void {
    let keys = ["", "Travel-TheyFight: ", "Travel-TheyHunted: ", "", "", "Travel-OnFoot: "];
    for how in [1, 2, 5] {
      let travel = TandemVmTestJoinHeld.Scene();
      VmSession.At(5u, new Vector4(900.0, 0.0, 0.0, 1.0));
      TandemVmTestJoinHeld.Screen(true);
      TandemVmSetInt("how", 0);
      travel.VmWaits(100.0, false, true);
      TandemVmAssert(travel.VmStillWaits(110.0), "under our screen");
      TandemVmSetInt("how", how);
      TandemVmTestJoinHeld.Screen(false);
      TandemVmAssert(!travel.VmStillWaits(120.0), "over");
      TandemVmAssert(!travel.VmUnderWay(), s"held (\(how)): our V stays");
      TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), keys[how]), "said: " + TandemVmGetStr("notice"));
    }
  }

  // Put back where we joined from (a gate our story keeps shut), V faces the way
  // it faced: its yaw, in degrees, was turned into degrees again.
  public static func TestBackTheWayWeFaced() -> Void {
    TandemVmTestJoinHeld.Scene();
    let player = GetPlayer(GetGameInstance());
    TandemVmPlace(player, player.GetEntityID(), new Vector4(0.0, 0.0, 0.0, 1.0), 90.0);
    let travel = new VmGoingBack();
    travel.VmBack(new Vector4(50.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(RoundF(Rad2Deg(travel.vmYaw)), RoundF(player.GetWorldYaw()), "facing as before");
    TandemVmEqualInt(travel.vmHidden, 1, "far: behind the loading screen");
  }

  // prefabs-guest 2026-12-27: taken back 0 m, no loading screen came and the
  // screen stayed black.
  public static func TestBackNearIsAPlainMove() -> Void {
    TandemVmTestJoinHeld.Scene();
    let player = GetPlayer(GetGameInstance());
    TandemVmPlace(player, player.GetEntityID(), new Vector4(0.0, 0.0, 0.0, 1.0), 90.0);
    let travel = new VmGoingBack();
    travel.VmBack(new Vector4(12.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(travel.vmHidden, 0, "near: no loading screen");
    TandemVmAssert(player.GetWorldPosition().X == 12.0, "moved there");
  }

  // A join 49 m off went under the fast travel's loading screen; none came, and
  // the guest's screen stayed black (2027-01-01).
  public static func TestANearTravelWaitsForNoLoadingScreen() -> Void {
    TandemVmTestJoinHeld.Scene();
    let player = GetPlayer(GetGameInstance());
    TandemVmPlace(player, player.GetEntityID(), new Vector4(0.0, 0.0, 0.0, 1.0), 90.0);
    let travel = new VmNear();
    travel.VmGo(new Vector4(49.0, 0.0, 0.0, 1.0));
    TandemVmAssert(player.GetWorldPosition().X == 49.0, "moved there");
    TandemVmAssert(travel.VmScreenOver(), "no loading screen waited for");
  }
}

@addMethod(TandemTravel)
public func VmScreenOver() -> Bool {
  return this.m_loadingEnded && this.m_landedAt > 0.0;
}

@addMethod(TandemTravel)
public func VmGo(spot: Vector4) -> Void {
  this.m_game = GetGameInstance();
  this.TeleportHidden(GetPlayer(this.m_game), spot, 0.0, 0u);
}

public class VmNear extends TandemTravel {
  private func FastTravelLoadingScreen() -> Void {
    TandemVmAssert(false, "a loading screen was asked for");
  }
}

// (The hidden teleport's facing, in radians as every caller gives it.)
public class VmGoingBack extends TandemTravel {
  public let vmYaw: Float;
  public let vmHidden: Int32;

  private func TeleportHidden(local: ref<PlayerPuppet>, spot: Vector4, yaw: Float, partner: Uint32) -> Void {
    this.vmYaw = yaw;
    this.vmHidden += 1;
  }
}

@addMethod(TandemTravel)
public func VmBack(to: Vector4) -> Void {
  this.m_game = GetGameInstance();
  this.GoBack(to, -1);
}
