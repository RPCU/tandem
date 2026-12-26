// A save of ours loaded while a partner is away (its line lost, its place
// kept: session.md, "Away"), on the plugin's own code (Bench.reds): the new
// scripts hear that it is away, not that it joined, and it has a body here
// again once, when it is back.

// Bodies made for a player, and notices by key and name, since the test began.
@wrapMethod(TandemSystem)
private func SpawnPuppet(player: Uint32, name: String, body: Int32) -> Void {
  let said = "bodies of " + name;
  TandemVmSetInt(said, TandemVmGetInt(said) + 1);
  wrappedMethod(player, name, body);
}

@wrapMethod(TandemCoop)
public static func Notice(game: GameInstance, key: String, opt a: String, opt b: String) -> Void {
  let said = key + " " + a;
  TandemVmSetInt(said, TandemVmGetInt(said) + 1);
  wrappedMethod(game, key, a, b);
}

@addMethod(TandemSystem)
public func VmTestBodiesOf(name: String) -> Int32 {
  let count = 0;
  for puppet in this.m_puppets {
    if Equals(puppet.name, name) {
      count += 1;
    }
  }
  return count;
}

@addMethod(TandemSystem)
public func VmTestJoins() -> Int32 {
  return ArraySize(this.m_joins);
}

@addMethod(TandemSystem)
public func VmTestAway() -> Int32 {
  return ArraySize(this.m_away);
}

// V's bodies: nothing builds the donors here, and a body waited 15 s for them.
@addMethod(TandemBodies)
public func VmTestCaptured() -> Void {
  this.m_female.ready = true;
  this.m_male.ready = true;
}

@addMethod(TandemSystem)
public func VmTestCaptured() -> Void {
  this.m_bodies.VmTestCaptured();
}

public abstract class VmAway {
  // Another game, `x` metres beside our V. `hosts`: our host's.
  public static func Partner(name: String, hosts: Bool, x: Float) -> Uint32 {
    let partner = TandemBench.Partner(name, hosts);
    TandemBench.PartnerAt(partner, new Vector4(x, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    return partner;
  }

  // Our game with Rook beside it, whose line is lost; `role` 2: Pana hosts.
  public static func Begin(role: Int32) -> Uint32 {
    if role == 2 {
      VmAway.Partner("Pana", true, 6.0);
    }
    VmBench.Start(role, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.System().VmTestCaptured();
    let rook = VmAway.Partner("Rook", false, 4.0);
    // (A puppet stands here once its look was waited for, built again then.)
    VmBench.Seconds(15.0);
    TandemVmEqualInt(VmBench.System().VmTestBodiesOf("Rook"), 1, "Rook's body before");
    return rook;
  }

  public static func Lost(rook: Uint32) -> Void {
    TandemBench.PartnerLeaves(rook, false);
    VmBench.Seconds(2.0);
    TandemVmEqualInt(VmBench.System().VmTestAway(), 1, "Rook is away");
    TandemVmEqualInt(VmBench.System().VmTestBodiesOf("Rook"), 0, "its body gone");
  }

  public static func Load() -> ref<TandemSystem> {
    let system = VmBench.Load(new Vector4(2.0, 0.0, 0.0, 1.0));
    system.VmTestCaptured();
    return system;
  }

  // From here on: how many bodies are made for Rook.
  public static func Count() -> Void {
    TandemVmSetInt("bodies of Rook", 0);
  }

  // Nobody stands here for Rook, nor did for a moment.
  public static func Nobody(system: ref<TandemSystem>, when: String) -> Void {
    TandemVmEqualInt(system.VmTestBodiesOf("Rook"), 0, when + ": no body of Rook's");
    TandemVmEqualInt(TandemVmGetInt("bodies of Rook"), 0, when + ": none was made");
  }

  // One body, made once: the ones a missing look builds again come 3 s on
  // and later (looked at before).
  public static func Once(system: ref<TandemSystem>, when: String) -> Void {
    VmBench.Seconds(2.5);
    TandemVmEqualInt(system.VmTestBodiesOf("Rook"), 1, when + ": Rook's body");
    TandemVmEqualInt(TandemVmGetInt("bodies of Rook"), 1, when + ": made once");
    TandemVmEqualInt(system.VmTestAway(), 0, when + ": nobody away");
  }
}

public class TandemVmTestRealAwayLoad {
  // A session that ends before its bodies are ready (V's donors, its first
  // second): the host's body still to come was made all the same, nobody's.
  public static func TestAHostThatLeftHasNoBody() -> Void {
    let pana = VmAway.Partner("Pana", true, 6.0);
    VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(3.0);
    TandemVmEqualInt(VmBench.System().VmTestJoins(), 1, "the host's body waits");
    TandemBench.PartnerLeaves(pana, true);
    VmBench.Seconds(1.0);
    VmBench.System().VmTestCaptured();
    VmBench.Seconds(1.0);
    TandemVmEqualInt(TandemVmGetInt("bodies of Pana"), 0, "the session over: none is made");
  }

  // Away before the load and after it, then back.
  private static func Before(role: Int32) -> Void {
    VmAway.Lost(VmAway.Begin(role));
    VmAway.Count();
    let system = VmAway.Load();
    VmBench.Seconds(8.0);
    VmAway.Nobody(system, "after the load");
    TandemVmEqualInt(system.VmTestAway(), 1, "Rook still away");
    if role == 2 {
      TandemVmEqualInt(system.VmTestBodiesOf("Pana"), 1, "our host's body is here");
    }
    VmAway.Partner("Rook", false, 4.0);
    VmAway.Once(system, "back");
    TandemVmEqualInt(TandemVmGetInt("Session-PlayerBack Rook"), 1, "said back");
  }

  public static func TestTheHostLoads() -> Void {
    TandemVmTestRealAwayLoad.Before(1);
  }

  public static func TestAGuestLoads() -> Void {
    TandemVmTestRealAwayLoad.Before(2);
  }

  // Back behind our loading screen: its return waits for the new scripts,
  // which hear it is here from the welcome told again too.
  private static func BackDuring(role: Int32) -> Void {
    VmAway.Lost(VmAway.Begin(role));
    VmAway.Count();
    VmAway.Partner("Rook", false, 4.0);
    let system = VmAway.Load();
    VmAway.Once(system, "back during the load");
  }

  public static func TestBackWhileTheHostLoads() -> Void {
    TandemVmTestRealAwayLoad.BackDuring(1);
  }

  public static func TestBackWhileAGuestLoads() -> Void {
    TandemVmTestRealAwayLoad.BackDuring(2);
  }

  // Its line lost behind our loading screen: told by its own word and by the
  // welcome told again, said once.
  private static func LostDuring(role: Int32) -> Void {
    let rook = VmAway.Begin(role);
    VmAway.Count();
    TandemBench.PartnerLeaves(rook, false);
    let system = VmAway.Load();
    VmBench.Seconds(8.0);
    VmAway.Nobody(system, "lost during the load");
    TandemVmEqualInt(system.VmTestAway(), 1, "away once");
    TandemVmEqualInt(TandemVmGetInt("Session-PlayerAway Rook"), 1, "said once");
  }

  public static func TestLostWhileTheHostLoads() -> Void {
    TandemVmTestRealAwayLoad.LostDuring(1);
  }

  public static func TestLostWhileAGuestLoads() -> Void {
    TandemVmTestRealAwayLoad.LostDuring(2);
  }

  // Its place's time (180 s) runs out behind our loading screen, or once
  // our new scripts know it away.
  private static func Over(role: Int32, during: Bool) -> Void {
    VmAway.Lost(VmAway.Begin(role));
    VmAway.Count();
    if during {
      VmBench.Stall(180.0);
    }
    let system = VmAway.Load();
    VmBench.Seconds(4.0);
    if !during {
      TandemVmEqualInt(system.VmTestAway(), 1, "Rook still away");
      VmBench.Stall(180.0);
      VmBench.Seconds(4.0);
      TandemVmEqualInt(TandemVmGetInt("Session-PlayerLeft Rook"), 1, "said to have left, once");
    }
    VmAway.Nobody(system, "its time over");
    TandemVmEqualInt(system.VmTestAway(), 0, "nobody away");
    TandemVmAssert(system.VmPlaying(), "our session goes on");
  }

  public static func TestItsTimeEndsWhileTheHostLoads() -> Void {
    TandemVmTestRealAwayLoad.Over(1, true);
  }

  public static func TestItsTimeEndsWhileAGuestLoads() -> Void {
    TandemVmTestRealAwayLoad.Over(2, true);
  }

  public static func TestItsTimeEndsAfterTheHostsLoad() -> Void {
    TandemVmTestRealAwayLoad.Over(1, false);
  }

  public static func TestItsTimeEndsAfterAGuestsLoad() -> Void {
    TandemVmTestRealAwayLoad.Over(2, false);
  }

  // Three of us, we host: the one still here has its body, the other none.
  public static func TestTheHostLoadsOneOfTwoAway() -> Void {
    VmAway.Partner("Vik", false, 8.0);
    VmAway.Lost(VmAway.Begin(1));
    VmAway.Count();
    let system = VmAway.Load();
    VmBench.Seconds(8.0);
    VmAway.Nobody(system, "after the load");
    TandemVmEqualInt(system.VmTestBodiesOf("Vik"), 1, "Vik's body is here");
    VmAway.Partner("Rook", false, 4.0);
    VmAway.Once(system, "back");
    TandemVmEqualInt(system.VmTestBodiesOf("Vik"), 1, "Vik's body still");
  }
}
