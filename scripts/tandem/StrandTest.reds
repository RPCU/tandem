// (test) A guest left where its own story has not opened (story.md,
// "Stranded at the leave"; scenario strand-dogtown), through tools/game.sh
// cmd test query:
//
//   test query strand dogtown   our V into Dogtown at a fast-travel point
//                               of its (TeleportToNode at the point's
//                               marker, behind the fast travel's loading
//                               screen): the point's record number; none:
//                               no Dogtown point known to our game
//   test query strand where     "watson B dogtown B": the district our V
//                               stands in (StoryWorld.OurGates' bits)
//
// Nothing here is saved (a test game never saves).

@addMethod(FastTravelPointData)
public final func TandemMarker() -> NodeRef {
  return this.markerRef;
}

public abstract class TandemStrandTest {
  public static func Command(game: GameInstance, command: String) -> Void {
    let asked = StrAfterFirst(command, "test query ");
    let value = "none";
    let player = GetPlayer(game);
    let story = TandemStorySystem.Get(game);
    if IsDefined(player) && Equals(asked, "strand dogtown") {
      value = TandemStrandTest.IntoDogtown(game, player);
    } else if IsDefined(player) && IsDefined(story) && Equals(asked, "strand where") {
      let world = story.World();
      let flags = IsDefined(world) ? world.OurGates() : 0;
      value = s"watson \((flags & 4) != 0) dogtown \((flags & 8) != 0)";
    }
    TandemNative.Log(s"test query: \(asked) = \(value)");
  }

  private static func IntoDogtown(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let travel = GameInstance.GetScriptableSystemsContainer(game).Get(n"FastTravelSystem") as FastTravelSystem;
    if !IsDefined(travel) {
      return "none";
    }
    let points = travel.GetFastTravelPoints();
    for known in points {
      if IsDefined(known) {
        let record = TweakDBInterface.GetFastTravelPointRecord(known.GetPointRecord());
        if IsDefined(record) && TandemTravel.InDistrict(record.District(), gamedataDistrict.Dogtown) {
          let next = new inkSetNextLoadingScreenEvent();
          next.SetNextLoadingScreenType(inkLoadingScreenType.FastTravel);
          GameInstance.GetUISystem(game).QueueEvent(next);
          GameInstance.GetTeleportationFacility(game).TeleportToNode(player, known.TandemMarker());
          GameInstance.GetUISystem(game).NotifyFastTravelStart();
          return s"\(TDBID.ToNumber(known.GetPointRecord()))";
        }
      }
    }
    return "none";
  }
}
