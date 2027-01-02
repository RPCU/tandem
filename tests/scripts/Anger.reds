// Whom a provoked gang fights (scripts/tandem/Anger.reds), on the game that
// runs it: our V is player 1, the puppet 2 (and 3 far away).

public abstract class VmStubsAnger {
  // core/src/npcs.cpp FightGoesOn, AngerFor (kAngerIn 40, kAngerOut 60,
  // kAngerCalm 5).
  public static func TandemNpcRules_FightGoesOn(fights: Bool, foughtAt: Float, now: Float) -> Bool {
    return fights || (foughtAt > 0.0 && now >= foughtAt && now - foughtAt < 5.0);
  }

  public static func TandemNpcRules_AngerFor(drawn: Bool, culprit: Bool, fightGoesOn: Bool, attitude: Int32, toNpc: Float, toCulprit: Float) -> Int32 {
    let reach = drawn ? 60.0 : 40.0;
    let near = (toNpc >= 0.0 && toNpc <= reach) || (toCulprit >= 0.0 && toCulprit <= reach);
    if !drawn {
      return culprit && fightGoesOn && attitude == 1 && near ? 1 : 0;
    }
    if !fightGoesOn || !near || attitude == 0 {
      return 2;
    }
    return attitude == 1 ? 1 : 0;
  }

  // A hit on a proxy (DealOnProxy): nobody's strike, nothing to report.
  public static func TandemCombatRules_StrikerOf(instigator: Bool, byOurV: Bool, byRemoteV: Bool, byOurNpc: Bool, vehicleCollision: Bool, vehicleOurs: Bool, device: Bool) -> Int32 {
    return 0;
  }

  public static func TandemCombatRules_ReportOf(striker: Int32, friendly: Bool, friendlyFire: Bool, damage: Float, instantKill: Bool, everyCopy: Bool) -> Int32 {
    return 0;
  }

  // core/src/npcs.cpp AngerHanded.
  public static func TandemNpcRules_AngerHanded(hostile: Bool, said: Bool, drawnIn: Bool, unsaid: Bool, deed: Bool, table: Int32) -> Int32 {
    if !hostile || table == 2 {
      return 0;
    }
    let did = unsaid ? deed : said && !drawnIn;
    return did ? 2 : 1;
  }

  // Bit player - 1.
  public static func TandemNpcRules_HostileTo(mask: Int32, player: Uint32) -> Bool {
    let bits = [1, 2, 4, 8, 16, 32, 64, 128];
    return player > 0u && player <= 8u && (mask & bits[Cast<Int32>(player) - 1]) != 0;
  }
}

// An agent with an attitude to each other one, set both ways as the engine
// does (neutral until set), in a group.
public class VmPairAttitude extends VmAttitude {
  public let vmGroup: CName;
  public let vmOthers: array<ref<AttitudeAgent>>;
  public let vmSet: array<EAIAttitude>;

  public func GetAttitudeGroup() -> CName {
    return this.vmGroup;
  }

  public func GetAttitudeTowards(other: ref<AttitudeAgent>) -> EAIAttitude {
    let i = ArrayFindFirst(this.vmOthers, other);
    return i < 0 ? EAIAttitude.AIA_Neutral : this.vmSet[i];
  }

  public func Put(other: ref<AttitudeAgent>, attitude: EAIAttitude) -> Void {
    let i = ArrayFindFirst(this.vmOthers, other);
    if i < 0 {
      ArrayPush(this.vmOthers, other);
      ArrayPush(this.vmSet, attitude);
    } else {
      this.vmSet[i] = attitude;
    }
  }

  public func SetAttitudeTowards(other: ref<AttitudeAgent>, attitude: EAIAttitude) -> Void {
    this.Put(other, attitude);
    (other as VmPairAttitude).Put(this, attitude);
  }
}

public class VmGroupTable extends AttitudeSystem {
  // TandemVmSetInt("group table", N): every group's relation to V's.
  public func GetAttitudeRelation(firstGroup: CName, secondGroup: CName) -> EAIAttitude {
    return IntEnum<EAIAttitude>(TandemVmGetInt("group table"));
  }
}

// The stage of the pipeline that deals a hit's damage, with our wrap.
@addMethod(DamageSystem)
public func VmTestDeal(hit: ref<gameHitEvent>) -> Void {
  this.DealDamages(hit);
}

public class VmAnger {
  public let anger: ref<TandemAnger>;
  public let gang: array<ref<NPCPuppet>>;
  public let bodies: array<ref<GameObject>>;
  public let players: array<Uint32>;

  public static func Agent(group: CName) -> ref<VmPairAttitude> {
    let agent = new VmPairAttitude();
    agent.vmGroup = group;
    return agent;
  }

  // Our V at x 0; a gang of two at 10 and 14; player 2 at 25, player 3 at 500.
  public static func Scene() -> ref<VmAnger> {
    VmScene.Reset();
    TandemVmSetInt("you", 1);
    TandemVmSetInt("group table", 1);
    TandemVmSet("GetAttitudeSystem", new VmGroupTable());
    let system = VmTandemSystem.Register();
    let scene = new VmAnger();
    let ours = VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    ours.vmAttitude = VmAnger.Agent(n"player");
    ArrayPush(scene.bodies, ours);
    ArrayPush(scene.players, 1u);
    let xs = [25.0, 500.0];
    let i = 0;
    while i < 2 {
      let body = VmScene.Npc(9502ul + Cast<Uint64>(i), t"Character.TandemPuppet", new Vector4(xs[i], 0.0, 0.0, 1.0));
      body.vmAttitude = VmAnger.Agent(i == 0 ? n"tandem_player_1" : n"tandem_player_2");
      system.VmTestPuppet(Cast<Uint32>(i + 2), body);
      ArrayPush(scene.bodies, body);
      ArrayPush(scene.players, Cast<Uint32>(i + 2));
      i += 1;
    }
    i = 0;
    while i < 2 {
      let npc = VmScene.Npc(9511ul + Cast<Uint64>(i), t"Character.Test", new Vector4(10.0 + 4.0 * Cast<Float>(i), 0.0, 0.0, 1.0));
      npc.vmAttitude = VmAnger.Agent(n"sixthstreet");
      npc.vmHighLevel = gamedataNPCHighLevelState.Relaxed;
      ArrayPush(scene.gang, npc);
      i += 1;
    }
    scene.anger = new TandemAnger();
    scene.anger.Start(GetGameInstance());
    return scene;
  }

  // `by`'s shot that hits `target`, as the damage pipeline has it.
  public static func Hit(by: ref<GameObject>, target: ref<GameObject>) -> ref<gameHitEvent> {
    let hit = new gameHitEvent();
    hit.target = target;
    hit.attackData = new AttackData();
    hit.attackData.SetInstigator(by);
    hit.attackData.SetAttackType(gamedataAttackType.Ranged);
    hit.attackComputed = new VmAttackComputed();
    return hit;
  }

  // Player `who`'s deed: the whole gang hostile to that V, and fighting.
  public func Provoke(who: Int32) -> Void {
    for npc in this.gang {
      npc.GetAttitudeAgent().SetAttitudeTowards(this.bodies[who - 1].GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
      (npc as VmNpc).vmHighLevel = gamedataNPCHighLevelState.Combat;
    }
    this.anger.Note(n"sixthstreet", Cast<Uint32>(who), false);
  }

  // The gang handed to another game, as `event` says: its anger begins anew.
  public func HandIn(event: TandemRegionEvent) -> Void {
    this.anger = new TandemAnger();
    this.anger.Start(GetGameInstance());
    for npc in this.gang {
      this.anger.HandedIn(12.0, npc, this.bodies, event);
    }
  }

  // Every partner gone from our system, which ticks this anger from now on.
  public func PartnersLeave() -> ref<TandemSystem> {
    let system = TandemSystem.Of(GetGameInstance());
    let attitudes = new TandemAttitudes();
    attitudes.m_game = GetGameInstance();
    attitudes.m_anger = this.anger;
    attitudes.m_holders = [0u, 0u, 0u];
    system.m_attitudes = attitudes;
    system.m_you = 1u;
    ArrayClear(system.m_puppets);
    this.anger.Forget(2u);
    this.anger.Forget(3u);
    return system;
  }

  public func Calm() -> Void {
    for npc in this.gang {
      (npc as VmNpc).vmHighLevel = gamedataNPCHighLevelState.Relaxed;
    }
  }

  public func Step(now: Float) -> Void {
    this.anger.Step(now, this.gang, this.bodies, this.players, 1u);
  }

  // The gang's attitude to each V: "1 2 1;1 2 1;" (1 neutral, 2 hostile).
  public func Seen() -> String {
    let said = "";
    for npc in this.gang {
      let agent = npc.GetAttitudeAgent();
      said += s"\(EnumInt(agent.GetAttitudeTowards(this.bodies[0].GetAttitudeAgent()))) \(EnumInt(agent.GetAttitudeTowards(this.bodies[1].GetAttitudeAgent()))) \(EnumInt(agent.GetAttitudeTowards(this.bodies[2].GetAttitudeAgent())));";
    }
    return said;
  }

  public func Move(who: Int32, x: Float) -> Void {
    let body = this.bodies[who - 1];
    TandemVmPlace(body, body.GetEntityID(), new Vector4(x, 0.0, 0.0, 1.0), 0.0);
  }
}

@addMethod(TandemSystem)
public func VmTickAttitudes(now: Float) -> Void {
  TandemVmSetTime(now);
  this.TickAttitudes();
  // (a scan begun goes on over the next ticks, a step each)
  let ticks = 1;
  while IsDefined(this.m_attitudes) && this.m_attitudes.VmScans() && ticks < 20 {
    this.TickAttitudes();
    ticks += 1;
  }
  TandemVmSetInt("scan ticks", ticks);
}

@addMethod(TandemAttitudes)
public func VmScans() -> Bool {
  return this.m_scanStep > 0;
}

public class TandemVmTestAnger {
  // Whoever did it, everyone close to the fight; nobody far away.
  public static func TestBothWays() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(1);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "our V did it");
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "the partner close by too, not the one 500 m off");
    scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "the partner did it: our V too");
    scene = VmAnger.Scene();
    scene.Provoke(3);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 2;2 2 2;", "one far off did it, the gang beside us: us too");
  }

  // Comes near later: joins while the fight goes on. Gets away: let go of,
  // alone. It calms: over for them, not for the one who did it.
  public static func TestLaterAwayAndCalm() -> Void {
    let scene = VmAnger.Scene();
    scene.Move(2, 90.0);
    scene.Provoke(1);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "too far yet");
    scene.Move(2, 45.0);
    scene.Step(12.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "come near, the fight still on");
    scene.Move(2, 60.0);
    scene.Step(14.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "at the edge: no flicker");
    scene.Move(2, 90.0);
    scene.Step(16.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "got away, alone");
    scene.Move(2, 25.0);
    scene.Step(18.0);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "calm for 2 s: not over yet");
    scene.Step(24.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "calmed: over for the partner");
    scene.Step(26.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "and not drawn in again");
  }

  // One drawn in that hits the gang is its enemy by its own deed: it is not
  // forgiven with the calm. A deed against another gang of that name does
  // not keep that V out.
  public static func TestOwnDeed() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    scene.anger.OwnDeed(EntityID.FromHash(9511ul), 2u, 12.0);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "hit back: stays hostile");
    scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    scene.anger.OwnDeed(EntityID.FromHash(9511ul), 2u, 4.0);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "a hit of an earlier fight: let go of all the same");
    scene = VmAnger.Scene();
    scene.anger.Note(n"sixthstreet", 2u, false);
    scene.Provoke(1);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "an old deed elsewhere: drawn in all the same");
  }

  // Handed over mid-fight: the new owner lets go of the one drawn in once it
  // calms, not of the one who did it; and draws in who comes near.
  public static func TestHandedOver() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    let npc = scene.gang[0];
    TandemVmEqualInt(scene.anger.HandedOut(npc.GetEntityID(), [true, true, false], 1u), 2, "the partner was only drawn in");
    let event: TandemRegionEvent;
    event.flags = 0;
    event.hostileTo = 3;
    event.drawnIn = 2;
    scene.HandIn(event);
    scene.Calm();
    scene.Step(13.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "its brain wakes: not calm yet");
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "calmed at its new owner's: over for the partner alone");
    // Its owner left: nobody can say, so all are let go of.
    scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    event.flags = 24;
    event.hostileTo = 0;
    event.drawnIn = 0;
    scene.HandIn(event);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "1 1 1;1 1 1;", "nobody fought for good");
    // Hostile by the hand-over itself (the V it fights), its owner said it
    // was not: no deed.
    scene = VmAnger.Scene();
    scene.Provoke(2);
    event.flags = 0;
    event.hostileTo = 0;
    scene.HandIn(event);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "1 1 1;1 1 1;", "let go of");
    // A gang that is everyone's enemy stays one.
    scene = VmAnger.Scene();
    scene.Provoke(1);
    TandemVmSetInt("group table", 2);
    scene.HandIn(event);
    scene.Calm();
    scene.Step(20.0);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "an enemy by its group: never let go of");
    // One drawn in that hit it since the last scan did it: said so.
    scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    let system = TandemSystem.Of(GetGameInstance());
    system.m_you = 1u;
    system.m_npcs = new TandemNpcs();
    let known = system.m_npcs.VmTestKnow(5u, scene.gang[0].GetEntityID());
    known.lastHitBy = 2u;
    known.lastHitAt = 11.0;
    TandemVmEqualInt(scene.anger.HandedOut(scene.gang[0].GetEntityID(), [true, true, false], 1u), 0, "the partner hit it just now");
  }

  // Got away from a gang no V is near any more (Attitudes.reds' scan lists it
  // no longer): let go of all the same, at the next look.
  public static func TestAwayFromAGangNobodyIsNear() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "drawn in");
    scene.Move(1, -80.0);
    scene.Move(2, 95.0);
    let none: array<ref<NPCPuppet>>;
    scene.anger.Step(12.0, none, scene.bodies, scene.players, 1u);
    TandemVmEqualStr(scene.Seen(), "2 1 1;2 1 1;", "let go of, the one who did it not");
  }

  // A copy's own reaction is no deed (its owner's NPC may be neutral), nor
  // are the police's; one of ours that turns is.
  public static func TestACopysReactionIsNoDeed() -> Void {
    let scene = VmAnger.Scene();
    TandemVmSetInt("started", 1);
    let system = TandemSystem.Of(GetGameInstance());
    system.m_you = 1u;
    system.m_npcs = new TandemNpcs();
    system.m_npcs.VmTestProxy(30u, scene.gang[0].GetEntityID());
    let point: TandemStreamedPoint;
    point.entity = scene.gang[0].GetEntityID();
    point.other = scene.bodies[0].GetEntityID();
    point.name = n"sixthstreet";
    point.value = 0;
    scene.anger.Heard(point, 1u);
    TandemVmAssert(!scene.anger.VmTestDeed(n"sixthstreet", 1u), "a copy turned on our V: nothing");
    point.other = scene.bodies[1].GetEntityID();
    scene.anger.Heard(point, 1u);
    TandemVmAssert(!scene.anger.VmTestDeed(n"sixthstreet", 2u), "nor on the partner's");
    // The call itself: a copy turns nobody, unless our V hit it.
    TandemVmAssert(!AIActionHelper.TryChangingAttitudeToHostile(scene.gang[0], scene.bodies[0]), "refused");
    TandemVmEqualStr(scene.Seen(), "1 1 1;1 1 1;", "nobody turned");
    TandemVmAssert(TandemAnger.CopysOwn(scene.gang[0], scene.bodies[0]), "its own doing");
    // Through the damage pipeline: the partner's puppet hits it, then our V.
    TandemVmSetTime(12.0);
    let damage = new DamageSystem();
    damage.VmTestDeal(VmAnger.Hit(scene.bodies[1], scene.gang[0]));
    TandemVmAssert(TandemAnger.CopysOwn(scene.gang[0], scene.bodies[0]), "another's hit on it: still its own doing");
    damage.VmTestDeal(VmAnger.Hit(scene.bodies[0], scene.gang[0]));
    TandemVmAssert(!TandemAnger.CopysOwn(scene.gang[0], scene.bodies[0]), "our V hit it: a deed");
    TandemVmAssert(TandemAnger.CopysOwn(scene.gang[0], scene.bodies[1]), "not the partner's");
    TandemVmAssert(!TandemAnger.CopysOwn(scene.gang[1], scene.bodies[0]), "one we run: as the game has it");
    point.entity = scene.gang[1].GetEntityID();
    point.name = n"police";
    scene.anger.Heard(point, 1u);
    TandemVmAssert(!scene.anger.VmTestDeed(n"police", 2u), "the police: each V's own heat");
    point.name = n"sixthstreet";
    scene.anger.Heard(point, 1u);
    TandemVmAssert(scene.anger.VmTestDeed(n"sixthstreet", 2u), "one we run: a deed");
    TandemVmSetInt("started", 0);
  }

  // Our V only drawn in: its neutral word, copied onto the puppets
  // (CopyAgents), does not take the culprit's enemy from it, nor undoes a
  // partner drawn in.
  public static func TestTheCopyKeepsTheCulprit() -> Void {
    let scene = VmAnger.Scene();
    let npc = scene.gang[0];
    TandemVmAssert(!scene.anger.Keeps(npc, scene.bodies[1], 1), "neutral: our V's word goes");
    scene.Provoke(2);
    scene.Step(10.0);
    TandemVmEqualInt(scene.anger.ToCopy(npc, scene.bodies[0], 1u, 2), 1, "our V drawn in: neutral to copy");
    TandemVmAssert(scene.anger.Keeps(npc, scene.bodies[1], 1), "the partner did it: stays its enemy");
    TandemVmAssert(!scene.anger.Keeps(npc, scene.bodies[1], 2), "a hostile word goes");
    VmScene.Character(t"Character.Story").vmStory = true;
    (npc as VmNpc).vmRecord = t"Character.Story";
    TandemVmAssert(!scene.anger.Keeps(npc, scene.bodies[1], 1), "a quest's NPC: its word goes");
    scene = VmAnger.Scene();
    scene.Provoke(1);
    scene.Step(10.0);
    TandemVmAssert(scene.anger.Keeps(scene.gang[0], scene.bodies[1], 1), "the partner drawn in: this rule lets go of it");
    // As an NPC handed over mid-fight comes to our copying: the partner did
    // it, our V was drawn in.
    scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    let attitudes = new TandemAttitudes();
    let puppets = [scene.bodies[1], scene.bodies[2]];
    attitudes.VmTestCopy(11.0, scene.anger, scene.bodies[0], scene.gang, puppets);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "copied: still the partner's enemy");
  }

  // The session over: what we set is undone, a deed is not.
  public static func TestSessionOver() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    scene.anger.End();
    TandemVmEqualStr(scene.Seen(), "1 2 1;1 2 1;", "our V let go of");
  }

  // The partner who did it leaves (or our link to them is lost): with no puppet
  // left our V stayed the gang's enemy for as long as the session went on.
  public static func TestThePartnerWhoDidItLeaves() -> Void {
    let scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "our V drawn in");
    let system = scene.PartnersLeave();
    system.VmTickAttitudes(12.0);
    TandemVmEqualStr(scene.Seen(), "2 2 1;2 2 1;", "the fight goes on");
    TandemVmAssert(TandemVmGetInt("scan ticks") >= 3 && TandemVmGetInt("scan ticks") < 20, "the scan spread over some ticks, and ended");
    scene.Calm();
    system.VmTickAttitudes(20.0);
    system.VmTickAttitudes(30.0);
    TandemVmEqualStr(scene.Seen(), "1 2 1;1 2 1;", "it calmed: our V let go of");
    scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    system = scene.PartnersLeave();
    system.m_you = 0u;
    system.VmTickAttitudes(12.0);
    TandemVmEqualStr(scene.Seen(), "1 2 1;1 2 1;", "the session lost: let go of at once");
  }

  // What the puppets copy from our V (Attitudes.reds CopyAgents): a quest's
  // word wherever they are, never a deed's.
  public static func TestQuestWordCopied() -> Void {
    let scene = VmAnger.Scene();
    let npc = scene.gang[0];
    let ours = scene.bodies[0];
    TandemVmEqualInt(scene.anger.ToCopy(npc, ours, 1u, 2), 2, "hostile with no deed: a quest's, copied");
    scene.Provoke(1);
    TandemVmEqualInt(scene.anger.ToCopy(npc, ours, 1u, 2), 1, "our V's deed: not copied");
    TandemVmSetInt("group table", 2);
    TandemVmEqualInt(scene.anger.ToCopy(npc, ours, 1u, 2), 2, "a quest turned the whole group since: copied");
    TandemVmSetInt("group table", 1);
    VmScene.Character(t"Character.Story").vmStory = true;
    (npc as VmNpc).vmRecord = t"Character.Story";
    TandemVmEqualInt(scene.anger.ToCopy(npc, ours, 1u, 2), 2, "a quest's NPC: copied, whatever our V did");
    TandemVmEqualInt(scene.anger.ToCopy(npc, ours, 1u, 0), 0, "friendly: as it is");
    scene = VmAnger.Scene();
    scene.Provoke(2);
    scene.Step(10.0);
    TandemVmEqualInt(scene.anger.ToCopy(scene.gang[1], scene.bodies[0], 1u, 2), 1, "our V drawn in: not copied on to a third");
    TandemVmEqualInt(scene.anger.Relation(n"sixthstreet", 1u, 2), 2, "a group's hostile table: copied");
    scene.anger.Note(n"zone", 1u, true);
    TandemVmEqualInt(scene.anger.Relation(n"zone", 1u, 2), 1, "a zone our V turned for good: not copied");
  }
}

@addMethod(TandemAnger)
public func VmTestDeed(group: CName, player: Uint32) -> Bool {
  return IsDefined(this.DeedOf(group, player));
}

@addMethod(TandemAttitudes)
public func VmTestCopy(now: Float, anger: ref<TandemAnger>, player: ref<GameObject>, gang: array<ref<NPCPuppet>>, puppets: array<ref<GameObject>>) -> Void {
  this.m_game = GetGameInstance();
  this.m_anger = anger;
  this.m_you = 1u;
  this.CopyAgents(now, player, gang, puppets);
}
