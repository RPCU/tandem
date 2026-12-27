// scripts/tandem/Revive.reds while our V is down: someone's revive of it
// (RevivedBy: started, stopped, done within reach or refused, waiting for
// our car to stop) and the rules it asks (core/src/revive.cpp).

public abstract class VmStubsReviveDown {
  public static func TandemReviveRules_ShowsStart(shown: Uint32, reviver: Uint32) -> Bool {
    return shown == 0u || shown == reviver;
  }

  public static func TandemReviveRules_SeenDistance(w: Float, distance: Float) -> Float {
    return w > 0.0 ? distance : -1.0;
  }

  // kDoneReach 4 m, kStill 1 m/s: 0 refused, 1 waits, 2 revived.
  public static func TandemReviveRules_DoneOf(distance: Float, speed: Float, seated: Bool) -> Int32 {
    if distance < 0.0 || distance > 4.0 {
      return 0;
    }
    if speed > 1.0 && seated {
      return 1;
    }
    return 2;
  }

  // kWaitFor 30 s: 1 dropped, 2 goes on, 0 kept.
  public static func TandemReviveRules_WaitingOf(present: Bool, now: Float, since: Float, speed: Float) -> Int32 {
    if !present || now - since > 30.0 {
      return 1;
    }
    if speed <= 1.0 {
      return 2;
    }
    return 0;
  }

  // kDownFor 120 s.
  public static func TandemReviveRules_DownLeft(life: Int32, reviving: Bool, upOthers: Int32, now: Float, since: Float) -> Int32 {
    if life != 1 || reviving || upOthers <= 0 {
      return -1;
    }
    return CeilF(ClampF(120.0 - (now - since), 0.0, 120.0));
  }

  // The one stub of every test file. The pose stream is on unless a test says
  // otherwise ("streamOff"); the slide guard is off (Seats.reds: the engine's
  // own way out of a seat is not played, out at once); any other feature is on
  // (Pillion.reds: the bike seat).
  public static func TandemNative_EngineOn(feature: String) -> Bool {
    if Equals(feature, "pose stream") {
      return TandemVmGetInt("streamOff") == 0;
    }
    if Equals(feature, "activity marks") {
      return TandemVmGetInt("marksOff") == 0;
    }
    if Equals(feature, "slide guard") {
      return false;
    }
    return true;
  }

  // Core's rule on what the test says of Judy's poses: "poses" 0 none came,
  // 1 upright ones, 2 downed ones.
  public static func TandemReviveRules_DownedPose(player: Uint32, life: Int32, seated: Bool, downFor: Float, lying: Bool) -> Uint64 {
    let poses = TandemVmGetInt("poses");
    if life != 1 && life != 2 || seated || poses == 2 {
      return 0ul;
    }
    return lying || downFor >= (poses == 0 ? 0.5 : 2.0) ? 7ul : 0ul;
  }

  // kHold 10 s.
  public static func TandemReviveRules_Progress(now: Float, since: Float) -> Float {
    return (now - since) / 10.0;
  }

  public static func TandemReviveRules_Held(life: Int32, release: Bool) -> Bool {
    return life != 0 && !release;
  }

  public static func TandemNative_SendRevive(player: Uint32, step: Int32) -> Void {
    TandemVmSetStr("revive sent", s"\(player) \(step)");
  }

  public static func TandemReviveRules_Moving(car: Bool, sunken: Bool, testNoSpot: Bool, partnerSpeed: Float) -> Bool {
    return car && !sunken && !testNoSpot && partnerSpeed > 2.0;
  }

  // "noSpot": 0 wait, 1 near, 2 far.
  public static func TandemReviveRules_NoSpotOf(moving: Bool, refused: Bool, now: Float, since: Float) -> Int32 {
    return TandemVmGetInt("noSpot");
  }

  public static func TandemReviveRules_NoSpotWhy(testNoSpot: Bool, sunken: Bool, moving: Bool, car: Bool) -> Int32 {
    return 4;
  }

  public static func TandemReviveRules_DownAtWaiting(downAt: Float, dt: Float, now: Float) -> Float {
    return MinF(MaxF(downAt + dt, now - 20.0), now);
  }

  public static func TandemReviveRules_Started(since: Float, now: Float) -> Float {
    return since < 0.0 ? now : since;
  }

  public static func TandemReviveRules_Able(life: Int32, you: Uint32, mounted: Bool, elsewhere: Bool) -> Bool {
    return life == 0 && you != 0u && !mounted && !elsewhere;
  }

  public static func TandemReviveRules_FarRipperdoc(phases: array<Int32>, distances: array<Float>, test: Bool) -> Int32 {
    return ArraySize(phases) > 0 ? 0 : -1;
  }

  // Dry everywhere.
  public static func AIScriptUtils_GetWaterLevel(gameInstance: GameInstance, position: Vector3, out waterLevel: Float) -> Bool {
    return false;
  }

  // kReviverStale 40 s.
  public static func TandemReviveRules_ReviverStale(now: Float, since: Float) -> Bool {
    return now - since > 40.0;
  }
}

@addMethod(TandemRevive)
public func VmTestReviversGone(others: array<Uint32>, now: Float) -> Void {
  this.m_now = now;
  this.ReviversGone(others);
}

@addMethod(TandemRevive)
public func VmTestRevivedBy(reviver: Uint32, step: Int32) -> Void {
  this.RevivedBy(GetPlayer(this.m_game), reviver, step);
}

@addMethod(TandemRevive)
public func VmTestRevivers() -> String {
  return s"shown \(this.m_reviver) reviving \(ArraySize(this.m_revivers)) waiting \(this.m_waiting)";
}

@addMethod(TandemRevive)
public func VmTestSpeed(speed: Float) -> Void {
  this.m_speed = speed;
}

@addMethod(TandemRevive)
public func VmTestWait(reviver: Uint32, since: Float) -> Void {
  this.m_waiting = reviver;
  this.m_waitingSince = since;
}

@addMethod(TandemRevive)
public func VmTestTakeWaiting(others: array<Uint32>) -> Bool {
  return this.TakeWaiting(GetPlayer(this.m_game), others);
}

@addMethod(TandemRevive)
public func VmTestQuietSince(since: Float) -> Void {
  this.m_quietSince = since;
}

@addMethod(TandemRevive)
public func VmTestCountDown(now: Float) -> String {
  this.m_now = now;
  this.CountDown();
  return s"said \(this.m_downSaid - 1)";
}

@addMethod(TandemRevive)
public func VmTestDownedPoses(now: Float) -> String {
  this.m_now = now;
  let others: array<Uint32>;
  ArrayPush(others, 2u);
  this.DownedPoses(others);
  return s"\(ArraySize(this.m_downBodies) > 0 ? "kept" : "none") \(ArraySize(this.m_downBodies) > 0 && this.m_downBodies[0].lies ? "ours" : "theirs")";
}

@addMethod(TandemRevive)
public func VmTestNoSpot() -> Bool {
  return this.NoSpot(GetPlayer(this.m_game), 2u, "Judy", "out of combat", null, false);
}

// (The game's own death: its state machine and stat pools.)
@addMethod(TandemRevive)
public func VmTestEnded(why: String) -> String {
  this.m_life = 2;
  this.m_lost = true;
  this.m_dying = false;
  this.SessionEnded(why);
  return this.m_dying ? "dies" : (this.m_lost ? "waits" : "neither");
}

// The clock the revive's times are read on, after a tick at `now` (one that
// does nothing else: our V is dying).
@addMethod(TandemRevive)
public func VmTestClock(now: Float) -> Float {
  let dying = this.m_dying;
  this.m_dying = true;
  this.Tick(now, 1u);
  this.m_dying = dying;
  return this.m_now;
}

@addMethod(TandemRevive)
public func VmTestAble() -> Bool {
  this.m_you = 1u;
  return this.AbleToRevive(GetPlayer(this.m_game));
}

@addMethod(TandemRevive)
public func VmTestHolding(player: Uint32) -> Uint32 {
  this.m_holding = player;
  this.m_holdAt = this.m_now;
  return player;
}

@addMethod(TandemRevive)
public func VmTestLies() -> Bool {
  return this.LiesWaiting(GetPlayer(this.m_game));
}

@addMethod(TandemSystem)
public func VmTestSayWaiting() -> Void {
  this.m_waited = false;
  this.m_you = 0u;
  this.SayWaiting();
}

// A map with no ripperdoc and no fast travel point (a new V's).
public class VmBareMap extends MappinSystem {
  public func GetMappins(target: gamemappinsMappinTargetType, out mappins: array<ref<IMappin>>) -> Void {}
}

public class TandemVmTestReviveDown {
  // Out, no spot beside the partner, and nowhere far to get up at: it lay there
  // until the partner came to ground our world knows.
  public static func TestNowhereToGetUp() -> Void {
    let revive = VmRevive.Scene(0);
    TandemVmSet("GetMappinSystem", new VmBareMap());
    revive.VmTestState(true, 2, -1000.0, 1u, 100.0);
    TandemVmSetInt("noSpot", 2);
    let up = revive.VmTestNoSpot();
    TandemVmAssert(up, "up all the same");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "revive: respawn near (out of combat): where we lie"), "near where it lies: " + TandemVmGetStr("log"));
  }

  // Everyone down, our V waits two minutes for the host's reload. A host that
  // said goodbye reloads nothing: no reason to lie there.
  public static func TestTheHostQuitsWithEveryoneDown() -> Void {
    let revive = VmRevive.Scene(2);
    TandemVmEqualStr(revive.VmTestEnded("the host is gone"), "waits", "a line lost, a crash: it may be back");
    TandemVmEqualStr(revive.VmTestEnded("left the session"), "dies", "the host left");
    TandemVmEqualStr(revive.VmTestEnded("the game closed"), "dies", "the host quit its game");
  }

  // A lost line waited for with our V down: the plugin hears that it lies there
  // (20 s, not two minutes), and the player reads what comes. Up: neither.
  public static func TestDownAsTheLineIsLost() -> Void {
    let revive = VmRevive.Scene(0);
    let system = TandemVmGet("system:TandemSystem") as TandemSystem;
    system.m_revive = revive;
    TandemVmSetInt("waitingDown", 0);
    TandemVmSetInt("waiting", 20);
    TandemVmAssert(!revive.VmTestLies(), "up: it waits on its feet");
    TandemVmEqualInt(TandemVmGetInt("waitingDown"), 0, "the whole wait");
    system.VmTestSayWaiting();
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Session-Waiting: "), TandemVmGetStr("notice"));
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    TandemVmAssert(revive.VmTestLies(), "down: it lies there");
    TandemVmEqualInt(TandemVmGetInt("waitingDown"), 1, "said to the plugin");
    system.VmTestSayWaiting();
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Session-WaitingDown: "), TandemVmGetStr("notice"));
    TandemVmSetInt("waiting", 0);
  }

  // Somebody's pause menu holds the world, and our tick: the 120 s, a hold and
  // the cooldown stand still with it. A partner's pause of two minutes got a
  // downed V up as it closed.
  public static func TestAPauseCountsForNothing() -> Void {
    let revive = VmRevive.Scene(0);
    let began = revive.VmTestClock(100.0);
    TandemVmEqualInt(RoundF((revive.VmTestClock(100.25) - began) * 1000.0), 250, "it runs with our tick");
    TandemVmEqualInt(RoundF((revive.VmTestClock(230.0) - began) * 1000.0), 250, "130 s of pause");
    TandemVmEqualInt(RoundF((revive.VmTestClock(230.25) - began) * 1000.0), 500, "and it runs again");
  }

  // The key we held was let go under the menu, unheard: the revive was done
  // without it.
  public static func TestAPauseEndsOurHold() -> Void {
    let revive = VmRevive.Scene(1);
    revive.VmTestClock(100.0);
    revive.VmTestHolding(2u);
    revive.VmTestClock(100.5);
    TandemVmEqualInt(Cast<Int32>(revive.m_holding), 2, "a hitch leaves it");
    revive.VmTestClock(112.0);
    TandemVmEqualInt(Cast<Int32>(revive.m_holding), 0, "a pause ends it");
    TandemVmEqualStr(TandemVmGetStr("revive sent"), "2 1", "told to the one we held");
  }

  // A menu seen for a second: too short for the clock to tell, its key let go
  // unheard all the same.
  public static func TestOurMenuEndsOurHold() -> Void {
    let revive = VmRevive.Scene(1);
    let system = TandemVmGet("system:TandemSystem") as TandemSystem;
    system.m_revive = revive;
    revive.VmTestClock(100.0);
    revive.VmTestHolding(2u);
    system.NotePauseMenu(true);
    TandemVmEqualInt(Cast<Int32>(revive.m_holding), 0, "it ends as the menu opens");
    TandemVmEqualStr(TandemVmGetStr("revive sent"), "2 1", "told to the one we held");
    revive.VmTestClock(101.0);
    revive.VmTestHolding(2u);
    system.NotePauseMenu(false);
    TandemVmEqualInt(Cast<Int32>(revive.m_holding), 2, "its close ends nothing");
  }

  // The hub leaves the world running, and our tick: no revive under it.
  public static func TestNoReviveUnderTheHub() -> Void {
    let revive = VmRevive.Scene(1);
    let ui = GameInstance.GetBlackboardSystem(GetGameInstance()).Get(GetAllBlackboardDefs().UI_System);
    TandemVmAssert(revive.VmTestAble(), "able");
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, true);
    TandemVmAssert(!revive.VmTestAble(), "not under the hub");
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, false);
  }

  // Her puppet is to lie and never gets into the workspot: said once, 8 s
  // later, as a fallback; without a body of hers here, nothing is.
  public static func TestADownedPuppetThatWouldNotLie() -> Void {
    let revive = VmRevive.Scene(1);
    TandemVmSet("GetWorkspotSystem", new VmWorkspots());
    TandemVmSetInt("poses", 0);
    TandemVmSetInt("streamOff", 0);
    TandemVmSetStr("fallback", "");
    revive.VmTestDownedPoses(100.0);
    revive.VmTestDownedPoses(101.0);
    revive.VmTestDownedPoses(120.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no body of hers here: nothing stands");
    let puppet = VmScene.Npc(9502ul, t"Character.Puppet", new Vector4(1.0, 0.0, 0.0, 1.0));
    (TandemVmGet("system:TandemSystem") as VmTandemSystem).Puppet(2u, puppet);
    revive.VmTestDownedPoses(121.0);
    TandemVmAssert(!StrContains(TandemVmGetStr("fallback"), "downed pose"), "it has its time");
    TandemVmSetStr("fallback", "");
    revive.VmTestDownedPoses(130.0);
    TandemVmAssert(StrContains(TandemVmGetStr("fallback"), "downed pose"), "it stands: said");
    TandemVmSetStr("fallback", "");
    revive.VmTestDownedPoses(140.0);
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "once");
  }

  // Judy down and none of her poses comes: her puppet lies in our workspot
  // half a second later, her stream paused, and is hers again as soon as a
  // downed pose comes.
  public static func TestADownedPuppetWithNoPoseLies() -> Void {
    let revive = VmRevive.Scene(1);
    TandemVmSetInt("poses", 0);
    TandemVmSetInt("streamOff", 0);
    TandemVmSetStr("pause", "");
    TandemVmSetStr("fallback", "");
    TandemVmEqualStr(revive.VmTestDownedPoses(100.0), "kept theirs", "just down");
    TandemVmEqualStr(revive.VmTestDownedPoses(100.4), "kept theirs", "her pose may still come");
    TandemVmEqualStr(TandemVmGetStr("pause"), "", "nothing paused yet");
    TandemVmEqualStr(revive.VmTestDownedPoses(100.6), "kept ours", "none came: it lies");
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 true", "her stream paused");
    TandemVmAssert(revive.LiesInOurSpot(2u), "her hands are asked empty (Rearm)");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "the intended way: no fallback");
    TandemVmSetInt("poses", 1);
    TandemVmEqualStr(revive.VmTestDownedPoses(101.0), "kept ours", "an upright pose does not raise it");
    // Somebody else's hold of her stream ended: paused again within a second.
    TandemVmSetStr("pause", "2 false");
    revive.VmTestDownedPoses(101.7);
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 true", "her stream paused again");
    TandemVmSetInt("poses", 2);
    TandemVmEqualStr(revive.VmTestDownedPoses(102.0), "kept theirs", "a downed one: hers again");
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 false", "her stream goes on");
    TandemVmAssert(!revive.LiesInOurSpot(2u), "her hands hold what she holds again");
  }

  // A copy of a partner's gun on the ground is known by the item itself: our
  // V's own gun of the same record, dropped beside a lying partner, stays.
  // (The VM's unique items: VmGun, VmRifle; tests/scripts/VRecord.reds.)
  public static func TestAGunAPuppetLetFall() -> Void {
    let gun = t"Items.VmGun";
    let hers = ItemID.CreateFromSeedWithOffset(gun, 11u, 0);
    let ours = ItemID.CreateFromSeedWithOffset(gun, 12u, 0);
    let given: array<ItemID>;
    given = TandemWeapons.AddGiven(given, ItemID.None());
    TandemVmEqualInt(ArraySize(given), 0, "an empty hand is nothing");
    let grenade = ItemID.CreateFromSeedWithOffset(t"Items.GrenadeFragRegular", 2u, 0);
    given = TandemWeapons.AddGiven(given, grenade);
    TandemVmEqualInt(ArraySize(given), 0, "a stack's item is never noted");
    given = TandemWeapons.AddGiven(given, hers);
    given = TandemWeapons.AddGiven(given, hers);
    TandemVmEqualInt(ArraySize(given), 1, "kept once");
    TandemVmAssert(TandemWeapons.WasGiven(given, hers), "her puppet's own gun: a copy");
    TandemVmAssert(!TandemWeapons.WasGiven(given, ours), "ours, the same gun: not hers");
    TandemVmAssert(!TandemWeapons.WasGiven(given, ItemID.CreateFromSeedWithOffset(t"Items.VmRifle", 11u, 0)), "another gun of her seed");
    let i = 20;
    while i < 28 {
      given = TandemWeapons.AddGiven(given, ItemID.CreateFromSeedWithOffset(gun, Cast<Uint32>(i), 0));
      i += 1;
    }
    TandemVmEqualInt(ArraySize(given), 8, "the last eight");
    TandemVmAssert(!TandemWeapons.WasGiven(given, hers), "the oldest forgotten");
  }

  // Upright poses that go on: her fall has its time, then it lies; up, it is
  // hers again at once and nothing of it is kept.
  public static func TestADownedPuppetThatStandsLies() -> Void {
    let revive = VmRevive.Scene(1);
    TandemVmSetInt("poses", 1);
    TandemVmSetStr("pause", "");
    revive.VmTestDownedPoses(100.0);
    TandemVmEqualStr(revive.VmTestDownedPoses(101.0), "kept theirs", "her fall plays");
    TandemVmEqualStr(revive.VmTestDownedPoses(102.0), "kept ours", "still upright: it lies");
    TandemVmSetInt("life:2", 0);
    TandemVmEqualStr(revive.VmTestDownedPoses(110.0), "none theirs", "up");
    TandemVmEqualStr(TandemVmGetStr("pause"), "2 false", "her stream goes on");
  }

  // Down with Judy up: the screen counts our 120 s, a revive clears it, and
  // it counts again from 120 once the revive stops.
  public static func TestCountDown() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestQuietSince(100.0);
    TandemVmEqualStr(revive.VmTestCountDown(100.0), "said 120", "at once");
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: nobody reviving us: 120 s before we get up beside Judy, said on screen", "said");
    TandemVmEqualStr(revive.VmTestCountDown(190.0), "said 30", "it counts");
    // Judy starts: the time no longer runs, and is not said (her revive's
    // own bar is up); still nothing past what was the end of it.
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(revive.VmTestCountDown(191.0), "said -1", "reviving: not said");
    TandemVmEqualStr(revive.VmTestCountDown(225.0), "said -1", "nor past the old end");
    // She stops: the rule's own restart (StopReviver), a full 120 s.
    revive.VmTestRevivedBy(2u, 1);
    TandemVmEqualStr(revive.VmTestCountDown(225.0), "said 120", "stopped: the 120 s again");
    TandemVmEqualStr(revive.VmTestCountDown(235.0), "said 110", "and they run");
    // Done while our car moves: waiting, not counted.
    revive.VmTestWait(2u, 235.0);
    TandemVmEqualStr(revive.VmTestCountDown(236.0), "said -1", "a revive waiting for our car");
    revive.VmTestWait(0u, 0.0);
    revive.VmTestState(true, 0, -1000.0, 1u, 240.0);
    TandemVmEqualStr(revive.VmTestCountDown(240.0), "said -1", "up: nothing");
  }

  // A revive begun and let go within a second: the bar still folds away, so
  // the time is not said again before it has (its end hides the bar).
  public static func TestCountDownAfterAGlance() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestQuietSince(100.0);
    TandemVmEqualStr(revive.VmTestCountDown(100.0), "said 120", "at once");
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(revive.VmTestCountDown(100.5), "said -1", "reviving: taken off");
    revive.VmTestRevivedBy(2u, 1);
    TandemVmEqualStr(revive.VmTestCountDown(101.0), "said -1", "let go: the bar still folds");
    TandemVmEqualStr(revive.VmTestCountDown(102.0), "said 119", "folded: said again");
  }

  // One partner up is named, of several none.
  public static func TestDownWords() -> Void {
    TandemVmEqualStr(TandemRevive.DownWords(1, "Judy", 115, false), "You are down. Up beside Judy in 115 s", "one up");
    TandemVmEqualStr(TandemRevive.DownWords(1, "Judy", 98, false, true), "You are down. Up beside Judy in 98 s, or hold the phone key", "the hold offered");
    TandemVmEqualStr(TandemRevive.DownWords(1, "Judy", 98, true, true), "Vous êtes à terre. Debout près de Judy dans 98 s, ou maintenez la touche du téléphone", "in French");
    TandemVmEqualStr(TandemRevive.DownWords(2, "Judy or Nova", 9, false), "You are down. Up beside a partner in 9 s", "two up");
    TandemVmEqualStr(TandemRevive.DownWords(1, "Judy", 115, true), "Vous êtes à terre. Debout près de Judy dans 115 s", "one up, in French");
    TandemVmEqualStr(TandemRevive.DownWords(3, "", 9, true), "Vous êtes à terre. Debout près d'un partenaire dans 9 s", "three up, in French");
  }

  // Not down: a revive is ignored, said.
  public static func TestNotDown() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 0, -1000.0, 1u, 100.0);
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy's revive (step 0) ignored: we are not down", "ignored");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 0", "nothing kept");
  }

  // Started: Judy's revive shown on our bar; stopped: gone from it.
  public static func TestStartedStopped() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy is reviving us", "said");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 2 reviving 1 waiting 0", "on our bar");
    revive.VmTestRevivedBy(2u, 1);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy stopped reviving us", "said");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 0", "off our bar");
  }

  // Judy's hold says nothing more (her game's scripts began anew under it,
  // her save load): kept 40 s, then off our bar, our 120 s run again.
  public static func TestSilentReviver() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestRevivedBy(2u, 0);
    revive.VmTestReviversGone([2u], 140.0);
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 2 reviving 1 waiting 0", "40 s: still reviving");
    revive.VmTestReviversGone([2u], 141.0);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: our reviver (player 2) said nothing more of its hold in 40 s: reviving us no more", "said");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 0", "off our bar");
  }

  // Done on Judy's game: refused unless she is seen within 4 m of us.
  public static func TestDoneOutOfReach() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestRevivedBy(2u, 2);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy's revive refused: -1 m away", "not seen: refused");
    VmSession.At(2u, new Vector4(10.0, 0.0, 0.0, 1.0));
    revive.VmTestRevivedBy(2u, 2);
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy's revive refused: 10 m away", "10 m: refused");
    TandemVmEqualInt(revive.VmTestLife(), 1, "still down");
    // A hold that ends in a refused done: Judy's game holds no more, nor
    // does our bar (our 120 s run again).
    revive.VmTestRevivedBy(2u, 0);
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 2 reviving 1 waiting 0", "reviving");
    revive.VmTestRevivedBy(2u, 2);
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 0", "her refused done ends her revive");
  }

  // Done within reach: up, said, the notice names Judy.
  public static func TestDone() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    VmSession.At(2u, new Vector4(1.0, 0.0, 0.0, 1.0));
    revive.VmTestRevivedBy(2u, 2);
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "revive: revived by Judy (1 m away)"), "said: " + TandemVmGetStr("logAll"));
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("notice"), "Revive-RevivedBy: ") && StrContains(TandemVmGetStr("notice"), "Judy"), "the notice: " + TandemVmGetStr("notice"));
    TandemVmEqualInt(revive.VmTestLife(), 0, "up");
  }

  // A revive waiting for our car to stop (seated in it, moving): kept while
  // it moves; with Judy gone it is dropped.
  public static func TestWaitsForTheCar() -> Void {
    let revive = VmRevive.Scene(0);
    revive.VmTestState(true, 1, -1000.0, 1u, 100.0);
    revive.VmTestWait(2u, 95.0);
    revive.VmTestSpeed(5.0);
    TandemVmAssert(!revive.VmTestTakeWaiting([2u]), "still moving: kept");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 2", "kept");
    TandemVmAssert(!revive.VmTestTakeWaiting([]), "Judy gone");
    TandemVmEqualStr(TandemVmGetStr("log"), "revive: Judy's waiting revive dropped (gone, or 30 s)", "dropped");
    TandemVmEqualStr(revive.VmTestRevivers(), "shown 0 reviving 0 waiting 0", "dropped");
  }
}
