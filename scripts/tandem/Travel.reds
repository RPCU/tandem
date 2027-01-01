// Fast travel together, and regroup (docs/architecture/travel.md, milestone 4).
//
// Players stay free to be anywhere: nobody is ever moved without saying yes.
//
// - When our V arrives from a fast travel (a data terminal, the map), the
//   others are offered to join it (Regroup, reason 0) with the point it
//   used. Our own fast travel is seen where vanilla performs it
//   (FastTravelSystem.PerformFastTravel, wrapped below), the arrival when
//   V has moved and the world has run for a moment after the loading screen.
// - An offer from another player shows the game's own way: an on-screen
//   message and an input hint on the phone key ("Join NAME"), the key that
//   answers a holocall. Pressing it joins them; the offer lapses after 15 s
//   (they are told we stay).
// - Joining goes the game's way: our own fast travel to the same point when
//   we know it (PerformFastTravelRequest: its loading screen, streaming,
//   camera); else the same steps to that point's marker without adding it
//   to our map; else, far away, our fast travel point nearest to them, then
//   a short hop next to them; close by, the hop alone (a teleport).
// - The regroup action: the world map's marker of a player (Markers.reds),
//   held like a fast travel point ("Join NAME"), brings us to them the same
//   way. Fast travel locks (combat, a vehicle, the police, a call, a quest
//   of the host's) block it too; a guest's own quest locks do not: its
//   story waits in the session (story::JoinHeldBy).
// - The story's "offer to join" (a far guest when a scene starts) calls
//   TandemTravel.OfferRegroup(game, player, 2, title).
// - The arrival: a join chosen in the co-op menu (TandemNative.ChooseArrival)
//   was the player's yes. At its first welcome our V goes beside the host,
//   no prompt, behind the fast travel's loading screen whatever the distance
//   (no fast travel point needed: a new V has none), once our V is free to
//   go (not in a locked scene, a vehicle or down). Our own fast travel locks
//   do not hold it: they are our own story's, which waits in the session.

public class TandemTravelOffer {
  public let player: Uint32;
  public let offer: Uint32;
  public let reason: Int32;
  public let point: TweakDBID;
  public let marker: Uint64;
  public let position: Vector4;
  public let yaw: Float;
  public let label: String;
  public let shownAt: Float;
  // Our player's own choice (JoinHow's limits hold it).
  public let chosen: Bool;
}

// Where a player last arrived by fast travel: joining them later goes to
// that point the same way while they are still near it.
public class TandemTravelArrival {
  public let player: Uint32;
  public let point: TweakDBID;
  public let marker: Uint64;
  public let position: Vector4;
}

// A fast travel point of ours, and how far it is from a place.
public class TandemTravelPoint {
  public let point: ref<FastTravelPointData>;
  public let away: Float;
}

public class TandemTravel {
  // How long an offer is shown; how near counts as together already; how
  // far a hop alone may go (no loading screen); how near to its player a
  // fast travel point must be to travel by it.
  public static func OfferSeconds() -> Float {
    return 15.0;
  }

  public static func TogetherMetres() -> Float {
    return 60.0;
  }

  public static func HopMetres() -> Float {
    return 150.0;
  }

  // A hop longer than this goes behind the fast travel's loading screen
  // (HiddenJoin), never as a visible jump.
  public static func PlainHopMetres() -> Float {
    return 40.0;
  }

  // Within this the world is taken as loaded: no loading screen may come, and
  // the fast travel's black then stays until the game is restarted (0 m
  // 2026-12-26; 49 m, a guest's Join at Lizzie's, 2027-01-01; 95 m had one).
  public static func LoadedMetres() -> Float {
    return 120.0;
  }

  // How far our V may be taken in a moment, with nothing to explain it,
  // before the others are offered to join it (WatchJump).
  public static func JumpMetres() -> Float {
    return 50.0;
  }

  private let m_game: GameInstance;
  private let m_you: Uint32;
  // Real time (the offers' lapses) and the world's (our trip's waits: a
  // loading screen stops it), this tick (TandemClock).
  private let m_now: Float;
  private let m_world: Float;
  // Our V's place at the last tick, on the world's time (WatchJump); until
  // when (real time) a move of ours is expected; a jump nothing explained,
  // waiting for our V to stand (world time, 0: none); our last offer.
  private let m_lastAt: Vector4;
  private let m_lastAtWorld: Float;
  private let m_ownMoveUntil: Float;
  private let m_jumpedAt: Float;
  private let m_offeredAt: Float;
  // Our trip under way: since when (world time), from where, by which
  // point; for whom (0: our own fast travel, offered to the others on
  // arrival).
  private let m_trip: Bool;
  private let m_tripSince: Float;
  private let m_tripFrom: Vector4;
  private let m_tripPoint: TweakDBID;
  private let m_tripMarker: Uint64;
  private let m_landedAt: Float;
  private let m_joining: Uint32;
  private let m_joinAt: Vector4;
  private let m_joinYaw: Float;
  // The offer on screen, and the phone key while it is.
  private let m_offer: ref<TandemTravelOffer>;
  // An offer that came under a full screen of ours (a shop, the map, the hub
  // menu): shown once that closes (ShowOnceFree), its 15 s from then.
  private let m_offerHeld: ref<TandemTravelOffer>;
  // A guest: when our V was last beside the host (TakenAlong), and the
  // host's offer we follow without a question, on the next tick.
  private let m_besideHostAt: Float;
  // The host taken from beside us, a gate perhaps between: until its loading
  // screen is over (HeldAlong), since when, and when it last showed.
  private let m_alongHeld: ref<TandemTravelOffer>;
  private let m_alongHeldAt: Float;
  private let m_alongFreeAt: Float;
  private let m_along: ref<TandemTravelOffer>;
  // Where the host was taken while we go along, a gate perhaps between:
  // offered once we have arrived.
  private let m_alongLater: ref<TandemTravelOffer>;
  // Arrived behind a second loading screen (Hop): whom the story took, said
  // once that one is over too.
  private let m_alongSay: Uint32;
  // A join waiting for the screen over our world to close (Screens.reds),
  // its answer sent; taken along or not.
  private let m_waitingJoin: ref<TandemTravelOffer>;
  private let m_waitingAlong: Bool;
  private let m_joinAnswered: Bool;
  private let m_listening: Bool;
  private let m_held: Bool;
  private let m_arrivals: array<ref<TandemTravelArrival>>;
  // Our latest arrival, for an offer made later (the story's).
  private let m_lastPoint: TweakDBID;
  private let m_lastMarker: Uint64;
  private let m_lastArrival: Vector4;
  // The last player who made us an offer or answered ours (test commands).
  private let m_partner: Uint32;
  // The fast travel's loading screen (blackboard FastTRavelSystem): our
  // listener, and whether it has ended since our trip began, and when.
  private let m_loadingListener: ref<CallbackHandle>;
  private let m_loadingEnded: Bool;
  // The host's story keeps a door by us locked (WatchDoors), a way out owed
  // until then.
  private let m_shut: Bool;
  private let m_shutUntil: Float;
  private let m_doorsAt: Float;
  private let m_loadingEndedAt: Float;
  // The arrival (ArriveBeside): the host to go to (0: none), since when
  // (real time; 0: not ticked yet), and whether the trip under way is it.
  private let m_arrival: Uint32;
  private let m_arrivalSince: Float;
  // What the arrival waits for, said as it changes (pair-aggro's partner
  // waited 90 s for an unsaid reason, 2026-11-29).
  private let m_arrivalWhy: String;
  // The same said to the player, once an arrival (TellArrivalWait).
  private let m_arrivalTold: Bool;
  // The player we asked to join us (the phone's row), since when: with no
  // answer once their offer has lapsed, we are told (TellNoAnswer).
  // Our last join of our own choice (real time; 0: none), and whom the
  // trip under way goes near, not to (they stand past guards; 0: nobody).
  private let m_chosenAt: Float;
  private let m_near: Uint32;
  private let m_asked: Uint32;
  private let m_askedAt: Float;
  // Our world stands still in the session, as System.WatchStill says it
  // ("": it runs).
  private let m_stillWhy: String;
  private let m_arriving: Bool;
  // This arrival is a join's far hop in a session we are in (HiddenJoin), not
  // the session's own.
  private let m_regrouping: Bool;
  // The trip under way: the story took the host away, and us with it.
  private let m_tripAlong: Bool;
  // The arrival lands in the host's moment only its view shows: the curtain
  // over the loading screen's end until our watch begins (story::Arrival).
  private let m_arriveWatch: Bool;
  private let m_arriveCurtain: Bool;
  // The recorder's own follower, solo (recorder_full: RecordTick): our
  // arrivals' offers are recorded, nobody hears them.
  private let m_recording: Bool;

  // How long the arrival waits for our V to be free to go, and how near
  // the host it must land not to be moved again after the loading screen.
  public static func ArrivalSeconds() -> Float {
    return 90.0;
  }

  public static func ArrivalNearMetres() -> Float {
    return 30.0;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    let blackboard = this.TravelBoard();
    if IsDefined(blackboard) && !IsDefined(this.m_loadingListener) {
      this.m_loadingListener = blackboard.RegisterListenerBool(GetAllBlackboardDefs().FastTRavelSystem.FastTravelLoadingScreenFinished, this, n"OnLoadingScreenFinished");
    }
  }

  public func Stop() -> Void {
    this.Hide();
    this.m_trip = false;
    this.m_joining = 0u;
    this.m_alongHeld = null;
    this.m_along = null;
    this.m_alongLater = null;
    this.m_alongSay = 0u;
    this.m_jumpedAt = 0.0;
    this.m_asked = 0u;
    this.m_near = 0u;
    this.m_offerHeld = null;
    TandemNative.TakenFarClear();
    this.m_arrival = 0u;
    this.m_arriving = false;
    ArrayClear(this.m_arrivals);
    let blackboard = this.TravelBoard();
    if IsDefined(blackboard) && IsDefined(this.m_loadingListener) {
      blackboard.UnregisterListenerBool(GetAllBlackboardDefs().FastTRavelSystem.FastTravelLoadingScreenFinished, this.m_loadingListener);
    }
    this.m_loadingListener = null;
  }

  private func TravelBoard() -> ref<IBlackboard> {
    return GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().FastTRavelSystem);
  }

  // The fast travel's loading screen is over (vanilla's FastTravelSystem
  // waits for the same before its autosave): the game is drawn again.
  protected cb func OnLoadingScreenFinished(value: Bool) -> Bool {
    TandemNative.HookRan(n"Travel.TandemTravel.OnLoadingScreenFinished");
    if value && (this.m_trip || this.m_alongSay != 0u) {
      this.m_loadingEnded = true;
      this.m_loadingEndedAt = EngineTime.ToFloat(GameInstance.GetSimTime(this.m_game));
      TandemNative.Log("travel: the fast travel's loading screen is over");
    }
    return false;
  }

  // A regroup offer is on screen (the phone key is its: Comms.reds).
  public func ShowingOffer() -> Bool {
    return IsDefined(this.m_offer);
  }

  // The phone key is not a story offer's to take now (TandemOfferKey): our
  // regroup offer is on it, a call rings, or a passenger's waypoint is offered.
  public func KeyTaken() -> Bool {
    let comms = TandemComms.Of(this.m_game);
    return IsDefined(this.m_offer) || this.CallRinging() || IsDefined(comms) && comms.FollowOffered();
  }

  public static func Of(game: GameInstance) -> ref<TandemTravel> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Travel() : null;
  }

  // ---- the API (the story work, the map, commands) ----

  // Offer `player` (0: everyone) to come to us. reason: 0 fast travel, 1
  // asked, 2 story (label: what starts), 3 teleport. Answers the offer's id
  // (0: not in a session).
  public static func OfferRegroup(game: GameInstance, player: Uint32, reason: Int32, label: String) -> Uint32 {
    let travel = TandemTravel.Of(game);
    return IsDefined(travel) ? travel.Offer(player, reason, label) : 0u;
  }

  // An offer is on screen (the phone key is ours until it goes).
  public func Showing() -> Bool {
    return IsDefined(this.m_offer);
  }

  // Fast travel is held by the phone's call alone (PhoneCall_Restriction):
  // it lifts as the call ends.
  // Our V held by a workspot (a stool, a bench, a bed), not a vehicle's
  // seat (the game's own lock holds those): a teleport would land it still
  // in it, unable to walk; it gets up first.
  public static func Seated(game: GameInstance, local: ref<PlayerPuppet>) -> Bool {
    return IsDefined(local) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(local) && !VehicleComponent.IsMountedToVehicle(game, local);
  }

  // A fast travel or a jump of ours is under way (its fade, its loading
  // screen): it runs on the world's time.
  public static func OnTrip(game: GameInstance) -> Bool {
    let system = TandemSystem.Of(game);
    let travel = IsDefined(system) ? system.Travel() : null;
    return IsDefined(travel) && travel.m_trip;
  }

  public static func PhoneLocked(game: GameInstance) -> Bool {
    let travel = GameInstance.GetScriptableSystemsContainer(game).Get(n"FastTravelSystem") as FastTravelSystem;
    return IsDefined(travel) && !travel.IsFastTravelEnabled() && Equals(travel.TandemLocks(), "PhoneCall_Restriction");
  }

  // Go to `player` now (the regroup action). False when it cannot be done.
  public static func RegroupTo(game: GameInstance, player: Uint32) -> Bool {
    let travel = TandemTravel.Of(game);
    return IsDefined(travel) && travel.JoinPlayer(player);
  }

  // The same by our player's choice (the phone, the map): not into a fight
  // or past guards, nor again at once (travel::HowToJoin). The story's own
  // (its offers, a watch that ended far off) are RegroupTo.
  public static func ChooseJoin(game: GameInstance, player: Uint32) -> Bool {
    let travel = TandemTravel.Of(game);
    return IsDefined(travel) && travel.JoinPlayer(player, true);
  }

  // No wait for the next chosen join: a session anew, a respawn. (A load
  // makes this system anew.)
  public func ForgetChosen() -> Void {
    this.m_chosenAt = 0.0;
  }

  public func Offer(player: Uint32, reason: Int32, label: String) -> Uint32 {
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) || this.m_you == 0u {
      return 0u;
    }
    let at = local.GetWorldPosition();
    // Still by the point we arrived at: joiners can travel by it.
    let point = TDBID.None();
    let marker = 0ul;
    if TDBID.IsValid(this.m_lastPoint) && Vector4.Distance(at, this.m_lastArrival) < 50.0 {
      point = this.m_lastPoint;
      marker = this.m_lastMarker;
    }
    let offer = TandemNative.SendRegroup(player, reason, point, TandemNative.NodeRefOf(marker), at, local.GetWorldOrientation(), label);
    if player == 0u {
      this.m_offeredAt = this.m_now;
    }
    // (Together already, it is not shown to them: no answer to wait for.)
    if player != 0u && reason == 1 && Vector4.Distance(at, TandemNative.RemotePosition(player)) >= TandemTravel.TogetherMetres() {
      this.m_asked = player;
      this.m_askedAt = this.m_now;
    }
    let whom = player == 0u ? "everyone" : this.NameOf(player);
    TandemNative.Log(s"travel: offered \(whom) to join us (offer \(offer), reason \(reason))");
    return offer;
  }

  public func JoinPlayer(player: Uint32, opt chosen: Bool) -> Bool {
    let at = TandemNative.RemotePosition(player);
    if at.W == 0.0 {
      TandemNative.Log(s"travel: player \(player) is nowhere yet");
      return false;
    }
    at.W = 1.0;
    // By the point they arrived at, if they are still near it.
    let point = TDBID.None();
    let marker = 0ul;
    for arrival in this.m_arrivals {
      if arrival.player == player && Vector4.Distance(arrival.position, at) < 100.0 {
        point = arrival.point;
        marker = arrival.marker;
      }
    }
    return this.Join(player, 0u, at, TandemNative.RemoteYaw(player), point, marker, false, chosen);
  }

  // ---- every tick (TandemSystem, once the world plays) ----

  // A pause menu, ours or a partner's, holds every world and tick, not the
  // clock: an offer up or kept, a wait for its answer and a join that waits
  // for our V stand still too (0.5 s: a hitch at most).
  private func Follow(now: Float) -> Void {
    // steps: only half a second and more counts
    let still = this.m_now > 0.0 ? now - this.m_now : 0.0;
    this.m_now = now;
    if still <= 0.5 {
      return;
    }
    this.m_askedAt += still;
    for offer in [this.m_offer, this.m_offerHeld, this.m_waitingJoin] {
      if IsDefined(offer) {
        offer.shownAt += still;
      }
    }
  }

  public func Tick(now: Float, you: Uint32) -> Void {
    this.Follow(now);
    this.m_world = TandemClock.World(this.m_game);
    this.m_you = you;
    // A fast travel of ours under way: its loading screen is next, and the
    // engine's frames may stop behind it, its own controllers' signs with
    // them (a 30 s fast travel read as a crash, 2026-11-27): the sign from
    // here, each tick until the screen is over (Loading.reds).
    if this.m_trip && !this.m_loadingEnded {
      TandemNative.LoadingSign();
    }
    for item in TandemNative.TakeRegroups() {
      if item.kind == 1 {
        this.Offered(item);
      } else if item.kind == 2 {
        this.Answered(item);
      }
    }
    if IsDefined(this.m_offer) && now - this.m_offer.shownAt > TandemTravel.OfferSeconds() {
      // No answer to a lapsed offer: its maker lets it lapse on its side too,
      // and a maker that left and joined again in between made no such offer
      // in its new session (soak-host: "answers our regroup offer 7, and we
      // made 0", 2026-11-22).
      TandemNative.Log(s"travel: offer \(this.m_offer.offer) of \(this.NameOf(this.m_offer.player)) lapsed");
      this.Hide();
    }
    this.TellNoAnswer();
    this.ShowOnceFree();
    if !this.ArrivalHeld() {
      this.TryArrival();
    }
    this.NoteBeside();
    this.HeldAlong();
    this.FollowAlong();
    this.JoinWhenFree();
    this.FollowTrip();
    this.SayAlongAfter();
    this.WatchJump();
    this.WatchDoors();
  }

  // The recorder, solo (System.reds RecordFull, recorder_full): our own
  // fast travels followed as in a session, each arrival's offer to the
  // others recorded as a host's game sends it. Nothing else of a session's
  // (no offer shown, no jump watched, no arrival).
  public func RecordTick(now: Float) -> Void {
    this.m_now = now;
    this.m_world = TandemClock.World(this.m_game);
    this.m_recording = true;
    if this.m_trip && !this.m_loadingEnded {
      TandemNative.LoadingSign();
    }
    this.FollowTrip();
  }

  // ---- the arrival ----

  // Our world stands still while we tick (`why`, from what the game says),
  // or runs again (""): the arrival waits for it in words, its give-up not
  // counting meanwhile (as behind a loading screen), and goes on by itself
  // once it runs.
  public func WorldStill(why: String) -> Void {
    this.m_stillWhy = why;
  }

  // Before "playing" (our tick runs Tick only from then), while our world
  // stands still: the arrival's wait, said.
  public func StillTick(now: Float, you: Uint32) -> Void {
    this.m_now = now;
    this.m_world = TandemClock.World(this.m_game);
    this.m_you = you;
    this.ArrivalHeld();
  }

  // Our first welcome in a join the co-op menu chose: beside `host` once
  // our V is free to go (TryArrival).
  public func ArriveBeside(host: Uint32) -> Void {
    this.m_arrival = host;
    this.m_arrivalSince = 0.0;
    this.m_arrivalTold = false;
    TandemNative.Log(s"arrival: to \(this.NameOf(host)) once our V is free to go");
  }

  // From the join until that arrival is over (or given up).
  public func OnArrival() -> Bool {
    return this.m_arrival != 0u || this.m_arriving;
  }

  // Given up now (a new V's opening past its bound, Story.reds
  // OpeningTick, which tells the player): the marker and Join as after any.
  public func GiveUpArrival(why: String) -> Void {
    if this.m_arrival == 0u {
      return;
    }
    let name = this.NameOf(this.m_arrival);
    this.m_arrival = 0u;
    TandemNative.Log(s"arrival: given up (\(why)): \(name)'s marker and Join \(name) bring us there");
  }

  // Why our V cannot go yet ("": it can).
  // The host's story state (its tier) was heard.
  private func StoryHeard(host: Uint32) -> Bool {
    let story = TandemStorySystem.Get(this.m_game);
    return !IsDefined(story) || story.TierOf(host) != 0;
  }

  private func ArrivalWait(local: ref<PlayerPuppet>, host: Uint32, at: Vector4) -> String {
    if !IsDefined(local) {
      return "no V";
    }
    if at.W == 0.0 {
      return "the host is nowhere yet";
    }
    // Its story heard first (a moment to watch, its tier): where we land
    // and how we live its moment are decided under the loading screen
    // (Go), and decided before its word they missed its cutscene's black
    // (coop-arrive-cutscene, 2026-12-20: the word came 33 ms later). Two
    // seconds at most: a host that said none goes as before.
    if !this.StoryHeard(host) && this.m_now - this.m_arrivalSince < 2.0 {
      return "the host's story not heard yet";
    }
    // A new V's own opening first (Story.reds OpeningTick): it lets our V
    // go, then our story is held and the session's joined. Its time is not
    // counted (the opening has its own bound, which gives the arrival up).
    let story = TandemStorySystem.Get(this.m_game);
    if IsDefined(story) && story.OpeningHolds() {
      this.m_arrivalSince = MaxF(this.m_now, 0.001);
      return "our V's opening plays first";
    }
    let held = this.BodyHeld(local);
    if StrLen(held) > 0 {
      return held;
    }
    // A screen over our world (a shop, the hub menu): the loading screen
    // would hide it unclosed (Screens.reds). Its time is not counted.
    if !TandemScreens.FreeToMove(this.m_game, false, "the arrival") {
      this.m_arrivalSince = MaxF(this.m_now, 0.001);
      return "a screen is up";
    }
    return "";
  }

  // What holds our V's body where it is ("": nothing), in this order: a
  // vehicle, a workspot (a stool, a bench: teleported from it, V could not
  // walk, #1037), a scene that holds it (our own story's), down.
  private func BodyHeld(local: ref<PlayerPuppet>) -> String {
    if VehicleComponent.IsMountedToVehicle(this.m_game, local) {
      return "in a vehicle";
    }
    if TandemTravel.Seated(this.m_game, local) {
      return "in a workspot";
    }
    if PlayerPuppet.GetSceneTier(local) >= 3 {
      return "in a scene";
    }
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(system) && IsDefined(system.Revive()) && system.Revive().IsDown() {
      return "down";
    }
    return "";
  }

  // The arrival waits for our V: the player is told what for, once it has
  // lasted 3 s (a save made in a car, a stool, a scene of our own): nothing on
  // screen said that a join was waiting, for up to 90 s.
  private func TellArrivalWait(wait: String, name: String) -> Void {
    if this.m_arrivalTold || this.m_now - this.m_arrivalSince < 3.0 {
      return;
    }
    let key = TandemTravel.ArrivalWaitKey(wait);
    if StrLen(key) == 0 {
      return;
    }
    this.m_arrivalTold = true;
    this.Notice(key, 8.0, name);
  }

  // What the player reads for a wait they can end, or that ends by itself
  // ("": nothing to say).
  public static func ArrivalWaitKey(wait: String) -> String {
    switch wait {
      case "in a vehicle":
        return "Travel-WaitVehicle";
      case "in a workspot":
        return "Travel-GetUp";
      case "in a scene":
        return "Travel-WaitScene";
      default:
        return "";
    }
  }

  private func SayArrivalWait(wait: String) -> Void {
    if NotEquals(wait, this.m_arrivalWhy) {
      this.m_arrivalWhy = wait;
      if StrLen(wait) > 0 {
        TandemNative.Log(s"arrival: waiting (\(wait))");
      }
    }
  }

  // Our world stands still (System.WatchStill): the arrival waits for it,
  // in words, its give-up not counted (no fault of the host's; once it runs
  // we go, TryArrival).
  private func ArrivalHeld() -> Bool {
    if this.m_arrival == 0u || this.m_trip || this.m_you == 0u || StrLen(this.m_stillWhy) == 0 {
      return false;
    }
    this.SayArrivalWait(s"our world stands still: \(this.m_stillWhy)");
    this.m_arrivalSince = MaxF(this.m_now, 0.001);
    return true;
  }

  private func TryArrival() -> Void {
    if this.m_arrival == 0u || this.m_trip {
      return;
    }
    // The session ended before we could go: nobody to go to.
    if this.m_you == 0u {
      this.m_arrival = 0u;
      TandemNative.Log("arrival: dropped, out of the session");
      return;
    }
    if this.m_arrivalSince <= 0.0 {
      this.m_arrivalSince = MaxF(this.m_now, 0.001);
    }
    let host = this.m_arrival;
    let name = this.NameOf(host);
    let local = GetPlayer(this.m_game);
    let at = TandemNative.RemotePosition(host);
    let wait = this.ArrivalWait(local, host, at);
    this.SayArrivalWait(wait);
    if StrLen(wait) > 0 {
      this.TellArrivalWait(wait, name);
      if this.m_now - this.m_arrivalSince > TandemTravel.ArrivalSeconds() {
        this.m_arrival = 0u;
        TandemNative.Log(s"arrival: given up (\(wait)): \(name)'s marker and Join \(name) bring us there");
        // (Not beside them: how to get there.)
        this.Notice("Session-JoinedApart", 8.0, name);
      }
      return;
    }
    this.m_arrival = 0u;
    at.W = 1.0;
    let yaw = TandemNative.RemoteYaw(host);
    let distance = Vector4.Distance(local.GetWorldPosition(), at);
    if distance < TandemTravel.TogetherMetres() {
      TandemNative.Log(s"arrival: beside \(name) already (\(RoundF(distance)) m)");
      TandemText.Notice(this.m_game, "Session-JoinedOf", name);
      return;
    }
    let travel = this.FastTravel();
    if IsDefined(travel) && !travel.IsFastTravelEnabled() {
      TandemNative.Log(s"arrival: our own fast travel locks are on (\(travel.TandemLocks()): our story's, held in the session): not for the arrival");
    }
    this.Go(local, host, at, yaw, distance);
  }

  // The arrival's jump, behind the fast travel's loading screen.
  private func Go(local: ref<PlayerPuppet>, host: Uint32, at: Vector4, yaw: Float, distance: Float) -> Void {
    let name = this.NameOf(host);
    this.m_joinAt = at;
    this.m_joinYaw = yaw;
    this.m_arriving = true;
    this.m_regrouping = false;
    // Where we land and how we live the host's moment, decided now, under
    // the loading screen (story::Arrival): at its staged scene's edge, or
    // behind the host; watching from the first frame a cinematic.
    let story = TandemStorySystem.Get(this.m_game);
    let flags = IsDefined(story) ? story.StoryFlagsOf(host) : 0;
    let tier = IsDefined(story) ? story.TierOf(host) : 0;
    let spot = TandemStory.ArrivalSpot(at.X, at.Y, at.Z, yaw, tier, (flags & 16) != 0, (flags & 64) != 0);
    let kind = TandemStory.ArrivalKind();
    this.m_arriveWatch = (kind & 2) != 0;
    this.m_arriveCurtain = false;
    this.BeginTrip(TDBID.None(), 0ul, host);
    this.TeleportHidden(local, Vector4(spot.X, spot.Y, spot.Z, 1.0), spot.W, host);
    TandemNative.Log(s"arrival: joining \(name) behind the fast travel's loading screen (\(RoundF(distance)) m)\((kind & 1) != 0 ? ", at its scene's edge" : "")\(this.m_arriveWatch ? ", watching its moment" : "")");
  }

  // The loading screen of an arrival into a moment only the host's view
  // shows is over: black at once until the watch begins (Spectate.reds
  // starts it on its next check; the curtain lifts by itself at worst).
  private func ArrivalCurtain() -> Void {
    if !this.m_arriving || !this.m_arriveWatch || this.m_arriveCurtain || !this.m_loadingEnded {
      return;
    }
    this.m_arriveCurtain = true;
    let story = TandemStorySystem.Get(this.m_game);
    let curtain = IsDefined(story) ? story.Curtain() : null;
    if IsDefined(curtain) {
      curtain.Close(0.05);
      TandemNative.Log("arrival: into the host's moment: black until we watch it");
    }
  }

  // The trip is over (FollowTrip): near enough, we stay where the loading
  // screen left us; the host walked on meanwhile, the last metres.
  // True: behind one more loading screen (Hop).
  private func Arrived(host: Uint32) -> Bool {
    let hidden = false;
    this.m_arriving = false;
    // The arrival's black counted from the screen we show: closed as the
    // loading screen ended, it still showed for 1.5 s, and the watch, which
    // begins once grouped beside the host, came after the curtain's limit
    // (coop-arrive-cutscene, 2026-12-20).
    if this.m_arriveCurtain {
      let story = TandemStorySystem.Get(this.m_game);
      let curtain = IsDefined(story) ? story.Curtain() : null;
      if IsDefined(curtain) {
        curtain.FromNow();
      }
    }
    let local = GetPlayer(this.m_game);
    let at = TandemNative.RemotePosition(host);
    if IsDefined(local) && at.W != 0.0 && Vector4.Distance(local.GetWorldPosition(), at) > TandemTravel.ArrivalNearMetres() {
      hidden = this.Hop(host);
    } else {
      TandemNative.Log(s"travel: arrived next to \(this.NameOf(host)) (the arrival)");
    }
    let own = TandemStorySystem.Get(this.m_game);
    if IsDefined(own) {
      own.FreeFromOpening();
    }
    // (A regroup's far hop said so too, in a session joined long before.)
    if !this.m_regrouping {
      TandemText.Notice(this.m_game, "Session-JoinedOf", this.NameOf(host));
    }
    return hidden;
  }

  // Where the story took the host, and us with it: a loading screen nobody
  // asked for says why once it is over, the last hop's own too (`hidden`).
  private func SayAlong(host: Uint32, hidden: Bool) -> Void {
    if !this.m_tripAlong {
      return;
    }
    this.m_tripAlong = false;
    if hidden {
      this.m_alongSay = host;
      this.m_loadingEnded = false;
      this.m_landedAt = this.m_world;
      return;
    }
    this.Notice("Travel-Along", 5.0, this.NameOf(host));
    this.OfferLater();
  }

  // Behind the last hop's loading screen: said 1.5 s after it, as a trip's
  // end is (30 s of the world's time without a word of it, too).
  private func SayAlongAfter() -> Void {
    if this.m_alongSay == 0u {
      return;
    }
    let over = this.m_loadingEnded && this.m_world - this.m_loadingEndedAt >= 1.5;
    if !over && this.m_world - this.m_landedAt < 30.0 {
      return;
    }
    let host = this.m_alongSay;
    this.m_alongSay = 0u;
    this.Notice("Travel-Along", 5.0, this.NameOf(host));
    this.OfferLater();
  }

  private func OfferLater() -> Void {
    let offer = this.m_alongLater;
    this.m_alongLater = null;
    if IsDefined(offer) {
      offer.shownAt = this.m_now;
      this.Show(offer);
    }
  }

  // ---- taken along (a guest beside the host when a quest moves it) ----

  // Our V beside the host's (grouped, within the moment's 40 m): if a
  // quest's teleport takes the host now, we go along (TakenAlong).
  private func NoteBeside() -> Void {
    if this.m_you == 0u || TandemNative.IsHost() {
      return;
    }
    let story = TandemStorySystem.Get(this.m_game);
    if !IsDefined(story) || !story.Grouped() {
      return;
    }
    let distance = story.DistanceToHost();
    if distance >= 0.0 && distance < 40.0 {
      this.m_besideHostAt = this.m_now;
    }
  }

  // The host was taken somewhere else (reason 3) while we stood beside it:
  // shared play resumes there, so we go along at once, with no question
  // (the user's rule, 2026-11-21), the game's own way: a fast travel's
  // loading screen (Join, every hop hidden). Not when the game's fast travel locks hold us (the
  // offer then, as before), nor across a gate our own story keeps closed:
  // with one that may lie between, behind its loading screen the host's game
  // does not know its side yet, and we wait for it (HeldAlong). The rule:
  // core's travel::GoesAlong.
  private func TakenAlong(e: TandemRegroup, offer: ref<TandemTravelOffer>) -> Bool {
    let story = TandemStorySystem.Get(this.m_game);
    let world = IsDefined(story) ? story.World() : null;
    let travel = this.FastTravel();
    let grouped = IsDefined(story) && story.Grouped() && e.player == story.HostPlayer();
    let locked = !IsDefined(travel) || IsNameValid(travel.TandemJoinLock());
    let goes = TandemNative.GoesAlong(e.reason == 3, grouped, this.m_now - this.m_besideHostAt, IsDefined(world) && world.GateBetween(), IsDefined(world) && world.GateMayLie(), TandemTravel.Loads(e.player), locked);
    if goes == 3 {
      TandemNative.Log("travel: the host was taken across a gate our story keeps closed: offered, not followed");
    }
    if goes == 2 {
      this.m_alongHeld = offer;
      this.m_alongHeldAt = this.m_now;
      this.m_alongFreeAt = this.m_now;
      TandemNative.Log("travel: the host was taken from beside us, and a gate our story keeps closed may lie between: its loading screen first");
      return true;
    }
    if goes != 1 {
      return false;
    }
    this.m_along = offer;
    TandemNative.Log(s"travel: the host was taken from beside us: going along (offer \(e.offer))");
    return true;
  }

  // Behind a loading screen, as its game says (kPresenceLoading).
  private static func Loads(player: Uint32) -> Bool {
    return (TandemPresence.Flags(player) & 8) != 0;
  }

  // The host's loading screen over (its gates said within a moment of it, or
  // a minute gone): along; offered when a gate does lie between, or when a
  // minute on it still loads (its side is then the one it had before).
  private func HeldAlong() -> Void {
    if !IsDefined(this.m_alongHeld) {
      return;
    }
    let offer = this.m_alongHeld;
    if TandemTravel.Loads(offer.player) && this.m_now - this.m_alongHeldAt < 60.0 {
      this.m_alongFreeAt = this.m_now;
      return;
    }
    if this.m_now - this.m_alongFreeAt < 1.5 {
      return;
    }
    this.m_alongHeld = null;
    let story = TandemStorySystem.Get(this.m_game);
    let world = IsDefined(story) ? story.World() : null;
    if this.m_you == 0u || !IsDefined(world) || this.m_trip {
      return;
    }
    let loads = TandemTravel.Loads(offer.player);
    if loads || world.GateBetween() {
      TandemNative.Log(loads ? "travel: the host still loads after a minute, its side of our gates not known: offered, not followed" : "travel: the host was taken across a gate our story keeps closed: offered, not followed");
      offer.shownAt = this.m_now;
      this.Show(offer);
      return;
    }
    TandemNative.Log(s"travel: the host was taken from beside us: going along (offer \(offer.offer), no gate between)");
    this.m_along = offer;
  }

  private func FollowAlong() -> Void {
    if !IsDefined(this.m_along) {
      return;
    }
    let offer = this.m_along;
    this.m_along = null;
    // Where the host is now, if it moved on since.
    let at = TandemNative.RemotePosition(offer.player);
    let yaw = TandemNative.RemoteYaw(offer.player);
    if at.W == 0.0 || Vector4.Distance(at, offer.position) > 100.0 {
      at = offer.position;
      yaw = offer.yaw;
    }
    at.W = 1.0;
    let joined = this.Join(offer.player, offer.offer, at, yaw, offer.point, offer.marker, true, false);
    if !joined {
      this.Show(offer);
    }
  }

  // A move of our V that is ours (a regroup's hop, a test's teleport, a
  // race's grid) to `to`: not a jump to offer (WatchJump). Called before the
  // teleport: our V is on its way from here, and a side character's
  // conversation met meanwhile is judged at `to` (TandemAway.Arriving).
  public static func ExpectMove(game: GameInstance, to: Vector4) -> Void {
    if TandemNative.IsStarted() {
      TandemAway.Arriving(to);
    }
    let travel = TandemTravel.Of(game);
    if IsDefined(travel) {
      travel.Expect();
    }
  }

  public func Expect() -> Void {
    this.m_ownMoveUntil = TandemClock.Real(this.m_game) + 3.0;
  }

  // Host: our V taken more than JumpMetres in a moment (faster than it can
  // run, drive or fall) with nothing to explain it: a quest's teleport or
  // fade outside a shared moment. Once it has stood a second of the world's
  // time there (a quest may move it twice), the others are offered to join
  // it (reason 3, "NAME was taken somewhere else"; shown only to the far
  // ones). A far move's loading screen comes before that second, our tick
  // stands still behind it (16 s, 2026-12-24) and the one beside us waited
  // all that time: the plugin offers it as that screen shows (TakenFar), and
  // here only when our V stands elsewhere than was said. Explained: a fast travel or a regroup of ours, a move we expect,
  // a vehicle or a ride, the host's moment (the guests beside it watch it,
  // Spectate.reds), an offer of ours still on their screens.
  private func WatchJump() -> Void {
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return;
    }
    let at = local.GetWorldPosition();
    let moved = this.m_lastAtWorld > 0.0 ? Vector4.Distance(at, this.m_lastAt) : 0.0;
    // steps: a jump's bar (100 m/s on top of JumpMetres): 3 m at most
    let elapsed = MaxF(this.m_world - this.m_lastAtWorld, 0.0);
    this.m_lastAt = at;
    this.m_lastAtWorld = this.m_world;
    if this.m_you == 0u || !TandemNative.IsHost() || this.JumpExplained(local) {
      if this.m_jumpedAt > 0.0 {
        TandemNative.TakenFarClear();
      }
      this.m_jumpedAt = 0.0;
      return;
    }
    // steps: as above
    if moved > TandemTravel.JumpMetres() + 100.0 * elapsed {
      this.m_jumpedAt = MaxF(this.m_world, 0.001);
      TandemNative.TakenFar(at, local.GetWorldOrientation());
      TandemNative.Log(s"travel: our V was taken \(RoundF(moved)) m with no travel of ours");
      return;
    }
    if this.m_jumpedAt > 0.0 && this.m_world - this.m_jumpedAt >= 1.0 {
      this.m_jumpedAt = 0.0;
      this.JumpStood(at);
    }
  }

  // Our V stands where it was taken: offered now, unless the plugin did
  // behind our loading screen, and here it is.
  private func JumpStood(at: Vector4) -> Void {
    let others = TandemNative.OtherPlayers();
    if !TandemNative.TakenFarStands(at) {
      this.m_offeredAt = this.m_now;
    } else if ArraySize(others) > 0 {
      this.Offer(0u, 3, "");
    }
  }

  private func JumpExplained(local: ref<PlayerPuppet>) -> Bool {
    if this.m_trip || this.m_now < this.m_ownMoveUntil || this.m_now - this.m_offeredAt < TandemTravel.OfferSeconds() {
      return true;
    }
    if VehicleComponent.IsMountedToVehicle(this.m_game, local) {
      return true;
    }
    let system = TandemSystem.Of(this.m_game);
    if IsDefined(system) && IsDefined(system.Transit()) && system.Transit().OurKind() != 0 {
      return true;
    }
    // Down, and a moment after: a respawn places our V (Revive.reds).
    if IsDefined(system) && IsDefined(system.Revive()) && system.Revive().IsDown() {
      this.m_ownMoveUntil = this.m_now + 3.0;
      return true;
    }
    let story = TandemStorySystem.Get(this.m_game);
    return IsDefined(story) && IsDefined(story.Spectate()) && story.Spectate().HostMoment();
  }

  // ---- our own fast travel ----

  // Vanilla is about to teleport our V to a fast travel point (the wrap).
  public func Departing(point: TweakDBID, marker: Uint64) -> Void {
    if this.m_trip {
      return; // our regroup's own travel: already followed
    }
    this.BeginTrip(point, marker, 0u);
  }

  private func BeginTrip(point: TweakDBID, marker: Uint64, joining: Uint32) -> Void {
    this.m_tripAlong = false; // (Join says so after, when it is)
    this.m_near = 0u; // (JoinNear, too)
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return;
    }
    this.m_trip = true;
    this.m_tripSince = this.m_world;
    this.m_tripFrom = local.GetWorldPosition();
    this.m_tripPoint = point;
    this.m_tripMarker = marker;
    this.m_landedAt = 0.0;
    this.m_loadingEnded = false;
    this.m_joining = joining;
    this.Hide();
    let whom = joining != 0u ? " (joining " + this.NameOf(joining) + ")" : "";
    TandemNative.Log(s"travel: fast travel to \(this.PointName(point)) under way\(whom)");
  }

  // The jump, then the end of the fast travel's loading screen and a moment
  // of the world running behind it: we are there. Nothing moves V before
  // that: a teleport (the hop) while the fast travel was still fading in
  // left the screen black for good in game (2026-11-19).
  private func FollowTrip() -> Void {
    if !this.m_trip {
      return;
    }
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return;
    }
    if this.m_landedAt == 0.0 {
      if Vector4.Distance(local.GetWorldPosition(), this.m_tripFrom) > 30.0 {
        this.m_landedAt = this.m_world;
      } else if this.m_world - this.m_tripSince > 60.0 {
        TandemNative.Log("travel: no arrival seen in 60 s, given up");
        this.m_trip = false;
        this.m_joining = 0u;
        this.m_tripAlong = false;
        this.m_arriving = false;
      }
      return;
    }
    this.ArrivalCurtain();
    // A join's last metres wait for a screen opened meanwhile.
    if this.m_joining != 0u && !TandemScreens.FreeToMove(this.m_game, false, "a join's last metres") {
      return;
    }
    if this.m_loadingEnded {
      let since = this.m_world - this.m_loadingEndedAt;
      if since < 1.5 || this.m_world - this.m_landedAt < 1.5 {
        return;
      }
      TandemNative.Log("travel: screen restored (the loading screen ended)");
    } else if this.m_world - this.m_landedAt < 30.0 {
      return; // the loading screen's end may not have reached us yet
    } else {
      TandemNative.Log("travel: still black? no end of the fast travel's loading screen in 30 s since the jump");
    }
    this.m_trip = false;
    let at = local.GetWorldPosition();
    if TDBID.IsValid(this.m_tripPoint) {
      this.m_lastPoint = this.m_tripPoint;
      this.m_lastMarker = this.m_tripMarker;
      this.m_lastArrival = at;
    }
    if this.m_joining != 0u {
      let player = this.m_joining;
      this.m_joining = 0u;
      let hidden = this.m_arriving ? this.Arrived(player) : this.Hop(player);
      this.SayAlong(player, hidden);
      return;
    }
    if this.m_near != 0u {
      // Outside, on our way to them: no offer to come here.
      this.Notice("Travel-Nearby", 6.0, this.NameOf(this.m_near));
      TandemNative.Log(s"travel: arrived near \(this.NameOf(this.m_near)), who stands past guards");
      this.m_near = 0u;
      return;
    }
    if this.m_you == 0u && !this.m_recording {
      return; // not in a session: nobody to offer it to
    }
    let offer = TandemNative.SendRegroup(0u, 0, this.m_tripPoint, TandemNative.NodeRefOf(this.m_tripMarker), at, local.GetWorldOrientation(), "");
    this.m_offeredAt = this.m_now;
    let how = this.m_you == 0u ? "recorded the offer to join" : "offered the others to join";
    TandemNative.Log(s"travel: arrived at \(this.PointName(this.m_tripPoint)), \(how) (offer \(offer))");
  }

  // ---- offers ----

  private func Offered(e: TandemRegroup) -> Void {
    if e.player == this.m_you {
      return;
    }
    this.m_partner = e.player;
    let at = Vector4(e.x, e.y, e.z, 1.0);
    if e.reason == 0 && TDBID.IsValid(e.point) {
      this.NoteArrival(e.player, e.point, e.marker, at);
    }
    let name = this.NameOf(e.player);
    TandemNative.Log(s"travel: offer \(e.offer) from \(name) (reason \(e.reason)) to join them at (\(at.X), \(at.Y), \(at.Z))");
    if e.reason == 1 {
      TandemHolocall.TheirPick(this.m_game, e.player, "an offer to join them");
    }
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return;
    }
    let offer = new TandemTravelOffer();
    offer.player = e.player;
    offer.offer = e.offer;
    offer.reason = e.reason;
    offer.point = e.point;
    offer.marker = e.marker;
    offer.position = at;
    offer.yaw = e.yaw;
    offer.label = e.label;
    offer.shownAt = this.m_now;
    if this.m_trip {
      this.OfferedOnTheWay(offer);
      return;
    }
    if Vector4.Distance(local.GetWorldPosition(), at) < TandemTravel.TogetherMetres() {
      TandemNative.Log(s"travel: offer \(e.offer) of \(name) not shown: together already");
      return;
    }
    if this.TakenOn(offer) || this.TakenAlong(e, offer) {
      return;
    }
    if TandemScreens.Up(this.m_game) {
      this.m_offerHeld = offer;
      TandemNative.Log(s"travel: offer \(e.offer) of \(name) waits for our screen to close");
      return;
    }
    this.Show(offer);
  }

  // Once a second: the host's story has locked a door by us (ShutIn) and the
  // host goes on without us: its Join offered at once, on the key (a guest shut
  // in at All Foods, then at Lizzie's, and no word of a way out, 2027-01-01).
  // Once a lock, within a minute of it.
  private func WatchDoors() -> Void {
    if this.m_now - this.m_doorsAt < 1.0 && this.m_now >= this.m_doorsAt {
      return;
    }
    this.m_doorsAt = this.m_now;
    let devices = TandemDevices.Get(this.m_game);
    let shut = IsDefined(devices) && devices.ShutIn(40.0);
    if NotEquals(shut, this.m_shut) {
      this.m_shut = shut;
      this.m_shutUntil = shut ? this.m_now + 60.0 : 0.0;
    }
    if this.m_shutUntil <= this.m_now || this.m_trip || IsDefined(this.m_offer) || TandemScreens.Up(this.m_game) {
      return;
    }
    this.OfferWayOut();
  }

  private func OfferWayOut() -> Void {
    let story = TandemStorySystem.Get(this.m_game);
    let host = IsDefined(story) ? story.HostPlayer() : 0u;
    let local = GetPlayer(this.m_game);
    let at = TandemNative.RemotePosition(host);
    if host == 0u || host == this.m_you || !IsDefined(local) || at.W == 0.0 || Vector4.Distance(local.GetWorldPosition(), at) < 15.0 {
      return;
    }
    this.m_shutUntil = 0.0;
    let offer = new TandemTravelOffer();
    offer.player = host;
    offer.reason = 4;
    offer.position = at;
    offer.yaw = TandemNative.RemoteYaw(host);
    offer.shownAt = this.m_now;
    TandemNative.Log("travel: the host's story locked a door by us, the host beyond: its Join offered");
    this.Show(offer);
  }

  // How long an offer under a screen of ours is worth showing.
  public static func OfferKeptSeconds() -> Float {
    return 120.0;
  }

  // The screen over our world is closed: the offer it hid, unless its maker is
  // gone or beside us, we are on our way, or it is two minutes old. It ran out
  // unseen under a shop's screen, and nothing said that they had left.
  private func ShowOnceFree() -> Void {
    let offer = this.m_offerHeld;
    if !IsDefined(offer) || TandemScreens.Up(this.m_game) {
      return;
    }
    this.m_offerHeld = null;
    let local = GetPlayer(this.m_game);
    let at = TandemNative.RemotePosition(offer.player);
    let near = !IsDefined(local) || at.W == 0.0 || Vector4.Distance(local.GetWorldPosition(), at) < TandemTravel.TogetherMetres();
    if near || this.m_trip || this.m_now - offer.shownAt > TandemTravel.OfferKeptSeconds() {
      TandemNative.Log(s"travel: offer \(offer.offer) not shown after our screen: past, or together already");
      return;
    }
    offer.shownAt = this.m_now;
    this.Show(offer);
  }

  // Taken on while we still wait for the host's loading screen (HeldAlong):
  // that place instead, and nothing asked.
  private func TakenOn(offer: ref<TandemTravelOffer>) -> Bool {
    if !IsDefined(this.m_alongHeld) || offer.reason != 3 || offer.player != this.m_alongHeld.player {
      return false;
    }
    this.m_alongHeld = offer;
    TandemNative.Log(s"travel: the host was taken on (offer \(offer.offer)) while we wait for its loading screen: there, then");
    return true;
  }

  // An offer while we travel: not shown. The story moved the host on while
  // we go along with it: there, then (Arrived's last metres, behind another
  // loading screen); offered once we have arrived when a gate our story keeps
  // closed may lie between.
  private func OfferedOnTheWay(offer: ref<TandemTravelOffer>) -> Void {
    let name = this.NameOf(offer.player);
    let at = offer.position;
    if this.m_tripAlong && offer.reason == 3 && offer.player == this.m_joining {
      let story = TandemStorySystem.Get(this.m_game);
      let world = IsDefined(story) ? story.World() : null;
      if IsDefined(world) && world.GateMayLie() {
        this.m_alongLater = offer;
        TandemNative.Log(s"travel: \(name) was taken on to (\(at.X), \(at.Y), \(at.Z)), a gate our story keeps closed perhaps between: offered once we are there");
        return;
      }
      this.m_joinAt = at;
      this.m_joinYaw = offer.yaw;
      TandemNative.Log(s"travel: \(name) was taken on to (\(at.X), \(at.Y), \(at.Z)) while we go along: there, then");
      return;
    }
    TandemNative.Log(s"travel: offer \(offer.offer) of \(name) not shown: on our way somewhere");
  }

  // Asked to join us, they let it lapse: said, or we wait for nobody. (An
  // offer to everyone is news on their screens, no question of ours.)
  private func TellNoAnswer() -> Void {
    if this.m_asked == 0u || this.m_now - this.m_askedAt < TandemTravel.OfferSeconds() + 2.0 {
      return;
    }
    let player = this.m_asked;
    this.m_asked = 0u;
    if StrLen(TandemNative.PlayerName(player)) > 0 {
      TandemNative.Log(s"travel: \(this.NameOf(player)) did not answer our offer");
      this.Notice("Phone-NoAnswer", 4.0, this.NameOf(player));
    }
  }

  private func Answered(e: TandemRegroup) -> Void {
    this.m_partner = e.player;
    if e.player == this.m_asked {
      this.m_asked = 0u;
    }
    let name = this.NameOf(e.player);
    // Their answer may be their pick on our call ("Join NAME"): the call is
    // over here too (as their regroup offer and trade picks, #163); left, it
    // stayed up until its 30 s timer. Nothing when no call with them is up.
    TandemHolocall.TheirPick(this.m_game, e.player, "an answer to our offer");
    if e.accepted {
      TandemNative.Log(s"travel: \(name) is on the way (offer \(e.offer))");
      this.Notice("Travel-OnTheWay", 4.0, name);
    } else {
      TandemNative.Log(s"travel: \(name) stays where they are (offer \(e.offer))");
      this.Notice("Travel-Stays", 4.0, name);
    }
  }

  private func NoteArrival(player: Uint32, point: TweakDBID, marker: Uint64, at: Vector4) -> Void {
    for arrival in this.m_arrivals {
      if arrival.player == player {
        arrival.point = point;
        arrival.marker = marker;
        arrival.position = at;
        return;
      }
    }
    let arrival = new TandemTravelArrival();
    arrival.player = player;
    arrival.point = point;
    arrival.marker = marker;
    arrival.position = at;
    ArrayPush(this.m_arrivals, arrival);
  }

  // The game's own on-screen message, and an input hint on the phone key.
  private func Show(offer: ref<TandemTravelOffer>) -> Void {
    this.Hide();
    this.m_offerHeld = null;
    this.m_offer = offer;
    let name = this.NameOf(offer.player);
    let key: String;
    let b = "";
    switch offer.reason {
      case 0:
        key = TDBID.IsValid(offer.point) ? "Travel-FastTravelledTo" : "Travel-FastTravelled";
        b = TDBID.IsValid(offer.point) ? this.PointName(offer.point) : "";
        break;
      case 2:
        key = StrLen(offer.label) > 0 ? "Travel-Labelled" : "Travel-Scene";
        b = offer.label;
        break;
      case 3:
        key = "Travel-Taken";
        break;
      case 4:
        key = "Travel-ShutIn";
        break;
      default:
        key = "Travel-Asks";
        break;
    }
    // A label came over the wire: a key of ours (each game its own
    // language), else a title shown as it came.
    TandemText.NoticeAs(this.m_game, SimpleMessageType.Neutral, TandemTravel.OfferSeconds(), key, name, TandemText.OfWire(b));
    this.Hint(true, TandemText.F("Travel-Join", name));
    let local = GetPlayer(this.m_game);
    if IsDefined(local) && !this.m_listening {
      local.RegisterInputListener(this, n"PhoneInteract");
      this.m_listening = true;
      this.m_held = false;
    }
    TandemNative.Log(s"travel: showing offer \(offer.offer) of \(name): \(TandemText.FE(true, key, name, b))");
  }

  private func Hide() -> Void {
    if IsDefined(this.m_offer) {
      this.Hint(false, "");
    }
    this.m_offer = null;
    if this.m_listening {
      let local = GetPlayer(this.m_game);
      if IsDefined(local) {
        local.UnregisterInputListener(this, n"PhoneInteract");
      }
      this.m_listening = false;
    }
  }

  // The phone key, while an offer is shown: a press (released before the
  // phone's own hold) joins. A holocall ringing keeps the key for itself.
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    TandemNative.HookRan(n"Travel.TandemTravel.OnAction");
    if !IsDefined(this.m_offer) || !Equals(ListenerAction.GetName(action), n"PhoneInteract") {
      return false;
    }
    let kind = ListenerAction.GetType(action);
    if Equals(kind, gameinputActionType.BUTTON_HOLD_COMPLETE) {
      this.m_held = true; // the phone opens: not for us
    } else if Equals(kind, gameinputActionType.BUTTON_RELEASED) {
      if this.m_held {
        this.m_held = false;
      } else if !this.CallRinging() {
        this.Accept();
      }
    }
    return false;
  }

  public func Accept() -> Bool {
    if !IsDefined(this.m_offer) {
      TandemNative.Log("travel: no offer to accept");
      return false;
    }
    let offer = this.m_offer;
    if TandemTravel.Gone(offer.player) {
      TandemNative.Log(s"travel: offer \(offer.offer) not taken: \(this.NameOf(offer.player)) left the session");
      this.Hide();
      return false;
    }
    // Held by a fight, a vehicle, the police: said why, and the offer stays
    // for the rest of its time (out of the car, the key joins). Answered no
    // here, their screen said that we stay where we are.
    // Asked to come (reason 1), we choose to: a choice's limits. A fast travel
    // to a point, the story's: as they come.
    let chosen = offer.reason == 1 || offer.reason == 4;
    if this.JoinHeld(offer.player, chosen) {
      return false;
    }
    this.Hide();
    TandemNative.Log(s"travel: joining \(this.NameOf(offer.player)) (offer \(offer.offer))");
    // Where they are now, if they moved on since.
    let at = TandemNative.RemotePosition(offer.player);
    let yaw = TandemNative.RemoteYaw(offer.player);
    if at.W == 0.0 || Vector4.Distance(at, offer.position) > 100.0 {
      at = offer.position;
      yaw = offer.yaw;
    }
    at.W = 1.0;
    if !this.Join(offer.player, offer.offer, at, yaw, offer.point, offer.marker, false, chosen) {
      TandemNative.SendRegroupAnswer(offer.player, offer.offer, false);
      return false;
    }
    return true;
  }

  public func Decline() -> Void {
    if !IsDefined(this.m_offer) {
      return;
    }
    TandemNative.SendRegroupAnswer(this.m_offer.player, this.m_offer.offer, false);
    TandemNative.Log(s"travel: declined offer \(this.m_offer.offer) of \(this.NameOf(this.m_offer.player))");
    this.Hide();
  }

  // ---- getting there ----

  // The game's own locks hold a join too (combat, a vehicle, the police, a
  // call; a quest's of our game's), but our own story's while it waits in the
  // session: no quest of ours runs to lift them (story::JoinHeldBy). True:
  // held, and the player told by what.
  private func JoinHeld(player: Uint32, chosen: Bool) -> Bool {
    let travel = this.FastTravel();
    if !IsDefined(travel) {
      return false;
    }
    let lock = travel.TandemJoinLock();
    if !IsNameValid(lock) {
      return chosen && this.ChoiceHeld(player);
    }
    let name = this.NameOf(player);
    this.Notice(TandemTravel.HeldKey(lock), 5.0, name);
    TandemNative.Log(s"travel: cannot join \(name): fast travel is locked here (\(travel.TandemLocks()))");
    return true;
  }

  // What holds a join of our own choice, said (true); 0 and 4 go.
  private func ChoiceHeld(player: Uint32) -> Bool {
    let how = this.HowToJoin(player);
    let keys = ["", "Travel-TheyFight", "Travel-TheyHunted", "Travel-Again", "", "Travel-OnFoot"];
    if StrLen(keys[how]) == 0 {
      return false;
    }
    let name = this.NameOf(player);
    this.Notice(keys[how], 5.0, how == 3 ? s"\(TandemNative.JoinAgainIn(this.SinceChosen()))" : name);
    TandemNative.Log(s"travel: not joining \(name): held (\(how): 1 they fight, 2 hunted, 3 again too soon, 5 past guards and no point of ours near)");
    return true;
  }

  private func SinceChosen() -> Float {
    return this.m_chosenAt <= 0.0 ? -1.0 : MaxF(this.m_now - this.m_chosenAt, 0.0);
  }

  // travel::HowToJoin of `player` as their game says them.
  private func HowToJoin(player: Uint32) -> Int32 {
    let flags = TandemPresence.Flags(player);
    let story = TandemStorySystem.Get(this.m_game);
    let lockedIn = IsDefined(story) && (story.StoryFlagsOf(player) & 128) != 0;
    // A door the host's story shut behind it with our V left inside: to them,
    // guarded or not ("go to them yourself" had no way out, 2027-01-01).
    let devices = TandemDevices.Get(this.m_game);
    let shut = IsDefined(devices) && devices.ShutIn(60.0);
    lockedIn = lockedIn || shut;
    let at = TandemNative.RemotePosition(player);
    let point = this.PointNear(at);
    let local = GetPlayer(this.m_game);
    let away = IsDefined(local) ? Vector4.Distance(local.GetWorldPosition(), at) : 0.0;
    return TandemNative.HowToJoin((flags & 4) != 0, TandemStreet.HeatStage(player) > 0, (flags & 32) != 0, lockedIn, shut ? -1.0 : this.SinceChosen(), IsDefined(point) ? point.away : -1.0, away);
  }

  // Our own fast travel point nearest to `at` (null: none).
  private func PointNear(at: Vector4) -> ref<TandemTravelPoint> {
    let travel = this.FastTravel();
    let best: ref<TandemTravelPoint>;
    if !IsDefined(travel) {
      return best;
    }
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    let points = travel.GetFastTravelPoints();
    for known in points {
      let mappin = IsDefined(known) ? mappins.GetMappin(known.mappinID) : null;
      if IsDefined(mappin) {
        let away = Vector4.Distance(mappin.GetWorldPosition(), at);
        if !IsDefined(best) || away < best.away {
          best = new TandemTravelPoint();
          best.point = known;
          best.away = away;
        }
      }
    }
    return best;
  }

  // Past guards: to our point near them, outside, by our own fast travel.
  private func JoinNear(local: ref<PlayerPuppet>, player: Uint32, near: ref<TandemTravelPoint>) -> Void {
    let point = near.point.GetPointRecord();
    this.BeginTrip(point, TandemNative.NodeRefHash(near.point.GetMarkerRef()), 0u);
    this.m_near = player;
    this.RequestFastTravel(local, near.point);
    TandemNative.Log(s"travel: \(this.NameOf(player)) stands past guards: to \(this.PointName(point)), \(RoundF(near.away)) m from them");
  }

  // What the player reads for a lock (its {1}: whom they were to join).
  public static func HeldKey(lock: CName) -> String {
    switch lock {
      case n"InCombat":
        return "Travel-InFight";
      case n"InVehicle":
        return "Travel-InVehicle";
      case n"PreventionSystem":
        return "Travel-Hunted";
      default:
        return "Travel-Blocked";
    }
  }

  // `along`: taken along (TakenAlong), every move hidden.
  private func Join(player: Uint32, offer: Uint32, at: Vector4, yaw: Float, point: TweakDBID, marker: Uint64, along: Bool, chosen: Bool) -> Bool {
    let local = GetPlayer(this.m_game);
    let travel = this.FastTravel();
    if !IsDefined(local) || !IsDefined(travel) || this.m_trip {
      return false;
    }
    let name = this.NameOf(player);
    if this.JoinHeld(player, chosen) {
      return false;
    }
    if !travel.IsFastTravelEnabled() {
      TandemNative.Log(s"travel: our own fast travel locks are on (\(travel.TandemLocks()): our story's, held in the session): not for a join");
    }
    // Seated (a bar's stool, a bench, a bed): a teleport from the seat
    // lands our V still in its workspot, unable to walk (pair-vendors-apart
    // 2026-12-22: off the barman's stool, the walk after it never moved).
    // Once our V is up (JoinWhenFree), never from the seat.
    if TandemTravel.Seated(this.m_game, local) {
      this.Notice("Travel-GetUp", 5.0, name);
      TandemNative.Log(s"travel: the join of \(name) waits for our V to get up (in a workspot)");
      this.WaitToJoin(player, offer, at, yaw, point, marker, along, chosen);
      return true;
    }
    // A screen over our world (a shop, the hub menu, the map we joined
    // from): once it is gone (JoinWhenFree), never under it.
    if !TandemScreens.FreeToMove(this.m_game, false, s"the join of \(name)") {
      this.WaitToJoin(player, offer, at, yaw, point, marker, along, chosen);
      return true;
    }
    this.m_joinAt = at;
    this.m_joinYaw = yaw;
    // (A join that waited for a screen answered as it began to wait.)
    if !this.m_joinAnswered {
      TandemNative.SendRegroupAnswer(player, offer, true);
    }
    this.m_joinAnswered = false;
    let near = chosen && this.HowToJoin(player) == 4 ? this.PointNear(TandemNative.RemotePosition(player)) : null;
    if chosen {
      this.m_chosenAt = MaxF(this.m_now, 0.001);
    }
    if IsDefined(near) {
      this.JoinNear(local, player, near);
      return true;
    }
    let distance = Vector4.Distance(local.GetWorldPosition(), at);
    let ours = this.OwnPoint(point);
    if IsDefined(ours) && distance > TandemTravel.HopMetres() {
      this.BeginTrip(point, marker, player);
      this.m_tripAlong = along;
      this.RequestFastTravel(local, ours);
      TandemNative.Log(s"travel: joining \(name) by our fast travel to \(this.PointName(point))");
      return true;
    }
    if marker != 0ul && distance > TandemTravel.HopMetres() {
      this.BeginTrip(point, marker, player);
      this.m_tripAlong = along;
      this.TravelToMarker(local, point, marker);
      TandemNative.Log(s"travel: joining \(name) by \(this.PointName(point))'s marker (not on our map)");
      return true;
    }
    // Not at a point of ours (on foot, a quest's spot), or a long hop: to
    // them behind the fast travel's loading screen, in one move (before: a
    // fast travel to our nearest point, then a visible hop of up to 150 m).
    if distance > TandemTravel.PlainHopMetres() || (along && distance > 4.0) {
      this.HiddenJoin(local, player, at, yaw);
      this.m_tripAlong = along;
      return true;
    }
    this.Hop(player);
    return true;
  }

  // Accepted (its answer sent now), gone once the screen is.
  private func WaitToJoin(player: Uint32, offer: Uint32, at: Vector4, yaw: Float, point: TweakDBID, marker: Uint64, along: Bool, chosen: Bool) -> Void {
    let waiting = new TandemTravelOffer();
    waiting.chosen = chosen;
    waiting.offer = offer;
    waiting.player = player;
    waiting.position = at;
    waiting.yaw = yaw;
    waiting.point = point;
    waiting.marker = marker;
    waiting.shownAt = this.m_now;
    this.m_waitingJoin = waiting;
    this.m_waitingAlong = along;
    TandemNative.SendRegroupAnswer(player, offer, true);
  }

  // A yes is not one for ever: its player left the session (V went where they
  // had stood), or two minutes went by (V was taken across the city off a stool
  // long after). Taken along by the story, the wait has no end.
  private func WaitedOut(waiting: ref<TandemTravelOffer>) -> Bool {
    if TandemTravel.Gone(waiting.player) {
      TandemNative.Log(s"travel: the waiting join of \(this.NameOf(waiting.player)) dropped: they left the session");
      return true;
    }
    if this.m_waitingAlong || this.m_now - waiting.shownAt <= TandemTravel.OfferKeptSeconds() {
      return false;
    }
    TandemNative.Log(s"travel: the waiting join of \(this.NameOf(waiting.player)) dropped after \(RoundF(TandemTravel.OfferKeptSeconds())) s");
    this.Notice("Travel-WaitedOut", 6.0, this.NameOf(waiting.player));
    return true;
  }

  // Not in the session any more (a name is known as long as they are).
  private static func Gone(player: Uint32) -> Bool {
    return StrLen(TandemNative.PlayerName(player)) == 0;
  }

  private func JoinWhenFree() -> Void {
    if !IsDefined(this.m_waitingJoin) || this.m_trip {
      return;
    }
    let waiting = this.m_waitingJoin;
    if this.m_you == 0u {
      this.m_waitingJoin = null;
      TandemNative.Log(s"travel: the join of \(this.NameOf(waiting.player)) waiting for a screen dropped, out of the session");
      return;
    }
    if this.WaitedOut(waiting) {
      this.m_waitingJoin = null;
      return;
    }
    if TandemTravel.Seated(this.m_game, GetPlayer(this.m_game)) {
      return;
    }
    if !TandemScreens.FreeToMove(this.m_game, false, s"the join of \(this.NameOf(waiting.player))") {
      return;
    }
    this.m_waitingJoin = null;
    this.m_joinAnswered = true;
    // Where they are now, if they moved on since.
    let at = TandemNative.RemotePosition(waiting.player);
    let yaw = TandemNative.RemoteYaw(waiting.player);
    if at.W == 0.0 || Vector4.Distance(at, waiting.position) > 100.0 {
      at = waiting.position;
      yaw = waiting.yaw;
    }
    at.W = 1.0;
    let goes = this.Join(waiting.player, 0u, at, yaw, waiting.point, waiting.marker, this.m_waitingAlong, waiting.chosen);
    this.m_joinAnswered = false;
    if !goes {
      // Held after all (a fight of theirs or ours began meanwhile: said here):
      // they were told that we come, and are told that we stay.
      TandemNative.SendRegroupAnswer(waiting.player, waiting.offer, false);
      TandemNative.Log(s"travel: the join of \(this.NameOf(waiting.player)) that waited is held: they are told we stay");
    } else if IsDefined(this.m_waitingJoin) {
      this.m_waitingJoin.offer = waiting.offer; // (another screen: it waits on)
    }
  }

  // Beside `player` at `at` behind the fast travel's loading screen (the
  // arrival's way, TeleportHidden); the last metres after it as an
  // arrival's (Arrived).
  private func HiddenJoin(local: ref<PlayerPuppet>, player: Uint32, at: Vector4, yaw: Float) -> Void {
    let distance = Vector4.Distance(local.GetWorldPosition(), at);
    this.m_joinAt = at;
    this.m_joinYaw = yaw;
    this.m_arriving = true;
    this.m_regrouping = true;
    this.BeginTrip(TDBID.None(), 0ul, player);
    let spot = TandemLanding.Beside(this.m_game, local.GetWorldPosition(), this.Behind(at, yaw), at, player, "a hidden travel");
    this.TeleportHidden(local, spot, yaw, player);
    TandemNative.Log(s"travel: joining \(this.NameOf(player)) behind the fast travel's loading screen (\(RoundF(distance)) m)");
  }

  // Vanilla's own fast travel to a point we know.
  private func RequestFastTravel(local: ref<GameObject>, point: ref<FastTravelPointData>) -> Void {
    let request = new PerformFastTravelRequest();
    request.pointData = point;
    request.player = local;
    this.FastTravel().QueueRequest(request);
    this.FastTravelLoadingScreen();
  }

  // What FastTravelSystem.PerformFastTravel does, to a point that is not on
  // our map (not added to it: it stays undiscovered for us), with no
  // autosave after it.
  private func TravelToMarker(local: ref<PlayerPuppet>, point: TweakDBID, marker: Uint64) -> Void {
    PlayerGameplayRestrictions.RemoveAllGameplayRestrictions(local);
    let blackboard = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().FastTRavelSystem);
    if IsDefined(blackboard) {
      blackboard.SetVariant(GetAllBlackboardDefs().FastTRavelSystem.DestinationPoint, ToVariant(point));
    }
    local.GetFPPCameraComponent().ResetPitch();
    TandemSync.WorldRebuilt(2);
    GameInstance.GetTeleportationFacility(this.m_game).TeleportToNode(local, TandemNative.NodeRefOf(marker));
    this.FastTravelLoadingScreen();
    GameInstance.GetUISystem(this.m_game).NotifyFastTravelStart();
  }

  // What the world map does with its fast travel request
  // (WorldMapMenuGameController.FastTravel): the next loading screen is the
  // fast travel one, which fades the game back in when it ends. Without it
  // the game ran on behind a black screen (2026-11-19, a travel from the
  // `travel` command: the screen stayed black after the loading screen).
  private func FastTravelLoadingScreen() -> Void {
    let next = new inkSetNextLoadingScreenEvent();
    next.SetNextLoadingScreenType(inkLoadingScreenType.FastTravel);
    GameInstance.GetUISystem(this.m_game).QueueEvent(next);
  }

  // The last metres: two behind them, facing the way they face. True: far,
  // behind a loading screen of its own.
  private func Hop(player: Uint32) -> Bool {
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return false;
    }
    let at = TandemNative.RemotePosition(player);
    let yaw = TandemNative.RemoteYaw(player);
    if at.W == 0.0 || Vector4.Distance(at, this.m_joinAt) > 100.0 {
      at = this.m_joinAt;
      yaw = this.m_joinYaw;
    }
    let spot = TandemLanding.Beside(this.m_game, local.GetWorldPosition(), this.Behind(at, yaw), at, player, "a regroup hop");
    let gap = Vector4.Distance(local.GetWorldPosition(), spot);
    // Far (they walked on during our loading screen): behind the fast
    // travel's loading screen again, never a visible jump.
    let hidden = gap > TandemTravel.PlainHopMetres();
    if hidden {
      this.TeleportHidden(local, spot, yaw, player);
    } else if gap > 4.0 {
      // Its spot for a conversation met before the hop's sample.
      if TandemNative.IsStarted() {
        TandemAway.Arriving(spot);
      }
      this.Expect();
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(local, spot, TandemYawAngles(Rad2Deg(yaw)));
      TandemLanding.Guard(this.m_game, spot, "a regroup hop", TandemLanding.Stands(player), player);
    }
    let how = hidden ? ", behind the fast travel's loading screen" : "";
    TandemNative.Log(s"travel: arrived next to \(this.NameOf(player)) (\(gap) m hop\(how))");
    return hidden && gap > TandemTravel.LoadedMetres();
  }

  // Two metres behind a player at `at` facing `yaw`. The game's forward is
  // +Y turned by yaw: (-sin, cos).
  private func Behind(at: Vector4, yaw: Float) -> Vector4 {
    return Vector4(at.X + SinF(yaw) * 2.0, at.Y - CosF(yaw) * 2.0, at.Z, 1.0);
  }

  // A teleport hidden as a fast travel is (FastTravelSystem.PerformFastTravel,
  // TravelToMarker): the gameplay restrictions off, the camera level, the
  // fast travel's loading screen over the move while the world streams in
  // around it. For a spot with no fast travel point (the arrival). Beside
  // `partner` (0: a place of our own, on the ground), the landing held
  // with it (Landing.reds).
  private func TeleportHidden(local: ref<PlayerPuppet>, spot: Vector4, yaw: Float, partner: Uint32) -> Void {
    if Vector4.Distance(local.GetWorldPosition(), spot) <= TandemTravel.LoadedMetres() {
      this.MoveInTheDark(local, spot, yaw, partner);
      return;
    }
    PlayerGameplayRestrictions.RemoveAllGameplayRestrictions(local);
    local.GetFPPCameraComponent().ResetPitch();
    TandemSync.WorldRebuilt(2);
    // Its spot for a conversation met behind the screen (a join's arrival).
    if TandemNative.IsStarted() {
      TandemAway.Arriving(spot);
    }
    this.Expect();
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(local, spot, TandemYawAngles(Rad2Deg(yaw)));
    // The loading screen does not wait for the ground (Landing.reds).
    TandemLanding.Guard(this.m_game, spot, "a hidden travel", partner == 0u || TandemLanding.Stands(partner), partner);
    this.FastTravelLoadingScreen();
    GameInstance.GetUISystem(this.m_game).NotifyFastTravelStart();
  }

  // The same within the loaded world: behind our own black, which lifts by
  // itself; the trip goes on as after a loading screen that ended now.
  private func MoveInTheDark(local: ref<PlayerPuppet>, spot: Vector4, yaw: Float, partner: Uint32) -> Void {
    let story = TandemStorySystem.Get(this.m_game);
    let curtain = IsDefined(story) ? story.Curtain() : null;
    if IsDefined(curtain) {
      curtain.Close(0.05);
      curtain.Open(0.5, 1.0);
    }
    if TandemNative.IsStarted() {
      TandemAway.Arriving(spot);
    }
    this.Expect();
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(local, spot, TandemYawAngles(Rad2Deg(yaw)));
    TandemLanding.Guard(this.m_game, spot, "a near travel", partner == 0u || TandemLanding.Stands(partner), partner);
    this.m_landedAt = MaxF(this.m_world, 0.001);
    this.m_loadingEnded = true;
    this.m_loadingEndedAt = this.m_world;
    TandemNative.Log("travel: near, the world there is loaded: behind our own black, no loading screen");
  }

  // ---- back from where our own story has nothing (StoryWorld.StrandTick) ----

  // Our fast-travel points, in the fast travel system's order, told to core
  // with their sides (TandemStory.StrandPoint); their mappins' places.
  public func PointsForStrand() -> array<ref<FastTravelPointData>> {
    let out: array<ref<FastTravelPointData>>;
    TandemStory.StrandPointsClear();
    let travel = this.FastTravel();
    if !IsDefined(travel) {
      return out;
    }
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    let points = travel.GetFastTravelPoints();
    for known in points {
      if IsDefined(known) {
        let mappin = mappins.GetMappin(known.mappinID);
        let record = TweakDBInterface.GetFastTravelPointRecord(known.GetPointRecord());
        if IsDefined(mappin) && IsDefined(record) {
          let at = mappin.GetWorldPosition();
          let district = record.District();
          TandemStory.StrandPoint(at.X, at.Y, at.Z, TandemTravel.InDistrict(district, gamedataDistrict.Watson), TandemTravel.InDistrict(district, gamedataDistrict.Dogtown));
          ArrayPush(out, known);
        }
      }
    }
    return out;
  }

  // A district record or one of its parents is `kind`.
  public static func InDistrict(district: wref<District_Record>, kind: gamedataDistrict) -> Bool {
    let record = district;
    let depth = 0;
    while IsDefined(record) && depth < 4 {
      if Equals(record.Type(), kind) {
        return true;
      }
      record = record.ParentDistrict();
      depth += 1;
    }
    return false;
  }

  // Back to `spot` (point -1) behind the fast travel's loading screen, as
  // the arrival goes; or to our fast-travel point `point` (PointsForStrand's
  // index), vanilla's own fast travel. A spot PlainHopMetres near is a
  // plain move: the world there is loaded, no loading screen comes, and the
  // fast travel's black stayed until the game was restarted (prefabs-guest,
  // 0 m, 2026-12-26 and 27: every still after it black).
  public func GoBack(spot: Vector4, point: Int32) -> Void {
    let local = GetPlayer(this.m_game);
    if !IsDefined(local) {
      return;
    }
    if point < 0 && Vector4.Distance(local.GetWorldPosition(), spot) <= TandemTravel.PlainHopMetres() {
      this.Expect();
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(local, spot, TandemYawAngles(local.GetWorldYaw()));
      TandemLanding.Guard(this.m_game, spot, "the way back", true, 0u);
      return;
    }
    if point < 0 {
      this.TeleportHidden(local, spot, Deg2Rad(local.GetWorldYaw()), 0u);
      return;
    }
    let points = this.PointsForStrand();
    if point < ArraySize(points) {
      this.RequestFastTravel(local, points[point]);
    }
  }

  // ---- the fast travel system ----

  private func FastTravel() -> ref<FastTravelSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"FastTravelSystem") as FastTravelSystem;
  }

  private func OwnPoint(point: TweakDBID) -> ref<FastTravelPointData> {
    let travel = this.FastTravel();
    if !TDBID.IsValid(point) || !IsDefined(travel) {
      return null;
    }
    for known in travel.GetFastTravelPoints() {
      if IsDefined(known) && known.GetPointRecord() == point {
        return known;
      }
    }
    return null;
  }

  // Ours, more than 500 m away (the test command "travel").
  public func TravelSomewhere() -> Bool {
    let local = GetPlayer(this.m_game);
    let travel = this.FastTravel();
    if !IsDefined(local) || !IsDefined(travel) {
      return false;
    }
    let mappins = GameInstance.GetMappinSystem(this.m_game);
    for known in travel.GetFastTravelPoints() {
      if IsDefined(known) && known.ShouldShowMappinOnWorldMap() {
        let mappin = mappins.GetMappin(known.mappinID);
        if IsDefined(mappin) && Vector4.Distance(mappin.GetWorldPosition(), local.GetWorldPosition()) > 500.0 {
          TandemNative.Log(s"travel: fast travelling to \(this.PointName(known.GetPointRecord()))");
          this.RequestFastTravel(local, known);
          return true;
        }
      }
    }
    TandemNative.Log("travel: no fast travel point of ours 500 m away");
    return false;
  }

  // ---- helpers ----

  private func PointName(point: TweakDBID) -> String {
    if !TDBID.IsValid(point) {
      return "no point";
    }
    let record = TweakDBInterface.GetFastTravelPointRecord(point);
    return IsDefined(record) ? GetLocalizedText(record.DisplayName()) : TandemNames.Of(point);
  }

  private func NameOf(player: Uint32) -> String {
    let name = TandemNative.PlayerName(player);
    return StrLen(name) > 0 ? name : s"player \(player)";
  }

  private func CallRinging() -> Bool {
    let blackboard = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().UI_ComDevice);
    if !IsDefined(blackboard) {
      return false;
    }
    let info = blackboard.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneCallInformation);
    if !IsDefined(info) {
      return false;
    }
    let call = FromVariant<PhoneCallInformation>(info);
    return Equals(call.callPhase, questPhoneCallPhase.IncomingCall);
  }

  // The HUD's warning line (Text.reds).
  private func Notice(key: String, seconds: Float, opt a: String) -> Void {
    TandemText.NoticeAs(this.m_game, SimpleMessageType.Neutral, seconds, key, a);
  }

  // The hint bar draws the player's own binding for PhoneInteract.
  private func Hint(show: Bool, label: String) -> Void {
    TandemText.Hint(this.m_game, n"TandemRegroup", n"PhoneInteract", show, label, inkInputHintHoldIndicationType.Press);
  }

  // tools/game.sh cmd: regroup [PLAYER] | regroup accept | regroup decline |
  // regroup offer | regroup lock | regroup unlock | travel
  public func Command(command: String) -> Void {
    if Equals(command, "travel") {
      this.TravelSomewhere();
    } else if Equals(command, "regroup accept") {
      this.Accept();
    } else if Equals(command, "regroup decline") {
      this.Decline();
    } else if Equals(command, "regroup offer") {
      this.Offer(0u, 1, "");
    } else if Equals(command, "regroup lock") || Equals(command, "regroup unlock") {
      // (test) a fast travel lock of a quest's on our game, as a save made
      // inside a mission holds (regroup-own-lock); `unlock` lifts it.
      let lock = Equals(command, "regroup lock");
      FastTravelSystem.ManageFastTravelLock(!lock, n"tandem_test_lock", this.m_game);
      TandemNative.Log(s"travel: (test) our quest's fast travel lock \(lock ? "on" : "off")");
    } else if StrBeginsWith(command, "regroup choose") {
      // (test) regroup choose [PLAYER]: as the phone's row and the map's marker.
      let player = this.PlayerNamed(StrAfterFirst(StrAfterFirst(command, " "), " "));
      let going = player != 0u && this.JoinPlayer(player, true);
      TandemNative.Log(s"travel: our own choice to join \(this.NameOf(player)): \(going ? "on the way" : "held")");
    } else if Equals(command, "regroup fresh") {
      // (test) the 3 minutes since our last chosen join forgotten.
      this.ForgetChosen();
    } else if StrBeginsWith(command, "regroup jump ") {
      // (test) regroup jump X Y Z: our V taken there as a quest's teleport
      // would (no travel of ours to explain it).
      let words = StrSplit(command, " ");
      let local = GetPlayer(this.m_game);
      if ArraySize(words) >= 5 && IsDefined(local) {
        let x = words[2];
        let y = words[3];
        let z = words[4];
        let to = Vector4(StringToFloat(x), StringToFloat(y), StringToFloat(z), 1.0);
        GameInstance.GetTeleportationFacility(this.m_game).Teleport(local, to, TandemYawAngles(0.0));
        TandemLanding.GuardNotOurs(this.m_game, to, "a test's regroup jump");
        TandemNative.Log(s"travel: (test) our V taken to (\(to.X), \(to.Y), \(to.Z))");
      }
    } else if StrBeginsWith(command, "regroup") {
      let player = this.PlayerNamed(StrLen(command) > 8 ? StrAfterFirst(command, " ") : "");
      if player == 0u {
        TandemNative.Log("travel: regroup with nobody: no such player here");
        return;
      }
      let going = this.JoinPlayer(player);
      TandemNative.Log(s"travel: regroup with \(this.NameOf(player)): \(going ? "on the way" : "not possible")");
    }
  }

  // A player by id or name; none given: the last one who made us an offer or
  // answered ours while still here, else the first with a puppet here. Ids
  // go round 2..8 as players come and go, so tests name players rather than
  // guess their id. 0: nobody.
  private func PlayerNamed(text: String) -> Uint32 {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let players: array<Uint32>;
    if IsDefined(system) {
      players = system.PuppetPlayers();
    }
    if StrLen(text) == 0 {
      // One that left is nobody now (regroup-hidden asked for the player
      // of the scenario before it: "player 3 is nowhere yet", 2026-11-29).
      if this.m_partner != 0u && ArrayContains(players, this.m_partner) {
        return this.m_partner;
      }
      return ArraySize(players) > 0 ? players[0] : 0u;
    }
    for player in players {
      if Equals(TandemNative.PlayerName(player), text) {
        return player;
      }
    }
    let id = StringToInt(text);
    return id > 0 ? Cast<Uint32>(id) : 0u;
  }
}

// ---- where vanilla fast travels: our own trip ----

@wrapMethod(FastTravelSystem)
private final func PerformFastTravel(player: ref<GameObject>, nodeData: ref<FastTravelPointData>) -> Void {
  let known = IsDefined(nodeData) && this.HasFastTravelPoint(nodeData);
  if known && IsDefined(player) && player.IsPlayer() {
    let travel = TandemTravel.Of(this.GetGameInstance());
    if !IsDefined(travel) {
      // Solo, the recorder's own follower (recorder_full), if it records.
      let system = TandemSystem.Of(this.GetGameInstance());
      travel = IsDefined(system) ? system.RecordTravel() : null;
    }
    if IsDefined(travel) {
      travel.Departing(nodeData.GetPointRecord(), TandemNative.NodeRefHash(nodeData.GetMarkerRef()));
    }
    // Our world is rebuilt around our V: the session's epoch moves on
    // (docs/architecture/consistency.md, Consistency). Solo: nothing to tell.
    if TandemNative.IsStarted() {
      TandemSync.WorldRebuilt(2);
    }
  }
  wrappedMethod(player, nodeData);
}

// ---- the regroup action: a player's marker on the world map ----

// Held like a fast travel point, it brings us to them.
@wrapMethod(WorldMapMenuGameController)
private final func TryFastTravel() -> Void {
  if this.HasSelectedMappin() {
    let mappin = this.selectedMappin.GetMappin();
    if IsDefined(mappin) && TandemMarkers.IsOurs(mappin.GetVariant()) {
      let player = TandemMarkers.PlayerOf(mappin);
      if player != 0u && TandemTravel.ChooseJoin(this.GetOwner().GetGame(), player) {
        this.m_menuEventDispatcher.SpawnEvent(n"OnBack");
      }
      return;
    }
  }
  wrappedMethod();
}

// Its input hint: "Join NAME", where fast travel is possible.
@wrapMethod(WorldMapMenuGameController)
private final func RefreshInputHints() -> Void {
  wrappedMethod();
  this.TandemRouteOnMap();
  let name = "";
  if this.HasSelectedMappin() {
    name = TandemMarkers.NameOf(this.selectedMappin.GetMappin());
  }
  // As the join itself has it: a guest's own story's locks do not hold it.
  let ours = NotEquals(name, "") && !IsNameValid(this.GetFastTravelSystem().TandemJoinLock());
  // Solo: no marker of ours, no hint to show or take back.
  if !ours && !TandemNative.IsStarted() {
    return;
  }
  let data: InputHintData;
  data.action = n"world_map_menu_fast_travel";
  data.source = n"TandemRegroup";
  data.localizedLabel = ours ? TandemText.F("Travel-Join", name) : "";

  data.queuePriority = 0;
  data.sortingPriority = 0;
  data.holdIndicationType = inkInputHintHoldIndicationType.Hold;
  let evt = new UpdateInputHintMultipleEvent();
  evt.targetHintContainer = n"WorldMapInputHints";
  evt.AddInputHint(data, ours);
  this.QueueEvent(evt);
}

// The first lock on our fast travel that holds a join of another player
// (n"None": none): story::JoinHeldBy, our story frozen or not (a guest's
// own quest locks wait with its story: story-audit.md, finding 7).
@addMethod(FastTravelSystem)
public final const func TandemJoinLock() -> CName {
  let frozen = TandemStory.Frozen();
  for lock in this.m_fastTravelLocks {
    let reason = lock.lockReason;
    if TandemStory.JoinHeldBy(NameToString(reason), frozen) {
      return reason;
    }
  }
  return n"None";
}

// Every lock on our fast travel by its reason (InCombat, InVehicle,
// PreventionSystem, a quest's), for the log: what held a join back (regroup
// and phone-regroup: "fast travel is locked here" after our own fast travel
// and a declined offer, 2026-11-22 and 11-27, its reason unread).
@addMethod(FastTravelSystem)
public final const func TandemLocks() -> String {
  let said = "";
  for lock in this.m_fastTravelLocks {
    if StrLen(said) > 0 {
      said += ", ";
    }
    said += NameToString(lock.lockReason);
  }
  return said;
}

// The key of the story's offers (join the host's scene, its eyes, a place to
// watch from): the phone key, pressed and released before the phone's own
// hold, as the regroup offer above and the ride's (Transit.reds). They were
// on Choice1, the game's interaction key: a guest that looted, opened a door
// or talked while one was up took it, sent across the map or its picture
// taken (2026-12-13, read offline). What ends a watch: TandemLeaveKey.
public abstract class TandemOfferKey {
  public static func Name() -> CName {
    return n"PhoneInteract";
  }

  // What a key event is to an open offer; `held`: the phone's own hold
  // began on this press. 0 nothing, 1 that hold begins (the phone opens:
  // the release that follows is not the offer's), 2 that release, 3 the
  // offer taken. Reads only (an input listener asks).
  public static func Step(game: GameInstance, action: ListenerAction, held: Bool) -> Int32 {
    if !Equals(ListenerAction.GetName(action), n"PhoneInteract") {
      return 0;
    }
    let kind = ListenerAction.GetType(action);
    if Equals(kind, gameinputActionType.BUTTON_HOLD_COMPLETE) {
      return 1;
    }
    if !Equals(kind, gameinputActionType.BUTTON_RELEASED) {
      return 0;
    }
    if held {
      return 2;
    }
    let travel = TandemTravel.Of(game);
    return IsDefined(travel) && travel.KeyTaken() ? 0 : 3;
  }
}

// What ends a view that is not our V's own (the host's moment, a partner's
// optics, a scene's camera): the offers' key above, whose tap reaches us there
// (the one that starts the watch), and the interaction key. A guest was held in
// the host's eyes, its F doing nothing (2026-12-31): a release of F counted only
// after a press seen, and the game's own list of the events of `Choice1` holds
// its release alone (r6/config/inputContexts.xml, acceptedEvents). So either
// counts. One begun before the view (it picked a dialogue option as a cutscene
// began) does not: a release in its first kLeaveAfter, with no press seen.
public abstract class TandemLeaveKey {
  public static func After() -> Float {
    return 0.6;
  }

  // What a key event is to a view up since `since` (real time): 0 nothing,
  // 1 a press seen, 2 leave, 3 the phone's hold begins, 4 its release.
  // `armed`: a press was seen; `held`: the phone's hold is on. Reads only.
  public static func Step(game: GameInstance, action: ListenerAction, armed: Bool, held: Bool, since: Float) -> Int32 {
    let late = armed || TandemClock.Real(game) - since >= TandemLeaveKey.After();
    if Equals(ListenerAction.GetName(action), n"Choice1") {
      if ListenerAction.IsButtonJustPressed(action) {
        return 1;
      }
      return late && Equals(ListenerAction.GetType(action), gameinputActionType.BUTTON_RELEASED) ? 2 : 0;
    }
    let phone = TandemOfferKey.Step(game, action, held);
    if phone == 3 {
      return late ? 2 : 0;
    }
    return phone == 0 ? 0 : phone + 2;
  }

  public static func Listen(player: ref<PlayerPuppet>, listener: ref<IScriptable>, on: Bool) -> Void {
    for key in [n"Choice1", TandemOfferKey.Name()] {
      if on {
        player.RegisterInputListener(listener, key);
      } else {
        player.UnregisterInputListener(listener, key);
      }
    }
  }
}
