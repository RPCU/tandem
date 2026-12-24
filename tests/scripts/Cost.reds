// What a busy street costs our scripts, counted (docs/architecture/
// script-bench.md, "The cost of a tick"): tools/scripts-cost.py runs these
// and compares each section's count with tests/scripts/cost.tsv. A TestCost*
// test is counted from its start; TandemVmCostStep ends a step (a round).

native func TandemVmCostStep() -> Void

public abstract class VmStubsCost {
  public static func TandemNative_PerfMark(section: Int32) -> Void {}
  public static func TandemNative_PerfNote(note: Int32, value: Int32) -> Void {}
}

// (Not a TandemVmTest*: tools/scripts-cost.py alone runs these.)
public class TandemVmCost {
  // The host's NPC share, `count` NPCs within 100 m, spread over the street,
  // no other V: 30 rounds (3 s). The first ones admit them and say their
  // looks (scripts-cost.py leaves ten out).
  private static func NpcShare(count: Int32) -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("scaling", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let i = 0;
    while i < count {
      let ring = Cast<Float>(i % 15) * 6.0 + 4.0;
      let along = Cast<Float>(i / 15) * 80.0 / Cast<Float>(count / 15) - 36.0;
      VmScene.Npc(20000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(ring, along, 0.0, 1.0));
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let now = 1.0;
    let round = 0;
    while round < 30 {
      npcs.VmTestShare(now);
      TandemVmCostStep();
      now += 0.1;
      round += 1;
    }
  }

  public static func TestCostNpcs75() -> Void {
    TandemVmCost.NpcShare(75);
  }

  public static func TestCostNpcs150() -> Void {
    TandemVmCost.NpcShare(150);
  }

  public static func TestCostNpcs300() -> Void {
    TandemVmCost.NpcShare(300);
  }

  // The same with 75 of its own, at a corner a partner runs: 100 people more
  // the world places there, each with a stand-in of the partner's here, ours
  // held back (from the twelfth round as the engine's fade holds them).
  public static func TestCostStandIns() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("scaling", 1);
    TandemVmSetInt("covered", 0);
    TandemVmSetInt("one entry", 0);
    TandemVmSetInt("note held", 1);
    TandemVmSetInt("cost stand-ins", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let i = 0;
    while i < 75 {
      VmScene.Npc(20000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(Cast<Float>(i % 15) * 5.0 - 80.0, Cast<Float>(i / 15) * 8.0, 0.0, 1.0));
      i += 1;
    }
    i = 0;
    while i < 100 {
      let at = new Vector4(Cast<Float>(i % 20) * 4.0 + 5.0, Cast<Float>(i / 20) * 8.0 - 20.0, 0.0, 1.0);
      VmScene.Npc(4294985000ul + Cast<Uint64>(i), t"Character.Test", at).vmHighLevel = gamedataNPCHighLevelState.Relaxed;
      VmScene.Npc(40000ul + Cast<Uint64>(i), t"Character.Test", at);
      VmShared.Add(5000u + Cast<Uint32>(i), at.X);
      npcs.VmTestProxy(5000u + Cast<Uint32>(i), EntityID.FromHash(40000ul + Cast<Uint64>(i))).seenAt = 0.1;
      i += 1;
    }
    let now = 1.0;
    let round = 0;
    while round < 40 {
      if round == 15 {
        npcs.VmCostFade();
      }
      npcs.VmTestShare(now);
      TandemVmCostStep();
      now += 0.1;
      round += 1;
    }
    TandemVmAssert(npcs.VmTestHeldBack() >= 90, "ours held back");
    TandemVmSetInt("cost stand-ins", 0);
    TandemVmSetInt("note held", 0);
  }

  // The host's street: 100 world cars within 110 m, parked or driving, a
  // partner's V on foot 20 m off; 30 rounds of the share (ten a second), the
  // checks once a second.
  public static func TestCostStreet() -> Void {
    VmScene.Reset();
    VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = VmTandemSystem.Register();
    system.Puppet(5u, VmScene.Npc(9002ul, t"Character.Test", new Vector4(0.0, 20.0, 0.0, 1.0)));
    let traffic = new TandemTraffic();
    traffic.VmTestStart(10.0, 7u);
    let i = 0;
    while i < 100 {
      let along = Cast<Float>(i % 25) * 8.0 - 96.0;
      let lane = Cast<Float>(i / 25) * 5.0 - 10.0;
      traffic.VmTestLive(VmTraffic.World(30000ul + Cast<Uint64>(i), new Vector4(lane, along, 0.0, 1.0)));
      i += 1;
    }
    let now = 10.0;
    let round = 0;
    while round < 30 {
      now += 0.1;
      if round % 10 == 9 {
        traffic.VmTestCheck(now);
      }
      traffic.VmTestShareAt(system, now);
      TandemVmCostStep();
      round += 1;
    }
  }

  // Our V comes into another game's street: its forty cars announced in one
  // tick, a hundred of our own world's vehicles there. Each step one arrival.
  public static func TestCostArrival() -> Void {
    let step = 0;
    while step < 14 {
      VmScene.Reset();
      VmScene.Player(9001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
      VmTandemSystem.Register();
      let traffic = new TandemTraffic();
      traffic.VmTestStart(10.0 + Cast<Float>(step), 7u);
      let i = 0;
      while i < 100 {
        let along = Cast<Float>(i % 25) * 8.0 - 96.0;
        traffic.VmTestLive(VmTraffic.World(30000ul + Cast<Uint64>(i), new Vector4(Cast<Float>(i / 25) * 5.0, along, 0.0, 1.0)));
        i += 1;
      }
      i = 0;
      while i < 40 {
        let event: TandemStreetEvent;
        event.kind = 1;
        event.id = 2000u + Cast<Uint32>(i);
        event.record = t"Vehicle.Other";
        event.x = 30.0;
        event.y = Cast<Float>(i) * 5.0 - 100.0;
        event.r = 1.0;
        traffic.VmTestSpawn(event);
        i += 1;
      }
      TandemVmCostStep();
      step += 1;
    }
  }
}

@addMethod(TandemTraffic)
public func VmTestSpawn(event: TandemStreetEvent) -> Void {
  this.OnSpawn(event);
}

@addMethod(TandemTraffic)
public func VmTestShareAt(system: ref<TandemSystem>, now: Float) -> Void {
  this.m_now = now;
  this.Share(system);
}

@addMethod(TandemNpcs)
public func VmCostFade() -> Void {
  for id in this.m_hiddenIds {
    ArrayPush(this.m_fadedIds, id);
  }
}
