// A guest's sky is the host's by where it is, not by the name it goes to
// (World.reds FollowSky; the rule: tests/weather_test.cpp, asked here as the
// test says it).
public class VmSkyWeather extends WeatherSystem {
  public let vmState: ref<worldWeatherState>;
  public let vmSet: Int32;
  public let vmBlend: Float;

  public func GetWeatherState() -> ref<worldWeatherState> {
    return this.vmState;
  }

  public func SetWeather(weather: CName, opt blendTime: Float, opt priority: Uint32) -> Bool {
    this.vmSet += 1;
    this.vmBlend = blendTime;
    this.vmState.name = weather;
    return true;
  }

  public func ResetWeather(opt forceRestore: Bool, opt blendTime: Float) -> Bool {
    return true;
  }
}

@addMethod(TandemWorld)
public func VmTestSky(now: Float, fresh: Bool) -> Void {
  this.FollowSky(now, fresh);
}

public class TandemVmTestWorldSky {
  private static func Guest(name: CName, lays: Int32) -> ref<VmSkyWeather> {
    let sky = new VmSkyWeather();
    sky.vmState = new worldWeatherState();
    sky.vmState.name = name;
    TandemVmSet("GetWeatherSystem", sky);
    TandemVmSetStr("hostSky", "24h_weather_sunny");
    TandemVmSetInt("skyLays", lays);
    TandemVmSetInt("skyLaid", 0);
    TandemVmSetStr("skyAsked", "");
    return sky;
  }

  // The fog of pair-car-paint (2026-12-27): ours was going to the host's
  // state by itself, so nothing was done, and it took a minute more.
  public static func TestTheSameNameIsLaidAtAJoin() -> Void {
    let sky = TandemVmTestWorldSky.Guest(n"24h_weather_sunny", 1);
    let world = new TandemWorld();
    world.Start(GetGameInstance());
    world.VmTestSky(1.0, true);
    TandemVmEqualStr(TandemVmGetStr("skyAsked"), "same true, fresh true, first true, changed true", "asked as we join");
    TandemVmEqualInt(TandemVmGetInt("skyLaid"), 1, "the host's sky laid");
    TandemVmEqualInt(sky.vmSet, 0, "by the engine's own way");
    TandemVmAssert(world.Borrowed(), "given back as the session ends");
    world.VmTestSky(3.0, true);
    TandemVmEqualStr(TandemVmGetStr("skyAsked"), "same true, fresh true, first false, changed false", "then as it stands");
    TandemVmEqualInt(TandemVmGetInt("skyLaid"), 1, "once");
  }

  // A new session's sky is laid anew.
  public static func TestASessionsEndForgetsIt() -> Void {
    TandemVmTestWorldSky.Guest(n"24h_weather_sunny", 1);
    let world = new TandemWorld();
    world.Start(GetGameInstance());
    world.VmTestSky(1.0, true);
    world.End(false);
    world.VmTestSky(2.0, true);
    TandemVmEqualInt(TandemVmGetInt("skyLaid"), 2, "laid again");
  }

  // Without the engine's own way: Codeware's, at once as we join, over 10 s
  // at a change of the host's.
  public static func TestCodewaresWayWithoutIt() -> Void {
    let sky = TandemVmTestWorldSky.Guest(n"24h_weather_fog", 0);
    let world = new TandemWorld();
    world.Start(GetGameInstance());
    world.VmTestSky(1.0, true);
    TandemVmEqualInt(sky.vmSet, 1, "set");
    TandemVmAssert(sky.vmBlend == 0.0, "at once");
    TandemVmSetStr("hostSky", "24h_weather_rain");
    world.VmTestSky(40.0, true);
    TandemVmEqualInt(sky.vmSet, 2, "the host's change");
    TandemVmAssert(sky.vmBlend == 10.0, "blended in");
  }
}

// core/src/weather.cpp FollowHost, without the skies' own progress.
public abstract class VmStubsWorldSky {
  public static func TandemNative_HostWeather() -> CName {
    return StringToName(TandemVmGetStr("hostSky"));
  }

  public static func TandemNative_FollowHostWeather(weatherSystem: ref<IScriptable>, same: Bool, fresh: Bool, first: Bool, hostChanged: Bool, sinceSet: Float) -> Int32 {
    TandemVmSetStr("skyAsked", s"same \(same), fresh \(fresh), first \(first), changed \(hostChanged)");
    return first || !same && hostChanged ? 1 : 0;
  }

  public static func TandemNative_LayHostWeather(weatherSystem: ref<IScriptable>) -> Bool {
    if TandemVmGetInt("skyLays") == 0 {
      return false;
    }
    TandemVmSetInt("skyLaid", TandemVmGetInt("skyLaid") + 1);
    return true;
  }
}
