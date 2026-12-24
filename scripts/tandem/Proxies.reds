// NPC proxies on a guest (milestone 5): the host's NPCs drawn on a guest
// with their brain off, moved by tandem's controller. Recipe from
// docs/research/coop-npcs-combat.md §2.2, first tried here.
// tools/game.sh cmd proxy test [record] | proxy clear

public class TandemProxyTest {
  public let id: EntityID;
  public let pacified: Bool;
  public let since: Float;
}

public abstract class TandemProxies {
  // What the game switches off when an NPC is incapacitated
  // (ScriptedPuppet.OnIncapacitated), plus the behaviour tree itself.
  public static func Pacify(npc: ref<ScriptedPuppet>) -> String {
    let done = "";
    let ai = npc.GetAIControllerComponent();
    if IsDefined(ai) {
      ai.Toggle(false);
      done += " ai";
    }
    let senses = npc.GetSensesComponent();
    if IsDefined(senses) {
      senses.ToggleComponent(false);
      senses.RemoveSenseMappin();
      done += " senses";
    }
    let bump = npc.GetBumpComponent();
    if IsDefined(bump) {
      bump.Toggle(false);
      done += " bump";
    }
    // Its tracker off too, as vanilla quiets an aggressive crowd NPC
    // (NPCPuppet.UnregisterAggressiveNPC, final.reds 110770): its behaviour
    // tree runs on with the AI component off (research §13.154), and a
    // threat learnt again (a hit, its squad) took it into combat, whose
    // moves took the body from our controller (§13.211).
    let tracker = npc.GetTargetTrackerComponent();
    if IsDefined(tracker) {
      tracker.ClearThreats();
      tracker.Toggle(false);
      done += " threats";
    }
    // Out of its combat squad, as vanilla takes an NPC whose brain stops
    // (TandemSquads).
    if IsNameValid(TandemSquads.LeaveCombat(npc)) {
      done += " squad";
    }
    return done;
  }

  // One put out of the way as it fought is in combat by its state for good:
  // its brain is off and its time stopped, nothing takes it out. Said relaxed
  // here, as a proxy is shown its owner's states (TandemFollow): in combat
  // again after this, it acts (Npcs.reds CheckCalm). One handed over
  // mid-fight was taken for that a second later, and both players read of a
  // fallback (pair-shared-anger-handover, 2026-12-24).
  public static func OutOfFight(npc: ref<ScriptedPuppet>) -> Void {
    let states = npc.GetStatesComponent();
    if IsDefined(states) && NPCPuppet.IsInCombat(npc) {
      states.TandemFollow(gamedataNPCHighLevelState.Relaxed, gamedataNPCUpperBodyState.Normal, states.GetCurrentStanceState());
    }
  }

  // The reverse of Pacify, for a proxy our game takes over (regions: its
  // owner left it with us) and for a body of ours given back to us. What its
  // behaviour tree was doing is gone: it decides again from what it senses.
  public static func Wake(npc: ref<ScriptedPuppet>) -> String {
    let done = "";
    let ai = npc.GetAIControllerComponent();
    if IsDefined(ai) {
      ai.Toggle(true);
      done += " ai";
    }
    // One that lies knocked out or defeated (a proxy taken over as it lay:
    // npcs::AdoptRefused refuses only a corpse) keeps its senses and its
    // bump off, as vanilla leaves them from the moment it falls until it
    // gets up (ScriptedPuppet.OnIncapacitated, OnResurrected): senses on,
    // an unconscious body would see a V again.
    let lies = npc.IsIncapacitated() || ScriptedPuppet.IsUnconscious(npc);
    let senses = npc.GetSensesComponent();
    if IsDefined(senses) && !lies {
      senses.ToggleComponent(true);
      senses.CreateSenseMappin();
      done += " senses";
    }
    let bump = npc.GetBumpComponent();
    if IsDefined(bump) && !lies {
      bump.Toggle(true);
      done += " bump";
    }
    let tracker = npc.GetTargetTrackerComponent();
    if IsDefined(tracker) {
      tracker.Toggle(true);
      done += " threats";
    }
    if IsNameValid(TandemSquads.Rejoin(npc)) {
      done += " squad";
    }
    return done;
  }

  // Its brain is on (the AI component's own word).
  public static func Awake(npc: ref<ScriptedPuppet>) -> Bool {
    let ai = npc.GetAIControllerComponent();
    return IsDefined(ai) && ai.IsEnabled();
  }
}

// A body this game does not run (a proxy, a held-back NPC) is in no NPC
// squad of ours. A squad gives its choices to its nearest member (who
// reacts first, ReactionManagerComponent.FirstSquadMemberReaction; who
// takes a ticket such as Investigate, its condition
// SquadClosestToStimTarget) and tells allies by squad (IsTargetSquadAlly):
// the host's two gangers a lure called looked from where they stood while
// the partner's two, proxies here and nearer the vending machine, shared
// their squad (pair-device-distract, 2026-12-06). Vanilla takes an NPC
// whose brain stops out of its combat squad the same way and puts it back
// when it wakes (ScriptedPuppet.SquadUpdate: a defeat, an android turned
// off). A remote V's puppet stays in the squad the engine puts it in:
// taken out of every squad every 2 s, no NPC of ours read it above
// detection 0 or visible in a whole run, and the knife gangers only
// taunted (pair-blade-deflect, 2026-12-06); it is no investigator
// (Devices.reds ListInvestigators). Research §13.205.
public abstract class TandemSquads {
  // Out of its combat squad: the squad's name, or none when it had none.
  public static func LeaveCombat(body: ref<GameObject>) -> CName {
    let members = IsDefined(body) ? body.GetSquadMemberComponent() : null;
    if !IsDefined(members) {
      return n"";
    }
    let squad = members.MySquad(AISquadType.Combat);
    if !IsDefined(squad) {
      return n"";
    }
    let name = squad.GetName();
    squad.Leave(body);
    return name;
  }

  // Back into the combat squad it was last in, as vanilla's SquadUpdate
  // (false): its name, or none when it is in one or had none.
  public static func Rejoin(body: ref<GameObject>) -> CName {
    let members = IsDefined(body) ? body.GetSquadMemberComponent() : null;
    if !IsDefined(members) || IsDefined(members.MySquad(AISquadType.Combat)) {
      return n"";
    }
    let name = members.MySquadNameCurrentOrRecent(AISquadType.Combat);
    let squad = IsNameValid(name) ? members.FindSquad(name) : null;
    if !IsDefined(squad) {
      return n"";
    }
    squad.Join(body);
    return name;
  }
}

// The engine puts a proxy back in the squad Pacify took it out of, as it
// does a puppet: the squads of a lure's investigators held 2 to 6 proxies
// on both games (pair-device-distract, -guest, 2026-12-06; research
// §13.205). A squad's choice of its member nearest a target (the
// Investigate ticket's SquadClosestToStimTarget: who walks to a lure, the
// rest look from where they stand) is made among the bodies this game runs:
// a remote V's puppet or a proxy (never moved by our AI) is no candidate.
// job thread safe: it reads (a lock-free native) and passes a list of its own to the wrapped method
@wrapMethod(AITicketCondition)
public final static func CheckDistanceRelationToTarget(entity: wref<Entity>, interface: wref<PuppetSquadInterface>, condition: wref<AISquadDistanceRelationToTargetCheck_Record>, closest: Bool, squadMembers: script_ref<array<wref<Entity>>>) -> Bool {
  if !TandemNative.IsStarted() {
    return wrappedMethod(entity, interface, condition, closest, squadMembers);
  }
  let members = Deref(squadMembers);
  let ours: array<wref<Entity>>;
  for member in members {
    if !IsDefined(member) || !TandemPresence.IsPuppet(member.GetEntityID()) {
      ArrayPush(ours, member);
    }
  }
  if ArraySize(ours) == ArraySize(members) {
    return wrappedMethod(entity, interface, condition, closest, squadMembers);
  }
  return wrappedMethod(entity, interface, condition, closest, ours);
}
