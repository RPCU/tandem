// Bodies that lie on one game as nobody else's (scripts/tandem/Corpses.reds
// TickApart): seen to when our V comes near and does not look. A ragdoll here:
// "readable <npc>" and "takes <npc>" (a lay); made to ragdoll: "forced".

@replaceMethod(TandemCorpses)
public static func Ragdoll(body: ref<ScriptedPuppet>) -> Void {
  TandemVmSetInt("forced", TandemVmGetInt("forced") + 1);
}

@wrapMethod(TandemSummons)
public static func InView(game: GameInstance, body: ref<GameObject>) -> Bool {
  return TandemVmGetInt("corpse in view") == 1 || wrappedMethod(game, body);
}

@wrapMethod(TandemNpcs)
public final func ProxyEntity(npc: Uint32) -> EntityID {
  if npc == 60u {
    return EntityID.FromHash(9601ul);
  }
  return wrappedMethod(npc);
}

public abstract class VmStubsCorpsesApart {
  // presence::SettleBody as core has it.
  public static func TandemPresence_SettleBody(metres: Float, inView: Bool, tries: Int32, since: Float) -> Int32 {
    if metres < 0.0 || metres > 70.0 || since >= 0.0 && since < 1.0 {
      return 0;
    }
    if tries >= 10 {
      return 2;
    }
    return inView && metres < 25.0 ? 0 : 1;
  }

  public static func TandemPresence_AskCorpse(npc: Uint32) -> Void {
    TandemVmSetInt("corpse asks", TandemVmGetInt("corpse asks") + 1);
  }

  public static func TandemPresence_TakeCorpseSeen(npc: Uint32) -> Bool {
    let answered = TandemVmGetInt("answer waits") == 1;
    TandemVmSetInt("answer waits", 0);
    return answered;
  }

  public static func TandemPresence_TakeCorpseAsks() -> array<Uint32> {
    let asks: array<Uint32>;
    return asks;
  }

  public static func TandemPresence_AnswerCorpse(npc: Uint32, entity: ref<Entity>, position: Vector4, yaw: Float) -> String {
    if TandemVmGetInt("readable") == 0 {
      return "no physics body";
    }
    TandemVmSetInt("answers", TandemVmGetInt("answers") + 1);
    return "";
  }

  public static func TandemPresence_SendCorpse(npc: Uint32, entity: ref<Entity>, position: Vector4, yaw: Float) -> String {
    if TandemVmGetInt("readable") == 0 {
      return "no physics body";
    }
    TandemVmSetInt("sent", TandemVmGetInt("sent") + 1);
    return "";
  }
}

@addMethod(TandemCorpses)
public func VmTestApart(npc: Uint32, id: EntityID, ours: Bool, told: Bool) -> ref<TandemCorpseApart> {
  this.SetApart(npc, id, ours, told, "a test");
  return this.m_apart[ArraySize(this.m_apart) - 1];
}

@addMethod(TandemCorpses)
public func VmTestSettles(apart: ref<TandemCorpseApart>, now: Float) -> Bool {
  return this.Settles(apart, now, new TandemNpcs());
}

@addMethod(TandemCorpses)
public func VmTestTold(npc: Uint32) -> Int32 {
  this.Told(npc, 100.0);
  return ArraySize(this.m_shown);
}

public class TandemVmTestCorpsesApart {
  private static func Start(metres: Float) -> ref<TandemCorpses> {
    VmScene.Reset();
    TandemVmSet("system:AnimationSystemForcedVisibilityManager", new VmSeenBodies());
    for key in ["forced", "corpse in view", "corpse asks", "answer waits", "readable", "answers", "sent", "lays", "fallbacks"] {
      TandemVmSetInt(key, 0);
    }
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    VmScene.Npc(9601ul, t"Character.Test", new Vector4(metres, 0.0, 0.0, 1.0));
    let corpses = new TandemCorpses();
    corpses.Start(GetGameInstance());
    return corpses;
  }

  // Ours, 82 m off (pair-street-fill 2026-12-27, npc 383): the partner beside
  // it says how it lies; laid so as our V comes near, not before, not seen.
  public static func TestOursIsLaidAsWeComeNear() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(82.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), true, false);
    TandemVmSetInt("answer waits", 1);
    let now = 100.0;
    while now < 130.0 {
      TandemVmAssert(corpses.VmTestSettles(apart, now), "kept while it is far");
      now += 0.5;
    }
    TandemVmAssert(apart.told, "the partner's word taken");
    TandemVmEqualInt(TandemVmGetInt("lays") + TandemVmGetInt("forced"), 0, "nothing done to it from afar");
    VmScene.Player(1ul, new Vector4(72.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("corpse in view", 1);
    corpses.VmTestSettles(apart, now);
    TandemVmEqualInt(TandemVmGetInt("lays"), 0, "not under our V's eyes");
    TandemVmSetInt("corpse in view", 0);
    TandemVmAssert(corpses.VmTestSettles(apart, now + 1.0), "laid, once more after");
    TandemVmAssert(!corpses.VmTestSettles(apart, now + 2.0), "laid twice: done");
    TandemVmEqualInt(TandemVmGetInt("lays"), 2, "as told");
    TandemVmEqualInt(TandemVmGetInt("fallbacks") + TandemVmGetInt("sent"), 0, "no lesser path, no word of ours over it");
  }

  // Nobody saw it: ours read as we come near, and told.
  public static func TestOursUnseenIsReadAndTold() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(50.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), true, false);
    TandemVmSetInt("corpse in view", 1);
    TandemVmAssert(corpses.VmTestSettles(apart, 100.0), "no ragdoll yet");
    TandemVmEqualInt(TandemVmGetInt("forced"), 1, "made to, too far to be seen moving");
    TandemVmSetInt("readable", 1);
    TandemVmAssert(!corpses.VmTestSettles(apart, 101.0), "read");
    TandemVmEqualInt(TandemVmGetInt("sent"), 1, "and told");
  }

  // Asked of us: told once, wherever our V is; then laid as told if that is
  // another's word.
  public static func TestTheirsIsAnsweredOnce() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(100.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), false, false);
    corpses.VmTestSettles(apart, 100.0);
    TandemVmEqualInt(TandemVmGetInt("answers"), 0, "not readable");
    TandemVmSetInt("readable", 1);
    corpses.VmTestSettles(apart, 101.0);
    corpses.VmTestSettles(apart, 102.0);
    corpses.VmTestSettles(apart, 103.0);
    TandemVmEqualInt(TandemVmGetInt("answers"), 1, "told once");
    TandemVmEqualInt(corpses.VmTestTold(60u), 0, "its owner's word is not laid at once");
    TandemVmAssert(apart.told && corpses.VmTestSettles(apart, 104.0), "but as our V comes near");
    TandemVmEqualInt(TandemVmGetInt("lays"), 0, "100 m off");
  }

  // Near, and it will not: said once it was tried.
  public static func TestOneThatWillNotIsSaid() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(30.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), true, false);
    let now = 100.0;
    let kept = true;
    while now < 130.0 && kept {
      TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "not said while it is tried");
      kept = corpses.VmTestSettles(apart, now);
      now += 0.5;
    }
    TandemVmAssert(!kept, "given up");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 1, "said");
  }

  // Gone for good: forgotten, nothing said.
  public static func TestOneGone() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(30.0);
    let apart = corpses.VmTestApart(61u, EntityID.FromHash(9699ul), true, false);
    TandemVmAssert(corpses.VmTestSettles(apart, 100.0), "a moment");
    TandemVmAssert(!corpses.VmTestSettles(apart, 131.0), "for good");
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing said");
  }
}
