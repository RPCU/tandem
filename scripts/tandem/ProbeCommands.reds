// The in-session probes and experiments (tried by TandemSystem.RunCommand
// after the session check): probe [stop], bodies, record [start NAME|stop|
// RECORD], crouch|stand target, gates RECORD...|clear, pose hook, region
// [hold on|off], overlap, ledger [near|goto]. Out of System.reds, so that a
// change here re-runs only the scenarios that send them
// (tools/scenario-inputs.py).
public abstract class TandemProbeCommands {
  public static func Command(system: ref<TandemSystem>, command: String) -> Bool {
    if Equals(command, "probe") {
      // Start over: new bodies, so a reloaded script or tweak takes part.
      if IsDefined(system.m_probe) {
        system.m_probe.Stop();
      }
      system.m_probe = new TandemProbe();
      system.m_probe.Start(system.GetGameInstance());
    } else if Equals(command, "probe stop") {
      if IsDefined(system.m_probe) {
        system.m_probe.Stop();
        system.m_probe = null;
      }
    } else if Equals(command, "bodies") {
      // Capture the donors again (after a hot reload of Body.reds or tweaks).
      if IsDefined(system.m_bodies) {
        system.m_bodies.Recapture();
      }
    } else if StrBeginsWith(command, "record start ") {
      // Our V's play, recorded by the plugin for tandem-peer --play
      // (record start NAME | record stop; tools/game.sh fetch-play NAME).
      let name = StrAfterFirst(StrAfterFirst(command, " "), " ");
      let started = TandemNative.RecordStart(name);
      TandemNative.Log(s"record start \(name): \(started ? "asked" : "refused")");
    } else if Equals(command, "record stop") {
      TandemNative.RecordStop();
      TandemNative.Log("record stop: asked");
    } else if StrBeginsWith(command, "record") && !StrBeginsWith(command, "record watch ") {
      // ("record watch RECORD" is WorldCommands': caught here, it set the
      // puppets' record to "watch RECORD", 2026-12-24.)
      system.m_recordOverride = StrLen(command) > 7 ? StrAfterFirst(command, " ") : "";
      TandemNative.Log(s"puppets spawn from \(Equals(system.m_recordOverride, "") ? "the configured records" : system.m_recordOverride)");
    } else if Equals(command, "crouch target") || Equals(command, "stand target") {
      // (experiment) the stance calls on the NPC V looks at.
      let game = system.GetGameInstance();
      let target = GameInstance.GetTargetingSystem(game).GetLookAtObject(GetPlayer(game), false, false) as NPCPuppet;
      if IsDefined(target) {
        let crouch = Equals(command, "crouch target");
        let stance = crouch ? gamedataNPCStanceState.Crouch : gamedataNPCStanceState.Stand;
        NPCPuppet.ChangeStanceState(target, stance);
        AnimationControllerComponent.SetAnimWrapperWeightOnOwnerAndItems(target, n"inCrouch", crouch ? 1.0 : 0.0);
        let feature = new AnimFeature_NPCState();
        feature.state = EnumInt(stance);
        AnimationControllerComponent.ApplyFeature(target, n"stanceState", feature);
        TandemNative.Log(s"target \(NameToString(target.GetClassName())): \(command)");
      } else {
        TandemNative.Log("no NPC in view");
      }
    } else if StrBeginsWith(command, "gates ") {
      if IsDefined(system.m_gates) {
        system.m_gates.Clear();
      }
      let records: array<String>;
      let rest = StrAfterFirst(command, " ");
      while StrLen(rest) > 0 {
        let word = StrContains(rest, " ") ? StrBeforeFirst(rest, " ") : rest;
        rest = StrContains(rest, " ") ? StrAfterFirst(rest, " ") : "";
        if StrLen(word) > 0 {
          ArrayPush(records, word);
        }
      }
      system.m_gates = new TandemGates();
      system.m_gates.Run(system.GetGameInstance(), records);
    } else if Equals(command, "gates clear") {
      if IsDefined(system.m_gates) {
        system.m_gates.Clear();
      }
    } else if Equals(command, "pose hook") {
      TandemNative.PoseHook();
    } else if Equals(command, "region hold on") || Equals(command, "region hold off") {
      // (test) what the quest work says when a gig of our own world starts
      // or ends where our V stands: we keep our region meanwhile.
      TandemRegions.Hold(Equals(command, "region hold on"));
      TandemNative.Log(s"\(command)");
    } else if Equals(command, "region") {
      let linked = TandemRegions.Linked();
      TandemNative.Log(s"region: \(TandemRegions.IsApart() ? "apart" : "grouped"), leader player \(TandemRegions.Leader()), linked with \(ArraySize(linked)) player(s), area \(TandemRegions.OwnsArea() ? "ours" : s"player \(TandemRegions.AreaOwner(system.m_you))'s"), ours \(IsDefined(system.m_npcs) ? system.m_npcs.OwnedCount() : 0), proxies \(IsDefined(system.m_npcs) ? system.m_npcs.ProxyCount() : 0)");
    } else if Equals(command, "overlap") {
      // (test) what our game holds back where another's region covers ours.
      TandemNative.Log(IsDefined(system.m_npcs) ? system.m_npcs.OverlapReport() : "overlap: no session");
      if IsDefined(system.m_traffic) {
        TandemNative.Log(system.m_traffic.OverlapReport());
      }
    } else if StrBeginsWith(command, "absent ") {
      // (test, PuppetVisibility.reds) "absent near | stand N | still | old | on | off | look | probe | twin | hits | road X Y Z | clear".
      let v = GetPlayer(system.GetGameInstance());
      if IsDefined(v) && IsDefined(system.Visibility()) {
        system.Visibility().Command(command, v, system);
      }
    } else if Equals(command, "ledger") {
      // (test) the session's dead as our game has them (Ledger.reds).
      TandemNative.Log(IsDefined(system.m_npcs) ? system.m_npcs.LedgerReport() : "ledger: no session");
    } else if StrBeginsWith(command, "ledger ") {
      // (test, Ledger.reds) "ledger near" | "ledger goto" | "ledger group [kill]".
      if IsDefined(system.m_npcs) {
        system.m_npcs.Ledger().Command(command, system.m_npcs);
      } else {
        TandemNative.Log("ledger: no session");
      }
    } else {
      return false;
    }
    return true;
  }
}
