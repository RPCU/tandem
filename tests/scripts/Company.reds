// scripts/tandem/Company.reds outside the game: our V unseen for as long as
// the host is at peace, whatever the game does to it meanwhile, and shown again
// once. (When it is: core's story::Company, tests/company_test.cpp.)

public abstract class VmStubsCompany {
  public static func TandemStory_CompanyClear() -> Void {}
}

// (No HUD layer in the VM.)
@replaceMethod(TandemStoryCard)
private static func Window() -> wref<inkVirtualWindow> {
  return null;
}

@addMethod(TandemCompany)
public func VmTestUnseen(on: Bool) -> Void {
  this.Unseen(GetPlayer(this.m_game), on);
}

@addMethod(TandemStorySystem)
public func VmTestSpectate(spectate: ref<TandemSpectate>) -> Void {
  this.m_spectate = spectate;
}

public class TandemVmTestCompany {
  public static func TestUnseenAgainWhenTheGameShowsIt() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let story = new TandemStorySystem();
    story.VmTestSpectate(new TandemSpectate());
    let company = new TandemCompany();
    company.Start(GetGameInstance(), story);
    company.VmTestUnseen(true);
    TandemVmAssert(player.vmInvisible, "unseen");
    // The grace after a load is over, or an optical camo of its own.
    player.SetInvisible(false);
    company.VmTestUnseen(true);
    TandemVmAssert(player.vmInvisible, "shown by the game: unseen again");
    company.VmTestUnseen(false);
    TandemVmAssert(!player.vmInvisible, "seen again");
    // Its own camo, the host at war: none of ours to end.
    player.SetInvisible(true);
    company.VmTestUnseen(false);
    TandemVmAssert(player.vmInvisible, "its own stays");
  }

  public static func TestTheLeaveShowsOurV() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let story = new TandemStorySystem();
    story.VmTestSpectate(new TandemSpectate());
    let company = new TandemCompany();
    company.Start(GetGameInstance(), story);
    company.VmTestUnseen(true);
    company.Leave();
    TandemVmAssert(!player.vmInvisible, "the session over: seen");
  }
}
