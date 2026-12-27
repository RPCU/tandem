// TandemSpot (NpcAnims.reds): a proxy's workspot, played as its owner's.

// WorkspotGameSystem as these tests see it: what it was asked, in order.
// Whether a body is in a workspot is the body's own ("workspot" native).
public class VmWorkspots extends WorkspotGameSystem {
  public let vmLog: array<String>;

  public func SendJumpCommandEnt(actor: ref<GameObject>, entryId: Int32, instant: Bool) -> Void {
    ArrayPush(this.vmLog, s"jump \(entryId)");
  }

  public func SendSlowExitSignal(actor: ref<GameObject>, opt animationName: CName, opt dontWaitForCurrentAnimationToFinish: Bool) -> Void {
    ArrayPush(this.vmLog, "exit");
  }

  public func StopNpcInWorkspot(actor: ref<GameObject>) -> Void {
    ArrayPush(this.vmLog, "stop");
  }

  public func PlayNpcInWorkspot(npc: ref<GameObject>, master: ref<GameObject>, referenceEntity: ref<GameObject>, actorDataCompName: CName, opt syncSlotName: CName, opt slideTime: Float, opt syncOffsetSourceCompName: CName) -> Void {
    ArrayPush(this.vmLog, "play");
  }

  public func GetExtendedInfo(actor: ref<GameObject>) -> ref<ExtendedWorkspotInfo> {
    return null;
  }

  public func Said() -> String {
    let said = "";
    for line in this.vmLog {
      said += line + ";";
    }
    return said;
  }
}

public abstract class VmSpot {
  // A body of the game's own handed over in place, seated in the game's own
  // workspot (no TandemWorkspot component), and its owner's word: that
  // workspot, entry 8. Entered and in after two steps.
  public static func Seated(spot: ref<TandemSpot>) -> ref<VmNpc> {
    VmScene.Reset();
    TandemVmSet("GetWorkspotSystem", new VmWorkspots());
    let body = VmScene.Npc(9301ul, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
    TandemVmSetNative(body, "workspot", ToVariant(true));
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 8, 1.0, "proxy 92");
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 8, 1.1, "proxy 92");
    return body;
  }

  public static func Workspots() -> ref<VmWorkspots> {
    return TandemVmGet("GetWorkspotSystem") as VmWorkspots;
  }
}

public class TandemVmTestWorkspots {
  // Seated by the game, its owner's entry never jumped there (ride 27: out
  // 0.03 s after the jump, left standing); a change of the owner's entry
  // neither.
  public static func TestOwnSpotKept() -> Void {
    let spot = new TandemSpot();
    let body = VmSpot.Seated(spot);
    TandemVmAssert(spot.state == 2 && spot.own, "in the game's own workspot");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "", "not jumped to the owner's entry");
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 9, 1.2, "proxy 92");
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 9, 8.0, "proxy 92");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "", "nor to its next, nor kept alive by jumps");
    TandemVmAssert(spot.state == 2, "still in");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no fallback");
  }

  // The game's own spot lets it go while its owner still sits: it follows
  // its owner at once (our controller), no fallback, never back in that
  // spot; the owner's next workspot is tried as any.
  public static func TestOwnSpotLeftFirst() -> Void {
    let spot = new TandemSpot();
    let body = VmSpot.Seated(spot);
    TandemVmSetNative(body, "workspot", ToVariant(false));
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 8, 1.7, "proxy 92");
    TandemVmAssert(spot.state == 0 && !spot.own, "out");
    TandemVmEqualStr(TandemVmGetStr("hold"), "65628 false", "not held");
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "our controller on: it follows its owner");
    TandemVmEqualStr(TandemVmGetStr("log"), "proxy 92 left the game's own workspot 77 by itself: follows its owner", "said");
    spot.Step(GetGameInstance(), body, 65628u, 77ul, 8, 9.0, "proxy 92");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no fallback, not entered again");
    TandemVmAssert(spot.state == 0, "standing, following");
    spot.Step(GetGameInstance(), body, 65628u, 78ul, 2, 10.0, "proxy 92");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "workspot not entered: proxy 92 has no workspot component: left standing", "another spot: tried, no component of ours");
  }

  // Out of a seat whose car's body is gone: out of its workspot all the same.
  public static func TestOutOfAGoneCarsSeat() -> Void {
    let spot = new TandemSpot();
    let body = VmSpot.Seated(spot);
    TandemVmAssert(TandemVehicles.LeaveSeatSpot(GetGameInstance(), body, EntityID.FromHash(9999ul)), "it was in it");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "stop;", "out of it");
  }

  // A boss's pair over: the puppet taken out of its half, once, and only if it
  // is in one (Grabs.reds).
  public static func TestPuppetOutOfItsHalf() -> Void {
    let spot = new TandemSpot();
    let body = VmSpot.Seated(spot);
    TandemVmAssert(TandemGrabs.OutOfHalf(GetGameInstance(), body), "it was in it");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "stop;", "taken out");
    TandemVmSetNative(body, "workspot", ToVariant(false));
    TandemVmAssert(!TandemGrabs.OutOfHalf(GetGameInstance(), body), "in none");
    TandemVmAssert(!TandemGrabs.OutOfHalf(GetGameInstance(), null), "no body");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "stop;", "nothing more asked");
  }

  // Its owner gets up first: the game's own spot is left by its exit, and
  // our controller takes the body once it is out.
  public static func TestOwnSpotOwnerFirst() -> Void {
    let spot = new TandemSpot();
    let body = VmSpot.Seated(spot);
    spot.Step(GetGameInstance(), body, 65628u, 0ul, -1, 2.0, "proxy 92");
    TandemVmEqualStr(VmSpot.Workspots().Said(), "exit;", "its exit played");
    TandemVmAssert(spot.state == 3, "leaving");
    TandemVmSetNative(body, "workspot", ToVariant(false));
    spot.Step(GetGameInstance(), body, 65628u, 0ul, -1, 2.5, "proxy 92");
    TandemVmAssert(spot.state == 0, "out");
    TandemVmEqualInt(TandemVmGetInt("attached"), 1, "our controller on");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "no fallback");
  }
}
