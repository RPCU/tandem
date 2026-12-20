// NPC reactions that single player gives "the player" (docs/research/
// coop-perks.md §2.1). On the host that is its own V even when a guest's V
// is the one involved: an NPC entering combat with a guest offered the
// host's V the second-chance slow-mo and the gag, a guard broken by a guest
// offered the host's V a finisher, a guest's Bait/Whistle walked the NPC to
// the host's V. Here, on the host, "the player" is whoever acted (the
// guest's puppet) for the NPC's half, and the player's half goes to that
// player's game as an NpcCue, which runs it on its own V with its proxy.

public abstract class TandemReactions {
  // The remote player whose puppet this is (0: none, or not the host).
  public static func GuestOf(game: GameInstance, object: wref<GameObject>) -> Uint32 {
    if !IsDefined(object) {
      return 0u;
    }
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.PlayerOfPuppet(object.GetEntityID()) : 0u;
  }

  // The player half of a reaction, for that player's game.
  public static func Cue(npc: wref<GameObject>, player: Uint32, cue: Int32) -> Void {
    let id = TandemTakedowns.Get(npc.GetGame()).NpcOf(npc);
    if id != 0u {
      TandemNative.SendNpcCue(id, player, cue);
      TandemNative.Log(s"reactions: \(id) \(cue == 1 ? "entered combat with" : "had its guard broken by") player \(player): their game reacts");
    }
  }

  // Guest: the host's NPC reacted to our V; our V's half, with its proxy
  // standing for the NPC (vanilla: NPCStatesComponent.OnCombat, final.reds
  // 168333-168352; NPCPoiseListener, 203306).
  public static func OnCue(game: GameInstance, npc: Uint32, cue: Int32) -> Void {
    let player = GetPlayer(game);
    let proxy = GameInstance.FindEntityByID(game, TandemTakedowns.ProxyEntity(game, npc)) as NPCPuppet;
    if !IsDefined(player) || !IsDefined(proxy) {
      return;
    }
    if cue == 1 {
      let cooldown = StatusEffectHelper.HasStatusEffectWithTagConst(player, n"DodgeOutOfSightCooldown");
      let failure = StatusEffectHelper.HasStatusEffectWithTagConst(player, n"SecondChancePerkCooldown");
      if player.CanAvoidCombatWithDodge() && !cooldown && !failure {
        StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.SecondChancePerkTimeDilation");
        let evt = new DodgeToAvoidCombatEvent();
        evt.npcID = proxy.GetEntityID();
        GameInstance.GetDelaySystem(game).DelayEvent(player, evt, 1.0, false);
        GameInstance.GetDelaySystem(game).DelayEvent(player, evt, 2.0, false);
        GameInstance.GetDelaySystem(game).DelayEvent(player, evt, 3.0, false);
        TandemNative.Log(s"reactions: \(npc) entered combat with us: second chance");
      }
      // Both, as vanilla's (final.reds 154074): the gag is not the second
      // chance's other branch.
      if player.CanAvoidCombatWithGag() {
        StatusEffectHelper.ApplyStatusEffect(proxy, t"BaseStatusEffect.GagOpportunity");
        TandemNative.Log(s"reactions: \(npc) entered combat with us: gag");
      }
    } else if cue == 3 {
      // The host's NPC lost sight of us when we dodged: the success half of
      // vanilla's second chance (PlayerPuppet.OnDodgeToAvoidCombatEvent,
      // final.reds 39689-39696), its memory wipe done there.
      GameObject.PlaySoundEvent(player, n"ui_gmpl_stealth_avoid_combat");
      StatusEffectHelper.RemoveStatusEffect(player, t"BaseStatusEffect.SecondChancePerkTimeDilation");
      StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.DodgeOutOfSightCooldown");
      StatusEffectHelper.ApplyStatusEffect(player, t"BaseStatusEffect.SecondChancePerkCooldown");
      TandemNative.Log(s"reactions: second chance taken on \(npc): out of its sight, its memory wiped");
    } else if cue == 2 {
      if player.HasFinisherAvailable() {
        StatusEffectHelper.ApplyStatusEffect(proxy, t"BaseStatusEffect.FinisherActiveStatusEffect");
        if !proxy.IsFinisherSoundPlayed() {
          GameObject.PlaySound(player, n"w_melee_perk_finisher_ready");
          proxy.SetFinisherSoundPlayed(true);
        }
        TandemNative.Log(s"reactions: \(npc)'s guard broken: finisher offered");
      }
    }
  }

  // Host: a guest's second chance on our NPC (OnDodgeToAvoidCombatEvent,
  // below): its memory is wiped only if it does not see their puppet now,
  // as vanilla asks of its own V (IsAgentVisible); false: refused.
  public static func DodgedOutOfSight(body: ref<ScriptedPuppet>, puppet: ref<GameObject>, npc: Uint32, player: Uint32) -> Bool {
    let senses = body.GetSensesComponent();
    if IsDefined(senses) && senses.IsAgentVisible(puppet) {
      TandemNative.Log(s"reactions: player \(player)'s second chance on \(npc) refused: it still sees them");
      return false;
    }
    TandemNative.SendNpcCue(npc, player, 3);
    return true;
  }

  // Host: a whistle (Bait) a guest put on our NPC: who to walk to.
  public static func WhistleCaster(owner: ref<GameObject>) -> ref<GameObject> {
    if !IsDefined(owner) {
      return null;
    }
    let effects: array<ref<StatusEffect>>;
    StatusEffectHelper.GetAppliedEffectsWithTag(owner, n"Whistle", effects);
    if ArraySize(effects) == 0 {
      return null;
    }
    let caster = GameInstance.FindEntityByID(owner.GetGame(), effects[0].GetInstigatorEntityID()) as GameObject;
    return TandemReactions.GuestOf(owner.GetGame(), caster) != 0u ? caster : null;
  }

  // Host: a guest's hit on one of our NPCs (Npcs.reds TakeHits) makes a
  // hostile NPC turn on that guest's puppet, the way vanilla injects a
  // combat target (AIActionHelper.TryStartCombatWithTarget, final.reds
  // 169940): only if it is hostile to them already; civilians flee by the
  // hit's own stimulus.
  public static func OnGuestHit(body: ref<ScriptedPuppet>, instigator: ref<GameObject>) -> Void {
    if !IsDefined(body) || !IsDefined(instigator) || body.IsDead() || body.IsCharacterCivilian() {
      return;
    }
    if Equals(GameObject.GetAttitudeBetween(body, instigator), EAIAttitude.AIA_Hostile) {
      TargetTrackingExtension.InjectThreat(body, instigator);
    }
    // Our companions fight whoever a guest fights, as they would for our V.
    TandemReactions.RallyCompanions(body.GetGame(), body, instigator);
  }

  // Host: a fight between one of our NPCs (`enemy`) and a guest's V (its
  // puppet `guest`). Our V's companions (Jackie, Panam, Judy, Takemura...:
  // AIFollowerRole followers, ScriptedPuppet.IsPlayerCompanion) take that
  // NPC on as they take on our V's enemies, when they are hostile to it and
  // friendly to the guest; vanilla's follower only ever looks out for the
  // player it follows. Their attitudes to the guest's V are our V's
  // (Attitudes.reds), so they never turn on the guest.
  public static func RallyCompanions(game: GameInstance, enemy: wref<GameObject>, guest: wref<GameObject>) -> Void {
    if !TandemNative.IsHost() || !IsDefined(enemy) || !IsDefined(guest) {
      return;
    }
    let player = GetPlayer(game);
    let foe = enemy as ScriptedPuppet;
    if !IsDefined(player) || !IsDefined(foe) || foe.IsDead() || foe.IsCharacterCivilian() || TandemReactions.GuestOf(game, guest) == 0u {
      return;
    }
    for companion in player.GetNPCsAroundObject(60.0) {
      if IsDefined(companion) && companion != foe && !companion.IsDead() && companion.IsPlayerCompanion() && Equals(GameObject.GetAttitudeBetween(companion, enemy), EAIAttitude.AIA_Hostile) && NotEquals(GameObject.GetAttitudeBetween(companion, guest), EAIAttitude.AIA_Hostile) {
        TandemReactions.TakeOn(companion, enemy);
        TandemNative.LogDebug(s"reactions: companion \(EntityID.ToDebugStringDecimal(companion.GetEntityID())) takes on \(EntityID.ToDebugStringDecimal(enemy.GetEntityID())), who fights player \(TandemReactions.GuestOf(game, guest))'s V");
      }
    }
  }

  // A companion takes on `enemy` as a combat command makes it: a threat
  // alone does not, a companion enters combat only on a combat command or
  // while the local player is in combat (AIAutonomousConditions
  // .CombatCondition), and our V is not in the guest's fight
  // (engine/npcs.md §13.196). What AIActionHelper.SetCommandCombatTarget
  // does for an inject-combat-target command: the threat and the
  // `CommandCombatTarget` argument, which its target selection takes first
  // and drops once the enemy is dead or friendly. Its combat condition is
  // asked again at once (the threat may be known already: no threats
  // callback then).
  public static func TakeOn(companion: ref<ScriptedPuppet>, enemy: wref<GameObject>) -> Void {
    let ai = companion.GetAIControllerComponent();
    if !IsDefined(ai) {
      return;
    }
    ai.SetBehaviorArgument(n"CommandCombatTarget", ToVariant(enemy));
    TargetTrackingExtension.InjectThreat(companion, enemy);
    AIAutonomousConditions.SchedulePassiveConditionEvaluation(companion, 0.1);
  }
}

// An NPC entering combat with a guest's puppet: the host's own V gets no
// second chance or gag for it; the guest's game gets the cue. Per NPC: two
// NPCs entering combat at once (a squad: one at the guest, one at our V)
// each keep their own answer. Vanilla's OnCombat asks the dodge of the local
// V with this NPC's own PuppetIsNotVisible (wrapped below: only OnCombat
// calls it) and puts the gag's GagOpportunity on this NPC (taken off again).
// job thread safe: it writes only its own component's field and this NPC's
// own status effect
@addField(NPCStatesComponent)
public let tandemNoAvoid: Bool;

@wrapMethod(NPCStatesComponent)
private final func OnCombat() -> Void {
  TandemNative.HookRan(n"Reactions.NPCStatesComponent.OnCombat");
  let npc = this.GetPuppet() as NPCPuppet;
  let guest = 0u;
  if IsDefined(npc) {
    let target = FromVariant<wref<GameObject>>(npc.GetAIControllerComponent().GetBehaviorArgument(n"CombatTarget"));
    guest = TandemReactions.GuestOf(npc.GetGame(), target);
  }
  if guest == 0u {
    wrappedMethod();
    return;
  }
  let hadGag = StatusEffectSystem.ObjectHasStatusEffect(npc, t"BaseStatusEffect.GagOpportunity");
  this.tandemNoAvoid = true;
  wrappedMethod();
  this.tandemNoAvoid = false;
  if !hadGag {
    StatusEffectHelper.RemoveStatusEffect(npc, t"BaseStatusEffect.GagOpportunity");
  }
  TandemReactions.Cue(npc, guest, 1);
}

// Our V's dodge out of an NPC's combat start (OnCombat, its only caller):
// not for an NPC whose combat is with a guest's puppet.
@wrapMethod(NPCPuppet)
public final const func PuppetIsNotVisible() -> Bool {
  let states = this.GetStatesComponent();
  if IsDefined(states) && states.tandemNoAvoid {
    return true;
  }
  return wrappedMethod();
}

// Guest: the second chance on a proxy. The proxy has no senses and the
// host's NPC is the one that must not see us: vanilla's own conditions on
// our side (we just dodged, no cooldown), then the memory wipe goes to the
// host as a request (NpcEffect), which applies it only if its NPC does not
// see our puppet and answers with the OutOfSight cue for the rest (OnCue).
// (vanilla: PlayerPuppet.OnDodgeToAvoidCombatEvent, final.reds 39682. The
// host's detected bit cannot stand for "sees us": it holds while the NPC is
// in combat with us, which it has just entered.)
@wrapMethod(PlayerPuppet)
protected cb func OnDodgeToAvoidCombatEvent(evt: ref<DodgeToAvoidCombatEvent>) -> Bool {
  let npc = TandemTakedowns.Get(this.GetGame()).NpcOf(GameInstance.FindEntityByID(this.GetGame(), evt.npcID) as GameObject);
  if npc == 0u || TandemOwn.Npc(this.GetGame(), npc) {
    return wrappedMethod(evt);
  }
  let justDodged = StatusEffectHelper.HasStatusEffectWithTagConst(this, n"JustDodgedActiveBuffer");
  let cooldown = StatusEffectHelper.HasStatusEffectWithTagConst(this, n"DodgeOutOfSightCooldown");
  let failure = StatusEffectHelper.HasStatusEffectWithTagConst(this, n"SecondChancePerkCooldown");
  if justDodged && !cooldown && !failure {
    let ids: array<TweakDBID>;
    ArrayPush(ids, t"BaseStatusEffect.MemoryWipeOnDodge");
    TandemNative.SendNpcEffect(npc, ids, 0, 0u, 0ul);
    TandemNative.Log(s"reactions: second chance on \(npc): we dodged, does it still see us?");
  }
  return false;
}

// A guard broken by a guest's hit offers that guest the finisher, not our V.
@wrapMethod(NPCPoiseListener)
protected cb func OnStatPoolMinValueReached(value: Float) -> Bool {
  // Guest: a proxy's poise follows the host's (NpcPoise, Outcomes.reds);
  // whose finisher it is comes from the host, as a cue.
  if IsDefined(this.npc) && TandemOwn.IsProxy(this.npc.GetGame(), this.npc.GetEntityID()) {
    return true;
  }
  if IsDefined(this.npc) {
    let guest = TandemReactions.GuestOf(this.npc.GetGame(), this.npc.GetLastHitInstigator());
    if guest != 0u {
      TandemReactions.Cue(this.npc, guest, 2);
      return true;
    }
  }
  return wrappedMethod(value);
}

// Bait / Whistle from a guest: the NPC walks to that guest's V, not ours
// (vanilla takes the local player: final.reds 317768, 317836).
@wrapMethod(ForceMoveInCombatWhistleEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  let caster = TandemReactions.WhistleCaster(owner);
  this.tandemFacing = caster;
  if IsDefined(caster) {
    this.m_targetPosition = caster.GetWorldPosition();
    TandemNative.Log(s"reactions: whistle leads to player \(TandemReactions.GuestOf(owner.GetGame(), caster))");
  }
  wrappedMethod(owner);
}

@wrapMethod(UpdateWhistlePosition)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let owner = AIBehaviorScriptBase.GetPuppet(context);
  let caster = TandemReactions.WhistleCaster(owner);
  if !IsDefined(caster) {
    wrappedMethod(context);
    return;
  }
  let proxy: ref<GameObject>;
  let position = new Vector4(0.0, 0.0, 0.0, 0.0);
  if !UpdateWhistlePosition.TryGetDesiredWhistlePosition(owner, caster.GetWorldPosition(), position, proxy) {
    return;
  }
  this.SetTarget(context, IsDefined(proxy) ? proxy : caster);
  this.SetPosition(context, position);
}

// The NPC a forced move ends facing: the guest whose whistle it walks to
// (set by the whistle's ActionOn above); none: vanilla's, the local player
// (final.reds 317559).
@addField(ForceMoveInCombatEffector)
public let tandemFacing: wref<GameObject>;

// job thread safe: as vanilla's, one command to the owner's AI; it writes
// only its own effector.
@wrapMethod(ForceMoveInCombatEffector)
protected final func StartMovement(owner: ref<GameObject>, end: AIPositionSpec, desiredDistance: Float, movementType: moveMovementType) -> Void {
  if !IsDefined(this.tandemFacing) {
    wrappedMethod(owner, end, desiredDistance, movementType);
    return;
  }
  let moveCommand = new AICommsCallMoveToCommand();
  moveCommand.movementTarget = end;
  AIPositionSpec.SetEntity(moveCommand.facingTarget, EntityGameInterface.GetEntity(this.tandemFacing.GetEntity()));
  moveCommand.ignoreNavigation = false;
  moveCommand.desiredDistanceFromTarget = desiredDistance;
  moveCommand.movementType = movementType;
  moveCommand.finishWhenDestinationReached = true;
  this.m_aiComponent = (owner as ScriptedPuppet).GetAIControllerComponent();
  this.m_aiComponent.SendCommand(moveCommand);
  this.m_commandStarted = true;
}

// Host: the guest's puppet behind an effect on our NPC (the effect's
// instigator, as a guest's forwarded effect carries it); null: ours, or
// an NPC's.
public static func TandemGuestInstigator(owner: ref<GameObject>, instigator: ref<GameObject>) -> ref<GameObject> {
  if !IsDefined(owner) || !IsDefined(instigator) {
    return null;
  }
  return TandemReactions.GuestOf(owner.GetGame(), instigator) != 0u ? instigator : null;
}

// Whistle's legendary turn-away, from a guest: the guest's V is its
// instigator, not ours (vanilla takes GetPlayer: final.reds 317913).
// job thread safe: vanilla's own status effect calls, for another V.
@wrapMethod(ApplyLegendaryWhistleEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  let caster = TandemGuestInstigator(owner, this.GetInstigator());
  if !IsDefined(caster) {
    caster = TandemReactions.WhistleCaster(owner);
  }
  if !IsDefined(caster) {
    wrappedMethod(owner);
    return;
  }
  let instigatorEntityID = caster.GetEntityID();
  if NPCPuppet.IsInCombat(owner as ScriptedPuppet) || !StatusEffectSystem.ObjectHasStatusEffectWithTag(owner, n"Whistle") || StatusEffectSystem.ObjectHasStatusEffectWithTag(owner, n"WhistleTurnAway") {
    StatusEffectHelper.RemoveStatusEffectsWithTag(owner, n"WhistleTurnAway");
    StatusEffectHelper.ApplyStatusEffect(owner, t"BaseStatusEffect.WhistleLvl4", instigatorEntityID, this.GetProxyEntityID());
    return;
  }
  StatusEffectHelper.RemoveStatusEffectsWithTag(owner, n"Whistle");
  StatusEffectHelper.ApplyStatusEffect(owner, t"BaseStatusEffect.WhistleLvl4_TurnAway", instigatorEntityID, this.GetProxyEntityID());
}

// A guest's take-over (a drone, mech or android made friendly by its
// quickhack): our NPC becomes that guest's ally, as vanilla makes it ours
// (final.reds 315998): in the guest's puppet's attitude group (which has
// V's relations, Attitudes.reds), friendly to it. No squad to join (a
// puppet leads none) and no take-over perk read (the caster's, on its own
// game): the rest is vanilla's.
// job thread safe: vanilla's own calls, for another V; it writes only its
// own effector.
@wrapMethod(SetFriendlyEffector)
protected func ActionOn(owner: ref<GameObject>) -> Void {
  let caster = TandemGuestInstigator(owner, this.GetInstigator());
  if !IsDefined(caster) {
    wrappedMethod(owner);
    return;
  }
  this.m_target = owner;
  this.ChangeAttitude(owner, caster);
  AIActionHelper.SetFriendlyTargetAllSquadMembers(owner);
  let puppet = owner as ScriptedPuppet;
  if !IsDefined(puppet) {
    return;
  }
  let currentRole = puppet.GetAIControllerComponent().GetCurrentRole();
  if IsDefined(currentRole) && Equals(currentRole.GetRoleEnum(), EAIRole.Follower) {
    AIHumanComponent.SetCurrentRole(owner, new AINoRole());
  }
  if Equals(puppet.GetNPCType(), gamedataNPCType.Drone) {
    this.SetAnimFeature(puppet);
  }
  if Equals(puppet.GetNPCType(), gamedataNPCType.Android) && StatusEffectSystem.ObjectHasStatusEffectOfType(owner, gamedataStatusEffectType.AndroidTurnOff) {
    StatusEffectHelper.ApplyStatusEffect(owner, t"BaseStatusEffect.AndroidTurnOn");
  }
  TandemNative.LogDebug(s"reactions: player \(TandemReactions.GuestOf(owner.GetGame(), caster))'s take-over: our npc their ally");
}
