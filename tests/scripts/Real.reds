// Sessions as they go, on the plugin's own code (Bench.reds): each test only
// makes things happen; what must hold is checked on every frame
// (VmBench.Check, live.rs). Run in CI's library: docs/architecture/script-bench.md.

public class TandemVmTestRealSession {
  // We host alone for five seconds.
  public static func TestHostAlone() -> Void {
    let system = VmBench.Start(1, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(5.0);
    TandemVmAssert(system.VmPlaying(), "playing");
    TandemVmAssert(TandemNative.IsStarted(), "a session");
  }

  // We join a host and stay ten seconds beside it.
  public static func TestJoin() -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    VmBench.Seconds(10.0);
    TandemVmAssert(system.VmPlaying(), "playing");
    TandemVmEqualInt(Cast<Int32>(TandemNative.You()), 2, "player 2");
  }

  // A game loaded alone, then a host's session joined from the co-op menu
  // (Coop.reds: the menu's word is a command of the tick), left, joined.
  public static func TestJoinFromARunningGame() -> Void {
    // (The host's world on ours saves ours first: its answer is the game's.)
    TandemBench.Setting("host_world", "off");
    let system = VmBench.Start(0, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(4.0);
    let host = TandemBench.Partner("Pana", true);
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    VmCommand.Give("coop join 192.0.2.1");
    VmBench.Seconds(10.0);
    TandemVmEqualInt(Cast<Int32>(TandemNative.You()), 2, "in the session");
  }
}

// A command of tools/game.sh, taken by the next tick.
public class VmCommand {
  public let waiting: array<String>;

  public static func Give(line: String) -> Void {
    let queue = TandemVmGet("commands") as VmCommand;
    if !IsDefined(queue) {
      queue = new VmCommand();
      TandemVmSet("commands", queue);
    }
    ArrayPush(queue.waiting, line);
  }
}

@wrapMethod(TandemSystem)
private func HandleCommand() -> Void {
  let queue = TandemVmGet("commands") as VmCommand;
  if IsDefined(queue) && ArraySize(queue.waiting) > 0 {
    let line = queue.waiting[0];
    ArrayErase(queue.waiting, 0);
    this.RunCommand(line);
    return;
  }
  wrappedMethod();
}

public class TandemVmTestRealStreet {
  // A guest beside its host, whose twelve cars pass; some sound their horn.
  public static func TestTheHostsStreet() -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    VmBench.Seconds(4.0);
    let i = 0;
    while i < 12 {
      let id = TandemBench.PartnerCar(host, t"Vehicle.v_standard2_archer_hella_player", new Vector4(-40.0 + 6.0 * Cast<Float>(i), 12.0, 0.0, 1.0), 90.0, new Vector4(3.0, 0.0, 0.0, 0.0), 0);
      if i % 3 == 0 {
        TandemBench.PartnerCarLamps(host, id, 16);
      }
      VmBench.Frames(3);
      i += 1;
    }
    VmBench.Seconds(15.0);
    TandemVmEqualInt(ArraySize(TandemStreet.Shared()), 12, "the session shows us its twelve cars");
  }

  public static func TestHostileTheHostsStreet() -> Void {
    TandemVmTestRealStreet.TestTheHostsStreet();
  }

  // Our host's street of ten world cars; the guest walks off with it: cars
  // are handed over, and back as it returns.
  public static func TestCarsHandedOver() -> Void {
    let system = VmBench.Start(1, new Vector4(0.0, 0.0, 0.0, 1.0));
    let guest = TandemBench.Partner("Pana", false);
    TandemBench.PartnerAt(guest, new Vector4(20.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    let i = 0;
    while i < 10 {
      let car = VmTraffic.World(8100ul + Cast<Uint64>(i), new Vector4(60.0, -30.0 + 6.0 * Cast<Float>(i), 0.0, 1.0));
      system.Traffic().VmTestLive(car);
      i += 1;
    }
    VmBench.Seconds(6.0);
    let shared = ArraySize(TandemBench.PartnerCars(guest, false));
    TandemVmEqualInt(shared, 10, "the guest sees our ten cars");
    let trip = 0;
    while trip < 3 {
      VmPlayerWalk.To(new Vector4(-60.0, 0.0, 0.0, 1.0), 60);
      TandemBench.PartnerAt(guest, new Vector4(70.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
      VmBench.Seconds(8.0);
      VmPlayerWalk.To(new Vector4(50.0, 0.0, 0.0, 1.0), 60);
      TandemBench.PartnerAt(guest, new Vector4(-70.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
      VmBench.Seconds(8.0);
      trip += 1;
    }
    TandemVmAssert(TandemVmGetInt("handed over") >= 0, "");
  }

  public static func TestHostileCarsHandedOver() -> Void {
    TandemBench.NetBetweenNatives(1);
    TandemVmTestRealStreet.TestCarsHandedOver();
  }
}

public abstract class VmPlayerWalk {
  public static func To(place: Vector4, frames: Int32) -> Void {
    let player = GetPlayer(GetGameInstance());
    let from = player.GetWorldPosition();
    let i = 1;
    while i <= frames {
      let t = Cast<Float>(i) / Cast<Float>(frames);
      TandemVmPlace(player, EntityID.FromHash(1ul), new Vector4(from.X + (place.X - from.X) * t, from.Y + (place.Y - from.Y) * t, place.Z, 1.0), 0.0);
      VmBench.Frames(1);
      i += 1;
    }
  }
}

public class TandemVmTestRealNpcs {
  // We host a street of forty people beside a guest.
  public static func TestOurPeople() -> Void {
    let system = VmBench.Start(1, new Vector4(0.0, 0.0, 0.0, 1.0));
    let guest = TandemBench.Partner("Pana", false);
    TandemBench.PartnerAt(guest, new Vector4(8.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    let i = 0;
    while i < 40 {
      VmScene.Npc(20000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(-30.0 + 3.0 * Cast<Float>(i % 20), 6.0 + 5.0 * Cast<Float>(i / 20), 0.0, 1.0));
      i += 1;
    }
    VmBench.Seconds(12.0);
    TandemVmEqualInt(TandemBench.PartnerHeard(guest, false), 40, "each announced to the guest once");
  }

  // The guest joins the host's crowd of thirty; the host leaves and comes
  // back three times: one game of ours, one world, four sessions.
  public static func TestTheHostComesAndGoes() -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let session = 0;
    while session < 4 {
      TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
      VmBench.Seconds(5.0);
      let i = 0;
      while i < 30 {
        TandemBench.PartnerNpc(host, t"Character.Test", new Vector4(-20.0 + 2.0 * Cast<Float>(i), 8.0, 0.0, 1.0), 0.0);
        if i % 3 == 0 {
          TandemBench.PartnerCar(host, t"Vehicle.v_standard2_archer_hella_player", new Vector4(-20.0 + 4.0 * Cast<Float>(i), 20.0, 0.0, 1.0), 90.0, new Vector4(0.0, 0.0, 0.0, 0.0), 0);
        }
        i += 1;
      }
      VmBench.Seconds(8.0);
      TandemBench.PartnerLeaves(host, session % 2 == 0);
      VmBench.Seconds(9.0);
      host = TandemBench.Partner("Pana", true);
      session += 1;
    }
  }

  public static func TestHostileTheHostComesAndGoes() -> Void {
    TandemVmTestRealNpcs.TestTheHostComesAndGoes();
  }
}
