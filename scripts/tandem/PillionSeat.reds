// Riding on the back of a partner's bike (docs/architecture/vehicles.md, "On
// the back of a bike"). The game's bikes have one seat, their rider's: every
// bike gets a second one behind it while the engine builds it (memory only:
// nothing of it is in its record, its persistent state or a save), and the
// game's own prompt leads there while a partner sits on the bike. Rules:
// core `tandem/pillion.hpp`.

public abstract class TandemPillion {
  // The seat's name: one the game knows as a passenger's on the left (its
  // side, its camera, its exit), which no bike's record lists.
  public static func Slot() -> CName {
    return n"seat_back_left";
  }

  public static func RiderSlot() -> CName {
    return n"seat_front_left";
  }

  // This bike was built with the back seat.
  public static func Has(vehicle: wref<VehicleObject>) -> Bool {
    return IsDefined(vehicle as BikeObject) && vehicle.HasOccupantSlot(TandemPillion.Slot());
  }

  // `slot` is a seat of this vehicle: one its record lists, or our back seat.
  public static func HasSeat(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName) -> Bool {
    return VehicleComponent.HasSlot(game, vehicle, slot) || (Equals(slot, TandemPillion.Slot()) && TandemPillion.Has(vehicle));
  }

  // A passenger's seat asked of a bike: the one behind its rider, when the
  // bike has it free (none: not a bike, the rider's seat asked, taken).
  public static func SeatFor(game: GameInstance, vehicle: ref<VehicleObject>, wanted: CName, child: EntityID) -> CName {
    let back = TandemPillion.Slot();
    let asked = IsNameValid(wanted) && !VehicleComponent.IsDriverSlot(wanted) && TandemPillion.Has(vehicle);
    return asked && TandemVehicles.FreeFor(game, vehicle, back, child) ? back : n"None";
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

  // Each tick, our own V: the same, in first person too, from the moment
  // its state machine has it seated (gamePSMVehicle Passenger 3); said each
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
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    let holds = IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle) == EnumInt(gamePSMVehicle.Passenger);
    let rider = holds && VehicleComponent.IsSlotOccupied(game, car.GetEntityID(), TandemPillion.RiderSlot());
    if holds && !system.m_pillionUnarmed {
      system.m_pillionUnarmed = true;
      StatusEffectHelper.ApplyStatusEffect(player, t"GameplayRestriction.NoWeapons");
    }
    TandemBody.PoseOwnBehindRider(player, holds, rider, TandemPillion.OffsetOf(car));
    system.m_pillionPosed = true;
    TandemPillion.Eyes(system, player, holds);
    TandemPillion.View(system, player, car, holds);
    if Equals(holds, system.m_pillionHolds) && (!holds || Equals(rider, system.m_pillionRider)) {
      return;
    }
    system.m_pillionHolds = holds;
    system.m_pillionRider = rider;
    TandemNative.Log(s"pillion: our V \(!holds ? "lets go" : rider ? "holds the rider" : "rests its hands")");
  }

  // Our V's first-person camera, moved back with its head as it sits
  // upright (core pillion::kEyes): where the rider's clip leaves it, it is in
  // the rider's back (pillion-crash on the Arch, 2026-12-24).
  private static func Eyes(system: ref<TandemSystem>, player: ref<PlayerPuppet>, seated: Bool) -> Void {
    let camera = player.GetFPPCameraComponent();
    if !IsDefined(camera) {
      return;
    }
    if system.m_pillionEyes <= 0.0 {
      system.m_pillionEyesFrom = camera.GetLocalPosition();
      TandemPillion.SayEyes(system, player, "before they move");
    }
    let settled = system.m_pillionEyes >= 1.0;
    if settled && !system.m_pillionEyesSaid {
      TandemPillion.SayEyes(system, player, "moved");
    }
    system.m_pillionEyesSaid = settled;
    system.m_pillionEyes = TandemBody.PillionSettle(system.m_pillionEyes, seated, system.FrameSeconds());
    let off = system.m_pillionEyesTest.W > 0.0 ? system.m_pillionEyesTest : TandemBody.PillionEyes();
    let from = system.m_pillionEyesFrom;
    let share = system.m_pillionEyes;
    camera.SetLocalPosition(Vector4(from.X + off.X * share, from.Y + off.Y * share, from.Z + off.Z * share, from.W));
  }

  // (test, off until "vehicle pillion view third") The back seat in third
  // person alone: whenever the view there is V's own, the game's close
  // camera of the bike is asked for, twice a second at most.
  private static func View(system: ref<TandemSystem>, player: ref<PlayerPuppet>, bike: wref<VehicleObject>, seated: Bool) -> Void {
    if !system.m_pillionThird || !seated || system.Now() < system.m_pillionViewAt || NotEquals(bike.GetCameraManager().GetActivePerspective(), vehicleCameraPerspective.FPP) {
      return;
    }
    system.m_pillionViewAt = system.Now() + 0.5;
    let view = new vehicleRequestCameraPerspectiveEvent();
    view.cameraPerspective = vehicleCameraPerspective.TPPClose;
    player.QueueEvent(view);
    TandemNative.LogDebug("pillion: third person asked for on the back seat");
  }

  // Where the picture is taken from, in the bike's frame, once before the
  // eyes move and once they have: against the rider's seat.
  private static func SayEyes(system: ref<TandemSystem>, player: ref<PlayerPuppet>, when: String) -> Void {
    let game = system.GetGameInstance();
    let bike: wref<VehicleObject>;
    let view: Transform;
    if !VehicleComponent.GetVehicle(game, player, bike) || !IsDefined(bike) || !GameInstance.GetCameraSystem(game).GetActiveCameraWorldTransform(view) {
      return;
    }
    let at = TandemVehicles.InCar(bike, view.position);
    let seat = TandemVehicles.SeatInCar(bike, TandemPillion.RiderSlot());
    TandemNative.Log(s"pillion: our V's eyes \(when): \(at.Y - seat.Y) m ahead of the rider's seat, \(at.Z - seat.Z) m over it, \(at.X - seat.X) m aside");
  }

  // Our V is behind nobody: its hands and its weapons its own again.
  private static func LetGo(system: ref<TandemSystem>, player: ref<PlayerPuppet>) -> Void {
    if system.m_pillionEyes > 0.0 {
      system.m_pillionEyes = 0.0;
      let camera = IsDefined(player) ? player.GetFPPCameraComponent() : null;
      if IsDefined(camera) {
        camera.SetLocalPosition(system.m_pillionEyesFrom);
      }
    }
    if system.m_pillionPosed {
      // (off the bike: at once, no fade over a fall)
      system.m_pillionPosed = false;
      TandemBody.PoseOwnBehindRider(player, false, false, Vector4(0.0, 0.0, 0.0, 0.0));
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
    TandemBody.PoseOwnBehindRider(null, false, false, Vector4(0.0, 0.0, 0.0, 0.0));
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

  // (test) "vehicle pillion save": the game asked for its own autosave, on a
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
    let asked = !locked && GameInstance.GetAutoSaveSystem(game).RequestCheckpoint();
    TandemNative.Log(s"vehicle pillion save: asked \(asked), saving refused \(locked) (\(ArraySize(locks)) locks), our V behind a rider \(TandemPillion.Behind(game, GetPlayer(game)))");
  }

  // A session starts: the switch off is the player's own choice, said. Also
  // at a save loaded inside one, whose old world's end never ran (session.md):
  // our V's hold there is let go here, with the body it was on.
  public static func SessionStarts(system: ref<TandemSystem>) -> Void {
    TandemPillion.Forget(system);
    if Equals(TandemNative.Setting("pillion"), "off") {
      TandemDegraded.Chosen("bike seat", "tandem.ini pillion = off");
    }
  }
}

// Gives every bike its back seat as the engine builds it, from the game's
// start on: the host's bike is there before its partner joins.
public class TandemPillionSeat extends ScriptableService {
  // tandem.ini pillion, read once at the start (the hook runs on job threads).
  private let m_on: Bool;

  // job thread safe: once, as the game starts, before any bike is built.
  private cb func OnLoad() {
    this.m_on = NotEquals(TandemNative.Setting("pillion"), "off");
    if !this.m_on {
      return;
    }
    GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Extract", this, n"OnExtract")
      .AddTarget(EntityTarget.Type(n"vehicleBikeBaseObject"))
      .SetLifetime(CallbackLifetime.Forever);
  }

  // job thread safe: it edits only the bike being built, which its builder
  // owns until the attach; m_on is written once, before any bike is built.
  private cb func OnExtract(event: ref<EntityBuilderEvent>) {
    if !this.m_on || !TandemNative.EngineOn("bike seat") {
      return;
    }
    let builder = event.GetEntityBuilder();
    let record = TweakDBInterface.GetVehicleRecord(builder.GetRecordID());
    let family = n"None";
    if IsDefined(record) && IsDefined(record.VehDataPackage()) {
      family = record.VehDataPackage().SeatingTemplateOverride();
    }
    let offset = TandemBody.PillionOffset(family);
    if offset.W == 0.0 {
      TandemNative.LogDebug(s"pillion: no back seat for \(TandemNames.Of(builder.GetRecordID())): seats of kind \(NameToString(family))");
      return;
    }
    let components = builder.GetTemplate().GetComponents();
    for component in components {
      if Equals(component.GetName(), n"OccupantSlots") {
        let why = TandemBody.AddSeat(component, TandemPillion.Slot(), TandemPillion.RiderSlot(), offset);
        if NotEquals(why, "") {
          // (this bike alone, a mod's perhaps: it has no back seat to offer;
          // the layout check says it when none can)
          TandemNative.Log(s"pillion: \(TandemNames.Of(builder.GetRecordID())) left as the game made it: \(why)");
        } else {
          TandemNative.LogDebug(s"pillion: \(TandemNames.Of(builder.GetRecordID())) has a seat behind its rider");
        }
        return;
      }
    }
    TandemNative.LogDebug(s"pillion: \(TandemNames.Of(builder.GetRecordID())) has no seats component");
  }
}

// No save while our V sits behind a rider: its mount names our seat, which
// no save may hold (the owner behind a partner on its own bike). Vanilla asks
// every scriptable system (SaveLocksManager).
public class TandemPillionSaves extends ScriptableSystem {
  public func IsSavingLocked() -> Bool {
    let game = this.GetGameInstance();
    return TandemPillion.Behind(game, GetPlayer(game));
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
  if IsDefined(vehicle) && TandemPillion.Asks(game, vehicle, this.slotName, true) == 1 {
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
