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

  // Put back where we joined from (a gate our story keeps shut), V faces the way
  // it faced: its yaw, in degrees, was turned into degrees again.
  public static func TestBackTheWayWeFaced() -> Void {
    TandemVmTestJoinHeld.Scene();
    let player = GetPlayer(GetGameInstance());
    TandemVmPlace(player, player.GetEntityID(), new Vector4(0.0, 0.0, 0.0, 1.0), 90.0);
    let travel = new VmGoingBack();
    travel.VmBack(new Vector4(50.0, 0.0, 0.0, 1.0));
    TandemVmEqualInt(RoundF(Rad2Deg(travel.vmYaw)), RoundF(player.GetWorldYaw()), "facing as before");
  }
}

// (The hidden teleport's facing, in radians as every caller gives it.)
public class VmGoingBack extends TandemTravel {
  public let vmYaw: Float;

  private func TeleportHidden(local: ref<PlayerPuppet>, spot: Vector4, yaw: Float, partner: Uint32) -> Void {
    this.vmYaw = yaw;
  }
}

@addMethod(TandemTravel)
public func VmBack(to: Vector4) -> Void {
  this.m_game = GetGameInstance();
  this.GoBack(to, -1);
}
