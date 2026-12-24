// Bodies of ours someone sat in, left over (docs/architecture/
// traffic.md, "Left over"): a partner's car copy its puppet drove or rode
// in (a summoned car's old copy too) once the session is over, a street
// proxy someone sat in as soon as its vehicle is no longer shared (the next
// of its record until it goes: AddSpare). Each goes once settled and out of our sight, as the
// game lets a parked car it no longer needs go: nobody in it by any account
// (a seat's mount, a stale one whose body is gone included) for 5 s, no
// leaving player's body still there, not held kinematic, out of our
// camera's view beyond 40 m or beyond 120 m whatever the view
// (traffic::LeftoverStep). The deletion itself is the plugin's, on the game
// thread's frame once the dispose gate lets it (TandemWheels.RemoveLeftover,
// then RemoveNow below): Codeware's DeleteEntity disposes of the entity at
// once on its caller's thread, and from a script tick beside the scene's
// detach phase the scene detached it twice, the freeze of research
// vehicles.md §13.6 (explained in §13.416). The dispose gate off: the body
// stays (`car left behind`).
//
// Runs on the script tick (TandemSystem.TickOnce), in a session or out of
// one, four times a second. tools/game.sh cmd leftovers: each and why it
// stays; test query leftovers count|removed|why.

public class TandemLeftover {
  public let body: EntityID;
  public let record: TweakDBID;
  // Since when nobody has sat in it (our clock).
  public let freeSince: Float;
  // The sweep's last answer (traffic::Leftover; -1 none yet), said when it
  // changes.
  public let step: Int32;
  // Handed to the plugin's removal (0: not now).
  public let queuedAt: Float;
  // Deleted by RemoveNow (the game thread's frame): off the list at the next
  // sweep (no array is resized there).
  public let removed: Bool;
  // Where it stood from our V when RemoveNow deleted it.
  public let distance: Float;
  // A street proxy the next vehicle of its record may take, wherever it
  // stands (Traffic.Reuse), until it goes or the session ends.
  public let spare: Bool;
  // `car left behind` said for it.
  public let said: Bool;
}

public class TandemLeftovers {
  private let m_items: array<ref<TandemLeftover>>;
  private let m_removed: Int32;
  private let m_lastSweep: Float;
  // The words of the first one's last answer (test query leftovers why).
  private let m_why: String;

  // Seconds between two sweeps.
  public static func Every() -> Float {
    return 0.25;
  }

  // Seconds a body waits in the plugin's queue before it is handed again
  // (the plugin gives one up after 600 frames: 10 s at 60 frames a second).
  public static func Requeue() -> Float {
    return 12.0;
  }

  // A body someone sat in, ours to remove once settled (no repeat).
  public func Add(id: EntityID, now: Float) -> Void {
    this.AddLeft(id, now, "someone sat in");
  }

  // A body of ours to remove once settled, and what it is (said).
  public func AddLeft(id: EntityID, now: Float, what: String) -> Void {
    if !EntityID.IsDefined(id) || !GameInstance.GetDynamicEntitySystem().IsManaged(id) {
      return;
    }
    for item in this.m_items {
      if item.body == id {
        return;
      }
    }
    let item = new TandemLeftover();
    item.body = id;
    let body = TandemTraffic.Body(GetGameInstance(), id);
    item.record = IsDefined(body) ? body.GetRecordID() : TDBID.None();
    item.freeSince = now;
    item.step = -1;
    ArrayPush(this.m_items, item);
    TandemNative.Log(s"leftovers: \(TandemNames.Of(item.record)) \(what) goes once settled and out of sight");
  }

  // A street proxy of `record` no longer shown, someone having sat in it:
  // it goes as the others, and until then may be the next of its record.
  public func AddSpare(id: EntityID, record: TweakDBID, now: Float) -> Void {
    this.AddLeft(id, now, "a street proxy someone sat in");
    let item = this.Find(id);
    if IsDefined(item) {
      item.record = record;
      item.spare = true;
    }
  }

  // The spares of `record` (none given: every one) not handed to the
  // plugin's removal yet.
  public func Spares(record: TweakDBID) -> array<EntityID> {
    let ids: array<EntityID>;
    for item in this.m_items {
      if item.spare && !item.removed && item.queuedAt == 0.0 && (!TDBID.IsValid(record) || item.record == record) {
        ArrayPush(ids, item.body);
      }
    }
    return ids;
  }

  // A spare taken by a vehicle, or by our V: off the list (the plugin's removal then
  // refuses it: RemoveNow, Listed).
  public func TakeSpare(id: EntityID) -> Void {
    let item = this.Find(id);
    if IsDefined(item) && item.spare {
      ArrayRemove(this.m_items, item);
    }
  }

  // The session is over: its spares go as any other body left over.
  public func EndSpares() -> Void {
    for item in this.m_items {
      item.spare = false;
    }
  }

  // The world goes (a load): its bodies with it.
  public func Forget() -> Void {
    ArrayClear(this.m_items);
    this.m_why = "";
  }

  // (test reset) the count the scenarios read starts at 0.
  public func ClearTest() -> Void {
    this.m_removed = 0;
  }

  public func Count() -> Int32 {
    return ArraySize(this.m_items);
  }

  public func Sweep(system: ref<TandemSystem>, now: Float) -> Void {
    if ArraySize(this.m_items) == 0 || now - this.m_lastSweep < TandemLeftovers.Every() {
      return;
    }
    this.m_lastSweep = now;
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    let kept: array<ref<TandemLeftover>>;
    for item in this.m_items {
      if item.removed {
        this.m_removed += 1;
        system.ForgetParked(item.body);
        TandemNative.Log(s"leftovers: \(TandemNames.Of(item.record)) removed out of sight, \(item.distance) m from our V");
      } else if entities.IsManaged(item.body) {
        this.Look(system, item, player, now);
        ArrayPush(kept, item);
      }
    }
    this.m_items = kept;
    this.m_why = ArraySize(kept) > 0 ? TandemTrafficRules.LeftoverWhy(kept[0].step) : "";
  }

  // One body: the rule asked, its answer acted on.
  private func Look(system: ref<TandemSystem>, item: ref<TandemLeftover>, player: ref<PlayerPuppet>, now: Float) -> Void {
    let game = system.GetGameInstance();
    let body = TandemTraffic.Body(game, item.body);
    if !IsDefined(body) {
      // Not spawned now: nothing to look at (it stays on the list).
      return;
    }
    let occupied = TandemLeftovers.Occupied(game, body);
    if occupied {
      item.freeSince = now;
    }
    let distance = Vector4.Distance(body.GetWorldPosition(), player.GetWorldPosition());
    let step = TandemTrafficRules.LeftoverStep(TandemWheels.CanRemoveLeftover(), occupied, ArraySize(system.m_leaving) > 0, now - item.freeSince, TandemWheels.Held(body), TandemSummons.InView(game, body), distance);
    if step != item.step {
      item.step = step;
      if step != 0 {
        TandemNative.LogDebug(s"leftovers: \(TandemNames.Of(item.record)) stays: \(TandemTrafficRules.LeftoverWhy(step))");
      }
    }
    if step == 0 {
      if item.queuedAt == 0.0 || now - item.queuedAt > TandemLeftovers.Requeue() {
        if TandemWheels.RemoveLeftover(body) {
          item.queuedAt = now;
          item.distance = distance;
          TandemNative.LogDebug(s"leftovers: \(TandemNames.Of(item.record)) settled and out of sight, \(distance) m away: removed on the game thread's frame");
        }
      }
    } else {
      item.queuedAt = 0.0;
      if step == 6 && !item.said {
        item.said = true;
        TandemDegraded.Fallback("car left behind", s"\(TandemNames.Of(item.record)): the dispose gate is off, so its removal cannot wait for a quiet scene");
      }
    }
  }

  // Anyone in it by any account: a remote player's puppet seated (our
  // list), our V, the vehicle's own count, or a mount in any of its seats,
  // whether its body is still there or not (a stale mount: its past
  // occupant may still be on its way out); or our V driving it from afar.
  public static func Occupied(game: GameInstance, vehicle: ref<VehicleObject>) -> Bool {
    if !IsDefined(vehicle) {
      return false;
    }
    // Driven from afar (take control): V is not mounted, and may stand
    // further from it than any car is kept.
    if vehicle.IsVehicleRemoteControlled() {
      return true;
    }
    let id = vehicle.GetEntityID();
    let system = TandemSystem.Of(game);
    let player = GetPlayer(game);
    // (Aboard.reds: a partner's puppet on its way into it, our V's state
    // machine still in its seat)
    if IsDefined(system) && TandemAboard.Anyone(system, id) {
      return true;
    }
    if (IsDefined(system) && system.SeatedInBy(id)) || (IsDefined(player) && VehicleComponent.IsMountedToProvidedVehicle(game, player.GetEntityID(), vehicle)) || VehicleComponent.IsVehicleOccupied(game, vehicle) {
      return true;
    }
    let mounting = GameInstance.GetMountingFacility(game);
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(game, vehicle, seats);
    for seat in seats {
      let info = mounting.GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), id, MountingSlotId(seat.SeatName()));
      if EntityID.IsDefined(info.childId) {
        return true;
      }
    }
    return false;
  }

  // The plugin, on the game thread's frame, the dispose gate passed for
  // this body (wheels_natives.cpp RunGatedDeletes): anyone in it now, or a
  // leaving player's body still there, and it stays (its wait starts
  // again); else deleted. True: deleted.
  // Only fields of the item are written (no array resized): the sweep
  // takes it off its list.
  public static func RemoveNow(entity: ref<Entity>) -> Bool {
    let game = GetGameInstance();
    let system = TandemSystem.Of(game);
    let vehicle = entity as VehicleObject;
    if !IsDefined(system) || !IsDefined(vehicle) {
      return false;
    }
    let item = system.Leftovers().Find(vehicle.GetEntityID());
    // (the sweep's latest answer: seen again, or off the list)
    if !IsDefined(item) || item.removed || item.step != 0 {
      return false;
    }
    if TandemLeftovers.Occupied(game, vehicle) || ArraySize(system.m_leaving) > 0 {
      item.freeSince = system.Now();
      item.queuedAt = 0.0;
      TandemNative.LogDebug(s"leftovers: \(TandemNames.Of(item.record)) taken again as it was removed: it stays");
      return false;
    }
    item.removed = GameInstance.GetDynamicEntitySystem().DeleteEntity(item.body);
    return item.removed;
  }

  // The plugin, its removal put off by the scene (RunGatedDeletes): whether the
  // body is still ours to remove (on the list, its latest answer "remove");
  // else it is dropped from the plugin's queue (deleted by a test reset,
  // seen again: the sweep hands it again when it may go).
  public static func Listed(entity: ref<Entity>) -> Bool {
    let system = TandemSystem.Of(GetGameInstance());
    let item = IsDefined(system) && IsDefined(entity) ? system.Leftovers().Find(entity.GetEntityID()) : null;
    return IsDefined(item) && !item.removed && item.step == 0;
  }

  // A body here of `record` within `within` m of `at`, taken off the list
  // (none: its id undefined): a shared car's proxy takes back our copy of
  // it a session left there (Traffic.Reclaim). Not one handed to the
  // plugin's removal already (RemoveNow finds it off the list and keeps it
  // then: no array is resized there), nor a spare (Traffic.Reuse asks
  // more of it: its look, no player in it).
  public func TakeBack(record: TweakDBID, at: Vector4, within: Float) -> EntityID {
    let found = EntityID.FromHash(0ul);
    let kept: array<ref<TandemLeftover>>;
    for item in this.m_items {
      if !EntityID.IsDefined(found) && !item.removed && !item.spare && item.queuedAt == 0.0 && item.record == record && TandemLeftovers.Near(item.body, at, within) {
        found = item.body;
        TandemNative.Log(s"leftovers: \(TandemNames.Of(item.record)) taken back by a shared car's proxy (it stands where the car does)");
      } else {
        ArrayPush(kept, item);
      }
    }
    this.m_items = kept;
    return found;
  }

  // A body of ours there now, within `within` m of `at`.
  private static func Near(id: EntityID, at: Vector4, within: Float) -> Bool {
    let body = TandemTraffic.Body(GetGameInstance(), id);
    if !IsDefined(body) {
      return false;
    }
    let here = body.GetWorldPosition();
    return Vector4.Distance(here, at) < within;
  }

  public func Find(id: EntityID) -> ref<TandemLeftover> {
    for item in this.m_items {
      if item.body == id {
        return item;
      }
    }
    return null;
  }

  // (test) cmd leftovers: each and why it stays.
  public func Report() -> String {
    let line = s"leftovers: \(ArraySize(this.m_items)) waiting, \(this.m_removed) removed";
    for item in this.m_items {
      let why = item.step == 0 ? "removing" : TandemTrafficRules.LeftoverWhy(item.step);
      line += s"; \(TandemNames.Of(item.record)): \(why)";
    }
    return line;
  }

  // (test query leftovers count|removed|why)
  public func Query(what: String) -> String {
    if Equals(what, "removed") {
      return IntToString(this.m_removed);
    }
    if Equals(what, "why") {
      return ArraySize(this.m_items) == 0 ? "none" : (Equals(this.m_why, "") ? "nothing" : this.m_why);
    }
    return IntToString(ArraySize(this.m_items));
  }
}
