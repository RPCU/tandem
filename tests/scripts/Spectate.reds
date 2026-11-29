// scripts/tandem/Spectate.reds outside the game: the session's end takes
// everything of spectating back, the offer of the host's eyes too.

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
  this.m_chosen = true;
}

@addMethod(TandemSpectate)
public func VmTestState() -> String {
  return s"offered \(this.m_offered) listening \(this.m_listening) chosen \(this.m_chosen) watching \(this.m_watching)";
}

public class TandemVmTestSpectate {
  // Offered in a conversation we share, then the session ends (or the host
  // vanishes): the hint and the Choice1 listener go with it.
  public static func TestLeaveTakesTheOfferBack() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    spectate.VmTestOffered(player);
    TandemVmEqualStr(TandemVmGetStr("log"), "spectate: watch offer shown (the host's eyes)", "offered");
    TandemVmEqualStr(spectate.VmTestState(), "offered true listening true chosen true watching false", "up");
    spectate.Leave();
    TandemVmEqualInt(TandemVmGetInt("spectateLifted"), 1, "the holds lifted");
    TandemVmEqualStr(spectate.VmTestState(), "offered false listening false chosen false watching false", "the offer taken back");
  }
}
