// (test) What a player lives through, in one line, for the judge of the story
// tour (tools/story-judge.py; docs/architecture/testing.md, "The story tour").
// Solo or in a session; `felt` only reads.
//
//   test story felt       our V's moment as its player has it: "black B eyes E
//                         cam X Y Z yaw P pitch Q move M weapons W phone F
//                         look L seen S health H wanted N worn A,B" (black:
//                         our own curtain is down; eyes: through the host's;
//                         cam: the picture's camera; move, weapons, phone,
//                         look: nothing on our V keeps it from them; seen: not
//                         invisible; worn: every status effect on it, by name)
//   test story clear [M]  who fights our V within M (40) is killed by it: a
//                         fight on the way to the next scene, over
public class TandemTourTest {
  public static func Command(game: GameInstance, command: String) -> Bool {
    let felt = Equals(command, "test story felt");
    if !felt && !StrBeginsWith(command, "test story clear") || NotEquals(TandemNative.Setting("test"), "on") {
      return false;
    }
    let player = GetPlayer(game);
    if !IsDefined(player) {
      TandemNative.Log("test story felt: no V");
    } else if felt {
      TandemNative.Log(s"test story felt: \(TandemTourTest.Felt(game, player))");
    } else {
      let far = StrAfterFirst(command, "test story clear ");
      TandemNative.Log(s"test story clear: \(TandemTourTest.Clear(player, StrLen(far) > 0 ? StringToFloat(far) : 40.0)) killed");
    }
    return true;
  }

  private static func Free(player: ref<PlayerPuppet>, tag: CName) -> Bool {
    return !StatusEffectSystem.ObjectHasStatusEffectWithTag(player, tag);
  }

  private static func Felt(game: GameInstance, player: ref<PlayerPuppet>) -> String {
    let story = TandemStorySystem.Get(game);
    let curtain = IsDefined(story) ? story.Curtain() : null;
    let eyes = IsDefined(story) ? story.Spectate() : null;
    let black = IsDefined(curtain) && curtain.Closing();
    let view: Transform; // assigned on every path
    let known = GameInstance.GetCameraSystem(game).GetActiveCameraWorldTransform(view);
    let at = known ? Transform.GetPosition(view) : player.GetWorldPosition();
    let angles = known ? Quaternion.ToEulerAngles(Transform.GetOrientation(view)) : TandemYawAngles(player.GetWorldYaw());
    let line = s"black \(black) eyes \(IsDefined(eyes) && eyes.Watching())";
    line += s" cam \(FloatToStringPrec(at.X, 2)) \(FloatToStringPrec(at.Y, 2)) \(FloatToStringPrec(at.Z, 2)) yaw \(FloatToStringPrec(angles.Yaw, 1)) pitch \(FloatToStringPrec(angles.Pitch, 1))";
    line += s" move \(TandemTourTest.Free(player, n"NoMovement")) weapons \(TandemTourTest.Free(player, n"NoCombat") && TandemTourTest.Free(player, n"NoWeapons"))";
    line += s" phone \(TandemTourTest.Free(player, n"NoPhone") && TandemTourTest.Free(player, n"PhoneInterrupted")) look \(TandemTourTest.Free(player, n"NoCameraControl"))";
    line += s" seen \(!player.IsInvisible())";
    let health = GameInstance.GetStatPoolsSystem(game).GetStatPoolValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatPoolType.Health, true);
    line += s" health \(FloatToStringPrec(health, 0)) wanted \(EnumInt(player.GetPreventionSystem().GetHeatStage()))";
    let worn = "";
    for effect in StatusEffectHelper.GetAppliedEffects(player) {
      let record: wref<StatusEffect_Record> = null;
      if IsDefined(effect) {
        record = effect.GetRecord();
      }
      if IsDefined(record) {
        worn += s"\(StrLen(worn) > 0 ? "," : "")\(TandemNames.Of(record.GetID()))";
      }
    }
    return line + s" worn \(StrLen(worn) > 0 ? worn : "none")";
  }

  private static func Clear(player: ref<PlayerPuppet>, far: Float) -> Int32 {
    let killed = 0;
    for npc in player.GetNPCsAroundObject(far) {
      let puppet = npc as NPCPuppet;
      if IsDefined(puppet) && ScriptedPuppet.IsAlive(puppet) && NPCPuppet.IsInCombat(puppet) && Equals(GameObject.GetAttitudeTowards(puppet, player), EAIAttitude.AIA_Hostile) {
        puppet.Kill(player, false, false);
        killed += 1;
      }
    }
    return killed;
  }
}
