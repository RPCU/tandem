// (test) A guest left where its own story has not opened (story.md,
// "Stranded at the leave"; scenario strand-dogtown), through tools/game.sh
// cmd test query:
//
//   test query strand dogtown [X Y Z]   our V into Dogtown at a
//                               fast-travel point of its (TeleportToNode at
//                               the point's marker, behind the fast travel's
//                               loading screen): the point's record number;
//                               none known to our game (a save that has not
//                               been there, 2026-11-29): at X Y Z, the same
//                               way ("at X Y Z"); none: neither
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
    if IsDefined(player) && (Equals(asked, "strand dogtown") || StrBeginsWith(asked, "strand dogtown ")) {
      value = TandemStrandTest.IntoDogtown(game, player);
      let words = StrSplit(asked, " ");
      if Equals(value, "none") && ArraySize(words) >= 5 {
        let at = Vector4(StringToFloat(words[2]), StringToFloat(words[3]), StringToFloat(words[4]), 1.0);
        TandemStrandTest.LoadingScreen(game);
        let orientation = player.GetWorldOrientation();
        GameInstance.GetTeleportationFacility(game).Teleport(player, at, Quaternion.ToEulerAngles(orientation));
        TandemLanding.Guard(game, at, "a test's strand", true, 0u);
        GameInstance.GetUISystem(game).NotifyFastTravelStart();
        value = s"at \(words[2]) \(words[3]) \(words[4])";
      }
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
          TandemStrandTest.LoadingScreen(game);
          GameInstance.GetTeleportationFacility(game).TeleportToNode(player, known.TandemMarker());
          GameInstance.GetUISystem(game).NotifyFastTravelStart();
          return s"\(TDBID.ToNumber(known.GetPointRecord()))";
        }
      }
    }
    return "none";
  }

  // The next loading screen is the fast travel's.
  private static func LoadingScreen(game: GameInstance) -> Void {
    let next = new inkSetNextLoadingScreenEvent();
    next.SetNextLoadingScreenType(inkLoadingScreenType.FastTravel);
    GameInstance.GetUISystem(game).QueueEvent(next);
  }
}
