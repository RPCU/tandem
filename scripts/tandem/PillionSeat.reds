// Riding on the back of a partner's bike (docs/architecture/vehicles.md, "On
// the back of a bike"). The game's bikes have one seat, their rider's: in a
// session, a bike a player rides is given a second one behind it, taken back
// at the session's end (memory only: nothing of it is in its record, its
// persistent state or a save), and the game's own prompt leads there while a
// partner sits on the bike. Rules: core `tandem/pillion.hpp`.

public abstract class TandemPillion {
  // The seat's name: one the game knows as a passenger's on the left (its
  // side, its camera, its exit), which no bike's record lists.
  public static func Slot() -> CName {
    return n"seat_back_left";
  }

  public static func RiderSlot() -> CName {
    return n"seat_front_left";
  }

  // This bike has the back seat now.
  public static func Has(vehicle: wref<VehicleObject>) -> Bool {
    return IsDefined(vehicle as BikeObject) && vehicle.HasOccupantSlot(TandemPillion.Slot());
  }

  // A bike's seats, where our back seat goes.
  private static func Seats(vehicle: wref<VehicleObject>) -> ref<IComponent> {
    let bike = vehicle as BikeObject;
    return IsDefined(bike) ? bike.TandemSeats() : null;
  }

  // Our V or a player's puppet: nobody else is ever put in the back seat.
  private static func IsPlayer(game: GameInstance, body: EntityID) -> Bool {
    let player = GetPlayer(game);
    let system = TandemSystem.Of(game);
    return (IsDefined(player) && player.GetEntityID() == body) || (IsDefined(system) && system.PlayerOfPuppet(body) != 0u);
  }

  // `slot` is a seat of this vehicle for `child`: one its record lists, or,
  // for a player, our back seat.
  public static func HasSeat(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, child: EntityID) -> Bool {
    return VehicleComponent.HasSlot(game, vehicle, slot) || (Equals(slot, TandemPillion.Slot()) && TandemPillion.IsPlayer(game, child) && TandemPillion.Give(TandemSystem.Of(game), vehicle));
  }

  // A passenger's seat asked of a bike: the one behind its rider, when the
  // bike has it free (none: not a bike, not a player, the rider's seat
  // asked, taken).
  public static func SeatFor(game: GameInstance, vehicle: ref<VehicleObject>, wanted: CName, child: EntityID) -> CName {
    let back = TandemPillion.Slot();
    let asked = IsNameValid(wanted) && !VehicleComponent.IsDriverSlot(wanted) && TandemPillion.Has(vehicle) && TandemPillion.IsPlayer(game, child);
    return asked && TandemVehicles.FreeFor(game, vehicle, back, child) ? back : n"None";
  }

  // ---- the seat given and taken back ----

  // Script tick, in a session: this bike has the back seat, given now when
  // it had not. False: not a bike we know, or it cannot (said once a bike).
  public static func Give(system: ref<TandemSystem>, vehicle: wref<VehicleObject>) -> Bool {
    if !IsDefined(system) || !system.InSession() || !IsDefined(vehicle as BikeObject) {
      return false;
    }
    if TandemPillion.Has(vehicle) {
      return true;
    }
    let id = vehicle.GetEntityID();
    if ArrayContains(system.m_pillionRefused, id) || !TandemNative.EngineOn("bike seat") || Equals(TandemNative.Setting("pillion"), "off") {
      return false;
    }
    let why = TandemPillion.Fit(vehicle);
    if NotEquals(why, "") {
      ArrayPush(system.m_pillionRefused, id);
      TandemNative.Log(s"pillion: \(TandemNames.Of(vehicle.GetRecordID())) left as the game made it: \(why)");
      return false;
    }
    if !ArrayContains(system.m_pillionBikes, id) {
      ArrayPush(system.m_pillionBikes, id);
    }
    TandemNative.Log(s"pillion: \(TandemNames.Of(vehicle.GetRecordID())) has a seat behind its rider");
    return true;
  }

  // The seat put on the bike itself; "", or why not.
  private static func Fit(vehicle: wref<VehicleObject>) -> String {
    let offset = TandemPillion.OffsetOf(vehicle);
    if offset.W == 0.0 {
      return "no room known behind its rider";
    }
    let seats = TandemPillion.Seats(vehicle);
    if !IsDefined(seats) {
      return "no seats component";
    }
    return TandemBody.GiveSeat(seats, TandemPillion.Slot(), TandemPillion.RiderSlot(), offset);
  }

  // Each tick of a session: the bikes players ride have the seat, whatever
  // was there before the session began; and nobody else is in one.
  // script logic: a walk over the bikes, no rule
  public static func DriveSeats(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let ridden: wref<VehicleObject>;
    let slot = n"None";
    let player = GetPlayer(game);
    if IsDefined(player) && VehicleComponent.GetVehicle(game, player, ridden) && VehicleComponent.GetMountedSlotName(game, player, slot) && Equals(slot, TandemPillion.RiderSlot()) {
      TandemPillion.Give(system, ridden);
    }
    let puppets = system.m_puppets;
    for puppet in puppets {
      if EntityID.IsDefined(puppet.seatedIn) && Equals(puppet.seatedSlot, TandemPillion.RiderSlot()) {
        TandemPillion.Give(system, GameInstance.FindEntityByID(game, puppet.seatedIn) as VehicleObject);
      }
    }
    let refused = ArraySize(system.m_pillionRefused) - 1;
    while refused >= 0 {
      if !IsDefined(GameInstance.FindEntityByID(game, system.m_pillionRefused[refused])) {
        ArrayErase(system.m_pillionRefused, refused);
      }
      refused -= 1;
    }
    let i = ArraySize(system.m_pillionBikes) - 1;
    while i >= 0 {
      let id = system.m_pillionBikes[i];
      if !IsDefined(GameInstance.FindEntityByID(game, id)) {
        ArrayErase(system.m_pillionBikes, i);
      } else {
        let who = TandemPillion.WhoSits(game, id);
        if EntityID.IsDefined(who) && who != system.m_pillionStranger && !TandemPillion.IsPlayer(game, who) {
          system.m_pillionStranger = who;
          TandemNative.Log("pillion: a body that is no player's sits behind a rider");
        }
      }
      i -= 1;
    }
  }

  private static func WhoSits(game: GameInstance, bike: EntityID) -> EntityID {
    let seat: MountingSlotId;
    seat.id = TandemPillion.Slot();
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), bike, seat);
    return info.childId;
  }

  // The bike the game's own again; false: not yet, asked again (0.2 s later,
  // ten times in all: then it keeps our seat, a fallback every scenario fails on).
  private static func Take(system: ref<TandemSystem>, bike: ref<VehicleObject>) -> Bool {
    let seats = TandemPillion.Seats(bike);
    let why = IsDefined(seats) ? TandemBody.TakeSeat(seats, TandemPillion.Slot()) : "no seats component";
    let name = TandemNames.Of(bike.GetRecordID());
    if Equals(why, "") {
      TandemNative.Log(s"pillion: \(name) is the game's own again");
      return true;
    }
    system.m_pillionTries += 1;
    if system.m_pillionTries < 10 {
      return false;
    }
    TandemDegraded.Fallback("bike seat kept", s"\(name): \(why)");
    return true;
  }

  // The session is over. In a world that stays: our V off the back of a
  // bike, and every bike the game's own again; one whose passenger is still
  // getting out, a moment later (TandemPillionBack).
  public static func TakeBack(system: ref<TandemSystem>, worldStays: Bool) -> Void {
    if !worldStays {
      ArrayClear(system.m_pillionBikes);
      ArrayClear(system.m_openDoors);
      return;
    }
    TandemPillion.ShutDoors(system);
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if TandemPillion.Behind(game, player) {
      TandemVehicles.PutOut(game, player);
      TandemNative.Log("pillion: the session is over: our V gets off");
    }
    let i = ArraySize(system.m_pillionBikes) - 1;
    while i >= 0 {
      let bike = GameInstance.FindEntityByID(game, system.m_pillionBikes[i]) as VehicleObject;
      if !IsDefined(bike) {
        ArrayErase(system.m_pillionBikes, i);
      } else if !EntityID.IsDefined(TandemPillion.WhoSits(game, bike.GetEntityID())) {
        if TandemPillion.Take(system, bike) {
          ArrayErase(system.m_pillionBikes, i);
        }
      }
      i -= 1;
    }
    if ArraySize(system.m_pillionBikes) > 0 {
      let again = new TandemPillionBack();
      again.system = system;
      GameInstance.GetDelaySystem(game).DelayCallback(again, 0.2, false);
    }
  }

  // A vehicle's free driver's seat `driver` in want of another: never a
  // bike's handlebars for the passenger behind its rider.
  public static func OrHandlebars(vehicle: ref<VehicleObject>, wanted: CName, driver: CName) -> CName {
    let may = TandemBody.MayTakeInstead(IsDefined(vehicle as BikeObject), true, VehicleComponent.IsDriverSlot(wanted));
    return may ? driver : n"None";
  }

  // Our V asks for `slot` of `vehicle` (its prompt, or the prompt's use):
  // 0 the game's own answer, 1 the back seat, 2 nothing (pillion::Offer).
  // Only reads: a prompt's conditions may be asked on a job thread.
  // `prompt`: whether to show it, whatever the bike's speed: the game keeps
  // that answer from the moment V comes near, and asks again only when
  // someone gets on or off; its use asks for the speed.
  public static func Asks(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, prompt: Bool) -> Int32 {
    if TandemNative.You() == 0u || !IsDefined(vehicle as BikeObject) || NotEquals(slot, TandemPillion.RiderSlot()) {
      return 0;
    }
    let system = TandemSystem.Of(game);
    let player = GetPlayer(game);
    if !IsDefined(system) || !IsDefined(player) {
      return 0;
    }
    let seat: MountingSlotId;
    seat.id = slot;
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), vehicle.GetEntityID(), seat);
    let partner = EntityID.IsDefined(info.childId) && system.PlayerOfPuppet(info.childId) != 0u;
    let has = TandemPillion.Has(vehicle);
    let free = has && TandemVehicles.FreeFor(game, vehicle, TandemPillion.Slot(), player.GetEntityID());
    return TandemBody.PillionOffer(true, partner, has, free, prompt ? 0.0 : Vector4.Length(vehicle.GetLinearVelocity()));
  }

  // Each tick of a session: the cars partners sit in have their back doors
  // open to our V, as the game's own taxis have (DelamainTaxiComponent.
  // OnGameAttach): every car's record lists the entries there (VehicleMount on
  // seat_back_left and _right: 1254 of 2.51's 1379 vehicles with a door), its
  // doors alone are kept off (InitializeDoorInteractionState). Off again once
  // nobody of the session is in it.
  // script logic: a walk over the cars, no rule
  public static func DriveDoors(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let puppets = system.m_puppets;
    for puppet in puppets {
      if EntityID.IsDefined(puppet.seatedIn) && !ArrayContains(system.m_openDoors, puppet.seatedIn) {
        let car = GameInstance.FindEntityByID(game, puppet.seatedIn) as CarObject;
        if IsDefined(car) {
          ArrayPush(system.m_openDoors, puppet.seatedIn);
          let doors = TandemPillion.BackDoors(car, true);
          TandemNative.Log(s"seats: \(TandemNames.Of(car.GetRecordID())) of a partner: \(doors) back door(s) open to our V");
        }
      }
    }
    // (Who sits where changes: looked at every tenth tick.)
    system.m_doorTurn = (system.m_doorTurn + 1) % 10;
    if system.m_doorTurn != 0 {
      return;
    }
    let i = ArraySize(system.m_openDoors) - 1;
    while i >= 0 {
      let id = system.m_openDoors[i];
      let car = GameInstance.FindEntityByID(game, id) as CarObject;
      if !IsDefined(car) {
        ArrayErase(system.m_openDoors, i);
      } else if !TandemSeats.PuppetIn(system, id) && !car.IsPlayerMounted() {
        TandemPillion.BackDoors(car, false);
        ArrayErase(system.m_openDoors, i);
      } else {
        TandemPillion.BackDoors(car, true);
      }
      i -= 1;
    }
  }

  // A seat this car has, by its record and by its body (a two-seater's record
  // may list back seats its body has no place for: a V mounted there sat at
  // the car's origin, 2026-11-22), and nobody else holds.
  private static func SeatFree(car: ref<VehicleObject>, seat: CName, me: EntityID) -> Bool {
    let game = car.GetGame();
    if !VehicleComponent.HasSlot(game, car, seat) || !TandemVehicles.FreeFor(game, car, seat, me) {
      return false;
    }
    let at = TandemVehicles.SeatInCar(car, seat);
    return at.W > 0.0;
  }

  // The session is over in a world that stays: the doors as the game has them.
  private static func ShutDoors(system: ref<TandemSystem>) -> Void {
    let doors = system.m_openDoors;
    ArrayClear(system.m_openDoors);
    for id in doors {
      let car = GameInstance.FindEntityByID(system.GetGameInstance(), id) as CarObject;
      if IsDefined(car) {
        TandemPillion.BackDoors(car, false);
      }
    }
  }

  // The game's own event for it (VehicleComponentPS.ResetVehicle): the state,
  // then the prompts looked at anew. One a quest or an entry holds is left.
  // How many were changed.
  private static func BackDoors(car: ref<VehicleObject>, open: Bool) -> Int32 {
    let ps = car.GetVehiclePS();
    let changed = 0;
    if !IsDefined(ps) {
      return 0;
    }
    let player = GetPlayer(car.GetGame());
    let me = IsDefined(player) ? player.GetEntityID() : EntityID.FromHash(0ul);
    for door in [EVehicleDoor.seat_back_left, EVehicleDoor.seat_back_right] {
      let seat = Equals(door, EVehicleDoor.seat_back_left) ? n"seat_back_left" : n"seat_back_right";
      // Open only to a seat that is there and free.
      let free = open && TandemPillion.SeatFree(car, seat, me);
      let from = free ? VehicleDoorInteractionState.Disabled : VehicleDoorInteractionState.Available;
      let to = free ? VehicleDoorInteractionState.Available : VehicleDoorInteractionState.Disabled;
      if Equals(ps.GetDoorInteractionState(door), from) {
        let change = new VehicleDoorInteractionStateChange();
        change.SetProperties(door, to, "tandem");
        GameInstance.GetPersistencySystem(car.GetGame()).QueuePSEvent(ps.GetID(), car.GetPSClassName(), change);
        changed += 1;
      }
    }
    return changed;
  }

  // Our V at a front door of a car a partner sits in, that seat taken: the
  // free seat to have instead (None: the game's own answer). The game keeps
  // the back doors of every car but a taxi shut to V (InitializeDoor-
  // InteractionState) and shows no prompt at a taken seat: a third player, or
  // a second beside Jackie, could not get in with the back seats free (the
  // user, 2026-12-31). Only reads, as Asks. `prompt`: whatever the speed.
  // script logic: a walk over the car's seats, nearest door first.
  public static func CarSeat(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, prompt: Bool) -> CName {
    let player = GetPlayer(game);
    let system = TandemSystem.Of(game);
    if TandemNative.You() == 0u || !IsDefined(vehicle as CarObject) || !IsDefined(player) || !IsDefined(system) {
      return n"None";
    }
    let me = player.GetEntityID();
    if TandemVehicles.FreeFor(game, vehicle, slot, me) || !TandemSeats.PuppetIn(system, vehicle.GetEntityID()) {
      return n"None";
    }
    if !prompt && Vector4.Length(vehicle.GetLinearVelocity()) > 1.0 {
      return n"None";
    }
    // (The one on its side first; the wheel never.)
    let left = Equals(slot, n"seat_front_left") || Equals(slot, n"seat_back_left");
    let near = left ? n"seat_back_left" : n"seat_back_right";
    let far = left ? n"seat_back_right" : n"seat_back_left";
    let seats = [near, far, n"seat_front_right"];
    for seat in seats {
      if TandemPillion.SeatFree(vehicle, seat, me) {
        return seat;
      }
    }
    return n"None";
  }

  // Our V would get into a seat somebody holds, in a car a partner sits in:
  // never (the game takes who sits there out of it).
  public static func SeatTaken(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, me: EntityID) -> Bool {
    let system = TandemSystem.Of(game);
    return TandemNative.You() != 0u && IsDefined(vehicle as CarObject) && IsDefined(system)
      && TandemSeats.PuppetIn(system, vehicle.GetEntityID()) && !TandemVehicles.FreeFor(game, vehicle, slot, me);
  }

  // The wheel of a car something else drives its V about in (a cab, its scene's
  // ride), or that the host's quest put there and its V never drove: nobody's. A guest drove the host's
  // Delamain off in the flight from Konpeki (2027-01-01). Only reads.
  public static func StoryWheel(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName) -> Bool {
    let system = TandemSystem.Of(game);
    let owner = TandemNative.You() != 0u && Equals(slot, n"seat_front_left") && IsDefined(vehicle) && IsDefined(system) ? system.CopyOwner(vehicle.GetEntityID()) : 0u;
    if owner == 0u || owner == TandemNative.You() {
      return false;
    }
    let story = TandemStorySystem.Get(game);
    let quests = IsDefined(story) && story.HostPlayer() == owner && story.HostsQuest();
    let drove = quests && story.Company().HostDrove(vehicle.GetEntityID());
    return TandemStory.StoryWheel(TandemNative.RemoteTransitKind(owner), quests, drove);
  }

  // Our V at such a wheel: the passenger's seat, or a back one (None: none).
  private static func RidesAt(vehicle: ref<VehicleObject>, me: EntityID) -> CName {
    for seat in [n"seat_front_right", n"seat_back_left", n"seat_back_right"] {
      if TandemPillion.SeatFree(vehicle, seat, me) {
        return seat;
      }
    }
    return n"None";
  }

  // True: that wheel is not ours; into the seat we may have (None: on foot).
  public static func NotThatWheel(vehicle: ref<VehicleObject>, me: EntityID, slot: CName, out seat: CName) -> Bool {
    seat = n"None";
    if TandemTraffic.PartnersQuests(vehicle.GetGame(), vehicle.GetEntityID()) {
      TandemText.Notice(vehicle.GetGame(), "Seats-StoryFirst");
      TandemNative.Log("seats: a partner's quest has that vehicle: theirs to board first, our V stays on foot");
      return true;
    }
    if !TandemPillion.StoryWheel(vehicle.GetGame(), vehicle, slot) {
      return false;
    }
    seat = TandemPillion.RidesAt(vehicle, me);
    TandemText.Notice(vehicle.GetGame(), "Seats-StoryDrives");
    TandemNative.Log(s"seats: the host's story has that wheel: our V \(IsNameValid(seat) ? "gets into " + NameToString(seat) : "stays as it is")");
    return true;
  }

  // The back seat from the rider's on this bike (W 0: none known).
  public static func OffsetOf(vehicle: wref<VehicleObject>) -> Vector4 {
    let family = n"None";
    if IsDefined(vehicle) {
      let record = vehicle.GetRecord();
      if IsDefined(record) && IsDefined(record.VehDataPackage()) {
        family = record.VehDataPackage().SeatingTemplateOverride();
      }
    }
    return TandemBody.PillionOffset(family);
  }

  // Each tick, a player's puppet: behind a rider it holds the rider's waist
  // (or rests its hands on its thighs once the rider got off), from the end of its
  // getting on until it gets off (core pillion::Holds, SitBehind).
  // script logic: gathers the seat and the engine's moves into core's rule
  // (pillion::Holds) and acts on its answer, saying only what changed.
  public static func DriveHold(system: ref<TandemSystem>, puppet: ref<TandemPuppet>) -> Void {
    let game = system.GetGameInstance();
    let sits = EntityID.IsDefined(puppet.seatedIn) && Equals(puppet.seatedSlot, TandemPillion.Slot());
    let bike = sits ? GameInstance.FindEntityByID(game, puppet.seatedIn) as BikeObject : null;
    let moving = puppet.seatMoveUntil > 0.0;
    let holds = TandemBody.PillionHolds(IsDefined(bike), moving && puppet.seatMoveOut, moving ? puppet.seatMoveUntil - system.Now() : 0.0);
    let rider = holds && VehicleComponent.IsSlotOccupied(game, puppet.seatedIn, TandemPillion.RiderSlot());
    let changed = NotEquals(holds, puppet.pillionHolds) || (holds && NotEquals(rider, puppet.pillionRider));
    if holds || changed {
      // (each tick while it holds: its body may be built again)
      TandemBody.PoseBehindRider(puppet.player, holds, rider, TandemPillion.OffsetOf(bike));
    }
    if !changed {
      return;
    }
    puppet.pillionHolds = holds;
    puppet.pillionRider = rider;
    TandemNative.Log(s"pillion: player \(puppet.player) \(!holds ? "lets go" : rider ? "holds the rider" : "rests its hands")");
  }

  // Our V sits behind the rider of a bike.
  public static func Behind(game: GameInstance, player: ref<GameObject>) -> Bool {
    let slot = n"None";
    let car: wref<VehicleObject>;
    return IsDefined(player) && VehicleComponent.GetVehicle(game, player, car) && IsDefined(car as BikeObject) && VehicleComponent.GetMountedSlotName(game, player, slot) && Equals(slot, TandemPillion.Slot());
  }

  // (TandemPillionSaves) Off the bike too, until the tick that gives our V its
  // weapons back (LetGo): the game keeps that restriction in a save.
  public static func LocksSaves(game: GameInstance) -> Bool {
    let system = TandemSystem.Of(game);
    return TandemPillion.Behind(game, GetPlayer(game)) || (IsDefined(system) && system.m_pillionUnarmed);
  }

  // Our V on the back holds the rider: seated there by its state machine, or
  // still getting on, as a puppet does (pillion::Holds); not as it gets off.
  private static func OwnHolds(system: ref<TandemSystem>, player: ref<PlayerPuppet>, car: ref<VehicleObject>) -> Bool {
    let game = system.GetGameInstance();
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let sits = IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle) == EnumInt(gamePSMVehicle.Passenger);
    if system.m_pillionOnAt == 0.0 {
      system.m_pillionOnAt = system.Now();
    }
    system.m_pillionSat = system.m_pillionSat || sits;
    let left = system.m_pillionOnAt + TandemPuppetRules.SeatMoveSeconds(TandemVehicles.EntrySeconds(game, car)) - system.Now();
    return sits || TandemBody.PillionHolds(!system.m_pillionSat, false, left);
  }

  // Each tick, our own V: the same, in first person too, from the moment
  // its leg is over the bike (its state machine has it seated only later:
  // gamePSMVehicle Passenger 3) until it gets off; said each
  // tick while it holds (its body may be built again). It draws no weapon
  // there (its hands are taken, and the game has no such pose): the game's
  // own restriction, put on and taken off here alone, whatever way it gets
  // off (an instant unmount runs none of the seat's own exits).
  public static func DriveOwn(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !TandemPillion.Behind(game, player) {
      TandemPillion.LetGo(system, player);
      return;
    }
    let car: wref<VehicleObject>;
    VehicleComponent.GetVehicle(game, player, car);
    let holds = TandemPillion.OwnHolds(system, player, car);
    let rider = holds && VehicleComponent.IsSlotOccupied(game, car.GetEntityID(), TandemPillion.RiderSlot());
    // (once seated: its weapon is put away by the game as it gets on)
    if holds && system.m_pillionSat && !system.m_pillionUnarmed {
      system.m_pillionUnarmed = true;
      StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.NoWeapons");
    }
    TandemBody.PoseOwnBehindRider(player, holds, rider, TandemPillion.OffsetOf(car), TandemPillion.Look(system, car));
    system.m_pillionPosed = true;
    TandemPillion.Eyes(system, player);
    if Equals(holds, system.m_pillionHolds) && (!holds || Equals(rider, system.m_pillionRider)) {
      return;
    }
    system.m_pillionHolds = holds;
    system.m_pillionRider = rider;
    TandemNative.Log(s"pillion: our V \(!holds ? "lets go" : rider ? "holds the rider" : "rests its hands")");
  }

  // Where our V looks in first person, radians to the right of straight ahead
  // on its bike: its head and trunk turn after it (pillion::TrunkTurn). From
  // the camera behind the bike, or through another's eyes: ahead.
  private static func Look(system: ref<TandemSystem>, bike: ref<VehicleObject>) -> Float {
    if system.m_pillionLookTest {
      return system.m_pillionLook;
    }
    let camera = bike.GetCameraManager();
    let view: Transform;
    if !IsDefined(camera) || camera.IsTPPActive() || !GameInstance.GetCameraSystem(system.GetGameInstance()).GetActiveCameraWorldTransform(view) {
      return 0.0;
    }
    if Vector4.Distance(view.position, bike.GetWorldPosition()) > 5.0 {
      return 0.0;
    }
    let look = TandemVehicles.InCar(bike, bike.GetWorldPosition() + Quaternion.GetForward(view.orientation));
    return AtanF(look.X, look.Y);
  }

  // Our V's first-person picture there, once it sits (engine/posestream.cpp
  // puts its eyes at its head): said, with what is wrong with it.
  private static func Eyes(system: ref<TandemSystem>, player: ref<PlayerPuppet>) -> Void {
    let meant = TandemBody.PillionEyes();
    if meant.W < 1.0 {
      system.m_pillionEyesAt = 0.0;
      return;
    }
    if system.m_pillionEyesAt == 0.0 {
      system.m_pillionEyesAt = system.Now() + 0.5;
    } else if system.m_pillionEyesAt > 0.0 && system.Now() > system.m_pillionEyesAt {
      system.m_pillionEyesAt = -1.0;
      TandemPillion.SayEyes(system, player, "settled");
    }
  }

  // Where the picture is taken from, against our V's own seat and where its
  // head has its eyes, and how near the rider's body is each way.
  public static func SayEyes(system: ref<TandemSystem>, player: ref<PlayerPuppet>, when: String) -> Void {
    let game = system.GetGameInstance();
    let bike: wref<VehicleObject>;
    let view: Transform;
    if !VehicleComponent.GetVehicle(game, player, bike) || !IsDefined(bike) || !GameInstance.GetCameraSystem(game).GetActiveCameraWorldTransform(view) {
      return;
    }
    let at = TandemVehicles.InCar(bike, view.position);
    let seat = TandemVehicles.SeatInCar(bike, TandemPillion.Slot());
    let eyes = Vector4(at.X - seat.X, at.Y - seat.Y, at.Z - seat.Z, 1.0);
    let look = TandemVehicles.InCar(bike, bike.GetWorldPosition() + Quaternion.GetForward(view.orientation));
    let aside = Rad2Deg(AtanF(look.X, look.Y));
    let up = Rad2Deg(AtanF(look.Z, SqrtF(look.X * look.X + look.Y * look.Y)));
    let meant = TandemBody.PillionEyes();
    let fault = TandemBody.PillionEyesFault(eyes);
    TandemNative.Log(s"pillion: our V's eyes \(when): \(Equals(fault, "") ? "clear" : fault); \(eyes.Y) m ahead of its own seat, \(eyes.Z) m over it, \(eyes.X) m aside (its head's: \(meant.Y), \(meant.Z), \(meant.X)); looking \(aside) degrees to the right, \(up) up; at \(Vector4.Length(bike.GetLinearVelocity())) m/s");
    TandemNative.Log(s"pillion: the rider's body from there: \(TandemBody.PillionToRider(eyes, 0.0)) m ahead, \(TandemBody.PillionToRider(eyes, 45.0)) and \(TandemBody.PillionToRider(eyes, 90.0)) to the right, \(TandemBody.PillionToRider(eyes, -45.0)) and \(TandemBody.PillionToRider(eyes, -90.0)) to the left, \(TandemBody.PillionToRider(eyes, aside)) where it looks (9: not that way)");
  }

  // Our V is behind nobody: its hands and its weapons its own again.
  private static func LetGo(system: ref<TandemSystem>, player: ref<PlayerPuppet>) -> Void {
    system.m_pillionEyesAt = 0.0;
    system.m_pillionOnAt = 0.0;
    system.m_pillionSat = false;
    system.m_pillionLookTest = false;
    if system.m_pillionPosed {
      // (off the bike: at once, no fade over a fall)
      system.m_pillionPosed = false;
      TandemBody.PoseOwnBehindRider(player, false, false, Vector4(0.0, 0.0, 0.0, 0.0), 0.0);
    }
    if system.m_pillionHolds {
      system.m_pillionHolds = false;
      TandemNative.Log("pillion: our V lets go");
    }
    if system.m_pillionUnarmed {
      system.m_pillionUnarmed = false;
      if IsDefined(player) {
        StatusEffectHelper.RemoveStatusEffect(player, t"GameplayRestriction.NoWeapons", 1u);
      }
    }
  }

  // The ticks begin or end (a session, a recording, a world gone): nothing
  // of ours is left on our V, nor on the body it had in the last world.
  public static func Forget(system: ref<TandemSystem>) -> Void {
    TandemPillion.LetGo(system, GetPlayer(system.GetGameInstance()));
    TandemBody.PoseOwnBehindRider(null, false, false, Vector4(0.0, 0.0, 0.0, 0.0), 0.0);
  }

  // A partner left its vehicle the hard way (Wheels.reds OnExit): our V
  // behind it on that bike comes off with it (core pillion::FallsWith), as
  // the game takes a rider knocked off its bike: out of the seat at once,
  // knocked down, thrown on (CollisionExitingEvents, final-2.51.reds 550577).
  public static func RiderOff(wheels: ref<TandemWheelsSync>, system: ref<TandemSystem>, rider: Uint32, kind: Int32, velocity: Vector4) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    let car: wref<VehicleObject>;
    if !TandemPillion.Behind(game, player) || !VehicleComponent.GetVehicle(game, player, car) {
      return;
    }
    // (who rode it, not whose it is: a partner may ride our own bike)
    if car.tandemPuppetDrove != rider || !TandemBody.PillionFalls(kind, Vector4.Length(velocity)) {
      return;
    }
    wheels.OurExit(car, false, true, false, false);
    TandemVehicles.PutOut(game, player);
    let thrown = TandemBody.PillionThrow(velocity);
    StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.BikeKnockdown", car.GetEntityID());
    let impulse = new PSMImpulse();
    impulse.id = n"impulse";
    impulse.impulse = thrown;
    player.QueueEvent(impulse);
    TandemNative.Log(s"pillion: player \(rider) came off its bike (kind \(kind), \(Vector4.Length(velocity)) m/s): our V falls with it");
  }

  // (test) "vehicle pillion": our V behind the partner on the nearest bike
  // within 6 m, by the mount the prompt's use asks for (not instant: V's
  // vehicle state machine plays the entry); says what the prompt answers.
  public static func Board(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    let puppets = system.m_puppets;
    for puppet in puppets {
      let bike = GameInstance.FindEntityByID(game, puppet.seatedIn) as BikeObject;
      if IsDefined(player) && IsDefined(bike) && Vector4.Distance(player.GetWorldPosition(), bike.GetWorldPosition()) < 6.0 {
        let offer = TandemPillion.Asks(game, bike, TandemPillion.RiderSlot(), false);
        let seat = TandemVehicles.SeatInCar(bike, TandemPillion.Slot());
        let rider = TandemVehicles.SeatInCar(bike, TandemPillion.RiderSlot());
        TandemNative.Log(s"vehicle pillion: player \(puppet.player)'s \(TandemNames.Of(bike.GetRecordID())): offer \(offer), back seat read \(seat.W > 0.0) at \(seat.X) \(seat.Y) \(seat.Z), the rider's at \(rider.X) \(rider.Y) \(rider.Z)");
        if offer == 1 {
          let info: MountingInfo;
          info.parentId = bike.GetEntityID();
          info.childId = player.GetEntityID();
          info.slotId.id = TandemPillion.Slot();
          let request = new MountingRequest();
          request.lowLevelMountingInfo = info;
          request.preservePositionAfterMounting = true;
          request.mountData = new MountEventData();
          request.mountData.mountEventOptions = new MountEventOptions();
          GameInstance.GetMountingFacility(game).Mount(request);
        }
        return;
      }
    }
    TandemNative.Log("vehicle pillion: no partner on a bike within 6 m");
  }

  // (test) "vehicle pillion save": the game asked for a quick save, as the
  // pause menu does, its answer said (TandemPillionSaved), on a
  // test game alone (tandem.ini test = on; an instance's saves), for the
  // proof that no save holds the seat (tools/save-names.py); says whether
  // saving is refused.
  public static func Save(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    if NotEquals(TandemNative.Setting("test"), "on") {
      TandemNative.Log("vehicle pillion save: not a test game: nothing asked");
      return;
    }
    let locks: array<gameSaveLock>;
    let locked = GameInstance.IsSavingLocked(game, locks);
    // (Not the autosave system's RequestCheckpoint: true there is a request
    // taken, no save came of it in 20 s, 2026-12-24.)
    if !locked {
      let handler = GameInstance.GetSystemRequestsHandler();
      if !IsDefined(system.m_pillionSaved) {
        system.m_pillionSaved = new TandemPillionSaved();
        handler.RegisterToCallback(n"OnSavingComplete", system.m_pillionSaved, n"OnSavingComplete");
      }
      handler.QuickSave();
    }
    TandemNative.Log(s"vehicle pillion save: asked \(!locked), saving refused \(locked) (\(system.SaveLockNames()); ours: \(TandemPillionTest.OurLocks(system))), our V behind a rider \(TandemPillion.Behind(game, GetPlayer(game)))");
  }

  // A session starts: the switch off is the player's own choice, said. Also
  // at a save loaded inside one, whose old world's end never ran (session.md):
  // our V's hold there is let go here, with the body it was on.
  public static func SessionStarts(system: ref<TandemSystem>) -> Void {
    TandemPillion.Forget(system);
    ArrayClear(system.m_pillionRefused);
    system.m_pillionTries = 0;
    if Equals(TandemNative.Setting("pillion"), "off") {
      TandemDegraded.Chosen("bike seat", "tandem.ini pillion = off");
    }
  }
}

// The bikes of a session just over, once more (TandemPillion.TakeBack); a
// session begun meanwhile keeps their seats.
public class TandemPillionBack extends DelayCallback {
  public let system: wref<TandemSystem>;

  public func Call() -> Void {
    if IsDefined(this.system) && !this.system.InSession() {
      TandemPillion.TakeBack(this.system, true);
    }
  }
}

@addMethod(BikeObject)
public final func TandemSeats() -> ref<IComponent> {
  return this.FindComponentByName(n"OccupantSlots");
}

// No save while our V sits behind a rider: its mount names our seat, which
// no save may hold (the owner behind a partner on its own bike), and our V has
// no weapons there. Vanilla asks
// every scriptable system (SaveLocksManager).
public class TandemPillionSaves extends ScriptableSystem {
  public func IsSavingLocked() -> Bool {
    return TandemPillion.LocksSaves(this.GetGameInstance());
  }
}

// ---- the game's own prompt ----

// The bike's mount prompt is shown only while no NPC sits in the seat it
// leads to, and a partner's puppet is one: it does not count where the
// prompt leads to the seat behind it.
// (cb: the engine calls it, so the game keeps it under its bare name.)
// job thread safe: it only reads
@wrapMethod(IsNpcMountedInSlotPrereq)
public const cb func IsFulfilled(game: GameInstance, context: ref<IScriptable>) -> Bool {
  let vehicle = context as VehicleObject;
  if IsDefined(vehicle) && (TandemPillion.Asks(game, vehicle, this.slotName, true) == 1 || IsNameValid(TandemPillion.CarSeat(game, vehicle, this.slotName, true))) {
    return this.isCheckInverted;
  }
  return wrappedMethod(game, context);
}

// The prompt used: into the back seat behind a partner, and never the
// partner off its bike.
// job thread safe: it reads, then calls the game's own mount
@wrapMethod(gamevehicleVehicleMountableComponent)
protected final func MountEntityToSlot(parentID: EntityID, childId: EntityID, slot: CName, mountType: MountType) -> Void {
  let vehicle = this.GetEntity() as VehicleObject;
  let player = IsDefined(vehicle) ? GetPlayer(vehicle.GetGame()) : null;
  if !IsDefined(player) || player.GetEntityID() != childId {
    wrappedMethod(parentID, childId, slot, mountType);
    return;
  }
  let answer = TandemPillion.Asks(vehicle.GetGame(), vehicle, slot, false);
  if answer == 2 {
    TandemNative.Log("pillion: the bike is a partner's and its back seat is not to be had: our V stays on foot");
    return;
  }
  if answer == 1 {
    TandemNative.Log("pillion: our V gets on behind its partner");
    wrappedMethod(parentID, childId, TandemPillion.Slot(), MountType.Regular);
    return;
  }
  let other = n"None";
  if TandemPillion.NotThatWheel(vehicle, childId, slot, other) {
    if IsNameValid(other) {
      wrappedMethod(parentID, childId, other, MountType.Regular);
    }
    return;
  }
  let seat = TandemPillion.CarSeat(vehicle.GetGame(), vehicle, slot, false);
  if IsNameValid(seat) {
    TandemNative.Log(s"seats: \(NameToString(slot)) of a partner's car is taken: our V gets into \(NameToString(seat))");
    wrappedMethod(parentID, childId, seat, MountType.Regular);
    return;
  }
  if TandemPillion.SeatTaken(vehicle.GetGame(), vehicle, slot, childId) {
    TandemNative.Log(s"seats: \(NameToString(slot)) of a partner's car is taken, no other to be had: our V stays on foot");
    TandemText.Notice(vehicle.GetGame(), "Seats-Full");
    return;
  }
  wrappedMethod(parentID, childId, slot, mountType);
}

// The animations a body rides with are switched on by its seat's name, and
// the game has none for a second seat on a bike: the rider's.
// job thread safe: it only reads and calls the game's own function
@wrapMethod(VehicleComponent)
public final static func SetAnimsetOverrideForPassenger(passenger: wref<GameObject>, vehicleID: EntityID, slotName: CName, value: Float) -> array<CName> {
  if Equals(slotName, TandemPillion.Slot()) && IsDefined(passenger) && IsDefined(GameInstance.FindEntityByID(passenger.GetGame(), vehicleID) as BikeObject) {
    return wrappedMethod(passenger, vehicleID, TandemPillion.RiderSlot(), value);
  }
  return wrappedMethod(passenger, vehicleID, slotName, value);
}
