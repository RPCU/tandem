// How the vehicles other games run are moved here (docs/architecture/
// vehicles.md, "How a copy is moved"): a player's car copy, a proxy of
// its traffic, put where its owner says every frame. Out of System.reds
// (TandemSystem.Moves() holds it), so that a change here re-runs only the
// scenarios that check it (tools/scenario-inputs.py).
public class TandemVehicleMoves {
  public let system: wref<TandemSystem>;
  // The car our V rides in that another game drives (Vehicles.reds Follow):
  // when it was last moved, the frames so far, the frames it was held.
  private let m_rideFrames: Int32;
  private let m_rideHeld: Int32;
  private let m_rideSaidAt: Float;
  // (test: "vehicle ride hold off") never hold our seat's car for a spawn.
  public let m_rideHoldOff: Bool;
  // (test: "vehicle camera watch on") the camera watch's car said every tick.
  public let m_cameraWatch: Bool;
  // (test: "vehicle move PATH") the path asked for this run, over tandem.ini.
  public let m_moveAsked: String;
  private let m_rideParent: EntityID;
  private let m_rideParentAt: Float;
  private let m_wheels: wref<VehicleObject>;
  private let m_wheelsAt: Float;
  // Our car's touches on the copies since the last tick, by body (Touched).
  public let m_touchBodies: array<EntityID>;
  public let m_touches: array<Float>;
  private let m_touchNext: Int32;
  // How the vehicles other games run are moved here (MoveBody): the path
  // of this run, the players' cars by body, and the counters of the report.
  public let m_moveRead: Bool;
  public let m_moveKinematic: Bool;
  // The kinematic path (vehicle_move = kinematic): each body moved is held
  // in the engine's kinematic state, and given its physics back once
  // nothing moves it (TickHeld).
  public let m_moveHold: Bool;
  private let m_moveMode: String;
  public let m_held: array<ref<TandemMoved>>;
  private let m_heldReleased: Int32;
  private let m_snapNotHeld: Int32;
  public let m_movers: array<ref<TandemMoved>>;
  private let m_movedKinematic: Int32;
  private let m_movedTeleport: Int32;
  private let m_snapFirst: Int32;
  private let m_snapJump: Int32;
  private let m_snapStalled: Int32;
  private let m_snapOff: Int32;
  private let m_moveRefused: Int32;
  // Holds the engine took away, asked again (moves::HoldLost).
  private let m_holdLost: Int32;
  // The early move left to MoveBody for a car the engine commands: said once.
  private let m_earlyCommandedSaid: Bool;
  private let m_moveFollowed: Int32;
  private let m_moveStalledBodies: Int32;
  // Bodies that stalled with their physics off by the engine (OffByEngine).
  private let m_physicsOff: Int32;
  private let m_moveError: Float;
  private let m_moveErrorBefore: Float;
  private let m_moveErrorAt: Float;

  // What else may move a body that does not follow (the log's words): its
  // crowd pattern ("stop": held out of its lane), a driver at its wheel, and
  // the crowd's lane drive (the traffic state, which a held car leaves:
  // moves::LeavesTraffic). The host's own crowd cars, proxies of a partner's
  // traffic, stalled 5 to 7 m from their place in pair sessions (2026-11-29
  // to 12-06: the lane drive, research §13.239). The physics state's bits
  // (§13.155): 0x1 traffic, 0x10 asleep, 0x100 our hold.
  public static func WhoDrives(car: ref<VehicleObject>) -> String {
    if !IsDefined(car) {
      return "no vehicle";
    }
    return s"crowd pattern \(NameToString(car.TandemTrafficPattern())), a driver \(VehicleComponent.HasActiveDriverMounted(car.GetGame(), car.GetEntityID())), in traffic \(car.IsInTrafficPhysicsState()), physics state \(TandemWheels.PhysicsState(car))";
  }

  // Farther than this from where its owner says it is, a body is put there
  // by a teleport (a spawn, a resync after a loading screen or a pause, a
  // jump of its owner's); nearer, it is moved.
  public static func SnapDistance() -> Float {
    return TandemMoveRules.SnapDistanceOf();
  }

  // The path of this run, read once and said once (tandem.ini vehicle_move,
  // vehicles.md "How a copy is moved"): teleports (vehicle_move = teleport); the
  // kinematic body (a body in the engine's kinematic state, put where its
  // owner says by the engine's own move, engine/vehicles.md §13.155); the
  // velocity move (that move on a simulated body, §13.141). A moved path the
  // layout check refused: teleports, said as a degradation.
  public func MovePath() -> Void {
    if this.m_moveRead {
      return;
    }
    this.m_moveRead = true;
    this.m_moveMode = StrLen(this.m_moveAsked) > 0 ? this.m_moveAsked : TandemNative.Setting("vehicle_move");
    // moves::Path: 1 the engine's move, 2 held kinematic, 4 off.
    let path = TandemMoveRules.MovePathOf(this.m_moveMode, TandemWheels.CanMove(), TandemWheels.CanHold());
    let off = (path & 4) != 0;
    this.m_moveKinematic = (path & 1) != 0;
    this.m_moveHold = (path & 2) != 0;
    if this.m_moveHold {
      TandemNative.Log(s"vehicles: the vehicles other games run are kinematic bodies the engine's move puts where their owner says (a teleport beyond \(TandemVehicleMoves.SnapDistance()) m, at a spawn, and for a body that does not follow)");
    } else if this.m_moveKinematic {
      TandemNative.Log(s"vehicles: the vehicles other games run are moved by the engine's velocity move (a teleport beyond \(TandemVehicleMoves.SnapDistance()) m, at a spawn, and for a body that does not follow)");
    } else {
      TandemNative.Log(s"vehicles: the vehicles other games run are teleported every frame (\(off ? "vehicle_move = teleport" : "the vehicle layout check failed")); the car our own V rides in every other frame while a body spawns");
      // Teleports are the default (vehicles.md "How a copy is moved"): only
      // a moved path asked for and unavailable is a degradation.
      if TandemMoveRules.PathRefused(path) { TandemDegraded.State("vehicle move", s"vehicle_move = \(this.m_moveMode), but the vehicle layout check failed: vehicles are teleported every frame"); }
    }
  }

  // Every tick: a body held in the engine's kinematic state that nothing
  // moved for half a second of world time (its owner's game no longer runs
  // it here: a car taken, handed over, a session over) gets its physics
  // back. A body at rest where its owner says is still moved (MoveBody sees
  // it every frame) and stays held.
  public func TickHeld() -> Void {
    if ArraySize(this.m_held) == 0 {
      return;
    }
    let now = this.system.WorldNow();
    let kept: array<ref<TandemMoved>>;
    for moved in this.m_held {
      if TandemMoveRules.StillHeld(moved.held, moved.at, now) {
        ArrayPush(kept, moved);
      } else {
        this.Release(moved);
      }
    }
    this.m_held = kept;
  }

  // A body of ours from now on (a proxy that becomes our car, a car our V
  // drives again): its physics back at once.
  public func ReleaseBody(body: EntityID) -> Void {
    let kept: array<ref<TandemMoved>>;
    for moved in this.m_held {
      if moved.body == body {
        this.Release(moved);
      } else {
        ArrayPush(kept, moved);
      }
    }
    this.m_held = kept;
  }

  // A body a player's car copy is from now on (a proxy a partner took:
  // TandemTraffic.TakeAdopted): its hold goes to the copy's mover (MoverOf),
  // as old as it was, so that a copy its driver's states move stays held
  // and one nothing moves gets its physics back as before (TickHeld).
  // Released by the proxy's mover half a second on, it fell out of the
  // copy's hold for a frame ("lost its kinematic hold").
  public func HandOver(moved: ref<TandemMoved>, body: EntityID) -> Void {
    if !IsDefined(moved) || !moved.held || moved.body != body {
      return;
    }
    ArrayRemove(this.m_held, moved);
    moved.held = false;
    let next = this.MoverOf(body);
    if !next.held {
      next.held = true;
      next.at = moved.at;
      next.atExact = moved.atExact;
      ArrayPush(this.m_held, next);
    }
  }

  // A proxy the game is about to blow up: its physics back now and never
  // held again (teleported to its owner's wreck from then on). The game's
  // explosion acts on a simulated car, as vanilla's always does, never on a
  // kinematic one (research vehicles.md §13.233: PhysX faulted in its solver
  // a fraction of a second after a held proxy blew up).
  public func Unhold(moved: ref<TandemMoved>, body: EntityID) -> Void {
    this.ReleaseBody(body);
    if IsDefined(moved) {
      moved.teleportOnly = true;
      moved.kinematic = false;
    }
  }

  public func Release(moved: ref<TandemMoved>) -> Void {
    if moved.held {
      moved.held = false;
      let car = GameInstance.FindEntityByID(this.system.GetGameInstance(), moved.body);
      if IsDefined(car) && TandemWheels.Hold(car, false) {
        this.m_heldReleased += 1;
        TandemNative.LogDebug(s"vehicles: body \(EntityID.ToDebugStringDecimal(moved.body)) has its physics back");
      }
    }
  }

  // A player's car copy, by its body.
  public func MoverOf(body: EntityID) -> ref<TandemMoved> {
    for moved in this.m_movers {
      if moved.body == body {
        return moved;
      }
    }
    if ArraySize(this.m_movers) >= 16 {
      ArrayErase(this.m_movers, 0);
    }
    let moved = new TandemMoved();
    moved.body = body;
    moved.players = true;
    ArrayPush(this.m_movers, moved);
    return moved;
  }

  // What our own V is mounted to (a seat, a slot it is carried in), read
  // once a frame.
  public func RideParent(now: Float) -> EntityID {
    if now != this.m_rideParentAt || now == 0.0 {
      this.m_rideParentAt = now;
      this.m_rideParent = EntityID.FromHash(0ul);
      let player = GetPlayer(this.system.GetGameInstance());
      if IsDefined(player) {
        let ride = GameInstance.GetMountingFacility(this.system.GetGameInstance()).GetMountingInfoSingleWithObjects(player);
        this.m_rideParent = ride.parentId;
      }
    }
    return this.m_rideParent;
  }

  // May the car our own V is mounted to be teleported this frame? A
  // teleport of our V's mount is a teleport of the player, and one every
  // frame keeps the population system from spawning anything (engine/
  // vehicles.md §13.141). So while a body of ours waits to spawn, only every
  // other frame. Measured 2026-11-22 on a riding guest: without the hold
  // its acceleration rms fell from 565 to 305 m/s², but 260 proxy bodies
  // in 50 s never came (cars missing from the passenger's street); with it,
  // none. The jolts go with the kinematic path, which teleports nothing.
  private func RideTeleportAllowed() -> Bool {
    this.m_rideFrames += 1;
    if this.m_rideHoldOff {
      return true;
    }
    let waiting = this.system.BodiesWaiting();
    if TandemMoveRules.RideTeleports(this.m_rideHoldOff, waiting, this.m_rideFrames) {
      return true;
    }
    this.m_rideHeld += 1;
    let now = this.system.Now();
    if now - this.m_rideSaidAt > 10.0 {
      this.m_rideSaidAt = now;
      TandemNative.Log(s"vehicles: our seat's car is not teleported every other frame while \(waiting) body(ies) spawn (\(this.m_rideHeld) frame(s) so far)");
    }
    return false;
  }

  // A vehicle another game runs (a player's car copy, a proxy of its
  // traffic) goes to where its owner says, every frame: by the engine's own
  // move, no teleport (the kinematic path: a kinematic body put there, with
  // the velocity of that motion; the velocity path: a simulated body given
  // the velocity that takes it there); by a teleport when it is new here,
  // farther than SnapDistance, or does not follow the move (asked 15 frames
  // in a row for 5 cm or more and not a fifth of the way there: woken up at
  // the third, teleported from then on); by teleports alone when the path
  // is off. A body at rest where its owner says (the same transform twice,
  // within 3 mm) is left alone until either changes by 5 cm. No world time
  // passed (a pause): nothing is moved.
  public func MoveBody(moved: ref<TandemMoved>, car: ref<GameObject>, position: Vector4, orientation: Quaternion) -> Void {
    this.MovePath();
    let now = this.system.WorldNow();
    let id = car.GetEntityID();
    let first = moved.body != id || !moved.placed;
    if first {
      if moved.held && moved.body != id {
        this.ReleaseBody(moved.body);
      }
      moved.body = id;
      moved.placed = false;
      moved.kinematic = false;
      moved.rested = false;
      moved.stalls = 0;
      moved.woken = false;
      moved.teleportOnly = false;
      moved.physicsOff = false;
      moved.holdLost = 0;
      moved.ram = 0;
    }
    // The step since its last move, exact: from the float clock it came out
    // 0.031 and 0.039 s in turn at 30 fps on an old save (TandemClock
    // WorldSeconds), and the body's velocity 12 % off every other frame.
    let exact = TandemClock.WorldSeconds(this.system.GetGameInstance());
    let step = TandemClock.Between(moved.atExact, exact);
    if !first && step <= 0.0 {
      return; // a pause: no world time passed
    }
    let is = car.GetWorldPosition();
    let to = Vector4(position.X, position.Y, position.Z, 1.0);
    if first {
      moved.said = to;
    } else if moved.players && this.Ramming(moved, car, is, to, orientation, now, exact, step) {
      return;
    }
    let gap = Vector4.Distance(is, to);
    let last = Vector4(moved.x, moved.y, moved.z, 1.0);
    if !first && moved.kinematic {
      // How far the body is from where the last move sent it, and whether
      // it moved at all. Moved already by this frame's early move: against
      // that move's target (against the last tick's, it read one frame of
      // motion, 0.77 m at 23 m/s, for a car that followed).
      let error = TandemWheels.RideEarlyMiss(car, is);
      if error < 0.0 {
        error = Vector4.Distance(is, last);
      }
      if error > this.m_moveError {
        this.m_moveError = error;
      }
      let before = Vector4(moved.px, moved.py, moved.pz, 1.0);
      // moves::StallStep: 1 woken now, 2 given up, 4 it followed; stalls / 8.
      let stall = TandemMoveRules.StallStep(Vector4.Distance(before, last), Vector4.Distance(is, before), gap, moved.stalls, moved.woken);
      moved.stalls = stall / 8;
      if (stall & 1) != 0 {
        moved.woken = true;
        let vehicle = car as VehicleObject;
        if IsDefined(vehicle) {
          vehicle.PhysicsWakeUp();
        }
      }
      if (stall & 4) != 0 {
        this.m_moveFollowed += 1;
      }
      if (stall & 2) != 0 && !this.OffByEngine(moved, car, gap) {
        moved.teleportOnly = true;
        moved.kinematic = false;
        this.m_moveStalledBodies += 1;
        if TandemMoveRules.StallSaid(this.m_moveStalledBodies) {
          // What it is, said in the fallback itself: the registry's line is
          // what a scenario's evidence keeps (pair-device-shortcircuit
          // 2026-12-01: the detail line was cut off).
          let stuck = car as VehicleObject;
          let what = s"\(IsDefined(stuck) ? TandemNames.Of(stuck.GetRecordID()) : "not a vehicle"), a crowd vehicle \(IsDefined(stuck) && stuck.IsCrowdVehicle()), ours \(!GameInstance.GetDynamicEntitySystem().IsManaged(id)), \(TandemVehicleMoves.WhoDrives(stuck)), held \(moved.held), woken \(moved.woken)";
          TandemDegraded.Fallback("vehicle teleported", s"body \(EntityID.ToDebugStringDecimal(id)) does not follow the kinematic move (15 frames, \(gap) m from its place; \(what))");
          TandemNative.Log(s"vehicles: body \(EntityID.ToDebugStringDecimal(id)) does not follow the kinematic move (15 frames, \(gap) m from its place, \(what)): teleported from now on");
        }
        if TandemMoveRules.PathFails(this.m_moveStalledBodies, this.m_moveFollowed) {
          this.m_moveKinematic = false;
          this.m_moveHold = false;
          TandemNative.Log("vehicles: the kinematic move moves nothing here (5 bodies, none followed): every vehicle is teleported from now on");
          TandemDegraded.State("vehicle move", "the kinematic move moves nothing here (5 bodies, none followed): every vehicle is teleported");
        }
      }
    }
    if TandemMoveRules.ErrorWindow(this.m_moveErrorAt, now) {
      this.m_moveErrorAt = now;
      this.m_moveErrorBefore = this.m_moveError;
      this.m_moveError = 0.0;
    }
    let same = TandemMoveRules.SameTransform(first, to.X - moved.x, to.Y - moved.y, to.Z - moved.z, orientation.i * moved.i + orientation.j * moved.j + orientation.k * moved.k + orientation.r * moved.r);
    // (a parked car rests 0.1 to 0.2 m from its owner's transform, on its own
    // suspension: moved every frame it never came nearer)
    if TandemMoveRules.StaysAtRest(same, moved.rested, gap) {
      moved.at = now;
      moved.atExact = exact;
      return;
    }
    // A body whose physics are not ready yet (a copy just spawned): left
    // where it spawned until they are, neither held, moved nor teleported;
    // the engine's setter and its teleport read them unchecked
    // (engine/puppets.md §13.198).
    if !TandemWheels.PhysicsReady(car) {
      return;
    }
    // The kinematic path: the body is held in the engine's kinematic state
    // from its first placement (no fall or bounce on our ground, nothing of
    // our world pushes it); TickHeld gives its physics back once nothing
    // moves it.
    // The hold is asked again at every move: the engine may take it away
    // and put a crowd car back on its lane (research §13.239), which the
    // hold takes it out of again.
    if TandemMoveRules.MayHold(this.m_moveHold, moved.teleportOnly) {
      let state = TandemWheels.PhysicsState(car);
      if TandemMoveRules.HoldLost(moved.held, state) {
        moved.holdLost += 1;
        this.m_holdLost += 1;
        if moved.holdLost == 1 {
          TandemNative.Log(s"vehicles: body \(EntityID.ToDebugStringDecimal(id)) lost its kinematic hold (physics state \(state), \(TandemVehicleMoves.WhoDrives(car as VehicleObject))): held again");
        }
      }
      if TandemWheels.Hold(car, true) {
        moved.held = true;
        if !ArrayContains(this.m_held, moved) {
          ArrayPush(this.m_held, moved);
        }
      }
    }
    // Its physics back (OffByEngine): moved again.
    if moved.physicsOff && !TandemVehicleMoves.PhysicsOff(car) {
      moved.physicsOff = false;
      TandemNative.LogDebug(s"vehicles: body \(EntityID.ToDebugStringDecimal(id)) has the engine's physics again: moved again");
    }
    let teleportOnly = moved.teleportOnly || moved.physicsOff;
    // (A body not held yet: teleported this frame, held on a later one.)
    if TandemMoveRules.MovesKinematic(this.m_moveKinematic, this.m_moveHold, moved.held, teleportOnly, first, gap) {
      // (Moved already by this frame's early move, before the game placed our
      // V in it: AskEarly. Not moved twice.)
      if TandemWheels.RideMovedEarly(car) || TandemWheels.Move(car, to, orientation, TandemMoveRules.MoveStep(step), moved.worldRate) {
        this.m_movedKinematic += 1;
        moved.px = is.X;
        moved.py = is.Y;
        moved.pz = is.Z;
        moved.kinematic = true;
        moved.rested = same;
        if same {
          moved.stalls = 0;
        }
        this.Moved(moved, to, orientation, now, exact);
        return;
      }
      // No body to move (or not a vehicle): this one is teleported.
      moved.teleportOnly = true;
      this.m_moveRefused += 1;
      TandemDegraded.Fallback("vehicle teleported", s"no body the engine can move for \(EntityID.ToDebugStringDecimal(id))");
    }
    if id == this.RideParent(now) && !this.RideTeleportAllowed() {
      return;
    }
    let reason = TandemMoveRules.SnapReason(first, this.m_moveKinematic, teleportOnly, this.m_moveHold, moved.held);
    if reason == 0 {
      this.m_snapFirst += 1;
    } else if reason == 1 {
      this.m_snapOff += 1;
    } else if reason == 2 {
      this.m_snapStalled += 1;
    } else if reason == 3 {
      this.m_snapNotHeld += 1;
    } else {
      this.m_snapJump += 1;
      TandemNative.LogDebug(s"vehicles: body \(EntityID.ToDebugStringDecimal(id)) \(gap) m from its place: teleported");
    }
    if !TandemVehicles.Teleport(this.system.GetGameInstance(), car, to, Quaternion.ToEulerAngles(orientation)) {
      return;
    }
    this.m_movedTeleport += 1;
    moved.kinematic = false;
    moved.rested = same;
    this.Moved(moved, to, orientation, now, exact);
  }

  // The ride's frame (vehicles.md, "The ride's frame"; test: "vehicle ride
  // early on"): the car our V rides in that another game drives, held and
  // moved kinematic this tick, is moved by the next frame's PreBuckets
  // (engine/ride_frame.cpp), before the game places our V in it, and not by
  // MoveBody then; in any other state of it, by MoveBody alone. Asked every
  // tick: a car not asked is left to MoveBody. At rest too: MoveBody's rest
  // (the same transform within 2 mm, moves::Same) is judged per frame, and a
  // copy crawling through 0.1 m/s at 40 fps read as at rest for one frame,
  // the car handed back and taken over again (take 86, frames 11276 and
  // 11327; at 240 fps a car at 0.4 m/s would every other frame).
  public func AskEarly(car: ref<GameObject>, owner: Uint32) -> Void {
    if !TandemWheels.RideEarlyIs() {
      return;
    }
    let id = car.GetEntityID();
    if id != this.RideParent(this.system.WorldNow()) {
      return;
    }
    let moved = this.MoverOf(id);
    if moved.kinematic && moved.held && !moved.teleportOnly && !moved.physicsOff && !this.Commanded(car) {
      TandemWheels.RideEarlyFor(car, owner);
    } else {
      TandemWheels.RideEarlyFor(null, 0u);
    }
  }

  // A car the engine drives by a command of its own (an AI or quest
  // command: vehicleMoveSystem, which runs in PreBuckets beside our early
  // move, on another worker): two writers of one body in one group. We give
  // our copies none, but a story may: such a car is left to MoveBody, in
  // PostBuckets, after the engine's. Said once.
  private func Commanded(car: ref<GameObject>) -> Bool {
    let vehicle = car as VehicleObject;
    if !IsDefined(vehicle) || !vehicle.IsExecutingAnyCommand() {
      return false;
    }
    if !this.m_earlyCommandedSaid {
      this.m_earlyCommandedSaid = true;
      TandemNative.Log(s"vehicles: our seat's car \(EntityID.ToDebugStringDecimal(car.GetEntityID())) runs an engine command: moved by MoveBody, not early");
    }
    return true;
  }

  // (test: "vehicle camera watch on") the car our V is mounted to, for the
  // camera watch (engine/ride_frame.cpp), every tick: any car, ours too.
  public func TickCamera() -> Void {
    if !this.m_cameraWatch {
      return;
    }
    let parent = this.RideParent(this.system.WorldNow());
    TandemWheels.CameraWatchCar(GameInstance.FindEntityByID(this.system.GetGameInstance(), parent));
  }

  // Whether the engine has a body's own physics off by a bit of its
  // physics state that zeroes its rigid body (0x20, 0x40: research
  // vehicles.md §13.155), as on the crowd's parked and asleep cars: no
  // move of its rigid body, the kinematic one included, takes it anywhere.
  public static func PhysicsOff(car: ref<GameObject>) -> Bool {
    let state = TandemWheels.PhysicsState(car);
    return state > 0 && (state & 96) != 0;
  }

  // A body that did not follow the kinematic move with its physics off by
  // the engine (PhysicsOff): teleported while they are, moved again once
  // they are back, nothing given up for good (pair-glass-far 2026-12-22: a
  // proxy of the partner's traffic held by us, physics state 0x160, 150 m
  // from our V after its teleport away, was teleported for the rest of its
  // life). False: its physics are on, it is given up on (the fallback).
  private func OffByEngine(moved: ref<TandemMoved>, car: ref<GameObject>, gap: Float) -> Bool {
    if !TandemVehicleMoves.PhysicsOff(car) {
      return false;
    }
    moved.physicsOff = true;
    moved.stalls = 0;
    moved.woken = false;
    moved.kinematic = false;
    this.m_physicsOff += 1;
    let line = s"vehicles: body \(EntityID.ToDebugStringDecimal(moved.body)) does not follow the kinematic move with its physics off by the engine (physics state \(TandemWheels.PhysicsState(car)), \(gap) m from its place): teleported until they are back";
    if this.m_physicsOff <= 5 {
      TandemNative.Log(line);
    } else {
      TandemNative.LogDebug(line);
    }
    return true;
  }

  // The car our own V drives, read once a frame (null: none).
  private func OurWheels(now: Float) -> ref<VehicleObject> {
    if now != this.m_wheelsAt || now == 0.0 {
      this.m_wheelsAt = now;
      this.m_wheels = null;
      let game = this.system.GetGameInstance();
      let player = GetPlayer(game);
      if IsDefined(player) && VehicleComponent.IsDriver(game, player) {
        this.m_wheels = GameInstance.FindEntityByID(game, this.RideParent(now)) as VehicleObject;
      }
    }
    return this.m_wheels;
  }

  // The copy has its weight here now (Ramming): the engine works a hit of ours
  // on it out between two cars.
  public func HasWeight(id: EntityID) -> Bool {
    for moved in this.m_movers {
      if moved.body == id {
        return moved.ram > 0;
      }
    }
    return false;
  }

  // Our car touched that copy, which was pushed by `impact` m/s (the engine's
  // bump event, off any thread: fixed slots, taken on the tick by TakeTouch).
  public func Touched(body: EntityID, impact: Float) -> Void {
    let i = ArrayFindFirst(this.m_touchBodies, body);
    if i < 0 {
      i = this.m_touchNext % 8;
      this.m_touchNext += 1;
      if i < 0 || i >= ArraySize(this.m_touchBodies) {
        return;
      }
      this.m_touchBodies[i] = body;
      this.m_touches[i] = 0.0;
    }
    this.m_touches[i] = MaxF(this.m_touches[i], impact);
  }

  private func TakeTouch(body: EntityID) -> Float {
    let i = ArrayFindFirst(this.m_touchBodies, body);
    if i < 0 {
      return 0.0;
    }
    let touch = this.m_touches[i];
    this.m_touches[i] = 0.0;
    return touch;
  }

  // A partner's car, or bike, that our car runs into (vehicle-combat.md, "Two
  // players' cars"; the rules: tandem/ramming.hpp): held where its driver's
  // game says it was a wall. Just before the touch it has its weight back, moved
  // still by its driver's stream; hit, it is its physics' for a moment, then led
  // back, at no speed a car has not. Never the one our V rides in. True: moved
  // here, not by MoveBody.
  // script logic: it reads two bodies and moves one; when is ramming.hpp's.
  private func Ramming(moved: ref<TandemMoved>, car: ref<GameObject>, is: Vector4, said: Vector4, turn: Quaternion, now: Float, exact: Double, step: Float) -> Bool {
    let ours = this.OurWheels(now);
    // (A street of a hundred goes through here each frame: most end so.)
    if moved.ram == 0 && (!IsDefined(ours) || Vector4.Distance(ours.GetWorldPosition(), said) > 40.0) {
      moved.said = said;
      return false;
    }
    let id = car.GetEntityID();
    let body = car as VehicleObject;
    let seconds = TandemMoveRules.MoveStep(step);
    let their = (said - moved.said) * (1.0 / seconds);
    moved.said = said;
    // (Our world slowed, a copy's speed reads off: moves::MoveSeconds.)
    let times = GameInstance.GetTimeSystem(this.system.GetGameInstance());
    let slowed = IsDefined(times) && times.IsTimeDilationActive();
    if !IsDefined(body) || IsDefined(car as AVObject) || !this.m_moveHold || moved.teleportOnly || moved.physicsOff || slowed || id == this.RideParent(now) {
      return this.Unram(moved);
    }
    let at = IsDefined(ours) ? ours.GetWorldPosition() : Vector4(0.0, 0.0, 0.0, 0.0);
    let going = IsDefined(ours) ? ours.GetLinearVelocity() : Vector4(0.0, 0.0, 0.0, 0.0);
    let yaw = IsDefined(ours) ? ours.GetWorldYaw() : 0.0;
    let rams = IsDefined(ours) && TandemRamRules.Rams(at, going, yaw, said, their, body.GetWorldYaw());
    let touch = this.TakeTouch(id);
    if moved.ram == 0 && !rams {
      return false;
    }
    let faces = body.GetWorldOrientation();
    let speed = moved.ram > 0 ? Vector4.Length(body.GetLinearVelocity()) : 0.0;
    let gap = Vector4.Distance(is, said - their * seconds);
    let next = TandemRamRules.Next(moved.ram, rams, touch, IsDefined(car as BikeObject), now - moved.ramAt, gap, TandemRamRules.Angle(faces, turn), speed, moved.ram < 2 || this.IsClear(moved.body, said, at), moved.ram < 3 || TandemSight.Seen(this.system.GetGameInstance(), body, 1.5, 2.5));
    if next == 0 {
      return this.Unram(moved);
    }
    moved.at = now;
    moved.atExact = exact;
    if next >= 4 {
      this.PutBack(moved, next == 5, speed, gap);
      return true;
    }
    if next == 1 && rams || next != moved.ram {
      moved.ramAt = now;
    }
    if next != moved.ram {
      this.RamPhase(moved, body, next, touch, gap);
    }
    if next == 2 {
      return true;
    }
    let to = TandemRamRules.Toward(is, body.GetWorldYaw(), said, their, at, going, yaw, next == 3, seconds);
    let turned = next == 3 ? TandemRamRules.Turned(faces, turn, seconds) : turn;
    if !TandemWheels.Move(car, to, turned, seconds, moved.worldRate) {
      return this.Unram(moved);
    }
    this.Moved(moved, to, turned, now, exact);
    return true;
  }

  // Into its next phase: its weight back, hit, or on its way back.
  private func RamPhase(moved: ref<TandemMoved>, body: ref<VehicleObject>, next: Int32, touch: Float, gap: Float) -> Void {
    if moved.ram == 0 {
      this.ReleaseBody(moved.body);
      body.PhysicsWakeUp();
    }
    if next == 2 {
      let player = this.system.LastCarOwnerOf(moved.body);
      let traffic = this.system.Traffic();
      let whose = player != 0u ? s"player \(player)'s \(IsDefined(body as BikeObject) ? "bike" : "car")" : s"vehicle \(IsDefined(traffic) ? traffic.ProxyOfBody(moved.body) : 0u)";
      TandemNative.Log(s"vehicles: our car hit \(whose): it gives way here (\(touch) m/s)");
    }
    if next == 3 && moved.ram == 2 {
      TandemNative.LogDebug(s"vehicles: the car we hit is led back, \(gap) m off its driver's word");
    }
    moved.ram = next;
  }

  // Nothing stands where its driver says it is: our car, or one of the street's.
  // script logic: it reads three lists of places; what follows is ramming.hpp's.
  private func IsClear(id: EntityID, said: Vector4, ours: Vector4) -> Bool {
    if ours.W > 0.0 && Vector4.Distance(ours, said) < 5.5 {
      return false;
    }
    for other in this.m_movers {
      if other.body != id && other.placed && Vector4.Distance(Vector4(other.x, other.y, other.z, 1.0), said) < 4.0 {
        return false;
      }
    }
    return !IsDefined(this.system.Traffic()) || this.system.Traffic().NoneAt(id, said, 4.0);
  }

  // It did not come back by itself, or goes as no car goes: put where its
  // driver says by a teleport (MoveBody's first placement: no speed read of
  // it), held as before.
  private func PutBack(moved: ref<TandemMoved>, fast: Bool, speed: Float, gap: Float) -> Void {
    this.Unram(moved);
    moved.placed = false;
    if fast {
      TandemDegraded.Fallback("ram too fast", s"body \(EntityID.ToDebugStringDecimal(moved.body)) our car hit read \(speed) m/s, \(gap) m from its place: held again");
      TandemNative.Log(s"vehicles: the car we hit read \(speed) m/s: held again, a wall");
    } else {
      TandemNative.LogDebug(s"vehicles: the car we hit is put back, \(gap) m off its driver's word");
    }
  }

  // No weight any more: held and moved by MoveBody again.
  private func Unram(moved: ref<TandemMoved>) -> Bool {
    if moved.ram != 0 {
      moved.ram = 0;
      moved.kinematic = false;
      moved.rested = false;
    }
    return false;
  }

  // Nothing is said of where it is now (its owner's stream stopped, a
  // state not yet heard): it comes to rest where it was last sent, rather
  // than roll on with the velocity of its last move.
  public func SettleBody(moved: ref<TandemMoved>, car: ref<GameObject>) -> Void {
    if !IsDefined(moved) || !moved.placed || moved.rested || moved.body != car.GetEntityID() {
      return;
    }
    this.MoveBody(moved, car, Vector4(moved.x, moved.y, moved.z, 1.0), Quaternion(moved.i, moved.j, moved.k, moved.r));
  }

  private func Moved(moved: ref<TandemMoved>, to: Vector4, orientation: Quaternion, now: Float, exact: Double) -> Void {
    moved.placed = true;
    moved.x = to.X;
    moved.y = to.Y;
    moved.z = to.Z;
    moved.i = orientation.i;
    moved.j = orientation.j;
    moved.k = orientation.k;
    moved.r = orientation.r;
    moved.at = now;
    moved.atExact = exact;
  }

  // (test: `street count`, `vehicle moves`) how the others' vehicles were
  // moved in this run.
  public func MoveReport() -> String {
    this.MovePath();
    let error = MaxF(this.m_moveError, this.m_moveErrorBefore);
    let path = this.m_moveHold ? "kinematic" : this.m_moveKinematic ? "velocity" : "teleport";
    return s"moves: path \(path), \(this.m_movedKinematic) moved by the engine, \(ArraySize(this.m_held)) held kinematic now, \(this.m_heldReleased) given their physics back, \(this.m_movedTeleport) teleports (\(this.m_snapFirst) first placements, \(this.m_snapJump) over \(TandemVehicleMoves.SnapDistance()) m, \(this.m_snapStalled) of bodies that do not follow, \(this.m_snapOff) with the path off, \(this.m_snapNotHeld) not held yet), \(this.m_moveStalledBodies) body(ies) that do not follow, \(this.m_moveRefused) refused, \(this.m_rideHeld) frame(s) our seat's car was not teleported, largest error \(error) m in the last 10 to 20 s, \(this.m_holdLost) hold(s) the engine took away";
  }

  // (test: "vehicle move PATH") this run's path, over tandem.ini's; the
  // bodies held so far get their physics back.
  public func Ask(path: String) -> Void {
    this.m_moveAsked = path;
    for moved in this.m_held {
      this.Release(moved);
    }
    ArrayClear(this.m_held);
    for moved in this.m_movers {
      moved.placed = false;
    }
    this.m_moveRead = false;
    this.MovePath();
  }
}
