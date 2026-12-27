// scripts/tandem/Hunted.reds outside the game: the engine's count of who hunts
// our V left alone while it is kept, whatever is seen around; a V whose count
// was lost (a death it was not kept through) in and out by who is found around
// it and by the host's word. The engine's own switch is the game's
// PlayerCombatController; who holds our V in its tracker is the test's word
// ("hunts <id>"), and whose brain runs ("asleep <id>").

@replaceMethod(TandemHunted)
private static func Holds(body: ref<GameObject>, tracker: ref<TargetTrackerComponent>, player: ref<PlayerPuppet>) -> Bool {
  return TandemVmGetInt(s"hunts \(EntityID.ToDebugStringDecimal(body.GetEntityID()))") == 1;
}

@wrapMethod(TandemProxies)
public static func Awake(npc: ref<ScriptedPuppet>) -> Bool {
  let id = EntityID.ToDebugStringDecimal(npc.GetEntityID());
  if TandemVmGetInt(s"hunts \(id)") == 1 {
    return TandemVmGetInt(s"asleep \(id)") == 0;
  }
  return wrappedMethod(npc);
}

@addMethod(PlayerCombatController)
public func VmTracked() -> Bool {
  return this.m_gameplayActiveFlags.m_isTracked;
}

@addMethod(PlayerCombatController)
public func VmOwner(owner: ref<GameObject>) -> Void {
  this.m_owner = owner;
}

@addMethod(PlayerPuppet)
public func VmControl() -> Void {
  this.m_combatController = new PlayerCombatController();
  this.m_combatController.VmOwner(this);
}

@addMethod(PlayerPuppet)
public func VmInCombat() -> Bool {
  return this.m_combatController.VmTracked();
}

// The engine's word, the first tracker's or the last one's, as our wraps of
// OnStartedBeingTrackedAsHostile and OnStopped... take it (Stealth.reds; the
// game's own callbacks give no value, which the VM refuses).
@addMethod(PlayerPuppet)
public func VmEngineSays(tracked: Bool) -> Void {
  this.TandemSetLocalTracked(tracked);
}

public abstract class VmStubsHunted {
  // The plugin keeps the count ("count off": its feature is off).
  public static func TandemNative_KeepHunterCount(v: EntityID) -> Bool {
    let kept = EntityID.IsDefined(v) && TandemVmGetInt("count off") == 0;
    TandemVmSetInt("count kept", kept ? 1 : 0);
    return kept;
  }

  // combat::HuntWordOf as core has it.
  public static func TandemCombatRules_HuntWord(held: Bool, others: Bool, found: Bool, countLost: Bool, quietFor: Float) -> Int32 {
    let word = 0;
    if found {
      word = countLost && !held ? 1 : 0;
    } else if held && !others && quietFor >= (countLost ? 2.0 : 10.0) {
      word = countLost ? 2 : 3;
    }
    if word == 3 {
      TandemVmSetInt("odd", TandemVmGetInt("odd") + 1);
    }
    return word;
  }
}

public class TandemVmTestHunted {
  private static func Start(countOff: Bool) -> ref<VmPlayer> {
    VmScene.Reset();
    TandemVmSet("npcs", null);
    TandemVmSetInt("count off", countOff ? 1 : 0);
    TandemVmSetStr("fallback", "");
    TandemVmSetInt("hunts 901", 0);
    TandemVmSetInt("asleep 901", 0);
    TandemVmSetInt("odd", 0);
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    player.VmControl();
    VmScene.Npc(901ul, t"Character.Test", new Vector4(10.0, 0.0, 0.0, 1.0));
    return player;
  }

  // Our V's ticks from `from` for `seconds`, four a second.
  private static func Run(from: Float, seconds: Float, you: Uint32) -> Float {
    let now = from;
    while now < from + seconds {
      TandemHunted.Tick(GetGameInstance(), now, you);
      now += 0.25;
    }
    return now;
  }

  // A guest in a fight with a host's NPC: our V's blow starts the engine's
  // count (its proxy's tracker takes our V as hostile), the host's word comes
  // 0.5 s later, and nobody of this game hunts it (pair-arms, 2026-12-27).
  private static func Fight(player: ref<VmPlayer>, now: Float) -> Float {
    TandemVmSetInt("hunts 901", 1);
    TandemVmSetInt("asleep 901", 1);
    player.VmEngineSays(true);
    let later = TandemVmTestHunted.Run(now, 0.5, 2u);
    TandemVmAssert(player.VmInCombat(), "before the host's word");
    player.TandemSetHostTracked(true);
    return later;
  }

  public static func TestAGuestsFightWithAHostsNpc() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Fight(player, TandemVmTestHunted.Run(100.0, 1.0, 2u));
    let until = now + 30.0;
    while now < until {
      now = TandemVmTestHunted.Run(now, 1.0, 2u);
      TandemVmAssert(player.VmInCombat() && player.tandemLocalTracked, "in combat all along");
    }
    TandemVmEqualInt(TandemVmGetInt("odd"), 0, "and nothing said");
    // Its end, the proxy's tracker holding on for a while.
    player.TandemSetHostTracked(false);
    now = TandemVmTestHunted.Run(now, 5.0, 2u);
    TandemVmAssert(player.VmInCombat(), "the engine's count is left alone");
    player.VmEngineSays(false);
    TandemVmAssert(!player.VmInCombat(), "until it says so");
    now = TandemVmTestHunted.Run(now, 20.0, 2u);
    TandemVmEqualInt(TandemVmGetInt("odd"), 0, "a normal end says nothing");
    TandemVmAssert(!player.tandemCountLost, "and the next fight is the engine's again");
  }

  // A hunter of each game: the one's end leaves the other's.
  public static func TestALocalHunterAndTheHosts() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    TandemVmSetInt("hunts 901", 1);
    player.VmEngineSays(true);
    player.TandemSetHostTracked(true);
    now = TandemVmTestHunted.Run(now, 15.0, 2u);
    player.TandemSetHostTracked(false);
    now = TandemVmTestHunted.Run(now, 15.0, 2u);
    TandemVmAssert(player.VmInCombat(), "ours hunts on");
    player.TandemSetHostTracked(true);
    player.VmEngineSays(false);
    now = TandemVmTestHunted.Run(now, 15.0, 2u);
    TandemVmAssert(player.VmInCombat(), "the host's hunts on");
    player.TandemSetHostTracked(false);
    TandemVmAssert(!player.VmInCombat(), "neither: out");
    TandemVmEqualInt(TandemVmGetInt("odd"), 0, "nothing odd");
  }

  // The session ends in the middle of the fight (TandemStealth.End takes the
  // host's word back): the engine's count is still left alone.
  public static func TestASessionEndsInAFight() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Fight(player, TandemVmTestHunted.Run(100.0, 1.0, 2u));
    now = TandemVmTestHunted.Run(now, 12.0, 2u);
    player.TandemSetHostTracked(false);
    now = TandemVmTestHunted.Run(now, 5.0, 0u);
    TandemVmAssert(player.VmInCombat(), "the proxy's tracker, until the engine drops it");
    player.VmEngineSays(false);
    TandemVmAssert(!player.VmInCombat(), "out");
  }

  // In combat and nobody known who hunts it, the count kept: said in the log
  // once a fight, our V left as it is.
  public static func TestAnOddCombatIsOnlySaid() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.VmEngineSays(true);
    now = TandemVmTestHunted.Run(now, 9.0, 2u);
    TandemVmEqualInt(TandemVmGetInt("odd"), 0, "ten seconds first");
    now = TandemVmTestHunted.Run(now, 60.0, 2u);
    TandemVmAssert(player.VmInCombat(), "left as it is");
    TandemVmAssert(player.tandemHuntSaid && !player.tandemCountLost, "said, the count trusted");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "no notice");
    player.VmEngineSays(false);
    TandemVmTestHunted.Run(now, 1.0, 2u);
    TandemVmAssert(!player.tandemHuntSaid, "the next fight may say it again");
  }

  // The engine's count kept: its word alone, never ours.
  public static func TestAKeptCountIsTheEngines() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    TandemVmEqualInt(TandemVmGetInt("count kept"), 1, "kept in a session");
    player.TandemCountEnds();
    TandemVmAssert(!player.tandemCountLost, "a down with the count kept");
    TandemVmSetInt("hunts 901", 1);
    now = TandemVmTestHunted.Run(now, 5.0, 2u);
    TandemVmAssert(!player.VmInCombat(), "the engine says when it is hunted");
    TandemVmTestHunted.Run(now, 1.0, 0u);
    TandemVmEqualInt(TandemVmGetInt("count kept"), 0, "the engine's own way out of a session");
  }

  // The feature off: a V that went down is told by who is around it.
  public static func TestALostCountIsLookedFor() -> Void {
    let player = TandemVmTestHunted.Start(true);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 1u);
    player.TandemCountEnds();
    TandemVmAssert(player.tandemCountLost, "a down the count was not kept through");
    TandemVmSetInt("hunts 901", 1);
    now = TandemVmTestHunted.Run(now, 1.0, 1u);
    TandemVmAssert(player.VmInCombat(), "hunted after its revive: in combat");
    TandemVmSetInt("hunts 901", 0);
    now = TandemVmTestHunted.Run(now, 1.0, 1u);
    TandemVmAssert(player.VmInCombat(), "two seconds");
    TandemVmTestHunted.Run(now, 2.0, 1u);
    TandemVmAssert(!player.VmInCombat(), "nobody any more: out");
    TandemVmEqualStr(TandemVmGetStr("fallback"), "", "the feature's own entry says it");
  }

  // The count lost, and the host's NPC hunts our V: that is somebody. No
  // flicker, and no word before its end.
  public static func TestALostCountTakesTheHostsWord() -> Void {
    let player = TandemVmTestHunted.Start(true);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.TandemCountEnds();
    now = TandemVmTestHunted.Fight(player, now);
    now = TandemVmTestHunted.Run(now, 30.0, 2u);
    TandemVmAssert(player.VmInCombat() && player.tandemLocalTracked, "nobody lets it out");
    player.TandemSetHostTracked(false);
    TandemVmTestHunted.Run(now, 3.0, 2u);
    TandemVmAssert(!player.VmInCombat(), "the host's NPC gone: out, the sleeping proxy no hunter");
  }

  // Stuck as in soak-guest, on a guest whose count was lost: out.
  public static func TestAStuckGuestWithALostCount() -> Void {
    let player = TandemVmTestHunted.Start(true);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.VmEngineSays(true);
    player.TandemCountEnds();
    TandemVmTestHunted.Run(now, 3.0, 2u);
    TandemVmAssert(!player.VmInCombat(), "let out");
  }

  // Another body (a load): its count is new.
  public static func TestALoadEndsALostCount() -> Void {
    let player = TandemVmTestHunted.Start(true);
    TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.TandemCountEnds();
    let again = TandemVmTestHunted.Start(false);
    TandemVmTestHunted.Run(200.0, 1.0, 2u);
    again.TandemCountEnds();
    TandemVmAssert(player.tandemCountLost && !again.tandemCountLost, "the new body's is kept");
  }

  // A V no session was with is the game's own.
  public static func TestAVAloneIsTheGames() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 0u);
    player.VmEngineSays(true);
    TandemVmTestHunted.Run(now, 60.0, 0u);
    TandemVmAssert(player.VmInCombat(), "alone since its load: untouched");
  }
}
