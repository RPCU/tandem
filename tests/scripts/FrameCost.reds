// The cuts in what a frame costs keep what they skipped the same
// (netcode.md, "Frame cost"; what they save: Cost.reds).

// An NPC's senses that see whom the test says ("sees": 1 our copy of a V).
public class VmSenses extends SenseComponent {
  public func IsAgentVisible(object: wref<GameObject>) -> Bool {
    return TandemVmGetInt("sees") == 1;
  }
}

@addMethod(ScriptedPuppet)
public func VmTestSenses(senses: ref<SenseComponent>) -> Void {
  this.m_sensesComponent = senses;
}

public abstract class VmStubsFrameCost {
  // combat::PuppetSeenSince, its look gap a second.
  public static func TandemCombatRules_PuppetSeenSince(seen: Bool, since: Float, last: Float, now: Float, cooldown: Float) -> Float {
    TandemVmSetInt("sight asked", TandemVmGetInt("sight asked") + 1);
    if since >= 0.0 && since <= last && last <= now && now - last <= 1.0 {
      return since;
    }
    return seen ? now : -1.0;
  }
}

// The level its owner's word gives that proxy, on the pass's own way.
@addMethod(TandemLevels)
public func VmTestLevelFor(proxy: ref<TandemNpcProxy>) -> Float {
  let row = this.RowOf(proxy);
  return row < 0 ? 0.0 : this.m_npcLevels[row];
}

@addMethod(TandemNpcs)
public func VmTestLevels() -> ref<TandemLevels> {
  return this.m_levels;
}

@addMethod(TandemNpcs)
public func VmTestWithout(npc: Uint32) -> Void {
  let kept: array<ref<TandemNpcProxy>>;
  for proxy in this.m_proxies {
    if proxy.npc != npc {
      ArrayPush(kept, proxy);
    }
  }
  this.m_proxies = kept;
}

@addMethod(TandemTime)
public func VmTestApplied(id: EntityID) -> Int32 {
  this.m_game = GetGameInstance();
  if EntityID.IsDefined(id) {
    let entry = new TandemTimeApplied();
    entry.id = id;
    entry.factor = 0.3;
    ArrayPush(this.m_applied, entry);
  }
  this.Apply(TandemVmGet("system:TandemSystem") as TandemSystem, false);
  return ArraySize(this.m_applied);
}

// `count` devices with no state, looked at over `seconds` at `fps`: how many
// looks that made.
@addMethod(TandemDevices)
public func VmTestLooks(count: Int32, seconds: Float, fps: Float) -> Int32 {
  ArrayClear(this.m_devices);
  let i = 0;
  while i < count {
    ArrayPush(this.m_devices, new TandemDevice());
    i += 1;
  }
  this.m_cursor = 0;
  this.m_looksDue = 0.0;
  this.m_lookedAt = 100.0;
  let frame = 1;
  while Cast<Float>(frame) <= seconds * fps {
    this.LookAround(100.0 + Cast<Float>(frame) / fps);
    frame += 1;
  }
  return this.m_cursor;
}

public class TandemVmTestFrameCost {
  // A proxy's row in the owners' levels moves when another's goes: it still
  // reads its own.
  public static func TestALevelRowMoves() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let first = npcs.VmTestProxy(31u, EntityID.FromHash(9401ul));
    let second = npcs.VmTestProxy(32u, EntityID.FromHash(9402ul));
    let silent = npcs.VmTestProxy(33u, EntityID.FromHash(9403ul));
    let levels = npcs.VmTestLevels();
    levels.OnNpc(31u, 10.0, 100.0);
    levels.OnNpc(32u, 20.0, 200.0);
    TandemVmAssert(levels.VmTestLevelFor(first) == 10.0 && levels.VmTestLevelFor(second) == 20.0, "each its own");
    TandemVmAssert(levels.VmTestLevelFor(silent) == 0.0, "nothing said of the third");
    levels.Forget(31u);
    TandemVmAssert(levels.VmTestLevelFor(second) == 20.0, "its row moved: still its own");
    TandemVmAssert(levels.VmTestLevelFor(first) == 0.0, "forgotten");
    levels.OnNpc(33u, 30.0, 300.0);
    TandemVmAssert(levels.VmTestLevelFor(silent) == 30.0, "said at last");
  }

  // A proxy's place in the list, as those before it go.
  public static func TestAProxysPlaceMoves() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestProxy(41u, EntityID.FromHash(9411ul));
    npcs.VmTestProxy(42u, EntityID.FromHash(9412ul));
    TandemVmEqualInt(npcs.ProxyPlace(42u, -1), 1, "looked up");
    TandemVmEqualInt(npcs.ProxyPlace(42u, 0), 1, "not where it was thought");
    npcs.VmTestWithout(41u);
    TandemVmEqualInt(npcs.ProxyPlace(42u, 1), 0, "moved up");
    TandemVmEqualInt(npcs.ProxyPlace(41u, 0), -1, "gone, another in its place");
  }

  // No bubble: nobody's place is asked; whom a bubble left slowed is still
  // given back.
  public static func TestNoBubbleAsksNobody() -> Void {
    TandemVmTestTimeBubble.Begin();
    let system = TandemVmGet("system:TandemSystem") as TandemSystem;
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    VmScene.Npc(9421ul, t"Character.Test", new Vector4(1.0, 0.0, 0.0, 1.0));
    npcs.VmTestProxy(51u, EntityID.FromHash(9421ul));
    system.m_npcs = npcs;
    system.m_you = 2u;
    let time = new TandemTime();
    time.VmBubble(GetGameInstance(), system, 0);
    TandemVmEqualInt(TandemVmGetInt("bubble people"), 1, "a scan: the NPC's place given");
    TandemVmSetInt("quiet", 1);
    time.VmBubble(GetGameInstance(), system, 0);
    TandemVmEqualInt(TandemVmGetInt("bubble people"), 0, "over: core told, nobody looked up");
    TandemVmEqualInt(time.VmTestApplied(EntityID.FromHash(0ul)), 0, "nobody slowed");
    TandemVmEqualInt(time.VmTestApplied(EntityID.FromHash(9499ul)), 0, "one still slowed: given back");
  }

  // As many looks a second at any frame rate, a frame's never over 32.
  public static func TestDeviceLooksByTheSecond() -> Void {
    let devices = new TandemDevices();
    let slow = devices.VmTestLooks(3000, 2.0, 30.0);
    let fast = devices.VmTestLooks(3000, 2.0, 120.0);
    TandemVmAssert(Abs(slow - 1920) <= 32, s"30 fps: \(slow)");
    TandemVmAssert(Abs(fast - 1920) <= 32, s"120 fps: \(fast)");
    TandemVmEqualInt(devices.VmTestLooks(3000, 1.0, 1.0), 32, "after a stall: a frame's");
  }

  // One that sees no puppet asks nothing more; one that does is timed from
  // its first sight, and let go a while after its last.
  public static func TestSightTimedOnlyWhenSeen() -> Void {
    VmScene.Reset();
    TandemVmSetInt("sees", 0);
    TandemVmSetInt("sight asked", 0);
    let ours = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let puppet = VmScene.Npc(9431ul, t"Character.Test", new Vector4(1.0, 0.0, 0.0, 1.0));
    let npc = VmScene.Npc(9432ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    npc.VmTestSenses(new VmSenses());
    let watched: array<ref<GameObject>>;
    ArrayPush(watched, ours);
    ArrayPush(watched, puppet);
    TandemVmSetTime(10.0);
    TandemShots.Look(npc, watched, 1u);
    TandemVmAssert(npc.tandemSeenSince[1] < 0.0 && TandemVmGetInt("sight asked") == 0, "unseen: nothing asked");
    TandemVmSetInt("sees", 1);
    TandemShots.Look(npc, watched, 1u);
    TandemVmAssert(npc.tandemSeenSince[1] == 10.0 && npc.tandemSeenLast[1] == 10.0, "seen: from now");
    TandemVmAssert(npc.tandemSeenSince[0] < 0.0, "our V is the engine's own");
    TandemVmSetInt("sees", 0);
    TandemVmSetTime(10.5);
    TandemShots.Look(npc, watched, 1u);
    TandemVmAssert(npc.tandemSeenSince[1] == 10.0, "out of sight a moment: kept");
    TandemVmSetTime(12.0);
    TandemShots.Look(npc, watched, 1u);
    TandemVmAssert(npc.tandemSeenSince[1] < 0.0, "a while: let go");
  }

  // A text of the party HUD is given to its widget when it changes, no more.
  public static func TestAHudTextSaidOnce() -> Void {
    let entry = new TandemPartyEntry();
    TandemVmAssert(entry.Say(null, 1, "down"), "new");
    TandemVmAssert(!entry.Say(null, 1, "down"), "the same: nothing");
    TandemVmAssert(entry.Say(null, 0, "down"), "another text's");
    TandemVmAssert(entry.Say(null, 1, ""), "gone");
    TandemVmAssert(!entry.Say(null, 1, ""), "still gone");
  }
}
