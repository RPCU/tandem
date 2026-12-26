// The ping key while we watch the host's picture (WatchPing.reds; pings on
// unless "pingsOff", Tips.reds' stub).

@addMethod(TandemSpectate)
public func VmTestWatching(on: Bool) -> Void {
  this.m_watching = on;
}

@addMethod(TandemSpectate)
public func VmTestPing() -> ref<TandemWatchPing> {
  return this.m_ping;
}

public class TandemVmTestWatchPing {
  // Our V parked and no picture of the host's yet: nothing is marked (the
  // key marked what our unseen V stood in front of).
  public static func TestAParkedVMarksNothingOfItsOwn() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    TandemVmEqualInt(spectate.PingFrom(), 0, "our own eyes");
    spectate.VmTestWatching(true);
    TandemVmEqualInt(spectate.PingFrom(), 2, "parked, no picture yet");
    spectate.VmTestPing().Keep(3, "Judy", EntityID.FromHash(0ul));
    TandemVmEqualInt(spectate.PingFrom(), 1, "the host's picture");
    spectate.VmTestPing().Keep(1, "Judy", EntityID.FromHash(0ul));
    TandemVmEqualInt(spectate.PingFrom(), 2, "a cutscene");
    spectate.VmTestPing().Keep(2, "Judy", EntityID.FromHash(0ul));
    spectate.VmTestPing().End();
    spectate.VmTestWatching(false);
    TandemVmEqualInt(spectate.PingFrom(), 0, "our own eyes again");
  }

  // pings = off: no hint, no mark.
  public static func TestPingsOffStaysOff() -> Void {
    VmScene.Reset();
    TandemVmSetInt("pingsOff", 1);
    let ping = TandemWatchPing.New(GetGameInstance());
    ping.Keep(3, "Judy", EntityID.FromHash(0ul));
    TandemVmSetInt("pingsOff", 0);
    TandemVmAssert(!ping.On(), "off");
  }

  // The game's look-at counts on the picture's ray alone.
  public static func TestTheRay() -> Void {
    let eye = new Vector4(10.0, 0.0, 1.6, 1.0);
    let forward = new Vector4(0.0, 1.0, 0.0, 0.0);
    TandemVmAssert(TandemWatchPing.OnTheRay(eye, forward, new Vector4(10.3, 20.0, 1.5, 1.0)), "on it");
    TandemVmAssert(!TandemWatchPing.OnTheRay(eye, forward, new Vector4(13.0, 20.0, 1.6, 1.0)), "3 m beside it");
    TandemVmAssert(!TandemWatchPing.OnTheRay(eye, forward, new Vector4(10.0, -5.0, 1.6, 1.0)), "behind the picture");
  }
}
