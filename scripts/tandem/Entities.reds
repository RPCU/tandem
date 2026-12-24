// Deleting a body Codeware spawned for us (DynamicEntitySystem): only once
// it exists. A body deleted before its entity stub was created is freed
// under the game: Codeware forgets it at once, the stub is created anyway,
// registered with the population system, then freed with Codeware's last
// reference to it, and the population system's next pooling update reads
// the freed stub (the guest's crash of the first two-game session,
// 2026-11-21: a join's first tick takes seconds of spawns and removals in
// one batch; docs/research/engine/vehicles.md §13.140). So every deletion of
// ours goes through here: at once for a body that exists, at the first tick
// it does otherwise, or once a teleport of ours queued on it has run
// (TandemSystem.TickDeleting). A vehicle is deleted by the plugin on the
// game thread's frame once the dispose gate lets it (DeleteNow below):
// Codeware's DeleteEntity disposes of the entity at once on its caller's
// thread, and from a script tick beside the scene's detach phase the scene
// detached it twice (the freeze of a car someone had just left, research
// vehicles.md §13.6, §13.416). A character's body goes the same way since
// 2026-12-24 (DeleteBody): the same scene detaches it.

public class TandemDeleting {
  public let id: EntityID;
  public let since: Float;
  // Our V in it (Aboard.reds): when it was last let out; said as stuck.
  public let outAt: Float;
  public let stuckSaid: Bool;
  // Ticks for which neither we nor the plugin had it to delete.
  public let nobodys: Int32;
}

// A body put out of sight while it waits to be deleted (TandemHiding).
public class TandemHidden {
  public let id: EntityID;
  public let since: Float;
}

// The bodies of ours their scene keeps for a moment (the plugin notes them,
// TandemWheels.TakeBodyToHide): out of sight and not walked into on our tick,
// their guns with them, never shown again. No more than that is switched on a
// body its scene is busy with. One log line as each is hidden, one once it is
// gone.
public class TandemHiding {
  private let m_hidden: array<ref<TandemHidden>>;

  public func Tick(game: GameInstance, now: Float) -> Void {
    let id = TandemWheels.TakeBodyToHide();
    while EntityID.IsDefined(id) {
      this.Hide(game, id, now);
      id = TandemWheels.TakeBodyToHide();
    }
    let i = ArraySize(this.m_hidden) - 1;
    while i >= 0 {
      let hidden = this.m_hidden[i];
      if !TandemWheels.BodyLeaving(hidden.id) {
        TandemNative.LogDebug(s"bodies: \(EntityID.ToDebugStringDecimal(hidden.id)) gone, out of sight for \(now - hidden.since) s");
        ArrayErase(this.m_hidden, i);
      }
      i -= 1;
    }
  }

  private func Hide(game: GameInstance, id: EntityID, now: Float) -> Void {
    let body = GameInstance.FindEntityByID(game, id) as GameObject;
    if !IsDefined(body) {
      return;
    }
    // Once: not again in turn, when its scene may be detaching it, and never
    // put back by a teleport should it sink, which must not be queued on it.
    TandemElsewhere.HideBody(game, body, true);
    let npc = body as NPCPuppet;
    if IsDefined(npc) {
      npc.DisableCollision();
    }
    let hidden = new TandemHidden();
    hidden.id = id;
    hidden.since = now;
    ArrayPush(this.m_hidden, hidden);
    TandemNative.LogDebug(s"bodies: \(EntityID.ToDebugStringDecimal(id)) out of sight while it waits for its scene");
  }

  // Their world is gone.
  public func Forget() -> Void {
    ArrayClear(this.m_hidden);
  }
}

// A body asked for, until it exists (TandemSystem.BodiesWaiting).
public class TandemAsked {
  public let id: EntityID;
  public let at: Float;
}

public abstract class TandemEntities {
  // A body that never appears (a record that does not spawn) has had its
  // stub long before this: deleting it then is the game's usual path.
  public static func WaitLimit() -> Float {
    return 10.0;
  }

  // Every body of ours is asked for through here: the system knows which
  // ones have not come yet (TandemSystem.BodiesWaiting: our V's ride is
  // moved every other frame while any waits, vehicles.md §13.141).
  public static func Create(spec: ref<DynamicEntitySpec>) -> EntityID {
    let id = GameInstance.GetDynamicEntitySystem().CreateEntity(spec);
    let system = TandemSystem.Of(GetGameInstance());
    if IsDefined(system) && EntityID.IsDefined(id) {
      system.Asked(id);
    }
    return id;
  }

  // (test: "bodies watch") What became of a body asked for: read by
  // tools/engine-delays.py. Seen on our tick: up to a frame late.
  public static func ArrivalLine(asked: ref<TandemAsked>, entities: ref<DynamicEntitySystem>, now: Float) -> String {
    let what = IsDefined(entities.GetEntity(asked.id) as VehicleObject) ? "vehicle" : "body";
    let end = entities.IsSpawned(asked.id) ? "came" : (entities.IsManaged(asked.id) ? "not here yet" : "gone unseen");
    return s"bodies watch: \(what) \(EntityID.ToDebugString(asked.id)) \(end) \(now - asked.at) s after it was asked";
  }

  public static func Delete(id: EntityID) -> Void {
    if !EntityID.IsDefined(id) {
      return;
    }
    let entities = GameInstance.GetDynamicEntitySystem();
    if !entities.IsManaged(id) {
      return;
    }
    // Not under our own V nor a partner's puppet: out first (Aboard.reds).
    let ours = TandemSystem.Of(GetGameInstance());
    if IsDefined(ours) && IsDefined(entities.GetEntity(id) as VehicleObject) {
      ours.NoteGoing(id);
    }
    if IsDefined(ours) && TandemAboard.Anyone(ours, id) {
      ours.DeleteLater(id);
      return;
    }
    // A vehicle or a character: the gated way (it waits for a queued teleport
    // of ours too).
    if entities.IsSpawned(id) && TandemEntities.DeleteGated(id) {
      return;
    }
    // (not while a teleport of ours is queued on it: the facility runs it
    // later on the body, engine/puppets.md §13.198; deleted on a later tick)
    if entities.IsSpawned(id) && !TandemWheels.TeleportPending(id) && !TandemEntities.GateFull(id) {
      entities.DeleteEntity(id);
      return;
    }
    let system = TandemSystem.Of(GetGameInstance());
    if IsDefined(system) {
      system.DeleteLater(id);
    }
  }

  // A spawned vehicle or character of ours handed to the plugin's gated
  // deletion (false: neither, or not queued). A character's brain is switched
  // off as it is handed over; that does not stop one in a fight from firing:
  // its shots are dropped (NpcAnims.reds, AIWeapon.Fire).
  public static func DeleteGated(id: EntityID) -> Bool {
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(id);
    let vehicle = body as VehicleObject;
    if IsDefined(vehicle) {
      return TandemWheels.DeleteVehicle(vehicle);
    }
    let npc = body as ScriptedPuppet;
    if !IsDefined(npc) {
      return false;
    }
    if TandemWheels.BodyLeaving(id) {
      return true; // (asked twice: it goes once)
    }
    if !TandemWheels.DeleteBody(npc) {
      return false;
    }
    if !npc.IsDead() {
      TandemProxies.Pacify(npc);
    }
    return true;
  }

  // A vehicle the gated deletion could not take with the gate on (256
  // waiting): it waits for a later tick, never deleted from here. The gate
  // off, a vehicle is deleted as before (the `dispose gate` entry says the
  // crash is not guarded).
  public static func GateFull(id: EntityID) -> Bool {
    return TandemWheels.CanRemoveLeftover() && IsDefined(GameInstance.GetDynamicEntitySystem().GetEntity(id) as VehicleObject);
  }

  // The plugin, on the game thread's frame, the dispose gate passed
  // (wheels_natives.cpp RunGatedDeletes): the deletion itself; put off when
  // our V or a partner's puppet got into it since it was asked (a fixed slot
  // alone is written here: the tick asks again).
  public static func DeleteNow(entity: ref<Entity>) -> Bool {
    let system = TandemSystem.Of(GetGameInstance());
    if IsDefined(system) && IsDefined(entity) && TandemAboard.Anyone(system, entity.GetEntityID()) {
      system.Refused(entity.GetEntityID());
      return false;
    }
    return IsDefined(entity) && GameInstance.GetDynamicEntitySystem().DeleteEntity(entity.GetEntityID());
  }

  // The plugin's questions to the scripts (wheels_natives.cpp AskScript),
  // each answer 1 or 0; -1 there: the call never ran. The plugin finds a
  // script's static function by its qualified global name
  // (TandemEntities::AskDisposalHeld; research engine/re.md §13.13).
  public static func AskDisposalHeld(entity: ref<Entity>) -> Int32 {
    return TandemTraffic.DisposalHeld(entity) ? 1 : 0;
  }

  public static func AskRemoveLeftover(entity: ref<Entity>) -> Int32 {
    return TandemLeftovers.RemoveNow(entity) ? 1 : 0;
  }

  // The plugin, a gated deletion put off: still ours to delete (false: gone
  // already, dropped from its queue).
  public static func StillToDelete(entity: ref<Entity>) -> Bool {
    return IsDefined(entity) && GameInstance.GetDynamicEntitySystem().IsManaged(entity.GetEntityID());
  }

  // Every body of ours with this tag.
  public static func DeleteTagged(tag: CName) -> Void {
    let ids = GameInstance.GetDynamicEntitySystem().GetTaggedIDs(tag);
    for id in ids {
      TandemEntities.Delete(id);
    }
  }
}
