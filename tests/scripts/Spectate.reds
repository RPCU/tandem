// scripts/tandem/Spectate.reds outside the game: the session's end takes
// everything of spectating back, the offer of the host's eyes too. (The
// player's choice of the host's eyes is the posture's, core story::Posture:
// its Lift forgets it, tests/posture_test.cpp.)

public abstract class VmStubsSpectate {
  public static func TandemStory_SpectateLift() -> Void {
    TandemVmSetInt("spectateLifted", TandemVmGetInt("spectateLifted") + 1);
  }

  public static func TandemStory_SpectateViewWanted(wanted: Bool) -> Void {
    TandemVmSetStr("viewWanted", s"\(wanted)");
  }
}

@addMethod(TandemSpectate)
public func VmTestOffered(player: ref<PlayerPuppet>) -> Void {
  this.m_offered = false;
  this.Offer(player, true);
}

@addMethod(TandemSpectate)
public func VmTestState() -> String {
  return s"offered \(this.m_offered) listening \(this.m_listening) watching \(this.m_watching)";
}

public class TandemVmTestSpectate {
  // Offered in a conversation we share, then the session ends (or the host
  // vanishes): the hint and the offer's key go with it (the phone key,
  // registered and dropped with the offer itself; `listening` is "Stop
  // watching"'s Choice1, up only while we watch).
  public static func TestLeaveTakesTheOfferBack() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    spectate.VmTestOffered(player);
    TandemVmEqualStr(TandemVmGetStr("log"), "spectate: watch offer shown (the host's eyes)", "offered");
    TandemVmEqualStr(spectate.VmTestState(), "offered true listening false watching false", "up");
    spectate.Leave();
    TandemVmEqualInt(TandemVmGetInt("spectateLifted"), 1, "the holds lifted");
    TandemVmEqualStr(spectate.VmTestState(), "offered false listening false watching false", "the offer taken back");
  }
}
