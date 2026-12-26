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

  // One world of ours, three sessions: we join, meet the host's cars and
  // people, leave from the menu, join again.
  public static func TestWeLeaveAndComeBack() -> Void {
    TandemBench.Setting("host_world", "off");
    VmBench.Start(0, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(4.0);
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    let host = TandemBench.Partner("Pana", true);
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, still);
    let i = 0;
    while i < 8 {
      TandemBench.PartnerCar(host, t"Vehicle.v_standard2_archer_hella_player", new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0), 0.0, still, 1);
      TandemBench.PartnerNpc(host, t"Character.Test", new Vector4(6.0 * Cast<Float>(i) - 20.0, 5.0, 0.0, 1.0), 0.0);
      i += 1;
    }
    let session = 0;
    while session < 3 {
      VmCommand.Give("coop join 192.0.2.1");
      VmBench.Seconds(12.0);
      TandemVmAssert(TandemNative.You() > 1u, s"session \(session): in it");
      TandemVmEqualInt(ArraySize(TandemStreet.Shared()), 8, s"session \(session): the host's cars");
      VmCommand.Give("coop leave");
      VmBench.Seconds(3.0 + Cast<Float>(TandemVmRoll(60)) / 10.0);
      TandemVmEqualInt(Cast<Int32>(TandemNative.You()), 0, s"session \(session): out of it");
      session += 1;
    }
  }

  public static func TestHostileWeLeaveAndComeBack() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(3);
    TandemVmTestRealSession.TestWeLeaveAndComeBack();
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
    TandemVmTestRealStreet.HandedOver(3);
  }

  // (Each trip as long as the seed says: a hand-over at any point of the
  // rounds our scripts make.)
  private static func HandedOver(trips: Int32) -> Void {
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
    while trip < trips {
      VmPlayerWalk.To(new Vector4(-60.0, 0.0, 0.0, 1.0), 60);
      TandemBench.PartnerAt(guest, new Vector4(70.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
      VmBench.Seconds(8.0 + Cast<Float>(TandemVmRoll(60)) / 30.0);
      TandemVmAssert(ArraySize(TandemBench.PartnerCars(guest, true)) == 10, s"trip \(trip): the guest runs the cars we left (\(ArraySize(TandemBench.PartnerCars(guest, true))) of 10)");
      VmPlayerWalk.To(new Vector4(50.0, 0.0, 0.0, 1.0), 60);
      TandemBench.PartnerAt(guest, new Vector4(-70.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
      VmBench.Seconds(8.0 + Cast<Float>(TandemVmRoll(60)) / 30.0);
      TandemVmAssert(ArraySize(TandemBench.PartnerCars(guest, true)) == 0, s"trip \(trip): and gives them back (\(ArraySize(TandemBench.PartnerCars(guest, true))) kept)");
      trip += 1;
    }
  }

  // The same eight cars stand parked in both worlds, as every parked car of
  // the city does: the host comes to our street and leaves it, four times,
  // its game announcing its own at each visit and driving one of them off.
  public static func TestTheSameParkedCars() -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let away = new Vector4(900.0, 0.0, 0.0, 1.0);
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    TandemBench.PartnerAt(host, away, 0.0, still);
    let i = 0;
    while i < 8 {
      let car = VmTraffic.Parked(8300ul + Cast<Uint64>(i), new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0));
      system.Traffic().VmTestLive(car);
      i += 1;
    }
    VmBench.Seconds(6.0);
    let visit = 0;
    while visit < 4 {
      TandemBench.PartnerAt(host, new Vector4(15.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(3.0);
      let cars: array<Uint32>;
      i = 0;
      while i < 8 {
        // (Its own, where its world has them: 1, parked.)
        let id = TandemBench.PartnerCar(host, t"Vehicle.Test", new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0), 0.0, still, 1);
        if id != 0u {
          ArrayPush(cars, id);
        }
        VmBench.Frames(1 + TandemVmRoll(20));
        i += 1;
      }
      VmBench.Seconds(8.0);
      TandemBench.PartnerAt(host, away, 0.0, still);
      VmBench.Seconds(8.0);
      for id in cars {
        TandemBench.PartnerCarGone(host, id, 0);
      }
      VmBench.Seconds(5.0);
      visit += 1;
    }
  }

  // The host's street alone (ours has no car there): it leaves its eight cars
  // to us as it goes, and its world has cars at the same places again when it
  // is back, as the city parks them anew.
  public static func TestTheirStreetAgain() -> Void {
    let host = TandemBench.Partner("Pana", true);
    VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let away = new Vector4(900.0, 0.0, 0.0, 1.0);
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    let visit = 0;
    while visit < 4 {
      TandemBench.PartnerAt(host, new Vector4(15.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(3.0);
      let i = 0;
      while i < 8 {
        TandemBench.PartnerCar(host, t"Vehicle.v_standard2_archer_hella_player", new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0), 0.0, still, 1);
        VmBench.Frames(1 + TandemVmRoll(20));
        i += 1;
      }
      VmBench.Seconds(8.0);
      TandemBench.PartnerAt(host, away, 0.0, still);
      VmBench.Seconds(4.0);
      // Its crowd went with it: the next visit's cars are others, at the
      // same places.
      let left = TandemBench.PartnerCars(host, true);
      for id in left {
        TandemBench.PartnerCarGone(host, id, 0);
      }
      VmBench.Seconds(8.0);
      visit += 1;
    }
  }

  public static func TestHostileTheirStreetAgain() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(3);
    TandemVmTestRealStreet.TestTheirStreetAgain();
  }

  public static func TestHostileTheSameParkedCars() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(3);
    TandemVmTestRealStreet.TestTheSameParkedCars();
  }

  public static func TestHostileCarsHandedOver() -> Void {
    TandemBench.NetBetweenNatives(5);
    TandemVmTestRealStreet.HandedOver(6);
  }

  // The same on a slow game (two frames a second: every round and check of
  // ours falls in one tick) whose session moves on after each list it reads.
  public static func TestHostileCarsHandedOverSlowly() -> Void {
    TandemBench.NetAfterLists(true);
    TandemVmSetInt("frameMs", 500);
    TandemVmTestRealStreet.HandedOver(10);
  }

  // Our eight parked cars, shared; the host comes with its own at the same
  // places, all at once, and ours, asked to go, are there for `frames` more.
  // No car of the host's that had a body is long without.
  private static func OursSlowToLeave(frames: Int32) -> Void {
    // (A woman, as the partner: on a man's game her stand-in is built again,
    // and the body before it would wait on what this test holds back.)
    TandemVmSetInt("our V a woman", 1);
    TandemBenchEngine.DisposeAfter(frames);
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    TandemBench.PartnerAt(host, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, still);
    let i = 0;
    while i < 8 {
      system.Traffic().VmTestLive(VmTraffic.Parked(8300ul + Cast<Uint64>(i), new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0)));
      i += 1;
    }
    VmBench.Seconds(6.0);
    TandemBench.PartnerAt(host, new Vector4(15.0, 0.0, 0.0, 1.0), 0.0, still);
    i = 0;
    while i < 8 {
      TandemBench.PartnerCar(host, t"Vehicle.Test", new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0), 0.0, still, 1);
      VmBench.Frames(TandemVmRoll(4));
      i += 1;
    }
    VmBench.Seconds(12.0);
    let gap = VmBench.LongestGap();
    TandemNative.Log(s"longest without a body: \(gap) s, ours \(frames) frames to go");
    TandemVmAssert(gap <= 0.5, s"a car of the host's \(gap) s without a body, ours \(frames) frames to go");
  }

  public static func TestOursSlowToLeave1() -> Void {
    TandemVmTestRealStreet.OursSlowToLeave(1);
  }

  public static func TestOursSlowToLeave15() -> Void {
    TandemVmTestRealStreet.OursSlowToLeave(15);
  }

  public static func TestHostileOursSlowToLeave() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(3);
    TandemVmTestRealStreet.OursSlowToLeave(60);
  }

  // The host leaves its parked cars to us, goes, and comes back three times
  // with its own at the same places: ours stood on bodies we had made.
  public static func TestTheirCarsLeftToUs() -> Void {
    let host = TandemBench.Partner("Pana", true);
    VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    let visit = 0;
    while visit < 3 {
      TandemBench.PartnerAt(host, new Vector4(15.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(3.0);
      let i = 0;
      while i < 8 {
        TandemBench.PartnerCar(host, t"Vehicle.Test", new Vector4(8.0 * Cast<Float>(i) - 28.0, 9.0, 0.0, 1.0), 0.0, still, 1);
        VmBench.Frames(1 + TandemVmRoll(20));
        i += 1;
      }
      VmBench.Seconds(6.0);
      TandemBench.PartnerAt(host, new Vector4(130.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Frames(150 + TandemVmRoll(60));
      let left = TandemBench.PartnerCars(host, true);
      for id in left {
        TandemBench.PartnerCarGone(host, id, 0);
      }
      TandemBench.PartnerAt(host, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(6.0);
      visit += 1;
    }
    // We walk off and come back: what stood out of our sight stands still.
    TandemBench.PartnerAt(host, new Vector4(-60.0, 0.0, 0.0, 1.0), 0.0, still);
    VmPlayerWalk.To(new Vector4(-90.0, 0.0, 0.0, 1.0), 60);
    VmBench.Seconds(10.0);
    VmPlayerWalk.To(new Vector4(0.0, 0.0, 0.0, 1.0), 60);
    VmBench.Seconds(6.0);
  }

  public static func TestHostileTheirCarsLeftToUs() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(7);
    TandemVmTestRealStreet.TestTheirCarsLeftToUs();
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

  // As many as a game can show, the crossings' number (125), and 25 more: we
  // host; the guest stands with them, goes 900 m off and comes back, twice.
  public static func TestOurCrowd() -> Void {
    let system = VmBench.Start(1, new Vector4(0.0, 0.0, 0.0, 1.0));
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    let guest = TandemBench.Partner("Pana", false);
    TandemBench.PartnerAt(guest, new Vector4(8.0, 0.0, 0.0, 1.0), 0.0, still);
    let i = 0;
    while i < 150 {
      VmScene.Npc(20000ul + Cast<Uint64>(i), t"Character.Test", new Vector4(3.0 * Cast<Float>(i % 25) - 36.0, 6.0 * Cast<Float>(i / 25) - 15.0, 0.0, 1.0));
      i += 1;
    }
    VmBench.Seconds(15.0);
    TandemVmEqualInt(TandemBench.PartnerHeard(guest, false), TandemNpcRules.MaxShared(), "as many as its game can show, each once");
    let trip = 0;
    while trip < 2 {
      TandemBench.PartnerAt(guest, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(8.0 + Cast<Float>(TandemVmRoll(60)) / 30.0);
      TandemBench.PartnerAt(guest, new Vector4(8.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(8.0);
      TandemVmEqualStr(system.Npcs().VmTestCounts(), s"known \(TandemNpcRules.MaxShared()) proxies 0", s"trip \(trip): ours still ours");
      trip += 1;
    }
  }

  // The host's 125, shown here; it goes and comes back with others, twice.
  public static func TestTheirCrowd() -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    let visit = 0;
    while visit < 3 {
      TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(3.0);
      let i = 0;
      while i < 125 {
        TandemBench.PartnerNpc(host, t"Character.Test", new Vector4(3.0 * Cast<Float>(i % 25) - 36.0, 6.0 * Cast<Float>(i / 25) - 12.0, 0.0, 1.0), 0.0);
        if i % 8 == 7 {
          VmBench.Frames(1);
        }
        i += 1;
      }
      VmBench.Seconds(12.0);
      TandemVmEqualStr(system.Npcs().VmTestCounts(), "known 0 proxies 125", s"visit \(visit): all of them here");
      let left = TandemBench.PartnerNpcs(host);
      TandemBench.PartnerAt(host, new Vector4(900.0, 0.0, 0.0, 1.0), 0.0, still);
      VmBench.Seconds(4.0);
      for id in left {
        TandemBench.PartnerNpcGone(host, id, 0);
      }
      VmBench.Seconds(8.0 + Cast<Float>(TandemVmRoll(60)) / 30.0);
      TandemVmEqualStr(system.Npcs().VmTestCounts(), "known 0 proxies 0", s"visit \(visit): none left behind");
      visit += 1;
    }
  }

  public static func TestHostileTheirCrowd() -> Void {
    TandemBench.ReliableLag(150.0);
    TandemBench.NetBetweenNatives(3);
    TandemVmTestRealNpcs.TestTheirCrowd();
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

// A save loaded in the middle of the session, twice, as players do.
public class TandemVmTestRealLoad {
  private static func Street(system: ref<TandemSystem>, base: Uint64) -> Void {
    let i = 0;
    while i < 6 {
      system.Traffic().VmTestLive(VmTraffic.World(base + Cast<Uint64>(i), new Vector4(-20.0 + 8.0 * Cast<Float>(i), -9.0, 0.0, 1.0)));
      VmScene.Npc(base + 100ul + Cast<Uint64>(i), t"Character.Test", new Vector4(-15.0 + 5.0 * Cast<Float>(i), -4.0, 0.0, 1.0));
      i += 1;
    }
  }

  // `role`: ours. The partner's street and people beside ours, a trade open.
  private static func Play(role: Int32) -> Void {
    let other = TandemBench.Partner("Pana", role == 2);
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    TandemBench.PartnerAt(other, new Vector4(6.0, 0.0, 0.0, 1.0), 0.0, still);
    let system = VmBench.Start(role, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmTestRealLoad.Street(system, 40000ul);
    VmBench.Seconds(5.0);
    let i = 0;
    while i < 6 && role == 2 {
      TandemBench.PartnerCar(other, t"Vehicle.v_standard2_archer_hella_player", new Vector4(-20.0 + 8.0 * Cast<Float>(i), 9.0, 0.0, 1.0), 0.0, still, 1);
      TandemBench.PartnerNpc(other, t"Character.Test", new Vector4(-15.0 + 5.0 * Cast<Float>(i), 4.0, 0.0, 1.0), 0.0);
      i += 1;
    }
    let you = TandemNative.You();
    let load = 0;
    // (Its puppet stands here once its look was waited for.)
    VmBench.Seconds(12.0);
    while load < 2 {
      VmBench.Seconds(6.0);
      TandemBench.PartnerTrade(other, you);
      VmBench.Seconds(1.0);
      VmCommand.Give("trade accept");
      VmBench.Seconds(2.0);
      TandemVmEqualInt(TandemBench.PartnerTrades(other), 1, s"load \(load): a trade open");
      system = VmBench.Load(new Vector4(2.0, 0.0, 0.0, 1.0));
      VmBench.Seconds(4.0);
      TandemVmEqualInt(TandemBench.PartnerSeesCarsOf(other, you), 0, s"load \(load): none of our old world's cars for the partner");
      TandemVmEqualInt(TandemBench.PartnerTrades(other), 0, s"load \(load): the trade is over for the partner too");
      TandemVmTestRealLoad.Street(system, 50000ul + 1000ul * Cast<Uint64>(load));
      VmBench.Seconds(12.0);
      TandemVmAssert(TandemNative.You() == you, s"load \(load): still in the session as ourselves");
      TandemVmAssert(system.VmPlaying(), s"load \(load): playing");
      load += 1;
    }
  }

  public static func TestAGuestLoadsASave() -> Void {
    TandemVmTestRealLoad.Play(2);
  }

  public static func TestTheHostLoadsASave() -> Void {
    TandemVmTestRealLoad.Play(1);
  }

  public static func TestHostileAGuestLoadsASave() -> Void {
    TandemBench.ReliableLag(120.0);
    TandemBench.NetBetweenNatives(5);
    TandemVmTestRealLoad.Play(2);
  }
}

// The whole tick of a guest at a crowded corner, counted section by section
// on the plugin's own code: what `perf:` can name (tools/scripts-cost.py
// whole). Not kept in cost.tsv: it needs the plugin's Linux library.
public class TandemVmTestRealWhole {
  // `theirs` of the host's people and `cars` of its street round us, the host
  // beside us: ten seconds to settle, then two counted, a frame each.
  private static func Corner(theirs: Int32, cars: Int32) -> Void {
    let host = TandemBench.Partner("Pana", true);
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    let still = new Vector4(0.0, 0.0, 0.0, 0.0);
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, still);
    VmBench.Seconds(3.0);
    let i = 0;
    while i < theirs {
      TandemBench.PartnerNpc(host, t"Character.Test", new Vector4(3.0 * Cast<Float>(i % 25) - 36.0, 6.0 * Cast<Float>(i / 25) - 12.0, 0.0, 1.0), 0.0);
      if i % 8 == 7 {
        VmBench.Frames(1);
      }
      i += 1;
    }
    i = 0;
    while i < cars {
      TandemBench.PartnerCar(host, t"Vehicle.v_standard2_archer_hella_player", new Vector4(8.0 * Cast<Float>(i % 10) - 40.0, 20.0 + 5.0 * Cast<Float>(i / 10), 0.0, 1.0), 0.0, still, 1);
      i += 1;
    }
    VmBench.Seconds(10.0);
    i = 0;
    while i < 10 {
      TandemVmCostStep();
      i += 1;
    }
    // (Our tick by hand: what the engine's frame calls is not counted.)
    let now = EngineTime.ToDouble(GameInstance.GetEngineTime(GetGameInstance()));
    i = 0;
    while i < 60 {
      TandemBench.Frame(33.0);
      now += 0.033d;
      TandemVmSetTimeExact(now);
      system.VmTestTickOnce();
      TandemVmCostStep();
      i += 1;
    }
  }

  public static func TestCostWholeAlone() -> Void {
    TandemVmTestRealWhole.Corner(0, 0);
  }

  public static func TestCostWholeCorner() -> Void {
    TandemVmTestRealWhole.Corner(110, 10);
  }
}

@addMethod(TandemSystem)
public func VmTestTickOnce() -> Void {
  this.m_ticks += 1;
  this.TickOnce();
}
