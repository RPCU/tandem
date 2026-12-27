// scripts/tandem/Revive.reds outside the game: what our V's death becomes
// (TandemReviveRules.Fall, LifeAfter, DownNotice: core/src/revive.cpp) and
// what going down does with it (its log line, its notice to us).

// The rules as core/src/revive.cpp answers them (lives: 0 up, 1 down, 2
// out; kCooldown 300 s).
public abstract class VmStubsRevive {
  public static func TandemReviveRules_Fall(protect: Bool, life: Int32, upOthers: Int32, host: Bool, testOut: Bool, forceKilled: Bool, now: Float, revivedAt: Float) -> Int32 {
    TandemVmSetStr("fall", s"\(protect) \(life) \(upOthers) \(host) \(testOut) \(forceKilled)");
    if !protect || life != 0 {
      return 0;
    }
    if upOthers == 0 {
      return host ? 1 : 2;
    }
    if testOut {
      return 3;
    }
    if forceKilled {
      return 4;
    }
    if now - revivedAt < 300.0 {
      return 5;
    }
    return 6;
  }

  public static func TandemReviveRules_LifeAfter(fall: Int32) -> Int32 {
    if fall == 0 || fall == 1 {
      return 0;
    }
    return fall == 6 ? 1 : 2;
  }

  public static func TandemReviveRules_DownNotice(life: Int32, upOthers: Int32) -> Int32 {
    if life == 1 {
      return upOthers > 0 ? 0 : 1;
    }
    return upOthers > 0 ? 2 : 3;
  }

  public static func TandemReviveRules_LifeNotice(was: Int32, life: Int32) -> Int32 {
    if life == 1 {
      return 1;
    }
    if life == 2 && was != 2 {
      return 2;
    }
    return life == 0 && was != 0 ? 3 : 0;
  }

  // kFights = 1.
  public static func TandemReviveRules_VitalsFlags(inCombat: Bool, life: Int32) -> Int32 {
    return inCombat && life == 0 ? 1 : 0;
  }

  public static func TandemReviveRules_SendVitals(sent: Bool, life: Int32, flags: Int32, sentLife: Int32, sentFlags: Int32) -> Bool {
    return !(sent && flags == sentFlags && life == sentLife);
  }

  // What our V's vitals told the others.
  public static func TandemNative_SendVitals(life: Int32, flags: Int32) -> Void {
    TandemVmSetStr("vitals", s"\(life) \(flags)");
  }

  // The other players in the session (VmSession.Join).
  public static func TandemNative_OtherPlayers() -> array<Uint32> {
    let out: array<Uint32>;
    for player in TandemNative.SessionPlayers() {
      ArrayPush(out, player.id);
    }
    return out;
  }

  public static func TandemNative_SessionLosses() -> Int32 {
    return 0;
  }
}

@addMethod(TandemRevive)
public func VmTestState(protect: Bool, life: Int32, revivedAt: Float, you: Uint32, now: Float) -> Void {
  this.m_protected = protect;
  this.m_life = life;
  this.m_revivedAt = revivedAt;
  this.m_you = you;
  this.m_now = now;
}

@addMethod(TandemRevive)
public func VmTestDeath(player: ref<PlayerPuppet>, forceKilled: Bool) -> Bool {
  return this.OnDeath(player, forceKilled);
}

@addMethod(TandemRevive)
public func VmTestRevivedNow() -> Void {
  this.m_revivedAt = this.m_now;
}

@addMethod(TandemRevive)
public func VmTestLife() -> Int32 {
  return this.m_life;
}

@addMethod(TandemRevive)
public func VmTestChanged(player: Uint32, was: Int32, life: Int32) -> Void {
  this.Changed(player, was, life, null);
}

public abstract class VmRevive {
  public static func Host(player: Uint32) -> Void {
    let session = VmSession.Get();
    session.status.host = player;
  }

  // Our V (player 1) in a session with Judy (2): up or down as `life` says.
  public static func Scene(judyLife: Int32) -> ref<TandemRevive> {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmSession.Join(2u, "Judy");
    TandemVmSetInt("life:2", judyLife);
    let revive = new TandemRevive();
    revive.Start(GetGameInstance(), VmTandemSystem.Register());
    return revive;
  }
}

public class TandemVmTestRevive {
  // Fall is asked what we are (protected, up), how many others are up,
  // whether we host; down, the log says why and the notice names who can
  // revive us.
  public static func TestDownWhileOthersUp() -> Void {
    TandemVmSetInt("burns forgotten", 0);
    let revive = VmRevive.Scene(0);
    let player = GetPlayer(GetGameInstance());
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    TandemVmAssert(revive.VmTestDeath(player, false), "the death is ours to hold");
    TandemVmEqualStr(TandemVmGetStr("fall"), "true 0 1 false false false", "protected, up, one other up, a guest");
    TandemVmEqualInt(revive.VmTestLife(), 1, "down");
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: our V is down (revivable)", "said");
    TandemVmEqualStr(TandemVmGetStr("vitals"), "1 0", "our life told the others: down");
    let v = player as VmPlayer;
    TandemVmAssert(v.vmInvisible && Equals(v.vmSenseType, gamedataSenseObjectType.Deadbody), "NPCs lose a downed V");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Revive-Down: ") && StrContains(TandemVmGetStr("notice"), "Judy"), "who can revive us: " + TandemVmGetStr("notice"));
    TandemVmEqualInt(TandemVmGetInt("burns forgotten"), 1, "what a partner left burning on us is over");
  }

  // Killed outright, or down again within 5 minutes of a revive: out.
  public static func TestOut() -> Void {
    let revive = VmRevive.Scene(0);
    let player = GetPlayer(GetGameInstance());
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    revive.VmTestDeath(player, true);
    TandemVmEqualInt(revive.VmTestLife(), 2, "killed outright: out");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Revive-Out: "), "the out notice: " + TandemVmGetStr("notice"));

    revive = VmRevive.Scene(0);
    revive.VmTestState(true, 0, 280.0, 1u, 400.0);
    revive.VmTestDeath(player, false);
    TandemVmEqualInt(revive.VmTestLife(), 2, "down again 120 s after a revive: out");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Revive-OutAgain: Down again within 5 minutes: no revive"), "the rule said: " + TandemVmGetStr("notice"));
  }

  // The 5 minutes stand still under a pause menu, but not between two
  // sessions of one world: rejoined 10 minutes later, our V can be revived.
  public static func TestTheFiveMinutesRunBetweenSessions() -> Void {
    let revive = VmRevive.Scene(0);
    let player = GetPlayer(GetGameInstance());
    revive.VmTestClock(100.0);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    revive.VmTestRevivedNow();
    revive.VmTestClock(700.0);
    revive.VmTestDeath(player, false);
    TandemVmEqualInt(revive.VmTestLife(), 2, "a menu held the game for 10 minutes: out");

    revive = VmRevive.Scene(0);
    player = GetPlayer(GetGameInstance());
    revive.VmTestClock(100.0);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    revive.VmTestRevivedNow();
    revive.SessionEnded();
    revive.InSession();
    revive.VmTestClock(700.0);
    revive.VmTestDeath(player, false);
    TandemVmEqualInt(revive.VmTestLife(), 1, "rejoined 10 minutes later: down, revivable");
  }

  // Judy (2) goes out: that she needs no revive, while somebody is up for her
  // to get up beside; not of the host's V (a quest's kill ends in its reload),
  // nor with nobody up ("Everyone is down" says it).
  public static func TestAPartnerOutNeedsNoRevive() -> Void {
    let revive = VmRevive.Scene(2);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    VmRevive.Host(1u);
    revive.VmTestChanged(2u, 0, 2);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Revive-PlayerOutUp: Judy is out, and will get up without your help", "a guest out");
    TandemVmSetStr("notice", "");
    revive.VmTestState(true, 2, -1000.0, 1u, 100.0);
    revive.VmTestChanged(2u, 0, 2);
    TandemVmEqualStr(TandemVmGetStr("notice"), "", "nobody up: said already");
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    VmRevive.Host(2u);
    revive.VmTestChanged(2u, 0, 2);
    TandemVmEqualStr(TandemVmGetStr("notice"), "Revive-PlayerOut: Judy is out", "the host out");
  }

  // Nobody else up: a guest's V is out (it waits for the host's reload), the
  // host's dies the game's way (the session is lost).
  public static func TestNobodyUp() -> Void {
    let revive = VmRevive.Scene(1);
    let player = GetPlayer(GetGameInstance());
    revive.VmTestState(true, 0, -1000.0, 2u, 100.0);
    TandemVmAssert(revive.VmTestDeath(player, false), "a guest holds it");
    TandemVmEqualInt(revive.VmTestLife(), 2, "out");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Revive-AllDown: "), "all down: " + TandemVmGetStr("notice"));

    revive = VmRevive.Scene(1);
    TandemVmSetInt("host", 1);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    TandemVmAssert(!revive.VmTestDeath(player, false), "the host's V dies");
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: our V died with nobody up: the session is lost", "said");
  }

  // Not protected (no session), or already down: the game's own death.
  public static func TestNotOurs() -> Void {
    let revive = VmRevive.Scene(0);
    let player = GetPlayer(GetGameInstance());
    revive.VmTestState(false, 0, -1000.0, 1u, 100.0);
    TandemVmAssert(!revive.VmTestDeath(player, false), "not protected");
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    TandemVmAssert(!revive.VmTestDeath(player, false), "already down");
    TandemVmEqualInt(TandemVmGetInt("notices"), 0, "no notice");
  }
}
