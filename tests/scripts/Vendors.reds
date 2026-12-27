// scripts/tandem/Vendors.reds outside the game: whether what holds our V
// beside a vendor is a conversation, whose choices own the trade key.

public abstract class VmStubsVendors {
  // vendors::Talks.
  public static func TandemProgress_VendorTalks(hub: Bool, tier: Int32, hadHub: Bool, withheld: Bool, quiet: Float) -> Bool {
    return hub || tier >= 2 && quiet < (withheld && !hadHub ? 10.0 : 55.0);
  }
}

@addMethod(TandemVendors)
public func VmTalks(now: Float) -> Bool {
  this.m_game = GetGameInstance();
  this.m_now = now;
  return this.Talks(GetPlayer(GetGameInstance()), 7u);
}

@replaceMethod(TandemVendors)
private func Withheld(npc: Uint32) -> Bool {
  return TandemVmGetInt("talk withheld") == 1;
}

public class TandemVmTestVendors {
  private static func Hubs(up: Bool) -> Void {
    let hubs: DialogChoiceHubs;
    if up {
      let hub: ListChoiceHubData;
      ArrayPush(hubs.choiceHubs, hub);
    }
    let defs = GetAllBlackboardDefs().UIInteractions;
    GameInstance.GetBlackboardSystem(GetGameInstance()).Get(defs).SetVariant(defs.DialogChoiceHubs, ToVariant(hubs), true);
  }

  private static func Scene() -> ref<TandemVendors> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmTestVendors.Hubs(false);
    return new TandemVendors();
  }

  // Beside the host at Viktor's: his dialogue is the host's, a quest's scene
  // holds our V at tier 2 and offers a guest nothing (vendor-guest 2026-12-27
  // 22:19, no hub for 35 s): the shop is shut to it for 10 s, not for good.
  public static func TestASceneThatOffersNothingLetsTheShopBe() -> Void {
    let vendors = TandemVmTestVendors.Scene();
    TandemVmSetInt("talk withheld", 1);
    TandemVmSetInt("our tier", 1);
    TandemVmAssert(!vendors.VmTalks(1.0), "nothing holds our V");
    TandemVmSetInt("our tier", 2);
    TandemVmAssert(vendors.VmTalks(20.0), "a scene took our V: its choices may come");
    TandemVmAssert(vendors.VmTalks(28.0), "8 s on, still");
    TandemVmAssert(!vendors.VmTalks(30.5), "none came: the vendor's prompt");
    TandemVmAssert(!vendors.VmTalks(60.0), "and it stays");
    TandemVmTestVendors.Hubs(true);
    TandemVmAssert(vendors.VmTalks(61.0), "choices after all: the key is theirs");
    TandemVmSetInt("talk withheld", 0);
    TandemVmSetInt("our tier", 0);
  }

  // A dialogue of the vendor's own that our game does play for us: long lines
  // before its first choice (Coach Fred's, 17 s; a glam doctor's, 42).
  public static func TestItsOwnTalkIsWaitedFor() -> Void {
    let vendors = TandemVmTestVendors.Scene();
    TandemVmSetInt("our tier", 2);
    TandemVmAssert(vendors.VmTalks(1.0), "begun");
    TandemVmAssert(vendors.VmTalks(43.0), "42 s of lines");
    TandemVmAssert(!vendors.VmTalks(57.0), "no choice ever came");
    TandemVmSetInt("our tier", 0);
  }

  // Viktor's own dialogue (single player's): his choices, his lines between.
  public static func TestAConversationKeepsTheKeyThroughItsLines() -> Void {
    let vendors = TandemVmTestVendors.Scene();
    TandemVmSetInt("our tier", 2);
    TandemVmAssert(vendors.VmTalks(1.0), "begun");
    TandemVmTestVendors.Hubs(true);
    TandemVmAssert(vendors.VmTalks(8.0), "his choices up");
    TandemVmTestVendors.Hubs(false);
    TandemVmAssert(vendors.VmTalks(60.0), "52 s of lines");
    TandemVmAssert(!vendors.VmTalks(64.0), "over, our V still held");
    // Walked out, and held again: a new hold, its choices to come.
    TandemVmSetInt("our tier", 1);
    TandemVmAssert(!vendors.VmTalks(65.0), "let go");
    TandemVmSetInt("our tier", 2);
    TandemVmAssert(vendors.VmTalks(66.0), "held anew");
    TandemVmAssert(!vendors.VmTalks(122.0), "with no choice this time");
    TandemVmSetInt("our tier", 0);
  }
}
