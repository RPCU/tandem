// Grapples, takedowns, finishers and carried bodies in a shared world
// (docs/architecture/world.md, "The second player acts on the world too").
//
// The host's NPCs are the host's: a player who grabs, takes down, finishes,
// carries, throws or disposes of one plays its own side at once (its V's
// animation, on its proxy: native feel) and asks the host (NpcAction). The
// host validates it (the NPC is still there and alive, nobody else holds it,
// the finisher's health condition still holds), answers the asker
// (NpcActionReply) and plays the NPC's side on the real one with that
// player's puppet (the same takedown game effect, the same mount on the
// shoulder), then tells everyone who holds it (NpcHold) so every other game
// puts its proxy in the same grapple or on the same shoulder. A refused grab
// ends on the guest the way vanilla's failed grapples do: the NPC breaks free
// (GrappleBreakFreeDecisions). Vanilla references: final.reds, see
// docs/research/engine-knowledge.md §13.17.

public class TandemHeldNpc {
  public let npc: Uint32;
  // The holder (a player id), how (NpcHoldKind: 1 grappled, 2 carried,
  // 3 takedown, 4 finisher) and the animation's name.
  public let player: Uint32;
  public let how: Int32;
  public let name: CName;
  public let since: Float;
  // Host: placed in front of the holder each tick (the workspot did not take).
  public let followed: Bool;
  public let mounted: Bool;
  // Grappled the game's way: mounted on its holder's `grapple` slot (the
  // real NPC on its owner, a proxy elsewhere).
  public let grappled: Bool;
  // A takedown's or finisher's body was seen in the animation's workspot:
  // the hold ends when it leaves it.
  public let worked: Bool;
  // Host: the outcome still owed when the animation ends (3 kill, 4 knock
  // out, 6 finisher kill, 0 none) and when; then the hold ends.
  public let outcome: Int32;
  public let endAt: Float;
  public let checked: Bool;
}

// Our V's takedown action (TandemTakedowns.OurAction), or a refused grab
// to forget, queued by a wrap for the tick (TandemObjectKind.Takedown).
public class TandemTakedownNews {
  // held: by the queue, until the tick takes it (a frame at most)
  public let actor: ref<GameObject>;
  // held: as the actor
  public let target: ref<GameObject>;
  public let kind: Int32;
  public let name: CName;
  public let record: TweakDBID;
  public let entity: EntityID;
  public let amount: Float;
  public let direction: Vector4;
  public let clearRefused: Bool;
  // The end of a state machine that held the NPC (OurLetGo): acted on only
  // if our V still holds it that way on the tick (1 grappled, 2 carried).
  public let stillHeld: Int32;
}

public class TandemTakedowns extends ScriptableSystem {
  private let m_you: Uint32;
  private let m_now: Float;
  private let m_held: array<ref<TandemHeldNpc>>;
  // Guest: grabs the host refused (the grapple breaks free), and proxies
  // whose controller comes back at a given time.
  private let m_refused: array<Uint32>;
  private let m_unholdAt: array<Float>;
  private let m_unholdNpc: array<Uint32>;
  // Guest: deaths the host announced while our takedown still plays.
  private let m_deferredNpc: array<Uint32>;
  private let m_deferredKiller: array<Uint32>;
  private let m_deferredPool: array<Bool>;
  private let m_deferredAt: array<Float>;
  private let m_flushing: Bool;
  // Host: disposed bodies announced as gone for good once in the container.
  private let m_disposedNpc: array<Uint32>;
  private let m_disposedBy: array<Uint32>;
  private let m_disposedAt: array<Float>;
  // The puppets whose body was looked at as it came (ProbePuppets), and
  // those with the slot vanilla mounts a grappled NPC on.
  private let m_probed: array<Uint32>;
  private let m_slotted: array<Uint32>;
  // (test) cmd takedown mount: the body mounted, on whose puppet, read at.
  private let m_testBody: wref<NPCPuppet>;
  private let m_testPlayer: Uint32;
  private let m_testAt: Float;

  public static func Get(game: GameInstance) -> ref<TandemTakedowns> {
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemTakedowns") as TandemTakedowns;
  }

  // ---- shared helpers ----

  private func System() -> ref<TandemSystem> {
    return GameInstance.GetScriptableSystemsContainer(this.GetGameInstance()).Get(n"TandemSystem") as TandemSystem;
  }

  private func Npcs() -> ref<TandemNpcs> {
    let system = this.System();
    return IsDefined(system) ? system.NpcsSync() : null;
  }

  // The session id of a shared NPC (host: ours; guest: a proxy, dead or not).
  public func NpcOf(target: wref<GameObject>) -> Uint32 {
    let npcs = this.Npcs();
    if !IsDefined(target) || !IsDefined(npcs) || this.m_you == 0u {
      return 0u;
    }
    return npcs.NpcOf(target.GetEntityID());
  }

  public static func ProxyEntity(game: GameInstance, npc: Uint32) -> EntityID {
    let system = GameInstance.GetScriptableSystemsContainer(game).Get(n"TandemSystem") as TandemSystem;
    let npcs = IsDefined(system) ? system.NpcsSync() : null;
    let none = EntityID.FromHash(0ul);
    return IsDefined(npcs) ? npcs.EntityOf(npc) : none;
  }

  private func BodyOf(npc: Uint32) -> ref<NPCPuppet> {
    let npcs = this.Npcs();
    if !IsDefined(npcs) {
      return null;
    }
    return GameInstance.FindEntityByID(this.GetGameInstance(), npcs.EntityOf(npc)) as NPCPuppet;
  }

  private func PuppetOf(player: Uint32) -> ref<GameObject> {
    let system = this.System();
    return IsDefined(system) ? system.PuppetOf(player) : null;
  }

  private func Find(npc: Uint32) -> ref<TandemHeldNpc> {
    for held in this.m_held {
      if held.npc == npc {
        return held;
      }
    }
    return null;
  }

  private func Forget(npc: Uint32) -> Void {
    let kept: array<ref<TandemHeldNpc>>;
    for held in this.m_held {
      if held.npc != npc {
        ArrayPush(kept, held);
      }
    }
    this.m_held = kept;
  }

  private func Hold(npc: Uint32, player: Uint32, how: Int32, name: CName) -> ref<TandemHeldNpc> {
    let held = this.Find(npc);
    if !IsDefined(held) {
      held = new TandemHeldNpc();
      held.npc = npc;
      ArrayPush(this.m_held, held);
    }
    held.player = player;
    held.how = how;
    held.name = name;
    held.since = this.m_now;
    held.outcome = 0;
    held.endAt = 0.0;
    held.checked = false;
    held.worked = false;
    return held;
  }

  public static func KindName(kind: Int32) -> String {
    return TandemTakedownRules.KindName(kind);
  }

  // Our V's side of a takedown on a shared NPC, seen by the wraps below:
  // our V's state machines (V's update job) and the devices' events (job
  // threads). Queued for the tick, which acts on it (Act; research
  // engine/re.md §13.229); the actor and the target are held until then.
  public func OurAction(actor: ref<GameObject>, target: ref<GameObject>, kind: Int32, name: CName, record: TweakDBID, entity: EntityID, amount: Float, direction: Vector4) -> Void {
    let news = new TandemTakedownNews();
    news.actor = actor;
    news.target = target;
    news.kind = kind;
    news.name = name;
    news.record = record;
    news.entity = entity;
    news.amount = amount;
    news.direction = direction;
    TandemStreaming.QueueObject(TandemObjectKind.Takedown(), news, 0.0, 0.0);
  }

  // Our V's grapple or carry state machine cleaned up (the wraps below, V's
  // update job): whatever ended it, the NPC is let go. Said only if our V
  // still holds it that way when the tick reads it: the ends vanilla names
  // (a break free, a release, a takedown, a drop, a throw, a disposal) were
  // said by their own wraps and changed or ended the hold before; what is
  // left is an end with no state of its own (our V downed or killed, a
  // forced drop by a scene, a device or a status effect, a shove, a fall).
  // Unsaid, the owner kept the NPC in our puppet's arms or on its shoulder
  // until our game left (HostKeep ends a grapple or a carry only then).
  public func OurLetGo(actor: ref<GameObject>, target: ref<GameObject>, how: Int32) -> Void {
    let news = new TandemTakedownNews();
    news.actor = actor;
    news.target = target;
    news.kind = how == 1 ? 2 : 8;
    news.name = n"tandem_cleanup";
    news.record = TDBID.None();
    news.entity = EntityID.FromHash(0ul);
    news.amount = 0.0;
    news.direction = Vector4(0.0, 0.0, 0.0, 0.0);
    news.stillHeld = how;
    TandemStreaming.QueueObject(TandemObjectKind.Takedown(), news, 0.0, 0.0);
  }

  // The break-free of a grab the host refused (GrappleBreakFreeEvents):
  // the refusal is forgotten on the tick.
  public func QueueClearRefused(target: ref<GameObject>) -> Void {
    let news = new TandemTakedownNews();
    news.target = target;
    news.clearRefused = true;
    TandemStreaming.QueueObject(TandemObjectKind.Takedown(), news, 0.0, 0.0);
  }

  // The tick: what OurAction and QueueClearRefused queued, in order.
  private func Drain(news: array<TandemQueuedObject>) -> Void {
    for queued in news {
      let one = queued.object as TandemTakedownNews;
      if IsDefined(one) {
        if one.clearRefused {
          this.ClearRefused(one.target);
        } else if one.stillHeld == 0 || this.IsOurs(one.target, one.stillHeld) {
          // (A clean-up whose end was said already, or whose hold became
          // another, a takedown's animation or a throw, lets nothing go.)
          this.Act(one.actor, one.target, one.kind, one.name, one.record, one.entity, one.amount, one.direction);
        }
      }
    }
  }

  // A guest asks the host; the host, which owns the NPC, tells everyone.
  public func Act(actor: wref<GameObject>, target: wref<GameObject>, kind: Int32, name: CName, record: TweakDBID, entity: EntityID, amount: Float, direction: Vector4) -> Void {
    let player = GetPlayer(this.GetGameInstance());
    if !IsDefined(actor) || !IsDefined(player) || actor != player {
      return;
    }
    let npc = this.NpcOf(target);
    if npc == 0u {
      return;
    }
    if this.Owns(npc) {
      this.HostOwnAction(npc, kind, name);
      return;
    }
    if kind == 1 && ArrayContains(this.m_refused, npc) {
      // A refusal of an earlier grab whose break free never played (our V
      // left the grapple first): this grab is asked afresh.
      ArrayRemove(this.m_refused, npc);
    }
    TandemNative.SendNpcAction(npc, kind, name, record, entity, amount, direction);
    TandemNative.Log(s"takedowns: our \(TandemTakedowns.KindName(kind)) on \(npc) sent to the host");
    let puppet = TandemNative.NpcPuppetId(npc);
    let how = TandemTakedownRules.GuestHold(kind);
    if how != 0 {
      // Our V places the proxy now (the grapple, the shoulder, the throw).
      TandemNative.HoldPuppet(puppet, true);
      this.Hold(npc, this.m_you, how, name);
    } else {
      // Let go: the host's position takes over again once it has landed.
      this.Forget(npc);
      this.UnholdLater(npc, 1.5);
    }
  }

  private func UnholdLater(npc: Uint32, delay: Float) -> Void {
    ArrayPush(this.m_unholdNpc, npc);
    ArrayPush(this.m_unholdAt, this.m_now + delay);
  }

  // Guest: the host refused this grab; the grapple's break-free decision
  // asks (GrappleBreakFreeDecisions below).
  public func Refused(target: wref<GameObject>) -> Bool {
    let npc = this.NpcOf(target);
    return npc != 0u && ArrayContains(this.m_refused, npc);
  }

  public func ClearRefused(target: wref<GameObject>) -> Bool {
    let npc = this.NpcOf(target);
    if npc != 0u && ArrayContains(this.m_refused, npc) {
      ArrayRemove(this.m_refused, npc);
      return true;
    }
    return false;
  }

  // Someone holds or animates this NPC now (Outcomes.reds: a knock-out
  // then leaves laying it down to the takedown).
  public func Holds(npc: Uint32) -> Bool {
    return IsDefined(this.Find(npc));
  }

  public func IsOurs(target: wref<GameObject>, how: Int32) -> Bool {
    let held = this.Find(this.NpcOf(target));
    return IsDefined(held) && held.player == this.m_you && held.how == how;
  }

  // Guest: the host's NPC died while our own takedown of its proxy still
  // plays: the proxy dies the game's way once the animation is over
  // (TandemNpcs.Die asks). One only in our arms (a partner's shot, 1) dies at
  // once: it stood alive there until 6 s after our grab.
  public func DefersDeath(npc: Uint32, killer: Uint32, pool: Bool) -> Bool {
    if this.m_flushing || this.Owns(npc) {
      return false;
    }
    let held = this.Find(npc);
    if !IsDefined(held) || held.player != this.m_you || held.how == 1 || this.m_now - held.since > 6.0 {
      return false;
    }
    ArrayPush(this.m_deferredNpc, npc);
    ArrayPush(this.m_deferredKiller, killer);
    ArrayPush(this.m_deferredPool, pool);
    ArrayPush(this.m_deferredAt, held.since + 6.0);
    return true;
  }

  // Its owner said it died, and our takedown of it still plays (DefersDeath).
  public func DeathWaits(npc: Uint32) -> Bool {
    return ArrayContains(this.m_deferredNpc, npc);
  }

  // ---- every frame ----

  public func Tick(now: Float, you: Uint32) -> Void {
    this.m_now = now;
    // Out of a session, what the wraps queued is nobody's business.
    let news = TandemStreaming.TakeObjects(TandemObjectKind.Takedown());
    if you == 0u {
      if this.m_you != 0u {
        this.EndSession();
      }
      return;
    }
    this.m_you = you;
    this.Drain(news);
    for event in TandemNative.TakeNpcActions() {
      if event.kind == 1 {
        this.OnRequest(event);
      } else if event.kind == 2 {
        this.OnReply(event);
      } else if event.kind == 3 {
        this.OnHold(event);
      } else if event.kind == 4 {
        TandemReactions.OnCue(this.GetGameInstance(), event.npc, event.action);
      }
    }
    this.ProbePuppets();
    // The NPCs we run, then the proxies we show (each skips the other's).
    this.HostTick();
    this.GuestTick();
    if this.m_testAt > 0.0 && now >= this.m_testAt {
      this.TestMounted();
    }
  }

  // ---- the grapple as the game's own mount ----
  // Vanilla's grapple is two steps: the takedown effect (the NPC's
  // workspot, TakedownGrapplePreyEvents.OnEnter), then the NPC mounted on V,
  // slot `grapple` (GrappleMountEvents.OnEnter); TakedownUnmountPreyEvents
  // unmounts it. With a puppet as activator the effect's workspot does not
  // take (engine facts §13.46); the mount carries the NPC with its holder
  // when the puppet's body has that slot.

  // Each puppet's body, once as it comes: has it the slot? Said once a
  // body, so the log tells which way a grapple by that player goes.
  private func ProbePuppets() -> Void {
    let system = this.System();
    if !IsDefined(system) {
      return;
    }
    let players = system.PuppetPlayers();
    let probed: array<Uint32>;
    let slotted: array<Uint32>;
    for player in players {
      if ArrayContains(this.m_probed, player) {
        ArrayPush(probed, player);
        if ArrayContains(this.m_slotted, player) {
          ArrayPush(slotted, player);
        }
      } else {
        let body = system.PuppetOf(player) as ScriptedPuppet;
        if IsDefined(body) && body.IsAttached() {
          ArrayPush(probed, player);
          let why = TandemTakedowns.NoGrappleSlot(body);
          if Equals(why, "") {
            ArrayPush(slotted, player);
            TandemNative.Log(s"takedowns: player \(player)'s puppet: grapple by the game's mount (its body has the grapple slot)");
          } else {
            TandemNative.Log(s"takedowns: player \(player)'s puppet: grapple by the fallback: \(why)");
          }
        }
      }
    }
    // A player gone is looked at again when one comes under its id.
    this.m_probed = probed;
    this.m_slotted = slotted;
  }

  // Why a body cannot carry a grappled NPC the game's way ("": it can).
  public static func NoGrappleSlot(body: ref<ScriptedPuppet>) -> String {
    let slots = IsDefined(body) ? body.GetSlotComponent() : null;
    if !IsDefined(slots) {
      return "its body has no slot component";
    }
    let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
    if !slots.GetSlotTransform(n"grapple", transform) {
      return "its body has no grapple slot";
    }
    return "";
  }

  // The NPC on its holder's `grapple` slot, as GrappleMountEvents.OnEnter
  // mounts a grabbed NPC on V.
  public static func MountGrapple(game: GameInstance, body: ref<NPCPuppet>, holder: ref<GameObject>) -> Void {
    let info: MountingInfo;
    info.childId = body.GetEntityID();
    info.parentId = holder.GetEntityID();
    info.slotId.id = n"grapple";
    let request = new MountingRequest();
    request.lowLevelMountingInfo = info;
    GameInstance.GetMountingFacility(game).Mount(request);
  }

  // TakedownUnmountPreyEvents.OnEnter.
  public static func UnmountGrapple(game: GameInstance, body: ref<NPCPuppet>) -> Void {
    let info: MountingInfo;
    info.childId = body.GetEntityID();
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    GameInstance.GetMountingFacility(game).Unmount(request);
  }

  // Why the mount did not take ("": it did): the mounting facility has the
  // NPC on that holder's grapple slot, and the slot carries it (within 2 m
  // of its holder).
  public static func GrappleMountFault(game: GameInstance, body: ref<NPCPuppet>, holder: ref<GameObject>) -> String {
    let info = GameInstance.GetMountingFacility(game).GetMountingInfoSingleWithObjects(body);
    if !EntityID.IsDefined(info.childId) || info.parentId != holder.GetEntityID() {
      return "the mounting facility did not take the mount";
    }
    if NotEquals(info.slotId.id, n"grapple") {
      return s"mounted on the slot \(NameToString(info.slotId.id))";
    }
    let apart = Vector4.Distance(body.GetWorldPosition(), holder.GetWorldPosition());
    if apart > 2.0 {
      return s"mounted, but \(apart) m from its holder";
    }
    return "";
  }

  // A hold that was the game's mount ends: out of its holder's arms.
  private func Ungrapple(body: ref<NPCPuppet>, held: ref<TandemHeldNpc>) -> Void {
    if IsDefined(held) && held.grappled {
      held.grappled = false;
      if IsDefined(body) {
        TandemTakedowns.UnmountGrapple(this.GetGameInstance(), body);
      }
    }
  }

  // A takedown's or finisher's animation is over: its body was in the
  // animation's workspot and has left it (WorkspotGameSystem), `limit`
  // seconds at most (no workspot with a puppet as activator, a body that
  // never leaves it).
  private func AnimationOver(held: ref<TandemHeldNpc>, body: ref<NPCPuppet>, limit: Float) -> Bool {
    let lasted = this.m_now - held.since;
    let inSpot = IsDefined(body) && GameInstance.GetWorkspotSystem(this.GetGameInstance()).IsActorInWorkspot(body);
    if inSpot {
      held.worked = true;
    }
    if held.worked && !inSpot && lasted > 0.5 {
      TandemNative.Log(s"takedowns: \(held.npc): player \(held.player)'s hold (how \(held.how)) ended after \(lasted) s (its workspot's end)");
      return true;
    }
    if lasted > limit {
      TandemNative.Log(s"takedowns: \(held.npc): player \(held.player)'s hold (how \(held.how)) ended after \(lasted) s (the \(limit) s limit: \(held.worked ? "still in its workspot" : "no workspot seen"))");
      return true;
    }
    return false;
  }

  // (test) cmd takedown mount, half a second on: what the mount made.
  private func TestMounted() -> Void {
    this.m_testAt = 0.0;
    let body = this.m_testBody;
    let holder = this.PuppetOf(this.m_testPlayer);
    if !IsDefined(body) || !IsDefined(holder) {
      TandemNative.Log("takedown mount: the body or the puppet is gone");
      return;
    }
    let game = this.GetGameInstance();
    let why = TandemTakedowns.GrappleMountFault(game, body, holder);
    let apart = Vector4.Distance(body.GetWorldPosition(), holder.GetWorldPosition());
    if Equals(why, "") {
      TandemNative.Log(s"takedown mount: on player \(this.m_testPlayer)'s puppet by the game's mount (\(apart) m from it, IsBeingGrappled \(ScriptedPuppet.IsBeingGrappled(body))); unmounted");
    } else {
      TandemNative.Log(s"takedown mount: on player \(this.m_testPlayer)'s puppet refused: \(why) (IsBeingGrappled \(ScriptedPuppet.IsBeingGrappled(body))); unmounted");
    }
    TandemTakedowns.UnmountGrapple(game, body);
  }

  // We run this shared NPC (regions): its owner's part is ours.
  private func Owns(npc: Uint32) -> Bool {
    let npcs = this.Npcs();
    return IsDefined(npcs) && npcs.Owns(npc);
  }

  private func EndSession() -> Void {
    for held in this.m_held {
      // Out of a puppet's arms before the puppet goes.
      let body = this.BodyOf(held.npc);
      this.Ungrapple(body, held);
      // A body of our own world handed over stays: its prompts again.
      if held.player != this.m_you && IsDefined(body) {
        TandemTakedowns.Interactions(body, true);
      }
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(held.npc), false);
    }
    for npc in this.m_unholdNpc {
      TandemNative.HoldPuppet(TandemNative.NpcPuppetId(npc), false);
    }
    ArrayClear(this.m_held);
    ArrayClear(this.m_refused);
    ArrayClear(this.m_unholdNpc);
    ArrayClear(this.m_unholdAt);
    ArrayClear(this.m_deferredNpc);
    ArrayClear(this.m_deferredKiller);
    ArrayClear(this.m_deferredPool);
    ArrayClear(this.m_deferredAt);
    ArrayClear(this.m_disposedNpc);
    ArrayClear(this.m_disposedBy);
    ArrayClear(this.m_disposedAt);
    ArrayClear(this.m_probed);
    ArrayClear(this.m_slotted);
    this.m_testAt = 0.0;
    this.m_you = 0u;
  }

  private func GuestTick() -> Void {
    let npcs: array<Uint32>;
    let at: array<Float>;
    let i = 0;
    while i < ArraySize(this.m_unholdNpc) {
      if this.m_now >= this.m_unholdAt[i] {
        if !IsDefined(this.Find(this.m_unholdNpc[i])) {
          TandemNative.HoldPuppet(TandemNative.NpcPuppetId(this.m_unholdNpc[i]), false);
        }
      } else {
        ArrayPush(npcs, this.m_unholdNpc[i]);
        ArrayPush(at, this.m_unholdAt[i]);
      }
      i += 1;
    }
    this.m_unholdNpc = npcs;
    this.m_unholdAt = at;
    // Our own takedowns and finishers end on their own: the host's NpcHold
    // and death follow.
    let kept: array<ref<TandemHeldNpc>>;
    for held in this.m_held {
      if this.Owns(held.npc) {
        ArrayPush(kept, held); // ours: HostTick's
      } else if !EntityID.IsDefined(TandemTakedowns.ProxyEntity(this.GetGameInstance(), held.npc)) {
        // Its proxy is gone (disposed of, out of range).
        TandemNative.HoldPuppet(TandemNative.NpcPuppetId(held.npc), false);
      } else if held.player == this.m_you && (held.how == 3 || held.how == 4) && this.AnimationOver(held, this.BodyOf(held.npc), 6.0) {
        this.UnholdLater(held.npc, 0.0);
      } else {
        if held.how == 1 && held.grappled && !held.checked && this.m_now - held.since > 0.5 {
          held.checked = true;
          this.CheckProxyGrapple(held);
        }
        ArrayPush(kept, held);
      }
    }
    this.m_held = kept;
    // Deaths that waited for our animation.
    let dn: array<Uint32>;
    let dk: array<Uint32>;
    let dp: array<Bool>;
    let da: array<Float>;
    i = 0;
    while i < ArraySize(this.m_deferredNpc) {
      // Its time, or our animation ended sooner (its hold is over).
      if this.m_now >= this.m_deferredAt[i] || !IsDefined(this.Find(this.m_deferredNpc[i])) {
        let tracked = this.Npcs();
        if IsDefined(tracked) {
          this.m_flushing = true;
          tracked.Die(this.m_deferredNpc[i], this.m_deferredKiller[i], this.m_deferredPool[i]);
          this.m_flushing = false;
        }
      } else {
        ArrayPush(dn, this.m_deferredNpc[i]);
        ArrayPush(dk, this.m_deferredKiller[i]);
        ArrayPush(dp, this.m_deferredPool[i]);
        ArrayPush(da, this.m_deferredAt[i]);
      }
      i += 1;
    }
    this.m_deferredNpc = dn;
    this.m_deferredKiller = dk;
    this.m_deferredPool = dp;
    this.m_deferredAt = da;
  }

  // A proxy mounted on its holder's puppet half a second ago: did the
  // mount take here?
  private func CheckProxyGrapple(held: ref<TandemHeldNpc>) -> Void {
    let proxy = this.BodyOf(held.npc);
    let puppet = this.PuppetOf(held.player);
    if !IsDefined(proxy) || !IsDefined(puppet) {
      return;
    }
    let why = TandemTakedowns.GrappleMountFault(this.GetGameInstance(), proxy, puppet);
    if Equals(why, "") {
      TandemNative.Log(s"takedowns: \(held.npc) held by player \(held.player): grapple by the game's mount");
    } else {
      this.Ungrapple(proxy, held);
      TandemNative.Log(s"takedowns: \(held.npc) held by player \(held.player): grapple by the fallback: \(why) (the proxy stays where it was grabbed)");
    }
  }

  // ---- host ----

  private func HostTick() -> Void {
    let kept: array<ref<TandemHeldNpc>>;
    for held in this.m_held {
      // A proxy's hold is its owner's to end (GuestTick).
      if !this.Owns(held.npc) || this.HostKeep(held) {
        ArrayPush(kept, held);
      }
    }
    this.m_held = kept;
    let dn: array<Uint32>;
    let db: array<Uint32>;
    let da: array<Float>;
    let i = 0;
    while i < ArraySize(this.m_disposedNpc) {
      if this.m_now >= this.m_disposedAt[i] {
        TandemNative.SendNpcGone(this.m_disposedNpc[i], 2, this.m_disposedBy[i], 0);
        TandemNative.Log(s"takedowns: \(this.m_disposedNpc[i]) disposed of: gone for everyone");
      } else {
        ArrayPush(dn, this.m_disposedNpc[i]);
        ArrayPush(db, this.m_disposedBy[i]);
        ArrayPush(da, this.m_disposedAt[i]);
      }
      i += 1;
    }
    this.m_disposedNpc = dn;
    this.m_disposedBy = db;
    this.m_disposedAt = da;
  }

  // One held NPC on the host: still held? Follows its holder, gets the
  // outcome its animation owes, is let go when its holder is gone.
  private func HostKeep(held: ref<TandemHeldNpc>) -> Bool {
    let body = this.BodyOf(held.npc);
    if !IsDefined(body) {
      // Its body is gone from our world (streamed out with its holder's
      // puppet): the hold ends for everyone too, not only here.
      this.Announce(held.npc, 0u, 0, n"None");
      TandemNative.Log(s"takedowns: \(held.npc) let go: its body left our world");
      return false;
    }
    if held.player == this.m_you {
      // Our own V: vanilla runs it; the hold ends with the animation.
      if held.endAt > 0.0 && this.AnimationOver(held, body, held.endAt - held.since) {
        this.Announce(held.npc, 0u, 0, n"None");
        return false;
      }
      return true;
    }
    let puppet = this.PuppetOf(held.player);
    if !IsDefined(puppet) {
      // The holder left (or crashed): the NPC is free again.
      this.Free(body, held, true);
      this.Announce(held.npc, 0u, 0, n"None");
      TandemNative.Log(s"takedowns: \(held.npc) let go: player \(held.player) is gone");
      return false;
    }
    if held.how == 1 && !held.checked && this.m_now - held.since > 0.5 {
      held.checked = true;
      let game = this.GetGameInstance();
      // The mount (Apply), read back; why there is none.
      let why = "";
      if held.grappled {
        why = TandemTakedowns.GrappleMountFault(game, body, puppet);
        if NotEquals(why, "") {
          this.Ungrapple(body, held);
        }
      } else {
        why = TandemTakedowns.NoGrappleSlot(puppet as ScriptedPuppet);
      }
      // The effect's workspot gives the NPC the Grappled status (still and
      // harmless in its holder's arms); where it did not take with a
      // puppet, the status itself.
      let spot = GameInstance.GetStatusEffectSystem(game).HasStatusEffect(body.GetEntityID(), t"BaseStatusEffect.Grappled");
      if !spot {
        StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.Grappled", puppet.GetEntityID());
      }
      if held.grappled {
        TandemNative.Log(s"takedowns: \(held.npc) grappled by player \(held.player): grapple by the game's mount (the takedown effect's workspot \(spot ? "took" : "did not take"))");
      } else if spot {
        TandemNative.Log(s"takedowns: \(held.npc) grappled by player \(held.player): grapple by the game's workspot (no mount: \(why))");
      } else {
        // Neither took: in its arms by our own placing, each tick.
        held.followed = true;
        TandemNative.Log(s"takedowns: \(held.npc) grappled by player \(held.player): grapple by the fallback: \(why) (held in front of the puppet)");
      }
    }
    if held.followed && held.how == 1 {
      let forward = puppet.GetWorldForward();
      let at = puppet.GetWorldPosition();
      at.X += forward.X * 0.6;
      at.Y += forward.Y * 0.6;
      GameInstance.GetTeleportationFacility(this.GetGameInstance()).Teleport(body, at, TandemYawAngles(puppet.GetWorldYaw()));
    }
    if held.how >= 3 {
      // Its death, by the effect or the outcome, is this player's kill.
      this.NoteActor(held.npc, held.player);
    }
    if held.endAt > 0.0 && this.AnimationOver(held, body, held.endAt - held.since) {
      this.Outcome(body, held, puppet);
      this.Free(body, held, false);
      this.Announce(held.npc, 0u, 0, n"None");
      return false;
    }
    return true;
  }

  // What a takedown or finisher owes once its animation is over, if the
  // game's own effect did not do it (it may not, with a puppet): the kill or
  // the knock-out, credited to the player who did it.
  private func Outcome(body: ref<NPCPuppet>, held: ref<TandemHeldNpc>, puppet: ref<GameObject>) -> Void {
    if body.IsDead() {
      return;
    }
    if (held.outcome == 3 || held.outcome == 6) && TandemNpcs.Protected(body) {
      // One our game cannot kill now (a quest's Immortal or Invulnerable god
      // mode, its IsInvulnerable stat): the game's own effect left it alive,
      // and NPCPuppet.Kill would empty its health whatever its god mode.
      TandemNative.Log(s"takedowns: \(held.npc) outlives player \(held.player)'s takedown (it cannot die on our game now)");
    } else if held.outcome == 3 || held.outcome == 6 {
      body.Kill(puppet, false, false);
      TandemNative.Log(s"takedowns: \(held.npc) killed by player \(held.player) (outcome)");
    } else if held.outcome == 4 && !ScriptedPuppet.IsDefeated(body) && !ScriptedPuppet.IsUnconscious(body) {
      StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.Unconscious", puppet.GetEntityID());
      TandemNative.Log(s"takedowns: \(held.npc) knocked out by player \(held.player) (outcome)");
    }
  }

  // The player whose takedown, finisher or throw this NPC dies of: its
  // killer when the game names none (a puppet as the takedown's activator
  // is not recorded as the killer: "killer: player 0" in game).
  private func NoteActor(npc: Uint32, player: Uint32) -> Void {
    let npcs = this.Npcs();
    if IsDefined(npcs) {
      npcs.NoteActor(npc, player);
    }
  }

  private func Announce(npc: Uint32, player: Uint32, how: Int32, name: CName) -> Void {
    TandemNative.SendNpcHold(npc, player, how, name);
  }

  // Our own V acting on our own NPC: vanilla does all of it; the others
  // only need to know who holds it.
  private func HostOwnAction(npc: Uint32, kind: Int32, name: CName) -> Void {
    let how = TandemTakedownRules.HostHold(kind);
    if how != 0 {
      let held = this.Hold(npc, this.m_you, how, name);
      let lasts = TandemTakedownRules.HostHoldFor(kind);
      if lasts > 0.0 {
        held.endAt = this.m_now + lasts;
      }
      this.Announce(npc, this.m_you, how, name);
    } else {
      this.Forget(npc);
      this.Announce(npc, 0u, 0, n"None");
      this.LiesAnew(npc, kind);
      if kind == 10 {
        this.DisposedLater(npc, this.m_you);
      }
    }
    TandemNative.Log(s"takedowns: our \(TandemTakedowns.KindName(kind)) on \(npc) shown to the guests");
  }

  // A body of ours dropped (8) or thrown (9): where it then lies is told
  // anew. It was read for 20 s after its death alone, and one carried later lay
  // on every game where that game's own let it fall (pair-corpse-pose,
  // 2026-12-27: 1.9 m apart).
  private func LiesAnew(npc: Uint32, kind: Int32) -> Void {
    let body = kind == 8 || kind == 9 ? this.BodyOf(npc) : null;
    if IsDefined(body) && (body.IsDead() || ScriptedPuppet.IsDefeated(body) || ScriptedPuppet.IsUnconscious(body)) {
      TandemCorpses.Watch(this.GetGameInstance(), npc, body.GetEntityID());
    }
  }

  private func DisposedLater(npc: Uint32, player: Uint32) -> Void {
    ArrayPush(this.m_disposedNpc, npc);
    ArrayPush(this.m_disposedBy, player);
    ArrayPush(this.m_disposedAt, this.m_now + 3.0);
  }

  // A guest's request: is it still possible here, where the NPC lives?
  // (takedowns::Early, the reach, Late, the scene: the first refusal.)
  private func OnRequest(event: TandemNpcAction) -> Void {
    let body = this.BodyOf(event.npc);
    let puppet = this.PuppetOf(event.player);
    let held = this.Find(event.npc);
    let kind = event.action;
    let reason = this.EarlyRefusal(body, puppet, held, event);
    if reason == 0 && TandemTakedownRules.NeedsReach(kind) && !TandemNative.InReach(event.player, event.npc, puppet.GetWorldPosition(), body.GetWorldPosition(), TandemTakedownRules.Reach()) {
      // Too far as the guest saw them, a bounded rewind back (lagcomp.hpp):
      // our puppet of it and our NPC are where they are here, not there.
      reason = 5;
    }
    if reason == 0 {
      reason = this.LateRefusal(body, held, event);
    }
    if reason == 0 && TandemTakedownRules.NeedsScene(kind) && (this.SceneActor(body, event) || this.DuelOpponent(body, event)) {
      // An actor of our V's scene (Restrictions.reds): not while it lasts.
      // Nor a fist fight's opponent, for a V that is not in the fight.
      reason = 6;
    }
    TandemNative.SendNpcActionReply(event.player, event.npc, kind, reason == 0, reason);
    let answer = "accepted";
    if reason != 0 {
      answer = s"refused (reason \(reason))";
    }
    TandemNative.Log(s"takedowns: player \(event.player) asks \(TandemTakedowns.KindName(kind)) on \(event.npc): \(answer)");
    if reason == 0 {
      // Its death or knock-out is this player's (TandemNpcs.KillerOf).
      let npcs = this.Npcs();
      if IsDefined(npcs) {
        npcs.NoteHitBy(event.npc, event.player);
      }
      this.Apply(body, puppet, event);
    }
  }

  // Nothing here, another V's, a grab of one down, a takedown of a corpse.
  private func EarlyRefusal(body: ref<NPCPuppet>, puppet: ref<GameObject>, held: ref<TandemHeldNpc>, event: TandemNpcAction) -> Int32 {
    let dead = IsDefined(body) && body.IsDead();
    let defeated = IsDefined(body) && ScriptedPuppet.IsDefeated(body);
    let unconscious = IsDefined(body) && ScriptedPuppet.IsUnconscious(body);
    // A proxy is no body of ours to act on: handed to another game between
    // the request's arrival and this tick, its owner answers no more here.
    // Nor is a child (Outcomes.reds IsChild): nobody grabs one.
    let ours = IsDefined(body) && !TandemOwn.IsProxy(this.GetGameInstance(), body.GetEntityID()) && !TandemOutcomes.IsChild(body);
    return TandemTakedownRules.Early(ours, IsDefined(puppet), IsDefined(held) && held.player != event.player, event.action, dead, defeated, unconscious);
  }

  // A finisher's condition gone, a carry of one standing, a drop or throw of
  // what that V does not hold.
  private func LateRefusal(body: ref<NPCPuppet>, held: ref<TandemHeldNpc>, event: TandemNpcAction) -> Int32 {
    let finisher = event.action == 6 && this.FinisherHolds(body, event.amount);
    let mine = IsDefined(held) && held.player == event.player;
    return TandemTakedownRules.Late(event.action, finisher, body.IsDead(), ScriptedPuppet.IsDefeated(body), ScriptedPuppet.IsUnconscious(body), IsDefined(held), mine);
  }

  // A fist fight's opponent, asked for by a V that is not in the fight
  // (Contests.reds: its hits are dropped the same way).
  private func DuelOpponent(body: ref<NPCPuppet>, event: TandemNpcAction) -> Bool {
    let contests = TandemContests.Of(this.GetGameInstance());
    return IsDefined(contests) && contests.Refuses(body, event.npc, event.player, this.m_you);
  }

  private func SceneActor(body: ref<NPCPuppet>, event: TandemNpcAction) -> Bool {
    let story = TandemStorySystem.Get(this.GetGameInstance());
    return IsDefined(story) && IsDefined(story.Restrictions())
      && story.Restrictions().RefusesTakedown(body, event.npc, event.player, TandemTakedowns.KindName(event.action));
  }

  // The finisher's condition still holds here: its health is no higher than
  // the guest saw (1 % steps and a round trip behind, so a margin), or its
  // guard is broken.
  private func FinisherHolds(body: ref<NPCPuppet>, seen: Float) -> Bool {
    if StatusEffectSystem.ObjectHasStatusEffect(body, t"BaseStatusEffect.FinisherActiveStatusEffect") {
      return true;
    }
    let health = GameInstance.GetStatPoolsSystem(this.GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(body.GetEntityID()), gamedataStatPoolType.Health, true) / 100.0;
    return health <= seen + 0.05;
  }

  // The NPC's side, played on the real one with the guest's puppet: what
  // vanilla does with its own V (final.reds: TakedownGrapplePreyEvents,
  // SelectSyncedAnimationAndExecuteAction, FinisherAttackEvents,
  // CarriedObjectEvents, ThrowEvents, DisposalDevice).
  private func Apply(body: ref<NPCPuppet>, puppet: ref<GameObject>, event: TandemNpcAction) -> Void {
    let kind = event.action;
    let game = this.GetGameInstance();
    this.CutShort(body, puppet, event);
    if kind != 1 {
      // Whatever follows a grapple (a takedown, a release, the shoulder):
      // out of its holder's arms first, as vanilla unmounts its prey. A
      // release from another than its holder (its own grab refused, then
      // let go: three players) leaves the holder's grapple alone.
      let holding = this.Find(event.npc);
      if kind != 2 || !IsDefined(holding) || holding.player == event.player {
        this.Ungrapple(body, holding);
      }
    }
    if kind == 1 {
      let grabbed = this.Hold(event.npc, event.player, 1, event.name);
      TakedownGameEffectHelper.FillTakedownData(puppet, puppet, body, n"takedowns", event.name, "");
      // Vanilla's second step: the NPC on its holder's grapple slot, when
      // the puppet's body has one (read back half a second on: HostKeep).
      if ArrayContains(this.m_slotted, event.player) && !grabbed.grappled {
        TandemTakedowns.MountGrapple(game, body, puppet);
        grabbed.grappled = true;
      }
      this.Announce(event.npc, event.player, 1, event.name);
    } else if kind == 3 || kind == 4 || kind == 5 {
      // No blood pool, as vanilla's DefeatTarget turns it off on the
      // takedown's target (final-2.51.reds 284388): the NPC's death then
      // says so (NpcGone kGoneNoPool), and every copy spreads none.
      ScriptedPuppet.SetBloodPuddleSettings(body, false);
      let held = this.Hold(event.npc, event.player, 3, event.name);
      held.outcome = kind == 5 ? 0 : kind;
      TandemAssists.Taken(body, puppet);
      held.endAt = this.m_now + 4.0;
      this.NoteActor(event.npc, event.player);
      if kind == 4 {
        // Knocked out the way vanilla ends a grapple with V down
        // (TakedownUnmountPreyEvents): the status itself. The setUnconscious
        // effect run with a puppet (plus takedown_defeat) was followed by a
        // stopped game thread in the first in-game run (2026-11-18).
        StatusEffectHelper.RemoveStatusEffect(body, t"BaseStatusEffect.Grappled");
        StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.Unconscious", puppet.GetEntityID());
      } else {
        if kind == 3 {
          body.SetMyKiller(puppet);
        }
        // The kill effect takes with a puppet (it killed the NPC in game).
        TakedownGameEffectHelper.FillTakedownData(puppet, puppet, body, n"takedowns", event.name, "");
      }
      this.Announce(event.npc, event.player, 3, event.name);
      TandemNative.Log(s"takedowns: \(event.npc) taken down by player \(event.player) (\(NameToString(event.name)))");
    } else if kind == 6 {
      let held = this.Hold(event.npc, event.player, 4, event.name);
      held.outcome = 6;
      TandemAssists.Taken(body, puppet);
      held.endAt = this.m_now + 5.0;
      this.NoteActor(event.npc, event.player);
      if Equals(event.name, n"tandem_blunt_hold") {
        // The blunt "hold" finisher throws and kills at once (final.reds
        // TriggerNewPerkFinisherBluntHold).
        StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.ThrownNPC");
        body.Kill(puppet, true, true);
      } else {
        TandemTakedowns.PlayFinisher(game, puppet, body, event.name);
        body.MarkForDeath();
      }
      this.Announce(event.npc, event.player, 4, event.name);
      TandemNative.Log(s"takedowns: \(event.npc) finished by player \(event.player)");
    } else if kind == 2 {
      let held = this.Find(event.npc);
      if IsDefined(held) && held.player == event.player {
        this.Free(body, held, true);
        this.Forget(event.npc);
        this.Announce(event.npc, 0u, 0, n"None");
        TandemNative.Log(s"takedowns: \(event.npc) broke free of player \(event.player)");
      }
    } else if kind == 7 {
      let held = this.Find(event.npc);
      if IsDefined(held) {
        this.Free(body, held, false);
      }
      held = this.Hold(event.npc, event.player, 2, event.name);
      TandemTakedowns.Mount(game, body, puppet);
      held.mounted = true;
      this.Announce(event.npc, event.player, 2, event.name);
      TandemNative.Log(s"takedowns: \(event.npc) carried by player \(event.player)");
    } else if kind == 8 || kind == 9 {
      let held = this.Find(event.npc);
      if IsDefined(held) {
        this.Free(body, held, kind == 8);
      }
      this.Forget(event.npc);
      if kind == 9 {
        this.NoteActor(event.npc, event.player);
        TandemTakedowns.Throw(game, body, puppet, Vector4(event.dx, event.dy, event.dz, 0.0));
      }
      this.Announce(event.npc, 0u, 0, n"None");
      this.LiesAnew(event.npc, kind);
      TandemNative.Log(s"takedowns: \(event.npc) \(kind == 9 ? "thrown" : "dropped") by player \(event.player)");
    } else if kind == 10 {
      let held = this.Find(event.npc);
      if IsDefined(held) {
        this.Free(body, held, false);
      }
      this.Forget(event.npc);
      this.NoteActor(event.npc, event.player);
      TandemTakedowns.Dispose(body, puppet);
      this.Announce(event.npc, 0u, 0, n"None");
      this.DisposedLater(event.npc, event.player);
      TandemNative.Log(s"takedowns: \(event.npc) disposed of by player \(event.player)");
    }
  }

  // A takedown's or finisher's hold still running when its holder acts on
  // the body again (a pick-up 3 s in, before the 4 s limit): it ends there
  // as at its animation's end, the outcome it owes paid first; the action
  // then takes the body (takedowns-host 2026-12-07: the carry took over a
  // kill's hold and its end was never said).
  private func CutShort(body: ref<NPCPuppet>, puppet: ref<GameObject>, event: TandemNpcAction) -> Void {
    let held = this.Find(event.npc);
    if !IsDefined(held) || held.endAt <= 0.0 || held.player != event.player || (held.how != 3 && held.how != 4) {
      return;
    }
    this.Outcome(body, held, puppet);
    held.endAt = 0.0;
    TandemNative.Log(s"takedowns: \(event.npc): player \(held.player)'s hold (how \(held.how)) ended after \(this.m_now - held.since) s (cut short by its \(TandemTakedowns.KindName(event.action)))");
  }

  // Out of whatever held it: the grapple's status and workspot, the
  // carrier's shoulder. `alive`: it fights back (vanilla's break free).
  private func Free(body: ref<NPCPuppet>, held: ref<TandemHeldNpc>, alive: Bool) -> Void {
    let game = this.GetGameInstance();
    TandemAssists.Taken(body, null);
    this.Ungrapple(body, held);
    if held.mounted {
      TandemTakedowns.Unmount(game, body);
      held.mounted = false;
      if alive || body.IsDead() || ScriptedPuppet.IsUnconscious(body) {
        body.QueueEvent(CreateForceRagdollEvent(n"tandem_drop"));
      }
    }
    // The grapple's status goes with any hold that let go: a takedown's (how
    // 3) kept it on the body it killed or knocked out, and that body never
    // ragdolled after (takedowns-host 2026-12-01: thrown, knocked out, no
    // physics body 10 s on).
    StatusEffectHelper.RemoveStatusEffect(body, t"BaseStatusEffect.Grappled");
    if held.how == 1 {
      if alive && !body.IsDead() {
        AIActionHelper.ClearWorkspotCommand(body, true);
        GameInstance.GetWorkspotSystem(game).SendFastExitSignal(body);
        let puppet = this.PuppetOf(held.player);
        if IsDefined(puppet) {
          TargetTrackingExtension.InjectThreat(body, puppet);
        }
      }
    }
    held.followed = false;
  }

  // ---- what both roles play on an NPC with a V that is not ours ----

  public static func PlayFinisher(game: GameInstance, instigator: ref<GameObject>, target: ref<GameObject>, name: CName) -> Bool {
    let effect = GameInstance.GetGameEffectSystem(game).CreateEffectStatic(n"playFinisher", name, instigator);
    if !IsDefined(effect) {
      return false;
    }
    EffectData.SetVector(effect.GetSharedData(), GetAllBlackboardDefs().EffectSharedData.position, target.GetWorldPosition());
    EffectData.SetEntity(effect.GetSharedData(), GetAllBlackboardDefs().EffectSharedData.entity, target);
    effect.Run();
    return true;
  }

  // On the carrier's left shoulder, as CarriedObjectEvents.OnEnter mounts
  // a body on V, with the carried pose.
  public static func Mount(game: GameInstance, body: ref<NPCPuppet>, carrier: ref<GameObject>) -> Void {
    let info: MountingInfo;
    info.childId = body.GetEntityID();
    info.parentId = carrier.GetEntityID();
    info.slotId.id = n"leftShoulder";
    let request = new MountingRequest();
    request.lowLevelMountingInfo = info;
    GameInstance.GetMountingFacility(game).Mount(request);
    body.MountingStartDisableComponents();
    let mounting = new AnimFeature_Mounting();
    mounting.mountingState = 2;
    AnimationControllerComponent.ApplyFeature(body, n"Mounting", mounting);
    let carry = new AnimFeature_Carry();
    carry.state = 2;
    carry.useBothHands = true;
    carry.isCarryActive = true;
    AnimationControllerComponent.ApplyFeature(body, n"Carry", carry);
  }

  public static func Unmount(game: GameInstance, body: ref<NPCPuppet>) -> Void {
    let info: MountingInfo;
    info.childId = body.GetEntityID();
    let request = new UnmountingRequest();
    request.lowLevelMountingInfo = info;
    GameInstance.GetMountingFacility(game).Unmount(request);
    body.MountingEndEnableComponents();
    let carry = new AnimFeature_Carry();
    AnimationControllerComponent.ApplyFeature(body, n"Carry", carry);
    let mounting = new AnimFeature_Mounting();
    AnimationControllerComponent.ApplyFeature(body, n"Mounting", mounting);
  }

  // ThrowEvents: the throw kills, ragdolls and pushes the body.
  public static func Throw(game: GameInstance, body: ref<NPCPuppet>, thrower: ref<GameObject>, impulse: Vector4) -> Void {
    if !body.IsDead() {
      body.Kill(thrower, true, true);
      StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.ForceKillFromRagdoll");
    }
    StatusEffectHelper.ApplyStatusEffect(body, t"BaseStatusEffect.ThrownNPC");
    body.SetDisableRagdoll(false, true);
    body.QueueEvent(CreateForceRagdollNoPowerPoseEvent(n"tandem_throw"));
    GameInstance.GetDelaySystem(game).DelayEvent(body, CreateRagdollApplyImpulseEvent(body.GetWorldPosition(), impulse, 10000.0), 0.1);
  }

  // DisposalDevice.OnDisposeBody / OnWorkspotFinished: its loot left as a
  // bag where the body goes in (our game's own roll of it, as every corpse's:
  // loot.md), dead, marked disposed, unseen, hidden for good. The container's
  // own state (its uses, light and door) is the device record's
  // (Devices.reds: a disposal container's value).
  public static func Dispose(body: ref<NPCPuppet>, by: ref<GameObject>) -> Void {
    if !body.WasLootGenerated() {
      body.ProcessLoot();
    }
    if !RPGManager.IsInventoryEmpty(body) {
      body.DropLootBag();
    }
    if !body.IsDead() {
      body.Kill(by, true, true);
    }
    NPCPuppet.SetNPCDisposedFact(body);
    body.GetPuppetStateBlackboard().SetBool(GetAllBlackboardDefs().PuppetState.IsBodyDisposed, true, true);
    let visible = body.GetVisibleObjectComponent();
    if IsDefined(visible) {
      visible.SetVisibleObjectTypeInvalid();
    }
    TandemWheels.HideForGood(body);
  }

  // ---- guest ----

  private func OnReply(event: TandemNpcAction) -> Void {
    let kind = event.action;
    if event.accepted {
      TandemNative.Log(s"takedowns: host accepted our \(TandemTakedowns.KindName(kind)) on \(event.npc)");
      return;
    }
    TandemNative.Log(s"takedowns: host refused our \(TandemTakedowns.KindName(kind)) on \(event.npc) (reason \(event.reason))");
    let proxy = this.BodyOf(event.npc);
    if kind == 1 {
      // The grapple breaks free, as vanilla's failed grapples do.
      if !ArrayContains(this.m_refused, event.npc) {
        ArrayPush(this.m_refused, event.npc);
      }
    } else if kind == 7 {
      // Someone else has it: put it down (vanilla's forced drop).
      let drop = new PSMPostponedParameterBool();
      drop.id = n"forceDropBody";
      drop.value = true;
      GetPlayer(this.GetGameInstance()).QueueEvent(drop);
      // It lies here where our V let it fall, and on every other game where it
      // lay: back there (pair-corpse-pose 2026-12-27: 8.8 m off for good).
      TandemCorpses.PutBack(this.GetGameInstance(), event.npc);
    } else if (kind == 3 || kind == 4 || kind == 5 || kind == 6) && IsDefined(proxy) && !proxy.IsDead() {
      GameInstance.GetWorkspotSystem(this.GetGameInstance()).SendFastExitSignal(proxy);
    }
    let held = this.Find(event.npc);
    if IsDefined(held) && held.player == this.m_you {
      this.Forget(event.npc);
    }
    this.UnholdLater(event.npc, 2.0);
  }

  // The host says who holds one of its NPCs: our proxy of it goes with that
  // V (a puppet here) the way the real one does.
  private func OnHold(event: TandemNpcAction) -> Void {
    if event.player == this.m_you {
      return; // ours: our V already plays it
    }
    if this.Owns(event.npc) {
      // An NPC we run: HostKeep frees it when its holder is gone. The host's
      // release of another player's hold on it says that player's game is
      // gone, or is a new one back under its id whose puppet stays (it
      // holds nothing: Endpoint::FreeHoldsOf), so ours lets go now.
      let ours = this.Find(event.npc);
      if event.player == 0u && IsDefined(ours) && ours.player != this.m_you {
        let body = this.BodyOf(event.npc);
        if IsDefined(body) {
          this.Free(body, ours, true);
        }
        this.Forget(event.npc);
        TandemNative.Log(s"takedowns: \(event.npc) let go: player \(ours.player)'s game holds it no more");
      }
      return;
    }
    let game = this.GetGameInstance();
    let proxy = this.BodyOf(event.npc);
    let held = this.Find(event.npc);
    // Out of the grapple's mount when the hold ends or becomes another.
    if event.player == 0u || event.action != 1 {
      this.Ungrapple(proxy, held);
    }
    if event.player == 0u {
      if IsDefined(held) && IsDefined(proxy) {
        if held.mounted {
          TandemTakedowns.Unmount(game, proxy);
          proxy.QueueEvent(CreateForceRagdollEvent(n"tandem_drop"));
        } else if held.how == 1 && !proxy.IsDead() {
          GameInstance.GetWorkspotSystem(game).SendFastExitSignal(proxy);
        }
        TandemTakedowns.Interactions(proxy, true);
      }
      if IsDefined(held) && held.player != this.m_you {
        this.Forget(event.npc);
        this.UnholdLater(event.npc, 1.0);
      }
      TandemNative.Log(s"takedowns: \(event.npc) released");
      return;
    }
    let puppet = this.PuppetOf(event.player);
    held = this.Hold(event.npc, event.player, event.action, event.name);
    if !IsDefined(proxy) || !IsDefined(puppet) {
      TandemNative.Log(s"takedowns: \(event.npc) held by player \(event.player) (no proxy or puppet here yet)");
      return;
    }
    TandemNative.HoldPuppet(TandemNative.NpcPuppetId(event.npc), true);
    TandemTakedowns.Interactions(proxy, false);
    if event.action == 2 {
      TandemTakedowns.Mount(game, proxy, puppet);
      held.mounted = true;
    } else if event.action == 4 {
      TandemTakedowns.PlayFinisher(game, puppet, proxy, event.name);
    } else if IsNameValid(event.name) {
      TakedownGameEffectHelper.FillTakedownData(puppet, puppet, proxy, n"takedowns", event.name, "");
    }
    // A grapple: the proxy on that puppet's grapple slot, as its real NPC is
    // on its owner's (read back half a second on: GuestTick).
    if event.action == 1 && ArrayContains(this.m_slotted, event.player) && !held.grappled {
      TandemTakedowns.MountGrapple(game, proxy, puppet);
      held.grappled = true;
    }
    TandemNative.Log(s"takedowns: \(event.npc) held by player \(event.player) (how \(event.action))");
  }

  // Nobody else grabs, takes down or finishes what another player holds.
  // Let go, it has the prompts the game gives it as it attaches
  // (ToggleInteractionLayers: a boss's and a massive target's for those
  // alone, none for a vendor); one down or dead has none, as the game took
  // them (OnIncapacitated).
  public static func Interactions(proxy: ref<ScriptedPuppet>, on: Bool) -> Void {
    if on && (proxy.IsIncapacitated() || proxy.IsDead()) {
      return;
    }
    proxy.EnableInteraction(n"Grapple", on);
    proxy.EnableInteraction(n"TakedownLayer", on);
    proxy.EnableInteraction(n"AerialTakedown", on);
    if on {
      proxy.TandemOwnLayers();
      return;
    }
    proxy.EnableInteraction(n"NewPerkFinisherLayer", false);
    proxy.EnableInteraction(n"BossTakedownLayer", false);
    proxy.EnableInteraction(n"MassiveTargetTakedownLayer", false);
  }

  // (test) tools/game.sh cmd takedown grab|kill|knockout|release|finisher|
  // pickup|drop|throw|list: our V's request on the nearest proxy, without
  // the animation (guest), or the list of holds. takedown probe: each
  // puppet's slots again. takedown mount: the nearest proxy mounted on the
  // first puppet's grapple slot whatever the probe said, read back half a
  // second on, then unmounted.
  public func Command(command: String) -> Void {
    if Equals(command, "takedown list") {
      TandemNative.Log(s"takedowns: \(ArraySize(this.m_held)) held");
      for held in this.m_held {
        TandemNative.Log(s"takedowns: \(held.npc) by player \(held.player), how \(held.how), grapple mount \(held.grappled), followed \(held.followed)");
      }
      return;
    }
    let system = this.System();
    if Equals(command, "takedown probe") && IsDefined(system) {
      let all = system.PuppetPlayers();
      for other in all {
        let puppet = system.PuppetOf(other) as ScriptedPuppet;
        let slots = IsDefined(puppet) ? puppet.GetSlotComponent() : null;
        let transform: WorldTransform; // assigned on every path: read only when GetSlotTransform filled it
        let grapple = IsDefined(slots) && slots.GetSlotTransform(n"grapple", transform);
        let shoulder = IsDefined(slots) && slots.GetSlotTransform(n"leftShoulder", transform);
        TandemNative.Log(s"takedown probe: player \(other)'s puppet: slot component \(IsDefined(slots)), grapple slot \(grapple), leftShoulder slot \(shoulder)");
      }
      TandemNative.Log(s"takedown probe: \(ArraySize(all)) puppet(s)");
      return;
    }
    let player = GetPlayer(this.GetGameInstance());
    let npcs = this.Npcs();
    let target = IsDefined(npcs) ? npcs.NearestProxy(player.GetWorldPosition()) : null;
    if !IsDefined(target) {
      TandemNative.Log("takedown: no proxy");
      return;
    }
    if Equals(command, "takedown mount") {
      let holders = IsDefined(system) ? system.PuppetPlayers() : [];
      let body = target as NPCPuppet;
      let holder = ArraySize(holders) > 0 ? this.PuppetOf(holders[0]) : null;
      if !IsDefined(body) || !IsDefined(holder) {
        TandemNative.Log("takedown mount: no puppet to mount the proxy on");
        return;
      }
      TandemTakedowns.MountGrapple(this.GetGameInstance(), body, holder);
      this.m_testBody = body;
      this.m_testPlayer = holders[0];
      this.m_testAt = this.m_now + 0.5;
      TandemNative.Log(s"takedown mount: proxy \(this.NpcOf(body)) asked onto player \(holders[0])'s puppet's grapple slot (probe: \(TandemTakedowns.NoGrappleSlot(holder as ScriptedPuppet)))");
      return;
    }
    let what = StrAfterFirst(command, "takedown ");
    let kind = 0;
    let name = n"None";
    if Equals(what, "grab") {
      kind = 1;
      name = n"GrappleTarget";
    } else if Equals(what, "release") {
      kind = 2;
      name = n"BreakFree";
    } else if Equals(what, "kill") {
      kind = 3;
      name = n"kill";
    } else if Equals(what, "knockout") {
      kind = 4;
      name = n"setUnconscious";
    } else if Equals(what, "finisher") {
      kind = 6;
      name = n"finisher_default";
    } else if Equals(what, "pickup") {
      kind = 7;
    } else if Equals(what, "drop") {
      kind = 8;
    } else if Equals(what, "throw") {
      kind = 9;
    }
    if kind == 0 {
      TandemNative.Log(s"takedown: unknown \(what)");
      return;
    }
    let none = TDBID.None();
    let noEntity = EntityID.FromHash(0ul);
    let forward = player.GetWorldForward();
    let health = GameInstance.GetStatPoolsSystem(this.GetGameInstance()).GetStatPoolValue(Cast<StatsObjectID>(target.GetEntityID()), gamedataStatPoolType.Health, true) / 100.0;
    this.Act(player, target, kind, name, none, noEntity, health, Vector4(forward.X * 100.0, forward.Y * 100.0, 20.0, 0.0));
  }
}

// The takedown prompts the game gives this body as it attaches.
@addMethod(ScriptedPuppet)
public final func TandemOwnLayers() -> Void {
  this.ToggleInteractionLayers();
}

// ---- the vanilla paths that move, animate or kill an NPC (our V's side) ----

// Every takedown runs its NPC side through this game effect (grapple start,
// kill, knock-out, aerial, boss, massive target): final.reds 252966, called
// from TakedownGrapplePreyEvents.OnEnter (535235) and
// LocomotionTakedownEvents.SelectSyncedAnimationAndExecuteAction (285240).
@wrapMethod(TakedownGameEffectHelper)
public final static func FillTakedownData(executionOwner: wref<GameObject>, activator: wref<GameObject>, target: wref<GameObject>, effectName: CName, effectTag: CName, opt statusEffect: String) -> Bool {
  let result = wrappedMethod(executionOwner, activator, target, effectName, effectTag, statusEffect);
  if IsDefined(activator) && activator.IsPlayer() && IsNameValid(effectTag) && Equals(effectName, n"takedowns") {
    let tag = NameToString(effectTag);
    let kind = 5;
    if Equals(effectTag, n"GrappleTarget") || Equals(effectTag, n"GrappleTargetCover") || Equals(effectTag, n"GrappleTargetPlayerCrouch") {
      kind = 1;
    } else if Equals(effectTag, n"kill") {
      kind = 3;
    } else if StrBeginsWith(tag, "setUnconscious") {
      kind = 4;
    } else if Equals(effectTag, n"GrappleFailed") || Equals(effectTag, n"BreakFree") {
      kind = 0; // the break free sends the release
    }
    if kind != 0 {
      let none = TDBID.None();
      let noEntity = EntityID.FromHash(0ul);
      TandemTakedowns.Get(activator.GetGame()).OurAction(activator, target, kind, effectTag, none, noEntity, 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
    }
  }
  return result;
}

// A grab the host refused breaks free at once: vanilla's own end for a
// failed grapple (final.reds 537741).
@wrapMethod(GrappleBreakFreeDecisions)
protected const final func EnterCondition(const stateContext: ref<StateContext>, const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if TandemTakedowns.Get(scriptInterface.GetGame()).Refused(this.stateMachineInitData.target) {
    return true;
  }
  return wrappedMethod(stateContext, scriptInterface);
}

// The grapple ended with the NPC alive (it broke free, final.reds 537827).
@wrapMethod(GrappleBreakFreeEvents)
public func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if takedowns.Refused(this.stateMachineInitData.target) {
    takedowns.QueueClearRefused(this.stateMachineInitData.target);
  } else {
    let none = TDBID.None();
    let noEntity = EntityID.FromHash(0ul);
    takedowns.OurAction(scriptInterface.executionOwner, this.stateMachineInitData.target, 2, n"BreakFree", none, noEntity, 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
  }
}

// Let go of a grabbed NPC without a takedown (final.reds 538977).
@wrapMethod(TakedownReleasePreyEvents)
public func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if takedowns.IsOurs(this.stateMachineInitData.target, 1) {
    let none = TDBID.None();
    let noEntity = EntityID.FromHash(0ul);
    takedowns.OurAction(scriptInterface.executionOwner, this.stateMachineInitData.target, 2, n"ReleasePrey", none, noEntity, 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
  }
}

// Finishers play the "playFinisher" game effect on the target
// (final.reds 250132); the kill itself reaches the host as a lethal hit.
@wrapMethod(FinisherAttackEvents)
public final func PlayFinisherGameEffect(const targetPuppet: ref<GameObject>, instigator: ref<GameObject>, const hasFromFront: Bool, const hasFromBack: Bool) -> Bool {
  let played = wrappedMethod(targetPuppet, instigator, hasFromFront, hasFromBack);
  if played && IsDefined(instigator) && instigator.IsPlayer() {
    let finisherName = n"None";
    this.GetFinisherNameBasedOnWeapon(targetPuppet, instigator, hasFromFront, hasFromBack, finisherName);
    let weapon = GameObject.GetActiveWeapon(instigator);
    let record = IsDefined(weapon) ? ItemID.GetTDBID(weapon.GetItemID()) : TDBID.None();
    let noEntity = EntityID.FromHash(0ul);
    let health = GameInstance.GetStatPoolsSystem(instigator.GetGame()).GetStatPoolValue(Cast<StatsObjectID>(targetPuppet.GetEntityID()), gamedataStatPoolType.Health, true) / 100.0;
    TandemTakedowns.Get(instigator.GetGame()).OurAction(instigator, targetPuppet, 6, finisherName, record, noEntity, health, Vector4(0.0, 0.0, 0.0, 0.0));
  }
  return played;
}

// The blunt "hold" finisher kills on the spot (final.reds 22433).
@wrapMethod(ScriptedPuppet)
private final func TriggerNewPerkFinisherBluntHold(playerPuppet: ref<PlayerPuppet>, npcPuppet: ref<NPCPuppet>) -> Void {
  wrappedMethod(playerPuppet, npcPuppet);
  let none = TDBID.None();
  let noEntity = EntityID.FromHash(0ul);
  TandemTakedowns.Get(this.GetGame()).OurAction(playerPuppet, npcPuppet, 6, n"tandem_blunt_hold", none, noEntity, 1.0, Vector4(0.0, 0.0, 0.0, 0.0));
}

// Carrying: the body's CarriedObject state machine (owner: the body,
// executionOwner: our V), final.reds 531436 (pick up), 533304 (drop),
// 536937 (release), 534389 (throw).
@wrapMethod(PickUpEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let none = TDBID.None();
  let noEntity = EntityID.FromHash(0ul);
  TandemTakedowns.Get(scriptInterface.GetGame()).OurAction(scriptInterface.executionOwner, scriptInterface.owner, 7, n"None", none, noEntity, 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
}

@wrapMethod(DropEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if takedowns.IsOurs(scriptInterface.owner, 2) {
    let none = TDBID.None();
    let noEntity = EntityID.FromHash(0ul);
    takedowns.OurAction(scriptInterface.executionOwner, scriptInterface.owner, 8, n"None", none, noEntity, 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
  }
}

// Every other end of a carry passes vanilla's one clean-up (final-2.51.reds
// 527111), called by ReleaseEvents.OnEnter (537939), ForceDropBodyEvents
// .OnEnter (535701: a scene's drop, a device's RequestForceBodyDrop, a
// status effect tagged BodyCarryingForceDrop) and CarriedObjectEvents
// .OnForcedExit (526968: the state machine removed under our V). Only the
// release was told before: a forced drop left the body on our puppet's
// shoulder on every other game. Read and queue only (OurLetGo).
@wrapMethod(CarriedObjectEvents)
protected final func CleanUpCarryStateMachine(state: ECarryState, stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(state, stateContext, scriptInterface);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if IsDefined(takedowns) && takedowns.IsOurs(scriptInterface.owner, 2) {
    takedowns.OurLetGo(scriptInterface.executionOwner, scriptInterface.owner, 2);
  }
}

// Every end of a grapple passes vanilla's clean-up of it (final-2.51.reds
// 284500), from TakedownUnmountPreyEvents.OnExit (541296), a forced exit
// (284405: our V downed or killed with the NPC in its arms), a fall
// (540013) and the disposal takedown (541237). A break free, a release and
// a takedown were told by their own wraps before it; any other end left
// the NPC grappled by our puppet on its owner's game. Read and queue only.
@wrapMethod(TakedownUtils)
public final static func CleanUpGrappleState(caller: ref<DefaultTransition>, stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>, target: wref<GameObject>) -> Void {
  wrappedMethod(caller, stateContext, scriptInterface, target);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if IsDefined(takedowns) && takedowns.IsOurs(target, 1) {
    takedowns.OurLetGo(scriptInterface.executionOwner, target, 1);
  }
}

// The shove out of a grapple (final-2.51.reds 540150) unmounts the NPC
// itself, with no takedown effect: let go there as well.
@wrapMethod(GrappleForceShovePreyEvents)
public func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  wrappedMethod(stateContext, scriptInterface);
  let takedowns = TandemTakedowns.Get(scriptInterface.GetGame());
  if IsDefined(takedowns) && takedowns.IsOurs(this.stateMachineInitData.target, 1) {
    takedowns.OurLetGo(scriptInterface.executionOwner, this.stateMachineInitData.target, 1);
  }
}

// The throw is told where vanilla lets the body go: ThrowEvents.OnExit
// (OnEnter is the wind-up: the kill, the pose), with the impulse OnExit
// gives it: the camera's way at the release, its strength by the camera's
// pitch (ragdollMax/MinImpulse over ragdollMax/MinImpulsePitch), 30 when
// combat is not allowed. Its aim assist (a turn of a few degrees towards a
// target in front) is not carried: the target is one of our game's.
@addMethod(ThrowEvents)
private final func TandemReleaseImpulse(scriptInterface: ref<StateGameScriptInterface>) -> Vector4 {
  let camera = scriptInterface.GetCameraWorldTransform();
  let forward = Transform.GetForward(camera);
  if !this.IsPlayerCombatAllowed(scriptInterface) {
    return forward * 30.0;
  }
  let angles = Transform.ToEulerAngles(camera);
  let maxPitch = this.GetStaticFloatParameterDefault("ragdollMaxImpulsePitch", 90.0);
  let minPitch = this.GetStaticFloatParameterDefault("ragdollMinImpulsePitch", 90.0);
  let scale = 0.0;
  if AbsF(minPitch - maxPitch) > 0.001 {
    scale = (ClampF(angles.Pitch, maxPitch, minPitch) - maxPitch) / (minPitch - maxPitch);
  }
  return forward * LerpF(scale, this.GetStaticFloatParameterDefault("ragdollMaxImpulse", 100.0), this.GetStaticFloatParameterDefault("ragdollMinImpulse", 100.0));
}

@wrapMethod(ThrowEvents)
protected func OnExit(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) -> Void {
  // Before vanilla's own: the same camera, the same frame.
  let impulse = this.TandemReleaseImpulse(scriptInterface);
  wrappedMethod(stateContext, scriptInterface);
  let none = TDBID.None();
  let noEntity = EntityID.FromHash(0ul);
  TandemTakedowns.Get(scriptInterface.GetGame()).OurAction(scriptInterface.executionOwner, scriptInterface.owner, 9, n"None", none, noEntity, 0.0, impulse);
}

// Disposal containers (final.reds 210049, 210105, 210112): the container
// is the host's; the body goes into it on every game.
@wrapMethod(DisposalDevice)
protected cb func OnDisposeBody(evt: ref<DisposeBody>) -> Bool {
  let result = wrappedMethod(evt);
  TandemDisposal.Sent(this, this.m_npcBody, n"None");
  return result;
}

@wrapMethod(DisposalDevice)
protected cb func OnTakedownAndDisposeBody(evt: ref<TakedownAndDisposeBody>) -> Bool {
  let result = wrappedMethod(evt);
  TandemDisposal.Sent(this, this.m_npcBody, n"kill");
  return result;
}

@wrapMethod(DisposalDevice)
protected cb func OnNonlethalTakedownAndDisposeBody(evt: ref<NonlethalTakedownAndDisposeBody>) -> Bool {
  let result = wrappedMethod(evt);
  TandemDisposal.Sent(this, this.m_npcBody, n"setUnconscious");
  return result;
}

public abstract class TandemDisposal {
  public static func Sent(device: ref<DisposalDevice>, body: wref<NPCPuppet>, how: CName) -> Void {
    let game = device.GetGame();
    let none = TDBID.None();
    TandemTakedowns.Get(game).OurAction(GetPlayer(game), body, 10, how, none, device.GetEntityID(), 0.0, Vector4(0.0, 0.0, 0.0, 0.0));
  }
}
