// Garages (docs/architecture/garage.md). Each player's garage is their own:
// a guest summons its own vehicles in the host's world by the game's own
// call (nothing of ours is in the way), and the game that moves a vehicle
// owns it (Vehicles.reds).
//
// What a quest, a gig or a fixer puts in the host's garage while a guest
// takes part is the guest's too, once: the game unlocks a vehicle from a
// quest node (never a reward record, never a script), so the host's game
// watches its own garage and tells the guests that took part
// (VehicleUnlock, by the reward rule); the guest's game notes it in its
// ledger, which lives in its own save. A car the host buys is the host's
// alone. By default the guest's own garage is not touched ("credited"):
// quests can test for a vehicle (questVehicleAvailable_ConditionType) and
// the autofixer goes by its own ownership facts, so unlocking one early is
// the user's call: tandem.ini vehicle_rewards = keep.
//
// Not yet checked in game (scenario garage-guest).

public class TandemGarage {
  private let m_game: GameInstance;
  // Host: our garage as last seen (first seen: nothing is news), and when we
  // last bought a vehicle (what arrives then is a purchase).
  private let m_known: array<TweakDBID>;
  private let m_seen: Bool;
  private let m_last: Float;
  private let m_boughtAt: Float;
  // The car we summoned, as last logged.
  private let m_summoned: EntityID;
  private let m_now: Float;
  // (test) The vehicle `garage armed` or `garage bike` unlocked for this game run (none:
  // TDBID.None()): locked again by the next test reset, never shared.
  private let m_lent: TweakDBID;
  // (test) The active vehicles before `garage armed` or `garage bike` made
  // another one active: its type and each type's, put back at the next
  // test reset (ReturnLent).
  private let m_activeSaved: Bool;
  private let m_activeType: gamedataVehicleType;
  private let m_activeCar: PlayerVehicle;
  private let m_activeBike: PlayerVehicle;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    this.m_boughtAt = -1000.0;
  }

  // Our own garage: the records of the vehicles unlocked in it.
  public static func Unlocked(game: GameInstance) -> array<TweakDBID> {
    let vehicles: array<PlayerVehicle>;
    let out: array<TweakDBID>;
    GameInstance.GetVehicleSystem(game).GetPlayerUnlockedVehicles(vehicles);
    for vehicle in vehicles {
      if TDBID.IsValid(vehicle.recordID) {
        ArrayPush(out, vehicle.recordID);
      }
    }
    return out;
  }

  // The garage's id of one of our cars: its record and the name the garage
  // keeps for it (PlayerVehicle.name; GarageVehicleID.Resolve takes the
  // record's name, which only another mod gives; [2.5-untested]). Not in
  // our garage: the record alone.
  public static func IdOf(game: GameInstance, record: TweakDBID) -> GarageVehicleID {
    let id = Cast<GarageVehicleID>(record);
    let vehicles: array<PlayerVehicle>;
    GameInstance.GetVehicleSystem(game).GetPlayerVehicles(vehicles);
    for vehicle in vehicles {
      if vehicle.recordID == record {
        id.name = vehicle.name;
      }
    }
    return id;
  }

  // Our V bought a vehicle (the autofixer's purchase, wrapped below).
  public func Bought() -> Void {
    this.m_boughtAt = this.m_now;
    TandemNative.Log("garage: we bought a vehicle: ours alone");
  }

  // Once a second, every game: our summoned car, said once (the scenarios
  // read it); host: a vehicle new in our garage goes to the guests that
  // took part in its quest.
  public func Tick(now: Float, host: Bool) -> Void {
    this.m_now = now;
    if now - this.m_last < 1.0 {
      return;
    }
    this.m_last = now;
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return;
    }
    let board = GameInstance.GetBlackboardSystem(this.m_game).Get(GetAllBlackboardDefs().VehicleSummonData);
    if IsDefined(board) {
      let summoned = board.GetEntityID(GetAllBlackboardDefs().VehicleSummonData.SummonedVehicleEntityID);
      if summoned != this.m_summoned {
        this.m_summoned = summoned;
        let car = GameInstance.FindEntityByID(this.m_game, summoned) as VehicleObject;
        if IsDefined(car) {
          TandemNative.Log(s"garage: our \(TandemNames.Of(car.GetRecordID())) is here, \(Vector4.Distance(car.GetWorldPosition(), player.GetWorldPosition())) m from our V");
        }
      }
    }
    if !host {
      this.m_seen = false;
      return;
    }
    let now_ = TandemGarage.Unlocked(this.m_game);
    if this.m_seen {
      for vehicle in now_ {
        if !ArrayContains(this.m_known, vehicle) {
          if vehicle == this.m_lent {
            TandemNative.Log(s"garage: \(TandemNames.Of(vehicle)) is new in our garage: lent for a test, not shared");
          } else if now - this.m_boughtAt < 30.0 {
            TandemNative.Log(s"garage: \(TandemNames.Of(vehicle)) is new in our garage: bought, not shared");
          } else {
            let at = player.GetWorldPosition();
            let told = TandemStory.VehicleUnlocked(vehicle, at.X, at.Y, at.Z);
            TandemNative.Log(s"garage: \(TandemNames.Of(vehicle)) is new in our garage: \(told) guest(s) that took part are told");
          }
        }
      }
    }
    this.m_known = now_;
    this.m_seen = true;
  }

  // Guest: the host's quest gave a vehicle while we took part. True when
  // our ledger changed (the caller stores it for the next save).
  public func Earned(vehicle: TweakDBID, questHash: Uint32, host: String) -> Bool {
    let system = GameInstance.GetVehicleSystem(this.m_game);
    let name = TandemNames.Of(vehicle);
    let owned = system.IsVehiclePlayerUnlocked(vehicle);
    if !TandemStory.CarryVehicle(vehicle, questHash, owned) {
      TandemNative.Log(s"garage: \(name) with \(host): credited already");
      return false;
    }
    if owned {
      TandemNative.Log(s"garage: \(name) with \(host) (quest \(questHash)): credited; it is in our garage already");
      return true;
    }
    if !TandemStory.VehicleRewardsKept() {
      TandemNative.Log(s"garage: \(name) with \(host) (quest \(questHash)): credited (vehicle_rewards = keep to unlock it in our own garage)");
      TandemCoop.Notice(this.m_game, "Garage-Credited", host);
      return true;
    }
    // Ours too, for good: the game's own garage call (Codeware's by-record
    // form of it), once.
    let ok = system.EnablePlayerVehicleID(vehicle, true);
    if ok {
      TandemStory.CarryVehicleKept(vehicle);
      TandemCoop.Notice(this.m_game, "Garage-Kept", host);
    }
    TandemNative.Log(s"garage: \(name) with \(host) (quest \(questHash)): unlocked in our own garage (\(ok))");
    return true;
  }

  // tools/game.sh cmd garage | garage summon [other] | garage dismiss
  public func Command(command: String) -> Void {
    let system = GameInstance.GetVehicleSystem(this.m_game);
    let player = GetPlayer(this.m_game);
    if Equals(command, "garage summon") {
      // As the hotkey does (QuickSlotsManager.SummonActiveVehicle): the
      // active vehicle's type, not none (asked so, the engine said false and
      // summoned all the same, 2026-11-28).
      let slots = IsDefined(player) ? player.GetQuickSlotsManager() : null;
      // False is the engine's answer to a car already out (it honks where it
      // stands: the summon ends AlreadySummoned) or on its cooldown.
      let type = IsDefined(slots) ? slots.GetActiveVehicleType() : gamedataVehicleType.Car;
      let cooldown = system.IsActivePlayerVehicleOnCooldown(type);
      let out = IsDefined(TandemSummons.OurCar(this.m_game));
      let asked = IsDefined(slots) ? system.SpawnActivePlayerVehicle(type) : system.SpawnActivePlayerVehicle();
      TandemNative.Log(s"garage: summon asked (\(asked)), on cooldown \(cooldown), our car out before \(out)");
    } else if Equals(command, "garage summon other") {
      // (test) another car of our garage summoned as the vehicle wheel does
      // (SetActiveVehicle, then the active vehicle's summon): a real
      // arrival while ours is out (garage-summon-host; the same car again
      // is the engine's false, AlreadySummoned).
      let slots = IsDefined(player) ? player.GetQuickSlotsManager() : null;
      let ours = TandemSummons.OurCar(this.m_game);
      let current = IsDefined(ours) ? ours.GetRecordID() : TDBID.None();
      let vehicles: array<PlayerVehicle>; // assigned on every path
      system.GetPlayerUnlockedVehicles(vehicles);
      let picked = -1;
      let i = 0;
      while i < ArraySize(vehicles) && picked < 0 {
        let v = vehicles[i];
        // Only one the wheel makes active (its record's CanBeActiveVehicle,
        // as VehiclesManagerDataHelper.GetVehicles reads it): another is
        // summoned by record there, and SetActiveVehicle leaves ours active.
        let record = TweakDBInterface.GetVehicleRecord(v.recordID);
        if v.isUnlocked && Equals(v.vehicleType, gamedataVehicleType.Car) && v.recordID != current && IsDefined(record) && record.CanBeActiveVehicle() {
          picked = i;
        }
        i += 1;
      }
      if picked < 0 || !IsDefined(slots) {
        TandemNative.Log(s"garage: no other car of ours to summon (\(ArraySize(vehicles)) in our garage)");
      } else {
        let other = vehicles[picked];
        slots.SetActiveVehicle(other);
        let cooldown = system.IsActivePlayerVehicleOnCooldown(other.vehicleType);
        let asked = system.SpawnActivePlayerVehicle(other.vehicleType);
        TandemNative.Log(s"garage: summon of our other car \(TandemNames.Of(other.recordID)) asked (\(asked)), on cooldown \(cooldown), our \(TandemNames.Of(current)) out before \(IsDefined(ours))");
      }
    } else if Equals(command, "garage armed") || StrBeginsWith(command, "garage bike") {
      this.ChooseArmed(system, player, StrBeginsWith(command, "garage bike"), StringToName(StrAfterFirst(command, "garage bike ")));
    } else if Equals(command, "garage lent saved") {
      // (test) saving allowed with the lent vehicle: for a scenario that puts
      // the instance's saves back itself (pair-pillion-save).
      TandemNative.Log(s"garage: saves may hold \(TDBID.IsValid(this.m_lent) ? s"the lent \(TandemNames.Of(this.m_lent))" : "everything: nothing is lent")");
      this.m_lent = TDBID.None();
    } else if Equals(command, "garage dismiss") {
      // (test) our summoned car sent away, as the garage does when another
      // is called: a summon after it is a real one (garage-summon-host).
      let car = TandemSummons.OurCar(this.m_game);
      if IsDefined(car) {
        // The garage's id with the name the garage keeps (a bare cast left
        // the name empty: the car stayed, 2026-11-28).
        let name = TandemNames.Of(car.GetRecordID());
        let id = TandemGarage.IdOf(this.m_game, car.GetRecordID());
        system.DespawnPlayerVehicle(id);
        TandemNative.Log(s"garage: our \(name) sent away (id \(NameToString(id.name)), \(TandemNames.Of(id.recordID))); out after: \(IsDefined(TandemSummons.OurCar(this.m_game)))");
        let check = new TandemDismissCheck();
        check.game = this.m_game;
        check.record = name;
        GameInstance.GetDelaySystem(this.m_game).DelayCallback(check, 2.0, false);
      } else {
        TandemNative.Log("garage: no car of ours out to send away");
      }
    }
    let restricted = IsDefined(player) && VehicleSystem.IsSummoningVehiclesRestricted(this.m_game);
    let earned = TandemStory.CarryVehicles();
    let kept = 0;
    for vehicle in earned {
      if TandemStory.CarryVehicleIsKept(vehicle) {
        kept += 1;
      }
    }
    let unlocked = TandemGarage.Unlocked(this.m_game);
    TandemNative.Log(s"garage: \(ArraySize(unlocked)) vehicles in our garage, summon \(restricted ? "restricted" : "allowed"); earned in co-op \(ArraySize(earned)) (\(kept) kept in our garage; vehicle_rewards = \(TandemStory.VehicleRewardsKept() ? "keep" : "credit"))");
  }

  // (test) garage armed: an armed car of our garage (its guns mounted,
  // MountsWeapons) made the active vehicle, as the vehicle wheel does, so
  // the next summon calls it (gunner-turret, through take_car). A test
  // save with none unlocked gets the first locked one for this game run, by
  // the garage's own unlock (Codeware's by-record EnablePlayerVehicle, the
  // call a quest's questEnablePlayerVehicle node makes): locked again by
  // the next test reset (ReturnLent), saves refused meanwhile
  // (TandemStorySystem.IsSavingLocked), so no save keeps it.
  // garage bike: the same with a bike of ours (any that can be the active
  // vehicle), called at once, for a V on its own bike (pair-hand-grip:
  // then take_car mounts it). The active vehicle
  // before either is put back at the next test reset. `garage bike KIND`: one
  // of that seating template (sportbike1_vehicle the Kusanagi's,
  // sportbike2_vehicle the Arch's, sportbike3_vehicle the Apollo's).
  // script logic: a test command's pick of a car to call, no co-op rule
  private func ChooseArmed(system: ref<VehicleSystem>, player: ref<PlayerPuppet>, bike: Bool, kind: CName) -> Void {
    let slots = IsDefined(player) ? player.GetQuickSlotsManager() : null;
    let what = bike ? "bike" : "armed car";
    if !IsDefined(slots) {
      TandemNative.Log(s"garage: no \(what) made active: no quick slots (no V)");
      return;
    }
    let vehicles: array<PlayerVehicle>; // assigned on every path
    system.GetPlayerVehicles(vehicles);
    let picked = -1;
    let first = -1;
    let locked = 0;
    let i = 0;
    while i < ArraySize(vehicles) && picked < 0 {
      let v = vehicles[i];
      let record = TweakDBInterface.GetVehicleRecord(v.recordID);
      let fits = bike ? Equals(v.vehicleType, gamedataVehicleType.Bike) && TandemGarage.OfKind(record, kind) : Equals(v.vehicleType, gamedataVehicleType.Car) && TandemGarage.MountsWeapons(record);
      if IsDefined(record) && record.CanBeActiveVehicle() && fits {
        if v.isUnlocked {
          picked = i;
        } else {
          first = first < 0 ? i : first;
          locked += 1;
        }
      }
      i += 1;
    }
    if picked < 0 && first >= 0 {
      let lent = vehicles[first].recordID;
      if !system.EnablePlayerVehicleID(lent, true, false) {
        TandemNative.Log(s"garage: our \(what) \(TandemNames.Of(lent)) could not be unlocked for the test (\(locked) locked)");
        return;
      }
      this.m_lent = lent;
      TandemNative.Log(s"garage: our \(what) \(TandemNames.Of(lent)) unlocked for the test (was locked)");
      // Read again: the wheel makes active the garage's entry as it is now.
      ArrayClear(vehicles);
      system.GetPlayerVehicles(vehicles);
      i = 0;
      while i < ArraySize(vehicles) && picked < 0 {
        if vehicles[i].recordID == lent {
          picked = i;
        }
        i += 1;
      }
    }
    if picked < 0 {
      TandemNative.Log(s"garage: no \(what) in our garage (\(ArraySize(vehicles)) vehicles, \(locked) locked)");
      return;
    }
    if !this.m_activeSaved {
      this.m_activeType = slots.GetActiveVehicleType();
      this.m_activeCar = system.GetActivePlayerVehicle(gamedataVehicleType.Car);
      this.m_activeBike = system.GetActivePlayerVehicle(gamedataVehicleType.Bike);
      this.m_activeSaved = true;
    }
    let chosen = vehicles[picked];
    slots.SetActiveVehicle(chosen);
    TandemNative.Log(s"garage: our \(what) \(TandemNames.Of(chosen.recordID)) is the active vehicle");
    if bike {
      // Called at once: the pilot's summon calls the active car only
      // (Pilot.Summon); take_car then mounts the called vehicle.
      slots.SummonActiveVehicle(true);
      TandemNative.Log(s"garage: our bike \(TandemNames.Of(chosen.recordID)) called");
    }
  }

  // (test) A vehicle of the seating template `kind` (none: any).
  public static func OfKind(record: ref<Vehicle_Record>, kind: CName) -> Bool {
    if !IsNameValid(kind) || Equals(kind, n"") {
      return true;
    }
    return IsDefined(record) && IsDefined(record.VehDataPackage()) && Equals(record.VehDataPackage().SeatingTemplateOverride(), kind);
  }

  // (test) A car whose guns its driver fires: its driver combat is
  // MountedWeapons, the test vanilla's driver combat hints make
  // (final.reds:285167). A record that only lists weapons is not one: the
  // Rayfield Caliburn lists two, and its vehicle reads IsArmedVehicle false
  // in game, no gun to aim (gunner-turret, 2026-12-20; research
  // vehicles.md §13.407).
  public static func MountsWeapons(record: ref<Vehicle_Record>) -> Bool {
    let data = record.VehDataPackageHandle();
    if !IsDefined(data) {
      return false;
    }
    let combat = data.DriverCombat();
    return IsDefined(combat) && Equals(combat.Type(), gamedataDriverCombatType.MountedWeapons) && record.GetWeaponsCount() > 0;
  }

  // (test) A car `garage armed` unlocked is still unlocked: saves wait.
  public func Lent() -> Bool {
    return TDBID.IsValid(this.m_lent);
  }

  // (test reset) The active vehicles before `garage armed` or `garage
  // bike`, active again: each type's (none valid: left as it is), the
  // type's own last.
  private func ReturnActive() -> Void {
    let player = GetPlayer(this.m_game);
    let slots = IsDefined(player) ? player.GetQuickSlotsManager() : null;
    if !this.m_activeSaved || !IsDefined(slots) {
      return;
    }
    let bikeFirst = Equals(this.m_activeType, gamedataVehicleType.Car);
    slots.SetActiveVehicle(bikeFirst ? this.m_activeBike : this.m_activeCar);
    slots.SetActiveVehicle(bikeFirst ? this.m_activeCar : this.m_activeBike);
    this.m_activeSaved = false;
    TandemNative.Log(s"garage: our active vehicle put back after the test: car \(TandemNames.Of(this.m_activeCar.recordID)), bike \(TandemNames.Of(this.m_activeBike.recordID)), type \(EnumValueToString("gamedataVehicleType", Cast<Int64>(EnumInt(this.m_activeType))))");
  }

  // (test reset) The car `garage armed` unlocked, locked again once it is
  // no longer out in the world (the reset sent it away first; one still
  // out waits for the next reset): the garage as the save has it.
  public func ReturnLent() -> Void {
    this.ReturnActive();
    if !TDBID.IsValid(this.m_lent) {
      return;
    }
    let name = TandemNames.Of(this.m_lent);
    let all = GameInstance.GetEntityList(this.m_game);
    for entity in all {
      let car = entity as VehicleObject;
      if IsDefined(car) && car.GetRecordID() == this.m_lent && car.IsPlayerVehicle() {
        TandemNative.Log(s"garage: our lent vehicle \(name) kept unlocked for now: still out");
        return;
      }
    }
    let ok = GameInstance.GetVehicleSystem(this.m_game).EnablePlayerVehicleID(this.m_lent, false, false);
    TandemNative.Log(s"garage: our lent vehicle \(name) locked again after the test (\(ok))");
    if ok {
      this.m_lent = TDBID.None();
    }
  }
}

// The autofixer's purchase (final.reds:484413): what comes into our garage
// in the next moments is bought, ours alone.
@wrapMethod(gameuiVehicleShopGameController)
protected cb func OnVehicleShopPurchaseEventEvent(evt: ref<VehicleShopPurchaseEvent>) -> Bool {
  TandemNative.HookRan(n"Garage.gameuiVehicleShopGameController.OnVehicleShopPurchaseEventEvent");
  let story = TandemStorySystem.Get(GetGameInstance());
  if IsDefined(story) {
    story.OnVehicleBought();
  }
  return wrappedMethod(evt);
}

// (test) garage dismiss: whether our car is still out 2 s after it was sent
// away (the despawn may wait a frame or more).
public class TandemDismissCheck extends DelayCallback {
  public let game: GameInstance;
  public let record: String;

  public func Call() -> Void {
    TandemNative.Log(s"garage: our \(this.record) still out 2 s after it was sent away: \(IsDefined(TandemSummons.OurCar(this.game)))");
  }
}
