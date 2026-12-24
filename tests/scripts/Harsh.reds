// The runner is as harsh as the game (docs/architecture/script-bench.md):
// each TestRefuses* passes when the run fails, and prints why. What they do
// is what the source checks refuse in scripts/tandem.

native func TandemVmFrame(seconds: Float) -> Void
native func TandemVmPause(on: Bool) -> Void

// (Judged as a class of ours: its name.)
public class TandemHarsh {
  public let m_held: wref<IScriptable>;

  public static func Ids() -> array<Int32> {
    return [1, 2, 3];
  }

  public static func HashOfACall(npc: ref<Entity>) -> Uint64 {
    return EntityID.ToHash(npc.GetEntityID());
  }

  public static func HashOfALocal(npc: ref<Entity>) -> Uint64 {
    let id = npc.GetEntityID();
    return EntityID.ToHash(id);
  }

  public static func SizeOfACall() -> Int32 {
    return ArraySize(TandemHarsh.Ids());
  }

  public static func FieldOfACall(npc: ref<Entity>) -> Float {
    return npc.GetWorldPosition().X;
  }

  public static func FieldOfALocal(npc: ref<Entity>) -> Float {
    let at = npc.GetWorldPosition();
    return at.X;
  }

  public static func LastHeld(npc: ref<Entity>) -> Bool {
    let held: wref<Entity>;
    let i = 0;
    while i < 2 {
      let other: wref<Entity> = npc;
      held = i == 0 ? other : null;
      i += 1;
    }
    return IsDefined(held);
  }

  // Through another object's field, and an array's place.
  public static func FieldHeld(npc: ref<Entity>) -> Bool {
    let keeper = new TandemHarsh();
    let other: wref<IScriptable> = npc;
    let i = 0;
    while i < 2 {
      keeper.m_held = i == 0 ? other : null;
      i += 1;
    }
    return IsDefined(keeper.m_held);
  }

  public static func PlaceHeld(npc: ref<Entity>) -> Bool {
    let held: array<wref<Entity>>;
    let other: wref<Entity> = npc;
    ArrayPush(held, other);
    held[0] = ArraySize(held) > 1 ? other : null;
    return IsDefined(held[0]);
  }
}

public class TandemVmTestHarsh {
  private static func Someone() -> ref<Entity> {
    VmScene.Reset();
    return VmScene.Npc(9801ul, t"Character.Test", new Vector4(3.0, 0.0, 0.0, 1.0));
  }

  // A struct a call returned, given to a native's script_ref (research
  // re.md §13.453); in a local it is read right.
  public static func TestRefusesAScriptRefOfACall() -> Void {
    TandemHarsh.HashOfACall(TandemVmTestHarsh.Someone());
  }

  public static func TestAScriptRefOfALocal() -> Void {
    TandemVmAssert(TandemHarsh.HashOfALocal(TandemVmTestHarsh.Someone()) == 9801ul, "its id's hash");
    TandemVmAssert(TandemHarsh.FieldOfALocal(TandemVmTestHarsh.Someone()) == 3.0, "its place");
  }

  // Numbers as the game's exe makes them (its own natives called outside the
  // game, 2.51): RoundF truncates, nothing saturates.
  public static func TestNumbersAsTheExe() -> Void {
    TandemVmEqualInt(RoundF(2.6), 2, "RoundF truncates");
    TandemVmEqualInt(RoundF(-2.6), -2, "RoundF, below 0");
    TandemVmEqualInt(RoundMath(2.5), 3, "RoundMath");
    TandemVmEqualInt(RoundMath(-2.6), -2, "RoundMath, below 0");
    TandemVmAssert(Cast<Int32>(3000000000.0) == -2147483647 - 1, "past Int32: its lowest");
    TandemVmAssert(Cast<Uint32>(-1.0) == 4294967295u, "-1 as Uint32");
    TandemVmAssert(Cast<Uint32>(3000000000.0) == 3000000000u, "3e9 as Uint32");
    TandemVmEqualInt(Cast<Int32>(Cast<Uint8>(300.0)), 44, "300 as Uint8: its low bits");
    let none = 0;
    TandemVmEqualInt(7 / none, 0, "by 0: 0, no fault");
    TandemVmEqualStr(FloatToString(0.1), "0.100000", "six decimals");
  }

  // An array intrinsic, a field on a call's result (research re.md §13.8).
  public static func TestRefusesTheSizeOfACall() -> Void {
    TandemHarsh.SizeOfACall();
  }

  public static func TestRefusesAFieldOfACall() -> Void {
    TandemHarsh.FieldOfACall(TandemVmTestHarsh.Someone());
  }

  // `c ? w : null` over an object a wref holds (research re.md §13.406).
  public static func TestRefusesAConditionalsNull() -> Void {
    TandemHarsh.LastHeld(TandemVmTestHarsh.Someone());
  }

  public static func TestRefusesItInAnothersField() -> Void {
    TandemHarsh.FieldHeld(TandemVmTestHarsh.Someone());
  }

  public static func TestRefusesItInAnArray() -> Void {
    TandemHarsh.PlaceHeld(TandemVmTestHarsh.Someone());
  }
}

// A callback that schedules its next one, as a tick does.
public class TandemHarshTick extends DelayCallback {
  public let count: ref<TandemHarshCount>;
  public let delay: Float;

  public func Call() -> Void {
    this.count.ran += 1;
    let next = new TandemHarshTick();
    next.count = this.count;
    next.delay = this.delay;
    GameInstance.GetDelaySystem(GetGameInstance()).DelayCallback(next, this.delay, false);
  }

  public static func Begin(delay: Float) -> ref<TandemHarshCount> {
    let tick = new TandemHarshTick();
    tick.count = new TandemHarshCount();
    tick.delay = delay;
    GameInstance.GetDelaySystem(GetGameInstance()).DelayCallback(tick, delay, false);
    return tick.count;
  }
}

public class TandemHarshCount {
  public let ran: Int32;
  public let body: EntityID;

  // Nobody keeps its id.
  public static func SpawnAndForget() -> EntityID {
    let spec = new DynamicEntitySpec();
    spec.recordID = t"Vehicle.Test";
    spec.position = new Vector4(4.0, 0.0, 0.0, 1.0);
    return GameInstance.GetDynamicEntitySystem().CreateEntity(spec);
  }

  public static func Horn(id: EntityID) -> Bool {
    let car = GameInstance.GetDynamicEntitySystem().GetEntity(id) as VehicleObject;
    if !IsDefined(car) {
      return false;
    }
    car.ToggleHorn(true);
    return true;
  }
}

// A living world (redscript-vm live.rs): every class named TandemVmTestLive*.
public class TandemVmTestLive {
  private static func Frames(count: Int32) -> Void {
    let i = 0;
    while i < count {
      TandemVmFrame(0.033);
      i += 1;
    }
  }

  // Once a frame, never in the frame that asked; a delay by the clock.
  public static func TestACallbackRunsWhenDue() -> Void {
    VmScene.Reset();
    let every = TandemHarshTick.Begin(0.0);
    let slow = TandemHarshTick.Begin(0.1);
    TandemVmEqualInt(every.ran, 0, "not at once");
    TandemVmTestLive.Frames(30);
    TandemVmEqualInt(every.ran, 30, "each frame");
    TandemVmEqualInt(slow.ran, 7, "ten a second, by whole frames");
  }

  // Two chains on one count, each frame twice: the double tick's shape.
  public static func TestRefusesTwoChains() -> Void {
    VmScene.Reset();
    let count = TandemHarshTick.Begin(0.0);
    let again = new TandemHarshTick();
    again.count = count;
    GameInstance.GetDelaySystem(GetGameInstance()).DelayCallback(again, 0.0, false);
    TandemVmTestLive.Frames(30);
  }

  // "bodies watch": a body's arrival is said once, when it is there.
  public static func TestABodysArrivalIsSaidOnce() -> Void {
    VmScene.Reset();
    let system = VmTandemSystem.Register();
    system.WatchBodies(true);
    let spec = new DynamicEntitySpec();
    spec.recordID = t"Vehicle.Test";
    spec.position = new Vector4(4.0, 0.0, 0.0, 1.0);
    let kept = new TandemHarshCount();
    TandemVmSet("system:Kept", kept);
    kept.body = TandemEntities.Create(spec);
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmEqualInt(system.BodiesWaiting(), 1, "asked, not here");
    TandemVmTestLive.Frames(10);
    TandemVmEqualInt(system.BodiesWaiting(), 0, "here: said, and forgotten");
    let asked = new TandemAsked();
    asked.id = kept.body;
    asked.at = 1.0;
    TandemVmAssert(StrContains(TandemEntities.ArrivalLine(asked, entities, 1.5), " came 0.5"), TandemEntities.ArrivalLine(asked, entities, 1.5));
    entities.DeleteEntity(kept.body);
    TandemVmAssert(!StrContains(TandemEntities.ArrivalLine(asked, entities, 1.5), " came "), "deleted: it never came");
  }

  // The id at once, the body frames later, attached later still.
  public static func TestABodyComesLater() -> Void {
    VmScene.Reset();
    let kept = new TandemHarshCount();
    TandemVmSet("system:Kept", kept);
    kept.body = TandemHarshCount.SpawnAndForget();
    let entities = GameInstance.GetDynamicEntitySystem();
    TandemVmAssert(EntityID.IsDefined(kept.body), "an id at once");
    TandemVmAssert(entities.IsSpawning(kept.body) && !IsDefined(entities.GetEntity(kept.body)), "no body yet");
    TandemVmTestLive.Frames(6);
    TandemVmAssert(entities.IsSpawning(kept.body), "0.2 s on: none yet (0.23 s, the game's median)");
    TandemVmTestLive.Frames(1);
    let body: wref<Entity> = entities.GetEntity(kept.body);
    TandemVmAssert(IsDefined(body) && !body.IsAttached(), "a body, not attached");
    TandemVmTestLive.Frames(2);
    TandemVmAssert(body.IsAttached(), "attached");
    entities.DeleteEntity(kept.body);
    TandemVmAssert(!IsDefined(body), "deleted: a weak reference to it is nothing");
  }

  // `x = nobody.F()`: the call is skipped and x keeps what it held; a
  // reference comes back null (the 2.51 exe's own VM, 2026-12-24).
  public static func TestACallOnNothingKeepsTheLocal() -> Void {
    VmScene.Reset();
    let nobody: ref<TandemHarshCount>;
    let ran = 3;
    ran = nobody.ran;
    TandemVmEqualInt(ran, 3, "a field");
    let car: ref<VehicleObject>;
    let at = new Vector4(9.0, 9.0, 9.0, 1.0);
    at = car.GetWorldPosition();
    TandemVmAssert(at.X == 9.0, "a call");
    let held: wref<Entity> = VmScene.Npc(9801ul, t"Character.Test", at);
    held = GameInstance.GetDynamicEntitySystem().GetEntity(EntityID.FromHash(1ul));
    TandemVmAssert(!IsDefined(held), "a reference: none");
    let sum = nobody.ran + 4;
    TandemVmEqualInt(sum, 4, "inside an expression: its type's default");
  }

  public static func TestRefusesABodyNobodyTracks() -> Void {
    VmScene.Reset();
    TandemHarshCount.SpawnAndForget();
    TandemVmTestLive.Frames(90);
  }

  // A horn on a car not attached yet (research vehicles.md §13.417).
  public static func TestRefusesAnOrderBeforeTheAttach() -> Void {
    VmScene.Reset();
    let kept = new TandemHarshCount();
    TandemVmSet("system:Kept", kept);
    kept.body = TandemHarshCount.SpawnAndForget();
    let i = 0;
    while i < 20 && !TandemHarshCount.Horn(kept.body) {
      TandemVmTestLive.Frames(1);
      i += 1;
    }
  }
}
