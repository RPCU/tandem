// A car its driver left rolling (scripts/tandem/Wheels.reds; vehicle-combat.md,
// "The car rolls on, still ours"): how our roll ends (RollEnds), how long
// the others follow a partner's (RollerGoesOn, in the tick's order), the one stream that moves it
// (RollsByWord), and the car a VehicleExit names (OnExit).
public abstract class VmStubsRolls {
  // core's vehiclecombat::kRollUs and kRestSpeed.
  public static func TandemWheels_RollSeconds() -> Float {
    return 30.0;
  }

  public static func TandemWheels_RestSpeed() -> Float {
    return 0.5;
  }

  // proto::PlayerCar, IsStreetCar: a player's car is its player id.
  public static func TandemWheels_IsStreet(vehicle: Uint32) -> Bool {
    return vehicle >= 2147483648u;
  }

  public static func TandemWheels_OwnerOf(vehicle: Uint32) -> Uint32 {
    return vehicle;
  }

  // How fast its driver's world runs: not known.
  public static func TandemNative_RemoteVehicleWorldRate(player: Uint32) -> Float {
    return 0.0;
  }

  // The speed the player's newest state says (tenths of m/s; negative: none).
  public static func TandemNative_RemoteVehicleSpeed(player: Uint32) -> Float {
    let tenths = TandemVmGetInt("streamSpeedDm");
    return tenths < 0 ? -1.0 : Cast<Float>(tenths) / 10.0;
  }
}

@addMethod(TandemWheelsSync)
public func VmSet(game: GameInstance, you: Uint32, now: Float) -> Void {
  this.m_game = game;
  this.m_you = you;
  this.m_now = now;
}

@addMethod(TandemWheelsSync)
public func VmOwn(car: ref<VehicleObject>) -> Void {
  this.m_own = car;
}

@addMethod(TandemWheelsSync)
public func VmRoller(player: Uint32, body: EntityID, since: Float) -> ref<TandemWheelsRoller> {
  let roller = new TandemWheelsRoller();
  roller.player = player;
  roller.body = body;
  roller.since = since;
  ArrayPush(this.m_rollers, roller);
  return roller;
}

@addMethod(TandemWheelsSync)
public func VmRollers() -> array<ref<TandemWheelsRoller>> {
  return this.m_rollers;
}

@addMethod(TandemWheelsSync)
public func VmOnExit(event: TandemWheelsEvent, system: ref<TandemSystem>) -> Void {
  this.OnExit(event, system);
}

@addMethod(TandemWheelsSync)
public func VmFollowRollers(system: ref<TandemSystem>) -> Void {
  this.FollowRollers(system);
}

// What a car's frame asks of its mover: moved, and its next frame's early move
// (engine/ride_frame.cpp hands a car not asked on a tick back to MoveBody,
// and it stands a frame).
public class VmRollMoves extends TandemVehicleMoves {
  public let vmMoved: Int32;
  public let vmAsked: Int32;

  public func MoveBody(moved: ref<TandemMoved>, car: ref<GameObject>, position: Vector4, orientation: Quaternion) -> Void {
    this.vmMoved += 1;
  }

  public func AskEarly(car: ref<GameObject>, owner: Uint32) -> Void {
    if car.GetEntityID() == EntityID.FromHash(9300ul) && owner == 2u {
      this.vmAsked += 1;
    }
  }
}

public class TandemVmTestRolls {
  // Player 2 (the driver who got out, on foot) and the car 9300 rolling at
  // 12 m/s; our wheels at `now`, 2 s after the exit.
  private static func Scene(now: Float) -> ref<TandemWheelsSync> {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    let body = VmScene.Npc(7300ul, t"Character.Puppet", new Vector4(3.0, 5.0, 0.0, 1.0));
    system.Puppet(2u, body);
    let car = VmScene.Car(9300ul, t"Vehicle.Car", new Vector4(10.0, 5.0, 0.0, 1.0));
    TandemVmSetNative(car, "velocity", ToVariant(new Vector4(0.0, 12.0, 0.0, 0.0)));
    TandemVmSetInt("streamSpeedDm", 120);
    TandemVmSetInt("seatChanges", 4);
    TandemVmSetInt("seatVehicle", 0);
    let puppet = new TandemPuppet();
    puppet.player = 2u;
    puppet.id = EntityID.FromHash(7300ul);
    puppet.car = EntityID.FromHash(0ul);
    puppet.seatedIn = EntityID.FromHash(0ul);
    ArrayPush(system.m_puppets, puppet);
    let wheels = new TandemWheelsSync();
    wheels.VmSet(GetGameInstance(), 1u, now);
    system.m_wheels = wheels;
    return wheels;
  }

  private static func System() -> ref<VmTandemSystem> {
    return TandemSystem.Of(GetGameInstance()) as VmTandemSystem;
  }

  private static func Car() -> ref<GameObject> {
    return GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9300ul)) as GameObject;
  }

  // Our roll: on while it rolls; quietly over once our V is in a vehicle
  // again or a partner takes its wheel (their stream moves it); said at
  // rest when slow, over its time, or our V gone.
  public static func TestOurRollEnds() -> Void {
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, false, false, 3.0, 12.0), 0, "rolling: on");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(true, false, false, 3.0, 12.0), 1, "back in a vehicle: no last state");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, true, false, 3.0, 12.0), 1, "another at its wheel: no last state");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, false, false, 3.0, 0.3), 2, "slow: a last state at rest");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, false, true, 3.0, 12.0), 2, "our V gone: a last state at rest");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, false, false, 31.0, 12.0), 2, "its 30 s over");
    TandemVmEqualInt(TandemWheelsSync.RollEnds(false, false, false, 13.0, 12.0), 0, "past 12 s still rolling (downhill): on");
  }

  // A partner's car left rolling: followed while its driver is on foot and
  // in the session, nobody else at its wheel, its body here.
  public static func TestARollerIsFollowedWhileItRolls() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let roller = wheels.VmRoller(2u, EntityID.FromHash(9300ul), 100.0);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "followed while it rolls");
    TandemVmAssert(wheels.RollsByWord(EntityID.FromHash(9300ul)), "it rolls by its driver's word");
    TandemVmAssert(!wheels.RollsByWord(EntityID.FromHash(9301ul)), "another car does not");
    TandemVmAssert(TandemVmTestRolls.System().RolledByWord(EntityID.FromHash(9300ul)), "the system reads the same word (the owner aboard sends nothing)");
  }

  // Someone else takes the wheel while it rolls: their stream moves it.
  public static func TestAnotherAtTheWheelEndsTheRoller() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let roller = wheels.VmRoller(2u, EntityID.FromHash(9300ul), 100.0);
    let other = new TandemPuppet();
    other.player = 3u;
    other.seatedIn = EntityID.FromHash(9300ul);
    other.seatedSlot = n"seat_front_left";
    ArrayPush(TandemVmTestRolls.System().m_puppets, other);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "a partner at its wheel: not followed");
  }

  // The driver back in a car (this one, or another, its own or a
  // partner's): a seat in a car said since it got out; its one stream is
  // that car's.
  public static func TestTheDriverBackInEndsTheRoller() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let roller = wheels.VmRoller(2u, EntityID.FromHash(9300ul), 100.0);
    roller.seatChanges = 5;
    TandemVmSetInt("seatChanges", 5);
    TandemVmSetInt("seatVehicle", 1);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its seat as it got out (not yet read): followed");
    TandemVmSetInt("seatChanges", 6);
    TandemVmSetInt("seatVehicle", 0);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its leave said: followed");
    TandemVmSetInt("seatChanges", 7);
    TandemVmSetInt("seatVehicle", 1);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "a seat in a car since: not followed");
  }

  // One tick as the system runs it: the wheels first (the exit read, its
  // roller made, the rollers followed) while its puppet still sits in the
  // car (its Seat is read after, in DriveSeat); then the seat's leave; then
  // a new seat, in another car: the roller lives until that one.
  public static func TestTheRollerOutlivesItsTick() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let system = TandemVmTestRolls.System();
    system.m_puppets[0].car = EntityID.FromHash(9300ul);
    TandemVmSetInt("seatVehicle", 1);
    let event: TandemWheelsEvent;
    event.kind = 3;
    event.player = 2u;
    event.vehicle = 2u;
    event.a = 0;
    event.b = 1;
    wheels.VmOnExit(event, system);
    let rollers = wheels.VmRollers();
    TandemVmEqualInt(ArraySize(rollers), 1, "a roller made");
    let roller = rollers[0];
    TandemVmAssert(roller.body == EntityID.FromHash(9300ul), "its car, as its puppet still sits in it");
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), system), "its tick: followed (its seat not read yet)");
    system.m_puppets[0].car = EntityID.FromHash(0ul);
    TandemVmSetInt("seatChanges", 5);
    TandemVmSetInt("seatVehicle", 0);
    wheels.VmSet(GetGameInstance(), 1u, 102.1);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), system), "its seat left: followed");
    system.m_puppets[0].car = EntityID.FromHash(9400ul);
    TandemVmSetInt("seatChanges", 6);
    TandemVmSetInt("seatVehicle", 1);
    wheels.VmSet(GetGameInstance(), 1u, 104.0);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), system), "in another car: not followed");
  }

  // Our V rides on in a car its driver leaves at speed: the early move is
  // asked on the tick of the exit and on each after it, so the car is never
  // handed back to MoveBody, and does not stand a frame (vehicles.md, "The
  // ride's frame"; until 2026-12-24 a car left by a plain exit was parked).
  public static func TestTheEarlyMoveIsAskedAcrossTheExit() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let system = TandemVmTestRolls.System();
    let moves = new VmRollMoves();
    moves.system = system;
    system.m_moves = moves;
    TandemVmSetInt("placeSaid", 1);
    system.m_puppets[0].car = EntityID.FromHash(9300ul);
    TandemVmSetInt("seatVehicle", 1);
    let event: TandemWheelsEvent;
    event.kind = 3;
    event.player = 2u;
    event.vehicle = 2u;
    event.a = 0;
    event.b = 3;
    wheels.VmOnExit(event, system);
    wheels.VmFollowRollers(system);
    TandemVmEqualInt(moves.vmAsked, 1, "asked on the tick of the exit");
    system.m_puppets[0].car = EntityID.FromHash(0ul);
    TandemVmSetInt("seatChanges", 5);
    TandemVmSetInt("seatVehicle", 0);
    let tick = 1;
    while tick <= 5 {
      wheels.VmSet(GetGameInstance(), 1u, 102.0 + Cast<Float>(tick) * 0.03);
      wheels.VmFollowRollers(system);
      tick += 1;
    }
    TandemVmEqualInt(moves.vmAsked, 6, "and on every tick after it");
    TandemVmEqualInt(moves.vmMoved, 6, "moved on each");
    TandemVmSetInt("placeSaid", 0);
  }

  // Its body streamed out, its driver gone from the session, at rest, or
  // its time over: not followed.
  public static func TestTheRollerEnds() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let roller = wheels.VmRoller(2u, EntityID.FromHash(9300ul), 100.0);
    TandemVmAssert(!wheels.RollerGoesOn(roller, null, TandemVmTestRolls.System()), "its body streamed out");
    wheels.VmSet(GetGameInstance(), 1u, 131.0);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its 30 s over");
    wheels.VmSet(GetGameInstance(), 1u, 102.0);
    TandemVmSetNative(TandemVmTestRolls.Car(), "velocity", ToVariant(new Vector4(0.0, 0.0, 0.0, 0.0)));
    TandemVmSetInt("streamSpeedDm", 80);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its copy standing, its stream at 8 m/s: followed");
    TandemVmSetInt("streamSpeedDm", 2);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its stream at rest, its copy standing");
    TandemVmSetNative(TandemVmTestRolls.Car(), "velocity", ToVariant(new Vector4(0.0, 1.5, 0.0, 0.0)));
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its stream at rest, its copy still moving to its place: followed");
    TandemVmSetNative(TandemVmTestRolls.Car(), "velocity", ToVariant(new Vector4(0.0, 0.0, 0.0, 0.0)));
    TandemVmSetInt("streamSpeedDm", -1);
    TandemVmAssert(!wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "no stream");
    wheels.VmSet(GetGameInstance(), 1u, 100.2);
    TandemVmAssert(wheels.RollerGoesOn(roller, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "slow in its first half second: still followed");
    let empty = TandemVmTestRolls.Scene(102.0);
    let left = empty.VmRoller(5u, EntityID.FromHash(9300ul), 100.0);
    TandemVmAssert(!empty.RollerGoesOn(left, TandemVmTestRolls.Car(), TandemVmTestRolls.System()), "its driver left the session");
  }

  // One stream moves one car: a second exit of that player, or one said again
  // and again, is one car followed, the last it left. Each was followed for its
  // 30 s, a move of the car each, every tick.
  public static func TestOneCarAPlayerRolls() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    VmScene.Car(9400ul, t"Vehicle.Car", new Vector4(20.0, 5.0, 0.0, 1.0));
    let system = TandemVmTestRolls.System();
    let event: TandemWheelsEvent;
    event.kind = 3;
    event.player = 2u;
    event.vehicle = 2u;
    event.b = 1;
    system.m_puppets[0].car = EntityID.FromHash(9400ul);
    wheels.VmOnExit(event, system);
    system.m_puppets[0].car = EntityID.FromHash(9300ul);
    let i = 0;
    while i < 20 {
      wheels.VmOnExit(event, system);
      i += 1;
    }
    let rollers = wheels.VmRollers();
    TandemVmEqualInt(ArraySize(rollers), 1, "one car followed");
    TandemVmAssert(wheels.RollsByWord(EntityID.FromHash(9300ul)), "the last it left");
  }

  // A partner's plain exit from our car it drove (lent), rolling: the
  // roller is our own car, not the partner's last copy; a plain exit plays
  // its own way out (no hard exit marked).
  public static func TestALentCarsExitNamesTheOwnersCar() -> Void {
    let wheels = TandemVmTestRolls.Scene(102.0);
    let ours = VmScene.Car(9500ul, t"Vehicle.Car", new Vector4(20.0, 5.0, 0.0, 1.0));
    wheels.VmOwn(ours);
    let event: TandemWheelsEvent;
    event.kind = 3;
    event.player = 2u;
    event.vehicle = 1u;
    event.a = 0;
    event.b = 3;
    wheels.VmOnExit(event, TandemVmTestRolls.System());
    TandemVmAssert(wheels.RollsByWord(EntityID.FromHash(9500ul)), "our car, the one it drove, rolls by its word");
    TandemVmAssert(TandemVmTestRolls.System().m_puppets[0].hardExitAt == 0.0, "a plain exit: no hard exit marked");
  }
}

// An NPC's shot on a car (TandemWheelsSync.NpcShotOn): what core's rule
// (combat::NpcShotOnCar) is asked.
public abstract class VmStubsCarShots {
  // As core has it.
  public static func TandemCombatRules_NpcShotOnCar(npcOwner: Uint32, carOwner: Uint32, you: Uint32, handedToUs: Bool, handedAway: Bool) -> Int32 {
    TandemVmSetStr("carShot", s"npc of \(npcOwner) car of \(carOwner) us \(you) to us \(handedToUs) away \(handedAway)");
    if you == 0u || carOwner == 0u || npcOwner == 0u || !handedToUs && (npcOwner != you || handedAway) {
      return 0;
    }
    return carOwner == you ? 1 : (carOwner == npcOwner ? 0 : 2);
  }

  public static func TandemWheels_CarOf(player: Uint32) -> Uint32 {
    return player;
  }
}

public class VmShotsLately extends TandemShots {
  public let vmHanded: Bool;
  public let vmAway: Bool;

  public func IsSimulatedHit(hitEvent: ref<gameHitEvent>) -> Bool {
    return this.vmHanded;
  }

  public func HandedAway(hitEvent: ref<gameHitEvent>) -> Bool {
    return this.vmAway;
  }
}

public class VmCarShotSystem extends VmTandemSystem {
  public let vmDriver: Uint32;

  public func LastCarOwnerOf(id: EntityID) -> Uint32 {
    return this.vmDriver;
  }
}

public class TandemVmTestCarShots {
  // Us, whose car, the shooter (0 an NPC of ours, 1 a live proxy of player
  // 1's, 2 the same just died, 3 player 3's puppet, 4 ours, not shared yet), the
  // shot left to us, or by us to another.
  private static func On(you: Uint32, driver: Uint32, who: Int32, handed: Bool, away: Bool, type: gamedataAttackType) -> Int32 {
    VmScene.Reset();
    TandemVmSetStr("carShot", "");
    TandemVmSetInt("npcOwner", 1);
    let shooter = VmScene.Npc(8800ul, t"Character.Ganger", new Vector4(9.0, 0.0, 0.0, 1.0));
    let id = shooter.GetEntityID();
    let wheels = new TandemWheelsSync();
    wheels.VmSet(GetGameInstance(), you, 10.0);
    let system = new VmCarShotSystem();
    system.vmDriver = driver;
    system.m_you = you;
    system.m_npcs = new TandemNpcs();
    if who == 0 {
      system.m_npcs.VmTestKnown(7u, id);
    } else if who == 1 || who == 2 {
      let proxy = system.m_npcs.VmTestProxy(7u, id);
      proxy.dead = who == 2;
    } else if who == 3 {
      let puppet = new TandemPuppet();
      puppet.player = 3u;
      puppet.id = id;
      ArrayPush(system.m_puppets, puppet);
    }
    let shots = new VmShotsLately();
    shots.vmHanded = handed;
    shots.vmAway = away;
    let car = new VmCar();
    let hit = new gameHitEvent();
    hit.target = car;
    hit.attackData = new AttackData();
    hit.attackData.SetInstigator(shooter);
    hit.attackData.SetAttackType(type);
    return wheels.NpcShotOn(car, hit, system, shots);
  }

  public static func TestCarShots() -> Void {
    let shot = gamedataAttackType.Ranged;
    // Player 2 at its own wheel, the host's ganger shooting at it.
    TandemVmEqualInt(TandemVmTestCarShots.On(2u, 2u, 1, true, false, shot), 1, "our car: dealt here");
    TandemVmEqualStr(TandemVmGetStr("carShot"), "npc of 1 car of 2 us 2 to us true away false", "what the rule is asked");
    // The same shot on the host's game: for its looks.
    TandemVmEqualInt(TandemVmTestCarShots.On(1u, 2u, 0, false, true, shot), 0, "its copy at the owner's: nothing");
    // Player 2 rides in the host's car, then the host in player 2's.
    TandemVmEqualInt(TandemVmTestCarShots.On(2u, 1u, 1, true, false, shot), 0, "the host's car: its own shot hits it");
    TandemVmEqualInt(TandemVmTestCarShots.On(1u, 2u, 0, false, false, shot), 2, "a shot at the host in player 2's car: told");
    // A punch, a blast: another way.
    TandemVmEqualInt(TandemVmTestCarShots.On(2u, 2u, 1, true, false, gamedataAttackType.Melee), 0, "no shot");
    TandemVmEqualStr(TandemVmGetStr("carShot"), "", "the rule not asked");
  }

  // A shooter that is no NPC of ours is never taken for one: its own game
  // tells the hit, and here it would count twice.
  public static func TestNotOurShooter() -> Void {
    let shot = gamedataAttackType.Ranged;
    TandemVmEqualInt(TandemVmTestCarShots.On(1u, 2u, 3, false, false, shot), 0, "a partner's puppet, its bullet drawn here");
    TandemVmEqualStr(TandemVmGetStr("carShot"), "npc of 0 car of 2 us 1 to us false away false", "run by nobody the rule knows");
    TandemVmEqualInt(TandemVmTestCarShots.On(2u, 3u, 2, true, false, shot), 0, "a proxy just died, its bullet still flying");
    TandemVmEqualInt(TandemVmTestCarShots.On(2u, 2u, 2, true, false, shot), 0, "at our own car too");
    // One of our world with no session id yet is ours all the same.
    TandemVmEqualInt(TandemVmTestCarShots.On(1u, 2u, 4, false, false, shot), 2, "an NPC of ours not shared yet: told");
  }
}

// ---- a partner's shots on its copy (OnFire, RestGuns) ----

public class VmGunCar extends VmCar {
  public let vmCombat: Bool;
  public let vmBurst: Bool;
  public let vmShots: Int32;

  public func IsNPCShooting() -> Bool {
    return this.vmBurst;
  }

  public func EnableNPCCombat(enable: Bool) -> Void {
    this.vmCombat = enable;
  }

  public func NPCShoot(target: Vector4, shots: Uint32) -> Void {
    this.vmShots += 1;
  }
}

@addMethod(TandemWheelsSync)
public func VmFires(body: ref<VehicleObject>, now: Float) -> Void {
  this.m_now = now;
  this.Fires(body, new Vector4(50.0, 0.0, 0.0, 1.0));
}

@addMethod(TandemWheelsSync)
public func VmRest(now: Float, after: Float) -> Int32 {
  this.m_now = now;
  this.RestGuns(after);
  return ArraySize(this.m_firedBodies);
}

public class TandemVmTestCopyGuns {
  // NPC combat goes on for a shot told us, and off again 3 s after the last.
  public static func TestACopysGunsRest() -> Void {
    VmScene.Reset();
    let wheels = new TandemWheelsSync();
    let car = new VmGunCar();
    wheels.VmFires(car, 10.0);
    wheels.VmFires(car, 12.0);
    TandemVmAssert(car.vmCombat && car.vmShots == 2, "it fires");
    TandemVmEqualInt(wheels.VmRest(14.9, 3.0), 1, "between two bursts: kept");
    TandemVmAssert(car.vmCombat, "still on");
    car.vmBurst = true;
    TandemVmEqualInt(wheels.VmRest(16.0, 3.0), 1, "in a burst: later");
    car.vmBurst = false;
    TandemVmEqualInt(wheels.VmRest(16.1, 3.0), 0, "at rest");
    TandemVmAssert(!car.vmCombat, "off again");
  }

  // The session ends between two shots: off at once.
  public static func TestTheSessionsEndRestsThem() -> Void {
    VmScene.Reset();
    let wheels = new TandemWheelsSync();
    let car = new VmGunCar();
    wheels.VmFires(car, 10.0);
    TandemVmEqualInt(wheels.VmRest(10.1, -1.0), 0, "forgotten");
    TandemVmAssert(!car.vmCombat, "off");
  }
}
