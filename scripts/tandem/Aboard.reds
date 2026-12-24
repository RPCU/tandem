// Our own V and the vehicle it is in, when that vehicle goes
// (docs/architecture/vehicles.md, "A vehicle that goes with our V in it").
// The engine deletes a vehicle without a word to who sits in it: V falls to
// the world's origin, its state machine goes on believing it is seated, and
// the next change of its vehicle state reads a vehicle that is no more (the
// crash of 2026-12-24, research vehicles.md §13.474). So no vehicle of ours
// is deleted before our V is out of it, and a V left seated in nothing is
// brought back to its feet. Rules: core `puppets::VehicleGoStep`,
// `LostSeatStep`.
public abstract class TandemAboard {
  // V's vehicle state (gamePSMVehicle: 0 none, 3 a passenger…).
  public static func State(game: GameInstance, player: ref<GameObject>) -> Int32 {
    if !IsDefined(player) {
      return 0;
    }
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    return IsDefined(psm) ? psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle) : 0;
  }

  private static func Remote(game: GameInstance, player: ref<GameObject>) -> Bool {
    let psm = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
    return IsDefined(psm) && EntityID.IsDefined(psm.GetEntityID(GetAllBlackboardDefs().PlayerStateMachine.EntityIDVehicleRemoteControlled));
  }

  // Our V is in this vehicle: mounted, or its state machine still in the
  // seat it had there.
  public static func Holds(system: ref<TandemSystem>, vehicle: EntityID) -> Bool {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) || !EntityID.IsDefined(vehicle) {
      return false;
    }
    let ride = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(player);
    if EntityID.IsDefined(ride.parentId) {
      return ride.parentId == vehicle;
    }
    // (a car driven from afar gives V a vehicle state too, on its feet)
    return system.m_aboardIn == vehicle && TandemAboard.State(game, player) != 0 && !TandemAboard.Remote(game, player);
  }

  // Our V or a partner's puppet is in it (TandemSeats.PuppetIn: a mount on
  // its way too). A car deleted with a body seated in it froze the game
  // (research vehicles.md §13.101).
  public static func Anyone(system: ref<TandemSystem>, vehicle: EntityID) -> Bool {
    return TandemAboard.Holds(system, vehicle) || TandemSeats.PuppetIn(system, vehicle);
  }

  // The plugin's frame: a deletion refused at its last moment, for the tick.
  // No array is resized: the plugin serves four a frame at most
  // (wheels_natives.cpp kGatedPerFrame), and each tick empties the slots.
  public static func AskAgain(system: ref<TandemSystem>, vehicle: EntityID) -> Void {
    let i = 0;
    while i < 4 {
      if !EntityID.IsDefined(system.m_aboardGoes[i]) || system.m_aboardGoes[i] == vehicle {
        system.m_aboardGoes[i] = vehicle;
        return;
      }
      i += 1;
    }
    TandemNative.LogDebug(s"aboard: no slot for \(EntityID.ToDebugString(vehicle)), refused at its last moment: it stays");
  }

  // The partners' puppets out of it (Settle seats one again where its player
  // still sits).
  private static func PuppetsOut(system: ref<TandemSystem>, vehicle: EntityID) -> Void {
    let game = system.GetGameInstance();
    let slot: CName; // assigned on every path: VehicleOf writes it
    for puppet in system.m_puppets {
      if TandemSeats.VehicleOf(game, puppet.id, slot) == vehicle {
        TandemSeats.OutOfAny(game, puppet.id);
      }
    }
    for leaving in system.m_leaving {
      if !leaving.bodyGone && TandemSeats.VehicleOf(game, leaving.id, slot) == vehicle {
        TandemSeats.OutOfAny(game, leaving.id);
      }
    }
  }

  // Each tick of a deletion that waits (TandemSystem.TickDeleting): whether
  // the body may go now. Whoever of ours is in it is let out first.
  public static func MayGo(system: ref<TandemSystem>, deleting: ref<TandemDeleting>) -> Bool {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    let now = system.Now();
    let holds = TandemAboard.Holds(system, deleting.id);
    let ride: MountingInfo;
    if holds {
      ride = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(player);
    }
    let mounted = holds && EntityID.IsDefined(ride.parentId);
    let puppet = TandemSeats.PuppetIn(system, deleting.id);
    let step = TandemPuppetRules.VehicleGoStep(holds || puppet, mounted || puppet, now - deleting.since, deleting.outAt > 0.0 ? now - deleting.outAt : -1.0);
    if step == 1 || step == 3 {
      deleting.outAt = now;
      TandemAboard.LetOut(system, deleting.id, holds, puppet, now - deleting.since);
    }
    // (also V out of it and its state alone late: the line says which)
    if step == 3 && !deleting.stuckSaid {
      deleting.stuckSaid = true;
      TandemDegraded.Fallback("car left behind", s"\(holds ? "our V" : "a partner's puppet") does not get out of it after \(now - deleting.since) s (our V's state \(TandemAboard.State(game, player))): it stays until it does");
    }
    return step == 0;
  }

  private static func LetOut(system: ref<TandemSystem>, vehicle: EntityID, ourV: Bool, puppet: Bool, waited: Float) -> Void {
    let game = system.GetGameInstance();
    if puppet {
      TandemAboard.PuppetsOut(system, vehicle);
      TandemNative.LogDebug(s"aboard: the vehicle a partner's puppet is in goes: it is let out first (\(waited) s)");
    }
    if ourV {
      let player = GetPlayer(game);
      TandemVehicles.PutOut(game, player);
      TandemNative.Log(s"aboard: the vehicle our V is in goes: our V is let out first (state \(TandemAboard.State(game, player)), \(waited) s)");
    }
  }

  // The world goes: none of its vehicles, whose ids another world may use.
  public static func Forget(system: ref<TandemSystem>) -> Void {
    let none = EntityID.FromHash(0ul);
    system.m_aboardIn = none;
    let i = 0;
    while i < 4 {
      system.m_aboardGoes[i] = none;
      i += 1;
    }
    system.m_aboardLostAt = 0.0;
    system.m_aboardLostSteps = 0;
  }

  // Each tick, session or not: which vehicle our V is in; and our V seated,
  // by its state machine, in a vehicle that is no more: back on foot by the
  // game's own unmounting event, then by its vehicle state machine removed,
  // then by its state put back.
  public static func Tick(system: ref<TandemSystem>) -> Void {
    // (whether or not there is a V: the slots are the plugin's next frame's)
    // A deletion refused at its last moment (TandemEntities.DeleteNow).
    let i = 0;
    while i < 4 {
      if EntityID.IsDefined(system.m_aboardGoes[i]) {
        system.DeleteLater(system.m_aboardGoes[i]);
        system.m_aboardGoes[i] = EntityID.FromHash(0ul);
      }
      i += 1;
    }
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let ride = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(player);
    let mounted = EntityID.IsDefined(ride.parentId);
    if mounted {
      system.m_aboardIn = ride.parentId;
      system.m_aboardSlot = ride.slotId;
    }
    let state = TandemAboard.State(game, player);
    let now = system.Now();
    // (a car driven from afar is a vehicle state with nobody mounted; and a V
    // never seen mounted in this world has no seat to lose: a save loading in
    // a car, a scene's seat)
    if mounted || state == 0 || !EntityID.IsDefined(system.m_aboardIn) || TandemAboard.Remote(game, player) {
      if system.m_aboardLostSteps > 0 {
        TandemNative.Log(s"aboard: our V is on its feet again (state \(state))");
      }
      system.m_aboardLostAt = 0.0;
      system.m_aboardLostSteps = 0;
      return;
    }
    if system.m_aboardLostAt == 0.0 {
      system.m_aboardLostAt = now;
    }
    let step = TandemPuppetRules.LostSeatStep(state, !IsDefined(GameInstance.FindEntityByID(game, system.m_aboardIn)), now - system.m_aboardLostAt, system.m_aboardLostSteps);
    if step != 0 {
      TandemAboard.BringBack(system, player, step, state, now - system.m_aboardLostAt);
    }
  }

  // One step of it (puppets::LostSeatStep).
  private static func BringBack(system: ref<TandemSystem>, player: ref<GameObject>, step: Int32, state: Int32, seconds: Float) -> Void {
    system.m_aboardLostSteps = step;
    if step == 1 {
      TandemNative.Log(s"aboard: our V seated in no vehicle (state \(state) for \(seconds) s): the game's own way out");
      TandemAboard.Unmounted(system, player);
    } else if step == 2 {
      TandemNative.Log(s"aboard: our V still in state \(state): its vehicle state machine ended");
      let machine: StateMachineIdentifier;
      machine.definitionName = n"Vehicle";
      let over = new PSMRemoveOnDemandStateMachine();
      over.stateMachineIdentifier = machine;
      player.QueueEvent(over);
    } else {
      // (a forced exit in the middle of a change of seats ends the machine
      // and leaves the state: VehicleEventsTransition.OnForcedExit)
      if step == 3 {
        let psm = GameInstance.GetBlackboardSystem(system.GetGameInstance()).GetLocalInstanced(player.GetEntityID(), GetAllBlackboardDefs().PlayerStateMachine);
        psm.SetInt(GetAllBlackboardDefs().PlayerStateMachine.Vehicle, 0);
      }
      TandemDegraded.Fallback("seat lost", s"our V stayed in vehicle state \(state) with no vehicle\(step == 3 ? ": put back to 0" : ", a scene's")");
    }
  }

  // The event the mounting facility sends to one it takes out of a seat. The
  // relationship is what the game's state machines go by: its parent is a
  // vehicle (OnStartUnmountingEvent, final-2.51.reds 290154), and `Vehicle` ends.
  private static func Unmounted(system: ref<TandemSystem>, player: ref<GameObject>) -> Void {
    let info: MountingInfo;
    info.childId = player.GetEntityID();
    info.parentId = system.m_aboardIn;
    info.slotId = system.m_aboardSlot;
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    request.mountData = new MountEventData();
    request.mountData.isInstant = true;
    let event = new UnmountingEvent();
    event.request = request;
    let bond: MountingRelationship;
    bond.relationshipType = gameMountingRelationshipType.Parent;
    bond.otherMountableType = gameMountingObjectType.Vehicle;
    bond.slotId = system.m_aboardSlot;
    event.relationship = bond;
    player.QueueEvent(event);
  }
}
