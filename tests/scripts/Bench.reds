// The real session under our scripts (docs/architecture/script-bench.md):
// the plugin's own natives, Runtime, net thread and Endpoint
// (libtandem_bench.so, bench/src), other games as real endpoints, and a
// living world (redscript-vm live.rs). For the classes named
// TandemVmTestReal*; nothing here answers for the plugin.

// A save loads (live.rs): the old world goes, no script told.
native func TandemVmLoad() -> Void
native func TandemVmHostile(on: Bool) -> Void

public native class TandemBench extends IScriptable {
  // tandem.ini's role: 1 host, 2 join.
  public static native func Role(role: Int32) -> Void
  public static native func Setting(key: String, value: String) -> Bool
  public static native func Frame(ms: Float) -> Void
  public static native func Net() -> Void
  public static native func Latency(ms: Float) -> Void
  public static native func ReliableLag(ms: Float) -> Void
  public static native func NetBetweenNatives(every: Int32) -> Void
  public static native func NetAfterLists(on: Bool) -> Void
  public static native func Seconds() -> Double
  public static native func Partner(name: String, hosts: Bool) -> Uint32
  public static native func PartnerLeaves(number: Uint32, goodbye: Bool) -> Void
  public static native func PartnerId(number: Uint32) -> Uint32
  public static native func PartnerAt(number: Uint32, position: Vector4, yaw: Float, velocity: Vector4) -> Void
  public static native func PartnerRefuses(number: Uint32, refuses: Bool) -> Void
  public static native func PartnerCar(number: Uint32, record: TweakDBID, position: Vector4, yaw: Float, velocity: Vector4, flags: Int32) -> Uint32
  public static native func PartnerCarLamps(number: Uint32, id: Uint32, lamps: Int32) -> Void
  public static native func PartnerCarGone(number: Uint32, id: Uint32, reason: Int32) -> Void
  public static native func PartnerNpc(number: Uint32, record: TweakDBID, position: Vector4, yaw: Float) -> Uint32
  public static native func PartnerNpcGone(number: Uint32, id: Uint32, reason: Int32) -> Void
  public static native func PartnerCars(number: Uint32, own: Bool) -> array<Uint32>
  public static native func PartnerNpcs(number: Uint32) -> array<Uint32>
  // It asks player `to` to trade; how many trades of its are open.
  public static native func PartnerTrade(number: Uint32, to: Uint32) -> Void
  public static native func PartnerTrades(number: Uint32) -> Int32
  public static native func PartnerSeesCarsOf(number: Uint32, of: Uint32) -> Int32
  // Announced to it so far: its NPCs, or cars.
  public static native func PartnerHeard(number: Uint32, cars: Bool) -> Int32
  public static native func PartnerSeesOwner(number: Uint32, car: Uint32) -> Uint32
  public static native func Findings() -> array<String>
  // The engine's functions the plugin asked for and the bench has not.
  public static native func EngineAsked() -> array<String>
  public static native func Log() -> array<String>
}

public native class TandemBenchEngine extends IScriptable {
  public static native func Frozen() -> Bool
  public static native func Feature(name: String, on: Bool) -> Void
}

@addMethod(TandemSystem)
public func VmAttachPlayer() -> Void {
  this.OnPlayerAttach(new PlayerAttachRequest());
}

@addMethod(TandemSystem)
public func VmDetachPlayer() -> Void {
  this.OnPlayerDetach(new PlayerDetachRequest());
}

@addMethod(TandemSystem)
public func VmPlaying() -> Bool {
  return this.m_playing;
}

@addMethod(TandemStorySystem)
public func VmFrozen() -> Bool {
  return this.m_frozen;
}

@addMethod(TandemTraffic)
public func VmBodyOf(id: Uint32) -> ref<Entity> {
  for car in this.m_cars {
    if car.id == id {
      return GameInstance.FindEntityByID(this.m_game, car.body);
    }
  }
  return null;
}

@addMethod(TandemTraffic)
public func VmKnows(id: Uint32) -> Bool {
  for car in this.m_cars {
    if car.id == id {
      return true;
    }
  }
  return false;
}

// The body it holds for each vehicle of the session, by id.
@addMethod(TandemTraffic)
public func VmHeld(ids: script_ref<array<Uint32>>, bodies: script_ref<array<EntityID>>) -> Void {
  for car in this.m_cars {
    if EntityID.IsDefined(car.body) {
      ArrayPush(Deref(ids), car.id);
      ArrayPush(Deref(bodies), car.body);
    }
  }
}

// A vehicle whose body became another: the one before, since when.
public class VmBefore {
  public let id: Uint32;
  public let body: EntityID;
  public let frames: Int32;
}

public class VmBodies {
  public let ids: array<Uint32>;
  public let bodies: array<EntityID>;
  public let before: array<ref<VmBefore>>;
}

public class VmMissing {
  public let ids: array<Uint32>;
  public let since: array<Int32>;
}

// Our game in the test: attached to a world, its session with others.
public abstract class VmBench {
  public static func System() -> ref<TandemSystem> {
    return TandemSystem.Of(GetGameInstance());
  }

  // A world with our V at `at`, tandem.ini's role, the scripts attached.
  public static func Start(role: Int32, at: Vector4) -> ref<TandemSystem> {
    VmScene.Reset();
    VmScene.Player(1ul, at);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    TandemBench.Role(role);
    let system = VmBench.System();
    system.VmAttachPlayer();
    return system;
  }

  // A save of ours loads inside the session: the loading screen (no tick of
  // ours, the session goes on), then the save's world with our V at `at`.
  public static func Load(at: Vector4) -> ref<TandemSystem> {
    VmBench.Stall(5.0);
    TandemVmLoad();
    VmScene.Reset();
    VmScene.Player(1ul, at);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    let system = VmBench.System();
    system.VmAttachPlayer();
    return system;
  }

  // Frames of `ms`: the net thread, the other games and the wire, then the
  // engine's frame with our tick in it; each checked.
  public static func Frames(count: Int32, opt ms: Float) -> Void {
    let slow = TandemVmGetInt("frameMs");
    let step = ms > 0.0 ? ms : (slow > 0 ? Cast<Float>(slow) : 33.0);
    let i = 0;
    while i < count {
      // A hostile world: a hitch now and then, a frame that takes no time.
      let took = step;
      if TandemVmRoll(40) == 1 {
        took = 400.0;
      } else if TandemVmRoll(40) == 1 {
        took = 0.0;
      }
      TandemBench.Frame(took);
      TandemVmFrame(took / 1000.0);
      VmBench.Check();
      i += 1;
    }
  }

  public static func Seconds(seconds: Float) -> Void {
    let slow = TandemVmGetInt("frameMs");
    VmBench.Frames(slow > 0 ? CeilF(seconds * 1000.0 / Cast<Float>(slow)) : CeilF(seconds * 30.0));
  }

  // Our tick stands still (a loading screen) while the session goes on.
  public static func Stall(seconds: Float) -> Void {
    let i = 0;
    while i < CeilF(seconds * 10.0) {
      TandemBench.Frame(100.0);
      i += 1;
    }
  }

  public static func Found(what: String) -> Void {
    if TandemVmGetInt("found:" + what) == 0 {
      TandemVmSetInt("found:" + what, 1);
      TandemVmAssert(false, what);
    }
  }

  // What must hold after any frame of any test (the bodies' own checks:
  // live.rs).
  private static func Check() -> Void {
    // A partner's referee: our game broke the protocol.
    for finding in TandemBench.Findings() {
      VmBench.Found("referee: " + finding);
    }
    // Anything of ours on a lesser path says so (degradations.md): one the
    // bench's missing engine does not explain is a finding.
    for line in TandemBench.Log() {
      if StrFindFirst(line, "degraded: ") >= 0 && !VmBench.Expected(line) {
        VmBench.Found("said: " + line);
      }
    }
    // The scripts say the story is frozen, and the engine's hook too.
    let story = TandemStorySystem.Get(GetGameInstance());
    if IsDefined(story) && NotEquals(story.VmFrozen(), TandemBenchEngine.Frozen()) {
      let frames = TandemVmGetInt("freeze apart") + 1;
      TandemVmSetInt("freeze apart", frames);
      if frames == 30 {
        VmBench.Found(s"the scripts say frozen \(story.VmFrozen()), the engine \(TandemBenchEngine.Frozen()), for 30 frames");
      }
    } else {
      TandemVmSetInt("freeze apart", 0);
    }
    VmBench.CheckStreet();
  }

  // What the bench has no engine, no tweaks and no save for.
  private static func Expected(line: String) -> Bool {
    let known = ["drawn prompts", "host world", "vehicle move", "look not received", "stealth scaling"];
    for word in known {
      if StrFindFirst(line, "degraded: " + word) >= 0 || StrFindFirst(line, "degraded: fallback " + word) >= 0 {
        return true;
      }
    }
    return false;
  }

  // Each vehicle the session shows us near our V has its body here within
  // 10 s, and no car of ours stays that the session forgot.
  private static func CheckStreet() -> Void {
    let system = VmBench.System();
    let traffic = system.Traffic();
    if !IsDefined(traffic) || !system.VmPlaying() {
      return;
    }
    let missing = TandemVmGet("missing") as VmMissing;
    if !IsDefined(missing) {
      missing = new VmMissing();
      TandemVmSet("missing", missing);
    }
    let here = GetPlayer(GetGameInstance()).GetWorldPosition();
    let ids: array<Uint32>;
    let since: array<Int32>;
    let cars = TandemStreet.Shared();
    for car in cars {
      let at = new Vector4(car.x, car.y, car.z, 1.0);
      let id = car.id;
      if Vector4.Distance(at, here) < 80.0 && !IsDefined(traffic.VmBodyOf(id)) {
        let known = ArrayFindFirst(missing.ids, id);
        let frames = known >= 0 ? missing.since[known] + 1 : 1;
        if frames == 300 {
          VmBench.Found(s"vehicle \(id) of player \(TandemStreet.RunBy(id)) has no body here for 300 frames");
        }
        ArrayPush(ids, id);
        ArrayPush(since, frames);
      }
    }
    missing.ids = ids;
    missing.since = since;
    VmBench.CheckReplaced(system, traffic);
  }

  // One vehicle, one body: when its body becomes another, the one before
  // leaves the world within 10 s, unless someone of ours still holds it.
  private static func CheckReplaced(system: ref<TandemSystem>, traffic: ref<TandemTraffic>) -> Void {
    let bodies = TandemVmGet("bodies") as VmBodies;
    if !IsDefined(bodies) {
      bodies = new VmBodies();
      TandemVmSet("bodies", bodies);
    }
    let ids: array<Uint32>;
    let held: array<EntityID>;
    traffic.VmHeld(ids, held);
    let i = 0;
    while i < ArraySize(bodies.ids) {
      let now = ArrayFindFirst(ids, bodies.ids[i]);
      if now >= 0 && NotEquals(held[now], bodies.bodies[i]) {
        let before = new VmBefore();
        before.id = bodies.ids[i];
        before.body = bodies.bodies[i];
        ArrayPush(bodies.before, before);
      }
      i += 1;
    }
    // (One we hold no body for now keeps its last: another may come.)
    i = 0;
    while i < ArraySize(ids) {
      let known = ArrayFindFirst(bodies.ids, ids[i]);
      if known >= 0 {
        bodies.bodies[known] = held[i];
      } else {
        ArrayPush(bodies.ids, ids[i]);
        ArrayPush(bodies.bodies, held[i]);
      }
      i += 1;
    }
    i = ArraySize(bodies.before) - 1;
    while i >= 0 {
      let before = bodies.before[i];
      before.frames += 1;
      let gone = !IsDefined(GameInstance.FindEntityByID(GetGameInstance(), before.body));
      if gone || ArrayContains(held, before.body) || IsDefined(system.Leftovers().Find(before.body)) {
        ArrayErase(bodies.before, i);
      } else if before.frames == 300 {
        VmBench.Found(s"vehicle \(before.id) has another body and the one before still stands, held by nobody");
      }
      i -= 1;
    }
  }
}
