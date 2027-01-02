// scripts/tandem/Traffic.reds outside the game: how a proxy car shows its
// owner's word (Show), what a round shares (Share) and what the checks do
// (Check), against the rules (TandemTrafficRules,
// core/include/tandem/traffic.hpp).

// The rules as core/src/traffic_rules.cpp answers them (kShownMin 0.02).
public abstract class VmStubsTraffic {
  // No camera's place: what is in view is the frustum's word ("inView").
  public static func CameraSystem_GetActiveCameraWorldTransform(out transform: Transform) -> Bool {
    return false;
  }

  // No lamps, horn or doors on these tests' cars.
  public static func TandemTrafficRules_CarLamps(engine: Int32, hornOn: Bool, sinceHorn: Float, doors: Int32) -> Int32 {
    return 0;
  }

  // No lamps read from the engine here (-1: not read).
  public static func TandemStreet_ReadLamps(vehicle: ref<IScriptable>) -> Int32 {
    return -1;
  }

  // Riders for the cars near another V (kRiderReach 85 m, kRiderInterval 0.5 s).
  public static func TandemTrafficRules_AsksRiders(mine: Bool, nearestOther: Float, closing: Float, due: Bool, asked: Bool) -> Bool {
    return mine && nearestOther <= 85.0 && (nearestOther <= 45.0 || nearestOther - 30.0 <= closing * 5.0) && (due || !asked);
  }

  public static func TandemTrafficRules_RiderInterval() -> Float {
    return 0.5;
  }

  // The plugin's partner riders (riders.cpp): nothing to place or spawn here.
  public static func TandemWheels_SetPartnerPlaces(places: array<Vector4>) -> Void {}

  public static func TandemWheels_SpawnRiders(vehicle: ref<Entity>) -> Bool {
    TandemVmSetInt("riders spawned", TandemVmGetInt("riders spawned") + 1);
    return false;
  }

  public static func TandemTrafficRules_TakesLook(joining: Bool, own: Bool, said: Bool, differs: Bool) -> Bool {
    return joining && said && differs && own;
  }

  // 0 keep, 1 a wreck put there, 2 blown up, 3 its health shown.
  public static func TandemTrafficRules_WreckStep(destroyed: Bool, wrecked: Bool, joining: Bool) -> Int32 {
    if destroyed && !wrecked {
      return joining ? 1 : 2;
    }
    return destroyed ? 0 : 3;
  }

  public static func TandemTrafficRules_WreckLook(look: Bool, said: Bool) -> Bool {
    return look && !said;
  }

  public static func TandemTrafficRules_ShownHealth(health: Float) -> Float {
    return ClampF(health, 0.02, 1.0) * 100.0;
  }

  public static func TandemTrafficRules_LampsCheck(off: Bool, lampsAt: Float, now: Float, flags: Int32) -> Bool {
    return false;
  }

  public static func TandemTrafficRules_Lamps(flags: Int32) -> Int32 {
    return (flags & 32) != 0 ? 2 : 1;
  }

  public static func TandemTrafficRules_LampsSay(lamps: Int32, current: Int32, destroyed: Bool, off: Bool) -> Bool {
    return lamps != current && !destroyed && !off;
  }

  // Share and Check, as core/src/traffic_rules.cpp (kShareRange 120,
  // kDropRange 150, kRacerRange 1500, kNearRange 50, kMaxAnnounced 96,
  // kSwapMargin 20, kRebuiltFor 20, kMissingFor 2, kFirstAsk 0.25).
  public static func TandemTrafficRules_ShareReach(racer: Bool) -> Float {
    return racer ? 1500.0 : 120.0;
  }

  public static func TandemTrafficRules_KeepReach(racer: Bool) -> Float {
    return racer ? 1500.0 : 150.0;
  }

  public static func TandemTrafficRules_CarsMax() -> Int32 {
    return 96;
  }

  public static func TandemTrafficRules_CarNearRange() -> Float {
    return 50.0;
  }

  public static func TandemTrafficRules_Afoot(mounted: Bool, hidden: Bool) -> Bool {
    return !mounted && !hidden;
  }

  public static func TandemTrafficRules_LeavesOneSided(body: Bool, away: Bool, owns: Bool, seated: Bool, taken: Bool, flags: Int32) -> Bool {
    return !away && !owns && body && !seated && !taken && (flags & 1) != 0;
  }

  public static func TandemTrafficRules_Paired(owns: Bool, apart: Float, claimed: Bool) -> Bool {
    return !owns && !claimed && apart >= 0.0 && apart <= 2.5;
  }

  // (Ids of these tests below 2^24 name no game: each its own.)
  public static func TandemTrafficRules_OneAnnouncer(a: Uint32, b: Uint32) -> Bool {
    return a >= 16777216u && a / 16777216u == b / 16777216u;
  }

  public static func TandemTrafficRules_AdoptsOwn(apart: Float, claimed: Bool, parked: Bool) -> Bool {
    return parked && !claimed && apart >= 0.0 && apart <= 2.5;
  }

  // core/src/traffic_rules.cpp as is.
  public static func TandemTrafficRules_TakesOver(mine: Bool, claimed: Bool, seated: Bool, flags: Int32, health: Float, apart: Float) -> Bool {
    let whole = (flags & 12) == 0 && health >= 1.0;
    return !seated && (!mine || whole) && (flags & 1) != 0 && !claimed && apart >= 0.0 && apart <= 2.5;
  }

  // core traffic::SpotId and AtSpot: here a spot is its x in whole metres.
  public static func TandemTrafficRules_SpotId(x: Float, y: Float, z: Float) -> EntityID {
    return EntityID.FromHash(7000000ul + Cast<Uint64>(RoundF(x)));
  }

  public static func TandemTrafficRules_AtSpot(entity: EntityID, x: Float, y: Float, z: Float) -> Bool {
    return entity == EntityID.FromHash(7000000ul + Cast<Uint64>(RoundF(x)));
  }

  public static func TandemWheels_PhysicsReady(vehicle: ref<Entity>) -> Bool {
    return true;
  }

  public static func TandemWheels_NoteTeleport(id: EntityID) -> Void {}

  public static func TandemTrafficRules_YieldsSpot(ours: Uint32, theirs: Uint32, seconds: Float) -> Bool {
    return theirs != 0u && theirs < ours && seconds >= 2.0;
  }

  public static func TandemTrafficRules_SameSpot(a: EntityID, b: EntityID) -> Bool {
    return EntityID.IsDefined(a) && a == b;
  }

  public static func TandemTrafficRules_StreamedHeir(distances: array<Float>) -> Int32 {
    let best = -1;
    let i = 0;
    while i < ArraySize(distances) {
      if distances[i] >= 0.0 && distances[i] <= 80.0 && (best < 0 || distances[i] < distances[best]) {
        best = i;
      }
      i += 1;
    }
    return best;
  }

  public static func TandemTrafficRules_PairMetres() -> Float {
    return 2.5;
  }

  // traffic::OwnInTheWay, its boxes side by side or nose to tail only (`whose`
  // 2: the two along Y).
  public static func TandemTrafficRules_OwnInTheWay(whose: Int32, ours: Vector4, oursYaw: Float, theirs: Vector4, theirsYaw: Float) -> Bool {
    let apart = Vector4.Distance(ours, theirs);
    if whose == 0 || apart < 2.5 {
      return apart < (whose == 0 ? 5.0 : 2.5);
    }
    return whose == 2 && AbsF(theirs.Y - ours.Y) <= 5.0 && AbsF(theirs.X - ours.X) <= 2.1;
  }

  public static func TandemTrafficRules_OursStep(body: Bool, away: Bool, taken: Bool, nearest: Float, reach: Float) -> Int32 {
    if !body || away || taken || nearest > reach {
      return 0;
    }
    return nearest <= 50.0 ? 2 : 1;
  }

  public static func TandemTrafficRules_HoldAsked(away: Bool, known: Bool, remote: Bool) -> Bool {
    return !away && !known && !remote;
  }

  public static func TandemTrafficRules_RacerOurs(held: Bool, away: Bool, racing: Bool, remote: Bool) -> Bool {
    return !held && !away && (racing || remote);
  }

  public static func TandemTrafficRules_AnnouncedAnywhere(flags: Int32, racer: Bool) -> Bool {
    return racer || (flags & 2) != 0 && (flags & 5) == 0;
  }

  public static func TandemTrafficRules_UnitAboard(flags: Int32) -> Bool {
    return (flags & 2) != 0 && (flags & 5) == 0;
  }

  public static func TandemTrafficRules_MayAnnounce(owns: Bool, racer: Bool, held: Bool, away: Bool, known: Bool) -> Bool {
    return (owns || racer) && !held && !away && !known;
  }

  public static func TandemTrafficRules_Shareable(wheeled: Bool, av: Bool, metro: Bool, avs: Bool, playerVehicle: Bool, managed: Bool, taken: Bool) -> Bool {
    return (wheeled || (avs && av && !metro)) && !playerVehicle && !managed && !taken;
  }

  public static func TandemTrafficRules_PlaceStep(near: Float, racer: Bool, count: Int32, waiting: Bool, waitingNear: Float) -> Int32 {
    if near > (racer ? 1500.0 : 120.0) {
      return 0;
    }
    if count < 96 {
      return 1;
    }
    return !racer && (!waiting || near < waitingNear) ? 2 : 0;
  }

  public static func TandemTrafficRules_Swappable(mine: Bool, seen: Bool) -> Bool {
    return mine && seen;
  }

  public static func TandemTrafficRules_Farther(racer: Bool, nearest: Float, farNear: Float) -> Bool {
    return !racer && nearest > farNear;
  }

  public static func TandemTrafficRules_Swaps(waitingNear: Float, farNear: Float) -> Bool {
    return waitingNear + 20.0 <= farNear;
  }

  public static func TandemTrafficRules_KeptShared(mine: Bool, seen: Bool) -> Bool {
    return !mine || seen;
  }

  public static func TandemTrafficRules_CarFlags(driver: Bool, remote: Bool, prevention: Bool, destroyed: Bool, siren: Bool, lit: Bool, panic: Bool, abandoned: Bool) -> Int32 {
    let flags = 0;
    if !driver && !remote {
      flags += 1;
    }
    if prevention {
      flags += 2;
    }
    if destroyed {
      flags += 4;
    }
    if siren {
      flags += 16;
    }
    if lit {
      flags += 32;
    }
    if panic {
      flags += 64;
    }
    if abandoned {
      flags += 128;
    }
    return flags;
  }

  public static func TandemTrafficRules_YieldLooks(afoot: Int32, flags: Int32, crowd: Bool) -> Bool {
    return afoot > 0 && (flags & 71) == 0 && crowd;
  }

  public static func TandemTrafficRules_YieldStep(blocked: Bool, yields: Bool, clearSince: Float, now: Float) -> Int32 {
    if blocked {
      return 1;
    }
    if !yields {
      return 0;
    }
    if clearSince == 0.0 {
      return 2;
    }
    return now - clearSince > 1.0 ? 3 : 0;
  }

  public static func TandemTrafficRules_Rebuilt(rebuiltAt: Float, now: Float) -> Bool {
    return rebuiltAt > 0.0 && now - rebuiltAt < 20.0;
  }

  public static func TandemTrafficRules_MissingDue(since: Float, now: Float) -> Bool {
    return now - since > 2.0;
  }

  public static func TandemTrafficRules_ProxyChecked(mine: Bool, claimed: Bool, own: Bool, body: Bool) -> Bool {
    return !mine && !claimed && (!own || !body);
  }

  public static func TandemTrafficRules_GoneStep(body: Bool, spawning: Bool, goneSince: Float) -> Int32 {
    if body {
      return 0;
    }
    if spawning {
      return 1;
    }
    return goneSince == 0.0 ? 2 : 3;
  }

  public static func TandemTrafficRules_StillMissing(listed: Bool, found: Bool) -> Bool {
    return listed && !found;
  }

  public static func TandemTrafficRules_RespawnWait(tries: Int32) -> Float {
    return MinF(3.0 * PowF(2.0, Cast<Float>(tries)), 60.0);
  }

  public static func TandemTrafficRules_RespawnDue(asked: Bool, goneSince: Float, wait: Float, now: Float) -> Bool {
    return now - goneSince > (asked ? wait : 0.25);
  }

  public static func TandemTrafficRules_RespawnSaid(first: Bool, rebuilt: Bool, tries: Int32) -> Int32 {
    if first {
      return 0;
    }
    return rebuilt && tries == 1 ? 1 : 2;
  }

  public static func TandemTrafficRules_CarGiveRefused(mine: Bool, claimed: Bool, boarded: Bool, remote: Bool, taken: Bool, away: Bool) -> Bool {
    return !mine || claimed || boarded || remote || taken || away;
  }

  public static func TandemTrafficRules_StaysInOurTraffic(crowd: Bool, managed: Bool, takerDrivesIt: Bool) -> Bool {
    return crowd && !managed && !takerDrivesIt;
  }

  // Core's jump (tests/traffic_rules_test.cpp), its way back left out.
  public static func TandemTrafficRules_GlideOff(off: Vector4, from: Vector4, to: Vector4, way: Vector4, read: Float, known: Bool, seconds: Float) -> Vector4 {
    let y = to.Y - from.Y - way.Y * seconds;
    return known && AbsF(y) > 1.6 && AbsF(y) < 8.0 ? new Vector4(0.0, off.Y - y, 0.0, 1.0) : new Vector4(off.X, off.Y, off.Z, 0.0);
  }

  // Core's (tests/traffic_rules_test.cpp): a V looking along +Y.
  public static func TandemTrafficRules_LooksAt(from: Vector4, yaw: Float, at: Vector4) -> Bool {
    return Vector4.Distance(from, at) < 40.0 && at.Y > from.Y;
  }

  public static func TandemTrafficRules_Shoved(push: Float) -> Bool {
    return push >= 2.0;
  }

  public static func TandemTrafficRules_LaneAgain(since: Float, speed: Float) -> Bool {
    return since >= 2.5 && speed < 1.0;
  }

  // The pushes told of our street cars, taken once: "streetPush" m/s on "streetPushed".
  public static func TandemWheels_TakeStreetPushes() -> array<TandemWheelsPush> {
    let out: array<TandemWheelsPush>;
    if TandemVmGetInt("streetPushed") > 0 {
      let push: TandemWheelsPush;
      push.player = Cast<Uint32>(TandemVmGetInt("streetPushed"));
      push.dx = Cast<Float>(TandemVmGetInt("streetPush"));
      push.dy = 0.0;
      push.dz = 0.0;
      ArrayPush(out, push);
      TandemVmSetInt("streetPushed", 0);
    }
    return out;
  }

  public static func TandemTrafficRules_DrivesOn(flags: Int32, remote: Bool) -> Bool {
    return (flags & 4) == 0 && !remote && ((flags & 1) == 0 || (flags & 256) != 0 && (flags & 130) == 0);
  }

  // As core has them (kJoinReach 16 m, kLaneHalf 1.8 m, kLaneHeight 2.5 m).
  public static func TandemTrafficRules_JoinsNow(speed: Float, at: Vector4, forward: Vector4, right: Vector4, others: array<Vector4>) -> Bool {
    for other in others {
      let d = other - at;
      let ahead = d.X * forward.X + d.Y * forward.Y;
      if speed <= 0.5 && ahead > 0.0 && ahead <= 16.0 && AbsF(d.X * right.X + d.Y * right.Y) <= 1.8 && AbsF(d.Z) <= 2.5 {
        return false;
      }
    }
    return true;
  }

  public static func TandemTrafficRules_JoinOff(flags: Int32) -> Bool {
    return (flags & 132) != 0;
  }

  public static func TandemTrafficRules_Orphaned(mine: Bool, listed: Bool, claimed: Bool, runBy: Uint32, you: Uint32) -> Bool {
    return !mine && !listed && !claimed && runBy != you;
  }

  // Remove (kDensityQuiet 5 s, kRemoveGap 0.5 s), and what it disposes of.
  public static func TandemTrafficRules_RemoveAsked(removeMode: Bool, playerMounted: Bool) -> Bool {
    return removeMode && !playerMounted;
  }

  // No dissolve here: it goes at its time all the same.
  public static func GodModeSystem_GetGodModeSources(entID: EntityID, gmType: gameGodModeType) -> array<CName> {
    let none: array<CName>;
    return none;
  }

  public static func TandemWheels_DissolveEvent(visible: Bool) -> ref<IScriptable> {
    return null;
  }

  // Core's (tests/traffic_rules_test.cpp).
  public static func TandemTrafficRules_FadeStep(stood: Float, parked: Bool, nearest: Float, fading: Float) -> Int32 {
    if fading >= 0.0 {
      return fading >= 1.0 ? 2 : 0;
    }
    return stood >= (parked ? 10.0 : 4.0) && nearest >= 4.0 ? 1 : 0;
  }

  public static func TandemTrafficRules_RemoveTimed(density: Float, removedAt: Float, now: Float) -> Bool {
    if density < 5.0 {
      return false;
    }
    return !(now - removedAt < 0.5 && now >= removedAt);
  }

  public static func TandemTrafficRules_SeatsPlayer(isPlayer: Bool, puppetOf: Uint32) -> Bool {
    return isPlayer || puppetOf != 0u;
  }

  public static func TandemTrafficRules_SeatKept(isPlayer: Bool, puppetOf: Uint32, pinned: Bool) -> Bool {
    return isPlayer || puppetOf != 0u || pinned;
  }

  public static func TandemTrafficRules_OneSidedOurs(placed: Bool, eligible: Bool, questMarked: Bool, questDriven: Bool, crowd: Bool, parked: Bool, police: Bool, crewed: Bool, wreck: Bool) -> Bool {
    if placed || !eligible || questMarked || questDriven {
      return false;
    }
    if police {
      return !crewed;
    }
    return crowd || parked || wreck;
  }

  public static func TandemWheels_CrowdSpawned(entity: ref<Entity>) -> Bool {
    let car = entity as VmCar;
    return IsDefined(car) && car.vmCrowdSpawned;
  }

  public static func TandemWheels_Dispose(entity: ref<Entity>) -> Bool {
    TandemVmSetInt("disposed", TandemVmGetInt("disposed") + 1);
    return true;
  }

  // 0 leave, 1 keep for reuse, 2 delete.
  public static func TandemTrafficRules_RetireStep(own: Bool, defined: Bool, managed: Bool, seated: Bool, claimed: Bool, mounted: Bool) -> Int32 {
    if own || !defined || !managed {
      return 0;
    }
    if seated || claimed || mounted {
      return claimed ? 0 : 1;
    }
    return 2;
  }

  // The street's record, and what we send it (VmTraffic.Said).
  public static func TandemRegions_OwnsArea() -> Bool {
    return TandemVmGetInt("notOurArea") == 0;
  }

  public static func TandemSync_Rebuilds() -> Int32 {
    return TandemVmGetInt("rebuilds");
  }

  public static func TandemStreet_NewId(owner: Uint32) -> Uint32 {
    let counter = TandemVmGetInt("streetCounter") + 1;
    TandemVmSetInt("streetCounter", counter);
    return owner * 1000u + Cast<Uint32>(counter);
  }

  public static func TandemStreet_RunBy(id: Uint32) -> Uint32 {
    return Cast<Uint32>(TandemVmGetInt(s"runBy:\(id)"));
  }

  public static func TandemStreet_Shared() -> array<TandemStreetCar> {
    let street = TandemVmGet("shared") as VmStreet;
    let none: array<TandemStreetCar>;
    return IsDefined(street) ? street.cars : none;
  }

  // One snapshot: the shared cars (shown) with who runs each, then the ids
  // only an owner names (VmStreet.RunBy), not shown.
  public static func TandemStreet_Record() -> array<TandemStreetCar> {
    let record: array<TandemStreetCar>;
    let listed: array<Uint32>;
    let street = TandemVmGet("shared") as VmStreet;
    if IsDefined(street) {
      for car in street.cars {
        let entry = car;
        entry.owner = Cast<Uint32>(TandemVmGetInt(s"runBy:\(car.id)"));
        entry.shown = true;
        ArrayPush(record, entry);
        ArrayPush(listed, car.id);
      }
    }
    let owned = TandemVmGet("owned") as VmStreet;
    if IsDefined(owned) {
      for id in owned.ids {
        if !ArrayContains(listed, id) {
          let entry: TandemStreetCar;
          entry.id = id;
          entry.record = TDBID.None();
          entry.appearance = n"None";
          entry.entity = EntityID.FromHash(0ul);
          entry.owner = Cast<Uint32>(TandemVmGetInt(s"runBy:\(id)"));
          entry.shown = false;
          ArrayPush(record, entry);
        }
      }
    }
    return record;
  }

  // Nothing said of where a car is, but one "drove to" some metres along x.
  public static func TandemStreet_Position(id: Uint32) -> Vector4 {
    let x = TandemVmGetInt(s"drove to:\(id)");
    return new Vector4(Cast<Float>(x), 0.0, 0.0, x != 0 ? 1.0 : 0.0);
  }

  public static func TandemStreet_LampsOf(id: Uint32) -> Int32 {
    return 0;
  }

  public static func TandemStreet_WorldRate(id: Uint32) -> Float {
    return 0.0;
  }

  public static func TandemStreet_Orientation(id: Uint32) -> Quaternion {
    return new Quaternion(0.0, 0.0, 0.0, 1.0);
  }

  public static func TandemStreet_SendSpawn(id: Uint32, record: TweakDBID, appearance: CName, entity: EntityID, position: Vector4, orientation: Quaternion, flags: Int32, racer: Bool) -> Void {
    VmTraffic.Said(s"spawn \(id)");
    TandemVmSetStr(s"said look:\(id)", NameToString(appearance));
    TandemVmSetInt(s"said flags:\(id)", flags);
  }

  public static func TandemStreet_SendStates(ids: array<Uint32>, positions: array<Vector4>, orientations: array<Quaternion>, velocities: array<Vector4>, lamps: array<Int32>, viewers: array<Vector4>) -> Void {
    let said = "states";
    let i = 0;
    for id in ids {
      said += s" \(id)";
      TandemVmSetInt(s"told y:\(id)", RoundF(positions[i].Y * 100.0));
      TandemVmSetInt(s"told speed:\(id)", RoundF(Vector4.Length(velocities[i])));
      i += 1;
    }
    VmTraffic.Said(said);
  }

  public static func TandemStreet_SendGone(id: Uint32, reason: Int32) -> Void {
    VmTraffic.Said(s"gone \(id)");
  }

  public static func TandemStreet_SendStatus(id: Uint32, health: Float, flags: Int32) -> Void {
    VmTraffic.Said(s"status \(id) flags \(flags)");
  }

  public static func TandemStreet_Give(id: Uint32, to: Uint32, position: Vector4, orientation: Quaternion, velocity: Vector4, health: Float, flags: Int32) -> Void {
    VmTraffic.Said(s"give \(id) to \(to)");
    TandemVmSetInt("givenFlags", flags);
  }

  public static func TandemStreet_Answer(id: Uint32, accepted: Bool) -> Void {
    VmTraffic.Said(s"answer \(id) \(accepted)");
  }
}

// What the session's record shares (TandemStreet.Shared).
public class VmStreet {
  public let cars: array<TandemStreetCar>;
  public let ids: array<Uint32>;

  // Who runs a vehicle, as the record's owners say (shared or not).
  public static func RunBy(id: Uint32, owner: Uint32) -> Void {
    TandemVmSetInt(s"runBy:\(id)", Cast<Int32>(owner));
    let owned = TandemVmGet("owned") as VmStreet;
    if !IsDefined(owned) {
      owned = new VmStreet();
      TandemVmSet("owned", owned);
    }
    ArrayPush(owned.ids, id);
  }

  public static func Share(id: Uint32, at: Vector4) -> Void {
    let street = TandemVmGet("shared") as VmStreet;
    if !IsDefined(street) {
      street = new VmStreet();
      TandemVmSet("shared", street);
    }
    let car: TandemStreetCar;
    car.id = id;
    car.record = t"Vehicle.Test";
    car.appearance = n"None";
    car.entity = EntityID.FromHash(0ul);
    car.x = at.X;
    car.y = at.Y;
    car.z = at.Z;
    car.i = 0.0;
    car.j = 0.0;
    car.k = 0.0;
    car.r = 1.0;
    car.flags = 1;
    car.health = 0.5;
    ArrayPush(street.cars, car);
  }
}

@addMethod(TandemTraffic)
public func VmTestShow(car: ref<TandemCar>, body: ref<VehicleObject>, joining: Bool) -> Void {
  this.m_game = GetGameInstance();
  this.Show(car, body, joining);
}

@addMethod(TandemTraffic)
public func VmTestStart(now: Float, you: Uint32) -> Void {
  this.m_game = GetGameInstance();
  this.m_now = now;
  this.m_you = you;
  TandemVmSetInt("streetCounter", 0);
}

@addMethod(TandemTraffic)
public func VmTestShare(system: ref<TandemSystem>) -> Void {
  this.Share(system);
}

@addMethod(TandemTraffic)
public func VmTestCheck(now: Float) -> Void {
  this.m_now = now;
  this.Check();
}

@addMethod(TandemTraffic)
public func VmTestTakeAsBody(car: ref<TandemCar>, body: ref<VehicleObject>) -> Void {
  this.TakeAsBody(car, body);
}

@addMethod(TandemTraffic)
public func VmTestDrive(now: Float) -> Void {
  this.m_now = now;
  this.Drive();
}

@addMethod(TandemTraffic)
public func VmTestShoves() -> Void {
  this.Shoves();
}

@addMethod(TandemTraffic)
public func VmTestAdd(car: ref<TandemCar>) -> Void {
  ArrayPush(this.m_cars, car);
}

@wrapMethod(TandemTraffic)
private func Occupied(body: ref<VehicleObject>) -> Bool {
  let taken = TandemVmGetInt("someone in it");
  return taken != 0 && body.GetEntityID() == EntityID.FromHash(Cast<Uint64>(taken)) || wrappedMethod(body);
}

@addMethod(TandemTraffic)
public func VmTestNow(now: Float) -> Void {
  this.m_now = now;
}

@addMethod(TandemTraffic)
public func VmTestLive(vehicle: ref<VehicleObject>) -> Void {
  ArrayPush(this.m_live, vehicle);
}

@addMethod(TandemTraffic)
public func VmTestGive(event: TandemStreetEvent) -> Void {
  this.OnGive(event);
}

@addMethod(TandemTraffic)
public func VmTestTake(event: TandemStreetEvent) -> Void {
  this.OnTake(event);
}

@addMethod(TandemTraffic)
public func VmTestCars() -> array<ref<TandemCar>> {
  return this.m_cars;
}

@addMethod(TandemTraffic)
public func VmTestNear() -> Int32 {
  return ArraySize(this.m_nearIds);
}

public abstract class VmTraffic {
  // What was sent to the street, in order ("street": `kind id` | …).
  public static func Said(what: String) -> Void {
    let all = TandemVmGetStr("street");
    TandemVmSetStr("street", all + (StrLen(all) > 0 ? " | " : "") + what);
  }

  // A vehicle of our world (not one the dynamic entity system spawned).
  public static func World(hash: Uint64, at: Vector4) -> ref<VmCar> {
    let body = VmScene.Car(hash, t"Vehicle.Test", at);
    TandemVmSetNative(body, "managed", ToVariant(false));
    return body;
  }

  // One of the population's parked cars (traffic::OneSidedOurs: the crowd's
  // own, which another game's street has its own of).
  public static func Parked(hash: Uint64, at: Vector4) -> ref<VmCar> {
    let body = VmTraffic.World(hash, at);
    body.vmParked = true;
    return body;
  }

  // One of ours: a car we run, its body there.
  public static func Ours(id: Uint32, hash: Uint64, at: Vector4) -> ref<TandemCar> {
    let body = VmTraffic.World(hash, at);
    let car = VmTraffic.Car(id, body, 0, 1.0);
    car.record = t"Vehicle.Test";
    car.mine = true;
    return car;
  }

  public static func Car(id: Uint32, body: ref<VmCar>, flags: Int32, health: Float) -> ref<TandemCar> {
    let car = new TandemCar();
    car.id = id;
    car.body = body.GetEntityID();
    car.flags = flags;
    car.health = health;
    return car;
  }

  public static func Health(body: ref<VehicleObject>) -> Float {
    return GameInstance.GetStatPoolsSystem(GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatPoolType.Health, true);
  }

  public static func Immortal(body: ref<VehicleObject>) -> Bool {
    return GameInstance.GetGodModeSystem(GetGameInstance()).HasGodMode(body.GetEntityID(), gameGodModeType.Immortal);
  }
}

// Our V's camera, looking along -X: all of that side in its frustum.
public class VmLooksWest extends CameraSystem {
  public func IsInCameraFrustum(obj: wref<GameObject>, objectHeight: Float, objectRadius: Float) -> Bool {
    return true;
  }

  public func GetActiveCameraForward() -> Vector4 {
    return new Vector4(-1.0, 0.0, 0.0, 0.0);
  }

  public func GetActiveCameraFOV() -> Float {
    return 70.0;
  }

  public func GetActiveCameraWorldTransform(out transform: Transform) -> Bool {
    return false;
  }
}

public class TandemVmTestTraffic {
  // A proxy as its owner says it stands: its health shown (never below 2%),
  // kept from dying here, its siren and lights.
  public static func TestHealthSirenLamps() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8001ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    let car = VmTraffic.Car(31u, body, 16, 0.4);
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(VmTraffic.Health(body) == 40.0, "its owner's health shown: 40%");
    TandemVmAssert(VmTraffic.Immortal(body), "it never dies by itself here");
    TandemVmAssert(body.vmSiren && car.siren, "its siren on");
    TandemVmEqualInt(car.lamps, 1, "its lights as said (off)");
    car.health = 0.0;
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(VmTraffic.Health(body) == 2.0, "a car at 0 shows 2% (its end is its owner's word)");
  }

  // Destroyed: a car seen as a wreck is put there; one we saw whole blows up
  // the game's way; either is a wreck once.
  public static func TestWreck() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8002ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    let car = VmTraffic.Car(32u, body, 4, 0.0);
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, true);
    TandemVmEqualStr(TandemVmGetStr("log"), "street: vehicle 32 is a wreck", "joining: put there as a wreck");
    TandemVmAssert(car.wrecked && !VmTraffic.Immortal(body), "a wreck, mortal");

    let other = VmScene.Car(8003ul, t"Vehicle.Test", new Vector4(0.0, 20.0, 0.0, 1.0));
    let whole = VmTraffic.Car(33u, other, 4, 0.0);
    traffic.VmTestShow(whole, other, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "street: vehicle 33 blows up", "seen whole: blown up");
    TandemVmAssert(VmTraffic.Health(other) == 0.0, "its health to its minimum: the game's own end");
    TandemVmSetStr("log", "");
    traffic.VmTestShow(whole, other, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "", "once");
  }

  // The session over: a body of our own world that stood as a proxy (a
  // placed car) has its own life back; left immortal, it could never be
  // destroyed again.
  public static func TestEndFreesOwnBody() -> Void {
    VmScene.Reset();
    let body = VmTraffic.World(8005ul, new Vector4(0.0, 10.0, 0.0, 1.0));
    let car = VmTraffic.Car(35u, body, 0, 1.0);
    car.own = true;
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(VmTraffic.Immortal(body), "a proxy never dies by itself here");
    traffic.VmTestAdd(car);
    traffic.End();
    TandemVmAssert(!VmTraffic.Immortal(body), "the session over: mortal again");
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 0, "and forgotten");
  }

  // Our own instance of a placed car, joining: it takes its owner's look.
  public static func TestTakesLook() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8004ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    body.ScheduleAppearanceChange(n"ours_red");
    let car = VmTraffic.Car(34u, body, 0, 1.0);
    car.own = true;
    car.appearance = n"theirs_yellow";
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(Equals(body.GetCurrentAppearanceName(), n"ours_red"), "not joining: ours kept");
    traffic.VmTestShow(car, body, true);
    TandemVmAssert(Equals(body.GetCurrentAppearanceName(), n"theirs_yellow"), "joining: its owner's");
  }

  // A car of the crowd named by the first look of its family is drawn as any
  // of them, and says the first: a van said red and drawn cream (2026-12-27).
  public static func TestACarSaysThePaintItIsDrawnWith() -> Void {
    VmScene.Reset();
    let van = VmTraffic.World(8210ul, new Vector4(0.0, 100.0, 0.0, 1.0));
    van.ScheduleAppearanceChange(n"mahir_supron__basic_poor_01");
    TandemVmEqualStr(NameToString(TandemCarLooks.Drawn(van)), "mahir_supron__basic_poor_01", "its body not read yet: as it says");
    van.VmPaint(n"bumper_b_01", n"poor_03");
    van.VmPaint(n"body_01", n"poor_02");
    TandemVmEqualStr(NameToString(TandemCarLooks.Drawn(van)), "mahir_supron__basic_poor_02", "a family's first, drawn as its second");
    // Two families share their paints: each its own look.
    van.ScheduleAppearanceChange(n"mahir_supron__basic_poor_06");
    TandemVmEqualStr(NameToString(TandemCarLooks.Drawn(van)), "mahir_supron__basic_poor_07", "the other family's second");
    van.ScheduleAppearanceChange(n"mahir_supron__basic_poor_03");
    TandemVmEqualStr(NameToString(TandemCarLooks.Drawn(van)), "mahir_supron__basic_poor_03", "a look of its own: as it says");
    let red = VmTraffic.World(8211ul, new Vector4(0.0, 100.0, 0.0, 1.0));
    red.ScheduleAppearanceChange(n"mahir_supron__basic_poor_01");
    red.VmPaint(n"body_01", n"poor_01");
    TandemVmEqualStr(NameToString(TandemCarLooks.Drawn(red)), "mahir_supron__basic_poor_01", "the first, drawn as the first");
  }

  // ... and it is what the other games are told.
  public static func TestTheDrawnPaintIsAnnounced() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = VmTraffic.World(8212ul, new Vector4(0.0, 100.0, 0.0, 1.0));
    car.ScheduleAppearanceChange(n"thorton_colby__basic_poor_1");
    car.VmPaint(n"body_01", n"poor_04");
    traffic.VmTestLive(car);
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("said look:7001"), "thorton_colby__basic_poor_1_3", "said as it is drawn");
  }

  // A parked car of our own world taken as the body of another game's: its
  // owner's look, one body at a time, not while somebody sits in it.
  public static func TestOurOwnCopyTakesItsOwnersLook() -> Void {
    VmScene.Reset();
    TandemVmSetInt("someone in it", 0);
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let bodies: array<ref<VmCar>>;
    let i = 0;
    while i < 2 {
      let body = VmTraffic.Parked(8220ul + Cast<Uint64>(i), new Vector4(Cast<Float>(i) * 10.0, 20.0, 0.0, 1.0));
      body.ScheduleAppearanceChange(n"ours_silver");
      ArrayPush(bodies, body);
      let car = new TandemCar();
      car.id = 51u + Cast<Uint32>(i);
      car.record = t"Vehicle.Test";
      car.appearance = n"theirs_yellow";
      traffic.VmTestAdd(car);
      traffic.VmTestTakeAsBody(car, body);
      i += 1;
    }
    TandemVmSetInt("someone in it", 8220);
    traffic.VmTestDrive(10.1);
    TandemVmEqualStr(NameToString(bodies[0].GetCurrentAppearanceName()), "ours_silver", "somebody in it: kept");
    TandemVmEqualStr(NameToString(bodies[1].GetCurrentAppearanceName()), "theirs_yellow", "its owner's");
    TandemVmSetInt("someone in it", 0);
    traffic.VmTestDrive(10.3);
    TandemVmEqualStr(NameToString(bodies[0].GetCurrentAppearanceName()), "ours_silver", "not yet");
    traffic.VmTestDrive(12.2);
    TandemVmEqualStr(NameToString(bodies[0].GetCurrentAppearanceName()), "theirs_yellow", "empty: its owner's");
  }

  // A car of ours told step by step: told at `y`, then on by each of `steps` a
  // tenth of a second later, its velocity read as 0; the metres told,
  // times 100, after the last. `farthest`: ever behind its body.
  private static func ToldAfter(steps: array<Float>, read: Float, out farthest: Int32) -> Int32 {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetTimeExact(50.1d);
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestAdd(VmTraffic.Ours(1u, 8101ul, new Vector4(0.0, 100.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(8101ul));
    let y = 100.0;
    let at = 50.1d;
    farthest = 0;
    for step in steps {
      at += 0.1d;
      TandemVmSetTimeExact(at);
      y += step;
      TandemVmSetNative(body, "position", ToVariant(new Vector4(0.0, y, 0.0, 1.0)));
      // (`read` on the last step alone: a jump's own.)
      let last = y > 104.8 && read > 100.0;
      TandemVmSetNative(body, "velocity", ToVariant(new Vector4(0.0, last ? read : 0.0, 0.0, 0.0)));
      traffic.VmTestShare(system);
      farthest = Max(farthest, RoundF(y * 100.0) - TandemVmGetInt("told y:1"));
    }
    return TandemVmGetInt("told y:1");
  }

  // One the engine put 4.85 m on in a frame: the others are told where it was
  // still, at the speed it had, not the engine's 155 m/s of that frame.
  public static func TestACarPutOnIsToldGliding() -> Void {
    let farthest = 0;
    TandemVmEqualInt(TandemVmTestTraffic.ToldAfter([0.0, 4.85], 155.0, farthest), 10000, "told where it was: it glides from there");
    TandemVmEqualInt(TandemVmGetInt("told speed:1"), 0, "at the speed it had");
  }

  // One in the traffic's hands whose velocity reads 0 as it drives: told where
  // it is. Each step was taken for a jump, 18 in a row (traffic-rammed,
  // 2026-12-27: these are its steps), and it was told ever farther behind.
  public static func TestACarThatDrivesIsToldWhereItIs() -> Void {
    let farthest = 0;
    TandemVmTestTraffic.ToldAfter([1.949, 1.928, 1.906, 1.842, 1.838, 1.798, 1.820, 1.809], 0.0, farthest);
    TandemVmAssert(farthest <= 1, "never behind");
    // From its stand: one jump at most, none on top of it.
    TandemVmTestTraffic.ToldAfter([0.0, 1.949, 1.928, 1.906, 1.842, 1.838], 0.0, farthest);
    TandemVmAssert(farthest < 200, "no farther than one step");
  }

  // A round of ours: within 50 m of a V a car goes between rounds too,
  // within 150 it stays shared, beyond it is dropped (gone, out of range);
  // each one kept says how it stands first.
  public static func TestShareKeepsAndDrops() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestAdd(VmTraffic.Ours(1u, 8101ul, new Vector4(0.0, 10.0, 0.0, 1.0)));
    traffic.VmTestAdd(VmTraffic.Ours(2u, 8102ul, new Vector4(0.0, 140.0, 0.0, 1.0)));
    traffic.VmTestAdd(VmTraffic.Ours(3u, 8103ul, new Vector4(0.0, 160.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "status 1 flags 1 | status 2 flags 1 | gone 3 | states 1 2", "two kept (their flags said: nobody at the wheel), the third gone");
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 2, "the one out of range forgotten");
    TandemVmEqualInt(traffic.VmTestNear(), 1, "the one within 50 m sent between rounds");
    TandemVmSetStr("street", "");
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "states 1 2", "said once: unchanged, only their states");
  }

  // A partner's V shares the round: a car far from us and near it is kept.
  public static func TestShareNearAPartner() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(5u, VmScene.Npc(9002ul, t"Character.Test", new Vector4(0.0, 400.0, 0.0, 1.0)));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestAdd(VmTraffic.Ours(1u, 8101ul, new Vector4(0.0, 420.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "status 1 flags 1 | states 1", "kept for the partner, 20 m from its V");
    TandemVmEqualInt(traffic.VmTestNear(), 1, "near that V");
  }

  // New ones of our world, where our game runs the area: announced within
  // 120 m of a V, a player's own car and one out of reach not.
  public static func TestShareAnnouncesNew() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestLive(VmTraffic.World(8201ul, new Vector4(0.0, 100.0, 0.0, 1.0)));
    traffic.VmTestLive(VmTraffic.World(8202ul, new Vector4(0.0, 130.0, 0.0, 1.0)));
    let garage = VmTraffic.World(8203ul, new Vector4(0.0, 5.0, 0.0, 1.0));
    garage.vmPlayers = true;
    traffic.VmTestLive(garage);
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "spawn 7001 | states 7001", "the one in reach announced and sent");
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 1, "one shared");
    TandemVmAssert(cars[0].mine && cars[0].seen && cars[0].body == EntityID.FromHash(8201ul), "ours, its body ours");
    TandemVmSetStr("street", "");
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "states 7001", "known since: kept, not announced again (its flags said with its spawn)");
  }

  // A car of the traffic's lanes has no parking spot, though it comes with
  // its driver not in it yet ("no driver", the parked flag): the traffic puts
  // the next of its record at the same place, and one handed to a partner
  // was taken for that next one and put into it from 53 m off (2026-12-27).
  public static func TestALaneCarHasNoSpot() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let lane = VmTraffic.World(8231ul, new Vector4(20.0, 60.0, 0.0, 1.0));
    lane.vmCrowd = true;
    traffic.VmTestLive(lane);
    // (Its traffic slot not there yet, or lost.)
    let slotless = VmTraffic.World(8232ul, new Vector4(30.0, 60.0, 0.0, 1.0));
    slotless.vmCrowdSpawned = true;
    traffic.VmTestLive(slotless);
    traffic.VmTestLive(VmTraffic.Parked(8233ul, new Vector4(40.0, 60.0, 0.0, 1.0)));
    traffic.VmTestLive(VmTraffic.World(8234ul, new Vector4(50.0, 60.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    for car in traffic.VmTestCars() {
      TandemVmAssert((car.flags & 1) != 0, "no driver in it");
      let parked = car.body == EntityID.FromHash(8233ul) || car.body == EntityID.FromHash(8234ul);
      TandemVmAssert(Equals(EntityID.IsDefined(car.spot), parked), parked ? "a parked car, the crowd's or not: its spot" : "a lane car: none");
      TandemVmAssert(Equals((TandemVmGetInt(s"said flags:\(car.id)") & 256) == 0, parked), "a lane car is told as one");
    }
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 4, "all four told");
  }

  // A partner's quest's cab, still on the street: theirs to board first.
  public static func TestAQuestsCarIsItsOwners() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    system.m_traffic = traffic;
    traffic.VmTestStart(10.0, 7u);
    let cab = VmTraffic.World(8241ul, new Vector4(20.0, 60.0, 0.0, 1.0));
    cab.vmQuest = true;
    traffic.VmTestLive(cab);
    traffic.VmTestLive(VmTraffic.World(8242ul, new Vector4(50.0, 60.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    for car in traffic.VmTestCars() {
      let quests = car.body == EntityID.FromHash(8241ul);
      TandemVmAssert(Equals((TandemVmGetInt(s"said flags:\(car.id)") & 512) != 0, quests), "a quest's is told as one");
      TandemVmAssert(!TandemTraffic.PartnersQuests(GetGameInstance(), car.body), "our own is ours to board");
      car.quests = quests;
      TandemVmAssert(Equals(TandemTraffic.PartnersQuests(GetGameInstance(), car.body), quests), "a partner's quest's is not");
    }
  }

  // Another game runs our area: nothing new announced; a crowd car of ours
  // parked there is held back (overlap_despawn not remove: left in our
  // world), counted once.
  public static func TestShareHeldBack() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 1);
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let parked = VmTraffic.Parked(8301ul, new Vector4(0.0, 30.0, 0.0, 1.0));
    traffic.VmTestLive(parked);
    // A car the population did not make (a quest's leftover, one abandoned):
    // no other game has its own there, so it stays.
    traffic.VmTestLive(VmTraffic.World(8302ul, new Vector4(0.0, 40.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    TandemVmEqualStr(TandemVmGetStr("street"), "", "nothing announced");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: 1 crowd vehicle(s) of our own held back (inside a higher-ranked player's region)", "held back, said");
    TandemVmSetInt("logs", 0);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("logs"), 0, "said on change only");
  }

  // overlap_despawn = remove: a parked car of ours where another game runs
  // our area goes from our world once out of sight, two a second at most;
  // one before our eyes waits. own_crowd unset: suppress, the default since
  // the crowd's walk crash was fixed (#372).
  public static func TestShareRemovesOutOfSight() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 1);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestLive(VmTraffic.Parked(8701ul, new Vector4(0.0, -30.0, 0.0, 1.0)));
    traffic.VmTestLive(VmTraffic.Parked(8702ul, new Vector4(5.0, -30.0, 0.0, 1.0)));
    traffic.VmTestLive(VmTraffic.Parked(8703ul, new Vector4(0.0, 20.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 1, "one behind our V removed; the second within 0.5 s not; the one in sight waits");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: 3 crowd vehicle(s) of our own held back (inside a higher-ranked player's region)", "all three held back");
    traffic.VmTestStart(10.6, 7u);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 2, "the second, 0.6 s on");
  }

  // One that stands in our V's sight and goes nowhere: drawn out after 10 s
  // (parked; 4 s in a lane), then removed. It stayed for as long as our V
  // looked, 96 s on our screen alone (pair-near-cars, 2026-12-27).
  public static func TestShareFadesOneThatStaysInSight() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 1);
    TandemVmSetInt("disposed", 0);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestLive(VmTraffic.Parked(8704ul, new Vector4(0.0, 20.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    traffic.VmTestNow(19.0);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 0, "it may drive off yet");
    traffic.VmTestNow(20.1);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 0, "drawn out, not gone at once");
    traffic.VmTestNow(21.2);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 1, "gone, our V looking still");
  }

  public static func TestShareRemovesAbandonedTraffic() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 1);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    // A car of the crowd's traffic its driver left (its traffic slot gone,
    // its stub still the crowd's), and one no crowd made (a quest's,
    // unmarked): the first goes, the second stays.
    let abandoned = VmTraffic.World(8711ul, new Vector4(0.0, -30.0, 0.0, 1.0));
    abandoned.vmCrowdSpawned = true;
    traffic.VmTestLive(VmTraffic.World(8712ul, new Vector4(0.0, -40.0, 0.0, 1.0)));
    traffic.VmTestLive(abandoned);
    traffic.VmTestShare(system);
    traffic.VmTestStart(10.6, 7u);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 1, "the abandoned crowd car removed, the quest's left");
  }

  // own_crowd = keep (a player's choice): held back, none removed.
  public static func TestShareKeepsOwnCrowd() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 1);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    TandemVmSetStr("setting:own_crowd", "keep");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestLive(VmTraffic.Parked(8701ul, new Vector4(0.0, -30.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    traffic.VmTestStart(10.6, 7u);
    traffic.VmTestShare(system);
    TandemVmEqualInt(TandemVmGetInt("disposed"), 0, "none removed");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: 1 crowd vehicle(s) of our own held back (inside a higher-ranked player's region)", "held back all the same");
  }

  // The share full (96 of ours): a new one 20 m from our V takes the place
  // of the farthest shared, which is dropped.
  public static func TestShareSwapsTheFarthest() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let i = 1;
    while i <= 96 {
      let far = i == 50 ? 140.0 : 110.0;
      traffic.VmTestAdd(VmTraffic.Ours(Cast<Uint32>(i), Cast<Uint64>(8400 + i), new Vector4(Cast<Float>(i), far, 0.0, 1.0)));
      i += 1;
    }
    traffic.VmTestLive(VmTraffic.World(8600ul, new Vector4(0.0, 20.0, 0.0, 1.0)));
    traffic.VmTestShare(system);
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 96, "still 96");
    let ids = "";
    for car in cars {
      if car.id == 50u || car.id == 7001u {
        ids += s" \(car.id)";
      }
    }
    TandemVmEqualStr(ids, " 7001", "the new one in, the farthest out");
    TandemVmAssert(StrContains(TandemVmGetStr("street"), "| spawn 7001 | gone 50 | states 1 "), "announced, then the farthest gone");
    TandemVmAssert(!StrContains(TandemVmGetStr("street"), " 50 51 "), "the farthest's state not sent");
  }

  // The checks: a vehicle shared with no proxy is spawned after 2 s; a
  // proxy no longer shared (its removal lost) is removed.
  public static func TestCheckMissingAndOrphans() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    VmStreet.Share(41u, new Vector4(0.0, 30.0, 0.0, 1.0));
    traffic.VmTestCheck(10.0);
    traffic.VmTestCheck(11.0);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 0, "not yet: within 2 s");
    traffic.VmTestCheck(12.5);
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 1, "spawned after 2 s");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: check: vehicle 41 is shared and had no proxy: spawned", "said");
    TandemVmAssert(!cars[0].mine && cars[0].health == 0.5, "a proxy, its owner's health");
    TandemVmSet("shared", new VmStreet());
    VmStreet.RunBy(41u, 9u);
    traffic.VmTestCheck(13.5);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 0, "gone from the record: removed");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: check: vehicle 41 is no longer shared: proxy removed", "said");
  }

  // A proxy's body gone: timed from the check that saw it gone, asked for
  // again 3 s later, said as a fallback.
  public static func TestCheckRespawnsAGoneBody() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    VmStreet.Share(42u, new Vector4(0.0, 30.0, 0.0, 1.0));
    let car = new TandemCar();
    car.id = 42u;
    car.body = EntityID.FromHash(8501ul);
    car.record = t"Vehicle.Test";
    car.y = 30.0;
    traffic.VmTestAdd(car);
    traffic.VmTestCheck(10.0);
    TandemVmAssert(car.goneSince == 10.0, "gone from now");
    traffic.VmTestCheck(12.9);
    TandemVmAssert(car.body == EntityID.FromHash(8501ul), "not yet: 3 s");
    traffic.VmTestCheck(13.1);
    TandemVmEqualInt(car.goneTries, 1, "asked for again");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "street: check: vehicle 42's body was gone for 3"), "said");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "street body respawned: vehicle 42's body was gone for 3 s (1 in a row)", "a fallback, registered");
    TandemVmAssert(car.body != EntityID.FromHash(8501ul), "a new body asked for");
    TandemVmAssert(StrContains(TandemVmGetStr("created"), "Vehicle.Test at 0;"), "of its record, where it was last said");
    TandemVmSet(s"spawning:\(EntityID.GetHash(car.body))", new VmStreet());
    traffic.VmTestCheck(20.0);
    TandemVmAssert(car.goneSince == 0.0 && car.goneTries == 1, "its body on its way: not gone, its tries kept");
  }

  // An AV flies on its own game's path, which a body another game spawned
  // does not follow (three handed over in flight stood still in the sky,
  // pair-partner-riders 2026-12-23). One of ours that left our world is
  // not handed to the partner near it, as a car is: it goes. One handed
  // to us onto a proxy body (inherited from a player that is gone) is
  // refused: it goes rather than hang there.
  public static func TestAnAvIsNeverHandedOnItsPath() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(5u, VmScene.Npc(9002ul, t"Character.Test", new Vector4(0.0, 60.0, 0.0, 1.0)));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = new TandemCar();
    car.id = 1u;
    car.body = EntityID.FromHash(8601ul);
    car.record = t"Vehicle.Test";
    car.mine = true;
    car.y = 50.0;
    car.turn = new Quaternion(0.0, 0.0, 0.0, 1.0);
    traffic.VmTestAdd(car);
    let av = new TandemCar();
    av.id = 2u;
    av.body = EntityID.FromHash(8602ul);
    av.record = t"Vehicle.Test";
    av.mine = true;
    av.y = 50.0;
    av.turn = new Quaternion(0.0, 0.0, 0.0, 1.0);
    av.path = true;
    traffic.VmTestAdd(av);
    traffic.VmTestShare(system);
    let said = TandemVmGetStr("street");
    TandemVmAssert(StrContains(said, "give 1 to 5"), "the car that left our world handed to the partner near it");
    TandemVmAssert(!StrContains(said, "give 2"), "the AV not handed");
    TandemVmAssert(StrContains(said, "gone 2"), "the AV gone from every world");
    // Handed to us (inherited) onto a proxy body of ours: refused, forgotten.
    TandemVmSetStr("street", "");
    let body = new VmAv();
    TandemVmPlace(body, EntityID.FromHash(8603ul), new Vector4(0.0, 20.0, 60.0, 1.0), 0.0);
    TandemVmSetNative(body, "managed", ToVariant(true));
    let proxy = new TandemCar();
    proxy.id = 3u;
    proxy.body = body.GetEntityID();
    proxy.record = t"Vehicle.Test";
    traffic.VmTestAdd(proxy);
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 3u;
    take.player = 5u;
    take.reason = 16;
    take.amount = 1.0;
    traffic.VmTestTake(take);
    TandemVmEqualStr(TandemVmGetStr("street"), "answer 3 false", "refused");
    TandemVmAssert(!proxy.mine, "not ours");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "refused, an AV our copy cannot fly"), "said why");
  }

  // One that waits behind a wreck, our V not looking, a partner looking: that
  // partner's game takes it, as one that drives; not before 10 s, not to one
  // that looks away.
  public static func TestAWaitingCarGoesToThePartnerWhoSeesIt() -> Void {
    TandemVmEqualStr(TandemVmTestTraffic.WaitsBefore(-20.0, 12.0), "give 64 to 5", "it looks at it: its game's");
    TandemVmAssert((TandemVmGetInt("givenFlags") & 1) == 0, "with its driver: it drives on there");
    TandemVmEqualStr(TandemVmTestTraffic.WaitsBefore(-20.0, 5.0), "", "just taken over: not yet");
    TandemVmEqualStr(TandemVmTestTraffic.WaitsBefore(20.0, 12.0), "", "it looks away");
  }

  // What is said of a car waiting `waited` s behind a wreck, player 5's V at
  // `y`, looking along +Y.
  private static func WaitsBefore(y: Float, waited: Float) -> String {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(60.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(5u, VmScene.Npc(9002ul, t"Character.Test", new Vector4(0.0, y, 0.0, 1.0)));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let wreck = VmTraffic.Ours(63u, 8803ul, new Vector4(0.0, 8.0, 0.0, 1.0));
    wreck.y = 8.0;
    wreck.flags = 4;
    traffic.VmTestAdd(wreck);
    let car = VmTraffic.Ours(64u, 8804ul, new Vector4(0.0, 0.1, 0.0, 1.0));
    car.y = 0.1;
    car.joins = true;
    car.takenAt = 10.0;
    traffic.VmTestAdd(car);
    traffic.VmTestNow(10.0 + waited);
    TandemVmSetStr("street", "");
    traffic.VmTestShare(system);
    let said = TandemVmGetStr("street");
    return StrContains(said, "give 64 to 5") ? "give 64 to 5" : "";
  }

  // A street car we run that a partner's car hit on its screen: pushed here,
  // out of its lane, into the traffic again once it stands.
  public static func TestAStreetCarRammedByAPartnerIsPushed() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    TandemVmSetInt("vmHolds", 0);
    let car = VmTraffic.Ours(65u, 8805ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    car.flags = 32;
    traffic.VmTestAdd(car);
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(8805ul)) as VmCar;
    body.vmCrowd = true;
    TandemVmSetInt("streetPushed", 65);
    TandemVmSetInt("streetPush", 1);
    traffic.VmTestShoves();
    TandemVmEqualInt(body.vmWoken, 0, "a nudge: its driver's business");
    TandemVmSetInt("streetPushed", 65);
    TandemVmSetInt("streetPush", 5);
    traffic.VmTestShoves();
    TandemVmEqualInt(body.vmWoken, 1, "pushed");
    TandemVmEqualInt(TandemVmGetInt("vmHolds"), 101, "out of the traffic's hands");
    TandemVmAssert(car.shovedAt > 0.0, "noted");
    traffic.VmTestShoves();
    TandemVmEqualInt(body.vmWoken, 1, "once");
    traffic.VmTestNow(11.0);
    traffic.VmTestShare(system);
    TandemVmAssert(car.shovedAt > 0.0 && body.vmWoken == 1, "not yet");
    traffic.VmTestNow(13.0);
    traffic.VmTestShare(system);
    TandemVmAssert(car.shovedAt == 0.0, "back");
    TandemVmEqualInt(body.vmWoken, 2, "into the traffic");
  }

  // One stuck behind a wreck: in our V's sight, or by it, the engine lets a
  // joining car drive onto its lane, nothing is put into the wreck: it goes at
  // once. It stood there with its driver for as long as a V was near.
  public static func TestACarBehindAWreckGoesInOurSight() -> Void {
    TandemVmAssert(TandemVmTestTraffic.BehindAWreck(25.0, false), "out of our sight: it waits, the engine would put it on");
    TandemVmAssert(!TandemVmTestTraffic.BehindAWreck(25.0, true), "our V looks at it: it goes");
    TandemVmAssert(!TandemVmTestTraffic.BehindAWreck(10.0, false), "beside our V: it goes");
    TandemVmAssert(TandemVmTestTraffic.BehindAWreck(70.0, true), "far off, small in our view: it waits");
  }

  // Whether a standing car handed over, a wreck 8 m ahead of it, still waits
  // after 0.6 s; our V `off` m from it, seeing it or not.
  private static func BehindAWreck(off: Float, seen: Bool) -> Bool {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(off, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let wreck = VmTraffic.Ours(63u, 8803ul, new Vector4(0.0, 8.0, 0.0, 1.0));
    wreck.y = 8.0;
    wreck.flags = 4;
    traffic.VmTestAdd(wreck);
    let car = VmTraffic.Ours(64u, 8804ul, new Vector4(0.0, 0.1, 0.0, 1.0));
    car.mine = false;
    traffic.VmTestAdd(car);
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 64u;
    take.player = 5u;
    take.reason = 16;
    take.y = 0.1;
    take.flags = 32;
    take.amount = 1.0;
    TandemVmSet("GetCameraSystem", seen ? new VmLooksWest() : null);
    traffic.VmTestTake(take);
    traffic.VmTestNow(10.6);
    traffic.VmTestShare(system);
    TandemVmSet("GetCameraSystem", null);
    return car.joins;
  }

  // Handed over standing in a queue: it waits until the car ahead is gone,
  // then joins our lanes, asked twice a second (16777289 put in 16777284,
  // pair-traffic-drivers 2026-12-26); on the move, it joins at once.
  public static func TestAStandingCarHandedOverWaitsForTheWay() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(40.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let ahead = VmTraffic.Ours(61u, 8801ul, new Vector4(0.5, 8.0, 0.0, 1.0));
    ahead.y = 8.0;
    ahead.x = 0.5;
    traffic.VmTestAdd(ahead);
    let car = VmTraffic.Ours(62u, 8802ul, new Vector4(0.0, 0.1, 0.0, 1.0));
    car.mine = false;
    traffic.VmTestAdd(car);
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 62u;
    take.player = 5u;
    take.reason = 16;
    take.y = 0.1;
    take.flags = 32;
    take.amount = 1.0;
    traffic.VmTestTake(take);
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(8802ul)) as VmCar;
    TandemVmAssert(car.mine && car.joins && body.vmWoken == 0, "ours, and waiting behind the car ahead");
    TandemVmPlace(GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(8801ul)), EntityID.FromHash(8801ul), new Vector4(0.5, 30.0, 0.0, 1.0), 0.0);
    traffic.VmTestNow(10.3);
    traffic.VmTestShare(system);
    TandemVmAssert(car.joins, "not asked again before half a second");
    traffic.VmTestNow(10.6);
    traffic.VmTestShare(system);
    TandemVmAssert(!car.joins && body.vmWoken == 1, "the way clear: joined, once");
    car.mine = false;
    ahead.y = 8.0;
    take.dy = 9.0;
    traffic.VmTestTake(take);
    TandemVmAssert(!car.joins && body.vmWoken == 2, "on the move: at once");
  }

  // Inherited, its last owner's word "no driver" on it: a car of the lanes
  // drives on (three stood for good with a queue behind, pair-near-cars
  // 2026-12-27); a parked one, or one whose driver got out, stays.
  public static func TestAnInheritedLaneCarDrivesOn() -> Void {
    TandemVmAssert(TandemVmTestTraffic.InheritedDrives(256 + 33), "a lane car, no driver in it: it drives on");
    TandemVmAssert(!TandemVmTestTraffic.InheritedDrives(33), "a parked one stays");
    TandemVmAssert(!TandemVmTestTraffic.InheritedDrives(256 + 129), "its driver got out: it stays");
  }

  private static func InheritedDrives(flags: Int32) -> Bool {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(60.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = VmTraffic.Ours(65u, 8805ul, new Vector4(0.0, 0.1, 0.0, 1.0));
    car.mine = false;
    traffic.VmTestAdd(car);
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 65u;
    take.player = 5u;
    take.reason = 16;
    take.flags = flags;
    take.amount = 1.0;
    traffic.VmTestTake(take);
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(8805ul)) as VmCar;
    return car.mine && body.vmWoken == 1;
  }

  // One of the traffic's lanes that left our world, its driver kept out of it
  // by the engine: given as one that drives, or it stands in the taker's lane
  // for good; a parked one, a wreck and an abandoned one as they are.
  public static func TestALaneCarThatLeftDrivesOnAtItsTaker() -> Void {
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(true, false, 33), 32, "a lane car, no driver in it: driving, lights on");
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(true, false, 32), 32, "with its driver: as it is");
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(true, true, 33), 33, "parked by the crowd: parked");
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(false, false, 1), 1, "neither: as it is");
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(true, false, 5), 5, "a wreck");
    TandemVmEqualInt(TandemVmTestTraffic.LostAs(true, false, 129), 129, "its driver got out");
  }

  // A hand-over at a speed no street car has (38980 m/s once, 2026-12-31).
  public static func TestAStreetCarsSpeed() -> Void {
    let fine = TandemTraffic.StreetSpeed(new Vector4(12.0, 9.0, 0.0, 0.0), 32);
    TandemVmAssert(AbsF(Vector4.Length(fine) - 15.0) < 0.01, "15 m/s: as it is");
    let shot = TandemTraffic.StreetSpeed(new Vector4(0.0, 40.0, 0.0, 0.0), 32);
    TandemVmAssert(AbsF(shot.Y - 15.0) < 0.01, "40 m/s: its way, at 15");
    let chase = TandemTraffic.StreetSpeed(new Vector4(0.0, 50.0, 0.0, 0.0), 2);
    TandemVmAssert(AbsF(chase.Y - 50.0) < 0.01, "the police's: as it is");
    let absurd = TandemTraffic.StreetSpeed(new Vector4(38980.0, 0.0, 0.0, 0.0), 2);
    TandemVmAssert(Vector4.Length(absurd) < 0.01, "38980 m/s: from rest");
  }

  // The flags a car of ours is given with as its body left our world.
  private static func LostAs(lane: Bool, parked: Bool, flags: Int32) -> Int32 {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(5u, VmScene.Npc(9002ul, t"Character.Test", new Vector4(0.0, 60.0, 0.0, 1.0)));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = new TandemCar();
    car.id = 1u;
    car.body = EntityID.FromHash(8601ul);
    car.record = t"Vehicle.Test";
    car.mine = true;
    car.y = 50.0;
    car.turn = new Quaternion(0.0, 0.0, 0.0, 1.0);
    car.lane = lane;
    car.crowdParked = parked;
    car.flags = flags;
    traffic.VmTestAdd(car);
    // Looked for on another body for 0.8 s before (ComesBack).
    car.lostAt = 1.0;
    TandemVmSetInt("givenFlags", -1);
    traffic.VmTestShare(system);
    return TandemVmGetInt("givenFlags");
  }

  // A car we give is our body as its proxy from that tick (BecomeProxy),
  // while the record the scripts read may not show the give yet: the old
  // list (not shared: it was ours) with its new owner already. No orphan
  // then (two of twelve handovers left our car untracked and spawned its
  // proxy again 3 s later, fixj 2026-12-23); one still after a second. A
  // car given back within that second is ours again, as it was.
  public static func TestAGivenCarIsNoOrphanInItsTick() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 1u);
    let car = VmTraffic.Ours(51u, 8701ul, new Vector4(0.0, 40.0, 0.0, 1.0));
    traffic.VmTestAdd(car);
    let back = VmTraffic.Ours(52u, 8702ul, new Vector4(0.0, 45.0, 0.0, 1.0));
    traffic.VmTestAdd(back);
    let give: TandemStreetEvent;
    give.kind = 6;
    give.id = 51u;
    give.player = 5u;
    traffic.VmTestGive(give);
    give.id = 52u;
    traffic.VmTestGive(give);
    TandemVmAssert(StrContains(TandemVmGetStr("street"), "give 51 to 5"), "given");
    TandemVmAssert(!car.mine && car.givenAt == 10.0, "our body its proxy");
    VmStreet.RunBy(51u, 5u);
    VmStreet.RunBy(52u, 5u);
    traffic.VmTestCheck(10.0);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 2, "the old list, its new owner: kept in its tick");
    TandemVmAssert(car.body == EntityID.FromHash(8701ul), "the same body");
    TandemVmAssert(!StrContains(TandemVmGetStr("log"), "proxy removed"), "not judged an orphan");
    // Given back within the second (refused by the taker): ours again.
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 52u;
    take.player = 5u;
    take.reason = 16;
    take.flags = 1;
    take.amount = 1.0;
    traffic.VmTestTake(take);
    TandemVmAssert(back.mine && !back.held && back.givenAt == 0.0, "given back: ours, no hold, no wait left");
    TandemVmAssert(back.body == EntityID.FromHash(8702ul), "on its own body");
    // The record caught up: shared, it stays as it is (nothing spawned).
    VmStreet.Share(51u, new Vector4(0.0, 40.0, 0.0, 1.0));
    traffic.VmTestCheck(10.5);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 2, "both still listed");
    TandemVmAssert(car.body == EntityID.FromHash(8701ul), "no new body");
    TandemVmAssert(!StrContains(TandemVmGetStr("log"), "had no proxy"), "nothing spawned again");
    // After the second, an orphan still goes.
    TandemVmSet("shared", new VmStreet());
    traffic.VmTestCheck(11.5);
    let left = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(left), 1, "the orphan removed");
    TandemVmAssert(left[0] == back, "ours stays");
    TandemVmEqualStr(TandemVmGetStr("log"), "street: check: vehicle 51 is no longer shared: proxy removed", "said");
  }

  // A car of ours on a body we spawned (handed over, or inherited from a
  // player that is gone) never stays in our world untracked (nine, then
  // sixteen such stood about the host after two leaves, pair-partner-riders
  // 2026-12-23): out of everyone's reach, or at the session's end, it is
  // left over, to go once settled and out of sight. One of our world's own
  // stays, and so does one a player took.
  public static func TestASpawnedCarOfOursIsLeftOver() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let spawned = VmTraffic.Ours(1u, 8701ul, new Vector4(0.0, 160.0, 0.0, 1.0));
    TandemVmSetNative(GameInstance.FindEntityByID(GetGameInstance(), spawned.body), "managed", ToVariant(true));
    traffic.VmTestAdd(spawned);
    let own = VmTraffic.Ours(2u, 8702ul, new Vector4(0.0, 170.0, 0.0, 1.0));
    traffic.VmTestAdd(own);
    traffic.VmTestShare(system);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 0, "both out of reach: off our list");
    TandemVmAssert(IsDefined(system.Leftovers().Find(spawned.body)), "the spawned one left over");
    TandemVmAssert(!IsDefined(system.Leftovers().Find(own.body)), "our world's own left to the game");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "a car of ours on a body we spawned goes once settled and out of sight"), "said");
    // The session's end: a spawned one of ours in reach goes too; one a
    // player took stays theirs.
    let near = VmTraffic.Ours(3u, 8703ul, new Vector4(0.0, 20.0, 0.0, 1.0));
    TandemVmSetNative(GameInstance.FindEntityByID(GetGameInstance(), near.body), "managed", ToVariant(true));
    traffic.VmTestAdd(near);
    let claimed = VmTraffic.Ours(4u, 8704ul, new Vector4(0.0, 25.0, 0.0, 1.0));
    TandemVmSetNative(GameInstance.FindEntityByID(GetGameInstance(), claimed.body), "managed", ToVariant(true));
    claimed.claimed = true;
    traffic.VmTestAdd(claimed);
    traffic.End();
    TandemVmAssert(IsDefined(system.Leftovers().Find(near.body)), "the session over: the spawned one left over");
    TandemVmAssert(!IsDefined(system.Leftovers().Find(claimed.body)), "one a player claimed stays");
    TandemVmAssert(StrContains(TandemVmGetStr("log"), "street: session over: 1 vehicle(s) of ours on bodies we spawned left over to go"), "counted");
  }

  // Another game's car a driver sat in here, 8751, `far` m behind our V (or
  // ahead, where the camera looks),
  // no longer shared as the session goes on (its game dropped it).
  private static func DroppedAfterADriver(far: Float, opt ahead: Bool) -> ref<TandemTraffic> {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("inView", 0);
    TandemVmSetInt("leftoversQueued", 0);
    TandemVmSetInt("deleted", 0);
    TandemVmSetInt("vehiclesGated", 0);
    TandemVmSetTime(100.0);
    VmTandemSystem.Register();
    let mounting = VmMounting.Register();
    mounting.vmOurs = EntityID.FromHash(0ul);
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let car = VmTraffic.Car(51u, VmScene.Car(8751ul, t"Vehicle.Test", new Vector4(0.0, ahead ? far : -far, 0.0, 1.0)), 32, 1.0);
    car.record = t"Vehicle.Test";
    traffic.VmTestAdd(car);
    traffic.MarkSeated(51u);
    return traffic;
  }

  private static func Drop(traffic: ref<TandemTraffic>) -> Void {
    let gone: TandemStreetEvent;
    gone.kind = 2;
    gone.id = 51u;
    gone.reason = 0;
    traffic.VmTestGone(gone);
  }

  // One the host kept until the session's end stood for 36 minutes across a
  // road, on its screen alone (2026-12-24): it goes in the session, settled
  // and out of sight, never at once, through the plugin's gated removal.
  public static func TestADroppedCarSomeoneSatInGoes() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmTestTraffic.Drop(traffic);
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(8751ul));
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 0, "off our list");
    TandemVmAssert(IsDefined(system.Leftovers().Find(EntityID.FromHash(8751ul))), "left over to go, the session on");
    system.Leftovers().Sweep(system, 101.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "someone just out of it: not yet");
    TandemVmAssert(!TandemLeftovers.RemoveNow(body), "nor by the plugin");
    system.Leftovers().Sweep(system, 106.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "settled and out of sight: handed to the plugin");
    TandemVmEqualInt(TandemVmGetInt("deleted") + TandemVmGetInt("vehiclesGated"), 0, "never deleted from the tick");
    TandemVmAssert(TandemLeftovers.RemoveNow(body), "deleted on the game thread's frame");
  }

  // A partner's V still in it: it stays, whatever the time; once out, 5 s
  // more.
  public static func TestADroppedCarAPlayerSitsInStays() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    puppet.seatedIn = EntityID.FromHash(8751ul);
    ArrayPush(system.m_puppets, puppet);
    TandemVmTestTraffic.Drop(traffic);
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(8751ul));
    system.Leftovers().Sweep(system, 120.0);
    TandemVmEqualStr(system.Leftovers().Query("why"), "1", "someone in it");
    TandemVmAssert(!TandemLeftovers.RemoveNow(body), "refused to the plugin too");
    TandemVmTestTraffic.Again(traffic, -200.0);
    TandemVmAssert(traffic.VmTestCars()[0].body != EntityID.FromHash(8751ul), "nor the next car's body, a player in it");
    puppet.seatedIn = EntityID.FromHash(0ul);
    system.Leftovers().Sweep(system, 124.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "just out: not yet");
    system.Leftovers().Sweep(system, 126.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "out for 5 s: it goes");
    puppet.mountedCar = EntityID.FromHash(8751ul);
    puppet.seatFlight = 1;
    TandemVmAssert(!TandemLeftovers.RemoveNow(body), "a player on its way into it at the last moment: refused");
  }

  // Before our eyes it stays; out of sight, it goes.
  public static func TestADroppedCarInViewStays() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(60.0, true);
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmTestTraffic.Drop(traffic);
    TandemVmSetInt("inView", 1);
    system.Leftovers().Sweep(system, 120.0);
    TandemVmEqualStr(system.Leftovers().Query("why"), "5", "in our sight");
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "it stays");
    TandemVmSetInt("inView", 0);
    system.Leftovers().Sweep(system, 121.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "out of sight: it goes");
  }

  private static func Again(traffic: ref<TandemTraffic>, y: Float) -> Void {
    let event: TandemStreetEvent;
    event.kind = 1;
    event.id = 51u;
    event.record = t"Vehicle.Test";
    event.appearance = n"None";
    event.entity = EntityID.FromHash(0ul);
    event.y = y;
    event.r = 1.0;
    traffic.VmTestAnnounce(event);
  }

  // The same car back before it went, further down the road: its body is
  // taken again and no longer goes. One handed to the plugin is not.
  public static func TestADroppedCarBackInTimeTakesItsBody() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmTestTraffic.Drop(traffic);
    TandemVmTestTraffic.Again(traffic, -230.0);
    TandemVmAssert(traffic.VmTestCars()[0].body == EntityID.FromHash(8751ul), "its body again");
    TandemVmAssert(!IsDefined(system.Leftovers().Find(EntityID.FromHash(8751ul))), "off the leftovers");
    TandemVmAssert(!TandemLeftovers.RemoveNow(GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(8751ul))), "and not removed");
    TandemVmTestTraffic.Drop(traffic);
    system.Leftovers().Sweep(system, 110.0);
    TandemVmTestTraffic.Again(traffic, -230.0);
    TandemVmAssert(traffic.VmTestCars()[0].body != EntityID.FromHash(8751ul), "on its way out: a new body");
  }

  // Our V gets into it before it went: V's car, it stays where V parks it.
  public static func TestADroppedCarOurVTakesStays() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmTestTraffic.Drop(traffic);
    TandemVmAssert(IsDefined(system.Leftovers().Find(EntityID.FromHash(8751ul))), "left over to go");
    traffic.VmTestMounts(EntityID.FromHash(8751ul));
    system.Leftovers().Sweep(system, 120.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 0, "V's: it stays");
  }

  // Our V drives it from afar (take control), its body 200 m off: it stays,
  // and goes 5 s after V lets go of it.
  public static func TestADroppedCarDrivenFromAfarStays() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    let body = GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(8751ul)) as VmCar;
    TandemVmTestTraffic.Drop(traffic);
    system.Leftovers().Sweep(system, 106.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "nobody at it: handed to the plugin");
    body.vmRemote = true;
    TandemVmAssert(!TandemLeftovers.RemoveNow(body), "V took control since: refused at the last moment");
    system.Leftovers().Sweep(system, 120.0);
    TandemVmEqualStr(system.Leftovers().Query("why"), "1", "driven from afar: someone at it");
    body.vmRemote = false;
    system.Leftovers().Sweep(system, 124.0);
    TandemVmEqualStr(system.Leftovers().Query("why"), "3", "just let go of: not yet");
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 1, "not handed again");
    system.Leftovers().Sweep(system, 126.0);
    TandemVmEqualInt(TandemVmGetInt("leftoversQueued"), 2, "5 s on: it goes");
  }

  // The session over: still to go, and no other session's car takes it.
  public static func TestADroppedCarOutlivesNoSessionAsASpare() -> Void {
    let traffic = TandemVmTestTraffic.DroppedAfterADriver(200.0);
    let system = TandemSystem.Of(GetGameInstance());
    TandemVmTestTraffic.Drop(traffic);
    traffic.End();
    TandemVmAssert(IsDefined(system.Leftovers().Find(EntityID.FromHash(8751ul))), "still left over to go");
    TandemVmTestTraffic.Again(traffic, -100.0);
    TandemVmAssert(traffic.VmTestCars()[0].body != EntityID.FromHash(8751ul), "not taken from 100 m away");
  }

  // Its body put off as it was announced (that moment's spawns were spent), a
  // car drives on, and the next one of its queue comes to stand where it was:
  // its body is asked for all the same, where it is now (pair-crowd-crossings,
  // 2026-12-24: never, 17 s on). One standing where it is now keeps it waiting.
  public static func TestAPutOffCarDroveOn() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    VmStreet.Share(45u, new Vector4(20.0, 0.0, 0.0, 1.0));
    VmStreet.Share(46u, new Vector4(20.5, 0.0, 0.0, 1.0));
    let car = new TandemCar();
    car.id = 45u;
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let next = VmTraffic.Car(46u, VmScene.Car(8846ul, t"Vehicle.Test", new Vector4(20.5, 0.0, 0.0, 1.0)), 32, 1.0);
    traffic.VmTestAdd(next);
    traffic.VmTestCheck(11.0);
    TandemVmAssert(!EntityID.IsDefined(car.body), "another one's body stands where it is: put off");
    TandemVmSetInt("drove to:45", 60);
    traffic.VmTestCheck(12.0);
    TandemVmAssert(EntityID.IsDefined(car.body), "it drove on: its body asked for");
    TandemVmAssert(StrContains(TandemVmGetStr("created"), "Vehicle.Test at 60;"), s"where it is now: \(TandemVmGetStr("created"))");
    TandemVmSetInt("drove to:45", 0);
  }

  // A partner's car: a body we spawned stands for it, asked for while ours
  // was still out of our world. Our own copy streams in there (a quest's or a
  // placed one the game never takes away): it is that car's body, not a
  // second car, and nothing new is announced.
  public static func TestOurCopyStreamsInLate() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8801ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let own = VmTraffic.World(8802ul, new Vector4(20.5, 0.0, 0.0, 1.0));
    let other = VmTraffic.World(8803ul, new Vector4(40.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(own);
    traffic.VmTestLive(other);
    traffic.VmTestShare(system);
    TandemVmAssert(car.body == own.GetEntityID(), "our own copy is its body now");
    TandemVmAssert(car.own && !car.mine, "still that player's car");
    TandemVmEqualStr(TandemVmGetStr("street"), "spawn 7001 | states 7001", "the other car alone announced");
  }

  // The same once that car was moved from where it was parked: known by the
  // spot its game announced it at. One someone sits in is left alone.
  public static func TestOurCopyOfACarMovedAway() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8811ul, t"Vehicle.Test", new Vector4(20.0, 30.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    car.y = 30.0;
    car.spot = TandemTrafficRules.SpotId(60.0, 0.0, 0.0);
    car.seated = true;
    traffic.VmTestAdd(car);
    let own = VmTraffic.World(8812ul, new Vector4(60.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(own);
    traffic.VmTestShare(system);
    TandemVmAssert(car.body == copy.GetEntityID(), "someone sat in it: left as it is");
    TandemVmSetStr("street", "");
    let again = new TandemTraffic();
    again.VmTestStart(10.0, 7u);
    car.seated = false;
    again.VmTestAdd(car);
    again.VmTestLive(own);
    again.VmTestShare(system);
    TandemVmAssert(car.body == own.GetEntityID(), "our copy at its old spot is its body now");
    TandemVmEqualStr(TandemVmGetStr("street"), "", "not announced as another car");
  }

  // A car of its record passing a parked one, or in a lane beside it, is no
  // copy of it.
  public static func TestAPassingCarIsNotTaken() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8831ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let passing = VmTraffic.World(8832ul, new Vector4(21.0, 0.0, 0.0, 1.0));
    TandemVmSetNative(passing, "velocity", ToVariant(new Vector4(0.0, 6.0, 0.0, 0.0)));
    TandemVmAssert(!traffic.VmTestTakesOver(passing), "it drives by");
    let laned = VmTraffic.World(8833ul, new Vector4(21.0, 0.0, 0.0, 1.0));
    laned.vmCrowd = true;
    TandemVmAssert(!traffic.VmTestTakesOver(laned), "it waits in its lane");
    TandemVmAssert(car.body == copy.GetEntityID(), "the parked one as it was");
  }

  // One of our crowd's we took out of our world (another game runs the
  // street there), or gone while our list still holds it, is nobody's body:
  // taken, that car had none until the next check.
  public static func TestOneOnItsWayOutIsNotTaken() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8871ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let leaves = VmTraffic.World(8872ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLeaving(leaves.GetEntityID());
    TandemVmAssert(!traffic.VmTestTakesOver(leaves), "on its way out");
    let gone = VmTraffic.World(8873ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    TandemVmRemove(gone);
    TandemVmAssert(!traffic.VmTestTakesOver(gone), "gone already");
    TandemVmAssert(car.body == copy.GetEntityID(), "it keeps its body");
    // (overlap_despawn = ask: the engine may never take it away.)
    let stays = VmTraffic.World(8874ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestAsked(stays.GetEntityID());
    TandemVmAssert(traffic.VmTestTakesOver(stays), "asked to go, and still there: taken");
  }

  // Once it has left, its id is free: a car the crowd parks under it within
  // the second is taken as any.
  public static func TestTheIdOfOneThatLeftIsFree() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8891ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let leaves = VmTraffic.World(8892ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLeaving(leaves.GetEntityID());
    traffic.VmTestDetached(leaves.GetEntityID());
    let next = VmTraffic.World(8892ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    TandemVmAssert(traffic.VmTestTakesOver(next), "another car under that id");
  }

  // The same as that game announces its car (AdoptOwn), in 0.4.0 too.
  public static func TestOneOnItsWayOutIsNotAdopted() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let at = new Vector4(20.0, 0.0, 0.0, 1.0);
    let own = VmTraffic.World(8881ul, at);
    traffic.VmTestLive(own);
    let car = new TandemCar();
    car.id = 6u;
    car.record = t"Vehicle.Test";
    car.flags = 1;
    car.x = 20.0;
    traffic.VmTestLeaving(own.GetEntityID());
    TandemVmAssert(!traffic.VmTestAdopts(car, at), "on its way out");
    let next = new TandemTraffic();
    next.VmTestStart(10.0, 7u);
    next.VmTestLive(own);
    TandemVmAssert(next.VmTestAdopts(car, at), "one that stays is its body");
  }

  // Placed with its driver, it is not parked by its flags: our own copy on its
  // very spot kept it without a body, its driver waiting for a seat
  // (2026-12-26). Once it has stood for 3 s ours is its body; one that drives
  // past ours takes nothing.
  public static func TestOneStandingWithItsDriverTakesOurCopy() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let own = VmTraffic.World(8882ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(own);
    VmStreet.Share(43u, new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = new TandemCar();
    car.id = 43u;
    car.record = t"Vehicle.Test";
    car.flags = 32;
    car.x = 20.0;
    traffic.VmTestAdd(car);
    let t = 10.0;
    while t < 12.9 {
      traffic.VmTestCheck(t);
      TandemVmAssert(!EntityID.IsDefined(car.body), "it may only be passing");
      t += 1.0;
    }
    while t < 20.0 {
      traffic.VmTestCheck(t);
      t += 1.0;
    }
    TandemVmAssert(car.body == own.GetEntityID(), "it stands: ours is its body");
    let passing = new TandemCar();
    passing.record = t"Vehicle.Test";
    passing.flags = 32;
    passing.stoodAt = t - 1.0;
    let next = new TandemTraffic();
    next.VmTestStart(t, 7u);
    next.VmTestLive(own);
    TandemVmAssert(!next.VmTestAdopts(passing, new Vector4(20.0, 0.0, 0.0, 1.0)), "one that passes takes nothing");
  }

  // Our V in its own copy of a car a partner drove off with: it stays our
  // V's, though the two were parked at one spot.
  public static func TestOurVsCarIsNoPair() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    TandemVmSetInt("notOurArea", 1);
    let ours = VmTraffic.Ours(1u, 8841ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    ours.spot = TandemTrafficRules.SpotId(20.0, 0.0, 0.0);
    let theirs = VmTraffic.Car(2u, VmScene.Car(8842ul, t"Vehicle.Test", new Vector4(300.0, 0.0, 0.0, 1.0)), 0, 1.0);
    theirs.record = t"Vehicle.Test";
    theirs.x = 300.0;
    theirs.spot = ours.spot;
    traffic.VmTestAdd(ours);
    traffic.VmTestAdd(theirs);
    traffic.VmTestTaken(ours.body);
    traffic.VmTestShare(system);
    TandemVmAssert(theirs.body == EntityID.FromHash(8842ul), "theirs keeps its body");
  }

  // Where another game runs our area, our parked car at the place of one of
  // its cars is that car's body; one of our traffic's, passing there with our
  // own driver at its wheel, is not (its rider never had a seat there: 20 s,
  // then seen standing, pair-riders-seated 2026-12-24).
  public static func TestAPassingCarIsNoPair() -> Void {
    TandemVmAssert(TandemVmTestTraffic.PairsWithTheirs(false), "parked there: one car");
    TandemVmAssert(!TandemVmTestTraffic.PairsWithTheirs(true), "driving by: another car");
  }

  // Nor one our V drives remotely past a car of its record: it stays the car
  // our V took (pair-remote-car, 2026-12-25).
  public static func TestACarDrivenFromAfarIsNoPair() -> Void {
    TandemVmAssert(!TandemVmTestTraffic.PairsWithTheirs(false, true), "our V drives it: another car");
  }

  // A car of ours 60 m from another V at `speed` along x: its riders asked for only
  // as it comes (0.5 ms of the owner's tick for all of them, pair-near-cars
  // 2026-12-27).
  public static func TestRidersOfACarThatComes() -> Void {
    TandemVmEqualInt(TandemVmTestTraffic.RidersAsked(0.0), 0, "it stands");
    TandemVmEqualInt(TandemVmTestTraffic.RidersAsked(-14.0), 0, "it goes");
    TandemVmEqualInt(TandemVmTestTraffic.RidersAsked(14.0), 1, "it comes");
  }

  private static func RidersAsked(speed: Float) -> Int32 {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let body = new VmSpeedingCar();
    body.vmSpeed = speed;
    let id = EntityID.FromHash(8871ul);
    TandemVmPlace(body, id, new Vector4(100.0, 0.0, 0.0, 1.0), 0.0);
    let car = VmTraffic.Car(9u, body, 0, 1.0);
    car.mine = true;
    traffic.VmTestAdd(car);
    TandemVmSetInt("riders spawned", 0);
    traffic.VmTestRiders(car, body, new Vector4(160.0, 0.0, 0.0, 1.0));
    return TandemVmGetInt("riders spawned");
  }

  // Two cars of one record at a light, both the host's, one handed to us with its
  // riders: taken for a pair, the other's driver never had its seat (pair-near-cars,
  // 2026-12-27).
  public static func TestTwoCarsOfOneGameAreNoPair() -> Void {
    TandemVmAssert(!TandemVmTestTraffic.PairsWithTheirs(false, false, 16777297u, 16777306u), "both the host's: two cars");
    TandemVmAssert(TandemVmTestTraffic.PairsWithTheirs(false, false, 33554441u, 16777306u), "each game's own: one car");
  }

  private static func PairsWithTheirs(laned: Bool, opt remote: Bool, opt our: Uint32, opt their: Uint32) -> Bool {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    TandemVmSetInt("notOurArea", 1);
    let ours = VmTraffic.Ours(our == 0u ? 9u : our, 8861ul, new Vector4(21.0, 0.0, 0.0, 1.0));
    let body = GameInstance.FindEntityByID(GetGameInstance(), ours.body) as VmCar;
    body.vmCrowd = laned;
    body.vmRemote = remote;
    let theirs = VmTraffic.Car(their == 0u ? 5u : their, VmScene.Car(8862ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0)), 32, 1.0);
    theirs.record = t"Vehicle.Test";
    theirs.x = 20.0;
    traffic.VmTestAdd(ours);
    traffic.VmTestAdd(theirs);
    traffic.VmTestShare(system);
    TandemVmSetInt("notOurArea", 0);
    return theirs.body == EntityID.FromHash(8861ul);
  }

  // Each game runs its own area and shares its own copy of one spot's car:
  // the higher id gives way after 2 s, its body the other's from then on; the
  // lower keeps its own, and so does one a player got into.
  public static func TestOneCarOfTwoOwnersAtOneSpot() -> Void {
    TandemVmAssert(TandemVmTestTraffic.SharesSpot(9u, 5u, 1.5) == 1, "not yet");
    TandemVmAssert(TandemVmTestTraffic.SharesSpot(9u, 5u, 2.5) == 2, "ours gives way");
    TandemVmAssert(TandemVmTestTraffic.SharesSpot(5u, 9u, 9.0) == 1, "theirs does, in its game");
  }

  // 1: both stay, 2: ours left the share, its body theirs now.
  private static func SharesSpot(mine: Uint32, other: Uint32, seconds: Float) -> Int32 {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    TandemVmSetInt("notOurArea", 0);
    let ours = VmTraffic.Ours(mine, 8845ul, new Vector4(26.0, 0.0, 0.0, 1.0));
    ours.spot = TandemTrafficRules.SpotId(20.0, 0.0, 0.0);
    let theirs = VmTraffic.Car(other, VmScene.Car(8846ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0)), 1, 1.0);
    theirs.record = t"Vehicle.Test";
    theirs.x = 20.0;
    theirs.spot = ours.spot;
    traffic.VmTestAdd(ours);
    traffic.VmTestAdd(theirs);
    traffic.VmTestShare(system);
    traffic.VmTestNow(10.0 + seconds);
    traffic.VmTestShare(system);
    let taken = theirs.body == EntityID.FromHash(8845ul);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), taken ? 1 : 2, "one car shared once given way");
    return taken ? 2 : 1;
  }

  // Handed a car whose spot is that of one of our own we run: one car from
  // then on.
  public static func TestTakenCarIsOurs() -> Void {
    TandemVmTestTraffic.TakesItsOwn(0, false, true);
    TandemVmTestTraffic.TakesItsOwn(4, false, false);
    TandemVmTestTraffic.TakesItsOwn(0, true, false);
  }

  // `joins`: our body is that car's now; else that car keeps its own (a
  // wreck, somebody in it), and ours goes from our world, in sight too.
  private static func TakesItsOwn(flags: Int32, seated: Bool, joins: Bool) -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 0);
    TandemVmSetInt("disposed", 0);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmTraffic.Parked(8847ul, new Vector4(0.0, 20.0, 0.0, 1.0));
    traffic.VmTestLive(copy);
    traffic.VmTestShare(system);
    let ours = traffic.VmTestCars()[0].id;
    let moved = VmScene.Car(8848ul, t"Vehicle.Test", new Vector4(6.0, 20.0, 0.0, 1.0));
    TandemVmSetNative(moved, "managed", ToVariant(true));
    moved.vmDestroyed = flags != 0;
    let theirs = VmTraffic.Car(5u, moved, 1, 1.0);
    theirs.record = t"Vehicle.Test";
    theirs.spot = TandemTrafficRules.SpotId(0.0, 20.0, 0.0);
    traffic.VmTestAdd(theirs);
    TandemVmSetStr("street", "");
    TandemVmSetInt("someone in it", seated ? 8848 : 0);
    let take: TandemStreetEvent;
    take.kind = 7;
    take.id = 5u;
    take.player = 5u;
    take.reason = 16;
    take.flags = 1 + flags;
    take.amount = 1.0;
    traffic.VmTestTake(take);
    TandemVmAssert(theirs.mine, "ours to run");
    TandemVmAssert(StrContains(TandemVmGetStr("street"), s"gone \(ours)"), "ours leaves the share at once");
    TandemVmAssert(Equals(theirs.body == copy.GetEntityID(), joins), "whose body stays");
    traffic.VmTestNow(20.0);
    traffic.VmTestShare(system);
    TandemVmEqualInt(ArraySize(traffic.VmTestCars()), 1, "one car shared, ours not announced again");
    TandemVmEqualInt(TandemVmGetInt("disposed"), joins ? 0 : 1, "ours out of our world, seen as it is");
    let at = copy.GetWorldPosition();
    TandemVmAssert(Equals(at.X > 5.0, joins), "where it was moved to");
    TandemVmSetInt("someone in it", 0);
  }

  // One of our crowd's of the record and at the spot of a wreck we run: gone when it is parked
  // and empty; one that drives by, or that somebody sits in, stays.
  public static func TestAPassingCarBesideAWreckStays() -> Void {
    TandemVmEqualInt(TandemVmTestTraffic.BesideAWreck(0.0, false), 1, "parked and empty: the same car twice, gone");
    TandemVmEqualInt(TandemVmTestTraffic.BesideAWreck(8.0, false), 0, "it drives by");
    TandemVmEqualInt(TandemVmTestTraffic.BesideAWreck(0.0, true), 0, "somebody sits in it");
  }

  private static func BesideAWreck(speed: Float, seated: Bool) -> Int32 {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("notOurArea", 0);
    TandemVmSetInt("disposed", 0);
    TandemVmSetStr("setting:overlap_despawn", "remove");
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8857ul, t"Vehicle.Test", new Vector4(6.0, 20.0, 0.0, 1.0));
    TandemVmSetNative(copy, "managed", ToVariant(true));
    copy.vmDestroyed = true;
    let wreck = VmTraffic.Car(5u, copy, 5, 0.0);
    wreck.record = t"Vehicle.Test";
    wreck.spot = TandemTrafficRules.SpotId(0.0, 20.0, 0.0);
    wreck.mine = true;
    traffic.VmTestAdd(wreck);
    let ours = VmTraffic.Parked(8856ul, new Vector4(0.0, 20.0, 0.0, 1.0));
    TandemVmSetNative(ours, "velocity", ToVariant(new Vector4(speed, 0.0, 0.0, 0.0)));
    traffic.VmTestLive(ours);
    TandemVmSetInt("someone in it", seated ? 8856 : 0);
    traffic.VmTestShare(system);
    TandemVmSetInt("someone in it", 0);
    return TandemVmGetInt("disposed");
  }

  // Our own copy moved while it was one shared car's body, then left by it:
  // still the body of the next that was parked at that spot.
  public static func TestOurCopyMovedAsAnothersBody() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    TandemVmSetInt("notOurArea", 0);
    let own = VmTraffic.Parked(8854ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(own);
    traffic.VmTestShare(system);
    TandemVmPlace(own, EntityID.FromHash(8854ul), new Vector4(26.0, 0.0, 0.0, 1.0), 0.0);
    traffic.VmTestForgetCars();
    let copy = VmScene.Car(8855ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.spot = TandemTrafficRules.SpotId(20.0, 0.0, 0.0);
    car.x = 20.0;
    traffic.VmTestAdd(car);
    TandemVmAssert(traffic.VmTestTakesOver(own), "the car of that spot");
    TandemVmAssert(car.body == own.GetEntityID(), "one body");
  }

  // The session over and a new one: a car moved in the first is still the car
  // of its first spot.
  public static func TestASpotOutlivesTheSession() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let body = VmTraffic.Parked(8853ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(body);
    traffic.VmTestShare(system);
    TandemVmPlace(body, EntityID.FromHash(8853ul), new Vector4(26.0, 0.0, 0.0, 1.0), 0.0);
    traffic.End();
    traffic.VmTestShare(system);
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 1, "announced in the next session");
    TandemVmAssert(cars[0].spot == TandemTrafficRules.SpotId(20.0, 0.0, 0.0), "the car of that spot still");
  }

  // A parked car of ours pushed 6 m while it was shared, then announced anew
  // (it went from the share meanwhile): as the car of its first spot, where
  // another game's world has its own.
  public static func TestAMovedCarKeepsItsSpot() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let body = VmTraffic.Parked(8851ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(body);
    traffic.VmTestShare(system);
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 1, "announced");
    TandemVmAssert(cars[0].spot == TandemTrafficRules.SpotId(20.0, 0.0, 0.0), "by its spot");
    TandemVmPlace(body, EntityID.FromHash(8851ul), new Vector4(26.0, 0.0, 0.0, 1.0), 0.0);
    traffic.VmTestForgetCars();
    traffic.VmTestShare(system);
    let again = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(again), 1, "announced anew");
    TandemVmAssert(again[0].spot == TandemTrafficRules.SpotId(20.0, 0.0, 0.0), "the car of that spot still");
  }

  // Its body left our world, and the crowd gave the id to a car parked
  // elsewhere before the next check: that one goes by its own spot.
  public static func TestASpotGoesWithItsBody() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let body = VmTraffic.Parked(8852ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(body);
    traffic.VmTestShare(system);
    traffic.VmTestForgetCars();
    traffic.VmTestDetached(body.GetEntityID());
    let next = VmTraffic.Parked(8852ul, new Vector4(45.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(next);
    traffic.VmTestShare(system);
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 1, "announced");
    TandemVmAssert(cars[0].spot == TandemTrafficRules.SpotId(45.0, 0.0, 0.0), "by where it stands");
  }

  // A placed car (its id the same in every game) a partner's game announced,
  // then moved away: our own copy, at its place, is that car's body.
  public static func TestAPlacedCarMovedAway() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8861ul, t"Vehicle.Test", new Vector4(20.0, 30.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 1.0);
    car.record = t"Vehicle.Test";
    car.x = 20.0;
    car.y = 30.0;
    car.spot = EntityID.FromHash(4294977100ul);
    traffic.VmTestAdd(car);
    let other = VmTraffic.World(4294977200ul, new Vector4(60.0, 0.0, 0.0, 1.0));
    TandemVmAssert(!traffic.VmTestTakesOver(other), "another placed car");
    let own = VmTraffic.World(4294977100ul, new Vector4(60.0, 0.0, 0.0, 1.0));
    TandemVmAssert(traffic.VmTestTakesOver(own), "the same one");
    TandemVmAssert(car.body == own.GetEntityID(), "its body now");
  }

  // One we run on a body we spawned (taken over from a player that left),
  // whole: our own copy takes its place, still ours; one that is hurt keeps
  // the body that shows it.
  public static func TestOurCopyOfACarWeTookOver() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let copy = VmScene.Car(8821ul, t"Vehicle.Test", new Vector4(20.0, 0.0, 0.0, 1.0));
    let car = VmTraffic.Car(5u, copy, 1, 0.5);
    car.record = t"Vehicle.Test";
    car.mine = true;
    traffic.VmTestAdd(car);
    let own = VmTraffic.World(8822ul, new Vector4(20.0, 0.0, 0.0, 1.0));
    TandemVmAssert(!traffic.VmTestTakesOver(own), "a hurt one keeps its body");
    car.health = 1.0;
    TandemVmAssert(traffic.VmTestTakesOver(own), "a whole one takes ours");
    TandemVmAssert(car.body == own.GetEntityID() && car.mine, "our own body, ours still");
  }
}

// An AV of the scene (AVObject): none of the game's, flown by nothing here.
public class VmAv extends AVObject {
  public func GetRecordID() -> TweakDBID {
    return t"Vehicle.Test";
  }

  public func IsVehicleRemoteControlled() -> Bool {
    return false;
  }

  public func IsCrowdVehicle() -> Bool {
    return false;
  }

  public func IsDestroyed() -> Bool {
    return false;
  }
}

@addMethod(TandemTraffic)
public func VmTestDetached(body: EntityID) -> Void {
  this.Detached(body);
}

@addMethod(TandemTraffic)
public func VmTestForgetCars() -> Void {
  ArrayClear(this.m_cars);
}

@addMethod(TandemTraffic)
public func VmTestLeaving(body: EntityID) -> Void {
  this.NoteLeaving(body);
}

@addMethod(TandemTraffic)
public func VmTestAsked(body: EntityID) -> Void {
  ArrayPush(this.m_despawnAsked, body);
}

@addMethod(TandemTraffic)
public func VmTestAdopts(car: ref<TandemCar>, at: Vector4) -> Bool {
  return this.AdoptOwn(car, at);
}

@addMethod(TandemTraffic)
public func VmTestTaken(body: EntityID) -> Void {
  ArrayPush(this.m_taken, body);
}

@addMethod(TandemTraffic)
public func VmTestTakesOver(vehicle: ref<VehicleObject>) -> Bool {
  return this.TakesOver(vehicle, vehicle.GetEntityID());
}

@addMethod(TandemTraffic)
public func VmTestMounts(body: EntityID) -> Void {
  this.PlayerMounts(body, n"seat_front_left");
}

@addMethod(TandemTraffic)
public func VmTestGone(event: TandemStreetEvent) -> Void {
  this.OnGone(event, TandemSystem.Of(this.m_game));
}

@addMethod(TandemTraffic)
public func VmTestAnnounce(event: TandemStreetEvent) -> Void {
  this.OnSpawn(event);
}

@addMethod(TandemTraffic)
public func VmTestPutOff(now: Float) -> Void {
  this.m_now = now;
  this.AskPutOff();
}

@addMethod(TandemTraffic)
public func VmTestBodied() -> array<Uint32> {
  let ids: array<Uint32>;
  for car in this.m_cars {
    if EntityID.IsDefined(car.body) {
      ArrayPush(ids, car.id);
    }
  }
  return ids;
}

public class TandemVmTestTrafficArrival {
  // Our V comes into another game's street: forty of its cars announced in
  // one tick, a hundred vehicles of our own world there, one of them on the
  // first car's spot. The first waits (a body of ours there, OwnNear), the
  // next two get a body (two a tick, MaySpawn), the rest wait for later
  // ticks; each is listed once (street-even-b: OwnNear asked only while a
  // spawn is left, the same answers).
  public static func TestArrivalBurstSpawns() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    TandemVmSetStr("created", "");
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let i = 0;
    while i < 100 {
      let along = Cast<Float>(i % 25) * 8.0 - 96.0;
      traffic.VmTestLive(VmTraffic.World(30000ul + Cast<Uint64>(i), new Vector4(Cast<Float>(i / 25) * 5.0, along, 0.0, 1.0)));
      i += 1;
    }
    traffic.VmTestLive(VmTraffic.World(30500ul, new Vector4(31.0, -100.0, 0.0, 1.0)));
    i = 0;
    while i < 40 {
      let event: TandemStreetEvent;
      event.kind = 1;
      event.id = 2000u + Cast<Uint32>(i);
      event.record = t"Vehicle.Other";
      event.x = 30.0;
      event.y = Cast<Float>(i) * 5.0 - 100.0;
      event.r = 1.0;
      traffic.VmTestAnnounce(event);
      i += 1;
    }
    let cars = traffic.VmTestCars();
    TandemVmEqualInt(ArraySize(cars), 40, "each announced car listed once");
    let bodied = "";
    for car in cars {
      if EntityID.IsDefined(car.body) {
        bodied += s"\(car.id);";
      }
    }
    TandemVmEqualStr(bodied, "2001;2002;", "two bodies this tick, none beside our own vehicle");
  }

  // The rest of them, a tick thirty times a second: eight a second at most,
  // the nearest first, all there within 6 s (pair-listen-npc, 2026-12-27: 25 s
  // for 48, one 16 m from our V the 28th). The one a vehicle of ours stands on
  // waits, and holds none up.
  public static func TestArrivalPutOffNearestFirst() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    traffic.VmTestLive(VmTraffic.World(30500ul, new Vector4(31.0, 0.0, 0.0, 1.0)));
    let i = 0;
    while i < 40 {
      let event: TandemStreetEvent;
      event.kind = 1;
      event.id = 2000u + Cast<Uint32>(i);
      event.record = t"Vehicle.Other";
      event.x = 30.0;
      event.y = Cast<Float>(i) * 8.0 - 160.0;
      event.r = 1.0;
      traffic.VmTestAnnounce(event);
      i += 1;
    }
    let order = "";
    let had = traffic.VmTestBodied();
    TandemVmEqualInt(ArraySize(had), 2, "two at once");
    let tick = 1;
    let second = 0;
    while tick <= 180 {
      traffic.VmTestPutOff(10.0 + Cast<Float>(tick) / 30.0);
      let now = traffic.VmTestBodied();
      TandemVmAssert(ArraySize(now) - ArraySize(had) <= 1, "one a tick at most");
      for id in now {
        if !ArrayContains(had, id) {
          second += 1;
          if tick <= 15 {
            order += s"\(id);";
          }
        }
      }
      had = now;
      if tick % 30 == 0 {
        TandemVmAssert(second <= 8, s"eight a second at most: \(second)");
        second = 0;
      }
      tick += 1;
    }
    TandemVmEqualStr(order, "2019;2021;2018;", "the nearest first, past the one ours stands on");
    TandemVmEqualInt(ArraySize(had), 39, "all but that one within 6 s");
    TandemVmAssert(!ArrayContains(had, 2020u), "that one waits");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no fallback");
  }
}

// A guest back in the session: its own car stands 3.7 m beside a car of the
// host's traffic, its bike 3.8 m ahead of another (pair-pillion-ride,
// 2026-12-26: neither had a body for as long as they stood, and their riders
// waited out of sight for a seat).
public class TandemVmTestTrafficBesideOurs {
  private static func Announce(traffic: ref<TandemTraffic>, id: Uint32, x: Float, y: Float) -> ref<TandemCar> {
    let event: TandemStreetEvent;
    event.kind = 1;
    event.id = id;
    event.record = t"Vehicle.Other";
    event.x = x;
    event.y = y;
    event.r = 1.0;
    traffic.VmTestAnnounce(event);
    let cars = traffic.VmTestCars();
    return cars[ArraySize(cars) - 1];
  }

  private static func Start() -> ref<TandemTraffic> {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    return traffic;
  }

  public static func TestOursStaysTheirsHasABody() -> Void {
    let traffic = TandemVmTestTrafficBesideOurs.Start();
    let system = VmTandemSystem.Register();
    let bike = VmTraffic.World(31001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    bike.vmPlayers = true;
    system.m_ownCar = bike.GetEntityID();
    traffic.VmTestLive(bike);
    let old = VmTraffic.World(31002ul, new Vector4(50.0, 0.0, 0.0, 1.0));
    old.vmPlayers = true;
    traffic.VmTestLive(old);
    let behind = TandemVmTestTrafficBesideOurs.Announce(traffic, 2101u, 0.0, -3.8);
    TandemVmAssert(EntityID.IsDefined(behind.body), "one stopped behind the bike every game has: its body here");
    let beside = TandemVmTestTrafficBesideOurs.Announce(traffic, 2102u, 53.7, 0.0);
    TandemVmAssert(EntityID.IsDefined(beside.body), "one beside our other car, clear of it: its body here");
  }

  public static func TestNoneInOurs() -> Void {
    let traffic = TandemVmTestTrafficBesideOurs.Start();
    VmTandemSystem.Register();
    let old = VmTraffic.World(31002ul, new Vector4(50.0, 0.0, 0.0, 1.0));
    old.vmPlayers = true;
    traffic.VmTestLive(old);
    let passing = VmTraffic.World(31003ul, new Vector4(100.0, 0.0, 0.0, 1.0));
    traffic.VmTestLive(passing);
    let nose = TandemVmTestTrafficBesideOurs.Announce(traffic, 2103u, 50.0, 4.0);
    TandemVmAssert(!EntityID.IsDefined(nose.body), "one that would touch our car alone here: none");
    let crowd = TandemVmTestTrafficBesideOurs.Announce(traffic, 2104u, 103.7, 0.0);
    TandemVmAssert(!EntityID.IsDefined(crowd.body), "beside a car of our own crowd, on its way out: none yet");
  }
}

public class VmSpeedingCar extends VmCar {
  public let vmSpeed: Float;

  public func GetLinearVelocity() -> Vector4 {
    return new Vector4(this.vmSpeed, 0.0, 0.0, 0.0);
  }
}

@addMethod(TandemTraffic)
public func VmTestRiders(car: ref<TandemCar>, body: ref<VehicleObject>, other: Vector4) -> Void {
  this.Said(car, body, body.GetWorldPosition());
  ArrayPush(this.m_roundCars, car);
  ArrayPush(this.m_roundBodies, body);
  let viewers: array<Vector4>;
  ArrayPush(viewers, new Vector4(0.0, 0.0, 0.0, 1.0));
  ArrayPush(viewers, other);
  this.Riders(viewers);
}
