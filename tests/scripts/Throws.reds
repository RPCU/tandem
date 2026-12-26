// scripts/tandem/Throws.reds outside the game: what our own throw says to the
// others, and in which order.

public abstract class VmStubsThrows {
  public static func TandemFight_SendThrow(id: Uint32, kind: Int32, flags: Int32, item: TweakDBID, origin: Vector4, velocity: Vector4, npc: Uint32, at: Uint32) -> Void {
    TandemVmSetStr("throws", TandemVmGetStr("throws") + s"throw \(id) at \(RoundF(Vector4.Length(velocity))) m/s; ");
  }

  public static func TandemFight_SendThrowEnd(id: Uint32, how: Int32, at: Vector4) -> Void {
    TandemVmSetStr("throws", TandemVmGetStr("throws") + s"end \(id) \(how); ");
  }
}

@addMethod(TandemThrows)
public func VmTestThrow(news: ref<TandemThrowNews>) -> Void {
  this.OnOurThrow(news);
}

@addMethod(TandemThrows)
public func VmTestEnd(object: ref<ItemObject>, how: Int32, at: Vector4) -> Void {
  this.OnOurEnd(object, how, at);
  this.Measure(TandemThrows.VmNow());
}

@addMethod(TandemThrows)
public static func VmNow() -> Float {
  return EngineTime.ToFloat(GameInstance.GetEngineTime(GetGameInstance()));
}

public class TandemVmTestThrows {
  // A throw whose speed the game did not give, that goes off 0.03 s later: its
  // throw first, at the speed it flew, then its end; never said again.
  public static func TestPointBlank() -> Void {
    VmScene.Reset();
    TandemVmSetStr("throws", "");
    TandemVmSetTime(10.0);
    let throws = new TandemThrows();
    throws.Start(GetGameInstance());
    let object = new ItemObject();
    TandemVmPlace(object, EntityID.FromHash(55ul), new Vector4(0.0, 0.0, 1.0, 1.0), 0.0);
    let news = new TandemThrowNews();
    news.object = object;
    news.position = new Vector4(0.0, 0.0, 1.0, 1.0);
    news.since = 10.0;
    news.sinceExact = TandemClock.RealSeconds(GetGameInstance());
    throws.VmTestThrow(news);
    TandemVmEqualStr(TandemVmGetStr("throws"), "", "measured first");
    TandemVmSetTime(10.03125);
    throws.VmTestEnd(object, 0, new Vector4(0.0, 1.0, 1.0, 1.0));
    TandemVmSetTime(10.2);
    throws.VmTestEnd(object, 0, new Vector4(0.0, 1.0, 1.0, 1.0));
    TandemVmEqualStr(TandemVmGetStr("throws"), "throw 1 at 32 m/s; end 1 0; ", "the throw, then its end, once");
  }
}
