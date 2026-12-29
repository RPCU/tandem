// A passenger navigates for the driver (docs/architecture/comms.md, decision
// 4): while our V drives and a partner aboard has a waypoint placed by hand,
// the hint bar offers "Follow NAME's waypoint" on the phone's key for 15 s,
// once per waypoint; taken, that marker is tracked as the world map tracks one
// (TandemStory.TrackPin), so the game draws its own route to it. Never without
// the press. A tracked waypoint its player moves stays tracked (Comms.reds,
// WaypointOf).

public class TandemFollow {
  private let m_game: GameInstance;
  // Whose waypoint is offered now (0: none), its marker, since when, whether
  // both are still there.
  private let m_from: Uint32;
  private let m_pin: Uint64;
  private let m_at: Float;
  private let m_stands: Bool;
  private let m_lastLook: Float;
  // The key heard (the listener only marks it; the tick acts).
  private let m_listening: Bool;
  private let m_held: Bool;
  private let m_taken: Bool;
  // The colour of the route to a partner's mark (Route.reds).
  private let m_route: ref<TandemRoute>;
  // The markers offered already.
  private let m_asked: array<Uint64>;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_route = new TandemRoute();
    this.m_route.Start(game);
  }

  public func Stop() -> Void {
    this.End();
    this.m_route.Stop();
    ArrayClear(this.m_asked);
  }

  public func Offering() -> Bool {
    return this.m_from != 0u;
  }

  // The key pressed while it is offered; the tick does the rest.
  public func Take() -> Void {
    this.m_taken = this.m_from != 0u;
  }

  // Every tick. `busy`: a call, a link request or a regroup offer has the key.
  public func Tick(now: Float, system: ref<TandemSystem>, waypoints: array<ref<TandemCommsWaypoint>>, busy: Bool) -> Void {
    if this.m_from != 0u {
      this.Act(TandemCommsRules.FollowStep(this.m_taken, this.m_stands, busy, now, this.m_at));
    }
    if now - this.m_lastLook >= 0.5 || now < this.m_lastLook {
      this.m_lastLook = now;
      this.Look(now, system, waypoints, busy);
    }
    this.m_route.Tick(now);
  }

  // Twice a second: whether what is offered still stands (the marker there,
  // its player aboard), else what to offer.
  private func Look(now: Float, system: ref<TandemSystem>, waypoints: array<ref<TandemCommsWaypoint>>, busy: Bool) -> Void {
    if this.m_from != 0u {
      if !TandemFollow.Holds(waypoints, this.m_pin) {
        this.Moved(waypoints);
      }
      this.m_stands = TandemFollow.Holds(waypoints, this.m_pin) && this.Rides(system, this.m_from);
      return;
    }
    let next = busy ? null : this.Next(system, waypoints);
    if IsDefined(next) {
      this.Offer(next, now);
    }
  }

  // The waypoint offered was moved: the same offer, its 15 s running on, for
  // where it is now. (Each place it was put at was an offer of its own: a
  // player who moves it about had the hint go and come twice a second.)
  private func Moved(waypoints: array<ref<TandemCommsWaypoint>>) -> Void {
    for waypoint in waypoints {
      if waypoint.player == this.m_from && waypoint.kind != 3 && waypoint.mappin.value != 0ul {
        this.m_pin = waypoint.mappin.value;
        this.Asked(this.m_pin);
        return;
      }
    }
  }

  private func Asked(pin: Uint64) -> Void {
    if ArraySize(this.m_asked) >= 64 {
      ArrayErase(this.m_asked, 0);
    }
    ArrayPush(this.m_asked, pin);
  }

  // Core's word on the offer (comms::FollowStep): 0 stays, 1 over, 2 taken.
  private func Act(step: Int32) -> Void {
    if step == 0 {
      return;
    }
    let from = this.m_from;
    let pin = this.m_pin;
    this.End();
    if step == 2 {
      this.Follow(from, pin);
    }
  }

  // The waypoint to offer: one placed by hand (a pin or a map point, never an
  // objective), of a partner in the car our V drives, not offered yet.
  private func Next(system: ref<TandemSystem>, waypoints: array<ref<TandemCommsWaypoint>>) -> ref<TandemCommsWaypoint> {
    if !TandemNative.EngineOn("activity marks") {
      return null; // the engine's tracker was not found: nothing to offer
    }
    for waypoint in waypoints {
      if waypoint.kind != 3 && waypoint.mappin.value != 0ul && !ArrayContains(this.m_asked, waypoint.mappin.value) && this.Rides(system, waypoint.player) {
        return TandemFollow.IsTracked(this.m_game, waypoint.mappin) ? null : waypoint;
      }
    }
    return null;
  }

  // A partner sits in the car our V drives.
  private func Rides(system: ref<TandemSystem>, player: Uint32) -> Bool {
    let v = GetPlayer(this.m_game);
    let ours: wref<VehicleObject>;
    let theirs: wref<VehicleObject>;
    if !IsDefined(v) || !VehicleComponent.IsDriver(this.m_game, v) || !VehicleComponent.GetVehicle(this.m_game, v, ours) {
      return false;
    }
    let body = system.PuppetOf(player);
    return IsDefined(body) && VehicleComponent.GetVehicle(this.m_game, body, theirs) && IsDefined(ours) && IsDefined(theirs) && ours.GetEntityID() == theirs.GetEntityID();
  }

  private static func Holds(waypoints: array<ref<TandemCommsWaypoint>>, pin: Uint64) -> Bool {
    for waypoint in waypoints {
      if waypoint.mappin.value == pin {
        return true;
      }
    }
    return false;
  }

  private func Offer(waypoint: ref<TandemCommsWaypoint>, now: Float) -> Void {
    this.m_from = waypoint.player;
    this.m_pin = waypoint.mappin.value;
    this.m_at = now;
    this.m_stands = true;
    this.m_taken = false;
    this.Asked(this.m_pin);
    this.Listen(true);
    this.Hint(TandemText.F("Follow-Waypoint", TandemPartyHud.NameOf(this.m_from)));
    TandemNative.Log(s"follow: the waypoint of \(TandemPartyHud.NameOf(this.m_from)), aboard our car, offered");
  }

  private func End() -> Void {
    if this.m_from == 0u {
      return;
    }
    this.m_from = 0u;
    this.m_taken = false;
    this.Listen(false);
    this.Hint("");
    TandemNative.Log("follow: the offer is over");
  }

  private func Follow(from: Uint32, pin: Uint64) -> Void {
    let id: NewMappinID; // assigned on every path
    id.value = pin;
    if TandemFollow.Track(this.m_game, id) {
      TandemNative.Log(s"follow: the route goes to \(TandemPartyHud.NameOf(from))'s waypoint");
      return;
    }
    // (Told: the player pressed for it.)
    TandemNative.Log(s"follow: the game would not track \(TandemPartyHud.NameOf(from))'s waypoint");
    TandemText.Notice(this.m_game, "Follow-Failed", TandemPartyHud.NameOf(from));
  }

  // A marker of ours tracked as the world map tracks one, read back.
  public static func Track(game: GameInstance, id: NewMappinID) -> Bool {
    let mappins = GameInstance.GetMappinSystem(game);
    return IsDefined(mappins) && TandemStory.TrackPin(mappins, id.value) && TandemFollow.IsTracked(game, id);
  }

  public static func IsTracked(game: GameInstance, id: NewMappinID) -> Bool {
    let mappins = GameInstance.GetMappinSystem(game);
    if !IsDefined(mappins) || id.value == 0ul {
      return false;
    }
    let tracked = mappins.GetManuallyTrackedMappinID();
    return tracked.value == id.value;
  }

  private func Hint(label: String) -> Void {
    TandemText.Hint(this.m_game, n"TandemFollow", n"PhoneInteract", StrLen(label) > 0, label, inkInputHintHoldIndicationType.Press);
  }

  private func Listen(on: Bool) -> Void {
    let player = GetPlayer(this.m_game);
    if Equals(on, this.m_listening) || !IsDefined(player) {
      return;
    }
    this.m_listening = on;
    this.m_held = false;
    if on {
      player.RegisterInputListener(this, n"PhoneInteract");
    } else {
      player.UnregisterInputListener(this, n"PhoneInteract");
    }
  }

  // A press; a hold is the game's own (the phone opens). Only marked; the tick
  // acts.
  // job thread safe: writes two Bools of its own, which only the tick reads (a tick late at worst)
  protected cb func OnAction(action: ListenerAction, consumer: ListenerActionConsumer) -> Bool {
    let kind = ListenerAction.GetType(action);
    if Equals(kind, gameinputActionType.BUTTON_HOLD_COMPLETE) {
      this.m_held = true;
    } else if Equals(kind, gameinputActionType.BUTTON_RELEASED) {
      if !this.m_held {
        this.Take();
      }
      this.m_held = false;
    }
    return false;
  }
}
