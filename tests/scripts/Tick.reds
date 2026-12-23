// scripts/tandem/System.reds outside the game: TandemSystem's tick runs in
// one chain (TandemTick.gen). A session begun or ended inside a tick starts
// its own chain; the running tick then schedules nothing more (Next). A
// guest that joined from a running game ticked twice in every frame before
// (578 script ticks for 289 engine frames, 2026-12-23).

// What was scheduled, each a new tick of some chain: its gen.
public class VmTickSystem extends TandemSystem {
  public let vmScheduled: array<Int32>;

  protected func Schedule(delay: Float) -> Void {
    ArrayPush(this.vmScheduled, this.m_tickGen);
  }
}

// The tick of chain `gen` running (OnTick's part before TickOnce).
@addMethod(TandemSystem)
public func VmTestTicking(gen: Int32) -> Void {
  this.m_tickGen = Max(this.m_tickGen, gen);
  this.m_attached = false;
  this.OnTick(gen);
  this.m_tickRunning = gen;
}

// A session begun (or ended) inside the running tick: a new chain.
@addMethod(TandemSystem)
public func VmTestNewChain() -> Void {
  this.m_tickGen += 1;
  this.Schedule(0.0);
}

@addMethod(TandemSystem)
public func VmTestNext() -> Bool {
  return this.Next(0.0);
}

@addMethod(TandemSystem)
public func VmTestRunning() -> Int32 {
  return this.m_tickRunning;
}

public class TandemVmTestTick {
  // The running chain goes on, one tick each time.
  public static func TestTheChainGoesOn() -> Void {
    let system = new VmTickSystem();
    system.VmTestTicking(1);
    TandemVmAssert(system.VmTestNext(), "its next tick");
    TandemVmEqualInt(ArraySize(system.vmScheduled), 1, "one tick scheduled");
    TandemVmEqualInt(system.vmScheduled[0], 1, "on its own chain");
  }

  // A join from inside a tick (BeginSession): its chain alone goes on.
  public static func TestASessionBegunInATickLeavesOneChain() -> Void {
    let system = new VmTickSystem();
    system.VmTestTicking(1);
    system.VmTestNewChain();
    TandemVmAssert(!system.VmTestNext(), "the old tick schedules nothing more");
    TandemVmEqualInt(ArraySize(system.vmScheduled), 1, "the new chain's tick only");
    TandemVmEqualInt(system.vmScheduled[0], 2, "on the new chain");
    // The new chain's tick goes on as usual.
    system.VmTestTicking(2);
    TandemVmAssert(system.VmTestNext(), "the new chain goes on");
    TandemVmEqualInt(ArraySize(system.vmScheduled), 2, "one more");
  }

  // A session ended and begun again in one tick (a role changed): two new
  // chains, the first dead before it runs, the old tick schedules nothing.
  public static func TestAnEndAndABeginInOneTick() -> Void {
    let system = new VmTickSystem();
    system.VmTestTicking(4);
    system.VmTestNewChain();
    system.VmTestNewChain();
    TandemVmAssert(!system.VmTestNext(), "the old tick schedules nothing more");
    TandemVmEqualInt(ArraySize(system.vmScheduled), 2, "each new chain's first tick");
  }

  // A tick of an older chain does nothing (OnTick's own test).
  public static func TestAnOlderChainsTickDoesNothing() -> Void {
    let system = new VmTickSystem();
    system.VmTestTicking(3);
    system.OnTick(2);
    TandemVmEqualInt(system.VmTestRunning(), 3, "the running chain unchanged");
    TandemVmEqualInt(ArraySize(system.vmScheduled), 0, "nothing scheduled");
  }
}
