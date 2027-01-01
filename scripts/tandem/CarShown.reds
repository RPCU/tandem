// What a car shows that anyone may change, the same on every game
// (docs/architecture/vehicles.md, "What a car shows"): its trunk and its hood,
// opened by whoever stands there, on any car; on a car a player drives, its
// headlights, its siren and its horn, its driver's. (A street car's lamps,
// horn and doors are its owner's stream: Traffic.reds SignalsOf.)
//
// A car's word is kept by the host as a device's is (devices.md): one arbiter,
// kept for late joiners, the digest over it. The device it names is the
// vehicle (Wheels.reds RefOf), its class TandemCarShown, its value the word:
// a release that does not know it finds no such device and lets it be. The
// doors V gets in by are no part of it: every game opens them for the body it
// sees get in.
public class TandemCarWord {
  public let ref: Uint32;
  // The session's word, and the body it was last put on (one that streams in
  // later gets it then).
  public let word: Int32;
  public let known: Bool;
  public let onBody: EntityID;
  // What our body showed at our last look, looked at again from `from` on (a
  // change of ours under way).
  public let shown: Int32;
  public let seen: Bool;
  public let from: Float;
  // What our V said of it from its seat, for 3 s after it got off (its lights
  // go out then).
  public let ours: Int32;
  public let oursTo: Float;
  // The body in its trunk (an NPC's session id, 0 none): the session's word,
  // what our game has there, and whom we hide for it.
  public let trunk: Int32;
  public let trunkHere: Int32;
  public let hidden: EntityID;
}

public class TandemCarShown {
  private let m_game: GameInstance;
  private let m_words: array<ref<TandemCarWord>>;
  private let m_lastLook: Float;
  // The car whose trunk is up for its storage.
  private let m_storage: wref<VehicleObject>;

  public static func New(game: GameInstance) -> ref<TandemCarShown> {
    let shown = new TandemCarShown();
    shown.m_game = game;
    return shown;
  }

  public static func Class() -> CName {
    return n"TandemCarShown";
  }

  // The body in its trunk, told the same way: the value is the NPC.
  public static func TrunkClass() -> CName {
    return n"TandemCarTrunk";
  }

  // ---- the word: 1 trunk, 2 hood, 4 headlights, 8 high beams, 16 siren's
  // lights, 32 its sound, 64 horn, 128 to 1024 its windows down (by
  // door), 2048 its crystal dome ----

  // What anyone changes; the rest is the driver's, but for the window of the
  // seat our V holds (it leans out of it).
  public static func Everyones() -> Int32 {
    return 3;
  }

  public static func WindowOf(seat: CName) -> Int32 {
    switch seat {
      case n"seat_front_left":
        return 128;
      case n"seat_front_right":
        return 256;
      case n"seat_back_left":
        return 512;
      case n"seat_back_right":
        return 1024;
      default:
        return 0;
    }
  }

  // Our word for a car whose body shows `shown` (`before`: at our last look),
  // with the session's `word` (0: none yet): what changed here of what is ours
  // to change; the rest is the session's.
  public static func Says(shown: Int32, before: Int32, word: Int32, ours: Int32) -> Int32 {
    let changed = (shown ^ before) & ours;
    return (word & (4095 ^ changed)) | (shown & changed);
  }

  // script logic: each bit read off the engine's own state, no rule
  private static func Read(car: ref<VehicleObject>) -> Int32 {
    let ps = car.GetVehiclePS();
    if !IsDefined(ps) {
      return 0;
    }
    let word = Equals(ps.GetDoorState(EVehicleDoor.trunk), VehicleDoorState.Open) ? 1 : 0;
    word += Equals(ps.GetDoorState(EVehicleDoor.hood), VehicleDoorState.Open) ? 2 : 0;
    let mode = TandemTraffic.LightMode(car);
    word += mode > 0 ? 4 : 0;
    word += mode > 1 ? 8 : 0;
    word += ps.GetSirenLightsState() ? 16 : 0;
    word += ps.GetSirenSoundsState() ? 32 : 0;
    word += TandemTraffic.HornOn(car) ? 64 : 0;
    let door = 0;
    let bit = 128;
    while door < 4 {
      word += Equals(ps.GetWindowState(IntEnum<EVehicleDoor>(door)), EVehicleWindowState.Open) ? bit : 0;
      bit *= 2;
      door += 1;
    }
    word += ps.GetCrystalDomeState() ? 2048 : 0;
    return word;
  }

  // The session's word on our body: what differs, by the game's own means.
  // `ours`: what our V says of it, left as it is.
  private static func Put(car: ref<VehicleObject>, shown: Int32, word: Int32, ours: Int32) -> Void {
    let turned = (shown ^ word) & (4095 ^ (ours & 4092));
    if (turned & 3) != 0 {
      // (The street's doors: 256 << door, the trunk the fifth, the hood the
      // sixth.)
      TandemTraffic.TurnDoors(car, (shown & 3) * 4096, (word & 3) * 4096);
    }
    TandemCarShown.PutGlass(car, turned, word);
    if (turned & 12) != 0 {
      TandemTraffic.PutLights(car, (word & 8) != 0 ? 2 : (word & 4) != 0 ? 1 : 0);
    }
    let component = car.GetVehicleComponent();
    if (turned & 48) != 0 && IsDefined(component) {
      component.ToggleLightsAndSirens((word & 16) != 0, (word & 32) != 0);
    }
    if (turned & 64) != 0 {
      car.ToggleHorn((word & 64) != 0);
    }
  }

  // Its windows, by the game's own events for them, and its dome (the quests').
  private static func PutGlass(car: ref<VehicleObject>, turned: Int32, word: Int32) -> Void {
    let ps = car.GetVehiclePS();
    let events = GameInstance.GetPersistencySystem(car.GetGame());
    for seat in [n"seat_front_left", n"seat_front_right", n"seat_back_left", n"seat_back_right"] {
      let bit = TandemCarShown.WindowOf(seat);
      if (turned & bit) != 0 {
        if (word & bit) != 0 {
          let down = new VehicleWindowOpen();
          down.slotID = seat;
          events.QueuePSEvent(ps.GetID(), ps.GetClassName(), down);
        } else {
          let up = new VehicleWindowClose();
          up.slotID = seat;
          events.QueuePSEvent(ps.GetID(), ps.GetClassName(), up);
        }
      }
    }
    if (turned & 2048) != 0 {
      let dome = new VehicleQuestCrystalDomeEvent();
      dome.toggle = (word & 2048) != 0;
      dome.removeQuestControl = true;
      events.QueuePSEvent(ps.GetID(), ps.GetClassName(), dome);
    }
  }

  // ---- the session ----

  // The vehicle named as a device: high up, where no placed entity's id is.
  private static func Entity(ref: Uint32) -> EntityID {
    return EntityID.FromHash(8791026472627208192ul + Cast<Uint64>(ref));
  }

  private static func RefOf(entity: EntityID) -> Uint32 {
    return Cast<Uint32>(EntityID.ToHash(entity) - 8791026472627208192ul);
  }

  private func Find(ref: Uint32) -> ref<TandemCarWord> {
    for car in this.m_words {
      if car.ref == ref {
        return car;
      }
    }
    if ArraySize(this.m_words) >= 256 {
      ArrayErase(this.m_words, 0);
    }
    let car = new TandemCarWord();
    car.ref = ref;
    ArrayPush(this.m_words, car);
    return car;
  }

  public static func Takes(game: GameInstance, event: TandemDeviceEvent, host: Bool) -> Bool {
    let system = TandemSystem.Of(game);
    let wheels = TandemWheelsSync.Of(game);
    return IsDefined(system) && IsDefined(wheels) && wheels.Shown().OnDevice(event, host, system);
  }

  // Devices.reds HandleEvents: one of ours (true: taken). The host's word (1),
  // or, on the host, a guest's (3), which is everyone's from here.
  public func OnDevice(event: TandemDeviceEvent, host: Bool, system: ref<TandemSystem>) -> Bool {
    let trunk = Equals(event.cls, TandemCarShown.TrunkClass());
    if NotEquals(event.cls, TandemCarShown.Class()) && !trunk {
      return false;
    }
    if event.kind != 1 && event.kind != 3 || NotEquals(event.kind == 3, host) {
      return true;
    }
    let car = this.Find(TandemCarShown.RefOf(event.entity));
    if trunk {
      car.trunk = event.value;
      if host {
        TandemNative.ReportDevice(event.entity, event.cls, 1, 0, event.value, event.player);
      }
      TandemNative.Log(s"car: vehicle \(car.ref)'s trunk \(event.value != 0 ? s"holds npc \(event.value)" : "holds nobody"), player \(event.player)'s doing");
      this.FitTrunk(car);
      return true;
    }
    car.word = event.value & 4095;
    car.known = true;
    car.onBody = EntityID.FromHash(0ul);
    if host {
      TandemNative.ReportDevice(event.entity, event.cls, 1, 0, car.word, event.player);
    }
    TandemNative.LogDebug(s"car: vehicle \(car.ref) shows \(car.word) (1 trunk, 2 hood, 4 lights, 8 high, 16 siren, 32 its sound, 64 horn, 128 on the windows, 2048 the dome), player \(event.player)'s doing");
    this.Fit(car, system);
    return true;
  }

  // The session's word on its body, once there is one.
  private func Fit(car: ref<TandemCarWord>, system: ref<TandemSystem>) -> Void {
    let body = this.BodyOf(car.ref, system);
    if !car.known || !IsDefined(body) || !body.IsAttached() || car.onBody == body.GetEntityID() {
      return;
    }
    car.onBody = body.GetEntityID();
    TandemCarShown.Put(body, TandemCarShown.Read(body), car.word, this.OursOf(body));
    // (Its doors and lamps are on their way: looked at anew after.)
    car.seen = false;
    car.from = this.m_lastLook + 1.5;
  }

  // Who lies in a trunk by the session's word is out of sight here (the engine's
  // own mount is on the game that put it there: a body mounted in a copy that is
  // deleted later is not worth the risk), and seen again as it is taken out.
  private func FitTrunk(car: ref<TandemCarWord>) -> Void {
    let lies = car.trunk != 0 && car.trunk != car.trunkHere ? TandemTakedowns.ProxyEntity(this.m_game, Cast<Uint32>(car.trunk)) : EntityID.FromHash(0ul);
    if lies == car.hidden {
      return;
    }
    if EntityID.IsDefined(car.hidden) {
      TandemVisibility.Absent(this.m_game, GameInstance.FindEntityByID(this.m_game, car.hidden) as GameObject, false);
    }
    car.hidden = lies;
    if EntityID.IsDefined(lies) {
      TandemVisibility.Absent(this.m_game, GameInstance.FindEntityByID(this.m_game, lies) as GameObject, true);
    }
  }

  // The NPC our game has in this car's trunk (0: none, or none of the session's).
  private func InTrunk(body: ref<VehicleObject>) -> Int32 {
    let slot: MountingSlotId;
    slot.id = n"trunk_body";
    let info = GameInstance.GetMountingFacility(this.m_game).GetMountingInfoSingleWithIds(EntityID.FromHash(0ul), body.GetEntityID(), slot);
    let system = TandemSystem.Of(this.m_game);
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    return IsDefined(npcs) && EntityID.IsDefined(info.childId) ? Cast<Int32>(npcs.NpcOf(info.childId)) : 0;
  }

  // Our V put a body in, or took it out.
  private func LookTrunk(body: ref<VehicleObject>, car: ref<TandemCarWord>, host: Bool) -> Void {
    let lies = this.InTrunk(body);
    if lies == car.trunkHere {
      return;
    }
    car.trunkHere = lies;
    if lies != car.trunk {
      car.trunk = lies;
      this.Tell(car.ref, TandemCarShown.TrunkClass(), lies, host);
    }
    this.FitTrunk(car);
  }

  private func Tell(ref: Uint32, cls: CName, value: Int32, host: Bool) -> Void {
    if host {
      TandemNative.ReportDevice(TandemCarShown.Entity(ref), cls, 1, 0, value, TandemNative.You());
    } else {
      TandemNative.UseDevice(TandemCarShown.Entity(ref), cls, 1, 0, value);
    }
  }

  // The session is over: whoever we hid is seen.
  public func End() -> Void {
    for car in this.m_words {
      car.trunk = 0;
      this.FitTrunk(car);
    }
  }

  private func BodyOf(ref: Uint32, system: ref<TandemSystem>) -> ref<VehicleObject> {
    let wheels = TandemWheelsSync.Of(this.m_game);
    return IsDefined(wheels) ? wheels.BodyOf(ref, system) : null;
  }

  // What of this car is our V's to say now.
  private func OursOf(body: ref<VehicleObject>) -> Int32 {
    let player = GetPlayer(this.m_game);
    let car: wref<VehicleObject>;
    if !IsDefined(player) || !VehicleComponent.GetVehicle(this.m_game, player, car) || !IsDefined(car) || car.GetEntityID() != body.GetEntityID() {
      return TandemCarShown.Everyones();
    }
    // (The driver's: all but the other seats' windows.)
    if VehicleComponent.IsDriver(this.m_game, player) {
      return 2303;
    }
    let slot = n"None";
    VehicleComponent.GetMountedSlotName(this.m_game, player, slot);
    return TandemCarShown.Everyones() + TandemCarShown.WindowOf(slot);
  }

  // Four times a second: the cars our V may have touched, those within 8 m
  // and the one it drives.
  public func Tick(now: Float, host: Bool, system: ref<TandemSystem>) -> Void {
    if now - this.m_lastLook < 0.25 && now >= this.m_lastLook {
      return;
    }
    this.m_lastLook = now;
    for car in this.m_words {
      this.Fit(car, system);
      // (Its body may come, or come back, later.)
      if car.trunk != 0 || EntityID.IsDefined(car.hidden) {
        this.FitTrunk(car);
      }
    }
    let player = GetPlayer(this.m_game);
    let wheels = TandemWheelsSync.Of(this.m_game);
    if !IsDefined(player) || !IsDefined(wheels) {
      return;
    }
    this.Storage();
    let at = player.GetWorldPosition();
    let bodies: array<ref<VehicleObject>>;
    let own = wheels.OurLast();
    if IsDefined(own) {
      ArrayPush(bodies, own);
    }
    for other in system.PuppetPlayers() {
      let copy = TandemTraffic.Body(this.m_game, system.LastCarOf(other));
      if IsDefined(copy) {
        ArrayPush(bodies, copy);
      }
    }
    let traffic = system.Traffic();
    if IsDefined(traffic) {
      traffic.BodiesNear(at, 8.0, bodies);
    }
    for body in bodies {
      let ours = this.OursOf(body);
      if ours != TandemCarShown.Everyones() || Vector4.Distance(body.GetWorldPosition(), at) < 8.0 {
        this.Look(body, wheels.RefOf(body, system), ours, now, host);
      }
    }
  }

  // A car's storage in use by our V: its trunk up meanwhile (the game shows the
  // storage's screen and leaves the trunk shut, ActionPlayerTrunk), seen by all.
  // One that was up already stays up.
  private func Storage() -> Void {
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().StorageBlackboard);
    let uses = TandemMenus.StashOpen(this.m_game);
    let car: wref<VehicleObject> = null;
    if uses && IsDefined(board) {
      let data = FromVariant<ref<StorageUserData>>(board.GetVariant(GetAllBlackboardDefs().StorageBlackboard.StorageData));
      if IsDefined(data) {
        car = data.storageObject as VehicleObject;
      }
    }
    if IsDefined(car) && !IsDefined(this.m_storage) {
      if (TandemCarShown.Read(car) & 1) == 0 {
        this.m_storage = car;
        TandemTraffic.TurnDoors(car, 0, 4096);
      }
    } else if !uses && IsDefined(this.m_storage) {
      TandemTraffic.TurnDoors(this.m_storage, 4096, 0);
      this.m_storage = null;
    }
  }

  private func Look(body: ref<VehicleObject>, ref: Uint32, says: Int32, now: Float, host: Bool) -> Void {
    if ref == 0u {
      return;
    }
    let car = this.Find(ref);
    this.LookTrunk(body, car, host);
    if now < car.from {
      return;
    }
    if says != TandemCarShown.Everyones() {
      car.ours = says;
      car.oursTo = now + 3.0;
    }
    let ours = now < car.oursTo ? car.ours : says;
    let shown = TandemCarShown.Read(body);
    // A car first looked at: as it is, but for what is ours as we sit in it,
    // said against the session's word.
    let seated = ours & 4092;
    let before = car.seen ? car.shown : (shown & (4095 ^ seated)) | (car.word & seated);
    car.seen = true;
    car.shown = shown;
    let word = TandemCarShown.Says(shown, before, car.word, ours);
    if word == car.word {
      return;
    }
    car.word = word;
    car.known = true;
    car.onBody = body.GetEntityID();
    TandemNative.LogDebug(s"car: vehicle \(ref) shows \(word) now, our V's doing");
    this.Tell(ref, TandemCarShown.Class(), word, host);
  }
}
