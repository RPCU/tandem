// Another V's time bubble on our game (scripts/tandem/Time.reds): our whole
// world slowed, our V in it, and given back in every way it can end. Which
// bubble slows whom, and until when, is core's (tests/timebubble_test.cpp).

public abstract class VmStubsTimeBubble {
  // Core's answer (TimeBubbles::SlowFor), what it was asked kept; as the
  // test says: "slowWorld", "slowV" (1.0: not).
  public static func TandemNative_TimeSlowing(player: Uint32, own: Float, position: Vector4, owners: array<Uint32>, abilities: array<Int32>, scales: array<Float>, ownerPositions: array<Vector4>, inside: Bool, mounted: Bool, apart: Bool, worldKept: Bool) -> TandemSlowing {
    TandemVmSetStr("asked", s"\(ArraySize(owners)) owner(s), inside \(inside), mounted \(mounted), apart \(apart), kept \(worldKept)");
    let slow: TandemSlowing; // assigned on every path
    slow.world = apart ? 1.0 : StringToFloat(TandemVmGetStr("slowWorld"), 1.0);
    slow.ourV = apart ? 1.0 : StringToFloat(TandemVmGetStr("slowV"), 1.0);
    slow.by = 1u;
    return slow;
  }

  // Core's TimeBubbles::UnexplainedSlow and CoveredSlow, as
  // tests/timebubble_test.cpp has them.
  public static func TandemNative_TimeUnexplainedSlow(global: Float, explained: Float, isLocal: Bool) -> Float {
    return isLocal || global <= 0.0 || global >= 0.99 || global >= explained - 0.02 ? 1.0 : MaxF(global, 0.02);
  }

  public static func TandemNative_TimeCoveredSlow(unexplained: Float, shared: Float) -> Float {
    return unexplained < 1.0 && shared < 1.0 && AbsF(unexplained - shared) <= 0.02 ? unexplained : 1.0;
  }

  // Player 1 scans ("scans"), and its game is heard ("quiet": no more).
  public static func TandemNative_TimePlayers() -> array<Uint32> {
    let players: array<Uint32>;
    if TandemVmGetInt("scans") == 1 {
      ArrayPush(players, 1u);
    }
    return players;
  }

  public static func TandemNative_TimeAbilities(player: Uint32) -> Int32 {
    return 8;
  }

  public static func TandemNative_TimeScale(player: Uint32) -> Float {
    return 0.03;
  }

  public static func TandemNative_TimeBubbleScale(abilities: Int32, scale: Float) -> Float {
    return abilities != 0 ? scale : 1.0;
  }

  public static func TandemNative_TimeLive(step: Float, owners: array<Uint32>, away: array<Bool>) -> array<Uint32> {
    let live: array<Uint32>;
    let i = 0;
    while i < ArraySize(owners) {
      if !away[i] && TandemVmGetInt("quiet") == 0 {
        ArrayPush(live, owners[i]);
      }
      i += 1;
    }
    return live;
  }

  public static func TandemNative_TimeUnsaid() -> array<Uint32> {
    let none: array<Uint32>;
    return none;
  }

  // No NPC around: core's bubbles have nobody.
  public static func TandemNative_UpdateTimeBubbles(owners: array<Uint32>, scales: array<Float>, ownerPositions: array<Vector4>, npcs: array<Uint32>, npcPositions: array<Vector4>) -> array<TandemTimeChange> {
    TandemVmSetInt("bubble people", ArraySize(npcs));
    let none: array<TandemTimeChange>;
    return none;
  }

  public static func TandemNative_ClearTimeBubbles() -> array<TandemTimeChange> {
    let none: array<TandemTimeChange>;
    return none;
  }

  public static func TandemNative_TimeBubbleMembers(player: Uint32) -> Int32 {
    return 0;
  }

  // No remote view: a bubble is where its V is.
  public static func TandemRemoteRules_CentreOf(player: Uint32, body: Vector4) -> Vector4 {
    return body;
  }

  public static func TandemRemoteRules_ViewOf(player: Uint32) -> Vector4 {
    return new Vector4(0.0, 0.0, 0.0, 0.0);
  }

  public static func TandemNative_TimeGoneQuiet() -> array<Uint32> {
    let quiet: array<Uint32>;
    if TandemVmGetInt("quiet") == 1 {
      ArrayPush(quiet, 1u);
    }
    return quiet;
  }
}

public class VmBubbleTimes extends VmTimes {
  public let vmExempt: Bool;
  public let vmOurV: Float;

  public func SetTimeDilation(reason: CName, dilation: Float, opt duration: Float, opt easeInCurve: CName, opt easeOutCurve: CName, opt listener: ref<TimeDilationListener>) -> Void {
    this.UnsetTimeDilation(reason);
    this.Put(reason, dilation);
  }

  public func SetTimeDilationOnLocalPlayerZero(reason: CName, dilation: Float, opt duration: Float, opt easeInCurve: CName, opt easeOutCurve: CName) -> Void {
    this.vmOurV = dilation;
  }

  public func SetIgnoreTimeDilationOnLocalPlayerZero(ignore: Bool) -> Void {
    this.vmExempt = ignore;
  }
}

@addMethod(TandemTime)
public func VmBubble(game: GameInstance, system: ref<TandemSystem>, sent: Int32) -> Void {
  this.m_game = game;
  this.m_sentAbilities = sent;
  this.m_sentScale = sent != 0 ? 0.03 : 1.0;
  this.Bubbles(system, GetPlayer(game), 0.05);
}

// SendOurs' end: our abilities as our time system says them now.
@addMethod(TandemTime)
public func VmSend(game: GameInstance, times: ref<TimeSystem>) -> Int32 {
  this.m_game = game;
  this.SendOurs(times, GetPlayer(game));
  return TandemVmGetInt("said:times");
}

@addMethod(TandemTime)
public func VmLocal(times: ref<TimeSystem>) -> Bool {
  return this.LocalSlow(times);
}

// The player's state machine, asked as the game's own decisions ask it.
public class VmInterface extends StateGameScriptInterface {
  public func GetGame() -> GameInstance {
    return GetGameInstance();
  }

  public func GetTimeSystem() -> ref<TimeSystem> {
    return GameInstance.GetTimeSystem(GetGameInstance());
  }
}

@addMethod(DefaultTransition)
public func VmDilated(reason: CName) -> Bool {
  let scripts = new VmInterface();
  let state = new StateContext();
  return this.IsTimeDilationActive(state, scripts, reason);
}

public class VmPhotoMode extends PhotoModeSystem {
  public let vmOn: Bool;

  public func IsPhotoModeActive() -> Bool {
    return this.vmOn;
  }
}

// Our clock moved `ago` seconds before the activities' last look (a skip).
@addMethod(TandemActivities)
public func VmMovedClock(now: Float, ago: Float) -> Void {
  this.m_now = now;
  this.m_movedAt = now - ago;
}

public class TandemVmTestTimeBubble {
  // Our V (2) beside player 1, who scans.
  public static func Begin() -> ref<VmBubbleTimes> {
    VmScene.Reset();
    VmScene.Player(7001ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("started", 1);
    TandemVmSetInt("host", 0);
    TandemVmSetInt("scans", 1);
    TandemVmSetInt("quiet", 0);
    TandemVmSetStr("slowWorld", "0.03");
    TandemVmSetStr("slowV", "1.0");
    VmSession.Join(1u, "Rook");
    VmSession.At(1u, new Vector4(2.0, 0.0, 0.0, 1.0));
    VmTandemSystem.Register();
    let times = new VmBubbleTimes();
    times.vmExempt = true;
    times.vmOurV = 1.0;
    TandemVmSet("GetTimeSystem", times);
    TandemVmSet("GetPhotoModeSystem", new VmPhotoMode());
    return times;
  }

  private static func System() -> ref<TandemSystem> {
    return TandemVmGet("system:TandemSystem") as TandemSystem;
  }

  // Our whole world at the scanner's speed, our V with it, and back.
  public static func TestOurWorldIsSlowed() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let game = GetGameInstance();
    let time = new TandemTime();
    time.VmBubble(game, TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(AbsF(times.GetActiveTimeDilation(TandemTime.WorldReason()) - 0.03) < 0.001, "our world as slow as the scanner's");
    TandemVmAssert(!times.vmExempt && times.vmOurV == 1.0, "our V in it, not slowed twice");
    TandemVmAssert(time.IsSlowed() && time.SlowsWorld(), "known");
    TandemVmAssert(time.VmLocal(times), "never shared back as a mod's slow motion");
    TandemVmAssert(TandemTime.ScanSlows(game), "no world that stands still");
    time.VmBubble(game, TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(StrContains(TandemVmGetStr("asked"), "inside true"), "inside: the edge's margin");
    TandemVmSetStr("slowWorld", "1.0");
    time.VmBubble(game, TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(!times.IsTimeDilationActive() && !time.IsSlowed(), "the scan over, or out of its reach: nothing left");
  }

  // The scanner's game crashed, hung or lost: its bubble is no owner any more.
  public static func TestQuietScanner() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let time = new TandemTime();
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(StrContains(TandemVmGetStr("asked"), "1 owner(s)"), "heard: it holds");
    TandemVmSetInt("quiet", 1);
    TandemVmSetStr("slowWorld", "1.0");
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(StrContains(TandemVmGetStr("asked"), "0 owner(s)"), "quiet: none");
    TandemVmAssert(StrContains(TandemVmGetStr("logAll"), "player 1's bubble ended here: nothing heard of its V for a second"), "said");
    TandemVmAssert(!times.IsTimeDilationActive(), "our world runs");
  }

  // A loading screen or a fast travel of ours, the session over: nothing
  // stays on, asked again as often as a tick.
  public static func TestOurWorldGone() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let time = new TandemTime();
    time.Start(GetGameInstance());
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    time.Frame(false);
    TandemVmAssert(!times.IsTimeDilationActive() && !time.IsSlowed(), "our world does not play");
    time.Frame(false);
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(times.IsTimeDilationActive(), "back, the scan still on: slowed again");
    time.End();
    TandemVmAssert(!times.IsTimeDilationActive() && !time.IsSlowed(), "the session over");
  }

  // Dead, or in a scene: no other V's bubble slows us.
  public static func TestApart() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let time = new TandemTime();
    VmScene.StateMachine().SetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel, 3);
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(StrContains(TandemVmGetStr("asked"), "apart true") && !times.IsTimeDilationActive(), "a scene keeps its time");
    VmScene.StateMachine().SetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel, 1);
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(times.IsTimeDilationActive(), "the scene over, the scan still on");
  }

  // Our own ability started in the bubble: our world's slow time is its own
  // alone, our V slowed by the ratio core gives.
  public static func TestOwnAbility() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let time = new TandemTime();
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    times.Put(n"sandevistan", 0.3);
    TandemVmSetStr("slowWorld", "1.0");
    TandemVmSetStr("slowV", "0.1");
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 1);
    TandemVmAssert(!times.IsTimeDilationActive(TandemTime.WorldReason()), "ours off");
    TandemVmAssert(times.IsTimeDilationActive(n"sandevistan"), "the Sandevistan's stays");
    TandemVmAssert(AbsF(times.vmOurV - 0.1) < 0.001 && time.IsSlowed() && !time.SlowsWorld(), "our V alone, by the ratio");
    TandemVmSetStr("slowV", "1.0");
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 1);
    TandemVmAssert(ArrayContains(times.vmFreed, n"tandemBubble") && !time.IsSlowed(), "given back");
  }

  // The game asks whether any slow time is on before it starts a scan's or a
  // Sandevistan's: ours is none of its own.
  public static func TestOursBarsNothing() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let time = new TandemTime();
    TandemVmTestTimeBubble.System().m_time = time;
    let states = new DefaultTransition();
    times.Put(n"meleeHit", 0.1);
    TandemVmAssert(states.VmDilated(n"None"), "no bubble: the game's own answer");
    times.UnsetTimeDilation(n"meleeHit");
    time.VmBubble(GetGameInstance(), TandemVmTestTimeBubble.System(), 0);
    TandemVmAssert(times.IsTimeDilationActive() && !states.VmDilated(n"None"), "slowed by a bubble: a scan may start");
    times.Put(n"sandevistan", 0.3);
    TandemVmAssert(states.VmDilated(n"sandevistan") && !states.VmDilated(n"kereznikov"), "asked by name: as it is");
  }

  // Our scan goes on: said again every 2 s, or the others let its bubble go;
  // over: said once.
  public static func TestOurScanSaysItGoesOn() -> Void {
    let times = TandemVmTestTimeBubble.Begin();
    let game = GetGameInstance();
    let time = new TandemTime();
    TandemVmSetInt("said:times", 0);
    times.Put(n"focusMode", 0.03);
    TandemVmSetTime(100.0);
    TandemVmEqualInt(time.VmSend(game, times), 1, "it begins");
    TandemVmSetTime(101.9);
    TandemVmEqualInt(time.VmSend(game, times), 1, "1.9 s on: nothing new");
    TandemVmSetTime(102.0);
    TandemVmEqualInt(time.VmSend(game, times), 2, "2 s: it goes on");
    TandemVmSetTime(104.1);
    TandemVmEqualInt(time.VmSend(game, times), 3, "and again");
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "8 3"), "the scanner's, at 0.03");
    times.UnsetTimeDilation(n"focusMode");
    TandemVmEqualInt(time.VmSend(game, times), 4, "over");
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "0 100"), "said so");
    TandemVmSetTime(120.0);
    TandemVmEqualInt(time.VmSend(game, times), 4, "then nothing more");
  }

  // A new session's time, nothing said yet, a slow motion under no reason
  // we know on from 100.
  private static func Nameless(factor: Float) -> ref<VmBubbleTimes> {
    let times = TandemVmTestTimeBubble.Begin();
    TandemVmSetTime(100.0);
    times.Put(n"nameless", factor);
    return times;
  }

  private static func Ours() -> ref<TandemTime> {
    let time = new TandemTime();
    time.Start(GetGameInstance());
    TandemVmSetInt("said:times", 0);
    return time;
  }

  private static func SaidMod() -> Bool {
    return StrContains(TandemVmGetStr("logAll"), "a slow motion of no reason we know");
  }

  // Another mod's slow motion: shared once it lasts, and until it ends.
  public static func TestModsSlowIsShared() -> Void {
    let times = TandemVmTestTimeBubble.Nameless(0.5);
    let game = GetGameInstance();
    let time = TandemVmTestTimeBubble.Ours();
    TandemVmEqualInt(time.VmSend(game, times), 0, "its first tick: not yet known whose");
    TandemVmSetTime(100.5);
    TandemVmEqualInt(time.VmSend(game, times), 1, "half a second on: a mod's");
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "4 50") && TandemVmTestTimeBubble.SaidMod(), "at its speed, said");
    times.UnsetTimeDilation(n"nameless");
    TandemVmEqualInt(time.VmSend(game, times), 2, "over");
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "0 100"), "said so");
  }

  // Photo mode slows our world a tick before the game says it is on, and
  // may end a tick after: never a mod's.
  public static func TestPhotoModeIsNoBubble() -> Void {
    let times = TandemVmTestTimeBubble.Nameless(0.05);
    let game = GetGameInstance();
    let photo = TandemVmGet("GetPhotoModeSystem") as VmPhotoMode;
    let time = TandemVmTestTimeBubble.Ours();
    time.VmSend(game, times);
    photo.vmOn = true;
    TandemVmSetTime(100.02);
    time.VmSend(game, times);
    TandemVmSetTime(160.0);
    time.VmSend(game, times);
    photo.vmOn = false;
    TandemVmSetTime(160.02);
    time.VmSend(game, times);
    times.UnsetTimeDilation(n"nameless");
    TandemVmSetTime(160.04);
    TandemVmEqualInt(time.VmSend(game, times), 0, "nothing to the others");
    TandemVmAssert(!TandemVmTestTimeBubble.SaidMod(), "no notice");
  }

  // A mod's bubble ends as we open photo mode, and is back after it.
  public static func TestPhotoModeOverAMods() -> Void {
    let times = TandemVmTestTimeBubble.Nameless(0.5);
    let game = GetGameInstance();
    let photo = TandemVmGet("GetPhotoModeSystem") as VmPhotoMode;
    let time = TandemVmTestTimeBubble.Ours();
    time.VmSend(game, times);
    TandemVmSetTime(101.0);
    time.VmSend(game, times);
    photo.vmOn = true;
    TandemVmEqualInt(time.VmSend(game, times), 2, "photo mode: no bubble");
    TandemVmAssert(Equals(TandemVmGetStr("said:time"), "0 100"), "said so");
    photo.vmOn = false;
    TandemVmSetTime(110.0);
    time.VmSend(game, times);
    TandemVmSetTime(110.5);
    TandemVmEqualInt(time.VmSend(game, times), 3, "out of it, the mod's still on");
  }

  // The hub (character, inventory with its doll, map) and a skipped time:
  // the game's own slow motion, however long; a mod's shared before stays.
  public static func TestTheGamesOwnScreens() -> Void {
    let game = GetGameInstance();
    let times = TandemVmTestTimeBubble.Nameless(0.05);
    let ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_System);
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, true);
    let time = TandemVmTestTimeBubble.Ours();
    time.VmSend(game, times);
    TandemVmSetTime(105.0);
    TandemVmEqualInt(time.VmSend(game, times), 0, "a menu's");
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, false);

    times = TandemVmTestTimeBubble.Nameless(0.5);
    time = TandemVmTestTimeBubble.Ours();
    time.VmSend(game, times);
    TandemVmSetTime(101.0);
    TandemVmEqualInt(time.VmSend(game, times), 1, "a mod's");
    ui = GameInstance.GetBlackboardSystem(game).Get(GetAllBlackboardDefs().UI_System);
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, true);
    TandemVmSetTime(101.5);
    TandemVmEqualInt(time.VmSend(game, times), 1, "still on in a menu: still shared");
    ui.SetBool(GetAllBlackboardDefs().UI_System.IsInMenu, false);
  }

  // Our clock moved by a skip: the game slows both games' worlds for one to
  // eight seconds after it (2026-12-26).
  public static func TestSkippedTimeIsNoBubble() -> Void {
    let times = TandemVmTestTimeBubble.Nameless(0.001);
    let game = GetGameInstance();
    let acts = new TandemActivities();
    TandemVmTestTimeBubble.System().m_activities = acts;
    let time = TandemVmTestTimeBubble.Ours();
    acts.VmMovedClock(100.0, 0.1);
    time.VmSend(game, times);
    acts.VmMovedClock(108.0, 8.1);
    TandemVmSetTime(108.0);
    TandemVmEqualInt(time.VmSend(game, times), 0, "the skip's until it ends");
    times.UnsetTimeDilation(n"nameless");
    time.VmSend(game, times);
    times.Put(n"nameless", 0.5);
    TandemVmSetTime(109.0);
    time.VmSend(game, times);
    TandemVmSetTime(109.5);
    TandemVmEqualInt(time.VmSend(game, times), 1, "the next one is a mod's");
  }
}
