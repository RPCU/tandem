// (test) A vanilla scene started outside its quest, by the scene system's own
// entry (plugin/src/engine/scenetest.cpp; docs/research/engine/story.md
// §13.180, in-game tests 1-3). tandem.ini scene_test = on; solo or in a
// session. Commands (tools/game.sh cmd …), from Scenes.reds:
//   story scene play PATH [ENTRY]   create under a new owner of ours, prepare, start;
//                                   refused while it plays already (the game's own
//                                   play: two plays' choices join in one hub)
//   story scene play again          the same resource and owner: must be refused
//   story scene play stop           the end request for our last play (a shop's
//                                   screen closed first; its clock pauses given back)
//   story scene play state          our V and each actor cast since the play: in a scene?
//   story scene play info PATH      the resource's entry points, actors, plans
//   story scene play cast on|off    the actor dispatcher and bind, logged
//   story scene play hand HASH      the next actor found is that entity instead (0: none)
//   story scene play fact NAME      a quest fact and the quest freeze's counts

public abstract class TandemSceneTest {
  public static func Command(game: GameInstance, command: String) -> Void {
    let args = StrAfterFirst(command, "story scene play ");
    if Equals(args, "stop") {
      // A shop's screen the scene opened (Viktor's ripperdoc), closed first
      // as the player closes it: its stop of the world (VendorStash 0) is
      // given back only by its own close. Left up, the stop and a teleport
      // took it from view without that close, and the guest's world stood
      // still for minutes (pair-listen-guest 2026-12-22; time.md §13.442).
      let vendors = TandemVendors.Of(game);
      if IsDefined(vendors) && vendors.CloseScreen() {
        TandemNative.Log("scene play: its shop's screen closed first, as the player closes it");
      }
      TandemNative.Log(TandemStory.SceneStop());
    } else if Equals(args, "again") {
      TandemNative.Log(TandemStory.ScenePlay("", "", true));
    } else if Equals(args, "state") {
      TandemSceneTest.State(game);
    } else if StrBeginsWith(args, "info ") {
      TandemNative.Log(TandemStory.SceneInfo(StrAfterFirst(args, "info ")));
    } else if Equals(args, "cast on") || Equals(args, "cast off") {
      TandemNative.Log(TandemStory.SceneCast(Equals(args, "cast on")));
    } else if StrBeginsWith(args, "hand ") {
      TandemNative.Log(TandemStory.SceneHand(StringToUint64(StrAfterFirst(args, "hand "))));
    } else if StrBeginsWith(args, "fact ") {
      let name = StrAfterFirst(args, "fact ");
      let value = GameInstance.GetQuestsSystem(game).GetFactStr(name);
      TandemNative.Log(s"scene play: fact \(name) = \(value); \(TandemStory.FreezeReport())");
    } else if StrLen(args) > 0 {
      let path = args;
      let entry = "";
      if StrContains(args, " ") {
        path = StrBeforeFirst(args, " ");
        entry = StrAfterFirst(args, " ");
      }
      TandemNative.Log(TandemStory.ScenePlay(path, entry, false));
    } else {
      TandemNative.Log("scene play: story scene play PATH [ENTRY] | again | stop | state | info PATH | cast on|off | hand HASH | fact NAME");
    }
  }

  private static func State(game: GameInstance) -> Void {
    let scenes = GameInstance.GetSceneSystem(game).GetScriptInterface();
    let player = GetPlayer(game);
    if !IsDefined(scenes) || !IsDefined(player) {
      TandemNative.Log("scene play: state: no scene system or no V");
      return;
    }
    let line = s"scene play: state: our V \(scenes.IsEntityInScene(player.GetEntityID()) ? "in a scene" : "in none")";
    let cast = TandemStory.SceneCastEntities();
    let count = ArraySize(cast);
    let system = TandemSystem.Of(game);
    let npcs = IsDefined(system) ? system.Npcs() : null;
    let at = player.GetWorldPosition();
    let i = 0;
    while i < count {
      let id = EntityID.FromHash(cast[i]);
      let entity = GameInstance.FindEntityByID(game, id);
      line += s"; actor \(cast[i]) \(IsDefined(entity) ? "here" : "gone") \(scenes.IsEntityInScene(id) ? "in a scene" : "in none")";
      // Where it stands and which NPC of ours it is (listen-in casts those near our V).
      if IsDefined(entity) && NotEquals(id, player.GetEntityID()) {
        line += s" \(Vector4.Distance(entity.GetWorldPosition(), at)) m, npc \(IsDefined(npcs) ? npcs.NpcOfEntity(id) : 0u)";
      }
      i += 1;
    }
    TandemNative.Log(s"\(line); \(count) cast");
  }
}
