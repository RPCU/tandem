// Vehicle combat (docs/architecture/vehicle-combat.md). The game that
// simulates a vehicle owns it, its damage included: our car is ours (the
// one we drive, and the last one we drove, parked), a player's car is a copy
// here, a shared world vehicle is its area owner's (Traffic.reds).
//
// - Damage: our game reads how our car stands (health, fire, wreck, flat
//   tyres, dents, parts off) and says so when it changes; every copy is put
//   the same way, blown up the game's way when it hears at once, made a
//   wreck when it hears later. A hit on a copy is sent to its owner, which
//   applies it to the real car (TandemWheels.SendHit).
// - In a vehicle: how we use weapons there (driver, passenger, the
//   vehicle's own guns, a gunner seat), the vehicle's own shots, the gunner
//   seat of someone else's vehicle (asked for, given by its owner), our aim.
// - Leaving the hard way: jumping out on the move, thrown out, knocked off a
//   bike, dead, blown out; a car left on the move rolls on, still ours.
// - Collisions: our car running into an NPC we do not own (the ram goes to
//   its owner), two players' cars touching (each runs its own car's side,
//   the push goes to the other; vehiclecombat::BumpLedger), and what a copy
//   of someone else's car does here: nothing to our world (its driver's game
//   decides).
// - Chases: the vehicles our game runs chasing a player (the game's own
//   InVehicleCombatDecorator drives after its NPCs' combat target).
// - The owner's turret for a remote gunner: a gunner seat of a vehicle we
//   run, held by another player, fires our real vehicle's guns at the
//   gunner's aim (VehicleObject.NPCShoot) so everyone sees and hears it;
//   what those shots hit here is the gunner's game's to decide, never ours
//   (CausedElsewhere). Turning it to the gunner's aim between shots is a
//   probe (`wheels turret PART`, research/engine/vehicles.md §13.70).
// - Passenger combat in a partner's car copy: vanilla's checks are the
//   record's (§13.70); a puppet the game reads as not friendly must not cost
//   us our weapons in that seat (PassengerEvents.OnEnter).

public class TandemWheelsCopy {
  // A vehicle another game owns, as we put its body.
  public let vehicle: Uint32;
  public let body: EntityID;
  public let tyres: Int32;
  // Its windows we broke (VehicleDamage.windows bits).
  public let windows: Int32;
  // Windows whose panes are counted at a check 0.5 s on (the breaks are
  // queued events: counted at once, none showed yet, wheels-guest
  // 2026-12-21), when, and how many each had broken by us (6, by window).
  public let panesDue: Int32;
  public let panesAt: Float;
  public let panesNow: array<Int32>;
  public let wrecked: Bool;
  public let parts: array<CName>;
  // The dents its body was last set to (TandemWheels.GridStamp).
  public let grid: Uint32;
}

// A vehicle's dents or a part it lost, as its component heard them (on its
// job thread), for the tick (TandemObjectKind.Dent; TandemWheelsSync.TakeDents).
public class TandemDentNews {
  public let vehicle: wref<VehicleObject>;
  public let cells: array<Float>;
  public let part: CName;
}

public class TandemWheelsRoller {
  // Another player's car rolling on with nobody at the wheel: its copy
  // follows its driver's game's states a little longer.
  public let player: Uint32;
  public let body: EntityID;
  public let since: Float;
  // Its driver's seat changes when it got out (RemoteSeatChanges): a seat
  // said after it, in a car, ends the roll.
  public let seatChanges: Int32;
}

public class TandemWheelsSync {
  private let m_game: GameInstance;
  private let m_you: Uint32;
  private let m_now: Float;
  // Our car: the one we drive or last drove, and how we last said it stands.
  private let m_own: wref<VehicleObject>;
  // Its lean after a touch (Lean): what it touched, since when, the most; and
  // its lean and speed the tick before.
  private let m_leanHit: EntityID;
  private let m_leanOf: EntityID;
  private let m_leanFrom: Float;
  private let m_leanMost: Float;
  private let m_leanBefore: Float;
  private let m_leanSpeed: Float;
  private let m_leanLeft: Float;
  private let m_ownRef: Uint32;
  private let m_shown: ref<TandemCarShown>;
  private let m_sentHealth: Float;
  private let m_sentFlags: Int32;
  private let m_sentTyres: Int32;
  private let m_sentWindows: Int32;
  private let m_sent: Bool;
  private let m_dirty: Bool;
  private let m_lastSample: Float;
  // Copies of the others' vehicles as we put them.
  private let m_copies: array<ref<TandemWheelsCopy>>;
  private let m_lastCheck: Float;
  // Our car rolling on after we left it on the move; others' cars rolling.
  private let m_rolling: wref<VehicleObject>;
  private let m_rollingSince: Float;
  // Exact (TandemClock.RealSeconds): a float clock past 262 144 s moves by
  // 1/32 s, and a 30 a second cadence read from it halves.
  private let m_lastRoll: Double;
  // The car our V drives, kept after it got out (a plain exit's car), and
  // whether its exit was said (OurExit): one VehicleExit an exit.
  private let m_drove: wref<VehicleObject>;
  private let m_exitSaid: Bool;
  private let m_rollers: array<ref<TandemWheelsRoller>>;
  // Our weapons in a vehicle, as last said; when our car last fired its own.
  private let m_sentMode: Int32;
  // (test) when `wheels draw` asked, to say where it stands 3 s on (0: none).
  private let m_drawAt: Float;
  private let m_sentWeapon: TweakDBID;
  private let m_sentModeVehicle: Uint32;
  private let m_mountedAt: Float;
  // The gunner seat we asked for (0: none) and when we last sent our aim.
  private let m_gunnerOf: Uint32;
  private let m_gunnerSlot: CName;
  // Exact, as m_lastRoll.
  private let m_lastAim: Double;
  // Bumps already told, by player: one per contact.
  private let m_bumpPlayers: array<Uint32>;
  private let m_bumpAt: array<Float>;
  // Area owner: the chases we said, by shared vehicle.
  private let m_chaseIds: array<Uint32>;
  private let m_chaseTargets: array<Uint32>;
  // Others: the chases after us (for the report).
  private let m_chasedBy: array<Uint32>;
  // Our vehicles' guns fired for a remote gunner, and when (their hits are
  // the gunner's game's: CausedElsewhere); the probe's look-at part and its
  // last request; shots played for gunners.
  private let m_gunnerFiredBody: array<EntityID>;
  private let m_gunnerFiredAt: array<Float>;
  // The vehicles whose guns fired a shot told us (FireAt), and when last:
  // their NPC combat is taken off again once they rest (RestGuns).
  private let m_firedBodies: array<wref<VehicleObject>>;
  private let m_firedAt: array<Float>;
  // The vehicle of ours whose guns follow a remote gunner's aim now.
  private let m_gunsAimed: wref<VehicleObject>;
  private let m_lastTurret: Float;
  // The gun aims counted when they last moved, and when: still for 3 s
  // while a gunner aims, our guns do not turn for it (said once a body).
  private let m_gunAimsSeen: Int32;
  private let m_gunAimsMoved: Float;
  // Its weapons were in their slots at the last look (the 3 s start then).
  private let m_gunsSlotted: Bool;
  private let m_gunsIdleSaid: Bool;
  private let m_turretShots: Int32;
  // Dents: the shared vehicles we run whose dents or parts changed (said at
  // the next sample), and the copies here dented away from their owner's
  // word, put back to it when due.
  private let m_dentsToSay: array<Uint32>;
  private let m_putBack: array<Uint32>;
  private let m_putBackAt: array<Float>;
  private let m_dentsSaid: Int32;
  private let m_putBacks: Int32;
  // Counts for tools/game.sh cmd wheels.
  private let m_hitsSent: Int32;
  private let m_hitsTaken: Int32;
  private let m_rams: Int32;
  private let m_pushes: Int32;
  private let m_dropped: Int32;

  // A vehicle's broken windows (VehicleDamage.windows): each pane of its
  // record whose component the engine's glass break turned off (research
  // vehicles.md §13.408), by its window's bit (TandemWheels.WindowBit).
  public static func Windows(body: ref<VehicleObject>) -> Int32 {
    let record = body.GetRecord();
    // No conditional's null into a wref (re.md §13.406).
    let destruction: wref<VehicleDestruction_Record> = null;
    if IsDefined(record) {
      destruction = record.Destruction();
    }
    if !IsDefined(destruction) {
      return 0;
    }
    let glass: array<wref<VehicleDestructibleGlass_Record>>;
    destruction.Glass(glass);
    let windows = 0;
    for pane in glass {
      let name = pane.Component();
      let bit = TandemWheels.WindowBit(NameToString(name));
      if bit >= 0 && body.TandemPaneBroken(name) {
        windows = windows | TandemWheelsSync.Bit(bit);
      }
    }
    return windows;
  }

  // A copy's panes of one window broken the game's way (the event a
  // quest's window break queues, final.reds VehicleComponent
  // OnVehicleQuestWindowDestructionEvent); how many.
  public static func BreakWindow(body: ref<VehicleObject>, window: Int32) -> Int32 {
    let record = body.GetRecord();
    // No conditional's null into a wref (re.md §13.406).
    let destruction: wref<VehicleDestruction_Record> = null;
    if IsDefined(record) {
      destruction = record.Destruction();
    }
    if !IsDefined(destruction) {
      return 0;
    }
    let glass: array<wref<VehicleDestructibleGlass_Record>>;
    destruction.Glass(glass);
    let broken = 0;
    for pane in glass {
      let name = pane.Component();
      if TandemWheels.WindowBit(NameToString(name)) == window && !body.TandemPaneBroken(name) {
        let event = new VehicleGlassDestructionEvent();
        event.glassName = name;
        body.QueueEvent(event);
        broken += 1;
      }
    }
    return broken;
  }

  // How many panes of one window are broken (their component off) on a
  // body: a check after BreakWindow (its events queued), those it broke
  // and those broken before (a
  // copy that rolled over here broke its windscreen itself: BreakWindow
  // then breaks none, the window broken all the same; wheels-guest
  // 2026-12-20).
  public static func PanesBroken(body: ref<VehicleObject>, window: Int32) -> Int32 {
    let record = body.GetRecord();
    // No conditional's null into a wref (re.md §13.406).
    let destruction: wref<VehicleDestruction_Record> = null;
    if IsDefined(record) {
      destruction = record.Destruction();
    }
    if !IsDefined(destruction) {
      return 0;
    }
    let glass: array<wref<VehicleDestructibleGlass_Record>>;
    destruction.Glass(glass);
    let broken = 0;
    for pane in glass {
      let name = pane.Component();
      if TandemWheels.WindowBit(NameToString(name)) == window && body.TandemPaneBroken(name) {
        broken += 1;
      }
    }
    return broken;
  }

  // The window a shot of ours broke on a copy, -1 for none: a pane broken
  // now that the owner has not said (`known`), first the one it hit.
  public static func WindowShot(body: ref<VehicleObject>, hit: ref<gameHitEvent>, known: Int32) -> Int32 {
    let part = hit.hitComponent;
    if IsDefined(part) {
      let name = part.GetName();
      let bit = TandemWheels.WindowBit(NameToString(name));
      if bit >= 0 && (known & TandemWheelsSync.Bit(bit)) == 0 && body.TandemPaneBroken(name) {
        return bit;
      }
    }
    let broken = TandemWheelsSync.Windows(body);
    let w = 0;
    while w < 6 {
      let bit = TandemWheelsSync.Bit(w);
      if (broken & bit) != 0 && (known & bit) == 0 {
        return w;
      }
      w += 1;
    }
    return -1;
  }

  // 2 to the power `n`, for the bit of tyre `n`.
  public static func Bit(n: Int32) -> Int32 {
    let bit = 1;
    let i = 0;
    while i < n {
      bit *= 2;
      i += 1;
    }
    return bit;
  }

  public static func Of(game: GameInstance) -> ref<TandemWheelsSync> {
    let system = TandemSystem.Of(game);
    return IsDefined(system) ? system.Wheels() : null;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    // Fixed slots, never resized: Bumped runs in a vehicle's own event
    // (two vehicles' at once may; AGENTS.md, hooks on job threads).
    ArrayResize(this.m_bumpPlayers, 8);
    ArrayResize(this.m_bumpAt, 8);
    // Said, as Activities.reds Start: loaded out of a gunfight in a car.
    TandemWheels.SendCombat(0, 0u, TDBID.None());
  }

  public func InSession() -> Bool {
    return this.m_you != 0u;
  }

  // A car of ours rolls on after we left it: we say where it is (Roll).
  public func Rolls() -> Bool {
    return IsDefined(this.m_rolling);
  }

  // This car rolls on by a player's word: ours that we roll (Roll), or one
  // a partner left rolling (FollowRollers). Its owner riding in it sends
  // nothing for it, nor does a game follow its owner's seat in it: one
  // stream moves it (a lent car its driver jumped out of, the owner aboard).
  public func RollsByWord(id: EntityID) -> Bool {
    if !EntityID.IsDefined(id) {
      return false;
    }
    if IsDefined(this.m_rolling) && this.m_rolling.GetEntityID() == id {
      return true;
    }
    for roller in this.m_rollers {
      if roller.body == id {
        return true;
      }
    }
    return false;
  }

  public func Tick(now: Float, you: Uint32, system: ref<TandemSystem>) -> Void {
    this.m_now = now;
    if you != this.m_you {
      // A new session: our car is named by our new player id, said again.
      this.m_you = you;
      this.m_sent = false;
      this.m_sentMode = 0;
    }
    // The chases the NPCs' behaviour queued (InVehicleCombatDecorator), the
    // dents the vehicles' components heard.
    let chases = TandemStreaming.TakePoints(TandemPointKind.Chase());
    let dents = TandemStreaming.TakeObjects(TandemObjectKind.Dent());
    if you == 0u {
      return;
    }
    for chase in chases {
      this.TakeChase(chase);
    }
    for queued in dents {
      this.TakeDent(queued.object as TandemDentNews, system);
    }
    this.TakeEvents(system);
    this.Drove();
    this.Pushes();
    this.Lean(system);
    if now - this.m_lastSample >= 0.25 || this.m_dirty {
      this.m_lastSample = now;
      this.m_dirty = false;
      this.SayDents(system);
      this.SampleOwn(system);
      this.SampleCombat(system);
      this.DrawSaid();
    }
    this.Shown().Tick(now, TandemNative.IsHost(), system);
    this.PutBack(system);
    this.Roll(system);
    this.FollowRollers(system);
    this.Aim();
    this.Turret(system);
    this.RestGuns(3.0);
    if now - this.m_lastCheck >= 1.0 {
      this.m_lastCheck = now;
      this.Check(system);
    }
  }

  // The session is over: copies stay as they are (they are parked cars now).
  public func End() -> Void {
    if IsDefined(this.m_shown) {
      this.m_shown.End();
      this.m_shown = null;
    }
    ArrayClear(this.m_copies);
    ArrayClear(this.m_rollers);
    let slot = 0;
    while slot < ArraySize(this.m_bumpPlayers) {
      this.m_bumpPlayers[slot] = 0u;
      this.m_bumpAt[slot] = 0.0;
      slot += 1;
    }
    ArrayClear(this.m_chaseIds);
    ArrayClear(this.m_chaseTargets);
    ArrayClear(this.m_chasedBy);
    ArrayClear(this.m_gunnerFiredBody);
    ArrayClear(this.m_gunnerFiredAt);
    ArrayClear(this.m_dentsToSay);
    ArrayClear(this.m_putBack);
    ArrayClear(this.m_putBackAt);
    this.StopGuns();
    this.RestGuns(-1.0);
    this.m_rolling = null;
    this.m_gunnerOf = 0u;
    this.m_sent = false;
    this.m_sentMode = 0;
    this.m_you = 0u;
  }

  // (test, tools/game.sh cmd wheels) what we know.
  public func Report() -> String {
    let own = IsDefined(this.m_own) ? TandemNames.Of(this.m_own.GetRecordID()) : "none";
    return s"wheels: our car \(own) (health \(this.m_sentHealth), flags \(this.m_sentFlags), tyres \(this.m_sentTyres)), \(ArraySize(this.m_copies)) damaged copies, \(this.m_hitsSent) hits sent, \(this.m_hitsTaken) taken, \(this.m_rams) rams, \(this.m_pushes) pushes, \(this.m_dropped) remote collisions dropped, gunner of \(this.m_gunnerOf), \(ArraySize(this.m_chasedBy)) chasing us, \(ArraySize(this.m_chaseIds)) chases said, weapons mode \(this.m_sentMode), \(this.m_turretShots) turret shots for a gunner, \(TandemWheels.GunAims()) gun aims, \(this.m_dentsSaid) street dents said, \(this.m_putBacks) copies' dents put back to their owner's";
  }

  // (test, tools/game.sh cmd wheels ...)
  public func Command(command: String, system: ref<TandemSystem>) -> Void {
    if Equals(command, "wheels") {
      TandemNative.Log(this.Report());
      return;
    }
    // (test, §13.70) "wheels draw": our V seated somewhere draws a gun the
    // way the game does from a seat (EmptyHandsEvents: the driver combat
    // weapon request), and says which restrictions it wears.
    if Equals(command, "wheels draw") {
      let me = GetPlayer(this.m_game);
      let ride: wref<VehicleObject>;
      if !IsDefined(me) || !VehicleComponent.GetVehicle(this.m_game, me, ride) || !IsDefined(ride) {
        TandemNative.Log("wheels: draw: our V is in no vehicle");
        return;
      }
      let slot = n"None";
      VehicleComponent.GetMountedSlotName(this.m_game, me, slot);
      let noWeapons = StatusEffectSystem.ObjectHasStatusEffect(me, t"GameplayRestriction.NoWeapons");
      let noCombat = StatusEffectSystem.ObjectHasStatusEffect(me, t"GameplayRestriction.NoCombat");
      let firearms = StatusEffectSystem.ObjectHasStatusEffect(me, t"GameplayRestriction.DriverCombatFirearms");
      // A seat is a workspot: Cerberus's grab's TakedownsUnequipWeapons
      // keeps hands empty in one (TemporaryUnequipDecisions), no draw.
      let takedown = StatusEffectSystem.ObjectHasStatusEffect(me, t"BaseStatusEffect.TakedownsUnequipWeapons");
      // With no weapon a seat takes, the game's stand-in pistol, as a forced
      // combat in a vehicle draws it (EnteringCombatEvents, final.reds
      // 549571-549597): a V's loadout may hold none.
      let data = EquipmentSystem.GetData(me);
      let item = IsDefined(data) ? data.GetLastUsedOrFirstAvailableDriverCombatWeapon(n"DriverCombatRangedWeapon") : ItemID.None();
      let equipment = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"EquipmentSystem") as EquipmentSystem;
      if ItemID.IsValid(item) {
        let request = new EquipmentSystemWeaponManipulationRequest();
        request.owner = me;
        request.requestType = EquipmentManipulationAction.RequestLastUsedOrFirstAvailableDriverCombatRangedWeapon;
        equipment.QueueRequest(request);
      } else {
        let draw = new DrawItemRequest();
        draw.owner = me;
        draw.itemID = ItemID.CreateQuery(t"Items.Preset_V_Unity_Cutscene");
        equipment.QueueRequest(draw);
      }
      TandemNative.Log(s"wheels: draw in \(NameToString(slot)) of vehicle \(this.RefOf(ride, system)) (copy of player \(system.CarOwnerOf(ride.GetEntityID()))): no weapons \(noWeapons), no combat \(noCombat), seat firearms \(firearms), takedown hold \(takedown), weapon \(ItemID.IsValid(item) ? TandemNames.Of(ItemID.GetTDBID(item)) : "the stand-in")");
      TandemNative.Log(s"wheels: draw asked: \(this.DrawState(me, ride))");
      this.m_drawAt = MaxF(this.m_now, 0.001);
      return;
    }
    // The first remote player's car copy here.
    let player = 0u;
    let body: ref<VehicleObject>;
    for other in system.PuppetPlayers() {
      let copy = TandemTraffic.Body(this.m_game, system.LastCarOf(other));
      if !IsDefined(body) && IsDefined(copy) {
        body = copy;
        player = other;
      }
    }
    if !IsDefined(body) {
      TandemNative.Log("wheels: no car copy here");
      return;
    }
    let named = TandemWheels.CarOf(player);
    if Equals(command, "wheels shoot") {
      // As our game would for a shot of ours that popped its tyre.
      TandemWheels.SendHit(named, 150.0, 4, 1, -1, body.GetWorldPosition(), body.GetWorldForward());
      this.m_hitsSent += 1;
      TandemNative.Log(s"wheels: our shot on player \(player)'s car sent to them");
    } else if Equals(command, "wheels gun") {
      let me = GetPlayer(this.m_game);
      let slot = TandemVehicles.FreeSlot(this.m_game, body, n"seat_back_left", me.GetEntityID());
      if !IsNameValid(slot) || VehicleComponent.IsDriverSlot(slot) {
        TandemNative.Log(s"wheels: no free seat in player \(player)'s car");
        return;
      }
      TandemVehicles.Seat(this.m_game, me, body, slot);
      this.m_gunnerOf = named;
      this.m_gunnerSlot = slot;
      TandemWheels.AskGunner(named, slot, false);
      TandemNative.Log(s"wheels: our V on the gun of player \(player)'s car (\(NameToString(slot))): asking its owner");
    } else if Equals(command, "wheels ungun") {
      TandemVehicles.Unseat(this.m_game, GetPlayer(this.m_game), body.GetEntityID(), this.m_gunnerSlot);
      TandemWheels.AskGunner(named, this.m_gunnerSlot, true);
      this.m_gunnerOf = 0u;
      TandemNative.Log("wheels: our V off the gun");
    }
  }

  // ---- naming vehicles ----

  // The name of a vehicle body across games (0: none we share): our car, a
  // copy of a player's car, a shared world vehicle.
  public func RefOf(body: ref<VehicleObject>, system: ref<TandemSystem>) -> Uint32 {
    if !IsDefined(body) || !IsDefined(system) {
      return 0u;
    }
    let id = body.GetEntityID();
    let owner = system.LastCarOwnerOf(id);
    if owner != 0u {
      return TandemWheels.CarOf(owner);
    }
    let traffic = system.Traffic();
    let shared = IsDefined(traffic) ? traffic.IdOfBody(id) : 0u;
    if shared != 0u {
      return TandemWheels.StreetOf(shared);
    }
    if IsDefined(this.m_own) && this.m_own.GetEntityID() == id {
      return this.m_ownRef;
    }
    return 0u;
  }

  // The body a vehicle name stands for here (null: none).
  public func BodyOf(vehicle: Uint32, system: ref<TandemSystem>) -> ref<VehicleObject> {
    if vehicle == 0u || !IsDefined(system) {
      return null;
    }
    if TandemWheels.IsStreet(vehicle) {
      let traffic = system.Traffic();
      return IsDefined(traffic) ? TandemTraffic.Body(this.m_game, traffic.BodyOf(TandemWheels.TrafficIdOf(vehicle))) : null;
    }
    let player = TandemWheels.OwnerOf(vehicle);
    if player == this.m_you {
      return this.m_own;
    }
    return TandemTraffic.Body(this.m_game, system.LastCarOf(player));
  }

  // ---- our car ----

  // What cars show that anyone may change (CarShown.reds).
  public func Shown() -> ref<TandemCarShown> {
    if !IsDefined(this.m_shown) {
      this.m_shown = TandemCarShown.New(this.m_game);
    }
    return this.m_shown;
  }

  // The last vehicle of its own our V drove (null: none, or out of our world).
  public func OurLast() -> ref<VehicleObject> {
    return this.m_own;
  }

  private func SampleOwn(system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let car: wref<VehicleObject>;
    if VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car) && VehicleComponent.IsDriver(this.m_game, player) {
      let id = car.GetEntityID();
      let traffic = system.Traffic();
      // Ours to own: not a copy of someone's car, not a proxy of the street.
      if system.LastCarOwnerOf(id) == 0u && (!IsDefined(traffic) || traffic.IdOfBody(id) == 0u) && (!IsDefined(this.m_own) || this.m_own.GetEntityID() != id) {
        this.m_own = car;
        this.m_sent = false;
        this.m_sentTyres = 0;
        TandemNative.Log(s"wheels: our car is \(TandemNames.Of(car.GetRecordID())) now");
      }
    }
    if !IsDefined(this.m_own) {
      return;
    }
    this.m_ownRef = TandemWheels.CarOf(this.m_you);
    let car = this.m_own;
    // Its dents and lost parts are this body's: another car than the last
    // is said whole, or as V left it (vehiclecombat::OwnBodies; until
    // 2026-12-13 a car taken next was said with the last one's lost doors).
    TandemWheels.OwnCar(this.m_ownRef, car.GetEntityID());
    let pools = GameInstance.GetStatPoolsSystem(this.m_game);
    let health = pools.GetStatPoolValue(Cast<StatsObjectID>(car.GetEntityID()), gamedataStatPoolType.Health, true) / 100.0;
    let flags = 0;
    let board = car.GetBlackboard();
    if car.IsDestroyed() {
      flags += 2;
      health = 0.0;
    } else if IsDefined(board) && board.GetInt(GetAllBlackboardDefs().Vehicle.DamageState) >= 3 {
      flags += 1;
    }
    let state = car.GetVehiclePS();
    if IsDefined(state) && state.GetIsSubmerged() {
      flags += 4;
    }
    let tyres = this.m_sentTyres;
    let wheeled = car as WheeledObject;
    if IsDefined(wheeled) {
      let flat = wheeled.GetFlatTireIndex();
      if flat >= 0 && flat < 8 {
        tyres = tyres | TandemWheelsSync.Bit(flat);
      }
    }
    let windows = TandemWheelsSync.Windows(car);
    if this.m_sent && AbsF(health - this.m_sentHealth) < 0.02 && flags == this.m_sentFlags && tyres == this.m_sentTyres && windows == this.m_sentWindows && !this.m_dirty {
      return;
    }
    this.m_sent = true;
    this.m_sentHealth = health;
    this.m_sentFlags = flags;
    this.m_sentTyres = tyres;
    if windows != this.m_sentWindows {
      TandemNative.Log(s"wheels: our car's windows \(windows)");
    }
    this.m_sentWindows = windows;
    TandemWheels.SendDamage(this.m_ownRef, car.GetRecordID(), health, flags, tyres, windows, 0u);
    if (flags & 2) != 0 {
      TandemNative.Log("wheels: our car is a wreck");
    }
  }

  // A vehicle's dents changed or it lost a part (its component's events,
  // queued by the wraps below): ours to say (our car, a shared vehicle we
  // run), or another game's dented here by a contact of ours, put back to
  // its owner's word (vehiclecombat::DentStep; traffic.md, "Dents").
  private func TakeDent(news: ref<TandemDentNews>, system: ref<TandemSystem>) -> Void {
    if !IsDefined(news) || !IsDefined(news.vehicle) {
      return;
    }
    let named = this.RefOf(news.vehicle, system);
    let apart = TandemWheels.GridApart(named, news.cells);
    let step = TandemWheels.DentStep(named, this.m_you, IsNameValid(news.part), apart);
    // The engine's own report, raw (a line per report: debug): whether a
    // contact deformed the body at all, apart from what the session keeps
    // of it (proof-dents: dents 0 after a shove; a dent the engine reports
    // and the session keeps at 0 would be ours to fix).
    let sum = 0.0;
    for cell in news.cells {
      sum += cell;
    }
    TandemNative.LogDebug(s"wheels: grid report of vehicle \(named) (\(TandemNames.Of(news.vehicle.GetRecordID()))): cells \(sum), part \(NameToString(news.part)), \(apart) off the session's, step \(step)");
    if step == 1 {
      TandemWheels.NoteGrid(named, news.cells);
      this.DentsToSay(named);
    } else if step == 2 {
      TandemWheels.NotePart(named, news.part);
      this.DentsToSay(named);
      TandemNative.Log(s"wheels: vehicle \(named) of ours lost its \(NameToString(news.part))");
    } else if step == 3 && !ArrayContains(this.m_putBack, named) {
      ArrayPush(this.m_putBack, named);
      ArrayPush(this.m_putBackAt, this.m_now + TandemWheels.DentWait());
      TandemNative.LogDebug(s"wheels: vehicle \(named) dented here \(apart) off its owner's: put back in \(TandemWheels.DentWait()) s");
    } else if step == 4 {
      TandemNative.LogDebug(s"wheels: vehicle \(named) lost its \(NameToString(news.part)) here only: its owner did not say so");
    }
  }

  private func DentsToSay(named: Uint32) -> Void {
    if !ArrayContains(this.m_dentsToSay, named) {
      ArrayPush(this.m_dentsToSay, named);
    }
  }

  // Our vehicles whose dents or parts changed: our car by SampleOwn next, a
  // shared vehicle we run here, as it stands (its health and
  // wreck are TrafficStatus's, Traffic.reds).
  private func SayDents(system: ref<TandemSystem>) -> Void {
    for named in this.m_dentsToSay {
      let body = this.BodyOf(named, system);
      if !TandemWheels.IsStreet(named) {
        this.m_sent = false;
      } else if IsDefined(body) && TandemWheels.OwnerOf(named) == this.m_you {
        let known = TandemWheels.DamageOf(named);
        TandemWheels.SendDamage(named, body.GetRecordID(), 1.0, 0, known.tyres, TandemWheelsSync.Windows(body), 0u);
        this.m_dentsSaid += 1;
      }
    }
    ArrayClear(this.m_dentsToSay);
  }

  // Copies dented here away from their owner's word, once due: the owner's
  // dents as last heard (none: undamaged).
  private func PutBack(system: ref<TandemSystem>) -> Void {
    let i = 0;
    while i < ArraySize(this.m_putBack) {
      if this.m_now >= this.m_putBackAt[i] {
        let body = this.BodyOf(this.m_putBack[i], system);
        if IsDefined(body) && TandemWheels.OwnerOf(this.m_putBack[i]) != this.m_you {
          // Its owner said no dents: its record's own, if it comes dented.
          let preset = TandemWheels.GridStamp(this.m_putBack[i]) == TandemWheels.GridStamp(0u) && this.PutPreset(body);
          if !preset {
            this.PutGrid(this.m_putBack[i], body);
          }
          this.m_putBacks += 1;
        }
        ArrayErase(this.m_putBack, i);
        ArrayErase(this.m_putBackAt, i);
      } else {
        i += 1;
      }
    }
  }

  // A body's dents as its owner says. The engine keeps them as points, two
  // layers of 15 (the body's, the roof's), and reports cells, 16: its
  // owner's word is the cells, TandemWheels.GridPoints the points that give
  // them (vehiclecombat::GridPoints; research vehicles.md §13.330). Set
  // rather than added. Each set is reported by the body as a dent of its
  // own (the engine queues its VehicleGridDestructionEvent): marked, so the
  // wrap below does not take our own set for a dent to put back (until
  // 2026-12-13 the cells were set as the points: a copy dented elsewhere
  // than its owner's, whose own report then never matched its owner's word
  // and was put back every second for good).
  private func PutGrid(vehicle: Uint32, body: ref<VehicleObject>) -> Void {
    let all = TandemWheels.GridPoints(vehicle);
    if ArraySize(all) < 30 {
      return;
    }
    let component = body.GetVehicleComponent();
    if IsDefined(component) {
      component.tandemPutAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
    }
    let points: [Float; 15];
    let j = 0;
    while j < 15 {
      points[j] = all[j];
      j += 1;
    }
    body.SetDestructionGridPointValues(0u, points, false);
    j = 0;
    while j < 15 {
      points[j] = all[15 + j];
      j += 1;
    }
    body.SetDestructionGridPointValues(1u, points, false);
  }

  // A body whose record comes dented (VisualDestruction.SetVisualDestruction:
  // vanilla sets them at its attach, VehicleComponent
  // .VehicleVisualDestructionSetup, final-2.51.reds 63088), set to those
  // again, as vanilla does: its owner's has them too and never said them
  // (its car attached before it was shared), so "no dents said" is these,
  // not a clean body. False: its record has none.
  private func PutPreset(body: ref<VehicleObject>) -> Bool {
    let record = body.GetRecord();
    let preset: wref<VehicleVisualDestruction_Record> = null;
    if IsDefined(record) {
      preset = record.VisualDestruction();
    }
    if !IsDefined(preset) || !preset.SetVisualDestruction() {
      return false;
    }
    let component = body.GetVehicleComponent();
    if IsDefined(component) {
      component.tandemPutAt = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_game));
    }
    let left = preset.Left();
    let right = preset.Right();
    let points: [Float; 15];
    points[0] = preset.BackLeft();
    points[1] = preset.Back();
    points[2] = preset.BackRight();
    points[12] = preset.FrontLeft();
    points[13] = preset.Front();
    points[14] = preset.FrontRight();
    let row = 1;
    while row < 4 {
      points[row * 3] = left;
      points[row * 3 + 1] = 0.0;
      points[row * 3 + 2] = right;
      row += 1;
    }
    body.SetDestructionGridPointValues(0u, points, false);
    let roof = preset.Roof();
    let j = 0;
    while j < 15 {
      points[j] = roof;
      j += 1;
    }
    body.SetDestructionGridPointValues(1u, points, false);
    return true;
  }

  // How long after our own set of a body's dents its reports are that set's
  // (the event is queued by the set and handled within a frame or two).
  public static func PutEcho() -> Float { return 0.5; }

  // ---- copies ----

  private func FindCopy(vehicle: Uint32) -> ref<TandemWheelsCopy> {
    for copy in this.m_copies {
      if copy.vehicle == vehicle {
        return copy;
      }
    }
    return null;
  }

  // A vehicle another game owns changed: its body here as the owner says.
  private func OnDamage(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    let body = this.BodyOf(event.vehicle, system);
    if !IsDefined(body) {
      return; // no body here yet: Check puts it right when there is
    }
    this.Apply(event.vehicle, body, event.a);
  }

  // `destruction`: 0 its health shows, 1 it blows up now, 2 a wreck put there.
  private func Apply(vehicle: Uint32, body: ref<VehicleObject>, destruction: Int32) -> Void {
    let damage = TandemWheels.DamageOf(vehicle);
    if !damage.known {
      return;
    }
    let copy = this.FindCopy(vehicle);
    if !IsDefined(copy) || copy.body != body.GetEntityID() {
      if !IsDefined(copy) {
        copy = new TandemWheelsCopy();
        ArrayPush(this.m_copies, copy);
      }
      copy.vehicle = vehicle;
      copy.body = body.GetEntityID();
      copy.tyres = 0;
      copy.windows = 0;
      copy.panesDue = 0;
      copy.wrecked = false;
      ArrayClear(copy.parts);
      // A body new to us is undented.
      copy.grid = TandemWheels.GridStamp(0u);
    }
    let street = TandemWheels.IsStreet(vehicle);
    // A shared world vehicle's health and wreck are TrafficStatus's (Traffic.reds).
    if !street {
      let pools = GameInstance.GetStatPoolsSystem(this.m_game);
      let id = Cast<StatsObjectID>(body.GetEntityID());
      if (damage.flags & 2) != 0 {
        if !copy.wrecked {
          copy.wrecked = true;
          if destruction == 1 {
            // Out of our kinematic hold first (TandemVehicleMoves.Unhold).
            let system = TandemSystem.Of(this.m_game);
            if IsDefined(system) {
              system.Moves().Unhold(system.Moves().MoverOf(body.GetEntityID()), body.GetEntityID());
            }
            // The game's own end of a vehicle: blast, fire, sound, wreck.
            pools.RequestSettingStatPoolMinValue(id, gamedataStatPoolType.Health, null);
            TandemNative.Log(s"wheels: vehicle \(vehicle) blows up");
          } else {
            let state = body.GetVehiclePS();
            if IsDefined(state) {
              state.SetIsDestroyed(true);
            }
            let record = body.GetRecord();
            let look = IsDefined(record) ? record.DestroyedAppearance() : n"None";
            if IsNameValid(look) {
              body.ScheduleAppearanceChange(look);
            }
            TandemNative.Log(s"wheels: vehicle \(vehicle) is a wreck");
          }
        }
      } else {
        // Smoke, then fire: the game's damage stages show by themselves.
        pools.RequestSettingStatPoolValue(id, gamedataStatPoolType.Health, ClampF(damage.health, 0.02, 1.0) * 100.0, null, true);
      }
    }
    // Flat tyres, each once.
    let wheeled = body as WheeledObject;
    if IsDefined(wheeled) {
      let i = 0;
      while i < 8 {
        let bit = TandemWheelsSync.Bit(i);
        if (damage.tyres & bit) != 0 && (copy.tyres & bit) == 0 {
          wheeled.ToggleBrokenTire(Cast<Uint32>(i), true);
          copy.tyres = copy.tyres | bit;
        }
        i += 1;
      }
    }
    // Broken windows, each once: its panes broken the game's way.
    let w = 0;
    while w < 6 {
      let bit = TandemWheelsSync.Bit(w);
      if (damage.windows & bit) != 0 && (copy.windows & bit) == 0 {
        copy.windows = copy.windows | bit;
        if ArraySize(copy.panesNow) < 6 {
          ArrayResize(copy.panesNow, 6);
        }
        copy.panesNow[w] = TandemWheelsSync.BreakWindow(body, w);
        copy.panesDue = copy.panesDue | bit;
        copy.panesAt = this.m_now;
      }
      w += 1;
    }
    // Dents, when its owner's changed: every set is an event of the body's
    // own (VehicleComponent.OnGridDestruction: a stim around it, a parked
    // bike knocked over).
    let stamp = TandemWheels.GridStamp(vehicle);
    if stamp != copy.grid {
      copy.grid = stamp;
      this.PutGrid(vehicle, body);
    }
    // Parts that came off, each once.
    for part in TandemWheels.Parts(vehicle) {
      if !ArrayContains(copy.parts, part) {
        ArrayPush(copy.parts, part);
        body.DetachPart(part);
      }
    }
  }

  // Once a second: a copy whose body changed (spawned again, a car copy
  // made after we heard) gets its damage again, as a wreck if it is one.
  private func Check(system: ref<TandemSystem>) -> Void {
    for copy in this.m_copies {
      let body = this.BodyOf(copy.vehicle, system);
      if IsDefined(body) && body.GetEntityID() != copy.body {
        this.Apply(copy.vehicle, body, 2);
        TandemNative.Log(s"wheels: check: vehicle \(copy.vehicle) has a new body: its damage put on it");
      } else if IsDefined(body) && copy.panesDue != 0 && this.m_now - copy.panesAt >= 0.5 {
        this.CountPanes(copy, body);
      }
    }
  }

  // The windows we broke on a copy, each said once its panes show broken
  // or not (those we broke and those broken before).
  private func CountPanes(copy: ref<TandemWheelsCopy>, body: ref<VehicleObject>) -> Void {
    let w = 0;
    while w < 6 {
      if (copy.panesDue & TandemWheelsSync.Bit(w)) != 0 {
        TandemNative.LogDebug(s"wheels: vehicle \(copy.vehicle): window \(w) broken (\(copy.panesNow[w]) pane(s) now, \(TandemWheelsSync.PanesBroken(body, w)) broken in all)");
      }
      w += 1;
    }
    copy.panesDue = 0;
  }

  // ---- hits ----

  // Our hit landed on a vehicle (VehicleObject.DamagePipelineFinalized): on
  // a copy of a player's car, or a shared vehicle's tyre, it is the owner's.
  // So is an NPC's shot ours to count (NpcShotOn), at a car we ride.
  public func OurHit(vehicle: ref<VehicleObject>, hit: ref<gameHitEvent>, system: ref<TandemSystem>) -> Void {
    if this.m_you == 0u || !IsDefined(vehicle) || !IsDefined(hit) {
      return;
    }
    let by = hit.attackData.GetInstigator();
    if !IsDefined(by) || !by.IsPlayer() && this.NpcShotOn(vehicle, hit, system, TandemShots.Of(this.m_game)) != 2 {
      return;
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u || TandemWheels.OwnerOf(named) == this.m_you {
      return;
    }
    // Two vehicles that ran into each other: its driver's game has that hit too,
    // and its damage (a partner's bike took 6410 health points of our word at
    // the first touch and blew up, wheels-shove-bike 2026-12-27).
    if !TandemWheels.IsStreet(named) && TandemWheelsSync.ByCollision(hit) {
      return;
    }
    let flags = 0;
    let kind = hit.attackData.GetAttackType();
    if Equals(kind, gamedataAttackType.Explosion) || Equals(kind, gamedataAttackType.PressureWave) {
      flags += 1;
    } else if AttackData.IsMelee(kind) {
      flags += 2;
    }
    // A tyre our shot popped on the copy: the owner's to pop.
    let tyre = -1;
    let wheeled = vehicle as WheeledObject;
    if IsDefined(wheeled) {
      let flat = wheeled.GetFlatTireIndex();
      let known = TandemWheels.DamageOf(named);
      if flat >= 0 && flat < 8 && (known.tyres & TandemWheelsSync.Bit(flat)) == 0 {
        tyre = flat;
        flags += 4;
      }
    }
    // A window our shot broke on the copy: the owner's to break.
    let said = TandemWheels.DamageOf(named);
    let window = TandemWheelsSync.WindowShot(vehicle, hit, said.windows);
    if window >= 0 {
      flags += 8;
    }
    let damage = hit.attackComputed.GetTotalAttackValue(gamedataStatPoolType.Health);
    if TandemWheels.IsStreet(named) {
      // Its damage goes as TrafficHit (Traffic.reds); only the tyre and
      // the window here.
      if tyre < 0 && window < 0 {
        return;
      }
      damage = 0.0;
    } else if damage <= 0.0 && tyre < 0 && window < 0 {
      return;
    }
    TandemWheels.SendHit(named, damage, flags, tyre, window, hit.hitPosition, hit.hitDirection);
    this.m_hitsSent += 1;
  }

  // An NPC's shot that struck a player's car here: 0 nothing to count, 1
  // dealt to our car, 2 told to its driver's game (combat::NpcShotOnCar:
  // each shot once, on one game). The damage pipeline: it only reads.
  public func NpcShotOn(vehicle: ref<VehicleObject>, hit: ref<gameHitEvent>, system: ref<TandemSystem>, shots: ref<TandemShots>) -> Int32 {
    let shooter = hit.attackData.GetInstigator() as NPCPuppet;
    if !IsDefined(shooter) || !IsDefined(shots) || !AttackData.IsRangedOrDirect(hit.attackData.GetAttackType()) {
      return 0;
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u || TandemWheels.IsStreet(named) {
      return 0;
    }
    // (Nobody's, a partner's puppet's among them: 0, and the rule counts
    // nothing: that V's own game tells its hits.)
    let runs = system.NpcRunBy(shooter.GetEntityID());
    let ours = runs == this.m_you;
    return TandemCombatRules.NpcShotOnCar(runs, TandemWheels.OwnerOf(named), this.m_you, !ours && shots.IsSimulatedHit(hit), ours && shots.HandedAway(hit));
  }

  // The owner: another player's game hit one of our vehicles.
  private func OnHit(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    let body = this.BodyOf(event.vehicle, system);
    if !IsDefined(body) || TandemWheels.OwnerOf(event.vehicle) != this.m_you {
      return;
    }
    if !TandemWheels.IsStreet(event.vehicle) && body.IsDestroyed() {
      return;
    }
    let by = system.PuppetOf(event.player);
    if event.amount > 0.0 && !TandemWheels.IsStreet(event.vehicle) {
      GameInstance.GetStatPoolsSystem(this.m_game).RequestChangingStatPoolValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatPoolType.Health, -event.amount, by, false, false);
    }
    let wheeled = body as WheeledObject;
    // (a tyre the wire may name and our car does not have is no tyre:
    // VehicleHit.tyre is a byte, the bits are eight)
    if (event.a & 4) != 0 && event.b >= 0 && event.b < 8 && IsDefined(wheeled) {
      wheeled.ToggleBrokenTire(Cast<Uint32>(event.b), true);
      if TandemWheels.IsStreet(event.vehicle) {
        let known = TandemWheels.DamageOf(event.vehicle);
        TandemWheels.SendDamage(event.vehicle, body.GetRecordID(), 1.0, 0, known.tyres | TandemWheelsSync.Bit(event.b), TandemWheelsSync.Windows(body), 0u);
      }
    }
    // (a window the wire may name past the six is none)
    if (event.a & 8) != 0 && event.c >= 0 && event.c < 6 {
      let panes = TandemWheelsSync.BreakWindow(body, event.c);
      if TandemWheels.IsStreet(event.vehicle) && panes > 0 {
        let seen = TandemWheels.DamageOf(event.vehicle);
        TandemWheels.SendDamage(event.vehicle, body.GetRecordID(), 1.0, 0, seen.tyres, seen.windows | TandemWheelsSync.Bit(event.c), 0u);
      }
    }
    this.m_hitsTaken += 1;
    this.m_dirty = true;
    TandemNative.Log(s"wheels: player \(event.player) hit vehicle \(event.vehicle) for \(event.amount) (flags \(event.a), tyre \(event.b), window \(event.c))");
  }

  // A hit whose cause is another game's: a copy of a player's car running
  // into something here, or a remote player's puppet firing from a vehicle
  // (a copy's guns). That player's game decides it (its car, its V); here
  // it does nothing to our world. Not the hits our game makes in a remote
  // player's name on purpose: a guest's strike the host applies from its
  // puppet (Outcomes.reds), a forwarded hit. Nor what hits our own V: that
  // is our game's, a partner's car copy running over our V on foot too
  // (vanilla's PlayerPuppet.OnCarHitPlayer, its knock and its damage,
  // whatever the friendly fire rule; the car's driver's game sends none of
  // it: TandemOutcomes.HurtsPartner).
  public static func CausedElsewhere(game: GameInstance, hit: ref<gameHitEvent>) -> Bool {
    if !IsDefined(hit) || !IsDefined(hit.target) || hit.target.IsPlayer() {
      return false;
    }
    let system = TandemSystem.Of(game);
    if !IsDefined(system) || system.You() == 0u || system.IsForwardedHit(hit) {
      return false;
    }
    let outcomes = TandemOutcomes.Of(game);
    if IsDefined(outcomes) && outcomes.IsStrike(hit) {
      return false;
    }
    // Not a vehicle's explosion: every game blows up its own copy, each
    // hurting its own NPCs, and none reports it (TandemCombat.EveryCopy).
    // Since #761 a street proxy is a copy too, and its blast hurt nobody
    // here nor anywhere else (the owner's own blast reached our NPCs' proxies
    // only, unreported).
    let source = hit.attackData.GetSource();
    if IsDefined(source) && IsDefined(source as VehicleObject) && !TandemWheelsSync.CollisionOurs(game, system, source as VehicleObject) && !TandemCombat.IsVehicleExplosion(hit) {
      return true;
    }
    // Our vehicle's guns, fired for a remote gunner: its game decides.
    let wheels = TandemWheelsSync.Of(game);
    let weapon = hit.attackData.GetWeapon();
    // (A shot carries its weapon; a collision of that vehicle does not.)
    if IsDefined(wheels) && IsDefined(weapon) && (wheels.GunnerFired(source) || wheels.GunnerFired(hit.attackData.GetInstigator()) || wheels.GunnerFired(weapon.GetOwner())) {
      return true;
    }
    let by = hit.attackData.GetInstigator();
    return IsDefined(by) && system.PlayerOfPuppet(by.GetEntityID()) != 0u && TandemCombat.PuppetPlayer(game, hit.target) == 0u && VehicleComponent.IsMountedToVehicle(game, by);
  }

  // What `vehicle` runs into is our game's to decide: its driver's game
  // decides (vehiclecombat::CollisionOurs). A partner's car our V drives by
  // its owner's word is ours; our own car a partner drives is theirs. (A
  // copy's were all dropped, the one our V drove too: a borrowed car ran
  // nobody over on any game unless its owner stood near.) A copy of a
  // world vehicle another game runs is a copy too: what it runs into but a
  // V (whose game decides from the copy, traffic.md) is its owner's game's,
  // which reports a hit on an NPC of ours as a vehicle's strike (combat.md,
  // "Hits between NPCs"). Reads only.
  public static func CollisionOurs(game: GameInstance, system: ref<TandemSystem>, vehicle: ref<VehicleObject>) -> Bool {
    let id = vehicle.GetEntityID();
    let driver = VehicleComponent.GetDriverMounted(game, id);
    let traffic = TandemTraffic.Of(game);
    let copy = system.LastCarOwnerOf(id) != 0u || (IsDefined(traffic) && traffic.ProxyOfBody(id) != 0u);
    return TandemWheels.CollisionOurs(copy, IsDefined(driver) && driver.IsPlayer(), system.DrivenByOther(id, 0u));
  }

  // `vehicle` is a bike a partner's puppet rides, by its player's word: only
  // that player's game throws it off (its VehicleExit and its seat tell us).
  // Not one whose wheel our V took meanwhile (CollisionOurs). Reads only.
  public static func RiderElsewhere(vehicle: ref<VehicleObject>) -> Bool {
    if !IsDefined(vehicle) {
      return false;
    }
    let game = vehicle.GetGame();
    let system = TandemSystem.Of(game);
    return IsDefined(system) && system.You() != 0u && (system.DrivenByOther(vehicle.GetEntityID(), 0u) && !TandemWheelsSync.CollisionOurs(game, system, vehicle) || IsDefined(system.Traffic()) && system.Traffic().ProxyOfBody(vehicle.GetEntityID()) != 0u);
  }

  // job thread safe: a log line's counter (the hit queue's job: two hits at once may lose a count)
  public func Dropped() -> Void {
    this.m_dropped += 1;
  }

  // ---- collisions ----

  // A vehicle ran into `target` (GameObject.OnVehicleHit). False: drop it
  // (a copy's: its driver's game decides).
  public func VehicleHit(target: ref<GameObject>, evt: ref<gameVehicleHitEvent>, system: ref<TandemSystem>) -> Bool {
    if this.m_you == 0u || !IsDefined(target) || !IsDefined(evt) {
      return true;
    }
    let source = evt.attackData.GetSource() as VehicleObject;
    if !IsDefined(source) {
      return true;
    }
    let ours = TandemWheelsSync.CollisionOurs(this.m_game, system, source);
    if !ours && !target.IsPlayer() {
      this.m_dropped += 1;
      return false;
    }
    // Our car, the partner's our V drives, or a vehicle of our world ran
    // into another game's NPC (its proxy here): its physical half, the
    // strike its hit makes the damage (Combat.reds).
    let npc = system.NpcOfProxy(target.GetEntityID());
    if npc != 0u && ours {
      let relative = evt.vehicleVelocity - evt.preyVelocity;
      let puppet = target as ScriptedPuppet;
      let crowd = IsDefined(puppet) && (puppet.IsCrowd() || puppet.IsCivilian());
      let flags = TandemWheels.RamFlags(Vector4.Length(relative), crowd);
      TandemWheels.SendRam(npc, evt.vehicleVelocity, target.GetWorldPosition(), flags);
      this.m_rams += 1;
      // (debug: a line per hit, and our traffic's cars run into proxies too)
      TandemNative.LogDebug(s"wheels: our vehicle \(TandemNames.Of(source.GetRecordID())) ran into npc \(npc) at \(Vector4.Length(relative)) m/s (flags \(flags))");
    }
    return true;
  }

  // The NPC's owner (the session only hands it to the game that runs the
  // NPC): a player's car ran into our NPC on their screen.
  private func OnRam(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    let npc = GameInstance.FindEntityByID(this.m_game, system.NpcEntity(event.npc)) as ScriptedPuppet;
    if !IsDefined(npc) || npc.IsDead() {
      return;
    }
    if (event.a & 1) != 0 {
      let velocity = Vector4(event.dx, event.dy, event.dz, 0.0);
      let at = Vector4(event.x, event.y, event.z, 1.0);
      npc.QueueEvent(CreateForceRagdollEvent(n"tandem_ram"));
      // An NPC's mass, roughly, times the car's velocity.
      npc.QueueEvent(CreateRagdollApplyImpulseEvent(at, velocity * 70.0, 0.5));
    }
    TandemNative.Log(s"wheels: player \(event.player)'s car ran into npc \(event.npc) (flags \(event.a))");
  }

  // A hit two vehicles gave each other, or who rides in one: a vehicle's, no
  // weapon in it, no blast.
  public static func ByCollision(hit: ref<gameHitEvent>) -> Bool {
    let source = hit.attackData.GetSource() as VehicleObject;
    return TandemCombat.IsVehicleCollision(hit) || TandemCombat.IsPassengersCrash(hit) || IsDefined(source) && !IsDefined(hit.attackData.GetWeapon()) && !TandemCombat.IsVehicleExplosion(hit);
  }

  // Our car and another vehicle bumped (VehicleObject.OnVehicleBumpEvent).
  public func Bumped(vehicle: ref<VehicleObject>, other: ref<VehicleObject>, impact: Float, system: ref<TandemSystem>) -> Void {
    if this.m_you == 0u || !IsDefined(other) || !IsDefined(this.m_own) || impact <= 0.5 {
      return;
    }
    let mine = this.m_own;
    if mine != vehicle && mine != other {
      return;
    }
    let theirs = mine == vehicle ? other : vehicle;
    this.m_leanHit = theirs.GetEntityID();
    let player = system.LastCarOwnerOf(theirs.GetEntityID());
    if player == 0u {
      return; // a shared world vehicle's is Traffic.reds's
    }
    // (Each of the two cars says the contact: ours, how hard it was pushed.)
    if mine == vehicle {
      TandemWheels.NoteContact(player, impact);
    }
    // One that has its weight here is free from now on (Ramming).
    if system.Moves().HasWeight(theirs.GetEntityID()) {
      system.Moves().Touched(theirs.GetEntityID(), impact);
    }
    // One per contact, by player: its slot, else a free one (0), else the
    // first (more drivers than slots: a bump told once more).
    let i = ArrayFindFirst(this.m_bumpPlayers, player);
    if i >= 0 && this.m_now - this.m_bumpAt[i] < 0.4 {
      return;
    }
    if i < 0 {
      i = ArrayFindFirst(this.m_bumpPlayers, 0u);
      if i < 0 {
        i = 0;
      }
      if i >= ArraySize(this.m_bumpPlayers) {
        return;
      }
      this.m_bumpPlayers[i] = player;
    }
    this.m_bumpAt[i] = this.m_now;
    let way = theirs.GetWorldPosition() - mine.GetWorldPosition();
    way.Z = 0.0;
    let push = TandemBesideRules.Push(impact, system.Moves().OursBefore(mine.GetEntityID(), Vector4.Length(mine.GetLinearVelocity())), system.Moves().ToldOf(theirs.GetEntityID()));
    way = Vector4.Normalize(way) * push;
    TandemWheels.SendBump(player, way, theirs.GetWorldPosition());
    TandemNative.Log(s"wheels: our car pushed player \(player)'s car at \(push) m/s (the engine's figure: \(impact))");
  }

  // (game thread) Our car, at `speed`, hit a copy and the engine told no touch
  // (VehicleMoves.reds Ramming).
  public func HitUntold(body: EntityID, speed: Float) -> Void {
    this.m_leanHit = body;
    this.m_leanSpeed = speed;
  }

  // (debug) How far our car leans in the 1.5 s after it touched a vehicle, a
  // partner's copy, a street car or one of our own game's alike: a copy that is
  // no car to the engine makes ours climb it. Noted by Bumped (any thread: an
  // id), read each tick.
  private func Lean(system: ref<TandemSystem>) -> Void {
    if !IsDefined(this.m_own) {
      return;
    }
    let up = this.m_own.GetWorldUp();
    let lean = Rad2Deg(AcosF(ClampF(up.Z, -1.0, 1.0)));
    if !EntityID.IsDefined(this.m_leanOf) {
      if EntityID.IsDefined(this.m_leanHit) {
        this.m_leanOf = this.m_leanHit;
        this.m_leanFrom = this.m_now;
        this.m_leanMost = 0.0;
        this.m_leanLeft = 0.0;
      } else {
        this.m_leanBefore = lean;
        this.m_leanSpeed = Vector4.Length(this.m_own.GetLinearVelocity());
        return;
      }
    }
    this.m_leanHit = EntityID.FromHash(0ul);
    this.m_leanMost = MaxF(this.m_leanMost, lean);
    if this.m_now - this.m_leanFrom <= 0.1 {
      this.m_leanLeft = Vector4.Length(this.m_own.GetLinearVelocity());
    }
    if this.m_now - this.m_leanFrom < 1.5 && this.m_now >= this.m_leanFrom {
      return;
    }
    let player = system.LastCarOwnerOf(this.m_leanOf);
    let traffic = system.Traffic();
    let whose = player != 0u ? s"player \(player)'s" : (IsDefined(traffic) && traffic.ProxyOfBody(this.m_leanOf) != 0u ? "another game's street car" : "a car of our game");
    TandemNative.LogDebug(s"wheels: our car leaned \(this.m_leanMost) degrees at most in 1.5 s after it touched \(whose), at \(this.m_leanSpeed) m/s, \(this.m_leanBefore) before; \(this.m_leanLeft) m/s left 0.1 s after");
    this.m_leanOf = EntityID.FromHash(0ul);
  }

  // Pushes the others' cars gave ours that our game did not feel itself.
  private func Pushes() -> Void {
    for push in TandemWheels.TakePushes() {
      if IsDefined(this.m_own) && !this.m_own.IsDestroyed() {
        let car = this.m_own;
        let impulse = new PhysicalImpulseEvent();
        impulse.radius = 1.0;
        let at = car.GetWorldPosition();
        impulse.worldPosition.X = at.X;
        impulse.worldPosition.Y = at.Y;
        impulse.worldPosition.Z = at.Z + 0.5;
        let mass = car.GetTotalMass();
        impulse.worldImpulse.X = push.dx * mass;
        impulse.worldImpulse.Y = push.dy * mass;
        impulse.worldImpulse.Z = push.dz * mass;
        car.PhysicsWakeUp();
        car.QueueEvent(impulse);
        this.m_pushes += 1;
        TandemNative.Log(s"wheels: player \(push.player)'s car pushed ours");
      }
    }
  }

  // ---- leaving the hard way ----

  // The game ran one of the hard exits for our V (Speed-, Collision-,
  // Death- or another ImmediateExitWithForce state).
  public func OurExit(vehicle: ref<VehicleObject>, speed: Bool, collision: Bool, death: Bool, forced: Bool) -> Void {
    let system = TandemSystem.Of(this.m_game);
    let player = GetPlayer(this.m_game);
    if this.m_you == 0u || !IsDefined(vehicle) || !IsDefined(system) || !IsDefined(player) {
      return;
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u {
      return;
    }
    let bike = IsDefined(vehicle as BikeObject);
    let kind = TandemWheels.ExitKindOf(speed, collision, death, forced, bike, vehicle.IsDestroyed());
    this.Exited(vehicle, named, kind, VehicleComponent.IsDriver(this.m_game, player));
  }

  // Our V got out of the car it drove by a plain exit (SendSeat, its seat
  // gone): said as one, so that a car still rolling rolls on.
  public func PlainExit(system: ref<TandemSystem>) -> Void {
    let vehicle = this.m_drove;
    this.m_drove = null;
    if this.m_exitSaid || this.m_you == 0u || !IsDefined(vehicle) || !IsDefined(system) {
      return;
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u {
      return;
    }
    this.Exited(vehicle, named, 0, true);
  }

  private func Exited(vehicle: ref<VehicleObject>, named: Uint32, kind: Int32, driver: Bool) -> Void {
    this.m_exitSaid = true;
    let velocity = vehicle.GetLinearVelocity();
    // A player's car we drove rolls on as ours, our own or a partner's lent
    // to us (our game simulates it; until 2026-12-24 a lent one, and any
    // car left by a plain exit, was parked at once on the others' games:
    // 45 m short of where it rolled on, 2026-12-23); a street car is the
    // street's.
    let rolls = !TandemWheels.IsStreet(named) && TandemWheels.Rolls(kind, Vector4.Length(velocity), driver);
    let flags = (rolls ? 1 : 0) + (driver ? 2 : 0);
    TandemWheels.SendExit(named, kind, flags, velocity);
    if rolls {
      this.m_rolling = vehicle;
      this.m_rollingSince = this.m_now;
    }
    TandemNative.Log(s"wheels: our V left vehicle \(named) \(kind == 0 ? "by a plain exit" : "the hard way") (kind \(kind), \(Vector4.Length(velocity)) m/s\(rolls ? ", it rolls on" : ""))");
  }

  // The car our V drives now: kept for its plain exit (PlainExit); a car
  // got into (or a new driver's seat) starts a new exit to say.
  private func Drove() -> Void {
    let player = GetPlayer(this.m_game);
    let car: wref<VehicleObject>;
    if !IsDefined(player) || !VehicleComponent.GetVehicle(this.m_game, player, car) || !IsDefined(car) {
      return;
    }
    // Moved to another seat: no plain exit of a driver to say any more, and
    // the wheel taken again later is a new exit to say.
    if !VehicleComponent.IsDriver(this.m_game, player) {
      this.m_drove = null;
      return;
    }
    if !IsDefined(this.m_drove) || this.m_drove.GetEntityID() != car.GetEntityID() {
      this.m_exitSaid = false;
    }
    this.m_drove = car;
  }

  // Our car rolls on after we left it: we keep saying where it is.
  private func Roll(system: ref<TandemSystem>) -> Void {
    if !IsDefined(this.m_rolling) {
      return;
    }
    let player = GetPlayer(this.m_game);
    let car = this.m_rolling;
    let mounted: wref<VehicleObject>;
    let speed = Vector4.Length(car.GetLinearVelocity());
    let inVehicle = IsDefined(player) && VehicleComponent.GetVehicle(this.m_game, player, mounted);
    let taken = IsDefined(system) && system.DrivenByOther(car.GetEntityID(), this.m_you);
    let ends = TandemWheelsSync.RollEnds(inVehicle, taken, !IsDefined(player), this.m_now - this.m_rollingSince, speed);
    if ends == 1 {
      this.m_rolling = null;
      TandemNative.Log(s"wheels: our car's roll ended: \(inVehicle ? "our V is in a vehicle again" : "another player took its wheel")");
      return;
    }
    if ends == 2 {
      TandemNative.SendVehicle(car.GetWorldPosition(), car.GetWorldOrientation(), Vector4(0.0, 0.0, 0.0, 0.0));
      this.m_rolling = null;
      TandemNative.Log("wheels: our car rolled to a stop");
      return;
    }
    let exact = TandemClock.RealSeconds(this.m_game);
    if TandemClock.Between(this.m_lastRoll, exact) >= 0.0333 {
      this.m_lastRoll = exact;
      TandemNative.SendVehicle(car.GetWorldPosition(), car.GetWorldOrientation(), TandemClock.RealVelocity(this.m_game, car.GetLinearVelocity()));
    }
  }

  // How our car's roll goes on (0), ends with no last state (1: our V in a
  // vehicle again, whose seat starts the player's one stream; another
  // player at its wheel, whose stream moves it now), or ends with a last
  // state at rest (2: slow, its 30 s over, our V gone).
  public static func RollEnds(inVehicle: Bool, taken: Bool, gone: Bool, elapsed: Float, speed: Float) -> Int32 {
    if inVehicle || taken {
      return 1;
    }
    if gone || elapsed > TandemWheels.RollSeconds() || speed < TandemWheels.RestSpeed() {
      return 2;
    }
    return 0;
  }

  private func OnExit(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    // Its puppet leaves its seat at once when its Seat follows: the bail
    // roll, the throw are its player's body (TandemSeats.Reseat). A plain
    // exit (kind 0, said for a car that rolls on) plays its own way out.
    if event.a != 0 {
      for puppet in system.m_puppets {
        if puppet.player == event.player {
          puppet.hardExitAt = system.Now();
        }
      }
    }
    TandemPillion.RiderOff(this, system, event.player, event.a, Vector4(event.dx, event.dy, event.dz, 0.0));
    if (event.b & 1) == 0 {
      return;
    }
    // The car it names: its own, or a partner's it drove (on that partner's
    // game, the partner's own car); else its last copy here.
    let named = this.BodyOf(event.vehicle, system);
    let body = IsDefined(named) ? named.GetEntityID() : system.LastCarOf(event.player);
    if !EntityID.IsDefined(body) {
      return;
    }
    let roller = new TandemWheelsRoller();
    roller.player = event.player;
    roller.body = body;
    roller.since = this.m_now;
    roller.seatChanges = TandemNative.RemoteSeatChanges(event.player);
    // (Its stream moves one car: the last it left, whatever it left before.)
    let i = ArraySize(this.m_rollers) - 1;
    while i >= 0 {
      if this.m_rollers[i].player == event.player {
        ArrayErase(this.m_rollers, i);
      }
      i -= 1;
    }
    ArrayPush(this.m_rollers, roller);
    TandemNative.Log(s"wheels: player \(event.player)'s car rolls on with nobody at the wheel");
  }

  private func FollowRollers(system: ref<TandemSystem>) -> Void {
    if ArraySize(this.m_rollers) == 0 {
      return;
    }
    let kept: array<ref<TandemWheelsRoller>>;
    for roller in this.m_rollers {
      let body = TandemTraffic.Body(this.m_game, roller.body);
      if this.RollerGoesOn(roller, body, system) {
        TandemVehicles.Follow(this.m_game, body, roller.player);
        ArrayPush(kept, roller);
      }
    }
    this.m_rollers = kept;
  }

  // A car its driver left rolling, followed on: its body here (not streamed
  // out), its time not over, not at rest once its first half second is (its
  // newest state at rest, RemoteVehicleSpeed: the copy stands in a silence
  // while the car rolls; and the copy too, its last centimetres to the
  // state's place), its driver still in the session and on foot (a
  // seat in a car said since it got out, this one or another: its one
  // stream is that car's; its own seat is still the car until the tick's
  // seats are read, after the wheels), and nobody else at its wheel, our V
  // or a partner (whose own stream moves it).
  // script logic: each clause is a read of the scene this tick (the body,
  // the stream, the seats, the session) with no rule of its own to share;
  // its cases are tested in tests/scripts/Rolls.reds
  public func RollerGoesOn(roller: ref<TandemWheelsRoller>, body: ref<GameObject>, system: ref<TandemSystem>) -> Bool {
    if !IsDefined(body) || this.m_now - roller.since >= TandemWheels.RollSeconds() {
      return false;
    }
    let vehicle = body as VehicleObject;
    let copyStands = !IsDefined(vehicle) || Vector4.Length(vehicle.GetLinearVelocity()) < TandemWheels.RestSpeed();
    if this.m_now - roller.since > 0.5 && TandemNative.RemoteVehicleSpeed(roller.player) < TandemWheels.RestSpeed() && copyStands {
      return false;
    }
    let seated = TDBID.IsValid(TandemNative.RemoteSeatVehicle(roller.player)) && TandemNative.RemoteSeatChanges(roller.player) != roller.seatChanges;
    let me = GetPlayer(this.m_game);
    let ours = IsDefined(me) && IsDefined(vehicle) && VehicleComponent.IsMountedToProvidedVehicle(this.m_game, me.GetEntityID(), vehicle) && VehicleComponent.IsDriver(this.m_game, me);
    return !ours && !seated && IsDefined(system.PuppetOf(roller.player)) && !system.DrivenByOther(roller.body, roller.player);
  }

  // ---- weapons in a vehicle ----

  // (test query weapons) our V's mode as we last said it.
  public func SentMode() -> Int32 {
    return this.m_sentMode;
  }

  // (test) 3 s after `wheels draw`: where the draw stands, what vanilla's
  // seat draw reads (DriveDecisions.ToDriverCombatFirearms,
  // EmptyHandsEvents.OnUpdate, TemporaryUnequipDecisions), whether a
  // mode followed or not.
  private func DrawSaid() -> Void {
    if this.m_drawAt <= 0.0 || this.m_now - this.m_drawAt < 3.0 {
      return;
    }
    this.m_drawAt = 0.0;
    let me = GetPlayer(this.m_game);
    let ride: wref<VehicleObject>;
    if IsDefined(me) && VehicleComponent.GetVehicle(this.m_game, me, ride) && IsDefined(ride) {
      TandemNative.Log(s"wheels: draw 3 s on (mode \(this.m_sentMode)): \(this.DrawState(me, ride))");
    }
  }

  // Our V's state machine as a seat's draw reads it: gamePSMVehicle (1
  // driving, 2 combat, 6 driver combat), high level and scene tier (driver
  // combat only at 1 or less), upper body (4 temporary unequip, 5 forced
  // empty hands), locomotion detailed, vitals, takedown, a device, a
  // remote-controlled vehicle, a grab's workspot, whether the record
  // allows combat, and what the right hand holds.
  private func DrawState(me: ref<PlayerPuppet>, ride: ref<VehicleObject>) -> String {
    let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(me.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    if !IsDefined(psm) {
      return "no state machine blackboard";
    }
    let defs = GetAllBlackboardDefs().PlayerStateMachine;
    let held = GameInstance.GetTransactionSystem(this.m_game).GetItemInSlot(me, t"AttachmentSlots.WeaponRight");
    let hand = IsDefined(held) ? TandemNames.Of(ItemID.GetTDBID(held.GetItemID())) : "nothing";
    let remote = EntityID.IsDefined(psm.GetEntityID(defs.EntityIDVehicleRemoteControlled));
    let device = psm.GetBool(defs.IsInteractingWithDevice) || psm.GetBool(defs.IsControllingDevice) || psm.GetBool(defs.IsUIZoomDevice);
    return s"psm vehicle \(psm.GetInt(defs.Vehicle)), high level \(psm.GetInt(defs.HighLevel)), scene tier \(psm.GetInt(defs.SceneTier)), upper body \(psm.GetInt(defs.UpperBody)), locomotion \(psm.GetInt(defs.Locomotion))/\(psm.GetInt(defs.LocomotionDetailed)), vitals \(psm.GetInt(defs.Vitals)), takedown \(psm.GetInt(defs.Takedown)), combat \(psm.GetInt(defs.Combat)), device \(device), remote vehicle \(remote), grab workspot \(me.HasWorkspotTag(n"Grab")), record allows combat \(VehicleComponent.GetVehicleAllowsCombat(this.m_game, ride)), right hand \(hand)";
  }

  private func SampleCombat(system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let mode = 0;
    let named = 0u;
    let weaponId = TDBID.None();
    let car: wref<VehicleObject>;
    if VehicleComponent.GetVehicle(this.m_game, player, car) && IsDefined(car) {
      named = this.RefOf(car, system);
      let psm = GameInstance.GetBlackboardSystem(this.m_game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
      let state = IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle) : 0;
      // gamePSMVehicle: Combat 2 (a passenger, or a gunner seat), Turret 5, DriverCombat 6.
      if state == 6 {
        mode = this.m_now - this.m_mountedAt < 3.0 ? 3 : 1;
      } else if state == 5 || (state == 2 && this.m_gunnerOf != 0u) {
        mode = 4;
      } else if state == 2 {
        mode = 2;
      }
      let weapon = GameObject.GetActiveWeapon(player);
      if IsDefined(weapon) {
        weaponId = ItemID.GetTDBID(weapon.GetItemID());
      }
    }
    if mode == this.m_sentMode && named == this.m_sentModeVehicle && weaponId == this.m_sentWeapon {
      return;
    }
    this.m_sentMode = mode;
    this.m_sentModeVehicle = named;
    this.m_sentWeapon = weaponId;
    TandemWheels.SendCombat(mode, named, weaponId);
    TandemNative.Log(s"wheels: our weapons in vehicle \(named): mode \(mode) (\(TandemNames.Of(weaponId)))");
  }

  // A vehicle's own weapon fired (VehicleComponent.OnWeaponShootEvent): ours
  // to say when we fire it, from our car or from a gunner seat we hold.
  public func Fired(vehicle: ref<VehicleObject>, weapon: TweakDBID, slot: TweakDBID) -> Void {
    let system = TandemSystem.Of(this.m_game);
    let player = GetPlayer(this.m_game);
    if this.m_you == 0u || !IsDefined(vehicle) || !IsDefined(system) || !IsDefined(player) {
      return;
    }
    if !VehicleComponent.IsMountedToProvidedVehicle(this.m_game, player.GetEntityID(), vehicle) {
      return; // someone else's shot (a copy's, played here)
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u {
      return;
    }
    if named == TandemWheels.CarOf(this.m_you) {
      this.m_mountedAt = this.m_now;
    } else if TandemWheels.GunnerOf(named) != this.m_you {
      return;
    }
    let camera = GameInstance.GetCameraSystem(this.m_game);
    let target = vehicle.GetWorldPosition() + camera.GetActiveCameraForward() * 50.0;
    TandemWheels.SendFire(named, weapon, slot, target);
  }

  private func OnFire(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    let body = this.BodyOf(event.vehicle, system);
    if !IsDefined(body) || (event.x == 0.0 && event.y == 0.0 && event.z == 0.0) {
      return;
    }
    let target = Vector4(event.x, event.y, event.z, 1.0);
    if TandemWheels.OwnerOf(event.vehicle) == this.m_you {
      // Our own vehicle, fired by the remote gunner who holds its seat: our
      // real guns fire where that gunner aimed, so we and everyone else see
      // and hear the vehicle fire. What they hit is the gunner's game's to
      // decide: dropped here (GunnerFired, CausedElsewhere).
      if TandemWheels.GunnerOf(event.vehicle) != event.player || event.player == this.m_you {
        return;
      }
      this.NoteGunnerFired(body);
      this.Fires(body, target);
      this.m_turretShots += 1;
      if this.m_turretShots == 1 || this.m_turretShots % 10 == 0 {
        TandemNative.Log(s"wheels: our vehicle \(event.vehicle) fires for its gunner, player \(event.player) (\(this.m_turretShots) shot(s), armed \(body.IsArmedVehicle()))");
      }
      return;
    }
    // A copy's shot: cosmetic here (CausedElsewhere drops what it hits).
    this.Fires(body, target);
  }

  private func Fires(body: ref<VehicleObject>, target: Vector4) -> Void {
    TandemWheelsSync.FireAt(body, target);
    let i = 0;
    while i < ArraySize(this.m_firedBodies) {
      if this.m_firedBodies[i] == body {
        this.m_firedAt[i] = this.m_now;
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_firedBodies, body);
    ArrayPush(this.m_firedAt, this.m_now);
  }

  // NPC combat off again on those that fired none for `after` seconds, or it
  // stayed on for good and the game went on running their weapons. Not our
  // vehicle while it aims for its gunner (StopGuns); one in a burst: later,
  // or never at the session's end (`after` below 0), as StopGuns.
  private func RestGuns(after: Float) -> Void {
    let i = ArraySize(this.m_firedBodies) - 1;
    while i >= 0 {
      let body = this.m_firedBodies[i];
      let bursts = IsDefined(body) && body.IsNPCShooting();
      if after < 0.0 || !IsDefined(body) || (!bursts && this.m_now - this.m_firedAt[i] >= after) {
        if IsDefined(body) && !bursts && body != this.m_gunsAimed {
          body.EnableNPCCombat(false);
        }
        ArrayErase(this.m_firedBodies, i);
        ArrayErase(this.m_firedAt, i);
      }
      i -= 1;
    }
  }

  // A vehicle's own guns at a point, the way vanilla's armed cars fire at
  // their target (AISubActionShootFromCar: NPC combat on, then NPCShoot,
  // final.reds:451963). Without the first, NPCShoot may do nothing.
  public static func FireAt(body: ref<VehicleObject>, target: Vector4) -> Void {
    if !body.IsNPCShooting() {
      body.EnableNPCCombat(true);
    }
    body.NPCShoot(target, 1u);
  }

  private func NoteGunnerFired(body: ref<VehicleObject>) -> Void {
    let id = body.GetEntityID();
    let i = ArrayFindFirst(this.m_gunnerFiredBody, id);
    if i < 0 {
      ArrayPush(this.m_gunnerFiredBody, id);
      ArrayPush(this.m_gunnerFiredAt, this.m_now);
    } else {
      this.m_gunnerFiredAt[i] = this.m_now;
    }
  }

  // Our vehicle's guns fired for a remote gunner within the last 3 s: what
  // they hit is that gunner's game's (it fired the real shot on its copy).
  public func GunnerFired(source: ref<GameObject>) -> Bool {
    if !IsDefined(source) {
      return false;
    }
    let i = ArrayFindFirst(this.m_gunnerFiredBody, source.GetEntityID());
    return i >= 0 && this.m_now - this.m_gunnerFiredAt[i] < 3.0;
  }

  // Ten times a second: our vehicle whose gunner seat a remote player holds.
  // Its own guns turn to that gunner's aim between shots, as they turn to
  // its driver's camera: the engine's aim point is the gunner's at each of
  // its updates (TandemWheels.AimGuns, research vehicles.md §13.407). NPC
  // combat on runs its weapons with nobody at the wheel (a parked car).
  private func Turret(system: ref<TandemSystem>) -> Void {
    if this.m_now - this.m_lastTurret < 0.1 {
      return;
    }
    this.m_lastTurret = this.m_now;
    let own = this.m_own;
    let named = TandemWheels.CarOf(this.m_you);
    let gunner = TandemWheels.GunnerOf(named);
    let aim = TandemWheels.AimOf(named);
    if !IsDefined(own) || gunner == 0u || gunner == this.m_you || aim.W == 0.0 {
      this.StopGuns();
      return;
    }
    if this.m_gunsAimed != own {
      this.StopGuns();
      own.EnableNPCCombat(true);
      this.m_gunsAimed = own;
      this.m_gunAimsMoved = this.m_now;
      this.m_gunsSlotted = false;
      this.m_gunsIdleSaid = false;
      TandemNative.Log(s"wheels: our vehicle \(named) aims its guns for its gunner, player \(gunner)");
    }
    let point = TandemWheelsSync.AimPoint(own, aim.X, aim.Y);
    TandemWheels.AimGuns(own, point.X, point.Y, point.Z);
    this.WatchGuns(own, named);
  }

  // Our guns' turns for a remote gunner: none for 3 s once its weapons are
  // in their slots, or its weapons still not slotted 15 s after its gunner
  // began to aim, and the gunner's aim is not shown here (its shots neither,
  // while no weapon is in its slot). The weapons are slotted in the first
  // seconds a gunner sits: measured from then, the guns turned at once
  // (gunner-turret, 2026-12-21). A car with no mounted guns has none to
  // turn (its record's weapons are not mounted: the Caliburn, research
  // vehicles.md §13.407).
  private func WatchGuns(own: ref<VehicleObject>, named: Uint32) -> Void {
    let record = own.GetRecord();
    if !TandemGarage.MountsWeapons(record) {
      return;
    }
    let aims = TandemWheels.GunAims();
    if aims != this.m_gunAimsSeen {
      this.m_gunAimsSeen = aims;
      this.m_gunAimsMoved = this.m_now;
      return;
    }
    let state = TandemWheels.GunsState(own);
    let slotted = (state & 1) != 0;
    if slotted && !this.m_gunsSlotted {
      this.m_gunAimsMoved = this.m_now;
    }
    this.m_gunsSlotted = slotted;
    let limit = slotted ? 3.0 : 15.0;
    if this.m_gunsIdleSaid || this.m_now - this.m_gunAimsMoved < limit {
      return;
    }
    this.m_gunsIdleSaid = true;
    let why = slotted ? "its guns did not turn for its gunner in 3 s since its weapons were in their slots" : "its weapons not in their slots 15 s after its gunner began to aim";
    TandemDegraded.Fallback("gunner guns idle", s"vehicle \(named): \(why) (a burst's shots pending \((state & 2) != 0), state \(state))");
  }

  // Our vehicle's guns back to its own aim, its NPC combat off unless it is
  // firing a burst.
  private func StopGuns() -> Void {
    let body = this.m_gunsAimed;
    this.m_gunsAimed = null;
    if !IsDefined(body) {
      return;
    }
    TandemWheels.StopAim(body);
    if !body.IsNPCShooting() {
      body.EnableNPCCombat(false);
    }
  }

  // A gunner's aim (yaw and pitch from the vehicle's forward, radians, left
  // and up positive: GunnerAim) as a point 50 m out in the world.
  public static func AimPoint(body: ref<VehicleObject>, yaw: Float, pitch: Float) -> Vector4 {
    let forward = body.GetWorldForward();
    let right = body.GetWorldRight();
    let up = body.GetWorldUp();
    let flat = forward * CosF(yaw) - right * SinF(yaw);
    let way = flat * CosF(pitch) + up * SinF(pitch);
    let point = body.GetWorldPosition() + way * 50.0;
    point.W = 1.0;
    return point;
  }

  // ---- the gunner seat ----

  // Our V took (or left) the gunner seat of a vehicle (GunnerEvents).
  public func Gunner(vehicle: ref<VehicleObject>, on: Bool) -> Void {
    let system = TandemSystem.Of(this.m_game);
    let player = GetPlayer(this.m_game);
    if this.m_you == 0u || !IsDefined(vehicle) || !IsDefined(system) || !IsDefined(player) {
      return;
    }
    let named = this.RefOf(vehicle, system);
    if named == 0u || TandemWheels.OwnerOf(named) == this.m_you {
      return; // our own vehicle: our seat is ours
    }
    let slot = n"None";
    VehicleComponent.GetMountedSlotName(this.m_game, player, slot);
    if on {
      this.m_gunnerOf = named;
      this.m_gunnerSlot = slot;
      TandemWheels.AskGunner(named, slot, false);
      TandemNative.Log(s"wheels: our V takes the gun of vehicle \(named) (\(NameToString(slot))): asking its owner");
    } else if this.m_gunnerOf == named {
      this.m_gunnerOf = 0u;
      TandemWheels.AskGunner(named, slot, true);
      TandemNative.Log(s"wheels: our V leaves the gun of vehicle \(named)");
    }
  }

  private func OnGunner(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
    if event.vehicle == this.m_gunnerOf && event.player != this.m_you && event.player != 0u {
      // Someone else had it first: our V is out of that seat again.
      let player = GetPlayer(this.m_game);
      let body = this.BodyOf(event.vehicle, system);
      if IsDefined(player) && IsDefined(body) {
        TandemVehicles.Unseat(this.m_game, player, body.GetEntityID(), this.m_gunnerSlot);
      }
      this.m_gunnerOf = 0u;
      TandemNative.Log(s"wheels: player \(event.player) is on the gun of vehicle \(event.vehicle): our V is out of it");
      return;
    }
    TandemNative.Log(s"wheels: vehicle \(event.vehicle): gunner \(event.player)");
  }

  // Twenty times a second while we hold a gunner seat: where we aim,
  // relative to the vehicle.
  private func Aim() -> Void {
    let exact = TandemClock.RealSeconds(this.m_game);
    if this.m_gunnerOf == 0u || TandemClock.Between(this.m_lastAim, exact) < 0.05 || TandemWheels.GunnerOf(this.m_gunnerOf) != this.m_you {
      return;
    }
    this.m_lastAim = exact;
    let system = TandemSystem.Of(this.m_game);
    let body = this.BodyOf(this.m_gunnerOf, system);
    if !IsDefined(body) {
      return;
    }
    let look = GameInstance.GetCameraSystem(this.m_game).GetActiveCameraForward();
    let forward = body.GetWorldForward();
    let up = body.GetWorldUp();
    let yaw = Vector4.GetAngleDegAroundAxis(look, forward, up) * Pi() / 180.0;
    let pitch = AsinF(ClampF(Vector4.Dot(look, up), -1.0, 1.0));
    TandemWheels.SendAim(this.m_gunnerOf, yaw, pitch, this.m_now - this.m_mountedAt < 0.2);
  }

  // ---- chases ----

  // The vehicle's owner: one of our NPCs drives a vehicle we run after `target`
  // (InVehicleCombatDecorator.ChaseNewTarget), or stopped (null).
  // From an NPC's behaviour (job threads): its chase, for the tick
  // (TakeChase). `target` null: it chases nobody any more.
  public static func QueueChase(driver: ref<GameObject>, target: ref<GameObject>) -> Void {
    if !IsDefined(driver) {
      return;
    }
    let none = EntityID.FromHash(0ul);
    TandemStreaming.QueuePoint(TandemPointKind.Chase(), driver.GetEntityID(), IsDefined(target) ? target.GetEntityID() : none, IsDefined(target) ? n"target" : n"None", Vector4(0.0, 0.0, 0.0, 0.0), 0);
  }

  // The tick: a queued chase, on the bodies as they are now (one gone since
  // is no chase: a target gone is no "nobody").
  private func TakeChase(chase: TandemStreamedPoint) -> Void {
    let driver = GameInstance.FindEntityByID(this.m_game, chase.entity) as GameObject;
    let target: ref<GameObject>;
    if IsNameValid(chase.name) {
      target = GameInstance.FindEntityByID(this.m_game, chase.other) as GameObject;
      if !IsDefined(target) {
        return;
      }
    }
    this.Chases(driver, target);
  }

  public func Chases(driver: ref<GameObject>, target: ref<GameObject>) -> Void {
    let system = TandemSystem.Of(this.m_game);
    if this.m_you == 0u || !IsDefined(driver) || !IsDefined(system) {
      return;
    }
    let vehicle: wref<VehicleObject>;
    if !VehicleComponent.GetVehicle(this.m_game, driver, vehicle) || !IsDefined(vehicle) {
      return;
    }
    let traffic = system.Traffic();
    let id = IsDefined(traffic) ? traffic.IdOfBody(vehicle.GetEntityID()) : 0u;
    if id == 0u || !traffic.Mine(id) {
      return; // not shared (nobody else sees it), or another game's to say
    }
    let player = 0u;
    if IsDefined(target) {
      player = target.IsPlayer() ? this.m_you : system.PlayerOfPuppet(target.GetEntityID());
    }
    let i = ArrayFindFirst(this.m_chaseIds, id);
    if i >= 0 && this.m_chaseTargets[i] == player {
      return;
    }
    if i < 0 {
      ArrayPush(this.m_chaseIds, id);
      ArrayPush(this.m_chaseTargets, player);
    } else {
      this.m_chaseTargets[i] = player;
    }
    TandemWheels.SendChase(id, player, 3);
    TandemNative.Log(s"wheels: vehicle \(id) chases player \(player)");
  }

  private func OnChase(event: TandemWheelsEvent) -> Void {
    if event.player == this.m_you && !ArrayContains(this.m_chasedBy, event.vehicle) {
      ArrayPush(this.m_chasedBy, event.vehicle);
      TandemNative.Log(s"wheels: vehicle \(event.vehicle) chases our V");
    } else if event.player != this.m_you && ArrayContains(this.m_chasedBy, event.vehicle) {
      ArrayRemove(this.m_chasedBy, event.vehicle);
      TandemNative.Log(s"wheels: vehicle \(event.vehicle) no longer chases our V");
    }
  }

  // Another V's weapons in a vehicle (VehicleCombat), said on each change:
  // what its puppet in that seat does (pair-car-gunfight reads it).
  private func OnCombat(event: TandemWheelsEvent) -> Void {
    TandemNative.Log(s"wheels: player \(event.player)'s weapons in vehicle \(event.vehicle): mode \(event.a) (\(TandemNames.Of(event.item)))");
  }

  // ---- events ----

  private func TakeEvents(system: ref<TandemSystem>) -> Void {
    for event in TandemWheels.TakeEvents() {
      switch event.kind {
        case 1:
          this.OnDamage(event, system);
          break;
        case 2:
          this.OnHit(event, system);
          break;
        case 3:
          this.OnExit(event, system);
          break;
        case 4:
          this.OnCombat(event);
          break;
        case 5:
          this.OnFire(event, system);
          break;
        case 6:
          this.OnGunner(event, system);
          break;
        case 7:
          this.OnRam(event, system);
          break;
        case 8:
          this.OnChase(event);
          break;
        default:
          break;
      }
    }
  }
}

// ---- the game's hooks ----

// Our hit on a copy of a player's car, or a shared vehicle's tyre.
@wrapMethod(VehicleObject)
protected func DamagePipelineFinalized(evt: ref<gameHitEvent>) -> Void {
  TandemNative.HookRan(n"Wheels.VehicleObject.DamagePipelineFinalized");
  wrappedMethod(evt);
  let wheels = TandemWheelsSync.Of(this.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.OurHit(this, evt, TandemSystem.Of(this.GetGame()));
  }
}

// Our car and another player's (its copy here) touched.
@wrapMethod(VehicleObject)
protected cb func OnVehicleBumpEvent(evt: ref<VehicleBumpEvent>) -> Bool {
  TandemNative.HookRan(n"Wheels.VehicleObject.OnVehicleBumpEvent");
  let result = wrappedMethod(evt);
  let wheels = TandemWheelsSync.Of(this.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.Bumped(this, evt.hitVehicle, evt.impactVelocityChange, TandemSystem.Of(this.GetGame()));
  }
  return result;
}

// The game's knock-off of a bike's rider: a bump with a vehicle, a front tyre
// lost. To our game a partner's puppet is an NPC: past half the force its V
// would bear, it was ragdolled and taken out of its seat 0.4 s after its bike
// touched a car of our world, though it rode on in its own (2026-12-24;
// research vehicles.md §13.515). job thread safe: it only reads.
@wrapMethod(VehicleComponent)
public final func HandleBikeCollisionReaction(impactVelocityChange: Float, impactHitNormal: Vector4) -> Void {
  let vehicle = this.GetVehicle();
  if TandemWheelsSync.RiderElsewhere(vehicle) {
    TandemNative.LogDebug(s"wheels: a partner's bike \(TandemNames.Of(vehicle.GetRecordID())) hit something here at \(impactVelocityChange) m/s: its rider is its own game's to throw off");
    return;
  }
  wrappedMethod(impactVelocityChange, impactHitNormal);
}

// A vehicle ran into something: a copy's collision is its driver's game's;
// our car running into an NPC we do not own tells its owner.
@wrapMethod(GameObject)
protected cb func OnVehicleHit(evt: ref<gameVehicleHitEvent>) -> Bool {
  TandemNative.HookRan(n"Wheels.GameObject.OnVehicleHit");
  // One out of our V's way takes no hit of any car.
  if TandemVisibility.IsAway(this) {
    return false;
  }
  let wheels = TandemWheelsSync.Of(this.GetGame());
  if IsDefined(wheels) && wheels.InSession() && !wheels.VehicleHit(this, evt, TandemSystem.Of(this.GetGame())) {
    return false;
  }
  return wrappedMethod(evt);
}

// Nothing a copy of a player's car or a remote V's puppet causes here does
// anything to our world (CausedElsewhere).
@wrapMethod(DamageSystem)
private final func DealDamages(hitEvent: ref<gameHitEvent>) {
  let game = GetGameInstance();
  if TandemWheelsSync.CausedElsewhere(game, hitEvent) {
    let wheels = TandemWheelsSync.Of(game);
    if IsDefined(wheels) {
      wheels.Dropped();
    }
    return;
  }
  wrappedMethod(hitEvent);
}

// When our tick last set this vehicle's dents to its owner's (PutGrid; 0:
// never): its reports right after are that set's, not a dent.
@addField(VehicleComponent)
public let tandemPutAt: Float;

// A vehicle's dents and the parts it loses: queued for the tick (each
// vehicle's component, on its job thread; TandemWheelsSync.TakeDent).
@wrapMethod(VehicleComponent)
protected cb func OnGridDestruction(evt: ref<VehicleGridDestructionEvent>) -> Bool {
  let result = wrappedMethod(evt);
  let game = this.GetVehicle().GetGame();
  let wheels = TandemWheelsSync.Of(game);
  let since = EngineTime.ToFloat(GameInstance.GetEngineTime(game)) - this.tandemPutAt;
  let ours = this.tandemPutAt > 0.0 && since >= 0.0 && since < TandemWheelsSync.PutEcho();
  if IsDefined(wheels) && wheels.InSession() && !ours {
    let news = new TandemDentNews();
    news.vehicle = this.GetVehicle();
    news.part = n"None";
    let i = 0;
    while i < 16 {
      ArrayPush(news.cells, evt.state[i]);
      i += 1;
    }
    TandemStreaming.QueueObject(TandemObjectKind.Dent(), news, 0.0, 0.0);
  }
  return result;
}

@wrapMethod(VehicleComponent)
protected cb func OnVehicleOnPartDetached(evt: ref<VehicleOnPartDetachedEvent>) -> Bool {
  let result = wrappedMethod(evt);
  let wheels = TandemWheelsSync.Of(this.GetVehicle().GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    let news = new TandemDentNews();
    news.vehicle = this.GetVehicle();
    news.part = evt.partName;
    TandemStreaming.QueueObject(TandemObjectKind.Dent(), news, 0.0, 0.0);
  }
  return result;
}

// A vehicle's own weapon fired.
@wrapMethod(VehicleComponent)
protected cb func OnWeaponShootEvent(evt: ref<VehicleMountedWeaponShootEvent>) -> Bool {
  TandemNative.HookRan(n"Wheels.VehicleComponent.OnWeaponShootEvent");
  let result = wrappedMethod(evt);
  let wheels = TandemWheelsSync.Of(this.GetVehicle().GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.Fired(this.GetVehicle(), evt.weaponID, evt.slotID);
  }
  return result;
}

// Our V jumps out of a car on the move.
// job thread safe: our V's vehicle state machine, one at a time in V's update job; the
// tick, the only other writer of what it changes, never runs beside it (research
// engine/re.md §13.229)
@wrapMethod(SpeedExitingEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  let wheels = TandemWheelsSync.Of(scriptInterface.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.OurExit(scriptInterface.owner as VehicleObject, true, false, false, false);
  }
  wrappedMethod(stateContext, scriptInterface);
}

// Our V is thrown out by a crash, knocked off a bike, dies in the seat, or
// is blown out (CollisionExitingEvents and DeathExitingEvents run this too).
// job thread safe: our V's vehicle state machine, one at a time in V's update job; the
// tick, the only other writer of what it changes, never runs beside it (research
// engine/re.md §13.229)
@wrapMethod(ImmediateExitWithForceEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  let wheels = TandemWheelsSync.Of(scriptInterface.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    let collision = IsDefined(this as CollisionExitingEvents);
    let death = IsDefined(this as DeathExitingEvents);
    wheels.OurExit(scriptInterface.owner as VehicleObject, false, collision, death, !collision && !death);
  }
  wrappedMethod(stateContext, scriptInterface);
}

// Our V a passenger in a partner's car copy (§13.70). Vanilla takes the
// weapons of a V that sits beside the driver of a car "occupied by
// someone not friendly" (stateMachineInitData.occupiedByNonFriendly,
// read from each occupant's attitude when the door was used): in a copy
// those occupants are the partner's puppet and the NPCs it carries, which
// tandem makes friends of our V (Attitudes.reds) but which the game may
// still read otherwise for a moment. A copy of a partner's car whose
// occupants are only players' puppets gives our V its weapons back; every
// other check of passenger combat is the record's, the same as alone.
@wrapMethod(PassengerEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  if !this.noWeaponsRestrictionApplied {
    return;
  }
  let game = scriptInterface.GetGame();
  let system = TandemSystem.Of(game);
  let car = scriptInterface.owner as VehicleObject;
  if !IsDefined(system) || system.You() == 0u || !IsDefined(car) || system.CarOwnerOf(car.GetEntityID()) == 0u {
    return;
  }
  let passengers: array<wref<GameObject>>;
  VehicleComponent.GetAllPassengers(game, car.GetEntityID(), false, passengers);
  for passenger in passengers {
    if IsDefined(passenger) && !passenger.IsPlayer() && system.PlayerOfPuppet(passenger.GetEntityID()) == 0u {
      return; // someone else rides there: vanilla's call stands
    }
  }
  this.noWeaponsRestrictionApplied = false;
  // (The seat's own stack, as vanilla's: a quest's stays under it.)
  StatusEffectHelper.RemoveStatusEffect(scriptInterface.executionOwner, t"GameplayRestriction.NoWeapons", 1u);
  TandemNative.Log(s"wheels: our V beside player \(system.CarOwnerOf(car.GetEntityID()))'s puppet: weapons kept (a friend's car)");
}

// Our V on a vehicle's gun.
// job thread safe: our V's vehicle state machine, one at a time in V's update job; the
// tick, the only other writer of what it changes, never runs beside it (research
// engine/re.md §13.229)
@wrapMethod(GunnerEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let wheels = TandemWheelsSync.Of(scriptInterface.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.Gunner(scriptInterface.owner as VehicleObject, true);
  }
}

// job thread safe: our V's vehicle state machine, one at a time in V's update job; the
// tick, the only other writer of what it changes, never runs beside it (research
// engine/re.md §13.229)
@wrapMethod(GunnerEvents)
public final func OnExit(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  let wheels = TandemWheelsSync.Of(scriptInterface.GetGame());
  if IsDefined(wheels) && wheels.InSession() {
    wheels.Gunner(scriptInterface.owner as VehicleObject, false);
  }
  wrappedMethod(stateContext, scriptInterface);
}

// The vehicle's owner: a vehicle's NPCs drive after their combat target.
@wrapMethod(InVehicleCombatDecorator)
protected final func ChaseNewTarget(context: ScriptExecutionContext, newTarget: wref<GameObject>) -> Void {
  wrappedMethod(context, newTarget);
  let owner = ScriptExecutionContext.GetOwner(context);
  let wheels: ref<TandemWheelsSync> = IsDefined(owner) ? TandemWheelsSync.Of(owner.GetGame()) : null;
  if IsDefined(wheels) && wheels.InSession() && IsDefined(this.m_targetToChase) {
    TandemWheelsSync.QueueChase(owner, this.m_targetToChase);
  }
}

@wrapMethod(InVehicleCombatDecorator)
protected func Deactivate(context: ScriptExecutionContext) -> Void {
  let owner = ScriptExecutionContext.GetOwner(context);
  let wheels: ref<TandemWheelsSync> = IsDefined(owner) ? TandemWheelsSync.Of(owner.GetGame()) : null;
  let chasing = IsDefined(this.m_targetToChase);
  wrappedMethod(context);
  if IsDefined(wheels) && wheels.InSession() && chasing {
    TandemWheelsSync.QueueChase(owner, null);
  }
}

// A pane of a vehicle's glass broken: the engine's glass break turns the
// pane's component off (research vehicles.md §13.408); false while it is
// whole or the vehicle has no such component.
@addMethod(VehicleObject)
public func TandemPaneBroken(name: CName) -> Bool {
  let pane = this.FindComponentByName(name);
  return IsDefined(pane) && !pane.IsEnabled();
}
