// What a guest hears of the host's scenes (docs/architecture/scene-replay.md
// §5, research presence.md §13.643): the game's own sound mutes let go of
// after our moves, and a word in the log on each line we play.
//
// The sound bank silences every voice and every effect, all at once, while
// its state `st_loading_screen` is on; only the loading screen's own end, or
// the last menu's closing, turns it off. A join goes from the pause menu
// into a loading screen of ours: one end missed and the music alone is left.

public abstract class TandemSoundMix {
  // The events the engine itself posts as its last pause ends (0x1409f79e0),
  // posted again: nothing changes when nothing was muted. Not under a menu or
  // a loading screen of ours: those mutes are meant.
  public static func Release(game: GameInstance, why: String) -> Bool {
    let boards = GameInstance.GetBlackboardSystem(game);
    let ui = IsDefined(boards) ? boards.Get(GetAllBlackboardDefs().UI_System) : null;
    let menu = IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu);
    if menu || TandemTravel.OnTrip(game) {
      return false;
    }
    TandemSoundMix.PostRelease(GameInstance.GetAudioSystem(game));
    TandemNative.Log(s"sound: loading screen's and pause's mutes let go (\(why))");
    return true;
  }

  public static func PostRelease(audio: ref<AudioSystem>) -> Void {
    audio.Play(n"ST_Loading_Screen_Off_Set_State");
    audio.Play(n"ui_menu_unmute");
    audio.Play(n"sys_sfx_and_vo_unpause");
    audio.State("st_pause", "st_pause_game_running");
    audio.State("st_menu", "st_menu_off");
  }

  // A camera of ours takes the picture and the listener with it
  // (CameraComponent.Activate, its second argument), which also puts on the
  // mix of a surveillance camera's feed: the street's sounds dulled. Ours is
  // a pair of eyes: that mix off, the listener stays.
  public static func OwnEars(audio: ref<AudioSystem>) -> Void {
    audio.State("ST_Camera_View", "Inactive");
  }

  // A line was queued on `speaker`: where it is heard from, and whether its
  // body can speak. Its end is said by OnTandemLineEnd. Diagnostic: nothing
  // here changes the sound.
  public static func Spoke(game: GameInstance, speaker: ref<GameObject>) -> Void {
    let puppet = speaker as ScriptedPuppet;
    if IsDefined(puppet) {
      puppet.m_tandemSpokeAt = EngineTime.ToFloat(GameInstance.GetSimTime(game));
    }
    let at = speaker.GetWorldPosition();
    let player = GetPlayer(game);
    let ours = IsDefined(player) ? Vector4.Distance(at, player.GetWorldPosition()) : -1.0;
    let view = -1.0;
    let cameras = GameInstance.GetCameraSystem(game);
    let frame: Transform; // assigned on every path
    if IsDefined(cameras) && cameras.GetActiveCameraWorldTransform(frame) {
      view = Vector4.Distance(at, Transform.GetPosition(frame));
    }
    let mouth = IsDefined(speaker.FindComponentByType(n"gameaudioSoundComponent"));
    let audio = GameInstance.GetAudioSystem(game);
    let clear = IsDefined(audio) && audio.VoIsPerceptible(speaker.GetEntityID());
    TandemNative.Log(s"sound: the line's speaker is \(ours) m from our V, \(view) m from the view, sound component \(mouth), voice unobstructed \(clear)");
  }
}

// When a line of ours was queued on this body (0: none waits for its end).
@addField(ScriptedPuppet)
public let m_tandemSpokeAt: Float;

// The sound engine says a line played on this body is over: the proof that it
// was played at all, and for how long (a muted line too). Said for ours only.
// job thread safe: reads and writes its own body's field alone.
@addMethod(ScriptedPuppet)
protected cb func OnTandemLineEnd(evt: ref<gameaudioeventsDialogLineEnd>) -> Bool {
  if this.m_tandemSpokeAt > 0.0 {
    let seconds = EngineTime.ToFloat(GameInstance.GetSimTime(this.GetGame())) - this.m_tandemSpokeAt;
    this.m_tandemSpokeAt = 0.0;
    TandemNative.Log(s"sound: the sound engine ended the line after \(seconds) s");
  }
  return false;
}
