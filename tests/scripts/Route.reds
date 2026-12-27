// scripts/tandem/Route.reds outside the game: the line of what is tracked by
// hand is a partner's colour while that is a mark of a partner's.

public class VmMinimap extends MinimapContainerController {
  public let vmBound: String;

  public func TandemRouteTheirs(theirs: Bool) -> Bool {
    this.vmBound += NameToString(TandemRoute.Colour(theirs)) + ";";
    return true;
  }
}

public class VmRouteLayer extends inkLayerWrapper {
  public func GetGameControllers() -> array<ref<inkIGameController>> {
    TandemVmSetInt("routeLooks", TandemVmGetInt("routeLooks") + 1);
    let minimap = TandemVmGet("minimap") as VmMinimap;
    let all: array<ref<inkIGameController>>;
    if IsDefined(minimap) {
      ArrayPush(all, minimap);
    }
    return all;
  }
}

public class VmRouteInk extends inkSystem {
  public func GetLayer(name: CName) -> ref<inkLayerWrapper> {
    return TandemVmGet("routeLayer") as VmRouteLayer;
  }
}

public class TandemVmTestRoute {
  // A quest tracked, then a pin of our own, a partner's waypoint, our own
  // again: purple for the partner's alone, said on a change only.
  public static func TestAPartnersRouteIsPurple() -> Void {
    VmScene.Reset();
    TandemVmSetInt("routeLooks", 0);
    let mappins = new VmMappins();
    mappins.Pin(1u, gamedataMappinVariant.CustomPositionVariant, 1);
    mappins.Pin(2u, gamedataMappinVariant.CPO_PingGoHereVariant, 1);
    TandemVmSet("GetMappinSystem", mappins);
    let minimap = new VmMinimap();
    TandemVmSet("minimap", minimap);
    TandemVmSet("routeLayer", new VmRouteLayer());
    TandemVmSet("GetInkSystem", new VmRouteInk());
    let route = new TandemRoute();
    route.Start(GetGameInstance());
    route.Tick(10.0);
    mappins.vmTracked = 1001ul;
    route.Tick(11.0);
    TandemVmEqualStr(minimap.vmBound, "", "a quest alone, our own pin: the game's");
    TandemVmEqualInt(TandemVmGetInt("routeLooks"), 0, "the HUD not searched for nothing");
    mappins.vmTracked = 1002ul;
    route.Tick(12.0);
    route.Tick(13.0);
    TandemVmEqualStr(minimap.vmBound, "MainColors.Purple;", "a partner's, once");
    mappins.vmTracked = 1001ul;
    route.Tick(14.0);
    TandemVmEqualStr(minimap.vmBound, "MainColors.Purple;Mappin.IconColor;", "our own again: the game's");
    mappins.vmTracked = 1002ul;
    route.Tick(15.0);
    route.Stop();
    route.Stop();
    TandemVmEqualStr(minimap.vmBound, "MainColors.Purple;Mappin.IconColor;MainColors.Purple;Mappin.IconColor;", "the session over under it: given back");
    TandemVmSet("GetInkSystem", null);
  }

  // The HUD not there yet: bound once it is.
  public static func TestTheMinimapComesLate() -> Void {
    VmScene.Reset();
    let mappins = new VmMappins();
    mappins.Pin(2u, gamedataMappinVariant.CPO_PingGoHereVariant, 1);
    mappins.vmTracked = 1002ul;
    TandemVmSet("GetMappinSystem", mappins);
    TandemVmSet("minimap", null);
    TandemVmSet("routeLayer", new VmRouteLayer());
    TandemVmSet("GetInkSystem", new VmRouteInk());
    let route = new TandemRoute();
    route.Start(GetGameInstance());
    route.Tick(10.0);
    let minimap = new VmMinimap();
    TandemVmSet("minimap", minimap);
    route.Tick(11.0);
    TandemVmEqualStr(minimap.vmBound, "MainColors.Purple;", "bound as it came");
    TandemVmSet("GetInkSystem", null);
  }
}
