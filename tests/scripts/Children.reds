// A child of the crowd that another game's hit, effect or grab names: nothing
// of it here (Outcomes.reds IsChild).

public abstract class VmStubsChildren {
  // Its last reaction told: none.
  public static func TandemPresence_LastDyingReaction(npc: Uint32) -> Int32 {
    return -1;
  }

  public static func TandemPresence_UnreadLiesAsCopies(npc: Uint32, seated: Bool) -> Bool {
    return false;
  }

  public static func TandemPresence_ForgetCorpse(npc: Uint32) -> Void {}

  public static func TandemNpcRules_EffectDropped(dead: Bool, relicMark: Bool, ownMarker: Bool, valid: Bool) -> Bool {
    return dead || ownMarker || !valid;
  }
}

@addMethod(TandemOutcomes)
public func VmTestTakeStrike(event: TandemFightEvent, npcs: ref<TandemNpcs>) -> Void {
  this.TakeStrike(event, npcs);
}

@addMethod(TandemNpcs)
public func VmTestApplyEffect(event: TandemNpcEvent) -> Void {
  this.ApplyEffect(event);
}

public class VmDebuff extends StatusEffect_Record {
  public func GameplayTagsContains(item: CName) -> Bool {
    return Equals(item, n"Debuff");
  }
}

public class TandemVmTestChildren {
  // NPC 40 of ours, a child or not, player 2's puppet beside it.
  private static func Scene(child: Bool) -> ref<TandemTakedowns> {
    let takedowns = VmTakedowns.Scene();
    let record = new VmCharacterRecord();
    record.vmCrowd = true;
    record.vmChild = child;
    TandemVmSet("record:Character.Test", record);
    TandemVmSetStr("queued", "");
    TandemVmSetInt("reach", 0);
    return takedowns;
  }

  private static func Npcs() -> ref<TandemNpcs> {
    return (TandemVmGet("system:TandemSystem") as VmTakedownSystem).vmNpcs;
  }

  // A partner's device strikes it (a car, its NPC's bullet: the same way).
  private static func Strikes(child: Bool) -> String {
    TandemVmTestChildren.Scene(child);
    let event: TandemFightEvent;
    event.kind = 1;
    event.npc = 40u;
    event.player = 2u;
    event.damage = 20.0;
    event.flags = 2048;
    event.zone = 255;
    let outcomes = new TandemOutcomes();
    outcomes.Start(GetGameInstance());
    outcomes.VmTestTakeStrike(event, TandemVmTestChildren.Npcs());
    return TandemVmGetStr("queued");
  }

  public static func TestStruck() -> Void {
    TandemVmEqualStr(TandemVmTestChildren.Strikes(false), "health alone, nobody's hit; ", "a grown passer-by: its health falls");
    TandemVmEqualStr(TandemVmTestChildren.Strikes(true), "", "a child: nothing");
  }

  public static func TestGrabbed() -> Void {
    TandemVmTestChildren.Scene(false).VmTestRequest(40u, 2u, 1);
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 1 accepted false reason 5", "a grown passer-by: out of reach alone");
    TandemVmTestChildren.Scene(true).VmTestRequest(40u, 2u, 1);
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 1 accepted false reason 1", "a child");
  }

  // A burn from a partner's device.
  private static func Burns(child: Bool) -> Int32 {
    TandemVmTestChildren.Scene(child);
    TandemVmSet("record:BaseStatusEffect.VmChildBurn", new VmDebuff());
    let event: TandemNpcEvent;
    event.npc = 40u;
    event.player = 2u;
    event.record = t"BaseStatusEffect.VmChildBurn";
    event.flags = 0;
    let effects = VmScene.Effects();
    let had = ArraySize(effects.vmEffects);
    TandemVmTestChildren.Npcs().VmTestApplyEffect(event);
    return ArraySize(effects.vmEffects) - had;
  }

  public static func TestBurnt() -> Void {
    TandemVmEqualInt(TandemVmTestChildren.Burns(false), 1, "a grown passer-by burns");
    TandemVmEqualInt(TandemVmTestChildren.Burns(true), 0, "a child does not");
  }
}

@replaceMethod(TandemCorpses)
public static func RagdollState(body: ref<ScriptedPuppet>) -> String {
  return "its state";
}

public class VmSeenBodies extends AnimationSystemForcedVisibilityManager {
  public func QueueRequest(request: ref<ScriptableSystemRequest>) -> Void {}
}

@addMethod(TandemCorpses)
public func VmTestUnread(npc: Uint32, body: ref<ScriptedPuppet>) -> Bool {
  let watch = new TandemCorpseWatch();
  watch.npc = npc;
  watch.id = body.GetEntityID();
  watch.since = 1.0;
  watch.forcedAt = 4.0;
  return this.Unreadable(watch, body, "no physics body", 20.0);
}

// One dead all the same (our own game's doing): no ragdoll and no death
// animation of it on any game, so nothing is asked; anyone else's is asked of
// the others (CorpseSeen).
public class TandemVmTestChildCorpse {
  private static func Asks(child: Bool) -> Int32 {
    VmScene.Reset();
    let record = new VmCharacterRecord();
    record.vmChild = child;
    TandemVmSet("record:Character.Test", record);
    TandemVmSet("system:AnimationSystemForcedVisibilityManager", new VmSeenBodies());
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("corpse asks", 0);
    let corpses = new TandemCorpses();
    corpses.Start(GetGameInstance());
    TandemVmAssert(!corpses.VmTestUnread(40u, VmScene.Npc(9401ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0))), "watched no more");
    return TandemVmGetInt("corpse asks");
  }

  // Cerberus: dead by a test alone.
  public static func TestCerberus() -> Void {
    VmScene.Reset();
    TandemVmSet("system:AnimationSystemForcedVisibilityManager", new VmSeenBodies());
    TandemVmSetInt("fallbacks", 0);
    TandemVmSetInt("corpse asks", 0);
    let corpses = new TandemCorpses();
    corpses.Start(GetGameInstance());
    let body = VmScene.Npc(9402ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    body.vmType = gamedataNPCType.Cerberus;
    TandemVmAssert(!corpses.VmTestUnread(41u, body), "watched no more");
    TandemVmEqualInt(TandemVmGetInt("fallbacks") + TandemVmGetInt("corpse asks"), 0, "no lesser path");
  }

  public static func TestUnread() -> Void {
    TandemVmEqualInt(TandemVmTestChildCorpse.Asks(true), 0, "a child: none");
    TandemVmEqualInt(TandemVmTestChildCorpse.Asks(false), 1, "a grown one: the fallback");
  }
}
