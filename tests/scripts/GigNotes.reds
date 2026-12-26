// A guest's gig under way as the host comes near: what each is told, once an
// approach (GigNotes.reds), and what the guest's game says to the host's.

public abstract class VmStubsGigNotes {
  // own::GigNearOf (tests/owncontent_test.cpp): 250 m in, 300 m out.
  public static func TandemStory_OwnGigNear(said: Bool, metres: Float) -> Int32 {
    if !said && metres >= 0.0 && metres <= 250.0 {
      return 1;
    }
    return said && metres > 300.0 ? 2 : 0;
  }

  public static func TandemStory_SendOwnGig(questHash: Uint32, goesOn: Bool) -> Void {
    TandemVmSetStr("gig sent", TandemVmGetStr("gig sent") + s"\(questHash)\(goesOn ? "+" : "") ");
  }

  public static func TandemStory_PartnerGig(player: Uint32) -> Uint32 {
    return player == 2u ? 7u : 0u;
  }

  public static func TandemStory_PartnerGigGoesOn(player: Uint32) -> Bool {
    return TandemVmGetInt("partner goes on") == 1;
  }
}

public class VmGigStory extends TandemStorySystem {
  public let vmMetres: Float;

  public func HostPlayer() -> Uint32 {
    return 1u;
  }

  public func DistanceToHost() -> Float {
    return this.vmMetres;
  }

  public func DistanceTo(player: Uint32) -> Float {
    return this.vmMetres;
  }
}

@replaceMethod(TandemGigNotes)
private func Say(key: String, partner: Uint32, questHash: Uint32) -> Void {
  TandemVmSetStr("gig said", TandemVmGetStr("gig said") + s"\(key) \(partner) \(questHash); ");
}

public class TandemVmTestGigNotes {
  private static func Story(metres: Float) -> ref<VmGigStory> {
    VmScene.Reset();
    TandemVmSetStr("gig said", "");
    TandemVmSetStr("gig sent", "");
    TandemVmSetInt("partner goes on", 0);
    let story = new VmGigStory();
    story.vmMetres = metres;
    return story;
  }

  // The guest: told before the games link, once an approach; the host's
  // game told as it changes only.
  public static func TestTheGuestIsToldBeforeItStops() -> Void {
    let story = TandemVmTestGigNotes.Story(480.0);
    let notes = TandemGigNotes.New(story);
    notes.Ours(0u, false);
    notes.Ours(7u, false);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "", "far: nothing");
    story.vmMetres = 240.0;
    notes.Ours(7u, false);
    story.vmMetres = 29.0;
    notes.Ours(7u, false);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "Gig-OursWaits 1 7; ", "near: once");
    TandemVmEqualStr(TandemVmGetStr("gig sent"), "0 7 ", "the host's game told of each change");
    story.vmMetres = 480.0;
    notes.Ours(7u, false);
    story.vmMetres = 200.0;
    notes.Ours(7u, true);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "Gig-OursWaits 1 7; Gig-OursGoesOn 1 7; ", "the next approach");
    TandemVmEqualStr(TandemVmGetStr("gig sent"), "0 7 7+ ", "one the host has done");
  }

  // The host: each guest with a gig under way, by name.
  public static func TestTheHostIsToldToo() -> Void {
    let story = TandemVmTestGigNotes.Story(480.0);
    let notes = TandemGigNotes.New(story);
    let others = [2u, 3u];
    notes.HostTick(1.0, others);
    story.vmMetres = 220.0;
    notes.HostTick(1.2, others);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "", "asked twice a second");
    notes.HostTick(1.6, others);
    notes.HostTick(2.2, others);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "Gig-TheirsWaits 2 7; ", "the one in a gig, once");
    story.vmMetres = 400.0;
    notes.HostTick(3.0, others);
    story.vmMetres = 100.0;
    TandemVmSetInt("partner goes on", 1);
    notes.HostTick(4.0, others);
    TandemVmEqualStr(TandemVmGetStr("gig said"), "Gig-TheirsWaits 2 7; Gig-TheirsGoesOn 2 7; ", "one we have done: join in");
  }
}
