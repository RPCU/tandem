// Test commands for the seat behind a bike's rider with no session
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
      TandemPillionTest.Spawn(system, player, what);
      return;
    }
    let bike = GameInstance.FindEntityByID(game, system.m_pillionTestBike) as BikeObject;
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

  // Beside our V, as any bike of the world: built with our seat or not.
  private static func Spawn(system: ref<TandemSystem>, player: ref<PlayerPuppet>, record: String) -> Void {
    let at = player.GetWorldPosition();
    let ahead = player.GetWorldForward();
    let spec = new DynamicEntitySpec();
    spec.recordID = TDBID.Create(record);
    spec.position = Vector4(at.X + ahead.X * 2.5, at.Y + ahead.Y * 2.5, at.Z + 0.3, 1.0);
    spec.alwaysSpawned = true;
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
    TandemNative.Log(s"vehicle pillion solo \(what): our V in \(NameToString(mine)); built with our seat \(TandemPillion.Has(bike)), its record's seats \(ArraySize(seats)), a free one \(free ? NameToString(first) : "none"), ours found free by the game \(adjacent), someone in it \(VehicleComponent.IsSlotOccupied(game, bike.GetEntityID(), TandemPillion.Slot())), our prompt's answer \(offer)");
  }
}
