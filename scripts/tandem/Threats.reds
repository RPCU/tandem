// Whom an NPC attacks: a guest's V is a player to it (docs/architecture/npcs.md,
// "Whom NPCs attack"; engine-knowledge §13.123). Vanilla weighs each hostile
// threat of an NPC in AIActionTarget, and only the engine's player-controlled
// flag makes it a player's weight: 1.0 instead of an NPC's 0.01
// (RegularThreatCalculation), 2.0 (BossThreatCalculation), and only then does
// a BlockTargetingPlayer status effect (a quest's "do not target the player")
// take it off the list (UpdateThreatsValue, SetTopThreatToCombatTarget). A
// remote player's puppet has the flag off, so the NPCs of the game that runs
// them weighed it as one of theirs and picked our V, or anyone, first.
//
// Here a puppet is weighed as a player wherever an NPC's threats are weighed:
// the same base value and the same terms after it, and the same block. The
// game that runs an NPC weighs its threats (the host, or a guest that owns
// it under regions): a proxy's brain is off, so nothing here runs for it,
// and the proxy tag is checked as well. MadnessThreatCalculation has no
// player term: a mad NPC weighs everyone alike.
//
// Every wrap here runs on the AI's job threads: it reads, calls the wrapped
// method and changes only its own out value or, as the wrapped method does,
// the NPC's own target tracker. A puppet is known by its spawn tag
// (Codeware's DynamicEntitySystem reads its tags under a lock), never by
// TandemSystem's puppet list, which the game thread changes.

public abstract class TandemThreats {
  // A remote player's puppet in our world (Body.reds spawns them tagged).
  public static func IsPuppet(object: wref<GameObject>) -> Bool {
    if !IsDefined(object) {
      return false;
    }
    let id = object.GetEntityID();
    return EntityID.IsDynamic(id) && GameInstance.GetDynamicEntitySystem().IsTagged(id, n"Tandem.Puppet");
  }

  // The NPC weighs this threat as a player though the engine's flag says
  // not: a puppet, in a session, for an NPC our game runs. Off while the
  // test command says "npc threats npc" (vanilla's weights, to compare).
  public static func AsPlayer(owner: wref<GameObject>, threat: wref<GameObject>) -> Bool {
    if !TandemNative.IsStarted() || !IsDefined(owner) || !IsDefined(threat) || threat.IsPlayerControlled() {
      return false;
    }
    if !TandemThreats.IsPuppet(threat) || GameInstance.GetDynamicEntitySystem().IsTagged(owner.GetEntityID(), n"Tandem.Proxy") {
      return false;
    }
    let system = GameInstance.GetScriptableSystemsContainer(owner.GetGame()).Get(n"TandemSystem") as TandemSystem;
    return !IsDefined(system) || !system.ThreatsAsNpcs();
  }

  // BlockTargetingPlayer as vanilla reads it, on the threat or on the NPC,
  // and on our V: a quest that spares the player on this game spares every
  // V (the puppet never gets the quest's status effects).
  public static func Blocked(owner: wref<GameObject>, threat: wref<GameObject>) -> Bool {
    let game = owner.GetGame();
    return StatusEffectSystem.ObjectHasStatusEffectOfType(threat, gamedataStatusEffectType.BlockTargetingPlayer)
      || StatusEffectSystem.ObjectHasStatusEffectOfType(owner, gamedataStatusEffectType.BlockTargetingPlayer)
      || StatusEffectSystem.ObjectHasStatusEffectOfType(GetPlayer(game), gamedataStatusEffectType.BlockTargetingPlayer);
  }

  // Every second (Stealth.reds KeepSeen): the puppet wears the player mark
  // (BaseStatusEffect.TandemPlayerPuppet, tweaks/tandem/threats.tweak), which
  // the AI's "the combat target is the player" reads as the player
  // (Condition.TandemTargetIsPlayer): the shooting pause, catch-up
  // accuracy, hacks, grenades (research §13.208). Off while the test
  // command weighs puppets as NPCs (vanilla's answers, to compare).
  public static func KeepPlayerMark(system: ref<TandemSystem>, p: Uint32, puppet: ref<GameObject>) -> Void {
    let mark = t"BaseStatusEffect.TandemPlayerPuppet";
    let wears = StatusEffectSystem.ObjectHasStatusEffect(puppet, mark);
    let wanted = !system.ThreatsAsNpcs();
    if wanted && !wears {
      StatusEffectHelper.ApplyStatusEffect(puppet, mark);
      TandemNative.Log(s"threats: player \(p)'s puppet \(EntityID.ToDebugStringDecimal(puppet.GetEntityID())) marked as a player for the NPCs' conditions");
    } else if !wanted && wears {
      StatusEffectHelper.RemoveStatusEffect(puppet, mark);
      TandemNative.Log(s"threats: player \(p)'s puppet unmarked (puppets weighed as NPCs)");
    }
  }

  // (test probe, the owner's `npc hostile` report) the body's grafted
  // visible object, what NPC senses see it by (Body.reds; Stealth.reds turns
  // it off for a camo, Spectate.reds for a spectator): on, where it stands
  // against the body (placed by its own transform), how far it is seen
  // from. The knife gangers read a puppet 4 to 10 m off at detection 0, not
  // visible, after its V had been down and up again (pair-combat-target,
  // b29 and b30). A puppet's object is typed Npc when the body attaches
  // (research §13.232); scripts do not read its type. Lifted to the chest
  // (Stealth.reds Lift): 1.3 m from the body standing, 0.6 crouched; 0 is
  // a point at its feet, never seen from a body under the floor (§13.444).
  public static func SeenObjectLine(body: ref<GameObject>) -> String {
    for component in body.GetComponents() {
      let seen = component as VisibleObjectComponent;
      if IsDefined(seen) {
        let at = Matrix.GetTranslation(seen.GetLocalToWorld());
        let reach = -1.0;
        let object = seen.visibleObject;
        if IsDefined(object) {
          reach = object.visibilityDistance;
        }
        return s"its visible object on \(seen.IsEnabled()), \(Vector4.Distance(at, body.GetWorldPosition())) m from the body, seen to \(reach) m";
      }
    }
    return "no visible object";
  }

  // (test probe, the owner's `npc hostile` report) what the NPC's senses
  // read of a body beyond seen or not: where their visibility trace to it
  // ends short of it (0: it reached it; a blocker that far before it; none
  // traced: 1e9 or more), the seconds since they last saw it, and how far
  // the body stands from the NPC's facing. pair-blade-deflect 2026-12-22
  // 07:59: both knife gangers read the puppet at detection 0, not visible,
  // 4.5 to 10.5 m off, for the whole fight (research §13.232).
  public static func SightLine(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> String {
    let senses = npc.GetSensesComponent();
    if !IsDefined(senses) {
      return "no senses";
    }
    let to = Vector4.Normalize2D(body.GetWorldPosition() - npc.GetWorldPosition());
    let forward = npc.GetWorldForward();
    let angle = Rad2Deg(AcosF(ClampF(forward.X * to.X + forward.Y * to.Y, -1.0, 1.0)));
    let end = senses.GetVisibilityTraceEndToAgentDist(body);
    let ray = end > 0.0 ? s", \(TandemThreats.SightRay(npc, body))" : "";
    return s"trace end \(end) m short, last seen \(senses.GetTimeSinceLastEntityVisible(body.GetEntityID())) s ago, \(angle) degrees off its facing\(ray)";
  }

  // (test probe, with SightLine when the senses' trace did not reach the
  // body) our own ray from the NPC's head to the body's, by vanilla's sight
  // query (`Sight Blocker`, ReactionManagerComponent.IsVisibleRaycast):
  // where it stops and on what, or clear. pair-blade-deflect 2026-12-22:
  // gangers just spawned read their trace ending 3.29 to 3.67 m short of a
  // puppet 4.47 m off, the same to the micrometre on every spawn there,
  // and seen within 5 s; what stood there was not said.
  public static func SightRay(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> String {
    let from = Vector4(0.0, 0.0, 0.0, 0.0);
    let to = Vector4(0.0, 0.0, 0.0, 0.0);
    let eyes = IPositionProvider.CreateSlotPositionProvider(npc, n"Head");
    if !IsDefined(eyes) || !eyes.CalculatePosition(from) {
      from = npc.GetWorldPosition();
      from.Z += 1.6;
    }
    let head = IPositionProvider.CreateSlotPositionProvider(body, n"Head");
    if !IsDefined(head) || !head.CalculatePosition(to) {
      to = body.GetWorldPosition();
      to.Z += 1.6;
    }
    let hit: TraceResult;
    if !GameInstance.GetSpatialQueriesSystem(npc.GetGame()).SyncRaycastByQueryPreset(from, to, n"Sight Blocker", hit) || !TraceResult.IsValid(hit) {
      return s"our head-to-head ray of \(Vector4.Distance(from, to)) m clear";
    }
    let struck = TraceResult.GetHitObject(hit);
    let what = IsDefined(struck) ? NameToString(struck.GetClassName()) : "no object";
    let object = struck as GameObject;
    let whose = "";
    if IsDefined(object) {
      whose = object.GetEntityID() == npc.GetEntityID() ? " (its own body)" : object.GetEntityID() == body.GetEntityID() ? " (the body)" : s" (entity \(EntityID.ToDebugStringDecimal(object.GetEntityID())))";
    }
    let at = Vector4.Vector3To4(hit.position);
    return s"our head-to-head ray of \(Vector4.Distance(from, to)) m stops \(Vector4.Distance(from, at)) m out on \(NameToString(hit.material)), \(what)\(whose)";
  }

  // (test probe, the owner's `npc hostile` report) the NPC's threat of a
  // body as its tracker holds it: its status (AITrackedStatusType: 0
  // unknown, 1 friendly, 2 neutral, 3 hostile), seen, how far from the body
  // it is believed, persistent. An unknown threat becomes hostile only while
  // it is seen (Renew).
  public static func ThreatLine(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> String {
    let tracker = npc.GetTargetTrackerComponent();
    let known: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
    if !IsDefined(tracker) || !tracker.ThreatFromEntity(body, known) {
      return "no threat";
    }
    return s"threat status \(EnumInt(known.status)), seen \(known.visible), believed \(Vector4.Distance(known.location.position, body.GetWorldPosition())) m off, persistence \(EnumInt(tracker.GetThreatPersistence(body)))";
  }

  // An NPC is asked to take a remote V's puppet as a hostile threat
  // (TargetTrackingExtension.InjectThreat, the wrap below; a hack's
  // TryStartCombat) while its tracker already holds the puppet as an unknown
  // threat, unseen: what its senses add the moment they begin to notice it.
  // Adding a threat that exists changes only its place, never its status,
  // and the tracker settles an unknown one only while it is seen; a puppet
  // the senses lose (a Cerberus 3 m off reads every puppet unseen) stays
  // unknown, and the NPC never fights it (boss-grab-owner 2026-12-22: a
  // threat at detection 84 before the test's first injection; research
  // combat.md §13.439). Taken off here, and injected again on the tick once
  // the tracker has dropped it (a removal waits for its next update): then
  // it is new, and hostile, with the accuracy and cooldown asked and the
  // persistence it had or was given meanwhile (Renewed). True when it was
  // taken off (the caller adds nothing now). Our V's threats stay as vanilla
  // keeps them.
  // job thread safe: it reads the NPC's own tracker, calls it as vanilla's
  // InjectThreat does from the same threads, and queues (a native).
  public static func Renew(npc: ref<ScriptedPuppet>, threat: ref<Entity>, accuracy: Float, cooldown: Float) -> Bool {
    let body = threat as GameObject;
    if !TandemThreats.HeldUnknown(npc, body) {
      return false;
    }
    let tracker = npc.GetTargetTrackerComponent();
    let kept = TandemThreats.PersistedMask(tracker, body);
    tracker.RemoveThreat(tracker.MapThreat(body));
    TandemStreaming.QueuePoint(TandemPointKind.ThreatRenewed(), npc.GetEntityID(), body.GetEntityID(), n"None", Vector4(accuracy, cooldown, Cast<Float>(kept), 0.0), 0);
    return true;
  }

  // In a session, a puppet the NPC's tracker holds as an unknown threat,
  // unseen (one Renew has taken off reads so until the tracker drops it).
  // job thread safe: it only reads.
  public static func HeldUnknown(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> Bool {
    if !TandemNative.IsStarted() || !IsDefined(npc) || !TandemThreats.IsPuppet(body) {
      return false;
    }
    let tracker = npc.GetTargetTrackerComponent();
    let known: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
    return IsDefined(tracker) && tracker.ThreatFromEntity(body, known) && Equals(known.status, AITrackedStatusType.Unknown) && !known.visible;
  }

  // The persistence sources vanilla's scripts set (AIThreatPersistenceSource
  // records, 2.51): a threat's persistence is kept per source.
  public static func PersistenceSources() -> array<TweakDBID> {
    return [t"AIThreatPersistenceSource.CommandAimWithWeapon", t"AIThreatPersistenceSource.CommandForceShoot", t"AIThreatPersistenceSource.CommandInjectCombatTarget", t"AIThreatPersistenceSource.CommandInjectThreat", t"AIThreatPersistenceSource.CommandMeleeAttack", t"AIThreatPersistenceSource.CommandShoot", t"AIThreatPersistenceSource.CommandThrowGrenade", t"AIThreatPersistenceSource.SetNewCombatTarget", t"AIThreatPersistenceSource.TrackedBySecuritySystemAgent"];
  }

  // A source's value as the tracker keeps it (its record's enum value).
  public static func SourceValue(source: TweakDBID) -> Uint32 {
    let record = TweakDBInterface.GetAIThreatPersistenceSourceRecord(source);
    return IsDefined(record) ? Cast<Uint32>(record.EnumValue()) : 4294967295u;
  }

  // Bit i: persistent by PersistenceSources()[i]; bit 9 (512): persistent
  // by a source not in that list, which cannot be put back.
  // job thread safe: it only reads.
  public static func PersistedMask(tracker: ref<TargetTrackerComponent>, body: ref<GameObject>) -> Int32 {
    let mask = 0;
    let bit = 1;
    for source in TandemThreats.PersistenceSources() {
      if Equals(tracker.GetThreatPersistenceBySource(body, TandemThreats.SourceValue(source)), AIThreatPersistenceStatus.Persistent) {
        mask += bit;
      }
      bit *= 2;
    }
    if mask == 0 && Equals(tracker.GetThreatPersistence(body), AIThreatPersistenceStatus.Persistent) {
      mask = 512;
    }
    return mask;
  }

  // A persistence asked of a puppet's threat that may be one Renew took off
  // (the wrap of SetThreatPersistence, after the call: SetCommandCombatTarget
  // asks it right after its injection): queued, for Renewed to put back if
  // the threat is gone before the tick reads it.
  // job thread safe: it only reads and queues (a native).
  public static func AskedPersistence(npc: ref<ScriptedPuppet>, target: ref<Entity>, wanted: Bool, origin: Uint32) -> Void {
    let body = target as GameObject;
    if TandemThreats.HeldUnknown(npc, body) {
      TandemStreaming.QueuePoint(TandemPointKind.ThreatPersistence(), npc.GetEntityID(), body.GetEntityID(), n"None", Vector4(wanted ? 1.0 : 0.0, 0.0, 0.0, 0.0), Cast<Int32>(origin));
    }
  }

  // Game thread, each tick: the threats Renew took off, injected again once
  // the tracker no longer holds them (value: the ticks waited; x, y: the
  // accuracy and cooldown asked; z: the persistence mask). A tracker that
  // does not update (its NPC's AI asleep) keeps its pair waiting, one entry,
  // until it does or either is gone.
  public static func Renewed(game: GameInstance) -> Void {
    let asked = TandemStreaming.TakePoints(TandemPointKind.ThreatPersistence());
    let done: array<TandemStreamedPoint>;
    for renewed in TandemStreaming.TakePoints(TandemPointKind.ThreatRenewed()) {
      if !TandemThreats.HasPair(done, renewed) {
        ArrayPush(done, renewed);
        TandemThreats.RenewOne(game, renewed, asked);
      }
    }
  }

  // The same NPC and puppet queued twice (two injections before the
  // tracker's update): one renewal.
  private static func HasPair(done: array<TandemStreamedPoint>, point: TandemStreamedPoint) -> Bool {
    for seen in done {
      if seen.entity == point.entity && seen.other == point.other {
        return true;
      }
    }
    return false;
  }

  private static func RenewOne(game: GameInstance, renewed: TandemStreamedPoint, asked: array<TandemStreamedPoint>) -> Void {
    let npc = GameInstance.FindEntityByID(game, renewed.entity) as ScriptedPuppet;
    let body = GameInstance.FindEntityByID(game, renewed.other) as GameObject;
    if !IsDefined(npc) || !IsDefined(body) || npc.IsDead() || !IsDefined(npc.GetTargetTrackerComponent()) {
      TandemNative.Log(s"threats: npc \(EntityID.ToDebugStringDecimal(renewed.entity))'s unknown threat of puppet \(EntityID.ToDebugStringDecimal(renewed.other)) taken off, not injected again: the npc or the puppet is gone");
      return;
    }
    let tracker = npc.GetTargetTrackerComponent();
    let known: TrackedLocation; // assigned on every path: read only after ThreatFromEntity fills it
    if tracker.ThreatFromEntity(body, known) {
      // Still held: what was asked of it since landed on it, read it again.
      let kept = TandemThreats.PersistedMask(tracker, body);
      TandemStreaming.QueuePoint(TandemPointKind.ThreatRenewed(), renewed.entity, renewed.other, n"None", Vector4(renewed.x, renewed.y, Cast<Float>(kept), 0.0), renewed.value + 1);
      return;
    }
    let mask = TandemThreats.WithAsked(Cast<Int32>(renewed.z), asked, renewed);
    TargetTrackingExtension.InjectThreat(npc, body, renewed.x, renewed.y);
    let put = TandemThreats.PutPersistence(npc, body, mask);
    TandemNative.Log(s"threats: npc \(EntityID.ToDebugStringDecimal(renewed.entity)) held puppet \(EntityID.ToDebugStringDecimal(renewed.other)) as an unknown threat, unseen: injected anew after \(renewed.value) tick(s), \(put), \(TandemThreats.ThreatLine(npc, body))");
  }

  // The persistence asked after the last read (the threat gone since): set
  // or cleared per source, in order.
  private static func WithAsked(mask: Int32, asked: array<TandemStreamedPoint>, renewed: TandemStreamedPoint) -> Int32 {
    let sources = TandemThreats.PersistenceSources();
    for point in asked {
      if point.entity == renewed.entity && point.other == renewed.other {
        let bit = 512;
        let each = 1;
        for source in sources {
          if TandemThreats.SourceValue(source) == Cast<Uint32>(point.value) {
            bit = each;
          }
          each *= 2;
        }
        let has = (mask & bit) != 0;
        if point.x > 0.5 && !has {
          mask += bit;
        } else if point.x <= 0.5 && has {
          mask -= bit;
        }
      }
    }
    return mask;
  }

  // The new threat gets the persistence of each source in the mask; what it
  // says of it (a source not in our list cannot be put back: logged).
  private static func PutPersistence(npc: ref<ScriptedPuppet>, body: ref<GameObject>, mask: Int32) -> String {
    let sources = TandemThreats.PersistenceSources();
    let put = 0;
    let bit = 1;
    for source in sources {
      if (mask & bit) != 0 {
        TargetTrackingExtension.SetThreatPersistence(npc, body, true, TandemThreats.SourceValue(source));
        put += 1;
      }
      bit *= 2;
    }
    return (mask & 512) != 0 ? s"persistent by \(put) source(s) put back, and by one not known: not put back" : s"persistent by \(put) source(s) put back";
  }

  // (test probe, the owner's `npc hostile` report) whether an NPC can walk
  // to a V's body (a puppet or ours), as its navigation answers: a melee
  // NPC holding a puppet as its combat target stood still and taunted
  // (upper body Normal and Taunt, pair-combat-target's knife gangers,
  // boss-sasquatch, 2026-12-01; research §13.197). The path the navigation
  // finds from the NPC to the body (its points, none: no path), whether the
  // body stands on the NPC's navmesh, how far the body's last navmesh point
  // is from it, and the NPC's own movement policies: pathfinding failed,
  // line of sight failed, held to a restricted area, paused by a collision,
  // distance left to its destination.
  // Asked only of an NPC attached and placed near the body: a character's
  // query on one the game has not set up yet reads a null (2.51's
  // CalculatePathForCharacter, the Chimera 0.5 s after its spawn, still at
  // the origin 2 km away: every game crashed; research §13.423).
  public static func ReachLine(npc: ref<ScriptedPuppet>, body: ref<GameObject>) -> String {
    let from = npc.GetWorldPosition();
    let to = body.GetWorldPosition();
    let ready = TandemThreats.NavReady(npc, body);
    if NotEquals(ready, "") {
      return ready;
    }
    let navigation = GameInstance.GetAINavigationSystem(npc.GetGame());
    let path = navigation.CalculatePathForCharacter(from, to, 0.5, npc);
    let points = 0;
    if IsDefined(path) {
      let list = path.path;
      points = ArraySize(list);
    }
    let ground = navigation.FindPointInSphereForCharacter(to, 0.5, npc);
    let onMesh = Equals(ground.status, worldNavigationRequestStatus.OK);
    let last = -1.0;
    let puppet = body as gamePuppet;
    if IsDefined(puppet) {
      let valid = puppet.GetLastValidNavmeshPoint();
      last = Vector4.Distance(valid, to);
    }
    let policies = npc.GetMovePolicesComponent();
    let moves = "no movement policies";
    if IsDefined(policies) {
      moves = s"pathfinding failed \(policies.IsPathfindingFailed()), line of sight failed \(policies.HasLineOfSightFailed()), restricted area \(policies.IsConstrainedByRestrictedArea()), paused by collision \(policies.IsPausedByDynamicCollision()), \(policies.GetDistanceToDestination()) m to its destination";
    }
    return s"path \(points) point(s), on its navmesh \(onMesh), last navmesh point \(last) m off; \(moves)";
  }

  // Guest: an attack a proxy's own behaviour tree starts that only its
  // target's game lands (a boss's grab, combat::OnlyTargetsGameLands),
  // unless its owner handed it to us (combat::RefusesProxyGrab).
  public static func RefusesOwnGrab(context: ScriptExecutionContext, record: wref<AISubActionAttackWithWeapon_Record>) -> Bool {
    let owner = ScriptExecutionContext.GetOwner(context) as ScriptedPuppet;
    if !IsDefined(owner) || !IsDefined(record) {
      return false;
    }
    let effect = record.Attack() as Attack_GameEffect_Record;
    let grab = IsDefined(effect) && TandemCombatRules.OnlyTargetsGameLands(effect.EffectName(), effect.EffectTag());
    let proxy = grab && TandemOwn.IsProxy(owner.GetGame(), owner.GetEntityID());
    if !TandemCombatRules.RefusesProxyGrab(proxy, grab, owner.tandemGrabHanded) {
      return false;
    }
    TandemNative.LogDebug(s"threats: proxy \(EntityID.ToDebugStringDecimal(owner.GetEntityID()))'s own \(TandemNames.Of(record.GetID())) refused: its owner's game decides the grab");
    return true;
  }

  // Why a character's navigation query must not be asked of `owner` now
  // ("": it may): not attached yet, or (with `near`) placed farther than a
  // reach probe looks, which a body not yet put where it was spawned is
  // (research §13.423).
  public static func NavReady(owner: ref<Entity>, opt near: ref<GameObject>) -> String {
    if !IsDefined(owner) || !owner.IsAttached() {
      return "not attached yet: no navigation query";
    }
    if IsDefined(near) {
      let ownerAt = owner.GetWorldPosition();
      let nearAt = near.GetWorldPosition();
      let apart = Vector4.Distance(ownerAt, nearAt);
      if apart > 150.0 {
        return s"\(apart) m apart: no navigation query";
      }
    }
    return "";
  }

  // ---- tests (tools/game.sh cmd npc threats ...; scenario npcs-target-guest) ----

  // "npc threats": each NPC we run within 60 m of our V that has hostile
  // threats, its top one and what it holds on our V and on each puppet.
  // "npc threats npc" / "npc threats player": puppets weighed as vanilla
  // weighs an NPC, or as players (the default). "npc threats spawn": two
  // hostile gangers 4 m beyond the first puppet, as "npc hostile" spawns
  // them (hostile to our V and to every puppet); "npc threats spawn
  // [puppets] [side] [one] [RECORD]": hostile to the puppets only, 4 m to
  // the puppet's side instead of beyond it, one alone (pair-arms: two
  // troopers taking turns struck a block from 120 degrees off, the view on
  // the other one), and that character instead (a melee one). "npc threats
  // facing": each
  // NPC within 40 m, ours or a proxy, and how far its facing is from our V
  // and from each puppet (pair-combat-target: the same NPC faces the same V
  // on both games).
  public static func Command(game: GameInstance, system: ref<TandemSystem>, command: String) -> Void {
    if Equals(command, "npc threats npc") || Equals(command, "npc threats player") {
      system.SetThreatsAsNpcs(Equals(command, "npc threats npc"));
      TandemNative.Log(s"threats: puppets weighed as \(system.ThreatsAsNpcs() ? "NPCs (vanilla)" : "players")");
    } else if StrBeginsWith(command, "npc threats spawn") {
      let rest = StrLen(command) > 18 ? StrAfterFirst(command, "spawn ") : "";
      let toV = !StrBeginsWith(rest, "puppets");
      if !toV {
        rest = StrLen(rest) > 8 ? StrAfterFirst(rest, "puppets ") : "";
      }
      let aside = StrBeginsWith(rest, "side");
      if aside {
        rest = StrLen(rest) > 5 ? StrAfterFirst(rest, "side ") : "";
      }
      let one = StrBeginsWith(rest, "one");
      if one {
        rest = StrLen(rest) > 4 ? StrAfterFirst(rest, "one ") : "";
      }
      let record = StrLen(rest) > 0 ? rest : "Character.kab_tyger_claws_biker1_ranged1_saratoga_ma";
      TandemThreats.SpawnByPuppet(game, system, TDBID.Create(record), toV, aside, one);
    } else if Equals(command, "npc threats facing") {
      TandemThreats.Facing(game, system);
    } else if Equals(command, "npc threats look") {
      TandemThreats.LookAtNearest(game);
    } else if StrBeginsWith(command, "npc threats records ") {
      TandemThreats.RecordsOfType(StrAfterFirst(command, "records "));
    } else {
      TandemThreats.Report(game, system);
    }
  }

  // The largest threat value an NPC we run near our V holds on the first
  // remote player's puppet ("none": no NPC has it as a hostile threat).
  // test query threat puppet (TestQuery.reds).
  public static func PuppetThreat(game: GameInstance, system: ref<TandemSystem>) -> String {
    let players = system.PuppetPlayers();
    if ArraySize(players) == 0 {
      return "none";
    }
    let puppet = system.PuppetOf(players[0]);
    let best = -1000.0;
    let found = false;
    let npcs = TandemThreats.Weighing(game);
    for npc in npcs {
      let held = 0.0;
      if TandemThreats.Held(npc, puppet, held) && (!found || held > best) {
        best = held;
        found = true;
      }
    }
    return found ? FloatToStringPrec(best, 3) : "none";
  }

  private static func Report(game: GameInstance, system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(game);
    let npcs = TandemThreats.Weighing(game);
    TandemNative.Log(s"threats: puppets weighed as \(system.ThreatsAsNpcs() ? "NPCs (vanilla)" : "players"), \(ArraySize(npcs)) NPC(s) we run with hostile threats");
    let players = system.PuppetPlayers();
    let shown = 0;
    for npc in npcs {
      if shown < 8 {
        let tracker = npc.GetTargetTrackerComponent();
        let top: TrackedLocation;
        let topName = "none";
        let topValue = "-";
        if tracker.GetTopHostileThreat(false, top) {
          topName = TandemThreats.Name(system, player, top.entity as GameObject);
          topValue = FloatToStringPrec(top.threat, 3);
        }
        let ours = 0.0;
        let line = s"threats: npc \(EntityID.ToDebugStringDecimal(npc.GetEntityID())) top \(topName) \(topValue); our V \(TandemThreats.Held(npc, player, ours) ? FloatToStringPrec(ours, 3) : "-")";
        for p in players {
          let theirs = 0.0;
          line += s"; player \(p) \(TandemThreats.Held(npc, system.PuppetOf(p), theirs) ? FloatToStringPrec(theirs, 3) : "-")";
        }
        TandemNative.Log(line);
        shown += 1;
      }
    }
    // (probe) what RegularThreatCalculation's wrap reads of each puppet: a
    // V body (the male V of npcs-target-guest, b32) kept its NPC weight as
    // a player, where the stand-in body's tripled (b29).
    if ArraySize(npcs) > 0 {
      for p in players {
        let body = system.PuppetOf(p);
        let puppet = body as ScriptedPuppet;
        if IsDefined(puppet) {
          let owner = npcs[0];
          TandemNative.Log(s"threats: player \(p)'s puppet: active \(ScriptedPuppet.IsActive(body)), a puppet \(body.IsPuppet()), tagged \(TandemThreats.IsPuppet(body)), armed \(puppet.HasPrimaryOrSecondaryEquipment()), grappled \(ScriptedPuppet.IsBeingGrappled(body)), weighed as a player \(TandemThreats.AsPlayer(owner, body)), its record \(TandemNames.Of(puppet.GetRecordID()))");
        }
      }
    }
  }

  // The NPCs within 60 m of our V that our game runs (no puppet, proxy or
  // corpse) and that have a hostile threat.
  private static func Weighing(game: GameInstance) -> array<ref<NPCPuppet>> {
    let out: array<ref<NPCPuppet>>;
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return out;
    }
    let around = player.GetNPCsAroundObject(60.0);
    for npc in around {
      if IsDefined(npc) && !npc.IsDead() && !TandemThreats.IsPuppet(npc) && !GameInstance.GetDynamicEntitySystem().IsTagged(npc.GetEntityID(), n"Tandem.Proxy") {
        let tracker = npc.GetTargetTrackerComponent();
        if IsDefined(tracker) && tracker.HasHostileThreat(false) {
          ArrayPush(out, npc);
        }
      }
    }
    return out;
  }

  // What the NPC's tracker holds on that entity (false: not a hostile
  // threat of it).
  private static func Held(npc: ref<ScriptedPuppet>, who: ref<GameObject>, out value: Float) -> Bool {
    if !IsDefined(npc) || !IsDefined(who) {
      return false;
    }
    let tracker = npc.GetTargetTrackerComponent();
    if !IsDefined(tracker) {
      return false;
    }
    let threats = tracker.GetHostileThreats(false);
    for t in threats {
      let held = t.entity as GameObject;
      if held == who {
        value = t.threat;
        return true;
      }
    }
    return false;
  }

  // "npc threats facing": per hostile NPC within 40 m (alive, not a
  // puppet; a proxy too: hostile to our V or to a puppet), the angle
  // between its facing and the way to our V and to each puppet, in
  // degrees; then how many face each V (within 45°).
  private static func Facing(game: GameInstance, system: ref<TandemSystem>) -> Void {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let players = system.PuppetPlayers();
    let first = 0u;
    if ArraySize(players) > 0 {
      first = players[0];
    }
    let puppet = system.PuppetOf(first);
    let around = player.GetNPCsAroundObject(40.0);
    let shown = 0;
    let oursFaced = 0;
    let theirsFaced = 0;
    for npc in around {
      if shown < 8 && IsDefined(npc) && !npc.IsDead() && !TandemThreats.IsPuppet(npc) && TandemThreats.HostileToEither(npc, player, puppet) {
        let proxy = GameInstance.GetDynamicEntitySystem().IsTagged(npc.GetEntityID(), n"Tandem.Proxy");
        let ours = TandemThreats.AngleTo(npc, player);
        let theirs = TandemThreats.AngleTo(npc, puppet);
        if ours <= 45.0 {
          oursFaced += 1;
        }
        if theirs <= 45.0 {
          theirsFaced += 1;
        }
        TandemNative.Log(s"threats: facing npc \(EntityID.ToDebugStringDecimal(npc.GetEntityID()))\(proxy ? " (proxy)" : "") our V \(FloatToStringPrec(ours, 0)); player \(first) \(FloatToStringPrec(theirs, 0))");
        shown += 1;
      }
    }
    TandemNative.Log(s"threats: facing done, \(shown) hostile(s): \(oursFaced) face our V, \(theirsFaced) face player \(first)");
  }

  private static func HostileToEither(npc: ref<NPCPuppet>, player: ref<GameObject>, puppet: ref<GameObject>) -> Bool {
    if Equals(GameObject.GetAttitudeBetween(npc, player), EAIAttitude.AIA_Hostile) {
      return true;
    }
    return IsDefined(puppet) && Equals(GameObject.GetAttitudeBetween(npc, puppet), EAIAttitude.AIA_Hostile);
  }

  // (probe) Degrees between an attacker's facing and the way to its target,
  // flat (1000: none).
  public static func FacingOff(owner: ref<GameObject>, who: ref<GameObject>) -> Float {
    return TandemThreats.AngleTo(owner, who);
  }

  // Degrees between an NPC's facing and the way to that entity, flat (1000:
  // none).
  private static func AngleTo(npc: ref<GameObject>, who: ref<GameObject>) -> Float {
    if !IsDefined(who) {
      return 1000.0;
    }
    let from = npc.GetWorldPosition();
    let to = who.GetWorldPosition();
    let way = Vector4.Normalize2D(Vector4(to.X - from.X, to.Y - from.Y, 0.0, 0.0));
    let forward = Vector4.Normalize2D(npc.GetWorldForward());
    if Vector4.IsZero(way) || Vector4.IsZero(forward) {
      return 1000.0;
    }
    let dot = ClampF(way.X * forward.X + way.Y * forward.Y, -1.0, 1.0);
    return AcosF(dot) * 57.29578;
  }

  // "npc threats look": our V turned where it stands to the nearest NPC
  // hostile to it within 40 m (alive, not a puppet; a proxy too), for a
  // screenshot of it.
  private static func LookAtNearest(game: GameInstance) -> Void {
    let player = GetPlayer(game);
    if !IsDefined(player) {
      return;
    }
    let at = player.GetWorldPosition();
    let around = player.GetNPCsAroundObject(40.0);
    let best: wref<NPCPuppet>;
    let bestDistance = 1000.0;
    for npc in around {
      if IsDefined(npc) && !npc.IsDead() && !TandemThreats.IsPuppet(npc) && Equals(GameObject.GetAttitudeBetween(npc, player), EAIAttitude.AIA_Hostile) {
        let d = Vector4.Distance(npc.GetWorldPosition(), at);
        if d < bestDistance {
          bestDistance = d;
          best = npc;
        }
      }
    }
    if !IsDefined(best) {
      TandemNative.Log("threats: look: no NPC within 40 m");
      return;
    }
    let toward = best.GetWorldPosition() - at;
    toward.Z = 0.0;
    GameInstance.GetTeleportationFacility(game).Teleport(player, at, Vector4.ToRotation(toward));
    TandemNative.Log(s"threats: look: our V faces npc \(EntityID.ToDebugStringDecimal(best.GetEntityID())), \(FloatToStringPrec(bestDistance, 1)) m off");
  }

  // "npc threats records TYPE": the character records whose NPC type is
  // TYPE (gamedataNPCType's name: Chimera, Cerberus), the first 24.
  private static func RecordsOfType(type: String) -> Void {
    let records = TweakDBInterface.GetRecords(n"Character");
    let found = 0;
    for record in records {
      let character = record as Character_Record;
      if found < 24 && IsDefined(character) && IsDefined(character.CharacterType()) {
        let kind = EnumValueToString("gamedataNPCType", Cast<Int64>(EnumInt(character.CharacterType().Type())));
        if Equals(kind, type) {
          TandemNative.Log(s"threats: record \(TandemNames.Of(character.GetID())) is a \(type)");
          found += 1;
        }
      }
    }
    TandemNative.Log(s"threats: \(found) record(s) of type \(type) among \(ArraySize(records))");
  }

  private static func Name(system: ref<TandemSystem>, player: ref<GameObject>, who: ref<GameObject>) -> String {
    if !IsDefined(who) {
      return "none";
    }
    if who == player {
      return "our V";
    }
    let p = system.PlayerOfPuppet(who.GetEntityID());
    return p != 0u ? s"player \(p)" : s"npc \(EntityID.ToDebugStringDecimal(who.GetEntityID()))";
  }

  private static func SpawnByPuppet(game: GameInstance, system: ref<TandemSystem>, record: TweakDBID, hostileToV: Bool, aside: Bool, one: Bool) -> Void {
    let player = GetPlayer(game);
    let players = system.PuppetPlayers();
    let puppet: ref<GameObject>;
    if ArraySize(players) > 0 {
      puppet = system.PuppetOf(players[0]);
    }
    if !IsDefined(player) || !IsDefined(puppet) {
      TandemNative.Log("threats: no puppet to spawn hostiles by");
      return;
    }
    let from = player.GetWorldPosition();
    let at = puppet.GetWorldPosition();
    let away = Vector4.Normalize2D(Vector4(at.X - from.X, at.Y - from.Y, 0.0, 0.0));
    if Vector4.IsZero(away) {
      away = player.GetWorldForward();
    }
    let side = Vector4(-away.Y, away.X, 0.0, 0.0);
    // Aside: 4 m off the line from our V to the puppet, to its side, so
    // that from them the two Vs are far apart (whom they face is told).
    let out = away;
    let along = side;
    if aside {
      out = side;
      along = away;
    }
    let facing = Quaternion.BuildFromDirectionVector(Vector4(-out.X, -out.Y, 0.0, 0.0), Vector4(0.0, 0.0, 1.0, 0.0));
    // Two 2 m to each side of the spot, or one on it.
    let k = one ? 0.0 : -1.0;
    while k <= 1.0 {
      let spot = Vector4(at.X + out.X * 4.0 + along.X * 2.0 * k, at.Y + out.Y * 4.0 + along.Y * 2.0 * k, at.Z, 1.0);
      system.SpawnTestHostile(record, spot, facing, hostileToV);
      k += 2.0;
    }
    let mid = Vector4(at.X + out.X * 4.0, at.Y + out.Y * 4.0, at.Z, 1.0);
    TandemNative.Log(s"threats: \(one ? "1 hostile" : "2 hostiles") (\(TandemNames.Of(record))\(hostileToV ? "" : ", to the puppets only")) by player \(players[0])'s puppet, \(FloatToStringPrec(Vector4.Distance(mid, at), 1)) m from it, \(FloatToStringPrec(Vector4.Distance(mid, from), 1)) m from our V");
  }
}

// The base a threat starts from: 0.01 for an NPC, 1.0 for a player, then the
// same distance, height, hysteresis, damage, attackers, visibility and cover
// terms, then x0.1 while grappled or x0.5 unarmed (final.reds:165479). A
// puppet gets the player's base: the 0.99 between them, scaled as vanilla
// scales the whole.
// job thread safe: it changes only its own out value, read by the caller (UpdateThreatsValue) as the wrapped method's.
@wrapMethod(AIActionTarget)
private final static func RegularThreatCalculation(
  owner: wref<ScriptedPuppet>,
  ownerPos: Vector4,
  targetTrackerComponent: ref<TargetTrackerComponent>,
  newTargetObject: wref<GameObject>,
  threat: wref<GameObject>,
  timeSinceTargetChange: Float,
  currentTime: Float,
  out threatValue: Float
) {
  wrappedMethod(owner, ownerPos, targetTrackerComponent, newTargetObject, threat, timeSinceTargetChange, currentTime, threatValue);
  if ScriptedPuppet.IsActive(threat) && threat.IsPuppet() && TandemThreats.AsPlayer(owner, threat) {
    let scale = 1.0;
    if ScriptedPuppet.IsBeingGrappled(threat) {
      scale = 0.1;
    } else if !AIActionTarget.HasWeaponInInventory(threat) {
      scale = 0.5;
    }
    threatValue += 0.99 * scale;
  }
}

// A boss: 0.01 for an NPC, 2.0 for a player, the same terms after it
// (final.reds:165521); a companion that has been its target for 3 s is
// dropped to 0.01 first, as vanilla does.
// job thread safe: it changes only its own out value, read by the caller (UpdateThreatsValue) as the wrapped method's.
@wrapMethod(AIActionTarget)
private final static func BossThreatCalculation(
  owner: wref<ScriptedPuppet>,
  ownerPos: Vector4,
  targetTrackerComponent: ref<TargetTrackerComponent>,
  newTargetObject: wref<GameObject>,
  threat: wref<GameObject>,
  timeSinceTargetChange: Float,
  currentTime: Float,
  out threatValue: Float
) {
  wrappedMethod(owner, ownerPos, targetTrackerComponent, newTargetObject, threat, timeSinceTargetChange, currentTime, threatValue);
  if ScriptedPuppet.IsActive(threat) && threat.IsPuppet() && TandemThreats.AsPlayer(owner, threat) {
    let puppet = threat as ScriptedPuppet;
    let dropped = threat == newTargetObject && IsDefined(puppet) && puppet.IsPlayerCompanion() && timeSinceTargetChange >= 3.0;
    if IsDefined(puppet) && !dropped {
      threatValue += 1.99;
    }
  }
}

// A quest's BlockTargetingPlayer takes a player off an NPC's threats (base
// -1, final.reds:165419): a puppet too, after vanilla has weighed it. Police
// sent after another V's puppet take our V off the same way while it is not
// wanted and has not attacked them (Police.reds, TandemPolice.SparesOurV).
// job thread safe: it writes only the NPC's own target tracker, as the wrapped method itself does from the same task.
@wrapMethod(AIActionTarget)
public final static func UpdateThreatsValue(puppet: ref<NPCPuppet>, newTargetObject: ref<GameObject>, timeSinceTargetChange: Float) {
  wrappedMethod(puppet, newTargetObject, timeSinceTargetChange);
  if !TandemNative.IsStarted() || !IsDefined(puppet) || !GameInstance.GetDynamicEntitySystem().IsPopulated(n"Tandem.Puppet") {
    return;
  }
  let tracker = puppet.GetTargetTrackerComponent();
  if !IsDefined(tracker) {
    return;
  }
  let threats = tracker.GetHostileThreats(false);
  for t in threats {
    let threat = t.entity as GameObject;
    if TandemPolice.SparesOurV(puppet, threat) || (TandemThreats.AsPlayer(puppet, threat) && TandemThreats.Blocked(puppet, threat)) {
      tracker.SetThreatBaseMul(threat, -1.0);
    }
  }
}

// The combat target the top threat becomes: vanilla refuses a player under
// BlockTargetingPlayer (final.reds:456609); a puppet the same. Vanilla turns
// the NPC hostile to any other target it is given: police sent after another
// V's puppet are refused our V (TandemPolice.SparesOurV).
// job thread safe: it only reads and calls the wrapped method.
@wrapMethod(SetTopThreatToCombatTarget)
private final func SetCombatTarget(context: ScriptExecutionContext, target: ref<GameObject>) {
  let owner = ScriptExecutionContext.GetOwner(context);
  if IsDefined(target) && (TandemPolice.SparesOurV(owner, target) || (TandemThreats.AsPlayer(owner, target) && TandemThreats.Blocked(owner, target))) {
    wrappedMethod(context, null);
    return;
  }
  wrappedMethod(context, target);
}

// Vanilla's way to make an entity an NPC's hostile threat (AIActionHelper
// .TryStartCombatWithTarget, SetCommandCombatTarget, the reactions; ours):
// a puppet held as an unknown threat is taken off first (TandemThreats.Renew)
// and injected again on the tick.
// job thread safe: Renew only reads, calls the NPC's own tracker and queues.
@wrapMethod(TargetTrackingExtension)
public final static func InjectThreat(puppet: wref<ScriptedPuppet>, threat: wref<Entity>, accuracy: Float, opt cooldown: Float) -> Void {
  if TandemThreats.Renew(puppet, threat, accuracy, cooldown) {
    return;
  }
  wrappedMethod(puppet, threat, accuracy, cooldown);
}

// A persistence asked of a threat Renew may have taken off (SetCommandCombatTarget
// asks it right after its injection: a quest's aim at a V): told to Renewed,
// which puts it on the new threat.
// job thread safe: AskedPersistence only reads and queues.
@wrapMethod(TargetTrackingExtension)
public final static func SetThreatPersistence(puppet: wref<ScriptedPuppet>, target: wref<Entity>, isPersistent: Bool, persistenceSource: Uint32) -> Void {
  wrappedMethod(puppet, target, isPersistent, persistenceSource);
  TandemThreats.AskedPersistence(puppet, target, isPersistent, persistenceSource);
}

// (probe) Whether a melee NPC we run starts its blows at a puppet at all
// (never started, or started and missed: research §13.206): each weapon
// attack an action starts while its combat target is a puppet, its record,
// how far and how far off its facing the puppet is, and the attack's reach.
// An attack whose sweep finds a player alone (a boss's grab: the Player
// collision layer, which no puppet is on, research §13.234) is queued for
// the tick, which hands it to that V's game (Shots.reds, HandIncoming).
// Guest: a proxy's own grab (its behaviour tree still runs, research
// §13.211, and aims at our V) is refused before it starts: the grab is its
// owner's, made here only when handed to us (Shots.reds Grab sets
// `tandemGrabHanded` around its call; combat::RefusesProxyGrab, research
// §13.427).
// job thread safe: it reads the action's context, the session's proxies and the bodies, logs and queues (natives); the wrapped method runs first, as is, or not at all for a refused grab.
@wrapMethod(AISubActionAttackWithWeapon_Record_Implementation)
public final static func AttackWithWeapon(context: ScriptExecutionContext, record: wref<AISubActionAttackWithWeapon_Record>) -> AIbehaviorUpdateOutcome {
  if TandemNative.IsStarted() && TandemThreats.RefusesOwnGrab(context, record) {
    return AIbehaviorUpdateOutcome.FAILURE;
  }
  let outcome = wrappedMethod(context, record);
  if TandemNative.IsStarted() {
    let target = ScriptExecutionContext.GetArgumentObject(context, n"CombatTarget");
    let owner = ScriptExecutionContext.GetOwner(context);
    if IsDefined(owner) && TandemThreats.IsPuppet(target) {
      // Not `c ? … : null` (research re.md §13.406).
      let attack: wref<Attack_Record> = null;
      if IsDefined(record) {
        attack = record.Attack();
      }
      let reach = IsDefined(record) ? record.AttackRange() : -1.0;
      TandemNative.LogDebug(s"threats: npc \(EntityID.ToDebugStringDecimal(owner.GetEntityID()))'s attack \(IsDefined(attack) ? TandemNames.Of(attack.GetID()) : "none") starts at puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID())) \(Vector4.Distance(owner.GetWorldPosition(), target.GetWorldPosition())) m off, \(TandemThreats.FacingOff(owner, target)) degrees off its facing, reach \(reach): \(EnumInt(outcome))");
      let effect = attack as Attack_GameEffect_Record;
      if Equals(outcome, AIbehaviorUpdateOutcome.SUCCESS) && IsDefined(effect) && TandemCombatRules.OnlyTargetsGameLands(effect.EffectName(), effect.EffectTag()) {
        TandemFight.QueueHandedAttack(owner.GetEntityID(), target.GetEntityID(), record.GetID());
      }
    }
  }
  return outcome;
}

// (probe) An action of an NPC we run that fails on its own condition while
// its combat target is a puppet (AISubActionConditionalFailure: what a
// grab's failure may be, §13.206): the conditions it names.
// job thread safe: it reads the action's context and records and logs (a native); the wrapped method runs first, as is.
@wrapMethod(AISubActionConditionalFailure_Record_Implementation)
public final static func Update(context: ScriptExecutionContext, record: wref<AISubActionConditionalFailure_Record>, const duration: Float) -> AIbehaviorUpdateOutcome {
  let outcome = wrappedMethod(context, record, duration);
  if Equals(outcome, AIbehaviorUpdateOutcome.FAILURE) && TandemNative.IsStarted() && IsDefined(record) {
    let target = ScriptExecutionContext.GetArgumentObject(context, n"CombatTarget");
    let owner = ScriptExecutionContext.GetOwner(context);
    if IsDefined(owner) && TandemThreats.IsPuppet(target) {
      let names = "";
      let count = record.GetConditionCount();
      let i = 0;
      while i < count {
        let condition = record.GetConditionItem(i);
        names += s" \(IsDefined(condition) ? TandemNames.Of(condition.GetID()) : "none")";
        i += 1;
      }
      TandemNative.LogDebug(s"threats: npc \(EntityID.ToDebugStringDecimal(owner.GetEntityID()))'s action fails on its condition (\(TandemNames.Of(record.GetID())), after \(duration) s:\(names)) at puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID()))");
    }
  }
  return outcome;
}

// (probe) Melee NPCs and bosses taunt at a puppet they can reach and see
// (pair-combat-target's knife gangers, Sasquatch, the animals' boss: §13.197,
// §13.199): whether their behaviour asks "is the target the player"
// (IsTargetObjectPlayer, a behaviour-tree condition) about a puppet, which
// vanilla answers no. Said once per condition node; the answer is vanilla's.
@addField(IsTargetObjectPlayer)
public let m_tandemSaid: Bool;

// job thread safe: it writes only the wrapped condition's own field; the log is a native.
@wrapMethod(IsTargetObjectPlayer)
protected func Check(context: ScriptExecutionContext) -> AIbehaviorConditionOutcomes {
  let outcome = wrappedMethod(context);
  if !this.m_tandemSaid && TandemNative.IsStarted() {
    let target = FromVariant<wref<GameObject>>(ScriptExecutionContext.GetMappingValue(context, this.m_targetObject));
    if TandemThreats.IsPuppet(target) {
      this.m_tandemSaid = true;
      let owner = ScriptExecutionContext.GetOwner(context);
      TandemNative.Log(s"threats: npc \(IsDefined(owner) ? EntityID.ToDebugStringDecimal(owner.GetEntityID()) : "none")'s behaviour asks whether its target is the player: puppet \(EntityID.ToDebugStringDecimal(target.GetEntityID())), answered \(Equals(outcome, AIbehaviorConditionOutcomes.True)) (vanilla's)");
    }
  }
  return outcome;
}
