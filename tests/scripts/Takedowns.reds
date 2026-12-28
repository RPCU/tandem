// scripts/tandem/Takedowns.reds outside the game: a guest's request checked
// by the host (OnRequest: what it reads of the NPC, the puppet and who holds
// it, then core's rules, TandemTakedownRules: core/src/takedowns.cpp), and
// whom our V's own action holds.

public abstract class VmStubsTakedowns {
  public static func TweakDBInterface_GetBool(path: TweakDBID, defaultValue: Bool) -> Bool {
    return defaultValue;
  }

  // Nobody of ours is a massive target, talks like a bystander or sells.
  public static func Character_Record_ForceCanHaveGenericTalk() -> Bool {
    return false;
  }

  public static func Character_Record_VendorID() -> wref<Vendor_Record> {
    return null;
  }

  public static func Entity_MatchVisualTag(visualTag: CName) -> Bool {
    return false;
  }

  public static func TandemTakedownRules_KindName(kind: Int32) -> String {
    let names = ["grab", "release", "takedown", "knockout", "animate", "finisher", "pick up", "drop", "throw", "dispose"];
    return kind >= 1 && kind <= 10 ? names[kind - 1] : s"action \(kind)";
  }

  public static func TandemTakedownRules_GuestHold(kind: Int32) -> Int32 {
    if kind == 7 {
      return 2;
    }
    if kind == 1 {
      return 1;
    }
    if kind == 6 {
      return 4;
    }
    return kind == 3 || kind == 4 || kind == 5 || kind == 9 || kind == 10 ? 3 : 0;
  }

  public static func TandemTakedownRules_Early(body: Bool, puppet: Bool, heldByOther: Bool, kind: Int32, dead: Bool, defeated: Bool, unconscious: Bool) -> Int32 {
    TandemVmSetStr("early", s"body \(body) puppet \(puppet) other \(heldByOther) kind \(kind) dead \(dead) defeated \(defeated) unconscious \(unconscious)");
    if !body || !puppet {
      return 1;
    }
    if heldByOther && kind != 2 {
      return 2;
    }
    if kind == 1 && (dead || defeated || unconscious) {
      return 1;
    }
    if kind >= 3 && kind <= 6 && dead {
      return 1;
    }
    return 0;
  }

  public static func TandemTakedownRules_NeedsReach(kind: Int32) -> Bool {
    return kind == 1 || kind == 7;
  }

  public static func TandemTakedownRules_Reach() -> Float {
    return 6.0;
  }

  public static func TandemTakedownRules_Late(kind: Int32, finisherHolds: Bool, dead: Bool, defeated: Bool, unconscious: Bool, held: Bool, heldByThem: Bool) -> Int32 {
    TandemVmSetStr("late", s"kind \(kind) finisher \(finisherHolds) held \(held) theirs \(heldByThem)");
    if kind == 6 && !finisherHolds {
      return 3;
    }
    if kind == 7 && !dead && !defeated && !unconscious && !held {
      return 3;
    }
    if (kind == 8 || kind == 9) && (!held || !heldByThem) {
      return 4;
    }
    return 0;
  }

  public static func TandemTakedownRules_NeedsScene(kind: Int32) -> Bool {
    return kind != 2 && kind != 8 && kind != 9 && kind != 10;
  }

  // TandemVmSetInt("reach", 1): in reach as the guest saw it.
  public static func TandemNative_InReach(player: Uint32, npc: Uint32, puppetAt: Vector4, npcAt: Vector4, limit: Float) -> Bool {
    TandemVmSetStr("reachAsked", s"\(player) \(npc) \(limit)");
    return TandemVmGetInt("reach") != 0;
  }

  public static func TandemNative_SendNpcHold(npc: Uint32, player: Uint32, how: Int32, name: CName) -> Void {}

  public static func TandemNative_SendNpcActionReply(player: Uint32, npc: Uint32, kind: Int32, accepted: Bool, reason: Int32) -> Void {
    TandemVmSetStr("reply", s"to \(player) npc \(npc) kind \(kind) accepted \(accepted) reason \(reason)");
  }

  public static func TandemNative_SendNpcAction(npc: Uint32, kind: Int32, name: CName, record: TweakDBID, entity: EntityID, amount: Float, direction: Vector4) -> Void {
    TandemVmSetStr("sent", s"\(npc) kind \(kind)");
  }
}

// The session's NPCs as a test sets them (TandemSystem.NpcsSync).
public class VmTakedownSystem extends VmTandemSystem {
  public let vmNpcs: ref<TandemNpcs>;

  public func NpcsSync() -> ref<TandemNpcs> {
    return this.vmNpcs;
  }
}

@addMethod(TandemTakedowns)
public func VmTestRequest(npc: Uint32, player: Uint32, action: Int32) -> Void {
  this.m_you = 1u;
  let event: TandemNpcAction;
  event.kind = 1;
  event.npc = npc;
  event.player = player;
  event.action = action;
  event.name = n"None";
  event.record = TDBID.None();
  event.entity = EntityID.FromHash(0ul);
  event.amount = 0.0;
  event.dx = 0.0;
  event.dy = 0.0;
  event.dz = 0.0;
  event.accepted = false;
  event.reason = 0;
  this.OnRequest(event);
}

@addMethod(TandemTakedowns)
public func VmTestHeldBy(npc: Uint32, player: Uint32, how: Int32) -> Void {
  this.Hold(npc, player, how, n"None");
}

public abstract class VmTakedowns {
  // The host (player 1) with its NPC 40 (a body at 2 m) and player 2's
  // puppet beside it.
  public static func Scene() -> ref<TandemTakedowns> {
    VmScene.Reset();
    TandemVmSetInt("host", 1);
    TandemVmSetInt("you", 1);
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    let system = new VmTakedownSystem();
    TandemVmSet("system:TandemSystem", system);
    let npcs = new TandemNpcs();
    npcs.Start(GetGameInstance());
    system.vmNpcs = npcs;
    let body = VmScene.Npc(9401ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    npcs.VmTestKnow(40u, body.GetEntityID());
    let puppet = VmScene.Npc(9402ul, t"Character.Puppet", new Vector4(1.0, 0.0, 0.0, 1.0));
    ArrayPush(system.vmPlayers, 2u);
    ArrayPush(system.vmPuppets, puppet);
    return new TandemTakedowns();
  }
}

@wrapMethod(TandemCorpses)
public static func Watch(game: GameInstance, npc: Uint32, id: EntityID) -> Void {
  TandemVmSetStr("read anew", TandemVmGetStr("read anew") + s"\(npc) ");
  wrappedMethod(game, npc, id);
}

@addMethod(TandemTakedowns)
public func VmTestOwn(npc: Uint32, kind: Int32) -> Void {
  this.LiesAnew(npc, kind);
}

public class TandemVmTestTakedowns {
  // A body of ours carried off and put down, long after its death: where it
  // then lies is read and told anew; not one that lives.
  public static func TestADroppedBodyIsReadAnew() -> Void {
    let takedowns = VmTakedowns.Scene();
    TandemVmSetStr("read anew", "");
    takedowns.VmTestOwn(40u, 8);
    TandemVmEqualStr(TandemVmGetStr("read anew"), "", "it lives");
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9401ul));
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    takedowns.VmTestOwn(40u, 7);
    TandemVmEqualStr(TandemVmGetStr("read anew"), "", "picked up: not yet");
    takedowns.VmTestOwn(40u, 8);
    takedowns.VmTestOwn(40u, 9);
    TandemVmEqualStr(TandemVmGetStr("read anew"), "40 40 ", "put down, thrown");
  }

  // No puppet of that player here: not possible (1).
  public static func TestNoPuppet() -> Void {
    let takedowns = VmTakedowns.Scene();
    takedowns.VmTestRequest(40u, 3u, 3);
    TandemVmEqualStr(TandemVmGetStr("early"), "body true puppet false other false kind 3 dead false defeated false unconscious false", "what the rule was asked");
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 3 npc 40 kind 3 accepted false reason 1", "refused");
    TandemVmEqualStr(TandemVmGetStr("log"), "takedowns: player 3 asks takedown on 40: refused (reason 1)", "said");
  }

  // Our V holds it: another V's takedown refused (2); its release is not.
  public static func TestHeldByAnother() -> Void {
    let takedowns = VmTakedowns.Scene();
    takedowns.VmTestHeldBy(40u, 1u, 1);
    takedowns.VmTestRequest(40u, 2u, 3);
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 3 accepted false reason 2", "someone else's");
  }

  // A grab out of reach as the guest saw it (5): the reach asked, 6 m.
  public static func TestOutOfReach() -> Void {
    let takedowns = VmTakedowns.Scene();
    takedowns.VmTestRequest(40u, 2u, 1);
    TandemVmEqualStr(TandemVmGetStr("reachAsked"), "2 40 6", "the reach rewound");
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 1 accepted false reason 5", "too far");
  }

  // A takedown asks no reach; a drop of a body that guest does not hold (4).
  public static func TestDropNotHeld() -> Void {
    let takedowns = VmTakedowns.Scene();
    takedowns.VmTestRequest(40u, 2u, 8);
    TandemVmEqualStr(TandemVmGetStr("reachAsked"), "", "no reach for a drop");
    TandemVmEqualStr(TandemVmGetStr("late"), "kind 8 finisher false held false theirs false", "what the rule was asked");
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 8 accepted false reason 4", "not theirs to drop");
  }

  // A takedown accepted: whatever the game's effect kills the body with, it is
  // that player's (Assists.reds Taken), until they let it go.
  public static func TestATakedownIsItsPlayers() -> Void {
    let takedowns = VmTakedowns.Scene();
    let game = GetGameInstance();
    let body = GameInstance.FindEntityByID(game, EntityID.FromHash(9401ul)) as NPCPuppet;
    takedowns.VmTestRequest(40u, 2u, 4);
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 4 accepted true reason 0", "played");
    TandemVmAssert(body.tandemTakenBy == EntityID.FromHash(9402ul), "theirs");
    takedowns.VmTestRequest(40u, 2u, 2);
    TandemVmAssert(!EntityID.IsDefined(body.tandemTakenBy), "let go: nobody's");
  }

  // A grab of one down: not possible (1), the reach never asked.
  public static func TestGrabOfDown() -> Void {
    let takedowns = VmTakedowns.Scene();
    let body = GameInstance.FindEntityByID(GetGameInstance(), EntityID.FromHash(9401ul));
    VmScene.Pools().Set(body.GetEntityID(), gamedataStatPoolType.Health, 0.0);
    takedowns.VmTestRequest(40u, 2u, 1);
    TandemVmEqualStr(TandemVmGetStr("reply"), "to 2 npc 40 kind 1 accepted false reason 1", "a corpse is not grabbed");
    TandemVmEqualStr(TandemVmGetStr("reachAsked"), "", "no reach asked");
  }
}

@addMethod(TandemTakedowns)
public func VmTestGuest(now: Float) -> Void {
  this.m_you = 2u;
  this.m_now = now;
}

// Two players on one enemy.
public class TandemVmTestTakedownsShared {
  private static func Guest() -> ref<TandemTakedowns> {
    let takedowns = VmTakedowns.Scene();
    takedowns.VmTestGuest(100.0);
    return takedowns;
  }

  // We hold a proxy (npc 41, a partner's) and the partner shoots it: dead in
  // our arms at once; our takedown's animation is waited for.
  public static func TestShotInOurArms() -> Void {
    let takedowns = TandemVmTestTakedownsShared.Guest();
    takedowns.VmTestHeldBy(41u, 2u, 1);
    takedowns.VmTestGuest(101.0);
    TandemVmAssert(!takedowns.DefersDeath(41u, 1u, true), "in our arms: dead at once");
    takedowns.VmTestHeldBy(41u, 2u, 3);
    TandemVmAssert(takedowns.DefersDeath(41u, 2u, true), "our takedown plays: after it");
    takedowns.VmTestHeldBy(42u, 1u, 3);
    TandemVmAssert(!takedowns.DefersDeath(42u, 1u, true), "a partner's takedown: at once");
  }

  // While our takedown plays, the death its owner said waits: the copy is no
  // orphan, though its owner shares it no more (pair-takedown-pay, 2026-12-28:
  // removed 3 s after the kill, before it had died here).
  public static func TestADeathThatWaits() -> Void {
    let takedowns = TandemVmTestTakedownsShared.Guest();
    takedowns.VmTestHeldBy(41u, 2u, 3);
    TandemVmAssert(!takedowns.DeathWaits(41u), "alive for its owner");
    TandemVmAssert(takedowns.DefersDeath(41u, 2u, true), "after the animation");
    TandemVmAssert(takedowns.DeathWaits(41u) && !takedowns.DeathWaits(42u), "it is known to be dead");
  }

  // The layers a body got, "+Grapple -BossTakedownLayer", from its events.
  private static func Layers(body: ref<NPCPuppet>, from: Int32) -> String {
    let out = "";
    let events = TandemVmQueued(body);
    let i = from;
    while i < ArraySize(events) {
      let layer = events[i] as InteractionSetEnableEvent;
      if IsDefined(layer) {
        out += s"\(layer.enable ? "+" : "-")\(NameToString(layer.layer)) ";
      }
      i += 1;
    }
    return out;
  }

  // A partner lets a ganger go: its own prompts, never a boss's nor a
  // massive target's; none back on one that is down.
  public static func TestPromptsBack() -> Void {
    VmScene.Reset();
    let ganger = VmScene.Npc(9601ul, t"Character.Test", new Vector4(2.0, 0.0, 0.0, 1.0));
    let from = ArraySize(TandemVmQueued(ganger));
    TandemTakedowns.Interactions(ganger, true);
    let back = TandemVmTestTakedownsShared.Layers(ganger, from);
    TandemVmAssert(StrContains(back, "+Grapple") && StrContains(back, "+TakedownLayer"), back);
    TandemVmAssert(!StrContains(back, "+BossTakedownLayer") && !StrContains(back, "+MassiveTargetTakedownLayer"), back);
    ganger.vmDown = true;
    from = ArraySize(TandemVmQueued(ganger));
    TandemTakedowns.Interactions(ganger, true);
    TandemVmEqualStr(TandemVmTestTakedownsShared.Layers(ganger, from), "", "down: none");
  }
}
