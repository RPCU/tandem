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

  private static func Watching() -> ref<TandemSpectate> {
    VmScene.Reset();
    TandemVmSetTime(10.0);
    let spectate = new TandemSpectate();
    spectate.Start(GetGameInstance(), new TandemStorySystem());
    spectate.VmTestWatches();
    return spectate;
  }
}
