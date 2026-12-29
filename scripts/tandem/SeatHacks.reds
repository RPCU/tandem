// Quickhacks from a partner's passenger seat (docs/architecture/
// vehicle-combat.md, "Quickhacks from the passenger's seat"). The game lets
// a passenger scan and quickhack as on foot: its keys, panel, costs, upload
// times and rules, and the hacks reach the partner as on foot (Hacks.reds,
// Devices.reds); its scanner's slow time is a bubble as on foot, and slows
// the car and its driver too (Time.reds). Two things are ours, only while our
// V rides with a partner (tandem/vehicle_combat.hpp, RidesWithPartner):
//
// - the vehicle we ride is no quickhack target, nor in the look's way;
// - the panel's target stays chosen for a moment when the look loses it (a
//   pillar of our car, a turn).
//
// Nothing is put on V nor changed in a record: the tick says which vehicle
// we ride, the hooks read it, so any way out of the seat ends it.
//
// The last holds through a partner's optics too (Optics.reds): there it is
// the partner who turns the head, not the one who hacks. The body left out is
// then the partner's own, whose eyes we look from.

// The vehicle our V rides with a partner (none: it does not), said by the
// tick, and the tick's clock (real time: the scanner slows the world's).
// Never saved.
@addField(PlayerPuppet)
public let m_tandemRide: EntityID;

@addField(PlayerPuppet)
public let m_tandemRideNow: Float;

// The hint "Scan and quickhack" is on screen; our V has a cyberdeck, and when
// that was last asked (real time).
@addField(PlayerPuppet)
public let m_tandemSeatHint: Bool;

@addField(PlayerPuppet)
public let m_tandemSeatDeck: Bool;

@addField(PlayerPuppet)
public let m_tandemSeatDeckAt: Float;

// Since when the look finds nothing while the panel is open (0: it does).
@addField(HUDManager)
public let m_tandemLostAt: Float;

public abstract class TandemSeatHacks {
  // Every frame of a session (`playing`: our world plays).
  public static func Tick(system: ref<TandemSystem>, now: Float, playing: Bool) -> Void {
    let game = system.GetGameInstance();
    let v = GetPlayer(game);
    if !IsDefined(v) {
      return;
    }
    let ride = EntityID.FromHash(0ul);
    let car: wref<VehicleObject>;
    let driver = 0u;
    let owner = 0u;
    let seated = playing && VehicleComponent.GetVehicle(game, v, car) && IsDefined(car);
    if seated {
      ride = car.GetEntityID();
      let wheel = VehicleComponent.GetDriverMounted(game, ride);
      driver = IsDefined(wheel) ? system.PlayerOfPuppet(wheel.GetEntityID()) : 0u;
      owner = system.CopyOwnerOf(ride);
    }
    if !TandemWheels.RidesWithPartner(system.You() != 0u, seated, seated && VehicleComponent.IsDriver(game, v), driver, owner) {
      ride = EntityID.FromHash(0ul);
    }
    v.m_tandemRideNow = now;
    if ride != v.m_tandemRide {
      v.m_tandemRide = ride;
      if EntityID.IsDefined(ride) {
        TandemNative.Log(s"seat hacks: our V rides with player \(driver != 0u ? driver : owner): the ride is no target");
      } else {
        TandemNative.Log("seat hacks: our V rides with nobody");
      }
      v.m_tandemSeatDeckAt = 0.0;
    }
    TandemSeatHacks.Hint(v, TandemSeatHacks.Deck(v, now));
    TandemSeatHacks.LookAgain(v);
  }

  // The session over, our world going on (no tick comes after): nothing held.
  public static func End(game: GameInstance, worldStays: Bool) -> Void {
    let v = GetPlayer(game);
    if worldStays && IsDefined(v) {
      TandemSeatHacks.Hint(v, false);
      TandemSeatHacks.LookAgain(v);
    }
  }

  // Riding with a partner and able to quickhack: the cyberdeck asked once a
  // second.
  private static func Deck(v: ref<PlayerPuppet>, now: Float) -> Bool {
    if !EntityID.IsDefined(v.m_tandemRide) {
      return false;
    }
    if v.m_tandemSeatDeckAt == 0.0 || now - v.m_tandemSeatDeckAt >= 1.0 {
      v.m_tandemSeatDeckAt = now;
      let equipment = GameInstance.GetScriptableSystemsContainer(v.GetGame()).Get(n"EquipmentSystem") as EquipmentSystem;
      v.m_tandemSeatDeck = IsDefined(equipment) && EquipmentSystem.IsCyberdeckEquipped(v);
    }
    return v.m_tandemSeatDeck;
  }

  // The game's hint bar tells a passenger one thing, how to get out: ours
  // tells what else the seat is for, under it, as the bar does on foot and at
  // the wheel; off while the scanner is on, whose own hints say the rest.
  public static func Hint(v: ref<PlayerPuppet>, can: Bool) -> Void {
    let shows = can;
    if can {
      let psm = v.GetPlayerStateMachineBlackboard();
      shows = !IsDefined(psm) || psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision) != 1;
    }
    if NotEquals(shows, v.m_tandemSeatHint) {
      v.m_tandemSeatHint = shows;
      TandemText.Hint(v.GetGame(), n"TandemSeatHacks", n"VisionHold", shows, shows ? TandemText.Get("Seat-Scan") : "", inkInputHintHoldIndicationType.FromInputConfig);
      TandemNative.LogDebug(shows ? "seat hacks: the scanner's hint shown" : "seat hacks: the scanner's hint gone");
    }
  }

  // A target held past its time: what the look finds, asked again.
  private static func LookAgain(v: ref<PlayerPuppet>) -> Void {
    let hud = v.GetHudManager();
    if IsDefined(hud) && hud.m_tandemLostAt > 0.0 {
      hud.TandemLookAgain();
    }
  }

  // The vehicle our V rides with a partner now; none out of a session.
  public static func Ride(v: ref<PlayerPuppet>) -> EntityID {
    let none = EntityID.FromHash(0ul);
    if !IsDefined(v) || !EntityID.IsDefined(v.m_tandemRide) {
      return none;
    }
    let system = TandemSystem.Of(v.GetGame());
    return IsDefined(system) && system.You() != 0u ? v.m_tandemRide : none;
  }

  public static func Rides(v: ref<PlayerPuppet>) -> Bool {
    let ride = TandemSeatHacks.Ride(v);
    return EntityID.IsDefined(ride);
  }

  // What the look finds beside the body left out (the vehicle we ride, the
  // partner whose eyes we look from), the scanner's word first as in the
  // game (none: nothing, or that body alone).
  public static func Look(scanner: EntityID, lookAt: EntityID, leftOut: EntityID) -> EntityID {
    if EntityID.IsDefined(scanner) && scanner != leftOut {
      return scanner;
    }
    let none = EntityID.FromHash(0ul);
    return lookAt == leftOut ? none : lookAt;
  }

  // How far a target is from where we look from: a partner's eyes while we
  // look through its optics, else our V. Negative: gone, dead, the body left
  // out (our ride, that partner's own).
  public static func MetresTo(v: ref<PlayerPuppet>, target: EntityID, leftOut: EntityID) -> Float {
    let object = GameInstance.FindEntityByID(v.GetGame(), target) as GameObject;
    if !IsDefined(object) || target == leftOut || object.IsDead() {
      return -1.0;
    }
    let view = TandemOptics.ViewPlace(v.GetGame());
    return Vector4.Distance(object.GetWorldPosition(), view.W > 0.5 ? view : v.GetWorldPosition());
  }

  // (test) `test query scan`: the scanner, its target, the quickhack panel,
  // the world's speed, whether our V rides with a partner, what its look
  // finds (the target may be none because the look rests beside it).
  public static func Query(system: ref<TandemSystem>) -> String {
    let game = system.GetGameInstance();
    let v = GetPlayer(game);
    if !IsDefined(v) {
      return "none";
    }
    let hud = v.GetHudManager();
    let scanning = v.GetPlayerStateMachineBlackboard().GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vision) == 1;
    let id = hud.TandemTarget();
    let target = "none";
    let object = GameInstance.FindEntityByID(game, id) as GameObject;
    if IsDefined(object) {
      let npc = system.NpcOf(id);
      let metres = FloatToStringPrec(Vector4.Distance(object.GetWorldPosition(), v.GetWorldPosition()), 1);
      let player = system.PlayerOfPuppet(id);
      target = player != 0u ? s"player \(player) \(metres) m" : npc != 0u ? s"npc \(npc) \(metres) m" : s"\(NameToString(object.GetClassName())) \(EntityID.GetHash(id)) \(metres) m";
      if id == v.m_tandemRide {
        target += " (our ride)";
      }
    }
    let lookedAt = hud.TandemLookedAt();
    let found = GameInstance.FindEntityByID(game, lookedAt) as GameObject;
    let look = !IsDefined(found) ? "nothing" : lookedAt == v.m_tandemRide ? "our ride" : NameToString(found.GetClassName());
    let slowed = GameInstance.GetTimeSystem(game).IsTimeDilationActive(n"focusMode");
    return s"scanner \(scanning ? "on" : "off"), target \(target), panel \(hud.IsQuickHackPanelOpened() ? "open" : "closed"), slowed \(slowed), rides \(TandemSeatHacks.Rides(v)), look on \(look)";
  }
}

// ---- the ride is no target ----

// job thread safe: reads what the tick said of our V.
@wrapMethod(VehicleObject)
public const func CanRevealRemoteActionsWheel() -> Bool {
  let ride = TandemSeatHacks.Ride(GetPlayer(this.GetGame()));
  if EntityID.IsDefined(ride) && ride == this.GetEntityID() {
    return false;
  }
  let theirs = TandemOptics.TheirRide(this.GetGame());
  if EntityID.IsDefined(theirs) && theirs == this.GetEntityID() {
    return false;
  }
  return wrappedMethod();
}

// What the look finds, the vehicle we ride or the partner whose eyes we look
// from left out of it (never a partner our own eyes see); the panel's
// target kept over a short gap (the core rule SeatTargetOf), from a
// partner's seat and through a partner's optics.
@wrapMethod(HUDManager)
private final func ResolveCurrentTarget() -> Bool {
  let v = GetPlayer(this.GetGameInstance());
  let ride = TandemSeatHacks.Ride(v);
  let optics = IsDefined(v) && TandemOptics.Looking(v.GetGame()) != 0u;
  if !EntityID.IsDefined(ride) && !optics {
    this.m_tandemLostAt = 0.0;
    return wrappedMethod();
  }
  let leftOut = optics ? TandemOptics.LeftOut(v.GetGame(), this.m_scannerTarget, this.TandemTarget()) : ride;
  let look = TandemSeatHacks.Look(this.m_scannerTarget, this.m_lookAtTarget, leftOut);
  let metres = TandemSeatHacks.MetresTo(v, this.TandemTarget(), leftOut);
  let lost = this.m_tandemLostAt > 0.0 ? v.m_tandemRideNow - this.m_tandemLostAt : 0.0;
  let step = TandemWheels.SeatTargetOf(EntityID.IsDefined(look), this.IsQuickHackPanelOpened(), metres >= 0.0, metres, lost);
  if step == 1 {
    this.m_tandemLostAt = MaxF(v.m_tandemRideNow - lost, 0.001);
    return false;
  }
  this.m_tandemLostAt = 0.0;
  if step == 0 && (!EntityID.IsDefined(leftOut) || this.m_scannerTarget != leftOut) {
    return wrappedMethod();
  }
  // (The game would take the scanner's own word, the body left out, first.)
  return this.SetNewTarget(step == 0 ? this.GetActor(look) : null);
}

// The tick's: the held target's time may be up.
@addMethod(HUDManager)
public final func TandemLookAgain() -> Void {
  if this.ResolveCurrentTarget() {
    this.ReactToTargetChanged();
  }
}

// The scanner's word while it is the body left out: the game asks the look
// again only when the scanner's own word changes, so the tick does.
@addMethod(HUDManager)
public final func TandemLookPast(leftOut: EntityID) -> Void {
  if EntityID.IsDefined(leftOut) && this.m_scannerTarget == leftOut {
    this.TandemLookAgain();
  }
}

// What the look finds now, whatever is chosen (none: nothing).
@addMethod(HUDManager)
public final const func TandemLookedAt() -> EntityID {
  return this.m_lookAtTarget;
}

// The scanner's target now (none: nothing). The game's own GetCurrentTargetID
// returns a local it never set when there is none.
@addMethod(HUDManager)
public final const func TandemTarget() -> EntityID {
  let none = EntityID.FromHash(0ul);
  return IsDefined(this.m_currentTarget) ? this.m_currentTarget.GetEntityID() : none;
}
