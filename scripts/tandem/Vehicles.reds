// Vehicles between players (docs/architecture/vehicles.md, milestone 3). The driver's
// game owns its car: it sends where its V sits (Seat) and, while driving,
// the car's transform (VehicleState). The other games spawn a copy of that
// car, move it every frame by teleport to where the driver's game says it is
// (engine-knowledge.md §13.6: the copy's own physics does not fight it), and
// mount the driver's and passengers' puppets in its seats.

public abstract class TandemVehicles {
  // Mounts `child` in `slot` of `parent` at once, the way the game seats a
  // body in a trunk (VehicleComponent.MountEntityToSlot), with no AI.
  public static func Seat(game: GameInstance, child: ref<GameObject>, parent: ref<GameObject>, slot: CName) -> Void {
    let info: MountingInfo;
    info.parentId = parent.GetEntityID();
    info.childId = child.GetEntityID();
    info.slotId.id = slot;
    let request = new MountingRequest();
    request.lowLevelMountingInfo = info;
    request.preservePositionAfterMounting = false;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    request.mountData.slotName = slot;
    request.mountData.mountParentEntityId = parent.GetEntityID();
    let options = new MountEventOptions();
    options.alive = true;
    options.occupiedByNonFriendly = false;
    request.mountData.mountEventOptions = options;
    GameInstance.GetMountingFacility(game).Mount(request);
  }

  // A mounted NPC in its seat's own workspot, as the engine seats its riders
  // (each one of our own game's is in one) and as a V is put back in its seat
  // (final.reds 552455: no slide, no entry). Mounted alone, told the stance
  // and the seat's animations, it stood in its seat (research npcs.md
  // §13.154). False: the car has none for it.
  public static func SeatSpot(game: GameInstance, child: ref<GameObject>, car: ref<VehicleObject>, slot: CName) -> Bool {
    return IsDefined(child) && IsDefined(car) && GameInstance.GetWorkspotSystem(game).MountToVehicle(car, child, 0.0, 0.0, n"OccupantSlots", slot);
  }

  // Out of it at once, before its mount is let go (OnForcedExit, 286285).
  // True: it was in one. The car's body gone, the seat's workspot is left by the
  // body's own way: still in it, no other car's took it (a passenger seated again
  // as its car's body was replaced stayed out of sight for good, 2026-12-26).
  public static func LeaveSeatSpot(game: GameInstance, child: ref<GameObject>, parentID: EntityID) -> Bool {
    let car = GameInstance.FindEntityByID(game, parentID) as VehicleObject;
    if !IsDefined(car) && IsDefined(child) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(child) {
      GameInstance.GetWorkspotSystem(game).StopNpcInWorkspot(child);
      return true;
    }
    let inSpot = IsDefined(child) && IsDefined(car) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(child);
    if inSpot {
      GameInstance.GetWorkspotSystem(game).UnmountFromVehicle(car, child, true);
    }
    // One dead or knocked out in its seat falls once out of it (VehicleDeathTask.Deactivate;
    // its ragdoll off until then: SeatedDeath).
    let npc = child as NPCPuppet;
    if inSpot && IsDefined(npc) && (npc.IsDead() || npc.tandemSlumped) {
      npc.tandemSlumped = false;
      npc.SetDisableRagdoll(false);
      npc.QueueEvent(CreateForceRagdollEvent(n"tandem_out_of_its_seat"));
    }
    return inSpot;
  }

  public static func Unseat(game: GameInstance, child: ref<GameObject>, parentID: EntityID, slot: CName) -> Void {
    if TandemVehicles.ForgetMount(child) == 1 {
      TandemNative.LogDebug(s"vehicles: \(EntityID.ToDebugString(child.GetEntityID())) let out of its seat with its mount's request still open: taken off");
    }
    let combat = TandemVehicles.InPassengerCombat(game, child);
    let info: MountingInfo;
    info.parentId = parentID;
    info.childId = child.GetEntityID();
    info.slotId.id = slot;
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    GameInstance.GetMountingFacility(game).Unmount(request);
    if combat {
      TandemVehicles.LeavePassengerCombat(child);
    }
  }

  // An NPC's own mind lets go of the mount it was last asked for. Each mount,
  // ours or its own, sends it a `Mount` event that sets its behaviour tree's
  // `MountRequest`; the tree goes into its vehicle branch while one is set,
  // and mounts the body there. A body taken out before that branch ran is
  // mounted again, which asks again: back in the car every 0.27 s for good
  // (seat-exit-in-wait on round-2, 2026-12-24, research §13.491). 0: none
  // open; 1: cleared; 2: still there.
  public static func ForgetMount(child: ref<GameObject>) -> Int32 {
    let npc = child as NPCPuppet;
    let mind = IsDefined(npc) ? npc.GetAIControllerComponent() : null;
    if !IsDefined(mind) || !TandemVehicles.MindHolds(mind, n"MountRequest") {
      return 0;
    }
    // (Its declared type first, an ISerializable: a value of another type may
    // not be taken, and one read as another is null.)
    let none: ref<ISerializable>;
    mind.SetBehaviorArgument(n"MountRequest", ToVariant(none));
    if TandemVehicles.MindHolds(mind, n"MountRequest") {
      let no: ref<MountEventData>;
      mind.SetBehaviorArgument(n"MountRequest", ToVariant(no));
    }
    // Its conditions are asked again now (they read it on this call only).
    mind.InvokeBehaviorCallback(n"OnMountRequest");
    return TandemVehicles.MindHolds(mind, n"MountRequest") ? 2 : 1;
  }

  // Whether this argument of its behaviour tree is set, whichever of its types
  // it is given as (declared ISerializable, a MountEventData in it).
  public static func MindHolds(mind: ref<AIHumanComponent>, argument: CName) -> Bool {
    let value = mind.GetBehaviorArgument(argument);
    let any = FromVariant<ref<ISerializable>>(value);
    let object = FromVariant<ref<IScriptable>>(value);
    let mount = FromVariant<ref<MountEventData>>(value);
    return IsDefined(any) || IsDefined(object) || IsDefined(mount);
  }

  // Our V shooting from a passenger seat (its vehicle state 2, set by
  // CombatEvents.OnEnter, final.reds 2.50:548388).
  public static func InPassengerCombat(game: GameInstance, child: ref<GameObject>) -> Bool {
    let player = GetPlayer(game);
    if !IsDefined(child) || !IsDefined(player) || child.GetEntityID() != player.GetEntityID() {
      return false;
    }
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    return IsDefined(psm) && psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle) == EnumInt(gamePSMVehicle.Combat);
  }

  // Passenger combat's GameplayRestriction.Firearms (firearms only: no arm
  // cyberware, melee, grenade or gadget) taken off as its exit takes it off
  // (CombatEvents.OnExit, final.reds 2.50:548418). An instant unmount
  // leaves passenger combat by its forced exit, and CombatEvents has none of
  // its own: the base one (VehicleEventsTransition.OnForcedExit, 286285)
  // takes off the seat's restrictions but not this one, so our V got out
  // holding firearms only, and a guest's V shot from a seat, put out by the
  // test reset, drew no Mantis Blades on foot after (pair-arms after
  // pair-car-gunfight, 2026-12-21; research §13.432).
  public static func LeavePassengerCombat(child: ref<GameObject>) -> Void {
    if StatusEffectSystem.ObjectHasStatusEffect(child, t"GameplayRestriction.Firearms") {
      StatusEffectHelper.RemoveStatusEffect(child, t"GameplayRestriction.Firearms");
      TandemNative.Log("vehicles: our V out of passenger combat by an instant exit: its GameplayRestriction.Firearms taken off");
    }
  }

  // The engine's own entry of a seat, for a body already mounted in it
  // (TandemSeats.StartEntry): the door opened as for anyone getting in or
  // out (VehicleExternalDoorRequestEvent, as an NPC's exit asks it,
  // final-2.51.reds 476283), then the vehicle's `OccupantSlots` workspot
  // from its entry, as V's vehicle state machine plays it
  // (EnteringEvents.OnEnter, 547557), with no slide (puppet_rules.hpp
  // SeatMove: the AI's slide to a seat is what crashed, research §13.154).
  public static func EnterSeat(game: GameInstance, body: ref<GameObject>, car: ref<VehicleObject>, slot: CName) -> Bool {
    TandemVehicles.OpenDoor(car, slot);
    let vars = VehicleComponent.SetAnimsetOverrideForPassenger(body, 1.0);
    let synced: array<EntityID>;
    return GameInstance.GetWorkspotSystem(game).MountToVehicle(car, body, 0.0, 0.0, n"OccupantSlots", slot, synced, n"default", vars);
  }

  // The engine's own exit of a seat (TandemSeats.StartExit), as an NPC's
  // exit plays it (476305): the door, then the workspot's exit; the seat's
  // mount is let go once it is over (TandemSeats.EndMove).
  public static func ExitSeat(game: GameInstance, body: ref<GameObject>, car: ref<VehicleObject>, slot: CName) -> Void {
    TandemVehicles.OpenDoor(car, slot);
    GameInstance.GetWorkspotSystem(game).UnmountFromVehicle(car, body, false, Vector4(0.0, 0.0, 0.0, 0.0), Quaternion(0.0, 0.0, 0.0, 1.0), n"default");
  }

  public static func OpenDoor(car: ref<VehicleObject>, slot: CName) -> Void {
    let door = new VehicleExternalDoorRequestEvent();
    door.slotName = car.GetBoneNameFromSlot(slot);
    door.autoClose = true;
    car.QueueEvent(door);
  }

  // How long the vehicle's entry is authored to take (its data package's
  // Entering + SlideDuration, as VehicleComponent counts V's), 0: unknown.
  public static func EntrySeconds(game: GameInstance, car: ref<VehicleObject>) -> Float {
    let data: wref<VehicleDataPackage_Record>;
    if !VehicleComponent.GetVehicleDataPackage(game, car, data) || !IsDefined(data) {
      return 0.0;
    }
    return data.Entering() + data.SlideDuration();
  }

  // The game's own forced way out of a seat: an instant unmount naming only
  // the one getting out, as the vehicle state machine does for a V killed
  // on a bike or thrown out (ImmediateExitWithForceEvents.Unmount,
  // final.reds 550633). A living V's state machine then leaves its vehicle
  // states by their forced exit (VehicleEventsTransition.OnForcedExit,
  // final.reds 286285: out of the seat's workspot, the seat's restrictions
  // off). A V that is down (in its death state, Revive.reds) never ran that
  // exit: put out beside a wreck, it went on playing the seat's workspot and
  // kept the seat's GameplayRestriction.DriverCombatFirearms on foot, so no
  // arm cyberware or melee weapon could be drawn until another car's exit
  // took it off (revive-wreck, then arms-guest, 2026-12-06). So both are
  // done here as that exit does them. Returns what was taken off, for the
  // log ("" for nothing).
  public static func PutOut(game: GameInstance, child: ref<GameObject>) -> String {
    let car: wref<VehicleObject>;
    let seated = VehicleComponent.GetVehicle(game, child, car) && IsDefined(car);
    let combat = TandemVehicles.InPassengerCombat(game, child);
    let info: MountingInfo;
    info.childId = child.GetEntityID();
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    GameInstance.GetMountingFacility(game).Unmount(request);
    if combat {
      TandemVehicles.LeavePassengerCombat(child);
    }
    if !seated {
      return "";
    }
    GameInstance.GetWorkspotSystem(game).UnmountFromVehicle(car, child, true);
    return TandemVehicles.LiftSeatRestrictions(child, car);
  }

  // What a seat puts on its rider, taken off as its exit takes it off
  // (VehicleTransition.SetVehicleStatusEffects, final.reds 281704): driver
  // combat's weapons only where the car allows combat with firearms (a
  // bike's own record on a bike), else no weapons (one stack: a quest's may
  // be under it). Returns the record taken off ("" for nothing).
  public static func LiftSeatRestrictions(rider: ref<GameObject>, car: ref<VehicleObject>) -> String {
    let firearms = false;
    let record = TweakDBInterface.GetVehicleRecord(car.GetRecordID());
    if VehicleComponent.GetVehicleAllowsCombat(rider.GetGame(), car) && IsDefined(record) && IsDefined(record.VehDataPackage()) {
      let kind = record.VehDataPackage().DriverCombat().Type();
      firearms = Equals(kind, gamedataDriverCombatType.Doors) || Equals(kind, gamedataDriverCombatType.Standard);
    }
    if !firearms {
      if !StatusEffectSystem.ObjectHasStatusEffect(rider, t"GameplayRestriction.NoWeapons") {
        return "";
      }
      StatusEffectHelper.RemoveStatusEffect(rider, t"GameplayRestriction.NoWeapons", 1u);
      return "GameplayRestriction.NoWeapons";
    }
    let bike = IsDefined(car as BikeObject);
    let effect = bike ? t"GameplayRestriction.DriverCombatBikeWeapons" : t"GameplayRestriction.DriverCombatFirearms";
    if !StatusEffectSystem.ObjectHasStatusEffect(rider, effect) {
      return "";
    }
    StatusEffectHelper.RemoveStatusEffect(rider, effect);
    return bike ? "GameplayRestriction.DriverCombatBikeWeapons" : "GameplayRestriction.DriverCombatFirearms";
  }

  // What a seat may leave on a rider no seat holds any more: driver
  // combat's weapons (a car's, a bike's), no weapons, passenger combat's
  // firearms only (LeavePassengerCombat; two quests put that one on V on
  // foot too, docs/architecture/story-audit-quests.md).
  public static func SeatRestrictions() -> array<TweakDBID> {
    return [t"GameplayRestriction.DriverCombatFirearms", t"GameplayRestriction.DriverCombatBikeWeapons", t"GameplayRestriction.NoWeapons", t"GameplayRestriction.Firearms"];
  }

  public static func SeatRestrictionNames() -> array<String> {
    return ["GameplayRestriction.DriverCombatFirearms", "GameplayRestriction.DriverCombatBikeWeapons", "GameplayRestriction.NoWeapons", "GameplayRestriction.Firearms"];
  }

  // The first of SeatRestrictions() on `rider` ("": none).
  public static func LeftSeatRestriction(rider: ref<GameObject>) -> String {
    let effects = TandemVehicles.SeatRestrictions();
    let names = TandemVehicles.SeatRestrictionNames();
    let i = 0;
    while i < ArraySize(effects) {
      if StatusEffectSystem.ObjectHasStatusEffect(rider, effects[i]) {
        return names[i];
      }
      i += 1;
    }
    return "";
  }

  // SeatRestrictions() left on a rider no seat holds any more: what the test
  // reset takes off a V on foot (TestReset.reds), all stacks. Returns the
  // records taken off, joined.
  public static func LiftLeftSeatRestrictions(rider: ref<GameObject>) -> String {
    let lifted = "";
    let effects = TandemVehicles.SeatRestrictions();
    let names = TandemVehicles.SeatRestrictionNames();
    let i = 0;
    while i < ArraySize(effects) {
      if StatusEffectSystem.ObjectHasStatusEffect(rider, effects[i]) {
        StatusEffectHelper.RemoveStatusEffect(rider, effects[i]);
        lifted += (StrLen(lifted) > 0 ? ", " : "") + names[i];
      }
      i += 1;
    }
    return lifted;
  }

  // Where `child` would stand getting out of `vehicle`: the game's own exit
  // spot (VehicleObject.CanUnmount, what the exit states ask), else the
  // navmesh beside it (right, then left), else on its roof.
  public static func ExitSpot(game: GameInstance, vehicle: ref<VehicleObject>, child: ref<GameObject>) -> Vector4 {
    let exit = vehicle.CanUnmount(true, child);
    if NotEquals(exit.direction, vehicleExitDirection.NoDirection) && NotEquals(exit.direction, vehicleExitDirection.Top) {
      let at = WorldPosition.ToVector4(exit.position);
      at.W = 1.0;
      return at;
    }
    let navigation = GameInstance.GetAINavigationSystem(game);
    let center = vehicle.GetWorldPosition();
    let right = vehicle.GetWorldRight();
    let sides = [2.5, -2.5];
    if NotEquals(TandemThreats.NavReady(child), "") {
      ArrayClear(sides);
    }
    for side in sides {
      let beside = Vector4(center.X + right.X * side, center.Y + right.Y * side, center.Z, 1.0);
      let ground = navigation.FindPointInSphereForCharacter(beside, 2.0, child);
      if Equals(ground.status, worldNavigationRequestStatus.OK) {
        let at = ground.point;
        at.W = 1.0;
        return at;
      }
    }
    return Vector4(center.X, center.Y, center.Z + 2.0, 1.0);
  }

  // Carries `child` with `parent` from where it stands now (a V riding
  // along, Transit.reds): a mount to a slot that is not a seat, its world
  // position kept (preservePositionAfterMounting, as vanilla's trunk body
  // mount) and silent (no vehicle state machine for the player, as
  // vanilla's seat switches mount it).
  public static func Carry(game: GameInstance, child: ref<GameObject>, parent: ref<GameObject>, slot: CName) -> Void {
    let info: MountingInfo;
    info.parentId = parent.GetEntityID();
    info.childId = child.GetEntityID();
    info.slotId.id = slot;
    let request = new MountingRequest();
    request.lowLevelMountingInfo = info;
    request.preservePositionAfterMounting = true;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    let options = new MountEventOptions();
    options.alive = true;
    options.silentUnmount = true;
    request.mountData.mountEventOptions = options;
    GameInstance.GetMountingFacility(game).Mount(request);
  }

  // The vehicle's occupant slot `slot` (its `OccupantSlots` component, a
  // gameOccupantSlotComponent: its seats and, on some, the trunk body slot):
  // its world transform, false when the vehicle has no such slot (research
  // §13.410).
  public static func OccupantSlot(vehicle: ref<VehicleObject>, slot: CName, out transform: WorldTransform) -> Bool {
    if !IsDefined(vehicle) || !IsNameValid(slot) {
      return false;
    }
    for component in vehicle.GetComponents() {
      if Equals(component.GetName(), n"OccupantSlots") {
        let slots = component as SlotComponent;
        return IsDefined(slots) && slots.GetSlotTransform(slot, transform);
      }
    }
    return false;
  }

  public static func Uncarry(game: GameInstance, child: ref<GameObject>, parentID: EntityID, slot: CName) -> Void {
    let info: MountingInfo;
    info.parentId = parentID;
    info.childId = child.GetEntityID();
    info.slotId.id = slot;
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    let options = new MountEventOptions();
    options.silentUnmount = true;
    request.mountData.mountEventOptions = options;
    GameInstance.GetMountingFacility(game).Unmount(request);
  }

  // The seat to put `child` in: `wanted` when the vehicle has it and nobody
  // else sits there, else its first free seat (the driver's only when no
  // other is free), else none. A seat someone sits in is never taken: in
  // the host's quest vehicle that someone is the scene's (Panam at the
  // wheel), and the scene must not find its seat gone.
  public static func FreeSlot(game: GameInstance, vehicle: ref<VehicleObject>, wanted: CName, child: EntityID) -> CName {
    if !IsDefined(vehicle) {
      return n"None";
    }
    if IsNameValid(wanted) && TandemPillion.HasSeat(game, vehicle, wanted, child) && TandemVehicles.FreeFor(game, vehicle, wanted, child) {
      return wanted;
    }
    let back = TandemPillion.SeatFor(game, vehicle, wanted, child);
    if IsNameValid(back) {
      return back;
    }
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(game, vehicle, seats);
    let driver = n"None";
    for seat in seats {
      let name = seat.SeatName();
      // (a record's seat the body has no slot for, the back seats of a
      // two-seater: a V mounted there sat at the car's origin, 2026-11-22)
      let slot = TandemVehicles.SeatInCar(vehicle, name);
      if slot.W > 0.0 && TandemVehicles.FreeFor(game, vehicle, name, child) {
        if !VehicleComponent.IsDriverSlot(name) {
          return name;
        }
        driver = name;
      }
    }
    return TandemPillion.OrHandlebars(vehicle, wanted, driver);
  }

  // The seat `slot` of `car` in the car's frame (W 1), from whichever of
  // its slot components has it (W 0: none has).
  public static func SeatInCar(car: ref<GameObject>, slot: CName) -> Vector4 {
    let parts = car.GetComponents();
    for part in parts {
      let slots = part as SlotComponent;
      let seat: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
      if IsDefined(slots) && slots.GetSlotTransform(slot, seat) {
        let d = WorldPosition.ToVector4(WorldTransform.GetWorldPosition(seat)) - car.GetWorldPosition();
        return Vector4(Vector4.Dot(d, car.GetWorldRight()), Vector4.Dot(d, car.GetWorldForward()), Vector4.Dot(d, car.GetWorldUp()), 1.0);
      }
    }
    return Vector4(0.0, 0.0, 0.0, 0.0);
  }

  // Along (Y), across (X) and up (Z) the car, from its origin.
  public static func InCar(car: ref<GameObject>, world: Vector4) -> Vector4 {
    let d = world - car.GetWorldPosition();
    return Vector4(Vector4.Dot(d, car.GetWorldRight()), Vector4.Dot(d, car.GetWorldForward()), Vector4.Dot(d, car.GetWorldUp()), 0.0);
  }

  // Someone of our world wants `slot` of `vehicle`, where `child` sits or
  // would: an NPC on its way reserved it (the vehicle's AI seat
  // reservations, AIVehicleAgent.IsSeatReserved, as the game's own
  // VehicleComponent.HasFreeSeat reads them), or another body is mounted in it.
  public static func SeatClaimed(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, child: EntityID) -> Bool {
    if !IsDefined(vehicle) {
      return false;
    }
    let ai = vehicle.GetAIComponent();
    if IsDefined(ai) && ai.IsSeatReserved(slot) {
      return true;
    }
    // Every body mounted in the vehicle, not the slot's single answer: with
    // two in one seat (a scene's NPC mounted where our puppet sits) that
    // answer was the puppet, and the seat never yielded (ride-seat-wanted,
    // 2026-12-20).
    let infos = GameInstance.GetMountingFacility(game).GetMountingInfoMultipleWithIds(EntityID.FromHash(0ul), vehicle.GetEntityID());
    for info in infos {
      if Equals(info.slotId.id, slot) && EntityID.IsDefined(info.childId) && info.childId != child {
        return true;
      }
    }
    let slotId: MountingSlotId;
    slotId.id = slot;
    let one = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), vehicle.GetEntityID(), slotId);
    return EntityID.IsDefined(one.childId) && one.childId != child;
  }

  // Nobody sits in `slot` nor reserved it (SeatClaimed), or `child` itself
  // sits there.
  public static func FreeFor(game: GameInstance, vehicle: ref<VehicleObject>, slot: CName, child: EntityID) -> Bool {
    let mine = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithIds(child);
    if mine.parentId == vehicle.GetEntityID() && Equals(mine.slotId.id, slot) {
      return true;
    }
    let ai = vehicle.GetAIComponent();
    if IsDefined(ai) && ai.IsSeatReserved(slot) {
      return false;
    }
    return !VehicleComponent.IsSlotOccupied(game, vehicle.GetEntityID(), slot);
  }


  // Every teleport of ours of a vehicle: only once its physics are ready
  // (a copy just spawned has them a few frames late, and the engine's
  // teleport reads them unchecked: engine/puppets.md §13.198), noted so that
  // its deletion waits for the queued teleport (TandemEntities.Delete,
  // TandemWheels.Dispose). False: not teleported, try on a later tick.
  public static func Teleport(game: GameInstance, car: ref<GameObject>, position: Vector4, angles: EulerAngles) -> Bool {
    if !IsDefined(car) || !TandemWheels.PhysicsReady(car) {
      return false;
    }
    GameInstance.GetTeleportationFacility(game).Teleport(car, position, angles);
    TandemWheels.NoteTeleport(car.GetEntityID());
    return true;
  }

  // A copy of a player's car, where their game says it is.
  public static func SpawnCopy(record: TweakDBID, position: Vector4, orientation: Quaternion) -> EntityID {
    let spec = new DynamicEntitySpec();
    spec.recordID = record;
    spec.position = position;
    spec.orientation = orientation;
    spec.alwaysSpawned = true;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Vehicle");
    return TandemEntities.Create(spec);
  }

  // Puts the copy where the driver's game says (interpolated in the plugin):
  // TandemVehicleMoves.MoveBody (the engine's kinematic move; a teleport for a
  // jump).
  public static func Follow(game: GameInstance, car: ref<GameObject>, player: Uint32) -> Void {
    let position = TandemNative.RemoteVehiclePosition(player);
    let system = TandemSystem.Of(game);
    if position.W == 0.0 {
      if IsDefined(system) {
        system.Moves().SettleBody(system.Moves().MoverOf(car.GetEntityID()), car);
      }
      return;
    }
    position.W = 1.0;
    let orientation = TandemNative.RemoteVehicleOrientation(player);
    if IsDefined(system) {
      let moved = system.Moves().MoverOf(car.GetEntityID());
      moved.worldRate = TandemNative.RemoteVehicleWorldRate(player);
      system.Moves().MoveBody(moved, car, position, orientation);
      system.Moves().AskEarly(car, player);
    } else {
      TandemDegraded.Fallback("vehicle teleported", "no TandemSystem to move a remote V's car");
      TandemVehicles.Teleport(game, car, position, Quaternion.ToEulerAngles(orientation));
    }
  }
}

// A vehicle another game runs, as our game moves its body
// (TandemVehicleMoves.MoveBody).
public class TandemMoved {
  public let body: EntityID;
  // Placed here at least once.
  public let placed: Bool;
  // Where it was last sent, and when (the world's time).
  public let x: Float;
  public let y: Float;
  public let z: Float;
  public let i: Float;
  public let j: Float;
  public let k: Float;
  public let r: Float;
  public let at: Float;
  // The same moment exact (TandemClock.WorldSeconds): MoveBody's step.
  public let atExact: Double;
  // How fast the world of the game that runs it goes (moves::MoveSeconds;
  // 0.0: not known).
  public let worldRate: Float;
  // The last move was the kinematic one, from here.
  public let kinematic: Bool;
  public let px: Float;
  public let py: Float;
  public let pz: Float;
  // At rest where its owner says: left alone.
  public let rested: Bool;
  // Frames in a row it did not move when asked; woken up once; then
  // teleported for good.
  public let stalls: Int32;
  public let woken: Bool;
  public let teleportOnly: Bool;
  // Its physics off by the engine when it last stalled (TandemVehicleMoves
  // .OffByEngine): teleported until they are back, then moved again.
  public let physicsOff: Bool;
  // Held in the engine's kinematic state by us (the kinematic path); the
  // times the engine took that hold away (moves::HoldLost).
  public let held: Bool;
  public let holdLost: Int32;
  // A player's car (MoverOf) or one of the street's: our car may run into it
  // (Ramming); and where its owner said it is last.
  public let players: Bool;
  public let said: Vector4;
  // Its owner's word last tick, and how fast that goes (beside::Told); what
  // of ours it was put beside, not in it, until its place is clear (Beside).
  public let word: Vector4;
  public let told: Float;
  public let toldKnown: Bool;
  public let beside: EntityID;
  // A partner's own car (MoverOf); the street cars of ours it is about to
  // touch, looked for five times a second (NearStreet).
  public let partners: Bool;
  // Its driver's word is in our ground, asked last at (Ramming, InGround).
  public let inGround: Bool;
  // ... or has ground of ours under it, to stand on once it has its weight.
  public let onGround: Bool;
  public let groundAt: Float;
  public let nears: array<EntityID>;
  public let nearsAt: Float;
  // Run into by our car (TandemVehicleMoves.Ramming): its phase
  // (ramming::Phase: 0 held, 1 loose, 2 free, 3 led back) and since when.
  public let ram: Int32;
  public let ramAt: Float;
  // Free: our car has touched it (Free comes just before the touch).
  public let ramHit: Bool;
}
