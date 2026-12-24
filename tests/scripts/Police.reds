// The police's level for our V (scripts/tandem/Police.reds): what gives it a
// first star.
public class TandemVmTestPolice {
  private static func Officer(id: Uint64) -> ref<NPCPuppet> {
    return VmScene.Npc(id, t"Character.Test", new Vector4(5.0, 0.0, 0.0, 1.0));
  }

  private static func Request(officer: ref<GameObject>) -> ref<PreventionCombatStartedRequest> {
    let request = new PreventionCombatStartedRequest();
    request.requester = officer;
    request.requesterPosition = new Vector4(5.0, 0.0, 0.0, 1.0);
    return request;
  }

  // round-1, 2026-12-24 (pair-shared-anger-handover): two officers the host
  // ran came into the partner's sight beside a fight; their copies took its V
  // as their target before their brains were off, and it got a star.
  public static func TestAnOfficersCopyGivesNoStar() -> Void {
    VmScene.Reset();
    VmScene.Player(1ul, new Vector4(0.0, 0.0, 0.0, 1.0));
    TandemVmSetInt("started", 1);
    TandemVmSetTime(100.0);
    let system = new TandemSystem();
    TandemVmSet("system:TandemSystem", system);
    system.m_you = 4u;
    system.m_npcs = new TandemNpcs();
    let copy = TandemVmTestPolice.Officer(9401ul);
    let ours = TandemVmTestPolice.Officer(9402ul);
    system.m_npcs.VmTestProxy(43u, copy.GetEntityID());
    let prevention = new PreventionSystem();
    prevention.VmTestStarted(TandemVmTestPolice.Request(copy));
    TandemVmEqualStr(prevention.VmTestSeen(), "no star asked, place unknown", "the copy's own reaction: nothing");
    TandemVmAssert(prevention.TandemCopysOwn(copy), "a copy, our V idle: its own reaction");
    TandemVmAssert(!prevention.TandemCopysOwn(ours), "an officer we run: vanilla's rules");
    TandemVmAssert(!prevention.TandemCopysOwn(null), "nobody: vanilla's");
    // Its own game says our V fought it (a Crime marks the act).
    prevention.TandemOwnAct();
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "our V did it: counted");
    TandemVmSetTime(111.0);
    TandemVmAssert(prevention.TandemCopysOwn(copy), "11 s later: its own reaction again");
    // Our V hit it, however lightly: not its own doing (the hit itself is
    // stamped where it is dealt: TandemVmTestAnger).
    copy.m_tandemOwnHitAt = 90.0;
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "a copy our V hit: counted");
    prevention.VmTestStarted(TandemVmTestPolice.Request(copy));
    TandemVmEqualStr(prevention.VmTestSeen(), "EnterCombat, place known", "vanilla's request ran");
    copy.m_tandemOwnHitAt = 0.0;
    // Wanted already: the fight is our V's too.
    prevention.VmTestStage(EPreventionHeatStage.Heat_1);
    TandemVmAssert(!prevention.TandemCopysOwn(copy), "wanted: vanilla's rules");
  }
}

@addMethod(PreventionSystem)
public func VmTestStarted(request: ref<PreventionCombatStartedRequest>) -> Void {
  this.OnCombatStartedRequest(request);
}

// What vanilla made of the requests: the first star it would ask for (the
// pipeline behind it needs the game), and whether it knows where our V is.
@addMethod(PreventionSystem)
public func VmTestSeen() -> String {
  let star = Equals(this.m_heatChangeReason, "") ? "no star asked" : this.m_heatChangeReason;
  return s"\(star), place \(this.m_policeKnowsPlayerLocation ? "known" : "unknown")";
}

@replaceMethod(PreventionSystem)
private final func HeatPipeline(heatChangeReason: String) -> Void {
  this.m_heatChangeReason = heatChangeReason;
}

@replaceMethod(PreventionSystem)
private final func UpdateStarState() -> Void {}

@replaceMethod(PreventionSystem)
public final const func CanPreventionReactToInput() -> Bool {
  return true;
}

@addMethod(PreventionSystem)
public func VmTestStage(stage: EPreventionHeatStage) -> Void {
  this.m_heatStage = stage;
}
