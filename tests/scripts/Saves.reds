// scripts/tandem/System.reds' save rules outside the game: whether our V
// may be saved now (IsSavingLocked) and why not, in the pause menu's words
// (SaveBlocker), against core's progress rules (TandemSaveRules,
// core/src/progress.cpp).

// The rules as core/src/progress.cpp answers them.
public abstract class VmStubsSaves {
  public static func TandemSaveRules_SavingLocked(pilot: Bool, leftDown: Bool, down: Bool, inGame: Bool, you: Uint32, host: Bool, cleaning: Bool, followsHost: Bool) -> Bool {
    TandemVmSetStr("savingLocked", s"\(pilot) \(leftDown) \(down) \(inGame) \(you) \(host) \(cleaning) \(followsHost)");
    if pilot || leftDown || down {
      return true;
    }
    if inGame && you != 0u && !host {
      return true;
    }
    return cleaning || followsHost;
  }

  // 0 it can, 1 our world did not come back, 2 our V down, 3 another lock,
  // 4 combat, 5 a scene.
  public static func TandemSaveRules_SaveBlockerOf(dirty: Bool, leftDown: Bool, down: Bool, pilot: Bool, locks: array<String>) -> Int32 {
    if dirty {
      return 1;
    }
    if leftDown || down {
      return 2;
    }
    if pilot {
      return 3;
    }
    let why = 0;
    for reason in locks {
      if Equals(reason, "Combat") {
        return 4;
      }
      if Equals(reason, "Scene") || Equals(reason, "Quest") || Equals(reason, "Tier") {
        why = 5;
      } else if NotEquals(reason, "Script") && NotEquals(reason, "Nothing") && why == 0 {
        why = 3;
      }
    }
    return why;
  }

  // The game's own save locks (VmSaves.Lock).
  public static func GameInstance_IsSavingLocked(self: GameInstance, out locks: array<gameSaveLock>) -> Bool {
    locks = VmSaves.Get().locks;
    return ArraySize(locks) > 0;
  }

  // TandemVmSetInt("leaveStep", N); 6: our world did not come back.
  public static func TandemProgress_LeaveStep() -> Int32 {
    return TandemVmGetInt("leaveStep");
  }

  public static func TandemPilotNative_SavesLocked() -> Bool {
    return TandemVmGetInt("pilot") != 0;
  }

  // moves::Path (core/src/moves.cpp): 1 the engine's move, 2 held
  // kinematic, 4 off (teleports); kSnap 8 m.
  public static func TandemMoveRules_MovePathOf(mode: String, canMove: Bool, canHold: Bool) -> Int32 {
    let off = NotEquals(mode, "kinematic") && NotEquals(mode, "velocity");
    let hold = Equals(mode, "kinematic");
    let can = !off && canMove && (!hold || canHold);
    return (can ? 1 : 0) + (can && hold ? 2 : 0) + (off ? 4 : 0);
  }

  public static func TandemMoveRules_PathRefused(path: Int32) -> Bool {
    return (path & 5) == 0;
  }

  public static func TandemMoveRules_SnapDistanceOf() -> Float {
    return 8.0;
  }

  // TandemVmSetInt("canMove"/"canHold", 1): the layout checks passed.
  public static func TandemWheels_CanMove() -> Bool {
    return TandemVmGetInt("canMove") != 0;
  }

  public static func TandemWheels_CanHold() -> Bool {
    return TandemVmGetInt("canHold") != 0;
  }

  public static func TandemDegraded_State(id: String, reason: String) -> Void {
    TandemVmSetStr("degraded", id + ": " + reason);
  }

  // A tandem.ini switch's lesser path (host_world = off), as a state.
  public static func TandemDegraded_Chosen(id: String, reason: String) -> Void {
    TandemVmSetStr("degradedChosen", id + ": " + reason);
  }

  public static func TandemDegraded_Over(id: String) -> Void {
    TandemVmSetStr("degradedOver", TandemVmGetStr("degradedOver") + id + "; ");
  }
}

@addMethod(TandemSystem)
public func VmTestMovePath() -> String {
  let moves = this.Moves();
  moves.m_moveRead = false;
  moves.MovePath();
  return s"kinematic \(moves.m_moveKinematic) hold \(moves.m_moveHold)";
}

public class VmSaves {
  public let locks: array<gameSaveLock>;

  public static func Get() -> ref<VmSaves> {
    let saves = TandemVmGet("saves") as VmSaves;
    if !IsDefined(saves) {
      saves = new VmSaves();
      TandemVmSet("saves", saves);
    }
    return saves;
  }

  public static func Lock(reason: gameSaveLockReason) -> Void {
    let lock: gameSaveLock;
    lock.reason = reason;
    ArrayPush(VmSaves.Get().locks, lock);
  }
}

@addMethod(TandemSystem)
public func VmTestSession(inGame: Bool, you: Uint32, leftDown: Bool) -> Void {
  this.m_inGame = inGame;
  this.m_you = you;
  this.m_leftDown = leftDown;
}

@addMethod(TandemSystem)
public func VmTestSavingLocked() -> Bool {
  return this.IsSavingLocked();
}

// Our V held at a partner's optics; kept from the car a downed partner sits in.
@addMethod(TandemSystem)
public func VmTestHeld(optics: Bool, car: Bool) -> Void {
  this.m_optics = new TandemOptics();
  this.m_optics.m_held = optics;
  this.m_revive = new TandemRevive();
  this.m_revive.m_carRestricted = car;
}

// VehicleMoves.reds' move path (tandem.ini vehicle_move and the layout checks).
public class TandemVmTestMovePath {
  public static func TestMovePath() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmSetInt("canMove", 1);
    TandemVmSetInt("canHold", 1);
    TandemVmSetStr("setting:vehicle_move", "kinematic");
    TandemVmEqualStr(system.VmTestMovePath(), "kinematic true hold true", "kinematic: held, moved by the engine");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("log"), "vehicles: the vehicles other games run are kinematic bodies"), "said");
    TandemVmSetStr("setting:vehicle_move", "velocity");
    TandemVmEqualStr(system.VmTestMovePath(), "kinematic true hold false", "velocity: moved, not held");
    TandemVmSetStr("setting:vehicle_move", "teleport");
    TandemVmEqualStr(system.VmTestMovePath(), "kinematic false hold false", "teleport: teleported");
    TandemVmEqualStr(TandemVmGetStr("degraded"), "", "the default: no degradation");
    TandemVmSetStr("setting:vehicle_move", "kinematic");
    TandemVmSetInt("canHold", 0);
    TandemVmEqualStr(system.VmTestMovePath(), "kinematic false hold false", "kinematic asked, the layout check failed: teleported");
    TandemVmEqualStr(TandemVmGetStr("degraded"), "vehicle move: vehicle_move = kinematic, but the vehicle layout check failed: vehicles are teleported every frame", "a degradation");
  }
}

public class TandemVmTestSaves {
  // A guest in a session never saves; the host may; our V left down never.
  public static func TestSavingLocked() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.VmTestSession(true, 2u, false);
    TandemVmAssert(system.VmTestSavingLocked(), "a guest in a session");
    TandemVmEqualStr(TandemVmGetStr("savingLocked"), "false false false true 2 false false false", "what the rule is asked");
    TandemVmSetInt("host", 1);
    system.VmTestSession(true, 1u, false);
    TandemVmAssert(!system.VmTestSavingLocked(), "the host");
    system.VmTestSession(false, 0u, true);
    TandemVmAssert(system.VmTestSavingLocked(), "out of a session, our V left down");
    system.VmTestSession(false, 0u, false);
    TandemVmAssert(!system.VmTestSavingLocked(), "out of a session, nothing left");
  }

  // What we put on our own V for a moment has no end of its own and is kept
  // in a save: loaded, V could never move again (the optics' hold), or never
  // open a car (beside a partner down in one).
  public static func TestNoSaveWithOurHoldOnV() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmSetInt("host", 1);
    system.VmTestSession(true, 1u, false);
    system.VmTestHeld(true, false);
    TandemVmAssert(system.VmTestSavingLocked(), "the host, held at a partner's optics");
    system.VmTestHeld(false, true);
    TandemVmAssert(system.VmTestSavingLocked(), "the host, beside a partner down in a car");
    system.VmTestHeld(false, false);
    TandemVmAssert(!system.VmTestSavingLocked(), "neither: the host saves");
  }

  // Why not, in the pause menu's words: our world not back, our V down, the
  // game's combat or scene locks (ours, Script, not counted), another lock.
  public static func TestSaveBlocker() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    TandemVmEqualStr(system.SaveBlocker(), "", "nothing: it can");
    VmSaves.Lock(gameSaveLockReason.Script);
    TandemVmEqualStr(system.SaveBlocker(), "", "our own lock (Script): not counted");
    VmSaves.Lock(gameSaveLockReason.Scene);
    TandemVmEqualStr(system.SaveBlocker(), "Exit-Why-Scene", "a scene");
    VmSaves.Lock(gameSaveLockReason.Combat);
    TandemVmEqualStr(system.SaveBlocker(), "Exit-Why-Combat", "combat first");
    system.VmTestSession(false, 0u, true);
    TandemVmEqualStr(system.SaveBlocker(), "Exit-Why-Down", "our V left down");
    TandemVmSetInt("leaveStep", 6);
    TandemVmEqualStr(system.SaveBlocker(), "Exit-Why-Dirty", "our world did not come back");
  }
}
