// Test commands for the seat behind a bike's rider with and without a session
// (PillionSeat.reds; scenario bike-alone): a bike beside our V, V on it as
// the game's prompt puts it there, knocked off it, and what the game finds
// of our seat meanwhile. "vehicle pillion solo WHAT".
public abstract class TandemPillionTest {
  // script logic: a test command's dispatch, no co-op rule
  public static func Solo(system: ref<TandemSystem>, what: String) -> Void {
    let game = system.GetGameInstance();
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    if StrBeginsWith(what, "Vehicle.") {
      TandemPillionTest.Spawn(system, player, what, false);
      return;
    }
    if StrBeginsWith(what, "streams Vehicle.") {
      // One that goes with its place, as the world's own do.
      TandemPillionTest.Spawn(system, player, StrAfterFirst(what, "streams "), true);
      return;
    }
    if Equals(what, "own") {
      // Our own called one, from wherever our V stands: with no pilot, which
      // locks saving until the game ends (pair-pillion-save).
      let ours = TandemSummons.OurCar(game);
      if IsDefined(ours) {
        TandemVehicles.Seat(game, player, ours, TandemPillion.RiderSlot());
      }
      TandemNative.Log(s"vehicle pillion solo own: \(IsDefined(ours) ? TandemNames.Of(ours.GetRecordID()) : "none called")");
      return;
    }
    let bike = GameInstance.FindEntityByID(game, system.m_pillionTestBike) as BikeObject;
    if !IsDefined(bike) && Equals(what, "gone") && EntityID.IsDefined(system.m_pillionTestBike) {
      // (a car: crowd-car)
      TandemEntities.Delete(system.m_pillionTestBike);
      system.m_pillionTestBike = EntityID.FromHash(0ul);
      TandemNative.Log("vehicle pillion solo gone: the car of the test");
      return;
    }
    if !IsDefined(bike) {
      TandemNative.Log("vehicle pillion solo: no bike of the test here");
      return;
    }
    if Equals(what, "on") {
      let info: MountingInfo;
      info.parentId = bike.GetEntityID();
      info.childId = player.GetEntityID();
      info.slotId.id = TandemPillion.RiderSlot();
      let request = new MountingRequest();
      request.lowLevelMountingInfo = info;
      request.preservePositionAfterMounting = true;
      request.mountData = new MountEventData();
      request.mountData.mountEventOptions = new MountEventOptions();
      GameInstance.GetMountingFacility(game).Mount(request);
    } else if Equals(what, "knock") {
      // Over every bike's KnockOffForce (13): the game's own crash
      // (CollisionExitingDecisions).
      bike.AddCollisionForce(bike.GetWorldForward() * -20.0);
    } else if Equals(what, "gone") {
      TandemEntities.Delete(system.m_pillionTestBike);
      system.m_pillionTestBike = EntityID.FromHash(0ul);
    }
    TandemPillionTest.Say(system, player, bike, what);
  }

  // (test) "vehicle pillion gone": the copy of the bike a partner sits on
  // removed as every body of ours is: our V on it is let out first
  // (Aboard.reds).
  public static func Gone(system: ref<TandemSystem>) -> Void {
    let puppets = system.m_puppets;
    for puppet in puppets {
      let bike = GameInstance.FindEntityByID(system.GetGameInstance(), puppet.seatedIn) as BikeObject;
      if IsDefined(bike) {
        TandemNative.Log(s"vehicle pillion gone: player \(puppet.player)'s bike, with our seat \(TandemPillion.Has(bike)), our V behind it \(TandemPillion.Behind(system.GetGameInstance(), GetPlayer(system.GetGameInstance())))");
        TandemEntities.Delete(puppet.seatedIn);
        return;
      }
    }
    TandemNative.Log("vehicle pillion gone: no partner on a bike");
  }

  // Which of our own systems refuse a save now: the game names them all
  // "Script" (a trade's and a homecoming's named locks are not asked here).
  public static func OurLocks(system: ref<TandemSystem>) -> String {
    let story = TandemStorySystem.Get(system.GetGameInstance());
    return s"pilot or a test game \(TandemPilotNative.SavesLocked()), session \(system.IsSavingLocked()), story or a lent vehicle \(IsDefined(story) && story.IsSavingLocked())";
  }

  // (test, crowd-car) "vehicle inside": the people on foot whose feet are in
  // the body of the vehicle of the test (`vehicle pillion solo RECORD`), else
  // of the one our V sits in: its middle, 1.5 m wide and 3.6 long; and how
  // many are within 3 and 20 m of it. On its level: feet no more than 0.8 m
  // over or under its own (2.5 m counted one of the floor below, or a body
  // nobody saw, going to and fro in it for 80 s, 2026-12-27).
  // script logic: a test command's count, no co-op rule
  public static func Inside(system: ref<TandemSystem>) -> Void {
    let game = system.GetGameInstance();
    let car = GameInstance.FindEntityByID(game, system.m_pillionTestBike) as VehicleObject;
    if !IsDefined(car) {
      let mounted: wref<VehicleObject>;
      if VehicleComponent.GetVehicle(game, GetPlayer(game), mounted) {
        car = mounted;
      }
    }
    if !IsDefined(car) {
      TandemNative.Log("vehicle inside: no vehicle");
      return;
    }
    let inside = 0;
    let near = 0;
    let around = 0;
    let who = "";
    let all = GameInstance.GetEntityList(game);
    for entity in all {
      let npc = entity as NPCPuppet;
      if IsDefined(npc) && !VehicleComponent.IsMountedToVehicle(game, npc.GetEntityID()) && ScriptedPuppet.IsAlive(npc) {
        let at = TandemVehicles.InCar(car, npc.GetWorldPosition());
        let flat = SqrtF(at.X * at.X + at.Y * at.Y);
        if AbsF(at.Z) < 0.8 && flat < 20.0 {
          around += 1;
          near += flat < 3.0 ? 1 : 0;
          if AbsF(at.X) < 0.75 && AbsF(at.Y) < 1.8 {
            inside += 1;
            who += s" \(EntityID.ToDebugStringDecimal(npc.GetEntityID())) at \(FloatToStringPrec(at.X, 1)) \(FloatToStringPrec(at.Y, 1)) \(FloatToStringPrec(at.Z, 1)) (\(NameToString(npc.GetCurrentAppearanceName())), away \(TandemVisibility.IsAway(npc)))";
          }
        }
      }
    }
    TandemNative.Log(s"vehicle inside: \(inside) in it, \(near) within 3 m, \(around) within 20 m\(who)");
  }

  // Beside our V, as any bike of the world.
  private static func Spawn(system: ref<TandemSystem>, player: ref<PlayerPuppet>, record: String, streams: Bool) -> Void {
    let at = player.GetWorldPosition();
    let ahead = player.GetWorldForward();
    let spec = new DynamicEntitySpec();
    spec.recordID = TDBID.Create(record);
    spec.position = Vector4(at.X + ahead.X * 2.5, at.Y + ahead.Y * 2.5, at.Z + 0.3, 1.0);
    spec.alwaysSpawned = !streams;
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.spawnInView = true;
    spec.active = true;
    ArrayPush(spec.tags, n"Tandem.Probe");
    system.m_pillionTestBike = TandemEntities.Create(spec);
    TandemNative.Log(s"vehicle pillion solo: \(record) spawning (\(EntityID.IsDefined(system.m_pillionTestBike)))");
  }

  // What the game's own searches find: the seats of its record, the first
  // free one, whether anyone sits in ours; and our prompt's answer (0: the
  // game's own).
  private static func Say(system: ref<TandemSystem>, player: ref<PlayerPuppet>, bike: ref<BikeObject>, what: String) -> Void {
    let game = system.GetGameInstance();
    let seats: array<wref<VehicleSeat_Record>>;
    VehicleComponent.GetSeats(game, bike, seats);
    let first = n"None";
    let free = VehicleComponent.GetFirstAvailableSlot(game, bike, first);
    let mine = n"None";
    VehicleComponent.GetMountedSlotName(game, player, mine);
    let adjacent = VehicleComponent.IsSlotAvailable(game, bike, TandemPillion.Slot());
    let offer = TandemPillion.Asks(game, bike, TandemPillion.RiderSlot(), true);
    TandemNative.Log(s"vehicle pillion solo \(what): our V in \(NameToString(mine)); our seat \(TandemPillion.Has(bike)), its record's seats \(ArraySize(seats)), a free one \(free ? NameToString(first) : "none"), ours found free by the game \(adjacent), someone in it \(VehicleComponent.IsSlotOccupied(game, bike.GetEntityID(), TandemPillion.Slot())), our prompt's answer \(offer)");
  }
}

// (test) The game's own word on a save asked by "vehicle pillion save".
public class TandemPillionSaved extends IScriptable {
  // job thread safe: it only logs
  protected cb func OnSavingComplete(success: Bool, locks: array<gameSaveLock>) -> Bool {
    let names = "";
    for lock in locks {
      names += s" \(EnumValueToString("gameSaveLockReason", Cast<Int64>(EnumInt(lock.reason))))";
    }
    TandemNative.Log(s"vehicle pillion save: the game says the save \(success ? "was written" : "failed") (locks:\(StrLen(names) > 0 ? names : " none"))");
    return false;
  }
}
