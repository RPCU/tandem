// Why each remote player's puppet is hidden: one set of reasons per puppet,
// so that one feature never shows what another hid (docs/architecture/elsewhere.md,
// other worlds). Reasons: n"private" (our private scene, Story.reds),
// n"elsewhere" (another world, ours or theirs, Elsewhere.reds), n"noseat"
// (no free seat in a car here, System.reds), n"nolook" (no body look yet:
// clothes alone are never shown, System.reds StandIn), n"undressed" (its look
// put on, its clothes on their way: Dressing.reds; its player is there, so
// that one alone counts as hidden for nothing but the body: IsHidden).
//
// The first reason hides the puppet: `fade` seconds later its meshes and
// what it wears and holds are hidden (IVisualComponent.TemporaryHide,
// final.reds:106206), again every tick for what it puts on later. The last
// reason gone shows them again at once. No fade is drawn: Fade's call
// (GameObject.ToggleForcedVisibilityInAnimSystemEvent, :14005) was taken for
// one and is the animation system's forced visibility (an entity animated
// though the camera does not see it: research engine/story.md, "Hiding a
// puppet with a fade"): nothing on a hide, and a body shown again is animated
// out of view from then on. Kept as it has run in game (a puppet's pose is
// written where its body is animated). The game's own drawn fade is the
// dissolve event of its spawns (research engine/story.md): a native to
// write, not run in game. The puppet stays in the world all along: its
// marker, its movement and its holds (HoldPuppet) are not touched here.

public class TandemHiddenPuppet {
  public let player: Uint32;
  public let reasons: array<CName>;
  // The body the fade was sent to (a puppet built again needs it again),
  // and when its meshes go too.
  public let body: EntityID;
  public let hardAt: Float;
}

// An NPC's body kept in the world and out of the player's way (Absent):
// where it stood.
public class TandemAbsentBody {
  public let id: EntityID;
  public let body: wref<GameObject>;
  public let at: Vector4;
  // Its owner moves it (a proxy), and it was said to have sunk.
  public let moves: Bool;
  public let sank: Bool;
  public let frozen: Bool;
  // A scene holds it: its time runs, and its scene moves it.
  public let scene: Bool;
  // A quest's scene of ours plays it now: it is seen until that is over.
  public let shown: Bool;
  // Since when a scene holds it (0: none does).
  public let since: Float;
  // Its time let run for a scene: since when and from where; it fought then,
  // and its time runs for no scene any more (BackToRest).
  public let ranAt: Float;
  public let ranFrom: Vector4;
  public let fought: Bool;
  // Its targeting, sound and ragdoll components we switched off.
  public let parts: array<wref<IComponent>>;
  // Shown again: those, looked at a second later, and tried once more.
  public let wasOn: array<wref<IComponent>>;
  public let again: Bool;
  // The game keeps its targeting parts off in its seat (CheckBack).
  public let seatKeeps: Bool;
  // Out of the way still (NoteAbsent), and its turns among those just hidden.
  public let away: Bool;
  public let turns: Int32;
  // When it left the list unfound, its parts still off (KeepUnfound).
  public let leftAt: Float;
}

// Whose turn it is in a list looked through over and over: each once a
// second, `most` a second at most.
public class TandemTurns {
  public let next: Int32;
  private let m_at: Float;

  // How many of `count` have their turn now. Time that stood still is made up
  // for by 1/30 s at most, so a tick has at most 1 + most / 30, rounded down.
  // script logic: a pace, held to its bounds by the script tests (the DLL stays as it is).
  public func Due(now: Float, count: Int32, most: Int32) -> Int32 {
    if count == 0 || now < this.m_at {
      return 0;
    }
    let each = 1.0 / Cast<Float>(Min(count, most));
    this.m_at = MaxF(this.m_at, now - 0.033);
    let due = 1 + FloorF((now - this.m_at) / each);
    this.m_at += Cast<Float>(due) * each;
    return Min(due, count);
  }

  // One left the list: those after it moved up, none misses its turn.
  public func Erased(i: Int32) -> Void {
    if i < this.next {
      this.next -= 1;
    }
  }
}

// A hit on one out of the way ends here: it takes nothing, and nothing after
// the damage comes either (a threat learnt, a voice line). Those queued on
// the damage system itself end in Combat.reds DecidedElsewhere.
@wrapMethod(GameObject)
protected func ProcessDamagePipeline(evt: ref<gameHitEvent>) -> Void {
  if TandemVisibility.IsAway(this) {
    TandemVisibility.TakesNoHit(evt);
    return;
  }
  wrappedMethod(evt);
}

// Our V's car over one out of the way is no crime, and frightens nobody.
@wrapMethod(ReactionManagerComponent)
protected cb func OnVehicleHit(evt: ref<gameVehicleHitEvent>) -> Bool {
  if IsDefined(this.GetOwner()) && TandemVisibility.IsAway(this.GetOwner()) {
    return false;
  }
  return wrappedMethod(evt);
}

@addMethod(ScriptedPuppet)
public final func TandemInteractions() -> ref<InteractionComponent> {
  return this.m_interactionComponent;
}

public class TandemVisibility {
  private let m_game: GameInstance;
  private let m_now: Float;
  private let m_hidden: array<ref<TandemHiddenPuppet>>;
  // The NPC bodies Absent holds: looked at in turn (LookAfter), hidden again
  // in turn; those just hidden, and when each is hidden again (HideNew).
  private let m_absent: array<ref<TandemAbsentBody>>;
  private let m_looks: ref<TandemTurns>;
  private let m_hides: ref<TandemTurns>;
  private let m_new: array<ref<TandemAbsentBody>>;
  private let m_newAt: array<Float>;
  // (test) The one of "absent near", its shots, and "absent probe": what is
  // still to be switched off, in turn, and when next.
  private let m_testIds: array<EntityID>;
  private let m_testShots: Int32;
  private let m_testHits: Int32;
  // (test) "absent twin": another one put on its very spot, its hits.
  private let m_twin: EntityID;
  private let m_twinHeld: Bool;
  private let m_twinHits: Int32;
  // (test) "absent road": 1 asked for, 2 there, 3 our V's car within 6 m; the
  // car's speeds, how near it came.
  private let m_pass: Int32;
  private let m_passIn: Float;
  private let m_passLow: Float;
  private let m_passNear: Float;
  private let m_passAt: Vector4;
  // Those just shown again: looked at once more a second later (CheckBack).
  private let m_back: array<ref<TandemAbsentBody>>;
  private let m_backAt: array<Float>;
  private let m_unfound: array<ref<TandemAbsentBody>>;
  private let m_probe: array<wref<IComponent>>;
  private let m_probeOff: array<wref<IComponent>>;
  private let m_probeAt: Float;

  public static func Get(game: GameInstance) -> ref<TandemVisibility> {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.Visibility() : null;
  }

  public static func Hide(game: GameInstance, player: Uint32, reason: CName, fade: Float) -> Void {
    let visibility = TandemVisibility.Get(game);
    if IsDefined(visibility) {
      visibility.Add(player, reason, fade);
    }
  }

  public static func Show(game: GameInstance, player: Uint32, reason: CName, fade: Float) -> Void {
    let visibility = TandemVisibility.Get(game);
    if IsDefined(visibility) {
      visibility.Remove(player, reason, fade);
    }
  }

  // Hidden for any reason but its clothes on their way: that body is there,
  // for a second or so not drawn, its name, its marker and its sounds with it.
  public static func IsHidden(game: GameInstance, player: Uint32) -> Bool {
    let visibility = TandemVisibility.Get(game);
    let hidden = IsDefined(visibility) ? visibility.Find(player) : null;
    return IsDefined(hidden) && (ArraySize(hidden.reasons) > 1 || !ArrayContains(hidden.reasons, n"undressed"));
  }

  // Hidden for a reason other than `reason`.
  public static func HiddenBut(game: GameInstance, player: Uint32, reason: CName) -> Bool {
    let visibility = TandemVisibility.Get(game);
    let hidden = IsDefined(visibility) ? visibility.Find(player) : null;
    return IsDefined(hidden) && ArraySize(hidden.reasons) > (ArrayContains(hidden.reasons, reason) ? 1 : 0);
  }

  // Hidden because its body is not where its V stands: another world
  // (elsewhere), the metro, a car with no seat for it (noseat), an
  // arrival's jump. The other reasons hide a body that is there.
  public static func Away(game: GameInstance, player: Uint32) -> Bool {
    let visibility = TandemVisibility.Get(game);
    let hidden = IsDefined(visibility) ? visibility.Find(player) : null;
    if !IsDefined(hidden) {
      return false;
    }
    for reason in [n"elsewhere", n"metro", n"noseat", n"arrival"] {
      if ArrayContains(hidden.reasons, reason) {
        return true;
      }
    }
    return false;
  }

  public func Start(game: GameInstance) -> Void {
    this.m_game = game;
    ArrayClear(this.m_hidden);
    ArrayClear(this.m_absent);
    ArrayClear(this.m_new);
    ArrayClear(this.m_newAt);
    this.m_looks = new TandemTurns();
    this.m_hides = new TandemTurns();
  }

  // An NPC's body that stays in the world though nobody is to meet it (ours
  // held back, a proxy behind one of ours lent to our V): not drawn, and
  // neither walked into, aimed at, hit, scanned, seen by other NPCs nor
  // talked to, nor heard. Fade alone does none of it (top of this file). `talk` keeps its
  // interactions (one a scene holds: its talk choice must outlast this,
  // npcs::Lend shows it again before our V is near enough; known limit: while
  // its owner's V talks to that NPC ours is not lent, and the prompt may show
  // from the unseen body). `moves`: a proxy, which its owner moves. Its brain, senses
  // and reactions are the caller's (TandemProxies.Pacify). Undone by `gone`
  // false: what vanilla keeps off on one that lies stays off (Wake).
  // script logic: which of one body's parts the engine has, each switched off or on.
  public static func Absent(game: GameInstance, body: ref<GameObject>, gone: Bool, opt talk: Bool, opt moves: Bool) -> Void {
    if !IsDefined(body) {
      return;
    }
    let npc = body as NPCPuppet;
    let visibility = TandemVisibility.Get(game);
    // The aim, the aim assist, the look-at and the scanner go by its targeting
    // components. Each of them: vanilla's ToggleTargetingComponentsEvent has
    // four of a ganger's eight or more (the head, the melee's and the limbs'
    // stayed on: npc-absent-armed, 2026-12-24). And by its sound components
    // it is heard: its voice, its steps, its gun. Its ragdoll: our V's car
    // threw one out of the way down (npc-absent-twin, 2026-12-24).
    if !gone && IsDefined(npc) {
      // First: the event that gives its hit shapes back may wait for its time.
      TandemVisibility.Thaw(npc);
    }
    if !gone && IsDefined(visibility) {
      visibility.PartsBack(body);
    }
    TandemVisibility.Unseen(game, body, gone, moves);
    if gone && IsDefined(npc) {
      let off = TandemVisibility.PartsOff(npc);
      if IsDefined(visibility) {
        visibility.KeepParts(body, off, talk, !talk && !moves);
      }
    }
    if IsDefined(npc) {
      let visible = npc.GetVisibleObjectComponent();
      if IsDefined(visible) && (gone || !npc.IsIncapacitated() && !ScriptedPuppet.IsUnconscious(npc)) {
        visible.Toggle(!gone);
      }
      let hits = npc.GetHitRepresantationSlotComponent();
      if IsDefined(hits) {
        hits.Toggle(!gone);
      }
      TandemVisibility.HitShapes(npc, !gone);
      // Its own time stopped too: with its brain off it still took steps, and
      // went into combat once shot at (npc-absent-armed, 2026-12-24). Not a
      // proxy, which its owner moves, nor one whose scene must go on.
      if gone && !talk && !moves {
        TandemVisibility.Freeze(npc);
      }
      let talks = npc.TandemInteractions();
      if IsDefined(talks) && !(gone && talk) {
        talks.Toggle(!gone);
      }
    }
  }

  // Out of the way now (from any hook: it reads a list only the tick changes).
  public static func IsAway(body: ref<GameObject>) -> Bool {
    let visibility = TandemVisibility.Get(body.GetGame());
    return IsDefined(visibility) && ArraySize(visibility.m_absent) > 0 && visibility.IsAbsent(body);
  }

  // A hit on one out of the way (Combat.reds DecidedElsewhere): dropped, said
  // with its kind (a bullet's finds none of its shapes: one here is a shot
  // the body before it lost).
  // job thread safe: it reads lists only the tick changes; the counts (scalars) are a test's, a lost one does no harm
  public static func TakesNoHit(hitEvent: ref<gameHitEvent>) -> Bool {
    let visibility = TandemVisibility.Get(hitEvent.target.GetGame());
    if !IsDefined(visibility) {
      return false;
    }
    let away = ArraySize(visibility.m_absent) > 0 && visibility.IsAbsent(hitEvent.target);
    if hitEvent.projectionPipeline {
      return away;
    }
    if away {
      TandemNative.LogDebug(s"visibility: a hit on one out of the way dropped (type \(EnumInt(hitEvent.attackData.GetAttackType())), \(EntityID.ToDebugString(hitEvent.target.GetEntityID())))");
    }
    if ArraySize(visibility.m_testIds) > 0 {
      if hitEvent.target.GetEntityID() == visibility.m_testIds[0] {
        visibility.m_testHits += 1;
      } else if hitEvent.target.GetEntityID() == visibility.m_twin {
        visibility.m_twinHits += 1;
      }
    }
    return away;
  }

  // An NPC whose own voice lines go unsaid (NpcVoices.reds): a proxy, or one
  // out of the way.
  public static func SaysNothing(npc: ref<GameObject>) -> Bool {
    return TandemPresence.IsNpcProxy(npc.GetEntityID()) || TandemVisibility.IsAway(npc);
  }

  // AIWeapon.Fire with this one as the shooter (NpcAnims.reds' wrap), before
  // its shot is told to anyone. True: it is out of the way, its shot dropped.
  // job thread safe: it reads lists only the tick changes; the count (a scalar) is a test's, a lost one does no harm
  public static func Fires(owner: wref<GameObject>) -> Bool {
    let visibility = TandemVisibility.Get(owner.GetGame());
    if IsDefined(visibility) && ArraySize(visibility.m_testIds) > 0 && ArrayContains(visibility.m_testIds, owner.GetEntityID()) {
      visibility.m_testShots += 1;
    }
    return TandemVisibility.IsAway(owner);
  }

  public func IsAbsent(body: ref<GameObject>) -> Bool {
    for absent in this.m_absent {
      if absent.body == body {
        return !absent.shown;
      }
    }
    return false;
  }

  // A scene of ours holds it now: its time runs while it does, unseen as
  // before, and is stopped again after (a quest's: PlaysAPart). Never lent
  // for it: any bark is a scene, and a ganger out of the way was back beside our V within 3 s
  // (npc-absent-armed on round-4, 2026-12-24).
  private func InScene(id: EntityID) -> Bool {
    let scenes = GameInstance.GetSceneSystem(this.m_game).GetScriptInterface();
    return IsDefined(scenes) && scenes.IsEntityInScene(id);
  }

  // A quest's scene of ours plays it and no copy of a partner's stands in for
  // it there (one kept out for a death has none; another lives its owner's
  // life, elsewhere by now): nobody would play that part, so it is seen, awake
  // and heard until the scene is over. Not for a bark, a scene too: one that
  // holds our V, or that lasts. Nor one that fights; but one seen already that
  // starts to fight stays until that is over, and one that dies for good, its
  // loot with it. Not lent to our V for it, its talk stays as it was. Known
  // limit: a copy counts within 3 m of ours (StandIn), whatever it does there.
  // True: seen now.
  private func PlaysAPart(absent: ref<TandemAbsentBody>, npc: ref<NPCPuppet>, now: Float) -> Bool {
    this.NoteScene(absent, now);
    if absent.shown && npc.IsDead() {
      this.LeaveLying(npc);
      return true;
    }
    let fights = NPCPuppet.IsInCombat(npc);
    let plays = fights ? absent.shown : absent.since > 0.0 && this.HasAPart(absent, npc, now);
    if plays && !absent.shown {
      this.ShowForScene(absent, npc);
    } else if absent.shown && !plays {
      this.PartOver(absent, npc);
    }
    return plays;
  }

  // Since when a scene holds it.
  private func NoteScene(absent: ref<TandemAbsentBody>, now: Float) -> Void {
    if !this.InScene(absent.id) {
      absent.since = 0.0;
    } else if absent.since <= 0.0 {
      absent.since = now;
    }
  }

  private func PartOver(absent: ref<TandemAbsentBody>, npc: ref<NPCPuppet>) -> Void {
    TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(absent.id)): its part is over or a copy has it, out of the way again");
    absent.at = npc.GetWorldPosition();
    TandemProxies.Pacify(npc);
    TandemVisibility.Absent(this.m_game, npc, true, absent.scene);
  }

  private func HasAPart(absent: ref<TandemAbsentBody>, npc: ref<NPCPuppet>, now: Float) -> Bool {
    if absent.moves || npc.IsDead() || !TandemLedger.QuestNpc(npc) {
      return false;
    }
    let player = GetPlayer(this.m_game);
    let holdsUs = IsDefined(player) && PlayerPuppet.GetSceneTier(player) >= 2 && this.InScene(player.GetEntityID());
    // (A copy that comes later takes the part over, unless our V is held in it.)
    if absent.shown && holdsUs {
      return true;
    }
    return (holdsUs || now - absent.since >= 5.0) && !this.SeenAsAnother(npc);
  }

  // A partner's copy of it is seen: where ours is, or wherever it walked.
  private func SeenAsAnother(npc: ref<NPCPuppet>) -> Bool {
    return TandemNpcs.StoodInFor(this.m_game, npc) || TandemNpcs.ShownElsewhere(this.m_game, npc);
  }

  // One seen for its part died: its body stays, to be looted.
  private func LeaveLying(npc: ref<NPCPuppet>) -> Void {
    let i = ArraySize(this.m_absent) - 1;
    while i >= 0 {
      if this.m_absent[i].body == npc {
        this.Drop(i);
      }
      i -= 1;
    }
    let talks = npc.TandemInteractions();
    if IsDefined(talks) {
      talks.Toggle(true);
    }
    TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(npc.GetEntityID())) died while it played its part: its body stays");
  }

  private func ShowForScene(absent: ref<TandemAbsentBody>, npc: ref<NPCPuppet>) -> Void {
    TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(absent.id)) out of the way plays a part in a quest's scene of ours, no copy stands in for it: seen until that is over");
    TandemVisibility.Absent(this.m_game, npc, false);
    TandemProxies.Wake(npc);
    let talks = npc.TandemInteractions();
    if IsDefined(talks) {
      talks.Toggle(absent.scene);
    }
    let part = new TandemAbsentBody();
    part.id = absent.id;
    part.body = npc;
    part.at = npc.GetWorldPosition();
    part.scene = absent.scene;
    part.frozen = absent.frozen;
    part.since = absent.since;
    part.shown = true;
    ArrayPush(this.m_absent, part);
  }

  public static func PlaysNow(body: ref<GameObject>) -> Bool {
    let visibility = TandemVisibility.Get(body.GetGame());
    return IsDefined(visibility) && visibility.IsPlaying(body);
  }

  // It is seen for its part only (ShowForScene).
  private func IsPlaying(body: ref<GameObject>) -> Bool {
    for absent in this.m_absent {
      if absent.body == body {
        return absent.shown;
      }
    }
    return false;
  }

  private func KeepStill(absent: ref<TandemAbsentBody>, npc: ref<NPCPuppet>) -> Void {
    if !absent.fought && this.InScene(absent.id) {
      if TandemVisibility.IsFrozen(npc) {
        TandemVisibility.Thaw(npc);
        absent.ranAt = this.m_now;
        absent.ranFrom = npc.GetWorldPosition();
        TandemNative.LogDebug(s"visibility: npc \(EntityID.ToDebugString(absent.id)) out of the way is in a scene of ours: its time runs");
      }
      // (Sideways alone: one that sinks meanwhile is put back up all the same.)
      let here = npc.GetWorldPosition();
      absent.at.X = here.X;
      absent.at.Y = here.Y;
    } else if !TandemVisibility.IsFrozen(npc) {
      // (Its slowness ended by itself too, or a hit reaction's took its place.)
      TandemVisibility.Freeze(npc);
    }
  }

  // One in combat while its time runs for a scene (Npcs.reds CheckCalm): its
  // behaviour runs on with its brain off, and a ganger's bark is a scene
  // (calm with its time stopped at 22.88, let run then, in combat at 23.88:
  // pair-shared-anger-handover, 2026-12-24). Out of its fight again, its
  // time stopped whatever scene holds it: a fight breaks one off anyway.
  // False: its time was stopped, or ran for no scene, or it did so before.
  public static func BackToRest(npc: ref<NPCPuppet>) -> Bool {
    let visibility = IsDefined(npc) ? TandemVisibility.Get(npc.GetGame()) : null;
    let absent = IsDefined(visibility) ? visibility.AbsentOf(npc) : null;
    if !IsDefined(absent) || !absent.frozen || absent.fought || TandemVisibility.IsFrozen(npc) || !visibility.InScene(absent.id) {
      return false;
    }
    absent.fought = true;
    TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(absent.id)) out of the way fights while its time runs for a scene (\(TandemVisibility.Doing(npc)), \(Vector4.Distance(npc.GetWorldPosition(), absent.ranFrom)) m from where it stood \(visibility.m_now - absent.ranAt) s before): its time stopped for good");
    TandemProxies.Pacify(npc);
    TandemProxies.OutOfFight(npc);
    TandemVisibility.Freeze(npc);
    return true;
  }

  private func AbsentOf(body: ref<GameObject>) -> ref<TandemAbsentBody> {
    for absent in this.m_absent {
      if absent.body == body {
        return absent;
      }
    }
    return null;
  }

  // One in combat by its state alone: its time stopped, its brain and its
  // threats off, it does nothing, whatever its arms' state says (three
  // scenarios of 2026-12-25, a false notice each).
  public static func OnlyItsState(npc: ref<NPCPuppet>) -> Bool {
    if !IsDefined(npc) || !TandemVisibility.IsFrozen(npc) {
      return false;
    }
    let ai = npc.GetAIControllerComponent();
    let tracker = npc.GetTargetTrackerComponent();
    return !(IsDefined(ai) && ai.IsEnabled()) && !(IsDefined(tracker) && tracker.IsEnabled());
  }

  // Whether one in combat by its state acts too: its time, its arms' state
  // (gamedataNPCUpperBodyState), its brain and its threats.
  public static func Doing(npc: ref<ScriptedPuppet>) -> String {
    let own = npc as NPCPuppet;
    let states = npc.GetStatesComponent();
    let ai = npc.GetAIControllerComponent();
    let tracker = npc.GetTargetTrackerComponent();
    let upper = IsDefined(states) ? EnumInt(states.GetCurrentUpperBodyState()) : -1;
    return s"its time \(IsDefined(own) && TandemVisibility.IsFrozen(own) ? "stopped" : "running"), upper body \(upper), brain \(IsDefined(ai) && ai.IsEnabled()), tracker \(IsDefined(tracker) && tracker.IsEnabled())";
  }

  // One shown again a second ago: what of it is still switched off, once more;
  // still off a second later, it would stand there untouchable: reported.
  // (Its hit shapes' size cannot be read back.) What the game keeps off is not
  // what we left off: it switches the targeting parts of a player's passenger
  // off again within a second of our Toggle (the host's Johnny in the seat
  // beside them, twice on 2026-12-27: a false notice each). In a vehicle they
  // are the game's, not asked for again, so that our V's aim help finds no
  // friend there; looked at once it is out.
  // script logic: reads each part of one body back from the engine.
  private func CheckBack(now: Float) -> Void {
    if ArraySize(this.m_back) == 0 || now < this.m_backAt[0] {
      return;
    }
    let back = this.m_back[0];
    ArrayErase(this.m_back, 0);
    ArrayErase(this.m_backAt, 0);
    let npc = GameInstance.FindEntityByID(this.m_game, back.id) as NPCPuppet;
    if !IsDefined(npc) || back.body != npc || npc.IsDead() || this.IsAbsent(npc) || this.IsPlaying(npc) {
      return;
    }
    let off = "";
    let kept = false;
    let seated = TandemVisibility.Sits(npc);
    for part in back.wasOn {
      if IsDefined(part) && !TandemVisibility.PartIsOn(part) {
        if seated && TandemVisibility.SeatsKeepOff(part) {
          kept = true;
        } else {
          off += " " + NameToString(part.GetName());
          TandemVisibility.PartOn(part);
        }
      }
    }
    if TandemVisibility.IsFrozen(npc) {
      off += " its time";
      TandemVisibility.Thaw(npc);
    }
    // (These Absent switches itself; its visible object stays off on one that
    // lies.)
    let hits = npc.GetHitRepresantationSlotComponent();
    let talks = npc.TandemInteractions();
    let visible = npc.GetVisibleObjectComponent();
    if IsDefined(hits) && !hits.IsEnabled() || IsDefined(talks) && !talks.IsEnabled() || IsDefined(visible) && !visible.IsEnabled() && !npc.IsIncapacitated() && !ScriptedPuppet.IsUnconscious(npc) {
      off += " its hits, talk or sight";
    }
    if Equals(off, "") {
      this.AfterItsSeat(back, npc, kept, now);
      return;
    }
    if !back.again {
      back.again = true;
      TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(back.id)) shown again, still off:\(off): once more");
      TandemVisibility.Absent(this.m_game, npc, false);
      ArrayPush(this.m_back, back);
      ArrayPush(this.m_backAt, now + 1.0);
      return;
    }
    TandemDegraded.Fallback("held back stays away", s"npc \(EntityID.ToDebugString(back.id)) \(TandemNames.Of(npc.GetRecordID()))\(VehicleComponent.IsMountedToVehicle(this.m_game, npc) ? " in a vehicle" : "") shown again stays switched off:\(off)");
    this.AfterItsSeat(back, npc, kept, now);
  }

  // Its targeting parts the game keeps off in its seat (`kept`): asked about
  // again each second, until it is out of the vehicle or gone.
  private func AfterItsSeat(back: ref<TandemAbsentBody>, npc: ref<NPCPuppet>, kept: Bool, now: Float) -> Void {
    if NotEquals(kept, back.seatKeeps) {
      back.seatKeeps = kept;
      TandemNative.LogDebug(s"visibility: npc \(EntityID.ToDebugString(back.id)) \(TandemNames.Of(npc.GetRecordID())): the parts a seat keeps off are \(kept ? "off in its seat: the game's, looked at again once it is out" : "on again")");
    }
    if kept {
      back.again = false;
      ArrayPush(this.m_back, back);
      ArrayPush(this.m_backAt, now + 1.0);
    }
  }

  // Off in a seat whatever we switch: its targeting parts, and its ragdoll (asked
  // twice, off both times, a passenger of the street, pair-photo-mode 2026-12-29).
  private static func SeatsKeepOff(part: ref<IComponent>) -> Bool {
    return IsDefined(part as TargetingComponent) || Equals(part.GetName(), n"RagdollComponent");
  }

  private static func Sits(npc: ref<NPCPuppet>) -> Bool {
    return VehicleComponent.IsMountedToVehicle(npc.GetGame(), npc);
  }

  private static func PartIsOn(part: ref<IComponent>) -> Bool {
    return part.IsEnabled();
  }

  // Its hit shapes as large as a point, or their own size again: the component
  // off alone leaves them where they are (a hidden ganger was still found by
  // our V's view and hurt by its shots, npc-absent-armed 2026-12-24).
  private static func HitShapes(npc: ref<NPCPuppet>, on: Bool) -> Void {
    if on {
      npc.QueueEvent(new HitRepresentation_ResetAllScaleMultipliers());
    } else {
      let small = new HitRepresentation_SetSingleScaleMultiplier_AllShapes();
      small.scaleMultiplier = Vector4(0.001, 0.001, 0.001, 1.0);
      npc.QueueEvent(small);
    }
  }

  private static func Freeze(npc: ref<NPCPuppet>) -> Void {
    npc.SetIndividualTimeDilation(n"tandemAbsent", 0.0001, 999.0, n"None", n"None", true, false);
  }

  private static func IsFrozen(npc: ref<NPCPuppet>) -> Bool {
    return npc.HasIndividualTimeDilation(n"tandemAbsent");
  }

  private static func Thaw(npc: ref<NPCPuppet>) -> Void {
    if TandemVisibility.IsFrozen(npc) {
      npc.UnsetIndividualTimeDilation(n"None");
    }
  }

  private static func PartsOff(npc: ref<NPCPuppet>) -> array<ref<IComponent>> {
    let off: array<ref<IComponent>>;
    for component in npc.GetComponents() {
      let part = IsDefined(component as TargetingComponent) || IsDefined(component as SoundComponentBase) || IsDefined(component as VoicesetComponent) || IsDefined(component as RagdollComponent);
      if part && component.IsEnabled() {
        component.Toggle(false);
        ArrayPush(off, component);
      }
    }
    return off;
  }

  private func KeepParts(body: ref<GameObject>, off: array<ref<IComponent>>, scene: Bool, frozen: Bool) -> Void {
    for absent in this.m_absent {
      if absent.body == body {
        absent.frozen = frozen;
        absent.scene = scene;
        for component in off {
          ArrayPush(absent.parts, component);
        }
      }
    }
  }

  // One that left the list because the engine did not find its body (yet: one
  // just made; or a body on its way out): what we switched off of it is kept for
  // the next time that body is hidden or shown. Lost with the entry, its parts
  // read as off already: nobody could aim at it, or hear it, for good.
  private func KeepUnfound(absent: ref<TandemAbsentBody>, now: Float) -> Void {
    let i = ArraySize(this.m_unfound) - 1;
    while i >= 0 {
      if !IsDefined(this.m_unfound[i].body) || now - this.m_unfound[i].leftAt > 30.0 {
        ArrayErase(this.m_unfound, i);
      }
      i -= 1;
    }
    if ArraySize(absent.parts) > 0 && ArraySize(this.m_unfound) < 256 {
      absent.leftAt = now;
      ArrayPush(this.m_unfound, absent);
    }
  }

  // What was kept of this body so, taken.
  private func TakeUnfound(body: ref<GameObject>) -> array<wref<IComponent>> {
    let parts: array<wref<IComponent>>;
    let i = ArraySize(this.m_unfound) - 1;
    while i >= 0 {
      if this.m_unfound[i].body == body {
        for part in this.m_unfound[i].parts {
          ArrayPush(parts, part);
        }
        ArrayErase(this.m_unfound, i);
      }
      i -= 1;
    }
    return parts;
  }

  private func PartsBack(body: ref<GameObject>) -> Void {
    for component in this.TakeUnfound(body) {
      if IsDefined(component) {
        TandemVisibility.PartOn(component);
      }
    }
    for absent in this.m_absent {
      if absent.body == body {
        for component in absent.parts {
          if IsDefined(component) {
            TandemVisibility.PartOn(component);
          }
        }
        absent.wasOn = absent.parts;
        ArrayClear(absent.parts);
      }
    }
  }

  private static func PartOn(part: ref<IComponent>) -> Void {
    part.Toggle(true);
  }

  // The least of it: not drawn, an NPC not walked into (a body on its way out
  // of the world, on which as little as possible is to be switched).
  public static func Unseen(game: GameInstance, body: ref<GameObject>, gone: Bool, opt moves: Bool) -> Void {
    if !IsDefined(body) {
      return;
    }
    TandemElsewhere.HideBody(game, body, gone);
    let npc = body as NPCPuppet;
    if IsDefined(npc) {
      if gone {
        npc.DisableCollision();
      } else {
        npc.EnableCollision();
      }
    }
    let visibility = TandemVisibility.Get(game);
    if IsDefined(visibility) {
      visibility.NoteAbsent(body, gone, moves);
    }
  }

  // (test) What of an NPC is still switched on for our V, by its components.
  // Not its meshes: nothing reads TemporaryHide back (a screenshot does).
  public static func StillOn(npc: ref<ScriptedPuppet>) -> String {
    let on = "";
    for component in npc.GetComponents() {
      let known = IsDefined(component as TargetingComponent) || IsDefined(component as SoundComponentBase) || IsDefined(component as VoicesetComponent) || IsDefined(component as RagdollComponent) || IsDefined(component as InteractionComponent) || IsDefined(component as VisibleObjectComponent) || component == npc.GetHitRepresantationSlotComponent();
      if known && component.IsEnabled() {
        on += " " + NameToString(component.GetName());
      }
    }
    return Equals(on, "") ? "nothing on" : "still on:" + on;
  }

  private func NoteAbsent(body: ref<GameObject>, gone: Bool, moves: Bool) -> Void {
    let id = body.GetEntityID();
    let was: ref<TandemAbsentBody>;
    let i = ArraySize(this.m_absent) - 1;
    while i >= 0 {
      if this.m_absent[i].id == id {
        if this.m_absent[i].body == body {
          was = this.m_absent[i];
        }
        this.Drop(i);
      }
      i -= 1;
    }
    if IsDefined(was) {
      was.away = gone;
      this.PutBack(was, body);
      if !gone {
        ArrayPush(this.m_back, was);
        ArrayPush(this.m_backAt, this.m_now + 1.0);
      }
    }
    if gone {
      // (Asked again for the same body: the place it stood at first.)
      if !IsDefined(was) {
        was = new TandemAbsentBody();
        was.id = id;
        was.body = body;
        was.at = body.GetWorldPosition();
        was.away = true;
        was.parts = this.TakeUnfound(body);
        ArrayPush(this.m_new, was);
        ArrayPush(this.m_newAt, this.m_now + 1.0);
      }
      was.moves = moves;
      was.shown = false;
      ArrayPush(this.m_absent, was);
    }
  }

  // With no collision it may sink: back to where it stood, on each of its
  // turns too, as a lent one is looked for by where it is (npcs::Lend, and
  // the proxy within 3 m of it). Not one its owner moves.
  private func PutBack(absent: ref<TandemAbsentBody>, body: ref<GameObject>) -> Void {
    let here = body.GetWorldPosition();
    if absent.moves || absent.scene || absent.at.Z - here.Z <= 1.0 {
      return;
    }
    GameInstance.GetTeleportationFacility(this.m_game).Teleport(body, absent.at, TandemYawAngles(body.GetWorldYaw()));
    if !absent.sank {
      absent.sank = true;
      TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(absent.id)) sank \(absent.at.Z - here.Z) m while it is out of sight: put back (said once)");
    }
  }

  // (test, scenario npc-absent-armed) on the first of `gangers` (the `npc
  // hostile` ones) that holds a weapon: "absent near": its brain off,
  // left where it is (a teleport moves no NPC: research puppets.md);
  // "absent stand N": our V 5 m from it, facing it, from the Nth of twelve
  // sides on (0: the one it stands on) the first with ground and nothing
  // static between.
  // Then, on that one: "absent old": what holding
  // back an armed one was until 2026-12-24 (its brain off, Fade); "absent
  // on": out of the way (Absent); "absent off": back, its brain too;
  // "absent still": its time stopped, nothing else;
  // "absent look": where it is, its health, its state, its shots since the
  // last look, whether our V's view finds it; "absent probe": what of it our V's view finds, by switching its
  // parts off one by one until it is found no more; "absent clear": deleted;
  // "absent twin": another ganger put on its very spot, standing still;
  // "absent hits": the hits each took since, our V's rounds; "absent road X
  // Y Z": one there, out of the way, and how our V's car went over it.
  public func Command(command: String, player: ref<GameObject>, system: ref<TandemSystem>) -> Void {
    if Equals(command, "absent look") {
      this.TestLook(player);
      return;
    }
    if StrBeginsWith(command, "absent stand ") {
      this.TestStand(player, StringToInt(StrAfterFirst(command, "stand "), 0));
      return;
    }
    if Equals(command, "absent near") {
      this.TestNear(system);
    }
    if Equals(command, "absent twin") {
      this.TestTwin(system);
      return;
    }
    if StrBeginsWith(command, "absent road ") {
      this.TestRoad(StrAfterFirst(command, "road "), player, system);
      return;
    }
    if Equals(command, "absent hits") {
      let gun = ScriptedPuppet.GetWeaponRight(player);
      let twin = GameInstance.FindEntityByID(this.m_game, this.m_twin) as GameObject;
      let left = IsDefined(twin) ? GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(this.m_twin), gamedataStatPoolType.Health, true) : -1.0;
      TandemNative.Log(s"visibility: test: hits: \(this.m_testHits) on it, \(this.m_twinHits) on its twin (health \(left)), \(IsDefined(gun) ? WeaponObject.GetMagazineAmmoCount(gun) : 0u) round(s) in our V's magazine");
      this.m_testHits = 0;
      this.m_twinHits = 0;
      return;
    }
    if Equals(command, "absent probe") {
      this.TestProbe();
      return;
    }
    if Equals(command, "absent clear") {
      for id in this.m_testIds {
        TandemEntities.Delete(id);
      }
      if EntityID.IsDefined(this.m_twin) {
        TandemEntities.Delete(this.m_twin);
        this.m_twin = EntityID.FromHash(0ul);
      }
      TandemNative.Log(s"visibility: test: absent clear: \(ArraySize(this.m_testIds)) deleted");
      ArrayClear(this.m_testIds);
      return;
    }
    let count = 0;
    for id in this.m_testIds {
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(body) && !body.IsDead() {
        count += 1;
        if Equals(command, "absent off") {
          TandemVisibility.Absent(this.m_game, body, false);
          TandemProxies.Wake(body);
        } else {
          TandemProxies.Pacify(body);
          let reactions = body.GetStimReactionComponent();
          if IsDefined(reactions) {
            reactions.Toggle(false);
          }
        }
        let still = body as NPCPuppet;
        if Equals(command, "absent still") && IsDefined(still) {
          TandemVisibility.Freeze(still);
        }
        if Equals(command, "absent old") {
          TandemVisibility.Fade(this.m_game, body, false, 0.0);
        } else if Equals(command, "absent on") {
          TandemVisibility.Absent(this.m_game, body, true);
        }
      }
    }
    TandemNative.Log(s"visibility: test: \(command): \(count) armed npc(s)");
  }

  // (Its orders of `npc hostile` stop: TickHostileTests told it again every
  // 5 s whom to fight, brain off or not, instance a 2026-12-24.)
  private func TestNear(system: ref<TandemSystem>) -> Void {
    let gangers = system.m_testNpcs;
    if ArraySize(this.m_testIds) > 0 && IsDefined(GameInstance.FindEntityByID(this.m_game, this.m_testIds[0])) {
      return;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    ArrayClear(this.m_testIds);
    for id in gangers {
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if ArraySize(this.m_testIds) == 0 && IsDefined(body) && !body.IsDead() && IsDefined(transactions.GetItemInSlot(body, t"AttachmentSlots.WeaponRight")) {
        ArrayPush(this.m_testIds, id);
        ArrayRemove(system.m_testNpcs, id);
        ArrayRemove(system.m_testHostile, id);
      }
    }
  }

  // (Never told whom to fight, its brain off and its time stopped once here:
  // it stands where it came.)
  private func TestTwin(system: ref<TandemSystem>) -> Void {
    let body = ArraySize(this.m_testIds) > 0 ? GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as GameObject : null;
    if !IsDefined(body) {
      TandemNative.Log("visibility: test: none of them here");
      return;
    }
    // (Hidden the old way it would fight once hit, and leave the spot.)
    let held = body as NPCPuppet;
    if IsDefined(held) && !this.IsAbsent(held) {
      TandemVisibility.Freeze(held);
    }
    if EntityID.IsDefined(this.m_twin) {
      TandemEntities.Delete(this.m_twin);
    }
    this.m_twin = system.SpawnTestHostile(t"Character.kab_tyger_claws_biker1_ranged1_saratoga_ma", body.GetWorldPosition(), body.GetWorldOrientation(), true);
    ArrayRemove(system.m_testNpcs, this.m_twin);
    this.m_twinHeld = false;
  }

  // (test) One put at X Y Z on the road before our V's car, held and out of the
  // way as it comes; then our V's car over it (TickPass).
  private func TestRoad(place: String, player: ref<GameObject>, system: ref<TandemSystem>) -> Void {
    let words = StrSplit(place, " ");
    if ArraySize(words) < 3 {
      return;
    }
    let at = Vector4(StringToFloat(words[0], 0.0), StringToFloat(words[1], 0.0), StringToFloat(words[2], 0.0), 1.0);
    let id = system.SpawnTestHostile(t"Character.kab_tyger_claws_biker1_ranged1_saratoga_ma", at, player.GetWorldOrientation(), true);
    ArrayRemove(system.m_testNpcs, id);
    ArrayClear(this.m_testIds);
    ArrayPush(this.m_testIds, id);
    this.m_twin = EntityID.FromHash(0ul);
    this.m_testHits = 0;
    this.m_passNear = -1.0;
    this.m_pass = 1;
  }

  // The car's speed as it comes within 6 m, the lowest within 3 m, and as it
  // is 6 m off again.
  // script logic: a test's reading of our V's car.
  private func TickPass(player: ref<GameObject>) -> Void {
    if this.m_pass == 0 || ArraySize(this.m_testIds) == 0 {
      return;
    }
    let body = GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as NPCPuppet;
    if !IsDefined(body) || !body.IsAttached() {
      return;
    }
    if this.m_pass == 1 {
      this.m_pass = 2;
      TandemProxies.Pacify(body);
      TandemVisibility.Absent(this.m_game, body, true);
      this.m_passAt = body.GetWorldPosition();
      TandemNative.Log("visibility: test: one on the road, out of the way");
      return;
    }
    let car: wref<VehicleObject>;
    if !IsDefined(player) || !VehicleComponent.GetVehicle(this.m_game, player, car) || !IsDefined(car) {
      return;
    }
    let far = Vector4.Distance2D(car.GetWorldPosition(), body.GetWorldPosition());
    let speed = Vector4.Length(car.GetLinearVelocity());
    if this.m_pass == 2 && far <= 6.0 {
      this.m_pass = 3;
      this.m_passIn = speed;
      this.m_passLow = speed;
      this.m_passNear = far;
    } else if this.m_pass == 3 {
      this.m_passNear = MinF(this.m_passNear, far);
      if far <= 3.0 {
        this.m_passLow = MinF(this.m_passLow, speed);
      }
      if far > 6.0 {
        this.m_pass = 0;
        let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatPoolType.Health, true);
        TandemNative.Log(s"visibility: test: car past it: \(this.m_passNear) m at the nearest, \(this.m_passIn) m/s in, \(this.m_passLow) at the lowest, \(speed) out, \(this.m_testHits) hit(s), health \(health), state \(EnumInt(body.GetHighLevelStateFromBlackboard())), \(Vector4.Distance(body.GetWorldPosition(), this.m_passAt)) m from its place");
      }
    }
  }

  private func TickTwin() -> Void {
    if this.m_twinHeld || !EntityID.IsDefined(this.m_twin) || ArraySize(this.m_testIds) == 0 {
      return;
    }
    let twin = GameInstance.FindEntityByID(this.m_game, this.m_twin) as NPCPuppet;
    let body = GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as GameObject;
    if IsDefined(twin) && twin.IsAttached() && IsDefined(body) {
      this.m_twinHeld = true;
      TandemProxies.Pacify(twin);
      TandemVisibility.Freeze(twin);
      let at = twin.GetWorldPosition();
      TandemNative.Log(s"visibility: test: twin at \(at.X) \(at.Y) \(at.Z), \(Vector4.Distance(at, body.GetWorldPosition())) m from it");
    }
  }

  private func TestProbe() -> Void {
    let body = ArraySize(this.m_testIds) > 0 ? GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as GameObject : null;
    ArrayClear(this.m_probe);
    ArrayClear(this.m_probeOff);
    if !IsDefined(body) {
      TandemNative.Log("visibility: test: probe done: none of them here");
      return;
    }
    // (Not its meshes: hidden. The likely ones first.)
    let late: array<wref<IComponent>>;
    for component in body.GetComponents() {
      if component.IsEnabled() && !IsDefined(component as IVisualComponent) {
        if IsDefined(component as IPlacedComponent) || IsDefined(component as ScanningComponent) {
          ArrayPush(this.m_probe, component);
        } else {
          ArrayPush(late, component);
        }
      }
    }
    for component in late {
      ArrayPush(this.m_probe, component);
    }
    this.m_probeAt = this.m_now;
    TandemNative.Log(s"visibility: test: probe of \(ArraySize(this.m_probe)) part(s) still on");
  }

  private func TickProbe(now: Float) -> Void {
    if ArraySize(this.m_probe) == 0 || now < this.m_probeAt || ArraySize(this.m_testIds) == 0 {
      return;
    }
    this.m_probeAt = now + 0.3;
    let body = GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as GameObject;
    let viewed = GameInstance.GetTargetingSystem(this.m_game).GetLookAtObject(GetPlayer(this.m_game), false, false);
    let last: wref<IComponent> = null;
    if ArraySize(this.m_probeOff) > 0 {
      last = this.m_probeOff[ArraySize(this.m_probeOff) - 1];
    }
    let name = IsDefined(last) ? s"\(NameToString(last.GetName())) (\(NameToString(last.GetClassName())))" : "nothing";
    let part = GameInstance.GetTargetingSystem(this.m_game).GetLookAtComponent(GetPlayer(this.m_game), false, false);
    let hit = IsDefined(part) ? s"\(NameToString(part.GetName())) (\(NameToString(part.GetClassName())))" : "no part";
    if !IsDefined(body) || viewed != body || ArraySize(this.m_probe) == ArraySize(this.m_probeOff) {
      TandemNative.Log(s"visibility: test: probe done: \(viewed == body ? "found still, all off" : "found no more"), \(name) switched off last, of \(ArraySize(this.m_probeOff))");
      for component in this.m_probeOff {
        if IsDefined(component) {
          component.Toggle(true);
        }
      }
      ArrayClear(this.m_probe);
      ArrayClear(this.m_probeOff);
      return;
    }
    let next = this.m_probe[ArraySize(this.m_probeOff)];
    if IsDefined(next) {
      TandemNative.Log(s"visibility: test: probe: found by \(hit) with \(name) off; next \(NameToString(next.GetName())) (\(NameToString(next.GetClassName())))");
      next.Toggle(false);
    }
    ArrayPush(this.m_probeOff, next);
  }

  private func TestStand(player: ref<GameObject>, first: Int32) -> Void {
    let body = ArraySize(this.m_testIds) > 0 ? GameInstance.FindEntityByID(this.m_game, this.m_testIds[0]) as GameObject : null;
    if !IsDefined(body) {
      TandemNative.Log("visibility: test: none of them here");
      return;
    }
    let at = body.GetWorldPosition();
    let away = player.GetWorldPosition() - at;
    away.Z = 0.0;
    away.W = 0.0;
    away = Vector4.Normalize(away);
    let navigation = GameInstance.GetAINavigationSystem(this.m_game);
    let queries = GameInstance.GetSpatialQueriesSystem(this.m_game);
    let chest = Vector4(at.X, at.Y, at.Z + 0.9, 1.0);
    // Its side first, then round it: ground there, and nothing static between
    // (a container hid it, instance a 2026-12-24).
    let turn = first;
    while turn < 12 {
      let s = SinF(Cast<Float>(turn) * 0.5235988);
      let c = CosF(Cast<Float>(turn) * 0.5235988);
      let there = Vector4(at.X + (away.X * c - away.Y * s) * 5.0, at.Y + (away.X * s + away.Y * c) * 5.0, at.Z, 1.0);
      let ground = navigation.FindPointInSphereForCharacter(there, 1.0, player);
      if Equals(ground.status, worldNavigationRequestStatus.OK) {
        let to = ground.point;
        let hit: TraceResult;
        if !queries.SyncRaycastByCollisionGroup(Vector4(to.X, to.Y, to.Z + 1.6, 1.0), chest, n"Static", hit, true, false) || !TraceResult.IsValid(hit) {
          GameInstance.GetTeleportationFacility(this.m_game).Teleport(player, to, Vector4.ToRotation(at - to));
          TandemNative.Log(s"visibility: test: absent stand: our V to \(to.X) \(to.Y) \(to.Z), 5 m from it at \(at.X) \(at.Y) \(at.Z), try \(turn)");
          return;
        }
      }
      turn += 1;
    }
    TandemNative.Log("visibility: test: absent stand: no open ground 5 m round it");
  }

  private func TestLook(player: ref<GameObject>) -> Void {
    let best: ref<ScriptedPuppet>;
    let bestAt = 1000.0;
    let here = player.GetWorldPosition();
    for id in this.m_testIds {
      let body = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(body) {
        let far = Vector4.Distance(here, body.GetWorldPosition());
        if far < bestAt {
          best = body;
          bestAt = far;
        }
      }
    }
    if !IsDefined(best) {
      TandemNative.Log("visibility: test: none of them here");
      return;
    }
    let at = best.GetWorldPosition();
    let health = GameInstance.GetStatPoolsSystem(this.m_game).GetStatPoolValue(Cast<StatsObjectID>(best.GetEntityID()), gamedataStatPoolType.Health, true);
    let viewed = GameInstance.GetTargetingSystem(this.m_game).GetLookAtObject(player, false, false);
    let part = GameInstance.GetTargetingSystem(this.m_game).GetLookAtComponent(player, false, false);
    let hit = viewed == best && IsDefined(part) ? s" by \(NameToString(part.GetName())) (\(NameToString(part.GetClassName())))" : "";
    let shots = this.m_testShots;
    this.m_testShots = 0;
    TandemNative.Log(s"visibility: test: at \(at.X) \(at.Y) \(at.Z), \(bestAt) m off, state \(EnumInt(best.GetHighLevelStateFromBlackboard())), \(shots) shot(s) since, health \(health)\(best.HasIndividualTimeDilation(n"tandemAbsent") ? ", its time stopped" : "")\(this.InScene(best.GetEntityID()) ? ", in a scene" : ""), our V's view \(viewed == best ? "finds it" : "does not find it")\(hit), \(TandemVisibility.StillOn(best))");
  }

  // Out of the list: what was to be hidden again for it (HideNew) is not. One
  // dropped as the engine did not find its body yet came back as another, was shown,
  // and was hidden for good by the first one's last turn (a street rider nobody
  // saw, 2026-12-27).
  private func Drop(i: Int32) -> Void {
    this.m_absent[i].away = false;
    ArrayErase(this.m_absent, i);
    this.m_looks.Erased(i);
    this.m_hides.Erased(i);
  }

  // Its body while it is this one's still. (Not one waiting to be deleted: its
  // scene may be detaching it, and TandemHiding has it from there.)
  private func Here(absent: ref<TandemAbsentBody>) -> ref<GameObject> {
    let body = GameInstance.FindEntityByID(this.m_game, absent.id) as GameObject;
    return IsDefined(body) && absent.body == body && !TandemWheels.BodyLeaving(absent.id) ? body : null;
  }

  // What must not wait (a scene that needs one, its time) and what is dear (its
  // meshes: each of its parts and of what it wears) each have a round of their
  // own: in one, a body each tenth of a second, a scene was without its NPC for
  // as many tenths as bodies were hidden, riders waiting for a seat with them.
  private func HideAbsentAgain(now: Float) -> Void {
    this.LookAfter(now);
    this.HideInTurn(now);
  }

  // Ours out of the way, each once a second up to 200 bodies (7 a tick at
  // most): its part in a scene, its time, its place. The others' (`moves`) have
  // none of these: passed over.
  private func LookAfter(now: Float) -> Void {
    let due = this.m_looks.Due(now, ArraySize(this.m_absent), 200);
    while due > 0 && ArraySize(this.m_absent) > 0 {
      due -= 1;
      if this.m_looks.next >= ArraySize(this.m_absent) {
        this.m_looks.next = 0;
      }
      let absent = this.m_absent[this.m_looks.next];
      // (First: one that leaves its place in the list for its end moves the
      // turn back to the one after it.)
      this.m_looks.next += 1;
      if !absent.moves {
        this.LookAt(absent, now);
      }
    }
  }

  private func LookAt(absent: ref<TandemAbsentBody>, now: Float) -> Void {
    let body = this.Here(absent);
    let npc = body as NPCPuppet;
    if !IsDefined(body) || IsDefined(npc) && this.PlaysAPart(absent, npc, now) {
      return;
    }
    if absent.frozen && IsDefined(npc) {
      this.KeepStill(absent, npc);
    }
    this.PutBack(absent, body);
  }

  // A mesh put on or streamed in later is drawn: each hidden again in turn,
  // once a second up to 30 bodies, 30 a second past that, one a tick at most.
  // One just hidden goes first. One gone from the world is dropped: its id may
  // come back as another body.
  private func HideInTurn(now: Float) -> Void {
    // (The turn it takes is made up for on the next tick: Due.)
    if this.HideNew(now) {
      return;
    }
    let due = this.m_hides.Due(now, ArraySize(this.m_absent), 30);
    while due > 0 && ArraySize(this.m_absent) > 0 {
      due -= 1;
      if this.m_hides.next >= ArraySize(this.m_absent) {
        this.m_hides.next = 0;
      }
      let absent = this.m_absent[this.m_hides.next];
      let body = this.Here(absent);
      if !IsDefined(body) {
        this.KeepUnfound(absent, now);
        this.Drop(this.m_hides.next);
      } else {
        this.m_hides.next += 1;
        if !absent.shown {
          TandemElsewhere.HideBody(this.m_game, body, true);
        }
      }
    }
  }

  // Its clothes and its weapon come in the first seconds: hidden again 1, 2
  // and 3 s after it was, however many others are. One a tick. (All wait as
  // long: the first in the list is the first due.)
  private func HideNew(now: Float) -> Bool {
    if ArraySize(this.m_new) == 0 || now < this.m_newAt[0] {
      return false;
    }
    let absent = this.m_new[0];
    ArrayErase(this.m_new, 0);
    ArrayErase(this.m_newAt, 0);
    let body = this.Here(absent);
    if !absent.away || absent.shown || !IsDefined(body) {
      return false;
    }
    TandemElsewhere.HideBody(this.m_game, body, true);
    absent.turns += 1;
    if absent.turns < 3 {
      ArrayPush(this.m_new, absent);
      ArrayPush(this.m_newAt, now + 1.0);
    }
    return true;
  }

  public func Find(player: Uint32) -> ref<TandemHiddenPuppet> {
    for hidden in this.m_hidden {
      if hidden.player == player {
        return hidden;
      }
    }
    return null;
  }

  private func BodyOf(player: Uint32) -> ref<GameObject> {
    let system = GameInstance.GetScriptableSystemsContainer(this.m_game).Get(n"TandemSystem") as TandemSystem;
    return IsDefined(system) ? system.PuppetOf(player) : null;
  }

  public func Add(player: Uint32, reason: CName, fade: Float) -> Void {
    let hidden = this.Find(player);
    if !IsDefined(hidden) {
      hidden = new TandemHiddenPuppet();
      hidden.player = player;
      ArrayPush(this.m_hidden, hidden);
    }
    if ArrayContains(hidden.reasons, reason) {
      return;
    }
    ArrayPush(hidden.reasons, reason);
    if ArraySize(hidden.reasons) == 1 {
      let body = this.BodyOf(player);
      if IsDefined(body) {
        TandemVisibility.Fade(this.m_game, body, false, fade);
        hidden.body = body.GetEntityID();
      }
      hidden.hardAt = this.m_now + fade;
      TandemNative.Log(s"visibility: player \(player)'s puppet hidden (\(NameToString(reason)))");
    } else {
      TandemNative.Log(s"visibility: player \(player)'s puppet also hidden for \(NameToString(reason))");
    }
  }

  public func Remove(player: Uint32, reason: CName, fade: Float) -> Void {
    let hidden = this.Find(player);
    if !IsDefined(hidden) || !ArrayContains(hidden.reasons, reason) {
      return;
    }
    ArrayRemove(hidden.reasons, reason);
    if ArraySize(hidden.reasons) > 0 {
      TandemNative.Log(s"visibility: player \(player)'s puppet no longer hidden for \(NameToString(reason)), still for \(NameToString(hidden.reasons[0]))");
      return;
    }
    TandemGlitch.Shown(this.m_game, player);
    this.Reveal(hidden, fade);
    ArrayRemove(this.m_hidden, hidden);
    TandemNative.Log(s"visibility: player \(player)'s puppet shown (\(NameToString(reason)) over)");
  }

  private func Reveal(hidden: ref<TandemHiddenPuppet>, fade: Float) -> Void {
    let body = this.BodyOf(hidden.player);
    if IsDefined(body) {
      TandemElsewhere.HideBody(this.m_game, body, false);
      TandemVisibility.Fade(this.m_game, body, true, fade);
    }
  }

  // The animation system's fade, on the body and on what it wears and
  // holds (item entities of their own: a fade of the body alone left its
  // clothes in the air until the meshes went).
  public static func Fade(game: GameInstance, body: ref<GameObject>, visible: Bool, time: Float) -> Void {
    GameObject.ToggleForcedVisibilityInAnimSystemEvent(body, n"tandem_hidden", visible, time);
    let transactions = GameInstance.GetTransactionSystem(game);
    let slots = TandemOutfit.Slots();
    ArrayPush(slots, t"AttachmentSlots.WeaponRight");
    ArrayPush(slots, t"AttachmentSlots.WeaponLeft");
    for slot in slots {
      let item = transactions.GetItemInSlot(body, slot);
      if IsDefined(item) {
        GameObject.ToggleForcedVisibilityInAnimSystemEvent(item, n"tandem_hidden", visible, time);
      }
    }
  }

  // Every frame (TandemSystem.Tick): faded puppets lose their meshes, a
  // puppet built again is hidden again.
  public func Tick(now: Float, system: ref<TandemSystem>) -> Void {
    this.m_now = now;
    this.HideAbsentAgain(now);
    this.CheckBack(now);
    this.TickProbe(now);
    this.TickTwin();
    this.TickPass(GetPlayer(this.m_game));
    for hidden in this.m_hidden {
      let body = system.PuppetOf(hidden.player);
      if IsDefined(body) {
        if body.GetEntityID() != hidden.body {
          hidden.body = body.GetEntityID();
          TandemVisibility.Fade(this.m_game, body, false, 0.0);
        }
        if now >= hidden.hardAt {
          TandemElsewhere.HideBody(this.m_game, body, true);
        }
      }
    }
  }

  // The player left: its puppet is gone, and so are its reasons.
  public func Forget(player: Uint32) -> Void {
    let hidden = this.Find(player);
    if IsDefined(hidden) {
      ArrayRemove(this.m_hidden, hidden);
    }
  }

  // We leave the session (System.reds EndSession): as at its end, in a world
  // that stays.
  public static func Leave(visibility: ref<TandemVisibility>, worldStays: Bool) -> Void {
    if IsDefined(visibility) && worldStays {
      visibility.End();
    }
  }

  // The session ended: nothing stays hidden.
  public func End() -> Void {
    for hidden in this.m_hidden {
      this.Reveal(hidden, 0.0);
    }
    // (Ours held back were shown by Npcs.reds ShowHeldBack before: any left
    // here would stay out of the way for good. One that died there too. Not
    // one waiting to be deleted: it would be seen again while it waits.)
    let left: array<ref<GameObject>>;
    let own: array<Bool>;
    for absent in this.m_absent {
      let body = GameInstance.FindEntityByID(this.m_game, absent.id) as GameObject;
      if IsDefined(body) && absent.body == body && !TandemWheels.BodyLeaving(absent.id) {
        ArrayPush(own, !absent.moves);
        ArrayPush(left, body);
      }
    }
    let i = 0;
    while i < ArraySize(left) {
      TandemVisibility.Absent(this.m_game, left[i], false);
      let npc = left[i] as ScriptedPuppet;
      if own[i] && IsDefined(npc) && !npc.IsDead() {
        TandemProxies.Wake(npc);
      }
      i += 1;
    }
    if ArraySize(left) > 0 {
      TandemNative.Log(s"visibility: the session is over, \(ArraySize(left)) npc(s) out of the way are back");
    }
    if ArraySize(this.m_hidden) > 0 {
      TandemNative.Log(s"visibility: the session is over, \(ArraySize(this.m_hidden)) puppet(s) shown");
    }
    ArrayClear(this.m_hidden);
  }
}
