// A remote V trespassing in a security area of ours (docs/architecture/police.md,
// "Security areas"). Vanilla already counts any NPC-like body inside an area
// (SecurityArea.OnAreaEnter: a ScriptedPuppet not of the crowd goes into the
// area's m_usersInPerimeter), so a guard that sees a puppet there treats it
// as a trespasser (SecuritySystemControllerPS.ShouldReactToTarget,
// IsTargetTresspassingMyZone). What it gives "the player" alone is the
// crossing itself: SecurityAreaControllerPS.ProcessOnEnterRequest tells the
// security system only of a player-controlled body, the system assesses its
// agents and passes the crossing on only for IsPlayer
// (OnSecurityAreaCrossingPerimeter), and a guard that already sees the
// trespasser raises the alarm only for IsPlayer
// (ReactionManagerComponent.OnSecurityAreaCrossingPerimeter). Here the same
// three for a remote V's puppet, on the game that runs the area
// (TandemArea.OwnsAround) and so its guards: a security system's state
// (alarm, blacklist) has that one owner, as its NPCs. The trespasser's own
// game runs vanilla for its own V (its zone on the HUD, its prevention
// system's restricted area); its NPCs there are proxies and react to nothing.

// The hooks below run where the persistent states and the NPCs' components
// do (job threads): they only read and queue (TandemPointKind.Trespass,
// TrespassSeen); the tick acts.

// Our own V's crossings too (2 left, 3 entered): which areas it stands in,
// for the debug log of whether each counts the puppets beside it (Verdicts).
// job thread safe: it reads (TandemCombat.PuppetPlayer, IsPlayer, the PS's own id) and queues
@wrapMethod(SecurityAreaControllerPS)
public final func AreaEntered(evt: ref<AreaEnteredEvent>) -> Void {
  wrappedMethod(evt);
  if TandemNative.IsStarted() {
    let body = EntityGameInterface.GetEntity(evt.activator) as GameObject;
    if IsDefined(body) && TandemCombat.PuppetPlayer(body.GetGame(), body) != 0u {
      TandemStreaming.QueuePoint(TandemPointKind.Trespass(), this.GetMyEntityID(), body.GetEntityID(), n"", Vector4(0.0, 0.0, 0.0, 0.0), 1);
    } else if IsDefined(body) && body.IsPlayer() {
      TandemStreaming.QueuePoint(TandemPointKind.Trespass(), this.GetMyEntityID(), body.GetEntityID(), n"", Vector4(0.0, 0.0, 0.0, 0.0), 3);
    }
  }
}

// job thread safe: it reads and queues, as AreaEntered
@wrapMethod(SecurityAreaControllerPS)
public final func AreaExited(obj: ref<GameObject>) -> Void {
  wrappedMethod(obj);
  if TandemNative.IsStarted() && IsDefined(obj) && TandemCombat.PuppetPlayer(obj.GetGame(), obj) != 0u {
    TandemStreaming.QueuePoint(TandemPointKind.Trespass(), this.GetMyEntityID(), obj.GetEntityID(), n"", Vector4(0.0, 0.0, 0.0, 0.0), 0);
  } else if TandemNative.IsStarted() && IsDefined(obj) && obj.IsPlayer() {
    TandemStreaming.QueuePoint(TandemPointKind.Trespass(), this.GetMyEntityID(), obj.GetEntityID(), n"", Vector4(0.0, 0.0, 0.0, 0.0), 2);
  }
}

// A guard that sees the puppet cross raises the alarm, as it does for the
// player (TriggerSecuritySystemNotification, DEFAULT), on the tick.
// job thread safe: it reads (the guard's own detection of the puppet) and queues
@wrapMethod(ReactionManagerComponent)
protected cb func OnSecurityAreaCrossingPerimeter(evt: ref<SecurityAreaCrossingPerimeter>) -> Bool {
  let result = wrappedMethod(evt);
  let owner = this.GetOwner();
  let target = evt.GetWhoBreached();
  if TandemNative.IsStarted() && this.IsEnabled() && IsDefined(owner) && IsDefined(target) && evt.GetEnteredState() && TandemCombat.PuppetPlayer(owner.GetGame(), target) != 0u && this.IsTargetDetected(target) {
    TandemStreaming.QueuePoint(TandemPointKind.TrespassSeen(), owner.GetEntityID(), target.GetEntityID(), n"", target.GetWorldPosition(), 0);
  }
  return result;
}

// A remote V's puppet crossed this area's edge: told to the security
// system as vanilla tells it of the player (NotifySystemAboutCrossingPerimeter:
// the area's slaves and the system hear the crossing, unless the puppet is
// authorized), and the parts the system gives the player alone done for it
// (TandemPuppetCrossed). False when nothing was said.
@addMethod(SecurityAreaControllerPS)
public final func TandemPuppetCrossed(puppet: ref<GameObject>, entering: Bool) -> Bool {
  let system = this.GetSecuritySystem();
  if !this.IsActive() || Equals(this.m_securityAreaType, ESecurityAreaType.DISABLED) || !IsDefined(system) {
    return false;
  }
  if system.IsUserAuthorized(puppet.GetEntityID(), this.GetSecurityAccessLevel()) {
    return false;
  }
  let crossing = this.ActionSecurityAreaCrossingPerimeter(puppet, entering);
  this.SendActionToAllSlaves(crossing);
  this.NotifySecuritySystem(crossing);
  system.TandemPuppetCrossed(crossing);
  return true;
}

@addMethod(SecurityAreaControllerPS)
public final func TandemAreaType() -> ESecurityAreaType {
  return this.m_securityAreaType;
}

// What OnSecurityAreaCrossingPerimeter does for the player and not for a
// puppet: that area's agents assess the trespasser, and every agent hears
// the crossing (its guards' ReactionManagerComponent, above). Not the
// prevention system's restricted area nor the HUD's zone: those are the
// trespasser's own game's, for its own V.
@addMethod(SecuritySystemControllerPS)
public final func TandemPuppetCrossed(crossing: ref<SecurityAreaCrossingPerimeter>) -> Void {
  if this.IsDisabled() {
    return;
  }
  let data = crossing.GetSecurityAreaData();
  let areas: array<ref<SecurityAreaControllerPS>>;
  ArrayPush(areas, data.securityArea);
  this.RequestTargetsAssessment(this.m_agentsRegistry.GetAgents(areas), crossing.GetWhoBreached());
  this.PropagateEventToAgents(crossing);
}

public class TandemTrespass {
  // The security areas our V stands in (its own crossings), and for each
  // remote V's puppet whether that area counts it (its m_usersInPerimeter:
  // its trigger's verdict), said when it changes.
  private let m_areas: array<EntityID>;
  private let m_verdictAreas: array<EntityID>;
  private let m_verdictPlayers: array<Uint32>;
  private let m_verdicts: array<Bool>;
  private let m_checkedAt: Float;

  // Game thread, each tick: the crossings and the guards that saw them.
  public func Tick(game: GameInstance, system: ref<TandemSystem>, now: Float) -> Void {
    for crossed in TandemStreaming.TakePoints(TandemPointKind.Trespass()) {
      if crossed.value >= 2 {
        this.OursCrossed(game, crossed);
      } else {
        TandemTrespass.Crossed(game, system, crossed);
      }
    }
    for seen in TandemStreaming.TakePoints(TandemPointKind.TrespassSeen()) {
      TandemTrespass.Seen(game, system, seen);
    }
    if ArraySize(this.m_areas) > 0 && now - this.m_checkedAt >= 2.0 {
      this.m_checkedAt = now;
      this.Verdicts(game, system);
    }
  }

  // Our V crossed an area's edge (the scenario reads whether its spot is in
  // one at all: an area of a quest's sector exists only while that quest
  // has it streamed).
  private func OursCrossed(game: GameInstance, crossed: TandemStreamedPoint) -> Void {
    let entering = crossed.value == 3;
    let at = ArrayFindFirst(this.m_areas, crossed.entity);
    if entering && at < 0 {
      ArrayPush(this.m_areas, crossed.entity);
    } else if !entering && at >= 0 {
      ArrayErase(this.m_areas, at);
    }
    let area = GameInstance.FindEntityByID(game, crossed.entity) as SecurityArea;
    let ps = IsDefined(area) ? area.GetDevicePS() as SecurityAreaControllerPS : null;
    let kind = IsDefined(ps) ? EnumInt(ps.TandemAreaType()) : -1;
    TandemNative.LogDebug(s"trespass: our V \(entering ? "entered" : "left") security area \(EntityID.ToDebugString(crossed.entity)) (type \(kind))");
  }

  // Whether each area our V stands in counts each remote V's puppet: a
  // puppet beside our V that no area counts was never seen by its trigger
  // (AreaEntered never came for it), the reason no crossing is told.
  private func Verdicts(game: GameInstance, system: ref<TandemSystem>) -> Void {
    let players = system.PuppetPlayers();
    for id in this.m_areas {
      let area = GameInstance.FindEntityByID(game, id) as SecurityArea;
      let ps = IsDefined(area) ? area.GetDevicePS() as SecurityAreaControllerPS : null;
      if IsDefined(ps) {
        for player in players {
          let puppet = system.PuppetOf(player);
          if IsDefined(puppet) {
            this.Verdict(id, player, ps.IsUserInside(puppet.GetEntityID()), Vector4.Distance(puppet.GetWorldPosition(), area.GetWorldPosition()));
          }
        }
      }
    }
  }

  private func Verdict(area: EntityID, player: Uint32, inside: Bool, metres: Float) -> Void {
    let i = 0;
    while i < ArraySize(this.m_verdicts) {
      if this.m_verdictPlayers[i] == player && Equals(this.m_verdictAreas[i], area) {
        if Equals(this.m_verdicts[i], inside) {
          return;
        }
        this.m_verdicts[i] = inside;
        TandemNative.LogDebug(s"trespass: security area \(EntityID.ToDebugString(area)) counts player \(player)'s puppet: \(inside ? "inside" : "not inside") (\(metres) m from the area's origin)");
        return;
      }
      i += 1;
    }
    ArrayPush(this.m_verdictAreas, area);
    ArrayPush(this.m_verdictPlayers, player);
    ArrayPush(this.m_verdicts, inside);
    TandemNative.LogDebug(s"trespass: security area \(EntityID.ToDebugString(area)) counts player \(player)'s puppet: \(inside ? "inside" : "not inside") (\(metres) m from the area's origin)");
  }

  private static func Crossed(game: GameInstance, system: ref<TandemSystem>, crossed: TandemStreamedPoint) -> Void {
    let puppet = GameInstance.FindEntityByID(game, crossed.other) as GameObject;
    let player = system.PlayerOfPuppet(crossed.other);
    let area = GameInstance.FindEntityByID(game, crossed.entity) as SecurityArea;
    if player == 0u || !IsDefined(puppet) || !IsDefined(area) {
      TandemNative.LogDebug(s"trespass: a crossing of security area \(EntityID.ToDebugString(crossed.entity)) dropped: player \(player), its puppet \(IsDefined(puppet) ? "here" : "gone"), the area \(IsDefined(area) ? "here" : "gone")");
      return;
    }
    if !TandemArea.OwnsAround(player) {
      TandemNative.LogDebug(s"trespass: player \(player) crossed security area \(EntityID.ToDebugString(crossed.entity)): the area's game is not ours");
      return;
    }
    let ps = area.GetDevicePS() as SecurityAreaControllerPS;
    let entering = crossed.value == 1;
    if !IsDefined(ps) {
      TandemNative.LogDebug(s"trespass: player \(player) crossed security area \(EntityID.ToDebugString(crossed.entity)): the area has no persistent state");
      return;
    }
    let told = ps.TandemPuppetCrossed(puppet, entering);
    TandemNative.Log(s"trespass: player \(player) \(entering ? "entered" : "left") security area \(EntityID.ToDebugString(crossed.entity)) (type \(EnumInt(ps.TandemAreaType()))): \(told ? "its security system told" : "nothing to tell (authorized, or the area off)")");
  }

  private static func Seen(game: GameInstance, system: ref<TandemSystem>, seen: TandemStreamedPoint) -> Void {
    let guard = GameInstance.FindEntityByID(game, seen.entity) as ScriptedPuppet;
    let puppet = GameInstance.FindEntityByID(game, seen.other) as GameObject;
    let player = system.PlayerOfPuppet(seen.other);
    if player == 0u || !IsDefined(guard) || !IsDefined(puppet) || guard.IsDead() || !TandemArea.OwnsAround(player) {
      return;
    }
    guard.TriggerSecuritySystemNotification(Vector4(seen.x, seen.y, seen.z, 1.0), puppet, ESecurityNotificationType.DEFAULT);
    TandemNative.Log(s"trespass: \(TandemNames.Of(guard.GetRecordID())) saw player \(player) cross into its area: the security system told");
  }
}
