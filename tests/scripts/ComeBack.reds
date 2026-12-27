// A guest whose line is lost waits for it where it stands (session.md, "Coming
// back by itself"), on the plugin's own code (Bench.reds): no load, its V's
// record in force, its own story frozen, nothing saved; back by itself, or
// home once the wait is over.

public class TandemVmTestRealComeBack {
  // (A test game: its disk is its own world, so the host's applies.)
  private static func Host() -> Uint32 {
    TandemBench.Setting("saves", "off");
    let host = TandemBench.Partner("Pana", true);
    TandemBench.PartnerAt(host, new Vector4(10.0, 0.0, 0.0, 1.0), 0.0, new Vector4(0.0, 0.0, 0.0, 0.0));
    return host;
  }

  // In the host's world, its record in force.
  private static func In(why: String) -> Void {
    TandemVmAssert(TandemNative.You() != 0u, why + ": in the session");
    TandemVmAssert(!TandemNative.Waiting(), why + ": not waiting");
    TandemVmAssert(TandemWorldOverlay.Overlay(), why + ": in the host's world");
    TandemVmAssert(TandemStory.Frozen(), why + ": our own story frozen");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 1, why + ": the leave steps in a session");
    TandemVmTestRealComeBack.Free(why);
  }

  // Nothing of the wait stays on our V.
  private static func Free(why: String) -> Void {
    TandemVmAssert(!TandemStory.RestrictOurs(t"BaseStatusEffect.Invulnerable"), why + ": not kept safe any more");
    TandemVmAssert(!TandemStory.RestrictOurs(t"GameplayRestriction.NoWorldInteractions"), why + ": its hands free");
    TandemVmAssert(!TandemStory.RestrictOurs(t"GameplayRestriction.NoCombat"), why + ": its weapons free");
  }

  private static func Waits(system: ref<TandemSystem>, why: String) -> Void {
    TandemVmAssert(TandemNative.You() == 0u, why + ": out of the session");
    TandemVmAssert(TandemNative.Waiting(), why + ": waiting");
    TandemVmAssert(TandemWorldOverlay.Overlay(), why + ": the host's world still, our record in force");
    TandemVmAssert(TandemStory.Frozen(), why + ": our own story frozen still");
    TandemVmAssert(system.IsSavingLocked(), why + ": nothing saved");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 1, why + ": no way home taken");
    TandemVmAssert(TandemStory.RestrictOurs(t"BaseStatusEffect.Invulnerable"), why + ": our V safe");
    TandemVmAssert(TandemStory.RestrictOurs(t"GameplayRestriction.NoWorldInteractions"), why + ": nothing taken or started alone");
  }

  // Lost twice, for 6 s and for 40 s: in the session again each time.
  public static func TestALostLineComesBack() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemVmTestRealComeBack.In("joined");
    let round = 0;
    while round < 2 {
      TandemBench.PartnerLeaves(host, false);
      VmBench.Seconds(round == 0 ? 6.0 : 40.0);
      TandemVmTestRealComeBack.Waits(system, s"round \(round)");
      host = TandemVmTestRealComeBack.Host();
      VmBench.Seconds(12.0);
      TandemVmTestRealComeBack.In(s"round \(round), back");
      round += 1;
    }
  }

  // Nobody comes: home after two minutes, not before.
  public static func TestTheWaitEnds() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemBench.PartnerLeaves(host, false);
    VmBench.Seconds(110.0);
    TandemVmTestRealComeBack.Waits(system, "110 s");
    VmBench.Seconds(15.0);
    TandemVmAssert(!TandemNative.Waiting(), "the wait over");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 5, "our own save loading");
    TandemVmTestRealComeBack.Free("home");
  }

  // The host says goodbye: home at once, as ever.
  public static func TestAGoodbyeIsNotWaitedFor() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemBench.PartnerLeaves(host, true);
    VmBench.Seconds(3.0);
    TandemVmAssert(!TandemNative.Waiting(), "not waited for");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 5, "our own save loading");
    TandemVmTestRealComeBack.Free("home");
  }

  // The player leaves during the wait: home at once.
  public static func TestLeftWhileWaiting() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemBench.PartnerLeaves(host, false);
    VmBench.Seconds(5.0);
    TandemVmTestRealComeBack.Waits(system, "5 s");
    VmCommand.Give("coop leave");
    VmBench.Seconds(3.0);
    TandemVmAssert(!TandemNative.Waiting(), "the wait over");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 5, "our own save loading");
    TandemVmTestRealComeBack.Free("home");
  }

  // host_world off: our own world is home at once. No wait, the player's own
  // Save is the game's (taken for a guest's, nothing made it), and the join
  // tries on as ever.
  public static func TestInOurOwnWorldNothingWaits() -> Void {
    TandemBench.Setting("host_world", "off");
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemVmAssert(TandemNative.You() != 0u && !TandemWorldOverlay.Overlay(), "in the session, in our own world");
    TandemVmAssert(TandemProgress.AskSave(), "a guest's save in the session");
    TandemProgress.TakeSave();
    TandemBench.PartnerLeaves(host, false);
    VmBench.Seconds(6.0);
    TandemVmAssert(TandemNative.You() == 0u && !TandemNative.Waiting(), "out, not waiting");
    TandemVmAssert(!TandemProgress.AskSave(), "the player's Save is the game's");
    TandemVmTestRealComeBack.Free("our own world");
    host = TandemVmTestRealComeBack.Host();
    VmBench.Seconds(15.0);
    TandemVmAssert(TandemNative.You() != 0u, "in the session again");
    TandemVmAssert(IsDefined(system), "one system");
  }

  // A gig of ours the host has done goes on beside it: it said so before the
  // line went, and says so again, with its hold of the region, once back.
  public static func TestOurGigIsSaidAgain() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    VmCommand.Give("story own gig theirs");
    VmBench.Seconds(3.0);
    let you = TandemNative.You();
    TandemVmEqualInt(Cast<Int32>(TandemBench.PartnerGigOf(host, you)), 1, "the host knows of our gig");
    TandemVmAssert(TandemBench.PartnerHolds(host, you), "and leaves us its region");
    TandemBench.PartnerLeaves(host, false);
    VmBench.Seconds(8.0);
    host = TandemVmTestRealComeBack.Host();
    VmBench.Seconds(12.0);
    TandemVmTestRealComeBack.In("back");
    you = TandemNative.You();
    TandemVmEqualInt(Cast<Int32>(TandemBench.PartnerGigOf(host, you)), 1, "back: the host knows of our gig again");
    TandemVmAssert(TandemBench.PartnerHolds(host, you), "back: and leaves us its region again");
  }

  // The player hosts while it waits: the wait is over, our own save loads first,
  // and we host in that world, never in the host's.
  public static func TestWeHostWhileWaiting() -> Void {
    let host = TandemVmTestRealComeBack.Host();
    let system = VmBench.Start(2, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(12.0);
    TandemBench.PartnerLeaves(host, false);
    VmBench.Seconds(6.0);
    TandemVmTestRealComeBack.Waits(system, "6 s");
    VmCommand.Give("coop host");
    VmBench.Seconds(2.0);
    TandemVmAssert(!TandemNative.Waiting(), "the wait over");
    TandemVmEqualInt(TandemProgress.LeaveStep(), 5, "our own save loading");
    TandemVmAssert(TandemNative.You() == 0u, "no session in the host's world");
    VmBench.Load(new Vector4(0.0, 0.0, 0.0, 1.0));
    VmBench.Seconds(6.0);
    TandemVmAssert(TandemNative.IsHost() && TandemNative.You() == 1u, "we host, in our own world");
    TandemVmAssert(!TandemWorldOverlay.TripHome(), "nothing of the host's left to go home from");
    TandemVmTestRealComeBack.Free("hosting");
  }
}
