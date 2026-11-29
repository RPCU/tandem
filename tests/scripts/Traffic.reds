// scripts/tandem/Traffic.reds outside the game: how a proxy car shows its
// owner's word (Show), against the rules (TandemTrafficRules,
// core/include/tandem/traffic.hpp).

// The rules as core/src/traffic_rules.cpp answers them (kShownMin 0.02).
public abstract class VmStubsTraffic {
  public static func TandemTrafficRules_TakesLook(joining: Bool, own: Bool, said: Bool, differs: Bool) -> Bool {
    return joining && said && differs && own;
  }

  // 0 keep, 1 a wreck put there, 2 blown up, 3 its health shown.
  public static func TandemTrafficRules_WreckStep(destroyed: Bool, wrecked: Bool, joining: Bool) -> Int32 {
    if destroyed && !wrecked {
      return joining ? 1 : 2;
    }
    return destroyed ? 0 : 3;
  }

  public static func TandemTrafficRules_WreckLook(look: Bool, said: Bool) -> Bool {
    return look && !said;
  }

  public static func TandemTrafficRules_ShownHealth(health: Float) -> Float {
    return ClampF(health, 0.02, 1.0) * 100.0;
  }

  public static func TandemTrafficRules_Lamps(flags: Int32) -> Int32 {
    return (flags & 32) != 0 ? 2 : 1;
  }

  public static func TandemTrafficRules_LampsSay(lamps: Int32, current: Int32, destroyed: Bool, off: Bool) -> Bool {
    return lamps != current && !destroyed && !off;
  }
}

@addMethod(TandemTraffic)
public func VmTestShow(car: ref<TandemCar>, body: ref<VehicleObject>, joining: Bool) -> Void {
  this.m_game = GetGameInstance();
  this.Show(car, body, joining);
}

public abstract class VmTraffic {
  public static func Car(id: Uint32, body: ref<VmCar>, flags: Int32, health: Float) -> ref<TandemCar> {
    let car = new TandemCar();
    car.id = id;
    car.body = body.GetEntityID();
    car.flags = flags;
    car.health = health;
    return car;
  }

  public static func Health(body: ref<VehicleObject>) -> Float {
    return GameInstance.GetStatPoolsSystem(GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatPoolType.Health, true);
  }

  public static func Immortal(body: ref<VehicleObject>) -> Bool {
    return GameInstance.GetGodModeSystem(GetGameInstance()).HasGodMode(body.GetEntityID(), gameGodModeType.Immortal);
  }
}

public class TandemVmTestTraffic {
  // A proxy as its owner says it stands: its health shown (never below 2%),
  // kept from dying here, its siren and lights.
  public static func TestHealthSirenLamps() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8001ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    let car = VmTraffic.Car(31u, body, 16, 0.4);
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(VmTraffic.Health(body) == 40.0, "its owner's health shown: 40%");
    TandemVmAssert(VmTraffic.Immortal(body), "it never dies by itself here");
    TandemVmAssert(body.vmSiren && car.siren, "its siren on");
    TandemVmEqualInt(car.lamps, 1, "its lights as said (off)");
    car.health = 0.0;
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(VmTraffic.Health(body) == 2.0, "a car at 0 shows 2% (its end is its owner's word)");
  }

  // Destroyed: a car seen as a wreck is put there; one we saw whole blows up
  // the game's way; either is a wreck once.
  public static func TestWreck() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8002ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    let car = VmTraffic.Car(32u, body, 4, 0.0);
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, true);
    TandemVmEqualStr(TandemVmGetStr("log"), "street: vehicle 32 is a wreck", "joining: put there as a wreck");
    TandemVmAssert(car.wrecked && !VmTraffic.Immortal(body), "a wreck, mortal");

    let other = VmScene.Car(8003ul, t"Vehicle.Test", new Vector4(0.0, 20.0, 0.0, 1.0));
    let whole = VmTraffic.Car(33u, other, 4, 0.0);
    traffic.VmTestShow(whole, other, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "street: vehicle 33 blows up", "seen whole: blown up");
    TandemVmAssert(VmTraffic.Health(other) == 0.0, "its health to its minimum: the game's own end");
    TandemVmSetStr("log", "");
    traffic.VmTestShow(whole, other, false);
    TandemVmEqualStr(TandemVmGetStr("log"), "", "once");
  }

  // Our own instance of a placed car, joining: it takes its owner's look.
  public static func TestTakesLook() -> Void {
    VmScene.Reset();
    let body = VmScene.Car(8004ul, t"Vehicle.Test", new Vector4(0.0, 10.0, 0.0, 1.0));
    body.ScheduleAppearanceChange(n"ours_red");
    let car = VmTraffic.Car(34u, body, 0, 1.0);
    car.own = true;
    car.appearance = n"theirs_yellow";
    let traffic = new TandemTraffic();
    traffic.VmTestShow(car, body, false);
    TandemVmAssert(Equals(body.GetCurrentAppearanceName(), n"ours_red"), "not joining: ours kept");
    traffic.VmTestShow(car, body, true);
    TandemVmAssert(Equals(body.GetCurrentAppearanceName(), n"theirs_yellow"), "joining: its owner's");
  }
}
