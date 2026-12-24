// scripts/tandem/Npcs.reds' hand-over of an NPC we run (regions.md §4)
// outside the game: what Give reads of the NPC, asks the rules
// (TandemNpcRules, core/include/tandem/npcs.hpp) and says to the new owner.

// The rules as core/src/npcs.cpp answers them; TandemRegions' natives record
// what was said.
public abstract class VmStubsNpcs {
  public static func TandemNpcRules_GiveRefused(holds: Bool, dead: Bool, down: Bool, bodyDead: Bool, pinned: Bool, seated: Bool, takedown: Bool, away: Bool) -> Bool {
    return holds || dead || down || bodyDead || pinned || seated || takedown || away;
  }

  public static func TandemNpcRules_StoryNpc(marked: Bool, affiliation: Int32, priority: Int32) -> Bool {
    return marked || (affiliation >= 1 && affiliation <= 5) || priority == 1;
  }

  public static func TandemNpcRules_HandFlags(inCombat: Bool, defeated: Bool) -> Int32 {
    return (inCombat ? 1 : 0) + (defeated ? 2 : 0);
  }

  // Whom it fights: the new owner first, else the first (player i + 1).
  public static func TandemNpcRules_FightTarget(fighting: array<Bool>, to: Uint32) -> Uint32 {
    let target = 0u;
    let i = 0;
    while i < ArraySize(fighting) {
      let p = Cast<Uint32>(i + 1);
      if fighting[i] && (target == 0u || p == to) {
        target = p;
      }
      i += 1;
    }
    return target;
  }

  public static func TandemNpcRules_HostileMask(hostile: array<Bool>) -> Int32 {
    let mask = 0;
    let bit = 1;
    for h in hostile {
      if h {
        mask += bit;
      }
      bit *= 2;
    }
    return mask;
  }

  // kCarriedLeft = 0.1 s, kCarried = 8.
  public static func TandemNpcRules_CarriesEffect(left: Float, count: Int32) -> Bool {
    return left > 0.1 && count < 8;
  }

  // The plugin's plan of crowd null areas: nothing to place or remove.
  public static func TandemRegions_NullSteps(now: Float, on: Bool) -> array<TandemNullStep> {
    let none: array<TandemNullStep>;
    return none;
  }

  // TandemVmSetInt("holds", 1): our V holds its region.
  public static func TandemRegions_Holds(player: Uint32) -> Bool {
    return TandemVmGetInt("holds") != 0;
  }

  public static func TandemRegions_Give(npc: Uint32, to: Uint32, x: Float, y: Float, z: Float, yaw: Float, health: Float, poise: Float, flags: Int32, target: Uint32, hostileTo: Int32, drawnIn: Int32, highLevel: Int32, effects: array<TweakDBID>, remaining: array<Float>, stacks: array<Int32>) -> Void {
    TandemVmSetStr("give", s"\(npc) to \(to) at \(x) \(y) \(z) health \(health) poise \(poise) flags \(flags) target \(target) hostile \(hostileTo) effects \(TandemBosses.Names(effects)) stacks \(TandemBosses.Ints(stacks))");
  }

  public static func TandemProgress_ForgetScale(npc: Uint32) -> Void {
    TandemVmSetStr("forgotScale", s"\(npc)");
  }

  public static func TandemRegions_Refuse(npc: Uint32) -> Void {
    TandemVmSetStr("refused", s"\(npc)");
  }

  public static func TandemRegions_Pin(npc: Uint32) -> Void {
    TandemVmSetStr("pinned", s"\(npc)");
  }

  // TandemVmSetInt("away", 1): our V is away from its body.
  public static func TandemAway_Ours() -> TandemAwayState {
    let away: TandemAwayState;
    away.flags = TandemVmGetInt("away");
    return away;
  }
}

@addMethod(TandemNpcs)
public func VmTestKnow(npc: Uint32, id: EntityID) -> ref<TandemNpcKnown> {
  let known = new TandemNpcKnown();
  known.npc = npc;
  known.id = id;
  known.health = -1.0;
  known.poise = -1.0;
  ArrayPush(this.m_known, known);
  return known;
}

@addMethod(TandemNpcs)
public func VmTestGive(npc: Uint32, to: Uint32) -> Void {
  this.m_you = 1u;
  this.Give(npc, to);
}

@addMethod(TandemNpcs)
public func VmTestCounts() -> String {
  return s"known \(ArraySize(this.m_known)) proxies \(ArraySize(this.m_proxies))";
}

public class TandemVmTestNpcGive {
  // Nothing of it here: given blind (flag 8), forgotten.
  public static func TestBlind() -> Void {
    VmScene.Reset();
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    npcs.VmTestKnow(5u, EntityID.FromHash(9005ul));
    npcs.VmTestGive(5u, 2u);
    TandemVmEqualStr(TandemVmGetStr("give"), "5 to 2 at 0 0 0 health -1 poise -1 flags 8 target 0 hostile 0 effects none stacks none", "blind");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 0", "forgotten");
  }

  // GiveRefused is asked what the NPC is (dead, down, its body dead, pinned:
  // a quest NPC, seated, in a takedown, our V away) and whether we hold its
  // region; refused, it stays ours, pinned too when it is one.
  public static func TestRefused() -> Void {
    VmScene.Reset();
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let body = VmScene.Npc(9006ul, t"Character.Test", new Vector4(1.0, 2.0, 3.0, 1.0));
    let known = npcs.VmTestKnow(6u, body.GetEntityID());
    known.dead = true;
    npcs.VmTestGive(6u, 2u);
    TandemVmEqualStr(TandemVmGetStr("refused"), "6", "a corpse stays where it fell");
    TandemVmEqualStr(TandemVmGetStr("log"), "regions: handover of npc 6 to player 2 refused", "said");
    known.dead = false;
    body.vmQuest = true;
    npcs.VmTestGive(6u, 2u);
    TandemVmEqualStr(TandemVmGetStr("pinned"), "6", "a quest NPC: pinned");
    TandemVmEqualStr(TandemVmGetStr("log"), "regions: handover of npc 6 to player 2 refused (pinned)", "said");
    body.vmQuest = false;
    // A story character no quest points at now (Judy: its record's spawn
    // priority Quest, no affiliation): pinned all the same.
    TandemVmSetStr("pinned", "");
    VmScene.Character(t"Character.Test").vmStory = true;
    npcs.VmTestGive(6u, 2u);
    TandemVmEqualStr(TandemVmGetStr("pinned"), "6", "a story character: pinned by its record");
    VmScene.Character(t"Character.Test").vmStory = false;
    TandemVmSetInt("away", 1);
    TandemVmSetStr("refused", "");
    npcs.VmTestGive(6u, 2u);
    TandemVmEqualStr(TandemVmGetStr("refused"), "6", "our V away from its body: not now");
    TandemVmEqualStr(TandemVmGetStr("give"), "", "never given");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 1 proxies 0", "still ours");
  }

  // Given: its place, health and poise (fractions), whom it is hostile to
  // (HostileMask: bit player - 1), its effects with time left (CarriesEffect)
  // and their stacks; it becomes a proxy here.
  public static func TestGiven() -> Void {
    VmScene.Reset();
    let player = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    let body = VmScene.Npc(9007ul, t"Character.Test", new Vector4(1.0, 2.0, 3.0, 1.0));
    body.vmAttitude.vmTowards = EAIAttitude.AIA_Hostile;
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 80.0);
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Poise, 50.0);
    let burning = VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []);
    let blink = VmScene.Record(t"BaseStatusEffect.Blink", gamedataStatusEffectType.Misc, []);
    let long = VmScene.Effects().Add(body.GetEntityID(), burning, EntityID.FromHash(0ul));
    long.vmLeft = 5.0;
    long.vmStacks = 2u;
    let short = VmScene.Effects().Add(body.GetEntityID(), blink, EntityID.FromHash(0ul));
    short.vmLeft = 0.05;
    npcs.VmTestKnow(7u, body.GetEntityID());
    npcs.VmTestGive(7u, 2u);
    TandemVmEqualStr(TandemVmGetStr("give"), "7 to 2 at 1 2 3 health 0.8 poise 0.5 flags 0 target 0 hostile 1 effects BaseStatusEffect.Burning stacks 2", "what the new owner is told");
    TandemVmEqualStr(npcs.VmTestCounts(), "known 0 proxies 1", "a proxy of theirs now");
    TandemVmEqualStr(TandemVmGetStr("forgotScale"), "7", "our scaling of it is the new owner's to say");
    TandemVmAssert(IsDefined(player), "our V");
  }
}
