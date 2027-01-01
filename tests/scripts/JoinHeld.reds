// A join that cannot go yet says what holds it (scripts/tandem/Travel.reds
// JoinHeld, TellArrivalWait), and an offer nobody answered is said to who
// asked (TellNoAnswer).

public abstract class VmStubsJoinHeld {
  // story::JoinHeldBy with our story frozen: a moment's locks alone.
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
public func VmWaits(now: Float, along: Bool) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = 2u;
  this.WaitToJoin(5u, 7u, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, TDBID.None(), 0ul, along);
}

@addMethod(TandemTravel)
public func VmStillWaits(now: Float) -> Bool {
  this.m_now = now;
  this.JoinWhenFree();
  return IsDefined(this.m_waitingJoin);
}

@addMethod(TandemTravel)
public func VmUnderWay() -> Bool {
  return this.m_trip || this.m_arriving;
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

  // No limits (the user, 2027-01-01): a fight of ours, the police, a call.
  public static func TestNothingHoldsAJoin() -> Void {
    for lock in [n"InCombat", n"PreventionSystem", n"PhoneCall_Restriction"] {
      let travel = TandemVmTestJoinHeld.Scene();
      TandemVmSetInt("note joins", 1);
      TandemVmSetInt("joins", 0);
      VmSession.At(5u, new Vector4(90.0, 0.0, 0.0, 1.0));
      (TandemVmGet("system:FastTravelSystem") as VmFastTravel).VmLock(lock);
      travel.VmOffered(100.0);
      TandemVmAssert(travel.Accept(), "goes: " + NameToString(lock));
      TandemVmEqualInt(TandemVmGetInt("joins"), 1, "our own way, not the game's locked one");
      TandemVmEqualStr(TandemVmGetStr("answer"), "5 4 true", "they are told");
      TandemVmSetInt("note joins", 0);
    }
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

@wrapMethod(TandemTravel)
private func HiddenJoin(local: ref<PlayerPuppet>, player: Uint32, at: Vector4, yaw: Float) -> Void {
  if TandemVmGetInt("note joins") == 0 {
    wrappedMethod(local, player, at, yaw);
    return;
  }
  TandemVmSetInt("joins", TandemVmGetInt("joins") + 1);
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
