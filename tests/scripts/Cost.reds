// What a busy street costs our scripts, counted (docs/architecture/
// script-bench.md, "The cost of a tick"): tools/scripts-cost.py runs these
// and compares each section's count with tests/scripts/cost.tsv. A TestCost*
// test is counted from its start; TandemVmCostStep ends a step (a round).

native func TandemVmCostStep() -> Void

// (Not a TandemVmTest*: tools/scripts-cost.py alone runs these.)
public class TandemVmCost {
  // The host's NPC share, `count` NPCs within 100 m, spread over the street,
  // no other V: 10 rounds that admit them and say their looks, each a step
  // (scripts-cost.py leaves ten out), then 2 s of frames at 60 fps, each a
  // step, as Tick runs them (VmTestFrame): a round begun every 0.1 s, its
  // NPCs over the next frames, the slower part's slices on each (npcs.md,
  // "The round in slices"; the clock 150 µs on at each reading, about what
  // one NPC's slice took in game, 2026-12-24).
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
    while round < 10 {
      npcs.VmTestShare(now);
      TandemVmCostStep();
      now += 0.1;
      round += 1;
    }
    TandemVmSetInt("tick step", 150);
    let frame = 0;
    while frame < 120 {
      npcs.VmTestFrame(now + Cast<Float>(frame) / 60.0);
      TandemVmCostStep();
      frame += 1;
    }
    TandemVmSetInt("tick step", 0);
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

  // 64 new NPCs covered by a higher-ranked player's region, waiting to be
  // held back: 20 rounds inside their first second, each a step (the first
  // ten left out). Admit and HoldBackDue ask AdmitOf once a round between
  // them (they asked twice: 64 askings, ab138 2026-12-24).
  public static func TestCostHoldBack() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    TandemVmSetInt("covered", 2);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let i = 0;
    while i < 64 {
      let npc = VmScene.Npc(41000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(Cast<Float>(i % 8) * 5.0 + 5.0, Cast<Float>(i / 8) * 5.0 - 20.0, 0.0, 1.0));
      npc.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
      i += 1;
    }
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let round = 0;
    while round < 20 {
      npcs.VmTestShare(1.0 + Cast<Float>(round) * 0.04);
      TandemVmCostStep();
      round += 1;
    }
    TandemVmSetInt("covered", 0);
  }

  // A player who arrives in a crowd: 290 NPCs came into the world, 125 of
  // them proxies of another player's, 125 our own; the once-a-second walk
  // over them (RefreshUnlisted), each a step (the first ten left out). Each
  // is looked up among the proxies and ours in two lists collected once (it
  // walked both lists per NPC: 733,000 instructions, ab138 2026-12-24).
  public static func TestCostUnlisted() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 2);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let i = 0;
    while i < 290 {
      let hash = 40000ul + Cast<Uint64>(i);
      VmScene.Npc(hash, t"Character.Test", new Vector4(Cast<Float>(i % 20) * 4.0 - 40.0, Cast<Float>(i / 20) * 5.0 - 35.0, 0.0, 1.0));
      npcs.VmTestAttached(EntityID.FromHash(hash));
      if i < 125 {
        npcs.VmTestProxy(1000u + Cast<Uint32>(i), EntityID.FromHash(hash));
      } else if i < 250 {
        npcs.VmTestHandedIn(2000u + Cast<Uint32>(i), EntityID.FromHash(hash), t"Character.Test");
      }
      i += 1;
    }
    let step = 0;
    while step < 20 {
      npcs.VmTestUnlisted(10.0 + Cast<Float>(step));
      TandemVmCostStep();
      step += 1;
    }
  }

  // A guest at a corner its partner runs: 110 proxies of theirs, their level,
  // health and scale said, the frames of Tick at 30 fps for 4 s, each a step.
  // The worst frame is the hitch: the once-a-second walks over them (110
  // at once, 15 ms in game, info-c 2026-12-26).
  public static func TestCostProxies() -> Void {
    VmScene.Reset();
    TandemVmSetInt("host", 0);
    TandemVmSetInt("you", 2);
    TandemVmSetInt("wants none", 1);
    TandemVmSetInt("cost anims", 110);
    TandemVmSetInt("scaling", 1);
    TandemVmSet("system:PlayerDevelopmentSystem", new PlayerDevelopmentSystem());
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let i = 0;
    while i < 110 {
      let npc = 7000u + Cast<Uint32>(i);
      let at = new Vector4(Cast<Float>(i) - 55.0, 0.0, 0.0, 1.0);
      VmScene.Npc(60000ul + Cast<Uint64>(i), t"Character.Test", at);
      VmShared.Add(npc, at.X);
      npcs.VmTestStanding(npc, EntityID.FromHash(60000ul + Cast<Uint64>(i)));
      i += 1;
    }
    let frame = 0;
    while frame < 120 {
      npcs.VmTestProxyFrame(10.0 + Cast<Float>(frame) / 30.0);
      TandemVmCostStep();
      frame += 1;
    }
    TandemVmSetInt("wants none", 0);
  }

  // A crowded corner with no slow motion anywhere: 125 people of ours, 110
  // proxies, the time bubbles' part of 4 s of frames at 30 fps.
  public static func TestCostTime() -> Void {
    TandemVmTestTimeBubble.Begin();
    TandemVmSetInt("scans", 0);
    TandemVmSetStr("slowWorld", "1.0");
    let system = TandemVmGet("system:TandemSystem") as TandemSystem;
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let i = 0;
    while i < 235 {
      let id = EntityID.FromHash(70000ul + Cast<Uint64>(i));
      VmScene.Npc(70000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(Cast<Float>(i), 0.0, 0.0, 1.0));
      if i < 125 {
        npcs.VmTestHandedIn(8000u + Cast<Uint32>(i), id, t"Character.Test");
      } else {
        npcs.VmTestProxy(8000u + Cast<Uint32>(i), id);
      }
      i += 1;
    }
    system.m_npcs = npcs;
    system.m_you = 2u;
    let time = new TandemTime();
    let frame = 0;
    while frame < 120 {
      TandemNative.PerfMark(16);
      // (20 a second, as Update runs them.)
      if frame % 3 != 2 {
        time.VmBubble(GetGameInstance(), system, 0);
      }
      time.VmTestApply(system);
      TandemNative.PerfMark(0);
      TandemVmCostStep();
      frame += 1;
    }
  }

  // The attitudes copied onto a partner's puppet (Attitudes.reds CopyAgents,
  // every 2 s): 120 people of ours round the two, met before.
  public static func TestCostAttitudes() -> Void {
    let scene = VmAnger.Scene();
    let gang: array<ref<NPCPuppet>>;
    let i = 0;
    while i < 120 {
      let npc = VmScene.Npc(80000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(Cast<Float>(i % 12), Cast<Float>(i / 12), 0.0, 1.0));
      npc.vmAttitude = (scene.gang[0] as VmNpc).vmAttitude;
      ArrayPush(gang, npc);
      i += 1;
    }
    let attitudes = new TandemAttitudes();
    let puppets = [scene.bodies[1]];
    let step = 0;
    while step < 20 {
      attitudes.VmTestCopy(10.0 + 2.0 * Cast<Float>(step), scene.anger, scene.bodies[0], gang, puppets);
      TandemVmCostStep();
      step += 1;
    }
  }

  // `count` out of our V's way, a third of them riders waiting for a seat, 30
  // meshes each, hidden for 40 s: 4 s of frames at 60 fps, each a step.
  private static func Hidden(count: Int32) -> Void {
    VmScene.Reset();
    TandemVmSetInt("a hiding", 0);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let names: array<String>;
    let i = 0;
    while i < 30 {
      ArrayPush(names, s"mesh\(i)");
      i += 1;
    }
    let visibility = new TandemVisibility();
    visibility.Start(GetGameInstance());
    i = 0;
    while i < count {
      let body = new VmMeshedPuppet();
      TandemVmPlace(body, EntityID.FromHash(51000ul + Cast<Uint64>(i)), new Vector4(Cast<Float>(i), 5.0, 0.0, 1.0), 0.0);
      body.VmWear(names, false);
      TandemVmSetInt(s"frozen:\(51000 + i)", 1);
      visibility.VmTestAway(body, i % 3 == 0);
      i += 1;
    }
    let frame = 0;
    while frame < 2650 {
      visibility.VmTestAgain(1.0 + Cast<Float>(frame) / 60.0);
      if frame >= 2400 {
        TandemVmCostStep();
      }
      frame += 1;
    }
  }

  public static func TestCostHidden75() -> Void {
    TandemVmCost.Hidden(75);
  }

  public static func TestCostHidden150() -> Void {
    TandemVmCost.Hidden(150);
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

@addMethod(TandemNpcs)
public func VmTestAttached(id: EntityID) -> Void {
  ArrayPush(this.m_attachedIds, id);
}

// The once-a-second walk (RefreshUnlisted) at `now`, due.
@addMethod(TandemNpcs)
public func VmTestUnlisted(now: Float) -> Void {
  this.m_you = 2u;
  this.m_now = now;
  this.m_unlistedAt = now - 2.0;
  let player = GetPlayer(this.m_game);
  let found: array<ref<NPCPuppet>>;
  let others: array<Vector4>;
  this.RefreshUnlisted(player.GetWorldPosition(), found, others);
}

// A proxy there for a while, its owner's level and health for it said.
@addMethod(TandemNpcs)
public func VmTestStanding(npc: Uint32, id: EntityID) -> ref<TandemNpcProxy> {
  let proxy = this.VmTestProxy(npc, id);
  proxy.ready = true;
  proxy.seenAt = 1.0;
  proxy.record = t"Character.Test";
  this.m_levels.OnNpc(npc, 20.0, 400.0);
  this.m_levels.OnRarity(npc, 1, 0.0, 0.0);
  return proxy;
}

// The proxies' part of a frame of Tick, its sections marked as there.
@addMethod(TandemNpcs)
public func VmTestProxyFrame(now: Float) -> Void {
  this.m_you = 2u;
  this.m_now = now;
  TandemNative.PerfMark(28);
  this.Follow(now);
  TandemNative.PerfMark(29);
  let refit = this.RefitProxies(now);
  TandemNative.PerfMark(31);
  if !refit && now - this.m_lastCheck >= 1.0 {
    this.m_lastCheck = now;
    this.Check(now);
  }
  TandemNative.PerfMark(0);
}

// npcs::KeepsController, ControllerBack.
public abstract class VmStubsCost {
  public static func TandemNative_TimeFactorOf(npc: Uint32) -> Float {
    return 1.0;
  }

  public static func TandemNpcRules_KeepsController(movable: Bool, mounted: Bool, inWorkspot: Bool) -> Bool {
    return movable && !mounted && !inWorkspot;
  }

  public static func TandemNpcRules_ControllerBack(wants: Bool, movable: Bool, mounted: Bool, inWorkspot: Bool, backAt: Float, now: Float) -> Bool {
    return false;
  }

  public static func TandemNative_TakeNpcAnims() -> array<TandemNpcAnim> {
    let anims: array<TandemNpcAnim>;
    let i = 0;
    while i < TandemVmGetInt("cost anims") {
      let anim: TandemNpcAnim;
      anim.npc = 7000u + Cast<Uint32>(i);
      ArrayPush(anims, anim);
      i += 1;
    }
    TandemVmSetInt("cost anims", 0);
    return anims;
  }

  public static func TandemNative_TakeNpcShots() -> array<TandemNpcShot> {
    let none: array<TandemNpcShot>;
    return none;
  }

  // (What was put on fits: a pass finds nothing to do, as in game.)
  public static func TandemProgress_ProxyLevelShift(level: Float, applied: Float, hostNpcLevel: Float) -> Float {
    return applied;
  }

  public static func TandemNpcRules_PairedWithOurV(ourVInWorkspot: Bool, copyInWorkspot: Bool, copySynced: Bool) -> Bool {
    return ourVInWorkspot && copyInWorkspot && copySynced;
  }

  // (Every copy of these tests is where its owner says.)
  public static func TandemNpcRules_Stray(off: Float, ownerInWorkspot: Bool, pairedWithOurV: Bool, strayAt: Float, now: Float) -> TandemNpcSince {
    let none: TandemNpcSince;
    return none;
  }
}

@addMethod(TandemTime)
public func VmTestApply(system: ref<TandemSystem>) -> Void {
  this.m_game = GetGameInstance();
  this.Apply(system, false);
}
