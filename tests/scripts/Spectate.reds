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

// Watching since now, its keys listened to (Begin).
@addMethod(TandemSpectate)
public func VmTestWatches() -> Void {
  this.m_watching = true;
  this.m_leaveSince = TandemClock.Real(this.m_game);
}

@addMethod(TandemSpectate)
public func VmTestKey(key: CName, kind: gameinputActionType) -> Void {
  let consumer: ListenerActionConsumer;
  this.OnAction(TandemVmAction(key, kind, 1.0), consumer);
}

@addMethod(TandemSpectate)
public func VmTestAsked() -> String {
  return s"\(this.m_leaveAsked)";
}

@addMethod(TandemSpectate)
public func VmTestAsk(player: ref<PlayerPuppet>, change: Int32, why: Int32, now: Float) -> Void {
  this.Asks(player, change, why, now);
}

@addMethod(TandemSpectate)
public func VmTestLooks() -> String {
  return s"asking \(this.m_asking) watching \(this.m_watching)";
}

// With the host in its quest (Company.reds), as the test says.
@wrapMethod(TandemSpectate)
private func InCompany() -> Bool {
  return TandemVmGetInt("apart from the host") == 0;
}

@addMethod(TandemSpectate)
public func VmTestLeft() -> Void {
  this.m_left = true;
}

public class TandemVmTestSpectate {
  // Offered in a conversation we share, then the session ends (or the host
  // vanishes): the hint and the offer's key go with it (the phone key,
  // registered and dropped with the offer itself; `listening` is "Stop
  // watching"'s keys, up only while we watch).
  public static func TestLeaveTakesTheOfferBack() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    TandemVmEqualInt(TandemVmGetInt("spectateLifted"), 1, "another session's choice forgotten");
    TandemVmSetInt("spectateLifted", 0);
    spectate.VmTestOffered(player);
    TandemVmEqualStr(TandemVmGetStr("log"), "spectate: watch offer shown (the host's eyes)", "offered");
    TandemVmEqualStr(spectate.VmTestState(), "offered true listening false watching false", "up");
    spectate.Leave();
    TandemVmEqualInt(TandemVmGetInt("spectateLifted"), 1, "the holds lifted");
    TandemVmEqualStr(spectate.VmTestState(), "offered false listening false watching false", "the offer taken back");
  }

  // F as the game tells it: its release alone, no press (inputContexts.xml). A guest
  // could not leave the host's eyes, 2026-12-31.
  public static func TestTheKeyThatOnlyComesUpLeaves() -> Void {
    let spectate = TandemVmTestSpectate.Watching();
    spectate.VmTestKey(n"Choice1", gameinputActionType.BUTTON_RELEASED);
    TandemVmEqualStr(spectate.VmTestAsked(), "false", "at once: a dialogue pick begun before");
    TandemVmSetTime(11.0);
    spectate.VmTestKey(n"Choice1", gameinputActionType.BUTTON_RELEASED);
    TandemVmEqualStr(spectate.VmTestAsked(), "true", "later: it leaves");
  }

  public static func TestAPressSeenLeavesAtOnce() -> Void {
    let spectate = TandemVmTestSpectate.Watching();
    spectate.VmTestKey(n"Choice1", gameinputActionType.BUTTON_PRESSED);
    spectate.VmTestKey(n"Choice1", gameinputActionType.BUTTON_RELEASED);
    TandemVmEqualStr(spectate.VmTestAsked(), "true", "its press was ours");
  }

  // The phone key: a tap leaves, its hold is the phone's.
  public static func TestTheOffersKeyLeavesToo() -> Void {
    let spectate = TandemVmTestSpectate.Watching();
    TandemVmSetTime(11.0);
    spectate.VmTestKey(n"PhoneInteract", gameinputActionType.BUTTON_HOLD_COMPLETE);
    spectate.VmTestKey(n"PhoneInteract", gameinputActionType.BUTTON_RELEASED);
    TandemVmEqualStr(spectate.VmTestAsked(), "false", "held: the phone");
    spectate.VmTestKey(n"PhoneInteract", gameinputActionType.BUTTON_RELEASED);
    TandemVmEqualStr(spectate.VmTestAsked(), "true", "a tap");
  }

  // A story moment is watched at once; once left, a reason is a question until it
  // ends: our V plays on until the key.
  public static func TestAReasonIsAsked() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    spectate.VmTestAsk(player, 2, 6, 99.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking false watching false", "taken: no question");
    TandemVmSetInt("apart from the host", 1);
    spectate.VmTestAsk(player, 2, 6, 99.5);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking true watching false", "gone its own way: asked");
    spectate.VmTestAsk(player, 3, 0, 99.7);
    TandemVmSetInt("apart from the host", 0);
    spectate.VmTestLeft();
    spectate.VmTestAsk(player, 2, 6, 100.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking true watching false", "offered, not taken");
    spectate.VmTestAsk(player, 3, 0, 101.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking false watching false", "its reason over: asked no more");
    spectate.VmTestAsk(player, 2, 7, 102.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking false watching false", "the player's own choice: no question");
    // Watched to its end, the next shot is watched on; later, asked again.
    spectate.VmTestWatches();
    spectate.VmTestAsk(player, 3, 0, 110.0);
    spectate.VmTestAsk(player, 2, 1, 112.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking false watching true", "the next shot: no question");
    spectate.VmTestAsk(player, 2, 1, 130.0);
    TandemVmEqualStr(spectate.VmTestLooks(), "asking true watching true", "another scene: asked");
  }

  private static func Watching() -> ref<TandemSpectate> {
    VmScene.Reset();
    TandemVmSetTime(10.0);
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    spectate.VmTestWatches();
    return spectate;
  }
}
