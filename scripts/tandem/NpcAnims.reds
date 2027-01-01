// How the NPCs a game runs animate, on the others' proxies
// (docs/architecture/npcs.md, NPCs; engine-knowledge §13.21). The owner
// sends what each shared NPC's animation graph reads: its high-level,
// upper-body and stance states (NPCStatesComponent), the weapon in its right
// hand, whom it looks or aims at, and the workspot it plays in (a bench, a
// wall to lean on, a cigarette). It sends only what changed (NpcAnims,
// reliable), when the game changes it: the wraps below queue the NPC as the
// game sets a state, puts an item in or out of its right hand, starts or
// ends its workspot, and as its body comes (back) into the world (an
// attach writes the states it comes with, by no state event: a crowd car's
// rider the population pool attaches again, Stand until its seat's Vehicle,
// pair-glass 2026-12-07), and the next tick reads it and sends (Events). Under
// them, whom an NPC out of Relaxed is after is read four times a second (no
// event says the top threat changed), and everything every 2 s (Sample),
// which logs what the events missed. Each shot of its weapon goes as
// NpcShot. A guest puts its brain-off proxy in the
// same states the way NPCStatesComponent does it (anim features, wrappers,
// blackboard, combat mode), gives it the weapon, a look-at, and plays the
// same workspot on it, so the proxy's own graph plays the animations with
// their sounds. Shots play the weapon's own effects (flash, report, shells).
//
// Owned by TandemNpcs (Npcs.reds), which calls Sample/Forget on the host
// and Follow/Drop on a guest.

// The game set one of the three states. Every script path ends in these
// (final.reds: the statics NPCPuppet.ChangeHighLevelState and siblings, the
// AI actions' ChangeNPCState and ResetNPCState all raise NPCStateChangeSignal
// -> ScriptedPuppet.OnSignalNPCStateChangeSignal ->
// OnNPCStateChangeSignalReceived -> these; OnDead calls the upper body's
// itself), the only callers of SetCurrent...State besides our TandemFollow.
// They may run on a job thread (the AI's signals): they read, call the
// wrapped method and queue the NPC; TandemNpcAnims.Events acts on the tick.
@wrapMethod(NPCStatesComponent)
private final func ChangeHighLevelState(newState: gamedataNPCHighLevelState) -> Void {
  let before = this.GetCurrentHighLevelState();
  wrappedMethod(newState);
  let owner = this.GetOwner();
  if IsDefined(owner) && NotEquals(before, this.GetCurrentHighLevelState()) {
    TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), owner.GetEntityID(), n"high", false);
  }
}

@wrapMethod(NPCStatesComponent)
private final func ChangeUpperBodyState(newState: gamedataNPCUpperBodyState) -> Void {
  let before = this.GetCurrentUpperBodyState();
  wrappedMethod(newState);
  let owner = this.GetOwner();
  if IsDefined(owner) && NotEquals(before, this.GetCurrentUpperBodyState()) {
    TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), owner.GetEntityID(), n"upper", false);
  }
}

@wrapMethod(NPCStatesComponent)
private final func ChangeStanceState(newState: gamedataNPCStanceState) -> Void {
  let before = this.GetCurrentStanceState();
  wrappedMethod(newState);
  let owner = this.GetOwner();
  if IsDefined(owner) && NotEquals(before, this.GetCurrentStanceState()) {
    TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), owner.GetEntityID(), n"stance", false);
  }
}

// An item came into an NPC's right hand, or left it (the engine's slot
// events, as the game's own anim wrappers follow them). Queued only.
@wrapMethod(NPCPuppet)
protected cb func OnItemAddedToSlot(evt: ref<ItemAddedToSlot>) -> Bool {
  let result = wrappedMethod(evt);
  if Equals(evt.GetSlotID(), t"AttachmentSlots.WeaponRight") {
    TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), this.GetEntityID(), n"weapon", false);
  }
  return result;
}

@wrapMethod(NPCPuppet)
protected cb func OnItemRemovedFromSlot(evt: ref<ItemRemovedFromSlot>) -> Bool {
  let result = wrappedMethod(evt);
  if Equals(evt.GetSlotID(), t"AttachmentSlots.WeaponRight") {
    TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), this.GetEntityID(), n"weapon", false);
  }
  return result;
}

// A puppet's workspot started or ended (V's own class overrides both
// without calling these). Queued only.
@wrapMethod(ScriptedPuppet)
protected cb func OnWorkspotStartedEvent(evt: ref<WorkspotStartedEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), this.GetEntityID(), n"workspot", false);
  return result;
}

@wrapMethod(ScriptedPuppet)
protected cb func OnWorkspotFinishedEvent(evt: ref<WorkspotFinishedEvent>) -> Bool {
  let result = wrappedMethod(evt);
  TandemStreaming.QueueStreamed(TandemStreamKind.Npc(), this.GetEntityID(), n"workspot", false);
  return result;
}

// Host: one shot of an NPC's weapon (every NPC shot goes through
// AIWeapon.Fire: AI behaviours and devices alike).
// job thread safe: what it keeps in TandemShots is fixed slots, sized before any job thread can reach them and never resized (one element written, no push, no erase: Shots.reds' header)
@wrapMethod(AIWeapon)
public final static func Fire(
  weaponOwner: wref<GameObject>,
  weapon: wref<WeaponObject>,
  const timeStamp: Float,
  tbhCoefficient: Float,
  requestedTriggerMode: gamedataTriggerMode,
  opt targetPosition: Vector4,
  opt target: ref<GameObject>,
  opt rangedAttack: TweakDBID,
  opt maxSpreadOverride: Float,
  opt aimingDelay: Float,
  opt offset: Vector4,
  opt shouldTrackTarget: Bool,
  opt predictionTime: Float,
  opt posProviderOverride: ref<IPositionProvider>,
  opt muzzleOffset: Vector4,
  opt weaponCustomEvent: CName
) {
  // A body on its way out of the world (TandemWheels.DeleteBody) fires nothing
  // more, in a session or not: hidden as it waits for its scene, it shot on
  // out of nothing. Its brain off (Pacify) does not stop one in a fight.
  if IsDefined(weaponOwner) && TandemWheels.BodyLeaving(weaponOwner.GetEntityID()) {
    TandemNative.LogDebug(s"bodies: \(EntityID.ToDebugStringDecimal(weaponOwner.GetEntityID())) fires on its way out: its shot dropped");
    return;
  }
  // One out of our V's way (TandemVisibility.Absent) fires nothing: its
  // behaviour may run on with its brain off, as a proxy's does (§13.207).
  if IsDefined(weaponOwner) && TandemVisibility.Fires(weaponOwner) {
    return;
  }
  // At a guest's puppet: that guest's game fires it and decides the hit
  // (Shots.reds). The cosmetic shot below then skips that guest (its proxy
  // fires for real): the endpoint leaves it out. A shot at a point (no
  // target: a boss's burst, a shotgun's) is at the NPC's combat target
  // when the point is at it (TandemShots.AimOf).
  // A proxy's own shot (it fires the host's shots through AI_ShootAt,
  // Shots.reds): dropped, its brain on or off.
  if IsDefined(weaponOwner) && TandemNative.IsStarted() && TandemOwn.IsProxy(weaponOwner.GetGame(), weaponOwner.GetEntityID()) {
    let proxyShots = TandemShots.Of(weaponOwner.GetGame());
    if IsDefined(proxyShots) && proxyShots.ProxyFires(weaponOwner, target) {
      return;
    }
  }
  if IsDefined(weaponOwner) && TandemNative.IsStarted() && TandemOwn.Entity(weaponOwner.GetGame(), weaponOwner.GetEntityID()) {
    let shots = TandemShots.Of(weaponOwner.GetGame());
    if IsDefined(shots) {
      shots.Fired(weaponOwner.GetEntityID());
    }
    let aimed = IsDefined(shots) ? shots.AimOf(weaponOwner, target, targetPosition) : null;
    if IsDefined(aimed) {
      shots.Announce(weaponOwner, weapon, aimed, tbhCoefficient, requestedTriggerMode, rangedAttack, shouldTrackTarget);
    }
  }
  // A placed turret's shot (Turrets.reds). Host (or the guest that speaks
  // for its turrets apart from the host): queued for the guests, who
  // draw it on their copy. Guest, linked with the host: our copy fires only
  // the shots the host's turret fired (the passing call), never its own.
  let turret = weaponOwner as SecurityTurret;
  // A copy in another player's hands fires nothing of its own.
  if IsDefined(turret) && turret.TandemInHands() && !TandemStreaming.IsPassing(turret.GetEntityID()) {
    return;
  }
  if IsDefined(turret) && TandemNative.IsStarted() && TandemTurrets.Follows(turret) {
    if TandemTurrets.Speaks() {
      let at = targetPosition;
      if IsDefined(target) {
        at = target.GetWorldPosition();
      }
      TandemStreaming.QueuePoint(TandemPointKind.DeviceShot(), turret.GetEntityID(), IsDefined(target) ? target.GetEntityID() : EntityID.FromHash(0ul), n"None", at, 0);
    } else if !turret.m_tandemOwnFire && TandemTurrets.SpeakerFires(turret) && !TandemStreaming.IsPassing(turret.GetEntityID()) {
      // A burst at our V that started before the host's fire was ours to
      // follow (we linked with it mid-fight): its lock is said as the held
      // ShootStart says it (queued; TandemTurrets.Locked says it once), or
      // the host's turret never took our puppet and nobody fired at us.
      if IsDefined(target) && target.IsPlayer() {
        TandemStreaming.QueuePoint(TandemPointKind.DeviceAim(), turret.GetEntityID(), target.GetEntityID(), n"None", target.GetWorldPosition(), 3);
      }
      return;
    }
  }
  wrappedMethod(weaponOwner, weapon, timeStamp, tbhCoefficient, requestedTriggerMode, targetPosition, target, rangedAttack, maxSpreadOverride, aimingDelay, offset, shouldTrackTarget, predictionTime, posProviderOverride, muzzleOffset, weaponCustomEvent);
  if TandemNative.IsStarted() && IsDefined(weaponOwner) && IsDefined(weapon) && weapon.IsAttached() && TandemOwn.Entity(weaponOwner.GetGame(), weaponOwner.GetEntityID()) {
    let at = targetPosition;
    if Vector4.IsZero(at) && IsDefined(target) {
      at = target.GetWorldPosition();
    }
    TandemNpcAnims.Shot(weaponOwner, weapon.IsSilenced() ? 17 : 16, at);
  }
}

// (probe) Host: an NPC's shooting action, each update. One of ours that
// shoots at a puppet and fires nothing for 3 s says which of the action's
// early returns holds (TandemShots.Shooting, §13.207).
// job thread safe: it writes only TandemShots' fixed slots, never resized (Shots.reds' header)
@wrapMethod(AISubActionShootWithWeapon_Record_Implementation)
public final static func Update(context: ScriptExecutionContext, record: wref<AISubActionShootWithWeapon_Record>, const duration: Float) -> AIbehaviorUpdateOutcome {
  if TandemNative.IsStarted() {
    let owner = ScriptExecutionContext.GetOwner(context);
    let shots = IsDefined(owner) ? TandemShots.Of(owner.GetGame()) : null;
    if IsDefined(shots) {
      shots.Shooting(context, record, duration);
    }
  }
  return wrappedMethod(context, record, duration);
}

// A guest: the host's states on a proxy, as NPCStatesComponent applies its
// own (ChangeHighLevelState and siblings, final.reds:168077-168123), minus
// what belongs to the NPC's brain or to the local V (senses presets, voice,
// squad and security calls, the player's high-level event): the proxy's
// brain is off and these states are the host's NPC's, not ours.
@addMethod(NPCStatesComponent)
public final func TandemFollow(high: gamedataNPCHighLevelState, upper: gamedataNPCUpperBodyState, stance: gamedataNPCStanceState) -> Void {
  let owner = this.GetOwner();
  let previous = this.GetCurrentHighLevelState();
  if NotEquals(previous, high) && this.SetCurrentHighLevelState(high) {
    this.m_previousHighLevelState = previous;
    let feature = new AnimFeature_NPCState();
    feature.state = EnumInt(high);
    AnimationControllerComponent.ApplyFeature(owner, this.m_highLevelAnimFeatureName, feature);
    AnimationControllerComponent.SetAnimWrapperWeightOnOwnerAndItems(owner, NPCStatesComponent.GetAnimWrapperNameBasedOnHighLevelState(previous), 0.0);
    AnimationControllerComponent.SetAnimWrapperWeightOnOwnerAndItems(owner, NPCStatesComponent.GetAnimWrapperNameBasedOnHighLevelState(high), 1.0);
    let board = this.GetPuppetStateBlackboard();
    if IsDefined(board) {
      board.SetInt(GetAllBlackboardDefs().PuppetState.HighLevel, EnumInt(high));
      board.FireCallbacks();
    }
    this.HandleCombatStateAnimHint(high, previous);
  }
  if NotEquals(this.GetCurrentUpperBodyState(), upper) && this.SetCurrentUpperBodyState(upper) {
    this.UpdateUpperBodyState();
  }
  let stancePrevious = this.GetCurrentStanceState();
  if NotEquals(stancePrevious, stance) && this.SetCurrentStanceState(stance) {
    this.SetPreviousStanceState(stancePrevious);
    this.UpdateStanceState();
  }
}

// Seated: the stance that sits, told to its animations even when it has it
// already (told before its rig had loaded, or before its seat, it stood).
@addMethod(NPCStatesComponent)
public final func TandemSit() -> Void {
  let previous = this.GetCurrentStanceState();
  if Equals(previous, gamedataNPCStanceState.VehicleWindow) {
    return;
  }
  if NotEquals(previous, gamedataNPCStanceState.Vehicle) && this.SetCurrentStanceState(gamedataNPCStanceState.Vehicle) {
    this.SetPreviousStanceState(previous);
  }
  this.UpdateStanceState();
}

// What the owner last sent for one NPC.
public class TandemNpcAnimSent {
  public let npc: Uint32;
  public let entity: EntityID;
  public let anim: TandemNpcAnim;
  // Read once more at this time (0: no): what an event's change brings a
  // moment after it (the workspot's instance, whom it is after).
  public let settleAt: Float;
  // No longer in the owner's list (Forget, Clear): a record kept on its
  // NPC (Npcs.reds TandemNpcKnown.animSent) is looked up again.
  public let dropped: Bool;
  // The round of events it was last read in (several events in a tick: one
  // read).
  public let round: Int32;
  // In a workspot whose instance we could not read (not sent), or seated
  // in a vehicle whose seat is not sent: said once as a fallback each time
  // it starts.
  public let unread: Bool;
  // Since when it sits in a vehicle (0: it does not).
  public let mountedAt: Float;
}

// A guest's view of one proxy: the host's latest state, and what of it is
// applied.
public class TandemNpcAnimProxy {
  // Out of its workspot until then (Rides).
  public let ridesTo: Float;
  public let npc: Uint32;
  // Its place among the proxies as last found (TandemNpcs.ProxyPlace).
  public let place: Int32;
  public let anim: TandemNpcAnim;
  public let dirty: Bool;
  public let applied: Bool;
  public let shown: TandemNpcAnim;
  public let look: ref<LookAtAddEvent>;
  public let lookAt: Uint32;
  // The host's workspot, played on the proxy.
  public let spot: ref<TandemSpot>;
  // Seated in a vehicle here (Npcs.reds FollowSeat): the seat gives the
  // pose, not the owner's stance or workspot.
  public let seated: Bool;
  public let seatCheckedAt: Float;
  // The AI events its owner's behaviour sent (each new count), in order,
  // not played yet: several in one tick each play (research §13.218).
  public let aiEvents: array<CName>;
  public let aiSeqs: array<Int32>;
  // The guns its hand put away (TandemWeapons.Shed).
  public let putAway: array<ItemID>;
}

// A workspot played on a body tandem moves (an NPC proxy, a player's
// puppet: Activities.reds): the same workspot resource, played from the
// body's own workspot component placed where the body stands, then the same
// entry of its tree. While it plays, tandem's controller keeps still (the
// workspot places the body); when the one it follows gets up, the body
// plays the exit. `hold`: the puppet id this holds while it plays (0: the
// caller holds it). An entry under 0: the tree plays from its start, never
// jumped (an idle of ours, with no owner's entry to follow).
public class TandemSpot {
  // 0 out, 1 entering (since `since`), 2 in, 3 leaving.
  public let state: Int32;
  public let path: Uint64;
  public let entry: Int32;
  public let since: Float;
  // Times the copy left the workspot by itself while its owner stayed.
  public let replays: Int32;
  // Out within 3 s of going in once already at this resource (its entry's
  // sequence ran to the exit before the first keep-alive jump): a second
  // time is the fallback, never a loop. Out that soon up to three times,
  // each time jumped sooner: its run is read twice a second, so 0.6 of a
  // reading can still be longer than the entry (0.78 s, again: 2026-11-30).
  public let quickOut: Bool;
  public let quickOuts: Int32;
  // When it was last jumped to its entry, last checked for being in.
  public let jumpedAt: Float;
  public let checkedAt: Float;
  // When it last got up (0: settled), where its body last stood.
  public let leftAt: Float;
  public let lastPlace: Vector4;
  public let sampledAt: Float;
  // Its owner's NPC's place as last seen before entering, and since when.
  public let ownerAt: Vector4;
  public let ownerStillSince: Float;
  // How often it is jumped to its entry again (0: the default, 6 s);
  // shorter once its tree ran to its exit sooner (Step, state 2).
  public let period: Float;
  // In the game's own workspot, not one played from our component: a body
  // of the game's own handed over in place (a region's hand-over, a time
  // skip's rebuild) that sat there already. Never jumped: the owner's entry
  // jumped in that instance took it out within a tick (ride 27, host
  // 2026-12-23: proxy 92 out 0.03 s after its jump to entry 8, then left
  // standing beside its bench). It sits as the game seats it.
  public let own: Bool;

  public func Playing() -> Bool {
    return this.state == 1 || this.state == 2;
  }

  public func Period() -> Float {
    return this.period > 0.0 ? this.period : 6.0;
  }

  public func Step(game: GameInstance, body: ref<ScriptedPuppet>, hold: Uint32, want: Uint64, entry: Int32, now: Float, label: String) -> Void {
    let workspots = GameInstance.GetWorkspotSystem(game);
    switch this.state {
      case 0:
        if want != 0ul && this.Settled(body, now) {
          this.Enter(game, body, hold, want, now, label);
        }
        break;
      case 1:
        if workspots.IsActorInWorkspot(body) {
          this.state = 2;
          // An entry under 0: none to follow (an idle of ours, Activities.
          // reds), the tree plays from its start.
          if entry >= 0 && !this.own {
            workspots.SendJumpCommandEnt(body, entry, true);
          }
          this.entry = entry;
          this.jumpedAt = now;
          TandemNative.Log(s"\(label) in workspot \(want), entry \(this.entry)");
        } else if now - this.since > 2.0 {
          // Never started: leave it standing, moved by the controller.
          this.state = 0;
          this.path = want;
          if hold != 0u {
            TandemNative.HoldPuppet(hold, false);
          }
          TandemNative.Log(s"\(label) could not enter workspot \(want)");
          TandemDegraded.Fallback("workspot not entered", s"\(label) could not enter workspot \(want): left standing");
        }
        break;
      case 2:
        if want != this.path {
          this.quickOut = false;
          this.quickOuts = 0;
          this.period = 0.0; // the next resource's entries are its own
          this.state = 3;
          this.since = now;
          workspots.SendSlowExitSignal(body);
          break;
        }
        if entry != this.entry {
          this.entry = entry;
          this.jumpedAt = now;
          if entry >= 0 && !this.own {
            workspots.SendJumpCommandEnt(body, this.entry, false);
          }
          break;
        }
        // Kept at the owner's entry: played once from its start, the copy's
        // tree runs on to its exit while the owner's stays, held by its AI
        // (22 copies stood up by themselves in 70 s, 2026-11-23). Jumped to
        // the same entry again before it can (the game's own blend), as the
        // owner's spot keeps the owner there.
        if this.entry >= 0 && !this.own && (now - this.jumpedAt >= this.Period() || now < this.jumpedAt) {
          this.jumpedAt = now;
          workspots.SendJumpCommandEnt(body, this.entry, false);
        }
        // Whether it is still in: twice a second, not every tick.
        if now - this.checkedAt < 0.5 && now >= this.checkedAt {
          break;
        }
        this.checkedAt = now;
        if this.own && !workspots.IsActorInWorkspot(body) {
          // The game's own spot let it go (its AI, its community, a fright)
          // while its owner still has it there: no spot of ours to put it
          // back in. It follows its owner from where it stands, as a proxy
          // out of a workspot does; the owner's next workspot is entered as
          // any (Enter), this one not again.
          this.own = false;
          this.state = 0;
          this.leftAt = now;
          if hold != 0u {
            TandemNative.HoldPuppet(hold, false);
            TandemNative.AttachController(hold, body);
          }
          TandemNative.Log(s"\(label) left the game's own workspot \(this.path) by itself: follows its owner");
          break;
        }
        if !workspots.IsActorInWorkspot(body) && now - this.since < 3.0 && this.quickOuts < 3 && now - this.jumpedAt > 0.0 {
          // Out within 3 s of going in, after its jump: the owner's entry's
          // sequence is shorter than that (an entry of 1.7 s ran to its exit
          // in every copy jumped to it; the first copies out within 3 s were
          // left standing, pair-corpse-pose 2026-11-28). Once back in at the
          // entry, jumped again at 0.6 of the time it ran (an entry run out
          // in 0.53 s was out again before a 1 s floor's next jump, and left
          // standing: pair-crowd-crossings 2026-11-29; 0.25 s at least).
          let ran = now - this.jumpedAt;
          this.quickOut = true;
          this.quickOuts += 1;
          this.period = MaxF(0.25, ran * (this.quickOuts == 1 ? 0.6 : 0.4));
          this.replays += 1;
          this.state = 0;
          let path = this.path;
          this.path = 0ul;
          this.Enter(game, body, hold, path, now, label);
          TandemNative.Log(s"\(label) left workspot \(path) \(ran) s after its jump to entry \(this.entry): back in, jumped every \(this.period) s");
        } else if !workspots.IsActorInWorkspot(body) && now - this.since < 3.0 {
          // Out again within 3 s of going in: not played in a loop.
          this.state = 0;
          if hold != 0u {
            TandemNative.HoldPuppet(hold, false);
            TandemNative.AttachController(hold, body);
          }
          // Out within a tick of the jump, twice: the owner's entry is the
          // spot's way out (0.04 s after it, pair-crowd-crossings
          // 2026-11-29), which the copy took as the owner is taking it.
          if now - this.jumpedAt < 0.25 {
            TandemNative.LogDebug(s"\(label) left workspot \(this.path) at its entry \(this.entry), a way out: out with its owner");
            break;
          }
          TandemDegraded.Fallback("workspot not entered", s"\(label) left workspot \(this.path) at once (entry \(this.entry), \(now - this.jumpedAt) s after its jump, again): left standing");
        } else if !workspots.IsActorInWorkspot(body) {
          // Our copy's tree ran to its end (played once from its start, it
          // reaches the exit; the owner's stays, its spot kept by its AI):
          // the copy stood up while the owner sat, and sat again at the
          // owner's next entry. Back in at the owner's entry, as the spot
          // keeps the owner's NPC there. A tree that reached its exit sooner
          // than the keep-alive jump (an entry's sequence under 6 s: the
          // 1 in 90 copies that still stood up by themselves, 2026-11-23)
          // is jumped again sooner from now on: at 0.6 of the time it ran
          // (read twice a second), not under 1.5 s.
          let ran = now - this.jumpedAt;
          this.quickOut = false;
          this.quickOuts = 0;
          if ran > 0.0 && ran < this.Period() {
            this.period = MaxF(1.0, ran * 0.6);
            TandemNative.LogDebug(s"\(label) workspot \(this.path) ran to its exit \(ran) s after its jump: jumped every \(this.period) s");
          }
          this.replays += 1;
          this.state = 0;
          let path = this.path;
          this.path = 0ul;
          this.Enter(game, body, hold, path, now, label);
          TandemNative.LogDebug(s"\(label) left workspot \(path) by itself while its owner stays: back in (\(this.replays) so far)");
        }
        break;
      case 3:
        if !workspots.IsActorInWorkspot(body) || now - this.since > 4.0 {
          if workspots.IsActorInWorkspot(body) {
            workspots.StopNpcInWorkspot(body);
          }
          this.state = 0;
          this.path = 0ul;
          this.leftAt = now;
          if hold != 0u {
            TandemNative.HoldPuppet(hold, false);
            // The workspot took its movement controller off as it went in
            // ("controller detached"): never put back, the copy stayed where
            // it had sat while its owner walked on (15 to 31 m off,
            // kabuki-market 2026-11-28).
            TandemNative.AttachController(hold, body);
          }
        }
        break;
    }
  }

  // Out of one workspot, into the next only once the body has walked where
  // its owner went and stands (the owner gets up, walks a few metres, sits
  // at the next: the copy sat down where it had got up, 5.6 m off, as soon
  // as the next was said). At most 6 s.
  private func Settled(body: ref<ScriptedPuppet>, now: Float) -> Bool {
    if this.leftAt <= 0.0 || now < this.leftAt || now - this.leftAt >= 6.0 {
      return true;
    }
    if now - this.leftAt < 1.0 {
      return false;
    }
    // (sampled every quarter second: still means under 0.2 m/s)
    if now - this.sampledAt < 0.25 && now >= this.sampledAt {
      return false;
    }
    this.sampledAt = now;
    let at = body.GetWorldPosition();
    let still = Vector4.Distance(at, this.lastPlace) < 0.05;
    this.lastPlace = at;
    if still {
      this.leftAt = 0.0;
    }
    return still;
  }

  // Out at once (the one it follows is gone).
  public func Stop(game: GameInstance, body: ref<ScriptedPuppet>) -> Void {
    if IsDefined(body) && GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(body) {
      GameInstance.GetWorkspotSystem(game).StopNpcInWorkspot(body);
    }
    this.state = 0;
    this.path = 0ul;
    this.own = false;
  }

  // script logic: each decision reads the engine at that step (the owner's
  // place, the body's components, the workspot system) and acts on it.
  private func Enter(game: GameInstance, body: ref<ScriptedPuppet>, hold: Uint32, path: Uint64, now: Float, label: String) -> Void {
    if path == this.path {
      return; // that one failed: not again until it changes
    }
    // In a pair of the game's own (a boss's grab this game plays with its V:
    // Grabs.reds), whose owner's half is what was sent: kept in it, never
    // broken by the owner's half played alone.
    let info = GameInstance.GetWorkspotSystem(game).GetExtendedInfo(body);
    if IsDefined(info) && info.playingSyncAnim {
      this.path = path;
      TandemNative.Log(s"\(label) plays a pair of this game's own: kept in it (its owner's workspot \(path) not played)");
      return;
    }
    // Its owner's NPC walks to its spot inside the workspot: entered at
    // once, the copy sat down where the owner was still walking (4.7 m off,
    // kabuki-market 2026-11-27). Entered once the owner has stood still 1 s.
    if hold != 0u {
      let owner = TandemNative.RemotePosition(hold);
      if owner.W > 0.0 {
        if Vector4.Distance(owner, this.ownerAt) > 0.05 {
          this.ownerAt = owner;
          this.ownerStillSince = now;
        }
        if now - this.ownerStillSince < 1.0 {
          return;
        }
        // Where its owner's sits, not where the copy stood: a copy still
        // walking (or late to spawn) played its owner's bench 7 to 40 m off
        // and stayed there (kabuki-market, 2026-11-27). A brain-off copy
        // takes no teleport: its movement controller, free, brings it there
        // first (it moves a far body in one frame).
        // (A copy the controller cannot bring there in 4 s is entered where
        // it stands, as before.)
        if Vector4.Distance(body.GetWorldPosition(), owner) > 0.5 && now - this.ownerStillSince < 5.0 {
          TandemNative.HoldPuppet(hold, false);
          return;
        }
      }
    }
    let spot = TandemSpot.ComponentOf(body);
    if !IsDefined(spot) {
      let others = 0;
      for component in body.GetComponents() {
        if IsDefined(component as WorkspotResourceComponent) {
          others += 1;
        }
      }
      // An NPC that was ours before (a region's hand-over: pair-world
      // 2026-11-29) was built without our component, by its own community,
      // and may sit in the game's own spot already: kept in it as the game
      // plays it, never jumped (`own`).
      if GameInstance.GetWorkspotSystem(game).IsActorInWorkspot(body) {
        if hold != 0u {
          TandemNative.HoldPuppet(hold, true);
        }
        this.state = 1;
        this.path = path;
        this.since = now;
        this.own = true;
        TandemNative.Log(s"\(label) has no workspot component, already in the game's own: kept in it, not jumped");
        return;
      }
      TandemNative.Log(s"\(label) has no workspot component (\(others) of another name)");
      TandemDegraded.Fallback("workspot not entered", s"\(label) has no workspot component: left standing");
      this.path = path;
      return;
    }
    if !TandemNative.SetResourcePath(spot, n"workspotResource", path) {
      TandemDegraded.Fallback("workspot not entered", s"\(label) could not take workspot \(path): left standing");
      this.path = path;
      return;
    }
    // Its local transform is the entity's own frame: the body's world
    // position given there played the workspot 2.3 km away, rotated about
    // the entity (a seated proxy gone from its bench, 2026-11-23). At the
    // entity's origin: where the body stands.
    spot.SetLocalTransform(Vector4(0.0, 0.0, 0.0, 1.0), Quaternion(0.0, 0.0, 0.0, 1.0));
    if hold != 0u {
      TandemNative.HoldPuppet(hold, true);
    }
    GameInstance.GetWorkspotSystem(game).PlayNpcInWorkspot(body, body, body, TandemNpcAnims.SpotName(), n"None", 0.3);
    this.own = false;
    this.state = 1;
    this.path = path;
    this.since = now;
  }

  public static func ComponentOf(body: ref<ScriptedPuppet>) -> ref<WorkspotResourceComponent> {
    for component in body.GetComponents() {
      let spot = component as WorkspotResourceComponent;
      if IsDefined(spot) && Equals(spot.GetName(), TandemNpcAnims.SpotName()) {
        return spot;
      }
    }
    return null;
  }
}

public class TandemNpcAnims {
  private let m_game: GameInstance;
  private let m_npcs: wref<TandemNpcs>;
  private let m_sent: array<ref<TandemNpcAnimSent>>;
  private let m_proxies: array<ref<TandemNpcAnimProxy>>;
  private let m_shots: Int32;
  private let m_applied: Int32;
  private let m_you: Uint32;
  // The records whose Assemble we watch (WatchRecord).
  private let m_records: array<TweakDBID>;

  // Owner: the time of this tick, the round of events.
  private let m_now: Float;
  private let m_round: Int32;
  // Owner: the NPCs read on an event and not settled yet (sampled every
  // round until they are: Settling).
  private let m_settling: array<Uint32>;
  // Owner: the game's own changes taken off the queue, by what changed
  // (high, upper, stance, weapon, workspot, attach), for NPCs we share.
  private let m_events: array<Int32>;
  // Owner: messages sent, by what found the change: an NPC's first read, an
  // event, the read a moment after an event, the 4 Hz read of whom it is
  // after, the 2 s poll (what has no event: a workspot's entry, a target).
  private let m_first: Int32;
  private let m_byEvent: Int32;
  private let m_settled: Int32;
  private let m_byTarget: Int32;
  private let m_byHand: Int32;
  private let m_polled: Int32;
  // Owner: changes the events should have told and a poll found (of them,
  // those of the three states).
  private let m_missed: Int32;
  private let m_missedStates: Int32;

  // Guest: the host's NPC shots whose bullet was drawn.
  private let m_bullets: Int32;

  // An NPC is read once more this long after an event (whom one out of
  // Relaxed is after: on each sample, npcs::kSampleRounds; everything: the
  // full read, npcs::kFullReadRounds).
  public static func Interval() -> Float {
    return 0.25;
  }

  // The component a proxy plays the host's workspots from.
  public static func SpotName() -> CName {
    return n"TandemWorkspot";
  }

  public func Start(game: GameInstance, npcs: ref<TandemNpcs>) -> Void {
    this.m_game = game;
    this.m_npcs = npcs;
    this.m_events = [0, 0, 0, 0, 0, 0];
    // Every proxy and player puppet gets a workspot component of its own
    // while it is built (Codeware: components can be added until the entity
    // initializes).
    GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Assemble", this, n"OnAssemble")
      .AddTarget(DynamicEntityTarget.Tag(n"Tandem.Proxy"))
      .AddTarget(DynamicEntityTarget.Tag(n"Tandem.Puppet"));
  }

  // A proxy's record, before its first body of that record is spawned. A
  // component added at Assemble never reached an NPC proxy (79 and then 188
  // "has no workspot component" at kabuki-market, by tag and by record,
  // 2026-11-23), as edits at Assemble came too late for the animation probe
  // (engine/measurements.md): the component goes into the entity's template
  // while it is extracted (Entity/Extract, the builder's own AddComponent),
  // watched by record as Probe.reds does.
  public func WatchRecord(record: TweakDBID) -> Void {
    if ArrayContains(this.m_records, record) {
      return;
    }
    ArrayPush(this.m_records, record);
    GameInstance.GetCallbackSystem().RegisterCallback(n"Entity/Extract", this, n"OnExtract")
      .AddTarget(EntityTarget.RecordID(record));
  }

  // (watched by record: our own NPCs of that record get one too, unused)
  private cb func OnExtract(event: ref<EntityBuilderEvent>) {
    let template = event.GetEntityBuilder().GetTemplate();
    if !IsDefined(template) {
      return;
    }
    for component in template.GetComponents() {
      if Equals(component.GetName(), TandemNpcAnims.SpotName()) {
        return;
      }
    }
    let spot = new WorkspotResourceComponent();
    spot.name = TandemNpcAnims.SpotName();
    template.AddComponent(spot);
  }

  private cb func OnAssemble(event: ref<EntityLifecycleEvent>) {
    let entity = event.GetEntity();
    if !IsDefined(entity) {
      return;
    }
    // (watched by record: our own NPCs of that record too; one each)
    for component in entity.GetComponents() {
      if Equals(component.GetName(), TandemNpcAnims.SpotName()) {
        return;
      }
    }
    let spot = new WorkspotResourceComponent();
    spot.name = TandemNpcAnims.SpotName();
    entity.AddComponent(spot);
    TandemNative.LogDebug(s"npc anims: workspot component given to \(TandemNative.EntityHex(entity.GetEntityID()))");
  }

  public func Clear() -> Void {
    for sent in this.m_sent {
      sent.dropped = true;
    }
    ArrayClear(this.m_sent);
    ArrayClear(this.m_settling);
    ArrayClear(this.m_proxies);
  }

  public func Report() -> String {
    return s"anims: \(ArraySize(this.m_sent)) sent, \(ArraySize(this.m_proxies)) followed, \(this.m_applied) applied, \(this.m_shots) shots; changes sent: \(this.m_first) first, \(this.m_byEvent) by events (\(this.m_events[0]) high, \(this.m_events[1]) upper, \(this.m_events[2]) stance, \(this.m_events[3]) weapon, \(this.m_events[4]) workspot, \(this.m_events[5]) attach), \(this.m_settled) settled, \(this.m_byTarget) by the target read, \(this.m_byHand) by the hand read, \(this.m_polled) polled, missed \(this.m_missed) (\(this.m_missedStates) of them states)";
  }

  // ---- the owner ----

  // Each frame: the NPCs the game changed since the last one (the wraps at
  // the top), read and sent now. Only those we run and already share: any
  // other is a proxy, a hidden copy of ours, or not announced yet (its
  // first Sample reads it whole).
  public func Events(now: Float, you: Uint32) -> Void {
    this.m_now = now;
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let attitudes = IsDefined(system) ? system.Attitudes() : null;
    if !IsDefined(attitudes) {
      return;
    }
    let events = attitudes.TakeChanged();
    if ArraySize(events) == 0 {
      return;
    }
    this.m_round += 1;
    for event in events {
      let sent = this.FindSentOf(event.entity);
      if IsDefined(sent) {
        let what = TandemNpcAnims.EventIndex(event.cls);
        this.m_events[what] += 1;
        if sent.round != this.m_round {
          sent.round = this.m_round;
          let npc = GameInstance.FindEntityByID(this.m_game, event.entity) as ScriptedPuppet;
          // The dead are not sampled (Npcs.Share): their death goes its own way.
          if IsDefined(npc) && !npc.IsDead() && IsDefined(this.m_npcs) && this.m_npcs.OwnsEntity(event.entity) {
            let anim = this.StateOf(npc, sent.npc, you);
            let changed = TandemNpcAnims.Changed(sent.anim, anim);
            sent.settleAt = now + TandemNpcAnims.Interval();
            if !ArrayContains(this.m_settling, sent.npc) {
              ArrayPush(this.m_settling, sent.npc);
            }
            if changed != 0 {
              TandemNative.LogDebug(s"npc anims: event (\(NameToString(event.cls))): npc \(sent.npc)\(TandemNpcAnims.Diff(sent.anim, anim, changed))");
              anim.aiEvent = sent.anim.aiEvent;
              anim.aiSeq = sent.anim.aiSeq;
              anim.flags = anim.flags | (sent.anim.flags & 4);
              sent.anim = anim;
              this.m_byEvent += 1;
              this.Send(anim);
            }
          }
        }
      }
    }
  }

  private static func EventIndex(what: CName) -> Int32 {
    if Equals(what, n"high") {
      return 0;
    }
    if Equals(what, n"upper") {
      return 1;
    }
    if Equals(what, n"stance") {
      return 2;
    }
    if Equals(what, n"weapon") {
      return 3;
    }
    if Equals(what, n"attach") {
      return 5;
    }
    return 4;
  }

  // Read on an event and not settled yet: Npcs.Share samples it every
  // round until it is, not on its turn only.
  public func Settling(npc: Uint32) -> Bool {
    return ArrayContains(this.m_settling, npc);
  }

  // One shared NPC, on its own turn of the share rounds (npcs::SampleDue:
  // every third round, each NPC on another; every round while it settles).
  // Its first time: everything, sent. On the full read (`full`, every 2 s,
  // npcs::kFullReadRounds), and once a moment after an event: everything,
  // sent when it differs from what was sent; a state, a weapon or a
  // workspot found there is one the events missed, and logged. In between:
  // only whom an NPC out of Relaxed is after.
  // `seated`: its seat is sent (Npcs.ShareSeat: NpcSeat, its vehicle shared).
  // `kept`: what Sample returned for it last (none: looked up, FindSent);
  // the caller keeps what it returns, so a round looks none up.
  public func Sample(npc: ref<ScriptedPuppet>, id: Uint32, you: Uint32, seated: Bool, full: Bool, kept: ref<TandemNpcAnimSent>) -> ref<TandemNpcAnimSent> {
    let sent = TandemNpcAnims.Live(id, kept) ? kept : this.FindSent(id);
    if !IsDefined(sent) {
      sent = new TandemNpcAnimSent();
      sent.npc = id;
      sent.entity = npc.GetEntityID();
      sent.anim = this.StateOf(npc, id, you);
      ArrayPush(this.m_sent, sent);
      this.m_first += 1;
      this.Send(sent.anim);
      this.NoteUnread(npc, sent, seated);
      return sent;
    }
    this.Resample(npc, id, you, seated, full, sent);
    return sent;
  }

  // A record kept for NPC `id` that is still in the owner's list.
  public static func Live(id: Uint32, kept: ref<TandemNpcAnimSent>) -> Bool {
    return IsDefined(kept) && !kept.dropped && kept.npc == id;
  }

  // Sample's read of one it sent before.
  private func Resample(npc: ref<ScriptedPuppet>, id: Uint32, you: Uint32, seated: Bool, full: Bool, sent: ref<TandemNpcAnimSent>) -> Void {
    if full {
      this.NoteUnread(npc, sent, seated);
    }
    // A held item can leave the hand with no slot event (a ganger's Unity
    // at a street's edge, traffic-host 2026-12-21; a crowd's prop): read the
    // hand four times a second while it holds one, before the poll would
    // find it gone.
    if (sent.anim.flags & 1) != 0 && !TDBID.IsValid(TandemWeapons.Held(npc, t"AttachmentSlots.WeaponRight")) {
      let emptied = this.StateOf(npc, id, you);
      emptied.aiEvent = sent.anim.aiEvent;
      emptied.aiSeq = sent.anim.aiSeq;
      emptied.flags = emptied.flags | (sent.anim.flags & 4);
      TandemNative.LogDebug(s"npc anims: hand read: npc \(id)\(TandemNpcAnims.Diff(sent.anim, emptied, TandemNpcAnims.Changed(sent.anim, emptied)))");
      sent.anim = emptied;
      this.m_byHand += 1;
      this.Send(emptied);
      return;
    }
    let settling = sent.settleAt > 0.0;
    if full || (settling && this.m_now >= sent.settleAt) {
      sent.settleAt = 0.0;
      ArrayRemove(this.m_settling, id);
      let anim = this.StateOf(npc, id, you);
      let changed = TandemNpcAnims.Changed(sent.anim, anim);
      if changed == 0 {
        return;
      }
      // After an event the workspot's instance and the target may follow;
      // a state or the weapon never does: their events are the change.
      let missed = changed & (settling ? 15 : 31);
      if missed != 0 {
        this.m_missed += 1;
        // A crowd prop the engine takes from the hand with no slot event (a
        // protester's board or stone, dropped as the crowd panics: npc 379,
        // 2026-11-22) is the poll's by design, not a fallback; a weapon or a
        // state the events missed is. Told by the NPC's crowd record, not
        // the item's name (Items.crowd_*: empty without another mod).
        let prop = missed == 8 && npc.IsCrowd();
        // A workspot is the poll's by design too: entering one has no event,
        // and leaving one by an interruption (a fight, a door) raises none
        // (devices-door, 2026-11-22: npc 7's workspot -> 0); nor does the
        // item its animation puts in the hand or takes from it (recorder,
        // 2026-11-29: npc 8's pistol with its new workspot).
        let workspot = missed == 16 || missed == 24;
        // So is the stance of an NPC whose seat is sent (`seated`): its
        // proxies take the seat's (Apply: Vehicle; only VehicleWindow is the
        // owner's). It is read from the puppet's blackboard, which the
        // component writes on an attach from its own state, by no state
        // event: a shared car's riders the population pool attaches again
        // flicker Stand and Vehicle for a moment (pair-glass-far 2026-12-22:
        // npcs 271 and 272 of one car, 3 -> 5 -> 3 -> 5 within 2.4 s).
        let seat = missed == 4 && seated && sent.anim.stance != 6 && anim.stance != 6;
        if !prop && !workspot && !seat {
          TandemDegraded.Fallback("npc state polled", s"npc \(id)\(TandemNpcAnims.Diff(sent.anim, anim, missed))");
        }
        if (missed & 7) != 0 {
          this.m_missedStates += 1;
        }
        if this.m_missed <= 10 || this.m_missed % 25 == 0 {
          TandemNative.Log(s"npc anims: poll caught a change the events missed: npc \(id)\(TandemNpcAnims.Diff(sent.anim, anim, missed)) (\(this.m_missed) missed so far)");
        }
      } else if settling {
        this.m_settled += 1;
      } else {
        this.m_polled += 1;
      }
      anim.aiEvent = sent.anim.aiEvent;
      anim.aiSeq = sent.anim.aiSeq;
      anim.flags = anim.flags | (sent.anim.flags & 4);
      sent.anim = anim;
      this.Send(anim);
      return;
    }
    if sent.anim.highLevel != EnumInt(gamedataNPCHighLevelState.Relaxed) {
      let target = this.ThreatOf(npc, you);
      if target != sent.anim.target {
        sent.anim.target = target;
        this.m_byTarget += 1;
        this.Send(sent.anim);
      }
    }
  }

  // An NPC of ours sits, leans or smokes in a workspot we cannot read: its
  // proxies stand. A fallback, said each time it starts (the 2 s poll).
  // A vehicle's seat is a workspot too, whose instance holds no resource
  // (§13.134: a driver "in a workspot not sent", 2026-11-26): never read as
  // one, it is the seat path's (NpcSeat, Npcs.ShareSeat), sent once its
  // vehicle is shared (Traffic.reds) or is the one carrying our V. One
  // whose vehicle is not shared leaves the shared world with it 2 s after it
  // sat down (Npcs.reds RideOf); a quest NPC, a police unit, one in a fight,
  // down or taken over stays: unsent 3 s after it sat down, its proxies
  // stand where it sits: the fallback. A police car with its crew aboard
  // is shared wherever it is (traffic::UnitAboard): its units are seated.
  private func NoteUnread(npc: ref<ScriptedPuppet>, sent: ref<TandemNpcAnimSent>, seated: Bool) -> Void {
    let unread = false;
    let why = "";
    if VehicleComponent.IsMountedToVehicle(this.m_game, npc) {
      if sent.mountedAt <= 0.0 {
        sent.mountedAt = this.m_now;
      }
      unread = !seated && this.m_now - sent.mountedAt >= 3.0;
      why = "it sits in a vehicle not shared, its seat not sent";
    } else {
      sent.mountedAt = 0.0;
      unread = (sent.anim.flags & 2) == 0 && GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(npc);
      if unread {
        let spot = TandemActivity.Workspot(npc.GetEntityID());
        // Found (its resource read): not sent yet, the poll's next state
        // sends it (a driver getting out of its car entered one between two
        // samples: "x3 … not sent: found", traffic-host 2026-11-27).
        unread = spot.state != 1;
        why = s"it is in a workspot not sent: \(TandemNpcAnims.SpotStateName(spot.state))";
      }
    }
    if unread && !sent.unread {
      TandemDegraded.Fallback("workspot unread", s"npc \(sent.npc) (\(TandemNames.Of(npc.GetRecordID()))): \(why)");
    }
    sent.unread = unread;
  }

  // (test: `npc list`) what an NPC of ours is doing as its proxies are
  // told: `spot P` (its workspot's resource), `spot unread` (in one we
  // cannot read: not sent), `spot none`.
  public func ActivityOf(npc: ref<ScriptedPuppet>) -> String {
    if VehicleComponent.IsMountedToVehicle(this.m_game, npc) {
      return "spot seat";
    }
    if !GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(npc) {
      return "spot none";
    }
    let spot = TandemActivity.Workspot(npc.GetEntityID());
    return spot.state == 1 ? s"spot \(spot.path)" : "spot unread";
  }

  // (test: `npc list`) what a proxy plays (`spot P`, `spot entering`,
  // `spot none`) and what its owner said (`said P`, `said none`).
  public func ProxyActivity(npc: Uint32, body: ref<ScriptedPuppet>) -> String {
    let proxy = this.FindProxy(npc);
    let said = IsDefined(proxy) && (proxy.anim.flags & 2) != 0 ? s"\(proxy.anim.workspot)" : "none";
    let plays = "none";
    if IsDefined(proxy) && IsDefined(proxy.spot) && GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(body) {
      plays = proxy.spot.state == 1 ? "entering" : s"\(proxy.spot.path)";
    } else if IsDefined(proxy) && proxy.seated {
      plays = "seated";
    }
    let replays = IsDefined(proxy) && IsDefined(proxy.spot) ? proxy.spot.replays : 0;
    return s"spot \(plays) said \(said) replays \(replays)";
  }

  // Owner: an AI event the NPC's behaviour sent its own components (a
  // boss's: Bosses.reds), sent with its states at once, counted so each one
  // plays once on every proxy; a pulse (its behaviour repeats it:
  // bosses::PulseBook) flagged (proto::kNpcAnimAiPulse), so a proxy that
  // comes late does not play it. False: the NPC is not one we send.
  public func AiEvent(id: Uint32, name: CName, pulse: Bool) -> Bool {
    let sent = this.FindSent(id);
    if !IsDefined(sent) {
      return false;
    }
    let anim = sent.anim;
    anim.aiEvent = name;
    anim.aiSeq = anim.aiSeq >= 255 ? 1 : anim.aiSeq + 1;
    anim.flags = pulse ? anim.flags | 4 : anim.flags & ~4;
    sent.anim = anim;
    this.Send(anim);
    return true;
  }

  private func Send(anim: TandemNpcAnim) -> Void {
    TandemNative.SendNpcAnim(anim.npc, anim.highLevel, anim.upperBody, anim.stance, anim.flags, anim.weapon, anim.target, anim.workspot, anim.workspotEntry, anim.workspotAnim, anim.aiEvent, anim.aiSeq);
  }

  // What differs between two states of an NPC: 1 high, 2 upper, 4 stance,
  // 8 weapon, 16 workspot (those have events), 32 the workspot's entry,
  // 64 the target (those do not).
  public static func Changed(a: TandemNpcAnim, b: TandemNpcAnim) -> Int32 {
    let changed = 0;
    if a.highLevel != b.highLevel {
      changed += 1;
    }
    if a.upperBody != b.upperBody {
      changed += 2;
    }
    if a.stance != b.stance {
      changed += 4;
    }
    if NotEquals(a.weapon, b.weapon) || (a.flags & 1) != (b.flags & 1) {
      changed += 8;
    }
    if a.workspot != b.workspot || (a.flags & 2) != (b.flags & 2) {
      changed += 16;
    }
    if a.workspotEntry != b.workspotEntry {
      changed += 32;
    }
    if a.target != b.target {
      changed += 64;
    }
    return changed;
  }

  // The same in words, for the log: only what `which` (Changed's bits) names.
  public static func Diff(a: TandemNpcAnim, b: TandemNpcAnim, which: Int32) -> String {
    let words = "";
    if (which & 1) != 0 {
      words += s" high \(a.highLevel) -> \(b.highLevel)";
    }
    if (which & 2) != 0 {
      words += s" upper \(a.upperBody) -> \(b.upperBody)";
    }
    if (which & 4) != 0 {
      words += s" stance \(a.stance) -> \(b.stance)";
    }
    if (which & 8) != 0 {
      words += s" weapon \(TandemNames.Of(a.weapon)) -> \(TandemNames.Of(b.weapon))";
    }
    if (which & 16) != 0 {
      words += s" workspot \(a.workspot) -> \(b.workspot)";
    }
    if (which & 32) != 0 {
      words += s" entry \(a.workspotEntry) -> \(b.workspotEntry)";
    }
    if (which & 64) != 0 {
      words += s" target \(a.target) -> \(b.target)";
    }
    return words;
  }

  // A proxy taken out of its workspot by hand (Npcs.reds, a copy far from
  // its owner): its spot starts over, entered again only at the owner's next.
  // Its owner's NPC is carried up or down in its workspot (a lift): out of it
  // here until 3 s after the last of it.
  public func Rides(id: Uint32, now: Float) -> Void {
    let proxy = this.FindProxy(id);
    if IsDefined(proxy) {
      proxy.ridesTo = now + 3.0;
    }
  }

  // Its owner's NPC is in a workspot, by the owner's last word.
  public func OwnerInWorkspot(id: Uint32) -> Bool {
    for proxy in this.m_proxies {
      if proxy.npc == id {
        return (proxy.anim.flags & 2) != 0;
      }
    }
    return false;
  }

  // Its body was just seated (Npcs.reds): the stance is the seat's from now,
  // not from our next look at its mount (Apply gave it its owner's between).
  public func Sit(id: Uint32, body: ref<ScriptedPuppet>, now: Float) -> Void {
    let proxy = this.FindProxy(id);
    if IsDefined(proxy) {
      proxy.seated = true;
      proxy.seatCheckedAt = now;
    }
    let states = body.GetStatesComponent();
    if IsDefined(states) {
      states.TandemSit();
    }
  }

  // Its owner says it fights (gamedataNPCHighLevelState.Combat).
  public func Fights(id: Uint32) -> Bool {
    let proxy = this.FindProxy(id);
    return IsDefined(proxy) && proxy.anim.highLevel == 2;
  }

  public func Released(id: Uint32) -> Void {
    for proxy in this.m_proxies {
      if proxy.npc == id && IsDefined(proxy.spot) {
        proxy.spot.state = 0;
        proxy.spot.path = 0ul;
        proxy.spot.leftAt = 0.0;
      }
    }
  }

  // A proxy given a new body (Npcs.reds Rebody): the old body's workspot
  // and its hold go with it; the new one enters its owner's from the start.
  // The owner's last state is applied to it once it is ready (its stance,
  // weapon, look-at, hostility: the old body's went with it, and Apply runs
  // only on a change).
  public func NewBody(id: Uint32) -> Void {
    for proxy in this.m_proxies {
      if proxy.npc == id {
        if IsDefined(proxy.spot) {
          if proxy.spot.state != 0 {
            TandemNative.HoldPuppet(TandemNative.NpcPuppetId(id), false);
          }
          proxy.spot = new TandemSpot();
        }
        // (As Follow starts a proxy: a body standing relaxed, nobody targeted.)
        proxy.shown.highLevel = 5;
        proxy.shown.upperBody = 6;
        proxy.shown.stance = 3;
        proxy.shown.target = 0u;
        proxy.look = null;
        proxy.lookAt = 0u;
        proxy.seated = false;
        proxy.seatCheckedAt = 0.0;
        proxy.dirty = true;
      }
    }
  }

  public func Forget(id: Uint32) -> Void {
    ArrayRemove(this.m_settling, id);
    let kept: array<ref<TandemNpcAnimSent>>;
    for sent in this.m_sent {
      if sent.npc != id {
        ArrayPush(kept, sent);
      } else {
        sent.dropped = true;
      }
    }
    this.m_sent = kept;
  }

  private func StateOf(npc: ref<ScriptedPuppet>, id: Uint32, you: Uint32) -> TandemNpcAnim {
    // A native struct local is not cleared by the script VM: every field
    // read or sent is set here (flags is added to below; Changed compares
    // them all).
    let anim: TandemNpcAnim;
    anim.npc = id;
    anim.flags = 0;
    anim.target = 0u;
    anim.workspot = 0ul;
    anim.workspotEntry = 0;
    anim.workspotAnim = n"None";
    anim.aiEvent = n"None";
    anim.aiSeq = 0;
    anim.highLevel = EnumInt(npc.GetHighLevelStateFromBlackboard());
    anim.upperBody = EnumInt(npc.GetUpperBodyStateFromBlackboard());
    anim.stance = EnumInt(npc.GetStanceStateFromBlackboard());
    anim.weapon = TandemWeapons.Held(npc, t"AttachmentSlots.WeaponRight");
    if TDBID.IsValid(anim.weapon) {
      anim.flags += 1;
    }
    // Whom it is after: only once it is no longer relaxed (a relaxed NPC's
    // looks are its own small talk, not worth a message).
    if NotEquals(npc.GetHighLevelStateFromBlackboard(), gamedataNPCHighLevelState.Relaxed) {
      anim.target = this.ThreatOf(npc, you);
    }
    // The game's own instance map (TandemActivity.Workspot): Codeware's
    // GetWorkspotInstance hashes the key otherwise and found none of the
    // 48 NPCs in workspots at kabuki-market (npcs-anims-host, 2026-11-21).
    // A seat is the seat path's (NoteUnread), never a workspot to play.
    if !VehicleComponent.IsMountedToVehicle(this.m_game, npc) && GameInstance.GetWorkspotSystem(this.m_game).IsActorInWorkspot(npc) {
      let spot = TandemActivity.Workspot(npc.GetEntityID());
      if spot.state == 1 {
        anim.workspot = spot.path;
        anim.workspotEntry = spot.entry;
        anim.workspotAnim = IsNameValid(spot.idle) ? spot.idle : spot.anim;
        anim.flags += 2;
      } else {
        TandemNative.LogDebug(s"npc anims: \(TandemNative.EntityHex(npc.GetEntityID())) is in a workspot, not sent: \(TandemNpcAnims.SpotStateName(spot.state))");
      }
    }
    return anim;
  }

  public static func SpotStateName(state: Int32) -> String {
    if state == 1 {
      return "found";
    }
    if state == 2 {
      return "its instance holds no resource";
    }
    if state == 3 {
      return "its instance is not laid out as measured";
    }
    return "no instance";
  }

  // An NPC's top hostile threat, as TargetOf says it (0: none).
  private func ThreatOf(npc: ref<ScriptedPuppet>, you: Uint32) -> Uint32 {
    let tracker = npc.GetTargetTrackerComponent();
    let threat: TrackedLocation;
    if IsDefined(tracker) && tracker.GetTopHostileThreat(false, threat) {
      return this.TargetOf(threat.entity as GameObject, you);
    }
    return 0u;
  }

  // A player id (us or a puppet), 0x10000 + a shared NPC's id, or 0.
  private func TargetOf(target: ref<GameObject>, you: Uint32) -> Uint32 {
    if !IsDefined(target) {
      return 0u;
    }
    if target.IsPlayer() {
      return you;
    }
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    let player = IsDefined(system) ? system.PlayerOfPuppet(target.GetEntityID()) : 0u;
    if player != 0u {
      return player;
    }
    let npc = IsDefined(this.m_npcs) ? this.m_npcs.NpcOf(target.GetEntityID()) : 0u;
    return npc != 0u ? TandemNative.NpcPuppetId(npc) : 0u;
  }

  // Host: a shot of one of our shared NPCs (AIWeapon.Fire).
  public static func Shot(owner: ref<GameObject>, effect: Int32, at: Vector4) -> Void {
    let system = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"TandemSystem") as TandemSystem;
    let npc = IsDefined(system) ? system.SharedNpcOf(owner.GetEntityID()) : 0u;
    if npc != 0u {
      TandemNative.SendNpcShot(npc, effect, at);
    }
  }

  private func FindSent(id: Uint32) -> ref<TandemNpcAnimSent> {
    for sent in this.m_sent {
      if sent.npc == id {
        return sent;
      }
    }
    return null;
  }

  private func FindSentOf(entity: EntityID) -> ref<TandemNpcAnimSent> {
    for sent in this.m_sent {
      if sent.entity == entity {
        return sent;
      }
    }
    return null;
  }

  // (test) Host: someone sitting, leaning or smoking to share. The nearest
  // NPC playing a workspot within `range` m of V; when it is beyond the
  // sharing range, V is moved to 40 m of it, on V's side (where V stood is
  // street, where the NPC sits may not be). False: nobody in a workspot.
  public func Seek(range: Float) -> Bool {
    let player = GetPlayer(this.m_game);
    if !IsDefined(player) {
      return false;
    }
    let workspots = GameInstance.GetWorkspotSystem(this.m_game);
    let from = player.GetWorldPosition();
    let best: ref<NPCPuppet>;
    let bestDistance = range + 1.0;
    let seen = 0;
    for npc in player.GetNPCsAroundObject(range) {
      if !npc.IsDead() && workspots.IsActorInWorkspot(npc) {
        seen += 1;
        let distance = Vector4.Distance(npc.GetWorldPosition(), from);
        if distance < bestDistance {
          bestDistance = distance;
          best = npc;
        }
      }
    }
    if !IsDefined(best) {
      TandemNative.Log(s"npc seek: nobody in a workspot within \(range) m");
      return false;
    }
    let at = best.GetWorldPosition();
    let moved = bestDistance > 50.0;
    if moved {
      let keep = 40.0 / bestDistance;
      let to = Vector4(at.X + (from.X - at.X) * keep, at.Y + (from.Y - at.Y) * keep, at.Z + (from.Z - at.Z) * keep, 1.0);
      TandemTravel.ExpectMove(this.m_game, to);
      GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, to, TandemYawAngles(player.GetWorldYaw()));
      TandemLanding.Guard(this.m_game, to, "a test's npc seek", true, 0u);
    }
    TandemNative.Log(s"npc seek: \(seen) in a workspot, the nearest \(TandemNames.Of(best.GetRecordID())) \(bestDistance) m away\(moved ? ", V moved to 40 m of it" : "")");
    // What the host sends of it: the workspot read as StateOf reads it.
    let spot = TandemActivity.Workspot(best.GetEntityID());
    TandemNative.Log(s"npc seek: its workspot: \(TandemNpcAnims.SpotStateName(spot.state)), resource \(spot.path), entry \(spot.entry), anim \(NameToString(IsNameValid(spot.idle) ? spot.idle : spot.anim))");
    return true;
  }

  // ---- guest ----

  // Each frame: the host's new states and shots, onto the proxies that are
  // ready (brain off, controller on); the others keep theirs for later.
  public func Follow(now: Float, you: Uint32) -> Void {
    this.m_you = you;
    for anim in TandemNative.TakeNpcAnims() {
      let proxy = this.FindProxy(anim.npc);
      if !IsDefined(proxy) {
        proxy = new TandemNpcAnimProxy();
        proxy.npc = anim.npc;
        proxy.shown.highLevel = 5;
        proxy.shown.upperBody = 6;
        proxy.shown.stance = 3;
        ArrayPush(this.m_proxies, proxy);
      }
      // A new count is one more AI event (Cerberus's eye flares and scan
      // stop come three in a tick): kept for Apply, which plays each. A
      // proxy not ready yet keeps the latest 32 (the body plays the latest
      // state; older ones were before it was there). A proxy's first word
      // (one that comes late) plays the owner's last event only when it is
      // no pulse: a state (blades out), not an eye flare its behaviour
      // repeats (bosses::PlaysAiEvent).
      if anim.aiSeq != 0 && anim.aiSeq != proxy.anim.aiSeq && IsNameValid(anim.aiEvent) && TandemBossRules.PlaysAiEvent(proxy.anim.aiSeq == 0, (anim.flags & 4) != 0) {
        if ArraySize(proxy.aiEvents) >= 32 {
          ArrayErase(proxy.aiEvents, 0);
          ArrayErase(proxy.aiSeqs, 0);
        }
        ArrayPush(proxy.aiEvents, anim.aiEvent);
        ArrayPush(proxy.aiSeqs, anim.aiSeq);
      }
      proxy.anim = anim;
      proxy.dirty = true;
    }
    for shot in TandemNative.TakeNpcShots() {
      let body = this.Body(shot.npc);
      if IsDefined(body) {
        this.Arm(body, this.FindProxy(shot.npc));
        TandemWeapons.Fire(body, false, shot.effect);
        this.m_shots += 1;
        // Where the host's shot went: its bullet, drawn (tracer, impact,
        // decal), deciding nothing here (Presence.reds).
        let presence = TandemPresenceSync.Of(body.GetGame());
        let weapon = TandemPresenceSync.WeaponOf(body, false);
        if IsDefined(presence) && IsDefined(weapon) && weapon.IsAttached() && (shot.effect == 15 || shot.effect == 16 || shot.effect == 17) {
          if presence.Bullet(body, weapon, Vector4(shot.x, shot.y, shot.z, 1.0), now) {
            this.m_bullets += 1;
            if this.m_bullets == 1 || this.m_bullets % 50 == 0 {
              TandemNative.Log(s"bullet: npc \(shot.npc)'s shot \(this.m_bullets) drawn from its proxy's weapon to (\(shot.x) \(shot.y) \(shot.z))");
            }
          }
        }
      }
    }
    for proxy in this.m_proxies {
      // Nothing to do for this one this tick: no body looked up (each
      // lookup walks every proxy; 160 of them made the guest's NPC section
      // 3 ms a tick at kabuki-market, 2026-11-23).
      let seatDue = now - proxy.seatCheckedAt >= 0.5 || now < proxy.seatCheckedAt;
      let body: ref<ScriptedPuppet>;
      if (proxy.dirty || seatDue || this.SpotDue(proxy, now)) && IsDefined(this.m_npcs) {
        proxy.place = this.m_npcs.ProxyPlace(proxy.npc, proxy.place);
        body = this.m_npcs.ReadyProxyAt(proxy.place);
      }
      if IsDefined(body) {
        // Seated or not: twice a second (a mount changes rarely).
        if seatDue {
          proxy.seatCheckedAt = now;
          let seated = VehicleComponent.IsMountedToVehicle(this.m_game, body);
          if NotEquals(seated, proxy.seated) {
            proxy.seated = seated;
            proxy.dirty = true;
          }
        }
        if proxy.dirty {
          proxy.dirty = false;
          this.Apply(body, proxy);
        }
        this.Workspot(body, proxy, now);
      }
    }
  }

  // Whether its workspot has something to do this tick: get in or out, a
  // new entry, its keep-alive jump or its twice-a-second check.
  private func SpotDue(proxy: ref<TandemNpcAnimProxy>, now: Float) -> Bool {
    let spot = proxy.spot;
    // (On a lift with its owner, Rides: played where the lift stood, its
    // workspot kept it on the floor it left.)
    let want = (proxy.anim.flags & 2) != 0 && this.m_now >= proxy.ridesTo ? proxy.anim.workspot : 0ul;
    if !IsDefined(spot) {
      return want != 0ul;
    }
    if spot.state == 0 {
      return want != 0ul && want != spot.path || spot.leftAt > 0.0;
    }
    if spot.state != 2 || proxy.seated || want != spot.path || proxy.anim.workspotEntry != spot.entry {
      return true;
    }
    return now - spot.checkedAt >= 0.5 || now - spot.jumpedAt >= spot.Period() || now < spot.checkedAt;
  }

  // The proxy is gone or dead: nothing more to follow.
  public func Drop(npc: Uint32) -> Void {
    let kept: array<ref<TandemNpcAnimProxy>>;
    for proxy in this.m_proxies {
      if proxy.npc != npc {
        ArrayPush(kept, proxy);
      }
    }
    this.m_proxies = kept;
  }

  private func Body(npc: Uint32) -> ref<ScriptedPuppet> {
    return IsDefined(this.m_npcs) ? this.m_npcs.ReadyProxy(npc) : null;
  }

  private func Apply(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>) -> Void {
    let anim = proxy.anim;
    let before = proxy.shown;
    let states = body.GetStatesComponent();
    // Seated, the stance is the seat's (the game's own for an NPC in a
    // vehicle, what its AI sets when it mounts): a crowd driver's owner says
    // Stand, and the proxy stood upright through its seat.
    let stance = IntEnum<gamedataNPCStanceState>(anim.stance);
    if proxy.seated && NotEquals(stance, gamedataNPCStanceState.VehicleWindow) {
      stance = gamedataNPCStanceState.Vehicle;
    }
    if IsDefined(states) {
      states.TandemFollow(IntEnum<gamedataNPCHighLevelState>(anim.highLevel), IntEnum<gamedataNPCUpperBodyState>(anim.upperBody), stance);
    }
    // The weapon first: an aim or a shot needs it in the hand.
    this.Arm(body, proxy);
    // Reloads: the weapon's reload sounds (the graph plays the hands).
    if anim.upperBody == 8 && before.upperBody != 8 {
      TandemWeapons.Fire(body, false, 5);
    } else if anim.upperBody != 8 && before.upperBody == 8 {
      TandemWeapons.Fire(body, false, 11);
    }
    if anim.target != proxy.lookAt {
      this.LookAt(body, proxy, anim.target);
    }
    // Its owner's behaviour sent its components AI events (a boss's: Oda's
    // blades, Kurt's knife, Cerberus's scans and eye flares): each, in order,
    // to the proxy's own components, which play them as the owner's did
    // (bosses.md).
    let i = 0;
    while i < ArraySize(proxy.aiEvents) {
      let event = new AIEvent();
      event.name = proxy.aiEvents[i];
      body.QueueEvent(event);
      TandemNative.Log(s"bosses: proxy \(proxy.npc) hears its owner's AI event \(NameToString(proxy.aiEvents[i])) (\(proxy.aiSeqs[i]))");
      i += 1;
    }
    ArrayClear(proxy.aiEvents);
    ArrayClear(proxy.aiSeqs);
    // The host's NPC fights our V (its combat target is our V's puppet
    // there): its proxy is hostile to our V here too, as an NPC that
    // targets V in combat is (its marks, the crosshair). A shot does this
    // in Shots.reds; a melee fighter's swing never did (pair-combat-target:
    // knife hooligans neutral to the V they stabbed, 2026-11-28).
    if anim.highLevel == 2 && (anim.target != before.target || anim.highLevel != before.highLevel) {
      this.HostileIfTargetsUs(body, anim.target);
    }
    proxy.shown = anim;
    this.m_applied += 1;
    if !proxy.applied {
      proxy.applied = true;
      TandemNative.LogDebug(s"npc anims: proxy \(proxy.npc) follows (high \(anim.highLevel), upper \(anim.upperBody), stance \(anim.stance), weapon \(TandemNames.Of(anim.weapon)), workspot \(anim.workspot))");
    }
  }

  // The host's right-hand item on the proxy (none: put away).
  private func Arm(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>) -> Void {
    if !IsDefined(proxy) {
      return;
    }
    // The host's scene put something in its hands (Scenes.reds): left there.
    if TandemStory.SceneHolds(proxy.npc, 0u) {
      return;
    }
    let want = proxy.anim.weapon;
    let have = TandemWeapons.Held(body, t"AttachmentSlots.WeaponRight");
    if NotEquals(want, have) {
      // As a puppet's at each change (System.reds Rearm): Hold gives a new
      // item, and an owner that draws and puts away for long left one each.
      let left = TandemWeapons.Held(body, t"AttachmentSlots.WeaponLeft");
      proxy.putAway = TandemWeapons.Shed(body, proxy.putAway, want, left, true);
      TandemWeapons.Hold(body, t"AttachmentSlots.WeaponRight", want);
    }
  }

  // Head and chest towards whom the host's NPC is after, as the game's own
  // reactions turn an NPC to look (ReactionComponent, final.reds:147434).
  private func LookAt(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>, target: Uint32) -> Void {
    if IsDefined(proxy.look) {
      LookAtRemoveEvent.QueueRemoveLookatEvent(body, proxy.look);
      proxy.look = null;
    }
    proxy.lookAt = target;
    let entity = this.TargetEntity(target);
    if !IsDefined(entity) {
      return;
    }
    let look = new LookAtAddEvent();
    look.SetEntityTarget(entity, n"pla_default_tgt", Vector4.EmptyVector());
    look.SetStyle(animLookAtStyle.Normal);
    look.request.limits.softLimitDegrees = 360.0;
    look.request.limits.hardLimitDegrees = 270.0;
    look.request.limits.backLimitDegrees = 210.0;
    look.request.limits.hardLimitDistance = 100.0;
    look.request.calculatePositionInParentSpace = true;
    look.bodyPart = n"Eyes";
    let parts: array<LookAtPartRequest>;
    let part: LookAtPartRequest;
    part.partName = n"Head";
    part.weight = 0.1;
    part.suppress = 1.0;
    part.mode = 0;
    ArrayPush(parts, part);
    part.partName = n"Chest";
    part.weight = 2.0;
    part.suppress = 0.0;
    part.mode = 0;
    ArrayPush(parts, part);
    look.SetAdditionalPartsArray(parts);
    body.QueueEvent(look);
    proxy.look = look;
  }

  private func HostileIfTargetsUs(body: ref<ScriptedPuppet>, target: Uint32) -> Void {
    let player = GetPlayer(body.GetGame());
    let entity = this.TargetEntity(target);
    if !IsDefined(player) || !IsDefined(entity) || entity != player {
      return;
    }
    let agent = body.GetAttitudeAgent();
    let ours = player.GetAttitudeAgent();
    if IsDefined(agent) && IsDefined(ours) && NotEquals(agent.GetAttitudeTowards(ours), EAIAttitude.AIA_Hostile) {
      agent.SetAttitudeTowards(ours, EAIAttitude.AIA_Hostile);
      TandemNative.LogDebug(s"npc anims: proxy \(EntityID.ToDebugStringDecimal(body.GetEntityID())) fights our V on its owner's game: hostile to our V here too");
    }
  }

  private func TargetEntity(target: Uint32) -> ref<GameObject> {
    if target == 0u {
      return null;
    }
    if target >= TandemNative.NpcPuppetId(0u) {
      return this.Body(target - TandemNative.NpcPuppetId(0u));
    }
    if target == this.m_you {
      return GetPlayer(this.m_game);
    }
    return TandemNpcs.PuppetOf(this.m_game, target);
  }

  // The host's workspot on the proxy (TandemSpot).
  private func Workspot(body: ref<ScriptedPuppet>, proxy: ref<TandemNpcAnimProxy>, now: Float) -> Void {
    if !IsDefined(proxy.spot) {
      proxy.spot = new TandemSpot();
    }
    // Seated: the seat is its place. The owner's driver sits in its own
    // car's seat workspot; played here it took the proxy off its seat.
    if proxy.seated {
      if proxy.spot.Playing() {
        proxy.spot.Stop(this.m_game, body);
      }
      return;
    }
    // (On a lift with its owner, Rides: played where the lift stood, its
    // workspot kept it on the floor it left.)
    let want = (proxy.anim.flags & 2) != 0 && this.m_now >= proxy.ridesTo ? proxy.anim.workspot : 0ul;
    proxy.spot.Step(this.m_game, body, TandemNative.NpcPuppetId(proxy.npc), want, proxy.anim.workspotEntry, now, s"npc anims: proxy \(proxy.npc)");
  }

  private func FindProxy(npc: Uint32) -> ref<TandemNpcAnimProxy> {
    for proxy in this.m_proxies {
      if proxy.npc == npc {
        return proxy;
      }
    }
    return null;
  }
}
