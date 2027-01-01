// The sound's mutes let go of, and a line's end said
// (scripts/tandem/SoundMix.reds).

public class VmMixer extends AudioSystem {
  public let vmSaid: array<String>;

  public func Play(eventName: CName, opt entityID: EntityID, opt emitterName: CName) -> Void {
    ArrayPush(this.vmSaid, NameToString(eventName));
  }

  public func State(stateGroup: String, state: String) -> Void {
    ArrayPush(this.vmSaid, s"\(stateGroup)=\(state)");
  }
}

public class TandemVmTestSoundMix {
  public static func TestTheLoadingScreensMuteIsLetGo() -> Void {
    VmScene.Reset();
    let audio = new VmMixer();
    TandemVmSet("GetAudioSystem", audio);
    TandemVmAssert(TandemSoundMix.Release(GetGameInstance(), "a test"), "no menu, no travel: let go");
    TandemVmAssert(ArrayContains(audio.vmSaid, "ST_Loading_Screen_Off_Set_State"), "the loading screen's");
    TandemVmAssert(ArrayContains(audio.vmSaid, "sys_sfx_and_vo_unpause"), "the pause's");
  }

  public static func TestNotUnderALoadingScreenOfOurs() -> Void {
    VmScene.Reset();
    let audio = new VmMixer();
    TandemVmSet("GetAudioSystem", audio);
    let system = VmTandemSystem.Register();
    system.m_travel = new TandemTravel();
    system.m_travel.m_trip = true;
    TandemVmAssert(!TandemSoundMix.Release(GetGameInstance(), "a test"), "on a trip: its mute is meant");
    TandemVmAssert(ArraySize(audio.vmSaid) == 0, "nothing posted");
    system.m_travel.m_trip = false;
    TandemVmAssert(TandemSoundMix.Release(GetGameInstance(), "a test"), "arrived: let go");
  }

  public static func TestOurCameraIsNoSurveillanceFeed() -> Void {
    let audio = new VmMixer();
    TandemSoundMix.OwnEars(audio);
    TandemVmEqualStr(audio.vmSaid[0], "ST_Camera_View=Inactive", "the feed's mix off");
  }

  public static func TestALinesEndIsSaidOnce() -> Void {
    VmScene.Reset();
    let body = new VmNpc();
    body.m_tandemSpokeAt = 1.0;
    body.OnTandemLineEnd(new gameaudioeventsDialogLineEnd());
    TandemVmAssert(body.m_tandemSpokeAt == 0.0, "said, and no longer waited for");
  }
}

// A body here has no sound component (TandemSoundMix.Spoke asks).
public abstract class VmStubsSoundMix {
  public static func Entity_FindComponentByType(type: CName) -> ref<IComponent> {
    return null;
  }

  public static func AudioSystem_VoIsPerceptible(entityId: EntityID) -> Bool {
    return true;
  }
}
