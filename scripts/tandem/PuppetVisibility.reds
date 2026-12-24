// Why each remote player's puppet is hidden: one set of reasons per puppet,
// so that one feature never shows what another hid (docs/architecture/elsewhere.md,
// other worlds). Reasons: n"private" (our private scene, Story.reds),
// n"elsewhere" (another world, ours or theirs, Elsewhere.reds), n"noseat"
// (no free seat in a car here, System.reds), n"nolook" (no body look yet:
// clothes alone are never shown, System.reds StandIn).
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
}

@addMethod(ScriptedPuppet)
public final func TandemInteractions() -> ref<InteractionComponent> {
  return this.m_interactionComponent;
}

public class TandemVisibility {
  private let m_game: GameInstance;
  private let m_now: Float;
  private let m_hidden: array<ref<TandemHiddenPuppet>>;
  // The NPC bodies Absent holds, hidden again in turn.
  private let m_absent: array<ref<TandemAbsentBody>>;
  private let m_absentNext: Int32;
  private let m_absentAt: Float;
  // (test) Those of "absent old" and "absent on".
  private let m_testIds: array<EntityID>;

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

  // Hidden for any reason, or for this one.
  public static func IsHidden(game: GameInstance, player: Uint32) -> Bool {
    let visibility = TandemVisibility.Get(game);
    return IsDefined(visibility) && IsDefined(visibility.Find(player));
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
    this.m_absentNext = 0;
    this.m_absentAt = 0.0;
  }

  // An NPC's body that stays in the world though nobody is to meet it (ours
  // held back, a proxy behind one of ours lent to our V): not drawn, and
  // neither walked into, aimed at, hit, scanned, seen by other NPCs nor
  // talked to. Fade alone does none of it (top of this file). `talk` keeps its
  // interactions (one a scene holds: its talk choice must outlast this,
  // npcs::Lend shows it again before our V is near enough). Its brain, senses
  // and reactions are the caller's (TandemProxies.Pacify). Undone by `gone`
  // false: what vanilla keeps off on one that lies stays off (Wake).
  public static func Absent(game: GameInstance, body: ref<GameObject>, gone: Bool, opt talk: Bool) -> Void {
    if !IsDefined(body) {
      return;
    }
    TandemVisibility.Unseen(game, body, gone);
    let npc = body as NPCPuppet;
    if IsDefined(npc) {
      let visible = npc.GetVisibleObjectComponent();
      if IsDefined(visible) && (gone || !npc.IsIncapacitated() && !ScriptedPuppet.IsUnconscious(npc)) {
        visible.Toggle(!gone);
      }
      let hits = npc.GetHitRepresantationSlotComponent();
      if IsDefined(hits) {
        hits.Toggle(!gone);
      }
      let talks = npc.TandemInteractions();
      if IsDefined(talks) && !(gone && talk) {
        talks.Toggle(!gone);
      }
    }
    // The aim, the aim assist, the look-at and the scanner go by these
    // (vanilla: DisableTargetingEffector).
    let targeting = new ToggleTargetingComponentsEvent();
    targeting.toggle = !gone;
    body.QueueEvent(targeting);
  }

  // The least of it: not drawn, an NPC not walked into (a body on its way out
  // of the world, on which as little as possible is to be switched).
  public static func Unseen(game: GameInstance, body: ref<GameObject>, gone: Bool) -> Void {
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
      visibility.NoteAbsent(body, gone);
    }
  }

  // (test) What of an NPC is still switched on for our V, by its components.
  // Not its meshes: nothing reads TemporaryHide back (a screenshot does).
  public static func StillOn(npc: ref<ScriptedPuppet>) -> String {
    let on = "";
    for component in npc.GetComponents() {
      let known = IsDefined(component as TargetingComponent) || IsDefined(component as InteractionComponent) || IsDefined(component as VisibleObjectComponent) || component == npc.GetHitRepresantationSlotComponent();
      if known && component.IsEnabled() {
        on += " " + NameToString(component.GetName());
      }
    }
    return Equals(on, "") ? "nothing on" : "still on:" + on;
  }

  private func NoteAbsent(body: ref<GameObject>, gone: Bool) -> Void {
    let id = body.GetEntityID();
    let i = ArraySize(this.m_absent) - 1;
    while i >= 0 {
      if this.m_absent[i].id == id {
        let was = this.m_absent[i];
        ArrayErase(this.m_absent, i);
        // With no collision it may have sunk: back to where it stood.
        let here = body.GetWorldPosition();
        if !gone && was.body == body && was.at.Z - here.Z > 1.0 {
          GameInstance.GetTeleportationFacility(this.m_game).Teleport(body, was.at, TandemYawAngles(body.GetWorldYaw()));
          TandemNative.Log(s"visibility: npc \(EntityID.ToDebugString(id)) had sunk \(was.at.Z - here.Z) m while it was out of sight: put back");
        }
      }
      i -= 1;
    }
    if gone {
      let absent = new TandemAbsentBody();
      absent.id = id;
      absent.body = body;
      absent.at = body.GetWorldPosition();
      ArrayPush(this.m_absent, absent);
    }
  }

  // (test, scenario npc-absent-armed) on every living NPC that holds a weapon
  // within 30 m of our V:
  // "absent old": what holding back an armed one was until 2026-12-24 (its
  // brain off, Fade); "absent on": out of the way (Absent), those of before
  // if there are any; "absent off": back; "absent look": the nearest of them,
  // where, its health, whether our V's view finds it.
  public func Command(command: String, player: ref<GameObject>) -> Void {
    if Equals(command, "absent look") {
      this.TestLook(player);
      return;
    }
    let transactions = GameInstance.GetTransactionSystem(this.m_game);
    let bodies: array<ref<ScriptedPuppet>>;
    for id in this.m_testIds {
      let known = GameInstance.FindEntityByID(this.m_game, id) as ScriptedPuppet;
      if IsDefined(known) && !known.IsDead() {
        ArrayPush(bodies, known);
      }
    }
    if ArraySize(bodies) == 0 && !Equals(command, "absent off") {
      for npc in player.GetNPCsAroundObject(30.0) {
        if IsDefined(npc) && !npc.IsDead() && (IsDefined(transactions.GetItemInSlot(npc, t"AttachmentSlots.WeaponRight")) || IsDefined(transactions.GetItemInSlot(npc, t"AttachmentSlots.WeaponLeft"))) {
          ArrayPush(bodies, npc);
        }
      }
    }
    ArrayClear(this.m_testIds);
    for body in bodies {
      if Equals(command, "absent old") {
        TandemProxies.Pacify(body);
        TandemVisibility.Fade(this.m_game, body, false, 0.0);
      } else {
        TandemVisibility.Absent(this.m_game, body, Equals(command, "absent on"));
      }
      if !Equals(command, "absent off") {
        ArrayPush(this.m_testIds, body.GetEntityID());
      }
    }
    TandemNative.Log(s"visibility: test: \(command): \(ArraySize(bodies)) armed npc(s)");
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
    TandemNative.Log(s"visibility: test: at \(at.X) \(at.Y) \(at.Z), \(bestAt) m off, health \(health), our V's view \(viewed == best ? "finds it" : "does not find it"), \(TandemVisibility.StillOn(best))");
  }

  // A mesh put on or streamed in later is drawn: each absent body hidden
  // again in turn, one at a time (ten a second at most, each once a second at
  // most), so that many cost what a few do. One gone from the world is
  // dropped: its id may come back as another body.
  private func HideAbsentAgain(now: Float) -> Void {
    let count = ArraySize(this.m_absent);
    if count == 0 || now < this.m_absentAt {
      return;
    }
    this.m_absentAt = now + MaxF(0.1, 1.0 / Cast<Float>(count));
    if this.m_absentNext >= count {
      this.m_absentNext = 0;
    }
    let absent = this.m_absent[this.m_absentNext];
    let body = GameInstance.FindEntityByID(this.m_game, absent.id) as GameObject;
    if IsDefined(body) && absent.body == body {
      TandemElsewhere.HideBody(this.m_game, body, true);
      this.m_absentNext += 1;
    } else {
      ArrayErase(this.m_absent, this.m_absentNext);
    }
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

  // The session ended: nothing stays hidden.
  public func End() -> Void {
    for hidden in this.m_hidden {
      this.Reveal(hidden, 0.0);
    }
    if ArraySize(this.m_hidden) > 0 {
      TandemNative.Log(s"visibility: the session is over, \(ArraySize(this.m_hidden)) puppet(s) shown");
    }
    ArrayClear(this.m_hidden);
  }
}
