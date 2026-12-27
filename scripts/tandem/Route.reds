// The route to a partner's mark has a colour of its own (docs/architecture/
// comms.md, decision 4). The game draws up to three routes, each a line widget
// of the minimap's and the world map's: the tracked quest's, the one the player
// tracked by hand, Delamain's. The first two are bound to one colour in the
// game's widget files (Mappin.IconColor, the quest yellow: the player's own pin
// beside a quest is no different alone), Delamain's to MainColors.Purple
// (research ui.md §13.525). While what is tracked by hand is a partner's
// waypoint, ping or marker, its line takes that purple; any other, the game's.
// The tracked quest and its line are never touched.

public class TandemRoute {
  private let m_game: GameInstance;
  private let m_minimap: wref<MinimapContainerController>;
  // The minimap's line as we last bound it: a partner's.
  private let m_theirs: Bool;
  private let m_lastLook: Float;

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
  }

  // Twice a second. The minimap's controller is looked for only while there is
  // something to bind, and again when the HUD was built anew.
  public func Tick(now: Float) -> Void {
    if now - this.m_lastLook < 0.5 && now >= this.m_lastLook {
      return;
    }
    this.m_lastLook = now;
    this.Show(TandemRoute.IsTheirs(this.m_game));
  }

  public func Stop() -> Void {
    this.Show(false);
  }

  private func Show(theirs: Bool) -> Void {
    if theirs && !IsDefined(this.m_minimap) {
      this.m_minimap = TandemRoute.Minimap();
      this.m_theirs = false;
    }
    if Equals(theirs, this.m_theirs) || !IsDefined(this.m_minimap) {
      return;
    }
    let bound = this.m_minimap.TandemRouteTheirs(theirs);
    this.m_theirs = theirs;
    TandemNative.Log(s"route: the minimap's line of what is tracked by hand is \(theirs ? "a partner's colour" : "the game's again") (\(bound ? "bound" : "not bound: no such line, or no such colour"))");
  }

  // What is tracked by hand is a mark of a partner's.
  public static func IsTheirs(game: GameInstance) -> Bool {
    let mappins = GameInstance.GetMappinSystem(game);
    if !IsDefined(mappins) {
      return false;
    }
    let id = mappins.GetManuallyTrackedMappinID();
    if id.value == 0ul {
      return false;
    }
    let mappin = mappins.GetMappin(id);
    return IsDefined(mappin) && TandemMarkers.IsTandem(mappin.GetVariant());
  }

  public static func Colour(theirs: Bool) -> CName {
    return theirs ? n"MainColors.Purple" : n"Mappin.IconColor";
  }

  private static func Minimap() -> ref<MinimapContainerController> {
    let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
    if IsDefined(layer) {
      for controller in layer.GetGameControllers() {
        let minimap = controller as MinimapContainerController;
        if IsDefined(minimap) {
          return minimap;
        }
      }
    }
    return null;
  }
}

// The line of what the player tracked by hand (Codeware names the game's own
// reference to it), bound as the widget file binds it.
@addMethod(MappinsContainerController)
public func TandemRouteTheirs(theirs: Bool) -> Bool {
  let line = this.gpsPlayerTrackedPathWidget.widget;
  return IsDefined(line) && line.BindProperty(n"tintColor", TandemRoute.Colour(theirs));
}

// The world map, at the pick that tracks or lets go (as it opens:
// RefreshInputHints, Travel.reds).
@wrapMethod(WorldMapMenuGameController)
private final func TryTrackQuestOrSetWaypoint() -> Void {
  wrappedMethod();
  this.TandemRouteOnMap();
}

// Out of a session no mark is a partner's: the map is the game's.
@addMethod(WorldMapMenuGameController)
public final func TandemRouteOnMap() -> Void {
  if TandemNative.IsStarted() {
    this.TandemRouteTheirs(TandemRoute.IsTheirs(this.GetOwner().GetGame()));
  }
}
