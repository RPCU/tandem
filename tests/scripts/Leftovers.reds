// scripts/tandem/Leftovers.reds outside the game: a body someone sat in,
// left over by a session, goes once settled (nobody in it for 5 s, no
// leaving player's body) and out of sight; its deletion is the plugin's,
// handed over (TandemWheels.RemoveLeftover) and done by RemoveNow; the
// dispose gate off, it stays and says so.

// The rule as core/src/traffic_rules.cpp answers it (kLeftoverFreeSeconds 5,
// kLeftoverNear 40, kLeftoverFar 120).
public abstract class VmStubsLeftovers {
  public static func TandemTrafficRules_LeftoverStep(gate: Bool, occupied: Bool, leaving: Bool, freeFor: Float, held: Bool, inView: Bool, distance: Float) -> Int32 {
    if occupied {
      return 1;
    }
    if leaving {
      return 2;
    }
    if freeFor < 5.0 {
      return 3;
    }
    if held {
      return 4;
    }
    if distance < 40.0 || (inView && distance < 120.0) {
      return 5;
    }
    return gate ? 0 : 6;
  }

  public static func TandemTrafficRules_LeftoverWhy(step: Int32) -> String {
    return IntToString(step);
  }

  public static func TandemWheels_CanRemoveLeftover() -> Bool {
    return TandemVmGetInt("noGate") == 0;
  }

  public static func TandemWheels_RemoveLeftover(entity: ref<Entity>) -> Bool {
    TandemVmSetInt("leftoversQueued", TandemVmGetInt("leftoversQueued") + 1);
    return true;
  }

  public static func TandemWheels_Held(vehicle: ref<Entity>) -> Bool {
    return false;
  }

  public static func DynamicEntitySystem_DeleteEntity(entityID: EntityID) -> Bool {
    TandemVmSetInt("deleted", TandemVmGetInt("deleted") + 1);
    return true;
  }

  public static func TandemWheels_DeleteVehicle(entity: ref<Entity>) -> Bool {
    if TandemVmGetInt("noGate") == 1 {
      return false;
    }
    TandemVmSetInt("vehiclesGated", TandemVmGetInt("vehiclesGated") + 1);
    return true;
  }

  // A character's body: deleted at once, as by a quiet scene, unless its
  // scene is busy ("sceneBusy": it waits, "leaving" its id).
  public static func TandemWheels_DeleteBody(entity: ref<Entity>) -> Bool {
    if TandemVmGetInt("noGate") == 1 {
      return false;
    }
    TandemVmSetInt("bodiesGated", TandemVmGetInt("bodiesGated") + 1);
    if TandemVmGetInt("sceneBusy") == 1 {
      TandemVmSetStr("leaving", EntityID.ToDebugStringDecimal(entity.GetEntityID()));
      return true;
    }
    TandemVmSetInt("deleted", TandemVmGetInt("deleted") + 1);
    return true;
  }

  public static func TandemNative_RecorderLeft() -> Void {}

  public static func TandemWheels_ForgetDisposals() -> Void {
    TandemVmSetStr("leaving", "");
  }

  public static func TandemWheels_BodyLeaving(id: EntityID) -> Bool {
    let leaving = TandemVmGetStr("leaving");
    return StrLen(leaving) > 0 && Equals(leaving, EntityID.ToDebugStringDecimal(id));
  }

  public static func TandemWheels_BodiesLeaving() -> Int32 {
    return StrLen(TandemVmGetStr("leaving")) > 0 ? 1 : 0;
  }

  public static func TandemWheels_LeavingBodies() -> array<EntityID> {
    let ids: array<EntityID>;
    let leaving = TandemVmGetStr("leaving");
    if StrLen(leaving) > 0 {
      ArrayPush(ids, EntityID.FromHash(StringToUint64(leaving, 0ul)));
    }
    return ids;
  }

  // The plugin's note of a body that waited long enough ("toHide": once).
  public static func TandemWheels_TakeBodyToHide() -> EntityID {
    if TandemVmGetInt("toHide") == 0 {
      return EntityID.FromHash(0ul);
    }
    TandemVmSetInt("toHide", 0);
    return EntityID.FromHash(StringToUint64(TandemVmGetStr("leaving"), 0ul));
  }

  public static func TandemWheels_HoldBodies(seconds: Float) -> Void {
    TandemVmSetInt("holdBodies", RoundF(seconds * 10.0));
  }

  // Mounted straight, no way in played.
  public static func TandemPuppetRules_EnterMove(onFoot: Bool, distance: Float, carSpeed: Float, guard: Bool) -> Bool {
    return false;
  }

  public static func TandemWheels_VehicleWaits(id: EntityID) -> Bool {
    return TandemVmGetInt("vehicleHeld") == 1;
  }

  public static func TandemWheels_TeleportPending(id: EntityID) -> Bool {
    return false;
  }

  // Nothing in our camera's view until set.
  public static func CameraSystem_IsInCameraFrustum(targetObject: ref<GameObject>, objectHeight: Float, objectRadius: Float) -> Bool {
    return TandemVmGetInt("inView") == 1;
  }
}

public class TandemVmTestLeftovers {
  // A partner's car copy left 200 m behind our V: settled 5 s on, handed to
  // the plugin, deleted by RemoveNow, off the list at the next sweep.
  public static func TestALeftoverGoesOnceSettledAndOutOfSight() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let car = VmScene.Car(8801ul, t"Vehicle.Test", new Vector4(0.0, -200.0, 0.0, 1.0));
    let leftovers = system.Leftovers();
    leftovers.Add(car.GetEntityID(), 10.0);
    leftovers.Add(car.GetEntityID(), 10.0);
    TandemVmEqualInt(leftovers.Count(), 1, "one body, added once");
    leftovers.Sweep(system, 10.0);
    TandemVmEqualStr(leftovers.Query("why"), "3", "nobody in it for less than 5 s");
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "not handed yet");
    TandemVmAssert(!TandemLeftovers.Listed(car), "not the plugin's to remove yet");
    leftovers.Sweep(system, 15.5);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "settled and out of sight: handed to the plugin");
    leftovers.Sweep(system, 16.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "handed once while it waits there");
    TandemVmAssert(TandemLeftovers.Listed(car), "the plugin's to remove");
    TandemVmAssert(TandemLeftovers.RemoveNow(car), "deleted on the game thread's frame");
    TandemVmAssert(!TandemLeftovers.RemoveNow(car), "once");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "through the dynamic entity system");
    leftovers.Sweep(system, 16.5);
    TandemVmEqualInt(leftovers.Count(), 0, "off the list");
    TandemVmEqualStr(leftovers.Query("removed"), "1", "counted");
    TandemVmEqualStr(leftovers.Query("why"), "none", "nothing waits");
  }

  // Near our V it stays; a leaving player's body still there keeps it, and
  // RemoveNow refuses it then too.
  public static func TestALeftoverStaysNearOrWhileAPlayerLeaves() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let near = VmScene.Car(8802ul, t"Vehicle.Test", new Vector4(0.0, -10.0, 0.0, 1.0));
    let leftovers = system.Leftovers();
    leftovers.Add(near.GetEntityID(), 10.0);
    leftovers.Sweep(system, 20.0);
    TandemVmEqualStr(leftovers.Query("why"), "5", "10 m from our V: in our sight");
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "not handed");
    TandemVmAssert(!TandemLeftovers.RemoveNow(near), "the plugin's removal refused: its latest answer is not remove");
    TandemVmPlace(near, near.GetEntityID(), new Vector4(0.0, -200.0, 0.0, 1.0), 0.0);
    let leaving = new TandemLeaving();
    leaving.player = 2u;
    ArrayPush(system.m_leaving, leaving);
    leftovers.Sweep(system, 21.0);
    TandemVmEqualStr(leftovers.Query("why"), "2", "a leaving player's body still there");
    ArrayClear(system.m_leaving);
    leftovers.Sweep(system, 22.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "gone: handed");
    ArrayPush(system.m_leaving, leaving);
    TandemVmAssert(!TandemLeftovers.RemoveNow(near), "a player leaving meanwhile: refused as it was removed");
    TandemVmEqualInt(leftovers.Count(), 1, "still on the list");
  }

  // The dispose gate off: the body stays, said once (`car left behind`).
  public static func TestNoGateLeavesItAndSaysSo() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("noGate", 1);
    let system = VmTandemSystem.Register();
    let car = VmScene.Car(8803ul, t"Vehicle.Test", new Vector4(0.0, -200.0, 0.0, 1.0));
    let leftovers = system.Leftovers();
    leftovers.Add(car.GetEntityID(), 10.0);
    leftovers.Sweep(system, 20.0);
    leftovers.Sweep(system, 21.0);
    TandemVmEqualStr(leftovers.Query("why"), "6", "the dispose gate is off");
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "never handed");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said once");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "car left behind: "), "as car left behind");
  }

  // Every deletion of a vehicle or a character of ours goes the gated way;
  // with the gate off, at once as before.
  public static func TestAVehicleIsDeletedTheGatedWay() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let car = VmScene.Car(8804ul, t"Vehicle.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    let npc = VmScene.Npc(8805ul, t"Character.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    TandemEntities.Delete(car.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 1, "the car handed to the plugin");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 0, "not deleted from the tick");
    TandemEntities.Delete(npc.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("vehiclesGated"), 1, "an NPC is no vehicle");
    TandemVmEqualInt(TandemVmGetInt("bodiesGated"), 1, "the NPC handed over too");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 1, "its scene quiet: deleted");
    TandemVmAssert(TandemEntities.DeleteNow(car), "the plugin's call deletes it");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 2, "through the dynamic entity system");
    TandemVmSetInt("noGate", 1);
    TandemEntities.Delete(car.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("deleted"), 3, "the gate off: at once, as before");
    TandemEntities.Delete(npc.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("deleted"), 4, "an NPC as well");
  }

  // Its scene busy, an NPC's body waits: asked for once however often, no NPC
  // of our world to share meanwhile, hidden on the tick when the plugin says
  // so, once, until it is gone.
  public static func TestABodyWaitingToGoIsNobodys() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let npc = VmScene.Npc(8806ul, t"Character.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    TandemVmAssert(!npcs.IsProxyEntity(npc.GetEntityID()), "an NPC like any other");
    TandemVmAssert(!npcs.VmLooksLikeAProxy(npc), "to the share round too");
    TandemVmEqualInt(npcs.VmUnlistedWith(npc, 100.0), 1, "and to the walk of those no query lists");
    TandemVmSetInt("sceneBusy", 1);
    TandemEntities.Delete(npc.GetEntityID());
    TandemEntities.Delete(npc.GetEntityID());
    TandemVmEqualInt(TandemVmGetInt("bodiesGated"), 1, "handed over once");
    TandemVmEqualInt(TandemVmGetInt("deleted"), 0, "it waits");
    TandemVmAssert(npcs.IsProxyEntity(npc.GetEntityID()), "ours still, on its way out");
    TandemVmAssert(npcs.VmLooksLikeAProxy(npc), "the share round reads the same");
    TandemVmEqualInt(npcs.VmUnlistedWith(npc, 110.0), 0, "so does the walk");
    npcs.VmSuppress(npc);
    TandemVmEqualInt(npcs.VmHeldBack(), 0, "not held back as one of our world: it goes");
    let hiding = new TandemHiding();
    let game = npc.GetGame();
    hiding.Tick(game, 1.0);
    TandemVmEqualInt(hiding.VmHidden(), 0, "a frame or two: left as it is");
    TandemVmSetInt("toHide", 1);
    TandemVmSetInt("leaving hidden", 1);
    TandemVmSetInt("leaving hides", 0);
    hiding.Tick(game, 1.3);
    hiding.Tick(game, 1.4);
    TandemVmEqualInt(hiding.VmHidden(), 1, "hidden once");
    TandemVmEqualInt(TandemVmGetInt("leaving hides"), 1, "its meshes, once");
    // Held out of our V's way before it was to go: that list lets go of it, and
    // the session's end does not show it again.
    let visibility = new TandemVisibility();
    visibility.Start(game);
    visibility.VmTestAbsent(npc, true);
    visibility.End();
    TandemVmEqualInt(TandemVmGetInt("leaving hides"), 1, "not touched as the session ends");
    visibility.VmTestAgain(2.0);
    TandemVmEqualInt(TandemVmGetInt("leaving hides"), 1, "not hidden again while it waits");
    TandemVmEqualInt(visibility.VmTestAbsentCount(), 0, "and off that list");
    TandemVmSetInt("leaving hidden", 0);
    TandemVmSetStr("leaving", "");
    hiding.Tick(game, 1.5);
    TandemVmEqualInt(hiding.VmHidden(), 0, "gone: let go of");
  }

  // One that waits fires nothing, no session on: the game's own shot, which
  // reads the gun's stats first, is not reached.
  public static func TestABodyWaitingToGoFiresNothing() -> Void {
    VmScene.Reset();
    TandemVmSet("GetStatsSystem", new VmAskedStats());
    let npc = VmScene.Npc(8806ul, t"Character.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    let gun = new WeaponObject();
    TandemVmPlace(gun, EntityID.FromHash(8810ul), new Vector4(0.0, -20.0, 1.0, 1.0), 0.0);
    TandemVmAssert(gun.IsAttached(), "a gun in a hand");
    TandemVmSetInt("sceneBusy", 1);
    TandemEntities.Delete(npc.GetEntityID());
    TandemVmSetInt("statsAsked", 0);
    AIWeapon.Fire(npc, gun, 0.0, 0.0, gamedataTriggerMode.SemiAuto);
    TandemVmEqualInt(TandemVmGetInt("statsAsked"), 0, "on its way out: no shot");
    TandemVmSetInt("sceneBusy", 0);
  }

  // Our V's world goes: what the session's end hands over then is forgotten
  // with it, not held past its world.
  public static func TestNothingWaitsPastItsWorld() -> Void {
    VmScene.Reset();
    let npc = VmScene.Npc(8807ul, t"Character.Test", new Vector4(0.0, -20.0, 0.0, 1.0));
    let system = new VmLeavingSystem();
    TandemVmSet("system:TandemSystem", system);
    system.vmBody = npc.GetEntityID();
    TandemVmSetInt("sceneBusy", 1);
    system.VmDetach();
    TandemVmEqualInt(TandemVmGetInt("bodiesGated"), 1, "the session's end handed its body over");
    TandemVmEqualInt(TandemWheels.BodiesLeaving(), 0, "forgotten with its world");
    TandemVmEqualInt(system.VmTestStillWaiting(), 0, "a car somebody sat in as well");
  }
}

// A system whose session's end deletes one body.
public class VmLeavingSystem extends TandemSystem {
  public let vmBody: EntityID;

  private func EndSession(worldStays: Bool) -> Void {
    TandemEntities.Delete(this.vmBody);
    this.DeleteLater(EntityID.FromHash(8899ul));
  }

  private func EndRecording() -> Void {}
}

// What still waits to be deleted, or is marked as going.
@addMethod(TandemSystem)
public func VmTestStillWaiting() -> Int32 {
  return ArraySize(this.m_deleting) + ArraySize(this.m_going);
}

@addMethod(TandemSystem)
public func VmDetach() -> Void {
  this.m_inGame = true;
  this.OnPlayerDetach(null);
}

@addMethod(TandemHiding)
public func VmHidden() -> Int32 {
  return ArraySize(this.m_hidden);
}

// Counts what the game's shot reads of its gun.
public class VmAskedStats extends StatsSystem {
  public func GetStatValue(objID: StatsObjectID, type: gamedataStatType) -> Float {
    TandemVmSetInt("statsAsked", TandemVmGetInt("statsAsked") + 1);
    return 0.0;
  }
}

@addMethod(TandemNpcs)
public func VmLooksLikeAProxy(npc: ref<NPCPuppet>) -> Bool {
  this.LookUp([npc]);
  return this.m_lookProxy[0];
}

@addMethod(TandemNpcs)
public func VmSuppress(npc: ref<NPCPuppet>) -> Void {
  this.Suppress(npc);
}

@addMethod(TandemNpcs)
public func VmHeldBack() -> Int32 {
  return ArraySize(this.m_hiddenIds);
}

// How many the once-a-second walk finds with this one attached.
@addMethod(TandemNpcs)
public func VmUnlistedWith(npc: ref<NPCPuppet>, now: Float) -> Int32 {
  this.m_game = npc.GetGame();
  ArrayClear(this.m_attachedIds);
  ArrayPush(this.m_attachedIds, npc.GetEntityID());
  this.VmTestUnlisted(now);
  return ArraySize(this.m_unlisted);
}

// What a body's meshes do is the engine's: with "leaving hidden", counted.
@wrapMethod(TandemElsewhere)
public static func HideBody(game: GameInstance, body: ref<GameObject>, hide: Bool) -> Void {
  if TandemVmGetInt("leaving hidden") == 0 {
    wrappedMethod(game, body, hide);
  } else if hide {
    TandemVmSetInt("leaving hides", TandemVmGetInt("leaving hides") + 1);
  }
}
