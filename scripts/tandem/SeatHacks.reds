// Quickhacks from a partner's passenger seat (docs/architecture/
// vehicle-combat.md, "Quickhacks from the passenger's seat"). The game lets
// a passenger scan and quickhack as on foot: its keys, panel, costs, upload
// times and rules, and the hacks reach the partner as on foot (Hacks.reds,
// Devices.reds). Three things are ours, only while our V rides with a
// partner (tandem/vehicle_combat.hpp, RidesWithPartner):
//
// - the scanner slows no time: the car goes on at its driver's speed, so
//   the slow motion would freeze the NPCs around the driver and crawl our
//   own uploads, and help no aim;
// - the vehicle we ride is no quickhack target, nor in the look's way;
// - the panel's target stays chosen for a moment when the look loses it (a
//   pillar of our car, a turn).
//
// And one while our V drives with a partner aboard: its scanner slows no
// time either (the slow motion is its whole world's, so the car would crawl
// on the road with the partner in it). The rest is the game's own.
//
// Nothing is put on V nor changed in a record: the tick says which vehicle
// we ride, the hooks read it, so any way out of the seat ends it.
//
// The last holds through a partner's optics too (Optics.reds): there it is
// the partner who turns the head, not the one who hacks.

// The vehicle our V rides with a partner (none: it does not), said by the
// tick, and the tick's clock (real time: the scanner slows the world's).
// Never saved.
@addField(PlayerPuppet)
public let m_tandemRide: EntityID;

@addField(PlayerPuppet)
public let m_tandemRideNow: Float;

// Our V drives with a partner aboard (the tick's word too).
@addField(PlayerPuppet)
public let m_tandemDrives: Bool;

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
    TandemSeatHacks.SayDrives(system, v, car, seated);
    if ride != v.m_tandemRide {
      v.m_tandemRide = ride;
      if EntityID.IsDefined(ride) {
        TandemNative.Log(s"seat hacks: our V rides with player \(driver != 0u ? driver : owner): the scanner slows no time, the ride is no target");
      } else {
        TandemNative.Log("seat hacks: our V rides with nobody: the scanner is the game's own");
      }
    }
    TandemSeatHacks.LookAgain(v);
  }

  // The session over, our world going on (no tick comes after): nothing held.
  public static func End(game: GameInstance, worldStays: Bool) -> Void {
    let v = GetPlayer(game);
    if worldStays && IsDefined(v) {
      TandemSeatHacks.LookAgain(v);
    }
  }

  // A target held past its time: what the look finds, asked again.
  private static func LookAgain(v: ref<PlayerPuppet>) -> Void {
    let hud = v.GetHudManager();
    if IsDefined(hud) && hud.m_tandemLostAt > 0.0 {
      hud.TandemLookAgain();
    }
  }

  // Whether our V drives with a partner aboard, told as it changes.
  private static func SayDrives(system: ref<TandemSystem>, v: ref<PlayerPuppet>, car: wref<VehicleObject>, seated: Bool) -> Void {
    let drives = seated && system.You() != 0u && VehicleComponent.IsDriver(v.GetGame(), v) && TandemSeatHacks.PartnerAboard(system, car);
    if NotEquals(drives, v.m_tandemDrives) {
      v.m_tandemDrives = drives;
      TandemNative.Log(s"seat hacks: our V drives with a partner aboard: \(drives) (the scanner \(drives ? "slows no time" : "is the game's own"))");
    }
  }

  // Another player's V sits in this vehicle.
  private static func PartnerAboard(system: ref<TandemSystem>, car: wref<VehicleObject>) -> Bool {
    let game = system.GetGameInstance();
    let players = system.PuppetPlayers();
    for player in players {
      let theirs: wref<VehicleObject>;
      let puppet = system.PuppetOf(player);
      if IsDefined(puppet) && VehicleComponent.GetVehicle(game, puppet, theirs) && theirs == car {
        return true;
      }
    }
    return false;
  }

  // The scanner slows no time: our V rides with a partner, or drives one.
  public static func AtFullSpeed(v: ref<PlayerPuppet>) -> Bool {
    if !IsDefined(v) {
      return false;
    }
    let system = TandemSystem.Of(v.GetGame());
    return TandemSeatHacks.Rides(v) || (v.m_tandemDrives && IsDefined(system) && system.You() != 0u);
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

  // What the look finds beside the vehicle we ride, the scanner's word
  // first as in the game (none: nothing, or that vehicle alone).
  public static func Look(scanner: EntityID, lookAt: EntityID, ride: EntityID) -> EntityID {
    if EntityID.IsDefined(scanner) && scanner != ride {
      return scanner;
    }
    let none = EntityID.FromHash(0ul);
    return lookAt == ride ? none : lookAt;
  }

  // How far a target is from where we look from: a partner's eyes while we
  // look through its optics, else our V. Negative: gone, dead, our own ride.
  public static func MetresTo(v: ref<PlayerPuppet>, target: EntityID, ride: EntityID) -> Float {
    let object = GameInstance.FindEntityByID(v.GetGame(), target) as GameObject;
    if !IsDefined(object) || target == ride || object.IsDead() {
      return -1.0;
    }
    let view = TandemOptics.ViewPlace(v.GetGame());
    return Vector4.Distance(object.GetWorldPosition(), view.W > 0.5 ? view : v.GetWorldPosition());
  }

  // (test) `test query scan`: the scanner, its target, the quickhack panel,
  // the world's speed, whether our V rides with a partner.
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
      target = npc != 0u ? s"npc \(npc) \(metres) m" : s"\(NameToString(object.GetClassName())) \(EntityID.GetHash(id)) \(metres) m";
      if id == v.m_tandemRide {
        target += " (our ride)";
      }
    }
    let slowed = GameInstance.GetTimeSystem(game).IsTimeDilationActive(n"focusMode");
    return s"scanner \(scanning ? "on" : "off"), target \(target), panel \(hud.IsQuickHackPanelOpened() ? "open" : "closed"), slowed \(slowed), rides \(TandemSeatHacks.Rides(v))";
  }
}

// ---- no slow motion from the seat, nor at the wheel with a partner ----

// job thread safe: reads what the tick said of our V.
@wrapMethod(TimeDilationFocusModeDecisions)
protected final const func EnterCondition(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  return !TandemSeatHacks.AtFullSpeed(scriptInterface.executionOwner as PlayerPuppet) && wrappedMethod(stateContext, scriptInterface);
}

// job thread safe: reads what the tick said of our V.
@wrapMethod(TimeDilationFocusModeDecisions)
protected final const func ToTimeDilationReady(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  return TandemSeatHacks.AtFullSpeed(scriptInterface.executionOwner as PlayerPuppet) || wrappedMethod(stateContext, scriptInterface);
}

// ---- the ride is no target ----

// job thread safe: reads what the tick said of our V.
@wrapMethod(VehicleObject)
public const func CanRevealRemoteActionsWheel() -> Bool {
  let ride = TandemSeatHacks.Ride(GetPlayer(this.GetGame()));
  if EntityID.IsDefined(ride) && ride == this.GetEntityID() {
    return false;
  }
  return wrappedMethod();
}

// What the look finds, the vehicle we ride left out of it; the panel's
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
  let look = TandemSeatHacks.Look(this.m_scannerTarget, this.m_lookAtTarget, ride);
  let metres = TandemSeatHacks.MetresTo(v, this.TandemTarget(), ride);
  let lost = this.m_tandemLostAt > 0.0 ? v.m_tandemRideNow - this.m_tandemLostAt : 0.0;
  let step = TandemWheels.SeatTargetOf(EntityID.IsDefined(look), this.IsQuickHackPanelOpened(), metres >= 0.0, metres, lost);
  if step == 1 {
    this.m_tandemLostAt = MaxF(v.m_tandemRideNow - lost, 0.001);
    return false;
  }
  this.m_tandemLostAt = 0.0;
  if step == 0 && (optics || this.m_scannerTarget != ride) {
    return wrappedMethod();
  }
  // (The game would take the scanner's own word, our ride, first.)
  return this.SetNewTarget(step == 0 ? this.GetActor(look) : null);
}

// The tick's: the held target's time may be up.
@addMethod(HUDManager)
public final func TandemLookAgain() -> Void {
  if this.ResolveCurrentTarget() {
    this.ReactToTargetChanged();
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
