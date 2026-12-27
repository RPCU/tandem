// scripts/tandem/Hunted.reds outside the game: our V in combat with nobody who
// hunts it, let out; a V whose count the engine dropped (it went down) in and
// out by who is found around it. The engine's own switch is the game's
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
  public static func TandemCombatRules_HuntWord(tracked: Bool, hunted: Bool, countLost: Bool, quietFor: Float) -> Int32 {
    if hunted {
      return countLost && !tracked ? 1 : 0;
    }
    return tracked && quietFor >= (countLost ? 2.0 : 10.0) ? 2 : 0;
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

  // soak-guest, 2026-12-27: told "started", went down, never told "stopped":
  // out of combat 10 s after its last hunter is gone, in the session and
  // after it.
  public static func TestAStuckVIsLetOut() -> Void {
    let player = TandemVmTestHunted.Start(false);
    TandemVmSetInt("hunts 901", 1);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.VmEngineSays(true);
    now = TandemVmTestHunted.Run(now, 30.0, 2u);
    TandemVmAssert(player.VmInCombat(), "hunted: in combat however long");
    TandemVmSetInt("hunts 901", 0);
    now = TandemVmTestHunted.Run(now, 5.0, 2u);
    TandemVmAssert(player.VmInCombat(), "a hunter out of the search a moment: nothing yet");
    now = TandemVmTestHunted.Run(now, 7.0, 0u);
    TandemVmAssert(!player.VmInCombat(), "nobody left who hunts it, the session over: let out");
    TandemVmAssert(!player.tandemLocalTracked, "nothing of this game holds it");
    TandemVmAssert(StrBeginsWith(TandemVmGetStr("fallback"), "combat let go: "), "said as a fallback");
    // And its next fight is still one.
    TandemVmSetInt("hunts 901", 1);
    now = TandemVmTestHunted.Run(now, 1.0, 0u);
    TandemVmAssert(player.VmInCombat(), "hunted again: in combat");
    TandemVmSetInt("hunts 901", 0);
    now = TandemVmTestHunted.Run(now, 3.5, 0u);
    TandemVmAssert(!player.VmInCombat(), "and out of it");
  }

  // In combat already as the session begins: ten seconds from there.
  public static func TestASessionBegunInAFight() -> Void {
    let player = TandemVmTestHunted.Start(false);
    player.VmEngineSays(true);
    TandemVmTestHunted.Run(100.0, 9.0, 2u);
    TandemVmAssert(player.VmInCombat(), "not let out by the first look");
  }

  // The same while another game's NPC hunts it: that word holds.
  public static func TestTheHostsWordHolds() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.VmEngineSays(true);
    player.TandemSetHostTracked(true);
    now = TandemVmTestHunted.Run(now, 15.0, 2u);
    TandemVmAssert(player.VmInCombat(), "the host's NPCs hunt it");
    player.TandemSetHostTracked(false);
    TandemVmAssert(!player.VmInCombat(), "they let go: out at once, nothing of ours holds it");
  }

  // A proxy, or an NPC held back, only keeps what it last knew.
  public static func TestASleepingBodyHuntsNobody() -> Void {
    let player = TandemVmTestHunted.Start(false);
    TandemVmSetInt("hunts 901", 1);
    TandemVmSetInt("asleep 901", 1);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 2u);
    player.VmEngineSays(true);
    TandemVmTestHunted.Run(now, 12.0, 2u);
    TandemVmAssert(!player.VmInCombat(), "its brain off: it hunts nobody");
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

  // A V no session was with is the game's own.
  public static func TestAVAloneIsTheGames() -> Void {
    let player = TandemVmTestHunted.Start(false);
    let now = TandemVmTestHunted.Run(100.0, 1.0, 0u);
    player.VmEngineSays(true);
    TandemVmTestHunted.Run(now, 60.0, 0u);
    TandemVmAssert(player.VmInCombat(), "alone since its load: untouched");
  }
}
