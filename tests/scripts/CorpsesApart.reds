// Bodies that lie on one game as nobody else's (scripts/tandem/Corpses.reds
// TickApart): seen to when our V comes near and does not look. A ragdoll here:
// "readable <npc>" and "takes <npc>" (a lay); made to ragdoll: "forced".

@replaceMethod(TandemCorpses)
public static func Ragdoll(body: ref<ScriptedPuppet>, why: String) -> Void {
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
  // presence::SettleBody and MayMoveBody as core has them.
  public static func TandemPresence_SettleBody(metres: Float, inView: Bool, tries: Int32, since: Float, off: Float) -> Int32 {
    if metres < 0.0 || metres > 70.0 || since >= 0.0 && since < 1.0 {
      return 0;
    }
    if metres >= 25.0 {
      return 3;
    }
    if tries >= 10 {
      return 2;
    }
    return inView && off <= 1.0 ? 0 : 1;
  }

  public static func TandemPresence_MayMoveBody(metres: Float, inView: Bool, off: Float) -> Bool {
    return !inView || metres < 0.0 || metres >= 25.0 || off > 1.0;
  }

  // How far off its place (cm).
  public static func TandemPresence_CorpseOff(npc: Uint32, entity: ref<Entity>, position: Vector4, limbs: Int32) -> Float {
    return Cast<Float>(TandemVmGetInt("apartCm")) / 100.0;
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

@addMethod(NPCPuppet)
public func VmTestRagdolls(on: Bool) -> Void {
  this.m_isRagdolling = on;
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
public func VmTestBack(npc: Uint32) -> Int32 {
  this.Back(npc);
  return ArraySize(this.m_apart);
}

@addMethod(TandemCorpses)
public func VmTestSettleFirst(now: Float) -> Bool {
  return this.VmTestSettles(this.m_apart[0], now);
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
    for key in ["forced", "corpse in view", "corpse asks", "answer waits", "readable", "answers", "sent", "lays", "fallbacks", "apartCm"] {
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
    TandemVmAssert(corpses.VmTestSettles(apart, now + 1.0), "laid, looked at once more after");
    TandemVmSetInt("apartCm", 40);
    TandemVmAssert(!corpses.VmTestSettles(apart, now + 2.0), "it did not stay: laid once more");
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

  // 40 m off it will not: tried on as long as our V is there, nothing said
  // (pair-corpse-far 2026-12-27: a notice for a body nobody could tell apart).
  // Then our V comes near: its ten tries start there.
  public static func TestFromFarItIsTriedOnUnsaid() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(40.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), true, false);
    let now = 100.0;
    while now < 130.0 {
      TandemVmAssert(corpses.VmTestSettles(apart, now), "kept");
      now += 1.0;
    }
    TandemVmEqualInt(TandemVmGetInt("fallbacks"), 0, "nothing said");
    TandemVmEqualInt(TandemVmGetInt("forced"), 30, "a ragdoll asked for each second");
    TandemVmEqualInt(apart.tries, 0, "none of them counted");
    VmScene.Player(1ul, new Vector4(30.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("readable", 1);
    TandemVmAssert(!corpses.VmTestSettles(apart, now), "read as we come near");
  }

  // Seen, and more than a metre off its place (or hanging in the air): put
  // right all the same.
  public static func TestOneFarOffIsPutRightSeen() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(8.0);
    let apart = corpses.VmTestApart(60u, EntityID.FromHash(9601ul), false, true);
    TandemVmSetInt("corpse in view", 1);
    TandemVmSetInt("apartCm", 60);
    corpses.VmTestSettles(apart, 100.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 0, "0.6 m: not under our V's eyes");
    TandemVmSetInt("apartCm", 140);
    corpses.VmTestSettles(apart, 101.0);
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "1.4 m: at once");
    TandemVmSetInt("apartCm", 5);
    TandemVmAssert(!corpses.VmTestSettles(apart, 102.0), "it stays there: done, left alone");
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "not laid again under our V's eyes");
  }

  // The engine let a far body's physics go and still says it ragdolls: only
  // then is its component turned off and on; not while it is on fire, nor in
  // the first second after its death.
  public static func TestOnlyAFreedOneStartsAnew() -> Void {
    TandemVmTestCorpsesApart.Start(8.0);
    let gone = "its physics body is no ragdoll";
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9601ul)) as NPCPuppet;
    TandemVmSetTime(100.0);
    TandemVmAssert(!TandemCorpses.Freed(body, gone), "one that never was a ragdoll");
    body.VmTestRagdolls(true);
    TandemVmAssert(TandemCorpses.Freed(body, gone), "its physics gone");
    TandemVmAssert(!TandemCorpses.Freed(body, "20 bodies told, the copy's ragdoll has 22"), "one that is there");
    body.tandemFellAt = 99.5;
    TandemVmAssert(!TandemCorpses.Freed(body, gone), "dead for half a second");
    body.tandemFellAt = 90.0;
    VmScene.Effects().Add(body.GetEntityID(), VmScene.Record(t"BaseStatusEffect.Burning", gamedataStatusEffectType.Burning, []), EntityID.FromHash(0ul));
    TandemVmAssert(!TandemCorpses.Freed(body, gone), "on fire");
  }

  // Near, and it will not: said once it was tried.
  public static func TestOneThatWillNotIsSaid() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(20.0);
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

  // Our V took a body its owner would not give, and let it fall 8.8 m off
  // (pair-corpse-pose 2026-12-27: it stayed there): laid where it lies on every
  // other game, seen or not; not one nobody told us of.
  public static func TestARefusedPickUpGoesBack() -> Void {
    let corpses = TandemVmTestCorpsesApart.Start(8.0);
    TandemVmEqualInt(corpses.VmTestBack(60u), 0, "none told of it");
    corpses.VmTestTold(60u);
    TandemVmEqualInt(corpses.VmTestBack(60u), 1, "to be put back");
    TandemVmSetInt("corpse in view", 1);
    TandemVmSetInt("apartCm", 880);
    TandemVmAssert(corpses.VmTestSettleFirst(100.0), "laid");
    TandemVmEqualInt(TandemVmGetInt("lays"), 1, "where it lay, under our V's eyes");
    TandemVmSetInt("apartCm", 2);
    TandemVmAssert(!corpses.VmTestSettleFirst(101.0), "and it stays");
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
